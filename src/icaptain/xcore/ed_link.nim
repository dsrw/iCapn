## The Ed transport (`-d:icap_ed`). Included by `xcore`.
##
## One `Shared` object per core, in that core's Ed context; the contexts
## subscribe to each other, so a field written on one side shows up on the
## other. Each side writes only its own fields:
##
## - core0 writes the input (as state: which switches are down, a running
##   encoder count, the button), the newest log entries and what the UI shows.
## - core1 writes the config, the screen, the LED preview and a count of push
##   clicks.
##
## Each side watches the other's fields and turns their changes back into what
## the loops expect (events, a status block, a new config).
##
## Single-core only: without OS threads, Ed's thread-local state is plain
## globals, so the two contexts must not run on two cores at once.

import ed

when not defined(pico):
  {.error: "the Ed transport (-d:icap_ed) is device/sim only".}

import ../hal/pico/sdk

const LogKeep = 16
  ## Entries `Shared.log` keeps. Core1 copies each into its own log as it
  ## arrives, so this only has to cover what one pass can add.

type Shared {.ed.} = ref object
  # core0 -> core1: input, as state
  switches_down: set[uint8]   ## footswitches held down
  enc_detents: int            ## running count of encoder detents
  enc_pushed: bool            ## encoder button held
  # core0 -> core1: what the UI shows
  log: seq[LogEntry]          ## the newest log entries
  sw_on: set[uint8]
  sw_led: seq[int]
  exp_latched: set[uint8]
  exp_toggle: set[uint8]
  exp_sent: seq[int]
  exp_raw: seq[int]
  exp_raw_valid: bool
  enc_value: int
  push_on: bool
  battery_pct: int
  battery_present: bool
  on_usb: bool
  local_seq: int
  # core1 -> core0
  config: Config
  screen: Screen
  led_base: LedBase
  led_all: Color
  led_one: int
  led_one_color: Color
  push_clicks: int            ## encoder push-control clicks (CMD_ENCODER_PUSH)

Ed.build_accessors(Shared)

var
  io_ctx, ui_ctx: EdContext
  s0, s1: Shared         ## core0's and core1's
  spin: ptr SpinLock
  irq_state: uint32
  # core0
  ui_dirty, cfg_dirty: bool
  clicks_done: int
  # core1
  ui_now: uint32
  inputs: seq[InputEvent]
  inputs_at: int
  logged: seq[LogEntry]
  logged_at: int
  detents_seen: int
  status_dirty: bool

proc ed_bootstrap()  # at the end: Ed.bootstrap registers the Ed types above it

proc ed_clock(): int64 {.nimcall, gcsafe, raises: [].} =
  int64(time_us_64())

proc ed_critical(enter: bool) {.nimcall, gcsafe, raises: [].} =
  {.cast(gcsafe).}:
    if enter: irq_state = spin_lock_blocking(spin)
    else: spin_unlock(spin, irq_state)

proc queue(ev: InputEvent) =
  var ev = ev
  ev.ticks_ms = ui_now    # Ed carries no timestamp: when core1 saw it
  inputs.add ev

template mark_on_change(target, flag: untyped) =
  target.changes:
    {.cast(gcsafe).}: flag = true

proc xcore_init*(cfg: Config) =
  ## Call once on core0 before the loops start.
  ed_bootstrap()
  set_ed_clock(ed_clock)
  spin = spin_lock_init(cuint(spin_lock_claim_unused(true)))
  set_ed_critical(ed_critical)
  io_ctx = EdContext.init(id = "io", chan_size = 32, buffer = true)
  ui_ctx = EdContext.init(id = "ui", chan_size = 32, buffer = true)
  ui_ctx.subscribe(io_ctx)
  io_ctx.tick

  s0 = Shared().init_ed_fields(ctx = io_ctx)
  s0.config = cfg
  s0.led_one = -1
  s0.sw_led.value = new_seq[int](MaxSwitches)
  s0.exp_sent.value = new_seq[int](MaxPedals)
  s0.exp_raw.value = new_seq[int](MaxPedals)
  for _ in 0 ..< 4:   # the initial sync is more than one ring's worth
    io_ctx.tick
    ui_ctx.tick
  s1 = Shared.init_from(s0, ctx = ui_ctx)

  # core1 watches core0's fields.
  s1.switches_down.changes:
    {.cast(gcsafe).}:
      if added: queue InputEvent(kind: IN_SWITCH, index: change.item, down: true)
      elif removed: queue InputEvent(kind: IN_SWITCH, index: change.item)
  s1.enc_detents.changes:
    {.cast(gcsafe).}:
      if added:
        let delta = change.item - detents_seen
        detents_seen = change.item
        if delta != 0: queue InputEvent(kind: IN_ENC_TURN, delta: int16(delta))
  s1.enc_pushed.changes:
    {.cast(gcsafe).}:
      if added: queue InputEvent(kind: if change.item: IN_ENC_DOWN else: IN_ENC_UP)
  s1.log.changes:
    {.cast(gcsafe).}:
      if added: logged.add change.item
  mark_on_change(s1.sw_on, status_dirty)
  mark_on_change(s1.sw_led, status_dirty)
  mark_on_change(s1.exp_latched, status_dirty)
  mark_on_change(s1.exp_toggle, status_dirty)
  mark_on_change(s1.exp_sent, status_dirty)
  mark_on_change(s1.exp_raw, status_dirty)
  mark_on_change(s1.exp_raw_valid, status_dirty)
  mark_on_change(s1.enc_value, status_dirty)
  mark_on_change(s1.push_on, status_dirty)
  mark_on_change(s1.battery_pct, status_dirty)
  mark_on_change(s1.battery_present, status_dirty)
  mark_on_change(s1.on_usb, status_dirty)
  mark_on_change(s1.local_seq, status_dirty)
  status_dirty = true

  # core0 watches core1's.
  mark_on_change(s0.config, cfg_dirty)
  mark_on_change(s0.screen, ui_dirty)
  mark_on_change(s0.led_base, ui_dirty)
  mark_on_change(s0.led_all, ui_dirty)
  mark_on_change(s0.led_one, ui_dirty)
  mark_on_change(s0.led_one_color, ui_dirty)

# --- core0 ---------------------------------------------------------------------

proc send_input*(ev: InputEvent) =
  case ev.kind
  of IN_SWITCH:
    if ev.down: s0.switches_down += ev.index
    else: s0.switches_down -= ev.index
  of IN_ENC_TURN: s0.enc_detents = s0.enc_detents + int(ev.delta)
  of IN_ENC_DOWN: s0.enc_pushed = true
  of IN_ENC_UP: s0.enc_pushed = false

proc send_log*(e: LogEntry) =
  s0.log += e
  if s0.log.len > LogKeep:
    s0.log.delete(0)

proc to_set[N: static int](flags: array[N, bool]): set[uint8] =
  for i, on in flags:
    if on: result.incl uint8(i)

proc send_status*(s: Status) =
  ## Write the fields that changed (Ed sends a change only for those).
  template put(field, v: untyped) =
    if s0.field != v: s0.field = v
  template put_set(field, v: untyped) =
    let want = v
    if s0.field.value != want: s0.field.value = want
  put_set(sw_on, s.sw_on.to_set)
  put_set(exp_latched, s.exp_latched.to_set)
  put_set(exp_toggle, s.exp_toggle.to_set)
  for i in 0 ..< MaxSwitches:
    if s0.sw_led[i] != int(s.sw_led[i]): s0.sw_led[i] = int(s.sw_led[i])
  for j in 0 ..< MaxPedals:
    if s0.exp_sent[j] != int(s.exp_sent[j]): s0.exp_sent[j] = int(s.exp_sent[j])
    if s0.exp_raw[j] != int(s.exp_raw[j]): s0.exp_raw[j] = int(s.exp_raw[j])
  put(exp_raw_valid, s.exp_raw_valid)
  put(enc_value, int(s.enc_value))
  put(push_on, s.push_on)
  put(battery_pct, int(s.battery_pct))
  put(battery_present, s.battery_present)
  put(on_usb, s.on_usb)
  put(local_seq, int(s.local_seq))

proc take_ui_state*(u: var UiState): bool =
  if not ui_dirty: return false
  ui_dirty = false
  u = UiState(screen: s0.screen, led_base: s0.led_base, led_all: s0.led_all,
              led_one: int16(s0.led_one), led_one_color: s0.led_one_color)
  true

proc take_config*(cfg: var Config): bool =
  if not cfg_dirty: return false
  cfg_dirty = false
  cfg = s0.config
  true

proc take_command*(c: var Command): bool =
  if s0.push_clicks <= clicks_done: return false
  inc clicks_done
  c = CMD_ENCODER_PUSH
  true

proc io_link_tick*() = io_ctx.tick

# --- core1 ---------------------------------------------------------------------

proc take_input*(ev: var InputEvent): bool =
  if inputs_at >= inputs.len:
    inputs.set_len(0); inputs_at = 0
    return false
  ev = inputs[inputs_at]
  inc inputs_at
  true

proc take_log*(e: var LogEntry): bool =
  if logged_at >= logged.len:
    logged.set_len(0); logged_at = 0
    return false
  e = logged[logged_at]
  inc logged_at
  true

proc take_status*(s: var Status): bool =
  if not status_dirty: return false
  status_dirty = false
  let on = s1.sw_on.value
  let latched = s1.exp_latched.value
  let toggle = s1.exp_toggle.value
  for i in 0 ..< MaxSwitches:
    s.sw_on[i] = uint8(i) in on
    s.sw_led[i] = int16(s1.sw_led[i])
  for j in 0 ..< MaxPedals:
    s.exp_latched[j] = uint8(j) in latched
    s.exp_toggle[j] = uint8(j) in toggle
    s.exp_sent[j] = int16(s1.exp_sent[j])
    s.exp_raw[j] = int16(s1.exp_raw[j])
  s.exp_raw_valid = s1.exp_raw_valid
  s.enc_value = int32(s1.enc_value)
  s.push_on = s1.push_on
  s.battery_pct = int16(s1.battery_pct)
  s.battery_present = s1.battery_present
  s.on_usb = s1.on_usb
  s.local_seq = uint32(s1.local_seq)
  true

proc send_ui_state*(u: UiState) =
  template put(field, v: untyped) =
    if s1.field != v: s1.field = v
  put(screen, u.screen)
  put(led_base, u.led_base)
  put(led_all, u.led_all)
  put(led_one, int(u.led_one))
  put(led_one_color, u.led_one_color)

proc send_config*(cfg: Config) = s1.config = cfg

proc send_command*(c: Command) =
  case c
  of CMD_ENCODER_PUSH: s1.push_clicks = s1.push_clicks + 1

proc ui_link_tick*(now: uint32) =
  ui_now = now
  ui_ctx.tick

proc ed_bootstrap() =
  Ed.bootstrap
