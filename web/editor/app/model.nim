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
                ("pick", "Pick an option"), ("next", "Next option"), ("prev", "Previous option"),
                ("set", "Set a knob or number"), ("apply", "Apply group"), ("cycle", "Cycle through groups"),
                ("trigger", "Trigger"), ("page", "Go to page"),
                ("light", "Set a light"), ("clear_lights", "Clear lights"), ("brightness", "Set the brightness"),
                ("start", "Start a timer"), ("stop", "Stop a timer"),
                ("if", "If…"), ("match", "Depending on…")]
  CondKinds* = [("on", "Gear or a memory is on"), ("off", "Gear or a memory is off"),
                ("option", "An option or value is"), ("at_least", "A knob or number is at least"),
                ("group", "The rig matches a group"), ("page", "The pedal is on a page"),
                ("held", "It's been held at least"),
                ("power", "The pedal is on power"), ("battery", "The pedal is on its battery"),
                ("pedal_at_least", "The battery or brightness is at least")]
  PedalReads* = [("battery", "The battery's charge"), ("brightness", "The brightness")]
    ## The pedal's values a step reads as a number ({"pedal": k}), 0–100
  DefaultHoldMs* = 500    ## the rig's hold time when it doesn't say
  DoubletapMs* = 300      ## how long a double-tap switch's press waits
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

proc memory*(d: JsonNode, id: string): JsonNode =
  ## A memory (the document's `state`) by id, or nil.
  if id == "": return nil
  for m in d{"state"}.get_elems:
    if m{"id"}.get_str == id: return m

proc timer*(d: JsonNode, id: string): JsonNode =
  ## One of the document's timers by id, or nil.
  if id == "": return nil
  for t in d{"timers"}.get_elems:
    if t{"id"}.get_str == id: return t

proc taken(d: JsonNode, id: string): bool =
  d.gear(id) != nil or d.group(id) != nil or d.memory(id) != nil or d.timer(id) != nil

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

# --- memories: the document's `state`, which the editor shows as memories ----------------------
# A memory is yes/no (bool), a list of named values (enum: `values` are ids,
# `names` what the editor shows) or a number (int, min..max). Steps,
# conditions, lights and groups use them where they use gear.

proc memories*(d: JsonNode): seq[JsonNode] = d{"state"}.get_elems
proc memory_ids*(d: JsonNode): seq[string] =
  for m in d.memories: result.add m{"id"}.get_str

proc mem_kind*(m: JsonNode): string = m{"type"}.get_str("bool")
proc mem_values*(m: JsonNode): seq[string] =
  for v in m{"values"}.get_elems: result.add v.get_str

proc value_name*(m: JsonNode, v: string): string =
  ## A list memory's value as the editor shows it.
  let k = m.mem_values.find(v)
  if k >= 0 and k < m{"names"}.get_elems.len: m["names"][k].get_str else: v

proc mem_can*(m: JsonNode, w: Want): bool =
  ## What a memory stands in for gear as: yes/no turns on and off, a list
  ## has options, a number is a knob.
  if m == nil: return false
  case w
  of w_onoff: m.mem_kind == "bool"
  of w_options: m.mem_kind == "enum" and m.mem_values.len > 0
  of w_knob: m.mem_kind == "int"
  else: false

proc mem_lo*(m: JsonNode): int = m{"min"}.get_int(0)
proc mem_hi*(m: JsonNode): int = m{"max"}.get_int(127)

proc add_memory*(d: JsonNode, kind = "bool", name = ""): string =
  ## A new memory: "bool", "enum" (two values to start) or "int" (0..127).
  var names: seq[string]
  for m in d.memories: names.add m{"name"}.get_str
  let n = if name != "": name else: unique_name(names, "Memory")
  result = d.fresh_id(n)
  var m = %*{"id": result, "name": n, "type": kind}
  case kind
  of "enum": m["values"] = %*["one", "two"]; m["names"] = %*["One", "Two"]; m["default"] = %"one"
  of "int": m["min"] = %0; m["max"] = %127; m["default"] = %0
  else: m["default"] = %false
  d.arr("state").add m

proc unique_value(m: JsonNode, name: string): string =
  let base = slug(name)
  result = base
  var n = 2
  while result in m.mem_values:
    result = base & "_" & $n
    inc n

proc add_mem_value*(m: JsonNode): string =
  ## Another value at the end of a list memory.
  var names: seq[string]
  for v in m.mem_values: names.add m.value_name(v)
  let n = unique_name(names, "Value")
  result = m.unique_value(n)
  m.arr("values").add %result
  while m.arr("names").len < m["values"].len - 1: m["names"].add m["values"][m["names"].len]
  m["names"].add %n

proc rename_mem_value*(m: JsonNode, k: int, name: string) =
  ## A value's name (its id stays, so what uses it keeps working).
  while m.arr("names").len < m{"values"}.get_elems.len: m["names"].add m["values"][m["names"].len]
  if k >= 0 and k < m["names"].len: m["names"].elems[k] = %name

proc set_memory_kind*(m: JsonNode, kind: string) =
  ## Another kind of memory: its values start over.
  for k in ["values", "names", "min", "max", "default"]: m.drop k
  m["type"] = %kind
  case kind
  of "enum": m["values"] = %*["one", "two"]; m["names"] = %*["One", "Two"]; m["default"] = %"one"
  of "int": m["min"] = %0; m["max"] = %127; m["default"] = %0
  else: m["default"] = %false

proc mem_start_text*(m: JsonNode): string =
  case m.mem_kind
  of "enum": m.value_name(m{"default"}.get_str(m.mem_values[0]))
  of "int": $m{"default"}.get_int(m.mem_lo)
  else: (if m{"default"}.get_bool(false): "yes" else: "no")

# --- timers: the document's, each with steps of its own ------------------------------------------

proc timers*(d: JsonNode): seq[JsonNode] = d{"timers"}.get_elems

proc add_timer*(d: JsonNode, name = ""): string =
  var names: seq[string]
  for t in d.timers: names.add t{"name"}.get_str
  let n = if name != "": name else: unique_name(names, "Timer")
  result = d.fresh_id(n)
  d.arr("timers").add %*{"id": result, "name": n, "ms": 1000, "do": []}

# --- the rig's hold time ---------------------------------------------------------------------------

proc hold_ms*(d: JsonNode): int = d{"hold_ms"}.get_int(DefaultHoldMs)
proc set_hold_ms*(d: JsonNode, ms: int) =
  if ms == DefaultHoldMs: d.drop "hold_ms" else: d["hold_ms"] = %ms

proc secs_text*(ms: int): string =
  ## 500 -> "0.5 s", 2000 -> "2 s", 150 -> "0.15 s".
  var s = $(ms div 1000)
  let frac = ms mod 1000
  if frac != 0:
    var f = align($frac, 3, '0')
    while f.ends_with("0"): f = f[0 ..< ^1]
    s &= "." & f
  s & " s"

proc parse_secs*(s: string): int =
  ## "0.5" (or "0.5 s", "500ms") -> 500; -1 if it isn't a time.
  var t = s.strip.to_lower_ascii
  var ms = false
  if t.ends_with("ms"): (t = t[0 ..< ^2].strip; ms = true)
  elif t.ends_with("s"): t = t[0 ..< ^1].strip
  try:
    let x = parse_float(t)
    if x < 0: return -1
    result = int(if ms: x + 0.5 else: x * 1000 + 0.5)
  except ValueError: result = -1

# --- steps ---------------------------------------------------------------------------------
# A step acts on gear (`gear`) or a memory (`target`); its editor kind is the
# same either way: toggle, on and off on yes/no; pick, next and prev on a list;
# set on a number.

proc step_kind*(a: JsonNode): string =
  ## The editor's kind for an action ("" for one it doesn't show as a step).
  case a{"op"}.get_str
  of "toggle": "toggle"
  of "turn":
    if a{"on"} != nil and a["on"].kind == JBool: (if a["on"].get_bool: "on" else: "off") else: ""
  of "set":
    let v = a{"value"}
    if a{"pedal"}.get_str == "brightness" and v != nil: "brightness"
    elif a{"target"} == nil or v == nil: ""
    elif v.kind == JBool: (if v.get_bool: "on" else: "off")
    elif v.kind == JString: "pick"
    else: "set"
  of "pick", "next", "prev", "apply", "cycle", "trigger", "page", "light", "clear_lights", "start", "stop":
    a["op"].get_str
  of "knob": "set"
  of "if": "if"
  of "match":
    let v = a{"value"}
    if (v{"option"} != nil and v["option"].kind == JString) or (v{"get"} != nil and v["get"].kind == JString) or
       (v{"page"} != nil and v.len == 1): "match"
    else: ""
  else: ""

proc subject*(a: JsonNode): (string, string) =
  ## What a step acts on: ("gear", id), ("memory", id), or ("", "").
  if a == nil: return ("", "")
  if a{"target"} != nil and a["target"].kind == JString: ("memory", a["target"].get_str)
  elif a{"gear"} != nil and a["gear"].kind == JString: ("gear", a["gear"].get_str)
  else: ("", "")

proc want*(kind: string): Want =
  case kind
  of "toggle", "on", "off": w_onoff
  of "pick", "next", "prev", "match": w_options
  of "trigger": w_action
  of "set": w_knob
  of "apply", "cycle": w_group
  else: w_none

proc memory_step(kind, id: string, prev: JsonNode = nil): JsonNode =
  ## A step of a kind on memory `id`.
  case kind
  of "toggle": %*{"op": "toggle", "target": id}
  of "on": %*{"op": "set", "target": id, "value": true}
  of "off": %*{"op": "set", "target": id, "value": false}
  of "pick": %*{"op": "set", "target": id, "value": ""}
  of "next", "prev": %*{"op": kind, "target": id}
  else:
    let v = if prev != nil and prev{"value"} != nil and prev["value"].kind != JString and
               prev["value"].kind != JBool: prev["value"] else: %0
    %*{"op": "set", "target": id, "value": v}

proc new_step*(kind: string, prev: JsonNode = nil): JsonNode =
  ## A step of a kind, keeping the gear (or group, or memory) of `prev` when it still fits.
  result = case kind
    of "on": %*{"op": "turn", "on": true}
    of "off": %*{"op": "turn", "on": false}
    of "set": %*{"op": "knob", "value": 64}
    of "cycle": %*{"op": "cycle", "groups": []}
    of "page": %*{"op": "page", "to": "next"}
    of "if": %*{"op": "if", "cond": {"on": ""}, "then": []}
    of "match": %*{"op": "match", "value": {"option": ""}, "cases": {}}
    of "light": %*{"op": "light", "switch": 1, "colour": DefaultLit}
    of "clear_lights": %*{"op": "clear_lights"}
    of "brightness": %*{"op": "set", "pedal": "brightness", "value": 0}
    of "start", "stop": %*{"op": kind, "timer": ""}
    else: %*{"op": kind}
  if prev != nil and want(kind) == want(prev.step_kind) and want(kind) notin {w_none, w_group, w_action}:
    let (t, id) = prev.subject
    if t == "memory" and kind != "match": return memory_step(kind, id)
    let g = if prev{"gear"} != nil: prev["gear"] else: prev{"value"}{"option"}
    if g != nil:
      if kind == "match": result["value"]["option"] = g else: result["gear"] = g
  if prev != nil and kind == "apply" and prev{"group"} != nil: result["group"] = prev["group"]
  if prev != nil and kind in ["start", "stop"] and prev{"timer"} != nil: result["timer"] = prev["timer"]

proc replace_with(a, b: JsonNode) =
  ## `a` becomes `b` (in place, so the list holding it sees it).
  var keys: seq[string]
  for k, _ in a.pairs: keys.add k
  for k in keys: a.delete k
  for k, v in b.pairs: a[k] = v

proc set_step_target*(d: JsonNode, a: JsonNode, id: string, t = "gear") =
  ## Point a step at gear, a memory (`t` "memory") or a group (added to a
  ## cycle's list), with the gear's first option, action or knob (a list
  ## memory's first value).
  let kind = a.step_kind
  if t == "memory":
    let m = d.memory(id)
    if kind == "match":
      a["value"] = %*{"get": id}
      a["cases"] = new_j_object()
      return
    a.replace_with memory_step(kind, id, a)
    if kind == "pick" and m.mem_values.len > 0: a["value"] = %m.mem_values[0]
    return
  if t == "page" and kind == "match":
    a["value"] = %*{"page": true}
    a["cases"] = new_j_object()
    return
  case kind
  of "cycle":
    if %id notin a.arr("groups").elems: a["groups"].add %id
    # groups cycled through are places (verse, chorus): the pedal shows the one it's in
    if d.group(id) != nil and d.group(id){"show"} == nil: d.group(id)["show"] = %true
  of "apply": a["group"] = %id
  of "match":
    if a["value"]{"option"}.get_str != id: a["cases"] = new_j_object()
    a["value"] = %*{"option": id}
  else:
    if a{"target"} != nil:                       # from a memory back to gear
      let was = a.copy
      a.replace_with new_step(kind)
      if kind == "set" and was{"value"} != nil and was["value"].kind notin {JString, JBool}:
        a["value"] = was["value"]
    a["gear"] = %id
    let g = d.gear(id)
    case kind
    of "pick": a["option"] = %(if g.options.len > 0: g.options[0]{"id"}.get_str else: "")
    of "trigger": a["action"] = %(if g.actions.len > 0: g.actions[0]{"id"}.get_str else: "")
    of "set":
      a["knob"] = %(if g.knobs.len > 0: g.knobs[0]{"id"}.get_str else: "")
      if a{"value"} == nil: a["value"] = %64
    else: discard

# --- values a step sets from: a number, another value, what came in, scaled ----------------------
#   3 | {"knob": g, "id": k} | {"get": m} | {"input": "number" | "value" | "channel"}
#   | {"pedal": "battery" | "brightness"} (0..100)
#   | {"add": [itself, n]} (step by n) | {"scale": [one of those, lo, hi]} (0..127 over lo..hi)

const SourceKinds* = [("number", "A number"), ("step", "Step by"), ("knob", "A knob's value"),
                      ("memory", "A memory's value"), ("note", "The note (or CC) heard"),
                      ("velocity", "The velocity (or value) heard"), ("channel", "The channel heard"),
                      ("brightness", "The pedal's brightness"), ("battery", "The battery's charge")]

proc scaled_of*(v: JsonNode): (bool, int, int) =
  ## Whether a value is scaled, and over what.
  if v != nil and v.kind == JObject and v{"scale"} != nil and v["scale"].len == 3 and
     v["scale"][1].kind == JInt and v["scale"][2].kind == JInt:
    (true, v["scale"][1].get_int, v["scale"][2].get_int)
  else: (false, 0, 127)

proc source_base*(v: JsonNode): JsonNode =
  ## A value without its scaling.
  let (sc, _, _) = v.scaled_of
  if sc: v["scale"][0] else: v

proc source_kind*(v: JsonNode): string =
  ## The editor's kind for a value ("" for one it doesn't show).
  let b = v.source_base
  if b == nil: return ""
  case b.kind
  of JInt: "number"
  of JObject:
    if b{"knob"} != nil and b{"id"} != nil: "knob"
    elif b{"get"} != nil: "memory"
    elif b{"input"} != nil:
      case b["input"].get_str
      of "number": "note"
      of "value": "velocity"
      of "channel": "channel"
      else: ""
    elif b.len == 1 and b{"pedal"}.get_str in ["brightness", "battery"]: b["pedal"].get_str
    elif b{"add"} != nil and b["add"].len == 2 and b["add"][1].kind == JInt: "step"
    elif b.len == 1 and b{"on"} != nil and b["on"].kind == JString: "gear_on"
    elif b.len == 1 and b{"option"} != nil and b["option"].kind == JString: "option"
    elif b.len == 1 and b{"page"} != nil: "page"
    else: ""
  else: ""

proc with_scale*(base: JsonNode, on: bool, lo, hi: int): JsonNode =
  if on: %*{"scale": [base, lo, hi]} else: base

proc new_source*(kind: string, self_read: JsonNode, d: JsonNode): JsonNode =
  ## A value of a kind (`self_read`: what "step by" adds to).
  case kind
  of "step": %*{"add": [self_read, 1]}
  of "knob":
    for id in d.gear_ids:
      let g = d.gear(id)
      if g.knobs.len > 0: return %*{"knob": id, "id": g.knobs[0]{"id"}.get_str}
    %*{"knob": "", "id": ""}
  of "memory":
    for m in d.memories:
      if m.mem_kind == "int": return %*{"get": m{"id"}.get_str}
    %*{"get": ""}
  of "note": %*{"input": "number"}
  of "velocity": %*{"input": "value"}
  of "channel": %*{"input": "channel"}
  of "brightness", "battery": %*{"pedal": kind}
  else: %64

proc source_missing*(d: JsonNode, v: JsonNode): string =
  let b = v.source_base
  case v.source_kind
  of "knob":
    if d.gear(b["knob"].get_str).knob(b["id"].get_str) == nil: "has no knob picked to read" else: ""
  of "memory":
    if d.memory(b["get"].get_str) == nil: "has no memory picked to read" else: ""
  of "gear_on", "option":
    if d.gear(b{"on"}.get_str(b{"option"}.get_str)) == nil: "reads gear that's gone" else: ""
  of "page": (if d.paged: "" else: "reads the page, and there's one page")
  else: ""

proc source_text*(d: JsonNode, v: JsonNode): string =
  let b = v.source_base
  result = case v.source_kind
    of "number": $b.get_int
    of "step": (if b["add"][1].get_int >= 0: "+" else: "") & $b["add"][1].get_int
    of "knob": d.gear(b["knob"].get_str).name_of("?") & " " & d.gear(b["knob"].get_str).knob(b["id"].get_str).name_of("?")
    of "memory": d.memory(b["get"].get_str).name_of("?")
    of "note": "the note heard"
    of "velocity": "the velocity heard"
    of "channel": "the channel heard"
    of "brightness": "the pedal's brightness"
    of "battery": "the battery's charge"
    of "gear_on": "whether " & d.gear(b["on"].get_str).name_of("?") & " is on"
    of "option": d.gear(b["option"].get_str).name_of("?") & "'s option"
    of "page": "the page"
    else: "a value"
  let (sc, lo, hi) = v.scaled_of
  if sc: result &= " scaled to " & $lo & "–" & $hi

# --- conditions -----------------------------------------------------------------------------
# An If step checks one condition; a light can be lit while one holds:
#   {"on": g}, {"not": {"on": g}}, {"eq": [{"option": g}, o]}, {"ge": [{"knob": g, "id": k}, n]},
#   the same on a memory ({"get": m}, {"not": {"get": m}}, {"eq": [{"get": m}, v]}, {"ge": [{"get": m}, n]}),
#   {"group": id}, {"on_page": id}, {"held": true | ms} (a switch's own steps),
#   the pedal: {"pedal": "power"}, {"not": {"pedal": "power"}} (on its battery),
#   {"ge": [{"pedal": "battery" | "brightness"}, n]}.

proc is_power(x: JsonNode): bool =
  x != nil and x.kind == JObject and x.len == 1 and x{"pedal"}.get_str == "power"

proc read_subject(r: JsonNode): (string, string) =
  ## ("gear", g) for {"on"|"option": g}, ("memory", m) for {"get": m}.
  if r == nil or r.kind != JObject: return ("", "")
  if r{"get"} != nil and r["get"].kind == JString and r.len == 1: return ("memory", r["get"].get_str)
  for k in ["on", "option"]:
    if r{k} != nil and r[k].kind == JString and r.len == 1: return ("gear", r[k].get_str)
  if r{"knob"} != nil and r{"id"} != nil and r.len == 2: return ("gear", r["knob"].get_str)
  ("", "")

proc cond_kind*(x: JsonNode): string =
  ## The editor's kind for a condition ("" for one it doesn't show).
  if x == nil or x.kind != JObject or x.len != 1: return ""
  if x.is_power: return "power"
  if x{"not"}.is_power: return "battery"
  let pg = x{"ge"}
  if pg != nil and pg.kind == JArray and pg.len == 2 and pg[1].kind == JInt and pg[0].kind == JObject and
     pg[0].len == 1 and pg[0]{"pedal"}.get_str in ["battery", "brightness"]: return "pedal_at_least"
  if x{"on"} != nil and x["on"].kind == JString: return "on"
  if x{"get"} != nil and x["get"].kind == JString: return "on"
  let n = x{"not"}
  if n != nil and n.kind == JObject and n.len == 1:
    if (n{"on"} != nil and n["on"].kind == JString) or (n{"get"} != nil and n["get"].kind == JString): return "off"
  if x{"group"} != nil and x["group"].kind == JString: return "group"
  if x{"on_page"} != nil and x["on_page"].kind == JString: return "page"
  if x{"held"} != nil and x["held"].kind in {JBool, JInt}: return "held"
  let e = x{"eq"}
  if e != nil and e.kind == JArray and e.len == 2 and e[1].kind == JString:
    if (e[0]{"option"} != nil and e[0]["option"].kind == JString) or (e[0]{"get"} != nil and e[0]["get"].kind == JString):
      return "option"
  let g = x{"ge"}
  if g != nil and g.kind == JArray and g.len == 2 and g[1].kind == JInt:
    if (g[0]{"knob"} != nil and g[0]{"id"} != nil) or (g[0]{"get"} != nil and g[0]["get"].kind == JString):
      return "at_least"
  ""

proc cond_read(x: JsonNode): JsonNode =
  ## What a condition reads ({"on": g}, {"get": m}, {"option": g}, {"knob": ..}).
  case x.cond_kind
  of "on": x
  of "off": x["not"]
  of "option": x["eq"][0]
  of "at_least": x["ge"][0]
  else: nil

proc cond_subject*(x: JsonNode): (string, string) = x.cond_read.read_subject

proc cond_gear*(x: JsonNode): string =
  let (t, id) = x.cond_subject
  if t == "gear": id else: ""

proc cond_target*(x: JsonNode): string =
  ## Its gear, memory, group or page.
  case x.cond_kind
  of "group": x["group"].get_str
  of "page": x["on_page"].get_str
  else: x.cond_subject[1]

proc read_of(t, id: string, kind: string): JsonNode =
  if t == "memory": %*{"get": id}
  elif kind == "option": %*{"option": id}
  else: %*{"on": id}

proc new_cond*(kind: string, prev: JsonNode = nil): JsonNode =
  ## A condition of a kind, keeping the gear (or memory) of `prev` when there is one.
  let (t, id) = if prev != nil: prev.cond_subject else: ("", "")
  case kind
  of "off": %*{"not": read_of(t, id, "on")}
  of "option": %*{"eq": [read_of(t, id, "option"), ""]}
  of "at_least": (if t == "memory": %*{"ge": [{"get": id}, 1]} else: %*{"ge": [{"knob": "", "id": ""}, 64]})
  of "group": %*{"group": ""}
  of "page": %*{"on_page": ""}
  of "held": %*{"held": true}
  of "power": %*{"pedal": "power"}
  of "battery": %*{"not": {"pedal": "power"}}
  of "pedal_at_least": %*{"ge": [{"pedal": "battery"}, 20]}
  else: read_of(t, id, "on")

proc set_cond_target*(d: JsonNode, x: JsonNode, id: string, t = "gear"): JsonNode =
  ## The condition checking other gear (its first option, its first knob), a
  ## memory (`t` "memory"), a group or a page.
  case x.cond_kind
  of "off": %*{"not": read_of(t, id, "on")}
  of "option":
    let first = if t == "memory": (let vs = d.memory(id).mem_values; if vs.len > 0: vs[0] else: "")
                else: (let g = d.gear(id); if g.options.len > 0: g.options[0]{"id"}.get_str else: "")
    %*{"eq": [read_of(t, id, "option"), first]}
  of "at_least":
    let n = x["ge"][1]
    if t == "memory": %*{"ge": [{"get": id}, n]}
    else:
      let g = d.gear(id)
      %*{"ge": [{"knob": id, "id": (if g.knobs.len > 0: g.knobs[0]{"id"}.get_str else: "")}, n]}
  of "group": %*{"group": id}
  of "page": %*{"on_page": id}
  else: read_of(t, id, "on")

proc cond_missing*(d: JsonNode, x: JsonNode): string =
  ## Why a condition can't be checked yet ("" when it can).
  let k = x.cond_kind
  case k
  of "": (if x == nil: "has nothing to check" else: "")
  of "group": (if d.group(x["group"].get_str) == nil: "has no group picked" else: "")
  of "page": (if d.page_index(x["on_page"].get_str) < 0: "has no page picked" else: "")
  of "held", "power", "battery", "pedal_at_least": ""
  else:
    let (t, id) = x.cond_subject
    if t == "memory":
      let m = d.memory(id)
      let w = case k
        of "option": w_options
        of "at_least": w_knob
        else: w_onoff
      if m == nil: return "has no memory picked"
      if not m.mem_can(w): return "checks a memory of another kind"
      if k == "option" and x["eq"][1].get_str notin m.mem_values: return "has no value picked"
      return ""
    let g = d.gear(id)
    if g == nil: "has no gear picked"
    elif k == "option":
      if g.options.len == 0: "checks gear that has no options"
      elif g.option(x["eq"][1].get_str) == nil: "has no option picked"
      else: ""
    elif k == "at_least":
      if g.knob(x["ge"][0]{"id"}.get_str) == nil: "has no knob picked" else: ""
    elif not g.has_onoff: "checks gear that doesn't turn on and off"
    else: ""

proc held_text*(d: JsonNode, x: JsonNode): string =
  let h = x{"held"}
  if h.kind == JInt: secs_text(h.get_int) else: secs_text(d.hold_ms) & " (the rig's hold time)"

proc cond_text*(d: JsonNode, x: JsonNode): string =
  ## "Delay is on", "Loop mode is on Orange", "the rig matches Verse".
  let (t, id) = x.cond_subject
  let what = if t == "memory": d.memory(id).name_of("?") else: d.gear(id).name_of("?")
  case x.cond_kind
  of "on": what & (if t == "memory": " is yes" else: " is on")
  of "off": what & (if t == "memory": " is no" else: " is off")
  of "option":
    let v = x["eq"][1].get_str
    if t == "memory": what & " is " & d.memory(id).value_name(v)
    else: what & " is on " & d.gear(id).option(v).name_of("?")
  of "at_least":
    let r = x["ge"][0]
    (if t == "memory": what else: what & " " & d.gear(id).knob(r{"id"}.get_str).name_of("?")) &
      " is at least " & $x["ge"][1].get_int
  of "group": "the rig matches " & d.group(x["group"].get_str).name_of("?")
  of "page":
    for p in d.pages:
      if p{"id"}.get_str == x["on_page"].get_str: return "the pedal is on " & p.name_of("?")
    "the pedal is on ?"
  of "held": "it's been held at least " & d.held_text(x)
  of "power": "the pedal is on power"
  of "battery": "the pedal is on its battery"
  of "pedal_at_least":
    (if x["ge"][0]["pedal"].get_str == "battery": "the battery is" else: "the brightness is") &
      " at least " & $x["ge"][1].get_int & "%"
  else: "its condition holds"

proc fix_cond(d: JsonNode, x: JsonNode): JsonNode =
  ## The condition with whatever's gone left blank (for the editor to flag).
  let (t, id) = x.cond_subject
  case x.cond_kind
  of "on", "off", "option", "at_least":
    let w = case x.cond_kind
      of "option": w_options
      of "at_least": w_knob
      else: w_onoff
    if t == "memory":
      let m = d.memory(id)
      if not m.mem_can(w): return d.set_cond_target(x, "", "memory")
      if x.cond_kind == "option" and x["eq"][1].get_str notin m.mem_values: x["eq"].elems[1] = %""
    else:
      let g = d.gear(id)
      if not g.can(w): return d.set_cond_target(x, "")
      if x.cond_kind == "option" and g.option(x["eq"][1].get_str) == nil: x["eq"].elems[1] = %""
      if x.cond_kind == "at_least" and g.knob(x["ge"][0]{"id"}.get_str) == nil:
        x["ge"][0]["id"] = g.knobs[0]["id"]
  of "group":
    if d.group(x["group"].get_str) == nil: x["group"] = %""
  of "page":
    if d.page_index(x["on_page"].get_str) < 0: x["on_page"] = %""
  else: discard
  x

# A Depending step: one list per option of gear ({"option": g}), per value of
# a list memory ({"get": m}) or per page ({"page": true}).

proc match_subject*(a: JsonNode): (string, string) =
  let v = a{"value"}
  if v{"page"} != nil: ("page", "")
  elif v{"get"} != nil: ("memory", v["get"].get_str)
  else: ("gear", v{"option"}.get_str)

proc match_keys*(d: JsonNode, a: JsonNode): seq[(string, string)] =
  ## (key, name) of each list a Depending step can have, in order.
  let (t, id) = a.match_subject
  case t
  of "page":
    for p in d.pages: result.add (p{"id"}.get_str, p.name_of("?"))
  of "memory":
    let m = d.memory(id)
    for v in m.mem_values: result.add (v, m.value_name(v))
  else:
    for o in d.gear(id).options: result.add (o{"id"}.get_str, o.name_of("?"))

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
  ## "Then", "Otherwise", or the option's (value's, page's) name.
  if key == "then": return "Then"
  if key == "else": return (if a{"op"}.get_str == "match": "Any other" else: "Otherwise")
  let k = key[5 .. ^1]
  for (x, name) in d.match_keys(a):
    if x == k: return name
  k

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

proc source_targets(v: JsonNode, r: var seq[(string, string)]) =
  let b = v.source_base
  case v.source_kind
  of "knob": (if b["knob"].get_str != "" and ("gear", b["knob"].get_str) notin r: r.add ("gear", b["knob"].get_str))
  of "memory": (if b["get"].get_str != "" and ("memory", b["get"].get_str) notin r: r.add ("memory", b["get"].get_str))
  of "gear_on", "option":
    let g = b{"on"}.get_str(b{"option"}.get_str)
    if g != "" and ("gear", g) notin r: r.add ("gear", g)
  else: discard

proc step_targets*(a: JsonNode): seq[(string, string)] =
  ## ("gear" | "group" | "memory" | "timer", id) a step acts on (or checks
  ## or reads), its branches' too.
  proc note(r: var seq[(string, string)], t: (string, string)) =
    if t[1] != "" and t notin r: r.add t
  case a.step_kind
  of "if":
    let x = a{"cond"}
    case x.cond_kind
    of "group": result.note ("group", x.cond_target)
    of "on", "off", "option", "at_least": result.note x.cond_subject
    else: discard
  of "match":
    let (t, id) = a.match_subject
    if t != "page": result.note (t, id)
  of "cycle":
    for g in a{"groups"}.get_elems: result.note ("group", g.get_str)
  of "apply":
    if a{"group"} != nil: result.note ("group", a["group"].get_str)
  of "start", "stop": result.note ("timer", a{"timer"}.get_str)
  of "light":
    for k in ["switch", "level"]: source_targets(a{k}, result)
    if a{"colour"}{"palette"} != nil: source_targets(a["colour"]["palette"], result)
  of "clear_lights": source_targets(a{"switch"}, result)
  of "brightness": source_targets(a{"value"}, result)
  of "page", "": discard
  else:
    result.note a.subject
    if a.step_kind == "set": source_targets(a{"value"}, result)
    if a.step_kind == "pick" and a{"option"}{"get"} != nil: result.note ("memory", a["option"]["get"].get_str)
  for (_, b) in a.branches:
    for s in b:
      for t in s.step_targets: result.note t

proc colour_missing(d: JsonNode, c: JsonNode): string =
  if c == nil: return "has no colour"
  if c.kind == JInt: return (if c.get_int > d.colours: "uses a colour the palette doesn't have" else: "")
  if c{"palette"} != nil: return d.source_missing(c["palette"])
  ""

proc step_missing*(d: JsonNode, a: JsonNode): string =
  ## Why a step can't run yet ("" when it can).
  let k = a.step_kind
  case k
  of "": return ""
  of "page":
    let to = a{"to"}
    if to != nil and to.kind == JObject:
      let m = d.memory(to{"get"}.get_str)
      if m == nil or m.mem_kind != "enum": return "goes to the page a memory holds, but there's no such memory"
    elif to.get_str("next") notin ["next", "prev"] and d.page_index(to.get_str) < 0: return "goes to a page that's gone"
  of "cycle":
    if a{"groups"}.get_elems.len == 0: return "has no groups to cycle through"
    for g in a["groups"]:
      if d.group(g.get_str) == nil: return "cycles through a group that's gone"
  of "apply":
    if d.group(a{"group"}.get_str) == nil: return "has no group picked"
  of "if": return d.cond_missing(a{"cond"})
  of "match":
    let (t, id) = a.match_subject
    case t
    of "page":
      if not d.paged: return "depends on the page, and there's one page"
    of "memory":
      let m = d.memory(id)
      if m == nil: return "has no memory picked"
      if not m.mem_can(w_options): return "uses a memory that isn't a list"
    else:
      let g = d.gear(id)
      if g == nil: return "has no gear picked"
      if g.options.len == 0: return "uses gear that has no options"
  of "start", "stop":
    if d.timer(a{"timer"}.get_str) == nil: return "has no timer picked"
  of "light":
    for key in ["switch", "level"]:
      if a{key} != nil and a[key].kind != JInt:
        let m = d.source_missing(a[key])
        if m != "": return m
    return d.colour_missing(a{"colour"})
  of "clear_lights":
    if a{"switch"} != nil and a["switch"].kind != JInt: return d.source_missing(a["switch"])
  of "brightness": return d.source_missing(a{"value"})
  else:
    let (t, id) = a.subject
    if t == "memory":
      let m = d.memory(id)
      if m == nil: return "has no memory picked"
      if k == "set" and a{"value"}.kind == JObject: return d.source_missing(a["value"])   # from another value
      if not m.mem_can(want(k)): return "uses a memory of another kind"
      if k == "pick" and a{"value"}.get_str notin m.mem_values: return "has no value picked"
      if k == "set": return d.source_missing(a{"value"})
      return ""
    let g = d.gear(id)
    if g == nil: return (if want(k) in {w_onoff, w_options, w_knob}: "has no gear or memory picked" else: "has no gear picked")
    if not g.can(want(k)): return "uses gear that can't do that"
    case k
    of "pick":
      let o = a{"option"}
      if o != nil and o.kind == JObject:
        let m = d.memory(o{"get"}.get_str)
        if m == nil or m.mem_kind != "enum": return "picks the option a memory holds, but there's no such memory"
      elif g.option(o.get_str) == nil: return "has no option picked"
    of "trigger":
      if g.action(a{"action"}.get_str) == nil: return "has no action picked"
    of "set":
      if g.knob(a{"knob"}.get_str) == nil: return "has no knob picked"
      return d.source_missing(a{"value"})
    else: discard
  ""

# A control's step lists: a switch's `press`, `release` (let go), `doubletap`
# and its `held` lists ("held:<n>", each {"ms"?, "do"}); the document's
# `start`, `touched`, each timer's ("timer:<id>") and each MIDI handler's
# ("hears:<n>": its one case's `do`).

proc steps*(c: JsonNode, ev = "press"): JsonNode =
  ## The control's actions for an event (made if missing).
  if ev.starts_with("held:"):
    let k = parse_int(ev[5 .. ^1])
    let hs = c.obj("on").arr("held")
    while hs.len <= k: hs.add %*{"do": []}
    return hs[k].arr("do")
  c.obj("on").arr(ev)

proc read_steps*(c: JsonNode, ev: string): JsonNode =
  ## The same, or nil (nothing made).
  if c == nil: return nil
  if ev.starts_with("held:"):
    return c{"on"}{"held"}{parse_int(ev[5 .. ^1])}{"do"}
  c{"on"}{ev}

proc held_ms*(d: JsonNode, c: JsonNode, k: int): int =
  c{"on"}{"held"}{k}{"ms"}.get_int(d.hold_ms)

proc event_keys*(c: JsonNode): seq[string] =
  ## The switch's step lists, in order: press, let go, double-tap, each held.
  if c == nil: return
  for ev in ["press", "release", "doubletap"]:
    if c{"on"}{ev} != nil: result.add ev
  for k in 0 ..< c{"on"}{"held"}.get_elems.len: result.add "held:" & $k

proc add_held*(d: JsonNode, c: JsonNode) =
  ## Another "When held" list: the first at the rig's hold time, the next a
  ## second past the last.
  let hs = c.obj("on").arr("held")
  if hs.len == 0: hs.add %*{"do": []}
  else: hs.add %*{"ms": d.held_ms(c, hs.len - 1) + 1000, "do": []}

proc doc_lists*(d: JsonNode): seq[(string, JsonNode)] =
  ## The document's own step lists (key, steps).
  if d{"start"} != nil: result.add ("start", d["start"])
  if d{"touched"} != nil: result.add ("touched", d["touched"])
  if d{"power_changed"} != nil: result.add ("power_changed", d["power_changed"])
  for t in d.timers: result.add ("timer:" & t{"id"}.get_str, t.arr("do"))
  for k, h in d{"on_midi"}.get_elems:
    if h{"cases"}.get_elems.len > 0: result.add ("hears:" & $k, h["cases"][0].arr("do"))

proc doc_steps*(d: JsonNode, root: string): JsonNode =
  ## A document list by key (made if missing).
  if root.starts_with("timer:"):
    let t = d.timer(root[6 .. ^1])
    return (if t == nil: new_j_array() else: t.arr("do"))
  if root.starts_with("hears:"):
    let h = d.arr("on_midi")[parse_int(root[6 .. ^1])]
    let cs = h.arr("cases")
    if cs.len == 0: cs.add %*{"do": []}
    return cs[0].arr("do")
  d.arr(root)

proc read_doc_steps*(d: JsonNode, root: string): JsonNode =
  if root.starts_with("timer:"): return d.timer(root[6 .. ^1]){"do"}
  if root.starts_with("hears:"):
    let k = parse_int(root[6 .. ^1])
    return d{"on_midi"}{k}{"cases"}{0}{"do"}
  d{root}

proc add_hears*(d: JsonNode, event = "note"): int =
  ## When the pedal hears a message: any number, on any channel.
  d.arr("on_midi").add %*{"event": event, "cases": [{"do": []}]}
  d["on_midi"].len - 1

proc hears_text*(h: JsonNode): string =
  let ev = h{"event"}.get_str("note")
  let what = case ev
    of "cc": "a CC"
    of "pc": "a program change"
    else: "a note"
  let c = h{"cases"}{0}
  result = "When it hears " & (if c{"match"} != nil: what & " " & $c["match"].get_int else: what)
  if h{"channel"} != nil: result &= " on channel " & $h["channel"].get_int

# A switch (or an expression jack's switch) is toggle or momentary. Toggle:
# its steps run on each press. Momentary: they run on press and are undone
# when it's let go, so only steps that can be undone fit: turning gear on or
# off, and triggering an action (whose let-go message the pedal sends anyway).
# Momentary is written as a `release` list that is the undoing of the press
# steps, which the editor keeps so; any other `release` list is the switch's
# own "When let go" steps.

const MomentaryKinds* = ["toggle", "on", "off", "trigger"]

proc undo_step(a: JsonNode): JsonNode =
  ## Turning on, off, or on and off undone (nil: not one of those).
  let (t, id) = a.subject
  if id == "": return nil
  case a.step_kind
  of "toggle": (if t == "memory": %*{"op": "toggle", "target": id} else: %*{"op": "toggle", "gear": id})
  of "on": (if t == "memory": %*{"op": "set", "target": id, "value": false} else: %*{"op": "turn", "gear": id, "on": false})
  of "off": (if t == "memory": %*{"op": "set", "target": id, "value": true} else: %*{"op": "turn", "gear": id, "on": true})
  else: nil

proc undo_steps*(press: JsonNode): JsonNode =
  ## What letting go of a momentary switch does: the press steps undone, last first.
  result = new_j_array()
  for k in countdown(press.len - 1, 0):
    let u = undo_step(press[k])
    if u != nil: result.add u

proc momentary*(c: JsonNode): bool =
  ## Its let-go steps are its press steps undone.
  let r = c{"on"}{"release"}
  r != nil and r == undo_steps(c{"on"}{"press"}.get_elems.to_j)

proc release_follows*(c: JsonNode): bool = c.momentary
  ## (the same: its let-go steps are the editor's to keep)

proc set_momentary*(c: JsonNode, on: bool) =
  ## Momentary, or toggle (its let-go steps, whatever they were, go).
  if on: c.obj("on")["release"] = undo_steps(c.steps("press"))
  elif c{"on"} != nil: c["on"].drop "release"

proc sync_release*(c: JsonNode, was = true) =
  ## After its press steps changed: a switch that was momentary stays so.
  if was and c{"on"}{"release"} != nil: c["on"]["release"] = undo_steps(c.steps("press"))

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
  let (t, id) = a.subject
  if t == "memory":
    return case a.step_kind
      of "toggle", "on", "off": %*{"get": id}
      of "pick": %*{"eq": [{"get": id}, a["value"]]}
      else: %"down"
  case a.step_kind
  of "toggle", "on", "off": %*{"on": a["gear"]}
  of "pick":
    if a["option"].kind != JString: %"down" else: %*{"eq": [{"option": a["gear"]}, a["option"]]}
  of "apply": %*{"group": a["group"]}
  of "cycle":
    var any = new_j_array()
    for g in a["groups"]: any.add %*{"group": g}
    if any.len == 1: any[0] else: %*{"or": any}
  of "set":
    if a{"value"}.kind == JInt: %*{"eq": [{"knob": a["gear"], "id": a["knob"]}, a{"value"}]} else: %"down"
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
      of "get":
        if v.kind == JString and d.memory(v.get_str) == nil: return false
      of "eq":
        let o = v{0}{"option"}
        if o != nil and v{1}.kind == JString and d.gear(o.get_str).option(v[1].get_str) == nil: return false
        let m = v{0}{"get"}
        if m != nil and v{1}.kind == JString and v[1].get_str notin d.memory(m.get_str).mem_values: return false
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
  ## ("gear" | "group" | "memory" | "timer", id) a control acts on: its
  ## steps (every list), the knob it moves.
  for ev in c.event_keys:
    for a in c.read_steps(ev).get_elems:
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
  proc fix_source(v: JsonNode): JsonNode =
    ## A value reading what's gone reads nothing (for the editor to flag).
    let b = v.source_base
    case v.source_kind
    of "knob":
      let g = d.gear(b["knob"].get_str)
      if g == nil or g.knobs.len == 0: (b["knob"] = %""; b["id"] = %"")
      elif g.knob(b["id"].get_str) == nil: b["id"] = g.knobs[0]["id"]
    of "memory":
      if d.memory(b["get"].get_str) == nil: b["get"] = %""
    else: discard
    v
  if k == "if":
    a["cond"] = d.fix_cond(a{"cond"})
    for (_, b) in a.branches:
      for s in b: d.fix_step(s)
    return
  if k == "match":
    let (t, id) = a.match_subject
    if t == "gear" and d.gear(id).options.len == 0: a["value"]["option"] = %""
    if t == "memory" and not d.memory(id).mem_can(w_options): a["value"]["get"] = %""
    let keys = d.match_keys(a).map_it(it[0])
    var gone: seq[string]
    for o, _ in a.obj("cases").pairs:
      if o notin keys: gone.add o
    for o in gone: a["cases"].delete o
    for (_, b) in a.branches:
      for s in b: d.fix_step(s)
    return
  case k
  of "start", "stop":
    if d.timer(a{"timer"}.get_str) == nil: a["timer"] = %""
    return
  of "light":
    for key in ["switch", "level"]:
      if a{key} != nil and a[key].kind != JInt: a[key] = fix_source(a[key])
    if a{"colour"}{"palette"} != nil: a["colour"]["palette"] = fix_source(a["colour"]["palette"])
    return
  of "clear_lights":
    if a{"switch"} != nil and a["switch"].kind != JInt: a["switch"] = fix_source(a["switch"])
    return
  of "brightness":
    a["value"] = fix_source(a{"value"})
    return
  else: discard
  let (t, id) = a.subject
  if t == "memory":
    let m = d.memory(id)
    if m == nil or (not m.mem_can(want(k)) and not (k == "set" and a{"value"}.kind == JObject)): a["target"] = %""
    elif k == "pick" and a{"value"}.get_str notin m.mem_values: a["value"] = %m.mem_values[0]
    elif k == "set": a["value"] = fix_source(a{"value"})
    return
  if k == "set" and a{"value"} != nil: a["value"] = fix_source(a["value"])
  if k == "pick" and a{"option"}.kind == JObject:
    if d.memory(a["option"]{"get"}.get_str) == nil: a["option"] = %""
  if k == "page" and a{"to"}.kind == JObject:
    if d.memory(a["to"]{"get"}.get_str) == nil: a["to"] = %"next"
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
      if a{"option"}.kind == JString and g.option(a{"option"}.get_str) == nil: a["option"] = g.options[0]["id"]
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
    was_release.add c.momentary
  for k, c in d.all_controls:
    for ev in c.event_keys:
      for a in c.read_steps(ev).get_elems: d.fix_step(a)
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
      let m = d.memory(id)
      if m != nil:                           # a memory the group sets: a value it has
        let v = s{"value"}
        case m.mem_kind
        of "bool": (if v == nil or v.kind != JBool: s["value"] = %true)
        of "enum": (if v == nil or v.kind != JString or v.get_str notin m.mem_values: s["value"] = %m.mem_values[0])
        else: (if v == nil or v.kind != JInt: s["value"] = %m.mem_lo)
        continue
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
  for (_, xs) in d.doc_lists:
    for a in xs.get_elems: d.fix_step(a)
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

proc delete_memory*(d: JsonNode, id: string) =
  var keep = new_j_array()
  for m in d.memories:
    if m{"id"}.get_str != id: keep.add m
  if keep.len == 0: d.drop "state" else: d["state"] = keep
  for _, gr in d{"groups"}.get_fields: gr{"sets"}.drop id
  d.prune

proc remove_mem_value*(d: JsonNode, id: string, k: int) =
  ## A list memory's value k goes (it keeps at least one); what used it
  ## moves to the first.
  let m = d.memory(id)
  if m == nil or m.mem_values.len <= 1 or k < 0 or k >= m.mem_values.len: return
  let v = m["values"][k].get_str
  m["values"].elems.delete k
  if k < m{"names"}.get_elems.len: m["names"].elems.delete k
  if m{"default"}.get_str == v: m["default"] = m["values"][0]
  d.prune

proc delete_timer*(d: JsonNode, id: string) =
  var keep = new_j_array()
  for t in d.timers:
    if t{"id"}.get_str != id: keep.add t
  if keep.len == 0: d.drop "timers" else: d["timers"] = keep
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
  ## The first three knobs of the first gear the switch acts on that has
  ## any (none if holding it does steps of its own).
  result = new_j_array()
  if c{"on"}{"held"}.get_elems.len > 0: return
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
      let keys = d.match_keys(a).map_it(it[0])
      var gone: seq[string]
      for o, _ in a.obj("cases").pairs:
        if o notin keys: gone.add o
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
  for key in ["start", "touched", "power_changed"]:   # the rig's own steps, the same as a control's
    if d{key} != nil:
      let keep = d.runnable(d[key])
      if keep.len == 0: d.drop key else: d[key] = keep
  for t in d{"timers"}.get_elems:
    t["do"] = d.runnable(t{"do"})
    for k in ["name"]: t.drop k
  if d{"on_midi"} != nil:
    var keep = new_j_array()
    for h in d["on_midi"]:
      var cases = new_j_array()
      for cs in h{"cases"}.get_elems:
        cs["do"] = d.runnable(cs{"do"})
        if cs["do"].len > 0: cases.add cs
      if cases.len > 0:
        h["cases"] = cases
        keep.add h
    if keep.len == 0: d.drop "on_midi" else: d["on_midi"] = keep
  var hold = false
  for c in d{"controls"}.get_elems:
    let following = c{"light"} != nil and d.follows(c)   # (no light stays dark)
    if c.momentary:
      var keep = new_j_array()
      for a in c{"on"}{"press"}.get_elems:
        if a.step_kind in MomentaryKinds: keep.add a
      c["on"]["press"] = keep
    if c{"on"} != nil:
      for ev in ["press", "release", "doubletap"]:
        if c["on"]{ev} != nil: c["on"][ev] = d.runnable(c["on"][ev])
      if c["on"]{"held"} != nil:
        var keep = new_j_array()
        for h in c["on"]["held"]:
          h["do"] = d.runnable(h{"do"})
          if h["do"].len > 0: keep.add h
        if keep.len == 0: c["on"].drop "held" else: c["on"]["held"] = keep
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
      let ek = if c.momentary or c{"on"}{"held"} != nil: new_j_array() else: doc.edit_knobs(c)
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
  d.step_problems(d{"touched"}, "touched", "When anything is touched,", result)
  d.step_problems(d{"power_changed"}, "power_changed", "When the power changes,", result)
  for t in d.timers:
    d.step_problems(t{"do"}, "timer " & t{"id"}.get_str, "Timer " & t.name_of("?") & ",", result)
  for h in d{"on_midi"}.get_elems:
    d.step_problems(h{"cases"}{0}{"do"}, "hears", hears_text(h) & ",", result)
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
    if not c.release_follows:
      d.step_problems(c{"on"}{"release"}, what, "When let go,", result)
    d.step_problems(c{"on"}{"doubletap"}, what, "When double-tapped,", result)
    for k, h in c{"on"}{"held"}.get_elems:
      d.step_problems(h{"do"}, what, "When held for " & secs_text(d.held_ms(c, k)) & ",", result)
    if c{"on"}{"held"}.get_elems.len > 0 and d.edit_knobs(c).len > 0 and not c.momentary:
      result.add Problem(what: what, text: "Holding it edits its knobs, so its When held steps don't fit with that: take out one or the other.")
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

# --- patterns: conveniences that write ordinary steps --------------------------------------------

proc pattern_memory(d: JsonNode, name, kind: string, values: seq[(string, string)] = @[],
                    lo = 0, hi = 127): string =
  ## A memory a pattern makes to keep something in (`values`: (id, name) of a list).
  var names: seq[string]
  for m in d.memories: names.add m{"name"}.get_str
  let n = unique_name(names, name)
  result = d.fresh_id(n)
  var m = %*{"id": result, "name": n, "type": kind}
  case kind
  of "enum":
    m["values"] = %values.map_it(it[0])
    m["names"] = %values.map_it(it[1])
    if values.len > 0: m["default"] = %values[0][0]
  of "int": m["min"] = %lo; m["max"] = %hi; m["default"] = %lo
  else: m["default"] = %false
  d.arr("state").add m

proc undo_parts(d: JsonNode, a: JsonNode, what: string): (seq[JsonNode], seq[JsonNode]) =
  ## What to do before step `a` (keep what it changes) and what undoes it
  ## when let go. Turning on and off undo by themselves; a trigger's let-go
  ## message goes anyway; the rest keep the old value in a memory, named
  ## after the step, and put it back.
  let u = undo_step(a)
  if u != nil: return (@[], @[u])
  let (t, id) = a.subject
  case a.step_kind
  of "pick", "next", "prev":
    if t == "memory":
      let m = d.memory(id)
      var vs: seq[(string, string)]
      for v in m.mem_values: vs.add (v, m.value_name(v))
      let keep = d.pattern_memory(m.name_of(id) & " before " & what, "enum", vs)
      return (@[%*{"op": "set", "target": keep, "value": {"get": id}}],
              @[%*{"op": "set", "target": id, "value": {"get": keep}}])
    let g = d.gear(id)
    var vs: seq[(string, string)]
    for o in g.options: vs.add (o{"id"}.get_str, o.name_of("?"))
    let keep = d.pattern_memory(g.name_of(id) & " before " & what, "enum", vs)
    (@[%*{"op": "set", "target": keep, "value": {"option": id}}],
     @[%*{"op": "pick", "gear": id, "option": {"get": keep}}])
  of "set":
    if t == "memory":
      let m = d.memory(id)
      let keep = d.pattern_memory(m.name_of(id) & " before " & what, "int", lo = m.mem_lo, hi = m.mem_hi)
      return (@[%*{"op": "set", "target": keep, "value": {"get": id}}],
              @[%*{"op": "set", "target": id, "value": {"get": keep}}])
    let g = d.gear(id)
    let k = a{"knob"}.get_str
    let keep = d.pattern_memory(g.name_of(id) & " " & g.knob(k).name_of(k) & " before " & what, "int", lo = -1)
    # (a knob the pedal hasn't sent yet is -1: nothing to put back)
    (@[%*{"op": "set", "target": keep, "value": {"knob": id, "id": k}}],
     @[%*{"op": "if", "cond": {"ge": [{"get": keep}, 0]},
          "then": [{"op": "knob", "gear": id, "knob": k, "value": {"get": keep}}]}])
  of "brightness":
    let keep = d.pattern_memory("Brightness before " & what, "int", lo = 0, hi = 100)
    (@[%*{"op": "set", "target": keep, "value": {"pedal": "brightness"}}],
     @[%*{"op": "set", "pedal": "brightness", "value": {"get": keep}}])
  of "page":
    if not d.paged: return
    var vs: seq[(string, string)]
    for p in d.pages: vs.add (p{"id"}.get_str, p.name_of("?"))
    let keep = d.pattern_memory("Page before " & what, "enum", vs)
    (@[%*{"op": "set", "target": keep, "value": {"page": true}}],
     @[%*{"op": "page", "to": {"get": keep}}])
  of "apply":
    let gr = d.group(a{"group"}.get_str)
    var before, after: seq[JsonNode]
    for gid, s in gr{"sets"}.get_fields:
      let m = d.memory(gid)
      if m != nil:
        let (b, u) = d.undo_parts(%*{"op": "set", "target": gid, "value": s{"value"}}, what)
        before.add b; after.add u
        continue
      let g = d.gear(gid)
      if s{"on"} != nil and g.has_onoff:
        let keep = d.pattern_memory(g.name_of(gid) & " on before " & what, "bool")
        before.add %*{"op": "set", "target": keep, "value": {"on": gid}}
        after.add %*{"op": "if", "cond": {"get": keep}, "then": [{"op": "turn", "gear": gid, "on": true}],
                     "else": [{"op": "turn", "gear": gid, "on": false}]}
      if s{"option"} != nil and g.options.len > 0:
        let (b, u) = d.undo_parts(%*{"op": "pick", "gear": gid, "option": s["option"]}, what)
        before.add b; after.add u
      for k, _ in s{"knobs"}.get_fields:
        let (b, u) = d.undo_parts(%*{"op": "knob", "gear": gid, "knob": k, "value": 0}, what)
        before.add b; after.add u
    (before, after)
  else: (@[], @[])

proc undo_on_let_go*(d: JsonNode, c: JsonNode, ev: string, what: string): int =
  ## "Undo these when let go": the steps of a When pressed or When held list,
  ## undone in When let go (last first), as ordinary steps: turning on and
  ## off reversed; an option, a knob, a page or a group's settings kept in a
  ## memory just before and put back. A When held list's are undone only if
  ## it got that far. Steps inside If and Depending on aren't (they're
  ## counted in the result: how many steps it couldn't undo).
  let xs = c.steps(ev)
  var undo: seq[JsonNode]
  var k = 0
  while k < xs.len:
    let a = xs[k]
    if a.step_kind in ["if", "match", "cycle", "light", "clear_lights", "start", "stop"] or d.step_missing(a) != "":
      if a.step_kind notin ["trigger"]: inc result
      inc k
      continue
    let (before, after) = d.undo_parts(a, what)
    for j, b in before: xs.elems.insert(b, k + j)
    k += before.len + 1
    for u in after: undo.insert(u, 0)
  if undo.len == 0: return
  var rel = c.steps("release")
  if ev.starts_with("held:"):
    let n = parse_int(ev[5 .. ^1])
    let h = c{"on"}{"held"}{n}
    let cond = if h{"ms"} == nil: %*{"held": true} else: %*{"held": h["ms"].get_int}
    rel.add %*{"op": "if", "cond": cond, "then": undo}
  else:
    for u in undo: rel.add u

proc tap_or_hold*(d: JsonNode, c: JsonNode): bool =
  ## "Tap or hold": a tap turns it on and off; held past the rig's hold
  ## time it's on (or off) only while held. Writes When pressed: turn on
  ## and off; When let go: if held at least the hold time, turn on and off
  ## again. Its first step's gear (or memory); false if it has none.
  let a = c{"on"}{"press"}{0}
  if a == nil or a.step_kind notin ["toggle", "on", "off"]: return false
  let (t, id) = a.subject
  if id == "": return false
  let flip = if t == "memory": %*{"op": "toggle", "target": id} else: %*{"op": "toggle", "gear": id}
  c.obj("on")["press"] = %*[flip]
  c["on"]["release"] = %*[{"op": "if", "cond": {"held": true}, "then": [flip.copy]}]
  true

proc toggle_mem_member*(d: JsonNode, gid, mid: string) =
  ## A memory in a group (or out of it): it starts at the memory's start value.
  let s = d.group(gid).obj("sets")
  if s{mid} != nil: s.delete mid
  else:
    let m = d.memory(mid)
    s[mid] = %*{"value": (case m.mem_kind
                          of "enum": m{"default"}.get_str(m.mem_values[0]).newJString
                          of "int": newJInt(m{"default"}.get_int(m.mem_lo))
                          else: newJBool(true))}

proc doc_uses*(d: JsonNode, what, id: string): seq[string] =
  ## The rig's own lists that use gear, a group, a memory or a timer: "start",
  ## "touched", "power_changed", "timer:<id>", "hears:<n>".
  for (key, xs) in d.doc_lists:
    block found:
      for a in xs.get_elems:
        if (what, id) in a.step_targets:
          result.add key
          break found

proc memory_users*(d: JsonNode, id: string): seq[string] =
  ## Groups that set a memory.
  for gid, g in d{"groups"}.get_fields:
    if g{"sets"}{id} != nil: result.add gid

proc is_tap_or_hold*(c: JsonNode): bool =
  ## Its steps are the ones "Tap or hold" writes.
  let p = c{"on"}{"press"}
  let r = c{"on"}{"release"}
  if p == nil or r == nil or p.len != 1 or r.len != 1 or p[0].step_kind != "toggle": return false
  r[0] == %*{"op": "if", "cond": {"held": true}, "then": [p[0]]}
