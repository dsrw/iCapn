## Expression pedals (FIRMWARE-CHANGES 114): calibration on the ADC's counts (`jack_input.nim`),
## set from the pedal's menus (Calibrate) and over SysEx (CALIBRATE, SETTINGS 11..), kept
## with the pedal; the rig's controls reading the position through it. Included by
## test_all.nim (after test_connect, test_rig_store and test_standard, whose helpers it uses).

import ../src/icaptain/jack_input
from ../src/icaptain/rules/v1 import nil

proc counts(app: var IoApp, j, raw: int) =
  ## Jack j reads `raw` (the ADC's counts): a pass.
  app.hal.adc_counts[j] = raw
  discard app.pass()

proc continuous_rig(lo = 0, hi = JACK_FULL): Config =
  ## The factory rig, expression pedal 1 sending CC 11 on channel 1, heel 0 to toe 127.
  result = clovis_comet()
  result.expression[0] = default_expression(11, EXP_CONTINUOUS)
  result.expression[0].cal_min = lo
  result.expression[0].cal_max = hi

proc cal_body(j, lo, hi: int): seq[uint8] =
  result.add uint8(CAL_SETTINGS + 2 * j); result.put_num(uint32(lo), 2)
  result.add uint8(CAL_SETTINGS + 2 * j + 1); result.put_num(uint32(hi), 2)

suite "expression pedals: calibration":
  test "on the ADC's counts: a pedal that reads part of the range reaches every position":
    var e = default_expression(11, EXP_CONTINUOUS)
    check e.full_range
    for p in 0 .. 127: check reading_position(raw_of_position(p)) == p and position_of(e, raw_of_position(p)) == p
    (e.cal_min, e.cal_max) = (400, 3600)         # heel at 10%, toe at 88%
    check not e.full_range
    check position_of(e, 0) == 0 and position_of(e, 400) == 0 and position_of(e, 3600) == 127
    check position_of(e, JACK_FULL) == 127 and position_of(e, 2000) == 64
    var seen: set[0 .. 127]
    for raw in 400 .. 3600: seen.incl position_of(e, raw)
    check seen.card == 128                       # (7 bits before calibration would skip some)
    check valid_calibration(400, 3600) and not valid_calibration(400, 400 + MIN_CAL_SPAN - 1)
    check not valid_calibration(-1, 3000) and not valid_calibration(100, JACK_FULL + 1)
    (e.cal_min, e.cal_max) = (3000, 100)         # nothing a pedal keeps: as the full range
    check position_of(e, 2000) == reading_position(2000)

  test "a standard pedal's knob, from the calibrated heel to the calibrated toe":
    var app = pedal_of(continuous_rig(600, 3500))
    app.counts(0, 2000)                          # (its first reading: where it is, not a move)
    discard app.sent
    app.counts(0, 600)
    check app.sent == @[cc(1, 11, 0)]
    app.counts(0, 3500)
    check app.sent == @[cc(1, 11, 127)]
    app.counts(0, 2050)
    check app.sent == @[cc(1, 11, 64)]

  test "an advanced pedal keeps its calibration through the blob, and an upload keeps the pedal's":
    var c = continuous_rig(700, 3300)
    c.expression[0].advanced = true
    var back = default_config()
    load_config_blob(config_blob(c), back)
    check back.expression[0].advanced and (back.expression[0].cal_min, back.expression[0].cal_max) == (700, 3300)
    c.expression[0].cal_max = 710                # not one a pedal keeps: the full range
    load_config_blob(config_blob(c), back)
    check back.expression[0].full_range
    check rig_fingerprint(continuous_rig(700, 3300)) == rig_fingerprint(continuous_rig())   # not the rig's

  test "SysEx: SETTINGS 11.. read and write each jack's; CALIBRATE streams its readings":
    discard app_rules_reset()
    var app = booted(STD10, continuous_rig())
    let jacks = app.engine.config.expression.len
    var f = app.send(connect_frame(CMD_SETTINGS_READ)).reply_of
    check f.cmd == CMD_SETTINGS and f.body.len == (10 + 2 * jacks) * 3
    check int(f.body[30]) == CAL_SETTINGS and get_num(f.body, 31, 2) == 0 and get_num(f.body, 34, 2) == JACK_FULL
    let fp = app.rig_fp
    var a = app.send(connect_frame(CMD_SETTINGS_WRITE, cal_body(0, 500, 3400))).reply_of
    check a.cmd == CMD_ACK and get_num(a.body, 1, 5) == 2
    check (app.engine.config.expression[0].cal_min, app.engine.config.expression[0].cal_max) == (500, 3400)
    check app.rig_fp == fp and not app.engine.config.system.rig_edited
    var c: Config
    check take_uploaded_config(c) and c.expression[0].cal_min == 500     # core1 has it
    f = app.send(connect_frame(CMD_SETTINGS_READ)).reply_of
    check get_num(f.body, 31, 2) == 500 and get_num(f.body, 34, 2) == 3400
    # Too narrow: refused, all of it.
    var bad: seq[uint8]
    bad.add uint8(ord(PS_BRIGHTNESS)); bad.put_num(20, 2)
    bad.add cal_body(0, 1000, 1000 + MIN_CAL_SPAN - 1)
    a = app.send(connect_frame(CMD_SETTINGS_WRITE, bad)).reply_of
    check a.cmd == CMD_NAK and a.body[0] == uint8(ord(SE_INVALID)) and get_num(a.body, 1, 5) == uint32(CAL_SETTINGS)
    check app.engine.config.expression[0].cal_min == 500 and app.engine.config.system.brightness != 20
    check app.send(connect_frame(CMD_SETTINGS_WRITE, cal_body(jacks, 0, JACK_FULL))).reply_of.cmd == CMD_NAK
    app.later(3000)
    discard app.tick()
    var saved = default_config()
    load_config_blob(app.hal.flash_load(), saved)
    check saved.expression[0].cal_min == 500 and saved.expression[0].cal_max == 3400   # kept
    # CALIBRATE: the jack's reading, lowest and highest, in the stream while on.
    discard app.send(connect_frame(CMD_SUBSCRIBE, @[1'u8, 0, 0]))
    discard app.pass()
    app.hal.adc_counts[0] = 2000
    check app.send(connect_frame(CMD_CALIBRATE, @[0'u8, 1])).reply_of.cmd == CMD_ACK
    var ev = app.pass()
    var cal = ev.filter_it(it.kind == EV_CAL)
    check cal.len == 1 and cal[0].index == 0 and (cal[0].value, cal[0].lo, cal[0].hi) == (2000, 2000, 2000)
    app.hal.adc_counts[0] = 300
    discard app.pass()
    app.hal.adc_counts[0] = 3900
    discard app.pass()
    app.hal.adc_counts[0] = 2003                 # back in the middle...
    ev = app.pass()
    app.hal.adc_counts[0] = 2005                 # ...where a few counts' noise isn't news
    ev = app.pass()
    check ev.filter_it(it.kind == EV_CAL).len == 0
    app.hal.adc_counts[0] = 1500
    cal = app.pass().filter_it(it.kind == EV_CAL)
    check cal.len == 1 and (cal[0].value, cal[0].lo, cal[0].hi) == (1500, 300, 3900)
    check app.send(connect_frame(CMD_CALIBRATE, @[0'u8, 0])).reply_of.cmd == CMD_ACK
    app.hal.adc_counts[0] = 100
    check app.pass().filter_it(it.kind == EV_CAL).len == 0
    check app.engine.config.expression[0].cal_min == 500     # (CALIBRATE keeps nothing: SETTINGS does)
    check app.send(connect_frame(CMD_CALIBRATE, @[uint8(jacks), 1])).reply_of.cmd == CMD_NAK
    discard app.send(connect_frame(CMD_SUBSCRIBE, @[0'u8, 0, 0]))

  test "the menus: Calibrate, rocked heel to toe, then Save; Reset to full range":
    var app = fresh_app()
    app.engine.config = continuous_rig()
    app.restandard()
    var ui = UiApp.init(STD10, app.engine.config)
    block:                       # what earlier tests left between the cores
      var ev: InputEvent
      while take_input(ev): discard
      var e: LogEntry
      while take_log(e): discard
      var c: Config
      discard take_uploaded_config(c)
    app.both_cores(ui)
    proc pick(ui: var UiApp, act: ItemAct) =
      ui.ui.sel = ui.ui.item_row(ui.view.config, act)
      ui.ui.click(ui.view.config)
    ui.ui.stack = @[NavEntry(screen: SC_MAIN), NavEntry(screen: SC_SETUP)]
    ui.ui.open_exp_editor(0)
    check ui.ui.item_row(ui.view.config, AC_EX_CALIBRATE) >= 0
    app.hal.adc_counts[0] = 2100
    ui.pick(AC_EX_CALIBRATE)
    check ui.ui.screen == SC_CALIBRATE and ui.ui.item_row(ui.view.config, AC_CAL_SAVE) < 0   # not rocked yet
    check ui.ui.item_row(ui.view.config, AC_CAL_RESET) < 0                                     # (full range already)
    check ui.ui.items(ui.view.config)[ui.ui.sel].act == AC_CAL_CANCEL
    for raw in [2100, 2100, 450, 450, 3700, 3700, 2000, 2000]:
      app.hal.adc_counts[0] = raw
      app.both_cores(ui)
    check (ui.ui.cal_now, ui.ui.cal_lo, ui.ui.cal_hi) == (2000, 450, 3700)
    let its = ui.ui.items(ui.view.config)
    check its[0].label == "Rock it heel to toe" and its[1].value == "48%" and its[2].value == "10% to 90%"
    ui.pick(AC_CAL_SAVE)
    check ui.ui.screen == SC_EDIT
    app.both_cores(ui); app.both_cores(ui)
    check (app.engine.config.expression[0].cal_min, app.engine.config.expression[0].cal_max) == (450, 3700)
    check not app.engine.config.system.rig_edited          # (the pedal's own, not the rig)
    # Again, then Cancel: nothing changes; Reset to full range.
    ui.pick(AC_EX_CALIBRATE)
    for raw in [1000, 1000, 3000, 3000]:
      app.hal.adc_counts[0] = raw
      app.both_cores(ui)
    ui.pick(AC_CAL_CANCEL)
    app.both_cores(ui); app.both_cores(ui)
    check app.engine.config.expression[0].cal_min == 450
    ui.pick(AC_EX_CALIBRATE)
    ui.pick(AC_CAL_RESET)
    app.both_cores(ui); app.both_cores(ui)
    check app.engine.config.expression[0].full_range

proc wah_doc(curve: string, two_knobs = false): std_json.JsonNode =
  ## A rig whose expression pedal 1 turns the wah's position (CC 11), with `curve` ("": none
  ## written); two_knobs: a volume too (CC 7), so the program runs it.
  result = std_json.parse_json("""{"icapn": 1, "name": "Wah",
    "gear": {"wah": {"name": "Wah", "channel": 1, "knobs": [{"id": "pos", "cc": 11}, {"id": "vol", "cc": 7}]}},
    "controls": [{"kind": "expression", "index": 1,
                  "on": {"change": [{"op": "knob", "gear": "wah", "part": "pos", "value": {"input": "position"}}]}}]}""")
  let c = std_json.`[]`(std_json.`[]`(result, "controls"), 0)
  if curve != "": std_json.`[]=`(c, "curve", std_json.`%`(curve))
  if two_knobs:
    std_json.add(std_json.`[]`(std_json.`[]`(c, "on"), "change"), std_json.parse_json(
      """{"op": "knob", "gear": "wah", "part": "vol", "value": {"input": "position"}}"""))

proc loaded(up: Upload): IoApp =
  ## A pedal with an upload on it, its jack at the heel.
  discard app_rules_reset()
  result = booted(STD10, default_config())
  if up.program.len > 0: discard result.send_all(host_frames(TARGET_RULES, up.program))
  discard result.send_all(host_frames(TARGET_CONFIG, up.config.to_bytes))
  result.hal.adc_counts[0] = 0
  for _ in 0 ..< 3: discard result.pass()
  discard result.sent

suite "expression pedals: curves":
  test "linear, logarithmic, exponential: from heel to toe, rising; half way: a half, three quarters, a quarter":
    for c in ExpressionCurve:
      check curved(c, 0) == 0 and curved(c, JACK_FULL) == JACK_FULL
      var last = -1
      for f in 0 .. JACK_FULL:
        let v = curved(c, f)
        check v >= last
        last = v
      check parse_curve(curve_word(c)) == c
    check curved(CURVE_LINEAR, 2048) == 2048
    check curved(CURVE_LOGARITHMIC, 2048) == 3072 and curved(CURVE_EXPONENTIAL, 2048) == 1024
    check parse_curve("sideways") == CURVE_LINEAR
    var e = default_expression(11, EXP_CONTINUOUS)
    e.curve = CURVE_LOGARITHMIC
    check position_of(e, 2048) == 95 and position_of(e, 0) == 0 and position_of(e, JACK_FULL) == 127
    e.curve = CURVE_EXPONENTIAL
    check position_of(e, 2048) == 32
    (e.cal_min, e.cal_max) = (1000, 3000)        # after the calibration: half way between heel and toe
    check position_of(e, 2000) == 32
    e.mode = EXP_TOGGLE                          # (a pedal used as a switch: none)
    check position_of(e, 2000) == 64

  test "a standard pedal's knob through its curve, then its heel and toe values":
    var cfg = continuous_rig()
    cfg.expression[0].curve = CURVE_LOGARITHMIC
    var app = pedal_of(cfg)
    app.counts(0, 1000)
    discard app.sent
    app.counts(0, 2048)
    check app.sent == @[cc(1, 11, 95)]
    cfg.expression[0].curve = CURVE_EXPONENTIAL
    (cfg.expression[0].min, cfg.expression[0].max) = (127, 0)   # reversed: heel sends 127
    app = pedal_of(cfg)
    app.counts(0, 1000)
    discard app.sent
    app.counts(0, 2048)
    check app.sent == @[cc(1, 11, 95)]          # (127 - 32)
    app.counts(0, 0)
    check app.sent == @[cc(1, 11, 127)]

  test "the rig's: the document's curve on the record, in the blob, back from the pedal; the program's reads it":
    let up = upload(wah_doc("logarithmic"))
    check up.error == "" and up.advanced.len == 0      # the pedal's own record
    var c = default_config()
    load_config_blob(up.config, c)
    check c.expression[0].curve == CURVE_LOGARITHMIC and not c.expression[0].advanced
    check "\"curve\":\"logarithmic\"" in controls_to_json(c)
    let back = document.merge(controls_to_json(c), nil, std_json.parse_json(system_to_json(c.system))).doc
    var ct: std_json.JsonNode
    for x in std_json.items(std_json.`[]`(back, "controls")):
      if std_json.get_str(std_json.`{}`(x, "kind")) == "expression" and std_json.get_int(std_json.`{}`(x, "index")) == 1: ct = x
    check std_json.get_str(std_json.`{}`(ct, "curve")) == "logarithmic" and std_json.`{}`(ct, "pedal") == nil
    check rig_fingerprint(c) != rig_fingerprint(block:
      var l = c
      l.expression[0].curve = CURVE_LINEAR
      l)                                               # (the rig's, unlike the calibration)
    check upload(wah_doc("")).config != up.config
    check upload(wah_doc("sideways")).error != ""
    var app = loaded(up)
    app.counts(0, 2048)
    check app.sent == @[cc(1, 11, 95)]
    # Two knobs: the program's; its placeholder record has the curve, and the program reads it so.
    let adv = upload(wah_doc("exponential", two_knobs = true))
    check adv.error == "" and adv.program.len > 0
    load_config_blob(adv.config, c)
    check c.expression[0].advanced and c.expression[0].curve == CURVE_EXPONENTIAL
    app = loaded(adv)
    app.counts(0, 2048)
    check app.sent == @[cc(1, 11, 32), cc(1, 7, 32)]
    let all_prog = upload(wah_doc("logarithmic"), all_program = true)
    app = loaded(all_prog)
    app.counts(0, 2048)
    check app.sent == @[cc(1, 11, 95)]               # the same as its record

  test "the menus: Curve, beside Heel and Toe, the rig's (edited), back in the document":
    var app = fresh_app()
    app.engine.config = continuous_rig()
    app.restandard()
    var ui = UiApp.init(STD10, app.engine.config)
    block:                       # what earlier tests left between the cores
      var ev: InputEvent
      while take_input(ev): discard
      var e: LogEntry
      while take_log(e): discard
      var c: Config
      discard take_uploaded_config(c)
    app.both_cores(ui)
    ui.ui.stack = @[NavEntry(screen: SC_MAIN), NavEntry(screen: SC_SETUP)]
    ui.ui.open_exp_editor(0)
    let row = ui.ui.item_row(ui.view.config, AC_EX_CURVE)
    check row == ui.ui.item_row(ui.view.config, AC_EX_TOE) + 1
    check ui.ui.items(ui.view.config)[row].label == "Curve" and ui.ui.items(ui.view.config)[row].value == "linear"
    ui.ui.sel = row
    ui.ui.click(ui.view.config)                      # (value edit)
    ui.ui.rotate(ui.view.config, 1)
    ui.ui.click(ui.view.config)
    check ui.ui.items(ui.view.config)[row].value == "logarithmic"
    app.both_cores(ui); app.both_cores(ui)
    check app.engine.config.expression[0].curve == CURVE_LOGARITHMIC and app.engine.config.system.rig_edited
    var c2 = app.engine.config
    c2.expression[0].mode = EXP_TOGGLE
    check ui.ui.item_row(c2, AC_EX_CURVE) < 0 and ui.ui.item_row(c2, AC_EX_CC) >= 0   # (a switch: no curve)
    let back = document.merge(controls_to_json(app.engine.config), nil,
                              std_json.parse_json(system_to_json(app.engine.config.system))).doc
    check "\"curve\":\"logarithmic\"" in std_json.`$`(back)

suite "a Sweep step":
  test "a footswitch sweeps the wah up and back over the pedal; moving the expression pedal stops it":
    let doc = wah_doc("")
    std_json.add(std_json.`[]`(doc, "controls"), std_json.parse_json("""{"kind": "switch", "index": 1, "label": "SWP",
      "on": {"press": [{"op": "sweep", "gear": "wah", "part": "pos", "to": 127, "ms": 200, "back": true}]}}"""))
    let up = upload(doc)
    check up.error == ""
    var app = loaded(up)
    app.counts(0, 0)
    for _ in 0 ..< 5: discard app.pass(5)
    discard app.sent
    app.hal.sw_down[0] = true
    discard app.pass(5)
    app.hal.sw_down[0] = false
    var got: seq[int]
    var at: seq[int]
    for k in 0 ..< 100:                          # 500 ms, a pass every 5
      discard app.pass(5)
      for m in app.sent:
        if m.data1 == 11: got.add int(m.data2); at.add k
    check got.len >= 30 and got.max == 127 and got[^1] == 0      # up, then back to where it was
    var ups = 0
    for k in 1 ..< got.len:
      check got[k] != got[k - 1]                                  # sent only as it changes
      check at[k] - at[k - 1] >= 2                                # every 10 ms at most
      if got[k] > got[k - 1]: inc ups
    check ups == got.find(127)                                    # rising to the top, then falling
    # Again; the pedal moves part way through: it stops, and the pedal has the knob.
    app.hal.sw_down[0] = true
    discard app.pass(5)
    app.hal.sw_down[0] = false
    for _ in 0 ..< 10: discard app.pass(5)
    check app.sent.len > 0
    app.counts(0, 2048)                          # (a pass of 25 ms: the sweep's two last ticks, then the pedal)
    let moved = app.sent
    check moved.len >= 1 and moved[^1] == cc(1, 11, 64)
    for _ in 0 ..< 60: discard app.pass(5)
    check app.sent.len == 0

  test "what a Sweep step must say: a gear's knob, `to`, 1 to 30000 ms, `back` true or false":
    proc with_step(step: string): std_json.JsonNode =
      result = wah_doc("")
      std_json.`[]=`(std_json.`[]`(result, "gear"), "pedal", std_json.parse_json("""{"knobs": [{"id": "n", "name": "N"}]}"""))
      std_json.add(std_json.`[]`(result, "controls"), std_json.parse_json("""{"kind": "switch", "index": 1,
        "on": {"press": [""" & step & """]}}"""))
    check upload(with_step("""{"op": "sweep", "gear": "wah", "part": "pos", "to": 0, "ms": 30000}""")).error == ""
    proc refused(doc: std_json.JsonNode): bool =
      ## The lowering refuses it (an upload of the editor's leaves out a step it can't run).
      try: discard v1.lower(doc)
      except CatchableError: return true
    for bad in ["""{"op": "sweep", "gear": "wah", "part": "pos", "to": 0, "ms": 0}""",
                """{"op": "sweep", "gear": "wah", "part": "pos", "to": 0, "ms": 30001}""",
                """{"op": "sweep", "gear": "wah", "part": "pos", "ms": 100}""",
                """{"op": "sweep", "gear": "wah", "part": "pos", "to": 0, "ms": 100, "back": 1}""",
                """{"op": "sweep", "gear": "wah", "part": "pos", "to": 0, "ms": 100, "speed": 2}""",
                """{"op": "sweep", "gear": "pedal", "part": "n", "to": 0, "ms": 100}"""]:
      check with_step(bad).refused
