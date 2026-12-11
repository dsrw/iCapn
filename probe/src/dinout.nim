## iCap'n DIN-OUT pin probe: which GPIO drives the 5-pin MIDI OUT jack?
##
## GP16 (the radio UART TX) doesn't reach the jack, so the candidates are the
## pins nothing else claims: GP21, GP22 and GP26. Send a digit over USB serial
## to pick one; the probe toggles it at 500 Hz until the next command. A MIDI
## receiver on the jack (we use the PaintAudio Mate, watching its DIN-in pin)
## sees the toggling only for the right pin.
##
##   1 = GP21   2 = GP22   3 = GP26   0 = stop (all candidates back to inputs)
##
## Safety: before driving a pin it reads it with the pull-up and then the
## pull-down. If both reads agree, something else is driving the pin, and the
## probe refuses to drive it. Recover with `picotool reboot -f -u`.

{.emit: """/*INCLUDESECTION*/
#include "pico/stdlib.h"
#include <stdio.h>
""".}

proc stdio_init_all() {.importc, cdecl, header: "pico/stdlib.h".}
proc sleep_ms(ms: uint32) {.importc, cdecl, header: "pico/stdlib.h".}
proc sleep_us(us: uint64) {.importc, cdecl, header: "pico/stdlib.h".}
proc getchar_timeout_us(timeout_us: uint32): cint {.importc, cdecl, header: "pico/stdlib.h".}
proc printf(fmt: cstring) {.importc, varargs, cdecl, header: "<stdio.h>".}

proc gpio_init(gpio: cuint) {.importc, cdecl, header: "hardware/gpio.h".}
proc gpio_set_dir(gpio: cuint, is_out: bool) {.importc, cdecl, header: "hardware/gpio.h".}
proc gpio_put(gpio: cuint, value: bool) {.importc, cdecl, header: "hardware/gpio.h".}
proc gpio_get(gpio: cuint): bool {.importc, cdecl, header: "hardware/gpio.h".}
proc gpio_pull_up(gpio: cuint) {.importc, cdecl, header: "hardware/gpio.h".}
proc gpio_pull_down(gpio: cuint) {.importc, cdecl, header: "hardware/gpio.h".}
proc gpio_disable_pulls(gpio: cuint) {.importc, cdecl, header: "hardware/gpio.h".}

const Candidates = [21'u32, 22, 26]

proc release(pin: cuint) =
  gpio_init(pin)
  gpio_set_dir(pin, false)
  gpio_disable_pulls(pin)

proc externally_driven(pin: cuint): bool =
  gpio_init(pin)
  gpio_set_dir(pin, false)
  gpio_pull_up(pin); sleep_ms(5)
  let up = gpio_get(pin)
  gpio_pull_down(pin); sleep_ms(5)
  let down = gpio_get(pin)
  gpio_disable_pulls(pin)
  printf("GP%u: pull-up reads %d, pull-down reads %d\n", pin, cint(up), cint(down))
  up == down

proc main() =
  stdio_init_all()
  sleep_ms(1500)
  for p in Candidates: release(cuint(p))
  printf("\n=== iCap'n DIN-OUT pin probe ===\n1=GP21 2=GP22 3=GP26 0=stop\n")
  var active = -1
  var level = false
  while true:
    let c = getchar_timeout_us(0)
    if c >= int('0') and c <= int('3'):
      if active >= 0: release(cuint(active))
      active = -1
      if c == int('0'):
        printf("stopped\n")
      else:
        let pin = cuint(Candidates[c - int('1')])
        if externally_driven(pin):
          printf("GP%u is driven by something else: not touching it\n", pin)
        else:
          gpio_init(pin); gpio_set_dir(pin, true)
          active = int(pin)
          printf("toggling GP%u at 500 Hz\n", pin)
    if active >= 0:
      level = not level
      gpio_put(cuint(active), level)
    sleep_us(1000)

main()
