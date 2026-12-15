## Real flash (included by `flash_region.nim` on `-d:pico` builds): reads
## through XIP, erase and program through the SDK, with interrupts off and, in
## the app, core1 parked (it mustn't run from flash meanwhile:
## `hal/pico/cores.lockout_start`). The bootloader (`-d:icap_boot`) runs on
## core0 alone.

proc sdk_flash_range_erase(offs: uint32, count: csize_t) {.
  importc: "flash_range_erase", header: "hardware/flash.h".}
proc sdk_flash_range_program(offs: uint32, data: ptr uint8, count: csize_t) {.
  importc: "flash_range_program", header: "hardware/flash.h".}
proc sdk_save_and_disable_interrupts(): uint32 {.
  importc: "save_and_disable_interrupts", header: "hardware/sync.h".}
proc sdk_restore_interrupts(status: uint32) {.
  importc: "restore_interrupts", header: "hardware/sync.h".}

when not defined(icap_boot):
  import ../hal/pico/cores

template quiet(body: untyped) =
  when not defined(icap_boot): lockout_start()
  let saved = sdk_save_and_disable_interrupts()
  body
  sdk_restore_interrupts(saved)
  when not defined(icap_boot): lockout_end()

proc region_erase*(offset, len: uint32) =
  ## Erase [offset, offset+len): 4 KB-aligned.
  doAssert offset mod SectorLen == 0'u32 and len mod SectorLen == 0'u32
  doAssert offset >= BootRegionLen        # never the bootloader
  quiet: sdk_flash_range_erase(offset, csize_t(len))

proc region_program*(offset: uint32, src: openArray[uint8]) =
  ## Program whole 256 B pages at `offset`.
  doAssert offset mod PageLen == 0'u32 and src.len mod int(PageLen) == 0
  doAssert offset >= BootRegionLen
  if src.len == 0: return
  quiet: sdk_flash_range_program(offset, unsafe_addr src[0], csize_t(src.len))

proc region_read*(offset: uint32, dst: var openArray[uint8]) =
  if dst.len > 0: copyMem(addr dst[0], cast[pointer](XipBase + offset), dst.len)
