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
import ../src/icaptain/rules/[compiler, runtime, gestures, player]
import ../src/icaptain/models/[midi, palette]
import ../dsl/engine/icapn_engine

const EvalDir = currentSourcePath().parentDir / ".." / "dsl" / "engine" / "evals"

proc midi_str(m: OutMsg): string =
  case m.kind
  of MK_CC: &"cc ch{m.channel} cc{m.number} {m.value}"
  of MK_PC:
    var s = &"pc ch{m.channel} prog{m.number}"
    if m.msb >= 0: s.add &" bank{m.msb}/{m.lsb}"
    s
  of MK_NOTE: &"note ch{m.channel} n{m.number} {m.value}"
  of MK_NONE: "none"

proc hex(c: int): string = toHex(c and 0xFFFFFF, 6)

proc state_str(rt: Runtime, syms: Symbols, s: int): string =
  let v = rt.value(s)
  case syms.state_types[s]
  of ST_BOOL: (if v != 0: "true" else: "false")
  of ST_INT: $v
  of ST_ENUM: syms.enum_values[s][v]

proc json_str(j: JsonNode): string =
  case j.kind
  of JString: j.getStr
  of JInt: $j.getInt
  of JBool: (if j.getBool: "true" else: "false")
  else: $j

proc ix(xs: seq[string], x: string): int =
  result = xs.find(x)
  doAssert result >= 0, "unknown id " & x

proc fire(rt: var Runtime, syms: Symbols, step: JsonNode) =
  if step.hasKey("switch"):
    let c = syms.controls.ix(step["switch"].getStr)
    let ev = case step{"action"}.getStr("press")
      of "press": EV_PRESS
      of "release": EV_RELEASE
      of "hold": EV_HOLD
      else: EV_DOUBLETAP
    rt.switch_event(c, ev)
  elif step.hasKey("encoder"):
    let c = syms.controls.find(step["encoder"].getStr)   # may be absent (param edit)
    let ev = case step{"action"}.getStr("rotate")
      of "rotate": EV_ROTATE
      of "click": EV_CLICK
      else: EV_ENC_HOLD
    rt.encoder_event(c, ev, step{"delta"}.getInt(0))
  elif step.hasKey("expression"):
    let c = syms.controls.ix(step["expression"].getStr)
    let ev = case step{"action"}.getStr("change")
      of "change": EV_CHANGE
      of "press": EV_EXP_PRESS
      else: EV_EXP_RELEASE
    rt.expression_event(c, ev, step{"position"}.getInt(0))
  elif step.hasKey("advance_ms"):
    rt.advance_to(rt.now_ms + step["advance_ms"].getInt)
  elif step.hasKey("inbound"):
    let ib = step["inbound"]
    let ev = case ib["event"].getStr
      of "cc": IE_CC
      of "pc": IE_PC
      else: IE_NOTE
    rt.inbound(ev, ib{"channel"}.getInt(1), ib{"number"}.getInt(0), ib{"value"}.getInt(0))

proc fire_ref(e: Engine, step: JsonNode) =
  if step.hasKey("switch"):
    e.switchEvent(step["switch"].getStr, step{"action"}.getStr("press"))
  elif step.hasKey("encoder"):
    e.encoderEvent(step["encoder"].getStr, step{"action"}.getStr("rotate"), step{"delta"}.getInt(0))
  elif step.hasKey("expression"):
    e.expressionEvent(step["expression"].getStr, step{"action"}.getStr("change"),
                      step{"position"}.getInt(-1))
  elif step.hasKey("advance_ms"):
    e.advance(step["advance_ms"].getInt)
  elif step.hasKey("inbound"):
    let ib = step["inbound"]
    e.inboundEvent(ib["event"].getStr, ib{"channel"}.getInt(1), ib{"number"}.getInt(0),
                   ib{"value"}.getInt(0))

proc run_spec(path: string): seq[string] =
  ## Problems found (empty = pass).
  let spec = parseFile(path)
  let tree =
    if spec["tree"].kind == JString: parseFile(path.parentDir / spec["tree"].getStr)
    else: spec["tree"]
  let (bytes, syms) = compile(tree)
  var buf = bytes
  let prog = Program.init(cast[ptr UncheckedArray[uint8]](buf[0].addr), buf.len)
  let bad = prog.verify
  if bad != "": return @["verify: " & bad]
  var rt = Runtime.init(prog)
  let reference = newEngine(tree)
  for i, step in spec["steps"].elems:
    let label = step{"comment"}.getStr("step " & $i)
    rt.fire(syms, step)
    reference.fire_ref(step)
    var got: seq[string]
    for m in rt.sent: got.add m.midi_str
    rt.sent.setLen(0)
    var ref_got = reference.takeMidi()
    got.sort(); ref_got.sort()
    if got != ref_got:
      result.add &"{label}: runtime sent {got}, reference sent {ref_got}"
    if step.hasKey("expect_midi"):
      var want: seq[string]
      for m in step["expect_midi"]: want.add m.getStr
      want.sort()
      if got != want: result.add &"{label}: sent {got}, want {want}"
    # Every control's LED and every state must match the reference, not just
    # the ones the spec checks.
    for c, id in syms.controls:
      let mine = rt.led(c)
      let theirs = reference.led(id)
      if mine.color.hex != theirs.color.toUpperAscii and not (mine.color == 0 and theirs.color == ""):
        result.add &"{label}: {id} colour {mine.color.hex} vs reference {theirs.color}"
      if mine.label != theirs.label:
        result.add &"{label}: {id} label '{mine.label}' vs reference '{theirs.label}'"
      if mine.blink != theirs.blink:
        result.add &"{label}: {id} blink {mine.blink} vs reference {theirs.blink}"
    for s, id in syms.states:
      let theirs = valStr(reference.state[id])
      if rt.state_str(syms, s) != theirs:
        result.add &"{label}: state {id} = {rt.state_str(syms, s)}, reference {theirs}"
    if step.hasKey("check_led"):
      for id, want in step["check_led"].pairs:
        let l = rt.led(syms.controls.ix(id))
        if want.hasKey("color") and l.color.hex != want["color"].getStr.toUpperAscii:
          result.add &"{label}: {id} colour {l.color.hex}, want {want[\"color\"].getStr}"
        if want.hasKey("label") and l.label != want["label"].getStr:
          result.add &"{label}: {id} label '{l.label}', want '{want[\"label\"].getStr}'"
        if want.hasKey("blink") and l.blink != want["blink"].getBool:
          result.add &"{label}: {id} blink {l.blink}, want {want[\"blink\"].getBool}"
    if step.hasKey("check_state"):
      for id, want in step["check_state"].pairs:
        let s = syms.states.ix(id)
        if rt.state_str(syms, s) != want.json_str:
          result.add &"{label}: state {id} = {rt.state_str(syms, s)}, want {want.json_str}"
  if rt.faults > 0: result.add &"{rt.faults} stack faults"

suite "rules runtime vs the DSL evals":
  for path in walkFiles(EvalDir / "*.json"):
    test path.extractFilename:
      let problems = run_spec(path)
      for p in problems: echo "    ", p
      check problems.len == 0

suite "program verification":
  test "every eval tree verifies; corrupting it is caught":
    let tree = parseFile(EvalDir / ".." / ".." / "examples" / "demo-pedal.json")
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
    compile(parseFile(EvalDir / ".." / ".." / "examples" / "demo-pedal.json"))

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
