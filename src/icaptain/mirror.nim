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
##   CFGFILL          ahead of a SYNC: a piece of a config's blob (the configs
##                    core1 has, a piece a pass, so no one record is big)
##   LOGFILL          ahead of a SYNC: a run of core1's log's entries
##   SYNC             the stream's start: a snapshot of core1's whole model (its
##                    configs by fingerprint, its log as it stands and the entries
##                    newer than LOGFILL's) and the stream's layout; both ends
##                    start drawing over there
##   CHECK            core1's frame signature and model hash after a pass (now
##                    and then): a mirror that differs has drifted
##   BOOT             a stream's start from core1's config alone (tests)
##   GAP              the stream broke (core0 puts it where core1 ran out of
##                    room): a mirror needs a new start
##
## Numbers are unsigned varints of 6 bits a byte (0x40: more follows); signed
## ones are zigzagged first. Raw bytes go 7 to 8 (a byte of their top bits,
## then the seven low halves), as SysEx data does elsewhere.

import std/typetraits
import ./[core, xcore, config_io, factory]
import ./models/[config, board]
from ./dfu/layout import CONFIG_MAX

const
  OP_EMPTY_MAX = 0x3F'u8 ## 0..this: an empty pass, dt = the opcode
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
  OP_SYNC = 0x4A'u8
  OP_LOGFILL = 0x4B'u8
  OP_CHECK = 0x4C'u8
  OP_CFGFILL = 0x4D'u8

  KNOWN_CONFIGS = 8      ## configs a stream remembers sending (by fingerprint)
  BLOB_MAX = CONFIG_MAX   ## the biggest config blob (dfu/layout's)
  STREAM_FORMAT = 3'u32   ## the stream's own version (in the layout hash; 3: INPUT's kind in 3 bits)
  CHECK_EVERY_MS* = 1000'u32 ## a CHECK this often
  FILL_ROOM = 1024       ## a preload leaves this much of the ring free
  FILL_MAX = 64          ## entries a LOGFILL carries at most
  FILL_CHUNK = 1024      ## a config's bytes a CFGFILL carries at most
  SYNC_LOG_MAX = 128     ## a SYNC carries this many of the log's entries at most (newer
                         ## than LOGFILL's; ~1.4 KB at worst): more go in LOGFILLs first
  INLINE_MAX* = 2048     ## a config this big at most goes in the pass that takes it; a
                         ## bigger one starts the stream over (preloaded, with a SYNC)

type
  RecordKind* = enum
    ## What the stream's bytes went on (the recorder's counts).
    RK_PASS, RK_INPUT, RK_LOG, RK_STATUS, RK_REMOTE, RK_CONFIG, RK_BOOT, RK_SYNC, RK_FILL, RK_CHECK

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
    sent: array[KNOWN_CONFIGS, uint32]        ## configs sent with their blob
    sent_n: int
    group: array[7, uint8]                    ## a config's bytes being packed 7 to 8
    group_n: int
    pre_fnv: uint32                           ## CFGFILL: the config under way...
    pre_n, pre_off: int                       ## ...its blob's length, and how much has gone
    log_next, log_end: uint32                 ## LOGFILL: the next entry (1-based) and the last
    check_at*: uint32                         ## the next CHECK, from this time
    hashing: bool                             ## `put` folds bytes into `h` instead (`snapshot_hash`)
    h: uint32
    syncs*, fills*, checks*: int              ## counts

  PlayItem* = enum
    PI_NONE    ## nothing whole yet: feed more
    PI_BOOT    ## the stream's start: `boot_cfg` is core1's first config
    PI_PASS    ## a pass, in `xcore.pass_take`
    PI_GAP     ## the stream broke on the pedal (no room): a mirror needs a new start
    PI_SYNC    ## a snapshot is next: take it with `take_sync` (not consumed till then)
    PI_CHECK   ## the pedal's frame signature and model hash after the last pass: `check_sig`, `check_hash`
    PI_ERROR   ## the stream makes no sense here (a mirror needs a new start): `why`

  Player* = object
    buf: seq[uint8]
    pos: int
    last_t: uint32
    status_base: Status
    remote_base: Remote
    known: array[KNOWN_CONFIGS, tuple[fnv: uint32, blob: string]]
    known_n: int
    errors*: int          ## configs whose fingerprint didn't match once rebuilt
    why*: string          ## PI_ERROR: what didn't make sense
    pre_fnv: uint32       ## CFGFILL: the config under way...
    pre_blob: seq[uint8]  ## ...what's come of it
    pre_n: int            ## ...and its length
    pre_log: seq[LogEntry]  ## LOGFILL: the entries come...
    pre_log_from: uint32    ## ...the first one's number
    check_sig*, check_hash*: uint32   ## PI_CHECK

# --- the layout the stream assumes -------------------------------------------------

proc names_hash[T](x: T): uint32 =
  result = 2166136261'u32
  for name, f in field_pairs(x):
    for ch in name: result = (result xor uint32(ord(ch))) * 16777619'u32

proc layout_into[T](h: var uint32, x: var T) =
  ## Its fields' names (hashed at compile time), and each one's offset and
  ## size as this build lays them out (STATUS and REMOTE go as raw bytes: both
  ## ends must agree).
  const NAMES = names_hash(default(T))
  h = (h xor NAMES) * 16777619'u32
  let base = cast[uint](addr x)
  for f in fields(x):
    h = (h xor (uint32(cast[uint](addr f) - base) or (uint32(sizeof(f)) shl 16))) * 16777619'u32
  h = (h xor uint32(sizeof(T))) * 16777619'u32

proc stream_layout*(): uint32 =
  ## A hash of the stream's format and the raw structs' layout (ARM and wasm
  ## must agree: MIRROR.md); the player refuses a stream from another.
  result = 2166136261'u32
  result = (result xor STREAM_FORMAT) * 16777619'u32
  result = (result xor CONFIG_LAYOUT) * 16777619'u32
  var s: Status
  var r: Remote
  result.layout_into(s)
  result.layout_into(r)

proc shape_into[T](h: var uint32, x: T) =
  ## The model's shape: its types' names and its fields', down through them
  ## (for a SYNC: both ends must be the same build's).
  template mix(s: string) =
    for ch in s: h = (h xor uint32(ord(ch))) * 16777619'u32
  mix($T)
  when T is Config or T is Board or T is EventLog: discard   # (their own forms)
  elif T is distinct: shape_into(h, distinct_base(T)(x))
  elif T is object or T is tuple:
    for name, v in field_pairs(x):
      mix(name)
      shape_into(h, v)
  elif T is seq or T is array:
    var e: typeof(x[0])
    shape_into(h, e)

proc shape_hash*[T](x: T): uint32 =
  result = 2166136261'u32
  shape_into(result, x)

proc name_hash(s: string): uint32 =
  result = 2166136261'u32
  for ch in s: result = (result xor uint32(ord(ch))) * 16777619'u32

# --- writing ----------------------------------------------------------------------

proc put(o: var Recorder, b: uint8) {.inline.} =
  ## A byte of the stream (or a marker for core0: the top bit set).
  if o.hashing:
    o.h = (o.h xor uint32(b)) * 16777619'u32
    return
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

proc put_packed(o: var Recorder, data: open_array[uint8]) =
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

proc blob_piece(ctx: pointer, s: open_array[char]) {.nimcall.} =
  let o = cast[ptr Recorder](ctx)
  for ch in s:
    o.group[o.group_n] = uint8(ord(ch))
    inc o.group_n
    if o.group_n == 7: o[].pack_group()

proc known(r: Recorder, fnv: uint32): bool =
  for k in 0 ..< min(r.sent_n, KNOWN_CONFIGS):
    if r.sent[k] == fnv: return true

proc put_config(r: var Recorder, cfg: Config, always_blob: bool, inline_max = BLOB_MAX) =
  ## Core1's copies have no advanced source (a stand-in: `withhold`), so its
  ## blob is the config's records; it's written as it's made (no copy). A blob
  ## not sent before and bigger than `inline_max` doesn't go (in a ring: no room).
  if cfg.source_len > 0:                 # (a config with its source: a test's)
    var c = cfg
    c.advanced_src = ""
    if cfg.source_withheld: c.withhold_source()
    r.put_config(c, always_blob, inline_max)
    return
  let (n, fnv) = blob_len_fnv(cfg)
  let known = r.known(fnv)
  if not known and n > inline_max and r.ring != nil:
    r.over = true
    return
  r.put_uv(fnv)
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
      r.sent[r.sent_n mod KNOWN_CONFIGS] = fnv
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
    r.ring[].ring_stage(r.w, RING_GAP)  # (room kept for it)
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
    r.put RING_SEGMENT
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
  r.put_config(cfg, always_blob = false, INLINE_MAX)  # (bigger: the stream starts over)
  r.count(RK_CONFIG, at)

proc rec_remote*(r: var Recorder, rm: Remote) =
  r.open_pass()
  let at = r.written
  r.put OP_REMOTE
  r.put_delta(r.remote_base, rm)
  r.count(RK_REMOTE, at)

proc put_entry(r: var Recorder, e: LogEntry, t: uint32) =
  ## A log entry, field by field (its time relative to `t`).
  let ch = int(e.channel)
  r.put uint8(ord(e.kind) shl 4 or ord(e.midi_kind))
  r.put uint8((e.data1 shr 7) or ((e.data2 shr 7) shl 1) or (uint8(min(ch, 31)) shl 2))
  if ch >= 31: r.put_uv(uint64(ch))
  r.put(e.data1 and 0x7F)
  r.put(e.data2 and 0x7F)
  r.put_sv(int64(e.ticks_ms) - int64(t))

proc rec_log*(r: var Recorder, e: LogEntry) =
  r.open_pass()
  let at = r.written
  r.put OP_LOG
  r.put_entry(e, r.pass_t)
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
  r.put uint8(ord(ev.kind) or (ord(ev.down) shl 3))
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
  elif dt <= OP_EMPTY_MAX:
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

# --- a stream's start: preloads, then a snapshot (SYNC); CHECK -----------------------

proc put_model[T](r: var Recorder, x: T) =
  ## Any of core1's model, field by field: numbers as varints, strings and
  ## lists with their lengths (so the copy's are exactly the same). Its configs
  ## go as CONFIG (by fingerprint: CFGFILL sent them before); its board isn't
  ## sent (the mirror has the same one); its log goes as where it stands, and
  ## the entries newer than LOGFILL sent.
  when T is Config:
    if r.hashing:
      r.put_uv(blob_len_fnv(x).fnv)
      r.put uint8(ord(x.source_withheld))
    else: r.put_config(x, always_blob = false, INLINE_MAX)
  elif T is Board: discard
  elif T is EventLog:
    r.put_uv(uint64(x.entries.len))
    r.put_uv(uint64(x.head))
    r.put_uv(uint64(x.len))
    r.put_uv(x.writes)
    r.put_uv(x.local_seq)
    let oldest = x.writes - uint32(x.len) + 1
    let first = if r.hashing: oldest else: max(oldest, r.log_end + 1)   # (LOGFILL sent those before)
    r.put_uv(first)
    let cap = uint32(max(1, x.entries.len))
    for w in first .. x.writes:
      r.put_entry(x.entries[(uint32(x.head) + (w - oldest)) mod cap], 0)
  elif T is distinct: r.put_model(distinct_base(T)(x))
  elif T is ref or T is ptr or T is pointer or T is proc or T is SomeFloat or T is cstring:
    {.error: "a snapshot has no form for " & $T.}
  elif T is string:
    r.put_uv(uint64(x.len))
    if x.len > 0: r.put_packed(x.to_open_array_byte(0, x.len - 1))
  elif T is seq:
    r.put_uv(uint64(x.len))
    for v in x: r.put_model(v)
  elif T is array:
    for v in x: r.put_model(v)
  elif T is object or T is tuple:
    for v in fields(x): r.put_model(v)
  elif T is bool: r.put uint8(ord(x))
  elif T is enum or T is char: r.put_sv(int64(ord(x)))
  elif T is SomeUnsignedInt: r.put_uv(uint64(x))
  elif T is SomeSignedInt: r.put_sv(int64(x))
  elif T is set:
    var c = x
    r.put_packed(cast[ptr UncheckedArray[uint8]](addr c).to_open_array(0, sizeof(T) - 1))
  else: {.error: "a snapshot has no form for " & $T.}

proc configs_into[T](x: T, into: var array[KNOWN_CONFIGS, ptr Config], n: var int) =
  ## The configs in a model (pointers to them), up to KNOWN_CONFIGS.
  when T is Config:
    if n < KNOWN_CONFIGS:
      into[n] = unsafe_addr x
      inc n
  elif T is Board or T is EventLog or T is string: discard
  elif T is distinct: configs_into(distinct_base(T)(x), into, n)
  elif T is seq or T is array:
    when compiles(configs_into(x[0], into, n)):
      for v in x: configs_into(v, into, n)
  elif T is object or T is tuple:
    for v in fields(x): configs_into(v, into, n)

proc mark(r: var Recorder, at: int): bool =
  ## Like `unit_end`, but a unit that found no room is dropped, not a gap (it's
  ## written again later): true if it went.
  if r.ring != nil and r.over:
    r.w = r.start
    r.over = false
    r.written = at
    return false
  r.unit_end(at)
  true

proc begin_segment*(r: var Recorder, epoch: uint8): bool =
  ## A new stream starts (its preloads, then SYNC): the recorder starts over.
  ## False if there's no room for its marker yet.
  r = Recorder(ring: r.ring, bytes_by: r.bytes_by, passes: r.passes, syncs: r.syncs,
               fills: r.fills, checks: r.checks)
  r.unit_begin()
  if r.ring != nil:
    r.put RING_SEGMENT
    r.put epoch
  r.mark(0)

type BlobWindow = object
  r: ptr Recorder
  skip, take: int

proc blob_window(ctx: pointer, s: open_array[char]) {.nimcall.} =
  let w = cast[ptr BlobWindow](ctx)
  for ch in s:
    if w.skip > 0: dec w.skip
    elif w.take > 0:
      dec w.take
      let o = w.r
      o.group[o.group_n] = uint8(ord(ch))
      inc o.group_n
      if o.group_n == 7: o[].pack_group()

proc preload_step*[M](r: var Recorder, model: M): bool =
  ## Before a SYNC, the model's configs (CFGFILL) and its log's entries
  ## (LOGFILL) a run at a time, as room allows: true once all are sent (the
  ## log's all but its newest `SYNC_LOG_MAX` at most: the SYNC carries those).
  var cfgs: array[KNOWN_CONFIGS, ptr Config]
  var n = 0
  configs_into(model, cfgs, n)
  for k in 0 ..< n:
    let (len, fnv) = blob_len_fnv(cfgs[k][])
    if r.known(fnv): continue
    if fnv != r.pre_fnv or len != r.pre_n:      # (another config than the one under way)
      r.pre_fnv = fnv
      r.pre_n = len
      r.pre_off = 0
    if r.ring != nil and r.ring[].ring_room(r.ring[].ring_head) < FILL_ROOM + FILL_CHUNK * 9 div 7 + 16:
      return false
    let take = min(FILL_CHUNK, len - r.pre_off)
    r.unit_begin()
    let at = r.written
    r.put OP_CFGFILL
    r.put_uv(fnv)
    r.put_uv(uint64(len))
    r.put_uv(uint64(r.pre_off))
    r.put_uv(uint64(take))
    r.group_n = 0
    var w = BlobWindow(r: addr r, skip: r.pre_off, take: take)
    config_blob_to(cfgs[k][], addr w, blob_window)
    r.pack_group()
    if not r.mark(at): return false
    r.count(RK_FILL, at)
    inc r.fills
    r.pre_off += take
    if r.pre_off >= len:
      r.sent[r.sent_n mod KNOWN_CONFIGS] = fnv
      inc r.sent_n
      r.pre_fnv = 0
    return false
  # The log's entries: those it has as this starts, oldest first.
  var log: ptr EventLog
  when compiles(model.view.log): log = unsafe_addr model.view.log
  if log == nil or log[].len == 0: return true
  let oldest = log[].writes - uint32(log[].len) + 1
  if r.log_end == 0:                             # (starting the log)
    r.log_end = log[].writes
    r.log_next = oldest
  if r.log_next < oldest: r.log_next = oldest    # (pushed out meanwhile)
  if r.log_next > r.log_end:
    # The SYNC carries the entries since: few enough, it's next. Under a MIDI flood
    # the log runs on while these go, and a SYNC with the whole log in it wouldn't
    # fit the ring, ever: more LOGFILLs first, up to where it stands now.
    if log[].writes - r.log_end <= SYNC_LOG_MAX: return true
    r.log_end = log[].writes
  if r.ring != nil and r.ring[].ring_room(r.ring[].ring_head) < FILL_ROOM + FILL_MAX * 12:
    return false
  let take = min(uint32(FILL_MAX), r.log_end - r.log_next + 1)
  r.unit_begin()
  let at = r.written
  r.put OP_LOGFILL
  r.put_uv(r.log_next)
  r.put_uv(take)
  let cap = uint32(log[].entries.len)
  for w in r.log_next ..< r.log_next + take:
    r.put_entry(log[].entries[(uint32(log[].head) + (w - oldest)) mod cap], 0)
  if not r.mark(at): return false
  r.count(RK_FILL, at)
  inc r.fills
  r.log_next += take
  r.log_next > r.log_end and log[].writes - r.log_end <= SYNC_LOG_MAX

proc record_sync*[M](r: var Recorder, model: M, board_name: string, t: uint32): bool =
  ## The snapshot that starts a stream (SYNC): core1's whole model as pass `t`
  ## begins, so a mirror takes up from here. False if it doesn't fit the ring
  ## now (nothing written: try again next pass).
  r.unit_begin()
  let at = r.written
  r.put OP_SYNC
  r.put_uv(t)
  r.put_uv(stream_layout())
  r.put_uv(static(shape_hash(default(M))))
  r.put_uv(name_hash(board_name))
  r.put_model(model)
  if not r.mark(at): return false
  r.count(RK_SYNC, at)
  r.last_t = t
  r.check_at = t + CHECK_EVERY_MS
  inc r.syncs
  true

var hasher: Recorder    ## (a global: a Recorder is too big for core1's stack)

proc snapshot_hash*[M](model: M): uint32 =
  ## A hash of core1's model as a SYNC would carry it (its configs by
  ## fingerprint, its log whole): CHECK's, made the same both ends.
  hasher.hashing = true
  hasher.h = 2166136261'u32
  hasher.put_model(model)
  hasher.h

proc record_check*(r: var Recorder, t: uint32, sig: uint32, hash: uint32): bool =
  ## Now and then (`CHECK_EVERY_MS`: from `check_at`), before a pass: the last
  ## pass's frame signature and the model's hash. True if it went.
  r.unit_begin()
  let at = r.written
  r.put OP_CHECK
  r.put_uv(sig)
  r.put_uv(hash)
  if not r.mark(at): return false
  r.check_at = t + CHECK_EVERY_MS
  r.count(RK_CHECK, at)
  inc r.checks
  true

static:
  assert ord(high(EventKind)) < 8 and ord(high(MidiKind)) < 16   # (LOG's first byte)
  assert ord(high(InputKind)) < 8                                 # (INPUT's)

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

proc get_packed(p: Player, r: var Reader, into: var open_array[uint8]) =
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

proc get_entry(p: Player, r: var Reader, t: uint32): LogEntry =
  let b1 = p.get(r)
  let b2 = p.get(r)
  var ch = int(b2 shr 2)
  if ch >= 31: ch = int(p.get_uv(r))
  if (b1 shr 4) > uint8(ord(high(EventKind))) or (b1 and 0x0F) > uint8(ord(high(MidiKind))):
    r.ok = false
    return
  result = LogEntry(kind: EventKind(b1 shr 4), midi_kind: MidiKind(b1 and 0x0F), channel: uint8(ch))
  result.data1 = p.get(r) or ((b2 and 1) shl 7)
  result.data2 = p.get(r) or (((b2 shr 1) and 1) shl 7)
  result.ticks_ms = cast[uint32](int64(t) + p.get_sv(r))

proc remember(p: var Player, fnv: uint32, blob: string) =
  for k in 0 ..< min(p.known_n, KNOWN_CONFIGS):
    if p.known[k].fnv == fnv: return
  p.known[p.known_n mod KNOWN_CONFIGS] = (fnv, blob)
  inc p.known_n

proc get_config(p: var Player, r: var Reader, cfg: var Config): bool =
  ## False (and `r.ok`) if it's not all here; false with `r.ok` if it doesn't fit.
  let fnv = uint32(p.get_uv(r))
  let withheld = p.get(r) == 1
  let has_blob = p.get(r) == 1
  var blob = ""
  if has_blob:
    let n = int(p.get_uv(r))
    if not r.ok or n > BLOB_MAX: return false
    var bytes = new_seq[uint8](n)
    p.get_packed(r, bytes)
    if not r.ok: return false
    blob = new_string(n)
    for i in 0 ..< n: blob[i] = char(bytes[i])
  if not r.ok: return false
  if not has_blob:
    var found = false
    for k in 0 ..< min(p.known_n, KNOWN_CONFIGS):
      if p.known[k].fnv == fnv:
        blob = p.known[k].blob
        found = true
    if not found: return false
  else:
    p.remember(fnv, blob)
  # As core0 would have it after a boot on this blob: the first-run rig, the
  # blob over it.
  cfg = factory_rig()
  if not load_config_blob(blob, cfg): return false
  if withheld: cfg.withhold_source()
  var plain = cfg
  plain.advanced_src = ""
  if blob_fnv(plain) != fnv: inc p.errors
  true

proc feed*(p: var Player, bytes: open_array[uint8]) =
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
  if op <= OP_EMPTY_MAX or op == OP_EMPTY:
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
  if op == OP_SYNC: return PI_SYNC     # (`take_sync` takes it)
  if op == OP_CHECK:
    let sig = uint32(p.get_uv(r))
    let hash = uint32(p.get_uv(r))
    if not r.ok: return PI_NONE
    p.check_sig = sig
    p.check_hash = hash
    p.pos = r.at
    return PI_CHECK
  if op == OP_CFGFILL:
    let fnv = uint32(p.get_uv(r))
    let n = int(p.get_uv(r))
    let off = int(p.get_uv(r))
    let k = int(p.get_uv(r))
    if not r.ok: return PI_NONE
    if n > BLOB_MAX or off + k > n:
      p.why = "a config's piece"
      return PI_ERROR
    var piece = new_seq[uint8](k)
    p.get_packed(r, piece)
    if not r.ok: return PI_NONE
    p.pos = r.at
    if off == 0 or fnv != p.pre_fnv or n != p.pre_n or off != p.pre_blob.len:
      p.pre_blob.set_len(0)                       # (another config: a fresh start)
      p.pre_fnv = fnv
      p.pre_n = n
      if off != 0: return p.next(boot_cfg)        # (its start missed: wait for the next)
    p.pre_blob.add piece
    if p.pre_blob.len == n:
      var blob = new_string(n)
      for i in 0 ..< n: blob[i] = char(p.pre_blob[i])
      p.remember(fnv, blob)
      p.pre_blob = @[]
    return p.next(boot_cfg)
  if op == OP_LOGFILL:
    let first = uint32(p.get_uv(r))
    let k = int(p.get_uv(r))
    if not r.ok: return PI_NONE
    var got: seq[LogEntry]
    for i in 0 ..< k:
      got.add p.get_entry(r, 0)
      if not r.ok: return PI_NONE
    p.pos = r.at
    if p.pre_log.len == 0 or first != p.pre_log_from + uint32(p.pre_log.len):
      p.pre_log = @[]
      p.pre_log_from = first
    p.pre_log.add got
    return p.next(boot_cfg)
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
      take.logs.add p.get_entry(r, take.t)
    of OP_INPUT:
      let b1 = p.get(r)
      if r.ok and int(b1 and 7) > ord(high(InputKind)):
        p.why = "an input it doesn't know"
        return PI_ERROR
      var ev = InputEvent(kind: InputKind(b1 and 7), down: (b1 and 8) != 0)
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

proc get_model[T](p: var Player, r: var Reader, x: var T, board: Board) =
  ## `put_model`'s reverse.
  if not r.ok: return
  when T is Config:
    if not p.get_config(r, x): r.ok = false
  elif T is Board: x = board
  elif T is EventLog:
    let cap = int(p.get_uv(r))
    let head = int(p.get_uv(r))
    let n = int(p.get_uv(r))
    let writes = uint32(p.get_uv(r))
    x.local_seq = uint32(p.get_uv(r))
    let first = uint32(p.get_uv(r))
    if not r.ok or cap > 4096 or head >= max(cap, 1) or n > cap or uint32(n) > writes:
      r.ok = false
      return
    x.entries = new_seq[LogEntry](cap)
    x.head = head
    x.len = n
    x.writes = writes
    let oldest = writes - uint32(n) + 1
    for w in oldest .. writes:
      var e: LogEntry
      if w >= first: e = p.get_entry(r, 0)
      elif w >= p.pre_log_from and w - p.pre_log_from < uint32(p.pre_log.len):
        e = p.pre_log[w - p.pre_log_from]
      else:
        r.ok = false                              # (an entry LOGFILL didn't send)
      if not r.ok: return
      x.entries[(uint32(head) + (w - oldest)) mod uint32(cap)] = e
  elif T is distinct:
    var b: distinct_base(T)
    p.get_model(r, b, board)
    x = T(b)
  elif T is string:
    let n = int(p.get_uv(r))
    if not r.ok or n > 1 shl 16: (r.ok = false; return)
    var bytes = new_seq[uint8](n)
    p.get_packed(r, bytes)
    x = new_string(n)
    for i in 0 ..< n: x[i] = char(bytes[i])
  elif T is seq:
    let n = int(p.get_uv(r))
    if not r.ok or n > 1 shl 16: (r.ok = false; return)
    x.set_len(n)
    for v in x.mitems:
      p.get_model(r, v, board)
  elif T is array:
    for v in x.mitems: p.get_model(r, v, board)
  elif T is object or T is tuple:
    for v in fields(x): p.get_model(r, v, board)
  elif T is bool: x = p.get(r) != 0
  elif T is enum:
    let v = p.get_sv(r)
    if v < int64(ord(low(T))) or v > int64(ord(high(T))): r.ok = false
    else: x = T(v)
  elif T is char: x = char(p.get_sv(r) and 0xFF)
  elif T is SomeUnsignedInt: x = T(p.get_uv(r))
  elif T is SomeSignedInt: x = cast[T](p.get_sv(r))
  elif T is set:
    p.get_packed(r, cast[ptr UncheckedArray[uint8]](addr x).to_open_array(0, sizeof(T) - 1))

type SyncResult* = enum
  SR_MORE   ## not all here yet: feed more
  SR_OK     ## taken: the model is as the pedal's was
  SR_BAD    ## it makes no sense here (`why`): a mirror needs a new start

proc take_sync*[M](p: var Player, model: var M, board: Board, t: var uint32): SyncResult =
  ## After PI_SYNC: the snapshot, into `model` (left as it was unless all of
  ## it is here and makes sense), and the pass it was taken before (`t`).
  var r = Reader(ok: true, at: p.pos)
  discard p.get(r)                                # (SYNC)
  let at_t = uint32(p.get_uv(r))
  let layout = uint32(p.get_uv(r))
  let shape = uint32(p.get_uv(r))
  let bname = uint32(p.get_uv(r))
  if not r.ok: return SR_MORE
  if layout != stream_layout() or shape != static(shape_hash(default(M))):
    p.why = "another layout"
    return SR_BAD
  if bname != name_hash(board.name):
    p.why = "another board"
    return SR_BAD
  var tmp: M
  p.get_model(r, tmp, board)
  if not r.ok:
    if r.at >= p.buf.len: return SR_MORE          # (ran out: wait for the rest)
    p.why = "its snapshot"
    return SR_BAD
  model = move tmp
  t = at_t
  p.last_t = at_t
  p.status_base = default(Status)
  p.remote_base = default(Remote)
  p.pre_log = @[]
  p.pos = r.at
  SR_OK

# --- recording core1 ---------------------------------------------------------------

var recorder*: Recorder   ## core1's, while LM_RECORD

type
  MirrorState* = enum
    MS_IDLE      ## no editor wants the stream: nothing recorded
    MS_START     ## a new stream: its start's marker, when there's room
    MS_PRELOAD   ## its configs and log going ahead, then its SYNC
    MS_LIVE      ## every pass recorded
  Session* = object
    state*: MirrorState
    seen: uint32           ## the request (`mirror_wanted`) taken up
    epoch*: uint8          ## the stream's (1..127)
  BeginResult* = enum
    BR_OFF       ## this pass isn't recorded
    BR_SYNCED    ## the stream starts at this pass: draw over (`render_reset`)
    BR_LIVE      ## this pass is recorded

var session*: Session

proc session_begin*[M](model: M, board_name: string, t: uint32): BeginResult =
  ## Core1, as a pass begins (before it takes anything): whether it's recorded,
  ## a stream started first if one's wanted.
  template r: untyped = recorder
  let want = mirror_wanted()
  if want == 0:
    session.state = MS_IDLE
    session.seen = 0
    return BR_OFF
  if want != session.seen:
    session.seen = want
    session.state = MS_START
  if session.state == MS_START:
    let epoch = uint8(session.epoch mod 127) + 1
    if not r.begin_segment(epoch): return BR_OFF
    session.epoch = epoch
    session.state = MS_PRELOAD
  if session.state == MS_PRELOAD:
    if not r.preload_step(model): return BR_OFF
    if not r.record_sync(model, board_name, t): return BR_OFF
    session.state = MS_LIVE
    r.rec_begin(t)
    return BR_SYNCED
  if t >= r.check_at:
    when compiles(model.frame_sig): discard r.record_check(t, model.frame_sig, snapshot_hash(model))
  r.rec_begin(t)
  BR_LIVE

proc session_take*(kind: TakeKind, data: pointer) =
  ## Core1's takes after `session_begin`, recorded while live.
  if session.state != MS_LIVE: return
  template r: untyped = recorder
  case kind
  of TK_BEGIN: discard
  of TK_CONFIG: r.rec_config(cast[ptr Config](data)[])
  of TK_REMOTE: r.rec_remote(cast[ptr Remote](data)[])
  of TK_LOG: r.rec_log(cast[ptr LogEntry](data)[])
  of TK_STATUS: r.rec_status(cast[ptr Status](data)[])
  of TK_INPUT: r.rec_input(cast[ptr InputEvent](data)[])
  of TK_END:
    r.rec_end()
    if r.gapped: session.state = MS_START   # (the stream broke: a new one)

proc read_ring*(r: var ByteRing, into: var seq[uint8]): uint8 {.discardable.} =
  ## What's waiting in a ring, as a mirror would get it, up to the next
  ## stream's start: the stream's bytes, a gap's marker as GAP. If they begin a
  ## new stream, its epoch (else 0). (The host engine's harness; on the pedal,
  ## core0 sends them: `sysex/mirror_tx`.)
  var k = 0
  let n = r.ring_avail
  while k < n:
    let b = r.ring_peek(k)
    if b == RING_SEGMENT:
      if k > 0: break
      result = r.ring_peek(k + 1)
      k += 2
    elif b == RING_GAP:
      into.add OP_GAP
      inc k
    else:
      into.add b
      inc k
  r.ring_take(k)
