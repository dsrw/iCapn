## Receiving a new firmware into the slot not running (SYSEX-DFU.md), streamed:
## the pedal has 264 KB of RAM and the image is ~650 KB, so each chunk goes to
## flash as it comes (`sysex/receiver` keeps the order, `io_core` and the
## updater call these).
##
## - `rx_begin` places the slot it's about to write (where the firmware's
##   slot size puts it: `FwBegin.slot_size`), checks the place (the running
##   firmware stays whole, the saved rigs aren't there, the bootloader can boot
##   from there), and marks it invalid in a record that says the new places,
##   so a half-written slot is never booted, then arms. Nothing is erased yet:
##   a whole slot's erase (~10 s) would hold up the answer to BEGIN.
## - `rx_chunk` erases as the data reaches each erase unit: a 64 KB block
##   where one starts on a 64 KB boundary and the image's sectors cover all of
##   it (one erase of ~150 ms, against ~45 ms for each of its 16 sectors), else
##   a 4 KB sector, never past the sector the image ends in (the slot's been
##   marked invalid already: what's erased ahead of the data was lost to a
##   power cut anyway). It programs whole 256 B pages, keeping a running CRC.
##   The first page's vector table must point into the slot it's going to (an
##   image linked for another place would crash). A deflated image (`FwBegin.deflated`) comes as segments,
##   each its 2-byte length then a raw deflate stream of `segment` bytes of
##   the image (the last: what's left), inflated into flash a page at a time
##   (`inflate.nim`, its window read back from what's written) once the
##   segment's all here.
## - `rx_finish` pads and programs the tail, checks the running CRCs against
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
import ./decide
import ./boot_flow
import ../inflate

type
  RxStatus* = enum
    RX_IDLE
    RX_RECEIVING
    RX_DONE
    RX_FAILED

  RxError* = enum
    RE_NONE
    RE_TOO_BIG      ## longer than its slot
    RE_TRIAL        ## the running firmware isn't confirmed yet: its fallback can't be overwritten
    RE_WRONG_SLOT   ## the image isn't linked to run from the slot it's going to
    RE_OVERRUN      ## more bytes than BEGIN said
    RE_CRC          ## what arrived doesn't match BEGIN's CRC
    RE_VERIFY       ## what's in flash doesn't (a bad write)
    RE_STATE        ## no session
    RE_ROOM         ## the slot would reach the saved rigs: room's to be made first (ROOM)
    RE_BOOT         ## the bootloader can't boot from there (the one before this: fixed slots)
    RE_LAYOUT       ## those slots would overwrite the running firmware (the updater first)
    RE_STREAM       ## the deflated stream isn't one (or not BEGIN's segments)

  FwBegin* = object
    ## What BEGIN says of a firmware (SYSEX.md, target 6).
    length*, crc*: uint32       ## the bytes sent, and their CRC
    raw_len*, raw_crc*: uint32  ## the image's (deflated: once inflated; else as sent)
    deflated*: bool
    segment*: uint32            ## deflated: the image's bytes a segment
    slot_size*: uint32          ## the firmware's slots (0: where the pedal has them)

  RxSession* = object
    target_slot*: uint8       ## the slot being written (not the one running)
    at*, size*: uint32        ## its place
    expected_len*: uint32     ## what comes...
    expected_crc*: uint32
    raw_len*, raw_crc*: uint32 ## ...and the image it makes
    received*: uint32         ## bytes accepted so far
    flushed*: uint32          ## bytes programmed into the slot
    erased*: uint32           ## bytes of the slot erased so far (from its start)
    crc*: uint32              ## running CRC of what's been received
    image_crc: uint32         ## ...and of the image, as it's written
    page_buf: array[256, uint8]
    page_n: int
    deflated: bool
    segment: uint32
    seg: seq[uint8]           ## the segment coming in (deflated)
    seg_len: int              ## its length...
    seg_head: int             ## ...of whose 2 bytes this many are read
    z: ref Inflater
    status*: RxStatus
    err*: RxError

type
  FwSession* = RxSession
  FwError* = RxError

const
  SEGMENT_MIN* = 4096'u32
  SEGMENT_MAX* = 16384'u32    ## RAM: a segment's deflate (at worst a little more than the segment)

proc fail(s: var RxSession, e: RxError): bool =
  s.status = RX_FAILED
  s.err = e
  s.seg = @[]
  s.z = nil
  false

proc rx_begin*(s: var RxSession, b: FwBegin, running_slot: uint8, boot_version: uint8,
               updater = false): bool =
  ## Arm a session for the slot not running. False (and `err`) if refused.
  ## `boot_version`: the bootloader's (`meta.boot_version`); `updater`: the
  ## updater runs (from A, maybe on trial): BEGIN confirms it, as the record
  ## it writes clears the trial (B's old firmware isn't a fallback once it's
  ## being overwritten).
  s = RxSession()
  let raw_len = if b.deflated: b.raw_len else: b.length
  let raw_crc = if b.deflated: b.raw_crc else: b.crc
  if b.length == 0'u32 or raw_len == 0'u32: return s.fail(RE_TOO_BIG)
  if b.deflated and (b.segment < SEGMENT_MIN or b.segment > SEGMENT_MAX or b.segment mod SECTOR_LEN != 0'u32):
    return s.fail(RE_STREAM)
  if b.slot_size mod SECTOR_LEN != 0'u32 or b.slot_size > SLOTS_END: return s.fail(RE_TOO_BIG)
  let prev = meta_scan()
  let trial = prev.is_some and prev.get.is_trial
  if trial and not (updater and prev.get.active_slot == running_slot): return s.fail(RE_TRIAL)
  var rec = meta_next(prev)
  if prev.is_none: rec.active_slot = running_slot
  let target = 1'u8 - running_slot
  var places = rec.places
  if target == 0'u8:
    # A, up to B (which runs): its place is all there is below B.
    let b_at = places[1].at
    if b_at <= SLOT_A_OFFSET: return s.fail(RE_LAYOUT)
    places[0] = SlotPlace(at: SLOT_A_OFFSET, size: b_at - SLOT_A_OFFSET)
  else:
    # B, where the firmware's slot size puts it (none said: where it is), A up to it.
    let nb =
      if b.slot_size != 0'u32: SlotPlace(at: SLOT_A_OFFSET + b.slot_size, size: b.slot_size)
      elif places[1].size != 0'u32: places[1]
      else: SlotPlace(at: places[0].ends, size: places[0].size)
    if nb.size == 0'u32 or nb.at <= SLOT_A_OFFSET or nb.ends > SLOTS_END: return s.fail(RE_TOO_BIG)
    if rec.slot_len(0) > nb.at - SLOT_A_OFFSET or places[0].at != SLOT_A_OFFSET:
      return s.fail(RE_LAYOUT)               # (A runs: it stays whole where it is)
    if nb.ends > rec.store_floor and nb.ends > places[1].ends: return s.fail(RE_ROOM)
    places[1] = nb
    places[0] = SlotPlace(at: SLOT_A_OFFSET, size: nb.at - SLOT_A_OFFSET)
  if boot_version < 2'u8 and places != v1_places(): return s.fail(RE_BOOT)
  if not place_ok(places[target].at, places[target].size): return s.fail(RE_TOO_BIG)
  if raw_len > places[target].size: return s.fail(RE_TOO_BIG)
  s.target_slot = target
  s.at = places[target].at
  s.size = places[target].size
  s.expected_len = b.length
  s.expected_crc = b.crc
  s.raw_len = raw_len
  s.raw_crc = raw_crc
  s.crc = CRC32_INIT
  s.image_crc = CRC32_INIT
  s.deflated = b.deflated
  s.segment = b.segment
  if s.deflated:
    s.seg = new_seq_of_cap[uint8](int(b.segment) + 1024)
    s.z = new Inflater
  # The slot about to be overwritten isn't a fallback any more; the places
  # are the new ones from now (the floor above them: `store_floor`).
  if prev.is_none or prev.get.slot_valid(target) or prev.get.format == 1'u8 or
     prev.get.places != places or trial:
    rec.places = places
    rec.set_slot(target, false)
    if trial:                                  # (the updater, confirmed by this)
      rec.flags = rec.flags and not FLAG_TRIAL
      rec.trial_boots = 0'u8
    meta_append(rec)
  s.status = RX_RECEIVING
  true

proc rx_begin*(s: var RxSession, image_len, image_crc: uint32, running_slot: uint8): bool =
  ## An image sent as it is, into the slot not running where the pedal has it.
  s.rx_begin(FwBegin(length: image_len, crc: image_crc), running_slot, BOOT_VERSION)

proc erase_next(s: var RxSession) =
  ## The next erase unit from `erased`: the 64 KB block there if it starts on
  ## a block boundary and the image's sectors cover all of it, else the sector
  ## (the SDK's erase takes a whole aligned block as one 0xD8 block erase).
  let at = s.at + s.erased
  let ends = min(s.size, (s.raw_len + SECTOR_LEN - 1'u32) and not (SECTOR_LEN - 1'u32))  # the image's sectors
  let n = if at mod BLOCK_LEN == 0'u32 and s.erased + BLOCK_LEN <= ends: BLOCK_LEN else: SECTOR_LEN
  region_erase(at, n)
  s.erased += n

proc write_page(s: var RxSession, page: open_array[uint8]): bool =
  ## The image's next page (256 bytes), at `flushed`: its block or sector
  ## erased the first time it's reached; the first page's vectors checked first.
  if s.flushed == 0'u32:
    template word(i: int): uint32 =
      uint32(page[i]) or (uint32(page[i + 1]) shl 8) or (uint32(page[i + 2]) shl 16) or (uint32(page[i + 3]) shl 24)
    if not image_vectors_ok(word(0), word(4), s.at, s.size): return s.fail(RE_WRONG_SLOT)
  if s.flushed + PAGE_LEN > s.size: return s.fail(RE_TOO_BIG)
  while s.erased < s.flushed + PAGE_LEN: s.erase_next()  # this page's, the first time it's reached
  region_program(s.at + s.flushed, page)
  let n = int(min(PAGE_LEN, s.raw_len - min(s.raw_len, s.flushed)))
  if n > 0: s.image_crc = crc32_update(s.image_crc, page.to_open_array(0, n - 1))
  s.flushed += PAGE_LEN
  true

proc rx_sink(ctx: pointer, at: int, page: open_array[uint8]): bool {.nimcall.} =
  let s = cast[ptr RxSession](ctx)
  s[].write_page(page)

proc inflate_segment(s: var RxSession): bool =
  ## A whole segment's here: inflated into the slot.
  let n = min(s.segment, s.raw_len - min(s.raw_len, s.flushed))
  if n == 0'u32 or s.seg.len == 0: return s.fail(RE_STREAM)
  let z = s.z
  z[].reset()
  z[].add_in(s.seg[0].addr, s.seg.len)
  z[].add_out(region_ptr(s.at + s.flushed), int(n))
  z[].sink = rx_sink
  z[].sink_ctx = s.addr
  let r = z[].inflate()
  if s.status == RX_FAILED: return false                     # (the sink refused it)
  if r != IS_DONE or z[].total != int(n): return s.fail(RE_STREAM)
  s.seg.set_len(0)
  s.seg_len = 0
  s.seg_head = 0
  true

proc rx_chunk*(s: var RxSession, data: open_array[uint8]): bool =
  ## The next bytes, in order.
  if s.status != RX_RECEIVING: return s.fail(RE_STATE)
  if uint64(s.received) + uint64(data.len) > uint64(s.expected_len): return s.fail(RE_OVERRUN)
  s.crc = crc32_update(s.crc, data)
  s.received += uint32(data.len)
  if s.deflated:
    for b in data:
      if s.seg_head < 2:                           # a segment's length, low byte first
        if s.seg_head == 0: s.seg_len = int(b) else: s.seg_len = s.seg_len or (int(b) shl 8)
        inc s.seg_head
        if s.seg_head == 2 and (s.seg_len == 0 or s.seg_len > s.seg.capacity): return s.fail(RE_STREAM)
      else:
        s.seg.add b
        if s.seg.len == s.seg_len and not s.inflate_segment(): return false
  else:
    for b in data:
      s.page_buf[s.page_n] = b
      inc s.page_n
      if s.page_n == int(PAGE_LEN):
        s.page_n = 0
        if not s.write_page(s.page_buf): return false
  true

proc slot_crc_in_flash*(s: RxSession): uint32 =
  ## The CRC of the image as flash holds it.
  crc_at(s.at, s.raw_len)

proc rx_finish*(s: var RxSession): RxStatus =
  ## Everything's arrived: check it twice, then make it the slot to boot, on trial.
  if s.status != RX_RECEIVING: return s.status
  if s.received != s.expected_len:
    discard s.fail(RE_STATE)
    return RX_FAILED
  if crc32_finish(s.crc) != s.expected_crc:
    discard s.fail(RE_CRC)
    return RX_FAILED
  if s.deflated:
    if s.seg_head != 0 or s.flushed < s.raw_len:   # (a segment short, or not all of them)
      discard s.fail(RE_STREAM)
      return RX_FAILED
  elif s.page_n > 0:
    for i in s.page_n ..< int(PAGE_LEN): s.page_buf[i] = 0xFF'u8
    s.page_n = 0
    if not s.write_page(s.page_buf): return RX_FAILED
  if crc32_finish(s.image_crc) != s.raw_crc:
    discard s.fail(RE_CRC)
    return RX_FAILED
  if crc_at(s.at, s.raw_len) != s.raw_crc:
    discard s.fail(RE_VERIFY)
    return RX_FAILED
  var rec = meta_next(meta_scan())
  rec.active_slot = s.target_slot
  rec.flags = FLAG_TRIAL
  rec.trial_boots = 0'u8
  rec.set_slot(s.target_slot, true, s.raw_len, s.raw_crc)
  meta_append(rec)
  s.seg = @[]
  s.z = nil
  s.status = RX_DONE
  RX_DONE

# --- the running firmware's side of a trial ---------------------------------------

proc on_trial*(running_slot: uint8): bool =
  ## This firmware is a new one that hasn't confirmed itself yet.
  let m = meta_scan()
  m.is_some and m.get.is_trial and m.get.active_slot == running_slot

proc confirm*(running_slot: uint8): bool =
  ## This firmware works: no longer on trial (the bootloader stops counting).
  ## If its slots are below the saved rigs' floor (they shrank), the same
  ## record lowers it to just above them (`meta.lowered`). True if a record
  ## was written.
  let m = meta_scan()
  if m.is_none or not m.get.is_trial or m.get.active_slot != running_slot: return false
  var rec = meta_next(m)
  rec.flags = rec.flags and not FLAG_TRIAL
  rec.trial_boots = 0'u8
  if m.get.format != 1'u8: discard rec.lowered
  meta_append(rec)
  true
