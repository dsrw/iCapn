## The tuner (TUNER.md): PITCH (our SysEx reading), note + pitch bend and
## Fractal's tuner message read into the nearest note and cents; stray notes
## changing nothing once a SysEx reading's come; nothing read while it's closed; the
## Pedal's tuner toggle, a Tuner switch and Setup's Tuner opening and closing
## its screen, and TUNER telling every output. Included by test_all.nim (after
## test_connect and test_rig_store, whose helpers it uses).

const E_FLAT_2 = 39            ## MIDI note: E♭2 (D#2), 77.78 Hz: the owner's low string

proc bend_for(cents: float): int =
  ## The 14-bit bend for `cents` at the default ±2 semitones.
  let x = cents / 200.0 * 8192.0
  clamp(BEND_CENTER + int(x + (if x >= 0: 0.5 else: -0.5)), 0, 16383)

proc tuner_frames(app: var IoApp): seq[bool] =
  ## The TUNER frames the pedal sent (taken; open or closed), once each
  ## (the host HAL records a frame for every port it went to).
  var rest: seq[seq[uint8]]
  var last: seq[uint8]
  for m in app.hal.midi_out:
    var f: Frame
    if decode(m, f) and f.cmd == CMD_TUNER_STATE:
      if m != last: result.add f.body[0] == 1
      last = m
    else: rest.add m
  app.hal.midi_out = rest

proc tuner_ports(app: IoApp): int =
  ## How many outputs the last TUNER frame went to.
  for m in app.hal.midi_out:
    var f: Frame
    if decode(m, f) and f.cmd == CMD_TUNER_STATE: inc result

proc bend_in(app: var IoApp, ch, value: int) =
  app.hal.midi_in_queue.add HalMidiIn(msg: MidiMsg(channel: ch, data1: uint8(value and 0x7F),
                                      data2: uint8(value shr 7)), bend: true, port: PORT_USB)

proc note_in(app: var IoApp, ch, note: int, on = true) =
  app.hal.midi_in_queue.add HalMidiIn(msg: (if on: note_on(ch, uint8(note), 100) else: note_off(ch, uint8(note))),
                                      port: PORT_USB)

suite "the tuner: reading note + bend and Fractal's message":
  test "a note and a bend: the nearest note and how far off, in tenths of a cent":
    check reading(69, BEND_CENTER) == (69, 0)                       # A4, in tune
    check reading(E_FLAT_2, bend_for(-4.0)) == (E_FLAT_2, -40)      # E♭2 four cents flat
    check reading(40, bend_for(-104.0)) == (E_FLAT_2, -40)          # ...however the tracker splits it
    check reading(38, bend_for(96.0)) == (E_FLAT_2, -40)
    check reading(69, bend_for(49.0)) == (69, 490)
    check reading(69, bend_for(51.0)) == (70, -490)                 # past half way: the next note
    check reading(69, 16383).note == 71 and reading(69, 0) == (67, 0)   # the bend's ends: ±2 semitones
    check abs(reading(69, bend_for(0.3)).tenths - 3) <= 1           # (a step is 0.024 cents)

  test "closed, it reads nothing; open, notes and bends on any channel":
    var t = Tuner.init
    t.note_on(1, E_FLAT_2, 10)
    t.pitch_bend(1, bend_for(-4.0), 10)
    check t.pc == NO_NOTE and not t.open
    t.set_open(true)
    check t.pc == NO_NOTE and t.note_text == ""                      # nothing heard yet: idle
    t.pitch_bend(7, bend_for(-4.0), 20)                              # a bend first...
    check t.pc == NO_NOTE
    t.note_on(7, E_FLAT_2, 30)                                       # ...then the note: E♭2, 4 flat
    check t.pc == 3 and t.octave == 2 and t.tenths == -40 and t.note_text == "D#2"
    check not t.in_tune and cents_text(t.tenths) == "-4"
    t.pitch_bend(7, bend_for(-1.5), 40)
    check t.tenths == -15 and t.in_tune
    t.note_on(2, 69, 50)                                             # A4 on a channel that's never bent: held, not shown
    check t.note_text == "D#2" and t.tenths == -15
    t.pitch_bend(2, BEND_CENTER, 55)                                 # bent: another tracker's string, the last heard
    check t.note_text == "A4" and t.tenths == 0 and t.in_tune
    t.note_off(7, E_FLAT_2, 60)                                      # not the one showing: no change
    check t.note_text == "A4"
    t.note_off(2, 69, 70)                                            # let go: idle
    check t.pc == NO_NOTE

  test "silence for a while: idle; closing forgets it all":
    var t = Tuner.init
    t.set_open(true)
    t.note_on(1, 45, 100)
    t.tick(100 + TUNER_IDLE_MS - 1)
    check t.note_text == "A2"
    t.tick(100 + TUNER_IDLE_MS)
    check t.pc == NO_NOTE
    t.note_on(1, 45, 2000)
    t.set_open(false)
    check t.pc == NO_NOTE
    t.set_open(true)
    t.pitch_bend(1, bend_for(10.0), 3000)                            # (its note went with it)
    check t.pc == NO_NOTE

  test "Fractal's tuner message: F0 00 01 74 <model> 11 nn ss cc F7, note 0 is A, cents by 63":
    var t = Tuner.init
    let msg = @[0xF0'u8, 0x00, 0x01, 0x74, 0x10, 0x11, 6, 0, 59, 0xF7]   # D# (A + 6), low string, 4 flat
    check is_fractal_tune(msg)
    check not t.fractal(msg, 10)                                     # closed: not read
    t.set_open(true)
    check t.fractal(msg, 10)
    check t.note_text == "D#" and t.octave == NO_OCTAVE and t.tenths == -40
    var fm3 = msg
    fm3[4] = 0x11                                                    # another model (FM3)
    fm3[8] = 63
    check t.fractal(fm3, 20) and t.note_text == "D#" and t.tenths == 0 and t.in_tune
    check not t.fractal(@[0xF0'u8, 0x00, 0x01, 0x74, 0x10, 0x10, 0xF7], 30)   # its tempo: not ours
    check not t.fractal(@[0xF0'u8, 0x7D, 0x49, 0x43, 0x10, 0x11, 6, 0, 59, 0xF7], 30)
    check not t.fractal(@[0xF0'u8, 0x00, 0x01, 0x74, 0x10, 0x11, 12, 0, 59, 0xF7], 30)   # no 13th note

  test "a channel that's never bent shows its notes until one has":
    var t = Tuner.init
    t.set_open(true)
    t.note_on(5, 64, 10)                                             # a tracker that sends notes alone
    check t.note_text == "E4" and t.tenths == 0
    t.note_on(1, E_FLAT_2, 20)
    check t.note_text == "D#2"
    t.pitch_bend(1, bend_for(-4.0), 30)                              # a tracker that bends, on channel 1
    check t.note_text == "D#2" and t.tenths == -40
    for ch in 2 .. 16:                                               # pads' colors, a keyboard: not shown
      t.note_on(ch, 60 + ch, 40)
      check t.note_text == "D#2" and t.tenths == -40
    t.pitch_bend(1, bend_for(-2.0), 50)                              # the tracker's bend: its own note
    check t.note_text == "D#2" and t.tenths == -20

  test "PITCH: F0 7D 49 43 2C 00 <note> <cents: 14-bit hundredths, offset binary> <check> F7, or no pitch":
    let flat = pitch_frame(E_FLAT_2, -400)                           # E♭2 four cents flat
    check flat == @[0xF0'u8, 0x7D, 0x49, 0x43, 0x2C, 0x00, 39, 0x70, 0x3C, 0x0C, 0x40, 0x05, 0x7A, 0x0F, 0xF7]
    check pitch_frame() == @[0xF0'u8, 0x7D, 0x49, 0x43, 0x2C, 0x00, 0x51, 0x72, 0x21, 0x47, 0x07, 0xF7]
    check flat.len == PITCH_LEN and pitch_frame().len == NO_PITCH_LEN
    var t = Tuner.init
    check t.sysex_in(flat, 10) and t.pc == NO_NOTE                   # closed: taken, not read
    t.set_open(true)
    check t.sysex_in(flat, 10)
    check t.note_text == "D#2" and t.tenths == -40 and t.sysex_heard
    check t.sysex_in(pitch_frame(E_FLAT_2, -437), 20) and t.tenths == -44   # (hundredths to tenths, rounded)
    check t.sysex_in(pitch_frame(38, 6000), 30) and t.note_text == "D#2" and t.tenths == -400   # past half way: the next note
    check t.sysex_in(pitch_frame(69, 150), 40) and t.note_text == "A4" and t.tenths == 15 and t.in_tune
    check t.sysex_in(pitch_frame(), 50) and t.pc == NO_NOTE and t.note_text == ""   # no pitch: "Play a note"
    check t.sysex_in(flat, 60) and t.note_text == "D#2"
    var bad = flat
    bad[7] = 0x10                                                    # garbled: taken, dropped
    check t.sysex_in(bad, 70) and t.tenths == -40
    check t.sysex_in(flat[0 .. ^3] & @[0xF7'u8], 80) and t.tenths == -40   # cut short
    var other = flat
    other[4] = CMD_TUNER_STATE                                       # not PITCH: not taken
    check not t.sysex_in(other, 90)
    check not t.sysex_in(@[0xF0'u8, 0xF7], 90)
    t.tick(60 + TUNER_IDLE_MS)                                       # nothing more heard: idle
    check t.pc == NO_NOTE

  test "stray notes on every channel between PITCH readings change nothing":
    var t = Tuner.init
    t.set_open(true)
    check t.sysex_in(pitch_frame(E_FLAT_2, -400), 10)
    for ch in 1 .. 16:
      t.note_on(ch, 36 + ch, 100)
      check t.note_text == "D#2" and t.tenths == -40
      t.pitch_bend(ch, bend_for(30.0), 20)
      check t.note_text == "D#2" and t.tenths == -40
      t.note_off(ch, 36 + ch, 30)
      t.note_off(ch, E_FLAT_2, 30)
      check t.note_text == "D#2" and t.tenths == -40
    check t.sysex_in(pitch_frame(E_FLAT_2, -150), 40) and t.tenths == -15
    t.note_on(1, 70, 50)
    check t.note_text == "D#2" and t.tenths == -15

  test "note + bend: read until a SysEx reading (PITCH or Fractal's), then ignored until the tuner closes":
    for fractal in [false, true]:
      var t = Tuner.init
      t.set_open(true)
      t.note_on(1, E_FLAT_2, 10)
      t.pitch_bend(1, bend_for(-4.0), 10)
      check t.note_text == "D#2" and t.tenths == -40 and not t.sysex_heard
      if fractal:
        check t.sysex_in(@[0xF0'u8, 0x00, 0x01, 0x74, 0x10, 0x11, 0, 0, 63, 0xF7], 20) and t.note_text == "A"
      else:
        check t.sysex_in(pitch_frame(45, 0), 20) and t.note_text == "A2"
      check t.sysex_heard
      let shown = t.note_text
      t.pitch_bend(1, bend_for(-10.0), 30)                           # ignored
      t.note_on(1, 50, 30)
      t.note_off(1, E_FLAT_2, 30)
      check t.note_text == shown and t.tenths == 0
      check t.sysex_in(pitch_frame(), 40) and t.pc == NO_NOTE
      t.note_on(2, 50, 50)                                           # ignored in silence too
      check t.pc == NO_NOTE
      t.set_open(false)                                              # closed and opened: read again
      t.set_open(true)
      check not t.sysex_heard
      t.note_on(1, 50, 60)
      check t.note_text == "D3"

suite "the tuner on the pedal":
  setup:
    discard app_rules_reset()
    var h = Hal.init(STD10)
    h.flash_clear()
    var app = booted(STD10, default_config())

  test "closed: notes, bends, PITCH and Fractal's message change nothing, and bends aren't even queued":
    app.note_in(1, E_FLAT_2)
    app.bend_in(1, bend_for(-4.0))
    app.hal.sysex_in_queue.add HalSysex(bytes: @[0xF0'u8, 0x00, 0x01, 0x74, 0x10, 0x11, 6, 0, 59, 0xF7], port: PORT_AIR)
    app.hal.midi_out = @[]
    check app.send(pitch_frame(E_FLAT_2, -400)).len == 0              # PITCH: never answered, not even a NAK
    check app.send(pitch_frame()).len == 0
    discard app.pass()
    check not app.engine.tuner.open and app.engine.tuner.pc == NO_NOTE and not app.hal.bends
    check not app.last_status.tuner_on and app.tuner_frames.len == 0

  test "open: PITCH readings, stray notes on every channel between them, no pitch":
    app.engine.tuner.set_open(true)
    discard app.pass()
    discard app.tuner_frames()
    check app.send(pitch_frame(E_FLAT_2, -400)).len == 0              # not answered
    discard app.pass()
    check app.last_status.tuner_pc == 3 and app.last_status.tuner_octave == 2 and app.last_status.tuner_tenths == -40
    for ch in 1 .. 16:                                               # pads' colors on every channel, a keyboard
      let before = app.last_status.tuner_tenths
      app.note_in(ch, 60 + ch)
      app.bend_in(ch, bend_for(20.0))
      discard app.pass()
      check app.last_status.tuner_pc == 3 and app.last_status.tuner_tenths == before
      app.note_in(ch, 60 + ch, on = false)
      app.note_in(ch, E_FLAT_2, on = false)
      app.hal.sysex_in_queue.add HalSysex(bytes: pitch_frame(E_FLAT_2, -400 + 10 * ch), port: PORT_USB)
      discard app.pass()
      check app.last_status.tuner_pc == 3 and app.last_status.tuner_tenths == -40 + ch
    app.hal.sysex_in_queue.add HalSysex(bytes: pitch_frame(), port: PORT_USB)
    discard app.pass()
    check app.last_status.tuner_on and app.last_status.tuner_pc == -1   # no pitch: "Play a note"
    app.engine.tuner.set_open(false)
    app.later(25); discard app.tick()
    check app.tuner_frames == @[false]

  test "a Tuner switch opens it (TUNER on every output), reads note + bend, and closes it":
    var cfg = default_config()
    cfg.switches[9].send_mode = SEND_TUNER
    cfg.switches[9].color = 4
    for fr in host_frames(TARGET_CONFIG, config_blob(cfg).to_bytes): discard app.send(fr)
    discard app.pass()
    discard app.tuner_frames()
    check app.look(9) != app.engine.config.palette.look(cfg.switches[9].on_shade)                         # off while it's closed
    app.hal.sw_down[9] = true; discard app.tick()
    check app.engine.tuner.open and app.hal.bends
    check app.tuner_ports >= 2                                       # USB and DIN (the radio's wire)
    check app.tuner_frames == @[true]
    check app.look(9) == app.engine.config.palette.look(cfg.switches[9].on_shade)         # lit while it's up
    app.hal.sw_down[9] = false; discard app.tick()
    check app.midi_of().len == 0                                     # it sends no MIDI of its own
    app.bend_in(3, bend_for(-4.0))
    app.note_in(3, E_FLAT_2)
    discard app.pass()
    check app.last_status.tuner_on and app.last_status.tuner_pc == 3 and
          app.last_status.tuner_octave == 2 and app.last_status.tuner_tenths == -40
    app.bend_in(3, bend_for(1.0))
    discard app.pass()
    check app.last_status.tuner_tenths == 10
    app.note_in(3, E_FLAT_2, on = false)
    discard app.pass()
    check app.last_status.tuner_pc == -1                             # let go: "Play a note"
    app.note_in(3, E_FLAT_2)
    discard app.pass()
    check app.last_status.tuner_pc == 3
    app.hal.midi_in_queue.add HalMidiIn(msg: note_on(3, uint8(E_FLAT_2), 0), port: PORT_USB)
    discard app.pass()
    check app.last_status.tuner_pc == -1                             # (a note on at velocity 0: let go)
    app.hal.sysex_in_queue.add HalSysex(bytes: @[0xF0'u8, 0x00, 0x01, 0x74, 0x10, 0x11, 6, 0, 66, 0xF7], port: PORT_AIR)
    discard app.pass()
    check app.last_status.tuner_pc == 3 and app.last_status.tuner_octave == -1 and app.last_status.tuner_tenths == 30
    discard app.pass(int(TUNER_IDLE_MS))
    check app.last_status.tuner_pc == -1                             # nothing more heard: idle
    app.hal.sw_down[9] = true; discard app.tick()
    app.hal.sw_down[9] = false; discard app.tick()
    check not app.engine.tuner.open and not app.hal.bends and not app.last_status.tuner_on
    check app.tuner_frames == @[false]

  test "the Pedal's tuner toggle: a step turns it on, off, or flips it; a light and a condition read it":
    let doc = std_json.parse_json("""{"icapn": 1, "name": "Tune", "gear": {},
      "controls": [
        {"kind": "switch", "index": 1, "label": "TUNE", "on": {"press": [{"op": "toggle", "gear": "pedal", "part": "tuner"}]},
         "light": {"when": {"on": "pedal", "part": "tuner"}, "color": 3}},
        {"kind": "switch", "index": 2, "label": "ON", "on": {"press": [{"op": "turn", "gear": "pedal", "part": "tuner", "on": true}]}},
        {"kind": "switch", "index": 3, "label": "OFF",
         "on": {"press": [{"op": "if", "cond": {"on": "pedal", "part": "tuner"},
                           "then": [{"op": "turn", "gear": "pedal", "part": "tuner", "on": false},
                                    {"op": "send", "midi": [{"cc": 5, "value": 1}], "channel": 2}]}]}}]}""")
    let up = upload(doc)
    check up.program.len > 0
    for fr in host_frames(TARGET_RULES, up.program) & host_frames(TARGET_CONFIG, up.config.to_bytes):
      discard app.send(fr)
    discard app.pass()
    check app.rules_on and app.engine.config.switches[1].advanced
    discard app.tuner_frames()
    discard app.midi_of()
    proc press(app: var IoApp, i: int) =     # (not `pass`: it takes every frame of ours)
      app.hal.sw_down[i] = true; app.later(25); discard app.tick()
      app.hal.sw_down[i] = false; app.later(25); discard app.tick()
    app.press(2)                                                     # off while it's off: nothing
    check not app.engine.tuner.open and app.midi_of().len == 0
    app.press(1)                                                     # on
    check app.engine.tuner.open and app.tuner_frames == @[true]
    app.press(1)                                                     # on again: no change, nothing said
    check app.engine.tuner.open and app.tuner_frames.len == 0
    check app.engine.config.switches[0].send_mode == SEND_TUNER      # (switch 1: the pedal's own Tuner switch)
    check app.look(0) == app.engine.config.palette.look(app.engine.config.switches[0].on_shade)   # lit: it's up
    app.press(0)                                                     # flipped: off
    check not app.engine.tuner.open and app.tuner_frames == @[false]
    app.press(0)                                                     # flipped: on
    check app.engine.tuner.open and app.tuner_frames == @[true]
    app.press(2)                                                     # its condition reads it: off, and its CC
    check not app.engine.tuner.open and app.tuner_frames == @[false]
    check cc(2, 5, 1).to_bytes in app.midi_of()

  test "a switch's tuner step and its record round trip through split and merge":
    let doc = std_json.parse_json("""{"icapn": 1, "name": "Tune", "gear": {},
      "controls": [{"kind": "switch", "index": 10, "label": "TUNE",
                    "on": {"press": [{"op": "toggle", "gear": "pedal", "part": "tuner"}]},
                    "light": {"when": {"on": "pedal", "part": "tuner"}, "color": 3, "off": "off"}}]}""")
    let sp = document.split(doc, std_json.parse_json(controls_to_json(default_config())))
    check sp.advanced.len == 0 and sp.program.len == 0              # the pedal's own: a Tuner switch
    var cfg = default_config()
    load_controls(sp.controls, cfg)
    check cfg.switches[9].send_mode == SEND_TUNER and cfg.switches[9].color == 3 and cfg.switches[9].off_level == 0
    let back = document.merge(controls_to_json(cfg), nil, std_json.parse_json(system_to_json(cfg.system))).doc
    var c10: JsonNode
    for c in std_json.items(back["controls"]):
      if std_json.has_key(c, "index") and std_json.get_int(c["index"]) == 10: c10 = c
    check c10 != nil and $c10["on"] == $doc["controls"][0]["on"] and $c10["light"] == $doc["controls"][0]["light"]

  test "the tuner's own steps: When it opens and When it closes, however it opens or closes":
    # A switch that only opens the tuner (the pedal's own Tuner switch: a record), the
    # mute in the tuner's own steps: closed by the pedal (a click on the encoder,
    # Setup, an editor: core1's CMD_TUNER), it still unmutes.
    let doc = std_json.parse_json("""{"icapn": 1, "name": "Tune",
      "gear": {"pedal": {"tuner": {
        "do_on": [{"op": "send", "channel": 1, "midi": [{"cc": 7, "value": 0}]}],
        "do_off": [{"op": "send", "channel": 1, "midi": [{"cc": 7, "value": 100}]}]}}},
      "controls": [
        {"kind": "switch", "index": 1, "label": "TUNE", "on": {"press": [{"op": "toggle", "gear": "pedal", "part": "tuner"}]},
         "light": {"when": {"on": "pedal", "part": "tuner"}, "color": 3}},
        {"kind": "switch", "index": 2, "label": "OPEN", "on": {"press": [{"op": "turn", "gear": "pedal", "part": "tuner", "on": true}]}}]}""")
    let up = upload(doc)
    check up.error == "" and up.program.len > 0
    app.engine.tuner.set_open(true)                                  # (up as the rig arrives: nothing runs for it)
    discard app.pass()
    for fr in host_frames(TARGET_RULES, up.program) & host_frames(TARGET_CONFIG, up.config.to_bytes):
      discard app.send(fr)
    discard app.pass()
    check app.rules_on and app.engine.config.switches[0].send_mode == SEND_TUNER
    discard app.pass(100)
    let mute = cc(1, 7, 0).to_bytes
    let unmute = cc(1, 7, 100).to_bytes
    check mute notin app.midi_of()
    proc press(app: var IoApp, i: int) =
      app.hal.sw_down[i] = true; app.later(25); discard app.tick()
      app.hal.sw_down[i] = false; app.later(25); discard app.tick()
    proc count(xs: seq[seq[uint8]], m: seq[uint8]): int =
      for x in xs:
        if x == m: inc result
    app.press(0)                                                     # the Tuner switch closes it: unmute
    var got = app.midi_of()
    check not app.engine.tuner.open and got.count(unmute) == 1 and got.count(mute) == 0
    app.press(0)                                                     # ...and opens it: mute, once
    got = app.midi_of()
    check app.engine.tuner.open and got.count(mute) == 1 and got.count(unmute) == 0
    app.press(1)                                                     # opened while it's up: nothing
    check app.midi_of().count(mute) == 0
    app.engine.tuner.set_open(false)                                 # closed by the pedal (core1's CMD_TUNER)
    app.later(25); discard app.tick()
    got = app.midi_of()
    check got.count(unmute) == 1 and got.count(mute) == 0
    app.later(25); discard app.tick()
    check app.midi_of().count(unmute) == 0                           # once
    app.engine.tuner.set_open(true)                                  # opened by the pedal (Setup > Tuner)
    app.later(25); discard app.tick()
    check app.midi_of().count(mute) == 1
    app.press(1)                                                     # a step opening it: already up, nothing
    check app.midi_of().count(mute) == 0

suite "the tuner's screen (core1)":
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
      var s: Status
      discard take_status(s)

  proc both(app: var IoApp, ui: var UiApp, ms = 25) =
    app.later(ms)
    discard app.tick()
    discard ui.tick(app.hal.ticks_ms)
    discard app.tick()
    discard ui.tick(app.hal.ticks_ms)

  test "Setup > Tuner opens it over Setup; a click closes it, back to Setup":
    ui.ui.stack = @[NavEntry(screen: SC_MAIN), NavEntry(screen: SC_SETUP, sel: setup_row(AC_NAV_TUNER))]
    ui.ui.click(ui.view.config)
    app.both(ui)
    check app.engine.tuner.open and ui.ui.screen == SC_TUNER and ui.ui.stack.len == 3
    check app.tuner_frames == @[true]
    app.note_in(1, 69)
    app.both(ui)
    check ui.view.tuner.note_text == "A4" and ui.view.tuner.in_tune
    ui.ui.pop()                                                      # (a click on the tuner)
    app.both(ui)
    check not app.engine.tuner.open and ui.ui.screen == SC_SETUP
    check app.tuner_frames == @[false]

  test "a switch opens it over home and closes it; the strobe drifts by the cents, still in tune":
    var cfg = default_config()
    cfg.switches[0].send_mode = SEND_TUNER
    for fr in host_frames(TARGET_CONFIG, config_blob(cfg).to_bytes): discard app.send(fr)
    app.both(ui)
    app.hal.sw_down[0] = true; app.both(ui)
    app.hal.sw_down[0] = false; app.both(ui)
    check ui.ui.screen == SC_TUNER and ui.ui.stack.len == 2
    app.bend_in(1, bend_for(-10.0))
    app.note_in(1, 40)
    app.both(ui)
    let at = ui.ui.strobe
    app.both(ui, 100)
    check ui.ui.strobe != at                                         # 10 cents flat: it moves (left)
    app.bend_in(1, BEND_CENTER)
    app.both(ui)
    let still = ui.ui.strobe
    app.both(ui, 100)
    check ui.ui.strobe == still and ui.view.tuner.in_tune            # in tune: it stands
    app.hal.sw_down[0] = true; app.both(ui)                         # the switch again: closed
    app.hal.sw_down[0] = false; app.both(ui)
    check ui.ui.screen == SC_MAIN and not app.engine.tuner.open
