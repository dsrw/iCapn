## The rig's tempo (FIRMWARE-CHANGES 119, UNIFIED-CONFIG.md "Tempo"): taps, the
## MIDI clock heard (it has the tempo while it runs) and the one the pedal sends
## (Clock out), thru dropping the clock where the pedal sends its own, a light
## flashing with the tempo, the pedal's menus, the kept state and the format's
## round trip. Included by test_all.nim (after test_connect and test_live_store,
## whose helpers it uses).

import ../src/icaptain/tempo
from ../src/icaptain/rules/runtime import TEMPO_ID
from ../src/icaptain/rules/program import fnv1a
from ../src/icaptain/rules/player import switch_look, keep, restore

proc later_us(app: var IoApp, us: int) =
  app.hal.start = app.hal.start - init_duration(microseconds = us)

proc clock_ticks(app: var IoApp): int =
  ## The clock ticks the pedal sent (taken; each once, though the host HAL records
  ## one for each port it went to).
  var rest: seq[seq[uint8]]
  for m in app.hal.midi_out:
    if m == @[CLOCK_TICK]: inc result
    else: rest.add m
  app.hal.midi_out = rest

proc clock_in(app: var IoApp, b: uint8) =
  app.hal.midi_in_queue.add HalMidiIn(realtime: b, port: PORT_USB)

proc tempo_boot(cfg: Config): IoApp =
  ## A blank pedal (`live_reset`) started on this config.
  live_reset()
  IoApp.init(STD10, cfg)

proc tap_tempo_rig(): Config =
  result = default_config()
  result.switches[0].send_mode = SEND_TAP
  result.switches[0].tempo_light = true
  result.switches[0].color = 3

suite "the tempo: taps, the clock heard, the clock sent":
  test "taps: the first only starts the count; then the average of the last four intervals":
    var t: TapTempo
    check t.tap(1000) == 0
    check t.tap(1500) == 120
    check t.tap(1900) == 133                           # (500 + 400) / 2 = 450 ms
    check t.tap(2200) == 150                           # 400
    check t.tap(2500) == 160                           # 375
    check t.tap(2800) == 185                           # the last four: 400, 300, 300, 300
    check t.tap(4800) == 0                             # 2 s later: starts again
    check t.tap(5800) == 60
    check t.tap(5800) == 0                             # (the same moment: not another tap)
    var fast: TapTempo
    discard fast.tap(0)
    check fast.tap(100) == MAX_BPM                     # 600 BPM: as fast as it goes
    var slow: TapTempo
    discard slow.tap(0)
    check slow.tap(1999) == MIN_BPM                    # 30 BPM: as slow as it goes

  test "the beat at the rig's tempo, carrying on from where it is; a tap starts it":
    var c = TempoClock.init(120)
    check c.beat.tick_us == 20833 and tick_us_of(60) == 41667 and tick_us_of(300) == 8333
    let before = c.beat.position(1000)
    c.set_bpm(60, 1000)
    check c.beat.tick_us == 41667 and abs(c.beat.position(1000) - before) <= 256   # (no jump)
    c.tap_beat(5000)
    check c.beat.anchor_ms == 5000 and c.beat.position(5000) == 0

  test "a light with the tempo: lit for a quarter of each beat, 150 ms at most":
    let b = Beat(anchor_ms: 0, tick_us: tick_us_of(120))
    check b.on_flash(0) and b.on_flash(124) and not b.on_flash(126) and not b.on_flash(499)
    check b.on_flash(500) and b.on_flash(624) and not b.on_flash(700)
    let slow = Beat(anchor_ms: 0, tick_us: tick_us_of(60))
    check slow.on_flash(149) and not slow.on_flash(151)            # (a quarter would be 250)
    let fast = Beat(anchor_ms: 0, tick_us: tick_us_of(300))
    check fast.on_flash(49) and not fast.on_flash(51) and fast.on_flash(200)

  test "the clock heard has the tempo while it runs; stopped, the last tempo stays":
    var c = TempoClock.init(120)
    var t = 0'u32
    for k in 0 ..< 24 * 4:                             # four beats at 100 BPM (25 ms a tick)
      c.tick(t)
      t += 25
    check c.running and c.followed_bpm(120) == 100
    check c.followed_bpm(100) == 100                   # (its jitter never flaps it)
    c.set_bpm(100, t)
    c.idle(t + 600)
    check not c.running and c.beat.tick_us == tick_us_of(100)

  test "the clock out: 24 a beat on the beat; a tempo change carries on; never two at once":
    var c = TempoClock.init(120)
    var g: ClockOut
    g.set_on(true)
    var sent: seq[int64]
    var us = 0'u64
    while us < 2_000_000'u64:                          # a pass every 1 ms for 2 s
      if g.pump(c, uint32(us div 1000), us): sent.add int64(us)
      us += 1000
    check sent.len in 95 .. 97                         # 120 BPM: 48 a second
    for k in 1 ..< sent.len: check sent[k] - sent[k - 1] in 20_000'i64 .. 22_000'i64
    c.set_bpm(60, uint32(us div 1000))
    let at = sent.len
    while us < 4_000_000'u64:
      if g.pump(c, uint32(us div 1000), us): sent.add int64(us)
      us += 1000
    check sent.len - at in 47 .. 49                    # 2 s at 60 BPM
    check sent[at] - sent[at - 1] >= 10_000            # (at least half a tick after the last)
    for k in at + 1 ..< sent.len: check sent[k] - sent[k - 1] in 41_000'i64 .. 43_000'i64
    var due = g.due_us(c, uint32(us div 1000), us)
    check due > int64(us) and due - int64(us) <= 41_667
    g.set_on(false)
    check g.due_us(c, uint32(us div 1000), us) == -1

  test "thru: the clock dropped where the pedal sends its own; Start, Stop and Continue pass":
    var cfg = default_config()
    cfg.system.thru_usb = true
    cfg.system.thru_din = true
    var e = Engine.init(cfg, STD10)
    e.on_realtime(CLOCK_TICK, 0, PORT_USB)
    check e.pending.len == 1 and e.pending[0].ports == {PORT_USB, PORT_AIR, PORT_DIN}
    e.pending.set_len(0)
    e.config.system.clock_usb = true                  # the pedal's clock on USB
    e.on_realtime(CLOCK_TICK, 25, PORT_USB)
    check e.pending.len == 1 and e.pending[0].ports == {PORT_AIR, PORT_DIN}
    e.pending.set_len(0)
    e.config.system.clock_din = true                  # ...and DIN (on the STD10, the radio's wire)
    check e.clock_ports == {PORT_USB, PORT_AIR, PORT_DIN}
    e.on_realtime(CLOCK_TICK, 50, PORT_USB)
    check e.pending.len == 0
    e.on_realtime(CLOCK_START, 60, PORT_USB)
    check e.pending.len == 1 and e.pending[0].msg.to_bytes == @[0xFA'u8] and PORT_USB in e.pending[0].ports
    e.pending.set_len(0)
    e.config.system.thru_usb = false
    e.config.system.thru_din = false
    e.on_realtime(CLOCK_STOP, 70, PORT_USB)
    check e.pending.len == 0                           # (no thru: nothing)

  test "on the pedal: a Tap tempo switch sets the tempo, pops it up, and flashes with it":
    var app = tempo_boot(tap_tempo_rig())
    discard app.pass(10)
    check app.rules.rt.tempo == DEFAULT_BPM
    app.tap(0)
    discard app.pass(500 - 50)
    app.tap(0)                                         # 500 ms: 120
    discard app.pass(400 - 50)
    app.tap(0)                                         # then 400: 133
    check app.rules.rt.tempo == 133
    check app.last_status.tempo_bpm == 133 and app.last_status.view_on    # (its popup, as a knob's)
    check app.last_status.edit_value == 133 and app.last_status.edit_lo == MIN_BPM
    var name = ""
    for ch in app.last_status.edit_name:
      if ch == '\0': break
      name.add ch
    check name == "Tempo"
    # its light: lit as a beat starts (on the last tap), at the rig's off brightness after
    let beat = app.engine.tempo.beat
    let on = app.rules.switch_look(0, int64(beat.anchor_ms) + 10, beat)
    let off = app.rules.switch_look(0, int64(beat.anchor_ms) + 200, beat)
    check look_level(on) == FULL_LEVEL and look_level(off) == app.engine.config.system.off_level
    check look_rgb(on) == look_rgb(off)
    var dim = tap_tempo_rig()
    dim.system.off_level = 30                          # (the rig's Off brightness, whatever it is)
    var app3 = tempo_boot(dim)
    discard app3.pass(10)
    check look_level(app3.rules.switch_look(0, int64(app3.engine.tempo.beat.anchor_ms) + 200,
                                            app3.engine.tempo.beat)) == 30
    var dark = tap_tempo_rig()
    dark.switches[0].tempo_light = false               # Blink with tempo off: steady
    var app2 = tempo_boot(dark)
    discard app2.pass(10)
    check app2.rules.switch_look(0, 200, app2.engine.tempo.beat) ==
          app2.rules.switch_look(0, 10, app2.engine.tempo.beat)

  test "on the pedal: Clock out sends 24 a beat at the tempo; the clock heard has it, then keeps it":
    var cfg = tap_tempo_rig()
    cfg.system.clock_usb = true
    cfg.system.tempo = 100                             # the rig's tempo, as it starts
    var app = tempo_boot(cfg)
    discard app.pass(10)
    check app.rules.rt.tempo == 100
    discard app.clock_ticks()
    for _ in 0 ..< 1200:                               # 1.2 s, a pass a millisecond
      app.later(1)
      discard app.tick()
    check app.clock_ticks() in 47 .. 49                # 100 BPM: 40 a second
    check app.clock_due_us() > 0
    # A clock comes in at 140 BPM (a tick every 17.857 ms): it has the tempo
    var since = 0
    for k in 0 ..< 24 * 6:
      app.clock_in(CLOCK_TICK)
      let step = if k mod 7 == 6: 17 else: 18          # (17.857 on average)
      for _ in 0 ..< step:
        app.later(1)
        discard app.tick()
        since += 1
    check app.engine.tempo.running and app.last_status.clock_in
    check app.rules.rt.tempo in 139 .. 141
    # the pedal's clock out at the followed tempo, the incoming one not passed thru as well
    discard app.clock_ticks()
    let before = app.rules.rt.tempo
    app.tap(0)
    discard app.pass(200)
    app.tap(0)                                         # taps change nothing while it runs
    check app.rules.rt.tempo == before
    for _ in 0 ..< 800:                                # it stops: the last tempo stays
      app.later(1)
      discard app.tick()
    check not app.engine.tempo.running and app.rules.rt.tempo == before
    discard app.clock_ticks()
    for _ in 0 ..< 1000:
      app.later(1)
      discard app.tick()
    let n = app.clock_ticks()
    check abs(n - before * 24 div 60) <= 2

  test "the tempo is kept with the rig's state, and the menus set it":
    var app = tempo_boot(tap_tempo_rig())
    discard app.pass(10)
    app.tap(0)
    discard app.pass(600)
    app.tap(0)                                         # 650 ms: 92
    check app.rules.rt.tempo == 92
    let kept = app.rules.keep(changed = true)
    var found = false
    for m in kept.memories:
      if m.id == fnv1a(TEMPO_ID): found = m.v.n == 92
    check found
    var fresh = tempo_boot(tap_tempo_rig())
    discard fresh.pass(10)
    check fresh.rules.rt.tempo == DEFAULT_BPM
    fresh.rules.restore(kept)
    check fresh.rules.rt.tempo == 92
    check fresh.rules.keep(changed = true).memories.len >= 1
    var edited = tap_tempo_rig()
    edited.system.tempo = 60                           # the rig's tempo changed since (an editor, the menus):
    var newer = tempo_boot(edited)                     # it starts at its new one, not the one it was left at
    discard newer.pass(10)
    newer.rules.restore(kept)
    check newer.rules.rt.tempo == 60
    var untouched = tempo_boot(tap_tempo_rig())
    discard untouched.pass(10)
    check untouched.rules.keep(changed = true).memories.len == 0   # (at its start: nothing kept)
    # Setup > Rig > Tempo: from the tempo now, a BPM a detent; the rig's from then on
    var ui = Ui.init()
    var cfg = tap_tempo_rig()
    ui.tempo_bpm = 92
    ui.stack = @[NavEntry(screen: SC_MAIN, sel: 0), NavEntry(screen: SC_SETUP, sel: 0), NavEntry(screen: SC_TEMPO, sel: 0)]
    ui.sel = 0
    ui.click(cfg)
    check ui.editing
    ui.rotate(cfg, 1)
    check cfg.system.tempo == 93 and ui.tempo_request == 93
    ui.rotate(cfg, 1)
    check cfg.system.tempo == 94
    ui.click(cfg)
    check not ui.editing
    ui.sel = 1
    ui.click(cfg)
    check cfg.system.clock_usb

  test "the format: the rig's tempo, Clock out and the Tap tempo switch, to the pedal and back":
    var cfg = tap_tempo_rig()
    cfg.system.tempo = 96
    cfg.system.clock_usb = true
    cfg.system.clock_din = true
    cfg.switches[1].tempo_light = true                 # a toggle blinking with the tempo
    let ctl = controls_to_json(cfg)
    let sys = std_json.parse_json(system_to_json(cfg.system))
    let doc = document.merge(ctl, nil, sys, std_json.parse_json(palette_to_json(cfg.palette))).doc
    check std_json.get_int(doc["tempo"]) == 96
    check std_json.`$`(doc["clock_out"]) == "[\"usb\",\"din\"]"
    check std_json.`$`(doc["controls"][0]["on"]) == "{\"press\":[{\"op\":\"tap_tempo\"}]}"
    check not std_json.has_key(doc["controls"][0], "blink")            # (a Tap tempo switch's default)
    check std_json.get_str(doc["controls"][1]["blink"]) == "tempo"
    let sp = document.split(doc, std_json.parse_json(ctl))
    check sp.advanced.len == 0
    var back = cfg
    load_controls(sp.controls, back)
    back.system = load_system(std_json.`$`(document.system_for(sys, doc, sp)))
    check controls_to_json(back) == ctl
    check back.system.tempo == 96 and back.system.clock_usb and back.system.clock_din and not back.system.clock_air
    # a Tap tempo switch that doesn't blink, and the defaults left out
    cfg.switches[0].tempo_light = false
    cfg.system = default_config().system
    let d2 = document.merge(controls_to_json(cfg), nil, std_json.parse_json(system_to_json(cfg.system)),
                            std_json.parse_json(palette_to_json(cfg.palette))).doc
    check std_json.`$`(d2["controls"][0]["blink"]) == "false"
    check not std_json.has_key(d2, "tempo") and not std_json.has_key(d2, "clock_out")
