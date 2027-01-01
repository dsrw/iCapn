## The steps editor: each step, its conditions, a light's look, Send MIDI's messages. (Part of
## main.nim, which includes it.)

proc light_modes(c: JsonNode, now: string): seq[(string, string)] =
  ## What a switch's light can follow.
  let derived = doc.derived_light(c, light_colors(c))
  if derived != nil:
    let w = doc.light_when(c["on"]["press"][0])        # (what its first step sets: "While Muff is on")
    let watched = if w != nil and w.kind == JObject: doc.cond_text(w) else: ""
    result.add ("first", if derived{"pad"} != nil: "The pad's color"
                         elif watched != "": "While " & watched
                         else: "Following its first step")
  result.add ("down", "While pressed")
  result.add ("cond", "If…")
  if now == "by": result.add ("by", "Depending on…")    # (one from a file: If… turns it into one)
  if now == "pad" or doc.first_pad[0] != "":
    result.add ("pad", if derived != nil and derived{"pad"} != nil: "Another pad's color" else: "A pad's color")
  result.add ("always", "Always")

proc pad_cond_choices(k: string, n: int): (string, seq[(string, string)]) =
  ## What a pad's condition can be (lit, dark, a named color, a color
  ## number), and which it is.
  var shown = if k == "pad_lit": "lit" elif n == 0: "dark" else: "number"
  var opts = @[("lit", "is lit"), ("dark", "is dark")]
  for (_, name, c) in PAD_COLOR_NAMES:
    opts.add ($c, "is " & name)
    if k == "pad_eq" and n == c: shown = $c
  opts.add ("number", "has color number…")
  (shown, opts)

type CondEdit = proc (f: proc (d, x: JsonNode): JsonNode)
  ## Changes a condition: `f` gets it and gives the new one.

proc cond_editor(key: string, x: JsonNode, prompt: string, upd: CondEdit, switch_own = false): VNode =
  ## What a condition checks: "Something is…" (gear, the Pedal too, then any
  ## of its parts with a value, then what it is: on or off, an option, at
  ## least or below a number), a group, or how long it's been held.
  let k = x.cond_kind
  let ck = cond_choice(k)
  var kinds: seq[(string, string)]
  if k == "": kinds.add ("", "Something else")
  for (v, t) in COND_KINDS:
    if v != ck and v == "group" and doc.group_ids.len == 0: continue    # (a rig with groups)
    if v == ck or v != "held" or switch_own: kinds.add (v, t)
  build_html(span(class = "cond")):
    choice(ck, kinds, prompt & ": what it checks", proc (v: string) =
      picking = nil
      if v != "": upd(proc (d, x: JsonNode): JsonNode = new_cond(v, x)))
    case ck
    of "":
      span(class = "hint"): text "A condition the editor doesn't show yet"
    of "held":
      let own = x["held"].kind == JInt
      choice(if own: "own" else: "rig", @[("rig", "the hold time (" & secs_text(doc.hold_ms) & ")"),
                                          ("own", "a time of its own")], prompt & ": how long", proc (v: string) =
        upd(proc (d, x: JsonNode): JsonNode =
          if v == "own": %*{"held": d.hold_ms + 1000} else: %*{"held": true}))
      if own:
        text_in(secs_text(x["held"].get_int), prompt & ": seconds", proc (v: string) =
          let ms = parse_secs(v)
          if ms <= 0: (say("A time in seconds, like 1.5."); redraw())
          else: upd(proc (d, x: JsonNode): JsonNode = %*{"held": ms}), "in secs")
    of "group":
      let tid = x.cond_target
      target_button(key & ":cond", prompt, W_GROUP, "group", tid, proc (tt, id: string) =
        upd(proc (d, x: JsonNode): JsonNode = d.set_cond_target(x, id)))
    else:
      let (gid, pid) = x.cond_subject
      let g = doc.gear(gid)
      target_button(key & ":cond", prompt, W_STATE, "gear", gid, proc (t, id: string) =
        upd(proc (d, x: JsonNode): JsonNode = d.set_cond_target(x, id)),
        part_done = proc (g, p: string) =
          upd(proc (d, x: JsonNode): JsonNode = d.set_cond_part(d.set_cond_target(x, g), p)), part = pid)
      let parts = doc.cond_parts(gid)
      if g != nil and (parts.len >= 2 or g.is_memory or g.find_part(pid) == nil):
        choice(pid, (if g.find_part(pid) == nil: @[("", "Pick one…")] else: @[]) & parts, prompt & ": which",
          proc (v: string) = upd(proc (d, x: JsonNode): JsonNode = d.set_cond_part(x, v)))
      if g != nil and g.find_part(pid) != nil:
        case g.part_kind(pid)
        of TOGGLES:
          choice(k, @[("on", "is on"), ("off", "is off")],
                 prompt & ": is", proc (v: string) =
            upd(proc (d, x: JsonNode): JsonNode = x.set_cond_value(v)))
        of LISTS:
          text "is"
          choice(x["eq"][1].get_str, (if g.list_part(pid).option(x["eq"][1].get_str) == nil: @[("", "Pick an option…")] else: @[]) &
                 option_pairs(g.list_part(pid)), prompt & ": which option", proc (v: string) =
            upd(proc (d, x: JsonNode): JsonNode = x.set_cond_value("option", %v)))
        of KNOBS:
          let kn = g.knob(pid)
          choice(k, @[("at_least", "is at least"), ("below", "is below")], prompt & ": is", proc (v: string) =
            upd(proc (d, x: JsonNode): JsonNode = x.set_cond_value(v)))
          num_in(x.cond_number, prompt & ": the number", proc (n: int) =
            upd(proc (d, x: JsonNode): JsonNode = x.set_cond_value(x.cond_kind, %n)), kn.knob_lo, kn.knob_hi)
          if builtin_unit(gid, pid) != "": text builtin_unit(gid, pid).strip
        of PADS:
          let n = x.cond_number
          let (shown, opts) = pad_cond_choices(k, n)
          choice(shown, opts, prompt & ": is", proc (v: string) =
            upd(proc (d, x: JsonNode): JsonNode =
              case v
              of "lit": x.set_cond_value("pad_lit")
              of "dark": x.set_cond_value("pad_eq", %0)
              of "number": x.set_cond_value("pad_eq", %(if x.cond_kind == "pad_eq" and x.cond_number > 0: x.cond_number else: 1))
              else: x.set_cond_value("pad_eq", %parse_int(v))))
          if shown == "number":
            num_in(n, prompt & ": the color number", proc (v: int) =
              upd(proc (d, x: JsonNode): JsonNode = x.set_cond_value("pad_eq", %v)), 0, 127)
        else: discard

proc steps_editor(at: StepList, owner: string): VNode

proc branch_block(at: StepList, k: int, a: JsonNode, key, owner: string): VNode =
  build_html(tdiv(class = "branch")):
    tdiv(class = "bname"): text doc.branch_name(a, key)
    steps_editor(at.child(k, key), owner)

proc elif_block(at: StepList, k, n: int, here: StepList, x: JsonNode, owner: string, switch_own: bool): VNode =
  ## An If's n-th Else if (`here`: the Else holding it): its condition, ✕, its steps.
  let key = owner & ":" & at.evn & at.path_key & ":" & $k & ":elif" & $n
  build_html(tdiv(class = "branch elif")):
    tdiv(class = "bname"):
      text "Else if"
      cond_editor(key, x{"cond"}, "Else if " & $(n + 1), proc (f: proc (d, x: JsonNode): JsonNode) =
        edit_steps(here, proc (d, xs: JsonNode) = xs[0]["cond"] = f(d, xs[0]{"cond"})), switch_own)
      button(class = "x", title = "Remove this Else if"):
        text "✕"
        proc onclick(ev: Event, v: VNode) =
          picking = nil
          edit_steps(at, proc (d, xs: JsonNode) = xs[k].remove_else_if(n))
    steps_editor(here.child(0, "then"), owner)

proc if_branches(at: StepList, k: int, a: JsonNode, owner: string, switch_own: bool): VNode =
  ## An If's Then, each Else if, "+ Else if", and its Otherwise.
  var links: seq[StepList]                # the Else holding each Else if
  var link = at
  var lk = k
  for _ in a.elifs:
    link = link.hop(lk)
    lk = 0
    links.add link
  let chain = a.elifs
  build_html(tdiv(class = "branches")):
    branch_block(at, k, a, "then", owner)
    for n, x in chain: elif_block(at, k, n, links[n], x, owner, switch_own)
    tdiv:
      button_to("+ Else if", proc () =
        picking = nil
        edit_steps(at, proc (d, xs: JsonNode) = xs[k].add_else_if), "btn small")
    branch_block(link, lk, a.last_link, "else", owner)

proc step_grip(at: StepList, k, n: int, key: string): VNode =
  ## Drag it to move the step; click for Move up / Move down; ↑ ↓ when focused.
  let menu = "step:" & key
  build_html(span(class = "menuwrap")):
    button(class = "grip", title = "Drag to move (or click; ↑ ↓)", `aria-label` = "Move step " & $(k + 1 - at.skip),
           disabled = n - at.skip < 2):
      text "⠿"
      proc onclick(ev: Event, v: VNode) =
        if drag_swallow: return
        open_menu = (if open_menu == menu: "" else: menu)
      proc onkeydown(ev: Event, v: VNode) =
        let kk = $ev.key_of
        if kk == "ArrowUp" and k > at.skip:
          ev.prevent_default()
          move_step(at, k, k - 1)
        elif kk == "ArrowDown" and k < n - 1:
          ev.prevent_default()
          move_step(at, k, k + 1)
    if open_menu == menu:
      tdiv(class = "menu narrow"):
        button(class = "item", disabled = k <= at.skip):
          text "Move up"
          proc onclick(ev: Event, v: VNode) =
            open_menu = ""
            move_step(at, k, k - 1)
        button(class = "item", disabled = k >= n - 1):
          text "Move down"
          proc onclick(ev: Event, v: VNode) =
            open_menu = ""
            move_step(at, k, k + 1)

proc swatch(n, cur, level: int, title: string, pick: proc (n: int)): VNode =
  ## Palette color n, shown at `level`; dimmed, ringed in the color at full
  ## brightness, so you can tell which it is.
  result = build_html(button(class = if n == cur: "swatch on" else: "swatch", title = title & $n)):
    proc onclick(ev: Event, v: VNode) = pick(n)
  discard result.styled("background:" & doc.shade_hex(n, level) &
                        (if level < FULL_LEVEL: ";--full:" & doc.shade_hex(n, FULL_LEVEL) else: ""))

proc swatches(cur, level: int, title: string, pick: proc (n: int)): VNode =
  build_html(tdiv(class = "swatches")):
    for n in 1 .. doc.colors: swatch(n, cur, level, title, pick)

proc timer_choice(cur, prompt: string, pick: proc (id: string)): VNode =
  var xs = @[("", "Pick a timer…")]
  for t in doc.timers: xs.add (t{"id"}.get_str, t.name_of("?") & " (" & secs_text(t{"ms"}.get_int(1000)) & ")")
  xs.add ("+", "+ New timer")
  choice(cur, xs, prompt & ": which timer", proc (v: string) =
    if v == "+":
      var id = ""
      edit(proc (d: JsonNode) = id = d.add_timer())
      pick(id)
      say("Made a timer: set it up in Cap'n's panel.")
    else: pick(v))

proc percent_in(value: int, aria: string, commit_to: proc (v: int), lo = 1): VNode =
  build_html(span(class = "pct")):
    num_in(value, aria, commit_to, lo, 100)
    text "%"

proc value_button(key, prompt: string, v: JsonNode, lo, hi: int, upd: SourceEdit): VNode =
  ## A value's button in a radio group beside a number (or a pick): "From a knob…", then "From" the gear
  ## whose knob or number it is; a click picks it on the left (its knob: `value_details`).
  let on = v.source_kind == "knob"
  let b = v.source_base
  let gid = if on: b["knob"].get_str else: ""
  let g = doc.gear(gid)
  let active = picking != nil and picking.key == key
  proc put(gid, pid: string) =
    upd(proc (d: JsonNode, v: JsonNode): JsonNode =
      let (sc, slo, shi) = v.scaled_of
      with_scale(%*{"knob": gid, "part": pid}, sc, slo, shi))
  build_html(button(class = "pick" & (if on: " on" else: "") & (if active: " picking" else: ""),
                    `data-pk` = key, `aria-pressed` = (if on: "true" else: "false"),
                    title = "Click, then pick on the left the gear whose knob or number it is")):
    text(if g != nil: "From " & g.name_of(gid) else: "From a knob…")
    proc onclick(ev: Event, n: VNode) =
      start_pick(key, "Pick gear with a knob or a number, or + Gear for new gear.", W_KNOB,
                 (if gid == "": @[] else: @[("gear", gid)]), false,
                 proc (t, id: string) = put(id, doc.gear(id).first_part(KNOBS)),
                 part_done = proc (gid, pid: string) = put(gid, pid),
                 part = (if on: b["part"].get_str else: ""))

proc heard_button(v: JsonNode, upd: SourceEdit): VNode =
  ## What came in (a step run by MIDI heard): its note, velocity or channel.
  let on = v.source_kind in ["note", "velocity", "channel"]
  build_html(button(class = if on: "on" else: "", `aria-pressed` = (if on: "true" else: "false"))):
    text "Heard"
    proc onclick(ev: Event, n: VNode) =
      if not on: upd(proc (d: JsonNode, v: JsonNode): JsonNode = new_source("note", nil, d))

proc has_details(v: JsonNode): bool = v.source_kind in ["knob", "note", "velocity", "channel"]
  ## A value, not a number: `value_details` has something to show.

proc value_details(key, prompt: string, v: JsonNode, lo, hi: int, upd: SourceEdit): VNode =
  ## Under a value's radio group: which of the gear's knobs, or what heard; scaled to a range.
  let k = v.source_kind
  let b = v.source_base
  let (sc, slo, shi) = v.scaled_of
  proc rebase(nb: JsonNode) =
    upd(proc (d: JsonNode, v: JsonNode): JsonNode =
      let (sc, lo, hi) = v.scaled_of
      with_scale(nb, sc, lo, hi))
  build_html(tdiv(class = "lsmore")):
    if k == "knob":
      let gid = b["knob"].get_str
      let g = doc.gear(gid)
      let pid = b["part"].get_str
      if part_choice_shown(g, KNOBS, PU_READ, pid):
        let here = g.find_in(KNOBS, pid)
        choice(pid, (if here == nil: @[("", "Pick one…")] else: @[]) & g.part_pairs(KNOBS, PU_READ),
               prompt & ": which", proc (x: string) = rebase(%*{"knob": gid, "part": x}))
    else:
      choice(k, SOURCE_KINDS.filter_it(it[0] in ["note", "velocity", "channel"]), prompt & ": heard", proc (x: string) = rebase(new_source(x, nil, doc)))
    label(class = "scaled"):
      input(`type` = "checkbox", checked = sc):
        proc onchange(ev: Event, n: VNode) =
          let on = ev.checked_of
          upd(proc (d: JsonNode, v: JsonNode): JsonNode = with_scale(v.source_base, on, lo, hi))
      text "scaled to"
    if sc:
      num_in(slo, prompt & ": scaled from", proc (n: int) =
        upd(proc (d: JsonNode, v: JsonNode): JsonNode = with_scale(v.source_base, true, n, shi)), -127, 127)
      text "–"
      num_in(shi, prompt & ": scaled to", proc (n: int) =
        upd(proc (d: JsonNode, v: JsonNode): JsonNode = with_scale(v.source_base, true, slo, n)), -127, 127)

proc light_step(key, prompt: string, a: JsonNode, heard: bool, upd: proc (f: proc (d, x: JsonNode))): VNode =
  ## Set an LED: which switch (picked on the left, or a value), its color (one of the palette's,
  ## off, or a value: a palette number), how bright (a number, or a value). Each a radio group.
  let c = a{"color"}
  let ckind = if c.kind == JInt: "color" elif c.kind == JString: "off" else: "from"
  let level = a{"level"}
  let lvv = if level == nil: %FULL_LEVEL else: level
  let lv = if level == nil: FULL_LEVEL elif level.kind == JInt: level.get_int else: FULL_LEVEL
  let sw = a{"switch"}
  let sw_plain = sw.source_kind == "number"
  let skey = key & ":sw"
  let swn = if sw_plain: clamp(sw.source_base.get_int, 1, drawn.switches) else: 0
  let sw_words = if sw_plain: slot_name(sw_slot(swn)) else: "A switch…"
  proc set_sw(f: proc (d, v: JsonNode): JsonNode) = upd(proc (d, x: JsonNode) = x["switch"] = f(d, x{"switch"}))
  proc set_col(f: proc (d, v: JsonNode): JsonNode) =
    upd(proc (d, x: JsonNode) = x["color"]["palette"] = f(d, x["color"]["palette"]))
  proc set_lv(f: proc (d, v: JsonNode): JsonNode) =
    upd(proc (d, x: JsonNode) =
      let n = f(d, (if x{"level"} == nil: %FULL_LEVEL else: x["level"]))
      if n.kind == JInt and n.get_int == FULL_LEVEL: x.drop "level" else: x["level"] = n)
  let sw_active = picking != nil and picking.key == skey
  build_html(tdiv(class = "lightstep")):
    tdiv(class = "lsrow"):
      span(class = "lslab"): text "Switch"
      tdiv(class = "seg", role = "group", `aria-label` = prompt & ": switch"):
        button(class = "pick swpick" & (if sw_plain: " on" else: "") & (if sw_active: " picking" else: ""),
               `data-pk` = skey, `aria-pressed` = (if sw_plain: "true" else: "false"),
               title = "Click, then pick a footswitch on the left"):
          text sw_words
          proc onclick(ev: Event, n: VNode) =
            start_pick(skey, "Pick the footswitch whose LED it sets.", W_NONE,
                       (if sw_plain: @[("switch", $swn)] else: @[]), false,
                       proc (t, id: string) = set_sw(proc (d, v: JsonNode): JsonNode = %parse_int(id)),
                       ctl_ok = proc (t, id: string): string =
                         (if t == "switch": "" else: "pick a footswitch"),
                       ctl_words = "Its LED isn't one a step sets")
        value_button(key & ":swv", prompt & ": switch", sw, 1, drawn.switches, set_sw)
        if heard: heard_button(sw, set_sw)
    if has_details(sw): value_details(key & ":swv", prompt & ": switch", sw, 1, drawn.switches, set_sw)
    tdiv(class = "lsrow"):
      span(class = "lslab"): text "Color"
      tdiv(class = "seg", role = "group", `aria-label` = prompt & ": color"):
        for (v, t) in [("color", "A color"), ("off", "Off")]:
          let v = v
          button(class = if ckind == v: "on" else: "", `aria-pressed` = (if ckind == v: "true" else: "false")):
            text t
            proc onclick(ev: Event, n: VNode) =
              if ckind != v:
                upd(proc (d, x: JsonNode) = x["color"] = (if v == "off": %"off" else: %DEFAULT_LIT))
        value_button(key & ":col", prompt & ": color number",
                     (if ckind == "from": c["palette"] else: %1), 1, doc.colors,
                     proc (f: proc (d, v: JsonNode): JsonNode) =
                       upd(proc (d, x: JsonNode) =
                         let was = if x["color"].kind == JObject: x["color"]["palette"] else: %1
                         x["color"] = %*{"palette": f(d, was)}))
    if ckind == "color":
      tdiv(class = "swatches-row"):
        swatches(c.get_int, lv, "Color ", proc (n: int) = upd(proc (d, x: JsonNode) = x["color"] = %n))
    elif ckind == "from":
      value_details(key & ":col", prompt & ": color number", c["palette"], 1, doc.colors, set_col)
    if ckind != "off":
      tdiv(class = "lsrow"):
        span(class = "lslab"): text "Brightness"
        tdiv(class = "seg", role = "group", `aria-label` = prompt & ": brightness"):
          if lvv.kind == JInt:
            span(class = "segnum on"):
              num_in(lv, prompt & ": brightness", proc (n: int) = set_lv(proc (d, v: JsonNode): JsonNode = %n), 0, 100, unit = "%")
          else:
            button(`aria-pressed` = "false"):
              text "A number"
              proc onclick(ev: Event, n: VNode) = set_lv(proc (d, v: JsonNode): JsonNode = %FULL_LEVEL)
          value_button(key & ":lv", prompt & ": brightness", lvv, 0, 100, set_lv)
          if heard: heard_button(lvv, set_lv)
      if has_details(lvv): value_details(key & ":lv", prompt & ": brightness", lvv, 0, 100, set_lv)

proc value_words(r: JsonNode): string =
  ## Where an option comes from, for "the option Loop mode holds", "the
  ## page the pedal is on".
  if r.is_read("option") and is_builtin_part(r["option"].get_str, r["part"].get_str): "the page the pedal is on"
  elif r.is_read("option"): "the option " & doc.ref_text(r["option"].get_str, r["part"].get_str) & " holds"
  else: "a value"

# --- messages a Send MIDI step sends, as gear's ({"cc": n, "value": v}, {"pc": n}, {"note": n, "velocity": v}, {"note_off": n})

proc msg_kind(m: JsonNode): string =
  for k in ["cc", "pc", "note", "note_off"]:
    if m{k} != nil: return k
  "cc"

proc msg_of(kind: string, number, value: int): JsonNode =
  case kind
  of "pc": %*{"pc": number}
  of "note": %*{"note": number, "velocity": value}
  of "note_off": %*{"note_off": number}
  else: %*{"cc": number, "value": value}

type MsgsEdit = proc (f: proc (ms: JsonNode))
  ## Changes a list of messages in place.

proc msg_row(ms: JsonNode, n: int, aria: string, upd: MsgsEdit): VNode =
  ## One message: its kind, number and value; ✕ (one of several).
  let m = ms[n]
  let kind = m.msg_kind
  let number = m{kind}.get_int
  let value = if kind == "note": m{"velocity"}.get_int(127) else: m{"value"}.get_int(127)
  let many = ms.len > 1
  proc put(k: string, num, val: int) =
    upd(proc (ms: JsonNode) =
      var x = msg_of(k, num, val)
      if ms[n]{"channel"} != nil: x["channel"] = ms[n]["channel"]
      ms.elems[n] = x)
  build_html(tdiv(class = "step msg")):
    choice(kind, @[("cc", "CC"), ("pc", "Program Change"), ("note", "Note on"), ("note_off", "Note off")], aria, proc (v: string) =
      put(v, number, if v == "note": 100 else: 127))
    num_in(number, aria & (if kind == "pc": ": program" elif kind in ["note", "note_off"]: ": note" else: ": CC"), proc (v: int) =
      put(kind, v, value))
    if kind in ["cc", "note"]:
      text(if kind == "note": "velocity" else: "value")
      num_in(value, aria & ": value", proc (v: int) = put(kind, number, v))
    span(class = "grow")
    if many:
      button(class = "x", title = "Remove this message"):
        text "✕"
        proc onclick(ev: Event, v: VNode) = upd(proc (ms: JsonNode) = ms.elems.delete n)

proc msgs_editor(ms: JsonNode, aria: string, upd: MsgsEdit): VNode =
  ## A list of messages (a Send MIDI step's), each a row; + Message.
  build_html(tdiv(class = "msgs")):
    for n in 0 ..< ms.len: msg_row(ms, n, aria & (if ms.len > 1: " " & $(n + 1) else: ""), upd)
    button_to("+ Message", proc () =
      upd(proc (ms: JsonNode) =
        let last = if ms.len > 0: ms[^1] else: %*{"cc": 19}
        ms.add(if last{"cc"} != nil: %*{"cc": last["cc"].get_int + 1, "value": 127} else: last.copy)), "btn small")

proc open_making(a: JsonNode) =
  ## Make it an action… for this Send MIDI step: unnamed (Action n, unless typed), on the
  ## likeliest gear (the one whose part's steps hold it, else the one on its channel), the
  ## others sending the same all ticked.
  let k = doc.send_index(a)
  if k < 0: return
  let s = doc.send_steps[k]
  let gs = doc.action_gear_for(s)
  let others = doc.same_sends(k)
  making = Making(k: k, gid: (if gs.len > 0: gs[0] else: ""), others: others, picked: others)

proc send_more(a: JsonNode, key: string): VNode =
  ## A Send MIDI step's ⋯: Make it an action….
  let menu = "send:" & key
  let k = doc.send_index(a)
  let ok = k >= 0 and doc.send_steps[k].can_make_action
  build_html(span(class = "menuwrap")):
    button(class = "btn small more" & (if open_menu == menu: " on" else: ""), title = "More"):
      text "⋯"
      proc onclick(ev: Event, v: VNode) = open_menu = (if open_menu == menu: "" else: menu)
    if open_menu == menu:
      tdiv(class = "menu narrow"):
        button(class = "item", disabled = not ok,
               title = (if ok: "Its messages become a gear's action, which this step Triggers"
                        else: "It needs a channel, and messages of plain numbers")):
          text "Make it an action…"
          proc onclick(ev: Event, v: VNode) =
            open_menu = ""
            open_making(a)

proc msg_words(m: JsonNode): string =
  ## A message as words: "CC 115 at 127", "Program change 3", "Note on 60 at 100", "Note off 60".
  case m.msg_kind
  of "pc": "Program change " & $m["pc"].get_int
  of "note": "Note on " & $m["note"].get_int & " at " & $m{"velocity"}.get_int(127)
  of "note_off": "Note off " & $m["note_off"].get_int
  else: "CC " & $m{"cc"}.get_int & " at " & $m{"value"}.get_int(127)

proc send_place(s: SendAt): string =
  ## Where a Send MIDI step is, as the Problems list says it: "Footswitch 3 · DLY, When let go, step 1".
  let (sel, _) = problem_sel(Problem(what: s.what))
  (if sel.t != "": sel_label(sel) else: s.what) & ", " & s.words

proc making_view(): VNode =
  let m = making
  let xs = doc.send_steps
  if m.k notin 0 ..< xs.len:
    making = nil
    return build_html(span())
  let s = xs[m.k]
  let ch = s.channel
  let gs = doc.action_gear_for(s)
  var opts: seq[(string, string)]
  if m.gid == "": opts.add ("", "Pick gear…")
  for id in doc.own_gear_ids:
    let c = doc.gear(id){"channel"}.get_int(1)
    opts.add (id, doc.gear(id).name_of(id) & " (channel " & $c & ")")
  opts.add (NEW_GEAR, "+ New gear on channel " & $ch)
  let shown = if m.name.strip != "": m.name.strip
              elif m.gid notin ["", NEW_GEAR]: "Action " & $(doc.gear(m.gid).parts(ACTIONS).len + 1) else: "Action 1"
  build_html(tdiv(class = "scrim")):
    tdiv(class = "dialog change making", role = "dialog", `aria-modal` = "true", `aria-label` = "Make it an action"):
      h3: text "Make it an action"
      p: text "What it sends (" & s.step["midi"].get_elems.map_it(it.msg_words).join(", ") & ", on channel " & $ch &
              ") becomes a named action of a gear's, and the step Triggers it."
      label(class = "field"):
        text "Name"
        input(class = "in", value = m.name, placeholder = shown, `aria-label` = "The action's name"):
          proc oninput(ev: Event, n: VNode) = m.name = $ev.value_of
      label(class = "field"):
        text "On"
        choice(m.gid, opts, "The gear it belongs to", proc (v: string) = m.gid = v)
      if gs.len == 0:
        p(class = "hint"): text "No gear is on channel " & $ch & ": the action still sends on " & $ch & "."
      elif m.gid notin ["", NEW_GEAR] and doc.gear(m.gid){"channel"}.get_int(1) != ch:
        p(class = "hint"): text "That gear is on channel " & $doc.gear(m.gid){"channel"}.get_int(1) &
                                ": the action sends on " & $ch & ", as the step did."
      if m.others.len > 0:
        h6: text "These send the same, on channel " & $ch & ", and Trigger it too:"
        tdiv(class = "uitems"):
          for n in m.others:
            let x = n
            label(class = "uitem"):
              input(`type` = "checkbox", checked = x in m.picked):
                proc onchange(ev: Event, v: VNode) =
                  if ev.checked_of:
                    if x notin m.picked: m.picked.add x
                  else: m.picked.keep_it_if(it != x)
              span: text send_place(xs[x])
      p(class = "hint"): text "To send on let go, set the action's Held afterwards."
      tdiv(class = "choices row"):
        button(class = "btn"):
          text "Cancel"
          proc onclick(ev: Event, v: VNode) = making = nil
        button(class = "btn primary", disabled = m.gid == ""):
          text "Make it an action"
          proc onclick(ev: Event, v: VNode) =
            let (k, gid0, name, picked) = (m.k, m.gid, m.name, m.picked)
            making = nil
            var gid = gid0
            var aid = ""
            edit(proc (d: JsonNode) =                  # (one edit: one Undo takes all of it back)
              if gid == NEW_GEAR:
                gid = d.add_gear()
                d.gear(gid)["channel"] = %ch
              aid = d.make_action(k, gid, name, picked))
            if aid != "":
              let n = 1 + picked.len
              say(doc.gear(gid).name_of(gid) & " has the action " & doc.gear(gid).find_part(aid).name_of(aid) & ": " &
                  (if n == 1: "the step Triggers it." else: $n & " steps Trigger it."), undo)
    proc onclick(ev: Event, n: VNode) =
      if ev.on_self: making = nil

proc channel_choices(own: int, a: JsonNode): seq[(string, string)] =
  ## A Send MIDI step's channels: its gear's (in a part's own steps), 1..16.
  if own > 0: result.add ("", "its gear's channel (" & $own & ")")
  elif a{"channel"} == nil: result.add ("", "Pick a channel…")
  for n in 1 .. 16: result.add ($n, "channel " & $n)

const
  TAP_TEMPO_WORDS = "Sets the rig's tempo from the time between presses: the average of the last four, " &
    "and a pause of 2 seconds starts the count again. To tap a delay's or a looper's tempo as well, put its " &
    "own tap step beside this one. While a MIDI clock comes in, the clock has the tempo. A switch with this " &
    "step blinks with the tempo (its LED's Blink with tempo)."
  TRANSPORT_WORDS = "Sends MIDI Start, Stop or Continue on every port (real-time messages: no channel), " &
    "to start, stop or carry on a drum machine, looper or DAW that follows MIDI clock. Start goes from the " &
    "top, Continue from where it stopped. The pedal never sends these by itself."

proc step_row(at: StepList, k, n, list: int, a: JsonNode, owner: string): VNode =
  let kind = doc.shown_kind(a)                 # (a two-state switch's pick: its Turn on, …)
  let switch_toggle = kind != a.step_kind
  let key = owner & ":" & at.evn & at.path_key & ":" & $k
  let prompt = (if at.path.len > 0: "That step" else: "Step " & $(k + 1 - at.skip))
  let heard = at.root.starts_with("hears:")
  let switch_own = at.root == "" and at.s.kind == "switch"
  proc upd(f: proc (d, x: JsonNode)) =
    edit_steps(at, proc (d, xs: JsonNode) = f(d, xs[k]))
  let (sg, sp) = a.subject
  result = build_html(tdiv(class = "step", `data-drag` = "step", `data-list` = $list, `data-k` = $k)):
    step_grip(at, k, n, key)
    if kind == "":
      span(class = "hint"): text "A step the editor doesn't show yet (" & a{"op"}.get_str("?") & ")"
    else:
      choice(kind, step_kinds(kind, at.depth), "Step " & $(k + 1 - at.skip), proc (v: string) =
        picking = nil
        let own = doc.own_channel(at.root)
        edit_steps(at, proc (d, xs: JsonNode) =
          xs.elems[k] = if v == "send": d.new_send(own) else: d.new_step_from(v, xs[k])))
      case kind
      of "if":
        cond_editor(key, a{"cond"}, prompt, proc (f: proc (d, x: JsonNode): JsonNode) =
          upd(proc (d, x: JsonNode) = x["cond"] = f(d, x{"cond"})), switch_own)
      of "apply", "clear", "store":
        let named = a{"group"} != nil and a["group"].kind == JObject
        choice(if named: "named" else: "fixed", @[("fixed", "a group"), ("named", "the group a list names")],
               prompt & ": which group", proc (v: string) =
          upd(proc (d, x: JsonNode) =
            if v == "named":
              var (g, p) = ("", "")
              for c in d.states_with:                      # a switch's states naming groups, first
                if c["states"].get_elems.any_it(it{"group"} != nil): (g, p) = (PEDAL_ID, states_list_id(c))
              x["group"] = %*{"option": g, "part": p}
            else: x.drop "group"))
        if named:
          let r = a["group"]
          part_picker(key, prompt, W_OPTIONS, r{"option"}.get_str, r{"part"}.get_str,
            proc (id: string) = upd(proc (d, x: JsonNode) =
              x["group"] = %*{"option": id, "part": d.gear(id).first_part(LISTS)}),
            proc (v: string) = upd(proc (d, x: JsonNode) = x["group"]["part"] = %v))
        else:
          target_button(key, prompt, W_GROUP, "group", a{"group"}.get_str, proc (tt, id: string) =
            upd(proc (d, x: JsonNode) = d.set_step_target(x, id)))
      of "light":
        light_step(key, prompt, a, heard, upd)
      of "clear_lights":
        let one = a{"switch"} != nil
        choice(if one: "one" else: "all", @[("all", "all of them"), ("one", "one switch's")], prompt & ": which",
          proc (v: string) =
            upd(proc (d, x: JsonNode) =
              if v == "one": x["switch"] = %1 else: x.drop "switch"))
        if one:
          source_editor(key & ":sw", prompt & ": switch", a["switch"], nil, heard, 1, drawn.switches,
            proc (f: proc (d, v: JsonNode): JsonNode) = upd(proc (d, x: JsonNode) = x["switch"] = f(d, x{"switch"})))
      of "tap_tempo":
        info(TAP_TEMPO_WORDS)
      of "transport":
        choice(a{"message"}.get_str("start"), @[("start", "Start"), ("stop", "Stop"), ("continue", "Continue")],
               prompt & ": which", proc (v: string) = upd(proc (d, x: JsonNode) = x["message"] = %v))
        info(TRANSPORT_WORDS)
      of "start", "stop":
        timer_choice(a{"timer"}.get_str, prompt, proc (id: string) =
          upd(proc (d, x: JsonNode) = x["timer"] = %id))
      of "page", "next_page", "prev_page":
        let whose = doc.page_whose(sg)    # (whose pages: the pedal's, a controller's; shown with more than one)
        if whose.len > 1:
          choice(sg, whose, prompt & ": whose pages", proc (v: string) =
            upd(proc (d, x: JsonNode) =
              x["gear"] = %v
              if x.step_kind == "pick": x["option"] = %d.first_option(v, PEDAL_PAGE)))
        if kind == "page":
          let l = doc.gear(sg).list_part(PEDAL_PAGE)
          if l != nil:
            choice(a{"option"}.get_str, (if l.option(a{"option"}.get_str) == nil: @[("", "Pick a page…")] else: @[]) &
                   option_pairs(l), prompt & ": which page", proc (v: string) =
              upd(proc (d, x: JsonNode) = x["option"] = %v))
      of "send":
        text "on"
        choice((if a{"channel"} == nil: "" else: $a["channel"].get_int), channel_choices(doc.own_channel(at.root), a),
               prompt & ": channel", proc (v: string) =
          upd(proc (d, x: JsonNode) =
            if v == "": x.drop "channel" else: x["channel"] = %parse_int(v)))
      elif switch_toggle:                      # a switch with two states, turned on and off
        let c = doc.states_control(sp)
        target_button(key, prompt, W_ONOFF, "gear", sg, proc (t, id: string) =
          upd(proc (d, x: JsonNode) = d.set_step_on(x, id, "")), use = PU_SET,
          part_done = proc (gid, pid: string) = upd(proc (d, x: JsonNode) = d.set_step_on(x, gid, pid)),
          shown = doc.states_list_name(c))
      else:
        part_picker(key, prompt, want(kind), sg, sp,
          proc (id: string) = upd(proc (d, x: JsonNode) = d.set_step_target(x, id)),
          proc (v: string) = upd(proc (d, x: JsonNode) = d.set_step_part(x, v)), use = step_use(kind),
          both_done = proc (gid, pid: string) = upd(proc (d, x: JsonNode) = d.set_step_on(x, gid, pid)))
        let g = doc.gear(sg)
        case kind
        of "pick":
          let l = g.list_part(sp)
          if a{"option"} != nil and a["option"].kind == JObject:
            span(class = "hint"): text value_words(a["option"])
          elif l != nil:
            choice(a{"option"}.get_str, (if l.option(a{"option"}.get_str) == nil: @[("", "Pick an option…")] else: @[]) &
                   option_pairs(l), prompt & ": which option", proc (v: string) =
              upd(proc (d, x: JsonNode) = x["option"] = %v))
        of "set":
          let kn = g.knob(sp)
          if kn != nil:
            text "to"
            source_editor(key & ":v", prompt, a{"value"}, %*{"knob": sg, "part": sp}, heard, kn.knob_lo, kn.knob_hi,
              proc (f: proc (d, v: JsonNode): JsonNode) = upd(proc (d, x: JsonNode) = x["value"] = f(d, x{"value"})))
            if builtin_unit(sg, sp) != "" and a{"value"}.kind == JInt: text builtin_unit(sg, sp).strip
        of "sweep":
          let kn = g.knob(sp)
          if kn != nil:
            text "to"
            num_in(a{"to"}.get_int(kn.knob_hi), prompt & ": to", proc (v: int) =
              upd(proc (d, x: JsonNode) = x["to"] = %v), kn.knob_lo, kn.knob_hi)
            text "over"
            num_in(a{"ms"}.get_int(1000), prompt & ": milliseconds", proc (v: int) =
              upd(proc (d, x: JsonNode) = x["ms"] = %v), 1, SWEEP_MS_MAX)
            text "ms"
            label(class = "field"):
              input(`type` = "checkbox", checked = a{"back"}.get_bool(false)):
                proc onchange(ev: Event, v: VNode) =
                  let on = ev.checked_of
                  upd(proc (d, x: JsonNode) =
                    if on: x["back"] = %true else: x.drop "back")
              text "and back"
            info("Moves the knob smoothly from where it is now to this value over the time given; with " &
                 "and back, back again over as long. A wah or a volume swell without rocking a pedal. It " &
                 "sends the knob's CC as the value changes, every 10 ms at most. Moving an expression pedal " &
                 "that turns this knob stops the sweep where it is.")
        else: discard
    if kind == "send": send_more(a, key)
    button(class = "x", title = "Remove this step"):
      text "✕"
      proc onclick(ev: Event, v: VNode) =
        picking = nil
        edit_steps(at, proc (d, xs: JsonNode) = xs.elems.delete k)
    if kind == "send":
      msgs_editor(a["midi"], prompt & ": message", proc (f: proc (ms: JsonNode)) =
        upd(proc (d, x: JsonNode) = f(x["midi"])))
    if kind == "if":
      if_branches(at, k, a, owner, switch_own)

proc first_step_kind(root: string): string =
  ## A new step's kind: Turn on in a state's or an option's When chosen (what choosing it sets, the
  ## same whatever was before); Toggle elsewhere (a press flips it, press by press).
  if root.starts_with("do:"): "on" else: "toggle"

proc steps_editor(at: StepList, owner: string): VNode =
  let c = if at.root != "": nil else: doc.control(at.s, page_of(at.s))
  let root = if at.root != "": doc.read_doc_steps(at.root) else: c.read_steps(at.evn)
  let xs = read_nested(root, at.path).get_elems
  drag_lists.add at
  let list = drag_lists.len - 1
  build_html(tdiv):
    tdiv(class = "steps"):
      if xs.len <= at.skip: hint(if at.path.len > 0: "Nothing." elif at.skip > 0: "Nothing else yet." else: "Does nothing yet.")
      for k, a in xs:
        if k >= at.skip: step_row(at, k, xs.len, list, a, owner)
    tdiv(class = "addstep"):
      button_to("+ Add a step", proc () =
        edit_steps(at, proc (d, xs: JsonNode) =
          xs.add new_step(first_step_kind(at.root))), if at.path.len > 0: "btn small" else: "btn")

const OFF_CHOICES = ["rig", "off", "level", "other"]

proc look_editor(k: Look, what: string, commit: proc (k: Look), with_off = true, lit = true,
                 off_label = "Dim level"): VNode =
  ## A light's color, how bright it is on (without `lit`, neither), and (with `with_off`)
  ## off: the rig's off brightness, 0%, its own, or another color.
  let rig = doc.rig_off_level
  let (uc, ul) = doc.off_shade(k)
  build_html(tdiv(class = "light")):
    if lit:
      span: text "Color"
      swatches(k.color, FULL_LEVEL, "Color ", proc (n: int) =
        var x = k
        x.color = n
        commit(x))
      span: text "On brightness"
      tdiv(class = "lit-when"):
        percent_in(k.level, what & " on brightness", proc (v: int) =
          var x = k
          x.level = v
          commit(x))
    if with_off:
      span: text off_label
      tdiv(class = "lit-when"):
        let sw = build_html(italic(class = "pswatch", title = "Off"))
        discard sw.styled("background:" & doc.shade_hex(uc, ul) &
                          (if ul < FULL_LEVEL and ul > 0: ";--full:" & doc.shade_hex(uc, FULL_LEVEL) else: ""))
        sw
        choice(OFF_CHOICES[ord(k.off_look)],
               @[("rig", "The rig's (" & $rig & "%)"), ("off", "0%"), ("level", "Set…"),
                 ("other", "Another color")], what & " dim level", proc (v: string) =
          var x = k
          x.off_look = OffLook(OFF_CHOICES.find(v))
          if x.off_look == OL_LEVEL: x.off_level = (if k.off_level >= 0: k.off_level else: rig)
          if x.off_look == OL_OTHER and x.off_color <= 0:
            x.off_color = if k.color == 1: min(2, doc.colors) else: 1
          commit(x))
        if k.off_look in {OL_LEVEL, OL_OTHER}:
          percent_in(ul, what & " dim level, set", proc (v: int) =
            var x = k
            x.off_level = v
            commit(x), lo = 0)
      if k.off_look == OL_OTHER:
        span()
        swatches(k.off_color, ul, "Off color ", proc (n: int) =
          var x = k
          x.off_color = n
          commit(x))
