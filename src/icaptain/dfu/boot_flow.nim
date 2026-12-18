## What the bootloader does at each boot (SYSEX-DFU.md), over the flash seam so
## the host tests run it: read the slot record, check the slots, decide
## (`decide_boot`), write what the decision says, and say where to start and
## whether under the trial's watchdog. `src/icap_boot.nim` does the jump.
##
## - Where each slot is, the record says (format 2: `meta.nim`); a first-format
##   record has them at the fixed places. A place that isn't sane (`place_ok`),
##   or one overlapping the active slot's, isn't booted from.
## - A slot is good if the record says it's valid, its image fits its place,
##   and its vector table points into it; on a trial boot (or to fall back) its
##   CRC must match too, read from flash. A normal boot doesn't read the whole
##   slot, so it isn't slower.
## - A trial boot counts itself in the record before it starts (a power cut
##   counts as a failed boot too), and runs under the watchdog: the firmware
##   feeds it until it confirms itself (`receive.confirm`).
## - After `TRIAL_LIMIT` boots without confirming, or if the active slot is bad,
##   it goes back to the other slot, and marks the failed one invalid.
## - Nothing good (no record, a garbled one, or neither slot good): the fixed
##   places as a last resort, slot A at 0x010000 if its vectors are good, else
##   B at 0x0B0000; else the ROM's USB drive (BOOTSEL).
## - A record field it doesn't know (a later format's) is carried through the
##   records it writes, untouched.

import std/options
import ./layout
import ./flash_region
import ./meta
import ./decide
import ./crc32

type
  BootPlan* = object
    bootsel*: bool        ## nothing to start: the ROM's USB bootloader
    slot*: uint8
    at*: uint32           ## where it starts (a flash offset)
    watchdog*: bool       ## a trial boot: start under the watchdog
    wrote*: bool          ## a record was appended (tests)

proc read_u32(offset: uint32): uint32 =
  var b: array[4, uint8]
  region_read(offset, b)
  uint32(b[0]) or (uint32(b[1]) shl 8) or (uint32(b[2]) shl 16) or (uint32(b[3]) shl 24)

proc vectors_at*(at, size: uint32): bool =
  ## The image at `at` looks like one linked to run there.
  image_vectors_ok(read_u32(at), read_u32(at + 4), at, size)

proc crc_at*(at, len: uint32): uint32 =
  ## The CRC of `len` bytes of flash from `at`, a page at a time.
  var c = CRC32_INIT
  var page: array[256, uint8]
  var off = 0'u32
  while off < len:
    let n = min(PAGE_LEN, len - off)
    region_read(at + off, page.to_open_array(0, int(n) - 1))
    c = crc32_update(c, page.to_open_array(0, int(n) - 1))
    off += n
  crc32_finish(c)

proc slot_ok(rec: MetaRecord, usable: array[2, bool], slot: uint8, check_crc: bool): bool =
  let p = rec.place(slot)
  usable[slot] and rec.slot_valid(slot) and rec.slot_len(slot) > 0'u32 and
    rec.slot_len(slot) <= p.size and vectors_at(p.at, p.size) and
    (not check_crc or crc_at(p.at, rec.slot_len(slot)) == rec.slot_crc(slot))

proc last_resort(): BootPlan =
  ## The fixed places, by their vectors alone (nothing written).
  if vectors_at(SLOT_A_OFFSET, SLOTS_END - SLOT_A_OFFSET): return BootPlan(slot: 0'u8, at: SLOT_A_OFFSET)
  if vectors_at(V1_SLOT_B_OFFSET, V1_SLOT_LEN): return BootPlan(slot: 1'u8, at: V1_SLOT_B_OFFSET)
  BootPlan(bootsel: true)

proc boot_plan*(): BootPlan =
  let m = meta_scan()
  if m.is_none: return last_resort()
  let rec = m.get
  let active = rec.active_slot and 1'u8
  let trial = rec.is_trial
  let usable = usable_places(rec.places[0].at, rec.places[0].size, rec.places[1].at, rec.places[1].size, active)
  # The CRCs only when it matters: a trial, or the active slot looking bad.
  var a_ok = slot_ok(rec, usable, 0'u8, trial and active == 0'u8)
  var b_ok = slot_ok(rec, usable, 1'u8, trial and active == 1'u8)
  let active_ok = if active == 0'u8: a_ok else: b_ok
  if trial or not active_ok:                # a fallback might be needed: check it properly
    if active == 0'u8: b_ok = b_ok and slot_ok(rec, usable, 1'u8, true)
    else: a_ok = a_ok and slot_ok(rec, usable, 0'u8, true)
  let d = decide_boot(active, trial, uint32(rec.trial_boots), a_ok, b_ok)
  case d.action
  of BA_BOOTSEL:
    result = last_resort()
  of BA_BOOT_SLOT:
    result = BootPlan(slot: d.slot, at: rec.place(d.slot).at, watchdog: trial)
    if d.bump_trial:
      var next = meta_next(m)
      if next.trial_boots < 255'u8: inc next.trial_boots
      meta_append(next)
      result.wrote = true
  of BA_REVERT:
    var next = meta_next(m)
    next.active_slot = d.slot
    next.flags = next.flags and not FLAG_TRIAL
    next.trial_boots = 0'u8
    next.set_slot(1'u8 - d.slot, false)     # the one that failed isn't a fallback
    meta_append(next)
    result = BootPlan(slot: d.slot, at: rec.place(d.slot).at, wrote: true)
