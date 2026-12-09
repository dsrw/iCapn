// iCap'n minimal ST7789 driver for the display-pin probe (clean-room, from the
// public ST7789 datasheet init sequence). Not the shipping driver — just enough
// to light the panel a solid color so we can find DC/RST by observation.
#ifndef ST7789_H
#define ST7789_H
#include "hardware/spi.h"
#include "pico/types.h"
#ifdef __cplusplus
extern "C" {
#endif

// Configure SPI + control pins. rst < 0 means "no hardware reset pin" (SWRESET only).
void st7789_setup(spi_inst_t *spi, uint sck, uint mosi, uint cs, uint dc, int rst);
// Run the init sequence (reset, sleep-out, COLMOD RGB565, 240x240 window, display on).
void st7789_init(void);
// Fill the whole 240x240 panel with one RGB565 color.
void st7789_fill(uint16_t color);

#ifdef __cplusplus
}
#endif
#endif // ST7789_H
