## MIDI learn (FIRMWARE-CHANGES 40): the list a rig carries, the pedal's own
## standard controls added to it, the walkthrough, and the pedal sending
## (on its own and for an editor: SEND_MIDI, SHOW learn). Included from
## test_all (after test_connect, whose helpers it uses).

import ../src/icaptain/ui/learn as walk

proc entry(gear, part: string, m: MidiMsg): LearnEntry =
  LearnEntry(gear: gear, part: part, msgs: @[m])

suite "MIDI learn: the list":
  test "the rig's list goes in controls.json and comes back; it's in the fingerprint":
    var c = default_config()
    let list = @[entry("Tremolo", "On/off", cc(2, 25, 127)),
                 LearnEntry(gear: "Amp", part: "Clean", msgs: @[cc(1, 50, 0), note_on(1, 60, 100)]),
                 entry("Wah", "Position", program_change(16, 5))]
    c.learn = pack_learn(list)
    check c.learn == "Tremolo\tOn/off\tb1197f\nAmp\tClean\tb03200 903c64\nWah\tPosition\tcf05\n"
    check unpack_learn(c.learn) == list
    var back = default_config()
    load_controls(controls_to_json(c), back)
    check back.learn == c.learn
    check rig_fingerprint(back) == rig_fingerprint(c)
    check rig_fingerprint(c) != rig_fingerprint(default_config())
    check not same_rig(c, default_config())
    load_controls(controls_to_json(default_config()), back)   # another rig's: none kept
    check back.learn == ""

  test "a line it can't read is left out; a name can't split a line":
    let l = unpack_learn("A\tB\tb00102\nx\n\tC\t1001 zz\nD\tE\tf8 c105 b0\nF\tG\tb00102\nH\tI\tu\tb00102")
    check l.len == 3                                                  # (an old line with an output: left out)
    check l[0].msgs == @[cc(1, 1, 2)]
    check l[1].gear == "D" and l[1].msgs == @[program_change(2, 5)]
    check l[2].gear == "F"
    check pack_learn(@[entry("A\tB", "C\nD", cc(1, 1, 1))]) == "A B\tC D\tb00101\n"
    var c = default_config()
    load_controls("""{"learn": [1, 2]}""", c)
    check c.learn == ""

  test "the pedal adds its standard controls' messages, unless the rig's list has them":
    var c = default_config()
    c.system.encoder_use = EU_LOG
    c.push.send_mode = PUSH_DISABLED
    c.expression = @[]
    c.learn = pack_learn(@[entry("Drive", "On/off", cc(1, 3, 127))])   # switch 3's CC
    let l = learn_list(c)
    check l[0].gear == "Drive"
    check l.len == 1 + c.switches.len - 1                   # switch 3's is the Drive's
    check l[1].gear == PEDAL_GROUP and l[1].part.starts_with("Footswitch 1")
    check l[1].msgs == @[cc(1, 1, 127)]
    for e in l: check e.part != "Footswitch 3"
    check groups(l) == @[("Drive", 1), (PEDAL_GROUP, c.switches.len - 1)]

  test "a switch with a label says it; one in the program or sending nothing isn't offered":
    var c = default_config()
    c.switches[0].label = "DLY"
    c.switches[1].advanced = true
    c.switches[2].send_mode = SEND_DISABLED
    let l = learn_list(c)
    check l[0].part == "Footswitch 1 DLY"
    for e in l: check e.part notin ["Footswitch 2", "Footswitch 3"]

  test "what the screen says of a message":
    check message_text(cc(1, 25, 127)) == "CC 25 = 127"
    check message_text(program_change(1, 5)) == "PC 5"
    check message_text(note_on(1, 60, 100)) == "Note 60 = 100"
    check message_text(note_off(1, 60, 0)) == "Note 60 off"
    check detail_text(entry("A", "B", cc(3, 1, 1))) == "Channel 3"
    check detail_text(LearnEntry(msgs: @[cc(1, 1, 1), cc(1, 2, 1)])) == "Channel 1, +1 more"

suite "MIDI learn: the walkthrough":
  let list = @[entry("Amp", "Clean", cc(1, 50, 0)), entry("Delay", "On/off", cc(1, 23, 127)),
               entry("Delay", "Mix", cc(1, 30, 63)), entry("Amp", "Lead", cc(1, 50, 1))]

  test "one gear's messages, in order; all of them in the list's":
    var s: LearnState
    s.start(list, "Delay")
    check s.count == 2 and s.current.part == "On/off" and s.index == 1
    s.start(list, "")
    check s.count == 4 and s.current.part == "Clean"
    s.start(list, "Amp", at = 3)
    check s.pos == 1 and s.current.part == "Lead"

  test "push sends it, Sent shows, then the next one comes up":
    var s: LearnState
    s.start(list, "")
    let sent = s.send(1000)
    check sent == @[(cc(1, 50, 0), OUT_BOTH)]
    check s.sending(1000) and s.sending(1000 + SENT_MS - 1)
    check not s.tick(1000 + SENT_MS - 1) and s.pos == 0
    check s.tick(1000 + SENT_MS) and s.pos == 1 and not s.sending(1000 + SENT_MS)

  test "turning skips on or goes back (to send again), and clears Sent":
    var s: LearnState
    s.start(list, "")
    discard s.send(10)
    s.move(1)
    check s.pos == 1 and not s.sending(11)
    check not s.tick(10 + SENT_MS)                 # moved on already: no second step
    s.move(-1); s.move(-1)
    check s.pos == 0                               # stops at the first
    s.move(1); s.move(1); s.move(1); s.move(1)
    check s.pos == 3                               # and the last

  test "past the last: done; push starts again, back is the last one":
    var s: LearnState
    s.start(list, "Delay")
    discard s.send(0); discard s.tick(SENT_MS)
    discard s.send(SENT_MS); discard s.tick(2 * SENT_MS)
    check s.done
    check s.send(3 * SENT_MS).len == 0 and not s.done and s.pos == 0
    s.done = true
    s.move(-1)
    check not s.done and s.pos == 1

  test "the editor's: it moves on itself, not after Sent":
    var s: LearnState
    s.start(list, "", at = 1)
    s.remote = true
    s.sent_until = high(uint32)
    check s.sending(5) and not s.tick(high(uint32) - 1)

  test "the footswitches: knob editing's arrows, then send beside them, then done":
    let l = walk.layout(STD10.switch_rows)
    check l.down == 8 and l.up == 9                # the near row's right end: 9 and 10 (1-based)
    check walk.role(l, 8) == LR_BACK and walk.role(l, 9) == LR_NEXT
    check l.knobs == @[6, 7]                       # 8 sends (by the arrows), 7 is done
    check walk.role(l, l.knobs[1]) == LR_SEND and walk.role(l, l.knobs[0]) == LR_DONE
    check walk.role(l, 0) == LR_NONE

suite "MIDI learn on the pedal (core0 and core1)":
  setup:
    discard app_rules_reset()
    var h = Hal.init(STD10)
    h.flash_clear()
    var cfg = default_config()
    cfg.learn = pack_learn(@[entry("Tremolo", "On/off", cc(2, 25, 127)),
                             entry("Tremolo", "Rate", cc(2, 26, 63))])
    var app = booted(STD10, cfg)
    var ui = UiApp.init(STD10, app.engine.config)
    block:
      var ev: InputEvent
      while take_input(ev): discard
      var e: LogEntry
      while take_log(e): discard
      var c: Config
      discard take_uploaded_config(c)
      var r: OutRequest
      while take_out_request(r): discard

  proc both(app: var IoApp, ui: var UiApp, ms = 25) =
    app.later(ms)
    discard app.tick()
    discard ui.tick(app.hal.ticks_ms)
    discard app.tick()

  proc tap(app: var IoApp, ui: var UiApp, sw: int) =
    app.hal.sw_down[sw] = true
    app.both(ui)
    app.hal.sw_down[sw] = false
    app.both(ui)

  test "Setup > MIDI learn: the gear, then each message; push sends it (and only it)":
    ui.ui.stack.add NavEntry(screen: SC_SETUP, sel: setup_row(AC_NAV_RIG))
    ui.ui.click(ui.view.config)                    # Setup > Rig
    check ui.ui.screen == SC_RIG
    let k = ui.ui.item_row(ui.view.config, AC_NAV_LEARN)
    check ui.ui.items(ui.view.config)[k].label == "MIDI Teach"
    ui.ui.sel = k
    ui.ui.click(ui.view.config)                    # > MIDI Teach
    check ui.ui.screen == SC_LEARN_GEAR
    let rows = ui.ui.items(ui.view.config)
    check rows[0].label == "All gear" and rows[1].label == "Tremolo" and rows[2].label == PEDAL_GROUP
    ui.ui.rotate(ui.view.config, 1)
    ui.ui.click(ui.view.config)
    check ui.ui.screen == SC_LEARN and ui.ui.learn.count == 2 and ui.ui.learn.scope == "Tremolo"
    discard app.midi_of()
    discard app.send(connect_frame(CMD_INPUT, input(INPUT_PUSH, 0, 1)))
    app.both(ui)
    discard app.send(connect_frame(CMD_INPUT, input(INPUT_PUSH, 0, 0)))
    app.both(ui)
    app.both(ui)
    check app.midi_of() == @[@[0xB1'u8, 25, 127]]
    check ui.ui.learn.sending(app.hal.ticks_ms)
    app.both(ui, SENT_MS + 10)
    check ui.ui.learn.pos == 1 and not ui.ui.learn.sending(app.hal.ticks_ms)

  test "its footswitches: back, next, send, done; they don't play":
    ui.ui.stack.add NavEntry(screen: SC_SETUP, sel: setup_row(AC_NAV_RIG))
    ui.ui.push(SC_RIG)
    ui.ui.sel = ui.ui.item_row(ui.view.config, AC_NAV_LEARN)
    ui.ui.click(ui.view.config)                    # MIDI Teach
    ui.ui.click(ui.view.config)                    # All gear
    check ui.ui.screen == SC_LEARN
    app.both(ui)                                   # (core0 hears where core1 is)
    discard app.midi_of()
    let l = walk.layout(STD10.switch_rows)
    app.tap(ui, l.up)
    check ui.ui.learn.pos == 1
    app.tap(ui, l.down)
    check ui.ui.learn.pos == 0
    check app.midi_of().len == 0                   # no switch played its own CC
    app.tap(ui, l.knobs[1])
    check app.midi_of() == @[@[0xB1'u8, 25, 127]]
    app.tap(ui, l.knobs[0])
    check ui.ui.screen == SC_LEARN_GEAR

  test "its footswitches are lit as their cells: arrows blue, SEND green, DONE red, the rest dark":
    ui.ui.stack.add NavEntry(screen: SC_SETUP, sel: setup_row(AC_NAV_RIG))
    ui.ui.push(SC_RIG)
    ui.ui.sel = ui.ui.item_row(ui.view.config, AC_NAV_LEARN)
    ui.ui.click(ui.view.config)                    # MIDI Teach
    ui.ui.click(ui.view.config)                    # All gear
    app.both(ui)
    app.both(ui)
    let l = walk.layout(STD10.switch_rows)
    let per = max(1, STD10.leds.per_switch)
    let bright = app.engine.config.system.brightness
    proc lit(sw: int): Color = app.hal.pixels[sw * per]
    check lit(l.up) == walk.role_led(LR_NEXT).scale_brightness(bright)
    check lit(l.down) == walk.role_led(LR_BACK).scale_brightness(bright)
    check lit(l.knobs[1]) == walk.role_led(LR_SEND).scale_brightness(bright)
    check lit(l.knobs[0]) == walk.role_led(LR_DONE).scale_brightness(bright)
    let blue = walk.role_led(LR_NEXT)
    check blue.b > blue.r and blue.b > blue.g                 # blue, green, red as they read
    let green = walk.role_led(LR_SEND)
    check green.g > green.r and green.g > green.b
    let red = walk.role_led(LR_DONE)
    check red.r > red.g and red.r > red.b
    for i in 0 ..< STD10.switch_count:
      if i notin [l.up, l.down, l.knobs[0], l.knobs[1]]: check lit(i) == Color()

  test "the editor's: SEND_MIDI sends, SHOW learn shows the message (and Sent), the pedal only shows":
    discard app.midi_of()
    let r = app.send(connect_frame(CMD_SEND_MIDI, @[SEND_USB, MSG_CC, 2, 25, 127, MSG_NOTE_ON, 16, 60, 100])).reply_of
    check r.cmd == CMD_ACK
    check app.midi_of() == @[@[0xB1'u8, 25, 127], @[0x9F'u8, 60, 100]]
    let again = connect_frame(CMD_SEND_MIDI, @[SEND_DIN, MSG_PC, 3, 7, 0])
    check app.send(again).reply_of.cmd == CMD_ACK
    check app.midi_of() == @[@[0xC2'u8, 7]]
    check app.send(again).reply_of.cmd == CMD_ACK          # its answer lost, sent again: not sent twice
    check app.midi_of().len == 0
    check app.send(connect_frame(CMD_SEND_MIDI, @[SEND_USB])).reply_of.cmd == CMD_NAK
    check app.send(connect_frame(CMD_SEND_MIDI, @[SEND_USB, 9, 1, 1, 1])).reply_of.cmd == CMD_NAK
    check app.send(connect_frame(CMD_SEND_MIDI, @[SEND_USB, MSG_CC, 0, 1, 1])).reply_of.cmd == CMD_NAK
    check app.send(connect_frame(CMD_SHOW, @[SHOW_LEARN, 0, 1])).reply_of.cmd == CMD_ACK
    app.both(ui)
    check ui.ui.screen == SC_LEARN and ui.ui.learn.remote and ui.ui.learn.current.part == "Rate"
    check not ui.ui.learn.sending(app.hal.ticks_ms)
    discard app.send(connect_frame(CMD_INPUT, input(INPUT_PUSH, 0, 1)))
    app.both(ui)
    discard app.send(connect_frame(CMD_INPUT, input(INPUT_PUSH, 0, 0)))
    app.hal.sw_down[0] = true                      # its own inputs: nothing
    app.both(ui)
    app.hal.sw_down[0] = false
    app.both(ui)
    check app.midi_of().len == 0 and ui.ui.learn.current.part == "Rate"
    check app.send(connect_frame(CMD_SHOW, @[SHOW_LEARN, 1, 1])).reply_of.cmd == CMD_ACK
    app.both(ui)
    check ui.ui.learn.sending(app.hal.ticks_ms)
    app.both(ui, 5000)
    check ui.ui.learn.current.part == "Rate"       # the editor moves it on, not the pedal
    let n = learn_list(app.engine.config).len
    check app.send(connect_frame(CMD_SHOW, @[SHOW_LEARN, 0, uint8(n)])).reply_of.cmd == CMD_NAK
    check app.send(connect_frame(CMD_SHOW, @[SHOW_LEARN, 2, 0])).reply_of.cmd == CMD_NAK
    check app.send(connect_frame(CMD_SHOW, @[SHOW_RELEASE, 0, 0])).reply_of.cmd == CMD_ACK
    app.both(ui)
    check ui.ui.screen == SC_MAIN
