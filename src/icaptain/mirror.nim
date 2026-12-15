## Mirror mode's record stream (MIRROR.md): everything core1 takes from core0,
## pass by pass, so a second copy of core1 (the simulator, with no core0) can
## run the same passes and show the same screen.
##
## The recorder is `xcore`'s `pass_sink` in LM_RECORD: it encodes each pass as
## it ends. The player decodes them again for a copy in LM_REPLAY: each decoded
## pass is put in `xcore.pass_take`, and the copy runs its pass with the pass's
## clock (`PassTake.t`).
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
##   BOOT             core1's config at the start (as CONFIG, always with blob)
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

  KnownConfigs = 4       ## configs a stream remembers sending (by fingerprint)
  BlobMax = 16 * 1024    ## the biggest config blob (its flash sector)

type
  RecordKind* = enum
    ## What the stream's bytes went on (the recorder's counts).
    RK_PASS, RK_INPUT, RK_LOG, RK_STATUS, RK_REMOTE, RK_CONFIG, RK_BOOT

  Recorder* = object
    out_bytes*: seq[uint8]                    ## encoded, not yet taken
    bytes_by*: array[RecordKind, int]         ## every byte ever encoded, by kind
    passes*: int
    last_t: uint32
    status_base: Status
    remote_base: Remote
    sent: array[KnownConfigs, uint32]         ## configs sent with their blob
    sent_n: int

  PlayItem* = enum
    PI_NONE    ## nothing whole yet: feed more
    PI_BOOT    ## the stream's start: `boot_cfg` is core1's first config
    PI_PASS    ## a pass, in `xcore.pass_take`
    PI_ERROR   ## the stream makes no sense here (a mirror needs a new start)

  Player* = object
    buf: seq[uint8]
    pos: int
    last_t: uint32
    status_base: Status
    remote_base: Remote
    known: array[KnownConfigs, tuple[fnv: uint32, blob: string]]
    known_n: int
    errors*: int          ## configs whose fingerprint didn't match once rebuilt

# --- writing ----------------------------------------------------------------------

proc put(o: var seq[uint8], b: uint8) {.inline.} = o.add b

proc put_uv(o: var seq[uint8], v: uint64) =
  var v = v
  while v >= 0x40'u64:
    o.add uint8(0x40'u64 or (v and 0x3F'u64))
    v = v shr 6
  o.add uint8(v)

proc put_sv(o: var seq[uint8], v: int64) =
  o.put_uv(if v < 0: (uint64(not v) shl 1) or 1 else: uint64(v) shl 1)

proc put_packed(o: var seq[uint8], data: openArray[uint8]) =
  var i = 0
  while i < data.len:
    let n = min(7, data.len - i)
    var top = 0'u8
    for k in 0 ..< n: top = top or ((data[i + k] shr 7) shl k)
    o.add top
    for k in 0 ..< n: o.add(data[i + k] and 0x7F'u8)
    i += n

proc bytes_of[T](x: var T): ptr UncheckedArray[uint8] =
  cast[ptr UncheckedArray[uint8]](addr x)

proc put_delta[T](o: var seq[uint8], base: var T, cur: T) =
  ## The runs of bytes where `cur` differs from `base` (gaps under 3 bytes are
  ## sent rather than split), then `base` becomes `cur`. Plain data only.
  var cur = cur
  let a = bytes_of(base)
  let b = bytes_of(cur)
  var runs: seq[(int, int)]
  var i = 0
  while i < sizeof(T):
    if a[i] == b[i]:
      inc i
      continue
    var j = i + 1
    var same = 0
    while j < sizeof(T) and same < 3:
      if a[j] == b[j]: inc same else: same = 0
      inc j
    let stop = j - same
    runs.add (i, stop - i)
    i = stop
  o.put_uv(uint64(runs.len))
  var at = 0
  for (start, n) in runs:
    o.put_uv(uint64(start - at))
    o.put_uv(uint64(n))
    o.put_packed(b.to_open_array(start, start + n - 1))
    at = start + n
  base = cur

proc put_config(r: var Recorder, cfg: Config, always_blob: bool) =
  var c = cfg
  let withheld = c.source_withheld
  c.advanced_src = ""                    # (core1's copy has none: never in the stream)
  let blob = config_blob(c)
  let fnv = blob_fnv(c)
  r.out_bytes.put_uv(fnv)
  var known = false
  for k in 0 ..< min(r.sent_n, KnownConfigs):
    if r.sent[k] == fnv: known = true
  r.out_bytes.put(if withheld: 1 else: 0)
  if known and not always_blob:
    r.out_bytes.put 0
  else:
    r.out_bytes.put 1
    r.out_bytes.put_uv(uint64(blob.len))
    r.out_bytes.put_packed(blob.to_open_array_byte(0, blob.len - 1))
    if not known:
      r.sent[r.sent_n mod KnownConfigs] = fnv
      inc r.sent_n

# --- the recorder -----------------------------------------------------------------

proc count(r: var Recorder, kind: RecordKind, since: int) =
  r.bytes_by[kind] += r.out_bytes.len - since

proc record_boot*(r: var Recorder, cfg: Config, t: uint32) =
  ## The stream's start: core1's config as it starts (`UiApp.init`'s).
  let at = r.out_bytes.len
  r.out_bytes.put OP_BOOT
  r.out_bytes.put_uv(t)
  r.last_t = t
  r.put_config(cfg, always_blob = true)
  r.count(RK_BOOT, at)

proc record_pass*(r: var Recorder, p: PassTake) =
  let dt = uint64(p.t - r.last_t)
  r.last_t = p.t
  inc r.passes
  var at = r.out_bytes.len
  if not (p.has_config or p.has_remote or p.has_status or p.logs.len > 0 or p.inputs.len > 0):
    if dt <= OpEmptyMax: r.out_bytes.put uint8(dt)
    else:
      r.out_bytes.put OP_EMPTY
      r.out_bytes.put_uv(dt)
    r.count(RK_PASS, at)
    return
  r.out_bytes.put OP_PASS
  r.out_bytes.put_uv(dt)
  r.count(RK_PASS, at)
  # (in the order core1 takes them)
  if p.has_config:
    at = r.out_bytes.len
    r.out_bytes.put OP_CONFIG
    r.put_config(p.config, always_blob = false)
    r.count(RK_CONFIG, at)
  if p.has_remote:
    at = r.out_bytes.len
    r.out_bytes.put OP_REMOTE
    r.out_bytes.put_delta(r.remote_base, p.remote)
    r.count(RK_REMOTE, at)
  for e in p.logs:
    at = r.out_bytes.len
    let ch = int(e.channel)
    r.out_bytes.put OP_LOG
    r.out_bytes.put uint8(ord(e.kind) shl 4 or ord(e.midi_kind))
    r.out_bytes.put uint8((e.data1 shr 7) or ((e.data2 shr 7) shl 1) or (uint8(min(ch, 31)) shl 2))
    if ch >= 31: r.out_bytes.put_uv(uint64(ch))
    r.out_bytes.put(e.data1 and 0x7F)
    r.out_bytes.put(e.data2 and 0x7F)
    r.out_bytes.put_sv(int64(e.ticks_ms) - int64(p.t))
    r.count(RK_LOG, at)
  if p.has_status:
    at = r.out_bytes.len
    r.out_bytes.put OP_STATUS
    r.out_bytes.put_delta(r.status_base, p.status)
    r.count(RK_STATUS, at)
  for ev in p.inputs:
    at = r.out_bytes.len
    r.out_bytes.put OP_INPUT
    r.out_bytes.put uint8(ord(ev.kind) or (ord(ev.down) shl 2))
    r.out_bytes.put_uv(uint64(ev.index))
    r.out_bytes.put_sv(ev.delta)
    r.out_bytes.put_sv(int64(ev.ticks_ms) - int64(p.t))
    r.count(RK_INPUT, at)
  at = r.out_bytes.len
  r.out_bytes.put OP_END
  r.count(RK_PASS, at)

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
  if op == OP_BOOT:
    let t = uint32(p.get_uv(r))
    var cfg: Config
    if not p.get_config(r, cfg): return (if r.ok: PI_ERROR else: PI_NONE)
    p.last_t = t
    p.status_base = default(Status)
    p.remote_base = default(Remote)
    boot_cfg = cfg
    p.pos = r.at
    return PI_BOOT
  if op != OP_PASS: return PI_ERROR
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

proc sink(p: var PassTake) {.nimcall.} = recorder.record_pass(p)

proc start_recording*(boot_cfg: Config, now: uint32) =
  ## From here on, every core1 pass is recorded (after a BOOT with `boot_cfg`,
  ## the config core1 started with). Call before core1's first pass.
  recorder = Recorder()
  recorder.record_boot(boot_cfg, now)
  pass_sink = sink
  link_mode = LM_RECORD

proc take_recorded*(): seq[uint8] =
  result = move recorder.out_bytes
  recorder.out_bytes = @[]
