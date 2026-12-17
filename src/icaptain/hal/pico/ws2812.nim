## WS2812 ("NeoPixel") chain on one PIO state machine (SPEC §7). The bit timing
## lives in csource/ws2812.pio (PIO assembly, assembled at build time into
## ws2812.pio.h); this is the setup and the pixel push.

import ./sdk

var ws2812_program {.importc, header: "ws2812.pio.h".}: PioProgram
proc ws2812_program_get_default_config(offset: cuint): PioSmConfig {.
  importc, cdecl, header: "ws2812.pio.h".}
let
  ws2812_t1 {.importc: "ws2812_T1", header: "ws2812.pio.h".}: cint
  ws2812_t2 {.importc: "ws2812_T2", header: "ws2812.pio.h".}: cint
  ws2812_t3 {.importc: "ws2812_T3", header: "ws2812.pio.h".}: cint

const
  BIT_HZ = 800_000.0
  SM = 0'u32

var ready = false

proc ws2812_init*(pin: cuint) =
  let offset = pio_add_program(pio0, addr ws2812_program)
  var c = ws2812_program_get_default_config(offset)
  sm_config_set_sideset_pins(addr c, pin)
  sm_config_set_out_shift(addr c, false, true, 24)  # MSB first, autopull 24 bits
  sm_config_set_fifo_join(addr c, PIO_FIFO_JOIN_TX)
  let cycles_per_bit = float(ws2812_t1 + ws2812_t2 + ws2812_t3)
  sm_config_set_clkdiv(addr c, cfloat(float(clock_get_hz(clk_sys)) / (BIT_HZ * cycles_per_bit)))
  pio_gpio_init(pio0, pin)
  pio_sm_set_consecutive_pindirs(pio0, SM, pin, 1, true)
  pio_sm_init(pio0, SM, offset, addr c)
  pio_sm_set_enabled(pio0, SM, true)
  ready = true

proc ws2812_put*(grb: uint32) =
  ## One pixel, 0x00GGRRBB; left-justified to the top 24 bits for the PIO.
  if ready: pio_sm_put_blocking(pio0, SM, grb shl 8)
