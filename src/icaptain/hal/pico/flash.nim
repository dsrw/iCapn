## Config persistence: a reserved 16 KB region near the top of flash holds the
## serialized user config so it survives power cycles.
##
## Pinned to an ABSOLUTE offset, not (flash size - region): the STD10 has an
## 8 MB chip but the build compiles as PICO_BOARD=pico (declared 2 MB), so a
## size-derived offset would move if that ever changed and orphan saved config.
## 0x1FC000 = 2 MB - 16 KB, the rules program just below it (`dfu/layout.nim`).

import ./[sdk, cores]
from ../../dfu/layout import CONFIG_REGION, CONFIG_OFFSET, RULES_REGION, RULES_OFFSET,
  SIM_MARK_OFFSET

const
  FLASH_REGION* = CONFIG_REGION      ## 4 x 4 KB sectors
  FLASH_OFFSET = CONFIG_OFFSET       ## (dfu/layout.nim has the whole map)

var staging: array[FLASH_REGION, uint8]   # in BSS, not on the small MCU stack

proc flash_read*(dst: var open_array[uint8]) =
  let n = min(dst.len, FLASH_REGION)
  if n > 0: copy_mem(addr dst[0], cast[pointer](XIP_BASE + FLASH_OFFSET), n)

proc flash_ptr*(offset: uint32): ptr UncheckedArray[uint8] =
  ## Memory-mapped (XIP) view of flash at `offset`: read in place, no copy.
  cast[ptr UncheckedArray[uint8]](XIP_BASE + offset)

proc config_ptr*(): ptr UncheckedArray[uint8] = flash_ptr(FLASH_OFFSET)
  ## The config region, in place.

proc staged*(): ptr UncheckedArray[uint8] = cast[ptr UncheckedArray[uint8]](addr staging[0])
  ## The buffer a region is programmed from (`config_write_staged`, `rules_write_staged`):
  ## a config or a program is put straight in it, not into a copy on the heap first.

proc stage*(): ptr UncheckedArray[uint8] =
  ## The same, emptied (erased flash's 0xFF).
  for b in staging.mitems: b = 0xFF
  staged()

proc in_simulator*(): bool =
  ## Running in the simulator (its flash carries the tag), not on a device.
  let p = flash_ptr(SIM_MARK_OFFSET)
  for i, c in "ICAPSIM1":
    if p[i] != uint8(ord(c)): return false
  true

proc flash_write_at(offset: uint32, region: int, src: open_array[uint8])
proc program_staged(offset: uint32, region: int, n: int)

proc flash_write*(src: open_array[uint8]) =
  ## The config region.
  flash_write_at(FLASH_OFFSET, FLASH_REGION, src)

proc rules_write*(src: open_array[uint8]) =
  ## The rules region.
  flash_write_at(RULES_OFFSET, RULES_REGION, src)

proc rules_staging*(): ptr UncheckedArray[uint8] =
  ## Where a program is made before `rules_write_staged` keeps it: the staging
  ## area, past the region's 12-byte header.
  cast[ptr UncheckedArray[uint8]](addr staging[12])

proc rules_write_staged*(head: array[12, uint8], n: int) =
  ## The rules region: `head`, then the `n` bytes made at `rules_staging`.
  for k in 0 ..< 12: staging[k] = head[k]
  for k in 12 + n ..< FLASH_REGION: staging[k] = 0xFF
  program_staged(RULES_OFFSET, RULES_REGION, 12 + n)

proc flash_write_framed*(head: open_array[uint8], body: string) =
  ## The config region: `head`, then `body`, gathered straight into `staging`.
  ## (Not into a copy on the heap first: in the middle of an upload, a whole
  ## config's worth more is more than the heap can be counted on to have.)
  for b in staging.mitems: b = 0xFF
  let h = min(head.len, FLASH_REGION)
  if h > 0: copy_mem(addr staging[0], unsafe_addr head[0], h)
  let n = min(body.len, FLASH_REGION - h)
  if n > 0: copy_mem(addr staging[h], unsafe_addr body[0], n)
  program_staged(FLASH_OFFSET, FLASH_REGION, h + n)

proc config_write_staged*(n: int) =
  ## The config region, from the first `n` bytes staged (`stage`).
  program_staged(FLASH_OFFSET, FLASH_REGION, min(n, FLASH_REGION))

proc rules_write_staged*(n: int) =
  ## The rules region, the same.
  program_staged(RULES_OFFSET, RULES_REGION, min(n, RULES_REGION))

proc flash_write_at(offset: uint32, region: int, src: open_array[uint8]) =
  let n = min(src.len, region)
  for b in staging.mitems: b = 0xFF
  if n > 0: copy_mem(addr staging[0], unsafe_addr src[0], n)
  program_staged(offset, region, n)

proc program_staged(offset: uint32, region: int, n: int) =
  ## Erase only the sectors needed and program whole pages, so a small (~3 KB)
  ## config stalls USB for about one sector erase, not the full 16 KB. Neither
  ## core may run from flash meanwhile: core0's interrupts are masked and core1
  ## is parked (a no-op until core1 exists).
  let sector = FLASH_SECTOR_SIZE
  let page = FLASH_PAGE_SIZE
  let erase = clamp((uint32(n) + sector - 1) and not (sector - 1), sector, uint32(region))
  let prog = min((uint32(n) + page - 1) and not (page - 1), erase)
  lockout_start()
  let saved = save_and_disable_interrupts()
  flash_range_erase(offset, csize_t(erase))
  flash_range_program(offset, addr staging[0], csize_t(prog))
  restore_interrupts(saved)
  lockout_end()
