## Copied from dsl/fm/fm_eval.nim on spike/fm-authoring, for dsl/v1/gate.py; build with
## `nim c -d:release -o:build/fm_eval dsl/v1/fm_eval.nim`.
##
## fm_eval -- id-agnostic behaviour scoring for generated DSL trees.
##
## The engine evals (dsl/engine/evals) address the golden tree's ids. A
## generated tree names things its own way, so these specs address controls by
## *index* (switch number, expression number, "the encoder") and check only what
## a player would see: emitted MIDI (exact multiset) and LED colour by family.
##
##   fm_eval <spec.json> <tree.json>   -> one JSON line: {"checks","passed","fails","error"}
##
## Spec: {"name", "steps": [step...]}; a step fires at most one event:
##   "switch": n, "action": press|release|hold|doubletap
##   "encoder": true, "action": rotate|click|hold, "delta": d
##   "expression": n, "action": change|press|release, "position": p
## and checks any of:
##   "expect_midi": ["cc ch2 cc40 127", ...]
##   "led":   {"<n>": "dark"|"lit"|"red"|"orange"|"yellow"|"green"|"cyan"|"blue"|"purple"|"neutral"}
##   "blink": {"<n>": bool}
##   "label_has": {"<n>": ["alt1", "alt2"]}   (case-insensitive substring, any)
## LED keys are switch numbers; "exp<n>" for an expression pedal.

import std/[json, os, strutils, algorithm, tables, math]
import ../engine/icapn_engine

type Scorer = object
  checks, passed: int
  fails: seq[string]

proc check(s: var Scorer, ok: bool, msg: string) =
  inc s.checks
  if ok: inc s.passed
  else: s.fails.add msg

proc colour_family(look: string): string =
  ## dark / neutral / hue family of an "RRGGBB" or "RRGGBB/NN" (at NN%) colour:
  ## as it's seen, so a colour at a low brightness reads dark.
  let slash = look.find('/')
  let hex = if slash >= 0: look[0 ..< slash] else: look
  if hex.len != 6: return "dark"
  var r, g, b: float
  try:
    let level = (if slash >= 0: parse_int(look[slash + 1 .. ^1]) else: 100).float / 100
    r = parse_hex_int(hex[0..1]).float / 255 * level
    g = parse_hex_int(hex[2..3]).float / 255 * level
    b = parse_hex_int(hex[4..5]).float / 255 * level
  except ValueError:
    return "dark"
  let mx = max(r, max(g, b))
  let mn = min(r, min(g, b))
  if mx < 0.3: return "dark"
  let sat = (mx - mn) / mx
  if sat < 0.2: return "neutral"
  var hue: float
  let d = mx - mn
  if mx == r: hue = 60 * (((g - b) / d) mod 6)
  elif mx == g: hue = 60 * (((b - r) / d) + 2)
  else: hue = 60 * (((r - g) / d) + 4)
  if hue < 0: hue += 360
  if hue < 15 or hue >= 345: "red"
  elif hue < 42: "orange"
  elif hue < 70: "yellow"
  elif hue < 165: "green"
  elif hue < 195: "cyan"
  elif hue < 255: "blue"
  else: "purple"

proc index_map(tree: JsonNode): (Table[string, string], string) =
  ## "<n>" -> switch id, "exp<n>" -> expression id; plus the encoder id.
  var m = init_table[string, string]()
  var enc = ""
  for c in tree{"controls"}.get_elems:
    let kind = c{"kind"}.get_str
    let id = c{"id"}.get_str
    case kind
    of "switch":
      let k = $c{"index"}.get_int(-1)
      if not m.has_key(k): m[k] = id
    of "expression":
      let k = "exp" & $c{"index"}.get_int(-1)
      if not m.has_key(k): m[k] = id
    of "encoder":
      if enc == "": enc = id
    else: discard
  (m, enc)

proc run_spec(spec, tree: JsonNode): Scorer =
  var s: Scorer
  let (ids, enc) = index_map(tree)
  let e = new_engine(tree)
  var i = 0
  for step in spec["steps"]:
    let label = step{"comment"}.get_str("step " & $i)
    inc i
    var missing = ""
    try:
      if step.has_key("switch"):
        let k = $step["switch"].get_int
        if ids.has_key(k): e.switch_event(ids[k], step{"action"}.get_str("press"))
        else: missing = "switch " & k
      elif step.has_key("encoder"):
        if enc != "": e.encoder_event(enc, step{"action"}.get_str("rotate"), step{"delta"}.get_int(0))
        else: missing = "encoder"
      elif step.has_key("expression"):
        let k = "exp" & $step["expression"].get_int
        if ids.has_key(k):
          e.expression_event(ids[k], step{"action"}.get_str("change"), step{"position"}.get_int(-1))
        else: missing = "expression " & k
    except CatchableError as ex:
      missing = "engine error: " & ex.msg
    let emitted = e.take_midi()
    if step.has_key("expect_midi"):
      var want: seq[string] = @[]
      for m in step["expect_midi"]: want.add m.get_str
      # exact multiset, except a want ending in " *" matches any value
      var got = emitted
      var ok = got.len == want.len
      if ok:
        var used = new_seq[bool](got.len)
        for w in want:
          var hit = false
          for j, g in got:
            if used[j]: continue
            if g == w or (w.ends_with(" *") and g.starts_with(w[0 .. ^2])):
              used[j] = true
              hit = true
              break
          if not hit: ok = false
      want.sort(); got.sort()
      s.check(missing == "" and ok,
              label & ": midi want " & $want & " got " & $got & (if missing != "": " (" & missing & ")" else: ""))
    if step.has_key("led"):
      for k, want in step["led"].pairs:
        if not ids.has_key(k):
          s.check(false, label & ": no control " & k)
          continue
        let fam = colour_family(e.led(ids[k]).color)
        let w = want.get_str
        let ok = (w == fam) or (w == "lit" and fam != "dark")
        s.check(ok, label & ": led " & k & " want " & w & " got " & fam & " (" & e.led(ids[k]).color & ")")
    if step.has_key("blink"):
      for k, want in step["blink"].pairs:
        let ok = ids.has_key(k) and e.led(ids[k]).blink == want.get_bool
        s.check(ok, label & ": blink " & k & " want " & $want.get_bool)
    if step.has_key("label_has"):
      for k, alts in step["label_has"].pairs:
        var ok = false
        if ids.has_key(k):
          let lab = e.led(ids[k]).label.to_lower_ascii
          for a in alts:
            if a.get_str.to_lower_ascii in lab: ok = true
        s.check(ok, label & ": label " & k & " want one of " & $alts &
                " got '" & (if ids.has_key(k): e.led(ids[k]).label else: "") & "'")
  s

proc run_trace(spec, tree: JsonNode): JsonNode =
  ## No checks: what each step did. One entry per step: emitted MIDI and every LED's
  ## colour family. For self-checks, where there is no spec to score against.
  let (ids, enc) = index_map(tree)
  let e = new_engine(tree)
  var steps = new_jarray()
  for step in spec["steps"]:
    var err = ""
    try:
      if step.has_key("switch"):
        let k = $step["switch"].get_int
        if ids.has_key(k): e.switch_event(ids[k], step{"action"}.get_str("press"))
        else: err = "no switch " & k
      elif step.has_key("expression"):
        let k = "exp" & $step["expression"].get_int
        if ids.has_key(k): e.expression_event(ids[k], step{"action"}.get_str("change"), step{"position"}.get_int(-1))
        else: err = "no " & k
      elif step.has_key("encoder"):
        if enc != "": e.encoder_event(enc, step{"action"}.get_str("rotate"), step{"delta"}.get_int(0))
        else: err = "no encoder"
    except CatchableError as ex:
      err = "engine error: " & ex.msg
    var leds = new_jobject()
    for k, id in ids:
      leds[k] = %colour_family(e.led(id).color)
    steps.add %*{"midi": e.take_midi(), "leds": leds, "error": err}
  var controls = new_jarray()
  for k in ids.keys: controls.add %k
  %*{"controls": controls, "steps": steps}

when is_main_module:
  if param_count() >= 3 and param_str(1) == "--trace":
    echo $run_trace(parse_file(param_str(2)), parse_file(param_str(3)))
    quit(0)
  if param_count() < 2:
    quit("usage: fm_eval <spec.json> <tree.json> | fm_eval --trace <steps.json> <tree.json>", 2)
  var o = %*{"checks": 0, "passed": 0, "fails": []}
  try:
    let s = run_spec(parse_file(param_str(1)), parse_file(param_str(2)))
    o = %*{"checks": s.checks, "passed": s.passed, "fails": s.fails}
  except CatchableError as ex:
    o["error"] = %ex.msg
  echo $o
