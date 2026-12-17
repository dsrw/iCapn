## Receiving a new firmware into the slot not running (SYSEX-DFU.md), streamed:
## the pedal has 264 KB of RAM and the image is ~650 KB, so each chunk goes to
## flash as it comes (`sysex/receiver` keeps the order, `io_core` calls these).
##
## - `rx_begin` marks the slot it's about to overwrite invalid first, so a
##   half-written slot is never booted, then arms. Nothing is erased yet: a
##   whole slot's erase (~10 s) would hold up the answer to BEGIN.
## - `rx_chunk` erases each 4 KB sector as the data reaches it and programs
##   whole 256 B pages, keeping a running CRC. The first chunk's vector table
##   must point into the slot it's going to (an image linked for the other slot
##   would crash).
## - `rx_finish` pads and programs the tail, checks the running CRC against
##   BEGIN's, then reads the slot back from flash and checks it again, and only
##   then appends a TRIAL record making it the active slot.
##
## A session that stops part way (the cable pulled, the editor gone) leaves the
## running firmware and its record as they were, the other slot marked invalid.

import std/options
import ./layout
import ./flash_region
import ./meta
import ./crc32

type
  RxStatus* = enum
    RX_IDLE
    RX_RECEIVING
    RX_DONE
    RX_FAILED

  RxError* = enum
    RE_NONE
    RE_TOO_BIG      ## longer than a slot
    RE_TRIAL        ## the running firmware isn't confirmed yet: its fallback can't be overwritten
    RE_WRONG_SLOT   ## the image isn't linked to run from the slot it's going to
    RE_OVERRUN      ## more bytes than BEGIN said
    RE_CRC          ## what arrived doesn't match BEGIN's CRC
    RE_VERIFY       ## what's in flash doesn't (a bad write)
    RE_STATE        ## no session

  RxSession* = object
    target_slot*: uint8       ## the slot being written (not the one running)
    expected_len*: uint32
    expected_crc*: uint32
    received*: uint32         ## bytes accepted so far
    flushed*: uint32          ## bytes programmed into the slot
    erased*: uint32           ## bytes of the slot erased so far
    crc*: uint32              ## running CRC of what's been received
    page_buf: array[256, uint8]
    page_n: int
    status*: RxStatus
    err*: RxError

type
  FwSession* = RxSession
  FwError* = RxError

proc vectors_ok*(sp, reset: uint32, slot: uint8): bool =
  ## An image's first two words: an initial stack pointer in SRAM and a Thumb
  ## reset handler inside the slot it's linked for.
  let base = XIP_BASE + slot_offset(slot)
  sp > SRAM_START and sp <= SRAM_END and (sp and 3'u32) == 0'u32 and
    (reset and 1'u32) == 1'u32 and reset > base and reset < base + SLOT_LEN

proc fail(s: var RxSession, e: RxError): bool =
  s.status = RX_FAILED
  s.err = e
  false

proc rx_begin*(s: var RxSession, image_len, image_crc: uint32, running_slot: uint8): bool =
  ## Arm a session for the slot not running. False (and `err`) if refused.
  s = RxSession()
  if image_len == 0'u32 or image_len > SLOT_LEN: return s.fail(RE_TOO_BIG)
  let prev = meta_scan()
  if prev.is_some and prev.get.is_trial: return s.fail(RE_TRIAL)
  s.target_slot = 1'u8 - running_slot
  s.expected_len = image_len
  s.expected_crc = image_crc
  s.crc = CRC32_INIT
  # The slot about to be overwritten isn't a fallback any more.
  if prev.is_none or prev.get.slot_valid(s.target_slot):
    var rec = meta_next(prev)
    if prev.is_none: rec.active_slot = running_slot
    rec.set_slot(s.target_slot, false)
    meta_append(rec)
  s.status = RX_RECEIVING
  true

proc program_page(s: var RxSession) =
  let at = slot_offset(s.target_slot) + s.flushed
  while s.erased < s.flushed + PAGE_LEN:             # this page's sector, the first time it's reached
    region_erase(slot_offset(s.target_slot) + s.erased, SECTOR_LEN)
    s.erased += SECTOR_LEN
  region_program(at, s.page_buf)
  s.flushed += PAGE_LEN
  s.page_n = 0

proc rx_chunk*(s: var RxSession, data: open_array[uint8]): bool =
  ## The next bytes, in order.
  if s.status != RX_RECEIVING: return s.fail(RE_STATE)
  if uint64(s.received) + uint64(data.len) > uint64(s.expected_len): return s.fail(RE_OVERRUN)
  for b in data:
    s.page_buf[s.page_n] = b
    inc s.page_n
    if s.received < 8'u32 and s.page_n == 8 and s.flushed == 0'u32:
      template word(i: int): uint32 =
        uint32(s.page_buf[i]) or (uint32(s.page_buf[i + 1]) shl 8) or
          (uint32(s.page_buf[i + 2]) shl 16) or (uint32(s.page_buf[i + 3]) shl 24)
      if not vectors_ok(word(0), word(4), s.target_slot): return s.fail(RE_WRONG_SLOT)
    if s.page_n == int(PAGE_LEN): s.program_page()
  s.crc = crc32_update(s.crc, data)
  s.received += uint32(data.len)
  true

proc slot_crc_in_flash*(slot: uint8, len: uint32): uint32 =
  ## The CRC of a slot's first `len` bytes as flash holds them, a page at a time.
  var c = CRC32_INIT
  var page: array[256, uint8]
  var off = 0'u32
  while off < len:
    let n = min(PAGE_LEN, len - off)
    region_read(slot_offset(slot) + off, page.to_open_array(0, int(n) - 1))
    c = crc32_update(c, page.to_open_array(0, int(n) - 1))
    off += n
  crc32_finish(c)

proc rx_finish*(s: var RxSession): RxStatus =
  ## Everything's arrived: check it twice, then make it the slot to boot, on trial.
  if s.status != RX_RECEIVING: return s.status
  if s.received != s.expected_len:
    discard s.fail(RE_STATE)
    return RX_FAILED
  if crc32_finish(s.crc) != s.expected_crc:
    discard s.fail(RE_CRC)
    return RX_FAILED
  if s.page_n > 0:
    for i in s.page_n ..< int(PAGE_LEN): s.page_buf[i] = 0xFF'u8
    s.program_page()
  if slot_crc_in_flash(s.target_slot, s.expected_len) != s.expected_crc:
    discard s.fail(RE_VERIFY)
    return RX_FAILED
  var rec = meta_next(meta_scan())
  rec.active_slot = s.target_slot
  rec.flags = FLAG_TRIAL
  rec.trial_boots = 0'u8
  rec.set_slot(s.target_slot, true, s.expected_len, s.expected_crc)
  meta_append(rec)
  s.status = RX_DONE
  RX_DONE

# --- the running firmware's side of a trial ---------------------------------------

proc on_trial*(running_slot: uint8): bool =
  ## This firmware is a new one that hasn't confirmed itself yet.
  let m = meta_scan()
  m.is_some and m.get.is_trial and m.get.active_slot == running_slot

proc confirm*(running_slot: uint8): bool =
  ## This firmware works: no longer on trial (the bootloader stops counting).
  ## True if a record was written.
  let m = meta_scan()
  if m.is_none or not m.get.is_trial or m.get.active_slot != running_slot: return false
  var rec = meta_next(m)
  rec.flags = rec.flags and not FLAG_TRIAL
  rec.trial_boots = 0'u8
  meta_append(rec)
  true
