## The document as the pedal gets it (`playable`: unfinished steps left out,
## every switch's knobs to edit filled in, nothing only the editor keeps), and
## the reading of a v1 document (dsl/SCHEMA-V1.md) that takes: its gear and
## their parts, steps and conditions and what each still lacks, lights. Pure
## JSON: `rules/upload` makes every upload from it (the editor's, `rulesc
## upload`, the tests), and the editor's model
## (web/editor/app/model.nim) is built on it.

import std/[json, strutils, tables, sequtils]
import ../models/palette
import ./parts
from ../models/config import default_palette

export parts

const
  DEFAULT_LIT* = 4     ## green

type
  Want* = enum
    ## What a step needs to act on: a kind of part, or a group.
    W_NONE, W_ONOFF, W_OPTIONS, W_ACTION, W_KNOB, W_GROUP,
    W_PAD    ## a pad (PADS.md): pressed, and colored by the host
    W_DIAL   ## a controller's knob (CONTROLLERS.md): moves a gear knob
    W_FADER  ## a controller's fader
    W_STATE  ## a part with a value: a toggle, a list or a knob (a condition's "Something is…")

proc palette_of*(d: JsonNode): Palette =
  let xs = d{"palette"}
  if xs == nil or xs.kind != JArray: return default_palette()
  for x in xs: result.colors.add parse_hex(x.get_str("000000"))

proc colors*(d: JsonNode): int = d.palette_of.count

proc arr*(n: JsonNode, k: string): JsonNode =
  if n{k} == nil or n[k].kind != JArray: n[k] = new_j_array()
  n[k]

proc drop*(n: JsonNode, k: string) =
  if n != nil and n.kind == JObject and n.has_key(k): n.delete k

proc rig_id*(d: JsonNode): string = d{"editor"}{"id"}.get_str

proc gear*(d: JsonNode, id: string): JsonNode =
  ## Gear by id; the Pedal (`pedal`) with its built-in parts (`pedal_gear`:
  ## a fresh object, its own parts the document's). Change gear's part lists
  ## through `stored_gear`.
  if id == PEDAL_ID: pedal_gear(d) else: d{"gear"}{id}

proc group*(d: JsonNode, id: string): JsonNode = d{"groups"}{id}

proc timer*(d: JsonNode, id: string): JsonNode =
  ## One of the document's timers by id, or nil.
  if id == "": return nil
  for t in d{"timers"}.get_elems:
    if t{"id"}.get_str == id: return t

proc own_gear_ids*(d: JsonNode): seq[string] =
  ## Gear the rig has, in the order the editor shows it: all but the Pedal.
  for id, _ in d{"gear"}.get_fields:
    if id != PEDAL_ID: result.add id

proc gear_ids*(d: JsonNode): seq[string] =
  ## Every gear: the Pedal first (always there), then the rig's own.
  @[PEDAL_ID] & d.own_gear_ids

proc name_of*(n: JsonNode, fallback: string): string =
  let s = n{"name"}.get_str("")
  if s == "": fallback else: s

proc toggles*(g: JsonNode): seq[JsonNode] = g.parts(TOGGLES)

proc lists*(g: JsonNode): seq[JsonNode] = g.parts(LISTS)

proc knobs*(g: JsonNode): seq[JsonNode] = g.parts(KNOBS)

proc pads*(g: JsonNode): seq[JsonNode] = g.parts(PADS)

proc toggle_part*(g: JsonNode, id: string): JsonNode = g.find_in(TOGGLES, id)

proc list_part*(g: JsonNode, id: string): JsonNode = g.find_in(LISTS, id)

proc knob*(g: JsonNode, id: string): JsonNode = g.find_in(KNOBS, id)

proc pad_part*(g: JsonNode, id: string): JsonNode = g.find_in(PADS, id)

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

const STATE_KINDS* = [TOGGLES, LISTS, KNOBS, PADS]
  ## The kinds of part with a value (what "Something is…" reads).

proc can*(g: JsonNode, w: Want): bool =
  if g == nil: return false
  case w
  of W_NONE, W_GROUP: true
  of W_STATE: STATE_KINDS.any_it(g.has_part(it))
  else: g.has_part(kind_of(w))

proc two_or_more*(g: JsonNode, kind: string): bool = g.parts(kind).len >= 2
  ## Its parts of a kind need their own names (one goes by the gear's).

const TRANSPORT_MESSAGES* = ["start", "stop", "continue"]   ## the Transport step's (MIDI's real-time Start, Stop, Continue)

const BUILTIN_WORDS = {PEDAL_PAGE: "the page", PEDAL_BRIGHTNESS: "the brightness", PEDAL_BATTERY: "the battery",
                      PEDAL_POWER: "power", PEDAL_HAS_BATTERY: "a battery", PEDAL_TUNER: "the tuner",
                      PEDAL_TEMPO: "the tempo"}.to_table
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

const FIRST_PAGE* = """{"id": "main", "name": "Main"}"""

proc page_home*(d: JsonNode, owner: string): JsonNode =
  ## Where an owner's pages are written: the pedal's the rig's `pages`, a controller's
  ## its gear's (CONTROLLERS.md, "Pages": each its own).
  if owner == PEDAL_ID: d else: d{"gear"}{owner}

proc pages*(d: JsonNode, owner = PEDAL_ID): seq[JsonNode] =
  ## The pedal's pages, or a controller's (`owner`). Without any it has one, "Main"
  ## (not written down until it's renamed or a second is added).
  result = d.page_home(owner){"pages"}.get_elems
  if result.len == 0: result = @[parse_json(FIRST_PAGE)]

proc switch_like*(c: JsonNode): bool = c{"kind"}.get_str in ["switch", "pad"]
  ## A footswitch, or a pad the pedal plays: pressed, let go, held, lit.

proc kept_controls*(d: JsonNode): seq[JsonNode] =
  ## The pages' own switches put aside while their slot is the same on every
  ## page (`set_shared`): not on the pedal, and left as they are until they
  ## come back.
  d{"editor"}{"kept"}.get_elems

proc timers*(d: JsonNode): seq[JsonNode] = d{"timers"}.get_elems

proc step_kind*(a: JsonNode): string =
  ## The editor's kind for an action ("" for one it doesn't show as a step).
  case a{"op"}.get_str
  of "toggle": "toggle"
  of "turn":
    if a{"on"} != nil and a["on"].kind == JBool: (if a["on"].get_bool: "on" else: "off") else: ""
  of "pick", "next", "prev", "apply", "clear", "store", "trigger", "press", "light", "clear_lights", "start", "stop",
     "tap_tempo", "transport":
    a["op"].get_str
  of "knob": "set"
  of "sweep": "sweep"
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
  of "set", "sweep": W_KNOB
  of "apply", "clear", "store": W_GROUP
  else: W_NONE

proc own_channel*(d: JsonNode, root: string): int =
  ## The channel a Send MIDI step goes on when it says none: in a gear's
  ## part's own steps (an option's When chosen, a toggle's When it turns on
  ## or off), the gear's; 0 elsewhere (the step says which).
  let colon = root.find(':')
  if colon < 0 or root[0 ..< colon] notin ["do", "do_on", "do_off", "pad"]: return 0
  let gid = root[colon + 1 .. ^1].split('/')[0]
  if gid == PEDAL_ID: 0 else: d{"gear"}{gid}{"channel"}.get_int(0)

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

proc read_part*(d: JsonNode, r: JsonNode, key: string): JsonNode =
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
  of "tap_tempo": discard
  of "transport":
    if a{"message"}.get_str notin TRANSPORT_MESSAGES: return "has no message picked (Start, Stop or Continue)"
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
          return "uses " & states_list_name(d, c) & "'s states, put aside while footswitch " &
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
    of "sweep":
      if gid == PEDAL_ID or g.is_number(p): return "sweeps " & d.ref_text(gid, pid) & ", which sends nothing: a sweep moves a gear's knob"
      if a{"ms"}.get_int(0) notin 1 .. SWEEP_MS_MAX: return "takes 1 to " & $SWEEP_MS_MAX & " ms"
    else: discard
  ""

proc read_steps*(c: JsonNode, ev: string): JsonNode =
  ## The same, or nil (nothing made).
  if c == nil: return nil
  if ev.starts_with("held:"):
    return c{"on"}{"held"}{parse_int(ev[5 .. ^1])}{"do"}
  c{"on"}{ev}

proc event_keys*(c: JsonNode): seq[string] =
  ## The switch's step lists, in order: press, let go, double-tap, each held.
  if c == nil: return
  for ev in ["press", "release", "doubletap"]:
    if c{"on"}{ev} != nil: result.add ev
  for k in 0 ..< c{"on"}{"held"}.get_elems.len: result.add "held:" & $k

proc part_lists*(d: JsonNode): seq[(string, JsonNode)] =
  ## Steps that giving a part a value runs (key, steps): an option's When
  ## chosen ("do:<gear>/<list>/<option>"), a toggle's When it turns on or
  ## off ("do_on:" / "do_off:<gear>/<toggle>"; the Pedal's tuner's when it opens
  ## or closes, "do_on:pedal/tuner", `tuner_steps_home`), a pad's When its color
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

proc part_steps_at*(d: JsonNode, root: string): (JsonNode, string) =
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
    if path.len == 2 and is_builtin_part(path[0], path[1]):
      if path[1] == PEDAL_TUNER: return (tuner_steps_home(d), kind)   # (the Pedal's tuner's: written there)
    elif path.len == 2:
      let t = d.gear(path[0]).toggle_part(path[1])
      if t != nil: return (t, kind)
  of "pad":
    if path.len == 2:
      let p = d.gear(path[0]).pad_part(path[1])
      if p != nil: return (p, "do")
  else: discard
  (nil, "")

type
  OffLook* = enum
    OL_RIG     ## the same color at the rig's off brightness
    OL_ZERO     ## dark
    OL_LEVEL   ## the same color at its own brightness
    OL_OTHER   ## another color (at a brightness)

  Look* = object
    ## How a light looks lit, and off.
    color*: int          ## palette number lit (0: dark)
    level*: int           ## brightness lit, %
    off_look*: OffLook
    off_color*: int    ## OL_OTHER
    off_level*: int     ## OL_LEVEL, OL_OTHER: % (-1 with OL_OTHER: the rig's)

proc look_of*(x: JsonNode): Look =
  ## A light (or one option's entry) as a Look: a palette number, "off", or
  ## an object with color, level and off. Anything else: the default.
  result = Look(color: DEFAULT_LIT, level: FULL_LEVEL, off_level: -1)
  if x == nil: return
  case x.kind
  of JInt: result.color = x.get_int
  of JString: (if x.get_str == "off": result.color = 0)
  of JObject:
    if x{"by"} != nil: return
    result.color = x{"color"}.get_int(DEFAULT_LIT)
    result.level = x{"level"}.get_int(FULL_LEVEL)
    let u = x{"off"}
    if u == nil: discard
    elif u.kind == JString and u.get_str == "off": result.off_look = OL_ZERO
    elif u.kind == JObject:
      let uc = u{"color"}.get_int(0)
      result.off_level = u{"level"}.get_int(-1)
      if uc > 0 and uc != result.color:
        result.off_look = OL_OTHER
        result.off_color = uc
      elif result.off_level >= 0: result.off_look = OL_LEVEL
  else: discard

proc put_look*(o: JsonNode, k: Look) =
  ## A Look's color, level and off onto a light object.
  for key in ["color", "level", "off"]: o.drop key
  o["color"] = %k.color
  if k.level != FULL_LEVEL: o["level"] = %k.level
  case k.off_look
  of OL_RIG: discard
  of OL_ZERO: o["off"] = %"off"
  of OL_LEVEL: o["off"] = %*{"level": max(k.off_level, 0)}
  of OL_OTHER:
    o["off"] = %*{"color": k.off_color}
    if k.off_level >= 0: o["off"]["level"] = %k.off_level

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

proc lit_while*(w: JsonNode, k: Look): JsonNode =
  ## Lit while `w` (%"down": while pressed), in `k`.
  result = if w.kind == JString: %*{"while": "down"} else: %*{"when": w}
  result.put_look(k)

proc derived_light*(d: JsonNode, c: JsonNode, k: Look, sound = true): JsonNode =
  ## The light the editor gives a switch: following its first step (`sound`:
  ## see `light_when`).
  let first = c{"on"}{"press"}{0}
  if first == nil: return nil
  if first.step_kind == "tap_tempo":              # a Tap tempo switch: lit, flashing with the beat
    result = new_j_object()
    result.put_look(k)
    return
  if first.step_kind == "press" and (if sound: d.step_missing(first) == "" else: first.subject[0] != ""):
    let (g, p) = first.subject
    return %*{"pad": g, "part": p}               # a pad: the host's color for it (PADS.md)
  let w = d.light_when(first, sound)
  if w == nil: return nil
  lit_while(w, k)

proc off_light*(x: JsonNode): JsonNode =
  ## A light following a toggle, lit while it's off instead (`{"not": …}` round its `when`); nil
  ## for one that doesn't read a toggle.
  if x == nil or x.kind != JObject or not x{"when"}.is_read("on"): return nil
  result = x.copy
  result["when"] = %*{"not": x["when"]}

proc follows_off*(d: JsonNode, c: JsonNode): bool =
  ## The switch's light is the one the editor would give it, lit while its toggle is off.
  let l = c{"light"}
  l != nil and not c.has_states and l == off_light(d.derived_light(c, light_colors(c)))

proc follows*(d: JsonNode, c: JsonNode, sound = true): bool =
  ## The switch's light is the one the editor would give it (or there's none).
  let l = c{"light"}
  if l == nil or c.has_states: return true
  l == d.derived_light(c, light_colors(c), sound)

proc light_sound*(d: JsonNode, n: JsonNode): bool =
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
  let was_off = c{"light"}{"when"}{"not"}.is_read("on")    # (lit while its toggle's off: still, if it reads one)
  var x = d.derived_light(c, light_colors(c))
  if was_off and off_light(x) != nil: x = off_light(x)
  if x == nil: c.drop "light"
  else: c["light"] = x

proc tempo_blink*(c: JsonNode): bool =
  ## Its light flashes with the rig's tempo (`"blink": "tempo"`; a switch's press with a Tap
  ## tempo step does unless it says `"blink": false`: v1's lowering).
  if c == nil or c{"same_as"} != nil: return false
  let b = c{"blink"}
  if b == nil: has_tap(c{"on"}{"press"}) else: b == %"tempo"

proc can_tempo_blink*(c: JsonNode): bool =
  ## "Blink with tempo" applies: a footswitch or pad with a light (its own or its states'),
  ## not mirroring, whose `blink` isn't another kind (a file's reactive one).
  c != nil and c{"same_as"} == nil and c{"kind"}.get_str in ["switch", "pad"] and
    (c{"light"} != nil or c.has_states) and (c{"blink"} == nil or c["blink"] in [%"tempo", %false])

proc set_tempo_blink*(c: JsonNode, on: bool) =
  ## Blink with tempo on or off, written only where it isn't what the switch does anyway.
  if on == has_tap(c{"on"}{"press"}): c.drop "blink"
  else: c["blink"] = (if on: %"tempo" else: %false)

proc pick_own*(c: JsonNode, k: int): JsonNode =
  %*{"op": "pick", "gear": PEDAL_ID, "part": states_list_id(c), "option": c["states"][k]["id"]}

proc states_mode*(c: JsonNode): string =
  ## "momentary" (pressed: the second state, let go: the first, then any other When let go steps),
  ## "states" (any other control with states: a press goes to the next), "".
  if c == nil or not c.has_states: return ""
  let p = c{"on"}{"press"}
  let r = c{"on"}{"release"}
  if c["states"].len >= 2 and p != nil and p.len == 1 and p[0] == c.pick_own(1) and
     r != nil and r.len >= 1 and r[0] == c.pick_own(0): "momentary"
  else: "states"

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

proc subjects_of*(c: JsonNode): seq[(string, string)] =
  ## The parts a control's steps act on (each once; its states' too).
  var lists: seq[JsonNode]
  for ev in c.event_keys: lists.add c.read_steps(ev)
  for x in c{"states"}.get_elems: lists.add x{"do"}
  for l in lists:
    for a in l.all_steps:
      let s = a.subject
      if s[0] != "" and s notin result: result.add s

proc edit_knobs_targets*(d: JsonNode, c: JsonNode): seq[string]
proc default_edit_knobs*(d: JsonNode, c: JsonNode): JsonNode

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

# --- a group's controls (dsl/SCHEMA-V1.md §3) -------------------------------------------------------
# A group sets gear's parts, and controls too, named as they're clicked: a footswitch under the Pedal
# (`sw3`, its states list's id though it has none; `sw3_fx` on a page of its own), a controller's pad,
# knob or fader under the controller (its part). Each stands for what the control does, and is set to
# it (`resolved_sets`): two that come to the same part differently can't both be.

type Stands* = object
  ## What a control stands for in a group: `kind` "states" (its states list, `list`: a value is one of
  ## them), "onoff" (what its light follows: `targets`, the values lighting it; off only when that's
  ## a toggle, `can_off`), "knob" (the knobs it turns, `targets`, the first leading: a value in its
  ## range, `lo` .. `hi`, the others following over theirs), "" nothing a group sets.
  kind*: string
  list*: JsonNode
  targets*: seq[(string, string, JsonNode)]
  can_off*: bool
  lo*, hi*: int

proc same_control*(d: JsonNode, t: JsonNode): JsonNode =
  ## The control `same_as` names (one on no page of its own first).
  for c in d{"controls"}.get_elems:
    if c{"kind"}.get_str != t{"kind"}.get_str: continue
    let hit = case t{"kind"}.get_str
      of "switch", "expression": c{"index"}.get_int(0) == t{"index"}.get_int(-1)
      of "encoder": c{"gear"}.get_str == t{"gear"}.get_str and c{"part"}.get_str == t{"part"}.get_str
      else: c{"gear"}.get_str == t{"gear"}.get_str and c{"part"}.get_str == t{"part"}.get_str
    if hit and (c{"page"} == nil or result == nil): result = c
    if hit and c{"page"} == nil: return

proc entry_control*(d: JsonNode, gid, pid: string): JsonNode =
  ## The control a group's entry names, when it isn't one of the gear's own parts a group sets:
  ## a footswitch (the Pedal's `sw3`), a controller's pad, knob or fader (its part).
  let g = d.gear(gid)
  if g == nil or g.part_kind(pid) in [TOGGLES, LISTS, KNOBS, ACTIONS]: return nil
  for c in d{"controls"}.get_elems:
    if gid == PEDAL_ID:
      if c{"kind"}.get_str == "switch" and not c.has_states and states_list_id(c) == pid: return c
    elif c.is_controller_control and c{"gear"}.get_str == gid and c{"part"}.get_str == pid and
         (c{"page"} == nil or result == nil):
      result = c

proc stands_for*(d: JsonNode, c: JsonNode, depth = 0): Stands =
  ## What a control stands for in a group (`Stands`): what it's the same as does; its states; what its
  ## light follows; the knobs it turns.
  if c == nil or depth > 4: return
  let t = c.same_as
  if t != nil: return d.stands_for(d.same_control(t), depth + 1)
  if c.has_states:
    let l = pedal_gear(d).find_part(states_list_id(c))
    if l != nil: return Stands(kind: "states", list: l)
    return
  let w = c{"light"}{"when"}
  if w != nil and w.kind == JObject:
    var (g, p, v) = ("", "", JsonNode(nil))
    if w{"on"} != nil and w{"part"} != nil: (g, p, v) = (w["on"].get_str, w["part"].get_str, %true)
    elif w{"eq"} != nil and w["eq"].len == 2 and w["eq"][0].kind == JObject:
      let r = w["eq"][0]
      if r{"option"} != nil and w["eq"][1].kind == JString: (g, p, v) = (r["option"].get_str, r{"part"}.get_str, w["eq"][1])
      elif r{"knob"} != nil and w["eq"][1].kind == JInt: (g, p, v) = (r["knob"].get_str, r{"part"}.get_str, w["eq"][1])
    let gear = d.gear(g)
    if gear != nil and gear.part_kind(p) in [TOGGLES, LISTS, KNOBS]:
      return Stands(kind: "onoff", targets: @[(g, p, v)], can_off: gear.part_kind(p) == TOGGLES)
  var ks: seq[(string, string, JsonNode)]
  proc knob(gid, pid: string) =
    let gear = d.gear(gid)
    if gear != nil and gear.part_kind(pid) == KNOBS and not ks.any_it(it[0] == gid and it[1] == pid):
      ks.add (gid, pid, gear.find_part(pid))
  for a in c{"on"}{"change"}.get_elems:
    if a{"op"}.get_str == "knob": knob(a{"gear"}.get_str, a{"part"}.get_str)
  if c{"turn"}.get_str == "midi": knob(c{"knob"}{"gear"}.get_str, c{"knob"}{"part"}.get_str)
  if ks.len > 0: return Stands(kind: "knob", targets: ks, lo: ks[0][2].knob_lo, hi: ks[0][2].knob_hi)

proc entry_start*(st: Stands): JsonNode =
  ## The value a control's entry starts at in a group: its states' first, on, the leading knob's start
  ## or middle.
  case st.kind
  of "states": (if st.list.option_ids.len > 0: %st.list.option_ids[0] else: nil)
  of "onoff": %true
  of "knob":
    let k = st.targets[0][2]
    if k{"start"} != nil and k["start"].kind == JInt: k["start"] else: %((st.lo + st.hi + 1) div 2)
  else: nil

proc entry_label*(d: JsonNode, gid, pid, own: string): string =
  ## A controller's control in a group as the controller's drawing says it: mirroring a footswitch with
  ## a label, that label (MUFF, not Pad 1); turning knobs, the first one's name (Muff Level, not Knob
  ## 1); else its own name (`own`).
  let c = d.entry_control(gid, pid)
  let t = if c != nil: c.same_as else: nil
  let m = if t != nil: d.same_control(t) else: nil
  if m != nil and m{"label"}.get_str != "": return m["label"].get_str
  let st = d.stands_for(c)
  if st.kind == "knob": return st.targets[0][2]{"name"}.get_str(st.targets[0][1])
  own

proc entry_name*(d: JsonNode, gid, pid: string): string =
  ## A group's entry as the editor says it: "ECHO" (a footswitch: its label), "MiniLab 3's Pad 3",
  ## "Space Echo's On".
  let c = d.entry_control(gid, pid)
  let g = d.gear(gid)
  if c != nil and gid == PEDAL_ID:
    return c{"label"}.get_str("Footswitch " & $c{"index"}.get_int(0))
  let p = if g != nil: g.find_part(pid) else: nil
  (if g != nil: g.name_of(gid) else: gid) & "'s " & d.entry_label(gid, pid, if p != nil: p.name_of(pid) else: pid)

proc resolve_entry*(d: JsonNode, gid, pid: string, v: JsonNode): (seq[(string, string, JsonNode)], string) =
  ## What one of a group's entries sets (gear, part, value), or why it can't: a part, itself; a
  ## control, what it stands for (`stands_for`), as a press or a turn would.
  let c = d.entry_control(gid, pid)
  if c == nil: return (@[(gid, pid, v)], "")
  let st = d.stands_for(c)
  let who = d.entry_name(gid, pid)
  case st.kind
  of "states":
    if v.kind != JString or v.get_str notin st.list.option_ids: return (@[], who & " is one of its states")
    (@[(PEDAL_ID, st.list{"id"}.get_str, v)], "")
  of "onoff":
    if v.kind != JBool: return (@[], who & " is on or off")
    let (g, p, lit) = st.targets[0]
    if v.get_bool: (@[(g, p, lit)], "")
    elif st.can_off: (@[(g, p, %false)], "")
    else: (@[], who & " can only be on: what lights it isn't something to turn off")
  of "knob":
    if v.kind != JInt: return (@[], who & " is a number")
    let x = v.get_int.clamp(st.lo, st.hi)
    var r: seq[(string, string, JsonNode)]
    for k, (g, p, kn) in st.targets:
      if k == 0: r.add (g, p, %x)
      else:                              # (the others follow, each over its own range)
        let (lo, hi) = (kn.knob_lo, kn.knob_hi)
        let y = if st.hi == st.lo: lo else: lo + ((x - st.lo) * (hi - lo) + (st.hi - st.lo) div 2) div (st.hi - st.lo)
        r.add (g, p, %y)
    (r, "")
  else: (@[], who & " sets nothing a group can")

proc resolved_sets*(d: JsonNode, gr: JsonNode): (JsonNode, string) =
  ## A group's `sets` with its controls set to what they stand for (`resolve_entry`), or why it can't
  ## be: an entry that can't, or two that set the same part differently.
  var res = new_jobject()
  var by: Table[string, (JsonNode, string)]
  for gid, s in gr{"sets"}.get_fields:
    for pid, v in s.get_fields:
      let (xs, err) = d.resolve_entry(gid, pid, v)
      if err != "": return (nil, err)
      for (g, p, x) in xs:
        let key = g & "." & p
        let who = d.entry_name(gid, pid)
        if key in by and by[key][0] != x:
          return (nil, by[key][1] & " and " & who & " set " & d.entry_name(g, p) & " differently")
        if key notin by: by[key] = (x, who)
        if res{g} == nil: res[g] = new_jobject()
        res[g][p] = x
  (res, "")

proc entry_toggle*(d: JsonNode, gid, pid: string): (string, string) =
  ## The toggle one of a group's entries is in a group one at a time (UNIFIED-CONFIG.md, "Exclusive
  ## groups"): a gear's toggle, itself; a footswitch (the Pedal's `sw3`, its states list when it has
  ## states), the toggle it turns on and off (its two states', or what its light follows); a
  ## controller's control the same as one, that one's. ("", ""): none.
  let g = d.gear(gid)
  if g == nil: return
  if g.part_kind(pid) == TOGGLES: return (gid, pid)
  if gid == PEDAL_ID:
    for c in d{"controls"}.get_elems:
      if c{"kind"}.get_str == "switch" and c.has_states and states_list_id(c) == pid:
        let (tg, tp, _) = toggle_states(c)
        return (tg, tp)
  let st = d.stands_for(d.entry_control(gid, pid))
  if st.kind == "onoff" and st.can_off: return (st.targets[0][0], st.targets[0][1])

proc exclusive_toggles*(d: JsonNode, gr: JsonNode): seq[(string, string)] =
  ## A group's toggles one at a time: each of its entries' (`entry_toggle`), once.
  for gid, s in gr{"sets"}.get_fields:
    for pid, _ in s.get_fields:
      let t = d.entry_toggle(gid, pid)
      if t[0] != "" and t notin result: result.add t

type RadioMember* = tuple[gear, part, on, off: string]
  ## What a radio group turns on and off, one at a time (UNIFIED-CONFIG.md, "Exclusive groups"):
  ## a toggle (`on` and `off` ""), or a switch's own two states, one lit and one not (the Pedal's
  ## list `sw5`; `on` its lit state, `off` its unlit one).

proc entry_member*(d: JsonNode, gid, pid: string): RadioMember =
  ## What one of a group's entries is in a group one at a time: the toggle it turns
  ## (`entry_toggle`); else a footswitch's states list when it has two states, one lit and one
  ## not (`two_states`: its own states, its lit one on). ("", "", "", ""): none.
  let (tg, tp) = d.entry_toggle(gid, pid)
  if tg != "": return (tg, tp, "", "")
  if gid != PEDAL_ID: return
  for c in d{"controls"}.get_elems:
    if c{"kind"}.get_str == "switch" and c.has_states and states_list_id(c) == pid:
      let (on, off) = c.two_states
      if on != "": return (PEDAL_ID, pid, on, off)
      return

proc exclusive_members*(d: JsonNode, gr: JsonNode): seq[RadioMember] =
  ## A group's members one at a time: each of its entries' (`entry_member`), once.
  for gid, s in gr{"sets"}.get_fields:
    for pid, _ in s.get_fields:
      let m = d.entry_member(gid, pid)
      if m.gear != "" and not result.any_it(it.gear == m.gear and it.part == m.part): result.add m
