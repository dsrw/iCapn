## iCap'n COLUMN pin-probe — resolves the switch matrix columns.
##
## The matrix run found 7 row pins (GP1,9,10,11,18,19,20) and two ALWAYS-LOW pins
## GP6 & GP8 (the columns), but it held BOTH columns low at once, so a 2nd switch on
## the same row (different column) was invisible. This probe drives the two columns
## INDEPENDENTLY (one LOW, the other HIGH) so each column's switches are separable.
##
## SAFETY: at startup it tests whether each column can be driven HIGH (2 mA drive) and
## actually reads high. If a column is a hard ground it will NOT read high and the probe
## then refuses to drive it high (avoids fighting a short). Only one column is ever driven
## LOW at a time; rows are inputs with pull-ups. Clean-room; no OEM source consulted.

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
proc gpio_disable_pulls(gpio: cuint) {.importc, cdecl, header: "hardware/gpio.h".}
proc gpio_put(gpio: cuint, value: bool) {.importc, cdecl, header: "hardware/gpio.h".}
proc gpio_get(gpio: cuint): bool {.importc, cdecl, header: "hardware/gpio.h".}
proc gpio_set_drive_strength(gpio: cuint, ds: cuint) {.importc, cdecl, header: "hardware/gpio.h".}

const
  DRIVE_2MA = 0'u32           ## GPIO_DRIVE_STRENGTH_2MA
  COLS = [6, 8]               ## always-low pins = suspected matrix columns
  ROW_LO = 0
  ROW_HI = 22
  SETTLE_US = 1500'u64
  HEARTBEAT = 60

proc is_col(p: int): bool =
  for c in COLS:
    if c == p: return true
  false

proc idle_row(p: int) =
  gpio_set_dir(cuint(p), false)
  gpio_pull_up(cuint(p))

proc main() =
  stdio_init_all()
  sleep_ms(2500)

  printf("\n=== iCap'n COLUMN pin-probe ===\n")
  printf("Resolving matrix columns GP6 / GP8 by driving them independently.\n\n")

  for p in ROW_LO .. ROW_HI:
    gpio_init(cuint(p))
    idle_row(p)
  sleep_ms(5)

  # --- startup safety self-test: can each column be driven HIGH? ---
  var can_drive: array[2, bool]
  printf("--- column self-test ---\n")
  for i in 0 ..< COLS.len:
    let c = COLS[i]
    idle_row(c)
    sleep_us(SETTLE_US)
    let idle = gpio_get(cuint(c))                      # expected LOW
    gpio_set_dir(cuint(c), true)
    gpio_set_drive_strength(cuint(c), DRIVE_2MA)
    gpio_put(cuint(c), true)                           # try to drive HIGH (2 mA)
    sleep_us(SETTLE_US)
    let hi = gpio_get(cuint(c))
    gpio_set_dir(cuint(c), false); idle_row(c)         # back to safe input
    can_drive[i] = hi
    printf("GP%d: idle=%s, driven-high reads %s -> %s\n",
           cint(c),
           (if idle: "HIGH".cstring else: "LOW".cstring),
           (if hi: "HIGH".cstring else: "LOW".cstring),
           (if hi: "PULLDOWN col, safe to separate".cstring
            else: "stays LOW (hard-GND?) -> will NOT drive high".cstring))
  printf("--- ready: press one footswitch at a time ---\n")

  var prev_a, prev_b: uint32
  var tick = 0
  while true:
    # Scan each column as the active-LOW one, the other driven HIGH (if safe).
    var hit: array[2, uint32]   # bitmask of rows pulled low per active column
    for i in 0 ..< COLS.len:
      let active = COLS[i]
      # set the active column LOW
      gpio_set_dir(cuint(active), true)
      gpio_set_drive_strength(cuint(active), DRIVE_2MA)
      gpio_put(cuint(active), false)
      # the other columns: drive HIGH if safe, else leave as input (can't separate)
      for j in 0 ..< COLS.len:
        if j == i: continue
        if can_drive[j]:
          gpio_set_dir(cuint(COLS[j]), true)
          gpio_set_drive_strength(cuint(COLS[j]), DRIVE_2MA)
          gpio_put(cuint(COLS[j]), true)
        else:
          idle_row(COLS[j])
      sleep_us(SETTLE_US)
      # read rows (every non-column pin)
      var m: uint32 = 0
      for p in ROW_LO .. ROW_HI:
        if is_col(p): continue
        if not gpio_get(cuint(p)):
          m = m or (1'u32 shl p)
      hit[i] = m
      # restore
      for j in 0 ..< COLS.len:
        idle_row(COLS[j])
      sleep_us(SETTLE_US)

    if hit[0] != prev_a or hit[1] != prev_b:
      printf("--- COLS ---\n")
      for i in 0 ..< COLS.len:
        printf("COL GP%d low pulls rows:", cint(COLS[i]))
        var any = false
        for p in ROW_LO .. ROW_HI:
          if (hit[i] and (1'u32 shl p)) != 0:
            printf(" GP%d", cint(p)); any = true
        if not any: printf(" (none)")
        printf("\n")
      prev_a = hit[0]; prev_b = hit[1]

    if tick mod HEARTBEAT == 0 and tick > 0:
      printf("[column probe] GP6 drivable-high=%d  GP8 drivable-high=%d\n",
             cint(if can_drive[0]: 1 else: 0), cint(if can_drive[1]: 1 else: 0))
    inc tick
    sleep_ms(10)

main()
