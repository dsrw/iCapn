## UI dispatch: rotate / click / hold and the per-field edits (SPEC §8–§9g).
##
## Operates on `var Ui` + `var Config`. All value edits go through `apply_edit`
## and all activations through `activate`, both switching on the item's `act`
## tag — no closures, so this compiles small for the MCU and is fully testable.


import std/strutils
import ../core
import ../models/[config, controls, palette, midi]
import ../factory
from ../pad import PAD_CHANNEL
import ./model

const KBD_FULL = "ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-_. "
const KBD_HEX = "0123456789ABCDEF"

proc kbd_keys*(self: Ui): seq[string] =
  let base = if self.kbd.hex: KBD_HEX else: KBD_FULL
  for c in base: result.add $c
  result.add "BKSP"
  result.add "DONE"

proc palette_count(cfg: Config): int =
  cfg.palette.count + (if cfg.palette.count < PALETTE_MAX_INDEX: 1 else: 0)

# --- helpers to mutate the current edit target -----------------------------

proc cycle_send(s: var SendMode, dir: int, pages: bool) =
  ## Through the modes; the page ones only when the rig has pages.
  let n = ord(high(SendMode)) + 1
  var m = s
  for _ in 0 ..< n:
    m = SendMode((ord(m) + (if dir < 0: -1 else: 1) + n) mod n)
    if pages or m notin PAGE_MODES: break
  s = m
proc cycle_fb_led(f: var FeedbackMode, dir: int) =
  f = FeedbackMode((int(f) + dir + 3) mod 3)
proc cycle_fb_noled(f: var FeedbackMode, dir: int) =
  ## no-LED controls allow only midi|disabled (SPEC §4a).
  f = if f == FB_MIDI: FB_DISABLED else: FB_MIDI

proc fresh_channel*(self: Ui): MidiChannel =
  ## The channel a control set up on the pedal starts on: the last one set in
  ## a menu, else 1. (There's no pedal-wide default channel.)
  if self.last_channel in 1 .. 16: self.last_channel else: 1

proc bump_channel(self: var Ui, c: var MidiChannel, dir: int) =
  c = clamp(c + (if dir == 0: 1 else: dir), 1, 16)
  self.last_channel = c

# --- confirm ---------------------------------------------------------------

proc ask_confirm(self: var Ui, msg, detail: string, on_yes: ItemAct,
    on_no = AC_NONE, yes_first = false) =
  ## Ask; No is chosen first unless `yes_first` (a question whose Yes changes nothing).
  self.confirm = Confirm(msg: msg, detail: detail, on_yes: on_yes, on_no: on_no)
  self.confirm_sel = if yes_first: 0 else: 1   # (No first: a double click, or a push too many, never confirms)
  self.stack.add NavEntry(screen: SC_CONFIRM, sel: 0)

proc kept_note(self: Ui): string =
  ## What becomes of the rig played when another takes its place: saved, its
  ## copy is brought up to date first (core0's `keep_open_rig`).
  if self.saved_as >= 0: "its saved copy is updated first. "
  elif self.keeps_rigs: "Save rig first to keep it. "
  else: ""

proc run_confirm_op(self: var Ui, cfg: var Config, op: ItemAct) =
  case op
  of AC_DO_CHARGE_ON:
    cfg.system.battery_charging = true
  of AC_DO_FACTORY_RESET:
    # Everything back to the shipped defaults, the rig and the pedal's own
    # settings; the app's debounced auto-save then rewrites flash, so the
    # reset survives the next power cycle too.
    cfg = factory_rig()
    self.fresh_request = true      # (afresh, even if it was the factory rig already)
    self.stack = @[NavEntry(screen: SC_MAIN, sel: 0)]
  of AC_DO_NEW_RIG:
    # New rig, said yes to: core0 makes it (the rig it played keeps its saved
    # copy up to date first), its config comes back, and home shows it.
    self.rig_request = RQ_NEW
    self.stack = @[NavEntry(screen: SC_MAIN, sel: 0)]
  of AC_DO_SAVE_RIG, AC_DO_LOAD_RIG:
    # Core0 saves it (the config goes first) or loads it, and home says how it went.
    self.rig_request = if op == AC_DO_SAVE_RIG: RQ_SAVE else: RQ_LOAD
    self.rig_request_serial = self.saved_pick.serial
    self.stack = @[NavEntry(screen: SC_MAIN, sel: 0)]
  of AC_DO_DELETE_RIG:
    # Back to the list, which core0's next status shows without it.
    self.rig_request = RQ_DELETE
    self.rig_request_serial = self.saved_pick.serial
    if self.screen == SC_SAVED_RIG: self.pop()
  of AC_DO_OPEN_SAVED:
    self.stack.add NavEntry(screen: SC_SAVED_RIGS, sel: 0)
  of AC_DO_DELETE_COLOR:
    if cfg.palette.remove_last(): self.pop()
  of AC_DO_DELETE_PAGE:
    cfg.delete_page(self.page_pick)
    if self.screen == SC_PAGE: self.pop()
    if self.screen == SC_PAGES: self.sel = 0
  of AC_DO_UNDO_MODE:
    cfg.on_page_var(self.page, self.edit_index).send_mode = self.mode_before
  of AC_DO_MAKE_STANDARD:
    # One way: a default standard control with the same names. The rules
    # program's part for it is ignored from now on (core0 sees the flag go).
    let i = self.edit_index
    case self.edit_kind
    of EK_SWITCH:
      let old = cfg.switches[i]
      cfg.switches[i] = default_switch(uint8(i + 1))
      cfg.switches[i].label = old.label
      cfg.switches[i].channel = self.fresh_channel
    of EK_ENCODER, EK_PUSH:
      cfg.encoder = default_encoder()
      cfg.encoder.channel = self.fresh_channel
    of EK_EXP:
      cfg.expression[i] = default_expression(uint8(25 + i), EXP_CONTINUOUS)
      cfg.expression[i].channel = self.fresh_channel
  else: discard

proc confirm_choose(self: var Ui, cfg: var Config) =
  let c = self.confirm
  let yes = self.confirm_sel == 0
  self.pop()
  self.run_confirm_op(cfg, if yes: c.on_yes else: c.on_no)

# --- keyboard / color pick -------------------------------------------------

proc open_keyboard(self: var Ui, hex: bool, initial: string) =
  self.kbd = Keyboard(hex: hex, buffer: initial, sel: 0)
  self.stack.add NavEntry(screen: SC_KEYBOARD, sel: 0)

proc kbd_commit(self: var Ui, cfg: var Config) =
  ## Write the keyboard buffer back to whatever opened it (a label or a hex color).
  let buf = self.kbd.buffer
  if self.kbd.hex:
    cfg.palette.set_hue(self.color_detail_index, parse_hex(buf))
  elif self.kbd.page_name:
    if self.page_pick < cfg.pages.len: cfg.pages[self.page_pick].name = buf.strip
  elif self.kbd.group_name:
    cfg.set_group_name(self.group_pick, buf.strip)                    # empty: "Group n"
  elif self.kbd.label:
    cfg.on_page_var(self.page, self.edit_index).label = buf           # empty: the switch's number

proc kbd_activate(self: var Ui, cfg: var Config) =
  let keys = self.kbd_keys()
  let k = keys[self.kbd.sel]
  if k == "DONE":
    self.kbd_commit(cfg); self.pop()
  elif k == "BKSP":
    if self.kbd.buffer.len > 0: self.kbd.buffer.set_len(self.kbd.buffer.len - 1)
  else:
    let maxlen = if self.kbd.hex: 6 elif self.kbd.page_name: PAGE_NAME_CHARS
                 elif self.kbd.group_name: GROUP_NAME_CHARS else: self.label_chars
    if self.kbd.buffer.len < maxlen: self.kbd.buffer.add k

proc open_color_pick(self: var Ui, cfg: Config, for_act: ItemAct, cur: int) =
  self.color_pick_for = for_act
  self.stack.add NavEntry(screen: SC_COLOR_PICK, sel: max(0, cur - 1))

# --- message editor helpers (switch extra msg + system boot msg) -----------

proc msg_on_seq(cfg: var Config, self: Ui): var seq[MidiMsg] =
  ## The on-message seq the editor is targeting (lvalue into cfg).
  if self.msg_target == MT_BOOT: return cfg.system.boot_message
  return cfg.on_page_var(self.page, self.edit_index).on_messages

proc derived_off(m: MidiMsg): seq[MidiMsg] =
  ## The off-message an on-message implies (SPEC §4a): a CC's 0, a note's off, none for a PC.
  case m.kind
  of MIDI_CC: @[cc(m.channel, m.data1, 0)]
  of MIDI_NOTE_ON, MIDI_NOTE_OFF: @[note_off(m.channel, m.data1)]
  of MIDI_PROGRAM_CHANGE, MIDI_REALTIME: @[]

proc cu_derive_off(self: Ui, cfg: var Config, before: seq[MidiMsg] = @[], always = true) =
  ## Re-derive a switch's off-message from its on-message. The boot message is
  ## one-shot, so it has no off-message. A switch has one extra message each way
  ## at most (MAX_EXTRA_MESSAGES): more is the program's. Unless `always` (a new
  ## message, or its type changed), only an off-message that was the one the old
  ## on-message (`before`) implied follows: one set otherwise (in the editor: a PC,
  ## another CC) stays as it is.
  if self.msg_target != MT_SWITCH: return
  let ei = self.edit_index
  if cfg.on_page_var(self.page, ei).on_messages.len == 0: return
  if not always and (before.len == 0 or cfg.on_page_var(self.page, ei).off_messages != derived_off(before[0])):
    return
  cfg.on_page_var(self.page, ei).off_messages = derived_off(cfg.on_page_var(self.page, ei).on_messages[0])

proc cu_clear(self: Ui, cfg: var Config) =
  ## Remove the targeted message (Type = Disabled), and so the switch's others.
  cfg.msg_on_seq(self) = @[]
  if self.msg_target == MT_SWITCH: cfg.on_page_var(self.page, self.edit_index).off_messages = @[]

proc cu_ensure(self: Ui, cfg: var Config) =
  ## Guarantee one on-message to edit. A switch seeds from its CC; the boot
  ## message seeds from the Loopy resync ping.
  if cfg.msg_on_seq(self).len == 0:
    let seed =
      case self.msg_target
      of MT_SWITCH: cc(cfg.on_page_var(self.page, self.edit_index).channel,
                       cfg.on_page_var(self.page, self.edit_index).cc, 127)
      of MT_BOOT: cc(RESYNC_CHANNEL, RESYNC_CC, RESYNC_VALUE)
    cfg.msg_on_seq(self) = @[seed]
    self.cu_derive_off(cfg)

# --- value edit (rotate while editing) -------------------------------------

proc apply_edit(self: var Ui, cfg: var Config, act: ItemAct, dir: int) =
  template clampcc(v: untyped) = v = uint8(clamp(int(v) + dir, 0, 127))
  case act
  of AC_MIDI_RADIO_ID:
    cfg.system.radio_id = clamp(cfg.system.radio_id + dir, 0, 255)
  of AC_DISP_BRIGHT:
    cfg.system.brightness = clamp(cfg.system.brightness + dir * 5, 0, 100)
  of AC_RIG_OFF_LEVEL:
    cfg.system.off_level = step_level(cfg.system.off_level, dir, lo = 0)
  of AC_TEMPO_BPM:
    # From the tempo now (a tap's, a step's, a clock's), a BPM a detent: the rig's
    # tempo from here on (its config's), and now.
    let from_bpm = if self.tempo_fresh: self.tempo_bpm else: cfg.system.tempo
    self.tempo_fresh = false
    cfg.system.tempo = clamp(from_bpm + dir, MIN_BPM, MAX_BPM)
    self.tempo_bpm = cfg.system.tempo
    self.tempo_request = cfg.system.tempo
  of AC_SW_ON_LEVEL:
    template s: untyped = cfg.on_page_var(self.page, self.edit_index)
    s.on_level = step_level(s.on_level, dir)
  of AC_SW_OFF_LEVEL:
    # The rig's, then off, then its own brightness.
    template s: untyped = cfg.on_page_var(self.page, self.edit_index)
    s.off_level =
      if dir > 0: (if s.off_level < 0: 0 else: step_level(s.off_level, dir, lo = 0))
      elif s.off_level <= 0: -1
      else: step_level(s.off_level, dir, lo = 0)
  of AC_RIG_STATUS:
    let n = ord(high(StatusShow)) + 1
    cfg.system.status = StatusShow((ord(cfg.system.status) + dir + n) mod n)
  of AC_RIG_LOG:
    let n = ord(high(LogMidi)) + 1
    cfg.system.log_midi = LogMidi((ord(cfg.system.log_midi) + dir + n) mod n)
  of AC_RIG_ENC_USE:
    let n = ord(high(EncoderUse)) + 1
    cfg.system.encoder_use = EncoderUse((ord(cfg.system.encoder_use) + dir + n) mod n)
  of AC_SW_MODE:
    template s: untyped = cfg.on_page_var(self.page, self.edit_index)
    cycle_send(s.send_mode, dir, cfg.paged_rig)
    s.tempo_light = s.send_mode == SEND_TAP     # (a Tap tempo switch blinks with it, to start with)
  of AC_SW_GROUP:
    template s: untyped = cfg.on_page_var(self.page, self.edit_index)
    s.group = (s.group + (if dir < 0: -1 else: 1) + MAX_SWITCH_GROUPS + 1) mod (MAX_SWITCH_GROUPS + 1)
  of AC_SW_TO_PAGE:
    let n = cfg.page_count
    template s: untyped = cfg.on_page_var(self.page, self.edit_index)
    s.to_page = (s.to_page + (if dir < 0: -1 else: 1) + n) mod n
  of AC_SW_CHANNEL:
    # CC Channel cycle: 1..16, disabled. Wraps; leaving disabled goes back to
    # the channel the switch had. A pad's: 1..16 (it always sends its note).
    let sw = addr cfg.on_page_var(self.page, self.edit_index)
    if sw.send_mode == SEND_PAD:
      sw.channel = (int(sw.channel) - 1 + dir + 16) mod 16 + 1
    elif not sw.cc_enabled:
      sw.cc_enabled = true
    else:
      let nxt = (int(sw.channel) - 1 + dir + 17) mod 17     # 16: disabled
      if nxt == 16: sw.cc_enabled = false
      else: sw.channel = nxt + 1
    if sw.cc_enabled: self.last_channel = sw.channel
  of AC_SW_CC: clampcc(cfg.on_page_var(self.page, self.edit_index).cc)
  of AC_SW_ON_VALUE: clampcc(cfg.on_page_var(self.page, self.edit_index).on_value)
  of AC_SW_OFF_VALUE: clampcc(cfg.on_page_var(self.page, self.edit_index).off_value)
  of AC_SW_FEEDBACK: cycle_fb_led(cfg.on_page_var(self.page, self.edit_index).feedback_mode, dir)
  of AC_EN_MODE:
    cfg.encoder.mode = if cfg.encoder.mode == ENC_ABSOLUTE: ENC_RELATIVE else: ENC_ABSOLUTE
  of AC_EN_CHANNEL: self.bump_channel(cfg.encoder.channel, dir)
  of AC_EN_CC: clampcc(cfg.encoder.cc)
  of AC_EN_MIN: cfg.encoder.min = clamp(cfg.encoder.min + dir, 0, cfg.encoder.max)
  of AC_EN_MAX: cfg.encoder.max = clamp(cfg.encoder.max + dir, cfg.encoder.min, 127)
  of AC_EN_INIT: cfg.encoder.init = clamp(cfg.encoder.init + dir, cfg.encoder.min, cfg.encoder.max)
  of AC_EN_FEEDBACK: cycle_fb_noled(cfg.encoder.feedback_mode, dir)
  of AC_PU_MODE:
    cfg.push.send_mode = PushMode((int(cfg.push.send_mode) + dir + 3) mod 3)
  of AC_PU_CC: clampcc(cfg.push.cc)
  of AC_PU_FEEDBACK: cycle_fb_noled(cfg.push.feedback_mode, dir)
  of AC_EX_MODE:
    cfg.expression[self.edit_index].mode =
      ExpressionMode((int(cfg.expression[self.edit_index].mode) + dir + 4) mod 4)
  of AC_EX_CHANNEL: self.bump_channel(cfg.expression[self.edit_index].channel, dir)
  of AC_EX_CC: clampcc(cfg.expression[self.edit_index].cc)
  of AC_EX_HEEL: cfg.expression[self.edit_index].min = clamp(cfg.expression[self.edit_index].min + dir, 0, 127)
  of AC_EX_TOE: cfg.expression[self.edit_index].max = clamp(cfg.expression[self.edit_index].max + dir, 0, 127)
  of AC_EX_FEEDBACK: cycle_fb_noled(cfg.expression[self.edit_index].feedback_mode, dir)
  of AC_EX_CURVE:
    cfg.expression[self.edit_index].curve =
      ExpressionCurve((int(cfg.expression[self.edit_index].curve) + dir + 3) mod 3)
  of AC_CU_TYPE:
    # Disabled(0) / CC(1) / Program(2) / Note(3). Disabled clears the message.
    let cur = (if cfg.msg_on_seq(self).len == 0: 0
      else: (case cfg.msg_on_seq(self)[0].kind
        of MIDI_PROGRAM_CHANGE: 2
        of MIDI_NOTE_ON, MIDI_NOTE_OFF: 3
        else: 1))
    let nxt = (cur + dir + 4) mod 4
    if nxt == 0:
      self.cu_clear(cfg)
    else:
      self.cu_ensure(cfg)   # seed if none yet
      cfg.msg_on_seq(self)[0].kind =
        (case nxt
         of 2: MIDI_PROGRAM_CHANGE
         of 3: MIDI_NOTE_ON
         else: MIDI_CC)
      self.cu_derive_off(cfg)
  of AC_CU_CHANNEL:
    self.cu_ensure(cfg)
    let before = cfg.msg_on_seq(self)
    cfg.msg_on_seq(self)[0].channel = clamp(cfg.msg_on_seq(self)[0].channel + dir, 1, 16)
    self.last_channel = cfg.msg_on_seq(self)[0].channel
    self.cu_derive_off(cfg, before, always = false)
  of AC_CU_NUM:
    self.cu_ensure(cfg)
    let before = cfg.msg_on_seq(self)
    cfg.msg_on_seq(self)[0].data1 = uint8(clamp(int(cfg.msg_on_seq(self)[0].data1) + dir, 0, 127))
    self.cu_derive_off(cfg, before, always = false)
  of AC_CU_VAL:
    self.cu_ensure(cfg)
    let before = cfg.msg_on_seq(self)
    cfg.msg_on_seq(self)[0].data2 = uint8(clamp(int(cfg.msg_on_seq(self)[0].data2) + dir, 0, 127))
    self.cu_derive_off(cfg, before, always = false)
  else: discard

# --- activate (click) ------------------------------------------------------

proc skip_leading_notes*(self: var Ui, cfg: Config) =
  ## After entering a list, move the selection off any leading disabled note rows
  ## (e.g. the About header at the top of System) onto the first real item.
  let its = self.items(cfg)
  var i = 0
  while i < its.len and its[i].kind == II_NOTE: inc i
  if i < its.len: self.sel = i

proc activate(self: var Ui, cfg: var Config, it: MenuItem) =
  case it.act
  of AC_NAV_RIG: self.stack.add NavEntry(screen: SC_RIG, sel: 0)
  of AC_NAV_CONTROLS: self.stack.add NavEntry(screen: SC_CONTROLS, sel: 0)
  of AC_NAV_MIDI: self.stack.add NavEntry(screen: SC_MIDI, sel: 0)
  of AC_NAV_DISPLAY: self.stack.add NavEntry(screen: SC_DISPLAY, sel: 0)
  of AC_NAV_PALETTE: self.stack.add NavEntry(screen: SC_PALETTE, sel: 0)
  of AC_NAV_LEARN: self.stack.add NavEntry(screen: SC_LEARN_GEAR, sel: 0)
  of AC_NAV_PAGES:
    self.stack.add NavEntry(screen: SC_PAGES, sel: 0)
    self.skip_leading_notes(cfg)
  of AC_NAV_GROUPS:
    self.stack.add NavEntry(screen: SC_GROUPS, sel: 0)
    self.skip_leading_notes(cfg)
  of AC_GROUP_OPEN:
    let ns = cfg.groups_in_use
    if self.sel in 0 ..< ns.len:
      self.group_pick = ns[self.sel]
      self.stack.add NavEntry(screen: SC_GROUP, sel: 0)
  of AC_GROUP_NAME:
    self.open_keyboard(false, cfg.group_name(self.group_pick))
    self.kbd.group_name = true
  of AC_PAGE_OPEN:
    self.page_pick = self.sel
    self.stack.add NavEntry(screen: SC_PAGE, sel: 0)
  of AC_PAGE_ADD:
    let k = cfg.add_page("Page " & $(cfg.pages.len + (if cfg.pages.len == 0: 2 else: 1)))
    if k >= 0: self.sel = k
  of AC_PAGE_NAME:
    self.open_keyboard(false, cfg.page_str(self.page_pick))
    self.kbd.page_name = true
  of AC_PAGE_GO:
    self.go_page_request = self.page_pick       # (ui_core: CMD_GO_PAGE, after the config)
    self.page = self.page_pick                  # (as core0 will say)
  of AC_PAGE_UP, AC_PAGE_DOWN:
    let to = self.page_pick + (if it.act == AC_PAGE_UP: -1 else: 1)
    cfg.move_page(self.page_pick, to)
    self.page_pick = to
    if self.stack.len >= 2: self.stack[^2].sel = to   # (back lands on it)
    self.sel = max(0, self.item_row(cfg, it.act))
  of AC_PAGE_DELETE:
    self.ask_confirm("Delete this page?",
      "\"" & cfg.page_str(self.page_pick) & "\" and its switches' settings go." &
      (if cfg.pages.len == 2: " With one page left, the rig has no pages." else: ""), AC_DO_DELETE_PAGE)
  of AC_SW_SHARED:
    cfg.set_paged(self.edit_index, self.page, not cfg.switches[self.edit_index].paged)
  of AC_SW_TEMPO_LIGHT:
    template s: untyped = cfg.on_page_var(self.page, self.edit_index)
    s.tempo_light = not s.tempo_light
  of AC_NAV_TEMPO: self.stack.add NavEntry(screen: SC_TEMPO, sel: 0)
  of AC_TEMPO_CLOCK_USB: cfg.system.clock_usb = not cfg.system.clock_usb
  of AC_TEMPO_CLOCK_DIN: cfg.system.clock_din = not cfg.system.clock_din
  of AC_TEMPO_CLOCK_AIR: cfg.system.clock_air = not cfg.system.clock_air
  of AC_NAV_TUNER: self.tuner_request = true
  of AC_NAV_SYSTEM:
    self.stack.add NavEntry(screen: SC_SYSTEM, sel: 0)
    self.skip_leading_notes(cfg)   # About note sits at the top; land on first real row
  of AC_MIDI_THRU_USB: cfg.system.thru_usb = not cfg.system.thru_usb
  of AC_MIDI_USB_ROLE:
    cfg.system.usb_role = if cfg.system.usb_role == UR_GEAR: UR_COMPUTER else: UR_GEAR
  of AC_MIDI_THRU_DIN: cfg.system.thru_din = not cfg.system.thru_din
  of AC_MIDI_RADIO: cfg.system.radio_on = not cfg.system.radio_on
  of AC_MIDI_RESTART: self.restart_asked = true    # (ui_core: CMD_RESTART, after the config)
  of AC_DISP_BATTERY: cfg.system.show_battery = not cfg.system.show_battery
  of AC_RIG_SWITCHES: cfg.system.switches = not cfg.system.switches
  of AC_SYS_CHARGE:
    if cfg.system.battery_charging: cfg.system.battery_charging = false
    else: self.ask_confirm("Charge battery?",
      "Enable ONLY with NiMH rechargeable cells. Charging non-rechargeable can leak or rupture.",
      AC_DO_CHARGE_ON)
  of AC_RIG_NEW:
    self.ask_confirm("Start a new rig?",
      "The factory rig (" & FACTORY_RIG_NAME & ") takes this one's place: " & self.kept_note &
      "This pedal's own settings stay.", AC_DO_NEW_RIG)
  of AC_RIG_SAVE:
    if self.saved_as >= 0:
      self.saved_pick = SavedEntry(serial: self.saved_as, name: cfg.system.name)
      self.ask_confirm("Replace the saved rig?",
        "\"" & quoted_label(cfg.system.name) & "\" is saved already: this rig takes its place.",
        AC_DO_SAVE_RIG)
    elif not self.saved_room:
      self.ask_confirm("No room: delete one?",
        "The pedal has no room for another saved rig. Load rig lists them: pick one to delete it.",
        AC_DO_OPEN_SAVED, yes_first = true)
    else:
      self.saved_pick = SavedEntry(serial: -1, name: cfg.system.name)
      self.run_confirm_op(cfg, AC_DO_SAVE_RIG)          # a new one: nothing to ask
  of AC_RIG_LOAD:
    self.stack.add NavEntry(screen: SC_SAVED_RIGS, sel: 0)
    self.skip_leading_notes(cfg)
  of AC_SAVED_LOAD:
    self.ask_confirm("Load this rig?",
      "\"" & quoted_label(self.saved_pick.name) &
      (if self.saved_pick.serial == self.saved_as: "\" goes back to how it was saved. "
       else: "\" takes this rig's place: " & self.kept_note) &
      "This pedal's own settings stay.", AC_DO_LOAD_RIG)
  of AC_SAVED_DELETE:
    self.ask_confirm("Delete this rig?",
      "\"" & quoted_label(self.saved_pick.name) & "\" is gone from this pedal for good.", AC_DO_DELETE_RIG)
  of AC_SYS_PROBE: self.stack.add NavEntry(screen: SC_PROBE, sel: 0)
  of AC_EX_CALIBRATE:
    (self.cal_now, self.cal_lo, self.cal_hi) = (-1, -1, -1)
    self.stack.add NavEntry(screen: SC_CALIBRATE, sel: 0)
    self.skip_leading_notes(cfg)
  of AC_CAL_SAVE:
    let e = addr cfg.expression[self.edit_index]
    (e.cal_min, e.cal_max) = (self.cal_lo, self.cal_hi)
    self.pop()
  of AC_CAL_CANCEL: self.pop()
  of AC_CAL_RESET:
    let e = addr cfg.expression[self.edit_index]
    (e.cal_min, e.cal_max) = (0, JACK_FULL)
    self.pop()
  of AC_SYS_FACTORY:
    self.ask_confirm("Factory reset?",
      "The rig back to the factory rig (" & FACTORY_RIG_NAME & ") and this pedal's own settings back to the defaults. Saved rigs stay.",
      AC_DO_FACTORY_RESET)
  of AC_SW_LABEL:
    let cur = cfg.on_page_var(self.page, self.edit_index).label
    self.open_keyboard(false, if cur.len > self.label_chars: cur[0 ..< self.label_chars] else: cur)
    self.kbd.label = true
  of AC_MAKE_STANDARD:
    let slot = case self.edit_kind
      of EK_SWITCH: self.edit_index
      of EK_ENCODER, EK_PUSH: LINK_ENCODER
      of EK_EXP: LINK_PEDAL + self.edit_index
    let deps = link_names(cfg, self.links[slot])
    self.ask_confirm("Make it standard?",
      "Its advanced setup stops for good: only the editor can bring it back." &
      (if deps.len > 0: " " & deps & " depend" & (if ',' in deps: "" else: "s") &
         " on it and will stop working right."
       else: " It becomes a plain control you can set up here."),
      AC_DO_MAKE_STANDARD)
  of AC_SW_PAD: self.stack.add NavEntry(screen: SC_PAD,
      sel: cfg.on_page_var(self.page, self.edit_index).pad.linear)
  of AC_SW_CUSTOM:
    self.msg_target = MT_SWITCH
    self.stack.add NavEntry(screen: SC_CUSTOM, sel: 0)
  of AC_RIG_BOOTMSG:
    self.msg_target = MT_BOOT
    self.stack.add NavEntry(screen: SC_CUSTOM, sel: 0)
  of AC_SW_COLOR:
    self.open_color_pick(cfg, it.act, cfg.on_page_var(self.page, self.edit_index).color)
  of AC_SW_OFF_COLOR:
    let s = cfg.on_page_var(self.page, self.edit_index)
    self.open_color_pick(cfg, it.act, if s.off_color > 0: s.off_color else: s.color)
  of AC_CD_HEX:
    self.open_keyboard(true, cfg.palette.hue(self.color_detail_index).to_hex)
  of AC_CD_DELETE:
    self.ask_confirm("Remove color " & $self.color_detail_index & "?",
      "It's the last color and nothing uses it.", AC_DO_DELETE_COLOR)
  of AC_SW_MODE, AC_SW_CHANNEL, AC_SW_CC, AC_SW_ON_VALUE, AC_SW_OFF_VALUE, AC_SW_FEEDBACK,
     AC_EN_MODE, AC_EN_CHANNEL, AC_EN_CC, AC_EN_MIN, AC_EN_MAX, AC_EN_INIT,
     AC_EN_FEEDBACK, AC_PU_MODE, AC_PU_CC, AC_PU_FEEDBACK,
     AC_EX_MODE, AC_EX_CHANNEL, AC_EX_CC, AC_EX_HEEL, AC_EX_TOE, AC_EX_CURVE, AC_EX_FEEDBACK,
     AC_CU_TYPE, AC_CU_CHANNEL, AC_CU_NUM, AC_CU_VAL, AC_SW_ON_LEVEL, AC_SW_OFF_LEVEL,
     AC_MIDI_RADIO_ID, AC_DISP_BRIGHT, AC_RIG_OFF_LEVEL, AC_RIG_ENC_USE,
     AC_RIG_LOG, AC_RIG_STATUS, AC_SW_TO_PAGE, AC_SW_GROUP, AC_TEMPO_BPM:
    self.editing = true  # enter value-edit
    self.tempo_fresh = it.act == AC_TEMPO_BPM
    if it.act == AC_SW_MODE: self.mode_before = cfg.on_page_var(self.page, self.edit_index).send_mode
  else: discard ## AC_SYS_ABOUT / note rows / non-actionable items

proc finish_edit(self: var Ui, cfg: var Config) =
  ## Leave value-edit. A switch an advanced one uses, newly disabled or a pad,
  ## can't be read or set any more: say who that breaks and offer to undo.
  self.editing = false
  if self.edit_kind != EK_SWITCH or self.screen != SC_EDIT: return
  let i = self.edit_index
  let m = cfg.on_page(self.page, i).send_mode
  let its = self.items(cfg)
  if m == SEND_PAD and self.mode_before != SEND_PAD and self.sel < its.len and its[self.sel].act == AC_SW_MODE:
    cfg.on_page_var(self.page, i).channel = PAD_CHANNEL      # a pad starts on the MPK's pads' channel (PADS.md)
  if m in {SEND_DISABLED, SEND_PAD} and m != self.mode_before and
     ((self.bridged shr i) and 1) != 0:
    let by = link_names(cfg, self.links[i])
    self.ask_confirm("Keep it " & send_str(m) & "?",
      (if by.len > 0: by else: "An advanced rule") & " uses this switch, and can't once it's " &
      send_str(m) & ".", AC_NONE, AC_DO_UNDO_MODE, yes_first = true)

# --- public gesture handlers -----------------------------------------------

proc rotate*(self: var Ui, cfg: var Config, dir: int) =
  case self.screen
  of SC_KEYBOARD:
    let n = self.kbd_keys().len
    self.kbd.sel = (self.kbd.sel + dir + n) mod n
  of SC_PALETTE:
    let n = palette_count(cfg)
    self.sel = (self.sel + dir + n) mod n
  of SC_COLOR_PICK:
    let n = cfg.palette.count
    self.sel = (self.sel + dir + n) mod n
  of SC_PAD:
    self.sel = (self.sel + dir + 16) mod 16
  of SC_LEARN:
    if not self.learn.remote: self.learn.move(if dir > 0: 1 else: -1)
  of SC_CONFIRM:
    self.confirm_sel = self.confirm_sel xor 1
  else:
    if self.editing:
      let its = self.items(cfg)
      if self.sel < its.len: self.apply_edit(cfg, its[self.sel].act, dir)
    else:
      let its = self.items(cfg)
      if its.len == 0: return
      var i = self.sel
      for _ in 0 ..< its.len:
        i = (i + dir + its.len) mod its.len
        if its[i].kind != II_NOTE: break
      self.sel = i

proc click*(self: var Ui, cfg: var Config) =
  case self.screen
  of SC_KEYBOARD: self.kbd_activate(cfg)
  of SC_CONFIRM: self.confirm_choose(cfg)
  of SC_PALETTE:
    let n = cfg.palette.count
    if self.sel == n:  # the '+' tile
      if cfg.palette.append(cfg.palette.hue(n)):        # (a copy of the last, as the editor's + Color)
        self.color_detail_index = cfg.palette.count
        self.stack.add NavEntry(screen: SC_COLOR_DETAIL, sel: 0)
    else:
      self.color_detail_index = self.sel + 1
      self.stack.add NavEntry(screen: SC_COLOR_DETAIL, sel: 0)
  of SC_COLOR_PICK:
    let picked = self.sel + 1
    case self.color_pick_for
    of AC_SW_COLOR: cfg.on_page_var(self.page, self.edit_index).color = picked
    of AC_SW_OFF_COLOR:     # its own color: off follows it
      template s: untyped = cfg.on_page_var(self.page, self.edit_index)
      s.off_color = (if picked == s.color: 0 else: picked)
    else: discard
    self.pop()
  of SC_PAD:
    cfg.on_page_var(self.page, self.edit_index).pad = PadAddr.from_linear(self.sel)
    self.pop()
  of SC_CONTROL_LIST:
    if self.sel < controls_count(cfg):
      self.open_control_at(cfg, self.sel)
  of SC_LEARN_GEAR:
    let (ok, scope) = learn_scope(cfg, self.sel)
    if ok: self.open_learn(cfg, scope)
  of SC_SAVED_RIGS:
    if self.sel < self.saved.len:
      self.saved_pick = self.saved[self.sel]
      self.stack.add NavEntry(screen: SC_SAVED_RIG, sel: 0)
  of SC_LEARN: discard                  # (ui_core sends: it needs the time)
  else:
    if self.editing:
      self.finish_edit(cfg)
    else:
      let its = self.items(cfg)
      if self.sel < its.len and its[self.sel].kind != II_NOTE:
        self.activate(cfg, its[self.sel])

# --- hold gesture (SPEC §8, §10) -------------------------------------------

proc begin_hold*(self: var Ui, now_ms: uint32) =
  self.hold_active = true
  self.hold_start_ms = now_ms
  self.hold_dur_ms = if self.screen == SC_MAIN: HOLD_MS else: HOLD_BACK_MS

proc cancel_hold*(self: var Ui) = self.hold_active = false

proc hold_percent*(self: Ui, now_ms: uint32): int =
  ## 0..100 for the countdown ring. The ring stays hidden for HOLD_SHOW_DELAY (so
  ## a click never flashes it), so progress runs over the *visible* part only: it
  ## appears empty and fills just as the hold fires (total hold time unchanged).
  ## (Integer: a mirror replaying the UI must get the same ring, MIRROR.md.)
  if not self.hold_active: return 0
  let shown = int(now_ms - self.hold_start_ms) - HOLD_SHOW_DELAY
  clamp(shown * 100 div max(1, int(self.hold_dur_ms) - HOLD_SHOW_DELAY), 0, 100)

proc hold_ring_visible*(self: Ui, now_ms: uint32): bool =
  self.hold_active and (now_ms - self.hold_start_ms) >= uint32(HOLD_SHOW_DELAY)

proc fire_hold*(self: var Ui, cfg: var Config) =
  ## What holding the push does, done now: the keyboard or a confirm cancels;
  ## a value being changed stops changing (as it is); home enters setup, or
  ## while knobs are being edited there, ends that (back); anywhere else goes back. (A hold that ran its time, and the editor's
  ## button for it: SysEx INPUT 5, `IN_ENC_HOLD`.)
  self.hold_active = false
  case self.screen
  of SC_KEYBOARD, SC_CONFIRM: self.pop()
  of SC_MAIN:
    if self.knob_edit.edits: self.end_knob_edit = true
    else: self.stack.add NavEntry(screen: SC_SETUP, sel: 0)
  else:
    if self.editing: self.finish_edit(cfg)
    else: self.pop()

proc poll_hold*(self: var Ui, cfg: var Config, now_ms: uint32): bool =
  ## Call each loop. Returns true when a hold fired (so the caller can suppress
  ## the click that would otherwise follow the release).
  if not self.hold_active: return false
  if (now_ms - self.hold_start_ms) < self.hold_dur_ms: return false
  self.fire_hold(cfg)
  true

# --- main-screen event log scroll ("Encoder: scroll log") -----------------

proc config_replaced*(self: var Ui, cfg: Config) =
  ## A config uploaded over SysEx replaced the one the menus showed: leave
  ## anything half-made (a value being changed, the keyboard, a color, a
  ## confirm, a message) and keep the highlight on an item that's still there.
  ## The menus are built from the config, so the rest just shows the new one.
  self.editing = false
  self.hold_active = false
  while self.stack.len > 1 and self.screen in {SC_KEYBOARD, SC_CONFIRM, SC_COLOR_PICK,
                                                SC_COLOR_DETAIL, SC_CUSTOM, SC_PAD, SC_LEARN}:
    self.pop()                       # (MIDI learn: its list was the old rig's)
  let n = case self.screen
    of SC_PALETTE: palette_count(cfg)
    of SC_CONTROL_LIST: controls_count(cfg)
    of SC_MAIN, SC_PROBE, SC_LEARN: 0
    else: self.items(cfg).len
  if n > 0: self.sel = self.sel.clamp(0, n - 1)

proc status_band*(s: SystemConfig): bool =
  ## The home screen has a status band above the log (FIRMWARE-CHANGES 17):
  ## the status shows at rest and there's a log under it.
  s.status == SS_ALWAYS and s.log_midi != LM_NONE

proc log_rows*(s: SystemConfig): int =
  ## Lines of log visible on the main screen: fewer when the switches' cells
  ## show, and fewer again under a status band (`render.BandH`).
  if s.switches: 8 - (if s.status_band: 2 else: 0)
  else: 12 - (if s.status_band: 3 else: 0)

proc log_view_bottom*(self: Ui, log: EventLog, rows: int): uint32 =
  ## Entry number of the bottom visible log line. Following = the newest; a
  ## scrolled-back spot stays put as new entries arrive, clamped so the screen
  ## stays full and never points at entries the ring has already dropped.
  if self.log_follow or log.len <= rows: return log.writes
  let lo = log.oldest_write + uint32(rows) - 1
  clamp(self.log_bottom, lo, log.writes)

proc scroll_log*(self: var Ui, log: EventLog, rows, delta: int) =
  ## Encoder turn on the main screen: negative = back in time (counter-
  ## clockwise / up), positive = toward the newest. Reaching the newest entry
  ## resumes following.
  if log.len <= rows:
    self.log_follow = true
    return
  let lo = int64(log.oldest_write) + int64(rows) - 1
  let b = clamp(int64(self.log_view_bottom(log, rows)) + delta, lo, int64(log.writes))
  self.log_bottom = uint32(b)
  self.log_follow = b == int64(log.writes)

const
  SCROLL_FAST_MS* = 50'u32  ## a detent this soon after the last (same way) is "fast"
  SCROLL_RAMP* = 8          ## fast detents per acceleration step

proc scroll_step*(self: var Ui, now_ms: uint32, dir, page: int): int =
  ## Lines to move for one log-scroll detent. Precise by default: one line per
  ## detent, however briskly you click around. Only a sustained fast spin
  ## accelerates: after SCROLL_RAMP fast detents in a row it moves 2 lines,
  ## then 4, then a full page — never more, so nothing is skipped unseen. Any
  ## slower detent or a change of direction drops back to one line.
  let fast = dir == self.scroll_dir and self.scroll_run > 0 and
    now_ms - self.scroll_last_ms <= SCROLL_FAST_MS
  self.scroll_run = if fast: self.scroll_run + 1 else: 1
  self.scroll_dir = dir
  self.scroll_last_ms = now_ms
  let step = (self.scroll_run - 1) div SCROLL_RAMP   # 0, 1, 2, 3+
  result = case step
    of 0: 1
    of 1: 2
    of 2: 4
    else: page
  result = min(result, page)

proc sync_log*(self: var Ui, log: EventLog) =
  ## Something the player did (switch, pedal, encoder MIDI) logged a new entry:
  ## jump back to the bottom and follow. Incoming MIDI alone never moves a
  ## scrolled-back view.
  if log.local_seq != self.log_seen_local:
    self.log_seen_local = log.local_seq
    self.log_follow = true
