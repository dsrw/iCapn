## iCap'n self-recovery harness — proves custom firmware can ALWAYS return to
## BOOTSEL on its own, so on-device experiments are safe to flash unattended.
##
## Mechanism:
##   * HardFault handler -> reset_usb_boot(0,0)                 (any crash -> BOOTSEL)
##   * hardware watchdog re-runs the program on a hang; an ARM-token stored in a
##     watchdog scratch register (survives the reset) tells the re-run "I hung,
##     go to BOOTSEL". The token is set ONLY just before the risky section and
##     cleared on clean completion, so a normal picotool reboot (which itself
##     resets via the watchdog) does NOT trigger a false bail.
##
## HARNESS_MODE (NIM_EXTRA="-d:HARNESS_MODE=N"):
##   0 = OK   : init, print, voluntarily return to BOOTSEL after 2s (no token)
##   1 = CRASH: set token, HardFault; expect handler -> BOOTSEL
##   2 = HANG : arm 4s watchdog, set token, infinite loop; expect reset -> re-run
##              -> token seen -> BOOTSEL
##
## Clean-room: no OEM/MAX source consulted.

{.emit: """/*INCLUDESECTION*/
#include "pico/stdlib.h"
#include "pico/bootrom.h"
#include "hardware/watchdog.h"
#include "hardware/structs/watchdog.h"
#include <stdio.h>

static inline unsigned icap_tok_get(void){ return watchdog_hw->scratch[0]; }
static inline void     icap_tok_set(unsigned v){ watchdog_hw->scratch[0] = v; }

/* Override the SDK's weak HardFault vector: any fault -> clear token -> BOOTSEL. */
void isr_hardfault(void){ watchdog_hw->scratch[0] = 0; reset_usb_boot(0, 0); }
""".}

proc stdio_init_all() {.importc, cdecl, header: "pico/stdlib.h".}
proc sleep_ms(ms: uint32) {.importc, cdecl, header: "pico/stdlib.h".}
proc printf(fmt: cstring) {.importc, varargs, cdecl, header: "<stdio.h>".}
proc reset_usb_boot(a: uint32, b: uint32) {.importc, cdecl, header: "pico/bootrom.h".}
proc watchdog_enable(delay_ms: uint32, pause_on_debug: bool) {.importc, cdecl,
  header: "hardware/watchdog.h".}
proc icap_tok_get(): uint32 {.importc, nodecl.}
proc icap_tok_set(v: uint32) {.importc, nodecl.}

const
  HARNESS_MODE {.intdefine.} = 0
  ARM_TOKEN = 0xB0073E1'u32

proc main() =
  # FIRST thing, before any SDK state is touched: if we rebooted with the risky
  # section still armed (a hang watchdog-reset re-ran us, or a crash reset), the
  # token survives in watchdog scratch -> bail straight to BOOTSEL.
  if icap_tok_get() == ARM_TOKEN:
    icap_tok_set(0)
    reset_usb_boot(0, 0)

  stdio_init_all()
  sleep_ms(2500)  # allow USB-CDC to enumerate so messages are visible
  printf("\n=== iCap'n recovery harness (mode %d) ===\n", cint(HARNESS_MODE))

  when HARNESS_MODE == 1:
    printf("CRASH TEST: forcing a HardFault; expect handler -> BOOTSEL...\n")
    sleep_ms(300)
    icap_tok_set(ARM_TOKEN)
    {.emit: "((void(*)(void))0x1)();".}   # call through a bad pointer -> HardFault
  elif HARNESS_MODE == 2:
    printf("HANG TEST: arming 4s watchdog + token, then infinite loop;\n")
    printf("expect watchdog reset ~4s -> re-run sees token -> BOOTSEL...\n")
    sleep_ms(300)
    watchdog_enable(4000, true)
    icap_tok_set(ARM_TOKEN)
    {.emit: "while(1){ __asm volatile(\"nop\"); }".}
  else:
    printf("OK: clean init, no token set. Returning to BOOTSEL in 2s.\n")
    sleep_ms(2000)
    reset_usb_boot(0, 0)

main()
