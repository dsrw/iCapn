## iCap'n ADC monitor — continuously reads the four ADC-capable pins (GP26=ADC0,
## GP27=ADC1, GP28=ADC2, GP29=ADC3) and prints raw + volts, so we can (1) identify
## the battery-sense channel by comparing to a multimeter reading of the battery,
## and (2) identify the expression-jack ADC pins by watching which channel swings
## when a switch plugged into a jack is toggled.
##
## Read-only (ADC inputs). Prints on change (>THRESH counts on any channel) plus a
## periodic heartbeat, to keep the log readable. Recoverable via picotool. Clean-room.

{.emit: """/*INCLUDESECTION*/
#include "pico/stdlib.h"
#include "hardware/adc.h"
#include <stdio.h>
""".}

proc stdio_init_all() {.importc, cdecl, header: "pico/stdlib.h".}
proc sleep_ms(ms: uint32) {.importc, cdecl, header: "pico/stdlib.h".}
proc printf(fmt: cstring) {.importc, varargs, cdecl, header: "<stdio.h>".}

proc adc_init() {.importc, cdecl, header: "hardware/adc.h".}
proc adc_gpio_init(gpio: cuint) {.importc, cdecl, header: "hardware/adc.h".}
proc adc_select_input(input: cuint) {.importc, cdecl, header: "hardware/adc.h".}
proc adc_read(): uint16 {.importc, cdecl, header: "hardware/adc.h".}

const
  THRESH = 12            ## raw-count change on any channel that forces a print
  HEARTBEAT_MS = 3000'u32
  POLL_MS = 120'u32

proc read_avg(ch: int): int =
  ## average a few samples to steady the reading
  adc_select_input(cuint(ch))
  var s = 0
  for i in 0 ..< 8:
    s += int(adc_read())
  s div 8

proc mv(raw: int): int = (raw * 3300) div 4095   ## millivolts (3.3V ref)

proc main() =
  stdio_init_all()
  sleep_ms(2500)
  adc_init()
  adc_gpio_init(26); adc_gpio_init(27); adc_gpio_init(28); adc_gpio_init(29)
  printf("\n=== iCap'n ADC monitor (GP26..GP29) ===\n")
  printf("Columns: ADC0/GP26  ADC1/GP27  ADC2/GP28  ADC3/GP29  (raw, then mV)\n")
  printf("Prints on change + every 3s. Toggle a switch in an exp jack to spot it.\n\n")

  var prev: array[4, int] = [-99, -99, -99, -99]
  var since_beat = 0'u32
  while true:
    var cur: array[4, int]
    for c in 0 ..< 4: cur[c] = read_avg(c)  # ADC channel c (0..3) == GP(26+c)
    var changed = false
    for c in 0 ..< 4:
      if cur[c] > prev[c] + THRESH or cur[c] < prev[c] - THRESH: changed = true
    if changed or since_beat >= HEARTBEAT_MS:
      printf("GP26=%4d(%4dmV)  GP27=%4d(%4dmV)  GP28=%4d(%4dmV)  GP29=%4d(%4dmV)\n",
             cint(cur[0]), cint(mv(cur[0])), cint(cur[1]), cint(mv(cur[1])),
             cint(cur[2]), cint(mv(cur[2])), cint(cur[3]), cint(mv(cur[3])))
      for c in 0 ..< 4: prev[c] = cur[c]
      since_beat = 0
    sleep_ms(POLL_MS)
    since_beat += POLL_MS

main()
