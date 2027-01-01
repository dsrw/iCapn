## The config in its binary form: what the pedal stores in flash and what
## travels over SysEx (target 2, SYSEX.md). The pedal never handles JSON
## config; the editor and the tools convert (`config_json`).
##
## A blob is
##
##   "ICB" | format (1 byte) | layout (4 bytes, LE) | records | CRC-32 (4, LE)
##
## and each record is a tag (1 byte), its length (a varint) and its body: the
## system settings, each switch in order, the encoder, the push, each pedal in
## order, the palette, the rig's pages (if any: each page's id and name, then
## the records its paged switches have there, by switch, page 0's being the
## switches'), the MIDI learn list (if any) and the advanced source (if any,
## UNIFIED-CONFIG.md: kept as bytes, only hashed here). It's read
## straight into a `Config` a record at a time: no text or tree in between.
##
## A record's body is its object's fields in declaration order (`fieldPairs`):
## bools a byte, numbers and enums varints (signed ones zigzagged), strings and
## lists a count then their items. `layout` is a hash of those types (their
## fields' names and types), so a blob from a build with other ones is refused
## rather than misread: change a type and the format changes with it. There's
## no compatibility across formats (before v1).
##
## Decoding is total and bounded: a blob that's broken (its CRC, a record
## running past its length, a count larger than what's left) or a switch with
## more than MAX_EXTRA_MESSAGES extra messages either way (what the pedal's
## menus edit: more is the program's) changes nothing and says so; values out of range are brought in range, as a hand-edited
## JSON file's were.

import ./core
import ./models/[config, controls, palette, midi, learn]
import ./dfu/crc32
import ./jack_input
from ./rules/program import fnv_add, FNV_BASIS

const
  MAX_SWITCH_RECORDS = 64  ## the most switches a page's records name
  CONFIG_FORMAT* = 2'u8   ## the blob's format; `layout` says the rest (2: a jack's calibration
                          ## in the ADC's 12-bit counts, FIRMWARE-CHANGES 116)
  CONFIG_MAGIC = "ICB"
  HEAD_LEN = 8            ## magic, format, layout
  TRAIL_LEN = 4           ## the CRC

type
  RecordTag = enum
    REC_NONE, REC_SYSTEM, REC_SWITCH, REC_ENCODER, REC_PUSH, REC_EXPRESSION,
    REC_PALETTE, REC_LEARN, REC_SOURCE,
    REC_PAGE,          ## a page: its id and name
    REC_PAGE_SWITCH    ## a paged switch's record on the page before it (not page 0)

  PageHead = object
    id, name: string

  PageSwitch = object
    index: int
    sw: Switch

# --- the types' layout -------------------------------------------------------------

proc layout_of[T](x: T): string =
  ## The shape of T as text: field names, types, enum sizes (at compile time).
  when T is object:
    result = "{"
    for name, f in x.field_pairs: result.add name & ":" & layout_of(f) & ","
    result.add "}"
  elif T is seq:
    var e: typeof(x[0])
    "[" & layout_of(e) & "]"
  elif T is enum: $T & "(" & $ord(high(T)) & ")"
  else: $T

const CONFIG_LAYOUT* = block:
  ## A hash of the record types: a blob from a build with other ones is refused.
  var h = FNV_BASIS
  h.fnv_add(layout_of(default(SystemConfig)))
  h.fnv_add(layout_of(default(Switch)))
  h.fnv_add(layout_of(default(Encoder)))
  h.fnv_add(layout_of(default(Push)))
  h.fnv_add(layout_of(default(Expression)))
  h.fnv_add(layout_of(default(Palette)))
  h.fnv_add(layout_of(default(PageHead)))
  h.fnv_add(layout_of(default(PageSwitch)))
  h.fnv_add("learn:string,source:bytes")
  h

# --- normalizing ---------------------------------------------------------------
# What's kept of a control (as the JSON form kept it): an advanced one keeps
# only its label (the program runs it), a pad keeps only its pad, and a PC
# sends no second data byte.

proc normal(m: MidiMsg): MidiMsg =
  result = m
  result.channel = clamp(m.channel, 1, 16)
  if m.kind == MIDI_REALTIME:
    result.data1 = clamp(m.data1, 0xFA'u8, 0xFC'u8)
    result.data2 = 0
    return
  result.data1 = min(m.data1, 127)
  result.data2 = if m.kind == MIDI_PROGRAM_CHANGE: 0 else: min(m.data2, 127)

proc normal(s: Switch, i: int): Switch =
  let d = default_switch(uint8((i + 1) and 0x7F))
  if s.advanced:
    result = d
    result.label = s.label
    result.advanced = true
    return
  if s.send_mode in QUIET_MODES:
    # What a page, tuner or Tap tempo switch has: its label, colors (flashing with the
    # tempo or not) and (Go to page) its page.
    result = d
    result.label = s.label
    result.paged = s.paged
    result.send_mode = s.send_mode
    result.to_page = (if s.send_mode == SEND_GO_PAGE: clamp(s.to_page, 0, MAX_PAGES - 1) else: 0)
    result.color = clamp(s.color, 0, PALETTE_MAX_INDEX)
    result.on_level = clamp(s.on_level, 0, 100)
    result.off_color = clamp(s.off_color, 0, PALETTE_MAX_INDEX)
    result.off_level = clamp(s.off_level, -1, 100)
    result.tempo_light = s.tempo_light
    return
  if s.send_mode == SEND_PAD:
    result = d
    result.label = s.label
    result.paged = s.paged
    result.send_mode = SEND_PAD
    result.channel = clamp(s.channel, 1, 16)
    result.pad = pad_addr(s.pad.bank_b, s.pad.index)
    return
  result = s
  result.pad = d.pad
  result.to_page = 0
  result.group = (if s.send_mode in {SEND_TOGGLE, SEND_MOMENTARY}: clamp(s.group, 0, MAX_SWITCH_GROUPS) else: 0)
  result.channel = clamp(s.channel, 1, 16)
  result.cc = min(s.cc, 127)
  result.on_value = min(s.on_value, 127)
  result.off_value = min(s.off_value, 127)
  for m in result.on_messages.mitems: m = normal(m)
  for m in result.off_messages.mitems: m = normal(m)
  result.color = clamp(s.color, 0, PALETTE_MAX_INDEX)
  result.on_level = clamp(s.on_level, 0, 100)
  result.off_color = clamp(s.off_color, 0, PALETTE_MAX_INDEX)
  result.off_level = clamp(s.off_level, -1, 100)
  result.tempo_light = s.tempo_light and s.send_mode != SEND_DISABLED

proc normal(e: Encoder): Encoder =
  if e.advanced:
    result = default_encoder()
    result.advanced = true
    return
  result = e
  result.channel = clamp(e.channel, 1, 16)
  result.cc = min(e.cc, 127)
  result.min = clamp(e.min, 0, 127)
  result.max = clamp(e.max, 0, 127)
  result.init = clamp(e.init, 0, 127)

proc normal(p: Push): Push =
  result = p
  result.channel = clamp(p.channel, 1, 16)
  result.cc = min(p.cc, 127)

proc normal(e: Expression, j: int): Expression =
  if e.advanced:
    result = default_expression(uint8(25 + j), EXP_CONTINUOUS)
    result.advanced = true
  else:
    result = e
  result.curve = e.curve                  # (the program reads it curved too)
  # (its calibration: the pedal's own, whoever runs it; one that can't be is the full range)
  (result.cal_min, result.cal_max) = (e.cal_min, e.cal_max)
  if not valid_calibration(e.cal_min, e.cal_max): (result.cal_min, result.cal_max) = (0, JACK_FULL)
  if e.advanced: return
  result.channel = clamp(e.channel, 1, 16)
  result.cc = min(e.cc, 127)
  result.min = clamp(e.min, 0, 127)
  result.max = clamp(e.max, 0, 127)

proc normal(s: SystemConfig): SystemConfig =
  result = s
  trim_group_names(result.group_names)
  result.off_level = clamp(s.off_level, 0, 100)
  result.brightness = clamp(s.brightness, 0, 100)
  result.max_brightness = clamp(s.max_brightness, 0, 100)
  result.min_brightness = clamp(s.min_brightness, 0, 100)
  result.radio_id = clamp(s.radio_id, 0, 255)
  result.tempo = clamp(s.tempo, MIN_BPM, MAX_BPM)
  for m in result.boot_message.mitems: m = normal(m)

proc normal(p: Palette): Palette =
  result = p
  if result.colors.len > PALETTE_MAX_INDEX: result.colors.set_len(PALETTE_MAX_INDEX)
  if result.colors.len == 0: result = default_palette()

# --- writing -------------------------------------------------------------------

type FnvSink = object
  ## Where `put` writes to make a hash (FNV-1a) instead of bytes: no buffer.
  h: uint32

proc add(o: var FnvSink, c: char) {.inline.} =
  o.h = (o.h xor uint32(ord(c))) * 16777619'u32

proc add(o: var FnvSink, s: open_array[char]) =
  for c in s: o.add c

proc put_u[O](o: var O, v: uint32) =
  var v = v
  while v >= 0x80'u32:
    o.add char((v and 0x7F'u32) or 0x80'u32)
    v = v shr 7
  o.add char(v)

proc put[O, T](o: var O, x: T) =
  ## `x` in its binary form, onto `o`: a string, or a hash (`FnvSink`).
  when T is bool: o.add char(ord(x))
  elif T is enum: o.put_u(uint32(ord(x)))
  elif T is SomeUnsignedInt: o.put_u(uint32(x))
  elif T is SomeSignedInt:       # zigzag: small negatives stay short
    if x >= 0: o.put_u(uint32(x) * 2)
    else: o.put_u(uint32(-(x + 1)) * 2 + 1)
  elif T is string:
    o.put_u(uint32(x.len))
    o.add x
  elif T is seq:
    o.put_u(uint32(x.len))
    for e in x: o.put(e)
  elif T is object:
    for f in x.fields: o.put(f)
  else: {.error: "no binary form for " & $T.}

type BlobSink = object
  ## Where a blob goes as it's made: kept (`keep`), or only measured, its CRC
  ## and its FNV-1a taken (for INFO and the rig's fingerprint: no copy made).
  keep: bool
  data: string
  len: int
  crc: uint32
  fnv: uint32
  stored: uint32                 ## the CRC the blob ends with (of all before it)
  to: proc (ctx: pointer, s: open_array[char]) {.nimcall.} ## or handed on as it's made
  ctx: pointer
  hold: bool                     ## kept, but not the advanced source's bytes...
  held_at: int                   ## ...which go here (-1: none)

proc init(_: type BlobSink, keep: bool): BlobSink =
  BlobSink(keep: keep, crc: CRC32_INIT, fnv: FNV_BASIS, held_at: -1)

proc emit(o: var BlobSink, s: open_array[char]) =
  for ch in s:
    o.crc = crc32_update(o.crc, [uint8(ord(ch))])
  o.fnv.fnv_add(s)
  o.len += s.len
  if o.keep:
    for ch in s: o.data.add ch
  if o.to != nil: o.to(o.ctx, s)

proc record(o: var BlobSink, tag: RecordTag, body: open_array[char]) =
  var head = ""
  head.add char(ord(tag))
  head.put_u(uint32(body.len))
  o.emit(head)
  if o.hold and tag == REC_SOURCE:           # (counted, not kept: `config_blob_around_source`)
    o.keep = false
    o.emit(body)
    o.keep = true
    o.held_at = o.data.len
  else: o.emit(body)

proc write_blob(c: Config, o: var BlobSink) =
  var head = CONFIG_MAGIC
  head.add char(CONFIG_FORMAT)
  for k in 0 .. 3: head.add char((CONFIG_LAYOUT shr (8 * k)) and 0xFF'u32)
  o.emit(head)
  var body = ""
  template rec(tag: RecordTag, x: typed) =
    body.set_len(0)
    body.put(x)
    o.record(tag, body)
  rec(REC_SYSTEM, normal(c.system))
  for i, s in c.switches: rec(REC_SWITCH, normal(s, i))
  rec(REC_ENCODER, normal(c.encoder))
  rec(REC_PUSH, normal(c.push))
  for j, e in c.expression: rec(REC_EXPRESSION, normal(e, j))
  rec(REC_PALETTE, normal(c.palette))
  for p, pg in c.pages:
    if p >= MAX_PAGES: break
    rec(REC_PAGE, PageHead(id: pg.id, name: pg.name))
    if p == 0 or c.pages.len < 2: continue
    for i in 0 ..< min(c.switches.len, pg.switches.len):
      if c.switches[i].paged and not c.switches[i].advanced:
        var x = normal(pg.switches[i], i)
        x.paged = true
        rec(REC_PAGE_SWITCH, PageSwitch(index: i, sw: x))
  if c.learn.len > 0 and c.learn.len <= LEARN_TEXT_MAX:
    o.record(REC_LEARN, c.learn)
  if c.source_len > 0:
    when nimvm: o.record(REC_SOURCE, c.advanced_src)   # (a config made at compile time)
    else: o.record(REC_SOURCE, c.source_bytes)        # (from where it is, RAM or flash: no copy)
  let crc = crc32_finish(o.crc)
  o.stored = crc
  var trail = ""
  for k in 0 .. 3: trail.add char((crc shr (8 * k)) and 0xFF'u32)
  o.emit(trail)

proc config_blob*(c: Config): string =
  ## The config as the pedal stores and sends it.
  var n = BlobSink.init(keep = false)
  write_blob(c, n)
  var o = BlobSink.init(keep = true)
  o.data = new_string_of_cap(n.len)   # its size first: grown as it's made, a 16 KB
  write_blob(c, o)                    # one would be copied as it went, and could
  move o.data                         # take half as much again (the heap is small)

when not defined(js):
  proc config_blob_around_source*(c: Config, room = 0): tuple[blob: string, at: int] =
    ## `config_blob(c)` without its advanced source's bytes, which belong at
    ## `at` (-1: none), `room` bytes left at its start for the caller: the
    ## blob in pieces, the source where it is (read in place, as `deflate`
    ## does: a big rig's source isn't copied).
    var n = BlobSink.init(keep = false)
    write_blob(c, n)
    var o = BlobSink.init(keep = true)
    o.hold = true
    o.data = new_string_of_cap(room + n.len - c.source_len)
    o.data.set_len(room)
    write_blob(c, o)
    (move o.data, (if o.held_at < 0: -1 else: o.held_at))

proc blob_size_crc*(c: Config): tuple[len: int, crc: uint32] =
  ## `config_blob(c)`'s length and the CRC-32 it ends with (of the blob before
  ## it), without making it (INFO). (Not the CRC of the whole blob: over its own
  ## CRC that's always CRC-32's residue, 0x2144DF1C.)
  var o = BlobSink.init(keep = false)
  write_blob(c, o)
  (o.len, o.stored)

proc blob_len_fnv*(c: Config): tuple[len: int, fnv: uint32] =
  ## `config_blob(c)`'s length and FNV-1a, without making it.
  var o = BlobSink.init(keep = false)
  write_blob(c, o)
  (o.len, o.fnv)

proc config_blob_to*(c: Config, ctx: pointer,
                     to: proc (ctx: pointer, s: open_array[char]) {.nimcall.}) =
  ## `config_blob(c)`, handed to `to` a piece at a time as it's made (no copy
  ## of the whole: the mirror's recorder writes it straight into its ring).
  var o = BlobSink.init(keep = false)
  o.to = to
  o.ctx = ctx
  write_blob(c, o)

proc blob_fnv*(c: Config): uint32 =
  ## FNV-1a over `config_blob(c)`, without making it (the rig's fingerprint).
  var o = BlobSink.init(keep = false)
  write_blob(c, o)
  o.fnv

proc fingerprint*(c: Config): uint32 =
  ## What `==` compares, as a hash: a config's "has it changed?" without a
  ## second copy of it (a rig with pages can be tens of KB; the heap is
  ## small). FNV-1a over its fields in their binary form (`put`, as a blob's
  ## records are written, but as they are: not normalized, nothing framed),
  ## hashed as they're written: no buffer, and no code of its own.
  var o = FnvSink(h: FNV_BASIS)
  o.put(c.system)
  o.put(c.switches)
  o.put(c.pages)
  o.put(c.encoder)
  o.put(c.push)
  o.put(c.expression)
  o.put(c.palette)
  o.put(c.learn)
  o.put(c.source_withheld)              # (a stand-in isn't the text)
  o.put_u(uint32(c.source_len))
  o.add(c.source_bytes)
  o.h

# --- reading -------------------------------------------------------------------

type Reader = object
  ## Where a read is in a blob (passed alongside: not copied) and whether it
  ## went wrong.
  i, stop: int
  bad: bool

proc get_u(r: var Reader, s: open_array[char]): uint32 =
  var shift = 0
  while true:
    if r.i >= r.stop or shift > 28:
      r.bad = true
      return 0
    let b = uint32(ord(s[r.i]))
    inc r.i
    result = result or ((b and 0x7F'u32) shl shift)
    if b < 0x80'u32: return
    shift += 7

proc get[T](r: var Reader, s: open_array[char], x: var T) =
  if r.bad: return
  when T is bool:
    let v = r.get_u(s)
    if v > 1: r.bad = true
    x = v == 1
  elif T is enum:
    let v = r.get_u(s)
    if v > uint32(ord(high(T))): r.bad = true
    else: x = T(int(v))
  elif T is SomeUnsignedInt:
    let v = r.get_u(s)
    when sizeof(T) < 4:
      if v > uint32(high(T)): r.bad = true
      else: x = T(v)
    else: x = T(v)
  elif T is SomeSignedInt:
    let v = r.get_u(s)
    x = if (v and 1'u32) == 0: T(v shr 1) else: -T(v shr 1) - 1
  elif T is string:
    let n = int(r.get_u(s))
    if r.bad or n > r.stop - r.i:
      r.bad = true
      return
    x = new_string(n)
    for k in 0 ..< n: x[k] = s[r.i + k]
    r.i += n
  elif T is seq:
    let n = int(r.get_u(s))
    if r.bad or n > r.stop - r.i:      # (each item takes a byte at least)
      r.bad = true
      return
    x = new_seq[typeof(x[0])](n)
    for k in 0 ..< n: r.get(s, x[k])
  elif T is object:
    for f in x.fields: r.get(s, f)
  else: {.error: "no binary form for " & $T.}

type BlobRecord = tuple[tag: RecordTag, at, len: int]

proc records(s: open_array[char]): tuple[recs: seq[BlobRecord], ok: bool] =
  ## Where a blob's records are, after checking its header, its framing and
  ## its CRC (found in place: nothing copied).
  if s.len < HEAD_LEN + TRAIL_LEN: return
  for k in 0 ..< CONFIG_MAGIC.len:
    if s[k] != CONFIG_MAGIC[k]: return
  if uint8(ord(s[3])) != CONFIG_FORMAT: return
  var layout = 0'u32
  for k in 0 .. 3: layout = layout or (uint32(ord(s[4 + k])) shl (8 * k))
  if layout != CONFIG_LAYOUT: return
  let body_end = s.len - TRAIL_LEN
  var crc = CRC32_INIT
  for k in 0 ..< body_end: crc = crc32_update(crc, [uint8(ord(s[k]))])
  var want = 0'u32
  for k in 0 .. 3: want = want or (uint32(ord(s[body_end + k])) shl (8 * k))
  if crc32_finish(crc) != want: return
  var r = Reader(i: HEAD_LEN, stop: body_end)
  while r.i < body_end:
    let tag = uint8(ord(s[r.i]))
    inc r.i
    let n = int(r.get_u(s))
    if r.bad or tag == 0 or tag > uint8(ord(high(RecordTag))) or n > body_end - r.i: return
    result.recs.add (RecordTag(tag), r.i, n)
    r.i += n
  result.ok = true

proc config_blob_valid*(s: open_array[char]): bool =
  ## A blob from outside (an upload) that this build reads: its header, CRC
  ## and records all whole, each record read to exactly its end, and the parts
  ## a config needs there.
  let (recs, ok) = records(s)
  if not ok: return false
  var seen: set[RecordTag]
  var pages, switches = 0
  proc standard(x: Switch): bool =
    ## What the pedal's menus can edit: one extra message each way at most.
    x.on_messages.len <= MAX_EXTRA_MESSAGES and x.off_messages.len <= MAX_EXTRA_MESSAGES
  for (tag, at, n) in recs:
    var r = Reader(i: at, stop: at + n)
    if tag == REC_SWITCH: inc switches
    template check(T: typedesc) =
      var x: T
      r.get(s, x)
    case tag
    of REC_SYSTEM: check(SystemConfig)
    of REC_SWITCH:
      var x: Switch
      r.get(s, x)
      if not x.standard: return false
    of REC_ENCODER: check(Encoder)
    of REC_PUSH: check(Push)
    of REC_EXPRESSION: check(Expression)
    of REC_PALETTE: check(Palette)
    of REC_PAGE:
      check(PageHead)
      inc pages
      if pages > MAX_PAGES: return false
    of REC_PAGE_SWITCH:
      var x: PageSwitch
      r.get(s, x)
      if pages < 2 or x.index notin 0 ..< switches or x.index >= MAX_SWITCH_RECORDS or
         not x.sw.standard: return false
    of REC_LEARN:
      if n > LEARN_TEXT_MAX: return false
      r.i = r.stop
    of REC_SOURCE: r.i = r.stop
    of REC_NONE: return false
    if r.bad or r.i != r.stop: return false
    seen.incl tag
  {REC_SYSTEM, REC_ENCODER, REC_PUSH, REC_PALETTE} <= seen

proc read_records(s: open_array[char], recs: seq[BlobRecord], into: var Config) =
  ## The records into `into` (all of it: a blob is a whole config).
  into.switches = @[]
  into.expression = @[]
  into.pages = @[]
  into.learn = ""
  for (tag, at, n) in recs:
    var r = Reader(i: at, stop: at + n)
    case tag
    of REC_SYSTEM:
      var x: SystemConfig
      r.get(s, x)
      into.system = normal(x)
    of REC_SWITCH:
      var x: Switch
      r.get(s, x)
      into.switches.add normal(x, into.switches.len)
    of REC_ENCODER:
      var x: Encoder
      r.get(s, x)
      into.encoder = normal(x)
    of REC_PUSH:
      var x: Push
      r.get(s, x)
      into.push = normal(x)
    of REC_EXPRESSION:
      var x: Expression
      r.get(s, x)
      into.expression.add normal(x, into.expression.len)
    of REC_PALETTE:
      var x: Palette
      r.get(s, x)
      into.palette = normal(x)
    of REC_PAGE:
      var x: PageHead
      r.get(s, x)
      into.pages.add Page(id: x.id, name: x.name)
    of REC_PAGE_SWITCH:
      var x: PageSwitch
      r.get(s, x)
      if into.pages.len >= 2 and x.index < into.switches.len:
        while into.pages[^1].switches.len <= x.index:
          into.pages[^1].switches.add default_switch(uint8(into.pages[^1].switches.len + 1))
        into.pages[^1].switches[x.index] = normal(x.sw, x.index)
        into.pages[^1].switches[x.index].paged = true
    of REC_LEARN:
      if n <= LEARN_TEXT_MAX:
        into.learn = new_string(n)
        for k in 0 ..< n: into.learn[k] = s[at + k]
    of REC_SOURCE, REC_NONE: discard
  if into.pages.len >= 2:
    into.pages[0].switches = @[]     # (the first page's records are the switches')
    into.fit_pages()
  else:
    for s in into.switches.mitems: s.paged = false   # (one page: no pages)

proc source_record(recs: seq[BlobRecord]): int =
  result = -1
  for k, rec in recs:
    if rec.tag == REC_SOURCE: result = k

proc load_config_blob*(blob: string, into: var Config): bool {.discardable.} =
  ## Read a blob into `into`. False, and `into` unchanged, if it's broken or
  ## from a build with another format (`config_blob_valid`).
  if not config_blob_valid(blob): return false
  let (recs, _) = records(blob)
  read_records(blob, recs, into)
  let k = source_record(recs)
  into.advanced_src = (if k < 0: "" else: blob[recs[k].at ..< recs[k].at + recs[k].len])
  true

proc take_config_blob*(blob: sink string, into: var Config): bool {.discardable.} =
  ## `load_config_blob`, for a blob that's no longer needed (an upload, what
  ## flash held): its advanced source is moved out of it in place, not copied,
  ## as it can be most of the blob and the heap is small.
  if not config_blob_valid(blob): return false
  let (recs, _) = records(blob)
  read_records(blob, recs, into)
  let k = source_record(recs)
  if k < 0:
    into.advanced_src = ""
  else:
    let (_, at, n) = recs[k]
    var text = move blob
    for i in 0 ..< n: text[i] = text[at + i]     # (down: it's after the rest)
    text.set_len(n)
    into.advanced_src = move text
  true

when not defined(js):
  proc load_view(s: open_array[char], base: ptr UncheckedArray[char], into: var Config): bool =
    if not config_blob_valid(s): return false
    let (recs, _) = records(s)
    read_records(s, recs, into)
    let k = source_record(recs)
    if k < 0: into.set_source_at(nil, 0)
    else: into.set_source_at(cast[ptr UncheckedArray[char]](addr base[recs[k].at]), recs[k].len)
    true

  proc load_config_in_place*(at: ptr UncheckedArray[char], n: int, into: var Config): bool =
    ## `load_config_blob` for a blob that stays where it is (in flash: the
    ## config's region, a saved rig): nothing's copied, and its
    ## advanced source is read there from now on (`source_in_flash`). It must
    ## stay there, unchanged, while the config holds it: core0 moves it before
    ## flash is written over (`io_core.save_config`).
    n > 0 and load_view(at.to_open_array(0, n - 1), at, into)

  proc source_span*(s: open_array[char]): tuple[at, len: int] =
    ## Where a blob's advanced source is in it ((0, 0): it has none, or it
    ## isn't a blob this build reads).
    let (recs, ok) = records(s)
    if not ok: return
    let k = source_record(recs)
    if k >= 0: result = (recs[k].at, recs[k].len)

proc blob_system*(s: open_array[char], into: var SystemConfig): bool =
  ## A blob's system settings (its name, which rig it is), read in place
  ## (a saved rig's, in flash): false if the blob isn't one this build reads.
  if not config_blob_valid(s): return false
  let (recs, _) = records(s)
  for (tag, at, n) in recs:
    if tag == REC_SYSTEM:
      var r = Reader(i: at, stop: at + n)
      var x: SystemConfig
      r.get(s, x)
      into = normal(x)
      return true
