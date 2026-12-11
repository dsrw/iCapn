## LC12S 2.4 GHz radio (SPEC §0, §5): a plain 31250-baud MIDI UART to the
## user's already-configured Mate bridge. Run mode: CS low (module enabled; high
## puts it to sleep) and SET high (transparent, not config). The same GP16/GP17
## UART also drives the 5-pin DIN ports.
##
## The module's RF config frame is deliberately not written: its byte layout
## isn't confirmed, and a wrong frame reconfigures the module. The stock setup
## works without it. If it's ever needed: pull SET low, UART at 9600, write the
## frame, SET high, back to 31250.

import ./sdk

var ready = false

proc radio_init*(tx, rx, cs, set_pin, midi_baud: cuint) =
  for p in [cs, set_pin]:
    gpio_init(p); gpio_set_dir(p, true)
  gpio_put(cs, false)       # enabled
  gpio_put(set_pin, true)   # transparent mode
  uart_init(uart0, midi_baud)
  gpio_set_function(tx, GPIO_FUNC_UART)
  gpio_set_function(rx, GPIO_FUNC_UART)
  uart_set_format(uart0, 8, 1, UART_PARITY_NONE)
  uart_set_fifo_enabled(uart0, true)
  ready = true

proc radio_write*(data: openArray[uint8]) =
  if ready and data.len > 0:
    uart_write_blocking(uart0, unsafeAddr data[0], csize_t(data.len))

proc radio_read*(buf: var openArray[uint8]): int =
  ## Drain up to buf.len received bytes; returns the count.
  if not ready: return 0
  while result < buf.len and uart_is_readable(uart0):
    buf[result] = uint8(uart_getc(uart0))
    inc result
