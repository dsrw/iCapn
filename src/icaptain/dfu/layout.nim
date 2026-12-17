## The flash map for firmware updates (SYSEX-DFU.md). Offsets from the start of
## flash (XIP 0x10000000), all inside the first 2 MB: the build declares a 2 MB
## part (`PICO_BOARD=pico`), and a write past what the chip really has would wrap
## round onto the bootloader.
##
##   0x000000  boot2 + the bootloader (64 KB, never updated over SysEx)
##   0x010000  slot A (960 KB)
##   0x100000  slot B (960 KB)
##   0x1F0000  the slot record (4 KB: a log of 256 B records)
##   0x1F7000  the simulator's mark; 0x1F8000 rules; 0x1FC000 config (hal/pico/flash.nim)
##
## Each slot holds the app linked to run from there (build_pico.sh links it
## twice), so a slot is never moved, only written.

const
  XIP_BASE*       = 0x10000000'u32
  BOOT_REGION_LEN* = 0x010000'u32  ## boot2 + bootloader
  SLOT_A_OFFSET*  = 0x010000'u32
  SLOT_B_OFFSET*  = 0x100000'u32
  SLOT_LEN*       = 0x0F0000'u32   ## 960 KB a slot (the app is ~650 KB)
  META_OFFSET*    = 0x1F0000'u32
  META_LEN*       = 0x001000'u32   ## one 4 KB sector
  RECORD_LEN*     = 0x100'u32      ## 256 B = one flash page
  RECORDS_PER_META* = META_LEN div RECORD_LEN ## 16
  TRIAL_LIMIT*    = 3'u32          ## boots a new firmware gets to confirm itself before it's reverted
  TRIAL_WATCHDOG_MS* = 8000'u32    ## a trial boot's watchdog (the RP2040's longest is ~8.3 s)

  SECTOR_LEN*     = 0x1000'u32     ## 4 KB erase granularity
  PAGE_LEN*       = 0x100'u32      ## 256 B program granularity (== RECORD_LEN)

  SRAM_START* = 0x20000000'u32
  SRAM_END*  = 0x20042000'u32

proc slot_offset*(slot: uint8): uint32 =
  if slot == 0'u8: SLOT_A_OFFSET else: SLOT_B_OFFSET
