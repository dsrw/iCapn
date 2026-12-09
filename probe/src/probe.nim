## iCap'n pin-probe — standalone READ-ONLY GPIO discovery firmware.
##
## Purpose (SPEC §12b): flashed onto the Captain for a joint hardware session, it
## turns the unit into a wiring sniffer. Every scanned GPIO is an INPUT with a
## pull-up — NO pin is ever driven as an output, so a mis-wired pin can never be
## contended. The user presses each footswitch, turns the encoder and moves the
## pedals; the USB-CDC serial log then says exactly which GPIO each control is
## wired to, so the ASSUMED map in boards.nim can be replaced with facts.
##
## This is deliberately NOT part of the iCap'n firmware proper — its own tiny
## program + build (probe/build_pico.sh), using the SDK's built-in stdio-USB CDC
## (no custom descriptors needed).
##
## Clean-room: built only from the SPEC + our own code; no OEM source consulted.

{.emit: """/*INCLUDESECTION*/
#include "pico/stdlib.h"
#include <stdio.h>
""".}

proc stdio_init_all() {.importc, cdecl, header: "pico/stdlib.h".}
proc sleep_ms(ms: uint32) {.importc, cdecl, header: "pico/stdlib.h".}
proc printf(fmt: cstring) {.importc, varargs, cdecl, header: "<stdio.h>".}

proc gpio_init(gpio: cuint) {.importc, cdecl, header: "hardware/gpio.h".}
proc gpio_set_dir(gpio: cuint, is_out: bool) {.importc, cdecl, header: "hardware/gpio.h".}
proc gpio_pull_up(gpio: cuint) {.importc, cdecl, header: "hardware/gpio.h".}
proc gpio_get(gpio: cuint): bool {.importc, cdecl, header: "hardware/gpio.h".}

proc adc_init() {.importc, cdecl, header: "hardware/adc.h".}
proc adc_gpio_init(gpio: cuint) {.importc, cdecl, header: "hardware/adc.h".}
proc adc_select_input(input: cuint) {.importc, cdecl, header: "hardware/adc.h".}
proc adc_read(): cushort {.importc, cdecl, header: "hardware/adc.h".}

const
  DIG_LO = 0        ## digital scan range (inclusive): GP0..
  DIG_HI = 22       ## ..GP22. Skips GP23/24/25 (Pico internal) and 26-28 (ADC).
  ADC_PINS = [26, 27, 28]   ## GP26/27/28 = ADC inputs 0/1/2
  LOOP_MS = 8'u32           ## ~8 ms scan cadence
  ADC_EVERY = 60            ## sample ADC every ~0.5 s
  ADC_FORCE = 300           ## force-print every ADC reading every ~2.4 s
  ADC_DELTA = 120           ## ...or sooner on a change this large (of 4095)
  HEARTBEAT = 700           ## "still running" line every ~5.6 s

proc level(v: bool): cstring = (if v: "HIGH".cstring else: "LOW".cstring)

proc banner() =
  printf("\n=== iCap'n pin-probe (read-only) ===\n")
  printf("All scanned GPIOs are INPUTS with pull-ups; NO pin is driven.\n")
  printf("Digital scan GP%d..GP%d (idle HIGH; pressed-to-ground = LOW).\n",
         cint(DIG_LO), cint(DIG_HI))
  printf("ADC: GP26=ADC0, GP27=ADC1, GP28=ADC2.\n")
  printf("Press each footswitch, turn the encoder, move the pedals.\n\n")

proc main() =
  stdio_init_all()
  sleep_ms(2500) # let the host enumerate the CDC port before the banner

  banner()

  # Configure digital inputs with pull-ups.
  var prev: array[DIG_LO .. DIG_HI, bool]
  for p in DIG_LO .. DIG_HI:
    gpio_init(cuint(p))
    gpio_set_dir(cuint(p), false) # input
    gpio_pull_up(cuint(p))

  # Configure ADC inputs (high-Z, no pull — so a pedal wiper reads true).
  adc_init()
  for gp in ADC_PINS:
    adc_gpio_init(cuint(gp))
  var adc_prev: array[3, int]

  sleep_ms(5) # let pull-ups settle before the baseline snapshot

  # Baseline snapshot so the user sees the idle state of every line.
  printf("--- baseline ---\n")
  for p in DIG_LO .. DIG_HI:
    prev[p] = gpio_get(cuint(p))
    printf("GPIO %2d = %s\n", cint(p), level(prev[p]))
  for i in 0 ..< ADC_PINS.len:
    adc_select_input(cuint(i))
    adc_prev[i] = int(adc_read())
    printf("ADC%d (GP%d) = %d\n", cint(i), cint(ADC_PINS[i]), cint(adc_prev[i]))
  printf("--- watching for changes ---\n")

  var tick = 0
  while true:
    # Digital transitions.
    for p in DIG_LO .. DIG_HI:
      let v = gpio_get(cuint(p))
      if v != prev[p]:
        printf("GPIO %2d -> %s\n", cint(p), level(v))
        prev[p] = v

    # ADC on a slow cadence / on a meaningful change.
    if tick mod ADC_EVERY == 0:
      for i in 0 ..< ADC_PINS.len:
        adc_select_input(cuint(i))
        let raw = int(adc_read())
        if abs(raw - adc_prev[i]) >= ADC_DELTA or tick mod ADC_FORCE == 0:
          printf("ADC%d (GP%d) = %d\n", cint(i), cint(ADC_PINS[i]), cint(raw))
          adc_prev[i] = raw

    if tick mod HEARTBEAT == 0 and tick > 0:
      printf("[probe running]\n")

    inc tick
    sleep_ms(LOOP_MS)

main()
