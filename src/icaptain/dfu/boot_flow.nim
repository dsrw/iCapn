## What the bootloader does at each boot (SYSEX-DFU.md), over the flash seam so
## the host tests run it: read the slot record, check the slots, decide
## (`decide_boot`), write what the decision says, and say which slot to start
## and whether under the trial's watchdog. `dfu/boot.nim` does the jump.
##
## - A slot is good if the record says it's valid and its vector table points
##   into it; on a trial boot (or to fall back) its CRC must match too, read
##   from flash. A normal boot doesn't read the whole slot, so it isn't slower.
## - A trial boot counts itself in the record before it starts (a power cut
##   counts as a failed boot too), and runs under the watchdog: the firmware
##   feeds it until it confirms itself (`receive.confirm`).
## - After `TRIAL_LIMIT` boots without confirming, or if the active slot is bad,
##   it goes back to the other slot, and marks the failed one invalid.
## - No record at all (flashed by hand with an image without one, or a record
##   sector torn mid-erase): slot A if its vectors are good, else B.

import std/options
import ./layout
import ./flash_region
import ./meta
import ./decide
import ./receive

type
  BootPlan* = object
    bootsel*: bool        ## nothing to start: the ROM's USB bootloader
    slot*: uint8
    watchdog*: bool       ## a trial boot: start under the watchdog
    wrote*: bool          ## a record was appended (tests)

proc read_u32(offset: uint32): uint32 =
  var b: array[4, uint8]
  region_read(offset, b)
  uint32(b[0]) or (uint32(b[1]) shl 8) or (uint32(b[2]) shl 16) or (uint32(b[3]) shl 24)

proc slot_vectors_ok*(slot: uint8): bool =
  let base = slot_offset(slot)
  vectors_ok(read_u32(base), read_u32(base + 4), slot)

proc slot_ok(rec: MetaRecord, slot: uint8, check_crc: bool): bool =
  rec.slot_valid(slot) and rec.slot_len(slot) > 0'u32 and rec.slot_len(slot) <= SLOT_LEN and
    slot_vectors_ok(slot) and
    (not check_crc or slot_crc_in_flash(slot, rec.slot_len(slot)) == rec.slot_crc(slot))

proc boot_plan*(): BootPlan =
  let m = meta_scan()
  if m.is_none:
    if slot_vectors_ok(0'u8): return BootPlan(slot: 0'u8)
    if slot_vectors_ok(1'u8): return BootPlan(slot: 1'u8)
    return BootPlan(bootsel: true)
  let rec = m.get
  let active = rec.active_slot and 1'u8
  let trial = rec.is_trial
  # The CRCs only when it matters: a trial, or the active slot looking bad.
  var a_ok = slot_ok(rec, 0'u8, trial and active == 0'u8)
  var b_ok = slot_ok(rec, 1'u8, trial and active == 1'u8)
  let active_ok = if active == 0'u8: a_ok else: b_ok
  if trial or not active_ok:                # a fallback might be needed: check it properly
    if active == 0'u8: b_ok = b_ok and slot_ok(rec, 1'u8, true)
    else: a_ok = a_ok and slot_ok(rec, 0'u8, true)
  let d = decide_boot(active, trial, uint32(rec.trial_boots), a_ok, b_ok)
  case d.action
  of BA_BOOTSEL:
    result = BootPlan(bootsel: true)
  of BA_BOOT_SLOT:
    result = BootPlan(slot: d.slot, watchdog: trial)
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
    result = BootPlan(slot: d.slot, wrote: true)
