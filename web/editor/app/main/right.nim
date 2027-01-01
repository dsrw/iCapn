## The right: the panel for what's selected, and the buttons beside it. (Part of main.nim, which
## includes it.)

# --- the right: the pedal's screen and how things work ----------------------------------------------

proc go_back(k: int) =
  ## Back to an earlier place in the history, scrolled where it was left.
  sel = hist[k]
  back_scroll = sel.scroll
  sel.scroll = 0
  hist.set_len(k)

proc back_link(): VNode =
  ## Back to where it was before (the panel's own title says where it is).
  let k = hist.len - 1
  build_html(a(class = "back", title = "Back")):
    text "‹ " & sel_label(hist[k])
    proc onclick(ev: Event, n: VNode) = go_back(k)

proc detail_panel(): VNode =
  if sel.t == "":
    return build_html(tdiv(class = "intro")):
      if click_use == CLICK_EDIT:
        p(class = "small"): text "Click something to change it."
      else:
        p(class = "small"): text "To change something, turn on Select (the arrow) and click it."
        midi_log_view()
  case sel.t
  of "switch": switch_panel(parse_int(sel.id))
  of "gear": gear_panel(sel.id)
  of "group": group_panel(sel.id)
  of "exp": exp_panel(parse_int(sel.id))
  of "enc": enc_panel()
  of "pad": pad_panel(sel.id)
  of "dial": dial_panel(sel.id)
  of "page":
    let (owner, id) = page_split(sel.id)
    page_panel(owner, id)
  of "rig": rig_panel()
  of "screen": screen_panel()
  else: settings_panel()

proc pick_button(): VNode =
  ## Select (the arrow, at every load: a click on a switch, a group or gear
  ## selects it) or Play (the hand: a click plays it: presses a switch,
  ## applies a group, flips gear), side by side, one of them on. V and H pick
  ## them; Esc goes to Play.
  let on = click_use == CLICK_EDIT
  build_html(tdiv(class = "seg", role = "group", `aria-label` = "What a click does")):
    button(class = "btn icon pick" & (if on: " on" else: ""), `aria-label` = "Select", `aria-pressed` = (if on: "true" else: "false"), disabled = choosing(),
           title = "Select (V): click to edit; " & select_words() & "-click plays"):
      verbatim(PICK_ICON)
      proc onclick(ev: Event, v: VNode) = click_use = CLICK_EDIT
    button(class = "btn icon play" & (if on: "" else: " on"), `aria-label` = "Play", `aria-pressed` = (if on: "false" else: "true"), disabled = choosing(),
           title = "Play (H, Esc): click to press, apply or turn on and off; " & select_words() & "-click selects"):
      verbatim(HAND_ICON)
      proc onclick(ev: Event, v: VNode) = (if on: to_play())

proc panel_button(): VNode =
  ## A narrow window's panel (over the pedal) shown or hidden; a wide one has no such button (app.css).
  build_html(button(class = "btn icon panelbtn" & (if panel_open: " on" else: ""),
                   title = (if panel_open: "Hide the panel" else: "Show the panel"),
                   `aria-label` = "Panel", `aria-pressed` = (if panel_open: "true" else: "false"), disabled = choosing())):
    verbatim(PANEL_ICON)
    proc onclick(ev: Event, v: VNode) = panel_open = not panel_open

proc right(): VNode =
  build_html(aside(class = "right" & (if panel_open: " open" else: ""))):
    tdiv(class = "panelhead"):        # (a narrow window: the panel over the pedal: ✕ and its button close it)
      button(class = "btn icon panelx", title = "Close the panel", `aria-label` = "Close the panel"):
        text "✕"
        proc onclick(ev: Event, v: VNode) = panel_open = false
      span(class = "grow")
      panel_button()
    tdiv(class = "rbody", `data-sel` = (if sel.t == "": "" else: sel_label(sel))):
      if hist.len > 0: back_link()
      fieldset:
        detail_panel()
