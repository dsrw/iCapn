## The document: every edit (undo, redo), the device it's drawn for, its problems, and the rigs
## kept here. (Part of main.nim, which includes it.)

# --- the document ------------------------------------------------------------------------------

proc restart_sim()
proc resend_sim_cal()

proc page_key(owner, id: string): string =
  ## A page as a selection's id: the pedal's its id, a controller's "<gear>/<page>".
  if owner == PEDAL_ID: id else: owner & "/" & id

proc page_split(key: string): (string, string) =
  ## A page selection's id: whose (the pedal, or a controller) and which.
  let k = key.find('/')
  if k < 0: (PEDAL_ID, key) else: (key[0 ..< k], key[k + 1 .. ^1])

proc page_ok(key: string): bool =
  let (owner, id) = page_split(key)
  (owner == PEDAL_ID or doc.gear(owner) != nil) and doc.page_index(id, owner) >= 0

proc valid_sel() =
  let ok = case sel.t
    of "gear": doc.gear(sel.id) != nil
    of "group": doc.group(sel.id) != nil
    of "page": page_ok(sel.id)
    else: true
  if not ok: sel = Sel()
  var keep: seq[Sel]
  for h in hist:
    if (h.t == "gear" and doc.gear(h.id) == nil) or (h.t == "group" and doc.group(h.id) == nil) or
       (h.t == "page" and not page_ok(h.id)): continue
    keep.add h
  hist = keep
  if group_edit != "" and doc.group(group_edit) == nil: group_edit = ""

var
  pedal_device: Device               ## the connected pedal's (READ target 3)
  pedal_device_known = false

proc own_device(d: JsonNode): bool =
  ## The rig says which device it's for (absent: drawn as an STD10 till one connects; "none":
  ## for none yet).
  d{"editor"}{"board"} != nil and d["editor"]["board"]{"key"}.get_str != NO_DEVICE

proc rig_device(d: JsonNode): Device =
  ## The device the rig is drawn for: its own, or for one that says none (or nothing), the
  ## connected pedal: added to the rig on connect, kept with its next change (`commit`).
  if pedal != nil and pedal_device_known and not d.own_device: pedal_device else: d.device

var probs_drawn: Device                ## the device the problems were found for (`device_problems`)

proc find_problems() =
  ## The rig's problems, what stops it running first (the ⚠ list's order, the app's too).
  let all = problems(doc, label_chars()) & device_problems(doc, drawn)
  probs = all.filter_it(it.blocks) & all.filter_it(not it.blocks)
  probs_drawn = drawn
  lacking = lacking_parts(drawn)

proc sim_doc(d: JsonNode): JsonNode =
  ## The rig as the simulator runs it: with no footswitches' labels on a device with no
  ## footswitches or no screen (This device, a headless board); on a headless board, the
  ## screen it's drawn with as one would be, Status when something changes too (Screen's panel
  ## offers there only the log; on This device, Status and the log).
  if drawn.present and drawn.screen: return d
  result = d.copy
  if result{"display"} == nil or result["display"].kind != JObject: result["display"] = new_j_object()
  result["display"]["switches"] = %false
  if drawn.present: result["display"]["status"] = %"changes"

proc changed() =
  drawn = rig_device(doc)
  find_problems()
  up = upload(sim_doc(doc))
  storage_set(cstring(RIG_KEY & doc.rig_id), cstring(doc.pretty))
  valid_sel()
  update_sim()

proc edit(f: proc (d: JsonNode))

proc adopt_device() =
  ## A connected pedal added to the rig open here, if it names none: kept with the rig
  ## (not an edit: nothing to undo, nothing the pedal gets). (One drawn as an STD10 for
  ## naming nothing stays so on an STD10.)
  if pedal != nil and pedal_device_known and doc.own_device and not doc.device.same_shape(pedal_device):
    let dv = pedal_device
    if not dv.present:            # (the plugin's engine: apple/PLUGIN.md, "One device")
      say("This rig is drawn for the " & doc.device.short_name & "; the plugin runs it as This device, with no footswitches of its own.",
          proc () = edit(proc (d: JsonNode) = d.set_device(dv)), "Draw it for This device")
      return
    say("This rig is drawn for the " & doc.device.short_name & ", not the " & dv.short_name &
        ": what the " & dv.short_name & " lacks does nothing.", proc () = edit(proc (d: JsonNode) = d.set_device(dv)),
        "Draw it for the " & dv.short_name)
    return
  if pedal == nil or not pedal_device_known or doc.own_device or syncing or
     (doc{"editor"}{"board"} == nil and pedal_device.key == "std10"): return
  doc.set_device(pedal_device)
  drawn = pedal_device
  storage_set(cstring(RIG_KEY & doc.rig_id), cstring(doc.pretty))

var
  live_step = false              ## a − or + held: each step drawn, not committed (`step_once`)
  live_from: JsonNode = nil      ## the document before a held − or +'s steps (nil: none held)

proc commit(d: JsonNode) =
  ## A new version of the document: one undo step. (JSON's == ignores the
  ## order of keys, which a reorder changes, so a match is checked as text.) A − or +
  ## held (`live_step`): only drawn (no undo step, nothing stored, the simulator as it
  ## was), committed once when it's let go.
  if live_step:
    if live_from == nil: live_from = doc
    doc = d
    return
  if pedal != nil and pedal_device_known and not d.own_device and
     not (d{"editor"}{"board"} == nil and pedal_device.key == "std10"):
    d.set_device(pedal_device)
  if d == doc and $d == $doc: return
  past.add doc
  if past.len > 200: past.delete 0
  future = @[]
  doc = d
  changed()

proc edit(f: proc (d: JsonNode)) =
  let d = doc.copy
  f(d)
  commit(d)

proc edit_ctl(s: Slot, f: proc (d, c: JsonNode)) =
  ## Change the control in a slot on the page shown (made if it isn't there). Its State as
  ## shown is written down first (`pin_state_from`): no edit changes it but State itself.
  let p = page_of(s)
  edit(proc (d: JsonNode) =
    let c = d.ensure_control(s, p)
    d.pin_state_from(c)
    f(d, c))

proc keep_synced(d, was: JsonNode) =
  ## The rig's sync history isn't part of an edit: undo and redo keep it.
  if was{"editor"}{"synced"} == nil: return
  if d{"editor"} == nil or d["editor"].kind != JObject: d["editor"] = new_j_object()
  d["editor"]["synced"] = was["editor"]["synced"].copy

proc undo() =
  if past.len == 0: return
  future.insert(doc, 0)
  doc = past.pop
  doc.keep_synced(future[0])
  changed()

proc redo() =
  if future.len == 0: return
  past.add doc
  doc = future[0]
  future.delete 0
  doc.keep_synced(past[^1])
  changed()

proc save_rigs() =
  storage_set(RIGS_KEY, cstring($(%*{"current": doc.rig_id, "order": rig_order})))

proc stored_rig(id: string): JsonNode =
  let t = $storage_get(cstring(RIG_KEY & id))
  if t == "": return nil
  try:
    result = parse_json(t)
    if version_error(result) != "": result = nil
  except: result = nil

proc rig_names(): seq[string] =
  for id in rig_order:
    let d = stored_rig(id)
    if d != nil: result.add d.rig_name

proc show(d: JsonNode) =
  ## Open a rig: its own undo history starts empty.
  doc = d
  past = @[]
  future = @[]
  sel = Sel()
  hist = @[]
  page = cur_page()
  picking = nil
  group_edit = ""
  open_menu = ""
  notice = ""                   # an Undo offered for another rig mustn't act on this one
  notice_act = nil
  rig_order.keep_it_if(it != d.rig_id)
  rig_order.insert(d.rig_id, 0)
  save_rigs()
  keep_id = if pedal != nil: d.rig_id else: ""   # opened while connected: kept on the pedal too
  keep_replace = 0
  stop_sim()                    # another rig: a fresh pedal, not this one's state
  pedal_ready = false           # (a real pedal: decided again, below)
  changed()
  pedal_sync()

proc open_rig(id: string) =
  if id == doc.rig_id: return
  let d = stored_rig(id)
  if d == nil:
    rig_order.keep_it_if(it != id)
    save_rigs()
    oops("That rig couldn't be read.")
    return
  if d.rig_id != id: d.set_rig_id(id)
  show(d)

proc first_rig(): JsonNode =
  ## A new user's rig: nothing in it, on no device yet (Start a rig offers one).
  result = new_doc("My rig")
  result.set_device(no_device())

proc example_rig(k: int): JsonNode =
  ## Example k, to open as a new rig: in the plugin drawn for This device, which is what the
  ## plugin runs (apple/PLUGIN.md, "One device").
  result = parse_json(EXAMPLE_DOCS[k][3])
  if in_plugin(): result.set_device(no_device())

proc all_names(): seq[string]

proc add_rig(d: JsonNode, name = "") =
  ## A new rig, opened. (Its id is new even when the file it came from had one.)
  var x = d
  if version_error(x) != "": x = parse_json(EXAMPLE_DOCS[0][3])
  x = x.copy
  x.set_rig_id($fresh_id())
  x["name"] = %unused_name(if name != "": name else: x.rig_name, all_names())
  show(x)

proc delete_rig(also: proc () = nil) =
  ## This rig goes (Undo brings it back, and `also`: the pedal's copy); the last opened
  ## before it opens.
  let gone = doc.copy
  if pedal != nil and pedal_state == "connected": deleted_rig = gone.rig_id   # (the pedal's: no question)
  storage_drop(cstring(RIG_KEY & doc.rig_id))
  rig_order.keep_it_if(it != doc.rig_id)
  var next: JsonNode = nil
  while next == nil and rig_order.len > 0:
    next = stored_rig(rig_order[0])
    if next == nil: rig_order.delete 0
  if next == nil: add_rig(first_rig())          # (none left: a start, as a new user's)
  else: show(next)
  say("Deleted “" & gone.rig_name & "”.", proc () =
    if also != nil: also()
    show(gone))

proc storage_changed(key: string) =
  ## Another tab changed the stored rigs: follow it (the rig open here, too).
  if key == RIGS_KEY:
    let t = $storage_get(RIGS_KEY)
    if t == "": return
    var order: seq[string]
    try:
      for x in parse_json(t){"order"}.get_elems: order.add x.get_str
    except: return
    order.keep_it_if(it != doc.rig_id)
    rig_order = @[doc.rig_id] & order
  elif key == RIG_KEY & doc.rig_id:
    let d = stored_rig(doc.rig_id)
    if d == nil: return
    if d != doc or $d != $doc:                 # (a reorder is a change too)
      show(d)
      say(if native_app() or in_plugin(): "This rig changed in another window or device: here it is now."
          else: "This rig changed in another tab: here it is now.")
  redraw()

proc start_rigs() =
  ## The rigs as stored (one of another version of the format isn't read: `stored_rig`).
  let t = $storage_get(RIGS_KEY)
  if t != "":
    try:
      for x in parse_json(t){"order"}.get_elems: rig_order.add x.get_str
    except: discard           # (in the browser a bad parse is a JS error, not a CatchableError)
  var d: JsonNode = nil
  if rig_order.len == 0:
    let ex = $url_example()
    for k, (id, _, _, _) in EXAMPLE_DOCS:
      if d == nil and (id == ex or ex == "*"): d = example_rig(k)
    if d == nil: d = first_rig()              # (a new user: an empty rig, and Start a rig)
    d.set_rig_id($fresh_id())
    show(d)
  else:
    while rig_order.len > 0:
      d = stored_rig(rig_order[0])
      if d != nil: break
      rig_order.delete 0
    if d == nil: add_rig(nil)
    else:
      if d.rig_id != rig_order[0]: d.set_rig_id(rig_order[0])
      show(d)
