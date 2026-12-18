## How much flash the pedal has, and so where its saved rigs may go
## (`rig_store`): the board says what it expects (`Board.flash_size`: the
## STD10's chip is 8 MB), and at boot the pedal asks the chip (its JEDEC ID,
## command 0x9F: maker, type, capacity, the capacity 2^byte 3) and takes the
## smaller. A chip that doesn't answer, or answers something not sensible
## (outside 2 to 16 MB), counts as 2 MB, what every pedal has.
##
## This is what keeps a write inside the chip: past its real end, a write
## wraps round onto the bootloader. So everything past 2 MB is used only
## when both the board and the chip say it's there, and the HAL refuses an
## erase or program outside `rig_areas` (`in_rig_areas`).

import ./dfu/layout

type
  FlashArea* = object
    ## A run of the saved rigs' 4 KB sectors (flash offsets).
    at*, len*: uint32

proc jedec_size*(id: open_array[uint8]): uint32 =
  ## What a JEDEC ID (maker, type, capacity) says the chip holds, if it's
  ## sensible: 2 MB to 16 MB, a maker that isn't nothing. 0: not sensible.
  if id.len < 3: return 0
  if id[0] == 0x00 or id[0] == 0xFF: return 0
  let c = int(id[2])
  if c < 21 or c > 24: return 0
  1'u32 shl c

proc flash_size*(id: open_array[uint8], board: uint32): uint32 =
  ## The flash the pedal uses: the smaller of what the chip says (`id`, its
  ## JEDEC ID) and what the board expects (0: 2 MB); 2 MB when the chip's
  ## answer isn't sensible.
  let chip = jedec_size(id)
  if chip == 0: return FLASH_MIN
  let b = if board < FLASH_MIN: FLASH_MIN elif board > FLASH_MAX: FLASH_MAX else: board
  min(chip, b)

proc rig_areas*(size: uint32, floor = RIGS_OFFSET): seq[FlashArea] =
  ## Where saved rigs may go on a pedal with `size` bytes of flash (0: none):
  ## the region below the kept state from `floor` (the slot record's: above
  ## the firmware's slots, `meta.store_floor`), and past 2 MB everything to the end.
  if size < FLASH_MIN: return
  let f = min(max(floor, RIGS_OFFSET), LIVE_OFFSET)
  if f < LIVE_OFFSET: result.add FlashArea(at: f, len: LIVE_OFFSET - f)
  if size > FLASH_MIN: result.add FlashArea(at: FLASH_MIN, len: size - FLASH_MIN)

proc in_rig_areas*(offset, len, size: uint32): bool =
  ## [offset, offset + len) lies inside one of `rig_areas(size)` at the lowest
  ## floor (the HAL's guard: the store keeps above its own floor).
  if size < FLASH_MIN or len == 0 or offset + len < offset: return false
  (offset >= RIGS_OFFSET and offset + len <= RIGS_OFFSET + RIGS_LEN) or
    (offset >= FLASH_MIN and offset + len <= min(size, FLASH_MAX))
