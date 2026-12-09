// iCap'n WS2812 PIO glue (SPEC §7).
//
// Thin C helpers around the generated ws2812.pio header so the Nim HAL
// (hal_pico.nim) can bring up and feed the NeoPixel chain without touching the
// PIO FIFO details. One state machine on PIO0 drives the whole chain; pixels
// are pushed 24-bit GRB, MSB-first, left-justified into the 32-bit FIFO word.

#include "hardware/pio.h"
#include "hardware/clocks.h"
#include "ws2812.pio.h"
#include "icap_ws2812.h"

#define ICAP_WS2812_FREQ 800000.0f
// Cycles per bit = T1 + T2 + T3 from ws2812.pio.
#define ICAP_WS2812_CYCLES_PER_BIT (ws2812_T1 + ws2812_T2 + ws2812_T3)

static PIO   s_pio = pio0;
static uint  s_sm  = 0;
static bool  s_ready = false;

void icap_ws2812_init(uint pin) {
    s_pio = pio0;
    s_sm  = 0;
    uint offset = pio_add_program(s_pio, &ws2812_program);

    pio_sm_config c = ws2812_program_get_default_config(offset);
    sm_config_set_sideset_pins(&c, pin);
    // 24-bit words, shift left (MSB first), autopull at 24 bits.
    sm_config_set_out_shift(&c, false, true, 24);
    sm_config_set_fifo_join(&c, PIO_FIFO_JOIN_TX);

    float div = (float)clock_get_hz(clk_sys) /
                (ICAP_WS2812_FREQ * (float)ICAP_WS2812_CYCLES_PER_BIT);
    sm_config_set_clkdiv(&c, div);

    pio_gpio_init(s_pio, pin);
    pio_sm_set_consecutive_pindirs(s_pio, s_sm, pin, 1, true);
    pio_sm_init(s_pio, s_sm, offset, &c);
    pio_sm_set_enabled(s_pio, s_sm, true);
    s_ready = true;
}

// grb: 0x00GGRRBB. Left-justified to the top 24 bits for the PIO out loop.
void icap_ws2812_put(uint32_t grb) {
    if (!s_ready) return;
    pio_sm_put_blocking(s_pio, s_sm, grb << 8u);
}
