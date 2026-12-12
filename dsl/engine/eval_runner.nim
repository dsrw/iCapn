## eval_runner — host simulator + eval runner for the iCap'n DSL engine.
##
## An eval spec = a DSL tree (inline or by path) + a sequence of input events,
## each carrying expected emitted MIDI and/or expected LED color/label/blink
## and/or expected state at that checkpoint.
##
## Spec format (JSON):
##   { "name": "...",
##     "tree": "../../examples/demo-pedal.json"  | { ...inline DSL tree... },
##     "steps": [ <step>, ... ] }
##
## A <step> fires at most one event and then checks expectations:
##   event (choose one, optional — a bare checkpoint has none):
##     "switch": "<id>", "action": "press|release|hold|doubletap"
##     "encoder": "<id>", "action": "rotate|click|hold", "delta": <int>
##     "expression": "<id>", "action": "change|press|release", "position": <int>
##     "inbound": { "event":"cc|pc|note", "channel":<n>, "number":<n>, "value":<n> }
##     "advance_ms": <n>   (move the clock forward; due timers fire)
##   expectations (all optional):
##     "expect_midi":  [ "<midi str>", ... ]   (compared as a sorted multiset)
##     "check_led":    { "<ctl>": { "color":"..","label":"..","blink":bool }, ... }
##     "check_state":  { "<stateId>": <bool|int|string>, ... }
##
## Emitted-MIDI strings: "cc ch<c> cc<n> <v>" / "pc ch<c> prog<n>" / "note ch<c> n<n> <v>".

import std/[json, os, strutils, algorithm, tables]
import icapn_engine

var total_checks = 0
var total_fail = 0
var total_evals = 0
var failed_evals = 0

proc fail(eval_name, step_label, msg: string) =
  inc total_fail
  echo "    FAIL [", eval_name, " / ", step_label, "] ", msg

proc ok() = inc total_checks

proc sorted_strs(xs: seq[string]): seq[string] =
  result = xs
  result.sort()

proc json_to_str(j: JsonNode): string =
  case j.kind
  of JString: j.get_str
  of JInt: $j.get_int
  of JBool: (if j.get_bool: "true" else: "false")
  else: $j

proc run_step(e: Engine, eval_name: string, idx: int, step: JsonNode) =
  let label = step{"comment"}.get_str("step " & $idx)
  # --- fire event ---
  if step.has_key("switch"):
    e.switch_event(step["switch"].get_str, step{"action"}.get_str("press"))
  elif step.has_key("encoder"):
    e.encoder_event(step["encoder"].get_str, step{"action"}.get_str("rotate"),
                   step{"delta"}.get_int(0))
  elif step.has_key("expression"):
    e.expression_event(step["expression"].get_str, step{"action"}.get_str("change"),
                      step{"position"}.get_int(-1))
  elif step.has_key("advance_ms"):
    e.advance(step["advance_ms"].get_int)
  elif step.has_key("inbound"):
    let ib = step["inbound"]
    e.inbound_event(ib["event"].get_str, ib{"channel"}.get_int(1),
                   ib{"number"}.get_int(0), ib{"value"}.get_int(0))

  let emitted = e.take_midi()

  # --- check emitted MIDI (sorted multiset) ---
  if step.has_key("expect_midi"):
    var want: seq[string] = @[]
    for m in step["expect_midi"]: want.add m.get_str
    let got_s = sorted_strs(emitted)
    let want_s = sorted_strs(want)
    if got_s == want_s: ok()
    else:
      fail(eval_name, label, "midi mismatch\n        want: " & $want_s &
           "\n        got:  " & $got_s)

  # --- check LEDs ---
  if step.has_key("check_led"):
    for ctl_id, spec in step["check_led"].pairs:
      let l = e.led(ctl_id)
      if spec.has_key("color"):
        if l.color == spec["color"].get_str: ok()
        else: fail(eval_name, label, ctl_id & ".color want " &
                   spec["color"].get_str & " got " & l.color)
      if spec.has_key("label"):
        if l.label == spec["label"].get_str: ok()
        else: fail(eval_name, label, ctl_id & ".label want '" &
                   spec["label"].get_str & "' got '" & l.label & "'")
      if spec.has_key("blink"):
        if l.blink == spec["blink"].get_bool: ok()
        else: fail(eval_name, label, ctl_id & ".blink want " &
                   $spec["blink"].get_bool & " got " & $l.blink)

  # --- check state ---
  if step.has_key("check_state"):
    for sid, want in step["check_state"].pairs:
      let got = val_str(e.state.get_or_default(sid, Value(kind: vk_str, s: "<unset>")))
      if got == json_to_str(want): ok()
      else: fail(eval_name, label, "state " & sid & " want " &
                 json_to_str(want) & " got " & got)

proc resolve_tree(spec: JsonNode, spec_path: string): JsonNode =
  let t = spec["tree"]
  if t.kind == JString:
    let p = spec_path.parent_dir / t.get_str
    result = parse_file(p)
  else:
    result = t

proc run_eval(spec_path: string) =
  inc total_evals
  let spec = parse_file(spec_path)
  let name = spec{"name"}.get_str(spec_path.extract_filename)
  let before = total_fail
  echo "== ", name, "  (", spec_path.extract_filename, ")"
  let tree = resolve_tree(spec, spec_path)
  let e = new_engine(tree)
  var i = 0
  for step in spec["steps"]:
    run_step(e, name, i, step)
    inc i
  if e.warnings.len > 0:
    for w in e.warnings: echo "    warn: ", w
  if total_fail > before: inc failed_evals

when is_main_module:
  var specs: seq[string] = @[]
  for i in 1 .. param_count():
    specs.add param_str(i)
  if specs.len == 0:
    # default: every *.json in the evals/ dir next to this binary's source
    let dir = current_source_path().parent_dir / "evals"
    for f in walk_files(dir / "*.json"):
      specs.add f
    specs.sort()
  for s in specs:
    run_eval(s)
  echo ""
  echo "-----------------------------------------------------------"
  echo "evals: ", total_evals, "   eval failures: ", failed_evals
  echo "assertions: ", total_checks + total_fail, "   passed: ", total_checks,
       "   failed: ", total_fail
  if total_fail > 0: quit(1)
