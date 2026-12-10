## Serial upload FSM (M1, see SYSEX-DFU-M1-SPEC.md). Host-side and byte-exact;
## Piece C drives it from the CDC port (`BEGIN <len> <crc32>`, then raw chunks) and
## calls the warm reset after `rxDone`. This module performs no reset itself.
##
## Flow: pick the inactive slot, erase it, stream chunks through a 256 B page
## buffer (flushing full pages), then on finish pad+flush the tail, read the image
## back, CRC it, and — only on a match — append a TRIAL metadata record. A CRC
## mismatch leaves the old active image and the metadata log untouched.

import std/options
import ./layout
import ./flash_region
import ./meta
import ./crc32

type
  RxStatus* = enum
    rxIdle
    rxReceiving
    rxDone
    rxError

  RxSession* = object
    target_slot*: uint8       ## slot being written (the inactive one)
    expected_len*: uint32     ## image length from BEGIN
    expected_crc*: uint32     ## whole-image CRC from BEGIN
    received*: uint32         ## bytes accepted so far (incl. the unflushed tail)
    flushed*: uint32          ## bytes already programmed into the slot
    page_buf*: seq[uint8]     ## pending bytes toward the next 256 B page
    status*: RxStatus
    err*: string

proc slot_offset(slot: uint8): uint32 =
  if slot == 0'u8: SlotAOffset else: SlotBOffset

proc rx_begin*(s: var RxSession, image_len, image_crc: uint32): bool =
  ## Reject if `image_len` exceeds a slot. Pick the inactive slot (A if no meta),
  ## erase it, and arm the FSM. Returns false (status rxError) on rejection.
  s = RxSession()   # fresh session
  if image_len > SlotLen:
    s.status = rxError
    s.err = "image too large for slot"
    return false
  let m = meta_scan()
  if m.isSome:
    s.target_slot = 1'u8 - m.get.active_slot
  else:
    s.target_slot = 0'u8    # fresh device: target A
  s.expected_len = image_len
  s.expected_crc = image_crc
  s.received = 0'u32
  s.flushed = 0'u32
  s.page_buf = @[]
  region_erase(slot_offset(s.target_slot), SlotLen)
  s.status = rxReceiving
  true

proc rx_chunk*(s: var RxSession, data: openArray[uint8]): bool =
  ## Append `data`, flushing full 256 B pages at the running offset. Rejects an
  ## overrun past `expected_len`.
  if s.status != rxReceiving:
    return false
  if uint64(s.received) + uint64(data.len) > uint64(s.expected_len):
    s.status = rxError
    s.err = "overrun past image_len"
    return false
  s.received += uint32(data.len)
  for b in data: s.page_buf.add b
  let page_len = int(PageLen)
  while s.page_buf.len >= page_len:
    region_program(slot_offset(s.target_slot) + s.flushed,
                   s.page_buf.toOpenArray(0, page_len - 1))
    s.flushed += PageLen
    s.page_buf = s.page_buf[page_len .. ^1]
  true

proc rx_finish*(s: var RxSession): RxStatus =
  ## Flush the 0xFF-padded tail, verify the whole-image CRC, and on a match append
  ## a TRIAL record (active=target, other slot carried forward). On a mismatch:
  ## rxError, no metadata change.
  if s.status != rxReceiving:
    return s.status
  # flush the final partial page, 0xFF-padded
  if s.page_buf.len > 0:
    var page = newSeq[uint8](int(PageLen))
    for i in 0 ..< int(PageLen): page[i] = 0xFF'u8
    for i in 0 ..< s.page_buf.len: page[i] = s.page_buf[i]
    region_program(slot_offset(s.target_slot) + s.flushed, page)
    s.flushed += PageLen
    s.page_buf = @[]
  # read the image back and CRC it
  var img = newSeq[uint8](int(s.expected_len))
  region_read(slot_offset(s.target_slot), img)
  if crc32(img) != s.expected_crc:
    s.status = rxError
    s.err = "whole-image CRC mismatch"
    return rxError
  # success: append a record flipping the active slot, TRIAL set
  let prev = meta_scan()
  var rec: MetaRecord
  rec.seq = (if prev.isSome: prev.get.seq else: 0'u32) + 1'u32
  rec.active_slot = s.target_slot
  rec.flags = FlagTrial
  if s.target_slot == 0'u8:
    rec.slot_a_valid = 1'u8
    rec.slot_a_len = s.expected_len
    rec.slot_a_crc = s.expected_crc
    if prev.isSome:
      rec.slot_b_valid = prev.get.slot_b_valid
      rec.slot_b_len   = prev.get.slot_b_len
      rec.slot_b_crc   = prev.get.slot_b_crc
  else:
    rec.slot_b_valid = 1'u8
    rec.slot_b_len = s.expected_len
    rec.slot_b_crc = s.expected_crc
    if prev.isSome:
      rec.slot_a_valid = prev.get.slot_a_valid
      rec.slot_a_len   = prev.get.slot_a_len
      rec.slot_a_crc   = prev.get.slot_a_crc
  meta_append(rec)
  s.status = rxDone
  rxDone
