## DSL tree (JSON, `dsl/schema.json`) -> compiled rules program
## (`rules/program`). Host and browser only (it uses std/json); the pedal only
## ever sees the bytes.
##
## Every expression gets a static type, so the program only carries ints:
## a string literal becomes an enum index where it's compared with or assigned
## to an enum, a color where a color is expected ("00FF00"), a scene index
## where a scene is expected, and 127/0 for "on"/"off" in a MIDI value. A tree
## the reference engine would only get right by comparing text (an enum
## against a different enum, say) is a compile error instead.

import std/[json, tables, strutils, sequtils]
import ./program
from ../models/palette import pack_look

export program

type
  CompileError* = object of CatchableError

  TypeKind = enum T_ANY, T_BOOL, T_INT, T_ENUM, T_COLOR, T_STR, T_SCENE
  Ty = object
    kind: TypeKind
    state: int     ## T_ENUM: the state whose values these are

  Symbols* = object
    ## Names for the host side (tests, the web UI); not in the program.
    states*: seq[string]
    state_types*: seq[StateType]
    enum_values*: seq[seq[string]]
    controls*: seq[string]
    bindings*: seq[string]
    timers*: seq[string]

  Track = ref object
    ## Who uses what, for the pedal's prompts: per control, the states its
    ## code reads or sets, the states it sets, the other controls it reads
    ## (bit per control) and the standard switches it reaches (bit per switch).
    ## Steps that steps run (a state's chosen steps, a binding's on / off
    ## code, the tuner's steps) are owners of their own after the controls (`hook_of_state`,
    ## `hook_of_binding`, `hook_of_tuner`), and count for every control that runs them (`runs`).
    owner: int                    ## the control being compiled, -1: none
    reads, writes: seq[seq[int]]
    ctls, uses: seq[int]
    runs: seq[seq[int]]           ## the hook owners each owner's code runs
    nctl, nstates, nbindings: int

  Compiler = object
    tree: JsonNode
    track: Track
    scene_states: seq[int]        ## what applying a scene may set
    channel: int
    state_ix: Table[string, int]
    state_decl: seq[JsonNode]
    binding_ix: Table[string, int]
    group_ix: Table[string, int]
    group_decl: seq[JsonNode]
    scene_ix: Table[string, int]
    timer_ix: Table[string, int]
    control_ix: Table[string, int]
    strings: seq[string]
    string_ix: Table[string, int]
    enum_names: seq[int]          ## per state: first name's string index
    code: seq[int]
    pending: seq[tuple[patch: int, body: JsonNode, owner: int]]   ## timer bodies to emit
    timer_body: Table[string, int]  ## a declared timer's (`timers`) code offset
    restarts: seq[tuple[patch: int, timer: string]]  ## `after`s without `do`: the declared body
    advanced_switches: set[0 .. 255]   ## switch indices (1-based) this tree runs
    bridge: int                   ## bit per standard switch reached (0-based)
    syms: Symbols

proc fail(msg: string) {.noreturn.} =
  raise new_exception(CompileError, msg)

proc ty(k: TypeKind, s = -1): Ty = Ty(kind: k, state: s)

proc intern(c: var Compiler, s: string): int =
  if s in c.string_ix: return c.string_ix[s]
  result = c.strings.len
  c.strings.add s
  c.string_ix[s] = result

proc emit(c: var Compiler, xs: varargs[int]): int {.discardable.} =
  result = c.code.len
  for x in xs: c.code.add x

proc emit_op(c: var Compiler, op: Op, xs: varargs[int]): int {.discardable.} =
  result = c.code.len
  c.code.add ord(op)
  for x in xs: c.code.add x

proc push_int(c: var Compiler, v: int) =
  if v >= -32768 and v <= 32767: c.emit_op(OP_PUSH, v)
  else: c.emit_op(OP_PUSH_WIDE, (v shr 16) and 0xFFFF, v and 0xFFFF)

proc enum_index(c: Compiler, s: int, name: string): int =
  let vals = c.state_decl[s]{"values"}
  if vals != nil:
    for k in 0 ..< vals.len:
      if vals[k].get_str == name: return k
  -1

proc state_ty(c: Compiler, s: int): Ty =
  case c.state_decl[s]["type"].get_str
  of "bool": ty(T_BOOL)
  of "int": ty(T_INT)
  else: ty(T_ENUM, s)

proc state_of(c: Compiler, id: string, where: string): int =
  if id notin c.state_ix: fail(where & ": unknown state '" & id & "'")
  result = c.state_ix[id]
  let t = c.track
  if t.owner >= 0 and result notin t.reads[t.owner]: t.reads[t.owner].add result

proc wrote(c: Compiler, s: int) =
  ## The control being compiled sets state s (-1: nothing).
  let t = c.track
  if s >= 0 and t.owner >= 0:
    if s notin t.writes[t.owner]: t.writes[t.owner].add s
    if s notin t.reads[t.owner]: t.reads[t.owner].add s

proc hook_of_state(t: Track, s: int): int = t.nctl + s
proc hook_of_binding(t: Track, b: int): int = t.nctl + t.nstates + b
proc hook_of_tuner(t: Track): int = t.nctl + t.nstates + t.nbindings   ## (`tuner_changed`)

proc runs_hook(c: Compiler, h: int) =
  ## The code being compiled runs hook owner h's steps.
  let t = c.track
  if t.owner >= 0 and h notin t.runs[t.owner]: t.runs[t.owner].add h

proc binding_state(c: Compiler, b: int): int =
  let id = c.syms.bindings[b]
  let st = c.tree["bindings"][id]{"state"}
  if st == nil: -1 else: c.state_ix.get_or_default(st.get_str, -1)

proc parse_color(s: string, where: string): int =
  ## "RRGGBB" (full brightness) or "RRGGBB/NN" (at NN%): `palette.pack_look`.
  var h = s
  if h.starts_with("#"): h = h[1 .. ^1]
  var level = 100
  let slash = h.find('/')
  if slash >= 0:
    try: level = parse_int(h[slash + 1 .. ^1])
    except ValueError: fail(where & ": color '" & s & "' has no brightness after /")
    if level notin 0 .. 100: fail(where & ": color '" & s & "': brightness is 0..100")
    h = h[0 ..< slash]
  if h.len != 6: fail(where & ": color '" & s & "' isn't RRGGBB")
  let rgb = try: parse_hex_int(h) except ValueError: fail(where & ": color '" & s & "' isn't hex")
  pack_look(rgb, level)

proc bridged(c: var Compiler, n: JsonNode, where: string): int =
  ## A standard switch the program reaches through the bridge: its 0-based
  ## index, after checking it's on the pedal and not one of this tree's own.
  if n == nil or n.kind != JInt: fail(where & ": \"switch\" takes a switch number")
  let k = n.get_int
  if k < 1 or k > MAX_BRIDGED: fail(where & ": footswitch " & $k & " is out of range (1.." & $MAX_BRIDGED & ")")
  if k in c.advanced_switches:
    fail(where & ": footswitch " & $k & " is advanced: use its states instead")
  c.bridge = c.bridge or (1 shl (k - 1))
  if c.track.owner >= 0: c.track.uses[c.track.owner] = c.track.uses[c.track.owner] or (1 shl (k - 1))
  k - 1

# --- static types ----------------------------------------------------------------

proc infer(c: Compiler, n: JsonNode): Ty =
  ## An expression's type without context (string literals are T_STR).
  case n.kind
  of JBool: return ty(T_BOOL)
  of JInt: return ty(T_INT)
  of JString: return ty(T_STR)
  of JObject: discard
  else: return ty(T_ANY)
  if n.has_key("get"):
    if n["get"].get_str in c.state_ix: return c.state_ty(c.state_ix[n["get"].get_str])
    return ty(T_ANY)
  if n.has_key("ctl") or n.has_key("timer"): return ty(T_BOOL)
  if n.has_key("switch"):
    return (if n{"prop"}.get_str("on") == "value": ty(T_INT) else: ty(T_BOOL))
  if n.has_key("group"):
    let g = n["group"].get_str
    if g in c.group_ix:
      let s = c.group_decl[c.group_ix[g]]["state"].get_str
      if s in c.state_ix: return ty(T_ENUM, c.state_ix[s])
    return ty(T_ANY)
  if n.has_key("pedal"):
    return (if n["pedal"].get_str in ["power", "has_battery", "tuner"]: ty(T_BOOL) else: ty(T_INT))
  if n.has_key("input") or n.has_key("add") or n.has_key("sub") or n.has_key("scale") or
     n.has_key("mod") or n.has_key("lerp"): return ty(T_INT)
  if n.has_key("pick") and n.has_key("from"): return ty(T_COLOR)
  for k in ["eq", "ne", "lt", "le", "gt", "ge", "and", "or", "not"]:
    if n.has_key(k): return ty(T_BOOL)
  if n.has_key("concat"): return ty(T_STR)
  if n.has_key("cond"):
    for arm in n["cond"]:
      let t = c.infer(arm["then"])
      if t.kind notin {T_ANY, T_STR}: return t
    return ty(T_STR)
  if n.has_key("match"):
    for _, v in n["cases"].pairs:
      let t = c.infer(v)
      if t.kind notin {T_ANY, T_STR}: return t
    return ty(T_STR)
  ty(T_ANY)

proc unify(a, b: Ty): Ty =
  ## The more specific of two types (a literal string takes the other side's).
  if a.kind in {T_ANY, T_STR}: return (if b.kind == T_ANY: a else: b)
  if b.kind in {T_ANY, T_STR}: return a
  a

proc is_literal(n: JsonNode): bool = n.kind in {JBool, JInt, JString}

# --- expressions -------------------------------------------------------------------

proc cexpr(c: var Compiler, n: JsonNode, want: Ty, where: string): Ty

proc literal(c: var Compiler, n: JsonNode, want: Ty, where: string): Ty =
  case n.kind
  of JBool:
    c.push_int(ord(n.get_bool))
    return (if want.kind in {T_ANY, T_STR}: ty(T_BOOL) else: want)
  of JInt:
    c.push_int(n.get_int)
    return (if want.kind in {T_ANY, T_STR}: ty(T_INT) else: want)
  of JString:
    let s = n.get_str
    case want.kind
    of T_ENUM:
      let k = c.enum_index(want.state, s)
      if k < 0:
        fail(where & ": '" & s & "' isn't a value of " & c.syms.states[want.state])
      c.push_int(k)
    of T_COLOR: c.push_int(parse_color(s, where))
    of T_SCENE:
      if s notin c.scene_ix: fail(where & ": unknown scene '" & s & "'")
      c.push_int(c.scene_ix[s])
    of T_BOOL:
      case s
      of "true", "on": c.push_int(1)
      of "false", "off": c.push_int(0)
      else: fail(where & ": '" & s & "' isn't a bool")
    of T_INT:
      case s
      of "on": c.push_int(127)
      of "off": c.push_int(0)
      else:
        try: c.push_int(parse_int(s))
        except ValueError: fail(where & ": '" & s & "' isn't a number")
    of T_STR, T_ANY:
      c.push_int(c.intern(s))
      return ty(T_STR)
    return want
  else: fail(where & ": unsupported literal")

proc key_value(c: Compiler, key: string, t: Ty, where: string): int =
  ## A match key as the value it's compared with.
  case t.kind
  of T_ENUM:
    result = c.enum_index(t.state, key)
    if result < 0: fail(where & ": case '" & key & "' isn't a value of " & c.syms.states[t.state])
  of T_BOOL:
    if key == "true": result = 1
    elif key == "false": result = 0
    else: fail(where & ": case '" & key & "' isn't true/false")
  of T_INT:
    try: result = parse_int(key)
    except ValueError: fail(where & ": case '" & key & "' isn't a number")
  else: fail(where & ": can't match on this value")

proc to_text(c: var Compiler, t: Ty) =
  ## Convert the value on top of the stack to text for a label.
  case t.kind
  of T_INT, T_COLOR: c.emit_op(OP_STR_INT)
  of T_BOOL: c.emit_op(OP_STR_BOOL)
  of T_ENUM: c.emit_op(OP_STR_ENUM, t.state)
  else: discard

proc patch(c: var Compiler, at, target: int) = c.code[at] = target

proc cexpr(c: var Compiler, n: JsonNode, want: Ty, where: string): Ty =
  ## Emit code leaving the expression's value on the stack; returns its type.
  if n.is_literal: return c.literal(n, want, where)
  if n.kind != JObject: fail(where & ": bad expression")
  if n.has_key("get"):
    let s = c.state_of(n["get"].get_str, where)
    c.emit_op(OP_GET, s)
    return c.state_ty(s)
  if n.has_key("ctl"):
    let id = n["ctl"].get_str
    if id notin c.control_ix: fail(where & ": unknown control '" & id & "'")
    c.emit_op(if n{"prop"}.get_str == "held": OP_CTL_HELD else: OP_CTL_DOWN, c.control_ix[id])
    if c.track.owner >= 0:
      c.track.ctls[c.track.owner] = c.track.ctls[c.track.owner] or (1 shl c.control_ix[id])
    return ty(T_BOOL)
  if n.has_key("timer"):
    let id = n["timer"].get_str
    if id notin c.timer_ix: fail(where & ": timer '" & id & "' is never started")
    c.emit_op(OP_TIMER, c.timer_ix[id])
    return ty(T_BOOL)
  if n.has_key("switch"):
    let i = c.bridged(n["switch"], where)
    case n{"prop"}.get_str("on")
    of "on":
      c.emit_op(OP_SW_ON, i)
      return ty(T_BOOL)
    of "value":
      c.emit_op(OP_SW_VALUE, i)
      return ty(T_INT)
    else: fail(where & ": a switch's prop is \"on\" or \"value\"")
  if n.has_key("group"):
    let id = n["group"].get_str
    if id notin c.group_ix: fail(where & ": unknown group '" & id & "'")
    let s = c.state_of(c.group_decl[c.group_ix[id]]["state"].get_str, where)
    c.emit_op(OP_GET, s)
    return ty(T_ENUM, s)
  if n.has_key("input"):
    let k = case n["input"].get_str
      of "position": IK_POSITION
      of "value": IK_VALUE
      of "rotate": IK_ROTATE
      of "switch": IK_SWITCH
      of "number": IK_NUMBER
      of "channel": IK_CHANNEL
      else: fail(where & ": unknown input")
    c.emit_op(OP_INPUT, ord(k))
    return ty(T_INT)
  if n.has_key("pedal"):
    # the pedal itself: on power, its battery, whether it has one, its brightness, its
    # tuner, the rig's tempo
    let k = case n["pedal"].get_str
      of "power": PV_POWER
      of "battery": PV_BATTERY
      of "has_battery": PV_HAS_BATTERY
      of "brightness": PV_BRIGHTNESS
      of "tuner": PV_TUNER
      of "tempo": PV_TEMPO
      else: fail(where & ": the pedal's values are power, battery, has_battery, brightness, tuner and tempo")
    c.emit_op(OP_PEDAL, ord(k))
    return (if k in {PV_POWER, PV_HAS_BATTERY, PV_TUNER}: ty(T_BOOL) else: ty(T_INT))
  for (key, op) in [("eq", OP_EQ), ("ne", OP_NE)]:
    if n.has_key(key):
      let a = n[key][0]
      let b = n[key][1]
      let t = unify(c.infer(a), c.infer(b))
      let ta = c.cexpr(a, t, where)
      let tb = c.cexpr(b, t, where)
      if ta.kind == T_ENUM and tb.kind == T_ENUM and ta.state != tb.state and
         c.syms.enum_values[ta.state] != c.syms.enum_values[tb.state]:   # (the same values: one's copy)
        fail(where & ": comparing values of two different enums")
      c.emit_op(op)
      return ty(T_BOOL)
  for (key, op) in [("lt", OP_LT), ("le", OP_LE), ("gt", OP_GT), ("ge", OP_GE),
                    ("add", OP_ADD), ("sub", OP_SUB)]:
    if n.has_key(key):
      discard c.cexpr(n[key][0], ty(T_INT), where)
      discard c.cexpr(n[key][1], ty(T_INT), where)
      c.emit_op(op)
      return (if key in ["add", "sub"]: ty(T_INT) else: ty(T_BOOL))
  if n.has_key("scale"):
    # [x, lo, hi]: x (0..127) over [lo, hi], rounded.
    if n["scale"].kind != JArray or n["scale"].len != 3: fail(where & ": scale takes [x, lo, hi]")
    for x in n["scale"]: discard c.cexpr(x, ty(T_INT), where)
    c.emit_op(OP_SCALE)
    return ty(T_INT)
  if n.has_key("lerp"):
    # [a, b, n, d]: n of d of the way from a to b, rounded (a sweep's value part way).
    if n["lerp"].kind != JArray or n["lerp"].len != 4: fail(where & ": lerp takes [a, b, n, d]")
    for x in n["lerp"]: discard c.cexpr(x, ty(T_INT), where)
    c.emit_op(OP_LERP)
    return ty(T_INT)
  if n.has_key("mod"):
    if n["mod"].kind != JArray or n["mod"].len != 2: fail(where & ": mod takes [a, b]")
    for x in n["mod"]: discard c.cexpr(x, ty(T_INT), where)
    c.emit_op(OP_MOD)
    return ty(T_INT)
  if n.has_key("pick") and n.has_key("from"):
    # {"pick": i, "from": [color, ...]}: color i, counting from 0, wrapping round
    let xs = n["from"]
    if xs.kind != JArray or xs.len == 0: fail(where & ": pick takes a list of colors to pick from")
    discard c.cexpr(n["pick"], ty(T_INT), where)
    c.push_int(xs.len)
    c.emit_op(OP_MOD)
    c.emit_op(OP_MAP_WIDE, xs.len)
    for x in xs:
      if x.kind != JString: fail(where & ": pick's list is colors")
      let v = parse_color(x.get_str, where)
      c.emit((v shr 16) and 0xFFFF, v and 0xFFFF)
    return ty(T_COLOR)
  for (key, op) in [("and", OP_AND), ("or", OP_OR)]:
    if n.has_key(key):
      for x in n[key]: discard c.cexpr(x, ty(T_BOOL), where)
      c.emit_op(op, n[key].len)
      return ty(T_BOOL)
  if n.has_key("not"):
    discard c.cexpr(n["not"], ty(T_BOOL), where)
    c.emit_op(OP_NOT)
    return ty(T_BOOL)
  if n.has_key("concat"):
    for x in n["concat"]:
      let t = c.cexpr(x, ty(T_ANY), where)
      c.to_text(t)
    c.emit_op(OP_CONCAT, n["concat"].len)
    return ty(T_STR)
  if n.has_key("cond"):
    let r = if want.kind != T_ANY: want else: c.infer(n)
    var ends: seq[int]
    for arm in n["cond"]:
      discard c.cexpr(arm["when"], ty(T_BOOL), where)
      let jz = c.emit_op(OP_JZ, 0) + 1
      let t = c.cexpr(arm["then"], r, where)
      if r.kind == T_STR: c.to_text(t)
      ends.add c.emit_op(OP_JMP, 0) + 1
      c.patch(jz, c.code.len)
    if n.has_key("else"):
      let t = c.cexpr(n["else"], r, where)
      if r.kind == T_STR: c.to_text(t)
    else:
      c.push_int(if r.kind == T_STR: c.intern("") else: 0)
    for e in ends: c.patch(e, c.code.len)
    return r
  if n.has_key("match"):
    let r = if want.kind != T_ANY: want else: c.infer(n)
    let tv = c.cexpr(n["match"], ty(T_ANY), where)
    var ends: seq[int]
    for key, v in n["cases"].pairs:
      c.emit_op(OP_DUP)
      c.push_int(c.key_value(key, tv, where))
      c.emit_op(OP_EQ)
      let jz = c.emit_op(OP_JZ, 0) + 1
      c.emit_op(OP_POP)
      let t = c.cexpr(v, r, where)
      if r.kind == T_STR: c.to_text(t)
      ends.add c.emit_op(OP_JMP, 0) + 1
      c.patch(jz, c.code.len)
    c.emit_op(OP_POP)
    if n.has_key("else"):
      let t = c.cexpr(n["else"], r, where)
      if r.kind == T_STR: c.to_text(t)
    else:
      c.push_int(if r.kind == T_STR: c.intern("") else: 0)
    for e in ends: c.patch(e, c.code.len)
    return r
  if n.has_key("script"): fail(where & ": the script escape hatch isn't supported")
  fail(where & ": unknown expression " & $n)

proc into_enum(c: var Compiler, n: JsonNode, s: int, where: string) =
  ## A value for enum state s. Another enum's value is carried over by its
  ## name (a name s doesn't have: -1, which setting ignores).
  let t = c.cexpr(n, ty(T_ENUM, s), where)
  if t.kind == T_ENUM and t.state != s:
    let vals = c.state_decl[t.state]["values"]
    c.emit_op(OP_MAP, vals.len)
    for v in vals: c.emit(c.enum_index(s, v.get_str))

proc value_expr(c: var Compiler, n: JsonNode, where: string) =
  ## A MIDI value/velocity: an int, "on"/"off", or an expression; absent = 0.
  if n == nil: c.push_int(0)
  else: discard c.cexpr(n, ty(T_INT), where)

proc midi_num(m: JsonNode, key: string): int =
  ## A message's CC, program or note number: 0..127 (a program change too: what
  ## the gear's manual calls program 1 is often 0).
  let v = m{key}
  if v == nil or v.kind != JInt: fail("a MIDI message's " & key & " is a number 0..127 (not " & $v & ")")
  result = v.get_int
  if result notin 0 .. 127: fail("a MIDI message's " & key & " is 0..127 (not " & $result & ")")

proc literal_ok(m: JsonNode, key: string) =
  ## A value given as a plain number is 0..127 (an expression's is clamped where it's sent).
  let v = m{key}
  if v != nil and v.kind == JInt and v.get_int notin 0 .. 127:
    fail("a MIDI message's " & key & " is 0..127 (not " & $v.get_int & ")")

proc channel_of(c: Compiler, m: JsonNode): int =
  ## A message's channel word: its channel (without one, the tree's
  ## `device.default_channel`, settled here: the program always says the
  ## channel; the pedal has no default of its own) and its `output`.
  let ch = m{"channel"}
  if ch != nil and ch.kind != JNull and (ch.kind != JInt or ch.get_int notin 1 .. 16):
    fail("a MIDI channel is 1..16 (not " & $ch & ")")
  let channel = if ch == nil or ch.kind == JNull: c.channel else: ch.get_int
  let output = case m{"output"}.get_str("")
    of "usb": OUT_USB
    of "din": OUT_DIN
    else: OUT_BOTH
  channel_word(channel, output)

proc scene_expr(c: var Compiler, n: JsonNode, where: string) =
  ## A scene: a name, or an enum whose values are scene names.
  let t = c.cexpr(n, ty(T_SCENE), where)
  if t.kind == T_ENUM:
    let vals = c.state_decl[t.state]["values"]
    var table: seq[int]
    for v in vals: table.add c.scene_ix.get_or_default(v.get_str, -1)
    c.emit_op(OP_MAP, table.len)
    for x in table: c.emit(x)
  elif t.kind != T_SCENE:
    fail(where & ": not a scene")

# --- actions -------------------------------------------------------------------

proc cactions(c: var Compiler, acts: JsonNode, where: string)

proc caction(c: var Compiler, a: JsonNode, where: string) =
  let op = a["op"].get_str
  let at = where & "/" & op
  case op
  of "set":
    let s = c.state_of(a["target"].get_str, at)
    c.wrote(s)
    if c.state_ty(s).kind == T_ENUM: c.into_enum(a["value"], s, at)
    else: discard c.cexpr(a["value"], c.state_ty(s), at)
    c.emit_op(OP_SET, s)
  of "toggle":
    let s = c.state_of(a["target"].get_str, at)
    c.wrote(s)
    c.emit_op(OP_TOGGLE, s)
  of "cycle":
    let s = c.state_of(a["target"].get_str, at)
    c.wrote(s)
    if c.state_ty(s).kind != T_ENUM: fail(at & ": cycle needs an enum")
    c.emit_op(OP_CYCLE, s)
    # Stepping through a scenes group's choice applies the scene.
    for g, gd in c.group_decl:
      if gd{"kind"}.get_str == "scenes" and gd["state"].get_str == a["target"].get_str:
        for x in c.scene_states: c.wrote(x)
        c.emit_op(OP_GET, s)
        c.emit_op(OP_SELECT, g)
  of "select":
    let id = a["group"].get_str
    if id notin c.group_ix: fail(at & ": unknown group '" & id & "'")
    let g = c.group_ix[id]
    let s = c.state_of(c.group_decl[g]["state"].get_str, at)
    c.wrote(s)
    if c.group_decl[g]{"kind"}.get_str == "scenes":
      for x in c.scene_states: c.wrote(x)
    if c.group_decl[g]{"members"} != nil:
      for _, eff in c.group_decl[g]["members"].pairs:
        if eff.get_str in c.binding_ix: c.wrote(c.binding_state(c.binding_ix[eff.get_str]))
    c.into_enum(a["value"], s, at)
    c.emit_op(OP_SELECT, g)
  of "choose":
    # an enum state's value, then that value's chosen steps (even if it was
    # already so): {"value": v}, or {"by": n} for the neighbor n on, wrapping
    let s = c.state_of(a["target"].get_str, at)
    if c.state_ty(s).kind != T_ENUM: fail(at & ": choose needs an enum")
    c.wrote(s)
    c.runs_hook(c.track.hook_of_state(s))
    if a.has_key("by"):
      if a["by"].kind != JInt: fail(at & ": choose's `by` is a number")
      c.emit_op(OP_CHOOSE_STEP, s, a["by"].get_int)
    else:
      c.into_enum(a["value"], s, at)
      c.emit_op(OP_CHOOSE, s)
  of "send":
    if a{"ref"} != nil:
      # A thing's action: an effect's built-in "on" / "off", or a named one.
      let id = a["ref"].get_str
      let act = a{"action"}.get_str
      if id notin c.binding_ix: fail(at & ": unknown binding '" & id & "'")
      let b = c.tree["bindings"][id]
      if act in ["on", "off"] and b{"bypass"} != nil:
        c.push_int(ord(act == "on"))
        c.emit_op(OP_EFFECT, c.binding_ix[id])
        c.wrote(c.binding_state(c.binding_ix[id]))
        c.runs_hook(c.track.hook_of_binding(c.binding_ix[id]))
        return
      var m: JsonNode = nil
      for x in b{"actions"}.get_elems:
        if x{"id"}.get_str == act: m = x{"midi"}
      if m == nil: fail(at & ": '" & id & "' has no action '" & act & "'")
      c.caction(%*{"op": "send", "midi": m}, where)
      return
    let m = a["midi"]
    let ch = c.channel_of(m)
    case m["type"].get_str
    of "cc":
      m.literal_ok("value")
      c.value_expr(m{"value"}, at)
      c.emit_op(OP_SEND_CC, ch, m.midi_num("cc"))
    of "pc":
      let bank = m{"bank"}
      if bank != nil and bank.kind == JObject:
        c.emit_op(OP_SEND_PC, ch, m.midi_num("program"), bank{"msb"}.get_int(0), bank{"lsb"}.get_int(0))
      else:
        c.emit_op(OP_SEND_PC, ch, m.midi_num("program"), -1, -1)
    of "note":
      m.literal_ok("velocity")
      c.value_expr(m{"velocity"}, at)
      c.emit_op(OP_SEND_NOTE, ch, m.midi_num("note"))
    else: fail(at & ": unknown message type")
  of "effect":
    let id = a["ref"].get_str
    if id notin c.binding_ix: fail(at & ": unknown binding '" & id & "'")
    discard c.cexpr(a["on"], ty(T_BOOL), at)
    c.emit_op(OP_EFFECT, c.binding_ix[id])
    c.wrote(c.binding_state(c.binding_ix[id]))
    c.runs_hook(c.track.hook_of_binding(c.binding_ix[id]))
  of "apply_scene":
    for s in c.scene_states: c.wrote(s)
    c.scene_expr(a["scene"], at)
    c.emit_op(OP_APPLY_SCENE, ord(a{"touch_amp"}.get_bool(true)))
  of "clear_scene":
    for s in c.scene_states: c.wrote(s)
    c.scene_expr(a["scene"], at)
    c.emit_op(OP_CLEAR_SCENE)
  of "if":
    discard c.cexpr(a["cond"], ty(T_BOOL), at)
    let jz = c.emit_op(OP_JZ, 0) + 1
    c.cactions(a["then"], at & "/then")
    if a.has_key("else"):
      let jmp = c.emit_op(OP_JMP, 0) + 1
      c.patch(jz, c.code.len)
      c.cactions(a["else"], at & "/else")
      c.patch(jmp, c.code.len)
    else:
      c.patch(jz, c.code.len)
  of "match":
    let tv = c.cexpr(a["value"], ty(T_ANY), at)
    var ends: seq[int]
    for key, body in a["cases"].pairs:
      c.emit_op(OP_DUP)
      c.push_int(c.key_value(key, tv, at))
      c.emit_op(OP_EQ)
      let jz = c.emit_op(OP_JZ, 0) + 1
      c.emit_op(OP_POP)
      c.cactions(body, at & "/" & key)
      ends.add c.emit_op(OP_JMP, 0) + 1
      c.patch(jz, c.code.len)
    c.emit_op(OP_POP)
    if a.has_key("else"): c.cactions(a["else"], at & "/else")
    for e in ends: c.patch(e, c.code.len)
  of "after":
    let id = a["timer"].get_str
    let t = c.timer_ix[id]
    let ms = a["ms"].get_int
    if ms < 0: fail(at & ": a timer's ms can't be negative")
    let pos = c.emit_op(OP_AFTER, t, (ms shr 16) and 0xFFFF, ms and 0xFFFF, -1)
    if a.has_key("do"): c.pending.add (patch: pos + 4, body: a["do"], owner: c.track.owner)
    else:
      # (re)start a declared timer (`timers`): its steps are its own
      if id notin c.timer_body: fail(at & ": timer '" & id & "' has no steps (declare it in \"timers\")")
      c.restarts.add (patch: pos + 4, timer: id)
  of "set_light":
    # {"switch": n, "color": c, "level"?: l}: light switch n so until cleared
    if not a.has_key("switch") or not a.has_key("color"): fail(at & ": set_light needs a switch and a color")
    discard c.cexpr(a["switch"], ty(T_INT), at)
    discard c.cexpr(a["color"], ty(T_COLOR), at)
    if a.has_key("level"): discard c.cexpr(a["level"], ty(T_INT), at)
    else: c.push_int(-1)
    c.emit_op(OP_SET_LIGHT)
  of "set_brightness":
    # {"value": v}: the brightness the pedal shows (0..100), until its own changes
    if not a.has_key("value"): fail(at & ": set_brightness needs a value")
    discard c.cexpr(a["value"], ty(T_INT), at)
    c.emit_op(OP_SET_BRIGHTNESS)
  of "set_tempo":
    # {"value": v}: the rig's tempo (BPM, clamped to 40..300); a clock coming in keeps its own
    if not a.has_key("value"): fail(at & ": set_tempo needs a value")
    discard c.cexpr(a["value"], ty(T_INT), at)
    c.emit_op(OP_SET_TEMPO)
  of "tap_tempo":
    # a tap: the rig's tempo from the last taps (the first after a gap only starts the count)
    c.emit_op(OP_TAP_TEMPO)
  of "transport":
    # {"message": "start" | "continue" | "stop"}: the real-time message, everywhere
    let b = case a{"message"}.get_str
      of "start": 0xFA
      of "continue": 0xFB
      of "stop": 0xFC
      else: fail(at & ": transport sends \"start\", \"continue\" or \"stop\"")
    c.emit_op(OP_TRANSPORT, b)
  of "set_tuner":
    # {"value": on}: the pedal's tuner open (true) or closed (TUNER.md)
    if not a.has_key("value"): fail(at & ": set_tuner needs a value")
    discard c.cexpr(a["value"], ty(T_BOOL), at)
    c.emit_op(OP_SET_TUNER)
    c.runs_hook(c.track.hook_of_tuner)     # (opened or closed: the tuner's own steps run)
  of "clear_lights":
    # {"switch"?: n}: one switch, or (without) every switch, back to its own light
    if a.has_key("switch"): discard c.cexpr(a["switch"], ty(T_INT), at)
    else: c.push_int(0)
    c.emit_op(OP_CLEAR_LIGHT)
  of "cancel":
    let id = a["timer"].get_str
    if id notin c.timer_ix: fail(at & ": timer '" & id & "' is never started")
    c.emit_op(OP_CANCEL, c.timer_ix[id])
  of "set_switch":
    let i = c.bridged(a["switch"], at)
    if a.has_key("value"):
      discard c.cexpr(a["value"], ty(T_INT), at)
      c.emit_op(OP_SET_SW_VALUE, i)
    else:
      if not a.has_key("on"): fail(at & ": set_switch needs \"on\" or \"value\"")
      discard c.cexpr(a["on"], ty(T_BOOL), at)
      c.emit_op(OP_SET_SW_ON, i)
  of "script": fail(at & ": the script escape hatch isn't supported")
  else: fail(at & ": unknown action")

proc cactions(c: var Compiler, acts: JsonNode, where: string) =
  if acts == nil: return
  for i, a in acts.elems: c.caction(a, where & "/" & $i)

proc chandler(c: var Compiler, acts: JsonNode, where: string): int =
  ## A handler as its own code block; returns its offset (-1 if absent).
  if acts == nil or acts.len == 0: return -1
  result = c.code.len
  c.cactions(acts, where)
  c.emit_op(OP_RET)

proc tempo_blinks(n: JsonNode): JsonNode =
  ## A blink with "tempo" in it (flashing with the tempo: the whole of it, or a page's
  ## or a condition's value) as the program has it (`BLINK_TEMPO`).
  if n == nil: return nil
  if n == %"tempo": return %BLINK_TEMPO
  if n.kind != JObject or (n{"match"} == nil and n{"cond"} == nil): return n
  result = n.copy
  if n{"else"} != nil: result["else"] = tempo_blinks(n["else"])
  for k, v in n{"cases"}.get_fields: result["cases"][k] = tempo_blinks(v)
  if n{"cond"} != nil:
    for i, arm in n["cond"].get_elems:
      if arm{"then"} != nil: result["cond"][i]["then"] = tempo_blinks(arm["then"])

proc cexpr_block(c: var Compiler, n: JsonNode, want: Ty, where: string): int =
  if n == nil: return -1
  result = c.code.len
  let t = c.cexpr(n, want, where)
  if want.kind == T_STR: c.to_text(t)
  c.emit_op(OP_RET)

proc flush_pending(c: var Compiler) =
  ## Emit timer bodies (which may start timers of their own), then point
  ## each restart of a declared timer at its steps.
  var i = 0
  while i < c.pending.len:
    let (at, body, owner) = c.pending[i]
    c.code[at] = c.code.len
    c.track.owner = owner
    c.cactions(body, "timer")
    c.emit_op(OP_RET)
    inc i
  c.track.owner = -1
  for (at, id) in c.restarts: c.code[at] = c.timer_body[id]

# --- the whole tree --------------------------------------------------------------

proc add_timer(c: var Compiler, id: string) =
  if id notin c.timer_ix:
    c.timer_ix[id] = c.syms.timers.len
    c.syms.timers.add id

proc collect_timers(c: var Compiler, n: JsonNode) =
  case n.kind
  of JObject:
    if n{"op"}.get_str == "after": c.add_timer(n["timer"].get_str)
    for _, v in n.pairs: c.collect_timers(v)
  of JArray:
    for v in n.elems: c.collect_timers(v)
  else: discard

proc msg_record(c: Compiler, m: JsonNode): array[5, int] =
  ## kind, channel, number, bank msb, bank lsb
  if m == nil: return [ord(MK_NONE), 0, 0, -1, -1]
  let ch = c.channel_of(m)
  case m["type"].get_str
  of "cc": [ord(MK_CC), ch, m.midi_num("cc"), -1, -1]
  of "pc":
    let bank = m{"bank"}
    if bank != nil and bank.kind == JObject:
      [ord(MK_PC), ch, m.midi_num("program"), bank{"msb"}.get_int(0), bank{"lsb"}.get_int(0)]
    else: [ord(MK_PC), ch, m.midi_num("program"), -1, -1]
  of "note": [ord(MK_NOTE), ch, m.midi_num("note"), -1, -1]
  else: fail("unknown message type")

proc param_rec(c: var Compiler, p: JsonNode, at: string): array[PARAM_WORDS, int] =
  ## A knob a switch edits or a controller's dial moves: its message, range,
  ## start, names, place and color while editing, and its knob's memory
  ## (`state`: one value with it, CONTROLLERS.md; -1: none).
  let m = p["midi"]
  var st = -1                        # (looked up, not tracked: editing it isn't reading it)
  if p{"state"} != nil:
    if p["state"].get_str notin c.state_ix: fail(at & ": unknown state '" & p["state"].get_str & "'")
    st = c.state_ix[p["state"].get_str]
  [c.channel_of(m), m{"cc"}.get_int(0), p{"min"}.get_int(0),
   p{"max"}.get_int(127), p{"default"}.get_int(64), p{"step"}.get_int(1),
   c.intern(p{"label"}.get_str(p["id"].get_str)),
   c.intern(p{"short"}.get_str(p{"label"}.get_str(p["id"].get_str))),
   p{"switch"}.get_int(0).clamp(0, 0x7F),
   (if p{"rgb"} != nil: 0x100 or ((p["rgb"].get_int shr 16) and 0xFF) else: 0),
   (if p{"rgb"} != nil: p["rgb"].get_int and 0xFFFF else: 0), st]

proc compile_tree(tree: JsonNode, source_hash: uint32): tuple[bytes: seq[uint8], syms: Symbols]

proc same_of(c: Compiler, n: JsonNode, at: string): int =
  ## A control's `same` (CONTROLLERS.md, "Mirroring") as its word (`same_word`): -1 none.
  if n == nil: return -1
  case n{"kind"}.get_str
  of "switch": same_word(CK_SWITCH, n{"index"}.get_int(0))
  of "expression": same_word(CK_EXPRESSION, n{"index"}.get_int(0)) or (if n{"switch"}.get_bool(false): SAME_PRESS else: 0)
  of "encoder": same_word(CK_ENCODER, 1)
  of "dial": same_dial_word(n{"dial"}.get_int(0)) or (if n{"follow"}.get_bool(false): SAME_FOLLOW else: 0)
  of "pad":
    let id = n{"control"}.get_str
    if id notin c.control_ix: fail(at & ": no control '" & id & "' to be the same as")
    same_word(CK_PAD, c.control_ix[id])
  else: fail(at & ": the same as what?")

proc compile*(tree: JsonNode, source_hash = 0'u32): tuple[bytes: seq[uint8], syms: Symbols] =
  ## (`compile_tree`, a missing key or one of the wrong kind said as a CompileError, never a crash.)
  try: compile_tree(tree, source_hash)
  except KeyError as e: fail("something needed is missing (" & e.msg & ")")
  except JsonKindError as e: fail("a value of the wrong kind (" & e.msg & ")")

proc compile_tree(tree: JsonNode, source_hash: uint32): tuple[bytes: seq[uint8], syms: Symbols] =
  ## Compile a DSL tree. Raises CompileError with a path on anything it can't
  ## represent; the tree should already have passed the schema validator.
  ## `source_hash` is the FNV-1a of the stored advanced source the program
  ## belongs to (`rules/document`); the pedal runs it only with that source.
  var c = Compiler(tree: tree, track: Track(owner: -1))
  c.channel = tree{"device", "default_channel"}.get_int(1)
  let states = tree{"state"}
  if states != nil:
    for d in states:
      let id = d["id"].get_str
      if id in c.state_ix: fail("state '" & id & "' declared twice")
      c.state_ix[id] = c.state_decl.len
      c.state_decl.add d
      c.syms.states.add id
  let bindings = if tree{"bindings"} != nil: tree["bindings"] else: new_j_object()
  for id, _ in bindings.pairs:
    c.binding_ix[id] = c.syms.bindings.len
    c.syms.bindings.add id
  if tree{"groups"} != nil:
    for g in tree["groups"]:
      # Only groups with a choice compile: one-at-a-time groups and scenes
      # groups, once they have a state. An empty group, or one that just keeps
      # effects together (kind "set"), is kept in the source.
      if g{"state"} == nil or g{"kind"}.get_str("radio") notin ["radio", "scenes"]: continue
      c.group_ix[g["id"].get_str] = c.group_decl.len
      c.group_decl.add g
  let scenes = if tree{"scenes"} != nil: tree["scenes"] else: new_j_object()
  for id, _ in scenes.pairs: c.scene_ix[id] = c.scene_ix.len
  for ct in tree["controls"]:
    c.control_ix[ct["id"].get_str] = c.syms.controls.len
    c.syms.controls.add ct["id"].get_str
    if ct{"kind"}.get_str == "switch":
      let k = ct{"index"}.get_int(0)
      if k in 1 .. 255: c.advanced_switches.incl k
  if c.syms.controls.len > MAX_CONTROLS: fail("more than " & $MAX_CONTROLS & " controls")
  let nctl = c.syms.controls.len
  let owners = nctl + c.state_decl.len + c.syms.bindings.len + 1   # controls, then hooks (the tuner's last)
  c.track.nctl = nctl
  c.track.nstates = c.state_decl.len
  c.track.nbindings = c.syms.bindings.len
  c.track.reads = new_seq[seq[int]](owners)
  c.track.writes = new_seq[seq[int]](owners)
  c.track.ctls = new_seq[int](owners)
  c.track.uses = new_seq[int](owners)
  c.track.runs = new_seq[seq[int]](owners)
  for t in tree{"timers"}.get_elems: c.add_timer(t["id"].get_str)
  c.collect_timers(tree)

  # Enum value names first, each enum's names consecutive (OP_STR_ENUM).
  discard c.intern("")
  for s, d in c.state_decl:
    var names: seq[string]
    var first = -1
    if d["type"].get_str == "enum":
      if d{"values"} == nil or d["values"].len == 0: fail("enum '" & c.syms.states[s] & "' has no values")
      first = c.strings.len
      for v in d["values"]:
        c.strings.add v.get_str          # not interned: must stay consecutive
        names.add v.get_str
    c.enum_names.add first
    c.syms.enum_values.add names
    c.syms.state_types.add (case d["type"].get_str
                            of "bool": ST_BOOL
                            of "int": ST_INT
                            of "enum": ST_ENUM
                            else: fail("state '" & c.syms.states[s] & "': unknown type"))

  # --- records (lists go after the tables; offsets fixed up below) ---
  var lists: seq[int]
  var state_recs, binding_recs, group_recs, scene_recs: seq[int]
  var control_recs, inbound_recs, param_recs: seq[int]
  var chosen_recs: seq[int]          ## (state, table) pairs: each enum's chosen steps

  for s, d in c.state_decl:
    let st = c.syms.state_types[s]
    var lo, hi, def: int
    case st
    of ST_BOOL:
      lo = 0; hi = 1
      def = ord(d{"default"}.get_bool(false))
    of ST_INT:
      lo = d{"min"}.get_int(-32767); hi = d{"max"}.get_int(32767)
      def = d{"default"}.get_int(lo.max(0).min(hi))
    of ST_ENUM:
      lo = 0; hi = d["values"].len - 1
      def = max(0, c.enum_index(s, d{"default"}.get_str("")))
    var mirror = -1
    for id, b in bindings.pairs:
      if mirror < 0 and b{"state"}.get_str("") == c.syms.states[s]:
        mirror = c.binding_ix[id]
    # what choosing each value runs (`chosen`: {value: steps}), however it's chosen
    let ch = d{"chosen"}
    if ch != nil and ch.len > 0:
      if st != ST_ENUM: fail("state '" & c.syms.states[s] & "': only an enum has chosen steps")
      var table: seq[int]
      c.track.owner = c.track.hook_of_state(s)
      for v in d["values"]:
        table.add c.chandler(ch{v.get_str}, "state/" & c.syms.states[s] & "/chosen/" & v.get_str)
      for k, _ in ch.pairs:
        if c.enum_index(s, k) < 0: fail("state '" & c.syms.states[s] & "': chosen '" & k & "' isn't one of its values")
      c.track.owner = -1
      if table.any_it(it >= 0):
        chosen_recs.add [s, lists.len]
        lists.add table
    state_recs.add [ord(st), lo, hi, def, c.enum_names[s], mirror, c.intern(c.syms.states[s])]

  for id, b in bindings.pairs:
    var m = b{"bypass"}
    if m == nil: m = b{"select"}
    let r = c.msg_record(m)
    var st = -1
    if b{"state"} != nil: st = c.state_of(b["state"].get_str, "bindings/" & id)
    # Its own messages, run after it turns on or off, however it's turned.
    c.track.owner = c.track.hook_of_binding(c.binding_ix[id])
    let on_code = c.chandler(b{"send_on"}, "bindings/" & id & "/send_on")
    let off_code = c.chandler(b{"send_off"}, "bindings/" & id & "/send_off")
    c.track.owner = -1
    binding_recs.add [r[0], r[1], r[2], r[3], r[4], b{"on_value"}.get_int(127),
                      b{"off_value"}.get_int(0), st, on_code, off_code]

  for g in c.group_decl:
    let s = c.state_of(g["state"].get_str, "groups/" & g["id"].get_str)
    if c.state_ty(s).kind != T_ENUM: fail("group '" & g["id"].get_str & "' needs an enum state")
    var members, scene_list = -1
    if g{"kind"}.get_str == "scenes":
      # A scenes group's choice is one of its scenes.
      scene_list = lists.len
      for v in c.state_decl[s]["values"]:
        let sc = scenes{v.get_str}
        if sc == nil or sc{"group"}.get_str != g["id"].get_str:
          fail("group '" & g["id"].get_str & "': '" & v.get_str & "' isn't one of its scenes")
        lists.add c.scene_ix[v.get_str]
    elif g{"members"} != nil:
      members = lists.len
      for v in c.state_decl[s]["values"]:
        let eff = g["members"]{v.get_str}
        if eff == nil: lists.add -1
        else:
          if eff.get_str notin c.binding_ix: fail("group member '" & eff.get_str & "' has no binding")
          lists.add c.binding_ix[eff.get_str]
    group_recs.add [s, members, scene_list]

  # What applying a scene turns on and off. A scene in a scenes group manages
  # what the group contains (effects, and the members of plain groups in it; a
  # one-at-a-time group in it is picked); a scene in no group, every effect
  # some scene in no group turns on.
  var managed: seq[int]
  for id, sc in scenes.pairs:
    if sc{"group"} == nil and sc{"effects_on"} != nil:
      for e in sc["effects_on"]:
        if e.get_str in c.binding_ix and c.binding_ix[e.get_str] notin managed:
          managed.add c.binding_ix[e.get_str]
  proc contained(gid: string): seq[int] =
    var g: JsonNode
    for x in tree{"groups"}.get_elems:
      if x{"id"}.get_str == gid: g = x
    if g == nil or g{"kind"}.get_str != "scenes": fail("scene group '" & gid & "' isn't a scenes group")
    for x in g{"contains"}.get_elems:
      let id = x.get_str
      if id in c.binding_ix:
        if c.binding_ix[id] notin result: result.add c.binding_ix[id]
        continue
      var inner: JsonNode
      for y in tree["groups"]:
        if y{"id"}.get_str == id: inner = y
      if inner == nil: fail("group '" & gid & "' contains '" & id & "', which isn't an effect or a group")
      if inner{"kind"}.get_str("radio") == "set":
        for _, m in inner{"members"}.pairs:
          if m.get_str in c.binding_ix and c.binding_ix[m.get_str] notin result:
            result.add c.binding_ix[m.get_str]

  for id, sc in scenes.pairs:
    # The scene's picks: a value per one-at-a-time group. `picks` names the
    # group; the older `amp` is a value whichever group owns it.
    var picks: seq[(int, int)]
    proc add_pick(g, v: int) =
      for k in 0 ..< picks.len:
        if picks[k][0] == g: picks[k][1] = v; return
      picks.add (g, v)
    if sc{"amp"} != nil:
      let amp = sc["amp"].get_str
      var found = false
      for g, gd in c.group_decl:
        let s = c.state_ix[gd["state"].get_str]
        if gd{"kind"}.get_str == "scenes": continue
        if gd{"members"} != nil and gd["members"]{amp} != nil:
          add_pick(g, c.enum_index(s, amp)); found = true; break
      if not found:
        for g, gd in c.group_decl:
          let s = c.state_ix[gd["state"].get_str]
          if c.enum_index(s, amp) >= 0:
            add_pick(g, c.enum_index(s, amp)); found = true; break
      if not found: fail("scenes/" & id & ": no radio group owns amp '" & amp & "'")
    if sc{"picks"} != nil:
      for gid, v in sc["picks"].pairs:
        if gid notin c.group_ix or c.group_decl[c.group_ix[gid]]{"kind"}.get_str == "scenes":
          fail("scenes/" & id & ": no one-at-a-time group '" & gid & "'")
        let g = c.group_ix[gid]
        let k = c.enum_index(c.state_ix[c.group_decl[g]["state"].get_str], v.get_str)
        if k < 0: fail("scenes/" & id & ": group '" & gid & "' has no '" & v.get_str & "'")
        add_pick(g, k)
    var on: seq[int]
    if sc{"effects_on"} != nil:
      for e in sc["effects_on"]:
        if e.get_str notin c.binding_ix: fail("scenes/" & id & ": unknown effect '" & e.get_str & "'")
        on.add c.binding_ix[e.get_str]
    let gid = sc{"group"}.get_str
    let mine = if gid != "": contained(gid) else: managed
    var group, value = -1
    if gid != "" and gid in c.group_ix:
      group = c.group_ix[gid]
      value = c.enum_index(c.state_ix[c.group_decl[group]["state"].get_str], id)
    # (binding, on) pairs: what the scene turns on, and the rest it manages off.
    var effect_words: seq[int]
    for b in on: effect_words.add [b, 1]
    for b in mine:
      if b notin on: effect_words.add [b, 0]
    var pick_words: seq[int]
    for (g, v) in picks: pick_words.add [g, v]
    scene_recs.add [(if picks.len > 0: lists.len else: -1), picks.len,
                    (if effect_words.len > 0: lists.len + pick_words.len else: -1),
                    effect_words.len div 2, group, value]
    lists.add pick_words
    lists.add effect_words
    if group >= 0:
      let s = c.state_ix[c.group_decl[group]["state"].get_str]
      if s notin c.scene_states: c.scene_states.add s
    for b in mine:
      let s = c.binding_state(b)
      if s >= 0 and s notin c.scene_states: c.scene_states.add s
    for (g, _) in picks:
      let gd = c.group_decl[g]
      var xs = @[c.state_ix[gd["state"].get_str]]
      if gd{"members"} != nil:
        for _, e in gd["members"].pairs:
          if e.get_str in c.binding_ix: xs.add c.binding_state(c.binding_ix[e.get_str])
      for s in xs:
        if s >= 0 and s notin c.scene_states: c.scene_states.add s

  # Code: inbound handlers (global first), then controls.
  type InRec = tuple[event, channel, number, code, owner: int]
  var inbound: seq[InRec]
  proc ev_of(s: string): int =
    case s
    of "cc": ord(IE_CC)
    of "pc": ord(IE_PC)
    of "note": ord(IE_NOTE)
    of "switch": ord(IE_SWITCH)
    else: fail("unknown inbound event '" & s & "'")
  # Declared timers' steps: what starting one (an `after` without `do`) runs.
  for t in tree{"timers"}.get_elems:
    let id = t["id"].get_str
    if id in c.timer_body: fail("timers: '" & id & "' twice")
    c.timer_body[id] = -1                 # declared (a body may start one declared later)
  for t in tree{"timers"}.get_elems:
    let id = t["id"].get_str
    c.timer_body[id] = c.code.len
    c.cactions(t{"do"}, "timers/" & id)
    c.emit_op(OP_RET)
  if tree{"on_midi"} != nil:
    for i, h in tree["on_midi"].elems:
      for k, cs in h{"cases"}.get_elems:
        let code = c.chandler(cs["do"], "on_midi/" & $i & "/" & $k)
        if code >= 0:
          # no "match": any number
          let number = if cs{"match"} == nil: -1 else: cs["match"].get_int
          inbound.add (ev_of(h["event"].get_str), h{"channel"}.get_int(0), number, code, -1)
  let start_code = c.chandler(tree{"start"}, "start")
  let touched_code = c.chandler(tree{"touched"}, "touched")
  let power_code = c.chandler(tree{"power_changed"}, "power_changed")
  c.track.owner = c.track.hook_of_tuner   # (what its steps do, a step opening or closing it does)
  let tuner_code = c.chandler(tree{"tuner_changed"}, "tuner_changed")
  c.track.owner = -1
  let resync_code = c.chandler(tree{"resync"}, "resync")
  # Each group's steps, by its id: what the editor's Play runs on a click (SysEx DO).
  var apply_recs: seq[int]
  let applies = tree{"applies"}.get_elems
  if applies.len > 0:
    apply_recs.add applies.len
    for a in applies:
      let id = a["id"].get_str
      apply_recs.add [c.intern(id), c.chandler(a{"do"}, "applies/" & id)]
  var params: seq[array[PARAM_WORDS, int]]
  for ci, ct in tree["controls"].elems:
    c.track.owner = ci
    let id = ct["id"].get_str
    let on = ct{"on"}
    var handlers = [-1, -1, -1, -1]
    let kind = case ct["kind"].get_str
      of "switch": CK_SWITCH
      of "encoder": CK_ENCODER
      of "expression": CK_EXPRESSION
      of "pad": CK_PAD
      else: fail("controls/" & id & ": unknown kind")
    let names = case kind
      of CK_SWITCH, CK_PAD: @["press", "release", "hold", "doubletap"]
      of CK_ENCODER: @["rotate", "click", "hold", "release"]
      of CK_EXPRESSION: @["change", "press", "release"]
    if on != nil:
      for k, name in names:
        handlers[k] = c.chandler(on{name}, "controls/" & id & "/" & name)
      for evname in ["cc", "pc", "note", "switch"]:
        if on{evname} != nil:
          for cs in on[evname]:
            let at = "controls/" & id & "/" & evname
            var number = cs{"match"}.get_int(0)
            if evname == "switch":
              if cs{"match"} != nil: number = c.bridged(cs["match"], at) + 1
            elif cs{"match"} == nil: number = -1          # any number
            let code = c.chandler(cs["do"], at)
            if code >= 0: inbound.add (ev_of(evname), 0, number, code, ci)
    let color = c.cexpr_block(ct{"color"}, ty(T_COLOR), "controls/" & id & "/color")
    let label = c.cexpr_block(ct{"label"}, ty(T_STR), "controls/" & id & "/label")
    let blink = c.cexpr_block(tempo_blinks(ct{"blink"}), ty(T_BOOL), "controls/" & id & "/blink")
    let first_param = params.len
    if ct{"params"} != nil:
      for p in ct["params"]: params.add c.param_rec(p, "controls/" & id & "/params")
    let arrows = ct{"edit_arrows"}
    let arrow_word = if arrows.get_elems.len == 2:
                       arrows[0].get_int(0).clamp(0, 0x7F) or (arrows[1].get_int(0).clamp(0, 0x7F) shl 8)
                     else: 0
    var index = ct{"index"}.get_int(0)
    if kind == CK_PAD:
      let ch = ct{"channel"}.get_int(0)
      let note = ct{"note"}.get_int(-1)
      if ch notin 1 .. 16 or note notin 0 .. 127: fail("controls/" & id & ": a pad has a channel (1..16) and a note (0..127)")
      let rf = ct{"refresh"}.get_int(PAD_REFRESH_DEFAULT)
      if rf notin 0 .. MAX_PAD_REFRESH: fail("controls/" & id & ": a pad's refresh is 0.." & $MAX_PAD_REFRESH & " seconds")
      index = pad_index(ch, note, rf)
      for other in tree["controls"].elems[0 ..< ci]:
        if other{"kind"}.get_str == "pad" and other{"channel"}.get_int(0) == ch and other{"note"}.get_int(-1) == note:
          fail("controls/" & id & ": another pad is on the same channel and note")
    var controller = -1
    if kind == CK_PAD and ct{"controller"} != nil:
      let k = ct["controller"].get_int(-1)
      if k notin 0 ..< tree{"controllers"}.get_elems.len: fail("controls/" & id & ": no controller " & $k)
      controller = k or (ct{"place"}.get_int(0).clamp(0, 0x7F) shl 8)
    control_recs.add [ord(kind), index, handlers[0], handlers[1],
                      handlers[2], handlers[3], color, label, blink, first_param,
                      params.len - first_param, 0, 0, 0, arrow_word, controller,
                      c.same_of(ct{"same"}, "controls/" & id)]
  c.track.owner = -1
  # The controllers beside the pedal (CONTROLLERS.md): each one's dialect,
  # channel and how its dials send; then each dial or fader and the knob (a
  # param, after the controls') it moves.
  var controller_recs: seq[int]
  let ctls = tree{"controllers"}.get_elems
  let dials = tree{"dials"}.get_elems
  if ctls.len > 0 or dials.len > 0:
    if ctls.len > MAX_CONTROLLERS: fail("controllers: at most " & $MAX_CONTROLLERS)
    if dials.len > MAX_DIALS: fail("dials: at most " & $MAX_DIALS)
    controller_recs.add ctls.len
    for k, x in ctls:
      let ch = x{"channel"}.get_int(0)
      if ch notin 1 .. 16: fail("controllers/" & $k & ": a channel 1..16")
      let dialect = case x{"dialect"}.get_str("akai")
        of "akai": 0
        of "minilab3": 1
        else: fail("controllers/" & $k & ": no dialect '" & x{"dialect"}.get_str & "'")
      let encoding = case x{"encoding"}.get_str("absolute")
        of "absolute": 0
        of "relative": 1
        of "twos_complement": 2
        else: fail("controllers/" & $k & ": no encoding '" & x{"encoding"}.get_str & "'")
      var ps = -1                          # its own pages (CONTROLLERS.md, "Pages"): the memory
      if x{"page"} != nil:
        ps = c.state_of(x["page"].get_str, "controllers/" & $k & "/page")
        if c.state_ty(ps).kind != T_ENUM: fail("controllers/" & $k & "/page: the page must be an enum")
        if x{"page_names"}.get_elems.len != c.state_decl[ps]["values"].len:
          fail("controllers/" & $k & "/page_names: one name per page")
      controller_recs.add [dialect, ch, encoding, ps, -1,
                           (if x{"name"} != nil: c.intern(x["name"].get_str) else: -1)]
    controller_recs.add dials.len
    for d, x in dials:
      let at = "dials/" & $d
      let k = x{"controller"}.get_int(-1)
      if k notin 0 ..< ctls.len: fail(at & ": no controller " & $k)
      let cc = x{"cc"}.get_int(-1)
      if cc notin 0 .. 127: fail(at & ": a CC 0..127")
      let page = x{"page"}.get_int(-1)       # (its page's: -1 every page)
      if page notin -1 .. 255 or (page >= 0 and ctls[k]{"page"} == nil): fail(at & ": a page of its controller's, or none")
      for e in dials[0 ..< d]:
        let ep = e{"page"}.get_int(-1)
        if e{"controller"}.get_int(-1) == k and e{"cc"}.get_int(-1) == cc and (ep == page or ep < 0 or page < 0):
          fail(at & ": another dial sends the same CC" & (if page >= 0: " on its page" else: ""))
      let dk = case x{"kind"}.get_str("dial")
        of "dial": DK_DIAL
        of "fader": DK_FADER
        of "encoder": DK_ENCODER
        else: fail(at & ": a dial, a fader or an encoder")
      let push = x{"push_cc"}.get_int(-1)
      if push notin -1 .. 127: fail(at & ": a push's CC 0..127")
      let ps = x{"params"}.get_elems
      controller_recs.add [ord(dk), k, cc, (if ps.len > 0: params.len else: -1), ps.len,
                           c.same_of(x{"same"}, at), push,
                           (if x{"name"} != nil: c.intern(x["name"].get_str) else: -1), page]
      for q in ps: params.add c.param_rec(q, at)
    for k, x in ctls:                        # (each one's page names, after the dials)
      if x{"page"} == nil: continue
      controller_recs[1 + CONTROLLER_WORDS * k + 4] = controller_recs.len
      for n in x["page_names"].get_elems: controller_recs.add c.intern(n.get_str)
  # What the pedal's status says: the page, the groups that show, knob names.
  var status_recs: seq[int]
  let st = tree{"status"}
  if st != nil:
    var ps = -1
    if st{"page"} != nil:
      ps = c.state_of(st["page"].get_str, "status/page")
      if c.state_ty(ps).kind != T_ENUM: fail("status/page: the page must be an enum")
    status_recs.add ps
    let names = st{"page_names"}.get_elems
    if ps >= 0 and names.len != c.state_decl[ps]["values"].len:
      fail("status/page_names: one name per page")
    status_recs.add (if ps >= 0: names.len else: 0)
    if ps >= 0:
      for n in names: status_recs.add c.intern(n.get_str)
    let shown = st{"groups"}.get_elems
    status_recs.add shown.len
    for i, g in shown:
      let name = c.intern(g{"name"}.get_str)
      let e = c.cexpr_block(g["when"], ty(T_BOOL), "status/groups/" & $i)
      status_recs.add [name, e]
    let knobs = st{"knobs"}.get_elems
    status_recs.add knobs.len
    for k in knobs:
      status_recs.add [k["channel"].get_int.clamp(1, 16), k["cc"].get_int.clamp(0, 127),
                       c.intern(k{"name"}.get_str)]
  c.flush_pending()
  # A control does what the steps its own steps run do (chosen steps, a
  # binding's code), and what those run in turn.
  for x in 0 ..< nctl:
    var todo = c.track.runs[x]
    var seen: seq[int]
    while todo.len > 0:
      let h = todo.pop
      if h in seen: continue
      seen.add h
      for s in c.track.reads[h]:
        if s notin c.track.reads[x]: c.track.reads[x].add s
      for s in c.track.writes[h]:
        if s notin c.track.writes[x]: c.track.writes[x].add s
      c.track.ctls[x] = c.track.ctls[x] or c.track.ctls[h]
      c.track.uses[x] = c.track.uses[x] or c.track.uses[h]
      for h2 in c.track.runs[h]: todo.add h2
  # Who depends on whom: a control depends on another whose states it reads
  # or sets, or that it reads directly (its "Make standard" prompt names them).
  for x in 0 ..< nctl:
    var deps = 0
    for o in 0 ..< nctl:
      if o == x: continue
      var hit = (c.track.ctls[o] and (1 shl x)) != 0
      for s in c.track.writes[x]:
        if s in c.track.reads[o]: hit = true
      if hit: deps = deps or (1 shl o)
    let r = x * CONTROL_WORDS
    control_recs[r + 11] = deps and 0xFFFF
    control_recs[r + 12] = (deps shr 16) and 0xFFFF
    control_recs[r + 13] = c.track.uses[x]
  for r in inbound: inbound_recs.add [r.event, r.channel, r.number, r.code, r.owner]
  for p in params: param_recs.add p

  # --- assemble ---
  var off = HEADER_WORDS
  proc place(recs: seq[int]): int =
    result = off
    off += recs.len
  let states_off = place(state_recs)
  let bindings_off = place(binding_recs)
  let groups_off = place(group_recs)
  let scenes_off = place(scene_recs)
  let controls_off = place(control_recs)
  let inbound_off = place(inbound_recs)
  let params_off = place(param_recs)
  let lists_off = place(lists)
  let status_off = if status_recs.len > 0: place(status_recs) else: 0
  let applies_off = if apply_recs.len > 0: place(apply_recs) else: 0
  let chosen_off = if chosen_recs.len > 0: place(@[chosen_recs.len div 2] & chosen_recs) else: 0
  let controllers_off = if controller_recs.len > 0: place(controller_recs) else: 0
  let code_off = place(c.code)
  let strings_off = off
  # list indices -> word offsets
  for g in 0 ..< group_recs.len div GROUP_WORDS:
    for f in [1, 2]:   # members, scenes
      if group_recs[g * GROUP_WORDS + f] >= 0: group_recs[g * GROUP_WORDS + f] += lists_off
  for sc in 0 ..< scene_recs.len div SCENE_WORDS:
    for f in [0, 2]:   # picks, effects
      if scene_recs[sc * SCENE_WORDS + f] >= 0: scene_recs[sc * SCENE_WORDS + f] += lists_off
  for k in 0 ..< chosen_recs.len div 2: chosen_recs[2 * k + 1] += lists_off

  var words = new_seq[int](HEADER_WORDS)
  words.add state_recs; words.add binding_recs; words.add group_recs
  words.add scene_recs; words.add control_recs
  words.add inbound_recs; words.add param_recs
  words.add lists; words.add status_recs; words.add apply_recs
  if chosen_recs.len > 0: words.add chosen_recs.len div 2; words.add chosen_recs
  words.add controller_recs
  words.add c.code
  words.add c.strings.len
  for s in c.strings:
    words.add s.len
    var k = 0
    while k < s.len:
      let lo = ord(s[k])
      let hi = if k + 1 < s.len: ord(s[k + 1]) else: 0
      words.add lo or (hi shl 8)
      k += 2
  if words.len > 32767: fail("program too large")
  words[H_MAGIC] = MAGIC
  words[H_VERSION] = FORMAT_VERSION
  words[H_WORDS] = words.len
  words[H_CHOSEN] = chosen_off
  words[H_STATES] = c.state_decl.len; words[H_STATES_OFF] = states_off
  words[H_BINDINGS] = c.syms.bindings.len; words[H_BINDINGS_OFF] = bindings_off
  words[H_GROUPS] = c.group_decl.len; words[H_GROUPS_OFF] = groups_off
  words[H_SCENES] = scene_recs.len div SCENE_WORDS; words[H_SCENES_OFF] = scenes_off
  words[H_TIMERS] = c.syms.timers.len
  words[H_CONTROLS] = c.syms.controls.len; words[H_CONTROLS_OFF] = controls_off
  words[H_INBOUND] = inbound.len; words[H_INBOUND_OFF] = inbound_off
  words[H_PARAMS] = params.len; words[H_PARAMS_OFF] = params_off
  words[H_CODE_OFF] = code_off; words[H_CODE_LEN] = c.code.len
  words[H_STRINGS_OFF] = strings_off
  words[H_PARAM_EDIT] = ord(tree{"param_edit", "enabled"}.get_bool(true))
  words[H_HOLD_MS] = tree{"param_edit", "hold_ms"}.get_int(2000)
  words[H_SRC_HASH_LO] = int(source_hash and 0xFFFF)
  words[H_SRC_HASH_HI] = int(source_hash shr 16)
  words[H_BRIDGE] = c.bridge
  words[H_STATUS_OFF] = status_off
  words[H_START] = start_code
  words[H_TOUCHED] = touched_code
  words[H_POWER] = power_code
  words[H_TUNER] = tuner_code
  words[H_APPLIES] = applies_off
  words[H_RESYNC] = resync_code
  words[H_CONTROLLERS] = controllers_off
  var bytes = new_seq[uint8](words.len * 2)
  for i, x in words:
    bytes[2 * i] = uint8(x and 0xFF)
    bytes[2 * i + 1] = uint8((x shr 8) and 0xFF)
  (bytes, c.syms)
