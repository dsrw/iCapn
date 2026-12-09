// iCap'n display backlight control (PWM dimming). Separate from the LVGL glue in
// icap_display.c so it works in any build config. STD10: backlight = GP8,
// ACTIVE-HIGH (confirmed by probe: brightness tracks PWM duty, HIGH = on).
#ifndef ICAP_BACKLIGHT_H
#define ICAP_BACKLIGHT_H
#include "pico/types.h"
#ifdef __cplusplus
extern "C" {
#endif

// Configure hardware PWM on `pin` (~1 kHz) and start at full brightness.
void icap_backlight_init(uint pin);
// Set brightness 0..100 (%). Active-high: 0 = off, 100 = full.
void icap_backlight_set(uint8_t percent);

#ifdef __cplusplus
}
#endif
#endif // ICAP_BACKLIGHT_H
