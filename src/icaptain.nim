## iCap'n firmware entry point and main loop.
##
## Clean-room MIT Nim firmware for the PaintAudio MIDI Captain (RP2040),
## replacing MIDI Captain MAX. Built only from `icaptain/SPEC.md` and
## `icaptain/ui-prototype.html`.
##
## Boot sequence (M1, SPEC §2): pick the board descriptor (optionally overridden
## by `board.json` on the drive), load the config (or defaults / first-run),
## bring up the HAL and display, seed LEDs, send the resync ready ping, then run
## the main loop: debounce switches -> engine; poll incoming MIDI -> feedback;
## flush outgoing MIDI; push pixels; render the UI.
##
## On the host build this `main` runs a short, self-terminating demo so the
## binary links and exercises the boot path without hardware. On `-d:pico` it
## loops forever (TODO: wire the real HAL bodies in `hal_pico.nim`).

import icaptain/core
import icaptain/boards
import icaptain/models/[config, palette]
import icaptain/engine
import icaptain/presets
import icaptain/config_io
import icaptain/hal/hal

const EXP_DETECT_SWING = 40
  ## Controls "touch to configure": an expression must sweep this far (0..127) to
  ## be detected, so residual ADC noise never falsely opens the exp editor.

const BACKLIGHT_CUT = 40
  ## Below this brightness the display goes fully dark (MAX parity) so the user
  ## can kill the screen while the footswitch LEDs stay usably lit.


const BRIGHTNESS_POPUP_MS = 1200'u32
  ## How long the centered "Brightness: N%" overlay stays up after a change.

const CONFIG_SAVE_MS = 2500'u32
  ## Debounce: auto-save config this long after the last change settles, so a
  ## burst of edits (or a brightness sweep) coalesces into a single flash write.

const SENSE_MS = 250'u32
  ## Battery % / USB-power sense refresh period: each refresh is ~73 blocking ADC
  ## conversions, and the values only move on human timescales.

const CONFIG_CHECK_MS = 50'u32
  ## How often the main loop compares the live config against what's in flash
  ## (a deep compare — too costly to run every pass).

proc display_backlight(brightness: int): int =
  ## LCD backlight PWM: OFF below BACKLIGHT_CUT; above it the 2.8-gamma curve
  ## mapped across the ACTIVE CUT..100 range (not raw brightness), so the screen
  ## bottoms out at a faint ~1% right at the cut and ramps to 100% at full. This
  ## lets the screen genuinely dim and makes the drop to 0 imperceptible (a 1% ->
  ## 0 step), unlike the earlier curves that floored at ~8-10% before cutting.
  if brightness < BACKLIGHT_CUT: return 0
  let x = (brightness - BACKLIGHT_CUT) * 100 div (100 - BACKLIGHT_CUT)  # 0..100
  max(1, (gamma8(x) * 100 + 127) div 255)   # never fully 0 above the cut
import icaptain/ui/[model, nav, render, lvgl]

type App* = object
  hal*: Hal
  engine*: Engine
  ui*: Ui
  prev_switches*: seq[bool]
  enc_prev_pushed: bool      ## last encoder-button state (edge detect)
  hold_fired: bool           ## a hold already fired in this press (suppress click)
  ctrl_active: bool          ## on the Controls "touch to configure" screen last tick
  exp_lo, exp_hi: seq[int]   ## per-exp min/max swing since entering Controls (detect)
  bl_last: int               ## last backlight % applied (re-apply only on change)
  charge_last: int           ## last charge-enable applied (-1 none, 0 off, 1 on)
  batt_probe_at: uint32      ## next time (ticks_ms) to start a battery-presence probe
  batt_phase: int            ## presence probe: 0 idle, 1 awaiting early read, 2 awaiting late
  batt_early_at: uint32      ## ticks_ms for the early (charger just dropped) read
  batt_late_at: uint32       ## ticks_ms for the late read
  batt_v_early: int          ## the early read, held until the late read decides the slope
  sense_at: uint32           ## next time (ticks_ms) to refresh battery % + USB-power sense
  saved_cfg: Config          ## config mirror of what's in flash (for change detect)
  cfg_save_at: uint32        ## debounce deadline for the next flash write (0 = idle)
  cfg_check_at: uint32       ## next time (ticks_ms) to compare config vs flash
  probe_sent: bool           ## Hardware-probe report already written this visit

when defined(pico):
  # Dual-core support (csource/icap_core.c). The display render loop runs on
  # core1; this (core0) runs the real-time I/O loop. See icap_core.c for the
  # concurrency model (atomicArc refcounts + render mutex + flash lockout).
  proc icap_core_init() {.importc, cdecl, header: "icap_core.h".}
  proc icap_core1_launch() {.importc, cdecl, header: "icap_core.h".}
  proc icap_core1_try_launch(): bool {.importc, cdecl, header: "icap_core.h".}
  proc icap_render_lock() {.importc, cdecl, header: "icap_core.h".}
  proc icap_render_unlock() {.importc, cdecl, header: "icap_core.h".}
  # Cross-core render signalling lives in C as volatile (icap_core.c); a plain
  # Nim global would be hoisted into a register and never seen across cores.
  proc icap_render_mark_dirty() {.importc, cdecl, header: "icap_core.h".}
  proc icap_render_epoch(): uint32 {.importc, cdecl, header: "icap_core.h".}
  proc icap_render_marks(): uint32 {.importc, cdecl, header: "icap_core.h".}
  proc icap_render_first_frame(): bool {.importc, cdecl, header: "icap_core.h".}
  proc icap_render_frame_begin() {.importc, cdecl, header: "icap_core.h".}
  proc icap_render_frame_done() {.importc, cdecl, header: "icap_core.h".}
  proc icap_render_frames(): uint32 {.importc, cdecl, header: "icap_core.h".}
  proc icap_render_last_draw_us(): uint32 {.importc, cdecl, header: "icap_core.h".}
  # Idle pacing: park each core between passes instead of spinning (icap_core.c).
  proc icap_idle_init(period_us: uint32) {.importc, cdecl, header: "icap_core.h".}
  proc icap_idle_wait() {.importc, cdecl, header: "icap_core.h".}
  proc icap_core1_wait(ms: uint32, seen_epoch: uint32) {.importc, cdecl, header: "icap_core.h".}
  proc icap_idle_wake_on_pins(mask: uint32) {.importc, cdecl, header: "icap_core.h".}

  var gApp: App                 ## the single shared App; core1 reads it to draw
  const PACE_US = 4000'u32
    ## core0 main-loop cadence when idle (parks in WFI between). Everything
    ## latency-critical wakes it sooner: USB and the encoder are IRQ-driven and
    ## the footswitch pins raise a wake-only IRQ. What's left on the cadence:
    ## radio UART polling (32-byte FIFO = ~10 ms at 31250 baud), expression
    ## pedal sampling (250 Hz) and timed UI (hold ring, popups).
  const CORE1_MAX_PARK_MS = 30'u32  ## core1 park cap (= LV_DISP_DEF_REFR_PERIOD)
  var gRenderSig: uint32        ## last frame's content signature (redraw only on change)
  var gReportedFrames: uint32   ## last draw count reported over serial (diagnostics)
  var gLastTick: uint32         ## single-core: last ms fed to lv_tick_inc
  var gDualCore: bool           ## runtime: did core1 launch? (false on a 1-core emulator)
                                ## set once in main(); selects the render path in tick().
else:
  template icap_render_lock() = discard
  template icap_render_unlock() = discard

proc boot*(board = DEFAULT_BOARD, cfg = default_config()): App =
  ## Bring the firmware up to the main screen. `board`/`cfg` are injectable so
  ## tests and the headless path can boot any descriptor without hardware.
  result.hal = Hal.init(board)
  # Persisted config (if any) overrides the passed preset/defaults (SPEC §3).
  var eff = cfg
  let blob = result.hal.flash_load()
  if blob.len > 0:
    load_config_blob(blob, eff)
  result.engine = Engine.init(eff, board)
  result.ui = Ui.init()
  result.prev_switches = newSeq[bool](board.switch_count)
  result.exp_lo = newSeq[int](eff.expression.len)
  result.exp_hi = newSeq[int](eff.expression.len)
  result.bl_last = -1          ## force the first tick to apply the backlight
  result.saved_cfg = eff       ## mirror flash — no save until the user changes it
  result.cfg_save_at = 0
  when defined(pico):
    discard  # Display bring-up is deferred until main() knows whether core1 came
             # up: dual-core brings up LVGL on core1 (icap_core1_entry); single-core
             # brings it up on core0. All LVGL calls must stay on the render core.
  else:
    if not board.is_headless:
      init_display() # LVGL bring-up (no-op on host shim / when useLvgl off)
  # NB: the backlight stays OFF here (HAL inits it off). The main loop lights it
  # right after the first frame is flushed, so boot never shows panel RAM garbage.
  result.hal.charge_enable(eff.system.battery_charging)  # STD10: GP6 active-high
  result.charge_last = (if eff.system.battery_charging: 1 else: 0)
  result.engine.send_ready_ping()

proc push_pixels(self: var App) =
  ## Map each switch's current LED color onto its NeoPixels (all 3 the same in
  ## v1, SPEC §7) and flush. In setup the switch LEDs are blanked so the panel is
  ## dark; the one exception is the live color-pick preview, where the switch
  ## being edited shows the currently-highlighted palette color (reverted the
  ## moment the pick is confirmed or cancelled — this just reads UI state).
  let off = Color(r: 0, g: 0, b: 0)
  let per = max(1, self.hal.board.leds.per_switch)
  let in_setup = self.ui.screen != SC_MAIN
  var preview_sw = -1
  var preview_col = off
  if self.ui.screen == SC_COLOR_PICK and
     self.ui.color_pick_for in {AC_SW_ON_COLOR, AC_SW_OFF_COLOR}:
    preview_sw = self.ui.edit_index
    preview_col = self.engine.config.palette.resolve_led(self.ui.sel + 1)
  # Palette screens: light ALL switches with the color under focus so the user
  # sees the real color live — the edited color on SC_COLOR_DETAIL, the
  # highlighted swatch while scrolling the SC_PALETTE grid.
  var preview_all = false
  var preview_all_col = off
  let pal_idx = (if self.ui.screen == SC_COLOR_DETAIL: self.ui.color_detail_index
                 elif self.ui.screen == SC_PALETTE: self.ui.sel + 1
                 else: 0)
  if pal_idx > 0:
    preview_all = true
    preview_all_col = self.engine.config.palette.resolve_led(pal_idx)
                          .scale_brightness(self.engine.config.system.brightness)
  for i in 0 ..< self.engine.config.switches.len:
    var col = (if preview_all: preview_all_col
               elif in_setup: off
               else: self.engine.led_color(i))
    if i == preview_sw: col = preview_col
    for p in 0 ..< per:
      self.hal.set_pixel(i * per + p, col)
  self.hal.show_pixels()

proc flush_midi(self: var App) =
  for outm in self.engine.pending:
    for port in outm.ports:
      self.hal.midi_send(outm.msg.to_bytes, port)
  self.engine.pending.setLen(0)

when defined(pico):
  proc render_sig(self: App, now: uint32): uint32 =
    ## A cheap hash of everything the current frame draws, so core1 is told to
    ## redraw ONLY when the picture would actually differ (SPEC §9: the display is
    ## secondary to the real-time path). Time-based overlays fold their VISIBLE
    ## derived state (ring fill %, popup-active) rather than raw ticks, so a
    ## static screen produces a stable signature and no redraw. Setup-screen value
    ## edits that this doesn't track are covered by an input flag in tick().
    var h = 2166136261'u32
    template mix(x: uint32) =
      h = (h xor (x)) * 16777619'u32
    # Aliases, not `let` copies: `let eng = self.engine` copies (and first zeroes)
    # the whole ~5 KB Engine every pass, which was most of this proc's cost.
    template ui: untyped = self.ui
    template eng: untyped = self.engine
    template s: untyped = self.engine.config.system
    mix(uint32(ord(ui.screen)))
    mix(uint32(ui.sel))
    mix(uint32(ord(ui.editing)) or (uint32(ui.edit_index) shl 1))
    mix(uint32(ord(ui.edit_kind)))
    mix(uint32(ui.color_detail_index))
    mix(uint32(ord(ui.color_pick_for)))
    mix(uint32(ord(ui.msg_target)))
    mix(uint32(ui.confirm_sel))
    mix(uint32(eng.battery_pct))
    mix(uint32(ord(eng.battery_present)))
    mix(uint32(ord(eng.on_usb)))
    mix(uint32(s.brightness))
    mix((uint32(ord(s.show_state))) or (uint32(ord(s.show_battery)) shl 1) or
        (uint32(ord(s.log_midi)) shl 2) or (uint32(ord(s.battery_charging)) shl 4))
    mix(eng.log.writes)
    if ui.screen == SC_MAIN and s.log_midi != LM_NONE:
      let rows = log_rows(s.show_state)
      let bottom = ui.log_view_bottom(eng.log, rows)
      mix(bottom)
      for e in eng.log.window_items(bottom, rows):   # the age column's text
        mix(age_key(now - min(now, e.ticks_ms)))
    mix(uint32(eng.enc_value))
    mix(uint32(ord(eng.push_on)))
    var swbits = 0'u32
    for i in 0 ..< eng.sw.len:
      if eng.sw[i].is_on: swbits = swbits or (1'u32 shl uint32(i and 31))
      mix(uint32(eng.sw[i].led))
    mix(swbits)
    for e in eng.exp:
      mix((uint32(ord(e.latched_on))) or (uint32(ord(e.toggle_on)) shl 1) or
          (uint32(e.last_sent) shl 2))
    if ui.hold_ring_visible(now):
      mix(0x4000_0000'u32 or uint32(int(ui.hold_progress(now) * 100)))
    if now < ui.brightness_popup_until:
      mix(0x8000_0000'u32)
    result = h

proc tick*(self: var App) =
  ## One main-loop iteration.
  self.hal.usb_task()          # pump the USB device stack (no-op on host)
  let now = self.hal.ticks_ms
  self.engine.ticks_ms = now

  # Hardware-probe action (SPEC §12b): on entering the screen, dump the board
  # report + candidate board.json to the USB serial once; switch/encoder input
  # is then echoed live (below) until the user leaves.
  if self.ui.screen == SC_PROBE:
    if not self.probe_sent:
      self.hal.serial_write(probe_report(self.hal.board))
      self.probe_sent = true
  else:
    self.probe_sent = false

  # On setup screens, input routing can structurally mutate shared seqs
  # (palette/control add or delete) that core1's draw iterates, so hold the
  # render lock across routing. On the main screen nothing structural changes, so
  # we never lock here — switch->MIDI stays lock-free and fast (SPEC §4).
  let route_guard = self.ui.screen != SC_MAIN
  if route_guard: icap_render_lock()
  when defined(pico):
    var dirty = false

  # Switch edges -> engine (only when on the main screen; in Controls setup the
  # UI consumes presses to open editors — handled by the input router below).
  let switches = self.hal.read_switches()
  for i in 0 ..< switches.len:
    if i < self.prev_switches.len and switches[i] != self.prev_switches[i]:
      when defined(pico):
        if route_guard: dirty = true   # setup-screen input the signature can't see
      if self.ui.screen == SC_CONTROLS and switches[i]:
        self.ui.open_switch_editor(i)
      elif self.ui.screen == SC_MAIN:
        self.engine.switch_edge(i, switches[i])
      elif self.ui.screen == SC_PROBE:        # live GPIO echo (SPEC §12b)
        self.hal.serial_write("probe SW" & $(i + 1) &
          (if switches[i]: " DOWN\n" else: " up\n"))
      self.prev_switches[i] = switches[i]

  # Encoder + push/hold -> UI input router (M3/M4; enabled now the display is up).
  let enc = self.hal.read_encoder()
  when defined(pico):
    if route_guard and (enc.delta != 0 or enc.presses > 0 or
        enc.pushed != self.enc_prev_pushed):
      dirty = true                       # setup-screen input the signature can't see
  if enc.delta != 0:
    if self.ui.screen == SC_MAIN:
      case self.engine.config.system.encoder_use     # "Encoder"
      of EU_BRIGHTNESS:
        self.engine.config.system.brightness =
          clamp(self.engine.config.system.brightness + enc.delta * 5, 0, 100)
        self.ui.brightness_popup_until = now + BRIGHTNESS_POPUP_MS
      of EU_LOG:
        self.ui.scroll_log(self.engine.log,
          log_rows(self.engine.config.system.show_state), enc.delta)
      of EU_MIDI:
        self.engine.encoder_rotate(enc.delta)
    elif self.ui.screen == SC_CONTROLS:
      # Controls: a turn detects the encoder — but only when it sends MIDI;
      # otherwise there's nothing to set up. (Its push still opens the editor,
      # and double-click still reaches all controls.)
      if self.engine.config.system.encoder_use == EU_MIDI:
        self.ui.open_encoder_editor()
    elif self.ui.screen == SC_PROBE:               # live echo (SPEC §12b)
      self.hal.serial_write("probe ENC " &
        (if enc.delta > 0: "+" else: "") & $enc.delta & "\n")
    else:
      self.ui.rotate(self.engine.config, enc.delta) # setup: move selection / edit
  # Encoder button: press starts a hold timer; a long hold fires setup/back, a
  # short press (release before the hold fires) is a click. Every click — single,
  # double, setup — registers on RELEASE, so an aborted press is never a click.
  if enc.pushed and not self.enc_prev_pushed:
    self.ui.begin_hold(now)
    self.hold_fired = false
  if self.ui.poll_hold(self.engine.config, now):
    self.hold_fired = true
  if (not enc.pushed) and self.enc_prev_pushed:
    # If the hold ring already appeared, the user committed to a hold gesture, so
    # an early release is an ABORT, not a click. (Capture ring state before
    # cancel_hold clears it.) The home-screen push still fires: aborting a
    # hold-to-setup should send its MIDI (click-up).
    let ring_shown = self.ui.hold_ring_visible(now)
    self.ui.cancel_hold()
    if not self.hold_fired:
      case self.ui.screen
      of SC_MAIN:
        self.engine.encoder_push(true)       # fire the push control (click-up), even if aborted
      of SC_CONTROLS:
        # Controls discovery: the double-click detector runs on release (controls_poll
        # fires the delayed single). An aborted hold is not a click.
        if not ring_shown: self.ui.controls_click(now)
      else:
        if not ring_shown: self.ui.click(self.engine.config)  # setup: normal click
  self.enc_prev_pushed = enc.pushed

  # Expression jacks -> engine (continuous send / de-chunk, SPEC §4d). In the
  # Controls "touch to configure" screen a deliberate sweep opens the exp editor.
  let in_controls = self.ui.screen == SC_CONTROLS
  for j in 0 ..< self.engine.config.expression.len:
    let raw = self.hal.read_adc(j)
    self.engine.expression_input(j, raw)
    if in_controls and j < self.exp_lo.len:
      if not self.ctrl_active:
        self.exp_lo[j] = raw; self.exp_hi[j] = raw
      else:
        self.exp_lo[j] = min(self.exp_lo[j], raw)
        self.exp_hi[j] = max(self.exp_hi[j], raw)
        if self.exp_hi[j] - self.exp_lo[j] >= EXP_DETECT_SWING:
          self.ui.open_exp_editor(j)
  self.ctrl_active = in_controls

  # Fire a delayed single-click on the Controls screen once the double window
  # passes and the button is released (so a hold-to-go-back never trips it).
  self.ui.controls_poll(now, enc.pushed)

  # Incoming MIDI -> feedback.
  for m in self.hal.midi_poll():
    self.engine.on_midi_in(m.msg, m.port)
    # No explicit dirty here: the signature captures any VISIBLE effect (switch
    # state, event-log writes), so MIDI that changes nothing on screen (e.g.
    # clock) won't force a needless redraw.
  # Anything the player did this pass (switch, pedal, encoder MIDI) snaps a
  # scrolled-back event log to the bottom; incoming MIDI alone doesn't.
  self.ui.sync_log(self.engine.log)

  if route_guard: icap_render_unlock()

  self.flush_midi()
  self.push_pixels()
  # Apply battery charge-enable (STD10 GP6) live when the setting is toggled.
  # Skipped while a presence probe is running — the probe holds GP6 low for the
  # measurement and restores it when done, so we must not re-assert it here.
  if self.batt_phase == 0:
    let ch = (if self.engine.config.system.battery_charging: 1 else: 0)
    if ch != self.charge_last:
      self.hal.charge_enable(ch == 1)
      self.charge_last = ch
  # Battery level + USB-power sense change on human timescales, but each read is a
  # burst of blocking ADC conversions (~73 x 2 us), so refresh them on a slow
  # cadence rather than every pass (the presence probe below has its own timing).
  if self.sense_at == 0 or now >= self.sense_at:
    self.engine.battery_pct = self.hal.read_battery_pct()
    self.engine.on_usb = self.hal.usb_powered()
    self.sense_at = now + SENSE_MS
  when defined(pico):
    # Battery-presence probe by DECAY SLOPE, NON-BLOCKING. Drop charge-enable and
    # read the sense node twice: an empty socket's cap bleeds steadily between the
    # reads, a real pack holds flat (see hal_pico const block). Both waits are
    # spread across ticks (never a busy sleep) so core0's loop — and ticks_ms,
    # which drives the hold ring — is never parked. Cycle: idle BATT_PROBE_MS,
    # drop charge, read at EARLY then LATE, decide, restore charge.
    case self.batt_phase
    of 0:
      if self.batt_probe_at == 0:
        # First tick: defer the first probe so the charger has time to top the
        # input cap — a probe on a cold, un-topped cap can't see the bleed and
        # would read a false "present".
        self.batt_probe_at = self.engine.ticks_ms + BATT_FIRST_PROBE_MS
      elif self.engine.ticks_ms >= self.batt_probe_at:
        self.hal.charge_enable(false)              # charger off for the measurement
        self.batt_phase = 1
        self.batt_early_at = self.engine.ticks_ms + BATT_EARLY_MS
        self.batt_late_at = self.engine.ticks_ms + BATT_LATE_MS
    of 1:
      if self.engine.ticks_ms >= self.batt_early_at:
        self.batt_v_early = self.hal.read_battery_mv()
        self.batt_phase = 2
    else:
      if self.engine.ticks_ms >= self.batt_late_at:
        let v_late = self.hal.read_battery_mv()
        self.engine.battery_present = battery_present_slope(self.batt_v_early, v_late)
        self.batt_phase = 0
        # Restore the charger to the configured state (read fresh, in case the user
        # toggled it during the probe) and keep charge_last in sync.
        let want = self.engine.config.system.battery_charging
        self.hal.charge_enable(want)
        self.charge_last = (if want: 1 else: 0)
        self.batt_probe_at = self.engine.ticks_ms + BATT_PROBE_MS
        when defined(icapBattDebug):
          self.hal.serial_write("on_usb=" & $(if self.engine.on_usb: 1 else: 0) &
            " gp26=" & $self.hal.read_gp26_mv() &
            " present=" & $(if self.engine.battery_present: 1 else: 0) &
            " charge=" & $(if self.engine.config.system.battery_charging: 1 else: 0) &
            " early=" & $self.batt_v_early & " late=" & $v_late &
            " drop=" & $(self.batt_v_early - v_late) & "\n")
  self.hal.usb_task()          # pump the USB stack again
  var frame_ready: bool
  when defined(pico):
    if gDualCore:
      # The draw runs on core1. Only light the backlight once core1 has flushed
      # its first frame, so boot never shows a pre-render panel (no static).
      frame_ready = icap_render_first_frame()
    else:
      # Single core (a 1-core emulator like rp2040js, or a device with no second
      # core): no render core to signal, so tick LVGL and draw inline on core0.
      # Same drivers/LVGL/UI as the dual-core path — only where the draw runs
      # differs — and the same redraw gate: rebuild the frame only when the
      # content signature changes or setup input set `dirty` (exactly what makes
      # core1 redraw on silicon). LVGL is still pumped every pass for animations
      # and pending invalidations. A redraw blocks core0 here (fine in the sim;
      # the whole point of dual-core on silicon is to avoid exactly that).
      let t = self.engine.ticks_ms
      if gLastTick != 0 and t > gLastTick: lv_tick_inc(t - gLastTick)
      gLastTick = t
      let sig = self.render_sig(now)
      if sig != gRenderSig:
        gRenderSig = sig
        dirty = true
      if dirty: self.ui.draw(self.engine)
      discard lv_timer_handler()
      frame_ready = true
  else:
    # Host: draw inline (LVGL shim no-ops), then light the backlight.
    self.ui.draw(self.engine)
    frame_ready = true
  if frame_ready:
    # Backlight follows brightness directly — the screen dimming (and going dark
    # below the cutoff) IS the feedback; the popup just names the value.
    let bl = display_backlight(self.engine.config.system.brightness)
    if bl != self.bl_last:
      self.hal.backlight_set(bl)
      self.bl_last = bl

  # Debounced config persistence (SPEC §3). Config-only: live switch on/off is
  # engine state, not Config, so performance never writes flash — only edits,
  # toggles and brightness changes do. The write briefly stalls USB (~40 ms), so
  # it waits until changes settle and runs at most once per CONFIG_SAVE_MS.
  # The deep Config compare is one of the costlier things in a pass, so only run
  # it every CONFIG_CHECK_MS — noise next to the 2.5 s debounce.
  if now >= self.cfg_check_at:
    self.cfg_check_at = now + CONFIG_CHECK_MS
    if self.engine.config != self.saved_cfg:
      if self.cfg_save_at == 0:
        self.cfg_save_at = now + CONFIG_SAVE_MS
      elif now >= self.cfg_save_at:
        self.hal.flash_save(config_blob(self.engine.config))
        self.saved_cfg = self.engine.config
        self.cfg_save_at = 0
    else:
      self.cfg_save_at = 0

  when defined(pico):
    if gDualCore:
      # Redraw ONLY when the rendered content actually changes: hash the frame and
      # compare to last. (Setup-screen value edits the hash can't see already set
      # `dirty` above.) This is what keeps core1 — and the render lock — idle when
      # nothing is moving, so core0's I/O and menu routing stay snappy. (Single
      # core applies the same gate inline above, so this signalling is dual-core
      # only.)
      let sig = self.render_sig(now)
      if sig != gRenderSig:
        gRenderSig = sig
        dirty = true
      if dirty:
        icap_render_mark_dirty()

    when defined(icapDrawDebug):
      # Build with -d:icapDrawDebug to stream render diagnostics over CDC serial:
      # whenever core1 finishes a frame, report cumulative draw count, that draw's
      # duration, and the mark (redraw-request) count. `marks - draws` shows
      # coalescing; `dur_us` is the real panel cost. OFF in shipping builds.
      let frames = icap_render_frames()
      if frames != gReportedFrames:
        gReportedFrames = frames
        self.hal.serial_write("draws=" & $frames & " dur_us=" &
          $icap_render_last_draw_us() & " marks=" & $icap_render_marks() & "\n")

when defined(pico):
  proc icap_core1_entry() {.exportc: "icap_core1_entry", cdecl.} =
    ## CORE1: owns LVGL + the ST7789 panel. All LVGL calls must stay on one core,
    ## so the display is brought up HERE (not in boot), then redrawn whenever
    ## core0 advances gRenderEpoch. The render lock is held for each draw so a
    ## concurrent setup edit on core0 can't realloc a seq mid-iteration.
    init_display()
    var last_drawn = not 0'u32            # sentinel: force the first frame
    var last_tick = 0'u32
    while true:
      # Feed LVGL its clock and pump its timer loop on EVERY wake. LVGL doesn't
      # own the main loop, so (like most such frameworks) it relies on a regular
      # lv_tick_inc + lv_timer_handler to advance animations and flush pending
      # invalidations. Doing this unconditionally — not only on a signature change
      # — is what makes the switch on-animation complete and a cancelled hold ring
      # actually disappear. Between wakes core1 parks (icap_core1_wait) until
      # core0 requests a redraw or LVGL's next timer is due, so a still screen
      # costs almost nothing.
      let t = gApp.engine.ticks_ms
      if last_tick != 0 and t > last_tick: lv_tick_inc(t - last_tick)
      last_tick = t
      let epoch = icap_render_epoch()
      if epoch != last_drawn:
        last_drawn = epoch
        icap_render_frame_begin()
        # Snapshot the shared state under the lock (sub-ms), then paint from the
        # COPY unlocked. Core0 takes the render lock on setup screens to route
        # input; holding it only for the copy (not the whole ~120 ms paint) keeps
        # core0 — and menu scrolling — responsive. The copy is consistent because
        # core0 mutates under the same lock; on the main screen the only live
        # writes are POD/int (log, switch state), so a torn copy is at worst one
        # garbled frame, never a UAF.
        icap_render_lock()
        var uSnap = gApp.ui
        var eSnap = gApp.engine
        icap_render_unlock()
        uSnap.draw(eSnap)
        discard lv_timer_handler()   # flush this frame BEFORE marking it ready,
        icap_render_frame_done()     # so the backlight only lights post-flush
      # Pump anims / pending invalidations, then park until the next LVGL timer
      # is due (LV_NO_TIMER_READY = none; capped so lv_tick stays fresh) or
      # core0 requests a redraw.
      let due_ms = lv_timer_handler()
      icap_core1_wait(min(due_ms, CORE1_MAX_PARK_MS), last_drawn)

proc main() =
  # Boot the Clovis Comet rig as the first-run default; boot() overlays the
  # persisted config from flash on top if the user has saved any changes.
  when defined(pico):
    gApp = boot(cfg = clovis_comet())
    icap_core_init()                      # render mutex
    # One image, two targets: launch the display loop on core1 if there IS a
    # core1 (real hardware), else fall back to rendering inline on core0 (a
    # single-core emulator like rp2040js). The probe is safe on both — see
    # icap_core1_try_launch / core1_present in csource/icap_core.c.
    gDualCore = icap_core1_try_launch()
    if not gDualCore:
      init_display()                      # single core: bring up LVGL here on core0
    icap_idle_init(PACE_US)
    var wake_mask = 0'u32                 # footswitch edges end the WFI at once
    for p in gApp.hal.board.switches:
      if p.is_known and p < 32: wake_mask = wake_mask or (1'u32 shl uint32(p))
    icap_idle_wake_on_pins(wake_mask)
    while true:
      gApp.tick()
      icap_idle_wait()                    # park until the next pace tick or any IRQ
  else:
    var app = boot(cfg = clovis_comet())
    # Host smoke run: prove the boot path + a few events, then exit.
    app.tick()
    app.engine.switch_edge(0, true)
    app.engine.switch_edge(0, false)
    app.tick()
    stdout.write "iCap'n host build booted; board=" & app.hal.board.name & "\n"
    stdout.write "events logged: " & $app.engine.log.len & "\n"

when isMainModule:
  main()
