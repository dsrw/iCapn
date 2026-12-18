## The flash map (SYSEX-DFU.md, "The flash map"). Offsets from the start of
## flash (XIP 0x10000000), all inside the first 2 MB: the build declares a 2 MB
## part (`PICO_BOARD=pico`), a pedal's chip may be no bigger, and a write past
## what the chip really has would wrap round onto the bootloader.
##
##   0x000000  boot2 + the bootloader (64 KB, never updated over SysEx)
##   0x010000  slot A (640 KB)
##   0x0B0000  slot B (640 KB)
##   0x150000  saved rigs (18 of 36 KB: `rig_store.nim`)
##   0x1F2000  the kept state (16 KB: two halves of a log, `live_store.nim`)
##   0x1F6000  the slot record (4 KB: a log of 256 B records)
##   0x1F7000  the simulator's mark
##   0x1F8000  the rules program (16 KB)
##   0x1FC000  the config (16 KB)
##
## Each slot holds the app linked to run from there (build_pico.sh links it
## twice), so a slot is never moved, only written. This is the flash's second
## layout (`FLASH_LAYOUT`): the first had 960 KB slots (B at 0x100000) and the
## slot record at 0x1F0000, and no saved rigs. A firmware for one can't go
## into a pedal laid out the other way over SysEx (it would land in the wrong
## place): it's target 6 now, not 4, and INFO says the layout (SYSEX.md); a
## pedal on the first one is updated by hand, once.

const
  FLASH_LAYOUT*   = 2'u8           ## this map (INFO's firmware flags, bit 4)
  XIP_BASE*       = 0x10000000'u32
  BOOT_REGION_LEN* = 0x010000'u32  ## boot2 + bootloader
  SLOT_A_OFFSET*  = 0x010000'u32
  SLOT_B_OFFSET*  = 0x0B0000'u32
  SLOT_LEN*       = 0x0A0000'u32   ## 640 KB a slot (the app is ~505 KB; the link fails past it)
  RIGS_OFFSET*    = 0x150000'u32   ## the saved rigs (`rig_store.nim`)
  RIG_SLOT_LEN*   = 0x009000'u32   ## 36 KB each: a page of header, then a config and a program
                                   ## of up to 16 KB each (their regions' most, less their headers)
  RIG_SLOTS*      = 18
  RIGS_LEN*       = RIG_SLOT_LEN * uint32(RIG_SLOTS)
  LIVE_OFFSET*    = 0x1F2000'u32   ## what the pedal keeps of each rig's state (`live_store.nim`)
  LIVE_LEN*       = 0x004000'u32   ## two halves of 8 KB, each two sectors
  META_OFFSET*    = 0x1F6000'u32
  META_LEN*       = 0x001000'u32   ## one 4 KB sector
  SIM_MARK_OFFSET* = 0x1F7000'u32
    ## The simulator tags its flash here ("ICAPSIM1", sim/pedal-core.mjs) so the
    ## firmware knows it's emulated, whether or not core1 is emulated too.
    ## Nothing on a device writes this sector.
  RULES_OFFSET*   = 0x1F8000'u32   ## the rules program (hal/pico/flash.nim)
  RULES_REGION*   = 16 * 1024
  CONFIG_OFFSET*  = 0x1FC000'u32   ## the config (hal/pico/flash.nim)
  CONFIG_REGION*  = 16 * 1024
  RECORD_LEN*     = 0x100'u32      ## 256 B = one flash page
  RECORDS_PER_META* = META_LEN div RECORD_LEN ## 16
  TRIAL_LIMIT*    = 3'u32          ## boots a new firmware gets to confirm itself before it's reverted
  TRIAL_WATCHDOG_MS* = 8000'u32    ## a trial boot's watchdog (the RP2040's longest is ~8.3 s)

  SECTOR_LEN*     = 0x1000'u32     ## 4 KB erase granularity
  PAGE_LEN*       = 0x100'u32      ## 256 B program granularity (== RECORD_LEN)

  SRAM_START* = 0x20000000'u32
  SRAM_END*  = 0x20042000'u32

static:
  # Everything in its place, sector-aligned, in order, inside 2 MB.
  do_assert SLOT_A_OFFSET == BOOT_REGION_LEN and SLOT_B_OFFSET == SLOT_A_OFFSET + SLOT_LEN
  do_assert RIGS_OFFSET == SLOT_B_OFFSET + SLOT_LEN
  do_assert RIGS_OFFSET + RIGS_LEN <= LIVE_OFFSET and LIVE_OFFSET + LIVE_LEN <= META_OFFSET
  do_assert META_OFFSET + META_LEN <= SIM_MARK_OFFSET
  do_assert SIM_MARK_OFFSET + SECTOR_LEN <= RULES_OFFSET
  do_assert RULES_OFFSET + uint32(RULES_REGION) <= CONFIG_OFFSET
  do_assert CONFIG_OFFSET + uint32(CONFIG_REGION) <= 0x200000'u32
  for o in [SLOT_A_OFFSET, SLOT_B_OFFSET, SLOT_LEN, RIGS_OFFSET, RIG_SLOT_LEN, LIVE_OFFSET, LIVE_LEN, META_OFFSET,
            SIM_MARK_OFFSET, RULES_OFFSET, CONFIG_OFFSET]:
    do_assert o mod SECTOR_LEN == 0'u32
  # A saved rig holds the most the pedal holds: a page of header, the config's
  # length (4 bytes), the config and the program, each its region less a header.
  do_assert PAGE_LEN + 4 + 2 * uint32(CONFIG_REGION - 12) <= RIG_SLOT_LEN

proc slot_offset*(slot: uint8): uint32 =
  if slot == 0'u8: SLOT_A_OFFSET else: SLOT_B_OFFSET
