## Gear's parts (dsl/SCHEMA-V1.md §2): what a gear can do, each with an id.
## A gear has any number of each kind: `toggles` (on and off), `lists` (one
## of several options), `knobs` (a number), `actions` (messages with
## nothing remembered) and `pads` (Akai-style pads: a note pressed and let
## go, colored by the host, PADS.md). Part ids are unique within a gear
## across all five kinds, so a group's settings and the pedal's memory names (`<gear>.<part>`)
## need nothing more. The Pedal (`pedal`) is gear too, with no MIDI channel:
## its built-in parts are the pedal's own values (the page, the brightness,
## the battery, power), and the owner's own memories are its other toggles,
## lists and knobs, which send nothing and are only remembered. Every other
## gear has a channel. On any gear, a part with no message is only
## remembered, and a knob with no CC is a plain number (`is_number`).
##
## Shared by the lowering (v1.nim), split / merge (document.nim) and the
## editor (std/json only, so it builds for the browser too).

import std/[json, tables, strutils]

const
  TOGGLES* = "toggles"
  LISTS* = "lists"
  KNOBS* = "knobs"
  ACTIONS* = "actions"
  PADS* = "pads"               ## a pad: {id, name, note}; pressed it sends its note on (127),
                               ## let go its note off, on the gear's channel; the host colors
                               ## it with a note on its note (PADS.md)
  DIALS* = "dials"             ## a controller's endless knob: {id, name, cc}; turned, it moves the
                               ## gear knob its `dial` control names (CONTROLLERS.md)
  FADERS* = "faders"           ## a controller's fader: {id, name, cc}, the same with soft takeover
  ENCODERS* = "encoders"       ## a controller's encoder: {id, name, cc, push_cc}; its turns relative
                               ## (offset 64), its push 127 / 0 (CONTROLLERS.md)
  PART_KINDS* = [TOGGLES, LISTS, KNOBS, ACTIONS, PADS, DIALS, FADERS, ENCODERS]
  DIALECTS* = ["akai", "minilab3"]
    ## A controller's `controller`: what it speaks (CONTROLLERS.md). Akai's pad
    ## colors (the default), or an Arturia MiniLab 3's (DAW mode).
  ENCODINGS* = ["absolute", "relative", "twos_complement"]
    ## A controller's `encoding`: how its dials send a turn (CONTROLLERS.md).
  AKAI_PADS_NAME* = "Akai pads"  ## the gear `merge` makes for a pad record, and Known gear's
  AKAI_PADS_CHANNEL* = 10      ## the MPK's pads' channel
  AKAI_FIRST_NOTE* = 36        ## A1 (bank A 36..43, bank B 44..51)
  PAD_COLOR_NAMES* = [("red", "Red", 5), ("orange", "Orange", 9), ("yellow", "Yellow", 13),
                       ("green", "Green", 21), ("teal", "Teal", 33), ("blue", "Blue", 45),
                       ("purple", "Purple", 49), ("pink", "Pink", 53), ("white", "White", 3)]
    ## Akai palette entries a condition names (PADS.md): each the palette's
    ## pure hue at full brightness.
  DEFAULT_TOGGLE* = "on"       ## the first toggle's id: `<gear>.on`, as it always was
  DEFAULT_LIST* = "option"     ## a first list's id when nothing better fits
  RESERVED_GEAR_IDS* = ["pedal", "doc", "sw1", "sw2", "sw3", "sw4", "sw5", "sw6", "sw7", "sw8",
                      "sw9", "sw10", "exp1", "exp2", "enc", "push"]
    ## Gear ids the pedal's own memories start with (`pedal.page`,
    ## `<control>.pressed_on`), so no gear can have them (`pedal` is the Pedal's).
  KNOB_LO* = 0
  KNOB_HI* = 127
  MEMORY_LO* = -32767          ## a number's widest range (a knob with no CC)
  MEMORY_HI* = 32767
  PEDAL_ID* = "pedal"          ## the Pedal: the pedal itself as gear
  PEDAL_NAME* = "Pedal"
  PEDAL_PAGE* = "page"         ## its built-in parts: the page (a list of the pages),
  PEDAL_BRIGHTNESS* = "brightness" ## the brightness it shows (a knob, 0..100),
  PEDAL_BATTERY* = "battery"   ## the battery's charge (0..100, read only),
  PEDAL_POWER* = "power"       ## on power (read only),
  PEDAL_HAS_BATTERY* = "has_battery" ## it has a battery (read only),
  PEDAL_TUNER* = "tuner"       ## its tuner's up (a toggle: TUNER.md)
  BUILTIN_PARTS* = [PEDAL_PAGE, PEDAL_BRIGHTNESS, PEDAL_BATTERY, PEDAL_POWER, PEDAL_HAS_BATTERY, PEDAL_TUNER]
  READ_ONLY_PARTS* = [PEDAL_BATTERY, PEDAL_POWER, PEDAL_HAS_BATTERY]

proc is_memory*(g: JsonNode): bool =
  ## Gear with no MIDI channel: the Pedal (no other gear may lack one). It
  ## sends nothing; its own parts are only remembered.
  g != nil and g.kind == JObject and g{"channel"} == nil

proc is_number*(g, k: JsonNode): bool =
  ## A knob that's only a number: the Pedal's, or with no CC. Its range can be
  ## any int16 and it always has a value (its start, else its min); a knob
  ## with a CC stays within 0..127 and is unknown until it's sent or heard.
  g.is_memory or k{"cc"} == nil

proc is_builtin*(p: JsonNode): bool = p != nil and p{"builtin"}.get_bool(false)
  ## One of the Pedal's built-in parts (only in `pedal_gear`'s, never stored).

proc is_read_only*(p: JsonNode): bool = p != nil and p{"read_only"}.get_bool(false)

proc is_states*(p: JsonNode): bool = p != nil and p{"control"}.get_bool(false)
  ## A control's states, as the Pedal's list (only in `pedal_gear`'s).
  ## A built-in part nothing sets: the battery, power.

proc is_builtin_part*(gid, pid: string): bool = gid == PEDAL_ID and pid in BUILTIN_PARTS

proc is_read_only_part*(gid, pid: string): bool = gid == PEDAL_ID and pid in READ_ONLY_PARTS

proc page_options*(doc: JsonNode): JsonNode =
  ## The document's pages as a list's options.
  result = new_j_array()
  for p in doc{"pages"}.get_elems:
    if p.kind == JObject and p{"id"} != nil:
      var o = %*{"id": p["id"]}
      if p{"name"} != nil: o["name"] = p["name"]
      if p{"do"} != nil: o["do"] = p["do"]          # what going to it does (the same node)
      result.add o

proc pad_control_id*(c: JsonNode): string =
  ## A pad control's id (CONTROLLERS.md, "Pads you play"): `pad_<gear>_<pad>`.
  "pad_" & c{"gear"}.get_str & "_" & c{"part"}.get_str

proc dial_control_id*(c: JsonNode): string =
  ## A dial's or fader's control id (CONTROLLERS.md): `dial_<gear>_<part>`.
  "dial_" & c{"gear"}.get_str & "_" & c{"part"}.get_str

proc is_dial_kind*(kind: string): bool = kind in ["dial", "fader"]
  ## A control that's a controller's dial or fader: it moves knobs, no steps.

proc is_lab_encoder*(c: JsonNode): bool =
  ## A controller's encoder (kind `encoder` naming gear's part), not the pedal's.
  c != nil and c.kind == JObject and c{"kind"}.get_str == "encoder" and c{"gear"} != nil

proc is_dial_control*(c: JsonNode): bool =
  ## A controller's dial, fader or encoder (CONTROLLERS.md): it turns knobs, or is
  ## the same as one of the pedal's controls; no steps of its own.
  c != nil and c.kind == JObject and (c{"kind"}.get_str.is_dial_kind or c.is_lab_encoder)

proc is_controller_control*(c: JsonNode): bool =
  ## A control on a controller beside the pedal: a pad, dial, fader or encoder.
  c != nil and c.kind == JObject and (c{"kind"}.get_str == "pad" or c.is_dial_control)

proc same_as*(c: JsonNode): JsonNode =
  ## The control a control mirrors (CONTROLLERS.md, "Mirroring"); nil: none.
  if c != nil and c.kind == JObject and c{"same_as"} != nil and c["same_as"].kind == JObject: c["same_as"]
  else: nil

proc same_text*(t: JsonNode): string =
  ## What `same_as` names, as the pedal calls it: "Footswitch 3", "Expression pedal 1", "the encoder",
  ## "pad lab/p5", "dial lab/k2".
  case t{"kind"}.get_str
  of "switch": "Footswitch " & $t{"index"}.get_int(0)
  of "expression": "Expression pedal " & $t{"index"}.get_int(0)
  of "encoder": (if t{"gear"} == nil: "the encoder" else: "encoder " & t{"gear"}.get_str & "/" & t{"part"}.get_str)
  of "pad", "dial", "fader": t{"kind"}.get_str & " " & t{"gear"}.get_str & "/" & t{"part"}.get_str
  else: "?"

proc states_list_id*(c: JsonNode): string =
  ## The Pedal's list a control's `states` are: `sw5`, `exp1`, `push` (the
  ## encoder's), `pad_mpk_a1` (a pad's); one per page for a control on a page
  ## of its own: `sw5_fx`.
  result = case c{"kind"}.get_str
    of "switch": "sw" & $c{"index"}.get_int(0)
    of "expression": "exp" & $c{"index"}.get_int(0)
    of "pad": pad_control_id(c)
    else: "push"
  if c{"page"} != nil and c["page"].kind == JString: result &= "_" & c["page"].get_str

proc is_states_id*(id: string): bool =
  ## An id a control's states list could have (none of the owner's own may).
  var head = id
  let u = id.find('_')
  if u >= 0: head = id[0 ..< u]
  if head in ["push", "pad", "dial"]: return true
  for pre in ["sw", "exp"]:
    if head.len > pre.len and head[0 ..< pre.len] == pre:
      var digits = true
      for ch in head[pre.len .. ^1]:
        if ch notin {'0'..'9'}: digits = false
      if digits: return true
  false

proc has_states*(c: JsonNode): bool = c{"states"}.get_elems.len > 0
  ## A control with states: a list on the Pedal its press steps through.

proc state_shown_off*(x: JsonNode): bool =
  ## A state its switch shows off: dark, dim, or below full brightness.
  x{"color"}.get_int(0) <= 0 or x{"dim"}.get_bool(false) or x{"level"}.get_int(100) < 100

proc off_state*(c: JsonNode): int =
  ## The one state of a control shown off (-1: none, or more than one).
  ## Of two states both lit at their own brightness, the dimmer.
  result = -1
  let st = c{"states"}.get_elems
  for k, x in st:
    if x.state_shown_off:
      if result >= 0: return -1
      result = k
  if result < 0 and st.len == 2 and st[0]{"color"}.get_int(0) > 0 and st[1]{"color"}.get_int(0) > 0:
    let (a, b) = (st[0]{"level"}.get_int(100), st[1]{"level"}.get_int(100))
    if a != b: result = (if a < b: 0 else: 1)

proc start_state*(c: JsonNode): string =
  ## The state a control starts in at power-on (shown, its steps not run):
  ## its `start`, else the one state shown off, else the first.
  let st = c{"states"}.get_elems
  if st.len == 0: return ""
  let s = c{"start"}
  if s != nil and s.kind == JString:
    for x in st:
      if x{"id"}.get_str == s.get_str: return s.get_str
  let u = c.off_state
  st[if u >= 0: u else: 0]{"id"}.get_str

proc states_list_name*(doc, c: JsonNode): string =
  ## What a control's states list is called: its label, else "Footswitch 5"
  ## ("EXP 1", "Encoder press"), on a page of its own "Footswitch 5 on FX".
  let lab = c{"label"}
  if lab != nil and lab.kind == JString and lab.get_str != "": return lab.get_str
  result = case c{"kind"}.get_str
    of "switch": "Footswitch " & $c{"index"}.get_int(0)
    of "expression": "EXP " & $c{"index"}.get_int(0)
    of "pad":
      var name = c{"part"}.get_str
      for p in doc{"gear"}{c{"gear"}.get_str}{"pads"}.get_elems:
        if p{"id"}.get_str == name: name = p{"name"}.get_str(name)
      "Pad " & name
    else: "Encoder press"
  let pg = c{"page"}.get_str("")
  if pg != "":
    var name = pg
    for p in doc{"pages"}.get_elems:
      if p{"id"}.get_str == pg: name = p{"name"}.get_str(pg)
    result &= " on " & name

proc toggle_states*(c: JsonNode): tuple[gear, part: string, on: int] =
  ## A control whose two states turn one toggle off and on, each with just
  ## that one `turn` (in either order): the toggle switch. Its states follow
  ## the toggle. `on` is the state that turns it on (0 or 1); ("", "", -1)
  ## for any other control.
  result.on = -1
  let st = c{"states"}.get_elems
  if st.len != 2: return
  var gp: array[2, (string, string)]
  var ons: array[2, bool]
  for k, x in st:
    let d = x{"do"}
    if d == nil or d.kind != JArray or d.len != 1 or x{"group"} != nil: return
    let a = d[0]
    if a{"op"}.get_str != "turn" or a{"on"} == nil or a["on"].kind != JBool or
       a{"gear"}.get_str == "" or a{"part"}.get_str == "": return
    for key, _ in a.pairs:
      if key notin ["op", "gear", "part", "on"]: return
    gp[k] = (a["gear"].get_str, a["part"].get_str)
    ons[k] = a["on"].get_bool
  if gp[0] != gp[1] or ons[0] == ons[1]: return
  (gp[0][0], gp[0][1], (if ons[1]: 1 else: 0))

proc toggle_form*(c: JsonNode): tuple[gear, part: string] =
  ## The toggle a toggle switch's two states turn off and on (`toggle_states`),
  ## in either order; ("", "") for any other control.
  let (g, p, _) = c.toggle_states
  (g, p)

proc pedal_gear*(doc: JsonNode): JsonNode =
  ## The Pedal as gear: its built-in parts first (marked `builtin`, and
  ## `read_only` the ones nothing sets; the page only with two pages or
  ## more; the tuner after the owner's toggles), then the owner's own (the document's `gear.pedal`, the same
  ## nodes), then each control's `states` as a list (marked `control`, its
  ## options the same nodes). A fresh object each time: change the owner's
  ## parts through `doc.gear.pedal`, a control's states on the control.
  let own = doc{"gear"}{PEDAL_ID}
  result = %*{"name": PEDAL_NAME}
  var toggles = %*[{"id": PEDAL_POWER, "name": "On power", "builtin": true, "read_only": true},
                   {"id": PEDAL_HAS_BATTERY, "name": "Has a battery", "builtin": true, "read_only": true}]
  var lists = new_j_array()
  let pages = page_options(doc)
  if pages.len >= 2:
    lists.add %*{"id": PEDAL_PAGE, "name": "Page", "builtin": true, "options": pages}
  var knobs = %*[{"id": PEDAL_BRIGHTNESS, "name": "Brightness", "min": 0, "max": 100, "builtin": true},
                 {"id": PEDAL_BATTERY, "name": "Battery", "min": 0, "max": 100, "builtin": true, "read_only": true}]
  for (kind, xs) in [(TOGGLES, toggles), (LISTS, lists), (KNOBS, knobs)]:
    for p in own{kind}.get_elems: xs.add p
    result[kind] = xs
  toggles.add %*{"id": PEDAL_TUNER, "name": "Tuner", "builtin": true}   # (after the owner's: theirs first in a picker)
  for c in doc{"controls"}.get_elems:
    if c.kind == JObject and c.has_states:
      lists.add %*{"id": states_list_id(c), "name": states_list_name(doc, c), "control": true,
                   "options": c["states"]}

proc parts*(g: JsonNode, kind: string): seq[JsonNode] =
  ## Gear's parts of a kind; a controller's lists end with its page (its `pages`,
  ## two or more: CONTROLLERS.md, "Pages"), built in as the Pedal's is, its options
  ## the pages themselves.
  if g == nil or g.kind != JObject: return
  for p in g{kind}.get_elems:
    if p.kind == JObject: result.add p
  if kind == LISTS and g{"channel"} != nil and g{"pages"}.get_elems.len >= 2:
    result.add %*{"id": PEDAL_PAGE, "name": "Page", "builtin": true, "options": g["pages"]}

proc gear_pages*(g: JsonNode): seq[string] =
  ## A controller's page ids (none: one page, no pages).
  if g == nil or g.kind != JObject or g{"channel"} == nil or g{"pages"}.get_elems.len < 2: return
  for p in g["pages"].get_elems: result.add p{"id"}.get_str

proc part_id*(p: JsonNode): string = p{"id"}.get_str("")

proc find_in*(g: JsonNode, kind, id: string): JsonNode =
  ## The part of this kind with this id, or nil.
  for p in g.parts(kind):
    if p.part_id == id: return p

proc part_kind*(g: JsonNode, id: string): string =
  ## Which kind of part `id` is ("" if the gear has none).
  for k in PART_KINDS:
    if g.find_in(k, id) != nil: return k

proc find_part*(g: JsonNode, id: string): JsonNode =
  for k in PART_KINDS:
    let p = g.find_in(k, id)
    if p != nil: return p

proc part_ids*(g: JsonNode): seq[string] =
  for k in PART_KINDS:
    for p in g.parts(k): result.add p.part_id

proc has_part*(g: JsonNode, kind: string): bool = g.parts(kind).len > 0

proc first_part*(g: JsonNode, kind: string): string =
  ## The id of the gear's first part of this kind ("" if none).
  let ps = g.parts(kind)
  if ps.len > 0: ps[0].part_id else: ""

proc unique_part_id*(g: JsonNode, base: string): string =
  ## `base`, or `base_2`, `base_3` … : one no part of the gear has.
  result = base
  var n = 2
  while g.find_part(result) != nil:
    result = base & "_" & $n
    inc n

proc pad_label*(n: int): string =
  ## A1..A8, B1..B8: the Akai pads' names, by 0..15.
  (if n >= 8: "B" else: "A") & $(n mod 8 + 1)

proc akai_pads*(g: JsonNode) =
  ## Sixteen pads, A1–A8 and B1–B8 on notes 36–51 (the MPK's banks A and B).
  g[PADS] = new_j_array()
  for n in 0 ..< 16:
    let lab = pad_label(n)
    g[PADS].add %*{"id": lab.to_lower_ascii, "name": lab, "note": AKAI_FIRST_NOTE + n}

proc pad_note*(p: JsonNode): int = p{"note"}.get_int(AKAI_FIRST_NOTE)
  ## A pad part's note.

proc pad_channel*(g: JsonNode): int = g{"pad_channel"}.get_int(g{"channel"}.get_int(1))
  ## The channel gear's pads send on (CONTROLLERS.md): its `pad_channel`, else
  ## its channel (a MiniLab 3's pads are on 10, its knobs and faders on 1).

proc options*(list: JsonNode): seq[JsonNode] =
  ## A list's options, in order.
  if list == nil: return
  for o in list{"options"}.get_elems:
    if o.kind == JObject: result.add o

proc option_ids*(list: JsonNode): seq[string] =
  for o in list.options: result.add o{"id"}.get_str

proc find_option*(list: JsonNode, id: string): JsonNode =
  for o in list.options:
    if o{"id"}.get_str == id: return o

proc memory_name*(gear, part: string): string = gear & "." & part
  ## The pedal's memory of a part, as the program and its stream name it.

proc knob_lo*(k: JsonNode): int =
  ## The lowest value a knob takes: its `min`, else 0.
  k{"min"}.get_int(KNOB_LO)

proc knob_hi*(k: JsonNode): int =
  ## The highest value a knob takes: its `max`, else 127.
  k{"max"}.get_int(KNOB_HI)

proc ranged*(k: JsonNode): bool = k.knob_lo != KNOB_LO or k.knob_hi != KNOB_HI
  ## A knob that says a range other than 0..127.

proc part_name*(g: JsonNode, gid: string, p: JsonNode): string =
  ## What the editor calls a part: its name, else its gear's (one part of a
  ## kind usually has no name of its own).
  let n = p{"name"}.get_str("")
  if n != "": n else: g{"name"}.get_str(gid)

proc is_send_midi*(a: JsonNode): bool =
  ## A Send MIDI step: `{"op": "send", "midi": [messages], "channel"?: c}`,
  ## the messages as gear's (`{"cc": n, "value": v}`, `{"pc": n}`, …) on the
  ## step's channel (in a gear's part's own steps, the gear's when it says
  ## none). (`"midi"` an object is the compiler's own raw message.)
  a != nil and a.kind == JObject and a{"op"}.get_str("") == "send" and a{"midi"} != nil and a["midi"].kind == JArray

proc send_channel*(a: JsonNode, own: int): int =
  ## The channel a Send MIDI step goes on (`own`: its part's gear's, 0 for none).
  a{"channel"}.get_int(own)

proc upgrade_steps(n: JsonNode)

proc upgrade*(doc: JsonNode) =
  ## A document saved before forms that went on 2026-12-17, written as they
  ## are now, in place (a rig the editor kept, a pedal's stored source): a
  ## toggle's own messages (`send_on`, `send_off`) are Send MIDI steps first
  ## in its When it turns on / off (`do_on`, `do_off`); a Depending on step
  ## (`match`) is an If with an Else if per option.
  if doc == nil or doc.kind != JObject: return
  for _, g in doc{"gear"}.get_fields:
    for t in g.parts(TOGGLES):
      for (k, d) in [("send_on", "do_on"), ("send_off", "do_off")]:
        if t{k} == nil: continue
        let ms = t[k]
        t.delete k
        if ms.kind != JArray or ms.len == 0: continue
        var steps = new_j_array()
        var at = -2
        for m in ms:
          let c = if m.kind == JObject: m{"channel"}.get_int(-1) else: -1
          if steps.len == 0 or c != at:
            var x = %*{"op": "send", "midi": []}
            if c >= 0: x["channel"] = %c
            steps.add x
            at = c
          var y = m.copy
          if y.kind == JObject and y{"channel"} != nil: y.delete "channel"
          steps[^1]["midi"].add y
        for a in t{d}.get_elems: steps.add a
        t[d] = steps
  upgrade_steps(doc)

proc upgrade_steps(n: JsonNode) =
  ## Every Depending on step in `n` as an If with Else ifs.
  if n == nil: return
  case n.kind
  of JObject:
    for _, v in n.pairs: upgrade_steps(v)
    if n{"op"}.get_str("") == "match" and n{"value"} != nil and n{"cases"} != nil and n["cases"].kind == JObject:
      let v = n["value"]
      var rest = n{"else"}
      var keys: seq[string]
      for k, _ in n["cases"].pairs: keys.add k
      var chain: JsonNode = nil
      for i in countdown(keys.high, 0):
        var x = %*{"op": "if", "cond": {"eq": [v.copy, keys[i]]}, "then": n["cases"][keys[i]]}
        if chain != nil: x["else"] = %[chain]
        elif rest != nil and rest.len > 0: x["else"] = rest
        chain = x
      var keep: seq[string]
      for k, _ in n.pairs: keep.add k
      for k in keep: n.delete k
      if chain == nil: chain = %*{"op": "if", "cond": {"eq": [v, ""]}, "then": [], "else": (if rest != nil: rest else: %[])}
      for k, x in chain.pairs: n[k] = x
  of JArray:
    for v in n: upgrade_steps(v)
  else: discard

const PART_STEPS = ["toggle", "turn", "pick", "next", "prev", "knob", "trigger", "press"]
  ## Steps that name a gear's part.

proc old_keys*(doc: JsonNode): string =
  ## What makes `doc` a document in an older format ("" if nothing): from
  ## before gear had parts, `state`, a gear's `on_off`, `options` or
  ## `start`, memory steps and reads (`get`, `target`), and steps or reads
  ## naming gear without a `part`; from before the Pedal was gear, a Memory
  ## (other gear with no channel), `page` and `set` steps, and the pedal's
  ## values read as `{"pedal": ...}`, `on_page` or `{"page": true}`.
  if doc == nil or doc.kind != JObject: return ""
  if doc{"state"} != nil: return "it has memories as `state`"
  for gid, g in doc{"gear"}.get_fields:
    for k in ["on_off", "options", "start"]:
      if g{k} != nil: return "gear '" & gid & "' has `" & k & "`"
    if gid != PEDAL_ID and g.is_memory: return "gear '" & gid & "' is a Memory (no channel)"
  for _, gr in doc{"groups"}.get_fields:
    for _, s in gr{"sets"}.get_fields:
      if s{"knobs"} != nil and s["knobs"].kind == JObject: return "a group sets knobs as `knobs`"
      if s{"action"} != nil and s["action"].kind == JString: return "a group does an action as `action`"
      if s{"value"} != nil: return "a group sets a memory's `value`"
  proc walk(n: JsonNode): string =
    if n == nil: return ""
    case n.kind
    of JObject:
      if n{"op"} != nil:
        if n{"target"} != nil: return "a step sets a memory with `target`"
        if n["op"].get_str in PART_STEPS and n{"gear"} != nil and n{"part"} == nil:
          return "a step names gear without its part"
        if n["op"].get_str == "page": return "a step goes to a page with `page`"
        if n["op"].get_str == "set" and n{"pedal"} != nil: return "a step sets the brightness with `set`"
      else:
        if n.len == 1 and n{"get"} != nil: return "a step reads a memory with `get`"
        if n.len == 1 and n{"pedal"} != nil and n["pedal"].kind == JString: return "a read of the pedal's `" & n["pedal"].get_str & "`"
        if n.len == 1 and n{"on_page"} != nil: return "a read of the page as `on_page`"
        if n.len == 1 and n{"page"} != nil and n["page"].kind == JBool: return "a read of the page as `page`"
        for k in ["on", "option", "knob"]:
          if n{k} != nil and n[k].kind == JString and n{"part"} == nil and
             (n.len == 1 or (k == "knob" and n{"id"} != nil)):
            return "a read names gear without its part"
        if n{"gear"} != nil and n{"knob"} != nil and n["knob"].kind == JString: return "a knob named as `knob`"
      for k, v in n.pairs:
        let r = walk(v)
        if r != "": return r
    of JArray:
      for v in n:
        let r = walk(v)
        if r != "": return r
    else: discard
  for k, v in doc.pairs:
    if k notin ["gear", "groups", "editor"]:
      let r = walk(v)
      if r != "": return r
  walk(doc{"editor"}{"kept"})           # the switches a page keeps while one's shared

const OLD_FORMAT* = "saved in an older format"
  ## How refusing an old document begins (the editor says it to the user).
