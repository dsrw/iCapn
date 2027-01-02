## State (ADVANCED-EDITOR.md, "State"), and a switch's and a pad's panels. (Part of main.nim,
## which includes it.)

# --- State (ADVANCED-EDITOR.md, "State") -------------------------------------------------

const STATE_FROM_WORDS = "Where its state comes from.\n" &
  "None: it has no state; each press runs its steps.\n" &
  "Internal: its own states; each press moves to the next.\n" &
  "Follows: something else's, picked on the left: gear's on/off or list, one of the Pedal's variables, " &
  "another switch or pad, or a group. Its states are that one's, following it however it changes, each " &
  "with its own color and steps; a press moves it to the next. A group: a press applies it, lit while " &
  "the rig matches it. A pad the computer colors (a footswitch's): lit in its color, as the computer " &
  "sends it."

var from_pick: tuple[key, gear: string]   ## State: Follows picked, its toggle or list not yet

proc from_key(s: Slot): string = "from:" & s.kind & ":" & $s.index & ":" & s.pad

proc set_from(s: Slot, kind: string, gear = "", part = "") =
  ## Where its state comes from, as one undo step (a mirror its own again first); what didn't fit
  ## said in a toast.
  from_pick = ("", "")
  picking = nil
  let before = doc.control(s, page_of(s))
  let was = if before == nil: nil else: before.copy
  let had = doc.user_steps(before)
  var lost = ""
  var gone = 0
  edit_ctl(s, proc (d, c: JsonNode) =
    if c.same_as != nil: d.set_same(s, Slot(), page_of(s))
    let c = d.control(s, page_of(s))
    d.set_state_from(c, kind, gear, part)
    gone = had - d.user_steps(c)
    if was != nil: lost = d.lost_words(was, c))
  var words: seq[string]
  if gone > 0: words.add (if gone == 1: "A step of its states had nowhere to go." else: $gone &
                          " steps of its states had nowhere to go.")
  if lost != "": words.add "It no longer does anything with " & lost & "."
  if words.len > 0: say(words.join(" ") & " Undo brings that back.", undo)

proc pads_followable(s: Slot): bool =
  ## A footswitch can follow a pad the computer colors, if the rig has one.
  s.kind == "switch" and doc.any_computer_pads

proc pick_source(s: Slot, what: string, mirrorable: bool) =
  ## State: picked on the left. Gear with a toggle or a list (one: that; more: which, in the
  ## panel), a group, a control with states (followed), or (`mirrorable`) another to mirror.
  let key = from_key(s)
  let own = block:
    let c = doc.control(s, page_of(s))
    if c.has_states: states_list_id(c) else: ""
  let f = doc.state_from(doc.control(s, page_of(s)))
  var current: seq[(string, string)]
  let pads = pads_followable(s)
  if f.kind in ["toggle", "list", "pad"]: current.add ("gear", f.gear)
  elif f.kind == "group": current.add ("group", f.part)
  start_pick(key, "Pick where " & what & "'s state comes from: gear with a toggle or a list, " &
             (if pads: "a pad, " else: "") &
             (if mirrorable: "a switch or pad" else: "a switch") & (if doc.group_ids.len > 0: ", or a group." else: "."),
             W_STATE, current, false, proc (t, id: string) =
      case t
      of "group": set_from(s, "group", part = id)
      of "gear":
        let parts = source_parts(id, own, pads)
        if parts.len == 1:
          let pid = parts[0]{"id"}.get_str
          set_from(s, source_kind(id, pid), id, pid)
        else:
          from_pick = (key, id)
          redraw()
      else:
        let to = slot_of_sel(Sel(t: t, id: id))
        let tc = doc.control(to, page_of(to))
        if tc != nil and tc.has_states:
          set_from(s, "control", PEDAL_ID, states_list_id(tc))
        else:
          edit(proc (d: JsonNode) = d.set_same(s, to, page_of(s), page_of(to))))
  if picking != nil and picking.key == key:
    picking.src_pads = pads
    picking.src_ctl = proc (t, id: string): string =
      let to = slot_of_sel(Sel(t: t, id: id))
      if to == s: return "it's this one"
      let tc = doc.control(to, page_of(to))
      if tc != nil and tc.has_states and t in ["switch", "pad", "exp", "enc"]: return ""
      if not mirrorable: return "it has no states"
      doc.same_refusal(s, to)

proc source_words(f: StateFrom, s: Slot): string =
  ## What it follows, on its button: "TH-U Guitar · Muff", "Footswitch 5 · SEL", "Clean".
  case f.kind
  of "toggle", "list", "pad":
    let g = doc.gear(f.gear)
    if g == nil: "?" else: g.name_of(f.gear) & " · " & g.find_part(f.part).name_of(f.part)
  of "group": doc.group(f.part).name_of(f.part)
  of "control":
    if f.mirror: slot_name(doc.same_of(s, page_of(s)))
    else:
      let t = doc.states_control(f.part)
      if t == nil: "?" else: slot_name(t.slot_of)
  else: ""

proc state_choice(name, value, shown: string, pick: proc ()): VNode =
  ## One of State's own choices (None, Internal), as a radio group's button.
  build_html(button(class = (if shown == value: "on" else: ""), `data-v` = value,
                    `aria-pressed` = (if shown == value: "true" else: "false"))):
    text name
    proc onclick(ev: Event, v: VNode) =
      if shown != value: pick()

proc state_from_block(s: Slot, c: JsonNode, what: string, mirrorable: bool): VNode =
  ## State: None, Internal, or Follows (what, picked on the left: a toggle or a list, a
  ## control, a group); then what that one offers.
  let key = from_key(s)
  let f = doc.state_from(c)
  let pending = from_pick.key == key
  let shown = if pending or (picking != nil and picking.key == key) or
                 f.kind in ["toggle", "list", "group", "control", "pad"]: "gear" else: f.kind
  let own = if c.has_states: states_list_id(c) else: ""
  let active = picking != nil and picking.key == key
  let pads = pads_followable(s)
  let gid = if pending: from_pick.gear elif f.kind in ["toggle", "list", "pad"]: f.gear else: ""
  let which = gid != "" and (pending or source_parts(gid, own, pads).len > 1)   # (which of its parts: under it)
  let following = shown == "gear" and not (f.kind in ["none", "internal"] and not pending)
  let pick_words = if not following: "Follows…"
                   elif which: "Follows " & doc.gear(gid).name_of(gid)
                   elif f.mirror: "Mirrors " & source_words(f, s)
                   else: "Follows " & source_words(f, s)
  build_html(tdiv):
    tdiv(class = "field"):
      span(class = "withinfo"):                        # (its ⓘ by the word, not wrapped under the buttons)
        text "State"
        info(STATE_FROM_WORDS)
      # (A radio group whose last button is the picker: None, Internal, or what it follows, named
      # once picked; a click on it picks again.)
      tdiv(class = "seg statefrom", role = "group", `aria-label` = "State"):
        state_choice("None", "none", shown, proc () = set_from(s, "none"))
        state_choice("Internal", "internal", shown, proc () = set_from(s, "internal"))
        button(class = "pick" & (if shown == "gear": " on" else: "") & (if active: " picking" else: ""),
               `data-v` = "gear", `data-pk` = key, `aria-pressed` = (if shown == "gear": "true" else: "false"),
               title = (if following: pick_words & ": click, then pick another on the left"
                        else: "Click, then pick on the left what its state follows")):
          text pick_words
          proc onclick(ev: Event, v: VNode) = pick_source(s, what, mirrorable)
      if f.kind == "group" and not pending: go_link("group", f.part, "Open")
    if shown == "gear":
      if which:
        tdiv(class = "field which"):
          text "Which"
          let parts = source_parts(gid, own, pads)
          let now = if pending: "" else: f.part
          choice(now, (if now == "": @[("", "Which?")] else: @[]) &
                      parts.map_it((it{"id"}.get_str, it.name_of(it{"id"}.get_str))), "Which", proc (v: string) =
            if v == "": return
            set_from(s, source_kind(gid, v), gid, v))
      if f.kind == "control" and mirrorable and not pending:
        let t = if f.mirror: doc.same_of(s, page_of(s)) else: doc.states_control(f.part).slot_of
        let tc = doc.control(t, page_of(t))
        let can_follow = tc != nil and tc.has_states
        label(class = "field"):
          input(`type` = "checkbox", checked = f.mirror, disabled = f.mirror and not can_follow):
            proc onchange(ev: Event, v: VNode) =
              if ev.checked_of:
                edit(proc (d: JsonNode) = d.set_same(s, t, page_of(s), page_of(t)))
              elif can_follow: set_from(s, "control", PEDAL_ID, states_list_id(tc))
          text "Mirror"
          info("Mirrored, it's the same as the other: pressing it presses that one, lit as it is, and it has " &
               "nothing of its own. Not mirrored, its states follow that one's, each with its own color and steps." &
               (if can_follow: "" else: " (That one has no states to follow: only mirroring.)"))
    if f.kind in ["toggle", "list", "control"] and not f.mirror and c.has_states and not pending:
      let here = if s.kind == "pad": "pad" else: "switch"
      let what = case f.kind
                 of "toggle": "the toggle"
                 of "list": "the list"
                 else: source_words(f, s)
      label(class = "field"):
        input(`type` = "checkbox", checked = c.every_change):
          proc onchange(ev: Event, v: VNode) =
            let on = ev.checked_of
            edit_ctl(s, proc (d, c: JsonNode) = c.set_every_change(on))
        text "Runs on every change"
        info("Off: a state's steps run only when a press on this " & here & " moves " & what & " to it.\n" &
             "On: they run whenever " & what & " changes, however it's changed (" &
             (if f.kind == "control": "pressing it, " else: "") &
             "another switch or pad, a step, a group), though not at power-on or when the gear itself " &
             "reports a change.")
    if f.kind == "toggle" and not c.has_states:
      tdiv: button_to("+ A color and steps for each state", proc () =
        edit_ctl(s, proc (d, c: JsonNode) = d.set_state_from(c, "toggle", f.gear, f.part)), "btn small")

proc state_body(s: Slot, c: JsonNode, tag: string, colors: bool): VNode =
  ## What State leaves to edit: its steps (None, a group, a plain toggle: those after its
  ## link), or its states (its own, with Momentary and where it starts; following: their colors and
  ## steps).
  let f = doc.state_from(c)
  build_html(tdiv):
    case f.kind
    of "internal":
      let momentary = c.states_mode == "momentary"
      states_options(s, c, momentary)
      h4(class = "above"): text "States"
      states_editor(s, momentary, colors)
    of "toggle", "list", "control":
      if c.has_states:
        states_options(s, c, c.states_mode == "momentary", follow = true)
        h4(class = "above"): text "States"
        states_editor(s, c.states_mode == "momentary", colors, follow = true)
        if doc.can_unstate(c):
          tdiv(class = "field unstate"):
            button_to("Back to one color", proc () =
              edit_ctl(s, proc (d, c: JsonNode) = d.unstate(c)), "btn small")
            info("Its states have no steps of their own, so it can be a plain switch again: lit in On's " &
                 "color while the toggle is on, dim while it's off. Off's own color goes.")
      else:
        h4(class = "above"): text "On press"
        var at = ctl_steps(s)
        at.skip = 1
        steps_editor(at, tag)
        hint("Each press turns " & doc.ref_text(f.gear, f.part) & " on or off, then runs these.")
    of "group":
      h4(class = "above"): text "On press"
      var at = ctl_steps(s)
      at.skip = 1
      steps_editor(at, tag)
      hint("Each press applies " & doc.group(f.part).name_of(f.part) & ", then runs these.")
    else:
      h4(class = "above"): text "On press"
      steps_editor(ctl_steps(s), tag)

const BLINK_WORDS = "Flashes its LED on each beat of the rig's tempo while it's lit (a quarter of the beat, " &
  "at the dim level between), so the tempo shows at a glance. On by itself for a switch with a Tap tempo step."

proc switch_panel(i: int): VNode =
  let s = sw_slot(i)
  let c = doc.control(s, page_of(s))
  let pg = cur_page()
  let shared = doc.shared(s)
  build_html(tdiv(class = "form")):
    tdiv(class = "kind"):
      text(if not doc.paged: "Footswitch" elif shared: "Every page" else: doc.pages[doc.page_index(pg)].name_of("?"))
    tdiv(class = "title"): text "Footswitch " & $i
    label(class = "field"):
      text "Label"
      text_in(c{"label"}.get_str, "Label", proc (v: string) =
        edit_ctl(s, proc (d, c: JsonNode) =
          if v == "": c.drop "label" else: c["label"] = %v.to_upper_ascii), "in short", $i, label_chars())
    if c{"label"} != nil and c["label"].kind != JString:
      hint("Its label changes as it goes; typing one replaces it.")
    else:
      hint("Shown under it on the pedal's screen, up to " & $label_chars() & " characters.")
    if doc.paged:
      label(class = "field"):
        input(`type` = "checkbox", checked = shared):
          proc onchange(ev: Event, v: VNode) =
            let on = ev.checked_of
            edit(proc (d: JsonNode) = d.set_shared(s, pg, on))
        text "Global"
        info("Global: the same on every page. Turned off, each page has its own again, as it was before.")
    let mirrored = c.same_as != nil
    if mirrored:
      state_from_block(s, c, "the footswitch", true)
      mirror_block(s, "the footswitch", head = false)
    else:
      if c != nil and (c.radio_member[0] != "" or c.has_states) and doc.group_ids.len > 0:
        # (a group one at a time it's in: set from the group; no groups, none of it. A switch with
        # states of its own: its two, one lit and one not, else why it can't be in one)
        let now = doc.exclusive_group(c)
        tdiv(class = "field radio-group"):
          text "Radio group"
          if now != "":
            go_link("group", now, doc.group(now).name_of(now))
            info(RADIO_WORDS)
          elif c.radio_member[0] == "":
            span(class = "none"): text "None"
            info(c.not_radio_why)
          else:
            span(class = "none"): text "None"
            info("In a radio group, turning this switch on turns the group's others off. To put it in one, " &
                 "choose it as a group's gear, then turn on the group's Radio group.")
      let mode = mode_of(c, false)
      let stated = mode in ["states", "momentary"]
      state_from_block(s, c, "the footswitch", true)
      state_body(s, c, "sw" & $i, true)
      if c != nil:                                 # (momentary: When let go's first step its own, never shown)
        for ev in c.event_keys:
          if ev != "press" and not ev.starts_with("held:"): event_block(s, "sw" & $i, c, ev)
        tdiv(class = "adds"):
          choice("", when_adds(c), "Add steps for", proc (v: string) =
            if v == "": return
            edit_ctl(s, proc (d, c: JsonNode) =
              case v
              of "release": c.steps("release").add new_step("toggle")   # (empty, it would go)
              else: discard c.steps(v)))
      if c != nil and mode != "momentary":
        holding_block(s, "sw" & $i, c, true)
      elif c != nil and mode == "momentary" and c{"on"}{"held"} != nil:   # (from a file)
        for ev in c.event_keys:
          if ev.starts_with("held:"): event_block(s, "sw" & $i, c, ev)
      h4: text "LED"
      let if_key = cur_page() & ":" & $i
      var lmode = if c != nil: doc.light_mode(c) else: "none"
      if lmode == "first" and if_key in if_lights: lmode = "cond"     # (chosen: its If stays up)
      elif lmode == "cond" and if_key notin if_lights: if_lights = if_lights & @[if_key]   # (an If as written: stays up too,
                                                      # a color picked making it the same as following its first step)
      let on_pad = not stated and c != nil and c{"light"}.is_read("pad")   # (State: Follows a pad)
      if stated:
        hint("Its LED: each state's color (click a dot to change it).")
      elif on_pad:
        hint("Its LED: the color the computer sends " & source_words(doc.state_from(c), s) & " (dark till it does).")
      elif c != nil and c{"light"} == nil and c.steps_any:
        hint("No LED: it stays dark. Picking a color gives it one.")
      elif c != nil: hint("Lit " & doc.lit_text(c) & ".")
      if c != nil and c{"light"} != nil and not on_pad:
        tdiv(class = "field lit-when"):
          text "Lights when"
          choice(lmode, light_modes(c, lmode), "Lights when", proc (v: string) =
            picking = nil
            if v == "cond": (if if_key notin if_lights: if_lights.add if_key)
            else: if_lights.keep_it_if(it != if_key)
            edit_ctl(s, proc (d, c: JsonNode) = d.set_light_mode(c, v)))
      if stated or on_pad: discard
      elif lmode == "cond":
        light_if_editor(s, "sw" & $i, c)
      elif lmode == "by":
        by_light_editor(s, "sw" & $i, c)
      else:
        look_editor(if c != nil: light_colors(c) else: look_of(nil), "Its LED", proc (k: Look) =
          edit_ctl(s, proc (d, c: JsonNode) = d.recolor(c, k)), with_off = lmode != "always")
      if c.can_tempo_blink and not on_pad:
        label(class = "field tempoblink"):
          input(`type` = "checkbox", checked = c.tempo_blink, `aria-label` = "Blink with tempo"):
            proc onchange(ev: Event, v: VNode) =
              let on = ev.checked_of
              edit_ctl(s, proc (d, c: JsonNode) = c.set_tempo_blink(on))
          text "Blink with tempo"
          info(BLINK_WORDS)
      if c != nil and c{"light"} != nil and not stated and not on_pad:
        tdiv: button_to("No LED", proc () =
          edit_ctl(s, proc (d, c: JsonNode) = c.drop "light"), "btn small")
    followers_block(s)
    if c != nil:
      h4: text "Move"
      tdiv(class = "field"):
        text "Swap with"
        choice("", swap_choices(i, pg), "Swap with", proc (v: string) =
          if v == "": return
          let to = parse_int(v)
          var ok = false
          edit(proc (d: JsonNode) = ok = d.move_job(i, to, pg))
          if ok:
            select("switch", $to, push_history = true)
            say("Footswitch " & $i & "'s job is on footswitch " & $to & " now.", undo)
          else:
            say("Only one of them is global: make them match first."))
      tdiv(class = "danger-zone"):
        button_to("Clear this switch", proc () =
          deleted("Cleared footswitch " & $i & (if shared: " on every page" else: "") & ".",
                  proc (d: JsonNode) = d.clear_control(d.control(s, pg))), "btn danger")

proc pages_block(s: Slot, c: JsonNode, what: string): VNode =
  ## A controller's pad, knob, fader or encoder, with several pages: the same on every
  ## page (as it starts), or its own on each (CONTROLLERS.md, "Pages").
  let pg = page_of(s)
  let own = doc.own_on_pages(s)
  build_html(tdiv):
    label(class = "field"):
      input(`type` = "checkbox", checked = not own):
        proc onchange(ev: Event, v: VNode) =
          let on = ev.checked_of
          edit(proc (d: JsonNode) = d.set_shared(s, pg, on))
      text "Global"
      info("Global: the same on every page. Turn it off to give each page its own " & what & ".")
    if own and c == nil: hint("Nothing on this page.")

proc page_word(s: Slot): string =
  ## " · Page 2" for a controller's control that's its own on each page ("": the same on every page).
  let o = s.owner_of
  if doc.own_on_pages(s): " · " & doc.pages(o)[doc.page_index(page_of(s), o)].name_of("?") else: ""

proc pad_panel(key: string): VNode =
  ## A controller's pad the pedal plays (CONTROLLERS.md, "Pads you play"): what a
  ## footswitch has, but no screen or knobs to edit; its own on each page or not. Always
  ## the program's (an advanced control).
  let s = Slot(kind: "pad", pad: key)
  let c = doc.control(s, page_of(s))
  let k = key.find('/')
  let (gid, pid) = (key[0 ..< k], key[k + 1 .. ^1])
  let g = doc.gear(gid)
  let tag = "pad:" & key
  build_html(tdiv(class = "form")):
    tdiv(class = "kind"): text "Pad · " & g.name_of(gid) & page_word(s)
    tdiv(class = "title"): text (let n = pad_name(key); if n.to_lower_ascii.starts_with("pad"): n else: "Pad " & n)   # ("Pad 4", not "Pad Pad 4")
    if doc.paged(s.owner_of) and (c != nil or doc.own_on_pages(s)): pages_block(s, c, "pad " & pad_name(key))
    label(class = "field"):
      text "Label"
      text_in(c{"label"}.get_str, "Label", proc (v: string) =
        edit_ctl(s, proc (d, c: JsonNode) =
          if v == "": c.drop "label" else: c["label"] = %v), "in short", pad_name(key))
    hint("Its name here (a pad has no screen). Note " & $g.find_part(pid).pad_note & " on channel " &
         $g.pad_channel & ".")
    followers_block(s)
    if c.same_as != nil:
      state_from_block(s, c, "the pad", true)
      mirror_block(s, "the pad", head = false)
    else:
      let mode = mode_of(c, false)
      let stated = mode in ["states", "momentary"]
      state_from_block(s, c, "the pad", true)
      state_body(s, c, tag, true)
      if c != nil:                                 # (momentary: When let go's first step its own, never shown)
        for ev in c.event_keys:
          if ev != "press" and not ev.starts_with("held:"): event_block(s, tag, c, ev)
        tdiv(class = "adds"):
          choice("", when_adds(c), "Add steps for", proc (v: string) =
            if v == "": return
            edit_ctl(s, proc (d, c: JsonNode) =
              case v
              of "release": c.steps("release").add new_step("toggle")
              else: discard c.steps(v)))
      if c != nil and mode != "momentary":
        holding_block(s, tag, c, false)
      elif c != nil and mode == "momentary" and c{"on"}{"held"} != nil:   # (from a file)
        for ev in c.event_keys:
          if ev.starts_with("held:"): event_block(s, tag, c, ev)
      h4: text "LED"
      var lmode = if c != nil: doc.light_mode(c) else: "none"
      if lmode == "first" and tag in if_lights: lmode = "cond"
      elif lmode == "cond" and tag notin if_lights: if_lights = if_lights & @[tag]     # (as above)
      if stated:
        hint("Its LED: each state's color (click a dot to change it).")
      elif c != nil and c{"light"} == nil and c.steps_any:
        hint("No LED: it stays dark. Picking a color gives it one.")
      elif c != nil: hint("Lit " & doc.lit_text(c) & ".")
      if c != nil and c{"light"} != nil:
        tdiv(class = "field lit-when"):
          text "Lights when"
          choice(lmode, light_modes(c, lmode).filter_it(it[0] != "pad"), "Lights when", proc (v: string) =
            picking = nil
            if v == "cond": (if tag notin if_lights: if_lights.add tag)
            else: if_lights.keep_it_if(it != tag)
            edit_ctl(s, proc (d, c: JsonNode) = d.set_light_mode(c, v)))
      if stated: discard
      elif lmode == "cond": light_if_editor(s, tag, c)
      elif lmode == "by": by_light_editor(s, tag, c)
      else:
        look_editor(if c != nil: light_colors(c) else: look_of(nil), "Its LED", proc (k: Look) =
          edit_ctl(s, proc (d, c: JsonNode) = d.recolor(c, k)), with_off = lmode != "always")
      if c != nil and c{"light"} != nil and not stated:
        tdiv: button_to("No LED", proc () =
          edit_ctl(s, proc (d, c: JsonNode) = c.drop "light"), "btn small")
      if g.dialect == "minilab3":
        hint("Sent to the MiniLab over USB (SysEx); blinking shows solid.")
      else:
        hint("Sent as the nearest of Akai's colors.")
    if c != nil:
      tdiv(class = "danger-zone"):
        button_to("Clear this pad", proc () =
          deleted("Cleared pad " & pad_name(key) & ".", proc (d: JsonNode) = d.clear_control(d.control(s, page_of(s)))), "btn danger")
