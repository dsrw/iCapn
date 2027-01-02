## UI navigation + screen state machine (SPEC §8–§9) — the behavioral half of
## M3, ported from the frozen `ui-prototype.html` (our clean-room UI spec).
##
## This module is pure logic: it owns the nav stack, the current selection, the
## value-edit flag, the hold-gesture timer, and it builds the `MenuItem` list
## for the current screen. It mutates a `var Config` directly. The LVGL layer
## (`ui/render.nim`) reads this state and draws it; keeping them apart means the
## whole interaction model runs and is tested on the host without a display.
##
## Encoder gestures map exactly as the prototype: rotate = move/change,
## click = enter/toggle/confirm-edit, hold = back (1 s) / enter-setup (2 s on
## main). Items carry an `act` tag (not a closure) so dispatch is allocation-free
## and MCU-friendly.

import std/strutils
import ../core

import ../models/[config, controls, palette, midi]
import ../jack_input
import ./learn

export learn


const
  LINK_ENCODER* = 16         ## `Ui.links` slots: switches 0..15, then these
  LINK_PEDAL* = 17           ## ..20, one per pedal
  LINK_COUNT* = 21
  BROKEN_HINT* = "Advanced: connect the editor"

type
  Screen* = enum
    SC_MAIN, SC_SETUP, SC_CONTROLS, SC_EDIT, SC_PAD, SC_MIDI, SC_DISPLAY,
    SC_PALETTE, SC_SYSTEM,
    SC_KEYBOARD, SC_COLOR_DETAIL,
    SC_COLOR_PICK, SC_CONFIRM, SC_PROBE, SC_CUSTOM,
    SC_CONTROL_LIST  ## scrollable list of every control (double-click on SC_CONTROLS)
    SC_LEARN_GEAR    ## MIDI learn: which gear (or all of it)
    SC_LEARN         ## MIDI learn: its messages, one at a time
    SC_RIG           ## the rig's settings (`rig.nim`); Setup's others are the pedal's own
    SC_SAVED_RIGS    ## Rig > Load rig: the saved rigs, by name (rig_store.nim)
    SC_SAVED_RIG     ## ...one of them: load it, or delete it
    SC_PAGES         ## Rig > Pages: the rig's pages, and Add page
    SC_PAGE          ## ...one of them: its name, go to it, move it, delete it
    SC_TUNER         ## the tuner (TUNER.md): over whatever was up; closing it goes back there
    SC_GROUPS        ## Rig > Groups: the exclusive groups a switch is in, by name
    SC_GROUP         ## ...one of them: its name, and its switches
    SC_CALIBRATE     ## an expression pedal's Calibrate: rocked heel to toe, then Save (`jack_input.nim`)
    SC_TEMPO         ## Rig > Tempo: the rig's tempo, and where it sends MIDI clock

  EditKind* = enum EK_SWITCH, EK_ENCODER, EK_PUSH, EK_EXP

  ItemAct* = enum
    ## Every selectable/editable element, so click/rotate dispatch without
    ## closures. Grouped by screen.
    AC_NONE
    # setup top level: the rig, then the pedal's own
    AC_NAV_RIG, AC_NAV_MIDI, AC_NAV_DISPLAY, AC_NAV_SYSTEM, AC_NAV_TUNER
    # the rig
    AC_NAV_CONTROLS, AC_NAV_LEARN, AC_NAV_PALETTE,
    AC_RIG_SWITCHES, AC_RIG_STATUS, AC_RIG_LOG, AC_RIG_OFF_LEVEL, AC_RIG_ENC_USE,
    AC_RIG_BOOTMSG, AC_RIG_NEW, AC_RIG_SAVE, AC_RIG_LOAD, AC_NAV_PAGES, AC_NAV_GROUPS, AC_NAV_TEMPO
    # the tempo (Rig > Tempo)
    AC_TEMPO_BPM, AC_TEMPO_CLOCK_USB, AC_TEMPO_CLOCK_DIN, AC_TEMPO_CLOCK_AIR
    # pages (Rig > Pages, then one)
    AC_PAGE_OPEN, AC_PAGE_ADD, AC_PAGE_NAME, AC_PAGE_GO, AC_PAGE_UP, AC_PAGE_DOWN, AC_PAGE_DELETE
    # groups (Rig > Groups, then one)
    AC_GROUP_OPEN, AC_GROUP_NAME
    # a saved rig (Load rig's list, then one)
    AC_SAVED_OPEN, AC_SAVED_LOAD, AC_SAVED_DELETE
    # midi
    AC_MIDI_THRU_USB, AC_MIDI_THRU_DIN, AC_MIDI_RADIO,
    AC_MIDI_RADIO_ID, AC_MIDI_USB_ROLE, AC_MIDI_RESTART
    # display
    AC_DISP_BRIGHT, AC_DISP_BATTERY
    # system
    AC_SYS_CHARGE, AC_SYS_FACTORY, AC_SYS_PROBE, AC_SYS_ABOUT
    # switch editor
    AC_SW_LABEL, AC_SW_MODE, AC_SW_PAD, AC_SW_CHANNEL, AC_SW_CC, AC_SW_ON_VALUE,
    AC_SW_OFF_VALUE, AC_SW_CUSTOM,
    AC_SW_FEEDBACK, AC_SW_COLOR, AC_SW_ON_LEVEL, AC_SW_OFF_LEVEL, AC_SW_OFF_COLOR,
    AC_SW_SHARED, AC_SW_TO_PAGE, AC_SW_GROUP, AC_SW_TEMPO_LIGHT
    # an advanced control (set up in the advanced editor): it can only be made standard
    AC_MAKE_STANDARD
    # extra-message editor: one optional CC/PC/Note message, OFF auto-derived
    AC_CU_TYPE, AC_CU_CHANNEL, AC_CU_NUM, AC_CU_VAL
    # encoder editor
    AC_EN_MODE, AC_EN_CHANNEL, AC_EN_CC, AC_EN_MIN, AC_EN_MAX,
    AC_EN_INIT, AC_EN_FEEDBACK
    # push editor
    AC_PU_MODE, AC_PU_CC, AC_PU_FEEDBACK, AC_PU_NOTE
    # expression editor
    AC_EX_MODE, AC_EX_CHANNEL, AC_EX_CC, AC_EX_HEEL, AC_EX_TOE, AC_EX_CURVE, AC_EX_FEEDBACK, AC_EX_CALIBRATE
    # an expression pedal's Calibrate
    AC_CAL_SAVE, AC_CAL_CANCEL, AC_CAL_RESET
    # color detail
    AC_CD_HEX, AC_CD_DELETE
    # confirm outcomes / nested ops (not shown as list items)
    AC_DO_CHARGE_ON, AC_DO_DELETE_COLOR, AC_DO_FACTORY_RESET,
    AC_DO_MAKE_STANDARD
    AC_DO_UNDO_MODE
    AC_DO_NEW_RIG, AC_DO_SAVE_RIG, AC_DO_LOAD_RIG, AC_DO_DELETE_RIG,
    AC_DO_OPEN_SAVED     ## no room to save: Load rig's list, to delete one
    AC_DO_DELETE_PAGE

  ItemKind* = enum II_NAV, II_TOGGLE, II_VALUE, II_COLOR, II_ACTION, II_NOTE

  MenuItem* = object
    label*: string
    kind*: ItemKind
    act*: ItemAct
    value*: string         ## rendered value text (II_VALUE)
    toggle_on*: bool       ## II_TOGGLE
    color_index*: int      ## II_COLOR
    editable*: bool        ## II_VALUE that enters value-edit on click
    openable*: bool        ## shows a '>' chevron

  NavEntry* = object
    screen*: Screen
    sel*: int

  Confirm* = object
    msg*, detail*: string
    on_yes*, on_no*: ItemAct  ## reused act tags as callbacks; AC_NONE = nothing

  Keyboard* = object
    hex*: bool
    label*: bool             ## editing a switch's label (up to the board's
                             ## `label_chars`, may be empty)
    page_name*: bool         ## editing a page's name (`PAGE_NAME_CHARS`)
    group_name*: bool        ## editing a group's name (`GROUP_NAME_CHARS`)
    buffer*: string
    sel*: int

  MsgTarget* = enum
    MT_SWITCH   ## the message editor is editing a switch's extra/custom message
    MT_BOOT     ## ... the system boot message

  RigRequest* = enum
    ## What the menus ask core0 to do with saved rigs (`ui_core` sends it).
    RQ_NONE, RQ_SAVE, RQ_LOAD, RQ_DELETE, RQ_NEW

  SavedEntry* = object
    ## A saved rig as Load rig lists it (core0's, through the status).
    serial*: int                 ## its serial (`rig_store`)
    name*: string

  KnobEditView* = object
    ## Core0's knob editing (FIRMWARE-CHANGES 32), as the home screen shows it.
    on*: bool
    view*: bool          ## ...only shown: a controller turned a knob (CONTROLLERS.md); no roles,
                         ## and nothing on the pedal changes mode
    roles*: seq[int]     ## per switch: 0 nothing, 1 the held switch, 2 down, 3 up, 4 + k knob k
    sel*: int            ## the selected knob
    value*, lo*, hi*: int
    held_rgb*: int       ## the held switch's color (its LED's), 0xRRGGBB
    gear*: string        ## the selected knob's gear ("" if unknown) and name
    name*: string
    names*: seq[string]  ## every knob's short name, for the knob switches' labels
    rgbs*: seq[int]      ## ...and color, 0xRRGGBB

  Ui* = object
    stack*: seq[NavEntry]
    editing*: bool             ## value-edit active
    edit_kind*: EditKind
    edit_index*: int
    msg_target*: MsgTarget     ## what SC_CUSTOM is currently editing
    color_detail_index*: int   ## 1-based palette index being edited
    color_pick_for*: ItemAct   ## which field a color pick writes back to
    label_chars*: int          ## the board's label length (the label keyboard's limit)
    has_battery*, has_din*, has_radio*, radio_id*: bool
      ## What the board has, so its menus list only those settings (as the editor's
      ## `pedal_setting_rows`): a battery, DIN, a radio, and one with an ID to pick.
    last_channel*: int         ## the channel last set in a menu (RAM only; 0 = none
                               ## yet): what a control set up here starts on
    confirm*: Confirm
    confirm_sel*: int          ## 0 = Yes, 1 = No
    kbd*: Keyboard
    # hold gesture
    hold_active*: bool
    hold_start_ms*: uint32
    hold_dur_ms*: uint32
    # Controls screen: single-click (encoder push editor) vs double-click (list)
    ctrl_click_pending*: bool
    ctrl_click_at*: uint32
    # transient "Brightness: N%" overlay: shown on the main screen until this ms
    brightness_popup_until*: uint32
    usb_gear*: bool            ## USB is the host of a MIDI device (gear mode) since power-on
    pads*: int                 ## the rig's controllers (CONTROLLERS.md): 0 none played, 1 not all answering, 2 all answering
    gear_on*, gear_midi*: bool ## ...a device is attached; it has MIDI
    gear_name*: string         ## ...its name ("" till read)
    ctl_note*: string          ## a controller come or gone ("MiniLab 3 disconnected"), in the hint's place ("" none)
    notice*: string            ## a message over the home screen (gear mode at power-on,
    notice_until*: uint32      ## a device attached), shown till then
    restart_asked*: bool       ## "Restart now": core1 asks core0 (CMD_RESTART)
    # main-screen event log scroll ("Encoder scroll: log")
    log_follow*: bool          ## pinned to the newest entry (auto-scrolls)
    log_bottom*: uint32        ## when not following: entry number of the bottom line
    log_seen_local*: uint32    ## EventLog.local_seq last seen (see sync_log)
    scroll_last_ms*: uint32    ## time of the last log-scroll detent
    scroll_dir*: int           ## its direction (-1 / +1)
    scroll_run*: int           ## consecutive fast detents so far (acceleration)
    bridged*: uint32           ## standard switches a running rules program uses (bit per switch)
    links*: array[LINK_COUNT, uint32]
      ## per control (`LINK_ENCODER`, `LINK_PEDAL`): for a standard switch, the
      ## advanced controls that use it; for an advanced control, the ones that
      ## depend on it. Bits in the same layout.
    rules_broken*: bool        ## advanced controls with no program to run them
    locked*: bool              ## a connected editor showed this screen and holds it (SHOW)
    status_text*: string       ## the home screen's status (core0's, FIRMWARE-CHANGES 18)
    status_transient*: bool    ## ...a knob or page changing, not the rig at rest
    knob_hold_sw*: int         ## a switch held toward knob editing, its ring shown (-1: none)
    knob_hold_pct*: int        ## ...how full, 0..100
    knob_hold_look*: int       ## ...its color lit (`pack_look`), -1: none (the accent)
    mode_before*: SendMode     ## a switch's mode when its Mode edit began
    knob_edit*: KnobEditView   ## a switch's knobs being edited from the footswitches
    end_knob_edit*: bool       ## a hold on home while they are: back out of it (`ui_core` tells core0)
    learn*: LearnState         ## MIDI learn's walkthrough (SC_LEARN)
    keeps_rigs*: bool          ## the pedal keeps saved rigs (else no Save rig nor Load rig)
    saved*: seq[SavedEntry]    ## the saved rigs, by name (core0's; the first SAVED_MAX)
    saved_more*: int           ## ...and how many more it keeps, not listed
    saved_as*: int             ## the serial of the saved rig with this rig's name (-1: none)
    saved_room*: bool          ## there's room for another
    saved_pick*: SavedEntry    ## the one picked in Load rig (SC_SAVED_RIG)
    rig_note_seen*: uint8      ## core0's last saved-rig outcome, said
    rig_request*: RigRequest   ## a Save, Load, Delete or New rig for core0 (`ui_core` sends it, after the config)
    rig_request_serial*: int   ## ...the saved rig's serial
    page*: int                 ## the page the pedal's on (core0's): Controls edits its switches
    page_pick*: int            ## the page Pages opened (SC_PAGE)
    group_pick*: int           ## the group Groups opened (SC_GROUP: 1..MAX_SWITCH_GROUPS)
    tempo_bpm*: int            ## the rig's tempo now (core0's status says)
    clock_in*: bool            ## ...a MIDI clock coming in has it
    tempo_request*: int        ## a tempo set on the pedal, for core0 (`ui_core` sends it; -1: none)
    tempo_fresh*: bool         ## Tempo's edit just opened: its first turn starts from the tempo now
    din_shared*: bool          ## DIN and wireless are one wire (the STD10): Clock out's DIN is both
    go_page_request*: int      ## a page for core0 to go to (`ui_core` sends it, after the config; -1: none)
    fresh_request*: bool       ## Factory reset: core0 starts the rig afresh, what it kept of
                               ## its state dropped (`ui_core` sends it, after the config)
    tuner_request*: bool       ## Setup's Tuner: core0 opens it (`ui_core` sends it); its screen comes
                               ## with core0's status, as from a switch
    cal_now*, cal_lo*, cal_hi*: int
                               ## Calibrate (SC_CALIBRATE): the jack's reading, its lowest and highest since
                               ## (the ADC's counts, core0's status; -1: none yet)
    strobe*: int               ## the tuner's strobe: where its pattern is (thousandths of a pixel),
                               ## moved each pass by how far off the note is (`ui_core`)


proc edits*(k: KnobEditView): bool = k.on and not k.view
  ## A switch's knobs are being edited (not a controller's turn only shown).

proc init*(_: typedesc[Ui], label_chars = 4, battery = true, din = true, radio = true,
           radio_id = true, din_shared = false): Ui =
  ## `label_chars`: the board's (`display.label_chars`; 4 on the STD10); the rest,
  ## what it has (`Ui.has_battery`, …).
  result.stack = @[NavEntry(screen: SC_MAIN, sel: 0)]
  (result.has_battery, result.has_din, result.has_radio) = (battery, din, radio)
  result.radio_id = radio and radio_id
  result.din_shared = din_shared
  result.log_follow = true
  result.label_chars = max(1, label_chars)
  result.knob_hold_sw = -1
  result.knob_hold_look = -1
  result.go_page_request = -1
  result.tempo_request = -1
  result.tempo_bpm = DEFAULT_BPM

proc notice_shown*(self: Ui, now: uint32): bool =
  ## The home screen's notice is up (gear mode at power-on, a device attached).
  self.stack[^1].screen == SC_MAIN and self.notice.len > 0 and now < self.notice_until

proc top*(self: Ui): NavEntry = self.stack[^1]
proc screen*(self: Ui): Screen = self.stack[^1].screen
proc `sel=`*(self: var Ui, v: int) = self.stack[^1].sel = v
proc sel*(self: Ui): int = self.stack[^1].sel

proc push*(self: var Ui, s: Screen) = self.stack.add NavEntry(screen: s, sel: 0)
proc pop*(self: var Ui) =
  if self.stack.len > 1: discard self.stack.pop()

# --- item builders ---------------------------------------------------------

const SETUP_ITEMS* = [
  # The rig (`rig.nim`: what goes with it to the editor and to another pedal),
  # then the pedal's own settings (`PEDAL_SETTINGS`), which stay with it.
  (AC_NAV_RIG, "Rig"), (AC_NAV_MIDI, "MIDI"),
  (AC_NAV_DISPLAY, "Display"), (AC_NAV_SYSTEM, "System"), (AC_NAV_TUNER, "Tuner")]

proc nav_item(act: ItemAct, label: string): MenuItem =
  MenuItem(label: label, kind: II_NAV, act: act, openable: true)

proc toggle_item(act: ItemAct, label: string, on: bool): MenuItem =
  MenuItem(label: label, kind: II_TOGGLE, act: act, toggle_on: on)

proc value_item(act: ItemAct, label, value: string, editable = true,
    openable = false): MenuItem =
  MenuItem(label: label, kind: II_VALUE, act: act, value: value,
    editable: editable, openable: openable)

proc color_item(act: ItemAct, label: string, idx: int): MenuItem =
  MenuItem(label: label, kind: II_COLOR, act: act, color_index: idx,
    openable: true)

proc action_item(act: ItemAct, label: string): MenuItem =
  MenuItem(label: label, kind: II_ACTION, act: act, openable: true)

proc note_item(label: string, value = ""): MenuItem =
  MenuItem(label: label, kind: II_NOTE, act: AC_NONE, value: value)

proc chan_str(c: MidiChannel): string = $int(c)

const PAGE_NAME_CHARS* = 12
  ## The longest page name the keyboard makes.

proc more_rows*(self: Ui): int =
  ## Load rig's note of the saved rigs it doesn't list (0 or 2 rows).
  if self.saved_more > 0: 2 else: 0

proc saved_label*(name: string): string =
  ## A saved rig's name as the menus show it.
  if name.len > 0: name else: "No name"

const QUOTED_NAME_MAX* = 24   ## characters of a rig's name a confirm quotes (it wraps: no room to measure)

proc quoted_label*(name: string): string =
  ## A rig's name as a confirm's text quotes it: `saved_label`, cut to
  ## QUOTED_NAME_MAX characters and "..." when longer.
  let s = saved_label(name)
  var i, n = 0
  while i < s.len:
    if n == QUOTED_NAME_MAX: return s[0 ..< i].strip(leading = false) & "..."
    let b = s[i].uint8
    i += (if b < 0xC0: 1 elif b < 0xE0: 2 elif b < 0xF0: 3 else: 4)
    inc n
  s

proc log_midi_str*(l: LogMidi): string =
  case l
  of LM_IN: "received"
  of LM_OUT: "sent"
  of LM_BOTH: "both"           # "sent and received" doesn't fit while editing (bold 18)
  of LM_NONE: "off"

proc status_str*(s: StatusShow): string =
  case s
  of SS_ALWAYS: "always"
  of SS_CHANGES: "on change"    # "when it changes" doesn't fit while editing
  of SS_OFF: "off"

proc enc_use_str*(u: EncoderUse): string =
  case u
  of EU_BRIGHTNESS: "brightness"
  of EU_LOG: "scroll log"
  of EU_MIDI: "send MIDI"
  of EU_PAGE: "page"

proc follows_str(f: FeedbackMode, led = false): string =
  ## "Follows the gear": yes (its state from what the gear sends back), no (its own), and
  ## for a switch, no LED at all.
  case f
  of FB_MIDI: "yes"
  of FB_AUTO: "no"
  of FB_DISABLED: (if led: "no LED" else: "no")

proc level_str*(level: int): string = $max(level, 0) & "%"
  ## A brightness: 0% too (never "off": Off brightness reads "0%").

proc off_level_str*(level, rig: int): string =
  ## A switch's off brightness: the rig's, 0%, or its own.
  if level < 0: "rig's " & level_str(rig) else: level_str(level)
proc send_str*(s: SendMode): string =
  case s
  of SEND_NEXT_PAGE: "next page"
  of SEND_PREV_PAGE: "prev page"
  of SEND_GO_PAGE: "go to page"
  of SEND_TAP: "tap tempo"
  else: ($s)[5 .. ^1].to_lower_ascii

proc members_str*(ms: seq[int]): string =
  ## A group's switches as a note says them: "FS1, FS4"; more than three, "FS1, FS2 +3".
  var names: seq[string]
  for i in ms: names.add "FS" & $(i + 1)
  if names.len == 0: "none"
  elif names.len <= 3: names.join(", ")
  else: names[0 .. 1].join(", ") & " +" & $(names.len - 2)

proc page_str*(cfg: Config, p: int): string =
  ## A page as the menus name it.
  let n = cfg.page_name(p)
  if n.len > 0: n else: "Page " & $(p + 1)

proc link_names*(cfg: Config, mask: uint32): string =
  ## "DRV, Footswitch 4": the controls in a `links` mask, a switch by its
  ## label where it has one.
  var names: seq[string]
  for b in 0 ..< LINK_COUNT:
    if ((mask shr b) and 1) == 0: continue
    if b < LINK_ENCODER:
      if b < cfg.switches.len:
        let s = cfg.switches[b]
        names.add(if s.label.len > 0: s.label else: "Footswitch " & $(b + 1))
    elif b == LINK_ENCODER: names.add "Encoder"
    elif b - LINK_PEDAL < cfg.expression.len: names.add "Expression pedal " & $(b - LINK_PEDAL + 1)
  names.join(", ")

proc advanced_items(result: var seq[MenuItem]) =
  ## What's left of an advanced control's settings: it's set up elsewhere.
  result.add note_item("Set up in the editor")
  result.add note_item("(web or app)")
  result.add action_item(AC_MAKE_STANDARD, "Make standard...")

proc switch_items(self: Ui, cfg: Config): seq[MenuItem] =
  let s = cfg.on_page(self.page, self.edit_index)
  result.add value_item(AC_SW_LABEL, "Label",
    (if s.label.len > 0: s.label else: "none"), editable = false, openable = true)
  if s.advanced:
    advanced_items(result)
    return
  if ((self.bridged shr self.edit_index) and 1) != 0:
    let by = link_names(cfg, self.links[self.edit_index])
    result.add note_item("Used by " & (if by.len > 0: by else: "a MIDI rule"))
  if cfg.paged_rig:
    result.add toggle_item(AC_SW_SHARED, "Same on every page", not cfg.switches[self.edit_index].paged)
  result.add value_item(AC_SW_MODE, "Mode", send_str(s.send_mode))
  if s.send_mode in QUIET_MODES:
    # A page or tuner switch sends nothing: which page, and its colors (Go to
    # page: lit on its page, off elsewhere; the tuner's lit while it's up).
    if s.send_mode == SEND_GO_PAGE:
      result.add value_item(AC_SW_TO_PAGE, "Page", cfg.page_str(s.to_page))
    result.add color_item(AC_SW_COLOR, "Color", s.color)
    result.add value_item(AC_SW_ON_LEVEL, "On brightness", level_str(s.on_level))
    if s.send_mode in {SEND_GO_PAGE, SEND_TUNER}:
      result.add value_item(AC_SW_OFF_LEVEL, "Off brightness", off_level_str(s.off_level, cfg.system.off_level))
      if s.off_level != 0:
        result.add color_item(AC_SW_OFF_COLOR, "Off color",
                              if s.off_color > 0: s.off_color else: s.color)
    if s.color > 0: result.add toggle_item(AC_SW_TEMPO_LIGHT, "Blink with tempo", s.tempo_light)
    return
  if s.send_mode == SEND_PAD:
    # A pad (PADS.md): which pad (its note), and the channel it sends on. Its
    # light is the host's, so there are no colors.
    result.add value_item(AC_SW_PAD, "Pad", s.pad.label, editable = false, openable = true)
    result.add value_item(AC_SW_CHANNEL, "Channel", chan_str(s.channel))
    return
  if s.send_mode != SEND_DISABLED:
    result.add value_item(AC_SW_CHANNEL, "CC Channel",
      (if s.cc_enabled: chan_str(s.channel)
       else: "disabled"))
    if s.cc_enabled:
      result.add value_item(AC_SW_CC, "CC", $int(s.cc))
      result.add value_item(AC_SW_ON_VALUE, "On value", $int(s.on_value))
      result.add value_item(AC_SW_OFF_VALUE, "Off value", $int(s.off_value))
    # With the CC disabled, the extra message IS the switch's only message.
    let msg_label = (if s.cc_enabled: "Extra message" else: "Custom message")
    result.add value_item(AC_SW_CUSTOM, msg_label,
      (if s.on_messages.len > 0: s.on_messages[0].short_token else: "disabled"),
      editable = false, openable = true)
  if s.send_mode in {SEND_TOGGLE, SEND_MOMENTARY}:
    # An exclusive group: turned on, it turns the others in it off.
    result.add value_item(AC_SW_GROUP, "Group", (if s.group > 0: cfg.group_name(s.group) else: "none"))
  result.add value_item(AC_SW_FEEDBACK, "Follows the gear", follows_str(s.feedback_mode, led = true))
  if s.feedback_mode != FB_DISABLED:
    result.add color_item(AC_SW_COLOR, "Color", s.color)
    result.add value_item(AC_SW_ON_LEVEL, "On brightness", level_str(s.on_level))
    result.add value_item(AC_SW_OFF_LEVEL, "Off brightness", off_level_str(s.off_level, cfg.system.off_level))
    if s.off_level != 0:
      result.add color_item(AC_SW_OFF_COLOR, "Off color",
                            if s.off_color > 0: s.off_color else: s.color)
    if s.send_mode != SEND_DISABLED:
      result.add toggle_item(AC_SW_TEMPO_LIGHT, "Blink with tempo", s.tempo_light)

proc cu_type_str(k: MidiKind): string =
  case k
  of MIDI_CC: "CC"
  of MIDI_PROGRAM_CHANGE: "Program"
  of MIDI_NOTE_ON, MIDI_NOTE_OFF: "Note"
  of MIDI_REALTIME: "Real-time"

proc cur_on_msgs*(self: Ui, cfg: Config): seq[MidiMsg] =
  ## The message seq SC_CUSTOM is currently editing (switch extra msg or boot).
  case self.msg_target
  of MT_SWITCH: cfg.on_page(self.page, self.edit_index).on_messages
  of MT_BOOT: cfg.system.boot_message

proc custom_items(self: Ui, cfg: Config): seq[MenuItem] =
  ## The message editor, shared by a switch's extra/custom message and the
  ## system boot message: one optional message (CC/PC/Note). Type = Disabled
  ## hides the rest; for a switch the off-message is auto-derived (CC->0,
  ## Note->note-off, PC->none), so it isn't edited here.
  let msgs = self.cur_on_msgs(cfg)
  if msgs.len == 0:
    result.add value_item(AC_CU_TYPE, "Type", "disabled")
    return
  let m = msgs[0]
  result.add value_item(AC_CU_TYPE, "Type", cu_type_str(m.kind))
  result.add value_item(AC_CU_CHANNEL, "Channel", $m.channel)
  let num_label = (case m.kind
    of MIDI_PROGRAM_CHANGE: "Program"
    of MIDI_NOTE_ON, MIDI_NOTE_OFF: "Note"
    else: "CC #")
  result.add value_item(AC_CU_NUM, num_label, $int(m.data1))
  if m.kind != MIDI_PROGRAM_CHANGE:
    let val_label = (if m.kind in {MIDI_NOTE_ON, MIDI_NOTE_OFF}: "Velocity" else: "Value")
    result.add value_item(AC_CU_VAL, val_label, $int(m.data2))

proc encoder_items(self: Ui, cfg: Config): seq[MenuItem] =
  let e = cfg.encoder
  if e.advanced:
    advanced_items(result)
    return
  result.add value_item(AC_EN_MODE, "Mode",
    if e.mode == ENC_RELATIVE: "relative" else: "absolute")
  result.add value_item(AC_EN_CHANNEL, "Channel",
    chan_str(e.channel))
  result.add value_item(AC_EN_CC, "CC", $int(e.cc))
  if e.mode == ENC_ABSOLUTE:
    result.add value_item(AC_EN_MIN, "Min", $e.min)
    result.add value_item(AC_EN_MAX, "Max", $e.max)
    result.add value_item(AC_EN_INIT, "Starts at", $e.init)
    result.add value_item(AC_EN_FEEDBACK, "Follows the gear", follows_str(e.feedback_mode))

proc push_items(self: Ui, cfg: Config): seq[MenuItem] =
  let p = cfg.push
  if cfg.encoder.advanced:
    result.add note_item("The encoder is set up")
    result.add note_item("in the editor")
    result.add note_item("holding always enters setup")
    return
  result.add value_item(AC_PU_MODE, "Mode", (case p.send_mode
    of PUSH_TOGGLE: "toggle"
    of PUSH_DISABLED: "disabled"
    else: "momentary"))
  if p.send_mode != PUSH_DISABLED:
    result.add value_item(AC_PU_CC, "CC", $int(p.cc))
  if p.send_mode == PUSH_TOGGLE:
    result.add value_item(AC_PU_FEEDBACK, "Follows the gear", follows_str(p.feedback_mode))
  result.add note_item("holding always enters setup")

proc exp_items(self: Ui, cfg: Config): seq[MenuItem] =
  let e = cfg.expression[self.edit_index]
  if e.advanced:
    advanced_items(result)
    result.add nav_item(AC_EX_CALIBRATE, "Calibrate")    # (the pedal's own: whatever the rig does with it)
    return
  result.add value_item(AC_EX_MODE, "Mode", (case e.mode
    of EXP_MOMENTARY: "momentary"
    of EXP_TOGGLE: "toggle"
    of EXP_DISABLED: "disabled"
    else: "continuous"))
  if e.mode == EXP_DISABLED: return
  result.add value_item(AC_EX_CHANNEL, "Channel",
    chan_str(e.channel))
  result.add value_item(AC_EX_CC, "CC", $int(e.cc))
  if e.mode == EXP_CONTINUOUS:            # what heel and toe send (either way round)
    result.add value_item(AC_EX_HEEL, "Heel", $e.min)
    result.add value_item(AC_EX_TOE, "Toe", $e.max)
    result.add value_item(AC_EX_CURVE, "Curve", curve_word(e.curve))
    result.add nav_item(AC_EX_CALIBRATE, "Calibrate")
  if e.mode == EXP_TOGGLE:
    result.add value_item(AC_EX_FEEDBACK, "Follows the gear", follows_str(e.feedback_mode))

proc pct(raw: int): string =
  ## A reading as how far toward the toe, of the ADC's range ("-": none yet).
  if raw < 0: "-" else: $(raw * 100 div JACK_FULL) & "%"

proc cal_items(self: Ui, cfg: Config): seq[MenuItem] =
  ## Calibrate: rock the pedal heel to toe, then Save; or put it back to the full range.
  let e = cfg.expression[self.edit_index]
  result.add note_item("Rock it heel to toe")
  result.add note_item("Now", pct(self.cal_now))
  result.add note_item("Heel to toe", if self.cal_lo < 0: "-" else: pct(self.cal_lo) & " to " & pct(self.cal_hi))
  if self.cal_lo >= 0 and valid_calibration(self.cal_lo, self.cal_hi):
    result.add action_item(AC_CAL_SAVE, "Save")
  result.add action_item(AC_CAL_CANCEL, "Cancel")
  if not e.full_range:
    result.add action_item(AC_CAL_RESET, "Reset to full range")

proc cal_reading*(self: var Ui, raw: int) =
  ## Calibrate: the jack read `raw` (the ADC's counts).
  self.cal_now = raw
  if self.cal_lo < 0: (self.cal_lo, self.cal_hi) = (raw, raw)
  else: (self.cal_lo, self.cal_hi) = (min(self.cal_lo, raw), max(self.cal_hi, raw))

# --- Controls overview: static labels + row<->control mapping (SPEC §9c) ----

proc controls_count*(cfg: Config): int =
  ## Switches, then encoder + push, then the expression pedals.
  cfg.switches.len + 2 + cfg.expression.len

proc control_label*(kind: EditKind, index: int): string =
  ## Static, descriptive name for a control (NOT the user's assigned name, which
  ## is only meaningful on the show-state screen). Used by the control list and
  ## the per-control editor title so you always know which physical control it is.
  case kind
  of EK_SWITCH:  "Footswitch " & $(index + 1)
  of EK_ENCODER: "Encoder"
  of EK_PUSH:    "Encoder press"
  of EK_EXP:     "Expression pedal " & $(index + 1)

proc control_at*(cfg: Config, i: int): (EditKind, int) =
  ## Map a SC_CONTROL_LIST row to a control (same order as its items()).
  let ns = cfg.switches.len
  if i < ns:        (EK_SWITCH, i)
  elif i == ns:     (EK_ENCODER, 0)
  elif i == ns + 1: (EK_PUSH, 0)
  else:             (EK_EXP, i - ns - 2)

proc items*(self: Ui, cfg: Config): seq[MenuItem] =
  ## The current screen's list items (SPEC §9).
  case self.screen
  of SC_SETUP:
    for (a, l) in SETUP_ITEMS: result.add nav_item(a, l)
  of SC_MIDI:
    let s = cfg.system
    # What USB connects to (USB-HOST.md): chosen at power-on, so a change
    # waits for a restart; in gear mode, the device and the way back.
    result.add toggle_item(AC_MIDI_USB_ROLE, "USB host mode", s.usb_role == UR_GEAR)
    let running = if self.usb_gear: UR_GEAR else: UR_COMPUTER
    if s.usb_role != running:
      result.add note_item("Takes effect on restart")
      result.add action_item(AC_MIDI_RESTART, "Restart now")
    elif self.usb_gear:
      result.add note_item("Gear", (if not self.gear_on: "none"
                                    elif self.gear_name.len == 0: "..."
                                    elif not self.gear_midi: self.gear_name & " (not MIDI)"
                                    else: self.gear_name))
      result.add note_item("Off", "hold FS1 at power-on")
    result.add toggle_item(AC_MIDI_THRU_USB, "Thru: USB to USB", s.thru_usb)
    if self.has_din: result.add toggle_item(AC_MIDI_THRU_DIN, "Thru: DIN and USB", s.thru_din)
    if self.has_radio: result.add toggle_item(AC_MIDI_RADIO, "Wireless", s.radio_on)
    if self.radio_id: result.add value_item(AC_MIDI_RADIO_ID, "Wireless ID", $s.radio_id)
  of SC_RIG:
    # The rig's (`rig.nim`): its controls, MIDI Teach, its palette, its home
    # screen and encoder, its boot message; its name is the screen's title.
    let s = cfg.system
    result.add nav_item(AC_NAV_CONTROLS, "Controls")
    result.add nav_item(AC_NAV_PAGES, "Pages")
    result.add nav_item(AC_NAV_GROUPS, "Groups")
    result.add nav_item(AC_NAV_LEARN, "MIDI Teach")
    result.add nav_item(AC_NAV_PALETTE, "Palette")
    result.add toggle_item(AC_RIG_SWITCHES, "Footswitches", s.switches)
    result.add value_item(AC_RIG_STATUS, "Status", status_str(s.status))
    result.add value_item(AC_RIG_LOG, "MIDI log", log_midi_str(s.log_midi))
    result.add value_item(AC_RIG_OFF_LEVEL, "Off brightness", level_str(s.off_level))
    result.add value_item(AC_RIG_ENC_USE, "Encoder", enc_use_str(s.encoder_use))
    result.add value_item(AC_NAV_TEMPO, "Tempo", $self.tempo_bpm & " BPM", editable = false, openable = true)
    result.add value_item(AC_RIG_BOOTMSG, "Boot message",
      (if s.boot_message.len > 0: s.boot_message[0].short_token else: "disabled"),
      editable = false, openable = true)
    result.add action_item(AC_RIG_NEW, "New rig")
    if self.keeps_rigs:                     # (rig_store.nim: a pedal that keeps rigs)
      result.add action_item(AC_RIG_SAVE, "Save rig")
      result.add nav_item(AC_RIG_LOAD, "Load rig")
  of SC_SAVED_RIGS:
    # Row k is saved rig k (`saved`); none: how to keep one.
    if self.saved.len == 0:
      result.add note_item("No saved rigs yet.")
      result.add note_item("Save rig keeps this one.")
    for r in self.saved: result.add nav_item(AC_SAVED_OPEN, saved_label(r.name))
    if self.saved_more > 0:                 # (past what core1 is sent: the editor lists them)
      result.add note_item("And " & $self.saved_more & " more.")
      result.add note_item("The editor lists them.")
  of SC_PAGES:
    # Row k is page k (the one the pedal's on says so); then Add page.
    if not cfg.paged_rig:
      result.add note_item("Add a page to give each")
      result.add note_item("switch a job per page.")
    else:
      for p in 0 ..< cfg.pages.len:
        result.add value_item(AC_PAGE_OPEN, cfg.page_str(p), (if p == self.page: "on it" else: ""),
                              editable = false, openable = true)
    if cfg.pages.len < MAX_PAGES: result.add action_item(AC_PAGE_ADD, "Add page")
  of SC_PAGE:
    let p = self.page_pick
    result.add value_item(AC_PAGE_NAME, "Name", cfg.page_str(p), editable = false, openable = true)
    if p != self.page: result.add action_item(AC_PAGE_GO, "Go to it")
    if p > 0: result.add action_item(AC_PAGE_UP, "Move up")
    if p < cfg.pages.len - 1: result.add action_item(AC_PAGE_DOWN, "Move down")
    result.add action_item(AC_PAGE_DELETE, "Delete page")
  of SC_GROUPS:
    # Row k is the k-th group a switch is in (`groups_in_use`); none: how to make one.
    let ns = cfg.groups_in_use
    if ns.len == 0:
      result.add note_item("No groups yet.")
      result.add note_item("Give a switch a Group")
      result.add note_item("to add one.")
    for n in ns: result.add nav_item(AC_GROUP_OPEN, cfg.group_name(n))
  of SC_GROUP:
    let n = self.group_pick
    result.add value_item(AC_GROUP_NAME, "Name", cfg.group_name(n), editable = false, openable = true)
    result.add note_item("Footswitches", members_str(cfg.group_members(n)))
  of SC_TEMPO:
    # The rig's tempo (set here, by steps, by taps, or a MIDI clock's while one comes
    # in), and the ports it sends MIDI clock on at it (none, by default).
    let s = cfg.system
    result.add value_item(AC_TEMPO_BPM, "Tempo", $self.tempo_bpm & " BPM")
    if self.clock_in: result.add note_item("Following MIDI clock")
    result.add toggle_item(AC_TEMPO_CLOCK_USB, "Clock out: USB", s.clock_usb)
    if self.has_din: result.add toggle_item(AC_TEMPO_CLOCK_DIN, "Clock out: DIN", s.clock_din)
    if self.has_radio and not self.din_shared:
      result.add toggle_item(AC_TEMPO_CLOCK_AIR, "Clock out: wireless", s.clock_air)
  of SC_SAVED_RIG:
    result.add action_item(AC_SAVED_LOAD, "Load")
    result.add action_item(AC_SAVED_DELETE, "Delete")
  of SC_DISPLAY:
    let s = cfg.system
    result.add value_item(AC_DISP_BRIGHT, "Brightness", $s.brightness)
    if self.has_battery: result.add toggle_item(AC_DISP_BATTERY, "Battery meter", s.show_battery)
  of SC_SYSTEM:
    let s = cfg.system
    result.add note_item("About iCap'n", "v1 . Nim")   # disabled header row
    if self.has_battery: result.add toggle_item(AC_SYS_CHARGE, "Charge battery", s.battery_charging)
    result.add action_item(AC_SYS_FACTORY, "Factory reset")
    result.add action_item(AC_SYS_PROBE, "Hardware probe")
  of SC_EDIT:
    case self.edit_kind
    of EK_SWITCH: result = self.switch_items(cfg)
    of EK_ENCODER: result = self.encoder_items(cfg)
    of EK_PUSH: result = self.push_items(cfg)
    of EK_EXP: result = self.exp_items(cfg)
  of SC_COLOR_DETAIL:
    # A color is a hue at full brightness: where it's used sets how bright.
    let base = cfg.palette.hue(self.color_detail_index)
    result.add value_item(AC_CD_HEX, "Hex", "#" & base.to_hex, editable = false, openable = true)
    # (Only the last color can go, and only if nothing uses it: as the editor, so no
    # other color's number moves and a rig's colors read the same on both.)
    if self.color_detail_index == cfg.palette.count and cfg.palette.count > 1 and
       not cfg.color_used(self.color_detail_index):
      result.add action_item(AC_CD_DELETE, "Remove color " & $self.color_detail_index)
  of SC_CUSTOM:
    result = self.custom_items(cfg)
  of SC_CALIBRATE:
    if self.edit_index < cfg.expression.len: result = self.cal_items(cfg)
  of SC_LEARN_GEAR:
    # "All gear", then each gear, with how many messages each offers. (Row k
    # is gear k - 1: `learn_scope`.)
    let gs = groups(learn_list(cfg))
    if gs.len == 0:
      result.add note_item("Nothing to send yet.")
      result.add note_item("Add gear to the rig")
      result.add note_item("in the editor.")
    else:
      var all = 0
      for g in gs: all += g.count
      result.add value_item(AC_NONE, "All gear", $all, editable = false, openable = true)
      for g in gs: result.add value_item(AC_NONE, g.name, $g.count, editable = false, openable = true)
  of SC_CONTROL_LIST:
    # Every control, in the fixed order control_at() dispatches on, labeled with
    # the STATIC control name (not the assigned name). Click opens that control's
    # editor (SC_EDIT); the act is unused (click() handles this screen positionally).
    for i in 0 ..< controls_count(cfg):
      let (k, idx) = control_at(cfg, i)
      result.add nav_item(AC_NONE, control_label(k, idx))
  else: discard

proc item_row*(self: Ui, cfg: Config, act: ItemAct): int =
  ## The current screen's row for `act` (-1: none there).
  for i, it in self.items(cfg):
    if it.act == act: return i
  -1

proc setup_row*(act: ItemAct): int =
  ## Setup's row for `act` (-1: none there).
  for i, (a, _) in SETUP_ITEMS:
    if a == act: return i
  -1

proc go_to*(self: var Ui, cfg: Config, act: ItemAct, s: Screen) =
  ## Into `s` as the menus get there: the current screen's row for `act`
  ## highlighted (so Back lands on it), then `s`.
  let r = self.item_row(cfg, act)
  if r >= 0: self.sel = r
  self.push(s)

# --- editors open from direct manipulation (SPEC §9c) ----------------------

proc learn_scope*(cfg: Config, row: int): (bool, string) =
  ## SC_LEARN_GEAR's row: (there is one, the gear it offers; "": all).
  let gs = groups(learn_list(cfg))
  if gs.len == 0 or row notin 0 .. gs.len: return (false, "")
  (true, if row == 0: "" else: gs[row - 1].name)

proc open_learn*(self: var Ui, cfg: Config, scope: string, at = 0, remote = false) =
  ## Start MIDI learn on `scope`'s messages ("": all), from list index `at`.
  self.learn.start(learn_list(cfg), scope, at)
  self.learn.remote = remote
  self.push(SC_LEARN)
  self.editing = false

proc open_switch_editor*(self: var Ui, index: int) =
  self.edit_kind = EK_SWITCH; self.edit_index = index
  self.push(SC_EDIT); self.editing = false

proc open_encoder_editor*(self: var Ui) =
  self.edit_kind = EK_ENCODER; self.push(SC_EDIT); self.editing = false

proc open_push_editor*(self: var Ui) =
  self.edit_kind = EK_PUSH; self.push(SC_EDIT); self.editing = false

proc open_exp_editor*(self: var Ui, index: int) =
  self.edit_kind = EK_EXP; self.edit_index = index
  self.push(SC_EDIT); self.editing = false

proc open_control_list*(self: var Ui) =
  self.push(SC_CONTROL_LIST)

proc open_control_at*(self: var Ui, cfg: Config, i: int) =
  ## Open the editor for the i-th control in the list (pushes SC_EDIT on top of
  ## SC_CONTROL_LIST, so Back returns to the list).
  let (k, idx) = control_at(cfg, i)
  case k
  of EK_SWITCH:  self.open_switch_editor(idx)
  of EK_ENCODER: self.open_encoder_editor()
  of EK_PUSH:    self.open_push_editor()
  of EK_EXP:     self.open_exp_editor(idx)

proc controls_click*(self: var Ui, now: uint32) =
  ## A click (on RELEASE) on the Controls discovery screen. First click arms a
  ## pending single (the encoder push editor); a second click within CTRL_DBL_MS is
  ## a double and opens the all-controls list instead. controls_poll() fires the
  ## delayed single once the double-click window passes.
  if self.ctrl_click_pending and (now - self.ctrl_click_at) < uint32(CTRL_DBL_MS):
    self.ctrl_click_pending = false
    self.open_control_list()
  else:
    self.ctrl_click_pending = true
    self.ctrl_click_at = now

proc controls_poll*(self: var Ui, now: uint32, pushed: bool) =
  ## Call each loop: fire the delayed single-click (encoder push editor) once the
  ## double-click window passes AND the button is released, and drop any pending
  ## click if we've left the Controls screen. Clicks arm only on release, so the
  ## `not pushed` guard is just belt-and-braces against firing mid-press.
  if not self.ctrl_click_pending: return
  if self.screen != SC_CONTROLS:
    self.ctrl_click_pending = false
  elif (not pushed) and (now - self.ctrl_click_at) >= uint32(CTRL_DBL_MS):
    self.ctrl_click_pending = false
    self.open_push_editor()
