## Render the current `Ui` state to the ST7789 via LVGL (SPEC §9).
##
## The interaction model (`ui/model.nim` + `ui/nav.nim`) is the authoritative,
## tested behavior; this module turns that state into LVGL widgets, rebuilding
## the active screen's tree each frame (simple and robust for a 240x240 UI). On
## the host build the LVGL calls are the no-op shim, so the text builders still
## run headless and `nimble test` exercises the logic.
##
## Fidelity: this mirrors the prototype's structure (header/log/hint, show_state
## bars, setup lists, per-control editors, palette grid, color detail, keyboard,
## confirm, pad picker) using LVGL lists/labels/bars/arc. It is intentionally not
## pixel-perfect — fonts/spacing follow LVGL's default theme (SPEC §14) and a few
## flourishes are simplified (see the TODO notes).

import ../core
import ../models/[config, board, palette]
import ../engine
import ./model, ./nav, ./lvgl, ./scene

const
  W = 240'i16
  H = 240'i16
  HeaderGrey = Color(r: 0x1c, g: 0x22, b: 0x30)   # one status/header grey, every screen
  Ink        = Color(r: 0xe7, g: 0xea, b: 0xf1)

# --- small helpers ---------------------------------------------------------

proc set_bg(o: LvObj, c: Color) =
  icap_lv_set_bg(o, c.r, c.g, c.b, LV_PART_MAIN)

proc set_text(o: LvObj, c: Color) =
  icap_lv_set_text_color(o, c.r, c.g, c.b, LV_PART_MAIN)

proc label_at(parent: LvObj, text: string, x, y: int16): LvObj {.discardable.} =
  result = lv_label_create(parent)
  lv_label_set_text(result, text.cstring)
  lv_obj_set_pos(result, x, y)

const HeaderH = 26'i16

proc draw_header(scr: LvObj, title: string) =
  ## The consistent top status bar: a full-width grey strip (same grey on every
  ## screen, UI punch-list #6) with the title. The TOP corners are rounded and
  ## the bottom edge stays square — a rounded panel for the top, with a square
  ## panel painted over the lower part (LVGL 8.3 has no per-corner radius).
  const HdrR = 8'i16
  icap_lv_make_panel_round(scr, 0, 0, cint(W), cint(HeaderH),
                           HeaderGrey.r, HeaderGrey.g, HeaderGrey.b, cint(HdrR))
  icap_lv_make_panel_round(scr, 0, cint(HdrR), cint(W), cint(HeaderH - HdrR),
                           HeaderGrey.r, HeaderGrey.g, HeaderGrey.b, 0)
  let t = lv_label_create(scr)
  lv_label_set_text(t, title.cstring)
  # Small but BOLD title (Montserrat-Bold 14) — the grey bar carries the
  # structure; bold gives the title weight without making it large (R4 + fonts).
  icap_lv_set_font_bold(t, 14)
  lv_obj_align(t, LV_ALIGN_TOP_LEFT, 8, 5)
  set_text(t, Ink)

proc screen_title*(ui: Ui, cfg: Config): string =
  case ui.screen
  of SC_MAIN: cfg.system.name
  of SC_SETUP: "Setup"
  of SC_CONTROLS, SC_CONTROL_LIST: "Controls"
  of SC_EDIT:
    # Static control name (e.g. "Footswitch 3"), not the assigned name — so you
    # always know which physical control you're editing (UI punch-list R3).
    control_label(ui.edit_kind, ui.edit_index)
  of SC_PAD: cfg.switches[ui.edit_index].name & " . pad"
  of SC_MIDI: "MIDI"
  of SC_DISPLAY: "Display"
  of SC_PALETTE: "Palette"
  of SC_SYSTEM: "System"
  of SC_FIRSTRUN: "Pick a starting point"
  of SC_KEYBOARD: (if ui.kbd.hex: "Edit color" else: "Edit name")
  of SC_COLOR_DETAIL: "Color #" & $ui.color_detail_index
  of SC_COLOR_PICK: "Pick color"
  of SC_CONFIRM: "Confirm"
  of SC_PROBE: "Hardware probe"
  of SC_CUSTOM:
    (case ui.msg_target
     of MT_BOOT: "Boot message"
     of MT_SWITCH:
       (if ui.edit_index < cfg.switches.len and cfg.switches[ui.edit_index].cc_enabled:
         "Extra message" else: "Custom message"))
  of SC_GEAR: "Gear preset"

proc main_log_lines*(eng: Engine, show_state: bool): seq[string] =
  ## The main-screen event-log tail, newest last (SPEC §9a). Cap differs when
  ## the state bars are shown.
  let cap = if show_state: 9 else: 12
  for e in eng.log.newest(cap):
    result.add $e.event & (if e.label.len > 0: "  " & $e.label else: "")

proc join_lines(xs: seq[string]): string =
  for i, x in xs:
    if i > 0: result.add '\n'
    result.add x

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

proc draw_state_bar(eng: Engine, scr: LvObj, fromI, toI, y: int) =
  ## One MAX-style switch row: cells [fromI, toI) at vertical position y.
  ## off cell = dark panel + on-color text; on cell = on-color fill + off-color
  ## text (SPEC §9a / prototype stateBar).
  let cfg = eng.config
  let n = toI - fromI
  if n <= 0: return
  let cellw = int16(W div int16(max(1, n)))
  for k in 0 ..< n:
    let i = fromI + k
    let swc = cfg.switches[i]
    let onState = eng.sw[i].is_on
    let cell = lv_obj_create(scr)
    lv_obj_set_size(cell, cellw - 2, 28)
    lv_obj_set_pos(cell, int16(k) * cellw + 1, int16(y))
    icap_lv_no_scroll(cell)
    let onCol = cfg.palette.resolve(swc.on_color)
    let offCol = cfg.palette.resolve(swc.off_color)
    set_bg(cell, if onState: onCol else: Color(r: 0x1c, g: 0x22, b: 0x30))
    let nm = lv_label_create(cell)
    # Truncate to 4 chars so the name fits the cell (a 5th char gets clipped at
    # both ends by the centered layout; better to cut cleanly).
    let shown = (if swc.name.len > 4: swc.name[0 ..< 4] else: swc.name)
    lv_label_set_text(nm, shown.cstring)
    set_text(nm, if onState: offCol else: onCol)
    lv_obj_align(nm, LV_ALIGN_CENTER, 0, 0)

proc draw_enc_exp_bar(eng: Engine, scr: LvObj, y: int) =
  ## Status strip under the top switch row: encoder + expression values on the
  ## left, the battery meter on the right.
  let cfg = eng.config
  # Brighter panel strip so the status bar stands out from the black log.
  icap_lv_make_panel(scr, 4, cint(y - 2), cint(W - 8), 18, 0x1c, 0x22, 0x30)
  var txt = cfg.encoder.name & " " & $eng.enc_value
  for j, x in cfg.expression:
    txt.add "  " & x.name & " " & $eng.exp[j].last_sent
  let lbl = lv_label_create(scr)
  lv_label_set_text(lbl, txt.cstring)
  lv_obj_set_pos(lbl, 8, int16(y))
  set_text(lbl, Color(r: 0xc6, g: 0xcc, b: 0xd8))
  if cfg.system.show_battery:
    icap_lv_make_battery(scr, cint(W - 30), cint(y), cint(eng.battery_pct),
                         cint(ord(cfg.system.battery_charging)))

proc draw_main(ui: Ui, eng: Engine, scr: LvObj) =
  let s = eng.config.system
  var top = 0'i16
  var logBottom = 24'i16   # bottom space reserved for the hint

  if s.show_state:
    # MAX-style: top switch row, enc/exp+battery strip, log, hint, bottom row.
    draw_state_bar(eng, scr, 0, min(5, eng.config.switches.len), 0)
    draw_enc_exp_bar(eng, scr, 30)
    if eng.config.switches.len > 5:
      draw_state_bar(eng, scr, 5, eng.config.switches.len, int(H - 30))
    top = 48
    logBottom = 44           # clear the hint and the bottom switch row
  else:
    # Not in MAX-state mode: still show the consistent grey header bar (with the
    # config name), and the battery on it when enabled (UI punch-list #6).
    draw_header(scr, s.name)
    if s.show_battery:
      icap_lv_make_battery(scr, cint(W - 34), 7, cint(eng.battery_pct),
                           cint(ord(s.battery_charging)))
    top = 26

  # Event log (fills the middle, down to the hint; newest at the bottom).
  if s.show_event_log:
    let lines = main_log_lines(eng, s.show_state)
    let log = lv_label_create(scr)
    lv_obj_set_pos(log, 6, top + 2)
    lv_obj_set_size(log, W - 12, H - top - logBottom)
    lv_label_set_text(log, join_lines(lines).cstring)

  # Hint (centered); above the bottom switch row when show_state is on.
  let hint = lv_label_create(scr)
  lv_label_set_text(hint, "Hold for setup")
  lv_obj_align(hint, LV_ALIGN_BOTTOM_MID, 0, (if s.show_state: -32'i16 else: -2'i16))
  set_text(hint, Color(r: 0x63, g: 0x6d, b: 0x82))

proc draw_palette(ui: Ui, eng: Engine, scr: LvObj) =
  ## Swatch grid, windowed around the selection (5x4 visible), selection shown as
  ## an accent ring. Index numbers appear only in the Palette editor, not in the
  ## normal color pickers (SC_COLOR_PICK). No stray scrollbar.
  draw_header(scr, ui.screen_title(eng.config))
  icap_lv_hide_scrollbar(scr)
  let p = eng.config.palette
  const cols = 5
  const visRows = 4
  let cell = int16(W div cols)
  let total = p.count
  let rows = (total + cols - 1) div cols
  let selRow = ui.sel div cols
  let maxStart = max(0, rows - visRows)
  var startRow = selRow - 1
  if startRow < 0: startRow = 0
  if startRow > maxStart: startRow = maxStart
  let showIdx = ui.screen == SC_PALETTE
  for vr in 0 ..< visRows:
    let r = startRow + vr
    if r >= rows: break
    for c in 0 ..< cols:
      let gi = r * cols + c            # 0-based swatch index
      if gi >= total: break
      let idx = gi + 1                 # palette index 1..count
      let sw = lv_obj_create(scr)
      lv_obj_set_size(sw, cell - 6, cell - 6)
      lv_obj_set_pos(sw, int16(c) * cell + 3, 28'i16 + int16(vr) * cell)
      icap_lv_no_scroll(sw)
      set_bg(sw, p.swatch_color(idx))              # washed pastel for dim entries (#1)
      let edge = p.swatch_edge(idx)
      icap_lv_set_border(sw, edge.r, edge.g, edge.b, 2)   # saturated hue outline
      if gi == ui.sel:
        icap_lv_sel_ring(sw)                       # outline ring AROUND the hue edge
      if showIdx:
        let m = lv_label_create(sw)
        lv_label_set_text(m, ($idx).cstring)
        lv_obj_align(m, LV_ALIGN_TOP_LEFT, 2, 1)
  if ui.screen == SC_PALETTE:
    let bh = lv_label_create(scr)
    lv_label_set_text(bh, "Hold to go back")
    lv_obj_align(bh, LV_ALIGN_BOTTOM_MID, 0, -2)
    set_text(bh, Color(r: 0x63, g: 0x6d, b: 0x82))

proc draw_keyboard(ui: Ui, eng: Engine, scr: LvObj) =
  ## On-screen grid keyboard: character keys in a grid, wide BKSP/DONE on the
  ## last row, the selected key filled with the accent, and the edit buffer shown
  ## with a cursor bar.
  let ink   = Color(r: 0xe7, g: 0xea, b: 0xf1)
  let white = Color(r: 0xff, g: 0xff, b: 0xff)
  let base  = Color(r: 0x1c, g: 0x22, b: 0x30)
  let wide  = Color(r: 0x2a, g: 0x32, b: 0x44)
  draw_header(scr, ui.screen_title(eng.config))
  # Buffer with a trailing cursor bar.
  let buf = label_at(scr, ui.kbd.buffer & "|", 8, 26)
  set_text(buf, white)

  let keys = ui.kbd_keys()
  let nChar = keys.len - 2                       # last two are BKSP, DONE
  let cols = (if ui.kbd.hex: 8 else: 10)
  let cw = int16(int(W) div cols)
  const kh = 24'i16
  const gap = 3'i16
  const top = 52'i16

  proc key_cell(idx: int, x, y, w, h: int16, bg: Color) =
    let selected = idx == ui.kbd.sel
    let cell = icap_lv_make_row(scr, x, y, w, h, (if selected: 1 else: 0))
    if not selected:
      set_bg(cell, bg)
      icap_lv_round(cell, 4)
    let lb = lv_label_create(cell)
    lv_label_set_text(lb, keys[idx].cstring)
    lv_obj_align(lb, LV_ALIGN_CENTER, 0, 0)
    set_text(lb, (if selected: white else: ink))

  for i in 0 ..< nChar:
    let r = int16(i div cols)
    let c = int16(i mod cols)
    key_cell(i, c * cw + 2'i16, top + r * (kh + gap), cw - gap, kh, base)

  let rows = int16((nChar + cols - 1) div cols)
  let wy = top + rows * (kh + gap) + 6'i16
  let halfw = int16(int(W) div 2) - 6'i16
  key_cell(nChar,     4'i16,            wy, halfw, kh + 4'i16, wide)  # BKSP
  key_cell(nChar + 1, int16(int(W) div 2) + 2'i16, wy, halfw, kh + 4'i16, wide)  # DONE

proc draw_confirm(ui: Ui, eng: Engine, scr: LvObj) =
  ## A real centered dialog (matches the prototype, punch-list R5): question +
  ## wrapped detail + two Yes/No buttons; the selected button is accent-filled
  ## (no more text jumping around). Rotate moves the selection, click chooses,
  ## hold cancels.
  let muted = Color(r: 0x8b, g: 0x93, b: 0xa7)
  let msg = lv_label_create(scr)
  lv_label_set_text(msg, ui.confirm.msg.cstring)
  icap_lv_center_text(msg, W - 20)
  icap_lv_set_font(msg, 18)
  lv_obj_align(msg, LV_ALIGN_TOP_MID, 0, 34)
  set_text(msg, Ink)
  if ui.confirm.detail.len > 0:
    let det = lv_label_create(scr)
    lv_label_set_text(det, ui.confirm.detail.cstring)
    icap_lv_center_text(det, W - 32)        # fixed width => wraps, nothing chopped
    lv_obj_align(det, LV_ALIGN_TOP_MID, 0, 68)
    set_text(det, muted)

  const bw = 74'i16
  const bh = 36'i16
  const gap = 12'i16
  let bx = (W - (bw * 2 + gap)) div 2
  let by = 182'i16
  proc button(x: int16, label: string, sel: bool) =
    let b = icap_lv_make_button(scr, x, by, bw, bh, (if sel: 1 else: 0))
    let l = lv_label_create(b)
    lv_label_set_text(l, label.cstring)
    lv_obj_align(l, LV_ALIGN_CENTER, 0, 0)
    set_text(l, (if sel: Color(r: 0xff, g: 0xff, b: 0xff) else: Ink))
  button(bx, "Yes", ui.confirm_sel == 0)
  button(bx + bw + gap, "No", ui.confirm_sel == 1)

  let bh2 = lv_label_create(scr)
  lv_label_set_text(bh2, "Hold to cancel")
  lv_obj_align(bh2, LV_ALIGN_BOTTOM_MID, 0, -2)
  set_text(bh2, Color(r: 0x63, g: 0x6d, b: 0x82))

proc draw_pad(ui: Ui, eng: Engine, scr: LvObj) =
  draw_header(scr, ui.screen_title(eng.config))
  # Lineart MPK pad view: 2x4 grid, bank A/B (SPEC §4a). Simplified to labelled
  # cells; the assigned/used pads are tinted. TODO(P3): true lineart image.
  const cols = 4
  let cell = int16(W div cols)
  for pad in 0 ..< 8:
    let b = lv_obj_create(scr)
    lv_obj_set_size(b, cell - 6, cell - 6)
    lv_obj_set_pos(b, int16(pad mod cols) * cell + 3,
                      40'i16 + int16(pad div cols) * cell)
    set_bg(b, Color(r: 0x22, g: 0x22, b: 0x22))
    let n = lv_label_create(b)
    lv_label_set_text(n, ($(pad + 1)).cstring)
    lv_obj_align(n, LV_ALIGN_CENTER, 0, 0)

# --- hold-countdown ring overlay (SPEC §9g) --------------------------------

proc draw_hold_ring(ui: Ui, eng: Engine, scr: LvObj) =
  # Full translucent progress ring with the action icon in the centre (matches the
  # prototype's holdring, not an 8-to-4 gauge). Icon: gear = enter setup on the
  # main screen; left arrow = back/up elsewhere.
  let arc = lv_arc_create(scr)
  lv_obj_set_size(arc, 108, 108)
  lv_obj_align(arc, LV_ALIGN_CENTER, 0, 0)
  icap_lv_hold_ring(arc, cint(ui.hold_progress(eng.ticks_ms) * 100))
  let ic = lv_label_create(arc)
  icap_lv_set_symbol(ic, (if ui.screen == SC_MAIN: 0'i32 else: 1'i32))
  icap_lv_set_font(ic, 28)                    # large gear / ← arrow (punch-list #2)
  lv_obj_align(ic, LV_ALIGN_CENTER, 0, 0)

# --- entry point -----------------------------------------------------------

proc init_display*() =
  ## Bring up LVGL + the display driver once at boot (no-op on the host shim and
  ## on headless boards). Safe to call unconditionally; `draw` guards headless.
  icap_display_init()

var last_tick_ms: uint32

proc draw_brightness_popup(ui: Ui, eng: Engine, scr: LvObj) =
  ## Transient centered "Brightness: N%" readout shown while the encoder adjusts
  ## brightness (composited on top, like the hold ring).
  const w = 160'i16
  const h = 46'i16
  icap_lv_make_panel(scr, (W - w) div 2, (H - h) div 2, w, h, 0x2a, 0x32, 0x44)
  let lbl = lv_label_create(scr)
  lv_label_set_text(lbl, ("Brightness: " & $eng.config.system.brightness & "%").cstring)
  lv_obj_align(lbl, LV_ALIGN_CENTER, 0, 0)
  set_text(lbl, Color(r: 0xff, g: 0xff, b: 0xff))

# === retained scene ports (SPEC §14, binding layers) =======================
# These screens hold persistent LVGL objects (scene.Widget) and update them in
# place each frame, so LVGL reflushes only what changed. Unported screens still
# use the immediate `lv_obj_clean` + rebuild path below. See [[icaptain-binding-layers]].

const
  AccentC = Color(r: 0x2f, g: 0x81, b: 0xff)
  InkC    = Color(r: 0xe7, g: 0xea, b: 0xf1)
  DimC    = Color(r: 0x63, g: 0x6d, b: 0x82)
  MutedC  = Color(r: 0x8b, g: 0x93, b: 0xa7)
  WhiteC  = Color(r: 0xff, g: 0xff, b: 0xff)
  SepC    = Color(r: 0x26, g: 0x2c, b: 0x3a)
  GreenC  = Color(r: 0x1f, g: 0x9d, b: 0x57)   # switch "on" fill

type
  ListRow = object
    box, label, right, chev, sep: Widget
    r_toggle, r_value, r_color, is_note, has_note_val, has_chev, has_sep, openable: bool

  ListView = object
    hdr_top, hdr_bot, title, preview, cont, hint: Widget
    has_preview: bool
    rows: seq[ListRow]
    n_rows: int
    last_sel: int

  OverlayView = object
    ring, ring_icon, popup, popup_label: Widget

proc list_screen(s: Screen): bool =
  s in {SC_SETUP, SC_MIDI, SC_DISPLAY, SC_SYSTEM, SC_EDIT, SC_FIRSTRUN, SC_COLOR_DETAIL}

proc build_list(v: var ListView, ui: Ui, eng: Engine, its: seq[MenuItem]) =
  ## Create the persistent widgets for the current list screen. Static geometry
  ## is set here; state-dependent properties are set every frame in `update_list`.
  var root = screen_root()
  const HdrR = 8'i16
  v.hdr_top = mk_obj(root)
  v.hdr_top.pos(0, 0); v.hdr_top.size(W, HeaderH); v.hdr_top.radius(HdrR)
  v.hdr_top.bg(HeaderGrey); v.hdr_top.no_scroll()
  v.hdr_bot = mk_obj(root)
  v.hdr_bot.pos(0, HdrR); v.hdr_bot.size(W, HeaderH - HdrR); v.hdr_bot.radius(0)
  v.hdr_bot.bg(HeaderGrey); v.hdr_bot.no_scroll()
  v.title = mk_label(root)
  v.title.font(14, bold = true); v.title.align(LV_ALIGN_TOP_LEFT, 8, 5)
  v.title.text_color(InkC)

  var listTop = 26'i16
  v.has_preview = ui.screen == SC_COLOR_DETAIL
  if v.has_preview:
    const pw = 120'i16
    const ph = 34'i16
    v.preview = mk_obj(root)
    v.preview.pos((W - pw) div 2, 30); v.preview.size(pw, ph)
    v.preview.radius(5); v.preview.no_scroll()
    listTop = 30'i16 + ph + 6'i16

  v.cont = mk_obj(root)
  v.cont.pos(0, listTop); v.cont.size(W, H - listTop - 22)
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
      r.right.switch_on_color(GreenC)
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
    of II_NAV, II_ACTION:
      if it.openable:
        r.has_chev = true
        r.chev = mk_label(r.box); r.chev.text(">"); r.chev.align(LV_ALIGN_RIGHT_MID, -8, 0)
    of II_NOTE:
      r.has_sep = true
      r.sep = mk_obj(v.cont)
      r.sep.pos(8, int16(i * RH + RH - 1)); r.sep.size(W - 16, 1)
      r.sep.bg(SepC); r.sep.no_scroll()
      if it.value.len > 0:
        r.has_note_val = true
        r.right = mk_label(r.box); r.right.align(LV_ALIGN_RIGHT_MID, -8, 0)
    v.rows.add r

  v.hint = mk_label(root)
  v.hint.text("Hold to go back"); v.hint.align(LV_ALIGN_BOTTOM_MID, 0, -2)
  v.hint.text_color(DimC)
  v.n_rows = its.len
  v.last_sel = -1

proc update_list(v: var ListView, ui: Ui, eng: Engine, its: seq[MenuItem]) =
  ## Set every state-dependent property; change-detecting setters make unchanged
  ## rows cost nothing, so a moved selection reflushes only the two rows involved.
  v.title.text(ui.screen_title(eng.config))
  if v.has_preview:
    let sc = eng.config.palette.swatch_color(ui.color_detail_index)
    let se = eng.config.palette.swatch_edge(ui.color_detail_index)
    v.preview.bg(sc); v.preview.border(se, 2)
  for i in 0 ..< v.rows.len:
    let it = its[i]
    let sel = (i == ui.sel) and not v.rows[i].is_note
    v.rows[i].box.fill(AccentC, sel)
    v.rows[i].label.text(it.label)
    v.rows[i].label.text_color(if sel: WhiteC elif v.rows[i].is_note: DimC else: InkC)
    if v.rows[i].r_toggle:
      v.rows[i].right.switch_state(it.toggle_on)
    elif v.rows[i].r_value:
      let editing = sel and ui.editing and it.editable
      v.rows[i].right.text(if editing: "< " & it.value & " >" else: it.value)
      v.rows[i].right.text_color(if sel: WhiteC else: MutedC)
      v.rows[i].right.font(if editing: 18 else: 14, bold = editing)
    elif v.rows[i].r_color:
      v.rows[i].right.bg(eng.config.palette.swatch_color(it.color_index))
      v.rows[i].right.border(eng.config.palette.swatch_edge(it.color_index), 2)
    elif v.rows[i].has_note_val:
      v.rows[i].right.text(it.value); v.rows[i].right.text_color(DimC)
    if v.rows[i].has_chev:
      v.rows[i].chev.text_color(if sel: WhiteC else: MutedC)
  if ui.sel != v.last_sel:
    v.last_sel = ui.sel
    if ui.sel >= 0 and ui.sel < v.rows.len and not v.rows[ui.sel].is_note:
      v.rows[ui.sel].box.scroll_to_view()

proc build_overlay(v: var OverlayView) =
  ## Persistent hold-ring + brightness popup, built once per screen, hidden until
  ## needed. Because they persist, the hold ring animates by updating one arc
  ## value per frame — LVGL reflushes only the ring, so it's smooth.
  var root = screen_root()
  v.ring = mk_arc(root)
  v.ring.size(108, 108); v.ring.align(LV_ALIGN_CENTER, 0, 0)
  v.ring.hold_ring_style(); v.ring.hidden(true)
  v.ring_icon = mk_label(v.ring)
  v.ring_icon.font(28); v.ring_icon.align(LV_ALIGN_CENTER, 0, 0)
  v.ring_icon.symbol(1)   # back/return arrow (list screens always go back)

  v.popup = mk_obj(root)
  v.popup.size(160, 46); v.popup.align(LV_ALIGN_CENTER, 0, 0)
  v.popup.bg(Color(r: 0x2a, g: 0x32, b: 0x44)); v.popup.radius(4)
  v.popup.no_scroll(); v.popup.hidden(true)
  v.popup_label = mk_label(v.popup)
  v.popup_label.align(LV_ALIGN_CENTER, 0, 0); v.popup_label.text_color(WhiteC)

proc update_overlay(v: var OverlayView, ui: Ui, eng: Engine) =
  let ringVisible = ui.hold_ring_visible(eng.ticks_ms)
  v.ring.hidden(not ringVisible)
  if ringVisible:
    v.ring.arc_value(int(ui.hold_progress(eng.ticks_ms) * 100))
  let popupVisible = eng.ticks_ms < ui.brightness_popup_until
  v.popup.hidden(not popupVisible)
  if popupVisible:
    v.popup_label.text("Brightness: " & $eng.config.system.brightness & "%")

var g_list_view: ListView
var g_overlay: OverlayView
var g_built_screen = -1   ## ord(screen) built as persistent; -1 => immediate/none

proc draw*(ui: Ui, eng: Engine) =
  ## Build/update the active screen's widgets from state. On pico this runs on
  ## core1 whenever the frame signature changes; core1's loop separately drives
  ## LVGL's clock (lv_tick_inc) and pump (lv_timer_handler) EVERY iteration, so
  ## animations advance and invalidations flush even between signature changes.
  when not defined(pico):
    # Host/single-core: feed LVGL its clock + run its timers here, since there is
    # no separate render loop.
    let now = eng.ticks_ms
    if last_tick_ms != 0 and now > last_tick_ms:
      lv_tick_inc(now - last_tick_ms)
    last_tick_ms = now

  if eng.board.is_headless: return

  if list_screen(ui.screen):
    # Retained path: persistent widgets, updated in place (see the scene ports).
    let its = ui.items(eng.config)
    if g_built_screen != ord(ui.screen) or g_list_view.n_rows != its.len:
      clear_screen()
      icap_lv_set_bg(lv_scr_act(), 0, 0, 0, LV_PART_MAIN)   # true black background
      g_list_view = ListView()
      build_list(g_list_view, ui, eng, its)
      g_overlay = OverlayView()
      build_overlay(g_overlay)
      g_built_screen = ord(ui.screen)
    update_list(g_list_view, ui, eng, its)
    update_overlay(g_overlay, ui, eng)
  else:
    # Immediate path: screens not yet ported to the scene layer rebuild their
    # tree each frame. Leaving a list screen invalidates the retained tree.
    let scr = lv_scr_act()
    lv_obj_clean(scr)
    icap_lv_set_bg(scr, 0, 0, 0, LV_PART_MAIN)   # true black background
    case ui.screen
    of SC_MAIN: draw_main(ui, eng, scr)
    of SC_PALETTE, SC_COLOR_PICK: draw_palette(ui, eng, scr)
    of SC_KEYBOARD: draw_keyboard(ui, eng, scr)
    of SC_CONFIRM: draw_confirm(ui, eng, scr)
    of SC_PAD: draw_pad(ui, eng, scr)
    of SC_CONTROLS:
      draw_header(scr, "Controls")
      # Centered glowing stomp-switch icon (punch-list #4).
      icap_lv_stomp_icon(scr, W div 2, 92, 54)
      let big = lv_label_create(scr)
      lv_label_set_text(big,
        "Press a switch, move a pedal,\nor turn/press the encoder\nto set it up.")
      icap_lv_center_text(big, W - 24)
      lv_obj_align(big, LV_ALIGN_TOP_MID, 0, 138)
      set_text(big, Ink)
      # Visible hint for the (non-hidden) double-click list gesture (punch-list #5).
      let dh = lv_label_create(scr)
      lv_label_set_text(dh, "Double-click: all controls")
      lv_obj_align(dh, LV_ALIGN_BOTTOM_MID, 0, -20)
      set_text(dh, Color(r: 0x8b, g: 0x93, b: 0xa7))
      let bh = lv_label_create(scr)
      lv_label_set_text(bh, "Hold to go back")
      lv_obj_align(bh, LV_ALIGN_BOTTOM_MID, 0, -2)
      set_text(bh, Color(r: 0x63, g: 0x6d, b: 0x82))
    else: discard   # list screens handled by the retained path above

    if ui.hold_ring_visible(eng.ticks_ms):
      draw_hold_ring(ui, eng, scr)
    if eng.ticks_ms < ui.brightness_popup_until:
      draw_brightness_popup(ui, eng, scr)
    g_built_screen = -1   # force a rebuild when we next return to a list screen

  when not defined(pico):
    # Host/single-core flushes here; on pico core1's loop pumps lv_timer_handler.
    discard lv_timer_handler()
