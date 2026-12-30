## The pedal's own controls, its records, as the pedal runs them: compiled into the
## program's second section (`rules/standard.nim`; UNIFIED-CONFIG.md, "The pedal's
## records, run as the program") and played on core0, the switches, the encoder, its
## push and the jacks, the gear's feedback, pages, groups and pads. (What they do is
## also the compiler's program for the same controls, step by step: test_both_ways.)
## Included by test_all.nim (after test_connect, test_sysex, test_pages, test_pads
## and test_live_store, whose helpers it uses: `tap` is test_live_store's).

import ../src/icaptain/rules/player

proc pedal_of(cfg: Config): IoApp =
  ## A pedal just started with `cfg` and nothing else (no program from the editor),
  ## quiet.
  discard app_rules_reset()
  Hal.init(STD10).flash_clear()
  result = booted(STD10, cfg)
  for _ in 0 ..< 4: discard result.pass()
  discard result.midi_of()

proc down(app: var IoApp, i: int) =
  app.hal.sw_down[i] = true
  discard app.pass()

proc up(app: var IoApp, i: int) =
  app.hal.sw_down[i] = false
  discard app.pass()

proc heard(app: var IoApp, m: MidiMsg) =
  app.hal.midi_in_queue.add HalMidiIn(msg: m, port: PORT_USB)
  discard app.pass()

proc turn(app: var IoApp, d: int) =
  app.hal.enc_delta = d
  discard app.pass()

proc jack(app: var IoApp, j, pos: int) =
  app.hal.adc[j] = pos
  discard app.pass()

proc sent(app: var IoApp): seq[MidiMsg] =
  ## What it sent since last asked (each message once).
  for b in app.midi_of():
    var m: MidiMsg
    m.channel = MidiChannel((b[0] and 0x0F) + 1)
    m.kind = case b[0] and 0xF0
      of 0x90: MIDI_NOTE_ON
      of 0x80: MIDI_NOTE_OFF
      of 0xC0: MIDI_PROGRAM_CHANGE
      else: MIDI_CC
    m.data1 = b[1]
    if b.len > 2: m.data2 = b[2]
    result.add m

proc changed(app: var IoApp, cfg: Config) =
  ## The config changed as the menus change it.
  app.engine.config = cfg
  app.restandard()
  discard app.pass()

proc shade_look(app: IoApp, s: Shade): int = app.engine.config.palette.look(s)

suite "the pedal's own switches":
  test "momentary sends 127 then 0":
    var c = clovis_comet()
    c.switches[0].send_mode = SEND_MOMENTARY
    var app = pedal_of(c)
    app.down(0)
    check app.sent == @[cc(1, 1, 127)]
    app.up(0)
    check app.sent == @[cc(1, 1, 0)]

  test "a switch sends everywhere":
    var c = clovis_comet()
    c.switches[0].send_mode = SEND_MOMENTARY
    var app = pedal_of(c)
    app.hal.midi_out = @[]
    app.down(0)
    check app.hal.midi_out.count(cc(1, 1, 127).to_bytes) >= 2   # (the host HAL: once for each port)

  test "an extra message goes with the CC; with the CC off, only the extra":
    var c = clovis_comet()
    c.switches[0].send_mode = SEND_MOMENTARY
    c.switches[0].cc = 5'u8
    c.switches[0].on_messages = @[program_change(2, 10)]
    c.switches[0].off_messages = @[]
    var app = pedal_of(c)
    app.down(0)
    check app.sent == @[cc(1, 5, 127), program_change(2, 10)]
    app.up(0)
    c.switches[0].cc_enabled = false
    app.changed(c)
    discard app.sent
    app.down(0)
    check app.sent == @[program_change(2, 10)]

  test "a toggle flips, lit while on; unlit, its color at the rig's unlit brightness":
    var c = clovis_comet()
    c.switches[0].send_mode = SEND_TOGGLE
    c.switches[0].feedback_mode = FB_AUTO
    var app = pedal_of(c)
    app.tap(0)
    check app.sw_on(0) and app.look(0) == app.shade_look(c.switches[0].lit_shade)
    app.tap(0)
    check not app.sw_on(0) and
          app.look(0) == app.shade_look(shade(c.switches[0].color, c.system.unlit_level))

  test "the gear's feedback: its on value on, its off value off, any other ignored":
    var c = clovis_comet()
    c.switches[0].send_mode = SEND_TOGGLE
    c.switches[0].feedback_mode = FB_MIDI
    var app = pedal_of(c)
    app.heard(cc(1, 1, 42))
    check not app.sw_on(0)
    app.heard(cc(1, 1, 127))
    check app.sw_on(0) and app.look(0) == app.shade_look(c.switches[0].lit_shade)
    app.heard(cc(1, 1, 42))
    check app.sw_on(0)
    app.heard(cc(1, 1, 0))
    check not app.sw_on(0)

  test "a disabled switch sends nothing, logs nothing, and is dark":
    var c = clovis_comet()
    c.switches[1].send_mode = SEND_DISABLED
    var app = pedal_of(c)
    let before = app.engine.log.writes
    app.tap(1)
    check app.sent.len == 0 and app.engine.log.writes == before and app.look(1) == 0

  test "an advanced switch, out of date, is left alone; the others still play":
    var c = default_config()
    c.switches[0].advanced = true
    c.encoder.advanced = true
    var app = pedal_of(c)
    app.tap(0)
    app.turn(1)
    app.rules.encoder_click()
    discard app.pass()
    check app.sent.len == 0 and app.look(0) == 0
    app.down(1)
    check app.sent.len == 1

suite "the pedal's own encoder, push and jacks":
  test "absolute encoder clamps to its range and sends":
    var c = default_config()
    c.system.encoder_use = EU_MIDI
    c.encoder.min = 0
    c.encoder.max = 127
    var app = pedal_of(c)
    app.turn(70)
    app.turn(70)
    check app.enc_value == 127 and app.sent[^1] == cc(1, c.encoder.cc, 127)

  test "a relative encoder sends two's complement":
    var c = default_config()
    c.system.encoder_use = EU_MIDI
    c.encoder.mode = ENC_RELATIVE
    var app = pedal_of(c)
    app.turn(1)
    check app.sent[^1].data2 == 1'u8
    app.turn(-1)
    check app.sent[^1].data2 == 0x7F'u8

  test "a momentary push sends on then off, on the click":
    var c = default_config()
    c.push.send_mode = PUSH_MOMENTARY
    var app = pedal_of(c)
    app.rules.encoder_click()
    discard app.pass()
    check app.sent.map_it(int(it.data2)) == @[127, 0]

  test "a disabled jack sends nothing":
    var c = default_config()
    c.expression[0].mode = EXP_DISABLED
    var app = pedal_of(c)
    for pos in [0, 64, 127, 0, 100]: app.jack(0, pos)
    check app.sent.len == 0

  test "a momentary jack (a coconut): one clean 127 going down, one clean 0 coming back":
    var c = default_config()
    c.expression[1].mode = EXP_MOMENTARY
    var app = pedal_of(c)
    for pos in [5, 20, 50, 80, 100, 120]: app.jack(1, pos)
    check app.sent.filter_it(it.data1 == c.expression[1].cc).map_it(int(it.data2)) == @[127]
    for pos in [120, 90, 50, 20, 5]: app.jack(1, pos)
    check app.sent.filter_it(it.data1 == c.expression[1].cc).map_it(int(it.data2)) == @[0]

  test "a continuous jack over a range (heel to toe), either way round":
    var c = default_config()
    c.expression[0].mode = EXP_CONTINUOUS
    c.expression[0].min = 20
    c.expression[0].max = 100
    var app = pedal_of(c)
    for pos in [64, 0, 127]: app.jack(0, pos)
    check app.sent.map_it(int(it.data2)) == @[60, 20, 100]
    c.expression[0].min = 127
    c.expression[0].max = 0
    app.changed(c)
    discard app.sent
    for pos in [0, 127]: app.jack(0, pos)
    check app.sent.map_it(int(it.data2)) == @[127, 0]
    check scaled(64, 20, 100) == 60 and scaled(1, 0, 10) == 0 and scaled(7, 0, 10) == 1

  test "a continuous jack sends on a change, not on jitter":
    var c = default_config()
    c.expression[0].mode = EXP_CONTINUOUS
    var app = pedal_of(c)
    for pos in [40, 40, 41, 50]: app.jack(0, pos)
    check app.sent.len == 2

suite "the pedal's own pages":
  test "page switches, each page's own states, a release where its press went":
    var app = pedal_of(paged_config())
    app.tap(0)                                                 # Drive on (main)
    check app.sent[^1] == cc(1, 20, 127) and app.sw_on(0)
    app.tap(9)                                                 # Next page: Effects
    check app.page == 1 and app.sent.len == 0 and not app.sw_on(0)
    app.tap(0)                                                 # Delay on (fx)
    check app.sent[^1] == cc(1, 21, 127)
    app.tap(9)
    app.tap(9)                                                 # round to Main
    check app.page == 0 and app.sw_on(0)                       # Drive's still on
    check look_level(app.look(8)) == 0 or app.look(8) == 0     # FX dark off its page...
    app.tap(8)
    check app.page == 1 and app.look(8) == app.shade_look(shade(5))   # ...lit on it
    discard app.sent
    app.down(0)                                                # pressed on Effects...
    check app.go_page(0)
    app.up(0)                                                  # ...let go on Main: nothing on Main
    check app.page == 0 and app.sw_on(0)
    check app.go_page(2)
    discard app.sent
    app.tap(0)                                                 # nothing on Keys
    check app.sent.len == 0

  test "the encoder steps through them, stopping at the ends":
    var c = paged_config()
    c.system.encoder_use = EU_PAGE
    var app = pedal_of(c)
    app.turn(1)
    app.turn(1)
    check app.page == 2
    app.turn(1)
    check app.page == 2
    app.turn(-5)
    check app.page == 0

  test "the gear's feedback reaches a page that isn't showing":
    var app = pedal_of(paged_config())
    check app.page == 0
    app.heard(cc(1, 21, 127))                                  # the delay says it's on
    check not app.sw_on(0)                                     # (Drive's showing)
    check app.go_page(1) and app.sw_on(0)

  test "a config changed keeps the page and each page's states":
    var app = pedal_of(paged_config())
    check app.go_page(1)
    app.tap(0)
    var c = app.engine.config
    c.switches[1].color = 6                                    # a change elsewhere
    app.changed(c)
    check app.page == 1 and app.sw_on(0)

suite "the pedal's own groups":
  test "turned on, the others in its group turn off: their off messages, their lights":
    var app = pedal_of(paged_config(GROUPED_RIG))
    app.tap(0)
    app.tap(3)                                                 # group 2: its own
    discard app.sent
    app.tap(1)
    check app.sent == @[cc(1, 30, 0), cc(1, 31, 127)]
    check not app.sw_on(0) and app.sw_on(1) and app.sw_on(3)
    app.tap(1)                                                 # turned off: nothing else
    check app.sent == @[cc(1, 31, 0)]
    app.tap(0)
    discard app.sent
    app.down(2)                                                # a momentary in it, held
    check app.sent == @[cc(1, 30, 0), cc(1, 32, 127)]
    app.tap(1)                                                 # another turned on meanwhile
    discard app.sent
    app.up(2)                                                  # let go: already off
    check app.sent.len == 0

  test "on every page: a member on a page that isn't showing turns off too":
    var c = paged_config()
    c.switches[1].group = 3                                    # REV (every page)
    c.pages[1].switches[0].group = 3                           # DLY (Effects)
    var app = pedal_of(c)
    check app.go_page(1)
    app.tap(0)                                                 # Delay on
    check app.go_page(0)
    discard app.sent
    app.tap(1)                                                 # Reverb on: Delay off
    check app.sent == @[cc(1, 21, 0), cc(2, 22, 127)]
    check app.go_page(1)
    check not app.sw_on(0)

suite "the pedal's own pads (PADS.md)":
  test "a press is the pad's note on (127) while down, its note off when let go; dark till colored":
    var c = pad_config()
    c.switches[1].channel = 5
    var app = pedal_of(c)
    app.down(1)
    check app.sent == @[note_on(5, 37, 127)]
    app.up(1)
    check app.sent == @[note_off(5, 37)]
    check app.look(1) == 0

  test "a color message: velocity is the palette entry, the channel how it shows":
    var app = pedal_of(pad_config())
    app.heard(note_on(7, 36, 5))                 # channel 7 (6 0-based): solid 100%, red
    check app.look(0) == pack_look(0xFF0000, 100)
    app.heard(note_on(1, 36, 21))                # channel 1: solid 10%, green
    check app.look(0) == pack_look(0x00FF00, 10)
    app.heard(note_on(4, 37, 45))                # another pad's note: that pad, 65%, blue
    check app.look(1) == pack_look(0x0000FF, 65) and app.look(0) == pack_look(0x00FF00, 10)
    app.heard(cc(10, 36, 5))                     # a CC on the number: not a color
    check app.look(0) == pack_look(0x00FF00, 10)

  test "pads on pages: each its own color, taken whatever page shows (FIRMWARE-CHANGES 108)":
    var c = paged_config()
    c.switches[0].send_mode = SEND_PAD
    c.switches[0].pad = pad_addr(false, 1)                  # Main: A1 (36)
    c.pages[1].switches[0].send_mode = SEND_PAD
    c.pages[1].switches[0].pad = pad_addr(true, 7)          # Effects: B7 (50)
    var app = pedal_of(c)
    app.heard(note_on(7, 36, 5))                            # Main's: red
    app.heard(note_on(4, 50, 45))                           # Effects', while Main shows: blue
    check app.look(0) == pack_look(0xFF0000, 100)
    check app.go_page(1) and app.look(0) == pack_look(0x0000FF, 65)
    app.heard(note_on(3, 36, 0))                            # Main's dark, while Effects shows
    check app.look(0) == pack_look(0x0000FF, 65)
    check app.go_page(0) and app.look(0) == 0

  test "velocity 0, or a note off on any channel, turns it dark":
    var app = pedal_of(pad_config())
    app.heard(note_on(7, 36, 5))
    app.heard(note_on(3, 36, 0))
    check app.look(0) == 0
    app.heard(note_on(7, 36, 5))
    app.heard(note_off(12, 36))
    check app.look(0) == 0

  test "only pads take colors; a pad keeps its color while it sends the same":
    var c = pad_config()
    c.switches[2].send_mode = SEND_TOGGLE
    var app = pedal_of(c)
    app.heard(note_on(7, 38, 5))                 # switch 3's pad note, but it's a toggle
    check app.look(2) != pack_look(0xFF0000, 100)
    app.heard(note_on(7, 36, 5))
    c.switches[0].label = "LOOP"
    app.changed(c)
    check app.look(0) == pack_look(0xFF0000, 100)
    c.switches[0].channel = 3                    # it sends something else now: starts dark
    app.changed(c)
    check app.look(0) == 0
