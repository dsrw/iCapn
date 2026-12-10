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

proc isr_hardfault() {.exportc, cdecl.} =
  ## Crash safety net: a hard fault drops to BOOTSEL instead of a dead hang, so
  ## a bad build can always be recovered over USB (SPEC §12 recovery ladder).
  reset_usb_boot(0, 0)
