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

var totalChecks = 0
var totalFail = 0
var totalEvals = 0
var failedEvals = 0

proc fail(evalName, stepLabel, msg: string) =
  inc totalFail
  echo "    FAIL [", evalName, " / ", stepLabel, "] ", msg

proc ok() = inc totalChecks

proc sortedStrs(xs: seq[string]): seq[string] =
  result = xs
  result.sort()

proc jsonToStr(j: JsonNode): string =
  case j.kind
  of JString: j.getStr
  of JInt: $j.getInt
  of JBool: (if j.getBool: "true" else: "false")
  else: $j

proc runStep(e: Engine, evalName: string, idx: int, step: JsonNode) =
  let label = step{"comment"}.getStr("step " & $idx)
  # --- fire event ---
  if step.hasKey("switch"):
    e.switchEvent(step["switch"].getStr, step{"action"}.getStr("press"))
  elif step.hasKey("encoder"):
    e.encoderEvent(step["encoder"].getStr, step{"action"}.getStr("rotate"),
                   step{"delta"}.getInt(0))
  elif step.hasKey("expression"):
    e.expressionEvent(step["expression"].getStr, step{"action"}.getStr("change"),
                      step{"position"}.getInt(-1))
  elif step.hasKey("advance_ms"):
    e.advance(step["advance_ms"].getInt)
  elif step.hasKey("inbound"):
    let ib = step["inbound"]
    e.inboundEvent(ib["event"].getStr, ib{"channel"}.getInt(1),
                   ib{"number"}.getInt(0), ib{"value"}.getInt(0))

  let emitted = e.takeMidi()

  # --- check emitted MIDI (sorted multiset) ---
  if step.hasKey("expect_midi"):
    var want: seq[string] = @[]
    for m in step["expect_midi"]: want.add m.getStr
    let gotS = sortedStrs(emitted)
    let wantS = sortedStrs(want)
    if gotS == wantS: ok()
    else:
      fail(evalName, label, "midi mismatch\n        want: " & $wantS &
           "\n        got:  " & $gotS)

  # --- check LEDs ---
  if step.hasKey("check_led"):
    for ctlId, spec in step["check_led"].pairs:
      let l = e.led(ctlId)
      if spec.hasKey("color"):
        if l.color == spec["color"].getStr: ok()
        else: fail(evalName, label, ctlId & ".color want " &
                   spec["color"].getStr & " got " & l.color)
      if spec.hasKey("label"):
        if l.label == spec["label"].getStr: ok()
        else: fail(evalName, label, ctlId & ".label want '" &
                   spec["label"].getStr & "' got '" & l.label & "'")
      if spec.hasKey("blink"):
        if l.blink == spec["blink"].getBool: ok()
        else: fail(evalName, label, ctlId & ".blink want " &
                   $spec["blink"].getBool & " got " & $l.blink)

  # --- check state ---
  if step.hasKey("check_state"):
    for sid, want in step["check_state"].pairs:
      let got = valStr(e.state.getOrDefault(sid, Value(kind: vkStr, s: "<unset>")))
      if got == jsonToStr(want): ok()
      else: fail(evalName, label, "state " & sid & " want " &
                 jsonToStr(want) & " got " & got)

proc resolveTree(spec: JsonNode, specPath: string): JsonNode =
  let t = spec["tree"]
  if t.kind == JString:
    let p = specPath.parentDir / t.getStr
    result = parseFile(p)
  else:
    result = t

proc runEval(specPath: string) =
  inc totalEvals
  let spec = parseFile(specPath)
  let name = spec{"name"}.getStr(specPath.extractFilename)
  let before = totalFail
  echo "== ", name, "  (", specPath.extractFilename, ")"
  let tree = resolveTree(spec, specPath)
  let e = newEngine(tree)
  var i = 0
  for step in spec["steps"]:
    runStep(e, name, i, step)
    inc i
  if e.warnings.len > 0:
    for w in e.warnings: echo "    warn: ", w
  if totalFail > before: inc failedEvals

when isMainModule:
  var specs: seq[string] = @[]
  for i in 1 .. paramCount():
    specs.add paramStr(i)
  if specs.len == 0:
    # default: every *.json in the evals/ dir next to this binary's source
    let dir = currentSourcePath().parentDir / "evals"
    for f in walkFiles(dir / "*.json"):
      specs.add f
    specs.sort()
  for s in specs:
    runEval(s)
  echo ""
  echo "-----------------------------------------------------------"
  echo "evals: ", totalEvals, "   eval failures: ", failedEvals
  echo "assertions: ", totalChecks + totalFail, "   passed: ", totalChecks,
       "   failed: ", totalFail
  if totalFail > 0: quit(1)
