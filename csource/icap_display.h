// iCap'n LVGL display glue — public surface for the Nim UI. See icap_display.c.
#ifndef ICAP_DISPLAY_H
#define ICAP_DISPLAY_H

#include <stdint.h>
#include "pico/types.h"

#ifdef __cplusplus
extern "C" {
#endif

// lv_init + draw buffer + display driver + flush. Call once at boot (LVGL side).
void icap_display_init(void);

// Bring up the ST7789 panel on hardware SPI1 with the given control pins and run
// its init sequence (no RST pin on the STD10 — SWRESET only). Call once at boot,
// before icap_display_init(), from the HAL (which knows the board pins).
void icap_panel_init(uint sck, uint mosi, uint cs, uint dc);

// Style helpers (avoid passing lv_color_t by value through Nim). `o` is an
// lv_obj_t*; `sel` is an lv_style_selector_t (use 0 / LV_PART_MAIN).
void icap_lv_set_bg(void *o, uint8_t r, uint8_t g, uint8_t b, uint32_t sel);
void icap_lv_clear_bg(void *o);
void icap_lv_set_text_color(void *o, uint8_t r, uint8_t g, uint8_t b, uint32_t sel);
void icap_lv_set_font(void *o, int px);
void icap_lv_set_font_bold(void *o, int px);
void icap_lv_led_set_rgb(void *o, uint8_t r, uint8_t g, uint8_t b);
void icap_lv_hold_ring(void *o, int pct);
void icap_lv_set_symbol(void *o, int which);
void icap_lv_no_scroll(void *o);
void icap_lv_hide_scrollbar(void *o);
void icap_lv_sel_ring(void *o);
void icap_lv_round(void *o, int radius);
void icap_lv_set_border(void *o, uint8_t r, uint8_t g, uint8_t b, int width);
void icap_lv_make_battery(void *parent, int x, int y, int pct, int charging);
void icap_lv_make_panel(void *parent, int x, int y, int w, int h,
                        uint8_t r, uint8_t g, uint8_t b);
void icap_lv_make_panel_round(void *parent, int x, int y, int w, int h,
                              uint8_t r, uint8_t g, uint8_t b, int radius);
void *icap_lv_stomp_icon(void *parent, int cx, int cy, int d);
void icap_lv_pulse_glow(void *obj, int min_w, int max_w, int period_ms);
void icap_lv_center_text(void *o, int w);
void *icap_lv_make_list(void *parent, int x, int y, int w, int h);
void *icap_lv_make_row(void *parent, int x, int y, int w, int h, int selected);
void *icap_lv_make_swatch(void *parent, uint8_t r, uint8_t g, uint8_t b);
void *icap_lv_make_swatch_box(void *parent, int x, int y, int w, int h,
                              uint8_t r, uint8_t g, uint8_t b);
void *icap_lv_make_button(void *parent, int x, int y, int w, int h, int selected);
void *icap_lv_make_switch(void *parent, int on);

#ifdef __cplusplus
}
#endif

#endif // ICAP_DISPLAY_H
