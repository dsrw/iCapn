// iCap'n LED-pin scan helper. Reuses the WS2812 PIO program but lets the probe
// re-point the one state machine to a different candidate GPIO between tries,
// adding the program to PIO instruction memory only once (avoids exhausting it).
// Clean-room; derived from the public pico-sdk WS2812 example pattern.

#include "hardware/pio.h"
#include "hardware/clocks.h"
#include "hardware/gpio.h"
#include "ws2812.pio.h"
#include "led_scan.h"

#define LS_FREQ 800000.0f
#define LS_CPB (ws2812_T1 + ws2812_T2 + ws2812_T3)

static PIO  s_pio = pio0;
static uint s_sm  = 0;
static uint s_offset;
static bool s_added = false;

void led_scan_init(void) {
    if (!s_added) {
        s_offset = pio_add_program(s_pio, &ws2812_program);
        s_added = true;
    }
}

void led_scan_use_pin(uint pin) {
    pio_sm_set_enabled(s_pio, s_sm, false);
    pio_sm_config c = ws2812_program_get_default_config(s_offset);
    sm_config_set_sideset_pins(&c, pin);
    sm_config_set_out_shift(&c, false, true, 24);
    sm_config_set_fifo_join(&c, PIO_FIFO_JOIN_TX);
    float div = (float)clock_get_hz(clk_sys) / (LS_FREQ * (float)LS_CPB);
    sm_config_set_clkdiv(&c, div);
    pio_gpio_init(s_pio, pin);
    pio_sm_set_consecutive_pindirs(s_pio, s_sm, pin, 1, true);
    pio_sm_init(s_pio, s_sm, s_offset, &c);
    pio_sm_set_enabled(s_pio, s_sm, true);
}

void led_scan_put(uint32_t grb) {
    pio_sm_put_blocking(s_pio, s_sm, grb << 8u);
}

void led_scan_release_pin(uint pin) {
    pio_sm_set_enabled(s_pio, s_sm, false);
    gpio_init(pin);              // back to SIO
    gpio_set_dir(pin, false);    // input, no pulls (safe idle)
}
