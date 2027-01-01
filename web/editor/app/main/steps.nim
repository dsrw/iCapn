## The pieces a panel is made of: targets, parts picked, a knob's source, the step lists. (Part of
## main.nim, which includes it.)

# The details of each kind of thing.

proc option_pairs(l: JsonNode): seq[(string, string)] =
  for o in l.options: result.add (o{"id"}.get_str, o.name_of("?"))

proc action_pairs(g: JsonNode, prefix = ""): seq[(string, string)] =
  for x in g.actions: result.add (x.part_id, prefix & x.name_of("?"))

proc target_button(key, prompt: string, w: Want, t, id: string, done: proc (t, id: string),
                   no_memory = false, use = PU_READ, part_done: proc (gid, pid: string) = nil,
                   shown = "", part = ""): VNode =
  ## Click, then pick gear (the Pedal too, unless `no_memory`: on the pedal
  ## drawing) or a group on the left. `part_done`: a part at once, picked on
  ## the drawing (a switch's states, or the one part a switch acts on).
  ## `shown`: what it says it has, when not the gear's name.
  let target = if t == "group": doc.group(id) else: doc.gear(id)
  let mem = t != "group" and target.is_memory
  let empty_words = if w == W_GROUP: "Pick a group…" else: "Pick gear…"
  build_html(button(class = "pickbtn" & (if target == nil: " empty" else: "") & (if mem: " mem" else: "") &
                           (if picking != nil and picking.key == key: " active" else: ""),
                   title = "Click, then pick on the left", `data-pk` = key)):
    text(if shown != "": shown elif target != nil: target.name_of(id) else: empty_words)
    proc onclick(ev: Event, v: VNode) =
      # (What it can pick is marked on the left: the banner says what it's for, and + Gear or + Group.)
      let words = case w
        of W_ONOFF: "Pick gear to turn on and off"
        of W_OPTIONS: "Pick gear with options"
        of W_ACTION: "Pick gear with actions"
        of W_KNOB: "Pick gear with a knob"
        of W_STATE: "Pick gear"
        of W_PAD: "Pick gear with pads"
        else: "Pick a group"
      start_pick(key, words & (if w == W_GROUP: ", or + Group for a new one." else: ", or + Gear for new gear."),
                 w, (if id == "": @[] else: @[(t, id)]), false, done, no_memory, use, part_done, part)

proc part_choice_shown(g: JsonNode, kind: string, use: PartUse): bool =
  ## Which of its parts, beside the gear: the Pedal's, gear's knobs and
  ## actions always, other parts when it has two or more of the kind.
  g != nil and (g.is_memory or g.use_parts(kind, use).len >= 2 or kind in [KNOBS, ACTIONS, PADS])

proc part_choice_shown(g: JsonNode, kind: string, use: PartUse, pid: string): bool =
  ## The same, and whenever the part it had is gone (to pick again).
  part_choice_shown(g, kind, use) or (g != nil and g.find_in(kind, pid) == nil and g.use_parts(kind, use).len > 0)

proc part_picker(key, prompt: string, w: Want, gid, pid: string, gear_done: proc (gid: string),
                 part_done: proc (pid: string), no_memory = false, use = PU_READ,
                 both_done: proc (gid, pid: string) = nil): VNode =
  ## Gear (picked on the left), then which of its parts (`use`: those a
  ## picker offers); or both at once on the pedal drawing (`both_done`, else
  ## the gear then the part).
  let g = doc.gear(gid)
  let kind = kind_of(w)
  var both = both_done
  if both == nil:
    both = proc (gid, pid: string) =
      gear_done(gid)
      part_done(pid)
  build_html(span(class = "parts")):
    target_button(key, prompt, w, "gear", gid, proc (t, id: string) = gear_done(id), no_memory, use, both, part = pid)
    if part_choice_shown(g, kind, use, pid):
      let here = g.find_in(kind, pid)
      let none = if here == nil or not here.part_ok(use): @[("", "Pick one…")] else: @[]
      let pairs = g.part_pairs(kind, use).filter_it(it[0] == pid or not g.find_in(kind, it[0]){"follows"}.get_bool(false))
      choice(pid, none & pairs, prompt & ": which", part_done)     # (a switch following X: X itself, not a second name)

type SourceEdit = proc (f: proc (d, v: JsonNode): JsonNode)
  ## Changes a value: `f` gets it and gives the new one.

proc source_editor(key, prompt: string, v: JsonNode, self_read: JsonNode, heard: bool, lo, hi: int,
                   upd: SourceEdit): VNode =
  ## Where a value comes from: a number, stepping, a knob or a number (the
  ## Pedal's too: its brightness, its battery), what came in; all but a
  ## number optionally scaled (0–127 over lo–hi).
  let k = v.source_kind
  if k in ["gear_on", "option"]:                       # (written by "Undo these when let go")
    return build_html(span(class = "hint")): text doc.source_text(v)
  let b = v.source_base
  let (sc, slo, shi) = v.scaled_of
  var kinds: seq[(string, string)]
  if k == "": kinds.add ("", "Something else")
  for (x, t) in SOURCE_KINDS:
    if x == k or x in ["number", "knob"] or (x == "step" and self_read != nil) or
       (x in ["note", "velocity", "channel"] and heard): kinds.add (x, t)
  proc rebase(f: proc (b: JsonNode): JsonNode) =
    upd(proc (d, v: JsonNode): JsonNode =
      let (sc, lo, hi) = v.scaled_of
      with_scale(f(v.source_base), sc, lo, hi))
  build_html(span(class = "source")):
    if kinds.len > 1 or k != "number":
      choice(k, kinds, prompt & ": from", proc (x: string) =
        picking = nil
        upd(proc (d, v: JsonNode): JsonNode =
          let base = new_source(x, self_read, d)
          if x == "number": %clamp(64, lo, hi)
          elif x == "step": base
          else: with_scale(base, sc, (if sc: slo else: lo), (if sc: shi else: hi))))
    case k
    of "number":
      num_in(clamp(b.get_int, lo, hi), prompt, proc (n: int) = upd(proc (d, v: JsonNode): JsonNode = %n), lo, hi)
    of "step":
      num_in(b["add"][1].get_int, prompt & ": by", proc (n: int) =
        rebase(proc (b: JsonNode): JsonNode =
          b["add"].elems[1] = %n
          b), -(hi - lo), hi - lo)
    of "knob":
      part_picker(key & ":src", prompt, W_KNOB, b["knob"].get_str, b["part"].get_str, proc (id: string) =
        rebase(proc (b: JsonNode): JsonNode = %*{"knob": id, "part": doc.gear(id).first_part(KNOBS)}),
        proc (x: string) =
          rebase(proc (b: JsonNode): JsonNode =
            b["part"] = %x
            b))
    else: discard
    if k notin ["number", "step", ""]:
      label(class = "scaled"):
        input(`type` = "checkbox", checked = sc):
          proc onchange(ev: Event, n: VNode) =
            let on = ev.checked_of
            upd(proc (d, v: JsonNode): JsonNode = with_scale(v.source_base, on, lo, hi))
        text "scaled to"
      if sc:
        num_in(slo, prompt & ": scaled from", proc (n: int) =
          upd(proc (d, v: JsonNode): JsonNode = with_scale(v.source_base, true, n, shi)), -127, 127)
        text "–"
        num_in(shi, prompt & ": scaled to", proc (n: int) =
          upd(proc (d, v: JsonNode): JsonNode = with_scale(v.source_base, true, slo, n)), -127, 127)

proc step_kinds(kind: string, depth: int): seq[(string, string)] =
  let paged = doc.page_owners.len > 0
  let grouped = doc.group_ids.len > 0
  for (v, t) in STEP_KINDS:
    if v != kind and v in ["page", "next_page", "prev_page"] and not paged: continue   # (a rig with pages)
    if v != kind and v in ["apply", "clear", "store"] and not grouped: continue     # (a rig with groups)
    if v == kind or v != "if" or depth < MAX_DEPTH: result.add (v, t)

proc steps_changed(d, c: JsonNode, fresh = false, was = true) =
  ## After a step changed: the light follows (`was`: it followed the first
  ## step before). A switch with no light keeps none, unless it just got its
  ## first step; a light of its own stays; one starting with a condition has
  ## nothing to follow, so its light stays too.
  if c{"on"}{"press"}{0}.conditional: return
  if (c{"light"} != nil and was) or (fresh and c{"light"} == nil): d.auto_light(c)

proc steps_any(c: JsonNode): bool =
  ## It does something when pressed.
  c{"on"}{"press"}.get_elems.len > 0

type StepList = object
  ## Steps being edited: a control's (its slot, and its list: "press",
  ## "release", "doubletap", "held:<n>"), or one of the rig's own (`root`:
  ## "start", "touched", "timer:<id>", "hears:<n>"); `path` goes into a
  ## step's branch (an If's "then" or "else"), step by step; `depth`: how
  ## many Ifs deep, an Else if no deeper than its If.
  s: Slot
  evn: string
  root: string
  path: seq[(int, string)]
  depth: int
  skip: int          ## its first steps not shown (a state's link to what it follows: `link_skip`)

proc ctl_steps(s: Slot, evn = "press"): StepList = StepList(s: s, evn: evn)

proc child(at: StepList, k: int, key: string): StepList =
  result = at
  result.skip = 0
  result.path.add (k, key)
  inc result.depth

proc hop(at: StepList, k: int): StepList =
  ## An If's Else, holding its Else if: no deeper.
  result = at
  result.skip = 0
  result.path.add (k, "else")

proc path_key(at: StepList): string =
  for (k, key) in at.path: result &= "/" & $k & "." & key

proc nested(xs: JsonNode, path: seq[(int, string)]): JsonNode =
  ## The list at a path (made if missing).
  result = xs
  for (k, key) in path: result = result[k].branch(key)

proc read_nested(xs: JsonNode, path: seq[(int, string)]): JsonNode =
  ## The list at a path, or nil.
  result = xs
  for (k, key) in path:
    if result == nil or result.kind != JArray or k >= result.len: return nil
    let a = result[k]
    result = a{key}

proc doc_steps_of(root: string): StepList = StepList(root: root, evn: root)

proc edit_steps(at: StepList, f: proc (d, xs: JsonNode)) =
  if at.root != "":
    edit(proc (d: JsonNode) =
      d.pin_state_from(d.control_of_root(at.root))      # (a state's steps: its control's State stays)
      let xs = d.doc_steps(at.root)
      f(d, nested(xs, at.path))
      tidy_steps(xs)
      if xs.len == 0 and at.root in ["start", "touched", "power_changed"]: d.drop at.root
      if at.root.is_part_steps: d.tidy_part_steps(at.root))
  else:
    edit_ctl(at.s, proc (d, c: JsonNode) =
      let had = c.steps(at.evn).len
      let was = d.follows(c)
      f(d, nested(c.steps(at.evn), at.path))
      tidy_steps(c.steps(at.evn))
      if at.evn == "press": d.steps_changed(c, fresh = had == 0, was = was)
      elif at.evn == "release" and c.steps("release").len == 0: c["on"].drop "release")
