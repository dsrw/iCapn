## The state the pedal keeps of each rig across a restart: its knobs' values,
## its memories (toggles, lists, numbers), its snapshots' slots, the page it's
## on, and the standard controls' on/off and the encoder's value (FIRMWARE-CHANGES
## 73). Never part of the rig: not in its config, its program, its document or
## a saved rig's bundle, so a rig shared, saved or read back is exactly the rig.
## It's this pedal's, kept alongside each rig, by the rig's fingerprint
## (`rig.rig_fingerprint`: the live rig's, a saved rig's, a demo rig's).
##
## The flash's kept-state region (`dfu/layout.nim`: LIVE_LEN at LIVE_OFFSET,
## through the HAL: the flash on a pedal, RAM on the host engine, a NOR model in
## the host tests, none on the ESP32-S3) is two halves of a log of records. A
## record is a 24-byte header and its body, 16-byte aligned:
##
##   0  "ICS1"
##   4  seq        u32: records count up, across both halves
##   8  key        u32: the rig's fingerprint (a seal's: 0)
##   12 len        u16: the body's length
##   14 kind       u8:  1 a rig's state, 2 a rig's state dropped (its body empty),
##                      3 a seal (its body: the firmware's build id, u32)
##   15 (0xFF)
##   16 body CRC   u32 (CRC-32)
##   20 head CRC   u32 (over bytes 0..19)
##
## Records go one after another into the active half; a rig's latest record
## is its state. A half is active once it's sealed (a seal record in it), the
## half with the newest seal, and only while that seal is this firmware's: a
## pedal on another build (updated, or flashed with another) starts every rig
## from its initial values. When the
## active half is full the log moves to the other: erased, the new record
## first, then the latest of each rig still worth keeping (`wanted`, the live
## rig first, as many as fill half of it), then the seal. Until that seal is
## programmed the old half stays the active one, whole; so a power cut at any
## point leaves the old state or the new, never neither: a record cut short
## fails its CRC and is passed over, a half not sealed isn't read. Each half's
## two sectors are erased only when the log moves into it.

import ./hal/hal
import ./dfu/crc32
from ./dfu/layout import SECTOR_LEN
import ./engine
import ./rules/runtime

const
  LIVE_MAGIC = [uint8('I'), uint8('C'), uint8('S'), uint8('1')]
  HEAD_LEN = 24
  ALIGN = 16
  KIND_STATE* = 1'u8
  KIND_DROP* = 2'u8
  KIND_SEAL* = 3'u8
  LIVE_FORMAT = 1'u8              ## the body's layout (below)
  LIVE_BODY_MAX* = 3072
    ## A rig's state at most: what doesn't fit (a very big rig, every memory
    ## changed) is left out, in the body's order, so the page, the standard
    ## controls and the knobs go first (`encode`).

type
  LiveEntry* = object
    key*: uint32
    seq*: uint32
    at*: int                      ## its header's offset in the region
    len*: int                     ## its body's length
    kind*: uint8

  LiveStore* = object
    half*: int                    ## the active half (-1: none: every rig as it starts)
    top_half: int                 ## the half with the newest seal, this firmware's or not (-1: none)
    wp: int                       ## where the next record goes in the active half (half-relative)
    next_seq: uint32
    entries*: seq[LiveEntry]      ## the latest record of each rig in the active half
    writes*: int                  ## records written, seals and copies too (a test's count)
    saves*: int                   ## rigs' states saved (`put`s that wrote)
    failed*: bool                 ## the last write didn't read back as written

  LiveState* = object
    ## A rig's state as a record holds it.
    engine*: EngineLive
    kept*: Kept                   ## the program's (`Runtime.keep(changed = true)`)

proc half_len(hal: Hal): int = hal.live_len div 2

proc u32_at(p: ptr UncheckedArray[uint8], at: int): uint32 =
  for k in 0 .. 3: result = result or (uint32(p[at + k]) shl (8 * k))

proc put_u32(b: var seq[uint8], v: uint32) =
  for k in 0 .. 3: b.add uint8((v shr (8 * k)) and 0xFF)

proc aligned(n: int): int = (n + ALIGN - 1) and not (ALIGN - 1)

# --- reading -----------------------------------------------------------------------

proc header_at(hal: Hal, o, limit: int, e: var LiveEntry): bool =
  ## A whole record at `o` (region-relative; its half ends at `limit`).
  if o + HEAD_LEN > limit: return false
  let p = hal.live_ptr(uint32(o))
  for k in 0 .. 3:
    if p[k] != LIVE_MAGIC[k]: return false
  if crc32(p.to_open_array(0, 19)) != u32_at(p, 20): return false
  let n = int(p[12]) or (int(p[13]) shl 8)
  if o + HEAD_LEN + n > limit: return false
  if crc32(p.to_open_array(HEAD_LEN, HEAD_LEN + n - 1)) != u32_at(p, 16): return false
  e = LiveEntry(seq: u32_at(p, 4), key: u32_at(p, 8), len: n, kind: p[14], at: o)
  true

proc scan_live*(hal: Hal): LiveStore =
  ## What the region holds: its active half and each rig's latest record there.
  result.half = -1
  result.top_half = -1
  if hal.live_len == 0: return
  let hl = hal.half_len
  var seal_seq = [0'u32, 0'u32]
  var sealed = [false, false]
  var ours = [false, false]
  var ends = [0, 0]
  var found: array[2, seq[LiveEntry]]
  for h in 0 .. 1:
    let base = h * hl
    # The end: past the last chunk that isn't erased (everything after it is).
    var e = hl
    while e > 0:
      let p = hal.live_ptr(uint32(base + e - ALIGN))
      var blank = true
      for k in 0 ..< ALIGN:
        if p[k] != 0xFF: blank = false
      if not blank: break
      e -= ALIGN
    ends[h] = e
    var o = 0
    while o + HEAD_LEN <= e:
      var x: LiveEntry
      if hal.header_at(base + o, base + hl, x):
        if x.seq >= result.next_seq: result.next_seq = x.seq + 1
        if x.kind == KIND_SEAL and x.len == 4:
          if not sealed[h] or x.seq > seal_seq[h]:
            sealed[h] = true
            seal_seq[h] = x.seq
            ours[h] = u32_at(hal.live_ptr(uint32(x.at + HEAD_LEN)), 0) == hal.build_id
        elif x.kind in [KIND_STATE, KIND_DROP]:
          var replaced = false
          for y in found[h].mitems:
            if y.key == x.key:
              replaced = true
              if x.seq > y.seq: y = x
          if not replaced: found[h].add x
        o += aligned(HEAD_LEN + x.len)
      else:
        o += ALIGN                  # (a record cut short: passed over)
  if sealed[0] or sealed[1]:
    result.top_half = (if sealed[0] and (not sealed[1] or seal_seq[0] > seal_seq[1]): 0 else: 1)
    if ours[result.top_half]:
      result.half = result.top_half
      result.wp = ends[result.half]
      result.entries = found[result.half]
  if result.next_seq == 0: result.next_seq = 1

proc entry*(s: LiveStore, key: uint32): int =
  ## The latest record of rig `key` (-1: none, or its state dropped).
  for k, e in s.entries:
    if e.key == key: return (if e.kind == KIND_STATE: k else: -1)
  -1

proc body*(s: LiveStore, hal: Hal, k: int): seq[uint8] =
  let e = s.entries[k]
  result = new_seq[uint8](e.len)
  if e.len > 0: copy_mem(addr result[0], hal.live_ptr(uint32(e.at + HEAD_LEN)), e.len)

# --- writing -----------------------------------------------------------------------

proc record(seq_no, key: uint32, kind: uint8, body: open_array[uint8]): seq[uint8] =
  for b in LIVE_MAGIC: result.add b
  result.put_u32(seq_no)
  result.put_u32(key)
  result.add uint8(body.len and 0xFF)
  result.add uint8((body.len shr 8) and 0xFF)
  result.add kind
  result.add 0xFF
  result.put_u32(crc32(body))
  result.put_u32(crc32(result.to_open_array(0, 19)))
  result.add body
  while result.len mod ALIGN != 0: result.add 0xFF

proc program_at(hal: var Hal, at: int, data: open_array[uint8]) =
  ## `data` at `at` (region-relative, erased there), a page at a time: bytes
  ## of a page before or after it are left as they are (0xFF programs nothing).
  var page: array[256, uint8]
  var o = at
  var k = 0
  while k < data.len:
    let pg = o div 256
    for b in page.mitems: b = 0xFF
    while k < data.len and o div 256 == pg:
      page[o mod 256] = data[k]
      inc o
      inc k
    hal.live_program(uint32(pg * 256), page)

proc reads_back(hal: Hal, at: int, data: open_array[uint8]): bool =
  let p = hal.live_ptr(uint32(at))
  for k, b in data:
    if p[k] != b: return false
  true

proc append(s: var LiveStore, hal: var Hal, half, at: int, key: uint32, kind: uint8,
            body: open_array[uint8]): int =
  ## One record at `at` in `half`; its length, or -1 if it didn't read back.
  let r = record(s.next_seq, key, kind, body)
  inc s.next_seq
  let o = half * hal.half_len + at
  hal.program_at(o, r)
  inc s.writes
  if not hal.reads_back(o, r): return -1
  r.len

proc note(s: var LiveStore, key, seq_no: uint32, at, len: int, kind: uint8) =
  let e = LiveEntry(key: key, seq: seq_no, at: at, len: len, kind: kind)
  for x in s.entries.mitems:
    if x.key == key:
      x = e
      return
  s.entries.add e

proc put*(s: var LiveStore, hal: var Hal, key: uint32, kind: uint8, body: open_array[uint8],
          wanted: open_array[uint32]): bool =
  ## Rig `key`'s state is now `body` (`KIND_DROP`: it has none). On to the end of
  ## the active half if it fits; else the log moves to the other half, keeping
  ## the latest state of the rigs in `wanted` (in its order, while they fill no
  ## more than half of it). False: not written (no region, or it didn't read back).
  s.failed = false
  if hal.live_len == 0 or body.len > LIVE_BODY_MAX: return false
  if kind == KIND_DROP and s.entry(key) < 0: return true     # (nothing kept of it)
  let hl = hal.half_len
  let need = aligned(HEAD_LEN + body.len)
  if s.half >= 0 and s.wp + need <= hl:
    let sq = s.next_seq
    let n = s.append(hal, s.half, s.wp, key, kind, body)
    if n < 0:
      s.failed = true
      s.wp += need                  # (whatever's there now isn't erased)
      return false
    s.note(key, sq, s.half * hl + s.wp, body.len, kind)
    s.wp += n
    inc s.saves
    return true
  # Into the other half: erased, the new record, the rigs kept, then the seal.
  let old = s.half
  let to = if old >= 0: 1 - old elif s.top_half >= 0: 1 - s.top_half else: 0
  let base = to * hl
  var sector = 0
  while sector < hl:
    hal.live_erase(uint32(base + sector), SECTOR_LEN)
    sector += int(SECTOR_LEN)
  var entries: seq[LiveEntry]
  var at = 0
  let seal_len = aligned(HEAD_LEN + 4)
  if kind == KIND_STATE:
    let sq = s.next_seq
    let n = s.append(hal, to, at, key, kind, body)
    if n < 0:
      s.failed = true
      return false
    entries.add LiveEntry(key: key, seq: sq, at: base + at, len: body.len, kind: kind)
    at += n
  if old >= 0:
    let budget = hl div 2
    for w in wanted:
      if w == key: continue
      let k = s.entry(w)
      if k < 0: continue
      let e = s.entries[k]
      let len = aligned(HEAD_LEN + e.len)
      if at + len > budget or at + len + seal_len > hl: continue
      let b = s.body(hal, k)
      let sq = s.next_seq
      let n = s.append(hal, to, at, w, KIND_STATE, b)
      if n < 0:
        s.failed = true
        return false
      entries.add LiveEntry(key: w, seq: sq, at: base + at, len: e.len, kind: KIND_STATE)
      at += n
  var id: seq[uint8]
  id.put_u32(hal.build_id)
  let n = s.append(hal, to, at, 0, KIND_SEAL, id)
  if n < 0:
    s.failed = true
    return false
  s.half = to
  s.top_half = to
  s.wp = at + n
  s.entries = entries
  inc s.saves
  true

# --- a rig's state, as a record's body ---------------------------------------------
#
#   u8 LIVE_FORMAT
#   the standard controls: u32 page (0: none), u32 encoder sig, i16 its value,
#     u32 push sig, u8 on, u8 n pedals x (u32 sig, u8 on),
#     u16 n switches x (u32 page, u8 index, u32 sig, u8 on, i8 led)
#   the program's knobs: u16 n x (u16 channel, u8 cc, i16 value)
#   its memories: u16 n x (u32 id, u8 type, i32 value: an option's name hashed)
#   its snapshots: u8 n x (u8 count, count x u32 id, u8 slots, u8 stored,
#     count x slots x (u8 type, i32 value))
#
# Each list stops where the body would pass LIVE_BODY_MAX (the rest of that
# rig's state isn't kept: it starts as the rig has it).

proc put_u16(b: var seq[uint8], v: int) =
  b.add uint8(v and 0xFF)
  b.add uint8((v shr 8) and 0xFF)

proc put_i32(b: var seq[uint8], v: int) = b.put_u32(cast[uint32](int32(v)))

proc put_value(b: var seq[uint8], v: KeptValue) =
  b.add uint8(ord(v.ty))
  b.put_i32(if v.ty == ST_ENUM: int(cast[int32](v.option)) else: int(v.n))

proc encode*(st: LiveState): seq[uint8] =
  template room(n: int): bool = result.len + n <= LIVE_BODY_MAX
  result.add LIVE_FORMAT
  let e = st.engine
  result.put_u32(e.page)
  result.put_u32(e.enc_sig)
  result.put_u16(e.enc)
  result.put_u32(e.push_sig)
  result.add uint8(ord(e.push_on))
  result.add uint8(min(e.exps.len, 8))
  for j in 0 ..< min(e.exps.len, 8):
    result.put_u32(e.exps[j].sig)
    result.add uint8(ord(e.exps[j].on))
  var at = result.len
  result.put_u16(0)
  var n = 0
  for x in e.switches:
    if not room(11 + 2 + 2 + 1): break
    result.put_u32(x.page)
    result.add uint8(x.index)
    result.put_u32(x.sig)
    result.add uint8(ord(x.on))
    result.add cast[uint8](int8(x.led.clamp(-128, 127)))
    inc n
  result[at] = uint8(n and 0xFF); result[at + 1] = uint8(n shr 8)
  let k = st.kept
  at = result.len
  result.put_u16(0)
  n = 0
  for p in k.params:
    if not room(5 + 2 + 1): break
    result.put_u16(p.channel)
    result.add uint8(p.cc)
    result.put_u16(p.value)
    inc n
  result[at] = uint8(n and 0xFF); result[at + 1] = uint8(n shr 8)
  at = result.len
  result.put_u16(0)
  n = 0
  for m in k.memories:
    if not room(9 + 1): break
    result.put_u32(m.id)
    result.put_value(m.v)
    inc n
  result[at] = uint8(n and 0xFF); result[at + 1] = uint8(n shr 8)
  at = result.len
  result.add 0
  n = 0
  for sn in k.snapshots:
    let size = 1 + 4 * sn.ids.len + 2 + 5 * sn.values.len
    if n == 255 or not room(size) or sn.ids.len > 255: break
    result.add uint8(sn.ids.len)
    for id in sn.ids: result.put_u32(id)
    result.add uint8(sn.slots)
    result.add sn.stored
    for x in 0 ..< sn.values.len: result.put_value(sn.value(x))   # (each with its type, as it was)
    inc n
  result[at] = uint8(n)

type Reader = object
  b: ptr UncheckedArray[uint8]
  len, i: int
  ok: bool

proc need(r: var Reader, n: int): bool =
  if r.i + n > r.len: r.ok = false
  r.ok

proc u8(r: var Reader): int =
  if not r.need(1): return 0
  result = int(r.b[r.i])
  inc r.i

proc u16(r: var Reader): int =
  if not r.need(2): return 0
  result = int(r.b[r.i]) or (int(r.b[r.i + 1]) shl 8)
  r.i += 2

proc i16(r: var Reader): int =
  let v = r.u16()
  if v >= 0x8000: v - 0x10000 else: v

proc u32(r: var Reader): uint32 =
  if not r.need(4): return 0
  for k in 0 .. 3: result = result or (uint32(r.b[r.i + k]) shl (8 * k))
  r.i += 4

proc value(r: var Reader): KeptValue =
  let t = r.u8()
  let v = r.u32()
  if t > ord(high(StateType)):
    r.ok = false
    return
  result.ty = StateType(t)
  if result.ty == ST_ENUM: result.option = v else: result.n = cast[int32](v)

proc decode*(b: open_array[uint8], st: var LiveState): bool =
  ## A record's body as a rig's state; false if it isn't one (another layout).
  if b.len == 0: return false
  var r = Reader(b: cast[ptr UncheckedArray[uint8]](unsafe_addr b[0]), len: b.len, ok: true)
  if r.u8() != int(LIVE_FORMAT): return false
  st = LiveState()
  st.engine.page = r.u32()
  st.engine.enc_sig = r.u32()
  st.engine.enc = r.i16()
  st.engine.push_sig = r.u32()
  st.engine.push_on = r.u8() != 0
  for j in 0 ..< r.u8():
    let sig = r.u32()
    st.engine.exps.add (sig, r.u8() != 0)
  for j in 0 ..< r.u16():
    if not r.ok: break
    var x: SwitchLive
    x.page = r.u32()
    x.index = r.u8()
    x.sig = r.u32()
    x.on = r.u8() != 0
    x.led = int(cast[int8](uint8(r.u8())))
    st.engine.switches.add x
  for j in 0 ..< r.u16():
    if not r.ok: break
    var p: KeptParam
    p.channel = r.u16()
    p.cc = r.u8()
    p.value = r.i16()
    st.kept.params.add p
  for j in 0 ..< r.u16():
    if not r.ok: break
    var m: KeptMemory
    m.id = r.u32()
    m.v = r.value()
    st.kept.memories.add m
  for j in 0 ..< r.u8():
    if not r.ok: break
    var sn: KeptSnapshot
    let c = r.u8()
    for x in 0 ..< c: sn.ids.add r.u32()
    sn.slots = r.u8()
    sn.stored = uint8(r.u8())
    sn.types = new_seq[StateType](c)
    for x in 0 ..< c * sn.slots:
      if not r.ok: break
      let v = r.value()
      if x < c: sn.types[x] = v.ty
      elif v.ty != sn.types[x mod c]: r.ok = false      # (a memory's type is its own in every slot)
      sn.values.add v.raw
    st.kept.snapshots.add sn
  r.ok and r.i == b.len
