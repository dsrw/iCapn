// iCap'n minimal ST7789 driver for the display-pin probe.
// Clean-room: built from the public ST7789 datasheet standard init sequence; no
// OEM/MAX source consulted. Goal is only to drive the panel to a solid color so
// the DC (and maybe RST) GPIO can be found by watching the screen.

#include "hardware/spi.h"
#include "hardware/gpio.h"
#include "pico/stdlib.h"
#include "st7789.h"

#define LCD_W 240
#define LCD_H 240

static spi_inst_t *s_spi;
static uint s_cs, s_dc, s_rst;
static bool s_has_rst;

static inline void cs_sel(bool on) { gpio_put(s_cs, on ? 0 : 1); } // active-low CS

static void wr_cmd(uint8_t c) {
    gpio_put(s_dc, 0);           // command
    cs_sel(true);
    spi_write_blocking(s_spi, &c, 1);
    cs_sel(false);
}

static void wr_data(const uint8_t *d, size_t n) {
    gpio_put(s_dc, 1);           // data
    cs_sel(true);
    spi_write_blocking(s_spi, d, n);
    cs_sel(false);
}

static void wr_data1(uint8_t d) { wr_data(&d, 1); }

void st7789_setup(spi_inst_t *spi, uint sck, uint mosi, uint cs, uint dc, int rst) {
    s_spi = spi;
    s_cs = cs;
    s_dc = dc;

    spi_init(spi, 24 * 1000 * 1000);                          // 24 MHz
    spi_set_format(spi, 8, SPI_CPOL_1, SPI_CPHA_1, SPI_MSB_FIRST); // ST7789 = SPI mode 3
    gpio_set_function(sck, GPIO_FUNC_SPI);
    gpio_set_function(mosi, GPIO_FUNC_SPI);

    gpio_init(cs);  gpio_set_dir(cs, true);  gpio_put(cs, 1);
    gpio_init(dc);  gpio_set_dir(dc, true);  gpio_put(dc, 1);

    if (rst >= 0) {
        s_has_rst = true;
        s_rst = (uint)rst;
        gpio_init(s_rst); gpio_set_dir(s_rst, true); gpio_put(s_rst, 1);
    } else {
        s_has_rst = false;
    }
}

static void set_window_full(void) {
    uint8_t caset[4] = {0x00, 0x00, 0x00, 0xEF}; // 0..239
    uint8_t raset[4] = {0x00, 0x00, 0x00, 0xEF};
    wr_cmd(0x2A); wr_data(caset, 4);
    wr_cmd(0x2B); wr_data(raset, 4);
}

void st7789_init(void) {
    if (s_has_rst) {
        gpio_put(s_rst, 1); sleep_ms(10);
        gpio_put(s_rst, 0); sleep_ms(10);
        gpio_put(s_rst, 1); sleep_ms(120);
    }
    wr_cmd(0x01); sleep_ms(150);         // SWRESET
    wr_cmd(0x11); sleep_ms(120);         // SLPOUT
    wr_cmd(0x3A); wr_data1(0x55);        // COLMOD = 16bpp RGB565
    wr_cmd(0x36); wr_data1(0x00);        // MADCTL
    set_window_full();
    wr_cmd(0x21);                        // INVON (ST7789 needs inversion on)
    wr_cmd(0x13);                        // NORON
    wr_cmd(0x29); sleep_ms(50);          // DISPON
}

void st7789_fill(uint16_t color) {
    set_window_full();
    wr_cmd(0x2C);                        // RAMWR
    gpio_put(s_dc, 1);
    cs_sel(true);
    uint8_t px[2] = {(uint8_t)(color >> 8), (uint8_t)(color & 0xFF)};
    for (int i = 0; i < LCD_W * LCD_H; i++) spi_write_blocking(s_spi, px, 2);
    cs_sel(false);
}
