## Pads (PADS.md): a switch as an Akai-style pad, coloured by the host.
## Included by test_all.nim (after test_connect, whose helpers it uses).

import ../src/icaptain/pad

proc pad_config(): Config =
  ## Every switch a pad on the MPK's channel: 1-4 and 6-9 pads 1-8, 5 and 10
  ## pads 4 and 8.
  result = default_config()
  const PADS = [1, 2, 3, 4, 4, 5, 6, 7, 8, 8]
  for i in 0 ..< result.switches.len:
    result.switches[i].send_mode = SEND_PAD
    result.switches[i].channel = PAD_CHANNEL
    result.switches[i].pad = pad_addr(false, PADS[i])

suite "pads: the engine (PADS.md)":
  test "every switch a pad on channel 10":
    let c = pad_config()
    check c.switches[0].send_mode == SEND_PAD and c.switches[0].channel == PAD_CHANNEL
    check c.switches[0].pad.pad_note == 36 and c.switches[3].pad.pad_note == 39

  test "a press is the pad's note on (127) while down, its note off when let go; the light doesn't change":
    var e = Engine.init(pad_config(), STD10)
    e.config.switches[1].channel = 5
    e.switch_edge(1, true)
    check e.pending.len == 1 and e.pending[0].msg == note_on(5, 37, 127)
    e.switch_edge(1, true)                       # (a repeat changes nothing)
    check e.pending.len == 1
    e.switch_edge(1, false)
    check e.pending.len == 2 and e.pending[1].msg == note_off(5, 37)
    check e.sw[1].pad == 0 and e.pad_look(1, 0) == 0   # dark until the host colours it

  test "a colour message: velocity is the palette entry, the channel how it shows":
    var e = Engine.init(pad_config(), STD10)
    e.on_midi_in(note_on(7, 36, 5))              # channel 7 (6 0-based): solid 100%, red
    check e.sw[0].pad == 6 * 128 + 5
    check e.pad_look(0, 0) == pack_look(0xFF0000, 100)
    e.on_midi_in(note_on(1, 36, 21))             # channel 1: solid 10%, green
    check e.pad_look(0, 0) == pack_look(0x00FF00, 10)
    e.on_midi_in(note_on(4, 37, 45))             # another pad's note: that pad, 65%, blue
    check e.pad_look(1, 0) == pack_look(0x0000FF, 65)
    check e.pad_look(0, 0) == pack_look(0x00FF00, 10)
    e.on_midi_in(note_on(16, 37, 3))             # (any channel: it's how it shows, not which pad)
    check pad_index(e.sw[1].pad) == 3 and pad_behaviour(e.sw[1].pad) == 15
    e.on_midi_in(cc(10, 36, 5))                  # a CC on the number: not a colour
    check e.pad_look(0, 0) == pack_look(0x00FF00, 10)

  test "velocity 0, or a note off on any channel, turns it dark":
    var e = Engine.init(pad_config(), STD10)
    e.on_midi_in(note_on(7, 36, 5))
    e.on_midi_in(note_on(3, 36, 0))
    check e.sw[0].pad == 0 and e.pad_look(0, 0) == 0
    e.on_midi_in(note_on(7, 36, 5))
    e.on_midi_in(note_off(12, 36))
    check e.pad_look(0, 0) == 0

  test "only pads take colours; a pad's colour survives an upload that keeps it a pad":
    var c = pad_config()
    c.switches[2].send_mode = SEND_TOGGLE
    var e = Engine.init(c, STD10)
    e.on_midi_in(note_on(7, 38, 5))              # switch 3's pad note, but it's a toggle
    check e.sw[2].pad == 0 and not e.is_pad(2)
    e.on_midi_in(note_on(7, 36, 9))
    var c2 = c
    c2.switches[0].label = "LOOP"
    e.reconfigure(c2)
    check pad_index(e.sw[0].pad) == 9
    c2.switches[0].channel = 3                   # it sends something else now: starts dark
    e.reconfigure(c2)
    check e.sw[0].pad == 0

  test "no clock: pulsing and blinking at 120 BPM":
    var b = PadBeat.init                         # 500 ms a beat, 20.833 ms a tick
    let blink8 = pad_colour(14, 5)               # channel 13 (0-based): blink every 1/8 (250 ms)
    check pad_look(blink8, b, 0) == 0xFF0000 and pad_look(blink8, b, 124) == 0xFF0000
    check pad_look(blink8, b, 126) == 0 and pad_look(blink8, b, 249) == 0
    check pad_look(blink8, b, 251) == 0xFF0000
    let blink24 = pad_colour(12, 5)              # 1/24 note: 4 ticks, 83 ms
    check pad_look(blink24, b, 40) == 0xFF0000 and pad_look(blink24, b, 45) == 0
    let pulse4 = pad_colour(10, 5)               # channel 9: pulse every 1/4 (500 ms)
    check look_level(pad_look(pulse4, b, 0)) == 100
    check look_level(pad_look(pulse4, b, 250)) == PULSE_FLOOR
    let mid = look_level(pad_look(pulse4, b, 125))
    check mid > PULSE_FLOOR and mid < 100
    check look_rgb(pad_look(pulse4, b, 125)) == 0xFF0000

  test "with a clock: in step with its ticks, from Start; back to 120 BPM when it stops":
    var c = PadClock.init
    var t = 1000'u32
    c.realtime(CLOCK_START, t)
    for k in 0 ..< 24 * 4:                       # 4 beats at 100 BPM: 25 ms a tick
      c.realtime(CLOCK_TICK, t)
      t += 25
    check c.running and c.beat.tick_us == 25000
    let blink4 = pad_colour(15, 5)               # blink every 1/4: a beat (24 ticks, 600 ms here)
    check pad_look(blink4, c.beat, 1000 + 2400) == 0xFF0000   # the 5th beat starts lit
    check pad_look(blink4, c.beat, 1000 + 2400 + 290) == 0xFF0000
    check pad_look(blink4, c.beat, 1000 + 2400 + 310) == 0     # half a beat at 100 BPM is 300 ms
    c.realtime(CLOCK_START, t)                   # Start again, at a time off the beat
    t += 7
    c.realtime(CLOCK_TICK, t)
    check c.beat.position(t) == 0                # its first tick is the beat's first
    c.idle(t + CLOCK_LOST_MS + 1)
    check not c.running and c.beat.tick_us == DEFAULT_TICK_US

  test "a clock that drifts or changes tempo is followed":
    var c = PadClock.init
    var t = 0'u32
    c.start()
    for k in 0 ..< 48:
      c.tick(t)
      t += 20                                    # 125 BPM
    check c.beat.tick_us == 20000
    for k in 0 ..< 48:
      c.tick(t)
      t += 30                                    # slower: ~83 BPM
    check c.beat.tick_us == 30000
    check c.beat.position(t - 30) div 256 == (c.count.int mod 48)

suite "pads: the pedal (core0 and core1)":
  setup:
    discard app_rules_reset()
    var h = Hal.init(STD10)
    h.flash_clear()
    var app = IoApp.init(STD10, pad_config())

  test "pressed it sends its note; the host's colour shows on its LED, in the stream and the status":
    discard app.send(connect_frame(CMD_SUBSCRIBE, @[1'u8, 0, 0]))
    discard app.pass()
    app.hal.sw_down[0] = true
    discard app.pass()
    check @[0x99'u8, 36, 127] in app.midi_of()
    app.hal.sw_down[0] = false
    discard app.pass()
    check @[0x89'u8, 36, 0] in app.midi_of()
    check app.hal.pixels[0] == OFF                       # nothing heard yet: dark
    app.hal.midi_in_queue.add HalMidiIn(msg: note_on(7, 36, 5), port: PORT_USB)   # solid red, 100%
    let ev = app.pass()
    let want = led_of_look(pack_look(0xFF0000, 100)).scale_brightness(app.engine.brightness)
    check app.hal.pixels[0] == want
    var streamed = -1
    for e in ev:
      if e.kind == EV_LED and e.index == 0: streamed = int(e.value)
    check streamed == color_rgb(led_of_look(pack_look(0xFF0000, 100)))   # before the pedal's brightness
    app.hal.midi_in_queue.add HalMidiIn(msg: note_on(1, 36, 45), port: PORT_USB)   # blue, 10%
    discard app.pass()
    check app.hal.pixels[0] == led_of_look(pack_look(0x0000FF, 10)).scale_brightness(app.engine.brightness)

  test "the clock comes in as real-time bytes and paces a blink":
    for k in 0 ..< 30:
      app.hal.midi_in_queue.add HalMidiIn(realtime: CLOCK_TICK, port: PORT_USB)
    discard app.pass()
    check app.engine.pad_clock.running
    check app.midi_of().len == 0                         # (not thru, not a channel message)

  test "core1 draws a pad's colour on its cell (the status carries it and the beat)":
    var ui = UiApp.init(STD10, app.engine.config)
    block:                       # what earlier tests left between the cores
      var ev: InputEvent
      while take_input(ev): discard
      var e: LogEntry
      while take_log(e): discard
    app.hal.midi_in_queue.add HalMidiIn(msg: note_on(7, 37, 13), port: PORT_USB)  # yellow, 100%
    discard app.pass()
    discard ui.tick(app.hal.ticks_ms)
    check ui.view.sw[1].rgb == pad_code(6 * 128 + 13)
    check look_now(ui.view.sw[1].rgb, ui.view.pad_clock.beat, 0) == pack_look(0xFFFF00, 100)
    check ui.view.sw[0].rgb == pad_code(0)               # dark, but still a pad's (its label stays)

suite "pads: the pedal's menu for a pad switch":
  setup:
    var cfg = default_config()
    var ui = Ui.init()

  test "Mode pad: Pad and Channel (starting on 10), no colours":
    ui.open_switch_editor(0)
    cfg.switches[0].send_mode = SEND_TOGGLE
    cfg.switches[0].channel = 3
    ui.sel = 1                         # Mode
    ui.click(cfg)
    ui.rotate(cfg, 1)                  # toggle -> pad
    ui.click(cfg)
    check cfg.switches[0].send_mode == SEND_PAD and cfg.switches[0].channel == PAD_CHANNEL
    let labels = ui.items(cfg).map_it(it.label)
    check labels == @["Label", "Mode", "Pad", "Channel"]
    ui.sel = 3                         # Channel: 1..16, wrapping (no "disabled")
    ui.click(cfg)
    for _ in 1 .. 7: ui.rotate(cfg, 1)
    ui.click(cfg)
    check cfg.switches[0].channel == 1 and cfg.switches[0].cc_enabled
    ui.click(cfg); ui.rotate(cfg, -1); ui.click(cfg)
    check cfg.switches[0].channel == 16 and cfg.switches[0].send_mode == SEND_PAD   # (an edit, not Mode: it stays)
