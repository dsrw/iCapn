## iCap'n LED-pin probe — finds the WS2812 NeoPixel data GPIO.
##
## There is no way to read which pin the LED chain is on; we must DRIVE a correct
## WS2812 signal on each free candidate pin and see which one lights the pedal's
## NeoPixels. This probe re-points the (timing-correct) PIO WS2812 driver to each
## candidate in turn, lights the chain DIM white for a few seconds (low current),
## then clears it, announcing the pin over serial. The user watches and reports
## which GP number is announced when the LEDs light.
##
## Only drives one candidate at a time, dim; releases each pin to a safe input
## afterward. No crash/hang paths; recoverable via `picotool reboot -f -u`
## (verified). Clean-room; no OEM source consulted.

{.emit: """/*INCLUDESECTION*/
#include "pico/stdlib.h"
#include "led_scan.h"
#include <stdio.h>
""".}

proc stdio_init_all() {.importc, cdecl, header: "pico/stdlib.h".}
proc sleep_ms(ms: uint32) {.importc, cdecl, header: "pico/stdlib.h".}
proc printf(fmt: cstring) {.importc, varargs, cdecl, header: "<stdio.h>".}

proc led_scan_init() {.importc, cdecl, header: "led_scan.h".}
proc led_scan_use_pin(pin: cuint) {.importc, cdecl, header: "led_scan.h".}
proc led_scan_put(grb: uint32) {.importc, cdecl, header: "led_scan.h".}
proc led_scan_release_pin(pin: cuint) {.importc, cdecl, header: "led_scan.h".}

const
  ## Free / unknown GPIOs (not confirmed switch/encoder/radio/analog-sense).
  ## Position (1-based) is encoded as the BLINK COUNT, so the user counts blinks.
  CANDIDATES = [22, 21, 7, 12, 13, 14, 15, 28, 6, 8]
  NPIX = 40                  ## chain is ~30 (3x10); extra pixels harmless
  DIM  = 0x00101010'u32      ## dim white (GG RR BB) — low current for 30 LEDs
  ON_MS   = 260'u32          ## blink on
  OFF_MS  = 360'u32          ## blink off (slightly longer so blinks separate)
  GAP_MS  = 2200'u32         ## dark gap BETWEEN candidates (groups the blinks)

proc fill(grb: uint32) =
  for i in 0 ..< NPIX:
    led_scan_put(grb)

proc drive_one(idx: int, c: int) =
  ## idx = 1-based position; blink the chain `idx` times on candidate `c`.
  printf(">>> GP%d : blink %d time(s)\n", cint(c), cint(idx))
  led_scan_use_pin(cuint(c))
  for b in 0 ..< idx:
    fill(DIM)
    sleep_ms(ON_MS)
    fill(0'u32)
    sleep_ms(OFF_MS)
  led_scan_release_pin(cuint(c))
  sleep_ms(GAP_MS)

proc main() =
  stdio_init_all()
  sleep_ms(2500)
  printf("\n=== iCap'n LED-pin probe (blink-count = position) ===\n")
  printf("Each candidate blinks the LEDs a number of times equal to its position.\n")
  printf("Count the blinks on the pin that actually lights: that count is the answer.\n")
  printf("Loops forever.\n\n")
  led_scan_init()
  var pass = 0
  while true:
    inc pass
    printf("--- pass %d ---\n", cint(pass))
    var idx = 0
    for c in CANDIDATES:
      inc idx
      drive_one(idx, c)

main()
