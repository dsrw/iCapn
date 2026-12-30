## The flash map (SYSEX-DFU.md, "The flash map"). Offsets from the start of
## flash (XIP 0x10000000), all inside the first 2 MB: a pedal's chip may be no
## bigger, and a write past what the chip really has would wrap round onto the
## bootloader.
##
##   0x000000  boot2 + the bootloader (64 KB, never updated over SysEx)
##   0x010000  slot A (SLOT_LEN: this build's, 576 KB)
##   0x0A0000  slot B (at A + SLOT_LEN, for this build)
##   0x130000  saved rigs, from the slot record's floor (`rig_store.nim`)
##   0x1F2000  the kept state (16 KB: two halves of a log, `live_store.nim`)
##   0x1F6000  the slot record (4 KB: a log of 256 B records)
##   0x1F7000  the simulator's mark
##   0x1F8000  the rules program (16 KB)
##   0x1FC000  the config (16 KB)
##
## Past 2 MB, on a chip that has more (the board says what it expects; the
## pedal reads the chip's own size at boot and takes the smaller: `flash_chip`),
## everything from 0x200000 to the chip's end is saved rigs' sectors too. The
## rig store fills from the top down, so its free space gathers just above
## slot B.
##
## Where the slots are is the slot record's to say (`meta.nim`, record format
## 2: each slot's start and size, and the floor below which the saved rigs
## don't go): the bootloader boots from there, so a firmware that needs
## bigger slots moves them with an ordinary update (SYSEX-DFU.md, "Growing
## the slots"), and once a smaller firmware's confirmed with both slots below
## the floor, it lowers the floor to just above them ("Shrinking the slots").
## Each image is linked to run from its slot (build_pico.sh links
## the app twice: A at 0x010000, B at 0x010000 + SLOT_LEN), so a slot is never
## moved, only written somewhere else. A record of the first format (protocol
## 14 and before, the bootloader before) has the slots at the fixed places
## below (`V1_*`, 640 KB each, the rigs from 0x150000), which is also where the
## bootloader looks last of all.
##
## The flash's first layout (protocol 10 and before) had 960 KB slots (B at
## 0x100000) and the slot record at 0x1F0000; its firmware is target 4, never
## taken here.

const
  ICAP_SLOT_KB {.intdefine: "icap_slot_kb".} = 576
    ## THE build setting: a slot's size, in KB, for this build (a multiple of
    ## 4). The firmware's slots are where this says: A at 0x010000, B right
    ## after; a bigger one moves them on the next update (SYSEX-DFU.md).
    ## build_pico.sh reads it from here (ICAP_SLOT_KB=... overrides it).

const
  FLASH_LAYOUT*   = 2'u8           ## this map (INFO's firmware flags, bit 4)
  BOOT_VERSION*   = 2'u8
    ## The bootloader's version (its tag, "ICAPBOOT": `meta.boot_version`).
    ## 1: the one before (fixed slots); 2: the slots where the record says.
  XIP_BASE*       = 0x10000000'u32
  BOOT_REGION_LEN* = 0x010000'u32  ## boot2 + bootloader
  SLOT_A_OFFSET*  = 0x010000'u32   ## slot A, always
  SLOT_LEN*       = uint32(ICAP_SLOT_KB) * 1024  ## this build's slots (the link fails past it)
  SLOT_B_OFFSET*  = SLOT_A_OFFSET + SLOT_LEN     ## this build's slot B
  V1_SLOT_B_OFFSET* = 0x0B0000'u32 ## where the first record format has slot B...
  V1_SLOT_LEN*    = 0x0A0000'u32   ## ...and each slot's size (640 KB)
  V1_RIGS_OFFSET* = 0x150000'u32 ## ...and where the saved rigs start then (the first format's floor)
  RIGS_OFFSET*    = 0x130000'u32
    ## The lowest the saved rigs' sectors ever start (`rig_store.nim`; the record's
    ## floor says where they do): just above two slots of 576 KB, the default
    ## build's. Not this build's: a firmware with bigger slots still sees (and
    ## makes room by moving) any rig a smaller one saved down here.
  RIGS_LEN*       = 0x0C2000'u32   ## ...194 sectors, up to the kept state
  LIVE_OFFSET*    = 0x1F2000'u32   ## what the pedal keeps of each rig's state (`live_store.nim`)
  LIVE_LEN*       = 0x004000'u32   ## two halves of 8 KB, each two sectors
  SLOTS_END*      = LIVE_OFFSET    ## a slot ends here at the latest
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
  REGION_HEAD*    = 12             ## each region's header: magic, length, FNV-1a (hal/pico/flash.nim)
  PROGRAM_MAX*    = RULES_REGION - REGION_HEAD
    ## The most program a pedal stores, and so takes over SysEx, keeps in a saved
    ## rig or lets the editor send (`rules/upload`); every engine holds to it.
  CONFIG_MAX*     = CONFIG_REGION - REGION_HEAD   ## ...and the most config blob
  RECORD_LEN*     = 0x100'u32      ## 256 B = one flash page
  RECORDS_PER_META* = META_LEN div RECORD_LEN ## 16
  TRIAL_LIMIT*    = 3'u32          ## boots a new firmware gets to confirm itself before it's reverted
  TRIAL_WATCHDOG_MS* = 8000'u32    ## a trial boot's watchdog (the RP2040's longest is ~8.3 s)
  UPDATER_MAX*    = 160 * 1024     ## the updater's most (build_pico.sh fails past it): far below any slot

  SECTOR_LEN*     = 0x1000'u32     ## 4 KB erase granularity
  BLOCK_LEN*      = 0x10000'u32    ## 64 KB: one block erase (0xD8) for an aligned span this long
  PAGE_LEN*       = 0x100'u32      ## 256 B program granularity (== RECORD_LEN)

  FLASH_MIN*      = 0x200000'u32   ## 2 MB: what every pedal has, and all this map uses
  FLASH_MAX*      = 0x1000000'u32  ## 16 MB: the most an RP2040 addresses (XIP)

  SRAM_START* = 0x20000000'u32
  SRAM_END*  = 0x20042000'u32

static:
  # Everything in its place, sector-aligned, in order, inside 2 MB.
  do_assert SLOT_A_OFFSET == BOOT_REGION_LEN and SLOT_LEN mod SECTOR_LEN == 0'u32
  do_assert SLOT_LEN >= uint32(UPDATER_MAX) and SLOT_B_OFFSET + SLOT_LEN <= SLOTS_END
  do_assert V1_SLOT_B_OFFSET == SLOT_A_OFFSET + V1_SLOT_LEN and V1_RIGS_OFFSET == V1_SLOT_B_OFFSET + V1_SLOT_LEN
  do_assert RIGS_OFFSET <= V1_RIGS_OFFSET and SLOT_A_OFFSET + 2 * uint32(UPDATER_MAX) <= RIGS_OFFSET
  do_assert RIGS_OFFSET + RIGS_LEN == LIVE_OFFSET and LIVE_OFFSET + LIVE_LEN <= META_OFFSET
  do_assert META_OFFSET + META_LEN <= SIM_MARK_OFFSET
  do_assert SIM_MARK_OFFSET + SECTOR_LEN <= RULES_OFFSET
  do_assert RULES_OFFSET + uint32(RULES_REGION) <= CONFIG_OFFSET
  do_assert CONFIG_OFFSET + uint32(CONFIG_REGION) <= FLASH_MIN
  for o in [SLOT_A_OFFSET, SLOT_B_OFFSET, SLOT_LEN, RIGS_OFFSET, RIGS_LEN, LIVE_OFFSET, LIVE_LEN, META_OFFSET,
            SIM_MARK_OFFSET, RULES_OFFSET, CONFIG_OFFSET]:
    do_assert o mod SECTOR_LEN == 0'u32

proc slot_offset*(slot: uint8): uint32 =
  ## Where this build's layout has the slot (the record says where a pedal's are: `meta.place`).
  if slot == 0'u8: SLOT_A_OFFSET else: SLOT_B_OFFSET
