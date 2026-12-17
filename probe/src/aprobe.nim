## iCap'n ADC + digital probe v2 — hunts the 3 "invisible" footswitches (2, 3, 4).
##
## Findings so far: switches 2/3/4 pull NOTHING on digital GP0..GP22, and NOTHING on
## ADC0/1/2 (GP26=fixed ~2105 battery/VSYS divider; GP27/28 float). This v2 widens the
## net to every remaining pin: it samples ADC0..ADC3 (adds GP29) and scans digital
## GP0..GP25 (adds the special-function GP23/24/25), keeping GP6/GP8 driven LOW so the
## encoder (GP0) and known switches still anchor. If 2/3/4 are a ladder on GP29 or on a
## GP23-25 input, this catches them.
##
## Read-only; no crash/hang paths; recoverable via `picotool reboot -f -u` (verified).
## Clean-room; no OEM source consulted.

{.emit: """/*INCLUDESECTION*/
#include "pico/stdlib.h"
#include "hardware/adc.h"
#include <stdio.h>
""".}

proc stdio_init_all() {.importc, cdecl, header: "pico/stdlib.h".}
proc sleep_ms(ms: uint32) {.importc, cdecl, header: "pico/stdlib.h".}
proc sleep_us(us: uint64) {.importc, cdecl, header: "pico/stdlib.h".}
proc printf(fmt: cstring) {.importc, varargs, cdecl, header: "<stdio.h>".}

proc gpio_init(gpio: cuint) {.importc, cdecl, header: "hardware/gpio.h".}
proc gpio_set_dir(gpio: cuint, is_out: bool) {.importc, cdecl, header: "hardware/gpio.h".}
proc gpio_pull_up(gpio: cuint) {.importc, cdecl, header: "hardware/gpio.h".}
proc gpio_put(gpio: cuint, value: bool) {.importc, cdecl, header: "hardware/gpio.h".}
proc gpio_get(gpio: cuint): bool {.importc, cdecl, header: "hardware/gpio.h".}
proc gpio_set_drive_strength(gpio: cuint, ds: cuint) {.importc, cdecl, header: "hardware/gpio.h".}

proc adc_init() {.importc, cdecl, header: "hardware/adc.h".}
proc adc_gpio_init(gpio: cuint) {.importc, cdecl, header: "hardware/adc.h".}
proc adc_select_input(input: cuint) {.importc, cdecl, header: "hardware/adc.h".}
proc adc_read(): uint16 {.importc, cdecl, header: "hardware/adc.h".}

const
  DRIVE_2MA = 0'u32
  COLS = [6, 8]
  ROW_LO = 0
  ROW_HI = 25                  ## now includes GP23/24/25
  NADC = 4                     ## ADC0..ADC3 = GP26,27,28,29
  ADC_GPIOS = [26, 27, 28, 29]
  ADC_THRESH = 150             ## 12-bit counts of change worth reporting
  SETTLE_US = 1200'u64
  HEARTBEAT = 120

proc is_col(p: int): bool =
  for c in COLS:
    if c == p: return true
  false

proc iabs(x: int): int = (if x < 0: -x else: x)

proc main() =
  stdio_init_all()
  sleep_ms(2500)
  printf("\n=== iCap'n ADC + digital probe v2 ===\n")
  printf("Full sweep: digital GP0..GP25 + ADC0..ADC3 (GP26/27/28/29). Press 2, 3, 4.\n\n")

  # digital rows: input + pull-up
  for p in ROW_LO .. ROW_HI:
    if is_col(p): continue
    gpio_init(cuint(p))
    gpio_set_dir(cuint(p), false)
    gpio_pull_up(cuint(p))
  # columns GP6/GP8 driven LOW (anchors)
  for c in COLS:
    gpio_init(cuint(c))
    gpio_set_dir(cuint(c), true)
    gpio_set_drive_strength(cuint(c), DRIVE_2MA)
    gpio_put(cuint(c), false)

  # ADC
  adc_init()
  for g in ADC_GPIOS:
    adc_gpio_init(cuint(g))

  printf("--- ready ---\n")

  var prev_mask: uint32 = 0xFFFFFFFF'u32
  var prev_adc: array[NADC, int]
  for k in 0 ..< NADC: prev_adc[k] = -9999
  var tick = 0

  while true:
    sleep_us(SETTLE_US)
    # digital rows
    var m: uint32 = 0
    for p in ROW_LO .. ROW_HI:
      if is_col(p): continue
      if not gpio_get(cuint(p)):
        m = m or (1'u32 shl p)
    # adc channels 0..3
    var a: array[NADC, int]
    for k in 0 ..< NADC:
      adc_select_input(cuint(k))
      sleep_us(20)
      a[k] = int(adc_read())

    var adc_changed = false
    for k in 0 ..< NADC:
      if iabs(a[k] - prev_adc[k]) > ADC_THRESH: adc_changed = true

    if m != prev_mask or adc_changed:
      printf("DIG lows:")
      var any = false
      for p in ROW_LO .. ROW_HI:
        if (m and (1'u32 shl p)) != 0:
          printf(" GP%d", cint(p)); any = true
      if not any: printf(" (none)")
      printf("   ADC0=%d ADC1=%d ADC2=%d ADC3(GP29)=%d\n",
             cint(a[0]), cint(a[1]), cint(a[2]), cint(a[3]))
      prev_mask = m
      for k in 0 ..< NADC: prev_adc[k] = a[k]

    if tick mod HEARTBEAT == 0 and tick > 0:
      printf("[adc probe] ADC0=%d ADC1=%d ADC2=%d ADC3=%d\n",
             cint(a[0]), cint(a[1]), cint(a[2]), cint(a[3]))
    inc tick
    sleep_ms(8)

main()
