// iCap'n LED-pin scan helper — re-pointable WS2812 driver for pin discovery.
#ifndef LED_SCAN_H
#define LED_SCAN_H
#include "pico/types.h"
#ifdef __cplusplus
extern "C" {
#endif
// Add the PIO program once (call before any use_pin).
void led_scan_init(void);
// (Re)configure the single PIO state machine to drive WS2812 on `pin`.
void led_scan_use_pin(uint pin);
// Push one pixel, 0x00GGRRBB. Blocks if FIFO full.
void led_scan_put(uint32_t grb);
// Stop driving and return `pin` to a safe input.
void led_scan_release_pin(uint pin);
#ifdef __cplusplus
}
#endif
#endif // LED_SCAN_H
