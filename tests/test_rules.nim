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

import std/[json, os, strutils, algorithm, unittest, strformat, tables]
import ../src/icaptain/rules/[compiler, runtime, gestures, player, document, v1]
import ../src/icaptain/models/[midi, palette]
import ../dsl/engine/icapn_engine

const EvalDir = current_source_path().parent_dir / ".." / "dsl" / "engine" / "evals"
const V1EvalDir = current_source_path().parent_dir / ".." / "dsl" / "v1" / "evals"

proc midi_str(m: OutMsg): string =
  case m.kind
  of MK_CC: &"cc ch{m.channel} cc{m.number} {m.value}"
  of MK_PC:
    var s = &"pc ch{m.channel} prog{m.number}"
    if m.msb >= 0: s.add &" bank{m.msb}/{m.lsb}"
    s
  of MK_NOTE: &"note ch{m.channel} n{m.number} {m.value}"
  of MK_NONE: "none"

proc hex(c: int): string = to_hex(c and 0xFFFFFF, 6)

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
        result.add &"{label}: {id} colour {mine.color.hex} vs reference {theirs.color}"
      if mine.label != theirs.label:
        result.add &"{label}: {id} label '{mine.label}' vs reference '{theirs.label}'"
      if mine.blink != theirs.blink:
        result.add &"{label}: {id} blink {mine.blink} vs reference {theirs.blink}"
    for s, id in syms.states:
      let theirs = val_str(reference.state[id])
      if rt.state_str(syms, s) != theirs:
        result.add &"{label}: state {id} = {rt.state_str(syms, s)}, reference {theirs}"
    if step.has_key("check_led"):
      for id, want in step["check_led"].pairs:
        let l = rt.led(syms.controls.ix(id))
        if want.has_key("color") and l.color.hex != want["color"].get_str.to_upper_ascii:
          result.add &"{label}: {id} colour {l.color.hex}, want {want[\"color\"].getStr}"
        if want.has_key("label") and l.label != want["label"].get_str:
          result.add &"{label}: {id} label '{l.label}', want '{want[\"label\"].getStr}'"
        if want.has_key("blink") and l.blink != want["blink"].get_bool:
          result.add &"{label}: {id} blink {l.blink}, want {want[\"blink\"].getBool}"
    if step.has_key("check_state"):
      for id, want in step["check_state"].pairs:
        let s = syms.states.ix(id)
        if rt.state_str(syms, s) != want.json_str:
          result.add &"{label}: state {id} = {rt.state_str(syms, s)}, want {want.json_str}"
  if rt.faults > 0: result.add &"{rt.faults} stack faults"

suite "rules runtime vs the DSL evals":
  for path in walk_files(EvalDir / "*.json"):
    test path.extract_filename:
      let problems = run_spec(path)
      for p in problems: echo "    ", p
      check problems.len == 0

suite "v1 documents, lowered, vs the reference engine":
  for path in walk_files(V1EvalDir / "*.json"):
    if path.ends_with(".doc.json"): continue
    test path.extract_filename:
      let problems = run_spec(path)
      for p in problems: echo "    ", p
      check problems.len == 0

suite "program verification":
  test "every eval tree verifies; corrupting it is caught":
    let tree = parse_file(EvalDir / ".." / ".." / "examples" / "demo-pedal.json")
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
    check g.next_due == DoubletapMs
    g.tick(DoubletapMs, evs)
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
    g.tick(DoubletapMs, evs)
    g.tick(1000, evs)
    g.edge(0, false, 1200, evs)
    check evs.names == @["G_PRESS 0", "G_HOLD 0", "G_RELEASE 0"]

suite "player":
  proc demo(): (seq[uint8], Symbols) =
    compile(parse_file(EvalDir / ".." / ".." / "examples" / "demo-pedal.json"))

  test "switch edges become MIDI and LED colours":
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
    let a = pl.switch_led(sw, (t div BlinkMs) * BlinkMs)
    let b = pl.switch_led(sw, (t div BlinkMs + 1) * BlinkMs)
    check a != b                            # blinking

# --- the bridge to standard switches, and whole-pedal documents ----------------

const BridgeTree = """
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

suite "the bridge":
  test "a program reads, sets and hears a standard switch":
    var (bytes, _) = compile(parse_json(BridgeTree))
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
    var tree = parse_json(BridgeTree)
    tree["controls"][0]["on"]["press"][0]["switch"] = %3
    expect CompileError: discard compile(tree)

  test "controls made standard on the pedal are ignored":
    var (bytes, _) = compile(parse_json(BridgeTree))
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

  test "the default channel is the pedal's, looked up when sending":
    let tree = %*{"icapn_dsl": "0.2", "device": {"default_channel": 3},
      "controls": [{"id": "a", "kind": "switch", "index": 1, "on": {"press": [
        {"op": "send", "midi": {"type": "cc", "cc": 7, "value": 127}},
        {"op": "send", "midi": {"type": "cc", "channel": 9, "cc": 8, "value": 127}}]}}]}
    let (bytes, _) = compile(tree)
    var pl = Player.init(load(bytes), switches = 10, pedals = 2)
    pl.switch_edge(0, true, 0)
    var m = pl.take_midi()
    check m.len == 2 and m[0].channel == 3 and m[1].channel == 9   # the tree's until told
    pl.rt.default_channel = 12                                      # changed on the pedal
    pl.switch_edge(0, false, 10)
    pl.switch_edge(0, true, 20)
    m = pl.take_midi()
    check m.len == 2 and m[0].channel == 12 and m[1].channel == 9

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
    %*{"switches": [{"name": "1", "send_mode": "momentary", "cc": 1},
                    {"name": "2", "send_mode": "momentary", "cc": 2},
                    {"name": "3", "send_mode": "momentary", "cc": 3}],
       "encoder": {"name": "Enc", "mode": "absolute"},
       "expression": [{"name": "Exp 1", "mode": "continuous"}]}

  test "split keeps standard controls standard and stamps the program":
    var doc = parse_json(BridgeTree)
    doc["controls"].add %*{"kind": "switch", "index": 1, "name": "Drive",
                           "short": "DRV", "mode": "toggle", "cc": 20}
    let sp = split(doc, base_controls())
    let ctl = parse_json(sp.controls)
    check ctl["switches"][0]["send_mode"].get_str == "toggle"
    check ctl["switches"][0]["short"].get_str == "DRV"
    check ctl["switches"][1]["name"].get_str == "2"          # untouched
    check ctl["switches"][2] == %*{"advanced": true, "name": "sw3"}
    check sp.advanced == @["switch 3"]
    let prog = load(sp.program)
    check prog.verify == ""
    check prog.source_hash == fnv1a(sp.source)
    check source_json(sp.source)["controls"].len == 1      # only the advanced one

  test "an expression pedal from the document keeps the pedal's calibration":
    var base = base_controls()
    base["expression"][0]["cal_min"] = %12
    base["expression"][0]["cal_max"] = %3900
    let doc = %*{"controls": [{"kind": "expression", "index": 1, "mode": "toggle", "cc": 30}]}
    let ex = parse_json(split(doc, base).controls)["expression"][0]
    check ex["mode"].get_str == "toggle" and ex["cc"].get_int == 30
    check ex["cal_min"].get_int == 12 and ex["cal_max"].get_int == 3900
    let doc2 = %*{"controls": [{"kind": "expression", "index": 1, "mode": "toggle", "cal_min": 5}]}
    check parse_json(split(doc2, base).controls)["expression"][0]["cal_min"].get_int == 5

  test "a document with nothing advanced has no source or program":
    let doc = %*{"controls": [{"kind": "switch", "index": 2, "mode": "toggle", "cc": 9}]}
    let sp = split(doc, base_controls())
    check sp.source == "" and sp.program.len == 0
    var prev = base_controls()
    prev["switches"].elems[0] = %*{"name": "Old", "advanced": true}
    check not parse_json(split(doc, prev).controls)["switches"][0]{"advanced"}.get_bool(false)

  test "a standard switch's things become its numbers, and come back as the things":
    let doc = %*{
      "bindings": {
        "reverb": {"name": "Reverb", "bypass": {"type": "cc", "channel": 2, "cc": 40}},
        "daw": {"name": "DAW", "actions": [
          {"id": "play", "name": "Play", "midi": {"type": "cc", "cc": 115, "value": 127}},
          {"id": "stop", "name": "Stop", "midi": {"type": "note", "note": 60, "velocity": 100}}]}},
      "controls": [{"kind": "switch", "index": 1, "name": "Verb", "mode": "toggle", "effect": "reverb",
                    "on_actions": [{"ref": "daw", "action": "play"}],
                    "off_actions": [{"ref": "daw", "action": "stop"}, {"ref": "reverb", "action": "off"}]}]}
    let sp = split(doc, base_controls(), default_channel = 3)
    let sw = parse_json(sp.controls)["switches"][0]
    check sw["cc"].get_int == 40 and sw["channel"].get_int == 2
    check not sw.has_key("effect")
    check sw["on_messages"] == %*[{"type": "cc", "channel": 3, "data1": 115, "data2": 127}]
    check sw["off_messages"] == %*[{"type": "note_on", "channel": 3, "data1": 60, "data2": 100},
                                   {"type": "cc", "channel": 2, "data1": 40, "data2": 0}]
    # nothing advanced, but the rig is kept with the source
    check sp.advanced.len == 0 and sp.source != ""
    let (back, _) = merge(sp.controls, source_json(sp.source), %*{"default_channel": 3})
    let b1 = back["controls"][0]
    check b1["effect"].get_str == "reverb"
    check b1["on_actions"] == doc["controls"][0]["on_actions"]
    check b1["off_actions"] == doc["controls"][0]["off_actions"]
    # the pedal's other switches, on CCs of their own, get effects of their own
    let b2 = back["controls"][1]
    check back["bindings"][b2["effect"].get_str]["bypass"]["cc"].get_int == 2

  test "a number changed on the pedal lands on what it now matches, or on something new":
    let doc = %*{"bindings": {"a": {"bypass": {"type": "cc", "cc": 20}}, "b": {"bypass": {"type": "cc", "cc": 21}}},
                 "controls": [{"kind": "switch", "index": 1, "mode": "toggle", "effect": "a"}]}
    let sp = split(doc, base_controls())
    var ctl = parse_json(sp.controls)
    ctl["switches"][0]["cc"] = %21
    check merge($ctl, source_json(sp.source)).doc["controls"][0]["effect"].get_str == "b"
    ctl["switches"][0]["cc"] = %22
    ctl["switches"][0]["on_messages"] = %*[{"type": "pc", "channel": 1, "data1": 5, "data2": 0}]
    let d = merge($ctl, source_json(sp.source)).doc
    let e = d["controls"][0]["effect"].get_str
    check e notin ["a", "b"] and d["bindings"][e]["bypass"]["cc"].get_int == 22
    check d["controls"][0]["on_actions"] == %*[{"ref": "midi", "action": "pc_5"}]
    check d["bindings"]["midi"]["actions"][0]["midi"] == %*{"type": "pc", "program": 5}

  test "a step does a thing's action; a missing one is an error":
    let tree = %*{
      "bindings": {"fx": {"bypass": {"type": "cc", "cc": 20}, "state": "fx_on"},
                   "daw": {"actions": [{"id": "play", "midi": {"type": "cc", "cc": 115, "value": 127}}]}},
      "state": [{"id": "fx_on", "type": "bool", "default": false}],
      "controls": [{"id": "s", "kind": "switch", "index": 1, "on": {"press": [
        {"op": "send", "ref": "daw", "action": "play"}, {"op": "send", "ref": "fx", "action": "on"}]}}]}
    var (bytes, _) = compile(tree)
    check load(bytes).verify == ""
    var bad = tree.copy
    bad["controls"][0]["on"]["press"][0]["action"] = %"rewind"
    expect CompileError: discard compile(bad)
    let sdoc = %*{"controls": [{"kind": "switch", "index": 1, "mode": "toggle", "effect": "nope"}]}
    expect DocumentError: check_standard(sdoc)

  test "merge reads a pedal back as one document":
    var doc = parse_json(BridgeTree)
    doc["controls"].add %*{"kind": "switch", "index": 1, "mode": "toggle", "cc": 20}
    let sp = split(doc, base_controls())
    var ctl = parse_json(sp.controls)
    ctl["switches"][2]["name"] = %"Scene"                   # renamed on the pedal
    let (back, dropped) = merge($ctl, source_json(sp.source))
    check dropped.len == 0
    var kinds: seq[string]
    for c in back["controls"]:
      if c["kind"].get_str == "switch":
        kinds.add $c["index"].get_int & (if c.is_standard: "s" else: "a")
    check kinds == @["1s", "2s", "3a"]
    let sw3 = back["controls"][2]
    check sw3["name"].get_str == "Scene" and sw3.has_key("on")
    # The standard switches' numbers come back as things: switch 1's CC 20 as
    # an effect it turns on and off.
    let sw1 = back["controls"][0]
    check not sw1.has_key("cc")
    check back["bindings"][sw1["effect"].get_str]["bypass"]["cc"].get_int == 20
    # ...and it splits to the same program as without the rename (the new
    # name changes only the hash), with switch 1 on CC 20 again
    let (plain, _) = merge(sp.controls, source_json(sp.source))
    let sp2 = split(back, base_controls())
    var again = sp2.program
    var orig = split(plain, base_controls()).program
    stamp(again, ""); stamp(orig, "")
    check again == orig
    check parse_json(sp2.controls)["switches"][0]["cc"].get_int == 20

  test "a switch made standard on the pedal drops out of the document":
    let sp = split(parse_json(BridgeTree), base_controls())
    var ctl = parse_json(sp.controls)
    ctl["switches"].elems[2] = %*{"name": "3", "send_mode": "toggle", "cc": 3}
    let (back, dropped) = merge($ctl, source_json(sp.source))
    check dropped == @["switch 3"]
    for c in back["controls"]: check c.is_standard

  test "the demo pedal is all advanced and fits":
    let sp = split(parse_file(EvalDir / ".." / ".." / "examples" / "demo-pedal.json"),
                   base_controls())
    check sp.advanced.len == 13
    check sp.source.len < 12_000
    check load(sp.program).verify == ""

  test "the source hash is standard FNV-1a (and the browser computes the same)":
    check fnv1a("a") == 0xE40C292C'u32
    check fnv1a("foobar") == 0xBF9CF968'u32
