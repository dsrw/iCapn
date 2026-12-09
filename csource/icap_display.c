// iCap'n LVGL display glue + ST7789 panel driver (SPEC §14).
//
// Owns the parts awkward to express from Nim: lv_init, the partial draw buffer,
// the display-driver registration, the flush callback, lv_color_t-by-value style
// setters, AND the ST7789 SPI panel itself. The Nim UI (ui/lvgl.nim + render.nim)
// calls icap_display_init() once for LVGL; the HAL (hal_pico) calls
// icap_panel_init() once at boot with the probe-confirmed pins.
//
// STD10 panel (confirmed by probe, clean-room from the public ST7789 datasheet):
// 240x240, hardware SPI1, SCK=GP14 MOSI=GP15 CS=GP13 DC=GP12, no RST pin
// (SWRESET only), SPI mode 3, COLMOD RGB565, INVON. Backlight (GP8) is handled
// separately in icap_backlight.c. LV_COLOR_16_SWAP=1 => the LVGL buffer bytes are
// already in the panel's wire order, so the flush streams them straight out.

#include "lvgl/lvgl.h"
#include "hardware/spi.h"
#include "hardware/gpio.h"
#include "pico/stdlib.h"

// ---- Panel geometry (STD10: 240x240 ST7789, SPEC §9a) ---------------------
#define ICAP_LCD_W 240
#define ICAP_LCD_H 240

// Partial-render buffer: 240 x 40 px x 2 bytes (RGB565) ~= 19 KiB (SPEC §14).
#define ICAP_DRAW_LINES 40
static lv_color_t s_buf1[ICAP_LCD_W * ICAP_DRAW_LINES];

static lv_disp_draw_buf_t s_draw_buf;
static lv_disp_drv_t s_disp_drv;

// ---- ST7789 over SPI ------------------------------------------------------
static spi_inst_t *s_spi = NULL;   // NULL until icap_panel_init(); flush no-ops
static uint s_cs, s_dc;

static inline void cs_sel(bool on) { gpio_put(s_cs, on ? 0 : 1); } // active-low

static void wr_cmd(uint8_t c) {
    gpio_put(s_dc, 0);
    cs_sel(true);
    spi_write_blocking(s_spi, &c, 1);
    cs_sel(false);
}

static void wr_data(const uint8_t *d, size_t n) {
    gpio_put(s_dc, 1);
    cs_sel(true);
    spi_write_blocking(s_spi, d, n);
    cs_sel(false);
}

static void wr_data1(uint8_t d) { wr_data(&d, 1); }

// Set the column/row window and leave the panel ready for a RAMWR pixel stream
// (does NOT toggle CS around the final 0x2C, so the caller can keep streaming).
static void set_addr(uint16_t x0, uint16_t y0, uint16_t x1, uint16_t y1) {
    uint8_t c[4];
    c[0] = x0 >> 8; c[1] = x0 & 0xFF; c[2] = x1 >> 8; c[3] = x1 & 0xFF;
    wr_cmd(0x2A); wr_data(c, 4);                 // CASET
    c[0] = y0 >> 8; c[1] = y0 & 0xFF; c[2] = y1 >> 8; c[3] = y1 & 0xFF;
    wr_cmd(0x2B); wr_data(c, 4);                 // RASET
    wr_cmd(0x2C);                                // RAMWR
}

void icap_panel_init(uint sck, uint mosi, uint cs, uint dc) {
    s_cs = cs;
    s_dc = dc;

    spi_init(spi1, 62500 * 1000);                                   // 62.5 MHz (clk_peri/2, RP2040 max)
    spi_set_format(spi1, 8, SPI_CPOL_1, SPI_CPHA_1, SPI_MSB_FIRST); // mode 3
    gpio_set_function(sck, GPIO_FUNC_SPI);
    gpio_set_function(mosi, GPIO_FUNC_SPI);
    gpio_init(cs); gpio_set_dir(cs, true); gpio_put(cs, 1);
    gpio_init(dc); gpio_set_dir(dc, true); gpio_put(dc, 1);
    s_spi = spi1;

    // ST7789 init — SWRESET path (no hardware RST pin on the STD10).
    wr_cmd(0x01); sleep_ms(150);        // SWRESET
    wr_cmd(0x11); sleep_ms(120);        // SLPOUT
    wr_cmd(0x3A); wr_data1(0x55);       // COLMOD = 16bpp RGB565
    wr_cmd(0x36); wr_data1(0x00);       // MADCTL
    wr_cmd(0x21);                       // INVON
    wr_cmd(0x13);                       // NORON

    // Clear VRAM to black BEFORE turning the display on, so the panel never
    // shows power-on RAM garbage (the "boot static"). DISPON comes after.
    set_addr(0, 0, ICAP_LCD_W - 1, ICAP_LCD_H - 1);
    gpio_put(s_dc, 1);
    cs_sel(true);
    uint8_t black[2] = {0, 0};
    for (int i = 0; i < ICAP_LCD_W * ICAP_LCD_H; i++)
        spi_write_blocking(s_spi, black, 2);
    cs_sel(false);

    wr_cmd(0x29); sleep_ms(50);         // DISPON (panel already cleared to black)
}

static void icap_flush_cb(lv_disp_drv_t *drv, const lv_area_t *area,
                          lv_color_t *color_p) {
    if (s_spi != NULL) {
        set_addr((uint16_t)area->x1, (uint16_t)area->y1,
                 (uint16_t)area->x2, (uint16_t)area->y2);
        size_t px = (size_t)(area->x2 - area->x1 + 1) *
                    (size_t)(area->y2 - area->y1 + 1);
        gpio_put(s_dc, 1);
        cs_sel(true);
        // LV_COLOR_16_SWAP=1 => buffer bytes already in ST7789 order.
        spi_write_blocking(s_spi, (const uint8_t *)color_p, px * 2);
        cs_sel(false);
    }
    lv_disp_flush_ready(drv);
}

void icap_display_init(void) {
    lv_init();

    lv_disp_draw_buf_init(&s_draw_buf, s_buf1, NULL,
                          ICAP_LCD_W * ICAP_DRAW_LINES);

    lv_disp_drv_init(&s_disp_drv);
    s_disp_drv.hor_res  = ICAP_LCD_W;
    s_disp_drv.ver_res  = ICAP_LCD_H;
    s_disp_drv.flush_cb = icap_flush_cb;
    s_disp_drv.draw_buf = &s_draw_buf;
    lv_disp_drv_register(&s_disp_drv);
}

void icap_lv_set_bg(void *o, uint8_t r, uint8_t g, uint8_t b, uint32_t sel) {
    lv_obj_set_style_bg_color((lv_obj_t *)o, lv_color_make(r, g, b), sel);
    lv_obj_set_style_bg_opa((lv_obj_t *)o, LV_OPA_COVER, sel);
}

// Make an object's main-part background transparent again (e.g. a setup-list row
// that just lost the selection fill). Pairs with icap_lv_set_bg.
void icap_lv_clear_bg(void *o) {
    lv_obj_set_style_bg_opa((lv_obj_t *)o, LV_OPA_TRANSP, LV_PART_MAIN);
}

void icap_lv_set_text_color(void *o, uint8_t r, uint8_t g, uint8_t b,
                            uint32_t sel) {
    lv_obj_set_style_text_color((lv_obj_t *)o, lv_color_make(r, g, b), sel);
}

// Set a label's font size (px is one of 14 / 20 / 28; nearest-down wins). Used
// for screen titles, the large-font pass, and the hold-ring icon. Montserrat has
// no built-in bold, so size carries the emphasis (SPEC §9 / UI punch-list #2,3).
void icap_lv_set_font(void *o, int px) {
    const lv_font_t *f = &lv_font_montserrat_14;
    if (px >= 28)      f = &lv_font_montserrat_28;
    else if (px >= 20) f = &lv_font_montserrat_20;
    else if (px >= 18) f = &lv_font_montserrat_18;
    lv_obj_set_style_text_font((lv_obj_t *)o, f, LV_PART_MAIN);
}

// Generated Montserrat-Bold faces (icap_font_bold_*.c). ASCII 0x20-0x7E only —
// symbols still come from the regular fonts, which is all titles / <value> need.
extern const lv_font_t montserrat_bold_14;
extern const lv_font_t montserrat_bold_18;

void icap_lv_set_font_bold(void *o, int px) {
    const lv_font_t *f = (px >= 18) ? &montserrat_bold_18 : &montserrat_bold_14;
    lv_obj_set_style_text_font((lv_obj_t *)o, f, LV_PART_MAIN);
}

void icap_lv_led_set_rgb(void *o, uint8_t r, uint8_t g, uint8_t b) {
    lv_led_set_color((lv_obj_t *)o, lv_color_make(r, g, b));
}

// Style an lv_arc as the prototype's hold-countdown ring: a full 360° ring
// starting at the top, filling clockwise in the accent colour over a translucent
// white track, on a dark masking disc, with no draggable knob. pct is 0..100.
void icap_lv_hold_ring(void *o, int pct) {
    lv_obj_t *arc = (lv_obj_t *)o;
    lv_arc_set_rotation(arc, 270);
    lv_arc_set_bg_angles(arc, 0, 360);
    lv_arc_set_range(arc, 0, 100);
    lv_arc_set_value(arc, pct);
    lv_obj_remove_style(arc, NULL, LV_PART_KNOB);
    lv_obj_clear_flag(arc, LV_OBJ_FLAG_CLICKABLE);
    // Dark masking disc behind the ring so screen content doesn't show through.
    lv_obj_set_style_radius(arc, LV_RADIUS_CIRCLE, LV_PART_MAIN);
    lv_obj_set_style_bg_color(arc, lv_color_make(0x0a, 0x0d, 0x14), LV_PART_MAIN);
    lv_obj_set_style_bg_opa(arc, LV_OPA_COVER, LV_PART_MAIN);
    lv_obj_set_style_pad_all(arc, 7, LV_PART_MAIN);
    // Translucent track (main arc) + accent fill (indicator).
    lv_obj_set_style_arc_color(arc, lv_color_white(), LV_PART_MAIN);
    lv_obj_set_style_arc_opa(arc, LV_OPA_20, LV_PART_MAIN);
    lv_obj_set_style_arc_width(arc, 7, LV_PART_MAIN);
    lv_obj_set_style_arc_color(arc, lv_color_make(0x2f, 0x81, 0xff),
                               LV_PART_INDICATOR);
    lv_obj_set_style_arc_width(arc, 7, LV_PART_INDICATOR);
}

// Set a label to a built-in LVGL symbol: 0 = settings gear (enter setup),
// 1 = back/return (go back/up), 2 = charging bolt. NEW_LINE is the hooked return
// arrow (↵), the closest built-in to the prototype's ↩ curl — nicer than ← (LEFT).
void icap_lv_set_symbol(void *o, int which) {
    const char *sym = LV_SYMBOL_NEW_LINE;
    if (which == 0)      sym = LV_SYMBOL_SETTINGS;
    else if (which == 2) sym = LV_SYMBOL_CHARGE;
    lv_label_set_text((lv_obj_t *)o, sym);
}

// Disable both scrolling and the scrollbar on an object (grid cells / swatches).
void icap_lv_no_scroll(void *o) {
    lv_obj_t *obj = (lv_obj_t *)o;
    lv_obj_clear_flag(obj, LV_OBJ_FLAG_SCROLLABLE);
    lv_obj_set_scrollbar_mode(obj, LV_SCROLLBAR_MODE_OFF);
}

// Keep an object scrollable (so the selection can be scrolled into view) but
// hide the scrollbar.
void icap_lv_hide_scrollbar(void *o) {
    lv_obj_set_scrollbar_mode((lv_obj_t *)o, LV_SCROLLBAR_MODE_OFF);
}

// Accent selection ring around a swatch/cell (inset border, no fill change).
void icap_lv_sel_ring(void *o) {
    // Selection ring as an OUTLINE (drawn OUTSIDE the box) so it wraps around the
    // swatch's hue border instead of replacing it — otherwise a selected blue
    // swatch is indistinguishable from the accent ring. Size is unchanged; the
    // ring + small pad extend into the inter-swatch gap.
    lv_obj_t *obj = (lv_obj_t *)o;
    lv_obj_set_style_outline_color(obj, lv_color_make(0x2f, 0x81, 0xff), LV_PART_MAIN);
    lv_obj_set_style_outline_width(obj, 3, LV_PART_MAIN);
    lv_obj_set_style_outline_opa(obj, LV_OPA_COVER, LV_PART_MAIN);
    lv_obj_set_style_outline_pad(obj, 1, LV_PART_MAIN);
}

// Set an object's corner radius on its main part (e.g. rounded selection rows).
void icap_lv_round(void *o, int radius) {
    lv_obj_set_style_radius((lv_obj_t *)o, radius, LV_PART_MAIN);
}

// Set an object's border to a solid colour of the given width (e.g. a swatch's
// saturated hue outline, UI punch-list #1).
void icap_lv_set_border(void *o, uint8_t r, uint8_t g, uint8_t b, int width) {
    lv_obj_t *obj = (lv_obj_t *)o;
    lv_obj_set_style_border_color(obj, lv_color_make(r, g, b), LV_PART_MAIN);
    lv_obj_set_style_border_width(obj, width, LV_PART_MAIN);
    lv_obj_set_style_border_opa(obj, LV_OPA_COVER, LV_PART_MAIN);
}

// A glowing stomp-switch icon for the Controls discovery screen (UI punch-list
// #4): a centered accent-ringed disc with a soft accent glow (box-shadow) and an
// inner "button" dot. Static — the every-frame rebuild model (render.nim) makes a
// persistent pulse animation impractical at the panel's refresh rate.
// Give a label a fixed width and center-align its (possibly multi-line) text.
void icap_lv_center_text(void *o, int w) {
    lv_obj_t *l = (lv_obj_t *)o;
    lv_obj_set_width(l, w);
    lv_obj_set_style_text_align(l, LV_TEXT_ALIGN_CENTER, LV_PART_MAIN);
}

void *icap_lv_stomp_icon(void *parent, int cx, int cy, int d) {
    lv_color_t accent = lv_color_make(0x2f, 0x81, 0xff);
    lv_obj_t *c = lv_obj_create((lv_obj_t *)parent);
    lv_obj_remove_style_all(c);
    lv_obj_set_size(c, d, d);
    lv_obj_set_pos(c, cx - d / 2, cy - d / 2);
    lv_obj_clear_flag(c, LV_OBJ_FLAG_SCROLLABLE);
    lv_obj_set_style_radius(c, LV_RADIUS_CIRCLE, LV_PART_MAIN);
    lv_obj_set_style_bg_color(c, lv_color_make(0x12, 0x18, 0x24), LV_PART_MAIN);
    lv_obj_set_style_bg_opa(c, LV_OPA_COVER, LV_PART_MAIN);
    lv_obj_set_style_border_color(c, accent, LV_PART_MAIN);
    lv_obj_set_style_border_width(c, 3, LV_PART_MAIN);
    lv_obj_set_style_border_opa(c, LV_OPA_COVER, LV_PART_MAIN);
    lv_obj_set_style_shadow_color(c, accent, LV_PART_MAIN);
    lv_obj_set_style_shadow_width(c, 18, LV_PART_MAIN);
    lv_obj_set_style_shadow_opa(c, LV_OPA_40, LV_PART_MAIN);

    lv_obj_t *dot = lv_obj_create(c);
    lv_obj_remove_style_all(dot);
    lv_obj_set_size(dot, d / 3, d / 3);
    lv_obj_align(dot, LV_ALIGN_CENTER, 0, 0);
    lv_obj_clear_flag(dot, LV_OBJ_FLAG_SCROLLABLE);
    lv_obj_set_style_radius(dot, LV_RADIUS_CIRCLE, LV_PART_MAIN);
    lv_obj_set_style_bg_color(dot, accent, LV_PART_MAIN);
    lv_obj_set_style_bg_opa(dot, LV_OPA_COVER, LV_PART_MAIN);
    return c;
}

// Animation exec callback: drive an object's glow (shadow) width.
static void icap_glow_cb(void *obj, int32_t v) {
    lv_obj_set_style_shadow_width((lv_obj_t *)obj, (lv_coord_t)v, LV_PART_MAIN);
}

// Attach a looping "breathing" glow to obj: its shadow width eases between
// min_w and max_w and back, period_ms each way — a gentle pulse that reads as
// "listening/waiting". Relies on lv_timer_handler being pumped (core1 does).
void icap_lv_pulse_glow(void *obj, int min_w, int max_w, int period_ms) {
    lv_anim_t a;
    lv_anim_init(&a);
    lv_anim_set_var(&a, (lv_obj_t *)obj);
    lv_anim_set_exec_cb(&a, icap_glow_cb);
    lv_anim_set_values(&a, min_w, max_w);
    lv_anim_set_time(&a, period_ms);
    lv_anim_set_playback_time(&a, period_ms);
    lv_anim_set_repeat_count(&a, LV_ANIM_REPEAT_INFINITE);
    lv_anim_set_path_cb(&a, lv_anim_path_ease_in_out);
    lv_anim_start(&a);
}

// A clean filled rounded panel (no theme border/padding) for background strips.
void icap_lv_make_panel(void *parent, int x, int y, int w, int h,
                        uint8_t r, uint8_t g, uint8_t b) {
    lv_obj_t *p = lv_obj_create((lv_obj_t *)parent);
    lv_obj_remove_style_all(p);
    lv_obj_set_pos(p, x, y);
    lv_obj_set_size(p, w, h);
    lv_obj_clear_flag(p, LV_OBJ_FLAG_SCROLLABLE);
    lv_obj_set_style_radius(p, 4, LV_PART_MAIN);
    lv_obj_set_style_bg_color(p, lv_color_make(r, g, b), LV_PART_MAIN);
    lv_obj_set_style_bg_opa(p, LV_OPA_COVER, LV_PART_MAIN);
}

// Like icap_lv_make_panel but with a caller-chosen corner radius. Used to build
// the top status bar: a rounded panel for the top corners, with a square panel
// painted over the lower part to keep the bottom edge square (LVGL 8.3 has no
// per-corner radius).
void icap_lv_make_panel_round(void *parent, int x, int y, int w, int h,
                              uint8_t r, uint8_t g, uint8_t b, int radius) {
    lv_obj_t *p = lv_obj_create((lv_obj_t *)parent);
    lv_obj_remove_style_all(p);
    lv_obj_set_pos(p, x, y);
    lv_obj_set_size(p, w, h);
    lv_obj_clear_flag(p, LV_OBJ_FLAG_SCROLLABLE);
    lv_obj_set_style_radius(p, radius, LV_PART_MAIN);
    lv_obj_set_style_bg_color(p, lv_color_make(r, g, b), LV_PART_MAIN);
    lv_obj_set_style_bg_opa(p, LV_OPA_COVER, LV_PART_MAIN);
}

// --- custom setup-list rows ------------------------------------------------
// A clean scrollable container (no theme chrome, hidden scrollbar) to hold rows.
void *icap_lv_make_list(void *parent, int x, int y, int w, int h) {
    lv_obj_t *c = lv_obj_create((lv_obj_t *)parent);
    lv_obj_remove_style_all(c);
    lv_obj_set_pos(c, x, y);
    lv_obj_set_size(c, w, h);
    lv_obj_set_scrollbar_mode(c, LV_SCROLLBAR_MODE_OFF);
    lv_obj_set_scroll_dir(c, LV_DIR_VER);
    return c;
}

// One list row: clean obj, optionally the accent selection fill + rounded.
void *icap_lv_make_row(void *parent, int x, int y, int w, int h, int selected) {
    lv_obj_t *row = lv_obj_create((lv_obj_t *)parent);
    lv_obj_remove_style_all(row);
    lv_obj_set_pos(row, x, y);
    lv_obj_set_size(row, w, h);
    lv_obj_clear_flag(row, LV_OBJ_FLAG_SCROLLABLE);
    if (selected) {
        lv_obj_set_style_radius(row, 6, LV_PART_MAIN);
        lv_obj_set_style_bg_color(row, lv_color_make(0x2f, 0x81, 0xff), LV_PART_MAIN);
        lv_obj_set_style_bg_opa(row, LV_OPA_COVER, LV_PART_MAIN);
    }
    return row;
}

// A dialog push-button (caller positions it): rounded; selected => accent fill +
// white text; unselected => dark panel + subtle border. Matches the prototype's
// confirm buttons (UI punch-list R5).
void *icap_lv_make_button(void *parent, int x, int y, int w, int h, int selected) {
    lv_obj_t *b = lv_obj_create((lv_obj_t *)parent);
    lv_obj_remove_style_all(b);
    lv_obj_set_pos(b, x, y);
    lv_obj_set_size(b, w, h);
    lv_obj_clear_flag(b, LV_OBJ_FLAG_SCROLLABLE);
    lv_obj_set_style_radius(b, 6, LV_PART_MAIN);
    lv_obj_set_style_bg_opa(b, LV_OPA_COVER, LV_PART_MAIN);
    if (selected) {
        lv_obj_set_style_bg_color(b, lv_color_make(0x2f, 0x81, 0xff), LV_PART_MAIN);
    } else {
        lv_obj_set_style_bg_color(b, lv_color_make(0x1c, 0x22, 0x30), LV_PART_MAIN);
        lv_obj_set_style_border_color(b, lv_color_make(0x3a, 0x42, 0x54), LV_PART_MAIN);
        lv_obj_set_style_border_width(b, 1, LV_PART_MAIN);
        lv_obj_set_style_border_opa(b, LV_OPA_COVER, LV_PART_MAIN);
    }
    return b;
}

// A small rounded color swatch (caller positions it).
void *icap_lv_make_swatch(void *parent, uint8_t r, uint8_t g, uint8_t b) {
    lv_obj_t *s = lv_obj_create((lv_obj_t *)parent);
    lv_obj_remove_style_all(s);
    lv_obj_set_size(s, 16, 16);
    lv_obj_clear_flag(s, LV_OBJ_FLAG_SCROLLABLE);
    lv_obj_set_style_radius(s, 3, LV_PART_MAIN);
    lv_obj_set_style_bg_color(s, lv_color_make(r, g, b), LV_PART_MAIN);
    lv_obj_set_style_bg_opa(s, LV_OPA_COVER, LV_PART_MAIN);
    lv_obj_set_style_border_color(s, lv_color_make(0x44, 0x4c, 0x5c), LV_PART_MAIN);
    lv_obj_set_style_border_width(s, 1, LV_PART_MAIN);
    return s;
}

// A positioned, sized colour chip (e.g. the big live preview above the color
// settings). No built-in border — the caller adds one with icap_lv_set_border.
void *icap_lv_make_swatch_box(void *parent, int x, int y, int w, int h,
                              uint8_t r, uint8_t g, uint8_t b) {
    lv_obj_t *s = lv_obj_create((lv_obj_t *)parent);
    lv_obj_remove_style_all(s);
    lv_obj_set_pos(s, x, y);
    lv_obj_set_size(s, w, h);
    lv_obj_clear_flag(s, LV_OBJ_FLAG_SCROLLABLE);
    lv_obj_set_style_radius(s, 5, LV_PART_MAIN);
    lv_obj_set_style_bg_color(s, lv_color_make(r, g, b), LV_PART_MAIN);
    lv_obj_set_style_bg_opa(s, LV_OPA_COVER, LV_PART_MAIN);
    return s;
}

// An iOS-style pill toggle (caller positions it). The theme's checked-state tint
// wasn't rendering, so — since the tree is rebuilt every frame with the state
// known up front — colour the TRACK (LV_PART_MAIN) directly: green when on, dark
// grey when off, white knob. No reliance on dynamic checked styling.
void *icap_lv_make_switch(void *parent, int on) {
    lv_obj_t *sw = lv_switch_create((lv_obj_t *)parent);
    lv_obj_set_size(sw, 32, 16);
    lv_obj_clear_flag(sw, LV_OBJ_FLAG_SCROLLABLE);
    lv_color_t track = on ? lv_color_make(0x1f, 0x9d, 0x57)   // green on
                          : lv_color_make(0x3a, 0x42, 0x54);  // grey off
    lv_obj_set_style_bg_color(sw, track, LV_PART_MAIN);
    lv_obj_set_style_bg_opa(sw, LV_OPA_COVER, LV_PART_MAIN);
    // Also tint the indicator (the checked fill) so a moved knob matches.
    lv_obj_set_style_bg_color(sw, track, LV_PART_INDICATOR);
    lv_obj_set_style_bg_opa(sw, LV_OPA_COVER, LV_PART_INDICATOR);
    lv_obj_set_style_bg_color(sw, lv_color_make(0xff, 0xff, 0xff), LV_PART_KNOB);
    lv_obj_set_style_bg_opa(sw, LV_OPA_COVER, LV_PART_KNOB);
    if (on) lv_obj_add_state(sw, LV_STATE_CHECKED);
    return sw;
}

// Phone-style battery: a bordered cell with a level fill and a terminal nub.
// Colour follows the level (crit/warn/good), matching the prototype.
void icap_lv_make_battery(void *parent, int x, int y, int pct, int charging) {
    lv_obj_t *p = (lv_obj_t *)parent;
    int w = pct < 0 ? 0 : (pct > 100 ? 100 : pct);

    lv_obj_t *cell = lv_obj_create(p);
    lv_obj_remove_style_all(cell);
    lv_obj_set_size(cell, 24, 12);
    lv_obj_set_pos(cell, x, y);
    lv_obj_clear_flag(cell, LV_OBJ_FLAG_SCROLLABLE);
    lv_obj_set_style_radius(cell, 2, LV_PART_MAIN);
    lv_obj_set_style_border_color(cell, lv_color_make(0x8b, 0x93, 0xa7), LV_PART_MAIN);
    lv_obj_set_style_border_width(cell, 1, LV_PART_MAIN);
    lv_obj_set_style_border_opa(cell, LV_OPA_COVER, LV_PART_MAIN);
    lv_obj_set_style_pad_all(cell, 2, LV_PART_MAIN);
    // Own dark body so the empty portion never reads as pure black on the main
    // screen's black background (on the show_state strip it picked up the panel).
    lv_obj_set_style_bg_color(cell, lv_color_make(0x1c, 0x22, 0x30), LV_PART_MAIN);
    lv_obj_set_style_bg_opa(cell, LV_OPA_COVER, LV_PART_MAIN);

    lv_obj_t *fill = lv_obj_create(cell);
    lv_obj_remove_style_all(fill);
    lv_obj_clear_flag(fill, LV_OBJ_FLAG_SCROLLABLE);
    lv_obj_set_size(fill, (18 * w) / 100, 6);
    lv_obj_align(fill, LV_ALIGN_LEFT_MID, 0, 0);
    lv_color_t col = w < 20 ? lv_color_make(0xd6, 0x45, 0x3d)
                   : w < 50 ? lv_color_make(0xe4, 0xa0, 0x08)
                            : lv_color_make(0x1f, 0x9d, 0x57);
    lv_obj_set_style_bg_color(fill, col, LV_PART_MAIN);
    lv_obj_set_style_bg_opa(fill, LV_OPA_COVER, LV_PART_MAIN);
    lv_obj_set_style_radius(fill, 1, LV_PART_MAIN);

    lv_obj_t *nub = lv_obj_create(p);
    lv_obj_remove_style_all(nub);
    lv_obj_clear_flag(nub, LV_OBJ_FLAG_SCROLLABLE);
    lv_obj_set_size(nub, 2, 5);
    lv_obj_set_pos(nub, x + 24, y + 3);
    lv_obj_set_style_bg_color(nub, lv_color_make(0x8b, 0x93, 0xa7), LV_PART_MAIN);
    lv_obj_set_style_bg_opa(nub, LV_OPA_COVER, LV_PART_MAIN);

    // Charging: a lightning bolt overlaid on the battery, in a bright amber.
    if (charging) {
        lv_obj_t *bolt = lv_label_create(p);
        lv_label_set_text(bolt, LV_SYMBOL_CHARGE);
        lv_obj_set_style_text_color(bolt, lv_color_make(0xff, 0xd4, 0x00), LV_PART_MAIN);
        lv_obj_align_to(bolt, cell, LV_ALIGN_CENTER, 0, 0);
    }
}
