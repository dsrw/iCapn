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
      h3: text "MIDI Teach: " & name
      if rows.len == 0:
        p: text "There is nothing to teach yet. Give this gear a toggle, a list sent by CC, a knob or an action first."
      else:
        p: text "Start MIDI Learn on the gear for a control, then send its message."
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
