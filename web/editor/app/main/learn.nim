## MIDI learn: the gear's messages, each sent by the pedal for the gear to learn. (Part of
## main.nim, which includes it.)

# --- MIDI learn: the gear's messages, each sent by the pedal for the gear to learn -----------

proc learn_list_of(id: string): seq[LearnRow] =
  ## The gear's messages, as the pedal's MIDI learn has them (its indices).
  var name = doc.gear(id).name_of(id)
  if name.len > 24: name = name[0 ..< 24]
  for r in learn_rows(doc):
    if r.gear == name: result.add r

proc learn_stop() =
  ## Leave stepping through: the pedal shows what it did before.
  if learn_timer != 0: clear_timeout(learn_timer)
  learn_timer = 0
  if learn_step >= 0 and sim != nil: sim.link_release()     # its screen home, unlocked
  learn_step = -1

proc learn_close() =
  learn_stop()
  learn_sent = @[]
  learn_gear = ""
  redraw()

proc learn_show(rows: seq[LearnRow], sent = false) =
  ## Stepping through: the pedal shows the row up.
  if sim != nil and learn_step in 0 ..< rows.len:
    sim.link_show("learn", if sent: "sent" else: "", rows[learn_step].index)

proc learn_go(k: int) =
  ## Stepping through: to row `k` (past the end: done).
  let rows = learn_list_of(learn_gear)
  if learn_timer != 0: clear_timeout(learn_timer)
  learn_timer = 0
  learn_step = clamp(k, 0, rows.len)
  learn_show(rows)
  redraw()

proc learn_send(k: int) =
  ## Send row `k`'s messages from the pedal (or the simulated one).
  let rows = learn_list_of(learn_gear)
  if k notin 0 ..< rows.len or sim == nil: return
  sim.link_send_midi(rows[k].msgs)
  if k notin learn_sent: learn_sent.add k
  if learn_step >= 0:
    learn_step = k
    learn_show(rows, sent = true)
    if learn_timer != 0: clear_timeout(learn_timer)
    learn_timer = set_timeout(proc () =
      learn_timer = 0
      if learn_step == k: learn_go(k + 1), 1200)
  redraw()

proc learn_send_button(k: int): VNode =
  ## (Its own proc: a closure made in a loop would send the last row.)
  build_html(button(class = "btn")):
    text "Send"
    proc onclick(ev: Event, v: VNode) = learn_send(k)

proc learn_view(): VNode =
  let rows = learn_list_of(learn_gear)
  let name = doc.gear(learn_gear).name_of(learn_gear)
  let stepping = learn_step >= 0
  build_html(tdiv(class = "scrim")):
    tdiv(class = "dialog learn", role = "dialog", `aria-modal` = "true"):
      h3: text "MIDI Learn: " & name
      if rows.len == 0:
        p: text "Nothing to learn yet: give it an on and off, options sent by CC, a knob or an action."
      else:
        p: text "Start MIDI learn on the gear for a control, then send its message."
        tdiv(class = "rows"):
          table(class = "t"):
            for k, r in rows:
              tr(class = if stepping and k == learn_step: "up" else: ""):
                td: text r.part
                td(class = "msg", title = r.detail): text r.text
                td(class = "c"):
                  if k in learn_sent: span(class = "sent"): text "Sent ✓"
                td(class = "c"):
                  if not stepping: learn_send_button(k)
        if stepping:
          if learn_step >= rows.len: p: text "That was the last one."
          tdiv(class = "walk"):
            button_to("Back", proc () = learn_go(learn_step - 1))
            if learn_step < rows.len:
              button_to("Send", proc () = learn_send(learn_step), "btn primary")
              button_to("Skip", proc () = learn_go(learn_step + 1))
            button_to("Done", proc () = (learn_stop(); redraw()))
        else:
          tdiv(class = "walk"):
            button_to("Step through on the pedal", proc () = learn_go(0), "btn primary")
        p(class = "small"): text(
          (if pedal != nil and sim == pedal: "The pedal sends them" else: "No pedal connected: the simulator sends them") &
          ", on " & name & "'s channel.")
      button(class = "btn link"):
        text "Close"
        proc onclick(ev: Event, v: VNode) = learn_close()

proc pedal_controls(): VNode =
  ## The header's Connect, or the pedal connected (or coming back) and Disconnect.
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
      redraw(), r.lo, r.hi)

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
