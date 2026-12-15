## Schema v1 (dsl/SCHEMA-V1.md) lowered to the v0.2 tree the compiler and the
## reference engine run. Gear becomes bindings and states the document no
## longer declares: an on/off is a binding mirroring a bool, options are an
## enum (a radio group when an option turns other gear on), a knob is an int
## that is -1 until sent. Actions and expressions that name gear become the
## v0.2 actions on those, and groups become the action lists that apply them.
## Nothing here sends MIDI by itself; it only rewrites the tree.

import std/[json, tables, sets, sequtils]
import ../models/palette
from ../models/config import default_palette

type
  LowerError* = object of CatchableError

  Lowering = object
    doc: JsonNode
    gear: OrderedTable[string, JsonNode]
    groups: OrderedTable[string, JsonNode]
    states: seq[JsonNode]          ## the v0.2 state list, gear's first
    bindings: JsonNode
    radio: seq[JsonNode]           ## v0.2 groups: one per gear whose options turn gear on
    pages: seq[string]             ## page ids, in order (none: one page)
    ctl: string                    ## the control being lowered ("" outside controls)
    release_extra: seq[JsonNode]   ## release actions the control's press asked for
    hidden: int                    ## counter for states made per control
    palette: Palette               ## the rig's (or the default)
    unlit: int                     ## the rig's unlit brightness
    hold_ms: int                   ## the rig's hold time (`hold_ms`): "held" without a time
    held: seq[tuple[ms: int, timer: string, body: JsonNode]]  ## the control's held timers
    memories: Table[string, JsonNode]  ## the document's `state`, by id
    timers: OrderedTable[string, JsonNode]  ## the document's `timers`, by id

proc fail(msg: string) {.noreturn.} =
  raise new_exception(LowerError, msg)

# --- colours --------------------------------------------------------------------
# A light's colours are palette numbers at a brightness; the program gets
# "RRGGBB" (full) or "RRGGBB/NN" from the rig's own palette.

proc doc_palette(doc: JsonNode): Palette =
  let xs = doc{"palette"}
  if xs == nil or xs.kind != JArray: return default_palette()
  for x in xs:
    if x.kind == JString: result.colors.add parse_hex(x.get_str)

proc look(p: Palette, colour, level: int): string =
  ## Palette colour `colour` at `level`% as the program writes it.
  if colour <= 0 or level <= 0 or not p.valid_index(colour): return "000000"
  look_text(p.look(shade(colour, level)))

proc rig_unlit(doc: JsonNode): int =
  doc{"display"}{"unlit"}.get_int(DefaultUnlitLevel).clamp(0, 100)

# --- names the lowered tree uses ----------------------------------------------

proc on_state(g: string): string = g & ".on"
proc option_state(g: string): string = g & ".option"
proc knob_state(g, k: string): string = g & ".knob." & k
proc radio_id(g: string): string = g & ".options"
const PageState = "pedal.page"
const DefaultHoldMs* = 500   ## the rig's hold time when it doesn't say

proc gear_of(l: Lowering, id, where: string): JsonNode =
  if id notin l.gear: fail(where & ": no gear '" & id & "'")
  l.gear[id]

proc option_ids(g: JsonNode): seq[string] =
  for o in g{"options", "list"}.get_elems: result.add o["id"].get_str

proc has_radio(g: JsonNode): bool =
  for o in g{"options", "list"}.get_elems:
    if o{"turns_on"} != nil: return true

# --- messages -------------------------------------------------------------------

proc message_node(g: JsonNode, m: JsonNode): JsonNode

proc routed(g: JsonNode, n: JsonNode): JsonNode =
  ## A v0.2 MIDI node going where its gear goes (`output`: "usb" or "din";
  ## none, or "both": everywhere).
  result = n
  if g{"output"}.get_str("both") != "both": result["output"] = g["output"]

proc message(g: JsonNode, m: JsonNode): JsonNode =
  ## A gear message ({"cc": n, "value": v} …) as a v0.2 MIDI node.
  routed(g, message_node(g, m))

proc message_node(g: JsonNode, m: JsonNode): JsonNode =
  let ch = m{"channel"}.get_int(g{"channel"}.get_int(1))
  if m{"cc"} != nil:
    %*{"type": "cc", "channel": ch, "cc": m["cc"].get_int, "value": m{"value"}.get_int(127)}
  elif m{"pc"} != nil:
    %*{"type": "pc", "channel": ch, "program": m["pc"].get_int}
  elif m{"note"} != nil:
    %*{"type": "note", "channel": ch, "note": m["note"].get_int, "velocity": m{"velocity"}.get_int(127)}
  elif m{"note_off"} != nil:
    %*{"type": "note", "channel": ch, "note": m["note_off"].get_int, "velocity": 0}
  else:
    fail("a message needs cc, pc, note or note_off: " & $m)

proc sends(g: JsonNode, ms: JsonNode): seq[JsonNode] =
  for m in ms.get_elems: result.add %*{"op": "send", "midi": message(g, m)}

proc option_sends(g: JsonNode, o: JsonNode): seq[JsonNode] =
  ## What choosing an option sends itself (its turns_on gear is the radio
  ## group's job).
  let how = g{"options", "send"}
  if o{"value"} != nil and how != nil:
    let ch = g{"channel"}.get_int(1)
    if how.kind == JString and how.get_str == "pc":
      result.add %*{"op": "send", "midi": routed(g, %*{"type": "pc", "channel": ch, "program": o["value"].get_int})}
    elif how.kind == JObject and how{"cc"} != nil:
      result.add %*{"op": "send", "midi": routed(g, %*{"type": "cc", "channel": ch, "cc": how["cc"].get_int,
                                                      "value": o["value"].get_int})}
  result.add sends(g, o{"send"})

proc find_option(g: JsonNode, id: string): JsonNode =
  for o in g{"options", "list"}.get_elems:
    if o["id"].get_str == id: return o

proc find_action(g: JsonNode, id: string): JsonNode =
  for a in g{"actions"}.get_elems:
    if a["id"].get_str == id: return a

proc find_knob(g: JsonNode, id: string): JsonNode =
  for k in g{"knobs"}.get_elems:
    if k["id"].get_str == id: return k

# --- expressions ----------------------------------------------------------------

proc lower_expr(l: var Lowering, n: JsonNode): JsonNode

proc held_timer(l: var Lowering, ms: int): string =
  ## The timer the control's press starts for `ms`: a held list's, or one
  ## of its own that does nothing (for "held at least" alone).
  if ms < 0: fail(l.ctl & ": a hold can't be negative")
  for h in l.held:
    if h.ms == ms: return h.timer
  result = l.ctl & ".held." & $l.held.len
  l.held.add (ms, result, new_jarray())

proc group_cond(l: var Lowering, id: string): JsonNode =
  ## True while the rig is as the group says.
  if id notin l.groups: fail("no group '" & id & "'")
  var parts = new_jarray()
  for gid, s in l.groups[id]{"sets"}.get_fields:
    if gid in l.memories:
      if s{"value"} != nil: parts.add %*{"eq": [{"get": gid}, s["value"]]}
      continue
    discard l.gear_of(gid, "groups/" & id)
    if s{"on"} != nil:
      parts.add %*{"eq": [{"get": on_state(gid)}, s["on"].get_bool]}
    if s{"option"} != nil:
      parts.add %*{"eq": [{"get": option_state(gid)}, s["option"].get_str]}
    for k, v in s{"knobs"}.get_fields:
      parts.add %*{"eq": [{"get": knob_state(gid, k)}, v.get_int]}
  if parts.len == 0: return %false
  if parts.len == 1: return parts[0]
  %*{"and": parts}

proc lower_expr(l: var Lowering, n: JsonNode): JsonNode =
  if n == nil: return nil
  case n.kind
  of JObject:
    if n.len == 1 and n{"on"} != nil and n["on"].kind == JString:
      discard l.gear_of(n["on"].get_str, "an {\"on\"} read")
      return %*{"get": on_state(n["on"].get_str)}
    if n.len == 1 and n{"option"} != nil and n["option"].kind == JString:
      discard l.gear_of(n["option"].get_str, "an {\"option\"} read")
      return %*{"get": option_state(n["option"].get_str)}
    if n.len == 2 and n{"knob"} != nil and n{"id"} != nil:
      let g = n["knob"].get_str
      if find_knob(l.gear_of(g, "a knob read"), n["id"].get_str) == nil:
        fail("gear '" & g & "' has no knob '" & n["id"].get_str & "'")
      return %*{"get": knob_state(g, n["id"].get_str)}
    if n.len == 1 and n{"group"} != nil and n["group"].kind == JString:
      return l.group_cond(n["group"].get_str)
    if n.len == 1 and n{"on_page"} != nil:
      let p = n["on_page"].get_str
      if p notin l.pages: fail("no page '" & p & "'")
      return %*{"eq": [{"get": PageState}, p]}
    if n.len == 1 and n{"page"} != nil:
      # the page showing (Depending on the page)
      if l.pages.len < 2: fail("reading the page needs two pages or more")
      return %*{"get": PageState}
    if n.len == 1 and n{"held"} != nil:
      # the switch has been held at least this long (true: the rig's hold time)
      if l.ctl == "": fail("{\"held\"} is only for a switch's own steps")
      let ms = if n["held"].kind == JInt: n["held"].get_int else: l.hold_ms
      return %*{"not": {"timer": l.held_timer(ms), "prop": "running"}}
    result = new_jobject()
    for k, v in n.pairs: result[k] = l.lower_expr(v)
  of JArray:
    result = new_jarray()
    for v in n: result.add l.lower_expr(v)
  else:
    result = n

proc shade_text(l: Lowering, n: JsonNode, colour, level: int): string =
  ## A colour as a light writes it, as the program's: a palette number (full
  ## brightness), "off", or {"colour", "level"} (each defaulting to `colour`
  ## and `level`); nothing at all: `colour` at `level`.
  if n == nil: return l.palette.look(colour, level)
  case n.kind
  of JInt: l.palette.look(n.get_int, FullLevel)
  of JString:
    if n.get_str == "off": "000000" else: fail("unknown colour '" & n.get_str & "'")
  of JObject: l.palette.look(n{"colour"}.get_int(colour), n{"level"}.get_int(level))
  else: fail("a colour is a palette number, \"off\" or {colour, level}")

proc palette_pick(l: var Lowering, n: JsonNode): JsonNode =
  ## {"palette": x}: palette colour x (1 is the first), wrapping round the
  ## palette, at full brightness: a colour from a number (a note, a memory).
  var xs = new_jarray()
  for k in 1 .. l.palette.count: xs.add %l.palette.look(k, FullLevel)
  if xs.len == 0: xs.add %"000000"
  %*{"pick": {"sub": [l.lower_expr(n), 1]}, "from": xs}

proc colour_expr(l: var Lowering, n: JsonNode): JsonNode =
  ## A v0.2 colour expression whose colours are palette numbers (full
  ## brightness), "off", {"colour", "level"} or {"palette": number}.
  if n == nil: return nil
  if n.kind == JObject and n.len == 1 and n{"palette"} != nil: return l.palette_pick(n["palette"])
  case n.kind
  of JInt: result = %l.shade_text(n, 0, FullLevel)
  of JString: result = (if n.get_str == "off": %"000000" else: n)   # (a hex colour, as v0.2)
  of JObject:
    if n{"colour"} != nil and n{"cond"} == nil and n{"match"} == nil:
      result = %l.shade_text(n, 0, FullLevel)
    elif n{"cond"} != nil:
      var cs = new_jarray()
      for c in n["cond"]:
        cs.add %*{"when": l.lower_expr(c["when"]), "then": l.colour_expr(c["then"])}
      result = %*{"cond": cs}
      if n{"else"} != nil: result["else"] = l.colour_expr(n["else"])
    elif n{"match"} != nil:
      var cs = new_jobject()
      for k, v in n{"cases"}.get_fields: cs[k] = l.colour_expr(v)
      result = %*{"match": l.lower_expr(n["match"]), "cases": cs}
      if n{"else"} != nil: result["else"] = l.colour_expr(n["else"])
    else: result = l.lower_expr(n)
  else: result = n

# --- actions --------------------------------------------------------------------

proc lower_actions(l: var Lowering, acts: JsonNode): JsonNode

proc hidden_state(l: var Lowering, what: string, decl: JsonNode): string =
  inc l.hidden
  result = (if l.ctl != "": l.ctl else: "doc") & "." & what & "." & $l.hidden
  decl["id"] = %result
  l.states.add decl

proc has_cc(oo: JsonNode): bool = oo != nil and oo{"cc"} != nil

proc middle*(lo, hi: int): int = (lo + hi + 1) div 2
  ## Where the encoder starts on a knob the pedal doesn't know: 64 on 0..127.

proc turn(l: Lowering, gid: string, on: JsonNode): seq[JsonNode] =
  ## Turn gear on or off: its binding sends its CC (with the on/off value, if
  ## it has one) and its own messages, and remembers it (`lower_gear`).
  @[%*{"op": "effect", "ref": gid, "on": on}]

proc pick_literal(l: var Lowering, gid: string, oid: string, where: string, send = true): seq[JsonNode] =
  ## Choose an option. `send` false: the pedal only remembers it (the gear
  ## changed by itself, or a reset that shouldn't reach the rig).
  let g = l.gear_of(gid, where)
  let o = find_option(g, oid)
  if o == nil: fail(where & ": gear '" & gid & "' has no option '" & oid & "'")
  if has_radio(g) and send: result.add %*{"op": "select", "group": radio_id(gid), "value": oid}
  else: result.add %*{"op": "set", "target": option_state(gid), "value": oid}
  if send: result.add option_sends(g, o)

proc pick_expr(l: var Lowering, gid: string, value: JsonNode, where: string, send = true): seq[JsonNode] =
  let g = l.gear_of(gid, where)
  if has_radio(g) and send: result.add %*{"op": "select", "group": radio_id(gid), "value": value}
  else: result.add %*{"op": "set", "target": option_state(gid), "value": value}
  if not send: return
  var cases = new_jobject()
  for o in g{"options", "list"}.get_elems:
    let s = option_sends(g, o)
    if s.len > 0: cases[o["id"].get_str] = %s
  if cases.len > 0:
    result.add %*{"op": "match", "value": {"get": option_state(gid)}, "cases": cases}

proc step_option(l: var Lowering, gid: string, by: int, where: string): seq[JsonNode] =
  ## next / prev: whichever option is current, pick its neighbour (wrapping).
  let g = l.gear_of(gid, where)
  let ids = option_ids(g)
  if ids.len == 0: fail(where & ": gear '" & gid & "' has no options")
  var cases = new_jobject()
  for i, id in ids:
    cases[id] = %l.pick_literal(gid, ids[(i + by + ids.len) mod ids.len], where)
  @[%*{"op": "match", "value": {"get": option_state(gid)}, "cases": cases}]

proc do_action(l: var Lowering, gid, aid: string, where: string, track_release: bool): seq[JsonNode] =
  let g = l.gear_of(gid, where)
  let a = find_action(g, aid)
  if a == nil: fail(where & ": gear '" & gid & "' has no action '" & aid & "'")
  result = sends(g, a{"send"})
  if a{"release"} != nil and a["release"].len > 0:
    if track_release and l.ctl != "":
      # The release belongs to the control that did the action, and only to
      # a press that did it (a press may take another branch).
      let s = l.hidden_state("did_" & gid & "_" & aid, %*{"type": "bool", "default": false})
      result.add %*{"op": "set", "target": s, "value": true}
      var then = sends(g, a["release"])
      then.add %*{"op": "set", "target": s, "value": false}
      l.release_extra.add %*{"op": "if", "cond": {"get": s}, "then": then}
    else:
      result.add sends(g, a["release"])

proc apply_group(l: var Lowering, id: string, where: string): seq[JsonNode] =
  ## Everything the group lists is sent, even what's already so (gear can
  ## drift from what the pedal remembers). A memory it lists is set.
  if id notin l.groups: fail(where & ": no group '" & id & "'")
  for gid, s in l.groups[id]{"sets"}.get_fields:
    if gid in l.memories:
      if s{"value"} == nil: fail("group '" & id & "': memory '" & gid & "' needs a value")
      result.add %*{"op": "set", "target": gid, "value": s["value"]}
      continue
    let g = l.gear_of(gid, where & " (group " & id & ")")
    if s{"option"} != nil: result.add l.pick_literal(gid, s["option"].get_str, where)
    if s{"on"} != nil:
      if g{"on_off"} == nil: fail("group '" & id & "' turns '" & gid & "' on or off, but it has no on/off")
      result.add l.turn(gid, s["on"])
    for k, v in s{"knobs"}.get_fields:
      let kn = find_knob(g, k)
      if kn == nil: fail("group '" & id & "': gear '" & gid & "' has no knob '" & k & "'")
      result.add %*{"op": "set", "target": knob_state(gid, k), "value": v.get_int}
      result.add %*{"op": "send", "midi": message(g, %*{"cc": kn["cc"].get_int, "value": v.get_int})}
    if s{"action"} != nil: result.add l.do_action(gid, s["action"].get_str, where, false)

proc clear_group(l: var Lowering, id: string, where: string): seq[JsonNode] =
  if id notin l.groups: fail(where & ": no group '" & id & "'")
  for gid, s in l.groups[id]{"sets"}.get_fields:
    if gid in l.memories:
      if s{"value"}.kind == JBool and s["value"].get_bool:
        result.add %*{"op": "set", "target": gid, "value": false}
    elif s{"on"}.get_bool(false): result.add l.turn(gid, %false)

proc lower_action(l: var Lowering, a: JsonNode): seq[JsonNode] =
  let op = a{"op"}.get_str
  let where = (if l.ctl != "": l.ctl else: "document") & ": " & op
  case op
  of "turn":
    let g = a["gear"].get_str
    if l.gear_of(g, where){"on_off"} == nil: fail(where & ": gear '" & g & "' has no on/off")
    result.add l.turn(g, l.lower_expr(a["on"]))
  of "toggle":
    if a{"gear"} != nil:
      let g = a["gear"].get_str
      if l.gear_of(g, where){"on_off"} == nil: fail(where & ": gear '" & g & "' has no on/off")
      result.add %*{"op": "toggle", "target": on_state(g)}
      result.add l.turn(g, %*{"get": on_state(g)})
    else: result.add a
  of "pick":
    let v = a["option"]
    let send = a{"send"}.get_bool(true)
    if v.kind == JString: result.add l.pick_literal(a["gear"].get_str, v.get_str, where, send)
    else: result.add l.pick_expr(a["gear"].get_str, l.lower_expr(v), where, send)
  of "next", "prev":
    if a{"target"} != nil:
      # a memory's list: the next / previous value, wrapping
      let m = a["target"].get_str
      let d = l.memories.get_or_default(m, nil)
      if d == nil or d{"type"}.get_str != "enum": fail(where & ": '" & m & "' isn't a memory with a list")
      if op == "next": result.add %*{"op": "cycle", "target": m}
      else:
        let vs = d["values"].get_elems
        var cases = new_jobject()
        for i, v in vs: cases[v.get_str] = %*[{"op": "set", "target": m, "value": vs[(i + vs.len - 1) mod vs.len]}]
        result.add %*{"op": "match", "value": {"get": m}, "cases": cases}
    else: result.add l.step_option(a["gear"].get_str, (if op == "next": 1 else: -1), where)
  of "knob":
    let gid = a["gear"].get_str
    let g = l.gear_of(gid, where)
    let kn = find_knob(g, a["knob"].get_str)
    if kn == nil: fail(where & ": gear '" & gid & "' has no knob '" & a["knob"].get_str & "'")
    let s = knob_state(gid, a["knob"].get_str)
    result.add %*{"op": "set", "target": s, "value": l.lower_expr(a["value"])}
    var m = message(g, %*{"cc": kn["cc"].get_int})
    m["value"] = %*{"get": s}
    result.add %*{"op": "send", "midi": m}
  of "trigger": result.add l.do_action(a["gear"].get_str, a["action"].get_str, where, true)
  of "page":
    if a["to"].kind != JString:
      # a page from a value (a memory holding page ids)
      if l.pages.len >= 2: result.add %*{"op": "set", "target": PageState, "value": l.lower_expr(a["to"])}
      return
    let to = a["to"].get_str
    if l.pages.len < 2:
      if to notin ["next", "prev"] and to notin l.pages: fail(where & ": no page '" & to & "'")
      return                                         # one page: nowhere to go
    case to
    of "next": result.add %*{"op": "cycle", "target": PageState}
    of "prev":
      var cases = new_jobject()
      for i, p in l.pages: cases[p] = %*[{"op": "set", "target": PageState, "value": l.pages[(i + l.pages.len - 1) mod l.pages.len]}]
      result.add %*{"op": "match", "value": {"get": PageState}, "cases": cases}
    else:
      if to notin l.pages: fail(where & ": no page '" & to & "'")
      result.add %*{"op": "set", "target": PageState, "value": to}
  of "apply": result.add l.apply_group(a["group"].get_str, where)
  of "clear": result.add l.clear_group(a["group"].get_str, where)
  of "cycle":
    if a{"groups"} == nil:
      result.add a                                   # a memory's enum
    else:
      # Apply the next group in the list; 0 = none applied yet.
      let gs = a["groups"].get_elems
      if gs.len == 0: return
      let s = l.hidden_state("cycle", %*{"type": "int", "min": 0, "max": gs.len, "default": 0})
      var cases = new_jobject()
      for k in 0 .. gs.len:
        let nxt = k mod gs.len                       # index of the group to apply now
        var body = @[%*{"op": "set", "target": s, "value": nxt + 1}]
        body.add l.apply_group(gs[nxt].get_str, where)
        cases[$k] = %body
      result.add %*{"op": "match", "value": {"get": s}, "cases": cases}
  of "if":
    var x = %*{"op": "if", "cond": l.lower_expr(a["cond"]), "then": l.lower_actions(a["then"])}
    if a{"else"} != nil: x["else"] = l.lower_actions(a["else"])
    result.add x
  of "match":
    var cases = new_jobject()
    for k, v in a["cases"].pairs: cases[k] = l.lower_actions(v)
    var x = %*{"op": "match", "value": l.lower_expr(a["value"]), "cases": cases}
    if a{"else"} != nil: x["else"] = l.lower_actions(a["else"])
    result.add x
  of "after":
    var x = a.copy
    x["do"] = l.lower_actions(a["do"])
    result.add x
  of "light":
    # {"switch": n, "colour": c, "level"?: l}: light a switch so, above its
    # own light, until a clear_lights or a restart
    if a{"switch"} == nil: fail(where & ": which switch?")
    let c = a{"colour"}
    var col: JsonNode
    if c == nil: fail(where & ": which colour?")
    elif c.kind == JInt: col = %l.palette.look(c.get_int, FullLevel)
    elif c.kind == JString and c.get_str == "off": col = %"000000"
    elif c.kind == JObject and c{"palette"} != nil: col = l.palette_pick(c["palette"])
    else: fail(where & ": a colour is a palette number, \"off\" or {\"palette\": number}")
    var x = %*{"op": "set_light", "switch": l.lower_expr(a["switch"]), "color": col,
               "level": (if a{"level"} != nil: l.lower_expr(a["level"]) else: %FullLevel)}
    result.add x
  of "clear_lights":
    var x = %*{"op": "clear_lights"}
    if a{"switch"} != nil: x["switch"] = l.lower_expr(a["switch"])
    result.add x
  of "start":
    # start (or restart) one of the document's timers
    let id = a{"timer"}.get_str
    if id notin l.timers: fail(where & ": no timer '" & id & "'")
    let ms = if a{"ms"} != nil: a["ms"] else: l.timers[id]{"ms"}
    if ms == nil or ms.kind != JInt: fail(where & ": timer '" & id & "' needs ms")
    result.add %*{"op": "after", "timer": id, "ms": ms}
  of "stop":
    let id = a{"timer"}.get_str
    if id notin l.timers: fail(where & ": no timer '" & id & "'")
    result.add %*{"op": "cancel", "timer": id}
  of "set", "send", "cancel", "store", "recall":
    if a{"op"}.get_str == "set" and a{"pedal"} != nil:
      # {"op": "set", "pedal": "brightness", "value": v}: the brightness the
      # pedal shows, until its own setting changes (the only one a step sets)
      if a["pedal"].get_str != "brightness": fail(where & ": a step can set the pedal's brightness, nothing else of it")
      if a{"value"} == nil: fail(where & ": set the brightness to what?")
      result.add %*{"op": "set_brightness", "value": l.lower_expr(a["value"])}
      return
    var x = a.copy
    for k in ["value", "slot"]:
      if x{k} != nil: x[k] = l.lower_expr(x[k])
    result.add x
  else:
    fail(where & ": unknown action")

proc lower_actions(l: var Lowering, acts: JsonNode): JsonNode =
  result = new_jarray()
  for a in acts.get_elems:
    for x in l.lower_action(a): result.add x

# --- controls -------------------------------------------------------------------

proc control_id(c: JsonNode): string =
  if c{"id"} != nil: return c["id"].get_str
  case c["kind"].get_str
  of "switch": "sw" & $c["index"].get_int
  of "expression": "exp" & $c["index"].get_int
  of "encoder": "enc"
  else: fail("unknown control kind '" & c["kind"].get_str & "'")

proc lit_unlit(l: var Lowering, when_expr, x: JsonNode, id: string): JsonNode =
  ## Lit while `when_expr`: `x`'s colour at its `level` (full), else unlit
  ## as its `unlit` says (the same colour at the rig's unlit brightness).
  if x{"lit"} != nil or (x{"unlit"} != nil and x["unlit"].kind == JInt):
    fail(id & ": a light has a colour (and level, unlit), not lit/unlit numbers")
  let colour = x{"colour"}.get_int(0)
  let lit = l.palette.look(colour, x{"level"}.get_int(FullLevel))
  let unlit = l.shade_text(x{"unlit"}, colour, l.unlit)
  %*{"cond": [{"when": when_expr, "then": lit}], "else": unlit}

proc lower_light(l: var Lowering, c, light: JsonNode, id: string): (JsonNode, JsonNode) =
  ## The light as a v0.2 colour expression, and a label expression if it has labels.
  if light.kind == JInt or light.kind == JString:   # always this colour (or "off")
    return (%l.shade_text(light, 0, FullLevel), nil)
  if light.kind != JObject: fail(id & ": a light is a colour or an object")
  if light{"while"}.get_str == "down":
    return (l.lit_unlit(%*{"ctl": id, "prop": "down"}, light, id), nil)
  if light{"when"} != nil:
    return (l.lit_unlit(l.lower_expr(light["when"]), light, id), nil)
  if light{"by"} != nil:
    let gid = light["by"]{"option"}.get_str
    discard l.gear_of(gid, id & "/light")
    var cs = new_jobject()
    for k, v in light{"colours"}.get_fields:    # a colour, or lit while a condition holds
      cs[k] = if v.kind == JObject and v{"when"} != nil: l.lit_unlit(l.lower_expr(v["when"]), v, id)
              else: %l.shade_text(v, 0, FullLevel)
    let other = if light{"else"} == nil: %"000000" else: %l.shade_text(light["else"], 0, FullLevel)
    var col = %*{"match": {"get": option_state(gid)}, "cases": cs, "else": other}
    var lab: JsonNode = nil
    if light{"labels"} != nil:
      var ls = new_jobject()
      for k, v in light["labels"].pairs: ls[k] = v
      lab = %*{"match": {"get": option_state(gid)}, "cases": ls, "else": ""}
    return (col, lab)
  if light{"colour"} != nil:                  # always this colour, at its level
    return (%l.shade_text(light, 0, FullLevel), nil)
  fail(id & ": a light needs when, by, while or a colour")

proc lower_control(l: var Lowering, c: JsonNode): JsonNode =
  let id = control_id(c)
  l.ctl = id
  l.release_extra = @[]
  for k in ["name", "short"]:
    if c.has_key(k): fail(id & ": controls have no " & k & " (a switch has a `label`)")
  result = %*{"id": id, "kind": c["kind"].get_str}
  if c{"index"} != nil: result["index"] = c["index"]
  var on = new_jobject()
  let kind = c["kind"].get_str
  # An expression pedal's range: heel to toe is [lo, hi] (either way round),
  # its position scaled over it wherever `change` reads it.
  var lo, hi = -1
  if kind == "expression" and c{"range"} != nil:
    let r = c["range"]
    if r.kind != JArray or r.len != 2 or r[0].kind != JInt or r[1].kind != JInt:
      fail(id & ": a range is [min, max]")
    lo = r[0].get_int.clamp(0, 127)
    hi = r[1].get_int.clamp(0, 127)
    if lo == 0 and hi == 127: lo = -1
  proc scaled(n: JsonNode): JsonNode =
    if n.kind == JObject and n == %*{"input": "position"}: return %*{"scale": [n, lo, hi]}
    case n.kind
    of JObject:
      result = new_jobject()
      for k, v in n.pairs: result[k] = scaled(v)
    of JArray:
      result = new_jarray()
      for v in n: result.add scaled(v)
    else: result = n
  # Held for a time (`held`, switches): timers the press starts and letting
  # go stops, each running its steps if it gets there. Made first, so "held
  # at least" conditions (`{"held": ms}`) in any list find them.
  l.held = @[]
  let held = c{"on"}{"held"}.get_elems
  if held.len > 0 and kind != "switch": fail(id & ": only a switch has held lists")
  for h in held:
    let ms = h{"ms"}.get_int(l.hold_ms)
    if ms < 0: fail(id & ": a hold can't be negative")
    l.held.add (ms, id & ".held." & $l.held.len, new_jarray())
  for ev, acts in c{"on"}.get_fields:
    if ev == "held": continue
    # the encoder's push is v0.2's click
    let steps = if ev == "change" and lo >= 0: scaled(acts) else: acts
    on[if kind == "encoder" and ev == "press": "click" else: ev] = l.lower_actions(steps)
  if kind == "encoder":
    case c{"turn"}.get_str("")
    of "page":
      if l.pages.len > 1:
        # turning goes to the next or previous page, stopping at the ends
        var cases = new_jobject()
        for i, p in l.pages:
          var steps = new_jarray()
          if i + 1 < l.pages.len:
            steps.add %*{"op": "if", "cond": {"gt": [{"input": "rotate"}, 0]},
                         "then": [{"op": "set", "target": PageState, "value": l.pages[i + 1]}]}
          if i > 0:
            steps.add %*{"op": "if", "cond": {"lt": [{"input": "rotate"}, 0]},
                         "then": [{"op": "set", "target": PageState, "value": l.pages[i - 1]}]}
          cases[p] = steps
        on["rotate"] = %*[{"op": "match", "value": {"get": PageState}, "cases": cases}]
    of "midi":
      if c{"knob"} != nil:
        let gid = c["knob"]["gear"].get_str
        let g = l.gear_of(gid, id & "/knob")
        let kn = find_knob(g, c["knob"]["knob"].get_str)
        if kn == nil: fail(id & ": gear '" & gid & "' has no knob '" & c["knob"]["knob"].get_str & "'")
        let ks = knob_state(gid, kn["id"].get_str)
        var m = message(g, %*{"cc": kn["cc"].get_int})
        if c{"relative"}.get_bool(false):
          # each turn as a relative CC (two's complement: 1 up, 127 down),
          # from wherever the gear's knob is: the pedal remembers nothing
          m["value"] = %*{"cond": [{"when": {"gt": [{"input": "rotate"}, 0]}, "then": {"input": "rotate"}}],
                          "else": {"add": [128, {"input": "rotate"}]}}
          on["rotate"] = %*[{"op": "send", "midi": m}]
        else:
          let lo = c{"range"}{0}.get_int(0)
          let hi = c{"range"}{1}.get_int(127)
          m["value"] = %*{"get": ks}
          # from where the knob is (the middle of the range, rounding up,
          # until it's known), by the turn
          on["rotate"] = %*[
            {"op": "set", "target": ks, "value": {"cond": [{"when": {"lt": [{"get": ks}, 0]},
                                                          "then": {"add": [middle(lo, hi), {"input": "rotate"}]}}],
                                                 "else": {"add": [{"get": ks}, {"input": "rotate"}]}}},
            {"op": "if", "cond": {"lt": [{"get": ks}, lo]}, "then": [{"op": "set", "target": ks, "value": lo}]},
            {"op": "if", "cond": {"gt": [{"get": ks}, hi]}, "then": [{"op": "set", "target": ks, "value": hi}]},
            {"op": "send", "midi": m}]
    else: discard
  for k, h in held: l.held[k].body = l.lower_actions(h{"do"})
  if l.release_extra.len > 0:
    var rel = if on{"release"} != nil: on["release"] else: new_jarray()
    for x in l.release_extra: rel.add x
    on["release"] = rel
  if l.held.len > 0:
    var press = if on{"press"} != nil: on["press"] else: new_jarray()
    var rel = if on{"release"} != nil: on["release"] else: new_jarray()
    for h in l.held:
      press.add %*{"op": "after", "timer": h.timer, "ms": h.ms, "do": h.body}
      rel.add %*{"op": "cancel", "timer": h.timer}
    on["press"] = press
    on["release"] = rel
  if on.len > 0: result["on"] = on
  var label: JsonNode = nil
  if c{"light"} != nil:
    let (col, lab) = l.lower_light(c, c["light"], id)
    result["color"] = col
    label = lab
  if c{"color"} != nil: result["color"] = l.colour_expr(c["color"])
  if c{"blink"} != nil: result["blink"] = l.lower_expr(c["blink"])
  if c{"label"} != nil: label = l.lower_expr(c["label"])
  if label == nil and c["kind"].get_str == "switch": label = %""
  if label != nil: result["label"] = label
  if c["kind"].get_str == "expression":
    result["exp_mode"] = %(if on{"change"} == nil and on{"press"} != nil: "toggle" else: "continuous")
  if c{"edit_knobs"} != nil:
    var ps = new_jarray()
    for e in c["edit_knobs"]:
      let gid = e["gear"].get_str
      let g = l.gear_of(gid, id & "/edit_knobs")
      let kn = find_knob(g, e["knob"].get_str)
      if kn == nil: fail(id & "/edit_knobs: gear '" & gid & "' has no knob '" & e["knob"].get_str & "'")
      ps.add %*{"id": kn["id"], "label": kn{"name"}.get_str(kn["id"].get_str),
                "midi": routed(g, %*{"type": "cc", "channel": g{"channel"}.get_int(1), "cc": kn["cc"].get_int}),
                "min": 0, "max": 127, "default": 64}
    result["params"] = ps
  l.ctl = ""

proc slot_key(c: JsonNode): string =
  c["kind"].get_str & ":" & $c{"index"}.get_int(0)

proc by_page(cases: seq[(string, JsonNode)], none: JsonNode): JsonNode =
  ## A value that depends on the page: each page's, or `none` on a page without one.
  var cs = new_jobject()
  for (p, v) in cases:
    if v != nil: cs[p] = v
  if cs.len == 0: return nil
  %*{"match": {"get": PageState}, "cases": cs, "else": none}

proc lower_slot(l: var Lowering, cs: seq[JsonNode]): JsonNode =
  ## One pedal control from its per-page versions (each with a `page`).
  var low: seq[(string, JsonNode)]
  for c in cs:
    let p = c["page"].get_str
    if p notin l.pages: fail(control_id(c) & ": no page '" & p & "'")
    low.add (p, l.lower_control(c))
  let id = low[0][1]["id"].get_str
  result = %*{"id": id, "kind": low[0][1]["kind"], "index": low[0][1]{"index"}}
  var events: seq[string]
  for (_, x) in low:
    for ev, _ in x{"on"}.get_fields:
      if ev notin events: events.add ev
  var on = new_jobject()
  let pressed_on = id & ".pressed_on"
  let needs_press_page = "release" in events
  if needs_press_page:
    # a release belongs to the page the press happened on, even if the press changed it
    l.states.add %*{"id": pressed_on, "type": "enum", "values": l.pages, "default": l.pages[0]}
    if "press" notin events: events.insert("press", 0)
  for ev in events:
    var cases = new_jobject()
    for (p, x) in low:
      if x{"on"}{ev} != nil: cases[p] = x["on"][ev]
    let on_page = if ev == "release": pressed_on else: PageState
    var acts = new_jarray()
    if ev == "press" and needs_press_page:
      acts.add %*{"op": "set", "target": pressed_on, "value": {"get": PageState}}
    if cases.len > 0: acts.add %*{"op": "match", "value": {"get": on_page}, "cases": cases}
    on[ev] = acts
  if on.len > 0: result["on"] = on
  var cols, labels, blinks: seq[(string, JsonNode)]
  for (p, x) in low:
    cols.add (p, x{"color"}); labels.add (p, x{"label"}); blinks.add (p, x{"blink"})
  let col = by_page(cols, %"000000")
  if col != nil: result["color"] = col
  let lab = by_page(labels, %"")
  if lab != nil: result["label"] = lab
  let bl = by_page(blinks, %false)
  if bl != nil: result["blink"] = bl
  if result["kind"].get_str == "expression":
    result["exp_mode"] = %(if "change" in events: "continuous" else: "toggle")
  for (_, x) in low:          # one set of knobs to edit: the first page's that has any
    if x{"params"} != nil:
      result["params"] = x["params"]
      break

# --- the document ---------------------------------------------------------------

proc lower_gear(l: var Lowering) =
  for gid, g in l.gear.pairs:
    if '.' in gid: fail("gear id '" & gid & "' can't contain '.'")
    if g{"channel"} == nil: fail("gear '" & gid & "' needs a channel")
    if g{"output"} != nil and g["output"].get_str notin ["usb", "din", "both"]:
      fail("gear '" & gid & "': output is \"usb\", \"din\" or \"both\"")
    let start = g{"start"}
    if g{"on_off"} != nil:
      # A binding for all on/off gear: turning it, however it's turned (a
      # step, a group, a snapshot recalled), sends its CC if it has one and
      # its own messages.
      let oo = g["on_off"]
      var b = %*{"on_value": oo{"on"}.get_int(127), "off_value": oo{"off"}.get_int(0),
                 "state": on_state(gid)}
      if oo.has_cc:
        b["bypass"] = routed(g, %*{"type": "cc", "channel": g["channel"].get_int, "cc": oo["cc"].get_int})
      let son = sends(g, oo{"send_on"})
      let soff = sends(g, oo{"send_off"})
      if son.len > 0: b["send_on"] = %son
      if soff.len > 0: b["send_off"] = %soff
      l.bindings[gid] = b
      l.states.add %*{"id": on_state(gid), "type": "bool", "default": start{"on"}.get_bool(false)}
    let ids = option_ids(g)
    if ids.len > 0:
      var seen: HashSet[string]
      for id in ids:
        if id in seen: fail("gear '" & gid & "': option '" & id & "' twice")
        seen.incl id
      let def = start{"option"}.get_str(ids[0])
      if def notin ids: fail("gear '" & gid & "': start option '" & def & "' isn't one of its options")
      l.states.add %*{"id": option_state(gid), "type": "enum", "values": ids, "default": def}
      if has_radio(g):
        var members = new_jobject()
        for o in g["options"]["list"]:
          if o{"turns_on"} != nil:
            let t = o["turns_on"].get_str
            if t notin l.gear or l.gear[t]{"on_off"} == nil:
              fail("gear '" & gid & "': option '" & o["id"].get_str & "' turns on '" & t & "', which has no on/off")
            members[o["id"].get_str] = %t
        l.radio.add %*{"id": radio_id(gid), "kind": "radio", "state": option_state(gid),
                       "min_active": 1, "max_active": 1, "members": members}
    for k, v in start{"knobs"}.get_fields:
      if find_knob(g, k) == nil: fail("gear '" & gid & "': start knob '" & k & "' isn't one of its knobs")
      if v.kind != JInt or v.get_int notin 0 .. 127: fail("gear '" & gid & "': start knob '" & k & "' is 0..127")
    for k in g{"knobs"}.get_elems:
      let kid = k["id"].get_str
      l.states.add %*{"id": knob_state(gid, kid), "type": "int", "min": -1, "max": 127,
                      "default": start{"knobs"}{kid}.get_int(-1)}

proc follows_handlers(l: Lowering): seq[JsonNode] =
  ## Gear that `follows`: what it sends the pedal (its on/off CC with the on
  ## or off value, an option's PC or CC value, a knob's CC) updates the
  ## pedal's memory of it, sending nothing (FIRMWARE-CHANGES 7).
  for gid, g in l.gear.pairs:
    if not g{"follows"}.get_bool(false): continue
    let ch = g["channel"].get_int
    var cc_cases = new_jarray()
    let oo = g{"on_off"}
    if oo.has_cc:
      let s = on_state(gid)
      cc_cases.add %*{"match": oo["cc"].get_int, "do": [
        {"op": "if", "cond": {"eq": [{"input": "value"}, oo{"on"}.get_int(127)]},
         "then": [{"op": "set", "target": s, "value": true}],
         "else": [{"op": "if", "cond": {"eq": [{"input": "value"}, oo{"off"}.get_int(0)]},
                   "then": [{"op": "set", "target": s, "value": false}]}]}]}
    for k in g{"knobs"}.get_elems:
      if k{"cc"} == nil: continue
      let c = %*{"match": k["cc"].get_int,
                 "do": [{"op": "set", "target": knob_state(gid, k["id"].get_str), "value": {"input": "value"}}]}
      if k{"channel"} != nil and k["channel"].get_int != ch:    # a knob on a channel of its own
        result.add %*{"event": "cc", "channel": k["channel"].get_int, "cases": [c]}
      else: cc_cases.add c
    let how = g{"options", "send"}
    if how != nil:
      var picks = new_jarray()
      for o in g{"options", "list"}.get_elems:
        if o{"value"} == nil: continue
        picks.add %*{"op": "if", "cond": {"eq": [{"input": "value"}, o["value"].get_int]},
                     "then": [{"op": "set", "target": option_state(gid), "value": o["id"].get_str}]}
      if how.kind == JString and how.get_str == "pc":
        var pc_cases = new_jarray()
        for o in g{"options", "list"}.get_elems:
          if o{"value"} != nil:
            pc_cases.add %*{"match": o["value"].get_int,
                            "do": [{"op": "set", "target": option_state(gid), "value": o["id"].get_str}]}
        if pc_cases.len > 0: result.add %*{"event": "pc", "channel": ch, "cases": pc_cases}
      elif how.kind == JObject and how{"cc"} != nil and picks.len > 0:
        cc_cases.add %*{"match": how["cc"].get_int, "do": picks}
    if cc_cases.len > 0: result.add %*{"event": "cc", "channel": ch, "cases": cc_cases}

proc status_of(l: var Lowering, doc: JsonNode): JsonNode =
  ## What the pedal's status says (FIRMWARE-CHANGES 16, 18): the page and its
  ## name, the groups marked `show` with when the rig is in each, and every
  ## knob's name by its message, for "Delay Mix 64" when a knob moves.
  result = new_jobject()
  if l.pages.len > 1:
    var names = new_jarray()
    for p in doc{"pages"}.get_elems: names.add %p{"name"}.get_str(p["id"].get_str)
    result["page"] = %PageState
    result["page_names"] = names
  var shown = new_jarray()
  for id, g in l.groups:
    if g{"show"}.get_bool(false):
      shown.add %*{"name": g{"name"}.get_str(id), "when": l.group_cond(id)}
  if shown.len > 0: result["groups"] = shown
  var knobs = new_jarray()
  for id, g in l.gear:
    for k in g{"knobs"}.get_elems:
      if k{"cc"} == nil: continue
      let gname = g{"name"}.get_str(id)
      let kname = k{"name"}.get_str(k{"id"}.get_str)
      knobs.add %*{"channel": k{"channel"}.get_int(g{"channel"}.get_int(1)), "cc": k["cc"].get_int,
                   "name": (if kname == "": gname else: gname & " " & kname)}
  if knobs.len > 0: result["knobs"] = knobs
  if result.len == 0: result = nil

proc lower*(doc: JsonNode): JsonNode =
  ## A v1 document as a v0.2 tree. Raises LowerError on anything that names
  ## what isn't there.
  if doc{"icapn"}.get_int(0) != 1: fail("not a v1 document (\"icapn\": 1)")
  var l = Lowering(doc: doc, bindings: new_jobject(), palette: doc_palette(doc), unlit: rig_unlit(doc),
                   hold_ms: doc{"hold_ms"}.get_int(DefaultHoldMs))
  for id, g in doc{"gear"}.get_fields: l.gear[id] = g
  for id, g in doc{"groups"}.get_fields:
    if id in l.gear: fail("'" & id & "' is both gear and a group")
    l.groups[id] = g
  l.lower_gear()
  for d in doc{"state"}.get_elems:
    if d{"id"}.get_str in l.gear or d{"id"}.get_str in l.groups:
      fail("state '" & d["id"].get_str & "' has a gear or group's id")
    if d{"id"}.get_str in l.memories: fail("state '" & d["id"].get_str & "' twice")
    l.memories[d["id"].get_str] = d
    var x = d.copy
    for k in ["name", "names"]:            # the editor's: the pedal has ids
      if x{k} != nil: x.delete k
    l.states.add x
  for t in doc{"timers"}.get_elems:
    let id = t{"id"}.get_str
    if id == "" or '.' in id: fail("timer '" & id & "': an id without '.'")
    if id in l.timers: fail("timer '" & id & "' twice")
    l.timers[id] = t
  for p in doc{"pages"}.get_elems:
    let pid = p["id"].get_str
    if pid in l.pages: fail("page '" & pid & "' twice")
    l.pages.add pid
  if l.pages.len > 1:
    # the pedal starts on the first page
    l.states.add %*{"id": PageState, "type": "enum", "values": l.pages, "default": l.pages[0]}
  # controls by slot (kind and index), in order; a slot is one control, or one per page
  var slots: seq[(string, seq[JsonNode])]
  for c in doc{"controls"}.get_elems:
    let k = slot_key(c)
    var found = false
    for s in slots.mitems:
      if s[0] == k:
        s[1].add c
        found = true
    if not found: slots.add (k, @[c])
  var controls = new_jarray()
  for (k, cs) in slots:
    let paged = cs.filter_it(it{"page"} != nil)
    if l.pages.len < 2:
      if cs.len > 1: fail(k & ": more than one control for it, and the pedal has one page")
      controls.add l.lower_control(cs[0])
    elif paged.len == 0:
      if cs.len > 1: fail(k & ": more than one control for it")
      controls.add l.lower_control(cs[0])
    else:
      if paged.len != cs.len: fail(k & ": the same on every page, and also on some pages")
      controls.add l.lower_slot(cs)
  var on_midi = new_jarray()
  for h in l.follows_handlers: on_midi.add h        # what gear says about itself comes first
  for h in doc{"on_midi"}.get_elems:
    var x = h.copy
    var cases = new_jarray()
    for cs in h{"cases"}.get_elems:
      var y = cs.copy
      y["do"] = l.lower_actions(cs["do"])
      cases.add y
    x["cases"] = cases
    on_midi.add x
  # The document's start steps: once, when the pedal starts.
  l.ctl = ""
  l.release_extra = @[]
  let start = l.lower_actions(doc{"start"})
  let touched = l.lower_actions(doc{"touched"})
  let power_changed = l.lower_actions(doc{"power_changed"})
  var timers = new_jarray()
  for id, t in l.timers: timers.add %*{"id": id, "do": l.lower_actions(t{"do"})}
  result = %*{"icapn_dsl": "0.2", "device": {"name": doc{"name"}.get_str("iCap'n")}}
  if l.bindings.len > 0: result["bindings"] = l.bindings
  if l.states.len > 0: result["state"] = %l.states
  if l.radio.len > 0: result["groups"] = %l.radio
  if doc{"edit_knobs"} != nil:
    result["param_edit"] = %*{"enabled": true, "enter": "hold",
                              "hold_ms": doc["edit_knobs"]{"hold_ms"}.get_int(2000)}
  result["controls"] = controls
  if on_midi.len > 0: result["on_midi"] = on_midi
  if start.len > 0: result["start"] = start
  if touched.len > 0: result["touched"] = touched
  if power_changed.len > 0: result["power_changed"] = power_changed
  if timers.len > 0: result["timers"] = timers
  let status = l.status_of(doc)
  if status != nil: result["status"] = status
  if doc{"snapshots"} != nil:
    var snaps = new_jarray()
    for sn in doc["snapshots"]:
      var ss = new_jarray()
      for g in sn{"gear"}.get_elems:
        let gid = g.get_str
        let gd = l.gear_of(gid, "snapshots/" & sn{"id"}.get_str)
        if gd{"on_off"} != nil: ss.add %on_state(gid)
        if gd{"options"} != nil: ss.add %option_state(gid)
      for s in sn{"state"}.get_elems: ss.add s
      snaps.add %*{"id": sn["id"], "states": ss, "slots": sn{"slots"}.get_int(1),
                   "persist": sn{"persist"}.get_bool(false)}
    result["snapshots"] = snaps
