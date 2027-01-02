## Render the current `Ui` state to the ST7789 via LVGL (SPEC §9).
##
## The interaction model (`ui/model.nim` + `ui/nav.nim`) is the authoritative,
## tested behavior; this module turns that state into LVGL widgets, rebuilding
## the active screen's tree each frame (simple and robust for a 240x240 UI). On
## the host build the LVGL calls are the no-op shim, so the text builders still
## run headless and `nimble test` exercises the logic.
##
## Fidelity: this mirrors the prototype's structure (header/log/hint, switch
## bars, setup lists, per-control editors, palette grid, color detail, keyboard,
## confirm, pad picker) using LVGL lists/labels/bars/arc. It is intentionally not
## pixel-perfect — fonts/spacing follow LVGL's default theme (SPEC §14) and a few
## flourishes are simplified (see the TODO notes).

import std/strutils
import ../core
import ../models/[config, board, palette, controls]
import ../engine
import ./model, ./nav, ./lvgl, ./scene
from ../rules/knob_edit import EDIT_BLINK_MS, EDIT_KNOBS_MAX, fit_name, knob_rgb, knob_screen_level
when defined(use_lvgl):
  when defined(sim_host): import ../hal/host/display   # the simulator's host build
  else: import ../hal/pico/display

const
  W = 240'i16
  H = 240'i16
  HEADER_GRAY = Color(r: 0x1e, g: 0x0b, b: 0x2b)  # one status/header shade (a purple), every screen
  INK        = Color(r: 0xed, g: 0xed, b: 0xed)

# --- small helpers ---------------------------------------------------------

const HEADER_H = 26'i16

proc screen_title*(ui: Ui, cfg: Config): string =
  case ui.screen
  of SC_MAIN: cfg.system.name
  of SC_SETUP: "Setup"
  of SC_CONTROLS, SC_CONTROL_LIST:
    "Controls" & (if cfg.paged_rig: " . " & cfg.page_str(ui.page) else: "")   # (the page's switches)
  of SC_EDIT:
    # Static control name (e.g. "Footswitch 3"), not the assigned name — so you
    # always know which physical control you're editing (UI punch-list R3); on a
    # page of its own, the page too.
    control_label(ui.edit_kind, ui.edit_index) &
      (if ui.edit_kind == EK_SWITCH and cfg.paged_rig and ui.edit_index < cfg.switches.len and
          cfg.switches[ui.edit_index].paged and not cfg.switches[ui.edit_index].advanced:
         " . " & cfg.page_str(ui.page) else: "")
  of SC_PAD: control_label(EK_SWITCH, ui.edit_index) & " . pad"
  of SC_MIDI: "MIDI"
  of SC_DISPLAY: "Display"
  of SC_PALETTE: "Palette"
  of SC_SYSTEM: "System"
  of SC_RIG: (if cfg.system.name.len > 0: cfg.system.name else: "Rig")   # the rig's name
  of SC_KEYBOARD: (if ui.kbd.hex: "Edit color" elif ui.kbd.page_name: "Page name"
                   elif ui.kbd.group_name: "Group name" else: "Label")
  of SC_PAGES: "Pages"
  of SC_PAGE: cfg.page_str(ui.page_pick)
  of SC_GROUPS: "Groups"
  of SC_GROUP: cfg.group_name(ui.group_pick)
  of SC_COLOR_DETAIL: "Color #" & $ui.color_detail_index
  of SC_COLOR_PICK: "Pick color"
  of SC_CONFIRM: "Confirm"
  of SC_PROBE: "Hardware probe"
  of SC_CUSTOM:
    (case ui.msg_target
     of MT_BOOT: "Boot message"
     of MT_SWITCH:
       (if ui.edit_index < cfg.switches.len and cfg.on_page(ui.page, ui.edit_index).cc_enabled:
         "Extra message" else: "Custom message"))
  of SC_SAVED_RIGS: "Load rig"
  of SC_SAVED_RIG: saved_label(ui.saved_pick.name)
  of SC_LEARN_GEAR, SC_LEARN: "MIDI Teach"
  of SC_TUNER: "Tuner"
  of SC_TEMPO: "Tempo"
  of SC_CALIBRATE: "Calibrate EXP " & $(ui.edit_index + 1)

proc cut_to*(s: string, width: int, measure: proc (s: string): int): string =
  ## `s` on one line `width` wide: whole if it fits, else cut (between
  ## characters) and ending in "..." (the fonts have no ellipsis).
  if measure(s) <= width: return s
  var ends: seq[int]                          # where each character ends
  var i = 0
  while i < s.len:
    let b = s[i].uint8
    i += (if b < 0xC0: 1 elif b < 0xE0: 2 elif b < 0xF0: 3 else: 4)
    ends.add min(i, s.len)
  var lo = 0                                  # characters kept: the most that fit
  var hi = ends.len - 1
  while lo < hi:
    let mid = (lo + hi + 1) div 2
    if measure(s[0 ..< ends[mid - 1]] & "...") <= width: lo = mid else: hi = mid - 1
  (if lo == 0: "" else: s[0 ..< ends[lo - 1]].strip(leading = false)) & "..."

const LOG_CHAN_X = 104'i16
  ## Channel column offset from the log's left edge: just past the widest
  ## message ("< CC104=104" is ~90 px); the timestamp column starts ~187 px in.

proc main_log_text*(ui: Ui, eng: Engine): (string, string, string) =
  ## The main-screen event-log window, newest last (SPEC §9a): the tail, or the
  ## scrolled-back spot. How many lines fit depends on the switches' cells and
  ## the status band (`log_rows`). Incoming MIDI is marked with a left arrow,
  ## outgoing with a right one.
  ## Returns (lines, channels, stamps): the channel ("ch16") and the
  ## mm:ss-since-boot stamp go in their own columns, one entry per line.
  let rows = log_rows(eng.config.system)
  var first = true
  for e in eng.log.window_items(ui.log_view_bottom(eng.log, rows), rows):
    let mark = case e.kind
      of EV_MIDI_IN: LV_SYMBOL_LEFT & " "
      of EV_MIDI_OUT: LV_SYMBOL_RIGHT & " "
      else: ""
    if not first:
      result[0].add '\n'; result[1].add '\n'; result[2].add '\n'
    first = false
    result[0].add mark & e.text
    if e.kind in {EV_MIDI_IN, EV_MIDI_OUT}: result[1].add "ch" & $e.channel
    result[2].add stamp_text(e.ticks_ms)

proc main_hint(ui: Ui, eng: Engine): string =
  ## "Hold for setup" (with an editor holding the screen, setup is the
  ## editor's), or while scrolled back, how many newer lines are below.
  let rows = log_rows(eng.config.system)
  let newer = eng.log.writes - ui.log_view_bottom(eng.log, rows)
  if newer != 0: $newer & " newer " & LV_SYMBOL_DOWN
  elif ui.locked: "Set up in the editor"
  elif ui.ctl_note.len > 0: ui.ctl_note     # (a controller come or gone, for a moment)
  else: "Hold for setup"

proc item_text(it: MenuItem, editing = false): string =
  case it.kind
  of II_TOGGLE: it.label & ":  " & (if it.toggle_on: "on" else: "off")
  of II_VALUE:
    # When this value is being edited, bracket it so it's visually "in edit".
    let v = if editing and it.editable: "< " & it.value & " >" else: it.value
    it.label & ":  " & v
  of II_COLOR: it.label & "  (#" & $it.color_index & ")"
  of II_NAV, II_ACTION: it.label & (if it.openable: "   >" else: "")
  of II_NOTE: it.label & (if it.value.len > 0: "   " & it.value else: "")

# --- per-screen builders ---------------------------------------------------

# --- hold-countdown ring overlay (SPEC §9g) --------------------------------

proc draw_hold_ring(ui: Ui, eng: Engine, scr: LvObj) =
  # Full translucent progress ring with the action icon in the center (matches the
  # prototype's holdring, not an 8-to-4 gauge). Icon: gear = enter setup on the
  # main screen; left arrow = back/up elsewhere.
  let back = ui.screen != SC_MAIN or ui.knob_edit.edits  # (editing knobs, home's hold goes back)
  let arc = lv_arc_create(scr)
  lv_obj_set_size(arc, 108, 108)
  lv_obj_align(arc, LV_ALIGN_CENTER, 0, 0)
  if back: lv_arc_set_mode(arc, LV_ARC_MODE_REVERSE)  # back: counter-clockwise
  arc.style_hold_ring()
  lv_arc_set_value(arc, int16(ui.hold_percent(eng.ticks_ms)))
  let ic = lv_label_create(arc)
  ic.set_symbol(if back: 1 else: 0)
  ic.set_font(28)                             # large gear / ← arrow (punch-list #2)
  lv_obj_align(ic, LV_ALIGN_CENTER, 0, 0)

# --- entry point -----------------------------------------------------------

proc init_display*() =
  ## Bring up LVGL + the display driver once at boot (no-op on the host shim and
  ## on headless boards). Safe to call unconditionally; `draw` guards headless.
  when defined(use_lvgl): display_init()

var last_tick_ms: uint32

proc draw_brightness_popup(ui: Ui, eng: Engine, scr: LvObj) =
  ## Transient centered "Brightness: N%" readout shown while the encoder adjusts
  ## brightness (composited on top, like the hold ring).
  const POPUP_W = 160'i16
  const POPUP_H = 46'i16
  discard make_panel(scr, (W - POPUP_W) div 2, (H - POPUP_H) div 2, POPUP_W, POPUP_H, Color(r: 0x2c, g: 0x16, b: 0x40))
  let lbl = lv_label_create(scr)
  lv_label_set_text(lbl, ("Brightness: " & $eng.config.system.brightness & "%").cstring)
  lv_obj_align(lbl, LV_ALIGN_CENTER, 0, 0)
  lbl.set_text_color(Color(r: 0xff, g: 0xff, b: 0xff))

# === retained scene ports (SPEC §14, binding layers) =======================
# These screens hold persistent LVGL objects (scene.Widget) and update them in
# place each frame, so LVGL reflushes only what changed. Unported screens still
# use the immediate `lv_obj_clean` + rebuild path below. See [[icaptain-binding-layers]].

const
  # The owner's IR_Black (as the editor): a purple behind white text (what's selected), magenta for
  # rings and arcs (the editor's accent), its grays a touch purple.
  ACCENT_C = Color(r: 0x7b, g: 0x1f, b: 0xa8)     # a fill under white text: a selected row, key, button
  RING_C  = Color(r: 0xa8, g: 0xff, b: 0x60)      # a line: the knob's arc, the push disc, the focus ring
  INK_C   = Color(r: 0xed, g: 0xed, b: 0xed)
  DIM_C   = Color(r: 0x6f, g: 0x68, b: 0x78)
  MUTED_C = Color(r: 0x9b, g: 0x94, b: 0xa3)
  WHITE_C = Color(r: 0xff, g: 0xff, b: 0xff)
  SEP_C   = Color(r: 0x2a, g: 0x18, b: 0x38)
  GREEN_C = Color(r: 0xa8, g: 0xff, b: 0x60)   # IR_Black's neon green: a toggle on, the battery good
  BAT_RED = Color(r: 0xdc, g: 0x14, b: 0x3c)   # crimson, the editor's --bad
  BAT_AMBER = Color(r: 0xe4, g: 0xa0, b: 0x08)
  BTN_BORDER_C = Color(r: 0x3f, g: 0x2a, b: 0x55) # unselected confirm button edge
  PAD_CELL_C = Color(r: 0x22, g: 0x22, b: 0x22)
  WIDE_C   = Color(r: 0x2c, g: 0x16, b: 0x40)      # keyboard BKSP/DONE base
  BOLT_AMBER = Color(r: 0xff, g: 0xd4, b: 0x00)
  WARN_C   = Color(r: 0xdc, g: 0x14, b: 0x3c)      # the "connect the editor" hint

type
  ListRow = object
    box, label, right, chev, sep: Widget
    r_toggle, r_value, r_color, is_note, has_note_val, has_chev, has_sep, openable: bool
    room: int16        ## a row whose label is cut to one line: its width (0: as it is)
    cut_from: string   ## ... the label it was cut from (cut again when it changes)
    cut_set: bool

  ListView = object
    preview, cont, hint: Widget
    has_preview: bool
    rows: seq[ListRow]
    n_rows: int
    shape: seq[uint8]   ## each row's kind, chevron and note value, as built (a row changing one is rebuilt)
    last_sel: int

  OverlayView = object
    ring, ring_icon, popup, popup_label: Widget
    knob_ring, knob_icon: Widget   ## a switch held toward knob editing (home only)
    back_ring, back_icon: Widget   ## home while knobs are edited: a hold goes back (home only)
    has_knob_ring: bool

# --- title bar (one look on every screen that has one) ----------------------

type
  Battery = object
    cell, fill, nub, bolt: Widget

  Header = object
    ## The gray title bar every screen shares: full width, HEADER_H tall, rounded
    ## top corners, a bold title on the left (ellipsized before the battery) and
    ## the battery meter on the right (Display > Battery meter). Built by each
    ## screen's builder (first, so overlays draw above it) and updated once per
    ## frame by `draw`.
    built: bool
    top, bot, title: Widget
    usb: Widget        ## USB host mode (USB-HOST.md): left of the battery
    pads: Widget       ## the rig's controllers (CONTROLLERS.md): a dot, green answering, gray not; left of those
    room: int          ## the title's room (set only on a change: it redraws)
    bat: Battery

const
  BAT_X = W - 34     ## battery meter position in the title bar
  BAT_Y = 7'i16
  USB_MARK_X = BAT_X - 22 ## the USB host mark, left of the battery
  PADS_MARK_W = 14         ## the controllers' dot, left of the USB mark's place
  PADS_DOT = 8

var g_header: Header

proc build_battery(b: var Battery, root: Widget, x, y: int16) =
  ## Phone-style battery as persistent widgets: bordered cell + level fill +
  ## terminal nub + charging bolt.
  b.cell = mk_obj(root)
  b.cell.pos(x, y); b.cell.size(24, 12); b.cell.radius(2)
  b.cell.border(MUTED_C, 1); b.cell.bg(HEADER_GRAY); b.cell.no_scroll()
  b.fill = mk_obj(b.cell)
  b.fill.size(0, 6); b.fill.align(LV_ALIGN_LEFT_MID, 2, 0)
  b.fill.radius(1); b.fill.no_scroll()
  b.nub = mk_obj(root)
  b.nub.pos(x + 24, y + 3); b.nub.size(2, 5); b.nub.bg(MUTED_C); b.nub.no_scroll()
  b.bolt = mk_label(b.cell)
  b.bolt.symbol(2); b.bolt.text_color(BOLT_AMBER); b.bolt.align(LV_ALIGN_CENTER, 0, 0)
  b.bolt.hidden(true)

proc update_battery(b: var Battery, pct: int, on_usb, present, charging: bool) =
  # The colored level means "this is the charge we're running on" — it shows only
  # on battery power. On USB we're on external power, so the icon reads either
  # CHARGING (bolt, when a pack is present and charging is enabled) or a neutral
  # GRAY otherwise (no pack, or charging disabled) — the sensed voltage on USB
  # isn't a trustworthy state-of-charge anyway.
  let charging_now = on_usb and present and charging
  if on_usb and not charging_now:
    b.fill.size(18, 6)
    b.fill.bg(MUTED_C)
    b.bolt.hidden(true)
    return
  let w = clamp(pct, 0, 100)
  b.fill.size(int16((18 * w) div 100), 6)
  b.fill.bg(if w < 20: BAT_RED elif w < 50: BAT_AMBER else: GREEN_C)
  b.bolt.hidden(not charging_now)

proc build_header(h: var Header, root: Widget) =
  h = Header()
  const HDR_R = 8'i16
  h.top = mk_obj(root)
  h.top.pos(0, 0); h.top.size(W, HEADER_H); h.top.radius(HDR_R)
  h.top.bg(HEADER_GRAY); h.top.no_scroll()
  h.bot = mk_obj(root)
  h.bot.pos(0, HDR_R); h.bot.size(W, HEADER_H - HDR_R); h.bot.radius(0)
  h.bot.bg(HEADER_GRAY); h.bot.no_scroll()
  h.title = mk_label(root)
  h.title.font(14, bold = true); h.title.align(LV_ALIGN_TOP_LEFT, 8, 5)
  h.title.text_color(INK_C)
  h.title.ellipsize(BAT_X - 8 - 6)
  build_battery(h.bat, root, BAT_X, BAT_Y)
  h.usb = mk_label(root)
  h.usb.symbol(3); h.usb.text_color(DIM_C); h.usb.pos(USB_MARK_X, 3)
  h.usb.hidden(true)
  h.pads = mk_obj(root)
  h.pads.pos(USB_MARK_X - PADS_MARK_W, (HEADER_H - PADS_DOT) div 2)
  h.pads.size(PADS_DOT, PADS_DOT); h.pads.radius(PADS_DOT div 2); h.pads.no_scroll()
  h.pads.hidden(true)
  h.room = -1
  h.built = true

proc update_header(h: var Header, title: string, eng: Engine, bold = true, usb_host = false,
                   gear_ready = false, pads = 0) =
  ## `usb_host`: gear mode, the USB mark shown: dim until a MIDI device is
  ## attached (`gear_ready`), then bright. `pads` (CONTROLLERS.md): the rig's
  ## controllers, 0 none (no dot), 1 not all answering (gray: unknown, not
  ## surely gone), 2 all answering (green).
  if not h.built: return
  h.title.font(14, bold = bold)
  h.title.text(title)
  let room = if pads > 0: USB_MARK_X - PADS_MARK_W - 8 - 4
             elif usb_host: USB_MARK_X - 8 - 6
             else: BAT_X - 8 - 6
  if h.room != room:
    h.room = room
    h.title.ellipsize(int16(room))
  h.pads.hidden(pads == 0)
  if pads > 0:
    h.pads.bg(if pads == 2: GREEN_C else: DIM_C)
  h.usb.hidden(not usb_host)
  h.usb.text_color(if gear_ready: INK_C else: DIM_C)
  let s = eng.config.system
  h.bat.cell.hidden(not s.show_battery)
  h.bat.nub.hidden(not s.show_battery)
  if s.show_battery:
    update_battery(h.bat, eng.battery_pct, eng.on_usb, eng.battery_present, s.battery_charging)

proc list_screen*(s: Screen): bool =
  ## Screens whose body is a scrollable menu (everything items() builds a list
  ## for). Must match model.items(): omitting one renders it blank.
  s in {SC_SETUP, SC_RIG, SC_MIDI, SC_DISPLAY, SC_SYSTEM, SC_EDIT, SC_SAVED_RIGS, SC_SAVED_RIG,
        SC_PAGES, SC_PAGE, SC_GROUPS, SC_GROUP, SC_TEMPO,
        SC_COLOR_DETAIL, SC_CUSTOM, SC_CONTROL_LIST, SC_LEARN_GEAR, SC_CALIBRATE}

proc row_shape(it: MenuItem): uint8 =
  ## What build_list makes of a row: a list whose rows keep their count but change this
  ## (Pages' notes becoming pages after the first Add page) is built again.
  uint8(ord(it.kind) * 4 + (if it.openable: 2 else: 0) + (if it.kind == II_NOTE and it.value.len > 0: 1 else: 0))

proc same_shape(v: ListView, its: seq[MenuItem]): bool =
  ## (compared in place: this runs every frame, and allocates nothing)
  if v.shape.len != its.len: return false
  for i, it in its:
    if v.shape[i] != row_shape(it): return false
  true

proc build_list(v: var ListView, ui: Ui, eng: Engine, its: seq[MenuItem]) =
  ## Create the persistent widgets for the current list screen. Static geometry
  ## is set here; state-dependent properties are set every frame in `update_list`.
  var root = screen_root()
  build_header(g_header, root)

  var list_top = 26'i16
  v.has_preview = ui.screen == SC_COLOR_DETAIL
  if v.has_preview:
    const PW = 120'i16
    const PH = 34'i16
    v.preview = mk_obj(root)
    v.preview.pos((W - PW) div 2, 30); v.preview.size(PW, PH)
    v.preview.radius(5); v.preview.no_scroll()
    list_top = 30'i16 + PH + 6'i16

  v.cont = mk_obj(root)
  v.cont.pos(0, list_top); v.cont.size(W, H - list_top - 22)
  v.cont.hide_scrollbar()

  const RH = 26
  v.rows = @[]
  for i, it in its:
    var r: ListRow
    r.is_note = it.kind == II_NOTE
    r.openable = it.openable
    r.box = mk_obj(v.cont)
    r.box.pos(2, int16(i * RH)); r.box.size(W - 4, RH - 2)
    r.box.radius(6); r.box.no_scroll()
    r.label = mk_label(r.box)
    r.label.align(LV_ALIGN_LEFT_MID, 8, 0)
    case it.kind
    of II_TOGGLE:
      r.r_toggle = true
      r.right = mk_switch(r.box)
      r.right.size(32, 16); r.right.align(LV_ALIGN_RIGHT_MID, -8, 0); r.right.no_scroll()
      r.right.switch_on_color(GREEN_C)
    of II_VALUE:
      r.r_value = true
      r.right = mk_label(r.box)
      r.right.align(LV_ALIGN_RIGHT_MID, (if it.openable: -20'i16 else: -8'i16), 0)
      if it.openable:
        r.has_chev = true
        r.chev = mk_label(r.box); r.chev.text(">"); r.chev.align(LV_ALIGN_RIGHT_MID, -8, 0)
    of II_COLOR:
      r.r_color = true
      r.right = mk_obj(r.box)
      r.right.size(16, 16); r.right.radius(3); r.right.align(LV_ALIGN_RIGHT_MID, -8, 0)
      r.right.no_scroll()
    of II_NAV, II_ACTION:                   # (a saved rig's name, Load rig's: on one line)
      r.room = W - 4 - 8 - (if it.openable: 24'i16 else: 8'i16)
      if it.openable:
        r.has_chev = true
        r.chev = mk_label(r.box); r.chev.text(">"); r.chev.align(LV_ALIGN_RIGHT_MID, -8, 0)
    of II_NOTE:
      r.has_sep = true
      r.sep = mk_obj(v.cont)
      r.sep.pos(8, int16(i * RH + RH - 1)); r.sep.size(W - 16, 1)
      r.sep.bg(SEP_C); r.sep.no_scroll()
      if it.value.len > 0:
        r.has_note_val = true
        r.right = mk_label(r.box); r.right.align(LV_ALIGN_RIGHT_MID, -8, 0)
    v.rows.add r

  v.hint = mk_label(root)
  v.hint.text("Hold to go back"); v.hint.align(LV_ALIGN_BOTTOM_MID, 0, -2)
  v.hint.text_color(DIM_C)
  v.n_rows = its.len
  v.shape.set_len(0)
  for it in its: v.shape.add row_shape(it)
  v.last_sel = -1

proc dark_ink(c: Color): bool =
  ## Too dark for black text on it.
  int(c.r) * 3 + int(c.g) * 6 + int(c.b) < 1300

proc update_list(v: var ListView, ui: Ui, eng: Engine, its: seq[MenuItem]) =
  ## Set every state-dependent property; change-detecting setters make unchanged
  ## rows cost nothing, so a moved selection reflushes only the two rows involved.
  v.hint.text(if ui.locked: "Shown by the editor"
               elif ui.rules_broken: BROKEN_HINT
               elif ui.ctl_note.len > 0: ui.ctl_note else: "Hold to go back")
  v.hint.text_color(if ui.rules_broken and not ui.locked: WARN_C else: DIM_C)
  if v.has_preview:
    let sc = eng.config.palette.swatch_color(ui.color_detail_index)
    let se = eng.config.palette.swatch_edge(ui.color_detail_index)
    v.preview.bg(sc); v.preview.border(se, 2)
  for i in 0 ..< v.rows.len:
    let it = its[i]
    let sel = (i == ui.sel) and not v.rows[i].is_note
    v.rows[i].box.fill(ACCENT_C, sel)
    if v.rows[i].room == 0: v.rows[i].label.text(it.label)
    elif not v.rows[i].cut_set or v.rows[i].cut_from != it.label:
      v.rows[i].cut_set = true; v.rows[i].cut_from = it.label
      v.rows[i].label.text(cut_to(it.label, v.rows[i].room, proc (s: string): int = text_width(s, 14)))
    v.rows[i].label.text_color(if sel: WHITE_C elif v.rows[i].is_note: DIM_C else: INK_C)
    if v.rows[i].r_toggle:
      v.rows[i].right.switch_state(it.toggle_on)
    elif v.rows[i].r_value:
      let editing = sel and ui.editing and it.editable
      v.rows[i].right.text(if editing: "< " & it.value & " >" else: it.value)
      v.rows[i].right.text_color(if sel: WHITE_C else: MUTED_C)
      v.rows[i].right.font(if editing: 18 else: 14, bold = editing)
    elif v.rows[i].r_color:
      v.rows[i].right.bg(eng.config.palette.swatch_color(it.color_index))
      v.rows[i].right.border(eng.config.palette.swatch_edge(it.color_index), 2)
    elif v.rows[i].has_note_val:
      v.rows[i].right.text(it.value); v.rows[i].right.text_color(DIM_C)
    if v.rows[i].has_chev:
      v.rows[i].chev.text_color(if sel: WHITE_C else: MUTED_C)
  if ui.sel != v.last_sel:
    v.last_sel = ui.sel
    if ui.sel >= 0 and ui.sel < v.rows.len and not v.rows[ui.sel].is_note:
      v.rows[ui.sel].box.scroll_to_view()

proc build_overlay(v: var OverlayView, icon: int) =
  ## Persistent hold-ring + brightness popup, built once per screen, hidden until
  ## needed. Because they persist, the hold ring animates by updating one arc
  ## value per frame — LVGL reflushes only the ring, so it's smooth.
  var root = screen_root()
  v.ring = mk_arc(root)
  v.ring.size(108, 108); v.ring.align(LV_ALIGN_CENTER, 0, 0)
  v.ring.hold_ring_style(); v.ring.hidden(true)
  # Forward (gear: enter setup) fills clockwise; back fills counter-clockwise.
  if icon == 1: v.ring.arc_reverse()
  v.ring_icon = mk_label(v.ring)
  v.ring_icon.font(28); v.ring_icon.align(LV_ALIGN_CENTER, 0, 0)
  v.ring_icon.symbol(icon)   # 0 = gear (enter setup, main), 1 = back arrow (lists)
  if icon == 0:
    # Home: a switch held toward knob editing gets the same ring with a knob,
    # filling in the switch's color lit.
    v.knob_ring = mk_arc(root)
    v.knob_ring.size(108, 108); v.knob_ring.align(LV_ALIGN_CENTER, 0, 0)
    v.knob_ring.hold_ring_style(); v.knob_ring.hidden(true)
    v.knob_icon = mk_img(v.knob_ring)
    v.knob_icon.image(knob_icon())
    v.knob_icon.image_color(INK_C)
    v.knob_icon.align(LV_ALIGN_CENTER, 0, 0)
    # Home while knobs are edited: holding the push ends it (back), so the ring is back's.
    v.back_ring = mk_arc(root)
    v.back_ring.size(108, 108); v.back_ring.align(LV_ALIGN_CENTER, 0, 0)
    v.back_ring.hold_ring_style(); v.back_ring.hidden(true)
    v.back_ring.arc_reverse()
    v.back_icon = mk_label(v.back_ring)
    v.back_icon.font(28); v.back_icon.align(LV_ALIGN_CENTER, 0, 0)
    v.back_icon.symbol(1)
    v.has_knob_ring = true

  v.popup = mk_obj(root)
  v.popup.size(160, 46); v.popup.align(LV_ALIGN_CENTER, 0, 0)
  v.popup.bg(Color(r: 0x2c, g: 0x16, b: 0x40)); v.popup.radius(4)
  v.popup.no_scroll(); v.popup.hidden(true)
  v.popup_label = mk_label(v.popup)
  v.popup_label.align(LV_ALIGN_CENTER, 0, 0); v.popup_label.text_color(WHITE_C)
  v.popup_label.center_lines()

proc update_overlay(v: var OverlayView, ui: Ui, eng: Engine) =
  let ring_visible = ui.hold_ring_visible(eng.ticks_ms)
  let back = v.has_knob_ring and ui.knob_edit.edits     # home, editing knobs: back's ring
  v.ring.hidden(not ring_visible or back)
  if v.has_knob_ring: v.back_ring.hidden(not ring_visible or not back)
  if ring_visible:
    if back: v.back_ring.arc_value(ui.hold_percent(eng.ticks_ms))
    else: v.ring.arc_value(ui.hold_percent(eng.ticks_ms))
  if v.has_knob_ring:
    let shown = ui.knob_hold_sw >= 0 and not ui.knob_edit.edits
    v.knob_ring.hidden(not shown)
    if shown:
      v.knob_ring.arc_value(ui.knob_hold_pct)
      v.knob_ring.arc_color(if ui.knob_hold_look < 0: RING_C
                            else: screen_of(rgb_color(look_rgb(ui.knob_hold_look)), 100))
  let popup_visible = eng.ticks_ms < ui.brightness_popup_until
  let notice_visible = not popup_visible and ui.notice_shown(eng.ticks_ms)
  v.popup.hidden(not (popup_visible or notice_visible))
  if popup_visible:
    v.popup.size(160, 46)
    v.popup_label.text("Brightness: " & $eng.config.system.brightness & "%")
  elif notice_visible:
    v.popup.size(224, 64)     # (two lines: gear mode, and the way back)
    var lines: seq[string]    # (each on one line: "Rig saved" and the rig's name)
    for line in ui.notice.split('\n'): lines.add cut_to(line, 224 - 16, proc (s: string): int = text_width(s, 14))
    v.popup_label.text(lines.join("\n"))

# --- main screen (retained): the switches, the status, the MIDI log ---------
#
# FIRMWARE-CHANGES 17: three parts, each the rig's (Rig: Switches, Status,
# MIDI log). The status is a band one switch row tall above the log when it
# shows at rest and there's a log; with "on change" it shows over the log only
# while something changes; with no log it's large, in the log's place, and at
# rest with nothing to say it's the rig's name.

type
  SwCell = object
    box, label: Widget
    turn: Widget         ## ↺ / ↻ while its switch turns an edited knob

  MainView = object
    switches, has_log: bool
    status: StatusShow
    n_sw: int
    cells: seq[SwCell]                 # the switches' cells
    band, band_label: Widget           # the status band above the log (Always)
    has_band: bool
    big_box, big: Widget               # the large status: in the log's place, or over it
    has_big: bool
    big_w, big_h: int                  # ...the room it has: between the switch rows
    log, chans, ages, hint: Widget
    # Editing a switch's knobs (FIRMWARE-CHANGES 32): the switches' cells
    # show what each does, and this panel the selected knob.
    edit_box, edit_gear, edit_name, edit_value, edit_track, edit_fill, edit_hint: Widget

const
  BAND_H = 34'i16     ## the status band: its 28 px font and a margin (`nav.log_rows`)

proc cell_label(label: string, i: int, eng: Engine): string =
  ## What a switch's cell says: its label, cut to what the board fits, or
  ## with none, its number.
  let n = max(1, eng.board.display.label_chars)
  if label.len == 0: $(i + 1)
  elif label.len > n: label[0 ..< n]
  else: label

const
  BIG_PX = 28  ## the large status's font (a rig's name at rest; other screens' big text)
  STATUS_FONTS = [(px: 40, line: 42), (px: 28, line: 28)] ## the large status: bold, the largest that fits
  STATUS_MAX_LINES = 3

proc one_line(status: string): string =
  ## The status on one line: the page and the groups joined by " / ".
  status.replace("\n", " / ")

proc status_lines*(status: string, width: int, measure: proc (s: string): int): string =
  ## The large status, broken at its separators: on one line if it fits,
  ## else the page on the first line and the groups on the next (as many to a
  ## line as fit, " / " only between parts that share one).
  let whole = one_line(status)
  if measure(whole) <= width: return whole
  var lines: seq[string]
  var rest = status
  let nl = status.find('\n')
  if nl >= 0:
    lines.add status[0 ..< nl]
    rest = status[nl + 1 .. ^1]
  var line = ""
  for part in rest.split(" / "):
    if line.len > 0 and measure(line & " / " & part) > width:
      lines.add line
      line = ""
    line = (if line.len > 0: line & " / " & part else: part)
  if line.len > 0: lines.add line
  lines.join("\n")

proc wrapped_lines(line: string, width: int, measure: proc (s: string): int): int =
  ## The lines `line` takes in `width`, wrapped at its spaces as the label wraps
  ## it (a word wider than the room on its own takes the lines its width does).
  result = 1
  var cur = ""
  for word in line.split(' '):
    let tried = if cur.len > 0: cur & " " & word else: word
    if cur.len > 0 and measure(tried) > width:
      result += 1
      cur = word
    else: cur = tried
    if measure(cur) > width:
      result += (measure(cur) - 1) div width
      cur = ""

proc fit_status*(status: string, width, height: int,
                 measure: proc (s: string, px: int): int): tuple[text: string, px: int] =
  ## The large status in the largest of `STATUS_FONTS` that fits the room in at
  ## most three lines (a line too wide for the room wraps at its spaces, and counts as more);
  ## the smallest when none does.
  for f in STATUS_FONTS:
    let px = f.px
    let text = status_lines(status, width, proc (s: string): int = measure(s, px))
    var lines = 0
    for line in text.split('\n'):
      lines += wrapped_lines(line, width, proc (s: string): int = measure(s, px))
    result = (text, px)
    if lines <= STATUS_MAX_LINES and lines * f.line <= height: return

proc build_band(v: var MainView, root: Widget, y, h: int16) =
  v.band = mk_obj(root)
  v.band.pos(2, y); v.band.size(W - 4, h); v.band.radius(4)
  v.band.bg(HEADER_GRAY); v.band.no_scroll()
  v.band_label = mk_label(v.band)
  v.band_label.ellipsize(W - 16)
  v.band_label.center_text(W - 16)
  v.band_label.align(LV_ALIGN_CENTER, 0, 0)
  v.band_label.text_color(INK_C)
  v.has_band = true

const
  EDIT_TOP = HEADER_H + 32      ## the knob-editing panel: between the switch rows
  EDIT_H = H - 30 - EDIT_TOP

proc cell_width(n_sw, i: int): int16 =
  let n_top = min(5, n_sw)
  int16(W div int16(max(1, if i < 5: n_top else: n_sw - n_top)))

proc build_cells(v: var MainView, root: Widget) =
  ## The switches' cells: the top row the first five, the bottom row the rest.
  for i in 0 ..< v.n_sw:
    var c: SwCell
    c.box = mk_obj(root)
    let cw = cell_width(v.n_sw, i)
    let (cx, cy) = if i < 5: (int16(i) * cw + 1, HEADER_H + 2)
                   else: (int16(i - 5) * cw + 1, int16(H - 30))
    c.box.pos(cx, cy); c.box.size(cw - 2, 28); c.box.no_scroll()
    c.label = mk_label(c.box); c.label.align(LV_ALIGN_CENTER, 0, 0)
    c.turn = mk_img(c.box); c.turn.align(LV_ALIGN_CENTER, 0, 0)
    c.turn.hidden(true)
    v.cells.add c

proc build_edit(v: var MainView, root: Widget) =
  ## The knob-editing panel, hidden until a switch edits its knobs.
  v.edit_box = mk_obj(root)
  v.edit_box.pos(0, EDIT_TOP); v.edit_box.size(W, EDIT_H); v.edit_box.no_scroll()
  v.edit_box.bg(Color(r: 0, g: 0, b: 0)); v.edit_box.radius(0)
  v.edit_gear = mk_label(v.edit_box)
  v.edit_gear.text_color(MUTED_C)
  v.edit_gear.align(LV_ALIGN_TOP_MID, 0, 2)
  v.edit_name = mk_label(v.edit_box)
  v.edit_name.text_color(INK_C)
  v.edit_name.ellipsize(W - 16)
  v.edit_name.center_text(W - 16)
  v.edit_value = mk_label(v.edit_box)
  v.edit_value.text_color(INK_C)
  v.edit_value.align(LV_ALIGN_TOP_MID, 0, 48)
  v.edit_track = mk_obj(v.edit_box)
  v.edit_track.pos(20, 96); v.edit_track.size(W - 40, 10); v.edit_track.radius(5)
  v.edit_track.bg(HEADER_GRAY); v.edit_track.no_scroll()
  v.edit_fill = mk_obj(v.edit_track)
  v.edit_fill.pos(0, 0); v.edit_fill.size(0, 10); v.edit_fill.radius(5)
  v.edit_fill.bg(ACCENT_C); v.edit_fill.no_scroll()
  v.edit_hint = mk_label(v.edit_box)
  v.edit_hint.text("Blinking switch: done")
  v.edit_hint.text_color(DIM_C)
  v.edit_hint.align(LV_ALIGN_BOTTOM_MID, 0, -4)
  v.edit_box.hidden(true)

proc build_main(v: var MainView, eng: Engine) =
  var root = screen_root()
  let s = eng.config.system
  v.switches = s.switches
  v.status = s.status
  v.n_sw = eng.config.switches.len
  v.has_log = s.log_midi != LM_NONE
  v.cells = @[]
  var top = HEADER_H
  var bottom = 24'i16
  build_header(g_header, root)

  if s.switches:
    v.build_cells(root)
    top = HEADER_H + 32; bottom = 44'i16

  if v.has_log:
    if s.status_band:
      v.build_band(root, top + 2, BAND_H)
      top += BAND_H + 4
    v.log = mk_label(root)
    v.log.pos(6, top + 2); v.log.size(W - 12, H - top - bottom)
    v.chans = mk_label(root)                    # channel column: same rows
    v.chans.pos(6 + LOG_CHAN_X, top + 2); v.chans.size(W - 12 - LOG_CHAN_X, H - top - bottom)
    v.chans.text_color(DIM_C)
    v.ages = mk_label(root)                     # timestamps: same rows, right-aligned
    v.ages.pos(6, top + 2); v.ages.size(W - 12, H - top - bottom)
    v.ages.right_text(W - 12); v.ages.text_color(DIM_C)
  if not v.has_band and (not v.has_log or s.status == SS_CHANGES):
    # The large status, between the switch rows: in the log's place, or over
    # the log while something changes (On change).
    v.big_box = mk_obj(root)
    v.big_box.pos(0, top); v.big_box.size(W, H - top - bottom + 6)   # (+6: all of the log's last line)
    v.big_box.bg(Color(r: 0, g: 0, b: 0)); v.big_box.no_scroll()
    v.big = mk_label(v.big_box)
    v.big.font(BIG_PX)
    v.big.center_text(W - 16)
    v.big.align(LV_ALIGN_CENTER, 0, 0)
    v.big_w = W - 16; v.big_h = H - top - bottom
    v.has_big = true
    if v.has_log: v.big_box.hidden(true)
  v.hint = mk_label(root)
  v.hint.text("Hold for setup")
  v.hint.align(LV_ALIGN_BOTTOM_MID, 0, (if s.switches: -32'i16 else: -2'i16))
  v.hint.text_color(DIM_C)
  v.build_edit(root)
  if not s.switches:
    # Hidden but for editing knobs, which always shows what the switches do.
    v.build_cells(root)
    for c in v.cells.mitems: c.box.hidden(true)

proc update_edit_cells(v: var MainView, ui: Ui, eng: Engine) =
  ## While a switch edits its knobs, each cell says what its switch does:
  ## the held one blinks its label, the arrows show steady, a knob's switch shows
  ## as much of its name as fits (the selected one lit), the rest are blank.
  template ke: untyped = ui.knob_edit
  let lit = (eng.ticks_ms div EDIT_BLINK_MS) mod 2 == 0
  for i in 0 ..< v.cells.len:
    template c: untyped = v.cells[i]
    c.box.hidden(false)
    let r = if i < ke.roles.len: ke.roles[i] else: 0
    c.turn.hidden(r notin {2, 3})        # the arrows steady: only the held switch blinks
    case r
    of 1:
      let lab = if eng.runs_rules(i): eng.sw[i].label else: eng.rec(i).label
      let own = screen_of(rgb_color(ke.held_rgb), 100)   # its LED's color
      c.box.bg(if lit: own else: HEADER_GRAY)
      c.label.text(if lit: cell_label(lab, i, eng) else: "")
      c.label.text_color(if own.dark_ink: WHITE_C else: Color(r: 0, g: 0, b: 0))
    of 2, 3:
      c.box.bg(ACCENT_C)
      c.label.text("")                    # turning down ↺, up ↻
      c.turn.image(turn_arrow(clockwise = r == 3))
      c.turn.image_color(WHITE_C)
    of 4 .. 3 + EDIT_KNOBS_MAX:
      let k = r - 4
      let name = if k < ke.names.len: ke.names[k] else: ""
      let w = int(cell_width(v.n_sw, i)) - 6
      c.label.text(fit_name(name, w, proc (s: string): int = text_width(s, 14)))
      # Its knob's color, as its LED: full when selected, dim otherwise.
      let rgb = if k < ke.rgbs.len: ke.rgbs[k] else: knob_rgb(k)
      let fill = screen_of(rgb_color(rgb), knob_screen_level(k, ke.sel))
      c.box.bg(fill)
      c.label.text_color(if fill.dark_ink: WHITE_C else: Color(r: 0, g: 0, b: 0))
    else:
      c.box.bg(HEADER_GRAY)
      c.label.text("")

proc update_edit_panel(v: var MainView, ui: Ui) =
  template ke: untyped = ui.knob_edit
  v.edit_box.hidden(false)
  v.edit_gear.text(ke.gear)
  # Stage-readable: the name in 28 and the value in 40 (bold), each a size
  # down when it doesn't fit; a name too long even then ends in "...".
  let room = W - 16
  let name_px = (if text_width(ke.name, 28, bold = true) <= room: 28 else: 18)
  v.edit_name.font(name_px, bold = true)
  v.edit_name.align(LV_ALIGN_TOP_MID, 0, (if name_px == 28: 18'i16 else: 23'i16))
  v.edit_name.text(ke.name)
  let value = $ke.value
  v.edit_value.font(if text_width(value, 40, bold = true) <= room: 40 else: 28, bold = true)
  v.edit_value.text(value)
  let span = max(1, ke.hi - ke.lo)
  let w = ((W - 40) * (clamp(ke.value, ke.lo, ke.hi) - ke.lo)) div span
  v.edit_fill.size(int16(w), 10)
  let rgb = if ke.sel >= 0 and ke.sel < ke.rgbs.len: ke.rgbs[ke.sel] else: knob_rgb(ke.sel)
  v.edit_fill.bg(screen_of(rgb_color(rgb), 100))   # the selected knob's color
  v.edit_hint.hidden(ke.view)                      # (shown only: no switch ends it)

proc update_main(v: var MainView, ui: Ui, eng: Engine) =
  let s = eng.config.system
  if ui.knob_edit.edits:
    v.update_edit_cells(ui, eng)
    v.update_edit_panel(ui)
    v.hint.hidden(true)
    return
  # A knob a controller turned (CONTROLLERS.md): its panel over the home
  # screen, the switches as ever (they still play).
  if ui.knob_edit.on: v.update_edit_panel(ui)
  else: v.edit_box.hidden(true)
  v.hint.hidden(ui.knob_edit.on)
  for c in v.cells.mitems: c.turn.hidden(true)
  if not v.switches:
    for c in v.cells.mitems: c.box.hidden(true)
  if v.switches:
    for i in 0 ..< v.cells.len:
      # The cell mirrors the switch's LED, not its on/off flag: a momentary
      # switch's LED follows the host echo.
      # The fill is the color as the screen shows a brightness (`screen_of`:
      # an off color stays visibly colored); any fill darker than the cell
      # gray uses the gray, so the cell never vanishes into the black screen.
      # A standard switch off labels itself in its lit color.
      var fill: Color
      var label: string
      var ink = Color()
      var lit_ink = false
      # (every switch's color is the program's: the pedal's own section's for a
      # standard switch, a pad's the host's, now: PADS.md)
      fill = screen_of_look(look_now(eng.sw[i].rgb, eng.tempo.beat, eng.ticks_ms))
      label = if eng.runs_rules(i): eng.sw[i].label else: eng.rec(i).label
      if not eng.runs_rules(i):
        let swc = eng.rec(i)
        let pal = eng.config.palette
        if swc.send_mode notin {SEND_PAD, SEND_DISABLED} and pal.valid_index(swc.color) and
           eng.sw[i].rgb == pal.look(swc.off_shade(eng.config.system.off_level)):
          ink = pal.screen_of(swc.on_shade)
          lit_ink = not ink.dark_ink
      let gray = max(fill.r, max(fill.g, fill.b)) < max(HEADER_GRAY.r, max(HEADER_GRAY.g, HEADER_GRAY.b))
      v.cells[i].box.bg(if gray: HEADER_GRAY else: fill)
      v.cells[i].label.text(cell_label(label, i, eng))
      v.cells[i].label.text_color(
        if lit_ink: ink
        elif gray or fill.dark_ink: WHITE_C
        else: Color(r: 0, g: 0, b: 0))
  if v.has_log:
    let (lines, chans, ages) = main_log_text(ui, eng)
    v.chans.text(chans)
    v.log.text(lines)
    v.ages.text(ages)
  # The status: in the band above the log (Always), or large between the
  # switch rows: in the log's place, or over it while something changes (On
  # change). Off: never; with no log the rig's name stands there instead.
  if v.has_band:
    let line = one_line(ui.status_text)       # 28 bold, or 18 when that doesn't fit
    v.band_label.font(if text_width(line, 28, bold = true) <= W - 16: 28 else: 18, bold = true)
    v.band_label.text(line)
  elif v.has_big:
    let say = v.status == SS_ALWAYS or (v.status == SS_CHANGES and ui.status_transient)
    if v.has_log: v.big_box.hidden(not (say and ui.status_text.len > 0))
    if say and ui.status_text.len > 0:
      let fit = fit_status(ui.status_text, v.big_w, v.big_h,
                           proc (s: string, px: int): int = text_width(s, px, bold = true))
      v.big.font(fit.px, bold = true)
      v.big.text(fit.text)
      v.big.text_color(INK_C)
    else:
      v.big.font(BIG_PX)                      # the rig's name: on one line
      v.big.text(cut_to(s.name, v.big_w, proc (x: string): int = text_width(x, BIG_PX)))
      v.big.text_color(MUTED_C)
  v.hint.text(if ui.rules_broken: BROKEN_HINT else: main_hint(ui, eng))
  v.hint.text_color(if ui.rules_broken: WARN_C else: DIM_C)

proc glow_cb(obj: pointer, v: int32) {.cdecl.} =
  ## Animation step: drive an object's glow (shadow) width.
  lv_obj_set_style_shadow_width(LvObj(obj), int16(v), LV_PART_MAIN)

proc stomp_icon(root: Widget, cx, cy, d: int16) =
  ## A glowing stomp switch: an accent-ringed disc with an inner "button" dot
  ## and a soft accent glow that breathes (8..30 px, 900 ms each way), reading as
  ## "listening". The animation runs off the free-running lv_timer_handler.
  var disc = mk_obj(root)
  disc.size(d, d); disc.pos(cx - d div 2, cy - d div 2); disc.no_scroll()
  disc.radius(LV_RADIUS_CIRCLE); disc.bg(Color(r: 0x17, g: 0x07, b: 0x22))
  disc.border(RING_C, 3)
  lv_obj_set_style_shadow_color(disc.obj, lv_color_make(RING_C.r, RING_C.g, RING_C.b), LV_PART_MAIN)
  lv_obj_set_style_shadow_opa(disc.obj, LV_OPA_40, LV_PART_MAIN)
  var dot = mk_obj(disc)
  dot.size(d div 3, d div 3); dot.align(LV_ALIGN_CENTER, 0, 0); dot.no_scroll()
  dot.radius(LV_RADIUS_CIRCLE); dot.bg(RING_C)
  var a: LvAnim
  lv_anim_init(addr a)
  lv_anim_set_var(addr a, pointer(disc.obj))
  lv_anim_set_exec_cb(addr a, glow_cb)
  lv_anim_set_values(addr a, 8, 30)
  lv_anim_set_time(addr a, 900)
  lv_anim_set_playback_time(addr a, 900)
  lv_anim_set_repeat_count(addr a, LV_ANIM_REPEAT_INFINITE)
  lv_anim_set_path_cb(addr a, cast[pointer](lv_anim_path_ease_in_out))
  lv_anim_start(addr a)

proc build_controls(enc_sends_midi: bool) =
  ## SC_CONTROLS, retained: static instruction screen with a breathing stomp icon
  ## that reads as "listening/waiting" for the next control to configure. The glow
  ## animation runs off core1's free-running lv_timer_handler. Rebuilt on entry, so
  ## the hint tracks the encoder mode (no "turn" when it's bound to brightness).
  var root = screen_root()
  build_header(g_header, root)

  stomp_icon(root, W div 2, 92, 54)

  var big = mk_label(root)
  big.text(
    if enc_sends_midi: "Press a switch, move a pedal,\nor turn/press the encoder\nto set it up."
    else: "Press a switch, move a pedal,\nor press the encoder\nto set it up.")
  big.center_text(W - 24)
  big.align(LV_ALIGN_TOP_MID, 0, 138); big.text_color(INK_C)
  var dh = mk_label(root)
  dh.text("Double-click: all controls")
  dh.align(LV_ALIGN_BOTTOM_MID, 0, -20); dh.text_color(MUTED_C)
  var bh = mk_label(root)
  bh.text("Hold to go back")
  bh.align(LV_ALIGN_BOTTOM_MID, 0, -2); bh.text_color(DIM_C)

proc build_probe() =
  ## SC_PROBE: static instructions. The report and the live input echo go out
  ## the USB serial port (SPEC §12b); this screen just says so.
  var root = screen_root()
  build_header(g_header, root)
  var big = mk_label(root)
  big.text("A hardware report was sent\nto the USB serial port.")
  big.center_text(W - 24)
  big.align(LV_ALIGN_TOP_MID, 0, 56); big.text_color(INK_C)
  var more = mk_label(root)
  more.text("While this screen is open,\nswitches and the encoder\nare echoed there too.")
  more.center_text(W - 24)
  more.align(LV_ALIGN_TOP_MID, 0, 118); more.text_color(MUTED_C)
  var bh = mk_label(root)
  bh.text("Hold to go back")
  bh.align(LV_ALIGN_BOTTOM_MID, 0, -2); bh.text_color(DIM_C)

# --- the tuner (retained; TUNER.md) ----------------------------------------
#
# The nearest note (and its octave, when the source says), how far off in
# cents, a needle on a strip (-50 .. +50 cents), and a strobe: stripes drifting
# at a speed proportional to the cents (right sharp, left flat), standing still
# in tune. Green within ±2 cents. Nothing heard: "Play a note".

const
  STROBE_PERIOD* = 24      ## the strobe's stripes repeat every this many pixels
  STROBE_STRIPES = 11      ## (enough to fill the band at any offset)
  T_STRIP_X = 12'i16       ## the needle's strip and the strobe's band: their left edge...
  T_STRIP_W = 216'i16      ## ...and width
  T_MARKER_W = 8'i16
  T_GREEN = Color(r: 0xa8, g: 0xff, b: 0x60)  # in tune
  T_OFF = Color(r: 0xff, g: 0xb0, b: 0x20)    # off
  T_BAND = Color(r: 0x12, g: 0x06, b: 0x1a)

proc strobe_step*(at, tenths: int, dt: uint32): int =
  ## Where the strobe's stripes are (thousandths of a pixel, within a period)
  ## `dt` ms later: they move 0.4 px a second per tenth of a cent (4 px a
  ## second a cent off, 200 at half a semitone), right when sharp.
  let ms = int(min(dt, 200'u32))         # (a stalled pass doesn't jump)
  let p = STROBE_PERIOD * 1000
  ((at + tenths * ms * 2 div 5) mod p + p) mod p

type
  TunerView = object
    note, cents, idle, track, center, marker, band, hint: Widget
    stripes: array[STROBE_STRIPES, Widget]

proc build_tuner(v: var TunerView) =
  var root = screen_root()
  build_header(g_header, root)
  v.note = mk_label(root)
  v.note.font(40, bold = true); v.note.align(LV_ALIGN_TOP_MID, 0, 38)
  v.cents = mk_label(root)
  v.cents.font(18); v.cents.align(LV_ALIGN_TOP_MID, 0, 92)
  v.idle = mk_label(root)
  v.idle.font(18); v.idle.text("Play a note"); v.idle.text_color(MUTED_C)
  v.idle.align(LV_ALIGN_TOP_MID, 0, 62)
  v.track = mk_obj(root)
  v.track.pos(T_STRIP_X, 138); v.track.size(T_STRIP_W, 4); v.track.radius(2); v.track.bg(SEP_C)
  v.center = mk_obj(root)
  v.center.pos(W div 2 - 1, 124); v.center.size(2, 32); v.center.bg(MUTED_C)
  v.marker = mk_obj(root)
  v.marker.size(T_MARKER_W, 28); v.marker.radius(3); v.marker.no_scroll()
  v.band = mk_obj(root)
  v.band.pos(T_STRIP_X, 170); v.band.size(T_STRIP_W, 26); v.band.radius(4)
  v.band.bg(T_BAND); v.band.no_scroll()
  for k in 0 ..< STROBE_STRIPES:
    v.stripes[k] = mk_obj(v.band)
    v.stripes[k].size(STROBE_PERIOD div 2, 26); v.stripes[k].no_scroll()
  v.hint = mk_label(root)
  v.hint.text("Press to close")
  v.hint.align(LV_ALIGN_BOTTOM_MID, 0, -2); v.hint.text_color(DIM_C)

proc update_tuner(v: var TunerView, ui: Ui, eng: Engine) =
  let t = eng.tuner
  let heard = t.pc != NO_NOTE
  let c = if t.in_tune: T_GREEN else: T_OFF
  v.idle.hidden(heard)
  v.note.hidden(not heard)
  v.cents.hidden(not heard)
  v.marker.hidden(not heard)
  if heard:
    v.note.text(t.note_text)
    v.note.text_color(if t.in_tune: T_GREEN else: INK_C)
    let ct = cents_text(t.tenths)
    v.cents.text(ct & (if ct in ["+1", "-1"]: " cent" else: " cents"))
    v.cents.text_color(c)
    let half = int(T_STRIP_W) div 2
    let x = int(T_STRIP_X) + half + clamp(t.tenths, -500, 500) * half div 500 - int(T_MARKER_W) div 2
    v.marker.pos(int16(x), 126)
    v.marker.bg(c)
  let offset = ui.strobe div 1000
  for k in 0 ..< STROBE_STRIPES:
    v.stripes[k].hidden(not heard)
    if heard:
      v.stripes[k].pos(int16(k * STROBE_PERIOD + offset - STROBE_PERIOD), 0)
      v.stripes[k].bg(if t.in_tune: T_GREEN else: MUTED_C)

# --- confirm dialog (retained) ---------------------------------------------

# --- MIDI learn (FIRMWARE-CHANGES 40) ---------------------------------------
#
# One message at a time: its gear and part, "Start MIDI learn on your gear,
# then send:", the message large and exact (so it can be checked against what
# the gear has first), its channel, and what the encoder does. The
# footswitches' cells say what each does, where the board has room.

type
  LearnView = object
    cells: seq[SwCell]
    gear, count, part, say, msg, detail, hint: Widget
    remote, has_cells: bool

proc build_learn(v: var LearnView, ui: Ui, eng: Engine) =
  var root = screen_root()
  build_header(g_header, root)
  v.remote = ui.learn.remote
  let n_sw = eng.config.switches.len
  let l = learn.layout(eng.board.switch_rows)
  let cells = l.down >= 0 and not v.remote
  v.has_cells = cells
  if cells:
    for i in 0 ..< n_sw:
      var c: SwCell
      c.box = mk_obj(root)
      let cw = cell_width(n_sw, i)
      let (cx, cy) = if i < 5: (int16(i) * cw + 1, HEADER_H + 2)
                     else: (int16(i - 5) * cw + 1, int16(H - 30))
      c.box.pos(cx, cy); c.box.size(cw - 2, 28); c.box.no_scroll()
      c.label = mk_label(c.box); c.label.align(LV_ALIGN_CENTER, 0, 0)
      let r = learn.role(l, i)
      case r
      of LR_BACK, LR_NEXT:
        c.box.bg(rgb_color(learn.role_rgb(r))); c.label.text_color(WHITE_C)
        c.label.text(if r == LR_BACK: LV_SYMBOL_LEFT else: LV_SYMBOL_RIGHT)
      of LR_SEND:
        c.box.bg(rgb_color(learn.role_rgb(r))); c.label.text_color(WHITE_C); c.label.text("SEND")
      of LR_DONE:
        c.box.bg(rgb_color(learn.role_rgb(r))); c.label.text_color(WHITE_C); c.label.text("DONE")
      of LR_NONE:
        c.box.bg(HEADER_GRAY); c.label.text("")
      v.cells.add c
  let top = if cells: HEADER_H + 32 else: HEADER_H + 6
  v.gear = mk_label(root)
  v.gear.pos(8, top + 2); v.gear.text_color(MUTED_C); v.gear.ellipsize(W - 90)
  v.count = mk_label(root)
  v.count.pos(W - 88, top + 2); v.count.right_text(80); v.count.text_color(DIM_C)
  v.part = mk_label(root)
  v.part.font(18, bold = true); v.part.text_color(INK_C)
  v.part.pos(8, top + 18); v.part.ellipsize(W - 16)
  v.say = mk_label(root)
  v.say.pos(8, top + 42); v.say.size(W - 16, 36)
  v.msg = mk_label(root)
  v.msg.font(BIG_PX); v.msg.text_color(INK_C)
  v.msg.center_text(W - 8); v.msg.pos(4, top + 78)
  v.detail = mk_label(root)
  v.detail.text_color(MUTED_C); v.detail.center_text(W - 8); v.detail.pos(4, top + 112)
  v.hint = mk_label(root)
  v.hint.text_color(DIM_C); v.hint.center_text(W - 4); v.hint.pos(2, top + 132)

proc update_learn(v: var LearnView, ui: Ui, eng: Engine) =
  template s: untyped = ui.learn
  let scope = if s.scope.len > 0: s.scope else: "All gear"
  if s.done:
    v.gear.text(scope); v.count.text("")
    v.part.text("That was the last one")
    v.say.text(""); v.msg.text(""); v.detail.text("")
    v.hint.text(if v.has_cells: "Push: from the top" else: "Push: from the top\nHold: done")
    return
  let e = s.current
  v.gear.text(e.gear)
  v.count.text($(s.pos + 1) & " of " & $s.count)
  v.part.text(e.part)
  let sent = s.sending(eng.ticks_ms)
  if sent:
    v.say.text(LV_SYMBOL_OK & " Sent")
    v.say.font(18); v.say.text_color(GREEN_C)
  else:
    v.say.text("Start MIDI learn on your gear,\nthen send:")
    v.say.font(14); v.say.text_color(MUTED_C)
  v.msg.text(if e.msgs.len > 0: message_text(e.msgs[0]) else: "")
  v.detail.text(detail_text(e))
  v.hint.text(
    if s.remote: "Shown by the editor"
    elif sent:
      (if s.pos < s.entries.high: "Next: " & s.list[s.entries[s.pos + 1]].part
       else: "That was the last one")
    elif v.has_cells: "Push: send   Turn: next"      # (the DONE switch says how to leave)
    else: "Push: send   Turn: next\nHold: done")

type
  ConfirmBtn = object
    box, label: Widget
  ConfirmView = object
    msg, det: Widget
    yes, no: ConfirmBtn

proc style_confirm_btn(b: var ConfirmBtn, sel: bool) =
  b.box.bg(if sel: ACCENT_C else: HEADER_GRAY)
  b.box.border(BTN_BORDER_C, if sel: 0 else: 1)
  b.label.text_color(if sel: WHITE_C else: INK_C)

proc build_confirm(v: var ConfirmView) =
  var root = screen_root()
  v.msg = mk_label(root)
  v.msg.center_text(W - 20); v.msg.font(18); v.msg.align(LV_ALIGN_TOP_MID, 0, 34)
  v.msg.text_color(INK_C)
  v.det = mk_label(root)
  v.det.center_text(W - 32); v.det.align(LV_ALIGN_TOP_MID, 0, 68)
  v.det.text_color(MUTED_C)
  const BW = 74'i16
  const BH = 36'i16
  const GAP = 12'i16
  let bx = (W - (BW * 2 + GAP)) div 2
  const BY = 182'i16
  v.yes.box = mk_obj(root)
  v.yes.box.pos(bx, BY); v.yes.box.size(BW, BH); v.yes.box.radius(6); v.yes.box.no_scroll()
  v.yes.label = mk_label(v.yes.box); v.yes.label.align(LV_ALIGN_CENTER, 0, 0)
  v.yes.label.text("Yes")
  v.no.box = mk_obj(root)
  v.no.box.pos(bx + BW + GAP, BY); v.no.box.size(BW, BH); v.no.box.radius(6)
  v.no.box.no_scroll()
  v.no.label = mk_label(v.no.box); v.no.label.align(LV_ALIGN_CENTER, 0, 0)
  v.no.label.text("No")
  var hint = mk_label(root)
  hint.text("Hold to cancel")
  hint.align(LV_ALIGN_BOTTOM_MID, 0, -2); hint.text_color(DIM_C)

proc update_confirm(v: var ConfirmView, ui: Ui) =
  v.msg.text(ui.confirm.msg)
  v.det.hidden(ui.confirm.detail.len == 0)
  if ui.confirm.detail.len > 0: v.det.text(ui.confirm.detail)
  style_confirm_btn(v.yes, ui.confirm_sel == 0)
  style_confirm_btn(v.no, ui.confirm_sel == 1)

# --- keyboard (retained) ---------------------------------------------------

type
  KeyCell = object
    box, label: Widget
  KeyboardView = object
    buf: Widget
    keys: seq[KeyCell]
    n_keys, n_char: int
    hex: bool

proc build_keyboard(v: var KeyboardView, ui: Ui, eng: Engine) =
  ## Grid keyboard: character keys in a grid, wide BKSP/DONE on the last row, the
  ## selected key accent-filled, the edit buffer shown with a cursor bar. Key
  ## labels are fixed per layout; only selection + buffer change per frame.
  var root = screen_root()
  build_header(g_header, root)

  v.buf = mk_label(root)
  v.buf.pos(8, 26); v.buf.text_color(WHITE_C)

  let keys = ui.kbd_keys()
  v.keys = @[]
  v.n_keys = keys.len
  v.n_char = keys.len - 2                         # last two are BKSP, DONE
  v.hex = ui.kbd.hex
  let cols = (if ui.kbd.hex: 8 else: 10)
  let cw = int16(int(W) div cols)
  const KH = 24'i16
  const GAP = 3'i16
  const TOP = 52'i16
  let g_rows = int16((v.n_char + cols - 1) div cols)
  let wy = TOP + g_rows * (KH + GAP) + 6'i16
  let halfw = int16(int(W) div 2) - 6'i16
  for i in 0 ..< keys.len:
    var k: KeyCell
    k.box = mk_obj(root)
    if i < v.n_char:
      let r = int16(i div cols)
      let c = int16(i mod cols)
      k.box.pos(c * cw + 2'i16, TOP + r * (KH + GAP)); k.box.size(cw - GAP, KH)
    elif i == v.n_char:
      k.box.pos(4'i16, wy); k.box.size(halfw, KH + 4'i16)               # BKSP
    else:
      k.box.pos(int16(int(W) div 2) + 2'i16, wy); k.box.size(halfw, KH + 4'i16)  # DONE
    k.box.radius(4); k.box.no_scroll()
    k.label = mk_label(k.box); k.label.align(LV_ALIGN_CENTER, 0, 0)
    k.label.text(keys[i])
    v.keys.add k

proc update_keyboard(v: var KeyboardView, ui: Ui) =
  v.buf.text(ui.kbd.buffer & "|")
  for i in 0 ..< v.keys.len:
    let selected = i == ui.kbd.sel
    v.keys[i].box.bg(
      if selected: ACCENT_C elif i >= v.n_char: WIDE_C else: HEADER_GRAY)
    v.keys[i].label.text_color(if selected: WHITE_C else: INK_C)

# --- palette / color picker (retained) -------------------------------------

type
  SwatchCell = object
    box, idx: Widget
    has_idx: bool
  PaletteView = object
    cells: seq[SwatchCell]   # 5x4 fixed-position screen cells (windowed content)
    ring: Widget             # single accent outline, moved over the selection
    show_idx: bool

proc build_palette(v: var PaletteView, ui: Ui, eng: Engine) =
  ## Swatch grid windowed around the selection (5x4 visible); the selection is a
  ## single accent ring repositioned over the selected cell. Index numbers only
  ## in the Palette editor (SC_PALETTE), not the color pickers (SC_COLOR_PICK).
  var root = screen_root()
  build_header(g_header, root)
  hide_scrollbar(root)

  v.show_idx = ui.screen == SC_PALETTE
  const COLS = 5
  const VIS_ROWS = 4
  let cell = int16(W div COLS)
  v.cells = @[]
  for vr in 0 ..< VIS_ROWS:
    for c in 0 ..< COLS:
      var s: SwatchCell
      s.box = mk_obj(root)
      s.box.pos(int16(c) * cell + 3, 28'i16 + int16(vr) * cell)
      s.box.size(cell - 6, cell - 6); s.box.no_scroll()
      if v.show_idx:
        s.idx = mk_label(s.box)
        s.idx.align(LV_ALIGN_TOP_LEFT, 2, 1); s.idx.text_color(INK_C)
        s.has_idx = true
      v.cells.add s
  v.ring = mk_obj(root)
  v.ring.size(cell - 2, cell - 2); v.ring.no_scroll()
  v.ring.border(RING_C, 2); v.ring.radius(4); v.ring.hidden(true)
  if v.show_idx:
    var bh = mk_label(root)
    bh.text("Hold to go back")
    bh.align(LV_ALIGN_BOTTOM_MID, 0, -2); bh.text_color(DIM_C)

proc update_palette(v: var PaletteView, ui: Ui, eng: Engine) =
  let p = eng.config.palette
  const COLS = 5
  const VIS_ROWS = 4
  let cell = int16(W div COLS)
  let total = p.count
  let rows = (total + COLS - 1) div COLS
  let sel_row = ui.sel div COLS
  let max_start = max(0, rows - VIS_ROWS)
  var start_row = sel_row - 1
  if start_row < 0: start_row = 0
  if start_row > max_start: start_row = max_start
  for vr in 0 ..< VIS_ROWS:
    for c in 0 ..< COLS:
      let ci = vr * COLS + c
      let r = start_row + vr
      let gi = r * COLS + c
      if r >= rows or gi >= total:
        v.cells[ci].box.hidden(true)
      else:
        v.cells[ci].box.hidden(false)
        let idx = gi + 1
        v.cells[ci].box.bg(p.swatch_color(idx))
        v.cells[ci].box.border(p.swatch_edge(idx), 2)
        if v.show_idx and v.cells[ci].has_idx:
          v.cells[ci].idx.text($idx)
  let sel_vr = sel_row - start_row
  let sel_c = ui.sel mod COLS
  if sel_vr >= 0 and sel_vr < VIS_ROWS and ui.sel < total:
    v.ring.hidden(false)
    v.ring.pos(int16(sel_c) * cell + 2, 28'i16 + int16(sel_vr) * cell - 1)
  else:
    v.ring.hidden(true)

# --- pad grid (retained, static) -------------------------------------------

type PadView = object

proc build_pad(v: var PadView) =
  ## 2x4 MPK pad grid (SPEC §4a); simplified labeled cells. Static layout.
  var root = screen_root()
  build_header(g_header, root)
  const COLS = 4
  let cell = int16(W div COLS)
  for pad in 0 ..< 8:
    var b = mk_obj(root)
    b.size(cell - 6, cell - 6)
    b.pos(int16(pad mod COLS) * cell + 3, 40'i16 + int16(pad div COLS) * cell)
    b.bg(PAD_CELL_C); b.no_scroll()
    var n = mk_label(b)
    n.text($(pad + 1)); n.align(LV_ALIGN_CENTER, 0, 0); n.text_color(INK_C)

var g_main_view: MainView
var g_list_view: ListView
var g_learn_view: LearnView
var g_confirm_view: ConfirmView
var g_pad_view: PadView
var g_keyboard_view: KeyboardView
var g_palette_view: PaletteView
var g_overlay: OverlayView
var g_tuner_view: ref TunerView   ## (only while it's up: its widgets cost nothing otherwise)
var g_built_screen = -1   ## ord(screen) built as persistent; -1 => immediate/none

proc fresh_screen() =
  ## Tear down the active screen for a rebuild: delete its widgets (including
  ## the shared title bar, so forget it until the next builder makes one) and
  ## reset to a true black background.
  clear_screen()
  g_header = Header()
  g_tuner_view = nil
  lv_scr_act().set_bg(Color())

proc render_reset*() =
  ## Start drawing over: the next `draw` builds its screen from scratch, the
  ## whole screen is drawn again, and LVGL's timers start their periods now.
  ## A mirror and the pedal it mirrors both do it at the same pass (its stream
  ## starting over: MIRROR.md), so they draw the same from there whatever each
  ## drew before.
  g_built_screen = -1
  lv_obj_invalidate(lv_scr_act())
  var t = lv_timer_get_next(nil)
  while t != nil:
    lv_timer_reset(t)
    t = lv_timer_get_next(t)

proc header_title*(ui: Ui, eng: Engine): string =
  ## What the title bar says: the screen's title, on the main screen the rig's
  ## name (a knob's value shows in the status, by name).
  ui.screen_title(eng.config)

proc draw*(ui: Ui, eng: Engine) =
  ## Build/update the active screen's widgets from state. On pico this runs on
  ## core1 whenever the frame signature changes; core1's loop separately drives
  ## LVGL's clock (lv_tick_inc) and pump (lv_timer_handler) EVERY iteration, so
  ## animations advance and invalidations flush even between signature changes.
  when not (defined(pico) or defined(sim_host)):
    # Host/single-core: feed LVGL its clock + run its timers here, since there is
    # no separate render loop.
    let now = eng.ticks_ms
    if last_tick_ms != 0 and now > last_tick_ms:
      lv_tick_inc(now - last_tick_ms)
    last_tick_ms = now

  if eng.board.is_headless: return

  if ui.screen == SC_MAIN:
    # Retained main screen. Rebuild only on a layout-structural change
    # (switches / status / switch count / log toggles); otherwise update in
    # place. The overlay's ring icon is the gear (enter setup) here.
    let s = eng.config.system
    if g_built_screen != ord(SC_MAIN) or
       g_main_view.switches != s.switches or
       g_main_view.status != s.status or
       g_main_view.n_sw != eng.config.switches.len or
       g_main_view.has_log != (s.log_midi != LM_NONE):
      fresh_screen()
      g_main_view = MainView()
      build_main(g_main_view, eng)
      g_overlay = OverlayView()
      build_overlay(g_overlay, 0)   # gear: hold to enter setup
      g_built_screen = ord(SC_MAIN)
    update_main(g_main_view, ui, eng)
    update_overlay(g_overlay, ui, eng)
  elif list_screen(ui.screen):
    # Retained path: persistent widgets, updated in place (see the scene ports).
    let its = ui.items(eng.config)
    if g_built_screen != ord(ui.screen) or g_list_view.n_rows != its.len or not g_list_view.same_shape(its):
      fresh_screen()
      g_list_view = ListView()
      build_list(g_list_view, ui, eng, its)
      g_overlay = OverlayView()
      build_overlay(g_overlay, 1)   # back arrow: hold to go back
      g_built_screen = ord(ui.screen)
    update_list(g_list_view, ui, eng, its)
    update_overlay(g_overlay, ui, eng)
  elif ui.screen == SC_LEARN:
    if g_built_screen != ord(SC_LEARN) or g_learn_view.remote != ui.learn.remote:
      fresh_screen()
      g_learn_view = LearnView()
      build_learn(g_learn_view, ui, eng)
      g_overlay = OverlayView()
      build_overlay(g_overlay, 1)   # back arrow: hold to leave
      g_built_screen = ord(SC_LEARN)
    update_learn(g_learn_view, ui, eng)
    update_overlay(g_overlay, ui, eng)
  elif ui.screen == SC_CONTROLS:
    # Retained: static widgets + an animated stomp icon (built once). Only the
    # hold-to-go-back overlay updates per frame.
    if g_built_screen != ord(SC_CONTROLS):
      fresh_screen()
      build_controls(eng.config.system.encoder_use == EU_MIDI)
      g_overlay = OverlayView()
      build_overlay(g_overlay, 1)   # back arrow: hold to go back
      g_built_screen = ord(SC_CONTROLS)
    update_overlay(g_overlay, ui, eng)
  elif ui.screen == SC_PROBE:
    if g_built_screen != ord(SC_PROBE):
      fresh_screen()
      build_probe()
      g_overlay = OverlayView()
      build_overlay(g_overlay, 1)   # back arrow: hold to go back
      g_built_screen = ord(SC_PROBE)
    update_overlay(g_overlay, ui, eng)
  elif ui.screen == SC_TUNER:
    if g_built_screen != ord(SC_TUNER):
      fresh_screen()
      g_tuner_view = new TunerView
      build_tuner(g_tuner_view[])
      g_overlay = OverlayView()
      build_overlay(g_overlay, 1)   # back arrow: hold to close it
      g_built_screen = ord(SC_TUNER)
    update_tuner(g_tuner_view[], ui, eng)
    update_overlay(g_overlay, ui, eng)
  elif ui.screen == SC_CONFIRM:
    if g_built_screen != ord(SC_CONFIRM):
      fresh_screen()
      g_confirm_view = ConfirmView()
      build_confirm(g_confirm_view)
      g_overlay = OverlayView()
      build_overlay(g_overlay, 1)
      g_built_screen = ord(SC_CONFIRM)
    update_confirm(g_confirm_view, ui)
    update_overlay(g_overlay, ui, eng)
  elif ui.screen == SC_PAD:
    if g_built_screen != ord(SC_PAD):
      fresh_screen()
      g_pad_view = PadView()
      build_pad(g_pad_view)
      g_overlay = OverlayView()
      build_overlay(g_overlay, 1)
      g_built_screen = ord(SC_PAD)
    update_overlay(g_overlay, ui, eng)
  elif ui.screen == SC_KEYBOARD:
    # Rebuild on a layout change (hex mode / key count); update selection + buffer.
    if g_built_screen != ord(SC_KEYBOARD) or
       g_keyboard_view.hex != ui.kbd.hex or
       g_keyboard_view.n_keys != ui.kbd_keys().len:
      fresh_screen()
      g_keyboard_view = KeyboardView()
      build_keyboard(g_keyboard_view, ui, eng)
      g_overlay = OverlayView()
      build_overlay(g_overlay, 1)
      g_built_screen = ord(SC_KEYBOARD)
    update_keyboard(g_keyboard_view, ui)
    update_overlay(g_overlay, ui, eng)
  elif ui.screen in {SC_PALETTE, SC_COLOR_PICK}:
    if g_built_screen != ord(ui.screen):
      fresh_screen()
      g_palette_view = PaletteView()
      build_palette(g_palette_view, ui, eng)
      g_overlay = OverlayView()
      build_overlay(g_overlay, 1)
      g_built_screen = ord(ui.screen)
    update_palette(g_palette_view, ui, eng)
    update_overlay(g_overlay, ui, eng)
  else:
    # Defensive fallback: every real screen has a retained path above. An unknown
    # screen gets a clean black frame + the hold overlay rather than stale pixels.
    let scr = lv_scr_act()
    lv_obj_clean(scr)
    g_header = Header()
    scr.set_bg(Color())
    if ui.hold_ring_visible(eng.ticks_ms):
      draw_hold_ring(ui, eng, scr)
    if eng.ticks_ms < ui.brightness_popup_until:
      draw_brightness_popup(ui, eng, scr)
    g_built_screen = -1   # force a rebuild when we next return to a retained screen

  # The shared title bar (every retained screen that has one built it).
  update_header(g_header, header_title(ui, eng), eng, usb_host = ui.usb_gear,
                gear_ready = ui.gear_on and ui.gear_midi, pads = ui.pads)

  when not (defined(pico) or defined(sim_host)):
    # Host/single-core flushes here; on pico core1's loop pumps lv_timer_handler.
    discard lv_timer_handler()
