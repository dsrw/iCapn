## The firmware on the host, no CPU emulated: its own code (core0's I/O and
## engine, core1's UI and LVGL) built to wasm over the host HAL
## (`src/icaptain/hal/hal_host.nim`, `-d:sim_host`), and the C ABI the
## simulator's JS drives it through (`host-core.mjs`).
##
## Both cores' work runs in one thread, as the firmware's own single-core path
## does (src/icaptain.nim): each pass is core0's `IoApp.tick`, then core1's UI
## pass (LVGL's clock, `UiApp.tick`, a redraw if needed, LVGL's timers). What
## crosses between them goes through `xcore` as on the device: its rings,
## seqlocks and mailboxes work in one thread unchanged (one side writes, then
## the other reads). Passes come every PACE_US of host time, as core0's idle
## cadence on the device, at once after an input (the device wakes on a
## switch edge or the encoder's IRQ), and when the MIDI clock out's next tick is
## due (an alarm wakes the device for it).
##
## Time is the host's: `icap_run(ms)` advances it, running the passes due.
##
## Using it: write the stored config and rules program with `icap_buf` +
## `icap_store_set`, then `icap_boot(board)`, then `icap_run` and the inputs.
##
## Mirror mode (MIRROR.md): booted with `icap_boot`, core1 records its passes
## as on the pedal, once a stream's wanted (`icap_mirror_want`, as core0 does
## for an editor), and `icap_mirror_take` reads them; an instance booted with
## `icap_mirror_boot` instead runs core1 alone, on a recorded stream fed to it
## (`icap_mirror_feed`), pass by pass, with no core0 at all.

import ../../src/icaptain/[boards, board_io, factory, io_core, ui_core, xcore, ui_mirror]
import ../../src/icaptain/models/[board, config]
import ../../src/icaptain/ui/[render, lvgl]
import ../../src/icaptain/hal/host/state
import ../../src/icaptain/mirror
import ../../src/icaptain/model_hash

when defined(wasm):
  {.pragma: api, exportc, codegen_decl: "__attribute__((used, export_name(\"$2\"))) $1 $2$3".}
else:
  {.pragma: api, exportc, cdecl.}

const PACE_US = 4000'u64
  ## core0's idle cadence on the device (src/icaptain.nim's PACE_US)

var
  g_io: IoApp
  g_ui: UiApp
  g_board: Board
  booted = false
  last_tick = 0'u32
  next_pass_us = 0'u64
  passes = 0'u64
  fault = ""
  buf: seq[uint8]
  g_mirror = false   ## booted as a mirror: core1 alone, fed a recorded stream
  g_mirror_up = false  ## ...and the stream's BOOT has come
  g_player: Player

proc NimMain() {.importc.}
var initialized = false

proc icap_init*() {.api.} =
  if not initialized:
    initialized = true
    when defined(wasm) or defined(icap_native): NimMain()   # (no main of its own: apple/build_engine.sh)

proc now_ms(): uint32 = uint32(host_io.now_us div 1000)

proc ui_pass(t: uint32) =
  ## One UI pass (src/icaptain.nim's `ui_pass`): feed LVGL its clock, update the
  ## UI, redraw if needed.
  if last_tick != 0 and t > last_tick: lv_tick_inc(t - last_tick)
  last_tick = t
  if g_ui.tick(t):
    g_ui.draw()
    discard lv_timer_handler()

proc pass() =
  ## One pass of each core's loop, core0 first (the single-core main loop).
  try:
    discard g_io.tick()
    ui_pass(now_ms())
    discard lv_timer_handler()
    g_io.apply_backlight()
    inc passes
  except Exception as e:
    fault = $e.name & ": " & e.msg

const WITH_SCREEN = "+screen"
  ## After a board's name: one with no screen given the STD10's, as if it had one (the
  ## editor's, for a headless board: its menus and MIDI log drawn; ADVANCED-EDITOR.md, "The device").

proc board_named(name: string): Board =
  ## (boards.nim's keys: "std10", "diy", "s3_devkitc", "s3_supermini", a full name, or
  ## a board described as JSON: the editor's for one of the owner's own, `board_from_description`;
  ## any of them + WITH_SCREEN)
  if name.len > WITH_SCREEN.len and name[^WITH_SCREEN.len .. ^1] == WITH_SCREEN:
    result = board_named(name[0 ..< ^WITH_SCREEN.len])
    if result.is_headless: result.display = STD10.display
  elif name.len > 0 and name[0] == '{': result = board_from_description(name, board_by_key("std10"))
  else: result = board_by_key(name)

# --- setup --------------------------------------------------------------------------

proc icap_buf*(n: int32): pointer {.api.} =
  ## A scratch buffer of `n` bytes for the host to write into (a store, MIDI in).
  icap_init()
  buf.set_len(max(1, int(n)))
  addr buf[0]

proc icap_store_set*(kind, n: int32) {.api.} =
  ## The store from the scratch buffer: kind 0 the rules program, 1 the config.
  icap_init()
  if kind == 0:
    host_io.rules = buf[0 ..< int(n)]
  else:
    var s = new_string(int(n))
    for i in 0 ..< int(n): s[i] = char(buf[i])
    host_io.config = s

proc icap_set_unique_id*() {.api.} =
  ## The pedal's unique ID (INFO): the scratch buffer's first 8 bytes.
  icap_init()
  for i in 0 ..< 8: host_io.unique_id[i] = (if i < buf.len: buf[i] else: 0)

proc icap_store_ptr*(kind: int32): pointer {.api.} =
  ## What's stored now (after uploads and saves): read it back to restart with it.
  if kind == 0: (if host_io.rules.len > 0: pointer(addr host_io.rules[0]) else: nil)
  else: (if host_io.config.len > 0: pointer(addr host_io.config[0]) else: nil)
proc icap_store_len*(kind: int32): int32 {.api.} =
  int32(if kind == 0: host_io.rules.len else: host_io.config.len)

proc icap_boot*(n: int32): int32 {.api.} =
  ## Boot on the board named by the scratch buffer's first `n` bytes ("" or
  ## "std10": the STD10, "diy": the headless DIY demo, "s3_devkitc" and
  ## "s3_supermini": the ESP32-S3 boards (ESP32-S3.md), a board described as
  ## JSON (`board_named`), else a board's full name; any + "+screen", one with no
  ## screen given one). Returns the switch count.
  icap_init()
  var name = new_string(int(n))
  for i in 0 ..< int(n): name[i] = char(buf[i])
  g_board = board_named(name)
  let d = g_board.display
  host_io_reset(g_board.switch_count, g_board.expression.len,
                g_board.switch_count * max(1, g_board.leds.per_switch),
                (if d.width > 0: d.width else: 240), (if d.height > 0: d.height else: 240))
  try:
    # As the device's main: the first-run rig unless a config is stored.
    g_io = IoApp.init(g_board, factory_rig())
    g_ui = UiApp.init(g_board, g_io.engine.config)
    xcore_init(g_io.engine.config)
    start_mirroring(addr g_ui)    # (as the device's main: MIRROR.md)
    init_display()
  except Exception as e:
    fault = $e.name & ": " & e.msg
  booted = true
  next_pass_us = host_io.now_us
  int32(g_board.switch_count)

# --- time ---------------------------------------------------------------------------

proc next_after_pass(): uint64 =
  ## When the next pass is due: the cadence's, or sooner the MIDI clock out's next
  ## tick (the device wakes for it: `idle_wake_at`).
  result = host_io.now_us + PACE_US
  let due = g_io.clock_due_us()
  if due >= 0: result = min(result, max(uint64(due), host_io.now_us + 1))

proc icap_run*(ms: float64) {.api.} =
  ## Advance the clock by `ms`, running every pass due on the way.
  if not booted or g_mirror: return
  let target = host_io.now_us + uint64(max(0.0, ms) * 1000.0 + 0.5)
  while fault.len == 0 and next_pass_us <= target:
    host_io.now_us = max(host_io.now_us, next_pass_us)
    pass()
    next_pass_us = next_after_pass()
  host_io.now_us = target

proc icap_step*(limit_us: float64): int32 {.api.} =
  ## One pass at a time: run the next pass if it's due by `limit_us` (1), else
  ## advance the clock to `limit_us` (0). (`icap_run`, pass by pass.)
  if not booted or g_mirror or fault.len > 0: return 0
  let limit = uint64(max(0.0, limit_us))
  if next_pass_us <= limit:
    host_io.now_us = max(host_io.now_us, next_pass_us)
    pass()
    next_pass_us = next_after_pass()
    return 1
  host_io.now_us = max(host_io.now_us, limit)
  0

proc icap_now_us*(): float64 {.api.} = float64(host_io.now_us)
proc icap_passes*(): float64 {.api.} = float64(passes)
proc icap_next_pass_us*(): float64 {.api.} = float64(next_pass_us)

proc icap_fault_len*(): int32 {.api.} = int32(fault.len)
proc icap_fault_ptr*(): pointer {.api.} = (if fault.len > 0: addr fault[0] else: nil)

# --- inputs (each wakes the firmware: the next pass is now) --------------------------

proc wake() = next_pass_us = min(next_pass_us, host_io.now_us)

proc icap_switch*(i, down: int32) {.api.} =
  if i >= 0 and i < int32(host_io.switches.len):
    host_io.switches[i] = down != 0
    wake()

proc icap_encoder_turn*(delta: int32) {.api.} =
  host_io.enc_delta += int(delta)
  wake()

proc icap_encoder_push*(down: int32) {.api.} =
  if down != 0 and not host_io.enc_pushed: inc host_io.enc_presses
  host_io.enc_pushed = down != 0
  wake()

proc icap_expression*(j, raw: int32) {.api.} =
  ## Expression jack `j` at a 12-bit ADC reading (0..4095).
  if j >= 0 and j < int32(host_io.exp_raw.len): host_io.exp_raw[j] = int(raw)

proc icap_power*(usb, battery_mv: int32) {.api.} =
  host_io.on_usb = usb != 0
  host_io.battery_mv = int(battery_mv)

proc icap_midi_in*(n: int32) {.api.} =
  ## MIDI in over USB: the scratch buffer's first `n` bytes.
  for i in 0 ..< int(n): host_io.midi_in.add buf[i]
  wake()

proc icap_ctl_in*(n: int32) {.api.} =
  ## MIDI in on USB's Controllers port (CONTROLLERS.md): the scratch buffer's first `n` bytes.
  for i in 0 ..< int(n): host_io.ctl_in.add buf[i]
  wake()

# --- outputs ------------------------------------------------------------------------

proc icap_midi_out_len*(): int32 {.api.} = int32(host_io.midi_out.len)
proc icap_midi_out_ptr*(): pointer {.api.} =
  (if host_io.midi_out.len > 0: addr host_io.midi_out[0] else: nil)
proc icap_midi_out_clear*() {.api.} = host_io.midi_out.set_len(0)
proc icap_ctl_out_len*(): int32 {.api.} = int32(host_io.ctl_out.len)
  ## MIDI out on the Controllers port, as `icap_midi_out_*`.
proc icap_ctl_out_ptr*(): pointer {.api.} =
  (if host_io.ctl_out.len > 0: addr host_io.ctl_out[0] else: nil)
proc icap_ctl_out_clear*() {.api.} = host_io.ctl_out.set_len(0)

proc icap_pixels_ptr*(): pointer {.api.} = addr host_io.pixels[0]
proc icap_pixels_per_switch*(): int32 {.api.} = int32(max(1, g_board.leds.per_switch))
proc icap_pixels_take_dirty*(): int32 {.api.} =
  result = int32(host_io.pixels_dirty)
  host_io.pixels_dirty = false

proc icap_lcd_w*(): int32 {.api.} = int32(host_io.lcd_w)
proc icap_lcd_h*(): int32 {.api.} = int32(host_io.lcd_h)
proc icap_lcd_present*(): int32 {.api.} = int32(g_board.display.present)
proc icap_fb_ptr*(): pointer {.api.} = addr host_io.fb[0]
proc icap_fb_wire_ptr*(): pointer {.api.} = addr host_io.fb_wire[0]
proc icap_fb_take_dirty*(): int32 {.api.} =
  result = int32(host_io.fb_dirty)
  host_io.fb_dirty = false
proc icap_last_flush_us*(): float64 {.api.} = float64(host_io.last_flush_us)
proc icap_areas_len*(): int32 {.api.} = int32(host_io.areas.len)
proc icap_areas_ptr*(): pointer {.api.} =
  (if host_io.areas.len > 0: addr host_io.areas[0] else: nil)
proc icap_areas_clear*() {.api.} = host_io.areas.set_len(0)

proc icap_backlight*(): int32 {.api.} = int32(host_io.backlight)
proc icap_rebooted*(): int32 {.api.} = int32(host_io.rebooted)
proc icap_expression_count*(): int32 {.api.} = int32(host_io.exp_raw.len)
proc icap_board_name_len*(): int32 {.api.} = int32(g_board.name.len)
proc icap_board_name_ptr*(): pointer {.api.} =
  (if g_board.name.len > 0: addr g_board.name[0] else: nil)

proc icap_serial_len*(): int32 {.api.} = int32(host_io.serial.len)
proc icap_serial_ptr*(): pointer {.api.} =
  (if host_io.serial.len > 0: addr host_io.serial[0] else: nil)
proc icap_serial_clear*() {.api.} = host_io.serial.set_len(0)

# --- mirror mode (MIRROR.md) ---------------------------------------------------------

var
  mirror_out: seq[uint8]
  mirror_epoch: uint8

proc icap_mirror_want*(req: int32) {.api.} =
  ## As core0 for an editor (MIRROR_SUB): a new number asks core1 for a new
  ## stream from its start, 0 for none.
  if req == 0: set_mirror_want(0)
  else:
    set_mirror_want(uint32(req))
    mirror_out.set_len(0)

proc icap_mirror_take*(): int32 {.api.} =
  ## The recorded stream waiting in the mirror's ring, taken as core0 would
  ## send it: `icap_mirror_out_ptr`, this many bytes. (A harness without an
  ## editor reads it here: MIRROR.md.)
  mirror_out.set_len(0)
  mirror_epoch = read_ring(mirror_ring, mirror_out)
  int32(mirror_out.len)
proc icap_mirror_take_epoch*(): int32 {.api.} =
  ## The last take began a new stream: its epoch (else 0). A take stops before
  ## the next stream's start, so take again while `icap_mirror_take` gives bytes.
  int32(mirror_epoch)
proc icap_mirror_out_ptr*(): pointer {.api.} =
  (if mirror_out.len > 0: addr mirror_out[0] else: nil)
proc icap_mirror_counts*(which: int32): int32 {.api.} =
  ## The recorder's counts: 0 streams started (SYNC), 1 preloads, 2 CHECKs,
  ## 3 the stream's epoch, 4 its state (mirror.MirrorState).
  case which
  of 0: int32(recorder.syncs)
  of 1: int32(recorder.fills)
  of 2: int32(recorder.checks)
  of 3: int32(session.epoch)
  of 4: int32(ord(session.state))
  else: 0
proc icap_mirror_bytes_by*(kind: int32): float64 {.api.} =
  ## Bytes recorded so far on records of `kind` (mirror.RecordKind's order).
  if kind in 0'i32 .. int32(ord(high(RecordKind))): float64(recorder.bytes_by[RecordKind(kind)])
  else: 0

proc icap_mirror_boot*(n: int32): int32 {.api.} =
  ## Boot as a mirror on the board named by the scratch buffer's first `n`
  ## bytes (as `icap_boot`): core1 alone, waiting for a stream's BOOT.
  icap_init()
  var name = new_string(int(n))
  for i in 0 ..< int(n): name[i] = char(buf[i])
  g_board = board_named(name)
  let d = g_board.display
  host_io_reset(g_board.switch_count, g_board.expression.len,
                g_board.switch_count * max(1, g_board.leds.per_switch),
                (if d.width > 0: d.width else: 240), (if d.height > 0: d.height else: 240))
  link_mode = LM_REPLAY
  g_mirror = true
  booted = true
  int32(g_board.switch_count)

proc mirror_pass(t: uint32) =
  ## One recorded core1 pass, as `pass` runs core1's half of it.
  host_io.now_us = uint64(t) * 1000
  ui_pass(t)
  discard lv_timer_handler()
  inc passes

var
  mirror_why = ""        ## why the stream stopped making sense (feed's -2, -3)
  display_up = false

proc icap_mirror_restart*() {.api.} =
  ## A new stream: what's been fed so far is dropped, and the mirror waits for
  ## a stream's start (its screen stays until then).
  g_player = Player()
  g_mirror_up = false
  mirror_why = ""

var checked, check_failed: int32

proc icap_mirror_feed*(n: int32): int32 {.api.} =
  ## Feed the scratch buffer's first `n` bytes of a recorded stream and run
  ## every pass now whole in it. Returns the passes run; -2: the pedal's stream
  ## broke (a gap), -3: it makes no sense (`icap_mirror_why`), -4: the mirror
  ## differs from the pedal (a CHECK), each meaning nothing more is taken till
  ## `icap_mirror_restart`; -1: the mirror faulted.
  if not g_mirror or fault.len > 0: return -1
  if mirror_why.len > 0: return -3
  g_player.feed(buf.to_open_array(0, int(n) - 1))
  try:
    while true:
      var cfg: Config
      case g_player.next(cfg)
      of PI_NONE: break
      of PI_ERROR:
        mirror_why = g_player.why
        return -3
      of PI_GAP:
        mirror_why = "the pedal's stream broke (a gap)"
        return -2
      of PI_BOOT:
        g_ui = UiApp.init(g_board, cfg)
        if not display_up:
          init_display()
          display_up = true
        g_mirror_up = true
      of PI_SYNC:
        var t: uint32
        case g_player.take_sync(g_ui, g_board, t)
        of SR_MORE: break
        of SR_BAD:
          mirror_why = g_player.why
          return -3
        of SR_OK:
          if not display_up:
            init_display()
            display_up = true
          # As the pedal at this pass: draw over, LVGL's clock from here.
          render_reset()
          g_ui.start_over()
          last_tick = t
          g_mirror_up = true
      of PI_CHECK:
        if not g_mirror_up: continue
        inc checked
        let h = snapshot_hash(g_ui)
        if g_player.check_sig != g_ui.frame_sig or g_player.check_hash != h:
          inc check_failed
          mirror_why = (if g_player.check_hash != h: "it differs from the pedal (its model)"
                        else: "it differs from the pedal (its screen)")
          return -4
      of PI_PASS:
        if not g_mirror_up:
          mirror_why = "a pass before the stream's start"
          return -3
        mirror_pass(pass_take.t)
        inc result
  except Exception as e:
    fault = $e.name & ": " & e.msg
    return -1

proc icap_mirror_why_len*(): int32 {.api.} = int32(mirror_why.len)
proc icap_mirror_why_ptr*(): pointer {.api.} = (if mirror_why.len > 0: addr mirror_why[0] else: nil)
proc icap_mirror_up*(): int32 {.api.} = int32(g_mirror_up)

proc icap_mirror_errors*(): int32 {.api.} = int32(g_player.errors)
proc icap_mirror_checked*(): int32 {.api.} = checked
proc icap_mirror_nudge*() {.api.} =
  ## (Tests: the mirror's model put off the pedal's, as a bug would; the next CHECK must say so.)
  inc g_ui.view.log.local_seq
proc icap_frame_sig*(): float64 {.api.} = float64(g_ui.frame_sig)
proc icap_model_hash*(): float64 {.api.} = float64(model_hash(g_ui))
