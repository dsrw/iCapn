## Config persistence: a reserved 16 KB region near the top of flash holds the
## serialized user config so it survives power cycles.
##
## Pinned to an ABSOLUTE offset, not (flash size - region): the STD10 has an
## 8 MB chip but the build compiles as PICO_BOARD=pico (declared 2 MB), so a
## size-derived offset would move if that ever changed and orphan saved config.
## 0x1FC000 = 2 MB - 16 KB: valid on the 8 MB part, far above the program image.

import ./[sdk, cores]

const
  FLASH_REGION* = 16 * 1024          ## 4 x 4 KB sectors
  FLASH_OFFSET = 0x1FC000'u32

var staging: array[FLASH_REGION, uint8]   # in BSS, not on the small MCU stack

proc flash_read*(dst: var openArray[uint8]) =
  let n = min(dst.len, FLASH_REGION)
  if n > 0: copyMem(addr dst[0], cast[pointer](XIP_BASE + FLASH_OFFSET), n)

proc flash_write*(src: openArray[uint8]) =
  ## Erase only the sectors needed and program whole pages, so a small (~3 KB)
  ## config stalls USB for about one sector erase, not the full 16 KB. Neither
  ## core may run from flash meanwhile: core0's interrupts are masked and core1
  ## is parked (a no-op until core1 exists).
  let n = min(src.len, FLASH_REGION)
  for b in staging.mitems: b = 0xFF
  if n > 0: copyMem(addr staging[0], unsafeAddr src[0], n)
  let sector = FLASH_SECTOR_SIZE
  let page = FLASH_PAGE_SIZE
  let erase = clamp((uint32(n) + sector - 1) and not (sector - 1), sector, uint32(FLASH_REGION))
  let prog = min((uint32(n) + page - 1) and not (page - 1), erase)
  lockout_start()
  let saved = save_and_disable_interrupts()
  flash_range_erase(FLASH_OFFSET, csize_t(erase))
  flash_range_program(FLASH_OFFSET, addr staging[0], csize_t(prog))
  restore_interrupts(saved)
  lockout_end()
