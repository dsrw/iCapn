## The simulator: started, restarted, and what the pedal's stream says. (Part of main.nim, which
## includes it.)

# --- the simulator -----------------------------------------------------------------------------

proc reset_sliders(sel: cstring) {.importjs: "icapQAll(#).forEach((e) => { e.value = 0; })".}

proc starting_parts() =
  ## Parts not yet heard of, as the pedal starts them (the Pedal's own, and
  ## its page; its other built-in values aren't the rig's to show).
  for id in doc.gear_ids:
    let g = doc.gear(id)
    for t in g.toggles:
      if t.is_builtin: continue
      let k = memory_name(id, t.part_id)
      if k notin g_on: g_on[k] = t{"start"}.get_bool(false)
    for l in g.lists:
      let k = memory_name(id, l.part_id)
      let v = part_start(g, l)
      if k notin g_opt and v != nil: g_opt[k] = v.get_str
    if g.is_memory:
      for n in g.knobs:
        if n.is_builtin: continue
        let k = memory_name(id, n.part_id)
        if k notin g_knob: g_knob[k] = part_start(g, n).get_int

proc reset_state() =
  for j in 0 ..< MAX_JACKS: exp_pos[j] = 0
  reset_sliders("#left [data-exp]")
  g_on.clear
  g_opt.clear
  g_knob.clear
  g_pad.clear
  g_pad_out.clear
  g_pad_rgb.clear
  lab_said = LabScreen()
  lab_text = LabScreen()
  lab_popup_at = 0.0
  dial_pos.clear
  pads_link = 0
  starting_parts()

type
  Outgoing = enum
    ## The way out (`live_send`): the rig on its way to the pedal. Each move is
    ## one proc after `live_upload` (`send_wanted`, `send_starts`, `send_ends`,
    ## `send_refused`, `retry_due`, `unqueue`).
    OUT_IDLE              ## nothing
    OUT_QUEUED            ## a change, held till the change being read from it is in
                          ## (`unqueue`: the read's end sends it, merged with that)
    OUT_SENDING           ## an upload under way
    OUT_SENDING_AGAIN     ## ...and the rig changed again meanwhile: it goes next, as it is then
    OUT_WAITING           ## its menus refused one (someone's using them): sent again in
                          ## RETRY_MS (`retry`), or with the next change
  Incoming = enum
    ## The way in (`live_take`): a change made in its menus, read back. It
    ## doesn't wait on the way out: an upload and a read can be under way at once
    ## (`menus_changed`, `take_starts`, `take_ends`).
    IN_IDLE               ## nothing
    IN_MOVED              ## its menus changed the rig, not read yet (it wasn't live then,
                          ## or a read was under way): read before anything's sent
    IN_READING            ## being read
    IN_READING_AGAIN      ## ...and changed again meanwhile: read again next

  Live = ref object
    ## A pedal the document is kept in step with as either changes: the real
    ## one, or the simulator, the same way (PEDAL-CONNECT.md, "Kept in step").
    ## A change here goes to it as an upload; one made in its menus comes back
    ## (`live_take`) and never goes back to it; both at once are merged.
    to: JsSim
    is_sim: bool            ## the simulator
    sent: string            ## the rig's fingerprint it holds, as both sides know
    base: string            ## ...its config blob: what a change on both sides is merged against
    key: string             ## the document taken from it last (`rig_key`), and what it holds
    held: Upload            ## for that: sent as it is (a rig read back and split again isn't
                            ## the same bytes, which would send it back for nothing)
    mark: bool              ## taken here: tell it they're in step (the same rig, sent once its
                            ## menus are free: it changes nothing there but its synced version)
    seen: string            ## the fingerprint a real pedal said it held when last in step (INFO)
    outgoing: Outgoing
    retry: int              ## OUT_WAITING's timer (0 in every other state)
    told_busy: bool         ## its menus' hold-off said, once for the wait (till an upload
                            ## goes through, or fails)
    incoming: Incoming
    took_at: float          ## the last change taken from it, and the document it made:
    took: string            ## a run of them is one undo step

const PEDAL_RIG_OLD = "The pedal's rig was saved in an older format, so it can't be opened here. " &
                    "Sending this rig replaces it."

proc pedal_rig(p: JsSim): PedalRig
proc keep_on_pedal()
proc load_pedal_saved()
proc send_to_pedal()
proc open_text(t: string)
proc live_take(l: Live)
proc menus_changed(l: Live)
proc page_in_step()
proc pedal_do(toggle: bool, id: string)

const
  RETRY_MS = 1000         ## someone's using its menus: try again this often
  TAKE_RUN_MS = 5000.0    ## its menus' changes this close together are one undo step

var
  pedal_live: Live        ## the real pedal, once synced
  sim_live: Live          ## the simulator

proc pedal_input(kind: string, index, value: int)
proc select(t, id: string, push_history = false)

proc pedal_event(kind: cstring, index, value: int) =
  ## The pedal's stream (the simulator's, or a real one's): its memories
  ## (gear on, options, knobs) and its page, as the pedal has them; a switch
  ## pressed on it; a real one's edits made in its menus.
  if pedal != nil and sim == pedal and $kind in ["config"]:
    pedal_input($kind, index, value)
    return
  case $kind
  of "switch": discard     # (a press on the pedal plays, whatever clicks do here: never selects)
  of "state":
    if index < 0 or index >= sim_states.len: return
    let (id, names) = sim_states[index]
    let dot = id.find('.')
    if dot < 0: return
    let g = doc.gear(id[0 ..< dot])
    case g.part_kind(id[dot + 1 .. ^1])          # (a binding's own names and the like: no part)
    of TOGGLES: g_on[id] = value != 0
    of LISTS:
      if value notin 0 ..< names.len: return
      g_opt[id] = names[value]
      if id[dot + 1 .. ^1] == PEDAL_PAGE and id[0 ..< dot] != PEDAL_ID:   # a controller's page (its own)
        ctl_pages[id[0 ..< dot]] = names[value]
    of KNOBS:
      if value < 0 and not g.is_memory: return  # gear's knob not yet known
      g_knob[id] = value
    of PADS: g_pad[id] = value                  # the computer's color for it (PADS.md)
    else: return
  of "page":
    # The editor's page is the pedal's (a pedal with another rig on it: not yet).
    pedal_page = index
    if page_going != "" or (pedal != nil and sim == pedal and not pedal_ready): return
    let ids = doc.page_ids
    if index < 0 or index >= ids.len or ids.len < 2 or page == ids[index]: return
    page = ids[index]
  of "screen":                    # home, or not: the hold button's setup or back
    pedal_home = value == 0
  of "pads":                      # the pads' controller answering the pedal's Device Inquiry, or not
    pads_link = value
  of "calibrating":               # a jack being calibrated (Calibrate…): its reading, drawn
    if cal_jack == 0: return
  of "midi":                      # heard by the pedal: a pad's color (PADS.md), on any channel
    if value < 0: return
    let (st, n, v) = (value shr 16, (value shr 8) and 127, value and 127)
    if (st and 0xE0) != 0x80: return
    let c = if (st and 0xF0) == 0x90: pad_color((st and 15) + 1, v) else: 0
    var any = false
    for id, g in doc{"gear"}.get_fields:
      for p in g.pads:
        if p.pad_note == n and not doc.has_control(pad_slot(id, p.part_id)):   # (one it plays, on any page: a press)
          g_pad[memory_name(id, p.part_id)] = c
          any = true
    if not any: return
  of "config":                    # the simulator's menus changed the rig: as a real pedal's
    if (value and 1) == 0 or sim_live == nil or sim != sim_live.to: return
    sim_live.menus_changed()
  else: return
  redraw()

proc stop_sim() =
  if sim != nil and sim != pedal: sim.halt()
  sim = nil
  for i in 0 ..< MAX_SWITCHES: leds[i] = ""
  clear_screens()

proc sim_board_of(dv: Device): string =
  ## The board the simulator runs as for a rig drawn for this device: a shipped
  ## one's own key; one described in full, its description (the host engine builds
  ## the board from it: `board_from_description`); App, the STD10. One with no screen
  ## of its own is given one ("+screen"), so the editor draws what it would show.
  if not dv.present: ""
  else: (if dv.key == "": $device_json(dv) else: dv.key) & (if dv.screen: "" else: "+screen")

proc restart_sim() =
  ## Boot with what an upload stores: a fresh pedal with the document on it,
  ## on its first page.
  drawn = rig_device(doc)
  up = upload(sim_doc(doc))       # (as drawn now: `sim_doc`)
  stop_sim()
  reset_state()
  midi_log = @[]
  page_going = ""
  if pedal != nil:                # a real pedal stands in: never the emulator meanwhile
    sim = pedal                   # (on its own page: its stream says which)
    pedal_home = pedal.pedal_home_of
    let cols = pedal.pedal_leds
    for i in 0 ..< min(drawn.switches, cols.len): leds[i] = $cols[i]
    if pedal.has_mirror:          # its screen, live, where the simulator's was
      sim_image = new_image()
      pedal.attach_screen(sim_image, "screen")
    return
  page = if doc.paged: doc.page_ids[0] else: ""
  ctl_pages.clear()
  pedal_page = -1
  pedal_home = true               # (a fresh one boots home)
  if up.error != "" or not have_sim(): return
  if not sim_loaded():
    if not sim_loading:
      sim_loading = true
      sim_load_error = ""
      load_sim(proc (error: cstring) =
        sim_loading = false
        sim_load_error = $error
        if error == "" and sim == nil and pedal == nil: restart_sim()
        redraw())
    return
  if not has_element("left"):     # (the page not drawn yet: its first LEDs would redraw it)
    discard set_timeout(proc () = restart_sim(); redraw(), 50)
    return
  sim_image = new_image()
  var bytes: seq[int]
  for b in up.program: bytes.add int(b)
  sim = new_sim(sim_image, proc (cols: seq[cstring]) =
    var any = false
    for i in 0 ..< min(drawn.switches, cols.len):
      if leds[i] != $cols[i]:
        leds[i] = $cols[i]
        any = true
    if any: redraw(), bytes, byte_list(up.config), sim_board_of(drawn).cstring)
  sim_board = sim_board_of(drawn)
  sim.boot_fast()
  sim.start()
  sim.link_full_brightness()      # the pedal's own dimming isn't the rig's: show colors as they are
  sim_states = program_states(up.program)
  sim.link_subscribe(pedal_event)
  resend_sim_cal()
  sim_live = Live(to: sim, is_sim: true, sent: fp_hex(up.fingerprint), base: up.config)
