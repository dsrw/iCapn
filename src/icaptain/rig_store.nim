## Saved rigs: the rigs a pedal keeps besides the one it plays (Setup > Rig >
## Save rig and Load rig; SysEx RIGS, and target 5's BEGIN, READ and CLEAR:
## SYSEX.md, "Saved rigs").
##
## A saved rig is its *bundle* (the config's length, 4 bytes LE, the config's
## binary form, `config_io`: the rig's part, with which rig it is, and its
## program, `rules/program`, or nothing), kept deflated (raw deflate, RFC 1951:
## `deflate` on the pedal, the browser's in the editor; `inflate` reads it).
## That deflated stream is spread over 4 KB flash sectors, any that are free,
## reached through the HAL (`rigs_*`: the flash on a pedal, RAM on the host
## engine, a NOR model in the host tests, none on the ESP32-S3). Where
## (`flash_chip.rig_areas`): the region below the kept state, and on a chip
## with more than 2 MB everything past 2 MB. Sectors are taken from the top
## down, so what's free gathers just above the firmware's slots.
##
## Each of a rig's sectors starts with a part header (16 bytes):
##
##   0  "ICR2"
##   4  serial  u32: the rig's (`SavedRig.serial`: given as it's kept, counting
##              up, never one a sector still holds; the newest of a name wins)
##   8  part    u8:  n...
##   9  parts   u8:  ...of m, the stream's parts
##   10 len     u16: the stream's bytes in this sector (from 16)
##   12 CRC-32 of bytes 0..11
##
## and the stream follows, PART_DATA bytes a part but the last. Then the
## commit, the last thing written, makes the rig real: right after the last
## part's bytes (4-aligned), or if they leave no room, at 16 in a sector of its
## own (part m of m, len 0):
##
##   0  "ICC2"
##   4  serial      u32
##   8  stored_len  u32: the stream's length...
##   12 stored_crc  u32: ...and CRC-32
##   16 raw_len     u32: the bundle's, inflated...
##   20 config_len  u32: ...and its config's
##   24 fingerprint u32: the rig's (`rig.rig_fingerprint`) as it was saved
##   28 version     u32: the version it was last synced to (`rig_version`)
##   32 flags u8 (bit 0: edited on the pedal since), name length u8, id length u8, parts u8
##   36 its name, then its id (`rig_id`)
##   .. CRC-32 of the commit so far (u32)
##   .. (4-aligned) the deleted mark (u32, 0xFFFFFFFF: not deleted), outside the CRC
##
## Nothing is real until its commit is whole, so a save a power cut stops is
## never seen: its sectors are free. Deleting programs the mark (bits only
## cleared, no erase; a mark half made counts), and then the rig's sectors are
## free too: nothing is erased until a sector's taken again. A rig saved over
## one of the same name is written whole and committed first, then the old one
## is deleted: cut in between, both are there and the newer (`serial`) is the
## one listed, and the next save or delete of that name clears the other. Only
## when there isn't room for both is the old one deleted first (cut part way
## then, that name is gone, never half there).
##
## Boot (and every change) scans the headers; what's kept in RAM is a few
## numbers a rig (`SavedRig`): names and ids are read from flash as they're
## wanted.

import std/algorithm
import ./hal/hal
import ./dfu/[layout, crc32]
import ./[flash_chip, inflate]

const
  PART_MAGIC = [uint8('I'), uint8('C'), uint8('R'), uint8('2')]
  COMMIT_MAGIC = [uint8('I'), uint8('C'), uint8('C'), uint8('2')]
  PART_HEAD* = 16
  PART_DATA* = int(SECTOR_LEN) - PART_HEAD   ## a part's stream bytes (but the last's)
  COMMIT_FIXED = 36
  RIG_NAME_MAX* = 63
  RIG_ID_MAX* = 63
  COMMIT_MAX = ((COMMIT_FIXED + RIG_NAME_MAX + RIG_ID_MAX + 4 + 3) and not 3) + 4
  CONFIG_MAX* = 16 * 1024 - 12        ## each flash region less its header
  PROGRAM_MAX* = 16 * 1024 - 12
  BUNDLE_MAX* = 4 + CONFIG_MAX + PROGRAM_MAX
    ## A saved rig's most, inflated: a whole config and a whole program.
  STORED_MAX* = BUNDLE_MAX + 256
    ## ...deflated: the most a deflate makes of it (stored, at worst), and some.
  PARTS_MAX* = (STORED_MAX + PART_DATA - 1) div PART_DATA
  RIGS_MAX* = 255
    ## The most a pedal keeps, however small (their numbers stay few in RAM).

static: do_assert PARTS_MAX + 1 <= IN_SPANS_MAX

type
  SavedRig* = object
    ## A whole saved rig, as RAM keeps it.
    serial*: uint32
    at*: uint32                     ## its commit (a flash offset)
    parts*: int
    fingerprint*: uint32

  RigInfo* = object
    ## A saved rig's commit, as flash has it.
    serial*: uint32
    stored_len*: int
    stored_crc*: uint32
    raw_len*, config_len*: int
    fingerprint*, version*: uint32
    edited*: bool
    parts*: int
    name*, id*: string

  RigStore* = object
    size*: uint32                   ## the flash (`flash_chip.flash_size`; 0: no store here)
    floor*: uint32                  ## the lowest it uses (the slot record's: `meta.store_floor`)
    rigs*: seq[SavedRig]            ## every whole rig, by serial
    next_serial*: uint32            ## past every serial a sector holds
    sectors*: int                   ## all the store's sectors...
    free*: int                      ## ...and those free

  RigWriter* = object
    ## A rig's stream being written into its sectors, a piece at a time (a
    ## save from the menu, or one coming over SysEx).
    serial*: uint32
    len*: int                       ## its length (what's promised)
    at*: int                        ## bytes taken so far
    parts*: int
    sectors*: array[PARTS_MAX + 1, uint32] ## each part's sector (and one for a commit that won't fit)
    count*: int                     ## sectors taken
    crc: uint32
    page: array[256, uint8]
    page_at: uint32                 ## the page `page` is (0: none yet)
    active*: bool                   ## started, not committed nor given up
    failed*: bool

proc u16_at(p: ptr UncheckedArray[uint8], at: int): int = int(p[at]) or (int(p[at + 1]) shl 8)

proc u32_at(p: ptr UncheckedArray[uint8], at: int): uint32 =
  for k in 0 .. 3: result = result or (uint32(p[at + k]) shl (8 * k))

proc put_u32(b: var open_array[uint8], at: int, v: uint32) =
  for k in 0 .. 3: b[at + k] = uint8((v shr (8 * k)) and 0xFF)

proc align4(n: int): int = (n + 3) and not 3

iterator sectors_down(size, floor: uint32): uint32 =
  ## The store's sectors, from the top down.
  let areas = rig_areas(size, floor)
  for k in countdown(areas.high, 0):
    var s = areas[k].at + areas[k].len
    while s > areas[k].at:
      s -= SECTOR_LEN
      yield s

# --- reading -----------------------------------------------------------------------

type PartInfo = object
  serial: uint32
  part, parts, len: int

proc part_head(hal: Hal, sector: uint32, h: var PartInfo): bool =
  let p = hal.rigs_ptr(sector)
  for k in 0 .. 3:
    if p[k] != PART_MAGIC[k]: return false
  if crc32(p.to_open_array(0, 11)) != u32_at(p, 12): return false
  h = PartInfo(serial: u32_at(p, 4), part: int(p[8]), parts: int(p[9]), len: u16_at(p, 10))
  h.parts in 1 .. PARTS_MAX and h.part <= h.parts and PART_HEAD + h.len <= int(SECTOR_LEN) and
    (h.part < h.parts or h.len == 0)

proc commit_len(nl, il: int): int = align4(COMMIT_FIXED + nl + il + 4) + 4

proc read_commit(hal: Hal, at: uint32, r: var RigInfo, dead: var bool): bool =
  ## The commit at `at`, whole (its CRC holds), and whether it's been deleted.
  if (at mod SECTOR_LEN) + uint32(COMMIT_FIXED + 4) > SECTOR_LEN: return false
  let p = hal.rigs_ptr(at)
  for k in 0 .. 3:
    if p[k] != COMMIT_MAGIC[k]: return false
  let nl = int(p[33])
  let il = int(p[34])
  if nl > RIG_NAME_MAX or il > RIG_ID_MAX: return false
  if (at mod SECTOR_LEN) + uint32(commit_len(nl, il)) > SECTOR_LEN: return false
  let crc_at = COMMIT_FIXED + nl + il
  if crc32(p.to_open_array(0, crc_at - 1)) != u32_at(p, crc_at): return false
  r = RigInfo(serial: u32_at(p, 4), stored_len: int(u32_at(p, 8)), stored_crc: u32_at(p, 12),
              raw_len: int(u32_at(p, 16)), config_len: int(u32_at(p, 20)),
              fingerprint: u32_at(p, 24), version: u32_at(p, 28), edited: (p[32] and 1) != 0,
              parts: int(p[35]))
  r.name = new_string(nl)
  for k in 0 ..< nl: r.name[k] = char(p[COMMIT_FIXED + k])
  r.id = new_string(il)
  for k in 0 ..< il: r.id[k] = char(p[COMMIT_FIXED + nl + k])
  dead = u32_at(p, commit_len(nl, il) - 4) != 0xFFFFFFFF'u32
  r.parts in 1 .. PARTS_MAX and r.stored_len in 1 .. STORED_MAX and
    r.stored_len <= r.parts * PART_DATA and r.stored_len > (r.parts - 1) * PART_DATA and
    r.raw_len in 5 .. BUNDLE_MAX and r.config_len in 1 .. r.raw_len - 4

proc commit_place(sector: uint32, h: PartInfo): uint32 =
  ## Where a commit would be in a sector with this part header.
  sector + uint32(PART_HEAD + align4(h.len))

proc find*(s: RigStore, serial: uint32): int =
  ## The rig with this serial (-1: none).
  var lo = 0
  var hi = s.rigs.high
  while lo <= hi:
    let mid = (lo + hi) div 2
    if s.rigs[mid].serial == serial: return mid
    if s.rigs[mid].serial < serial: lo = mid + 1 else: hi = mid - 1
  -1

proc used(s: RigStore, sector: uint32, h: PartInfo): bool =
  ## The sector holds a whole rig's part (or its commit).
  let k = s.find(h.serial)
  k >= 0 and (h.part < s.rigs[k].parts or
              h.part == s.rigs[k].parts and s.rigs[k].at div SECTOR_LEN == sector div SECTOR_LEN)

proc scan*(hal: Hal, floor = RIGS_OFFSET): RigStore =
  ## The store as flash has it: every whole rig (a commit, not deleted, and all
  ## its parts there), by serial. `floor`: the lowest flash it may use (the
  ## slot record's).
  result.size = hal.flash_size
  result.floor = max(floor, RIGS_OFFSET)
  result.next_serial = 1
  var found: seq[SavedRig]
  for sector in sectors_down(result.size, result.floor):
    inc result.sectors
    var h: PartInfo
    if not hal.part_head(sector, h): continue
    result.next_serial = max(result.next_serial, h.serial + 1)
    if h.part < h.parts - 1: continue
    let at = commit_place(sector, h)
    var r: RigInfo
    var dead: bool
    if hal.read_commit(at, r, dead) and r.serial == h.serial and r.parts == h.parts and not dead and
       (h.part == h.parts or h.len == r.stored_len - (r.parts - 1) * PART_DATA):
      found.add SavedRig(serial: r.serial, at: at, parts: r.parts, fingerprint: r.fingerprint)
  found.sort(proc (a, b: SavedRig): int = cmp(a.serial, b.serial))
  # Each one's parts, all there (and the same serial committed twice: once).
  var have = new_seq[uint32](found.len)
  var probe = RigStore(rigs: found)
  for sector in sectors_down(result.size, result.floor):
    var h: PartInfo
    if not hal.part_head(sector, h): continue
    let k = probe.find(h.serial)
    if k >= 0 and h.part < found[k].parts and h.parts == found[k].parts:
      have[k] = have[k] or (1'u32 shl h.part)
  for k, r in found:
    if have[k] == (1'u32 shl r.parts) - 1 and (result.rigs.len == 0 or result.rigs[^1].serial != r.serial):
      result.rigs.add r
  var free = 0
  for sector in sectors_down(result.size, result.floor):
    var h: PartInfo
    if not hal.part_head(sector, h) or not result.used(sector, h): inc free
  result.free = free

proc info*(hal: Hal, r: SavedRig): RigInfo =
  var dead: bool
  discard hal.read_commit(r.at, result, dead)

proc name_of*(hal: Hal, r: SavedRig): string =
  ## Its name (read from its commit).
  let p = hal.rigs_ptr(r.at)
  let nl = min(int(p[33]), RIG_NAME_MAX)
  result = new_string(nl)
  for k in 0 ..< nl: result[k] = char(p[COMMIT_FIXED + k])

proc name_is*(hal: Hal, r: SavedRig, name: string): bool =
  ## Its name is `name` (as a commit holds it: up to RIG_NAME_MAX bytes), no copy made.
  let p = hal.rigs_ptr(r.at)
  let nl = int(p[33])
  if nl != min(name.len, RIG_NAME_MAX): return false
  for k in 0 ..< nl:
    if p[COMMIT_FIXED + k] != uint8(ord(name[k])): return false
  true

proc cmp_name(a, b: string): int =
  for k in 0 ..< min(a.len, b.len):
    var x = a[k]
    var y = b[k]
    if x in 'A' .. 'Z': x = char(ord(x) + 32)
    if y in 'A' .. 'Z': y = char(ord(y) + 32)
    if x != y: return ord(x) - ord(y)
  a.len - b.len

proc listed*(hal: Hal, s: RigStore): seq[SavedRig] =
  ## What a list shows: one of each name (the newest), by name.
  var names: seq[string]
  for r in s.rigs: names.add hal.name_of(r)
  var picked: seq[(string, SavedRig)]
  for k, r in s.rigs:
    var newest = true
    for j in k + 1 ..< s.rigs.len:                # (by serial: the later is newer)
      if names[j] == names[k]: newest = false
    if newest: picked.add (names[k], r)
  picked.sort(proc (a, b: (string, SavedRig)): int =
    let c = cmp_name(a[0], b[0])
    if c != 0: c else: cmp(a[0], b[0]))
  for (_, r) in picked: result.add r

proc named*(hal: Hal, s: RigStore, name: string): int =
  ## The newest rig of that name (its index in `rigs`; -1: none).
  result = -1
  for k, r in s.rigs:
    if hal.name_is(r, name): result = k

proc part_sectors*(hal: Hal, s: RigStore, r: SavedRig): seq[uint32] =
  ## Each of its parts' sectors, in order.
  result = new_seq[uint32](r.parts)
  for sector in sectors_down(s.size, s.floor):
    var h: PartInfo
    if hal.part_head(sector, h) and h.serial == r.serial and h.part < r.parts and h.parts == r.parts:
      result[h.part] = sector

proc stream_in*(hal: Hal, s: RigStore, r: SavedRig, z: var Inflater) =
  ## Its stream, as `z`'s input.
  z.in_count = 0
  for sector in hal.part_sectors(s, r):
    z.add_in(hal.rigs_ptr(sector + uint32(PART_HEAD)), u16_at(hal.rigs_ptr(sector), 10))

proc stream_read*(hal: Hal, s: RigStore, r: SavedRig, offset, n: int): seq[uint8] =
  ## Bytes `offset` .. of its stream, up to `n` (fewer at its end).
  let len = hal.info(r).stored_len
  var o = offset
  let parts = hal.part_sectors(s, r)
  while o < min(len, offset + n):
    let p = o div PART_DATA
    result.add hal.rigs_ptr(parts[p] + uint32(PART_HEAD))[o mod PART_DATA]
    inc o

proc stream_whole*(hal: Hal, s: RigStore, r: SavedRig): bool =
  ## Its stream is as its commit says (CRC).
  let i = hal.info(r)
  var crc = CRC32_INIT
  var n = 0
  for sector in hal.part_sectors(s, r):
    let len = u16_at(hal.rigs_ptr(sector), 10)
    crc = crc32_update(crc, hal.rigs_ptr(sector + uint32(PART_HEAD)).to_open_array(0, len - 1))
    n += len
  n == i.stored_len and crc32_finish(crc) == i.stored_crc

proc inflate_bundle*(z: var Inflater, config: var string, prog: ptr UncheckedArray[uint8],
                     prog_cap: int): int =
  ## The bundle in `z`'s input, inflated: its config into `config` (made its
  ## length), its program into `prog`. The program's length (-1: not a bundle,
  ## or bigger than there's room for).
  var head: array[4, uint8]
  z.out_count = 0
  z.sink = nil
  z.add_out(head[0].addr, 4)
  if z.inflate() != IS_OVER: return -1             # (a config, at least, after the 4 bytes)
  let n = int(head[0]) or (int(head[1]) shl 8) or (int(head[2]) shl 16) or (int(head[3]) shl 24)
  if n <= 0 or n > CONFIG_MAX: return -1
  config = new_string(n)
  z.out_count = 0
  z.add_out(head[0].addr, 4)
  z.add_out(config[0].addr, n)
  z.add_out(prog, prog_cap)
  if z.inflate() != IS_DONE or z.total < 4 + n: return -1
  z.total - 4 - n

# --- writing -----------------------------------------------------------------------

proc blank(hal: Hal, sector: uint32): bool =
  let p = hal.rigs_ptr(sector)
  for k in 0 ..< int(SECTOR_LEN):
    if p[k] != 0xFF: return false
  true

proc take(hal: var Hal, sector: uint32) =
  ## A sector to write: erased (unless it is already).
  if not hal.blank(sector): hal.rigs_erase(sector)

proc parts_for(len: int): int = max(1, (len + PART_DATA - 1) div PART_DATA)

proc last_len(len: int): int = len - (parts_for(len) - 1) * PART_DATA

proc needs(len: int): int =
  ## Sectors a stream of `len` may need: its parts, and one for its commit
  ## if the last part may leave it no room.
  parts_for(len) + ord(PART_HEAD + align4(last_len(len)) + COMMIT_MAX > int(SECTOR_LEN))

proc room_for*(s: RigStore, len: int): bool =
  ## A stream of `len` fits (sectors enough, and fewer rigs than the most).
  s.size > 0 and len in 1 .. STORED_MAX and needs(len) <= s.free and s.rigs.len < RIGS_MAX

proc start*(w: var RigWriter, hal: var Hal, s: RigStore, serial: uint32, len: int,
            avoid: open_array[uint32] = [], above = 0'u32): bool =
  ## Get `len` bytes of stream ready to go in, as rig `serial`: free sectors
  ## taken from the top down (none of `avoid`, none below `above`). Nothing's
  ## written yet.
  w = RigWriter(serial: serial, len: len, crc: CRC32_INIT, parts: parts_for(len))
  if not s.room_for(len):
    w.failed = true
    return false
  let want = needs(len)
  for sector in sectors_down(s.size, s.floor):
    if w.count == want: break
    if sector in avoid or sector < above: continue
    var h: PartInfo
    if hal.part_head(sector, h) and s.used(sector, h): continue
    w.sectors[w.count] = sector
    inc w.count
  if w.count < want:
    w.failed = true
    return false
  w.active = true
  true

proc flush_page(w: var RigWriter, hal: var Hal) =
  if w.page_at != 0:
    hal.rigs_program(w.page_at, w.page)
    w.page_at = 0

proc part_header(serial: uint32, part, parts, len: int): array[PART_HEAD, uint8] =
  for k in 0 .. 3: result[k] = PART_MAGIC[k]
  result.put_u32(4, serial)
  result[8] = uint8(part)
  result[9] = uint8(parts)
  result[10] = uint8(len and 0xFF)
  result[11] = uint8(len shr 8)
  result.put_u32(12, crc32(result.to_open_array(0, 11)))

proc put*(w: var RigWriter, hal: var Hal, data: open_array[uint8]): bool =
  ## The stream's next bytes (copied: `data` may be anywhere).
  if w.failed or not w.active or w.at + data.len > w.len:
    w.failed = true
    return false
  for b in data:
    let part = w.at div PART_DATA
    let o = PART_HEAD + w.at mod PART_DATA
    let sector = w.sectors[part]
    let page = sector + uint32(o and not 255)
    if page != w.page_at:
      w.flush_page(hal)
      for x in w.page.mitems: x = 0xFF
      if o == PART_HEAD:                          # a part begins: its sector, and its header
        hal.take(sector)
        let len = if part == w.parts - 1: last_len(w.len) else: PART_DATA
        let h = part_header(w.serial, part, w.parts, len)
        for k in 0 ..< PART_HEAD: w.page[k] = h[k]
      w.page_at = page
    w.page[o and 255] = b
    inc w.at
  w.crc = crc32_update(w.crc, data)
  true

proc stream_crc*(w: RigWriter): uint32 = crc32_finish(w.crc)
  ## The CRC of what's come so far.

proc finish*(w: var RigWriter, hal: var Hal, crc: uint32): bool =
  ## All of it's in: the last page written, and what's in flash checked
  ## against `crc` (and what came). The commit isn't written yet.
  if w.failed or w.at != w.len: return false
  w.flush_page(hal)
  if crc32_finish(w.crc) != crc: return false
  var c = CRC32_INIT
  for part in 0 ..< w.parts:
    let len = if part == w.parts - 1: last_len(w.len) else: PART_DATA
    let p = hal.rigs_ptr(w.sectors[part])
    let h = part_header(w.serial, part, w.parts, len)
    for k in 0 ..< PART_HEAD:
      if p[k] != h[k]: return false
    c = crc32_update(c, p.to_open_array(PART_HEAD, PART_HEAD + len - 1))
  crc32_finish(c) == crc

proc program_bytes(hal: var Hal, at: uint32, data: open_array[uint8]) =
  ## `data` at `at`, a page at a time (the rest of each page 0xFF: left as it is).
  var page: array[256, uint8]
  var o = at
  var k = 0
  while k < data.len:
    let base = o and not 255'u32
    for x in page.mitems: x = 0xFF
    while k < data.len and (o and not 255'u32) == base:
      page[o - base] = data[k]
      inc o
      inc k
    hal.rigs_program(base, page)

proc commit*(w: var RigWriter, hal: var Hal, r: RigInfo): SavedRig =
  ## Its commit, last: from now the rig is real (as it reads back). `r` says
  ## the rest (the stream's length, CRC and parts are the writer's). Its
  ## serial 0: it didn't take.
  if w.failed or not w.active or w.at != w.len: return
  w.active = false
  let nl = min(r.name.len, RIG_NAME_MAX)
  let il = min(r.id.len, RIG_ID_MAX)
  var c = new_seq[uint8](commit_len(nl, il))
  for x in c.mitems: x = 0xFF
  for k in 0 .. 3: c[k] = COMMIT_MAGIC[k]
  c.put_u32(4, w.serial)
  c.put_u32(8, uint32(w.len))
  c.put_u32(12, crc32_finish(w.crc))
  c.put_u32(16, uint32(r.raw_len))
  c.put_u32(20, uint32(r.config_len))
  c.put_u32(24, r.fingerprint)
  c.put_u32(28, r.version)
  c[32] = uint8(ord(r.edited))
  c[33] = uint8(nl)
  c[34] = uint8(il)
  c[35] = uint8(w.parts)
  for k in 0 ..< nl: c[COMMIT_FIXED + k] = uint8(ord(r.name[k]))
  for k in 0 ..< il: c[COMMIT_FIXED + nl + k] = uint8(ord(r.id[k]))
  let crc_at = COMMIT_FIXED + nl + il
  c.put_u32(crc_at, crc32(c.to_open_array(0, crc_at - 1)))
  let last = w.sectors[w.parts - 1]
  var at = last + uint32(PART_HEAD + align4(last_len(w.len)))
  if at + uint32(c.len) > last + SECTOR_LEN:     # no room after the last part: a sector of its own
    if w.count <= w.parts: return
    let own = w.sectors[w.parts]
    hal.take(own)
    hal.program_bytes(own, part_header(w.serial, w.parts, w.parts, 0))
    at = own + uint32(PART_HEAD)
  hal.program_bytes(at, c)
  var back: RigInfo
  var dead: bool
  if hal.read_commit(at, back, dead) and back.serial == w.serial and not dead:
    result = SavedRig(serial: w.serial, at: at, parts: w.parts, fingerprint: r.fingerprint)

proc give_up*(w: var RigWriter) =
  ## Not to be committed (what's written is free again).
  w.active = false
  w.failed = true

proc remove*(hal: var Hal, r: SavedRig) =
  ## Delete it: its commit's mark programmed (no erase).
  var i: RigInfo
  var dead: bool
  if not hal.read_commit(r.at, i, dead): return
  let mark = r.at + uint32(commit_len(i.name.len, i.id.len) - 4)
  hal.program_bytes(mark, [0'u8, 0, 0, 0])

proc remove_named*(hal: var Hal, s: RigStore, name: string, but = 0'u32) =
  ## Delete every rig of that name, but the one with serial `but`.
  for r in s.rigs:
    if r.serial != but and hal.name_is(r, name): hal.remove(r)

# --- making room for bigger firmware slots (SYSEX-DFU.md, "Growing the slots") -------

type
  RoomStatus* = enum
    RS_DONE       ## nothing's below it now
    RS_MORE       ## some moved, more to move: again
    RS_NO_ROOM    ## not enough free above it for what's below (nothing changed)
    RS_FAILED     ## a write didn't take (what was there still is)

proc lowest*(hal: Hal, s: RigStore, r: SavedRig): uint32 =
  ## The lowest of its sectors (its parts', its commit's).
  result = r.at - r.at mod SECTOR_LEN
  for sector in hal.part_sectors(s, r): result = min(result, sector)

proc lowest_used*(hal: Hal, s: RigStore): uint32 =
  ## The lowest sector any rig uses (0: none).
  for r in s.rigs:
    let l = hal.lowest(s, r)
    if result == 0'u32 or l < result: result = l

proc superseded(hal: Hal, s: RigStore, r: SavedRig): bool =
  ## A newer rig of its name is kept (it's what's listed: this one goes at the
  ## next save or delete of that name).
  for x in s.rigs:
    if x.serial > r.serial and hal.name_is(x, hal.name_of(r)): return true
  false

proc in_the_way*(hal: Hal, s: RigStore, below: uint32): seq[SavedRig] =
  ## The rigs with a sector below `below`.
  for r in s.rigs:
    if hal.lowest(s, r) < below: result.add r

proc room_needed*(hal: Hal, s: RigStore, below: uint32): tuple[need, free: int] =
  ## Sectors the rigs below `below` take moved (those a newer of their name
  ## supersedes are just deleted), and the free ones at or above it.
  for r in hal.in_the_way(s, below):
    if not hal.superseded(s, r): result.need += needs(hal.info(r).stored_len)
  for sector in sectors_down(s.size, s.floor):
    if sector < below: continue
    var h: PartInfo
    if not hal.part_head(sector, h) or not s.used(sector, h): inc result.free

proc move_rig(hal: var Hal, s: var RigStore, r: SavedRig, below: uint32): bool =
  ## A copy of it in sectors at or above `below`, committed (a new serial: the
  ## newer of its name), then it deleted. Cut part way: the copy's sectors are
  ## free again, or both are kept and the copy's the one listed.
  let i = hal.info(r)
  var w: RigWriter
  let serial = max(1'u32, s.next_serial)
  s.next_serial = serial + 1
  if not w.start(hal, s, serial, i.stored_len, above = below): return false
  for sector in hal.part_sectors(s, r):
    let n = u16_at(hal.rigs_ptr(sector), 10)
    if n > 0 and not w.put(hal, hal.rigs_ptr(sector + uint32(PART_HEAD)).to_open_array(0, n - 1)): return false
  if not w.finish(hal, i.stored_crc): return false
  if w.commit(hal, i).serial == 0'u32: return false
  hal.remove(r)
  true

proc make_room*(hal: var Hal, s: var RigStore, below: uint32, most = 4): tuple[status: RoomStatus, left: int] =
  ## Move the saved rigs out from below `below`, up to `most` of them a call
  ## (each is a few flash erases and programs: the caller answers in between).
  ## Checked first: if those below don't all fit above, nothing's changed.
  ## A rig whose stream is damaged (it can't load) is deleted, not moved.
  ## `s` is scanned again after each.
  if below > LIVE_OFFSET: return (RS_NO_ROOM, -1)
  var way = hal.in_the_way(s, below)
  if way.len == 0: return (RS_DONE, 0)
  let (need, free) = hal.room_needed(s, below)
  if need > free: return (RS_NO_ROOM, way.len)
  var done = 0
  while way.len > 0 and done < most:
    let r = way[0]
    if hal.superseded(s, r) or not hal.stream_whole(s, r):
      hal.remove(r)
    elif not hal.move_rig(s, r, below):
      return (RS_FAILED, way.len)
    inc done
    let next = s.next_serial
    s = scan(hal, s.floor)
    s.next_serial = max(s.next_serial, next)
    way = hal.in_the_way(s, below)
  ((if way.len == 0: RS_DONE else: RS_MORE), way.len)
