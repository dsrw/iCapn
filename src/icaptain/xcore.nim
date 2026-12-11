## What crosses between the cores, and the primitives that carry it.
##
## Core0 owns the hardware and the engine; core1 owns the UI. Neither reads the
## other's memory. What crosses:
##
## - core0 -> core1: input events and log entries (rings), and a status block
##   (switch/pedal/battery state, seqlocked).
## - core1 -> core0: the config (a mailbox, on change), and a UI block (the
##   screen and the LED preview, seqlocked). Commands that need the engine, like
##   firing the encoder's push control, go through a small ring.
##
## Every primitive has exactly one writer. The rings and seqlocks hold plain
## data only; the config, which holds seqs, moves through the mailbox as a
## whole copy that changes hands once and is never touched by the sender again.
##
## On the single-core build (the sim) both loops run on core0, one pass each in
## turn; the same primitives carry the same data.

import std/[sysatomics, volatile]  # fence(): a full barrier (dmb on the M0+)
import ./core
import ./models/[config, palette]
import ./ui/model

when defined(pico):
  import ./hal/pico/sdk

const
  MaxSwitches* = 16
  MaxPedals* = 4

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

# --- what crosses ---------------------------------------------------------------

type
  InputKind* = enum
    IN_SWITCH      ## a footswitch edge (index, down)
    IN_ENC_TURN    ## encoder detents since the last pass (delta)
    IN_ENC_DOWN    ## encoder button pressed
    IN_ENC_UP      ## encoder button released

  InputEvent* = object
    ## core0 -> core1. Core0 forwards every input, whatever it does with it
    ## itself, so the UI can react to a footswitch even on the main screen.
    kind*: InputKind
    index*: uint8
    down*: bool
    delta*: int16
    ticks_ms*: uint32   ## when core0 saw it (core1 may be mid-draw)

  Command* = enum
    CMD_ENCODER_PUSH  ## fire the encoder's push control (a click on main)

  Status* = object
    ## core0 -> core1: the engine and hardware state the UI shows.
    sw_on*: array[MaxSwitches, bool]
    sw_led*: array[MaxSwitches, int16]
    exp_latched*, exp_toggle*: array[MaxPedals, bool]
    exp_sent*: array[MaxPedals, int16]
    exp_raw*: array[MaxPedals, int16]   ## raw ADC; only kept current on Controls
    exp_raw_valid*: bool                ## exp_raw is current (core0 saw Controls)
    enc_value*: int32
    push_on*: bool
    battery_pct*: int16
    battery_present*, on_usb*: bool
    local_seq*: uint32   ## EventLog.local_seq (bumped by player activity)

  LedBase* = enum
    LB_ENGINE   ## each switch shows the engine's colour
    LB_OFF      ## all dark (setup screens)
    LB_ALL      ## all one colour (palette preview)

  UiState* = object
    ## core1 -> core0: what core0 needs to know about the UI.
    screen*: Screen       ## routes switch presses (MIDI only on SC_MAIN)
    led_base*: LedBase
    led_all*: Color
    led_one*: int16       ## one switch shown in `led_one_color` (-1 = none)
    led_one_color*: Color

var
  inputs*: Ring[InputEvent, 64]      ## core0 -> core1
  log_entries*: Ring[LogEntry, 64]   ## core0 -> core1
  commands*: Ring[Command, 16]       ## core1 -> core0
  status*: Seqlocked[Status]         ## core0 -> core1
  ui_state*: Seqlocked[UiState]      ## core1 -> core0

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

proc xcore_init*() =
  ## Call once on core0 before core1 starts.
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
