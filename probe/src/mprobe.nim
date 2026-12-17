## iCap'n MATRIX pin-probe — ACTIVE discovery of matrix / driven-common switches.
##
## The passive probe (probe.nim) only reads; it is blind to switches that are not
## wired switch-to-ground (a key matrix, where a switch bridges two GPIOs, or a
## common rail the real firmware drives low). This probe finds those: it drives
## each GPIO LOW one at a time and reads all the others, so
##   * a switch-to-ground reads LOW in every drive phase   -> "GROUND: GPx"
##   * a matrix switch (bridges GPa-GPb) reads LOW only when its partner is driven
##                                                          -> "MATRIX: GPa <-> GPb"
##
## Safety: only ONE pin is ever an output at a time; every other pin is an input
## with a pull-up, so there is never RP2040-vs-RP2040 contention. Nothing else is
## driving these pins in this firmware (display and radio are left idle). Each
## drive is a brief LOW pulse. ADC pins GP26/27/28 are never driven (out of range).
##
## Clean-room: built only from the SPEC + our own code; no OEM source consulted.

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
proc gpio_pull_up(gpio: cuint) {.importc, cdecl, header: "hardware/gpio.h".}
proc gpio_put(gpio: cuint, value: bool) {.importc, cdecl, header: "hardware/gpio.h".}
proc gpio_get(gpio: cuint): bool {.importc, cdecl, header: "hardware/gpio.h".}

const
  LO = 0
  HI = 22
  N = HI - LO + 1          ## 23 scan pins: GP0..GP22
  SETTLE_US = 1500'u64     ## LONG settle: kills the pull-up slow-rise artifact
                           ## (released pins have ~50us RC tails; 1.5ms = 30x margin)
  SCAN_SLEEP_MS = 12'u32   ## pause between full scans
  GROUND_THRESH = N - 3    ## LOW in nearly every drive phase => switch-to-ground
  HEARTBEAT = 120          ## "still running" line cadence (full scans)

proc idle_pin(p: int) =
  ## Return a pin to the safe idle state: input with pull-up.
  gpio_set_dir(cuint(p), false)
  gpio_pull_up(cuint(p))

proc main() =
  stdio_init_all()
  sleep_ms(2500) # let the host enumerate the CDC port

  printf("\n=== iCap'n MATRIX pin-probe ===\n")
  printf("Drives each GP0..GP22 low in turn (one at a time) and reads the rest.\n")
  printf("Switch-to-ground -> GROUND: GPx.  Matrix switch -> MATRIX: GPa <-> GPb.\n")
  printf("Press each footswitch ONE AT A TIME, hold ~1s. Known 7 = GROUND; the\n")
  printf("3 missing ones should appear as MATRIX pairs.\n\n")

  for p in LO .. HI:
    gpio_init(cuint(p))
    idle_pin(p)
  sleep_ms(5)

  # mask[ri] = bitmask over drive pins di that pulled read pin ri LOW this scan.
  # Raw & bidirectional, so diode'd matrix switches (one-way) are NOT hidden.
  var prev_mask: array[N, uint32]
  for i in 0 ..< N: prev_mask[i] = 0

  printf("--- scanning (raw connectivity) ---\n")
  var tick = 0
  while true:
    # One full matrix scan: low[di][ri] = read pin ri was LOW while drive pin di driven.
    var mask: array[N, uint32]
    for ri in 0 ..< N: mask[ri] = 0
    for di in 0 ..< N:
      let d = LO + di
      gpio_set_dir(cuint(d), true)   # output
      gpio_put(cuint(d), false)      # drive LOW
      sleep_us(SETTLE_US)
      for ri in 0 ..< N:
        if ri == di: continue
        if not gpio_get(cuint(LO + ri)):
          mask[ri] = mask[ri] or (1'u32 shl di)
      idle_pin(d)                    # restore to input + pull-up
      sleep_us(SETTLE_US)            # let it rise before next phase

    # Reprint the whole active connectivity map whenever it changes.
    var changed = false
    for ri in 0 ..< N:
      if mask[ri] != prev_mask[ri]: changed = true
    if changed:
      var any_hot = false
      printf("--- CONN ---\n")
      for ri in 0 ..< N:
        if mask[ri] == 0: continue
        any_hot = true
        var cnt = 0
        for di in 0 ..< N:
          if (mask[ri] and (1'u32 shl di)) != 0: inc cnt
        if cnt >= GROUND_THRESH:
          printf("GP%d <- GROUND (low in %d phases)\n", cint(LO + ri), cint(cnt))
        else:
          printf("GP%d <- driven by:", cint(LO + ri))
          for di in 0 ..< N:
            if (mask[ri] and (1'u32 shl di)) != 0:
              printf(" GP%d", cint(LO + di))
          printf("\n")
      if not any_hot:
        printf("(all clear)\n")
      for ri in 0 ..< N: prev_mask[ri] = mask[ri]

    if tick mod HEARTBEAT == 0 and tick > 0:
      printf("[matrix probe running]\n")
    inc tick
    sleep_ms(SCAN_SLEEP_MS)

main()
