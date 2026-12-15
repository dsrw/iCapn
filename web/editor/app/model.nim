## The editor's document model: a v1 document (dsl/SCHEMA-V1.md) and the
## edits the editor makes to it. Pure JSON, no browser: the UI (main.nim)
## copies the document, calls these on the copy and commits it as one undo
## step; tests/test_editor_model.nim runs them natively.
##
## What the editor calls a switch's **steps** are its `press` actions, one
## editor kind each (`step_kind`). A step still missing what it acts on (gear
## not picked yet) stays in the document and is a problem (`problems`);
## `playable` leaves it out of what the pedal gets. A switch's light follows
## its first step (`auto_light`), in the colour (`Look`) the switch keeps.

import std/[json, strutils, sets, tables, sequtils]
import ../../../src/icaptain/models/palette
from ../../../src/icaptain/models/config import default_palette
from ../../../src/icaptain/rules/knob_edit import fit_name

const
  DefaultLit* = 4      ## green
  Switches* = 10
  Pedals* = 2
  StepKinds* = [("toggle", "Turn on and off"), ("on", "Turn on"), ("off", "Turn off"),
                ("pick", "Pick"), ("next", "Next option"), ("prev", "Previous option"),
                ("set", "Set a knob"), ("apply", "Apply group"), ("cycle", "Cycle through groups"),
                ("trigger", "Trigger"), ("page", "Go to page"),
                ("if", "If…"), ("match", "Depending on…")]
  CondKinds* = [("on", "Gear is on"), ("off", "Gear is off"), ("option", "Gear's option is"),
                ("group", "The rig matches a group"), ("page", "The pedal is on a page")]
  MaxDepth* = 2   ## how deep the editor nests If and Depending steps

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
# Colours only (hues at full brightness); a light says how bright.

proc palette_of*(d: JsonNode): Palette =
  let xs = d{"palette"}
  if xs == nil or xs.kind != JArray: return default_palette()
  for x in xs: result.colors.add parse_hex(x.get_str("000000"))

proc palette_json(p: Palette): JsonNode =
  result = new_j_array()
  for c in p.colors: result.add %c.to_hex

proc hex_of*(d: JsonNode, index: int): string =
  ## A palette colour, "#rrggbb" (the pedal's own maths, without the screen's
  ## blue lift: a browser shows blue as it is).
  "#" & d.palette_of.hue(index).to_hex

proc shade_hex*(d: JsonNode, index, level: int): string =
  ## A colour at a brightness as the pedal draws it (palette.shown_of: an
  ## unlit switch stays visibly coloured), "#rrggbb".
  "#" & d.palette_of.shown_of(shade(index, level)).to_hex

proc led_hex*(led: string): string =
  ## An LED's output ("#rrggbb", from the simulator) as the LED looks
  ## (palette.led_seen).
  if led.len != 7: return ""
  "#" & rgb_color(parse_hex_int(led[1 .. ^1])).led_seen.to_hex

proc base_hex*(d: JsonNode, index: int): string = "#" & d.palette_of.hue(index).to_hex
proc colours*(d: JsonNode): int = d.palette_of.count

proc rig_unlit*(d: JsonNode): int =
  ## How bright a switch's colour is unlit, unless it says (Pedal settings).
  d{"display"}{"unlit"}.get_int(DefaultUnlitLevel)

proc set_rig_unlit*(d: JsonNode, level: int) =
  let display = if d{"display"} != nil and d["display"].kind == JObject: d["display"]
                else: (d["display"] = new_j_object(); d["display"])
  let v = clamp(level, 0, 100)
  if v != DefaultUnlitLevel: display["unlit"] = %v
  elif display{"unlit"} != nil: display.delete "unlit"
  if display.len == 0: d.delete "display"

proc set_colour*(d: JsonNode, index: int, hex: string) =
  ## Change a palette colour (the rig gets a palette of its own).
  var p = d.palette_of
  if not p.valid_index(index): return
  p.set_hue(index, parse_hex(hex))
  d["palette"] = palette_json(p)

proc add_colour*(d: JsonNode): int =
  ## Another colour at the end (a copy of the last); its number.
  var p = d.palette_of
  let last = if p.count > 0: p.colors[^1] else: parse_hex("FFFFFF")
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
      if k in ["colour", "else"] and v.kind == JInt: acc.add v.get_int
      elif k in ["unlit", "else"] and v.kind == JObject: light_numbers(v, acc)
      elif k == "colours":
        for _, e in v.pairs: light_numbers(e, acc)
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
  p.colors.set_len(p.count - 1)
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
  of "if": "if"
  of "match": (if a{"value"}{"option"} != nil and a["value"]["option"].kind == JString: "match" else: "")
  else: ""

proc want*(kind: string): Want =
  case kind
  of "toggle", "on", "off": w_onoff
  of "pick", "next", "prev", "match": w_options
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
    of "if": %*{"op": "if", "cond": {"on": ""}, "then": []}
    of "match": %*{"op": "match", "value": {"option": ""}, "cases": {}}
    else: %*{"op": kind}
  if prev != nil and want(kind) == want(prev.step_kind) and want(kind) notin {w_none, w_group}:
    let g = if prev{"gear"} != nil: prev["gear"] else: prev{"value"}{"option"}
    if g != nil:
      if kind == "match": result["value"]["option"] = g else: result["gear"] = g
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
  of "match":
    if a["value"]["option"].get_str != id: a["cases"] = new_j_object()
    a["value"]["option"] = %id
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

# --- conditions -----------------------------------------------------------------------------
# An If step checks one condition; a light can be lit while one holds:
#   {"on": g}, {"not": {"on": g}}, {"eq": [{"option": g}, o]}, {"group": id}, {"on_page": id}.

proc cond_kind*(x: JsonNode): string =
  ## The editor's kind for a condition ("" for one it doesn't show).
  if x == nil or x.kind != JObject or x.len != 1: return ""
  if x{"on"} != nil and x["on"].kind == JString: return "on"
  if x{"not"}{"on"} != nil and x["not"].len == 1 and x["not"]["on"].kind == JString: return "off"
  if x{"group"} != nil and x["group"].kind == JString: return "group"
  if x{"on_page"} != nil and x["on_page"].kind == JString: return "page"
  let e = x{"eq"}
  if e != nil and e.kind == JArray and e.len == 2 and e[0]{"option"} != nil and e[1].kind == JString: return "option"
  ""

proc cond_gear*(x: JsonNode): string =
  case x.cond_kind
  of "on": x["on"].get_str
  of "off": x["not"]["on"].get_str
  of "option": x["eq"][0]["option"].get_str
  else: ""

proc cond_target*(x: JsonNode): string =
  ## Its gear, group or page.
  case x.cond_kind
  of "group": x["group"].get_str
  of "page": x["on_page"].get_str
  else: x.cond_gear

proc new_cond*(kind: string, prev: JsonNode = nil): JsonNode =
  ## A condition of a kind, keeping the gear of `prev` when there is one.
  let g = if prev != nil: prev.cond_gear else: ""
  case kind
  of "off": %*{"not": {"on": g}}
  of "option": %*{"eq": [{"option": g}, ""]}
  of "group": %*{"group": ""}
  of "page": %*{"on_page": ""}
  else: %*{"on": g}

proc set_cond_target*(d: JsonNode, x: JsonNode, id: string): JsonNode =
  ## The condition checking other gear (its first option), a group or a page.
  case x.cond_kind
  of "off": %*{"not": {"on": id}}
  of "option":
    let g = d.gear(id)
    %*{"eq": [{"option": id}, (if g.options.len > 0: g.options[0]{"id"}.get_str else: "")]}
  of "group": %*{"group": id}
  of "page": %*{"on_page": id}
  else: %*{"on": id}

proc cond_missing*(d: JsonNode, x: JsonNode): string =
  ## Why a condition can't be checked yet ("" when it can).
  let k = x.cond_kind
  case k
  of "": (if x == nil: "has nothing to check" else: "")
  of "group": (if d.group(x["group"].get_str) == nil: "has no group picked" else: "")
  of "page": (if d.page_index(x["on_page"].get_str) < 0: "has no page picked" else: "")
  else:
    let g = d.gear(x.cond_gear)
    if g == nil: "has no gear picked"
    elif k == "option":
      if g.options.len == 0: "checks gear that has no options"
      elif g.option(x["eq"][1].get_str) == nil: "has no option picked"
      else: ""
    elif not g.has_onoff: "checks gear that doesn't turn on and off"
    else: ""

proc cond_text*(d: JsonNode, x: JsonNode): string =
  ## "Delay is on", "Loop mode is on Orange", "the rig matches Verse".
  case x.cond_kind
  of "on": d.gear(x.cond_gear).name_of("?") & " is on"
  of "off": d.gear(x.cond_gear).name_of("?") & " is off"
  of "option":
    let g = d.gear(x.cond_gear)
    g.name_of("?") & " is on " & g.option(x["eq"][1].get_str).name_of("?")
  of "group": "the rig matches " & d.group(x["group"].get_str).name_of("?")
  of "page":
    for p in d.pages:
      if p{"id"}.get_str == x["on_page"].get_str: return "the pedal is on " & p.name_of("?")
    "the pedal is on ?"
  else: "its condition holds"

proc fix_cond(d: JsonNode, x: JsonNode): JsonNode =
  ## The condition with whatever's gone left blank (for the editor to flag).
  case x.cond_kind
  of "on", "off":
    if not d.gear(x.cond_gear).has_onoff: return d.set_cond_target(x, "")
  of "option":
    let g = d.gear(x.cond_gear)
    if g.options.len == 0: return d.set_cond_target(x, "")
    if g.option(x["eq"][1].get_str) == nil: x["eq"].elems[1] = %""
  of "group":
    if d.group(x["group"].get_str) == nil: x["group"] = %""
  of "page":
    if d.page_index(x["on_page"].get_str) < 0: x["on_page"] = %""
  else: discard
  x

# An If step's "then" and "else", a Depending step's one list per option
# ("case:<option>"): its branches, each a list of steps.

proc branches*(a: JsonNode): seq[(string, JsonNode)] =
  ## The branch lists a step has.
  case a{"op"}.get_str
  of "if":
    if a{"then"} != nil: result.add ("then", a["then"])
    if a{"else"} != nil: result.add ("else", a["else"])
  of "match":
    for k, xs in a{"cases"}.get_fields: result.add ("case:" & k, xs)
    if a{"else"} != nil: result.add ("else", a["else"])
  else: discard

proc branch*(a: JsonNode, key: string): JsonNode =
  ## A branch's list of steps (made if missing).
  if key.starts_with("case:"): a.obj("cases").arr(key[5 .. ^1])
  else: a.arr(key)

proc branch_name*(d: JsonNode, a: JsonNode, key: string): string =
  ## "Then", "Otherwise", or the option's name.
  if key == "then": "Then"
  elif key == "else": (if a{"op"}.get_str == "match": "Any other" else: "Otherwise")
  else: d.gear(a{"value"}{"option"}.get_str).option(key[5 .. ^1]).name_of(key[5 .. ^1])

proc tidy_steps*(xs: JsonNode) =
  ## Empty "otherwise" lists and options with no steps go; an If keeps its "then".
  for a in xs.get_elems:
    for (_, b) in a.branches: tidy_steps(b)
    case a{"op"}.get_str
    of "if":
      if a{"then"} == nil: a["then"] = new_j_array()
      if a{"else"} != nil and a["else"].len == 0: a.delete "else"
    of "match":
      var empty: seq[string]
      for k, b in a.obj("cases").pairs:
        if b.len == 0: empty.add k
      for k in empty: a["cases"].delete k
      if a{"else"} != nil and a["else"].len == 0: a.delete "else"
    else: discard

proc conditional*(a: JsonNode): bool = a != nil and a.step_kind in ["if", "match"]

iterator all_steps*(xs: JsonNode): JsonNode =
  ## Every step in a list, and in its steps' branches, depth first.
  var todo = @[xs]
  while todo.len > 0:
    let l = todo.pop
    for a in l.get_elems:
      yield a
      for (_, b) in a.branches: todo.add b

proc step_targets*(a: JsonNode): seq[(string, string)] =
  ## ("gear" | "group", id) a step acts on (or checks), its branches' too.
  proc note(r: var seq[(string, string)], t: (string, string)) =
    if t[1] != "" and t notin r: r.add t
  case a.step_kind
  of "if":
    let x = a{"cond"}
    case x.cond_kind
    of "group": result.note ("group", x.cond_target)
    of "on", "off", "option": result.note ("gear", x.cond_target)
    else: discard
    for (_, b) in a.branches:
      for s in b:
        for t in s.step_targets: result.note t
    return
  of "match":
    result.note ("gear", a["value"]["option"].get_str)
    for (_, b) in a.branches:
      for s in b:
        for t in s.step_targets: result.note t
    return
  else: discard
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
  of "if": return d.cond_missing(a{"cond"})
  of "match":
    let g = d.gear(a["value"]["option"].get_str)
    if g == nil: return "has no gear picked"
    if g.options.len == 0: return "uses gear that has no options"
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

type
  Unlit* = enum
    UL_RIG     ## the same colour at the rig's unlit brightness
    UL_OFF     ## dark
    UL_LEVEL   ## the same colour at its own brightness
    UL_OTHER   ## another colour (at a brightness)

  Look* = object
    ## How a light looks lit, and unlit.
    colour*: int          ## palette number lit (0: dark)
    level*: int           ## brightness lit, %
    unlit*: Unlit
    unlit_colour*: int    ## UL_OTHER
    unlit_level*: int     ## UL_LEVEL, UL_OTHER: % (-1 with UL_OTHER: the rig's)

proc look_of*(x: JsonNode): Look =
  ## A light (or one option's entry) as a Look: a palette number, "off", or
  ## an object with colour, level and unlit. Anything else: the default.
  result = Look(colour: DefaultLit, level: FullLevel, unlit_level: -1)
  if x == nil: return
  case x.kind
  of JInt: result.colour = x.get_int
  of JString: (if x.get_str == "off": result.colour = 0)
  of JObject:
    if x{"by"} != nil: return
    result.colour = x{"colour"}.get_int(DefaultLit)
    result.level = x{"level"}.get_int(FullLevel)
    let u = x{"unlit"}
    if u == nil: discard
    elif u.kind == JString and u.get_str == "off": result.unlit = UL_OFF
    elif u.kind == JObject:
      let uc = u{"colour"}.get_int(0)
      result.unlit_level = u{"level"}.get_int(-1)
      if uc > 0 and uc != result.colour:
        result.unlit = UL_OTHER
        result.unlit_colour = uc
      elif result.unlit_level >= 0: result.unlit = UL_LEVEL
  else: discard

proc put_look*(o: JsonNode, k: Look) =
  ## A Look's colour, level and unlit onto a light object.
  for key in ["colour", "level", "unlit"]: o.drop key
  o["colour"] = %k.colour
  if k.level != FullLevel: o["level"] = %k.level
  case k.unlit
  of UL_RIG: discard
  of UL_OFF: o["unlit"] = %"off"
  of UL_LEVEL: o["unlit"] = %*{"level": max(k.unlit_level, 0)}
  of UL_OTHER:
    o["unlit"] = %*{"colour": k.unlit_colour}
    if k.unlit_level >= 0: o["unlit"]["level"] = %k.unlit_level

proc shade_json*(k: Look): JsonNode =
  ## A colour that's only ever lit (a fixed light, an option's): a palette
  ## number, or {"colour", "level"}; "off" with no colour.
  if k.colour <= 0 or k.level <= 0: %"off"
  elif k.level == FullLevel: %k.colour
  else: %*{"colour": k.colour, "level": k.level}

proc unlit_shade*(d: JsonNode, k: Look): (int, int) =
  ## The colour and brightness a Look shows unlit.
  case k.unlit
  of UL_RIG: (k.colour, d.rig_unlit)
  of UL_OFF: (0, 0)
  of UL_LEVEL: (k.colour, k.unlit_level)
  of UL_OTHER: (k.unlit_colour, if k.unlit_level < 0: d.rig_unlit else: k.unlit_level)

proc light_colours*(c: JsonNode): Look =
  ## How the switch's light looks (for `by` an option: its first colour).
  let l = c{"light"}
  if l != nil and l.kind == JObject and l{"by"} != nil:
    for _, e in l{"colours"}.get_fields:
      if e.kind != JString: return look_of(e)
    return look_of(nil)
  look_of(l)

proc light_when*(d: JsonNode, a: JsonNode): JsonNode =
  ## When a switch whose first step is `a` is lit: an expression, or
  ## %"down" (lit while pressed), or nil for a conditional step (it has no
  ## light of its own to follow).
  if a.conditional: return nil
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

proc lit_while(w: JsonNode, k: Look): JsonNode =
  ## Lit while `w` (%"down": while pressed), in `k`.
  result = if w.kind == JString: %*{"while": "down"} else: %*{"when": w}
  result.put_look(k)

proc derived_light*(d: JsonNode, c: JsonNode, k: Look): JsonNode =
  ## The light the editor gives a switch: following its first step.
  let first = c{"on"}{"press"}{0}
  if first == nil: return nil
  let w = d.light_when(first)
  if w == nil: return nil
  lit_while(w, k)

proc follows*(d: JsonNode, c: JsonNode): bool =
  ## The switch's light is the one the editor would give it (or there's none).
  let l = c{"light"}
  if l == nil: return true
  l == d.derived_light(c, light_colours(c))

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
      of "colours": continue           # each option's own: `by_entry_sound`
      else: discard
      if not d.light_sound(v): return false
  of JArray:
    for v in n:
      if not d.light_sound(v): return false
  else: discard
  true

proc by_entry_sound(d: JsonNode, e: JsonNode): bool =
  ## An option's entry in a light `by` an option: a colour, or a condition
  ## with nothing missing.
  e.kind in {JInt, JString} or (e.kind == JObject and (e{"when"} == nil or d.cond_missing(e["when"]) == ""))

proc auto_light*(d: JsonNode, c: JsonNode) =
  ## The switch's light follows its first step from now on, in its colours.
  ## For an edit to its steps: a light of its own (`by` an option, a
  ## condition from a file) gives way.
  if c == nil or c{"kind"}.get_str != "switch": return
  let x = d.derived_light(c, light_colours(c))
  if x == nil: c.drop "light"
  else: c["light"] = x

proc recolour*(d: JsonNode, c: JsonNode, k: Look) =
  ## New colours: a light that's always on, lit while pressed or while a
  ## condition holds keeps that; any other follows the switch's first step
  ## (or, with none to follow, is lit while pressed).
  let l = c{"light"}
  if l != nil and l.kind in {JInt, JString} or (l != nil and l.kind == JObject and
     l{"colour"} != nil and l{"when"} == nil and l{"while"} == nil):
    c["light"] = shade_json(k)
  elif l != nil and l.kind == JObject and (l{"when"} != nil or l{"while"} != nil) and not d.follows(c):
    l.put_look(k)
  else:
    let x = d.derived_light(c, k)
    c["light"] = if x != nil: x else: lit_while(%"down", k)

proc light_mode*(d: JsonNode, c: JsonNode): string =
  ## "none", "first" (following its first step), "down", "cond", "by", "always".
  let l = c{"light"}
  if l == nil: "none"
  elif l.kind in {JInt, JString} or (l{"colour"} != nil and l{"when"} == nil and l{"while"} == nil): "always"
  elif l{"by"} != nil: "by"
  elif d.follows(c): "first"
  elif l{"while"} != nil: "down"
  else: "cond"

proc by_gear_for(d: JsonNode, c: JsonNode): string =
  ## The gear a light "Depending on…" starts with: what the switch's first
  ## step depends on or steps through, else the first gear with options.
  let a = c{"on"}{"press"}{0}
  if a != nil:
    if a.step_kind == "match": return a["value"]{"option"}.get_str
    if a.step_kind in ["pick", "next", "prev"] and d.gear(a{"gear"}.get_str).options.len > 0:
      return a["gear"].get_str
  for id, g in d.obj("gear").pairs:
    if g.options.len > 0: return id
  ""

proc set_light_by*(d: JsonNode, c: JsonNode, gid: string) =
  ## The light depends on gear `gid`'s option; each option starts dark.
  c["light"] = %*{"by": {"option": gid}, "colours": {}}

proc set_by_entry*(d: JsonNode, c: JsonNode, option, kind: string) =
  ## One option's light: "dark", "colour" (lit in one colour) or "cond" (lit
  ## while a condition holds).
  let l = c{"light"}
  if l{"by"} == nil: return
  let cs = l.obj("colours")
  let was = cs{option}
  let k = if was != nil and was.kind != JString: look_of(was) else: light_colours(c)
  case kind
  of "colour":
    var lit = k
    lit.unlit = UL_RIG
    cs[option] = shade_json(lit)
  of "cond":
    cs[option] = lit_while(%*{"on": ""}, k)
    if was != nil and was.kind == JObject and was{"when"} != nil: cs[option]["when"] = was["when"]
  else:
    if cs{option} != nil: cs.delete option

proc set_by_look*(d: JsonNode, c: JsonNode, option: string, k: Look) =
  ## One option's colours.
  let cs = c{"light"}{"colours"}
  if cs == nil or cs{option} == nil: return
  if cs[option].kind == JObject and cs[option]{"when"} != nil: cs[option].put_look(k)
  else: cs[option] = shade_json(k)

proc set_light_mode*(d: JsonNode, c: JsonNode, mode: string) =
  let k = light_colours(c)
  case mode
  of "first":
    let x = d.derived_light(c, k)
    if x != nil: c["light"] = x
  of "down": c["light"] = lit_while(%"down", k)
  of "always": c["light"] = shade_json(k)
  of "cond":
    var w = d.light_when(c{"on"}{"press"}{0})
    if w == nil or w.kind != JObject or w.cond_kind == "": w = %*{"on": ""}
    c["light"] = lit_while(w, k)
  of "none": c.drop "light"
  of "by":
    if c{"light"}{"by"} == nil: d.set_light_by(c, d.by_gear_for(c))
  else: discard

proc lit_text*(d: JsonNode, c: JsonNode): string =
  ## "while Drive is on", for the switch panel.
  let l = c{"light"}
  if l == nil: return "never"
  if d.light_mode(c) == "always": return "always"
  if l{"by"} != nil: return "depending on " & d.gear(l["by"]{"option"}.get_str).name_of("?") & "'s option"
  if l{"while"} != nil: return "while pressed"
  let w = l{"when"}
  if w.cond_kind != "": return "while " & d.cond_text(w)
  if w{"or"} != nil and w["or"].get_elems.all_it(it.cond_kind == "group"):
    return "while the rig matches any of its groups"
  if w{"eq"} != nil:
    let a = w["eq"][0]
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
  if k == "if":
    a["cond"] = d.fix_cond(a{"cond"})
    for (_, b) in a.branches:
      for s in b: d.fix_step(s)
    return
  if k == "match":
    let g = d.gear(a["value"]["option"].get_str)
    if g.options.len == 0: a["value"]["option"] = %""
    var gone: seq[string]
    for o, _ in a.obj("cases").pairs:
      if g.option(o) == nil: gone.add o
    for o in gone: a["cases"].delete o
    for (_, b) in a.branches:
      for s in b: d.fix_step(s)
    return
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
    let l = c{"light"}
    if l{"by"} != nil:                       # colours and labels of options that are gone
      let g = d.gear(l["by"]{"option"}.get_str)
      for key in ["colours", "labels"]:
        var gone: seq[string]
        for o, _ in l{key}.get_fields:
          if g.option(o) == nil: gone.add o
        for o in gone: l[key].delete o
      for _, e in l{"colours"}.get_fields:
        if e.kind == JObject and e{"when"} != nil: e["when"] = d.fix_cond(e["when"])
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

proc move_item*(xs: JsonNode, k, to: int) =
  ## Item k of a list moves to `to` (its place once it's out of the list).
  if xs == nil or xs.kind != JArray or k notin 0 ..< xs.len: return
  let t = to.clamp(0, xs.len - 1)
  if t == k: return
  let x = xs[k]
  xs.elems.delete k
  xs.elems.insert(x, t)

proc move_field(n: JsonNode, id: string, to: int) =
  ## An object's key moves to `to` among its keys (the order the editor shows).
  if n == nil or n.kind != JObject or not n.has_key(id): return
  var keys: seq[string]
  for k, _ in n.fields: keys.add k
  let at = keys.find(id)
  let t = to.clamp(0, keys.len - 1)
  if t == at: return
  keys.delete at
  keys.insert(id, t)
  var pairs: seq[(string, JsonNode)]            # (not a copy of the table: in JS
  for k in keys: pairs.add (k, n.fields[k])     # `let` would share it)
  n.fields.clear
  for (k, v) in pairs: n.fields[k] = v

proc move_gear*(d: JsonNode, id: string, to: int) =
  ## Only where the editor shows it: the pedal finds gear by its id.
  d{"gear"}.move_field(id, to)

proc move_group*(d: JsonNode, id: string, to: int) =
  d{"groups"}.move_field(id, to)

proc move_page_to*(d: JsonNode, id: string, to: int) =
  ## Unlike gear and groups, a page's place matters: Next and Previous page
  ## go in this order.
  if d.paged: d["pages"].move_item(d.page_index(id), to)

proc move_page*(d: JsonNode, id: string, by: int) =
  d.move_page_to(id, d.page_index(id) + by)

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
      for a in c{"on"}{ev}.all_steps:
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

proc runnable(d: JsonNode, xs: JsonNode): JsonNode =
  ## The steps that can run: unfinished ones left out, in branches too.
  result = new_j_array()
  for a in xs.get_elems:
    if d.step_missing(a) != "": continue
    if a.step_kind == "match":
      let g = d.gear(a["value"]["option"].get_str)
      var gone: seq[string]
      for o, _ in a.obj("cases").pairs:
        if g.option(o) == nil: gone.add o
      for o in gone: a["cases"].delete o
    for (k, b) in a.branches: a.branch(k).elems = d.runnable(b).elems
    tidy_steps(%[a])
    result.add a

proc playable*(doc: JsonNode): JsonNode =
  ## The document as the pedal gets it: unfinished steps left out, every
  ## switch's knobs to edit filled in, nothing only the editor keeps but the
  ## rig's id (the pedal's config carries it, PEDAL-CONNECT.md).
  let d = doc.copy
  d.drop "editor"
  if doc.rig_id != "": d["editor"] = %*{"id": doc.rig_id}
  if d{"start"} != nil:                       # start steps, the same as a control's
    let keep = d.runnable(d["start"])
    if keep.len == 0: d.drop "start" else: d["start"] = keep
  var hold = false
  for c in d{"controls"}.get_elems:
    let following = c{"light"} != nil and d.follows(c)   # (no light stays dark)
    if c.momentary:
      var keep = new_j_array()
      for a in c{"on"}{"press"}.get_elems:
        if a.step_kind in MomentaryKinds: keep.add a
      c["on"]["press"] = keep
    if c{"on"} != nil:
      for ev in ["press", "release"]:
        if c["on"]{ev} != nil: c["on"][ev] = d.runnable(c["on"][ev])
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
      if following: d.auto_light(c)   # a light following a step left out: lit while pressed
      elif c{"light"} != nil and not d.light_sound(c["light"]):  # one reading what isn't there yet
        c["light"] = lit_while(%"down", light_colours(c))
      elif c{"light"}{"colours"} != nil:       # an option whose condition isn't finished: dark
        var gone: seq[string]
        for o, e in c["light"]["colours"].pairs:
          if not d.by_entry_sound(e): gone.add o
        for o in gone: c["light"]["colours"].delete o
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

proc step_problems(d: JsonNode, xs: JsonNode, what, prefix: string, acc: var seq[Problem]) =
  ## Unfinished steps, in branches too: "Step 2, Then step 1 has no gear picked."
  for k, a in xs.get_elems:
    let here = prefix & (if prefix == "": "Step " else: " step ") & $(k + 1)
    let m = d.step_missing(a)
    if m != "": acc.add Problem(what: what, text: here & " " & m & ".")
    for (key, b) in a.branches:
      d.step_problems(b, what, here & ", " & d.branch_name(a, key), acc)

proc knob_label*(name: string, label_chars: int): string =
  ## A knob's name as its switch shows it while editing: capitals, as much as
  ## fits (counted in characters; the pedal measures the text, so a wide
  ## name may come out a little shorter there).
  fit_name(name, label_chars, proc (s: string): int = s.len)

proc edit_knob_names*(d: JsonNode, c: JsonNode): seq[string] =
  ## The names of the knobs holding the switch edits, in order.
  for e in d.edit_knobs(c):
    let g = d.gear(e{"gear"}.get_str)
    result.add g.knob(e{"knob"}.get_str).name_of(e{"knob"}.get_str("?"))

proc problems*(d: JsonNode, label_chars = 0): seq[Problem] =
  ## What keeps parts of the document from reaching the pedal (and, given
  ## how much of a label the pedal shows, labels it would cut short).
  d.step_problems(d{"start"}, "start", "", result)
  for p in result.mitems:
    if p.what == "start": p.text = "Start s" & p.text[1 .. ^1]
  for c in d{"controls"}.get_elems:
    let what = d.describe(c)
    if label_chars > 0 and c{"label"}.get_str.len > label_chars:
      result.add Problem(what: what, text: "Its label is longer than the pedal shows (" & $label_chars & " characters).")
    if label_chars > 0 and c{"kind"}.get_str == "switch" and not c.momentary:
      let names = d.edit_knob_names(c)
      if names.len >= 2:                       # a switch per knob, labelled with its name
        block same:
          for a in 0 ..< names.len:
            for b in a + 1 ..< names.len:
              let la = knob_label(names[a], label_chars)
              if la == knob_label(names[b], label_chars):
                result.add Problem(what: what, text: "Holding it, " & names[a] & " and " & names[b] &
                  " both show as " & la & " on the pedal: rename one of the knobs.")
                break same
    d.step_problems(c{"on"}{"press"}, what, "", result)
    for k, a in c{"on"}{"press"}.get_elems:
      if c.momentary and d.step_missing(a) == "" and a.step_kind notin MomentaryKinds:
        result.add Problem(what: what, text: "Step " & $(k + 1) & " can't be undone when it's let go, so a momentary switch leaves it out.")
    for a in c{"on"}{"change"}.get_elems:
      if a{"op"}.get_str == "knob" and d.gear(a{"gear"}.get_str).knob(a{"knob"}.get_str) == nil:
        result.add Problem(what: what, text: "Moving it has no knob to turn.")
    if c{"turn"}.get_str == "midi" and c{"knob"} == nil:
      result.add Problem(what: what, text: "Turning it has no knob to turn.")
  for c in d.all_controls:
    let l = c{"light"}
    if l == nil or l.kind != JObject: continue
    if l{"when"} != nil and l["when"].cond_kind != "":
      let m = d.cond_missing(l["when"])
      if m != "": result.add Problem(what: d.describe(c), text: "Its light " & m & ".")
    if l{"by"} != nil:
      let g = d.gear(l["by"]{"option"}.get_str)
      if g.options.len == 0: result.add Problem(what: d.describe(c), text: "Its light depends on no gear with options.")
      for o, e in l{"colours"}.get_fields:
        if e.kind == JObject and e{"when"} != nil:
          let m = d.cond_missing(e{"when"})
          if m != "": result.add Problem(what: d.describe(c),
                                         text: "Its light, on " & g.option(o).name_of(o) & ", " & m & ".")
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
