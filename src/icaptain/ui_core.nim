## Core1: the whole UI. Turns core0's input events into navigation and edits,
## owns the config (core0 gets a copy whenever it changes), works out the LED
## preview, and draws.
##
## The renderer draws from an `Engine`, so core1 keeps one as a view: its
## config is core1's own, and the rest (switch/pedal state, battery, the log) is
## filled in from what core0 sends. Nothing in it runs engine logic.

import std/sequtils
import ./[core, engine, xcore, rig, config_io]
import ./models/[board, config, palette, controls]
import ./ui/[model, nav, render]
import ./sysex/codec
from ./rules/knob_edit import EDIT_BLINK_MS

const
  BRIGHTNESS_POPUP_MS = 1200'u32
    ## How long the "Brightness: N%" overlay stays up after a change.
  GEAR_MODE_NOTICE* = "USB host mode\nOff: hold FS1 at power-on"
    ## Over the home screen as a pedal in gear mode starts (USB-HOST.md), for
    ## a moment: the USB mark in the title bar stays.
  GEAR_NOTICE_MS = 3000'u32
  GEAR_NAME_NOTICE_MS = 3000'u32 ## a device attached: its name
  RIG_NOTICE_MS = 2500'u32       ## a rig saved or loaded (or not): said over home
  CONFIG_CHECK_MS = 50'u32
    ## Fallback cadence for noticing a config change that no input caused.
  MENU_QUIET_MS = 2500'u32
    ## A menu left untouched this long is free for an editor's upload (`busy`).
  EXP_DETECT_SWING = 40 * JACK_FULL div 127
    ## Controls "touch to configure": a pedal must sweep this far (a third of its
    ## range, in the ADC's counts) to count, so ADC noise never opens the pedal editor.

type UiApp* = object
  ui*: Ui
  view*: Engine            ## for drawing: core1's config + core0's state
  enc_pushed: bool         ## encoder button, as of the last event
  hold_fired: bool         ## a hold already fired in this press (no click)
  ctrl_active: bool        ## sweep detection is tracking (on Controls)
  exp_lo, exp_hi: seq[int] ## per-pedal raw swing since entering Controls
  sent_fp: uint32          ## the config core0 last got (`fingerprint`: no second copy)
  cfg_check_at: uint32
  last_ui_state: UiState
  sig: uint32              ## last drawn frame's content signature
  remote: Remote           ## what a connected editor asked (core0's copy)
  shown_seq: uint32        ## the editor's last SHOW, gone to
  input_at: uint32         ## the last input, for `busy`
  tuner_said: bool         ## core0's status says the tuner's up (TUNER.md)...
  tuner_closing: bool      ## ...and its screen's been left: core0's been asked to close it
  strobe_at: uint32        ## the pass the tuner's strobe last moved

proc init*(self: var UiApp, board: Board, cfg: Config) =
  ## Built on core0 before core1 starts; core1 owns it from then on.
  var cfg = cfg
  cfg.withhold()          # (built on core0, run on core1: core0 keeps the source)
  self.ui = Ui.init(board.display.label_chars, battery = int(board.battery_adc) >= 0,
                    din = board.din.present, radio = board.radio.present,
                    radio_id = board.radio.kind != RK_BLE_MIDI, din_shared = board.din_shares_radio)
  self.view = Engine.init(cfg, board)
  self.exp_lo = new_seq[int](cfg.expression.len)
  self.exp_hi = new_seq[int](cfg.expression.len)
  self.sent_fp = cfg.fingerprint
  self.last_ui_state = UiState(screen: SC_MAIN, led_one: -1)
  self.sig = not 0'u32   # force the first frame

proc init*(_: type UiApp, board: Board, cfg: Config): UiApp =
  ## (The global's is built in place, `init(var UiApp)`: a UiApp is several
  ## KB, too big for a temporary on core0's 8 KB stack.)
  result.init(board, cfg)

proc apply_status(self: var UiApp, s: Status) =
  template v: untyped = self.view
  self.ui.bridged = s.bridge_mask
  self.ui.links = s.links
  self.ui.rules_broken = s.rules_broken
  var st = ""
  for ch in s.status_text:
    if ch == '\0': break
    st.add ch
  if st != self.ui.status_text: self.ui.status_text = st
  self.ui.status_transient = s.status_transient
  self.ui.knob_hold_sw = int(s.knob_hold_sw)
  self.ui.knob_hold_pct = int(s.knob_hold_pct)
  self.ui.knob_hold_look = int(s.knob_hold_look)
  template ke: untyped = self.ui.knob_edit
  proc str_of(a: open_array[char]): string =
    for ch in a:
      if ch == '\0': break
      result.add ch
  ke.on = s.edit_on or s.view_on
  ke.view = s.view_on and not s.edit_on
  if s.view_on and not s.edit_on:
    ke.roles.set_len(0)
    ke.sel = 0
    ke.value = int(s.edit_value); ke.lo = int(s.edit_lo); ke.hi = int(s.edit_hi)
    ke.gear = str_of(s.edit_gear)
    ke.name = str_of(s.edit_name)
    ke.names.set_len(0)
    ke.rgbs = @[int(s.edit_rgbs[0])]
  if s.edit_on:
    ke.roles.set_len(v.sw.len)
    for i in 0 ..< min(v.sw.len, MAX_SWITCHES): ke.roles[i] = int(s.edit_role[i])
    ke.sel = int(s.edit_sel)
    ke.value = int(s.edit_value); ke.lo = int(s.edit_lo); ke.hi = int(s.edit_hi)
    ke.held_rgb = int(s.edit_held_rgb)
    ke.gear = str_of(s.edit_gear)
    ke.names.set_len(0)
    ke.rgbs.set_len(0)
    for k in 0 ..< EDIT_KNOBS_MAX:
      let n = str_of(s.edit_names[k])
      if n.len == 0: break
      ke.names.add n
      ke.rgbs.add int(s.edit_rgbs[k])
    ke.name = str_of(s.edit_name)
  # Gear mode (USB-HOST.md): said over the home screen at power-on, with the
  # way back; a device attached says its name.
  let was_gear = self.ui.usb_gear
  let gear_name = str_of(s.gear_name)
  let named = gear_name.len > 0 and gear_name != self.ui.gear_name
  self.ui.usb_gear = s.usb_gear
  self.ui.pads = int(s.pads)
  self.ui.gear_on = s.gear_on
  self.ui.gear_midi = s.gear_midi
  if gear_name != self.ui.gear_name: self.ui.gear_name = gear_name
  let note = str_of(s.ctl_note)
  if note != self.ui.ctl_note: self.ui.ctl_note = note
  if s.usb_gear and not was_gear:
    self.ui.notice = GEAR_MODE_NOTICE
    self.ui.notice_until = v.ticks_ms + GEAR_NOTICE_MS
  elif s.gear_on and named:
    self.ui.notice = (if s.gear_midi: "Gear: " else: "Not MIDI: ") & gear_name
    self.ui.notice_until = v.ticks_ms + GEAR_NAME_NOTICE_MS
  # Saved rigs (rig_store.nim): Load rig's list, and how a Save or Load went.
  self.ui.keeps_rigs = s.keeps_rigs
  # The rig's tempo (Rig > Tempo shows it), and whether a MIDI clock has it.
  if not (self.ui.editing and self.ui.screen == SC_TEMPO): self.ui.tempo_bpm = int(s.tempo_bpm)
  self.ui.clock_in = s.clock_in
  self.ui.saved_more = int(s.saved_more)
  self.ui.saved_as = int(s.saved_as)
  self.ui.saved_room = s.saved_room
  let count = clamp(int(s.saved_count), 0, SAVED_MAX)
  var same = self.ui.saved.len == count
  for k in 0 ..< count:
    let nm = str_of(s.saved_name[k])
    if same and (self.ui.saved[k].serial != int(s.saved_serial[k]) or self.ui.saved[k].name != nm): same = false
    if not same:
      self.ui.saved.set_len(count)
      self.ui.saved[k] = SavedEntry(serial: int(s.saved_serial[k]), name: nm)
  if not same:
    self.ui.saved.set_len(count)
    if self.ui.screen == SC_SAVED_RIGS: self.ui.sel = clamp(self.ui.sel, 0, max(0, count - 1))
  if s.rig_note_seq != self.ui.rig_note_seen:
    self.ui.rig_note_seen = s.rig_note_seq
    let name = saved_label(v.config.system.name)
    let say = case s.rig_note
      of RN_SAVED: "Rig saved\n" & name
      of RN_LOADED: "Rig loaded\n" & name
      of RN_FULL: "No room to save it:\ndelete a saved rig"
      of RN_NOT_SAVED: "The rig couldn't\nbe saved"
      of RN_NOT_LOADED: "That rig couldn't\nbe loaded"
      of RN_NONE, RN_DELETED: ""
    if say.len > 0:
      self.ui.notice = say
      self.ui.notice_until = v.ticks_ms + RIG_NOTICE_MS
  # The tuner (TUNER.md): its screen comes up over whatever was, as core0
  # opens it, and goes as it closes (back to what was).
  v.tuner.open = s.tuner_on
  v.tuner.pc = int(s.tuner_pc)
  v.tuner.octave = int(s.tuner_octave)
  v.tuner.tenths = int(s.tuner_tenths)
  if s.tuner_on != self.tuner_said:
    self.tuner_said = s.tuner_on
    self.tuner_closing = false
    let shown = self.ui.stack.any_it(it.screen == SC_TUNER)
    if s.tuner_on and not shown:
      self.ui.editing = false
      self.ui.cancel_hold()
      self.hold_fired = false
      self.ui.push(SC_TUNER)
      self.ui.strobe = 0
    elif not s.tuner_on and shown:
      self.ui.stack.keep_it_if(it.screen != SC_TUNER)
  v.page = int(s.page)
  if v.page >= v.config.page_count: v.page = 0
  self.ui.page = v.page
  for i in 0 ..< min(v.sw.len, MAX_SWITCHES):
    v.sw[i].is_on = s.sw_on[i]
    v.sw[i].rgb = int(s.sw_rgb[i])    # -1 unless the rules program runs it (or it's a pad)
    if v.runs_rules(i):
      var l = ""
      for ch in s.sw_label[i]:
        if ch == '\0': break
        l.add ch
      if l != v.sw[i].label: v.sw[i].label = l
  v.tempo.beat = s.beat
  v.battery_pct = int(s.battery_pct)
  v.battery_present = s.battery_present
  v.on_usb = s.on_usb
  v.log.local_seq = s.local_seq

  # Controls "touch to configure": a deliberate pedal sweep opens its editor.
  if self.ui.screen == SC_CONTROLS and s.exp_raw_valid and not self.remote.editing and
     self.remote.show == SHOW_RELEASE:
    for j in 0 ..< min(self.exp_lo.len, MAX_PEDALS):
      let raw = int(s.exp_raw[j])
      if not self.ctrl_active:
        self.exp_lo[j] = raw; self.exp_hi[j] = raw
      else:
        self.exp_lo[j] = min(self.exp_lo[j], raw)
        self.exp_hi[j] = max(self.exp_hi[j], raw)
        if self.exp_hi[j] - self.exp_lo[j] >= EXP_DETECT_SWING:
          self.ui.open_exp_editor(j)
    self.ctrl_active = true
  if self.ui.screen == SC_CALIBRATE and s.exp_raw_valid and self.ui.edit_index in 0 ..< MAX_PEDALS:
    self.ui.cal_reading(int(s.exp_raw[self.ui.edit_index]))     # (the pedal rocked: its lowest and highest)

proc locked(self: UiApp): bool = self.remote.show != SHOW_RELEASE

proc busy(self: UiApp, now: uint32): bool =
  ## Someone's using the menus: a value being changed (or a name, a color, a
  ## question, MIDI Teach), or a menu touched lately. An editor's upload
  ## waits till they're done (SYSEX.md, SE_BUSY): it would end what's being
  ## set, or undo it. (An editor's own screens aren't anyone's menus.)
  if self.locked or self.remote.editing: return false
  if self.ui.editing or self.ui.screen in {SC_KEYBOARD, SC_CONFIRM, SC_COLOR_PICK, SC_COLOR_DETAIL,
                                           SC_CUSTOM, SC_PAD, SC_LEARN, SC_CALIBRATE}:
    return true
  self.ui.screen notin {SC_MAIN, SC_TUNER} and now - self.input_at < MENU_QUIET_MS

proc learn_send(self: var UiApp, now: uint32) =
  ## MIDI learn: push sends the message up (core0 sends it).
  for (m, o) in self.ui.learn.send(now):
    send_out_request OutRequest(msg: m, output: o)

proc learn_switch(self: var UiApp, sw: int, now: uint32) =
  ## MIDI learn's footswitches: back, on, send, leave.
  case role(learn.layout(self.view.board.switch_rows), sw)
  of LR_BACK: self.ui.learn.move(-1)
  of LR_NEXT: self.ui.learn.move(1)
  of LR_SEND: self.learn_send(now)
  of LR_DONE: self.ui.pop()
  of LR_NONE: discard

proc show_remote(self: var UiApp, r: Remote) =
  ## An editor's SHOW: go there as the menus would, from home (release: home).
  template cfg: untyped = self.view.config
  template ui: untyped = self.ui
  ui.editing = false
  ui.cancel_hold()
  self.hold_fired = false
  ui.stack = @[NavEntry(screen: SC_MAIN, sel: 0)]
  proc setup(ui: var Ui, act: ItemAct, s: Screen) =
    ui.stack.add NavEntry(screen: SC_SETUP, sel: max(0, setup_row(act)))
    ui.push(s)
  case r.show
  of SHOW_SETUP: ui.push(SC_SETUP)
  of SHOW_CONTROLS, SHOW_CONTROL:
    ui.setup(AC_NAV_RIG, SC_RIG)
    ui.go_to(cfg, AC_NAV_CONTROLS, SC_CONTROLS)
    ui.push(SC_CONTROL_LIST)
    if r.show == SHOW_CONTROL:
      let ns = cfg.switches.len
      let row = case r.show_kind
        of KIND_SWITCH: int(r.show_index)
        of KIND_ENCODER: ns
        of KIND_PUSH: ns + 1
        else: ns + 2 + int(r.show_index)
      if row < controls_count(cfg):
        ui.stack[^1].sel = row
        ui.open_control_at(cfg, row)
  of SHOW_DISPLAY:
    ui.setup(AC_NAV_DISPLAY, SC_DISPLAY)
  of SHOW_PALETTE:
    ui.setup(AC_NAV_RIG, SC_RIG)
    ui.go_to(cfg, AC_NAV_PALETTE, SC_PALETTE)
  of SHOW_SYSTEM:
    ui.setup(AC_NAV_SYSTEM, SC_SYSTEM)
    ui.skip_leading_notes(cfg)
  of SHOW_LEARN:
    # The editor's MIDI learn: this message (and "Sent" if it says), its gear's.
    let list = learn_list(cfg)
    let at = int(r.show_index)
    if at < list.len:
      ui.setup(AC_NAV_RIG, SC_RIG)
      ui.go_to(cfg, AC_NAV_LEARN, SC_LEARN_GEAR)   # Rig's MIDI Teach row
      ui.open_learn(cfg, list[at].gear, at, remote = true)
      if r.show_kind == 1: ui.learn.sent_until = high(uint32)
  else: discard                       # home, or released

proc on_input(self: var UiApp, ev: InputEvent) =
  ## An input, as the screen up takes it. A connected editor changes that
  ## (SYSEX.md: MODE, SHOW): editing, the UI only moves the highlight or
  ## scrolls, and only on a screen the editor locked; locked while playing,
  ## the encoder does what it's set to and nothing leads into setup.
  template cfg: untyped = self.view.config
  let at = ev.ticks_ms
  if self.ui.screen == SC_LEARN and self.ui.learn.remote:
    return                                       # the editor's MIDI learn: it drives
  if self.remote.editing or self.locked:
    let editing = self.remote.editing
    case ev.kind
    of IN_SWITCH: discard                       # core0 plays it, or nothing
    of IN_ENC_TURN:
      let delta = int(ev.delta)
      if self.ui.screen == SC_MAIN:
        if not editing and cfg.system.encoder_use == EU_BRIGHTNESS:
          cfg.system.brightness = clamp(cfg.system.brightness + delta * 5, 0, 100)
          self.ui.brightness_popup_until = at + BRIGHTNESS_POPUP_MS
        elif (editing and self.locked) or (not editing and cfg.system.encoder_use == EU_LOG):
          let rows = log_rows(cfg.system)
          let dir = (if delta > 0: 1 else: -1)
          var lines = 0
          for _ in 1 .. abs(delta): lines += self.ui.scroll_step(at, dir, rows)
          self.ui.scroll_log(self.view.log, rows, dir * lines)
      elif editing:
        if self.locked: self.ui.rotate(cfg, delta)   # never editing a value: only the highlight
      else:
        case cfg.system.encoder_use
        of EU_BRIGHTNESS:
          cfg.system.brightness = clamp(cfg.system.brightness + delta * 5, 0, 100)
          self.ui.brightness_popup_until = at + BRIGHTNESS_POPUP_MS
        of EU_LOG: self.ui.rotate(cfg, delta)
        of EU_MIDI, EU_PAGE: discard            # core0 sent the MIDI, or stepped the page
    of IN_ENC_DOWN:
      self.enc_pushed = true
    of IN_ENC_UP:
      if not editing: send_command CMD_ENCODER_PUSH   # its push control, as at home
      self.enc_pushed = false
    of IN_ENC_HOLD: discard                     # a hold never leads anywhere here
    return
  case ev.kind
  of IN_SWITCH:
    if self.ui.screen == SC_CONTROLS and ev.down:
      self.ui.open_switch_editor(int(ev.index))
    elif self.ui.screen == SC_LEARN and ev.down:
      self.learn_switch(int(ev.index), at)
  of IN_ENC_TURN:
    let delta = int(ev.delta)
    case self.ui.screen
    of SC_MAIN:
      case cfg.system.encoder_use
      of EU_BRIGHTNESS:
        cfg.system.brightness = clamp(cfg.system.brightness + delta * 5, 0, 100)
        self.ui.brightness_popup_until = at + BRIGHTNESS_POPUP_MS
      of EU_LOG:
        let rows = log_rows(cfg.system)
        let dir = (if delta > 0: 1 else: -1)
        var lines = 0
        for _ in 1 .. abs(delta): lines += self.ui.scroll_step(at, dir, rows)
        self.ui.scroll_log(self.view.log, rows, dir * lines)
      of EU_MIDI, EU_PAGE:
        discard   # core0 sent the MIDI, or stepped the page
    of SC_CONTROLS:
      # A turn detects the encoder, but only when it sends MIDI. (Its push
      # still opens the editor, and double-click still reaches all controls.)
      if cfg.system.encoder_use == EU_MIDI:
        self.ui.open_encoder_editor()
    of SC_PROBE, SC_TUNER:
      discard   # core0 echoes it; the tuner has nothing to turn
    else:
      self.ui.rotate(cfg, delta)
  of IN_ENC_DOWN:
    # A press starts the hold timer; a long hold fires setup/back, a short one
    # is a click. Every click registers on release, so an aborted press never
    # clicks.
    self.ui.begin_hold(at)
    self.hold_fired = false
    self.enc_pushed = true
  of IN_ENC_UP:
    # A hold that ran out before the release fired first.
    if self.ui.poll_hold(cfg, at): self.hold_fired = true
    # Once the hold ring has appeared, the user committed to a hold, so an early
    # release aborts rather than clicks. (The home screen's push control still
    # fires: aborting hold-to-setup sends its MIDI.)
    let ring_shown = self.ui.hold_ring_visible(at)
    self.ui.cancel_hold()
    if not self.hold_fired:
      case self.ui.screen
      of SC_MAIN:
        send_command CMD_ENCODER_PUSH
      of SC_CONTROLS:
        if not ring_shown: self.ui.controls_click(at)
      of SC_LEARN:
        if not ring_shown: self.learn_send(at)
      of SC_TUNER:
        if not ring_shown: self.ui.pop()        # (core0's told to close it: `tick`)
      else:
        if not ring_shown: self.ui.click(cfg)
    self.enc_pushed = false
  of IN_ENC_HOLD:
    # An editor's button: what a hold does, at once (no ring, no wait). A
    # press under way then lets go without a click, as after a hold.
    self.ui.fire_hold(cfg)
    self.hold_fired = true

proc led_preview(self: UiApp): UiState =
  ## What the footswitch LEDs should show. In setup they're dark, except the
  ## live previews: the color under focus on the palette screens (on every
  ## switch), and the highlighted color on the switch whose color is being
  ## picked.
  template cfg: untyped = self.view.config
  result.screen = self.ui.screen
  result.led_one = -1
  result.led_base = (if self.ui.screen in {SC_MAIN, SC_TUNER}: LB_ENGINE else: LB_OFF)
  if self.remote.show != SHOW_RELEASE:
    result.led_base = LB_ENGINE       # an editor's screen: the switches show the rig
    return
  if self.ui.screen == SC_LEARN:
    # MIDI Teach's footswitches lit as their cells on screen.
    let l = learn.layout(self.view.board.switch_rows)
    if l.down >= 0:
      result.led_base = LB_EACH
      for i in 0 ..< min(MAX_SWITCHES, cfg.switches.len):
        result.led_each[i] = learn.role_led(learn.role(l, i)).scale_brightness(cfg.system.brightness)
  if self.ui.screen == SC_COLOR_PICK and
     self.ui.color_pick_for in {AC_SW_COLOR, AC_SW_OFF_COLOR} and
     self.ui.edit_index < cfg.switches.len:
    let s = cfg.on_page(self.ui.page, self.ui.edit_index)
    let level = if self.ui.color_pick_for == AC_SW_COLOR: s.on_level
                else: s.off_shade(cfg.system.off_level).level
    result.led_one = int16(self.ui.edit_index)
    result.led_one_color = cfg.palette.led_of(shade(self.ui.sel + 1, level))
                             .scale_brightness(cfg.system.brightness)
  let pal_idx = (if self.ui.screen == SC_COLOR_DETAIL: self.ui.color_detail_index
                 elif self.ui.screen == SC_PALETTE: self.ui.sel + 1
                 else: 0)
  if pal_idx > 0:
    result.led_base = LB_ALL
    result.led_all = cfg.palette.led_of(shade(pal_idx))
                       .scale_brightness(cfg.system.brightness)

proc render_sig(self: UiApp, now: uint32): uint32 =
  ## A cheap hash of everything the frame draws, so a redraw happens only when
  ## the picture would differ. Time-based overlays fold in their visible state
  ## (ring fill %, popup up or not), not raw ticks, so a still screen is stable.
  ## Setup-screen edits this can't see force a redraw in `tick`.
  var h = 2166136261'u32
  template mix(x: uint32) =
    h = (h xor (x)) * 16777619'u32
  template ui: untyped = self.ui
  template eng: untyped = self.view
  template s: untyped = self.view.config.system
  mix(uint32(ord(ui.screen)))
  mix(uint32(ui.sel))
  mix(uint32(ui.page) or (uint32(ui.page_pick) shl 8))
  mix(uint32(ord(ui.editing)) or (uint32(ui.edit_index) shl 1))
  mix(uint32(ord(ui.edit_kind)))
  mix(uint32(ui.color_detail_index))
  mix(uint32(ord(ui.color_pick_for)))
  mix(uint32(ord(ui.msg_target)))
  mix(uint32(ui.confirm_sel))
  if ui.screen == SC_CALIBRATE:
    mix(uint32(ui.cal_now + 1)); mix(uint32(ui.cal_lo + 1)); mix(uint32(ui.cal_hi + 1))
  mix(uint32(eng.battery_pct))
  mix(uint32(ord(eng.battery_present)))
  mix(uint32(ord(eng.on_usb)))
  mix(uint32(s.brightness))
  mix(uint32(s.off_level))
  mix(uint32(ui.pads) or (uint32(ord(ui.usb_gear)) shl 2) or (uint32(ord(ui.gear_on and ui.gear_midi)) shl 3))
  mix((uint32(ord(s.switches))) or (uint32(ord(s.show_battery)) shl 1) or
      (uint32(ord(s.log_midi)) shl 2) or (uint32(ord(s.battery_charging)) shl 4) or
      (uint32(ord(s.status)) shl 5) or (uint32(ord(ui.status_transient)) shl 7))
  for ch in ui.status_text: mix(uint32(ord(ch)))
  for ch in ui.ctl_note: mix(uint32(ord(ch)))
  mix(eng.log.writes)
  mix(ui.log_view_bottom(eng.log, log_rows(s)))
  var swbits = 0'u32
  for i in 0 ..< eng.sw.len:
    if eng.sw[i].is_on: swbits = swbits or (1'u32 shl uint32(i and 31))
    # its color as it's drawn now: a pad's pulses and blinks (PADS.md)
    mix(cast[uint32](int32(look_now(eng.sw[i].rgb, eng.tempo.beat, now))))
  mix(swbits)
  if ui.hold_ring_visible(now):
    mix(0x4000_0000'u32 or uint32(ui.hold_percent(now)))
  if ui.knob_hold_sw >= 0:
    mix(0x2000_0000'u32 or uint32(ui.knob_hold_pct) or (uint32(ui.knob_hold_sw) shl 8))
    mix(uint32(ui.knob_hold_look))
  if ui.screen == SC_LEARN:
    # MIDI learn: which message, "Sent" or not, past the end or not.
    mix(0x1000_0000'u32 or uint32(ui.learn.pos) or (uint32(ord(ui.learn.done)) shl 12) or
        (uint32(ord(ui.learn.sending(now))) shl 13) or (uint32(ui.learn.count) shl 14))
  if ui.knob_edit.on:
    # Editing knobs: what the switches do, the value, and the blink's phase.
    mix(0x2000_0000'u32 or uint32(ui.knob_edit.sel) or (uint32((now div EDIT_BLINK_MS) mod 2) shl 4))
    mix(uint32(ui.knob_edit.value))
    mix(uint32(ui.knob_edit.held_rgb))
    for ch in ui.knob_edit.name: mix(uint32(ord(ch)))
    for r in ui.knob_edit.roles: mix(uint32(r))
    for ch in ui.knob_edit.gear: mix(uint32(ord(ch)))
    for n in ui.knob_edit.names:
      for ch in n: mix(uint32(ord(ch)))
    for c in ui.knob_edit.rgbs: mix(uint32(c))
  if ui.screen in {SC_RIG, SC_TEMPO}:
    mix(0x0100_0000'u32 or uint32(ui.tempo_bpm) or (uint32(ord(ui.clock_in)) shl 12))
  if ui.screen in {SC_RIG, SC_SAVED_RIGS}:
    # Saved rigs: Rig's rows, and Load rig's list (core0's, as it changes).
    mix(0x0400_0000'u32 or uint32(ord(ui.keeps_rigs)) or (uint32(ui.saved.len) shl 8) or
        (uint32(ui.saved_more) shl 16))
    for r in ui.saved:
      mix(uint32(r.serial))
      for ch in r.name: mix(uint32(ord(ch)))
  if ui.screen == SC_TUNER:
    # The tuner: the note, how far off, and where its strobe is (in pixels).
    let t = eng.tuner
    mix(0x0200_0000'u32 or uint32(t.pc + 1) or (uint32(t.octave + 1) shl 4))
    mix(cast[uint32](int32(t.tenths)))
    mix(uint32(ui.strobe div 1000))
  if now < ui.brightness_popup_until:
    mix(0x8000_0000'u32)
  if ui.notice_shown(now):
    mix(0x0800_0000'u32)
    for ch in ui.notice: mix(uint32(ord(ch)))
  h

proc tick*(self: var UiApp, now: uint32): bool =
  ## One core1 pass. True if the frame needs redrawing.
  # The log first, then the status published after it: the status's local_seq
  # is the authority (entries pushed here would bump it themselves). (The
  # clock after: a mirror's stream starts as the pass begins, with the model
  # as the last pass left it.)
  ui_link_begin(now)
  self.view.ticks_ms = now
  var uploaded: Config
  var replaced = false
  if take_uploaded_config(uploaded):
    # A config sent over SysEx replaces ours (core0 has applied and saved it),
    # whatever screen is up: it redraws with the new one. Only the pedal's own
    # settings (SETTINGS_WRITE) leave the menus as they are.
    let same = same_rig(uploaded, self.view.config)
    self.view.config = uploaded
    self.sent_fp = uploaded.fingerprint
    if not same: self.ui.config_replaced(uploaded)
    replaced = true
  if take_remote(self.remote):
    self.ui.locked = self.remote.show != SHOW_RELEASE
    if self.remote.show_seq != self.shown_seq:
      let missed = self.remote.show_seq - self.shown_seq > 1'u32
      self.shown_seq = self.remote.show_seq
      if self.remote.show == SHOW_RELEASE and self.remote.show_kind == RELEASE_STAY:
        # Released to stay: the menus carry on from here (from the screen it
        # was shown, if that SHOW and this came in one go).
        if missed and self.remote.stay_on != SHOW_RELEASE:
          var r = self.remote
          r.show = r.stay_on; r.show_kind = r.stay_kind; r.show_index = r.stay_index
          self.show_remote(r)
      else:
        self.show_remote(self.remote)
    replaced = true
  let seen_local = self.view.log.local_seq
  var e: LogEntry
  while take_log(e):
    self.view.log.push(e.kind, e.msg, e.ticks_ms)
  self.view.log.local_seq = seen_local
  var s: Status
  if take_status(s):
    self.apply_status(s)
  if self.ui.screen != SC_CONTROLS:
    self.ctrl_active = false

  # Setup-screen input the signature can't see (a value edit) forces a redraw.
  var forced = false
  var got_input = false
  var ev: InputEvent
  while take_input(ev):
    if self.ui.screen != SC_MAIN: forced = true
    self.on_input(ev)
    got_input = true
    self.input_at = now
  if self.ui.poll_hold(self.view.config, now):
    self.hold_fired = true
    forced = true
  if self.ui.screen == SC_LEARN and self.ui.learn.tick(now):
    forced = true                               # "Sent" has shown: the next one
  elif self.ui.screen != SC_LEARN and self.ui.learn.list.len > 0:
    self.ui.learn = LearnState()                # left it: its list goes (the heap is small)
  # Fire a delayed single-click on Controls once the double-click window passes
  # and the button is up (so a hold-to-go-back never trips it).
  self.ui.controls_poll(now, self.enc_pushed)
  # Anything the player did snaps a scrolled-back log to the bottom; incoming
  # MIDI alone doesn't.
  self.ui.sync_log(self.view.log)

  # Hand core0 the config when it changes: straight after input (brightness
  # should track the knob), otherwise on a slow cadence.
  if got_input or now >= self.cfg_check_at:
    self.cfg_check_at = now + CONFIG_CHECK_MS
    let fp = self.view.config.fingerprint
    if fp != self.sent_fp:
      send_config(self.view.config)
      self.sent_fp = fp
  if self.ui.end_knob_edit:
    send_command CMD_END_EDIT
    self.ui.end_knob_edit = false
  if self.ui.rig_request != RQ_NONE:            # Save, Load, Delete or New rig, once the config's gone
    let fp = self.view.config.fingerprint
    if fp != self.sent_fp:
      send_config(self.view.config)
      self.sent_fp = fp
    let cmd = case self.ui.rig_request
      of RQ_SAVE: CMD_SAVE_RIG
      of RQ_LOAD: CMD_LOAD_RIG
      of RQ_NEW: CMD_NEW_RIG
      else: CMD_DELETE_RIG
    send_command(cmd, int32(self.ui.rig_request_serial))
    self.ui.rig_request = RQ_NONE
  # The tuner: Setup's Tuner opens it; its screen left (a click, a hold, an
  # editor's SHOW) closes it. Its strobe drifts by how far off the note is.
  if self.ui.tuner_request:
    self.ui.tuner_request = false
    send_command(CMD_TUNER, 1)
  if self.tuner_said and not self.tuner_closing and not self.ui.stack.any_it(it.screen == SC_TUNER):
    self.tuner_closing = true
    send_command(CMD_TUNER, 0)
  if self.ui.screen == SC_TUNER and self.view.tuner.pc != NO_NOTE:
    self.ui.strobe = strobe_step(self.ui.strobe, self.view.tuner.tenths, now - self.strobe_at)
  self.strobe_at = now
  if self.ui.fresh_request:                     # Factory reset: afresh, once the config's gone
    self.ui.fresh_request = false
    let fp = self.view.config.fingerprint
    if fp != self.sent_fp:
      send_config(self.view.config)
      self.sent_fp = fp
    send_command CMD_AFRESH
  if self.ui.tempo_request >= 0:                # Tempo set on the pedal: now, as well as the rig's
    send_command(CMD_TEMPO, int32(self.ui.tempo_request))
    self.ui.tempo_request = -1
  if self.ui.go_page_request >= 0:              # Pages' Go to it, once the config's gone
    let fp = self.view.config.fingerprint
    if fp != self.sent_fp:
      send_config(self.view.config)
      self.sent_fp = fp
    send_command(CMD_GO_PAGE, int32(self.ui.go_page_request))
    self.ui.go_page_request = -1
  if self.ui.restart_asked:                     # "Restart now", once the config's gone
    self.ui.restart_asked = false
    let fp = self.view.config.fingerprint
    if fp != self.sent_fp:
      send_config(self.view.config)
      self.sent_fp = fp
    send_command CMD_RESTART

  var ui_now = self.led_preview
  ui_now.busy = self.busy(now)
  if ui_now != self.last_ui_state:
    send_ui_state ui_now
    self.last_ui_state = ui_now

  let sig = self.render_sig(now)
  ui_link_tick(now)   # send what this pass changed
  if sig != self.sig or forced or replaced:
    self.sig = sig
    return true

proc frame_sig*(self: UiApp): uint32 = self.sig
  ## The last drawn frame's content signature.

proc start_over*(self: var UiApp) =
  ## The next pass draws its frame whatever it shows (with `render_reset`: a
  ## mirror's stream starting).
  self.sig = not 0'u32

proc draw*(self: UiApp) =
  self.ui.draw(self.view)
