## Mirror mode (MIRROR.md): the record stream round-trips what core1 took, and
## MIRROR_TEST streams whole frames. (The lockstep proof itself, two whole
## UIs compared pass by pass, is sim/host/mirror_selftest.mjs.) Included from
## test_all (after test_sysex, whose helpers it uses).

import ../src/icaptain/[mirror, ui_mirror, model_hash]
import ../src/icaptain/sysex/[mirror_test, mirror_tx]

proc take_recorded_from(r: var Recorder): seq[uint8] =
  result = move r.out_bytes
  r.out_bytes = @[]

suite "mirror stream":
  proc boot_cfg(): Config =
    result = default_config()
    result.advanced_src = "the advanced source (never streamed)"
    result.withhold()

  test "passes come back as they were taken: inputs, the log, the status, the remote":
    var r = Recorder()
    var cfg = boot_cfg()
    r.record_boot(cfg, 1000)
    var sent: seq[PassTake]
    var rng = init_rand(7)
    var st: Status
    var t = 1000'u32
    for k in 0 ..< 200:
      t += uint32(rng.rand(0 .. 150))
      var p = PassTake(t: t)
      if k mod 3 == 0:
        p.has_status = true
        for _ in 0 .. rng.rand(4):
          st.sw_rgb[rng.rand(MAX_SWITCHES - 1)] = int32(rng.rand(-100000 .. 30000000))
        st.battery_pct = int16(rng.rand(-100 .. 100))
        st.status_text[rng.rand(STATUS_LEN - 1)] = char(rng.rand(32 .. 255))
        p.status = st
      if k mod 7 == 0:
        p.logs.add LogEntry(ticks_ms: t - 3, kind: EV_MIDI_IN, midi_kind: MIDI_CC, channel: 16,
                            data1: 200, data2: 127)
        p.logs.add LogEntry(ticks_ms: 0, kind: EV_RADIO, channel: 40, data1: 255, data2: 0)
      if k mod 5 == 0:
        p.inputs.add InputEvent(kind: IN_ENC_TURN, delta: -3, ticks_ms: t - 2)
        p.inputs.add InputEvent(kind: IN_SWITCH, index: 9, down: true, ticks_ms: t + 1)
      if k mod 11 == 0:
        p.inputs.add InputEvent(kind: IN_ENC_UP, ticks_ms: t)
        p.inputs.add InputEvent(kind: IN_ENC_HOLD, ticks_ms: t)
        p.inputs.add InputEvent(kind: IN_ENC_DOWN, down: true, ticks_ms: t)
      if k == 50:
        p.has_remote = true
        p.remote = Remote(editing: true, show: 4, show_kind: 1, show_index: 2, show_seq: 77)
      r.record_pass(p)
      sent.add p
    let bytes = take_recorded_from(r)
    for b in bytes: check b < 0x80'u8
    var pl = Player()
    pl.feed(bytes)
    var got: Config
    check pl.next(got) == PI_BOOT
    check got == cfg
    for p in sent:
      check pl.next(got) == PI_PASS
      check pass_take.t == p.t
      check pass_take.has_status == p.has_status
      if p.has_status: check pass_take.status == p.status
      check pass_take.logs == p.logs
      check pass_take.inputs == p.inputs
      check pass_take.has_remote == p.has_remote
      if p.has_remote: check pass_take.remote == p.remote
    check pl.next(got) == PI_NONE

  test "a pass that took nothing is one byte; it waits until a pass is whole":
    var r = Recorder()
    r.record_boot(boot_cfg(), 0)
    var pl = Player()
    pl.feed(take_recorded_from(r))
    var cfg: Config
    check pl.next(cfg) == PI_BOOT
    r.record_pass(PassTake(t: 4))
    r.record_pass(PassTake(t: 400))     # (a long dt: two bytes and more)
    let empties = take_recorded_from(r)
    check empties.len <= 4
    pl.feed(empties)
    check pl.next(cfg) == PI_PASS and pass_take.t == 4
    check pl.next(cfg) == PI_PASS and pass_take.t == 400
    r.record_pass(PassTake(t: 404, inputs: @[InputEvent(kind: IN_ENC_DOWN, ticks_ms: 404)]))
    let bytes = take_recorded_from(r)
    for k in 0 ..< bytes.len - 1:
      pl.feed([bytes[k]])
      check pl.next(cfg) == PI_NONE    # (the pass's last byte isn't here yet)
    pl.feed([bytes[^1]])
    check pl.next(cfg) == PI_PASS
    check pass_take.inputs.len == 1 and pass_take.t == 404

  test "an uploaded config goes once with its blob, then by fingerprint":
    var r = Recorder()
    r.record_boot(boot_cfg(), 0)
    var a = default_config()
    a.switches[0].label = "ONE"
    a.withhold()
    var b = default_config()
    b.switches[0].label = "TWO"
    r.record_pass(PassTake(t: 4, has_config: true, config: a))
    let first = r.bytes_by[RK_CONFIG]
    r.record_pass(PassTake(t: 8, has_config: true, config: b))
    r.record_pass(PassTake(t: 12, has_config: true, config: a))
    check r.bytes_by[RK_CONFIG] - first > 100     # b's blob
    let third = r.bytes_by[RK_CONFIG]
    r.record_pass(PassTake(t: 16, has_config: true, config: a))
    check r.bytes_by[RK_CONFIG] - third < 10      # a again: its fingerprint only
    var pl = Player()
    pl.feed(take_recorded_from(r))
    var cfg: Config
    check pl.next(cfg) == PI_BOOT
    for want in [a, b, a, a]:
      check pl.next(cfg) == PI_PASS
      check pass_take.has_config
      check pass_take.config == want
    check pl.errors == 0

  test "core1's takes in REPLAY come from the pass, and its sends go nowhere":
    link_mode = LM_REPLAY
    pass_take = PassTake(t: 9, inputs: @[InputEvent(kind: IN_ENC_UP)], has_status: true)
    ui_link_begin(9)
    var ev: InputEvent
    check take_input(ev) and ev.kind == IN_ENC_UP
    check not take_input(ev)
    var s: Status
    check take_status(s) and not take_status(s)
    send_command CMD_ENCODER_PUSH
    link_mode = LM_LIVE
    var c: CommandReq
    check not take_command(c)

type TxHal = object
  ## A USB with room or not (`full`), for the sender.
  full: bool
  sent: seq[seq[uint8]]

proc midi_try_send(h: var TxHal, bytes: open_array[uint8], port: MidiPort): bool =
  if h.full: return false
  h.sent.add @bytes
  true

proc fresh_ring() =
  mirror_ring = ByteRing()

suite "mirror: the pedal's ring and sender":
  proc boot_cfg(): Config =
    result = default_config()
    result.withhold()

  test "passes go in whole; with no room, a gap's marker, and nothing more after it":
    fresh_ring()
    var r = Recorder(ring: addr mirror_ring)
    r.record_boot(boot_cfg(), 0)
    var t = 0'u32
    var k = 0
    while not r.gapped and k < 10_000:
      t += 7
      var p = PassTake(t: t)
      for j in 0 ..< 9: p.logs.add LogEntry(ticks_ms: t, kind: EV_MIDI_IN, midi_kind: MIDI_CC,
                                             channel: 1, data1: uint8(j), data2: uint8(k and 0x7F))
      r.record_pass(p)
      inc k
    check r.gapped
    check ring_avail(mirror_ring) <= MIRROR_RING_LEN
    var bytes: seq[uint8]
    read_ring(mirror_ring, bytes)
    var pl = Player()
    pl.feed(bytes)
    var cfg: Config
    check pl.next(cfg) == PI_BOOT
    var passes = 0
    while true:
      let it = pl.next(cfg)
      if it != PI_PASS:
        check it == PI_GAP              # whole passes, then the gap: nothing cut
        break
      check pass_take.logs.len == 9
      inc passes
    check passes == k - 1               # (the one that didn't fit isn't there)
    check pl.next(cfg) == PI_NONE

  test "the sender: frames whole, in order, the epoch in seq; it waits a moment for more":
    fresh_ring()
    var tx: MirrorTx
    var h: TxHal
    tx.start(PORT_USB, 0, 0)             # (first: a start drops what's in the ring)
    var r = Recorder(ring: addr mirror_ring)
    r.record_boot(boot_cfg(), 100, epoch = 5)
    var now = 0'u32
    var stream: seq[uint8]
    var expect: seq[uint8]
    var copy = mirror_ring
    read_ring(copy, expect)              # (what a reader gets, markers out)
    for _ in 0 ..< 40:
      tx.pump(h, now)
      inc now
    for t in [104'u32, 108, 112]: r.record_pass(PassTake(t: t))   # three 1-byte passes
    expect.add [4'u8, 4, 4]
    let before = h.sent.len
    tx.pump(h, now)
    check h.sent.len == before           # a short frame waits for more...
    now += FLUSH_MS
    tx.pump(h, now)
    check h.sent.len == before + 1       # ...but not for long
    var off = 0
    for m in h.sent:
      var f: Frame
      check decode(m, f)
      check f.cmd == CMD_MIRROR and f.seq == 5
      check m.len <= 6 + 5 + FRAME_DATA + 5 + 1
      check int(get_num(f.body, 0, 5)) == off
      stream.add f.body[5 .. ^1]
      off += f.body.len - 5
    check stream == expect

  test "the sender: no room in USB, the same frame next time; a gap goes as GAP":
    fresh_ring()
    var tx: MirrorTx
    var h: TxHal
    tx.start(PORT_USB, 0, 0)
    var r = Recorder(ring: addr mirror_ring)
    r.record_boot(boot_cfg(), 0)
    var now = 0'u32
    for _ in 0 ..< 30:
      tx.pump(h, now)
      now += 20
    h.full = true
    r.record_pass(PassTake(t: 9, inputs: @[InputEvent(kind: IN_ENC_DOWN, ticks_ms: 9)]))
    tx.pump(h, now + 20)                 # (a short frame: it waits for more)
    tx.pump(h, now + 40)
    tx.pump(h, now + 60)
    check tx.no_room == 2
    h.full = false
    let n = h.sent.len
    tx.pump(h, now + 80)
    check h.sent.len == n + 1
    now += 80
    # Fill the ring with USB taking nothing: the stream breaks, and the editor hears it.
    h.full = true
    var t = 10'u32
    while not r.gapped:
      t += 1
      r.record_pass(PassTake(t: t, inputs: @[InputEvent(kind: IN_ENC_DOWN, ticks_ms: t)]))
    h.full = false
    var stream: seq[uint8]
    for f in h.sent:
      var fr: Frame
      check decode(f, fr)
      stream.add fr.body[5 .. ^1]
    for _ in 0 ..< 200:
      now += 20
      tx.pump(h, now)
    var all: seq[uint8]
    for f in h.sent:
      var fr: Frame
      check decode(f, fr)
      all.add fr.body[5 .. ^1]
    check all[^1] == OP_GAP
    check ring_avail(mirror_ring) == 0

  test "MIRROR_SUB: core1 asked for a stream, its frames, a new start, and off":
    fresh_ring()
    discard app_rules_reset()
    var app = booted(STD10, default_config())
    var r = Recorder(ring: addr mirror_ring)
    r.record_boot(boot_cfg(), 0, epoch = 2)  # (left from before: dropped)
    proc ask(app: var IoApp, on: uint8, lease: int, sq: uint8): Frame =
      var body = @[on]
      body.put_num(uint32(lease), 2)
      app.hal.sysex_in_queue.add HalSysex(bytes: encode(Frame(cmd: CMD_MIRROR_SUB, seq: sq, body: body)),
                                          port: PORT_USB)
      app.hal.midi_out = @[]
      discard app.tick()
      for m in app.hal.midi_out:
        var f: Frame
        if decode(m, f) and f.cmd == CMD_ACK: return f
    let a = app.ask(1, 1, 7)
    check a.seq == 7
    check app.mirror.on
    let req = mirror_wanted()
    check req != 0
    r.record_boot(boot_cfg(), 0, epoch = 3)  # (core1's stream starts)
    var frames = 0
    for _ in 0 ..< 50:
      app.hal.midi_out = @[]
      discard app.tick()
      for m in app.hal.midi_out:
        var f: Frame
        if decode(m, f) and f.cmd == CMD_MIRROR and f.seq == 3: inc frames
    check frames > 0
    discard app.ask(1, 1, 8)                 # a lease renewed: the same stream
    check mirror_wanted() == req
    discard app.ask(2, 1, 9)                 # from a new start
    check mirror_wanted() == req + 1
    let off = app.ask(0, 0, 10)
    check off.cmd == CMD_ACK and not app.mirror.on
    check mirror_wanted() == 0

suite "mirror: a stream's start (SYNC) and CHECK":
  proc model_of(t: uint32): UiApp =
    var cfg = default_config()
    result = UiApp.init(STD10, cfg)
    for k in 0 ..< 300:                  # (more than the log holds: it's wrapped)
      result.view.log.push(EV_MIDI_IN, MidiMsg(kind: MIDI_CC, channel: k mod 16 + 1,
                           data1: uint8(k and 0x7F), data2: 5), uint32(k))
    result.view.ticks_ms = t

  proc play_sync(bytes: seq[uint8], into: var UiApp, t: var uint32): SyncResult =
    var pl = Player()
    pl.feed(bytes)
    var cfg: Config
    while true:
      let it = pl.next(cfg)
      if it == PI_SYNC: return pl.take_sync(into, STD10, t)
      if it != PI_NONE: return SR_BAD
      return SR_MORE

  test "its preloads and snapshot make the same model, log and configs included":
    var a = model_of(500)
    var r = Recorder()
    check r.begin_segment(1)
    var steps = 0
    while not r.preload_step(a) and steps < 100: inc steps
    check steps > 0
    for k in 0 ..< 7:                    # (newer than the preload: in the SYNC itself)
      a.view.log.push(EV_MIDI_OUT, MidiMsg(kind: MIDI_PROGRAM_CHANGE, channel: 2, data1: uint8(k)), 900)
    check r.record_sync(a, STD10.name, 600)
    var b = UiApp.init(STD10, default_config())
    var t = 0'u32
    check play_sync(r.out_bytes, b, t) == SR_OK
    check t == 600
    check model_hash(b) == model_hash(a)
    check b.view.log.writes == a.view.log.writes and b.view.log.len == a.view.log.len

  test "a cut-short snapshot waits for more; another board's is refused":
    var a = model_of(10)
    var r = Recorder()
    check r.begin_segment(1)
    while not r.preload_step(a): discard
    check r.record_sync(a, STD10.name, 20)
    var b = UiApp.init(STD10, default_config())
    let before = model_hash(b)
    var t = 0'u32
    check play_sync(r.out_bytes[0 ..< r.out_bytes.len - 3], b, t) == SR_MORE
    check model_hash(b) == before        # (untouched)
    var r2 = Recorder()
    check r2.begin_segment(1)
    while not r2.preload_step(a): discard
    check r2.record_sync(a, "another board", 20)
    check play_sync(r2.out_bytes, b, t) == SR_BAD

  test "without its preloads a snapshot makes no sense":
    var a = model_of(10)
    var r = Recorder()
    check r.begin_segment(1)
    while not r.preload_step(a): discard
    let pre = r.out_bytes.len
    check r.record_sync(a, STD10.name, 20)
    var b = UiApp.init(STD10, default_config())
    var t = 0'u32
    check play_sync(r.out_bytes[pre .. ^1], b, t) == SR_BAD

  test "a stream started with the log full and a MIDI flood coming in: its SYNC still comes":
    # (On the pedal: a second stream under ~900 CCs a second sent its preloads, then
    # nothing. The log ran on while LOGFILL sent it, and a SYNC carrying the entries
    # newer than LOGFILL's never fit the ring.)
    fresh_ring()
    var a = model_of(0)
    var t = 100_000'u32
    for k in 0 ..< EVENT_LOG_CAP:      # (full before the stream starts)
      a.view.log.push(EV_MIDI_IN, MidiMsg(kind: MIDI_CC, channel: 1, data1: uint8(k and 0x7F), data2: 1), t)
    recorder = Recorder(ring: addr mirror_ring)
    session = Session()
    set_mirror_want(3)
    var raw: seq[uint8]
    var synced = false
    var pass = 0
    while not synced and pass < 5000:  # (20 s of 4 ms passes)
      t += 4
      a.view.ticks_ms = t
      for k in 0 ..< 4:                # (1000 a second)
        a.view.log.push(EV_MIDI_IN, MidiMsg(kind: MIDI_CC, channel: 1, data1: uint8(k), data2: uint8(pass and 0x7F)), t)
      synced = session_begin(a, STD10.name, t) == BR_SYNCED
      if synced: recorder.rec_end()
      let n = min(48, ring_avail(mirror_ring))   # (core0 sends ~12 KB/s of it meanwhile)
      for k in 0 ..< (if synced: ring_avail(mirror_ring) else: n): raw.add ring_peek(mirror_ring, k)
      ring_take(mirror_ring, (if synced: ring_avail(mirror_ring) else: n))
      inc pass
    check synced
    check raw.len > 2 and raw[0] == RING_SEGMENT
    var bytes = raw[2 .. ^1]
    for b in bytes: check b < 0x80        # (no gap)
    var b = UiApp.init(STD10, default_config())
    var at = 0'u32
    check play_sync(bytes, b, at) == SR_OK
    check at == t
    check model_hash(b) == model_hash(a)
    set_mirror_want(0)

  test "core1's session: nothing till wanted, then a stream from a SYNC; a gap starts another":
    fresh_ring()
    set_mirror_want(0)
    var cfg = default_config()
    xcore_init(cfg)
    var ui = UiApp.init(STD10, cfg)
    start_mirroring(addr ui)
    var t = 100'u32
    for _ in 0 ..< 5:
      discard ui.tick(t)
      t += 10
    check ring_avail(mirror_ring) == 0 and session.state == MS_IDLE
    set_mirror_want(1)
    for _ in 0 ..< 20:
      discard ui.tick(t)
      t += 10
    check session.state == MS_LIVE and session.epoch == 1 and recorder.syncs == 1
    check ring_peek(mirror_ring, 0) == RING_SEGMENT and ring_peek(mirror_ring, 1) == 1
    # Nobody takes the ring: it fills, breaks, and a new stream starts once there's room.
    var k = 0
    while recorder.gapped == false and session.state == MS_LIVE and k < 5000:
      send_input(InputEvent(kind: IN_ENC_TURN, delta: 1, ticks_ms: t))
      discard ui.tick(t)
      t += 10
      inc k
    check session.state == MS_START
    ring_take(mirror_ring, ring_avail(mirror_ring))
    for _ in 0 ..< 20:
      discard ui.tick(t)
      t += 10
    check session.state == MS_LIVE and session.epoch == 2
    # A CHECK once a second.
    let checks = recorder.checks
    for _ in 0 ..< 250:
      discard ui.tick(t)
      t += 10
      ring_take(mirror_ring, ring_avail(mirror_ring))
    check recorder.checks - checks >= 2
    set_mirror_want(0)
    discard ui.tick(t)
    check session.state == MS_IDLE
    link_mode = LM_LIVE
    rec_sink = nil

suite "MIRROR_TEST":
  test "N bytes in whole frames of the pattern, then the end with the pedal's counts":
    discard app_rules_reset()
    var app = booted(STD10, default_config())
    var req: seq[uint8]
    req.put_num(1000, 5)
    req.put_num(96, 2)
    req.add 2
    app.hal.sysex_in_queue.add HalSysex(bytes: encode(Frame(cmd: CMD_MIRROR_TEST, seq: 5, body: req)),
                                        port: PORT_USB)
    var frames: seq[Frame]
    for _ in 0 ..< 20:
      discard app.tick()
      for m in app.hal.midi_out:
        var f: Frame
        if decode(m, f): frames.add f
      app.hal.midi_out = @[]
    check frames[0].cmd == CMD_ACK and frames[0].seq == 5
    var off = 0
    for f in frames[1 .. ^2]:
      check f.cmd == CMD_MIRROR
      check encode(f).len <= 96
      check int(get_num(f.body, 0, 5)) == off
      for i in 5 ..< f.body.len: check f.body[i] == uint8((off + i - 5) and 0x7F)
      off += f.body.len - 5
    check off == 1000
    let last = frames[^1]
    check last.cmd == CMD_MIRROR and int(get_num(last.body, 0, 5)) == 1000
    check int(get_num(last.body, 10, 5)) == frames.len - 2   # the data frames it sent
