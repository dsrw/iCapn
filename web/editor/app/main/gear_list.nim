## Gear from the gear list: Add gear (gear_picker.nim), Change… and Update (gear_change.nim).
## (Part of main.nim, which includes it.)

proc add_gear_clicked() =
  ## New gear: picked for the step asking, if one is, with a part of the kind
  ## it wants; else selected, with Select on (adding is editing: in Play too).
  open_menu = ""
  if group_edit != "":
    say("Finish choosing the group's gear first (Done).")
    return
  if picking != nil and picking.want == W_GROUP:
    say("This step needs a group, not gear.")
    return
  if picking != nil and picking.ctl_ok != nil:
    say("Pick one of the pedal's controls (or Esc).")
    return
  adding = Adding(focus: true)

proc picked_want(): Want =
  ## What the step asking needs of new gear (W_NONE: nothing asks).
  result = if picking != nil: picking.want else: W_NONE
  if result == W_STATE: result = W_ONOFF        # (something with a value: on and off, to start)

proc gear_added(id: string) =
  ## Gear added from Add gear: picked for the step asking, if one is; else selected, with
  ## Select on (adding is editing: in Play too).
  adding = nil
  if picking != nil:
    let p = picking
    picking = nil
    p.done("gear", id)
  else:
    click_use = CLICK_EDIT
    select("gear", id)

proc remember_recent(k: int) =
  ## Device `k` first among the recent (Add gear's Recent: this browser's, the last 6).
  var recent = @[known_devices[k].id]
  for r in ($storage_get(RECENT_GEAR_KEY)).split(','):
    if r != "" and r notin recent and recent.len < 6: recent.add r
  storage_set(RECENT_GEAR_KEY, cstring(recent.join(",")))

proc add_listed(k: int) =
  ## A device from the gear list: new gear with its MIDI and name (or the gear being
  ## filled in), with what the step asking needs if it lacks it; kept among the recent.
  let fill = adding.fill
  let w = picked_want()
  let use = if picking != nil: picking.use else: PU_READ
  var id = fill
  edit(proc (d: JsonNode) =
    if id == "" or d.gear(id) == nil: id = d.add_gear("")
    d.apply_template(id, known_devices[k].id)
    if w != W_NONE and not d.gear(id).can_use(w, use): discard d.add_capability(id, w))
  remember_recent(k)
  gear_added(id)

proc add_starter(tpl: string) =
  ## One set up by hand: a starter (`TEMPLATES`), named as searched.
  let fill = adding.fill
  let name = title_case(adding.query)
  let w = picked_want()
  var id = fill
  edit(proc (d: JsonNode) =
    if id == "" or d.gear(id) == nil: id = d.add_gear(name)
    elif name != "": d.gear(id)["name"] = %name
    d.apply_template(id, tpl)
    if w != W_NONE: discard d.add_capability(id, w))
  gear_added(id)

# --- Add gear: the gear list, searched (gear_picker.nim; ADVANCED-EDITOR.md, "Adding gear") ---

proc focus_picker() {.importjs: "(() => { const i = document.querySelector('.picker input'); if (i) { i.focus(); i.select(); } })()".}
proc on_self(ev: Event): bool {.importjs: "((e) => e.target === e.currentTarget)(#)".}

type PickRow = tuple[device: int, tpl: string]   ## a device of the list (its index), or a starter

proc fits_step(k: int): bool =
  ## Device `k` has what the step asking needs (nothing asks: any).
  let w = picked_want()
  w == W_NONE or listed_gear(k).can_use(w, if picking != nil: picking.use else: PU_READ)

proc picker_sections(): seq[(string, string, seq[PickRow])] =
  ## Add gear's sections: a heading, a line under it, its rows.
  var starters: seq[PickRow]
  for (k, _, _) in TEMPLATES:
    if k != "known": starters.add (-1, k)
  let q = adding.query.strip
  let swap = adding.replace != ""                # Change…: devices only, not the one it is
  let now = if swap: doc.gear(adding.replace).listed_device else: -1
  if swap: starters = @[]
  var devices: seq[PickRow]
  if picking == nil and adding.fill == "" and not swap and not in_plugin() and   # (the plugin runs This device)
     (q == "" and not drawn.present or q != "" and ("icapn".starts_with(squash_words(q)) or "midicaptain".contains(squash_words(q)) or
                                                   squash_words(q) == "pedal")):
    if pedal == nil: devices.add (-1, "dev:connect")
    for (k, _) in SHIPPED: devices.add (-1, "dev:" & k)
  if devices.len > 0: result.add ("iCap'n", "Where the rig runs", devices)
  if q == "":
    if picking == nil:
      var cs: seq[PickRow]
      for k in controllers(): cs.add (k, "")
      result.add ("Controllers", "The pedal reads and lights them", cs)
    var rs, ps: seq[PickRow]
    for id in ($storage_get(RECENT_GEAR_KEY)).split(','):
      let k = known_device(id)
      if k >= 0 and k != now and fits_step(k): rs.add (k, "")
    if rs.len > 0: result.add ("Recent", "", rs)
    for k in popular():
      if k != now and fits_step(k) and (k, "") notin rs: ps.add (k, "")
    result.add ("Popular", "Or search: " & $known_devices.len & " in the gear list", ps)
    if not swap: result.add ("Set it up yourself", "Not in the list? Start from one of these", starters)
  else:
    var hs: seq[PickRow]
    var hidden = 0
    for h in search(q, ($storage_get(RECENT_GEAR_KEY)).split(','), controllers = picking == nil):
      if h.k == now: continue
      if not fits_step(h.k): inc hidden
      elif hs.len < PICKER_ROWS or adding_all: hs.add (h.k, "")
    if hs.len > 0:
      result.add ("", (if hidden > 0: $hidden & " without what the step needs, hidden" else: ""), hs)
    if swap:
      if hs.len == 0: result.add ("Nothing called “" & q & "” in the gear list", "", hs)
    else:
      result.add ((if hs.len == 0: "Nothing called “" & q & "” in the gear list" else: "Not it?"),
                  "Set it up yourself, named “" & title_case(q) & "”", starters)

proc picker_rows(): seq[PickRow] =
  for (_, _, rows) in picker_sections(): result.add rows

proc connect_now(asked: bool)

proc pick_row(r: PickRow) =
  if r.tpl == "dev:connect":
    adding = nil
    connect_now(true)
  elif r.tpl.starts_with("dev:"):
    adding = nil
    let dv = device_of_json(%*{"key": r.tpl[4 .. ^1]})
    edit(proc (d: JsonNode) = d.set_device(dv))
  elif r.device >= 0 and adding.replace != "":
    let gid = adding.replace
    adding = nil
    replacing = Replacing(gid: gid, k: r.device, plan: replace_plan(doc, gid, r.device))
  elif r.device >= 0: add_listed(r.device)
  else: add_starter(r.tpl)

proc picker_row(r: PickRow, at: int): VNode =
  let hi = adding.hi == at
  if r.device < 0:
    var title, words = ""
    for (k, t, w) in TEMPLATES:
      if k == r.tpl: (title, words) = (t, w)
    if r.tpl == "dev:connect": (title, words) = ("Connect one…", "Your iCap'n, drawn as it is")
    elif r.tpl.starts_with("dev:"):
      let dv = device_of_json(%*{"key": r.tpl[4 .. ^1]})
      title = "iCap'n · " & dv.short_name
      words = (if dv.switches > 0: $dv.switches & " footswitches" else: "no footswitches") &
              (if dv.jacks > 0: " · " & $dv.jacks & " expression pedal" & (if dv.jacks == 1: "" else: "s") else: "") & (if dv.encoder: " · encoder" else: "") &
              (if dv.screen: " · screen" else: " · no screen") & " (" & dv.name & ")"
    return build_html(button(class = "prow starter" & (if hi: " hi" else: ""), `data-row` = $at)):
      bold: text title
      small: text words
      proc onclick(ev: Event, n: VNode) = pick_row(r)
  let dv = known_devices[r.device]
  let back = if is_controller(r.device): lights_back(r.device) else: ""
  build_html(button(class = "prow" & (if hi: " hi" else: ""), `data-row` = $at,
                    title = (if detailed(r.device): "Mapped by us, with its setup" else: "Mapped by OpenMIDI"))):
    span(class = "ptitle"):
      if dv.title.to_lower_ascii.starts_with(dv.brand.to_lower_ascii & " "):
        span(class = "pbrand"): text dv.brand & " "
        bold: text dv.model
      else: bold: text dv.title
      if detailed(r.device): em(class = "badge"): text "Detailed"
    small: text has_line(r.device) & (if back != "": " · " & back else: "")
    proc onclick(ev: Event, n: VNode) = pick_row(r)

proc gear_picker(): VNode =
  let secs = picker_sections()
  var at = 0
  let head = if adding.fill != "": "What is “" & doc.gear(adding.fill).name_of(adding.fill) & "”?"
             elif adding.replace != "": "Change “" & doc.gear(adding.replace).name_of(adding.replace) & "” to…"
             elif picking != nil: "New gear for this step"
             else: "Add gear"
  build_html(tdiv(class = "scrim")):
    tdiv(class = "dialog picker", role = "dialog", `aria-modal` = "true", `aria-label` = head):
      h3: text head
      if picking != nil: p(class = "hint"): text picking.prompt
      input(class = "in", `type` = "search", placeholder = "Search the gear list: Helix, Strymon, MiniLab…",
            value = adding.query, `aria-label` = "Search the gear list"):
        proc oninput(ev: Event, n: VNode) =
          adding.query = $ev.value_of
          adding.hi = 0
          adding_all = false
        proc onkeydown(ev: Event, n: VNode) =
          if adding == nil: return            # (closed by a key before it was drawn again)
          let k = $ev.key_of
          let n_rows = picker_rows().len
          if k == "ArrowDown":
            ev.prevent_default()
            adding.hi = min(adding.hi + 1, n_rows - 1)
          elif k == "ArrowUp":
            ev.prevent_default()
            adding.hi = max(adding.hi - 1, 0)
          elif k == "Enter":
            ev.prevent_default()
            let rows = picker_rows()
            if adding.hi in 0 ..< rows.len: pick_row(rows[adding.hi])
      tdiv(class = "prows"):
        for (title, words, rows) in secs:
          if title != "": h6: text title
          if words != "": p(class = "hint"): text words
          for r in rows:
            picker_row(r, at)
            inc at
        if adding.query.strip != "" and not adding_all and
           search(adding.query.strip, controllers = picking == nil).len > PICKER_ROWS:
          button(class = "btn link"):
            text "Show all"
            proc onclick(ev: Event, n: VNode) = adding_all = true
      tdiv(class = "pfoot"):
        p(class = "hint small"):
          text "From OpenMIDI (Apache-2.0); “Detailed”: mapped by us."
        tdiv(class = "choices row"):                 # (as the other dialogs: Esc too)
          button(class = "btn", title = "Esc"):
            text "Cancel"
            proc onclick(ev: Event, n: VNode) = adding = nil
    proc onclick(ev: Event, n: VNode) =
      if ev.on_self: adding = nil

# --- Change… and Update: gear from the gear list (gear_change.nim) ------------------------------------

proc words_list(xs: seq[string], most = 8): string =
  ## "A, B, C and 4 more"
  if xs.len <= most: xs.join(", ")
  else: xs[0 ..< most].join(", ") & " and " & $(xs.len - most) & " more"

proc unpicked_list(ps: seq[Problem]): VNode =
  build_html(ul(class = "unpicked")):
    for pr in ps:
      let (s, _) = problem_sel(pr)
      li:
        bold: text(if s.t != "": sel_label(s) else: pr.what)
        text " " & pr.text

proc replace_view(): VNode =
  ## What Change… does, before it's done: Cancel or Replace (one edit: Undo).
  let r = replacing
  let g = doc.gear(r.gid)
  let dv = known_devices[r.k]
  let pl = r.plan
  build_html(tdiv(class = "scrim")):
    tdiv(class = "dialog change", role = "dialog", `aria-modal` = "true"):
      h3: text "Replace " & g.name_of(r.gid) & " with " & dv.title & "?"
      p:
        text(if pl.named: "Its name stays “" & pl.name & "”" else: "It's called “" & pl.name & "”")
        text " · Channel " & $pl.channel & " stays."
      if pl.kept.len > 0:
        p:
          bold: text "Carried over: "
          text words_list(pl.kept) & (if pl.more > 0: " (and " & $pl.more & " more it doesn't use yet)" else: "")
      elif pl.more > 0:
        p: text $pl.more & " of its parts carry over. The rig doesn't use any of them yet."
      if pl.lost.len > 0:
        p:
          bold: text "Not on the " & dv.name & ": "
          text words_list(pl.lost)
      if pl.unpicked.len > 0:
        p:
          bold: text "To pick again:"
        unpicked_list(pl.unpicked)
      elif pl.lost.len == 0:
        p: text "Everything the rig uses of it carries over."
      tdiv(class = "choices row"):
        button(class = "btn"):
          text "Cancel"
          proc onclick(ev: Event, v: VNode) = replacing = nil
        button(class = "btn primary"):
          text "Replace"
          proc onclick(ev: Event, v: VNode) =
            let (gid, k) = (r.gid, r.k)
            replacing = nil
            edit(proc (d: JsonNode) = d.replace_device(gid, k))
            remember_recent(k)
            say(doc.gear(gid).name_of(gid) & " is the " & known_devices[k].title & " now.")
    proc onclick(ev: Event, n: VNode) =
      if ev.on_self: replacing = nil

proc open_update(gid: string) =
  ## Update to the list's map: what it lacks picked, what differs (the user's own, maybe) not.
  let items = update_items(doc, gid)
  var picked: seq[string]
  for it in items:
    if it.added: picked.add it.id
  updating = Updating(gid: gid, items: items, picked: picked)

proc update_item(u: Updating, it: UpdateItem): VNode =
  let id = it.id
  build_html(label(class = "uitem")):
    input(`type` = "checkbox", checked = id in u.picked):
      proc onchange(ev: Event, v: VNode) =
        if ev.checked_of:
          if id notin u.picked: u.picked.add id
        else: u.picked.keep_it_if(it != id)
    span:
      bold: text it.name
      if it.what != "": small: text " · " & it.what

proc update_view(): VNode =
  let u = updating
  let g = doc.gear(u.gid)
  let k = g.listed_device
  var after = doc.copy
  after.apply_update(u.gid, u.picked)
  let lost = new_problems(doc, after)
  var adds, diffs: seq[UpdateItem]
  for it in u.items:
    if it.added: adds.add it else: diffs.add it
  build_html(tdiv(class = "scrim")):
    tdiv(class = "dialog change", role = "dialog", `aria-modal` = "true"):
      h3: text "Update " & g.name_of(u.gid) & " to the gear list's map?"
      p: text "The ticked parts are replaced by the list's " & known_devices[k].title & ". The rest stay as they are here."
      tdiv(class = "uitems"):
        if adds.len > 0:
          h6: text "In the list, not here"
          for it in adds: update_item(u, it)
        if diffs.len > 0:
          h6: text "Here otherwise"
          for it in diffs: update_item(u, it)
      if lost.len > 0:
        p:
          bold: text "To pick again:"
        unpicked_list(lost)
      tdiv(class = "choices row"):
        button(class = "btn"):
          text "Cancel"
          proc onclick(ev: Event, v: VNode) = updating = nil
        button(class = "btn primary", disabled = u.picked.len == 0):
          text "Update"
          proc onclick(ev: Event, v: VNode) =
            let (gid, picked) = (u.gid, u.picked)
            updating = nil
            edit(proc (d: JsonNode) = d.apply_update(gid, picked))
    proc onclick(ev: Event, n: VNode) =
      if ev.on_self: updating = nil

proc from_list_box(id: string): VNode =
  ## The gear panel's "From the gear list": the device it came from, its setup notes, Change…
  ## and Update; gear set up by hand, Find it in the gear list…
  let g = doc.gear(id)
  let k = g.listed_device
  if k < 0:
    let said = g{"device"}.get_str
    return build_html(tdiv(class = "fromlist")):
      if said != "":
        p(class = "hint"): text "From the gear list (“" & said & "”), which no longer has it. It still works."
      else:
        p(class = "hint"):
          text "Set up by hand. "
          a(class = "find"):
            text "Find it in the gear list…"
            proc onclick(ev: Event, v: VNode) = adding = Adding(replace: id, focus: true)
  let dv = known_devices[k]
  let setup = known_setup(k)
  let n = update_items(doc, id)
  var adds = 0
  for it in n:
    if it.added: inc adds
  build_html(tdiv(class = "fromlist")):
    h4: text "From the gear list"
    p:
      bold: text dv.title
      if detailed(k):
        em(class = "badge"): text "Detailed"
      else:
        small: text " · from OpenMIDI"
    if setup != "":
      p(class = "notes"): text setup
    tdiv(class = "row"):
      button(class = "btn small", title = "Another device from the gear list in its place"):
        text "Change…"
        proc onclick(ev: Event, v: VNode) = adding = Adding(replace: id, focus: true)
      if n.len > 0:
        button(class = "btn small", title = "The gear list's map differs from this"):
          text "Update to the list's map… (" &
               (if adds > 0: $adds & " new" else: "") & (if adds > 0 and n.len > adds: ", " else: "") &
               (if n.len > adds: $(n.len - adds) & " differ" else: "") & ")"
          proc onclick(ev: Event, v: VNode) = open_update(id)
