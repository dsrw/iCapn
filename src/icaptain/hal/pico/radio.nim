## LC12S 2.4 GHz radio (SPEC §0, §5): a plain 31250-baud MIDI UART to the
## user's Mate bridge. Run mode: CS low (module enabled; high puts it to sleep)
## and SET high (transparent). The same UART is the 5-pin DIN jacks: GP16
## drives DIN OUT and DIN IN feeds GP17 (a cable from OUT to IN, 2026-12-17,
## probe/src/dinloop.nim: every byte came back, the radio asleep or awake), so
## it stays up when the radio sleeps (`din_shares_radio`).
##
## Config (`radio_configure`): SET low, UART at 9600, write an 18-byte frame,
## read the module's reply, SET high, back to 31250. The frame is the one the
## PaintAudio Mate writes from its Setup.txt: byte 2 is the Wireless ID (units
## with the same ID hear each other), byte 7 the transmit-power index, byte 17
## the sum of the others.

import ./sdk

const
  CONFIG_BAUD = 9600
  FRAME = [0xAA'u8, 0x5A, 0x22, 0x44, 0x11, 0x33, 0x00, 0x06, 0x00,
           0x05, 0x00, 0x64, 0x00, 0x00, 0x00, 0x12, 0x00, 0x2F]
  ID_BYTE = 2
  POWER_BYTE = 7

var
  ready = false
  cs_pin, set_pin_g, run_baud: cuint

proc radio_init*(tx, rx, cs, set_pin, midi_baud: cuint) =
  cs_pin = cs; set_pin_g = set_pin; run_baud = midi_baud
  for p in [cs, set_pin]:
    gpio_init(p); gpio_set_dir(p, true)
  gpio_put(cs, true)        # asleep until radio_enable
  gpio_put(set_pin, true)   # transparent mode
  uart_init(uart0, midi_baud)
  gpio_set_function(tx, GPIO_FUNC_UART)
  gpio_set_function(rx, GPIO_FUNC_UART)
  uart_set_format(uart0, 8, 1, UART_PARITY_NONE)
  uart_set_fifo_enabled(uart0, true)
  ready = true

proc radio_enable*(on: bool) =
  ## Wake (CS low) or sleep (CS high) the module.
  if ready: gpio_put(cs_pin, not on)

proc drain() =
  while uart_is_readable(uart0): discard uart_getc(uart0)

proc radio_configure*(id, power: int): bool =
  ## Write the Wireless ID and power to the module; true if it replied. Wakes
  ## the module. Blocks for about 350 ms.
  if not ready: return false
  var f = FRAME
  f[ID_BYTE] = uint8(id and 0xFF)
  f[POWER_BYTE] = uint8(power and 0xFF)
  var sum = 0
  for i in 0 ..< f.high: sum += int(f[i])
  f[f.high] = uint8(sum and 0xFF)
  gpio_put(cs_pin, false)
  gpio_put(set_pin_g, false)       # config mode
  sleep_ms(70)
  uart_tx_wait_blocking(uart0)
  uart_set_baudrate(uart0, CONFIG_BAUD)
  drain()
  uart_write_blocking(uart0, addr f[0], csize_t(f.len))
  # The module answers with a frame starting 0xAA.
  let deadline = time_us_64() + 300_000
  var got = 0
  var first = 0'u8
  while time_us_64() < deadline and got < f.len:
    if uart_is_readable(uart0):
      let b = uint8(uart_getc(uart0))
      if got == 0: first = b
      inc got
  gpio_put(set_pin_g, true)        # transparent again
  sleep_ms(20)
  uart_set_baudrate(uart0, run_baud)
  drain()
  got >= 3 and first == 0xAA

proc radio_write*(data: open_array[uint8]) =
  if ready and data.len > 0:
    uart_write_blocking(uart0, unsafe_addr data[0], csize_t(data.len))

proc radio_read*(buf: var open_array[uint8]): int =
  ## Drain up to buf.len received bytes; returns the count.
  if not ready: return 0
  while result < buf.len and uart_is_readable(uart0):
    buf[result] = uint8(uart_getc(uart0))
    inc result
