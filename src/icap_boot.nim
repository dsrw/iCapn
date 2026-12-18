## The bootloader (SYSEX-DFU.md): at the start of flash behind boot2, never
## updated over SysEx. It reads the slot record, decides which slot to start
## and where it is (`dfu/boot_flow`: the record says, format 2), and jumps to
## it, under the watchdog if it's a new firmware on trial. Built by
## build_pico.sh (-d:pico -d:icap_boot) into the first 64 KB. Its tag
## ("ICAPBOOT" and BOOT_VERSION, csource/icap_boot.c) tells the firmware it
## can move the slots (`meta.boot_version`).

import icaptain/dfu/[boot_flow, layout]

static: do_assert BOOT_VERSION == 2'u8   # (csource/icap_boot.c's tag says the same)

proc icap_boot_jump(base: uint32) {.importc, header: "icap_boot.h".}
proc watchdog_enable(delay_ms: uint32, pause_on_debug: bool) {.importc, header: "hardware/watchdog.h".}
proc reset_usb_boot(gpio_mask, disable_mask: uint32) {.importc, header: "pico/bootrom.h".}

let plan = boot_plan()
if plan.bootsel:
  reset_usb_boot(0, 0)          # nothing to start: the ROM's USB drive, to flash by hand
if plan.watchdog:
  watchdog_enable(TRIAL_WATCHDOG_MS, true)
icap_boot_jump(XIP_BASE + plan.at)
