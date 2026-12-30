## The slot record (SYSEX-DFU.md): which slot runs, whether it's on trial, and
## what each slot holds, where.
##
## Flash bits only clear on program; erase is per-sector. So the 4 KB metadata
## sector is a LOG of fixed 256 B records: `meta_scan` returns the present record
## with the highest `seq`, `meta_append` programs the next free page and only
## erases the whole sector when it fills (carrying the record forward to page 0).
## A half-written/garbage page simply fails its CRC and is ignored.
##
## Binary layout (little-endian). The first 40 bytes are the first format's
## (protocol 14 and before), which the bootloader before reads, so a record
## of this format means the same to it while the slots are where it has them:
##   0  u32 magic        = 0x49434644 ('ICFD')
##   4  u32 seq          monotonic; highest valid record wins
##   8  u8  active_slot  0 = A, 1 = B
##   9  u8  flags        bit0 = TRIAL (active slot is an unconfirmed new image)
##   10 u8  slot_a_valid 0/1
##   11 u8  slot_b_valid 0/1
##   12 u32 slot_a_len   the image's bytes
##   16 u32 slot_a_crc
##   20 u32 slot_b_len
##   24 u32 slot_b_crc
##   28 u8  trial_boots  boots of a trial image so far (the bootloader counts them;
##                       here, not in the watchdog's scratch, so a power cut counts too)
##   29 u8  format       0xFF: the first (what the reserved byte always was), 2: this
##   30 6B  reserved (0xFF...)
##   36 u32 record_crc   CRC-32/ISO-HDLC over bytes [0,36)
## Then, in format 2 and any later one (a later format only adds fields at its
## end, never moves these, and the bootloader carries what it doesn't know
## through the records it writes):
##   40 u8  ext_len      the extension's bytes from 40 to its CRC (24 in format 2)
##   41 3B  reserved (0xFF)
##   44 u32 a_at         slot A's start (a flash offset; always 0x010000 so far)...
##   48 u32 a_size       ...and size: what the slot may hold (its image `slot_a_len`)
##   52 u32 b_at         slot B's
##   56 u32 b_size       (0: not placed yet: flashed by hand, nothing in B)
##   60 u32 floor        the lowest flash the saved rigs may use (`rig_store`): raised to
##                       make room for bigger slots (SYSEX-DFU.md, "Growing the slots"),
##                       lowered to just above smaller ones ("Shrinking the slots")
##   64 ..  a later format's fields (kept as they are)
##   40 + ext_len: u32   the extension's CRC-32, over [40, 40 + ext_len)
## A record whose extension doesn't check (a page torn as it was written) is
## no record: the one before it counts. In the first format the slots are at
## their fixed places (`V1_*`) and the floor just above them (V1_RIGS_OFFSET).

import std/options
import ./layout
import ./flash_region
import ./crc32

const
  META_MAGIC*  = 0x49434644'u32   ## 'ICFD'
  FLAG_TRIAL*  = 0x01'u8          ## flags bit0
  CRC_COVERS   = 36               ## record_crc covers bytes [0,36)
  FORMAT*      = 2'u8             ## the record's format, as written here
  EXT_AT       = 40
  EXT_V2       = 24               ## format 2's extension (40 .. 63)
  EXT_MAX      = int(RECORD_LEN) - EXT_AT - 4
  TAIL_MAX*    = EXT_MAX - EXT_V2 ## a later format's fields, carried
  BOOT_TAG*    = "ICAPBOOT"       ## the bootloader's tag, its version after it (csource/icap_boot.c)

type
  SlotPlace* = object
    ## Where a slot is: its start (a flash offset) and size. Size 0: not placed.
    at*, size*: uint32

  MetaRecord* = object
    ## The meaningful members of a record. `magic` is a constant and the CRCs
    ## are derived, so neither is carried as a field — `meta_encode` fills them and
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
    format*: uint8                  ## 1: the first (written so only by tests); else FORMAT or later
    places*: array[2, SlotPlace]    ## A's and B's (the first format's: the fixed places)
    floor*: uint32                  ## the saved rigs' lowest (the first format's: V1_RIGS_OFFSET)
    tail_len*: uint8                ## a later format's fields...
    tail*: array[TAIL_MAX, uint8]   ## ...as they were

proc v1_places*(): array[2, SlotPlace] =
  ## Where the first format (and the bootloader before) has the slots.
  [SlotPlace(at: SLOT_A_OFFSET, size: V1_SLOT_LEN), SlotPlace(at: V1_SLOT_B_OFFSET, size: V1_SLOT_LEN)]

proc ends*(p: SlotPlace): uint32 = p.at + p.size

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
  ## page left 0xFF, and the CRCs filled. Format 1: the first format alone.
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
  let v1 = rec.format == 1'u8
  if not v1: result[29] = max(rec.format, FORMAT)
  # bytes 30..35 (reserved) stay 0xFF, inside the CRC region
  put_u32(result, CRC_COVERS, crc32(result.to_open_array(0, CRC_COVERS - 1)))
  if v1: return
  let ext = EXT_V2 + min(int(rec.tail_len), TAIL_MAX)
  result[EXT_AT] = uint8(ext)
  put_u32(result, 44, rec.places[0].at)
  put_u32(result, 48, rec.places[0].size)
  put_u32(result, 52, rec.places[1].at)
  put_u32(result, 56, rec.places[1].size)
  put_u32(result, 60, rec.floor)
  for k in 0 ..< ext - EXT_V2: result[EXT_AT + EXT_V2 + k] = rec.tail[k]
  put_u32(result, EXT_AT + ext, crc32(result.to_open_array(EXT_AT, EXT_AT + ext - 1)))

proc meta_decode*(page: open_array[uint8]): Option[MetaRecord] =
  ## None if the page is absent (wrong magic) or a CRC fails.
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
  if page[29] == 0xFF'u8:                       # the first format: the fixed places
    rec.format = 1'u8
    rec.places = v1_places()
    rec.floor = V1_RIGS_OFFSET
    return some(rec)
  let ext = int(page[EXT_AT])
  if page[29] < FORMAT or ext < EXT_V2 or ext > EXT_MAX: return none(MetaRecord)
  if get_u32(page, EXT_AT + ext) != crc32(page.to_open_array(EXT_AT, EXT_AT + ext - 1)):
    return none(MetaRecord)                     # (torn as it was written: the one before counts)
  rec.format = page[29]
  rec.places[0] = SlotPlace(at: get_u32(page, 44), size: get_u32(page, 48))
  rec.places[1] = SlotPlace(at: get_u32(page, 52), size: get_u32(page, 56))
  rec.floor = get_u32(page, 60)
  rec.tail_len = uint8(ext - EXT_V2)
  for k in 0 ..< ext - EXT_V2: rec.tail[k] = page[EXT_AT + EXT_V2 + k]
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
    if result.format == 1'u8: result.format = FORMAT   # (written in this format from now on)
  else:
    result.seq = 1'u32
    result.format = FORMAT
    result.places = v1_places()                       # (no record: where they've always been)
    result.floor = V1_RIGS_OFFSET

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

proc place*(rec: MetaRecord, slot: uint8): SlotPlace = rec.places[slot and 1'u8]

proc floor_fits*(rec: MetaRecord): uint32 =
  ## The lowest the saved rigs' floor can be with the slots where the record
  ## has them: just above the higher, never below RIGS_OFFSET.
  result = RIGS_OFFSET
  for p in rec.places:
    if p.size > 0'u32 and p.ends > result and p.ends <= SLOTS_END: result = p.ends

proc store_floor*(rec: MetaRecord): uint32 =
  ## The lowest flash the saved rigs may use: the record's floor, never below
  ## RIGS_OFFSET nor inside a placed slot.
  max(rec.floor, rec.floor_fits)

proc store_floor*(): uint32 =
  ## ...as the newest record has it (none, a blank flash: RIGS_OFFSET).
  let m = meta_scan()
  if m.is_some: m.get.store_floor else: RIGS_OFFSET

proc lowered*(rec: var MetaRecord): bool =
  ## The floor down to just above the slots, if they've shrunk below it
  ## (SYSEX-DFU.md, "Shrinking the slots"), so the saved rigs use what they
  ## freed. Never in a record of the first format (its slots are fixed), nor on
  ## trial: the firmware it would fall back to may be one whose saved rigs
  ## never go below where they were, which would write its slot over the rigs
  ## below. True if it changed.
  if rec.format == 1'u8 or rec.is_trial or rec.floor <= rec.floor_fits: return false
  rec.floor = rec.floor_fits
  true


proc raise_floor*(to: uint32): bool =
  ## The saved rigs keep above `to` from now (`rig_store.make_room` moved them
  ## first). True if a record was written.
  let m = meta_scan()
  let now = if m.is_some: m.get.floor else: RIGS_OFFSET
  if to <= now and m.is_some and m.get.format != 1'u8: return false
  var rec = meta_next(m)
  rec.floor = max(to, now)
  meta_append(rec)
  true

proc boot_version*(): uint8 =
  ## The bootloader's version, from its tag ("ICAPBOOT", then the version) in
  ## the boot region: 1 if it has none (the bootloader before, which has the
  ## slots fixed), 0 if nothing's there at all.
  var buf: array[256, uint8]
  var any = false
  var at = 0'u32
  while at < BOOT_REGION_LEN:
    region_read(at, buf)
    for i in countup(0, buf.len - 12, 4):
      if buf[i] != 0xFF'u8: any = true
      var hit = true
      for k in 0 ..< 8:
        if buf[i + k] != uint8(ord(BOOT_TAG[k])): hit = false; break
      if hit and buf[i + 8] >= 2'u8 and buf[i + 8] != 0xFF'u8: return buf[i + 8]
    at += 248'u32          # (overlapping, so a tag across two reads is found)
  if any: 1'u8 else: 0'u8
