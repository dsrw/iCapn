## A control's panel, its parts: lights, knob editing, modes, what it does when, its states,
## mirroring. (Part of main.nim, which includes it.)

# --- a light depending on an option -----------------------------------------------------

proc by_row(s: Slot, tag: string, o: JsonNode, e: JsonNode): VNode =
  ## One option's light: dark, a color, or lit while a condition holds.
  let oid = o{"id"}.get_str
  let name = o.name_of(oid)
  let kind = if e == nil or (e.kind == JString and e.get_str == "off"): "dark"
             elif e.kind == JObject and e{"when"} != nil: "cond"
             elif e.is_read("pad"): "pad"
             else: "color"
  var kinds = @[("dark", "Dark"), ("color", "A color"), ("cond", "While…")]
  if kind == "pad" or doc.any_computer_pads: kinds.add ("pad", "A pad's color")
  build_html(tdiv(class = "branch")):
    tdiv(class = "bname"): text name
    tdiv(class = "lit-when"):
      choice(kind, kinds, "Its LED on " & name,
        proc (v: string) =
          picking = nil
          edit_ctl(s, proc (d, c: JsonNode) = d.set_by_entry(c, oid, v)))
      if kind == "cond":
        cond_editor("light:" & tag & ":" & oid, e{"when"}, "Its LED on " & name,
          proc (f: proc (d, x: JsonNode): JsonNode) =
            edit_ctl(s, proc (d, c: JsonNode) =
              let x = c["light"]["colors"][oid]
              x["when"] = f(d, x{"when"})))
      if kind == "pad":
        part_picker("light-by-pad:" & tag & ":" & oid, "Its LED on " & name, W_PAD, e["pad"].get_str,
          e["part"].get_str,
          proc (id: string) = edit_ctl(s, proc (d, c: JsonNode) =
            c["light"]["colors"][oid] = %*{"pad": id, "part": d.gear(id).first_part(PADS)}),
          proc (v: string) = edit_ctl(s, proc (d, c: JsonNode) = c["light"]["colors"][oid]["part"] = %v),
          no_memory = true)
    if kind notin ["dark", "pad"]:
      look_editor(look_of(e), "Its LED on " & name, proc (k: Look) =
        edit_ctl(s, proc (d, c: JsonNode) = d.set_by_look(c, oid, k)), with_off = kind == "cond")

proc light_if_editor(s: Slot, tag: string, c: JsonNode): VNode =
  ## If… (a condition, its color), each Else if (its condition, its color), Otherwise (off).
  let l = c["light"]
  let k = look_of(l)
  build_html(tdiv(class = "iflight")):
    tdiv(class = "branch"):
      tdiv(class = "bname"): text "If"
      tdiv(class = "lit-when"):
        cond_editor("light:" & tag, l["when"], "Its LED", proc (f: proc (d, x: JsonNode): JsonNode) =
          edit_ctl(s, proc (d, c: JsonNode) = c["light"]["when"] = f(d, c["light"]{"when"})))
      look_editor(k, "Its LED", proc (k: Look) =
        edit_ctl(s, proc (d, c: JsonNode) = c["light"].put_look(k)), with_off = false)
    for n, e in c.light_elifs:
      tdiv(class = "branch"):
        tdiv(class = "bname"): text "Else if"
        tdiv(class = "lit-when"):
          cond_editor("light:" & tag & ":elif" & $n, e{"when"}, "Its LED, Else if " & $(n + 1),
            proc (f: proc (d, x: JsonNode): JsonNode) =
              edit_ctl(s, proc (d, c: JsonNode) =
                let x = c["light"]["elif"][n]
                x["when"] = f(d, x{"when"})))
          button(class = "x", title = "Remove this Else if"):
            text "✕"
            proc onclick(ev: Event, v: VNode) =
              picking = nil
              edit_ctl(s, proc (d, c: JsonNode) = c.remove_light_elif(n))
        look_editor(look_of(e), "Its LED, Else if " & $(n + 1), proc (k: Look) =
          edit_ctl(s, proc (d, c: JsonNode) = c.set_elif_look(n, k)), with_off = false)
    tdiv: button_to("+ Else if", proc () = edit_ctl(s, proc (d, c: JsonNode) = d.add_light_elif(c)), "btn small")
    look_editor(k, "Its LED", proc (k: Look) =
      edit_ctl(s, proc (d, c: JsonNode) = c["light"].put_look(k)), lit = false, off_label = "Otherwise")

proc by_light_editor(s: Slot, tag: string, c: JsonNode): VNode =
  ## Which list the light depends on (gear's, or the Pedal's), and each of its options' light.
  let l = c["light"]
  let (gid, pid) = c.light_by
  let key = "light-by:" & tag
  build_html(tdiv(class = "bylight")):
    tdiv(class = "lit-when"):
      text "On"
      part_picker(key, "Its LED", W_OPTIONS, gid, pid,
        proc (id: string) = edit_ctl(s, proc (d, c: JsonNode) = d.set_light_by(c, id)),
        proc (v: string) = edit_ctl(s, proc (d, c: JsonNode) = d.set_light_by(c, gid, v)))
    for o in doc.gear(gid).list_part(pid).options: by_row(s, tag, o, l{"colors"}{o{"id"}.get_str})

proc rgb_hex(rgb: int): string = "#" & rgb_color(rgb).to_hex

proc flip(s: var seq[string], key: string) =
  let k = s.find(key)
  if k >= 0: s.delete k else: s.add key

proc edit_knob_row(s: Slot, gid, kid, words: string, on, full: bool, named: bool,
                   own, auto: string, color, rgb: int): VNode =
  ## A knob holding the switch can edit: ticked, it does; its color then (its own palette
  ## `color`, else its place's; `rgb` as shown), and while each knob gets a switch, the
  ## name its switch shows (`own`; empty: `auto`, the box's placeholder).
  let key = "kcol:" & $s.index & "/" & gid & "/" & kid
  proc set_entry(f: proc (x: JsonNode)) =
    edit_ctl(s, proc (d, c: JsonNode) =
      var xs = d.edit_knobs(c).copy
      for x in xs:
        if x{"gear"}.get_str == gid and x{"part"}.get_str == kid: f(x)
      c["edit_knobs"] = xs)
  build_html(tdiv):
    tdiv(class = "krow"):
      label(class = "field"):
        input(`type` = "checkbox", checked = on, disabled = not on and full):
          proc onchange(ev: Event, v: VNode) =
            let want_it = ev.checked_of
            edit_ctl(s, proc (d, c: JsonNode) =
              var xs = new_j_array()
              for e in d.edit_knobs(c):
                if not (e{"gear"}.get_str == gid and e{"part"}.get_str == kid): xs.add e
              if want_it: xs.add %*{"gear": gid, "part": kid}
              c["edit_knobs"] = xs)
      if on:
        let dot = build_html(button(class = "pswatch", title = "Its color while editing",
                                    `aria-label` = words & ": its color")):
          proc onclick(ev: Event, v: VNode) = open_rows.flip(key)
        discard dot.styled("background:" & rgb_hex(rgb))
        dot
      span(class = "grow"): text words
      if on and named:
        text_in(own, words & ": its switch's name", proc (v: string) =
          set_entry(proc (x: JsonNode) =
            if v == "": x.drop "label" else: x["label"] = %v.to_upper_ascii),
          "in short", auto, label_chars())
    if on and key in open_rows:
      tdiv(class = "kcolor"):
        swatches(color, FULL_LEVEL, "Color ", proc (n: int) =
          set_entry(proc (x: JsonNode) = x["color"] = %n))
        button(class = "btn small" & (if color <= 0: " on" else: "")):
          text "Automatic"
          proc onclick(ev: Event, v: VNode) = set_entry(proc (x: JsonNode) = x.drop "color")

proc knob_cell(sw, k: int, name, full: string, rgb: int): VNode =
  ## A knob's switch in the layout, in its knob's color as the pedal shows it.
  let hex = "#" & rgb_color(rgb).to_hex
  let ink = if ((rgb shr 16) and 0xFF) * 3 + ((rgb shr 8) and 0xFF) * 6 + (rgb and 0xFF) < 1300: "#fff" else: "#000"
  result = build_html(span(class = "klsw knob", title = "Footswitch " & $(sw + 1) & ": " & full)):
    text knob_label(name, label_chars())
  discard result.styled("background:" & hex & ";border-color:" & hex & ";color:" & ink)

proc doc_knob_layout(s: Slot, c: JsonNode): KnobLayout =
  ## Where the arrows and knob switches are while this switch edits its knobs: the rig's
  ## places, else the board's.
  let (arrows, places) = doc.edit_places(c)
  knob_layout_for(s.index, doc.edit_knobs(c).len, arrows, places)

proc swap_knob_places(s: Slot, a, b: int) =
  ## Swaps what switches `a` and `b` (0-based) do while `s` edits its knobs; the rig then
  ## places all of them (the arrows and every knob's switch).
  edit_ctl(s, proc (d, c: JsonNode) =
    let (arrows, places) = d.edit_places(c)
    let lay = knob_layout_for(s.index, d.edit_knobs(c).len, arrows, places)
    if lay.down < 0: return
    proc moved(x: int): int = (if x == a: b elif x == b: a else: x)
    c["edit_arrows"] = %*[moved(lay.down) + 1, moved(lay.up) + 1]
    var xs = d.edit_knobs(c).copy
    for k, e in xs.get_elems:
      if k < lay.knobs.len: e["switch"] = %(moved(lay.knobs[k]) + 1) else: e.drop "switch"
    c["edit_knobs"] = xs)

proc knob_layout_view(s: Slot, c: JsonNode): VNode =
  ## The pedal's switches while this one edits its knobs: the arrows, a
  ## switch per knob (with the name it shows), and itself. Any but itself
  ## moves: pressed and let go on another, or clicked and then another, the two swap.
  let names = doc.edit_knob_shorts(c)
  let full = doc.edit_knob_names(c)
  let rgbs = doc.edit_knob_rgbs(c)
  let lay = doc_knob_layout(s, c)
  let held = s.index - 1
  let idx = s.index
  kl_swap = proc (a, b: int) = swap_knob_places(s, a, b)
  proc movable(n: VNode, sw: int): VNode =
    n.set_attr("data-kl", $sw)
    n.set_attr("data-drag", "kl")
    n.set_attr("data-id", $sw)
    if kl_pick == (idx, sw): n.class = cstring($n.class & " picked")
    n
  let custom = c{"edit_arrows"} != nil or doc.edit_knobs(c).get_elems.any_it(it{"switch"} != nil)
  build_html(tdiv):
    tdiv(class = "kl" & (if lay.down >= 0: " moves" else: "")):
      for row in board_rows():
        tdiv(class = "klrow"):
          for sw in row:
            let (r, k) = lay.role(held, sw)
            case r
            of KR_HELD:
              span(class = "klsw held", title = "Footswitch " & $(sw + 1) & ": tap to finish"):
                text(if label_text(c) != "": label_text(c) else: $(sw + 1))
            of KR_DOWN:
              movable(build_html(span(class = "klsw arrow", title = "Footswitch " & $(sw + 1) & ": turns it down")) do:
                verbatim(TURN_DOWN_ICON), sw)
            of KR_UP:
              movable(build_html(span(class = "klsw arrow", title = "Footswitch " & $(sw + 1) & ": turns it up")) do:
                verbatim(TURN_UP_ICON), sw)
            of KR_KNOB:
              movable(knob_cell(sw, k, names[k], full[k], rgbs[k]), sw)
            else:
              movable(build_html(span(class = "klsw", title = "Footswitch " & $(sw + 1))), sw)
    if lay.down < 0:
      hint("Hold this switch for " & secs_text(doc.hold_ms) & ", then turn the encoder to change a knob. Press the " &
           "encoder to move to the next knob.")
    else:
      hint("Hold this switch for " & secs_text(doc.hold_ms) & ". Then ↺ and ↻ turn the value" &
           (if lay.knobs.len > 0: ", and the named switches pick the knob" elif names.len > 1: ". Press the encoder to move to the next knob" else: "") &
           ". Tap this switch again to finish.")
      tdiv(class = "hint"):
        text "Drag one onto another, or click two, to swap them."
        if custom:
          text " "
          a:
            text "Back to the board's places"
            proc onclick(ev: Event, v: VNode) =
              kl_pick = (-1, -1)
              edit_ctl(s, proc (d, c: JsonNode) =
                c.drop "edit_arrows"
                if c{"edit_knobs"} != nil:
                  for e in c["edit_knobs"]: e.drop "switch")

proc edit_knobs_form(s: Slot, c: JsonNode): VNode =
  ## Which knobs holding the switch edits: up to `EDIT_KNOBS_MAX`, of the gear it acts on,
  ## each with its switch's name when each gets a switch.
  var options: seq[(string, string, string)]      # gear, knob, words
  var gear = 0
  for id in doc.edit_knobs_targets(c):             # (the Pedal's aren't edited from a switch)
    let g = doc.gear(id)
    inc gear
    for k in g.knobs:
      if not g.is_number(k): options.add (id, k.part_id, doc.ref_text(id, k.part_id))
  let now = doc.edit_knobs(c)
  let auto = doc.auto_knob_shorts(c)
  let rgbs = doc.edit_knob_rgbs(c)
  let named = now.len >= 2 and doc_knob_layout(s, c).knobs.len > 0
  proc at(g, k: string): int =
    for i, e in now.get_elems:
      if e{"gear"}.get_str == g and e{"part"}.get_str == k: return i
    -1
  build_html(tdiv):
    if options.len == 0:
      hint(if gear == 0: "A hold edits the knobs of the gear this switch's steps control. Its steps don't control any gear yet."
           elif gear == 1: "The gear this switch controls has no knobs."
           else: "None of the gear this switch controls has knobs.")
    else:
      tdiv(class = "knames"):
        for (g, k, words) in options:
          let i = at(g, k)
          edit_knob_row(s, g, k, words, i >= 0, now.len >= EDIT_KNOBS_MAX, named,
                        (if i >= 0: now[i]{"label"}.get_str else: ""),
                        (if i >= 0: knob_label(auto[i], label_chars()) else: ""),
                        (if i >= 0: now[i]{"color"}.get_int(0) else: 0),
                        (if i >= 0: rgbs[i] else: 0))
      if named:
        hint("The label each knob shows on its switch, up to " & $label_chars() & " characters. Leave it empty to " &
             "use the knob's name.")
      if now.len > 0: knob_layout_view(s, c)

proc mirror_key(me: Slot): string = "same:" & me.kind & ":" & $me.index & ":" & me.pad

proc picking_mirror(me: Slot): bool =
  ## What `me` mirrors being picked (Mirrors…, clicked): its mode the one shown on, the others off.
  picking != nil and picking.key == me.mirror_key

proc mode_button(s: Slot, mode, title, words: string, now: string): VNode =
  build_html(button(class = if mode == now and not picking_mirror(s): "on" else: "")):
    bold: text title
    small: text words
    proc onclick(ev: Event, v: VNode) =
      if mode == now:
        if picking_mirror(s): picking = nil        # (Mirrors… picked, then not: as it was)
        return
      let before = doc.control(s, page_of(s))
      let was = if before == nil: nil else: before.copy
      var lost = ""
      if now == "mirror": picking = nil
      edit_ctl(s, proc (d, c: JsonNode) =
        if now == "mirror": d.set_same(s, Slot(), page_of(s))   # (its own again, empty)
        case mode
        of "continuous":
          if c.has_states: d.from_states(c)
          c.drop "start"
          if c{"on"} != nil:
            c["on"].drop "press"
            c["on"].drop "release"
            if c["on"].len == 0: c.drop "on"
        of "toggle":
          if c{"on"}{"change"} != nil: c["on"].drop "change"
          c.drop "curve"                        # (a continuous pedal's)
          d.set_mode(c, "toggle")
          discard c.steps("press")
        else: discard
        if c{"light"} != nil or c.has_states: d.auto_light(c)
        lost = d.lost_words(was, c))
      if lost != "":
        say("What it did on " & lost & " doesn't fit " & title & ", so it went: Undo brings it back.", undo)

proc mode_of(c: JsonNode, continuous: bool): string =
  ## "continuous" (a jack moving knobs), "states", "momentary" (two states:
  ## pressed, let go), "toggle" (plain steps on each press).
  if continuous and c{"on"}{"press"} == nil and not c.has_states: "continuous"
  elif c.has_states: c.states_mode
  else: "toggle"

proc event_title(d, c: JsonNode, ev: string): string =
  case ev
  of "release": "On release"
  of "doubletap": "On double-tap"
  else: "On hold (" & secs_text(d.held_ms(c, parse_int(ev[5 .. ^1]))) & ")"

proc when_adds(c: JsonNode): seq[(string, string)] =
  ## (When held is Holding it's: Its own steps.)
  result = @[("", "+ Event…")]
  if c{"on"}{"release"}.get_elems.len <= c.release_skip: result.add ("release", "On release")
  if c{"on"}{"doubletap"} == nil: result.add ("doubletap", "On double-tap")

proc event_block(s: Slot, tag: string, c: JsonNode, ev: string): VNode

proc holding_block(s: Slot, tag: string, c: JsonNode, knobs: bool): VNode =
  ## Holding it (ADVANCED-EDITOR.md, "Holding a switch"): Nothing, Edits its
  ## knobs (`knobs`: a footswitch), Its own steps, Keeps it only while held.
  let h = c.holding
  var choices = @[("", "None")]
  if knobs: choices.add ("knobs", "Edit knobs")
  choices.add ("steps", "Run steps")
  choices.add ("while_held", "Momentary")
  let secs = secs_text(doc.hold_ms)
  build_html(tdiv):
    h4(class = "above"):
      text "Hold"
      info("What happens when you hold the switch for " & secs & " or longer. You can change the time in Settings.\n\n" &
           "**None:** A hold works like a normal press.\n\n" &
           (if knobs: "**Edit knobs:** While you hold the switch, the encoder adjusts the knobs of the gear it controls.\n\n" else: "") &
           "**Run steps:** A hold runs its own steps instead of the press steps.\n\n" &
           "**Momentary:** A tap switches it as usual. After a hold, it switches back when you let go.")
    tdiv(class = "field"):
      radio(h, choices, "Hold", proc (v: string) =
        var ok = true
        edit_ctl(s, proc (d, c: JsonNode) = ok = d.set_holding(c, v))
        if not ok:
          say(if v == "knobs": "None of the gear it acts on has knobs to edit."
              else: "Momentary needs something to go back to: a state (State: Internal or Follows), " &
                    "or a first step that toggles something."))
    case h
    of "knobs":
      hint("Hold the switch for " & secs & " to edit these knobs.")
      edit_knobs_form(s, c)
    of "steps":
      for ev in c.event_keys:
        if ev.starts_with("held:"): event_block(s, tag, c, ev)
      if c{"on"}{"hold"}.get_elems.len > 0:
        hint("A hold runs its hold steps, which came with the rig's file.")
      tdiv: button_to("+ Longer hold", proc () =
        edit_ctl(s, proc (d, c: JsonNode) = d.add_held(c)), "btn small")
    of "while_held":
      hint("A tap " & (if c.has_states: "moves it to the next state" else: "turns it on or off") &
           ". If you hold it for " & secs & ", it goes back when you let go.")
    else:
      hint("A hold works like a normal press.")
    if knobs and c{"edit_knobs"}.get_elems.len > 0 and c.hold_used != "":   # (from a file: both)
      hint("This switch also has knobs to edit, but a hold can't do both.")
      tdiv: button_to("Untick its knobs", proc () =
        edit_ctl(s, proc (d, c: JsonNode) = c.drop "edit_knobs"), "btn small")

proc event_block(s: Slot, tag: string, c: JsonNode, ev: string): VNode =
  ## One of a switch's other lists: When let go, double-tapped, held. (When let go with only Hold:
  ## Momentary's step, never shown: none.)
  let skip = if ev == "release": c.release_skip else: 0
  if skip > 0 and c{"on"}{"release"}.get_elems.len <= skip: return build_html(tdiv())
  build_html(tdiv(class = "eventbox")):
    tdiv(class = "evhead"):
      h4: text event_title(doc, c, ev)
      if ev.starts_with("held:"):
        let k = parse_int(ev[5 .. ^1])
        text_in(secs_text(doc.held_ms(c, k)), "Held for", proc (v: string) =
          let ms = parse_secs(v)
          if ms < 100 or ms > 60000: (say("A time in seconds, like 0.5 or 2."); redraw())
          else: edit_ctl(s, proc (d, c: JsonNode) =
            if ms == d.hold_ms: c["on"]["held"][k].drop "ms" else: c["on"]["held"][k]["ms"] = %ms), "in secs")
      button(class = "x", title = "Remove these steps"):
        text "✕"
        proc onclick(ev2: Event, n: VNode) =
          edit_ctl(s, proc (d, c: JsonNode) =
            if ev.starts_with("held:"):
              c["on"]["held"].elems.delete parse_int(ev[5 .. ^1])
              if c["on"]["held"].len == 0: c["on"].drop "held"
            elif skip > 0: c["on"][ev] = %*[c["on"][ev][0]]     # (Hold: Momentary's stays)
            else: c["on"].drop ev)
    if ev == "doubletap":
      hint("These run instead of the press steps. The press steps then wait " & secs_text(DOUBLETAP_MS) &
           " to see whether a second tap comes.")
    if ev.starts_with("held:") and c{"on"}{"held"}{parse_int(ev[5 .. ^1])}{"ms"} == nil:
      hint("This uses the rig's hold time, set in Settings.")
    steps_editor(StepList(s: s, evn: ev, skip: skip), tag)

proc part_steps_block(root, title: string): VNode =
  ## A part's own steps: what giving it this value does, wherever that's
  ## done from (a step, a group); not when it's only remembered.
  build_html(tdiv(class = "eventbox partsteps")):
    tdiv(class = "evhead"): h4: text title
    steps_editor(doc_steps_of(root), root)

proc part_steps_add(root, words: string): VNode =
  ## "+ When chosen": the part's first step.
  button_to(words, proc () = edit(proc (d: JsonNode) = d.doc_steps(root).add new_step(first_step_kind(root))), "btn small")

proc has_part_steps(root: string): bool = doc.read_doc_steps(root).get_elems.len > 0

proc state_row(s: Slot, k: int, momentary, colors: bool, follow = false): VNode =
  ## One state: its color (a switch's), name, and When chosen steps. `follow`: following
  ## something, its name that one's, its steps past its link.
  let c = doc.control(s, page_of(s))
  let x = c["states"][k]
  let sid = states_list_id(c)
  let root = "do:" & PEDAL_ID & "/" & sid & "/" & x{"id"}.get_str
  let key = "state:" & sid & "/" & $k
  proc upd(f: proc (x: JsonNode)) = edit_ctl(s, proc (d, c: JsonNode) = f(c["states"][k]))
  let (sc, sl) = doc.state_shade(x)
  build_html(tdiv(class = "eventbox state")):
    tdiv(class = "evhead statehead"):
      if colors:
        let dot = build_html(button(class = "pswatch" & (if sc == 0: " dark" else: ""), title = "Its color")):
          proc onclick(ev: Event, v: VNode) = open_rows.flip(key)
        discard dot.styled("background:" & (if sc == 0: "transparent" else: doc.shade_hex(sc, sl)))
        dot
      if follow:
        span(class = "statename"): text x.name_of(x{"id"}.get_str)
      else:
        text_in(x.name_of(""), "State name", proc (v: string) =
          upd(proc (x: JsonNode) = (if v == "": x.drop "name" else: x["name"] = %v)), "in")
      span(class = "hint"):
        text(if momentary: (if k == 0: "let go (it starts here)" else: "while held")
             elif not follow and doc.starts_at(c) == x{"id"}.get_str: "it starts here" else: "")
      if not momentary and not follow and c["states"].len > 1:
        button(class = "x", title = "Remove this state"):
          text "✕"
          proc onclick(ev: Event, v: VNode) =
            let oid = x{"id"}.get_str
            deleted("Took out " & x.name_of(oid) & "." & followers_words(PEDAL_ID, sid, oid),
                    proc (d: JsonNode) = d.remove_state(d.control(s, page_of(s)), k))
    if colors and key in open_rows:
      tdiv(class = "statecolor"):
        swatches(x{"color"}.get_int(0), FULL_LEVEL, "Color ", proc (n: int) =
          upd(proc (x: JsonNode) = x.set_state_look(n, x{"level"}.get_int(FULL_LEVEL), x{"dim"}.get_bool(false))))
        tdiv(class = "lit-when"):
          let how = if sc == 0: "off" elif x{"dim"}.get_bool(false): "dim" elif x{"level"} != nil: "level" else: "full"
          proc pick_how(v: string) =
            upd(proc (x: JsonNode) =
              let col = if x{"color"}.get_int(0) > 0: x["color"].get_int else: DEFAULT_LIT
              case v
              of "off": x.set_state_look(0, FULL_LEVEL, false)
              of "dim": x.set_state_look(col, FULL_LEVEL, true)
              else: x.set_state_look(col, FULL_LEVEL, false))
          tdiv(class = "seg", role = "group", `aria-label` = "How bright"):
            radio_button("Full", how == "full", "full", pick_how)
            radio_button("The rig's (" & $doc.rig_off_level & "%)", how == "dim", "dim", pick_how)
            num_choice(how == "level", (if how == "level": x{"level"}.get_int(FULL_LEVEL) else: 50), "Its brightness",
                       "Set…", proc (v: int) =
                         upd(proc (x: JsonNode) =
                           let col = if x{"color"}.get_int(0) > 0: x["color"].get_int else: DEFAULT_LIT
                           x.set_state_look(col, v, false)), 1, 100, unit = "%")
            radio_button("0%", how == "off", "off", pick_how)
    let skip = c.link_skip
    if doc.read_doc_steps(root).get_elems.len > skip:
      var at = doc_steps_of(root)
      at.skip = skip
      steps_editor(at, root)
    else: tdiv: part_steps_add(root, "+ Step")
    if (k > 0 or not momentary) and not follow:     # (following: a state naming a group would stop it)
      if x{"group"} != nil or (key & "/g") in open_rows:
        tdiv(class = "field"):
          text "Names the group"
          choice(x{"group"}.get_str, @[("", "None")] & doc.group_ids.map_it((it, doc.group(it).name_of(it))),
                 "Names the group", proc (v: string) =
            upd(proc (x: JsonNode) = (if v == "": x.drop "group" else: x["group"] = %v)))
          info("An Apply group or Clear group step can use “the group a list names”. That's the group named by " &
               "the switch's current state, so a single step follows the switch.")

proc states_options(s: Slot, c: JsonNode, momentary: bool, follow = false): VNode =
  ## A control that remembers its own state: with two, back to the first
  ## when let go (pressed, the second; the old Momentary); else where it starts.
  let names = c["states"].get_elems.map_it((it{"id"}.get_str, it.name_of(it{"id"}.get_str)))
  build_html(tdiv):
    if c["states"].len == 2 or momentary:
      label(class = "field"):
        input(`type` = "checkbox", checked = momentary):
          proc onchange(ev: Event, v: VNode) =
            let on = ev.checked_of
            edit_ctl(s, proc (d, c: JsonNode) = d.to_states(c, on))
        text "Momentary"
        info("The switch is " & c["states"][^1].name_of("in its second state") & " only while you hold it down, and " &
             "goes back to " & c["states"][0].name_of("its first state") & " when you let go.\n\n" &
             "For a switch that stays on after a tap but springs back after a hold, use Momentary under Hold instead.")
    if not momentary and not follow:              # (following: where what it follows starts)
      tdiv(class = "field"):
        text "Initial state"
        choice(doc.starts_at(c), names, "Initial state", proc (v: string) =
          edit_ctl(s, proc (d, c: JsonNode) = d.set_starts_at(c, v)))
        info("The state the switch starts in at power-on. Its steps don't run then.")

proc states_editor(s: Slot, momentary, colors: bool, follow = false): VNode =
  ## A control's states, each with its color, name and steps; + state (not `follow`ing something:
  ## its states are that one's).
  let c = doc.control(s, page_of(s))
  let f = doc.state_from(c)
  let followed = if not follow: ""
                 elif f.kind == "control" and doc.states_control(f.part) != nil: slot_name(doc.states_control(f.part).slot_of)
                 else: doc.ref_text(f.gear, f.part)
  build_html(tdiv(class = "states")):
    for k in 0 ..< c{"states"}.get_elems.len: state_row(s, k, momentary, colors, follow)
    tdiv(class = "adds"):
      if not momentary and not follow:
        button_to("+ State", proc () = edit_ctl(s, proc (d, c: JsonNode) = d.add_state(c)), "btn small")
      if doc.group_ids.len > 0 and not follow:
        button_to("+ Named groups", proc () =
          let sid = states_list_id(c)
          for k in 0 ..< c["states"].len: open_rows.add("state:" & sid & "/" & $k & "/g")
          redraw(), "btn small link")
    hint((if momentary: "It's in the second state while held down, and the first when let go. "
          elif follow: "Each press moves " & followed & " to its next state, and this switch follows it however it changes. "
          else: "Each press moves to the next state and runs that state's steps. ") &
         "Other steps can use this state as the Pedal variable " & states_list_name(doc, c) & "." &
         (if c["states"].get_elems.any_it(it{"group"} != nil):
            " Group steps can use “the group " & states_list_name(doc, c) & " names”."
          else: ""))

proc swap_choices(i: int, pg: string): seq[(string, string)] =
  ## The other switches, by number and label.
  result = @[("", "Pick a switch…")]
  for k in 1 .. drawn.switches:
    if k == i: continue
    let l = label_text(doc.control(sw_slot(k), pg))
    result.add ($k, "Footswitch " & $k & (if l != "": " · " & l else: ""))

proc moves_knob(gid, kid: string): JsonNode =
  %*{"op": "knob", "gear": gid, "part": kid, "value": {"input": "position"}}

proc knob_row(s: Slot, key, who: string, n: int): VNode =
  ## One of the knobs an expression pedal (or a controller's knob, fader or encoder:
  ## only gear's own knobs, with a CC) turns.
  let a = doc.control(s, page_of(s)){"on"}{"change"}[n]
  let gid = a{"gear"}.get_str
  let dial = s.turns_slot
  let use = if dial: PU_OWN else: PU_SET
  build_html(tdiv(class = "step")):
    part_picker(key & ":" & $n, who, W_KNOB, gid, a{"part"}.get_str,
      proc (id: string) = edit_ctl(s, proc (d, c: JsonNode) =
        c["on"]["change"].elems[n] = moves_knob(id, d.gear(id).first_use(KNOBS, use))),
      proc (v: string) = edit_ctl(s, proc (d, c: JsonNode) = c["on"]["change"].elems[n] = moves_knob(gid, v)),
      no_memory = dial, use = use)
    span(class = "grow")
    button(class = "x", title = "Remove this knob"):
      text "✕"
      proc onclick(ev: Event, v: VNode) =
        picking = nil
        if dial:
          let k = s.pad.find('/')
          edit(proc (d: JsonNode) = d.set_dial_knob(s.pad[0 ..< k], s.pad[k + 1 .. ^1], n, "", "", cur_page(s.pad[0 ..< k])))
          return
        edit_ctl(s, proc (d, c: JsonNode) =
          c["on"]["change"].elems.delete n
          if c["on"]["change"].len == 0:
            c["on"].drop "change"
            if c["on"].len == 0: c.drop "on")

proc turn_knobs(s: Slot, key, who: string): VNode =
  ## The knobs a control turns, "+ Add a knob": an expression pedal's, or a
  ## controller's knob's, fader's or encoder's (the first leads).
  let xs = doc.control(s, page_of(s)){"on"}{"change"}.get_elems
  let add = key & ":add"
  let dial = s.turns_slot
  let use = if dial: PU_OWN else: PU_SET
  build_html(tdiv):
    tdiv(class = "steps"):
      if xs.len == 0: hint("It doesn't turn anything yet.")
      for n in 0 ..< xs.len: knob_row(s, key, who, n)
    tdiv(class = "addstep"):
      button(class = "btn" & (if picking != nil and picking.key == add: " active" else: ""), `data-pk` = add):
        text "+ Add a knob"
        proc onclick(ev: Event, v: VNode) =
          start_pick(add, "Pick gear with a knob for " & who & " to turn, or + Gear for new gear.",
                     W_KNOB, @[], false, proc (t, id: string) =
              edit_ctl(s, proc (d, c: JsonNode) =
                c.drop "same_as"
                c.steps("change").add moves_knob(id, d.gear(id).first_use(KNOBS, use))), no_memory = dial, use = use)

proc exp_knobs(j: int): VNode = turn_knobs(exp_slot(j), "exp" & $j, "expression pedal " & $j)

proc range_fields(s: Slot, c: JsonNode, kn: JsonNode, lo_word, hi_word: string): VNode =
  ## A control's range: its knob's own, or one of its own inside it.
  let lo = if kn != nil: kn.knob_lo else: KNOB_LO
  let hi = if kn != nil: kn.knob_hi else: KNOB_HI
  let r = c{"range"}
  let own = r != nil
  build_html(tdiv):
    label(class = "field"):
      text "Range"
      radio(if own: "own" else: "knob", @[("knob", "The knob's (" & $lo & "–" & $hi & ")"), ("own", "Its own")],
             "Range", proc (v: string) =
        edit_ctl(s, proc (d, c: JsonNode) =
          if v == "own": c["range"] = %*[lo, hi] else: c.drop "range"))
    if own:
      tdiv(class = "field sub"):
        text lo_word
        num_in(r{0}.get_int(lo), lo_word, proc (v: int) =
          edit_ctl(s, proc (d, c: JsonNode) = c["range"] = %*[v, c{"range"}{1}.get_int(hi)]), lo, hi)
        text hi_word
        num_in(r{1}.get_int(hi), hi_word, proc (v: int) =
          edit_ctl(s, proc (d, c: JsonNode) = c["range"] = %*[c{"range"}{0}.get_int(lo), v]), lo, hi)

proc mirror_words(me: Slot): string =
  ## What `me` can mirror (CONTROLLERS.md, "Mirroring").
  case me.kind
  of "pad", "switch": "a footswitch, a pad, or an expression pedal set up as a switch"
  of "expression": "a footswitch, a pad, another jack, or a controller's knob, fader or encoder"
  of "encoder":
    if me.pad == "": "an expression pedal, or a controller's knob, fader or encoder"
    else: "the pedal's encoder, an expression pedal, or a controller's knob, fader or encoder"
  else: "an expression pedal, or a controller's knob, fader or encoder"

proc pick_mirror(me: Slot, what: string) =
  ## What `me` mirrors, picked on the pedal's drawing (one of its shape: `same_refusal`).
  start_pick(me.mirror_key,
             "Pick what " & what & " mirrors: " & mirror_words(me) & ".",
             W_NONE, @[], false, proc (tt, ii: string) =
      let to = slot_of_sel(Sel(t: tt, id: ii))
      edit(proc (d: JsonNode) = d.set_same(me, to, page_of(me), page_of(to))),   # (its own on each page: the one shown)
    ctl_ok = proc (tt, ii: string): string = doc.same_refusal(me, slot_of_sel(Sel(t: tt, id: ii))))

proc mirror_button(me: Slot, what: string, on: bool): VNode =
  ## The mode beside a control's others: it mirrors another ("Mirrors a pad or switch").
  build_html(button(class = if on or picking_mirror(me): "on" else: "")):
    bold: text "Mirror"
    small: text(case me.kind
      of "switch", "pad": "Pressing it presses another pad or switch, lit as that one is"
      of "expression": "Rocked or pressed, it moves another switch, pad, knob or expression pedal"
      of "encoder": (if me.pad == "": "Turning it moves a knob or expression pedal"
                     else: "Turning it moves an encoder, knob or expression pedal (or the pedal's encoder)")
      else: "Moving it moves a knob or expression pedal, from where it is")
    proc onclick(ev: Event, v: VNode) =
      if not on: pick_mirror(me, what)

proc mirror_block(me: Slot, what: string, head = true): VNode =
  ## A control that mirrors another: which (a link; not `head`: State says), and what that means.
  let t = doc.same_of(me, page_of(me))
  let name = slot_name(t)
  let pressed = doc.pressed_slot(t)
  # Its own on each page: that page's, or whichever's on the page shown (CONTROLLERS.md, "Mirroring").
  let o = t.owner_of
  let at = doc.same_page(me, page_of(me))
  var opts: seq[(string, string)]
  for pg in doc.pages(o): opts.add (pg{"id"}.get_str, "On " & pg.name_of(pg{"id"}.get_str))
  opts.add ("", "On whatever page " & (if o == PEDAL_ID: "the pedal" else: doc.gear(o).name_of(o)) & " is on")
  build_html(tdiv(class = "same")):
    if head:
      tdiv(class = "field"):
        text "Mirrors "
        let (tt, ii) = drawn_slot(t)
        go_link(tt, ii, name)
        button_to("Pick another…", proc () = pick_mirror(me, what), "btn small")
    if doc.own_on_pages(t) and t.kind != "expression":
      tdiv(class = "field"):
        text "Which page's"
        choice(at, opts, "Which page's", proc (v: string) =
          edit(proc (d: JsonNode) = d.set_same_page(me, page_of(me), v)))
    hint(if t.kind == "encoder" and t.pad == "":
           "Turning, pressing and holding it work like " & name & ", in the pedal's menus too."
         elif pressed:
           (case me.kind
            of "expression": "Toe down presses " & name & ", and heel back lets go."
            of "pad": "Pressing it presses " & name & ", in the menus too, and its LED matches."
            of "switch": "Pressing it presses " & name & ", and its LED matches. In the menus, it keeps its own job."
            else: "Pressing it presses " & name & ".")
         else:
           (case me.kind
            of "fader": "It moves " & name & " once it reaches " & name & "'s position."
            of "expression": "Moving it from heel to toe sets " & name & "."
            else: "Each turn moves " & name & " by the same amount.") &
           " Whichever was moved last wins.")

proc followers_block(s: Slot): VNode =
  ## The controls that mirror this one, and those whose states follow its states (State).
  let fs = doc.followers(s)
  let me = doc.control(s, page_of(s))
  var by: seq[JsonNode]
  if me != nil and me.has_states:
    let sid = states_list_id(me)
    for c in doc{"controls"}.get_elems:
      let (g, p, _) = c.following_list
      if (g, p) == (PEDAL_ID, sid): by.add c
  if fs.len == 0 and by.len == 0: return build_html(tdiv())
  build_html(tdiv):
    if fs.len > 0:
      h4: text "Mirrored by"
      ul(class = "uses"):
        for f in fs:
          let (t, id) = drawn_at(f)
          li: go_link(t, id, slot_name(f.slot_of))
      hint("Each of these is a copy of this one.")
    if by.len > 0:
      h4: text "Followed by"
      ul(class = "uses"):
        for f in by:
          let (t, id) = drawn_at(f)
          li: go_link(t, id, slot_name(f.slot_of))
      hint("These follow this " & (if s.kind == "pad": "pad" elif s.kind == "encoder": "encoder" else: "switch") &
           "'s state. Each has its own colors and steps.")
