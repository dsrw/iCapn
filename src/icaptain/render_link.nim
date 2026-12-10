## Core0 -> core1 render state over Ed (spike/ed).
##
## Core0 owns the App. When something visible changes it publishes the UI and
## engine state into an Ed context (`io`); core1's context (`ui`) is subscribed
## to it and receives replicas, which it draws from. The two contexts talk
## through Ed's embedded ring channel, guarded by a hardware spinlock, so core1
## never touches core0's state: no render lock, no snapshot copy.
##
## Single-core (the rp2040js sim) uses the same transport: both contexts live
## on core0, and the receive side is ticked inline before drawing.
##
## The event log doesn't travel inside Engine: an Ed value is sent whole on
## every change, and the log is 12 KB. Instead each new entry is sent once, as
## a stream (`pub_entry`), and core1 replays it into its own EventLog.

import ed
import ./[core, engine]
import ./ui/model
import ./hal/pico/sdk

var
  io_ctx, ui_ctx: EdContext
  pub_ui: Ed[Ui]          ## core0: what it last published
  pub_eng: Ed[Engine]
  sub_ui: Ed[Ui]          ## core1: replicas
  sub_eng: Ed[Engine]
  pub_entry: Ed[(uint32, LogEntry)]  ## core0: the newest log entry (with its number)
  sub_entry: Ed[(uint32, LogEntry)]
  sent_writes: uint32     ## core0: log entries sent so far
  core1_log: EventLog     ## core1: rebuilt from the entry stream
  fresh: bool             ## core1: a replica changed since the last draw
  ed_spin: ptr SpinLock
  ed_irq: uint32          ## interrupt state saved by whichever core holds ed_spin

proc ed_clock_us(): int64 {.nimcall, gcsafe, raises: [].} =
  int64(time_us_64())

proc ed_critical(enter: bool) {.nimcall, gcsafe, raises: [].} =
  {.cast(gcsafe).}:
    if enter:
      let saved = spin_lock_blocking(ed_spin)
      ed_irq = saved
    else:
      spin_unlock(ed_spin, ed_irq)

proc bootstrap()  # defined last: Ed.bootstrap registers the Ed types used above it

proc send_new_entries(log: EventLog) =
  ## core0: stream the entries pushed since the last send. (Numbered, so two
  ## identical entries in a row still both go: Ed skips unchanged values.)
  let fresh = int(log.writes - sent_writes)
  if fresh <= 0: return
  var n = log.writes - uint32(min(fresh, log.len))
  for e in log.window_items(log.writes, min(fresh, log.len)):
    inc n
    pub_entry.value = (n, e)
  sent_writes = log.writes

template without_log(eng: var Engine, body: untyped) =
  ## Run body with the log's entries moved out of `eng` (no copy).
  var entries = move eng.log.entries
  try:
    body
  finally:
    eng.log.entries = move entries

proc link_init*(ui: Ui, eng: var Engine) =
  ## core0, before core1 launches: both contexts and the initial state.
  bootstrap()
  set_ed_clock(ed_clock_us)
  ed_spin = spin_lock_init(cuint(spin_lock_claim_unused(true)))
  set_ed_critical(ed_critical)
  io_ctx = EdContext.init(id = "io", chan_size = 16, buffer = true)
  ui_ctx = EdContext.init(id = "ui", chan_size = 16, buffer = true)
  # One-way: core1 only reads. (Ed's thread-locals are plain globals without
  # OS threads, so only core1 may deserialize; see the spike notes.)
  ui_ctx.subscribe(io_ctx, bidirectional = false)
  io_ctx.tick
  pub_ui = Ed.init(ui, ctx = io_ctx)
  eng.without_log:
    pub_eng = Ed.init(eng, ctx = io_ctx)
  pub_entry = Ed.init((0'u32, LogEntry()), ctx = io_ctx)
  ui_ctx.tick
  sub_ui = Ed[Ui](ui_ctx[pub_ui])
  sub_eng = Ed[Engine](ui_ctx[pub_eng])
  sub_entry = Ed[(uint32, LogEntry)](ui_ctx[pub_entry])
  core1_log.init()
  sub_entry.track proc(changes: seq[Change[(uint32, LogEntry)]]) {.gcsafe.} =
    {.cast(gcsafe).}:
      for c in changes:
        if ADDED in c.changes and c.item[0] > core1_log.writes:
          let e = c.item[1]
          core1_log.push(e.kind, e.msg, e.ticks_ms)
          fresh = true
  sub_ui.track proc(changes: seq[Change[Ui]]) {.gcsafe.} =
    {.cast(gcsafe).}: fresh = true
  sub_eng.track proc(changes: seq[Change[Engine]]) {.gcsafe.} =
    {.cast(gcsafe).}: fresh = true
  fresh = true

proc publish*(ui: Ui, eng: var Engine) =
  ## core0: send the current state (Ed skips values that haven't changed).
  send_new_entries(eng.log)
  pub_ui.value = ui
  eng.without_log:
    pub_eng.value = eng
  io_ctx.tick

proc receive*(): bool =
  ## core1: apply what core0 sent. True if there's something new to draw.
  ui_ctx.tick
  result = fresh
  fresh = false

proc draw_latest*(draw: proc (ui: Ui, eng: Engine) {.nimcall.}) =
  ## core1: draw from the replicas, with core1's log swapped in (no copy).
  var eng = sub_eng.value
  swap(eng.log.entries, core1_log.entries)
  eng.log.head = core1_log.head
  eng.log.len = core1_log.len
  eng.log.writes = core1_log.writes
  eng.log.local_seq = core1_log.local_seq
  draw(sub_ui.value, eng)
  swap(eng.log.entries, core1_log.entries)

proc bootstrap() =
  Ed.bootstrap
