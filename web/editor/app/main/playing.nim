## What the pedal sends, heard here; and the pedal played here: switches, pads, encoders, knobs,
## pages. (Part of main.nim, which includes it.)

proc sending(): string =
  ## What's on its way to the pedal, for the header: "" when nothing is.
  let l = if pedal != nil: pedal_live else: sim_live
  if not l.live_ok: ""
  elif l.uploading: "Sending…"
  elif l.outgoing == OUT_WAITING: "Waiting for the pedal's menus…"
  else: ""

proc gear_heard(ch, kind, n, v: int): string =
  ## Follow what the pedal sent (gear on, an option, a knob) and say what it was.
  for id, g in doc{"gear"}.get_fields:
    if g.is_memory or g{"channel"}.get_int(1) != ch: continue
    case kind
    of 0xB0:
      for t in g.toggles:
        if t{"cc"} != nil and t["cc"].get_int == n:
          let on = v == t{"on"}.get_int(127)
          g_on[memory_name(id, t.part_id)] = on
          return doc.ref_text(id, t.part_id) & (if on: " on" else: " off")
      for l in g.lists:
        if l.option_send == "cc" and l["send"]{"cc"}.get_int == n:
          for o in l.options:
            if o{"value"}.get_int == v:
              g_opt[memory_name(id, l.part_id)] = o{"id"}.get_str
              return doc.ref_text(id, l.part_id) & ": " & o.name_of("?")
        elif l.option_send == "":                # each option its own message
          for o in l.options:
            for m in o{"send"}.get_elems:
              if m{"cc"}.get_int(-1) == n and m{"value"}.get_int(127) == v and m{"channel"} == nil:
                g_opt[memory_name(id, l.part_id)] = o{"id"}.get_str
                return doc.ref_text(id, l.part_id) & ": " & o.name_of("?")
      for k in g.knobs:
        if k{"cc"}.get_int == n and k{"channel"} == nil:
          g_knob[memory_name(id, k.part_id)] = v
          return doc.ref_text(id, k.part_id)
      for a in g.actions:
        if a.action_kind == "cc" and a.action_number == n:
          return g.name_of(id) & ": " & a.name_of("?") & (if v == a.action_value: "" else: " (let go)")
    of 0xC0:
      for l in g.lists:
        if l.option_send == "pc":
          for o in l.options:
            if o{"value"}.get_int == n:
              g_opt[memory_name(id, l.part_id)] = o{"id"}.get_str
              return doc.ref_text(id, l.part_id) & ": " & o.name_of("?")
      for a in g.actions:
        if a.action_kind == "pc" and a.action_number == n: return g.name_of(id) & ": " & a.name_of("?")
    of 0x90, 0x80:
      for a in g.actions:
        if a.action_kind == "note" and a.action_number == n:
          return g.name_of(id) & ": " & a.name_of("?") & (if kind == 0x80 or v == 0: " (let go)" else: "")
      for p in g.pads:
        if p.pad_note == n:
          return doc.ref_text(id, p.part_id) & (if kind == 0x80 or v == 0: " (let go)" else: " pressed")
    else: discard
  ""

proc pad_light_heard(ch, n, v: int): (bool, string) =
  ## A Note On the pedal sent a pad it plays (its light, Akai's color
  ## message): followed. (true, what) when it was one: `what` "" when it
  ## shows as it did (the refresh: not logged).
  for c in doc{"controls"}.get_elems:
    if c{"kind"}.get_str != "pad": continue
    let gid = c{"gear"}.get_str
    let pid = c{"part"}.get_str
    let p = doc.gear(gid).find_part(pid)
    if p == nil or p.pad_note != n: continue
    let key = gid & "/" & pid
    let col = if v == 0: 0 else: pad_color(ch, v)
    if g_pad_out.has_key(key) and g_pad_out[key] == col: return (true, "")
    g_pad_out[key] = col
    return (true, doc.gear(gid).name_of(gid) & " " & p.name_of(pid) & (if col == 0: " dark" else: " lit"))
  (false, "")

proc minilab_heard(m: seq[int]): (bool, string) =
  ## A message the pedal sent a MiniLab 3 (controllers.nim's): its pads'
  ## colors followed, its screen's text kept. (true, what) when it was one:
  ## `what` "" when there's nothing to log.
  if m.len < 10 or m[0 ..< MINILAB_HEADER.len] != MINILAB_HEADER.map_it(int(it)): return (false, "")
  result = (true, "")
  let cmd = (m[6], m[8])
  if cmd == (0x02, 0x16) and m.len >= 14:      # a pad's color: its place by its id
    let place = MINILAB_PAD_IDS.map_it(int(it)).find(m[9])
    let rgb = ((m[10] and 0x7F) shl 16) or ((m[11] and 0x7F) shl 8) or (m[12] and 0x7F)
    for c in doc{"controls"}.get_elems:
      if c{"kind"}.get_str != "pad": continue
      let gid = c{"gear"}.get_str
      let g = doc.gear(gid)
      if g == nil or g.dialect != "minilab3" or g.pads.map_it(it.part_id).find(c{"part"}.get_str) != place: continue
      let key = gid & "/" & c{"part"}.get_str
      if g_pad_rgb.get_or_default(key, -1) == rgb: continue
      g_pad_rgb[key] = rgb
      result[1] = g.name_of(gid) & " " & g.find_part(c{"part"}.get_str).name_of("?") & (if rgb == 0: " dark" else: " lit")
  elif cmd == (0x04, 0x60):                     # its screen: [a popup] 01 <line 1> 00 02 <line 2> 00
    let popup = m[9] == 0x1F
    var k = if popup: 16 else: 10
    var l1, l2: string
    while k < m.len and m[k] notin [0, 0xF7]: (l1.add char(m[k]); inc k)
    k += 2
    while k < m.len and m[k] notin [0, 0xF7]: (l2.add char(m[k]); inc k)
    let said = (l1 & " " & l2).strip
    let shown = LabScreen(sent: true, l1: l1, l2: l2, bar: (if popup: clamp(m[12], 0, 127) else: -1),
                          knob: popup and m[10] == 0x03)   # (its type: 03 a knob, 04 a fader, 05 a pad)
    if popup:                                   # (it hides itself: its text again after a moment)
      lab_said = shown
      lab_popup_at = now_ms()
      let at = lab_popup_at
      discard set_timeout(proc () =
        if lab_popup_at == at:
          lab_said = lab_text
          redraw(), LAB_POPUP_MS)
    else:
      lab_text = shown
      if now_ms() - lab_popup_at >= float(LAB_POPUP_MS): lab_said = lab_text   # (under a popup: after it)
    result[1] = (if popup: "MiniLab popup: " else: "MiniLab screen: ") & said

proc heard(bytes: seq[int]) =
  var k = 0
  while k < bytes.len:
    let st = bytes[k]
    let kind = st and 0xF0
    let ch = (st and 15) + 1
    var line = ""
    case kind
    of 0xB0:
      if k + 2 >= bytes.len: break
      line = "ch" & $ch & " CC " & $bytes[k + 1] & " = " & $bytes[k + 2]
      let what = gear_heard(ch, kind, bytes[k + 1], bytes[k + 2])
      if what != "": line &= "   " & what
      k += 3
    of 0xC0:
      if k + 1 >= bytes.len: break
      line = "ch" & $ch & " PC " & $bytes[k + 1]
      let what = gear_heard(ch, kind, bytes[k + 1], 0)
      if what != "": line &= "   " & what
      k += 2
    of 0x90, 0x80:
      if k + 2 >= bytes.len: break
      let off = kind == 0x80 or bytes[k + 2] == 0
      line = "ch" & $ch & " note " & $bytes[k + 1] & (if off: " off" else: " vel " & $bytes[k + 2])
      let (lit, said) = if kind == 0x90: pad_light_heard(ch, bytes[k + 1], bytes[k + 2]) else: (false, "")
      if lit:
        k += 3
        if said == "": continue                 # (the same again: the pedal's refresh)
        line &= "   " & said
      else:
        let what = gear_heard(ch, kind, bytes[k + 1], bytes[k + 2])
        if what != "": line &= "   " & what
        k += 3
    of 0xF0:
      var e = k
      while e < bytes.len and bytes[e] != 0xF7: inc e
      line = "SysEx, " & $(e - k + 1) & " bytes"
      let m = bytes[k ..< min(e + 1, bytes.len)]
      let inquiry = m == @[0xF0, 0x7E, 0x7F, 0x06, 0x01, 0xF7]
      k = e + 1
      if inquiry: continue                      # (the pedal looking for its controllers: CONTROLLERS.md)
      let (lab, said) = minilab_heard(m)
      if lab:
        if said == "": continue                 # (its init, or a color as it was: the refresh)
        line &= "   " & said
    else:
      k += 1
      continue
    midi_log.add line
    log_snap = true             # (as on the pedal: what it sent brings its log back to the newest)
  if midi_log.len > 80: midi_log = midi_log[^80 .. ^1]

proc screen_binds(): seq[string]

proc sim_frame(t: float) =
  if sim != nil:
    let dirty = sim.lcd_dirty
    sim_frames += 1                       # (now and then all of them: a canvas Karax set again is blank)
    paint_screens(sim_image, dirty or sim_frames mod 30 == 0,
                  if pedal != nil and sim == pedal: pedal.screen_filter else: "")
    if dirty: sim.clear_dirty
    let bytes = sim.take_midi
    let ctl = sim.take_midi_on(CONTROLLERS_PORT)    # (a connected pedal's: all in `bytes`)
    if sim != pedal and local_midi != nil:        # (to the devices passed, `sync_thru`: the controllers' to them, the rest to other gear)
      if ctl.len > 0: local_midi.local_send(ctl, true)
      if bytes.len > 0: local_midi.local_send(bytes, false)
    if bytes.len > 0 or ctl.len > 0:
      heard(bytes)
      heard(ctl)
      redraw()
  if has_element("tunerpv"): paint_tuner("tunerpv")
  if picking != nil and screen_binds().len > 1 and bind_shown(screen_binds(), now_ms()) != bind_was:
    redraw()                              # (picking: the screen shows the next it can be)
  raf(sim_frame)

proc follow_page(steps: JsonNode) =
  ## The pedal's page after these steps (the program changes it; the editor
  ## follows, to show the right switches).
  let ids = doc.page_ids
  if ids.len < 2: return
  for a in steps.get_elems:
    if a.subject != (PEDAL_ID, PEDAL_PAGE) or doc.step_missing(a) != "": continue
    let k = ids.find(cur_page())
    case a.step_kind
    of "next": page = ids[(k + 1) mod ids.len]
    of "prev": page = ids[(k - 1 + ids.len) mod ids.len]
    of "pick":
      if a{"option"}.kind == JString: page = a["option"].get_str
    else: discard

proc press(i: int, down: bool) =
  if sim == nil or sw_down[i - 1] == down: return
  sw_down[i - 1] = down
  if down:
    let c = doc.control(sw_slot(i), page_of(sw_slot(i)))
    if c != nil: follow_page(c{"on"}{"press"})
    sim.switch_down(i - 1)
  else: sim.switch_up(i - 1)
  redraw()

proc pad_press(key: string, down: bool) =
  ## A pad the pedal plays, pressed here (Play): its note to the pedal, as its
  ## controller would send it (Note On, velocity 127; Note Off).
  if sim == nil or (key in pad_down) == down: return
  if not doc.has_control(Slot(kind: "pad", pad: key)): return   # (the pedal's on any page: it says what it does here)
  let c = doc.control(Slot(kind: "pad", pad: key), page_of(Slot(kind: "pad", pad: key)))    # (this page's: where its press goes, if anywhere)
  let k = key.find('/')
  let g = doc.gear(key[0 ..< k])
  let p = g.find_part(key[k + 1 .. ^1])
  if p == nil: return
  let ch = clamp(g.pad_channel, 1, 16) - 1
  if down:
    pad_down.add key
    follow_page(c{"on"}{"press"})
    discard sim.send_midi_on(@[0x90 or ch, p.pad_note, 127], CONTROLLERS_PORT)
  else:
    pad_down.keep_it_if(it != key)
    discard sim.send_midi_on(@[0x80 or ch, p.pad_note, 0], CONTROLLERS_PORT)
  redraw()

const ENC_DETENT_DEG = 11.25     ## an encoder drawn turns this far a click: 16 ridges, 32 clicks a turn (as the simulator's)

proc spin(key: string, n: int) =
  ## An encoder drawn turned `n` clicks: its ridges move (animated, app.css).
  enc_angle[key] = enc_angle.get_or_default(key, 0.0) + float(n) * ENC_DETENT_DEG

proc enc_style(key: string): string = "--a:" & $enc_angle.get_or_default(key, 0.0) & "deg"

const ENC_LIT_MS = 140          ## an encoder drawn pushed stays down at least this long after (a click shows)

var enc_lit: Table[string, int] ## the encoders drawn pushed ("pedal", or a controller's "gear/part"), each by its push's number (its timer's)

proc enc_light(key: string, down: bool) =
  ## An encoder drawn pushed (sunk, darker: app.css), or let go a moment after.
  let n = enc_lit.get_or_default(key, 0) + 1
  if down:
    enc_lit[key] = n
    return
  discard set_timeout(proc () =
    if enc_lit.get_or_default(key, 0) == n - 1:
      enc_lit.del key
      redraw(), ENC_LIT_MS)

proc enc_knob_class(key: string): string = (if key in enc_lit: "encknob down" else: "encknob")

proc dial_turn(key: string, n: int) =
  ## A controller's knob or fader turned here (Play): what it would send, as
  ## its gear's Knobs turn says (a fader, or an absolute knob: where it is).
  if sim == nil or n == 0: return
  let k = key.find('/')
  let g = doc.gear(key[0 ..< k])
  let p = g.find_part(key[k + 1 .. ^1])
  if p == nil or p{"cc"} == nil: return
  let ch = clamp(g{"channel"}.get_int(1), 1, 16) - 1
  let cc = p["cc"].get_int
  if g.part_kind(p.part_id) == ENCODERS:                  # (a message a click, as a MiniLab's sends them)
    let clicks = clamp(n, -16, 16)
    spin(key, clicks)
    if doc.same_of(doc.dial_slot(key[0 ..< k], key[k + 1 .. ^1]), page_of(doc.dial_slot(key[0 ..< k], key[k + 1 .. ^1]))).kind == ENC_SLOT.kind:
      spin("pedal", clicks)                               # (the pedal's, which it turns, turns with it)
    for _ in 1 .. min(abs(n), 16): discard sim.send_midi_on(@[0xB0 or ch, cc, (if n > 0: 65 else: 63)], CONTROLLERS_PORT)
  elif g.part_kind(p.part_id) == FADERS or g.encoding == "absolute":
    let was = dial_pos.get_or_default(key, 64)
    if key notin dial_pos: discard sim.send_midi_on(@[0xB0 or ch, cc, was], CONTROLLERS_PORT)   # (where it is, first)
    let at = clamp(was + n, 0, 127)
    dial_pos[key] = at
    # (an absolute knob turned on past an end sends the end again, as a MiniLab 3's does)
    if at != was or (at in [0, 127] and g.part_kind(p.part_id) == DIALS):
      discard sim.send_midi_on(@[0xB0 or ch, cc, at], CONTROLLERS_PORT)
  elif g.encoding == "relative": discard sim.send_midi_on(@[0xB0 or ch, cc, clamp(64 + n, 1, 127)], CONTROLLERS_PORT)
  else: discard sim.send_midi_on(@[0xB0 or ch, cc, (if n > 0: min(n, 63) else: 128 + max(n, -64))], CONTROLLERS_PORT)
  redraw()

proc push(down: bool) =
  if sim == nil or push_down == down: return
  push_down = down
  enc_light("pedal", down)
  if down:
    follow_page(doc.control(ENC_SLOT, page_of(ENC_SLOT)){"on"}{"press"})
    sim.encoder_down()
  else: sim.encoder_up()
  redraw()

proc turn(dir: int) =
  if sim == nil: return
  let e = doc.control(ENC_SLOT, page_of(ENC_SLOT))
  if e{"turn"}.get_str == "page" and doc.paged:
    let ids = doc.page_ids
    page = ids[clamp(ids.find(cur_page()) + dir, 0, ids.len - 1)]
  spin("pedal", dir)
  sim.encoder_turn(dir, 1)
  redraw()

# An encoder on the drawing in Play, the pedal's or a controller's, as its own: dragged up
# or down, turned (a click every ENC_DRAG_PX); pressed without moving, pushed (held, the
# pedal times the hold as its own); let go at once, a click.
const
  ENC_DRAG_PX = 10.0
  ENC_HOLD_MS = 250             ## still this long: it's pushed (else a drag may come)

var
  enc_grab = ""                 ## the encoder held: "pedal", or a controller's ("gear/part")
  enc_grab_y = 0.0
  enc_moved, enc_pushed = false
  enc_grabs = 0                 ## (a press's number: its timer's)

proc enc_push(grab: string, down: bool) =
  if grab == "pedal":
    push(down)
    return
  if sim == nil: return
  let k = grab.find('/')
  let g = doc.gear(grab[0 ..< k])
  let p = g.find_part(grab[k + 1 .. ^1])
  if p == nil or p{"push_cc"} == nil: return
  enc_light(grab, down)
  if doc.same_of(doc.dial_slot(grab[0 ..< k], grab[k + 1 .. ^1]), page_of(doc.dial_slot(grab[0 ..< k], grab[k + 1 .. ^1]))).kind == ENC_SLOT.kind:
    enc_light("pedal", down)                              # (the pedal's, which it pushes, sinks with it)
  redraw()
  discard sim.send_midi_on(@[0xB0 or (clamp(g{"channel"}.get_int(1), 1, 16) - 1), p["push_cc"].get_int, (if down: 127 else: 0)], CONTROLLERS_PORT)

proc enc_turn(grab: string, n: int) =
  if grab == "pedal":
    for _ in 1 .. min(abs(n), 16): turn(if n > 0: 1 else: -1)
  else: dial_turn(grab, n)

proc enc_down(grab: string, y: float) =
  inc enc_grabs
  let n = enc_grabs
  (enc_grab, enc_grab_y, enc_moved, enc_pushed) = (grab, y, false, false)
  discard set_timeout(proc () =
    if enc_grabs == n and enc_grab != "" and not enc_moved and not enc_pushed:
      enc_pushed = true
      enc_push(enc_grab, true), ENC_HOLD_MS)

proc enc_move(y: float) =
  if enc_grab == "" or enc_pushed: return
  if not enc_moved and abs(enc_grab_y - y) < 4: return
  enc_moved = true
  let steps = int((enc_grab_y - y) / ENC_DRAG_PX)        # up turns it clockwise
  if steps == 0: return
  enc_grab_y -= float(steps) * ENC_DRAG_PX
  enc_turn(enc_grab, steps)

proc enc_up() =
  if enc_grab == "": return
  let grab = enc_grab
  enc_grab = ""
  if enc_pushed: enc_push(grab, false)
  elif not enc_moved:
    enc_push(grab, true)
    discard set_timeout(proc () = enc_push(grab, false), 60)

proc enc_cancel() =
  ## A touch on an encoder taken from the page (the browser's or the system's): let go, no click.
  if enc_grab == "": return
  if enc_pushed: enc_push(enc_grab, false)
  enc_grab = ""

const
  SCROLL_DETENT_PX = 12.0       ## a scroll this far over the pedal's screen is one detent
  SCROLL_MAX_STEPS = 6          ## at most this many from one scroll event (a wheel's notch)

var
  scroll_acc = 0.0                ## the screen's scroll, not yet a whole detent
  scroll_at = 0.0                 ## when it last scrolled (ms)

proc screen_scrolled(dy: float) =
  ## Scrolling over the pedal's screen turns its encoder: one detent per
  ## SCROLL_DETENT_PX, scrolling up turning it clockwise (a pause starts over;
  ## one event, e.g. a wheel's notch, turns it SCROLL_MAX_STEPS at most). (The
  ## pedal's page follows from what it streams, not from here.)
  if sim == nil: return
  let t = now_ms()
  if t - scroll_at > 300: scroll_acc = 0
  scroll_at = t
  scroll_acc -= dy
  var steps = 0
  while abs(scroll_acc) >= SCROLL_DETENT_PX and abs(steps) < SCROLL_MAX_STEPS:
    let dir = if scroll_acc > 0: 1 else: -1
    scroll_acc -= float(dir) * SCROLL_DETENT_PX
    steps += dir
  if abs(scroll_acc) >= SCROLL_DETENT_PX: scroll_acc = 0 # (past the cap: dropped)
  if steps != 0: sim.encoder_turn(if steps > 0: 1 else: -1, abs(steps))

const ENC_SCROLL_PX = 36.0      ## a scroll this far over the encoder is one detent

var enc_scroll = (acc: 0.0, at: 0.0)

proc encoder_scrolled(dy: float) =
  ## Scrolling over the encoder turns it, by how far (ENC_SCROLL_PX a detent), not by how many
  ## events (a trackpad sends dozens a second); the first after a pause turns it at once, so a
  ## wheel's notch is one detent. Down turns it counterclockwise.
  let t = now_ms()
  if t - enc_scroll.at > 300:
    enc_scroll = (acc: 0.0, at: t)
    turn(if dy > 0: -1 else: 1)
    return
  enc_scroll.at = t
  enc_scroll.acc -= dy
  if abs(enc_scroll.acc) >= ENC_SCROLL_PX:
    let dir = if enc_scroll.acc > 0: 1 else: -1
    enc_scroll.acc = clamp(enc_scroll.acc - float(dir) * ENC_SCROLL_PX, -ENC_SCROLL_PX + 1, ENC_SCROLL_PX - 1)
    turn(dir)

proc sim_hold() =
  ## What holding the encoder's push does, at once (no ring, no wait): home,
  ## it opens setup; elsewhere it goes back.
  if sim == nil: return
  sim.encoder_hold()

proc toe(j: int, down: bool) =
  if sim == nil or toe_down[j - 1] == down: return
  toe_down[j - 1] = down
  if down: follow_page(doc.control(exp_slot(j)){"on"}{"press"})
  sim.set_expression(j - 1, if down: 1.0 else: 0.0)
  redraw()

proc go_to_page(id: string) =
  ## The editor's page is the pedal's: here, and the pedal goes there too
  ## (SysEx PAGE). Its page events meanwhile are from before, so they're let
  ## be. A page it doesn't have yet (just added) goes once the upload that
  ## brings it is in (`page_in_step`); refused with none on its way, this
  ## follows the pedal again.
  page = id
  let k = doc.page_index(id)
  if not doc.paged or k < 0 or sim == nil: return
  if sim == pedal and not pedal_ready: return       # (another rig on it, till they're synced)
  let s = sim
  page_going = id
  s.link_set_page(k, proc (ok: bool) =
    if s != sim or page_going != id: return
    page_going = ""
    if ok: pedal_page = k
    else:
      let l = if pedal != nil: pedal_live else: sim_live
      if not l.coming and pedal_page in 0 ..< doc.page_ids.len: page = doc.page_ids[pedal_page]
    redraw())

proc page_in_step() =
  ## After an upload: the pedal's page is the one shown here (a page added,
  ## or the pages moved, changes which page its number is); a controller's
  ## page just added, it goes there too.
  if sim != nil:
    for gid in ctl_pages_coming:
      if doc.paged(gid): pedal_do(false, memory_name(gid, PEDAL_PAGE) & "=" & cur_page(gid))
    ctl_pages_coming = @[]
  if not doc.paged or page_going != "" or sim == nil: return
  let k = doc.page_index(cur_page())
  if k >= 0 and k != pedal_page: go_to_page(cur_page())
