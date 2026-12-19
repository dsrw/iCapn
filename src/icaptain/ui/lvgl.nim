## Hand-written LVGL 8.3.11 bindings (SPEC §14).
##
## Per SPEC §14 and the P3 decision (futhark could not cleanly bind LVGL — see
## `lvgl_explore/` in git history, commit 6e5ff24), we hand-declare ONLY the
## surface v1 uses. This is the raw layer: real `lv_*` names and C types;
## `ui/scene.nim` is the idiomatic layer the UI uses.
##
## Each binding is declared once with `{.lv.}`. With `-d:useLvgl` (the device
## build) it is an `importc` against the vendored LVGL; without it (the host
## tests and headless builds) it becomes a no-op returning a default value, so
## the UI compiles and its logic runs headless.

import std/macros

macro lv(p: untyped): untyped =
  ## Bind a proc declaration to LVGL (device) or make it a no-op (host).
  result = p
  when defined(use_lvgl):
    result.add_pragma(ident"importc")
    result.add_pragma(ident"cdecl")
    result.add_pragma(new_colon_expr(ident"header", new_lit"lvgl/lvgl.h"))
  else:
    result.body = new_stmt_list(nnkDiscardStmt.new_tree(new_empty_node()))

when defined(use_lvgl):
  {.pass_c: "-DLV_CONF_INCLUDE_SIMPLE".}
  type
    LvColor* {.importc: "lv_color_t", header: "lvgl/lvgl.h".} = object
      ## By-value C union (16 bits at LV_COLOR_DEPTH 16). Only ever made by
      ## lv_color_make and passed straight back to LVGL.
    LvFont* {.importc: "lv_font_t", header: "lvgl/lvgl.h".} = object
    LvArea* {.importc: "lv_area_t", header: "lvgl/lvgl.h".} = object
      x1*, y1*, x2*, y2*: int16
    LvDispDrawBuf* {.importc: "lv_disp_draw_buf_t", header: "lvgl/lvgl.h".} = object
    LvDispDrv* {.importc: "lv_disp_drv_t", header: "lvgl/lvgl.h".} = object
      hor_res*, ver_res*: int16
      flush_cb*: pointer       ## void (*)(lv_disp_drv_t*, const lv_area_t*, lv_color_t*)
      draw_buf*: ptr LvDispDrawBuf
    LvAnim* {.importc: "lv_anim_t", header: "lvgl/lvgl.h".} = object
    LvImgDsc* {.importc: "lv_img_dsc_t", header: "lvgl/lvgl.h".} = object
      ## An image's header and pixels; only ever made by lv_img_buf_alloc.
else:
  type
    LvColor* = object
    LvFont* = object
    LvArea* = object
      x1*, y1*, x2*, y2*: int16
    LvDispDrawBuf* = object
    LvDispDrv* = object
      hor_res*, ver_res*: int16
      flush_cb*: pointer
      draw_buf*: ptr LvDispDrawBuf
    LvAnim* = object
    LvImgDsc* = object

type
  LvObj* = distinct pointer
    ## Opaque `lv_obj_t*` handle; nil on the host.
  LvAnimExec* = proc (obj: pointer, v: int32) {.cdecl.}

proc is_nil*(o: LvObj): bool {.inline.} = pointer(o).is_nil

const
  # lv_align_t (src/misc/lv_area.h)
  LV_ALIGN_DEFAULT* = 0'u8
  LV_ALIGN_TOP_LEFT* = 1'u8
  LV_ALIGN_TOP_MID* = 2'u8
  LV_ALIGN_TOP_RIGHT* = 3'u8
  LV_ALIGN_BOTTOM_LEFT* = 4'u8
  LV_ALIGN_BOTTOM_MID* = 5'u8
  LV_ALIGN_BOTTOM_RIGHT* = 6'u8
  LV_ALIGN_LEFT_MID* = 7'u8
  LV_ALIGN_RIGHT_MID* = 8'u8
  LV_ALIGN_CENTER* = 9'u8
  LV_LABEL_LONG_DOT* = 1'u8       ## lv_label_long_mode_t: fixed width, "..." on overflow
  LV_ARC_MODE_REVERSE* = 2'u8     ## lv_arc_mode_t: fill from the end angle backwards
  LV_TEXT_ALIGN_CENTER* = 2'u8    ## lv_text_align_t
  LV_TEXT_ALIGN_RIGHT* = 3'u8
  LV_SCROLLBAR_MODE_OFF* = 0'u8   ## lv_scrollbar_mode_t
  LV_OPA_TRANSP* = 0'u8
  LV_OPA_20* = 51'u8
  LV_OPA_40* = 102'u8
  LV_OPA_COVER* = 255'u8
  LV_RADIUS_CIRCLE* = 0x7FFF'i16
  LV_ANIM_REPEAT_INFINITE* = 0xFFFF'u16
  LV_PART_MAIN* = 0'u32           ## style selector: the main part (no state)
  LV_PART_INDICATOR* = 0x20000'u32 ## ... the indicator (e.g. switch fill, arc value)
  LV_PART_KNOB* = 0x30000'u32     ## ... the knob (arc, switch)
  LV_OBJ_FLAG_HIDDEN* = 1'u32     ## lv_obj_flag_t: object + children not drawn
  LV_OBJ_FLAG_CLICKABLE* = 2'u32
  LV_OBJ_FLAG_SCROLLABLE* = 16'u32
  LV_STATE_CHECKED* = 0x0001'u16  ## lv_state_t: "on" for a switch/checkbox
  LV_IMG_CF_ALPHA_8BIT* = 14'u8   ## lv_img_cf_t: one color (the img_recolor style), 8-bit alpha
  # Built-in symbol glyphs (UTF-8; in the stock Montserrat fonts, not in our
  # ASCII-only bold ones).
  LV_SYMBOL_LEFT* = "\xEF\x81\x93"
  LV_SYMBOL_RIGHT* = "\xEF\x81\x94"
  LV_SYMBOL_OK* = "\xEF\x80\x8C"
  LV_SYMBOL_DOWN* = "\xEF\x81\xB8"
  LV_SYMBOL_SETTINGS* = "\xEF\x80\x93"
  LV_SYMBOL_CHARGE* = "\xEF\x83\xA7"
  LV_SYMBOL_USB* = "\xEF\x8A\x87"
  LV_SYMBOL_NEW_LINE* = "\xEF\xA2\xA2"

# --- fonts ------------------------------------------------------------------------

when defined(use_lvgl):
  var
    # LVGL's, cut down (csource/icap_font_*.c); lv_conf.h declares them.
    montserrat_14* {.importc, header: "lvgl/lvgl.h".}: LvFont
    montserrat_18* {.importc, header: "lvgl/lvgl.h".}: LvFont
    montserrat_28* {.importc, header: "lvgl/lvgl.h".}: LvFont
    montserrat_bold_14* {.importc.}: LvFont   ## generated: csource/icap_font_bold_14.c
    montserrat_bold_18* {.importc.}: LvFont   ## generated: csource/icap_font_bold_18.c
    montserrat_bold_28* {.importc.}: LvFont   ## generated: csource/icap_font_bold_28.c
    montserrat_bold_40* {.importc.}: LvFont   ## generated: csource/icap_font_bold_40.c
else:
  var montserrat_14*, montserrat_18*, montserrat_28*, montserrat_bold_14*,
    montserrat_bold_18*, montserrat_bold_28*, montserrat_bold_40*: LvFont

# --- core / display ---------------------------------------------------------------

proc lv_init*() {.lv.}
proc lv_timer_handler*(): uint32 {.lv.}
proc lv_timer_get_next*(timer: pointer): pointer {.lv.}  ## `lv_timer_t*` (nil: the first)
proc lv_timer_reset*(timer: pointer) {.lv.}
proc lv_tick_inc*(ms: uint32) {.lv.}
proc lv_disp_draw_buf_init*(buf: ptr LvDispDrawBuf, buf1, buf2: pointer, size_in_px: uint32) {.lv.}
proc lv_disp_drv_init*(drv: ptr LvDispDrv) {.lv.}
proc lv_disp_drv_register*(drv: ptr LvDispDrv): pointer {.lv, discardable.}
proc lv_disp_flush_ready*(drv: ptr LvDispDrv) {.lv.}
proc lv_color_make*(r, g, b: uint8): LvColor {.lv.}

# --- objects ----------------------------------------------------------------------

proc lv_scr_act*(): LvObj {.lv.}
proc lv_obj_create*(parent: LvObj): LvObj {.lv.}
proc lv_obj_clean*(obj: LvObj) {.lv.}
proc lv_obj_invalidate*(obj: LvObj) {.lv.}
proc lv_obj_del*(obj: LvObj) {.lv.}
proc lv_obj_remove_style_all*(obj: LvObj) {.lv.}
proc lv_obj_remove_style*(obj: LvObj, style: pointer, selector: uint32) {.lv.}
proc lv_obj_set_pos*(obj: LvObj, x, y: int16) {.lv.}
proc lv_obj_set_size*(obj: LvObj, w, h: int16) {.lv.}
proc lv_obj_set_width*(obj: LvObj, w: int16) {.lv.}
proc lv_obj_set_height*(obj: LvObj, h: int16) {.lv.}
proc lv_obj_align*(obj: LvObj, align: uint8, x_ofs, y_ofs: int16) {.lv.}
proc lv_obj_scroll_to_view*(obj: LvObj, anim: uint8) {.lv.}
proc lv_obj_set_scrollbar_mode*(obj: LvObj, mode: uint8) {.lv.}
proc lv_obj_add_flag*(obj: LvObj, f: uint32) {.lv.}
proc lv_obj_clear_flag*(obj: LvObj, f: uint32) {.lv.}
proc lv_obj_add_state*(obj: LvObj, s: uint16) {.lv.}
proc lv_obj_clear_state*(obj: LvObj, s: uint16) {.lv.}

# --- local styles -----------------------------------------------------------------

proc lv_obj_set_style_bg_color*(obj: LvObj, value: LvColor, selector: uint32) {.lv.}
proc lv_obj_set_style_bg_opa*(obj: LvObj, value: uint8, selector: uint32) {.lv.}
proc lv_obj_set_style_text_color*(obj: LvObj, value: LvColor, selector: uint32) {.lv.}
proc lv_obj_set_style_text_font*(obj: LvObj, value: ptr LvFont, selector: uint32) {.lv.}
proc lv_obj_set_style_text_align*(obj: LvObj, value: uint8, selector: uint32) {.lv.}
proc lv_obj_set_style_radius*(obj: LvObj, value: int16, selector: uint32) {.lv.}
proc lv_obj_set_style_border_color*(obj: LvObj, value: LvColor, selector: uint32) {.lv.}
proc lv_obj_set_style_border_width*(obj: LvObj, value: int16, selector: uint32) {.lv.}
proc lv_obj_set_style_border_opa*(obj: LvObj, value: uint8, selector: uint32) {.lv.}
proc lv_obj_set_style_shadow_color*(obj: LvObj, value: LvColor, selector: uint32) {.lv.}
proc lv_obj_set_style_shadow_width*(obj: LvObj, value: int16, selector: uint32) {.lv.}
proc lv_obj_set_style_shadow_opa*(obj: LvObj, value: uint8, selector: uint32) {.lv.}
proc lv_obj_set_style_pad_all*(obj: LvObj, value: int16, selector: uint32) {.lv.}
proc lv_obj_set_style_arc_color*(obj: LvObj, value: LvColor, selector: uint32) {.lv.}
proc lv_obj_set_style_arc_opa*(obj: LvObj, value: uint8, selector: uint32) {.lv.}
proc lv_obj_set_style_arc_width*(obj: LvObj, value: int16, selector: uint32) {.lv.}

# --- widgets ----------------------------------------------------------------------

proc lv_label_create*(parent: LvObj): LvObj {.lv.}
proc lv_img_create*(parent: LvObj): LvObj {.lv.}
proc lv_img_set_src*(obj: LvObj, src: pointer) {.lv.}
proc lv_img_buf_alloc*(w, h: int16, cf: uint8): ptr LvImgDsc {.lv.}
proc lv_img_buf_set_px_alpha*(dsc: ptr LvImgDsc, x, y: int16, opa: uint8) {.lv.}
proc lv_obj_set_style_img_recolor*(obj: LvObj, value: LvColor, selector: uint32) {.lv.}
proc lv_obj_set_style_img_recolor_opa*(obj: LvObj, value: uint8, selector: uint32) {.lv.}
proc lv_label_set_text*(obj: LvObj, text: cstring) {.lv.}
proc lv_txt_get_width*(txt: cstring, length: uint32, font: ptr LvFont, letter_space: int16,
                       flag: uint8): int16 {.lv.}
proc lv_label_set_long_mode*(obj: LvObj, mode: uint8) {.lv.}
proc lv_font_get_line_height*(font: ptr LvFont): int16 {.lv.}   ## (static inline in lv_font.h)

proc lv_arc_create*(parent: LvObj): LvObj {.lv.}
proc lv_arc_set_rotation*(obj: LvObj, rotation: uint16) {.lv.}
proc lv_arc_set_bg_angles*(obj: LvObj, start, end_a: uint16) {.lv.}
proc lv_arc_set_range*(obj: LvObj, min, max: int16) {.lv.}
proc lv_arc_set_value*(obj: LvObj, value: int16) {.lv.}
proc lv_arc_set_mode*(obj: LvObj, mode: uint8) {.lv.}

proc lv_switch_create*(parent: LvObj): LvObj {.lv.}

# --- animation --------------------------------------------------------------------

proc lv_anim_init*(a: ptr LvAnim) {.lv.}
proc lv_anim_set_var*(a: ptr LvAnim, v: pointer) {.lv.}
proc lv_anim_set_exec_cb*(a: ptr LvAnim, cb: LvAnimExec) {.lv.}
proc lv_anim_set_values*(a: ptr LvAnim, start, end_v: int32) {.lv.}
proc lv_anim_set_time*(a: ptr LvAnim, duration: uint32) {.lv.}
proc lv_anim_set_playback_time*(a: ptr LvAnim, time: uint32) {.lv.}
proc lv_anim_set_repeat_count*(a: ptr LvAnim, cnt: uint16) {.lv.}
proc lv_anim_set_path_cb*(a: ptr LvAnim, path_cb: pointer) {.lv.}
  ## path_cb: an `lv_anim_path_cb_t`, e.g. `cast[pointer](lv_anim_path_ease_in_out)`
  ## (passed untyped: its C parameter is const-qualified, which Nim can't spell).
proc lv_anim_start*(a: ptr LvAnim): pointer {.lv, discardable.}
when defined(use_lvgl):
  proc lv_anim_path_ease_in_out*(a: ptr LvAnim): int32 {.importc, cdecl, header: "lvgl/lvgl.h".}
else:
  proc lv_anim_path_ease_in_out*(a: ptr LvAnim): int32 {.cdecl.} = discard
