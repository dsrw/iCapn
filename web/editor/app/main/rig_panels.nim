## A page's panel, the rig's, the screen's and the pedal's settings (with its MIDI log). (Part of
## main.nim, which includes it.)

proc page_slots(owner: string): seq[Slot] =
  ## What a page has: the pedal's footswitches, or a controller's pads, knobs, faders and encoder.
  if owner == PEDAL_ID:
    for i in 1 .. drawn.switches: result.add sw_slot(i)
    if drawn.encoder: result.add ENC_SLOT
  else:
    let g = doc.gear(owner)
    for p in g.pads: result.add pad_slot(owner, p.part_id)
    for p in g.dials & g.faders & g.encoders: result.add doc.dial_slot(owner, p.part_id)

proc page_item(owner, id: string, s: Slot, c: JsonNode): VNode =
  let pedal = owner == PEDAL_ID
  let name = if s == ENC_SLOT: "Encoder" elif pedal: "Footswitch " & $s.index
             else: (let pid = s.pad[s.pad.find('/') + 1 .. ^1]; doc.gear(owner).find_part(pid).name_of(pid))
  let (t, sid) = if s == ENC_SLOT: ("enc", "0") elif pedal: ("switch", $s.index) elif s.kind == "pad": ("pad", s.pad) else: ("dial", s.pad)
  build_html(li):
    a(class = "go"):
      text name & (if label_text(c) != "": " · " & label_text(c) else: "")
      proc onclick(ev: Event, v: VNode) =
        if pedal: page = id else: ctl_pages[owner] = id
        select(t, sid, push_history = true)
    if doc.shared(s): span(class = "hint"): text " global"

proc page_panel(owner, id: string): VNode =
  ## A page's settings, the pedal's or a controller's: its name, what's on it, its order.
  let pedal = owner == PEDAL_ID
  let k = doc.page_index(id, owner)
  let pg = doc.pages(owner)[k]
  let n = doc.pages(owner).len
  let paged = doc.paged(owner)
  let who = if pedal: "pedal" else: doc.gear(owner).name_of(owner)
  build_html(tdiv(class = "form")):
    tdiv(class = "kind"):
      text (if pedal: "" else: who & " · ") & (if paged: "Page " & $(k + 1) & " of " & $n else: "Page")
    text_in(pg.name_of(""), "Name", proc (v: string) =
      if v != "": edit(proc (d: JsonNode) = d.ensure_pages(owner)[k]["name"] = %v), "in name", "Page " & $(k + 1))
    if pedal and not doc.goes_elsewhere(id):
      p(class = "warn-box"): text "No switch on this page goes to another page: the pedal would stay here. Give one a “Go to page” or “Next page” step."
    h4: text(if pedal: "Footswitches and encoder" else: "Pads and knobs")
    ul(class = "used"):
      var any = false
      for s in page_slots(owner):
        let c = doc.control(s, id)
        if c != nil and (not pedal or c{"label"} != nil or c{"on"} != nil or s == ENC_SLOT):
          any = true
          page_item(owner, id, s, c)
      if not any: li(class = "hint"): text "None set up yet."
    if not paged:
      hint(if pedal: "The only page: + under the pedal adds another set of jobs for the footswitches."
           else: "The only page: + under the " & who & " adds another set of jobs for its pads and knobs.")
    else:
      if pedal: hint("Each page has its own footswitches and encoder; expression pedals are always global.")
      else:
        hint("Each page has its own pads, knobs and encoder; faders are always global. A step on the " & who &
             "'s Page changes it.")
      h4: text "On page enter"
      let root = "page:" & page_key(owner, id)
      if has_part_steps(root): steps_editor(doc_steps_of(root), root)
      else:
        hint("Runs whenever the " & who & " goes to this page, not when it starts on it.")
        tdiv: part_steps_add(root, "+ Add a step")
      h4: text "Order"
      order_buttons(k, n, proc (to: int) = edit(proc (d: JsonNode) = d.move_page_to(id, to, owner)))
      hint("The order “Next page” goes in (or drag the tabs).")
      tdiv(class = "danger-zone"):
        button_to("Delete this page", proc () =
          let name = pg.name_of(id)
          deleted("Deleted the page " & name & (if pedal: "" else: " of the " & who & "'s") & ".", proc (d: JsonNode) = d.delete_page(id, owner))
          let first = doc.page_ids(owner)[0]
          if pedal: page = first else: ctl_pages[owner] = first
          sel = Sel(t: "page", id: page_key(owner, first)), "btn danger")

proc color_row(n: int): VNode =
  ## One palette color.
  let uses = doc.color_uses(n)
  let used = uses.len > 0
  let sw = build_html(italic(class = "pswatch"))
  discard sw.styled("background:" & doc.hex_of(n))
  build_html(tdiv(class = "prow")):
    span(class = "pnum"): text $n
    sw
    input(`type` = "color", value = doc.base_hex(n), `aria-label` = "Color " & $n):
      proc onchange(ev: Event, v: VNode) =
        let hex = $ev.value_of
        edit(proc (d: JsonNode) = d.set_color(n, hex))
    if used: span(class = "hint", title = "Used by " & uses.join(", ")): text "in use"

proc display_of(d: JsonNode): JsonNode =
  if d{"display"} == nil: d["display"] = %*{"switches": true, "status": "changes", "log_midi": "both"}
  d["display"]

proc note_name(n: int): string =
  ## A MIDI note's name, middle C (60) C4.
  ["C", "C#", "D", "D#", "E", "F", "F#", "G", "G#", "A", "A#", "B"][n mod 12] & $(n div 12 - 1)

proc hears_block(k: int, h: JsonNode): VNode =
  ## One "When it hears…": what (a note, CC, PC), which number (or any),
  ## which channel (or any), and its steps.
  proc upd(f: proc (h: JsonNode)) = edit(proc (d: JsonNode) = f(d["on_midi"][k]))
  let c = h{"cases"}{0}
  let any_num = c{"match"} == nil
  let any_ch = h{"channel"} == nil
  let ev = h{"event"}.get_str("note")
  let num = if any_num: 60 else: c["match"].get_int
  let num_words = if ev == "cc": "CC" elif ev == "pc": "Program" else: "Note"
  build_html(tdiv(class = "eventbox")):
    tdiv(class = "ends hears"):
      span(class = "endlab"): text "Hears"
      tdiv(class = "evfirst"):
        radio(h{"event"}.get_str("note"), @[("note", "Note"), ("cc", "CC"), ("pc", "Program Change")],
              "What it hears", proc (v: string) = upd(proc (h: JsonNode) = h["event"] = %v))
        button(class = "x", title = "Remove this MIDI in"):
          text "✕"
          proc onclick(ev: Event, n: VNode) =
            edit(proc (d: JsonNode) =
              d["on_midi"].elems.delete k
              if d["on_midi"].len == 0: d.drop "on_midi")
      span(class = "endlab"): text num_words
      tdiv(class = "seg", role = "group", `aria-label` = "Which number"):
        radio_button("Any", any_num, "any", proc (v: string) =
          upd(proc (h: JsonNode) =
            if h{"cases"}.get_elems.len > 0: h["cases"][0].drop "match"))
        num_choice(not any_num, num, "Number", "Set…", proc (n: int) =
          upd(proc (h: JsonNode) =
            if h{"cases"}.get_elems.len == 0: h["cases"] = %*[{"do": []}]
            h["cases"][0]["match"] = %n), unit = (if ev == "note": note_name(num) else: ""))
      span(class = "endlab"): text "Channel"
      tdiv(class = "seg", role = "group", `aria-label` = "Which channel"):
        radio_button("Any", any_ch, "any", proc (v: string) = upd(proc (h: JsonNode) = h.drop "channel"))
        num_choice(not any_ch, (if any_ch: 1 else: h["channel"].get_int), "Channel", "Set…", proc (n: int) =
          upd(proc (h: JsonNode) = h["channel"] = %n), 1, 16)
    steps_editor(doc_steps_of("hears:" & $k), "hears" & $k)

proc timer_block(id: string): VNode =
  ## One timer: its name, its time and its steps.
  let t = doc.timer(id)
  proc upd(f: proc (t: JsonNode)) = edit(proc (d: JsonNode) = f(d.timer(id)))
  build_html(tdiv(class = "eventbox")):
    tdiv(class = "evhead"):
      text_in(t.name_of(id), "Timer name", proc (v: string) =
        if v != "": upd(proc (t: JsonNode) = t["name"] = %v), "in")
      text "after"
      text_in(secs_text(t{"ms"}.get_int(1000)), "Timer time", proc (v: string) =
        let ms = parse_secs(v)
        if ms < 10: (say("A time in seconds, like 0.2 or 300."); redraw())
        else: upd(proc (t: JsonNode) = t["ms"] = %ms), "in secs")
      button(class = "x", title = "Remove this timer"):
        text "✕"
        proc onclick(ev: Event, n: VNode) =
          let name = t.name_of(id)
          deleted("Deleted " & name & ".", proc (d: JsonNode) = d.delete_timer(id))
    steps_editor(doc_steps_of("timer:" & id), "timer:" & id)

proc rig_panel(): VNode =
  ## Cap'n (the pedal's body clicked, or App's screen box): the device the rig is drawn for, then
  ## the rig's own steps, not a control's, and its parts (the Pedal as gear: built in, switches'
  ## states, memories), live in Play.
  build_html(tdiv(class = "form")):
    tdiv(class = "kind"): text drawn.name
    tdiv(class = "title"): text CAPN
    if drawn.present:
      hint("Click a footswitch" & (if drawn.jacks > 0: ", an expression pedal" else: "") &
           (if drawn.encoder: " or the encoder" else: "") & " to set it up. The Device menu draws the rig for another pedal.")
    else:
      hint("The rig runs here, played by a controller's pads and knobs or MIDI it hears (no footswitches). " &
           "The Device menu draws it for a pedal.")
    tdiv(class = "adds"):
      button_to("Screen →", proc () = select("screen", "0", push_history = true), "btn")
    hint("What the rig does on its own, and what the pedal keeps: its page, brightness and variables.")
    if quiet(): pedal_now()
    h3: text "Rig steps"
    h4:
      text "On startup"
      info("Runs once at power-on, not when the rig changes: for waking gear, or a looper's resync.")
    steps_editor(doc_steps_of("start"), "start")
    h4:
      text "On any input"
      info("Runs after any switch, the encoder or an expression pedal does its own steps. " &
           "For a screensaver: stop it here and restart its timer.")
    steps_editor(doc_steps_of("touched"), "touched")
    h4:
      text "On power change"
      info("Runs when the power is plugged in or unplugged. An If… step with “The pedal is on power” tells which.")
    steps_editor(doc_steps_of("power_changed"), "power_changed")
    h4:
      text "On MIDI in"
      info("Runs when a note, CC or Program Change comes in; its steps can use what was heard.")
    for k, h in doc{"on_midi"}.get_elems: hears_block(k, h)
    tdiv: button_to("+ On MIDI in", proc () = edit(proc (d: JsonNode) = discard d.add_hears()), "btn")
    h4:
      text "Timers"
      info("A Start a timer step starts one; when it's up, it runs its steps. One that starts itself repeats.")
    for t in doc.timers: timer_block(t{"id"}.get_str)
    tdiv: button_to("+ Timer", proc () = edit(proc (d: JsonNode) = discard d.add_timer()), "btn")
    h3: text "Its parts"
    pedal_parts()

proc pedal_setting(r: PedalSettingRow): VNode =
  let key = r.key
  let v = pedal_settings{key}
  if r.check:
    return build_html(tdiv):
      label(class = "field"):
        input(`type` = "checkbox", checked = v.get_bool(false)):
          proc onchange(ev: Event, n: VNode) =
            let x = ev.checked_of
            pedal_settings[key] = %x
            pedal.write_setting(cstring(key), ord(x))
            redraw()
        text r.label
      if r.note != "": hint(r.note)
  if r.choices.len > 0:
    var opts: seq[(string, string)]
    for k, c in r.choices: opts.add ($k, c)
    return build_html(tdiv):
      label(class = "field"):
        text r.label
        choice($v.get_int(0), opts, r.label, proc (x: string) =
          if pedal_settings == nil: return
          let k = try: parse_int(x) except ValueError: 0
          pedal_settings[key] = %k
          pedal.write_setting(cstring(key), k)
          redraw())
      if r.note != "": hint(r.note)
  build_html(label(class = "field")):
    text r.label
    num_in(v.get_int(r.lo), r.label, proc (x: int) =
      if pedal_settings == nil: return
      pedal_settings[key] = %x
      pedal.write_setting(cstring(key), x)
      redraw(), r.lo, r.hi, live = false)          # (sent to the pedal: once, when let go)

proc midi_log_view(): VNode =
  ## Oldest at the top, the newest at the bottom, as on the pedal; and as there, what the
  ## pedal sends (the simulator's, or a connected one's) brings it back to the newest; scrolled
  ## up, it stays till then (`logs_follow`).
  build_html(tdiv(class = "log")):
    h6: text "MIDI out"
    tdiv(class = "lines"):
      if midi_log.len == 0: tdiv: text "Nothing sent yet"
      for k in max(0, midi_log.len - 60) ..< midi_log.len:
        tdiv: text midi_log[k]

proc tuner_steps_section(): VNode =
  ## The Pedal's tuner's own steps (`gear.pedal.tuner`, TUNER.md): what opening and
  ## closing it do, however it's done. (On a device with no screen of its own, none, unless
  ## the rig has some: they're kept, and said to do nothing there.)
  let tun = tuner_steps_home(doc)
  let has_steps = tun{"do_on"}.get_elems.len + tun{"do_off"}.get_elems.len > 0
  if PEDAL_TUNER in lacking and not has_steps: return build_html(tdiv())
  build_html(tdiv(class = "tunersteps")):
    h4: text "Tuner"
    if PEDAL_TUNER in lacking:
      hint("The " & drawn.short_name & " has no screen: these are kept for a pedal with one.")
    hint("Whenever the tuner opens or closes. To mute while tuning: mute when it opens, unmute when it closes.")
    part_steps_block("do_on:" & PEDAL_ID & "/" & PEDAL_TUNER, "When it opens")
    part_steps_block("do_off:" & PEDAL_ID & "/" & PEDAL_TUNER, "When it closes")

const SCREEN_SETTINGS = ["show_battery"]   ## the pedal's own settings that are the screen's (Screen's panel)

proc screen_panel(): VNode =
  ## The pedal's screen (a click on it in the drawing, or Cap'n's Screen →): it larger, with
  ## the encoder's buttons, and what it shows: the rig's choices, and the pedal's own.
  let d = doc{"display"}
  let switches = d{"switches"}.get_bool(true)
  let status = d{"status"}.get_str("changes")
  let log_what = d{"log_midi"}.get_str("both")
  var mine: seq[PedalSettingRow]
  if pedal_state == "connected" and pedal_settings != nil:
    for r in pedal_rows:
      if r.key in SCREEN_SETTINGS: mine.add r
  build_html(tdiv(class = "form")):
    tdiv(class = "kind"): text drawn.name
    tdiv(class = "title"): text "Screen"
    screen_view()
    if mine.len > 0:
      h4: text "On this pedal"
      hint("The pedal’s own, whatever rig it has.")
      for r in mine: pedal_setting(r)
    h4: text "This rig's"
    hint("These go with this rig." &
         (if not has_screen(): " With no screen of its own, Status shows when something changes, and no footswitches."
          elif not drawn.present: " This device has no footswitches: their labels don't show."
          else: ""))
    if has_screen() and drawn.present:
      label(class = "field"):
        input(`type` = "checkbox", checked = switches):
          proc onchange(ev: Event, v: VNode) =
            let x = ev.checked_of
            edit(proc (d: JsonNode) = d.display_of["switches"] = %x)
        text "Footswitches"
      hint("Each footswitch’s label, in its color.")
    if has_screen():
      label(class = "field"):
        text "Status"
        radio(status, @[("always", "Always"), ("changes", "When it changes"), ("off", "Off")], "Status", proc (v: string) =
          edit(proc (d: JsonNode) = d.display_of["status"] = %v))
      hint("At rest: the page, and the group the rig is in.")
    label(class = "field"):
      text "MIDI log"
      radio(log_what, @[("both", "Both"), ("out", "Sent"), ("in", "Received"), ("none", "Off")],
             "MIDI log", proc (v: string) =
        edit(proc (d: JsonNode) = d.display_of["log_midi"] = %v))
    tuner_steps_section()

const
  TEMPO_WORDS = "The rig's tempo as it starts, in BPM (beats a minute). A Tap tempo step changes it as " &
    "you play, and the pedal keeps it where you left it; a MIDI clock coming in sets it while it runs. " &
    "Steps and If… can use it: the Pedal's Tempo."
  CLOCK_OUT_WORDS = "Sends MIDI clock (24 ticks a beat) at the rig's tempo on these ports, all the time, so " &
    "delays, loopers and drum machines that follow MIDI clock keep time with it. It doesn't start or stop " &
    "them: a Start / Stop / Continue step does. MIDI thru doesn't pass on a clock heard on these ports: " &
    "the pedal sends its own."

proc clock_box(port, name: string): VNode =
  ## One port's MIDI clock out (a proc of its own: each box's handler keeps its port).
  build_html(label(class = "field")):
    input(`type` = "checkbox", checked = doc.clock_out(port), `aria-label` = "MIDI clock out: " & name):
      proc onchange(ev: Event, v: VNode) =
        let on = ev.checked_of
        edit(proc (d: JsonNode) = d.set_clock_out(port, on))
    text name

proc settings_panel(): VNode =
  build_html(tdiv(class = "form")):
    tdiv(class = "title"): text "Settings"
    let own = pedal_state == "connected" and pedal_rows.len > 0 and pedal_settings != nil
    if own:
      h4: text "On this pedal"
      hint("The pedal’s own, whatever rig it has (the battery meter's in Screen).")
      for r in pedal_rows:
        if r.key notin SCREEN_SETTINGS: pedal_setting(r)
    if pedal_state == "connected" or sim_plays(): thru_section()
    hint((if own: "The rest goes" else: "These go") & " with this rig.")
    h4: text "Hold time"
    label(class = "field"):
      text "Held after"
      text_in(secs_text(doc.hold_ms), "Hold time", proc (v: string) =
        let ms = parse_secs(v)
        if ms < 300 or ms > 10000: (say("A time in seconds, between 0.3 and 10."); redraw())
        else: edit(proc (d: JsonNode) = d.set_hold_ms(ms)), "in secs")
      info("How long a press lasts before it counts as a hold, for everything a hold does: " &
           "Edit knobs, Run steps, Momentary, and an If… that checks how long it's held.")
    h4: text "Tempo"
    label(class = "field tempo"):
      text "Tempo"
      num_in(doc.rig_tempo, "Tempo", proc (v: int) =
        edit(proc (d: JsonNode) = d.set_rig_tempo(v)), TEMPO_LO, TEMPO_HI)
      text "BPM"
      info(TEMPO_WORDS)
    tdiv(class = "field clockout"):
      text "MIDI clock out"
      for (port, name) in doc.clock_ports_shown(drawn): clock_box(port, name)
      info(CLOCK_OUT_WORDS)
    h4: text "LEDs"
    label(class = "field"):
      text "Dim level"
      percent_in(doc.rig_off_level, "Dim level", proc (v: int) =
        edit(proc (d: JsonNode) = d.set_rig_off_level(v)), lo = 0)
      info("How bright an LED is while its switch is off, so you can still see its color. " &
           "0% turns it off. A switch can set its own.")
    h4: text "Palette"
    hint("The colors the LEDs use, by number. Each LED sets its own brightness.")
    tdiv(class = "palette"):
      for n in 1 .. doc.colors: color_row(n)
    tdiv(class = "adds"):
      button_to("+ Color", proc () =
        edit(proc (d: JsonNode) = discard d.add_color()))
      button(class = "btn", disabled = doc.colors <= 1 or doc.color_used(doc.colors)):
        text "Remove color " & $doc.colors
        proc onclick(ev: Event, v: VNode) = edit(proc (d: JsonNode) = discard d.remove_last_color())
      if doc{"palette"} != nil:
        button_to("Back to the default", proc () =
          edit(proc (d: JsonNode) = d.reset_palette))
    let last_uses = doc.color_uses(doc.colors)
    if doc.colors > 1 and last_uses.len > 0:
      hint("Color " & $doc.colors & " can't go while it's used: by " & last_uses.join(", ") & ".")
