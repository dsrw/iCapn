## iCap'n LC12S probe: does the radio module keep its settings without power?
##
## At start it wakes the module (CS low, SET high) WITHOUT writing its config
## frame, then: every second it sends a CC over the air (B0 1E n, n counting),
## and prints whatever the air brings in, in hex. A Mate on the same Wireless
## ID hears the CCs, and what's sent to it comes back here. So after a power
## cycle, a link that works means the module kept the ID it was last given.
##
## USB serial commands: a digit 0..9 writes the config frame with that
## Wireless ID (the frame radio.nim writes: power index 6) and prints the
## module's reply; `w` wakes it without one, `s` puts it to sleep.
##
##   cd probe && ./build_pico.sh radiokeep

{.emit: """/*INCLUDESECTION*/
#include "pico/stdlib.h"
#include <stdio.h>
""".}

proc stdio_init_all() {.importc, cdecl, header: "pico/stdlib.h".}
proc sleep_ms(ms: uint32) {.importc, cdecl, header: "pico/stdlib.h".}
proc getchar_timeout_us(timeout_us: uint32): cint {.importc, cdecl, header: "pico/stdlib.h".}
proc time_us_64(): uint64 {.importc, cdecl, header: "pico/stdlib.h".}
proc printf(fmt: cstring) {.importc, varargs, cdecl, header: "<stdio.h>".}

proc gpio_init(gpio: cuint) {.importc, cdecl, header: "hardware/gpio.h".}
proc gpio_set_dir(gpio: cuint, is_out: bool) {.importc, cdecl, header: "hardware/gpio.h".}
proc gpio_put(gpio: cuint, value: bool) {.importc, cdecl, header: "hardware/gpio.h".}
proc gpio_set_function(gpio: cuint, fn: cuint) {.importc, cdecl, header: "hardware/gpio.h".}

type UartInst {.importc: "uart_inst_t", header: "hardware/uart.h", incomplete_struct.} = object
var uart0 {.importc: "uart0", header: "hardware/uart.h".}: ptr UartInst
proc uart_init(u: ptr UartInst, baud: cuint): cuint {.importc, cdecl, header: "hardware/uart.h".}
proc uart_set_baudrate(u: ptr UartInst, baud: cuint): cuint {.importc, cdecl, header: "hardware/uart.h".}
proc uart_putc_raw(u: ptr UartInst, c: char) {.importc, cdecl, header: "hardware/uart.h".}
proc uart_getc(u: ptr UartInst): char {.importc, cdecl, header: "hardware/uart.h".}
proc uart_is_readable(u: ptr UartInst): bool {.importc, cdecl, header: "hardware/uart.h".}
proc uart_tx_wait_blocking(u: ptr UartInst) {.importc, cdecl, header: "hardware/uart.h".}

const
  TX = 16'u32
  RX = 17'u32
  CS = 4'u32
  SET = 5'u32
  GPIO_FUNC_UART = 2'u32
  FRAME = [0xAA'u8, 0x5A, 0x22, 0x44, 0x11, 0x33, 0x00, 0x06, 0x00,
           0x05, 0x00, 0x64, 0x00, 0x00, 0x00, 0x12, 0x00, 0x2F]

proc configure(id: int, quiet = false) =
  var f = FRAME
  f[2] = uint8(id)
  var sum = 0
  for i in 0 ..< f.high: sum += int(f[i])
  f[f.high] = uint8(sum and 0xFF)
  gpio_put(CS, false)
  gpio_put(SET, false)                 # config mode
  sleep_ms(70)
  uart_tx_wait_blocking(uart0)
  discard uart_set_baudrate(uart0, 9600)
  while uart_is_readable(uart0): discard uart_getc(uart0)
  for b in f: uart_putc_raw(uart0, char(b))
  if not quiet:
    printf("config ID %d sent:", cint(id))
    for b in f: printf(" %02x", cuint(b))
    printf("\nreply:")
  let deadline = time_us_64() + 300_000
  var got = 0
  while time_us_64() < deadline and got < f.len:
    if uart_is_readable(uart0):
      let b = uint8(uart_getc(uart0))
      if not quiet: printf(" %02x", cuint(b))
      inc got
  if not quiet: printf(" (%d bytes)\n", cint(got))
  elif got != f.len: printf("ID %d: the module replied %d bytes\n", cint(id), cint(got))
  gpio_put(SET, true)                  # transparent
  sleep_ms(20)
  discard uart_set_baudrate(uart0, 31250)
  while uart_is_readable(uart0): discard uart_getc(uart0)

proc main() =
  stdio_init_all()
  for p in [CS, SET]:
    gpio_init(p); gpio_set_dir(p, true)
  gpio_put(SET, true)
  gpio_put(CS, false)                  # awake, its config as it is
  discard uart_init(uart0, 31250)
  gpio_set_function(TX, GPIO_FUNC_UART)
  gpio_set_function(RX, GPIO_FUNC_UART)
  sleep_ms(2500)
  printf("\n=== iCap'n LC12S keep probe: awake, NOT configured ===\n")
  var n = 0
  var next = time_us_64() + 1_000_000
  var line = 0
  while true:
    let c = getchar_timeout_us(0)
    if c >= int('0') and c <= int('9'): configure(c - int('0'))
    elif c == int('w'): gpio_put(CS, false); printf("awake\n")
    elif c == int('s'): gpio_put(CS, true); printf("asleep\n")
    elif c == int('x'):
      # Every Wireless ID: configured, then 500 ms sending B0 1E <id> every 100 ms and listening.
      printf("scan\n")
      for id in 0 .. 255:
        configure(id, quiet = true)
        var heard = 0
        var first: array[6, uint8]
        let until = time_us_64() + 500_000
        var tick = time_us_64()
        while time_us_64() < until:
          if time_us_64() >= tick:
            tick += 100_000
            for b in [0xB0'u8, 0x1E, uint8(id and 0x7F)]: uart_putc_raw(uart0, char(b))
          if uart_is_readable(uart0):
            let b = uint8(uart_getc(uart0))
            if heard < first.len: first[heard] = b
            inc heard
        if heard > 0:
          printf("ID %d: heard %d bytes:", cint(id), cint(heard))
          for k in 0 ..< min(heard, first.len): printf(" %02x", cuint(first[k]))
          printf("\n")
      printf("scan done\n")
      next = time_us_64() + 1_000_000
    if time_us_64() >= next:
      next += 1_000_000
      n = (n + 1) and 0x7F
      for b in [0xB0'u8, 0x1E, uint8(n)]: uart_putc_raw(uart0, char(b))
      printf("\nsent B0 1E %02x; in:", cuint(n))
      line = 0
    if uart_is_readable(uart0):
      printf(" %02x", cuint(uint8(uart_getc(uart0))))
      inc line

main()
