## ui/scene.nim — thin idiomatic handle layer over the raw `lvgl.nim` bindings.
##
## Each screen in `render.nim` builds its widgets ONCE (holding the handles in a
## small view struct) and, each frame it's refreshed, sets their properties from
## the current state. This is retained mode used the way LVGL intends: persistent
## objects, mutated in place, so LVGL invalidates and reflushes only the regions
## that actually changed. See [[icaptain-binding-layers]].
##
## Why a `Widget` wrapper instead of raw `LvObj`: LVGL's property setters
## invalidate UNCONDITIONALLY — `lv_label_set_text` and every `lv_obj_set_style_*`
## call `lv_obj_invalidate` without comparing old vs new (verified in the vendored
## source; only `lv_arc_set_value` short-circuits). So blindly
## re-setting every property each frame would reflush the whole screen. The
## `Widget` caches each property's last-applied value and skips the LVGL call when
## unchanged — the dedup LVGL doesn't do for us. The cache is binding state (the
## widget's own current value), not a mirror of application state: callers just
## set from state every frame and only real changes cost anything.
##
## There is deliberately no reconciler and no per-event dirty tracking: screens
## hold named handles (plus fixed-size pools for the bounded list/grid), and
## lifetime is explicit (`del` / `clear_screen` → LVGL frees children recursively).
##
## Host build: the `lvgl` shim makes every call a no-op on a nil handle, so the
## caching logic still runs headless and is unit-tested.

import ./[lvgl, glyphs]
import ../models/palette  # Color

type
  Widget* = object
    ## A persistent LVGL object plus the last-applied value of each property we
    ## mutate, so setters can skip no-op LVGL calls (which would otherwise
    ## reflush). `obj` is nil on the host shim.
    obj*: LvObj
    has_text: bool
    c_text: string
    c_bg, c_fg, c_border, c_border_w, c_radius, c_font: int32
    c_x, c_y, c_w, c_h, c_align, c_ax, c_ay, c_arc, c_hidden, c_switch: int32
    one_line: bool     ## `ellipsize`d: one line high, in whatever font it has
    c_recolor, c_arc_color: int32
    c_src: pointer       ## an image's source (nil: none set yet)

const
  UNSET = low(int32)
  TRANSP = -2'i32    ## c_bg sentinel: background cleared (transparent)

proc pack(c: Color): int32 {.inline.} =
  int32((uint32(c.r) shl 16) or (uint32(c.g) shl 8) or uint32(c.b))

proc wrap(o: LvObj): Widget =
  Widget(obj: o, c_bg: UNSET, c_fg: UNSET, c_border: UNSET, c_border_w: UNSET,
         c_radius: UNSET, c_font: UNSET, c_x: UNSET, c_y: UNSET, c_w: UNSET,
         c_h: UNSET, c_align: UNSET, c_ax: UNSET, c_ay: UNSET, c_arc: UNSET,
         c_hidden: UNSET, c_switch: UNSET, c_recolor: UNSET, c_arc_color: UNSET)

# --- raw style helpers (on a bare LvObj; the Widget setters below cache) -----

const ACCENT = Color(r: 0x2f, g: 0x81, b: 0xff)

proc lv(c: Color): LvColor {.inline.} = lv_color_make(c.r, c.g, c.b)

proc set_bg*(o: LvObj, c: Color, sel = LV_PART_MAIN) =
  ## Opaque background fill.
  lv_obj_set_style_bg_color(o, lv(c), sel)
  lv_obj_set_style_bg_opa(o, LV_OPA_COVER, sel)

proc set_text_color*(o: LvObj, c: Color) =
  lv_obj_set_style_text_color(o, lv(c), LV_PART_MAIN)

proc font_for(px: int, bold: bool): ptr LvFont =
  ## Regular: the nearest Montserrat size at or below px (14/18/28): ASCII, the
  ## degree sign, the bullet and the LV_SYMBOL_*s lvgl.nim names (tools/font_subset.py).
  ## Bold: the generated Montserrat-Bold faces (14/18/28/40), ASCII only (symbols
  ## come from the regular fonts, which is all titles, <value> and the status need).
  if bold:
    if px >= 40: addr montserrat_bold_40
    elif px >= 28: addr montserrat_bold_28
    elif px >= 18: addr montserrat_bold_18
    else: addr montserrat_bold_14
  elif px >= 28: addr montserrat_28
  elif px >= 18: addr montserrat_18
  else: addr montserrat_14

proc set_font*(o: LvObj, px: int, bold = false) =
  lv_obj_set_style_text_font(o, font_for(px, bold), LV_PART_MAIN)

proc text_width*(s: string, px: int, bold = false): int =
  ## How wide `s` is on one line in that font (0 on the host, without LVGL).
  int(lv_txt_get_width(s.cstring, uint32(s.len), font_for(px, bold), 0, 0))

proc set_symbol*(o: LvObj, which: int) =
  ## A built-in LVGL symbol: 0 = settings gear (enter setup), 1 = back/return
  ## (NEW_LINE: the hooked arrow, closest to the prototype's curl), 2 = charging,
  ## 3 = USB.
  let sym = case which
    of 0: LV_SYMBOL_SETTINGS
    of 2: LV_SYMBOL_CHARGE
    of 3: LV_SYMBOL_USB
    else: LV_SYMBOL_NEW_LINE
  lv_label_set_text(o, sym.cstring)

proc style_hold_ring*(arc: LvObj) =
  ## The hold-countdown ring: a full 360 degree ring starting at the top, filling
  ## in the accent color over a translucent white track, on a dark masking disc,
  ## with no draggable knob. Value 0..100 via lv_arc_set_value.
  lv_arc_set_rotation(arc, 270)
  lv_arc_set_bg_angles(arc, 0, 360)
  lv_arc_set_range(arc, 0, 100)
  lv_obj_remove_style(arc, nil, LV_PART_KNOB)
  lv_obj_clear_flag(arc, LV_OBJ_FLAG_CLICKABLE)
  lv_obj_set_style_radius(arc, LV_RADIUS_CIRCLE, LV_PART_MAIN)
  arc.set_bg(Color(r: 0x0a, g: 0x0d, b: 0x14))
  lv_obj_set_style_pad_all(arc, 7, LV_PART_MAIN)
  lv_obj_set_style_arc_color(arc, lv(Color(r: 0xff, g: 0xff, b: 0xff)), LV_PART_MAIN)
  lv_obj_set_style_arc_opa(arc, LV_OPA_20, LV_PART_MAIN)
  lv_obj_set_style_arc_width(arc, 7, LV_PART_MAIN)
  lv_obj_set_style_arc_color(arc, lv(ACCENT), LV_PART_INDICATOR)
  lv_obj_set_style_arc_width(arc, 7, LV_PART_INDICATOR)

proc set_border*(o: LvObj, c: Color, width: int) =
  lv_obj_set_style_border_color(o, lv(c), LV_PART_MAIN)
  lv_obj_set_style_border_width(o, int16(width), LV_PART_MAIN)
  lv_obj_set_style_border_opa(o, LV_OPA_COVER, LV_PART_MAIN)

proc no_scroll*(o: LvObj) =
  lv_obj_clear_flag(o, LV_OBJ_FLAG_SCROLLABLE)
  lv_obj_set_scrollbar_mode(o, LV_SCROLLBAR_MODE_OFF)

proc make_panel*(parent: LvObj, x, y, w, h: int16, c: Color): LvObj =
  ## A clean filled panel (no theme border or padding), radius 4.
  result = lv_obj_create(parent)
  lv_obj_remove_style_all(result)
  lv_obj_set_pos(result, x, y)
  lv_obj_set_size(result, w, h)
  result.no_scroll()
  lv_obj_set_style_radius(result, 4, LV_PART_MAIN)
  result.set_bg(c)

# --- creation (parent is another Widget's obj, or the screen root) ---------

proc screen_root*(): Widget =
  ## The active screen object. Call after `init_display`.
  wrap(lv_scr_act())

proc mk_obj*(parent: Widget): Widget =
  ## A clean container/panel (theme chrome stripped).
  result = wrap(lv_obj_create(parent.obj))
  lv_obj_remove_style_all(result.obj)
proc mk_label*(parent: Widget): Widget  = wrap(lv_label_create(parent.obj))
proc mk_arc*(parent: Widget): Widget    = wrap(lv_arc_create(parent.obj))
proc mk_switch*(parent: Widget): Widget = wrap(lv_switch_create(parent.obj))
proc mk_img*(parent: Widget): Widget    = wrap(lv_img_create(parent.obj))

# --- images drawn from the alpha masks in glyphs.nim --------------------------

var g_turn: array[bool, ptr LvImgDsc]   ## made on first use, kept for good (LVGL's heap)
var g_knob: ptr LvImgDsc

proc alpha_image(packed: open_array[uint8], side: int): ptr LvImgDsc =
  ## A side x side image of a packed mask (`glyphs.pack`).
  result = lv_img_buf_alloc(int16(side), int16(side), LV_IMG_CF_ALPHA_8BIT)
  if result.is_nil: return  # the host shim, or LVGL's heap full
  var k = 0
  for a in mask_pixels(packed):
    lv_img_buf_set_px_alpha(result, int16(k mod side), int16(k div side), a)
    inc k

proc turn_arrow*(clockwise: bool): pointer =
  ## The ↻ (clockwise) or ↺ arrow, an image source for `image`.
  if g_turn[clockwise].is_nil:
    g_turn[clockwise] = alpha_image(if clockwise: TURN_CLOCKWISE else: TURN_COUNTER_CLOCKWISE, TURN_PX)
  g_turn[clockwise]

proc knob_icon*(): pointer =
  ## A knob (the ring a switch held toward knob editing shows), an image source.
  if g_knob.is_nil: g_knob = alpha_image(KNOB_ICON, KNOB_PX)
  g_knob

proc del*(w: var Widget) =
  ## Delete the object (LVGL frees its children recursively).
  if not w.obj.is_nil: lv_obj_del(w.obj)
  w.obj = LvObj(nil)

proc clear_screen*() =
  ## Drop every object on the active screen (used on screen change before a
  ## screen rebuilds its widgets). Views holding the now-dead handles must be
  ## rebuilt before use.
  lv_obj_clean(lv_scr_act())

# --- change-detecting setters (skip the LVGL call when unchanged) ----------

proc text*(w: var Widget, t: string) =
  if not w.has_text or w.c_text != t:
    w.has_text = true; w.c_text = t
    lv_label_set_text(w.obj, t.cstring)

proc bg*(w: var Widget, c: Color) =
  let p = pack(c)
  if w.c_bg != p:
    w.c_bg = p
    w.obj.set_bg(c)

proc text_color*(w: var Widget, c: Color) =
  let p = pack(c)
  if w.c_fg != p:
    w.c_fg = p
    w.obj.set_text_color(c)

proc pos*(w: var Widget, x, y: int16) =
  if w.c_x != x.int32 or w.c_y != y.int32:
    w.c_x = x.int32; w.c_y = y.int32
    lv_obj_set_pos(w.obj, x, y)

proc size*(w: var Widget, width, height: int16) =
  if w.c_w != width.int32 or w.c_h != height.int32:
    w.c_w = width.int32; w.c_h = height.int32
    lv_obj_set_size(w.obj, width, height)

proc align*(w: var Widget, a: uint8, dx, dy: int16) =
  if w.c_align != a.int32 or w.c_ax != dx.int32 or w.c_ay != dy.int32:
    w.c_align = a.int32; w.c_ax = dx.int32; w.c_ay = dy.int32
    lv_obj_align(w.obj, a, dx, dy)

proc border*(w: var Widget, c: Color, width: int) =
  let p = pack(c)
  if w.c_border != p or w.c_border_w != width.int32:
    w.c_border = p; w.c_border_w = width.int32
    w.obj.set_border(c, width)

proc radius*(w: var Widget, r: int) =
  if w.c_radius != r.int32:
    w.c_radius = r.int32
    lv_obj_set_style_radius(w.obj, int16(r), LV_PART_MAIN)

proc font*(w: var Widget, px: int, bold = false) =
  let key = (if bold: -px else: px).int32
  if w.c_font != key:
    w.c_font = key
    w.obj.set_font(px, bold)
    if w.one_line: lv_obj_set_height(w.obj, lv_font_get_line_height(font_for(px, bold)))

proc arc_value*(w: var Widget, v: int) =
  # lv_arc_set_value self-skips, but cache too for symmetry / host.
  if w.c_arc != v.int32:
    w.c_arc = v.int32
    lv_arc_set_value(w.obj, int16(v))

proc fill*(w: var Widget, c: Color, on: bool) =
  ## Selection fill: accent background when `on`, transparent otherwise. Used for
  ## list rows / dialog buttons whose highlight moves with the selection.
  if on:
    w.bg(c)
  elif w.c_bg != TRANSP:
    w.c_bg = TRANSP
    lv_obj_set_style_bg_opa(w.obj, LV_OPA_TRANSP, LV_PART_MAIN)

proc switch_state*(w: var Widget, on: bool) =
  ## Toggle LVGL's native CHECKED state so the theme draws (and animates) the
  ## switch itself — on = the theme accent, with the built-in knob slide.
  let v = int32(ord(on))
  if w.c_switch != v:
    w.c_switch = v
    if on: lv_obj_add_state(w.obj, LV_STATE_CHECKED)
    else:  lv_obj_clear_state(w.obj, LV_STATE_CHECKED)

proc image*(w: var Widget, src: pointer) =
  ## An image object's picture (`turn_arrow`, ...).
  if not src.is_nil and w.c_src != src:
    w.c_src = src
    lv_img_set_src(w.obj, src)

proc image_color*(w: var Widget, c: Color) =
  ## The color a one-color (alpha) image is drawn in.
  let p = pack(c)
  if w.c_recolor != p:
    w.c_recolor = p
    lv_obj_set_style_img_recolor(w.obj, lv(c), LV_PART_MAIN)
    lv_obj_set_style_img_recolor_opa(w.obj, LV_OPA_COVER, LV_PART_MAIN)

proc arc_color*(w: var Widget, c: Color) =
  ## An arc's filled part's color (the hold ring's is the accent otherwise).
  let p = pack(c)
  if w.c_arc_color != p:
    w.c_arc_color = p
    lv_obj_set_style_arc_color(w.obj, lv(c), LV_PART_INDICATOR)

proc hidden*(w: var Widget, h: bool) =
  ## Show/hide (for unused slots in a fixed-size row/swatch pool).
  let v = int32(ord(h))
  if w.c_hidden != v:
    w.c_hidden = v
    if h: lv_obj_add_flag(w.obj, LV_OBJ_FLAG_HIDDEN)
    else: lv_obj_clear_flag(w.obj, LV_OBJ_FLAG_HIDDEN)

# --- one-time passthroughs (call at build time; these never change) --------

proc no_scroll*(w: Widget)       = w.obj.no_scroll()
proc hide_scrollbar*(w: Widget)  =
  ## Keep it scrollable (so the selection can be scrolled into view) but hide
  ## the scrollbar.
  lv_obj_set_scrollbar_mode(w.obj, LV_SCROLLBAR_MODE_OFF)
proc center_text*(w: Widget, width: int16) =
  ## Fix a label's width and center its (possibly multi-line) text.
  lv_obj_set_width(w.obj, width)
  lv_obj_set_style_text_align(w.obj, LV_TEXT_ALIGN_CENTER, LV_PART_MAIN)
proc center_lines*(w: Widget) =
  ## Center a label's lines within it (it stays as wide as its widest).
  lv_obj_set_style_text_align(w.obj, LV_TEXT_ALIGN_CENTER, LV_PART_MAIN)
proc symbol*(w: Widget, which: int)       = w.obj.set_symbol(which)
proc hold_ring_style*(w: Widget)  = w.obj.style_hold_ring()  # value via arc_value
proc arc_reverse*(w: Widget)      = lv_arc_set_mode(w.obj, LV_ARC_MODE_REVERSE)  # fill counter-clockwise
proc scroll_to_view*(w: Widget)   = lv_obj_scroll_to_view(w.obj, 0)
proc right_text*(w: Widget, width: int16) =
  ## Fix a label's width and right-align its lines within it.
  lv_obj_set_width(w.obj, width)
  lv_obj_set_style_text_align(w.obj, LV_TEXT_ALIGN_RIGHT, LV_PART_MAIN)

proc ellipsize*(w: var Widget, width: int16) =
  ## Fix a label's width and keep it to one line: text that doesn't fit ends in
  ## "..." (the fonts have no ellipsis). LVGL only cuts a label to its height,
  ## and a label as high as its text just wraps, so it's one line high, in the
  ## font it has now and any it's given later (`font`).
  w.one_line = true
  lv_obj_set_width(w.obj, width)
  let set = w.c_font != UNSET                                   # (none set: the default, 14)
  lv_obj_set_height(w.obj, lv_font_get_line_height(
    if set: font_for(abs(w.c_font.int), w.c_font < 0) else: font_for(14, false)))
  lv_label_set_long_mode(w.obj, LV_LABEL_LONG_DOT)

proc switch_on_color*(w: Widget, c: Color) =
  ## Override a switch's "on" fill (the CHECKED-state indicator). A local style
  ## beats the theme's default (blue), so the toggle reads green when on while
  ## keeping the native state/animation.
  w.obj.set_bg(c, LV_PART_INDICATOR or LV_STATE_CHECKED.uint32)
