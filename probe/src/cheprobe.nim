## iCap'n charge-enable probe (GP21 / GP22) — the only two unassigned GPIOs.
##
## Charging is OFF by default (both pins floating). This cycles through the four
## driven states plus a floating baseline, ~10 s each, forever. At the START of
## each state it flashes the LCD BACKLIGHT (GP8, active-high) a number of times
## so you can tell states apart WITHOUT a serial monitor, then holds the
## backlight steady for 10 s while you read the battery charge current on the
## multimeter (10 A range, in series with the battery box, USB plugged in).
##
##   1 flash : GP21 = HIGH
##   2 flash : GP21 = LOW
##   3 flash : GP22 = HIGH
##   4 flash : GP22 = LOW
##   5 flash : both floating (baseline — should read ~0, i.e. charging off)
##
## When the meter shows charge current, note the flash-count that just preceded
## it: that pin + level is the charge-enable (and its active polarity).
## State is also printed to USB serial as a backup.
## Recover to normal firmware with: picotool reboot -f -u  (verified). Clean-room.

{.emit: """/*INCLUDESECTION*/
#include "pico/stdlib.h"
#include <stdio.h>
""".}

proc stdio_init_all() {.importc, cdecl, header: "pico/stdlib.h".}
proc sleep_ms(ms: uint32) {.importc, cdecl, header: "pico/stdlib.h".}
proc printf(fmt: cstring) {.importc, varargs, cdecl, header: "<stdio.h>".}

proc gpio_init(gpio: cuint) {.importc, cdecl, header: "hardware/gpio.h".}
proc gpio_set_dir(gpio: cuint, is_out: bool) {.importc, cdecl, header: "hardware/gpio.h".}
proc gpio_put(gpio: cuint, value: bool) {.importc, cdecl, header: "hardware/gpio.h".}
proc gpio_disable_pulls(gpio: cuint) {.importc, cdecl, header: "hardware/gpio.h".}

const BL = 8'u  ## backlight enable = GP8 (active-high), used as the indicator

proc as_input(pin: cuint) =
  ## float the pin (matches power-on default = charging off baseline)
  gpio_init(pin)
  gpio_set_dir(pin, false)
  gpio_disable_pulls(pin)

proc drive(pin: cuint, high: bool) =
  gpio_init(pin)
  gpio_set_dir(pin, true)
  gpio_put(pin, high)

proc set_pin(pin: cuint, s: int) =
  ## s: -1 = input/float, 0 = drive low, 1 = drive high
  if s < 0: as_input(pin)
  else: drive(pin, s == 1)

proc announce(n: int) =
  ## flash the backlight n times, then leave it ON for the hold
  gpio_init(BL)
  gpio_set_dir(BL, true)
  gpio_put(BL, false)
  sleep_ms(600)
  for _ in 0 ..< n:
    gpio_put(BL, true);  sleep_ms(350)
    gpio_put(BL, false); sleep_ms(300)
  gpio_put(BL, true)   # steady on for the read window

proc lvl(s: int): cstring =
  if s < 0: "float".cstring elif s == 0: "LOW".cstring else: "HIGH".cstring

proc main() =
  stdio_init_all()
  sleep_ms(2000)
  printf("\n=== iCap'n charge-enable probe: GP21/GP22 ===\n")
  printf("legend: 1=GP21 HIGH  2=GP21 LOW  3=GP22 HIGH  4=GP22 LOW  5=both float\n")
  # (flash count, GP21 state, GP22 state);  state: -1 float / 0 low / 1 high
  const STATES = [
    (1, 1, -1),    # GP21 HIGH
    (2, 0, -1),    # GP21 LOW
    (3, -1, 1),    # GP22 HIGH
    (4, -1, 0),    # GP22 LOW
    (5, -1, -1),   # baseline: both float (expect ~0)
  ]
  as_input(21'u)
  as_input(22'u)
  var gs = 0   # global elapsed seconds (approx; heartbeat for log correlation)
  while true:
    for (cnt, s21, s22) in STATES:
      announce(cnt)
      set_pin(21'u, s21)
      set_pin(22'u, s22)
      printf(">>> STATE %d  (%d flashes)  GP21=%s GP22=%s  -- read meter --\n",
             cint(cnt), cint(cnt), lvl(s21), lvl(s22))
      for _ in 0 ..< 10:
        printf("    t=%ds  state=%d  GP21=%s GP22=%s\n",
               cint(gs), cint(cnt), lvl(s21), lvl(s22))
        sleep_ms(1000)
        inc gs

main()
