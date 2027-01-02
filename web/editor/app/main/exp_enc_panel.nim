## An expression pedal's panel (its calibration too), and the encoder's. (Part of main.nim, which
## includes it.)

proc knob_target(s: Slot, c: JsonNode, key: string, relative: bool): VNode =
  ## What the encoder moves: a knob on some gear (absolute: the Pedal's own numbers too;
  ## its brightness is the encoder's Brightness use).
  let gid = c{"knob"}{"gear"}.get_str
  proc set_knob(d, c: JsonNode, gid, kid: string) =
    c["turn"] = %"midi"
    c["knob"] = %*{"gear": gid, "part": kid}
  build_html(tdiv):
    tdiv(class = "field"):
      text "Turns"
      part_picker(key, "The encoder", W_KNOB, gid, c{"knob"}{"part"}.get_str,
        proc (id: string) = edit_ctl(s, proc (d, c: JsonNode) = set_knob(d, c, id, d.gear(id).first_use(KNOBS, PU_OWN))),
        proc (v: string) = edit_ctl(s, proc (d, c: JsonNode) = set_knob(d, c, gid, v)), no_memory = relative, use = PU_OWN)

proc cal_pct(raw: int): string = $(raw * 100 div JACK_FULL) & "%"

proc read_cal() =
  if sim == nil or cal_reading or not sim.link_can_calibrate: return
  cal_reading = true
  let s = sim
  s.link_read_cal(proc (c: seq[int]) =
    cal_reading = false
    if s != sim: return
    cal_of = s
    cal_known = c
    redraw())

proc resend_sim_cal() =
  ## A simulator just started: the calibration it had before, back on it.
  for j in 0 ..< MAX_JACKS:
    let (lo, hi) = sim_cal[j]
    if hi > lo and (lo, hi) != (0, JACK_FULL): sim.link_write_cal(j, lo, hi, proc (ok: bool) = discard)

proc exp_calibration(j: int): VNode =
  ## Calibrate…, while a pedal or the simulator runs: rocked heel to toe, then Save.
  if sim != cal_of:                     # (another pedal, or the simulator restarted: read it again)
    cal_known = @[]
    cal_of = nil
    if cal_jack != 0 and sim != nil: cal_jack = 0
  if sim == nil or not sim.link_can_calibrate: return build_html(tdiv())
  if cal_known.len == 0: read_cal()
  let known = cal_known.len >= 2 * j and cal_known[2 * j - 2] >= 0
  let (lo, hi) = if known: (cal_known[2 * j - 2], cal_known[2 * j - 1]) else: (0, JACK_FULL)
  let real = pedal != nil and sim == pedal
  build_html(tdiv(class = "calib")):
    h4:
      text "Calibration"
      info("Measures how far your expression pedal actually moves, so heel down sends the lowest value and toe " &
           "down the highest, even if the pedal doesn't reach its ends. The calibration is saved on the iCap'n, " &
           "not in the rig, because it belongs to the expression pedal that's plugged in.")
    if cal_jack == j:
      let now = sim.link_calibrating(j - 1)
      hint(if real: "Rock the pedal from heel to toe, then click Save." else: "Drag the EXP " & $j & " slider from heel to toe, then click Save.")
      tdiv(class = "calnow"):
        if now.len == 3:
          text "Now " & cal_pct(now[0]) & " · heel " & cal_pct(now[1]) & " to toe " & cal_pct(now[2])
        else: text "Now -"
      let ok = now.len == 3 and valid_calibration(now[1], now[2])
      tdiv:
        button(class = "btn primary", disabled = not ok):
          text "Save"
          proc onclick(ev: Event, n: VNode) =
            let c = sim.link_calibrating(j - 1)
            if c.len < 3 or not valid_calibration(c[1], c[2]): return
            let s = sim
            sim.link_calibrate(j - 1, false)
            cal_jack = 0
            s.link_write_cal(j - 1, c[1], c[2], proc (ok: bool) =
              if not ok or s != sim: return
              if pedal == nil or s != pedal: sim_cal[j - 1] = (c[1], c[2])
              cal_known = @[]
              redraw())
        button_to("Cancel", proc () =
          sim.link_calibrate(j - 1, false)
          cal_jack = 0)
    else:
      hint(if not known: "Reading the calibration…" elif (lo, hi) == (0, JACK_FULL): "Not calibrated, so it uses the full range."
           else: "Heel is at " & cal_pct(lo) & " and toe at " & cal_pct(hi) & ".")
      tdiv:
        button_to("Calibrate…", proc () =
          if cal_jack != 0: sim.link_calibrate(cal_jack - 1, false)
          cal_jack = j
          sim.link_calibrate(j - 1, true))
        if known and (lo, hi) != (0, JACK_FULL):
          button_to("Reset to full range", proc () =
            let s = sim
            s.link_write_cal(j - 1, 0, JACK_FULL, proc (ok: bool) =
              if not ok or s != sim: return
              if pedal == nil or s != pedal: sim_cal[j - 1] = (0, JACK_FULL)
              cal_known = @[]
              redraw()))

proc exp_panel(j: int): VNode =
  let s = exp_slot(j)
  let c = doc.control(s)
  let mode = mode_of(c, true)
  build_html(tdiv(class = "form")):
    tdiv(class = "kind"): text "Expression pedal"
    tdiv(class = "title"): text "Expression pedal " & $j
    let mirrored = c.same_as != nil
    let shown_mode = if mirrored: "mirror" elif mode == "momentary": "states" else: mode
    tdiv(class = "modes"):
      mode_button(s, "continuous", "Continuous", "A pedal: rocking it turns knobs", shown_mode)
      mode_button(s, "toggle", "Switch", "Toe down presses it", (if shown_mode == "states": "toggle" else: shown_mode))
      mirror_button(s, "the expression pedal", mirrored)
    if mirrored: mirror_block(s, "the expression pedal")
    elif mode == "continuous":
      h4: text "Moving it turns"
      exp_knobs(j)
      let first = c{"on"}{"change"}{0}
      let kn = if first == nil: nil else: doc.gear(first{"gear"}.get_str).knob(first{"part"}.get_str)
      range_fields(s, c, kn, "Heel", "toe")
      let r = c{"range"}
      hint(if r == nil: "From heel to toe, each knob moves through its own range."
           else: "Heel down sends " & $r{0}.get_int & ", and toe down sends " & $r{1}.get_int & ".")
      label(class = "field"):
        text "Curve"
        radio(c{"curve"}.get_str("linear"), @[("linear", "Linear"), ("logarithmic", "Logarithmic"),
                                                ("exponential", "Exponential")], "Curve", proc (v: string) =
          edit_ctl(s, proc (d, c: JsonNode) =
            if v == "linear": c.drop "curve" else: c["curve"] = %v))
        info("How the knob follows the pedal.\n\n" &
             "**Linear:** The knob moves evenly from heel to toe.\n\n" &
             "**Logarithmic:** Most of the change comes early, leaving fine control near the toe. Halfway down, " &
             "the knob is at three quarters.\n\n" &
             "**Exponential:** Fine control near the heel, and most of the change near the toe. Halfway down, the " &
             "knob is at one quarter.")
      exp_calibration(j)
    else:
      state_from_block(s, c, "the expression pedal", false)
      state_body(s, c, "exp" & $j, false)
    followers_block(s)

proc enc_use_button(u, title, words: string, on: bool): VNode =
  build_html(button(class = if on: "on" else: "")):
    bold: text title
    small: text words
    proc onclick(ev: Event, v: VNode) =
      if on: return
      picking = nil
      let pg = page_of(ENC_SLOT)
      edit(proc (d: JsonNode) =
        let c = d.ensure_control(ENC_SLOT, pg)
        c.drop "same_as"
        c["turn"] = %u
        if u != "midi":
          c.drop "knob"
          c.drop "range"
        if c.pedal_wide and c{"page"} != nil: d.set_shared(ENC_SLOT, pg, true))   # (the pedal's own job: every page's)

proc enc_panel(): VNode =
  let c = doc.control(ENC_SLOT, page_of(ENC_SLOT))
  # (its own on each page, and another page's set up: nothing here; none at all: it scrolls the log)
  let use = if c == nil and doc.own_on_pages(ENC_SLOT) and doc.has_control(ENC_SLOT): "" else: enc_use(c)
  var uses = @[("midi", "Turns a gear knob", "Turning it turns a knob on your gear"),
               ("scroll", "Scrolls the log", "Turning it scrolls the MIDI log"),
               ("brightness", "Sets the brightness", "Turning it sets the pedal's brightness")]
  if doc.paged or use == "page": uses.add ("page", "Changes the page", "Turning it goes to the next or previous page")
  let mirrored = c.same_as != nil
  let pg = page_of(ENC_SLOT)
  let own = doc.own_on_pages(ENC_SLOT)
  build_html(tdiv(class = "form")):
    if doc.paged:
      tdiv(class = "kind"): text(if own: doc.pages[doc.page_index(pg)].name_of("?") else: "Every page")
    tdiv(class = "title"): text "Encoder"
    if doc.paged:
      label(class = "field"):
        input(`type` = "checkbox", checked = not own, disabled = c.pedal_wide):
          proc onchange(ev: Event, v: VNode) =
            let on = ev.checked_of
            edit(proc (d: JsonNode) = d.set_shared(ENC_SLOT, pg, on))
        text "Global"
        info("When this is on, the encoder does the same thing on every page. Turn it off to give each page its " &
             "own encoder setup.")
      if c.pedal_wide: hint("Scrolling, brightness and changing the page always work on every page.")
      elif own and c == nil: hint("Nothing is set up on this page.")
    h4: text "Turning it"
    tdiv(class = "modes"):
      for (u, t, words) in uses: enc_use_button(u, t, words, use == u and not mirrored and not picking_mirror(ENC_SLOT))
      mirror_button(ENC_SLOT, "the encoder", mirrored)
    if mirrored:
      mirror_block(ENC_SLOT, "the encoder")
      hint("While it mirrors, pressing the encoder does nothing. Holding it opens the pedal's settings.")
      followers_block(ENC_SLOT)
    else:
      if use == "midi":
        let rel = c{"relative"}.get_bool(false)
        knob_target(ENC_SLOT, c, "enc", rel)
        tdiv(class = "modes"):
          button(class = if rel: "" else: "on"):
            bold: text "Absolute"
            small: text "Sends the knob's value, which the pedal remembers"
            proc onclick(ev: Event, v: VNode) =
              edit_ctl(ENC_SLOT, proc (d, c: JsonNode) = c.drop "relative")
          button(class = if rel: "on" else: ""):
            bold: text "Relative"
            small: text "Each click sends up (1) or down (127). The gear keeps the value."
            proc onclick(ev: Event, v: VNode) =
              edit_ctl(ENC_SLOT, proc (d, c: JsonNode) =
                c["relative"] = %true
                c.drop "range")
        let gid = c{"knob"}{"gear"}.get_str
        let kid = c{"knob"}{"part"}.get_str
        let g = doc.gear(gid)
        let kn = g.knob(kid)
        if not rel and kn != nil:
          range_fields(ENC_SLOT, c, kn, "From", "to")
          let lo = c{"range"}{0}.get_int(kn.knob_lo)
          let hi = c{"range"}{1}.get_int(kn.knob_hi)
          let start = part_start(g, kn)
          tdiv(class = "field"):
            text "Initial value"
            num_in(if start != nil: start.get_int else: (lo + hi + 1) div 2, "Initial value", proc (v: int) =
              upd_part(gid, kid, proc (k: JsonNode) = k["start"] = %v), lo, hi)
            info("The value at power-on. This is the " & (if g.is_memory: "number's" else: "knob's") &
                 " own initial value, so changing it here changes it there too.")
      h4: text "Pressing it"
      state_from_block(ENC_SLOT, c, "the encoder", false)
      state_body(ENC_SLOT, c, "enc", false)
      hint("Holding the encoder opens the pedal's settings.")
      followers_block(ENC_SLOT)
