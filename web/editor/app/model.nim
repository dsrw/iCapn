## The editor's document model: a v1 document (dsl/SCHEMA-V1.md) and the
## edits the editor makes to it. Pure JSON, no browser: the UI (main.nim)
## copies the document, calls these on the copy and commits it as one undo
## step; tests/test_editor_model.nim runs them natively.
##
## What the editor calls a switch's **steps** are its `press` actions, one
## editor kind each (`step_kind`). A step still missing what it acts on (gear
## not picked yet) stays in the document and is a problem (`problems`);
## `playable` leaves it out of what the pedal gets. A switch's light follows
## its first step (`auto_light`), in the two colours the switch keeps.

import std/[json, strutils, sets, tables, sequtils]
import ../../../src/icaptain/models/palette
from ../../../src/icaptain/models/config import default_palette

const
  DefaultLit* = 12
  DefaultUnlit* = 5
  Switches* = 10
  Pedals* = 2
  StepKinds* = [("toggle", "Turn on and off"), ("on", "Turn on"), ("off", "Turn off"),
                ("pick", "Pick"), ("next", "Next option"), ("prev", "Previous option"),
                ("set", "Set a knob"), ("apply", "Apply group"), ("cycle", "Cycle through groups"),
                ("trigger", "Trigger"), ("page", "Go to page")]

type
  Want* = enum
    ## What a step needs to act on.
    w_none, w_onoff, w_options, w_action, w_knob, w_group

  Slot* = object
    ## A control's place on the pedal: kind "switch" (index 1..10),
    ## "expression" (1..2) or "encoder" (index 0).
    kind*: string
    index*: int

  Problem* = object
    what*: string      ## "switch 3", "exp 1@fx", "page fx" …
    text*: string

# --- the palette: the rig's (`palette`, as palette.json's "colors"), or the default --------

proc palette_of*(d: JsonNode): Palette =
  let xs = d{"palette"}
  if xs == nil or xs.kind != JArray: return default_palette()
  for x in xs:
    result.entries.add entry(parse_hex(x{"hex"}.get_str("000000")), x{"level"}.get_int(MAX_LEVEL))

proc palette_json(p: Palette): JsonNode =
  result = new_j_array()
  for e in p.entries: result.add %*{"hex": e.base.to_hex, "level": int(e.level)}

proc hex_of*(d: JsonNode, index: int): string =
  ## A palette colour as the pedal's screen shows it, "#rrggbb".
  "#" & d.palette_of.swatch_color(index).to_hex

proc base_hex*(d: JsonNode, index: int): string = "#" & d.palette_of.base_of(index).to_hex
proc level_of*(d: JsonNode, index: int): int = d.palette_of.level_of(index)
proc colours*(d: JsonNode): int = d.palette_of.count

proc set_colour*(d: JsonNode, index: int, hex: string, level: int) =
  ## Change a palette colour (the rig gets a palette of its own).
  var p = d.palette_of
  if not p.valid_index(index): return
  p.set_base(index, parse_hex(hex))
  p.set_level(index, level)
  d["palette"] = palette_json(p)

proc add_colour*(d: JsonNode): int =
  ## Another colour at the end (a copy of the last); its number.
  var p = d.palette_of
  let last = if p.count > 0: p.entries[^1] else: entry(parse_hex("FFFFFF"))
  if not p.append(last): return 0
  d["palette"] = palette_json(p)
  p.count

proc light_numbers(n: JsonNode, acc: var seq[int]) =
  ## Every palette number a light uses.
  if n == nil: return
  case n.kind
  of JInt: acc.add n.get_int
  of JObject:
    for k, v in n.pairs:
      if k in ["lit", "unlit", "else"] and v.kind == JInt: acc.add v.get_int
      elif k == "colours": light_numbers(v, acc)
  of JArray:
    for v in n: light_numbers(v, acc)
  else: discard

proc colour_used*(d: JsonNode, index: int): bool =
  for c in d{"controls"}.get_elems:
    var xs: seq[int]
    light_numbers(c{"light"}, xs)
    if index in xs: return true

proc remove_last_colour*(d: JsonNode): bool =
  ## The last colour goes, unless a light uses it.
  var p = d.palette_of
  if p.count <= 1 or d.colour_used(p.count): return false
  p.entries.set_len(p.count - 1)
  d["palette"] = palette_json(p)
  true

proc reset_palette*(d: JsonNode) =
  if d{"palette"} != nil: d.delete "palette"

# --- small helpers --------------------------------------------------------------------

proc to_j(xs: seq[JsonNode]): JsonNode =
  result = new_j_array()
  for x in xs: result.add x

proc obj(n: JsonNode, k: string): JsonNode =
  ## n[k], made an object if missing.
  if n{k} == nil or n[k].kind != JObject: n[k] = new_j_object()
  n[k]

proc arr(n: JsonNode, k: string): JsonNode =
  if n{k} == nil or n[k].kind != JArray: n[k] = new_j_array()
  n[k]

proc drop*(n: JsonNode, k: string) =
  if n != nil and n.kind == JObject and n.has_key(k): n.delete k

proc slug(name: string): string =
  for c in name.to_lower_ascii:
    if c in {'a'..'z', '0'..'9'}: result.add c
    elif result.len > 0 and result[^1] != '_': result.add '_'
  result = result.strip(chars = {'_'})
  if result == "" or result[0] in Digits: result = "x" & result

proc new_doc*(name = "My rig"): JsonNode =
  %*{"icapn": 1, "name": name, "gear": {}, "groups": {}, "controls": [],
     "display": {"switches": true, "status": "always", "log_midi": "both"}}

# --- rigs: the editor keeps several; each has an id of its own, made when it's created ----

proc rig_id*(d: JsonNode): string = d{"editor"}{"id"}.get_str

proc set_rig_id*(d: JsonNode, id: string) =
  if d{"editor"} == nil or d["editor"].kind != JObject: d["editor"] = new_j_object()
  d["editor"]["id"] = %id

proc rig_name*(d: JsonNode): string = d{"name"}.get_str("My rig")

proc unused_name*(name: string, names: openArray[string]): string =
  ## `name`, or with a number after it if another rig has it.
  result = name
  var n = 2
  while result in names:
    result = name & " " & $n
    inc n

proc gear*(d: JsonNode, id: string): JsonNode = d{"gear"}{id}
proc group*(d: JsonNode, id: string): JsonNode = d{"groups"}{id}

proc taken(d: JsonNode, id: string): bool =
  d.gear(id) != nil or d.group(id) != nil

proc fresh_id*(d: JsonNode, name: string): string =
  ## An id from a name, unique across gear and groups.
  let base = slug(name)
  result = base
  var n = 2
  while d.taken(result):
    result = base & "_" & $n
    inc n

proc unique_name*(names: seq[string], base: string): string =
  result = base
  var n = 2
  while result in names:
    result = base & " " & $n
    inc n

proc gear_ids*(d: JsonNode): seq[string] =
  for id, _ in d{"gear"}.get_fields: result.add id

proc group_ids*(d: JsonNode): seq[string] =
  for id, _ in d{"groups"}.get_fields: result.add id

proc name_of*(n: JsonNode, fallback: string): string =
  let s = n{"name"}.get_str("")
  if s == "": fallback else: s

# --- what gear can do --------------------------------------------------------------------

proc has_onoff*(g: JsonNode): bool = g != nil and g{"on_off"} != nil
proc options*(g: JsonNode): seq[JsonNode] = (if g == nil: @[] else: g{"options"}{"list"}.get_elems)
proc knobs*(g: JsonNode): seq[JsonNode] = (if g == nil: @[] else: g{"knobs"}.get_elems)
proc actions*(g: JsonNode): seq[JsonNode] = (if g == nil: @[] else: g{"actions"}.get_elems)

proc find_id(xs: seq[JsonNode], id: string): JsonNode =
  for x in xs:
    if x{"id"}.get_str == id: return x

proc option*(g: JsonNode, id: string): JsonNode = g.options.find_id(id)
proc knob*(g: JsonNode, id: string): JsonNode = g.knobs.find_id(id)
proc action*(g: JsonNode, id: string): JsonNode = g.actions.find_id(id)

proc can*(g: JsonNode, w: Want): bool =
  if g == nil: return false
  case w
  of w_onoff: g.has_onoff
  of w_options: g.options.len > 0
  of w_action: g.actions.len > 0
  of w_knob: g.knobs.len > 0
  of w_none, w_group: true

proc does_nothing*(g: JsonNode): bool =
  not g.has_onoff and g.options.len == 0 and g.knobs.len == 0 and g.actions.len == 0

proc used_ccs(d: JsonNode, ch: int): HashSet[int] =
  for _, g in d{"gear"}.get_fields:
    if g{"channel"}.get_int(1) != ch: continue
    if g.has_onoff:
      if g["on_off"]{"cc"} != nil: result.incl g["on_off"]["cc"].get_int
      for k in ["send_on", "send_off"]:
        for m in g["on_off"]{k}.get_elems:
          if m{"cc"} != nil and m{"channel"} == nil: result.incl m["cc"].get_int
    if g{"options"}{"send"} != nil and g["options"]["send"].kind == JObject:
      result.incl g["options"]["send"]{"cc"}.get_int
    for k in g.knobs: result.incl k{"cc"}.get_int
    for a in g.actions:
      for m in a{"send"}.get_elems:
        if m{"cc"} != nil: result.incl m["cc"].get_int

proc free_cc*(d: JsonNode, ch: int, also: openArray[int] = []): int =
  ## The first CC from 20 up that nothing on this channel sends.
  let used = used_ccs(d, ch)
  result = 20
  while result in used or result in also: inc result

proc unique_item_id(xs: seq[JsonNode], name: string): string =
  let base = slug(name)
  result = base
  var n = 2
  while xs.find_id(result) != nil:
    result = base & "_" & $n
    inc n

# --- gear ----------------------------------------------------------------------------------

const Templates* = [
  ("effect", "Effect pedal", "On and off, a level knob"),
  ("amp", "Amp or modeler", "Channels by program change, a volume knob"),
  ("keys", "Keyboard or synth", "Sounds by program change"),
  ("daw", "DAW", "Play, stop and record"),
  ("looper", "Looper", "Record while held, play, undo, clear"),
  ("blank", "Something else", "Start empty and add what it can do")]

proc add_gear*(d: JsonNode, name = ""): string =
  ## New gear that does nothing yet, on the channel of the last gear.
  var names: seq[string]
  var ch = 1
  for _, g in d.obj("gear").pairs:
    names.add g{"name"}.get_str
    ch = g{"channel"}.get_int(1)
  let n = unique_name(names, if name != "": name else: "Gear")
  result = d.fresh_id(n)
  d["gear"][result] = %*{"name": n, "channel": ch}

proc cc_action(d: JsonNode, ch: int, name: string, held: bool, also: openArray[int]): JsonNode =
  let cc = d.free_cc(ch, also)
  result = %*{"id": slug(name), "name": name, "send": [{"cc": cc, "value": 127}]}
  if held: result["release"] = %*[{"cc": cc, "value": 0}]

proc apply_template*(d: JsonNode, id, tpl: string) =
  ## Fill in new gear's starting setup (and its name, if it has the default one).
  let g = d.gear(id)
  if g == nil: return
  let ch = g{"channel"}.get_int(1)
  var title = ""
  for (k, t, _) in Templates:
    if k == tpl: title = t.split(' ')[0]
  case tpl
  of "effect":
    let cc = d.free_cc(ch)
    g["on_off"] = %*{"cc": cc}
    g["knobs"] = %*[{"id": "level", "name": "Level", "cc": d.free_cc(ch, [cc])}]
  of "amp":
    g["options"] = %*{"send": "pc", "list": [{"id": "clean", "name": "Clean", "value": 0},
                      {"id": "crunch", "name": "Crunch", "value": 1}, {"id": "lead", "name": "Lead", "value": 2}]}
    g["knobs"] = %*[{"id": "volume", "name": "Volume", "cc": d.free_cc(ch)}]
  of "keys":
    g["options"] = %*{"send": "pc", "list": [{"id": "piano", "name": "Piano", "value": 0},
                      {"id": "pad", "name": "Pad", "value": 1}, {"id": "strings", "name": "Strings", "value": 2}]}
  of "daw", "looper":
    var acts = new_j_array()
    var used: seq[int]
    let names = if tpl == "daw": @[("Play", false), ("Stop", false), ("Record", false)]
                else: @[("Record", true), ("Play", false), ("Undo", false), ("Clear", false)]
    for (n, held) in names:
      let a = d.cc_action(ch, n, held, used)
      used.add a["send"][0]["cc"].get_int
      acts.add a
    g["actions"] = acts
  else: return
  let name = g{"name"}.get_str
  if name == "Gear" or (name.starts_with("Gear ") and name[5 .. ^1].all_it(it in Digits)):
    var names: seq[string]
    for oid, o in d["gear"].pairs:
      if oid != id: names.add o{"name"}.get_str
    g["name"] = %unique_name(names, title)

proc add_capability*(d: JsonNode, id: string, w: Want) =
  let g = d.gear(id)
  if g == nil: return
  let ch = g{"channel"}.get_int(1)
  case w
  of w_onoff: g["on_off"] = %*{"cc": d.free_cc(ch)}
  of w_options:
    g["options"] = %*{"send": "pc", "list": [{"id": "a", "name": "A", "value": 0}, {"id": "b", "name": "B", "value": 1}]}
  of w_knob:
    let name = "Knob " & $(g.knobs.len + 1)
    g.arr("knobs").add %*{"id": unique_item_id(g.knobs, name), "name": name, "cc": d.free_cc(ch)}
  of w_action:
    let name = "Action " & $(g.actions.len + 1)
    var a = d.cc_action(ch, name, false, [])
    a["id"] = %unique_item_id(g.actions, name)
    g.arr("actions").add a
  else: discard

proc remove_capability*(d: JsonNode, id: string, w: Want) =
  let g = d.gear(id)
  if g == nil: return
  case w
  of w_onoff: g.drop "on_off"
  of w_options: g.drop "options"
  else: discard
  if g{"start"} != nil:
    if w == w_onoff: g["start"].drop "on"
    if w == w_options: g["start"].drop "option"

proc add_option*(g: JsonNode) =
  let n = g.options.len
  let name = "Option " & $(n + 1)
  g.obj("options").arr("list").add %*{"id": unique_item_id(g.options, name), "name": name, "value": n}

proc option_send*(g: JsonNode): string =
  ## "pc" or "cc".
  let s = g{"options"}{"send"}
  if s != nil and s.kind == JObject: "cc" else: "pc"

# A gear action as one message the editor edits: CC (value), PC or note
# (velocity), and "held": a release on letting go (CC 0, or note off).

proc action_kind*(a: JsonNode): string =
  let m = a{"send"}{0}
  if m{"pc"} != nil: "pc" elif m{"note"} != nil: "note" else: "cc"

proc action_number*(a: JsonNode): int =
  let m = a{"send"}{0}
  if m{"pc"} != nil: m["pc"].get_int elif m{"note"} != nil: m["note"].get_int else: m{"cc"}.get_int

proc action_value*(a: JsonNode): int =
  let m = a{"send"}{0}
  if m{"note"} != nil: m{"velocity"}.get_int(100) else: m{"value"}.get_int(127)

proc action_held*(a: JsonNode): bool = a{"release"}.get_elems.len > 0

proc action_custom*(a: JsonNode): bool =
  ## Sends more than the editor shows (several messages, another channel).
  a{"send"}.get_elems.len > 1 or a{"send"}{0}{"channel"} != nil

proc set_action_message*(a: JsonNode, kind: string, number, value: int, held: bool) =
  case kind
  of "pc":
    a["send"] = %*[{"pc": number}]
    a.drop "release"
  of "note":
    a["send"] = %*[{"note": number, "velocity": value}]
    if held: a["release"] = %*[{"note_off": number}] else: a.drop "release"
  else:
    a["send"] = %*[{"cc": number, "value": value}]
    if held: a["release"] = %*[{"cc": number, "value": 0}] else: a.drop "release"

# --- controls ------------------------------------------------------------------------------

const FirstPage = """{"id": "main", "name": "Main"}"""

proc pages*(d: JsonNode): seq[JsonNode] =
  ## The pedal's pages. Without any it has one, "Main" (not written down
  ## until it's renamed or a second is added).
  result = d{"pages"}.get_elems
  if result.len == 0: result = @[parse_json(FirstPage)]

proc ensure_pages*(d: JsonNode): JsonNode =
  ## The pages, written down.
  if d{"pages"}.get_elems.len == 0: d["pages"] = %*[parse_json(FirstPage)]
  d["pages"]

proc paged*(d: JsonNode): bool = d.pages.len >= 2

proc page_ids*(d: JsonNode): seq[string] =
  for p in d.pages: result.add p{"id"}.get_str

proc page_index*(d: JsonNode, id: string): int = d.page_ids.find(id)

proc slot_of*(c: JsonNode): Slot =
  let k = c{"kind"}.get_str
  Slot(kind: k, index: (if k == "encoder": 0 else: c{"index"}.get_int(0)))

proc control*(d: JsonNode, s: Slot, page = ""): JsonNode =
  ## The control in a slot as it is on `page` (with one page: the only one).
  ## nil when there's none.
  for c in d{"controls"}.get_elems:
    if c.slot_of != s: continue
    if not d.paged or c{"page"} == nil or c["page"].get_str == page: return c

proc shared*(d: JsonNode, s: Slot): bool =
  ## The same on every page (with several pages).
  if not d.paged: return false
  for c in d{"controls"}.get_elems:
    if c.slot_of == s and c{"page"} == nil: return true

proc ensure_control*(d: JsonNode, s: Slot, page = ""): JsonNode =
  ## The control in a slot on a page, made if it isn't there.
  result = d.control(s, page)
  if result != nil: return
  result = %*{"kind": s.kind}
  if s.kind != "encoder": result["index"] = %s.index
  if d.paged and s.kind == "switch": result["page"] = %page
  d.arr("controls").add result

proc all_controls*(d: JsonNode): seq[JsonNode] =
  ## Every control, on every page, and those kept under a shared switch.
  result = d{"controls"}.get_elems
  for c in d{"editor"}{"kept"}.get_elems: result.add c

proc clear_control*(d: JsonNode, c: JsonNode) =
  ## A switch back to doing nothing (on its page).
  var keep = new_j_array()
  for x in d{"controls"}.get_elems:
    if x != c: keep.add x
  d["controls"] = keep

# --- steps ---------------------------------------------------------------------------------

proc step_kind*(a: JsonNode): string =
  ## The editor's kind for an action ("" for one it doesn't show as a step).
  case a{"op"}.get_str
  of "toggle": (if a{"target"} != nil: "" else: "toggle")
  of "turn":
    if a{"on"} != nil and a["on"].kind == JBool: (if a["on"].get_bool: "on" else: "off") else: ""
  of "pick", "next", "prev", "apply", "cycle", "trigger", "page": a["op"].get_str
  of "knob": (if a{"value"} != nil and a["value"].kind == JInt: "set" else: "")
  else: ""

proc want*(kind: string): Want =
  case kind
  of "toggle", "on", "off": w_onoff
  of "pick", "next", "prev": w_options
  of "trigger": w_action
  of "set": w_knob
  of "apply", "cycle": w_group
  else: w_none

proc new_step*(kind: string, prev: JsonNode = nil): JsonNode =
  ## A step of a kind, keeping the gear (or group) of `prev` when it still fits.
  result = case kind
    of "on": %*{"op": "turn", "on": true}
    of "off": %*{"op": "turn", "on": false}
    of "set": %*{"op": "knob", "value": 64}
    of "cycle": %*{"op": "cycle", "groups": []}
    of "page": %*{"op": "page", "to": "next"}
    else: %*{"op": kind}
  if prev != nil and want(kind) == want(prev.step_kind) and want(kind) notin {w_none, w_group}:
    if prev{"gear"} != nil: result["gear"] = prev["gear"]
  if prev != nil and kind == "apply" and prev{"group"} != nil: result["group"] = prev["group"]

proc set_step_target*(d: JsonNode, a: JsonNode, id: string) =
  ## Point a step at gear or a group (added to a cycle's list), with the
  ## gear's first option, action or knob.
  case a.step_kind
  of "cycle":
    if %id notin a.arr("groups").elems: a["groups"].add %id
    # groups cycled through are places (verse, chorus): the pedal shows the one it's in
    if d.group(id) != nil and d.group(id){"show"} == nil: d.group(id)["show"] = %true
  of "apply": a["group"] = %id
  else:
    a["gear"] = %id
    let g = d.gear(id)
    case a.step_kind
    of "pick": a["option"] = %(if g.options.len > 0: g.options[0]{"id"}.get_str else: "")
    of "trigger": a["action"] = %(if g.actions.len > 0: g.actions[0]{"id"}.get_str else: "")
    of "set":
      a["knob"] = %(if g.knobs.len > 0: g.knobs[0]{"id"}.get_str else: "")
      if a{"value"} == nil: a["value"] = %64
    else: discard

proc step_targets*(a: JsonNode): seq[(string, string)] =
  ## ("gear" | "group", id) a step acts on.
  case a.step_kind
  of "cycle":
    for g in a{"groups"}.get_elems: result.add ("group", g.get_str)
  of "apply":
    if a{"group"} != nil: result.add ("group", a["group"].get_str)
  of "page", "": discard
  else:
    if a{"gear"} != nil: result.add ("gear", a["gear"].get_str)

proc step_missing*(d: JsonNode, a: JsonNode): string =
  ## Why a step can't run yet ("" when it can).
  let k = a.step_kind
  case k
  of "": return ""
  of "page":
    let to = a{"to"}.get_str("next")
    if to notin ["next", "prev"] and d.page_index(to) < 0: return "goes to a page that's gone"
  of "cycle":
    if a{"groups"}.get_elems.len == 0: return "has no groups to cycle through"
    for g in a["groups"]:
      if d.group(g.get_str) == nil: return "cycles through a group that's gone"
  of "apply":
    if d.group(a{"group"}.get_str) == nil: return "has no group picked"
  else:
    let g = d.gear(a{"gear"}.get_str)
    if g == nil: return "has no gear picked"
    if not g.can(want(k)): return "uses gear that can't do that"
    case k
    of "pick":
      if g.option(a{"option"}.get_str) == nil: return "has no option picked"
    of "trigger":
      if g.action(a{"action"}.get_str) == nil: return "has no action picked"
    of "set":
      if g.knob(a{"knob"}.get_str) == nil: return "has no knob picked"
    else: discard
  ""

proc steps*(c: JsonNode, ev = "press"): JsonNode =
  ## The control's actions for an event (made if missing).
  c.obj("on").arr(ev)

# A switch (or an expression jack's switch) is toggle or momentary. Toggle:
# its steps run on each press. Momentary: they run on press and are undone
# when it's let go, so only steps that can be undone fit: turning gear on or
# off, and triggering an action (whose let-go message the pedal sends anyway).
# Momentary is written as a `release` list, which the editor keeps as the
# undoing of the press steps.

const MomentaryKinds* = ["toggle", "on", "off", "trigger"]

proc momentary*(c: JsonNode): bool = c{"on"}{"release"} != nil

proc undo_steps*(press: JsonNode): JsonNode =
  ## What letting go of a momentary switch does: the press steps undone, last first.
  result = new_j_array()
  for k in countdown(press.len - 1, 0):
    let a = press[k]
    if a{"gear"} == nil: continue
    case a.step_kind
    of "toggle": result.add %*{"op": "toggle", "gear": a["gear"]}
    of "on": result.add %*{"op": "turn", "gear": a["gear"], "on": false}
    of "off": result.add %*{"op": "turn", "gear": a["gear"], "on": true}
    else: discard

proc release_follows*(c: JsonNode): bool =
  ## A momentary switch's release is the undoing of its press (or it's toggle).
  not c.momentary or c["on"]["release"] == undo_steps(c{"on"}{"press"}.get_elems.to_j)

proc set_momentary*(c: JsonNode, on: bool) =
  if on: c.obj("on")["release"] = undo_steps(c.steps("press"))
  elif c{"on"} != nil: c["on"].drop "release"

proc sync_release*(c: JsonNode) =
  if c.momentary: c["on"]["release"] = undo_steps(c.steps("press"))

# --- lights --------------------------------------------------------------------------------

proc light_colours*(c: JsonNode): (int, int) =
  ## The switch's lit and unlit palette indices.
  let l = c{"light"}
  if l != nil and l.kind == JInt: return (l.get_int, l.get_int)
  (l{"lit"}.get_int(DefaultLit), l{"unlit"}.get_int(DefaultUnlit))

proc light_when*(d: JsonNode, a: JsonNode): JsonNode =
  ## When a switch whose first step is `a` is lit: an expression, or
  ## %"down" (lit while pressed).
  if a == nil or d.step_missing(a) != "": return %"down"
  case a.step_kind
  of "toggle", "on", "off": %*{"on": a["gear"]}
  of "pick": %*{"eq": [{"option": a["gear"]}, a["option"]]}
  of "apply": %*{"group": a["group"]}
  of "cycle":
    var any = new_j_array()
    for g in a["groups"]: any.add %*{"group": g}
    if any.len == 1: any[0] else: %*{"or": any}
  of "set": %*{"eq": [{"knob": a["gear"], "id": a["knob"]}, a{"value"}]}
  of "page":
    let to = a{"to"}.get_str("next")
    if to in ["next", "prev"]: %"down" else: %*{"on_page": to}
  else: %"down"

proc derived_light*(d: JsonNode, c: JsonNode, lit, unlit: int): JsonNode =
  ## The light the editor gives a switch: following its first step.
  let first = c{"on"}{"press"}{0}
  if first == nil: return nil
  let w = d.light_when(first)
  if w.kind == JString: %*{"while": "down", "lit": lit, "unlit": unlit}
  else: %*{"when": w, "lit": lit, "unlit": unlit}

proc follows*(d: JsonNode, c: JsonNode): bool =
  ## The switch's light is the one the editor would give it (or there's none).
  let l = c{"light"}
  if l == nil: return true
  let (lit, unlit) = light_colours(c)
  l == d.derived_light(c, lit, unlit)

proc light_sound(d: JsonNode, n: JsonNode): bool =
  ## Everything a light reads is there: gear that turns on and off, has
  ## options or that knob, groups, pages.
  case n.kind
  of JObject:
    for k, v in n.pairs:
      case k
      of "on":
        if v.kind == JString and not d.gear(v.get_str).has_onoff: return false
      of "option":
        if v.kind == JString and d.gear(v.get_str).options.len == 0: return false
      of "knob":
        if v.kind == JString and d.gear(v.get_str).knob(n{"id"}.get_str) == nil: return false
      of "group":
        if v.kind == JString and d.group(v.get_str) == nil: return false
      of "on_page":
        if d.page_index(v.get_str) < 0: return false
      of "eq":
        let o = v{0}{"option"}
        if o != nil and v{1}.kind == JString and d.gear(o.get_str).option(v[1].get_str) == nil: return false
      of "by":
        if d.gear(v{"option"}.get_str).options.len == 0: return false
      else: discard
      if not d.light_sound(v): return false
  of JArray:
    for v in n:
      if not d.light_sound(v): return false
  else: discard
  true

proc auto_light*(d: JsonNode, c: JsonNode, lit = 0, unlit = 0) =
  ## The switch's light follows its first step from now on, in its colours
  ## (or new ones). For an edit to its steps or colours: a light of its own
  ## (`by` an option, a condition from a file) gives way.
  if c == nil or c{"kind"}.get_str != "switch": return
  var (l, u) = light_colours(c)
  if lit > 0: l = lit
  if unlit > 0: u = unlit
  let x = d.derived_light(c, l, u)
  if x == nil:
    if lit > 0 or unlit > 0: c["light"] = %*{"while": "down", "lit": l, "unlit": u}
    else: c.drop "light"
  else: c["light"] = x

proc lit_text*(d: JsonNode, c: JsonNode): string =
  ## "while Drive is on", for the switch panel.
  let l = c{"light"}
  if l == nil: return "never"
  if l.kind == JInt: return "always"
  if l{"by"} != nil: return "by " & d.gear(l["by"]{"option"}.get_str).name_of("?") & "'s option"
  if l{"while"} != nil: return "while pressed"
  let w = l{"when"}
  if w{"on"} != nil: return "while " & d.gear(w["on"].get_str).name_of("?") & " is on"
  if w{"group"} != nil: return "while the rig matches " & d.group(w["group"].get_str).name_of("?")
  if w{"or"} != nil: return "while the rig matches any of its groups"
  if w{"on_page"} != nil:
    for p in d.pages:
      if p{"id"}.get_str == w["on_page"].get_str: return "while the pedal is on " & p.name_of("?")
  if w{"eq"} != nil:
    let a = w["eq"][0]
    if a{"option"} != nil:
      let g = d.gear(a["option"].get_str)
      return "while " & g.name_of("?") & " is on " & g.option(w["eq"][1].get_str).name_of("?")
    if a{"knob"} != nil:
      let g = d.gear(a["knob"].get_str)
      return "while " & g.name_of("?") & " " & g.knob(a["id"].get_str).name_of("?") & " is at " & $w["eq"][1].get_int
  "when its condition holds"

# --- groups ----------------------------------------------------------------------------------

proc add_group*(d: JsonNode): string =
  var names: seq[string]
  for _, g in d.obj("groups").pairs: names.add g{"name"}.get_str
  let n = unique_name(names, "Group")
  result = d.fresh_id(n)
  d["groups"][result] = %*{"name": n, "sets": {}}

proc member_default*(g: JsonNode): JsonNode =
  ## What a group sets on gear just added to it: how it starts.
  result = new_j_object()
  if g.has_onoff: result["on"] = %g{"start"}{"on"}.get_bool(false)
  if g.options.len > 0: result["option"] = %g{"start"}{"option"}.get_str(g.options[0]{"id"}.get_str)

proc toggle_member*(d: JsonNode, gid, gear_id: string) =
  let s = d.group(gid).obj("sets")
  if s{gear_id} != nil: s.delete gear_id
  else: s[gear_id] = member_default(d.gear(gear_id))

# --- what uses what --------------------------------------------------------------------------

proc control_targets*(c: JsonNode): seq[(string, string)] =
  ## ("gear" | "group", id) a control acts on: its steps, the knob it moves.
  for ev in ["press", "release"]:
    for a in c{"on"}{ev}.get_elems:
      for t in a.step_targets:
        if t notin result: result.add t
  for a in c{"on"}{"change"}.get_elems:
    if a{"gear"} != nil and ("gear", a["gear"].get_str) notin result: result.add ("gear", a["gear"].get_str)
  if c{"knob"}{"gear"} != nil and c{"turn"}.get_str == "midi":
    let t = ("gear", c["knob"]["gear"].get_str)
    if t notin result: result.add t

proc groups_with*(d: JsonNode, gear_id: string): seq[string] =
  for id, g in d{"groups"}.get_fields:
    if g{"sets"}{gear_id} != nil: result.add id

proc controls_using*(d: JsonNode, what, id: string): seq[JsonNode] =
  ## Controls (on every page) acting on gear or a group.
  for c in d{"controls"}.get_elems:
    if (what, id) in c.control_targets: result.add c

proc matches*(d: JsonNode, gid: string, on: Table[string, bool], option: Table[string, string],
              knob: Table[string, int]): bool =
  ## The rig is as the group says (given what the pedal last sent).
  let g = d.group(gid)
  if g == nil: return false
  var checked = 0
  for id, s in g{"sets"}.get_fields:
    let gd = d.gear(id)
    if gd == nil: continue
    if s{"on"} != nil and gd.has_onoff:
      inc checked
      if on.get_or_default(id) != s["on"].get_bool: return false
    if s{"option"} != nil and gd.options.len > 0:
      inc checked
      if option.get_or_default(id) != s["option"].get_str: return false
    for k, v in s{"knobs"}.get_fields:
      inc checked
      if knob.get_or_default(id & "." & k, -1) != v.get_int: return false
  checked > 0

# --- keeping references sound ------------------------------------------------------------------

proc fix_step(d: JsonNode, a: JsonNode) =
  ## A step whose gear lost what it needs loses its gear; a missing option,
  ## action or knob becomes the first one.
  let k = a.step_kind
  case want(k)
  of w_none:
    if k == "page":
      let to = a{"to"}.get_str("next")
      if to notin ["next", "prev"] and d.page_index(to) < 0: a["to"] = %"next"
  of w_group:
    if k == "apply" and a{"group"} != nil and d.group(a["group"].get_str) == nil: a.drop "group"
    if k == "cycle":
      var keep = new_j_array()
      for g in a{"groups"}.get_elems:
        if d.group(g.get_str) != nil: keep.add g
      a["groups"] = keep
  else:
    if a{"gear"} == nil: return
    let g = d.gear(a["gear"].get_str)
    if not g.can(want(k)):
      for key in ["gear", "option", "action", "knob"]: a.drop key
      return
    case k
    of "pick":
      if g.option(a{"option"}.get_str) == nil: a["option"] = g.options[0]["id"]
    of "trigger":
      if g.action(a{"action"}.get_str) == nil: a["action"] = g.actions[0]["id"]
    of "set":
      if g.knob(a{"knob"}.get_str) == nil: a["knob"] = g.knobs[0]["id"]
    else: discard

proc prune*(d: JsonNode) =
  ## After gear, a group or a page changed or went: every reference that
  ## no longer fits is dropped or moved to what's there. A light following
  ## its switch's first step keeps following; one reading something that's
  ## gone starts to.
  var was, was_release: seq[bool]
  for c in d.all_controls:
    was.add d.follows(c)
    was_release.add c.release_follows
  for k, c in d.all_controls:
    for ev in ["press", "release"]:
      for a in c{"on"}{ev}.get_elems: d.fix_step(a)
    if was_release[k]: c.sync_release
    for a in c{"on"}{"change"}.get_elems:
      if a{"op"}.get_str == "knob" and a{"gear"} != nil:
        let g = d.gear(a["gear"].get_str)
        if g == nil or g.knobs.len == 0:
          for key in ["gear", "knob"]: a.drop key
        elif g.knob(a{"knob"}.get_str) == nil: a["knob"] = g.knobs[0]["id"]
    if c{"knob"} != nil:
      let g = d.gear(c["knob"]{"gear"}.get_str)
      if g == nil or g.knobs.len == 0: c.drop "knob"
      elif g.knob(c["knob"]{"knob"}.get_str) == nil: c["knob"]["knob"] = g.knobs[0]["id"]
    if c{"edit_knobs"} != nil:
      var keep = new_j_array()
      for e in c["edit_knobs"]:
        if d.gear(e{"gear"}.get_str).knob(e{"knob"}.get_str) != nil: keep.add e
      c["edit_knobs"] = keep
    if was[k] or not d.light_sound(c{"light"}): d.auto_light(c)
  for _, gr in d{"groups"}.get_fields:
    let sets = gr.obj("sets")
    var gone: seq[string]
    for id, s in sets.pairs:
      let g = d.gear(id)
      if g == nil:
        gone.add id
        continue
      if not g.has_onoff: s.drop "on"
      elif s{"on"} == nil: s["on"] = %false
      if g.options.len == 0: s.drop "option"
      elif g.option(s{"option"}.get_str) == nil: s["option"] = g.options[0]["id"]
      if s{"action"} != nil and g.action(s["action"].get_str) == nil: s.drop "action"
      if s{"knobs"} != nil:
        var ks: seq[string]
        for k, _ in s["knobs"].pairs:
          if g.knob(k) == nil: ks.add k
        for k in ks: s["knobs"].delete k
    for id in gone: sets.delete id
  for a in d{"start"}.get_elems: d.fix_step(a)
  for _, g in d{"gear"}.get_fields:
    if g{"start"}{"option"} != nil and g.option(g["start"]["option"].get_str) == nil: g["start"].drop "option"
    if g{"start"}{"knobs"} != nil:
      var ks: seq[string]
      for k, _ in g["start"]["knobs"].pairs:
        if g.knob(k) == nil: ks.add k
      for k in ks: g["start"]["knobs"].delete k
    for o in g.options:
      if o{"turns_on"} != nil and d.gear(o["turns_on"].get_str) == nil: o.drop "turns_on"

proc delete_gear*(d: JsonNode, id: string) =
  d{"gear"}.drop id
  d.prune

proc delete_group*(d: JsonNode, id: string) =
  d{"groups"}.drop id
  d.prune

# --- pages ---------------------------------------------------------------------------------

proc add_page*(d: JsonNode): string =
  ## Another page, of empty switches. The first time, the switches the
  ## pedal has become the first page's.
  if not d.paged:
    let first = d.ensure_pages[0]{"id"}.get_str
    for c in d{"controls"}.get_elems:
      if c{"kind"}.get_str == "switch": c["page"] = %first
  var names, ids: seq[string]
  for p in d.pages:
    names.add p{"name"}.get_str
    ids.add p{"id"}.get_str
  let name = unique_name(names, "Page " & $(d.pages.len + 1))
  result = slug(name)
  var n = 2
  while result in ids:
    result = slug(name) & "_" & $n
    inc n
  d["pages"].add %*{"id": result, "name": name}

proc move_page*(d: JsonNode, id: string, by: int) =
  let p = d.page_index(id)
  let q = p + by
  if p < 0 or q notin 0 ..< d.pages.len: return
  let x = d["pages"][p]
  d["pages"].elems[p] = d["pages"][q]
  d["pages"].elems[q] = x

proc delete_page*(d: JsonNode, id: string) =
  ## A page and its own switches go. Down to one page, the pedal has no
  ## pages again: its switches (the shared ones winning) are just the switches.
  if d.page_index(id) < 0 or not d.paged: return
  var keep = new_j_array()
  for p in d.pages:
    if p{"id"}.get_str != id: keep.add p
  d["pages"] = keep
  var ctls = new_j_array()
  for c in d{"controls"}.get_elems:
    if c{"page"}.get_str != id: ctls.add c
  d["controls"] = ctls
  if d{"editor"}{"kept"} != nil:
    var kept = new_j_array()
    for c in d["editor"]["kept"]:
      if c{"page"}.get_str != id: kept.add c
    d["editor"]["kept"] = kept
  if d.pages.len < 2:
    if d{"editor"} != nil:
      d["editor"].drop "kept"
      if d["editor"].len == 0: d.drop "editor"
    var shared: HashSet[string]
    for c in d["controls"]:
      if c{"page"} == nil: shared.incl $c.slot_of
    var only = new_j_array()
    for c in d["controls"]:
      if c{"page"} != nil:
        if $c.slot_of in shared: continue
        c.drop "page"
      only.add c
    d["controls"] = only
  d.prune

proc set_shared*(d: JsonNode, s: Slot, page: string, on: bool) =
  ## Make a switch the same on every page (from this page's), or give each
  ## page its own again. The pages' own switches are kept while it's shared.
  if not d.paged or s.kind != "switch" or d.shared(s) == on: return
  let kept = d.obj("editor").arr("kept")
  var ctls = new_j_array()
  if on:
    var mine: JsonNode = nil
    for c in d{"controls"}.get_elems:
      if c.slot_of == s:
        if c{"page"}.get_str == page: mine = c
        else: kept.add c
      else: ctls.add c
    if mine == nil: mine = %*{"kind": "switch", "index": s.index}
    mine.drop "page"
    ctls.add mine
  else:
    for c in d{"controls"}.get_elems:
      if c.slot_of == s and c{"page"} == nil: c["page"] = %page
      ctls.add c
    var still = new_j_array()
    for c in kept:
      if c.slot_of != s: still.add c
      elif c{"page"}.get_str != page and d.page_index(c{"page"}.get_str) >= 0: ctls.add c
    d["editor"]["kept"] = still
  d["controls"] = ctls
  if d["editor"]["kept"].len == 0: d["editor"].drop "kept"
  if d["editor"].len == 0: d.drop "editor"

proc goes_elsewhere*(d: JsonNode, page: string): bool =
  ## Some control on this page leaves it.
  if not d.paged: return true
  for c in d{"controls"}.get_elems:
    if c.slot_of.kind == "encoder" and c{"turn"}.get_str == "page": return true
    if c{"page"} != nil and c["page"].get_str != page: continue
    for ev in ["press", "release"]:
      for a in c{"on"}{ev}.get_elems:
        if a.step_kind == "page": return true
  false

# --- hold to edit ------------------------------------------------------------------------------

proc default_edit_knobs*(d: JsonNode, c: JsonNode): JsonNode =
  ## The first three knobs of the first gear the switch acts on that has any.
  result = new_j_array()
  for (what, id) in c.control_targets:
    if what != "gear": continue
    let g = d.gear(id)
    if g.knobs.len == 0: continue
    for k in g.knobs:
      if result.len < 3: result.add %*{"gear": id, "knob": k["id"]}
    return

proc edit_knobs*(d: JsonNode, c: JsonNode): JsonNode =
  if c{"edit_knobs"} != nil: c["edit_knobs"] else: d.default_edit_knobs(c)

# --- what the pedal gets, and what's wrong ------------------------------------------------------

proc playable*(doc: JsonNode): JsonNode =
  ## The document as the pedal gets it: unfinished steps left out, every
  ## switch's knobs to edit filled in, nothing only the editor keeps but the
  ## rig's id (the pedal's config carries it, PEDAL-CONNECT.md).
  let d = doc.copy
  d.drop "editor"
  if doc.rig_id != "": d["editor"] = %*{"id": doc.rig_id}
  if d{"start"} != nil:                       # start steps, the same as a control's
    var keep = new_j_array()
    for a in d["start"]:
      if d.step_missing(a) == "": keep.add a
    if keep.len == 0: d.drop "start" else: d["start"] = keep
  var hold = false
  for c in d{"controls"}.get_elems:
    if c.momentary:
      var keep = new_j_array()
      for a in c{"on"}{"press"}.get_elems:
        if a.step_kind in MomentaryKinds: keep.add a
      c["on"]["press"] = keep
    if c{"on"} != nil:
      for ev in ["press", "release"]:
        if c["on"]{ev} != nil:
          var keep = new_j_array()
          for a in c["on"][ev]:
            if d.step_missing(a) == "": keep.add a
          c["on"][ev] = keep
      if c["on"]{"change"} != nil:
        var keep = new_j_array()
        for a in c["on"]["change"]:
          if a{"op"}.get_str != "knob" or d.gear(a{"gear"}.get_str).knob(a{"knob"}.get_str) != nil: keep.add a
        c["on"]["change"] = keep
      var empty: seq[string]
      for ev, xs in c["on"].pairs:
        if xs.kind == JArray and xs.len == 0: empty.add ev
      for ev in empty: c["on"].delete ev
      if c["on"].len == 0: c.drop "on"
    if c{"kind"}.get_str == "encoder" and c{"turn"}.get_str == "midi" and c{"knob"} == nil: c.drop "turn"
    if c{"kind"}.get_str == "switch":
      let ek = if c.momentary: new_j_array() else: doc.edit_knobs(c)
      if ek.len > 0:
        c["edit_knobs"] = ek
        hold = true
      else: c.drop "edit_knobs"
      d.auto_light(c)          # a light following a step left out: lit while pressed
  if hold and d{"edit_knobs"} == nil: d["edit_knobs"] = %*{"hold_ms": 2000}
  d

proc describe*(d: JsonNode, c: JsonNode): string =
  ## "switch 3", "exp 1", "encoder" (and "@page" with several pages).
  let s = c.slot_of
  result = case s.kind
    of "switch": "switch " & $s.index
    of "expression": "exp " & $s.index
    else: "encoder"
  if d.paged and c{"page"} != nil: result &= "@" & c["page"].get_str

proc problems*(d: JsonNode, label_chars = 0): seq[Problem] =
  ## What keeps parts of the document from reaching the pedal (and, given
  ## how much of a label the pedal shows, labels it would cut short).
  for k, a in d{"start"}.get_elems:
    let m = d.step_missing(a)
    if m != "": result.add Problem(what: "start", text: "Start step " & $(k + 1) & " " & m & ".")
  for c in d{"controls"}.get_elems:
    let what = d.describe(c)
    if label_chars > 0 and c{"label"}.get_str.len > label_chars:
      result.add Problem(what: what, text: "Its label is longer than the pedal shows (" & $label_chars & " characters).")
    for ev in ["press", "release"]:
      for k, a in c{"on"}{ev}.get_elems:
        let m = d.step_missing(a)
        if m != "" and ev == "press": result.add Problem(what: what, text: "Step " & $(k + 1) & " " & m & ".")
        elif ev == "press" and c.momentary and a.step_kind notin MomentaryKinds:
          result.add Problem(what: what, text: "Step " & $(k + 1) & " can't be undone when it's let go, so a momentary switch leaves it out.")
    for a in c{"on"}{"change"}.get_elems:
      if a{"op"}.get_str == "knob" and d.gear(a{"gear"}.get_str).knob(a{"knob"}.get_str) == nil:
        result.add Problem(what: what, text: "Moving it has no knob to turn.")
    if c{"turn"}.get_str == "midi" and c{"knob"} == nil:
      result.add Problem(what: what, text: "Turning it has no knob to turn.")
  let n = d.colours
  for c in d{"controls"}.get_elems:
    var xs: seq[int]
    light_numbers(c{"light"}, xs)
    for x in xs:
      if x > n:
        result.add Problem(what: d.describe(c), text: "Its light uses colour " & $x & ", which the palette doesn't have.")
        break
  for p in d.pages:
    if not d.goes_elsewhere(p{"id"}.get_str):
      result.add Problem(what: "page " & p{"id"}.get_str,
                         text: "No switch on " & p.name_of("this page") & " goes to another page.")
