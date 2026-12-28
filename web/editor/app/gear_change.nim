## Gear that remembers where it came from: its `device`, the gear list's id (dsl/SCHEMA-V1.md,
## "device"; ADVANCED-EDITOR.md, "Adding gear"). From it:
##
## - **Change…**: another device of the list in its place (`replace_plan` says what happens,
##   `replace_device` does it). The gear keeps its id, its channel and a name the user gave
##   it; the rig's steps, conditions, lights, groups and controls go on to the other device's
##   parts where they match (the same kind, then the same id, else the same name; a list's
##   options by id, name, then value), and what doesn't match is left to pick again (`prune`),
##   never something else in its place. A part's own steps (When chosen, When it turns on)
##   and where it starts go along with it.
## - **Update to the list's map**: the parts the list has for the device now and the gear
##   lacks, or has otherwise (`update_items`), put in as picked (`apply_update`); the rest of
##   the gear (its own parts, names and CCs changed) as it is. Only once the list's map has
##   changed since the gear was added or last updated (its `device_hash`, `known_map_hash`):
##   till then every difference is the user's.
##
## Pure, no browser (tests/test_editor_model.nim).

import std/[json, strutils, tables, sets]
import ./model
from ./gear_picker import listed_gear, squash_words

const GONE = "\u0001gone"   ## what a part or an option with nothing to go to is renamed (prune clears it)

proc listed_device*(g: JsonNode): int =
  ## The gear list's device the gear came from (its index in `known_devices`), or -1: none
  ## said, or one the list no longer has.
  if g == nil or g.kind != JObject: return -1
  let id = g{"device"}.get_str
  if id == "": -1 else: known_device(id)

# --- what matches what ------------------------------------------------------------------------

proc said(p: JsonNode): string = squash_words(p{"name"}.get_str(""))

proc match_parts*(old, now: JsonNode): Table[string, string] =
  ## Each of `old`'s parts with one of `now`'s to go to (its id → the other's): of the same
  ## kind, the same id, else the same name (letters and digits alone), each taken once.
  for kind in PART_KINDS:
    let os = old.parts(kind)
    let ns = now.parts(kind)
    var taken: HashSet[string]
    for p in os:
      for q in ns:
        if q.part_id == p.part_id and q.part_id notin taken:
          result[p.part_id] = q.part_id
          taken.incl q.part_id
          break
    for p in os:
      if p.part_id in result or p.said == "": continue
      for q in ns:
        if q.part_id notin taken and q.said == p.said:
          result[p.part_id] = q.part_id
          taken.incl q.part_id
          break

proc match_options*(old, now: JsonNode): Table[string, string] =
  ## Each of list `old`'s options with one of `now`'s: the same id, else name, else value.
  var taken: HashSet[string]
  for pass in 0 .. 2:
    for o in old.options:
      if o{"id"}.get_str in result: continue
      for n in now.options:
        let nid = n{"id"}.get_str
        if nid in taken: continue
        let same = case pass
          of 0: o{"id"}.get_str == nid
          of 1: o.said != "" and o.said == n.said
          else: o{"value"} != nil and o["value"].kind == JInt and o["value"] == n{"value"}
        if same:
          result[o{"id"}.get_str] = nid
          taken.incl nid
          break

# --- what names a gear's parts and options --------------------------------------------------------

const PART_READS = ["gear", "on", "option", "knob", "pad"]

proc rename_parts(d: JsonNode, gid: string, ren: Table[string, string]) =
  ## Everything naming gear `gid`'s part `a` names `ren[a]` (all at once: no chains): steps,
  ## reads, lights, controls, knobs to edit; groups' settings (one renamed GONE goes).
  proc walk(n: JsonNode) =
    case n.kind
    of JObject:
      let p = n{"part"}
      if p != nil and p.kind == JString and p.get_str in ren:
        for k in PART_READS:
          if n{k} != nil and n[k].kind == JString and n[k].get_str == gid:
            n["part"] = %ren[p.get_str]
            break
      let s = n{"sets"}
      if s != nil and s.kind == JObject and s{gid} != nil and s[gid].kind == JObject:
        var now = new_j_object()
        for pid, v in s[gid].pairs:
          let to = ren.get_or_default(pid, pid)
          if to != GONE: now[to] = v
        s[gid] = now
      for _, v in n.pairs: walk(v)
    of JArray:
      for v in n: walk(v)
    else: discard
  walk(d)

proc rename_options(d: JsonNode, gid, lid: string, ren: Table[string, string]) =
  ## Everything naming an option of gear `gid`'s list `lid` names the one `ren` says: a Pick
  ## step's, a condition's, a light's colors and labels by option, groups' settings.
  proc mapped(v: JsonNode): JsonNode =
    if v != nil and v.kind == JString and v.get_str in ren: %ren[v.get_str] else: v
  proc reads(r: JsonNode): bool = r.is_read("option") and r["option"].get_str == gid and r["part"].get_str == lid
  proc walk(n: JsonNode) =
    case n.kind
    of JObject:
      if n{"op"}.get_str == "pick" and n{"gear"}.get_str == gid and n{"part"}.get_str == lid and n{"option"} != nil:
        n["option"] = mapped(n["option"])
      let e = n{"eq"}
      if e != nil and e.kind == JArray and e.len == 2 and e[0].reads: e.elems[1] = mapped(e[1])
      if n{"by"}.reads:
        for key in ["colors", "labels"]:
          if n{key} != nil and n[key].kind == JObject:
            var now = new_j_object()
            for o, v in n[key].pairs:
              let to = ren.get_or_default(o, o)
              if to != GONE: now[to] = v
            n[key] = now
      let s = n{"sets"}{gid}
      if s != nil and s.kind == JObject and s{lid} != nil: s[lid] = mapped(s[lid])
      for _, v in n.pairs: walk(v)
    of JArray:
      for v in n: walk(v)
    else: discard
  walk(d)

proc part_refs(d: JsonNode, gid: string): HashSet[string] =
  ## The parts of gear `gid` something names (a step, a read, a light, a control, a group).
  proc walk(n: JsonNode, r: var HashSet[string]) =
    case n.kind
    of JObject:
      let p = n{"part"}
      if p != nil and p.kind == JString:
        for k in PART_READS:
          if n{k}.get_str("") == gid: r.incl p.get_str
      if n{"sets"}{gid} != nil and n["sets"][gid].kind == JObject:
        for pid, _ in n["sets"][gid].pairs: r.incl pid
      for _, v in n.pairs: walk(v, r)
    of JArray:
      for v in n: walk(v, r)
    else: discard
  walk(d, result)

proc part_word(g, p: JsonNode): string =
  ## A part as the panel names it (one toggle or list alone goes by its gear's name).
  p.name_of(if g.parts(g.part_kind(p.part_id)).len == 1: g.name_of(p.part_id) else: p.part_id)

proc new_problems*(before, after: JsonNode): seq[Problem] =
  ## What `after` has to fix that `before` didn't.
  var was: HashSet[string]
  for p in before.problems: was.incl p.what & "\n" & p.text
  for p in after.problems:
    if p.what & "\n" & p.text notin was: result.add p

proc carry(old_p, now_p: JsonNode, kind: string, opts: Table[string, string]) =
  ## What the user gave a part that goes with it: its own steps, where it starts (a list's,
  ## one of its options: `opts` says which), its options' When chosen and the groups they name.
  case kind
  of TOGGLES:
    for k in ["do_on", "do_off", "start"]:
      if old_p{k} != nil: now_p[k] = old_p[k].copy
  of LISTS:
    let st = old_p{"start"}.get_str("")
    if st != "" and opts.get_or_default(st, GONE) != GONE: now_p["start"] = %opts[st]
    for o in old_p.options:
      let to = opts.get_or_default(o{"id"}.get_str, GONE)
      if to == GONE: continue
      let n = now_p.find_option(to)
      if n == nil: continue
      for k in ["do", "group"]:
        if o{k} != nil: n[k] = o[k].copy
  of KNOBS:
    if old_p{"start"} != nil: now_p["start"] = old_p["start"].copy
  of PADS:
    if old_p{"do"} != nil: now_p["do"] = old_p["do"].copy
  else: discard

# --- Change…: another device in its place ----------------------------------------------------------

proc all_chars_in(s: string, cs: set[char]): bool =
  for c in s:
    if c notin cs: return false
  true

proc default_named*(d: JsonNode, gid: string): bool =
  ## Gear still called what it was given (its device's name, or "Gear", or a starter's, with a
  ## number after it when there were two): not a name the user gave it.
  let n = d.gear(gid){"name"}.get_str("")
  var bases = @["Gear"]
  let k = d.gear(gid).listed_device
  if k >= 0: bases.add known_devices[k].name
  for (_, t, _) in TEMPLATES: bases.add t.split(' ')[0]
  for b in bases:
    if n == b: return true
    if n.starts_with(b & " ") and n.len > b.len + 1 and n[b.len + 1 .. ^1].all_chars_in(Digits): return true
  false

proc replace_device*(d: JsonNode, gid: string, k: int) =
  ## Gear `gid` becomes device `k` of the gear list: its parts the device's, its id, channel and
  ## a name of its own kept (else the device's), everything using a part going on to the
  ## device's that matches it, or left to pick again.
  let old = d.stored_gear(gid)
  if old == nil or gid == PEDAL_ID or k notin 0 ..< known_devices.len: return
  let named = not d.default_named(gid)
  var now = listed_gear(k).copy
  let pm = match_parts(old, now)
  var ren: Table[string, string]
  for kind in PART_KINDS:
    for p in old.parts(kind): ren[p.part_id] = pm.get_or_default(p.part_id, GONE)
  d.rename_parts(gid, ren)                  # (its parts' own steps too: they go along)
  var opts: Table[string, Table[string, string]]
  for p in old.parts(LISTS):
    let to = ren[p.part_id]
    if to == GONE: continue
    var m = match_options(p, now.find_in(LISTS, to))
    for o in p.options:
      if o{"id"}.get_str notin m: m[o{"id"}.get_str] = GONE
    d.rename_options(gid, to, m)
    opts[p.part_id] = m
  let was = d.stored_gear(gid).copy
  for kind in PART_KINDS:
    for p in was.parts(kind):
      let to = ren[p.part_id]
      if to != GONE: carry(p, now.find_in(kind, to), kind, opts.get_or_default(p.part_id))
  var names: seq[string]
  for oid, o in d["gear"].pairs:
    if oid != gid: names.add o{"name"}.get_str
  now["name"] = %(if named: was{"name"}.get_str else: unique_name(names, known_devices[k].name))
  now["channel"] = %was{"channel"}.get_int(now{"channel"}.get_int(1))
  if was{"follows"}.get_bool(false): now["follows"] = %true          # (the user's: the list says none)
  if was{"refresh"} != nil and now.pads.len > 0: now["refresh"] = was["refresh"]
  now["device"] = %known_devices[k].id
  now["device_hash"] = %known_map_hash(k)
  d["gear"][gid] = now
  d.prune

type ReplacePlan* = object
  ## What Change… would do, before it's done.
  name*: string            ## what the gear will be called
  named*: bool             ## its own name, kept
  channel*: int            ## the channel it keeps
  kept*: seq[string]       ## the parts used that carry over: "Preset", "Snapshot → Scene"
  more*: int               ## and how many others carry over, used nowhere yet
  lost*: seq[string]       ## the parts used that the other device has none of
  unpicked*: seq[Problem]  ## what's left to pick again
  doc*: JsonNode           ## the rig after it

proc replace_plan*(d: JsonNode, gid: string, k: int): ReplacePlan =
  let old = d.stored_gear(gid)
  if old == nil: return
  let after = d.copy
  after.replace_device(gid, k)
  let now = after.gear(gid)
  result.doc = after
  result.name = now{"name"}.get_str
  result.named = not d.default_named(gid)
  result.channel = now{"channel"}.get_int(1)
  let used = d.part_refs(gid)
  let pm = match_parts(old, listed_gear(k))
  for kind in PART_KINDS:
    for p in old.parts(kind):
      let to = pm.get_or_default(p.part_id, "")
      if p.part_id notin used:
        if to != "": inc result.more
        continue
      let w = part_word(old, p)
      if to == "": result.lost.add w
      else:
        let w2 = part_word(now, now.find_in(kind, to))
        result.kept.add(if w2 == w: w else: w & " → " & w2)
  result.unpicked = new_problems(d, after)

# --- Update to the list's map ------------------------------------------------------------------------

type UpdateItem* = object
  ## A part the list's map has otherwise than the gear, or the gear lacks.
  kind*, id*: string
  name*: string            ## the list's name for it
  added*: bool             ## the gear has none of it
  what*: string            ## how the gear's differs ("Snap here", "CC 70 here, 69 in the list")

proc bare(p: JsonNode, kind: string): JsonNode =
  ## A part without what the user gives it (its steps, where it starts): what a map says.
  result = p.copy
  for k in ["do_on", "do_off", "start", "do"]: result.drop k
  if kind == LISTS:
    for o in result{"options"}.get_elems:
      for k in ["do", "group"]: o.drop k

proc how_it_differs(mine, theirs: JsonNode, kind: string): string =
  var bits: seq[string]
  let (a, b) = (mine{"name"}.get_str(""), theirs{"name"}.get_str(""))
  if a != b: bits.add (if a == "": "no name" else: "“" & a & "”") & " here"
  if mine{"cc"} != theirs{"cc"}:
    bits.add (if mine{"cc"} == nil: "no CC" else: "CC " & $mine["cc"]) & " here, " &
             (if theirs{"cc"} == nil: "none" else: $theirs["cc"]) & " in the list"
  if kind == LISTS:
    let (n, m) = (mine.options.len, theirs.options.len)
    if n != m: bits.add $n & " options here, " & $m & " in the list"
    elif bare(mine, kind){"options"} != bare(theirs, kind){"options"}: bits.add "its options otherwise"
    if mine{"send"} != theirs{"send"}: bits.add "sent otherwise"
  if bits.len == 0: bits.add "set otherwise"
  bits.join("; ")

proc update_items*(d: JsonNode, gid: string): seq[UpdateItem] =
  ## Where gear `gid` and the gear list's map of its device differ: the map's parts it lacks
  ## (by id), and those it has otherwise. Nothing when the list no longer has its device, or
  ## when its map is as it was when the gear was added or last updated (its `device_hash`):
  ## then every difference is the user's own (a part renamed, given another CC, deleted).
  let g = d.stored_gear(gid)
  let k = g.listed_device
  if k < 0 or g{"device_hash"}.get_str == known_map_hash(k): return
  let lib = listed_gear(k)
  for kind in PART_KINDS:
    for q in lib.parts(kind):
      let p = g.find_in(kind, q.part_id)
      let name = part_word(lib, q)
      if p == nil: result.add UpdateItem(kind: kind, id: q.part_id, name: name, added: true)
      elif bare(p, kind) != bare(q, kind):
        result.add UpdateItem(kind: kind, id: q.part_id, name: name, what: how_it_differs(p, q, kind))

proc apply_update*(d: JsonNode, gid: string, picked: seq[string]) =
  ## The list's parts `picked` (ids) into gear `gid`: one it lacks after its others of the kind,
  ## one it has otherwise in its place, with what the user gave it (its steps, where it
  ## starts, its options' When chosen: by option id); what used an option the list's lacks
  ## is left to pick again.
  let g = d.stored_gear(gid)
  let k = g.listed_device
  if k < 0: return
  g["device_hash"] = %known_map_hash(k)    # (the list's map seen: what's left unpicked stays the user's)
  if picked.len == 0:
    d.prune
    return
  let lib = listed_gear(k)
  for kind in PART_KINDS:
    for q in lib.parts(kind):
      if q.part_id notin picked: continue
      let p = g.find_in(kind, q.part_id)
      let now = q.copy
      if p == nil:
        if g{kind} == nil or g[kind].kind != JArray: g[kind] = new_j_array()
        g[kind].add now
        continue
      var opts: Table[string, string]
      if kind == LISTS:
        for o in p.options:
          let oid = o{"id"}.get_str
          opts[oid] = if now.find_option(oid) != nil: oid else: GONE
      carry(p, now, kind, opts)
      for i in 0 ..< g[kind].len:
        if g[kind][i].part_id == q.part_id: g[kind].elems[i] = now
  d.prune
