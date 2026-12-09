// iCap'n WS2812 PIO glue — public surface for the Nim HAL. See icap_ws2812.c.
#ifndef ICAP_WS2812_H
#define ICAP_WS2812_H

#include "pico/types.h"

#ifdef __cplusplus
extern "C" {
#endif

// Bring up one PIO state machine driving a WS2812 chain on `pin`.
void icap_ws2812_init(uint pin);

// Push one pixel as 0x00GGRRBB (GRB, 8 bits each). Blocks if the FIFO is full.
void icap_ws2812_put(uint32_t grb);

#ifdef __cplusplus
}
#endif

#endif // ICAP_WS2812_H
