## iCap'n DIN loopback probe: with a MIDI cable from the OUT jack to the IN jack,
## which GPIO drives OUT, and does IN reach GP17?
##
## GP17 (UART0 RX, shared with the radio) is read as a plain input. Each
## candidate pin is toggled slowly; a pin wired to the OUT jack shows up on GP17
## through the cable (the same level, or inverted). Each candidate is tried with
## the radio asleep (CS high) and awake (CS low, SET high).
##
## Safety: a candidate is driven only after a read-back check: driven low, it
## must read low, and driven high, high; otherwise something else drives it and
## it's released at once. GP26 (a ~1.67 V reference) and GP6 (driven low, likely
## the panel's TE) aren't tried. The results repeat every few seconds over USB
## serial. Recover with `picotool reboot -f -u`.
##
##   cd probe && ./build_pico.sh dinloop

{.emit: """/*INCLUDESECTION*/
#include "pico/stdlib.h"
#include <stdio.h>
""".}

proc stdio_init_all() {.importc, cdecl, header: "pico/stdlib.h".}
proc sleep_ms(ms: uint32) {.importc, cdecl, header: "pico/stdlib.h".}
proc sleep_us(us: uint64) {.importc, cdecl, header: "pico/stdlib.h".}
proc printf(fmt: cstring) {.importc, varargs, cdecl, header: "<stdio.h>".}

proc gpio_init(gpio: cuint) {.importc, cdecl, header: "hardware/gpio.h".}
proc gpio_set_dir(gpio: cuint, is_out: bool) {.importc, cdecl, header: "hardware/gpio.h".}
proc gpio_put(gpio: cuint, value: bool) {.importc, cdecl, header: "hardware/gpio.h".}
proc gpio_get(gpio: cuint): bool {.importc, cdecl, header: "hardware/gpio.h".}
proc gpio_pull_up(gpio: cuint) {.importc, cdecl, header: "hardware/gpio.h".}
proc gpio_pull_down(gpio: cuint) {.importc, cdecl, header: "hardware/gpio.h".}
proc gpio_disable_pulls(gpio: cuint) {.importc, cdecl, header: "hardware/gpio.h".}
proc gpio_set_function(gpio: cuint, fn: cuint) {.importc, cdecl, header: "hardware/gpio.h".}

type UartInst {.importc: "uart_inst_t", header: "hardware/uart.h", incomplete_struct.} = object
var uart0 {.importc: "uart0", header: "hardware/uart.h".}: ptr UartInst
proc uart_init(u: ptr UartInst, baud: cuint): cuint {.importc, cdecl, header: "hardware/uart.h".}
proc uart_deinit(u: ptr UartInst) {.importc, cdecl, header: "hardware/uart.h".}
proc uart_putc_raw(u: ptr UartInst, c: char) {.importc, cdecl, header: "hardware/uart.h".}
proc uart_getc(u: ptr UartInst): char {.importc, cdecl, header: "hardware/uart.h".}
proc uart_is_readable(u: ptr UartInst): bool {.importc, cdecl, header: "hardware/uart.h".}
proc uart_tx_wait_blocking(u: ptr UartInst) {.importc, cdecl, header: "hardware/uart.h".}
proc time_us_64(): uint64 {.importc, cdecl, header: "pico/stdlib.h".}
const GPIO_FUNC_UART = 2'u32

const
  IN_PIN = 17'u32
  CS_PIN = 4'u32
  SET_PIN = 5'u32
  CANDIDATES = [16'u32, 21, 22]
  TOGGLES = 200

proc release(pin: cuint) =
  gpio_init(pin)
  gpio_set_dir(pin, false)
  gpio_disable_pulls(pin)

proc pulls(pin: cuint): (bool, bool) =
  gpio_init(pin)
  gpio_set_dir(pin, false)
  gpio_pull_up(pin); sleep_ms(3)
  let up = gpio_get(pin)
  gpio_pull_down(pin); sleep_ms(3)
  let down = gpio_get(pin)
  gpio_disable_pulls(pin)
  (up, down)

proc drive_ok(pin: cuint, level: bool): bool =
  ## Drive `pin` to `level`; true if its pad reads it back (nothing fighting it).
  gpio_put(pin, level)
  sleep_us(20)
  gpio_get(pin) == level

proc radio(awake: bool) =
  gpio_init(CS_PIN); gpio_set_dir(CS_PIN, true)
  gpio_init(SET_PIN); gpio_set_dir(SET_PIN, true)
  gpio_put(SET_PIN, true)          # transparent
  gpio_put(CS_PIN, not awake)      # low: enabled
  sleep_ms(50)

proc try_pin(pin: cuint) =
  ## Toggle `pin`, counting how often GP17 follows it (same) or its opposite (inverted).
  gpio_init(pin)
  gpio_set_dir(pin, true)
  if not drive_ok(pin, true) or not drive_ok(pin, false):
    release(pin)
    printf("  GP%u: something else drives it (read-back failed): released\n", pin)
    return
  var same, inverted, in_changes = 0
  var last_in = gpio_get(IN_PIN)
  for k in 0 ..< TOGGLES:
    let level = (k and 1) == 0
    if not drive_ok(pin, level):
      release(pin)
      printf("  GP%u: read-back failed mid-test: released\n", pin)
      return
    sleep_us(400)
    let v = gpio_get(IN_PIN)
    if v != last_in: inc in_changes
    last_in = v
    if v == level: inc same else: inc inverted
  gpio_put(pin, true)              # MIDI idles high
  release(pin)
  printf("  GP%u: GP17 same %d, inverted %d, changes %d of %d%s\n", pin, same, inverted, in_changes, TOGGLES,
         (if in_changes > TOGGLES div 2: cstring(" <== OUT reaches IN") else: cstring("")))

proc uart_loop(label: cstring) =
  ## Real MIDI: 256 bytes (every value, and MIDI messages) out GP16 at 31250, read back on GP17.
  discard uart_init(uart0, 31250)
  gpio_set_function(16, GPIO_FUNC_UART)
  gpio_set_function(17, GPIO_FUNC_UART)
  sleep_ms(5)
  while uart_is_readable(uart0): discard uart_getc(uart0)
  var sent: array[256, uint8]
  for i in 0 ..< 256: sent[i] = uint8(255 - i)
  var got: array[300, uint8]
  var n = 0
  for i in 0 ..< 256:
    uart_putc_raw(uart0, char(sent[i]))
    while uart_is_readable(uart0) and n < got.len:
      got[n] = uint8(uart_getc(uart0)); inc n
  uart_tx_wait_blocking(uart0)
  let deadline = time_us_64() + 200_000
  while time_us_64() < deadline:
    while uart_is_readable(uart0) and n < got.len:
      got[n] = uint8(uart_getc(uart0)); inc n
  var good = 0
  for i in 0 ..< min(n, 256):
    if got[i] == sent[i]: inc good
  # One at a time: each byte out, then up to 5 ms for it to come back.
  var echoed = 0
  var lost: array[8, int]
  var nlost = 0
  for i in 0 ..< 256:
    uart_putc_raw(uart0, char(i))
    let until = time_us_64() + 5_000
    var back = -1
    while time_us_64() < until and back < 0:
      if uart_is_readable(uart0): back = int(uint8(uart_getc(uart0)))
    if back == i: inc echoed
    elif nlost < lost.len: lost[nlost] = i; inc nlost
  printf("  one at a time: %d of 256 came back", echoed)
  for k in 0 ..< nlost: printf(" (lost %02x)", cuint(lost[k]))
  printf("\n")
  printf("  UART 31250 (%s): sent 256, got %d, %d match%s\n", label, n, good,
         (if n == 256 and good == 256: cstring(" <== MIDI loops OK") else: cstring("")))
  if good < 256 and n > 0:
    printf("    first bytes back:")
    for i in 0 ..< min(n, 16): printf(" %02x", cuint(got[i]))
    printf("\n")
  uart_deinit(uart0)
  release(16); release(17)

proc main() =
  stdio_init_all()
  sleep_ms(2500)
  release(IN_PIN)
  for p in CANDIDATES: release(cuint(p))
  var round = 0
  while true:
    inc round
    printf("\n=== iCap'n DIN loopback probe, round %d ===\n", round)
    for p in [IN_PIN, 16'u32, 21, 22]:
      let (up, down) = pulls(cuint(p))
      printf("GP%u idle: pull-up reads %d, pull-down reads %d\n", p, cint(up), cint(down))
    for awake in [false, true]:
      radio(awake)
      release(IN_PIN)
      printf("radio %s: GP17 idles %d\n", (if awake: cstring("awake") else: cstring("asleep")), cint(gpio_get(IN_PIN)))
      for p in CANDIDATES: try_pin(cuint(p))
      uart_loop(if awake: cstring("radio awake") else: cstring("radio asleep"))
    radio(false)
    sleep_ms(3000)

main()
