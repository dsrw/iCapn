## The editor's document model: a v1 document (dsl/SCHEMA-V1.md) and the
## edits the editor makes to it. Pure JSON, no browser: the UI (main.nim)
## copies the document, calls these on the copy and commits it as one undo
## step; tests/test_editor_model.nim runs them natively.
##
## What the editor calls a switch's **steps** are its `press` actions, one
## editor kind each (`step_kind`). A step still missing what it acts on (gear
## not picked yet) stays in the document and is a problem (`problems`);
## `playable` leaves it out of what the pedal gets. A switch's light follows
## its first step (`auto_light`), in the color (`Look`) the switch keeps.
##
## Gear has parts (rules/parts): toggles (on and off), lists (options),
## knobs and actions, each with an id. A step, a condition or a light names
## the gear and the part. The Pedal (`pedal`) is gear that's always there:
## its built-in parts are the pedal's own values (its page, brightness,
## battery, power), and the rig's own memories are its other parts, which
## send nothing.

import std/[json, strutils, sets, tables, sequtils]
import ../../../src/icaptain/models/palette
import ../../../src/icaptain/rules/[parts, loops]
from ../../../src/icaptain/models/config import default_palette
from ../../../src/icaptain/models/controls import MAX_SWITCH_GROUPS
from ../../../src/icaptain/rules/knob_edit import fit_name, knob_shorts, knob_rgb
import known_gear, device

export parts, known_gear, device

const
  DEFAULT_LIT* = 4     ## green
  STEP_KINDS* = [("on", "Turn on"), ("off", "Turn off"), ("toggle", "Toggle"),
                ("pick", "Pick an option"), ("next", "Next option"), ("prev", "Previous option"),
                ("page", "Go to page"), ("next_page", "Next page"), ("prev_page", "Previous page"),
                ("set", "Set a knob or number"), ("apply", "Apply group"), ("clear", "Clear group"),
                ("store", "Store in group"),
                ("trigger", "Trigger"), ("press", "Press a pad"), ("send", "Send MIDI"),
                ("light", "Set a light"), ("clear_lights", "Clear lights"),
                ("start", "Start a timer"), ("stop", "Stop a timer"),
                ("if", "If…")]
  COND_KINDS* = [("is", "Something is…"), ("group", "The rig matches a group"),
                ("held", "It's been held at least")]
    ## What a condition checks, as the editor offers it. "Something is…"
    ## is any part with a value (`IS_KINDS`: a toggle on or off, a list's
    ## option, a knob or number at least or below a number).
  IS_KINDS* = ["on", "off", "option", "at_least", "below", "pad_lit", "pad_eq"]
    ## The conditions "Something is…" writes, by what they compare (a pad:
    ## lit, or its color number, 0 dark: PADS.md).
  DEFAULT_HOLD_MS* = 1000  ## the rig's hold time when it doesn't say (v1.DEFAULT_HOLD_MS): When
    ## held, "held", and holding a switch to edit its knobs
  DOUBLETAP_MS* = 300     ## how long a double-tap switch's press waits
  MAX_DEPTH* = 2   ## how deep the editor nests If steps (an Else if is no deeper)

type
  Want* = enum
    ## What a step needs to act on: a kind of part, or a group.
    W_NONE, W_ONOFF, W_OPTIONS, W_ACTION, W_KNOB, W_GROUP,
    W_PAD    ## a pad (PADS.md): pressed, and colored by the host
    W_DIAL   ## a controller's knob (CONTROLLERS.md): moves a gear knob
    W_FADER  ## a controller's fader
    W_STATE  ## a part with a value: a toggle, a list or a knob (a condition's "Something is…")

  PartUse* = enum
    ## Which parts a picker offers: any (`PU_READ`: a condition, a value),
    ## those a step can set (`PU_SET`: not the Pedal's read-only ones), or
    ## the gear's own (`PU_OWN`: none of the Pedal's built-in ones).
    PU_READ, PU_SET, PU_OWN

  Slot* = object
    ## A control's place on the pedal: kind "switch" (index 1..10),
    ## "expression" (1..2) or "encoder" (index 0); or a controller's pad the
    ## pedal plays (kind "pad", CONTROLLERS.md, "Pads you play"), knob ("dial") or
    ## fader ("fader", CONTROLLERS.md): `pad` its gear and part, "gear/part".
    kind*: string
    index*: int
    pad*: string

  Problem* = object
    what*: string      ## "switch 3", "exp 1@fx", "page fx", "group verse", "gear thu", "rig" …
    text*: string
    blocks*: bool      ## the rig can't go to the pedal till it's fixed (the compiler's
                       ## error says the same, less plainly: the editor shows this)

# --- the palette: the rig's (`palette`, as palette.json's "colors"), or the default --------
# Colors only (hues at full brightness); a light says how bright.

proc palette_of*(d: JsonNode): Palette =
  let xs = d{"palette"}
  if xs == nil or xs.kind != JArray: return default_palette()
  for x in xs: result.colors.add parse_hex(x.get_str("000000"))

proc palette_json(p: Palette): JsonNode =
  result = new_j_array()
  for c in p.colors: result.add %c.to_hex

proc hex_of*(d: JsonNode, index: int): string =
  ## A palette color, "#rrggbb" (the pedal's own maths, without the screen's
  ## blue lift: a browser shows blue as it is).
  "#" & d.palette_of.hue(index).to_hex

proc shade_hex*(d: JsonNode, index, level: int): string =
  ## A color at a brightness as the pedal draws it (palette.shown_of: an
  ## unlit switch stays visibly colored), "#rrggbb".
  "#" & d.palette_of.shown_of(shade(index, level)).to_hex

proc led_hex*(led: string): string =
  ## An LED's output ("#rrggbb", from the simulator) as the LED looks
  ## (palette.led_seen).
  if led.len != 7: return ""
  "#" & rgb_color(parse_hex_int(led[1 .. ^1])).led_seen.to_hex

proc minilab_led_hex*(rgb7: int): string =
  ## A MiniLab 3's pad lit with this 7-bit RGB (0xRRGGBB, each 0..127: what the
  ## pedal sends it, `controllers.minilab_rgb`) as it looks, drawn as the
  ## pedal's own LEDs are: its value taken as the LED's duty, the LED gamma
  ## undone (palette.led_seen). (How the MiniLab drives its LEDs isn't known:
  ## CONTROLLERS.md, "To check".)
  let up = proc (x: int): int = (x and 0x7F) * 255 div 127
  let c = rgb_color((up(rgb7 shr 16) shl 16) or (up(rgb7 shr 8) shl 8) or up(rgb7))
  var seen = c.led_seen
  if c.r == 0: seen.r = 0                                # (a channel that's off is off: the
  if c.g == 0: seen.g = 0                                # inverse's flat bottom isn't light)
  if c.b == 0: seen.b = 0
  "#" & seen.to_hex

proc base_hex*(d: JsonNode, index: int): string = "#" & d.palette_of.hue(index).to_hex
proc colors*(d: JsonNode): int = d.palette_of.count

proc rig_unlit*(d: JsonNode): int =
  ## How bright a switch's color is unlit, unless it says (Settings).
  d{"display"}{"unlit"}.get_int(DEFAULT_UNLIT_LEVEL)

proc set_rig_unlit*(d: JsonNode, level: int) =
  let display = if d{"display"} != nil and d["display"].kind == JObject: d["display"]
                else: (d["display"] = new_j_object(); d["display"])
  let v = clamp(level, 0, 100)
  if v != DEFAULT_UNLIT_LEVEL: display["unlit"] = %v
  elif display{"unlit"} != nil: display.delete "unlit"
  if display.len == 0: d.delete "display"

proc set_color*(d: JsonNode, index: int, hex: string) =
  ## Change a palette color (the rig gets a palette of its own).
  var p = d.palette_of
  if not p.valid_index(index): return
  p.set_hue(index, parse_hex(hex))
  d["palette"] = palette_json(p)

proc add_color*(d: JsonNode): int =
  ## Another color at the end (a copy of the last); its number.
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
      if k in ["color", "else"] and v.kind == JInt: acc.add v.get_int
      elif k in ["unlit", "else"] and v.kind == JObject: light_numbers(v, acc)
      elif k == "colors":
        for _, e in v.pairs: light_numbers(e, acc)
      elif k == "elif": light_numbers(v, acc)
  of JArray:
    for v in n: light_numbers(v, acc)
  else: discard

proc color_uses*(d: JsonNode, index: int): seq[string]
  ## What uses a palette color (defined with the steps, below).

proc color_used*(d: JsonNode, index: int): bool = d.color_uses(index).len > 0

proc remove_last_color*(d: JsonNode): bool =
  ## The last color goes, unless something uses it (`color_uses`).
  var p = d.palette_of
  if p.count <= 1 or d.color_used(p.count): return false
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
     "display": {"switches": true, "status": "changes", "log_midi": "both"}}

# --- rigs: the editor keeps several; each has an id of its own, made when it's created ----

proc rig_id*(d: JsonNode): string = d{"editor"}{"id"}.get_str

proc set_rig_id*(d: JsonNode, id: string) =
  if d{"editor"} == nil or d["editor"].kind != JObject: d["editor"] = new_j_object()
  d["editor"]["id"] = %id

proc rig_name*(d: JsonNode): string = d{"name"}.get_str("My rig")

proc unused_name*(name: string, names: open_array[string]): string =
  ## `name`, or with a number after it if another rig has it.
  result = name
  var n = 2
  while result in names:
    result = name & " " & $n
    inc n

proc gear*(d: JsonNode, id: string): JsonNode =
  ## Gear by id; the Pedal (`pedal`) with its built-in parts (`pedal_gear`:
  ## a fresh object, its own parts the document's). Change gear's part lists
  ## through `stored_gear`.
  if id == PEDAL_ID: pedal_gear(d) else: d{"gear"}{id}

proc stored_gear*(d: JsonNode, id: string): JsonNode =
  ## Gear as the document has it (the Pedal's own parts: made if missing).
  if id == PEDAL_ID: d.obj("gear").obj(PEDAL_ID) else: d{"gear"}{id}

proc tidy_pedal(d: JsonNode) =
  ## The Pedal with no parts of its own isn't written down.
  let p = d{"gear"}{PEDAL_ID}
  if p == nil: return
  for k in PART_KINDS:
    if p{k} != nil and p[k].len == 0: p.delete k
  if p.len == 0: d["gear"].delete PEDAL_ID

proc group*(d: JsonNode, id: string): JsonNode = d{"groups"}{id}

proc stored_in*(d: JsonNode, id: string): bool =
  ## A Store in group step keeps values in group `id` (it, or the group a
  ## list's option names).
  proc walk(n: JsonNode): bool =
    case n.kind
    of JObject:
      if n{"op"}.get_str == "store":
        let g = n{"group"}
        if g != nil and g.kind == JString and g.get_str == id: return true
        if g != nil and g.kind == JObject:
          let li = d{"gear"}{g{"option"}.get_str}
          for part in li{"lists"}.get_elems:
            if part{"id"}.get_str == g{"part"}.get_str:
              for o in part{"options"}.get_elems:
                if o{"group"}.get_str == id: return true
      for k, v in n.pairs:
        if k != "editor" and walk(v): return true
    of JArray:
      for v in n:
        if walk(v): return true
    else: discard
  walk(d)


proc timer*(d: JsonNode, id: string): JsonNode =
  ## One of the document's timers by id, or nil.
  if id == "": return nil
  for t in d{"timers"}.get_elems:
    if t{"id"}.get_str == id: return t

proc taken(d: JsonNode, id: string): bool =
  d.gear(id) != nil or d.group(id) != nil or d.timer(id) != nil or id in RESERVED_GEAR_IDS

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

proc own_gear_ids*(d: JsonNode): seq[string] =
  ## Gear the rig has, in the order the editor shows it: all but the Pedal.
  for id, _ in d{"gear"}.get_fields:
    if id != PEDAL_ID: result.add id

proc gear_ids*(d: JsonNode): seq[string] =
  ## Every gear: the Pedal first (always there), then the rig's own.
  @[PEDAL_ID] & d.own_gear_ids

proc group_ids*(d: JsonNode): seq[string] =
  for id, _ in d{"groups"}.get_fields: result.add id

proc name_of*(n: JsonNode, fallback: string): string =
  let s = n{"name"}.get_str("")
  if s == "": fallback else: s

# --- what gear can do: its parts --------------------------------------------------------------

proc toggles*(g: JsonNode): seq[JsonNode] = g.parts(TOGGLES)
proc lists*(g: JsonNode): seq[JsonNode] = g.parts(LISTS)
proc knobs*(g: JsonNode): seq[JsonNode] = g.parts(KNOBS)
proc actions*(g: JsonNode): seq[JsonNode] = g.parts(ACTIONS)
proc pads*(g: JsonNode): seq[JsonNode] = g.parts(PADS)
proc dials*(g: JsonNode): seq[JsonNode] = g.parts(DIALS)
proc faders*(g: JsonNode): seq[JsonNode] = g.parts(FADERS)
proc encoders*(g: JsonNode): seq[JsonNode] = g.parts(ENCODERS)

proc toggle_part*(g: JsonNode, id: string): JsonNode = g.find_in(TOGGLES, id)
proc list_part*(g: JsonNode, id: string): JsonNode = g.find_in(LISTS, id)
proc knob*(g: JsonNode, id: string): JsonNode = g.find_in(KNOBS, id)
proc pad_part*(g: JsonNode, id: string): JsonNode = g.find_in(PADS, id)
proc action*(g: JsonNode, id: string): JsonNode = g.find_in(ACTIONS, id)
proc option*(list: JsonNode, id: string): JsonNode = list.find_option(id)

proc kind_of*(w: Want): string =
  ## The kind of part a want is for ("" for none).
  case w
  of W_ONOFF: TOGGLES
  of W_OPTIONS: LISTS
  of W_KNOB: KNOBS
  of W_ACTION: ACTIONS
  of W_PAD: PADS
  of W_DIAL: DIALS
  of W_FADER: FADERS
  else: ""

proc want_of*(kind: string): Want =
  case kind
  of TOGGLES: W_ONOFF
  of LISTS: W_OPTIONS
  of KNOBS: W_KNOB
  of ACTIONS: W_ACTION
  of PADS: W_PAD
  else: W_NONE

const STATE_KINDS* = [TOGGLES, LISTS, KNOBS, PADS]
  ## The kinds of part with a value (what "Something is…" reads).

proc can*(g: JsonNode, w: Want): bool =
  if g == nil: return false
  case w
  of W_NONE, W_GROUP: true
  of W_STATE: STATE_KINDS.any_it(g.has_part(it))
  else: g.has_part(kind_of(w))

proc part_ok*(p: JsonNode, use: PartUse): bool =
  case use
  of PU_READ: true
  of PU_SET: not p.is_read_only
  of PU_OWN: not p.is_builtin

var lacking*: seq[string]
  ## The Pedal's built-in parts the open rig's device hasn't (`lacking_parts`): pickers
  ## leave them out (the editor sets it as the device changes).

proc use_parts*(g: JsonNode, kind: string, use: PartUse): seq[JsonNode] =
  ## Its parts of a kind a picker offers (none of the Pedal's the device hasn't).
  for p in g.parts(kind):
    if p.part_ok(use) and not (p.is_builtin and g.is_memory and p.part_id in lacking): result.add p

proc can_use*(g: JsonNode, w: Want, use: PartUse): bool =
  ## Gear a picker offers: one with a part of the kind (a group or nothing: any).
  if g == nil: return false
  case w
  of W_NONE, W_GROUP: true
  of W_STATE: STATE_KINDS.any_it(g.use_parts(it, use).len > 0)
  else: g.use_parts(kind_of(w), use).len > 0

proc first_use*(g: JsonNode, kind: string, use: PartUse): string =
  ## Its first part of a kind a picker offers ("" if none).
  let ps = g.use_parts(kind, use)
  if ps.len > 0: ps[0].part_id else: ""

proc step_use*(kind: string): PartUse =
  ## A step on a part sets it.
  PU_SET

proc does_nothing*(g: JsonNode): bool =
  g == nil or PART_KINDS.all_it(g.parts(it).len == 0)

proc two_or_more*(g: JsonNode, kind: string): bool = g.parts(kind).len >= 2
  ## Its parts of a kind need their own names (one goes by the gear's).

proc part_pairs*(g: JsonNode, kind: string, use = PU_READ): seq[(string, string)] =
  ## (id, name) of each part of a kind, for a picker.
  for p in g.use_parts(kind, use): result.add (p.part_id, p.name_of(p.part_id))

const BUILTIN_WORDS = {PEDAL_PAGE: "the page", PEDAL_BRIGHTNESS: "the brightness", PEDAL_BATTERY: "the battery",
                      PEDAL_POWER: "power", PEDAL_HAS_BATTERY: "a battery", PEDAL_TUNER: "the tuner"}.to_table
  ## What steps and conditions call the Pedal's built-in parts.

proc ref_text*(d: JsonNode, gid, pid: string): string =
  ## What steps, conditions and lights call a part: its gear's name, and the
  ## part's too when it's a knob or one of two or more of its kind ("Helix
  ## Delay"); the Pedal's part by its own name ("the page", a memory's name).
  let g = d.gear(gid)
  if g == nil: return "?"
  let p = g.find_part(pid)
  if p == nil: return g.name_of("?") & " ?"
  if p.is_builtin: return BUILTIN_WORDS[pid]
  let own = p{"name"}.get_str("")
  if g.is_memory: return (if own != "": own else: g.name_of("?"))
  let kind = g.part_kind(pid)
  if own != "" and (kind in [KNOBS, ACTIONS, PADS] or g.two_or_more(kind)): g.name_of("?") & " " & own
  else: g.name_of("?")

proc used_ccs(d: JsonNode, ch: int): HashSet[int] =
  for _, g in d{"gear"}.get_fields:
    if g.is_memory or g{"channel"}.get_int(1) != ch: continue
    for t in g.toggles:
      if t{"cc"} != nil: result.incl t["cc"].get_int
      for k in ["do_on", "do_off"]:            # what its own Send MIDI steps send on its channel
        for a in t{k}.get_elems:
          if a.is_send_midi and a.send_channel(ch) == ch:
            for m in a["midi"]:
              if m{"cc"} != nil: result.incl m["cc"].get_int
    for l in g.lists:
      if l{"send"} != nil and l["send"].kind == JObject: result.incl l["send"]{"cc"}.get_int
      for o in l.options:
        for m in o{"send"}.get_elems:
          if m{"cc"} != nil and m{"channel"} == nil: result.incl m["cc"].get_int
    for k in g.knobs: result.incl k{"cc"}.get_int
    for k in g.dials & g.faders: result.incl k{"cc"}.get_int
    for k in g.encoders:
      result.incl k{"cc"}.get_int
      if k{"push_cc"} != nil: result.incl k["push_cc"].get_int
    for a in g.actions:
      for m in a{"send"}.get_elems:
        if m{"cc"} != nil: result.incl m["cc"].get_int

proc free_cc*(d: JsonNode, ch: int, also: open_array[int] = []): int =
  ## The first CC from 20 up that nothing on this channel sends.
  let used = used_ccs(d, ch)
  result = 20
  while result in used or result in also: inc result

proc unique_item_id(xs: seq[JsonNode], name: string): string =
  let base = slug(name)
  result = base
  var n = 2
  while xs.any_it(it{"id"}.get_str == result):
    result = base & "_" & $n
    inc n

proc new_part_id(g: JsonNode, name: string): string = g.unique_part_id(slug(name))

# --- gear ----------------------------------------------------------------------------------

const TEMPLATES* = [
  ("effect", "Effect pedal", "On and off, a level knob"),
  ("amp", "Amp or modeler", "Channels by program change, a volume knob"),
  ("keys", "Keyboard or synth", "Sounds by program change"),
  ("daw", "DAW", "Play, stop and record"),
  ("looper", "Looper", "Record while held, play, undo, clear"),
  ("known", "Known gear", "Its MIDI already mapped: pick which"),
  ("blank", "Something else", "Start empty and add what it can do")]

proc add_gear*(d: JsonNode, name = ""): string =
  ## New gear that does nothing yet, on the channel of the last gear.
  var names: seq[string]
  var ch = 1
  for _, g in d.obj("gear").pairs:
    names.add g{"name"}.get_str
    if not g.is_memory: ch = g{"channel"}.get_int(1)
  let n = unique_name(names, if name != "": name else: "Gear")
  result = d.fresh_id(n)
  d["gear"][result] = %*{"name": n, "channel": ch}

proc cc_action(d: JsonNode, ch: int, name: string, held: bool, also: open_array[int]): JsonNode =
  let cc = d.free_cc(ch, also)
  result = %*{"id": slug(name), "name": name, "send": [{"cc": cc, "value": 127}]}
  if held: result["release"] = %*[{"cc": cc, "value": 0}]

proc apply_template*(d: JsonNode, id, tpl: string) =
  ## Fill in new gear's starting setup (and its name, if it has the default
  ## one). `tpl` is a Templates key, or a known_devices id: that device's MIDI and
  ## name, and the gear remembers it (`device`; "known" alone does nothing: the
  ## editor asks which first).
  let g = d.gear(id)
  if g == nil: return
  let ch = g{"channel"}.get_int(1)
  var title = ""
  for (k, t, _) in TEMPLATES:
    if k == tpl: title = t.split(' ')[0]
  case tpl
  of "effect":
    let cc = d.free_cc(ch)
    g["toggles"] = %*[{"id": DEFAULT_TOGGLE, "cc": cc}]
    g["knobs"] = %*[{"id": "level", "name": "Level", "cc": d.free_cc(ch, [cc])}]
  of "amp":
    g["lists"] = %*[pc_list("channel", "Channel", [("clean", "Clean"), ("crunch", "Crunch"), ("lead", "Lead")])]
    g["knobs"] = %*[{"id": "volume", "name": "Volume", "cc": d.free_cc(ch)}]
  of "keys":
    g["lists"] = %*[pc_list("sound", "Sound", [("piano", "Piano"), ("pad", "Pad"), ("strings", "Strings")])]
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
  else:
    let dv = known_device(tpl)
    if dv < 0: return
    title = known_devices[dv].name
    g.fill_known(dv)
    if known_devices[dv].channel > 0: g["channel"] = %known_devices[dv].channel
    g["device"] = %known_devices[dv].id     # (where it came from: Change…, Update, its notes)
    g["device_hash"] = %known_map_hash(dv)   # (the list's map of it as it was: Update)
  let name = g{"name"}.get_str
  if name == "Gear" or (name.starts_with("Gear ") and name[5 .. ^1].all_it(it in Digits)):
    var names: seq[string]
    for oid, o in d["gear"].pairs:
      if oid != id: names.add o{"name"}.get_str
    g["name"] = %unique_name(names, title)

proc pedal_part_id(d: JsonNode, name: string): string =
  ## An id for one of the Pedal's own parts: none of its parts', built-in ones' included.
  result = d.gear(PEDAL_ID).unique_part_id(slug(name))
  if result in BUILTIN_PARTS: result = d.gear(PEDAL_ID).unique_part_id(result & "_2")

proc add_capability*(d: JsonNode, id: string, w: Want): string =
  ## Another part of a kind on gear; its id. On the Pedal: one of its own,
  ## only remembered (yes or no, one of a list, a number); it has no actions.
  let g = d.stored_gear(id)
  if g == nil: return
  let ch = g{"channel"}.get_int(1)
  let mem = id == PEDAL_ID
  let kind = kind_of(w)
  if kind == "" or (mem and w in {W_ACTION, W_PAD, W_DIAL, W_FADER}): return
  let n = g.parts(kind).len + 1
  var p: JsonNode
  case w
  of W_ONOFF:
    if mem:
      let name = "Flag" & (if n > 1: " " & $n else: "")
      p = %*{"id": d.pedal_part_id(name), "name": name}
    else:
      p = %*{"id": g.unique_part_id(if n == 1: DEFAULT_TOGGLE else: "toggle_" & $n)}
      if n > 1: p["name"] = %("Toggle " & $n)
      p["cc"] = %d.free_cc(ch)
  of W_OPTIONS:
    if mem:
      let name = "Choice" & (if n > 1: " " & $n else: "")
      p = %*{"id": d.pedal_part_id(name), "name": name, "options": [{"id": "one", "name": "One"}, {"id": "two", "name": "Two"}]}
    else:
      p = %*{"id": g.unique_part_id(if n == 1: DEFAULT_LIST else: "list_" & $n)}
      if n > 1: p["name"] = %("List " & $n)
      # gear that follows can't tell two program-change lists apart: another picks by a CC
      if g{"follows"}.get_bool(false) and g.lists.any_it(it{"send"}.get_str("") == "pc"):
        p["send"] = %*{"cc": d.free_cc(ch)}
      else: p["send"] = %"pc"
      p["options"] = %*[{"id": "a", "name": "A", "value": 0}, {"id": "b", "name": "B", "value": 1}]
  of W_KNOB:
    let name = if mem: "Number" & (if n > 1: " " & $n else: "") else: "Knob " & $n
    p = %*{"id": (if mem: d.pedal_part_id(name) else: g.new_part_id(name)), "name": name}
    if mem: (p["min"] = %0; p["max"] = %127)
    else: p["cc"] = %d.free_cc(ch)
  of W_ACTION:
    let name = "Action " & $n
    p = d.cc_action(ch, name, false, [])
    p["id"] = %g.new_part_id(name)
  of W_DIAL, W_FADER:
    let name = (if w == W_DIAL: "Knob " else: "Fader ") & $n
    p = %*{"id": g.new_part_id(name), "name": name, "cc": d.free_cc(ch)}
  of W_PAD:
    # the next note on from the last pad's (36, A1, for the first: PADS.md)
    let ps = g.pads
    let note = if ps.len > 0: min(ps[^1].pad_note + 1, 127) else: AKAI_FIRST_NOTE
    let name = "Pad " & $n
    p = %*{"id": g.new_part_id(name), "name": name, "note": note}
  else: discard
  g.arr(kind).add p
  p.part_id

proc remove_part*(d: JsonNode, gid, pid: string) =
  ## One of gear's parts goes (what used it is fixed by `prune`); the
  ## Pedal's built-in ones stay.
  if is_builtin_part(gid, pid) or d{"gear"}{gid} == nil: return
  let g = d.stored_gear(gid)
  let kind = g.part_kind(pid)
  if kind == "": return
  var keep = new_j_array()
  for p in g.parts(kind):
    if p.part_id != pid: keep.add p
  if keep.len == 0: g.drop kind else: g[kind] = keep
  if gid == PEDAL_ID: d.tidy_pedal
  # one left of its kind: it goes by the gear's name again
  elif keep.len == 1 and kind in [TOGGLES, LISTS]: keep[0].drop "name"

proc add_option*(list: JsonNode) =
  let n = list.options.len
  let name = "Option " & $(n + 1)
  var o = %*{"id": unique_item_id(list.options, name), "name": name}
  if list{"send"} != nil:                    # the next number on from the last option's
    o["value"] = %(if n > 0 and list.options[^1]{"value"} != nil: list.options[^1]["value"].get_int + 1 else: n)
  list.arr("options").add o

proc option_send*(list: JsonNode): string =
  ## "pc", "cc", or "" (each option sends its own, or nothing).
  let s = list{"send"}
  if s == nil: "" elif s.kind == JObject: "cc" else: "pc"

proc toggles_to_turn_on*(d: JsonNode, own: string): seq[(string, string)] =
  ## ("gear/part", name) of every toggle an option could turn on: gear that
  ## sends, the list's own first (a modeler's amp list turning on its amp blocks).
  result.add ("", "—")
  var ids = @[own]
  for gid, _ in d{"gear"}.get_fields:
    if gid != own: ids.add gid
  for gid in ids:
    let g = d.gear(gid)
    if g == nil or g.is_memory: continue
    for t in g.toggles: result.add (gid & "/" & t.part_id, d.ref_text(gid, t.part_id))

proc lead_turns(o: JsonNode): seq[JsonNode] =
  ## An option's When chosen steps up to the first that isn't a fixed turn
  ## on or off.
  for a in o{"do"}.get_elems:
    if a{"op"}.get_str != "turn" or a{"on"} == nil or a["on"].kind != JBool: break
    result.add a

proc one_at_a_time*(l: JsonNode): seq[string] =
  ## Each option's toggle that it turns on, one at a time ("gear/part", ""
  ## for none): the first toggle its When chosen steps open by turning on.
  for o in l.options:
    var pick = ""
    for a in o.lead_turns:
      if a["on"].get_bool:
        pick = a{"gear"}.get_str & "/" & a{"part"}.get_str
        break
    result.add pick

proc set_one_at_a_time*(d: JsonNode, gid, lid: string, n: int, pick: string) =
  ## Option `n` turns `pick` on ("gear/part", "": nothing), and every
  ## option's When chosen steps start by turning its own on and the others
  ## off; turn steps for toggles no option picks any more go.
  let l = d.gear(gid).list_part(lid)
  var picks = l.one_at_a_time
  let before = picks
  picks[n] = pick
  var now: seq[string]
  for p in picks:
    if p != "" and p notin now: now.add p
  for k, o in l.options:
    var rest = new_j_array()
    let lead = o.lead_turns.len
    for i, a in o{"do"}.get_elems:
      let t = a{"gear"}.get_str & "/" & a{"part"}.get_str
      if i < lead and (t in before or t in now): continue
      rest.add a
    var xs = new_j_array()
    if picks[k] != "":
      let s = picks[k].find('/')
      xs.add %*{"op": "turn", "gear": picks[k][0 ..< s], "part": picks[k][s + 1 .. ^1], "on": true}
    for t in now:
      if t == picks[k]: continue
      let s = t.find('/')
      xs.add %*{"op": "turn", "gear": t[0 ..< s], "part": t[s + 1 .. ^1], "on": false}
    for a in rest: xs.add a
    if xs.len == 0: o.drop "do" else: o["do"] = xs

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

proc knob_range*(g, k: JsonNode): (int, int) =
  ## The widest a knob's range can be: 0..127 with a CC, more for a number
  ## (no CC, or on the Pedal).
  if g.is_number(k): (MEMORY_LO, MEMORY_HI) else: (KNOB_LO, KNOB_HI)

proc set_knob_range*(g, k: JsonNode, lo, hi: int) =
  ## A knob's range (0..127 needs no writing down on gear); its start stays in it.
  let (a, b) = knob_range(g, k)
  let l = lo.clamp(a, b)
  let h = hi.clamp(l, b)
  if not g.is_number(k) and l == KNOB_LO and h == KNOB_HI:
    k.drop "min"
    k.drop "max"
  else:
    k["min"] = %l
    k["max"] = %h
  if k{"start"} != nil: k["start"] = %k["start"].get_int.clamp(l, h)

# --- controls ------------------------------------------------------------------------------

const FIRST_PAGE = """{"id": "main", "name": "Main"}"""

proc page_home(d: JsonNode, owner: string): JsonNode =
  ## Where an owner's pages are written: the pedal's the rig's `pages`, a controller's
  ## its gear's (CONTROLLERS.md, "Pages": each its own).
  if owner == PEDAL_ID: d else: d{"gear"}{owner}

proc pages*(d: JsonNode, owner = PEDAL_ID): seq[JsonNode] =
  ## The pedal's pages, or a controller's (`owner`). Without any it has one, "Main"
  ## (not written down until it's renamed or a second is added).
  result = d.page_home(owner){"pages"}.get_elems
  if result.len == 0: result = @[parse_json(FIRST_PAGE)]

proc ensure_pages*(d: JsonNode, owner = PEDAL_ID): JsonNode =
  ## The pages, written down.
  let h = d.page_home(owner)
  if h{"pages"}.get_elems.len == 0: h["pages"] = %*[parse_json(FIRST_PAGE)]
  h["pages"]

proc paged*(d: JsonNode, owner = PEDAL_ID): bool = d.pages(owner).len >= 2

proc page_ids*(d: JsonNode, owner = PEDAL_ID): seq[string] =
  for p in d.pages(owner): result.add p{"id"}.get_str

proc page_index*(d: JsonNode, id: string, owner = PEDAL_ID): int = d.page_ids(owner).find(id)

proc slot_of*(c: JsonNode): Slot =
  let k = c{"kind"}.get_str
  if k == "pad" or c.is_dial_control: return Slot(kind: k, pad: c{"gear"}.get_str & "/" & c{"part"}.get_str)
  Slot(kind: k, index: (if k == "encoder": 0 else: c{"index"}.get_int(0)))

proc owner_of*(s: Slot): string =
  ## Whose pages a control's place is on: a controller's pad, knob, fader or encoder its
  ## controller's, the rest the pedal's.
  if s.pad != "": s.pad[0 ..< s.pad.find('/')] else: PEDAL_ID

proc owner_of*(c: JsonNode): string = c.slot_of.owner_of

proc pad_slot*(gid, pid: string): Slot = Slot(kind: "pad", pad: gid & "/" & pid)

proc switch_like*(c: JsonNode): bool = c{"kind"}.get_str in ["switch", "pad"]
  ## A footswitch, or a pad the pedal plays: pressed, let go, held, lit.

proc plays_pads*(d: JsonNode, gid: string): bool =
  ## Gear with pads the pedal plays (a `pad` control on one).
  for c in d{"controls"}.get_elems:
    if c{"kind"}.get_str == "pad" and c{"gear"}.get_str == gid: return true

proc is_controller*(g: JsonNode): bool =
  ## Gear that's a controller beside the pedal (CONTROLLERS.md): knobs,
  ## faders or pads of its own.
  g != nil and (g.dials.len > 0 or g.faders.len > 0 or g.pads.len > 0 or g.encoders.len > 0)

proc dialect*(g: JsonNode): string =
  ## Which controller's messages it takes ("akai" unless it says: DIALECTS).
  g{"controller"}.get_str("akai")

proc encoding*(g: JsonNode): string =
  ## How its knobs send a turn ("absolute" unless it says: ENCODINGS).
  g{"encoding"}.get_str("absolute")

proc dial_ok*(d: JsonNode, gid, pid: string): bool =
  ## A knob a controller's knob or fader can move: the gear's own, with a CC.
  let g = d.gear(gid)
  if g == nil or gid == PEDAL_ID or g.is_memory: return false
  let k = g.knob(pid)
  k != nil and not k.is_builtin and not g.is_number(k) and k{"cc"} != nil

proc dial_slot*(d: JsonNode, gid, pid: string): Slot =
  ## A controller's knob, fader or encoder as a control's place ("gear/part").
  let kind = case d.gear(gid).part_kind(pid)
    of FADERS: "fader"
    of ENCODERS: "encoder"
    else: "dial"
  Slot(kind: kind, pad: gid & "/" & pid)

proc turns_slot*(s: Slot): bool = s.pad != "" and (s.kind.is_dial_kind or s.kind == "encoder")
  ## A controller's knob, fader or encoder.

proc dial_control*(d: JsonNode, gid, pid: string, page = ""): JsonNode =
  ## The control that's a controller's knob, fader or encoder on `page` (nil: it does
  ## nothing there).
  for c in d{"controls"}.get_elems:
    if c.is_dial_control and c{"gear"}.get_str == gid and c{"part"}.get_str == pid and
       (not d.paged(gid) or c{"page"} == nil or c["page"].get_str == page): return c

proc dial_knobs*(d: JsonNode, gid, pid: string, page = ""): seq[(string, string)] =
  ## The gear knobs a controller's knob, fader or encoder turns (its `on.change` knob
  ## steps, as an expression pedal's) on `page`: the first leads.
  for a in d.dial_control(gid, pid, page){"on"}{"change"}.get_elems:
    if a{"op"}.get_str == "knob": result.add (a{"gear"}.get_str, a{"part"}.get_str)

proc dial_knob*(d: JsonNode, gid, pid: string, page = ""): (string, string) =
  ## The first gear knob it turns (("", "") none).
  let ks = d.dial_knobs(gid, pid, page)
  if ks.len > 0: ks[0] else: ("", "")

proc dials_moving*(d: JsonNode, gid: string): seq[(string, string)] =
  ## The controllers' knobs, faders and encoders ("gear/part" as a dial's place) turning gear `gid`'s knobs.
  for c in d{"controls"}.get_elems:
    if not c.is_dial_control: continue
    for a in c{"on"}{"change"}.get_elems:
      if a{"gear"}.get_str == gid:
        result.add ("dial", c{"gear"}.get_str & "/" & c{"part"}.get_str)
        break

proc control*(d: JsonNode, s: Slot, page = ""): JsonNode =
  ## The control in a slot as it is on `page`, its owner's (with one page: the only one).
  ## nil when there's none.
  let paged = d.paged(s.owner_of)
  for c in d{"controls"}.get_elems:
    if c.slot_of != s: continue
    if not paged or c{"page"} == nil or c["page"].get_str == page: return c

proc shared*(d: JsonNode, s: Slot): bool =
  ## The same on every page (with several pages).
  if not d.paged(s.owner_of): return false
  for c in d{"controls"}.get_elems:
    if c.slot_of == s and c{"page"} == nil: return true

proc has_control*(d: JsonNode, s: Slot): bool =
  ## A control in a slot on some page (a controller's pad the pedal plays on every page,
  ## dark where it has none).
  for c in d{"controls"}.get_elems:
    if c.slot_of == s: return true

proc own_on_pages*(d: JsonNode, s: Slot): bool =
  ## Its own on each page (with several pages): a footswitch always (`shared` says
  ## otherwise); a controller's pad, knob, fader or encoder once it's made so (`set_shared`).
  if not d.paged(s.owner_of): return false
  if s.kind == "switch": return not d.shared(s)
  for c in d{"controls"}.get_elems:
    if c.slot_of == s and c{"page"} != nil: return true

proc ensure_control*(d: JsonNode, s: Slot, page = ""): JsonNode =
  ## The control in a slot on a page, made if it isn't there: a footswitch on its page; a
  ## controller's pad, knob, fader or encoder on every page, unless it's its own on each.
  result = d.control(s, page)
  if result != nil: return
  result = %*{"kind": s.kind}
  if s.pad != "":
    let k = s.pad.find('/')
    result["gear"] = %s.pad[0 ..< k]
    result["part"] = %s.pad[k + 1 .. ^1]
  elif s.kind != "encoder": result["index"] = %s.index
  if d.paged(s.owner_of) and (s.kind == "switch" or d.own_on_pages(s)): result["page"] = %page
  d.arr("controls").add result

proc turn_step*(gid, kid: string): JsonNode =
  ## A step turning a knob to where a pedal or a controller's knob is.
  %*{"op": "knob", "gear": gid, "part": kid, "value": {"input": "position"}}

proc add_dial_knob*(d: JsonNode, gid, pid, kgid, kpid: string, page = "") =
  ## A controller's knob, fader or encoder turning one more gear knob (on `page`).
  let c = d.ensure_control(d.dial_slot(gid, pid), page)
  c.drop "same_as"
  c.obj("on").arr("change").add turn_step(kgid, kpid)

proc set_dial_knob*(d: JsonNode, gid, pid: string, n: int, kgid, kpid: string, page = "") =
  ## The `n`th knob it turns another (kgid "": that one no more; none left, no control).
  let c = d.dial_control(gid, pid, page)
  if c == nil or n >= c{"on"}{"change"}.get_elems.len: return
  if kgid != "":
    c["on"]["change"].elems[n] = turn_step(kgid, kpid)
    return
  c["on"]["change"].elems.delete n
  if c["on"]["change"].len == 0:
    c.drop "range"
    var keep = new_j_array()
    for x in d["controls"]:
      if x != c: keep.add x
    d["controls"] = keep

# --- mirroring another control (CONTROLLERS.md, "Mirroring") ---------------------------

proc same_slot*(t: JsonNode): Slot =
  ## The place a `same_as` names.
  if t{"gear"} != nil: return Slot(kind: t{"kind"}.get_str, pad: t{"gear"}.get_str & "/" & t{"part"}.get_str)
  case t{"kind"}.get_str
  of "encoder": Slot(kind: "encoder", index: 0)
  else: Slot(kind: t{"kind"}.get_str, index: t{"index"}.get_int(0))

proc same_json*(s: Slot): JsonNode =
  ## A place as a `same_as` names it.
  if s.pad != "":
    let k = s.pad.find('/')
    return %*{"kind": s.kind, "gear": s.pad[0 ..< k], "part": s.pad[k + 1 .. ^1]}
  case s.kind
  of "encoder": %*{"kind": "encoder"}
  else: %*{"kind": s.kind, "index": s.index}

proc same_of*(d: JsonNode, s: Slot, page = ""): Slot =
  ## What the control in a place is the same as (kind "": nothing).
  let t = d.control(s, page).same_as
  if t != nil: t.same_slot else: Slot()

proc followers*(d: JsonNode, s: Slot): seq[JsonNode] =
  ## The controls that are the same as the one in a place.
  for c in d{"controls"}.get_elems:
    let t = c.same_as
    if t != nil and t.same_slot == s: result.add c

proc jack_is_switch*(d: JsonNode, j: int): bool =
  ## Expression jack j set up as a switch (pressed, let go), not a pedal that's rocked.
  for x in d{"controls"}.get_elems:
    if x{"kind"}.get_str == "expression" and x{"index"}.get_int(0) == j:
      if x{"on"}{"change"} != nil: return false
      if x{"on"}{"press"} != nil or x{"on"}{"release"} != nil or x.has_states: result = true

proc kind_word(s: Slot): string =
  ## "a footswitch", "a knob", "the pedal's encoder".
  case s.kind
  of "switch": "a footswitch"
  of "expression": "a jack"
  of "encoder": (if s.pad == "": "the pedal's encoder" else: "an encoder")
  of "dial": "a knob"
  else: "a " & s.kind

proc pressed_slot*(d: JsonNode, t: Slot): bool =
  ## The control in `t` is pressed (a footswitch, a pad, a jack set up as a switch), not turned.
  t.kind in ["switch", "pad"] or (t.kind == "expression" and d.jack_is_switch(t.index))

proc same_refusal*(d: JsonNode, me, t: Slot): string =
  ## Why the control in `me` can't mirror the one in `t` ("": it can): another of its
  ## shape (pressed: a footswitch, a pad, a jack set up as a switch; turned: a jack
  ## that's rocked, a controller's knob, fader or encoder; the pedal's encoder, only by
  ## a controller's), one level only: as the compiler's (`v1.same_target`).
  if t == me: return "it's itself"
  if t.kind == "encoder" and t.pad == "":
    if not (me.kind == "encoder" and me.pad != ""):
      return "only a controller's encoder mirrors the pedal's (its push and hold open the menus)"
  else:
    let pressed = d.pressed_slot(t)
    let mine = me.kind_word
    if pressed and me.kind notin ["pad", "switch", "expression"]: return "it's pressed, and " & mine & " is turned"
    if not pressed and me.kind in ["pad", "switch"]:
      return "it's turned, and " & mine & " is pressed" & (if t.kind == "expression": " (set the jack up as a switch to mirror it)" else: "")
    if t.pad != "" and not d.has_control(t):
      return (if t.kind == "pad": "the rig doesn't play that pad yet: give it steps first"
              else: "it turns nothing yet: give it a knob first")
  for c in d{"controls"}.get_elems:
    if c.slot_of == t and c.same_as != nil:
      return "that itself mirrors " & same_text(c.same_as) & " (one level only)"
  if d.followers(me).len > 0: return "others mirror it (one level only)"

proc set_shared*(d: JsonNode, s: Slot, page: string, on: bool)
proc set_same*(d: JsonNode, me: Slot, t: Slot, page = "", t_page = "") =
  ## The control in `me` (on `page`) the same as the one in `t` (kind "": its own again,
  ## with nothing of its own yet). What it did of its own goes: it does what that does.
  ## One its own on each page, it's that one on `t_page` (of `t`'s owner's pages: what
  ## was showing), whatever page shows; "": whichever is on the page `t`'s owner is on
  ## (CONTROLLERS.md, "Mirroring").
  if t.kind == "":
    let c = d.control(me, page)
    if c == nil: return
    c.drop "same_as"
    if me.turns_slot:                                 # (a knob turning nothing: no control)
      var keep = new_j_array()
      for x in d["controls"]:
        if x != c: keep.add x
      d["controls"] = keep
    return
  let c = d.ensure_control(me, page)
  for k in ["on", "states", "light", "blink", "start", "edit_knobs", "edit_arrows", "range",
            "knob", "relative", "turn"]:
    c.drop k
  c["same_as"] = same_json(t)
  if t_page != "" and d.own_on_pages(t) and t_page in d.page_ids(t.owner_of): c["same_as"]["page"] = %t_page

proc same_page*(d: JsonNode, s: Slot, page = ""): string =
  ## The page of the control it mirrors it's the same as ("": whatever page that's on,
  ## or it's the same on every page).
  d.control(s, page).same_as{"page"}.get_str

proc set_same_page*(d: JsonNode, s: Slot, page, t_page: string) =
  ## ...that page's, or ("") whatever page it's on.
  let t = d.control(s, page).same_as
  if t == nil: return
  if t_page == "": t.drop "page" else: t["page"] = %t_page

proc all_controls*(d: JsonNode): seq[JsonNode] =
  ## Every control, on every page, and those kept under a shared switch.
  result = d{"controls"}.get_elems
  for c in d{"editor"}{"kept"}.get_elems: result.add c

proc kept_controls*(d: JsonNode): seq[JsonNode] =
  ## The pages' own switches put aside while their slot is the same on every
  ## page (`set_shared`): not on the pedal, and left as they are until they
  ## come back.
  d{"editor"}{"kept"}.get_elems

proc kept_states_ids*(d: JsonNode): seq[string] =
  ## The Pedal's lists that kept switches' states are (back when they are).
  for c in d.kept_controls:
    if c.has_states: result.add states_list_id(c)

proc tidy_kept(d: JsonNode) =
  ## No kept switches: not written down.
  if d{"editor"}{"kept"} != nil and d["editor"]["kept"].len == 0: d["editor"].drop "kept"
  if d{"editor"} != nil and d["editor"].len == 0: d.drop "editor"

proc prune*(d: JsonNode)

proc clear_control*(d: JsonNode, c: JsonNode) =
  ## A switch back to doing nothing (on its page; one the same on every page:
  ## on every page, the pages' own kept under it going too). What named its
  ## states has them to pick again.
  if c == nil: return
  var keep = new_j_array()
  for x in d{"controls"}.get_elems:
    if x != c: keep.add x
  d["controls"] = keep
  if d.paged(c.owner_of) and c{"page"} == nil and d{"editor"}{"kept"} != nil:
    var still = new_j_array()
    for x in d["editor"]["kept"]:
      if x.slot_of != c.slot_of: still.add x
    d["editor"]["kept"] = still
    d.tidy_kept
  d.prune


proc control_colors(c: JsonNode): seq[int] =
  ## The palette numbers a control's light, its states and the knobs it
  ## edits use (not its steps': `step_colors`).
  light_numbers(c{"light"}, result)
  for x in c{"states"}.get_elems:
    if x{"color"} != nil and x["color"].kind == JInt: result.add x["color"].get_int
  for e in c{"edit_knobs"}.get_elems:
    if e{"color"} != nil and e["color"].kind == JInt: result.add e["color"].get_int

# --- timers: the document's, each with steps of its own ------------------------------------------

proc timers*(d: JsonNode): seq[JsonNode] = d{"timers"}.get_elems

proc add_timer*(d: JsonNode, name = ""): string =
  var names: seq[string]
  for t in d.timers: names.add t{"name"}.get_str
  let n = if name != "": name else: unique_name(names, "Timer")
  result = d.fresh_id(n)
  d.arr("timers").add %*{"id": result, "name": n, "ms": 1000, "do": []}

# --- the rig's hold time ---------------------------------------------------------------------------

proc hold_ms*(d: JsonNode): int = d{"hold_ms"}.get_int(DEFAULT_HOLD_MS)
proc set_hold_ms*(d: JsonNode, ms: int) =
  if ms == DEFAULT_HOLD_MS: d.drop "hold_ms" else: d["hold_ms"] = %ms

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
# A step acts on a gear's part (`gear`, `part`): toggle, on and off on a
# toggle; pick, next and prev on a list (the Pedal's page too); set on a
# knob (the Pedal's brightness and numbers too); trigger an action.

proc step_kind*(a: JsonNode): string =
  ## The editor's kind for an action ("" for one it doesn't show as a step).
  case a{"op"}.get_str
  of "toggle": "toggle"
  of "turn":
    if a{"on"} != nil and a["on"].kind == JBool: (if a["on"].get_bool: "on" else: "off") else: ""
  of "pick", "next", "prev", "apply", "clear", "store", "trigger", "press", "light", "clear_lights", "start", "stop":
    a["op"].get_str
  of "knob": "set"
  of "send": (if a.is_send_midi: "send" else: "")
  of "if": "if"
  else: ""

proc subject*(a: JsonNode): (string, string) =
  ## The gear and part a step acts on, or ("", "").
  if a == nil or a{"gear"} == nil or a["gear"].kind != JString: return ("", "")
  (a["gear"].get_str, a{"part"}.get_str)

proc want*(kind: string): Want =
  case kind
  of "toggle", "on", "off": W_ONOFF
  of "pick", "next", "prev": W_OPTIONS
  of "trigger": W_ACTION
  of "press": W_PAD
  of "set": W_KNOB
  of "apply", "clear", "store": W_GROUP
  else: W_NONE

proc on_part(op: string, g, p: string): JsonNode =
  ## A step on a part: its op, gear and part, in that order.
  %*{"op": op, "gear": g, "part": p}

proc new_step*(kind: string, prev: JsonNode = nil): JsonNode =
  ## A step of a kind, keeping the gear and part (or group) of `prev` when it still fits.
  result = case kind
    of "on": %*{"op": "turn", "on": true}
    of "off": %*{"op": "turn", "on": false}
    of "set": %*{"op": "knob", "value": 64}
    of "if": %*{"op": "if", "cond": {"on": "", "part": ""}, "then": []}
    of "light": %*{"op": "light", "switch": 1, "color": DEFAULT_LIT}
    of "clear_lights": %*{"op": "clear_lights"}
    of "start", "stop": %*{"op": kind, "timer": ""}
    of "send": %*{"op": "send", "midi": [{"cc": 20, "value": 127}]}
    else: %*{"op": kind}
  if prev != nil and want(kind) == want(prev.step_kind) and want(kind) notin {W_NONE, W_GROUP, W_ACTION}:
    let (g, p) = prev.subject
    if g != "" and not (step_use(kind) == PU_SET and is_read_only_part(g, p)):
      block:
        var x = on_part(result["op"].get_str, g, p)
        for k, v in result.pairs:
          if k != "op": x[k] = v
        result = x
  if prev != nil and kind in ["apply", "clear", "store"] and prev{"group"} != nil: result["group"] = prev["group"]
  if prev != nil and kind in ["start", "stop"] and prev{"timer"} != nil: result["timer"] = prev["timer"]

proc own_channel*(d: JsonNode, root: string): int =
  ## The channel a Send MIDI step goes on when it says none: in a gear's
  ## part's own steps (an option's When chosen, a toggle's When it turns on
  ## or off), the gear's; 0 elsewhere (the step says which).
  let colon = root.find(':')
  if colon < 0 or root[0 ..< colon] notin ["do", "do_on", "do_off", "pad"]: return 0
  let gid = root[colon + 1 .. ^1].split('/')[0]
  if gid == PEDAL_ID: 0 else: d{"gear"}{gid}{"channel"}.get_int(0)

proc default_channel*(d: JsonNode): int =
  ## The channel a new Send MIDI step outside a gear's own steps starts on:
  ## the rig's first gear's, else 1.
  for id in d.own_gear_ids: return d.gear(id){"channel"}.get_int(1)
  1

proc new_send*(d: JsonNode, own: int): JsonNode =
  ## A new Send MIDI step: a CC nothing on its channel sends yet, at 127; on
  ## its gear's channel in a part's own steps (`own`), else on a channel of its own.
  let ch = if own > 0: own else: d.default_channel
  result = %*{"op": "send", "midi": [{"cc": d.free_cc(ch), "value": 127}]}
  if own == 0: result["channel"] = %ch

proc replace_with(a, b: JsonNode) =
  ## `a` becomes `b` (in place, so the list holding it sees it).
  var keys: seq[string]
  for k, _ in a.pairs: keys.add k
  for k in keys: a.delete k
  for k, v in b.pairs: a[k] = v

proc first_option(d: JsonNode, g, p: string): string =
  let l = d.gear(g).list_part(p)
  if l != nil and l.options.len > 0: l.options[0]{"id"}.get_str else: ""

proc set_step_part*(d: JsonNode, a: JsonNode, pid: string) =
  ## Point a step at another of its gear's parts (a pick: the list's first
  ## option).
  a["part"] = %pid
  if a.step_kind == "pick": a["option"] = %d.first_option(a{"gear"}.get_str, pid)

proc set_step_target*(d: JsonNode, a: JsonNode, id: string) =
  ## Point a step at gear (its first part of the kind it needs, one it can
  ## set; a pick: the list's first option), or a group (added to a cycle's list).
  let kind = a.step_kind
  case kind
  of "apply", "clear", "store": a["group"] = %id
  else:
    let p = d.gear(id).first_use(kind_of(want(kind)), step_use(kind))
    var x = on_part(a{"op"}.get_str, id, p)
    for k, v in a.pairs:
      if k notin ["op", "gear", "part"]: x[k] = v
    a.replace_with x
    case kind
    of "pick": a["option"] = %d.first_option(id, p)
    of "set":
      if a{"value"} == nil: a["value"] = %64
    else: discard

# --- values a step sets from: a number, another value, what came in, scaled ----------------------
#   3 | {"knob": g, "part": k} (a knob's, or the Pedal's: its brightness, battery, numbers)
#   | {"input": "number" | "value" | "channel"}
#   | {"add": [itself, n]} (step by n) | {"scale": [one of those, lo, hi]} (0..127 over lo..hi)

const SOURCE_KINDS* = [("number", "A number"), ("step", "Step by"), ("knob", "A knob or number's value"),
                      ("note", "The note (or CC) heard"),
                      ("velocity", "The velocity (or value) heard"), ("channel", "The channel heard")]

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

proc is_read*(r: JsonNode, key: string): bool =
  ## {key: gear, "part": p}: a part's value (key "on", "option" or "knob").
  r != nil and r.kind == JObject and r.len == 2 and r{key} != nil and r[key].kind == JString and
    r{"part"} != nil and r["part"].kind == JString

proc source_kind*(v: JsonNode): string =
  ## The editor's kind for a value ("" for one it doesn't show).
  let b = v.source_base
  if b == nil: return ""
  case b.kind
  of JInt: "number"
  of JObject:
    if b.is_read("knob"): "knob"
    elif b{"input"} != nil:
      case b["input"].get_str
      of "number": "note"
      of "value": "velocity"
      of "channel": "channel"
      else: ""
    elif b{"add"} != nil and b["add"].len == 2 and b["add"][1].kind == JInt: "step"
    elif b.is_read("on"): "gear_on"
    elif b.is_read("option"): "option"
    else: ""
  else: ""

proc with_scale*(base: JsonNode, on: bool, lo, hi: int): JsonNode =
  if on: %*{"scale": [base, lo, hi]} else: base

proc new_source*(kind: string, self_read: JsonNode, d: JsonNode): JsonNode =
  ## A value of a kind (`self_read`: what "step by" adds to).
  case kind
  of "step": %*{"add": [self_read, 1]}
  of "knob":
    for id in d.own_gear_ids & @[PEDAL_ID]:         # the rig's gear first
      let g = d.gear(id)
      if g.knobs.len > 0: return %*{"knob": id, "part": g.knobs[0].part_id}
    %*{"knob": "", "part": ""}
  of "note": %*{"input": "number"}
  of "velocity": %*{"input": "value"}
  of "channel": %*{"input": "channel"}
  else: %64

proc read_part(d: JsonNode, r: JsonNode, key: string): JsonNode =
  ## The part a read reads (nil if it's gone).
  let kind = case key
    of "on": TOGGLES
    of "option": LISTS
    of "pad": PADS
    else: KNOBS
  d.gear(r{key}.get_str).find_in(kind, r{"part"}.get_str)

proc source_missing*(d: JsonNode, v: JsonNode): string =
  let b = v.source_base
  case v.source_kind
  of "knob": (if d.read_part(b, "knob") == nil: "has no knob or number picked to read" else: "")
  of "gear_on": (if d.read_part(b, "on") == nil: "reads gear that's gone" else: "")
  of "option": (if d.read_part(b, "option") == nil: "reads gear that's gone" else: "")
  else: ""

proc source_text*(d: JsonNode, v: JsonNode): string =
  let b = v.source_base
  result = case v.source_kind
    of "number": $b.get_int
    of "step": (if b["add"][1].get_int >= 0: "+" else: "") & $b["add"][1].get_int
    of "knob": d.ref_text(b["knob"].get_str, b["part"].get_str)
    of "note": "the note heard"
    of "velocity": "the velocity heard"
    of "channel": "the channel heard"
    of "gear_on": "whether " & d.ref_text(b["on"].get_str, b["part"].get_str) & " is on"
    of "option":
      if is_builtin_part(b["option"].get_str, b["part"].get_str): "the page"
      else: d.ref_text(b["option"].get_str, b["part"].get_str) & "'s option"
    else: "a value"
  let (sc, lo, hi) = v.scaled_of
  if sc: result &= " scaled to " & $lo & "–" & $hi

# --- conditions -----------------------------------------------------------------------------
# An If step checks one condition; a light can be lit while one holds:
#   {"on": g, "part": p}, {"not": {"on": g, "part": p}}, {"eq": [{"option": g, "part": p}, o]},
#   {"ge": [{"knob": g, "part": k}, n]}, {"not": {"ge": [{"knob": g, "part": k}, n]}} (below)
#   (gear's parts and the Pedal's alike: its page, power, battery, brightness), {"group": id},
#   {"held": true | ms} (a switch's own steps), a pad lit, {"ne": [{"pad": g, "part": p}, 0]},
#   or its color number, {"eq": [{"pad": g, "part": p}, n]} (0: dark; PAD_COLOR_NAMES by name).
# The editor offers the first five as one, "Something is…": a part (any kind
# with a value), then what it is.

proc read_subject(r: JsonNode): (string, string) =
  ## The gear and part a read reads.
  for k in ["on", "option", "knob", "pad"]:
    if r.is_read(k): return (r[k].get_str, r["part"].get_str)
  ("", "")

proc is_pad_cmp(x: JsonNode): bool =
  ## [{"pad": g, "part": p}, n]
  x != nil and x.kind == JArray and x.len == 2 and x[0].is_read("pad") and x[1].kind == JInt

proc is_ge(g: JsonNode): bool =
  g != nil and g.kind == JArray and g.len == 2 and g[1].kind == JInt and g[0].is_read("knob")

proc cond_kind*(x: JsonNode): string =
  ## The editor's kind for a condition ("" for one it doesn't show): one of
  ## `IS_KINDS`, "group" or "held".
  if x == nil or x.kind != JObject: return ""
  if x.is_read("on"): return "on"
  if x.len != 1: return ""
  if x{"not"}.is_read("on"): return "off"
  if x{"not"} != nil and x["not"].kind == JObject and x["not"].len == 1 and x["not"]{"ge"}.is_ge: return "below"
  if x{"group"} != nil and x["group"].kind == JString: return "group"
  if x{"held"} != nil and x["held"].kind in {JBool, JInt}: return "held"
  let e = x{"eq"}
  if e != nil and e.kind == JArray and e.len == 2 and e[1].kind == JString and e[0].is_read("option"): return "option"
  if x{"ge"}.is_ge: return "at_least"
  if x{"ne"}.is_pad_cmp and x["ne"][1].get_int == 0: return "pad_lit"
  if x{"eq"}.is_pad_cmp: return "pad_eq"
  ""

proc cond_choice*(kind: string): string =
  ## Which of `COND_KINDS` a condition is ("is" for any part's value).
  if kind in IS_KINDS: "is" else: kind

proc cond_read(x: JsonNode): JsonNode =
  ## What a condition reads ({"on" | "option" | "knob": g, "part": p}).
  case x.cond_kind
  of "on": x
  of "off": x["not"]
  of "option": x["eq"][0]
  of "at_least": x["ge"][0]
  of "below": x["not"]["ge"][0]
  of "pad_lit": x["ne"][0]
  of "pad_eq": x["eq"][0]
  else: nil

proc cond_number*(x: JsonNode): int =
  ## The number a knob's condition compares with.
  case x.cond_kind
  of "at_least": x["ge"][1].get_int
  of "below": x["not"]["ge"][1].get_int
  of "pad_eq": x["eq"][1].get_int
  else: 0

proc cond_subject*(x: JsonNode): (string, string) = x.cond_read.read_subject
  ## The gear and part a condition checks.

proc cond_gear*(x: JsonNode): string = x.cond_subject[0]

proc cond_target*(x: JsonNode): string =
  ## Its gear or group.
  case x.cond_kind
  of "group": x["group"].get_str
  else: x.cond_subject[0]

proc cond_want*(kind: string): Want =
  case kind
  of "on", "off": W_ONOFF
  of "option": W_OPTIONS
  of "at_least", "below": W_KNOB
  of "pad_lit", "pad_eq": W_PAD
  of "is": W_STATE
  else: W_NONE

proc kind_cond(kind: string): string =
  ## The condition a part of a kind starts with: on, its option, at least.
  case kind
  of LISTS: "option"
  of KNOBS: "at_least"
  of PADS: "pad_lit"
  else: "on"

proc read_of(g, p: string, kind: string): JsonNode =
  case kind
  of "option": %*{"option": g, "part": p}
  of "at_least", "below": %*{"knob": g, "part": p}
  of "pad_lit", "pad_eq": %*{"pad": g, "part": p}
  else: %*{"on": g, "part": p}

proc cond_of(kind: string, g, p: string, value: JsonNode): JsonNode =
  ## A condition of a kind on a part, comparing with `value` (an option's
  ## id, a number) where it compares.
  case kind
  of "off": %*{"not": read_of(g, p, "on")}
  of "option": %*{"eq": [read_of(g, p, "option"), value]}
  of "at_least": %*{"ge": [read_of(g, p, "at_least"), value]}
  of "below": %*{"not": {"ge": [read_of(g, p, "below"), value]}}
  of "pad_lit": %*{"ne": [read_of(g, p, kind), 0]}
  of "pad_eq": %*{"eq": [read_of(g, p, kind), value]}
  else: read_of(g, p, "on")

proc new_cond*(kind: string, prev: JsonNode = nil): JsonNode =
  ## A condition of a kind ("is": a part's value), keeping the gear and part
  ## of `prev` when it reads them too.
  var (g, p) = if prev != nil: prev.cond_subject else: ("", "")
  let pk = if prev != nil: prev.cond_kind else: ""
  case kind
  of "group": %*{"group": ""}
  of "held": %*{"held": true}
  of "is": (if pk in IS_KINDS: prev.copy else: read_of("", "", "on"))
  else:
    if prev == nil or cond_want(kind) != cond_want(pk): (g, p) = ("", "")
    case kind
    of "option": cond_of(kind, g, p, %"")
    of "at_least", "below": cond_of(kind, g, p, (if pk in ["at_least", "below"]: %prev.cond_number else: %64))
    of "pad_eq": cond_of(kind, g, p, %(if pk == "pad_eq": prev.cond_number else: PAD_COLOR_NAMES[0][2]))
    else: cond_of(kind, g, p, nil)

proc knob_middle(k: JsonNode): int =
  ## Where "at least" starts on a knob: the middle of its range (64 on 0..127).
  (k.knob_lo + k.knob_hi + 1) div 2

proc cond_on_part*(d: JsonNode, x: JsonNode, gid, pid: string): JsonNode =
  ## The condition checking this gear's part: what it compares kept where it
  ## still fits (on or off; at least or below, the number inside the knob's
  ## range), else where a part of its kind starts (on; its list's first
  ## option; at least the middle of the knob's range).
  let k = x.cond_kind
  let g = d.gear(gid)
  let kind = if g == nil: "" else: g.part_kind(pid)
  let want = if kind != "": kind_cond(kind) elif k in IS_KINDS: k else: "on"
  let same = cond_want(want) == cond_want(k)
  case want
  of "option":
    if same and x.cond_subject == (gid, pid): x.copy
    else: cond_of("option", gid, pid, %d.first_option(gid, pid))
  of "at_least":
    let kn = if g == nil: nil else: g.knob(pid)
    var n = if same: x.cond_number elif kn != nil: kn.knob_middle else: 64
    if kn != nil: n = n.clamp(kn.knob_lo, kn.knob_hi)
    cond_of(if same: k else: "at_least", gid, pid, %n)
  of "pad_lit":            # lit, or the color it was checking
    if same and k == "pad_eq": cond_of(k, gid, pid, %x.cond_number) else: cond_of("pad_lit", gid, pid, nil)
  else: cond_of(if same: k else: "on", gid, pid, nil)

proc state_kind_of(g: JsonNode, use = PU_READ): string =
  ## The first kind of part with a value a gear has (toggles, lists, knobs).
  for kind in STATE_KINDS:
    if g.use_parts(kind, use).len > 0: return kind

proc set_cond_target*(d: JsonNode, x: JsonNode, id: string): JsonNode =
  ## The condition checking other gear (its first part of the kind it
  ## checked, else its first with a value) or a group.
  case x.cond_kind
  of "group": %*{"group": id}
  else:
    let g = d.gear(id)
    let was = kind_of(cond_want(x.cond_kind))
    let kind = if was != "" and g.has_part(was): was else: g.state_kind_of
    d.cond_on_part(x, id, g.first_part(kind))

proc set_cond_part*(d: JsonNode, x: JsonNode, pid: string): JsonNode =
  ## The condition checking another of its gear's parts (any kind with a value).
  d.cond_on_part(x, x.cond_gear, pid)

proc set_cond_value*(x: JsonNode, how: string, value: JsonNode = nil): JsonNode =
  ## What it compares: "on" / "off" (a toggle), "option" (`value` the
  ## option's id), "at_least" / "below" (`value` the number; nil: the same).
  let (g, p) = x.cond_subject
  var v = value
  if v == nil and how in ["at_least", "below", "pad_eq"]: v = %x.cond_number
  cond_of(how, g, p, v)

const KIND_WORDS = {TOGGLES: "on/off", LISTS: "options", KNOBS: "knob", PADS: "pad"}.to_table

proc cond_parts*(d: JsonNode, gid: string): seq[(string, string)] =
  ## (id, words) of each part a condition can read, its kind in brackets:
  ## "Delay (on/off)", "Preset (options)", "Mix (knob)"; the Pedal's "(yes or
  ## no)", "(list)", "(number)".
  let g = d.gear(gid)
  if g == nil: return
  let mem = g.is_memory
  for kind in STATE_KINDS:
    for p in g.parts(kind):
      let words = if mem: (case kind
                            of TOGGLES: "yes or no"
                            of LISTS: "list"
                            else: "number")
                  else: KIND_WORDS[kind]
      let name = if mem: p.name_of(p.part_id) else: g.part_name(gid, p)
      result.add (p.part_id, name & " (" & words & ")")

proc cond_missing*(d: JsonNode, x: JsonNode): string =
  ## Why a condition can't be checked yet ("" when it can).
  let k = x.cond_kind
  case k
  of "": (if x == nil: "has nothing to check" else: "")
  of "group": (if d.group(x["group"].get_str) == nil: "has no group picked" else: "")
  of "held": ""
  else:
    let (gid, pid) = x.cond_subject
    let g = d.gear(gid)
    if g == nil: return "has no gear picked"
    case k
    of "option":
      let l = g.list_part(pid)
      if g.lists.len == 0: "checks gear that has no options"
      elif l == nil: (if is_builtin_part(gid, pid): "checks the page, and there's one page" else: "has no list picked")
      elif l.option(x["eq"][1].get_str) == nil: "has no option picked"
      else: ""
    of "at_least", "below": (if g.knob(pid) == nil: "has no knob picked" else: "")
    of "pad_lit", "pad_eq":
      if g.pads.len == 0: "checks gear that has no pads"
      elif g.pad_part(pid) == nil: "has no pad picked"
      elif x.cond_number notin 0 .. 127: "checks a color number outside 0–127"
      else: ""
    else:
      if g.toggles.len == 0: "checks gear that doesn't turn on and off"
      elif g.toggle_part(pid) == nil: "has nothing picked to turn on and off"
      else: ""

proc pad_color_words*(n: int): string =
  ## "dark", "Red" (a color the editor names), "color 72".
  if n == 0: return "dark"
  for (_, name, k) in PAD_COLOR_NAMES:
    if k == n: return name
  "color " & $n

proc held_text*(d: JsonNode, x: JsonNode): string =
  let h = x{"held"}
  if h.kind == JInt: secs_text(h.get_int) else: secs_text(d.hold_ms) & " (the rig's hold time)"

proc cond_text*(d: JsonNode, x: JsonNode): string =
  ## "Delay is on", "Loop mode is Orange", "Mix is below 40", "the rig matches Verse".
  let (gid, pid) = x.cond_subject
  let mem = d.gear(gid).is_memory
  let what = d.ref_text(gid, pid)
  let k = x.cond_kind
  if gid == PEDAL_ID:                         # the pedal's own values, as the pedal says them
    case pid
    of PEDAL_POWER:
      return (if k == "on": "the pedal is on power" elif k == "off": "the pedal is on its battery"
              else: "its condition holds")
    of PEDAL_HAS_BATTERY:
      return (if k == "on": "the pedal has a battery" elif k == "off": "the pedal has no battery"
              else: "its condition holds")
    of PEDAL_TUNER:
      return (if k == "on": "the tuner is up" elif k == "off": "the tuner is closed"
              else: "its condition holds")
    of PEDAL_PAGE:
      if k == "option":
        return "the pedal is on " & d.gear(gid).list_part(pid).option(x["eq"][1].get_str).name_of("?")
    of PEDAL_BATTERY, PEDAL_BRIGHTNESS:
      if k == "at_least": return what & " is at least " & $x.cond_number & "%"
      if k == "below": return what & " is below " & $x.cond_number & "%"
    else: discard
  case k
  of "on": what & (if mem: " is yes" else: " is on")
  of "off": what & (if mem: " is no" else: " is off")
  of "option":
    let o = d.gear(gid).list_part(pid).option(x["eq"][1].get_str).name_of("?")
    what & (if mem: " is " else: " is on ") & o
  of "at_least": what & " is at least " & $x.cond_number
  of "below": what & " is below " & $x.cond_number
  of "pad_lit": what & " is lit"
  of "pad_eq": what & " is " & pad_color_words(x.cond_number)
  of "group": "the rig matches " & d.group(x["group"].get_str).name_of("?")
  of "held": "it's been held at least " & d.held_text(x)
  else: "its condition holds"

proc fix_cond(d: JsonNode, x: JsonNode): JsonNode =
  ## The condition with whatever's gone left blank, or moved to what's there
  ## (for the editor to flag).
  let k = x.cond_kind
  case k
  of "on", "off", "option", "at_least", "below", "pad_lit", "pad_eq":
    let (gid, pid) = x.cond_subject
    let g = d.gear(gid)
    let kind = kind_of(cond_want(k))
    if not g.can(cond_want(k)): return cond_of(k, "", "", (if k == "option": %"" else: %x.cond_number))
    if g.find_in(kind, pid) == nil:
      # the page with one page, or a part that's gone: a problem to show (not
      # quietly another part, which would check something else)
      if is_builtin_part(gid, pid): return x
      return cond_of(k, gid, "", (if k == "option": %"" else: %x.cond_number))
    if k == "option" and g.list_part(pid).option(x["eq"][1].get_str) == nil: x["eq"].elems[1] = %""
  of "group":
    if d.group(x["group"].get_str) == nil: x["group"] = %""
  else: discard
  x

# An If step's "then" and "else": its branches, each a list of steps. An
# "else" holding one If and nothing else is an Else if: an If's Else ifs
# (`elifs`) are the chain of those, each with its own condition and Then,
# and the last one's "else" its Otherwise. (Stored as plain nested Ifs:
# lowering and the program need nothing new.)

proc branches*(a: JsonNode): seq[(string, JsonNode)] =
  ## The branch lists a step has.
  if a{"op"}.get_str == "if":
    if a{"then"} != nil: result.add ("then", a["then"])
    if a{"else"} != nil: result.add ("else", a["else"])

proc branch*(a: JsonNode, key: string): JsonNode =
  ## A branch's list of steps (made if missing).
  a.arr(key)

proc else_if*(a: JsonNode): JsonNode =
  ## The If an If's Else holds as an Else if (its only step), or nil.
  let e = a{"else"}
  if a{"op"}.get_str == "if" and e != nil and e.kind == JArray and e.len == 1 and e[0]{"op"}.get_str == "if": e[0]
  else: nil

proc elifs*(a: JsonNode): seq[JsonNode] =
  ## An If's Else ifs, in order.
  var x = a.else_if
  while x != nil:
    result.add x
    x = x.else_if

proc last_link*(a: JsonNode): JsonNode =
  ## The If whose Else is the chain's Otherwise: its last Else if, or itself.
  result = a
  while result.else_if != nil: result = result.else_if

proc add_else_if*(a: JsonNode) =
  ## A new Else if at the end of the chain, before its Otherwise (which it
  ## takes along as its own Else), with a condition to pick.
  let l = a.last_link
  var x = %*{"op": "if", "cond": {"on": "", "part": ""}, "then": []}
  if l{"else"}.get_elems.len > 0: x["else"] = l["else"]
  l["else"] = %[x]

proc remove_else_if*(a: JsonNode, n: int) =
  ## Its n-th Else if (0: the first) goes; the rest of the chain and the
  ## Otherwise stay.
  let before = if n == 0: a else: a.elifs[n - 1]
  let x = before.else_if
  if x == nil: return
  if x{"else"}.get_elems.len > 0: before["else"] = x["else"] else: before.delete "else"

proc branch_name*(d: JsonNode, a: JsonNode, key: string): string =
  ## "Then", "Otherwise".
  if key == "then": "Then" else: "Otherwise"

proc tidy_steps*(xs: JsonNode) =
  ## Empty "otherwise" lists go; an If keeps its "then".
  for a in xs.get_elems:
    for (_, b) in a.branches: tidy_steps(b)
    if a{"op"}.get_str == "if":
      if a{"then"} == nil: a["then"] = new_j_array()
      if a{"else"} != nil and a["else"].len == 0: a.delete "else"

proc conditional*(a: JsonNode): bool = a != nil and a.step_kind == "if"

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
  let (g, _) = b.read_subject
  if g != "" and ("gear", g) notin r: r.add ("gear", g)

proc step_targets*(a: JsonNode): seq[(string, string)] =
  ## ("gear" | "group" | "timer", id) a step acts on (or checks or reads),
  ## its branches' too.
  proc note(r: var seq[(string, string)], t: (string, string)) =
    if t[1] != "" and t notin r: r.add t
  case a.step_kind
  of "if":
    let x = a{"cond"}
    case x.cond_kind
    of "group": result.note ("group", x.cond_target)
    of "on", "off", "option", "at_least", "below": result.note ("gear", x.cond_gear)
    else: discard
  of "apply", "clear", "store":
    let g = a{"group"}
    if g != nil and g.kind == JString: result.note ("group", g.get_str)
    elif g.is_read("option"): result.note ("gear", g["option"].get_str)
  of "start", "stop": result.note ("timer", a{"timer"}.get_str)
  of "light":
    for k in ["switch", "level"]: source_targets(a{k}, result)
    if a{"color"}{"palette"} != nil: source_targets(a["color"]["palette"], result)
  of "clear_lights": source_targets(a{"switch"}, result)
  of "": discard
  else:
    result.note ("gear", a.subject[0])
    if a.step_kind == "set": source_targets(a{"value"}, result)
    if a.step_kind == "pick": source_targets(a{"option"}, result)
  for (_, b) in a.branches:
    for s in b:
      for t in s.step_targets: result.note t

proc color_missing(d: JsonNode, c: JsonNode): string =
  if c == nil: return "has no color"
  if c.kind == JInt: return (if c.get_int > d.colors: "uses a color the palette doesn't have" else: "")
  if c{"palette"} != nil: return d.source_missing(c["palette"])
  ""

const PART_WORDS = {TOGGLES: "nothing picked to turn on and off", LISTS: "no list picked",
                   KNOBS: "no knob picked", ACTIONS: "no action picked", PADS: "no pad picked"}.to_table

proc step_missing*(d: JsonNode, a: JsonNode, own = true): string =
  ## Why a step can't run yet ("" when it can). `own`: it's in a gear's
  ## part's own steps, where a Send MIDI step needn't say its channel.
  let k = a.step_kind
  case k
  of "": return ""
  of "send":
    if a["midi"].len == 0: return "sends nothing"
    if not own and a{"channel"} == nil: return "has no channel picked"
  of "apply", "clear", "store":
    let g = a{"group"}
    if g != nil and g.kind == JObject:
      let l = d.read_part(g, "option")
      if l == nil: return "has no list picked to name its group"
      if not l.options.any_it(d.group(it{"group"}.get_str) != nil): return "takes the group a list names, and none of its options name one"
    elif d.group(g.get_str) == nil: return "has no group picked"
  of "if": return d.cond_missing(a{"cond"})
  of "start", "stop":
    if d.timer(a{"timer"}.get_str) == nil: return "has no timer picked"
  of "light":
    for key in ["switch", "level"]:
      if a{key} != nil and a[key].kind != JInt:
        let m = d.source_missing(a[key])
        if m != "": return m
    return d.color_missing(a{"color"})
  of "clear_lights":
    if a{"switch"} != nil and a["switch"].kind != JInt: return d.source_missing(a["switch"])
  else:
    let (gid, pid) = a.subject
    let g = d.gear(gid)
    if g == nil: return "has no gear picked"
    let kind = kind_of(want(k))
    let p = g.find_in(kind, pid)
    if p == nil and is_builtin_part(gid, pid): return "goes to a page, and there's one page"
    if p == nil and gid == PEDAL_ID:
      for c in d.kept_controls:
        if c.has_states and states_list_id(c) == pid:
          return "uses " & states_list_name(d, c) & "'s states, put aside while switch " &
                 $c{"index"}.get_int & " is the same on every page"
    if not g.can(want(k)): return "uses gear that can't do that"
    if p == nil: return "has " & PART_WORDS[kind]
    if p.is_read_only: return "sets " & d.ref_text(gid, pid) & ", which is only read"
    case k
    of "pick":
      let o = a{"option"}
      if o != nil and o.kind == JObject:
        if d.read_part(o, "option") == nil: return "picks the option another list holds, but there's no such list"
      elif p.option(o.get_str) == nil: return "has no option picked"
    of "set": return d.source_missing(a{"value"})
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

proc part_lists*(d: JsonNode): seq[(string, JsonNode)] =
  ## Steps that giving a part a value runs (key, steps): an option's When
  ## chosen ("do:<gear>/<list>/<option>"), a toggle's When it turns on or
  ## off ("do_on:" / "do_off:<gear>/<toggle>"), a pad's When its color
  ## changes ("pad:<gear>/<pad>"), a page's ("page:<id>"; a controller's
  ## "page:<gear>/<id>": when it goes there, CONTROLLERS.md "Pages").
  for gid in d.gear_ids:
    let g = d.gear(gid)
    for l in g.parts(LISTS):
      if l.is_builtin: continue
      for o in l.options:
        if o{"do"} != nil: result.add ("do:" & gid & "/" & l.part_id & "/" & o{"id"}.get_str, o["do"])
    for t in g.parts(TOGGLES):
      for k in ["do_on", "do_off"]:
        if t{k} != nil: result.add (k & ":" & gid & "/" & t.part_id, t[k])
    for p in g.parts(PADS):
      if p{"do"} != nil: result.add ("pad:" & gid & "/" & p.part_id, p["do"])
    if gid != PEDAL_ID:
      for p in g{"pages"}.get_elems:
        if p{"do"} != nil: result.add ("page:" & gid & "/" & p{"id"}.get_str, p["do"])
  for p in d{"pages"}.get_elems:
    if p{"do"} != nil: result.add ("page:" & p{"id"}.get_str, p["do"])

proc part_steps_at(d: JsonNode, root: string): (JsonNode, string) =
  ## The object holding a part's steps, and its key (nil: no such part).
  let colon = root.find(':')
  let kind = root[0 ..< colon]
  let path = root[colon + 1 .. ^1].split('/')
  case kind
  of "page":
    let (home, id) = if path.len == 2: (d.gear(path[0]), path[1]) else: (d, path[0])
    for p in home{"pages"}.get_elems:
      if p{"id"}.get_str == id: return (p, "do")
  of "do":
    if path.len == 3:
      let o = d.gear(path[0]).list_part(path[1]).option(path[2])
      if o != nil: return (o, "do")
  of "do_on", "do_off":
    if path.len == 2:
      let t = d.gear(path[0]).toggle_part(path[1])
      if t != nil: return (t, kind)
  of "pad":
    if path.len == 2:
      let p = d.gear(path[0]).pad_part(path[1])
      if p != nil: return (p, "do")
  else: discard
  (nil, "")

proc is_part_steps*(root: string): bool =
  root.starts_with("do:") or root.starts_with("do_on:") or root.starts_with("do_off:") or root.starts_with("page:") or
    root.starts_with("pad:")

proc doc_steps*(d: JsonNode, root: string): JsonNode =
  ## A document list by key (made if missing).
  if root.is_part_steps:
    let (o, key) = d.part_steps_at(root)
    return (if o == nil: new_j_array() else: o.arr(key))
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
  if root.is_part_steps:
    let (o, key) = d.part_steps_at(root)
    return o{key}
  if root.starts_with("timer:"): return d.timer(root[6 .. ^1]){"do"}
  if root.starts_with("hears:"):
    let k = parse_int(root[6 .. ^1])
    return d{"on_midi"}{k}{"cases"}{0}{"do"}
  d{root}

proc part_steps_words*(d: JsonNode, root: string): (string, string) =
  ## Where a part's steps are, for problems: ("gear thu", "When Preset:
  ## Clean is chosen").
  let colon = root.find(':')
  let kind = root[0 ..< colon]
  let path = root[colon + 1 .. ^1].split('/')
  if kind == "page":
    let (p, _) = d.part_steps_at(root)
    if path.len == 2:                     # a controller's page
      return ("gear " & path[0], "When the " & d.gear(path[0]).name_of(path[0]) & " goes to " & p.name_of(path[1]))
    return ("page " & path[0], "When the pedal goes to " & p.name_of(path[0]))
  let g = d.gear(path[0])
  let what = "gear " & path[0]
  let p = g.find_part(path[1])
  let pname = if p == nil: path[1] else: d.ref_text(path[0], path[1])
  case kind
  of "do":
    let o = (if p == nil: nil else: p.option(path[2]))
    (what, "When " & pname & ": " & (if o == nil: path[2] else: o.name_of(path[2])) & " is chosen")
  of "do_on": (what, "When " & pname & " turns on")
  of "pad": (what, "When " & pname & "'s color changes")
  else: (what, "When " & pname & " turns off")

proc tidy_part_steps*(d: JsonNode, root: string) =
  ## A part's steps, all gone: not written down.
  let (o, key) = d.part_steps_at(root)
  if o != nil and o{key}.get_elems.len == 0: o.drop key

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

# --- lights --------------------------------------------------------------------------------

type
  Unlit* = enum
    UL_RIG     ## the same color at the rig's unlit brightness
    UL_OFF     ## dark
    UL_LEVEL   ## the same color at its own brightness
    UL_OTHER   ## another color (at a brightness)

  Look* = object
    ## How a light looks lit, and unlit.
    color*: int          ## palette number lit (0: dark)
    level*: int           ## brightness lit, %
    unlit*: Unlit
    unlit_color*: int    ## UL_OTHER
    unlit_level*: int     ## UL_LEVEL, UL_OTHER: % (-1 with UL_OTHER: the rig's)

proc look_of*(x: JsonNode): Look =
  ## A light (or one option's entry) as a Look: a palette number, "off", or
  ## an object with color, level and unlit. Anything else: the default.
  result = Look(color: DEFAULT_LIT, level: FULL_LEVEL, unlit_level: -1)
  if x == nil: return
  case x.kind
  of JInt: result.color = x.get_int
  of JString: (if x.get_str == "off": result.color = 0)
  of JObject:
    if x{"by"} != nil: return
    result.color = x{"color"}.get_int(DEFAULT_LIT)
    result.level = x{"level"}.get_int(FULL_LEVEL)
    let u = x{"unlit"}
    if u == nil: discard
    elif u.kind == JString and u.get_str == "off": result.unlit = UL_OFF
    elif u.kind == JObject:
      let uc = u{"color"}.get_int(0)
      result.unlit_level = u{"level"}.get_int(-1)
      if uc > 0 and uc != result.color:
        result.unlit = UL_OTHER
        result.unlit_color = uc
      elif result.unlit_level >= 0: result.unlit = UL_LEVEL
  else: discard

proc put_look*(o: JsonNode, k: Look) =
  ## A Look's color, level and unlit onto a light object.
  for key in ["color", "level", "unlit"]: o.drop key
  o["color"] = %k.color
  if k.level != FULL_LEVEL: o["level"] = %k.level
  case k.unlit
  of UL_RIG: discard
  of UL_OFF: o["unlit"] = %"off"
  of UL_LEVEL: o["unlit"] = %*{"level": max(k.unlit_level, 0)}
  of UL_OTHER:
    o["unlit"] = %*{"color": k.unlit_color}
    if k.unlit_level >= 0: o["unlit"]["level"] = %k.unlit_level

proc shade_json*(k: Look): JsonNode =
  ## A color that's only ever lit (a fixed light, an option's): a palette
  ## number, or {"color", "level"}; "off" with no color.
  if k.color <= 0 or k.level <= 0: %"off"
  elif k.level == FULL_LEVEL: %k.color
  else: %*{"color": k.color, "level": k.level}

proc unlit_shade*(d: JsonNode, k: Look): (int, int) =
  ## The color and brightness a Look shows unlit.
  case k.unlit
  of UL_RIG: (k.color, d.rig_unlit)
  of UL_OFF: (0, 0)
  of UL_LEVEL: (k.color, k.unlit_level)
  of UL_OTHER: (k.unlit_color, if k.unlit_level < 0: d.rig_unlit else: k.unlit_level)

proc light_colors*(c: JsonNode): Look =
  ## How the switch's light looks (for `by` an option: its first color).
  let l = c{"light"}
  if l != nil and l.kind == JObject and l{"by"} != nil:
    for _, e in l{"colors"}.get_fields:
      if e.kind != JString: return look_of(e)
    return look_of(nil)
  look_of(l)

proc light_when*(d: JsonNode, a: JsonNode, sound = true): JsonNode =
  ## When a switch whose first step is `a` is lit: an expression, or
  ## %"down" (lit while pressed), or nil for a conditional step (it has no
  ## light of its own to follow). `sound` false: as the step's written, even
  ## if what it names has just gone (`prune`, telling what followed it).
  if a.conditional: return nil
  if a == nil or (sound and d.step_missing(a) != ""): return %"down"
  let (g, p) = a.subject
  if not sound and g == "" and a.step_kind notin ["apply"]: return %"down"
  case a.step_kind
  of "toggle", "on", "off": %*{"on": g, "part": p}
  of "pick":
    if a{"option"} == nil or a["option"].kind != JString: %"down"
    else: %*{"eq": [{"option": g, "part": p}, a["option"]]}
  of "apply": (if a{"group"} != nil and a["group"].kind == JString: %*{"group": a["group"]} else: %"down")
  of "set":
    if a{"value"} != nil and a["value"].kind == JInt: %*{"eq": [{"knob": g, "part": p}, a{"value"}]} else: %"down"
  else: %"down"

proc lit_while(w: JsonNode, k: Look): JsonNode =
  ## Lit while `w` (%"down": while pressed), in `k`.
  result = if w.kind == JString: %*{"while": "down"} else: %*{"when": w}
  result.put_look(k)

proc derived_light*(d: JsonNode, c: JsonNode, k: Look, sound = true): JsonNode =
  ## The light the editor gives a switch: following its first step (`sound`:
  ## see `light_when`).
  let first = c{"on"}{"press"}{0}
  if first == nil: return nil
  if first.step_kind == "press" and (if sound: d.step_missing(first) == "" else: first.subject[0] != ""):
    let (g, p) = first.subject
    return %*{"pad": g, "part": p}               # a pad: the host's color for it (PADS.md)
  let w = d.light_when(first, sound)
  if w == nil: return nil
  lit_while(w, k)

proc follows*(d: JsonNode, c: JsonNode, sound = true): bool =
  ## The switch's light is the one the editor would give it (or there's none).
  let l = c{"light"}
  if l == nil or c.has_states: return true
  l == d.derived_light(c, light_colors(c), sound)

proc light_sound(d: JsonNode, n: JsonNode): bool =
  ## Everything a light reads is there: gear's toggles, lists and knobs
  ## (the Pedal's page too), options, groups.
  case n.kind
  of JObject:
    for k in ["on", "option", "knob", "pad"]:
      if n.is_read(k) and d.read_part(n, k) == nil: return false
    for k, v in n.pairs:
      case k
      of "group":
        if v.kind == JString and d.group(v.get_str) == nil: return false
      of "eq":
        let r = v{0}
        if r.is_read("option") and v{1}.kind == JString:
          let l = d.read_part(r, "option")
          if l == nil or l.option(v[1].get_str) == nil: return false
      of "colors", "elif": continue   # each option's own, each Else if's: `by_entry_sound`, `playable`
      else: discard
      if not d.light_sound(v): return false
  of JArray:
    for v in n:
      if not d.light_sound(v): return false
  else: discard
  true

proc by_entry_sound(d: JsonNode, e: JsonNode): bool =
  ## An option's entry in a light `by` an option: a color, or a condition
  ## with nothing missing.
  if e.is_read("pad"): return d.read_part(e, "pad") != nil
  e.kind in {JInt, JString} or (e.kind == JObject and (e{"when"} == nil or d.cond_missing(e["when"]) == ""))

proc auto_light*(d: JsonNode, c: JsonNode) =
  ## The switch's light follows its first step from now on, in its colors.
  ## For an edit to its steps: a light of its own (`by` an option, a
  ## condition from a file) gives way.
  if c == nil or not c.switch_like: return
  if c.has_states:                         # its states' colors are its light
    c.drop "light"
    return
  let x = d.derived_light(c, light_colors(c))
  if x == nil: c.drop "light"
  else: c["light"] = x

proc recolor*(d: JsonNode, c: JsonNode, k: Look) =
  ## New colors: a light that's always on, lit while pressed or while a
  ## condition holds keeps that; any other follows the switch's first step
  ## (or, with none to follow, is lit while pressed).
  let l = c{"light"}
  if l != nil and l.kind in {JInt, JString} or (l != nil and l.kind == JObject and
     l{"color"} != nil and l{"when"} == nil and l{"while"} == nil):
    c["light"] = shade_json(k)
  elif l != nil and l.kind == JObject and (l{"when"} != nil or l{"while"} != nil) and not d.follows(c):
    l.put_look(k)
  else:
    let x = d.derived_light(c, k)
    c["light"] = if x != nil: x else: lit_while(%"down", k)

# An If… light: lit (its color) while its `when`; else if (`elif`, each its own color)
# while each in turn; Otherwise its `unlit`.

proc light_elifs*(c: JsonNode): seq[JsonNode] =
  ## An If… light's Else ifs.
  c{"light"}{"elif"}.get_elems

proc add_light_elif*(d: JsonNode, c: JsonNode) =
  ## A new Else if, at the end: it asks what it watches; the next color after the last.
  let l = c["light"]
  let xs = c.light_elifs
  let last = if xs.len > 0: xs[^1]{"color"}.get_int(1) else: look_of(l).color
  let n = if d.colors > 0: last mod d.colors + 1 else: 1
  if l{"elif"} == nil or l["elif"].kind != JArray: l["elif"] = new_j_array()
  l["elif"].add %*{"when": {"on": "", "part": ""}, "color": n}

proc remove_light_elif*(c: JsonNode, n: int) =
  let l = c{"light"}
  if l{"elif"} == nil or n notin 0 ..< l["elif"].len: return
  l["elif"].elems.delete n
  if l["elif"].len == 0: l.delete "elif"

proc set_elif_look*(c: JsonNode, n: int, k: Look) =
  ## An Else if's color and brightness (it has no unlit: that's the Otherwise).
  let e = c{"light"}{"elif"}{n}
  if e == nil: return
  for key in ["color", "level"]: e.drop key
  e["color"] = %k.color
  if k.level != FULL_LEVEL: e["level"] = %k.level

proc light_if_of_by*(d: JsonNode, c: JsonNode): bool =
  ## A light Depending on an option, as an If…: If it's the first option with a color,
  ## Else if each other one, Otherwise its `else` (dark when it has none). False (as it
  ## was) when an option's light is more than a color (a condition, a pad's).
  let l = c["light"]
  let (g, p) = (l["by"]{"option"}.get_str, l["by"]{"part"}.get_str)
  let lst = d.gear(g).list_part(p)
  if lst == nil: return false
  var branches: seq[JsonNode]
  for o in lst.options:
    let e = l{"colors"}{o{"id"}.get_str}
    if e == nil or (e.kind == JString and e.get_str == "off"): continue
    if e.kind == JObject and (e{"when"} != nil or e{"pad"} != nil): return false
    let k = look_of(e)
    var b = %*{"when": {"eq": [{"option": g, "part": p}, o{"id"}]}, "color": k.color}
    if k.level != FULL_LEVEL: b["level"] = %k.level
    branches.add b
  if branches.len == 0: return false
  var x = branches[0]
  let els = l{"else"}
  if els == nil or (els.kind == JString and els.get_str == "off"): x["unlit"] = %"off"
  else:
    let k = look_of(els)
    x["unlit"] = %*{"color": k.color}
    x["unlit"]["level"] = %k.level
  if branches.len > 1: x["elif"] = %branches[1 .. ^1]
  c["light"] = x
  true

proc light_mode*(d: JsonNode, c: JsonNode): string =
  ## "none", "first" (following its first step), "down", "cond", "by", "always",
  ## "pad" (a pad's color, as the computer sends it: PADS.md).
  let l = c{"light"}
  if l == nil: "none"
  elif l.kind in {JInt, JString} or (l{"color"} != nil and l{"when"} == nil and l{"while"} == nil): "always"
  elif l{"by"} != nil: "by"
  elif d.follows(c): "first"
  elif l.is_read("pad"): "pad"
  elif l{"while"} != nil: "down"
  else: "cond"

proc by_list_for(d: JsonNode, c: JsonNode): (string, string) =
  ## The list a light "Depending on…" starts with: what the switch's first
  ## step depends on or steps through, else the first gear's first list.
  let a = c{"on"}{"press"}{0}
  if a != nil:
    if a.step_kind == "if" and a["cond"].cond_kind == "option": return a["cond"].cond_subject
    if a.step_kind in ["pick", "next", "prev"] and d.gear(a.subject[0]).list_part(a.subject[1]) != nil:
      return a.subject
  for id in d.own_gear_ids & @[PEDAL_ID]:
    let g = d.gear(id)
    if g.lists.len > 0: return (id, g.lists[0].part_id)
  ("", "")

proc light_by*(c: JsonNode): (string, string) =
  ## The gear and list a light depends on.
  let b = c{"light"}{"by"}
  (b{"option"}.get_str, b{"part"}.get_str)

proc set_light_by*(d: JsonNode, c: JsonNode, gid: string, pid = "") =
  ## The light depends on a gear's list (its first, if not said); each option starts dark.
  let p = if pid != "": pid else: d.gear(gid).first_part(LISTS)
  c["light"] = %*{"by": {"option": gid, "part": p}, "colors": {}}

proc first_pad*(d: JsonNode): (string, string) =
  ## The rig's first gear's first pad, or ("", "").
  for id in d.own_gear_ids:
    if d.gear(id).pads.len > 0: return (id, d.gear(id).pads[0].part_id)

proc set_by_entry*(d: JsonNode, c: JsonNode, option, kind: string) =
  ## One option's light: "dark", "color" (lit in one color), "cond" (lit
  ## while a condition holds) or "pad" (a pad's color).
  let l = c{"light"}
  if l{"by"} == nil: return
  let cs = l.obj("colors")
  let was = cs{option}
  let k = if was != nil and was.kind != JString: look_of(was) else: light_colors(c)
  case kind
  of "color":
    var lit = k
    lit.unlit = UL_RIG
    cs[option] = shade_json(lit)
  of "cond":
    cs[option] = lit_while(%*{"on": "", "part": ""}, k)
    if was != nil and was.kind == JObject and was{"when"} != nil: cs[option]["when"] = was["when"]
  of "pad":
    let (g, p) = d.first_pad
    cs[option] = %*{"pad": g, "part": p}
  else:
    if cs{option} != nil: cs.delete option

proc set_by_look*(d: JsonNode, c: JsonNode, option: string, k: Look) =
  ## One option's colors.
  let cs = c{"light"}{"colors"}
  if cs == nil or cs{option} == nil: return
  if cs[option].kind == JObject and cs[option]{"when"} != nil: cs[option].put_look(k)
  else: cs[option] = shade_json(k)

proc set_light_mode*(d: JsonNode, c: JsonNode, mode: string) =
  let k = light_colors(c)
  case mode
  of "first":
    let x = d.derived_light(c, k)
    if x != nil: c["light"] = x
  of "down": c["light"] = lit_while(%"down", k)
  of "always": c["light"] = shade_json(k)
  of "cond":
    let was = c{"light"}
    if was != nil and was.kind == JObject and was{"by"} != nil and d.light_if_of_by(c): return
    var w = d.light_when(c{"on"}{"press"}{0})
    if w == nil or w.kind != JObject or w.cond_kind == "": w = %*{"on": "", "part": ""}
    c["light"] = lit_while(w, k)
  of "none": c.drop "light"
  of "pad":                                     # a pad's color: the first step's, else the first pad
    let a = c{"on"}{"press"}{0}
    var (g, p) = if a != nil and a.step_kind == "press": a.subject else: ("", "")
    if g == "":
      for id in d.own_gear_ids:
        if d.gear(id).pads.len > 0 and g == "": (g, p) = (id, d.gear(id).pads[0].part_id)
    c["light"] = %*{"pad": g, "part": p}
  of "by":
    if c{"light"}{"by"} == nil:
      let (g, p) = d.by_list_for(c)
      d.set_light_by(c, g, p)
  else: discard

proc lit_text*(d: JsonNode, c: JsonNode): string =
  ## "while Drive is on", for the switch panel.
  if c.has_states: return "in its state's color"
  let l = c{"light"}
  if l == nil: return "never"
  if d.light_mode(c) == "always": return "always"
  if l{"by"} != nil:
    let (g, p) = c.light_by
    return "depending on " & d.ref_text(g, p) & (if d.gear(g).is_memory: "" else: "'s option")
  if l{"while"} != nil:
    if d.light_mode(c) == "first":            # following a first step with nothing on or off to show yet
      let first = c{"on"}{"press"}{0}
      return (if first != nil and d.step_missing(first) != "": "while pressed, till its first step is finished"
              else: "while pressed (its first step has nothing on or off to follow)")
    return "while pressed"
  if l.is_read("pad"):
    return "in the color the computer gives " & d.ref_text(l["pad"].get_str, l["part"].get_str) & " (dark till it does)"
  let w = l{"when"}
  proc while_text(x: JsonNode): string =
    if d.cond_missing(x) != "": "by a condition still to pick" else: "while " & d.cond_text(x)
  if w.cond_kind != "" and l{"elif"} != nil:
    result = while_text(w)
    var open = 0
    for e in l["elif"].get_elems:
      if e{"when"}.cond_kind == "" or d.cond_missing(e["when"]) != "": inc open
      else: result &= ", else in another color while " & d.cond_text(e["when"])
    if open > 0: result &= (if open == 1: " (an Else if still to pick)" else: " (" & $open & " Else ifs still to pick)")
    return
  if w.cond_kind != "": return while_text(w)
  if w{"or"} != nil and w["or"].get_elems.all_it(it.cond_kind == "group"):
    return "while the rig matches any of its groups"
  if w{"eq"} != nil:
    let a = w["eq"][0]
    if a.is_read("knob"):
      return "while " & d.ref_text(a["knob"].get_str, a["part"].get_str) & " is at " & $w["eq"][1].get_int
  "when its condition holds"

# --- states: a control's own list (the Pedal's `sw5`), its press stepping through it -----------
# Each state has a name, a color (its light while it's the one: `level`, or
# `dim` at the rig's unlit brightness; none: dark) and When chosen steps. A
# press goes to the next state ("states"), or, momentary, to the second while
# held and back to the first when let go. Two states that turn one toggle
# off and on are the old toggle switch, which the pedal can run by itself.

proc next_own*(c: JsonNode): JsonNode =
  %*{"op": "next", "gear": PEDAL_ID, "part": states_list_id(c)}

proc pick_own*(c: JsonNode, k: int): JsonNode =
  %*{"op": "pick", "gear": PEDAL_ID, "part": states_list_id(c), "option": c["states"][k]["id"]}

proc states_mode*(c: JsonNode): string =
  ## "momentary" (pressed: the second state, let go: the first), "states"
  ## (any other control with states: a press goes to the next), "".
  if c == nil or not c.has_states: return ""
  let p = c{"on"}{"press"}
  let r = c{"on"}{"release"}
  if c["states"].len >= 2 and p != nil and p.len == 1 and p[0] == c.pick_own(1) and
     r != nil and r.len == 1 and r[0] == c.pick_own(0): "momentary"
  else: "states"

proc state_look*(x: JsonNode): Look =
  ## A state's color as a Look (lit; its brightness, or the rig's unlit).
  result = Look(color: x{"color"}.get_int(0), level: x{"level"}.get_int(FULL_LEVEL), unlit_level: -1)
  if x{"dim"}.get_bool(false): result.unlit = UL_RIG

proc set_state_look*(x: JsonNode, color, level: int, dim: bool) =
  ## A state's color: `color` (0: dark) at `level`%, or dim (the rig's unlit).
  for k in ["color", "level", "dim"]: x.drop k
  if color <= 0: return
  x["color"] = %color
  if dim: x["dim"] = %true
  elif level != FULL_LEVEL: x["level"] = %level

proc state_shade*(d: JsonNode, x: JsonNode): (int, int) =
  ## The color and brightness a state shows (0, 0: dark).
  let c = x{"color"}.get_int(0)
  if c <= 0: (0, 0)
  elif x{"dim"}.get_bool(false): (c, d.rig_unlit)
  else: (c, x{"level"}.get_int(FULL_LEVEL))

proc rename_list_refs*(d: JsonNode, gid, old, new: string) =
  ## Everything naming gear `gid`'s list `old` names `new`: steps, reads,
  ## lights, groups' settings.
  if old == new: return
  proc walk(n: JsonNode) =
    if n == nil: return
    case n.kind
    of JObject:
      if n{"part"}.get_str("") == old:
        for k in ["gear", "on", "option", "knob"]:
          if n{k}.get_str("") == gid:
            n["part"] = %new
            break
      for k, v in n.pairs:
        if k == "sets" and v.kind == JObject and v{gid}{old} != nil:
          let x = v[gid][old]
          v[gid].delete old
          v[gid][new] = x
        walk(v)
    of JArray:
      for v in n: walk(v)
    else: discard
  walk(d)

proc state_steps_from_press(c: JsonNode): (string, string) =
  ## The toggle a switch's press turns on and off (its first step: on and
  ## off, a momentary on, a tap or hold), or ("", "").
  let a = c{"on"}{"press"}{0}
  if a == nil or a.step_kind notin ["toggle", "on", "off"]: return ("", "")
  a.subject

proc to_states*(d: JsonNode, c: JsonNode, momentary: bool) =
  ## A control with states: from steps, two (Off, On). A press turning a
  ## toggle on and off becomes the states turning it off and on, in its
  ## light's colors (lit: On, unlit: Off), its other steps in both (each
  ## press still does them); any other press's steps become On's. When let
  ## go stays (momentary: it's Off's, the state letting go chooses). Already
  ## with states: just how a press steps through them.
  if not c.has_states:
    let (g, p) = c.state_steps_from_press
    let k = light_colors(c)
    let lit = c{"light"} != nil
    var off = %*{"id": "off", "name": "Off"}
    var on = %*{"id": "on", "name": "On"}
    if lit or c.switch_like:
      on.set_state_look(k.color, k.level, false)
      let (uc, ul) = d.unlit_shade(k)
      if ul > 0: off.set_state_look(uc, ul, k.unlit == UL_RIG or (k.unlit == UL_OTHER and k.unlit_level < 0))
    if g != "":
      off["do"] = %*[{"op": "turn", "gear": g, "part": p, "on": false}]
      on["do"] = %*[{"op": "turn", "gear": g, "part": p, "on": true}]
      for a in c["on"]["press"].get_elems[1 .. ^1]:
        off["do"].add a.copy
        on["do"].add a
    elif c{"on"}{"press"}.get_elems.len > 0:
      on["do"] = c["on"]["press"]
    c["states"] = %*[off, on]
    c.drop "light"
  let o = c.obj("on")
  if momentary and c["states"].len >= 2:
    if c.states_mode != "momentary" and o{"release"}.get_elems.len > 0:   # its When let go: the first state's
      let first = c["states"][0]
      for a in o["release"]: first.arr("do").add a
    o["press"] = %*[c.pick_own(1)]
    o["release"] = %*[c.pick_own(0)]
    c.drop "start"                            # let go: back to the first, where it starts
  else:
    if c.states_mode == "momentary": o.drop "release"
    o["press"] = %*[c.next_own]

proc from_states*(d: JsonNode, c: JsonNode) =
  ## Back to plain steps: two states turning a toggle off and on, a press
  ## turning it on and off in their colors; any others, the second state's
  ## steps (or the only one's) on its press. References to the states go
  ## with them.
  if not c.has_states: return
  let st = c["states"]
  let (g, p, on) = toggle_states(c)
  let momentary = c.states_mode == "momentary"
  let on_look = if on >= 0: st[on] else: st[min(1, st.len - 1)]
  let off_look = if on >= 0: st[1 - on] else: st[0]
  var steps = new_j_array()
  if g != "": steps.add on_part("toggle", g, p)
  else:
    for a in st[min(1, st.len - 1)]{"do"}.get_elems: steps.add a
  c.drop "states"
  c.drop "start"
  let o = c.obj("on")
  o["press"] = steps
  if momentary: o.drop "release"
  if c.switch_like and on_look{"color"}.get_int(0) > 0:
    var k = look_of(nil)
    k.color = on_look["color"].get_int
    k.level = on_look{"level"}.get_int(FULL_LEVEL)
    let uc = off_look{"color"}.get_int(0)
    if uc <= 0: k.unlit = UL_OFF
    elif off_look{"dim"}.get_bool(false):
      if uc != k.color: (k.unlit = UL_OTHER; k.unlit_color = uc)
    else:
      k.unlit = (if uc != k.color: UL_OTHER else: UL_LEVEL)
      k.unlit_color = uc
      k.unlit_level = off_look{"level"}.get_int(FULL_LEVEL)
    let x = d.derived_light(c, k)
    if x != nil: c["light"] = x
  d.prune

proc starts_at*(d: JsonNode, c: JsonNode): string =
  ## The state a control starts in at power-on (its `start`, else the one
  ## state shown unlit, else the first; two states turning a toggle off and
  ## on: where the toggle starts).
  let (g, p, on) = c.toggle_states
  if g != "" and c{"start"} == nil:
    let t = d.gear(g).toggle_part(p)
    return c["states"][if t != nil and t{"start"}.get_bool(false): on else: 1 - on]["id"].get_str
  c.start_state

proc set_starts_at*(d: JsonNode, c: JsonNode, id: string) =
  ## Where it starts: two states turning a toggle, where the toggle starts
  ## (its `start`); any other, its `start`, left out when it's where it'd
  ## start anyway.
  let (g, p, on) = c.toggle_states
  if g != "":
    c.drop "start"
    let t = d.gear(g).toggle_part(p)
    if t != nil:
      if id == c["states"][on]["id"].get_str: t["start"] = %true else: t.drop "start"
    return
  c.drop "start"
  if c.start_state != id: c["start"] = %id

proc add_state*(d: JsonNode, c: JsonNode) =
  ## Another state, last, dark and doing nothing.
  let st = c.arr("states")
  let name = "State " & $(st.len + 1)
  st.add %*{"id": unique_item_id(st.get_elems, name), "name": name}

proc remove_state*(d: JsonNode, c: JsonNode, k: int) =
  ## State k goes (one stays); what chose it chooses the first.
  let st = c{"states"}
  if st == nil or st.len <= 1 or k < 0 or k >= st.len: return
  if c{"start"}.get_str("") == st[k]{"id"}.get_str: c.drop "start"
  st.elems.delete k
  d.prune

proc states_with*(d: JsonNode): seq[JsonNode] =
  ## The controls with states, in the order the Pedal lists them.
  for c in d{"controls"}.get_elems:
    if c.has_states: result.add c

# --- groups ----------------------------------------------------------------------------------
# A group's `sets` are by gear, then by part: a toggle on or off, a list's
# option, a knob's number, an action done (true). A part not listed is left
# as it is.

proc add_group*(d: JsonNode): string =
  var names: seq[string]
  for _, g in d.obj("groups").pairs: names.add g{"name"}.get_str
  let n = unique_name(names, "Group")
  result = d.fresh_id(n)
  d["groups"][result] = %*{"name": n, "sets": {}}

proc part_start*(g, p: JsonNode): JsonNode =
  ## How a part starts: a toggle off unless it says, a list on its first
  ## option, a knob at its start (a number: its least; a knob with a CC: not known, nil).
  case g.part_kind(p.part_id)
  of TOGGLES: %p{"start"}.get_bool(false)
  of LISTS: (if p{"start"} != nil: p["start"] elif p.options.len > 0: p.options[0]["id"] else: nil)
  of KNOBS: (if p{"start"} != nil: p["start"] elif g.is_number(p): %p.knob_lo else: nil)
  else: nil

proc member_default*(g: JsonNode): JsonNode =
  ## What a group sets on gear just added to it: its toggles and lists as
  ## they start (its numbers too); knobs with a CC, actions, the Pedal's
  ## built-in parts and switches' states (a group can set those one by one)
  ## are left.
  result = new_j_object()
  for kind in [TOGGLES, LISTS, KNOBS]:
    for p in g.parts(kind):
      if p.is_builtin or p.is_states or (kind == KNOBS and not g.is_number(p)): continue
      let v = part_start(g, p)
      if v != nil: result[p.part_id] = v

proc toggle_member*(d: JsonNode, gid, gear_id: string) =
  let s = d.group(gid).obj("sets")
  if s{gear_id} != nil: s.delete gear_id
  else: s[gear_id] = member_default(d.gear(gear_id))

proc set_member_part*(d: JsonNode, gid, gear_id, pid: string, v: JsonNode) =
  ## What a group sets one part to (nil: leaves it).
  let s = d.group(gid).obj("sets").obj(gear_id)
  if v == nil: s.drop pid else: s[pid] = v

# --- one at a time (UNIFIED-CONFIG.md, "Exclusive groups") ------------------------------------
# A group with `exclusive` turns its toggles on one at a time: one turning on turns
# the others off. Its number (1..8) is its Group on the pedal; true: none free.

proc is_exclusive*(gr: JsonNode): bool =
  gr{"exclusive"} != nil and gr["exclusive"] != %false

proc pedal_number*(gr: JsonNode): int =
  if gr{"exclusive"} != nil and gr["exclusive"].kind == JInt: gr["exclusive"].get_int else: 0

proc free_pedal_number*(d: JsonNode): int =
  ## The lowest Group the pedal has no group for (0: all 8 taken).
  var taken: seq[int]
  for _, gr in d{"groups"}.get_fields: taken.add gr.pedal_number
  for n in 1 .. MAX_SWITCH_GROUPS:
    if n notin taken: return n

proc set_exclusive*(d: JsonNode, gid: string, on: bool) =
  ## A group's toggles one at a time (its number on the pedal the lowest free), or not.
  let gr = d.group(gid)
  if not on: gr.drop "exclusive"
  elif not gr.is_exclusive:
    let n = d.free_pedal_number
    gr["exclusive"] = (if n > 0: %n else: %true)

proc switch_toggle*(c: JsonNode): (string, string) =
  ## The toggle a switch turns on and off (its first step's, or its two
  ## states'): what a group one at a time takes of it; ("", "") for none.
  if c == nil: return
  if c.has_states:
    let (g, p, _) = c.toggle_states
    return (g, p)
  let a = c{"on"}{"press"}{0}
  if a != nil and a.step_kind in ["toggle", "on", "off"]: return a.subject

proc exclusive_group*(d: JsonNode, c: JsonNode): string =
  ## The group one at a time its toggle is in ("" for none).
  let (g, p) = c.switch_toggle
  if g == "": return
  for id, gr in d{"groups"}.get_fields:
    if gr.is_exclusive and gr{"sets"}{g}{p} != nil: return id

proc set_exclusive_group*(d: JsonNode, c: JsonNode, to: string) =
  ## Its toggle into the group one at a time `to` (a group's id, or "new:n":
  ## Group n, made for it), out of any other; "" out of them all. A group made
  ## for a switch and left with nothing goes.
  let (g, p) = c.switch_toggle
  if g == "": return
  for id, gr in d{"groups"}.get_fields:
    if gr.is_exclusive and gr{"sets"}{g}{p} != nil and id != to:
      gr["sets"][g].delete p
      if gr["sets"][g].len == 0: gr["sets"].delete g
  var gone: seq[string]
  for id, gr in d{"groups"}.get_fields:
    if gr.is_exclusive and gr{"sets"}.get_fields.len == 0 and gr{"name"}.get_str == "Group " & $gr.pedal_number:
      gone.add id
  for id in gone:
    if id != to: d["groups"].delete id
  var gid = to
  if to.starts_with("new:"):
    let n = parse_int(to[4 .. ^1])
    gid = d.fresh_id("Group " & $n)
    d.obj("groups")[gid] = %*{"name": "Group " & $n, "exclusive": n, "sets": {}}
  if gid != "" and d.group(gid) != nil:
    d.set_member_part(gid, g, p, %false)

# --- what uses what --------------------------------------------------------------------------

proc control_targets*(c: JsonNode): seq[(string, string)] =
  ## ("gear" | "group" | "timer", id) a control acts on: its steps (every
  ## list, its states' too), the knob it moves.
  for ev in c.event_keys:
    for a in c.read_steps(ev).get_elems:
      for t in a.step_targets:
        if t notin result: result.add t
  for x in c{"states"}.get_elems:
    for a in x{"do"}.get_elems:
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

# --- the pedal drawing as a picker ----------------------------------------------------------------
# The Pedal has no chip: a picker wanting something it can offer takes it on
# the drawing. A switch (an expression jack's, the encoder's push) with
# states is its list; a switch whose steps act on one part of gear is that
# part; the pedal's body is the Pedal, its part then picked as any gear's.

proc pedal_refs*(n: JsonNode): seq[string] =
  ## The Pedal's parts named anywhere in `n` (steps, conditions, values).
  if n == nil: return
  case n.kind
  of JObject:
    let p = n{"part"}
    if p != nil and p.kind == JString:
      for k in ["gear", "on", "option", "knob"]:
        if n{k}.get_str("") == PEDAL_ID and p.get_str notin result: result.add p.get_str
    for _, v in n.pairs:
      for r in pedal_refs(v):
        if r notin result: result.add r
  of JArray:
    for v in n:
      for r in pedal_refs(v):
        if r notin result: result.add r
  else: discard

proc states_control*(d: JsonNode, pid: string): JsonNode =
  ## The control whose states are the Pedal's list `pid`, or nil.
  for c in d.states_with:
    if states_list_id(c) == pid: return c

proc two_states*(d: JsonNode, pid: string): tuple[lit, unlit: string] =
  ## A switch with two states, one lit and one not (`unlit_state`): their
  ## ids (the Pedal's list `pid`); ("", "") for any other.
  let c = d.states_control(pid)
  if c == nil or c["states"].len != 2: return
  let u = c.unlit_state
  if u < 0: return
  (c["states"][1 - u]["id"].get_str, c["states"][u]["id"].get_str)

proc switch_toggle*(d: JsonNode, kind, pid: string): JsonNode =
  ## Turn on / Turn off / Toggle a two-state switch (one lit, one
  ## not): pick its lit state, its unlit one, the next one. Nil if `pid`
  ## isn't such a switch's.
  let (lit, unlit) = d.two_states(pid)
  if lit == "": return nil
  case kind
  of "on": %*{"op": "pick", "gear": PEDAL_ID, "part": pid, "option": lit}
  of "off": %*{"op": "pick", "gear": PEDAL_ID, "part": pid, "option": unlit}
  of "toggle": %*{"op": "next", "gear": PEDAL_ID, "part": pid}
  else: nil

const PAGE_KINDS* = {"pick": "page", "next": "next_page", "prev": "prev_page"}
  ## The steps shown as Go to page, Next page, Previous page: a pick, a next or a
  ## previous on the Pedal's Page (nothing of their own in the format).

proc shown_kind*(d: JsonNode, a: JsonNode): string =
  ## The kind the editor shows a step as: a pick or a next on a two-state
  ## switch is its Turn on, Turn off, Toggle; one on the Pedal's Page, Go to page,
  ## Next page, Previous page.
  result = a.step_kind
  if result notin ["pick", "next", "prev"]: return
  let (g, p) = a.subject
  if (g, p) == (PEDAL_ID, PEDAL_PAGE):
    for (k, shown) in PAGE_KINDS:
      if k == result: return shown
  if result == "prev": return
  if g != PEDAL_ID: return
  let (lit, unlit) = d.two_states(p)
  if lit == "": return
  if result == "next": return "toggle"
  let o = a{"option"}
  if o != nil and o.kind == JString:
    if o.get_str == lit: return "on"
    if o.get_str == unlit: return "off"

proc is_switch_toggle*(d: JsonNode, a: JsonNode): bool =
  ## A step shown as turning a two-state switch on or off.
  d.shown_kind(a) in ["on", "off", "toggle"] and d.shown_kind(a) != a.step_kind

proc new_step_from*(d: JsonNode, kind: string, prev: JsonNode): JsonNode =
  ## A step of another kind in place of `prev`, keeping what it acts on where
  ## it fits: a two-state switch turned on and off stays that switch.
  let (g, p) = if prev != nil: prev.subject else: ("", "")
  for (k, shown) in PAGE_KINDS:
    if kind == shown:                          # the Pedal's Page: a pick (its first page), a next, a previous
      result = new_step(k)
      result["gear"] = %PEDAL_ID
      result["part"] = %PEDAL_PAGE
      if k == "pick": result["option"] = %d.first_option(PEDAL_ID, PEDAL_PAGE)
      return
  if g == PEDAL_ID and kind in ["toggle", "on", "off"]:
    let x = d.switch_toggle(kind, p)
    if x != nil: return x
  if prev != nil and d.is_switch_toggle(prev) and kind in ["pick", "next", "prev"]:
    result = new_step(kind)
    result["gear"] = %PEDAL_ID
    result["part"] = %p
    if kind == "pick": result["option"] = %d.first_option(PEDAL_ID, p)
    return
  new_step(kind, prev)

proc set_step_on*(d: JsonNode, a: JsonNode, gid, pid: string) =
  ## Point a step at gear's part at once (picked on the drawing): a switch
  ## with two states turned on and off by Turn on / off / on and off.
  let k = d.shown_kind(a)
  if gid == PEDAL_ID and k in ["toggle", "on", "off"]:
    let x = d.switch_toggle(k, pid)
    if x != nil:
      a.replace_with(x)
      return
  if d.is_switch_toggle(a): a.replace_with(new_step(k))
  d.set_step_target(a, gid)
  if pid != "": d.set_step_part(a, pid)

proc subjects_of(c: JsonNode): seq[(string, string)] =
  ## The parts a control's steps act on (each once; its states' too).
  var lists: seq[JsonNode]
  for ev in c.event_keys: lists.add c.read_steps(ev)
  for x in c{"states"}.get_elems: lists.add x{"do"}
  for l in lists:
    for a in l.all_steps:
      let s = a.subject
      if s[0] != "" and s notin result: result.add s

proc part_fits*(d: JsonNode, gid, pid: string, w: Want, use: PartUse): bool =
  ## Gear's part a picker wanting `w` (and parts it can `use`) takes.
  let g = d.gear(gid)
  if g == nil: return false
  let p = g.find_part(pid)
  if p == nil or not p.part_ok(use): return false
  let kind = g.part_kind(pid)
  case w
  of W_STATE: kind in STATE_KINDS
  of W_NONE, W_GROUP: false
  else: kind == kind_of(w)

proc control_pick*(d: JsonNode, c: JsonNode, w: Want, use: PartUse): (string, string) =
  ## What clicking a control on the drawing picks for a picker: its states
  ## (the Pedal's list; for a switch's on and off, a two-state one too), or
  ## the one part of gear its steps act on; ("", "") when it offers nothing.
  if c == nil: return
  if c.has_states:
    let pid = states_list_id(c)
    if d.part_fits(PEDAL_ID, pid, w, use): return (PEDAL_ID, pid)
    if w == W_ONOFF and use != PU_OWN and d.two_states(pid).lit != "": return (PEDAL_ID, pid)
    return
  let ss = c.subjects_of
  if ss.len == 1 and d.part_fits(ss[0][0], ss[0][1], w, use): return ss[0]

proc toggle_member_part*(d: JsonNode, gid, gear_id, pid: string) =
  ## One part of gear in a group or out (the gear goes with its last part).
  let s = d.group(gid).obj("sets")
  if s{gear_id}{pid} != nil:
    s[gear_id].delete pid
    if s[gear_id].len == 0: s.delete gear_id
  else:
    let g = d.gear(gear_id)
    let v = part_start(g, g.find_part(pid))
    if v != nil: s.obj(gear_id)[pid] = v

proc matches*(d: JsonNode, gid: string, on: Table[string, bool], option: Table[string, string],
              knob: Table[string, int]): bool =
  ## The rig is as the group says (given what the pedal last had), each by
  ## its memory name (`gear.part`).
  let g = d.group(gid)
  if g == nil: return false
  var checked = 0
  for id, s in g{"sets"}.get_fields:
    let gd = d.gear(id)
    if gd == nil: continue
    for pid, v in s.get_fields:
      let m = memory_name(id, pid)
      case gd.part_kind(pid)
      of TOGGLES:
        inc checked
        if on.get_or_default(m) != v.get_bool: return false
      of LISTS:
        inc checked
        if option.get_or_default(m) != v.get_str: return false
      of KNOBS:
        inc checked
        if knob.get_or_default(m, -1) != v.get_int: return false
      else: discard
  checked > 0

# --- keeping references sound ------------------------------------------------------------------

# A part, an option, a group, a page or a timer that goes away leaves what
# picked it with its pick empty, a problem to show (`problems`), never
# another in its place (which would quietly act on something else); `playable`
# leaves it out of what the pedal gets until it's picked again.

proc fix_read(d: JsonNode, r: JsonNode, key: string) =
  ## A read of a part that's gone reads nothing (its gear stays, if it's
  ## there); the page with one page stays, a problem to show.
  if not r.is_read(key) or d.read_part(r, key) != nil: return
  if is_builtin_part(r[key].get_str, r["part"].get_str): return
  if d.gear(r[key].get_str) == nil: r[key] = %""
  r["part"] = %""

proc fix_expr(d: JsonNode, x: JsonNode): JsonNode =
  ## A light's condition (or any expression of conditions: and, or, not)
  ## with whatever's gone left blank.
  if x == nil: return x
  if x.cond_kind != "": return d.fix_cond(x)
  case x.kind
  of JObject:
    for key in ["on", "option", "knob", "pad"]:
      if x.is_read(key):
        d.fix_read(x, key)
        return x
    var keys: seq[string]
    for k, _ in x.pairs: keys.add k
    for k in keys: x[k] = d.fix_expr(x[k])
  of JArray:
    for i in 0 ..< x.len: x.elems[i] = d.fix_expr(x[i])
  else: discard
  x

proc fix_step(d: JsonNode, a: JsonNode) =
  ## A step whose gear lost what it needs loses its gear; a part or an option
  ## that's gone leaves the step's part or option to pick again.
  let k = a.step_kind
  proc fix_source(v: JsonNode): JsonNode =
    ## A value reading what's gone reads nothing.
    let b = v.source_base
    for key in ["knob", "on", "option"]: d.fix_read(b, key)
    v
  if k == "if":
    a["cond"] = d.fix_cond(a{"cond"})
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
    if a{"color"}{"palette"} != nil: a["color"]["palette"] = fix_source(a["color"]["palette"])
    return
  of "clear_lights":
    if a{"switch"} != nil and a["switch"].kind != JInt: a["switch"] = fix_source(a["switch"])
    return
  else: discard
  if k == "set" and a{"value"} != nil: a["value"] = fix_source(a["value"])
  if k == "pick" and a{"option"} != nil and a["option"].kind == JObject:
    if d.read_part(a["option"], "option") == nil: a["option"] = %""
  case want(k)
  of W_NONE: discard
  of W_GROUP:
    if k in ["apply", "clear", "store"] and a{"group"} != nil:
      if a["group"].kind == JObject: d.fix_read(a["group"], "option")
      elif d.group(a["group"].get_str) == nil: a.drop "group"
  else:
    if a{"gear"} == nil: return
    let gid = a["gear"].get_str
    if is_builtin_part(gid, a{"part"}.get_str) and d.gear(gid).find_part(a["part"].get_str) == nil:
      return                                   # the page, with one page: a problem to show
    let g = d.gear(gid)
    let kind = kind_of(want(k))
    if not g.can_use(want(k), PU_SET):
      for key in ["gear", "part", "option"]: a.drop key
      return
    let p = g.find_in(kind, a{"part"}.get_str)
    if p == nil or not p.part_ok(PU_SET):
      if gid == PEDAL_ID and a{"part"}.get_str in d.kept_states_ids: return   # (put aside, not gone)
      a["part"] = %""
      if k == "pick" and a{"option"}.kind == JString: a["option"] = %""
      return
    if k == "pick" and a{"option"}.kind == JString and p.option(a["option"].get_str) == nil:
      a["option"] = %""

proc fix_knob_ref(d: JsonNode, r: JsonNode, use: PartUse): bool =
  ## A {"gear", "part"} naming a knob: none picked if it's gone (or one `use`
  ## doesn't allow); false if the gear has none.
  let g = d.gear(r{"gear"}.get_str)
  if g == nil or not g.can_use(W_KNOB, use): return false
  let k = g.knob(r{"part"}.get_str)
  if k == nil or not k.part_ok(use): r["part"] = %""
  true

proc fix_light(d: JsonNode, c: JsonNode) =
  ## A light reading what's gone reads nothing there (its If, each Else if,
  ## each option's entry, a pad's color): a problem to show, its other
  ## conditions and colors kept.
  let l = c{"light"}
  if l == nil or l.kind != JObject: return
  if l.is_read("pad"): d.fix_read(l, "pad")
  if l{"when"} != nil: l["when"] = d.fix_expr(l["when"])
  for e in l{"elif"}.get_elems:
    if e.kind == JObject and e{"when"} != nil: e["when"] = d.fix_expr(e["when"])
  if l{"by"} != nil:                         # colors and labels of options that are gone
    d.fix_read(l["by"], "option")
    let lst = d.read_part(l["by"], "option")
    if lst != nil:
      for key in ["colors", "labels"]:
        var gone: seq[string]
        for o, _ in l{key}.get_fields:
          if lst.option(o) == nil: gone.add o
        for o in gone: l[key].delete o
    for _, e in l{"colors"}.get_fields:
      if e.kind == JObject and e{"when"} != nil: e["when"] = d.fix_expr(e["when"])
      elif e.is_read("pad"): d.fix_read(e, "pad")

proc edit_knobs_targets*(d: JsonNode, c: JsonNode): seq[string]
proc default_edit_knobs*(d: JsonNode, c: JsonNode): JsonNode

proc fix_edit_knobs(d: JsonNode, c: JsonNode) =
  ## Knobs to edit that are gone, or whose gear the switch no longer acts on,
  ## go; a list left with none is the first knobs of what it acts on now
  ## (holding it still edits knobs), or, with none to edit, goes (Nothing).
  if c{"edit_knobs"}.get_elems.len == 0:
    c.drop "edit_knobs"
    return
  let gears = d.edit_knobs_targets(c)
  var keep = new_j_array()
  for e in c["edit_knobs"]:
    let gid = e{"gear"}.get_str
    let g = d.gear(gid)
    let k = g.knob(e{"part"}.get_str)
    if k != nil and not g.is_number(k) and gid in gears: keep.add e
  if keep.len == 0: keep = d.default_edit_knobs(c)
  if keep.len == 0: c.drop "edit_knobs" else: c["edit_knobs"] = keep

proc prune*(d: JsonNode) =
  ## After gear, a part, a group or a page changed or went: every reference
  ## to what's gone is left to pick again (never moved to something else).
  ## A light following its switch's first step keeps following. The pages'
  ## own switches kept under a shared one are left as they are (their states
  ## aren't the Pedal's lists till they're back: `set_shared` prunes then).
  if d{"controls"} != nil:                       # a pad played that's gone: its control too
    var keep = new_j_array()                     # (a knob or fader: with the knob it moved)
    for c in d["controls"]:
      let kind = c{"kind"}.get_str
      let pk = d.gear(c{"gear"}.get_str).part_kind(c{"part"}.get_str)
      if kind == "pad" and pk != PADS: continue
      if c.is_dial_control and pk != (case kind
                                      of "dial": DIALS
                                      of "fader": FADERS
                                      else: ENCODERS): continue
      let t = c.same_as                          # mirroring a pad that's gone: its own again
      if t != nil and t{"kind"}.get_str == "pad" and d.gear(t{"gear"}.get_str).part_kind(t{"part"}.get_str) != PADS:
        c.drop "same_as"
      if c.is_dial_control and t == nil:         # (its knobs that went: gone; turning none, it goes)
        var ks = new_j_array()
        for a in c{"on"}{"change"}.get_elems:
          if d.dial_ok(a{"gear"}.get_str, a{"part"}.get_str): ks.add a
        if ks.len == 0: continue
        c["on"]["change"] = ks
      keep.add c
    d["controls"] = keep
    keep = new_j_array()                         # mirroring a controller's control that's gone:
    for c in d["controls"]:                      # its own again (a knob, nothing: gone too)
      let t = c.same_as
      if t != nil and t{"gear"} != nil and t{"kind"}.get_str != "pad":
        var there = false
        for x in d["controls"]:
          if x.slot_of == t.same_slot and x != c: there = true
        if not there:
          c.drop "same_as"
          if c.slot_of.turns_slot: continue
      keep.add c
    d["controls"] = keep
  for _, g in d{"gear"}.get_fields:              # a refresh for pads that went: gone too
    if g{"refresh"} != nil and g{"pads"}.get_elems.len == 0: g.drop "refresh"
    if g{"pad_channel"} != nil and g{"pads"}.get_elems.len == 0: g.drop "pad_channel"
    if not g.is_controller and g{"controller"} != nil: g.drop "controller"   # (and what a controller says)
    if g.dials.len == 0 and g{"encoding"} != nil: g.drop "encoding"
  var was: seq[bool]
  let ctls = d{"controls"}.get_elems
  for c in ctls:                                # (what it follows may have just gone; no light stays none)
    was.add(c{"light"} != nil and (d.follows(c) or d.follows(c, sound = false)))
  for k, c in ctls:
    for ev in c.event_keys:
      for a in c.read_steps(ev).get_elems: d.fix_step(a)
    for a in c{"on"}{"change"}.get_elems:
      if a{"op"}.get_str == "knob" and a{"gear"} != nil and not d.fix_knob_ref(a, PU_SET):
        for key in ["gear", "part"]: a.drop key
    if c{"knob"} != nil and not d.fix_knob_ref(c["knob"], PU_OWN): c.drop "knob"
    d.fix_edit_knobs(c)
    d.fix_light(c)
    if was[k]: d.auto_light(c)
  for _, gr in d{"groups"}.get_fields:
    let sets = gr.obj("sets")
    var gone: seq[string]
    for id, s in sets.pairs:
      let g = d.gear(id)
      if g == nil or s.kind != JObject:
        gone.add id
        continue
      var drop: seq[string]
      for pid, v in s.pairs:
        let p = g.find_part(pid)
        if p.is_read_only:                       # (only read: nothing sets it)
          drop.add pid
          continue
        case g.part_kind(pid)
        of TOGGLES: (if v.kind != JBool: s[pid] = %false)
        of LISTS:                                # an option that's gone: to pick again
          if v.kind != JString: drop.add pid
          elif p.option(v.get_str) == nil: s[pid] = %""
        of KNOBS: (if v.kind != JInt: drop.add pid else: s[pid] = %v.get_int.clamp(p.knob_lo, p.knob_hi))
        of ACTIONS: (if v.kind != JBool or not v.get_bool: drop.add pid)
        else: drop.add pid
      for pid in drop: s.delete pid
    for id in gone: sets.delete id
  for (_, xs) in d.doc_lists & d.part_lists:
    for a in xs.get_elems: d.fix_step(a)
  for _, g in d{"gear"}.get_fields:
    for l in g.lists:
      if l{"start"} != nil and l.option(l["start"].get_str) == nil: l.drop "start"
    for k in g.knobs:
      if k{"start"} != nil: k["start"] = %k["start"].get_int.clamp(k.knob_lo, k.knob_hi)
  for gid in d.gear_ids:                       # an option naming a group that's gone names none
    for l in d.gear(gid).lists:
      for o in l.options:
        if o{"group"} != nil and d.group(o["group"].get_str) == nil: o.drop "group"

proc delete_gear*(d: JsonNode, id: string) =
  ## Gear goes (the Pedal stays: it's the pedal).
  if id == PEDAL_ID: return
  d{"gear"}.drop id
  d.prune

proc delete_part*(d: JsonNode, gid, pid: string) =
  d.remove_part(gid, pid)
  d.prune

proc delete_group*(d: JsonNode, id: string) =
  d{"groups"}.drop id
  d.prune

proc remove_option*(d: JsonNode, gid, lid: string, k: int) =
  ## A list's option k goes (the Pedal's keeps at least one, and its page
  ## list is its pages); what picked it has its option to pick again.
  let g = d.gear(gid)
  let l = g.list_part(lid)
  if l == nil or l.is_builtin or k < 0 or k >= l.options.len or (g.is_memory and l.options.len <= 1): return
  l["options"].elems.delete k
  if l["options"].len == 0: d.remove_part(gid, lid)
  d.prune

proc delete_timer*(d: JsonNode, id: string) =
  var keep = new_j_array()
  for t in d.timers:
    if t{"id"}.get_str != id: keep.add t
  if keep.len == 0: d.drop "timers" else: d["timers"] = keep
  d.prune

# --- pages ---------------------------------------------------------------------------------

proc states_ids(d: JsonNode): seq[(JsonNode, string)] =
  ## Each control with states, and its states list's id now.
  for c in d{"controls"}.get_elems:
    if c.has_states: result.add (c, states_list_id(c))

proc follow_states_ids(d: JsonNode, before: seq[(JsonNode, string)]) =
  ## After controls changed slot or page: what named their states (by the
  ## ids in `before`) names them where they are now.
  var moved: seq[(string, string)]
  for (c, old) in before:
    if c.has_states and states_list_id(c) != old: moved.add (old, states_list_id(c))
  for k, (old, _) in moved: d.rename_list_refs(PEDAL_ID, old, "\u0001moving" & $k)
  for k, (_, now) in moved: d.rename_list_refs(PEDAL_ID, "\u0001moving" & $k, now)

proc add_page*(d: JsonNode, owner = PEDAL_ID): string =
  ## Another page of the pedal's, of empty switches (the first time, the switches the
  ## pedal has become the first page's), or of a controller's (`owner`: its pads and
  ## knobs the same on every page until they're made otherwise).
  if not d.paged(owner):
    let first = d.ensure_pages(owner)[0]{"id"}.get_str
    if owner == PEDAL_ID:
      let before = d.states_ids
      for c in d{"controls"}.get_elems:
        if c{"kind"}.get_str == "switch": c["page"] = %first
      d.follow_states_ids(before)
  var names, ids: seq[string]
  for p in d.pages(owner):
    names.add p{"name"}.get_str
    ids.add p{"id"}.get_str
  let name = unique_name(names, "Page " & $(d.pages(owner).len + 1))
  result = slug(name)
  var n = 2
  while result in ids:
    result = slug(name) & "_" & $n
    inc n
  d.page_home(owner)["pages"].add %*{"id": result, "name": name}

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
  ## Only where the editor shows it: the pedal finds gear by its id. `to`
  ## is among the rig's own gear (the Pedal stays first).
  let ids = d.own_gear_ids
  if id == PEDAL_ID or id notin ids: return
  var keys: seq[string]
  for k, _ in d{"gear"}.fields: keys.add k
  d{"gear"}.move_field(id, keys.find(ids[to.clamp(0, ids.len - 1)]))

proc move_group*(d: JsonNode, id: string, to: int) =
  d{"groups"}.move_field(id, to)

proc move_page_to*(d: JsonNode, id: string, to: int, owner = PEDAL_ID) =
  ## Unlike gear and groups, a page's place matters: Next and Previous page
  ## go in this order.
  if d.paged(owner): d.page_home(owner)["pages"].move_item(d.page_index(id, owner), to)

proc move_page*(d: JsonNode, id: string, by: int, owner = PEDAL_ID) =
  d.move_page_to(id, d.page_index(id, owner) + by, owner)

proc mirrors_page(c: JsonNode, owner, id: string): bool =
  ## It mirrors a control of `owner`'s on its page `id` (`id` "": on any one page).
  let t = c.same_as
  t != nil and t{"page"} != nil and t.same_slot.owner_of == owner and (id == "" or t["page"].get_str == id)

proc delete_page*(d: JsonNode, id: string, owner = PEDAL_ID) =
  ## A page and its own controls go (the pedal's switches, a controller's pads and
  ## knobs), and the mirrors of one of them, which mirror nothing then. Down to one
  ## page, the owner has no pages again: its controls (the shared ones winning) are
  ## just its controls.
  if d.page_index(id, owner) < 0 or not d.paged(owner): return
  let before = d.states_ids
  var keep = new_j_array()
  for p in d.pages(owner):
    if p{"id"}.get_str != id: keep.add p
  d.page_home(owner)["pages"] = keep
  proc gone(c: JsonNode): bool = (c.owner_of == owner and c{"page"}.get_str == id) or c.mirrors_page(owner, id)
  var ctls = new_j_array()
  for c in d{"controls"}.get_elems:
    if not c.gone: ctls.add c
  d["controls"] = ctls
  if d{"editor"}{"kept"} != nil:
    var kept = new_j_array()
    for c in d["editor"]["kept"]:
      if not c.gone: kept.add c
    d["editor"]["kept"] = kept
  if d.pages(owner).len < 2:
    if owner != PEDAL_ID: d.page_home(owner).drop "pages"
    if d{"editor"}{"kept"} != nil:
      var kept = new_j_array()
      for c in d["editor"]["kept"]:
        if c.owner_of != owner: kept.add c
      d["editor"]["kept"] = kept
      if kept.len == 0: d["editor"].drop "kept"
      if d["editor"].len == 0: d.drop "editor"
    var shared: HashSet[string]
    for c in d["controls"]:
      if c{"page"} == nil and c.owner_of == owner: shared.incl $c.slot_of
    var only = new_j_array()
    for c in d["controls"]:
      if c.mirrors_page(owner, ""): c["same_as"].drop "page"
      if c{"page"} != nil and c.owner_of == owner:
        if $c.slot_of in shared: continue
        c.drop "page"
      only.add c
    d["controls"] = only
  d.follow_states_ids(before)
  d.prune

proc move_job*(d: JsonNode, frm, to: int, page = ""): bool =
  ## Switch `frm`'s job goes to switch `to`, and `to`'s (if any) to `frm`, on
  ## this page (or every page, when both are the same on every page); what
  ## names their states follows them. False when one is the same on every
  ## page and the other isn't.
  let sa = Slot(kind: "switch", index: frm)
  let sb = Slot(kind: "switch", index: to)
  if frm == to or (d.paged and d.shared(sa) != d.shared(sb)): return false
  let a = d.control(sa, page)
  let b = d.control(sb, page)
  if a == nil and b == nil: return false
  let ida = if a != nil and a.has_states: states_list_id(a) else: ""
  let idb = if b != nil and b.has_states: states_list_id(b) else: ""
  if a != nil: a["index"] = %to
  if b != nil: b["index"] = %frm
  const MOVING = "\u0001moving"
  if ida != "": d.rename_list_refs(PEDAL_ID, ida, MOVING)
  if idb != "": d.rename_list_refs(PEDAL_ID, idb, states_list_id(b))
  if ida != "": d.rename_list_refs(PEDAL_ID, MOVING, states_list_id(a))
  true

proc set_shared*(d: JsonNode, s: Slot, page: string, on: bool) =
  ## Make a switch (or a controller's pad, knob, fader or encoder) the same on every
  ## page (from this page's), or give each page its own again: what it had before it was
  ## made the same (kept meanwhile), else a copy of this page's (as the pedal's menu does).
  ## What names the control's states follows it, and what mirrors it: the one on
  ## `page` made its own on each, nothing (it's one) made the same.
  if not d.paged(s.owner_of) or s.kind notin ["switch", "pad", "dial", "fader", "encoder"] or (s.kind == "encoder" and s.pad == ""):
    return
  if (if s.kind == "switch": d.shared(s) == on else: d.own_on_pages(s) != on): return
  for f in d.followers(s):
    if on: f["same_as"].drop "page"
    elif f["same_as"]{"page"} == nil: f["same_as"]["page"] = %page
  let before = d.control(s, page)
  let old_id = if before != nil and before.has_states: states_list_id(before) else: ""
  let kept = d.obj("editor").arr("kept")
  proc same_place(a, b: JsonNode): bool = a.slot_of == b.slot_of and a{"page"}.get_str == b{"page"}.get_str
  var ctls = new_j_array()
  if on:
    var mine: JsonNode = nil
    for c in d{"controls"}.get_elems:
      if c.slot_of == s:
        if c{"page"}.get_str == page: mine = c
        else:                                   # (one kept for its page already: this one's newer)
          kept.elems.keep_it_if(not it.same_place(c))
          kept.add c
      else: ctls.add c
    if mine == nil:
      mine = %*{"kind": s.kind}
      if s.pad != "":
        let k = s.pad.find('/')
        mine["gear"] = %s.pad[0 ..< k]
        mine["part"] = %s.pad[k + 1 .. ^1]
      else: mine["index"] = %s.index
    mine.drop "page"
    ctls.add mine
  else:
    for c in d{"controls"}.get_elems:
      if c.slot_of == s and c{"page"} == nil: c["page"] = %page
      ctls.add c
    var still = new_j_array()
    for c in kept:
      if c.slot_of != s: still.add c
      elif c{"page"}.get_str != page and d.page_index(c{"page"}.get_str, s.owner_of) >= 0 and
           not ctls.get_elems.any_it(it.same_place(c)): ctls.add c
    if before != nil:                           # the other pages: a copy of this one (as the pedal's menu does)
      for pg in d.pages(s.owner_of):
        let id = pg{"id"}.get_str
        if id == page or ctls.get_elems.any_it(it.slot_of == s and it{"page"}.get_str == id): continue
        let x = before.copy
        x["page"] = %id
        ctls.add x
    d["editor"]["kept"] = still
  d["controls"] = ctls
  if not on:
    # A mirror of one that's its own on each page of the same owner's, on whatever page that's
    # on: each page's now mirrors that page's (as it did; a mirror on a page is of one page's).
    for c in ctls:
      let t = c.same_as
      if c.slot_of == s and c{"page"} != nil and t != nil and t{"page"} == nil and
         t.same_slot.owner_of == s.owner_of and d.own_on_pages(t.same_slot):
        t["page"] = c["page"]
  d.tidy_kept
  if old_id != "": d.rename_list_refs(PEDAL_ID, old_id, states_list_id(before))
  if not on: d.prune                            # the pages' own, back: what they use that went meanwhile

proc goes_elsewhere*(d: JsonNode, page: string): bool =
  ## Some control on this page leaves it.
  if not d.paged: return true
  for c in d{"controls"}.get_elems:
    if c.slot_of.kind == "encoder" and c{"turn"}.get_str == "page": return true
    if c{"page"} != nil and c["page"].get_str != page: continue
    var lists: seq[JsonNode]                    # (every list of its steps: held, double-tap, its states' too)
    for ev in c.event_keys: lists.add c.read_steps(ev)
    for x in c{"states"}.get_elems: lists.add x{"do"}
    for l in lists:
      for a in l.all_steps:
        if a.step_kind in ["pick", "next", "prev"] and a.subject == (PEDAL_ID, PEDAL_PAGE): return true
        if a.step_kind == "apply" and d.group(a{"group"}.get_str){"sets"}{PEDAL_ID}{PEDAL_PAGE} != nil: return true
  false

# --- hold to edit ------------------------------------------------------------------------------

proc edit_knobs_targets*(d: JsonNode, c: JsonNode): seq[string] =
  ## The gear whose knobs holding a switch can edit: what its steps (its
  ## states' too) act on, but the Pedal; then what the parts they set do in
  ## their own steps (an option's When chosen, a toggle's When it turns on
  ## or off: picking the Pedal's amp list turns on an amp block).
  proc note(r: var seq[string], id: string) =
    if d.gear(id) != nil and not d.gear(id).is_memory and id notin r: r.add id
  for (what, id) in c.control_targets:
    if what == "gear": result.note id
  for (gid, pid) in c.subjects_of:
    let g = d.gear(gid)
    var lists: seq[JsonNode]
    let l = g.list_part(pid)
    if l != nil:
      for o in l.options: lists.add o{"do"}
    let t = g.toggle_part(pid)
    if t != nil:
      for k in ["do_on", "do_off"]: lists.add t{k}
    for xs in lists:
      for a in xs.get_elems:
        for (what, id) in a.step_targets:
          if what == "gear": result.note id

proc checks_held*(c: JsonNode): bool =
  ## Its steps check how long it's been held ("It's been held at least": Tap or hold's).
  for ev in c.event_keys:
    for a in c.read_steps(ev).all_steps:
      if a.step_kind == "if" and a{"cond"}.cond_kind == "held": return true

proc hold_used*(c: JsonNode): string =
  ## What holding the switch does already, so it doesn't edit knobs:
  ## "held" (When held steps), "momentary" (its second state while held),
  ## "checks" (steps checking how long it's held: Tap or hold), "hold" (hold
  ## steps, from a file: the editor writes none), else "".
  if c == nil: ""
  elif c{"on"}{"held"}.get_elems.len > 0: "held"
  elif c{"on"}{"hold"}.get_elems.len > 0: "hold"
  elif c.states_mode == "momentary": "momentary"
  elif c.checks_held: "checks"
  else: ""

proc default_edit_knobs*(d: JsonNode, c: JsonNode): JsonNode =
  ## The first three knobs of the first gear the switch acts on that has
  ## any, and sends (none if holding it does something else: `hold_used`).
  result = new_j_array()
  if c.hold_used != "": return
  for id in d.edit_knobs_targets(c):
    let g = d.gear(id)
    var sent: seq[JsonNode]
    for k in g.knobs:
      if not g.is_number(k): sent.add k
    if sent.len == 0: continue
    for k in sent:
      if result.len < 3: result.add %*{"gear": id, "part": k.part_id}
    return

proc edit_knobs*(d: JsonNode, c: JsonNode): JsonNode =
  ## The knobs holding the switch edits ("Holding it: Edits its knobs"): its own
  ## list (those of gear it still acts on; none of those left: the default
  ## for what it acts on now), else none.
  let own = c{"edit_knobs"}
  if own == nil or own.kind != JArray or own.len == 0 or c.hold_used != "": return new_j_array()
  let gears = d.edit_knobs_targets(c)
  if own.get_elems.all_it(it{"gear"}.get_str in gears): return own
  result = new_j_array()
  for e in own:
    if e{"gear"}.get_str in gears: result.add e
  if result.len == 0: result = d.default_edit_knobs(c)

# --- what the pedal gets, and what's wrong ------------------------------------------------------

proc runnable(d: JsonNode, xs: JsonNode, own = false): JsonNode =
  ## The steps that can run: unfinished ones left out, in branches too
  ## (`own`: a gear's part's own, see `step_missing`).
  result = new_j_array()
  for a in xs.get_elems:
    if d.step_missing(a, own) != "": continue
    # an unfinished Else if is left out: what's after it in the chain takes its place
    var x = a.else_if
    while x != nil and d.step_missing(x, own) != "":
      a["else"] = x{"else"}
      if a["else"] == nil: a.delete "else"
      x = a.else_if
    for (k, b) in a.branches: a.branch(k).elems = d.runnable(b, own).elems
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
  for (root, _) in doc.part_lists:                   # a part's own steps
    let (o, key) = d.part_steps_at(root)
    let keep = d.runnable(o[key], d.own_channel(root) > 0)
    if keep.len == 0: o.drop key else: o[key] = keep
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
  for c in d{"controls"}.get_elems:
    let following = c{"light"} != nil and d.follows(c)   # (no light stays dark)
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
          let k = d.gear(a{"gear"}.get_str).knob(a{"part"}.get_str)
          if a{"op"}.get_str != "knob" or (k != nil and not k.is_read_only): keep.add a
        c["on"]["change"] = keep
      var empty: seq[string]
      for ev, xs in c["on"].pairs:
        if xs.kind == JArray and xs.len == 0: empty.add ev
      for ev in empty: c["on"].delete ev
      if c["on"].len == 0: c.drop "on"
    if c{"kind"}.get_str == "encoder" and c{"turn"}.get_str == "midi" and
       (c{"knob"} == nil or d.gear(c["knob"]{"gear"}.get_str).knob(c["knob"]{"part"}.get_str) == nil or
        is_builtin_part(c["knob"]{"gear"}.get_str, c["knob"]{"part"}.get_str)): c.drop "turn"
    if c.switch_like:
      if c{"kind"}.get_str == "switch":
        let ek = if c.hold_used != "": new_j_array() else: doc.edit_knobs(c)
        if ek.len > 0: c["edit_knobs"] = ek
        else: c.drop "edit_knobs"
      if following: d.auto_light(c)   # a light following a step left out: lit while pressed
      elif c{"light"} != nil and not d.light_sound(c["light"]):  # one reading what isn't there yet
        c["light"] = lit_while(%"down", light_colors(c))
      elif c{"light"}{"elif"} != nil:          # an Else if not finished: left out
        var keep = new_j_array()
        for e in c["light"]["elif"]:
          if e{"when"} != nil and d.light_sound(e["when"]): keep.add e
        if keep.len > 0: c["light"]["elif"] = keep else: c["light"].delete "elif"
      elif c{"light"}{"colors"} != nil:       # an option whose condition isn't finished: dark
        var gone: seq[string]
        for o, e in c["light"]["colors"].pairs:
          if not d.by_entry_sound(e): gone.add o
        for o in gone: c["light"]["colors"].delete o
  for _, gr in d{"groups"}.get_fields:          # an option to pick again: left as it is
    for gid, s in gr{"sets"}.get_fields:
      let g = d.gear(gid)
      var gone: seq[string]
      for pid, v in s.get_fields:
        let l = g.list_part(pid)
        if l != nil and v.kind == JString and l.option(v.get_str) == nil: gone.add pid
      for pid in gone: s.delete pid
  d

proc describe*(d: JsonNode, c: JsonNode): string =
  ## "switch 3", "exp 1", "encoder" (and "@page" with several pages).
  let s = c.slot_of
  result = case s.kind
    of "switch": "switch " & $s.index
    of "expression": "exp " & $s.index
    of "pad": "pad " & s.pad
    of "dial", "fader": "dial " & s.pad
    of "encoder": (if s.pad != "": "dial " & s.pad else: "encoder")
    else: "encoder"
  if d.paged(c.owner_of) and c{"page"} != nil: result &= "@" & c["page"].get_str

proc step_problems(d: JsonNode, xs: JsonNode, what, prefix: string, acc: var seq[Problem], own = false) =
  ## Unfinished steps, in branches too: "Step 2, Then step 1 has no gear picked."
  for k, a in xs.get_elems:
    let here = prefix & (if prefix == "": "Step " else: " step ") & $(k + 1)
    let m = d.step_missing(a, own)
    if m != "": acc.add Problem(what: what, text: here & " " & m & ".")
    if a.step_kind == "if":                   # Then, each Else if (its condition, its steps), Otherwise
      d.step_problems(a{"then"}, what, here & ", Then", acc, own)
      for n, x in a.elifs:
        let name = here & ", Else if " & $(n + 1)
        let m = d.cond_missing(x{"cond"})
        if m != "": acc.add Problem(what: what, text: name & " " & m & ".")
        d.step_problems(x{"then"}, what, name, acc, own)
      d.step_problems(a.last_link{"else"}, what, here & ", Otherwise", acc, own)
    else:
      for (key, b) in a.branches:
        d.step_problems(b, what, here & ", " & d.branch_name(a, key), acc, own)

proc knob_label*(name: string, label_chars: int): string =
  ## A knob's name as its switch shows it while editing: capitals, as much as
  ## fits (counted in characters; the pedal measures the text, so a wide
  ## name may come out a little shorter there).
  fit_name(name, label_chars, proc (s: string): int = s.len)

proc edit_knob_names*(d: JsonNode, c: JsonNode): seq[string] =
  ## The names of the knobs holding the switch edits, in order.
  for e in d.edit_knobs(c):
    let g = d.gear(e{"gear"}.get_str)
    result.add g.knob(e{"part"}.get_str).name_of(e{"part"}.get_str("?"))

proc edit_places*(d: JsonNode, c: JsonNode): ((int, int), seq[int]) =
  ## Where the rig puts the arrows and each knob's switch while holding the
  ## switch edits them (0-based; -1: the board's place, `arranged`).
  let a = c{"edit_arrows"}
  result[0] = if a.get_elems.len == 2: (a[0].get_int(0) - 1, a[1].get_int(0) - 1) else: (-1, -1)
  for e in d.edit_knobs(c).get_elems: result[1].add e{"switch"}.get_int(0) - 1

proc edit_knob_rgbs*(d: JsonNode, c: JsonNode): seq[int] =
  ## Each knob's color while holding the switch edits them, 0xRRGGBB: its own (a
  ## palette color), else its place's (`knob_rgb`), as the pedal has it.
  for k, e in d.edit_knobs(c).get_elems:
    let n = e{"color"}.get_int(0)
    if n > 0:
      let h = d.palette_of.hue(n)
      result.add (int(h.r) shl 16) or (int(h.g) shl 8) or int(h.b)
    else: result.add knob_rgb(k)

proc auto_knob_shorts*(d: JsonNode, c: JsonNode): seq[string] =
  ## What each knob's switch says while holding the switch edits them, unless it's
  ## named: the knob's name without the words they all start or end with (`knob_shorts`).
  knob_shorts(d.edit_knob_names(c))

proc edit_knob_shorts*(d: JsonNode, c: JsonNode): seq[string] =
  ## What each knob's switch says: the name the switch gives it ("label"), else
  ## the automatic one.
  let auto = d.auto_knob_shorts(c)
  for k, e in d.edit_knobs(c).get_elems:
    let own = e{"label"}.get_str.strip
    result.add (if own != "": own else: auto[k])

proc step_colors(xs: JsonNode): seq[int] =
  ## The palette numbers Set a light steps use (in branches too).
  for a in xs.all_steps:
    if a.step_kind == "light" and a{"color"} != nil and a["color"].kind == JInt: result.add a["color"].get_int

proc color_uses*(d: JsonNode, index: int): seq[string] =
  ## What uses a palette color, as the editor says it: "switch 3" (its
  ## light, its states' colors, the knobs it edits, its Set a light steps;
  ## a page's own kept under a shared one too), "the rig's own steps",
  ## "When Preset: Clean is chosen".
  proc note(r: var seq[string], w: string) =
    if w notin r: r.add w
  for c in d.all_controls:
    var xs = c.control_colors
    for ev in c.event_keys: xs.add step_colors(c.read_steps(ev))
    for x in c{"states"}.get_elems: xs.add step_colors(x{"do"})
    if index in xs:
      var w = d.describe(c).split('@')[0]
      let o = c.owner_of
      if d.paged(o) and c{"page"} != nil:
        let pg = c["page"].get_str
        w &= " on " & (let k = d.page_index(pg, o); if k >= 0: d.pages(o)[k].name_of(pg) else: pg)
      result.note w
  for (key, xs) in d.doc_lists:
    if index in step_colors(xs):
      result.note(if key.starts_with("timer:"): "timer " & d.timer(key[6 .. ^1]).name_of(key[6 .. ^1])
                  else: "the rig's own steps")
  for (root, xs) in d.part_lists:
    if index in step_colors(xs): result.note d.part_steps_words(root)[1]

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
  for (root, xs) in d.part_lists:
    let (what, words) = d.part_steps_words(root)
    d.step_problems(xs, what, words & ",", result, d.own_channel(root) > 0)
  let loop = find_loop(d)
  if loop.len > 0:                        # where it starts: its gear, the switch whose states, the Pedal
    let n = loop[0]
    var what = if n.gear == PEDAL_ID: "rig" else: "gear " & n.gear
    let sc = if n.gear == PEDAL_ID: d.states_control(n.part) else: nil
    if sc != nil: what = d.describe(sc)
    result.add Problem(what: what, text: loop_text(d, loop), blocks: true)
  for gid in d.own_gear_ids:              # gear's lists and knobs send (what's only remembered is the Pedal's)
    let g = d.gear(gid)
    let pcs = g.lists.filter_it(it.option_send == "pc")
    if pcs.len > 1 and g{"follows"}.get_bool(false):
      result.add Problem(what: "gear " & gid, blocks: true, text: g.name_of(gid) & " follows what it sends, and " &
        pcs.map_it(it.name_of(it.part_id)).join(" and ") & " both pick by program change, so it can't tell them " &
        "apart: make all but one pick by CC.")
    for l in g.lists:
      if l{"send"} == nil and not l.is_builtin and l.options.all_it(it{"send"}.get_elems.len == 0):
        result.add Problem(what: "gear " & gid, text: g.name_of(gid) & "'s " & l.name_of(l.part_id) &
          " sends nothing: pick how it sends, or make it one of the Pedal's lists (a list the rig only remembers).")
    for k in g.knobs:
      if k{"cc"} == nil:
        result.add Problem(what: "gear " & gid, text: g.name_of(gid) & "'s " & k.name_of(k.part_id) &
          " has no CC: give it one, or make it one of the Pedal's numbers (a number the rig only remembers).")
  for h in d{"on_midi"}.get_elems:
    d.step_problems(h{"cases"}{0}{"do"}, "hears", hears_text(h) & ",", result)
  for c in d{"controls"}.get_elems:
    let what = d.describe(c)
    if label_chars > 0 and c{"kind"}.get_str != "pad" and c{"label"}.get_str.len > label_chars:
      result.add Problem(what: what, text: "Its label is longer than the pedal shows (" & $label_chars & " characters).")
    if label_chars > 0 and c{"kind"}.get_str == "switch":
      let names = d.edit_knob_names(c)
      let shorts = d.edit_knob_shorts(c)
      if names.len >= 2:                       # a switch per knob, labeled with its name
        block same:
          for a in 0 ..< names.len:
            for b in a + 1 ..< names.len:
              let la = knob_label(shorts[a], label_chars)
              if la == knob_label(shorts[b], label_chars):
                result.add Problem(what: what, text: "Holding it, " & names[a] & " and " & names[b] &
                  " both show as " & la & " on the pedal: give one a name of its own under Holding it.")
                break same
    d.step_problems(c{"on"}{"press"}, what, "", result)
    d.step_problems(c{"on"}{"release"}, what, "When let go,", result)
    d.step_problems(c{"on"}{"doubletap"}, what, "When double-tapped,", result)
    for k, h in c{"on"}{"held"}.get_elems:
      d.step_problems(h{"do"}, what, "When held for " & secs_text(d.held_ms(c, k)) & ",", result)
    if c{"kind"}.get_str == "switch" and c{"edit_knobs"}.get_elems.len > 0:   # (from a file: the editor makes one)
      case c.hold_used
      of "held":
        result.add Problem(what: what, text: "Holding it does its When held steps and edits its knobs too: pick one under Holding it.")
      of "momentary":
        result.add Problem(what: what, text: "Holding it keeps it in its second state, so it can't edit knobs too: " &
                           "untick its knobs, or untick Back to " & c["states"][0].name_of("the first") & " when let go.")
      of "checks":
        result.add Problem(what: what, text: "Its steps check how long it's held, so holding it can't edit knobs too: untick its knobs.")
      of "hold":
        result.add Problem(what: what, text: "Holding it does its hold steps and edits its knobs too: pick one under Holding it.")
      else: discard
    for a in c{"on"}{"change"}.get_elems:
      let k = d.gear(a{"gear"}.get_str).knob(a{"part"}.get_str)
      if a{"op"}.get_str == "knob" and k == nil:
        result.add Problem(what: what, text: "Moving it has no knob to turn.")
      elif a{"op"}.get_str == "knob" and k.is_read_only:
        result.add Problem(what: what, text: "Moving it sets " & d.ref_text(a["gear"].get_str, a["part"].get_str) & ", which is only read.")
    if c{"turn"}.get_str == "midi":
      let kn = c{"knob"}
      let g = d.gear(kn{"gear"}.get_str)
      let k = g.knob(kn{"part"}.get_str)
      if k == nil: result.add Problem(what: what, text: "Turning it has no knob to turn.")
      elif k.is_builtin: result.add Problem(what: what, text: "Turning it can't set the pedal's own " & k.part_id &
                                            ": its Brightness use does that.")
      elif g.is_number(k) and c{"relative"}.get_bool(false):
        result.add Problem(what: what, text: "Turning it steps a number the pedal only remembers, which can't be relative.")
      elif c{"range"} != nil and (c["range"]{0}.get_int < k.knob_lo or c["range"]{1}.get_int > k.knob_hi):
        result.add Problem(what: what, text: "Its range goes past the knob's (" & $k.knob_lo & "–" & $k.knob_hi & ").")
    if c{"kind"}.get_str == "expression":
      for a in c{"on"}{"change"}.get_elems:
        let k = d.gear(a{"gear"}.get_str).knob(a{"part"}.get_str)
        if k != nil and c{"range"} != nil and (c["range"]{0}.get_int < k.knob_lo or c["range"]{1}.get_int > k.knob_hi):
          result.add Problem(what: what, text: "Its range goes past " & d.ref_text(a["gear"].get_str, a["part"].get_str) &
                             "'s (" & $k.knob_lo & "–" & $k.knob_hi & ").")
  for c in d{"controls"}.get_elems:
    let l = c{"light"}
    if l == nil or l.kind != JObject: continue
    if l{"when"} != nil and l["when"].cond_kind != "":
      let m = d.cond_missing(l["when"])
      if m != "": result.add Problem(what: d.describe(c), text: "Its light " & m & ".")
    elif l{"when"} != nil and not d.light_sound(l["when"]):
      result.add Problem(what: d.describe(c), text: "Its light reads something that's gone: pick what it's lit by again.")
    if l.is_read("pad") and d.read_part(l, "pad") == nil:
      result.add Problem(what: d.describe(c), text: "Its light shows a pad's color, and has no pad picked.")
    for n, e in l{"elif"}.get_elems:
      if e{"when"}.cond_kind != "":
        let m = d.cond_missing(e["when"])
        if m != "": result.add Problem(what: d.describe(c), text: "Its light, Else if " & $(n + 1) & ", " & m & ".")
    if l{"by"} != nil:
      let lst = d.read_part(l["by"], "option")
      if lst == nil: result.add Problem(what: d.describe(c), text: "Its light depends on no gear with options.")
      for o, e in l{"colors"}.get_fields:
        if e.kind == JObject and e{"when"} != nil:
          let m = d.cond_missing(e{"when"})
          if m != "": result.add Problem(what: d.describe(c),
                                         text: "Its light, on " & lst.option(o).name_of(o) & ", " & m & ".")
        elif e.is_read("pad") and d.read_part(e, "pad") == nil:
          result.add Problem(what: d.describe(c), text: "Its light, on " & lst.option(o).name_of(o) & ", has no pad picked.")
  for id, gr in d{"groups"}.get_fields:
    for gid, s in gr{"sets"}.get_fields:
      let g = d.gear(gid)
      for pid, v in s.get_fields:
        let l = g.list_part(pid)
        if l != nil and v.kind == JString and l.option(v.get_str) == nil:
          let what = if is_builtin_part(gid, pid): "the page" else: d.ref_text(gid, pid)
          result.add Problem(what: "group " & id, text: gr.name_of(id) & " sets " & what &
                             " to an option that's gone: pick one, or Leave.")
  let n = d.colors
  for c in d{"controls"}.get_elems:
    var xs: seq[int]
    light_numbers(c{"light"}, xs)
    for x in xs:
      if x > n:
        result.add Problem(what: d.describe(c), text: "Its light uses color " & $x & ", which the palette doesn't have.")
        break
    for x in c{"states"}.get_elems:
      if x{"color"}.get_int(0) > n:
        result.add Problem(what: d.describe(c), text: "Its state " & x.name_of(x{"id"}.get_str) & " uses color " &
                           $x["color"].get_int & ", which the palette doesn't have.")
    for e in c{"edit_knobs"}.get_elems:
      if e{"color"}.get_int(0) > n:
        result.add Problem(what: d.describe(c), text: "Holding it, " & d.ref_text(e{"gear"}.get_str, e{"part"}.get_str) &
                           " is color " & $e["color"].get_int & ", which the palette doesn't have.")
  for id, gr in d{"groups"}.get_fields:        # one at a time, setting two toggles on
    if not gr.is_exclusive: continue
    var ons: seq[string]
    for gid, s in gr{"sets"}.get_fields:
      let g = d.gear(gid)
      for pid, v in s.get_fields:
        if g != nil and g.toggle_part(pid) != nil and v == %true: ons.add d.ref_text(gid, pid)
    if ons.len >= 2:
      result.add Problem(what: "group " & id, text: gr.name_of(id) & " is one at a time, but turns on " &
                         ons[0 ..< ^1].join(", ") & " and " & ons[^1] & ": only the last stays on.")
  for p in d.pages:
    if not d.goes_elsewhere(p{"id"}.get_str):
      result.add Problem(what: "page " & p{"id"}.get_str,
                         text: "No switch on " & p.name_of("this page") & " goes to another page.")

# --- patterns: conveniences that write ordinary steps --------------------------------------------

proc while_held_step(c: JsonNode): JsonNode =
  ## The When let go step "Keeps it only while held" writes: if held at least
  ## the hold time, back (its first step again, or its previous state); nil
  ## if it has nothing to go back with.
  if c == nil: return nil
  if c.has_states:
    if c{"on"}{"press"}{0} != c.next_own: return nil
    return %*{"op": "if", "cond": {"held": true},
              "then": [{"op": "prev", "gear": PEDAL_ID, "part": states_list_id(c)}]}
  let p = c{"on"}{"press"}{0}
  if p == nil or p.step_kind != "toggle": return nil
  %*{"op": "if", "cond": {"held": true}, "then": [p]}

proc is_tap_or_hold*(c: JsonNode): bool =
  ## Its steps start with the ones "Keeps it only while held" writes.
  let w = c.while_held_step
  w != nil and c{"on"}{"release"}{0} == w

proc untap_or_hold*(c: JsonNode) =
  ## "Keeps it only while held"'s When let go step goes (its others stay).
  if not c.is_tap_or_hold: return
  c["on"]["release"].elems.delete 0
  if c["on"]["release"].len == 0: c["on"].drop "release"

proc tap_or_hold*(d: JsonNode, c: JsonNode): bool =
  ## "Keeps it only while held": a tap turns it on and off (or to its next
  ## state); held past the rig's hold time, only while held. Acting on gear,
  ## writes When pressed: turn on and off first (its other steps after); with
  ## states, its press already goes to the next. Then When let go: if held at
  ## least the hold time, back again, before its own. False if it has nothing
  ## to turn on and off (acting on gear, a first step that turns something on
  ## or off). Holding it then does nothing else: a list of knobs goes.
  if not c.has_states:
    let a = c{"on"}{"press"}{0}
    if a == nil or a.step_kind notin ["toggle", "on", "off"]: return false
    let (g, p) = a.subject
    if g == "": return false
    c.untap_or_hold
    c.obj("on")["press"].elems[0] = on_part("toggle", g, p)
  else:
    if c{"on"}{"press"}{0} != c.next_own: return false
    c.untap_or_hold
  var rel = %*[c.while_held_step]
  for x in c["on"]{"release"}.get_elems: rel.add x
  c["on"]["release"] = rel
  c.drop "edit_knobs"
  true

proc holding*(c: JsonNode): string =
  ## What holding it does (ADVANCED-EDITOR.md, "Holding a switch"): "knobs"
  ## (edits its knobs), "steps" (its own When held steps, or hold steps from a
  ## file), "while_held" (keeps it only while held), "momentary" (Back to the
  ## first when let go: a press option, so no choice), else "" (nothing: a hold
  ## is a press).
  if c == nil: ""
  elif c.states_mode == "momentary": "momentary"
  elif c{"on"}{"held"}.get_elems.len > 0 or c{"on"}{"hold"}.get_elems.len > 0: "steps"
  elif c.is_tap_or_hold: "while_held"
  elif c{"edit_knobs"}.get_elems.len > 0: "knobs"
  else: ""

proc set_holding*(d: JsonNode, c: JsonNode, what: string): bool =
  ## Holding it does `what` (`holding`'s words, but "momentary"), and nothing
  ## else: the others' steps or knobs go. False (nothing changed) if it can't:
  ## "knobs" with no knobs to edit, "while_held" with nothing to turn on and off.
  if c.holding == what and what != "": return true
  let t = c.copy
  t.untap_or_hold
  if t{"on"} != nil: (t["on"].drop "held"; t["on"].drop "hold")
  t.drop "edit_knobs"
  case what
  of "knobs":
    let ks = d.default_edit_knobs(t)
    if ks.len == 0: return false
    t["edit_knobs"] = ks
  of "steps": d.add_held(t)
  of "while_held":
    if not d.tap_or_hold(t): return false
  else: discard
  if t{"on"} != nil and t["on"].len == 0: t.drop "on"
  c.fields = t.fields
  true

proc set_mode*(d: JsonNode, c: JsonNode, mode: string) =
  ## How a press works: "toggle" (Acts on gear: its steps), "states"
  ## (Remembers its own state), "momentary" (states, Back to the first when
  ## let go). What holding it does stays where it can: Keeps it only while held
  ## is written again for the new mode; momentary has no Holding it (it goes).
  let h = c.holding
  c.untap_or_hold
  case mode
  of "toggle": (if c.has_states: d.from_states(c))
  of "states", "momentary": d.to_states(c, mode == "momentary")
  else: discard
  if mode == "momentary": discard d.set_holding(c, "")
  elif h == "while_held": discard d.tap_or_hold(c)

proc acts_on*(c: JsonNode): seq[(string, string)] =
  ## The gear's parts a control's steps act on (each once): every list, its
  ## states' and a jack's moving; not its own states (how a press steps
  ## through them).
  if c == nil: return
  var lists: seq[JsonNode]
  for ev in c.event_keys: lists.add c.read_steps(ev)
  for x in c{"states"}.get_elems: lists.add x{"do"}
  lists.add c{"on"}{"change"}
  let own = if c.has_states: states_list_id(c) else: ""
  for l in lists:
    for a in l.all_steps:
      let s = a.subject
      if s[0] != "" and s != (PEDAL_ID, own) and s notin result: result.add s

proc lost_words*(d: JsonNode, before, after: JsonNode): string =
  ## What a change of mode dropped, for the toast saying so ("" for nothing):
  ## "FX Mix and Amp".
  var gone: seq[string]
  let now = after.acts_on
  for (g, p) in before.acts_on:
    if (g, p) notin now:
      let w = d.ref_text(g, p)
      if w notin gone: gone.add w
  if gone.len == 0: return ""
  if gone.len == 1: gone[0] else: gone[0 ..< ^1].join(", ") & " and " & gone[^1]

proc doc_uses*(d: JsonNode, what, id: string): seq[string] =
  ## The rig's own lists that use gear, a group or a timer: "start",
  ## "touched", "power_changed", "timer:<id>", "hears:<n>".
  for (key, xs) in d.doc_lists:
    block found:
      for a in xs.get_elems:
        if (what, id) in a.step_targets:
          result.add key
          break found

