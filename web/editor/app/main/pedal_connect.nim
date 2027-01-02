## A real pedal: connecting, syncing, the MIDI devices passed to and from it, its firmware, and the
## header's Connect. (Part of main.nim, which includes it.)

# --- a real pedal: connecting, syncing, and what it does while connected ---------------------------

const PEDAL_SAYS = [("no-sysex", "MIDI access wasn't allowed. Allow it for this site, then connect again."),
                   ("not-found", "No pedal found. Plug it in over USB, then connect again."),
                   ("no-answer", "The pedal didn't answer. Its firmware may be too old to connect."),
                   ("no-webmidi", "Connecting needs Chrome or Edge."),
                   ("insecure", "Connecting needs the editor over https."),
                   ("no-firmware", "Couldn't load what connecting needs. Check the internet connection, then connect again.")]

proc pedal_rig(p: JsSim): PedalRig =
  let r = try: parse_json($p.pedal_rig_of) except: new_j_object()
  PedalRig(id: r{"id"}.get_str, version: r{"version"}.get_str, fingerprint: r{"fingerprint"}.get_str,
           edited: r{"edited"}.get_bool)

proc store_rig(d: JsonNode) =
  ## Another rig kept in the editor, not opened.
  storage_set(cstring(RIG_KEY & d.rig_id), cstring(d.pretty))
  rig_order.keep_it_if(it != d.rig_id)
  rig_order.add d.rig_id
  save_rigs()

proc load_pedal_settings() =
  if pedal == nil: return
  let p = pedal
  p.read_settings(proc (j: cstring) =
    if p != pedal or $j == "": return
    try: pedal_settings = parse_json($j)
    except: return
    redraw())



proc copy_choice(pl: SyncPlan, serial: int) =
  ## The dialog's choice for a rig the pedal keeps another version of (opened here while
  ## connected; it plays another): the version kept goes to the pedal, and is the one it keeps.
  let pd = sync_pedal_doc
  let live = pedal.pedal_rig.fingerprint
  if pl.keep_editor: store_rig(kept_rig(doc, all_names() & @[pd.rig_name], $fresh_id()))   # renamed, a new id
  if pl.take:                                     # the pedal's: here (an undo step), and played as it keeps it
    let t = taken_rig(pd, doc, sync_pedal_fp, doc.rig_id)
    t.note_held(fp_hex(blob_fingerprint(sync_pedal_blob)))
    syncing = true
    commit(t)
    syncing = false
    play_on_pedal(Upload(config: sync_pedal_blob, program: sync_pedal_prog, fingerprint: blob_fingerprint(sync_pedal_blob)))
  else:                                           # this one: played, and kept over the pedal's
    pedal_live = Live(to: pedal, sent: live, seen: live)
    play_on_pedal(Upload(), serial)
  redraw()

proc run_choice(action: SyncAction) =
  ## The dialog's choice, step by step (connect.nim's `plan`).
  let pl = plan(action)
  let pd = sync_pedal_doc
  let copy = sync_copy
  sync_copy = 0
  sync_open = false
  if (pl.take or pl.open or pl.save) and pd == nil:
    if sync_pedal_old: oops(PEDAL_RIG_OLD)
    else: oops("The pedal's rig couldn't be read. Connect again to try once more.")
    return
  if copy != 0:
    copy_choice(pl, copy)
    return
  var names = rig_names()
  if pd != nil: names.add pd.rig_name
  if pl.keep_editor: store_rig(kept_rig(doc, names, $fresh_id()))     # renamed, a new id
  syncing = true
  if pedal_live == nil or pedal_live.to != pedal: pedal_live = Live(to: pedal)
  if pl.take:
    let t = taken_rig(pd, doc, sync_pedal_fp, doc.rig_id)
    if t.rig_id == doc.rig_id: commit(t)          # the same rig: an undo step
    else:                                         # another: it stands in for this one, kept above
      storage_drop(cstring(RIG_KEY & doc.rig_id))
      rig_order.keep_it_if(it != doc.rig_id)
      show(t)
  if pl.open:
    let t = taken_rig(pd, nil, sync_pedal_fp, $fresh_id())
    t["name"] = %unused_name(t.rig_name, rig_names())
    show(t)
  if pl.save:                                     # kept here, not opened: this one goes
    let t = taken_rig(pd, nil, sync_pedal_fp, $fresh_id())
    t["name"] = %unused_name(t.rig_name, rig_names())
    store_rig(t)
    say("“" & t.rig_name & "” is in your rigs; the pedal plays “" & doc.rig_name & "”.")
  syncing = false
  pedal_live.sent = sync_pedal_fp                 # what it holds, decided on
  pedal_live.seen = pedal.pedal_rig.fingerprint
  pedal_live.base = sync_pedal_blob
  if pl.take or pl.open:                          # it has that one already: never sent back
    pedal_live.key = rig_key(doc)
    pedal_live.held = Upload(config: sync_pedal_blob, program: sync_pedal_prog,
                             fingerprint: blob_fingerprint(sync_pedal_blob))
  pedal_ready = true
  if pl.upload: send_to_pedal()
  redraw()

proc pedal_sync(connecting = false) =
  ## On each connect (and opening another rig while connected): which rig is
  ## newer (connect.nim); the same needs nothing, a new pedal takes this one,
  ## anything else asks. Connecting, a pedal with one of the editor's other
  ## rigs opens that one first; opening another rig is a choice, so it stays.
  if pedal == nil or pedal_state != "connected" or syncing: return
  pedal_ready = false
  sync_open = false
  let pr = pedal.pedal_rig
  let dropped = pr.id != "" and pr.id == deleted_rig
  deleted_rig = ""
  let copy = if pr.id != doc.rig_id: pedal_copy(doc.rig_id) else: nil
  if pr.id != doc.rig_id and (dropped or pedal_rig_kept(pr, stored_rig(pr.id)) or
                              not connecting and pedal_copy(pr.id) != nil) and copy != nil:
    # Nothing's lost on the pedal (the rig it plays is yours as it has it, or it keeps
    # a copy of it, which it brings up to date as this one takes its place), and it keeps
    # a version of this one: the same, it goes; another, which is kept is asked.
    let pu = upload(doc)
    let held = doc.held_fp
    let kind = doc.sync_case(if held != "": held else: fp_hex(pu.fingerprint),
                             PedalRig(id: copy{"id"}.get_str, version: copy{"version"}.get_str,
                                      fingerprint: copy{"fingerprint"}.get_str, edited: copy{"edited"}.get_bool))
    let p = pedal
    let serial = copy{"serial"}.get_int
    if kind == SC_SAME and (held == "" or held == fp_hex(pu.fingerprint)):
      play_on_pedal(Upload())
      redraw()
      return
    p.read_saved_rig(serial, proc (config, program: seq[int], ok: bool) =
      if p != pedal: return
      let blob = blob_of(config)
      var prog: seq[uint8]
      for b in program: prog.add uint8(b and 0xFF)
      if kind == SC_SAME:                         # taken from it, unchanged since: what it keeps is what goes
        if ok: play_on_pedal(Upload(config: blob, program: prog, fingerprint: blob_fingerprint(blob)))
        else: play_on_pedal(Upload())
        redraw()
        return
      let r = if ok: doc_from_pedal(blob) else: FromPedal(error: "unread")
      sync_pedal_doc = r.doc
      sync_pedal_old = OLD_FORMAT in r.error
      sync_pedal_blob = blob
      sync_pedal_fp = if ok: fp_hex(blob_fingerprint(blob)) else: copy{"fingerprint"}.get_str
      sync_pedal_prog = prog
      sync_copy = serial
      sync_dlg = sync_dialog(kind, doc, r.doc, rig_names())
      sync_open = true
      redraw())
    return
  if pr.id != doc.rig_id and (dropped or pedal_rig_kept(pr, stored_rig(pr.id)) or
                              not connecting and pedal_copy(pr.id) != nil):
    # The pedal's rig is in this editor's rigs as it has it (or the pedal keeps a copy of
    # it, which it brings up to date first): nothing's lost, so the rig open here goes to
    # it (connecting, opening or making another).
    pedal_live = Live(to: pedal, sent: pr.fingerprint, seen: pr.fingerprint)
    pedal_ready = true
    send_to_pedal()
    if connecting and not dropped:
      let was = stored_rig(pr.id).rig_name
      say("Connected. The pedal plays “" & doc.rig_name & "”" &
          (if was != doc.rig_name: " (“" & was & "” is in your rigs)." else: "."))
    redraw()
    return
  if connecting and pr.id != "" and pr.id != doc.rig_id and pr.id in rig_order and stored_rig(pr.id) != nil:
    syncing = true
    open_rig(pr.id)               # the pedal's rig is one of these: decide against it
    syncing = false
  let pu = upload(doc)
  let held = doc.held_fp                      # taken from it, unchanged since: what it holds
  let kind = doc.sync_case(if held != "": held else: fp_hex(pu.fingerprint), pr)
  pedal_live = Live(to: pedal, sent: pr.fingerprint, seen: pr.fingerprint)   # (nothing to take)
  case kind
  of SC_SAME:
    pedal_live.base = pu.config
    if held != "" and held != fp_hex(pu.fingerprint):
      # Taken from it: what it holds is what goes (not this split again).
      let p = pedal
      let l = pedal_live
      p.read_rig(proc (config, program: seq[int], ok: bool) =
        if p != pedal or l != pedal_live: return
        if ok and fp_hex(blob_fingerprint(blob_of(config))) == held:
          var prog: seq[uint8]
          for b in program: prog.add uint8(b and 0xFF)
          l.base = blob_of(config)
          l.key = rig_key(doc)
          l.held = Upload(config: in_step(l.base), program: prog, fingerprint: blob_fingerprint(l.base))
          l.mark = pr.edited                  # (still "edited" there: say they're in step)
        pedal_ready = true
        say("Connected. The pedal has this rig.")
        send_to_pedal()
        redraw())
      return
    pedal_ready = true
    say("Connected. The pedal has this rig.")
    keep_on_pedal()
  of SC_FACTORY:
    pedal_ready = true
    send_to_pedal()
    say("Connected. This rig was sent to the pedal.")
  else:
    let p = pedal
    p.read_rig(proc (config, program: seq[int], ok: bool) =
      if p != pedal: return
      let r = if ok: doc_from_pedal(blob_of(config)) else: FromPedal(error: "unread")
      sync_pedal_doc = r.doc
      sync_pedal_old = OLD_FORMAT in r.error
      sync_pedal_blob = blob_of(config)
      sync_pedal_fp = if ok: fp_hex(blob_fingerprint(sync_pedal_blob)) else: pr.fingerprint
      sync_pedal_prog = @[]
      for b in program: sync_pedal_prog.add uint8(b and 0xFF)
      sync_dlg = sync_dialog(kind, doc, r.doc, rig_names())
      sync_open = true
      redraw())

proc pedal_input(kind: string, index, value: int) =
  ## A real pedal's stream: its menus' edits come here. (Its presses and its
  ## page: `pedal_event`, as the simulator's.)
  case kind
  of "config":
    if (value and 1) != 0 and pedal_live != nil:    # changed in its menus: taken here
      pedal_live.menus_changed()
    if (value and 2) != 0: load_pedal_settings()
  else: discard
  redraw()

# --- MIDI devices on this computer, passed to and from the pedal (pedal.js: setThru) or, with none ----------
# connected, the simulator (pedal.js: LocalMidi) ----------------------------------------------------------------

var
  thru_ports: seq[(string, bool, bool)]   ## (name, has an input, has an output): the other ports, as last seen
  thru_seen = ""                          ## their names, to redraw when they change

proc thru_choices(): JsonNode =
  result = try: parse_json($storage_get(THRU_KEY)) except: new_j_object()
  if result.kind != JObject: result = new_j_object()

proc thru_by_default(name: string): bool =
  ## A port named as a controller in the rig is (a MiniLab 3's "Minilab3 MIDI", an "MPK mini IV"), but
  ## never one that goes on elsewhere (its DIN THRU) or is a DAW's (MCU/HUI, ALV).
  let n = squash_words(name)
  if n.len == 0 or ["thru", "mcu", "hui", "alv", "din"].any_it(n.contains(it)): return false
  for gid in doc.own_gear_ids:
    let g = doc.gear(gid)
    if not g.is_controller: continue
    let w = squash_words(g.name_of(gid))
    if w.len >= 3 and n.contains(w): return true
    if g.dialect == "minilab3" and n.contains("minilab3"): return true

proc thru_on(name: string): bool =
  let c = thru_choices(){name}
  if c != nil and c.kind == JBool: c.get_bool else: thru_by_default(name)

proc sim_plays(): bool =
  ## The simulator plays the rig: no pedal connected or being looked for (nor the plugin's, whose
  ## MIDI is its host's).
  pedal == nil and local_midi != nil

proc sync_thru() =
  ## Every second (and as the rig or a choice changes): the ports passed to whichever plays the rig,
  ## never both, and the Settings list kept up with what's plugged in.
  var ports: seq[(string, bool, bool)]
  let on_pedal = pedal != nil and pedal_state == "connected"
  let json =
    if on_pedal: $pedal.thru_ports_of
    elif sim_plays() and $local_midi.local_state == "ready": $local_midi.thru_ports_of
    else: "[]"
  try:
    for x in parse_json(json):
      ports.add (x{"name"}.get_str, x{"input"}.get_bool, x{"output"}.get_bool)
  except: discard
  var want, ctl: seq[cstring]
  for (n, i, o) in ports:
    if i and o and thru_on(n):
      want.add cstring(n)
      if thru_by_default(n): ctl.add cstring(n)   # (the rig's controllers: its Controllers port; other gear the main one)
  # (The one not playing let go first: the app's MIDI gives both the same ports.)
  if local_midi != nil: local_midi.set_thru(if sim_plays(): want else: @[], ctl)
  if on_pedal: pedal.set_thru(want, ctl)
  let seen = ports.map_it(it[0]).join("\n")
  thru_ports = ports
  if seen != thru_seen:
    thru_seen = seen
    redraw()

proc set_thru_choice(name: string, on: bool) =
  var c = thru_choices()
  if on == thru_by_default(name): c.delete(name) else: c[name] = %on
  if c.len == 0: storage_drop(THRU_KEY) else: storage_set(THRU_KEY, cstring($c))
  sync_thru()

proc start_local_midi() =
  ## The devices for the simulator: taken at once only where MIDI's already allowed (never asked on load).
  if not have_pedal_js() or in_plugin(): return
  local_midi = new_local_midi(
    proc (bytes: seq[int], ctl: bool) =       # (a controller's into its Controllers port, other gear's the main one)
      if sim_plays() and sim != nil: discard sim.send_midi_on(bytes, if ctl: CONTROLLERS_PORT else: 0),
    proc () =
      sync_thru()
      redraw())
  discard set_timeout(proc () = local_midi.local_check, 0)   # (once the page has drawn)

proc thru_section(): VNode =
  let state = if pedal_state == "connected" or local_midi == nil: "ready" else: $local_midi.local_state
  build_html(tdiv):
    h4:
      text "MIDI devices on this computer"
      info("Tick a device to connect it to the pedal as if by a MIDI cable: it receives what the pedal sends, " &
           "and the pedal receives what it sends. With no pedal connected, it connects to the simulator instead.")
    case state
    of "none":
      hint(if $local_midi.local_reason == "insecure": "This needs the editor to be opened over https."
           else: "This needs Chrome or Edge.")
    of "ask", "asking", "denied":
      if state == "denied":
        hint("MIDI is blocked for this site. Allow it in the browser's site settings.")
      else:
        hint("The browser asks for permission before the editor can reach them.")
      button(class = "btn small", disabled = state == "asking"):
        text "Allow MIDI"
        proc onclick(ev: Event, v: VNode) = local_midi.local_allow
    of "ready":
      var any = false
      for (n, i, o) in thru_ports:
        if not (i and o): continue
        any = true
        let name = n
        label(class = "field"):
          input(`type` = "checkbox", checked = thru_on(name)):
            proc onchange(ev: Event, v: VNode) = set_thru_choice(name, ev.checked_of)
          text name
      if not any: hint("No MIDI devices are plugged in.")
    else: discard

proc pedal_changed(state: cstring, p: JsSim) =
  case $state
  of "connected":
    pedal = p
    fw_pedal = nil
    pedal_state = "connected"
    pedal_saved = nil
    if fw_progress < 0: fw_dlg = nil          # (updated by hand, and plugged back in)
    if sim != nil and sim != pedal: sim.halt()     # one simulator at a time: the pedal's the pedal
    sim = nil
    pedal_page = -1
    restart_sim()
    pedal.link_mode("playing")      # (the pedal plays while the editor's connected: always)
    if not pedal_listening:
      pedal_listening = true
      pedal.link_subscribe(pedal_event)
    let pb = try: parse_json($p.pedal_board_of) except: new_j_object()
    pedal_rows = try: pedal_setting_rows(pb) except: @[]
    pedal_device_known = pb.len > 0
    if pedal_device_known:        # (the plugin's engine: This device, what the plugin runs, apple/PLUGIN.md)
      pedal_device = if in_plugin(): no_device() else: device_of_json(pb)
    load_pedal_settings()
    pedal_full = @[]
    keep_id = doc.rig_id                         # (the rig open as it connects: kept there too)
    keep_replace = 0
    if p.keeps_rigs:                             # what it keeps, read first: the list is both places'
      p.saved_rigs_of(proc (j: cstring) =
        if p != pedal or pedal_state != "connected": return
        pedal_saved = try: parse_json($j) except: new_j_object()
        listed_for = doc.rig_id
        pedal_sync(connecting = true)
        adopt_device()
        redraw())
    else:
      pedal_sync(connecting = true)
      adopt_device()
    sync_thru()
  of "firmware":
    # It runs other firmware than this editor carries: nothing's synced or
    # driven until it's updated (the simulator carries on meanwhile).
    fw_pedal = p
    pedal_state = "firmware"
    if fw_progress < 0:
      fw_dlg = %*{"kind": "other", "firmware": parse_json($p.pedal_firmware)}
  of "lost":
    if p == pedal or p == fw_pedal:
      pedal_state = "lost"
      pedal_ready = false
      sync_open = false
  else: discard
  redraw()

proc connect_now(asked: bool) =
  ## Connect (asked: the button; else quietly, to the last pedal, on load).
  if pedal != nil or fw_pedal != nil or pedal_state == "connecting": return
  if asked: storage_drop(PEDAL_OFF_KEY)
  pedal_state = "connecting"
  connect_pedal(proc (cols: seq[cstring]) =
    var any = false
    for i in 0 ..< min(drawn.switches, cols.len):
      if leds[i] != $cols[i]:
        leds[i] = $cols[i]
        any = true
    if any: redraw(),
    pedal_changed,
    proc (words: cstring) =                  # an input, a setting or a screen it didn't get
      if pedal != nil and pedal_state == "connected":
        oops($words)
        redraw(),
    proc (reason: cstring) =
      if $reason == "": return
      if pedal_state == "connecting": pedal_state = ""
      if asked and $reason == "no-answer":
        # Something's there but doesn't speak this protocol: older firmware.
        fw_dlg = %*{"kind": "old", "firmware": {"editor": parse_json($carried_firmware())}}
      elif asked:
        var words = "Couldn't connect to the pedal."
        for (k, w) in PEDAL_SAYS:
          if k == $reason: words = w
        oops(words)
      redraw())
  redraw()

proc disconnect() =
  ## Let the pedal go; the simulator takes over, booted with the rig as it is.
  let p = pedal
  storage_set(PEDAL_OFF_KEY, "1")           # (reloading doesn't connect again)
  if fw_pedal != nil: fw_pedal.halt()
  fw_pedal = nil
  pedal = nil
  pedal_state = ""
  pedal_ready = false
  pedal_listening = false
  pedal_live = nil
  sync_open = false
  pedal_rows = @[]
  pedal_settings = nil
  pedal_saved = nil
  pedal_full = @[]
  keep_id = ""
  sync_copy = 0
  if p != nil: p.halt()
  sim = nil
  restart_sim()
  sync_thru()                               # (the devices passed to the simulator now)
  redraw()

proc sync_choice_button(k: int, c: SyncChoice): VNode =
  ## (Its own proc: a closure made in a loop would run the last choice.)
  let action = c.action
  build_html(button(class = if k == 0: "choice first" else: "choice")):
    bold: text c.label
    small: text c.detail
    proc onclick(ev: Event, v: VNode) = run_choice(action)

proc sync_view(): VNode =
  build_html(tdiv(class = "scrim")):
    tdiv(class = if sync_dlg.loud: "dialog loud" else: "dialog", role = "dialog", `aria-modal` = "true"):
      h3: text sync_dlg.title
      p: text sync_dlg.text
      tdiv(class = "choices"):
        for k, c in sync_dlg.choices: sync_choice_button(k, c)
      button(class = "btn link"):
        text "Disconnect instead"
        proc onclick(ev: Event, v: VNode) = disconnect()

proc fw_words(f: JsonNode): string =
  ## "0.1.0 (build 1a2b3c4d)"
  let v = f{"version"}.get_str("")
  let b = f{"build"}.get_str("")
  if v == "" and b == "": "unknown"
  elif b == "": v
  else: v & " (build " & b & ")"

const FLASH_BY_HAND = "Unplug the pedal, then hold its BOOTSEL button while you plug it back in. " &
                    "A drive called RPI-RP2 appears: copy the firmware file onto it. The pedal restarts " &
                    "and connects again by itself."

proc fw_bar(): VNode =
  build_html(tdiv(class = "bar")).styled("width:" & $int(fw_progress * 100) & "%")

proc firmware_view(): VNode =
  ## The pedal runs other firmware than this editor carries: update it, or
  ## say how to by hand.
  let kind = fw_dlg{"kind"}.get_str("")
  let f = fw_dlg{"firmware"}
  let can = f{"pedal"}{"canUpdate"}.get_bool(false) and fw_pedal != nil
  build_html(tdiv(class = "scrim")):
    tdiv(class = "dialog", role = "dialog", `aria-modal` = "true"):
      if fw_progress >= 0:
        h3: text "Updating the pedal"
        p: text "Keep it plugged in. It restarts when it's done."
        tdiv(class = "progress"): fw_bar()
      elif kind == "old":
        h3: text "The pedal didn't answer"
        p: text "It probably has older firmware, which can't be updated from here. This editor needs " &
                fw_words(f{"editor"}) & "."
        p: text FLASH_BY_HAND
        tdiv(class = "choices"):
          button(class = "choice first"):
            bold: text "Download the firmware"
            small: text "The file to copy onto the pedal"
            proc onclick(ev: Event, v: VNode) = download_firmware(proc (words: cstring) =
              oops("Couldn't download the firmware: " & $words); redraw())
        button(class = "btn link"):
          text "Close"
          proc onclick(ev: Event, v: VNode) = (fw_dlg = nil; redraw())
      else:
        h3: text "The pedal needs a firmware update"
        p: text "The pedal runs " & fw_words(f{"pedal"}) & ". This editor needs " &
                fw_words(f{"editor"}) & ". The editor sends nothing to the pedal until it is updated."
        if fw_error != "": p(class = "error"): text fw_error
        tdiv(class = "choices"):
          if can:
            button(class = "choice first"):
              bold: text "Update the pedal"
              small: text "Takes a minute. Its rig and settings stay."
              proc onclick(ev: Event, v: VNode) =
                let p = fw_pedal
                fw_error = ""
                fw_progress = 0
                redraw()
                p.update_pedal(proc (done, total: int) =
                  fw_progress = (if total > 0: done / total else: 0.0)
                  redraw(),
                proc (ok: bool, words: cstring) =
                  fw_progress = -1
                  if ok:
                    fw_dlg = nil
                    say("The pedal's firmware is updated.")
                  else:
                    fw_error = (if $words != "": $words else: "The update didn't finish.") &
                               " The pedal still runs the firmware it had."
                  redraw())
          button(class = if can: "choice" else: "choice first"):
            bold: text "Download the firmware"
            small: text(if can: "To update it by hand instead" else: "The file to copy onto the pedal")
            proc onclick(ev: Event, v: VNode) = download_firmware(proc (words: cstring) =
              oops("Couldn't download the firmware: " & $words); redraw())
        if f{"pedal"}{"layoutChanged"}.get_bool(false):
          p: text "This update can't go over USB: update it by hand, once. Its rig and settings stay."
        elif f{"pedal"}{"bootOld"}.get_bool(false):
          p: text "This update can't go over USB: update it by hand, once (its rig, settings and saved rigs " &
                  "stay). After that, updates go over USB again."
        elif f{"pedal"}{"updater"}.get_bool(false):
          p: text "The pedal is part way through an update: update it to finish. Left alone, it goes back to " &
                  "its old firmware."
        elif f{"pedal"}{"resize"}.get_bool(false) and can:
          p: text "This firmware takes more room: saved rigs in its way are moved, and stay. It may restart twice."
        if not can: p: text FLASH_BY_HAND
        button(class = "btn link"):
          text "Disconnect"
          proc onclick(ev: Event, v: VNode) = (fw_dlg = nil; disconnect())

proc pedal_controls(): VNode =
  ## The header's Connect, or the pedal connected (or coming back) and Disconnect.
  if in_plugin() and pedal_state != "firmware":
    # The plugin edits its own engine only (apple/PLUGIN.md, "One device"), connected as it loads:
    # nothing shown while it is; if the link is lost or never made, Reconnect (never Disconnect).
    if pedal_state == "lost":
      return build_html(span(class = "pedalconn lost")):
        span(class = "dot")
        text "Looking…"
    return build_html(button(class = "btn connect", disabled = pedal_state == "connecting",
                            title = "Connect to the plugin's engine: the rig it plays")):
      text(if pedal_state == "connecting": "Connecting…" else: "Reconnect")
      proc onclick(ev: Event, v: VNode) = connect_now(true)
  if pedal == nil and fw_pedal == nil:
    let why = if have_pedal_js(): $pedal_unavailable() else: "Connecting isn't available here"
    return build_html(button(class = "btn connect", disabled = why != "" or pedal_state == "connecting",
                            title = if why != "": why else: "Connect a pedal over USB")):
      text(if pedal_state == "connecting": "Connecting…" else: "Connect")
      proc onclick(ev: Event, v: VNode) = connect_now(true)
  if pedal_state == "connected":
    # (one button: its dot, lit and breathing, says it's connected; it lets the pedal go)
    return build_html(span(class = "pedalconn connected")):
      button(class = "btn small", title = "Connected: changes go to the pedal as you make them. Click to disconnect",
             `aria-label` = "Connected. Disconnect"):
        span(class = "dot")
        text "Disconnect"
        proc onclick(ev: Event, v: VNode) = disconnect()
  build_html(span(class = "pedalconn " & pedal_state)):
    span(class = "dot")
    if pedal_state == "firmware":
      button(class = "btn small", title = "The pedal runs other firmware than this editor carries"):
        text "Needs an update"
        proc onclick(ev: Event, v: VNode) =
          fw_dlg = %*{"kind": "other", "firmware": parse_json($fw_pedal.pedal_firmware)}
          redraw()
    else:
      text(if pedal_state == "lost": "Looking…" else: "Connected")
    button(class = "btn small", title = "Let the pedal go: the simulator takes over"):
      text(if pedal_state == "lost": "Use the simulator" else: "Disconnect")
      proc onclick(ev: Event, v: VNode) = disconnect()
