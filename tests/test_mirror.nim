## Mirror mode (MIRROR.md): the record stream round-trips what core1 took, and
## MIRROR_TEST streams whole frames. (The lockstep proof itself, two whole
## UIs compared pass by pass, is sim/host/mirror_selftest.mjs.) Included from
## test_all (after test_sysex, whose helpers it uses).

import ../src/icaptain/mirror
import ../src/icaptain/sysex/mirror_test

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
          st.sw_led[rng.rand(MaxSwitches - 1)] = int16(rng.rand(-1 .. 30000))
        st.enc_value = int32(rng.rand(-100000 .. 100000))
        st.status_text[rng.rand(StatusLen - 1)] = char(rng.rand(32 .. 255))
        p.status = st
      if k mod 7 == 0:
        p.logs.add LogEntry(ticks_ms: t - 3, kind: EV_MIDI_IN, midi_kind: MIDI_CC, channel: 16,
                            data1: 200, data2: 127)
        p.logs.add LogEntry(ticks_ms: 0, kind: EV_RADIO, channel: 40, data1: 255, data2: 0)
      if k mod 5 == 0:
        p.inputs.add InputEvent(kind: IN_ENC_TURN, delta: -3, ticks_ms: t - 2)
        p.inputs.add InputEvent(kind: IN_SWITCH, index: 9, down: true, ticks_ms: t + 1)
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
    var c: Command
    check not take_command(c)

suite "MIRROR_TEST":
  test "N bytes in whole frames of the pattern, then the end with the pedal's counts":
    discard app_rules_reset()
    var app = IoApp.init(STD10, default_config())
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
