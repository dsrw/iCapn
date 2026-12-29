## Connecting the editor (PEDAL-CONNECT.md, SYSEX.md): who's there, which
## rig, the stream, driving, the mode, SHOW and the pedal's own settings.
## Included from test_all (after test_sysex, whose imports it shares).

import std/[times, monotimes, strutils]

proc sj(text: string): JsonNode = std_json.parse_json(text)
proc key_len(j: JsonNode, k: string): int = std_json.len(std_json.`[]`(j, k))
proc path_str(j: JsonNode, a, b: string): string =
  let x = std_json.`{}`(j, a)
  if x == nil: "" else: std_json.get_str(std_json.`{}`(x, b))
proc path_int(j: JsonNode, a, b: string): int =
  std_json.get_int(std_json.`{}`(std_json.`{}`(j, a), b))
import ../src/icaptain/sysex/stream as event_stream
import ../src/icaptain/[rig, ui_core]
import ../src/icaptain/rules/upload
from ../src/icaptain/rules/player import knob_editing, EDIT_TIMEOUT_MS
from ../src/icaptain/rules/program import H_HOLD_MS, hdr, FORMAT_VERSION, fnv1a

proc out_frames(app: var IoApp): seq[Frame] =
  ## Our frames the pedal sent (taken; other MIDI stays for `midi_of`).
  var rest: seq[seq[uint8]]
  for m in app.hal.midi_out:
    var f: Frame
    if decode(m, f): result.add f else: rest.add m
  app.hal.midi_out = rest

proc send(app: var IoApp, frame: seq[uint8]): seq[Frame] =
  ## One command, one pass; what came back (replies and events).
  app.hal.sysex_in_queue.add HalSysex(bytes: frame, port: PORT_USB)
  discard app.tick()
  app.out_frames()

proc later(app: var IoApp, ms: int) =
  ## Move the pedal's clock on (the host HAL's is the real one).
  app.hal.start = app.hal.start - init_duration(milliseconds = ms)

proc events(frames: seq[Frame]): seq[StreamEvent] =
  for f in frames:
    if f.cmd == CMD_EVENT: result.add decode_events(f.body)

proc pass(app: var IoApp, ms = 25): seq[StreamEvent] =
  ## Time passes, a pass runs: the events it sent.
  app.later(ms)
  discard app.tick()
  app.out_frames().events

proc input(kind: uint8, index, value: int): seq[uint8] =
  result = @[kind, uint8(index)]
  result.put_num(uint32(value), 2)

proc reply_of(fs: seq[Frame]): Frame =
  for f in fs:
    if f.cmd != CMD_EVENT: return f

proc midi_of(app: var IoApp): seq[seq[uint8]] =
  ## MIDI out that isn't ours (each message once: the host HAL records it
  ## for every port it went to).
  for m in app.hal.midi_out:
    var f: Frame
    if not decode(m, f) and (result.len == 0 or result[^1] != m): result.add m
  app.hal.midi_out = @[]

suite "the rig's fingerprint":
  test "FNV-1a over the rig's part in its binary form; the pedal's own settings don't count":
    var c = default_config()
    c.switches[2].advanced = true
    c.advanced_src = "\x00{\"gear\":{}}"
    check rig_fingerprint(c) == fnv1a(config_blob(rig_part(c)))
    check rig_fingerprint(c) == blob_fingerprint(config_blob(c))
    var d = c
    d.system.brightness = 5                    # the pedal's own
    d.system.rig_id = "other"                  # the bookkeeping
    check rig_fingerprint(d) == rig_fingerprint(c)
    d.switches[0].cc = 99                      # the rig
    check rig_fingerprint(d) != rig_fingerprint(c)

suite "the editor's stream (sysex/stream)":
  test "subscribing sends the state first, then what changes":
    var s: EventStream
    check s.take(0).len == 0                     # not subscribed: nothing
    s.start(leds = 2, jacks = 1)
    s.set_led(0, 0x112233); s.set_led(1, 0)
    s.set_jack(0, 40)
    s.set_page(1)
    var f: Frame
    check decode(s.take(0), f) and f.cmd == CMD_EVENT and f.seq == 0
    var ev = decode_events(f.body)
    check ev.len == 4
    check ev[0].kind == EV_LED and ev[0].index == 0 and ev[0].value == 0x112233
    check ev[2].kind == EV_JACK and ev[2].value == 40
    check ev[3].kind == EV_PAGE and ev[3].value == 1
    s.add_switch(3, true, false)
    check s.take(5).len == 0                     # too soon: it waits
    s.add_switch(3, false, true)
    s.add_turn(2, false); s.add_turn(1, false)  # coalesced
    s.add_push(true, false)
    s.add_midi(true, ROUTE_USB or ROUTE_RADIO, [0xB1'u8, 20, 127])
    s.add_midi(false, ROUTE_USB, [0xC2'u8, 5])
    s.add_config(true, false, 0xCAFEF00D'u32)
    s.set_jack(0, 41)                            # inside the deadband: not sent
    s.set_led(1, 0)                              # unchanged: not sent
    check decode(s.take(25), f) and f.seq == 1
    ev = decode_events(f.body)
    check ev[0].kind == EV_SWITCH and ev[0].index == 3 and ev[0].down and not ev[0].driven
    check ev[1].kind == EV_SWITCH and not ev[1].down and ev[1].driven
    check ev[2].kind == EV_PUSH and ev[2].down
    check ev[3].kind == EV_MIDI and ev[3].route == (ROUTE_OUT or ROUTE_USB or ROUTE_RADIO) and
          ev[3].bytes == @[0xB1'u8, 20, 127]
    check ev[4].kind == EV_MIDI and ev[4].route == ROUTE_USB and ev[4].bytes == @[0xC2'u8, 5]
    check ev[5].kind == EV_CONFIG and ev[5].rig and not ev[5].settings and
          uint32(ev[5].value) == 0xCAFEF00D'u32
    check ev[6].kind == EV_TURN and ev[6].value == 3
    check ev.len == 7
    s.set_jack(0, 127)
    check decode(s.take(50), f)
    check decode_events(f.body) == @[StreamEvent(kind: EV_JACK, index: 0, value: 127)]

  test "the program's memories: all at first, a few a frame, then what changes":
    var s: EventStream
    s.start(leds = 0, jacks = 0)
    var vals = new_seq[int32](STATES_PER_FRAME + 3)
    vals[1] = 1; vals[2] = -5
    s.set_states(vals)
    var f: Frame
    check decode(s.take(0), f)
    var ev = decode_events(f.body).filter_it(it.kind == EV_STATE)   # (and the page)
    check ev.len == STATES_PER_FRAME and ev[1] == StreamEvent(kind: EV_STATE, index: 1, value: 1)
    check ev[2].value == -5
    check decode(s.take(25), f) and decode_events(f.body).len == 3      # the rest
    check s.take(50).len == 0                                            # nothing new
    vals[4] = 2
    s.set_states(vals)
    check decode(s.take(75), f)
    check decode_events(f.body) == @[StreamEvent(kind: EV_STATE, index: 4, value: 2)]
    s.set_states([1'i32])                                                # another program: all news
    check decode(s.take(100), f)
    check decode_events(f.body) == @[StreamEvent(kind: EV_STATE, index: 0, value: 1)]
    s.resend_states()                                                    # (one the same size)
    check decode(s.take(125), f)
    check decode_events(f.body) == @[StreamEvent(kind: EV_STATE, index: 0, value: 1)]

  test "it's bounded: too much in one frame is dropped and counted":
    var s: EventStream
    s.start(leds = 10, jacks = 2)
    discard s.take(0)
    for i in 0 ..< 200: s.add_midi(true, ROUTE_USB, [0xB0'u8, 1, uint8(i and 0x7F)])
    for i in 0 ..< 10: s.set_led(i, 0x123456)                  # and everything else at once
    s.set_jack(0, 60); s.set_jack(1, 90)
    s.set_page(3)
    s.set_knob_edit(2, 1)
    s.set_states(new_seq[int32](60))
    let fr = s.take(100)
    check fr.len <= MAX_FRAME
    var f: Frame
    check decode(fr, f)
    let ev = decode_events(f.body)
    check ev[^1].kind == EV_DROPPED and ev[^1].value == 200 - EVENT_BODY_MAX div 5
    s.stop()
    s.add_switch(0, true, false)
    check s.take(200).len == 0

suite "connecting the editor (core0)":
  setup:
    discard app_rules_reset()
    var h = Hal.init(STD10)
    h.flash_clear()
    var app = booted(STD10, default_config())

  test "who's there: INFO and the board":
    let f = app.send(encode(Frame(cmd: CMD_HELLO, seq: 3))).reply_of
    check f.cmd == CMD_INFO and f.seq == 3
    let i = decode_info(f.body)
    check i.protocol == PROTOCOL_VERSION
    check cast[string](i.unique_id) == "ICAPTEST"
    check i.version == [int(FIRMWARE_VERSION[0]), int(FIRMWARE_VERSION[1]), int(FIRMWARE_VERSION[2])]
    check i.program_format == FORMAT_VERSION and i.mode == MODE_PLAYING and not i.subscribed
    check i.rig_fingerprint == rig_fingerprint(app.engine.config) and i.rig_id == ""
    check i.firmware == FIRMWARE_NAME
    check i.build_id == SIM_BUILD_ID         # which build: the editor compares it with the one it carries
    check not i.foreign                      # the RP2040's (the ESP32-S3's says so: ESP32-S3.md)
    check i.chunk == CHUNK_BYTES and i.window == UPLOAD_WINDOW # uploads: 1 KB chunks, several in flight
    app.hal.sysex_in_queue.add HalSysex(bytes: encode(Frame(cmd: CMD_HELLO, seq: 4)), port: PORT_AIR)
    discard app.tick()
    check decode_info(app.out_frames()[0].body).window == 1   # over the radio (no flow control): one at a time
    var board: seq[uint8]
    while true:
      let d = app.send(read_frame(TARGET_BOARD, board.len)).reply_of
      check d.cmd == CMD_DATA_OUT
      let chunk = unpack7(d.body.to_open_array(6, d.body.len - 1))
      if chunk.len == 0: break
      board.add chunk
    let j = sj(cast[string](board))
    check j.key_len("switches") == 10 and j.path_int("display", "label_chars") == STD10.display.label_chars
    check j.key_len("expression") == 2 and std_json.has_key(j, "radio")
    check j.key_len("rows") == 2 and load_board_override(cast[string](board), STD10).switch_rows == STD10.rows
    check app.send(connect_frame(CMD_CLEAR, @[TARGET_BOARD])).reply_of.cmd == CMD_NAK

  test "subscribed, the pedal streams its inputs, LEDs, MIDI both ways and the page":
    app.engine.config.switches[0].feedback_mode = FB_AUTO   # its light follows it
    let r = app.send(connect_frame(CMD_SUBSCRIBE, @[1'u8, 0, 0]))
    check r.reply_of.cmd == CMD_ACK
    check r.events.len == 10 + 2 + 1 + 1 + 1 + 1   # the LEDs, the jacks, the page, the backlight, the screen and the pads as they are
    check StreamEvent(kind: EV_SCREEN, value: 0) in r.events   # home
    check StreamEvent(kind: EV_PADS, value: 0) in r.events     # (no pad controls)
    var ev = app.pass()
    check ev.len == 0                              # then only what changes
    app.hal.sw_down[0] = true
    ev = app.pass()
    check StreamEvent(kind: EV_SWITCH, index: 0, down: true) in ev
    var sent = false
    for e in ev:
      if e.kind == EV_MIDI and (e.route and ROUTE_OUT) != 0 and e.bytes == @[0xB0'u8, 1, 127]: sent = true
    check sent
    var lit = false
    for e in ev:
      if e.kind == EV_LED and e.index == 0: lit = true
    check lit                                      # its light changed
    app.hal.sw_down[0] = false
    app.hal.midi_in_queue.add HalMidiIn(msg: cc(3, 7, 64), port: PORT_USB)
    app.hal.adc[0] = 90
    ev = app.pass()
    check StreamEvent(kind: EV_SWITCH, index: 0) in ev
    check StreamEvent(kind: EV_MIDI, route: ROUTE_USB, bytes: @[0xB2'u8, 7, 64]) in ev
    check StreamEvent(kind: EV_JACK, index: 0, value: 90) in ev
    discard app.midi_of()
    check app.send(connect_frame(CMD_SUBSCRIBE, @[0'u8, 0, 0])).reply_of.cmd == CMD_ACK
    app.hal.sw_down[1] = true
    check app.pass().len == 0                      # unsubscribed: quiet

  test "the streamed lights are the switches' colors before the pedal's brightness":
    app.engine.config.switches[0].feedback_mode = FB_AUTO
    discard app.send(connect_frame(CMD_SUBSCRIBE, @[1'u8, 0, 0]))
    discard app.pass()
    let was = app.engine.config.system.brightness
    app.engine.config.system.brightness = 0                  # a dark room: the LEDs off
    app.hal.sw_down[0] = true
    var ev = app.pass()
    var seen = -1
    for e in ev:
      if e.kind == EV_LED and e.index == 0: seen = int(e.value)
    let px = app.hal.pixels[0]
    check px.r == 0 and px.g == 0 and px.b == 0              # dark on the pedal
    let own = app.engine.config.palette.led_of(app.engine.shade_of(0))
    app.hal.sw_down[0] = false
    discard app.pass()
    check seen == ((int(own.r) shl 16) or (int(own.g) shl 8) or int(own.b))
    check seen > 0                                           # the editor still sees its color
    app.engine.config.system.brightness = was
    check app.send(connect_frame(CMD_SUBSCRIBE, @[0'u8, 0, 0])).reply_of.cmd == CMD_ACK

  test "a command sent again (its answer lost) is answered again, not done again":
    discard app.midi_of()
    let press = connect_frame(CMD_INPUT, input(INPUT_SWITCH, 2, 1))
    check app.send(press).reply_of.cmd == CMD_ACK
    discard app.pass()
    check app.send(connect_frame(CMD_INPUT, input(INPUT_SWITCH, 2, 0))).reply_of.cmd == CMD_ACK
    discard app.pass()
    check app.midi_of() == @[@[0xB0'u8, 3, 127], @[0xB0'u8, 3, 0]]   # pressed and let go
    check app.send(press).reply_of.cmd == CMD_ACK       # the press's frame again: its answer again
    discard app.pass()
    check app.midi_of().len == 0                       # not pressed again
    var bad = connect_frame(CMD_INPUT, input(INPUT_SWITCH, 2, 1))
    bad[8] = bad[8] xor 1                              # garbled on the way
    let r = app.send(bad).reply_of
    check r.cmd == CMD_NAK and r.body[0] == uint8(ord(SE_CHECK))
    discard app.pass()
    check app.midi_of().len == 0                       # nothing done with it
    check app.send(connect_frame(CMD_INPUT, input(INPUT_SWITCH, 2, 1))).reply_of.cmd == CMD_ACK
    discard app.pass()
    discard app.send(connect_frame(CMD_INPUT, input(INPUT_SWITCH, 2, 0)))
    discard app.pass()
    check app.midi_of() == @[@[0xB0'u8, 3, 127], @[0xB0'u8, 3, 0]]   # a new press is one

  test "driven: the editor presses, turns and moves, as if on the pedal":
    discard app.send(connect_frame(CMD_SUBSCRIBE, @[1'u8, 0, 0]))
    discard app.pass()
    check app.send(connect_frame(CMD_INPUT, input(INPUT_SWITCH, 2, 1))).reply_of.cmd == CMD_ACK
    var ev = app.pass()
    check StreamEvent(kind: EV_SWITCH, index: 2, down: true, driven: true) in ev
    check app.midi_of() == @[@[0xB0'u8, 3, 127]]
    discard app.send(connect_frame(CMD_INPUT, input(INPUT_SWITCH, 2, 0)))
    ev = app.pass()
    check StreamEvent(kind: EV_SWITCH, index: 2, down: false, driven: true) in ev
    # a press and its release in one pass both count
    app.hal.midi_out = @[]
    app.hal.sysex_in_queue.add HalSysex(bytes: connect_frame(CMD_INPUT, input(INPUT_SWITCH, 0, 1)), port: PORT_USB)
    app.hal.sysex_in_queue.add HalSysex(bytes: connect_frame(CMD_INPUT, input(INPUT_SWITCH, 0, 0)), port: PORT_USB)
    for _ in 0 .. 3: discard app.tick()
    check app.midi_of() == @[@[0xB0'u8, 1, 127], @[0xB0'u8, 1, 0]]
    discard app.send(connect_frame(CMD_INPUT, input(INPUT_TURN, 0, TURN_BIAS - 2)))
    ev = app.pass()
    check StreamEvent(kind: EV_TURN, value: -2, driven: true) in ev
    discard app.send(connect_frame(CMD_INPUT, input(INPUT_JACK, 0, 100)))
    ev = app.pass()
    check StreamEvent(kind: EV_JACK, index: 0, value: 100) in ev
    app.hal.adc[0] = 30                            # the real pedal moves: it's the pedal's again
    ev = app.pass()
    check StreamEvent(kind: EV_JACK, index: 0, value: 30) in ev
    check app.send(connect_frame(CMD_INPUT, input(INPUT_SWITCH, 40, 1))).reply_of.cmd == CMD_NAK
    check app.send(connect_frame(CMD_INPUT, input(9, 0, 1))).reply_of.cmd == CMD_NAK

  test "editing: inputs are reported, not acted on":
    discard app.send(connect_frame(CMD_SUBSCRIBE, @[1'u8, 0, 0]))
    discard app.pass()
    # a press while playing, released while editing: the release still goes
    app.hal.sw_down[0] = true
    discard app.pass()
    check app.midi_of() == @[@[0xB0'u8, 1, 127]]
    check app.send(connect_frame(CMD_MODE, @[MODE_EDITING])).reply_of.cmd == CMD_ACK
    app.hal.sw_down[0] = false
    discard app.pass()
    check app.midi_of() == @[@[0xB0'u8, 1, 0]]
    let led_before = app.engine.sw[3].led
    app.hal.sw_down[3] = true
    var ev = app.pass()
    check StreamEvent(kind: EV_SWITCH, index: 3, down: true) in ev
    app.hal.sw_down[3] = false
    ev = app.pass()
    for e in ev: check e.kind != EV_MIDI and e.kind != EV_LED
    check app.midi_of().len == 0 and not app.engine.sw[3].is_on and app.engine.sw[3].led == led_before
    app.hal.adc[0] = 120
    ev = app.pass()
    check StreamEvent(kind: EV_JACK, index: 0, value: 120) in ev
    check app.midi_of().len == 0                   # the jack's reported, not sent
    let info = decode_info(app.send(encode(Frame(cmd: CMD_HELLO))).reply_of.body)
    check info.mode == MODE_EDITING and info.subscribed
    check app.send(connect_frame(CMD_MODE, @[MODE_PLAYING])).reply_of.cmd == CMD_ACK
    app.hal.sw_down[3] = true
    discard app.pass()
    # playing again: the jack where it is now, and the press
    check app.midi_of() == @[@[0xB0'u8, 4, 127], @[0xB0'u8, 25, 120]]
    check app.send(connect_frame(CMD_MODE, @[7'u8])).reply_of.cmd == CMD_NAK

  test "the subscription's lease: a quiet editor is dropped, and the pedal plays again":
    discard app.send(connect_frame(CMD_SUBSCRIBE, @[1'u8, 2, 0]))      # 2 s
    discard app.send(connect_frame(CMD_MODE, @[MODE_EDITING]))
    discard app.send(connect_frame(CMD_SHOW, @[SHOW_HOME, 0, 0]))
    discard app.send(connect_frame(CMD_INPUT, input(INPUT_SWITCH, 5, 1)))
    discard app.pass(1500)
    discard app.send(encode(Frame(cmd: CMD_HELLO)))                    # still there
    discard app.pass(1500)
    check app.stream.on and app.remote.editing
    discard app.pass(1000)
    check not app.stream.on and not app.remote.editing and app.remote.show == SHOW_RELEASE
    check app.pass().len == 0                      # no more events
    app.hal.sw_down[1] = true                      # playing again
    discard app.pass()
    check app.midi_of() == @[@[0xB0'u8, 2, 127]]

  test "the pedal's own settings, on their own":
    let f = app.send(connect_frame(CMD_SETTINGS_READ)).reply_of
    check f.cmd == CMD_SETTINGS and f.body.len == 10 * 3
    check f.body[0] == uint8(ord(PS_BRIGHTNESS)) and int(get_num(f.body, 1, 2)) == default_system().brightness
    let fp = app.rig_fp
    var b: seq[uint8]
    b.add uint8(ord(PS_BRIGHTNESS)); b.put_num(30, 2)
    b.add uint8(ord(PS_RADIO_ID)); b.put_num(200, 2)
    b.add uint8(ord(PS_THRU_USB)); b.put_num(1, 2)
    let a = app.send(connect_frame(CMD_SETTINGS_WRITE, b)).reply_of
    check a.cmd == CMD_ACK and get_num(a.body, 1, 5) == 3
    check app.engine.config.system.brightness == 30 and app.engine.config.system.radio_id == 200
    check app.engine.config.system.thru_usb
    check app.rig_fp == fp and not app.engine.config.system.rig_edited
    var c: Config
    check take_uploaded_config(c) and c.system.brightness == 30   # core1 shows it
    var bad: seq[uint8]
    bad.add uint8(ord(PS_BRIGHTNESS)); bad.put_num(10, 2)
    bad.add uint8(ord(PS_RADIO_ID)); bad.put_num(300, 2)
    let n = app.send(connect_frame(CMD_SETTINGS_WRITE, bad)).reply_of
    check n.cmd == CMD_NAK and n.body[0] == uint8(ord(SE_INVALID)) and get_num(n.body, 1, 5) == uint32(ord(PS_RADIO_ID))
    check app.engine.config.system.brightness == 30            # all or none
    app.later(3000)
    discard app.tick()
    var back = default_config()
    load_config_blob(app.hal.flash_load(), back)
    check back.system.brightness == 30                         # saved
    # What USB connects to: kept for the next power-on, nothing changes now.
    var u: seq[uint8]
    u.add uint8(ord(PS_USB_ROLE)); u.put_num(1, 2)
    check app.send(connect_frame(CMD_SETTINGS_WRITE, u)).reply_of.cmd == CMD_ACK
    check app.engine.config.system.usb_role == UR_GEAR and not app.usb_gear
    u = @[]
    u.add uint8(ord(PS_USB_ROLE)); u.put_num(2, 2)
    check app.send(connect_frame(CMD_SETTINGS_WRITE, u)).reply_of.cmd == CMD_NAK
    u = @[]
    u.add uint8(ord(PS_USB_ROLE)); u.put_num(0, 2)
    check app.send(connect_frame(CMD_SETTINGS_WRITE, u)).reply_of.cmd == CMD_ACK

  test "the rig: an upload is its synced version; the pedal's menus mark it edited, its own settings don't":
    var cfg = default_config()
    cfg.system.name = "Gig"
    cfg.system.rig_id = "rig-1"
    cfg.system.brightness = 5                    # the pedal's own: kept
    cfg.expression[0].cal_max = 90               # calibration: kept
    app.engine.config.expression[0].cal_max = 100
    discard app.send(connect_frame(CMD_SUBSCRIBE, @[1'u8, 0, 0]))
    discard app.pass()
    for fr in host_frames(TARGET_CONFIG, config_blob(cfg).to_bytes): discard app.send(fr)
    let sys = app.engine.config.system
    check sys.name == "Gig" and sys.rig_id == "rig-1" and sys.brightness == default_system().brightness
    check app.engine.config.expression[0].cal_max == 100
    check sys.rig_version == blob_fingerprint(config_blob(cfg)) and not sys.rig_edited
    check app.rig_fp == sys.rig_version
    var i = decode_info(app.send(encode(Frame(cmd: CMD_HELLO))).reply_of.body)
    check i.rig_id == "rig-1" and i.rig_version == i.rig_fingerprint and not i.rig_edited
    # core1 sends the config after a brightness change: not the rig
    var c = app.engine.config
    c.system.brightness = 40
    c.system.rig_version = 0                     # core1's copy of the bookkeeping doesn't count
    send_config(c)
    var ev = app.pass()
    check StreamEvent(kind: EV_CONFIG, settings: true, value: int(app.rig_fp)) in ev
    check not app.engine.config.system.rig_edited and app.engine.config.system.rig_version == sys.rig_version
    # ...and after a change to a switch: the rig's edited
    c = app.engine.config
    c.switches[0].cc = 77
    send_config(c)
    ev = app.pass()
    check app.engine.config.system.rig_edited
    check app.rig_fp != sys.rig_version and app.rig_fp == rig_fingerprint(app.engine.config)
    check StreamEvent(kind: EV_CONFIG, rig: true, value: int(app.rig_fp)) in ev
    i = decode_info(app.send(encode(Frame(cmd: CMD_HELLO))).reply_of.body)
    check i.rig_edited and i.rig_version == sys.rig_version
    # it's kept in flash
    app.later(3000)
    discard app.tick()
    var app2 = booted(STD10, default_config())
    check app2.engine.config.system.rig_edited and app2.engine.config.system.rig_id == "rig-1"
    check app2.rig_fp == app.rig_fp

suite "the rig's fingerprint: the editor's and the pedal's agree":
  test "a document's upload, on the pedal and back from its flash":
    var doc = sj(DEMO_TREE)
    doc["editor"] = %*{"id": "rig-demo", "history": ["x"]}
    let up = default_upload(doc)
    check up.program.len > 0
    let blob = cast[string](up.config)
    check not cast[string](up.program).contains("rig-demo")    # not in the program
    let editor_fp = blob_fingerprint(blob)
    discard app_rules_reset()
    var h = Hal.init(STD10)
    h.flash_clear()
    var app = booted(STD10, default_config())
    var r: seq[Frame]
    for fr in host_frames(TARGET_RULES, up.program) & host_frames(TARGET_CONFIG, up.config.to_bytes):
      r.add app.send(fr)
    for f in r: check f.cmd == CMD_ACK
    check app.rules_on
    check app.rig_fp == editor_fp and app.engine.config.system.rig_id == "rig-demo"
    var app2 = booted(STD10, default_config())             # after a restart
    check rig_fingerprint(app2.engine.config) == editor_fp
    # read back into a document, it's the same rig
    let parts = blob_parts(config_blob(app2.engine.config))
    let back = merge(parts[1], source_json(parts[3]), sj(parts[0]), sj(parts[2])).doc
    check back.path_str("editor", "id") == "rig-demo"

  test "only the rig counts":
    var c = default_config()
    let fp = rig_fingerprint(c)
    var d = c
    d.system.brightness = 3; d.system.radio_id = 99; d.system.thru_din = true
    d.system.show_battery = false; d.system.battery_charging = true
    d.expression[1].cal_min = 20
    d.system.rig_id = "x"; d.system.rig_version = 5; d.system.rig_edited = true
    d.switches.add default_switch(11)                          # a board's padding
    check rig_fingerprint(d) == fp and same_rig(c, d)
    for change in 0 .. 6:
      var e = c
      case change
      of 0: e.system.name = "Other"
      of 1: e.system.encoder_use = EU_MIDI
      of 2: e.switches[4].color = 3
      of 3: e.palette.colors.set_len(5)
      of 4: e.system.unlit_level = 20                          # the rig's unlit brightness
      of 5: e.switches[4].unlit_level = 0
      else: e.advanced_src = "\0{}"
      check rig_fingerprint(e) != fp and not same_rig(c, e)

suite "an editor's screen on the pedal (core1)":
  setup:
    discard app_rules_reset()
    var h = Hal.init(STD10)
    h.flash_clear()
    var app = booted(STD10, default_config())
    var ui = UiApp.init(STD10, app.engine.config)
    block:                       # what earlier tests left between the cores
      var ev: InputEvent
      while take_input(ev): discard
      var e: LogEntry
      while take_log(e): discard
      var c: Config
      discard take_uploaded_config(c)

  proc both(app: var IoApp, ui: var UiApp, ms = 25) =
    app.later(ms)
    discard app.tick()
    discard ui.tick(app.hal.ticks_ms)
    discard app.tick()

  test "core1 holds a stand-in for the advanced source; core0 keeps it, a gear preset drops it":
    var cfg = default_config()
    cfg.switches[1].advanced = true
    cfg.advanced_src = "\x00{\"gear\":{}}" & repeat('s', 2000)
    for fr in host_frames(TARGET_CONFIG, config_blob(cfg).to_bytes): discard app.send(fr)
    app.both(ui)
    check app.engine.config.advanced_src == cfg.advanced_src
    check ui.view.config.advanced_src == ""            # (core1 never reads it)
    check ui.view.config.switches[1].advanced
    ui.view.config.switches[0].cc = 77                 # an edit on the pedal
    app.both(ui, 60)                                   # (core1 sends it on its cadence)
    app.both(ui)
    check app.engine.config.switches[0].cc == 77
    check app.engine.config.advanced_src == cfg.advanced_src
    check app.engine.config.system.rig_edited
    new_rig(ui.view.config)                  # a new rig, on the pedal
    app.both(ui, 60)
    app.both(ui)
    check app.engine.config.system.name == clovis_comet().system.name
    check app.engine.config.advanced_src == ""

  test "SHOW goes to a control's settings and locks it; editing, only the highlight moves":
    discard app.send(connect_frame(CMD_MODE, @[MODE_EDITING]))
    check app.send(connect_frame(CMD_SHOW, @[SHOW_CONTROL, KIND_SWITCH, 2])).reply_of.cmd == CMD_ACK
    app.both(ui)
    check ui.ui.screen == SC_EDIT and ui.ui.edit_kind == EK_SWITCH and ui.ui.edit_index == 2
    let cfg_before = ui.view.config
    let sel = ui.ui.sel
    discard app.send(connect_frame(CMD_INPUT, input(INPUT_TURN, 0, TURN_BIAS + 1)))
    app.both(ui)
    check ui.ui.sel != sel and not ui.ui.editing
    discard app.send(connect_frame(CMD_INPUT, input(INPUT_PUSH, 0, 1)))   # push: nothing
    app.both(ui)
    app.both(ui, 1500)                                                    # held: no way out
    discard app.send(connect_frame(CMD_INPUT, input(INPUT_PUSH, 0, 0)))
    app.both(ui)
    check ui.ui.screen == SC_EDIT and not ui.ui.editing and ui.view.config == cfg_before
    app.hal.sw_down[5] = true                                             # a switch: nothing
    app.both(ui)
    check ui.ui.screen == SC_EDIT and app.midi_of().len == 0
    app.hal.sw_down[5] = false
    app.both(ui)
    check app.send(connect_frame(CMD_SHOW, @[SHOW_CONTROLS, 0, 0])).reply_of.cmd == CMD_ACK
    app.both(ui)
    check ui.ui.screen == SC_CONTROL_LIST
    check app.send(connect_frame(CMD_SHOW, @[SHOW_CONTROL, KIND_EXPRESSION, 1])).reply_of.cmd == CMD_ACK
    app.both(ui)
    check ui.ui.screen == SC_EDIT and ui.ui.edit_kind == EK_EXP and ui.ui.edit_index == 1
    check app.send(connect_frame(CMD_SHOW, @[SHOW_CONTROL, KIND_SWITCH, 10])).reply_of.cmd == CMD_NAK
    check app.send(connect_frame(CMD_SHOW, @[SHOW_RELEASE, 0, 0])).reply_of.cmd == CMD_ACK
    app.both(ui)
    check ui.ui.screen == SC_MAIN

  test "SHOW goes through the menus as they are: the rig's screens by Rig, the pedal's from Setup":
    proc path(ui: UiApp): seq[Screen] =
      for e in ui.ui.stack: result.add e.screen
    proc on_row(ui: UiApp, i: int, act: ItemAct): bool =
      ## The stack's `i`th screen has `act`'s row highlighted.
      var u = ui.ui
      u.stack.set_len(i + 1)
      u.sel == u.item_row(ui.view.config, act)
    check app.send(connect_frame(CMD_SHOW, @[SHOW_PALETTE, 0, 0])).reply_of.cmd == CMD_ACK
    app.both(ui)
    check ui.path == @[SC_MAIN, SC_SETUP, SC_RIG, SC_PALETTE]
    check ui.on_row(1, AC_NAV_RIG) and ui.on_row(2, AC_NAV_PALETTE)
    check app.send(connect_frame(CMD_SHOW, @[SHOW_CONTROL, KIND_SWITCH, 1])).reply_of.cmd == CMD_ACK
    app.both(ui)
    check ui.path == @[SC_MAIN, SC_SETUP, SC_RIG, SC_CONTROLS, SC_CONTROL_LIST, SC_EDIT]
    check ui.on_row(1, AC_NAV_RIG) and ui.on_row(2, AC_NAV_CONTROLS)
    check app.send(connect_frame(CMD_SHOW, @[SHOW_DISPLAY, 0, 0])).reply_of.cmd == CMD_ACK
    app.both(ui)
    check ui.path == @[SC_MAIN, SC_SETUP, SC_DISPLAY] and ui.on_row(1, AC_NAV_DISPLAY)
    check app.send(connect_frame(CMD_SHOW, @[SHOW_SYSTEM, 0, 0])).reply_of.cmd == CMD_ACK
    app.both(ui)
    check ui.path == @[SC_MAIN, SC_SETUP, SC_SYSTEM] and ui.on_row(1, AC_NAV_SYSTEM)
    check ui.ui.items(ui.view.config)[ui.ui.sel].kind != II_NOTE       # not on About
    # Let go to stay: the menus carry on, and back goes the way it came.
    check app.send(connect_frame(CMD_SHOW, @[SHOW_PALETTE, 0, 0])).reply_of.cmd == CMD_ACK
    check app.send(connect_frame(CMD_SHOW, @[SHOW_RELEASE, RELEASE_STAY, 0])).reply_of.cmd == CMD_ACK
    app.both(ui)
    check ui.ui.screen == SC_PALETTE and not ui.ui.locked
    discard app.send(connect_frame(CMD_INPUT, input(INPUT_HOLD, 0, 0)))
    app.both(ui)
    check ui.ui.screen == SC_RIG and ui.on_row(2, AC_NAV_PALETTE)
    discard app.send(connect_frame(CMD_INPUT, input(INPUT_HOLD, 0, 0)))
    app.both(ui)
    check ui.ui.screen == SC_SETUP and ui.ui.sel == setup_row(AC_NAV_RIG)
    check app.send(connect_frame(CMD_SHOW, @[SHOW_RELEASE, 0, 0])).reply_of.cmd == CMD_ACK
    app.both(ui)
    check ui.ui.screen == SC_MAIN

  test "released to stay: the screen up stays, unlocked, and the menus carry on from it":
    check app.send(connect_frame(CMD_SHOW, @[SHOW_CONTROL, KIND_EXPRESSION, 1])).reply_of.cmd == CMD_ACK
    app.both(ui)
    check ui.ui.screen == SC_EDIT and ui.ui.locked
    check app.send(connect_frame(CMD_SHOW, @[SHOW_RELEASE, RELEASE_STAY, 0])).reply_of.cmd == CMD_ACK
    app.both(ui)
    check ui.ui.screen == SC_EDIT and ui.ui.edit_kind == EK_EXP and ui.ui.edit_index == 1
    check not ui.ui.locked
    discard app.send(connect_frame(CMD_INPUT, input(INPUT_PUSH, 0, 1)))  # held: back out, as ever
    app.both(ui)
    app.both(ui, 1500)
    discard app.send(connect_frame(CMD_INPUT, input(INPUT_PUSH, 0, 0)))
    app.both(ui)
    check ui.ui.screen != SC_EDIT
    # A SHOW and the release straight after, both before core1 looks: it still goes there.
    check app.send(connect_frame(CMD_SHOW, @[SHOW_DISPLAY, 0, 0])).reply_of.cmd == CMD_ACK
    check app.send(connect_frame(CMD_SHOW, @[SHOW_RELEASE, RELEASE_STAY, 0])).reply_of.cmd == CMD_ACK
    app.both(ui)
    check ui.ui.screen == SC_DISPLAY and not ui.ui.locked

  test "INPUT 5 does what a hold does, at once; the stream says whether it's home":
    proc seen(app: var IoApp, ui: var UiApp): seq[StreamEvent] =
      app.later(25)
      discard app.tick()
      result.add app.out_frames().events
      discard ui.tick(app.hal.ticks_ms)
      for _ in 0 ..< 2:
        app.later(25)
        discard app.tick()
        result.add app.out_frames().events
    let r = app.send(connect_frame(CMD_SUBSCRIBE, @[1'u8, 0, 0]))
    check StreamEvent(kind: EV_SCREEN, value: 0) in r.events
    check app.send(connect_frame(CMD_INPUT, input(INPUT_HOLD, 0, 0))).reply_of.cmd == CMD_ACK
    var ev = app.seen(ui)
    check ui.ui.screen == SC_SETUP and not ui.ui.hold_active   # at once: no ring
    check StreamEvent(kind: EV_SCREEN, value: 1) in ev
    ui.ui.push(SC_SYSTEM)
    discard app.send(connect_frame(CMD_INPUT, input(INPUT_HOLD, 0, 0)))
    ev = app.seen(ui)
    check ui.ui.screen == SC_SETUP and ev.len == 0             # back; still not home: no news
    discard app.send(connect_frame(CMD_INPUT, input(INPUT_HOLD, 0, 0)))
    ev = app.seen(ui)
    check ui.ui.screen == SC_MAIN
    check StreamEvent(kind: EV_SCREEN, value: 0) in ev
    # Pressed, then the button, then let go: no click after it (as after a hold).
    discard app.send(connect_frame(CMD_INPUT, input(INPUT_PUSH, 0, 1)))
    discard app.seen(ui)
    discard app.send(connect_frame(CMD_INPUT, input(INPUT_HOLD, 0, 0)))
    discard app.seen(ui)
    check ui.ui.screen == SC_SETUP
    discard app.send(connect_frame(CMD_INPUT, input(INPUT_PUSH, 0, 0)))
    discard app.seen(ui)
    check ui.ui.screen == SC_SETUP and ui.ui.sel == 0          # not into Rig
    # Locked (SHOW), or editing (MODE): a hold never leads anywhere.
    check app.send(connect_frame(CMD_SHOW, @[SHOW_SYSTEM, 0, 0])).reply_of.cmd == CMD_ACK
    discard app.seen(ui)
    discard app.send(connect_frame(CMD_INPUT, input(INPUT_HOLD, 0, 0)))
    discard app.seen(ui)
    check ui.ui.screen == SC_SYSTEM
    check app.send(connect_frame(CMD_SHOW, @[SHOW_RELEASE, 0, 0])).reply_of.cmd == CMD_ACK
    discard app.send(connect_frame(CMD_MODE, @[MODE_EDITING]))
    discard app.seen(ui)
    check ui.ui.screen == SC_MAIN
    discard app.send(connect_frame(CMD_INPUT, input(INPUT_HOLD, 0, 0)))
    discard app.seen(ui)
    check ui.ui.screen == SC_MAIN
    discard app.send(connect_frame(CMD_MODE, @[MODE_PLAYING]))
    check app.send(connect_frame(CMD_INPUT, input(6, 0, 0))).reply_of.cmd == CMD_NAK   # no such kind

  test "locked while playing: the switches play, the encoder does its job, setup stays shut":
    check app.send(connect_frame(CMD_SHOW, @[SHOW_HOME, 0, 0])).reply_of.cmd == CMD_ACK
    app.both(ui)
    discard app.midi_of()
    discard app.send(connect_frame(CMD_INPUT, input(INPUT_PUSH, 0, 1)))
    app.both(ui)
    app.both(ui, 1500)                                                    # a long hold
    app.both(ui)
    check ui.ui.screen == SC_MAIN                                         # not into setup
    discard app.send(connect_frame(CMD_INPUT, input(INPUT_PUSH, 0, 0)))
    app.both(ui)
    app.both(ui)
    check ui.ui.screen == SC_MAIN
    app.hal.sw_down[1] = true
    app.both(ui)
    check @[0xB0'u8, 2, 127] in app.midi_of()
    app.hal.sw_down[1] = false
    app.both(ui)
    check app.send(connect_frame(CMD_SHOW, @[SHOW_SYSTEM, 0, 0])).reply_of.cmd == CMD_ACK
    app.both(ui)
    check ui.ui.screen == SC_SYSTEM
    discard app.midi_of()
    app.hal.sw_down[1] = true                                             # still plays
    app.both(ui)
    check app.midi_of() == @[@[0xB0'u8, 2, 127]]

suite "editing knobs on the pedal (core0)":
  setup:
    discard app_rules_reset()
    var h = Hal.init(STD10)
    h.flash_clear()
    var app = booted(STD10, default_config())
    let doc = sj("""{"icapn": 1,
      "gear": {"dly": {"name": "Delay", "channel": 2, "toggles": [{"id": "on", "cc": 20}],
                       "knobs": [{"id": "mix", "name": "Mix", "cc": 30}, {"id": "time", "name": "Time", "cc": 31}]},
               "drv": {"name": "Drive", "channel": 1, "toggles": [{"id": "on", "cc": 21}]},
               "vol": {"name": "Volume", "channel": 3, "knobs": [{"id": "level", "name": "Level", "cc": 7}]}},
      "controls": [
        {"kind": "expression", "index": 1,
         "on": {"change": [{"op": "knob", "gear": "vol", "part": "level", "value": {"input": "position"}}]}},
        {"kind": "switch", "index": 1, "label": "DRV", "on": {"press": [{"op": "toggle", "gear": "drv", "part": "on"}]},
         "light": {"when": {"on": "drv", "part": "on"}, "color": 1}},
        {"kind": "switch", "index": 3, "label": "DLY", "on": {"press": [{"op": "toggle", "gear": "dly", "part": "on"}]},
         "light": {"when": {"on": "dly", "part": "on"}, "color": 1},
         "edit_knobs": [{"gear": "dly", "part": "mix"}, {"gear": "dly", "part": "time"}],
         "blink": {"on": "dly", "part": "on"}}]}""")     # (blinking: the program's, the delay a memory)
    let up = default_upload(doc)
    for fr in host_frames(TARGET_RULES, up.program) & host_frames(TARGET_CONFIG, up.config.to_bytes):
      discard app.send(fr)
    app.quiet()
    discard app.send(connect_frame(CMD_SUBSCRIBE, @[1'u8, 0, 0]))
    discard app.pass()
    discard app.midi_of()

  proc hold_switch_3(app: var IoApp): seq[StreamEvent] =
    app.hal.sw_down[2] = true
    result.add app.pass()
    result.add app.pass(int(app.rules.rt.prog.hdr(H_HOLD_MS)) + 50)
    app.hal.sw_down[2] = false
    result.add app.pass()

  test "holding it: any switch is the editing's, the LEDs and the screen show what each does":
    check app.rules_on and not app.engine.config.switches[0].advanced   # switch 1 is the pedal's own
    let ev = app.hold_switch_3()
    check app.rules.knob_editing
    check StreamEvent(kind: EV_KNOB_EDIT, index: 2, value: 0) in ev
    discard app.midi_of()
    app.hal.sw_down[0] = true; discard app.pass()      # a standard switch: nothing
    app.hal.sw_down[0] = false; discard app.pass()
    check app.midi_of().len == 0 and not app.engine.sw[0].is_on
    app.hal.sw_down[9] = true; discard app.pass()      # up: the mix one on
    app.hal.sw_down[9] = false; discard app.pass()
    let m = app.midi_of()
    check m.len == 1 and m[0][0] == 0xB1 and m[0][1] == 30
    app.hal.sw_down[7] = true                           # knob 2 (switch 8): the time
    check StreamEvent(kind: EV_KNOB_EDIT, index: 2, value: 1) in app.pass()
    app.hal.sw_down[7] = false; discard app.pass()
    let s = app.last_status
    check s.edit_on and s.edit_role[2] == 1 and s.edit_role[8] == 2 and s.edit_role[9] == 3
    check s.edit_role[6] == 4 and s.edit_role[7] == 5 and s.edit_role[0] == 0
    check s.edit_sel == 1 and cast[string](s.edit_names[1][0 .. 3]) == "Time"
    check cast[string](s.edit_gear[0 .. 4]) == "Delay" and s.edit_hi == 127
    let px = proc (i: int): Color = app.hal.pixels[i * STD10.leds.per_switch]
    check px(8) == px(9) and px(9) != Color() and px(0) == Color()
    check px(7) != px(6) and px(6) != Color()          # the selected knob brighter than the other
    check "Time" notin cast[string](s.status_text[0 .. ^1])   # the edit panel shows the knob, not the status

  test "the stream says what the program's memories are, the gear's among them":
    var names: seq[string]
    let p = app.rules.rt.prog
    for st in 0 ..< p.count(H_STATES): names.add p.str(p.state_id(st))
    let on = names.find("dly.on")
    check on >= 0
    discard app.pass()
    app.hal.sw_down[2] = true                           # switch 3: the delay on
    let ev = app.pass()
    app.hal.sw_down[2] = false
    discard app.pass()
    check StreamEvent(kind: EV_STATE, index: on, value: 1) in ev

  test "holding the push finishes it (back), staying home; held again, setup":
    var ui = UiApp.init(STD10, app.engine.config)
    proc both(app: var IoApp, ui: var UiApp, ms = 25) =
      app.later(ms)
      discard app.tick()
      discard ui.tick(app.hal.ticks_ms)
      discard app.tick()
    discard app.hold_switch_3()
    both(app, ui)
    check app.rules.knob_editing
    discard app.send(connect_frame(CMD_INPUT, input(INPUT_PUSH, 0, 1)))   # the encoder held
    both(app, ui)
    both(app, ui, 1500)
    both(app, ui)
    check ui.ui.screen == SC_MAIN
    check not app.rules.knob_editing and not app.last_status.edit_on
    discard app.send(connect_frame(CMD_INPUT, input(INPUT_PUSH, 0, 0)))
    both(app, ui)
    discard app.send(connect_frame(CMD_INPUT, input(INPUT_PUSH, 0, 1)))   # held again: setup
    both(app, ui)
    both(app, ui, 1500)
    both(app, ui)
    check ui.ui.screen == SC_SETUP
    discard app.send(connect_frame(CMD_INPUT, input(INPUT_PUSH, 0, 0)))
    both(app, ui)

  test "a minute without a press finishes, and the switches are the rig's again":
    discard app.hold_switch_3()
    check app.rules.knob_editing
    var ev = app.pass(EDIT_TIMEOUT_MS - 500)
    check app.rules.knob_editing
    ev = app.pass(1000)
    check not app.rules.knob_editing
    check StreamEvent(kind: EV_KNOB_EDIT, index: -1, value: 0) in ev
    check not app.last_status.edit_on
    discard app.midi_of()
    app.hal.sw_down[0] = true; discard app.pass()
    check app.midi_of() == @[@[0xB0'u8, 21, 127]]       # the drive, as ever

  test "a continuous pedal moves the selected knob; its own CC waits, and doesn't jump after (FIRMWARE-CHANGES 33)":
    let e = app.engine.config.expression[0]
    check e.mode == EXP_CONTINUOUS and not e.advanced
    let jack_cc = 0xB0'u8 or uint8(e.channel - 1)
    app.hal.adc[0] = 50; discard app.pass()
    check app.midi_of() == @[@[jack_cc, e.cc, 50]]      # the jack's own job
    discard app.hold_switch_3()
    check app.rules.knob_editing
    discard app.midi_of()
    discard app.pass()
    check app.midi_of().len == 0                         # where it rests: nothing
    app.hal.adc[0] = 100; discard app.pass()
    check app.midi_of() == @[@[0xB1'u8, 30, 100]]       # the delay's mix, not the jack's CC
    app.hal.sw_down[2] = true; discard app.pass()        # tapping the blinking switch finishes
    app.hal.sw_down[2] = false; discard app.pass()
    check not app.rules.knob_editing
    discard app.midi_of()
    discard app.pass()
    check app.midi_of().len == 0                         # the jack doesn't jump to where it was left
    app.hal.adc[0] = 110; discard app.pass()
    check app.midi_of() == @[@[jack_cc, e.cc, 110]]     # then moves as ever

suite "a rig's steps: the pedal's power, battery and brightness (FIRMWARE-CHANGES 36)":
  discard app_rules_reset()
  var h = Hal.init(STD10)
  h.flash_clear()
  var app = booted(STD10, default_config())
  let doc = sj("""{"icapn": 1, "name": "Sleep",
    "gear": {"drv": {"name": "Drive", "channel": 1, "toggles": [{"id": "on", "cc": 21}]},
             "pedal": {"knobs": [{"id": "asleep", "name": "Asleep", "min": -1, "max": 100, "start": -1}]}},
    "timers": [{"id": "idle", "name": "Idle", "ms": 1000, "do": [
      {"op": "if", "cond": {"on": "pedal", "part": "power"}, "then": [],
       "else": [{"op": "knob", "gear": "pedal", "part": "asleep", "value": {"knob": "pedal", "part": "brightness"}},
                {"op": "knob", "gear": "pedal", "part": "brightness", "value": 0}]}]}],
    "touched": [{"op": "if", "cond": {"ge": [{"knob": "pedal", "part": "asleep"}, 0]},
                 "then": [{"op": "if", "cond": {"eq": [{"knob": "pedal", "part": "brightness"}, 0]},
                           "then": [{"op": "knob", "gear": "pedal", "part": "brightness", "value": {"knob": "pedal", "part": "asleep"}}]},
                          {"op": "knob", "gear": "pedal", "part": "asleep", "value": -1}]},
                {"op": "start", "timer": "idle"}],
    "power_changed": [{"op": "start", "timer": "idle"}],
    "controls": [{"kind": "switch", "index": 2, "label": "DRV", "on": {"press": [{"op": "toggle", "gear": "drv", "part": "on"}]},
                  "light": {"color": 1}}]}""")
  let up = default_upload(doc)
  for fr in host_frames(TARGET_RULES, up.program) & host_frames(TARGET_CONFIG, up.config.to_bytes):
    discard app.send(fr)
  discard app.pass()
  let own = app.engine.config.system.brightness
  proc lit(app: IoApp): bool =
    let c = app.hal.pixels[1 * max(1, STD10.leds.per_switch)]
    c.r > 0 or c.g > 0 or c.b > 0

  test "on power by default; onto the battery runs the rig's power steps, and they read it":
    check app.rules_on and app.engine.on_power and app.rules.rt.power
    app.engine.battery_present = true            # (the probe, on a pedal)
    discard app.pass()                           # unplugged: its timer starts
    check not app.rules.rt.power and app.rules.rt.has_battery and app.rules.rt.battery == 82
    discard app.pass(1100)                       # a second on the battery: it sleeps
    discard app.pass()
    check app.engine.brightness == 0 and not app.lit
    check app.engine.config.system.brightness == own    # the pedal's own isn't touched

  test "a touch puts the brightness back":
    app.hal.sw_down[1] = true; discard app.pass()
    app.hal.sw_down[1] = false; discard app.pass()
    check app.engine.brightness == own and app.lit

  test "the pedal's own brightness changing ends a step's":
    discard app.pass(1100); discard app.pass()
    check app.engine.brightness == 0
    app.engine.config.system.brightness = 50     # the encoder, setup or an editor
    discard app.pass()
    check app.engine.brightness == 50 and app.lit

  test "a touch after that doesn't undo it":
    app.hal.sw_down[1] = true; discard app.pass()
    app.hal.sw_down[1] = false; discard app.pass()
    check app.engine.brightness == 50

  test "plugged in: the power steps run again, and the timer finds it on power":
    discard app.pass(1100); discard app.pass()
    check app.engine.brightness == 0
    app.hal.on_usb = true
    discard app.pass(300); discard app.pass()    # the next power reading, then its steps
    check app.rules.rt.power
    discard app.pass(1100); discard app.pass()
    check app.engine.brightness == 0             # still dark: plugging in isn't a touch here
    app.hal.sw_down[1] = true; discard app.pass()
    app.hal.sw_down[1] = false; discard app.pass()
    check app.engine.brightness == 50
    discard app.pass(1100); discard app.pass()
    check app.engine.brightness == 50            # on power: no sleep

