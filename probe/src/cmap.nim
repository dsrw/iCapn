## iCap'n LED chain-map probe — walks a single lit pixel down the WS2812 chain on
## GP7 so the user can trace the physical routing: how many pixels total, how many
## per switch, and the order (which pixel index = which physical switch).
##
## Pixel 0 is RED (orientation marker); every other walked pixel is WHITE. The walk
## runs past the real pixel count (up to SCAN-1) so the dot VANISHES past the end —
## the vanish point reveals the total count. Loops forever.
##
## Reuses the WS2812 PIO driver (led_scan) on the confirmed LED pin GP7. Read-only
## elsewhere; recoverable via `picotool reboot -f -u`. Clean-room.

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

const
  LEDPIN = 7                 ## CONFIRMED WS2812 data pin
  SCAN   = 40                ## walk past the expected ~30 to find the real count
  WHITE  = 0x00404040'u32    ## medium white (single pixel => low current)
  RED    = 0x0000A000'u32    ## red marker for pixel 0 (GG RR BB)
  DOT_MS = 550'u32

proc frame(lit_idx: int, color: uint32) =
  ## Push a full SCAN-length frame with only `litIdx` lit (litIdx<0 => all off).
  for j in 0 ..< SCAN:
    led_scan_put(if j == lit_idx: color else: 0'u32)

proc main() =
  stdio_init_all()
  sleep_ms(2500)
  printf("\n=== iCap'n LED chain-map probe ===\n")
  printf("A single dot walks the chain: pixel 0 = RED, the rest WHITE.\n")
  printf("Trace its physical path: which switch, how many dots per switch, and\n")
  printf("where it vanishes (= total pixel count). Loops forever.\n\n")
  led_scan_init()
  led_scan_use_pin(cuint(LEDPIN))
  var loop = 0
  while true:
    inc loop
    printf("--- loop %d ---\n", cint(loop))
    for i in 0 ..< SCAN:
      printf("pixel %d%s\n", cint(i), (if i == 0: "  (RED marker)".cstring else: "".cstring))
      frame(i, if i == 0: RED else: WHITE)
      sleep_ms(DOT_MS)
    frame(-1, 0'u32)          # all-off gap before the red marker restarts
    sleep_ms(900'u32)

main()
