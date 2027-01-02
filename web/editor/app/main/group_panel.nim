## A group's panel: what it sets of each gear's parts. (Part of main.nim, which includes it.)

# --- what a group sets: each part, or leaves it ----------------------------------------------

proc member_label(g: JsonNode, p: JsonNode, kind: string): VNode =
  let named = g.is_memory or g.two_or_more(kind)
  build_html(span(class = if named: "mpart" else: "")):
    if named: text p.name_of(g.name_of("?"))

proc member_toggle(grp, gid, pid: string): VNode =
  let g = doc.gear(gid)
  let v = doc.group(grp)["sets"][gid]{pid}
  proc put(x: JsonNode) = edit(proc (d: JsonNode) = d.set_member_part(grp, gid, pid, x))
  build_html(span(class = "mset")):
    member_label(g, g.toggle_part(pid), TOGGLES)
    tdiv(class = "seg"):
      button(class = if v != nil and v.get_bool: "on" else: ""):
        text "On"
        proc onclick(ev: Event, n: VNode) = put(%true)
      button(class = if v != nil and not v.get_bool: "on" else: ""):
        text "Off"
        proc onclick(ev: Event, n: VNode) = put(%false)
      button(class = if v == nil: "on" else: "", title = "The group leaves it as it is"):
        text "Unchanged"
        proc onclick(ev: Event, n: VNode) = put(nil)

proc seg_button(name: string, on: bool, value: string, put: proc (v: string)): VNode =
  build_html(button(class = if on: "on" else: "")):
    text name
    proc onclick(ev: Event, n: VNode) = put(value)

proc member_list(grp, gid, lid: string): VNode =
  let g = doc.gear(gid)
  let l = g.list_part(lid)
  let v = doc.group(grp)["sets"][gid]{lid}
  let gone = v != nil and v.kind == JString and l.option(v.get_str) == nil   # (its option went)
  proc put(x: string) = edit(proc (d: JsonNode) = d.set_member_part(grp, gid, lid, (if x == "": nil else: %x)))
  # (A few short options: buttons, as a switch's On, Off, Unchanged; more, a menu.)
  var chars = 0
  for o in l.options: chars += o.name_of("?").len
  let few = l.options.len <= 3 and chars <= 14 and not gone
  build_html(span(class = "mset")):
    member_label(g, l, LISTS)
    if few:
      tdiv(class = "seg"):
        for (oid, name) in option_pairs(l): seg_button(name, v.get_str("") == oid, oid, put)
        button(class = if v == nil: "on" else: "", title = "The group leaves it as it is"):
          text "Unchanged"
          proc onclick(ev: Event, n: VNode) = put("")
    else: choice((if gone: "\u0001" else: v.get_str("")),
           (if gone: @[("\u0001", "Pick one…")] else: @[]) & @[("", "Unchanged")] & option_pairs(l),
           l.name_of(g.name_of("?")), put)

proc member_knob(grp, gid, kid: string): VNode =
  let k = doc.gear(gid).knob(kid)
  let v = doc.group(grp)["sets"][gid]{kid}
  # (A number, or Unchanged lit: as a switch's On, Off, Unchanged.)
  build_html(label(class = if v != nil: "mknob set" else: "mknob")):
    text k.name_of(kid)
    tdiv(class = "seg kseg"):
      input(class = "in num", `type` = "number", min = $k.knob_lo, max = $k.knob_hi,
            placeholder = $k.knob_lo & "–" & $k.knob_hi, value = (if v != nil: $v.get_int else: "")):
        proc onchange(ev: Event, n: VNode) =
          let t = ($ev.value_of).strip
          var x: JsonNode = nil
          if t != "":
            try: x = %clamp(parse_int(t), k.knob_lo, k.knob_hi)
            except ValueError: return
          edit(proc (d: JsonNode) = d.set_member_part(grp, gid, kid, x))
      button(class = if v == nil: "on" else: "", title = "The group leaves it as it is"):
        text "Unchanged"
        proc onclick(ev: Event, n: VNode) =
          ev.prevent_default                    # (in a label: not a click on its field too)
          edit(proc (d: JsonNode) = d.set_member_part(grp, gid, kid, nil))

proc member_entry(grp, gid, pid: string): VNode =
  ## A control in a group, under its own gear (a footswitch, a controller's pad, knob or fader): set
  ## as what it stands for takes (`stands_for`: on or off, one of its states, a number); Remove takes
  ## it out.
  let c = doc.entry_control(gid, pid)
  let st = doc.stands_for(c)
  let v = doc.group(grp)["sets"][gid]{pid}
  let name = if gid == PEDAL_ID: doc.entry_name(gid, pid)
             else: doc.entry_label(gid, pid, doc.gear(gid).find_part(pid).name_of(pid))   # (mirroring: MUFF, not Pad 1)
  proc put(x: JsonNode) =
    edit(proc (d: JsonNode) =
      let s = d.group(grp).obj("sets")
      if x != nil: s.obj(gid)[pid] = x
      elif s{gid} != nil:
        s[gid].drop pid
        if s[gid].len == 0: s.delete gid)
  proc leave(): VNode =
    build_html(button(title = "Out of the group")):
      text "Remove"
      proc onclick(ev: Event, n: VNode) =
        ev.prevent_default
        put(nil)
  case st.kind
  of "knob":
    build_html(label(class = "mknob set")):
      text name
      tdiv(class = "seg kseg"):
        input(class = "in num", `type` = "number", min = $st.lo, max = $st.hi,
              placeholder = $st.lo & "–" & $st.hi, value = (if v != nil and v.kind == JInt: $v.get_int else: "")):
          proc onchange(ev: Event, n: VNode) =
            let t = ($ev.value_of).strip
            if t == "": return
            try: put(%clamp(parse_int(t), st.lo, st.hi))
            except ValueError: discard
        leave()
  of "states":
    build_html(span(class = "mset")):
      span(class = "mpart"): text name
      tdiv(class = "seg"):
        for (oid, oname) in option_pairs(st.list): seg_button(oname, v.get_str("") == oid, oid, proc (x: string) = put(%x))
        leave()
  else:
    build_html(span(class = "mset")):
      span(class = "mpart"): text name
      tdiv(class = "seg"):
        button(class = if v == %true: "on" else: ""):
          text "On"
          proc onclick(ev: Event, n: VNode) = put(%true)
        if st.can_off:
          button(class = if v == %false: "on" else: ""):
            text "Off"
            proc onclick(ev: Event, n: VNode) = put(%false)
        leave()

proc member_row(grp, gid: string): VNode =
  ## What a group sets one piece of gear's parts to, and its controls in the group (`member_entry`).
  let g = doc.gear(gid)
  let m = doc.group(grp)["sets"][gid]
  var did = ""
  for a in g.actions:
    if m{a.part_id}.get_bool(false) and did == "": did = a.part_id
  var entries: seq[string]
  for pid, _ in m.get_fields:
    if doc.entry_control(gid, pid) != nil: entries.add pid
  # (The Pedal: what's in it, each switch and the tuner added on the drawing; its own parts (its
  # variables, page, brightness) while it's in itself, its body clicked: `pedal_in`.)
  let own_in = gid == PEDAL_ID and pedal_in(grp)
  let shown = proc (p: JsonNode): bool =
    gid != PEDAL_ID or m{p.part_id} != nil or own_in and not (p.is_states or p.part_id == PEDAL_TUNER)
  let toggles = g.use_parts(TOGGLES, PU_SET).filter(shown)
  let lists = g.lists.filter(shown)
  let knobs = g.use_parts(KNOBS, PU_SET).filter(shown)
  let rows = toggles.len + lists.len + (if g.actions.len > 0: 1 else: 0) + entries.len
  # (More than one thing to set, or one and knobs: the gear's name above them and its knobs too, in
  # a table; one alone: beside it; only knobs: under it, side by side.)
  let stack = rows > 1 or rows == 1 and knobs.len > 0
  build_html(tdiv(class = if stack: "mrow stack" else: "mrow")):
    tdiv(class = "mtop"):
      go_link("gear", gid)
      span(class = "mctl"):
        for t in toggles: member_toggle(grp, gid, t.part_id)
        for l in lists: member_list(grp, gid, l.part_id)
        if g.actions.len > 0:
          choice(did, @[("", if g.toggles.len + g.lists.len > 0: "No action" else: "Do nothing")] &
                 action_pairs(g, "Trigger "), "Action", proc (v: string) =
            edit(proc (d: JsonNode) =
              for a in d.gear(gid).actions: d.set_member_part(grp, gid, a.part_id, nil)
              if v != "": d.set_member_part(grp, gid, v, %true)))
        for pid in entries: member_entry(grp, gid, pid)
        if rows == 0 and knobs.len == 0:
          span(class = "hint"): text "Nothing to set"
        if stack:                                   # (in the table, under its switches)
          for k in knobs: member_knob(grp, gid, k.part_id)
    if not stack and knobs.len > 0:
      tdiv(class = "mknobs"):
        for k in knobs: member_knob(grp, gid, k.part_id)

proc group_panel(id: string): VNode =
  let gr = doc.group(id)
  build_html(tdiv(class = "form")):
    tdiv(class = "kind"): text "Group"
    text_in(gr.name_of(id), "Name", proc (v: string) =
      if v != "": edit(proc (d: JsonNode) = d.group(id)["name"] = %v), "in name")
    h4:
      text "Sets"
      info("Applying " & gr.name_of(id) & " sets each of these. Anything not listed here, or set to Unchanged, " &
           "stays as it is.")
    if doc.stored_in(id):
      hint("A Store in group step changes these on the pedal. The values here are where they start.")
    if gr{"sets"}.len == 0: hint("It doesn't set anything yet.")
    else:
      tdiv(class = "members"):
        for gid, _ in gr["sets"].pairs:
          if doc.gear(gid) != nil: member_row(id, gid)
    tdiv:
      if group_edit == id: button_to("Done", proc () = group_edit = "", "btn primary")
      else: button_to("Choose gear…", proc () =
        picking = nil
        group_edit = id)
    label(class = "field"):
      input(`type` = "checkbox", checked = gr.is_exclusive):
        proc onchange(ev: Event, v: VNode) =
          let x = ev.checked_of
          edit(proc (d: JsonNode) = d.set_exclusive(id, x))
      text "Radio group"
      info(RADIO_WORDS)
    if gr.is_exclusive and gr.pedal_number == 0:
      hint("The pedal's Groups menu has room for 8 radio groups, and all 8 are taken. You can only change " &
           "this one here in the editor.")
    label(class = "field"):
      input(`type` = "checkbox", checked = gr{"show"}.get_bool(false)):
        proc onchange(ev: Event, v: VNode) =
          let x = ev.checked_of
          edit(proc (d: JsonNode) = d.group(id)["show"] = %x)
      text "Show in status"
      info("While the rig matches everything this group sets, the pedal's status line shows the group's name. " &
           "This is handy for song sections like Verse and Chorus.")
    h4: text "Used by"
    used_list("group", id)
    if doc.group_ids.len > 1:
      h4: text "Order"
      order_buttons(doc.group_ids.find(id), doc.group_ids.len, proc (to: int) =
        edit(proc (d: JsonNode) = d.move_group(id, to)))
      hint("Its position in the list on the left. You can also drag it there.")
    tdiv(class = "danger-zone"):
      button_to("Delete " & gr.name_of(id), proc () =
        let name = gr.name_of(id)
        group_edit = ""
        deleted("Deleted " & name & ".", proc (d: JsonNode) = d.delete_group(id)), "btn danger")
