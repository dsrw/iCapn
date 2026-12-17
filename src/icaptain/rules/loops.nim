## Steps that run steps, in a loop: an option's When chosen steps choosing
## another option whose steps choose the first again, a toggle's When it
## turns on steps turning it on again. On the pedal such a chain stops at
## `MaxNesting` (rules/program); here it's found in the document, so the
## lowering (rules/v1) and the editor refuse it before it gets there.
##
## Each value a part can be given is a node: a list's option ("amp/option=lead"),
## a toggle on or off ("drive/on=on"). A node's edges are what its own steps
## (and an option's `turns_on`) give a value to. Branches of If and Depending
## steps all count (a loop a condition happens to stop is still refused);
## steps after a delay (`after`, timers) don't, since they run on their own
## later, not inside the steps that started them.
##
## Shared by the lowering and the editor (std/json only).

import std/[json, tables, sets]
import ./parts

type
  Node* = object
    gear*, part*, value*: string    ## value: an option's id, or "on" / "off"

proc key(n: Node): string = n.gear & "/" & n.part & "=" & n.value

proc gear_of(doc: JsonNode, gid: string): JsonNode =
  if gid == PedalId: pedal_gear(doc) else: doc{"gear"}{gid}

proc list_values(doc: JsonNode, gid, pid: string): seq[string] =
  let g = doc.gear_of(gid)
  g.find_in(Lists, pid).option_ids

proc group_nodes(doc: JsonNode, id: string, clear: bool, into: var seq[Node]) =
  ## What applying (or clearing) a group gives a value to.
  for gid, s in doc{"groups"}{id}{"sets"}.get_fields:
    let g = doc.gear_of(gid)
    for pid, v in s.get_fields:
      case g.part_kind(pid)
      of Lists:
        if not clear and v.kind == JString: into.add Node(gear: gid, part: pid, value: v.get_str)
      of Toggles:
        if v.kind == JBool:
          if clear:
            if v.get_bool: into.add Node(gear: gid, part: pid, value: "off")
          else: into.add Node(gear: gid, part: pid, value: (if v.get_bool: "on" else: "off"))
      else: discard

proc named_groups*(doc: JsonNode, r: JsonNode): seq[string] =
  ## The groups a list's options name (`group`), for a step applying "the
  ## group a list names" (`{"option": g, "part": l}`).
  if r == nil or r.kind != JObject: return
  let g = doc.gear_of(r{"option"}.get_str)
  for o in g.find_in(Lists, r{"part"}.get_str).options:
    let x = o{"group"}.get_str("")
    if x != "" and x notin result: result.add x

proc step_nodes*(doc: JsonNode, steps: JsonNode, into: var seq[Node]) =
  ## Every value these steps (and their branches) can give a part right away.
  for a in steps.get_elems:
    let gid = a{"gear"}.get_str("")
    let pid = a{"part"}.get_str("")
    case a{"op"}.get_str
    of "pick":
      let o = a{"option"}
      if a{"send"}.get_bool(true) == false: discard          # only remembered: runs nothing
      elif o != nil and o.kind == JString: into.add Node(gear: gid, part: pid, value: o.get_str)
      else:
        for v in doc.list_values(gid, pid): into.add Node(gear: gid, part: pid, value: v)
    of "next", "prev":
      for v in doc.list_values(gid, pid): into.add Node(gear: gid, part: pid, value: v)
    of "turn":
      let on = a{"on"}
      if on != nil and on.kind == JBool: into.add Node(gear: gid, part: pid, value: (if on.get_bool: "on" else: "off"))
      else:
        into.add Node(gear: gid, part: pid, value: "on")
        into.add Node(gear: gid, part: pid, value: "off")
    of "toggle":
      into.add Node(gear: gid, part: pid, value: "on")
      into.add Node(gear: gid, part: pid, value: "off")
    of "apply", "clear":
      let gr = a{"group"}
      let ids = if gr != nil and gr.kind == JString: @[gr.get_str] else: doc.named_groups(gr)
      for id in ids: doc.group_nodes(id, a["op"].get_str == "clear", into)
    of "cycle":
      for id in a{"groups"}.get_elems: doc.group_nodes(id.get_str, false, into)
    of "if":
      doc.step_nodes(a{"then"}, into)
      doc.step_nodes(a{"else"}, into)
    of "match":
      for _, xs in a{"cases"}.get_fields: doc.step_nodes(xs, into)
      doc.step_nodes(a{"else"}, into)
    else: discard                       # (after, timers: later, on their own)

proc own_steps*(doc: JsonNode, n: Node): JsonNode =
  ## The steps giving `n` its value runs (nil: none): an option's `do`, a
  ## toggle's `do_on` / `do_off`, a page's `do`.
  let g = doc.gear_of(n.gear)
  case g.part_kind(n.part)
  of Lists:
    let o = g.find_in(Lists, n.part).find_option(n.value)
    if o != nil: o{"do"} else: nil
  of Toggles:
    let t = g.find_in(Toggles, n.part)
    if n.value == "on": t{"do_on"} else: t{"do_off"}
  else: nil

proc edges(doc: JsonNode, n: Node): seq[Node] =
  let g = doc.gear_of(n.gear)
  if g.part_kind(n.part) == Lists:
    # an option turning a toggle on turns every other option's off
    let l = g.find_in(Lists, n.part)
    for o in l.options:
      let t = o{"turns_on"}
      if t != nil:
        result.add Node(gear: t{"gear"}.get_str, part: t{"part"}.get_str,
                        value: (if o{"id"}.get_str == n.value: "on" else: "off"))
  doc.step_nodes(doc.own_steps(n), result)

proc node_name*(doc: JsonNode, n: Node): string =
  ## "Amp: Lead", "Drive on", as the editor names them.
  let g = doc.gear_of(n.gear)
  let p = g.find_part(n.part)
  if p == nil: return n.key
  let name = if n.gear == PedalId: p{"name"}.get_str(n.part) else: g.part_name(n.gear, p)
  case g.part_kind(n.part)
  of Lists:
    let o = p.find_option(n.value)
    name & ": " & (if o != nil: o{"name"}.get_str(n.value) else: n.value)
  else: name & " " & n.value

proc find_loop*(doc: JsonNode): seq[Node] =
  ## A loop of steps running steps (the nodes in order, the first again at
  ## the end), or none.
  var starts: seq[Node]
  for gid, _ in doc{"gear"}.get_fields:
    if gid == PedalId: continue
    let g = doc{"gear"}{gid}
    for l in g.parts(Lists):
      for o in l.options:
        if o{"do"}.get_elems.len > 0 or o{"turns_on"} != nil:
          starts.add Node(gear: gid, part: l.part_id, value: o{"id"}.get_str)
    for t in g.parts(Toggles):
      for (k, v) in [("do_on", "on"), ("do_off", "off")]:
        if t{k}.get_elems.len > 0: starts.add Node(gear: gid, part: t.part_id, value: v)
  let pg = pedal_gear(doc)
  for l in pg.parts(Lists):
    for o in l.options:
      if o{"do"}.get_elems.len > 0: starts.add Node(gear: PedalId, part: l.part_id, value: o{"id"}.get_str)
  for t in pg.parts(Toggles):
    for (k, v) in [("do_on", "on"), ("do_off", "off")]:
      if t{k}.get_elems.len > 0: starts.add Node(gear: PedalId, part: t.part_id, value: v)
  var done: HashSet[string]
  var path: seq[Node]
  var on_path: Table[string, int]
  proc visit(n: Node): bool =
    let k = n.key
    if k in on_path:
      path = path[on_path[k] .. ^1]
      path.add n
      return true
    if k in done: return false
    on_path[k] = path.len
    path.add n
    for m in doc.edges(n):
      if visit(m): return true
    discard path.pop
    on_path.del k
    done.incl k
    false
  for s in starts:
    if visit(s): return path
  @[]

proc loop_text*(doc: JsonNode, loop: seq[Node]): string =
  ## "Choosing Amp: Lead turns Drive on, which chooses Amp: Lead again: a
  ## loop" ("" for none).
  if loop.len < 2: return ""
  proc verb(n: Node): string =
    let g = doc.gear_of(n.gear)
    if g.part_kind(n.part) == Toggles: "turns " & doc.node_name(n)
    else: "chooses " & doc.node_name(n)
  result = (if doc.gear_of(loop[0].gear).part_kind(loop[0].part) == Toggles: "Turning " & doc.node_name(loop[0])
            else: "Choosing " & doc.node_name(loop[0]))
  for k in 1 ..< loop.len - 1: result &= " " & verb(loop[k]) & ", which"
  result &= " " & verb(loop[^1]) & " again: a loop. Take out one of those steps."
