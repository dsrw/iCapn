## The left: the drawing of the pedal, its controllers and gear, and their pages. (Part of
## main.nim, which includes it.)

# --- the left: what you have ------------------------------------------------------------------------

proc knob_angle(v: int): string = $(-135 + 270 * v div 127) & "deg"

proc knob_icon(v: int, name: string): VNode =
  result = build_html(italic(class = if v < 0: "kn unk" else: "kn",
                       title = name & (if v < 0: ": not sent yet" else: ": " & $v)))
  discard result.styled("--a:" & (if v < 0: "0deg" else: knob_angle(v)))

const CHIP_TOGGLES = 6    ## LEDs a chip shows; more are "+n"
const CHIP_LISTS = 3

proc led_icon(on: bool, name: string): VNode =
  build_html(italic(class = if on: "led on" else: "led", title = name & (if on: ": on" else: ": off")))

proc stop_click(ev: Event) {.importjs: "((e) => { e.stopPropagation(); e.preventDefault(); })(#)".}

proc rig_click(ev: Event): tuple[press, select: bool] =
  ## What a click on a group or gear does: in Play it applies the group or
  ## flips the gear (⌘-click, Ctrl elsewhere: selects it instead); otherwise
  ## it selects it (⌘-click, or ⌥-click (Alt): applies or flips instead).
  click_does(if quiet(): CLICK_PLAY else: CLICK_EDIT, ev.meta_key, ev.ctrl_key, ev.alt_key, mac)

proc flips(g: JsonNode): bool = g.toggles.len == 1
  ## Gear a click flips: one on/off part (with more, which? Nothing).

proc pedal_do(toggle: bool, id: string) =
  ## On the pedal: apply group `id`, or flip memory `id` (SysEx DO), as a step would.
  if sim == nil or (sim == pedal and not pedal_ready): return
  let s = sim
  s.link_do(toggle, cstring(id), proc (ok: bool) =
    if s != sim or ok: return
    let l = if pedal != nil: pedal_live else: sim_live
    if l.coming: say("The pedal doesn't have that yet: a moment.")
    else: oops("The pedal couldn't do that (see ⚠).")
    redraw())

proc apply_group_live(id: string) = pedal_do(false, id)

proc flip_gear(id: string) =
  ## Its one on/off part, the other way. A footswitch the pedal runs by itself
  ## (a standard one) is the only thing that can: it's pressed.
  let g = doc.gear(id)
  if not g.flips: return
  let part = g.toggles[0].part_id
  let i = doc.standard_switch(id, part)
  if i in 1 .. drawn.switches:
    press(i, true)
    discard set_timeout(proc () = press(i, false), 80)
  else: pedal_do(true, memory_name(id, part))

proc rig_item_click(ev: Event, t, id: string) =
  ## A group or gear clicked (picking or choosing a group's gear: that).
  if picking != nil or group_edit != "":
    click_item(t, id)
    return
  let c = ev.rig_click
  if c.press:
    if t == "group": apply_group_live(id) else: flip_gear(id)
  if c.select: click_item(t, id)

proc opened_chips(): seq[string] =
  for s in ($storage_get(cstring(CHIPS_KEY & doc.rig_id))).split(','):
    if s != "": result.add s

proc flip_chip(id: string) =
  var ids = opened_chips()
  let k = ids.find(id)
  if k >= 0: ids.delete k else: ids.add id
  if ids.len == 0: storage_drop(cstring(CHIPS_KEY & doc.rig_id))
  else: storage_set(cstring(CHIPS_KEY & doc.rig_id), cstring(ids.join(",")))

proc knob_shown(g: JsonNode, id: string, kn: JsonNode, named: bool): VNode =
  ## A knob as a chip shows it: one with a CC as a dial, a number as a display.
  if g.is_number(kn):
    build_html(span(class = "lcd")):
      if named: em: text kn.name_of("?")
      text $g_knob.get_or_default(memory_name(id, kn.part_id), part_start(g, kn).get_int)
  else: knob_icon(g_knob.get_or_default(memory_name(id, kn.part_id), -1), kn.name_of("?"))

proc pad_look(c: int): tuple[cls, hex: string] =
  ## How a pad shows a `PadColor`: "", "blink" or "pulse", and its color as it looks.
  let b = pad_behavior(c)
  result.cls = if c == 0: "" elif b >= BLINK_FIRST: "blink" elif b >= PULSE_FIRST: "pulse" else: ""
  let level = if b < PULSE_FIRST: PAD_LEVELS[b] else: 100
  let rgb = PAD_PALETTE[pad_index(c)]
  let scale = proc (x: int): int = x * level div 100
  result.hex = "#" & to_hex((scale(rgb shr 16) shl 16) or (scale((rgb shr 8) and 255) shl 8) or scale(rgb and 255), 6).to_lower_ascii

proc pad_shown(id: string, p: JsonNode): int =
  ## A pad's color now: the light the pedal sends it, if it plays it; else the
  ## computer's.
  if doc.has_control(pad_slot(id, p.part_id)): g_pad_out.get_or_default(id & "/" & p.part_id)
  else: g_pad.get_or_default(memory_name(id, p.part_id))

proc pad_dot(id: string, p: JsonNode): VNode =
  ## A pad as its chip shows it: the color the computer last gave it (dark
  ## till then), pulsing or blinking as it says (PADS.md); one the pedal
  ## plays, the light it sends it.
  let c = pad_shown(id, p)
  let name = p.name_of("?")
  let (look, hex) = pad_look(c)
  result = build_html(italic(class = ("pad " & look).strip, title = name & (if c == 0: ": dark" else: ": color " & $pad_index(c) &
                      " on channel " & $(pad_behavior(c) + 1))))
  if c != 0: discard result.styled("background:" & hex)

proc chip_gear(id: string): JsonNode =
  ## Gear as its chip shows it: the Pedal with its page and its own parts
  ## (its brightness, battery and power aren't the rig's to show).
  result = doc.gear(id)
  if id != PEDAL_ID: return
  result = result.copy
  for kind in [TOGGLES, LISTS, KNOBS]:
    var keep = new_j_array()
    for p in result.parts(kind):
      if not p.is_builtin or p.part_id == PEDAL_PAGE: keep.add p
    result[kind] = keep

proc drag_of(id: string): string = (if id == PEDAL_ID: "" else: "gear")
  ## The Pedal stays first: it isn't dragged.

proc gear_chip_open(id: string, cls: string): VNode =
  ## A chip opened: every part, in columns across the gear's row.
  let g = chip_gear(id)
  build_html(button(class = cls & " open", `data-t` = "gear", `data-id` = id, `data-drag` = drag_of(id))):
    span(class = "ct"):
      bold: text g.name_of(id)
      span(class = "fold", title = "Show less"):
        text "▾"
        proc onclick(ev: Event, n: VNode) =
          stop_click(ev)
          flip_chip(id)
    span(class = "all"):
      for t in g.toggles:
        span(class = "tg"):
          led_icon(g_on.get_or_default(memory_name(id, t.part_id)), t.name_of(g.name_of(id)))
          text t.name_of(g.name_of(id))
      for l in g.lists:
        span(class = "lcd"):
          em: text l.name_of(g.name_of(id))
          text l.option(g_opt.get_or_default(memory_name(id, l.part_id))).name_of("—")
      for kn in g.knobs:
        span(class = "knp"):
          if g.is_number(kn): knob_shown(g, id, kn, true)
          else:
            let v = g_knob.get_or_default(memory_name(id, kn.part_id), -1)
            knob_icon(v, kn.name_of("?"))
            text kn.name_of("?") & (if v < 0: "" else: " " & $v)
      if g.pads.len > 0:
        span(class = "pads"):
          for p in g.pads: pad_dot(id, p)
    proc onclick(ev: Event, n: VNode) = rig_item_click(ev, "gear", id)

proc gear_chip(id: string, rel: seq[(string, string)]): VNode =
  ## Its toggles' LEDs, its lists' displays, its knobs; a part's name only
  ## when it has two or more of that kind. The Pedal's edge is dashed. One
  ## that can't show everything has ▸, opening it across the row.
  let g = chip_gear(id)
  let cls = "chip " & item_class("gear", id, rel) & (if g.is_memory: " memory" else: "")
  if g.does_nothing:
    return build_html(button(class = cls & " unset", `data-t` = "gear", `data-id` = id, `data-drag` = drag_of(id))):
      span(class = "ct"): bold: text g.name_of(id)
      small: text(if g.is_memory: "Brightness, battery, power" else: "Not set up yet")
      proc onclick(ev: Event, n: VNode) = rig_item_click(ev, "gear", id)
  let ts = g.toggles
  let ls = g.lists
  let ks = g.knobs
  var dials = 0
  for kn in ks:
    if not g.is_number(kn): inc dials
  let hides = ts.len > CHIP_TOGGLES or ls.len > CHIP_LISTS or dials > 4
  if hides and id in opened_chips(): return gear_chip_open(id, cls)
  let named_lists = ls.len >= 2
  result = build_html(button(class = cls, `data-t` = "gear", `data-id` = id, `data-drag` = drag_of(id))):
    span(class = "ct"):
      if ts.len == 1:
        led_icon(g_on.get_or_default(memory_name(id, ts[0].part_id)), ts[0].name_of(g.name_of(id)))
      bold: text g.name_of(id)
      if hides:
        span(class = "fold", title = "Show everything"):
          text "▸"
          proc onclick(ev: Event, n: VNode) =
            stop_click(ev)
            flip_chip(id)
    if ts.len >= 2:
      span(class = "tgs"):
        for k, t in ts:
          if k < CHIP_TOGGLES:
            span(class = "tg"):
              led_icon(g_on.get_or_default(memory_name(id, t.part_id)), t.name_of("?"))
              text t.name_of("?")
        if ts.len > CHIP_TOGGLES:
          em: text "+" & $(ts.len - CHIP_TOGGLES)
    for k, l in ls:
      if k < CHIP_LISTS:
        let o = l.option(g_opt.get_or_default(memory_name(id, l.part_id))).name_of("—")
        span(class = "lcd"):
          if named_lists and not o.starts_with(l.name_of("?")): em: text l.name_of("?")
          text o
    if ls.len > CHIP_LISTS:
      small: text "+" & $(ls.len - CHIP_LISTS) & " lists"
    for kn in ks:
      if g.is_number(kn): knob_shown(g, id, kn, ks.len >= 2)
    if dials > 0:
      span(class = "kns"):
        var k = 0
        for kn in ks:
          if not g.is_number(kn):
            if k < 4: knob_icon(g_knob.get_or_default(memory_name(id, kn.part_id), -1), kn.name_of("?"))
            inc k
        if dials > 4:
          em: text "+" & $(dials - 4)
    if g.pads.len > 0:
      span(class = "pads"):
        for p in g.pads: pad_dot(id, p)
    if ts.len == 0 and ls.len == 0 and ks.len == 0 and (g.actions.len > 0 or g.pads.len == 0):
      small: text $g.actions.len & (if g.actions.len == 1: " action" else: " actions")
    proc onclick(ev: Event, n: VNode) = rig_item_click(ev, "gear", id)

proc group_pill(id: string, rel: seq[(string, string)]): VNode =
  let on = doc.matches(id, g_on, g_opt, g_knob)
  build_html(button(class = "pill " & item_class("group", id, rel), `data-t` = "group", `data-id` = id, `data-drag` = "group")):
    italic(class = if on: "dot lit" else: "dot")
    text doc.group(id).name_of(id)
    proc onclick(ev: Event, n: VNode) = rig_item_click(ev, "group", id)

proc led_glow(seen: string): string =
  ## A ring's color, "#rrggbb" as it looks, glowing when it's bright.
  if seen.len != 7 or seen == "#000000": return "--c:#111;--g:0"
  let v = parse_hex_int(seen[1 .. ^1])
  let m = max(v shr 16, max((v shr 8) and 255, v and 255))
  "--c:" & seen & ";--g:" & (if m > 200: "1" else: "0")


proc click_of(ev: Event): tuple[press, select: bool] =
  ## What this click on the drawing does (`click_use`, and its modifiers).
  click_does(click_use, ev.meta_key, ev.ctrl_key, ev.alt_key, mac)

proc select_words(): string = (if mac: "⌘" else: "Ctrl")
proc alt_words(): string = (if mac: "⌥" else: "Alt")

proc switch_cell(i: int, rel: seq[(string, string)]): VNode =
  let c = doc.control(sw_slot(i), page_of(sw_slot(i)))
  let shared = doc.shared(sw_slot(i))
  var color = led_hex(leds[i - 1])                       # the simulator's LED, as it looks
  if color == "" and c != nil and c{"light"} != nil and c["light"]{"pad"} == nil:   # off (an always-lit one: lit; a pad's: dark)
    let k = light_colors(c)
    if doc.light_mode(c) == "always": color = doc.shade_hex(k.color, k.level)
    else:
      let (uc, ul) = doc.off_shade(k)
      color = doc.shade_hex(uc, ul)
  let same = doc.same_of(sw_slot(i), page_of(sw_slot(i)))
  let short = if label_text(c) == "" and same.kind != "": slot_short(same) else: label_text(c)
  result = build_html(button(class = "sw " & item_class("switch", $i, rel) & (if sw_down[i - 1]: " down" else: ""),
                            `data-t` = "switch", `data-id` = $i,
                            title = "Footswitch " & $i & (if shared: " (global)" else: "") &
                                    (if i <= 10: " (key " & $(i mod 10) & ")" else: ""))):
    italic(class = "ring")
    span(class = if short == "": "num" else: ""): text(if short == "": $i else: short)
    if shared: small(class = "all"): text "ALL PAGES"
    if same.kind != "": same_mark(sw_slot(i))
    proc onclick(ev: Event, n: VNode) =
      # (Pressed on pointerdown, in `start`: held while the pointer's down.)
      if choosing() or ev.click_of.select: click_item("switch", $i)
  discard result[0].styled(led_glow(color))

proc pad_cell(gid: string, p: JsonNode, rel: seq[(string, string)]): VNode =
  ## One of a controller's pads under the pedal (CONTROLLERS.md, "Pads you play"):
  ## lit as the pedal lights it, drawn as an LED looks (as the pedal's rings
  ## are), its label; one without a control, dark and dashed.
  let key = gid & "/" & p.part_id
  let c = doc.control(pad_slot(gid, p.part_id), page_of(pad_slot(gid, p.part_id)))
  let arturia = doc.gear(gid).dialect == "minilab3"
  # A MiniLab's: the 7-bit RGB the pedal sends it, solid (it has no blink); one the
  # pedal doesn't play, dark (it sends it nothing). Akai's: its color message.
  var look, hex: string
  if arturia:
    let rgb = if c != nil: g_pad_rgb.get_or_default(key) else: 0
    if rgb != 0: hex = minilab_led_hex(rgb)
  else:
    let shown = pad_shown(gid, p)
    (look, hex) = pad_look(shown)
    if shown == 0: hex = ""
  let name = p.name_of(p.part_id)
  let lab = c{"label"}.get_str
  # One mirroring another control is named as that one is (its own name in its title).
  let same = doc.same_of(pad_slot(gid, p.part_id), page_of(pad_slot(gid, p.part_id)))
  result = build_html(button(class = "padc " & item_class("pad", key, rel) & (if c == nil: " unset" else: "") &
                             (if key in pad_down: " down" else: ""),
                             `data-t` = "pad", `data-id` = key, `data-pad` = key,
                             title = "Pad " & name & (if c == nil: ": select it to give it steps"
                                                      elif same.kind != "": ": mirrors " & slot_name(same) else: ""))):
    italic(class = ("padl " & look).strip)
    if same.kind != "":
      cell_name(slot_short(same))
      same_mark(pad_slot(gid, p.part_id), bare = true)
    else:
      cell_name(if lab != "": lab else: name)
      if lab != "": small: text name
    proc onclick(ev: Event, n: VNode) =
      # (Pressed on pointerdown, in `start`, as a footswitch.)
      if choosing() or ev.click_of.select: click_item("pad", key)
  if hex != "": discard result[0].styled("background:" & hex & ";" & led_glow(hex))

proc dial_cell(gid: string, p: JsonNode, rel: seq[(string, string)]): VNode =
  ## One of a controller's knobs or faders under the pedal (CONTROLLERS.md):
  ## the first gear knob it turns, named as the pedal's knob screen names it, at
  ## its value as the pedal says; one the same as an expression jack, its link
  ## mark; one doing nothing, dashed. Drawn where it is: a fader where Play left it
  ## (till then, at the gear knob's value: it takes over from there); a knob at the
  ## gear knob's value, however that got there (one turning none, as an absolute one
  ## mirroring, where Play left it). Play turns it (a drag up or down, the wheel).
  let pid = p.part_id
  let key = gid & "/" & pid
  let g = doc.gear(gid)
  let fader = g.part_kind(pid) == FADERS
  let ds = doc.dial_slot(gid, pid)
  let same = doc.same_of(ds, page_of(ds))
  # One mirroring another control shows the gear knob that one turns.
  let (kg, kp) = if same.kind != "": same_knob(same) else: doc.dial_knob(gid, pid, cur_page(gid))
  let kn = if kg != "": doc.gear(kg).knob(kp) else: nil
  let v = if kn != nil: g_knob.get_or_default(memory_name(kg, kp), -1) else: -1
  var frac = if kn == nil or v < 0: 0.0 else: (clamp(v, kn.knob_lo, kn.knob_hi) - kn.knob_lo) / max(1, kn.knob_hi - kn.knob_lo)
  if key in dial_pos and (fader or (g.encoding == "absolute" and v < 0)): frac = dial_pos[key] / 127
  let moves = if kn != nil: kn{"name"}.get_str(kp) else: ""
  let unset = kn == nil and same.kind == ""
  result = build_html(button(class = (if fader: "dialc fader " else: "dialc ") & item_class("dial", key, rel) &
                             (if unset: " unset" else: ""), `data-t` = "dial", `data-id` = key, `data-dial` = key,
                             title = p.name_of(pid) & (if same.kind != "": ": mirrors " & slot_name(same) & " (Play: drag it up or down, or scroll)"
                                                       elif kn == nil: ": select it to pick the knobs it turns"
                                                       else: ": turns " & doc.ref_text(kg, kp) & " (Play: drag it up or down, or scroll)"))):
    italic(class = "dialk")
    # Named as the gear knob it turns, its value under the name; mirroring a control
    # that turns none, as that control; turning nothing, its own name.
    if kn != nil:
      cell_name(moves)
      small: text(if v >= 0: $v else: "")
    elif same.kind != "":
      cell_name(slot_short(same))
    else:
      cell_name(p.name_of(pid))
      small: text "—"
    if same.kind != "": same_mark(ds, bare = true)
    proc onclick(ev: Event, n: VNode) =
      if choosing() or ev.click_of.select: click_item("dial", key)
  discard result[0].styled("--v:" & $frac & ";--a:" & $int(-135 + 270 * frac) & "deg")

proc drives(gid: string): bool =
  ## Gear whose pads, knobs or faders the rig plays.
  for c in doc{"controls"}.get_elems:
    if c{"gear"}.get_str == gid and c.is_controller_control: return true

proc lab_screen(gid: string): VNode =
  ## A MiniLab 3's screen (CONTROLLERS.md): white on black, as the pedal left
  ## it, two lines: its popup for a moment (the title and the value, beside a knob's
  ## dial at the value, its pointer from 8 o'clock to 4, or a fader's or a pad's
  ## gauge filled to it), else its text; dark till the pedal sends it something
  ## (only when the rig plays it).
  let s = if drives(gid): lab_said else: LabScreen()
  let said = (s.l1 & " " & s.l2).strip
  result = build_html(tdiv(class = "labscr" & (if s.bar >= 0: " popup" else: ""),
                           `data-said` = said,
                           title = (if not s.sent: "The MiniLab's screen: nothing from the pedal yet"
                                    else: "The MiniLab's screen: what the pedal last sent it"))):
    if s.sent:
      if s.bar >= 0: italic(class = (if s.knob: "dial" else: "gauge"))
      tdiv(class = "l1"): text s.l1
      tdiv(class = "l2"): text s.l2
  if s.bar >= 0: discard result.styled("--v:" & $(s.bar / 127) & ";--a:" & $int(-135 + 270 * s.bar / 127) & "deg")

proc lab_encoder(gid: string, rel: seq[(string, string)]): VNode =
  ## A MiniLab 3's main encoder, beside its screen: its encoder part's cell (the
  ## same as the pedal's encoder, or turning knobs), if it has the part.
  let e = doc.gear(gid).encoders
  let pid = if e.len > 0: e[0].part_id else: ""
  let name = if e.len > 0: e[0].name_of("") else: ""
  let key = gid & "/" & pid
  let ds = doc.dial_slot(gid, pid)
  let same = if pid != "": doc.same_of(ds, page_of(ds)) else: Slot()
  let (kg, kp) = if pid != "": doc.dial_knob(gid, pid, cur_page(gid)) else: ("", "")
  let unset = pid == "" or (kg == "" and same.kind == "")
  if pid == "":
    return build_html(tdiv(class = "labenc", title = "The MiniLab's main encoder")):
      italic(class = "encknob")
      span(class = "enct"):
        bold: text "ENC"
  result = build_html(button(class = "labenc dialc enc " & item_class("dial", key, rel) & (if unset: " unset" else: ""),
                             `data-t` = "dial", `data-id` = key, `data-dial` = key,
                             title = "The MiniLab's main encoder" &
                                     (if same.kind != "": ": mirrors " & slot_name(same) & " (Play: drag it up or down, or scroll; click or hold it to press it)"
                                      elif kg != "": ": turns " & doc.ref_text(kg, kp) & " (Play: drag it up or down, or scroll)"
                                      else: ": select it to make it the pedal's, or pick knobs it turns"))):
    italic(class = enc_knob_class(key))
    span(class = "enct"):
      bold: text "ENC"
      if name != "": small: text name
    if same.kind != "": same_mark(ds, bare = true)
    proc onclick(ev: Event, n: VNode) =
      if choosing() or ev.click_of.select: click_item("dial", key)
  discard result[0].styled(enc_style(key))

proc device_menu(): VNode =
  ## Which device the rig is for (ADVANCED-EDITOR.md, "The device"): the shipped boards, a
  ## connected one described in full, or none. One edit (Undo); the simulator follows. In the
  ## plugin (which runs This device: apple/PLUGIN.md, "One device"), only a rig made for
  ## hardware has it: its own device or This device.
  var opts: seq[(string, string)]
  let cur = if not drawn.present: NO_DEVICE elif drawn.key != "": drawn.key else: "own"
  if in_plugin():
    opts.add (cur, drawn.short_name)
  else:
    for (k, n) in SHIPPED: opts.add (k, n)
    if cur == "own": opts.add ("own", drawn.short_name)
    elif pedal != nil and pedal_device_known and pedal_device.key == "":
      opts.add ("own", pedal_device.short_name & " (connected)")
  opts.add (NO_DEVICE, APP)
  build_html(tdiv(class = "devmenu", title = (if in_plugin(): "Made for the " & drawn.short_name & ": the plugin runs it as This device"
                                              else: "The pedal this rig is drawn for"))):
    choice(cur, opts, "Device", proc (v: string) =
      if v == cur: return
      let dv = if v == NO_DEVICE: no_device()
               elif v == "own": (if pedal_device_known: pedal_device else: drawn)
               else: device_of_json(%*{"key": v})
      edit(proc (d: JsonNode) = d.set_device(dv)))

proc enc_button(rel: seq[(string, string)]): VNode

proc screen_cell(): VNode =
  ## The pedal's screen on its drawing, small, as it is. A click opens its panel (Screen: it larger,
  ## with its buttons), in Play too (it's hard to read here); picking, it shows what it stands for
  ## (`screen_bind`: the tuner) and a click picks that; a group's gear chosen, the tuner too
  ## (`screen_tuner`), in the group or out.
  let bound = if picking != nil: screen_bind() elif screen_tuner(): PEDAL_TUNER else: ""
  let cls = if group_edit != "" and bound != "":
              (if doc.group(group_edit){"sets"}{PEDAL_ID}{PEDAL_TUNER} != nil: " member" else: " out")
            elif bound == "": (if sel.t == "screen" and group_edit == "": " sel" else: "")
            elif picking.part == bound and ("gear", PEDAL_ID) in picking.current: " target current"
            else: " target"
  build_html(tdiv(class = "scr" & cls,
                  title = (if group_edit != "" and bound != "": "The pedal's tuner, on its screen: click to add it or take it out"
                           elif bound != "": "The pedal's tuner, on its screen: click to pick it"
                           else: "The pedal's screen: click for it larger"))):
    # (Its canvases' attributes never change: Karax sets a changed node's attributes afresh,
    # and a canvas's width set again clears it.)
    if bound == PEDAL_TUNER:
      canvas(id = "tunerpv", width = "240", height = "240")
    elif pedal != nil and not pedal.has_mirror:
      tdiv(class = "lcdnote"):
        text "On the pedal"
    else:
      canvas(id = "screen", class = "lcd", width = "240", height = "240")
    proc onclick(ev: Event, n: VNode) =
      if picking != nil and screen_bind() != "" or screen_tuner():
        stop_click(ev)
        click_item("screen", "0")
      elif picking == nil and group_edit == "":
        stop_click(ev)
        select("screen", "0")
      # (else on to the pedal's body)

proc switch_grid(rel: seq[(string, string)]): VNode =
  ## The device's switches by row, as it has them (the furthest row first); on a board whose
  ## screen and encoder places are known (`hardware_layout`: the STD10), those between its
  ## switch columns, spanning the rows, as on it.
  var cols = 1
  for r in drawn.rows: cols = max(cols, r.len)
  let hw = drawn.hardware_layout
  if hw.screen == 0:
    result = build_html(tdiv(class = "sws" & (if drawn.leds == 1: " dots" else: ""))):
      for r in drawn.rows:
        for k in 0 ..< cols:
          if k < r.len and r[k] in 0 ..< drawn.switches: switch_cell(r[k] + 1, rel)
          else: span(class = "swgap")
    discard result.styled("--cols:" & $cols)
    return
  let track = proc (k: int): int = k + 1 + ord(k >= hw.screen) + ord(drawn.encoder and k >= hw.encoder)
  let screen_at = hw.screen + 1 + ord(drawn.encoder and hw.encoder < hw.screen)
  let enc_at = hw.encoder + 1 + ord(hw.screen <= hw.encoder)
  var tracks: seq[string]
  for t in 1 .. cols + 1 + ord(drawn.encoder):
    tracks.add(if t == screen_at: "minmax(0,1.6fr)" elif drawn.encoder and t == enc_at: "minmax(0,1.15fr)" else: "minmax(0,1fr)")
  let span_rows = "/span " & $max(1, drawn.rows.len)
  result = build_html(tdiv(class = "sws hw" & (if drawn.leds == 1: " dots" else: ""))):
    for ri, r in drawn.rows:
      for k in 0 ..< r.len:
        if r[k] in 0 ..< drawn.switches: styled(switch_cell(r[k] + 1, rel), "grid-area:" & $(ri + 1) & "/" & $track(k))
    styled(screen_cell(), "grid-area:1/" & $screen_at & span_rows & "/auto")
    if drawn.encoder: styled(enc_button(rel), "grid-area:1/" & $enc_at & span_rows & "/auto")
  discard result.styled("grid-template-columns:" & tracks.join(" "))

proc bank_button(gid: string, b, now: int, off = false): VNode =
  ## Bank A or B of a MiniLab's pads: the one the drawing shows (`off`: picking, and no pad picks).
  build_html(button(class = (if b == now: "on" else: ""), `aria-pressed` = (if b == now: "true" else: "false"), disabled = off)):
    text "Bank " & (if b == 0: "A" else: "B")
    proc onclick(ev: Event, v: VNode) = lab_bank[gid] = b

proc folded_ids(): seq[string] =
  for s in ($storage_get(cstring(FOLDED_KEY & doc.rig_id))).split(','):
    if s != "": result.add s

proc band_empty(id: string): bool =
  ## A section with nothing in it: the groups with none, the gear with none.
  case id
  of "groups": doc.group_ids.len == 0
  of "gear": doc.own_gear_ids.len == 0
  else: false

proc set_folded_ids(ids: seq[string]) =
  if ids.len == 0: storage_drop(cstring(FOLDED_KEY & doc.rig_id))
  else: storage_set(cstring(FOLDED_KEY & doc.rig_id), cstring(ids.join(",")))

proc folded(id: string): bool =
  ## A section of the left folded to its title bar ("groups", "gear", "pedal", or a controller's
  ## gear id), kept per rig ("+id": one with nothing in it, opened). Empty, folded unless opened.
  ## Open while something is being picked or a group's gear chosen (the left is where those are).
  if picking != nil or group_edit != "" or short_window(): false   # (short: one section at a time)
  elif band_empty(id): "+" & id notin folded_ids()
  else: id in folded_ids()

proc band_cls(id: string): string =
  ## A section's own class in a short window: shown, or away.
  if not short_window(): "" elif id == short_tab: " on" else: " away"

proc toggle_fold(id: string) =
  var ids = folded_ids()
  let key = if band_empty(id): "+" & id else: id
  let k = ids.find(key)
  if k >= 0: ids.delete k else: ids.add key
  set_folded_ids(ids)

var band_counts: (string, int, int)      ## the rig, and how many groups and gear it had when last drawn

proc unfold_added() =
  ## A section something was added to opens (and an empty one opened, once it has something,
  ## goes back to folding when it's emptied).
  let now = (doc.rig_id, doc.group_ids.len, doc.own_gear_ids.len)
  if now[0] == band_counts[0]:
    var ids = folded_ids()
    let before = ids.len
    for (id, was, n) in [("groups", band_counts[1], now[1]), ("gear", band_counts[2], now[2])]:
      if n > was:
        ids.keep_if(proc (s: string): bool = s != id and s != "+" & id)
        short_tab = id                       # (a short window: shown)
    if ids.len != before: set_folded_ids(ids)
  band_counts = now

proc band_head(id, title: string, rest: seq[VNode] = @[], said = "", cls = "", lead: seq[VNode] = @[]): VNode =
  ## A section's title bar, all of it a button that folds the section to it and opens it again
  ## (but its own buttons and menus: `lead` beside its title, `rest` on its right); folded, `said`
  ## says what's in it.
  let shut = folded(id)
  result = build_html(tdiv(class = ("bandhead sechead " & cls).strip & (if shut: " shut" else: ""), role = "button",
                           tabindex = "0", `aria-expanded` = (if shut: "false" else: "true"),
                           title = (if shut: "Show " else: "Fold away ") & title)):
    span(class = "fold"): text "▾"
    h6: text title
    if shut and said != "": span(class = "said"): text said
    for r in lead: r
    span(class = "grow")
    for r in rest: r
    proc onclick(ev: Event, n: VNode) =
      if ev.inside("button:not(.bandhead)") or ev.inside("select") or ev.inside("input") or ev.inside("a"): return
      toggle_fold(id)
    proc onkeydown(ev: Event, n: VNode) =
      if (ev.key_of == "Enter" or ev.key_of == " ") and ev.inside(".bandhead") and not ev.inside("button, select, input"):
        ev.prevent_default()
        toggle_fold(id)

proc lab_click(gid: string): proc (ev: Event, n: VNode) =
  ## A click on a controller's drawing around its cells: the gear, as the pedal's body is the
  ## pedal (Select; in Play, ⌘-clicked; picked for a step or a group).
  result = proc (ev: Event, n: VNode) =
    if ev.inside(".lab [data-t]") or ev.inside("button") or ev.inside("input") or ev.inside("label"): return   # (the lab's own data-t: itself)
    if not choosing() and not rig_click(ev).select: return
    click_item("gear", gid)

proc pad_link(gid: string, arturia: bool): seq[VNode] =
  ## A controller's title bar's dot, as the pedal's title bar has it: green while it answers the
  ## pedal's Device Inquiry, gray while it doesn't.
  if pads_link > 0 and drives(gid):
    if pads_link >= 2 and ((pads_link - 1) and (if arturia: 2 else: 1)) != 0:
      let v = build_html(span(class = "padlink on", title = "Connected: it answers the pedal",
                              `aria-label` = "Connected")):
        text ""
      result.add v
    else:
      let v = build_html(span(class = "padlink", title = "Not answering the pedal: not connected, or a host in between passes no SysEx",
                              `aria-label` = "Not answering")):
        text ""
      result.add v

proc go_to_ctl_page(gid, id: string) =
  ## A controller to its page (its tabs): here, and on the pedal (SysEx DO: the program's
  ## `<gear>.page=<page>`, as a step choosing it would).
  ctl_pages[gid] = id
  pedal_do(false, memory_name(gid, PEDAL_PAGE) & "=" & id)
  redraw()

proc go_to_owner_page(owner, id: string) =
  if owner == PEDAL_ID: go_to_page(id) else: go_to_ctl_page(owner, id)

proc page_tab(owner: string, k: int): VNode =
  ## A page's tab, the pedal's or a controller's (its own pages): a click takes it there (on
  ## the pedal too), a select-click or ✎ opens its settings; dragged, they move.
  let pedal = owner == PEDAL_ID
  let pg = doc.pages(owner)[k]
  let id = pg{"id"}.get_str
  let key = page_key(owner, id)
  let paged = doc.paged(owner)
  let here = cur_page(owner)
  let uses = not quiet() and sel.t in ["gear", "group"] and id != here and
    doc{"controls"}.get_elems.any_it(it{"page"}.get_str == id and it.owner_of == owner and (sel.t, sel.id) in it.control_targets)
  let cls = "ptab" & (if id == here or not paged: " on" else: "") & (if sel.t == "page" and sel.id == key: " sel" else: "") &
            (if uses: " rel" else: "")
  let who = if pedal: "pedal" else: doc.gear(owner).name_of(owner)
  let open_page = proc () =
    if picking != nil or group_edit != "": return
    if paged and id != here: go_to_owner_page(owner, id)
    select("page", key)
  result = build_html(button(class = cls, `data-id` = key, `data-page` = id,
                            title = if paged: "The " & who & " to this page (" & select_words() & "-click: its settings)"
                                    else: "The page's settings")):
    text pg.name_of("Page " & $(k + 1))
    if pedal and not doc.goes_elsewhere(id):
      span(class = "warn", title = "No switch on this page goes to another page"): text "!"
    if paged:
      span(class = "pedit", title = "This page's settings", `data-pedit` = key):
        text "✎"
        proc onclick(ev: Event, n: VNode) =
          stop_click(ev)
          open_page()
    proc onclick(ev: Event, n: VNode) =
      # A tab takes the pedal (or the controller) to its page (the editor's page is
      # the pedal's); ⌘-click (Ctrl) opens its settings, leaving it where it is (the
      # only page: a click does). (The click setting is the switches': not the tabs'.)
      let c = click_does(CLICK_PLAY, ev.meta_key, ev.ctrl_key, ev.alt_key, mac)
      if not paged: open_page()
      elif c.select and not c.press:            # (it stays where it is)
        if picking == nil and group_edit == "": select("page", key)
      elif c.press: go_to_owner_page(owner, id)
  if paged: result.set_attr("data-drag", "page")

proc page_tabs(owner: string): VNode =
  ## The pedal's pages, or a controller's, under its drawing: a tab each, and + for another.
  let pedal = owner == PEDAL_ID
  result = build_html(tdiv(class = if pedal: "pages" else: "pages ctlpages")):
    span(class = "plabel"): text "Pages"
    for k in 0 ..< doc.pages(owner).len: page_tab(owner, k)
    button(class = "ptab add", title = (if pedal: "Add a page: another set of jobs for the footswitches"
                                         else: "Add a page: another set of jobs for the " & doc.gear(owner).name_of(owner))):
      text "+"
      proc onclick(ev: Event, n: VNode) =
        var id = ""
        edit(proc (d: JsonNode) = id = d.add_page(owner))
        if pedal: go_to_page(id)               # (once the pedal has it: `page_in_step`)
        else:
          ctl_pages[owner] = id                # (the pedal too, once it has it: `page_in_step`)
          if owner notin ctl_pages_coming: ctl_pages_coming.add owner
        select("page", page_key(owner, id))

proc pad_rows(rel: seq[(string, string)]): VNode =
  ## Each controller (CONTROLLERS.md) drawn as the pedal is: a panel of its
  ## knobs, faders and pads, a cell each; a MiniLab 3's with its screen and
  ## main encoder, laid out roughly as it is. (One is added from + Gear: its Controllers.)
  let ctls = doc.own_gear_ids.filter_it(doc.gear(it).is_controller)
  build_html(tdiv(class = "padrows")):
    for k, gid in ctls:
      let g = doc.gear(gid)
      let arturia = g.dialect == "minilab3"
      # The left's sections shaded in turn: groups, gear, the pedal, then each controller.
      tdiv(class = "sec band padrow" & (if arturia or g.dials.len + g.faders.len > 0: " wide" else: "") &
                   (if k mod 2 == 1: " alt" else: "") & band_cls(gid)):
        band_head(gid, g.name_of(gid), pad_link(gid, arturia))
        if not folded(gid):
          # (no chip: the drawing is the controller, picked, marked for a pick or a group, lines to it;
          # never dimmed whole, its pads and knobs marked on their own)
          let picked = item_class("gear", gid, rel)
          let marked = if picked in ["sel", "rel", "member"] or picked.starts_with("target"): " " & picked else: ""
          tdiv(class = "fit"):                     # (a short window: scaled to fit, its tabs too, as the pedal's)
            tdiv(class = "lab" & marked, onclick = lab_click(gid), `data-t` = "gear", `data-id` = gid,
                 title = (if quiet(): "The " & g.name_of(gid) & ": " & select_words() & "-click around its knobs and pads for its settings"
                          else: "The " & g.name_of(gid) & ": click around its knobs and pads for its settings")):
              if arturia or g.dials.len + g.faders.len > 0:
                tdiv(class = "labtop"):
                  if arturia:
                    tdiv(class = "lableft"):
                      lab_screen(gid)
                      lab_encoder(gid, rel)
                  if g.dials.len > 0:
                    tdiv(class = "dialcells"):
                      for p in g.dials: dial_cell(gid, p, rel)
                  if g.faders.len > 0:
                    tdiv(class = "fadercells"):
                      for p in g.faders: dial_cell(gid, p, rel)
              if g.pads.len > 0:
                let banked = arturia and g.pads.len > PADS_A_BANK
                let bank = if banked: lab_bank.get_or_default(gid, 0) else: 0
                if banked:
                  # (picking: dimmed when none of its pads is one it picks, in either bank)
                  let off = choosing() and g.pads.all_it(item_class("pad", gid & "/" & it.part_id, rel) in ["dimmed", ""])
                  tdiv(class = "seg padbank" & (if off: " dimmed" else: ""), role = "group", `aria-label` = "Pad bank"):
                    bank_button(gid, 0, bank, off)
                    bank_button(gid, 1, bank, off)
                tdiv(class = "padcells"):
                  for k, p in g.pads:
                    if not banked or k div PADS_A_BANK == bank: pad_cell(gid, p, rel)
            page_tabs(gid)

proc exp_row(j: int, rel: seq[(string, string)]): VNode =
  let c = doc.control(exp_slot(j))
  let same = doc.same_of(exp_slot(j))
  let name = if same.kind != "": "⇄ " & slot_short(same) else: moves_text(c)
  let toe_mode = c{"on"}{"press"} != nil or     # a switch on the jack (or mirroring one)
                 (same.kind != "" and doc.pressed_slot(same))
  let cls = "exp " & item_class("exp", $j, rel)
  if toe_mode:
    result = build_html(tdiv(class = cls, `data-t` = "exp", `data-id` = $j)):
      span: text "EXP " & $j & " · " & name
      button(class = if toe_down[j - 1]: "toe down" else: "toe", `data-toe` = $j,
             title = "Press the switch on the expression pedal"): text "SWITCH"
      output()
      proc onclick(ev: Event, n: VNode) =
        if not ev.inside(".toe") and (choosing() or ev.click_of.select): click_item("exp", $j)
    return
  result = build_html(label(class = cls, `data-t` = "exp", `data-id` = $j)):
    span: text "EXP " & $j & " · " & name
    # In Select its slider takes no pointer (app.css): a click there selects it, as a switch's does.
    # Its value attribute stays put: when an element's attributes change,
    # Karax sets them all again, `type` too, and the browser drops the drag.
    # A listener on the document (in `start`) moves the pedal instead.
    input(`type` = "range", min = "0", max = "127", value = "0",
          `data-exp` = $j, `aria-label` = "Expression pedal " & $j)
    output: text $exp_pos[j - 1]
    proc onclick(ev: Event, n: VNode) =
      # Its name selects it; in Play the slider is the pedal (in Select it takes no pointer).
      if ev.inside("input"): return
      ev.prevent_default()                     # (a label's click would go on to its slider)
      if choosing() or ev.click_of.select: click_item("exp", $j)

proc enc_use(e: JsonNode): string =
  ## What turning the encoder does: its `turn`; none said, a knob's MIDI if it names one,
  ## else it scrolls the log (as the pedal takes it: `document.split`).
  result = e{"turn"}.get_str("")
  if result == "": result = (if e{"knob"} != nil: "midi" else: "scroll")

proc enc_button(rel: seq[(string, string)]): VNode =
  let e = doc.control(ENC_SLOT, page_of(ENC_SLOT))
  let use = enc_use(e)
  var what = "nothing yet"
  if use == "midi" and e{"knob"} != nil:
    what = doc.ref_text(e["knob"]{"gear"}.get_str, e["knob"]{"part"}.get_str)
  result = build_html(button(class = "encctl " & item_class("enc", "0", rel), `data-t` = "enc", `data-id` = "0",
                            title = "The encoder: scroll to turn it; in Play, drag to turn, click to press, hold for setup")):
    italic(class = enc_knob_class("pedal"))
    span(class = "enct"):
      bold: text "ENC"
      if e.same_as != nil:
        small: text "⇄ " & slot_short(e.same_as.same_slot)
      elif use == "midi":                  # (the knob it turns, by name)
        small: text what
      else:
        small: text(case use
          of "scroll": "scrolls log"
          of "brightness": "brightness"
          of "page": "changes page"
          else: "does nothing")
    proc onclick(ev: Event, n: VNode) =
      if choosing() or ev.click_of.select: click_item("enc", "0")
  discard result[0].styled(enc_style("pedal"))

# (A closure made in a loop shares the loop's variables in Nim, so each row
# with its own handlers is built by a proc of its own.)

proc example_item(k: int): VNode =
  build_html(button(class = "item", title = "A copy of the example, as a rig of your own")):
    text EXAMPLE_DOCS[k][1]
    if EXAMPLE_DOCS[k][2] != "": small(class = "tag"): text EXAMPLE_DOCS[k][2]
    proc onclick(ev: Event, n: VNode) =
      open_menu = ""
      add_rig(example_rig(k), EXAMPLE_DOCS[k][1])
