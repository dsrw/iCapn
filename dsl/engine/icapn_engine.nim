## icapn_engine — a minimal, standalone host interpreter for the iCap'n DSL v0.1 IR.
##
## This is a clean-room PROOF (spike). It loads a DSL JSON tree, maintains state,
## evaluates pure `expr` nodes, executes `action` nodes, dispatches input events,
## enforces radio groups, applies/clears scenes (incl. touch_amp), runs param-edit
## mode, and recomputes reactive color/label/blink on demand.
##
## It deliberately does NOT import anything under icaptain/src/icaptain — it is a
## standalone host proof. No hardware, no performance work.
##
## The `script` escape-hatch op/expr is intentionally UNIMPLEMENTED: a script node
## raises ScriptUnimplemented (the runner treats it as a stub, never on the
## required path, per schema.md §0/§3/§4).

import std/[json, tables, strutils, sequtils, options, algorithm]

type
  ValKind* = enum vkBool, vkInt, vkStr
  Value* = object
    case kind*: ValKind
    of vkBool: b*: bool
    of vkInt:  i*: int
    of vkStr:  s*: string

  ScriptUnimplemented* = object of CatchableError

  EvalCtx = object
    position: Option[int]   ## expression pedal position / input:"position"
    value: Option[int]      ## inbound cc value / input:"value"
    rotate: Option[int]     ## encoder delta / input:"rotate"
    vars: Table[string, int] ## `as`-bound inbound values

  Engine* = ref object
    tree*: JsonNode
    bindings: JsonNode
    scenesNode: JsonNode
    onMidi: JsonNode
    stateDecl: Table[string, JsonNode]
    state*: Table[string, Value]
    groups: seq[JsonNode]
    controls: OrderedTable[string, JsonNode]
    down: Table[string, bool]
    held: Table[string, bool]
    defaultChannel: int
    sceneManaged: seq[string]  ## union of effects_on across all scenes, first-seen order
    paramEditEnabled: bool
    paramEditEnter: string
    # param-edit live state
    editing*: string           ## control id currently in param-edit, or ""
    editParamIdx*: int
    paramVals: Table[string, int]  ## key "ctlId/paramId" -> current value
    ctx: EvalCtx
    midiLog*: seq[string]      ## emitted MIDI, as compact strings
    nowMs*: int                ## the engine clock (advanced by `advance`)
    timers: OrderedTable[string, tuple[due: int, actions: JsonNode]]
    snapDecl: Table[string, JsonNode]
    snapSlots: Table[string, Table[int, seq[Value]]]  ## snapshot id -> slot -> values
    warnings*: seq[string]

# ---------------------------------------------------------------------------
# Value helpers
# ---------------------------------------------------------------------------

proc vb(x: bool): Value = Value(kind: vkBool, b: x)
proc vi(x: int): Value = Value(kind: vkInt, i: x)
proc vs(x: string): Value = Value(kind: vkStr, s: x)

proc valStr*(v: Value): string =
  case v.kind
  of vkBool: (if v.b: "true" else: "false")
  of vkInt:  $v.i
  of vkStr:  v.s

proc valInt(v: Value): int =
  case v.kind
  of vkBool: (if v.b: 1 else: 0)
  of vkInt:  v.i
  of vkStr:
    try: parseInt(v.s) except CatchableError: 0

proc valBool(v: Value): bool =
  case v.kind
  of vkBool: v.b
  of vkInt:  v.i != 0
  of vkStr:  v.s notin ["", "false", "0", "off"]

proc valEq(a, b: Value): bool =
  if a.kind == b.kind:
    case a.kind
    of vkBool: a.b == b.b
    of vkInt:  a.i == b.i
    of vkStr:  a.s == b.s
  else:
    valStr(a) == valStr(b)

# ---------------------------------------------------------------------------
# Loading
# ---------------------------------------------------------------------------

proc coerceToDecl(decl: JsonNode, v: Value): Value =
  ## Coerce a value to a state declaration's type.
  case decl["type"].getStr
  of "bool": vb(valBool(v))
  of "int":
    var x = valInt(v)
    if decl.hasKey("min"): x = max(x, decl["min"].getInt)
    if decl.hasKey("max"): x = min(x, decl["max"].getInt)
    vi(x)
  of "enum":
    # an enum only takes one of its values; anything else is ignored
    let s = valStr(v)
    for x in decl{"values"}:
      if x.getStr == s: return vs(s)
    Value(kind: vkStr, s: "\0invalid")
  else: v

proc jsonToValue(decl: JsonNode, j: JsonNode): Value =
  case decl["type"].getStr
  of "bool": vb(if j.kind == JBool: j.getBool else: false)
  of "int":  vi(if j.kind == JInt: j.getInt else: 0)
  of "enum": vs(if j.kind == JString: j.getStr else: "")
  else: vs($j)

proc newEngine*(tree: JsonNode): Engine =
  result = Engine()
  result.tree = tree
  result.bindings = tree{"bindings"}
  if result.bindings == nil: result.bindings = newJObject()
  result.scenesNode = tree{"scenes"}
  if result.scenesNode == nil: result.scenesNode = newJObject()
  result.onMidi = tree{"on_midi"}
  result.defaultChannel = tree{"device", "default_channel"}.getInt(1)

  result.stateDecl = initTable[string, JsonNode]()
  result.state = initTable[string, Value]()
  if tree.hasKey("state"):
    for d in tree["state"]:
      let id = d["id"].getStr
      result.stateDecl[id] = d
      if d.hasKey("default"):
        result.state[id] = jsonToValue(d, d["default"])
      else:
        result.state[id] =
          case d["type"].getStr
          of "bool": vb(false)
          of "int":  vi(d{"min"}.getInt(0))
          of "enum": vs(if d.hasKey("values") and d["values"].len > 0: d["values"][0].getStr else: "")
          else: vs("")

  result.groups = @[]
  if tree.hasKey("groups"):
    for g in tree["groups"]: result.groups.add g

  result.controls = initOrderedTable[string, JsonNode]()
  for c in tree["controls"]:
    result.controls[c["id"].getStr] = c

  # scene-managed set: union of effects_on across all scenes, first-seen order
  result.sceneManaged = @[]
  for _, sc in result.scenesNode.pairs:
    if sc.hasKey("effects_on"):
      for e in sc["effects_on"]:
        let id = e.getStr
        if id notin result.sceneManaged: result.sceneManaged.add id

  result.paramEditEnabled = tree{"param_edit", "enabled"}.getBool(true)
  result.paramEditEnter = tree{"param_edit", "enter"}.getStr("hold")
  result.editing = ""
  result.editParamIdx = 0
  result.paramVals = initTable[string, int]()
  result.down = initTable[string, bool]()
  result.held = initTable[string, bool]()
  result.midiLog = @[]
  result.warnings = @[]
  result.timers = initOrderedTable[string, tuple[due: int, actions: JsonNode]]()
  result.snapDecl = initTable[string, JsonNode]()
  result.snapSlots = initTable[string, Table[int, seq[Value]]]()
  if tree.hasKey("snapshots"):
    for sn in tree["snapshots"]:
      result.snapDecl[sn["id"].getStr] = sn

proc loadEngineFromFile*(path: string): Engine =
  newEngine(parseFile(path))

# ---------------------------------------------------------------------------
# MIDI emission
# ---------------------------------------------------------------------------

proc chanOf(e: Engine, m: JsonNode): int =
  let c = m{"channel"}
  if c == nil or c.kind == JNull: e.defaultChannel else: c.getInt

proc emitCC(e: Engine, chan, cc, value: int) =
  e.midiLog.add "cc ch" & $chan & " cc" & $cc & " " & $value

proc emitPC(e: Engine, chan, program: int, bank: JsonNode = nil) =
  var s = "pc ch" & $chan & " prog" & $program
  if bank != nil and bank.kind == JObject:
    s.add " bank" & $bank{"msb"}.getInt(0) & "/" & $bank{"lsb"}.getInt(0)
  e.midiLog.add s

proc emitNote(e: Engine, chan, note, vel: int) =
  e.midiLog.add "note ch" & $chan & " n" & $note & " " & $vel

# forward decls
proc evalExpr(e: Engine, n: JsonNode): Value
proc runActions(e: Engine, actions: JsonNode)

proc resolveValueExpr(e: Engine, v: JsonNode): int =
  if v == nil: return 0
  case v.kind
  of JInt: v.getInt
  of JString:
    case v.getStr
    of "on": 127
    of "off": 0
    else: valInt(vs(v.getStr))
  else: valInt(evalExpr(e, v))

proc sendMidi(e: Engine, m: JsonNode) =
  case m["type"].getStr
  of "cc":
    e.emitCC(e.chanOf(m), m["cc"].getInt, e.resolveValueExpr(m{"value"}))
  of "pc":
    e.emitPC(e.chanOf(m), m["program"].getInt, m{"bank"})
  of "note":
    e.emitNote(e.chanOf(m), m["note"].getInt, e.resolveValueExpr(m{"velocity"}))
  else: discard

# ---------------------------------------------------------------------------
# Expression evaluation (pure)
# ---------------------------------------------------------------------------

proc getState(e: Engine, id: string): Value =
  if id in e.state: e.state[id]
  else: vs("")

proc groupById(e: Engine, id: string): JsonNode =
  for g in e.groups:
    if g["id"].getStr == id: return g
  nil

proc evalExpr(e: Engine, n: JsonNode): Value =
  case n.kind
  of JBool:   return vb(n.getBool)
  of JInt:    return vi(n.getInt)
  of JFloat:  return vi(n.getInt)
  of JString: return vs(n.getStr)
  of JNull:   return vs("")
  of JObject: discard
  else: return vs("")

  if n.hasKey("get"):
    return e.getState(n["get"].getStr)
  if n.hasKey("ctl") and n.hasKey("prop"):
    let id = n["ctl"].getStr
    case n["prop"].getStr
    of "down", "pressed": return vb(e.down.getOrDefault(id, false))
    of "held": return vb(e.held.getOrDefault(id, false))
    else: return vb(false)
  if n.hasKey("timer") and n.hasKey("prop"):
    return vb(n["timer"].getStr in e.timers)
  if n.hasKey("group") and n.hasKey("prop"):
    let g = e.groupById(n["group"].getStr)
    if g != nil: return e.getState(g["state"].getStr)
    return vs("")
  if n.hasKey("input"):
    case n["input"].getStr
    of "position": return vi(e.ctx.position.get(0))
    of "value":    return vi(e.ctx.value.get(0))
    of "rotate":   return vi(e.ctx.rotate.get(0))
    else: return vi(0)
  if n.hasKey("eq"): return vb(valEq(e.evalExpr(n["eq"][0]), e.evalExpr(n["eq"][1])))
  if n.hasKey("ne"): return vb(not valEq(e.evalExpr(n["ne"][0]), e.evalExpr(n["ne"][1])))
  if n.hasKey("lt"): return vb(valInt(e.evalExpr(n["lt"][0])) <  valInt(e.evalExpr(n["lt"][1])))
  if n.hasKey("le"): return vb(valInt(e.evalExpr(n["le"][0])) <= valInt(e.evalExpr(n["le"][1])))
  if n.hasKey("gt"): return vb(valInt(e.evalExpr(n["gt"][0])) >  valInt(e.evalExpr(n["gt"][1])))
  if n.hasKey("ge"): return vb(valInt(e.evalExpr(n["ge"][0])) >= valInt(e.evalExpr(n["ge"][1])))
  if n.hasKey("and"):
    for x in n["and"]:
      if not valBool(e.evalExpr(x)): return vb(false)
    return vb(true)
  if n.hasKey("or"):
    for x in n["or"]:
      if valBool(e.evalExpr(x)): return vb(true)
    return vb(false)
  if n.hasKey("not"): return vb(not valBool(e.evalExpr(n["not"])))
  if n.hasKey("add"): return vi(valInt(e.evalExpr(n["add"][0])) + valInt(e.evalExpr(n["add"][1])))
  if n.hasKey("sub"): return vi(valInt(e.evalExpr(n["sub"][0])) - valInt(e.evalExpr(n["sub"][1])))
  if n.hasKey("concat"):
    var s = ""
    for x in n["concat"]: s.add valStr(e.evalExpr(x))
    return vs(s)
  if n.hasKey("cond"):
    for arm in n["cond"]:
      if valBool(e.evalExpr(arm["when"])): return e.evalExpr(arm["then"])
    if n.hasKey("else"): return e.evalExpr(n["else"])
    return vs("")
  if n.hasKey("match"):
    let key = valStr(e.evalExpr(n["match"]))
    let cases = n["cases"]
    if cases.hasKey(key): return e.evalExpr(cases[key])
    if n.hasKey("else"): return e.evalExpr(n["else"])
    return vs("")
  if n.hasKey("script"):
    raise newException(ScriptUnimplemented, "script-expr escape hatch is unimplemented (off required path)")
  return vs("")

# ---------------------------------------------------------------------------
# Effects / groups / scenes
# ---------------------------------------------------------------------------

proc setState(e: Engine, id: string, v: Value) =
  if id in e.stateDecl:
    let c = coerceToDecl(e.stateDecl[id], v)
    if c.kind == vkStr and c.s == "\0invalid":
      e.warnings.add "set: '" & valStr(v) & "' isn't a value of " & id
      return
    e.state[id] = c
  else:
    e.state[id] = v

proc sendEffect(e: Engine, effId: string, on: bool) =
  ## Send a binding's bypass on/off and mirror its `state` if present.
  if not e.bindings.hasKey(effId):
    e.warnings.add "effect: unknown binding '" & effId & "'"
    return
  let b = e.bindings[effId]
  let onVal = b{"on_value"}.getInt(127)
  let offVal = b{"off_value"}.getInt(0)
  if b.hasKey("bypass"):
    let m = b["bypass"]
    case m["type"].getStr
    of "cc":   e.emitCC(e.chanOf(m), m["cc"].getInt, (if on: onVal else: offVal))
    of "pc":   e.emitPC(e.chanOf(m), m["program"].getInt, m{"bank"})
    of "note": e.emitNote(e.chanOf(m), m["note"].getInt, (if on: onVal else: offVal))
    else: discard
  if b.hasKey("state"):
    e.setState(b["state"].getStr, vb(on))

proc selectGroup(e: Engine, g: JsonNode, value: string) =
  ## Set a radio group's state and (if it has `members`) send each member's
  ## bypass: selected = on, the rest = off.
  e.setState(g["state"].getStr, vs(value))
  if g.hasKey("members"):
    for memVal, effJ in g["members"].pairs:
      e.sendEffect(effJ.getStr, memVal == value)

proc applyAmp(e: Engine, ampVal: string) =
  ## Apply a scene's amp: find the radio group that owns this enum value.
  for g in e.groups:
    if g["kind"].getStr == "radio":
      if g.hasKey("members") and g["members"].hasKey(ampVal):
        e.selectGroup(g, ampVal); return
      let st = e.stateDecl.getOrDefault(g["state"].getStr, nil)
      if st != nil and st.hasKey("values"):
        for v in st["values"]:
          if v.getStr == ampVal: e.selectGroup(g, ampVal); return
  e.warnings.add "apply_scene: no radio group owns amp '" & ampVal & "'"

proc applyScene(e: Engine, sceneName: string, touchAmp: bool) =
  if not e.scenesNode.hasKey(sceneName):
    e.warnings.add "apply_scene: unknown scene '" & sceneName & "'"; return
  let sc = e.scenesNode[sceneName]
  var onSet: seq[string] = @[]
  if sc.hasKey("effects_on"):
    for x in sc["effects_on"]: onSet.add x.getStr
  # Scene-managed set: listed effects ON, every other scene-managed effect OFF.
  for eff in e.sceneManaged:
    e.sendEffect(eff, eff in onSet)
  if touchAmp and sc.hasKey("amp"):
    e.applyAmp(sc["amp"].getStr)

proc clearScene(e: Engine, sceneName: string) =
  if not e.scenesNode.hasKey(sceneName):
    e.warnings.add "clear_scene: unknown scene '" & sceneName & "'"; return
  let sc = e.scenesNode[sceneName]
  if sc.hasKey("effects_on"):
    for x in sc["effects_on"]: e.sendEffect(x.getStr, false)
  # amp deliberately untouched.

# ---------------------------------------------------------------------------
# Actions
# ---------------------------------------------------------------------------

proc cycleEnum(e: Engine, id: string) =
  let d = e.stateDecl.getOrDefault(id, nil)
  if d == nil or not d.hasKey("values"): return
  let vals = d["values"]
  let cur = valStr(e.getState(id))
  var idx = 0
  for k in 0 ..< vals.len:
    if vals[k].getStr == cur: idx = k; break
  e.setState(id, vs(vals[(idx + 1) mod vals.len].getStr))

proc bindingMirroring(e: Engine, stateId: string): string =
  ## The binding whose `state` mirrors this state, or "".
  for id, b in e.bindings.pairs:
    if b{"state"}.getStr("") == stateId: return id
  ""

proc storeSnapshot(e: Engine, id: string, slot: int) =
  let d = e.snapDecl.getOrDefault(id, nil)
  if d == nil:
    e.warnings.add "store: unknown snapshot '" & id & "'"; return
  if slot < 0 or slot >= d{"slots"}.getInt(1): return
  var vals: seq[Value]
  for st in d["states"]: vals.add e.getState(st.getStr)
  if id notin e.snapSlots: e.snapSlots[id] = initTable[int, seq[Value]]()
  e.snapSlots[id][slot] = vals

proc recallSnapshot(e: Engine, id: string, slot: int) =
  let d = e.snapDecl.getOrDefault(id, nil)
  if d == nil:
    e.warnings.add "recall: unknown snapshot '" & id & "'"; return
  if id notin e.snapSlots or slot notin e.snapSlots[id]: return
  let vals = e.snapSlots[id][slot]
  for k, st in d["states"].elems:
    let sid = st.getStr
    let b = e.bindingMirroring(sid)
    if b != "": e.sendEffect(b, valBool(vals[k]))   # sends + sets the state
    else: e.setState(sid, vals[k])

proc matchKey(v: Value): string = valStr(v)

proc runAction(e: Engine, a: JsonNode) =
  case a["op"].getStr
  of "set":
    e.setState(a["target"].getStr, e.evalExpr(a["value"]))
  of "toggle":
    let id = a["target"].getStr
    e.setState(id, vb(not valBool(e.getState(id))))
  of "cycle":
    e.cycleEnum(a["target"].getStr)
  of "select":
    let g = e.groupById(a["group"].getStr)
    if g != nil: e.selectGroup(g, valStr(e.evalExpr(a["value"])))
  of "send":
    e.sendMidi(a["midi"])
  of "effect":
    e.sendEffect(a["ref"].getStr, valBool(e.evalExpr(a["on"])))
  of "apply_scene":
    e.applyScene(valStr(e.evalExpr(a["scene"])), a{"touch_amp"}.getBool(true))
  of "clear_scene":
    e.clearScene(valStr(e.evalExpr(a["scene"])))
  of "if":
    if valBool(e.evalExpr(a["cond"])):
      e.runActions(a["then"])
    elif a.hasKey("else"):
      e.runActions(a["else"])
  of "match":
    let key = matchKey(e.evalExpr(a["value"]))
    let cases = a["cases"]
    if cases.hasKey(key): e.runActions(cases[key])
    elif a.hasKey("else"): e.runActions(a["else"])
  of "after":
    let id = a["timer"].getStr
    e.timers.del(id)                       # restart: re-queue at the end
    e.timers[id] = (due: e.nowMs + a["ms"].getInt, actions: a["do"])
  of "cancel":
    e.timers.del(a["timer"].getStr)
  of "store":
    let slot = if a.hasKey("slot"): valInt(e.evalExpr(a["slot"])) else: 0
    e.storeSnapshot(a["snapshot"].getStr, slot)
  of "recall":
    let slot = if a.hasKey("slot"): valInt(e.evalExpr(a["slot"])) else: 0
    e.recallSnapshot(a["snapshot"].getStr, slot)
  of "script":
    raise newException(ScriptUnimplemented, "script action escape hatch is unimplemented (off required path)")
  else:
    e.warnings.add "unknown op '" & a["op"].getStr & "'"

proc runActions(e: Engine, actions: JsonNode) =
  if actions == nil: return
  for a in actions: e.runAction(a)

# ---------------------------------------------------------------------------
# Param-edit
# ---------------------------------------------------------------------------

proc paramsOf(e: Engine, ctl: JsonNode): JsonNode =
  if ctl.hasKey("params"): ctl["params"] else: newJArray()

proc paramVal(e: Engine, ctlId: string, p: JsonNode): int =
  let key = ctlId & "/" & p["id"].getStr
  if key notin e.paramVals:
    e.paramVals[key] = p{"default"}.getInt(64)
  e.paramVals[key]

proc enterParamEdit(e: Engine, ctlId: string) =
  e.editing = ctlId
  e.editParamIdx = 0

proc exitParamEdit(e: Engine) =
  e.editing = ""
  e.editParamIdx = 0

# ---------------------------------------------------------------------------
# Event dispatch
# ---------------------------------------------------------------------------

proc clearCtx(e: Engine) =
  e.ctx = EvalCtx(vars: initTable[string, int]())

proc switchEvent*(e: Engine, id: string, kind: string) =
  ## kind in {press, release, hold, doubletap}
  e.clearCtx()
  let ctl = e.controls.getOrDefault(id, nil)
  if ctl == nil: return
  let on = ctl{"on"}
  case kind
  of "press":
    e.down[id] = true
    if e.editing == id:        # pressing the editing switch exits param-edit
      e.exitParamEdit(); return
    if on != nil and on.hasKey("press"): e.runActions(on["press"])
  of "release":
    # `held` still reads true inside the release handler, so it can tell a
    # hold's release from a tap's; it clears afterwards.
    e.down[id] = false
    if on != nil and on.hasKey("release"): e.runActions(on["release"])
    e.held[id] = false
  of "hold":
    let hasParams = ctl.hasKey("params") and ctl["params"].len > 0
    if hasParams and e.paramEditEnabled and e.paramEditEnter == "hold":
      e.enterParamEdit(id)
    else:
      e.held[id] = true
      if on != nil and on.hasKey("hold"): e.runActions(on["hold"])
  of "doubletap":
    if on != nil and on.hasKey("doubletap"): e.runActions(on["doubletap"])
  else: discard

proc encoderEvent*(e: Engine, id: string, kind: string, delta: int = 0) =
  ## kind in {rotate, click, hold}. In param-edit the encoder is runtime-owned.
  e.clearCtx()
  if e.editing != "":
    let ctl = e.controls[e.editing]
    let ps = e.paramsOf(ctl)
    if ps.len == 0: return
    case kind
    of "rotate":
      let p = ps[e.editParamIdx mod ps.len]
      let lo = p{"min"}.getInt(0)
      let hi = p{"max"}.getInt(127)
      let step = p{"step"}.getInt(1)
      var v = e.paramVal(e.editing, p) + delta * step
      if v < lo: v = lo
      if v > hi: v = hi
      e.paramVals[e.editing & "/" & p["id"].getStr] = v
      # param midi node carries no value; emit the current param value explicitly
      let m = p["midi"]
      e.emitCC(e.chanOf(m), m["cc"].getInt, v)
    of "click":
      e.editParamIdx = (e.editParamIdx + 1) mod ps.len
    else: discard
    return
  # not editing: run the encoder's own handlers
  let ctl = e.controls.getOrDefault(id, nil)
  if ctl == nil: return
  e.ctx.rotate = some(delta)
  let on = ctl{"on"}
  if on == nil: return
  case kind
  of "rotate":
    if on.hasKey("rotate"): e.runActions(on["rotate"])
  of "click":
    if on.hasKey("click"): e.runActions(on["click"])
  of "hold":
    if on.hasKey("hold"): e.runActions(on["hold"])
  else: discard

proc expressionEvent*(e: Engine, id: string, kind: string, position: int = -1) =
  ## kind in {change, press, release}
  e.clearCtx()
  if position >= 0: e.ctx.position = some(position)
  let ctl = e.controls.getOrDefault(id, nil)
  if ctl == nil: return
  let on = ctl{"on"}
  if on == nil: return
  if on.hasKey(kind): e.runActions(on[kind])

proc inboundEvent*(e: Engine, event: string, channel: int, number: int, value: int = 0) =
  ## event in {cc, pc, note}. `number` = cc#/program/note. `value` = cc value / velocity.
  e.clearCtx()
  e.ctx.value = some(value)
  # global on_midi handlers
  if e.onMidi != nil:
    for h in e.onMidi:
      if h["event"].getStr != event: continue
      if h.hasKey("channel") and h["channel"].getInt != channel: continue
      if h.hasKey("cases"):
        for c in h["cases"]:
          if c["match"].getInt == number:
            if c.hasKey("as"): e.ctx.vars[c["as"].getStr] = value
            e.runActions(c["do"])
  # control-level inbound handlers
  for _, ctl in e.controls.pairs:
    let on = ctl{"on"}
    if on == nil or not on.hasKey(event): continue
    for c in on[event]:
      if c["match"].getInt == number:
        if c.hasKey("as"): e.ctx.vars[c["as"].getStr] = value
        e.runActions(c["do"])

# ---------------------------------------------------------------------------
# Reactive outputs (recomputed on demand — pure exprs over current state)
# ---------------------------------------------------------------------------

type Led* = object
  color*: string
  label*: string
  blink*: bool

proc led*(e: Engine, ctlId: string): Led =
  let ctl = e.controls.getOrDefault(ctlId, nil)
  if ctl == nil: return Led(color: "000000", label: "", blink: false)
  if ctl.hasKey("color"):
    try: result.color = valStr(e.evalExpr(ctl["color"]))
    except ScriptUnimplemented: result.color = "000000"
  else:
    result.color = "000000"
  if ctl.hasKey("label"):
    try: result.label = valStr(e.evalExpr(ctl["label"]))
    except ScriptUnimplemented: result.label = ""
  else:
    result.label = ""
  # param-edit forces blink on the editing control
  if e.editing == ctlId:
    result.blink = true
  elif ctl.hasKey("blink"):
    try: result.blink = valBool(e.evalExpr(ctl["blink"]))
    except ScriptUnimplemented: result.blink = false
  else:
    result.blink = false

proc advance*(e: Engine, ms: int) =
  ## Move the clock forward, firing due timers in deadline order (ties: the
  ## one started first). A timer's actions may start timers; those fire too
  ## if they fall due within the same advance.
  let target = e.nowMs + ms
  while true:
    var best = ""
    var bestDue = high(int)
    for id, t in e.timers.pairs:
      if t.due <= target and t.due < bestDue:
        best = id; bestDue = t.due
    if best == "": break
    let acts = e.timers[best].actions
    e.timers.del(best)
    e.nowMs = bestDue
    e.clearCtx()
    e.runActions(acts)
  e.nowMs = target

proc stateSnapshot*(e: Engine): string =
  var parts: seq[string] = @[]
  for k, v in e.state.pairs: parts.add k & "=" & valStr(v)
  parts.sort()
  parts.join(", ")

proc takeMidi*(e: Engine): seq[string] =
  ## Return and clear the emitted-MIDI log.
  result = e.midiLog
  e.midiLog = @[]
