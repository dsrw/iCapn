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

proc display_backlight(brightness: int): int =
  ## LCD backlight PWM: OFF below BACKLIGHT_CUT; above it the 2.8-gamma curve
  ## mapped across the ACTIVE CUT..100 range (not raw brightness), so the screen
  ## bottoms out at a faint ~1% right at the cut and ramps to 100% at full. This
  ## lets the screen genuinely dim and makes the drop to 0 imperceptible (a 1% ->
  ## 0 step), unlike the earlier curves that floored at ~8-10% before cutting.
  if brightness < BACKLIGHT_CUT: return 0
  let x = (brightness - BACKLIGHT_CUT) * 100 div (100 - BACKLIGHT_CUT)  # 0..100
  max(1, (gamma8(x) * 100 + 127) div 255)   # never fully 0 above the cut
import icaptain/ui/[model, nav, render]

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
  saved_cfg: Config          ## config mirror of what's in flash (for change detect)
  cfg_save_at: uint32        ## debounce deadline for the next flash write (0 = idle)
  probe_sent: bool           ## Hardware-probe report already written this visit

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
      self.engine.log.push(EV_PROBE, "probe", "report -> serial", now)
      self.probe_sent = true
  else:
    self.probe_sent = false

  # Switch edges -> engine (only when on the main screen; in Controls setup the
  # UI consumes presses to open editors — handled by the input router below).
  let switches = self.hal.read_switches()
  for i in 0 ..< switches.len:
    if i < self.prev_switches.len and switches[i] != self.prev_switches[i]:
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
  if enc.delta != 0:
    if self.ui.screen == SC_MAIN:
      if self.engine.config.system.encoder_sets_brightness:
        self.engine.config.system.brightness =        # "Brightness control": the
          clamp(self.engine.config.system.brightness + enc.delta * 5, 0, 100)
        self.ui.brightness_popup_until = now + BRIGHTNESS_POPUP_MS
      else:                                            # encoder sets screen/LED
        self.engine.encoder_rotate(enc.delta)          # brightness, not a CC
    elif self.ui.screen == SC_CONTROLS:
      self.ui.open_encoder_editor()                # Controls: turn detects the encoder
    elif self.ui.screen == SC_PROBE:               # live echo (SPEC §12b)
      self.hal.serial_write("probe ENC " &
        (if enc.delta > 0: "+" else: "") & $enc.delta & "\n")
    else:
      self.ui.rotate(self.engine.config, enc.delta) # setup: move selection / edit
  # Controls screen: feed each IRQ-latched press edge to the double-click detector
  # (alias-proof — the level-based edge below can miss a fast second click at the
  # slow redraw rate). controls_poll fires the delayed single once released.
  if self.ui.screen == SC_CONTROLS:
    for _ in 0 ..< enc.presses:
      self.ui.controls_click(now)
  # Encoder button: press starts a hold timer; a long hold fires setup/back, a
  # short press (release before the hold fires) is a click.
  if enc.pushed and not self.enc_prev_pushed:
    self.ui.begin_hold(now)
    self.hold_fired = false
  if self.ui.poll_hold(self.engine.config, now):
    self.hold_fired = true
  if (not enc.pushed) and self.enc_prev_pushed:
    self.ui.cancel_hold()
    if not self.hold_fired:
      case self.ui.screen
      of SC_MAIN:
        self.engine.encoder_push(true)       # fire the push control (click-up)
      of SC_CONTROLS:
        discard                              # handled by the press-edge detector above
      else:
        self.ui.click(self.engine.config)    # setup: normal click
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

  self.flush_midi()
  self.push_pixels()
  # Apply battery charge-enable (STD10 GP6) live when the setting is toggled.
  let ch = (if self.engine.config.system.battery_charging: 1 else: 0)
  if ch != self.charge_last:
    self.hal.charge_enable(ch == 1)
    self.charge_last = ch
  self.engine.battery_pct = self.hal.read_battery_pct()
  self.hal.usb_task()          # pump again before the heavy full-screen flush
  self.ui.draw(self.engine)
  # Apply the display backlight AFTER the frame is flushed, so the very first boot
  # frame is already painted before the panel lights (no pre-render static). It
  # then follows brightness directly — the screen dimming (and going dark below
  # the cutoff) IS the feedback; the popup just names the value while readable.
  let bl = display_backlight(self.engine.config.system.brightness)
  if bl != self.bl_last:
    self.hal.backlight_set(bl)
    self.bl_last = bl

  # Debounced config persistence (SPEC §3). Config-only: live switch on/off is
  # engine state, not Config, so performance never writes flash — only edits,
  # toggles and brightness changes do. The write briefly stalls USB (~40 ms), so
  # it waits until changes settle and runs at most once per CONFIG_SAVE_MS.
  if self.engine.config != self.saved_cfg:
    if self.cfg_save_at == 0:
      self.cfg_save_at = now + CONFIG_SAVE_MS
    elif now >= self.cfg_save_at:
      self.hal.flash_save(config_blob(self.engine.config))
      self.saved_cfg = self.engine.config
      self.cfg_save_at = 0
  else:
    self.cfg_save_at = 0

proc main() =
  # Boot the Clovis Comet rig as the first-run default; boot() overlays the
  # persisted config from flash on top if the user has saved any changes.
  var app = boot(cfg = clovis_comet())
  when defined(pico):
    while true:
      app.tick()
  else:
    # Host smoke run: prove the boot path + a few events, then exit.
    app.tick()
    app.engine.switch_edge(0, true)
    app.engine.switch_edge(0, false)
    app.tick()
    stdout.write "iCap'n host build booted; board=" & app.hal.board.name & "\n"
    stdout.write "events logged: " & $app.engine.log.len & "\n"

when isMainModule:
  main()
