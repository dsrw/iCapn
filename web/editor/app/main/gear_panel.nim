## Gear's panel: its parts, a controller's, the Pedal's own. (Part of main.nim, which includes
## it.)

proc elsewhere_item(pg: string, i: int, c: JsonNode): VNode =
  ## A switch on another page.
  build_html(li):
    a(class = "go"):
      text "Footswitch " & $i & (if label_text(c) != "": " · " & label_text(c) else: "")
      proc onclick(ev: Event, v: VNode) =
        page = pg
        select("switch", $i, push_history = true)
    span(class = "hint"): text " on " & doc.pages[doc.page_index(pg)].name_of(pg)

proc used_list(t, id: string): VNode =
  var here: seq[Sel]
  for (tt, ii) in links(Sel(t: t, id: id)):
    if is_control(tt) or tt in ["group", "dial"]: here.add Sel(t: tt, id: ii)
  var other: seq[(string, int, JsonNode)]      # switches on other pages
  if doc.paged:
    for c in doc{"controls"}.get_elems:
      let p = c{"page"}.get_str
      if p != "" and c.owner_of == PEDAL_ID and p != cur_page() and (t, id) in c.control_targets:
        other.add (p, c.slot_of.index, c)
  build_html(tdiv):
    if here.len == 0 and other.len == 0: hint("Nothing uses it yet.")
    else:
      ul(class = "used"):
        for h in here:
          li:
            go_link(h.t, h.id)
            if h.t == "group": text " (in it)"
        for (p, i, c) in other: elsewhere_item(p, i, c)

proc upd_gear(id: string, f: proc (g: JsonNode)) =
  edit(proc (d: JsonNode) =
    f(d.gear(id))
    d.prune)

proc upd_part(gid, pid: string, f: proc (p: JsonNode)) =
  upd_gear(gid, proc (g: JsonNode) = f(g.find_part(pid)))

proc template_button(id: string, k: int): VNode =
  let (tpl, title, words) = TEMPLATES[k]
  build_html(button):
    bold: text title
    small: text words
    proc onclick(ev: Event, v: VNode) = edit(proc (d: JsonNode) = d.apply_template(id, tpl))

proc remove_button(what: string, f: proc ()): VNode =
  ## A part's ✕: "Remove this knob" (Undo brings it back; no toast, as for every part).
  build_html(button(class = "x", title = "Remove this " & what)):
    text "✕"
    proc onclick(ev: Event, v: VNode) = f()

proc part_head(id, pid, words: string, named: bool): VNode =
  ## A part's name (when it needs one) and its ✕.
  let g = doc.gear(id)
  let p = g.find_part(pid)
  build_html(tdiv(class = "parthead")):
    if named:
      text_in(p.name_of(""), words & " name", proc (v: string) =
        upd_part(id, pid, proc (p: JsonNode) =
          if v == "": p.drop "name" else: p["name"] = %v), "in", g.name_of(id))
    else: span(class = "grow")
    remove_button(words.to_lower_ascii, proc () = edit(proc (d: JsonNode) = d.delete_part(id, pid)))

proc toggle_steps(id, pid: string): VNode =
  ## A toggle's own steps, after its messages: When it turns on, When it
  ## turns off (however it's turned: a step, a group applied).
  let on_root = "do_on:" & id & "/" & pid
  let off_root = "do_off:" & id & "/" & pid
  build_html(tdiv):
    if has_part_steps(on_root): part_steps_block(on_root, "When it turns on")
    if has_part_steps(off_root): part_steps_block(off_root, "When it turns off")
    if not has_part_steps(on_root) or not has_part_steps(off_root):
      tdiv(class = "adds"):
        if not has_part_steps(on_root): part_steps_add(on_root, "+ When it turns on")
        if not has_part_steps(off_root): part_steps_add(off_root, "+ When it turns off")

proc remove_option_clicked(id, lid: string, k: int) =
  ## A list's option goes, with Undo.
  let o = doc.gear(id).list_part(lid).options[k]
  let oid = o{"id"}.get_str
  deleted("Took out " & o.name_of(oid) & "." & followers_words(id, lid, oid),
          proc (d: JsonNode) = d.remove_option(id, lid, k))

proc option_row(id, lid: string, n: int): VNode =
  let l = doc.gear(id).list_part(lid)
  let o = l.options[n]
  let send = l.option_send
  let root = "do:" & id & "/" & lid & "/" & o{"id"}.get_str
  proc upd(f: proc (o: JsonNode)) = upd_part(id, lid, proc (l: JsonNode) = f(l["options"][n]))
  build_html(tbody):
   tr:
    td: text_in(o.name_of(""), "Option name", proc (v: string) = upd(proc (o: JsonNode) = o["name"] = %v))
    td(class = "n"):
      if send != "":
        num_in(o{"value"}.get_int, "Value", proc (v: int) = upd(proc (o: JsonNode) = o["value"] = %v))
      elif o{"send"}.get_elems.len == 1 and o["send"][0]{"cc"} != nil:
        num_in(o["send"][0]["cc"].get_int, "CC", proc (v: int) = upd(proc (o: JsonNode) = o["send"][0]["cc"] = %v))
      else:
        span(class = "hint"): text(if o{"send"}.get_elems.len == 0: "nothing" else: $o["send"].len & " messages")
    td(class = "c"):
      if not has_part_steps(root): part_steps_add(root, "+ When chosen")
    td: remove_button("option", proc () = remove_option_clicked(id, lid, n))
   if has_part_steps(root):
    tr(class = "more"):
      td(colspan = "5"): part_steps_block(root, "When " & o.name_of(o{"id"}.get_str) & " is chosen")

proc set_option_send(d: JsonNode, gid, lid, how: string) =
  ## A list picks by program change, by one CC's values, or by each option's
  ## own CC. (A list that sends nothing is the Pedal's: gear's lists send.)
  let g = d.gear(gid)
  let l = g.list_part(lid)
  let ch = g{"channel"}.get_int(1)
  case how
  of "own":
    l.drop "send"
    let base = d.free_cc(ch)
    for k, o in l.options:
      o.drop "value"
      o["send"] = %*[{"cc": base + k, "value": 127}]
  else:
    l["send"] = if how == "cc": %*{"cc": d.free_cc(ch)} else: %"pc"
    for k, o in l.options:
      o.drop "send"
      if o{"value"} == nil: o["value"] = %k

proc int_box(v: JsonNode, aria, blank: string, lo, hi: int, commit_to: proc (v: JsonNode)): VNode =
  ## A number typed in, or blank (nil).
  text_in((if v != nil: $v.get_int else: ""), aria, proc (t: string) =
    if t == "": commit_to(nil)
    else:
      try: commit_to(%clamp(parse_int(t), lo, hi))
      except ValueError: discard, "in num", blank)

proc knob_row(id, kid: string): VNode =
  ## A knob: its CC, range and start.
  let g = doc.gear(id)
  let k = g.knob(kid)
  let (lo, hi) = g.knob_range(k)
  let number = g.is_number(k)
  build_html(tr):
    td: text_in(k.name_of(""), "Knob name", proc (v: string) =
      upd_part(id, kid, proc (k: JsonNode) = k["name"] = %v))
    td(class = "n"): int_box(k{"cc"}, "CC", "", 0, 127, proc (v: JsonNode) =
      if v != nil:                     # (gear's knobs send: a number only remembered is the Pedal's)
        upd_part(id, kid, proc (k: JsonNode) =
          k["cc"] = v
          doc.gear(id).set_knob_range(k, k.knob_lo, k.knob_hi)))   # back inside 0..127
    td(class = "s"): int_box(%k.knob_lo, "From", "0", lo, hi, proc (v: JsonNode) =
      upd_part(id, kid, proc (k: JsonNode) =
        doc.gear(id).set_knob_range(k, (if v == nil: KNOB_LO else: v.get_int), k.knob_hi)))
    td(class = "s"): int_box(%k.knob_hi, "To", "127", lo, hi, proc (v: JsonNode) =
      upd_part(id, kid, proc (k: JsonNode) =
        doc.gear(id).set_knob_range(k, k.knob_lo, (if v == nil: KNOB_HI else: v.get_int))))
    td(class = "s"): int_box(k{"start"}, "Starts at", (if number: $k.knob_lo else: "—"), k.knob_lo, k.knob_hi, proc (v: JsonNode) =
      upd_part(id, kid, proc (k: JsonNode) =
        if v == nil: k.drop "start" else: k["start"] = v))
    td: remove_button("knob", proc () = edit(proc (d: JsonNode) = d.delete_part(id, kid)))

# --- a kind's parts: a row each, the rest behind ⋯ (a lone one's open till it's closed) ---------

proc shut_key(id, pid: string): string = id & "/" & pid & "/shut"

proc row_open(id, pid, kind: string, lone = false): bool =
  if lone: shut_key(id, pid) notin open_rows
  else: (id & "/" & pid) in open_rows or (id & "/" & kind) in open_all

proc flip_row(id, pid: string, lone: bool) =
  open_rows.flip(if lone: shut_key(id, pid) else: id & "/" & pid)

proc toggle_extras(t: JsonNode): bool =
  ## A toggle uses what's behind its ⋯: its row stays open.
  t{"start"}.get_bool(false) or t{"do_on"} != nil or t{"do_off"} != nil

proc more_button(id, pid: string, held_open: bool, lone = false): VNode =
  let shown = held_open or (if lone: shut_key(id, pid) notin open_rows else: (id & "/" & pid) in open_rows)
  build_html(button(class = "btn small more" & (if shown: " on" else: ""),
                   title = (if held_open: "It uses these, so they stay open" else: "More"),
                   disabled = held_open)):
    text "⋯"
    proc onclick(ev: Event, v: VNode) = flip_row(id, pid, lone)

proc toggle_row(id, pid: string, lone: bool): VNode =
  ## One toggle: name, CC (blank: none), on and off values; the rest (its own
  ## messages, how it starts) behind ⋯, open to begin with when it's the gear's only one.
  let g = doc.gear(id)
  let t = g.toggle_part(pid)
  let has_cc = t{"cc"} != nil
  let used = t.toggle_extras
  build_html(tbody(class = "kindrow")):
    tr:
      td: text_in(t.name_of(""), "Toggle name", proc (v: string) =
        upd_part(id, pid, proc (t: JsonNode) = (if v == "": t.drop "name" else: t["name"] = %v)), "in", g.name_of(id))
      td(class = "n"): int_box(t{"cc"}, "CC (blank: none)", "none", 0, 127, proc (v: JsonNode) =
        upd_part(id, pid, proc (t: JsonNode) =
          if v != nil: t["cc"] = v
          else:
            for k in ["cc", "on", "off"]: t.drop k))
      td(class = "n"):
        if has_cc: int_box(t{"on"}, "On value (blank: 127)", "127", 0, 127, proc (v: JsonNode) =
          upd_part(id, pid, proc (t: JsonNode) = (if v == nil: t.drop "on" else: t["on"] = v)))
      td(class = "n"):
        if has_cc: int_box(t{"off"}, "Off value (blank: 0)", "0", 0, 127, proc (v: JsonNode) =
          upd_part(id, pid, proc (t: JsonNode) = (if v == nil: t.drop "off" else: t["off"] = v)))
      td(class = "c"): more_button(id, pid, used, lone)
      td: remove_button("toggle", proc () = edit(proc (d: JsonNode) = d.delete_part(id, pid)))
    if used or row_open(id, pid, TOGGLES, lone):
      tr(class = "more"):
        td(colspan = "6"):
          tdiv(class = "extras"):
            if not has_cc and t{"do_on"} == nil and t{"do_off"} == nil:
              hint("This toggle sends no MIDI. The pedal just keeps track of whether it's on. To send MIDI, add steps for turning it on or off.")
            toggle_steps(id, pid)
            label(class = "field"):
              input(`type` = "checkbox", checked = t{"start"}.get_bool(false)):
                proc onchange(ev: Event, v: VNode) =
                  let on = ev.checked_of
                  upd_part(id, pid, proc (t: JsonNode) =
                    if on: t["start"] = %true else: t.drop "start")
              text "Initially on"

proc toggle_rows(id: string): VNode =
  build_html(table(class = "t kinds")):
    thead:
      tr:
        th: text "Name"
        th: text "CC"
        th(title = "The value it sends to turn on"): text "On"
        th(title = "The value it sends to turn off"): text "Off"
        th()
        th()
    let ts = doc.gear(id).toggles
    for t in ts: toggle_row(id, t.part_id, ts.len == 1)

proc list_row(id, lid: string, lone: bool): VNode =
  ## One list: name, how it picks; its options behind their count, open to begin
  ## with when it's the gear's only one.
  let g = doc.gear(id)
  let l = g.list_part(lid)
  let send = l.option_send
  let open = row_open(id, lid, LISTS, lone)
  build_html(tbody(class = "kindrow")):
    tr:
      td: text_in(l.name_of(""), "List name", proc (v: string) =
        upd_part(id, lid, proc (l: JsonNode) = (if v == "": l.drop "name" else: l["name"] = %v)), "in", g.name_of(id))
      td:
        tdiv(class = "how"):
          choice(if send == "": "own" else: send, @[("pc", "Program Change"), ("cc", "CC"), ("own", "A CC each")],
                 "Picks with", proc (v: string) = edit(proc (d: JsonNode) = d.set_option_send(id, lid, v)))
          if send == "cc":
            num_in(l["send"]{"cc"}.get_int, "Option CC", proc (v: int) =
              upd_part(id, lid, proc (l: JsonNode) = l["send"]["cc"] = %v))
      td(class = "c"):
        button(class = "btn small more" & (if open: " on" else: ""), title = "Its options"):
          text $l.options.len & (if l.options.len == 1: " option " else: " options ") & (if open: "▾" else: "▸")
          proc onclick(ev: Event, v: VNode) = flip_row(id, lid, lone)
      td: remove_button("list", proc () = edit(proc (d: JsonNode) = d.delete_part(id, lid)))
    if open:
      tr(class = "more"):
        td(colspan = "4"):
          tdiv(class = "extras"):
            table(class = "t"):
              tr:
                th: text "Option"
                th: text(case send
                         of "pc": "Program"
                         of "cc": "Value"
                         else: "CC")
                th()
                th()
              for n in 0 ..< l.options.len: option_row(id, lid, n)
            tdiv: button_to("+ Option", proc () = upd_part(id, lid, proc (l: JsonNode) = l.add_option), "btn small")

proc list_rows(id: string): VNode =
  build_html(table(class = "t kinds")):
    thead:
      tr:
        th: text "Name"
        th: text "Picks with"
        th()
        th()
    let ls = doc.gear(id).lists.filter_it(not it.is_builtin)
    for l in ls: list_row(id, l.part_id, ls.len == 1)

proc action_row(id: string, n: int): VNode =
  let x = doc.gear(id).actions[n]
  let (kind, num, value, held) = (x.action_kind, x.action_number, x.action_value, x.action_held)
  let aid = x.part_id
  proc message(kind: string, num, value: int, held: bool) =
    upd_part(id, aid, proc (a: JsonNode) = a.set_action_message(kind, num, value, held))
  build_html(tr):
    td: text_in(x.name_of(""), "Action name", proc (v: string) =
      upd_part(id, aid, proc (a: JsonNode) = a["name"] = %v))
    if x.action_custom:
      td(colspan = "4"): span(class = "hint"): text "Sends " & $x{"send"}.len & " messages"
    else:
      td: choice(kind, @[("cc", "CC"), ("pc", "Program Change"), ("note", "Note on")], "Sends", proc (v: string) =
        message(v, num, value, held))
      td(class = "n"): num_in(num, "Number", proc (v: int) = message(kind, v, value, held))
      td(class = "n"):
        if kind != "pc": num_in(value, "Value", proc (v: int) = message(kind, num, v, held))
      td(class = "c"):
        if kind != "pc":
          input(`type` = "checkbox", checked = held):
            proc onchange(ev: Event, v: VNode) = message(kind, num, value, ev.checked_of)
    td: remove_button("action", proc () = edit(proc (d: JsonNode) = d.delete_part(id, aid)))

proc pad_row(id: string, p: JsonNode): VNode =
  ## A pad: its name and its note (pressed: Note On, let go: Note Off, on the
  ## gear's channel; the computer colors it with a Note On on that note:
  ## PADS.md); behind ⋯, its When its color changes steps.
  let pid = p.part_id
  let root = "pad:" & id & "/" & pid
  let has = has_part_steps(root)
  build_html(tbody(class = "kindrow")):
   tr:
    td: text_in(p.name_of(""), "Pad name", proc (v: string) =
      upd_part(id, pid, proc (x: JsonNode) = x["name"] = %v))
    td(class = "n"): num_in(p.pad_note, "Note", proc (v: int) =
      upd_part(id, pid, proc (x: JsonNode) = x["note"] = %v))
    td(class = "c"): pad_dot(id, p)
    td(class = "c"): more_button(id, pid, has)
    td: remove_button("pad", proc () = edit(proc (d: JsonNode) = d.delete_part(id, pid)))
   if has or (id & "/" & pid) in open_rows:
    tr(class = "more"):
      td(colspan = "5"):
        if has: part_steps_block(root, "When its color changes")
        else: tdiv(class = "adds"): part_steps_add(root, "+ When its color changes")

proc dial_panel(key: string): VNode =
  ## A controller's knob, fader or encoder (CONTROLLERS.md): the gear knobs it
  ## turns, as an expression pedal's (the first leads), or the pedal control it's
  ## the same as; the CC it sends, the gear's.
  let k = key.find('/')
  let (gid, pid) = (key[0 ..< k], key[k + 1 .. ^1])
  let g = doc.gear(gid)
  let p = g.find_part(pid)
  if p == nil: return build_html(tdiv(class = "form"))
  let kind = g.part_kind(pid)
  let fader = kind == FADERS
  let enc = kind == ENCODERS
  let s = doc.dial_slot(gid, pid)
  let c = doc.control(s, page_of(s))
  let same = doc.same_of(s, page_of(s))
  # One mirroring another control shows the gear knob that one turns.
  let (kg, kp) = if same.kind != "": same_knob(same) else: doc.dial_knob(gid, pid, cur_page(gid))
  let kn = if kg != "": doc.gear(kg).knob(kp) else: nil
  let who = p.name_of(pid)
  build_html(tdiv(class = "form")):
    tdiv(class = "kind"): text (if fader: "Fader" elif enc: "Encoder" else: "Knob") & " · " & g.name_of(gid) & page_word(s)
    tdiv(class = "title"): text who
    if doc.paged(s.owner_of) and (c != nil or doc.own_on_pages(s)): pages_block(s, c, (if fader: "fader" elif enc: "encoder" else: "knob"))
    tdiv(class = "field"):
      text "From the " & g.name_of(gid) & ": CC " & $p{"cc"}.get_int & " on channel " & $g{"channel"}.get_int(1) &
           (if enc and p{"push_cc"} != nil: " (pressed: CC " & $p["push_cc"].get_int & ")" else: "")
    hint("You can change this in the gear's " & (if enc: "Encoders" elif fader: "Faders" else: "Knobs") & " section.")
    tdiv(class = "modes"):
      button(class = if same.kind == "" and not picking_mirror(s): "on" else: ""):
        bold: text "Turns gear knobs"
        small: text(if enc: "Each turn turns the knobs below" else: "Moving it turns the knobs below")
        proc onclick(ev: Event, v: VNode) =
          if picking_mirror(s): picking = nil
          if same.kind != "": edit(proc (d: JsonNode) = d.set_same(s, Slot(), page_of(s)))
      mirror_button(s, "it", same.kind != "")
    if same.kind != "": mirror_block(s, "it")
    else:
      followers_block(s)
      h4: text (if enc: "Turning it turns" else: "Moving it turns")
      turn_knobs(s, "dial:" & key, who)
      if c != nil and kn != nil:
        range_fields(s, c, kn, "From", "to")
      if kg == "":
        hint("It doesn't turn anything yet. Add a knob below.")
      elif fader:
        hint("Pickup: the fader takes over " & doc.ref_text(kg, kp) & " once you move it past " & doc.ref_text(kg, kp) &
             "'s current value. Any other knobs below move with it.",
             "Also called soft takeover. Until the fader reaches the knob's current value, it does nothing, so the " &
             "sound never jumps.")
      elif enc:
        hint("It turns " & doc.ref_text(kg, kp) & " from its current value, and any other knobs below move with it. " &
             "Pressing it does nothing.")
      else:
        hint("It turns " & doc.ref_text(kg, kp) & " from its current value. Any other knobs below move with it, each " &
             "over its own range.")
    if g.dialect == "minilab3":
      hint("The MiniLab's screen shows " & (if same.kind != "": "the first knob " & in_sentence(slot_name(same)) & " turns" else: "the first knob") &
           " as it changes, if the host passes SysEx.")

proc dial_row(id: string, p: JsonNode): VNode =
  ## A controller's knob, fader or encoder: its name, its CC (an encoder's push's), what it turns.
  let pid = p.part_id
  let enc = doc.gear(id).part_kind(pid) == ENCODERS
  let (kg, kp) = doc.dial_knob(id, pid, cur_page(id))
  let same = doc.same_of(doc.dial_slot(id, pid), page_of(doc.dial_slot(id, pid)))
  let more = doc.dial_knobs(id, pid, cur_page(id)).len - 1
  build_html(tbody(class = "kindrow")):
   tr:
    td: text_in(p.name_of(""), "Name", proc (v: string) =
      upd_part(id, pid, proc (x: JsonNode) = x["name"] = %v))
    td(class = "n"): num_in(p{"cc"}.get_int, "CC", proc (v: int) =
      upd_part(id, pid, proc (x: JsonNode) = x["cc"] = %v))
    if enc:
      td(class = "n"): num_in(p{"push_cc"}.get_int(-1), "Pressed CC", proc (v: int) =
        upd_part(id, pid, proc (x: JsonNode) = x["push_cc"] = %v))
    td:
      if same.kind != "": go_link("dial", id & "/" & pid, "Mirrors " & in_sentence(slot_name(same)))
      elif kg == "": go_link("dial", id & "/" & pid, "Pick…")
      else: go_link("dial", id & "/" & pid, doc.ref_text(kg, kp) & (if more > 0: " +" & $more else: ""))
    td: remove_button((if enc: "encoder" elif doc.gear(id).part_kind(pid) == FADERS: "fader" else: "knob"), proc () = edit(proc (d: JsonNode) = d.delete_part(id, pid)))

proc controller_block(id: string): VNode =
  ## A controller's own settings (CONTROLLERS.md): whose messages it takes,
  ## how its knobs send a turn, its knobs and faders.
  let g = doc.gear(id)
  build_html(tdiv):
    label(class = "field"):
      text "Controller"
      choice(g.dialect, @[("akai", "Akai (MPK, APC): pads' colors as notes"),
                          ("minilab3", "Arturia MiniLab 3, in its DAW mode")], "Controller", proc (v: string) =
        upd_gear(id, proc (g: JsonNode) =
          if v == "akai": g.drop "controller" else: g["controller"] = %v))
    if g.dialect == "minilab3":
      hint("Put the MiniLab in DAW mode with Shift + pad 3. Its screen and pad colors need SysEx over USB, which " &
           "Cubasis may not pass. The knobs and pads work without it.")
    if g.dials.len > 0:
      label(class = "field"):
        text "Encoding"
        choice(g.encoding, @[("absolute", "Absolute (0–127)"), ("relative", "Relative (64 = no change)"),
                             ("twos_complement", "Relative (two's complement)")], "Encoding", proc (v: string) =
          upd_gear(id, proc (g: JsonNode) =
            if v == "absolute": g.drop "encoding" else: g["encoding"] = %v))
        info("How the controller's knobs send their values. Match the setting on the controller itself.\n\n" &
             "**Absolute:** The knob sends its position, and stops at its ends.\n\n" &
             "**Relative:** The knob sends how far it turned, and turns endlessly. Controllers do this in one of " &
             "two ways, so pick the one the controller uses.")
    for (kind, title) in [(DIALS, "Knobs"), (FADERS, "Faders"), (ENCODERS, "Encoders")]:
      if g.parts(kind).len > 0:
        h4: text title
        table(class = "t"):
          tr:
            th: text(case kind
                     of DIALS: "Knob"
                     of FADERS: "Fader"
                     else: "Encoder")
            th: text "CC"
            if kind == ENCODERS: th(title = "The CC its press sends (127 pressed, 0 let go)"): text "Pressed"
            th(title = "The gear knobs it turns, or the pedal control it mirrors"): text "Turns"
            th()
          for p in g.parts(kind): dial_row(id, p)

# --- the Pedal: its own values, and the rig's memories (its parts that are only remembered) ------

proc mem_toggle_row(id, pid: string): VNode =
  let t = doc.gear(id).toggle_part(pid)
  build_html(tbody):
   tr:
    td: text_in(t.name_of(""), "Name", proc (v: string) =
      upd_part(id, pid, proc (t: JsonNode) = (if v == "": t.drop "name" else: t["name"] = %v)), "in", doc.gear(id).name_of(id))
    td: choice(if t{"start"}.get_bool(false): "yes" else: "no", @[("no", "Off"), ("yes", "On")], "Initial",
      proc (v: string) = upd_part(id, pid, proc (t: JsonNode) =
        if v == "yes": t["start"] = %true else: t.drop "start"))
    td(class = "c"): more_button(id, pid, t{"do_on"} != nil or t{"do_off"} != nil)
    td: remove_button("on/off", proc () = edit(proc (d: JsonNode) = d.delete_part(id, pid)))
   if t{"do_on"} != nil or t{"do_off"} != nil or (id & "/" & pid) in open_rows:
    tr(class = "more"):
      td(colspan = "4"): toggle_steps(id, pid)

proc mem_option(id, lid: string, k: int): VNode =
  let l = doc.gear(id).list_part(lid)
  let o = l.options[k]
  let root = "do:" & id & "/" & lid & "/" & o{"id"}.get_str
  build_html(tdiv(class = "mval")):
    text_in(o.name_of(""), "Option " & $(k + 1), proc (x: string) =
      if x != "": upd_part(id, lid, proc (l: JsonNode) = l["options"][k]["name"] = %x), "in")
    if not has_part_steps(root):
      button(class = "btn small link", title = "Steps that run when something chooses it"):
        text "+ When chosen"
        proc onclick(ev: Event, n: VNode) = edit(proc (d: JsonNode) = d.doc_steps(root).add new_step(first_step_kind(root)))
    if l.options.len > 1:
      button(class = "x", title = "Remove this option"):
        text "✕"
        proc onclick(ev: Event, n: VNode) = remove_option_clicked(id, lid, k)

proc mem_option_steps(id, lid: string): VNode =
  ## A memory's options' When chosen steps, those that have some.
  let l = doc.gear(id).list_part(lid)
  build_html(tdiv):
    for o in l.options:
      let root = "do:" & id & "/" & lid & "/" & o{"id"}.get_str
      if has_part_steps(root): part_steps_block(root, "When " & o.name_of(o{"id"}.get_str) & " is chosen")

proc mem_list_block(id, lid: string): VNode =
  let g = doc.gear(id)
  let l = g.list_part(lid)
  build_html(tdiv(class = "part")):
    part_head(id, lid, "List", true)
    tdiv(class = "mvals"):
      for k in 0 ..< l.options.len: mem_option(id, lid, k)
    tdiv: button_to("+ Option", proc () = upd_part(id, lid, proc (l: JsonNode) = l.add_option), "btn small")
    mem_option_steps(id, lid)
    label(class = "field"):
      text "Initial option"
      choice(part_start(g, l).get_str, option_pairs(l), "Initial option", proc (v: string) =
        upd_part(id, lid, proc (l: JsonNode) =
          if l.options.len > 0 and v == l.options[0]{"id"}.get_str: l.drop "start" else: l["start"] = %v))

proc mem_number_row(id, kid: string): VNode =
  let g = doc.gear(id)
  let k = g.knob(kid)
  build_html(tr):
    td: text_in(k.name_of(""), "Name", proc (v: string) =
      upd_part(id, kid, proc (k: JsonNode) = (if v == "": k.drop "name" else: k["name"] = %v)), "in", g.name_of(id))
    td(class = "s"): int_box(%k.knob_lo, "From", "0", MEMORY_LO, MEMORY_HI, proc (v: JsonNode) =
      upd_part(id, kid, proc (k: JsonNode) =
        let lo = if v == nil: 0 else: v.get_int
        doc.gear(id).set_knob_range(k, lo, max(lo, k.knob_hi))))
    td(class = "s"): int_box(%k.knob_hi, "To", "127", MEMORY_LO, MEMORY_HI, proc (v: JsonNode) =
      upd_part(id, kid, proc (k: JsonNode) =
        let hi = if v == nil: 127 else: v.get_int
        doc.gear(id).set_knob_range(k, min(hi, k.knob_lo), hi)))
    td(class = "s"): int_box(part_start(g, k), "Starts at", $k.knob_lo, k.knob_lo, k.knob_hi, proc (v: JsonNode) =
      upd_part(id, kid, proc (k: JsonNode) =
        if v == nil or v.get_int == k.knob_lo: k.drop "start" else: k["start"] = v))
    td: remove_button("number", proc () = edit(proc (d: JsonNode) = d.delete_part(id, kid)))

proc rig_uses_hint(id: string): VNode =
  let uses = doc.doc_uses("gear", id)
  if uses.len == 0: return build_html(span())
  hint("The rig's own steps also use it: " & uses.map_it(
    if it == "start": "when the pedal starts" elif it == "touched": "when anything is touched"
    elif it == "power_changed": "when the power changes"
    elif it.starts_with("timer:"): "timer " & doc.timer(it[6 .. ^1]).name_of("?")
    else: "when it hears MIDI").join(", ") & ". See Rig steps.")

proc builtin_row(name, words: string, read_only: bool): VNode =
  build_html(tr):
    td: text name
    td: text words
    td: text(if read_only: "Only read" else: "")

proc states_row(c: JsonNode): VNode =
  ## A control's states, on Cap'n's panel: its name, its states, open.
  let s = c.slot_of
  let pg = c{"page"}.get_str("")
  build_html(tr):
    td: text states_list_name(doc, c)
    td:
      let f = doc.state_from(c)
      if f.kind in ["toggle", "list", "control"]: text "follows " & source_words(f, s)
      else: text c["states"].get_elems.map_it(it.name_of(it{"id"}.get_str)).join(", ")
    td:
      a(class = "go"):
        text "open"
        proc onclick(ev: Event, v: VNode) =
          if pg != "": page = pg
          let (t, id) = drawn_slot(s)                # (a pad's, a jack's, the encoder's: each its own)
          select(t, id, push_history = true)

proc pedal_now(): VNode =
  ## What the pedal holds now: its page, switches' states, memories (in Play).
  let g = chip_gear(PEDAL_ID)
  let id = PEDAL_ID
  build_html(tdiv(class = "chip memory open live")):
    span(class = "ct"): bold: text "Now"
    span(class = "all"):
      for t in g.toggles:
        let on = g_on.get_or_default(memory_name(id, t.part_id))
        span(class = "tg"):
          led_icon(on, t.name_of("?"))
          text t.name_of("?") & (if on: ": on" else: ": off")
      for l in g.lists:
        span(class = "lcd"):
          em: text l.name_of("?")
          text l.option(g_opt.get_or_default(memory_name(id, l.part_id))).name_of("—")
      for kn in g.knobs: knob_shown(g, id, kn, true)

proc pedal_parts(): VNode =
  ## The Pedal's parts: its own values (built in, the page only with two
  ## pages or more), its switches' states, and the memories the rig keeps
  ## on it; no channel, nothing to send.
  let id = PEDAL_ID
  let g = doc.gear(id)
  let own = proc (kind: string): seq[JsonNode] = g.use_parts(kind, PU_OWN).filter_it(not it.is_states)
  build_html(tdiv):
    h4: text "Built in"
    table(class = "t"):
      tr:
        th: text "Part"
        th: text "What it is"
        th()
      if doc.paged:
        builtin_row("Page", "The page the pedal is on", false)
      if PEDAL_BRIGHTNESS notin lacking:
        builtin_row("Brightness", "The LEDs' and screen's brightness, 0–100%, until a restart", false)
      if PEDAL_TUNER notin lacking:
        builtin_row("Tuner", "On while the tuner is showing. Its steps are under Screen.", false)
      builtin_row("Tempo", "The current tempo, " & $TEMPO_LO & "–" & $TEMPO_HI & " BPM. It starts at the rig's " &
                  "tempo (Settings), then follows Tap tempo or an incoming MIDI clock.", false)
      if PEDAL_BATTERY notin lacking:
        builtin_row("Battery", "The battery's charge, 0–100%. It reads 100 with no battery.", true)
        builtin_row("On power", "Yes when plugged into USB power, no when running on the battery", true)
        builtin_row("Has a battery", "Yes when the pedal has a battery", true)
    if not doc.paged: hint("With two or more pages, the Pedal also has a Page.")
    if PEDAL_BATTERY in lacking:
      hint((if drawn.present: "The " & drawn.short_name & " has no battery" else: "This device's battery can't be read") &
           ", so the battery options aren't shown.")
    if PEDAL_TUNER in lacking:
      hint("The " & drawn.short_name & " has no screen, so there's no tuner.")
    let stated = doc.states_with
    if stated.len > 0:
      h4: text "Controls with states"
      table(class = "t"):
        tr:
          th: text "List"
          th: text "States"
          th()
        for c in stated: states_row(c)
      hint("These are the states each switch steps through. Edit them on the switch itself.")
    h4:
      text "Variables"
      info("Values the rig keeps for its steps, LEDs and groups to use. They send no MIDI. One step sets a " &
           "variable, and another reads it.")
    if quiet(): hint("Their current values are shown at the top.")
    if own(TOGGLES).len > 0:
      h4: text "On/off"
      table(class = "t"):
        tr:
          th: text "Name"
          th: text "Initial"
          th()
          th()
        for t in own(TOGGLES): mem_toggle_row(id, t.part_id)
    if own(LISTS).len > 0:
      h4: text "Lists"
      for l in own(LISTS): mem_list_block(id, l.part_id)
    if own(KNOBS).len > 0:
      h4: text "Numbers"
      table(class = "t"):
        tr:
          th: text "Name"
          th: text "Min"
          th: text "Max"
          th: text "Initial"
          th()
        for k in own(KNOBS): mem_number_row(id, k.part_id)
    tdiv(class = "adds"):
      button_to("+ On/off", proc () = edit(proc (d: JsonNode) = discard d.add_capability(id, W_ONOFF)))
      button_to("+ List", proc () = edit(proc (d: JsonNode) = discard d.add_capability(id, W_OPTIONS)))
      button_to("+ Number", proc () = edit(proc (d: JsonNode) = discard d.add_capability(id, W_KNOB)))
    h4: text "Used by"
    used_list("gear", id)
    rig_uses_hint(id)

proc rig_panel(): VNode

proc gear_panel(id: string): VNode =
  if id == PEDAL_ID: return rig_panel()
  let g = doc.gear(id)
  proc upd(f: proc (g: JsonNode)) = upd_gear(id, f)
  proc sec_head(title: string, all_kind = ""): VNode =
    ## A kind's heading; with several in rows, Open all.
    build_html(h4(class = "sech")):
      text title
      if all_kind != "":
        let key = id & "/" & all_kind
        button(class = "btn small link"):
          text(if key in open_all: "Close all" else: "Open all")
          proc onclick(ev: Event, v: VNode) = open_all.flip(key)
  var channels: seq[(string, string)]
  for n in 1 .. 16: channels.add ($n, $n)
  let ts = g.toggles
  let ls = g.lists.filter_it(not it.is_builtin)   # (a controller's page: its Pages, below)
  build_html(tdiv(class = "form")):
    tdiv(class = "kind"): text "Gear"
    text_in(g.name_of(id), "Name", proc (v: string) =
      if v != "": upd(proc (g: JsonNode) = g["name"] = %v), "in name")
    if not g.does_nothing or g{"device"} != nil: from_list_box(id)
    if g.does_nothing:
      h4: text "What is it?"
      hint("This is just a starting point. You can change everything later.")
      tdiv(class = "tpls"):
        button(class = "find"):
          bold: text "Find it in the gear list…"
          small: text $known_devices.len & " devices whose MIDI is mapped"
          proc onclick(ev: Event, v: VNode) = adding = Adding(fill: id, focus: true)
        for k in 0 ..< TEMPLATES.len:
          if TEMPLATES[k][0] != "known": template_button(id, k)
    label(class = "field"):
      text "MIDI channel"
      choice($g{"channel"}.get_int(1), channels, "MIDI channel", proc (v: string) =
        edit(proc (d: JsonNode) =
          d.gear(id)["channel"] = %parse_int(v)
          d.prune))
    block:
      if not g.does_nothing:
        label(class = "field"):
          input(`type` = "checkbox", checked = g{"follows"}.get_bool(false)):
            proc onchange(ev: Event, v: VNode) =
              let on = ev.checked_of
              upd(proc (g: JsonNode) =
                if on: g["follows"] = %true
                elif g{"follows"} != nil: g.drop "follows")
          text "MIDI feedback"
          info("The gear reports its changes, such as a preset change or a press on its own switches, and the " &
               "pedal's LEDs follow them. This needs the gear's MIDI out connected to the pedal.")
      if ts.len > 0:                       # (one or several: a row each, a lone one open)
        sec_head("Toggles", (if ts.len > 1: TOGGLES else: ""))
        toggle_rows(id)
      if ls.len > 0:
        sec_head("Lists", (if ls.len > 1: LISTS else: ""))
        list_rows(id)
      if g.knobs.len > 0:
        sec_head("Knobs")
        table(class = "t"):
          tr:
            th: text "Knob"
            th: text "CC"
            th(title = "The least it sends"): text "Min"
            th(title = "The most it sends"): text "Max"
            th(title = "Its value at power-on; blank: not known"): text "Initial"
            th()
          for k in g.knobs: knob_row(id, k.part_id)
      if g.actions.len > 0:
        sec_head("Actions")
        table(class = "t"):
          tr:
            th: text "Action"
            th: text "Sends"
            th: text "#"
            th: text "Value"
            th(title = "Momentary: sends again when let go (CC 0, or Note Off); else only when pressed"): text "Momentary"
            th()
          for n in 0 ..< g.actions.len: action_row(id, n)
      if g.pads.len > 0:
        sec_head("Pads")
        hint("Click a pad under the pedal to give it steps and an LED, like a footswitch.")
        if doc.plays_pads(id):
          tdiv(class = "field"):
            text "Refresh LEDs every"
            num_in(g{"refresh"}.get_int(PAD_REFRESH_DEFAULT), "Refresh LEDs every (seconds)", proc (v: int) =
              upd_gear(id, proc (g: JsonNode) =
                if v == PAD_REFRESH_DEFAULT: g.drop "refresh" else: g["refresh"] = %v), 0, MAX_PAD_REFRESH)
            text " s"
            info("How often the pedal resends the pad colors while the controller isn't answering, so the colors " &
                 "come back after it's unplugged or restarted. Set it to 0 to turn this off.")
        tdiv(class = "field"):
          text "Pads' channel"
          num_in(g.pad_channel, "Pads' channel", proc (v: int) =
            upd_gear(id, proc (g: JsonNode) =
              if v == g{"channel"}.get_int(1): g.drop "pad_channel" else: g["pad_channel"] = %v), 1, 16)
        hint("Uses the gear's channel (" & $g{"channel"}.get_int(1) & ") unless you set one. A MiniLab 3's pads use channel 10.")
        table(class = "t"):
          tr:
            th: text "Pad"
            th(title = "Note On when pressed, Note Off on release"): text "Note"
            th(title = "The color the computer last gave it"): text "Now"
            th()
            th()
          for p in g.pads: pad_row(id, p)
      if g.is_controller:
        controller_block(id)
      h4: text "Add"
      tdiv(class = "adds"):
        button_to("+ Toggle", proc () =
          edit(proc (d: JsonNode) = discard d.add_capability(id, W_ONOFF)))
        button_to("+ List", proc () =
          edit(proc (d: JsonNode) = discard d.add_capability(id, W_OPTIONS)))
        button_to("+ Knob", proc () = edit(proc (d: JsonNode) = discard d.add_capability(id, W_KNOB)))
        button_to("+ Action", proc () = edit(proc (d: JsonNode) = discard d.add_capability(id, W_ACTION)))
        button_to("+ Pad", proc () = edit(proc (d: JsonNode) = discard d.add_capability(id, W_PAD)))
        button_to("+ Controller knob", proc () = edit(proc (d: JsonNode) = discard d.add_capability(id, W_DIAL)),
                  title = "A controller's knob that turns gear knobs")
        button_to("+ Fader", proc () = edit(proc (d: JsonNode) = discard d.add_capability(id, W_FADER)),
                  title = "A controller's fader that turns gear knobs")
      if not g.does_nothing:
        h4:
          text "MIDI Teach"
          info("For gear with MIDI Learn. Start MIDI Learn for a control on the gear, then send the message from " &
               "here. The gear assigns that message to the control.")
        button_to("MIDI Teach…", proc () =
          learn_gear = id
          learn_step = -1
          learn_sent = @[]
          redraw())
    h4: text "Used by"
    used_list("gear", id)
    if doc.own_gear_ids.len > 1:
      h4: text "Order"
      order_buttons(doc.own_gear_ids.find(id), doc.own_gear_ids.len, proc (to: int) =
        edit(proc (d: JsonNode) = d.move_gear(id, to)))
      hint("Its position in the list on the left. You can also drag it there.")
    tdiv(class = "danger-zone"):
      button_to("Delete " & g.name_of(id), proc () =
        let name = g.name_of(id)
        deleted("Deleted " & name & ".", proc (d: JsonNode) = d.delete_gear(id)), "btn danger")
