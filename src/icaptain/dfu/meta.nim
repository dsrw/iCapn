## The slot record (SYSEX-DFU.md): which slot runs, whether it's on trial, and
## what each slot holds.
##
## Flash bits only clear on program; erase is per-sector. So the 4 KB metadata
## sector is a LOG of fixed 256 B records: `meta_scan` returns the present record
## with the highest `seq`, `meta_append` programs the next free page and only
## erases the whole sector when it fills (carrying the record forward to page 0).
## A half-written/garbage page simply fails its CRC and is ignored.
##
## Binary layout (little-endian), 40 bytes used inside a 256 B page:
##   0  u32 magic        = 0x49434644 ('ICFD')
##   4  u32 seq          monotonic; highest valid record wins
##   8  u8  active_slot  0 = A, 1 = B
##   9  u8  flags        bit0 = TRIAL (active slot is an unconfirmed new image)
##   10 u8  slot_a_valid 0/1
##   11 u8  slot_b_valid 0/1
##   12 u32 slot_a_len
##   16 u32 slot_a_crc
##   20 u32 slot_b_len
##   24 u32 slot_b_crc
##   28 u8  trial_boots  boots of a trial image so far (the bootloader counts them;
##                       here, not in the watchdog's scratch, so a power cut counts too)
##   29 7B  reserved (0xFF...)
##   36 u32 record_crc   CRC-32/ISO-HDLC over bytes [0,36)

import std/options
import ./layout
import ./flash_region
import ./crc32

const
  META_MAGIC*  = 0x49434644'u32   ## 'ICFD'
  FLAG_TRIAL*  = 0x01'u8          ## flags bit0
  CRC_COVERS   = 36               ## record_crc covers bytes [0,36)

type
  MetaRecord* = object
    ## The meaningful members of a record. `magic` is a constant and `record_crc`
    ## is derived, so neither is carried as a field — `meta_encode` fills them and
    ## `meta_decode` verifies them.
    seq*: uint32
    active_slot*: uint8
    flags*: uint8
    slot_a_valid*: uint8
    slot_b_valid*: uint8
    slot_a_len*: uint32
    slot_a_crc*: uint32
    slot_b_len*: uint32
    slot_b_crc*: uint32
    trial_boots*: uint8

proc is_trial*(rec: MetaRecord): bool =
  (rec.flags and FLAG_TRIAL) != 0'u8

# --- little-endian field access (int offsets on an openArray) ----------------

proc get_u32(buf: open_array[uint8], off: int): uint32 =
  uint32(buf[off]) or
  (uint32(buf[off + 1]) shl 8) or
  (uint32(buf[off + 2]) shl 16) or
  (uint32(buf[off + 3]) shl 24)

proc put_u32(buf: var open_array[uint8], off: int, v: uint32) =
  buf[off]     = uint8(v and 0xFF'u32)
  buf[off + 1] = uint8((v shr 8) and 0xFF'u32)
  buf[off + 2] = uint8((v shr 16) and 0xFF'u32)
  buf[off + 3] = uint8((v shr 24) and 0xFF'u32)

# --- encode / decode ---------------------------------------------------------

proc meta_encode*(rec: MetaRecord): array[256, uint8] =
  ## (Return type is `array[256, uint8]`; 256 == `RECORD_LEN`. A plain int literal
  ## is used rather than the uint32 `RECORD_LEN` so the array is int-indexed.)
  ## Encode `rec` into a 256 B page: fields packed little-endian, the rest of the
  ## page (and the 8 reserved bytes) left 0xFF, and `record_crc` filled.
  for i in 0 ..< result.len: result[i] = 0xFF'u8
  put_u32(result, 0, META_MAGIC)
  put_u32(result, 4, rec.seq)
  result[8]  = rec.active_slot
  result[9]  = rec.flags
  result[10] = rec.slot_a_valid
  result[11] = rec.slot_b_valid
  put_u32(result, 12, rec.slot_a_len)
  put_u32(result, 16, rec.slot_a_crc)
  put_u32(result, 20, rec.slot_b_len)
  put_u32(result, 24, rec.slot_b_crc)
  result[28] = rec.trial_boots
  # bytes 29..35 (reserved) stay 0xFF, inside the CRC region
  put_u32(result, CRC_COVERS, crc32(result.to_open_array(0, CRC_COVERS - 1)))

proc meta_decode*(page: open_array[uint8]): Option[MetaRecord] =
  ## None if the page is absent (wrong magic) or its CRC fails.
  if page.len < int(RECORD_LEN): return none(MetaRecord)
  if get_u32(page, 0) != META_MAGIC: return none(MetaRecord)
  if get_u32(page, CRC_COVERS) != crc32(page.to_open_array(0, CRC_COVERS - 1)):
    return none(MetaRecord)
  var rec: MetaRecord
  rec.seq          = get_u32(page, 4)
  rec.active_slot  = page[8]
  rec.flags        = page[9]
  rec.slot_a_valid = page[10]
  rec.slot_b_valid = page[11]
  rec.slot_a_len   = get_u32(page, 12)
  rec.slot_a_crc   = get_u32(page, 16)
  rec.slot_b_len   = get_u32(page, 20)
  rec.slot_b_crc   = get_u32(page, 24)
  rec.trial_boots  = page[28]
  some(rec)

# --- log scan / append (over the flash_region seam) --------------------------

proc page_is_free(bytes: open_array[uint8]): bool =
  ## A page is free (programmable) only if fully erased.
  for b in bytes:
    if b != 0xFF'u8: return false
  true

proc meta_scan*(): Option[MetaRecord] =
  ## Return the present record (magic + CRC good) with the highest `seq`, or None
  ## on a fresh/blank sector.
  result = none(MetaRecord)
  var best_seq: uint32 = 0'u32
  var page: array[256, uint8]
  for idx in 0 ..< int(RECORDS_PER_META):
    region_read(META_OFFSET + uint32(idx) * RECORD_LEN, page)
    let rec = meta_decode(page)
    if rec.is_some:
      if result.is_none or rec.get.seq >= best_seq:
        result = rec
        best_seq = rec.get.seq

proc meta_append*(rec: MetaRecord) =
  ## Program `rec` (its `seq` already set by the caller to prev+1) into the next
  ## free page. If the sector is full, erase it and write `rec` at page 0.
  let page = meta_encode(rec)
  var buf: array[256, uint8]
  for idx in 0 ..< int(RECORDS_PER_META):
    region_read(META_OFFSET + uint32(idx) * RECORD_LEN, buf)
    if page_is_free(buf):
      region_program(META_OFFSET + uint32(idx) * RECORD_LEN, page)
      return
  # sector full: erase and carry the record forward to page 0
  region_erase(META_OFFSET, META_LEN)
  region_program(META_OFFSET, page)

proc meta_next*(prev: Option[MetaRecord]): MetaRecord =
  ## The record that follows `prev` (its seq + 1, the rest as it was): change
  ## what's changing, then `meta_append` it.
  if prev.is_some:
    result = prev.get
    result.seq = prev.get.seq + 1'u32
  else:
    result.seq = 1'u32

proc slot_valid*(rec: MetaRecord, slot: uint8): bool =
  (if slot == 0'u8: rec.slot_a_valid else: rec.slot_b_valid) == 1'u8

proc slot_len*(rec: MetaRecord, slot: uint8): uint32 =
  if slot == 0'u8: rec.slot_a_len else: rec.slot_b_len

proc slot_crc*(rec: MetaRecord, slot: uint8): uint32 =
  if slot == 0'u8: rec.slot_a_crc else: rec.slot_b_crc

proc set_slot*(rec: var MetaRecord, slot: uint8, valid: bool, len = 0'u32, crc = 0'u32) =
  if slot == 0'u8:
    rec.slot_a_valid = uint8(ord(valid)); rec.slot_a_len = len; rec.slot_a_crc = crc
  else:
    rec.slot_b_valid = uint8(ord(valid)); rec.slot_b_len = len; rec.slot_b_crc = crc
