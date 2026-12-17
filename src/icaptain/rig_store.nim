## Saved rigs: the rigs a pedal keeps besides the one it plays (Setup > Rig >
## Save rig and Load rig; SysEx RIGS, target 5, and READ and CLEAR of
## 32 + slot: SYSEX.md, "Saved rigs").
##
## The flash's saved-rigs region (`dfu/layout.nim`: RIG_SLOTS slots of
## RIG_SLOT_LEN at RIGS_OFFSET) holds one rig a slot, reached through the HAL
## (`rigs_*`: the flash on a pedal, RAM on the host engine, a NOR model in the
## host tests, none on the ESP32-S3). A slot is a page of header, then the
## saved rig itself, its *bundle*: the config's length (4 bytes, LE), the
## config's binary form (`config_io`: the rig's part, with which rig it is)
## and its program (`rules/program`, or nothing).
##
## The header goes last: the bundle is written (its sectors erased as it gets
## to them) and read back against its CRC, and only then is the header
## programmed, its own CRC over it. A slot whose header isn't whole is free,
## so a write a power cut stopped is never seen. Deleting programs a mark in
## the header page (bits only cleared, no erase); a mark half made counts. A
## rig saved over one of the same name goes into a free slot first, and the
## old one is deleted after: cut in between, both are there and the newer
## (`seq`) is the one listed; the next save or delete of that name clears the
## other. With no slot free, it's written over the old one in place (cut
## part way, that name is gone, never half there).

import std/algorithm
import ./hal/hal
import ./dfu/[layout, crc32]

const
  RIG_MAGIC = [uint8('I'), uint8('C'), uint8('R'), uint8('1')]
  HEAD_LEN = int(PAGE_LEN)          ## the header's page; the bundle starts after it
  HEAD_CRC_AT = 160                 ## the header's CRC (over the bytes before it)
  DEAD_AT = 192                     ## the deleted mark (0xFFFFFFFF: live), outside the CRC
  RIG_NAME_MAX* = 63
  RIG_ID_MAX* = 63
  BUNDLE_MAX* = int(RIG_SLOT_LEN) - HEAD_LEN
    ## A saved rig's most: 4 + a config + a program, each up to its region
    ## less a header (`layout.nim` checks they fit).

type
  SavedRig* = object
    slot*: int
    seq*: uint32                    ## saves count up: the newest of a name wins
    name*, id*: string              ## the rig's name and id (`rig_id`), from its config
    len*: int                       ## the bundle's length...
    crc*: uint32                    ## ...and CRC-32
    config_len*: int
    fingerprint*: uint32            ## the rig's (`rig.rig_fingerprint`) as it was saved
    version*: uint32                ## the version it was last synced to (`rig_version`)
    edited*: bool                   ## changed on the pedal since

  RigWriter* = object
    ## A bundle being written into a slot, a piece at a time (a save from the
    ## menu, or one coming over SysEx).
    slot*: int
    len*: int                       ## its length (what's promised)
    at*: int                        ## bytes taken so far
    crc: uint32
    page: array[256, uint8]
    fill: int
    erased: int                     ## the slot's sectors erased so far
    failed*: bool

proc slot_base(slot: int): uint32 = uint32(slot) * RIG_SLOT_LEN

proc u32_at(b: open_array[uint8], at: int): uint32 =
  for k in 0 .. 3: result = result or (uint32(b[at + k]) shl (8 * k))

proc put_u32(b: var open_array[uint8], at: int, v: uint32) =
  for k in 0 .. 3: b[at + k] = uint8((v shr (8 * k)) and 0xFF)

proc slots*(hal: Hal): int = hal.rigs_slots()
  ## How many rigs this pedal can keep (0: none, as on the ESP32-S3).

proc read_header(hal: Hal, slot: int, r: var SavedRig): bool =
  var h: array[256, uint8]
  hal.rigs_read(slot_base(slot), h)
  for k in 0 .. 3:
    if h[k] != RIG_MAGIC[k]: return false
  if crc32(h.to_open_array(0, HEAD_CRC_AT - 1)) != u32_at(h, HEAD_CRC_AT): return false
  if u32_at(h, DEAD_AT) != 0xFFFFFFFF'u32: return false        # deleted (or being)
  let nl = int(h[29])
  let il = int(h[30])
  if nl > RIG_NAME_MAX or il > RIG_ID_MAX: return false
  r = SavedRig(slot: slot, seq: u32_at(h, 4), len: int(u32_at(h, 8)), crc: u32_at(h, 12),
               config_len: int(u32_at(h, 16)), fingerprint: u32_at(h, 20),
               version: u32_at(h, 24), edited: (h[28] and 1) != 0)
  r.name = new_string(nl)
  for k in 0 ..< nl: r.name[k] = char(h[32 + k])
  r.id = new_string(il)
  for k in 0 ..< il: r.id[k] = char(h[96 + k])
  r.len in 4 .. BUNDLE_MAX and r.config_len in 1 .. r.len - 4

proc scan*(hal: Hal): seq[SavedRig] =
  ## Every slot holding a rig, whole (its header is; its bundle is checked when
  ## it's read), in slot order. Two of a name (a save cut short after its new
  ## copy): both.
  for s in 0 ..< hal.slots:
    var r: SavedRig
    if hal.read_header(s, r): result.add r

proc cmp_name(a, b: string): int =
  for k in 0 ..< min(a.len, b.len):
    var x = a[k]
    var y = b[k]
    if x in 'A' .. 'Z': x = char(ord(x) + 32)
    if y in 'A' .. 'Z': y = char(ord(y) + 32)
    if x != y: return ord(x) - ord(y)
  a.len - b.len

proc listed*(rigs: seq[SavedRig]): seq[SavedRig] =
  ## What a list shows: one of each name (the newest), by name.
  for r in rigs:
    var newest = true
    for o in rigs:
      if o.name == r.name and (o.seq > r.seq or o.seq == r.seq and o.slot > r.slot): newest = false
    if newest: result.add r
  result.sort(proc (a, b: SavedRig): int =
    let c = cmp_name(a.name, b.name)
    if c != 0: c else: cmp(a.name, b.name))

proc named*(rigs: seq[SavedRig], name: string): int =
  ## The slot of the newest rig of that name (-1: none).
  result = -1
  var best = 0'u32
  for r in rigs:
    if r.name == name and (result < 0 or r.seq > best):
      result = r.slot
      best = r.seq

proc free_slot*(hal: Hal, rigs: seq[SavedRig]): int =
  ## A slot holding no rig (-1: all taken).
  for s in 0 ..< hal.slots:
    var used = false
    for r in rigs:
      if r.slot == s: used = true
    if not used: return s
  -1

proc next_seq*(rigs: seq[SavedRig]): uint32 =
  for r in rigs: result = max(result, r.seq)
  inc result

# --- writing ---------------------------------------------------------------------

proc ensure_erased(w: var RigWriter, hal: var Hal, upto: int): bool =
  ## The slot's sectors up to the one holding byte `upto` (slot-relative).
  let want = upto div int(SECTOR_LEN)
  while w.erased <= want:
    if w.erased >= int(RIG_SLOT_LEN div SECTOR_LEN): return false
    hal.rigs_erase(slot_base(w.slot) + uint32(w.erased) * SECTOR_LEN, SECTOR_LEN)
    inc w.erased
  true

proc flush_page(w: var RigWriter, hal: var Hal): bool =
  if w.fill == 0: return true
  for k in w.fill ..< 256: w.page[k] = 0xFF
  let o = HEAD_LEN + ((w.at - w.fill) div 256) * 256    # (pages fill whole, but the last)
  if not w.ensure_erased(hal, o + 255): return false
  hal.rigs_program(slot_base(w.slot) + uint32(o), w.page)
  w.fill = 0
  true

proc start*(w: var RigWriter, hal: var Hal, slot, len: int): bool =
  ## Start a bundle of `len` bytes into `slot`: its first sector (the header's)
  ## is erased at once, so whatever the slot held is gone from here on.
  w = RigWriter(slot: slot, len: len, crc: CRC32_INIT)
  if slot notin 0 ..< hal.slots or len notin 4 .. BUNDLE_MAX:
    w.failed = true
    return false
  result = w.ensure_erased(hal, 0)
  if not result: w.failed = true

proc put*(w: var RigWriter, hal: var Hal, data: open_array[uint8]): bool =
  ## The bundle's next bytes (copied: `data` may be in flash, as a program is).
  if w.failed or w.at + data.len > w.len:
    w.failed = true
    return false
  for b in data:
    w.page[w.fill] = b
    inc w.fill
    inc w.at
    if w.fill == 256 and not w.flush_page(hal):
      w.failed = true
      return false
  w.crc = crc32_update(w.crc, data)
  true

proc bundle_ptr*(hal: Hal, slot: int): ptr UncheckedArray[uint8] =
  ## A slot's bundle, in place.
  hal.rigs_ptr(slot_base(slot) + uint32(HEAD_LEN))

proc bundle_ok(hal: Hal, slot, len: int, crc: uint32): bool =
  let p = hal.bundle_ptr(slot)
  crc32(p.to_open_array(0, len - 1)) == crc

proc finish*(w: var RigWriter, hal: var Hal, crc: uint32): bool =
  ## All of it's in: the last page written, and what's in flash checked
  ## against `crc` (and what came). The header isn't written yet.
  if w.failed or w.at != w.len or not w.flush_page(hal): return false
  if crc32_finish(w.crc) != crc: return false
  hal.bundle_ok(w.slot, w.len, crc)

proc commit*(hal: var Hal, r: SavedRig): bool =
  ## Its header, last: from now the slot holds `r` (checked as read back).
  var h: array[256, uint8]
  for b in h.mitems: b = 0xFF
  for k in 0 .. 3: h[k] = RIG_MAGIC[k]
  h.put_u32(4, r.seq)
  h.put_u32(8, uint32(r.len))
  h.put_u32(12, r.crc)
  h.put_u32(16, uint32(r.config_len))
  h.put_u32(20, r.fingerprint)
  h.put_u32(24, r.version)
  h[28] = uint8(ord(r.edited))
  let nl = min(r.name.len, RIG_NAME_MAX)
  let il = min(r.id.len, RIG_ID_MAX)
  h[29] = uint8(nl)
  h[30] = uint8(il)
  h[31] = 0
  for k in 32 ..< 96 + RIG_ID_MAX + 1: h[k] = 0
  for k in 0 ..< nl: h[32 + k] = uint8(ord(r.name[k]))
  for k in 0 ..< il: h[96 + k] = uint8(ord(r.id[k]))
  h.put_u32(HEAD_CRC_AT, crc32(h.to_open_array(0, HEAD_CRC_AT - 1)))
  hal.rigs_program(slot_base(r.slot), h)
  var back: SavedRig
  hal.read_header(r.slot, back) and back.seq == r.seq

proc remove*(hal: var Hal, slot: int) =
  ## Delete the rig in `slot`: its mark programmed (no erase).
  if slot notin 0 ..< hal.slots: return
  var h: array[256, uint8]
  for b in h.mitems: b = 0xFF
  h.put_u32(DEAD_AT, 0)
  hal.rigs_program(slot_base(slot), h)

proc remove_named*(hal: var Hal, rigs: seq[SavedRig], name: string, but = -1) =
  ## Delete every rig of that name, but the one in slot `but`.
  for r in rigs:
    if r.name == name and r.slot != but: hal.remove(r.slot)

proc bundle_whole*(hal: Hal, r: SavedRig): bool =
  ## Its bundle is as its header says (CRC), and holds a config and a program
  ## where it says.
  if r.len < 4 or r.len > BUNDLE_MAX: return false
  if not hal.bundle_ok(r.slot, r.len, r.crc): return false
  let p = hal.bundle_ptr(r.slot)
  let n = int(u32_at(p.to_open_array(0, 3), 0))
  n == r.config_len and 4 + n <= r.len
