## Your rigs, here and on the pedal; the top bar's rig and problems menus. (Part of main.nim,
## which includes it.)

# --- your rigs: here and on the pedal (PEDAL-CONNECT.md, "Your rigs"; SYSEX.md, "Saved rigs") ------
# One list: the rigs here (this browser's storage, or the app's files) and, with a pedal
# connected, the rigs it keeps, one row a rig by its id. Only the open rig is copied: opened
# while connected, it's played and kept on the pedal too (`keep_on_pedal`); the pedal keeps
# its copy up to date itself when another takes its place (FIRMWARE-CHANGES 110).

proc pedal_keeps(): bool = pedal != nil and pedal_state == "connected" and pedal.keeps_rigs

proc pedal_listed(): bool = pedal_keeps() and pedal_saved != nil
  ## The pedal's rigs are known (read since it connected): the list is both places'. Not
  ## connected, it's this one's alone: nothing's guessed.

proc pedal_rigs(): seq[JsonNode] =
  ## What the pedal keeps, one of each id (the newest: one a power cut left is older).
  if not pedal_listed(): return
  let all = pedal_saved{"rigs"}.get_elems
  for r in all:
    let id = r{"id"}.get_str
    if id == "" or not all.any_it(it{"id"}.get_str == id and it{"serial"}.get_int > r{"serial"}.get_int):
      result.add r

proc pedal_copy(id: string): JsonNode =
  ## The pedal's saved rig of this id (nil: none, or not known).
  if id == "": return nil
  for r in pedal_rigs():
    if r{"id"}.get_str == id: return r

proc all_names(): seq[string] =
  ## The names taken, here and on the pedal (a new rig's is another: the pedal keeps one
  ## rig of each name).
  result = rig_names()
  for r in pedal_rigs(): result.add r{"name"}.get_str

type RigRow = object
  ## A row of Your rigs: a rig here, on the pedal, or both (by id).
  id: string            ## here: its id ("": only on the pedal)
  pedal: JsonNode       ## on the pedal: its saved rig (RIGS); nil: not
  name: string

proc rig_rows(): seq[RigRow] =
  ## Yours here (last opened first), then those only on the pedal (by name, as it lists them).
  for id in rig_order:
    let d = if id == doc.rig_id: doc else: stored_rig(id)
    result.add RigRow(id: id, pedal: pedal_copy(id), name: if d != nil: d.rig_name else: "(unreadable)")
  for r in pedal_rigs():
    let id = r{"id"}.get_str
    if id == "" or id notin rig_order:
      let n = r{"name"}.get_str
      result.add RigRow(pedal: r, name: if n != "": n else: "No name")

proc row_tag(r: RigRow): string =
  ## Only what's in one place is marked; with no pedal's list, nothing is.
  if not pedal_listed(): ""
  elif r.id == "": "Only on the pedal"
  elif r.pedal != nil: ""
  elif r.id in pedal_full: "Only here (the pedal is full)"
  else: "Only here"

proc save_on(p: JsSim, program, config: seq[int], replace: int, done: proc (code: int)) =
  ## `save_rig_on`, one transfer at a time: after an upload on its way, and the next waits
  ## for it (`live_send`).
  if pedal_uploads > 0:
    discard set_timeout(proc () = p.save_on(program, config, replace, done), 150)
    return
  inc pedal_saving
  p.save_rig_on(program, config, replace, proc (code: int) =
    dec pedal_saving
    done(code)
    if pedal_saving == 0 and p == pedal: send_to_pedal())

proc keep_on_pedal() =
  ## The open rig, once the pedal plays it, kept there too: a rig open while connected is
  ## in both places. Saved as the pedal has it if the pedal has no copy of it (one it has,
  ## the pedal keeps up to date itself), or over `keep_replace`. Another rig on the pedal
  ## with its name would go (it keeps one of each name), so this one's renamed first.
  if keep_id == "" or keep_id != doc.rig_id:
    keep_id = ""
    return
  if not pedal_listed() or not pedal_live.live_ok or pedal_live.uploading: return
  let pu = pedal_live.live_upload
  if pu.error != "" or fp_hex(pu.fingerprint) != pedal_live.sent: return    # (not on it yet: after the upload)
  let copy = pedal_copy(doc.rig_id)
  if copy != nil and keep_replace == 0:
    keep_id = ""
    return
  let name = doc.rig_name
  for r in pedal_rigs():
    if r{"name"}.get_str == name and r{"id"}.get_str != doc.rig_id and r{"serial"}.get_int != keep_replace:
      let n = unused_name(name, all_names())
      edit(proc (d: JsonNode) = d["name"] = %n)
      say("Renamed to “" & n & "”, because the pedal has another rig called “" & name & "”.")
      return                                  # (kept once that's on it)
  let replace = if keep_replace != 0: keep_replace elif copy != nil: copy{"serial"}.get_int else: 0
  keep_id = ""
  keep_replace = 0
  let id = doc.rig_id
  let p = pedal
  var prog: seq[int]
  for b in pu.program: prog.add int(b)
  p.save_on(prog, byte_list(pu.config), replace, proc (code: int) =
    if p != pedal: return
    case code
    of 0: pedal_full.keep_it_if(it != id)
    of 12:
      if id notin pedal_full: pedal_full.add id
      oops("The pedal is full, so “" & name & "” is only here. Remove a rig from the pedal to make room.")
    else: oops("“" & name & "” couldn't be kept on the pedal.")
    load_pedal_saved()
    redraw())

proc load_pedal_saved() =
  ## What the pedal keeps, read again (the list shows it).
  if not pedal_keeps(): return
  let p = pedal
  listed_for = doc.rig_id
  p.saved_rigs_of(proc (j: cstring) =
    if p != pedal: return
    pedal_saved = try: parse_json($j) except: new_j_object()
    keep_on_pedal()
    redraw())

proc play_on_pedal(held: Upload, replace = 0) =
  ## The rig just opened, to the pedal: as `held` (what the pedal keeps for it: sent as it
  ## is), else as it is here; then kept there (`keep_on_pedal`, over `replace`).
  let pr = pedal.pedal_rig
  pedal_live = Live(to: pedal, sent: pr.fingerprint, seen: pr.fingerprint)
  if held.config != "":
    pedal_live.key = rig_key(doc)
    pedal_live.held = held
    pedal_live.base = held.config
  pedal_ready = true
  keep_id = doc.rig_id
  keep_replace = replace
  send_to_pedal()
  keep_on_pedal()

proc delete_row(r: RigRow)

proc open_pedal_rig(r: JsonNode) =
  ## One only on the pedal, opened: read off it, it's one of yours now, under its own id
  ## (so the same rig in both places), and the pedal plays it.
  let p = pedal
  let serial = r{"serial"}.get_int
  let name = r{"name"}.get_str
  p.read_saved_rig(serial, proc (config, program: seq[int], ok: bool) =
    if p != pedal: return
    let blob = blob_of(config)
    let fr = if ok: doc_from_pedal(blob) else: FromPedal(error: "unread")
    if fr.doc == nil:
      if OLD_FORMAT in fr.error:                # (nothing reads it: deleting it is all there is to do)
        oops("“" & name & "” on the pedal was saved by an older firmware, so it can't be opened.",
             proc () = delete_row(RigRow(id: "", pedal: r, name: name)), "Delete")
      else: oops("“" & name & "” couldn't be read off the pedal.")
      redraw()
      return
    let id = fr.doc.rig_id
    if id != "" and stored_rig(id) != nil:      # (yours after all: the list was older)
      open_rig(id)
      redraw()
      return
    let fp = fp_hex(blob_fingerprint(blob))
    let t = taken_rig(fr.doc, nil, fp, $fresh_id())
    if t.rig_name in rig_names(): t["name"] = %unused_name(t.rig_name, rig_names())
    var prog: seq[uint8]
    for b in program: prog.add uint8(b and 0xFF)
    let as_kept = id != "" and t.rig_name == fr.doc.rig_name   # (else it goes as it is here, over that one)
    if as_kept: t.note_held(fp)
    syncing = true
    show(t)
    syncing = false
    play_on_pedal(if as_kept: Upload(config: blob, program: prog, fingerprint: blob_fingerprint(blob)) else: Upload(),
                  if as_kept: 0 else: serial)
    redraw())

proc open_row(r: RigRow) =
  open_menu = ""
  if r.id != "": open_rig(r.id)
  elif r.pedal != nil and pedal_listed(): open_pedal_rig(r.pedal)

proc delete_here(id: string, also: proc () = nil) =
  ## Another of yours goes from here (Undo brings it back, and `also`: the pedal's copy).
  let d = stored_rig(id)
  let at = rig_order.find(id)
  storage_drop(cstring(RIG_KEY & id))
  if at >= 0: rig_order.delete at
  save_rigs()
  say("Deleted “" & (if d != nil: d.rig_name else: "that rig") & "”.", proc () =
    if d != nil:
      storage_set(cstring(RIG_KEY & id), cstring(d.pretty))
      rig_order.keep_it_if(it != id)
      rig_order.insert(id, clamp(at, 0, rig_order.len))
      save_rigs()
    if also != nil: also())

proc off_pedal(r: JsonNode, done: proc (back: proc (), gone: bool)) =
  ## One the pedal keeps, deleted there: read first, so `back` saves it there again.
  let p = pedal
  let serial = r{"serial"}.get_int
  p.read_saved_rig(serial, proc (config, program: seq[int], ok: bool) =
    if p != pedal: return
    p.delete_saved_rig(serial, proc (gone: bool) =
      if p != pedal: return
      done(proc () =
        if ok and p == pedal: p.save_on(program, config, 0, proc (code: int) = load_pedal_saved()), gone)
      if gone and doc.rig_id in pedal_full:       # (room made: the open rig the pedal couldn't keep, kept now)
        pedal_full.keep_it_if(it != doc.rig_id)
        keep_id = doc.rig_id
        keep_replace = 0
      load_pedal_saved()
      redraw()))

proc delete_row(r: RigRow) =
  ## A row's Delete: the rig goes from both places (Undo brings it back to both). There's
  ## no deleting it here alone while connected: Remove from pedal is the other way round.
  open_menu = ""
  let name = r.name
  if r.id == "":                                # only on the pedal
    if r.pedal != nil and pedal_listed():
      off_pedal(r.pedal, proc (back: proc (), gone: bool) =
        if gone: say("Deleted “" & name & "” from the pedal.", back)
        else: oops("“" & name & "” couldn't be deleted from the pedal."))
    return
  let here = r.id
  if r.pedal == nil or not pedal_listed():
    if here == doc.rig_id: delete_rig() else: delete_here(here)
    return
  # In both: off the pedal first (so the pedal, switching from it, keeps no copy), then here.
  off_pedal(r.pedal, proc (back: proc (), gone: bool) =
    if not gone:
      oops("“" & name & "” couldn't be deleted from the pedal, so it's kept in both places.")
    elif here == doc.rig_id: delete_rig()       # (Undo opens it again: kept on the pedal as it is here)
    else: delete_here(here, back))

proc remove_from_pedal(r: RigRow) =
  ## Room made on the pedal: the rig stays here, only here now.
  if r.pedal == nil or not pedal_listed(): return
  let name = r.name
  off_pedal(r.pedal, proc (back: proc (), gone: bool) =
    if gone: say("Removed “" & name & "” from the pedal: it's only here now.", back)
    else: oops("“" & name & "” couldn't be removed from the pedal."))

proc rig_row(r: RigRow): VNode =
  let here = r.id != "" and r.id == doc.rig_id
  let tag = row_tag(r)
  let both = r.id != "" and r.pedal != nil and pedal_listed()
  build_html(tdiv(class = "itemrow")):
    button(class = (if here: "item on" else: "item"), `aria-current` = (if here: "true" else: "false"),
           title = (if r.id == "": "Open it here (and keep it here)" else: "")):
      text (if here: "✓ " else: "") & r.name
      if tag != "": small(class = "tag"): text tag
      proc onclick(ev: Event, n: VNode) = open_row(r)
    if both:
      button(class = "item off", title = "From the pedal only: it stays here"):
        text "Remove from pedal"
        proc onclick(ev: Event, n: VNode) = remove_from_pedal(r)
    button(class = "item x", `aria-label` = "Delete " & r.name,
           title = (if both: "Delete it, here and on the pedal" elif r.id == "": "Delete it from the pedal" else: "Delete it")):
      text "×"
      proc onclick(ev: Event, n: VNode) = delete_row(r)

proc open_row_of(): RigRow =
  ## The open rig's row.
  RigRow(id: doc.rig_id, pedal: pedal_copy(doc.rig_id), name: doc.rig_name)

proc name_menu(): VNode =
  let rows = rig_rows()
  build_html(tdiv(class = "menu")):
    label(class = "field"):
      text "Name"
      text_in(doc.rig_name, "Name", proc (v: string) =
        edit(proc (d: JsonNode) = d["name"] = %(if v == "": "My rig" else: v)))
    h6: text "Your rigs"
    for r in rows: rig_row(r)
    if pedal_keeps() and pedal_saved == nil:
      p(class = "menunote"): text "Reading the pedal's rigs…"
    elif rows.any_it(it.id in pedal_full and it.pedal == nil and pedal_listed()):
      p(class = "menunote"): text "The pedal is full. Use Remove from pedal to make room."
    hr()
    button_to("+ New rig", proc () = add_rig(new_doc(), "My rig"), "item")
    button_to("Duplicate", proc () = add_rig(doc, doc.rig_name & " copy"), "item")
    button_to("Delete this rig", proc () = delete_row(open_row_of()), "item danger",
              if pedal_listed() and pedal_copy(doc.rig_id) != nil: "Here and on the pedal" else: "")
    h6: text "Examples"
    for k in 0 ..< EXAMPLE_DOCS.len: example_item(k)
    h6: text "File"
    button_to("Open a file…", proc () =
      open_menu = ""
      choose_file(proc (t: cstring) = (open_text($t); redraw())), "item", "Opens as a new rig")
    button_to("Save as a file", proc () =
      open_menu = ""
      download(cstring(slug_file(doc.rig_name) & ".json"), cstring(doc.pretty)), "item")

proc err_shown(): bool =
  ## The compiler's reason the rig can't run, unless a problem says it plainly.
  up.error != "" and not probs.any_it(it.blocks)

proc cant_run(): bool =
  ## The rig can't go to the pedal (an error: the compiler's, or a problem that blocks it);
  ## the pedal runs the last version that could.
  up.error != "" or probs.any_it(it.blocks)

const CANT_RUN = "This rig can't run"

proc deleted(what: string, f: proc (d: JsonNode)) =
  ## Something deleted (Undo brings it back): what used it has its pick
  ## empty, and the toast says so when that made problems.
  let before = probs.len
  edit(f)
  say(what & (if probs.len > before: " What used it needs a new pick (⚠)." else: ""), undo)

proc followers_words(gid, lid, oid: string): string =
  ## " Footswitch 1's Crunch state went too.": switches following the list (State) lose their
  ## state for an option that goes, its color and steps with it.
  var who: seq[string]
  for c in doc{"controls"}.get_elems:
    let (g, p, picks) = c.following_list
    if (g, p) == (gid, lid) and oid in picks: who.add slot_name(c.slot_of) & "'s"
  if who.len == 0: ""
  else: " " & who.join(" and ") & " state for it went too."

proc problem_sel(p: Problem): (Sel, string) =
  ## Where a problem is: what to select, and the page.
  var what = p.what
  var pg = ""
  let at = what.find('@')
  if at >= 0:
    pg = what[at + 1 .. ^1]
    what = what[0 ..< at]
  let parts = what.split(' ')
  case parts[0]
  of "switch": (Sel(t: "switch", id: parts[1]), pg)
  of "exp": (Sel(t: "exp", id: parts[1]), pg)
  of "encoder": (Sel(t: "enc", id: "0"), pg)
  of "pad": (Sel(t: "pad", id: parts[1]), pg)
  of "dial": (Sel(t: "dial", id: parts[1]), pg)
  of "page": (Sel(t: "page", id: parts[1]), parts[1])
  of "gear": (Sel(t: "gear", id: parts[1]), pg)
  of "group": (Sel(t: "group", id: parts[1]), pg)
  of "rig", "start", "touched", "power_changed", "timer", "hears": (Sel(t: "rig", id: "0"), pg)
  of "screen": (Sel(t: "screen", id: "0"), pg)     # (the tuner's own steps)
  else: (Sel(), pg)

proc problem_item(pr: Problem): VNode =
  let (s, pg) = problem_sel(pr)
  build_html(button(class = if pr.blocks: "item bad" else: "item")):
    bold: text(if s.t != "": sel_label(s) else: pr.what)
    text " " & pr.text
    proc onclick(ev: Event, n: VNode) =
      open_menu = ""
      if pg != "" and s.t in ["pad", "dial"]: ctl_pages[s.id.split('/')[0]] = pg   # (a controller's page)
      elif pg != "": page = pg
      if s.t != "": select(s.t, s.id)

proc problems_menu(): VNode =
  ## Errors first, in red, under what they mean (the rig can't run); then the notes:
  ## parts left out, labels cut short, what the device hasn't (the rest runs).
  let notes = probs.filter_it(not it.blocks)
  build_html(tdiv(class = "menu wide probsmenu")):
    if cant_run():
      p(class = "warn-box"):
        bold: text CANT_RUN & ": "
        text(if err_shown(): up.error & ". "
             else: "fix what's in red. ")
        text "Till then the pedal runs the last version that could."
    for pr in probs:
      if pr.blocks: problem_item(pr)
    if notes.len > 0 and cant_run(): h6: text "Notes"
    for pr in notes: problem_item(pr)
