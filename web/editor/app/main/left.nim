## The left, put together: the pedal's body and screen, a short window's tabs, the top bar. (Part
## of main.nim, which includes it.)

proc pick_button(): VNode
proc panel_button(): VNode
proc pedal_controls(): VNode

proc add_group_clicked() =
  ## A new group: picked for the step asking, if one is; else selected, with Select on
  ## (adding is editing: in Play too), choosing its gear.
  if group_edit != "": say("Finish choosing the group's gear first (Done).")
  elif picking != nil and picking.ctl_ok != nil: say("Pick one of the pedal's controls (or Esc).")
  elif picking != nil and picking.want != W_GROUP: say("This step needs gear, not a group.")
  else:
    var id = ""
    edit(proc (d: JsonNode) = id = d.add_group())
    if picking != nil:
      let p = picking
      picking = nil
      p.done("group", id)
    else:
      click_use = CLICK_EDIT
      select("group", id)
      group_edit = id

proc empty_rig(): bool =
  ## A rig with nothing yet: no device, no gear, no controls (a new user's first).
  not drawn.present and doc.own_gear_ids.len == 0 and doc{"controls"}.get_elems.len == 0 and
    doc{"groups"}.get_fields.len == 0

const START_EXAMPLE = "clovis-comet"   ## Start a rig's example

proc open_start_example() =
  ## The example, in place of the empty rig it starts from (nothing done to it yet).
  if empty_rig() and past.len == 0:
    storage_drop(cstring(RIG_KEY & doc.rig_id))
    rig_order.keep_it_if(it != doc.rig_id)
  for k, (id, name, _, _) in EXAMPLE_DOCS:
    if id == START_EXAMPLE: add_rig(example_rig(k), name)

proc start_card(): VNode =
  ## Where the drawing goes, while the rig has nothing: what it runs on, or an example.
  build_html(tdiv(class = "startcard")):
    h3: text "Start a rig"
    if in_plugin():                  # (it runs here: nothing to connect or draw it for)
      p(class = "hint"): text "+ Gear for what it controls, or an example to start from."
      tdiv(class = "choices"):
        button(class = "choice first"):
          bold: text "+ Gear"
          small: text "What the rig controls, and the controllers it reads"
          proc onclick(ev: Event, v: VNode) = add_gear_clicked()
        button(class = "choice"):
          bold: text "Open an example"
          small: text "Clovis Comet: a whole rig, ready to play"
          proc onclick(ev: Event, v: VNode) = open_start_example()
      return
    p(class = "hint"): text "First choose what the rig runs on. Then use + Gear to add what it controls."
    tdiv(class = "choices"):
      button(class = "choice first"):
        bold: text "Connect"
        small: text "Your iCap'n over USB: the rig drawn for it"
        proc onclick(ev: Event, v: VNode) = connect_now(true)
      button(class = "choice"):
        bold: text "Add an iCap'n"
        small: text "From the list: a pedal, or a board of your own"
        proc onclick(ev: Event, v: VNode) = add_gear_clicked()
      button(class = "choice"):
        bold: text "Open an example"
        small: text "Clovis Comet: a whole rig, ready to play"
        proc onclick(ev: Event, v: VNode) = open_start_example()

proc body_class(rel: seq[(string, string)]): string =
  ## The pedal's body: picked, pickable (the Pedal), in a group being chosen.
  if picking != nil: return (if pedal_pickable(): " target" else: "")
  if group_edit != "":     # (the Pedal's own parts: its switches' states are on them, its tuner on the screen)
    return if pedal_in(group_edit): " member" else: ""
  if sel.t == "rig": return " picked"
  if not quiet() and ("rig", "0") in rel: return " rel"
  ""

proc pedal_rest(): seq[VNode] =
  ## The pedal's buttons in its title bar (a short window's, in its tab row): the rig's last
  ## change on its way, Restart, Settings.
  var rest: seq[VNode]
  let going = sending()
  if going != "":
    let v = build_html(span(class = "sending", role = "status", title = "The rig's last change, on its way to the pedal")):
      text going
    rest.add v
  if pedal == nil and fw_pedal == nil and up.error == "":     # (the simulator: a real one restarts itself)
    let v = build_html(button(class = "btn small", title = "Restart the pedal with this rig")):
      text "↻"
      span(class = "words"): text " Restart"
      proc onclick(ev: Event, n: VNode) = restart_sim()
    rest.add v
  let v = build_html(button(class = "btn small" & (if sel.t == "settings": " on" else: ""),
         title = "The rig's settings, and a connected pedal's")):
    text "⚙"
    span(class = "words"): text " Settings"
    proc onclick(ev: Event, n: VNode) =
      if picking == nil and group_edit == "": select("settings", "0")
  rest.add v
  rest

proc device_lead(): seq[VNode] =
  ## The device menu, leading the pedal's title bar (a short window's tab row): none in the plugin on
  ## This device (it's the only one).
  if in_plugin() and not drawn.present: @[] else: @[device_menu()]

proc pedal_head(dname: string): VNode =
  ## The pedal's title bar: its device, and `pedal_rest`.
  result = band_head("pedal", dname, pedal_rest(), cls = "pedalhead", lead = device_lead())
  if drawn.name != dname: result.set_attr("title", (if folded("pedal"): "Show " else: "Fold away ") & drawn.name)

# A short window (a plugin's, a phone on its side): the left one section at a time, chosen in a
# row of tabs under the top bar (the sections' own title bars hidden), each drawing scaled to fit
# the window's height (`icapFitShort`). A pick shows where its targets are; something added, its section.

proc groups_shown(): bool =
  ## The Groups section is there with a group, or while a group's being picked (+ Group makes one);
  ## a rig with none has none (gear always: nearly every rig has some).
  doc.group_ids.len > 0 or picking != nil and picking.ctl_ok == nil and picking.want == W_GROUP

proc short_tabs_of(): seq[(string, string)] =
  if groups_shown(): result.add ("groups", "Groups")
  result.add [("gear", "Gear"), ("pedal", CAPN)]
  for gid in doc.own_gear_ids:
    if doc.gear(gid).is_controller: result.add (gid, doc.gear(gid).name_of(gid))

proc tab_offers(id: string): bool

proc short_follow() =
  ## The tab shown: a pick's targets' (the pedal's controls, the groups, else the gear), a group
  ## choosing its gear's, else the one chosen (kept), else the pedal.
  if picking != nil and picking != tab_pick:
    short_tab = if picking.ctl_ok != nil: "pedal" elif picking.want == W_GROUP: "groups"
                elif not tab_offers("gear") and tab_offers("pedal"): "pedal" else: "gear"   # (only the Pedal: its body)
  tab_pick = picking
  if group_edit != "" and group_edit != tab_group: short_tab = "gear"
  tab_group = group_edit
  if short_tab == "": short_tab = $storage_get(SHORT_TAB_KEY)
  if short_tabs_of().all_it(it[0] != short_tab): short_tab = "pedal"

proc offers(c: string): bool = c.starts_with("target") or c in ["member", "out"]
  ## An item's class while picking (or choosing a group's gear): one it takes.

proc tab_offers(id: string): bool =
  ## Picking (or choosing a group's gear): a short window's section with something it takes.
  if not choosing(): return false
  case id
  of "groups": doc.group_ids.any_it(offers(item_class("group", it, @[])))
  of "gear": doc.own_gear_ids.any_it(offers(item_class("gear", it, @[])))
  of "pedal":
    pedal_pickable() or screen_binds().len > 0 or group_edit != "" or
      (1 .. drawn.switches).to_seq.any_it(offers(item_class("switch", $it, @[]))) or
      (1 .. drawn.jacks).to_seq.any_it(offers(item_class("exp", $it, @[]))) or
      (drawn.encoder and offers(item_class("enc", "0", @[])))
  else:
    let g = doc.gear(id)
    g != nil and (offers(item_class("gear", id, @[])) or
      g.pads.any_it(offers(item_class("pad", id & "/" & it.part_id, @[]))) or
      (g.dials & g.faders & g.encoders).any_it(offers(item_class("dial", id & "/" & it.part_id, @[]))))

proc short_tab_button(id, name: string): VNode =
  let pick = choosing()
  build_html(button(class = "tab" & (if id == short_tab: " on" else: "") &
                            (if not pick: "" elif tab_offers(id): " offers" else: " none"), role = "tab",
                    `aria-selected` = (if id == short_tab: "true" else: "false"), title = name)):
    text name
    proc onclick(ev: Event, n: VNode) =
      short_tab = id
      storage_set(SHORT_TAB_KEY, cstring(id))

proc short_tabs(): VNode =
  result = build_html(tdiv(class = "shorttabs", role = "tablist")):
    for (id, name) in short_tabs_of(): short_tab_button(id, name)
    span(class = "grow")
    if short_tab == "pedal":
      for r in device_lead() & pedal_rest(): r
    else:
      let g = doc.gear(short_tab)
      if g != nil and g.is_controller:
        for r in pad_link(short_tab, g.dialect == "minilab3"): r

proc banner(): VNode =
  ## Picking (or a group's gear chosen): what to do, in a line (what it can pick is marked), and
  ## Cancel (Done).
  if picking != nil:
    return build_html(tdiv(class = "banner", role = "status")):
      p: text picking.prompt
      button_to("Cancel", proc () = picking = nil)
  if group_edit != "":
    return build_html(tdiv(class = "banner", role = "status")):
      p: text "Click gear to add it to " & doc.group(group_edit).name_of("the group") & " or take it out."
      button_to("Done", proc () = group_edit = "", "btn primary")
  build_html(tdiv(class = "nobanner"))

proc sim_note(): VNode =
  ## Under the pedal's drawing: the simulator loading, failing to, or running the last version
  ## of the rig that could.
  build_html(tdiv(class = "simnote" & (if cant_run(): " bad" else: ""))):
    if cant_run() and sim == nil: text CANT_RUN & " (⚠)"
    elif sim == nil and pedal == nil and sim_load_error != "":
      text "Couldn't load the pedal (" & sim_load_error & ") · "
      a(class = "go", title = "Fetch it again"):
        text "Try again"
        proc onclick(ev: Event, n: VNode) = restart_sim()
    elif sim == nil and pedal == nil and sim_loading: text "Loading the pedal…"
    elif cant_run(): text CANT_RUN & ": the pedal runs the last version that could (⚠)"

proc enc_buttons(): VNode =
  ## The encoder's buttons, under a screen drawn larger (Screen's panel; This device's).
  build_html(tdiv(class = "enc")):
    button(title = (if pedal_home: "Settings" else: "Back"), `data-hold` = "1"):
      verbatim(if pedal_home: SETTINGS_ICON else: BACK_ICON)
    button(title = "Turn left", `data-turn` = "-1"): text "↺"
    button(title = "Press (hold " & (if pedal_home: "for setup)" else: "to go back)"), `data-push` = "1"): text "●"
    button(title = "Turn right", `data-turn` = "1"): text "↻"

proc screen_view(): VNode =
  ## The top of Screen's panel: the screen, larger than on the drawing (the simulator's, or a
  ## connected pedal's mirrored; a device with none, the simulator's as if it had one), and under
  ## it the encoder's buttons.
  build_html(tdiv(class = "sim bigscreen")):
    if pedal != nil and not pedal.has_mirror:
      tdiv(class = "pedalscreen"): text "The pedal's own screen shows this."
    else:
      canvas(id = "screenbig", class = "lcd", width = "240", height = "240",
             title = "Scroll or drag to turn, click to press, hold for setup (or back)")
    enc_buttons()
    if not drawn.screen:
      p(class = "hint"):
        text "The " & drawn.short_name & " has no screen: this is what one would show."

proc body_clicked(ev: Event) =
  ## The pedal's body clicked (or the screen's box), not a switch, a jack or the encoder: Cap'n's
  ## panel; picking, the Pedal; a group's gear chosen, the Pedal in it or out.
  if ev.inside("[data-t]") or ev.inside("button") or ev.inside("input") or ev.inside("label"): return
  # Play: nothing (it has nothing to press), unless ⌘-clicked, or picked for a step or a group.
  if picking == nil and group_edit == "" and not rig_click(ev).select: return
  click_item("rig", "0")

proc pedal_body(rel: seq[(string, string)]): VNode =
  ## The pedal drawn: its switches by row, its jacks and encoder (the STD10's: its screen and
  ## encoder among the switches, as on it).
  let hw = drawn.hardware_layout
  build_html(tdiv(class = "pedal" & (if hw.screen > 0: " hw" else: "") & body_class(rel),
                  title = (if pedal_pickable(): "The pedal itself: click around the switches to pick it"
                           else: "The pedal: click around the switches for its panel"))):
    proc onclick(ev: Event, n: VNode) = body_clicked(ev)
    switch_grid(rel)
    let enc_here = drawn.encoder and hw.screen == 0
    if drawn.jacks > 0 or enc_here:
      tdiv(class = "ctlrow"):
        tdiv(class = "exps"):              # (side by side on the STD10's, stacked otherwise)
          for j in 1 .. drawn.jacks: exp_row(j, rel)
        if enc_here: enc_button(rel)

proc screen_box(rel: seq[(string, string)]): VNode =
  ## The screen in a box of its own, beside a board's switches (where it is on the board isn't
  ## known; on a headless one, the screen it would have), or This device's alone, larger, with
  ## the encoder's buttons under it (as Screen's panel has it): where the rig runs, its menus
  ## reached there. The box is the pedal's body as much as the pedal is.
  let here = not drawn.present
  build_html(tdiv(class = "pedal cpu" & (if here: " here" else: "") & body_class(rel),
                  title = (if pedal_pickable(): "The pedal itself: click around its screen to pick it"
                           else: "Where the rig runs: click around its screen for its panel"))):
    proc onclick(ev: Event, n: VNode) = body_clicked(ev)
    screen_cell()
    if here: enc_buttons()

proc left(): VNode =
  unfold_added()
  short_was = short_window()
  if short_was: short_follow()
  let rel = links(sel)
  let n_probs = probs.len + (if err_shown(): 1 else: 0)
  let busy = choosing()                    # (picking: the bar's buttons off, but what makes one)
  let makes_group = picking != nil and picking.ctl_ok == nil and picking.want == W_GROUP
  let makes_gear = picking != nil and picking.ctl_ok == nil and picking.want != W_GROUP
  result = build_html(section(class = "left", id = "left")):
    tdiv(class = "bar"):
      tdiv(class = "barstart"):                      # (the first row: it gives way, the panel's button never wraps)
        span(class = "brand"): text "iCap'n"
        tdiv(class = "menuwrap rig"):
          button(class = "docname", title = "Your rigs, examples, files", disabled = busy):
            text doc.rig_name & " ▾"
            proc onclick(ev: Event, n: VNode) =
              open_menu = (if open_menu == "name": "" else: "name")
              if open_menu == "name": load_pedal_saved()
          if open_menu == "name": name_menu()
        button(class = "btn icon", title = "Undo (⌘Z)", disabled = past.len == 0 or busy):
          verbatim(UNDO_ICON)
          proc onclick(ev: Event, n: VNode) = undo()
        button(class = "btn icon", title = "Redo (⇧⌘Z)", disabled = future.len == 0 or busy):
          verbatim(REDO_ICON)
          proc onclick(ev: Event, n: VNode) = redo()
        if not (in_plugin() and pedal_state == "connected"):   # (its own engine: nothing to let go)
          pedal_controls()
        if n_probs > 0:
          tdiv(class = "menuwrap"):
            button(class = "btn probs" & (if cant_run(): " bad" else: ""),
                   title = (if cant_run(): CANT_RUN & ": the pedal runs the last version that could"
                            else: "What won't reach the pedal")):
              text "⚠ " & $n_probs
              proc onclick(ev: Event, n: VNode) = open_menu = (if open_menu == "problems": "" else: "problems")
            if open_menu == "problems": problems_menu()
      panel_button()                                 # (the first row's right end, always: app.css)
      span(class = "grow")
      tdiv(class = "barend"):                        # (wrapped to a second row: at its right)
        if dev:
          a(class = "btn link", href = "../index.html", title = "The document as text (for development)"): text "Text"
        pick_button()
        button(class = "btn" & (if makes_group: " target" else: ""), disabled = busy and not makes_group,
               title = (if makes_group: "A new group, picked" else: "A group: gear set together")):
          text "+ Group"
          proc onclick(ev: Event, n: VNode) = add_group_clicked()
        button(class = "btn" & (if makes_gear: " target" else: ""), disabled = busy and not makes_gear,
               title = (if makes_gear: "New gear, picked" else: "Something you send MIDI to")):
          text "+ Gear"
          proc onclick(ev: Event, n: VNode) = add_gear_clicked()
      if short_was: short_tabs()
      banner()                                       # (picking: under the bar, where it stays in sight)
    if groups_shown():
      tdiv(class = "sec band alt" & band_cls("groups")):
        let ng = doc.group_ids.len
        band_head("groups", "Groups", said = (if ng == 0: "none" else: $ng))
        if not folded("groups"):
          tdiv(class = "pills"):
            if ng == 0: span(class = "empty"): text "No groups yet: + Group makes one"
            for id in doc.group_ids: group_pill(id, rel)
    tdiv(class = "sec band" & band_cls("gear")):
      let chipped = doc.own_gear_ids.filter_it(not doc.gear(it).is_controller)   # (a controller is its drawing below, no chip)
      let ngear = chipped.len
      band_head("gear", "Gear", said = (if ngear == 0: "none" else: $ngear))
      if not folded("gear"):
        tdiv(class = "chips"):
          for id in chipped: gear_chip(id, rel)   # (the Pedal's controls are the drawing below)
          if chipped.len == 0: span(class = "empty"): text "No gear yet"
    tdiv(class = "sec band alt" & band_cls("pedal")):
      pedal_head(CAPN)
      if not folded("pedal"):
        tdiv(class = "fit"):                       # (a short window: scaled to fit)
          if drawn.present:
            if drawn.hardware_layout.screen > 0: pedal_body(rel)
            else:
              tdiv(class = "capn"):                # (its screen to its right: where it is isn't known)
                pedal_body(rel)
                screen_box(rel)
          else:
            screen_box(rel)                        # App: the screen alone, where the rig runs
            if empty_rig(): start_card()
          sim_note()
          page_tabs(PEDAL_ID)
    pad_rows(rel)
