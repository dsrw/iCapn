## Hand-written LVGL 8.3.11 bindings (SPEC §14).
##
## Per SPEC §14 and the P3 decision (futhark could not cleanly bind LVGL — see
## `lvgl_explore/` in git history, commit 6e5ff24), we hand-declare ONLY the surface v1 uses: screen/obj ops,
## label, list, bar, arc, led, img, a few style helpers, and the display-driver
## bring-up. On `-d:useLvgl` these are `importc` against the vendored LVGL; with
## `useLvgl` undefined (the host/sim and P1 device builds) they collapse to a
## no-op shim so `ui/render.nim` compiles and the interaction model runs headless.
##
## lv_color_t is a by-value C union (16-bit at LV_COLOR_DEPTH 16); rather than
## bind that fiddly ABI in Nim, every color/display-setup path goes through small
## C helpers in `csource/icap_display.c` (`icap_lv_*` / `icap_display_init`). So
## Nim never touches lv_color_t directly.

type
  LvObj* = distinct pointer
    ## Opaque `lv_obj_t*` handle. `nil`-constructible for the shim.

proc isNil*(o: LvObj): bool {.inline.} = pointer(o).isNil

# LVGL alignment ids (lv_align_t, from src/misc/lv_area.h).
const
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
  LV_ANIM_OFF* = 0'u8
  LV_LABEL_LONG_DOT* = 1'u8       ## lv_label_long_mode_t: fixed width, "..." on overflow
  LV_ARC_MODE_REVERSE* = 2'u8   ## lv_arc_mode_t: fill from the end angle backwards
  LV_TEXT_ALIGN_RIGHT* = 3'u8   ## lv_text_align_t
  # Built-in symbol glyphs (UTF-8; present in the stock Montserrat fonts, not in
  # our ASCII-only bold ones).
  LV_SYMBOL_LEFT* = "\xEF\x81\x93"
  LV_SYMBOL_RIGHT* = "\xEF\x81\x94"
  LV_SYMBOL_DOWN* = "\xEF\x81\xB8"
  LV_PART_MAIN* = 0'u32           ## style selector: the main part (no state)
  LV_PART_INDICATOR* = 0x20000'u32 ## style selector: the indicator (e.g. switch fill)
  LV_OBJ_FLAG_HIDDEN* = 1'u32     ## lv_obj_flag_t: object + children not drawn
  LV_STATE_CHECKED* = 0x0001'u16  ## lv_state_t: "on" for a switch/checkbox

when defined(useLvgl):
  {.passC: "-DLV_CONF_INCLUDE_SIMPLE".}
  {.push cdecl.}

  # Display bring-up + color helpers (C glue — csource/icap_display.c).
  proc icap_display_init*() {.importc, header: "icap_display.h".}
    ## lv_init + draw buffer + display driver + (stub) flush. Call once at boot.
  proc icap_lv_set_bg*(o: LvObj, r, g, b: uint8, sel: uint32) {.importc, header: "icap_display.h".}
  proc icap_lv_clear_bg*(o: LvObj) {.importc, header: "icap_display.h".}
  proc icap_lv_set_text_color*(o: LvObj, r, g, b: uint8, sel: uint32) {.importc, header: "icap_display.h".}
  proc icap_lv_set_font*(o: LvObj, px: cint) {.importc, header: "icap_display.h".}
  proc icap_lv_set_font_bold*(o: LvObj, px: cint) {.importc, header: "icap_display.h".}
  proc icap_lv_led_set_rgb*(o: LvObj, r, g, b: uint8) {.importc, header: "icap_display.h".}
  proc icap_lv_hold_ring*(o: LvObj, pct: cint) {.importc, header: "icap_display.h".}
  proc icap_lv_set_symbol*(o: LvObj, which: cint) {.importc, header: "icap_display.h".}
  proc icap_lv_no_scroll*(o: LvObj) {.importc, header: "icap_display.h".}
  proc icap_lv_hide_scrollbar*(o: LvObj) {.importc, header: "icap_display.h".}
  proc icap_lv_sel_ring*(o: LvObj) {.importc, header: "icap_display.h".}
  proc icap_lv_round*(o: LvObj, radius: cint) {.importc, header: "icap_display.h".}
  proc icap_lv_set_border*(o: LvObj, r, g, b: uint8, width: cint) {.importc, header: "icap_display.h".}
  proc icap_lv_make_battery*(parent: LvObj, x, y, pct, charging: cint) {.importc, header: "icap_display.h".}
  proc icap_lv_make_panel*(parent: LvObj, x, y, w, h: cint, r, g, b: uint8) {.importc, header: "icap_display.h".}
  proc icap_lv_make_panel_round*(parent: LvObj, x, y, w, h: cint, r, g, b: uint8, radius: cint) {.importc, header: "icap_display.h".}
  proc icap_lv_stomp_icon*(parent: LvObj, cx, cy, d: cint): LvObj {.importc, header: "icap_display.h".}
  proc icap_lv_pulse_glow*(o: LvObj, min_w, max_w, period_ms: cint) {.importc, header: "icap_display.h".}
  proc icap_lv_center_text*(o: LvObj, w: cint) {.importc, header: "icap_display.h".}
  proc icap_lv_make_list*(parent: LvObj, x, y, w, h: cint): LvObj {.importc, header: "icap_display.h".}
  proc icap_lv_make_row*(parent: LvObj, x, y, w, h, selected: cint): LvObj {.importc, header: "icap_display.h".}
  proc icap_lv_make_swatch*(parent: LvObj, r, g, b: uint8): LvObj {.importc, header: "icap_display.h".}
  proc icap_lv_make_swatch_box*(parent: LvObj, x, y, w, h: cint, r, g, b: uint8): LvObj {.importc, header: "icap_display.h".}
  proc icap_lv_make_button*(parent: LvObj, x, y, w, h, selected: cint): LvObj {.importc, header: "icap_display.h".}
  proc icap_lv_make_switch*(parent: LvObj, on: cint): LvObj {.importc, header: "icap_display.h".}

  {.push header: "lvgl/lvgl.h".}
  # Core / timer.
  proc lv_timer_handler*(): uint32 {.importc.}
  proc lv_tick_inc*(ms: uint32) {.importc.}

  # Object.
  proc lv_scr_act*(): LvObj {.importc.}
  proc lv_obj_create*(parent: LvObj): LvObj {.importc.}
  proc lv_obj_clean*(obj: LvObj) {.importc.}
  proc lv_obj_del*(obj: LvObj) {.importc.}
  proc lv_obj_remove_style_all*(obj: LvObj) {.importc.}
  proc lv_obj_set_pos*(obj: LvObj, x, y: int16) {.importc.}
  proc lv_obj_set_size*(obj: LvObj, w, h: int16) {.importc.}
  proc lv_obj_set_width*(obj: LvObj, w: int16) {.importc.}
  proc lv_obj_set_style_text_align*(obj: LvObj, value: uint8, selector: uint32) {.importc.}
  proc lv_obj_align*(obj: LvObj, align: uint8, x_ofs, y_ofs: int16) {.importc.}
  proc lv_obj_scroll_to_view*(obj: LvObj, en: uint8) {.importc.}
  proc lv_obj_add_flag*(obj: LvObj, f: uint32) {.importc.}
  proc lv_obj_clear_flag*(obj: LvObj, f: uint32) {.importc.}
  proc lv_obj_add_state*(obj: LvObj, s: uint16) {.importc.}
  proc lv_obj_clear_state*(obj: LvObj, s: uint16) {.importc.}

  # Label.
  proc lv_label_create*(parent: LvObj): LvObj {.importc.}
  proc lv_label_set_text*(obj: LvObj, text: cstring) {.importc.}
  proc lv_label_set_long_mode*(obj: LvObj, mode: uint8) {.importc.}

  # List (extra widget).
  proc lv_list_create*(parent: LvObj): LvObj {.importc.}
  proc lv_list_add_text*(list: LvObj, text: cstring): LvObj {.importc.}
  proc lv_list_add_btn*(list: LvObj, icon: cstring, text: cstring): LvObj {.importc.}

  # Bar.
  proc lv_bar_create*(parent: LvObj): LvObj {.importc.}
  proc lv_bar_set_range*(obj: LvObj, min, max: int32) {.importc.}
  proc lv_bar_set_value*(obj: LvObj, value: int32, anim: uint8) {.importc.}

  # Arc (hold-countdown ring).
  proc lv_arc_create*(parent: LvObj): LvObj {.importc.}
  proc lv_arc_set_range*(obj: LvObj, min, max: int16) {.importc.}
  proc lv_arc_set_value*(obj: LvObj, value: int16) {.importc.}
  proc lv_arc_set_bg_angles*(obj: LvObj, start, endA: uint16) {.importc.}
  proc lv_arc_set_mode*(obj: LvObj, mode: uint8) {.importc.}

  # LED.
  proc lv_led_create*(parent: LvObj): LvObj {.importc.}
  proc lv_led_on*(obj: LvObj) {.importc.}

  # Image (pad lineart placeholder).
  proc lv_img_create*(parent: LvObj): LvObj {.importc.}

  # Switch (iOS pill toggle; styled by icap_lv_make_switch today, by scene.nim next).
  proc lv_switch_create*(parent: LvObj): LvObj {.importc.}
  {.pop.}
  {.pop.}

else:
  # Host shim: identical signatures, all no-ops, so render.nim compiles & runs
  # headless and `nimble test` stays green.
  proc icap_display_init*() = discard
  proc icap_lv_set_bg*(o: LvObj, r, g, b: uint8, sel: uint32) = discard
  proc icap_lv_clear_bg*(o: LvObj) = discard
  proc icap_lv_set_text_color*(o: LvObj, r, g, b: uint8, sel: uint32) = discard
  proc icap_lv_set_font*(o: LvObj, px: cint) = discard
  proc icap_lv_set_font_bold*(o: LvObj, px: cint) = discard
  proc icap_lv_led_set_rgb*(o: LvObj, r, g, b: uint8) = discard
  proc icap_lv_hold_ring*(o: LvObj, pct: cint) = discard
  proc icap_lv_set_symbol*(o: LvObj, which: cint) = discard
  proc icap_lv_no_scroll*(o: LvObj) = discard
  proc icap_lv_hide_scrollbar*(o: LvObj) = discard
  proc icap_lv_sel_ring*(o: LvObj) = discard
  proc icap_lv_round*(o: LvObj, radius: cint) = discard
  proc icap_lv_set_border*(o: LvObj, r, g, b: uint8, width: cint) = discard
  proc icap_lv_make_battery*(parent: LvObj, x, y, pct, charging: cint) = discard
  proc icap_lv_make_panel*(parent: LvObj, x, y, w, h: cint, r, g, b: uint8) = discard
  proc icap_lv_make_panel_round*(parent: LvObj, x, y, w, h: cint, r, g, b: uint8, radius: cint) = discard
  proc icap_lv_stomp_icon*(parent: LvObj, cx, cy, d: cint): LvObj = LvObj(nil)
  proc icap_lv_pulse_glow*(o: LvObj, min_w, max_w, period_ms: cint) = discard
  proc icap_lv_center_text*(o: LvObj, w: cint) = discard
  proc icap_lv_make_list*(parent: LvObj, x, y, w, h: cint): LvObj = LvObj(nil)
  proc icap_lv_make_row*(parent: LvObj, x, y, w, h, selected: cint): LvObj = LvObj(nil)
  proc icap_lv_make_swatch*(parent: LvObj, r, g, b: uint8): LvObj = LvObj(nil)
  proc icap_lv_make_swatch_box*(parent: LvObj, x, y, w, h: cint, r, g, b: uint8): LvObj = LvObj(nil)
  proc icap_lv_make_button*(parent: LvObj, x, y, w, h, selected: cint): LvObj = LvObj(nil)
  proc icap_lv_make_switch*(parent: LvObj, on: cint): LvObj = LvObj(nil)

  proc lv_timer_handler*(): uint32 = 0
  proc lv_tick_inc*(ms: uint32) = discard

  proc lv_scr_act*(): LvObj = LvObj(nil)
  proc lv_obj_create*(parent: LvObj): LvObj = LvObj(nil)
  proc lv_obj_clean*(obj: LvObj) = discard
  proc lv_obj_del*(obj: LvObj) = discard
  proc lv_obj_remove_style_all*(obj: LvObj) = discard
  proc lv_obj_set_pos*(obj: LvObj, x, y: int16) = discard
  proc lv_obj_set_size*(obj: LvObj, w, h: int16) = discard
  proc lv_obj_set_width*(obj: LvObj, w: int16) = discard
  proc lv_obj_set_style_text_align*(obj: LvObj, value: uint8, selector: uint32) = discard
  proc lv_obj_align*(obj: LvObj, align: uint8, x_ofs, y_ofs: int16) = discard
  proc lv_obj_scroll_to_view*(obj: LvObj, en: uint8) = discard
  proc lv_obj_add_flag*(obj: LvObj, f: uint32) = discard
  proc lv_obj_clear_flag*(obj: LvObj, f: uint32) = discard
  proc lv_obj_add_state*(obj: LvObj, s: uint16) = discard
  proc lv_obj_clear_state*(obj: LvObj, s: uint16) = discard

  proc lv_label_create*(parent: LvObj): LvObj = LvObj(nil)
  proc lv_label_set_text*(obj: LvObj, text: cstring) = discard
  proc lv_label_set_long_mode*(obj: LvObj, mode: uint8) = discard

  proc lv_list_create*(parent: LvObj): LvObj = LvObj(nil)
  proc lv_list_add_text*(list: LvObj, text: cstring): LvObj = LvObj(nil)
  proc lv_list_add_btn*(list: LvObj, icon: cstring, text: cstring): LvObj = LvObj(nil)

  proc lv_bar_create*(parent: LvObj): LvObj = LvObj(nil)
  proc lv_bar_set_range*(obj: LvObj, min, max: int32) = discard
  proc lv_bar_set_value*(obj: LvObj, value: int32, anim: uint8) = discard

  proc lv_arc_create*(parent: LvObj): LvObj = LvObj(nil)
  proc lv_arc_set_range*(obj: LvObj, min, max: int16) = discard
  proc lv_arc_set_value*(obj: LvObj, value: int16) = discard
  proc lv_arc_set_bg_angles*(obj: LvObj, start, endA: uint16) = discard
  proc lv_arc_set_mode*(obj: LvObj, mode: uint8) = discard

  proc lv_led_create*(parent: LvObj): LvObj = LvObj(nil)
  proc lv_led_on*(obj: LvObj) = discard

  proc lv_img_create*(parent: LvObj): LvObj = LvObj(nil)

  proc lv_switch_create*(parent: LvObj): LvObj = LvObj(nil)
