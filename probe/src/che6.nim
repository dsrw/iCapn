## iCap'n charge-enable CONFIRMATION probe — GP6.
##
## OEM-firmware reverse engineering says BATTERY_CHARGE=[ON] does gpio_put(6, 1):
## GP6 driven HIGH (push-pull) = charging enabled, LOW = disabled. This drives GP6
## and lets you confirm with the series meter.
##
## It alternates two states, ~15 s each, forever, flashing the LCD BACKLIGHT (GP8,
## active-high) at the start of each so you can tell them apart without a serial
## monitor, then holds the backlight steady while you read the charge current:
##
##   2 flashes : GP6 = HIGH  (expect charge current to APPEAR, up from ~0.2 mA)
##   1 flash   : GP6 = LOW   (baseline — expect ~0.2 mA, charging off)
##
## If current rises during the 2-flash (HIGH) window and drops back during the
## 1-flash (LOW) window, GP6 active-high is confirmed as the charge-enable.
## State is also printed to USB serial. Recover with: 1200-baud touch (iCap'n) or
## for this probe, picotool reboot -f -u. Clean-room (hardware fact only).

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

const
  BL = 8'u   ## backlight enable = GP8 (active-high), used as the indicator
  CE = 6'u   ## charge-enable candidate = GP6

proc drive(pin: cuint, high: bool) =
  gpio_init(pin)
  gpio_set_dir(pin, true)
  gpio_put(pin, high)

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

proc main() =
  stdio_init_all()
  sleep_ms(2000)
  printf("\n=== iCap'n GP6 charge-enable confirmation probe ===\n")
  printf("legend: 2 flashes = GP6 HIGH (expect charging ON)  1 flash = GP6 LOW (off)\n")
  drive(CE, false)
  var gS = 0
  # (flash count, GP6 high?)
  const states = [(2, true), (1, false)]
  while true:
    for (cnt, high) in states:
      announce(cnt)
      drive(CE, high)
      printf(">>> STATE: GP6=%s  (%d flashes)  -- read meter --\n",
             (if high: "HIGH".cstring else: "LOW".cstring), cint(cnt))
      for _ in 0 ..< 15:
        printf("    t=%ds  GP6=%s\n",
               cint(gS), (if high: "HIGH".cstring else: "LOW".cstring))
        sleep_ms(1000)
        inc gS

main()
