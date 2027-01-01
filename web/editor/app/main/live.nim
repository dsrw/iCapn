## Kept in step, live: the document and the pedal (or the simulator) as either changes
## (PEDAL-CONNECT.md, "Kept in step"). (Part of main.nim, which includes it.)

# --- kept in step, live: the real pedal, or the simulator --------------------------------------

proc live_ok(l: Live): bool =
  if l == nil: false
  elif l.is_sim: sim != nil and sim == l.to and pedal == nil
  else: pedal != nil and l.to == pedal and pedal_state == "connected" and pedal_ready

proc live_upload(l: Live): Upload =
  ## The document as this pedal takes it: what it holds, if the document is
  ## the one taken from it.
  if l.key != "" and rig_key(doc) == l.key: l.held
  elif l.is_sim: up
  else: upload(doc)

proc live_send(l: Live)

# Its states (`Outgoing`, `Incoming`): every move is one of these.

proc uploading(l: Live): bool = l.outgoing in {OUT_SENDING, OUT_SENDING_AGAIN}
  ## An upload under way.

proc reading(l: Live): bool = l.incoming in {IN_READING, IN_READING_AGAIN}
  ## A change made in its menus being read back.

proc coming(l: Live): bool =
  ## Something of this editor's on its way to it, or going after (what it does now is
  ## older: a moment).
  l.live_ok and l.outgoing != OUT_IDLE

proc send_wanted(l: Live) =
  ## A change to send while an upload or a read is under way: it goes after it.
  case l.outgoing
  of OUT_IDLE: l.outgoing = OUT_QUEUED            # (behind a read: `take_ends`)
  of OUT_SENDING: l.outgoing = OUT_SENDING_AGAIN
  of OUT_QUEUED, OUT_SENDING_AGAIN, OUT_WAITING: discard   # (waiting: its timer, or the read's end)

proc send_starts(l: Live) =
  ## An upload goes: from nothing, a change queued, or waiting for its menus (that
  ## timer dropped: this is the try).
  if l.retry != 0:
    clear_timeout(l.retry)
    l.retry = 0
  l.outgoing = OUT_SENDING

proc send_ends(l: Live): bool =
  ## The upload's answered (or no longer matters): true if the rig changed meanwhile,
  ## to go next.
  result = l.outgoing == OUT_SENDING_AGAIN
  l.outgoing = OUT_IDLE

proc retry_due(l: Live) =
  ## Waited RETRY_MS for its menus: sent again.
  l.retry = 0
  if l.outgoing == OUT_WAITING: l.outgoing = OUT_IDLE
  l.live_send()

proc send_refused(l: Live) =
  ## Its menus are in use (NAK busy): sent again in RETRY_MS, or with the next change.
  l.outgoing = OUT_WAITING
  l.retry = set_timeout(proc () = l.retry_due(), RETRY_MS)

proc menus_changed(l: Live) =
  ## Its menus changed the rig (its stream's `config` event, the rig flag): read back
  ## now, or after the read under way, or once it's live.
  case l.incoming
  of IN_IDLE: l.incoming = IN_MOVED
  of IN_READING: l.incoming = IN_READING_AGAIN
  of IN_MOVED, IN_READING_AGAIN: discard
  l.live_take()

proc take_starts(l: Live) =
  ## A read of its rig goes (it changed, or holds what it wasn't last seen to).
  l.incoming = IN_READING

proc take_ends(l: Live) =
  ## The read's back: changed again meanwhile, it's read again next, before anything's
  ## sent (IN_MOVED).
  l.incoming = if l.incoming == IN_READING_AGAIN: IN_MOVED else: IN_IDLE

proc unqueue(l: Live) =
  ## A change queued behind the read that's back goes now (`live_send`, merged with
  ## what it took), or, no longer live, is dropped (connecting puts them in step).
  if l.outgoing == OUT_QUEUED: l.outgoing = OUT_IDLE

proc live_send(l: Live) =
  ## The rig as it is now, to the pedal. Changes made while one is on its way
  ## go next, together; one made in its menus meanwhile is taken here first
  ## (merged with this one: never undone by it). Someone using its menus: it
  ## waits till they're done.
  if not l.live_ok: return
  let pu = l.live_upload
  if pu.error != "": return                  # it keeps what it has till it's fixed
  let fp = fp_hex(pu.fingerprint)
  if fp == l.sent and not l.mark: return
  if l.uploading or l.reading:
    l.send_wanted()
    return
  if l.incoming == IN_MOVED or (not l.is_sim and l.to.pedal_rig.fingerprint notin ["", l.seen]):
    l.live_take()
    return
  if not l.is_sim and (pedal_saving > 0 or pedal_uploads > 0): return   # (one transfer at a time: after it, `save_on` / below)
  l.send_starts()
  var bytes: seq[int]
  for b in pu.program: bytes.add int(b)
  let to = l.to
  let id = doc.rig_id
  if not l.is_sim: inc pedal_uploads
  to.upload(bytes, byte_list(pu.config), proc (status: int) =
    let again = l.send_ends()
    if not l.is_sim:
      dec pedal_uploads
      if pedal_live != l and pedal_uploads == 0: send_to_pedal()   # (another's, held back by this one)
    if to != l.to or not l.live_ok:          # (it's in step again by connecting: nothing to go next)
      l.told_busy = false
      return
    case status
    of 1:
      l.told_busy = false
      l.sent = fp
      l.base = pu.config
      l.mark = false
      if not l.is_sim: l.seen = to.pedal_rig.fingerprint
      sim_states = program_states(pu.program)
      if not l.is_sim and doc.rig_id == id:
        doc.record_sync fp
        storage_set(cstring(RIG_KEY & doc.rig_id), cstring(doc.pretty))
      page_in_step()
      if not l.is_sim:                       # (another rig on it: the one it played may be saved since)
        if id != listed_for: load_pedal_saved() else: keep_on_pedal()
    of 2:
      if not l.told_busy and not l.is_sim and fp != l.sent:   # (not for saying they're in step)
        say("The pedal's menus are open: this change goes once they close.")
        l.told_busy = true
      l.send_refused()
    else:
      l.told_busy = false
      if l.is_sim:
        restart_sim()
        return
      if pedal_state == "connected": oops("The change didn't reach the pedal: check the cable. It goes again with the next change.")
    if again: l.live_send()
    redraw())

proc took_other(l: Live, pd: JsonNode, blob: string, prog: seq[uint8], fp: string) =
  ## Another rig on the pedal (Load rig, in its menus): it opens here. One of
  ## yours as the pedal has it opens as it is; one the pedal has another
  ## version of comes in as the pedal has it, yours kept beside it, renamed.
  let id = pd.rig_id
  let mine = stored_rig(id)
  var t: JsonNode
  var kept = ""
  if mine != nil and fp_hex(upload(mine).fingerprint) == fp:
    t = mine
  else:
    t = taken_rig(pd, mine, fp, id)
    if mine != nil:
      let k = kept_rig(mine, rig_names() & @[t.rig_name], $fresh_id())
      store_rig(k)
      kept = k.rig_name
  if not l.is_sim: t.note_held(fp_hex(blob_fingerprint(blob)))
  syncing = true
  show(t)
  syncing = false
  l.sent = fp
  l.base = blob
  l.key = rig_key(doc)
  l.held = Upload(config: in_step(blob), program: prog, fingerprint: blob_fingerprint(blob))
  l.mark = not l.is_sim
  pedal_ready = true
  if not l.is_sim: load_pedal_saved()          # (it kept the one it played: its list again)
  say("The pedal loaded “" & doc.rig_name & "”: it's open here" &
      (if kept != "": " (your version of it is “" & kept & "”)." else: "."))

proc live_take(l: Live) =
  ## A change made in its own menus, taken here (a run of them: one undo
  ## step). What this editor changed that it doesn't have yet stays, on top:
  ## a setting both changed is the pedal's, as it was being changed there.
  if not l.live_ok: return
  if l.reading:
    l.incoming = IN_READING_AGAIN            # (changed meanwhile: as `menus_changed` has it)
    return
  l.take_starts()
  let to = l.to
  let seen = if l.is_sim: "" else: to.pedal_rig.fingerprint
  to.read_rig(proc (config, program: seq[int], ok: bool) =
    l.take_ends()
    if to != l.to or not l.live_ok:          # (changed again meanwhile: read once it's live again)
      l.unqueue()
      return
    if ok: l.seen = seen                     # (a change since: its event says so)
    let theirs = blob_of(config)
    let fp = if ok: fp_hex(blob_fingerprint(theirs)) else: ""
    if ok and fp != l.sent:
      let mine = l.live_upload
      var blob = theirs
      var prog: seq[uint8]
      for b in program: prog.add uint8(b and 0xFF)
      if mine.error == "" and l.base != "" and fp_hex(mine.fingerprint) != l.sent:
        # Changed here too, and not sent yet (its menus were in use): both.
        blob = merge_configs(l.base, mine.config, theirs)
        if source_of(blob) != source_of(theirs): prog = mine.program
      let r = doc_from_pedal(blob)
      if r.doc == nil:
        oops(if OLD_FORMAT in r.error: PEDAL_RIG_OLD else: "The pedal's rig changed but couldn't be read.")
      elif r.doc.rig_id != "" and r.doc.rig_id != doc.rig_id:
        l.took_other(r.doc, theirs, prog, fp)
      else:
        var t = taken_rig(r.doc, doc, fp, doc.rig_id)
        if not l.is_sim: t.note_held(fp_hex(blob_fingerprint(blob)))
        l.sent = fp
        l.base = theirs
        l.key = rig_key(t)
        l.held = Upload(config: in_step(blob), program: prog, fingerprint: blob_fingerprint(blob))
        l.mark = not l.is_sim
        if now_ms() - l.took_at < TAKE_RUN_MS and l.took != "" and $doc == l.took:
          doc = t                            # the same run of changes: the same undo step
          future = @[]
          changed()
        else: commit(t)
        l.took_at = now_ms()
        l.took = $doc
        say(if l.is_sim: "Changed in the simulator's menus, and taken here."
            else: "Changed on the pedal, and taken here.", proc () = undo())
    elif not ok and not l.is_sim:
      oops("The pedal's rig changed but couldn't be read.")
    if l.incoming == IN_MOVED: l.live_take() # (read again first: a change queued here waits for it)
    else:
      l.unqueue()
      l.live_send()                          # (merged: this editor's part goes to it)
    redraw())

proc live_probe(): cstring {.exportc: "icapLiveProbe".} =
  ## For the tests (sim/editor_sync_selftest.mjs): what each pedal kept in
  ## step holds, as this editor knows it, and the document's fingerprint for it.
  var r = new_j_object()
  for (name, l) in [("pedal", pedal_live), ("sim", sim_live)]:
    if l.live_ok:
      r[name] = %*{"sent": l.sent, "doc": fp_hex(l.live_upload.fingerprint),
                   "taken": l.key != "" and rig_key(doc) == l.key}
  cstring($r)

proc test_commit(text: cstring) {.exportc: "icapCommit".} =
  ## For the tests (sim/editor_onemode_selftest.mjs): a new version of the
  ## document, as an edit makes one (one the pedal can't run, say).
  commit(parse_json($text))
  redraw()

proc send_to_pedal() =
  ## Live sync with the real pedal (once they're synced): `live_send`; and the rig opened
  ## kept there, once it plays it (`keep_on_pedal`).
  if pedal_live != nil: pedal_live.live_send()
  keep_on_pedal()

proc update_sim() =
  ## The document's new version, sent to the running pedal as an upload: it
  ## keeps its state (switches, memories, the page), as a real pedal does.
  ## One that can't run yet (a problem to fix) isn't sent: the pedal carries
  ## on with the last that could. (Drawn for another board: the simulator
  ## starts over as that one.)
  drawn = rig_device(doc)
  if pedal == nil and sim != nil and sim_board_of(drawn) != sim_board:
    restart_sim()
    return
  if pedal != nil:
    if sim == nil: restart_sim()
    send_to_pedal()
    return
  if sim == nil:
    restart_sim()
    return
  starting_parts()                           # parts that are new start as the pedal will have them
  if sim_live != nil: sim_live.live_send()
