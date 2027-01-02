## The state the pedal keeps of each rig across a restart (live_store.nim,
## FIRMWARE-CHANGES 73): saved a while after it changes, put back at boot, the
## whole of it sent once after the start steps; a power cut at any flash
## operation; the log moving to its other half; each rig its own; none of it
## in a rig read back. Included by test_all.nim (after test_connect,
## test_sysex and test_rig_store, whose helpers it uses).

import ../src/icaptain/live_store
from ../src/icaptain/controllers import minilab_init, minilab_color, minilab_rgb, minilab_popup, minilab_text, PK_KNOB
from ../src/icaptain/rules/runtime import Kept, KeptMemory, KeptValue, keep, restore,
  state_values, value
from ../src/icaptain/rules/program import H_STATES, H_PARAMS, count, state_id, str, fnv1a
from ../src/icaptain/rules/player import switch_label

# (A switch's knobs to edit are those of gear it acts on, as the editor makes them:
# `playable`, which every upload goes through, drops the rest. Switch 3 turns the
# boost on, which leaves the state as these tests play it.)
const LIVE_DOC = """{"icapn": 1, "name": "Kept",
  "gear": {"amp": {"name": "Amp", "channel": 1,
                   "toggles": [{"id": "boost", "cc": 20}],
                   "lists": [{"id": "chan", "send": {"cc": 30},
                              "options": [{"id": "clean", "value": 0}, {"id": "crunch", "value": 64},
                                          {"id": "lead", "value": 127}]}],
                   "knobs": [{"id": "gain", "name": "Gain", "cc": 40}]}},
  "start": [{"op": "send", "channel": 5, "midi": [{"pc": 3}]}],
  "controls": [
    {"kind": "switch", "index": 1, "label": "BST", "on": {"press": [{"op": "toggle", "gear": "amp", "part": "boost"}],
                                                       "hold": [{"op": "pick", "gear": "amp", "part": "chan", "option": "lead"}]},
     "light": {"when": {"on": "amp", "part": "boost"}, "color": 1}},
    {"kind": "switch", "index": 2, "label": "CH", "on": {"press": [{"op": "next", "gear": "amp", "part": "chan"}]}},
    {"kind": "switch", "index": 3, "label": "GAIN", "on": {"press": [{"op": "turn", "gear": "amp", "part": "boost", "on": true}]},
     "edit_knobs": [{"gear": "amp", "part": "gain"}]}]}"""

proc live_rig(name = "Kept", toggle_sw = 4): tuple[config: string, program: seq[uint8]] =
  ## The rig above, its switch 5 a standard toggle (CC 5), named `name`.
  var doc = sj(LIVE_DOC)
  std_json.`[]=`(doc, "name", std_json.`%`(name))
  let up = upload(doc)
  var c = default_config()
  do_assert load_config_blob(up.config, c)
  c.switches[toggle_sw].send_mode = SEND_TOGGLE
  c.system.encoder_use = EU_MIDI                        # (the encoder sends its CC)
  (config_blob(c), up.program)

proc live_reset() =
  ## A blank pedal: no config, no program, no saved rigs, no kept state.
  sim_live_on = true
  sim_live_reset()
  sim_rigs_reset()
  sim_build_id = SIM_BUILD_ID
  discard app_rules_reset()
  var h = Hal.init(STD10)
  h.flash_save("")

proc flashed(rig = live_rig()) =
  ## The rig in flash, as an upload would have left it.
  var h = Hal.init(STD10)
  h.flash_save(rig.config)
  discard h.rules_save(rig.program)

proc boot(): IoApp = IoApp.init(STD10, default_config())

proc drained(app: var IoApp, step = 1): seq[seq[uint8]] =
  ## Passes until the state's all sent (and a few more): the MIDI that went out.
  for k in 0 ..< 400:
    result.add app.midi_of()
    discard app.pass(step)
    if app.resync_left == 0 and app.resync_at == 0 and k > 3: break
  for k in 0 ..< 3:
    discard app.pass(step)
  result.add app.midi_of()

proc settle(app: var IoApp) =
  ## Long enough for a change to be seen (a quarter second) and saved (1 s after),
  ## and for a config changed with it to be saved too (2.5 s after).
  discard app.pass(300)
  discard app.pass(2700)

proc tap(app: var IoApp, i: int) =
  app.hal.sw_down[i] = true; discard app.pass()
  app.hal.sw_down[i] = false; discard app.pass()


proc mem(app: IoApp, id: string): int =
  let p = app.rules.rt.prog
  for s in 0 ..< p.count(H_STATES):
    if p.str(p.state_id(s)) == id: return int(app.rules.rt.state_values[s])
  -100

proc boost(app: IoApp): int = app.mem("amp.boost")

proc gain(app: IoApp): int = app.rules.rt.keep().params[0].value

proc play(app: var IoApp) =
  ## Switch 5 on, the encoder up 3, boost on, the channel on to crunch, the
  ## gain up 5 (holding switch 3, then its up arrow).
  app.tap(4)
  app.hal.enc_delta = 3
  discard app.pass()
  app.tap(0)
  app.tap(1)
  app.hal.sw_down[2] = true
  discard app.pass()
  discard app.pass(int(app.rules.rt.prog.hdr(H_HOLD_MS)) + 50)
  app.hal.sw_down[2] = false
  discard app.pass()
  check app.rules.knob_editing
  for k in 0 ..< 5: app.tap(9)
  app.tap(2)                                            # done editing
  check not app.rules.knob_editing

proc played_state_ok(app: IoApp) =
  check app.boost == 1 and app.mem("amp.chan") == 1
  check app.gain == 64 + 5
  check app.sw_on(4) and app.enc_value == 64 + 3

suite "the kept state: saved, and back at boot (live_store.nim)":
  test "saved 1 s after the last change, not before; a restart puts it all back":
    live_reset()
    flashed()
    var app = boot()
    discard app.drained()
    check app.rules_on and app.gain == 64 and app.boost == 0
    app.play()
    app.played_state_ok()
    discard app.pass(600)
    check app.live.saves == 0                         # still settling
    discard app.pass(500)
    discard app.pass(300)
    check app.live.saves == 1                         # one write for all of it
    discard app.pass(10_000)
    check app.live.saves == 1                         # nothing changed since
    var again = boot()
    again.played_state_ok()
    check again.live.saves == 0                       # (booting writes nothing)

  test "at boot: nothing for the restore; the start steps, then the whole state once, paced":
    live_reset()
    flashed()
    var app = boot()
    discard app.drained()
    app.play()
    app.settle()
    discard app.midi_of()
    var b = boot()
    check b.resync_left > 0
    var times: seq[int]
    var sent: seq[seq[uint8]]
    for k in 0 ..< 400:
      let m = b.midi_of()
      for x in m:
        sent.add x
        times.add int(b.hal.ticks_ms)                   # (the pedal's clock: what paces it)
      discard b.pass(1)
      if b.resync_left == 0 and k > 3: break
    for x in b.midi_of(): sent.add x                    # (the last one)
    for k in 0 ..< 5: discard b.pass(1)
    check b.midi_of().len == 0                          # once, and nothing after
    # The start step's program change first, then the state.
    check sent[0] == @[0xC4'u8, 3]
    let state = sent[1 .. ^1]
    check @[0xB0'u8, 20, 127] in state                  # the boost, on
    check @[0xB0'u8, 30, 64] in state                   # the channel's option, crunch
    check @[0xB0'u8, 40, 69] in state                   # the gain, as it was left
    check @[0xB0'u8, 5, 127] in state                   # switch 5, on
    check @[0xB0'u8, 43, 67] in state                   # the encoder's value
    for k in 0 ..< state.len:
      check state.count(state[k]) == 1
    for k in 2 ..< times.len:                           # a few ms apart
      check times[k] - times[k - 1] >= 3
    # Every standard toggle and nothing that isn't state: switch 5's is the only
    # one, the rest momentary.
    var ccs: seq[int]
    for x in state:
      if x[0] == 0xB0'u8: ccs.add int(x[1])
    check ccs.len == state.len and 1 notin ccs and 6 notin ccs

  test "a rig with nothing kept starts as it is, and still sends its state":
    live_reset()
    flashed()
    var app = boot()
    let got = app.drained()
    check got[0] == @[0xC4'u8, 3]
    check @[0xB0'u8, 20, 0] in got and @[0xB0'u8, 30, 0] in got and @[0xB0'u8, 40, 64] in got
    check @[0xB0'u8, 5, 0] in got and @[0xB0'u8, 43, 64] in got

  test "a start step changing a memory wins over what was kept, and what's sent is where it ended":
    live_reset()
    var doc = sj(LIVE_DOC)
    std_json.`[]=`(doc, "start", sj("""[{"op": "pick", "gear": "amp", "part": "chan", "option": "lead"}]"""))
    let up = upload(doc)
    flashed((up.config, up.program))
    var app = boot()
    discard app.drained()
    app.tap(1)                                           # lead -> clean
    check app.mem("amp.chan") == 0
    app.settle()
    var b = boot()
    check b.mem("amp.chan") == 2                        # the start step chose lead again
    let got = b.drained()
    check got.count(@[0xB0'u8, 30, 127]) == 2           # its own message, then the state's

  test "a power cut at any flash operation of a save: the old state or the new, and a boot":
    live_reset()
    flashed()
    var app = boot()
    discard app.drained()
    app.tap(0)                                          # boost on: saved
    app.settle()
    check app.live.saves == 1
    sim_live_ops = 0
    app.tap(0)                                          # off: saved
    app.settle()
    let ops = sim_live_ops
    check ops >= 1
    let good = sim_live
    for cut in 0 ..< ops:
      live_reset()
      flashed()
      var a = boot()
      discard a.drained()
      a.tap(0)
      a.settle()
      sim_live_ops_left = cut
      a.tap(0)
      a.settle()
      sim_live_power_on()
      var b = boot()
      check b.rules_on and b.boost == 1      # the old (the new one never finished)
    discard good

  test "the log fills its half, moves to the other (erasing it), and carries on; a cut there too":
    live_reset()
    flashed()
    var app = boot()
    discard app.drained()
    var moved = -1
    var erased = 0
    for k in 0 ..< 400:
      let h0 = app.live.half
      app.tap(0)
      app.settle()
      check app.live.half >= 0 and not app.live.failed
      if h0 >= 0 and app.live.half != h0:
        moved = k
        for b in sim_live[(1 - app.live.half) * 0x2000 ..< (2 - app.live.half) * 0x2000]:   # (the old half, whole)
          if b != 0xFF: inc erased
        break
    check moved > 10 and erased > 0                     # many saves to a half; the old one kept till next time
    let on = app.boost
    check boot().boost == on
    for k in 0 ..< 5:
      app.tap(0)
      app.settle()
    check boot().boost == app.boost
    # A cut at each operation of a save that moves the log: the old state or the new.
    live_reset()
    flashed()
    app = boot()
    discard app.drained()
    var found = false
    for k in 0 ..< 400:
      let before = sim_live
      let h0 = app.live.half
      let was = app.boost
      sim_live_ops = 0
      app.tap(0)
      app.settle()
      if h0 >= 0 and app.live.half != h0:               # this one moved it
        found = true
        let ops = sim_live_ops
        check ops >= 4                                  # two erases, the record, the seal
        let body = encode(LiveState(kept: app.rules.rt.keep(changed = true)))
        for cut in 0 ..< ops + 1:
          sim_live = before
          sim_live_ops_left = cut
          var s = scan_live(app.hal)
          discard s.put(app.hal, app.rig_fp, KIND_STATE, body, [app.rig_fp])
          sim_live_power_on()
          let b = boot()
          check b.live.half >= 0
          if cut < ops: check b.boost in [was, 1 - was]
          else: check b.boost == 1 - was
        break
    check found
  test "another rig's state is never put back on this one; what's kept goes by id":
    live_reset()
    flashed(live_rig("A"))
    var a = boot()
    discard a.drained()
    a.play()
    a.settle()
    check a.live.saves == 1
    flashed(live_rig("B"))                               # another rig, by hand
    var b = boot()
    check b.gain == 64 and b.boost == 0 and not b.sw_on(4)
    # A's record onto B's program: what matches by id (all of it here) comes back.
    var st: LiveState
    let k = b.live.entry(a.rig_fp)
    check k >= 0 and decode(b.live.body(b.hal, k), st)
    b.rules.rt.restore(st.kept)
    check b.gain == 69 and b.boost == 1
    # ...and an id it doesn't have, or a type that isn't the memory's, is left.
    var odd = Kept(memories: @[KeptMemory(id: fnv1a("amp.nothing"), v: KeptValue(ty: ST_INT, n: 5)),
                               KeptMemory(id: fnv1a("amp.chan"), v: KeptValue(ty: ST_BOOL, n: 1))])
    b.rules.rt.restore(odd)
    check b.mem("amp.chan") == 1                        # (crunch, from A's)

  test "a memory is kept in 9 bytes, with its type; a record of another layout isn't read":
    let opt = fnv1a("lead")
    let ms = @[KeptMemory(id: 1, v: KeptValue(ty: ST_BOOL, n: 1)), KeptMemory(id: 2, v: KeptValue(ty: ST_INT, n: -4)),
               KeptMemory(id: 3, v: KeptValue(ty: ST_ENUM, option: opt))]
    let body = encode(LiveState(kept: Kept(memories: ms)))
    check body.len == encode(LiveState()).len + 3 * 9   # (id, type, value)
    var st: LiveState
    check decode(body, st) and st.kept.memories == ms
    var bad = body
    let at = body.len - 5                                # the last value's type, made one there isn't
    check bad[at] == uint8(ord(ST_ENUM))
    bad[at] = 7
    check not decode(bad, st)
    bad = body
    bad[0] = 1                                           # the layout before (with snapshots)
    check not decode(bad, st)

  test "a firmware updated (another build): every rig starts as it is":
    live_reset()
    flashed()
    var app = boot()
    discard app.drained()
    app.tap(0)
    app.settle()
    check boot().boost == 1
    sim_build_id = SIM_BUILD_ID + 1
    var b = boot()
    check b.boost == 0 and b.live.half < 0
    b.tap(0); b.tap(0); b.tap(0)
    b.settle()
    check boot().boost == 1                  # kept from here on
    sim_build_id = SIM_BUILD_ID

suite "the kept state: each rig its own":
  test "Save rig, Load rig: each rig comes back as it was left, then sends it":
    live_reset()
    flashed(live_rig("A"))
    var app = boot()
    discard app.drained()
    app.play()
    check app.save_rig() == RN_SAVED
    let a_serial = app.serial_of("A")
    let a_fp = app.rig_fp
    # Rig B: in by hand as a saved rig, loaded; nothing kept of it: as it starts.
    let rb = live_rig("B")
    var cb = default_config()
    do_assert load_config_blob(rb.config, cb)
    check app.send_all(rig_frames(bundle_of(cb, rb.program)))[^1].cmd == CMD_ACK
    discard app.midi_of()
    check app.load_rig(app.serial_of("B")) == RN_LOADED
    check app.rig_fp != a_fp
    check app.gain == 64 and app.boost == 0 and not app.sw_on(4)
    var got = app.drained()
    check got[0] == @[0xC4'u8, 3]                       # its start steps, then its state
    check @[0xB0'u8, 40, 64] in got and @[0xB0'u8, 20, 0] in got
    app.tap(1); app.tap(1)                              # B: lead
    check app.mem("amp.chan") == 2
    # A again: as it was left (kept as it was loaded away from), and sent.
    check app.load_rig(a_serial) == RN_LOADED
    app.played_state_ok()
    got = app.drained()
    check @[0xB0'u8, 40, 69] in got and @[0xB0'u8, 20, 127] in got and @[0xB0'u8, 5, 127] in got
    # B again: lead, though nothing saved it but loading A over it.
    check app.load_rig(app.serial_of("B")) == RN_LOADED
    check app.mem("amp.chan") == 2 and app.gain == 64
    # And through a restart: B's what's playing.
    app.settle()
    check boot().mem("amp.chan") == 2

  test "deleting a saved rig drops its state; saved again, it starts as it is":
    live_reset()
    flashed(live_rig("A"))
    var app = boot()
    discard app.drained()
    app.play()
    check app.save_rig() == RN_SAVED
    let a_fp = app.rig_fp
    let ra = live_rig("A")
    # Another rig playing (New rig: the factory one), then A deleted.
    app.named_rig("Other", 9)
    app.settle()
    check app.live.entry(a_fp) >= 0
    check app.delete_rig(app.serial_of("A"))
    check app.live.entry(a_fp) < 0
    var ca = default_config()
    do_assert load_config_blob(ra.config, ca)
    check app.send_all(rig_frames(bundle_of(ca, ra.program)))[^1].cmd == CMD_ACK
    check app.load_rig(app.serial_of("A")) == RN_LOADED
    check app.gain == 64 and app.boost == 0

  test "a rig read back (SysEx READ, the editor's Load) has no trace of the state":
    live_reset()
    flashed(live_rig("A"))
    var app = boot()
    discard app.drained()
    let before_cfg = app.read_all(TARGET_CONFIG).bytes
    let before_prog = app.read_all(TARGET_RULES).bytes
    app.play()
    app.settle()
    check app.live.saves >= 1
    check app.read_all(TARGET_CONFIG).bytes == before_cfg    # the config, as it was
    check app.read_all(TARGET_RULES).bytes == before_prog    # the program, as it was
    check app.save_rig() == RN_SAVED
    let got = app.read_rig(app.serial_of("A")).bytes
    var c = default_config()
    do_assert load_config_blob(live_rig("A").config, c)
    var want = rig_part(c)
    want.system.keep_sync_fields(app.engine.config.system)
    check got == bundle_of(want, before_prog)              # exactly the rig
    for k in 0 .. got.len - 4:
      check not (got[k] == uint8('I') and got[k + 1] == uint8('C') and got[k + 2] == uint8('S') and
                 got[k + 3] == uint8('1'))

  test "the editor's upload keeps what fits by id, and sends the state once it's all in":
    live_reset()
    flashed()
    var app = boot()
    discard app.drained()
    app.play()
    discard app.drained()
    var doc = sj(LIVE_DOC)
    std_json.`[]=`(doc, "name", std_json.`%`("Kept 2"))
    let up = upload(doc)
    for fr in host_frames(TARGET_RULES, up.program) & host_frames(TARGET_CONFIG, up.config.to_bytes):
      discard app.send(fr)
    check app.gain == 69 and app.boost == 1
    let got = app.drained()
    check got.count(@[0xB0'u8, 40, 69]) == 1 and got.count(@[0xB0'u8, 20, 127]) == 1
    check @[0xC4'u8, 3] notin got                       # (an upload runs no start steps)
    app.settle()
    check boot().gain == 69                             # kept as the new rig's

  test "Factory reset loads the factory rig as it starts (what was kept of it goes), sent":
    live_reset()
    flashed()
    var app = boot()
    var ui = UiApp.init(STD10, app.engine.config)
    block:                       # what earlier tests left between the cores
      var ev: InputEvent
      while take_input(ev): discard
      var e: LogEntry
      while take_log(e): discard
      var c: Config
      discard take_uploaded_config(c)
    discard app.drained()
    app.tap(4)
    check app.sw_on(4)
    ui.ui.stack = @[NavEntry(screen: SC_MAIN), NavEntry(screen: SC_SETUP)]
    ui.ui.push(SC_SYSTEM)
    ui.ui.sel = ui.ui.item_row(ui.view.config, AC_SYS_FACTORY)
    ui.ui.click(ui.view.config)
    ui.ui.confirm_sel = 0          # (No is chosen first)
    ui.ui.click(ui.view.config)                         # Yes
    for k in 0 ..< 3: app.both_cores(ui)
    check app.rig_fp == rig_fingerprint(factory_rig())
    check not app.sw_on(4)
    check app.resync_left > 0
    # The factory rig played, then another rig, then Factory reset again: it
    # starts afresh, not as it was left.
    discard app.drained()
    var t = -1
    for i, sw in app.engine.config.switches:
      if t < 0 and sw.send_mode == SEND_TOGGLE: t = i
    check t >= 0
    app.tap(t)
    check app.sw_on(t)
    app.settle()
    let up = upload(sj(LIVE_DOC))
    for fr in host_frames(TARGET_RULES, up.program) & host_frames(TARGET_CONFIG, up.config.to_bytes):
      discard app.send(fr)
    for k in 0 ..< 3: app.both_cores(ui)                # (core1 has it too)
    discard app.drained()
    check app.rig_fp != rig_fingerprint(factory_rig())
    ui.ui.stack = @[NavEntry(screen: SC_MAIN), NavEntry(screen: SC_SETUP)]
    ui.ui.push(SC_SYSTEM)
    ui.ui.sel = ui.ui.item_row(ui.view.config, AC_SYS_FACTORY)
    ui.ui.click(ui.view.config)
    ui.ui.confirm_sel = 0          # (No is chosen first)
    ui.ui.click(ui.view.config)                         # Yes
    for k in 0 ..< 3: app.both_cores(ui)
    check app.rig_fp == rig_fingerprint(factory_rig())
    check not app.sw_on(t)
    # Already on the factory rig, unedited, played and its state kept: Factory
    # reset changes no setting there, and still starts it afresh (CMD_AFRESH).
    app.tap(t)
    check app.sw_on(t)
    app.settle()
    check boot().sw_on(t)                    # (kept)
    discard app.drained()
    ui.ui.stack = @[NavEntry(screen: SC_MAIN), NavEntry(screen: SC_SETUP)]
    ui.ui.push(SC_SYSTEM)
    ui.ui.sel = ui.ui.item_row(ui.view.config, AC_SYS_FACTORY)
    ui.ui.click(ui.view.config)
    ui.ui.confirm_sel = 0          # (No is chosen first)
    ui.ui.click(ui.view.config)                         # Yes
    for k in 0 ..< 3: app.both_cores(ui)
    check app.rig_fp == rig_fingerprint(factory_rig())
    check not app.sw_on(t) and app.resync_left > 0
    let fresh = app.drained()
    let cc = app.engine.config.switches[t].cc
    check fresh.count(@[0xB0'u8 or uint8(app.engine.config.switches[t].channel - 1), cc,
                        app.engine.config.switches[t].off_value]) == 1   # (its fresh state, sent)
    app.settle()
    check not boot().sw_on(t)                # (what was kept went)

suite "USB come up after power-on (FIRMWARE-CHANGES 80)":
  test "the rig's state goes again, as at power-on: on its battery, the cable plugged in later":
    live_reset()
    flashed()
    sim_usb_at_power_on = false
    var app = boot()
    sim_usb_at_power_on = true
    let first = app.drained()
    check first.count(@[0xB0'u8, 20, 0]) == 1                 # (sent at power-on: nowhere yet)
    discard app.pass(5000)
    check app.resync_left == 0 and app.midi_of().len == 0
    app.hal.usb_mounted = true                               # plugged in
    discard app.pass()
    check app.resync_left > 0
    let again = app.drained()
    check again.count(@[0xB0'u8, 20, 0]) == 1                 # boost off, the channel, as at power-on
    check again.count(@[0xB0'u8, 30, 0]) == 1
    check @[0xC4'u8, 3] notin again                           # (not the start steps)
    app.hal.usb_mounted = false                              # unplugged: nothing
    discard app.pass()
    check app.resync_left == 0
    app.hal.usb_mounted = true                               # and again
    discard app.pass()
    check app.drained().count(@[0xB0'u8, 20, 0]) == 1
    var up = boot()                                          # up from the start: once, at power-on
    discard up.drained()
    discard up.pass(1000)
    check up.resync_left == 0

const PADS_DOC = """{"icapn": 1, "name": "Pads",
  "gear": {"mpk": {"name": "MPK pads", "channel": 10, "pads": [{"id": "a1", "name": "A1", "note": 36},
                                                               {"id": "a2", "name": "A2", "note": 37}]},
           "daw": {"name": "DAW", "channel": 1, "toggles": [{"id": "rec", "cc": 20}]}},
  "controls": [{"kind": "pad", "gear": "mpk", "part": "a1",
                "on": {"press": [{"op": "toggle", "gear": "daw", "part": "rec"}]},
                "light": {"when": {"on": "daw", "part": "rec"}, "color": 1}}]}"""

suite "pads you play, on the pedal (CONTROLLERS.md, FIRMWARE-CHANGES 80)":
  proc pads_booted(): IoApp =
    live_reset()
    let up = upload(sj(PADS_DOC))
    var h = Hal.init(STD10)
    h.flash_save(up.config)
    discard h.rules_save(up.program)
    result = boot()
  const INQUIRY = @[0xF0'u8, 0x7E, 0x7F, 0x06, 0x01, 0xF7]
  const LIT = @[0x96'u8, 36, 4]                 # A1: red (4), 100% (channel 7)
  const PAD_OFF = @[0x90'u8, 36, 4]               # ...at 10% (channel 1)
  proc reply(app: var IoApp, mfr: uint8) =
    app.hal.sysex_in_queue.add HalSysex(bytes: @[0xF0'u8, 0x7E, 0x00, 0x06, 0x02, mfr, 0x55, 0x00, 0x19, 0x00,
                                                1, 0, 0, 0, 0xF7], port: PORT_USB)

  test "its light with the rig's state; pressed by its note; lit as it changes":
    var app = pads_booted()
    check app.rules_on
    let first = app.drained()
    check first.count(PAD_OFF) == 1
    app.hal.midi_in_queue.add HalMidiIn(msg: note_on(10, 36, 100), port: PORT_USB)
    discard app.pass()
    let pressed = app.midi_of()
    check @[0xB0'u8, 20, 127] in pressed and LIT in pressed
    app.hal.midi_in_queue.add HalMidiIn(msg: note_off(10, 36), port: PORT_USB)
    discard app.pass()
    check app.midi_of().len == 0

  test "a Device Inquiry every few seconds; no Akai reply yet: the lights again every 2 s, or its gear's refresh (0: never)":
    proc heard_in(app: var IoApp, secs: int): (int, int) =
      var inquiries, lights = 0
      for k in 0 ..< secs * 4:
        discard app.pass(250)
        for m in app.midi_of():
          if m == INQUIRY: inc inquiries
          if m == PAD_OFF: inc lights
      (inquiries, lights)
    var app = pads_booted()
    discard app.drained()
    let (inquiries, lights) = app.heard_in(10)
    check inquiries in 3 .. 4 and lights == 5
    proc with_refresh(r: int): IoApp =
      var doc = sj(PADS_DOC)
      std_json.`[]=`(doc["gear"]["mpk"], "refresh", std_json.`%`(r))
      live_reset()
      let up = upload(doc)
      var h = Hal.init(STD10)
      h.flash_save(up.config)
      discard h.rules_save(up.program)
      result = boot()
      discard result.drained()
    var five = with_refresh(5)
    check five.heard_in(10)[1] == 2
    var never = with_refresh(0)
    let n = never.heard_in(10)
    check n[1] == 0 and n[0] in 3 .. 4                        # (still asking)

  test "an Akai reply: lights again when it's new; answering, no refresh; stopped, the refresh again; anyone else's: nothing":
    var app = pads_booted()
    discard app.drained()
    discard app.pass(100)
    discard app.midi_of()
    check app.pads_state == 1                                # (not answering: unknown)
    app.reply(0x41)                                          # Roland's: let be
    discard app.pass()
    check PAD_OFF notin app.midi_of() and app.pads_state == 1
    app.reply(0x47)                                          # Akai's: newly there
    discard app.pass()
    check app.midi_of().count(PAD_OFF) == 1 and app.pads_state == 2
    for k in 0 ..< 24:                                       # 6 s, answering each inquiry: nothing more
      discard app.pass(250)
      for m in app.midi_of():
        if m == INQUIRY: app.reply(0x47)
        check m != PAD_OFF
    discard app.pass()                                       # (the last reply)
    check PAD_OFF notin app.midi_of() and app.pads_state == 2
    var lights = 0                                           # it stops answering (gone, or the host stopped passing it)
    for k in 0 ..< 48:                                       # 12 s: answered for 7 s more, then the refresh
      discard app.pass(250)
      lights += app.midi_of().count(PAD_OFF)
      if k == 20: check app.pads_state == 2
    check app.pads_state == 1 and lights in 2 .. 3
    app.reply(0x47)                                          # ...and back
    discard app.pass()
    check app.midi_of().count(PAD_OFF) == 1 and app.pads_state == 2

  test "the controller's state: on the pedal's screen (its header) and in the stream":
    var app = pads_booted()
    discard app.drained()
    var ui = UiApp.init(STD10, app.engine.config)
    for k in 0 ..< 3: app.both_cores(ui)
    check ui.ui.pads == 1
    var first = -1
    for e in app.send(connect_frame(CMD_SUBSCRIBE, @[1'u8, 0, 0])).events: (if e.kind == EV_PADS: first = e.value)
    for k in 0 ..< 4:
      for e in app.pass(): (if e.kind == EV_PADS: first = e.value)
    check first == 1
    app.reply(0x47)
    var seen = -1
    for k in 0 ..< 4:
      for e in app.pass(): (if e.kind == EV_PADS: seen = e.value)
    check seen == 2                                          # (1, and Akai's bit)
    for k in 0 ..< 3: app.both_cores(ui)
    check ui.ui.pads == 2
    live_reset()                                             # a rig without pad controls: no mark
    flashed()
    var plain = boot()
    discard plain.drained()
    check plain.pads_state == 0

  test "the controller's notes in the hint's place: connected, disconnected, and again every 15 s while it isn't":
    var app = pads_booted()
    discard app.drained()
    var ui = UiApp.init(STD10, app.engine.config)
    proc note(app: var IoApp, ui: var UiApp): string =
      for k in 0 ..< 2: app.both_cores(ui)
      ui.ui.ctl_note
    check app.note(ui) == ""                                 # (a first look: nothing said yet)
    var said: seq[(int, string)]                             # (when, what): 20 s, nothing answering
    for k in 0 ..< 80:
      discard app.pass(250)
      let n = app.note(ui)
      if n != "" and (said.len == 0 or said[^1][1] != n or k - said[^1][0] > 12): said.add (k, n)
    check said.len == 1 and said[0][1] == "MPK pads disconnected" and said[0][0] in 44 .. 62   # (15 s from boot)
    check app.note(ui) == ""                                 # (3 s, then the hint again)
    app.reply(0x47)
    discard app.pass()
    check app.note(ui) == "MPK pads connected"
    for k in 0 ..< 16: discard app.pass(250)                 # 4 s: gone again
    check app.note(ui) == ""
    var gone = -1                                            # it stops answering: said when it's taken as gone (7 s)
    for k in 0 ..< 40:
      discard app.pass(250)
      if gone < 0 and app.note(ui) == "MPK pads disconnected": gone = k
    check gone in 8 .. 16
    var again = -1                                           # ...and again 15 s after
    for k in 0 ..< 60:
      discard app.pass(250)
      if again < 0 and k > 16 and app.note(ui) == "MPK pads disconnected": again = k
    check again > 0

  test "its own output heard back (a host routing it into the pedal): no presses, no runaway":
    var doc = sj(PADS_DOC)
    std_json.`[]=`(doc["gear"]["mpk"], "channel", std_json.`%`(7))     # (a lit pad's channel: an echo lands on it)
    live_reset()
    let up = upload(doc)
    var h = Hal.init(STD10)
    h.flash_save(up.config)
    discard h.rules_save(up.program)
    var app = boot()
    var heard: seq[seq[uint8]]
    proc looped(app: var IoApp, passes: int) =
      for k in 0 ..< passes:
        discard app.pass(10)
        for m in app.midi_of():
          heard.add m
          let ch = MidiChannel((m[0] and 15) + 1)
          case m[0] and 0xF0
          of 0x90: app.hal.midi_in_queue.add HalMidiIn(msg: note_on(ch, m[1], m[2]), port: PORT_USB)
          of 0xB0: app.hal.midi_in_queue.add HalMidiIn(msg: cc(ch, m[1], m[2]), port: PORT_USB)
          else: discard
    app.looped(300)
    heard.set_len(0)
    app.hal.midi_in_queue.add HalMidiIn(msg: note_on(7, 36, 100), port: PORT_USB)
    discard app.pass()
    app.hal.midi_in_queue.add HalMidiIn(msg: note_off(7, 36), port: PORT_USB)
    app.looped(600)                                          # 6 s
    check heard.count(@[0xB0'u8, 20, 127]) == 1 and heard.count(@[0xB0'u8, 20, 0]) == 0
    check heard.count(@[0x96'u8, 36, 4]) in 2 .. 5

const LAB_DOC = """{"icapn": 1, "name": "Lab",
  "gear": {"muff": {"name": "Guitar", "channel": 2, "knobs": [{"id": "level", "name": "Muff Level", "cc": 20}]},
           "lab": {"name": "MiniLab 3", "channel": 1, "pad_channel": 10, "controller": "minilab3",
                   "dials": [{"id": "k1", "name": "Knob 1", "cc": 86}],
                   "pads": [{"id": "p1", "name": "Pad 1", "note": 36}]},
           "daw": {"name": "DAW", "channel": 3, "toggles": [{"id": "rec", "cc": 30}]}},
  "controls": [{"kind": "dial", "gear": "lab", "part": "k1", "on": {"change": [{"op": "knob", "gear": "muff", "part": "level", "value": {"input": "position"}}]}},
               {"kind": "pad", "gear": "lab", "part": "p1",
                "on": {"press": [{"op": "toggle", "gear": "daw", "part": "rec"}]},
                "light": {"when": {"on": "daw", "part": "rec"}, "color": 1}},
               {"kind": "switch", "index": 1, "on": {"press": [{"op": "knob", "gear": "muff", "part": "level", "value": 10}]}}]}"""

suite "a MiniLab 3 beside the pedal (CONTROLLERS.md, FIRMWARE-CHANGES 82, 83)":
  proc lab_booted(status = SS_CHANGES): IoApp =
    live_reset()
    let up = upload(sj(LAB_DOC))
    var c = default_config()
    do_assert load_config_blob(up.config, c)
    c.system.status = status
    var h = Hal.init(STD10)
    h.flash_save(config_blob(c))
    discard h.rules_save(up.program)
    result = boot()
  const INQUIRY = @[0xF0'u8, 0x7E, 0x7F, 0x06, 0x01, 0xF7]
  let init = minilab_init()
  let off_rgb = minilab_color(0, minilab_rgb(pack_look(0xFF2B2B, 10)))
  let rest = minilab_text("Lab", "")
  proc arturia(app: var IoApp) =
    app.hal.sysex_in_queue.add HalSysex(bytes: @[0xF0'u8, 0x7E, 0x7F, 0x06, 0x02, 0x00, 0x20, 0x6B, 0x02, 0x00,
                                                0x04, 0x04, 0x45, 0x00, 0x02, 0x01, 0xF7], port: PORT_USB)
  proc turn(app: var IoApp, v: uint8) =
    app.hal.midi_in_queue.add HalMidiIn(msg: cc(1, 86, v), port: PORT_USB)
    discard app.pass()
  proc settled(app: var IoApp): seq[seq[uint8]] =
    ## 2 s on (its init's popup gone): what went.
    for k in 0 ..< 20:
      discard app.pass(100)
      result.add app.midi_of()

  test "power-on: its pads' colors, its init, then (its popup gone) the rig's name; Arturia's reply after none: again":
    var app = lab_booted()
    let first = app.drained()
    check init in first and off_rgb in first
    check rest notin first                                   # (held back: its "Bank A" popup)
    check app.pads_state == 1 and app.controllers_state == 1
    var asked = 0
    var later: seq[seq[uint8]]
    for k in 0 ..< 16:
      discard app.pass(250)
      for m in app.midi_of():
        later.add m
        if m == INQUIRY: inc asked
    check asked >= 1
    check later.count(rest) == 1 and init notin later       # its text once; its init once
    app.arturia()
    discard app.pass()
    let again = app.midi_of()
    check init in again and off_rgb in again
    check app.pads_state == 2 and app.controllers_state == 1 + 2   # (1, and Arturia's bit)
    check rest in app.settled                                # its text again after the new init
    app.arturia()
    discard app.pass()
    check init notin app.midi_of()                           # (answering: once)

  test "it answers the Device Inquiry that went with the init: no second init":
    var app = lab_booted()
    var out1: seq[seq[uint8]]
    for k in 0 ..< 40:
      discard app.pass(25)
      for m in app.midi_of():
        out1.add m
        if m == INQUIRY: app.arturia()                       # (at once, as the owner's did)
    check out1.count(init) == 1 and app.pads_state == 2

  test "a rig loaded: its colors and text, no init":
    var app = lab_booted()
    discard app.drained()
    discard app.settled
    app.hal.midi_in_queue.add HalMidiIn(msg: note_on(10, 36, 100), port: PORT_USB)   # (a change to keep)
    discard app.pass()
    app.load_rules()
    app.resync_at = app.hal.ticks_ms                     # (its state, as after a rig loaded)
    let out1 = app.drained() & app.settled
    check init notin out1 and rest in out1

  test "a turn on it moves the Muff's level, its popup at once; the pedal's own change goes as text":
    var app = lab_booted()
    discard app.drained()
    discard app.settled
    app.turn(66)                                             # where it is
    app.turn(68)                                             # +2
    var out1 = app.midi_of()
    check @[0xB1'u8, 20, 66] in out1
    check minilab_popup(PK_KNOB, 66, "Muff Level", "66") in out1     # its popup, the same pass
    app.tap(0)                                               # switch 1: the level to 10
    let out2 = app.midi_of()
    check @[0xB1'u8, 20, 10] in out2
    check minilab_text("Muff Level", "10") in out2           # (a popup it'd not show: its text)
    check not out2.any_it(it.len > 12 and it[6] == 0x04 and it[9] == 0x1F)
    app.hal.sysex_in_queue.add HalSysex(bytes: minilab_text("Muff Level", "10"), port: PORT_USB)
    app.hal.sysex_in_queue.add HalSysex(bytes: @[0xF0'u8, 0x00, 0x20, 0x6B, 0x7F, 0x42, 0x02, 0x00, 0x40, 0x63, 0x01, 0xF7],
                                        port: PORT_USB)     # its own heard back, its bank report: nothing
    discard app.pass()
    check app.midi_of().len == 0
    check rest in app.settled                                # 2 s on: the rig's name again

  test "the pedal shows the knob a turn moved for 2 s (Status on change, always; not off)":
    for status in [SS_CHANGES, SS_ALWAYS, SS_OFF]:
      var app = lab_booted(status)
      discard app.drained()
      var ui = UiApp.init(STD10, app.engine.config)
      for k in 0 ..< 3: app.both_cores(ui)
      check not ui.ui.knob_edit.on
      app.hal.midi_in_queue.add HalMidiIn(msg: cc(1, 86, 60), port: PORT_USB)   # (where it is)
      app.hal.midi_in_queue.add HalMidiIn(msg: cc(1, 86, 66), port: PORT_USB)   # +6
      for k in 0 ..< 3: app.both_cores(ui)
      if status == SS_OFF:
        check not ui.ui.knob_edit.on
      else:
        check ui.ui.knob_edit.on and ui.ui.knob_edit.view and not ui.ui.knob_edit.edits
        check ui.ui.knob_edit.gear == "Guitar" and ui.ui.knob_edit.name == "Muff Level" and ui.ui.knob_edit.value == 70
        check ui.ui.screen == SC_MAIN
      for k in 0 ..< 4: app.both_cores(ui, 500)
      check not ui.ui.knob_edit.on
      app.tap(0)                                             # the pedal's own change: no view
      for k in 0 ..< 3: app.both_cores(ui)
      check not ui.ui.knob_edit.on

const SAME_DOC = """{"icapn": 1, "name": "Same",
  "gear": {"muff": {"name": "Guitar", "channel": 2, "knobs": [{"id": "level", "name": "Muff Level", "cc": 20},
                                                             {"id": "tone", "name": "Muff Tone", "cc": 21}]},
           "amp": {"name": "Amp", "channel": 3, "knobs": [{"id": "vol", "name": "Volume", "cc": 7}]},
           "daw": {"name": "DAW", "channel": 4, "toggles": [{"id": "rec", "cc": 30}, {"id": "play", "cc": 31}]},
           "lab": {"name": "MiniLab 3", "channel": 1, "pad_channel": 10, "controller": "minilab3",
                   "dials": [{"id": "k8", "name": "Knob 8", "cc": 117}],
                   "encoders": [{"id": "enc", "name": "Encoder", "cc": 28, "push_cc": 118}],
                   "pads": [{"id": "p1", "name": "Pad 1", "note": 36}, {"id": "p2", "name": "Pad 2", "note": 37},
                            {"id": "p3", "name": "Pad 3", "note": 38}]}},
  "controls": [{"kind": "switch", "index": 1, "on": {"press": [{"op": "knob", "gear": "muff", "part": "level", "value": 64}]},
                "edit_knobs": [{"gear": "muff", "part": "level"}, {"gear": "muff", "part": "tone"}]},
               {"kind": "switch", "index": 2, "on": {"press": [{"op": "toggle", "gear": "daw", "part": "rec"}]},
                "light": {"when": {"on": "daw", "part": "rec"}, "color": 1}},
               {"kind": "expression", "index": 1, "on": {"change": [{"op": "knob", "gear": "amp", "part": "vol", "value": {"input": "position"}}]}},
               {"kind": "encoder", "turn": "brightness"},
               {"kind": "pad", "gear": "lab", "part": "p1", "same_as": {"kind": "switch", "index": 1}},
               {"kind": "pad", "gear": "lab", "part": "p2", "same_as": {"kind": "switch", "index": 2}},
               {"kind": "dial", "gear": "lab", "part": "k8", "same_as": {"kind": "expression", "index": 1}},
               {"kind": "encoder", "gear": "lab", "part": "enc", "same_as": {"kind": "encoder"}},
               {"kind": "pad", "gear": "lab", "part": "p3", "label": "PLAY", "on": {"press": [{"op": "toggle", "gear": "daw", "part": "play"}]},
                "light": {"when": {"on": "daw", "part": "play"}, "color": 4}},
               {"kind": "switch", "index": 5, "same_as": {"kind": "pad", "gear": "lab", "part": "p3"}}]}"""

suite "a MiniLab 3's controls the same as the pedal's, and a footswitch a pad's (CONTROLLERS.md, FIRMWARE-CHANGES 85, 86)":
  proc same_booted(): IoApp =
    live_reset()
    let up = upload(sj(SAME_DOC))
    var c = default_config()
    do_assert load_config_blob(up.config, c)
    var h = Hal.init(STD10)
    h.flash_save(config_blob(c))
    discard h.rules_save(up.program)
    result = boot()
  proc lab(app: var IoApp, m: MidiMsg) =
    app.hal.midi_in_queue.add HalMidiIn(msg: m, port: PORT_USB)

  test "a pad the same as a standard footswitch plays it, and shows its LED":
    var app = same_booted()
    discard app.drained()
    check not app.engine.config.switches[1].advanced and app.rules_on
    app.lab(note_on(10, 37, 100))
    discard app.pass()
    discard app.pass()
    app.lab(note_off(10, 37))
    for k in 0 ..< 3: discard app.pass()
    let out1 = app.midi_of()
    check @[0xB3'u8, 30, 127] in out1                        # the pedal's switch 2: the DAW's rec on
    for k in 0 ..< 3: discard app.pass()
    check minilab_color(1, minilab_rgb(pack_look(0xFF2B2B, 100))) in out1 & app.midi_of()   # its LED, lit
    app.tap(1)                                               # the footswitch itself: off again
    for k in 0 ..< 3: discard app.pass()
    let out2 = app.midi_of()
    check @[0xB3'u8, 30, 0] in out2
    check minilab_color(1, minilab_rgb(pack_look(0xFF2B2B, 10))) in out2              # off, as the LED

  test "a pad the same as a footswitch that edits knobs: held, it opens them; the pedal's roles then":
    var app = same_booted()
    discard app.drained()
    app.lab(note_on(10, 36, 100))
    for k in 0 ..< 120: discard app.pass(25)                 # 3 s: past the hold
    check app.rules.knob_editing
    app.lab(note_off(10, 36))
    for k in 0 ..< 3: discard app.pass()
    check app.rules.knob_editing                             # (its release is the editing's)
    app.lab(note_on(10, 36, 100))                            # tapped again: the held switch, done
    discard app.pass()
    discard app.pass()
    app.lab(note_off(10, 36))
    for k in 0 ..< 3: discard app.pass()
    check not app.rules.knob_editing

  test "a knob the same as the jack moves what it turns; the encoder the same as the pedal's sets the brightness":
    var app = same_booted()
    discard app.drained()
    for k in 0 ..< 20: discard app.pass(100)                 # (its init's popup gone)
    discard app.midi_of()
    app.lab(cc(1, 117, 60))                                  # where it is
    discard app.pass()
    for v in [65'u8, 70, 75, 80]:
      app.lab(cc(1, 117, v))
      for k in 0 ..< 2: discard app.pass()
    let out1 = app.midi_of()
    check out1.any_it(it.len == 3 and it[0] == 0xB2 and it[1] == 7 and it[2] == 20)     # the jack's volume, at 20
    check minilab_popup(PK_KNOB, 20, "Volume", "20") in out1
    app.hal.adc[0] = 100                                 # the jack itself moved: it wins
    for k in 0 ..< 3: discard app.pass()
    check app.midi_of().any_it(it.len == 3 and it[0] == 0xB2 and it[1] == 7 and it[2] == 100)
    var ui = UiApp.init(STD10, app.engine.config)
    for k in 0 ..< 3: app.both_cores(ui)
    let was = ui.view.config.system.brightness
    app.lab(cc(1, 28, 65))
    for k in 0 ..< 3: app.both_cores(ui)
    check ui.view.config.system.brightness == min(100, was + 5)
    app.lab(cc(1, 28, 62))
    for k in 0 ..< 3: app.both_cores(ui)
    check ui.view.config.system.brightness == min(100, was + 5) - 5   # (62: one click left)
    app.lab(cc(1, 118, 127))                                 # its push held: the pedal's setup
    for k in 0 ..< 60: app.both_cores(ui)
    app.lab(cc(1, 118, 0))
    for k in 0 ..< 3: app.both_cores(ui)
    check ui.ui.screen == SC_SETUP

  test "a footswitch the same as a pad: pressed, the pad's steps; its label the pad's; the pad itself too":
    var app = same_booted()
    discard app.drained()
    check app.engine.config.switches[4].advanced
    check app.rules.switch_label(4) == "PLAY"
    app.tap(4)
    for k in 0 ..< 3: discard app.pass()
    check @[0xB3'u8, 31, 127] in app.midi_of()
    app.lab(note_on(10, 38, 100))
    discard app.pass()
    app.lab(note_off(10, 38))
    for k in 0 ..< 3: discard app.pass()
    check @[0xB3'u8, 31, 0] in app.midi_of()

suite "the Controllers port: the controllers' traffic apart (CONTROLLERS.md, \"Where it goes\")":
  const INQUIRY = @[0xF0'u8, 0x7E, 0x7F, 0x06, 0x01, 0xF7]
  const PAD_OFF = @[0x90'u8, 36, 4]
  const LIT = @[0x96'u8, 36, 4]
  proc booted(doc: string, thru = false): IoApp =
    live_reset()
    let up = upload(sj(doc))
    var c = default_config()
    do_assert load_config_blob(up.config, c)
    c.system.thru_usb = thru
    var h = Hal.init(STD10)
    h.flash_save(config_blob(c))
    discard h.rules_save(up.program)
    result = boot()
  proc ports_of(app: IoApp, m: seq[uint8]): set[MidiPort] =
    for s in app.hal.sent:
      if s.bytes == m: result.incl s.port
  proc heard(app: var IoApp, m: MidiMsg, port: MidiPort) =
    app.hal.midi_in_queue.add HalMidiIn(msg: m, port: port)
    discard app.pass()

  test "a pad's lights, the Device Inquiry: the Controllers port (and DIN), never the main one; what the pad plays: the main one":
    var app = booted(PADS_DOC)
    discard app.drained()
    for k in 0 ..< 12: discard app.pass(250)
    check app.ports_of(PAD_OFF) == {PORT_CTL, PORT_AIR}          # (the rig's state, then the refresh)
    check app.ports_of(INQUIRY) == {PORT_CTL}
    app.hal.sent.set_len(0)
    app.heard(note_on(10, 36, 100), PORT_CTL)                     # pressed, heard on the Controllers port
    check app.ports_of(@[0xB0'u8, 20, 127]) == {PORT_USB, PORT_AIR}
    check app.ports_of(LIT) == {PORT_CTL, PORT_AIR}
    app.heard(note_off(10, 36), PORT_CTL)
    app.heard(note_on(10, 36, 100), PORT_USB)                     # ...and on the main one, the same
    check app.ports_of(@[0xB0'u8, 20, 0]) == {PORT_USB, PORT_AIR}

  test "a controller's answer on the Controllers port counts; USB thru echoes the main port's MIDI only":
    var app = booted(PADS_DOC, thru = true)
    discard app.drained()
    discard app.pass(100)
    app.hal.sysex_in_queue.add HalSysex(bytes: @[0xF0'u8, 0x7E, 0x00, 0x06, 0x02, 0x47, 0x55, 0x00, 0x19, 0x00,
                                                1, 0, 0, 0, 0xF7], port: PORT_CTL)
    discard app.pass()
    check app.pads_state == 2
    app.hal.sent.set_len(0)
    app.heard(cc(3, 7, 64), PORT_USB)
    app.heard(cc(3, 7, 65), PORT_CTL)
    app.hal.midi_in_queue.add HalMidiIn(realtime: 0xFA, port: PORT_CTL)
    discard app.pass()
    check app.ports_of(@[0xB2'u8, 7, 64]) == {PORT_USB}
    check app.ports_of(@[0xB2'u8, 7, 65]) == {}
    check app.ports_of(@[0xFA'u8]) == {}

  test "a MiniLab's SysEx: the Controllers port":
    var app = booted(LAB_DOC)
    discard app.drained()
    check app.ports_of(minilab_init()) == {PORT_CTL}
    check app.ports_of(minilab_color(0, minilab_rgb(pack_look(0xFF2B2B, 10)))) == {PORT_CTL}

  test "CONTROLLERS: each controller's dialect and name, on whichever port asked; nothing else of ours answered on the Controllers port":
    proc asked(app: var IoApp, port: MidiPort, frame: seq[uint8]): seq[tuple[bytes: seq[uint8], port: MidiPort]] =
      app.hal.sent.set_len(0)
      app.hal.sysex_in_queue.add HalSysex(bytes: frame, port: port)
      discard app.pass()
      for s in app.hal.sent:
        var f: Frame
        if decode(s.bytes, f) and f.cmd != CMD_EVENT: result.add s
    var app = booted(LAB_DOC)
    discard app.drained()
    let want = @[1'u8, 1, 9] & @"MiniLab 3".map_it(uint8(ord(it)))
    for port in [PORT_USB, PORT_CTL]:
      let got = app.asked(port, connect_frame(CMD_CONTROLLERS, sq = 5))
      check got.len == 1 and got[0].port == port
      var f: Frame
      check decode(got[0].bytes, f) and f.cmd == CMD_CONTROLLER_LIST and f.seq == 5 and f.body == want
    check app.asked(PORT_CTL, connect_frame(CMD_HELLO)).len == 0
    check app.asked(PORT_USB, connect_frame(CMD_HELLO)).len == 1
    var pads = booted(PADS_DOC)
    discard pads.drained()
    var f: Frame
    let got = pads.asked(PORT_CTL, connect_frame(CMD_CONTROLLERS))
    check got.len == 1 and decode(got[0].bytes, f) and f.body == @[1'u8, 0, 8] & @"MPK pads".map_it(uint8(ord(it)))
    live_reset()
    flashed()
    var plain = boot()
    discard plain.drained()
    let none = plain.asked(PORT_CTL, connect_frame(CMD_CONTROLLERS))
    check none.len == 1 and decode(none[0].bytes, f) and f.body == @[0'u8]
