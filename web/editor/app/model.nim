## The advanced editor's document model (ADVANCED-EDITOR.md): procs that take a
## DSL document and return a changed copy. Nothing here touches the page, so
## the same code runs in the browser (Nim -> JS) and in the native tests
## (`tests/test_editor_model.nim`).
##
## Things the editor shows by name keep a stable id and an optional `name` (the
## compiler ignores `name`), so renaming never rewrites references.
##
## Groups (`groups[]`) come in three kinds, which the editor calls modes:
##   radio   one at a time: members (value -> effect), an enum memory of them
##   set     any combination: members kept together, nothing enforced
##   scenes  snapshots: `contains` effects and radio/set groups; its scenes
##           (`scenes{}` with `group`) turn on and off what it contains and
##           pick in the one-at-a-time groups inside it; its memory is the
##           current snapshot.

import std/[json, strutils, sets, tables, sequtils]
import ../../../src/icaptain/models/[config, palette]
from ../../../src/icaptain/rules/document import adopt_messages, action_message
export adopt_messages, action_message

type
  Outcome* = object
    ## An edit that can be refused: `refused` lists the places that use what
    ## the edit would take away, and `doc` is then unchanged.
    doc*: JsonNode
    refused*: seq[string]

  Uses* = object
    ## What the controls refer to, each with the places that do.
    effects*, groups*, scenes*, states*: OrderedTable[string, seq[string]]

proc ok(doc: JsonNode): Outcome = Outcome(doc: doc)
proc refuse(doc: JsonNode, where: seq[string]): Outcome = Outcome(doc: doc, refused: where)

# --- names and ids ----------------------------------------------------------------

proc humanize*(id: string): string =
  ## "tube_screamer" -> "Tube Screamer".
  var up = true
  for c in id:
    if c in {'_', '-'}:
      if result.len > 0 and result[^1] != ' ': result.add ' '
      up = true
    elif up and c.is_alpha_ascii:
      result.add c.to_upper_ascii; up = false
    else:
      result.add c; up = not c.is_alpha_numeric
  result = result.strip

proc slug*(name: string, taken: HashSet[string]): string =
  ## An id from a name, unique among `taken`.
  var base = ""
  for c in name.to_lower_ascii:
    if c in {'a'..'z', '0'..'9'}: base.add c
    elif base.len > 0 and base[^1] != '_': base.add '_'
  base = base.strip(chars = {'_'})
  if base == "": base = "item"
  if base[0] in {'0'..'9'}: base = "x" & base
  result = base
  var n = 2
  while result in taken:
    result = base & "_" & $n
    inc n

proc obj*(n: JsonNode): JsonNode =
  ## The object, or an empty one when it's absent: safe to loop over.
  if n != nil and n.kind == JObject: n else: new_j_object()

proc keys_of(n: JsonNode): seq[string] =
  if n != nil and n.kind == JObject:
    for k in n.keys: result.add k

proc keys_list*(n: JsonNode): seq[string] = keys_of(n)
proc obj_len*(n: JsonNode): int = (if n != nil and n.kind == JObject: n.len else: 0)

proc strs(n: JsonNode): seq[string] =
  for x in n.get_elems: result.add x.get_str

proc all_ids(doc: JsonNode): HashSet[string] =
  for k in doc{"bindings"}.keys_of: result.incl k
  for s in doc{"state"}.get_elems: result.incl s{"id"}.get_str
  for g in doc{"groups"}.get_elems: result.incl g{"id"}.get_str
  for k in doc{"scenes"}.keys_of: result.incl k
  for s in doc{"snapshots"}.get_elems: result.incl s{"id"}.get_str

proc fresh*(): JsonNode =
  ## A new pedal: nothing in it.
  %*{"icapn_dsl": "0.2", "device": {"name": "My pedal", "default_channel": 1},
     "bindings": {}, "state": [], "groups": [], "scenes": {}, "controls": []}

proc ensure(d: JsonNode, key: string, kind: JsonNodeKind) =
  if d{key} == nil or d[key].kind != kind:
    d[key] = (if kind == JObject: new_j_object() else: new_j_array())

proc drop(n: JsonNode, key: string) =
  ## Remove a key if it's there.
  if n != nil and n.kind == JObject and n.has_key(key): n.delete key

proc drop_empty(d: JsonNode, key: string) =
  let n = d{key}
  if n != nil and n.len == 0: d.drop key

proc remove_str(arr: JsonNode, s: string) =
  ## Remove every `s` from a JSON array of strings, in place.
  if arr == nil: return
  var k = 0
  while k < arr.len:
    if arr[k].get_str == s: arr.elems.delete k
    else: inc k

proc insert_before(arr: JsonNode, s, before: string) =
  ## Put `s` (taken out first) before `before`, or at the end.
  arr.remove_str s
  var at = arr.len
  for k in 0 ..< arr.len:
    if arr[k].get_str == before: at = k
  arr.elems.insert(%s, at)

proc reorder_object(o: JsonNode, order: seq[string]): JsonNode =
  result = new_j_object()
  for k in order: result[k] = o[k]

# --- who uses what -------------------------------------------------------------------

proc control_name*(c: JsonNode): string =
  case c{"kind"}.get_str
  of "encoder": "Encoder"
  of "expression": "Pedal " & $c{"index"}.get_int
  else: "Switch " & $c{"index"}.get_int

proc walk_logic(doc: JsonNode, visit: proc (n: JsonNode, where: string)) =
  ## Visit every object in every handler and output of every control (and
  ## on_midi), with the place it's in.
  proc walk(n: JsonNode, where: string) =
    if n == nil: return
    case n.kind
    of JArray:
      for x in n: walk(x, where)
    of JObject:
      visit(n, where)
      for _, v in n: walk(v, where)
    else: discard
  for c in doc{"controls"}.get_elems:
    let where = control_name(c)
    for k in ["on", "color", "label", "blink"]: walk(c{k}, where)
  for h in doc{"on_midi"}.get_elems: walk(h, "Incoming MIDI")

proc add_use(t: var OrderedTable[string, seq[string]], id, where: string) =
  if id notin t: t[id] = @[]
  if where notin t[id]: t[id].add where

proc uses*(doc: JsonNode): Uses =
  var u: Uses
  walk_logic(doc, proc (n: JsonNode, where: string) =
    let op = n{"op"}.get_str
    if op == "effect" and n{"ref"} != nil: u.effects.add_use(n["ref"].get_str, where)
    if op == "select" and n{"group"} != nil: u.groups.add_use(n["group"].get_str, where)
    if n{"group"} != nil and n{"group"}.kind == JString and n{"prop"} != nil:
      u.groups.add_use(n["group"].get_str, where)
    if op in ["apply_scene", "clear_scene"] and n{"scene"} != nil and n["scene"].kind == JString:
      u.scenes.add_use(n["scene"].get_str, where)
    for k in ["target", "get"]:
      if n{k} != nil and n[k].kind == JString: u.states.add_use(n[k].get_str, where))
  u

proc places(t: OrderedTable[string, seq[string]], id: string): seq[string] =
  t.get_or_default(id, @[])

# --- effects ------------------------------------------------------------------------

proc effect_name*(doc: JsonNode, id: string): string =
  let b = doc{"bindings", id}
  if b != nil and b{"name"}.get_str != "": b["name"].get_str else: humanize(id)

proc find_group*(doc: JsonNode, gid: string): JsonNode =
  for g in doc{"groups"}.get_elems:
    if g{"id"}.get_str == gid: return g

proc kind_of*(g: JsonNode): string = g{"kind"}.get_str("radio")
proc is_radio*(g: JsonNode): bool = g.kind_of == "radio"
proc is_snapshots*(g: JsonNode): bool = g.kind_of == "scenes"

proc group_of*(doc: JsonNode, effect_id: string): JsonNode =
  ## The group an effect is directly in: a radio or set group's members, or a
  ## snapshots group's contents. nil when it's loose.
  for g in doc{"groups"}.get_elems:
    if g.is_snapshots:
      if effect_id in g{"contains"}.strs: return g
    else:
      for _, e in g{"members"}.obj:
        if e.get_str == effect_id: return g

proc box_of*(doc: JsonNode, gid: string): JsonNode =
  ## The snapshots group a group is in, or nil.
  for g in doc{"groups"}.get_elems:
    if g.is_snapshots and gid in g{"contains"}.strs: return g

proc effect_message*(b: JsonNode): JsonNode =
  ## The effect's message: the one the compiler uses (bypass, else select).
  if b{"bypass"} != nil: b["bypass"] else: b{"select"}

proc number_key*(typ: string): string =
  case typ
  of "pc": "program"
  of "note": "note"
  else: "cc"

proc used_ccs(doc: JsonNode): HashSet[int] =
  for _, b in doc{"bindings"}.obj:
    for k in ["bypass", "select", "position"]:
      let m = b{k}
      if m != nil and m{"type"}.get_str == "cc": result.incl m{"cc"}.get_int
    for p in b{"params"}.get_elems:
      if p{"midi", "type"}.get_str == "cc": result.incl p{"midi", "cc"}.get_int
    for a in b{"actions"}.get_elems:
      if a{"midi", "type"}.get_str == "cc": result.incl a{"midi", "cc"}.get_int

proc free_cc*(doc: JsonNode, start = 20): int =
  let used = used_ccs(doc)
  for cc in start .. 127:
    if cc notin used: return cc

proc add_member(doc: JsonNode, gid, effect_id: string, before = ""): Outcome

proc add_effect*(doc: JsonNode, name: string, gid = "", before = ""): tuple[doc: JsonNode, id: string] =
  ## A new effect with its own on/off memory, so snapshots and lights agree
  ## about it. In a group it's added to it (before `before`, or at the end).
  let d = doc.copy
  d.ensure("bindings", JObject)
  d.ensure("state", JArray)
  var ids = all_ids(d)
  let id = slug(name, ids)
  ids.incl id
  let st = slug(id & "_on", ids)
  d["state"].add %*{"id": st, "type": "bool", "default": false}
  d["bindings"][id] = %*{"name": name, "bypass": {"type": "cc", "cc": free_cc(d)}, "state": st}
  if gid != "": return (add_member(d, gid, id, before).doc, id)
  (d, id)

proc patch_object(o, patch: JsonNode) =
  ## Set each key of `patch`; null or "" removes the key.
  for k, v in patch:
    if v.kind == JNull or (v.kind == JString and v.get_str == ""): o.drop k
    else: o[k] = v

proc update_effect*(doc: JsonNode, id: string, patch: JsonNode): JsonNode =
  result = doc.copy
  result["bindings"][id].patch_object(patch)

proc set_message*(m, patch: JsonNode): JsonNode =
  ## A MIDI message with fields changed (`type`, `channel`, `number`): switching
  ## type keeps the channel and the number; a null channel is the default.
  result = m.copy
  let typ = patch{"type"}.get_str
  if typ != "" and typ != m{"type"}.get_str:
    var n = 0
    for k in ["cc", "program", "note"]:
      if m{k} != nil: n = m[k].get_int; break
    for k in ["cc", "program", "note", "value", "velocity", "bank"]: result.drop k
    result["type"] = %typ
    result[number_key(typ)] = %n
  if patch.has_key("channel"):
    let c = patch["channel"]
    if c.kind == JNull or (c.kind == JString and c.get_str == ""): result.drop "channel"
    else: result["channel"] = c
  if patch.has_key("number"): result[number_key(result{"type"}.get_str)] = patch["number"]

proc update_message*(doc: JsonNode, id: string, patch: JsonNode): JsonNode =
  ## Patch the effect's main message (bypass or select).
  result = doc.copy
  let b = result["bindings"][id]
  let key = if b{"bypass"} != nil: "bypass" elif b{"select"} != nil: "select" else: "bypass"
  let m = if b{key} != nil: b[key] else: %*{"type": "cc", "cc": 0}
  b[key] = set_message(m, patch)

proc add_param*(doc: JsonNode, id, label: string): JsonNode =
  result = doc.copy
  let b = result["bindings"][id]
  b.ensure("params", JArray)
  var taken: HashSet[string]
  for p in b["params"]: taken.incl p{"id"}.get_str
  var midi = %*{"type": "cc", "cc": free_cc(result)}
  let ch = effect_message(b){"channel"}
  if ch != nil: midi["channel"] = ch
  b["params"].add %*{"id": slug(label, taken), "label": label, "midi": midi}

proc update_param*(doc: JsonNode, id: string, i: int, patch: JsonNode): JsonNode =
  result = doc.copy
  let p = result["bindings"][id]["params"][i]
  for k, v in patch:
    if k == "midi":
      p["midi"] = set_message(if p{"midi"} != nil: p["midi"] else: %*{"type": "cc", "cc": 0}, v)
    elif v.kind == JNull or (v.kind == JString and v.get_str == ""): p.drop k
    else: p[k] = v

proc remove_param*(doc: JsonNode, id: string, i: int): JsonNode =
  result = doc.copy
  let b = result["bindings"][id]
  b["params"].elems.delete i
  b.drop_empty "params"

# --- gear and actions ------------------------------------------------------------------
#
# Every thing in the rig has actions: an effect's built-in "on" and "off",
# and named messages of its own (`actions`). A thing with only actions is
# gear (a DAW, a keyboard). Controls refer to an action as {ref, action}.

proc is_gear*(b: JsonNode): bool =
  b != nil and b{"bypass"} == nil and b{"select"} == nil and b{"position"} == nil

proc thing_actions*(doc: JsonNode, id: string): seq[(string, string)] =
  ## A thing's actions, (id, name): an effect's on and off first.
  let b = doc{"bindings", id}
  if b == nil: return
  if b{"bypass"} != nil: result.add @[("on", "on"), ("off", "off")]
  for a in b{"actions"}.get_elems: result.add (a{"id"}.get_str, a{"name"}.get_str(humanize(a{"id"}.get_str)))

proc action_name*(doc: JsonNode, r: JsonNode): string =
  ## "Reverb on", "Play on the DAW".
  let id = r{"ref"}.get_str
  let act = r{"action"}.get_str
  if act in ["on", "off"]: return effect_name(doc, id) & " " & act
  for (a, name) in doc.thing_actions(id):
    if a == act: return name & " on " & effect_name(doc, id)
  humanize(act) & " on " & effect_name(doc, id)

proc all_actions*(doc: JsonNode): seq[tuple[key, name: string]] =
  ## Every action in the rig, keyed "ref/action", for a picker.
  for id, _ in doc{"bindings"}.obj:
    for (a, _) in doc.thing_actions(id):
      result.add (id & "/" & a, doc.action_name(%*{"ref": id, "action": a}))

proc add_gear*(doc: JsonNode, name: string): tuple[doc: JsonNode, id: string] =
  ## New gear with one action, on a free CC.
  let d = doc.copy
  d.ensure("bindings", JObject)
  let id = slug(name, all_ids(d))
  d["bindings"][id] = %*{"name": name, "actions": [
    {"id": "go", "name": "Go", "midi": {"type": "cc", "cc": free_cc(d), "value": 127}}]}
  (d, id)

proc add_action*(doc: JsonNode, id, name: string): tuple[doc: JsonNode, action: string] =
  let d = doc.copy
  let b = d["bindings"][id]
  b.ensure("actions", JArray)
  var taken = ["on", "off"].to_hash_set
  for a in b["actions"]: taken.incl a{"id"}.get_str
  let aid = slug(name, taken)
  b["actions"].add %*{"id": aid, "name": name, "midi": {"type": "cc", "cc": free_cc(d), "value": 127}}
  (d, aid)

proc update_action*(doc: JsonNode, id: string, i: int, patch: JsonNode): JsonNode =
  ## Change an action's name, or its message (`midi`: a set_message patch,
  ## plus `value` / `velocity`).
  result = doc.copy
  let a = result["bindings"][id]["actions"][i]
  for k, v in patch:
    if k == "midi":
      var m = set_message(a{"midi"}, v)
      for vk in ["value", "velocity"]:
        if v.has_key(vk): m[vk] = v[vk]
      if m{"type"}.get_str == "cc" and m{"value"} == nil: m["value"] = %127
      if m{"type"}.get_str == "note" and m{"velocity"} == nil: m["velocity"] = %127
      a["midi"] = m
    elif v.kind == JNull or (v.kind == JString and v.get_str == ""): discard
    else: a[k] = v

proc action_users*(doc: JsonNode, id: string, action = ""): seq[string] =
  ## The controls that use thing `id`'s actions (one of them, with `action`):
  ## standard switches naming it, and steps sending them.
  proc hit(r: JsonNode): bool =
    r{"ref"}.get_str == id and (action == "" or r{"action"}.get_str == action)
  for c in doc{"controls"}.get_elems:
    var used = action == "" and c{"effect"}.get_str == id
    if action in ["on", "off"] and c{"effect"}.get_str == id: used = true
    for k in ["on_actions", "off_actions"]:
      for r in c{k}.get_elems:
        if hit(r): used = true
    if used and control_name(c) notin result: result.add control_name(c)
  var found: seq[string]
  walk_logic(doc, proc (n: JsonNode, where: string) =
    if n{"op"}.get_str == "send" and hit(n) and where notin found: found.add where)
  for w in found:
    if w notin result: result.add w

proc remove_action*(doc: JsonNode, id: string, i: int): Outcome =
  ## Refused, with the places, while controls use it.
  let aid = doc["bindings"][id]["actions"][i]{"id"}.get_str
  let where = doc.action_users(id, aid)
  if where.len > 0: return refuse(doc, where)
  let d = doc.copy
  d["bindings"][id]["actions"].elems.delete i
  d["bindings"][id].drop_empty "actions"
  ok(d)

proc remove_gear*(doc: JsonNode, id: string): Outcome =
  let where = doc.action_users(id)
  if where.len > 0: return refuse(doc, where)
  let d = doc.copy
  d["bindings"].drop id
  d.drop_empty "bindings"
  ok(d)

# --- snapshots (scenes in a snapshots group) ----------------------------------------------

proc scene_name*(doc: JsonNode, sid: string): string =
  let sc = doc{"scenes", sid}
  if sc != nil and sc{"name"}.get_str != "": sc["name"].get_str else: humanize(sid)

proc state_decl(d: JsonNode, id: string): JsonNode =
  for s in d{"state"}.get_elems:
    if s{"id"}.get_str == id: return s

proc snapshots_of*(doc: JsonNode, gid: string): seq[string] =
  ## A snapshots group's snapshots, in order (its memory's values).
  let g = doc.find_group(gid)
  if g == nil or g{"state"} == nil: return
  let s = doc.state_decl(g["state"].get_str)
  if s != nil: result = s{"values"}.strs

proc members_of*(g: JsonNode): seq[string] =
  ## A radio or set group's effects, in order.
  for _, e in g{"members"}.obj: result.add e.get_str

proc managed_by*(doc: JsonNode, gid: string): seq[string] =
  ## The effects a snapshots group turns on and off: the ones it contains, and
  ## the members of the "any combination" groups in it.
  let g = doc.find_group(gid)
  if g == nil: return
  for x in g{"contains"}.strs:
    let inner = doc.find_group(x)
    if inner == nil: result.add x
    elif inner.kind_of == "set": result.add inner.members_of

proc picked_in*(doc: JsonNode, gid: string): seq[string] =
  ## The one-at-a-time groups a snapshots group picks in.
  let g = doc.find_group(gid)
  if g == nil: return
  for x in g{"contains"}.strs:
    let inner = doc.find_group(x)
    if inner != nil and inner.is_radio: result.add x

proc effects_first*(doc: JsonNode, items: seq[string]): seq[string] =
  ## A snapshots group's contents in the order they're shown: its effects,
  ## then its groups (each in their own order).
  items.filter_it(doc.find_group(it) == nil) & items.filter_it(doc.find_group(it) != nil)

proc tidy(d: JsonNode) =
  ## After something moved: a snapshots group holds its effects before its
  ## groups, and a snapshot only turns on what its group manages and only
  ## picks in the groups it contains, with values they still have.
  for g in d{"groups"}.get_elems:
    if g{"contains"} != nil:
      g["contains"] = %d.effects_first(g["contains"].get_elems.map_it(it.get_str))
  for sid, sc in d{"scenes"}.obj:
    let gid = sc{"group"}.get_str
    if gid == "": continue
    let managed = d.managed_by(gid)
    if sc{"effects_on"} != nil:
      var keep = new_j_array()
      for e in sc["effects_on"]:
        if e.get_str in managed: keep.add e
      sc["effects_on"] = keep
    if sc{"picks"} != nil:
      let groups = d.picked_in(gid)
      for g in sc["picks"].keys_of:
        let inner = d.find_group(g)
        if g notin groups or inner == nil or not inner{"members"}.has_key(sc["picks"][g].get_str):
          sc["picks"].drop g
      sc.drop_empty "picks"

# --- groups ---------------------------------------------------------------------------

proc group_name*(g: JsonNode): string =
  if g{"name"}.get_str != "": g["name"].get_str else: humanize(g{"id"}.get_str)

proc add_group*(doc: JsonNode, name: string, kind = "radio"): tuple[doc: JsonNode, id: string] =
  let d = doc.copy
  d.ensure("groups", JArray)
  let id = slug(name, all_ids(d))
  var g = %*{"id": id, "name": name, "kind": kind}
  if kind == "scenes": g["contains"] = new_j_array()
  else: g["members"] = new_j_object()
  d["groups"].add g
  (d, id)

proc item_after*(doc: JsonNode, inside, after: string): string =
  ## What follows `after` in the snapshots group `inside` (or, for "", among
  ## the groups along the rig): where a new thing goes so it lands right
  ## after the one whose + made it. "" for the end.
  let order =
    if inside == "": doc{"groups"}.get_elems.map_it(it{"id"}.get_str)
    else: doc.find_group(inside){"contains"}.get_elems.map_it(it.get_str)
  let k = order.find(after)
  if k >= 0 and k + 1 < order.len: order[k + 1] else: ""

proc rename_group*(doc: JsonNode, gid, name: string): JsonNode =
  result = doc.copy
  result.find_group(gid)["name"] = %name

proc refers_state(x: JsonNode, g: JsonNode): bool =
  x != nil and x.kind == JObject and
    ((x{"get"} != nil and x["get"].get_str == g{"state"}.get_str) or
     (x{"group"} != nil and x["group"].get_str == g{"id"}.get_str))

proc value_uses*(doc: JsonNode, g: JsonNode, value: string): seq[string] =
  ## Places that name a value of the group's memory: selects, matches and
  ## comparisons in the controls, and snapshots that pick it.
  var out_places: seq[string]
  if g{"state"} == nil: return
  walk_logic(doc, proc (n: JsonNode, where: string) =
    let op = n{"op"}.get_str
    var hit = (op == "select" and n{"group"}.get_str == g{"id"}.get_str and n{"value"}.get_str == value) or
              (op == "set" and n{"target"}.get_str == g{"state"}.get_str and n{"value"}.get_str == value)
    if not hit and n{"cases"} != nil and n["cases"].has_key(value):
      hit = refers_state(if n{"value"} != nil: n["value"] else: n{"match"}, g)
    for k in ["eq", "ne"]:
      if not hit and n{k} != nil and n[k].kind == JArray:
        var has_value, has_ref = false
        for x in n[k]:
          if x.kind == JString and x.get_str == value: has_value = true
          if refers_state(x, g): has_ref = true
        hit = has_value and has_ref
    if hit and where notin out_places: out_places.add where)
  result = out_places
  if g.is_snapshots:
    for w in uses(doc).scenes.places(value):
      if w notin result: result.add w
  else:
    for sid, sc in doc{"scenes"}.obj:
      if sc{"picks", g{"id"}.get_str}.get_str == value or
         (sc{"amp"}.get_str == value and g{"members"}.has_key(value)):
        result.add "Snapshot " & scene_name(doc, sid)

proc group_uses*(doc: JsonNode, g: JsonNode): seq[string] =
  ## Controls that use the group itself (select, its active member, its memory).
  let u = uses(doc)
  result = u.groups.places(g{"id"}.get_str)
  if g{"state"} != nil:
    for w in u.states.places(g["state"].get_str):
      if w notin result: result.add w

proc give_memory(d: JsonNode, g: JsonNode, values: seq[string]) =
  ## The enum memory behind a one-at-a-time or snapshots group.
  if values.len == 0: return
  d.ensure("state", JArray)
  let st = slug(g["id"].get_str & "_choice", all_ids(d))
  d["state"].add %*{"id": st, "type": "enum", "values": values, "default": values[0]}
  g["state"] = %st
  if g.is_radio:
    g["min_active"] = %1; g["max_active"] = %1

proc take_memory(d: JsonNode, g: JsonNode) =
  if g{"state"} != nil:
    let st = g["state"].get_str
    var keep = new_j_array()
    for s in d{"state"}.get_elems:
      if s{"id"}.get_str != st: keep.add s
    d["state"] = keep
  g.drop "state"; g.drop "min_active"; g.drop "max_active"
  d.drop_empty "state"

proc set_values(d: JsonNode, g: JsonNode, values: seq[string]) =
  ## Keep a group's memory in step with its members or snapshots, in order.
  if values.len == 0:
    d.take_memory g
  elif g{"state"} == nil:
    d.give_memory(g, values)
  else:
    let s = d.state_decl(g["state"].get_str)
    if s != nil:
      s["values"] = %values
      if s{"default"}.get_str notin values: s["default"] = %values[0]

proc remove_member(doc: JsonNode, gid, effect_id: string): Outcome =
  ## Take an effect out of its group. Refused while a control names its value.
  let g0 = doc.find_group(gid)
  if g0.is_snapshots:
    let d = doc.copy
    d.find_group(gid)["contains"].remove_str effect_id
    d.tidy
    return ok(d)
  var value = ""
  for v, e in g0{"members"}.obj:
    if e.get_str == effect_id: value = v
  if value == "": return ok(doc)
  var where: seq[string]
  for w in value_uses(doc, g0, value):
    if not w.starts_with("Snapshot "): where.add w
  if where.len > 0: return refuse(doc, where)
  let d = doc.copy
  let g = d.find_group(gid)
  g["members"].drop value
  for _, sc in d{"scenes"}.obj:
    if sc{"picks", gid}.get_str == value:
      sc["picks"].drop gid
      sc.drop_empty "picks"
    if sc{"amp"}.get_str == value: sc.drop "amp"
  if g.is_radio: d.set_values(g, g["members"].keys_of)
  d.tidy
  ok(d)

proc add_member(doc: JsonNode, gid, effect_id: string, before = ""): Outcome =
  ## Put an effect in a group (out of any other), before `before` or at the end.
  var d = doc.copy
  let old = d.group_of(effect_id)
  if old != nil and old{"id"}.get_str != gid:
    let r = remove_member(d, old["id"].get_str, effect_id)
    if r.refused.len > 0: return r
    d = r.doc
  let g = d.find_group(gid)
  if g.is_snapshots:
    g.ensure("contains", JArray)
    g["contains"].insert_before(effect_id, before)
    d.tidy
    return ok(d)
  g.ensure("members", JObject)
  var entries: seq[(string, string)]
  var mine = ("", effect_id)
  for v, e in g["members"]:
    if e.get_str == effect_id: mine = (v, effect_id)
    else: entries.add (v, e.get_str)
  if mine[0] == "":
    var taken: HashSet[string]
    for (v, _) in entries: taken.incl v
    mine[0] = slug(effect_id, taken)
  var at = entries.len
  for k, (_, e) in entries:
    if e == before: at = k
  entries.insert(mine, at)
  var members = new_j_object()
  for (v, e) in entries: members[v] = %e
  g["members"] = members
  if g.is_radio: d.set_values(g, entries.map_it(it[0]))
  d.tidy
  ok(d)

proc move_effect*(doc: JsonNode, effect_id: string, gid = "", before = ""): Outcome =
  ## Move an effect into a group ("" for none), before another effect or at
  ## the end. This is what dragging does.
  if gid != "": return add_member(doc, gid, effect_id, before)
  var d = doc
  let old = doc.group_of(effect_id)
  if old != nil:
    let r = remove_member(doc, old["id"].get_str, effect_id)
    if r.refused.len > 0: return r
    d = r.doc
  else:
    d = doc.copy
  var keys = d["bindings"].keys_of.filter_it(it != effect_id)
  var at = keys.len
  for k, x in keys:
    if x == before: at = k
  keys.insert(effect_id, at)
  d["bindings"] = d["bindings"].reorder_object(keys)
  ok(d)

proc move_group*(doc: JsonNode, gid: string, into = "", before = ""): Outcome =
  ## Move a one-at-a-time or any-combination group into a snapshots group
  ## (`into`), or out to the rig ("" ), before another group or at the end.
  let g0 = doc.find_group(gid)
  if g0 == nil or g0.is_snapshots and into != "": return ok(doc)
  let d = doc.copy
  let old = d.box_of(gid)
  if old != nil: old["contains"].remove_str gid
  if into != "":
    let box = d.find_group(into)
    box.ensure("contains", JArray)
    box["contains"].insert_before(gid, before)
  else:
    var order = d["groups"].get_elems.map_it(it{"id"}.get_str).filter_it(it != gid)
    var at = order.len
    for k, x in order:
      if x == before: at = k
    order.insert(gid, at)
    var groups = new_j_array()
    for x in order: groups.add d.find_group(x)
    d["groups"] = groups
  d.tidy
  ok(d)

proc remove_scene_raw(d: JsonNode, sid: string) =
  d["scenes"].drop sid

proc remove_group*(doc: JsonNode, gid: string): Outcome =
  ## Delete a group; its effects (and the groups in a snapshots group) stay.
  let g = doc.find_group(gid)
  var where = group_uses(doc, g)
  if g.is_snapshots:
    let u = uses(doc)
    for sid in doc.snapshots_of(gid):
      for w in u.scenes.places(sid):
        if w notin where: where.add w
  if where.len > 0: return refuse(doc, where)
  let d = doc.copy
  if g.is_snapshots:
    for sid in d.snapshots_of(gid): d.remove_scene_raw sid
  else:
    for _, sc in d{"scenes"}.obj:
      if sc{"picks", gid} != nil:
        sc["picks"].drop gid
        sc.drop_empty "picks"
      if sc{"amp"} != nil and g{"members"}.has_key(sc["amp"].get_str): sc.drop "amp"
    let box = d.box_of(gid)
    if box != nil:
      # Its effects stay in the snapshots group it was in.
      let at = box["contains"].strs.find(gid)
      box["contains"].remove_str gid
      var k = at
      for e in g.members_of:
        box["contains"].elems.insert(%e, k); inc k
  d.take_memory d.find_group(gid)
  var keep = new_j_array()
  for x in d["groups"]:
    if x{"id"}.get_str != gid: keep.add x
  d["groups"] = keep
  d.tidy
  ok(d)

proc set_group_kind*(doc: JsonNode, gid, kind: string): Outcome =
  ## Change a group's mode: "radio" (one at a time), "set" (any combination)
  ## or "scenes" (snapshots). One at a time becomes snapshots that each turn on
  ## one effect; snapshots become one at a time only when each turns on exactly
  ## one effect. Refused when a control relies on what would go.
  let g0 = doc.find_group(gid)
  let was = g0.kind_of
  if was == kind: return ok(doc)
  let d = doc.copy
  let g = d.find_group(gid)
  case was & ">" & kind
  of "radio>set":
    let where = group_uses(doc, g0)
    if where.len > 0: return refuse(doc, where)
    g["kind"] = %"set"
    d.take_memory g
    for _, sc in d{"scenes"}.obj:
      if sc{"picks", gid} != nil: sc["picks"].drop gid; sc.drop_empty "picks"
      if sc{"amp"} != nil and g["members"].has_key(sc["amp"].get_str): sc.drop "amp"
  of "set>radio":
    if d.box_of(gid) != nil:
      # Its members were turned on and off by snapshots; now they're picked.
      for _, sc in d{"scenes"}.obj:
        if sc{"group"}.get_str == d.box_of(gid)["id"].get_str:
          for e in g.members_of: sc{"effects_on"}.remove_str e
    g["kind"] = %"radio"
    d.give_memory(g, g["members"].keys_of)
  of "set>scenes", "radio>scenes":
    if d.box_of(gid) != nil: return refuse(doc, @["it's in " & group_name(d.box_of(gid))])
    let where = if was == "radio": group_uses(doc, g0) else: @[]
    let values = g["members"].keys_of
    let effects = g.members_of
    # A control that selects a member keeps working when the snapshot that
    # turns that member on has the member's value as its id.
    var snaps: seq[string]
    if was == "radio":
      # Scene ids only need to differ from other scenes'.
      var ids = d{"scenes"}.keys_of.to_hash_set
      for k, v in values:
        let sid = if v notin ids: v else: slug(v, ids)
        if sid != v and where.len > 0: return refuse(doc, where)
        ids.incl sid
        snaps.add sid
    for _, sc in d{"scenes"}.obj:
      if sc{"picks", gid} != nil: sc["picks"].drop gid; sc.drop_empty "picks"
      if sc{"amp"} != nil and g["members"].has_key(sc["amp"].get_str): sc.drop "amp"
    let st = g{"state"}
    g.drop "members"; g.drop "min_active"; g.drop "max_active"
    g["kind"] = %"scenes"
    g["contains"] = %effects
    d.ensure("scenes", JObject)
    for k, sid in snaps:
      d["scenes"][sid] = %*{"name": effect_name(d, effects[k]), "group": gid, "effects_on": [effects[k]]}
    if st != nil:
      let s = d.state_decl(st.get_str)
      s["values"] = %snaps
      s["default"] = %snaps[0]
  of "scenes>radio", "scenes>set":
    var effects: seq[string]
    for x in g{"contains"}.strs:
      if d.find_group(x) != nil: return refuse(doc, @["it has groups in it"])
      effects.add x
    let snaps = d.snapshots_of(gid)
    if kind == "radio":
      # Each snapshot must turn on exactly one effect, each a different one.
      var seen: seq[string]
      for sid in snaps:
        let on = d["scenes"][sid]{"effects_on"}.strs
        if on.len != 1 or on[0] in seen or d["scenes"][sid]{"picks"} != nil:
          return refuse(doc, @["snapshot " & scene_name(d, sid) & " turns on " &
                               (if on.len == 1: "an effect another one does" else: $on.len & " effects")])
        seen.add on[0]
      var members = new_j_object()
      for sid in snaps: members[sid] = d["scenes"][sid]["effects_on"][0]
      for e in effects:
        if e notin seen: members[slug(e, members.keys_of.to_hash_set)] = %e
      for sid in snaps: d["scenes"].drop sid
      g.drop "contains"
      g["kind"] = %"radio"
      g["members"] = members
      if g{"state"} != nil:
        let s = d.state_decl(g["state"].get_str)
        s["values"] = %members.keys_of
        g["min_active"] = %1; g["max_active"] = %1
      else:
        d.give_memory(g, members.keys_of)
    else:
      let where = group_uses(doc, g0)
      if where.len > 0: return refuse(doc, where)
      let u = uses(doc)
      for sid in snaps:
        if u.scenes.places(sid).len > 0: return refuse(doc, u.scenes.places(sid))
      for sid in snaps: d["scenes"].drop sid
      d.take_memory g
      g.drop "contains"
      g["kind"] = %"set"
      var members = new_j_object()
      for e in effects: members[slug(e, members.keys_of.to_hash_set)] = %e
      g["members"] = members
  else: return ok(doc)
  d.tidy
  ok(d)

proc add_snapshot*(doc: JsonNode, gid, name: string): tuple[doc: JsonNode, id: string] =
  ## A new snapshot in a snapshots group: nothing on yet.
  let d = doc.copy
  d.ensure("scenes", JObject)
  let id = slug(name, all_ids(d))
  d["scenes"][id] = %*{"name": name, "group": gid, "effects_on": []}
  d.set_values(d.find_group(gid), d.snapshots_of(gid) & id)
  (d, id)

proc rename_scene*(doc: JsonNode, sid, name: string): JsonNode =
  result = doc.copy
  result["scenes"][sid]["name"] = %name

proc remove_snapshot*(doc: JsonNode, sid: string): Outcome =
  let gid = doc{"scenes", sid}{"group"}.get_str
  var where = uses(doc).scenes.places(sid)
  let g = doc.find_group(gid)
  if g != nil:
    for w in value_uses(doc, g, sid):
      if w notin where: where.add w
  if where.len > 0: return refuse(doc, where)
  let d = doc.copy
  d.remove_scene_raw sid
  if g != nil:
    d.set_values(d.find_group(gid), d.snapshots_of(gid).filter_it(it != sid))
  ok(d)

proc snapshot_on*(doc: JsonNode, sid, effect_id: string): bool =
  effect_id in doc{"scenes", sid}{"effects_on"}.strs

proc set_snapshot_effect*(doc: JsonNode, sid, effect_id: string, on: bool): JsonNode =
  result = doc.copy
  let sc = result["scenes"][sid]
  sc.ensure("effects_on", JArray)
  sc["effects_on"].remove_str effect_id
  if on: sc["effects_on"].add %effect_id

proc scene_pick*(doc: JsonNode, sid, gid: string): string =
  ## A scene's choice in a one-at-a-time group (a member value), or "".
  let sc = doc{"scenes", sid}
  if sc == nil: return ""
  if sc{"picks", gid} != nil: return sc["picks"][gid].get_str
  let amp = sc{"amp"}.get_str
  if amp != "":
    # `amp` belongs to the first group that has the value, as the compiler reads it.
    for g in doc{"groups"}.get_elems:
      if g.is_radio and g{"members"}.has_key(amp):
        return (if g{"id"}.get_str == gid: amp else: "")

proc set_scene_pick*(doc: JsonNode, sid, gid, value: string): JsonNode =
  ## Set (or with "" clear) a snapshot's pick in a group; an older `amp` for
  ## that group becomes a pick.
  result = doc.copy
  let sc = result["scenes"][sid]
  let g = result.find_group(gid)
  if sc{"amp"} != nil and g{"members"}.has_key(sc["amp"].get_str): sc.drop "amp"
  sc.ensure("picks", JObject)
  if value == "": sc["picks"].drop gid
  else: sc["picks"][gid] = %value
  sc.drop_empty "picks"

proc adopt_scenes*(doc: JsonNode): JsonNode =
  ## Scenes in no group (older documents) become the snapshots of a new group
  ## that contains what they turn on and off and the groups they pick in, when
  ## that changes nothing about what they do. Otherwise the document is
  ## returned as it is.
  var loose_scenes: seq[string]
  for sid, sc in doc{"scenes"}.obj:
    if sc{"group"} == nil: loose_scenes.add sid
  if loose_scenes.len == 0: return doc
  var effects, groups: seq[string]
  for sid in loose_scenes:
    for e in doc["scenes"][sid]{"effects_on"}.strs:
      if e notin effects: effects.add e
    for g in doc{"groups"}.get_elems:
      if g.is_radio and scene_pick(doc, sid, g{"id"}.get_str) != "" and g{"id"}.get_str notin groups:
        groups.add g{"id"}.get_str
  for e in effects:
    if doc.group_of(e) != nil: return doc
  for gid in groups:
    if doc.box_of(gid) != nil: return doc
  let d = doc.copy
  for sid in loose_scenes:
    let sc = d["scenes"][sid]
    for gid in groups:
      let v = scene_pick(doc, sid, gid)
      if v != "":
        sc.ensure("picks", JObject)
        sc["picks"][gid] = %v
    sc.drop "amp"
  let id = slug("snapshots", all_ids(d))
  for sid in loose_scenes: d["scenes"][sid]["group"] = %id
  let g = %*{"id": id, "name": "Snapshots", "kind": "scenes", "contains": groups & effects}
  d.ensure("groups", JArray)
  d["groups"].add g
  d.give_memory(d.find_group(id), loose_scenes)
  d

# --- removing an effect -------------------------------------------------------------

proc remove_effect*(doc: JsonNode, id: string): Outcome =
  ## Remove an effect, its memory (if nothing else uses it), and it from
  ## snapshots and groups. Refused, with the places, while controls use it.
  let u = uses(doc)
  var where = u.effects.places(id)
  for w in doc.action_users(id):
    if w notin where: where.add w
  let g = doc.group_of(id)
  if g != nil and not g.is_snapshots:
    for v, e in g{"members"}.obj:
      if e.get_str == id:
        for w in value_uses(doc, g, v):
          if w notin where and not w.starts_with("Snapshot "): where.add w
  if where.len > 0: return refuse(doc, where)
  var d = doc.copy
  if g != nil: d = remove_member(d, g["id"].get_str, id).doc
  let b = d["bindings"][id]
  d["bindings"].drop id
  let st = b{"state"}.get_str
  if st != "" and u.states.places(st).len == 0:
    var still = false
    for _, x in d["bindings"]:
      if x{"state"}.get_str == st: still = true
    if not still:
      var keep = new_j_array()
      for s in d{"state"}.get_elems:
        if s{"id"}.get_str != st: keep.add s
      d["state"] = keep
  for _, sc in d{"scenes"}.obj: sc{"effects_on"}.remove_str id
  d.drop_empty "bindings"
  d.drop_empty "state"
  ok(d)

# --- switches ------------------------------------------------------------------------
#
# A switch in the document is standard (the shape the pedal's own settings
# edit: a mode, channel, CC and colours) or advanced (steps and expressions).
# The panel edits standard ones; a switch the document doesn't mention keeps
# whatever the pedal has. Switches are numbered from 1, as on the pedal.

const
  SwitchModes* = ["toggle", "momentary", "disabled"]
  FeedbackModes* = ["auto", "midi", "disabled"]
  AdvancedReasons = [("on", ""), ("color", "a light that follows a rule"),
                     ("label", "a label that follows a rule"),
                     ("blink", "blinking"), ("params", "params to edit"),
                     ("exp_mode", "")]

proc switch_title*(c: JsonNode, n: int): string =
  ## What the panel calls a switch: its name, else its id in words.
  if c != nil and c{"name"}.get_str != "": c["name"].get_str
  elif c != nil and c{"id"}.get_str != "" and c["id"].get_str != "sw" & $n: humanize(c["id"].get_str)
  else: "Switch " & $n

proc humanize_first*(s: string): string =
  ## "the choice on Switch 5" -> "The choice on Switch 5".
  if s.len == 0: s else: s[0].to_upper_ascii & s[1 .. ^1]

proc in_words*(xs: seq[string]): string =
  ## "a", "a and b", "a, b and c".
  if xs.len <= 1: xs.join("")
  else: xs[0 ..< ^1].join(", ") & " and " & xs[^1]

proc find_switch*(doc: JsonNode, n: int): JsonNode =
  for c in doc{"controls"}.get_elems:
    if c{"kind"}.get_str("switch") == "switch" and c{"index"}.get_int == n: return c

proc switch_pos(doc: JsonNode, n: int): int =
  result = -1
  for i, c in doc{"controls"}.get_elems:
    if c{"kind"}.get_str("switch") == "switch" and c{"index"}.get_int == n: return i

proc is_standard_switch*(c: JsonNode): bool =
  ## The rule `rules/document.is_standard` uses, for a switch.
  if c == nil or c.kind != JObject: return false
  for (k, _) in AdvancedReasons:
    if c.has_key(k): return false
  c{"mode"}.get_str("") in ["momentary", "toggle", "pad", "disabled"]

proc tap_cond(c: JsonNode): JsonNode = %*{"not": {"ctl": c{"id"}.get_str, "prop": "held"}}

proc has_tap*(c: JsonNode): bool =
  ## Is its release exactly "if it wasn't held: …"?
  let r = c{"on", "release"}
  r != nil and r.kind == JArray and r.len == 1 and r[0]{"op"}.get_str == "if" and
    r[0]{"cond"} == tap_cond(c) and r[0]{"else"}.get_elems.len == 0

proc advanced_reasons*(c: JsonNode): seq[string] =
  ## The advanced features a switch uses (why the pedal can't edit it), in words.
  if c == nil: return
  let on = c{"on"}
  if on != nil and on.kind == JObject:
    for ev, _ in on:
      result.add(case ev
        of "press": "steps when pressed"
        of "release": (if c.has_tap: "a tap" else: "steps when released")
        of "hold": "a hold"
        of "doubletap", "double_tap": "a double-tap"
        of "switch": "reacting to other switches"
        of "cc", "pc", "note": "reacting to MIDI"
        else: "reacting to " & ev.replace('_', ' '))
  for (k, why) in AdvancedReasons:
    if why != "" and c.has_key(k): result.add why
  if result.len == 0 and not c.is_standard_switch: result.add "settings the pedal doesn't have"

proc mentions_switch(x: JsonNode, n: int): bool =
  ## Does `x` read or set standard switch `n` (`"switch": n`) anywhere?
  if x == nil: return false
  case x.kind
  of JArray:
    for y in x:
      if mentions_switch(y, n): return true
  of JObject:
    if x{"switch"} != nil and x["switch"].kind == JInt and x["switch"].get_int == n: return true
    for _, v in x:
      if mentions_switch(v, n): return true
  else: discard

proc switch_users*(doc: JsonNode, n: int): seq[string] =
  ## The controls that read, set or react to standard switch `n`.
  for c in doc{"controls"}.get_elems:
    var hit = false
    for k in ["color", "label", "blink"]:
      if mentions_switch(c{k}, n): hit = true
    let on = c{"on"}
    if on != nil and on.kind == JObject:
      for ev, hs in on:
        if ev == "switch":
          for h in hs.get_elems:
            let m = h{"match"}
            if m == nil or (m.kind == JInt and m.get_int == n) or mentions_switch(h{"do"}, n): hit = true
        elif mentions_switch(hs, n): hit = true
    if hit and control_name(c) notin result: result.add control_name(c)
  for h in doc{"on_midi"}.get_elems:
    if mentions_switch(h, n) and "Incoming MIDI" notin result: result.add "Incoming MIDI"

proc control_refs(doc: JsonNode, id: string): seq[string] =
  ## The places that read control `id` directly (`{"ctl": id}`).
  if id == "": return
  var found: seq[string]
  walk_logic(doc, proc (n: JsonNode, where: string) =
    if n{"ctl"} != nil and n["ctl"].get_str == id and where notin found: found.add where)
  found

proc switch_ccs(doc: JsonNode): HashSet[int] =
  ## The CCs standard knobs and pedals send (the encoder and its push, pedals).
  for c in doc{"controls"}.get_elems:
    if c{"on"} != nil or c{"id"} != nil or c{"kind"}.get_str("switch") == "switch": continue
    if c{"cc"} != nil and c{"mode"}.get_str != "disabled": result.incl c["cc"].get_int
    if c{"push"} != nil and c["push"]{"send_mode"}.get_str("disabled") != "disabled":
      result.incl c["push"]{"cc"}.get_int

proc set_up_switch*(doc: JsonNode, n: int): JsonNode =
  ## A switch the document doesn't have yet: a standard toggle that lights
  ## itself when on, controlling nothing until it's given an effect.
  if doc.find_switch(n) != nil: return doc
  result = doc.copy
  result.ensure("controls", JArray)
  result["controls"].add %*{"kind": "switch", "index": n, "name": "Switch " & $n, "mode": "toggle",
                            "feedback_mode": "auto", "on_color": 2, "off_color": 1}

proc clean_switch(c: JsonNode) =
  ## Keep a standard switch's fields in range and drop what its mode doesn't use.
  let mode = c{"mode"}.get_str("toggle")
  for k in ["on_color", "off_color"]:
    if c{k} != nil: c[k] = %c[k].get_int.clamp(1, 126)
  if c{"short"} != nil and c["short"].get_str == "": c.drop "short"
  # A switch that does nothing keeps its effect only for its light to follow.
  if mode == "disabled" and c{"feedback_mode"}.get_str("midi") != "midi": c.drop "effect"
  for k in ["on_actions", "off_actions"]:
    if mode == "disabled" or (c{k} != nil and c[k].kind == JArray and c[k].len == 0): c.drop k

proc update_switch*(doc: JsonNode, n: int, patch: JsonNode): JsonNode =
  ## Change a standard switch's fields (name, short, mode, effect,
  ## on_actions, off_actions, feedback_mode, on_color, off_color). `null`
  ## removes a field.
  ## On an advanced switch only its name and short name change.
  let i = doc.switch_pos(n)
  if i < 0: return doc
  let standard = doc["controls"][i].is_standard_switch
  result = doc.copy
  let c = result["controls"][i]
  for k, v in patch:
    if not standard and k notin ["name", "short"]: continue
    if v.kind == JNull: c.drop k else: c[k] = v
  if c{"name"}.get_str == "": c["name"] = %("Switch " & $n)
  if c{"short"} != nil: c["short"] = %c["short"].get_str.substr(0, 3)
  if standard: clean_switch(c)
  elif c{"short"} != nil and c["short"].get_str == "": c.drop "short"

proc clear_switch*(doc: JsonNode, n: int): Outcome =
  ## Take a switch out of the document: the pedal keeps what it has for it.
  ## Refused while other controls read it directly.
  let i = doc.switch_pos(n)
  if i < 0: return ok(doc)
  let c = doc["controls"][i]
  var where = control_refs(doc, c{"id"}.get_str)
  where = where.filter_it(it != control_name(c))
  if where.len > 0: return refuse(doc, where)
  let d = doc.copy
  d["controls"].elems.delete(i)
  ok(d)

# --- steps, in words ----------------------------------------------------------------------
#
# What a control does, as the sentences the panel shows. The common jobs that
# take several steps fold into one ("Flip Reverb" is toggle its memory, then
# set the effect from it); anything else is said as it is.

type
  StepLine* = object
    text*: string
    depth*: int       ## how far it's indented (under an if, after a delay)

proc effect_of_memory(doc: JsonNode, st: string): string =
  ## The effect whose on/off memory `st` is ("" if none).
  for id, b in doc{"bindings"}.obj:
    if b{"state"}.get_str == st: return id

proc memory_name*(doc: JsonNode, st: string): string =
  ## A memory by what it's for: an effect's on/off, a group's pick, a
  ## switch's own on/off, else its id.
  let e = doc.effect_of_memory(st)
  if e != "": return effect_name(doc, e)
  for c in doc{"controls"}.get_elems:
    if c{"id"}.get_str != "" and c["id"].get_str & "_on" == st:
      return switch_title(c, c{"index"}.get_int)
  for g in doc{"groups"}.get_elems:
    if g{"state"}.get_str == st: return group_name(g)
  # a memory with a name that says little, which one switch changes, is that
  # switch's (its choice, if it has modes)
  if not (st.len <= 4 or st.starts_with("memory_") or st.any_it(it in {'0'..'9'})): return humanize(st)
  var by: seq[JsonNode]
  proc look(x: JsonNode): bool =
    if x == nil: return false
    case x.kind
    of JArray:
      for y in x:
        if look(y): return true
    of JObject:
      if x{"op"}.get_str in ["toggle", "set", "cycle"] and x{"target"}.get_str == st: return true
      for _, v in x:
        if look(v): return true
    else: discard
  for c in doc{"controls"}.get_elems:
    if look(c{"on"}): by.add c
  if by.len == 1:
    let who = switch_title(by[0], by[0]{"index"}.get_int)
    for s in doc{"state"}.get_elems:
      if s{"id"}.get_str == st and s{"type"}.get_str == "enum": return "the choice on " & who
    return who
  humanize(st)

proc value_text(doc: JsonNode, v: JsonNode): string =
  ## An expression, briefly.
  if v == nil: return "nothing"
  case v.kind
  of JBool: (if v.get_bool: "on" else: "off")
  of JInt: $v.get_int
  of JString: humanize(v.get_str)
  of JObject:
    if v{"get"} != nil: "the value of " & doc.memory_name(v["get"].get_str)
    elif v{"input"} != nil: "the " & humanize(v["input"].get_str)
    elif v{"switch"} != nil: "switch " & $v["switch"].get_int
    elif v{"not"} != nil: "not " & doc.value_text(v["not"])
    else: "a value worked out from memories"
  else: "a value"

proc cond_text*(doc: JsonNode, c: JsonNode): string =
  if c == nil: return "always"
  if c.kind == JObject:
    if c{"get"} != nil:
      let st = c["get"].get_str
      let e = doc.effect_of_memory(st)
      if e != "": return effect_name(doc, e) & " is on"
      for d in doc{"state"}.get_elems:
        if d{"id"}.get_str == st and d{"type"}.get_str == "bool": return doc.memory_name(st) & " is on"
      return doc.memory_name(st) & " is set"
    if c{"not"} != nil:
      let x = c["not"]
      if x.kind == JObject and x.len == 1 and x{"get"} != nil and doc.effect_of_memory(x["get"].get_str) != "":
        return effect_name(doc, doc.effect_of_memory(x["get"].get_str)) & " is off"
      if x.kind == JObject and x{"switch"} != nil: return "switch " & $x["switch"].get_int & " is off"
      if x.kind == JObject and x.len == 1 and x{"get"} != nil: return doc.memory_name(x["get"].get_str) & " is off"
      return "not (" & doc.cond_text(x) & ")"
    if c{"switch"} != nil: return "switch " & $c["switch"].get_int & " is on"
    if c{"ctl"} != nil: return humanize(c["ctl"].get_str) & " is down"
    for k in ["and", "or"]:
      if c{k} != nil and c[k].kind == JArray:
        return c[k].get_elems.map_it(doc.cond_text(it)).join(" " & k & " ")
  "a condition"

proc midi_text*(m: JsonNode): string =
  if m == nil: return "MIDI"
  let ch = if m{"channel"} != nil and m["channel"].kind == JInt: " on channel " & $m["channel"].get_int else: ""
  case m{"type"}.get_str("cc")
  of "pc": "program " & $m{"program"}.get_int & ch
  of "note": "note " & $m{"note"}.get_int & ch
  else: "CC " & $m{"cc"}.get_int & ch

proc pick_text(doc: JsonNode, gid, value: string): string =
  let g = doc.find_group(gid)
  if g == nil: return humanize(value)
  if g.is_snapshots: return scene_name(doc, value)
  let e = g{"members", value}.get_str
  if e != "": effect_name(doc, e) else: humanize(value)

proc step_lines*(doc: JsonNode, steps: JsonNode, depth = 0): seq[StepLine] =
  ## `steps` (a list of actions) as sentences.
  let xs = steps.get_elems
  var i = 0
  template line(t: string) = result.add StepLine(text: t, depth: depth)
  while i < xs.len:
    let s = xs[i]
    let op = s{"op"}.get_str
    let nxt = if i + 1 < xs.len: xs[i + 1] else: nil
    # toggle/set a memory, then set the effect from it: one step
    if op in ["toggle", "set"] and nxt != nil and nxt{"op"}.get_str == "effect" and
       nxt{"on", "get"}.get_str == s{"target"}.get_str and s{"target"}.get_str != "":
      let name = effect_name(doc, nxt{"ref"}.get_str)
      if op == "toggle": line "Flip " & name
      elif s{"value"} != nil and s["value"].kind == JBool:
        line "Turn " & name & (if s["value"].get_bool: " on" else: " off")
      else: line "Set " & name & " to " & doc.value_text(s{"value"})
      i += 2
      continue
    case op
    of "toggle": line "Flip " & doc.memory_name(s{"target"}.get_str)
    of "set": line "Set " & doc.memory_name(s{"target"}.get_str) & " to " & doc.value_text(s{"value"})
    of "effect": line "Set " & effect_name(doc, s{"ref"}.get_str) & " " & doc.value_text(s{"on"})
    of "select":
      let gid = s{"group"}.get_str
      let g = doc.find_group(gid)
      let gname = if g != nil: group_name(g) else: humanize(gid)
      if s{"value"} != nil and s["value"].kind == JString:
        line(if g != nil and g.is_snapshots: "Go to " & doc.pick_text(gid, s["value"].get_str) & " in " & gname
             else: "Pick " & doc.pick_text(gid, s["value"].get_str) & " in " & gname)
      else: line "Pick " & doc.value_text(s{"value"}) & " in " & gname
    of "cycle":
      let st = s{"target"}.get_str
      var said = false
      for g in doc{"groups"}.get_elems:
        if g{"state"}.get_str == st:
          line(if g.is_snapshots: "Next snapshot in " & group_name(g) else: "Next in " & group_name(g))
          said = true
      if not said:
        let name = doc.memory_name(st)
        line(if name.starts_with("the choice on "): "Next choice on " & name[14 .. ^1] else: "Next mode of " & name)
    of "send":
      if s{"ref"} != nil:
        let act = s{"action"}.get_str
        if act in ["on", "off"]: line "Turn " & effect_name(doc, s["ref"].get_str) & " " & act
        else: line doc.action_name(s)
      else: line "Send " & midi_text(s{"midi"})
    of "set_switch":
      line "Put switch " & $s{"switch"}.get_int & " " &
        (if s{"on"} != nil: doc.value_text(s["on"]) else: "to " & doc.value_text(s{"value"}))
    of "apply_scene": line "Apply the scene in " & doc.value_text(s{"scene"}).replace("the value of ", "")
    of "clear_scene": line "Undo the scene in " & doc.value_text(s{"scene"}).replace("the value of ", "")
    of "if":
      line "If " & doc.cond_text(s{"cond"}) & ":"
      result.add doc.step_lines(s{"then"}, depth + 1)
      if s{"else"}.get_elems.len > 0:
        line "Otherwise:"
        result.add doc.step_lines(s{"else"}, depth + 1)
    of "after":
      line "After " & $s{"ms"}.get_int & " ms:"
      result.add doc.step_lines(s{"do"}, depth + 1)
    else: line humanize(op)
    inc i

proc event_title*(ev: string, h: JsonNode = nil): string =
  case ev
  of "press": "When pressed"
  of "release": "When released"
  of "hold": "When held"
  of "doubletap", "double_tap": "When double-tapped"
  of "change": "When it moves"
  of "rotate": "When turned"
  of "click": "When clicked"
  of "switch": "When another switch changes"
  of "cc", "pc", "note": "When it hears " & (if ev == "pc": "a program change" else: ev.to_upper_ascii)
  else: "When " & humanize(ev).to_lower_ascii

proc light_rule*(doc: JsonNode, c: JsonNode): seq[tuple[colour, text: string]] =
  ## A control's light rule: each colour ("rrggbb") and when it shows.
  let col = c{"color"}
  if col == nil: return
  if col.kind == JString: return @[(col.get_str, "always")]
  proc colour_words(doc: JsonNode, v: JsonNode): (string, string) =
    ## A colour, or "" and what it depends on.
    if v != nil and v.kind == JString: return (v.get_str, "")
    if v != nil and v.kind == JObject and v{"match"} != nil:
      return ("", "a colour for each " & doc.value_text(v["match"]).replace("the value of ", "") & ", ")
    ("", "a colour worked out, ")
  for w in col{"cond"}.get_elems:
    let (hex, how) = doc.colour_words(w{"then"})
    result.add (hex, how & "while " & doc.cond_text(w{"when"}))
  if col{"else"} != nil:
    let (hex, how) = doc.colour_words(col["else"])
    result.add (hex, how & "otherwise")

# --- editing steps ------------------------------------------------------------------------
#
# A switch's steps are edited as items: one sentence each, a common job folded
# from its raw steps (`start`/`count` say which). The first step added to a
# standard switch rewrites it as steps that do the same job (`as_steps`): a
# memory of its own for on/off, its CC sent from that, and a light that
# follows it. After every edit, a switch whose steps are exactly that again
# goes back to standard (`settle`), so taking the extra steps out undoes it.

type
  StepItem* = object
    kind*: string          ## self_toggle, self_on, self_off, flip, turn_on, turn_off,
                           ## pick, next, send, or raw
    text*: string
    start*, count*: int    ## the raw steps it stands for
    effect*, group*, value*: string
    midi*: JsonNode
    lines*: seq[StepLine]  ## a raw step's sentences (an if's branches indented)

  Job* = object
    ## A step to add, as the menu offers it.
    kind*: string          ## flip, turn_on, turn_off, pick, next, send, self_toggle,
                           ## if, after, mem_flip, mem_next (`value`: the memory),
                           ## mem_set (`value` the memory, `group` the mode or on/off)
    effect*, group*, value*: string
    midi*: JsonNode
    cond*: JsonNode        ## an if's condition
    ms*: int               ## an after's delay

let default_pal = default_palette()

proc palette_hex*(i: int): string =
  ## A default palette entry as a colour ("RRGGBB").
  if i < 1 or i > default_pal.count: "000000" else: default_pal.resolve(i).to_hex

proc palette_index*(hex: string): int =
  ## The default palette entry that is this colour (0 if none is).
  for i in 1 .. default_pal.count:
    if default_pal.resolve(i).to_hex == hex.to_upper_ascii: return i

proc own_memory*(c: JsonNode): string =
  ## The memory an advanced switch keeps its own on/off in ("" for a standard one).
  if c != nil and c{"id"}.get_str != "": c["id"].get_str & "_on" else: ""

proc has_memory(d: JsonNode, st: string): bool =
  for s in d{"state"}.get_elems:
    if s{"id"}.get_str == st: return true

proc mode_values*(doc: JsonNode, st: string): seq[string] =
  for s in doc{"state"}.get_elems:
    if s{"id"}.get_str == st and s{"type"}.get_str == "enum":
      return s{"values"}.get_elems.map_it(it.get_str)

proc add_memory(d: JsonNode, st: string) =
  d.ensure("state", JArray)
  if not d.has_memory(st): d["state"].add %*{"id": st, "type": "bool", "default": false}

proc drop_memory(d: JsonNode, st: string) =
  d["state"] = %d{"state"}.get_elems.filter_it(it{"id"}.get_str != st)

proc ref_send(r: JsonNode): JsonNode =
  %*{"op": "send", "ref": r{"ref"}.get_str, "action": r{"action"}.get_str}

proc is_ref_send(s: JsonNode): bool =
  s{"op"}.get_str == "send" and s{"ref"} != nil and s.len == 3 and s{"action"} != nil

proc effect_cc(doc: JsonNode, eid: string): int =
  ## The CC an effect is turned on and off with, or -1.
  let m = doc{"bindings", eid, "bypass"}
  if m != nil and m{"type"}.get_str("cc") == "cc": m{"cc"}.get_int else: -1

proc standard_steps(doc, c: JsonNode, id: string): JsonNode =
  ## Standard switch `c` as an advanced one with id `id`, doing the same job.
  let own = id & "_on"
  let mode = c{"mode"}.get_str("toggle")
  let eff = c{"effect"}.get_str
  result = %*{"id": id, "kind": "switch", "index": c{"index"}.get_int}
  if c{"name"} != nil: result["name"] = c["name"]
  if c{"short"} != nil: result["short"] = c["short"]
  var on_sends, off_sends: seq[JsonNode]
  if eff != "":
    on_sends.add %*{"op": "send", "ref": eff, "action": "on"}
    off_sends.add %*{"op": "send", "ref": eff, "action": "off"}
  for r in c{"on_actions"}.get_elems: on_sends.add ref_send(r)
  for r in c{"off_actions"}.get_elems: off_sends.add ref_send(r)
  let on = new_j_object()
  case mode
  of "toggle":
    var press = @[%*{"op": "toggle", "target": own}]
    if on_sends.len > 0 or off_sends.len > 0:
      press.add %*{"op": "if", "cond": {"get": own}, "then": on_sends, "else": off_sends}
    on["press"] = %press
  of "momentary":
    on["press"] = %(@[%*{"op": "set", "target": own, "value": true}] & on_sends)
    on["release"] = %(@[%*{"op": "set", "target": own, "value": false}] & off_sends)
  else: discard
  let fb = c{"feedback_mode"}.get_str("midi")
  let cc = doc.effect_cc(eff)
  if fb == "midi" and cc >= 0:
    on["cc"] = %*[{"match": cc, "do": [{"op": "set", "target": own,
                                        "value": {"ge": [{"input": "value"}, 64]}}]}]
  if on.len > 0: result["on"] = on
  result["color"] =
    if fb == "disabled": %"000000"
    else: %*{"cond": [{"when": {"get": own}, "then": palette_hex(c{"on_color"}.get_int(2))}],
             "else": palette_hex(c{"off_color"}.get_int(1))}

proc steps_standard(doc, c: JsonNode): JsonNode =
  ## The standard switch advanced switch `c` is exactly, or nil: the
  ## candidate read off its steps must rewrite back into the same steps.
  let id = c{"id"}.get_str
  if id == "" or c{"kind"}.get_str("switch") != "switch": return nil
  for k, _ in c:
    if k notin ["id", "kind", "index", "name", "short", "on", "color"]: return nil
  let own = id & "_on"
  let on = c{"on"}.obj
  let press = on{"press"}.get_elems
  var mode = "disabled"
  var on_s, off_s: seq[JsonNode]
  if press.len > 0 and press[0]{"op"}.get_str == "toggle" and press[0]{"target"}.get_str == own:
    mode = "toggle"
    if press.len == 2:
      on_s = press[1]{"then"}.get_elems
      off_s = press[1]{"else"}.get_elems
  elif press.len > 0 and press[0]{"op"}.get_str == "set" and press[0]{"target"}.get_str == own:
    mode = "momentary"
    on_s = press[1 .. ^1]
    let rel = on{"release"}.get_elems
    if rel.len > 0: off_s = rel[1 .. ^1]
  let rec = %*{"kind": "switch", "index": c{"index"}.get_int, "mode": mode}
  if c{"name"} != nil: rec["name"] = c["name"]
  if c{"short"} != nil: rec["short"] = c["short"]
  # its effect: turned on first when on, off first when off
  if on_s.len > 0 and off_s.len > 0 and on_s[0].is_ref_send and off_s[0].is_ref_send and
     on_s[0]["action"].get_str == "on" and off_s[0]["action"].get_str == "off" and
     on_s[0]["ref"] == off_s[0]["ref"] and doc{"bindings", on_s[0]["ref"].get_str, "bypass"} != nil:
    rec["effect"] = on_s[0]["ref"]
    on_s = on_s[1 .. ^1]
    off_s = off_s[1 .. ^1]
  if rec{"effect"} == nil and on{"cc"} != nil:
    # its light follows an effect's CC coming in
    let cc = on["cc"]{0}{"match"}.get_int(-1)
    for eid, _ in doc{"bindings"}.obj:
      if doc.effect_cc(eid) == cc:
        rec["effect"] = %eid
        break
  for (key, xs) in [("on_actions", on_s), ("off_actions", off_s)]:
    if xs.len > 0:
      var rs: seq[JsonNode]
      for s in xs:
        if not s.is_ref_send: return nil
        rs.add %*{"ref": s["ref"], "action": s["action"]}
      rec[key] = %rs
  let col = c{"color"}
  if on{"cc"} != nil: rec["feedback_mode"] = %"midi"
  elif col != nil and col.kind == JString and col.get_str.to_upper_ascii == "000000":
    rec["feedback_mode"] = %"disabled"
  else: rec["feedback_mode"] = %"auto"
  if col != nil and col.kind == JObject:
    let on_i = palette_index(col{"cond"}{0}{"then"}.get_str)
    let off_i = palette_index(col{"else"}.get_str)
    if on_i == 0 or off_i == 0: return nil
    rec["on_color"] = %on_i
    rec["off_color"] = %off_i
  else:
    rec["on_color"] = %2
    rec["off_color"] = %1
  let back = standard_steps(doc, rec, id)
  if back{"on"}.obj != on or back{"color"} != col: return nil
  rec

proc used_elsewhere(d: JsonNode, i: int, st: string): bool =
  ## Does anything but control `i` (and the memory's own entry) mention `st`?
  let rest = d.copy
  rest["controls"].elems.delete(i)
  rest.drop_memory(st)
  ("\"" & st & "\"") in $rest

proc settle(d: JsonNode, i: int) =
  ## Tidy switch `i` after an edit: no empty handlers, and back to a standard
  ## switch when its steps are exactly one.
  let c = d["controls"][i]
  let on = c{"on"}
  if on != nil and on.kind == JObject:
    for ev in on.keys_list:
      if on[ev].kind == JArray and on[ev].len == 0: on.delete ev
    if on.len == 0: c.delete "on"
  if c.is_standard_switch: return
  let own = own_memory(c)
  let rec = steps_standard(d, c)
  if rec == nil or d.used_elsewhere(i, own): return
  var where = control_refs(d, c{"id"}.get_str)
  if where.filter_it(it != control_name(c)).len > 0: return
  clean_switch(rec)
  d["controls"].elems[i] = rec
  d.drop_memory(own)

proc as_steps*(doc: JsonNode, n: int): Outcome =
  ## A standard switch rewritten as steps doing the same job. Refused while
  ## other controls read it as a standard switch, and not done for a pad.
  let i = doc.switch_pos(n)
  if i < 0: return ok(doc)
  let c = doc["controls"][i]
  if not c.is_standard_switch or c{"mode"}.get_str == "pad": return ok(doc)
  let users = doc.switch_users(n)
  if users.len > 0: return refuse(doc, users)
  let d = doc.copy
  let id = slug("sw" & $n, all_ids(d))
  d["controls"].elems[i] = standard_steps(d, c, id)
  d.add_memory(id & "_on")
  ok(d)

proc effect_memory(d: JsonNode, eid: string): string =
  ## The memory effect `eid`'s on/off is kept in (made if it has none).
  result = d{"bindings", eid, "state"}.get_str
  if result == "" and d{"bindings", eid} != nil:
    result = slug(eid & "_on", all_ids(d))
    d.add_memory(result)
    d["bindings"][eid]["state"] = %result

proc job_steps(d: JsonNode, c: JsonNode, j: Job): seq[JsonNode] =
  case j.kind
  of "flip":
    let st = d.effect_memory(j.effect)
    @[%*{"op": "toggle", "target": st}, %*{"op": "effect", "ref": j.effect, "on": {"get": st}}]
  of "turn_on", "turn_off":
    let st = d.effect_memory(j.effect)
    @[%*{"op": "set", "target": st, "value": j.kind == "turn_on"},
      %*{"op": "effect", "ref": j.effect, "on": {"get": st}}]
  of "pick": @[%*{"op": "select", "group": j.group, "value": j.value}]
  of "next":
    let g = d.find_group(j.group)
    if g == nil or g{"state"} == nil: @[] else: @[%*{"op": "cycle", "target": g["state"].get_str}]
  of "send": @[%*{"op": "send", "midi": j.midi}]
  of "self_toggle":
    d.add_memory(own_memory(c))
    @[%*{"op": "toggle", "target": own_memory(c)}]
  of "mem_flip": @[%*{"op": "toggle", "target": j.value}]
  of "mem_next": @[%*{"op": "cycle", "target": j.value}]
  of "mem_set":
    let v = if d.mode_values(j.value).len > 0: %j.group else: %(j.group == "on")
    @[%*{"op": "set", "target": j.value, "value": v}]
  of "if": @[%*{"op": "if", "cond": j.cond, "then": [], "else": []}]
  of "after":
    let text = $d
    var k = 1
    while ("\"" & c{"id"}.get_str & "_wait" & $k & "\"") in text: inc k
    @[%*{"op": "after", "timer": c{"id"}.get_str & "_wait" & $k, "ms": max(j.ms, 10), "do": []}]
  else: @[]

type
  Where* = object
    ## Which step list: `on[ev]` (or case `k`'s `do`), then down `path`:
    ## "2/then" is the then-list of the list's third step, "2/then/0/do"
    ## the steps of the first step in that.
    ev*: string
    k*: int
    path*: string

proc at*(ev: string, k = -1, path = ""): Where = Where(ev: ev, k: k, path: path)

proc inside*(w: Where, start: int, branch: string): Where =
  ## The list `branch` ("then", "else", "do") of step `start` in list `w`.
  Where(ev: w.ev, k: w.k, path: (if w.path == "": "" else: w.path & "/") & $start & "/" & branch)

proc step_list(c: JsonNode, w: Where): JsonNode =
  ## The list being edited (made if missing).
  if c{"on"} == nil or c["on"].kind != JObject: c["on"] = new_j_object()
  let on = c["on"]
  if w.k < 0:
    if on{w.ev} == nil: on[w.ev] = new_j_array()
    result = on[w.ev]
  else: result = on[w.ev][w.k]["do"]
  if w.path != "":
    let parts = w.path.split('/')
    var i = 0
    while i + 1 < parts.len:
      let step = result[parse_int(parts[i])]
      if step{parts[i + 1]} == nil: step[parts[i + 1]] = new_j_array()
      result = step[parts[i + 1]]
      i += 2

const EncoderN* = 100   ## the step editor's number for the encoder; pedal j is EncoderN + j

proc is_standard_control*(c: JsonNode): bool

proc ctl_pos(doc: JsonNode, n: int): int =
  ## Where control `n` is: a switch (1..16), the encoder (EncoderN) or a
  ## pedal (EncoderN + j).
  result = -1
  for i, c in doc{"controls"}.get_elems:
    let kind = c{"kind"}.get_str("switch")
    if (n < EncoderN and kind == "switch" and c{"index"}.get_int == n) or
       (n == EncoderN and kind == "encoder") or
       (n > EncoderN and kind == "expression" and c{"index"}.get_int == n - EncoderN): return i

proc edit_steps(doc: JsonNode, n: int, w: Where,
                body: proc (d, c, xs: JsonNode)): Outcome =
  ## Change one of control `n`'s step lists, rewriting a standard switch as
  ## steps first, and settle it after. (A standard encoder or pedal isn't
  ## rewritten: it's edited as on the pedal.)
  let o = doc.as_steps(n)
  if o.refused.len > 0: return o
  let d = if o.doc == doc: doc.copy else: o.doc
  let i = d.ctl_pos(n)
  if i < 0: return ok(doc)
  let c0 = d["controls"][i]
  if (n < EncoderN and c0.is_standard_switch) or (n >= EncoderN and c0.is_standard_control): return ok(doc)
  let c = d["controls"][i]
  body(d, c, step_list(c, w))
  d.settle(i)
  ok(d)

proc splice(xs: JsonNode, start, count: int, with: seq[JsonNode]) =
  let e = xs.elems
  xs.elems = e[0 ..< start] & with & e[min(start + count, e.len) .. ^1]

proc add_step*(doc: JsonNode, n: int, w: Where, j: Job): Outcome =
  ## Add a step at the end of one of switch `n`'s lists.
  doc.edit_steps(n, w, proc (d, c, xs: JsonNode) =
    for s in d.job_steps(c, j): xs.add s)

proc replace_step*(doc: JsonNode, n: int, w: Where, start, count: int, j: Job): Outcome =
  doc.edit_steps(n, w, proc (d, c, xs: JsonNode) =
    xs.splice(start, count, d.job_steps(c, j)))

proc remove_step*(doc: JsonNode, n: int, w: Where, start, count: int): Outcome =
  doc.edit_steps(n, w, proc (d, c, xs: JsonNode) = xs.splice(start, count, @[]))

proc set_step_field*(doc: JsonNode, n: int, w: Where, start: int, key: string, v: JsonNode): Outcome =
  ## Change one field of a step: an if's `cond`, an after's `ms`.
  doc.edit_steps(n, w, proc (d, c, xs: JsonNode) =
    if start < xs.len: xs[start][key] = v)

proc step_items*(doc: JsonNode, c: JsonNode, steps: JsonNode): seq[StepItem]

proc move_step*(doc: JsonNode, n: int, w: Where, item, by: int): Outcome =
  ## Move item `item` of a list one place earlier (`by` = -1) or later (1).
  doc.edit_steps(n, w, proc (d, c, xs: JsonNode) =
    let items = d.step_items(c, xs)
    let other = item + by
    if item < 0 or item >= items.len or other < 0 or other >= items.len: return
    let (a, b) = (items[min(item, other)], items[max(item, other)])
    let e = xs.elems
    xs.elems = e[0 ..< a.start] & e[b.start ..< b.start + b.count] &
               e[a.start ..< a.start + a.count] & e[b.start + b.count .. ^1])

proc remove_event*(doc: JsonNode, n: int, ev: string): Outcome =
  ## Take a whole "when…" off switch `n`.
  doc.edit_steps(n, at(ev), proc (d, c, xs: JsonNode) = c["on"].delete ev)

proc is_free_memory*(doc: JsonNode, st: string): bool =
  ## A memory of its own: not an effect's on/off or a group's pick.
  if doc.effect_of_memory(st) != "": return false
  for g in doc{"groups"}.get_elems:
    if g{"state"}.get_str == st: return false
  for s in doc{"state"}.get_elems:
    if s{"id"}.get_str == st: return s{"type"}.get_str in ["bool", "enum"]

proc send_text*(m: JsonNode): string =
  ## A message with its value: "CC 20 = 127 on channel 2".
  if m == nil: return "MIDI"
  let ch = if m{"channel"} != nil and m["channel"].kind == JInt: " on channel " & $m["channel"].get_int else: ""
  let v = m{"value"}
  case m{"type"}.get_str("cc")
  of "pc": "program " & $m{"program"}.get_int & ch
  of "note": "note " & $m{"note"}.get_int & ch
  else: "CC " & $m{"cc"}.get_int & (if v != nil and v.kind == JInt: " = " & $v.get_int else: "") & ch

proc sends_only(xs: seq[JsonNode]): bool =
  xs.all_it(it{"op"}.get_str == "send")

proc step_items*(doc: JsonNode, c: JsonNode, steps: JsonNode): seq[StepItem] =
  ## A step list as items to edit, each folding the raw steps of one job.
  let own = own_memory(c)
  let xs = steps.get_elems
  var i = 0
  while i < xs.len:
    let s = xs[i]
    let op = s{"op"}.get_str
    let nxt = if i + 1 < xs.len: xs[i + 1] else: nil
    var it = StepItem(start: i, count: 1, kind: "raw")
    let tgt = s{"target"}.get_str
    if op == "toggle" and nxt != nil and nxt{"op"}.get_str == "if" and nxt{"cond"} == %*{"get": tgt} and
       nxt{"then"}.get_elems.len == 1 and nxt{"else"}.get_elems.len == 1 and
       nxt["then"][0]{"op"}.get_str == "apply_scene" and nxt["else"][0]{"op"}.get_str == "clear_scene" and
       nxt["then"][0]{"scene"} == nxt["else"][0]{"scene"}:
      # toggle, then apply the scene or undo it: one job
      it.kind = "scene_toggle"
      it.count = 2
      let which = doc.value_text(nxt["then"][0]["scene"]).replace("the value of ", "")
      it.text = "Apply the scene in " & which & ", and undo it on the next press"
      if nxt["then"][0]{"touch_amp"} == %false: it.text &= " (leaving the amp alone)"
    elif own != "" and op == "toggle" and s{"target"}.get_str == own:
      it.kind = "self_toggle"
      it.text = "Toggle on and off"
      if nxt != nil and nxt{"op"}.get_str == "if" and nxt{"cond"} == %*{"get": own} and
         nxt{"then"}.get_elems.sends_only and nxt{"else"}.get_elems.sends_only:
        it.count = 2
        let th = nxt{"then"}.get_elems
        let el = nxt{"else"}.get_elems
        let on_t = th.map_it(if it{"ref"} != nil: doc.action_name(it) else: send_text(it{"midi"}))
        let off_t = el.map_it(if it{"ref"} != nil: doc.action_name(it) else: send_text(it{"midi"}))
        let a = if th.len == 1: th[0]{"midi"} else: nil
        let b = if el.len == 1: el[0]{"midi"} else: nil
        if a != nil and b != nil and a{"type"}.get_str == "cc" and b{"type"}.get_str == "cc" and
           a{"cc"} == b{"cc"} and a{"channel"} == b{"channel"} and a{"value"} == %127 and b{"value"} == %0:
          var m = a.copy
          m.delete "value"
          it.text &= ", sending " & send_text(m) & " (127 on, 0 off)"
        elif th.len == 1 and el.len == 1 and th[0]{"ref"} != nil and th[0]{"ref"} == el[0]{"ref"} and
             th[0]{"action"} == %"on" and el[0]{"action"} == %"off":
          it.text &= ", turning " & effect_name(doc, th[0]["ref"].get_str) & " on and off"
        else:
          if on_t.len > 0: it.text &= ", sending " & on_t.in_words & " when on"
          if off_t.len > 0: it.text &= (if on_t.len > 0: " and " else: ", sending ") & off_t.in_words & " when off"
    elif own != "" and op == "set" and s{"target"}.get_str == own and
         s{"value"} == %*{"ge": [{"input": "value"}, 64]}:
      it.kind = "self_follow"
      it.text = "Count as on from 64 up, off below"
    elif own != "" and op == "set" and s{"target"}.get_str == own and s{"value"} != nil and
         s["value"].kind == JBool:
      it.kind = if s["value"].get_bool: "self_on" else: "self_off"
      it.text = if s["value"].get_bool: "Count as on" else: "Count as off"
    elif op in ["toggle", "set"] and nxt != nil and nxt{"op"}.get_str == "effect" and
         s{"target"}.get_str != "" and nxt{"on", "get"}.get_str == s{"target"}.get_str and
         (op == "toggle" or (s{"value"} != nil and s["value"].kind == JBool)):
      it.count = 2
      it.effect = nxt{"ref"}.get_str
      it.kind = if op == "toggle": "flip" elif s["value"].get_bool: "turn_on" else: "turn_off"
    elif op == "select" and s{"value"} != nil and s["value"].kind == JString:
      it.kind = "pick"
      it.group = s{"group"}.get_str
      it.value = s["value"].get_str
    elif op == "cycle" and not doc.is_free_memory(tgt):
      for g in doc{"groups"}.get_elems:
        if g{"state"}.get_str == s{"target"}.get_str and g{"id"} != nil:
          it.kind = "next"
          it.group = g["id"].get_str
    elif op in ["toggle", "cycle", "set"] and tgt != "" and doc.is_free_memory(tgt) and
         (op != "set" or (s{"value"} != nil and s["value"].kind in {JBool, JString})):
      it.value = tgt
      case op
      of "toggle": it.kind = "mem_flip"
      of "cycle": it.kind = "mem_next"
      else:
        it.kind = "mem_set"
        it.group = if s["value"].kind == JBool: (if s["value"].get_bool: "on" else: "off") else: s["value"].get_str
    elif op == "send" and s{"ref"} != nil:
      it.kind = "raw"
    elif op == "send":
      it.kind = "send"
      it.midi = s{"midi"}
      it.text = "Send " & send_text(s{"midi"})
    elif op == "if":
      it.kind = "if"
      it.text = "If " & doc.cond_text(s{"cond"})
    elif op == "after":
      it.kind = "after"
      it.value = $s{"ms"}.get_int
      it.text = "After " & it.value & " ms"
    if it.text == "":
      it.lines = doc.step_lines(%xs[i ..< i + it.count])
      if it.lines.len > 0: it.text = it.lines[0].text
    result.add it
    i += it.count

# --- a switch's light, as one rule ----------------------------------------------------------

type
  LightRule* = object
    ## A light the panel edits as a form. `follows`: "self" (the switch's
    ## own on/off), an effect id, "mem:<id>" (a memory: on/off, or a colour
    ## per mode), "always" (one colour), "none" (off). Colours are "RRGGBB".
    follows*: string
    on_hex*, off_hex*: string
    cases*: seq[(string, string)]     ## a memory with modes: mode -> colour

proc light_of*(doc: JsonNode, c: JsonNode): (bool, LightRule) =
  ## An advanced switch's light, if it's one of the rules the form edits.
  let col = c{"color"}
  if col == nil: return (true, LightRule(follows: "none"))
  if col.kind == JString:
    if col.get_str.to_upper_ascii == "000000": return (true, LightRule(follows: "none"))
    return (true, LightRule(follows: "always", on_hex: col.get_str))
  if col.kind != JObject: return
  if col{"match"} != nil:
    let m = col["match"]
    if m.kind != JObject or m.len != 1 or m{"get"} == nil: return
    let st = m["get"].get_str
    let values = doc.mode_values(st)
    if values.len == 0 or col{"cases"} == nil or col["cases"].kind != JObject: return
    var r = LightRule(follows: "mem:" & st, off_hex: col{"else"}.get_str("000000"))
    if col{"else"} != nil and col["else"].kind != JString: return
    for k, v in col["cases"]:
      if k notin values or v.kind != JString: return
    for v in values: r.cases.add (v, col["cases"]{v}.get_str(r.off_hex))
    return (true, r)
  let conds = col{"cond"}.get_elems
  if conds.len != 1 or col{"else"} == nil or col["else"].kind != JString: return
  let w = conds[0]
  if w{"when"} == nil or w["when"].kind != JObject or w["when"].len != 1 or w["when"]{"get"} == nil or
     w{"then"} == nil or w["then"].kind != JString: return
  let st = w["when"]["get"].get_str
  var follows = if st == own_memory(c): "self" else: doc.effect_of_memory(st)
  if follows == "" and doc.mode_values(st).len == 0 and doc.has_memory(st): follows = "mem:" & st
  if follows == "": return
  (true, LightRule(follows: follows, on_hex: w["then"].get_str, off_hex: col["else"].get_str))

proc set_light*(doc: JsonNode, n: int, r: LightRule): JsonNode =
  ## Give advanced switch `n` the light rule `r`.
  let i = doc.switch_pos(n)
  if i < 0 or doc["controls"][i].is_standard_switch: return doc
  result = doc.copy
  let c = result["controls"][i]
  let on_hex = if r.on_hex == "": palette_hex(2) else: r.on_hex
  let off_hex = if r.off_hex == "": palette_hex(1) else: r.off_hex
  case r.follows
  of "none": c["color"] = %"000000"
  of "always": c["color"] = %on_hex
  else:
    if r.follows.starts_with("mem:") and result.mode_values(r.follows[4 .. ^1]).len > 0:
      let st = r.follows[4 .. ^1]
      let cases = new_j_object()
      for v in result.mode_values(st):
        var hex = on_hex
        for (k, h) in r.cases:
          if k == v: hex = h
        cases[v] = %hex
      c["color"] = %*{"match": {"get": st}, "cases": cases, "else": off_hex}
    else:
      let st = if r.follows == "self": own_memory(c)
               elif r.follows.starts_with("mem:"): r.follows[4 .. ^1]
               else: result.effect_memory(r.follows)
      if r.follows == "self": result.add_memory(st)
      c["color"] = %*{"cond": [{"when": {"get": st}, "then": on_hex}], "else": off_hex}
  result.settle(i)

proc light_subjects*(doc: JsonNode, c: JsonNode): seq[(string, string)] =
  ## What a switch's light can follow, in words.
  let own = own_memory(c)
  if doc.has_memory(own): result.add ("self", "Whether it's on")
  for id, _ in doc{"bindings"}.obj: result.add (id, "Whether " & effect_name(doc, id) & " is on")
  for s in doc{"state"}.get_elems:
    let st = s{"id"}.get_str
    if st == own or doc.effect_of_memory(st) != "": continue
    case s{"type"}.get_str
    of "enum": result.add ("mem:" & st, "A colour for each mode of " & doc.memory_name(st))
    of "bool": result.add ("mem:" & st, "Whether " & doc.memory_name(st) & " is on")
    else: discard
  result.add ("always", "One colour, always")
  result.add ("none", "Nothing")

# --- a switch's label on the screen -------------------------------------------------------------

type
  LabelRule* = object
    ## `follows`: "name" (no label: the screen shows its short name), "fixed"
    ## (`text`), or "mem:<id>" (a word for each mode, `cases`).
    follows*: string
    text*: string
    cases*: seq[(string, string)]

proc label_of*(doc: JsonNode, c: JsonNode): (bool, LabelRule) =
  let l = c{"label"}
  if l == nil: return (true, LabelRule(follows: "name"))
  if l.kind == JString: return (true, LabelRule(follows: "fixed", text: l.get_str))
  if l.kind == JObject and l{"match"} != nil and l["match"].kind == JObject and l["match"].len == 1 and
     l["match"]{"get"} != nil and l{"cases"} != nil and l["cases"].kind == JObject:
    let st = l["match"]["get"].get_str
    let values = doc.mode_values(st)
    if values.len == 0 or (l{"else"} != nil and l["else"].kind != JString): return
    for k, v in l["cases"]:
      if k notin values or v.kind != JString: return
    var r = LabelRule(follows: "mem:" & st, text: l{"else"}.get_str)
    for v in values: r.cases.add (v, l["cases"]{v}.get_str(humanize(v)))
    return (true, r)

proc set_label*(doc: JsonNode, n: int, r: LabelRule): JsonNode =
  let i = doc.switch_pos(n)
  if i < 0 or doc["controls"][i].is_standard_switch: return doc
  result = doc.copy
  let c = result["controls"][i]
  case r.follows
  of "name":
    if c.has_key("label"): c.delete "label"
  of "fixed": c["label"] = %r.text
  else:
    let st = r.follows[4 .. ^1]
    let cases = new_j_object()
    for v in result.mode_values(st):
      var t = humanize(v)
      for (k, x) in r.cases:
        if k == v: t = x
      cases[v] = %t
    c["label"] = %*{"match": {"get": st}, "cases": cases}
  result.settle(i)

proc label_subjects*(doc: JsonNode, c: JsonNode): seq[(string, string)] =
  result.add ("name", "Its short name")
  result.add ("fixed", "Some text")
  for s in doc{"state"}.get_elems:
    if s{"type"}.get_str == "enum":
      result.add ("mem:" & s{"id"}.get_str, "A word for each mode of " & doc.memory_name(s{"id"}.get_str))

# --- memories ---------------------------------------------------------------------------------
#
# A memory of its own (`state`, not an effect's or a group's): on/off, or
# modes. Its id is its name (the format has no separate name), so renaming
# rewrites every place that reads or changes it.

proc free_memories*(doc: JsonNode): seq[(string, string)] =
  ## Memories of their own, with what the panel calls them.
  for s in doc{"state"}.get_elems:
    let st = s{"id"}.get_str
    if doc.is_free_memory(st): result.add (st, humanize_first(doc.memory_name(st)))

proc add_memory*(doc: JsonNode, modes: bool): tuple[doc: JsonNode, id: string] =
  ## A new memory: on/off, or with two modes.
  let d = doc.copy
  d.ensure("state", JArray)
  let taken = all_ids(d)
  var k = 1
  while ("memory_" & $k) in taken: inc k
  let id = "memory_" & $k
  if modes: d["state"].add %*{"id": id, "type": "enum", "values": ["one", "two"], "default": "one"}
  else: d["state"].add %*{"id": id, "type": "bool", "default": false}
  (d, id)

proc rewrite_memory(x: JsonNode, old, new: string) =
  ## Every read or change of memory `old`, made to `new`.
  if x == nil: return
  case x.kind
  of JArray:
    for y in x: rewrite_memory(y, old, new)
  of JObject:
    for k in ["get", "target"]:
      if x{k} != nil and x[k].kind == JString and x[k].get_str == old: x[k] = %new
    if x{"states"} != nil and x["states"].kind == JArray:
      for i in 0 ..< x["states"].len:
        if x["states"][i].kind == JString and x["states"][i].get_str == old: x["states"].elems[i] = %new
    for _, v in x: rewrite_memory(v, old, new)
  else: discard

proc rename_memory*(doc: JsonNode, st, name: string): tuple[doc: JsonNode, id: string] =
  ## Give a memory of its own a new name (its id, from the name).
  if not doc.is_free_memory(st) or name.strip == "": return (doc, st)
  let d = doc.copy
  var taken = all_ids(d)
  taken.excl st
  let id = slug(name, taken)
  if id == st: return (doc, st)
  for s in d["state"]:
    if s{"id"}.get_str == st: s["id"] = %id
  for k in ["controls", "on_midi", "snapshots", "scenes"]:
    rewrite_memory(d{k}, st, id)
  (d, id)

proc rewrite_mode(x: JsonNode, st, old, new: string) =
  ## Every place memory `st`'s mode `old` is named (set, compared, a case), made `new`.
  if x == nil: return
  case x.kind
  of JArray:
    for y in x: rewrite_mode(y, st, old, new)
  of JObject:
    if x{"op"}.get_str == "set" and x{"target"}.get_str == st and x{"value"} == %old: x["value"] = %new
    if x{"default"} == %old and x{"id"}.get_str == st: x["default"] = %new
    for k in ["eq", "ne"]:
      if x{k} != nil and x[k].kind == JArray and x[k].len == 2 and x[k][0] == %*{"get": st} and x[k][1] == %old:
        x[k].elems[1] = %new
    let m = if x{"match"} != nil: x["match"] elif x{"op"}.get_str == "match": x{"value"} else: nil
    if m == %*{"get": st} and x{"cases"} != nil and x["cases"].kind == JObject and x["cases"].has_key(old):
      var order: seq[(string, JsonNode)]
      for k, v in x["cases"]: order.add ((if k == old: new else: k), v)
      let cs = new_j_object()
      for (k, v) in order: cs[k] = v
      x["cases"] = cs
    for _, v in x: rewrite_mode(v, st, old, new)
  else: discard

proc set_modes*(doc: JsonNode, st: string, names: seq[string]): Outcome =
  ## A memory's modes, by name, in order: a changed name renames that mode
  ## everywhere; a new one is added; one taken away must be unused.
  var decl: JsonNode
  for s in doc{"state"}.get_elems:
    if s{"id"}.get_str == st and s{"type"}.get_str == "enum": decl = s
  if decl == nil: return ok(doc)
  let old = decl["values"].get_elems.map_it(it.get_str)
  let d = doc.copy
  var taken = init_hash_set[string]()
  var ids: seq[string]
  for i, n in names:
    let id = if i < old.len and humanize(old[i]) == n: old[i] else: slug(n, taken)
    taken.incl id
    ids.add id
  # modes taken away: refused while something names them
  for i in ids.len ..< old.len:
    let gone = old[i]
    var used = false
    proc look(x: JsonNode) =
      if x == nil: return
      case x.kind
      of JArray:
        for y in x: look(y)
      of JObject:
        if x{"op"}.get_str == "set" and x{"target"}.get_str == st and x{"value"} == %gone: used = true
        for k in ["eq", "ne"]:
          if x{k} != nil and x[k].kind == JArray and x[k].len == 2 and x[k][0] == %*{"get": st} and x[k][1] == %gone:
            used = true
        for _, v in x: look(v)
      else: discard
    look(doc{"controls"})
    look(doc{"on_midi"})
    if used: return refuse(doc, @["a step or condition that names " & humanize(gone)])
  for i in 0 ..< min(old.len, ids.len):
    if old[i] != ids[i]:
      for k in ["controls", "on_midi", "state"]: rewrite_mode(d{k}, st, old[i], ids[i])
  for s in d["state"]:
    if s{"id"}.get_str == st:
      s["values"] = %ids
      if s{"default"}.get_str notin ids: s["default"] = %ids[0]
  # cases for a mode that's gone go too
  proc prune(x: JsonNode) =
    if x == nil: return
    case x.kind
    of JArray:
      for y in x: prune(y)
    of JObject:
      if x{"match"} == %*{"get": st} and x{"cases"} != nil and x["cases"].kind == JObject:
        for k in x["cases"].keys_list:
          if k notin ids: x["cases"].delete k
      for _, v in x: prune(v)
    else: discard
  prune(d{"controls"})
  ok(d)

proc switch_memories*(doc: JsonNode, c: JsonNode): seq[string] =
  ## The memories of their own a control reads or changes.
  var found: seq[string]
  proc look(x: JsonNode) =
    if x == nil: return
    case x.kind
    of JArray:
      for y in x: look(y)
    of JObject:
      for k in ["get", "target"]:
        if x{k} != nil and x[k].kind == JString and doc.is_free_memory(x[k].get_str) and x[k].get_str notin found:
          found.add x[k].get_str
      for _, v in x: look(v)
    else: discard
  for k in ["on", "color", "label", "blink"]: look(c{k})
  found.filter_it(it != own_memory(c))

proc settle_for_test*(d: JsonNode, n: int) =
  ## `settle` on switch `n`, for the tests.
  let i = d.switch_pos(n)
  if i >= 0: d.settle(i)

proc free_send_cc*(doc: JsonNode): int =
  ## A CC nothing sends yet, for a new send step.
  var taken = used_ccs(doc) + switch_ccs(doc)
  proc look(x: JsonNode) =
    if x == nil: return
    case x.kind
    of JArray:
      for y in x: look(y)
    of JObject:
      if x{"op"}.get_str == "send" and x{"midi", "type"}.get_str("cc") == "cc": taken.incl x{"midi", "cc"}.get_int
      for _, v in x: look(v)
    else: discard
  look(doc{"controls"})
  look(doc{"on_midi"})
  result = 20
  while result < 127 and result in taken: inc result

# --- conditions, as subject and state ---------------------------------------------------------
#
# The conditions an if can test, each "<subject> is <state>": the switch
# itself ("it is on"), an effect, a memory (on/off, or one of its modes),
# or a standard switch through the bridge.

proc state_type(doc: JsonNode, st: string): string =
  for s in doc{"state"}.get_elems:
    if s{"id"}.get_str == st: return s{"type"}.get_str

proc cond_subjects*(doc: JsonNode, c: JsonNode): seq[(string, string)] =
  let own = own_memory(c)
  if doc.has_memory(own): result.add ("self", "This switch")
  for id, b in doc{"bindings"}.obj: result.add ("fx:" & id, effect_name(doc, id))
  for s in doc{"state"}.get_elems:
    let st = s{"id"}.get_str
    if st == own or doc.effect_of_memory(st) != "": continue
    if s{"type"}.get_str in ["bool", "enum"]: result.add ("mem:" & st, humanize_first(doc.memory_name(st)))
  for i in 1 .. 10:
    let o = doc.find_switch(i)
    if i != c{"index"}.get_int and (o == nil or o.is_standard_switch):
      result.add ("sw:" & $i, "Switch " & $i & " (standard)")

proc subject_values*(doc: JsonNode, subject: string): seq[(string, string)] =
  if subject.starts_with("mem:"):
    let st = subject[4 .. ^1]
    for s in doc{"state"}.get_elems:
      if s{"id"}.get_str == st and s{"type"}.get_str == "enum":
        var gid = ""
        for g in doc{"groups"}.get_elems:
          if g{"state"}.get_str == st: gid = g{"id"}.get_str
        for v in s{"values"}.get_elems:
          result.add (v.get_str, (if gid != "": doc.pick_text(gid, v.get_str) else: humanize(v.get_str)))
        return
  @[("on", "on"), ("off", "off")]

proc cond_of*(doc: JsonNode, c: JsonNode, cond: JsonNode): (bool, string, string) =
  ## An if's condition as (simple, subject, state); not simple: shown as words.
  if cond == nil or cond.kind != JObject: return
  var x = cond
  var neg = false
  if x.len == 1 and x{"not"} != nil:
    neg = true
    x = x["not"]
  let state = if neg: "off" else: "on"
  if x.kind == JObject and x.len == 1 and x{"get"} != nil:
    let st = x["get"].get_str
    if st == own_memory(c): return (true, "self", state)
    let e = doc.effect_of_memory(st)
    if e != "": return (true, "fx:" & e, state)
    if doc.state_type(st) == "bool": return (true, "mem:" & st, state)
  elif x.kind == JObject and x{"switch"} != nil and x{"switch"}.kind == JInt and
       (x{"prop"} == nil or x["prop"].get_str == "on") and x.len <= 2:
    return (true, "sw:" & $x["switch"].get_int, state)
  elif not neg and x.kind == JObject and x.len == 1 and x{"eq"} != nil and x["eq"].len == 2:
    let a = x["eq"][0]
    let b = x["eq"][1]
    if a.kind == JObject and a{"get"} != nil and b.kind == JString and doc.state_type(a["get"].get_str) == "enum":
      return (true, "mem:" & a["get"].get_str, b.get_str)

proc make_cond*(doc: JsonNode, c: JsonNode, subject, state: string): JsonNode =
  ## The condition "<subject> is <state>".
  var x: JsonNode
  if subject == "self": x = %*{"get": own_memory(c)}
  elif subject.starts_with("fx:"): x = %*{"get": doc{"bindings", subject[3 .. ^1], "state"}.get_str}
  elif subject.starts_with("sw:"): x = %*{"switch": parse_int(subject[3 .. ^1])}
  elif subject.starts_with("mem:"):
    let st = subject[4 .. ^1]
    if doc.state_type(st) == "enum": return %*{"eq": [{"get": st}, state]}
    x = %*{"get": st}
  else: return %true
  if state == "off": %*{"not": x} else: x

# --- the encoder and the expression pedals -----------------------------------------------------
#
# Standard ones are edited like a standard switch (what it sends, on which CC,
# whether it follows that CC coming in). The encoder has its push switch in
# `push`. A pedal's calibration is the pedal's own: the document leaves it out.

proc find_control*(doc: JsonNode, kind: string, index = 1): JsonNode =
  for c in doc{"controls"}.get_elems:
    if c{"kind"}.get_str == kind and (kind == "encoder" or c{"index"}.get_int == index): return c

proc control_pos(doc: JsonNode, kind: string, index: int): int =
  result = -1
  for i, c in doc{"controls"}.get_elems:
    if c{"kind"}.get_str == kind and (kind == "encoder" or c{"index"}.get_int == index): return i

proc is_standard_control*(c: JsonNode): bool =
  if c == nil or c.kind != JObject: return false
  for k in ["on", "color", "label", "blink", "params", "exp_mode"]:
    if c.has_key(k): return false
  c{"mode"}.get_str in ["absolute", "relative", "continuous", "momentary", "toggle"]

proc set_up_control*(doc: JsonNode, kind: string, index = 1): JsonNode =
  ## A standard encoder or expression pedal, on a free CC.
  if doc.find_control(kind, index) != nil: return doc
  result = doc.copy
  result.ensure("controls", JArray)
  let cc = result.free_send_cc
  if kind == "encoder":
    result["controls"].add %*{"kind": "encoder", "name": "Encoder", "mode": "absolute",
      "channel": "default", "cc": cc, "min": 0, "max": 127, "init": 64, "feedback_mode": "disabled",
      "push": {"name": "Encoder push", "send_mode": "disabled", "channel": "default", "cc": 0,
               "feedback_mode": "disabled"}}
  else:
    result["controls"].add %*{"kind": "expression", "index": index, "name": "Pedal " & $index,
      "mode": "continuous", "channel": "default", "cc": cc, "feedback_mode": "disabled"}

proc update_control*(doc: JsonNode, kind: string, index: int, patch: JsonNode): JsonNode =
  ## Change a standard encoder or expression pedal (`push` patches merge into
  ## the encoder's push). `null` removes a field. Advanced: only its name.
  let i = doc.control_pos(kind, index)
  if i < 0: return doc
  let standard = doc["controls"][i].is_standard_control
  result = doc.copy
  let c = result["controls"][i]
  for k, v in patch:
    if not standard and k notin ["name", "short"]: continue
    if k == "push" and v.kind == JObject:
      if c{"push"} == nil: c["push"] = new_j_object()
      let was_off = c["push"]{"send_mode"}.get_str("disabled") == "disabled"
      for pk, pv in v: c["push"][pk] = pv
      if was_off and c["push"]{"send_mode"}.get_str("disabled") != "disabled" and
         c["push"]{"cc"}.get_int == 0 and v{"cc"} == nil:
        c["push"]["cc"] = %result.free_send_cc
    elif v.kind == JNull: c.drop k
    else: c[k] = v
  for k in ["cc", "min", "max", "init"]:
    if c{k} != nil: c[k] = %c[k].get_int.clamp(0, 127)
  if c{"min"} != nil and c{"max"} != nil and c["min"].get_int > c["max"].get_int:
    c["max"] = c["min"]
  if c{"init"} != nil and c{"min"} != nil:
    c["init"] = %c["init"].get_int.clamp(c["min"].get_int, c{"max"}.get_int(127))
  if c{"push", "cc"} != nil: c["push"]["cc"] = %c["push"]["cc"].get_int.clamp(0, 127)

proc clear_control*(doc: JsonNode, kind: string, index = 1): Outcome =
  ## Take the encoder or a pedal out of the document: the pedal keeps its own.
  let i = doc.control_pos(kind, index)
  if i < 0: return ok(doc)
  let c = doc["controls"][i]
  var where = control_refs(doc, c{"id"}.get_str)
  where = where.filter_it(it != control_name(c))
  if where.len > 0: return refuse(doc, where)
  let d = doc.copy
  d["controls"].elems.delete(i)
  ok(d)

proc add_case*(doc: JsonNode, n: int, ev: string, match: int): Outcome =
  ## A new "when it hears CC `match`" (ev "cc") or "when switch `match`
  ## changes" (ev "switch") on switch `n`, with no steps yet.
  doc.edit_steps(n, at(ev), proc (d, c, xs: JsonNode) =
    xs.add %*{"match": match, "do": []})

proc set_case_match*(doc: JsonNode, n: int, ev: string, k, match: int): Outcome =
  doc.edit_steps(n, at(ev), proc (d, c, xs: JsonNode) =
    if k < xs.len: xs[k]["match"] = %match)

proc remove_case*(doc: JsonNode, n: int, ev: string, k: int): Outcome =
  doc.edit_steps(n, at(ev), proc (d, c, xs: JsonNode) =
    if k < xs.len: xs.elems.delete k)

# --- tap and hold ---------------------------------------------------------------------------------
#
# A press fires at once and a hold 2 s later, so "tapped" is a release that
# checks the switch wasn't held: `release: [if not held -> steps]`.

proc tap_list*(): Where =
  ## The steps of "when tapped".
  at("release").inside(0, "then")

proc add_tap*(doc: JsonNode, n: int): Outcome =
  ## Give switch `n` "when tapped" (refused if it already does something on release).
  let c0 = doc.find_switch(n)
  if c0 != nil and c0{"on", "release"}.get_elems.len > 0: return refuse(doc, @["its release steps"])
  doc.edit_steps(n, at("release"), proc (d, c, xs: JsonNode) =
    xs.add %*{"op": "if", "cond": tap_cond(c), "then": [], "else": []})

proc add_momentary*(doc: JsonNode, n: int, eid: string): Outcome =
  ## An effect on while switch `n` is held down: turn it on when pressed,
  ## off when released.
  let o = doc.add_step(n, at("press"), Job(kind: "turn_on", effect: eid))
  if o.refused.len > 0: return o
  o.doc.add_step(n, at("release"), Job(kind: "turn_off", effect: eid))

# --- lines between the pedal and the rig ----------------------------------------------------------
#
# What each control does to the effects, groups and snapshots, and what it
# follows, for the lines the editor draws (ADVANCED-EDITOR.md, Lines). A link
# points the way control flows: a control that acts on a thing points at it;
# one that only follows it (its light, its label, a condition) is pointed at.
# A control that does both has one link, which acts. Controls that share a
# memory of their own are linked through it (`mem:<id>`).

type
  Link* = object
    control*: string        ## "switch:N", "encoder" or "expression:J"
    target*: string         ## "effect:<id>", "group:<id>", "scene:<id>" or "mem:<id>"
    acts*: bool             ## it does something to the target (else it only follows it)
    does*: seq[tuple[event, verb: string]]  ## what it does when ("press", "flip"); `link_text` words them
    follows*: seq[string]   ## "light", "label", "checks", "hears"

proc control_key*(c: JsonNode): string =
  case c{"kind"}.get_str("switch")
  of "encoder": "encoder"
  of "expression": "expression:" & $c{"index"}.get_int
  else: "switch:" & $c{"index"}.get_int

proc msg_key(m: JsonNode, default_ch: int, any_ch = false): string =
  ## A message by type, channel and number ("cc:2:40"), "" if it has none.
  if m == nil or m.kind != JObject: return ""
  var num = -1
  for k in ["cc", "program", "note", "number"]:
    if m{k} != nil and m[k].kind == JInt:
      num = m[k].get_int
      break
  if num < 0: return ""
  let t = case m{"type"}.get_str("cc")
    of "pc", "program", "program_change": "pc"
    of "note", "note_on", "note_off": "note"
    else: "cc"
  let chn = m{"channel"}
  let ch = if any_ch: "*" elif chn != nil and chn.kind == JInt: $chn.get_int else: $default_ch
  t & ":" & ch & ":" & $num

proc event_word(c: JsonNode, ev: string): string =
  case ev
  of "press": "press"
  of "release": (if c.has_tap: "tap" else: "release")
  of "hold": "hold"
  of "doubletap", "double_tap": "double-tap"
  of "cc", "pc", "note": "MIDI in"
  of "switch": "another switch"
  of "rotate": "turn"
  of "click": "push"
  of "change": "move"
  else: ev.replace('_', ' ')

proc links*(doc: JsonNode): seq[Link] =
  let dch = doc{"device", "default_channel"}.get_int(1)
  # Each effect's messages: its on/off (or select) message, its position, its params.
  var msgs: Table[string, seq[(string, string)]]
  proc index(m: JsonNode, eid, role: string) =
    for k in [msg_key(m, dch), msg_key(m, dch, any_ch = true)]:
      if k != "": msgs.mget_or_put(k, @[]).add ("effect:" & eid, role)
  for eid, b in doc{"bindings"}.obj:
    index(b{"bypass"}, eid, "onoff")
    index(b{"select"}, eid, "pick")
    index(b{"position"}, eid, "position")
    for p in b{"params"}.get_elems:
      index(p{"midi"}, eid, "param:" & (if p{"label"}.get_str != "": p["label"].get_str else: humanize(p{"id"}.get_str)))
  var group_of_state: Table[string, JsonNode]
  for g in doc{"groups"}.get_elems:
    if g{"state"}.get_str != "": group_of_state[g["state"].get_str] = g

  proc member_target(g: JsonNode, value: string): string =
    ## A value of a group's choice as the thing it is: the member effect, or the snapshot.
    if g.is_snapshots:
      if doc{"scenes", value} != nil: return "scene:" & value
    else:
      let e = g{"members", value}
      if e != nil and e.kind == JString: return "effect:" & e.get_str
    ""

  proc state_target(st: string): string =
    let e = doc.effect_of_memory(st)
    if e != "": return "effect:" & e
    if st in group_of_state: return "group:" & group_of_state[st]["id"].get_str
    if doc.is_free_memory(st): return "mem:" & st

  var found: OrderedTable[(string, string), Link]
  proc note(ctl, target: string, ev = "", verb = "", follow = "") =
    if target == "" or target == "mem:": return
    let key = (ctl, target)
    if key notin found: found[key] = Link(control: ctl, target: target)
    var l = found[key]
    if verb != "":
      l.acts = true
      if (ev, verb) notin l.does: l.does.add (ev, verb)
    if follow != "" and follow notin l.follows: l.follows.add follow
    found[key] = l

  proc lit(x: JsonNode): string =
    if x != nil and x.kind == JString: x.get_str else: ""

  proc ref_group(x: JsonNode): JsonNode =
    ## The group an expression reads the choice of, or nil.
    if x == nil or x.kind != JObject: return nil
    if x{"group"} != nil and x{"prop"}.get_str == "active": return doc.find_group(x["group"].get_str)
    if x{"get"} != nil and x["get"].kind == JString and x["get"].get_str in group_of_state:
      return group_of_state[x["get"].get_str]

  proc reads(ctl: string, x: JsonNode, follow: string) =
    ## What expression `x` reads, followed as `follow`.
    if x == nil: return
    case x.kind
    of JArray:
      for y in x: reads(ctl, y, follow)
    of JObject:
      for k in ["eq", "ne"]:
        let pair = x{k}
        if pair != nil and pair.kind == JArray and pair.len == 2:
          for (a, b) in [(pair[0], pair[1]), (pair[1], pair[0])]:
            let g = ref_group(a)
            if g != nil and lit(b) != "":
              let t = member_target(g, lit(b))
              note(ctl, if t != "": t else: "group:" & g["id"].get_str, follow = follow)
              return
      if x{"get"} != nil and x["get"].kind == JString: note(ctl, state_target(x["get"].get_str), follow = follow)
      if x{"group"} != nil and x["group"].kind == JString and x{"prop"} != nil:
        note(ctl, "group:" & x["group"].get_str, follow = follow)
      for _, v in x: reads(ctl, v, follow)
    else: discard

  proc onoff(v: JsonNode): string =
    if v != nil and v.kind == JBool: (if v.get_bool: "on" else: "off")
    elif v != nil and v.kind == JInt: (if v.get_int >= 64: "on" else: "off")
    else: "flip"

  proc acts(ctl: string, x: JsonNode, ev: string) =
    ## What steps `x` do, run on `ev`.
    if x == nil: return
    case x.kind
    of JArray:
      for y in x: acts(ctl, y, ev)
    of JObject:
      let op = x{"op"}.get_str
      case op
      of "effect":
        note(ctl, "effect:" & x{"ref"}.get_str, ev, onoff(x{"on"}))
      of "toggle", "set", "cycle":
        let st = x{"target"}.get_str
        let e = doc.effect_of_memory(st)
        if e != "":
          note(ctl, "effect:" & e, ev, if op == "set": onoff(x{"value"}) else: "flip")
        elif st in group_of_state:
          let g = group_of_state[st]
          let t = if op == "set": member_target(g, lit(x{"value"})) else: ""
          if t != "": note(ctl, t, ev, if g.is_snapshots: "choose" else: "pick")
          else: note(ctl, "group:" & g["id"].get_str, ev, if op == "cycle": "step" else: "pick_in")
        else: note(ctl, state_target(st), ev, "set")
      of "select":
        let g = doc.find_group(x{"group"}.get_str)
        if g != nil:
          let t = member_target(g, lit(x{"value"}))
          if t != "": note(ctl, t, ev, if g.is_snapshots: "goto" else: "pick")
          else: note(ctl, "group:" & g["id"].get_str, ev, "pick_in")
      of "apply_scene", "clear_scene":
        let verb = if op == "apply_scene": "apply" else: "clear"
        let s = x{"scene"}
        if lit(s) != "": note(ctl, "scene:" & lit(s), ev, verb)
        else:
          let g = ref_group(s)
          if g != nil: note(ctl, "group:" & g["id"].get_str, ev, verb & "_chosen")
          else:
            # A scene a memory names: the box its scenes are in.
            var boxes: seq[string]
            if s != nil and s.kind == JObject and s{"get"}.kind == JString:
              for v in doc.mode_values(s["get"].get_str):
                let sc = doc{"scenes", v}
                if sc != nil:
                  let box = if sc{"group"} != nil: "group:" & sc["group"].get_str else: "scenes"
                  if box notin boxes: boxes.add box
            for box in boxes: note(ctl, box, ev, verb & "_chosen")
      of "send":
        if x{"ref"} != nil:
          let act = x{"action"}.get_str
          note(ctl, "effect:" & x["ref"].get_str, ev,
               if act in ["on", "off"]: act else: "does:" & doc.action_name(x).split(" on ")[0])
        else:
          let m = x{"midi"}
          for (t, role) in msgs.get_or_default(msg_key(m, dch)):
            note(ctl, t, ev, if role == "onoff": onoff(m{"value"}) else: role)
      else: discard
      # Conditions and values read things; steps inside run on the same event.
      for k, v in x:
        if k in ["then", "else", "do"]: acts(ctl, v, ev)
        elif k == "cases" and v.kind == JObject:
          for _, w in v: acts(ctl, w, ev)
        elif k in ["cond", "when", "value", "on", "match", "scene"]: reads(ctl, v, "checks")
    else: discard

  for c0 in doc{"controls"}.get_elems:
    let ctl = control_key(c0)
    let kind = c0{"kind"}.get_str("switch")
    var c = c0
    if kind == "switch" and c0.is_standard_switch and c0{"mode"}.get_str != "pad":
      c = standard_steps(doc, c0, "std" & $c0{"index"}.get_int)
    elif kind != "switch" and c0{"on"} == nil:
      # A standard knob or pedal: the CC it sends.
      let mode = c0{"mode"}.get_str(if kind == "encoder": "absolute" else: "continuous")
      if mode != "disabled" and c0{"cc"} != nil:
        let m = %*{"type": "cc", "cc": c0["cc"]}
        if c0{"channel"} != nil: m["channel"] = c0["channel"]
        let ev = if kind == "encoder": "turn" elif mode == "continuous": "move" else: "press"
        for (t, role) in msgs.get_or_default(msg_key(m, dch)):
          note(ctl, t, ev, if role == "onoff": "flip" else: role)
      let p = c0{"push"}
      if p != nil and p{"send_mode"}.get_str("disabled") != "disabled" and p{"cc"} != nil:
        let m = %*{"type": "cc", "cc": p["cc"]}
        if p{"channel"} != nil: m["channel"] = p["channel"]
        for (t, role) in msgs.get_or_default(msg_key(m, dch)):
          note(ctl, t, "push", if role == "onoff": "flip" else: role)
      continue
    let on = c{"on"}
    if on != nil and on.kind == JObject:
      for ev, hs in on:
        let word = event_word(c0, ev)
        if ev in ["cc", "pc", "note", "switch"]:
          for h in hs.get_elems:
            if ev != "switch" and h{"match"} != nil and h["match"].kind == JInt:
              # Listening for an effect's own message.
              let k = (if ev == "pc": "pc" elif ev == "note": "note" else: "cc") & ":*:" & $h["match"].get_int
              for (t, _) in msgs.get_or_default(k): note(ctl, t, follow = "hears")
            acts(ctl, h{"do"}, word)
        else: acts(ctl, hs, word)
    reads(ctl, c{"color"}, "light")
    reads(ctl, c{"blink"}, "light")
    reads(ctl, c{"label"}, "label")
    # Holding a switch opens its params on the pedal: whose are they?
    for p in c0{"params"}.get_elems:
      for (t, role) in msgs.get_or_default(msg_key(p{"midi"}, dch)):
        if role.starts_with("param:"): note(ctl, t, "hold", "params")
  # A standard switch hears its own CC back: its light follows what it hears.
  for k, l in found.mpairs:
    if "hears" in l.follows and l.acts and l.control.starts_with("switch:"):
      let c = doc.find_switch(parse_int(l.control[7 .. ^1]))
      if c != nil and c.is_standard_switch:
        l.follows = l.follows.filter_it(it != "hears")
        if "light" notin l.follows: l.follows.add "light"
  # A memory links controls only when more than one uses it.
  var users: CountTable[string]
  for k, l in found:
    if l.target.starts_with("mem:"): users.inc l.target
  for k, l in found:
    if l.target.starts_with("mem:") and users[l.target] < 2: continue
    result.add l

proc verb_text(v: string): string =
  case v
  of "on": "turns it on"
  of "off": "turns it off"
  of "flip": "turns it on and off"
  of "pick": "picks it"
  of "pick_in": "picks in it"
  of "step": "steps through it"
  of "choose": "chooses it"
  of "goto": "goes to it"
  of "apply": "applies it"
  of "clear": "clears it"
  of "apply_chosen": "applies the chosen one"
  of "clear_chosen": "clears the chosen one"
  of "apply_or_clear": "applies or clears it"
  of "apply_or_clear_chosen": "applies or clears the chosen one"
  of "position": "sets its position"
  of "params": "opens its params"
  of "set": "sets it"
  else:
    if v.starts_with("param:"): "sets its " & v[6 .. ^1]
    elif v.starts_with("does:"): v[5 .. ^1]
    else: v

proc link_text*(doc: JsonNode, l: Link): string =
  ## A link in words, for its line: "press: turns it on and off · light follows it".
  var events: seq[string]
  for (ev, _) in l.does:
    if ev notin events: events.add ev
  var parts: seq[string]
  for ev in events:
    var vs: seq[string]
    for (e, v) in l.does:
      if e == ev: vs.add v
    if "on" in vs and "off" in vs: vs = vs.filter_it(it notin ["on", "off"]) & @["flip"]
    if "flip" in vs: vs = vs.filter_it(it notin ["on", "off"])
    for (x, y, both) in [("apply", "clear", "apply_or_clear"), ("apply_chosen", "clear_chosen", "apply_or_clear_chosen")]:
      if x in vs and y in vs: vs = vs.filter_it(it notin [x, y]) & @[both]
    var words: seq[string]
    var params: seq[string]
    for v in vs:
      if v.starts_with("param:"): params.add v[6 .. ^1]
      elif verb_text(v) notin words: words.add verb_text(v)
    if params.len > 0: words.add "sets its " & params.join(" and ")
    parts.add (if ev != "": ev & ": " else: "") & words.join(", ")
  let light = "light" in l.follows
  let label = "label" in l.follows
  if light and label: parts.add "light and label follow it"
  elif light: parts.add "light follows it"
  elif label: parts.add "label follows it"
  if "hears" in l.follows: parts.add "listens for it"
  if "checks" in l.follows and not l.acts and not light and not label: parts.add "checks it"
  parts.join(" · ")

proc link_users*(doc: JsonNode, target: string, also: seq[string] = @[]): seq[string] =
  ## The controls linked to `target` by name ("Switch 1", "Pedal 2"), after `also`.
  result = also
  for l in doc.links:
    if l.target != target: continue
    let name =
      if l.control == "encoder": "Encoder"
      elif l.control.starts_with("expression:"): "Pedal " & l.control[11 .. ^1]
      else: "Switch " & l.control[7 .. ^1]
    if name notin result: result.add name
