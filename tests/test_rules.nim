## The compiled rules runtime against the DSL evals.
##
## Every spec in dsl/engine/evals is compiled (`rules/compiler`), verified,
## and run step by step through `rules/runtime`; each step's expectations
## (MIDI sent, LEDs, state) must hold, and the reference engine
## (`dsl/engine/icapn_engine.nim`) run alongside must produce exactly the same
## MIDI, LEDs and state. So the pedal's runtime and the spec engine can't
## drift apart.
##
##   nim c -r --hints:off tests/test_rules.nim

import std/[json, os, strutils, algorithm, unittest, strformat, tables, sequtils]
import ../src/icaptain/rules/[compiler, runtime, gestures, player, document, v1, program, keys]
import ../src/icaptain/models/[midi, palette, config]
import ../src/icaptain/config_json
from ../src/icaptain/config_io import load_config_blob, config_blob_valid, config_blob
from ../src/icaptain/models/controls import SEND_TOGGLE
import ../dsl/engine/icapn_engine
from ../src/icaptain/pad import pad_code, is_pad_code, nearest_pad_index, pad_light, pad_message_of, PAD_BLINK

const EVAL_DIR = current_source_path().parent_dir / ".." / "dsl" / "engine" / "evals"
const V1_EVAL_DIR = current_source_path().parent_dir / ".." / "dsl" / "v1" / "evals"

proc midi_str(m: OutMsg): string =
  case m.kind
  of MK_CC: &"cc ch{m.channel} cc{m.number} {m.value}"
  of MK_PC:
    var s = &"pc ch{m.channel} prog{m.number}"
    if m.msb >= 0: s.add &" bank{m.msb}/{m.lsb}"
    s
  of MK_NOTE: &"note ch{m.channel} n{m.number} {m.value}"
  of MK_RT: (case m.number
              of 0xFA: "start"
              of 0xFB: "continue"
              else: "stop")
  of MK_NONE: "none"

proc refusal(doc: JsonNode): string =
  ## Why lowering refuses a document ("" when it doesn't).
  try: discard lower(doc)
  except LowerError as e: return e.msg

proc hex(c: int): string = look_text(c)   ## "RRGGBB", or "RRGGBB/NN" below full brightness

proc state_str(rt: Runtime, syms: Symbols, s: int): string =
  let v = rt.value(s)
  case syms.state_types[s]
  of ST_BOOL: (if v != 0: "true" else: "false")
  of ST_INT: $v
  of ST_ENUM: syms.enum_values[s][v]

proc json_str(j: JsonNode): string =
  case j.kind
  of JString: j.get_str
  of JInt: $j.get_int
  of JBool: (if j.get_bool: "true" else: "false")
  else: $j

proc ix(xs: seq[string], x: string): int =
  result = xs.find(x)
  do_assert result >= 0, "unknown id " & x

proc fire(rt: var Runtime, syms: Symbols, step: JsonNode) =
  if step.has_key("switch"):
    let c = syms.controls.ix(step["switch"].get_str)
    let ev = case step{"action"}.get_str("press")
      of "press": EV_PRESS
      of "release": EV_RELEASE
      of "hold": EV_HOLD
      else: EV_DOUBLETAP
    rt.switch_event(c, ev)
  elif step.has_key("encoder"):
    let c = syms.controls.find(step["encoder"].get_str)   # may be absent (param edit)
    let ev = case step{"action"}.get_str("rotate")
      of "rotate": EV_ROTATE
      of "click": EV_CLICK
      of "release": EV_ENC_RELEASE
      else: EV_ENC_HOLD
    rt.encoder_event(c, ev, step{"delta"}.get_int(0))
  elif step.has_key("expression"):
    let c = syms.controls.ix(step["expression"].get_str)
    let ev = case step{"action"}.get_str("change")
      of "change": EV_CHANGE
      of "press": EV_EXP_PRESS
      else: EV_EXP_RELEASE
    rt.expression_event(c, ev, step{"position"}.get_int(0))
  elif step.has_key("advance_ms"):
    rt.advance_to(rt.now_ms + step["advance_ms"].get_int)
  elif step.has_key("inbound"):
    let ib = step["inbound"]
    let ev = case ib["event"].get_str
      of "cc": IE_CC
      of "pc": IE_PC
      else: IE_NOTE
    rt.inbound(ev, ib{"channel"}.get_int(1), ib{"number"}.get_int(0), ib{"value"}.get_int(0))
  elif step.has_key("pedal"):
    # the pedal's own state: {"battery": %, "has_battery": bool, "power": bool, "tuner": bool,
    # "clock": bpm or false} (the tuner opened or closed by the pedal: the encoder, the menus,
    # an editor; a MIDI clock coming in at a tempo, or stopped)
    let pd = step["pedal"]
    if pd{"battery"} != nil: rt.battery = pd["battery"].get_int
    if pd{"has_battery"} != nil: rt.has_battery = pd["has_battery"].get_bool
    if pd{"power"} != nil: rt.power_changed(pd["power"].get_bool)
    if pd{"tuner"} != nil: rt.tuner_changed(pd["tuner"].get_bool)
    if pd{"clock"} != nil: rt.follow_tempo(pd["clock"].kind == JInt, pd["clock"].get_int(0))

proc fire_ref(e: Engine, step: JsonNode) =
  if step.has_key("switch"):
    e.switch_event(step["switch"].get_str, step{"action"}.get_str("press"))
  elif step.has_key("encoder"):
    e.encoder_event(step["encoder"].get_str, step{"action"}.get_str("rotate"), step{"delta"}.get_int(0))
  elif step.has_key("expression"):
    e.expression_event(step["expression"].get_str, step{"action"}.get_str("change"),
                      step{"position"}.get_int(-1))
  elif step.has_key("advance_ms"):
    e.advance(step["advance_ms"].get_int)
  elif step.has_key("inbound"):
    let ib = step["inbound"]
    e.inbound_event(ib["event"].get_str, ib{"channel"}.get_int(1), ib{"number"}.get_int(0),
                   ib{"value"}.get_int(0))
  elif step.has_key("pedal"):
    let pd = step["pedal"]
    if pd{"battery"} != nil: e.battery = pd["battery"].get_int
    if pd{"has_battery"} != nil: e.has_battery = pd["has_battery"].get_bool
    if pd{"power"} != nil: e.power_changed(pd["power"].get_bool)
    if pd{"tuner"} != nil: e.tuner_changed(pd["tuner"].get_bool)
    if pd{"clock"} != nil: e.follow_tempo(pd["clock"].kind == JInt, pd["clock"].get_int(0))

proc run_spec(path: string): seq[string] =
  ## Problems found (empty = pass).
  let spec = parse_file(path)
  var tree =
    if spec["tree"].kind == JString: parse_file(path.parent_dir / spec["tree"].get_str)
    else: spec["tree"]
  if tree{"icapn"} != nil: tree = lower(tree)   # a v1 document (dsl/SCHEMA-V1.md)
  let (bytes, syms) = compile(tree)
  var buf = bytes
  let prog = Program.init(cast[ptr UncheckedArray[uint8]](buf[0].addr), buf.len)
  let bad = prog.verify
  if bad != "": return @["verify: " & bad]
  var rt = Runtime.init(prog)
  let reference = new_engine(tree)
  rt.power_on()                     # the start steps: what they send is the first step's
  reference.power_on()
  for i, step in spec["steps"].elems:
    let label = step{"comment"}.get_str("step " & $i)
    rt.fire(syms, step)
    reference.fire_ref(step)
    var got: seq[string]
    for m in rt.sent: got.add m.midi_str
    rt.sent.set_len(0)
    var ref_got = reference.take_midi()
    got.sort(); ref_got.sort()
    if got != ref_got:
      result.add &"{label}: runtime sent {got}, reference sent {ref_got}"
    if step.has_key("expect_midi"):
      var want: seq[string]
      for m in step["expect_midi"]: want.add m.get_str
      want.sort()
      if got != want: result.add &"{label}: sent {got}, want {want}"
    # Every control's LED and every state must match the reference, not just
    # the ones the spec checks.
    for c, id in syms.controls:
      let mine = rt.led(c)
      let theirs = reference.led(id)
      if mine.color.hex != theirs.color.to_upper_ascii and not (mine.color == 0 and theirs.color == ""):
        result.add &"{label}: {id} color {mine.color.hex} vs reference {theirs.color}"
      if mine.label != theirs.label:
        result.add &"{label}: {id} label '{mine.label}' vs reference '{theirs.label}'"
      let their_blink = if theirs.tempo: BLINK_TEMPO else: ord(theirs.blink)
      if mine.blink != their_blink:
        result.add &"{label}: {id} blink {mine.blink} vs reference {their_blink}"
    for s, id in syms.states:
      let theirs = val_str(reference.state[id])
      if rt.state_str(syms, s) != theirs:
        result.add &"{label}: state {id} = {rt.state_str(syms, s)}, reference {theirs}"
    if step.has_key("check_led"):
      for id, want in step["check_led"].pairs:
        let l = rt.led(syms.controls.ix(id))
        if want.has_key("color") and l.color.hex != want["color"].get_str.to_upper_ascii:
          result.add &"{label}: {id} color {l.color.hex}, want {want[\"color\"].getStr}"
        if want.has_key("label") and l.label != want["label"].get_str:
          result.add &"{label}: {id} label '{l.label}', want '{want[\"label\"].getStr}'"
        let want_blink = if want{"blink"} == %"tempo": BLINK_TEMPO else: ord(want{"blink"}.get_bool)
        if want.has_key("blink") and l.blink != want_blink:
          result.add &"{label}: {id} blink {l.blink}, want {want[\"blink\"]}"
    if rt.brightness != reference.brightness:
      result.add &"{label}: brightness {rt.brightness}, reference {reference.brightness}"
    if rt.tuner != reference.tuner:
      result.add &"{label}: tuner {rt.tuner}, reference {reference.tuner}"
    if rt.tempo != reference.tempo:
      result.add &"{label}: tempo {rt.tempo}, reference {reference.tempo}"
    if step{"check_pedal"}{"tempo"} != nil and rt.tempo != step["check_pedal"]["tempo"].get_int:
      result.add &"{label}: tempo {rt.tempo}, want {step[\"check_pedal\"][\"tempo\"].getInt}"
    if step{"check_pedal"}{"tuner"} != nil and rt.tuner != step["check_pedal"]["tuner"].get_bool:
      result.add &"{label}: tuner {rt.tuner}, want {step[\"check_pedal\"][\"tuner\"].getBool}"
    if step{"check_pedal"}{"brightness"} != nil and rt.brightness != step["check_pedal"]["brightness"].get_int:
      result.add &"{label}: brightness {rt.brightness}, want {step[\"check_pedal\"][\"brightness\"].getInt}"
    if step.has_key("check_state"):
      for id, want in step["check_state"].pairs:
        let s = syms.states.ix(id)
        if rt.state_str(syms, s) != want.json_str:
          result.add &"{label}: state {id} = {rt.state_str(syms, s)}, want {want.json_str}"
  if rt.faults > 0: result.add &"{rt.faults} stack faults"

suite "rules runtime vs the DSL evals":
  for path in walk_files(EVAL_DIR / "*.json"):
    test path.extract_filename:
      let problems = run_spec(path)
      for p in problems: echo "    ", p
      check problems.len == 0

suite "v1 documents, lowered, vs the reference engine":
  for path in walk_files(V1_EVAL_DIR / "*.json"):
    if path.ends_with(".doc.json"): continue
    test path.extract_filename:
      let problems = run_spec(path)
      for p in problems: echo "    ", p
      check problems.len == 0

suite "every document splits":
  test "each example and eval document goes through split (what an upload is)":
    for path in to_seq(walk_files(V1_EVAL_DIR / "*.doc.json")) & to_seq(walk_files(V1_EVAL_DIR / ".." / ".." / "examples" / "*.json")):
      let base = default_config()
      try: discard split(parse_file(path), parse_json(controls_to_json(base)))
      except CatchableError as e:
        echo "    ", path.extract_filename, ": ", e.msg
        check false

suite "program verification":
  test "every eval tree verifies; corrupting it is caught":
    let tree = parse_file(EVAL_DIR / ".." / "trees" / "demo-pedal.json")
    var (bytes, _) = compile(tree)
    let prog = Program.init(cast[ptr UncheckedArray[uint8]](bytes[0].addr), bytes.len)
    check prog.verify == ""
    # A backward jump would loop: plant one and verify must refuse it.
    let code_off = prog.hdr(H_CODE_OFF)
    var found = false
    for pc in 0 ..< prog.hdr(H_CODE_LEN):
      if prog.code(pc) == ord(OP_JMP):
        let at = 2 * (code_off + pc + 1)
        bytes[at] = 0; bytes[at + 1] = 0
        found = true
        break
    check found
    check prog.verify != ""

  test "unknown references are compile errors":
    let bad = %*{"icapn_dsl": "0.2", "device": {"name": "x"},
                 "controls": [{"id": "a", "kind": "switch", "index": 1,
                               "on": {"press": [{"op": "toggle", "target": "nope"}]}}]}
    expect CompileError:
      discard compile(bad)

proc names(evs: seq[GestureEvent]): seq[string] =
  for e in evs: result.add $e.gesture & " " & $e.switch

suite "gestures":
  test "plain switch: press and release at once, hold after hold_ms":
    var g = Gestures.init(2, hold_ms = 1000)
    var evs: seq[GestureEvent]
    g.edge(0, true, 0, evs)
    check evs.names == @["G_PRESS 0"]
    g.tick(999, evs)
    check evs.len == 1
    g.tick(1000, evs)
    check evs.names == @["G_PRESS 0", "G_HOLD 0"]
    g.tick(5000, evs)                       # hold fires once
    g.edge(0, false, 5001, evs)
    check evs.names == @["G_PRESS 0", "G_HOLD 0", "G_RELEASE 0"]

  test "double-tap switch: press waits out the window":
    var g = Gestures.init(1)
    g.set_doubletap(0, true)
    var evs: seq[GestureEvent]
    g.edge(0, true, 0, evs)
    g.edge(0, false, 80, evs)
    check evs.len == 0
    check g.next_due == DOUBLETAP_MS
    g.tick(DOUBLETAP_MS, evs)
    check evs.names == @["G_PRESS 0", "G_RELEASE 0"]

  test "double-tap switch: a second press is a double-tap, never a press":
    var g = Gestures.init(1)
    g.set_doubletap(0, true)
    var evs: seq[GestureEvent]
    g.edge(0, true, 0, evs)
    g.edge(0, false, 80, evs)
    g.edge(0, true, 200, evs)
    g.edge(0, false, 260, evs)
    g.tick(5000, evs)
    check evs.names == @["G_DOUBLETAP 0"]

  test "double-tap switch held down: press after the window, then hold":
    var g = Gestures.init(1, hold_ms = 1000)
    g.set_doubletap(0, true)
    var evs: seq[GestureEvent]
    g.edge(0, true, 0, evs)
    g.tick(DOUBLETAP_MS, evs)
    g.tick(1000, evs)
    g.edge(0, false, 1200, evs)
    check evs.names == @["G_PRESS 0", "G_HOLD 0", "G_RELEASE 0"]

suite "player":
  proc demo(): (seq[uint8], Symbols) =
    compile(parse_file(EVAL_DIR / ".." / "trees" / "demo-pedal.json"))

  test "switch edges become MIDI and LED colors":
    var (bytes, _) = demo()
    let prog = Program.init(cast[ptr UncheckedArray[uint8]](bytes[0].addr), bytes.len)
    var pl = Player.init(prog, switches = 10, pedals = 2)
    let before = pl.switch_led(0, 0)
    pl.switch_edge(0, true, 10)
    pl.switch_edge(0, false, 50)
    pl.tick(400)                            # past any double-tap window
    let sent = pl.take_midi()
    check sent.len > 0
    check pl.take_midi().len == 0           # drained
    check pl.switch_led(0, 400) != before

  test "a held switch with params enters param edit and blinks":
    var (bytes, syms) = demo()
    let prog = Program.init(cast[ptr UncheckedArray[uint8]](bytes[0].addr), bytes.len)
    var pl = Player.init(prog, switches = 10, pedals = 2)
    var sw = -1
    for c in 0 ..< syms.controls.len:
      if prog.ctl_kind(c) == CK_SWITCH and prog.ctl_params(c) > 0:
        sw = prog.ctl_index(c) - 1
        break
    check sw >= 0
    pl.switch_edge(sw, true, 0)
    pl.tick(prog.hdr(H_HOLD_MS) + 400)
    check pl.rt.editing >= 0
    discard pl.take_midi()
    pl.encoder_rotate(3)
    let m = pl.take_midi()
    check m.len == 1 and m[0].kind == MIDI_CC
    let t = int64(prog.hdr(H_HOLD_MS) + 400)
    let a = pl.switch_led(sw, (t div BLINK_MS) * BLINK_MS)
    let b = pl.switch_led(sw, (t div BLINK_MS + 1) * BLINK_MS)
    check a != b                            # blinking

  test "a push's click is its release too: what the press turned on goes off":
    let doc = parse_file(V1_EVAL_DIR / "gear-follows.doc.json")
    var (bytes, _) = compile(lower(doc))
    let prog = Program.init(cast[ptr UncheckedArray[uint8]](bytes[0].addr), bytes.len)
    var pl = Player.init(prog, switches = 10, pedals = 2)
    pl.encoder_click()
    let m = pl.take_midi()
    check m.len == 2 and m[0].data2 == 127 and m[1].data2 == 0

suite "gone: turns_on, cycle, lists and knobs that send nothing on gear":
  test "each is refused, saying what does it now":
    proc refused(doc: JsonNode): string =
      try: discard lower(doc)
      except LowerError as e: return e.msg
    var d = parse_file(V1_EVAL_DIR / "gear-follows.doc.json")
    d["gear"]["amp"]["lists"][0]["options"][0]["turns_on"] = %*{"gear": "chorus", "part": "on"}
    check "When chosen" in refused(d)
    d = %*{"icapn": 1, "gear": {"a": {"channel": 1, "lists": [{"id": "l", "options": [{"id": "x"}, {"id": "y"}]}]}}}
    check "goes on the Pedal" in refused(d)
    d = %*{"icapn": 1, "gear": {"a": {"channel": 1, "knobs": [{"id": "k"}]}}}
    check "goes on the Pedal" in refused(d)
    d = %*{"icapn": 1, "groups": {"g": {"sets": {}}},
           "controls": [{"kind": "switch", "index": 1, "on": {"press": [{"op": "cycle", "groups": ["g"]}]}}]}
    check refused(d) != ""
    # a toggle with no CC stays (the pedal's CC "disabled"), and so does a list sending a CC each
    d = %*{"icapn": 1, "gear": {"a": {"channel": 1, "toggles": [{"id": "on"}],
                                      "lists": [{"id": "l", "options": [{"id": "x", "send": [{"cc": 1}]}, {"id": "y", "send": [{"cc": 2}]}]}]}}}
    check refused(d) == ""

suite "the format refuses what it doesn't know":
  proc one_switch(sw: JsonNode): JsonNode =
    result = %*{"icapn": 1, "gear": {"drive": {"channel": 1, "toggles": [{"id": "on", "cc": 20}],
                                               "knobs": [{"id": "gain", "cc": 21}]}},
                "controls": [sw]}

  test "a key nothing reads is an error naming where, with what it could have meant":
    let ok = one_switch(%*{"kind": "switch", "index": 1, "on": {"press": [{"op": "toggle", "gear": "drive", "part": "on"}]},
                           "light": {"when": {"on": "drive", "part": "on"}, "color": 2}})
    check refusal(ok) == ""
    var d = ok.copy
    d["control"] = d["controls"]
    d.delete "controls"
    check refusal(d) == "the document: no key `control` in the document: did you mean `controls`?"
    d = ok.copy
    d["controls"][0]["press"] = d["controls"][0]["on"]["press"]
    d["controls"][0].delete "on"
    check refusal(d).starts_with("controls[0]: `press` isn't a key here: a control's steps for an event go under `on`")
    d = ok.copy
    d["controls"][0]["light"]["colour"] = d["controls"][0]["light"]["color"]
    d["controls"][0]["light"].delete "color"
    check refusal(d) == "controls[0].light: no key `colour` in a light: did you mean `color`?"
    d = ok.copy
    d["controls"][0]["on"]["long_press"] = %*[]
    check refusal(d).starts_with("controls[0].on: no key `long_press` in switch on (it has `press`, `release`")
    d = ok.copy
    d["controls"][0]["on"]["press"] = d["controls"][0]["on"]["press"][0]   # a step list given as an object
    check refusal(d).starts_with("controls[0].on.press: is a list of steps")
    d = ok.copy
    d["controls"][0]["on"]["press"][0]["op"] = %"tggle"
    check refusal(d) == "controls[0].on.press[0]: no step `tggle`: did you mean `toggle`?"
    d = ok.copy
    d["controls"][0]["on"]["press"][0]["gaer"] = %"drive"
    check refusal(d) == "controls[0].on.press[0]: no key `gaer` in a `toggle` step: did you mean `gear`?"
    d = ok.copy
    d["controls"][0]["light"]["when"] = %*{"on": "drive", "prat": "on"}
    check refusal(d) == "controls[0].light.when: no key `prat` in a {\"on\"} expression: did you mean `part`?"
    d = ok.copy
    d["gear"]["drive"]["toggles"][0]["ccc"] = %20
    check refusal(d) == "gear.drive.toggles[0]: no key `ccc` in toggle: did you mean `cc`?"
    d = ok.copy
    d["controls"][0]["kind"] = %"swtich"
    check "did you mean `switch`?" in refusal(d)
    d = ok.copy
    d["controls"][0]["color"] = %3                  # v0.2's raw color: gone, it's the light
    check "a switch's color is its `light`" in refusal(d)
    d = ok.copy
    d["controls"][0]["on"]["press"][0]["op"] = %"match"
    check "an If with an Else if" in refusal(d)
    # split (an upload, the editor's check) refuses the same, even with nothing to lower
    d = %*{"icapn": 1, "control": []}
    expect LowerError: discard split(d, nil)

  test "a color past the rig's palette is an error wherever a color goes":
    var d = one_switch(%*{"kind": "switch", "index": 1, "on": {"press": [{"op": "toggle", "gear": "drive", "part": "on"}]},
                          "light": {"when": {"on": "drive", "part": "on"}, "color": 9}})
    check refusal(d) == "controls[0].light.color: color 9 isn't one of the rig's palette's (1..8; 0 is none)"
    d["palette"] = %*["FF0000", "00FF00", "0000FF", "FFFF00", "00FFFF", "FF00FF", "FFFFFF", "808080", "804000"]
    check refusal(d) == ""                         # its own palette has a 9th
    for (path, x) in [("states", %*[{"id": "a", "color": 20}, {"id": "b"}]),
                      ("edit_knobs", %*[{"gear": "drive", "part": "gain", "color": 12}])]:
      var e = one_switch(%*{"kind": "switch", "index": 1, "on": {"press": [{"op": "next", "gear": "pedal", "part": "sw1"}]}})
      e["controls"][0][path] = x
      check "isn't one of the rig's palette's" in refusal(e)
    var e = one_switch(%*{"kind": "switch", "index": 1, "on": {"press": [{"op": "light", "switch": 2, "color": 99}]}})
    check refusal(e) == "controls[0].on.press[0].color: color 99 isn't one of the rig's palette's (1..8; 0 is none)"
    e = one_switch(%*{"kind": "switch", "index": 1, "light": {"by": {"option": "pedal", "part": "page"},
                                                              "colors": {"a": 3}, "else": {"color": 40}}})
    check "light.else.color: color 40" in refusal(e)

  test "a switch with knobs to edit and hold steps is an error: holding it does one or the other":
    let d = one_switch(%*{"kind": "switch", "index": 1, "on": {"press": [{"op": "toggle", "gear": "drive", "part": "on"}],
                                                               "hold": [{"op": "toggle", "gear": "drive", "part": "on"}]},
                          "edit_knobs": [{"gear": "drive", "part": "gain"}]})
    check "can't have `hold` steps too" in refusal(d)
    d["controls"][0]["edit_knobs"] = %*[]
    check refusal(d) == ""

  test "every allowed key is somewhere in the table; the closest key is a slip, not a guess":
    check "controls" in allowed_keys("document")
    check closest("contorls", allowed_keys("document")) == "controls"
    check closest("colour", allowed_keys("state")) == "color"
    check closest("xyz", allowed_keys("state")) == ""
    check closest("on", ["off"]) == ""                 # short words: one letter at most

suite "gear on and off":
  test "a radio's gear may send messages of its own, or have no CC":
    var doc = parse_file(V1_EVAL_DIR / "gear-follows.doc.json")
    doc["gear"]["amp"]["lists"][0]["options"][0]["do"] = %*[{"op": "turn", "gear": "chorus", "part": "on", "on": true}]  # sends messages too
    doc["gear"]["amp"]["lists"][0]["options"][1]["do"] = %*[{"op": "turn", "gear": "looper", "part": "on", "on": true}]  # no CC
    let tree = lower(doc)
    check tree["bindings"]["looper.on"]{"bypass"} == nil
    check tree["bindings"]["looper.on"]["send_on"].len == 1
    var bytes = compile(tree).bytes
    check Program.init(cast[ptr UncheckedArray[uint8]](bytes[0].addr), bytes.len).verify == ""

  test "gear sends everywhere; an old `output` on gear is refused":
    check "`output`, which is gone" in refusal(%*{"icapn": 1, "gear": {"daw": {"channel": 1, "output": "usb",
                                                  "toggles": [{"id": "on", "cc": 20}]}}})
    var doc = %*{"icapn": 1,
      "gear": {"daw": {"channel": 1, "toggles": [{"id": "on", "cc": 20}]},
               "amp": {"channel": 2, "toggles": [{"id": "on", "cc": 21, "do_on": [{"op": "send", "midi": [{"pc": 5}]}]}],
                       "knobs": [{"id": "vol", "name": "Volume", "cc": 7}]},
               "fx": {"channel": 3, "toggles": [{"id": "on", "cc": 22}]}},
      "controls": [
        {"kind": "switch", "index": 1, "on": {"press": [{"op": "toggle", "gear": "daw", "part": "on"},
                                                        {"op": "toggle", "gear": "amp", "part": "on"},
                                                        {"op": "toggle", "gear": "fx", "part": "on"}]}},
        {"kind": "expression", "index": 1,
         "on": {"change": [{"op": "knob", "gear": "amp", "part": "vol", "value": {"input": "position"}}]}}]}
    var bytes = compile(lower(doc)).bytes
    let prog = Program.init(cast[ptr UncheckedArray[uint8]](bytes[0].addr), bytes.len)
    check prog.verify == ""
    var pl = Player.init(prog, switches = 10, pedals = 2)
    pl.switch_edge(0, true, 0)
    pl.switch_edge(0, false, 30)
    pl.tick(2000)
    var got: seq[(int, int)]
    for (m, o) in pl.take_routed(): got.add (int(m.channel), o)
    check got == @[(1, OUT_BOTH), (2, OUT_BOTH), (2, OUT_BOTH), (3, OUT_BOTH)]
    pl.expression_input(0, 0)             # (the first reading: where it is, not a move)
    pl.expression_input(0, 100)
    let r = pl.take_routed()
    check r.len == 1 and r[0].output == OUT_BOTH

  test "gear that follows answers only on its own channel and numbers":
    let tree = lower(parse_file(V1_EVAL_DIR / "gear-follows.doc.json"))
    var events: seq[string]
    for h in tree["on_midi"]: events.add h["event"].get_str & " ch" & $h["channel"].get_int
    events.sort()
    check events == @["cc ch2", "cc ch4", "cc ch6", "pc ch4"]   # drive; amp's knob; delay; amp's options

# --- the bridge to standard switches, and whole-pedal documents ----------------

const BRIDGE_TREE = """
{ "icapn_dsl": "0.2",
  "controls": [
    { "id": "sw3", "kind": "switch", "index": 3,
      "on": {
        "press": [ { "op": "set_switch", "switch": 1, "on": { "not": { "switch": 1 } } } ],
        "switch": [ { "match": 1, "do": [
          { "op": "send", "midi": { "type": "cc", "channel": 1, "cc": 50,
                                    "value": { "switch": 1, "prop": "value" } } } ] } ] },
      "color": { "cond": [ { "when": { "switch": 1, "prop": "on" }, "then": "00FF00" } ],
                 "else": "FF0000" } } ] }
"""

proc load(bytes: seq[uint8]): Program =
  Program.init(cast[ptr UncheckedArray[uint8]](bytes[0].addr), bytes.len)

suite "the status: pages, groups that show, knob names":
  proc status_doc(): JsonNode =
    %*{"icapn": 1,
       "gear": {"dly": {"name": "Delay", "channel": 2, "toggles": [{"id": "on", "cc": 20}],
                        "knobs": [{"id": "mix", "name": "Mix", "cc": 30}]},
                "drv": {"name": "Drive", "channel": 1, "toggles": [{"id": "on", "cc": 21}]}},
       "groups": {"verse": {"name": "Verse", "show": true, "sets": {"drv": {"on": false}}},
                  "chorus": {"name": "Chorus", "show": true, "sets": {"drv": {"on": true}}},
                  "wet": {"name": "Wet", "sets": {"dly": {"on": true}}}},
       "pages": [{"id": "main", "name": "Main"}, {"id": "fx", "name": "Effects"}],
       "controls": [
         {"kind": "switch", "index": 1, "on": {"press": [{"op": "toggle", "gear": "drv", "part": "on"}]}},
         {"kind": "switch", "index": 2, "on": {"press": [{"op": "next", "gear": "pedal", "part": "page"}]}},
         {"kind": "switch", "index": 3, "label": "WET", "on": {"press": [{"op": "apply", "group": "wet"}]},
          "edit_knobs": [{"gear": "dly", "part": "mix"}]}]}

  test "the program names the pages, the groups that show and every knob":
    let sp = split(status_doc(), nil)
    let prog = load(sp.program)
    check prog.verify == ""
    var rt = Runtime.init(prog)
    check rt.page == 0 and rt.page_count == 2
    check rt.page_name(0) == "Main" and rt.page_name(1) == "Effects"
    check rt.shown_groups == @["Verse"]                 # drive off: the rig is in Verse; Wet doesn't show
    check rt.knob_text(2, 30) == "Delay Mix" and rt.knob_text(1, 30) == ""
    check rt.step_page(1) and rt.page == 1
    check not rt.step_page(1) and rt.page == 1           # the last page: it stops
    check rt.step_page(-1) and rt.page == 0
    check rt.set_page(1) and rt.page == 1                # straight there (the editor's tabs: SysEx PAGE)
    check rt.set_page(1) and rt.page == 1
    check not rt.set_page(2) and not rt.set_page(-1) and rt.page == 1
    check rt.set_page(0) and rt.page == 0

  test "a group that shows names itself while the rig is in it; editing a knob names it":
    let sp = split(status_doc(), nil)
    var rt = Runtime.init(load(sp.program))
    rt.switch_event(rt.control_at(CK_SWITCH, 1), EV_PRESS)   # drive on
    check rt.shown_groups == @["Chorus"]
    rt.switch_event(rt.control_at(CK_SWITCH, 3), EV_HOLD)    # hold: edit the delay's mix
    check rt.edit_text.starts_with("Delay Mix ")

  test "the editor's Play: a group applied by its id, gear flipped, as a step does (SysEx DO)":
    let sp = split(status_doc(), nil)
    let prog = load(sp.program)
    check prog.verify == "" and prog.apply_count == 3
    var by_step = Runtime.init(prog)
    var by_id = Runtime.init(prog)
    by_step.switch_event(by_step.control_at(CK_SWITCH, 3), EV_PRESS)   # its step: apply Wet
    check by_id.apply_group("wet")
    check by_id.sent == by_step.sent and by_id.sent.len == 1 and by_id.sent[0].number == 20
    check by_id.state_values == by_step.state_values
    by_step.switch_event(by_step.control_at(CK_SWITCH, 1), EV_PRESS)   # its step: flip the drive
    check by_id.toggle_memory("drv.on")
    check by_id.sent == by_step.sent and by_id.state_values == by_step.state_values
    check by_id.shown_groups == @["Chorus"]
    check by_id.toggle_memory("drv.on") and by_id.shown_groups == @["Verse"]
    check by_id.sent[^1].number == 21 and by_id.sent[^1].value == 0
    check by_id.apply_group("chorus") and by_id.shown_groups == @["Chorus"]
    let n = by_id.sent.len
    check not by_id.apply_group("solo") and not by_id.apply_group("drv")   # none such
    check not by_id.toggle_memory("dly.mix") and not by_id.toggle_memory("pedal.page") and
          not by_id.toggle_memory("drv") and not by_id.toggle_memory("chorus")   # not on/off; none such
    check by_id.sent.len == n

  test "gear a standard switch turns on and off is the pedal's: the editor's Play presses that switch":
    let doc = parse_file(EVAL_DIR / ".." / ".." / "examples" / "snapshot-groups.json")
    check doc.standard_switch("reverb", "on") == 4     # only switch 4 touches it: the pedal runs it
    check doc.standard_switch("ts", "on") == 0         # in the groups: the program's (SysEx DO)
    check doc.standard_switch("reverb", "nope") == 0 and doc.standard_switch("amp", "option") == 0

  test "a group with nothing in it is applied doing nothing; one that can't be is left out":
    var doc = status_doc()
    doc["groups"]["empty"] = %*{"name": "Empty", "sets": {}}
    doc["groups"]["broken"] = %*{"name": "Broken", "sets": {"amp": {"on": true}}}   # no such gear
    let prog = load(split(doc, nil).program)
    check prog.verify == "" and prog.apply_count == 4
    var rt = Runtime.init(prog)
    check rt.apply_group("empty") and rt.sent.len == 0
    check not rt.apply_group("broken")

  test "no pages, no shown groups, no knobs: no status block":
    let doc = %*{"icapn": 1, "gear": {"drv": {"channel": 1, "toggles": [{"id": "on", "cc": 21}]}},
                 "controls": [{"kind": "switch", "index": 1, "on": {"press": [{"op": "toggle", "gear": "drv", "part": "on"}]},
                               "light": {"while": "down", "color": 4, "off": "off"}}]}
    let prog = load(split(doc, nil).program)
    check prog.verify == "" and prog.hdr(H_STATUS_OFF) == 0 and prog.page_count == 0
    var rt = Runtime.init(prog)
    check rt.page == -1 and rt.shown_groups.len == 0 and not rt.step_page(1) and not rt.set_page(0)

  test "lights: a color of the rig's palette at a brightness, off at the rig's":
    # Each light is advanced (two gear, or an option), so the program runs it.
    let doc = %*{"icapn": 1, "palette": ["112233", "FF0000", "00FF00"],
                 "display": {"off_level": 25},
                 "gear": {"a": {"channel": 1, "toggles": [{"id": "on", "cc": 20}]},
                          "b": {"channel": 1, "toggles": [{"id": "on", "cc": 21}]},
                          "m": {"channel": 1, "lists": [{"id": "option", "send": "pc", "options": [{"id": "x", "value": 0}, {"id": "y", "value": 1},
                                                                   {"id": "z", "value": 2}]}]}},
                 "controls": [
                   {"kind": "switch", "index": 1, "on": {"press": [{"op": "toggle", "gear": "a", "part": "on"}, {"op": "toggle", "gear": "b", "part": "on"}]},
                    "light": {"when": {"on": "a", "part": "on"}, "color": 2}},
                   {"kind": "switch", "index": 2, "on": {"press": [{"op": "toggle", "gear": "a", "part": "on"}, {"op": "toggle", "gear": "b", "part": "on"}]},
                    "light": {"when": {"on": "a", "part": "on"}, "color": 2, "level": 60, "off": {"color": 3, "level": 5}}},
                   {"kind": "switch", "index": 3, "on": {"press": [{"op": "toggle", "gear": "a", "part": "on"}, {"op": "toggle", "gear": "b", "part": "on"}]},
                    "light": {"when": {"on": "a", "part": "on"}, "color": 1, "off": "off"}},
                   {"kind": "switch", "index": 4, "on": {"press": [{"op": "next", "gear": "m", "part": "option"}]},
                    "light": {"by": {"option": "m", "part": "option"}, "colors": {"x": 3, "y": {"color": 2, "level": 40}}}},
                   {"kind": "switch", "index": 5, "light": {"color": 3, "level": 20}},
                   {"kind": "switch", "index": 6, "light": 1}]}
    let sp = split(doc, nil)
    check sp.advanced.len == 6
    var rt = Runtime.init(load(sp.program))
    proc look(rt: var Runtime, i: int): string = rt.led(rt.control_at(CK_SWITCH, i)).color.look_text
    check rt.look(1) == "FF0000/25"                     # off: the same color at the rig's 25%
    check rt.look(2) == "00FF00/5" and rt.look(3) == "000000"
    check rt.look(4) == "00FF00" and rt.look(5) == "00FF00/20" and rt.look(6) == "112233"
    rt.switch_event(rt.control_at(CK_SWITCH, 1), EV_PRESS)     # a on
    check rt.look(1) == "FF0000" and rt.look(2) == "FF0000/60" and rt.look(3) == "112233"
    rt.switch_event(rt.control_at(CK_SWITCH, 4), EV_PRESS)     # y
    check rt.look(4) == "FF0000/40"
    rt.switch_event(rt.control_at(CK_SWITCH, 4), EV_PRESS)     # z: no color, dark
    check rt.look(4) == "000000"
    var plain = doc.copy
    plain.delete "display"
    var rt2 = Runtime.init(load(split(plain, nil).program))
    check rt2.look(1) == "FF0000/10"                     # the default 10%
    var bad = doc.copy
    bad["controls"][0]["light"] = %*{"when": {"on": "a", "part": "on"}, "color": 2, "off": 1}  # a number for off
    expect LowerError: discard split(bad, nil)

  test "lights: If, Else if, Otherwise (the first that holds, in its color; else off)":
    let doc = %*{"icapn": 1, "palette": ["112233", "FF0000", "00FF00"],
                 "gear": {"a": {"channel": 1, "toggles": [{"id": "on", "cc": 20}]},
                          "b": {"channel": 1, "toggles": [{"id": "on", "cc": 21}]}},
                 "controls": [
                   {"kind": "switch", "index": 1, "on": {"press": [{"op": "toggle", "gear": "a", "part": "on"}]},
                    "light": {"when": {"on": "a", "part": "on"}, "color": 2,
                              "elif": [{"when": {"on": "b", "part": "on"}, "color": 3, "level": 50}], "off": "off"}},
                   {"kind": "switch", "index": 2, "on": {"press": [{"op": "toggle", "gear": "b", "part": "on"}]},
                    "light": {"when": {"not": {"on": "b", "part": "on"}}, "color": 1}}]}   # lit while it's off
    var rt = Runtime.init(load(split(doc, nil).program))
    proc look(rt: var Runtime, i: int): string = rt.led(rt.control_at(CK_SWITCH, i)).color.look_text
    check rt.look(1) == "000000"                          # neither: Otherwise (dark)
    check rt.look(2) == "112233"                          # b off: lit
    rt.switch_event(rt.control_at(CK_SWITCH, 2), EV_PRESS)     # b on
    check rt.look(1) == "00FF00/50" and rt.look(2) == "112233/10"
    rt.switch_event(rt.control_at(CK_SWITCH, 1), EV_PRESS)     # a on too: the If's
    check rt.look(1) == "FF0000"
    var bad = doc.copy
    bad["controls"][0]["light"]["elif"] = %*[{"color": 3}]
    expect LowerError: discard split(bad, nil)

  test "a standard switch's light goes to its record and comes back":
    let base = %*{"switches": [{"send_mode": "toggle", "cc": 1}]}
    for (off, on) in [(%*{"color": 2, "dim": true}, %*{"color": 2}),
                      (%*{}, %*{"color": 2, "level": 70}),
                      (%*{"color": 2, "level": 30}, %*{"color": 2}),
                      (%*{"color": 5, "dim": true}, %*{"color": 2}),
                      (%*{"color": 5}, %*{"color": 2}),
                      (%*{}, %*{})]:
      var s0 = %*{"id": "off", "name": "Off"}
      var s1 = %*{"id": "on", "name": "On"}
      for k, v in off.pairs: s0[k] = v
      for k, v in on.pairs: s1[k] = v
      s0["do"] = %*[{"op": "turn", "gear": "g", "part": "on", "on": false}]
      s1["do"] = %*[{"op": "turn", "gear": "g", "part": "on", "on": true}]
      let doc = %*{"icapn": 1, "gear": {"g": {"name": "G", "channel": 1, "toggles": [{"id": "on", "cc": 20}]}},
                   "controls": [{"kind": "switch", "index": 1, "states": [s0, s1],
                                 "on": {"press": [{"op": "next", "gear": "pedal", "part": "sw1"}]}}]}
      let sp = split(doc, base)
      check sp.advanced.len == 0
      let back = merge(sp.controls, source_json(sp.source)).doc
      check back["controls"][0] == doc["controls"][0]
      check back["gear"] == doc["gear"]

  test "the old toggle switch (a press turning gear on and off, a light following it) is still standard":
    let doc = %*{"icapn": 1, "gear": {"g": {"name": "G", "channel": 1, "toggles": [{"id": "on", "cc": 20}]}},
                 "controls": [{"kind": "switch", "index": 1, "on": {"press": [{"op": "toggle", "gear": "g", "part": "on"}]},
                               "light": {"when": {"on": "g", "part": "on"}, "color": 2, "off": {"color": 5}}}]}
    let sp = split(doc, nil)
    check sp.advanced.len == 0
    let back = merge(sp.controls, source_json(sp.source)).doc
    check back["controls"][0]["states"] == %*[
      {"id": "off", "name": "Off", "color": 5, "dim": true, "do": [{"op": "turn", "gear": "g", "part": "on", "on": false}]},
      {"id": "on", "name": "On", "color": 2, "do": [{"op": "turn", "gear": "g", "part": "on", "on": true}]}]

  test "two states are standard only while nothing else names them, and with no steps of their own":
    proc doc_of(extra: JsonNode): JsonNode =
      result = %*{"icapn": 1, "gear": {"g": {"name": "G", "channel": 1, "toggles": [{"id": "on", "cc": 20}]}},
        "controls": [{"kind": "switch", "index": 1, "states": [
          {"id": "off", "name": "Off", "do": [{"op": "turn", "gear": "g", "part": "on", "on": false}]},
          {"id": "on", "name": "On", "color": 3, "do": [{"op": "turn", "gear": "g", "part": "on", "on": true}]}],
          "on": {"press": [{"op": "next", "gear": "pedal", "part": "sw1"}]}}]}
      if extra != nil: result["controls"].add extra
    check split(doc_of(nil), nil).advanced.len == 0
    let reads = %*{"kind": "switch", "index": 2, "on": {"press": [{"op": "if", "cond": {"eq": [{"option": "pedal", "part": "sw1"}, "on"]},
                                                                    "then": [{"op": "light", "switch": 3, "color": 1}]}]}}
    check split(doc_of(reads), nil).advanced == @["footswitch 1", "footswitch 2"]
    var more = doc_of(nil)
    more["controls"][0]["states"][1]["do"].add %*{"op": "turn", "gear": "g", "part": "on", "on": true}
    check split(more, nil).advanced == @["footswitch 1"]
    var mom = doc_of(nil)
    mom["controls"][0]["on"] = %*{"press": [{"op": "pick", "gear": "pedal", "part": "sw1", "option": "on"}],
                                  "release": [{"op": "pick", "gear": "pedal", "part": "sw1", "option": "off"}]}
    let sp = split(mom, nil)
    check sp.advanced.len == 0 and parse_json(sp.controls)["switches"][0]["send_mode"].get_str == "momentary"
    check merge(sp.controls, source_json(sp.source)).doc["controls"][0] == mom["controls"][0]

suite "the bridge":
  test "a program reads, sets and hears a standard switch":
    var (bytes, _) = compile(parse_json(BRIDGE_TREE))
    let prog = load(bytes)
    check prog.verify == ""
    check prog.bridge_mask == 1'u32
    var pl = Player.init(prog, switches = 10, pedals = 2)
    pl.bridge_seed(0, false, 0)
    check pl.switch_rgb(2) == 0xFF0000
    pl.switch_edge(2, true, 0)
    let sets = pl.take_switch_sets()
    check sets.len == 1 and sets[0].index == 0 and sets[0].on and not sets[0].by_value
    check pl.take_midi().len == 0           # nothing until the switch changes
    pl.bridge_update(0, true, 127)          # the engine pressed it
    let m = pl.take_midi()
    check m.len == 1 and m[0].data1 == 50 and m[0].data2 == 127
    check pl.switch_rgb(2) == 0x00FF00
    pl.bridge_update(0, true, 127)          # no change: no handler
    check pl.take_midi().len == 0

  test "a program can't reach its own advanced switches through the bridge":
    var tree = parse_json(BRIDGE_TREE)
    tree["controls"][0]["on"]["press"][0]["switch"] = %3
    expect CompileError: discard compile(tree)

  test "controls made standard on the pedal are ignored":
    var (bytes, _) = compile(parse_json(BRIDGE_TREE))
    var pl = Player.init(load(bytes), switches = 10, pedals = 2)
    var adv = new_seq[bool](10)              # switch 3 isn't advanced any more
    pl.restrict(adv, false, [false, false])
    pl.switch_edge(2, true, 0)
    check pl.take_switch_sets().len == 0
    pl.bridge_update(0, true, 127)
    check pl.take_midi().len == 0           # its switch handler is off too

  test "who uses what: dependents and the switches each control reaches":
    let tree = %*{"icapn_dsl": "0.2",
      "state": [{"id": "boost", "type": "bool"}, {"id": "n", "type": "int"}],
      "controls": [
        {"id": "a", "kind": "switch", "index": 3,
         "on": {"press": [{"op": "toggle", "target": "boost"}]}},
        {"id": "b", "kind": "switch", "index": 4,           # reads a's state
         "color": {"cond": [{"when": {"get": "boost"}, "then": "00FF00"}], "else": "000000"}},
        {"id": "c", "kind": "switch", "index": 5,           # reads a directly, after a timer
         "on": {"press": [{"op": "after", "timer": "t", "ms": 100, "do": [
           {"op": "if", "cond": {"ctl": "a"}, "then": [{"op": "set", "target": "n", "value": 1}]}]}]}},
        {"id": "d", "kind": "switch", "index": 6,           # reaches standard switches 1 and 2
         "on": {"press": [{"op": "set_switch", "switch": 2, "on": {"switch": 1}}]}}]}
    let (bytes, _) = compile(tree)
    let p = load(bytes)
    check p.verify == ""
    check p.ctl_dependents(0) == 0b0110'u32   # b and c
    check p.ctl_dependents(1) == 0'u32
    check p.ctl_dependents(2) == 0'u32        # nobody reads n
    check p.ctl_reaches(3) == 0b11'u32
    check p.ctl_reaches(0) == 0'u32

  test "a message without a channel takes the tree's, settled when compiling":
    let tree = %*{"icapn_dsl": "0.2", "device": {"default_channel": 3},
      "controls": [{"id": "a", "kind": "switch", "index": 1, "on": {"press": [
        {"op": "send", "midi": {"type": "cc", "cc": 7, "value": 127}},
        {"op": "send", "midi": {"type": "cc", "channel": 9, "cc": 8, "value": 127}}]}}]}
    let (bytes, _) = compile(tree)
    let prog = load(bytes)
    check prog.hdr(H_CHOSEN) == 0                                   # (once the unused default channel)
    var pl = Player.init(prog, switches = 10, pedals = 2)
    pl.switch_edge(0, true, 0)
    let m = pl.take_midi()
    check m.len == 2 and m[0].channel == 3 and m[1].channel == 9

suite "groups and scenes":
  test "a scene picks in several groups; empty and plain groups don't compile":
    let tree = %*{"icapn_dsl": "0.2", "device": {"default_channel": 1},
      "bindings": {"champ": {"bypass": {"type": "cc", "cc": 50}},
                   "plexi": {"bypass": {"type": "cc", "cc": 51}},
                   "cab1": {"bypass": {"type": "cc", "cc": 60}},
                   "cab2": {"bypass": {"type": "cc", "cc": 61}},
                   "ts": {"bypass": {"type": "cc", "cc": 70}}},
      "state": [{"id": "amp", "type": "enum", "values": ["champ", "plexi"], "default": "champ"},
                {"id": "cab", "type": "enum", "values": ["cab1", "cab2"], "default": "cab1"}],
      "groups": [{"id": "a", "kind": "radio", "state": "amp", "members": {"champ": "champ", "plexi": "plexi"}},
                 {"id": "b", "kind": "radio", "state": "cab", "members": {"cab1": "cab1", "cab2": "cab2"}},
                 {"id": "c", "kind": "radio", "members": {}},
                 {"id": "drives", "kind": "set", "members": {"ts": "ts"}}],
      "scenes": {"lead": {"picks": {"a": "plexi", "b": "cab2"}, "effects_on": ["ts"]}},
      "controls": [{"id": "s", "kind": "switch", "index": 1, "on": {"press": [
        {"op": "apply_scene", "scene": "lead"}]}}]}
    let (bytes, _) = compile(tree)
    let prog = load(bytes)
    check prog.verify == ""
    check prog.count(H_GROUPS) == 2          # c is empty, drives just keeps effects together
    var pl = Player.init(prog, switches = 10, pedals = 2)
    pl.switch_edge(0, true, 0)
    var on: seq[int]
    for m in pl.take_midi():
      if m.data2 == 127: on.add int(m.data1)
    check 51 in on and 61 in on and 70 in on
    check 50 notin on and 60 notin on
    var bad = tree.copy
    bad["scenes"]["lead"]["picks"]["b"] = %"plexi"   # not a value of group b
    expect CatchableError:
      discard compile(bad)

  test "a scenes group: its scenes manage what it contains, and it remembers the choice":
    let tree = %*{"icapn_dsl": "0.2", "device": {"default_channel": 1},
      "bindings": {"champ": {"bypass": {"type": "cc", "cc": 50}},
                   "plexi": {"bypass": {"type": "cc", "cc": 51}},
                   "ts": {"bypass": {"type": "cc", "cc": 70}},
                   "delay": {"bypass": {"type": "cc", "cc": 71}},
                   "reverb": {"bypass": {"type": "cc", "cc": 72}}},
      "state": [{"id": "amp", "type": "enum", "values": ["champ", "plexi"], "default": "champ"},
                {"id": "song", "type": "enum", "values": ["verse", "chorus"], "default": "verse"}],
      "groups": [{"id": "amps", "kind": "radio", "state": "amp", "members": {"champ": "champ", "plexi": "plexi"}},
                 {"id": "drives", "kind": "set", "members": {"ts": "ts"}},
                 {"id": "songs", "kind": "scenes", "state": "song", "contains": ["amps", "drives", "delay"]}],
      "scenes": {"verse": {"group": "songs", "effects_on": ["delay"], "picks": {"amps": "champ"}},
                 "chorus": {"group": "songs", "effects_on": ["ts"], "picks": {"amps": "plexi"}},
                 "solo": {"effects_on": ["reverb"]}},
      "controls": [{"id": "a", "kind": "switch", "index": 1, "on": {"press": [
                     {"op": "select", "group": "songs", "value": "chorus"}]}},
                   {"id": "b", "kind": "switch", "index": 2, "on": {"press": [
                     {"op": "cycle", "target": "song"}]}},
                   {"id": "c", "kind": "switch", "index": 3, "on": {"press": [
                     {"op": "apply_scene", "scene": "solo"}]}}]}
    let (bytes, _) = compile(tree)
    let prog = load(bytes)
    check prog.verify == ""
    var pl = Player.init(prog, switches = 10, pedals = 2)
    proc press(i: int): Table[int, int] =
      pl.switch_edge(i, true, 0)
      pl.switch_edge(i, false, 10)
      for m in pl.take_midi(): result[int(m.data1)] = int(m.data2)
    var sent = press(0)                       # chorus: ts and plexi on, delay off
    check sent[70] == 127 and sent[51] == 127 and sent[71] == 0 and sent[50] == 0
    check 72 notin sent                       # reverb isn't in the box
    sent = press(1)                           # cycle: chorus -> verse
    check sent[71] == 127 and sent[70] == 0 and sent[50] == 127
    sent = press(2)                           # solo manages only reverb
    check sent.len == 1 and sent[72] == 127
    var bad = tree.copy
    bad["scenes"]["verse"]["picks"] = %*{"songs": "chorus"}   # a scene can't pick a scene
    expect CatchableError:
      discard compile(bad)

suite "documents":
  proc base_controls(): JsonNode =
    %*{"switches": [{"send_mode": "momentary", "cc": 1},
                    {"send_mode": "momentary", "cc": 2},
                    {"send_mode": "momentary", "cc": 3}],
       "encoder": {"mode": "absolute"},
       "push": {"send_mode": "momentary", "cc": 4},
       "expression": [{"mode": "continuous", "cal_min": 12, "cal_max": 3900}]}

  proc rig(): JsonNode =
    %*{"icapn": 1, "name": "Rig",
       "gear": {"drive": {"name": "Drive", "channel": 2, "toggles": [{"id": "on", "cc": 20}], "follows": true},
                "boost": {"name": "Boost", "channel": 2, "toggles": [{"id": "on", "cc": 21}]},
                "wah": {"name": "Wah", "channel": 3, "knobs": [{"id": "pos", "name": "Position", "cc": 11}]}},
       "controls": [
         {"kind": "switch", "index": 1, "label": "DRV",
          "on": {"press": [{"op": "toggle", "gear": "drive", "part": "on"}]},
          "light": {"when": {"on": "drive", "part": "on"}, "color": 3}},
         {"kind": "switch", "index": 3,
          "on": {"press": [{"op": "toggle", "gear": "boost", "part": "on"}, {"op": "turn", "gear": "drive", "part": "on", "on": {"on": "boost", "part": "on"}}]}},
         {"kind": "expression", "index": 1,
          "on": {"change": [{"op": "knob", "gear": "wah", "part": "pos", "value": {"input": "position"}}]}}]}

  test "a switch turning its own gear on and off is standard; one sharing it isn't":
    var doc = rig()
    var sp = split(doc, base_controls())
    var ctl = parse_json(sp.controls)
    # switch 3 also turns the drive, so switch 1 can't keep it to itself
    check ctl["switches"][0] == %*{"advanced": true, "label": "DRV"}   # the label, no name
    check ctl["switches"][1] == %*{"send_mode": "disabled", "cc": 2}   # not in the rig: sends nothing (its CC kept)
    check sp.advanced == @["footswitch 1", "footswitch 3"]
    let prog = load(sp.program)
    check prog.verify == ""
    check prog.source_hash == fnv1a(sp.source)
    doc["controls"].elems.delete 1                           # now only switch 1 uses it
    sp = split(doc, base_controls())
    ctl = parse_json(sp.controls)
    check ctl["switches"][0] == %*{"label": "DRV", "send_mode": "toggle", "channel": 2,
                                   "cc": 20, "cc_enabled": true, "color": 3,
                                   "feedback_mode": "midi"}
    check ctl["expression"][0] == %*{"cal_min": 12, "cal_max": 3900,
                                     "mode": "continuous", "cc": 11, "min": 0, "max": 127, "channel": 3}
    check sp.advanced.len == 0
    check source_json(sp.source)["controls"].len == 0        # the rig is kept, its controls aren't
    check load(sp.program).verify == ""

  test "standard shapes: momentary, a light held down, disabled; anything else is advanced":
    var doc = %*{"icapn": 1, "gear": {"fx": {"channel": 1, "toggles": [{"id": "on", "cc": 30}]},
                                      "odd": {"channel": 1, "toggles": [{"id": "on", "cc": 31, "on": 100}]}}, "controls": [
      {"kind": "switch", "index": 1, "on": {"press": [{"op": "turn", "gear": "fx", "part": "on", "on": true}],
                                            "release": [{"op": "turn", "gear": "fx", "part": "on", "on": false}]},
       "light": {"while": "down", "color": 1, "level": 80, "off": {"color": 6, "level": 30}}},
      {"kind": "switch", "index": 2},
      {"kind": "switch", "index": 3, "on": {"press": [{"op": "toggle", "gear": "odd", "part": "on"}]}}]}
    let ctl = parse_json(split(doc, base_controls()).controls)
    check ctl["switches"][0]["send_mode"].get_str == "momentary"
    check ctl["switches"][0]["color"].get_int == 1 and ctl["switches"][0]["on_level"].get_int == 80
    check ctl["switches"][0]["off_color"].get_int == 6 and ctl["switches"][0]["off_level"].get_int == 30
    check ctl["switches"][1]["send_mode"].get_str == "disabled"
    check ctl["switches"][2]["on_value"].get_int == 100  # its own on value
    check ctl["switches"][2]["feedback_mode"].get_str == "disabled"   # no light
    doc["controls"][0]["page"] = %"main"
    doc["pages"] = %*[{"id": "main"}]
    check parse_json(split(doc, base_controls()).controls)["switches"][0]{"advanced"}.get_bool

  test "the encoder: a knob is standard; scrolling and pages are System settings":
    var doc = %*{"icapn": 1, "gear": {"dly": {"channel": 4, "knobs": [{"id": "mix", "cc": 30}]}}, "controls": [
      {"kind": "encoder", "turn": "midi", "knob": {"gear": "dly", "part": "mix"}, "range": [10, 90]}]}
    var sp = split(doc, base_controls())
    let enc = parse_json(sp.controls)["encoder"]
    check enc["mode"].get_str == "absolute" and enc["cc"].get_int == 30 and enc["channel"].get_int == 4
    check enc["min"].get_int == 10 and enc["max"].get_int == 90
    check parse_json(sp.controls)["push"]["send_mode"].get_str == "disabled"
    check sp.encoder_use == "midi"
    doc["controls"].elems[0] = %*{"kind": "encoder", "turn": "scroll"}
    sp = split(doc, base_controls())
    check sp.encoder_use == "log" and sp.advanced.len == 0
    doc["pages"] = %*[{"id": "a"}, {"id": "b"}]
    doc["controls"].elems[0] = %*{"kind": "encoder", "turn": "page"}
    sp = split(doc, base_controls())
    check sp.encoder_use == "page" and sp.advanced.len == 0
    check load(sp.program).verify == ""
    check load(sp.program).page_count == 2           # the pedal steps the program's pages
    let back = merge(sp.controls, source_json(sp.source), %*{"encoder_use": "page"}).doc
    var turn = ""
    for c in back["controls"]:
      if c["kind"].get_str == "encoder": turn = c{"turn"}.get_str
    check turn == "page"

  test "the home screen's parts go to the pedal and come back":
    let doc = %*{"icapn": 1, "display": {"switches": false, "status": "changes", "log_midi": "in"}}
    let sp = split(doc, base_controls())
    let sys = system_for(%*{"switches": true, "status": "always"}, doc, sp)
    check sys["switches"].get_bool == false and sys["status"].get_str == "changes"
    let back = merge(sp.controls, source_json(sp.source), sys).doc
    check back["display"]["switches"].get_bool == false and back["display"]["status"].get_str == "changes"
    let off_doc = %*{"icapn": 1, "display": {"status": "off"}}
    let off_sp = split(off_doc, base_controls())
    let off_sys = system_for(%*{"status": "always"}, off_doc, off_sp)
    check off_sys["status"].get_str == "off"
    check merge(off_sp.controls, source_json(off_sp.source), off_sys).doc["display"]["status"].get_str == "off"

  test "start steps that only send messages are the pedal's boot message":
    var doc = %*{"icapn": 1,
      "gear": {"loopy": {"name": "Loopy", "channel": 16,
                         "actions": [{"id": "resync", "name": "Resync", "send": [{"cc": 119, "value": 127}]}]},
               "amp": {"name": "Amp", "channel": 2, "toggles": [{"id": "on", "cc": 9}],
                       "actions": [{"id": "hold", "send": [{"cc": 64, "value": 127}],
                                    "release": [{"cc": 64, "value": 0}]}]}},
      "start": [{"op": "trigger", "gear": "loopy", "part": "resync"}]}
    var sp = split(doc, base_controls())
    check parse_json(sp.boot_message) == %*[{"type": "cc", "channel": 16, "data1": 119, "data2": 127}]
    check source_json(sp.source){"start"} == nil              # the program doesn't send it too
    check load(sp.program).hdr(H_START) == -1
    var sys = system_for(%*{"name": "Rig"}, doc, sp)
    check $sys["boot_message"] == sp.boot_message
    # read back: the boot message is a start step again, on the gear that sends it
    let back = merge(sp.controls, source_json(sp.source), sys).doc
    check back["start"] == doc["start"]
    # anything else in `start` is the program's, and the boot message goes
    doc["start"].add %*{"op": "turn", "gear": "amp", "part": "on", "on": true}
    sp = split(doc, base_controls())
    check sp.boot_message == ""
    sys = system_for(sys, doc, sp)
    check sys{"boot_message"} == nil
    var pl = Player.init(load(sp.program), switches = 10, pedals = 2)
    check pl.take_midi().len == 0                            # nothing until the pedal starts
    pl.power_on()
    check pl.take_midi().map_it((it.channel, it.data1, it.data2)) ==
      @[(16, 119'u8, 127'u8), (2, 9'u8, 127'u8)]
    doc["start"] = %*[{"op": "trigger", "gear": "amp", "part": "hold"}]    # a release: the program's too
    check split(doc, base_controls()).boot_message == ""

  test "a boot message set on the pedal becomes a start step on the channel's gear":
    let sys = %*{"boot_message": [{"type": "pc", "channel": 5, "data1": 3},
                                  {"type": "cc", "channel": 5, "data1": 20, "data2": 1}]}
    let doc = merge($base_controls(), nil, sys).doc
    check doc["gear"]["midi5"]["actions"].len == 2
    check doc["gear"]["midi5"]["actions"][0] == %*{"id": "pc3", "name": "PC 3", "send": [{"pc": 3}]}
    check doc["start"] == %*[{"op": "trigger", "gear": "midi5", "part": "pc3"},
                             {"op": "trigger", "gear": "midi5", "part": "cc20_1"}]
    let sp = split(doc, base_controls())
    check parse_json(sp.boot_message) == sys["boot_message"]

  test "an expression pedal over a range is standard, and comes back":
    let doc = %*{"icapn": 1, "gear": {"vol": {"channel": 3, "knobs": [{"id": "lvl", "cc": 7}]}}, "controls": [
      {"kind": "expression", "index": 1, "range": [100, 20],
       "on": {"change": [{"op": "knob", "gear": "vol", "part": "lvl", "value": {"input": "position"}}]}}]}
    let sp = split(doc, base_controls())
    check sp.advanced.len == 0
    let rec = parse_json(sp.controls)["expression"][0]
    check rec["min"].get_int == 100 and rec["max"].get_int == 20 and rec["cc"].get_int == 7
    let back = merge(sp.controls, source_json(sp.source)).doc
    var range: JsonNode
    for c in back["controls"]:
      if c["kind"].get_str == "expression" and c["index"].get_int == 1: range = c{"range"}
    check range == %*[100, 20]

  test "a relative encoder is standard, and comes back":
    let doc = %*{"icapn": 1, "gear": {"syn": {"channel": 2, "knobs": [{"id": "cut", "cc": 74}]}}, "controls": [
      {"kind": "encoder", "turn": "midi", "relative": true, "knob": {"gear": "syn", "part": "cut"}}]}
    let sp = split(doc, base_controls())
    check sp.advanced.len == 0
    let enc = parse_json(sp.controls)["encoder"]
    check enc["mode"].get_str == "relative" and enc["cc"].get_int == 74 and enc["channel"].get_int == 2
    let back = merge(sp.controls, source_json(sp.source), %*{"encoder_use": "midi"}).doc
    for c in back["controls"]:
      if c["kind"].get_str == "encoder":
        check c{"relative"}.get_bool and c{"knob"} == %*{"gear": "syn", "part": "cut"} and c{"pedal"} == nil

  test "the encoder moving a knob starts at its start value, else the range's middle":
    var doc = %*{"icapn": 1, "gear": {"dly": {"channel": 4, "knobs": [{"id": "mix", "cc": 30}]}}, "controls": [
      {"kind": "encoder", "turn": "midi", "knob": {"gear": "dly", "part": "mix"}, "range": [10, 90]},
      {"kind": "switch", "index": 1, "on": {"press": [{"op": "knob", "gear": "dly", "part": "mix", "value": 0}]}}]}
    proc first_turn(doc: JsonNode): int =
      var bytes = compile(lower(doc)).bytes
      var pl = Player.init(load(bytes), switches = 10, pedals = 2)
      pl.encoder_rotate(1)
      int(pl.take_midi()[0].data2)
    check first_turn(doc) == 51                                # middle(10, 90) + 1
    doc["gear"]["dly"]["knobs"][0]["start"] = %30
    check first_turn(doc) == 31
    doc["controls"].elems.delete 1                             # the encoder alone: standard
    check parse_json(split(doc, base_controls()).controls)["encoder"]["init"].get_int == 30
    # Read back from the pedal, the knob starts where the record does, the middle too:
    # a knob with no start isn't known, and as the program's it would send nothing at load.
    doc["gear"]["dly"]["knobs"][0].delete "start"
    let sp = split(doc, base_controls())
    let back = merge(sp.controls, source_json(sp.source), %*{"encoder_use": "midi"}).doc
    for c in back["controls"]:
      if c["kind"].get_str == "encoder":
        let kn = back["gear"][c["knob"]["gear"].get_str]["knobs"][0]
        check kn{"start"} == %50 and c{"range"} == %*[10, 90]

  test "the encoder's push runs steps as a switch's press and release do":
    let doc = %*{"icapn": 1,
      "gear": {"lp": {"channel": 3, "actions": [{"id": "rec", "send": [{"cc": 1, "value": 127}],
                                                 "release": [{"cc": 1, "value": 0}]}]},
               "amp": {"channel": 4, "lists": [{"id": "option", "send": "pc", "options": [{"id": "a", "value": 1}, {"id": "b", "value": 2}]}]}},
      "controls": [{"kind": "encoder", "turn": "scroll",
                    "on": {"press": [{"op": "trigger", "gear": "lp", "part": "rec"}, {"op": "next", "gear": "amp", "part": "option"}],
                           "release": [{"op": "pick", "gear": "amp", "part": "option", "option": "a"}]}}]}
    let sp = split(doc, base_controls())
    check sp.advanced == @["encoder"]
    var pl = Player.init(load(sp.program), switches = 10, pedals = 2)
    pl.encoder_click()
    check pl.take_midi().map_it((it.kind, it.channel, it.data1, it.data2)) ==
      @[(MIDI_CC, 3, 1'u8, 127'u8), (MIDI_PROGRAM_CHANGE, 4, 2'u8, 0'u8),
        (MIDI_PROGRAM_CHANGE, 4, 1'u8, 0'u8), (MIDI_CC, 3, 1'u8, 0'u8)]   # its release steps, then the action's release

  test "a document with no gear keeps its rig steps (start, on_midi, timers): a program":
    let doc = %*{"icapn": 1, "gear": {}, "controls": [],
                 "start": [{"op": "light", "switch": 1, "color": 3}]}
    let sp = split(doc, base_controls())
    check sp.program.len > 0 and sp.source != ""

  test "the encoder not in it: its push sends nothing; an advanced one's turns reach the program":
    let sp = split(%*{"icapn": 1, "controls": [{"kind": "switch", "index": 1}]}, base_controls())
    check parse_json(sp.controls)["push"]["send_mode"].get_str == "disabled" and sp.encoder_use == "log"
    let doc = %*{"icapn": 1, "gear": {"dly": {"channel": 1, "knobs": [{"id": "time", "cc": 31}]}},
                 "controls": [{"kind": "encoder", "turn": "midi", "knob": {"gear": "dly", "part": "time"}},
                              {"kind": "switch", "index": 1, "on": {"press": [{"op": "knob", "gear": "dly", "part": "time", "value": 10}]}}]}
    let sp2 = split(doc, base_controls())
    check "encoder" in sp2.advanced and sp2.encoder_use == "midi"

  test "what a model gets wrong is said, never a crash or silence: missing keys, numbers out of range, a slot twice":
    let base = %*{"icapn": 1, "gear": {"d": {"channel": 1, "toggles": [{"id": "on", "cc": 20}]}},
                  "controls": [{"kind": "switch", "index": 1, "on": {"press": [{"op": "toggle", "gear": "d", "part": "on"}]}}]}
    proc refused(f: proc (d: JsonNode)): string =
      let d = base.copy
      f(d)
      try: discard split(d, base_controls())
      except CatchableError as e: return e.msg
    check "missing" in refused(proc (d: JsonNode) = d["controls"][0]["on"]["press"].elems[0] = %*{"op": "turn", "gear": "d", "part": "on"})
    check "1..16" in refused(proc (d: JsonNode) = d["gear"]["d"]["channel"] = %17)
    check "0..127" in refused(proc (d: JsonNode) = d["gear"]["d"]["toggles"].elems[0]["cc"] = %200)
    check "0..127" in refused(proc (d: JsonNode) =
      d["controls"][0]["on"]["press"].add %*{"op": "send", "channel": 1, "midi": [{"pc": 200}]})
    check "at most" in refused(proc (d: JsonNode) = d["controls"].elems[0]["index"] = %99)
    check "twice" in refused(proc (d: JsonNode) = d["controls"].add d["controls"][0].copy)
    check "true or false" in refused(proc (d: JsonNode) = d["groups"] = %*{"g": {"sets": {"d": {"on": "true"}}}})
    check "one of its options" in refused(proc (d: JsonNode) =
      d["gear"]["d"]["lists"] = %*[{"id": "ch", "send": "pc", "options": [{"id": "a", "value": 1}]}]
      d["groups"] = %*{"g": {"sets": {"d": {"ch": "b"}}}})

  test "a page's own steps stay though only the encoder (or the editor's tabs) changes pages":
    let doc = %*{"icapn": 1, "pages": [{"id": "main"}, {"id": "fx", "do": [{"op": "turn", "gear": "d", "part": "on", "on": true}]}],
                 "gear": {"d": {"channel": 1, "toggles": [{"id": "on", "cc": 20}]}},
                 "controls": [{"kind": "switch", "index": 1, "page": "main", "on": {"press": [{"op": "toggle", "gear": "d", "part": "on"}]}},
                              {"kind": "switch", "index": 1, "page": "fx", "on": {"press": [{"op": "toggle", "gear": "d", "part": "on"}]}},
                              {"kind": "encoder", "turn": "page"}]}
    var chosen = false
    for st in lower(doc)["state"]:
      if st{"id"}.get_str == "pedal.page" and st{"chosen"}{"fx"} != nil: chosen = true
    check chosen

  test "a standard switch given another CC on the pedal reads back on its own gear":
    let doc = %*{"icapn": 1, "gear": {"amp": {"name": "Amp", "channel": 2, "toggles": [
                   {"id": "drive", "cc": 20}, {"id": "boost", "cc": 21}]}},
                 "controls": [
                   {"kind": "switch", "index": 1, "on": {"press": [{"op": "toggle", "gear": "amp", "part": "drive"}]}},
                   {"kind": "switch", "index": 2, "on": {"press": [{"op": "toggle", "gear": "amp", "part": "boost"}]}}]}
    let sp = split(doc, base_controls())
    var ctl = parse_json(sp.controls)
    check ctl["switches"][1]["cc"].get_int == 21
    ctl["switches"][1]["cc"] = %25                     # set on the pedal
    let back = merge($ctl, source_json(sp.source)).doc
    check back["gear"].len == 1                        # no new gear: the boost sends CC 25 now
    var ccs: seq[int]
    for t in back["gear"]["amp"]["toggles"]: ccs.add t["cc"].get_int
    check ccs == @[20, 25]
    check "\"boost\"" in $back["controls"][1]

  test "a slot with pages, relabeled on the pedal: only its first page's label changes":
    let doc = %*{"icapn": 1, "pages": [{"id": "a", "name": "A"}, {"id": "b", "name": "B"}],
                 "gear": {"x": {"channel": 1, "toggles": [{"id": "on", "cc": 20}, {"id": "t2", "cc": 21}]}},
                 "controls": [{"kind": "switch", "index": 1, "page": "a", "label": "DRV", "on": {"press": [{"op": "toggle", "gear": "x", "part": "on"}]}},
                              {"kind": "switch", "index": 1, "page": "b", "label": "DLY", "on": {"press": [{"op": "toggle", "gear": "x", "part": "t2"}]}}]}
    let sp = split(doc, base_controls())
    var labels: seq[string]
    for c in merge(sp.controls, source_json(sp.source)).doc["controls"]:
      if c{"kind"}.get_str == "switch" and c{"index"}.get_int == 1: labels.add c{"label"}.get_str
    check labels == @["DRV", "DLY"]                    # read back: each page's own
    var ctl = parse_json(sp.controls)
    ctl["switches"][0]["label"] = %"OD"                # relabeled on the pedal
    labels = @[]
    for c in merge($ctl, source_json(sp.source)).doc["controls"]:
      if c{"kind"}.get_str == "switch" and c{"index"}.get_int == 1: labels.add c{"label"}.get_str
    check labels == @["OD", "DLY"]

  test "a document with nothing advanced and no gear has no source or program":
    let doc = %*{"icapn": 1, "controls": [{"kind": "switch", "index": 2}]}
    let sp = split(doc, base_controls())
    check sp.source == "" and sp.program.len == 0
    var prev = base_controls()
    prev["switches"].elems[0] = %*{"label": "OLD", "advanced": true}
    check parse_json(split(doc, prev).controls)["switches"][0] == %*{"send_mode": "disabled"}   # not in it: nothing

  test "merge reads a pedal back as one document, finding gear by its numbers":
    let sp = split(rig(), base_controls())
    var ctl = parse_json(sp.controls)
    ctl["switches"][2]["label"] = %"SCN"                    # relabeled on the pedal
    let (back, dropped) = merge($ctl, source_json(sp.source), %*{"name": "Rig"})
    check dropped.len == 0
    check back["gear"].len == 3                             # drive, boost, wah (the push isn't in it: it sends nothing)
    var by_index: Table[string, JsonNode]
    for c in back["controls"]: by_index[c["kind"].get_str & $c{"index"}.get_int] = c
    check by_index["switch3"]["label"].get_str == "SCN" and by_index["switch3"].has_key("on")
    check by_index["switch1"] == rig()["controls"][0]       # advanced: as it was
    check by_index["switch2"] == %*{"kind": "switch", "index": 2}   # not in the rig: disabled, nothing to do
    check by_index["expression1"]["on"] == rig()["controls"][2]["on"]   # found the wah's knob
    check by_index["expression1"]{"pedal"} == nil     # calibration is the pedal's, not the rig's
    check by_index.get_or_default("encoder0"){"states"} == nil   # the push isn't in the rig: it sends nothing
    # and it splits to the same program (the new label changes only the hash)
    let sp2 = split(back, base_controls())
    check parse_json(sp2.controls)["switches"][1] == %*{"send_mode": "disabled", "cc": 2}
    check sp2.advanced == sp.advanced

  test "controls set up on the pedal come back on their own channels, and go again unchanged":
    let ctl = %*{"switches": [
        {"send_mode": "toggle", "channel": 5, "cc": 20, "color": 1, "off_level": 0},
        {"send_mode": "momentary", "channel": 12, "cc": 21},
        {"name": "3", "send_mode": "toggle", "channel": "default", "cc": 22}],   # an old record: channel 1, its name ignored
      "encoder": {"mode": "absolute", "channel": 7, "cc": 43, "min": 0, "max": 127},
      "expression": [{"mode": "continuous", "channel": 14, "cc": 25}]}
    let doc = merge($ctl, nil, %*{"name": "Rig"}).doc
    var channels: seq[int]
    for _, g in doc["gear"].pairs: channels.add g["channel"].get_int
    check 5 in channels and 12 in channels and 1 in channels and 7 in channels and 14 in channels
    let back = parse_json(split(doc, ctl).controls)
    check back["switches"][0]["channel"].get_int == 5 and back["switches"][0]["cc"].get_int == 20
    check back["switches"][1]["channel"].get_int == 12
    check back["switches"][2]["channel"].get_int == 1
    check back["encoder"]["channel"].get_int == 7
    check back["expression"][0]["channel"].get_int == 14
    let again = parse_json(split(merge($back, nil, %*{"name": "Rig"}).doc, back).controls)
    check again == back

  test "a jack's calibration stays on the pedal, standard or advanced":
    let ctl = %*{"switches": [], "expression": [{"mode": "continuous", "channel": 1, "cc": 25,
                                               "cal_min": 120, "cal_max": 3900}]}
    let back = merge($ctl, nil, %*{"log_midi": "in"}).doc
    check back["display"]["log_midi"].get_str == "in"
    for c in back["controls"]:
      check c{"pedal"}{"cal_min"} == nil and c{"pedal"}{"cal_max"} == nil
    var other_ctl = ctl.copy
    other_ctl["expression"][0]["cal_min"] = %300
    check parse_json(split(back, other_ctl).controls)["expression"][0]["cal_min"].get_int == 300
    for c in back["controls"]:
      if c["kind"].get_str == "expression" and c["index"].get_int == 1:
        c["on"]["change"].add c["on"]["change"][0].copy     # two knobs: the program runs it
    let adv = parse_json(split(back, other_ctl).controls)["expression"][0]
    check adv["advanced"].get_bool and adv["cal_min"].get_int == 300

  test "a jack or switch the rig doesn't use sends nothing, and comes back unused":
    let pedal = %*{"switches": [{"send_mode": "momentary", "cc": 2}],
                   "expression": [{"mode": "continuous", "channel": 1, "cc": 25, "cal_min": 120, "cal_max": 3900},
                                  {"mode": "momentary", "channel": 1, "cc": 26}]}
    let doc = %*{"icapn": 1, "controls": [{"kind": "expression", "index": 2}]}   # jack 2: mentioned, nothing to do
    let ctl = parse_json(split(doc, pedal).controls)
    check ctl["switches"][0]["send_mode"].get_str == "disabled"
    check ctl["expression"][0]["mode"].get_str == "disabled" and ctl["expression"][0]["cal_min"].get_int == 120
    check ctl["expression"][1]["mode"].get_str == "disabled" and ctl["expression"][1]["cc"].get_int == 26
    let back = merge($ctl, nil, nil).doc
    for c in back["controls"]:
      check c{"on"} == nil                                 # nothing bound
    check back{"gear"} == nil or back["gear"].len == 0

  test "a pedal's palette comes back with the rig, unless it's the default":
    let sp = split(rig(), base_controls())
    let src = source_json(sp.source)
    check merge(sp.controls, src, nil, %*{"colors": default_palette_colors()}).doc{"palette"} == nil
    var mine = default_palette_colors()
    mine.elems[0] = %"123456"
    let back = merge(sp.controls, src, nil, %*{"colors": mine}).doc
    check back["palette"][0].get_str == "123456"
    check "123456" in palette_for(back) and "123456" notin palette_for(rig())

  test "a standard switch comes back naming gear that has its CC":
    var doc = rig()
    doc["controls"].elems.delete 1
    let sp = split(doc, base_controls())
    let (back, _) = merge(sp.controls, source_json(sp.source))
    check back["controls"][0]["on"] == %*{"press": [{"op": "next", "gear": "pedal", "part": "sw1"}]}
    check back["controls"][0]["states"] == %*[
      {"id": "off", "name": "Off", "color": 3, "dim": true, "do": [{"op": "turn", "gear": "drive", "part": "on", "on": false}]},
      {"id": "on", "name": "On", "color": 3, "do": [{"op": "turn", "gear": "drive", "part": "on", "on": true}]}]
    check back["controls"][0]{"pedal"} == nil      # MIDI feedback is the drive's `follows`
    var ctl = parse_json(sp.controls)
    ctl["switches"][0]["cc"] = %22                          # changed on the pedal
    let (b2, _) = merge($ctl, source_json(sp.source))
    let g = b2["controls"][0]["states"][0]["do"][0]["gear"].get_str
    check g == "drive" and b2["gear"][g]["toggles"][0]["cc"].get_int == 22  # the drive's, sending 22 now
    # with no rig to say whose it was: new gear, named after its label
    let (b4, _) = merge($ctl, nil)
    let g4 = b4["controls"][0]["states"][0]["do"][0]["gear"].get_str
    check g4 == "drv" and b4["gear"][g4]["toggles"][0]["cc"].get_int == 22
    check b4["gear"][g4]["name"].get_str == "DRV"
    ctl["switches"][0].delete "label"
    let (b3, _) = merge($ctl, nil)
    let g3 = b3["controls"][0]["states"][0]["do"][0]["gear"].get_str
    check g3 == "cc_22" and b3["gear"][g3]["name"].get_str == "CC 22"     # no label: after its CC

  test "a switch with its CC disabled on the pedal: a toggle with no CC, and back the same":
    var doc = rig()
    doc["controls"].elems.delete 1
    var ctl = parse_json(split(doc, base_controls()).controls)
    ctl["switches"][0]["cc_enabled"] = %false                # turned off on the pedal
    let (back, _) = merge($ctl, nil)
    let g = back["controls"][0]["states"][0]["do"][0]["gear"].get_str
    check back["gear"][g]["toggles"][0]{"cc"} == nil
    let again = parse_json(split(back, ctl).controls)["switches"][0]   # against the pedal's config
    check not again["cc_enabled"].get_bool and again["send_mode"].get_str == "toggle"
    check again["cc"] == ctl["switches"][0]["cc"]          # the number it has, kept
    discard lower(back)                                     # (a toggle with no CC is fine)

  test "gear's on/off values, messages and following go to the pedal's own records, and back":
    let doc = parse_file(V1_EVAL_DIR / "gear-follows.doc.json")
    let sp = split(doc, base_controls())
    check sp.advanced == @["footswitch 3", "footswitch 4"]           # two messages on, choosing an option: the program's
    let ctl = parse_json(sp.controls)
    let s1 = ctl["switches"][0]
    check s1["on_value"].get_int == 100 and s1["off_value"].get_int == 10
    check s1["feedback_mode"].get_str == "midi" and s1["color"].get_int == 1
    let s2 = ctl["switches"][1]
    check s2["send_mode"].get_str == "momentary" and not s2["cc_enabled"].get_bool
    check s2["cc"].get_int == 2                              # the pedal's, kept
    check s2["on_messages"] == %*[{"type": "note_on", "channel": 3, "data1": 60, "data2": 127}]
    check s2["off_messages"] == %*[{"type": "note_off", "channel": 3, "data1": 60, "data2": 0}]
    check s2["feedback_mode"].get_str == "disabled"         # no light
    check ctl["switches"][2]["advanced"].get_bool and ctl["switches"][2]{"on_messages"} == nil
    check ctl["push"]["send_mode"].get_str == "momentary" and ctl["push"]["cc"].get_int == 40
    check ctl["push"]["channel"].get_int == 7
    let back = merge(sp.controls, source_json(sp.source)).doc
    for c in back["controls"]:
      check c{"pedal"} == nil
      if c["kind"].get_str == "switch" and c["index"].get_int in 1 .. 2:
        let g = c["states"][1]["do"][0]["gear"].get_str
        check back["gear"][g]["toggles"] == doc["gear"][g]["toggles"]       # found, not made
    check parse_json(split(back, parse_json(sp.controls)).controls) == ctl

  test "a toggle's Send MIDI steps are its record's messages, and a record's messages Send MIDI steps":
    # the pedal's own: a message each way (what its menus edit), on another channel
    var ctl = base_controls()
    ctl["switches"].elems[0] = %*{"send_mode": "toggle", "channel": 2, "cc": 20, "label": "Amp",
      "on_messages": [{"type": "cc", "channel": 5, "data1": 8, "data2": 1}],
      "off_messages": [{"type": "pc", "channel": 2, "data1": 6}]}
    let back = merge($ctl, nil).doc
    let t = back["gear"]["amp"]["toggles"][0]
    check t{"send_on"} == nil and t{"send_off"} == nil
    check t["do_on"] == %*[{"op": "send", "midi": [{"cc": 8, "value": 1}], "channel": 5}]
    check t["do_off"] == %*[{"op": "send", "midi": [{"pc": 6}]}]
    let sp = split(back, base_controls())
    check sp.advanced.len == 0
    let s1 = parse_json(sp.controls)["switches"][0]
    check s1["on_messages"] == ctl["switches"][0]["on_messages"] and s1["off_messages"] == ctl["switches"][0]["off_messages"]
    # anything more than sending is the program's: an If, another step
    var more = back.copy
    more["gear"]["fx"] = %*{"channel": 3, "toggles": [{"id": "on", "cc": 9}]}
    more["gear"]["amp"]["toggles"][0]["do_on"].add %*{"op": "turn", "gear": "fx", "part": "on", "on": true}
    check "footswitch 1" in split(more, base_controls()).advanced
    more = back.copy
    more["gear"]["amp"]["toggles"][0]["do_off"] = %*[{"op": "if", "cond": {"on": "amp", "part": "on"},
      "then": [{"op": "send", "midi": [{"pc": 6}]}]}]
    check "footswitch 1" in split(more, base_controls()).advanced

  test "a program's working memory is known from its header, and more than the pedal gives one is refused":
    # (A v0.2 tree, to reach the limit: a v1 document's memories alone fill the
    # program's 16 KB long before the 8 KB of memory; its timers could need more.)
    proc rig(n: int, timers = 0): JsonNode =
      var st = new_j_array()
      for i in 0 ..< n: st.add %*{"id": "m" & $i, "type": "bool", "default": false}
      var press = new_j_array()
      for i in 0 ..< timers: press.add %*{"op": "after", "timer": "t" & $i, "ms": 100, "do": []}
      %*{"icapn_dsl": "0.2", "device": {"name": "t"}, "state": st,
         "controls": [{"id": "s1", "kind": "switch", "index": 1, "on": {"press": press}}]}
    var b = compile(rig(100, 10)).bytes
    var p = Program.init(cast[ptr UncheckedArray[uint8]](b[0].addr), b.len)
    check p.verify == ""
    # each memory's value, each timer, the lists' own (memories, knobs, timers)
    check p.count(H_TIMERS) == 10 and p.working_memory == 4 * p.count(H_STATES) + 16 * 10 + 3 * 8
    for (n, timers) in [(2100, 0), (0, 600)]:
      b = compile(rig(n, timers)).bytes
      p = Program.init(cast[ptr UncheckedArray[uint8]](b[0].addr), b.len)
      check p.working_memory > WORKING_MEMORY_MAX and p.verify == "needs too much memory"
    # A header asking for more than anything allocates is refused before anything is.
    b = compile(rig(1)).bytes
    for (slot, v) in [(H_TIMERS, 30000), (H_TIMERS, -1), (H_PARAMS, 30000)]:
      var x = b
      x[2 * slot] = uint8(v and 0xFF)
      x[2 * slot + 1] = uint8((v shr 8) and 0xFF)
      let q = Program.init(cast[ptr UncheckedArray[uint8]](x[0].addr), x.len)
      check q.verify in ["needs too much memory", "bad counts", "table out of range"]

  test "a toggle sending more than one extra message either way is advanced, and comes back as it went":
    # A standard switch is what the pedal's menus edit: one extra message on and
    # one off (MAX_EXTRA_MESSAGES). More is the program's, and the config refuses it.
    let one = %*{"icapn": 1, "name": "Rig",
      "gear": {"amp": {"name": "Amp", "channel": 2, "toggles": [{"id": "on", "cc": 20,
                 "do_on": [{"op": "send", "midi": [{"pc": 5}]}], "do_off": [{"op": "send", "midi": [{"pc": 6}]}]}]}},
      "controls": [{"kind": "switch", "index": 1, "label": "Amp",
                    "on": {"press": [{"op": "toggle", "gear": "amp", "part": "on"}]},
                    "light": {"when": {"on": "amp", "part": "on"}, "color": 3}}]}
    check split(one, base_controls()).advanced.len == 0
    for (k, msgs) in [("do_on", %*[{"pc": 5}, {"cc": 7, "value": 90}]),
                      ("do_off", %*[{"pc": 6}, {"pc": 7}]),
                      ("do_on", %*[{"pc": 5}, {"note": 60}, {"cc": 1, "value": 2}])]:
      var doc = one.copy
      doc["gear"]["amp"]["toggles"][0][k] = %*[{"op": "send", "midi": msgs}]
      let sp = split(doc, base_controls())
      check sp.advanced == @["footswitch 1"]
      check sp.program.len > 0 and sp.source.len > 0
      let rec = parse_json(sp.controls)["switches"][0]
      check rec["advanced"].get_bool and rec{"on_messages"} == nil and rec{"off_messages"} == nil
      # what the pedal stores reads back (a blob holds only the record's label: no messages)
      var c = default_config()
      check load_config_blob(build_blob("{}", sp.controls, "{}", sp.source), c)
      check c.switches[0].advanced and c.switches[0].on_messages.len == 0
      # the editor reads the pedal back: the same document, and split again the same
      let back = merge(sp.controls, source_json(sp.source)).doc
      check back["gear"]["amp"] == doc["gear"]["amp"]
      check back["controls"][0] == doc["controls"][0]
      let again = split(back, base_controls())
      check again.advanced == @["footswitch 1"] and again.source == sp.source and again.program == sp.program
    # A config with a record sending more is refused whole (none can be made by
    # `split`, the pedal's menus or the editor), as are a page's records.
    var c = default_config()
    c.switches[0].send_mode = SEND_TOGGLE
    c.switches[0].on_messages = @[program_change(1, 5)]
    c.switches[0].off_messages = @[program_change(1, 6)]
    check config_blob_valid(config_blob(c))
    c.switches[0].on_messages.add program_change(1, 7)
    check not config_blob_valid(config_blob(c))
    var d = default_config()
    check load_config_blob(config_blob(c), d) == false and d.switches[0].on_messages.len == 0
    c.switches[0].on_messages.set_len 1
    discard c.add_page("Two")
    c.pages[1].switches[0].send_mode = SEND_TOGGLE
    c.pages[1].switches[0].off_messages = @[program_change(1, 6), program_change(1, 8)]
    check c.switches[0].paged and not config_blob_valid(config_blob(c))

  test "Send MIDI goes on the step's channel; only a gear's own steps may leave it to the gear":
    var doc = %*{"icapn": 1,
      "gear": {"amp": {"channel": 2, "toggles": [{"id": "on", "cc": 21,
                 "do_on": [{"op": "send", "midi": [{"pc": 5}]}, {"op": "send", "midi": [{"note": 60}], "channel": 9}]}],
                       "lists": [{"id": "ch", "send": "pc", "options": [{"id": "a", "value": 0,
                         "do": [{"op": "send", "midi": [{"cc": 9, "value": 3}]}]}, {"id": "b", "value": 1}]}]}},
      "controls": [{"kind": "switch", "index": 1, "on": {"press": [
        {"op": "toggle", "gear": "amp", "part": "on"},
        {"op": "send", "midi": [{"cc": 30, "value": 127}, {"note_off": 61}], "channel": 4}]}},
                   {"kind": "switch", "index": 2, "on": {"press": [{"op": "pick", "gear": "amp", "part": "ch", "option": "a"}]}}]}
    var bytes = compile(lower(doc)).bytes
    let prog = Program.init(cast[ptr UncheckedArray[uint8]](bytes[0].addr), bytes.len)
    check prog.verify == ""
    var rt = Runtime.init(prog)
    rt.switch_event(rt.control_at(CK_SWITCH, 1), EV_PRESS)
    check rt.sent.map_it(it.midi_str) == @["cc ch2 cc21 127", "pc ch2 prog5", "note ch9 n60 127",
                                          "cc ch4 cc30 127", "note ch4 n61 0"]
    rt.sent.set_len 0
    rt.switch_event(rt.control_at(CK_SWITCH, 2), EV_PRESS)
    check rt.sent.map_it(it.midi_str) == @["pc ch2 prog0", "cc ch2 cc9 3"]
    var bad = doc.copy
    bad["controls"][0]["on"]["press"][1].delete "channel"
    check "needs a channel" in refusal(bad)
    bad = doc.copy
    bad["gear"]["amp"]["toggles"][0]["send_on"] = %*[{"pc": 3}]
    check "`send_on`, which is gone" in refusal(bad)

  test "records say nothing of where they send; an old record's `output` is ignored":
    var doc = rig()
    doc["controls"][1]["on"]["press"].elems.set_len(1)     # switch 3 toggles the boost alone
    let sp = split(doc, base_controls())
    check sp.advanced.len == 0
    let ctl = parse_json(sp.controls)
    for s in ctl["switches"]: check s{"output"} == nil
    check ctl["expression"][0]{"output"} == nil
    var old = ctl.copy
    old["switches"][2]["output"] = %"usb"
    let back = merge($old, nil).doc
    for _, g in back["gear"]: check g{"output"} == nil
    check parse_json(split(back, ctl).controls)["switches"][2] == ctl["switches"][2]

  test "start steps on gear are the boot message when they're plain":
    let doc = %*{"icapn": 1,
      "gear": {"daw": {"channel": 1, "actions": [{"id": "go", "send": [{"cc": 9, "value": 1}]}]}},
      "start": [{"op": "trigger", "gear": "daw", "part": "go"}]}
    let sp = split(doc, base_controls())
    check sp.boot_message != ""

  test "gear that follows with no light is the program's; a pedal switching followed gear is MIDI feedback":
    var doc = parse_file(V1_EVAL_DIR / "gear-follows.doc.json")
    doc["controls"][0].delete "light"
    check "footswitch 1" in split(doc, base_controls()).advanced
    doc = %*{"icapn": 1, "gear": {"fx": {"channel": 2, "toggles": [{"id": "on", "cc": 30}], "follows": true}},
             "controls": [{"kind": "expression", "index": 1, "on": {"press": [{"op": "toggle", "gear": "fx", "part": "on"}]}}]}
    let ex = parse_json(split(doc, base_controls()).controls)["expression"][0]
    check ex["mode"].get_str == "toggle" and ex["feedback_mode"].get_str == "midi"
    check ex["cal_min"].get_int == 12                        # the jack's calibration stays

  test "a switch made standard on the pedal drops out of the document":
    let sp = split(rig(), base_controls())
    var ctl = parse_json(sp.controls)
    ctl["switches"].elems[2] = %*{"send_mode": "toggle", "cc": 3}
    let (back, dropped) = merge($ctl, source_json(sp.source))
    check dropped == @["footswitch 3"]

  test "two standard switches on one gear's toggles, and back as the same parts":
    let doc = %*{"icapn": 1, "name": "Rig",
      "gear": {"fx": {"name": "FX", "channel": 2, "toggles": [{"id": "chorus", "name": "Chorus", "cc": 20},
                                                             {"id": "delay", "name": "Delay", "cc": 21}]}},
      "controls": [
        {"kind": "switch", "index": 1, "on": {"press": [{"op": "toggle", "gear": "fx", "part": "chorus"}]},
         "light": {"when": {"on": "fx", "part": "chorus"}, "color": 3}},
        {"kind": "switch", "index": 2, "on": {"press": [{"op": "toggle", "gear": "fx", "part": "delay"}]},
         "light": {"when": {"on": "fx", "part": "delay"}, "color": 4}}]}
    let sp = split(doc, base_controls())
    check sp.advanced.len == 0
    let ctl = parse_json(sp.controls)
    check ctl["switches"][0]["cc"].get_int == 20 and ctl["switches"][1]["cc"].get_int == 21
    let back = merge(sp.controls, source_json(sp.source)).doc
    check back["gear"]["fx"] == doc["gear"]["fx"]                # found, not made
    for k, t in ["chorus", "delay"]:
      check back["controls"][k]["states"][1]["do"] == %*[{"op": "turn", "gear": "fx", "part": t, "on": true}]
      check back["controls"][k]["on"] == %*{"press": [{"op": "next", "gear": "pedal", "part": "sw" & $(k + 1)}]}

  test "a switch on the Pedal's memory is advanced: the pedal's own records send":
    let doc = %*{"icapn": 1, "name": "Rig",
      "gear": {"pedal": {"toggles": [{"id": "armed"}]}},
      "controls": [{"kind": "switch", "index": 1, "on": {"press": [{"op": "toggle", "gear": "pedal", "part": "armed"}]},
                    "light": {"when": {"on": "pedal", "part": "armed"}, "color": 3}}]}
    check split(doc, base_controls()).advanced == @["footswitch 1"]

  test "the encoder's and a pedal's ranges: the knob's own unless they say; they go and come back":
    var doc = %*{"icapn": 1, "name": "Rig",
      "gear": {"amp": {"name": "Amp", "channel": 1, "knobs": [{"id": "vol", "name": "Volume", "cc": 7, "min": 20, "max": 100},
                                                               {"id": "wah", "name": "Wah", "cc": 8, "min": 10, "max": 90}]}},
      "controls": [{"kind": "encoder", "turn": "midi", "knob": {"gear": "amp", "part": "vol"}},
                   {"kind": "expression", "index": 1,
                    "on": {"change": [{"op": "knob", "gear": "amp", "part": "wah", "value": {"input": "position"}}]}}]}
    let sp = split(doc, base_controls())
    check sp.advanced.len == 0
    let ctl = parse_json(sp.controls)
    check ctl["encoder"]["min"].get_int == 20 and ctl["encoder"]["max"].get_int == 100
    check ctl["expression"][0]["min"].get_int == 10 and ctl["expression"][0]["max"].get_int == 90
    let back = merge(sp.controls, source_json(sp.source)).doc
    for c in back["controls"]: check c{"range"} == nil           # the knob's: no writing down
    doc["controls"][0]["range"] = %*[30, 40]
    let ctl2 = parse_json(split(doc, base_controls()).controls)
    check ctl2["encoder"]["min"].get_int == 30 and ctl2["encoder"]["max"].get_int == 40
    doc["controls"][0]["range"] = %*[0, 127]                    # past the knob's
    expect LowerError: discard lower(doc)
    # the program sweeps an expression pedal over its knob's range
    doc["controls"][0]["range"] = %*[30, 40]
    doc["controls"][1]["on"]["change"].add %*{"op": "knob", "gear": "amp", "part": "wah", "value": 5}
    var (bytes, _) = compile(lower(doc))
    var pl = Player.init(load(bytes), switches = 10, pedals = 2)
    pl.expression_input(0, 0)                                    # (the first reading: no move)
    pl.expression_input(0, 127)
    check pl.take_midi().map_it(it.data2) == @[90'u8, 10]        # toe: the top, then 5 clamped up

  test "a merge-made toggle is the gear's `on`":
    let ctl = %*{"switches": [{"send_mode": "toggle", "channel": 5, "cc": 20}]}
    let doc = merge($ctl, nil, %*{"name": "Rig"}).doc
    for _, g in doc["gear"].pairs: check g["toggles"][0]["id"].get_str == "on"
    check doc["controls"][0]["states"][1]["do"][0]["part"].get_str == "on"

  test "a document of another version, and the pedal's own names, are refused, saying why":
    for v in [%0, %2, %"1"]:
      var old = rig()
      old["icapn"] = v
      check OLD_FORMAT in version_error(old)
      try:
        discard lower(old)
        check false
      except LowerError as e: check OLD_FORMAT in e.msg
      try:
        discard merge($base_controls(), old)
        check false
      except ValueError as e: check OLD_FORMAT in e.msg
    var none = rig()
    none.delete "icapn"
    check "not an iCap'n document" in version_error(none)
    check version_error(rig()) == ""
    var mine = rig()
    mine["gear"]["pedal"] = %*{"name": "Pedal", "channel": 1, "toggles": [{"id": "on", "cc": 30}]}
    expect LowerError: discard lower(mine)                       # `pedal.page` is the pedal's
    mine = rig()
    mine["gear"]["boost"]["knobs"] = %*[{"id": "on", "cc": 31}]  # a part id twice
    expect LowerError: discard lower(mine)

  test "the demo pedal and the band rig fit":
    for f in ["demo-pedal.json", "band-rig.json", "snapshot-groups.json"]:
      let sp = split(parse_file(EVAL_DIR / ".." / ".." / "examples" / f), base_controls())
      check sp.source.len < 12_000
      check load(sp.program).verify == ""

  test "the source hash is standard FNV-1a (and the browser computes the same)":
    check fnv1a("a") == 0xE40C292C'u32
    check fnv1a("foobar") == 0xBF9CF968'u32

suite "a program replaced live":
  proc tree(states: JsonNode,
            s2 = %*[{"op": "set", "target": "n", "value": 7}, {"op": "set", "target": "m", "value": "z"}]): JsonNode =
    %*{"icapn_dsl": "0.2", "device": {"name": "t"}, "state": states,
       "controls": [
         {"id": "s1", "kind": "switch", "index": 1, "on": {"press": [{"op": "toggle", "target": "a"}]}},
         {"id": "s2", "kind": "switch", "index": 2, "on": {"press": s2}}]}

  proc state_named(rt: Runtime, id: string): int =
    for s in 0 ..< rt.prog.count(H_STATES):
      if rt.prog.str(rt.prog.state_id(s)) == id: return rt.value(s)
    -1

  test "memories are kept by id, options by name; new ones start fresh, removed ones go":
    let old_states = %*[{"id": "a", "type": "bool"}, {"id": "n", "type": "int", "min": 0, "max": 10},
                        {"id": "m", "type": "enum", "values": ["x", "y", "z"], "default": "x"},
                        {"id": "gone", "type": "bool"}]
    var (b1, _) = compile(tree(old_states))
    var old = Runtime.init(load(b1))
    for c in [0, 1]: old.switch_event(c, EV_PRESS)       # a on, n 7, m z
    check old.state_named("a") == 1 and old.state_named("n") == 7 and old.state_named("m") == 2
    let kept = old.keep
    check kept.memories.len == 6          # (and the rig's tempo, with the one it started from)
    # The new program: m's options reordered and one added, n's range narrower,
    # a memory added and one removed.
    let new_states = %*[{"id": "fresh", "type": "int", "min": 0, "max": 5, "default": 3},
                        {"id": "m", "type": "enum", "values": ["w", "z", "x"], "default": "w"},
                        {"id": "n", "type": "int", "min": 0, "max": 5},
                        {"id": "a", "type": "bool"}]
    var (b2, _) = compile(tree(new_states))
    var rt = Runtime.init(load(b2))
    rt.restore(kept)
    check rt.state_named("a") == 1
    check rt.state_named("n") == 5                       # clamped to the new range
    check rt.state_named("m") == 1                       # "z", wherever it is now
    check rt.state_named("fresh") == 3                   # new: its start value
    check old.keep(changed = true).memories.len == 3     # (what's off its start value)

  test "a memory whose type changed, or whose option is gone, starts fresh":
    var (b1, _) = compile(tree(%*[{"id": "a", "type": "bool"}, {"id": "n", "type": "int", "min": 0, "max": 10},
                                  {"id": "m", "type": "enum", "values": ["x", "y", "z"]}]))
    var old = Runtime.init(load(b1))
    old.switch_event(1, EV_PRESS)                        # n 7, m z
    old.switch_event(0, EV_PRESS)                        # a on
    var (b2, _) = compile(tree(%*[{"id": "a", "type": "bool"}, {"id": "n", "type": "bool"},
                                  {"id": "m", "type": "enum", "values": ["x", "y"]}],
                               %*[{"op": "toggle", "target": "n"}]))
    var rt = Runtime.init(load(b2))
    rt.restore(old.keep)
    check rt.state_named("n") == 0 and rt.state_named("m") == 0
    check rt.state_named("a") == 1

suite "editing knobs from the footswitches":
  const STD10 = @[@[0, 1, 2, 3, 4], @[5, 6, 7, 8, 9]]
  const DIY8 = @[@[0, 1, 2, 3], @[4, 5, 6, 7]]

  proc sane(rows: seq[seq[int]], held, n: int) =
    let l = knob_layout(rows, held, n)
    var used = @[held]
    check l.down >= 0 and l.up >= 0
    for s in @[l.down, l.up] & l.knobs:
      check s notin used
      used.add s
    check l.knobs.len == (if n >= 2: n else: 0)

  test "the arrows are the nearest row's right end, or its left end when the held switch is there":
    for held in 0 .. 9:
      for n in 1 .. EDIT_KNOBS_MAX: sane(STD10, held, n)   # all seven: every switch but it and the arrows
    check knob_layout(STD10, 2, 1) == KnobLayout(down: 8, up: 9)
    check knob_layout(STD10, 2, 3) == KnobLayout(down: 8, up: 9, knobs: @[5, 6, 7])
    check knob_layout(STD10, 7, 2) == KnobLayout(down: 8, up: 9, knobs: @[5, 6])  # beside the arrows, skipping the held one
    check knob_layout(STD10, 7, 3) == KnobLayout(down: 8, up: 9, knobs: @[2, 3, 4])  # no room there: together on the far row
    check knob_layout(STD10, 8, 2) == KnobLayout(down: 5, up: 6, knobs: @[7, 9])
    check knob_layout(STD10, 9, 3) == KnobLayout(down: 5, up: 6, knobs: @[0, 1, 2])  # together on the far row
    check knob_layout(STD10, 8, 3) == KnobLayout(down: 5, up: 6, knobs: @[0, 1, 2])
    check knob_layout(STD10, 9, 2) == KnobLayout(down: 5, up: 6, knobs: @[7, 8])   # room beside the arrows
    for held in 0 .. 7:
      for n in 1 .. 5: sane(DIY8, held, n)
    check knob_layout(STD10, 2, 7) == KnobLayout(down: 8, up: 9, knobs: @[0, 1, 3, 4, 5, 6, 7])  # split over both rows
    check knob_layout(STD10, 9, 7) == KnobLayout(down: 5, up: 6, knobs: @[0, 1, 2, 3, 4, 7, 8])
    check knob_layout(DIY8, 0, 2) == KnobLayout(down: 6, up: 7, knobs: @[4, 5])
    check knob_layout(DIY8, 7, 3) == KnobLayout(down: 4, up: 5, knobs: @[0, 1, 2])
    check knob_layout(@[@[0, 1], @[2, 3, 4, 5]], 5, 3) == KnobLayout(down: 2, up: 3, knobs: @[0, 1, 4])  # no one row fits: split

  test "too few switches: the encoder edits":
    check knob_layout(@[@[0, 1]], 0, 1) == KnobLayout(down: -1, up: -1)
    check knob_layout(@[@[0, 1, 2]], 0, 1) == KnobLayout(down: 1, up: 2)
    check knob_layout(@[@[0, 1, 2]], 1, 1).down == -1      # no two free side by side at an end
    check knob_layout(@[@[0, 1, 2, 3]], 0, 2) == KnobLayout(down: 2, up: 3)  # no room for both knobs: none
    check knob_layout(@[@[0, 1, 2, 3, 4]], 0, 2) == KnobLayout(down: 3, up: 4, knobs: @[1, 2])

  test "a knob's name on its switch is as much as fits":
    let chars = proc (s: string): int = 7 * s.len
    check fit_name("Feedback", 30, chars) == "FEED"
    check fit_name("Mix", 30, chars) == "MIX"
    check fit_name("Low cut", 40, chars) == "LOW"
    check fit_name("", 30, chars) == ""

  proc knobs_doc(): JsonNode =
    %*{"icapn": 1,
       "gear": {"dly": {"name": "Delay", "channel": 2, "toggles": [{"id": "on", "cc": 20}],
                        "knobs": [{"id": "mix", "name": "Mix", "cc": 30},
                                  {"id": "time", "name": "Time", "cc": 31},
                                  {"id": "fb", "name": "Feedback", "cc": 32}]},
                "drv": {"name": "Drive", "channel": 1, "toggles": [{"id": "on", "cc": 21}]}},
       "controls": [
         {"kind": "switch", "index": 1, "on": {"press": [{"op": "toggle", "gear": "drv", "part": "on"}]}},
         {"kind": "switch", "index": 3, "on": {"press": [{"op": "toggle", "gear": "dly", "part": "on"}]},
          "light": {"when": {"on": "dly", "part": "on"}, "color": 1},
          "edit_knobs": [{"gear": "dly", "part": "mix"}, {"gear": "dly", "part": "time"},
                         {"gear": "dly", "part": "fb"}]},
         {"kind": "switch", "index": 7, "on": {"press": [{"op": "toggle", "gear": "drv", "part": "on"}]}}]}

  proc editing_player(): (Player, int64) =
    ## Switch 3 held until it edits the delay's knobs; returns when it is.
    let sp = split(knobs_doc(), nil)
    var pl = Player.init(load(sp.program), switches = 10, pedals = 2, rows = STD10)
    pl.switch_edge(2, true, 0)
    let t = int64(pl.rt.prog.hdr(H_HOLD_MS)) + 10
    pl.tick(t)
    pl.switch_edge(2, false, t + 10)
    discard pl.take_midi()
    (pl, t + 10)

  proc ccs(pl: var Player): seq[(int, int)] =
    for m in pl.take_midi():
      if m.kind == MIDI_CC: result.add (int(m.data1), int(m.data2))

  test "holding the switch edits its knobs: arrows step the selected one, a knob's switch picks it":
    var (pl, t) = editing_player()
    check pl.knob_editing and pl.edit_sw == 2
    check pl.layout == KnobLayout(down: 8, up: 9, knobs: @[5, 6, 7])
    check pl.edit_role(9) == (KR_UP, -1) and pl.edit_role(6) == (KR_KNOB, 1) and pl.edit_role(0) == (KR_NONE, -1)
    let mix0 = pl.rt.edit_info(0).value
    pl.switch_edge(9, true, t + 100)                       # up
    check pl.ccs == @[(30, mix0 + 1)]
    pl.switch_edge(9, false, t + 150)
    pl.switch_edge(6, true, t + 200)                       # the time knob
    pl.switch_edge(6, false, t + 250)
    check pl.rt.edit_knob == 1 and pl.ccs.len == 0
    pl.switch_edge(8, true, t + 300)                       # down
    pl.switch_edge(8, false, t + 350)
    check pl.ccs == @[(31, pl.rt.edit_info(1).value)]
    check pl.rt.edit_info(0).gear == "Delay" and pl.rt.edit_info(2).name == "Feedback"

  test "seven knobs: a switch each, all of them picked and stepped":
    var d = knobs_doc()
    for i in 4 .. 7: d["gear"]["dly"]["knobs"].add %*{"id": "k" & $i, "name": "Knob " & $i, "cc": 30 + i - 1}
    var ek = new_jarray()
    for k in d["gear"]["dly"]["knobs"]: ek.add %*{"gear": "dly", "part": k["id"]}
    d["controls"][1]["edit_knobs"] = ek
    check ek.len == EDIT_KNOBS_MAX
    var pl = Player.init(load(split(d, nil).program), switches = 10, pedals = 2, rows = STD10)
    pl.switch_edge(2, true, 0)
    let t = int64(pl.rt.prog.hdr(H_HOLD_MS)) + 10
    pl.tick(t)
    pl.switch_edge(2, false, t + 10)
    discard pl.take_midi()
    check pl.knob_editing and pl.layout.knobs == @[0, 1, 3, 4, 5, 6, 7]
    for k, sw in pl.layout.knobs:
      check pl.edit_role(sw) == (KR_KNOB, k)
      let at = t + 100 + 200 * k
      pl.switch_edge(sw, true, at); pl.switch_edge(sw, false, at + 50)
      check pl.rt.edit_knob == k
      pl.switch_edge(9, true, at + 100); pl.switch_edge(9, false, at + 150)   # up
      check pl.ccs == @[(30 + k, pl.rt.edit_info(k).value)]
    d["gear"]["dly"]["knobs"].add %*{"id": "k8", "name": "Knob 8", "cc": 37}
    d["controls"][1]["edit_knobs"].add %*{"gear": "dly", "part": "k8"}
    try:
      discard split(d, nil)
      check false                                            # an eighth: refused
    except LowerError as e:
      check "up to 7" in e.msg

  test "the rig can place the arrows and the knobs' switches; the board's places fill the rest":
    check arranged(STD10, 2, 3, (-1, -1), @[-1, -1, -1]) == knob_layout(STD10, 2, 3)   # nothing given
    check arranged(STD10, 2, 3, (0, 1), @[9, 8, 7]) == KnobLayout(down: 0, up: 1, knobs: @[9, 8, 7])
    check arranged(STD10, 2, 3, (-1, -1), @[9, -1, -1]) == KnobLayout(down: 8, up: 0, knobs: @[9, 6, 7])  # 9 taken: up the first free
    check arranged(STD10, 2, 2, (2, 3), @[-1, -1]) == KnobLayout(down: 8, up: 3, knobs: @[6, 7])  # the held switch isn't a place
    check arranged(STD10, 2, 2, (30, 9), @[-1, -1]).up == 9 and arranged(STD10, 2, 2, (30, 9), @[-1, -1]).down == 8  # not on the board
    check arranged(@[@[0, 1, 2]], 0, 2, (1, 2), @[-1, -1]) == KnobLayout(down: 1, up: 2)   # no room for both knobs: none
    var d = knobs_doc()
    d["controls"][1]["edit_arrows"] = %*[1, 2]
    d["controls"][1]["edit_knobs"][0]["switch"] = %10
    var pl = Player.init(load(split(d, nil).program), switches = 10, pedals = 2, rows = STD10)
    pl.switch_edge(2, true, 0)
    pl.tick(int64(pl.rt.prog.hdr(H_HOLD_MS)) + 10)
    check pl.knob_editing and pl.layout.down == 0 and pl.layout.up == 1 and pl.layout.knobs[0] == 9
    check pl.edit_role(9) == (KR_KNOB, 0) and pl.edit_role(0) == (KR_DOWN, -1)
    d["controls"][1]["edit_arrows"] = %*[1]
    expect LowerError: discard split(d, nil)

  test "a knob's switch: its name less the words they all share, or its own; its color, or its own":
    var d = knobs_doc()
    d["gear"]["dly"]["knobs"][0]["name"] = %"Muff - Tone"
    d["gear"]["dly"]["knobs"][1]["name"] = %"Muff - Level"
    d["gear"]["dly"]["knobs"][2]["name"] = %"Muff - Gain"
    d["controls"][1]["edit_knobs"][2]["label"] = %"DIRT"
    d["controls"][1]["edit_knobs"][1]["color"] = %1            # a color of its own (palette 1)
    var pl = Player.init(load(split(d, nil).program), switches = 10, pedals = 2, rows = STD10)
    pl.switch_edge(2, true, 0)
    pl.tick(int64(pl.rt.prog.hdr(H_HOLD_MS)) + 10)
    check pl.knob_editing
    check [pl.rt.edit_info(0).short, pl.rt.edit_info(1).short, pl.rt.edit_info(2).short] == ["Tone", "Level", "DIRT"]
    check pl.rt.edit_info(0).name == "Muff - Tone" and pl.rt.edit_info(2).name == "Muff - Gain"  # the panel's: whole
    check pl.knob_color(1) == 0xFF2B2B and pl.knob_color(0) == knob_rgb(0) and pl.knob_color(2) == knob_rgb(2)
    check pl.edit_rgb(pl.layout.knobs[1], 0) == 0xFF2B2B
    check knob_shorts(@["Level - TS", "Level - Muff"]) == @["TS", "Muff"]
    check knob_shorts(@["Mix", "Time"]) == @["Mix", "Time"] and knob_shorts(@["Muff Tone"]) == @["Muff Tone"]
    check knob_shorts(@["Delay Mix", "Delay"]) == @["Mix", "Delay"]   # each keeps a word: its own
    # Two starting with the same word (a label cut to fit shows that): the word only it has.
    check knob_shorts(@["TS Level", "TS Gain", "TS Tone", "Muff Level"]) == @["TS Level", "Gain", "Tone", "Muff Level"]
    check knob_shorts(@["TS Gain", "TS Tone"]) == @["Gain", "Tone"]   # (the common head, as before)
    check knob_shorts(@["Amp Bass", "Amp Treble", "Cab Mix"]) == @["Bass", "Treble", "Cab Mix"]

  test "each knob's switch has its knob's color: the selected one full, the others dim":
    for k in 0 ..< KNOB_RGBS.len: check knob_rgb(k) == KNOB_RGBS[k]     # in order from the first knob
    check knob_rgb(KNOB_RGBS.len) == KNOB_RGBS[0] and knob_rgb(KNOB_RGBS.len + 2) == KNOB_RGBS[2] # then cycled
    for i in 0 ..< KNOB_RGBS.len:
      check KNOB_RGBS[i] notin [ARROW_RGB, 0xD93B3B]                   # never the arrows' blue or Done's red
      for j in 0 ..< i: check KNOB_RGBS[i] != KNOB_RGBS[j]
    var (pl, t) = editing_player()
    let first = [pl.edit_rgb(5, t), pl.edit_rgb(6, t), pl.edit_rgb(7, t)]
    check first == [knob_rgb(0), knob_rgb(1), knob_rgb(2)]
    check pl.edit_rgb(8, t) == ARROW_RGB and pl.edit_rgb(9, t) == ARROW_RGB and pl.edit_rgb(0, t) == 0
    check pl.edit_led(5, t) == led_of(rgb_color(knob_rgb(0)), 100)     # the selected knob: full
    check pl.edit_led(6, t) == led_of(rgb_color(knob_rgb(1)), KNOB_DIM_LEVEL) # the others: dim (5 %)
    check pl.edit_led(7, t) == led_of(rgb_color(knob_rgb(2)), KNOB_DIM_LEVEL)
    pl.switch_edge(6, true, t + 100)                                   # pick the second knob
    pl.switch_edge(6, false, t + 150)
    check pl.edit_led(6, t + 200) == led_of(rgb_color(knob_rgb(1)), 100)
    check pl.edit_led(5, t + 200) == led_of(rgb_color(knob_rgb(0)), KNOB_DIM_LEVEL)
    check [pl.edit_rgb(5, t), pl.edit_rgb(6, t), pl.edit_rgb(7, t)] == first   # picking keeps the colors
    var (again, t2) = editing_player()                                 # the same rig: the same colors
    check [again.edit_rgb(5, t2), again.edit_rgb(6, t2), again.edit_rgb(7, t2)] == first

  test "the arrows stay steady over the blink; only the held switch blinks":
    var (pl, t) = editing_player()
    var held_seen: seq[int]
    for k in 0 ..< 8:                                   # four blink periods
      let now = t + int64(k * EDIT_BLINK_MS div 2 + 7)
      check pl.edit_rgb(8, now) == ARROW_RGB and pl.edit_rgb(9, now) == ARROW_RGB
      check pl.edit_led(8, now) == pl.edit_led(8, t) and pl.edit_led(9, now) == pl.edit_led(9, t)
      held_seen.add pl.edit_rgb(2, now)
    check 0 in held_seen and held_seen.any_it(it != 0)   # the held switch does blink

  test "a hold toward knob editing shows, in the switch's color lit; other holds don't":
    let sp = split(knobs_doc(), nil)
    var pl = Player.init(load(sp.program), switches = 10, pedals = 2, rows = STD10)
    let hold = int64(pl.hold_ms)
    check pl.edit_hold().sw == -1
    pl.switch_edge(0, true, 100)                        # no knobs: never
    pl.tick(100 + hold div 2)
    check pl.edit_hold().sw == -1
    pl.switch_edge(0, false, 100 + hold div 2)
    pl.switch_edge(2, true, 1000)                       # the delay's knobs: from the press
    pl.tick(1000 + hold div 2)
    let h = pl.edit_hold()
    check h.sw == 2 and h.since == 1000
    check h.look >= 0 and look_level(h.look) == 100 and look_rgb(h.look) != 0   # lit, though it isn't now
    pl.switch_edge(2, false, 1000 + hold div 2)         # let go early: gone, and no editing
    check pl.edit_hold().sw == -1 and not pl.knob_editing
    pl.tick(1000 + hold + 50)
    check not pl.knob_editing
    pl.switch_edge(2, true, 5000)                       # held through: editing, the ring gone
    pl.tick(5000 + hold + 10)
    check pl.knob_editing and pl.edit_hold().sw == -1

  test "a held arrow repeats, faster the longer it's held, and stops at the end":
    var (pl, t) = editing_player()
    let start = pl.rt.edit_info(0).value
    pl.switch_edge(9, true, t)
    pl.tick(t + REPEAT_DELAY_MS - 1)
    check pl.ccs.len == 1                                   # the press's step only
    pl.tick(t + 1000)
    let slow = pl.ccs.len
    check slow == (1000 - REPEAT_DELAY_MS) div REPEAT_SLOW_MS + 1
    pl.tick(t + 2000)
    let fast = pl.ccs.len
    check fast > (2000 - 1000) div REPEAT_SLOW_MS * 2       # faster now
    pl.tick(t + 8000)
    discard pl.ccs
    check pl.rt.edit_info(0).value == 127                   # clamped
    pl.switch_edge(9, false, t + 8000)
    pl.tick(t + 8500)
    check pl.ccs.len == 0
    # from the bottom to the top held: about 5 s
    var (p2, t2) = editing_player()
    for _ in 0 .. 140:
      p2.switch_edge(8, true, t2); p2.switch_edge(8, false, t2)
    discard p2.ccs
    p2.switch_edge(9, true, t2)
    var at = t2
    while p2.rt.edit_info(0).value < 127: at += 10; p2.tick(at)
    check at - t2 in 4000'i64 .. 5500'i64
    check start >= 0

  test "other switches do nothing while editing; a release whose press came first still goes out":
    let sp = split(knobs_doc(), nil)
    var pl = Player.init(load(sp.program), switches = 10, pedals = 2, rows = STD10)
    pl.switch_edge(0, true, 0)                             # drive on, held down
    pl.switch_edge(2, true, 10)
    let t = int64(pl.rt.prog.hdr(H_HOLD_MS)) + 20
    pl.tick(t)
    pl.switch_edge(2, false, t)
    check pl.knob_editing
    discard pl.take_midi()
    pl.switch_edge(0, false, t + 10)                       # its release: the program's, as ever
    check not pl.edit_owns(0, false)
    pl.switch_edge(4, true, t + 20); pl.switch_edge(4, false, t + 30)   # nothing there
    pl.switch_edge(0, true, t + 40); pl.switch_edge(0, false, t + 50)   # drive: inert while editing
    check pl.take_midi().len == 0

  test "tapping the blinking switch finishes; so does a minute without input":
    var (pl, t) = editing_player()
    pl.switch_edge(2, true, t + 100)
    check not pl.knob_editing
    pl.switch_edge(2, false, t + 150)
    check pl.take_midi().len == 0                          # the tap only finished
    var (p2, t2) = editing_player()
    p2.switch_edge(9, true, t2 + 1000); p2.switch_edge(9, false, t2 + 1050)
    p2.tick(t2 + 1000 + EDIT_TIMEOUT_MS - 10)
    check p2.knob_editing
    p2.encoder_rotate(1)                                   # the encoder counts too
    p2.tick(t2 + 1000 + EDIT_TIMEOUT_MS + 5000)
    check p2.knob_editing
    p2.tick(t2 + 1000 + 2 * EDIT_TIMEOUT_MS)
    check not p2.knob_editing
    check p2.next_due < 0 or p2.next_due > t2 + 1000 + 2 * EDIT_TIMEOUT_MS

  test "a page change ends the editing: the editor's page tab, or a step going to a page":
    # Switch 3 edits its knobs on Main; on Effects it does something else.
    var d = knobs_doc()
    d["pages"] = %*[{"id": "main", "name": "Main"}, {"id": "fx", "name": "Effects"}]
    d["controls"][1]["page"] = %"main"
    d["controls"].add %*{"kind": "switch", "index": 3, "page": "fx",
                         "on": {"press": [{"op": "toggle", "gear": "drv", "part": "on"}]}}
    d["on_midi"] = %*[{"event": "pc", "cases": [{"do": [{"op": "pick", "gear": "pedal", "part": "page", "option": "fx"}]}]}]
    proc editing(d: JsonNode): (Player, int64) =
      var pl = Player.init(load(split(d, nil).program), switches = 10, pedals = 2, rows = STD10)
      pl.switch_edge(2, true, 0)
      let t = int64(pl.rt.prog.hdr(H_HOLD_MS)) + 10
      pl.tick(t)
      pl.switch_edge(2, false, t + 10)
      discard pl.take_midi()
      (pl, t + 10)
    var (pl, t) = editing(d)
    check pl.knob_editing and pl.rt.page == 0
    check pl.rt.set_page(0)                                # already there: still editing
    pl.tick(t + 10)
    check pl.knob_editing
    check pl.rt.set_page(1)                                # the editor's page tab
    check not pl.knob_editing
    pl.tick(t + 20)
    check pl.edit_sw == -1 and pl.edit_role(9) == (KR_NONE, -1)
    pl.switch_edge(2, true, t + 30); pl.switch_edge(2, false, t + 40)   # switch 3 is Effects' now
    check pl.ccs == @[(21, 127)]
    var (p2, t2) = editing(d)
    p2.midi_in(program_change(1, 5))                       # a step going to a page
    check not p2.knob_editing and p2.rt.page == 1
    p2.tick(t2 + 10)
    p2.switch_edge(9, true, t2 + 20); p2.switch_edge(9, false, t2 + 30)   # the arrow is nothing now
    check p2.take_midi().len == 0

  test "the encoder still edits: turning steps, a click picks the next knob":
    var (pl, t) = editing_player()
    let v = pl.rt.edit_info(0).value
    pl.encoder_rotate(-2)
    check pl.ccs == @[(30, v - 2)]
    pl.encoder_click()
    check pl.rt.edit_knob == 1
    discard t

  test "a pedal moves the selected knob once it moves; where it rests never applies (FIRMWARE-CHANGES 33)":
    var (pl, t) = editing_player()
    let k0 = pl.rt.edit_info(0)
    pl.edit_pedal(0, 100, t + 100)                         # where it rests: nothing
    pl.edit_pedal(0, 101, t + 110)                         # jitter: nothing
    check pl.ccs.len == 0 and pl.rt.edit_info(0).value == k0.value
    pl.edit_pedal(0, 40, t + 120)                          # a move: the knob takes it
    check pl.ccs == @[(30, scaled(40, k0.lo, k0.hi))]
    pl.edit_pedal(0, 127, t + 130)                         # the end always counts
    check pl.ccs == @[(30, k0.hi)]
    pl.switch_edge(6, true, t + 200); pl.switch_edge(6, false, t + 250)   # another knob
    let k1 = pl.rt.edit_info(1)
    pl.edit_pedal(0, 120, t + 300)                         # resting again: nothing
    check pl.ccs.len == 0 and pl.rt.edit_info(1).value == k1.value
    pl.edit_pedal(0, 0, t + 310)
    check pl.ccs == @[(31, k1.lo)]
    # A move counts as input: editing outlasts the timeout from the hold.
    pl.tick(t + 310 + EDIT_TIMEOUT_MS - 10)
    check pl.knob_editing
    pl.tick(t + 310 + EDIT_TIMEOUT_MS + 10)
    check not pl.knob_editing
    pl.edit_pedal(0, 64, t + 310 + EDIT_TIMEOUT_MS + 20) # not editing: nothing
    check pl.ccs.len == 0

  test "the LEDs: arrows blue, the knobs in their colors, the held switch blinking, the rest dark":
    var (pl, t) = editing_player()
    let on = t - (t mod (2 * EDIT_BLINK_MS))
    check pl.edit_rgb(9, on) == ARROW_RGB and pl.edit_rgb(8, on) == ARROW_RGB
    let own = pl.edit_rgb(2, on)
    check own != 0 and pl.edit_rgb(2, on + EDIT_BLINK_MS) == 0
    check max([(own shr 16) and 0xFF, (own shr 8) and 0xFF, own and 0xFF]) == 255   # its hue, full
    check own == pl.held_rgb and own == 0xFF2B2B             # its color lit (color 1), though the delay's off
    check pl.edit_rgb(5, on) == knob_rgb(0) and pl.edit_rgb(6, on) == knob_rgb(1)  # (the test before)
    check pl.edit_rgb(0, on) == 0 and pl.edit_rgb(4, on) == 0

suite "events, lights and timers":
  proc runtime_of(doc: JsonNode): (Runtime, Symbols, seq[uint8]) =
    let (bytes, syms) = compile(lower(doc))
    var rt = Runtime.init(load(bytes))
    check rt.prog.verify == ""
    (rt, syms, bytes)

  proc base(): JsonNode =
    %*{"icapn": 1, "gear": {"drive": {"channel": 1, "toggles": [{"id": "on", "cc": 30}]},
                            "amp": {"channel": 2, "lists": [{"id": "option", "send": "pc", "options": [
                              {"id": "clean", "value": 0}, {"id": "crunch", "value": 1}, {"id": "lead", "value": 2}]}]}},
       "controls": [{"kind": "switch", "index": 1, "on": {"press": [{"op": "toggle", "gear": "drive", "part": "on"}]}},
                    {"kind": "encoder"}, {"kind": "expression", "index": 1}]}

  test "what names what isn't there is a lowering error":
    var d = base()
    d["start"] = %*[{"op": "start", "timer": "nope"}]
    expect LowerError: discard lower(d)
    d = base()
    d["start"] = %*[{"op": "if", "cond": {"held": true}, "then": []}]
    expect LowerError: discard lower(d)
    d = base()
    d["controls"][2]["on"] = %*{"held": [{"do": []}]}
    expect LowerError: discard lower(d)
    d = base()
    d["start"] = %*[{"op": "next", "target": "drive"}]
    expect LowerError: discard lower(d)

  test "held counts from the switch going down, with double-tap too (its press waits out the window; held doesn't)":
    # The staged hold (dsl/v1/evals): a tap toggles the drive, held (500 ms) it's
    # momentary, held 2 s the boost comes in. With a double-tap the press waits
    # 300 ms; its held steps and `held` still come at the same times.
    proc run(d: JsonNode, up: int64): seq[(int64, int, int)] =
      ## Switch 1 down at 0 and up at `up`, ticked every ms: each CC and when.
      var pl = Player.init(load(split(d, nil).program), switches = 10, pedals = 2)
      pl.switch_edge(0, true, 0)
      for t in 1'i64 .. up + 400:
        if t == up: pl.switch_edge(0, false, t) else: pl.tick(t)
        for m in pl.take_midi():
          if m.kind == MIDI_CC: result.add (t, int(m.data1), int(m.data2))
    for paged in [false, true]:
      for doubletap in [false, true]:
        var d = parse_file(V1_EVAL_DIR / "staged-hold.doc.json")
        if paged:      # the double-tap on the switch's other page: its press waits on every page
          d["pages"] = %*[{"id": "main", "name": "Main"}, {"id": "fx", "name": "Effects"}]
          d["controls"][0]["page"] = %"main"
          d["controls"].add %*{"kind": "switch", "index": 1, "page": "fx", "on": {"press": []}}
        let on = if paged and doubletap: d["controls"][1]["on"] else: d["controls"][0]["on"]
        if doubletap: on["doubletap"] = %*[{"op": "turn", "gear": "boost", "part": "on", "on": true}]
        let tag = &"paged {paged}, double-tap {doubletap}"
        let press_at = if doubletap: 300'i64 else: 0
        let long = run(d, 2500)
        check long.len == 4
        if long.len == 4:
          check long[0] == (max(1'i64, press_at), 30, 127)                 # the press: drive on
          check (long[1][1], long[1][2]) == (31, 127) and abs(long[1][0] - 2000) <= 1   # held 2 s: the boost
          check long[2 .. 3] == @[(2500'i64, 30, 0), (2500'i64, 31, 0)]   # let go: drive back, boost off
        let mid = run(d, 700)                         # held past hold_ms: momentary
        check mid == @[(max(1'i64, press_at), 30, 127), (700'i64, 30, 0)]
        let short = run(d, 400)                       # a tap: stays on
        check short == @[(max(1'i64, press_at), 30, 127)]
        if long.len != 4 or abs(long[1][0] - 2000) > 1 or mid.len != 2 or short.len != 1:
          echo "  ", tag, ": ", long, " ", mid, " ", short

  test "an undeclared timer started without steps is a compile error":
    let t = %*{"controls": [{"id": "a", "kind": "switch", "index": 1,
                             "on": {"press": [{"op": "after", "timer": "x", "ms": 10}]}}]}
    expect CompileError: discard compile(t)

  test "touched runs on a press, a turn, a click and a pedal moving, before the control's own":
    var d = base()
    d["gear"]["pedal"] = %*{"knobs": [{"id": "n", "min": 0, "max": 100}]}
    d["touched"] = %*[{"op": "knob", "gear": "pedal", "part": "n", "value": {"add": [{"knob": "pedal", "part": "n"}, 1]}}]
    d["controls"][1]["on"] = %*{"rotate": [], "press": []}
    d["controls"][2]["on"] = %*{"change": [{"op": "knob", "gear": "drive", "part": "x", "value": 1}]}
    d["gear"]["drive"]["knobs"] = %*[{"id": "x", "cc": 40}]
    var (rt, syms, bytes) = runtime_of(d)
    let n = syms.states.find("pedal.n")
    let sw = rt.control_at(CK_SWITCH, 1)
    rt.switch_event(sw, EV_PRESS)
    check rt.value(n) == 1
    rt.switch_event(sw, EV_RELEASE)
    check rt.value(n) == 1                     # letting go isn't a touch
    rt.encoder_event(rt.control_at(CK_ENCODER, 1), EV_ROTATE, 1)
    rt.encoder_event(rt.control_at(CK_ENCODER, 1), EV_CLICK)
    rt.expression_event(rt.control_at(CK_EXPRESSION, 1), EV_CHANGE, 30)
    check rt.value(n) == 4
    rt.touched()                               # a standard switch (the caller's)
    check rt.value(n) == 5
    discard bytes

  test "a handler for any number reads the number, the value and the channel":
    let t = %*{"state": [{"id": "n", "type": "int", "min": 0, "max": 1000},
                         {"id": "v", "type": "int", "min": 0, "max": 127},
                         {"id": "ch", "type": "int", "min": 0, "max": 16}],
               "on_midi": [{"event": "cc", "channel": 2, "cases": [{"do": [
                 {"op": "set", "target": "n", "value": {"input": "number"}},
                 {"op": "set", "target": "v", "value": {"input": "value"}},
                 {"op": "set", "target": "ch", "value": {"input": "channel"}}]}]}],
               "controls": [{"id": "a", "kind": "switch", "index": 1,
                             "on": {"note": [{"do": [{"op": "set", "target": "n", "value": {"add": [{"input": "number"}, 500]}}]}]}}]}
    let (bytes, syms) = compile(t)
    var buf = bytes
    var rt = Runtime.init(load(buf))
    check rt.prog.verify == ""
    rt.inbound(IE_CC, 1, 7, 99)                # another channel: nothing
    check rt.value(syms.states.find("n")) == 0
    rt.inbound(IE_CC, 2, 7, 99)
    check rt.value(syms.states.find("n")) == 7 and rt.value(syms.states.find("v")) == 99 and
          rt.value(syms.states.find("ch")) == 2
    rt.inbound(IE_NOTE, 9, 60, 1)              # a control's handler for any note
    check rt.value(syms.states.find("n")) == 560

  test "the Pedal's list takes another's value by its name":
    var d = base()
    d["gear"]["pedal"] = %*{"lists": [{"id": "was", "options": [{"id": "lead"}, {"id": "clean"}, {"id": "crunch"}],
                                                     "start": "clean"}]}
    d["controls"][0]["on"] = %*{"press": [{"op": "pick", "gear": "pedal", "part": "was", "option": {"option": "amp", "part": "option"}},
                                          {"op": "pick", "gear": "amp", "part": "option", "option": "lead"}],
                                "release": [{"op": "pick", "gear": "amp", "part": "option", "option": {"option": "pedal", "part": "was"}}]}
    var (rt, syms, bytes) = runtime_of(d)
    let sw = rt.control_at(CK_SWITCH, 1)
    rt.switch_event(sw, EV_PRESS)
    check syms.enum_values[syms.states.find("pedal.was")][rt.value(syms.states.find("pedal.was"))] == "clean"
    check syms.enum_values[syms.states.find("amp.option")][rt.value(syms.states.find("amp.option"))] == "lead"
    rt.switch_event(sw, EV_RELEASE)
    check syms.enum_values[syms.states.find("amp.option")][rt.value(syms.states.find("amp.option"))] == "clean"
    check rt.sent[^1].kind == MK_PC and rt.sent[^1].number == 0
    discard bytes

  test "a group can set the Pedal's parts; it matches while they're so":
    var d = base()
    d["gear"]["pedal"] = %*{"lists": [{"id": "song", "options": [{"id": "a"}, {"id": "b"}]}],
                          "toggles": [{"id": "flag"}]}
    d["groups"] = %*{"b": {"sets": {"pedal": {"song": "b", "flag": true}, "drive": {"on": true}}}}
    d["controls"][0]["on"] = %*{"press": [{"op": "apply", "group": "b"}], "release": [{"op": "clear", "group": "b"}]}
    d["controls"][0]["light"] = %*{"when": {"group": "b"}, "color": 1}
    var (rt, syms, bytes) = runtime_of(d)
    let sw = rt.control_at(CK_SWITCH, 1)
    rt.switch_event(sw, EV_PRESS)
    check rt.value(syms.states.find("pedal.song")) == 1 and rt.value(syms.states.find("pedal.flag")) == 1
    check look_level(rt.led(sw).color) == FULL_LEVEL
    rt.switch_event(sw, EV_RELEASE)
    check rt.value(syms.states.find("pedal.flag")) == 0 and rt.value(syms.states.find("drive.on")) == 0
    check look_level(rt.led(sw).color) < FULL_LEVEL
    discard bytes

  test "lights a step set: one switch or all cleared; a standard switch's through the player":
    var d = base()
    d["start"] = %*[{"op": "light", "switch": 1, "color": 6, "level": 40},
                    {"op": "light", "switch": 7, "color": "off"},
                    {"op": "light", "switch": 40, "color": 1}]
    d["controls"][0]["on"] = %*{"press": [{"op": "clear_lights", "switch": 1}], "release": [{"op": "clear_lights"}]}
    var (bytes, _) = compile(lower(d))
    var pl = Player.init(load(bytes), 10, 2)
    pl.power_on()
    check look_text(pl.switch_rgb(0)) == "2F81FF/40"
    check pl.light(6) == 0 and pl.light(5) == -1   # dark; untouched
    check pl.light(39) == -1                        # beyond the switches: ignored
    pl.switch_edge(0, true, 10)
    check pl.light(0) == -1 and pl.light(6) == 0
    pl.switch_edge(0, false, 20)
    check pl.light(6) == -1

  test "a standard pedal's move is a touch past the deadband, and its first reading isn't":
    var d = base()
    d["gear"]["pedal"] = %*{"knobs": [{"id": "n", "min": 0, "max": 100}]}
    d["touched"] = %*[{"op": "knob", "gear": "pedal", "part": "n", "value": {"add": [{"knob": "pedal", "part": "n"}, 1]}}]
    let (bytes, syms) = compile(lower(d))
    var pl = Player.init(load(bytes), 10, 2)
    let n = syms.states.find("pedal.n")
    pl.pedal_touched(1, 50)
    check pl.rt.value(n) == 0
    pl.pedal_touched(1, 51)
    check pl.rt.value(n) == 0
    pl.pedal_touched(1, 60)
    check pl.rt.value(n) == 1

  test "a held list runs once the switch is held that long, and stops when let go":
    var d = base()
    d["hold_ms"] = %300
    d["controls"][0]["on"] = %*{"press": [], "held": [{"do": [{"op": "turn", "gear": "drive", "part": "on", "on": true}]},
                                                      {"ms": 1000, "do": [{"op": "pick", "gear": "amp", "part": "option", "option": "lead"}]}]}
    var (rt, syms, bytes) = runtime_of(d)
    let sw = rt.control_at(CK_SWITCH, 1)
    rt.switch_event(sw, EV_PRESS)
    rt.advance_to(299)
    check rt.sent.len == 0
    rt.advance_to(300)
    check rt.sent.len == 1 and rt.sent[0].number == 30
    rt.switch_event(sw, EV_RELEASE)
    rt.advance_to(5000)
    check rt.sent.len == 1                     # the second never came
    discard (syms, bytes)

suite "the Pedal: the pedal's own values, and the rig's memories, as gear":
  proc runtime_of(doc: JsonNode): (Runtime, Symbols) =
    let (bytes, syms) = compile(lower(doc))
    var buf = bytes
    var rt = Runtime.init(load(buf))
    check rt.prog.verify == ""
    (rt, syms)

  proc paged(): JsonNode =
    %*{"icapn": 1, "gear": {"drive": {"channel": 1, "toggles": [{"id": "on", "cc": 30}]}},
       "pages": [{"id": "a", "name": "A"}, {"id": "b", "name": "B"}, {"id": "c", "name": "C"}],
       "controls": [{"kind": "switch", "index": 1, "on": {"press": [{"op": "next", "gear": "pedal", "part": "page"}]}},
                    {"kind": "switch", "index": 2, "on": {"press": [{"op": "prev", "gear": "pedal", "part": "page"}]}},
                    {"kind": "switch", "index": 3, "on": {"press": [{"op": "pick", "gear": "pedal", "part": "page", "option": "c"}]},
                     "light": {"when": {"eq": [{"option": "pedal", "part": "page"}, "c"]}, "color": 2}}]}

  proc page_of(rt: Runtime, syms: Symbols): string =
    let s = syms.states.find("pedal.page")
    syms.enum_values[s][rt.value(s)]

  test "the page is a list: pick, next and prev (wrapping), read as an option":
    var (rt, syms) = runtime_of(paged())
    check rt.page_of(syms) == "a"
    let sw3 = rt.control_at(CK_SWITCH, 3)
    check look_level(rt.led(sw3).color) < FULL_LEVEL
    rt.switch_event(rt.control_at(CK_SWITCH, 2), EV_PRESS)       # prev from the first: the last
    check rt.page_of(syms) == "c" and look_level(rt.led(sw3).color) == FULL_LEVEL
    rt.switch_event(rt.control_at(CK_SWITCH, 1), EV_PRESS)       # next from the last: the first
    check rt.page_of(syms) == "a"
    rt.switch_event(rt.control_at(CK_SWITCH, 1), EV_PRESS)
    check rt.page_of(syms) == "b"
    rt.switch_event(sw3, EV_PRESS)
    check rt.page_of(syms) == "c"

  test "a group sets the page, and matches while it's on it; a list takes the page as a value":
    var d = paged()
    d["gear"]["pedal"] = %*{"lists": [{"id": "was", "options": [{"id": "a"}, {"id": "b"}, {"id": "c"}]}]}
    d["groups"] = %*{"to_b": {"sets": {"pedal": {"page": "b"}, "drive": {"on": true}}}}
    d["controls"][0]["on"] = %*{"press": [{"op": "pick", "gear": "pedal", "part": "was", "option": {"option": "pedal", "part": "page"}},
                                          {"op": "apply", "group": "to_b"}],
                                "release": [{"op": "pick", "gear": "pedal", "part": "page", "option": {"option": "pedal", "part": "was"}}]}
    d["controls"][0]["light"] = %*{"when": {"group": "to_b"}, "color": 1}
    var (rt, syms) = runtime_of(d)
    let sw = rt.control_at(CK_SWITCH, 1)
    rt.switch_event(rt.control_at(CK_SWITCH, 3), EV_PRESS)       # on c
    rt.switch_event(sw, EV_PRESS)
    check rt.page_of(syms) == "b" and rt.value(syms.states.find("drive.on")) == 1
    let was = syms.states.find("pedal.was")
    check syms.enum_values[was][rt.value(was)] == "c"
    check look_level(rt.led(sw).color) == FULL_LEVEL
    rt.switch_event(sw, EV_RELEASE)                              # back where it was
    check rt.page_of(syms) == "c"
    check look_level(rt.led(sw).color) < FULL_LEVEL

  test "the brightness is a knob, for now; the battery and power are read":
    var d = paged()
    d["gear"]["pedal"] = %*{"knobs": [{"id": "before", "min": -1, "max": 100, "start": -1}]}
    d["controls"][0]["on"] = %*{"press": [
      {"op": "knob", "gear": "pedal", "part": "before", "value": {"knob": "pedal", "part": "brightness"}},
      {"op": "if", "cond": {"on": "pedal", "part": "power"},
       "then": [{"op": "knob", "gear": "pedal", "part": "brightness", "value": {"knob": "pedal", "part": "battery"}}],
       "else": [{"op": "knob", "gear": "pedal", "part": "brightness", "value": 0}]}]}
    d["controls"][1]["on"] = %*{"press": [
      {"op": "if", "cond": {"on": "pedal", "part": "has_battery"},
       "then": [{"op": "knob", "gear": "pedal", "part": "brightness", "value": 30}]}]}
    var (rt, syms) = runtime_of(d)
    rt.battery = 60
    rt.power = true
    rt.switch_event(rt.control_at(CK_SWITCH, 1), EV_PRESS)
    check rt.value(syms.states.find("pedal.before")) == 100 and rt.brightness == 60 and rt.brightness_set == 60
    rt.power_changed(false)
    rt.switch_event(rt.control_at(CK_SWITCH, 1), EV_PRESS)
    check rt.value(syms.states.find("pedal.before")) == 60 and rt.brightness == 0
    rt.switch_event(rt.control_at(CK_SWITCH, 2), EV_PRESS)
    check rt.brightness == 0                                     # no battery: nothing
    rt.has_battery = true
    rt.switch_event(rt.control_at(CK_SWITCH, 2), EV_PRESS)
    check rt.brightness == 30

  test "the tuner is a toggle steps turn on, off or flip, and groups set; conditions read it (TUNER.md)":
    var d = paged()
    d["groups"] = %*{"tune": {"sets": {"pedal": {"tuner": true}}}}
    d["controls"][0]["on"] = %*{"press": [{"op": "toggle", "gear": "pedal", "part": "tuner"}]}
    d["controls"][1]["on"] = %*{"press": [
      {"op": "if", "cond": {"on": "pedal", "part": "tuner"},
       "then": [{"op": "turn", "gear": "pedal", "part": "tuner", "on": false}],
       "else": [{"op": "apply", "group": "tune"}]}]}
    var (rt, _) = runtime_of(d)
    let flip = rt.control_at(CK_SWITCH, 1)
    let other = rt.control_at(CK_SWITCH, 2)
    rt.switch_event(flip, EV_PRESS)
    check rt.tuner and rt.tuner_set == 1
    rt.tuner_set = -1
    rt.switch_event(flip, EV_PRESS)
    check not rt.tuner and rt.tuner_set == 0
    rt.switch_event(other, EV_PRESS)                             # closed: the group opens it
    check rt.tuner and rt.tuner_set == 1
    rt.switch_event(other, EV_PRESS)                             # open: closed
    check not rt.tuner and rt.tuner_set == 0
    rt.tuner = true                                              # (the pedal opened it: set_pedal)
    rt.tuner_set = -1
    rt.switch_event(flip, EV_PRESS)
    check not rt.tuner and rt.tuner_set == 0
    check "\"tuner\"" in $pedal_gear(d)                           # the editor's Pedal has it

  test "the tuner's own steps (`gear.pedal.tuner`): once per change, nested in a step's place, never looping":
    proc msgs(rt: var Runtime): seq[string] =
      for m in rt.sent: result.add m.midi_str
      rt.sent.set_len(0)
    var d = paged()
    d["gear"]["pedal"] = %*{"tuner": {
      "do_on": [{"op": "send", "channel": 1, "midi": [{"cc": 7, "value": 0}]}],
      "do_off": [{"op": "send", "channel": 1, "midi": [{"cc": 7, "value": 100}]}]}}
    d["controls"][0]["on"] = %*{"press": [{"op": "toggle", "gear": "pedal", "part": "tuner"},
                                          {"op": "toggle", "gear": "drive", "part": "on"}]}
    check "tuner_changed" in lower(d)
    var (rt, _) = runtime_of(d)
    let flip = rt.control_at(CK_SWITCH, 1)
    check rt.msgs.len == 0                                       # (nothing at the start: it's closed)
    rt.switch_event(flip, EV_PRESS)
    check rt.msgs == @["cc ch1 cc7 0", "cc ch1 cc30 127"]        # (its steps in the step's place)
    check rt.tuner and rt.tuner_set == 1
    rt.tuner_changed(true)                                       # (the pedal says what it knows: no change)
    check rt.msgs.len == 0
    rt.tuner_changed(false)                                      # (closed on the pedal: the encoder)
    check rt.msgs == @["cc ch1 cc7 100"] and not rt.tuner
    rt.editor_on = false                                         # (the editor's section out of date: they don't run)
    rt.tuner_changed(true)
    check rt.msgs.len == 0 and rt.tuner
    rt.editor_on = true
    # When it opens, closing it again: both run, once each (a step changes it, nested).
    rt.tuner_changed(false)
    discard rt.msgs
    d["gear"]["pedal"]["tuner"]["do_on"].add %*{"op": "turn", "gear": "pedal", "part": "tuner", "on": false}
    (rt, _) = runtime_of(d)
    rt.switch_event(rt.control_at(CK_SWITCH, 1), EV_PRESS)
    check rt.msgs == @["cc ch1 cc7 0", "cc ch1 cc7 100", "cc ch1 cc30 127"]
    check not rt.tuner and rt.tuner_set == 0 and rt.cut == 0
    # Steps of its own opening it again when it closes: a loop, refused (as a toggle's).
    d["gear"]["pedal"]["tuner"]["do_off"].add %*{"op": "toggle", "gear": "pedal", "part": "tuner"}
    check "a loop" in refusal(d)
    d["gear"]["pedal"]["tuner"]["do_off"] = %*[]
    d["gear"]["pedal"]["tuner"]["do_on"] = %*[{"op": "turn", "gear": "pedal", "part": "tuner", "on": true}]
    check "a loop" in refusal(d)
    # Only the Pedal has a tuner; it has nothing else; its steps are steps.
    var e = paged()
    e["gear"]["drive"]["tuner"] = %*{"do_on": []}
    check "the Pedal's" in refusal(e)
    e = paged()
    e["gear"]["pedal"] = %*{"tuner": {"do_open": []}}
    check "did you mean `do_on`" in refusal(e)
    e["gear"]["pedal"] = %*{"tuner": {"do_on": [{"op": "togle", "gear": "drive", "part": "on"}]}}
    check "toggle" in refusal(e)
    e["gear"]["pedal"] = %*{"toggles": [{"id": "tuner"}]}
    check "is its own" in refusal(e)                             # (not a memory of the same id)
    # The editor's Pedal: the tuner's steps on its tuner (the same nodes).
    let t = pedal_gear(d).find_in("toggles", "tuner")
    check t{"do_on"}.len == 1 and t{"do_on"} == d["gear"]["pedal"]["tuner"]["do_on"]

  test "a group sets the brightness; nothing sets the battery, power or a battery":
    var d = paged()
    d["groups"] = %*{"dim": {"sets": {"pedal": {"brightness": 20}}}}
    d["controls"][0]["on"] = %*{"press": [{"op": "apply", "group": "dim"}]}
    var (rt, _) = runtime_of(d)
    rt.switch_event(rt.control_at(CK_SWITCH, 1), EV_PRESS)
    check rt.brightness == 20
    for step in [%*{"op": "knob", "gear": "pedal", "part": "battery", "value": 5},
                 %*{"op": "turn", "gear": "pedal", "part": "power", "on": true},
                 %*{"op": "toggle", "gear": "pedal", "part": "has_battery"}]:
      d = paged()
      d["controls"][0]["on"] = %*{"press": [step]}
      try:
        discard lower(d)
        check false
      except LowerError as e: check "only read" in e.msg
    for sets in [%*{"pedal": {"battery": 50}}, %*{"pedal": {"power": true}}]:
      d = paged()
      d["groups"] = %*{"g": {"sets": sets}}
      try:
        discard lower(d)
        check false
      except LowerError as e: check "only read" in e.msg

  test "the page is only there with two pages or more":
    var d = paged()
    d["pages"] = %*[{"id": "a", "name": "A"}]
    for c in d["controls"]:
      if c.has_key("light"): c.delete "light"
    try:
      discard lower(d)
      check false
    except LowerError as e: check "two pages" in e.msg

  test "every gear but the Pedal has a channel; the Pedal's own send nothing and aren't its built-in ones":
    var d = paged()
    d["gear"]["flags"] = %*{"toggles": [{"id": "armed"}]}         # a Memory, as it was
    expect LowerError: discard lower(d)
    for bad in [%*{"channel": 1, "toggles": [{"id": "armed"}]},
                %*{"toggles": [{"id": "armed", "cc": 20}]},
                %*{"knobs": [{"id": "n", "cc": 20}]},
                %*{"actions": [{"id": "go", "send": [{"cc": 1}]}]},
                %*{"follows": true},
                %*{"lists": [{"id": "page", "options": [{"id": "a"}]}]},
                %*{"knobs": [{"id": "brightness"}]}]:
      d = paged()
      d["gear"]["pedal"] = bad
      expect LowerError: discard lower(d)
    d = paged()
    d["gear"]["pedal"] = %*{"toggles": [{"id": "armed"}], "knobs": [{"id": "n", "min": -500, "max": 500}]}
    let t = lower(d)
    var ids: seq[string]
    for s in t["state"]: ids.add s["id"].get_str
    check "pedal.armed" in ids and "pedal.n" in ids and "pedal.page" in ids
    check "pedal.brightness" notin ids and "pedal.power" notin ids

  test "the old forms are refused":
    for n in [%*{"op": "page", "to": "next"}, %*{"op": "set", "pedal": "brightness", "value": 0},
              %*{"op": "if", "cond": {"pedal": "power"}, "then": []},
              %*{"op": "if", "cond": {"on_page": "a"}, "then": []},
              %*{"op": "match", "value": {"page": true}, "cases": {}}]:
      var d = paged()
      d["controls"][0]["on"] = %*{"press": [n]}
      expect LowerError: discard lower(d)

suite "chosen steps: what choosing an option does, stored once":
  proc runtime_of(doc: JsonNode): (Runtime, Symbols, seq[uint8]) =
    let (bytes, syms) = compile(if doc{"icapn"} != nil: lower(doc) else: doc)
    var buf = bytes
    var rt = Runtime.init(load(buf))
    check rt.prog.verify == ""
    (rt, syms, bytes)

  proc amp(): JsonNode =
    %*{"icapn": 1, "gear": {"amp": {"channel": 2, "follows": true, "lists": [{"id": "option", "send": "pc", "options": [
         {"id": "clean", "value": 0}, {"id": "crunch", "value": 1}, {"id": "lead", "value": 2, "send": [{"cc": 9, "value": 1}]}]}]}},
       "groups": {"solo": {"sets": {"amp": {"option": "lead"}}}, "kept": {"sets": {"amp": {"option": "clean"}}}},
       "controls": [{"kind": "switch", "index": 1, "on": {"press": [{"op": "pick", "gear": "amp", "part": "option", "option": "lead"}]}},
                    {"kind": "switch", "index": 2, "on": {"press": [{"op": "next", "gear": "amp", "part": "option"}]}},
                    {"kind": "switch", "index": 3, "on": {"press": [{"op": "apply", "group": "solo"}]}},
                    {"kind": "switch", "index": 4, "on": {"press": [{"op": "pick", "gear": "amp", "part": "option", "option": "lead", "send": false}]}},
                    {"kind": "switch", "index": 5, "on": {"press": [{"op": "store", "group": "kept"}]}},
                    {"kind": "switch", "index": 6, "on": {"press": [{"op": "apply", "group": "kept"}]}}]}

  proc press(rt: var Runtime, i: int): seq[string] =
    rt.switch_event(rt.control_at(CK_SWITCH, i), EV_PRESS)
    rt.switch_event(rt.control_at(CK_SWITCH, i), EV_RELEASE)
    for m in rt.sent: result.add m.midi_str
    rt.sent.set_len(0)

  proc option_of(rt: Runtime, syms: Symbols, id = "amp.option"): string =
    let s = syms.states.find(id)
    syms.enum_values[s][rt.value(s)]

  test "an option's messages are stored once, with its list, not at every step that picks it":
    let t = lower(amp())
    var st: JsonNode
    for s in t["state"]:
      if s["id"].get_str == "amp.option": st = s
    check st{"chosen"}{"lead"} != nil and st["chosen"].len == 3     # (next reaches every option)
    check not ($t["controls"]).contains("\"program\"")             # no PC at the steps
    # more switches stepping through it add a control and a step each (its
    # record, a 3-word step, its label), not the options' messages again
    var d = amp()
    for i in 7 .. 10:
      d["controls"].add %*{"kind": "switch", "index": i, "on": {"press": [{"op": "next", "gear": "amp", "part": "option"}]}}
    let (_, _, bytes1) = runtime_of(amp())
    let (_, _, bytes2) = runtime_of(d)
    check bytes2.len - bytes1.len == 4 * (CONTROL_WORDS + 7) * 2

  test "a list picked by one step keeps only that option's steps":
    var d = amp()
    d["controls"] = %*[{"kind": "switch", "index": 1, "on": {"press": [{"op": "pick", "gear": "amp", "part": "option", "option": "crunch"}]}}]
    d.delete "groups"
    let t = lower(d)
    for s in t["state"]:
      if s["id"].get_str == "amp.option": check s["chosen"].len == 1 and s["chosen"]{"crunch"} != nil

  test "choosing runs the option's steps, even when it's already chosen":
    var (rt, syms, _) = runtime_of(amp())
    check rt.press(1) == @["pc ch2 prog2", "cc ch2 cc9 1"]
    check rt.press(1) == @["pc ch2 prog2", "cc ch2 cc9 1"]       # again: chosen again
    check rt.press(3) == @["pc ch2 prog2", "cc ch2 cc9 1"]       # a group re-sends it too
    check rt.press(2) == @["pc ch2 prog0"]                       # next, wrapping
    check rt.option_of(syms) == "clean"

  test "quiet writes run nothing: the gear reporting itself, send false, a store, power-on":
    var (rt, syms, _) = runtime_of(amp())
    rt.power_on()
    check rt.sent.len == 0 and rt.option_of(syms) == "clean"   # starts on its first, quietly
    rt.inbound(IE_PC, 2, 2, 0)                                   # the amp says it's on lead
    check rt.sent.len == 0 and rt.option_of(syms) == "lead"
    discard rt.press(2)                                          # (clean)
    check rt.press(4).len == 0 and rt.option_of(syms) == "lead"  # "send": false
    check rt.press(5).len == 0                                   # stored in the group: nothing sent
    discard rt.press(2)
    check rt.press(6) == @["pc ch2 prog2", "cc ch2 cc9 1"] and rt.option_of(syms) == "lead"  # applied: sent
    # a program replacing this one live keeps the option, quietly
    let kept = rt.keep()
    var (rt2, syms2, _) = runtime_of(amp())
    rt2.restore(kept)
    check rt2.sent.len == 0 and rt2.option_of(syms2) == "lead"

  test "steps that choose in a loop are cut off, the same on the runtime and the reference engine":
    # a's chosen steps choose b, whose choose a: forever, but for the cap
    let tree = %*{"icapn_dsl": "0.2", "device": {"default_channel": 1},
      "state": [{"id": "x", "type": "enum", "values": ["a", "b"], "default": "a",
                 "chosen": {"a": [{"op": "send", "midi": {"type": "cc", "cc": 1, "value": 1}},
                                  {"op": "choose", "target": "x", "value": "b"}],
                            "b": [{"op": "send", "midi": {"type": "cc", "cc": 2, "value": 2}},
                                  {"op": "choose", "target": "x", "value": "a"}]}}],
      "controls": [{"id": "s1", "kind": "switch", "index": 1, "on": {"press": [{"op": "choose", "target": "x", "value": "a"}]}}]}
    var (rt, syms, _) = runtime_of(tree)
    let e = new_engine(tree)
    rt.switch_event(0, EV_PRESS)
    e.switch_event("s1", "press")
    check rt.sent.len == MAX_NESTING                 # one message per level, then it stops
    check rt.cut == 1 and e.cut == 1
    var got: seq[string]
    for m in rt.sent: got.add m.midi_str
    check got == e.take_midi()
    check rt.state_str(syms, 0) == val_str(e.state["x"])
    # pressing again works the same: the count starts over each event
    rt.sent.set_len(0)
    rt.switch_event(0, EV_PRESS)
    check rt.sent.len == MAX_NESTING and rt.cut == 2

  test "steps that fan out are cut off after MaxChained in one event":
    # each level chooses itself twice: 2^depth runs, capped
    let tree = %*{"icapn_dsl": "0.2", "device": {"default_channel": 1},
      "state": [{"id": "x", "type": "enum", "values": ["a"], "default": "a",
                 "chosen": {"a": [{"op": "send", "midi": {"type": "cc", "cc": 1, "value": 1}},
                                  {"op": "choose", "target": "x", "value": "a"},
                                  {"op": "choose", "target": "x", "value": "a"}]}}],
      "controls": [{"id": "s1", "kind": "switch", "index": 1, "on": {"press": [{"op": "choose", "target": "x", "value": "a"}]}}]}
    var (rt, _, _) = runtime_of(tree)
    let e = new_engine(tree)
    rt.switch_event(0, EV_PRESS)
    e.switch_event("s1", "press")
    check rt.sent.len == min(MAX_CHAINED, (1 shl MAX_NESTING) - 1)
    check e.take_midi().len == rt.sent.len and rt.cut > 0 and e.cut == rt.cut

  test "a chosen table that points nowhere fails verification":
    let tree = %*{"icapn_dsl": "0.2", "device": {"default_channel": 1},
      "state": [{"id": "x", "type": "enum", "values": ["a", "b"], "default": "a",
                 "chosen": {"b": [{"op": "send", "midi": {"type": "cc", "cc": 2, "value": 2}}]}}],
      "controls": [{"id": "s1", "kind": "switch", "index": 1, "on": {"press": [{"op": "choose", "target": "x", "by": 1}]}}]}
    var (bytes, _) = compile(tree)
    let prog = load(bytes)
    check prog.verify == "" and prog.chosen_count == 1
    let t = prog.chosen_table(0)
    check prog.w(t) == -1 and prog.w(t + 1) >= 0
    bytes[2 * (t + 1)] = 0xFF; bytes[2 * (t + 1) + 1] = 0x7F       # past the code
    check load(bytes).verify == "chosen code"

suite "When chosen steps, and a toggle's own steps":
  proc runtime_of(doc: JsonNode): (Runtime, Symbols) =
    let (bytes, syms) = compile(lower(doc))
    var buf = bytes
    var rt = Runtime.init(load(buf))
    check rt.prog.verify == ""
    (rt, syms)

  proc press(rt: var Runtime, i: int): seq[string] =
    rt.switch_event(rt.control_at(CK_SWITCH, i), EV_PRESS)
    rt.switch_event(rt.control_at(CK_SWITCH, i), EV_RELEASE)
    for m in rt.sent: result.add m.midi_str
    rt.sent.set_len(0)

  proc rig(): JsonNode =
    %*{"icapn": 1, "gear": {
         "fx": {"channel": 1, "follows": true, "toggles": [
           {"id": "phaser", "name": "Phaser", "cc": 10}, {"id": "octave", "name": "Octave", "cc": 11},
           {"id": "muff", "name": "Muff", "cc": 12,
            "do_on": [{"op": "send", "midi": [{"pc": 5}]}, {"op": "turn", "gear": "fx", "part": "ts", "on": false}],
            "do_off": [{"op": "knob", "gear": "fx", "part": "mix", "value": 3}]},
           {"id": "ts", "name": "TS", "cc": 13}],
           "knobs": [{"id": "mix", "cc": 20}]},
         "amp": {"channel": 2, "follows": true, "lists": [{"id": "option", "send": "pc", "options": [
           {"id": "clean", "value": 0, "do": [{"op": "turn", "gear": "fx", "part": "phaser", "on": false}]},
           {"id": "lead", "value": 1, "do": [{"op": "turn", "gear": "fx", "part": "phaser", "on": true},
                                             {"op": "knob", "gear": "fx", "part": "mix", "value": 80}]}]}]},
         "pedal": {"lists": [{"id": "colr", "name": "Color", "options": [
           {"id": "clear"}, {"id": "blue", "do": [{"op": "turn", "gear": "fx", "part": "octave", "on": true}]}]}],
                   "toggles": [{"id": "armed", "do_on": [{"op": "turn", "gear": "fx", "part": "octave", "on": false}]}]}},
       "groups": {"solo": {"sets": {"amp": {"option": "lead"}, "pedal": {"colr": "blue"}}}},
       "pages": [{"id": "main"}, {"id": "fx", "do": [{"op": "turn", "gear": "fx", "part": "ts", "on": true}]}],
       "controls": [
         {"kind": "switch", "index": 1, "on": {"press": [{"op": "pick", "gear": "amp", "part": "option", "option": "lead"}]}},
         {"kind": "switch", "index": 2, "on": {"press": [{"op": "apply", "group": "solo"}]}},
         {"kind": "switch", "index": 3, "on": {"press": [{"op": "toggle", "gear": "fx", "part": "muff"}]}},
         {"kind": "switch", "index": 4, "on": {"press": [{"op": "turn", "gear": "pedal", "part": "armed", "on": true}]}},
         {"kind": "switch", "index": 5, "on": {"press": [{"op": "next", "gear": "pedal", "part": "page"}]}},
         {"kind": "switch", "index": 6, "on": {"press": [{"op": "pick", "gear": "amp", "part": "option", "option": "lead", "send": false}]}},
         {"kind": "encoder", "turn": "page"}]}

  test "an option's steps run after its messages, when a step or a group chooses it, again and again":
    var (rt, _) = runtime_of(rig())
    check rt.press(1) == @["pc ch2 prog1", "cc ch1 cc10 127", "cc ch1 cc20 80"]
    check rt.press(1) == @["pc ch2 prog1", "cc ch1 cc10 127", "cc ch1 cc20 80"]
    check rt.press(2) == @["pc ch2 prog1", "cc ch1 cc10 127", "cc ch1 cc20 80", "cc ch1 cc11 127"]  # the Pedal's list too

  test "nothing runs when it's only remembered: the gear's report, send false, the start":
    var (rt, syms) = runtime_of(rig())
    rt.power_on()
    check rt.sent.len == 0
    rt.inbound(IE_PC, 2, 1, 0)
    check rt.sent.len == 0 and rt.state_str(syms, syms.states.find("amp.option")) == "lead"
    check rt.press(6).len == 0

  test "a toggle's own steps run after its messages, however it's turned":
    var (rt, _) = runtime_of(rig())
    check rt.press(3) == @["cc ch1 cc12 127", "pc ch1 prog5", "cc ch1 cc13 0"]
    check rt.press(3) == @["cc ch1 cc12 0", "cc ch1 cc20 3"]
    check rt.press(4) == @["cc ch1 cc11 0"]                 # the Pedal's yes or no
    rt.inbound(IE_CC, 1, 12, 127)                           # reported: remembered only
    check rt.sent.len == 0

  test "going to a page runs its steps: a step, the encoder, the editor's tab":
    var (rt, _) = runtime_of(rig())
    check rt.press(5) == @["cc ch1 cc13 127"]
    check rt.press(5).len == 0                              # back to main: nothing
    rt.encoder_event(rt.control_at(CK_ENCODER, 0), EV_ROTATE, 1)
    check rt.sent.len == 1
    rt.sent.set_len(0)
    check rt.set_page(1) and rt.sent.len == 0               # already there: nothing
    check rt.set_page(0) and rt.set_page(1) and rt.sent.len == 1

  test "steps that choose in a loop are refused, saying where":
    var d = rig()
    d["gear"]["pedal"]["lists"][0]["options"][1]["do"].add %*{"op": "pick", "gear": "amp", "part": "option", "option": "lead"}
    d["gear"]["amp"]["lists"][0]["options"][1]["do"].add %*{"op": "apply", "group": "solo"}
    try:
      discard lower(d)
      check false
    except LowerError as e:
      check "a loop" in e.msg and "lead" in e.msg
    # a toggle turning itself on again
    d = rig()
    d["gear"]["fx"]["toggles"][0]["do_on"] = %*[{"op": "if", "cond": true, "then": [{"op": "toggle", "gear": "fx", "part": "phaser"}]}]
    expect LowerError: discard lower(d)
    # steps after a delay aren't a loop: they run later, on their own
    d = rig()
    d["timers"] = %*[{"id": "t", "ms": 100, "do": [{"op": "turn", "gear": "fx", "part": "phaser", "on": true}]}]
    d["gear"]["fx"]["toggles"][0]["do_on"] = %*[{"op": "start", "timer": "t"}]
    discard lower(d)

suite "switch states":
  proc runtime_of(doc: JsonNode): (Runtime, Symbols) =
    let (bytes, syms) = compile(lower(doc))
    var buf = bytes
    var rt = Runtime.init(load(buf))
    check rt.prog.verify == ""
    (rt, syms)

  proc press(rt: var Runtime, i: int): seq[string] =
    rt.switch_event(rt.control_at(CK_SWITCH, i), EV_PRESS)
    rt.switch_event(rt.control_at(CK_SWITCH, i), EV_RELEASE)
    for m in rt.sent: result.add m.midi_str
    rt.sent.set_len(0)

  proc state(rt: Runtime, syms: Symbols, m: string): string =
    rt.state_str(syms, syms.states.find(m))

  test "a switch starts at its `start`, else its one off state, else its first; shown, its steps not run":
    proc doc_of(states: JsonNode, start = ""): JsonNode =
      result = %*{"icapn": 1, "gear": {"fx": {"channel": 1, "toggles": [{"id": "a", "cc": 22}]}},
        "controls": [{"kind": "switch", "index": 1, "states": states,
                      "on": {"press": [{"op": "next", "gear": "pedal", "part": "sw1"}]}}]}
      if start != "": result["controls"][0]["start"] = %start
    let three = %*[{"id": "x", "color": 2}, {"id": "y", "color": 3},
                   {"id": "z", "do": [{"op": "turn", "gear": "fx", "part": "a", "on": true}]}]
    var (rt, syms) = runtime_of(doc_of(three))
    check rt.state(syms, "pedal.sw1") == "z" and rt.sent.len == 0       # the one dark state; nothing run
    check rt.press(1).len == 0 and rt.state(syms, "pedal.sw1") == "x"
    (rt, syms) = runtime_of(doc_of(three, "y"))
    check rt.state(syms, "pedal.sw1") == "y"
    check rt.press(1) == @["cc ch1 cc22 127"]
    (rt, syms) = runtime_of(doc_of(%*[{"id": "x"}, {"id": "y"}]))      # both dark: the first
    check rt.state(syms, "pedal.sw1") == "x"
    check "starts at a state it hasn't" in refusal(doc_of(three, "w"))

  test "the owner's: switch 5 picks a group, switch 10 applies it and clears whichever 5 names":
    let d = %*{"icapn": 1, "gear": {"fx": {"channel": 1, "toggles": [
        {"id": "rotary", "name": "Rotary", "cc": 22}, {"id": "shimmer", "name": "Shimmer", "cc": 23}]}},
      "groups": {"orange": {"sets": {"fx": {"rotary": true}}}, "blue": {"sets": {"fx": {"shimmer": true}}}},
      "controls": [
        {"kind": "switch", "index": 5, "label": "COLR",
         "states": [{"id": "clear", "name": "Clear"}, {"id": "orange", "name": "Orange", "color": 2, "group": "orange"},
                    {"id": "blue", "name": "Blue", "color": 3, "group": "blue"}],
         "on": {"press": [{"op": "next", "gear": "pedal", "part": "sw5"}]}},
        {"kind": "switch", "index": 10,
         "states": [{"id": "off", "name": "Off", "do": [{"op": "clear", "group": {"option": "pedal", "part": "sw5"}}]},
                    {"id": "on", "name": "On", "color": 1,
                     "do": [{"op": "apply", "group": {"option": "pedal", "part": "sw5"}}]}],
         "on": {"press": [{"op": "next", "gear": "pedal", "part": "sw10"}]}}]}
    var (rt, syms) = runtime_of(d)
    check rt.led(rt.control_at(CK_SWITCH, 5)).color == 0
    check rt.press(5).len == 0 and rt.state(syms, "pedal.sw5") == "orange"
    check rt.led(rt.control_at(CK_SWITCH, 5)).color != 0
    check rt.press(10) == @["cc ch1 cc22 127"]                   # on: Orange's group
    check rt.press(5).len == 0 and rt.state(syms, "pedal.sw5") == "blue"   # nothing changes
    check rt.state(syms, "pedal.sw10") == "on"
    check rt.press(10) == @["cc ch1 cc23 0"]                     # off: clears Blue's
    check rt.press(5).len == 0                                   # clear: names none
    check rt.press(10).len == 0 and rt.press(10).len == 0        # nothing to apply or clear

  test "two states turning a toggle off and on follow it, however it's turned":
    let d = %*{"icapn": 1, "gear": {"drive": {"channel": 2, "follows": true, "toggles": [{"id": "on", "cc": 20}]}},
      "groups": {"loud": {"sets": {"drive": {"on": true}}}},
      "controls": [
        {"kind": "switch", "index": 3,
         "states": [{"id": "off", "name": "Off", "color": 5, "dim": true, "do": [{"op": "turn", "gear": "drive", "part": "on", "on": false}]},
                    {"id": "on", "name": "On", "color": 5, "do": [{"op": "turn", "gear": "drive", "part": "on", "on": true}]}],
         "on": {"press": [{"op": "next", "gear": "pedal", "part": "sw3"}]}},
        {"kind": "switch", "index": 4, "on": {"press": [{"op": "apply", "group": "loud"}]}}]}
    var (rt, syms) = runtime_of(d)
    check rt.press(3) == @["cc ch2 cc20 127"] and rt.state(syms, "pedal.sw3") == "on"
    check rt.press(3) == @["cc ch2 cc20 0"] and rt.state(syms, "pedal.sw3") == "off"
    let dim = rt.led(rt.control_at(CK_SWITCH, 3)).color
    check rt.press(4) == @["cc ch2 cc20 127"] and rt.state(syms, "pedal.sw3") == "on"
    check rt.led(rt.control_at(CK_SWITCH, 3)).color != dim
    rt.inbound(IE_CC, 2, 20, 0)                                  # the drive reports itself off
    check rt.sent.len == 0 and rt.state(syms, "pedal.sw3") == "off"
    check rt.press(3) == @["cc ch2 cc20 127"]                    # so the next press turns it on

  test "written On then Off, the states follow the toggle too, and start where it starts":
    proc doc_of(start: bool, on_first: bool): JsonNode =
      let off = %*{"id": "off", "name": "Off", "color": 5, "level": 40,
                   "do": [{"op": "turn", "gear": "drive", "part": "on", "on": false}]}
      let on = %*{"id": "on", "name": "On", "color": 5, "level": 20,     # (the dimmer: it doesn't decide)
                  "do": [{"op": "turn", "gear": "drive", "part": "on", "on": true}]}
      result = %*{"icapn": 1, "gear": {"drive": {"channel": 2, "follows": true, "toggles": [{"id": "on", "cc": 20, "start": start}]}},
        "groups": {"loud": {"sets": {"drive": {"on": true}}}},
        "controls": [
          {"kind": "switch", "index": 3, "states": (if on_first: %*[on, off] else: %*[off, on]),
           "on": {"press": [{"op": "next", "gear": "pedal", "part": "sw3"}]}},
          {"kind": "switch", "index": 4, "on": {"press": [{"op": "apply", "group": "loud"}]}}]}
    for on_first in [true, false]:
      check toggle_states(doc_of(false, on_first)["controls"][0]) == ("drive", "on", (if on_first: 0 else: 1))
      for start in [false, true]:
        var (rt, syms) = runtime_of(doc_of(start, on_first))
        rt.power_on()
        check rt.state(syms, "pedal.sw3") == (if start: "on" else: "off")   # where the toggle starts
      var (rt, syms) = runtime_of(doc_of(false, on_first))
      rt.power_on()
      rt.sent.set_len(0)
      check rt.press(4) == @["cc ch2 cc20 127"] and rt.state(syms, "pedal.sw3") == "on"   # a group turned it on
      rt.inbound(IE_CC, 2, 20, 0)                                # the drive reports itself off
      check rt.sent.len == 0 and rt.state(syms, "pedal.sw3") == "off"
      check rt.press(3) == @["cc ch2 cc20 127"] and rt.state(syms, "pedal.sw3") == "on"
      check rt.press(3) == @["cc ch2 cc20 0"] and rt.state(syms, "pedal.sw3") == "off"
    # Off then On is the pedal's own switch; On then Off is the program's (a record
    # has no order: read back it would be Off, On)
    proc standard(d: JsonNode): bool =
      var x = d.copy
      x["groups"] = %*{}
      x["controls"].elems.set_len(1)
      x["gear"]["drive"]["toggles"][0].delete "start"
      split(x, nil).advanced.len == 0
    check standard(doc_of(false, false))
    check not standard(doc_of(false, true))

  test "a state's steps run when anything chooses it; momentary is two states, back when let go":
    let d = %*{"icapn": 1, "gear": {"fx": {"channel": 1, "toggles": [{"id": "a", "cc": 1}, {"id": "b", "cc": 2}]}},
      "controls": [
        {"kind": "switch", "index": 1,
         "states": [{"id": "up", "name": "Up", "do": [{"op": "turn", "gear": "fx", "part": "a", "on": false}]},
                    {"id": "down", "name": "Down", "do": [{"op": "turn", "gear": "fx", "part": "a", "on": true},
                                                          {"op": "turn", "gear": "fx", "part": "b", "on": true}]}],
         "on": {"press": [{"op": "pick", "gear": "pedal", "part": "sw1", "option": "down"}],
                "release": [{"op": "pick", "gear": "pedal", "part": "sw1", "option": "up"}]}},
        {"kind": "switch", "index": 2, "on": {"press": [{"op": "pick", "gear": "pedal", "part": "sw1", "option": "down"}]}}]}
    var (rt, _) = runtime_of(d)
    rt.switch_event(rt.control_at(CK_SWITCH, 1), EV_PRESS)
    check rt.sent.map_it(it.midi_str) == @["cc ch1 cc1 127", "cc ch1 cc2 127"]
    rt.sent.set_len 0
    rt.switch_event(rt.control_at(CK_SWITCH, 1), EV_RELEASE)
    check rt.sent.map_it(it.midi_str) == @["cc ch1 cc1 0"]
    rt.sent.set_len 0
    check rt.press(2) == @["cc ch1 cc1 127", "cc ch1 cc2 127"]   # another switch choosing it

  test "states are checked: ids, a group that's there, the Pedal's own ids":
    var d = %*{"icapn": 1, "controls": [{"kind": "switch", "index": 1,
      "states": [{"id": "a"}, {"id": "a"}], "on": {"press": [{"op": "next", "gear": "pedal", "part": "sw1"}]}}]}
    expect LowerError: discard lower(d)
    d["controls"][0]["states"].elems[1] = %*{"id": "b", "group": "none"}
    expect LowerError: discard lower(d)
    d["controls"][0]["states"].elems[1] = %*{"id": "b"}
    discard lower(d)
    d["gear"] = %*{"pedal": {"toggles": [{"id": "sw2"}]}}
    expect LowerError: discard lower(d)

suite "a group keeps what store puts in it (snapshots, folded into groups)":
  proc runtime_of(doc: JsonNode): (Runtime, Symbols) =
    let (bytes, syms) = compile(lower(doc))
    var buf = bytes
    var rt = Runtime.init(load(buf))
    check rt.prog.verify == ""
    (rt, syms)

  proc press(rt: var Runtime, i: int): seq[string] =
    rt.switch_event(rt.control_at(CK_SWITCH, i), EV_PRESS)
    rt.switch_event(rt.control_at(CK_SWITCH, i), EV_RELEASE)
    for m in rt.sent: result.add m.midi_str
    rt.sent.set_len(0)

  proc state(rt: Runtime, syms: Symbols, m: string): string =
    rt.state_str(syms, syms.states.find(m))

  proc rig(): JsonNode =
    %*{"icapn": 1,
       "gear": {"drive": {"channel": 1, "toggles": [{"id": "on", "cc": 20}]},
                "delay": {"channel": 1, "toggles": [{"id": "on", "cc": 21}], "knobs": [{"id": "mix", "cc": 22}]},
                "amp": {"channel": 2, "lists": [{"id": "ch", "send": "pc", "options": [
                  {"id": "clean", "value": 0}, {"id": "lead", "value": 1}]}]},
                "pedal": {"knobs": [{"id": "n", "min": 0, "max": 9}]}},
       "groups": {"mine": {"name": "Mine", "sets": {"drive": {"on": false}, "delay": {"on": true, "mix": 40},
                                                    "amp": {"ch": "clean"}, "pedal": {"n": 3}}}},
       "controls": [
         {"kind": "switch", "index": 1, "on": {"press": [{"op": "toggle", "gear": "drive", "part": "on"}]}},
         {"kind": "switch", "index": 2, "on": {"press": [{"op": "toggle", "gear": "delay", "part": "on"}]}},
         {"kind": "switch", "index": 3, "on": {"press": [{"op": "pick", "gear": "amp", "part": "ch", "option": "lead"},
                                                        {"op": "knob", "gear": "delay", "part": "mix", "value": 90},
                                                        {"op": "knob", "gear": "pedal", "part": "n", "value": 7}]}},
         {"kind": "switch", "index": 4, "on": {"press": [{"op": "store", "group": "mine"}]}},
         {"kind": "switch", "index": 5, "on": {"press": [{"op": "apply", "group": "mine"}]}},
         {"kind": "switch", "index": 6, "on": {"press": [{"op": "clear", "group": "mine"}]}},
         {"kind": "switch", "index": 7, "label": "MINE", "light": {"when": {"group": "mine"}, "color": 2}}]}

  test "applied before anything's stored, it sets what it's written with":
    var (rt, syms) = runtime_of(rig())
    rt.power_on(); rt.sent.set_len(0)
    check rt.press(5) == @["pc ch2 prog0", "cc ch1 cc20 0", "cc ch1 cc21 127", "cc ch1 cc22 40"]
    check rt.state(syms, "pedal.n") == "3"

  test "store keeps what its parts are now, sending nothing; apply sets that, every kind, sent":
    var (rt, syms) = runtime_of(rig())
    rt.power_on(); rt.sent.set_len(0)
    discard rt.press(1)                                    # drive on
    discard rt.press(3)                                    # lead, mix 90, n 7 (the delay stays off)
    check rt.press(4).len == 0                             # stored
    discard rt.press(1); discard rt.press(2)               # drive off, delay on
    check rt.press(5) == @["pc ch2 prog1", "cc ch1 cc20 127", "cc ch1 cc21 0", "cc ch1 cc22 90"]
    check rt.state(syms, "pedal.n") == "7" and rt.state(syms, "amp.ch") == "lead"

  test "the rig matches it as last stored; clear turns off what it turns on as stored":
    var (rt, syms) = runtime_of(rig())
    rt.power_on(); rt.sent.set_len(0)
    let off_color = rt.led(rt.control_at(CK_SWITCH, 7)).color
    discard rt.press(5)                                    # as written: it matches
    let lit = rt.led(rt.control_at(CK_SWITCH, 7)).color
    check lit != off_color
    discard rt.press(1)                                    # drive on: it doesn't
    check rt.led(rt.control_at(CK_SWITCH, 7)).color == off_color
    discard rt.press(4)                                    # stored so: it matches again
    check rt.led(rt.control_at(CK_SWITCH, 7)).color == lit
    check rt.press(6) == @["cc ch1 cc20 0", "cc ch1 cc21 0"]   # stored on: the drive and the delay
    check rt.state(syms, "drive.on") == "false"

  test "kept with the rig's state, and through a program replaced live; written anew, it starts again":
    var (rt, syms) = runtime_of(rig())
    rt.power_on()
    discard rt.press(1); discard rt.press(4)               # stored: drive on
    let kept = rt.keep()
    var (rt2, _) = runtime_of(rig())
    rt2.restore(kept)
    rt2.sent.set_len(0)
    check rt2.press(5)[1] == "cc ch1 cc20 127"
    var d = rig()                                          # the editor changes the group
    d["groups"]["mine"]["sets"]["drive"]["on"] = %true
    d["groups"]["mine"]["sets"]["delay"]["on"] = %false
    var (rt3, _) = runtime_of(d)
    rt3.restore(kept)
    rt3.sent.set_len(0)
    let sent = rt3.press(5)
    check "cc ch1 cc21 0" in sent and "cc ch1 cc20 127" in sent   # as now written
    discard syms

  test "the group a list's option names: stored and applied as the list says":
    var d = rig()
    d["groups"]["other"] = %*{"sets": {"drive": {"on": true}}}
    d["gear"]["pedal"]["lists"] = %*[{"id": "which", "options": [{"id": "a", "group": "mine"}, {"id": "b", "group": "other"}]}]
    d["controls"][3]["on"]["press"] = %*[{"op": "store", "group": {"option": "pedal", "part": "which"}}]
    d["controls"][4]["on"]["press"] = %*[{"op": "apply", "group": {"option": "pedal", "part": "which"}}]
    var (rt, _) = runtime_of(d)
    rt.power_on(); rt.sent.set_len(0)
    discard rt.press(3)                                    # lead, mix 90
    discard rt.press(4)                                    # into mine (the list's on a)
    check rt.press(5)[0] == "pc ch2 prog1"

  test "snapshots, recall and a store with no group are refused, saying what does it now":
    for (d, says) in [
        (%*{"icapn": 1, "snapshots": [{"id": "s", "gear": []}]}, "`snapshots`, which are gone"),
        (%*{"icapn": 1, "controls": [{"kind": "switch", "index": 1, "on": {"press": [{"op": "recall", "snapshot": "s"}]}}]},
         "`recall` is gone"),
        (%*{"icapn": 1, "controls": [{"kind": "switch", "index": 1, "on": {"press": [{"op": "store", "snapshot": "s"}]}}]},
         "snapshots are gone"),
        (%*{"icapn": 1, "controls": [{"kind": "switch", "index": 1, "on": {"press": [{"op": "store", "group": "nope"}]}}]},
         "no group 'nope'")]:
      try:
        discard lower(d)
        check false
      except LowerError as e:
        check says in e.msg
        if says notin e.msg: echo e.msg
    # Nor does the program have them any more (format 16): a v0.2 tree's are refused too.
    for op in ["store", "recall"]:
      expect CompileError:
        discard compile(%*{"icapn_dsl": "0.2", "device": {"name": "t"}, "state": [{"id": "a", "type": "bool"}],
                           "controls": [{"id": "s1", "kind": "switch", "index": 1,
                                         "on": {"press": [{"op": op, "snapshot": "s"}]}}]})

suite "pads (PADS.md)":
  proc pads_doc(): JsonNode =
    var g = %*{"name": AKAI_PADS_NAME, "channel": 10}
    akai_pads(g)
    %*{"icapn": 1, "gear": {"pads": g}, "controls": [
      {"kind": "switch", "index": 1, "label": "LOOP",
       "on": {"press": [{"op": "press", "gear": "pads", "part": "a1"}]},
       "light": {"pad": "pads", "part": "a1"}},
      {"kind": "switch", "index": 2,
       "on": {"press": [{"op": "press", "gear": "pads", "part": "b3"}]},
       "light": {"pad": "pads", "part": "b3"}}]}

  test "a switch pressing a pad, its light the pad's color, is the pedal's pad record":
    let doc = pads_doc()
    let sp = split(doc, nil)
    check sp.advanced.len == 0
    let ctl = parse_json(sp.controls)
    check ctl["switches"][0] == %*{"label": "LOOP", "send_mode": "pad", "channel": 10, "pad": {"bank": "A", "index": 1}}
    check ctl["switches"][1] == %*{"send_mode": "pad", "channel": 10, "pad": {"bank": "B", "index": 3}}

  test "a pad record reads back as that switch, on Akai pads gear merge makes; and splits again the same":
    let ctl = %*{"switches": [{"label": "LOOP", "send_mode": "pad", "channel": 10, "pad": {"bank": "A", "index": 1}},
                              {"send_mode": "pad", "channel": 10, "pad": {"bank": "B", "index": 3}},
                              {"send_mode": "pad", "channel": 4, "pad": {"bank": "A", "index": 2}}]}
    let back = merge($ctl, nil).doc
    check back["gear"]["pads"]["name"].get_str == AKAI_PADS_NAME and back["gear"]["pads"]["channel"].get_int == 10
    check back["gear"]["pads"]["pads"].len == 16
    check back["gear"]["pads"]["pads"][0] == %*{"id": "a1", "name": "A1", "note": 36}
    check back["gear"]["pads_2"]["channel"].get_int == 4      # another channel: gear of its own
    check back["controls"][0] == %*{"kind": "switch", "index": 1, "label": "LOOP",
      "on": {"press": [{"op": "press", "gear": "pads", "part": "a1"}]}, "light": {"pad": "pads", "part": "a1"}}
    check back["controls"][1]["on"]["press"][0]["part"].get_str == "b3"
    check back["controls"][2]["light"] == %*{"pad": "pads_2", "part": "a2"}
    let sp = split(back, ctl)
    check sp.advanced.len == 0 and sp.source == ""          # the records say it all
    let again = parse_json(sp.controls)
    for i in 0 .. 2: check again["switches"][i] == ctl["switches"][i]
    check pads_doc()["gear"]["pads"] == back["gear"]["pads"]  # the gear Known gear makes

  test "a pad a record can't reach, or one something else uses, is the program's":
    proc advanced_switches(doc: JsonNode): seq[int] =
      for c in parse_json(split(doc, nil).controls)["switches"].get_elems.pairs.to_seq:
        if c[1]{"advanced"}.get_bool(false): result.add c[0] + 1
    var doc = pads_doc()
    doc["gear"]["pads"]["pads"][0]["note"] = %60                    # no record has note 60
    check advanced_switches(doc) == @[1]
    doc = pads_doc()
    doc["controls"][1]["light"] = %*{"pad": "pads", "part": "a1"}   # switch 2 shows A1's color
    check advanced_switches(doc) == @[1, 2]
    doc = pads_doc()
    doc["controls"][0].delete "light"                               # no light: not the pedal's pad
    check advanced_switches(doc) == @[1]
    doc = pads_doc()
    doc["gear"]["pads"]["pads"][0]["do"] = %*[{"op": "send", "midi": [{"cc": 20, "value": 1}]}]
    check advanced_switches(doc) == @[1]                            # A1 has steps of its own

  var kept: seq[seq[uint8]]                  # (a program the runtime reads in place)
  proc pads_runtime(doc: JsonNode): (Runtime, Symbols) =
    let (bytes, syms) = compile(lower(doc))
    kept.add bytes
    var rt = Runtime.init(load(kept[^1]))
    check rt.prog.verify == ""
    (rt, syms)

  proc took(rt: var Runtime): seq[string] =
    for m in rt.sent: result.add m.midi_str
    rt.sent.set_len(0)

  proc used_doc(): JsonNode =
    result = pads_doc()
    result["gear"]["pads"]["pads"][0]["do"] = %*[{"op": "send", "midi": [{"cc": 20, "value": 1}]}]
    result["controls"] = %*[
      {"kind": "switch", "index": 1, "on": {"press": [{"op": "press", "gear": "pads", "part": "a2"}]},
       "light": {"pad": "pads", "part": "a1"}},
      {"kind": "switch", "index": 2, "on": {"press": [{"op": "if",
        "cond": {"eq": [{"pad": "pads", "part": "a1"}, 5]},
        "then": [{"op": "send", "channel": 1, "midi": [{"cc": 30, "value": 127}]}],
        "else": [{"op": "if", "cond": {"eq": [{"pad": "pads", "part": "a1"}, 0]},
                  "then": [{"op": "send", "channel": 1, "midi": [{"cc": 30, "value": 0}]}],
                  "else": [{"op": "send", "channel": 1, "midi": [{"cc": 30, "value": 64}]}]}]}]}},
      {"kind": "switch", "index": 3, "light": {"by": {"option": "pedal", "part": "mode"},
                                               "colors": {"a": 1, "b": {"pad": "pads", "part": "b2"}}},
       "on": {"press": [{"op": "next", "gear": "pedal", "part": "mode"}]}}]
    result["gear"]["pedal"] = %*{"lists": [{"id": "mode", "options": [{"id": "a"}, {"id": "b"}]}]}

  test "a pad the program reads is a memory: the computer's color, its steps when it changes":
    var (rt, syms) = pads_runtime(used_doc())
    check "pads.a1" in syms.states and "pads.b2" in syms.states and "pads.a2" notin syms.states
    let a1 = syms.states.find("pads.a1")
    let sw1 = rt.control_at(CK_SWITCH, 1)
    check rt.led(sw1).color == pad_code(0)                   # dark till the computer says
    rt.inbound(IE_NOTE, 7, 36, 5)                             # red, solid at 100% (channel 7)
    check rt.value(a1) == 6 * 128 + 5 and rt.took == @["cc ch10 cc20 1"]
    check rt.led(sw1).color == pad_code(6 * 128 + 5) and rt.led(sw1).color.is_pad_code
    rt.inbound(IE_NOTE, 7, 36, 5)                             # the same again: no change, no steps
    check rt.took.len == 0
    rt.inbound(IE_NOTE, 16, 36, 21)                           # green, blinking 1/2 (channel 16)
    check rt.value(a1) == 15 * 128 + 21 and rt.took == @["cc ch10 cc20 1"]
    rt.inbound(IE_NOTE, 3, 36, 0)                             # velocity 0: dark
    check rt.value(a1) == 0 and rt.took == @["cc ch10 cc20 1"]
    rt.inbound(IE_NOTE, 7, 36, 5)
    discard rt.took
    rt.inbound(IE_NOTE, 1, 37, 9)                             # A2's note: nothing reads A2
    rt.inbound(IE_CC, 7, 36, 0)                               # a CC on A1's number: not a color
    check rt.value(a1) == 6 * 128 + 5 and rt.took.len == 0

  test "pressing a pad from a program: Note On, Note Off when let go; its color in a condition and a light":
    var (rt, syms) = pads_runtime(used_doc())
    let sw1 = rt.control_at(CK_SWITCH, 1)
    rt.switch_event(sw1, EV_PRESS)
    check rt.took == @["note ch10 n37 127"]
    rt.switch_event(sw1, EV_RELEASE)
    check rt.took == @["note ch10 n37 0"]                     # (sent as a Note Off)
    proc press(rt: var Runtime, i: int): seq[string] =
      rt.switch_event(rt.control_at(CK_SWITCH, i), EV_PRESS)
      rt.switch_event(rt.control_at(CK_SWITCH, i), EV_RELEASE)
      rt.took
    check rt.press(2) == @["cc ch1 cc30 0"]                   # dark
    rt.inbound(IE_NOTE, 1, 36, 5)                             # red at 10%: still red
    discard rt.took
    check rt.press(2) == @["cc ch1 cc30 127"]
    rt.inbound(IE_NOTE, 9, 36, 45)                            # blue, pulsing
    discard rt.took
    check rt.press(2) == @["cc ch1 cc30 64"]
    let sw3 = rt.control_at(CK_SWITCH, 3)                     # lit by the Pedal's mode: on b, B2's color
    check rt.led(sw3).color >= 0
    discard rt.press(3)
    check rt.led(sw3).color == pad_code(0)
    rt.inbound(IE_NOTE, 12, 45, 13)
    check rt.led(sw3).color == pad_code(11 * 128 + 13)
    check syms.states.len > 0

  test "a pad is refused only where it can't be: a light that isn't one pad, a pad that isn't there":
    var doc = used_doc()
    doc["controls"][0]["light"] = %*{"pad": "pads", "part": "z9"}
    check "has no pad 'z9'" in refusal(doc)
    doc = used_doc()
    doc["controls"][0]["light"] = %*{"pad": "pads", "part": "a1", "color": 3}
    check "controls[0].light: no key `color` in a light" in refusal(doc)
    doc = used_doc()
    doc["gear"]["pads"]["pads"][0]["color"] = %3
    check "gear.pads.pads[0]: no key `color` in pad" in refusal(doc)

suite "pads you play: a controller's pad as a control (CONTROLLERS.md)":
  proc mpk_doc(): JsonNode =
    %*{"icapn": 1, "name": "MPK",
       "gear": {"mpk": {"name": "MPK pads", "channel": 10, "pads": [
                  {"id": "a1", "name": "A1", "note": 36}, {"id": "a2", "name": "A2", "note": 37},
                  {"id": "a3", "name": "A3", "note": 38}]},
                "daw": {"name": "DAW", "channel": 1, "toggles": [{"id": "rec", "cc": 20}]}},
       "controls": [
         {"kind": "pad", "gear": "mpk", "part": "a1", "label": "REC",
          "on": {"press": [{"op": "toggle", "gear": "daw", "part": "rec"}],
                 "release": [{"op": "send", "channel": 2, "midi": [{"cc": 7, "value": 0}]}],
                 "hold": [{"op": "send", "channel": 2, "midi": [{"cc": 5, "value": 1}]}]},
          "light": {"when": {"on": "daw", "part": "rec"}, "color": 1}},
         {"kind": "pad", "gear": "mpk", "part": "a2",
          "states": [{"id": "x", "name": "X", "color": 4, "dim": true}, {"id": "y", "name": "Y", "color": 6}],
          "on": {"press": [{"op": "next", "gear": "pedal", "part": "pad_mpk_a2"}],
                 "doubletap": [{"op": "send", "channel": 3, "midi": [{"cc": 9, "value": 9}]}]}},
         {"kind": "switch", "index": 1, "on": {"press": [{"op": "toggle", "gear": "daw", "part": "rec"}]},
          "light": {"when": {"on": "daw", "part": "rec"}, "color": 2}}]}

  proc player_of(doc: JsonNode): Player =
    let sp = split(doc, nil)
    check sp.program.len > 0
    check "pad mpk/a1" in sp.advanced
    var prog = load(sp.program)
    check prog.verify == ""
    result = Player.init(prog, switches = 10, pedals = 2)

  proc took(pl: var Player): seq[string] =
    for m in pl.take_midi(): result.add &"{m.kind} ch{m.channel} {m.data1} {m.data2}"

  test "the color a light sends: the nearest of Akai's palette, solid at the nearest brightness, blinking 1/4":
    check nearest_pad_index(0xFF0000) == 5 and nearest_pad_index(0x0000FF) == 45
    check nearest_pad_index(0xFFFFFF) == 3 and nearest_pad_index(0) == 0
    check pad_light(pack_look(0xFF0000, 100), false) == 6 * 128 + 5      # channel 7: 100%
    check pad_light(pack_look(0xFF0000, 10), false) == 0 * 128 + 5       # channel 1: 10% (the rig's off)
    check pad_light(pack_look(0xFF0000, 72), false) == 4 * 128 + 5       # 75% is nearest
    check pad_light(pack_look(0xFF0000, 100), true) == PAD_BLINK * 128 + 5   # channel 15
    check pad_light(pack_look(0xFF0000, 0), false) == 0 and pad_light(0, false) == 0
    check pad_light(pad_code(9 * 128 + 21), false) == 9 * 128 + 21       # another pad's: as it is
    check pad_message_of(0) == (1, 0) and pad_message_of(6 * 128 + 5) == (7, 5)

  test "a Note On on its note and channel presses it; Note Off or velocity 0 lets it go":
    var pl = player_of(mpk_doc())
    pl.resync()
    discard pl.took
    pl.midi_in(note_on(10, 36, 100), 1000)
    check pl.took == @["MIDI_CC ch1 20 127", "MIDI_NOTE_ON ch7 36 4"]   # REC on; A1 lit (red, 100%)
    pl.midi_in(note_on(10, 36, 0), 1100)                               # velocity 0: let go
    check pl.took == @["MIDI_CC ch2 7 0"]
    pl.midi_in(note_on(10, 36, 100), 1200)
    pl.midi_in(note_off(10, 36), 1300)
    check pl.took == @["MIDI_CC ch1 20 0", "MIDI_CC ch2 7 0", "MIDI_NOTE_ON ch1 36 4"]   # REC off: off 10%
    pl.midi_in(note_on(11, 36, 100), 1400)                             # another channel: not it
    pl.midi_in(note_on(10, 40, 100), 1400)                             # another note
    check pl.took.len == 0

  test "held and double-tapped as a switch is":
    var pl = player_of(mpk_doc())
    pl.resync()
    discard pl.took
    pl.midi_in(note_on(10, 36, 100), 1000)
    discard pl.took
    pl.tick(1000 + 2100)                                                # hold: past the rig's hold time
    check pl.took == @["MIDI_CC ch2 5 1"]
    pl.midi_in(note_off(10, 36), 3200)
    discard pl.took
    pl.midi_in(note_on(10, 37, 90), 4000)                               # A2 double-tapped: its press waits
    pl.midi_in(note_off(10, 37), 4050)
    pl.midi_in(note_on(10, 37, 90), 4150)
    pl.midi_in(note_off(10, 37), 4200)
    pl.tick(4600)
    check pl.took == @["MIDI_CC ch3 9 9"]                               # (no press: still on X)
    pl.midi_in(note_on(10, 37, 90), 5000)
    pl.tick(5400)
    check pl.took == @["MIDI_NOTE_ON ch7 37 40"]                        # its press: Y, blue at 100%

  test "its light goes with the rig's state, then whenever it changes; a footswitch's change lights it too":
    var pl = player_of(mpk_doc())
    check pl.has_pads
    pl.power_on()
    check pl.took.len == 0                                              # (not before the rig's state)
    pl.resync()
    check pl.took == @["MIDI_CC ch1 20 0", "MIDI_NOTE_ON ch1 36 4", "MIDI_NOTE_ON ch1 37 29"]   # (A3: no control)
    pl.switch_edge(0, true, 2000)                                       # switch 1 turns REC on: A1 lit
    check pl.took == @["MIDI_CC ch1 20 127", "MIDI_NOTE_ON ch7 36 4"]
    pl.switch_edge(0, false, 2100)
    check pl.took.len == 0                                              # (the same color: nothing)
    check pl.took.len == 0

  test "its lights again as its gear's refresh says (2 s unless it says; 0: never)":
    var doc = mpk_doc()
    var pl = player_of(doc)
    pl.resync()                                                         # (at 0)
    discard pl.took
    check pl.pads_due(1900).len == 0
    check pl.pads_due(2000).len == 2 and pl.pads_due(2100).len == 0     # every pad of the gear, then not till 4 s
    check pl.pads_due(4000) == @[note_on(1, 36, 4), note_on(1, 37, 29)]
    check pl.took.len == 0                                              # (the caller's to send, unlogged)
    doc["gear"]["mpk"]["refresh"] = %5
    pl = player_of(doc)
    pl.resync()
    check pl.pads_due(4900).len == 0 and pl.pads_due(5000).len == 2
    doc["gear"]["mpk"]["refresh"] = %0
    pl = player_of(doc)
    pl.resync()
    check pl.pads_due(600_000).len == 0
    doc["gear"]["mpk"]["refresh"] = %32
    check "its refresh is whole seconds, 0 (never) to 31" in refusal(doc)
    doc["gear"]["mpk"]["refresh"] = %1.5
    check "its refresh is whole seconds" in refusal(doc)
    doc = mpk_doc()
    doc["gear"]["daw"]["refresh"] = %2
    check "it has no pads" in refusal(doc)

  test "a pad with a control isn't pressed, read or colored by the computer":
    var doc = mpk_doc()
    doc["controls"][2]["on"]["press"] = %*[{"op": "press", "gear": "mpk", "part": "a1"}]
    check "is one you play" in refusal(doc)
    doc = mpk_doc()
    doc["controls"][2]["light"] = %*{"pad": "mpk", "part": "a2"}
    check "is one you play" in refusal(doc)
    doc = mpk_doc()
    doc["gear"]["mpk"]["pads"][0]["do"] = %*[{"op": "send", "midi": [{"cc": 1, "value": 1}]}]
    check "is one you play" in refusal(doc)
    doc = mpk_doc()                                                     # one without a control: as before
    doc["controls"][2]["light"] = %*{"pad": "mpk", "part": "a3"}
    check refusal(doc) == ""
    var pl = player_of(doc)
    pl.resync()
    discard pl.took
    pl.midi_in(note_on(7, 38, 5), 100)                                  # A3's color: switch 1 shows it
    check pl.switch_rgb(0) == pad_code(6 * 128 + 5)

  test "refused: a pad that isn't there, two controls on one pad, a key a pad hasn't, the Pedal's":
    var doc = mpk_doc()
    doc["controls"][0]["part"] = %"z9"
    check "has no pad 'z9'" in refusal(doc)
    doc = mpk_doc()
    doc["controls"].add %*{"kind": "pad", "gear": "mpk", "part": "a1"}
    check "more than one control" in refusal(doc)
    doc = mpk_doc()
    doc["controls"][0]["index"] = %3
    check "no key `index` in a pad control" in refusal(doc)
    doc = mpk_doc()
    doc["controls"][0]["on"]["rotate"] = %*[]
    check "no key `rotate`" in refusal(doc)
    doc = mpk_doc()
    doc["controls"][0]["kind"] = %"pda"
    check "did you mean `pad`" in refusal(doc)

  test "the pedal's own color messages heard back (a host routing its output into it) aren't presses":
    var doc = mpk_doc()
    doc["gear"]["mpk"]["channel"] = %7                    # (lit is channel 7: an echo lands on the pad)
    doc["gear"]["mpk"]["pads"][0]["note"] = %4            # (an MPK mode's A1: its note is what it sends)
    var pl = player_of(doc)
    var t = 1000'i64
    var sent: seq[string]
    proc loop(pl: var Player, t: var int64, rounds = 6) =
      for r in 0 ..< rounds:                              # everything it sends, straight back in
        let got = pl.take_midi()
        for m in got:
          sent.add &"{m.kind} ch{m.channel} {m.data1} {m.data2}"
          t += 5
          pl.midi_in(m, t)
        t += 20
        pl.tick(t)
    pl.resync()
    pl.loop(t)
    check sent == @["MIDI_CC ch1 20 0", "MIDI_NOTE_ON ch1 4 4", "MIDI_NOTE_ON ch1 37 29"]
    sent.set_len(0)
    pl.midi_in(note_on(7, 4, 100), t)                     # A1 pressed, once
    pl.midi_in(note_off(7, 4), t + 50)
    t += 100
    pl.loop(t)
    check sent == @["MIDI_CC ch1 20 127", "MIDI_CC ch2 7 0", "MIDI_NOTE_ON ch7 4 4"]   # (its light came back: no press)
    sent.set_len(0)
    t += 3000
    let again = pl.pads_due(t)                            # the refresh, heard back
    check again.len == 2
    for m in again: pl.midi_in(m, t + 10)
    pl.loop(t)
    check sent.len == 0
    t += 2000                                             # long after: a Note On like it is a press
    pl.midi_in(note_on(7, 4, 4), t)
    pl.midi_in(note_off(7, 4), t + 50)
    t += 100
    sent.set_len(0)
    pl.loop(t)
    check sent == @["MIDI_CC ch1 20 0", "MIDI_CC ch2 7 0", "MIDI_NOTE_ON ch1 4 4"]

suite "a MiniLab 3's knobs, faders and pads (CONTROLLERS.md)":
  # As the owner's MiniLab 3 is in DAW mode (2026-12-26): knobs 1, 2 CC 86, 87 and fader 1
  # CC 14 on channel 1, absolute; pads 1, 2 notes 36, 37 on channel 10.
  proc turns(gid, kid: string): JsonNode =
    %*{"op": "knob", "gear": gid, "part": kid, "value": {"input": "position"}}
  proc lab_doc(encoding = "absolute"): JsonNode =
    result = %*{"icapn": 1, "name": "Lab",
       "gear": {
         "muff": {"name": "Guitar", "channel": 2, "knobs": [   # (named as the owner's: the pedal's names)
                    {"id": "level", "name": "Muff Level", "cc": 20},
                    {"id": "tone", "name": "Muff Tone", "cc": 21, "min": 0, "max": 10}]},
         "lab": {"name": "MiniLab 3", "channel": 1, "pad_channel": 10, "controller": "minilab3",
                 "dials": [{"id": "k1", "name": "Knob 1", "cc": 86}, {"id": "k2", "name": "Knob 2", "cc": 87}],
                 "faders": [{"id": "f1", "name": "Fader 1", "cc": 14}],
                 "pads": [{"id": "p1", "name": "Pad 1", "note": 36}, {"id": "p2", "name": "Pad 2", "note": 37}]},
         "daw": {"name": "DAW", "channel": 3, "toggles": [{"id": "rec", "cc": 30}]}},
       "controls": [
         {"kind": "dial", "gear": "lab", "part": "k1", "on": {"change": [turns("muff", "level")]}},
         {"kind": "dial", "gear": "lab", "part": "k2", "on": {"change": [turns("muff", "tone")]}},
         {"kind": "fader", "gear": "lab", "part": "f1", "on": {"change": [turns("muff", "level")]}},
         {"kind": "pad", "gear": "lab", "part": "p2", "on": {"press": [{"op": "toggle", "gear": "daw", "part": "rec"}]},
          "light": {"when": {"on": "daw", "part": "rec"}, "color": 1}},
         {"kind": "switch", "index": 1, "edit_knobs": [{"gear": "muff", "part": "level"}, {"gear": "muff", "part": "tone"}]},
         {"kind": "switch", "index": 2, "on": {"press": [{"op": "knob", "gear": "muff", "part": "level", "value": 100}]}},
         {"kind": "switch", "index": 3, "on": {"press": [{"op": "knob", "gear": "muff", "part": "level", "value": 0}]}}]}
    if encoding != "absolute": result["gear"]["lab"]["encoding"] = %encoding

  test "read back from the pedal (its config and source), its knobs, faders and pads are all there":
    let doc = lab_doc()
    let sp = split(doc, nil)
    let back = merge(sp.controls, source_json(sp.source))
    check back.dropped.len == 0
    for ct in doc["controls"]:
      if ct["kind"].get_str in ["dial", "fader", "pad"]: check ct in back.doc["controls"].get_elems

  proc player_of(doc: JsonNode): Player =
    let sp = split(doc, nil)
    check sp.program.len > 0
    check "dial lab/k1" in sp.advanced and "fader lab/f1" in sp.advanced and "pad lab/p2" in sp.advanced
    var prog = load(sp.program)
    check prog.verify == ""
    result = Player.init(prog, switches = 10, pedals = 2)

  proc took(pl: var Player): seq[string] =
    for m in pl.take_midi(): result.add &"{m.kind} ch{m.channel} {m.data1} {m.data2}"

  proc hex(b: seq[uint8]): string =
    for x in b: result.add to_hex(int(x), 2) & " "
    result.strip

  proc lines_of(m: seq[uint8], k: int): string =
    var k = k
    var l1, l2: string
    while m[k] != 0: (l1.add char(m[k]); inc k)
    k += 2
    while m[k] != 0: (l2.add char(m[k]); inc k)
    l1 & "|" & l2

  proc said(pl: var Player): seq[string] =
    ## What went to the MiniLab: "init", "color <place>", "text <line 1>|<line 2>",
    ## "<type> <bar> <line 1>|<line 2>" (a popup).
    for m in pl.take_sysex():
      if m == minilab_init(): result.add "init"
      elif m.len > 9 and m[6] == 0x02 and m[8] == 0x16: result.add "color " & $MINILAB_PAD_IDS.find(m[9])
      elif m.len > 16 and m[6] == 0x04 and m[9] == 0x1F: result.add &"{m[10]} {m[12]} " & m.lines_of(16)
      elif m.len > 10 and m[6] == 0x04 and m[9] == 0x01: result.add "text " & m.lines_of(10)
      else: result.add m.hex

  proc popups(pl: var Player): seq[string] =
    for x in pl.said:
      if not x.starts_with("text") and not x.starts_with("color") and x != "init": result.add x

  proc level(pl: Player): int =
    let p = pl.rt.prog
    for s in 0 ..< p.count(H_STATES):
      if p.str(p.state_id(s)) == "muff.level": return pl.rt.value(s)
    -100

  proc ready(doc: JsonNode = lab_doc()): Player =
    ## Its rig's state sent, its resting text the rig's name: a MiniLab beside it, its screen free.
    result = player_of(doc)
    result.resync()
    discard result.took
    result.set_lab_rest("Lab", "")
    result.tick(10)
    discard result.take_sysex()

  test "the messages, from the one table (controllers.nim)":
    check minilab_init().hex == "F0 00 20 6B 7F 42 02 02 40 6A 21 F7"
    check minilab_color(0, 0x7F0000).hex == "F0 00 20 6B 7F 42 02 02 16 34 7F 00 00 F7"
    check minilab_color(8, 0x00007F).hex == "F0 00 20 6B 7F 42 02 02 16 44 00 00 7F F7"
    check minilab_popup(PK_KNOB, 64, "Muff Level", "64").hex ==             # (as the owner's MiniLab showed it)
      "F0 00 20 6B 7F 42 04 02 60 1F 03 02 40 00 00 01 4D 75 66 66 20 4C 65 76 65 6C 00 02 36 34 00 F7"
    check minilab_text("Lab", "Page 2").hex ==
      "F0 00 20 6B 7F 42 04 02 60 01 4C 61 62 00 02 50 61 67 65 20 32 00 F7"
    check minilab_popup(PK_FADER, 0, "x".repeat(40), "é").len == 9 + 6 + 1 + 31 + 2 + 2 + 1 + 1   # (é: 2 bytes, each '?')
    check minilab_text("y".repeat(40), "").len == 9 + 1 + 31 + 2 + 1 + 1
    # the palette color as 7-bit RGB, at its brightness, floored as the LEDs are
    check minilab_rgb(pack_look(0xFF0000, 100)) == 0x7F0000
    check minilab_rgb(pack_look(0xFF8000, 10)) == 0x0D0600
    check minilab_rgb(pack_look(0x0000FF, 1)) == 0x000001         # (faint, still colored)
    check minilab_rgb(pack_look(0xFF0000, 0)) == 0 and minilab_rgb(0) == 0
    # its Identity Reply, as the owner's sent it
    check reply_manufacturer([0xF0'u8, 0x7E, 0x7F, 0x06, 0x02, 0x00, 0x20, 0x6B, 0x02, 0x00, 0x04, 0x04, 0x45, 0x00, 0x02, 0x01, 0xF7]) == ord(DL_MINILAB3)
    check reply_manufacturer([0xF0'u8, 0x7E, 0x00, 0x06, 0x02, 0x47, 0x55, 0x00, 0xF7]) == ord(DL_AKAI)
    check reply_manufacturer([0xF0'u8, 0x7E, 0x10, 0x06, 0x02, 0x41, 0x10, 0x01, 0xF7]) == -2
    check reply_manufacturer([0xF0'u8, 0x7E, 0x7F, 0x06, 0x01, 0xF7]) == -1
    check is_minilab_message([0xF0'u8, 0x00, 0x20, 0x6B, 0x7F, 0x42, 0x02, 0x00, 0x40, 0x63, 0x00, 0xF7])   # its bank report
    check turn_of(EN_RELATIVE, 65) == 1 and turn_of(EN_RELATIVE, 61) == -3
    check turn_of(EN_TWOS, 2) == 2 and turn_of(EN_TWOS, 127) == -1
    # absolute: the change; an end again a step past it; the first only where it is, but at an end
    check absolute_turn(10, 12) == 2 and absolute_turn(12, 11) == -1 and absolute_turn(40, 40) == 0
    check absolute_turn(126, 127) == 1 and absolute_turn(127, 127) == 1 and absolute_turn(127, 125) == -2
    check absolute_turn(1, 0) == -1 and absolute_turn(0, 0) == -1 and absolute_turn(0, 1) == 1
    check absolute_turn(-1, 64) == 0 and absolute_turn(-1, 127) == 1 and absolute_turn(-1, 0) == -1

  test "its init only when it's newly there, never on a rig loaded; its screen held back after it":
    var pl = player_of(lab_doc())
    pl.resync()
    discard pl.took
    check pl.said == @["color 1"]                                       # Pad 2's color (no init: not asked)
    check pl.take_sysex().len == 0                                      # (no resting text yet: io_core gives it)
    pl.set_lab_rest("Lab", "")
    pl.tick(100)
    check pl.said == @["text Lab|"]                                     # the rig's name
    pl.set_lab_rest("Lab", "")
    pl.tick(200)
    check pl.said.len == 0                                              # (the same: once)
    check pl.minilab_init(1000)                                         # newly there (io_core says)
    check pl.said == @["init"]
    pl.midi_in(cc(1, 86, 1), 1100)                                      # a turn under its "Bank A" popup
    pl.midi_in(cc(1, 86, 3), 1200)
    check pl.took == @["MIDI_CC ch2 20 66"]                             # (it moves the Level all the same)
    check pl.said.len == 0                                              # but nothing to its screen
    check pl.next_due in 1 .. 2500
    pl.tick(2499)
    check pl.said.len == 0
    pl.tick(2500)                                                       # 1.5 s on: its text again
    check pl.said == @["text Lab|"]
    pl.midi_in(cc(1, 86, 4), 2600)                                      # and popups
    check pl.popups == @["3 67 Muff Level|67"]
    pl.resync()                                                         # the rig's state again (a rig loaded)
    discard pl.took
    check pl.said == @["color 1", "text Lab|"]                          # its text again, no init
    var d = lab_doc()                                                   # a rig without a MiniLab: no init
    d["gear"]["lab"]["controller"] = %"akai"
    var akai = player_of(d)
    check not akai.minilab_init(1000) and akai.take_sysex().len == 0

  test "an absolute knob: the change from the last; its end again a step on; the first where it is":
    var pl = ready()
    pl.midi_in(cc(1, 86, 100), 1000)                                    # the baseline: nothing
    check pl.took.len == 0 and pl.level == -1
    check pl.popups == @["3 64 Muff Level|64"]                          # (answered all the same)
    pl.midi_in(cc(1, 86, 103), 1100)                                    # +3 from the start (64)
    check pl.took == @["MIDI_CC ch2 20 67"]
    pl.midi_in(cc(1, 86, 90), 1200)                                     # -13
    check pl.took == @["MIDI_CC ch2 20 54"]
    pl.midi_in(cc(1, 86, 127), 1300)                                    # to its top (+37)
    check pl.took == @["MIDI_CC ch2 20 91"]
    for k in 0 ..< 5: pl.midi_in(cc(1, 86, 127), 1400 + k)             # turned on past it: 127 again, +1 each
    check pl.took == @["MIDI_CC ch2 20 92", "MIDI_CC ch2 20 93", "MIDI_CC ch2 20 94", "MIDI_CC ch2 20 95", "MIDI_CC ch2 20 96"]
    check pl.popups[^1] == "3 96 Muff Level|96"
    pl.midi_in(cc(1, 86, 126), 1500)                                    # back: down at once
    check pl.took == @["MIDI_CC ch2 20 95"]
    discard pl.pad_lights({DL_MINILAB3})                                # it answers after a gap: afresh
    discard pl.take_sysex()
    pl.midi_in(cc(1, 86, 10), 1600)                                     # the baseline again
    check pl.took.len == 0
    pl.midi_in(cc(1, 86, 12), 1700)
    check pl.took == @["MIDI_CC ch2 20 97"]
    discard pl.pad_lights({DL_MINILAB3})
    pl.midi_in(cc(1, 86, 127), 1800)                                    # the first after it, at its top: +1
    check pl.took == @["MIDI_CC ch2 20 98"]
    pl.midi_in(cc(1, 86, 127), 1810)
    check pl.took == @["MIDI_CC ch2 20 99"]
    pl.switch_edge(2, true, 2000)                                       # switch 3: the Level to 0
    pl.switch_edge(2, false, 2050)
    pl.tick(2600)
    discard pl.took
    for k in 0 ..< 3: pl.midi_in(cc(1, 86, 0), 2700 + k)               # the MiniLab at its bottom, turned on down
    check pl.took.len == 0 and pl.level == 0                            # (the Level stays at its end)
    pl.midi_in(cc(1, 86, 1), 2800)                                      # turned up: up at once
    check pl.took == @["MIDI_CC ch2 20 1"]

  test "a relative knob moves its gear knob and sends its CC":
    var pl = ready(lab_doc("relative"))
    pl.midi_in(cc(1, 86, 65), 1000)                                     # +1: from the start (64)
    check pl.took == @["MIDI_CC ch2 20 65"]
    check pl.level == 65
    check pl.popups == @["3 65 Muff Level|65"]
    pl.midi_in(cc(1, 86, 60), 1100)                                     # -4
    check pl.took == @["MIDI_CC ch2 20 61"] and pl.level == 61
    pl.midi_in(cc(1, 86, 64), 1200)                                     # no turn
    check pl.took.len == 0
    pl.midi_in(cc(2, 86, 65), 1300)                                     # another channel: not it
    check pl.took.len == 0
    for k in 0 ..< 2: pl.midi_in(cc(1, 87, 66), 1400)                   # the 0..10 tone at 5 (64 of 127): +2 a message
    check pl.took == @["MIDI_CC ch2 21 5"]                              # (68 of 127: still 5, known now)
    pl.midi_in(cc(1, 87, 66), 1500)
    check pl.took == @["MIDI_CC ch2 21 6"]                              # 70 of 127: 6

  test "a change from anywhere else goes to its screen as text for 2 s, then its resting text":
    var pl = ready()
    pl.switch_edge(1, true, 1000)                                       # switch 2: level 100
    pl.switch_edge(1, false, 1050)
    pl.tick(1600)
    check pl.took == @["MIDI_CC ch2 20 100"] and pl.level == 100
    check pl.said == @["text Muff Level|100"]                           # (no popup: it'd show none)
    pl.tick(3599)
    check pl.said.len == 0
    check pl.next_due in 1 .. 3600
    pl.tick(3600)                                                       # 2 s on: the rig's name again
    check pl.said == @["text Lab|"]
    pl.set_lab_rest("Lab", "Page 2")                                    # a page changed
    pl.tick(3700)
    check pl.said == @["text Lab|Page 2"]
    pl.switch_edge(0, true, 4000)                                       # switch 1 held: editing its knobs
    pl.tick(6100)
    check pl.knob_editing
    discard pl.took
    discard pl.said
    pl.encoder_rotate(-2)                                               # the encoder edits the level
    check pl.took == @["MIDI_CC ch2 20 98"] and pl.level == 98
    check pl.said == @["text Muff Level|98"]
    for k in 1 .. 4:                                                    # a burst: no more than one a 50 ms
      pl.tick(6100 + 10 * k)
      pl.encoder_rotate(-1)
    discard pl.took
    check pl.said.len == 0
    pl.tick(6150)
    check pl.said == @["text Muff Level|94"]                            # ...then the latest
    pl.midi_in(cc(1, 86, 66), 6300)                                     # the MiniLab, while editing it
    check pl.took.len == 0                                              # (its baseline)
    pl.midi_in(cc(1, 86, 68), 6310)
    check pl.took == @["MIDI_CC ch2 20 96"] and pl.rt.edit_info(0).value == 96   # (one value)
    check pl.popups == @["3 94 Muff Level|94", "3 96 Muff Level|96"]   # answered with popups, not text
    check pl.viewing(6310) < 0 or pl.knob_editing                       # (editing: its screen, as ever)

  test "a knob turned on the MiniLab is shown on the pedal for 2 s, display only":
    var pl = ready()
    check pl.viewing(1000) == -1
    pl.midi_in(cc(1, 87, 70), 1000)
    let i = pl.viewing(1000)
    check i >= 0 and not pl.knob_editing
    let info = pl.view_info(i)
    check info.gear == "Guitar" and info.name == "Muff Tone" and info.lo == 0 and info.hi == 10
    check pl.viewing(2900) == i and pl.viewing(3000) == -1
    pl.switch_edge(1, true, 3100)                                       # the pedal's own: no view
    pl.switch_edge(1, false, 3150)
    pl.tick(3700)
    check pl.viewing(3700) == -1

  test "a fader: soft takeover, nothing till it crosses the knob; meanwhile its popup says which way":
    var pl = ready()
    pl.midi_in(cc(1, 14, 10), 1000)                                     # far below the level (64)
    check pl.took.len == 0
    check pl.popups == @["4 64 Muff Level|Move up to 64"]
    pl.midi_in(cc(1, 14, 40), 1100)
    check pl.took.len == 0
    pl.midi_in(cc(1, 14, 70), 1200)                                     # crossed: picked up
    check pl.took == @["MIDI_CC ch2 20 70"]
    check pl.popups == @["4 64 Muff Level|Move up to 64", "4 70 Muff Level|70"]
    pl.midi_in(cc(1, 14, 20), 1300)                                     # and follows
    check pl.took == @["MIDI_CC ch2 20 20"]
    pl.midi_in(cc(1, 86, 70), 1400)                                     # knob 1's baseline
    pl.midi_in(cc(1, 86, 76), 1410)                                     # the knob moved by a dial (+6)
    check pl.took == @["MIDI_CC ch2 20 26"]
    pl.midi_in(cc(1, 14, 21), 1500)                                     # the fader's let go of it
    check pl.took.len == 0
    pl.midi_in(cc(1, 14, 27), 1600)                                     # till it crosses again
    check pl.took == @["MIDI_CC ch2 20 27"]

  test "Pad 2 on its own channel (10): lit as RGB, lit at 100% and off at the rig's off brightness":
    var pl = ready()
    pl.midi_in(note_on(1, 37, 100), 1000)                               # the gear's channel (its knobs'): not it
    check pl.took.len == 0
    pl.midi_in(note_on(10, 37, 100), 1100)
    check pl.took == @["MIDI_CC ch3 30 127"]
    check pl.take_sysex() == @[minilab_color(1, 0x7F1515)]
    pl.midi_in(note_off(10, 37), 1200)
    pl.midi_in(note_on(10, 37, 100), 1300)
    discard pl.took
    check pl.take_sysex() == @[minilab_color(1, minilab_rgb(pack_look(0xFF2B2B, 10)))]
    check pl.dialects == {DL_MINILAB3}
    var d = lab_doc()
    d["gear"]["lab"].delete "pad_channel"                               # none: the gear's channel
    var p2 = player_of(d)
    p2.resync()
    p2.midi_in(note_on(1, 37, 100), 1000)
    check p2.took.len > 0

  test "its own messages heard back aren't turns: a knob's CC on the dial's channel and number":
    var doc = lab_doc("relative")
    doc["gear"]["muff"]["channel"] = %1                                 # the Muff's level on the dial's own CC
    doc["gear"]["muff"]["knobs"][0]["cc"] = %86
    var pl = ready(doc)
    pl.midi_in(cc(1, 86, 65), 1000)                                     # +1
    let sent = pl.take_midi()
    check sent.len == 1 and sent[0] == cc(1, 86, 65)
    pl.midi_in(sent[0], 1010)                                            # heard back: not +1 again
    check pl.took.len == 0 and pl.level == 65
    pl.midi_in(cc(1, 86, 65), 2100)                                     # a second later: a turn
    check pl.took == @["MIDI_CC ch1 86 66"]

  test "the format: a dial names a gear knob with a CC; one dial a CC; gear settings checked":
    proc refused(doc: JsonNode): string =
      try: discard split(doc, nil)
      except CatchableError as e: return e.msg
    var d = lab_doc()
    d["controls"][0]["on"]["change"][0]["part"] = %"nope"
    check "no knob 'nope'" in refused(d)
    d = lab_doc()
    d["controls"][0]["knob"] = %*{"gear": "muff", "part": "level"}
    check "`knob`, which is gone" in refused(d)
    d = lab_doc()
    d["controls"][0]["on"]["change"][0]["value"] = %5
    check "the knobs it turns" in refused(d)
    d = lab_doc()
    d["controls"][1]["part"] = %"k1"
    check "another knob" in refused(d) or "twice" in refused(d)
    d = lab_doc()
    d["gear"]["lab"]["encoding"] = %"sideways"
    check "encoding is one of" in refused(d)
    d = lab_doc()
    d["gear"]["lab"]["controller"] = %"launchpad"
    check "controller is one of" in refused(d)
    d = lab_doc()
    d["controls"][0]["kind"] = %"fader"
    check "no fader 'k1'" in refused(d)
    d = lab_doc()
    d["gear"]["lab"]["pages"] = %*[{"id": "a"}, {"id": "b"}]
    d["controls"][0]["page"] = %"x"
    check "no page 'x'" in refused(d)
    d = lab_doc()
    d["gear"]["lab"]["pad_channel"] = %17
    check "pad_channel is a number 1..16" in refused(d)
    d = lab_doc()
    d["gear"]["muff"]["pad_channel"] = %10
    check "it has no pads" in refused(d)
    d = lab_doc()
    d["gear"]["pedal"] = %*{"pad_channel": 10}
    check "it has no pad_channel" in refused(d)

  # The same as one of the pedal's controls (CONTROLLERS.md, "The same as").
  proc same_doc(): JsonNode =
    result = lab_doc()
    result["gear"]["lab"]["dials"].add %*{"id": "k8", "name": "Knob 8", "cc": 117}
    result["gear"]["lab"]["faders"].add %*{"id": "f2", "name": "Fader 2", "cc": 15}
    result["gear"]["lab"]["encoders"] = %*[{"id": "enc", "name": "Encoder", "cc": 28, "push_cc": 118}]
    result["controls"].add %*{"kind": "pad", "gear": "lab", "part": "p1", "same_as": {"kind": "switch", "index": 2}}
    result["controls"].add %*{"kind": "encoder", "gear": "lab", "part": "enc", "same_as": {"kind": "encoder"}}
    result["controls"].add %*{"kind": "dial", "gear": "lab", "part": "k8", "same_as": {"kind": "expression", "index": 1}}
    result["controls"].add %*{"kind": "fader", "gear": "lab", "part": "f2", "same_as": {"kind": "expression", "index": 1}}
    result["controls"].add %*{"kind": "expression", "index": 1, "on": {"change": [turns("muff", "level")]}}

  proc follows(pl: var Player): seq[string] =
    for f in pl.take_follows(): result.add &"{f.kind} {f.index} {f.value}"

  test "a pad the same as a footswitch: its presses are the switch's, its light the switch's LED":
    var pl = ready(same_doc())
    check pl.follows_switches
    pl.midi_in(note_on(10, 36, 100), 1000)                              # Pad 1: footswitch 2 down...
    pl.midi_in(note_off(10, 36), 1050)                                  # ...and up
    check pl.follows == @["FK_SWITCH 1 1", "FK_SWITCH 1 0"]
    check pl.took.len == 0                                              # (nothing of its own: the pedal's switch)
    pl.follow_light(1, pack_look(0x00FF00, 100))                        # switch 2's LED, as core0 shows it
    check pl.said == @["color 0"]
    pl.follow_light(1, pack_look(0x00FF00, 100))                        # (no change: nothing)
    check pl.said.len == 0
    pl.follow_light(1, pack_look(0x00FF00, 10))
    check pl.take_sysex() == @[minilab_color(0, minilab_rgb(pack_look(0x00FF00, 10)))]
    pl.follow_light(0, pack_look(0xFF0000, 100))                        # another switch's: not its
    check pl.said.len == 0
    check pl.pad_lights({DL_MINILAB3}).len == 0                         # (a MiniLab's go as SysEx...)
    check minilab_color(0, minilab_rgb(pack_look(0x00FF00, 10))) in pl.take_sysex()   # ...its again too

  test "the MiniLab's encoder the same as the pedal's: its turns (a click a message) and its push":
    var pl = ready(same_doc())
    pl.midi_in(cc(1, 28, 65), 1000)
    pl.midi_in(cc(1, 28, 62), 1010)
    pl.midi_in(cc(1, 118, 127), 1020)
    pl.midi_in(cc(1, 118, 0), 1500)
    check pl.follows == @["FK_TURN 0 1", "FK_TURN 0 -1", "FK_PUSH 0 1", "FK_PUSH 0 0"]   # (62: one click left, as 65 one right)
    check pl.took.len == 0

  test "a knob the same as an expression jack moves the jack's position by the turn; its popup the jack's knob":
    var pl = ready(same_doc())
    pl.jack_is(0, 30)                                                   # the jack where it is
    pl.midi_in(cc(1, 117, 50), 1000)                                    # the baseline: nothing
    check pl.follows.len == 0
    check pl.popups == @["3 30 EXP 1|30"]                        # (the jack's name: it turned nothing yet)
    pl.midi_in(cc(1, 117, 55), 1100)                                    # +5
    check pl.follows == @["FK_JACK 0 35"]
    check pl.jack_waiting and pl.popups.len == 0                        # (its popup once the jack's turned)
    pl.jack_answer("Muff Level", 35)
    check pl.popups == @["3 35 Muff Level|35"]
    pl.midi_in(cc(1, 117, 53), 1200)                                    # -2, from where it is
    check pl.follows == @["FK_JACK 0 33"]
    pl.jack_answer("", 0)                                               # nothing sent (within its deadband)
    check pl.popups == @["3 33 Muff Level|35"]
    pl.jack_is(0, 100)                                                  # the jack itself moved: from there
    pl.midi_in(cc(1, 117, 54), 1300)
    check pl.follows == @["FK_JACK 0 101"]
    check pl.viewing(1300) == -1                                        # (the pedal's own view: the jack's status)

  test "a fader the same as an expression jack: picked up at the jack's position, then sets it":
    var pl = ready(same_doc())
    pl.jack_is(0, 80)
    pl.midi_in(cc(1, 15, 10), 1000)
    check pl.follows.len == 0
    check pl.popups == @["4 80 EXP 1|Move up to 80"]
    pl.midi_in(cc(1, 15, 85), 1100)                                     # crossed: picked up
    check pl.follows == @["FK_JACK 0 85"]
    pl.midi_in(cc(1, 15, 90), 1200)
    check pl.follows == @["FK_JACK 0 90"]
    pl.jack_is(0, 20)                                                   # the jack moved itself: let go
    pl.midi_in(cc(1, 15, 91), 1300)
    check pl.follows.len == 0

  test "a knob turning two knobs, over a range; the first leads":
    var d = lab_doc("relative")
    d["controls"].elems[0] = %*{"kind": "dial", "gear": "lab", "part": "k1", "range": [0, 100],
                          "on": {"change": [turns("muff", "level"), turns("muff", "tone")]}}
    var pl = ready(d)
    pl.midi_in(cc(1, 86, 65), 1000)                                     # level 64 of 0..100: position 81, +1
    check pl.took == @["MIDI_CC ch2 20 65", "MIDI_CC ch2 21 6"]         # (the tone: the range inside its own, 0..10)
    pl.switch_edge(2, true, 2000)                                       # switch 3: the level to 0, from elsewhere
    pl.switch_edge(2, false, 2050)
    pl.tick(2600)
    discard pl.took
    pl.midi_in(cc(1, 86, 66), 3000)                                     # from the level's 0: +2
    check pl.took == @["MIDI_CC ch2 20 2", "MIDI_CC ch2 21 0"]          # (the tone follows the position)
    check pl.popups[^1] == "3 3 Muff Level|2"

  test "a controller's encoder of its own turns knobs as a relative knob does; its push nothing":
    var d = same_doc()
    d["controls"].elems[^4] = %*{"kind": "encoder", "gear": "lab", "part": "enc", "on": {"change": [turns("muff", "level")]}}
    var pl = ready(d)
    pl.midi_in(cc(1, 28, 65), 1000)
    check pl.took == @["MIDI_CC ch2 20 65"]
    pl.midi_in(cc(1, 28, 62), 1010)
    check pl.took == @["MIDI_CC ch2 20 64"]                             # (one click left)
    pl.midi_in(cc(1, 118, 127), 1020)
    check pl.took.len == 0 and pl.follows.len == 0

  test "mirroring: only between controls of one shape, one level; nothing of its own":
    proc refused(doc: JsonNode): string =
      try: discard split(doc, nil)
      except CatchableError as e: return e.msg
    check refused(same_doc()) == ""
    var d = same_doc()
    d["controls"][^5]["same_as"] = %*{"kind": "expression", "index": 1}  # a pad, a jack that's rocked
    check "it's turned (or rocked), and a pad is pressed" in refused(d)
    d = same_doc()
    d["controls"][^5]["same_as"] = %*{"kind": "encoder"}
    check "only a controller's encoder" in refused(d)
    d = same_doc()
    d["controls"][^3]["same_as"] = %*{"kind": "switch", "index": 1}     # a knob, a footswitch
    check "it's pressed, and a dial is turned" in refused(d)
    d = same_doc()
    d["controls"][^4]["same_as"] = %*{"kind": "expression", "index": 1} # a controller's encoder, a jack: fine
    check refused(d) == ""
    d = same_doc()
    d["controls"][^5]["same_as"] = %*{"kind": "switch", "index": 40}
    check "no such footswitch" in refused(d)
    d = same_doc()
    d["controls"][^5]["on"] = %*{"press": [{"op": "toggle", "gear": "daw", "part": "rec"}]}
    check "so it has no `on` of its own" in refused(d)
    d = same_doc()
    d["controls"][^3]["on"] = %*{"change": [turns("muff", "level")]}
    check "so it has no `on` of its own" in refused(d)
    d = same_doc()
    d["controls"].elems[^1] = %*{"kind": "expression", "index": 1, "on": {"press": [{"op": "toggle", "gear": "daw", "part": "rec"}]}}
    check "it's pressed, and a dial is turned" in refused(d)            # a knob, a jack that's a switch
    d["controls"][^5]["same_as"] = %*{"kind": "expression", "index": 1}
    d["controls"].elems.delete(d["controls"].len - 3)                   # (the knob and fader on it gone)
    d["controls"].elems.delete(d["controls"].len - 2)
    check refused(d) == ""                                              # a pad, a jack that's a switch: fine
    d = same_doc()
    d["controls"][^5]["same_as"] = %*{"kind": "dial"}
    check "the rig has no such dial" in refused(d)
    d = same_doc()
    d["controls"][^5]["same_as"] = %*{"kind": "knob"}
    check "names a footswitch" in refused(d)
    d = same_doc()
    d["controls"][^5]["same_as"] = %*{"kind": "pad", "gear": "lab", "part": "p1"}   # (it's that pad)
    check "that's itself" in refused(d)

  test "a footswitch the same as a pad: it plays the pad's steps, its LED and label the pad's":
    var d = lab_doc()
    d["controls"].elems[3]["label"] = %"REC"
    d["controls"].add %*{"kind": "switch", "index": 6, "same_as": {"kind": "pad", "gear": "lab", "part": "p2"}}
    let sp = split(d, nil)
    check "footswitch 6" in sp.advanced
    var pl = ready(d)
    check pl.switch_label(5) == "REC"                                   # (the pad's label, its name on the screen)
    let off_look = pl.switch_look(5, 1000)
    pl.switch_edge(5, true, 1000)
    pl.switch_edge(5, false, 1050)
    pl.tick(1400)
    check pl.took == @["MIDI_CC ch3 30 127"]                            # the pad's step: Record on
    check off_look == pack_look(0xFF2B2B, 10)                              # (its LED the pad's light: off,
    check pl.switch_look(5, 1500) == pack_look(0xFF2B2B, 100)           # then lit)
    pl.midi_in(note_on(10, 37, 100), 2000)                              # the pad itself: Record off
    pl.midi_in(note_off(10, 37), 2050)
    pl.tick(2400)
    check pl.took == @["MIDI_CC ch3 30 0"]
    check pl.switch_look(5, 2500) == off_look
    d["controls"].elems[^1]["label"] = %"PAD"                           # its own label wins
    var pl2 = ready(d)
    check pl2.switch_label(5) == "PAD"

  test "a footswitch mirroring a footswitch: pressed, it's pressed; its LED and label the other's":
    var d = lab_doc()
    d["controls"].elems[5]["label"] = %"LVL"
    d["controls"].add %*{"kind": "switch", "index": 6, "same_as": {"kind": "switch", "index": 2}}
    check "footswitch 6" in split(d, nil).advanced
    var pl = ready(d)
    check pl.follows_switches
    pl.switch_edge(5, true, 1000)
    pl.switch_edge(5, false, 1050)
    check pl.follows == @["FK_SWITCH 1 1", "FK_SWITCH 1 0"]             # (core0 presses switch 2)
    check pl.took.len == 0
    pl.follow_light(1, pack_look(0x00FF00, 100))                        # switch 2's LED, as core0 shows it
    check pl.switch_look(5, 1100) == pack_look(0x00FF00, 100)
    check pl.switch_label(5) == "LVL"

  test "a pad mirroring a pad: its presses the other's, its light the other's":
    var d = lab_doc()
    d["controls"].add %*{"kind": "pad", "gear": "lab", "part": "p1", "same_as": {"kind": "pad", "gear": "lab", "part": "p2"}}
    var pl = ready(d)
    discard pl.said
    pl.midi_in(note_on(10, 36, 100), 1000)                              # Pad 1: Pad 2's step, Record on
    pl.midi_in(note_off(10, 36), 1050)
    pl.tick(1400)
    check pl.took == @["MIDI_CC ch3 30 127"]
    let lit = pl.said
    check "color 0" in lit and "color 1" in lit                         # both lit as Pad 2

  test "a jack set up as a switch: pressed at the toe, let go at the heel; a footswitch mirroring it":
    var d = lab_doc()
    d["controls"].add %*{"kind": "expression", "index": 1, "on": {"press": [{"op": "toggle", "gear": "daw", "part": "rec"}]}}
    var pl = ready(d)
    pl.expression_input(0, 0)                                           # (where it is: not a press)
    pl.expression_input(0, 127)
    check pl.took == @["MIDI_CC ch3 30 127"]
    pl.expression_input(0, 60)                                          # (between: nothing)
    pl.expression_input(0, 0)
    pl.expression_input(0, 127)
    check pl.took == @["MIDI_CC ch3 30 0"]
    d["controls"].add %*{"kind": "switch", "index": 6, "same_as": {"kind": "expression", "index": 1}}
    var p2 = ready(d)
    p2.switch_edge(5, true, 1000)
    p2.switch_edge(5, false, 1050)
    p2.tick(1400)
    check p2.took == @["MIDI_CC ch3 30 127"]                            # the jack's step

  test "a jack mirroring a footswitch, a pad, a jack":
    var d = lab_doc()
    d["controls"].add %*{"kind": "expression", "index": 2, "same_as": {"kind": "switch", "index": 2}}
    var pl = ready(d)
    pl.expression_input(1, 0)
    pl.expression_input(1, 127)
    pl.expression_input(1, 0)
    check pl.follows == @["FK_SWITCH 1 1", "FK_SWITCH 1 0"]
    d["controls"].elems[^1]["same_as"] = %*{"kind": "pad", "gear": "lab", "part": "p2"}
    pl = ready(d)
    pl.expression_input(1, 0)
    pl.expression_input(1, 127)
    pl.tick(2000)
    check pl.took == @["MIDI_CC ch3 30 127"]                            # Pad 2's step
    d["controls"].add %*{"kind": "expression", "index": 1, "on": {"change": [turns("muff", "level")]}}
    d["controls"].elems[^2]["same_as"] = %*{"kind": "expression", "index": 1}
    pl = ready(d)
    pl.expression_input(1, 0)
    pl.expression_input(1, 64)
    check pl.follows == @["FK_JACK 0 64"]                               # (core0 moves jack 1)

  test "knobs mirroring knobs: a turn moves the other's position; a jack and the pedal's encoder too":
    var d = lab_doc()
    d["controls"].elems[1] = %*{"kind": "dial", "gear": "lab", "part": "k2", "same_as": {"kind": "dial", "gear": "lab", "part": "k1"}}
    var pl = ready(d)
    pl.midi_in(cc(1, 87, 10), 1000)                                     # Knob 2: where it is...
    pl.midi_in(cc(1, 87, 30), 1100)                                     # ...then +20, from the level's 64
    check pl.took == @["MIDI_CC ch2 20 84"]
    check pl.popups[^1] == "3 84 Muff Level|84"                         # (Knob 1's knob, on its screen)
    d["controls"].add %*{"kind": "expression", "index": 2, "same_as": {"kind": "dial", "gear": "lab", "part": "k1"}}
    d["controls"].add %*{"kind": "encoder", "same_as": {"kind": "dial", "gear": "lab", "part": "k1"}}
    check split(d, nil).encoder_use == "midi"
    pl = ready(d)
    discard pl.said
    pl.expression_input(1, 0)
    pl.expression_input(1, 100)
    check pl.took == @["MIDI_CC ch2 20 100"]
    check pl.popups.len == 0                                            # (not its own turn: no popup)
    pl.encoder_rotate(3)
    check pl.took == @["MIDI_CC ch2 20 103"]

  test "mirroring: across shapes refused; one level":
    proc refused(doc: JsonNode): string =
      try: discard split(doc, nil)
      except CatchableError as e: return e.msg
    var d = lab_doc()
    d["controls"].add %*{"kind": "expression", "index": 1, "on": {"change": [turns("muff", "level")]}}
    d["controls"].add %*{"kind": "switch", "index": 6, "same_as": {"kind": "expression", "index": 1}}
    check "a switch is pressed" in refused(d)                           # a footswitch, a jack that's rocked
    d = lab_doc()
    d["controls"].add %*{"kind": "expression", "index": 2, "same_as": {"kind": "encoder"}}
    check "only a controller's encoder" in refused(d)
    d = lab_doc()
    d["controls"].elems[1] = %*{"kind": "dial", "gear": "lab", "part": "k2", "same_as": {"kind": "dial", "gear": "lab", "part": "k1"}}
    d["controls"].elems[2] = %*{"kind": "fader", "gear": "lab", "part": "f1", "same_as": {"kind": "dial", "gear": "lab", "part": "k2"}}
    check "itself mirrors" in refused(d)

  test "a footswitch the same as a pad: refused when it isn't played, or is itself the same as another":
    proc refused(doc: JsonNode): string =
      try: discard split(doc, nil)
      except CatchableError as e: return e.msg
    var d = lab_doc()
    d["controls"].add %*{"kind": "switch", "index": 6, "same_as": {"kind": "pad", "gear": "lab", "part": "p1"}}
    check "doesn't play that pad" in refused(d)
    d = lab_doc()
    d["controls"].add %*{"kind": "switch", "index": 6, "same_as": {"kind": "pad", "gear": "lab", "part": "p2"},
                         "on": {"press": [{"op": "toggle", "gear": "daw", "part": "rec"}]}}
    check "no `on` of its own" in refused(d)
    d = lab_doc()
    d["controls"].add %*{"kind": "pad", "gear": "lab", "part": "p1", "same_as": {"kind": "switch", "index": 2}}
    d["controls"].add %*{"kind": "switch", "index": 6, "same_as": {"kind": "pad", "gear": "lab", "part": "p1"}}
    check "one level only" in refused(d)

  test "the same as, read back from the pedal: every follower is there":
    let doc = same_doc()
    doc["controls"].add %*{"kind": "switch", "index": 7, "same_as": {"kind": "pad", "gear": "lab", "part": "p2"}}
    let sp = split(doc, nil)
    for k in ["pad lab/p1", "encoder lab/enc", "dial lab/k8", "fader lab/f2", "footswitch 7"]: check k in sp.advanced
    let back = merge(sp.controls, source_json(sp.source))
    check back.dropped.len == 0
    for ct in doc["controls"]:
      if ct.is_controller_control or ct.same_as != nil: check ct in back.doc["controls"].get_elems
    check back.doc["gear"]["lab"]["encoders"] == doc["gear"]["lab"]["encoders"]

  test "a footswitch pressing a pad sends on the pads' channel; the pedal's own Pad record too":
    var d = lab_doc()
    d["controls"] = %*[{"kind": "switch", "index": 4, "on": {"press": [{"op": "press", "gear": "lab", "part": "p1"}]},
                        "light": {"when": {"on": "daw", "part": "rec"}, "color": 1}}]
    let sp = split(d, nil)
    var pl = Player.init(load(sp.program), switches = 10, pedals = 2)
    pl.switch_edge(3, true, 1000)
    check pl.took == @["MIDI_NOTE_ON ch10 36 127"]
    d["controls"] = %*[{"kind": "switch", "index": 4, "on": {"press": [{"op": "press", "gear": "lab", "part": "p1"}]},
                        "light": {"pad": "lab", "part": "p1"}}]
    let rec = split(d, nil)
    check rec.advanced.len == 0
    let ctl = parse_json(rec.controls)
    check ctl["switches"][3] == %*{"send_mode": "pad", "channel": 10, "pad": {"bank": "A", "index": 1}}
    let back = merge(rec.controls, d).doc                             # read back: the MiniLab's pad
    check back["controls"][3]["light"] == %*{"pad": "lab", "part": "p1"} and back["gear"]{"pads"} == nil

  test "mirrors: one page's control (a copy of it, whatever page shows), or whatever page it's on":
    var d = lab_doc()
    d["gear"]["lab"]["pages"] = %*[{"id": "a", "name": "A"}, {"id": "b", "name": "B"}]
    d["pages"] = %*[{"id": "main"}, {"id": "solo"}]
    for (id, n) in [("p3", 38), ("p4", 39), ("p5", 40)]: d["gear"]["lab"]["pads"].add %*{"id": id, "note": n}
    for (id, n) in [("k3", 88), ("k4", 89)]: d["gear"]["lab"]["dials"].add %*{"id": id, "cc": n}
    d["gear"]["muff"]["knobs"].add %*{"id": "gain", "name": "Muff Gain", "cc": 22}
    d["gear"]["daw"]["toggles"].add %*{"id": "play", "cc": 31}
    d["gear"]["daw"]["toggles"].add %*{"id": "loop", "cc": 32}
    proc tog(p: string): JsonNode = %*{"press": [{"op": "toggle", "gear": "daw", "part": p}]}
    d["controls"] = %*[
      {"kind": "dial", "gear": "lab", "part": "k1", "page": "a", "on": {"change": [turns("muff", "level")]}},
      {"kind": "dial", "gear": "lab", "part": "k1", "page": "b", "on": {"change": [turns("muff", "gain")]}},
      {"kind": "dial", "gear": "lab", "part": "k3", "same_as": {"kind": "dial", "gear": "lab", "part": "k1", "page": "b"}},
      {"kind": "dial", "gear": "lab", "part": "k4", "same_as": {"kind": "dial", "gear": "lab", "part": "k1"}},
      {"kind": "pad", "gear": "lab", "part": "p2", "page": "a", "on": tog("rec")},
      {"kind": "pad", "gear": "lab", "part": "p2", "page": "b", "on": tog("play")},
      {"kind": "pad", "gear": "lab", "part": "p3", "same_as": {"kind": "pad", "gear": "lab", "part": "p2", "page": "a"}},
      {"kind": "pad", "gear": "lab", "part": "p4", "same_as": {"kind": "pad", "gear": "lab", "part": "p2"}},
      {"kind": "switch", "index": 3, "page": "main", "on": {"press": [{"op": "knob", "gear": "muff", "part": "level", "value": 0}]}},
      {"kind": "switch", "index": 3, "page": "solo", "on": tog("loop")},
      {"kind": "pad", "gear": "lab", "part": "p5", "same_as": {"kind": "switch", "index": 3, "page": "solo"}}]
    let sp = split(d, nil)
    check "footswitch 3" in sp.advanced                     # (the program's: a mirror copies it)
    var prog = load(sp.program)
    check prog.verify == ""
    var pl = Player.init(prog, switches = 10, pedals = 2)
    pl.resync()
    discard pl.took
    proc tap(pl: var Player, n: int, at: int64) =
      pl.midi_in(note_on(10, uint8(n), 100), at)
      pl.midi_in(note_off(10, uint8(n)), at + 20)
    pl.tap(38, 1000)                                    # pad 3: page A's pad 2, on A
    check pl.took == @["MIDI_CC ch3 30 127"]
    pl.tap(39, 1100)                                    # pad 4: pad 2 on the page shown, A
    check pl.took == @["MIDI_CC ch3 30 0"]
    check pl.rt.apply_group("lab.page=b")
    discard pl.took
    pl.tap(38, 1200)                                    # pad 3 on B: still A's
    check pl.took == @["MIDI_CC ch3 30 127"]
    pl.tap(39, 1300)                                    # pad 4 on B: B's
    check pl.took == @["MIDI_CC ch3 31 127"]
    proc turned(pl: var Player, cc: int, at: int64): seq[int] =
      pl.midi_in(cc(1, uint8(cc), 60), at)
      pl.midi_in(cc(1, uint8(cc), 64), at + 50)
      for m in pl.take_midi(): result.add int(m.data1)
    check pl.turned(88, 1400).deduplicate == @[22]      # knob 3: page B's knob 1, the Gain
    check pl.turned(89, 1500).deduplicate == @[22]      # knob 4: knob 1 on the page shown, B's
    check pl.rt.apply_group("lab.page=a")
    discard pl.took
    check pl.turned(89, 1600).deduplicate == @[20]      # ...on A, A's: the Level
    check pl.turned(88, 1700).deduplicate == @[22]      # knob 3 still B's
    check pl.rt.page == 0                               # the pedal on Main: pad 5 is Solo's footswitch 3
    pl.tap(40, 1800)
    check pl.took == @["MIDI_CC ch3 32 127"]
    pl.switch_edge(2, true, 1900)                       # (footswitch 3 itself: Main's)
    pl.switch_edge(2, false, 1950)
    pl.tick(2500)
    check pl.took == @["MIDI_CC ch2 20 0"]

  test "pages: a knob, a fader or a pad its own on each of its controller's pages (the controller's page plays); refused when mixed":
    var d = lab_doc()
    d["gear"]["lab"]["pages"] = %*[{"id": "a", "name": "A"}, {"id": "b", "name": "B"}]
    d["pages"] = %*[{"id": "main"}, {"id": "solo"}]                     # (the pedal's: its own)
    d["gear"]["muff"]["knobs"].add %*{"id": "gain", "name": "Muff Gain", "cc": 22}
    d["gear"]["daw"]["toggles"].add %*{"id": "play", "cc": 31}
    d["controls"] = %*[
      {"kind": "dial", "gear": "lab", "part": "k1", "page": "a", "on": {"change": [turns("muff", "level")]}},
      {"kind": "dial", "gear": "lab", "part": "k1", "page": "b", "on": {"change": [turns("muff", "gain")]}},
      {"kind": "dial", "gear": "lab", "part": "k2", "page": "a", "on": {"change": [turns("muff", "tone")]}},
      {"kind": "fader", "gear": "lab", "part": "f1", "on": {"change": [turns("muff", "level")]}},
      {"kind": "pad", "gear": "lab", "part": "p2", "page": "a", "on": {"press": [{"op": "toggle", "gear": "daw", "part": "rec"}]},
       "light": {"when": {"on": "daw", "part": "rec"}, "color": 1}},
      {"kind": "pad", "gear": "lab", "part": "p2", "page": "b", "on": {"press": [{"op": "toggle", "gear": "daw", "part": "play"}]},
       "light": {"when": {"on": "daw", "part": "play"}, "color": 2}}]
    let sp = split(d, nil)
    check sp.advanced.count("dial lab/k1") == 1 and sp.advanced.count("pad lab/p2") == 1
    let back = merge(sp.controls, source_json(sp.source))           # read back: every page's
    check back.dropped.len == 0
    for ct in d["controls"]: check ct in back.doc["controls"].get_elems
    var pl = ready(d)
    discard pl.said
    pl.midi_in(cc(1, 86, 70), 1000)                                     # page A: knob 1 the Level
    pl.midi_in(cc(1, 86, 73), 1100)
    check pl.took == @["MIDI_CC ch2 20 67"]
    pl.midi_in(note_on(10, 37, 100), 1200)                              # its pad 2 the recording
    check pl.took == @["MIDI_CC ch3 30 127"]
    pl.midi_in(note_off(10, 37), 1250)
    check pl.rt.set_page(1)                                             # the pedal's page: the MiniLab's stays
    pl.midi_in(note_on(10, 37, 100), 1260)
    check pl.took == @["MIDI_CC ch3 30 0"]
    pl.midi_in(note_off(10, 37), 1270)
    check pl.rt.apply_group("lab.page=b")                              # the MiniLab's page B (its tab)
    check pl.controller_page(0) == 1
    discard pl.took
    discard pl.said
    pl.midi_in(cc(1, 86, 75), 1300)                                     # knob 1 the Gain, from where it was (+2)
    check pl.took == @["MIDI_CC ch2 22 66"]
    check pl.popups == @["3 66 Muff Gain|66"]
    pl.midi_in(cc(1, 87, 90), 1400)                                     # knob 2: page A's only, nothing here
    pl.midi_in(cc(1, 87, 99), 1450)
    check pl.took.len == 0 and pl.popups.len == 0
    pl.midi_in(note_on(10, 37, 100), 1500)                              # pad 2 the play
    check pl.took == @["MIDI_CC ch3 31 127"]
    pl.midi_in(note_off(10, 37), 1550)
    pl.midi_in(cc(1, 14, 67), 1600)                                     # the fader the same on both: the Level
    pl.midi_in(cc(1, 14, 60), 1650)
    check pl.took == @["MIDI_CC ch2 20 60"]
    check pl.rt.apply_group("lab.page=a")                              # back on A: knob 1 the Level again,
    discard pl.took                                                     # from where it was (+1)
    pl.midi_in(cc(1, 86, 76), 1700)
    check pl.took == @["MIDI_CC ch2 20 61"]
    # mixed: one on every page and one on a page; mirroring one that's its own on each page
    var m = d.copy
    m["controls"].add %*{"kind": "dial", "gear": "lab", "part": "k1", "on": {"change": [turns("muff", "tone")]}}
    expect LowerError: discard split(m, nil)
    m = d.copy                                                          # the pedal's page, not the MiniLab's
    m["controls"][0]["page"] = %"solo"
    expect LowerError: discard split(m, nil)
    # its page's own steps: when it goes there (by a step, a group or its tab), not when it starts on it
    var w = d.copy
    w["gear"]["lab"]["pages"][1]["do"] = %*[{"op": "toggle", "gear": "daw", "part": "play"}]
    w["controls"].add %*{"kind": "switch", "index": 5, "on": {"press": [{"op": "next", "gear": "lab", "part": "page"}]}}
    var wl = ready(w)
    discard wl.took
    check wl.took.len == 0                                              # (starting on A: nothing)
    check wl.rt.apply_group("lab.page=b")
    check wl.took == @["MIDI_CC ch3 31 127"] and wl.controller_page(0) == 1
    check wl.rt.apply_group("lab.page=a")
    check wl.took.len == 0
    wl.switch_edge(4, true, 2000)                                       # switch 5: Next, to B
    wl.switch_edge(4, false, 2050)
    check wl.took == @["MIDI_CC ch3 31 0"] and wl.controller_page(0) == 1
