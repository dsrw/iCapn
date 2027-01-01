## The firmware side of dsl/v1/gate.py: each lowered tree is compiled, verified and run on
## the rules runtime beside the reference engine, step by step through its case's spec. MIDI,
## every LED and every state must agree, and the spec's MIDI must be met.
##
##   runtime_gate spec1.json tree1.json [spec2.json tree2.json ...]
##
## One JSON line per pair: {"problems": [...]} (empty = pass).

import std/[json, os, strutils, algorithm, strformat, tables]
import ../../src/icaptain/rules/[compiler, runtime, program]
import ../../src/icaptain/models/midi
from ../../src/icaptain/models/palette import look_text
import ../engine/icapn_engine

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

proc hex(c: int): string = look_text(c)   ## "RRGGBB", or "RRGGBB/NN" below full brightness

proc state_str(rt: Runtime, syms: Symbols, s: int): string =
  let v = rt.value(s)
  case syms.state_types[s]
  of ST_BOOL: (if v != 0: "true" else: "false")
  of ST_INT: $v
  of ST_ENUM: syms.enum_values[s][v]

proc control_ids(tree: JsonNode): Table[string, string] =
  ## Spec numbers ("1", "exp1") to control ids, as fm_eval maps them.
  for c in tree{"controls"}.get_elems:
    let k = case c{"kind"}.get_str
      of "switch": $c{"index"}.get_int(-1)
      of "expression": "exp" & $c{"index"}.get_int(-1)
      else: ""
    if k != "" and k notin result: result[k] = c["id"].get_str

proc run_pair(spec, tree: JsonNode): seq[string] =
  let ids = control_ids(tree)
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
    if step.has_key("switch"):
      let id = ids.get_or_default($step["switch"].get_int, "")
      if id != "":
        let act = step{"action"}.get_str("press")
        let ev = case act
          of "press": EV_PRESS
          of "release": EV_RELEASE
          of "hold": EV_HOLD
          else: EV_DOUBLETAP
        rt.switch_event(syms.controls.find(id), ev)
        reference.switch_event(id, act)
    elif step.has_key("encoder"):
      var enc = ""
      for c in tree{"controls"}.get_elems:
        if c{"kind"}.get_str == "encoder" and enc == "": enc = c["id"].get_str
      if enc != "":
        let act = step{"action"}.get_str("rotate")
        let ev = case act
          of "rotate": EV_ROTATE
          of "click": EV_CLICK
          else: EV_ENC_HOLD
        rt.encoder_event(syms.controls.find(enc), ev, step{"delta"}.get_int(0))
        reference.encoder_event(enc, act, step{"delta"}.get_int(0))
    elif step.has_key("expression"):
      let id = ids.get_or_default("exp" & $step["expression"].get_int, "")
      if id != "":
        let act = step{"action"}.get_str("change")
        let ev = case act
          of "change": EV_CHANGE
          of "press": EV_EXP_PRESS
          else: EV_EXP_RELEASE
        rt.expression_event(syms.controls.find(id), ev, step{"position"}.get_int(0))
        reference.expression_event(id, act, step{"position"}.get_int(-1))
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
      # exact multiset, except a want ending in " *" matches any value (as fm_eval)
      var ok = got.len == want.len
      var used = new_seq[bool](got.len)
      for w in want:
        var hit = false
        for j, g in got:
          if not used[j] and (g == w or (w.ends_with(" *") and g.starts_with(w[0 .. ^2]))):
            used[j] = true
            hit = true
            break
        if not hit: ok = false
      if not ok: result.add &"{label}: sent {got}, want {want}"
    for c, id in syms.controls:
      let mine = rt.led(c)
      let theirs = reference.led(id)
      if mine.color.hex != theirs.color.to_upper_ascii and not (mine.color == 0 and theirs.color == ""):
        result.add &"{label}: {id} color {mine.color.hex} vs reference {theirs.color}"
      if mine.label != theirs.label:
        result.add &"{label}: {id} label '{mine.label}' vs reference '{theirs.label}'"
    for s, id in syms.states:
      let theirs = val_str(reference.state[id])
      if rt.state_str(syms, s) != theirs:
        result.add &"{label}: state {id} = {rt.state_str(syms, s)}, reference {theirs}"
  if rt.faults > 0: result.add &"{rt.faults} stack faults"

when is_main_module:
  var i = 1
  while i + 1 <= param_count():
    var o = new_jobject()
    try:
      o["problems"] = %run_pair(parse_file(param_str(i)), parse_file(param_str(i + 1)))
    except CatchableError as e:
      o["problems"] = %[$e.name & ": " & e.msg]
    echo $o
    i += 2
