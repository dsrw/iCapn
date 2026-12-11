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

proc colour_family(hex: string): string =
  ## dark / neutral / hue family of an RRGGBB string.
  if hex.len != 6: return "dark"
  var r, g, b: float
  try:
    r = parseHexInt(hex[0..1]).float / 255
    g = parseHexInt(hex[2..3]).float / 255
    b = parseHexInt(hex[4..5]).float / 255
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
  var m = initTable[string, string]()
  var enc = ""
  for c in tree{"controls"}.getElems:
    let kind = c{"kind"}.getStr
    let id = c{"id"}.getStr
    case kind
    of "switch":
      let k = $c{"index"}.getInt(-1)
      if not m.hasKey(k): m[k] = id
    of "expression":
      let k = "exp" & $c{"index"}.getInt(-1)
      if not m.hasKey(k): m[k] = id
    of "encoder":
      if enc == "": enc = id
    else: discard
  (m, enc)

proc run_spec(spec, tree: JsonNode): Scorer =
  var s: Scorer
  let (ids, enc) = index_map(tree)
  let e = newEngine(tree)
  var i = 0
  for step in spec["steps"]:
    let label = step{"comment"}.getStr("step " & $i)
    inc i
    var missing = ""
    try:
      if step.hasKey("switch"):
        let k = $step["switch"].getInt
        if ids.hasKey(k): e.switchEvent(ids[k], step{"action"}.getStr("press"))
        else: missing = "switch " & k
      elif step.hasKey("encoder"):
        if enc != "": e.encoderEvent(enc, step{"action"}.getStr("rotate"), step{"delta"}.getInt(0))
        else: missing = "encoder"
      elif step.hasKey("expression"):
        let k = "exp" & $step["expression"].getInt
        if ids.hasKey(k):
          e.expressionEvent(ids[k], step{"action"}.getStr("change"), step{"position"}.getInt(-1))
        else: missing = "expression " & k
    except CatchableError as ex:
      missing = "engine error: " & ex.msg
    let emitted = e.takeMidi()
    if step.hasKey("expect_midi"):
      var want: seq[string] = @[]
      for m in step["expect_midi"]: want.add m.getStr
      # exact multiset, except a want ending in " *" matches any value
      var got = emitted
      var ok = got.len == want.len
      if ok:
        var used = newSeq[bool](got.len)
        for w in want:
          var hit = false
          for j, g in got:
            if used[j]: continue
            if g == w or (w.endsWith(" *") and g.startsWith(w[0 .. ^2])):
              used[j] = true
              hit = true
              break
          if not hit: ok = false
      want.sort(); got.sort()
      s.check(missing == "" and ok,
              label & ": midi want " & $want & " got " & $got & (if missing != "": " (" & missing & ")" else: ""))
    if step.hasKey("led"):
      for k, want in step["led"].pairs:
        if not ids.hasKey(k):
          s.check(false, label & ": no control " & k)
          continue
        let fam = colour_family(e.led(ids[k]).color)
        let w = want.getStr
        let ok = (w == fam) or (w == "lit" and fam != "dark")
        s.check(ok, label & ": led " & k & " want " & w & " got " & fam & " (" & e.led(ids[k]).color & ")")
    if step.hasKey("blink"):
      for k, want in step["blink"].pairs:
        let ok = ids.hasKey(k) and e.led(ids[k]).blink == want.getBool
        s.check(ok, label & ": blink " & k & " want " & $want.getBool)
    if step.hasKey("label_has"):
      for k, alts in step["label_has"].pairs:
        var ok = false
        if ids.hasKey(k):
          let lab = e.led(ids[k]).label.toLowerAscii
          for a in alts:
            if a.getStr.toLowerAscii in lab: ok = true
        s.check(ok, label & ": label " & k & " want one of " & $alts &
                " got '" & (if ids.hasKey(k): e.led(ids[k]).label else: "") & "'")
  s

when isMainModule:
  if paramCount() < 2:
    quit("usage: fm_eval <spec.json> <tree.json>", 2)
  var o = %*{"checks": 0, "passed": 0, "fails": []}
  try:
    let s = run_spec(parseFile(paramStr(1)), parseFile(paramStr(2)))
    o = %*{"checks": s.checks, "passed": s.passed, "fails": s.fails}
  except CatchableError as ex:
    o["error"] = %ex.msg
  echo $o
