## Selecting things, and picking one for the panel (a target, a source, a mirror). (Part of
## main.nim, which includes it.)

# --- selecting and picking ------------------------------------------------------------------------

proc same(a, b: Sel): bool = a.t == b.t and a.id == b.id

proc select(t, id: string, push_history: bool) =
  inc selects
  let s = if t == "gear" and id == PEDAL_ID: Sel(t: "rig", id: "0")   # the Pedal: Cap'n's panel (its parts)
          else: Sel(t: t, id: id)
  if s.t != "": panel_open = true          # (a narrow window: over the pedal; again when it's selected already)
  if same(sel, s): return
  if push_history and sel.t != "":
    var here = sel
    here.scroll = panel_scroll()
    hist.add here
  elif not push_history: hist = @[]
  if hist.len > 20: hist = hist[^20 .. ^1]
  sel = s
  if s.t == "pad":                         # a MiniLab's pad: its bank drawn
    let k = s.id.find('/')
    if k > 0:
      let g = doc.gear(s.id[0 ..< k])
      for n, p in g.pads:
        if p.part_id == s.id[k + 1 .. ^1] and g.dialect == "minilab3": lab_bank[s.id[0 ..< k]] = n div PADS_A_BANK

proc pad_name(key: string): string =
  ## A pad's name ("A1"), by "gear/pad".
  let k = key.find('/')
  let pid = key[k + 1 .. ^1]
  doc.gear(key[0 ..< k]).find_part(pid).name_of(pid)

proc label_text(c: JsonNode): string =
  ## A switch's label as words: "" without one, "…" for one that changes.
  let l = c{"label"}
  if l == nil: "" elif l.kind == JString: l.get_str else: "…"

proc moves_text(c: JsonNode): string =
  ## What an expression jack does, for the drawing: "Amp Volume", "switch".
  if c{"on"}{"press"} != nil: return "switch"
  let xs = c{"on"}{"change"}.get_elems
  if xs.len == 0: return "unused"
  let g = doc.gear(xs[0]{"gear"}.get_str)
  result = if g == nil: "a knob" else: doc.ref_text(xs[0]{"gear"}.get_str, xs[0]{"part"}.get_str)
  if xs.len > 1: result &= " +" & $(xs.len - 1)

proc sel_label(s: Sel): string =
  case s.t
  of "switch":
    let l = label_text(ctl_of(s))
    "Footswitch " & s.id & (if l != "": " · " & l else: "")
  of "exp":
    "Expression pedal " & s.id
  of "enc": "Encoder"
  of "pad": "Pad " & pad_name(s.id)
  of "dial":
    let k = s.id.find('/')
    let g = doc.gear(s.id[0 ..< k])
    g.name_of(s.id[0 ..< k]) & " " & g.find_part(s.id[k + 1 .. ^1]).name_of("?")
  of "page":
    let (owner, id) = page_split(s.id)
    let k = doc.page_index(id, owner)
    (if owner == PEDAL_ID: "" else: doc.gear(owner).name_of(owner) & " ") &
      "Page: " & (if k >= 0: doc.pages(owner)[k].name_of(id) else: "?")
  of "settings": "Settings"
  of "rig": CAPN
  of "screen": "Screen"
  of "gear": doc.gear(s.id).name_of(s.id)
  of "group": doc.group(s.id).name_of(s.id)
  else: ""

proc is_control(t: string): bool = t in ["switch", "exp", "enc", "pad"]

proc mirrorable(t: string): bool = is_control(t) or t == "dial"
  ## One to pick for a control to mirror: the pedal's, a pad, a controller's knob, fader or encoder.

proc drawn_at(c: JsonNode): (string, string) =
  ## Where a control is on the drawing.
  drawn_slot(c.slot_of)

proc slot_name(s: Slot): string =
  ## A place as the panel names it: "Footswitch 3 · BST", "Expression pedal 1", "Pad A1".
  case s.kind
  of "switch":
    let l = label_text(doc.control(s, page_of(s)))
    "Footswitch " & $s.index & (if l != "": " · " & l else: "")
  of "expression": "Expression pedal " & $s.index
  of "pad":                                   # ("Pad A1"; a pad already called "Pad 1" stays so)
    let n = pad_name(s.pad)
    (if n.to_lower_ascii.starts_with("pad"): n else: "Pad " & n)
  of "encoder": (if s.pad == "": "The encoder" else: sel_label(Sel(t: "dial", id: s.pad)))
  else: sel_label(Sel(t: "dial", id: s.pad))

proc in_sentence(name: string): string =
  ## A place's name inside a sentence: "the encoder", not "The encoder".
  if name.starts_with("The "): "the " & name[4 .. ^1] else: name

proc slot_short(s: Slot): string =
  ## A place as a link mark names it: its label, else "FS3", "EXP 1", "ENC", the pad's name.
  case s.kind
  of "switch":
    let l = label_text(doc.control(s, page_of(s)))
    if l != "": l else: "FS" & $s.index
  of "expression": "EXP " & $s.index
  of "encoder": (if s.pad == "": "ENC" else: sel_label(Sel(t: "dial", id: s.pad)))
  of "pad":
    let l = doc.control(s, page_of(s)){"label"}.get_str
    if l != "": l else: pad_name(s.pad)
  else: sel_label(Sel(t: "dial", id: s.pad))

proc same_mark(s: Slot, bare = false): VNode =
  ## A control that mirrors another: a small link mark and what it mirrors, in its
  ## top right corner (`bare`: the mark alone, for a cell already named as what it mirrors).
  let t = doc.same_of(s, page_of(s))
  if t.kind == "": return nil
  build_html(span(class = "samemark", title = "Mirrors " & in_sentence(slot_name(t)))):
    text(if bare: "⇄" else: "⇄ " & slot_short(t))

proc cell_name(s: string): VNode =
  ## A controller cell's name, its font shrunk to fit the cell (app.css `.dialc span`:
  ## its length in characters, `--n`), no smaller than the value under it.
  build_html(span(text s)).styled("--n:" & $max(1, s.rune_len))

proc same_knob(t: Slot): (string, string) =
  ## The first gear knob the control in place `t` turns (("", "") none): what a knob
  ## mirroring it shows.
  for a in doc.control(t, page_of(t)){"on"}{"change"}.get_elems:
    if a{"op"}.get_str == "knob": return (a{"gear"}.get_str, a{"part"}.get_str)

proc pedal_links(n: JsonNode): seq[(string, string)] =
  ## Where the Pedal's parts `n` names are on the drawing: a switch (a jack,
  ## the encoder) whose states they are, else the pedal's body.
  for pid in pedal_refs(n):
    let c = doc.states_control(pid)
    let t = if c == nil: ("rig", "0") else: drawn_at(c)
    if t notin result: result.add t

proc links(s: Sel): seq[(string, string)] =
  ## Everything one thing is connected to: what lights up on the left (the
  ## Pedal's parts: on the drawing).
  if s.t == "": return
  if is_control(s.t):
    let c = ctl_of(s)
    for t in c.control_targets:
      if t != ("gear", PEDAL_ID): result.add t
    if c.same_as != nil: result.add drawn_slot(c.same_as.same_slot)    # what it's the same as,
    for f in doc.followers(slot_of_sel(s)):                            # and what's the same as it
      if drawn_at(f) notin result: result.add drawn_at(f)
    for t in pedal_links(c):
      if t != (s.t, s.id) and t notin result: result.add t
    if c.has_states:                       # what reads or sets its states
      let me = states_list_id(c)
      for x in doc{"controls"}.get_elems:
        if x == c or me notin pedal_refs(x): continue
        let t = drawn_at(x)
        if t notin result: result.add t
    return
  if s.t == "dial":
    let k = s.id.find('/')
    for (kg, _) in doc.dial_knobs(s.id[0 ..< k], s.id[k + 1 .. ^1], cur_page(s.id[0 ..< k])):
      if kg != "" and ("gear", kg) notin result: result.add ("gear", kg)
    let t = doc.same_of(doc.dial_slot(s.id[0 ..< k], s.id[k + 1 .. ^1]), page_of(doc.dial_slot(s.id[0 ..< k], s.id[k + 1 .. ^1])))
    if t.kind != "": result.add drawn_slot(t)
    return
  if s.t == "gear":
    for t in doc.dials_moving(s.id): result.add t
  if s.t == "group":
    for id, _ in doc.group(s.id){"sets"}.get_fields: result.add ("gear", id)
  if s.t in ["gear", "group"]:
    for i in 1 .. drawn.switches:
      let c = doc.control(sw_slot(i), page_of(sw_slot(i)))
      if c != nil and (s.t, s.id) in c.control_targets: result.add ("switch", $i)
    let e = doc.control(ENC_SLOT, page_of(ENC_SLOT))
    if e != nil and (s.t, s.id) in e.control_targets: result.add ("enc", "0")
    for j in 1 .. drawn.jacks:
      let c = doc.control(exp_slot(j))
      if c != nil and (s.t, s.id) in c.control_targets: result.add ("exp", $j)
    for c in doc{"controls"}.get_elems:
      if c{"kind"}.get_str == "pad" and (s.t, s.id) in c.control_targets: result.add ("pad", c.slot_of.pad)
  if s.t == "gear":
    for gid in doc.groups_with(s.id): result.add ("group", gid)

proc choosing(): bool = picking != nil or group_edit != ""
  ## Picking something for the right, or choosing a group's gear: a click on
  ## the left is that, not a press.

proc source_parts(gid: string, own = "", pads = false): seq[JsonNode] =
  ## Gear's toggles and lists a control's state can come from (not its own states: `own`); `pads`, its
  ## pads too (a footswitch following one's color).
  let g = doc.gear(gid)
  if g == nil: return
  for k in [TOGGLES, LISTS]:
    for x in g.use_parts(k, PU_SET):
      if not (gid == PEDAL_ID and x{"id"}.get_str == own): result.add x
  if pads and doc.computer_pads(gid):           # (not pads the pedal plays and colors)
    for x in g.pads: result.add x

proc source_kind(gid, pid: string): string =
  ## What following this part of gear is (State's `StateFrom.kind`).
  let k = doc.gear(gid).part_kind(pid)
  if k == TOGGLES: "toggle" elif k == PADS: "pad" else: "list"

proc pick_ok(t, id: string): bool =
  if picking.ctl_ok != nil: false
  elif picking.src_ctl != nil: t == "group" or (t == "gear" and source_parts(id, pads = picking.src_pads).len > 0)
  elif picking.want == W_GROUP: t == "group"
  else: t == "gear" and doc.gear(id).can_use(picking.want, picking.use) and not (picking.no_memory and doc.gear(id).is_memory)

proc control_at(t, id: string): JsonNode =
  ## The control a drawing item is (on the page shown).
  case t
  of "switch": doc.control(sw_slot(parse_int(id)), page_of(sw_slot(parse_int(id))))
  of "exp": doc.control(exp_slot(parse_int(id)))
  of "enc": doc.control(ENC_SLOT, page_of(ENC_SLOT))
  of "pad": doc.control(Slot(kind: "pad", pad: id), page_of(Slot(kind: "pad", pad: id)))
  else: nil

proc control_pick(t, id: string): (string, string) =
  ## What clicking a control picks now (("", "") nothing).
  if picking == nil or picking.part_done == nil or picking.want == W_GROUP or picking.ctl_ok != nil: return
  let (g, p) = doc.control_pick(control_at(t, id), picking.want, picking.use)
  if g == "" or (picking.no_memory and doc.gear(g).is_memory): return
  (g, p)

proc pedal_pickable(): bool =
  ## The pedal's body picks the Pedal (then which of its parts).
  picking != nil and pick_ok("gear", PEDAL_ID)

proc screen_binds(): seq[string] =
  ## What the pedal's screen stands for in this pick (`SCREEN_BINDS`: the Pedal's parts it
  ## shows; today its tuner): those the pick takes, a part at once.
  if picking == nil or picking.part_done == nil or picking.ctl_ok != nil or picking.want == W_GROUP or
     picking.no_memory or not drawn.screen: return
  for pid in SCREEN_BINDS:
    if pid notin lacking and doc.part_fits(PEDAL_ID, pid, picking.want, picking.use): result.add pid

var pedal_shown: HashSet[string]   ## groups whose Pedal's own settings are shown, its body clicked
                                   ## with none set yet (the editor's: never in the rig)

proc pedal_in(grp: string): bool =
  ## The Pedal itself in a group (its body marked, its own settings in the group's panel).
  doc.pedal_own_in(grp) or grp in pedal_shown and doc.group(grp){"sets"}{PEDAL_ID} != nil

proc screen_tuner(): bool =
  ## Choosing a group's gear, the screen stands for the tuner (the body for the Pedal's own parts).
  group_edit != "" and drawn.screen and PEDAL_TUNER notin lacking

proc screen_bind(): string =
  ## The one the screen shows and a click on it picks now ("": none: the screen is the pedal's body).
  result = bind_shown(screen_binds(), now_ms())
  bind_was = result

proc drawing_offers(): bool =
  ## The pedal drawing has something the picker takes: the Pedal, or a switch.
  if picking == nil or picking.want == W_GROUP: return false
  if picking.ctl_ok != nil: return true
  if pedal_pickable() or screen_binds().len > 0: return true
  for c in doc{"controls"}.get_elems:
    if c{"page"} != nil and c["page"].get_str != cur_page(c.owner_of): continue
    let (t, id) = drawn_at(c)
    if control_pick(t, id)[0] != "": return true

proc drawn_control(t, id: string): JsonNode =
  ## The control a drawn item is, a controller's knob or fader too.
  if t == "dial": ctl_of(Sel(t: t, id: id)) else: control_at(t, id)

proc group_entry_class(t, id: string): string =
  ## Choosing a group's gear: a control in the group ("member"), one a click adds ("out"), or one
  ## that stands for nothing a group sets ("dimmed").
  let c = drawn_control(t, id)
  let (g, p) = doc.control_entry(c)
  if g == "" or doc.stands_for(c).kind == "": return "dimmed"
  if doc.group(group_edit){"sets"}{g}{p} != nil: "member" else: "out"

proc start_pick(key, prompt: string, want: Want, current: seq[(string, string)], many: bool,
                done: proc (t, id: string), no_memory = false, use = PU_READ,
                part_done: proc (gid, pid: string) = nil, part = "",
                ctl_ok: proc (t, id: string): string = nil, ctl_words = "It can't mirror that") =
  if picking != nil and picking.key == key:
    picking = nil
    return
  group_edit = ""
  # Made: the panel shown again (a narrow window's was put aside), what it was picked for focused.
  proc made() =
    panel_open = true
    pick_focus = key
  let done_then = proc (t, id: string) =
    done(t, id)
    made()
  var part_then: proc (gid, pid: string) = nil
  if part_done != nil:
    part_then = proc (gid, pid: string) =
      part_done(gid, pid)
      made()
  picking = Pick(key: key, prompt: prompt, want: want, current: current, many: many, done: done_then,
                 no_memory: no_memory, use: use, part_done: part_then, part: part, ctl_ok: ctl_ok,
                 ctl_words: ctl_words)

proc click_item(t, id: string) =
  if picking != nil and picking.src_ctl != nil and mirrorable(t):   # State: a control
    let why = picking.src_ctl(t, id)
    if why == "":
      let p = picking
      picking = nil
      p.done(t, id)
    else: say("Its state can't come from that: " & why & ". Esc stops.")
    return
  if picking != nil and picking.ctl_ok != nil:     # a control to mirror: the control itself
    let why = if mirrorable(t): picking.ctl_ok(t, id) else: "pick one of the controls"
    if why == "":
      let p = picking
      picking = nil
      p.done(t, id)
    else: say(picking.ctl_words & ": " & why & ". Esc stops.")
    return
  if picking != nil:
    if is_control(t):
      let (g, pid) = control_pick(t, id)
      if g != "":
        let p = picking
        picking = nil
        p.part_done(g, pid)
        return
    elif t == "screen" and screen_bind() != "":     # the screen: what it shows (the tuner)
      let (p, pid) = (picking, screen_bind())
      picking = nil
      p.part_done(PEDAL_ID, pid)
      return
    elif t == "rig" and pedal_pickable():
      let p = picking
      picking = nil
      p.done("gear", PEDAL_ID)
      return
    if pick_ok(t, id):
      let p = picking
      picking = nil
      p.done(t, id)
    else: say("Pick one of the ones marked on the left, or Esc to stop.")
    return
  if group_edit != "":
    if t == "gear":
      if doc.gear(id).group_sets_any: edit(proc (d: JsonNode) = d.toggle_member(group_edit, id))
      else: say(doc.gear(id).name_of(id) & " has nothing a group sets itself: click its pads, knobs or faders.")
    elif t == "rig":
      let (grp, was) = (group_edit, pedal_in(group_edit))
      if was: pedal_shown.excl grp else: pedal_shown.incl grp
      edit(proc (d: JsonNode) = d.toggle_pedal_own(grp, was))
    elif t == "screen" and screen_tuner():
      edit(proc (d: JsonNode) = d.toggle_member_part(group_edit, PEDAL_ID, PEDAL_TUNER))
    elif mirrorable(t):
      # (A control: in the group as itself, under its own gear, standing for what it does:
      # dsl/SCHEMA-V1.md §3.)
      if group_entry_class(t, id) != "dimmed":
        let c = drawn_control(t, id)
        edit(proc (d: JsonNode) = d.toggle_entry(group_edit, c))
      else: say("That sets nothing a group can: add the gear it acts on instead.")
    else: say("Click gear, a control or the pedal to add or remove it; then Done.")
    return
  select(t, id)

proc to_play() =
  ## The picker off: Play, and nothing selected (the panel: a line on selecting and the MIDI log; a narrow
  ## window's, over the pedal, closed to play it).
  click_use = CLICK_PLAY
  sel = Sel()
  hist = @[]
  panel_open = false

proc quiet(): bool = click_use == CLICK_PLAY
  ## Play: the left shows only what's live (lit switches, gear's state, the
  ## screen), not what's related to the selection, nor its lines. What a
  ## ⌘-click selected is still marked, while the panel shows it.

proc item_class(t, id: string, rel: seq[(string, string)]): string =
  if picking != nil and picking.src_ctl != nil and mirrorable(t):
    return if picking.src_ctl(t, id) == "": (if (t, id) in picking.current: "target current" else: "target")
           else: "dimmed"
  if picking != nil and picking.ctl_ok != nil:
    if mirrorable(t) and picking.ctl_ok(t, id) == "":
      return if (t, id) in picking.current: "target current" else: "target"
    return "dimmed"
  if picking != nil:
    if t == "rig":                                   # the drawing's body (or App's box): the Pedal
      if not pedal_pickable(): return "dimmed"
      return if ("gear", PEDAL_ID) in picking.current: "target current" else: "target"
    if is_control(t):
      let (g, p) = control_pick(t, id)
      if g == "": return "dimmed"
      # "now": what it acts on is what the picker has (that gear, and that part when it has one)
      let now = ("gear", g) in picking.current and g != PEDAL_ID and (picking.part == "" or p == picking.part)
      return if now: "target current" else: "target"
    if not pick_ok(t, id): return "dimmed"
    return if (t, id) in picking.current: "target current" else: "target"
  if group_edit != "":
    if mirrorable(t): return group_entry_class(t, id)
    if t != "gear": return "dimmed"
    if not doc.gear(id).group_sets_any:             # (a controller: in it while its controls are)
      return if doc.group(group_edit){"sets"}{id} != nil: "member" else: "dimmed"
    return if doc.group(group_edit){"sets"}{id} != nil: "member" else: "out"
  if sel.t == t and sel.id == id: return "sel"
  if quiet(): return ""
  if (t, id) in rel: return "rel"
  ""
