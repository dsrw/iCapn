## Mirror mode's record stream (MIRROR.md): everything core1 takes from core0,
## pass by pass, so a second copy of core1 (the editor's, with no core0) can
## run the same passes and show the same screen.
##
## The recorder is `xcore`'s `rec_sink` in LM_RECORD: it encodes each take as
## core1 takes it, into `xcore.mirror_ring` (on the pedal: core0 sends it on as
## MIRROR frames, `sysex/mirror_tx`), a pass at a time. The player decodes them
## again for a copy in LM_REPLAY: each decoded pass is put in `xcore.pass_take`,
## and the copy runs its pass with the pass's clock (`PassTake.t`).
##
## Every byte is 7-bit, so the stream goes in SysEx frames as it is. A record
## is an opcode, then its fields:
##
##   0x00..0x3F       a pass that took nothing; the opcode is its dt (ms)
##   EMPTY dt         ...with a longer dt
##   PASS dt ... END  a pass that took something: its records, in between
##   INPUT, LOG       an input event, a log entry (field by field)
##   STATUS, REMOTE   the bytes that changed since the last one (runs)
##   CONFIG           an uploaded config: its fingerprint, and its blob unless
##                    this stream sent that config before
##   BOOT             the stream's start: core1's config at boot (as CONFIG,
##                    always with its blob) and the stream's layout
##   GAP              the stream broke (core0 puts it where core1 ran out of
##                    room): a mirror needs a new start
##
## Numbers are unsigned varints of 6 bits a byte (0x40: more follows); signed
## ones are zigzagged first. Raw bytes go 7 to 8 (a byte of their top bits,
## then the seven low halves), as SysEx data does elsewhere.

import ./[core, xcore, config_io, presets]
import ./models/config

const
  OpEmptyMax = 0x3F'u8   ## 0..this: an empty pass, dt = the opcode
  OP_PASS = 0x40'u8
  OP_END = 0x41'u8
  OP_EMPTY = 0x42'u8
  OP_INPUT = 0x43'u8
  OP_LOG = 0x44'u8
  OP_STATUS = 0x45'u8
  OP_REMOTE = 0x46'u8
  OP_CONFIG = 0x47'u8
  OP_BOOT = 0x48'u8
  OP_GAP* = 0x49'u8

  KnownConfigs = 4       ## configs a stream remembers sending (by fingerprint)
  BlobMax = 16 * 1024    ## the biggest config blob (its flash sector)
  StreamFormat = 1'u32   ## the stream's own version (in the layout hash)

type
  RecordKind* = enum
    ## What the stream's bytes went on (the recorder's counts).
    RK_PASS, RK_INPUT, RK_LOG, RK_STATUS, RK_REMOTE, RK_CONFIG, RK_BOOT

  Recorder* = object
    ring*: ptr ByteRing                       ## where it records (nil: `out_bytes`)
    out_bytes*: seq[uint8]                    ## without a ring: encoded, not yet taken
    bytes_by*: array[RecordKind, int]         ## every byte ever encoded, by kind
    passes*: int
    gapped*: bool                             ## the ring had no room: the stream broke
    written: int                              ## bytes encoded so far (counts)
    w, start: uint32                          ## ring: staged up to `w`, this pass's from `start`
    start_written: int                        ## `written` as this pass began
    over: bool                                ## ...past the room there was
    last_t: uint32
    pass_t: uint32                            ## the pass being recorded: its clock
    pass_open: bool                           ## ...and its PASS has been written (it took something)
    status_base: Status
    remote_base: Remote
    sent: array[KnownConfigs, uint32]         ## configs sent with their blob
    sent_n: int
    group: array[7, uint8]                    ## a config's bytes being packed 7 to 8
    group_n: int

  PlayItem* = enum
    PI_NONE    ## nothing whole yet: feed more
    PI_BOOT    ## the stream's start: `boot_cfg` is core1's first config
    PI_PASS    ## a pass, in `xcore.pass_take`
    PI_GAP     ## the stream broke on the pedal (no room): a mirror needs a new start
    PI_ERROR   ## the stream makes no sense here (a mirror needs a new start): `why`

  Player* = object
    buf: seq[uint8]
    pos: int
    last_t: uint32
    status_base: Status
    remote_base: Remote
    known: array[KnownConfigs, tuple[fnv: uint32, blob: string]]
    known_n: int
    errors*: int          ## configs whose fingerprint didn't match once rebuilt
    why*: string          ## PI_ERROR: what didn't make sense

# --- the layout the stream assumes -------------------------------------------------

proc names_hash[T](x: T): uint32 =
  result = 2166136261'u32
  for name, f in field_pairs(x):
    for ch in name: result = (result xor uint32(ord(ch))) * 16777619'u32

proc layout_into[T](h: var uint32, x: var T) =
  ## Its fields' names (hashed at compile time), and each one's offset and
  ## size as this build lays them out (STATUS and REMOTE go as raw bytes: both
  ## ends must agree).
  const names = names_hash(default(T))
  h = (h xor names) * 16777619'u32
  let base = cast[uint](addr x)
  for f in fields(x):
    h = (h xor (uint32(cast[uint](addr f) - base) or (uint32(sizeof(f)) shl 16))) * 16777619'u32
  h = (h xor uint32(sizeof(T))) * 16777619'u32

proc stream_layout*(): uint32 =
  ## A hash of the stream's format and the raw structs' layout (ARM and wasm
  ## must agree: MIRROR.md); the player refuses a stream from another.
  result = 2166136261'u32
  result = (result xor StreamFormat) * 16777619'u32
  result = (result xor ConfigLayout) * 16777619'u32
  var s: Status
  var r: Remote
  result.layout_into(s)
  result.layout_into(r)

# --- writing ----------------------------------------------------------------------

proc put(o: var Recorder, b: uint8) {.inline.} =
  ## A byte of the stream (or a marker for core0: the top bit set).
  inc o.written
  if o.ring == nil:
    o.out_bytes.add b
  elif o.ring[].ring_room(o.w) <= 1:    # (one byte kept for a gap's marker)
    o.over = true
  else:
    o.ring[].ring_stage(o.w, b)
    inc o.w

proc put_uv(o: var Recorder, v: uint64) =
  var v = v
  while v >= 0x40'u64:
    o.put uint8(0x40'u64 or (v and 0x3F'u64))
    v = v shr 6
  o.put uint8(v)

proc put_sv(o: var Recorder, v: int64) =
  o.put_uv(if v < 0: (uint64(not v) shl 1) or 1 else: uint64(v) shl 1)

proc put_packed(o: var Recorder, data: openArray[uint8]) =
  var i = 0
  while i < data.len:
    let n = min(7, data.len - i)
    var top = 0'u8
    for k in 0 ..< n: top = top or ((data[i + k] shr 7) shl k)
    o.put top
    for k in 0 ..< n: o.put(data[i + k] and 0x7F'u8)
    i += n

proc bytes_of[T](x: var T): ptr UncheckedArray[uint8] =
  cast[ptr UncheckedArray[uint8]](addr x)

iterator runs(a, b: ptr UncheckedArray[uint8], n: int): (int, int) =
  ## Where `b` differs from `a`: (start, stop) runs, gaps under 3 bytes inside.
  var i = 0
  while i < n:
    if a[i] == b[i]:
      inc i
      continue
    var j = i + 1
    var same = 0
    while j < n and same < 3:
      if a[j] == b[j]: inc same else: same = 0
      inc j
    let stop = j - same
    yield (i, stop)
    i = stop

proc put_delta[T](o: var Recorder, base: var T, cur: T) =
  ## The runs of bytes where `cur` differs from `base` (gaps under 3 bytes are
  ## sent rather than split), then `base` becomes `cur`. Plain data only.
  var cur = cur
  let a = bytes_of(base)
  let b = bytes_of(cur)
  var nruns = 0
  for _ in runs(a, b, sizeof(T)): inc nruns
  o.put_uv(uint64(nruns))
  var at = 0
  for (start, stop) in runs(a, b, sizeof(T)):
    o.put_uv(uint64(start - at))
    o.put_uv(uint64(stop - start))
    o.put_packed(b.to_open_array(start, stop - 1))
    at = stop
  base = cur

proc pack_group(o: var Recorder) =
  if o.group_n == 0: return
  var top = 0'u8
  for k in 0 ..< o.group_n: top = top or ((o.group[k] shr 7) shl k)
  o.put top
  for k in 0 ..< o.group_n: o.put(o.group[k] and 0x7F'u8)
  o.group_n = 0

proc blob_piece(ctx: pointer, s: openArray[char]) {.nimcall.} =
  let o = cast[ptr Recorder](ctx)
  for ch in s:
    o.group[o.group_n] = uint8(ord(ch))
    inc o.group_n
    if o.group_n == 7: o[].pack_group()

proc put_config(r: var Recorder, cfg: Config, always_blob: bool) =
  ## Core1's copies have no advanced source (a stand-in: `withhold`), so its
  ## blob is the config's records; it's written as it's made (no copy).
  if cfg.advanced_src.len > 0:           # (a config with its source: a test's)
    var c = cfg
    c.advanced_src = ""
    if cfg.source_withheld: c.withhold_source()
    r.put_config(c, always_blob)
    return
  let (n, fnv) = blob_len_fnv(cfg)
  r.put_uv(fnv)
  var known = false
  for k in 0 ..< min(r.sent_n, KnownConfigs):
    if r.sent[k] == fnv: known = true
  r.put(if cfg.source_withheld: 1 else: 0)
  if known and not always_blob:
    r.put 0
  else:
    r.put 1
    r.put_uv(uint64(n))
    r.group_n = 0
    config_blob_to(cfg, addr r, blob_piece)
    r.pack_group()
    if not known:
      r.sent[r.sent_n mod KnownConfigs] = fnv
      inc r.sent_n

# --- the recorder -----------------------------------------------------------------

proc unit_begin(r: var Recorder) =
  ## A pass (or a stream's start) begins: published whole at `unit_end`, or not at all.
  if r.ring != nil:
    r.start = r.ring[].ring_head
    r.w = r.start
    r.over = false

proc unit_end(r: var Recorder, since: int) =
  ## Publish what was staged since `unit_begin`; with no room for it, the
  ## stream breaks here (a gap's marker instead) and records nothing more.
  if r.ring == nil: return
  if r.over:
    r.written = since
    r.w = r.start
    r.ring[].ring_stage(r.w, RingGap)   # (room kept for it)
    inc r.w
    r.gapped = true
  r.ring[].ring_publish(r.w)

proc count(r: var Recorder, kind: RecordKind, since: int) =
  r.bytes_by[kind] += r.written - since

proc record_boot*(r: var Recorder, cfg: Config, t: uint32, epoch = 1'u8) =
  ## The stream's start: core1's config as it starts (`UiApp.init`'s).
  r.unit_begin()
  let at = r.written
  if r.ring != nil:
    r.put RingSegment
    r.put epoch
  r.put OP_BOOT
  r.put_uv(t)
  r.put_uv(stream_layout())
  r.last_t = t
  r.put_config(cfg, always_blob = true)
  r.unit_end(at)
  r.count(RK_BOOT, at)

proc rec_begin*(r: var Recorder, t: uint32) =
  ## A pass starts (before it takes anything).
  r.unit_begin()
  r.pass_t = t
  r.pass_open = false
  r.start_written = r.written

proc open_pass(r: var Recorder) =
  if r.pass_open: return
  r.pass_open = true
  let at = r.written
  r.put OP_PASS
  r.put_uv(uint64(r.pass_t - r.last_t))
  r.count(RK_PASS, at)

proc rec_config*(r: var Recorder, cfg: Config) =
  r.open_pass()
  let at = r.written
  r.put OP_CONFIG
  r.put_config(cfg, always_blob = false)
  r.count(RK_CONFIG, at)

proc rec_remote*(r: var Recorder, rm: Remote) =
  r.open_pass()
  let at = r.written
  r.put OP_REMOTE
  r.put_delta(r.remote_base, rm)
  r.count(RK_REMOTE, at)

proc rec_log*(r: var Recorder, e: LogEntry) =
  r.open_pass()
  let at = r.written
  let ch = int(e.channel)
  r.put OP_LOG
  r.put uint8(ord(e.kind) shl 4 or ord(e.midi_kind))
  r.put uint8((e.data1 shr 7) or ((e.data2 shr 7) shl 1) or (uint8(min(ch, 31)) shl 2))
  if ch >= 31: r.put_uv(uint64(ch))
  r.put(e.data1 and 0x7F)
  r.put(e.data2 and 0x7F)
  r.put_sv(int64(e.ticks_ms) - int64(r.pass_t))
  r.count(RK_LOG, at)

proc rec_status*(r: var Recorder, s: Status) =
  r.open_pass()
  let at = r.written
  r.put OP_STATUS
  r.put_delta(r.status_base, s)
  r.count(RK_STATUS, at)

proc rec_input*(r: var Recorder, ev: InputEvent) =
  r.open_pass()
  let at = r.written
  r.put OP_INPUT
  r.put uint8(ord(ev.kind) or (ord(ev.down) shl 2))
  r.put_uv(uint64(ev.index))
  r.put_sv(ev.delta)
  r.put_sv(int64(ev.ticks_ms) - int64(r.pass_t))
  r.count(RK_INPUT, at)

proc rec_end*(r: var Recorder) =
  ## The pass ends: its records go out whole (or, with no room, the stream breaks).
  let at = r.written
  let dt = uint64(r.pass_t - r.last_t)
  if r.pass_open:
    r.put OP_END
  elif dt <= OpEmptyMax:
    r.put uint8(dt)
  else:
    r.put OP_EMPTY
    r.put_uv(dt)
  r.count(RK_PASS, at)
  r.last_t = r.pass_t
  inc r.passes
  r.unit_end(r.start_written)

proc record_pass*(r: var Recorder, p: PassTake) =
  ## A whole pass at once, in the order core1 takes things.
  r.rec_begin(p.t)
  if p.has_config: r.rec_config(p.config)
  if p.has_remote: r.rec_remote(p.remote)
  for e in p.logs: r.rec_log(e)
  if p.has_status: r.rec_status(p.status)
  for ev in p.inputs: r.rec_input(ev)
  r.rec_end()

static:
  assert ord(high(EventKind)) < 8 and ord(high(MidiKind)) < 16   # (LOG's first byte)
  assert ord(high(InputKind)) < 4                                 # (INPUT's)

# --- reading -------------------------------------------------------------------------

type Reader = object
  ok: bool
  at: int

proc get(p: Player, r: var Reader): uint8 =
  if r.at >= p.buf.len or (p.buf[r.at] and 0x80'u8) != 0:
    r.ok = false
    return 0
  result = p.buf[r.at]
  inc r.at

proc get_uv(p: Player, r: var Reader): uint64 =
  var shift = 0
  while r.ok:
    let b = p.get(r)
    result = result or (uint64(b and 0x3F'u8) shl shift)
    if (b and 0x40'u8) == 0: break
    shift += 6
    if shift > 60: r.ok = false

proc get_sv(p: Player, r: var Reader): int64 =
  let u = p.get_uv(r)
  if (u and 1) != 0: cast[int64](not (u shr 1)) else: cast[int64](u shr 1)

proc get_packed(p: Player, r: var Reader, into: var openArray[uint8]) =
  var i = 0
  while i < into.len and r.ok:
    let n = min(7, into.len - i)
    let top = p.get(r)
    for k in 0 ..< n: into[i + k] = p.get(r) or (((top shr k) and 1) shl 7)
    i += n

proc get_delta[T](p: Player, r: var Reader, base: var T) =
  let b = bytes_of(base)
  let runs = int(p.get_uv(r))
  var at = 0
  for _ in 0 ..< runs:
    if not r.ok: return
    at += int(p.get_uv(r))
    let n = int(p.get_uv(r))
    if at < 0 or n < 0 or at + n > sizeof(T):
      r.ok = false
      return
    p.get_packed(r, b.to_open_array(at, at + n - 1))
    at += n

proc get_config(p: var Player, r: var Reader, cfg: var Config): bool =
  ## False (and `r.ok`) if it's not all here; false with `r.ok` if it doesn't fit.
  let fnv = uint32(p.get_uv(r))
  let withheld = p.get(r) == 1
  let has_blob = p.get(r) == 1
  var blob = ""
  if has_blob:
    let n = int(p.get_uv(r))
    if not r.ok or n > BlobMax: return false
    var bytes = new_seq[uint8](n)
    p.get_packed(r, bytes)
    if not r.ok: return false
    blob = new_string(n)
    for i in 0 ..< n: blob[i] = char(bytes[i])
  if not r.ok: return false
  if not has_blob:
    var found = false
    for k in 0 ..< min(p.known_n, KnownConfigs):
      if p.known[k].fnv == fnv:
        blob = p.known[k].blob
        found = true
    if not found: return false
  else:
    var have = false
    for k in 0 ..< min(p.known_n, KnownConfigs):
      if p.known[k].fnv == fnv: have = true
    if not have:
      p.known[p.known_n mod KnownConfigs] = (fnv, blob)
      inc p.known_n
  # As core0 would have it after a boot on this blob: the first-run rig, the
  # blob over it.
  cfg = clovis_comet()
  if not load_config_blob(blob, cfg): return false
  if withheld: cfg.withhold_source()
  var plain = cfg
  plain.advanced_src = ""
  if blob_fnv(plain) != fnv: inc p.errors
  true

proc feed*(p: var Player, bytes: openArray[uint8]) =
  if p.pos > 4096 and p.pos * 2 > p.buf.len:
    let keep = p.buf.len - p.pos
    for i in 0 ..< keep: p.buf[i] = p.buf[p.pos + i]
    p.buf.set_len(keep)
    p.pos = 0
  p.buf.add bytes

proc next*(p: var Player, boot_cfg: var Config): PlayItem =
  ## The next whole item in what's been fed. Takes nothing from an incomplete one.
  if p.pos >= p.buf.len: return PI_NONE
  var r = Reader(ok: true, at: p.pos)
  let op = p.get(r)
  if not r.ok: return PI_ERROR
  if op <= OpEmptyMax or op == OP_EMPTY:
    let dt = if op == OP_EMPTY: uint32(p.get_uv(r)) else: uint32(op)
    if not r.ok: return PI_NONE
    pass_take.t = p.last_t + dt
    pass_take.has_config = false
    pass_take.has_remote = false
    pass_take.has_status = false
    pass_take.logs.set_len(0)
    pass_take.inputs.set_len(0)
    p.last_t = pass_take.t
    p.pos = r.at
    return PI_PASS
  if op == OP_GAP:
    p.pos = r.at
    return PI_GAP
  if op == OP_BOOT:
    let t = uint32(p.get_uv(r))
    let layout = uint32(p.get_uv(r))
    if not r.ok: return PI_NONE
    if layout != stream_layout():
      p.why = "another layout"
      return PI_ERROR
    var cfg: Config
    if not p.get_config(r, cfg):
      p.why = "its config"
      return (if r.ok: PI_ERROR else: PI_NONE)
    p.last_t = t
    p.status_base = default(Status)
    p.remote_base = default(Remote)
    boot_cfg = cfg
    p.pos = r.at
    return PI_BOOT
  if op != OP_PASS:
    p.why = "a record it doesn't know"
    return PI_ERROR
  # A pass: decoded into copies, kept only once it's all here.
  var take = PassTake(t: p.last_t + uint32(p.get_uv(r)))
  var status_base = p.status_base
  var remote_base = p.remote_base
  while r.ok:
    let rec = p.get(r)
    if not r.ok: break
    case rec
    of OP_END: break
    of OP_CONFIG:
      if not p.get_config(r, take.config):
        p.why = "a config"
        return (if r.ok: PI_ERROR else: PI_NONE)
      take.has_config = true
    of OP_REMOTE:
      p.get_delta(r, remote_base)
      take.has_remote = true
      take.remote = remote_base
    of OP_STATUS:
      p.get_delta(r, status_base)
      take.has_status = true
      take.status = status_base
    of OP_LOG:
      let b1 = p.get(r)
      let b2 = p.get(r)
      var ch = int(b2 shr 2)
      if ch >= 31: ch = int(p.get_uv(r))
      var e = LogEntry(kind: EventKind(b1 shr 4), midi_kind: MidiKind(b1 and 0x0F),
                       channel: uint8(ch))
      e.data1 = p.get(r) or ((b2 and 1) shl 7)
      e.data2 = p.get(r) or (((b2 shr 1) and 1) shl 7)
      e.ticks_ms = cast[uint32](int64(take.t) + p.get_sv(r))
      take.logs.add e
    of OP_INPUT:
      let b1 = p.get(r)
      var ev = InputEvent(kind: InputKind(b1 and 3), down: (b1 and 4) != 0)
      ev.index = uint8(p.get_uv(r))
      ev.delta = cast[int16](p.get_sv(r))
      ev.ticks_ms = cast[uint32](int64(take.t) + p.get_sv(r))
      take.inputs.add ev
    else:
      p.why = "a record it doesn't know"
      return PI_ERROR
  if not r.ok: return PI_NONE
  p.status_base = status_base
  p.remote_base = remote_base
  p.last_t = take.t
  pass_take = move take
  p.pos = r.at
  PI_PASS

# --- recording core1 ---------------------------------------------------------------

var recorder*: Recorder   ## core1's, while LM_RECORD

proc rec_take(kind: TakeKind, data: pointer) {.nimcall.} =
  template r: untyped = recorder
  case kind
  of TK_BEGIN: r.rec_begin(cast[ptr uint32](data)[])
  of TK_CONFIG: r.rec_config(cast[ptr Config](data)[])
  of TK_REMOTE: r.rec_remote(cast[ptr Remote](data)[])
  of TK_LOG: r.rec_log(cast[ptr LogEntry](data)[])
  of TK_STATUS: r.rec_status(cast[ptr Status](data)[])
  of TK_INPUT: r.rec_input(cast[ptr InputEvent](data)[])
  of TK_END:
    r.rec_end()
    if r.gapped: link_mode = LM_LIVE    # (the stream broke: nothing more till a new one)

proc start_recording*(boot_cfg: Config, now: uint32, epoch = 1'u8) =
  ## From here on, every core1 pass is recorded into `mirror_ring` (after a
  ## BOOT with `boot_cfg`, the config core1 started with). Call before core1's
  ## first pass.
  recorder = Recorder(ring: addr mirror_ring)
  recorder.record_boot(boot_cfg, now, epoch)
  rec_sink = rec_take
  link_mode = if recorder.gapped: LM_LIVE else: LM_RECORD

proc read_ring*(r: var ByteRing, into: var seq[uint8]) =
  ## Everything waiting in a ring, as a mirror would get it: the stream's bytes,
  ## a gap's marker as GAP, a stream's start marker left out. (The host
  ## engine's harness; on the pedal, core0 sends them: `sysex/mirror_tx`.)
  var k = 0
  let n = r.ring_avail
  while k < n:
    let b = r.ring_peek(k)
    if b == RingSegment: k += 2
    elif b == RingGap:
      into.add OP_GAP
      inc k
    else:
      into.add b
      inc k
  r.ring_take(n)
