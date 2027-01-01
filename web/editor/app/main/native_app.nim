## The app (apple/: native.js): its toolbar and panel; and what's done after each draw. (Part of
## main.nim, which includes it.)

# --- the app (apple/: native.js) --------------------------------------------------------------------
# Its toolbar does what the top bar does here, and its panel holds the right side: after each
# draw the right side goes into the panel's window (the first time, opening it), and what
# the toolbar shows goes to the app when it changes. The app's buttons call `icap_app_do`.

proc panel_attach() {.importjs: "icapPanelAttach(icapQ('aside.right'))".}
proc native_post(state: cstring) {.importjs: "icapNativePost(#)".}

proc native_state(): string =
  var rigs = new_j_array()
  for r in rig_rows():                    # (Your rigs: here and, connected, on the pedal)
    rigs.add %*{"id": r.id, "name": r.name, "tag": row_tag(r), "onPedal": r.pedal != nil and pedal_listed(),
                "serial": (if r.pedal != nil: r.pedal{"serial"}.get_int else: 0)}
  var examples = new_j_array()
  for e in EXAMPLE_DOCS: examples.add %e[1]
  var problems = new_j_array()
  if err_shown(): problems.add %*{"label": CANT_RUN, "text": up.error, "blocks": true}
  for pr in probs:
    let (s, _) = problem_sel(pr)
    problems.add %*{"label": (if s.t != "": sel_label(s) else: pr.what), "text": pr.text, "blocks": pr.blocks}
  let why = if have_pedal_js(): $pedal_unavailable() else: "Connecting isn't available here"
  let ped = if pedal == nil and fw_pedal == nil: (if pedal_state == "connecting": "connecting" else: "none")
            elif pedal_state == "": "connected" else: pedal_state
  # Picking, or a group's gear chosen (the page's banner, which the app's bars stand for): what to do,
  # its button (Cancel, Done), and what + makes for it ("gear", "group", or nothing).
  let (pick, pick_end, pick_add) =
    if picking != nil:
      (picking.prompt, "Cancel",
       if picking.ctl_ok != nil: "" elif picking.want == W_GROUP: "group" else: "gear")
    elif group_edit != "":
      ("Pick gear to add it to " & doc.group(group_edit).name_of("the group") & " or take it out.", "Done", "")
    else: ("", "", "")
  $(%*{"type": "state", "rig": doc.rig_name, "rigId": doc.rig_id, "rigs": rigs, "examples": examples,
       "canUndo": past.len > 0, "canRedo": future.len > 0,
       "mode": (if click_use == CLICK_PLAY: "play" else: "select"),
       "panelOpen": panel_open and picking == nil and group_edit == "",   # (picking, the sheet down: back after)
       "title": (if sel.t == "": "" else: sel_label(sel)), "problems": problems,
       "pedal": ped, "unavailable": why,
       "busy": picking != nil or group_edit != "" or sync_open or fw_dlg != nil or learn_gear != "" or making != nil,
       "pick": pick, "pickEnd": pick_end, "pickAdd": pick_add,
       "notice": (if notice == "": new_j_null() else: %*{"id": notice_id, "text": notice, "error": notice_error,
                                                     "action": (if notice_act != nil: notice_label else: "")})})

proc native_after_render() =
  panel_attach()
  native_post(cstring(native_state()))

proc open_text(t: string) =
  ## A rig from a file's text, as a new rig (Open a file).
  try:
    let d = parse_json(t)
    let bad = version_error(d)
    if bad == "": add_rig(d)
    elif OLD_FORMAT in bad: oops("That rig is in a format this editor can't open.")
    else: oops("That file isn't an iCap'n document.")
  except: oops("That file isn't JSON.")

proc icap_app_do(action, arg: cstring) {.exportc.} =
  ## What the app's toolbar and menus ask for.
  let a = $arg
  case $action
  of "undo": undo()
  of "redo": redo()
  of "select_mode": click_use = CLICK_EDIT
  of "play_mode": to_play()
  of "add_group": add_group_clicked()
  of "add_gear": add_gear_clicked()
  of "notice_act", "notice_done":         # the app's alert or pill: its button, or closed
    if a == $notice_id:
      let act = if $action == "notice_act": notice_act else: nil
      notice = ""
      notice_act = nil
      if act != nil: act()
  of "end_pick":                          # (the app's Cancel or Done: the banner's)
    if picking != nil: picking = nil
    elif group_edit != "": group_edit = ""
  of "panel": panel_open = a == "1"
  of "rig": (if a != doc.rig_id: open_rig(a))
  of "pedal_rig":                         # one only on the pedal, by its serial
    for r in rig_rows():
      if r.id == "" and r.pedal != nil and $r.pedal{"serial"}.get_int == a: open_row(r)
  of "new_rig": add_rig(new_doc(), "My rig")
  of "duplicate": add_rig(doc, doc.rig_name & " copy")
  of "delete_rig": delete_row(open_row_of())           # (connected: here and on the pedal)
  of "remove_from_pedal": remove_from_pedal(open_row_of())
  of "rename": edit(proc (d: JsonNode) = d["name"] = %(if a.strip == "": "My rig" else: a.strip))
  of "example":
    let k = try: parse_int(a) except ValueError: -1
    if k in 0 ..< EXAMPLE_DOCS.len: add_rig(parse_json(EXAMPLE_DOCS[k][3]), EXAMPLE_DOCS[k][1])
  of "open_text": open_text(a)
  of "open_file": choose_file(proc (t: cstring) = (open_text($t); redraw()))
  of "export":
    native_post(cstring($(%*{"type": "export", "name": slug_file(doc.rig_name) & ".json", "text": doc.pretty})))
  of "problem":
    let k = (try: parse_int(a) except ValueError: -1) - (if err_shown(): 1 else: 0)
    if k in 0 ..< probs.len:
      let (s, pg) = problem_sel(probs[k])
      if pg != "": page = pg
      if s.t != "": select(s.t, s.id)
  of "connect": connect_now(true)
  of "disconnect": disconnect()
  of "update":
    if fw_pedal != nil:
      fw_dlg = %*{"kind": "other", "firmware": parse_json($fw_pedal.pedal_firmware)}
  else: discard
  redraw()

proc icap_app_redraw() {.exportc.} = redraw()


proc logs_follow(snap: bool) {.importjs: "icapLogsFollow(#)".}

proc after_render() =
  if tip_open != "": fit_tip()
  if adding != nil and adding.focus:
    adding.focus = false
    focus_picker()
  # Somewhere new starts at the top; going back returns to where it was left.
  let place = sel.t & ":" & sel.id & "@" & cur_page()
  if place != shown_place:
    set_panel_scroll(max(back_scroll, 0))
    shown_place = place
  back_scroll = -1
  var pairs: seq[cstring]
  if sel.t != "" and picking == nil and group_edit == "" and not quiet() and not short_window():   # (short: a section at a time)
    let me = "#left [data-t=\"" & sel.t & "\"][data-id=\"" & sel.id & "\"]"
    for (t, id) in links(sel):
      let other = "#left [data-t=\"" & t & "\"][data-id=\"" & id & "\"]"
      if is_control(sel.t):
        pairs.add cstring(me)
        pairs.add cstring(other)
      elif is_control(t):
        pairs.add cstring(other)
        pairs.add cstring(me)
  if pick_focus != "":                      # (a pick made: what it was for, in sight and focused)
    focus_picked(cstring(pick_focus))
    pick_focus = ""
  if open_menu != "": clamp_menus()        # (inside the window: a narrow one's ⚠ ran off its right)
  bar_rows()                               # (one row or two: the panel's button never wrapped)
  fit_short(short_window())                # (first: the lines go where the drawings are, scaled)
  draw_lines(pairs)
  logs_follow(log_snap)
  log_snap = false
  if native_app(): native_after_render()
