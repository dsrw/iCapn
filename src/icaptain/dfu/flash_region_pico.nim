## Real flash (included by `flash_region.nim` on `-d:pico` builds): reads
## through XIP, erase and program through the SDK, with interrupts off and, in
## the app, core1 parked (it mustn't run from flash meanwhile:
## `hal/pico/cores.lockout_start`). The bootloader (`-d:icap_boot`) and the
## updater (`-d:icap_updater`) run on core0 alone.

proc sdk_flash_range_erase(offs: uint32, count: csize_t) {.
  importc: "flash_range_erase", header: "hardware/flash.h".}
proc sdk_flash_range_program(offs: uint32, data: ptr uint8, count: csize_t) {.
  importc: "flash_range_program", header: "hardware/flash.h".}
proc sdk_save_and_disable_interrupts(): uint32 {.
  importc: "save_and_disable_interrupts", header: "hardware/sync.h".}
proc sdk_restore_interrupts(status: uint32) {.
  importc: "restore_interrupts", header: "hardware/sync.h".}

const ONE_CORE = defined(icap_boot) or defined(icap_updater)

when not ONE_CORE:
  import ../hal/pico/cores

template quiet(body: untyped) =
  when not ONE_CORE: lockout_start()
  let saved = sdk_save_and_disable_interrupts()
  body
  sdk_restore_interrupts(saved)
  when not ONE_CORE: lockout_end()

proc region_erase*(offset, len: uint32) =
  ## Erase [offset, offset+len): 4 KB-aligned.
  do_assert offset mod SECTOR_LEN == 0'u32 and len mod SECTOR_LEN == 0'u32
  do_assert offset >= BOOT_REGION_LEN     # never the bootloader
  quiet: sdk_flash_range_erase(offset, csize_t(len))

proc region_program*(offset: uint32, src: open_array[uint8]) =
  ## Program whole 256 B pages at `offset`.
  do_assert offset mod PAGE_LEN == 0'u32 and src.len mod int(PAGE_LEN) == 0
  do_assert offset >= BOOT_REGION_LEN
  if src.len == 0: return
  quiet: sdk_flash_range_program(offset, unsafe_addr src[0], csize_t(src.len))

proc region_read*(offset: uint32, dst: var open_array[uint8]) =
  if dst.len > 0: copy_mem(addr dst[0], cast[pointer](XIP_BASE + offset), dst.len)

proc region_ptr*(offset: uint32): pointer =
  ## Flash at `offset`, read in place (XIP: after an erase or program the SDK
  ## has flushed its cache).
  cast[pointer](XIP_BASE + offset)
