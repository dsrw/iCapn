## Schema v1 (dsl/SCHEMA-V1.md) lowered to the v0.2 tree the compiler and the
## reference engine run. Gear becomes bindings and states the document no
## longer declares: an on/off is a binding mirroring a bool, options are an
## enum (a radio group when an option turns other gear on), a knob is an int
## that is -1 until sent. Actions and expressions that name gear become the
## v0.2 actions on those, and groups become the action lists that apply them.
## Nothing here sends MIDI by itself; it only rewrites the tree.

import std/[json, tables, sets]

type
  LowerError* = object of CatchableError

  Lowering = object
    doc: JsonNode
    gear: OrderedTable[string, JsonNode]
    groups: OrderedTable[string, JsonNode]
    states: seq[JsonNode]          ## the v0.2 state list, gear's first
    bindings: JsonNode
    radio: seq[JsonNode]           ## v0.2 groups: one per gear whose options turn gear on
    ctl: string                    ## the control being lowered ("" outside controls)
    release_extra: seq[JsonNode]   ## release actions the control's press asked for
    hidden: int                    ## counter for states made per control

proc fail(msg: string) {.noreturn.} =
  raise new_exception(LowerError, msg)

# The default palette, as config.default_palette has it: index 1..16.
const PaletteHex = ["000000", "360000", "361C00", "303000", "00330C", "002E29",
                    "001838", "20002F", "FF2B2B", "FF7A00", "FFD400", "1FE04A",
                    "00E0C0", "2F81FF", "9B3CFF", "F2F4FF"]

proc colour(n: JsonNode): string =
  ## A palette index as the program's RRGGBB.
  if n == nil: return "000000"
  if n.kind == JString: return n.get_str     # already a hex colour
  let i = n.get_int
  if i < 1 or i > PaletteHex.len: return "000000"
  PaletteHex[i - 1]

# --- names the lowered tree uses ----------------------------------------------

proc on_state(g: string): string = g & ".on"
proc option_state(g: string): string = g & ".option"
proc knob_state(g, k: string): string = g & ".knob." & k
proc radio_id(g: string): string = g & ".options"

proc gear_of(l: Lowering, id, where: string): JsonNode =
  if id notin l.gear: fail(where & ": no gear '" & id & "'")
  l.gear[id]

proc option_ids(g: JsonNode): seq[string] =
  for o in g{"options", "list"}.get_elems: result.add o["id"].get_str

proc has_radio(g: JsonNode): bool =
  for o in g{"options", "list"}.get_elems:
    if o{"turns_on"} != nil: return true

# --- messages -------------------------------------------------------------------

proc message(g: JsonNode, m: JsonNode): JsonNode =
  ## A gear message ({"cc": n, "value": v} …) as a v0.2 MIDI node.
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
      result.add %*{"op": "send", "midi": {"type": "pc", "channel": ch, "program": o["value"].get_int}}
    elif how.kind == JObject and how{"cc"} != nil:
      result.add %*{"op": "send", "midi": {"type": "cc", "channel": ch, "cc": how["cc"].get_int,
                                          "value": o["value"].get_int}}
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

proc group_cond(l: var Lowering, id: string): JsonNode =
  ## True while the rig is as the group says.
  if id notin l.groups: fail("no group '" & id & "'")
  var parts = new_jarray()
  for gid, s in l.groups[id]{"sets"}.get_fields:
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
    result = new_jobject()
    for k, v in n.pairs: result[k] = l.lower_expr(v)
  of JArray:
    result = new_jarray()
    for v in n: result.add l.lower_expr(v)
  else:
    result = n

proc colour_expr(l: var Lowering, n: JsonNode): JsonNode =
  ## A v0.2 colour expression whose colours are palette indices.
  if n == nil: return nil
  case n.kind
  of JInt: result = %colour(n)
  of JObject:
    if n{"cond"} != nil:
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

proc turn(g: string, on: JsonNode): JsonNode =
  %*{"op": "effect", "ref": g, "on": on}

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
  ## drift from what the pedal remembers).
  if id notin l.groups: fail(where & ": no group '" & id & "'")
  for gid, s in l.groups[id]{"sets"}.get_fields:
    let g = l.gear_of(gid, where & " (group " & id & ")")
    if s{"option"} != nil: result.add l.pick_literal(gid, s["option"].get_str, where)
    if s{"on"} != nil:
      if g{"on_off"} == nil: fail("group '" & id & "' turns '" & gid & "' on or off, but it has no on/off")
      result.add turn(gid, s["on"])
    for k, v in s{"knobs"}.get_fields:
      let kn = find_knob(g, k)
      if kn == nil: fail("group '" & id & "': gear '" & gid & "' has no knob '" & k & "'")
      result.add %*{"op": "set", "target": knob_state(gid, k), "value": v.get_int}
      result.add %*{"op": "send", "midi": message(g, %*{"cc": kn["cc"].get_int, "value": v.get_int})}
    if s{"action"} != nil: result.add l.do_action(gid, s["action"].get_str, where, false)

proc clear_group(l: var Lowering, id: string, where: string): seq[JsonNode] =
  if id notin l.groups: fail(where & ": no group '" & id & "'")
  for gid, s in l.groups[id]{"sets"}.get_fields:
    if s{"on"}.get_bool(false): result.add turn(gid, %false)

proc lower_action(l: var Lowering, a: JsonNode): seq[JsonNode] =
  let op = a{"op"}.get_str
  let where = (if l.ctl != "": l.ctl else: "document") & ": " & op
  case op
  of "turn":
    let g = a["gear"].get_str
    if l.gear_of(g, where){"on_off"} == nil: fail(where & ": gear '" & g & "' has no on/off")
    result.add turn(g, l.lower_expr(a["on"]))
  of "toggle":
    if a{"gear"} != nil:
      let g = a["gear"].get_str
      if l.gear_of(g, where){"on_off"} == nil: fail(where & ": gear '" & g & "' has no on/off")
      result.add %*{"op": "toggle", "target": on_state(g)}
      result.add turn(g, %*{"get": on_state(g)})
    else: result.add a
  of "pick":
    let v = a["option"]
    let send = a{"send"}.get_bool(true)
    if v.kind == JString: result.add l.pick_literal(a["gear"].get_str, v.get_str, where, send)
    else: result.add l.pick_expr(a["gear"].get_str, l.lower_expr(v), where, send)
  of "next": result.add l.step_option(a["gear"].get_str, 1, where)
  of "prev": result.add l.step_option(a["gear"].get_str, -1, where)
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
  of "do": result.add l.do_action(a["gear"].get_str, a["action"].get_str, where, true)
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
  of "set", "send", "cancel", "store", "recall":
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

proc lower_light(l: var Lowering, c, light: JsonNode, id: string): (JsonNode, JsonNode) =
  ## The light as a v0.2 colour expression, and a label expression if it has labels.
  if light.kind == JInt:                      # always this colour
    return (%colour(light), nil)
  if light.kind == JString:
    if light.get_str != "down": fail(id & ": unknown light '" & light.get_str & "'")
    return (%*{"cond": [{"when": {"ctl": id, "prop": "down"}, "then": colour(c{"lit"})}],
               "else": colour(c{"unlit"})}, nil)
  if light{"while"}.get_str == "down":
    return (%*{"cond": [{"when": {"ctl": id, "prop": "down"}, "then": colour(light{"lit"})}],
               "else": colour(light{"unlit"})}, nil)
  if light{"when"} != nil:
    return (%*{"cond": [{"when": l.lower_expr(light["when"]), "then": colour(light{"lit"})}],
               "else": colour(light{"unlit"})}, nil)
  if light{"by"} != nil:
    let gid = light["by"]{"option"}.get_str
    discard l.gear_of(gid, id & "/light")
    var cs = new_jobject()
    for k, v in light{"colours"}.get_fields: cs[k] = %colour(v)
    var col = %*{"match": {"get": option_state(gid)}, "cases": cs, "else": colour(light{"else"})}
    var lab: JsonNode = nil
    if light{"labels"} != nil:
      var ls = new_jobject()
      for k, v in light["labels"].pairs: ls[k] = v
      lab = %*{"match": {"get": option_state(gid)}, "cases": ls, "else": ""}
    return (col, lab)
  fail(id & ": a light needs when, by or while")

proc lower_control(l: var Lowering, c: JsonNode): JsonNode =
  let id = control_id(c)
  l.ctl = id
  l.release_extra = @[]
  result = %*{"id": id, "kind": c["kind"].get_str}
  if c{"index"} != nil: result["index"] = c["index"]
  for k in ["name", "short"]:
    if c{k} != nil: result[k] = c[k]
  var on = new_jobject()
  for ev, acts in c{"on"}.get_fields:
    on[ev] = l.lower_actions(acts)
  if l.release_extra.len > 0:
    var rel = if on{"release"} != nil: on["release"] else: new_jarray()
    for x in l.release_extra: rel.add x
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
  if label == nil and c["kind"].get_str == "switch":
    label = %(if c{"short"} != nil: c["short"].get_str else: c{"name"}.get_str(""))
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
                "midi": {"type": "cc", "channel": g{"channel"}.get_int(1), "cc": kn["cc"].get_int},
                "min": 0, "max": 127, "default": 64}
    result["params"] = ps
  l.ctl = ""

# --- the document ---------------------------------------------------------------

proc lower_gear(l: var Lowering) =
  for gid, g in l.gear.pairs:
    if '.' in gid: fail("gear id '" & gid & "' can't contain '.'")
    if g{"channel"} == nil: fail("gear '" & gid & "' needs a channel")
    let start = g{"start"}
    if g{"on_off"} != nil:
      let oo = g["on_off"]
      l.bindings[gid] = %*{"bypass": {"type": "cc", "channel": g["channel"].get_int, "cc": oo["cc"].get_int},
                           "on_value": oo{"on"}.get_int(127), "off_value": oo{"off"}.get_int(0),
                           "state": on_state(gid)}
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
    for k in g{"knobs"}.get_elems:
      l.states.add %*{"id": knob_state(gid, k["id"].get_str), "type": "int", "min": -1, "max": 127,
                      "default": -1}

proc lower*(doc: JsonNode): JsonNode =
  ## A v1 document as a v0.2 tree. Raises LowerError on anything that names
  ## what isn't there.
  if doc{"icapn"}.get_int(0) != 1: fail("not a v1 document (\"icapn\": 1)")
  var l = Lowering(doc: doc, bindings: new_jobject())
  for id, g in doc{"gear"}.get_fields: l.gear[id] = g
  for id, g in doc{"groups"}.get_fields:
    if id in l.gear: fail("'" & id & "' is both gear and a group")
    l.groups[id] = g
  l.lower_gear()
  for d in doc{"state"}.get_elems:
    if d{"id"}.get_str in l.gear or d{"id"}.get_str in l.groups:
      fail("state '" & d["id"].get_str & "' has a gear or group's id")
    l.states.add d
  var controls = new_jarray()
  for c in doc{"controls"}.get_elems: controls.add l.lower_control(c)
  var on_midi = new_jarray()
  for h in doc{"on_midi"}.get_elems:
    var x = h.copy
    var cases = new_jarray()
    for cs in h{"cases"}.get_elems:
      var y = cs.copy
      y["do"] = l.lower_actions(cs["do"])
      cases.add y
    x["cases"] = cases
    on_midi.add x
  if doc{"start"} != nil and doc["start"].len > 0:
    fail("start actions aren't supported yet (FIRMWARE-CHANGES.md)")
  result = %*{"icapn_dsl": "0.2", "device": {"name": doc{"name"}.get_str("iCap'n"), "default_channel": 1}}
  if l.bindings.len > 0: result["bindings"] = l.bindings
  if l.states.len > 0: result["state"] = %l.states
  if l.radio.len > 0: result["groups"] = %l.radio
  if doc{"edit_knobs"} != nil:
    result["param_edit"] = %*{"enabled": true, "enter": "hold",
                              "hold_ms": doc["edit_knobs"]{"hold_ms"}.get_int(2000)}
  result["controls"] = controls
  if on_midi.len > 0: result["on_midi"] = on_midi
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
