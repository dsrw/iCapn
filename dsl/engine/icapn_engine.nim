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
  ValKind* = enum VK_BOOL, VK_INT, VK_STR
  Value* = object
    case kind*: ValKind
    of VK_BOOL: b*: bool
    of VK_INT:  i*: int
    of VK_STR:  s*: string

  ScriptUnimplemented* = object of CatchableError

  EvalCtx = object
    position: Option[int]   ## expression pedal position / input:"position"
    value: Option[int]      ## inbound cc value / input:"value"
    rotate: Option[int]     ## encoder delta / input:"rotate"
    number: Option[int]     ## inbound cc / program / note number / input:"number"
    channel: Option[int]    ## inbound channel / input:"channel"
    vars: Table[string, int] ## `as`-bound inbound values

  Engine* = ref object
    tree*: JsonNode
    bindings: JsonNode
    scenes_node: JsonNode
    on_midi: JsonNode
    state_decl: Table[string, JsonNode]
    state*: Table[string, Value]
    groups: seq[JsonNode]
    controls: OrderedTable[string, JsonNode]
    down: Table[string, bool]
    held: Table[string, bool]
    default_channel: int
    scene_managed: seq[string]  ## union of effects_on across the scenes in no group, first-seen order
    param_edit_enabled: bool
    param_edit_enter: string
    # param-edit live state
    editing*: string           ## control id currently in param-edit, or ""
    edit_param_idx*: int
    param_vals: Table[string, int]  ## key "ctlId/paramId" -> current value
    ctx: EvalCtx
    midi_log*: seq[string]      ## emitted MIDI, as compact strings
    now_ms*: int                ## the engine clock (advanced by `advance`)
    timers: OrderedTable[string, tuple[due: int, actions: JsonNode]]
    timer_decl: Table[string, JsonNode]  ## declared timers' steps (`timers`)
    lights: Table[int, string]   ## switch number -> color a step set ("RRGGBB[/NN]")
    # The pedal itself ({"pedal": ...}): on power, its battery, its brightness.
    power*: bool
    battery*: int                ## 0..100 (100 without a battery)
    has_battery*: bool
    brightness*: int             ## what it shows now, 0..100
    tuner*: bool                 ## its tuner's up (TUNER.md)
    tempo*: int                  ## the rig's tempo, BPM (40..300)
    following*: bool             ## a MIDI clock comes in: it has the tempo (steps and taps don't)
    taps: seq[int]               ## the times of the taps since the count started (ms)
    depth: int                   ## nested steps running now (`nested`)
    chained: int                 ## nested steps run in this event
    cut*: int                    ## nested steps skipped (too deep, or too many: a loop)
    warnings*: seq[string]

# ---------------------------------------------------------------------------
# Value helpers
# ---------------------------------------------------------------------------

proc vb(x: bool): Value = Value(kind: VK_BOOL, b: x)
proc vi(x: int): Value = Value(kind: VK_INT, i: x)
proc vs(x: string): Value = Value(kind: VK_STR, s: x)

proc val_str*(v: Value): string =
  case v.kind
  of VK_BOOL: (if v.b: "true" else: "false")
  of VK_INT:  $v.i
  of VK_STR:  v.s

proc val_int(v: Value): int =
  case v.kind
  of VK_BOOL: (if v.b: 1 else: 0)
  of VK_INT:  v.i
  of VK_STR:
    try: parse_int(v.s) except CatchableError: 0

proc val_bool(v: Value): bool =
  case v.kind
  of VK_BOOL: v.b
  of VK_INT:  v.i != 0
  of VK_STR:  v.s notin ["", "false", "0", "off"]

proc val_eq(a, b: Value): bool =
  if a.kind == b.kind:
    case a.kind
    of VK_BOOL: a.b == b.b
    of VK_INT:  a.i == b.i
    of VK_STR:  a.s == b.s
  else:
    val_str(a) == val_str(b)

# ---------------------------------------------------------------------------
# Loading
# ---------------------------------------------------------------------------

proc coerce_to_decl(decl: JsonNode, v: Value): Value =
  ## Coerce a value to a state declaration's type.
  case decl["type"].get_str
  of "bool": vb(val_bool(v))
  of "int":
    var x = val_int(v)
    if decl.has_key("min"): x = max(x, decl["min"].get_int)
    if decl.has_key("max"): x = min(x, decl["max"].get_int)
    vi(x)
  of "enum":
    # an enum only takes one of its values; anything else is ignored
    let s = val_str(v)
    for x in decl{"values"}:
      if x.get_str == s: return vs(s)
    Value(kind: VK_STR, s: "\0invalid")
  else: v

proc json_to_value(decl: JsonNode, j: JsonNode): Value =
  case decl["type"].get_str
  of "bool": vb(if j.kind == JBool: j.get_bool else: false)
  of "int":  vi(if j.kind == JInt: j.get_int else: 0)
  of "enum": vs(if j.kind == JString: j.get_str else: "")
  else: vs($j)

proc new_engine*(tree: JsonNode): Engine =
  result = Engine()
  result.tree = tree
  result.power = true
  result.battery = 100
  result.brightness = 100
  result.tempo = 120
  result.bindings = tree{"bindings"}
  if result.bindings == nil: result.bindings = new_j_object()
  result.scenes_node = tree{"scenes"}
  if result.scenes_node == nil: result.scenes_node = new_j_object()
  result.on_midi = tree{"on_midi"}
  result.default_channel = tree{"device", "default_channel"}.get_int(1)

  result.state_decl = init_table[string, JsonNode]()
  result.state = init_table[string, Value]()
  if tree.has_key("state"):
    for d in tree["state"]:
      let id = d["id"].get_str
      result.state_decl[id] = d
      if d.has_key("default"):
        result.state[id] = json_to_value(d, d["default"])
      else:
        result.state[id] =
          case d["type"].get_str
          of "bool": vb(false)
          of "int":  vi(d{"min"}.get_int(0))
          of "enum": vs(if d.has_key("values") and d["values"].len > 0: d["values"][0].get_str else: "")
          else: vs("")

  result.groups = @[]
  if tree.has_key("groups"):
    for g in tree["groups"]: result.groups.add g

  result.controls = init_ordered_table[string, JsonNode]()
  for c in tree["controls"]:
    result.controls[c["id"].get_str] = c

  # scene-managed set: union of effects_on across the scenes in no group,
  # first-seen order. A scene in a group manages what the group contains.
  result.scene_managed = @[]
  for _, sc in result.scenes_node.pairs:
    if sc.has_key("effects_on") and not sc.has_key("group"):
      for e in sc["effects_on"]:
        let id = e.get_str
        if id notin result.scene_managed: result.scene_managed.add id

  result.param_edit_enabled = tree{"param_edit", "enabled"}.get_bool(true)
  result.param_edit_enter = tree{"param_edit", "enter"}.get_str("hold")
  result.editing = ""
  result.edit_param_idx = 0
  result.param_vals = init_table[string, int]()
  result.down = init_table[string, bool]()
  result.held = init_table[string, bool]()
  result.midi_log = @[]
  result.warnings = @[]
  result.timers = init_ordered_table[string, tuple[due: int, actions: JsonNode]]()
  for t in tree{"timers"}.get_elems: result.timer_decl[t["id"].get_str] = t{"do"}

proc load_engine_from_file*(path: string): Engine =
  new_engine(parse_file(path))

# ---------------------------------------------------------------------------
# MIDI emission
# ---------------------------------------------------------------------------

proc chan_of(e: Engine, m: JsonNode): int =
  let c = m{"channel"}
  if c == nil or c.kind == JNull: e.default_channel else: c.get_int

proc emit_cc(e: Engine, chan, cc, value: int) =
  e.midi_log.add "cc ch" & $chan & " cc" & $cc & " " & $value

proc emit_pc(e: Engine, chan, program: int, bank: JsonNode = nil) =
  var s = "pc ch" & $chan & " prog" & $program
  if bank != nil and bank.kind == JObject:
    s.add " bank" & $bank{"msb"}.get_int(0) & "/" & $bank{"lsb"}.get_int(0)
  e.midi_log.add s

proc emit_note(e: Engine, chan, note, vel: int) =
  e.midi_log.add "note ch" & $chan & " n" & $note & " " & $vel

# forward decls
proc eval_expr(e: Engine, n: JsonNode): Value
proc run_actions(e: Engine, actions: JsonNode)

proc resolve_value_expr(e: Engine, v: JsonNode): int =
  if v == nil: return 0
  case v.kind
  of JInt: v.get_int
  of JString:
    case v.get_str
    of "on": 127
    of "off": 0
    else: val_int(vs(v.get_str))
  else: val_int(eval_expr(e, v))

proc send_midi(e: Engine, m: JsonNode) =
  case m["type"].get_str
  of "cc":
    e.emit_cc(e.chan_of(m), m["cc"].get_int, e.resolve_value_expr(m{"value"}))
  of "pc":
    e.emit_pc(e.chan_of(m), m["program"].get_int, m{"bank"})
  of "note":
    e.emit_note(e.chan_of(m), m["note"].get_int, e.resolve_value_expr(m{"velocity"}))
  else: discard

# ---------------------------------------------------------------------------
# Expression evaluation (pure)
# ---------------------------------------------------------------------------

proc get_state(e: Engine, id: string): Value =
  if id in e.state: e.state[id]
  else: vs("")

proc group_by_id(e: Engine, id: string): JsonNode =
  for g in e.groups:
    if g["id"].get_str == id: return g
  nil

proc eval_expr(e: Engine, n: JsonNode): Value =
  case n.kind
  of JBool:   return vb(n.get_bool)
  of JInt:    return vi(n.get_int)
  of JFloat:  return vi(n.get_int)
  of JString: return vs(n.get_str)
  of JNull:   return vs("")
  of JObject: discard
  else: return vs("")

  if n.has_key("get"):
    return e.get_state(n["get"].get_str)
  if n.has_key("ctl") and n.has_key("prop"):
    let id = n["ctl"].get_str
    case n["prop"].get_str
    of "down", "pressed": return vb(e.down.get_or_default(id, false))
    of "held": return vb(e.held.get_or_default(id, false))
    else: return vb(false)
  if n.has_key("timer") and n.has_key("prop"):
    return vb(n["timer"].get_str in e.timers)
  if n.has_key("group") and n.has_key("prop"):
    let g = e.group_by_id(n["group"].get_str)
    if g != nil: return e.get_state(g["state"].get_str)
    return vs("")
  if n.has_key("input"):
    case n["input"].get_str
    of "position": return vi(e.ctx.position.get(0))
    of "value":    return vi(e.ctx.value.get(0))
    of "rotate":   return vi(e.ctx.rotate.get(0))
    of "number":   return vi(e.ctx.number.get(0))
    of "channel":  return vi(e.ctx.channel.get(0))
    else: return vi(0)
  if n.has_key("pedal"):
    case n["pedal"].get_str
    of "power": return vb(e.power)
    of "battery": return vi(e.battery)
    of "has_battery": return vb(e.has_battery)
    of "brightness": return vi(e.brightness)
    of "tuner": return vb(e.tuner)
    of "tempo": return vi(e.tempo)
    else: return vi(0)
  if n.has_key("eq"): return vb(val_eq(e.eval_expr(n["eq"][0]), e.eval_expr(n["eq"][1])))
  if n.has_key("ne"): return vb(not val_eq(e.eval_expr(n["ne"][0]), e.eval_expr(n["ne"][1])))
  if n.has_key("lt"): return vb(val_int(e.eval_expr(n["lt"][0])) <  val_int(e.eval_expr(n["lt"][1])))
  if n.has_key("le"): return vb(val_int(e.eval_expr(n["le"][0])) <= val_int(e.eval_expr(n["le"][1])))
  if n.has_key("gt"): return vb(val_int(e.eval_expr(n["gt"][0])) >  val_int(e.eval_expr(n["gt"][1])))
  if n.has_key("ge"): return vb(val_int(e.eval_expr(n["ge"][0])) >= val_int(e.eval_expr(n["ge"][1])))
  if n.has_key("and"):
    for x in n["and"]:
      if not val_bool(e.eval_expr(x)): return vb(false)
    return vb(true)
  if n.has_key("or"):
    for x in n["or"]:
      if val_bool(e.eval_expr(x)): return vb(true)
    return vb(false)
  if n.has_key("not"): return vb(not val_bool(e.eval_expr(n["not"])))
  if n.has_key("add"): return vi(val_int(e.eval_expr(n["add"][0])) + val_int(e.eval_expr(n["add"][1])))
  if n.has_key("sub"): return vi(val_int(e.eval_expr(n["sub"][0])) - val_int(e.eval_expr(n["sub"][1])))
  if n.has_key("scale"):
    # [x, lo, hi]: x (0..127) over [lo, hi], rounded half away from zero
    let x = max(0, min(127, val_int(e.eval_expr(n["scale"][0]))))
    let lo = val_int(e.eval_expr(n["scale"][1]))
    let hi = val_int(e.eval_expr(n["scale"][2]))
    let r = (hi - lo) * x
    return vi(lo + (if r >= 0: (r + 63) div 127 else: -((-r + 63) div 127)))
  if n.has_key("lerp"):
    # [a, b, n, d]: n of d of the way from a to b, rounded half away from zero (b when d <= 0)
    let a = val_int(e.eval_expr(n["lerp"][0]))
    let b = val_int(e.eval_expr(n["lerp"][1]))
    let k = val_int(e.eval_expr(n["lerp"][2]))
    let d = val_int(e.eval_expr(n["lerp"][3]))
    if d <= 0: return vi(b)
    let x = (b - a) * k
    return vi(a + (if x >= 0: (x + d div 2) div d else: -((-x + d div 2) div d)))
  if n.has_key("mod"):
    let a = val_int(e.eval_expr(n["mod"][0]))
    let b = val_int(e.eval_expr(n["mod"][1]))
    return vi(if b <= 0: a else: ((a mod b) + b) mod b)
  if n.has_key("pick") and n.has_key("from"):
    # color i of the list, counting from 0, wrapping round
    let xs = n["from"]
    let i = val_int(e.eval_expr(n["pick"]))
    return vs(xs[((i mod xs.len) + xs.len) mod xs.len].get_str)
  if n.has_key("concat"):
    var s = ""
    for x in n["concat"]: s.add val_str(e.eval_expr(x))
    return vs(s)
  if n.has_key("cond"):
    for arm in n["cond"]:
      if val_bool(e.eval_expr(arm["when"])): return e.eval_expr(arm["then"])
    if n.has_key("else"): return e.eval_expr(n["else"])
    return vs("")
  if n.has_key("match"):
    let key = val_str(e.eval_expr(n["match"]))
    let cases = n["cases"]
    if cases.has_key(key): return e.eval_expr(cases[key])
    if n.has_key("else"): return e.eval_expr(n["else"])
    return vs("")
  if n.has_key("script"):
    raise new_exception(ScriptUnimplemented, "script-expr escape hatch is unimplemented (off required path)")
  return vs("")

# ---------------------------------------------------------------------------
# Effects / groups / scenes
# ---------------------------------------------------------------------------

proc set_state(e: Engine, id: string, v: Value) =
  if id in e.state_decl:
    let c = coerce_to_decl(e.state_decl[id], v)
    if c.kind == VK_STR and c.s == "\0invalid":
      e.warnings.add "set: '" & val_str(v) & "' isn't a value of " & id
      return
    e.state[id] = c
  else:
    e.state[id] = v

const
  MAX_NESTING = 8    ## as the pedal's runtime (`rules/program`): steps that steps run
  MAX_CHAINED = 256  ## nest this deep at most, and run this many times in one event

proc nested(e: Engine, acts: JsonNode) =
  ## Steps that steps run (an option's chosen steps, a toggle's own on / off
  ## steps): a chain past MAX_NESTING deep, or past MAX_CHAINED in one event,
  ## stops there.
  if acts == nil or acts.len == 0: return
  if e.depth >= MAX_NESTING or e.chained >= MAX_CHAINED:
    inc e.cut
    return
  inc e.depth
  inc e.chained
  e.run_actions(acts)
  dec e.depth

proc choose(e: Engine, id: string, v: Value) =
  ## An enum state to a value, then that value's chosen steps, even if it was
  ## already so. A value it doesn't have is ignored, steps and all.
  let d = e.state_decl.get_or_default(id, nil)
  if d == nil: return
  let c = coerce_to_decl(d, v)
  if c.kind == VK_STR and c.s == "\0invalid":
    e.warnings.add "choose: '" & val_str(v) & "' isn't a value of " & id
    return
  e.state[id] = c
  e.nested(d{"chosen"}{c.s})

proc send_effect(e: Engine, eff_id: string, on: bool) =
  ## Send a binding's bypass on/off, mirror its `state` if present, then its
  ## own messages (`send_on` / `send_off`), however it was turned.
  if not e.bindings.has_key(eff_id):
    e.warnings.add "effect: unknown binding '" & eff_id & "'"
    return
  let b = e.bindings[eff_id]
  let on_val = b{"on_value"}.get_int(127)
  let off_val = b{"off_value"}.get_int(0)
  if b.has_key("bypass"):
    let m = b["bypass"]
    case m["type"].get_str
    of "cc":   e.emit_cc(e.chan_of(m), m["cc"].get_int, (if on: on_val else: off_val))
    of "pc":   e.emit_pc(e.chan_of(m), m["program"].get_int, m{"bank"})
    of "note": e.emit_note(e.chan_of(m), m["note"].get_int, (if on: on_val else: off_val))
    else: discard
  if b.has_key("state"):
    e.set_state(b["state"].get_str, vb(on))
  e.nested(b{if on: "send_on" else: "send_off"})

proc apply_scene(e: Engine, scene_name: string, touch_amp: bool)

proc select_group(e: Engine, g: JsonNode, value: string) =
  ## Set a radio group's state and (if it has `members`) send each member's
  ## bypass: selected = on, the rest = off. In a scenes group the value is a
  ## scene, which is applied.
  if g{"kind"}.get_str == "scenes":
    e.apply_scene(value, true)
    return
  e.set_state(g["state"].get_str, vs(value))
  if g.has_key("members"):
    for mem_val, eff_j in g["members"].pairs:
      e.send_effect(eff_j.get_str, mem_val == value)

proc contained_effects(e: Engine, g: JsonNode): seq[string] =
  ## The effects a scenes group turns on and off: the ones it contains, and the
  ## members of the plain groups it contains (one-at-a-time groups are picked).
  if g.has_key("contains"):
    for x in g["contains"]:
      let id = x.get_str
      let inner = e.group_by_id(id)
      if inner == nil: result.add id
      elif inner{"kind"}.get_str("radio") == "set" and inner.has_key("members"):
        for _, m in inner["members"].pairs: result.add m.get_str

proc apply_amp(e: Engine, amp_val: string) =
  ## Apply a scene's amp: find the radio group that owns this enum value.
  for g in e.groups:
    if g["kind"].get_str == "radio":
      if g.has_key("members") and g["members"].has_key(amp_val):
        e.select_group(g, amp_val); return
      let st = e.state_decl.get_or_default(g["state"].get_str, nil)
      if st != nil and st.has_key("values"):
        for v in st["values"]:
          if v.get_str == amp_val: e.select_group(g, amp_val); return
  e.warnings.add "apply_scene: no radio group owns amp '" & amp_val & "'"

proc apply_scene(e: Engine, scene_name: string, touch_amp: bool) =
  if not e.scenes_node.has_key(scene_name):
    e.warnings.add "apply_scene: unknown scene '" & scene_name & "'"; return
  let sc = e.scenes_node[scene_name]
  var on_set: seq[string] = @[]
  if sc.has_key("effects_on"):
    for x in sc["effects_on"]: on_set.add x.get_str
  # Scene-managed set: listed effects ON, every other scene-managed effect OFF.
  # A scene in a group manages what the group contains, and is its choice.
  let g = if sc.has_key("group"): e.group_by_id(sc["group"].get_str) else: nil
  for eff in (if g != nil: e.contained_effects(g) else: e.scene_managed):
    e.send_effect(eff, eff in on_set)
  if g != nil and g.has_key("state"): e.set_state(g["state"].get_str, vs(scene_name))
  if touch_amp and sc.has_key("amp"):
    e.apply_amp(sc["amp"].get_str)
  if touch_amp and sc.has_key("picks"):
    for gid, v in sc["picks"].pairs:
      for g in e.groups:
        if g{"id"}.get_str == gid and g{"kind"}.get_str("radio") == "radio" and g.has_key("state"):
          e.select_group(g, v.get_str)

proc clear_scene(e: Engine, scene_name: string) =
  if not e.scenes_node.has_key(scene_name):
    e.warnings.add "clear_scene: unknown scene '" & scene_name & "'"; return
  let sc = e.scenes_node[scene_name]
  if sc.has_key("effects_on"):
    for x in sc["effects_on"]: e.send_effect(x.get_str, false)
  # amp deliberately untouched.

# ---------------------------------------------------------------------------
# Actions
# ---------------------------------------------------------------------------

proc cycle_enum(e: Engine, id: string) =
  let d = e.state_decl.get_or_default(id, nil)
  if d == nil or not d.has_key("values"): return
  let vals = d["values"]
  let cur = val_str(e.get_state(id))
  var idx = 0
  for k in 0 ..< vals.len:
    if vals[k].get_str == cur: idx = k; break
  e.set_state(id, vs(vals[(idx + 1) mod vals.len].get_str))

proc match_key(v: Value): string = val_str(v)

proc at_level(color: string, level: int): string =
  ## A color ("RRGGBB" or "RRGGBB/NN") at a brightness, as the program writes it.
  var rgb = color.to_upper_ascii
  if rgb.starts_with("#"): rgb = rgb[1 .. ^1]
  let slash = rgb.find('/')
  if slash >= 0: rgb = rgb[0 ..< slash]
  if level <= 0 or rgb == "000000": return "000000"
  if level >= 100: rgb else: rgb & "/" & $level

proc run_action(e: Engine, a: JsonNode) =
  case a["op"].get_str
  of "set":
    e.set_state(a["target"].get_str, e.eval_expr(a["value"]))
  of "toggle":
    let id = a["target"].get_str
    e.set_state(id, vb(not val_bool(e.get_state(id))))
  of "cycle":
    let id = a["target"].get_str
    e.cycle_enum(id)
    # Stepping through a scenes group's choice applies the scene.
    for g in e.groups:
      if g{"kind"}.get_str == "scenes" and g{"state"}.get_str == id:
        e.apply_scene(val_str(e.get_state(id)), true)
  of "choose":
    let id = a["target"].get_str
    if a.has_key("by"):
      let d = e.state_decl.get_or_default(id, nil)
      if d == nil or d{"values"}.len == 0: return
      let vals = d["values"]
      let cur = val_str(e.get_state(id))
      var idx = 0
      for k in 0 ..< vals.len:
        if vals[k].get_str == cur: idx = k; break
      let n = vals.len
      e.choose(id, vs(vals[(((idx + a["by"].get_int) mod n) + n) mod n].get_str))
    else:
      e.choose(id, e.eval_expr(a["value"]))
  of "select":
    let g = e.group_by_id(a["group"].get_str)
    if g != nil: e.select_group(g, val_str(e.eval_expr(a["value"])))
  of "send":
    e.send_midi(a["midi"])
  of "effect":
    e.send_effect(a["ref"].get_str, val_bool(e.eval_expr(a["on"])))
  of "apply_scene":
    e.apply_scene(val_str(e.eval_expr(a["scene"])), a{"touch_amp"}.get_bool(true))
  of "clear_scene":
    e.clear_scene(val_str(e.eval_expr(a["scene"])))
  of "if":
    if val_bool(e.eval_expr(a["cond"])):
      e.run_actions(a["then"])
    elif a.has_key("else"):
      e.run_actions(a["else"])
  of "match":
    let key = match_key(e.eval_expr(a["value"]))
    let cases = a["cases"]
    if cases.has_key(key): e.run_actions(cases[key])
    elif a.has_key("else"): e.run_actions(a["else"])
  of "after":
    let id = a["timer"].get_str
    e.timers.del(id)                       # restart: re-queue at the end
    # without "do": a declared timer, its own steps
    let acts = if a.has_key("do"): a["do"] else: e.timer_decl.get_or_default(id, new_j_array())
    e.timers[id] = (due: e.now_ms + a["ms"].get_int, actions: acts)
  of "set_light":
    let sw = val_int(e.eval_expr(a["switch"]))
    let col = val_str(e.eval_expr(a["color"]))
    let shown = if a.has_key("level"): at_level(col, val_int(e.eval_expr(a["level"])))
                else: col.to_upper_ascii
    if sw >= 1 and sw <= 32: e.lights[sw] = shown
  of "set_brightness":
    e.brightness = max(0, min(100, val_int(e.eval_expr(a["value"]))))
  of "set_tempo":
    let v = max(40, min(300, val_int(e.eval_expr(a["value"]))))
    if not e.following: e.tempo = v
  of "tap_tempo":
    # The time between taps: the last 4 intervals' average (fewer at first); a tap 2 s or
    # more after the last starts the count again. (Taken while a clock comes in too.)
    if e.taps.len > 0 and (e.now_ms - e.taps[^1] >= 2000 or e.now_ms < e.taps[^1]): e.taps.set_len(0)
    if e.taps.len == 0 or e.now_ms != e.taps[^1]:
      e.taps.add e.now_ms
      if e.taps.len > 5: e.taps.delete(0)
      if e.taps.len >= 2 and not e.following:
        let n = e.taps.len - 1
        let total = e.taps[^1] - e.taps[0]
        e.tempo = max(40, min(300, (120_000 * n + total) div (2 * total)))   # (rounded)
  of "transport":
    e.midi_log.add a["message"].get_str
  of "set_tuner":
    let on = val_bool(e.eval_expr(a["value"]))
    if on != e.tuner:                    # opened or closed: the tree's `tuner_changed`, once
      e.tuner = on
      e.nested(e.tree{"tuner_changed"})
  of "clear_lights":
    let sw = if a.has_key("switch"): val_int(e.eval_expr(a["switch"])) else: 0
    if sw == 0: e.lights.clear()
    else: e.lights.del(sw)
  of "cancel":
    e.timers.del(a["timer"].get_str)
  of "script":
    raise new_exception(ScriptUnimplemented, "script action escape hatch is unimplemented (off required path)")
  else:
    e.warnings.add "unknown op '" & a["op"].get_str & "'"

proc run_actions(e: Engine, actions: JsonNode) =
  if actions == nil: return
  for a in actions: e.run_action(a)

# ---------------------------------------------------------------------------
# Param-edit
# ---------------------------------------------------------------------------

proc params_of(e: Engine, ctl: JsonNode): JsonNode =
  if ctl.has_key("params"): ctl["params"] else: new_j_array()

proc param_val(e: Engine, ctl_id: string, p: JsonNode): int =
  let key = ctl_id & "/" & p["id"].get_str
  if key notin e.param_vals:
    e.param_vals[key] = p{"default"}.get_int(64)
  e.param_vals[key]

proc enter_param_edit(e: Engine, ctl_id: string) =
  e.editing = ctl_id
  e.edit_param_idx = 0

proc exit_param_edit(e: Engine) =
  e.editing = ""
  e.edit_param_idx = 0

# ---------------------------------------------------------------------------
# Event dispatch
# ---------------------------------------------------------------------------

proc clear_ctx(e: Engine) =
  ## (Every event starts here: its own count of nested steps too.)
  e.ctx = EvalCtx(vars: init_table[string, int]())
  e.chained = 0

proc touched*(e: Engine) =
  ## Something was touched: the tree's `touched` steps, before what the
  ## touch itself does.
  if e.tree{"touched"} == nil: return
  e.clear_ctx()
  e.run_actions(e.tree["touched"])

proc power_changed*(e: Engine, power: bool) =
  ## Onto power (USB) or off it: the tree's `power_changed` steps, if it changed.
  if power == e.power: return
  e.power = power
  if e.tree{"power_changed"} == nil: return
  e.clear_ctx()
  e.run_actions(e.tree["power_changed"])

proc tuner_changed*(e: Engine, open: bool) =
  ## The tuner opened or closed another way than a step (the encoder, the menus,
  ## an editor): the tree's `tuner_changed` steps, if it changed.
  if open == e.tuner: return
  e.tuner = open
  if e.tree{"tuner_changed"} == nil: return
  e.clear_ctx()
  e.run_actions(e.tree["tuner_changed"])

proc follow_tempo*(e: Engine, following: bool, bpm = 0) =
  ## A MIDI clock comes in (`following`, at `bpm` once known): it has the tempo. When
  ## it stops, the last tempo stays.
  e.following = following
  if following and bpm > 0: e.tempo = max(40, min(300, bpm))

proc power_on*(e: Engine) =
  ## The tree's `start` steps, once when the pedal starts.
  e.clear_ctx()
  e.run_actions(e.tree{"start"})

proc switch_event*(e: Engine, id: string, kind: string) =
  ## kind in {press, release, hold, doubletap}
  if kind in ["press", "doubletap"] and id in e.controls: e.touched()
  e.clear_ctx()
  let ctl = e.controls.get_or_default(id, nil)
  if ctl == nil: return
  let on = ctl{"on"}
  case kind
  of "press":
    e.down[id] = true
    if e.editing == id:        # pressing the editing switch exits param-edit
      e.exit_param_edit(); return
    if on != nil and on.has_key("press"): e.run_actions(on["press"])
  of "release":
    # `held` still reads true inside the release handler, so it can tell a
    # hold's release from a tap's; it clears afterwards.
    e.down[id] = false
    if on != nil and on.has_key("release"): e.run_actions(on["release"])
    e.held[id] = false
  of "hold":
    let has_params = ctl.has_key("params") and ctl["params"].len > 0
    if has_params and e.param_edit_enabled and e.param_edit_enter == "hold":
      e.enter_param_edit(id)
    else:
      e.held[id] = true
      if on != nil and on.has_key("hold"): e.run_actions(on["hold"])
  of "doubletap":
    if on != nil and on.has_key("doubletap"): e.run_actions(on["doubletap"])
  else: discard

proc encoder_event*(e: Engine, id: string, kind: string, delta: int = 0) =
  ## kind in {rotate, click, hold, release}. In param-edit the encoder is runtime-owned.
  if kind in ["rotate", "click"]: e.touched()
  e.clear_ctx()
  if e.editing != "":
    let ctl = e.controls[e.editing]
    let ps = e.params_of(ctl)
    if ps.len == 0: return
    case kind
    of "rotate":
      let p = ps[e.edit_param_idx mod ps.len]
      let lo = p{"min"}.get_int(0)
      let hi = p{"max"}.get_int(127)
      let step = p{"step"}.get_int(1)
      var v = e.param_val(e.editing, p) + delta * step
      if v < lo: v = lo
      if v > hi: v = hi
      e.param_vals[e.editing & "/" & p["id"].get_str] = v
      # param midi node carries no value; emit the current param value explicitly
      let m = p["midi"]
      e.emit_cc(e.chan_of(m), m["cc"].get_int, v)
    of "click":
      e.edit_param_idx = (e.edit_param_idx + 1) mod ps.len
    else: discard
    return
  # not editing: run the encoder's own handlers
  let ctl = e.controls.get_or_default(id, nil)
  if ctl == nil: return
  e.ctx.rotate = some(delta)
  let on = ctl{"on"}
  if on == nil: return
  case kind
  of "rotate":
    if on.has_key("rotate"): e.run_actions(on["rotate"])
  of "click":
    if on.has_key("click"): e.run_actions(on["click"])
  of "release":
    # the push let go: on the pedal, right after its click (holding is setup)
    if on.has_key("release"): e.run_actions(on["release"])
  of "hold":
    if on.has_key("hold"): e.run_actions(on["hold"])
  else: discard

proc expression_event*(e: Engine, id: string, kind: string, position: int = -1) =
  ## kind in {change, press, release}
  if kind in ["change", "press"] and id in e.controls: e.touched()
  e.clear_ctx()
  if position >= 0: e.ctx.position = some(position)
  let ctl = e.controls.get_or_default(id, nil)
  if ctl == nil: return
  let on = ctl{"on"}
  if on == nil: return
  if on.has_key(kind): e.run_actions(on[kind])

proc inbound_event*(e: Engine, event: string, channel: int, number: int, value: int = 0) =
  ## event in {cc, pc, note}. `number` = cc#/program/note. `value` = cc value / velocity.
  e.clear_ctx()
  e.ctx.value = some(value)
  e.ctx.number = some(number)
  e.ctx.channel = some(channel)
  # global on_midi handlers
  if e.on_midi != nil:
    for h in e.on_midi:
      if h["event"].get_str != event: continue
      if h.has_key("channel") and h["channel"].get_int != channel: continue
      if h.has_key("cases"):
        for c in h["cases"]:
          if not c.has_key("match") or c["match"].get_int == number:   # no match: any number
            if c.has_key("as"): e.ctx.vars[c["as"].get_str] = value
            e.run_actions(c["do"])
  # control-level inbound handlers
  for _, ctl in e.controls.pairs:
    let on = ctl{"on"}
    if on == nil or not on.has_key(event): continue
    for c in on[event]:
      if not c.has_key("match") or c["match"].get_int == number:
        if c.has_key("as"): e.ctx.vars[c["as"].get_str] = value
        e.run_actions(c["do"])

# ---------------------------------------------------------------------------
# Reactive outputs (recomputed on demand — pure exprs over current state)
# ---------------------------------------------------------------------------

type Led* = object
  color*: string
  label*: string
  blink*: bool
  tempo*: bool     ## flashing with the tempo (`"blink": "tempo"`)

proc led*(e: Engine, ctl_id: string): Led =
  let ctl = e.controls.get_or_default(ctl_id, nil)
  if ctl == nil: return Led(color: "000000", label: "", blink: false)
  # a color a step set on its switch shows above its own, not blinking
  let lit = if ctl{"kind"}.get_str == "switch": e.lights.get_or_default(ctl{"index"}.get_int(0), "") else: ""
  if lit != "": result.color = lit
  elif ctl.has_key("color"):
    try: result.color = val_str(e.eval_expr(ctl["color"]))
    except ScriptUnimplemented: result.color = "000000"
  else:
    result.color = "000000"
  if ctl.has_key("label"):
    try: result.label = val_str(e.eval_expr(ctl["label"]))
    except ScriptUnimplemented: result.label = ""
  else:
    result.label = ""
  # param-edit forces blink on the editing control
  if e.editing == ctl_id:
    result.blink = true
  elif lit != "":
    result.blink = false
  elif ctl.has_key("blink"):
    try:
      let v = e.eval_expr(ctl["blink"])
      if v.kind == VK_STR and v.s == "tempo": result.tempo = true
      else: result.blink = val_bool(v)
    except ScriptUnimplemented: result.blink = false
  else:
    result.blink = false

proc advance*(e: Engine, ms: int) =
  ## Move the clock forward, firing due timers in deadline order (ties: the
  ## one started first). A timer's actions may start timers; those fire too
  ## if they fall due within the same advance.
  let target = e.now_ms + ms
  while true:
    var best = ""
    var best_due = high(int)
    for id, t in e.timers.pairs:
      if t.due <= target and t.due < best_due:
        best = id; best_due = t.due
    if best == "": break
    let acts = e.timers[best].actions
    e.timers.del(best)
    e.now_ms = best_due
    e.clear_ctx()
    e.run_actions(acts)
  e.now_ms = target

proc state_snapshot*(e: Engine): string =
  var parts: seq[string] = @[]
  for k, v in e.state.pairs: parts.add k & "=" & val_str(v)
  parts.sort()
  parts.join(", ")

proc take_midi*(e: Engine): seq[string] =
  ## Return and clear the emitted-MIDI log.
  result = e.midi_log
  e.midi_log = @[]
