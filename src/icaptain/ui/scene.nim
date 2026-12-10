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
## source; only `lv_arc_set_value`/`lv_bar_set_value` short-circuit). So blindly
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

import ./lvgl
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

const
  UNSET = low(int32)
  TRANSP = -2'i32    ## c_bg sentinel: background cleared (transparent)

proc pack(c: Color): int32 {.inline.} =
  int32((uint32(c.r) shl 16) or (uint32(c.g) shl 8) or uint32(c.b))

proc wrap(o: LvObj): Widget =
  Widget(obj: o, c_bg: UNSET, c_fg: UNSET, c_border: UNSET, c_border_w: UNSET,
         c_radius: UNSET, c_font: UNSET, c_x: UNSET, c_y: UNSET, c_w: UNSET,
         c_h: UNSET, c_align: UNSET, c_ax: UNSET, c_ay: UNSET, c_arc: UNSET,
         c_hidden: UNSET, c_switch: UNSET)

# --- creation (parent is another Widget's obj, or the screen root) ---------

proc screen_root*(): Widget =
  ## The active screen object. Call after `icap_display_init`.
  wrap(lv_scr_act())

proc mk_obj*(parent: Widget): Widget =
  ## A clean container/panel (theme chrome stripped, like the old icap_lv_make_*).
  result = wrap(lv_obj_create(parent.obj))
  lv_obj_remove_style_all(result.obj)
proc mk_label*(parent: Widget): Widget  = wrap(lv_label_create(parent.obj))
proc mk_arc*(parent: Widget): Widget    = wrap(lv_arc_create(parent.obj))
proc mk_bar*(parent: Widget): Widget    = wrap(lv_bar_create(parent.obj))
proc mk_switch*(parent: Widget): Widget = wrap(lv_switch_create(parent.obj))
proc mk_img*(parent: Widget): Widget    = wrap(lv_img_create(parent.obj))

proc del*(w: var Widget) =
  ## Delete the object (LVGL frees its children recursively).
  if not w.obj.isNil: lv_obj_del(w.obj)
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
    icap_lv_set_bg(w.obj, c.r, c.g, c.b, LV_PART_MAIN)

proc text_color*(w: var Widget, c: Color) =
  let p = pack(c)
  if w.c_fg != p:
    w.c_fg = p
    icap_lv_set_text_color(w.obj, c.r, c.g, c.b, LV_PART_MAIN)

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
    icap_lv_set_border(w.obj, c.r, c.g, c.b, cint(width))

proc radius*(w: var Widget, r: int) =
  if w.c_radius != r.int32:
    w.c_radius = r.int32
    icap_lv_round(w.obj, cint(r))

proc font*(w: var Widget, px: int, bold = false) =
  let key = (if bold: -px else: px).int32
  if w.c_font != key:
    w.c_font = key
    if bold: icap_lv_set_font_bold(w.obj, cint(px))
    else:    icap_lv_set_font(w.obj, cint(px))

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
    icap_lv_clear_bg(w.obj)

proc switch_state*(w: var Widget, on: bool) =
  ## Toggle LVGL's native CHECKED state so the theme draws (and animates) the
  ## switch itself — on = the theme accent, with the built-in knob slide.
  let v = int32(ord(on))
  if w.c_switch != v:
    w.c_switch = v
    if on: lv_obj_add_state(w.obj, LV_STATE_CHECKED)
    else:  lv_obj_clear_state(w.obj, LV_STATE_CHECKED)

proc hidden*(w: var Widget, h: bool) =
  ## Show/hide (for unused slots in a fixed-size row/swatch pool).
  let v = int32(ord(h))
  if w.c_hidden != v:
    w.c_hidden = v
    if h: lv_obj_add_flag(w.obj, LV_OBJ_FLAG_HIDDEN)
    else: lv_obj_clear_flag(w.obj, LV_OBJ_FLAG_HIDDEN)

# --- one-time passthroughs (call at build time; these never change) --------

proc no_scroll*(w: Widget)       = icap_lv_no_scroll(w.obj)
proc hide_scrollbar*(w: Widget)  = icap_lv_hide_scrollbar(w.obj)
proc center_text*(w: Widget, width: int16) = icap_lv_center_text(w.obj, cint(width))
proc symbol*(w: Widget, which: int)       = icap_lv_set_symbol(w.obj, cint(which))
proc hold_ring_style*(w: Widget)  = icap_lv_hold_ring(w.obj, 0)  # style only; value via arc_value
proc arc_reverse*(w: Widget)      = lv_arc_set_mode(w.obj, LV_ARC_MODE_REVERSE)  # fill counter-clockwise
proc scroll_to_view*(w: Widget)   = lv_obj_scroll_to_view(w.obj, 0)
proc right_text*(w: Widget, width: int16) =
  ## Fix a label's width and right-align its lines within it.
  lv_obj_set_width(w.obj, width)
  lv_obj_set_style_text_align(w.obj, LV_TEXT_ALIGN_RIGHT, LV_PART_MAIN)

proc ellipsize*(w: Widget, width: int16) =
  ## Fix a label's width; text that doesn't fit ends in "...".
  lv_obj_set_width(w.obj, width)
  lv_label_set_long_mode(w.obj, LV_LABEL_LONG_DOT)

proc switch_on_color*(w: Widget, c: Color) =
  ## Override a switch's "on" fill (the CHECKED-state indicator). A local style
  ## beats the theme's default (blue), so the toggle reads green when on while
  ## keeping the native state/animation.
  icap_lv_set_bg(w.obj, c.r, c.g, c.b, LV_PART_INDICATOR or LV_STATE_CHECKED.uint32)
