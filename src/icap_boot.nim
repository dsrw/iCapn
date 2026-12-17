## The bootloader (SYSEX-DFU.md): at the start of flash behind boot2, never
## updated over SysEx. It reads the slot record, decides which slot to start
## (`dfu/boot_flow`), and jumps to it, under the watchdog if it's a new
## firmware on trial. Built by build_pico.sh (-d:pico -d:icap_boot) into the
## first 64 KB.

import icaptain/dfu/[boot_flow, layout]

proc icap_boot_jump(base: uint32) {.importc, header: "icap_boot.h".}
proc watchdog_enable(delay_ms: uint32, pause_on_debug: bool) {.importc, header: "hardware/watchdog.h".}
proc reset_usb_boot(gpio_mask, disable_mask: uint32) {.importc, header: "pico/bootrom.h".}

let plan = boot_plan()
if plan.bootsel:
  reset_usb_boot(0, 0)          # nothing to start: the ROM's USB drive, to flash by hand
if plan.watchdog:
  watchdog_enable(TRIAL_WATCHDOG_MS, true)
icap_boot_jump(XIP_BASE + slot_offset(plan.slot))
