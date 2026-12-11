## The plain transport: rings and seqlocks for plain data, a mailbox for the
## config. Included by `xcore`.

import std/[sysatomics, volatile]  # fence(): a full barrier (dmb on the M0+)
when defined(pico):
  import ../hal/pico/sdk

# --- single-producer / single-consumer ring -------------------------------------

type Ring*[T; N: static int] = object
  buf: array[N, T]
  head: uint32   ## entries written (producer only)
  tail: uint32   ## entries read (consumer only)
  dropped*: uint32  ## producer: pushes refused because the ring was full

proc push*[T; N: static int](r: var Ring[T, N], v: T): bool {.discardable.} =
  ## Producer. False (and counted) if the consumer hasn't kept up.
  let head = volatileLoad(addr r.head)
  if head - volatileLoad(addr r.tail) >= uint32(N):
    inc r.dropped
    return false
  r.buf[head mod uint32(N)] = v
  fence()
  volatileStore(addr r.head, head + 1)
  true

proc pop*[T; N: static int](r: var Ring[T, N], v: var T): bool =
  ## Consumer. False if empty.
  let tail = volatileLoad(addr r.tail)
  if volatileLoad(addr r.head) == tail:
    return false
  fence()
  v = r.buf[tail mod uint32(N)]
  fence()
  volatileStore(addr r.tail, tail + 1)
  true

# --- seqlock: a small plain-data block, one writer ------------------------------

type Seqlocked*[T] = object
  seq_no: uint32
  data: T

proc write*[T](s: var Seqlocked[T], v: T) =
  ## Writer. An odd sequence number means a write is in progress.
  volatileStore(addr s.seq_no, volatileLoad(addr s.seq_no) + 1)
  fence()
  s.data = v
  fence()
  volatileStore(addr s.seq_no, volatileLoad(addr s.seq_no) + 1)

proc read*[T](s: var Seqlocked[T]): T =
  ## Reader. Retries until it gets a copy no write overlapped.
  while true:
    let before = volatileLoad(addr s.seq_no)
    if (before and 1) == 0:
      fence()
      result = s.data
      fence()
      if volatileLoad(addr s.seq_no) == before:
        return

proc version*[T](s: var Seqlocked[T]): uint32 =
  ## Changes with every write: a cheap "anything new?" check.
  volatileLoad(addr s.seq_no)

var
  inputs: Ring[InputEvent, 64]      ## core0 -> core1
  log_entries: Ring[LogEntry, 64]   ## core0 -> core1
  commands: Ring[Command, 16]       ## core1 -> core0
  status: Seqlocked[Status]         ## core0 -> core1
  ui_state: Seqlocked[UiState]      ## core1 -> core0
  status_seen, ui_state_seen: uint32

# --- the config mailbox (core1 -> core0) ----------------------------------------

when defined(pico):
  var mailbox_lock: ptr SpinLock

  template locked(body: untyped) =
    let saved = spin_lock_blocking(mailbox_lock)
    body
    spin_unlock(mailbox_lock, saved)
else:
  template locked(body: untyped) = body

var mailbox: ptr Config  ## the newest config core0 hasn't taken yet

proc xcore_init*(cfg: Config) =
  ## Call once on core0 before core1 starts. (`cfg` is the starting config,
  ## which both sides already have.)
  when defined(pico):
    mailbox_lock = spin_lock_init(cuint(spin_lock_claim_unused(true)))

proc free_config(p: ptr Config) =
  `=destroy`(p[])
  dealloc(p)

proc send_config*(cfg: Config) =
  ## core1: hand core0 a copy of `cfg`. If core0 hasn't taken the previous one
  ## yet, it's replaced: only the newest matters.
  let p = create(Config)
  p[] = cfg
  var stale: ptr Config
  locked:
    stale = mailbox
    mailbox = p
  if stale != nil:
    free_config(stale)

proc take_config*(cfg: var Config): bool =
  ## core0: if core1 sent a newer config, move it into `cfg`.
  var p: ptr Config
  locked:
    p = mailbox
    mailbox = nil
  if p == nil:
    return false
  cfg = move p[]
  dealloc(p)
  true

# --- core0 ---------------------------------------------------------------------

proc send_input*(ev: InputEvent) = inputs.push ev
proc send_log*(e: LogEntry) = log_entries.push e
proc send_status*(s: Status) = status.write s

proc take_ui_state*(u: var UiState): bool =
  if ui_state.version == ui_state_seen: return false
  ui_state_seen = ui_state.version
  u = ui_state.read
  true

proc take_command*(c: var Command): bool = commands.pop(c)
proc io_link_tick*() = discard

# --- core1 ---------------------------------------------------------------------

proc take_input*(ev: var InputEvent): bool = inputs.pop(ev)
proc take_log*(e: var LogEntry): bool = log_entries.pop(e)

proc take_status*(s: var Status): bool =
  if status.version == status_seen: return false
  status_seen = status.version
  s = status.read
  true

proc send_ui_state*(u: UiState) = ui_state.write u
proc send_command*(c: Command) = commands.push c
proc ui_link_tick*(now: uint32) = discard
