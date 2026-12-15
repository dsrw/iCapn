## Recovery paths to the bootloader (BOOTSEL). The firmware owns its USB stack,
## so it must provide its own way back to the bootloader, or reflashing needs the
## physical BOOTSEL button.
##
## Kept apart from usb.nim on purpose: these are C symbols that TinyUSB and the
## SDK look up by name, and this module must NOT include tusb.h, whose own
## declaration of the line-coding callback (with a const struct pointer) would
## clash with the one Nim generates here. At the ABI level they're identical.

proc reset_usb_boot(gpio_mask, disable_mask: uint32) {.importc, cdecl,
  header: "pico/bootrom.h".}

proc tud_cdc_line_coding_cb(itf: uint8, coding: pointer) {.exportc, cdecl.} =
  ## 1200-baud "touch": opening the CDC port at 1200 baud reboots into BOOTSEL
  ## (the standard pico/Arduino convention). bit_rate is the struct's first
  ## field.
  if cast[ptr uint32](coding)[] == 1200:
    reset_usb_boot(0, 0)

proc watchdog_reboot(pc, sp, delay_ms: uint32) {.importc, header: "hardware/watchdog.h".}
var watchdog_ctrl {.importc: "watchdog_hw->ctrl", header: "hardware/structs/watchdog.h".}: uint32

proc isr_hardfault() {.exportc, cdecl.} =
  ## Crash safety net: a hard fault drops to BOOTSEL instead of a dead hang, so
  ## a bad build can always be recovered over USB (SPEC §12 recovery ladder).
  ## A new firmware on trial (the watchdog's on) restarts instead: the
  ## bootloader counts the failed boot, and goes back to the firmware before.
  if (watchdog_ctrl and 0x40000000'u32) != 0'u32:     # WATCHDOG_CTRL_ENABLE
    watchdog_reboot(0, 0, 0)
    while true: discard
  reset_usb_boot(0, 0)
