## The advanced editor (ADVANCED-EDITOR.md), in Nim with Karax. The rig along
## the top (effects, groups, snapshots), the pedal on the stage, forms in the
## side panel. Every edit goes through `model` and can be undone; the document
## is compiled here, by the same compiler the pedal's programs come from.
##
##   nim js -d:release --path:web/vendor/karax -o:web/editor/app/app.js web/editor/app/main.nim

import std/[json, strutils, sequtils, tables]
import karax/[karax, karaxdsl, vdom, kdom]
import ./[model, check, lines]
import ../../../src/icaptain/rules/upload
import ../../../src/icaptain/models/[config, palette]
import ../../pedal/pedal

const
  Draft = "icapn-draft"
  ExampleFiles = [
    ("demo-pedal", static_read("../../../dsl/examples/demo-pedal.json")),
    ("snapshot-groups", static_read("../../../dsl/examples/snapshot-groups.json")),
    ("bridge-demo", static_read("../../../dsl/examples/bridge-demo.json"))]

type
  SelKind = enum sk_none, sk_effect, sk_group, sk_scene, sk_switch, sk_encoder, sk_expression
  Sel = object
    kind: SelKind
    id: string

# --- browser bits -----------------------------------------------------------------------

proc storage_get(key: cstring): cstring {.importjs: "(localStorage.getItem(#) || '')".}
proc storage_set(key, value: cstring) {.importjs: "localStorage.setItem(#, #)".}
proc set_timeout(cb: proc (), ms: int): int {.importjs: "setTimeout(#, #)".}
proc clear_timeout(t: int) {.importjs: "clearTimeout(#)".}
proc data_transfer_set(ev: Event, s: cstring) {.importjs: "((e, s) => (e.dataTransfer.setData('text/plain', s), e.dataTransfer.effectAllowed = 'move'))(#, #)".}
proc stop(ev: Event) {.importjs: "#.stopPropagation()".}
proc element_width(id: cstring): float {.importjs: "((e) => e ? e.clientWidth : 800)(document.getElementById(#))".}
proc on_resize(cb: proc ()) {.importjs: "window.addEventListener('resize', #)".}
proc when_fonts_ready(cb: proc ()) {.importjs: "(document.fonts ? document.fonts.ready.then(#) : null)".}
proc listen_keys(cb: proc (ev: Event)) {.importjs: "window.addEventListener('keydown', #)".}
proc key_z(ev: Event): bool {.importjs: "((e) => (e.metaKey || e.ctrlKey) && e.key.toLowerCase() === 'z')(#)".}
proc shift(ev: Event): bool {.importjs: "#.shiftKey".}
proc in_text(ev: Event): bool {.importjs: "((e) => !!(e.target && e.target.matches && e.target.matches('input[type=text], input:not([type]), textarea')))(#)".}
proc set_dom_value(n: VNode, v: cstring) {.importjs: "((n, v) => n.dom && (n.dom.value = v))(#, #)".}
proc blur_target(ev: Event) {.importjs: "#.target.blur()".}
proc key_of(ev: Event): cstring {.importjs: "#.key".}
proc in_menu(ev: Event): bool {.importjs: "((e) => !!(e.target && e.target.closest && e.target.closest('.ctxmenu')))(#)".}
proc client_x(ev: Event): float {.importjs: "#.clientX".}
proc client_y(ev: Event): float {.importjs: "#.clientY".}
proc listen_window(kind: cstring, cb: proc (ev: Event)) {.importjs: "window.addEventListener(#, #, true)".}

# --- the simulator: the real firmware in an emulated RP2040 (sim/web/sim.bundle.js) -----

type
  JsSim = ref object of RootObj
  JsImage = ref object of RootObj

proc have_sim(): bool {.importjs: "(typeof IcapSim !== 'undefined')".}
proc new_sim(image: JsImage, on_leds: proc (cols: seq[cstring]), program: seq[int], config: cstring): JsSim {.
  importjs: "new IcapSim({imageData: #, onLeds: (c) => #(c), store: {program: new Uint8Array(#), config: new TextEncoder().encode(#)}})".}
proc start(s: JsSim) {.importjs: "#.start()".}
proc boot_fast(s: JsSim) {.importjs: "#.bootFast()".}
proc halt(s: JsSim) {.importjs: "#.stop()".}
proc switch_down(s: JsSim, i: int) {.importjs: "#.switchDown(#)".}
proc switch_up(s: JsSim, i: int) {.importjs: "#.switchUp(#)".}
proc encoder_down(s: JsSim) {.importjs: "#.encoderDown()".}
proc encoder_up(s: JsSim) {.importjs: "#.encoderUp()".}
proc encoder_turn(s: JsSim, dir, steps: int) {.importjs: "#.encoderTurn(#, #)".}
proc set_expression(s: JsSim, j: int, f: float) {.importjs: "#.setExpression(#, #)".}
proc lcd_dirty(s: JsSim): bool {.importjs: "#.lcd.dirty".}
proc clear_dirty(s: JsSim) {.importjs: "#.lcd.dirty = false".}
proc take_midi(s: JsSim): seq[int] {.importjs: "#.takeMidi()".}
proc send_midi(s: JsSim, bytes: seq[int]): bool {.importjs: "#.sendMidi(#)".}
proc image_data(id: cstring): JsImage {.
  importjs: "((c) => c ? c.getContext('2d').createImageData(240, 240) : null)(document.getElementById(#))".}
proc paint(img: JsImage, id: cstring) {.
  importjs: "((i, c) => c && i && c.getContext('2d').putImageData(i, 0, 0))(#, document.getElementById(#))".}
proc clear_screen(id: cstring) {.
  importjs: "((c) => c && c.getContext('2d').clearRect(0, 0, 240, 240))(document.getElementById(#))".}
proc raf(cb: proc (t: float)) {.importjs: "requestAnimationFrame(#)".}

# --- the document and its history --------------------------------------------------------

var
  doc: JsonNode
  past, future: seq[JsonNode]
  sel: Sel
  toast = ""
  toast_timer = 0
  problem = ""                 ## why the document doesn't compile ("" when it does)
  dragging = ""                ## "effect:<id>" or "group:<id>" while dragging
  over = ""                    ## the drop target under it
  pd = new_pedal("screen")
  playing = false              ## Play: the pedal is the simulator
  sim: JsSim
  sim_image: JsImage
  sim_doc: JsonNode            ## the document the simulator booted with
  midi_log: seq[string]        ## what it sent, newest first
  effect_on: Table[string, bool]   ## effects the simulator turned on (from its MIDI)

proc say(text: string) =
  toast = text
  clear_timeout(toast_timer)
  toast_timer = set_timeout(proc () = toast = ""; redraw(), 4000)

proc save() =
  storage_set(Draft, cstring(doc.pretty))

proc restart_sim()

proc changed() =
  problem = check_doc(doc)
  save()
  if playing: restart_sim()

proc commit(d: JsonNode) =
  ## A new version of the document, one undo step.
  if d == doc: return
  past.add doc
  if past.len > 200: past.delete 0
  future = @[]
  doc = d
  changed()

proc commit(o: Outcome): bool =
  ## An edit that can be refused; true when it went through.
  if o.refused.len > 0:
    say("Can’t yet: used by " & o.refused.join(", ") & ".")
    return false
  commit(o.doc)
  true

proc undo() =
  if past.len == 0: return
  future.insert(doc, 0)
  doc = past.pop
  changed()

proc redo() =
  if future.len == 0: return
  past.add doc
  doc = future[0]
  future.delete 0
  changed()

# --- playing ---------------------------------------------------------------------------------

proc midi_text(bytes: seq[int]): seq[string] =
  ## Messages from a MIDI byte stream, as "CC 40 = 127 · ch 2".
  var k = 0
  while k < bytes.len:
    let st = bytes[k]
    if st < 0x80: inc k; continue
    let ch = " · ch " & $((st and 15) + 1)
    case st and 0xF0
    of 0xB0:
      if k + 2 < bytes.len: result.add "CC " & $bytes[k + 1] & " = " & $bytes[k + 2] & ch
      k += 3
    of 0xC0:
      if k + 1 < bytes.len: result.add "PC " & $bytes[k + 1] & ch
      k += 2
    of 0x90, 0x80:
      if k + 2 < bytes.len:
        result.add "Note " & $bytes[k + 1] & (if (st and 0xF0) == 0x90 and bytes[k + 2] > 0: " on " & $bytes[k + 2] else: " off") & ch
      k += 3
    of 0xF0:
      var e = k
      while e < bytes.len and bytes[e] != 0xF7: inc e
      result.add "SysEx, " & $(e - k + 1) & " bytes"
      k = e + 1
    else: k += 3

proc stop_sim() =
  if sim != nil: sim.halt()
  sim = nil
  for i in 0 ..< 10: pd.leds[i] = ""
  clear_screen("screen")

proc restart_sim() =
  ## Boot the simulator with what an upload of the document would store. It
  ## starts from the pedal's defaults each time: a fresh pedal with this on it.
  stop_sim()
  if problem != "": return
  let (program, config) = default_upload(doc)
  sim_image = image_data("screen")
  if sim_image == nil: return
  var bytes: seq[int]
  for b in program: bytes.add int(b)
  sim_doc = doc
  midi_log = @[]
  effect_on.clear
  sim = new_sim(sim_image, proc (cols: seq[cstring]) =
    var any = false
    for i in 0 ..< min(10, cols.len):
      if pd.leds[i] != $cols[i]:
        pd.leds[i] = $cols[i]; any = true
    if any: redraw(), bytes, cstring(config))
  sim.boot_fast()          # to the home screen at full speed, then in real time
  sim.start()

proc follow_effects(bytes: seq[int]) =
  ## Light the stompboxes the way the simulator's MIDI turns effects on and off.
  let default_ch = doc{"device", "default_channel"}.get_int(1)
  var k = 0
  while k + 2 < bytes.len:
    if (bytes[k] and 0xF0) != 0xB0: inc k; continue
    let ch = (bytes[k] and 15) + 1
    for id, b in doc{"bindings"}.obj:
      let m = b{"bypass"}
      if m != nil and m{"type"}.get_str == "cc" and m{"cc"}.get_int == bytes[k + 1] and
         m{"channel"}.get_int(default_ch) == ch:
        effect_on[id] = bytes[k + 2] == b{"on_value"}.get_int(127)
    k += 3

proc sim_frame(t: float) =
  if sim != nil:
    if sim.lcd_dirty:
      paint(sim_image, "screen")
      sim.clear_dirty
    let bytes = sim.take_midi
    follow_effects(bytes)
    let sent = midi_text(bytes)
    if sent.len > 0:
      for m in sent: midi_log.insert(m, 0)
      if midi_log.len > 60: midi_log.set_len 60
      redraw()
  raf(sim_frame)

proc set_playing(on: bool) =
  playing = on and have_sim()
  if playing: restart_sim() else: stop_sim()

proc pick(kind: SelKind, id = "") = sel = Sel(kind: kind, id: id)
proc picked(kind: SelKind, id: string): bool = sel.kind == kind and sel.id == id

proc load(d: JsonNode) =
  ## Start from a document (the draft, an example, a new pedal): standard
  ## switches' numbers become the things they're for, and older scenes become
  ## a snapshots group when that changes nothing.
  doc = adopt_scenes(adopt_messages(d, d{"device", "default_channel"}.get_int(1)))

proc valid_sel() =
  ## Drop a selection that no longer exists (after undo, say).
  case sel.kind
  of sk_effect:
    if doc{"bindings", sel.id} == nil: pick(sk_none)
  of sk_group:
    if doc.find_group(sel.id) == nil: pick(sk_none)
  of sk_scene:
    if doc{"scenes", sel.id} == nil: pick(sk_none)
  else: discard

# --- small inputs ---------------------------------------------------------------------------

proc text_input(value, label: string, on_commit: proc (v: string), cls = "in", placeholder = ""): VNode =
  ## Text that commits on change (blur or Enter), so each edit is one undo step.
  buildHtml(input(class = cls, value = value, `aria-label` = label, placeholder = placeholder)):
    proc onchange(ev: Event, n: VNode) = on_commit(($n.value).strip)
    proc onkeydown(ev: Event, n: VNode) =
      if ev.key_of == "Enter": ev.blur_target

proc num_text(n: JsonNode): string =
  if n == nil or n.kind != JInt: "" else: $n.get_int

proc num_input(value: JsonNode, label: string, on_commit: proc (v: JsonNode), lo = 0, hi = 127, placeholder = ""): VNode =
  ## A number; empty commits null.
  buildHtml(input(class = "in num", `type` = "number", min = $lo, max = $hi, value = num_text(value),
                  `aria-label` = label, placeholder = placeholder)):
    proc onchange(ev: Event, n: VNode) =
      let t = ($n.value).strip
      if t == "": on_commit(newJNull()); return
      var v = 0
      try: v = int(parse_float(t) + 0.5)
      except ValueError: return
      v = max(lo, min(hi, v))
      n.set_dom_value(cstring($v))
      on_commit(%v)

proc choice(value: string, options: seq[(string, string)], label: string, on_commit: proc (v: string), cls = "in"): VNode =
  buildHtml(select(class = cls, `aria-label` = label)):
    for (v, t) in options:
      option(value = v, selected = (v == value)): text t
    proc onchange(ev: Event, n: VNode) = on_commit($n.value)

proc channel_options(): seq[(string, string)] =
  result.add ("", "Default")
  for i in 1 .. 16: result.add ($i, $i)

proc msg_text(m: JsonNode): string =
  if m == nil: return "no message"
  let ch = if m{"channel"} != nil: " · ch " & $m["channel"].get_int else: ""
  case m{"type"}.get_str
  of "pc": "PC " & $m{"program"}.get_int & ch
  of "note": "Note " & $m{"note"}.get_int & ch
  else: "CC " & $m{"cc"}.get_int & ch

proc tint(id: string): string =
  ## A dark tint per effect, so the stompboxes are told apart.
  var h = 0'u32
  for c in id: h = h * 31 + uint32(ord(c))
  let hue = $(h mod 360)
  "light-dark(hsl(" & hue & " 30% 92%), hsl(" & hue & " 22% 17%))"

proc styled(n: VNode, css: string): VNode =
  n.set_attr("style", css)
  n

# --- making things ---------------------------------------------------------------------------

proc new_effect(gid = "", after = "") =
  ## A new effect: in group `gid` if given, right after `after` (the one
  ## whose + made it).
  let g = if gid == "": nil else: doc.find_group(gid)
  let before = if g != nil and g.is_snapshots and after != "": doc.item_after(gid, after) else: ""
  let r = doc.add_effect("Effect " & $(doc{"bindings"}.obj_len + 1), gid, before)
  commit(r.doc)
  pick(sk_effect, r.id)

proc next_group_name(): string = "Group " & $(doc{"groups"}.get_elems.len + 1)

proc new_group(): string =
  let r = doc.add_group(next_group_name())
  commit(r.doc)
  pick(sk_group, r.id)
  r.id

proc new_group_in(inside, after: string) =
  ## Another group right after `after` (the one whose + made it): in the
  ## snapshots group `inside`, or ("") along the rig.
  let r = doc.add_group(next_group_name())
  if not commit(r.doc.move_group(r.id, inside, r.doc.item_after(inside, after))): return
  pick(sk_group, r.id)

proc new_snapshot(gid: string) =
  let r = doc.add_snapshot(gid, "Snapshot " & $(doc.snapshots_of(gid).len + 1))
  commit(r.doc)
  pick(sk_scene, r.id)

# --- deleting ----------------------------------------------------------------------------------

var ctx_menu: tuple[what: string, x, y: float]   ## the right-click menu: what it's for ("effect:id", …), where

proc thing_name(what: string): string =
  ## "effect:id", "group:id" or "scene:id", by name.
  let parts = what.split(':', 1)
  if parts.len < 2: return ""
  case parts[0]
  of "effect": effect_name(doc, parts[1])
  of "group":
    let g = doc.find_group(parts[1])
    if g == nil: "" else: group_name(g)
  of "scene": scene_name(doc, parts[1])
  else: ""

proc delete_thing(what: string) =
  ## Delete an effect, group or snapshot ("effect:id", …). Undo brings it back.
  let parts = what.split(':', 1)
  if parts.len < 2: return
  let id = parts[1]
  let (outcome, kind) =
    case parts[0]
    of "effect": (doc.remove_effect(id), sk_effect)
    of "group": (doc.remove_group(id), sk_group)
    of "scene": (doc.remove_snapshot(id), sk_scene)
    of "switch": (doc.clear_switch(parse_int(id) + 1), sk_none)
    of "encoder": (doc.clear_control("encoder"), sk_none)
    of "expression": (doc.clear_control("expression", parse_int(id)), sk_none)
    else: return
  if commit(outcome) and sel.kind == kind and sel.id == id: sel = Sel(kind: sk_none)

proc selected_thing(): string =
  case sel.kind
  of sk_effect: "effect:" & sel.id
  of sk_group: "group:" & sel.id
  of sk_scene:
    if doc{"scenes", sel.id}{"group"} != nil: "scene:" & sel.id else: ""
  of sk_switch:
    if doc.find_switch(parse_int(sel.id) + 1) != nil: "switch:" & sel.id else: ""
  of sk_encoder:
    if doc.find_control("encoder") != nil: "encoder:1" else: ""
  of sk_expression:
    if doc.find_control("expression", parse_int(sel.id)) != nil: "expression:" & sel.id else: ""
  else: ""

proc minus(what: string): VNode =
  ## The − in a thing's top-left corner: deletes it (undo brings it back).
  let label = "Delete " & thing_name(what)
  buildHtml(button(class = "corner minus", `aria-label` = label, title = label)):
    text "−"
    proc onclick(ev: Event, v: VNode) =
      ev.stop
      delete_thing(what)

proc with_menu(n: VNode, what: string, sel_kind: SelKind, id: string): VNode =
  ## Right-click on `n` picks it and opens the menu for it.
  n.add_event_listener(EventKind.oncontextmenu, proc (ev: Event, v: VNode) =
    ev.prevent_default(); ev.stop
    sel = Sel(kind: sel_kind, id: id)
    ctx_menu = (what, ev.client_x, ev.client_y)
    redraw())
  n

proc context_menu(): VNode =
  if ctx_menu.what == "": return nil
  let what = ctx_menu.what
  result = buildHtml(tdiv(class = "ctxmenu", role = "menu")):
    button(role = "menuitem", class = "danger"):
      text "Delete " & thing_name(what)
      proc onclick(ev: Event, v: VNode) =
        ctx_menu.what = ""
        delete_thing(what)
  result = result.styled("left:" & $ctx_menu.x & "px;top:" & $ctx_menu.y & "px")

# --- dragging ---------------------------------------------------------------------------------

proc drag_kind(): string = dragging.split(':', 1)[0]
proc drag_id(): string = (if ':' in dragging: dragging.split(':', 1)[1] else: "")

proc end_drag() =
  dragging = ""; over = ""

proc drop_on(into, before: string) =
  ## Drop what's dragged into `into` ("" the rig, "+" a new group, else a
  ## group), before `before` (an effect or group id) or at the end.
  let kind = drag_kind()
  let id = drag_id()
  end_drag()
  if id == "" or id == before: return
  if kind == "effect":
    if into == "+":
      let r = doc.add_group(next_group_name())
      let m = r.doc.move_effect(id, r.id)
      if commit(m): pick(sk_group, r.id)
    else:
      discard commit(doc.move_effect(id, into, before))
  elif kind == "group":
    let target = if into == "+": "" else: into
    if target != "" and not doc.find_group(target).is_snapshots: return
    if target != "" and doc.find_group(id).is_snapshots: return   # one level
    discard commit(doc.move_group(id, target, before))

proc accepts(into: string): bool =
  ## Whether what's dragged can go into `into`.
  if dragging == "": return false
  case drag_kind()
  of "effect": return true
  else: discard
  # A group goes into a snapshots group, out to the rig, or before another;
  # a snapshots group only moves along the rig.
  if doc.find_group(drag_id()).is_snapshots: return into == ""
  into in ["", "+"] or doc.find_group(into).is_snapshots

proc drop_target(n: VNode, key, into: string, before = ""): VNode =
  ## Make `n` a place to drop into `into`; `key` lights it up.
  n.add_event_listener(EventKind.ondragover, proc (ev: Event, v: VNode) =
    if not accepts(into): return
    ev.prevent_default(); ev.stop
    if over != key:
      over = key
      redraw())
  n.add_event_listener(EventKind.ondrop, proc (ev: Event, v: VNode) =
    ev.prevent_default(); ev.stop
    drop_on(into, before)
    redraw())
  n

proc drag_source(n: VNode, what: string): VNode =
  n.set_attr("draggable", "true")
  n.add_event_listener(EventKind.ondragstart, proc (ev: Event, v: VNode) =
    ev.stop
    ev.data_transfer_set(cstring(what))
    dragging = what
    redraw())
  n.add_event_listener(EventKind.ondragend, proc (ev: Event, v: VNode) =
    if dragging != "":
      end_drag()
      redraw())
  n

# --- the rig -----------------------------------------------------------------------------------

proc tall_plus(label: string, act: proc ()): VNode =
  ## The narrow + where the first of something would go.
  buildHtml(button(class = "add narrow", `aria-label` = label, title = label)):
    text "+"
    proc onclick(ev: Event, v: VNode) = act()

proc stomp(id, into: string, plus_in = "-"): VNode =
  ## A stompbox. `plus_in` other than "-": this is the last of its row, with
  ## the + in its corner that adds another there.
  let b = doc["bindings"][id]
  let n = b{"params"}.get_elems.len
  var cls = "stomp"
  if picked(sk_effect, id): cls &= " sel"
  if dragging == "effect:" & id: cls &= " dragging"
  var btn = buildHtml(button(class = cls, `aria-pressed` = $picked(sk_effect, id))):
    span(class = (if playing and effect_on.get_or_default(id, false): "led on" else: "led"))
    bold: text effect_name(doc, id)
    small: text msg_text(effect_message(b))
    span(class = "knobs", `aria-hidden` = "true"):
      for k in 0 ..< n: italic()
    proc onclick(ev: Event, v: VNode) = pick(sk_effect, id)
  btn = btn.styled("background:" & tint(id))
  btn.set_attr("data-link", "effect:" & id)
  btn = btn.drag_source("effect:" & id).drop_target(if into == "": "-" else: into, into, id)
  btn = btn.with_menu("effect:" & id, sk_effect, id)
  result = buildHtml(tdiv(class = "slot")):
    btn
    minus("effect:" & id)
    if plus_in != "-":
      button(class = "corner", `aria-label` = "Add an effect", title = "Add an effect"):
        text "+"
        proc onclick(ev: Event, v: VNode) = new_effect(plus_in, id)

proc next_gear_name(): string =
  var k = 1
  for _, b in doc{"bindings"}.obj:
    if b.is_gear: inc k
  "Gear " & $k

proc new_gear() =
  let r = doc.add_gear(next_gear_name())
  commit(r.doc)
  pick(sk_effect, r.id)

proc gear_box(id: string, last: bool): VNode =
  ## Gear: a box of its actions (a DAW's Play and Stop, a keyboard's notes).
  let b = doc["bindings"][id]
  var cls = "stomp gear"
  if picked(sk_effect, id): cls &= " sel"
  var btn = buildHtml(button(class = cls, `aria-pressed` = $picked(sk_effect, id))):
    bold: text effect_name(doc, id)
    span(class = "acts"):
      for a in b{"actions"}.get_elems:
        small: text a{"name"}.get_str(a{"id"}.get_str)
    proc onclick(ev: Event, v: VNode) = pick(sk_effect, id)
  btn.set_attr("data-link", "effect:" & id)
  btn = btn.with_menu("effect:" & id, sk_effect, id)
  result = buildHtml(tdiv(class = "slot")):
    btn
    minus("effect:" & id)
    if last:
      button(class = "corner", `aria-label` = "Add gear", title = "Add gear"):
        text "+"
        proc onclick(ev: Event, v: VNode) = new_gear()

proc box_class(key: string, extra = ""): string =
  result = "box" & extra
  if over == key: result &= " over"

proc group_title(g: JsonNode): VNode =
  ## A box's title bar: its name (picks it; drag it by its name).
  let gid = g["id"].get_str
  var title = buildHtml(button(class = "title")):
    text group_name(g)
    proc onclick(ev: Event, v: VNode) = pick(sk_group, gid)
  title = title.drag_source("group:" & gid).with_menu("group:" & gid, sk_group, gid)
  result = buildHtml(h3): title

proc box_corners(g: JsonNode, last: bool, inside: string): seq[VNode] =
  ## A group's corner buttons: − (delete it), and + (another group beside
  ## it) on the last one.
  let gid = g["id"].get_str
  result.add minus("group:" & gid)
  if last:
    result.add buildHtml(button(class = "corner", `aria-label` = "Add a group", title = "Add a group")) do:
      text "+"
      proc onclick(ev: Event, v: VNode) = new_group_in(inside, gid)

proc member_box(g: JsonNode, inside = "", last = false): VNode =
  ## A one-at-a-time or any-combination group: its effects in a row.
  let gid = g["id"].get_str
  let members = g.members_of
  var extra = ""
  if picked(sk_group, gid): extra &= " sel"
  if members.len == 0: extra &= " empty"
  if inside != "": extra &= " nested"
  if dragging == "group:" & gid: extra &= " dragging"
  result = buildHtml(tdiv(class = box_class(gid, extra))):
    group_title(g)
    tdiv(class = "row"):
      if members.len == 0:
        tall_plus("Add an effect to " & group_name(g), proc () = new_effect(gid))
        p(class = "hint"): text "or drag effects here"
      for k, id in members: stomp(id, gid, if k == members.len - 1: gid else: "-")
    for c in box_corners(g, last, inside): c
  result.set_attr("data-link", "group:" & gid)
  # Effects drop into it; a dragged group drops beside it in its box.
  result.add_event_listener(EventKind.ondragover, proc (ev: Event, v: VNode) =
    if dragging == "": return
    if drag_kind() == "group" and (inside == "" or drag_id() == gid or doc.find_group(drag_id()).is_snapshots): return
    ev.prevent_default(); ev.stop
    let key = if drag_kind() == "group": inside else: gid
    if over != key:
      over = key
      redraw())
  result.add_event_listener(EventKind.ondrop, proc (ev: Event, v: VNode) =
    if dragging == "": return
    ev.prevent_default(); ev.stop
    if drag_kind() == "group": drop_on(inside, gid)
    else: drop_on(gid, "")
    redraw())

proc snapshot_tile(gid, sid: string, last: bool): VNode =
  var cls = "chip"
  if picked(sk_scene, sid): cls &= " sel"
  var chip = buildHtml(button(class = cls)):
    text scene_name(doc, sid)
    proc onclick(ev: Event, v: VNode) = pick(sk_scene, sid)
  chip = chip.with_menu("scene:" & sid, sk_scene, sid)
  chip.set_attr("data-link", "scene:" & sid)
  result = buildHtml(tdiv(class = "slot")):
    chip
    minus("scene:" & sid)
    if last:
      button(class = "corner", `aria-label` = "Add a snapshot", title = "Add a snapshot"):
        text "+"
        proc onclick(ev: Event, v: VNode) = new_snapshot(gid)

proc snapshots_box(g: JsonNode, last: bool): VNode =
  ## A snapshots group: what it contains (effects and groups), then its
  ## snapshots.
  let gid = g["id"].get_str
  let contents = doc.effects_first(g{"contains"}.get_elems.map_it(it.get_str))
  let snaps = doc.snapshots_of(gid)
  var last_effect, last_group = ""
  for x in contents:
    if doc.find_group(x) != nil: last_group = x
    elif doc{"bindings", x} != nil: last_effect = x
  var extra = " snaps"
  if picked(sk_group, gid) or (sel.kind == sk_scene and sel.id in snaps): extra &= " sel"
  result = buildHtml(tdiv(class = box_class(gid, extra))):
    group_title(g)
    tdiv(class = "row"):
      if contents.len == 0:
        tall_plus("Add an effect to " & group_name(g), proc () = new_effect(gid))
        p(class = "hint"): text "or drag effects and groups here"
      for x in contents:
        let inner = doc.find_group(x)
        if inner == nil:
          if doc{"bindings", x} != nil: stomp(x, gid, if x == last_effect: gid else: "-")
        else: member_box(inner, gid, x == last_group)
    tdiv(class = "row snaprow"):
      if snaps.len == 0:
        button(class = "add narrow short", `aria-label` = "Add a snapshot", title = "Add a snapshot"):
          text "+"
          proc onclick(ev: Event, v: VNode) = new_snapshot(gid)
      else:
        for k, sid in snaps: snapshot_tile(gid, sid, k == snaps.len - 1)
    for c in box_corners(g, last, ""): c
  result.set_attr("data-link", "group:" & gid)
  result = result.drop_target(gid, gid)

proc older_scenes_box(): VNode =
  ## Scenes in no group that couldn't become a snapshots group.
  var sids: seq[string]
  for sid, sc in doc{"scenes"}.obj:
    if sc{"group"} == nil: sids.add sid
  if sids.len == 0: return nil
  result = buildHtml(tdiv(class = "box", `data-link` = "scenes")):
    h3: span: text "Scenes"
    tdiv(class = "row"):
      for sid in sids:
        tdiv(class = "chip static"): text scene_name(doc, sid)
    p(class = "hint small"): text "These can't be changed here yet."

proc rig(): VNode =
  var loose, gear: seq[string]
  for id in doc{"bindings"}.obj.keys_list:
    if doc["bindings"][id].is_gear: gear.add id
    elif doc.group_of(id) == nil: loose.add id
  var top: seq[JsonNode]
  for g in doc{"groups"}.get_elems:
    if doc.box_of(g{"id"}.get_str) == nil: top.add g
  let older = older_scenes_box()
  var effects_box = buildHtml(tdiv(class = box_class("-"))):
    h3: span: text "Effects"
    tdiv(class = "row"):
      if loose.len == 0: tall_plus("Add an effect", proc () = new_effect())
      for k, id in loose: stomp(id, "", if k == loose.len - 1: "" else: "-")
  effects_box = effects_box.drop_target("-", "")
  var maker = buildHtml(button(class = "add narrow" & (if dragging != "": " drop" else: "") & (if over == "+": " over" else: ""),
                               `aria-label` = (if dragging != "": "Drop here for a new group" else: "Add a group"),
                               title = "Add a group")):
    text(if dragging.starts_with("effect:"): "New group" elif dragging != "": "Take out" else: "+")
    proc onclick(ev: Event, v: VNode) = discard new_group()
  maker = maker.drop_target("+", "+")
  buildHtml(section(class = "rig", `aria-label` = "Your rig")):
    effects_box
    for k, g in top:
      if g.is_snapshots: snapshots_box(g, k == top.len - 1)
      else: member_box(g, "", k == top.len - 1)
    if older != nil: older
    tdiv(class = "box gearbox"):
      h3: span: text "Gear"
      tdiv(class = "row"):
        if gear.len == 0: tall_plus("Add gear: a DAW, a keyboard, a looper…", proc () = new_gear())
        for k, id in gear: gear_box(id, k == gear.len - 1)
    # The narrow + makes the first group; once there's one, its corner + does.
    # While dragging it's always there: drop on it for a new group, or to take
    # a group out.
    if top.len == 0 or dragging != "":
      tdiv(class = "maker"): maker

# --- side panels --------------------------------------------------------------------------------

proc used_by(list: seq[string]): VNode =
  buildHtml(p(class = "note")):
    text(if list.len == 0: "Not used by any control yet." else: "Used by " & list.join(", ") & ".")

proc param_row(id: string, i: int, p: JsonNode): VNode =
  let pname = if p{"label"}.get_str != "": p["label"].get_str else: p{"id"}.get_str
  var num: JsonNode
  for k in ["cc", "program", "note"]:
    if p{"midi", k} != nil: num = p["midi"][k]; break
  buildHtml(tr):
    td: text_input(pname, "Param name", proc (v: string) =
      if v != "": commit(doc.update_param(id, i, %*{"label": v})))
    td: num_input(num, "Param CC", proc (v: JsonNode) =
      commit(doc.update_param(id, i, %*{"midi": {"number": (if v.kind == JNull: %0 else: v)}})))
    td: num_input(p{"min"}, "Min", proc (v: JsonNode) = commit(doc.update_param(id, i, %*{"min": v})), placeholder = "0")
    td: num_input(p{"max"}, "Max", proc (v: JsonNode) = commit(doc.update_param(id, i, %*{"max": v})), placeholder = "127")
    td: num_input(p{"default"}, "Starting value", proc (v: JsonNode) = commit(doc.update_param(id, i, %*{"default": v})), placeholder = "64")
    td:
      button(class = "btn link", `aria-label` = "Remove " & pname):
        text "✕"
        proc onclick(ev: Event, v: VNode) = commit(doc.remove_param(id, i))

proc action_row(id: string, i: int, a: JsonNode): VNode =
  let name = a{"name"}.get_str(a{"id"}.get_str)
  let m = a{"midi"}
  let typ = m{"type"}.get_str("cc")
  let key = number_key(typ)
  let vkey = if typ == "note": "velocity" else: "value"
  let upd = proc (patch: JsonNode) = commit(doc.update_action(id, i, %*{"midi": patch}))
  buildHtml(tr):
    td: text_input(name, "Action name", proc (v: string) =
      if v != "": commit(doc.update_action(id, i, %*{"name": v})))
    td: choice(typ, @[("cc", "CC"), ("pc", "PC"), ("note", "Note")], "Message type",
               proc (v: string) = upd(%*{"type": v}))
    td: num_input(m{key}, "Number", proc (v: JsonNode) = upd(%*{"number": (if v.kind == JNull: %0 else: v)}))
    td:
      if typ != "pc":
        num_input(m{vkey}, (if typ == "note": "Velocity" else: "Value"), proc (v: JsonNode) =
          upd(%*{vkey: (if v.kind == JNull: %0 else: v)}))
    td: choice(m{"channel"}.num_text, channel_options(), "Channel", proc (v: string) =
      upd(%*{"channel": (if v == "": newJNull() else: %parse_int(v))}))
    td:
      button(class = "btn link", `aria-label` = "Remove " & name):
        text "✕"
        proc onclick(ev: Event, v: VNode) = discard commit(doc.remove_action(id, i))

proc actions_table(id: string, b: JsonNode): VNode =
  buildHtml(tdiv):
    if b{"actions"}.get_elems.len > 0:
      table(class = "params actions"):
        thead:
          tr:
            th: text "Name"
            th: text "Sends"
            th: text "#"
            th: text "Value"
            th: text "Ch"
            th()
        tbody:
          for i, a in b["actions"].get_elems: action_row(id, i, a)
    tdiv:
      button(class = "btn"):
        text "+ action"
        proc onclick(ev: Event, v: VNode) =
          commit(doc.add_action(id, "Action " & $(b{"actions"}.get_elems.len + 1)).doc)

proc gear_panel(id: string): VNode =
  let b = doc{"bindings", id}
  buildHtml(tdiv(class = "panelbody")):
    tdiv(class = "kicker"): text "Gear"
    h2: text effect_name(doc, id)
    tdiv(class = "form"):
      span: text "Name"
      text_input(effect_name(doc, id), "Name", proc (v: string) =
        if v != "": commit(doc.update_effect(id, %*{"name": v})))
    h4: text "Actions"
    p(class = "note"): text "What a control can do to it: each sends one message."
    actions_table(id, b)
    used_by(doc.link_users("effect:" & id))
    tdiv:
      button(class = "btn danger"):
        text "Delete gear"
        proc onclick(ev: Event, v: VNode) =
          if commit(doc.remove_effect(id)): pick(sk_none)

proc effect_panel(id: string): VNode =
  let b = doc{"bindings", id}
  if b == nil: return buildHtml(tdiv())
  if b.is_gear: return gear_panel(id)
  let m = if effect_message(b) != nil: effect_message(b) else: %*{"type": "cc", "cc": 0}
  let typ = m{"type"}.get_str("cc")
  let g = doc.group_of(id)
  let numkey = number_key(typ)
  let set_msg = proc (patch: JsonNode) = commit(doc.update_message(id, patch))
  let is_bypass = b{"bypass"} != nil or b{"select"} == nil
  buildHtml(tdiv(class = "panelbody")):
    tdiv(class = "kicker"): text "Effect" & (if g != nil: " in " & group_name(g) else: "")
    h2: text effect_name(doc, id)
    tdiv(class = "form"):
      span: text "Name"
      text_input(effect_name(doc, id), "Name", proc (v: string) =
        if v != "": commit(doc.update_effect(id, %*{"name": v})))
      span: text "Sends"
      tdiv(class = "row"):
        choice(typ, @[("cc", "CC"), ("pc", "PC"), ("note", "Note")], "Message type",
               proc (v: string) = set_msg(%*{"type": v}))
        num_input(m{numkey}, (if typ == "pc": "Program" elif typ == "note": "Note" else: "CC number"),
                  proc (v: JsonNode) = set_msg(%*{"number": (if v.kind == JNull: %0 else: v)}))
        choice(m{"channel"}.num_text, channel_options(), "Channel", proc (v: string) =
          set_msg(%*{"channel": (if v == "": newJNull() else: %parse_int(v))}))
      if is_bypass and typ == "cc":
        span: text "On / off"
        tdiv(class = "row"):
          num_input(b{"on_value"}, "Value for on", proc (v: JsonNode) =
            commit(doc.update_effect(id, %*{"on_value": v})), placeholder = "127")
          num_input(b{"off_value"}, "Value for off", proc (v: JsonNode) =
            commit(doc.update_effect(id, %*{"off_value": v})), placeholder = "0")
      span: text "Pedal"
      tdiv(class = "row"):
        if b{"position"} != nil:
          num_input(b["position"]{"cc"}, "Position CC", proc (v: JsonNode) =
            if v.kind == JNull: commit(doc.update_effect(id, %*{"position": nil}))
            else: commit(doc.update_effect(id, %*{"position": set_message(b["position"], %*{"number": v})})))
          span(class = "note"): text "CC an expression pedal sends its position on"
        else:
          button(class = "btn link"):
            text "+ an expression pedal controls it"
            proc onclick(ev: Event, v: VNode) =
              var pos = %*{"type": "cc", "cc": free_cc(doc)}
              if m{"channel"} != nil: pos["channel"] = m["channel"]
              commit(doc.update_effect(id, %*{"position": pos}))
    h4: text "Params"
    p(class = "note"): text "The knobs a switch can edit when it's held."
    if b{"params"}.get_elems.len > 0:
      table(class = "params"):
        thead:
          tr:
            th: text "Name"
            th: text "CC"
            th: text "Min"
            th: text "Max"
            th: text "Start"
            th()
        tbody:
          for i, p in b["params"].get_elems: param_row(id, i, p)
    tdiv:
      button(class = "btn"):
        text "+ param"
        proc onclick(ev: Event, v: VNode) =
          commit(doc.add_param(id, "Param " & $(b{"params"}.get_elems.len + 1)))
    h4: text "Actions"
    p(class = "note"): text "Besides on and off: other messages a control can send it (tap tempo, say)."
    actions_table(id, b)
    used_by(doc.link_users("effect:" & id, uses(doc).effects.get_or_default(id, @[])))
    tdiv:
      button(class = "btn danger"):
        text "Delete effect"
        proc onclick(ev: Event, v: VNode) =
          if commit(doc.remove_effect(id)): pick(sk_none)

const Modes = @[("radio", "One at a time"), ("set", "Any combination"), ("scenes", "Snapshots")]

proc group_panel(gid: string): VNode =
  let g = doc.find_group(gid)
  if g == nil: return buildHtml(tdiv())
  let note =
    case g.kind_of
    of "scenes": "Each snapshot sets the effects in this box on or off, and picks one in each one-at-a-time group in it. Drag effects and groups in."
    of "set": "These effects just stay together; any of them can be on."
    else: "Turning one of these on turns the others off."
  buildHtml(tdiv(class = "panelbody")):
    tdiv(class = "kicker"): text "Group"
    h2: text group_name(g)
    tdiv(class = "form"):
      span: text "Name"
      text_input(group_name(g), "Group name", proc (v: string) =
        if v != "": commit(doc.rename_group(gid, v)))
      span: text "Mode"
      choice(g.kind_of, Modes, "Mode", proc (v: string) = discard commit(doc.set_group_kind(gid, v)))
    p(class = "note"): text note
    used_by(doc.link_users("group:" & g["id"].get_str, group_uses(doc, g)))
    tdiv:
      button(class = "btn danger"):
        text "Delete group"
        proc onclick(ev: Event, v: VNode) =
          if commit(doc.remove_group(gid)): pick(sk_none)

proc cell(gid, sid, eid: string): VNode =
  let on = doc.snapshot_on(sid, eid)
  buildHtml(td):
    button(class = "cell " & (if on: "on" else: "off"),
           `aria-label` = effect_name(doc, eid) & " in " & scene_name(doc, sid) & ": " & (if on: "on" else: "off")):
      text(if on: "On" else: "Off")
      proc onclick(ev: Event, v: VNode) = commit(doc.set_snapshot_effect(sid, eid, not on))

proc pick_cell(sid, group_id: string): VNode =
  let g = doc.find_group(group_id)
  var opts = @[("", "Leave")]
  for v, e in g{"members"}.obj: opts.add (v, effect_name(doc, e.get_str))
  buildHtml(td):
    choice(doc.scene_pick(sid, group_id), opts, group_name(g) & " in " & scene_name(doc, sid),
           proc (v: string) = commit(doc.set_scene_pick(sid, group_id, v)))

proc name_cell(sid: string): VNode =
  buildHtml(th(class = "sc" & (if picked(sk_scene, sid): " sel" else: ""))):
    text_input(scene_name(doc, sid), "Snapshot name", proc (v: string) =
      if v != "": commit(doc.rename_scene(sid, v)))

proc delete_cell(sid: string): VNode =
  buildHtml(td):
    button(class = "btn link danger"):
      text "Delete"
      proc onclick(ev: Event, v: VNode) =
        if commit(doc.remove_snapshot(sid)): pick(sk_none)

proc snapshot_panel(sid: string): VNode =
  let gid = doc{"scenes", sid}{"group"}.get_str
  let g = doc.find_group(gid)
  if g == nil: return buildHtml(tdiv())
  let snaps = doc.snapshots_of(gid)
  let effects = doc.managed_by(gid)
  let groups = doc.picked_in(gid)
  var grid = buildHtml(table):
    thead:
      tr:
        th()
        for s in snaps: name_cell(s)
    tbody:
      for x in groups:
        tr:
          td(title = group_name(doc.find_group(x))): text group_name(doc.find_group(x))
          for s in snaps: pick_cell(s, x)
      for e in effects:
        tr:
          td: text effect_name(doc, e)
          for s in snaps: cell(gid, s, e)
      tr:
        td()
        for s in snaps: delete_cell(s)
  grid = grid.styled("min-width:calc(100px + " & $snaps.len & " * 72px)")
  buildHtml(tdiv(class = "panelbody")):
    tdiv(class = "kicker"): text "Snapshots in " & group_name(g)
    h2: text scene_name(doc, sid)
    p(class = "note"): text "Each snapshot sets everything in " & group_name(g) &
      ": the effects on or off, and a pick in each one-at-a-time group (or leaves it)."
    tdiv(class = "grid"): grid
    if effects.len == 0 and groups.len == 0:
      p(class = "note"): text "Drag effects and groups into " & group_name(g) & " first."

# --- switches ----------------------------------------------------------------------------------

let pal = default_palette()
var colour_open = ""      ## which colour picker is open in the switch panel ("on_color", …)

proc swatch_hex(i: int): string =
  if i < 1 or i > pal.count: "#000000" else: "#" & pal.resolve(i).to_hex

proc palette_chip(key: string, i, value: int, on_pick: proc (i: int)): VNode =
  ## One colour in the palette (its own proc, so each click knows its colour).
  result = buildHtml(button(class = "chipcol" & (if i == value: " on" else: ""), role = "option",
                            title = "#" & $i, `aria-label` = "Colour " & $i, `aria-selected` = $(i == value))):
    proc onclick(ev: Event, v: VNode) =
      colour_open = ""
      on_pick(i)
  result = result.styled("background:" & swatch_hex(i))

proc colour_field(key: string, value: int, label: string, on_pick: proc (i: int), hex = ""): VNode =
  ## A palette colour: the swatch and its number; clicking opens the palette.
  ## `key` tells the pickers on one panel apart; `hex` shows a colour that
  ## isn't in the palette (`value` 0).
  let open = colour_open == key
  result = buildHtml(tdiv(class = "colour")):
    button(class = "btn swatchbtn", `aria-label` = label & ": colour " & $value, `aria-expanded` = $open):
      span(class = "swatch"): discard
      text(if value > 0: "Colour " & $value elif hex != "": "#" & hex & " (not in the palette)" else: "Not in the palette")
      proc onclick(ev: Event, v: VNode) =
        colour_open = if open: "" else: key
    if open:
      tdiv(class = "palette", role = "listbox", `aria-label` = label):
        for i in 1 .. pal.count: palette_chip(key, i, value, on_pick)
  discard result[0][0].styled("background:" & (if value == 0 and hex != "": "#" & hex else: swatch_hex(value)))

proc switch_colour(n: int, key: string, value: int, label: string): VNode =
  colour_field(key, value, label, proc (i: int) = commit(doc.update_switch(n, %*{key: i})))

proc names_form(n: int, c: JsonNode): VNode =
  let upd = proc (patch: JsonNode) = commit(doc.update_switch(n, patch))
  buildHtml(tdiv(class = "form")):
    span: text "Name"
    text_input(switch_title(c, n), "Name", proc (v: string) = upd(%*{"name": v}))
    span: text "Short name"
    tdiv(class = "row"):
      text_input(c{"short"}.get_str, "Short name", proc (v: string) = upd(%*{"short": v}),
                 cls = "in short", placeholder = switch_title(c, n))
      span(class = "note"): text "Up to 4 letters for the main screen; left empty, it shows the name"

proc icon_button(label, glyph: string, enabled: bool, act: proc ()): VNode =
  buildHtml(button(class = "btn icon", `aria-label` = label, title = label, disabled = not enabled)):
    text glyph
    proc onclick(ev: Event, v: VNode) = act()

proc switch_effect_options(): seq[(string, string)] =
  result.add ("", "Nothing")
  for id, b in doc{"bindings"}.obj:
    if b{"bypass"} != nil: result.add (id, effect_name(doc, id))
  result.add ("+", "A new effect")

proc action_chip(n: int, c: JsonNode, key: string, i: int, r: JsonNode): VNode =
  ## One of a standard switch's actions: what it is, and the message it sends.
  let rs = c{key}.get_elems
  let m = action_message(doc, r)
  buildHtml(tdiv(class = "stepwords")):
    button(class = "btn link", title = "Open " & effect_name(doc, r{"ref"}.get_str)):
      text doc.action_name(r)
      proc onclick(ev: Event, v: VNode) = pick(sk_effect, r{"ref"}.get_str)
    span(class = "note"): text(if m != nil: send_text(m) else: "missing")
    icon_button("Take this out", "−", true, proc () =
      var ys = rs
      ys.delete i
      commit(doc.update_switch(n, %*{key: (if ys.len == 0: newJNull() else: %ys)})))

proc actions_editor(n: int, c: JsonNode, key, label: string): VNode =
  let rs = c{key}.get_elems
  var opts = @[("", "+ action…")]
  for (k, name) in doc.all_actions: opts.add (k, name)
  opts.add ("+", "New gear")
  buildHtml(tdiv(class = "msggroup")):
    span(class = "note"): text label
    for i, r in rs: action_chip(n, c, key, i, r)
    select(class = "in inl", `aria-label` = "Add an action"):
      for (v, t) in opts:
        option(value = v, selected = (v == "")): text t
      proc onchange(ev: Event, sn: VNode) =
        let v = $sn.value
        cast[InputElement](ev.target).value = ""    # back to "+ action…"
        if v == "": return
        var d = doc
        var r: JsonNode
        if v == "+":
          let g = d.add_gear(next_gear_name())
          d = g.doc
          r = %*{"ref": g.id, "action": "go"}
        else:
          let parts = v.split('/', 1)
          r = %*{"ref": parts[0], "action": parts[1]}
        commit(d.update_switch(n, %*{key: rs & @[r]}))

proc press_form(n: int, c: JsonNode): VNode =
  ## What a standard switch does when pressed: the effect it controls, and
  ## actions it also does.
  let upd = proc (patch: JsonNode) = commit(doc.update_switch(n, patch))
  let mode = c{"mode"}.get_str("toggle")
  let eff = c{"effect"}.get_str
  let b = doc{"bindings", eff}
  var mode_opts = @[("toggle", "Toggles on and off"), ("momentary", "On while held down"),
                    ("disabled", "Nothing")]
  if mode == "pad": mode_opts.add ("pad", "Plays a pad")
  buildHtml(tdiv(class = "form")):
    span: text "It"
    choice(mode, mode_opts, "What it does", proc (v: string) = upd(%*{"mode": v}))
    if mode == "pad":
      span()
      span(class = "note"): text "On a connected pad controller. Set that up on the pedal."
    elif mode != "disabled":
      span: text(if mode == "toggle": "Turns" else: "Holds on")
      tdiv(class = "row"):
        choice(eff, switch_effect_options(), "Effect", proc (v: string) =
          if v == "+":
            let r = doc.add_effect(switch_title(c, n))
            commit(r.doc.update_switch(n, %*{"effect": r.id}))
          else: upd(%*{"effect": (if v == "": newJNull() else: %v)}))
        if b != nil and b{"bypass"} != nil:
          let m = b["bypass"]
          if m{"type"}.get_str("cc") == "cc":
            span(class = "lbl"): text "CC"
            num_input(m{"cc"}, "Its CC", proc (v: JsonNode) =
              commit(doc.update_message(eff, %*{"number": (if v.kind == JNull: %0 else: v)})))
            choice(m{"channel"}.num_text, channel_options(), "Its channel", proc (v: string) =
              commit(doc.update_message(eff, %*{"channel": (if v == "": newJNull() else: %parse_int(v))})))
          else:
            span(class = "note bad"): text "On the pedal a switch needs an effect turned on and off by a CC"
      if b != nil:
        span()
        span(class = "note"): text(
          (if mode == "toggle": "On and off" else: "On while held") & "; its CC is " &
          effect_name(doc, eff) & "'s, so changing it changes it for every control")
      span: text "Also"
      tdiv(class = "msgs"):
        actions_editor(n, c, "on_actions", if mode == "toggle": "When on" else: "When pressed")
        actions_editor(n, c, "off_actions", if mode == "toggle": "When off" else: "When let go")

proc light_form(n: int, c: JsonNode): VNode =
  let upd = proc (patch: JsonNode) = commit(doc.update_switch(n, patch))
  let fb = c{"feedback_mode"}.get_str("midi")
  let eff = c{"effect"}.get_str
  var opts = @[("auto", "Whether it's on")]
  if eff != "" or fb == "midi":
    opts.add ("midi", "Whether " & (if eff != "": effect_name(doc, eff) else: "its effect") & " is on, from MIDI coming in")
  opts.add ("disabled", "Nothing")
  buildHtml(tdiv(class = "form")):
    span: text "Shows"
    choice(fb, opts, "Light", proc (v: string) = upd(%*{"feedback_mode": v}))
    if fb != "disabled":
      span: text "On"
      switch_colour(n, "on_color", c{"on_color"}.get_int(2), "On colour")
      span: text "Off"
      switch_colour(n, "off_color", c{"off_color"}.get_int(1), "Off colour")

proc light_view(c: JsonNode): VNode =
  let rule = doc.light_rule(c)
  buildHtml(ul(class = "steps")):
    if rule.len == 0:
      li: text "Set by its steps, or off"
    for (col, words) in rule:
      li:
        if col != "":
          var dot = buildHtml(span(class = "swatch"))
          dot = dot.styled("background:#" & col)
          dot
          text " " & words
        else:
          text humanize_first(words)

# The steps a switch takes, edited in place: each item a sentence with its
# pickers, moved with ↑ ↓ and taken out with −. "+ step" adds one; the first
# one added to a standard switch makes it steps (the model keeps it doing the
# same job), and taking the extras out again makes it standard.

var step_menu = ""               ## the open "+ step" menu ("n:event:case")
var when_menu = 0                ## the switch whose "+ When…" menu is open
var new_when = (n: 0, ev: "")    ## a "when…" just added, shown before it has steps

const EventOrder = ["press", "release", "hold", "doubletap"]

proc effect_options(): seq[(string, string)] =
  ## The effects a step can turn on and off (not gear).
  for id, b in doc{"bindings"}.obj:
    if not b.is_gear: result.add (id, effect_name(doc, id))

proc pick_groups(): seq[(string, string)] =
  ## Groups a step can pick in: one at a time, and snapshots.
  for g in doc{"groups"}.get_elems:
    if (g.is_radio or g.is_snapshots) and g{"state"} != nil: result.add (g{"id"}.get_str, group_name(g))

proc group_values(gid: string): seq[(string, string)] =
  let g = doc.find_group(gid)
  if g == nil: return
  if g.is_snapshots:
    for sid in doc.snapshots_of(gid): result.add (sid, scene_name(doc, sid))
  else:
    for v, e in g{"members"}.obj: result.add (v, effect_name(doc, e.get_str))

proc first_value(gid: string): string =
  let vs = group_values(gid)
  if vs.len > 0: vs[0][0] else: ""

proc send_editor(m: JsonNode, on_change: proc (m: JsonNode), pos_ok = false): VNode =
  ## A message to send: its kind, number, value and channel. With `pos_ok`
  ## (a pedal), the value can be where the pedal is.
  let typ = m{"type"}.get_str("cc")
  let key = number_key(typ)
  let vkey = if typ == "note": "velocity" else: "value"
  let upd = proc (patch: JsonNode) =
    let x = m.copy
    for k, v in patch:
      if v.kind == JNull:
        if x.has_key(k): x.delete k
      else: x[k] = v
    on_change(x)
  let ch = m{"channel"}
  buildHtml(span(class = "stepwords")):
    span: text "Send"
    choice(typ, @[("cc", "CC"), ("pc", "Program"), ("note", "Note")], "Message", proc (v: string) =
      let x = %*{"type": v}
      x[number_key(v)] = %m{key}.get_int
      if ch != nil: x["channel"] = ch
      if v == "cc": x["value"] = %127
      if v == "note": x["velocity"] = %127
      on_change(x), cls = "in inl")
    num_input(m{key}, "Number", proc (v: JsonNode) = upd(%*{key: (if v.kind == JNull: %0 else: v)}))
    if typ != "pc":
      span: text(if typ == "note": "velocity" else: "=")
      let follows = m{vkey} == %*{"input": "position"}
      if pos_ok:
        choice((if follows: "pos" else: "num"), @[("num", "a number"), ("pos", "where the pedal is")], "Value is",
               proc (v: string) = upd(%*{vkey: (if v == "pos": %*{"input": "position"} else: %127)}), cls = "in inl")
      if not follows:
        num_input(m{vkey}, "Value", proc (v: JsonNode) = upd(%*{vkey: (if v.kind == JNull: %0 else: v)}))
    span: text "on channel"
    choice((if ch != nil and ch.kind == JInt: $ch.get_int else: ""), channel_options(), "Channel",
           proc (v: string) = upd(%*{"channel": (if v == "": newJNull() else: %parse_int(v))}), cls = "in inl")

proc memory_options(modes: bool): seq[(string, string)] =
  ## Memories of their own: with modes, or on/off.
  for (id, name) in free_memories(doc):
    if (doc.mode_values(id).len > 0) == modes: result.add (id, name)

proc step_list_view(n: int, c: JsonNode, w: Where, xs: JsonNode): VNode

proc cond_editor(n: int, c: JsonNode, w: Where, start: int, cond: JsonNode): VNode =
  ## "If [subject] is [state]", or the condition in words when it's not that simple.
  let (simple, subject, state) = doc.cond_of(c, cond)
  let set_cond = proc (x: JsonNode) = discard commit(doc.set_step_field(n, w, start, "cond", x))
  buildHtml(span(class = "stepwords")):
    span: text "If"
    if simple:
      choice(subject, doc.cond_subjects(c), "Condition", proc (v: string) =
        set_cond(doc.make_cond(c, v, doc.subject_values(v)[0][0])), cls = "in inl")
      span: text "is"
      choice(state, doc.subject_values(subject), "State", proc (v: string) =
        set_cond(doc.make_cond(c, subject, v)), cls = "in inl")
    else:
      span: text doc.cond_text(cond)

proc step_row(n: int, c: JsonNode, w: Where, xs: JsonNode, idx, total: int, it: StepItem): VNode =
  let replace = proc (j: Job) = discard commit(doc.replace_step(n, w, it.start, it.count, j))
  let step = xs[it.start]
  buildHtml(li(class = "steprow")):
    tdiv(class = "stepmain"):
      tdiv(class = "stepwords"):
        case it.kind
        of "flip", "turn_on", "turn_off":
          choice(it.kind, @[("flip", "Flip"), ("turn_on", "Turn on"), ("turn_off", "Turn off")], "What to do",
                 proc (v: string) = replace(Job(kind: v, effect: it.effect)), cls = "in inl")
          choice(it.effect, effect_options(), "Effect",
                 proc (v: string) = replace(Job(kind: it.kind, effect: v)), cls = "in inl")
        of "pick":
          span: text(if doc.find_group(it.group) != nil and doc.find_group(it.group).is_snapshots: "Go to" else: "Pick")
          choice(it.value, group_values(it.group), "Option",
                 proc (v: string) = replace(Job(kind: "pick", group: it.group, value: v)), cls = "in inl")
          span: text "in"
          choice(it.group, pick_groups(), "Group",
                 proc (v: string) = replace(Job(kind: "pick", group: v, value: first_value(v))), cls = "in inl")
        of "next":
          span: text "Next in"
          choice(it.group, pick_groups(), "Group",
                 proc (v: string) = replace(Job(kind: "next", group: v)), cls = "in inl")
        of "send":
          send_editor(it.midi, proc (m: JsonNode) = replace(Job(kind: "send", midi: m)),
                      pos_ok = c{"kind"}.get_str == "expression")
        of "mem_flip":
          span: text "Flip"
          choice(it.value, memory_options(false), "Memory",
                 proc (v: string) = replace(Job(kind: "mem_flip", value: v)), cls = "in inl")
        of "mem_next":
          span: text "Next mode of"
          choice(it.value, memory_options(true), "Memory",
                 proc (v: string) = replace(Job(kind: "mem_next", value: v)), cls = "in inl")
        of "mem_set":
          span: text "Set"
          choice(it.value, free_memories(doc), "Memory", proc (v: string) =
            replace(Job(kind: "mem_set", value: v, group: doc.subject_values("mem:" & v)[0][0])), cls = "in inl")
          span: text "to"
          choice(it.group, doc.subject_values("mem:" & it.value), "Value",
                 proc (v: string) = replace(Job(kind: "mem_set", value: it.value, group: v)), cls = "in inl")
        of "if":
          cond_editor(n, c, w, it.start, step{"cond"})
        of "after":
          span: text "After"
          num_input(step{"ms"}, "Milliseconds", proc (v: JsonNode) =
            discard commit(doc.set_step_field(n, w, it.start, "ms", (if v.kind == JNull: %500 else: v))),
            lo = 10, hi = 600000)
          span: text "ms"
        else:
          span: text it.text
          for l in it.lines[min(1, it.lines.len) .. ^1]:
            var sub = buildHtml(span(class = "sub")): text l.text
            sub = sub.styled("padding-left:" & $(l.depth * 18) & "px")
            sub
      tdiv(class = "stepbtns"):
        icon_button("Move up", "↑", idx > 0, proc () = discard commit(doc.move_step(n, w, idx, -1)))
        icon_button("Move down", "↓", idx < total - 1, proc () = discard commit(doc.move_step(n, w, idx, 1)))
        icon_button("Take this step out", "−", true,
                    proc () = discard commit(doc.remove_step(n, w, it.start, it.count)))
    case it.kind
    of "if":
      tdiv(class = "nest"):
        step_list_view(n, c, w.inside(it.start, "then"), step{"then"})
      tdiv(class = "otherwise"): text "Otherwise"
      tdiv(class = "nest"):
        step_list_view(n, c, w.inside(it.start, "else"), step{"else"})
    of "after":
      tdiv(class = "nest"):
        step_list_view(n, c, w.inside(it.start, "do"), step{"do"})
    else: discard

proc menu_item(label: string, enabled: bool, act: proc ()): VNode =
  buildHtml(button(role = "menuitem", disabled = not enabled)):
    text label
    proc onclick(ev: Event, v: VNode) = act()

proc add_step_menu(n: int, c: JsonNode, w: Where): VNode =
  ## "+ step": the common jobs first, then deciding and waiting.
  let key = $n & ":" & w.ev & ":" & $w.k & ":" & w.path
  let open = step_menu == key
  let effs = effect_options()
  let groups = pick_groups()
  let e0 = if effs.len > 0: effs[0][0] else: ""
  let g0 = if groups.len > 0: groups[0][0] else: ""
  let add = proc (j: Job) =
    step_menu = ""
    if commit(doc.add_step(n, w, j)) and new_when.n == n and new_when.ev == w.ev: new_when = (0, "")
  buildHtml(tdiv(class = "addstep")):
    button(class = "btn link", `aria-expanded` = $open):
      text "+ step"
      proc onclick(ev: Event, v: VNode) = step_menu = if open: "" else: key
    if open:
      tdiv(class = "addmenu", role = "menu"):
        menu_item("Flip an effect", e0 != "", proc () = add(Job(kind: "flip", effect: e0)))
        menu_item("Turn an effect on", e0 != "", proc () = add(Job(kind: "turn_on", effect: e0)))
        menu_item("Turn an effect off", e0 != "", proc () = add(Job(kind: "turn_off", effect: e0)))
        if w.ev == "press" and w.path == "" and not c{"on"}.obj.has_key("release"):
          menu_item("Keep an effect on while held down", e0 != "", proc () =
            step_menu = ""
            discard commit(doc.add_momentary(n, e0)))
        menu_item("Pick in a group or go to a snapshot", g0 != "" and first_value(g0) != "",
                  proc () = add(Job(kind: "pick", group: g0, value: first_value(g0))))
        menu_item("Next in a group or next snapshot", g0 != "", proc () = add(Job(kind: "next", group: g0)))
        menu_item("Send MIDI", true, proc () =
          add(Job(kind: "send", midi: %*{"type": "cc", "cc": doc.free_send_cc, "value": 127})))
        let bools = memory_options(false)
        let enums = memory_options(true)
        tdiv(class = "menusep")
        menu_item("Flip a memory", bools.len > 0, proc () = add(Job(kind: "mem_flip", value: bools[0][0])))
        menu_item("Next mode of a memory", enums.len > 0, proc () = add(Job(kind: "mem_next", value: enums[0][0])))
        menu_item("Set a memory", bools.len + enums.len > 0, proc () =
          let m = (bools & enums)[0][0]
          add(Job(kind: "mem_set", value: m, group: doc.subject_values("mem:" & m)[0][0])))
        menu_item("Flip a new on/off memory", true, proc () =
          step_menu = ""
          let (d, m) = doc.add_memory(false)
          discard commit(d.add_step(n, w, Job(kind: "mem_flip", value: m))))
        menu_item("Step through a new memory with modes", true, proc () =
          step_menu = ""
          let (d, m) = doc.add_memory(true)
          discard commit(d.add_step(n, w, Job(kind: "mem_next", value: m))))
        tdiv(class = "menusep")
        menu_item("If… otherwise…", true, proc () =
          let subs = doc.cond_subjects(c)
          let cond = if subs.len > 0: doc.make_cond(c, subs[0][0], doc.subject_values(subs[0][0])[0][0]) else: %true
          add(Job(kind: "if", cond: cond)))
        menu_item("After a wait", true, proc () = add(Job(kind: "after", ms: 500)))

proc step_list_view(n: int, c: JsonNode, w: Where, xs: JsonNode): VNode =
  let list = if xs == nil: new_j_array() else: xs
  let items = doc.step_items(c, list)
  buildHtml(tdiv(class = "steplist")):
    if items.len > 0:
      ul(class = "steps"):
        for j, it in items: step_row(n, c, w, list, j, items.len, it)
    add_step_menu(n, c, w)

proc when_note(c: JsonNode, ev: string): string =
  if c{"kind"}.get_str("switch") != "switch": return ""
  case ev
  of "doubletap": "A double-tap makes a single press wait 300 ms to be sure it isn't one."
  of "hold": (if c{"params"}.get_elems.len > 0: "Holding also opens its params on the pedal."
              else: "After 2 seconds down. What it does when pressed still happens first; to have a tap do something else, use \"When tapped\".")
  else: ""

proc switch_options(n: int): seq[(string, string)] =
  ## The switches another one can watch: standard ones, by number.
  for i in 1 .. 10:
    let o = doc.find_switch(i)
    if i != n and (o == nil or o.is_standard_switch): result.add ($i, "Switch " & $i)

proc case_view(n: int, c: JsonNode, ev: string, k: int, x: JsonNode): VNode =
  ## One case of "when it hears…" / "when another switch changes": which
  ## one, and its steps.
  let m = x{"match"}
  buildHtml(tdiv(class = "case")):
    tdiv(class = "stepwords"):
      case ev
      of "switch":
        choice((if m == nil: "" else: $m.get_int), @[("", "Any switch")] & switch_options(n), "Which switch",
               proc (v: string) =
                 if v != "": discard commit(doc.set_case_match(n, ev, k, parse_int(v))), cls = "in inl")
        span: text "changes"
      else:
        span: text(case ev
                   of "pc": "Program"
                   of "note": "Note"
                   else: "CC")
        num_input(m, "Number", proc (v: JsonNode) =
          discard commit(doc.set_case_match(n, ev, k, (if v.kind == JNull: 0 else: v.get_int))))
        span: text "comes in"
      icon_button("Take this out", "−", true, proc () = discard commit(doc.remove_case(n, ev, k)))
    tdiv(class = "nest"):
      step_list_view(n, c, at(ev, k), x{"do"})

proc event_section(n: int, c: JsonNode, ev: string, h: JsonNode, standard: bool): VNode =
  ## One "when…" of an advanced switch: its steps, editable.
  buildHtml(tdiv(class = "when")):
    let tap = ev == "release" and c.has_tap
    tdiv(class = "whenhead"):
      h4: text(if tap: "When tapped (let go before it's held)" else: event_title(ev))
      if not standard and ev notin ["cc", "pc", "note", "switch"] and h != nil:
        icon_button("Take out " & event_title(ev).to_lower_ascii, "−", true,
                    proc () = discard commit(doc.remove_event(n, ev)))
    if when_note(c, ev) != "":
      p(class = "note"): text when_note(c, ev)
    if tap:
      step_list_view(n, c, tap_list(), h[0]{"then"})
    elif ev notin ["cc", "pc", "note", "switch"]:
      step_list_view(n, c, at(ev), h)
    else:
      for k, x in h.get_elems: case_view(n, c, ev, k, x)

proc when_item(n: int, ev: string): VNode =
  menu_item(event_title(ev), true, proc () =
    when_menu = 0
    new_when = (n, ev)
    step_menu = $n & ":" & ev & ":-1:")

proc add_when_menu(n: int, c: JsonNode): VNode =
  let on = c{"on"}.obj
  let missing = EventOrder.filter_it(not on.has_key(it) and not (new_when.n == n and new_when.ev == it) and
                                     not (it == "press" and c.is_standard_switch))
  let open = when_menu == n
  let others = switch_options(n)
  let add_case = proc (ev: string, match: int) =
    when_menu = 0
    if commit(doc.add_case(n, ev, match)):
      step_menu = $n & ":" & ev & ":" & $(doc.find_switch(n){"on", ev}.get_elems.len - 1) & ":"
  buildHtml(tdiv(class = "addstep")):
    button(class = "btn link", `aria-expanded` = $open):
      text "+ When…"
      proc onclick(ev: Event, v: VNode) = when_menu = if open: 0 else: n
    if open:
      tdiv(class = "addmenu", role = "menu"):
        for ev in missing: when_item(n, ev)
        if "release" in missing:
          menu_item("When tapped (let go before it's held)", true, proc () =
            when_menu = 0
            if commit(doc.add_tap(n)): step_menu = $n & ":release:-1:0/then")
        menu_item("When it hears a CC", true, proc () = add_case("cc", 20))
        menu_item("When another switch changes", others.len > 0, proc () =
          add_case("switch", parse_int(others[0][0])))

proc hex_field(key, hex, label: string, on_pick: proc (hex: string)): VNode =
  ## A colour stored as "RRGGBB", picked from the palette.
  colour_field(key, palette_index(hex), label, proc (i: int) = on_pick(palette_hex(i)), hex = hex)

proc case_colour(r: LightRule, v, hex: string, upd: proc (x: LightRule)): VNode =
  ## One mode's colour (its own proc, so each picker knows its mode).
  hex_field("rule_case_" & v, hex, "Colour for " & v, proc (h: string) =
    var x = r
    for i in 0 ..< x.cases.len:
      if x.cases[i][0] == v: x.cases[i][1] = h
    upd(x))

proc light_rule_form(n: int, c: JsonNode): VNode =
  ## An advanced switch's light, when it's a rule the form edits; else as words.
  let (simple, r) = doc.light_of(c)
  if not simple: return light_view(c)
  let upd = proc (x: LightRule) = commit(doc.set_light(n, x))
  let modes = r.follows.starts_with("mem:") and doc.mode_values(r.follows[4 .. ^1]).len > 0
  buildHtml(tdiv(class = "form")):
    span: text "Shows"
    choice(r.follows, doc.light_subjects(c), "Light", proc (v: string) =
      upd(LightRule(follows: v, on_hex: r.on_hex, off_hex: r.off_hex)))
    if modes:
      let st = r.follows[4 .. ^1]
      for (v, hex) in r.cases:
        span: text doc.subject_values("mem:" & st).filter_it(it[0] == v).map_it(it[1]).join("")
        case_colour(r, v, hex, upd)
    elif r.follows == "always":
      span: text "Colour"
      hex_field("rule_on", r.on_hex, "Colour", proc (h: string) =
        upd(LightRule(follows: "always", on_hex: h)))
    elif r.follows != "none":
      span: text "On"
      hex_field("rule_on", r.on_hex, "On colour", proc (h: string) =
        upd(LightRule(follows: r.follows, on_hex: h, off_hex: r.off_hex)))
      span: text "Off"
      hex_field("rule_off", r.off_hex, "Off colour", proc (h: string) =
        upd(LightRule(follows: r.follows, on_hex: r.on_hex, off_hex: h)))

proc mode_input(st: string, names: seq[string], i: int): VNode =
  ## One mode's name (its own proc, so each input knows which).
  buildHtml(tdiv(class = "row")):
    text_input(names[i], "Mode " & $(i + 1), proc (v: string) =
      var xs = names
      xs[i] = (if v == "": names[i] else: v)
      discard commit(doc.set_modes(st, xs)), cls = "in short")
    icon_button("Take this mode out", "−", names.len > 2, proc () =
      var xs = names
      xs.delete i
      discard commit(doc.set_modes(st, xs)))

proc memory_form(n: int, st: string): VNode =
  ## A memory this switch uses: its name, its modes, who else uses it.
  let modes = doc.mode_values(st).map_it(humanize(it))
  let others = doc.uses.states.get_or_default(st, @[]).filter_it(it != "Switch " & $n)
  buildHtml(tdiv(class = "form")):
    span: text "Name"
    text_input(humanize(st), "Memory name", proc (v: string) = commit(doc.rename_memory(st, v).doc))
    if modes.len > 0:
      span: text "Modes"
      tdiv(class = "msgs"):
        for i in 0 ..< modes.len: mode_input(st, modes, i)
        button(class = "btn link"):
          text "+ mode"
          proc onclick(ev: Event, v: VNode) =
            discard commit(doc.set_modes(st, modes & @["Mode " & $(modes.len + 1)]))
    else:
      span: text "Holds"
      span(class = "note"): text "On or off"
    if others.len > 0:
      span()
      span(class = "note"): text "Also used by " & others.in_words & "."

proc label_case(r: LabelRule, v, t: string, upd: proc (x: LabelRule)): VNode =
  text_input(t, "Label for " & v, proc (s: string) =
    var x = r
    for i in 0 ..< x.cases.len:
      if x.cases[i][0] == v: x.cases[i][1] = s
    upd(x), cls = "in short")

proc label_form(n: int, c: JsonNode): VNode =
  ## What the screen shows for an advanced switch, when the form can say it.
  let (simple, r) = doc.label_of(c)
  if not simple:
    return buildHtml(p(class = "note")): text "Its label is put together from several things, which this panel can't change yet."
  let upd = proc (x: LabelRule) = commit(doc.set_label(n, x))
  buildHtml(tdiv(class = "form")):
    span: text "Shows"
    choice(r.follows, doc.label_subjects(c), "Label", proc (v: string) =
      upd(LabelRule(follows: v, text: (if v == "fixed": switch_title(c, n) else: ""))))
    if r.follows == "fixed":
      span: text "Text"
      text_input(r.text, "Label", proc (v: string) = upd(LabelRule(follows: "fixed", text: v)))
    elif r.follows.starts_with("mem:"):
      for (v, t) in r.cases:
        span: text doc.subject_values(r.follows).filter_it(it[0] == v).map_it(it[1]).join("")
        label_case(r, v, t, upd)

proc switch_panel(i: int): VNode =
  let n = i + 1
  let c = doc.find_switch(n)
  let users = doc.switch_users(n)
  result = buildHtml(tdiv(class = "panelbody")):
    tdiv(class = "kicker"): text "Switch " & $n
    h2: text switch_title(c, n)
    if c == nil:
      p(class = "note"): text "Not set up in this pedal: it keeps whatever the pedal has for it now."
      tdiv:
        button(class = "btn"):
          text "Set it up here"
          proc onclick(ev: Event, v: VNode) = commit(doc.set_up_switch(n))
    else:
      let standard = c.is_standard_switch
      let pad = c{"mode"}.get_str == "pad"
      if not standard:
        p(class = "advnote"):
          text "Uses advanced features (" & c.advanced_reasons.in_words & "), so it can't be changed on the pedal."
      names_form(n, c)
      if standard:
        h4: text "When pressed"
        press_form(n, c)
        if not pad: add_step_menu(n, c, at("press"))
        if new_when.n == n and new_when.ev != "":
          event_section(n, c, new_when.ev, nil, true)
        if not pad: add_when_menu(n, c)
        h4: text "Light"
        light_form(n, c)
      else:
        let on = c{"on"}.obj
        for ev in EventOrder:
          if on.has_key(ev): event_section(n, c, ev, on[ev], false)
          elif new_when.n == n and new_when.ev == ev: event_section(n, c, ev, nil, false)
        for ev, h in on:
          if ev notin EventOrder: event_section(n, c, ev, h, false)
        add_when_menu(n, c)
        h4: text "Light"
        light_rule_form(n, c)
        h4: text "On the screen"
        label_form(n, c)
        let mems = doc.switch_memories(c)
        if mems.len > 0:
          h4: text "Memories"
          for m in mems: memory_form(n, m)
      if users.len > 0:
        p(class = "note"): text "Used by " & users.in_words & "."
      tdiv:
        button(class = "btn link danger"):
          text "Leave it as it is on the pedal"
          proc onclick(ev: Event, v: VNode) = discard commit(doc.clear_switch(n))

proc follows_choice(value: string, on_commit: proc (v: string)): VNode =
  choice(value, @[("midi", "Follows it"), ("disabled", "Ignores it")], "When its CC comes in", on_commit)

proc cc_row(c: JsonNode, upd: proc (patch: JsonNode), note = ""): VNode =
  let ch = c{"channel"}
  buildHtml(tdiv(class = "row")):
    span(class = "lbl"): text "CC"
    num_input(c{"cc"}, "CC number", proc (v: JsonNode) = upd(%*{"cc": (if v.kind == JNull: %0 else: v)}))
    choice((if ch != nil and ch.kind == JInt: $ch.get_int else: ""), channel_options(), "Channel",
           proc (v: string) = upd(%*{"channel": (if v == "": %"default" else: %parse_int(v))}))
    if note != "":
      span(class = "note"): text note

proc encoder_form(c: JsonNode): VNode =
  let upd = proc (patch: JsonNode) = commit(doc.update_control("encoder", 1, patch))
  let mode = c{"mode"}.get_str("absolute")
  let push = c{"push"}.obj
  let pmode = push{"send_mode"}.get_str("disabled")
  let pupd = proc (patch: JsonNode) = upd(%*{"push": patch})
  buildHtml(tdiv):
    h4: text "When turned"
    tdiv(class = "form"):
      span: text "It"
      choice(mode, @[("absolute", "Sends a value, up and down a range"), ("relative", "Sends up or down steps")],
             "What turning does", proc (v: string) = upd(%*{"mode": v}))
      span: text "Sends"
      cc_row(c, upd)
      if mode == "absolute":
        span: text "Range"
        tdiv(class = "row"):
          num_input(c{"min"}, "Lowest", proc (v: JsonNode) = upd(%*{"min": (if v.kind == JNull: %0 else: v)}))
          span(class = "lbl"): text "to"
          num_input(c{"max"}, "Highest", proc (v: JsonNode) = upd(%*{"max": (if v.kind == JNull: %127 else: v)}))
          span(class = "lbl"): text "starting at"
          num_input(c{"init"}, "Starting value", proc (v: JsonNode) = upd(%*{"init": (if v.kind == JNull: %0 else: v)}))
        span: text "Its CC coming in"
        follows_choice(c{"feedback_mode"}.get_str("disabled"), proc (v: string) = upd(%*{"feedback_mode": v}))
    h4: text "When pushed"
    tdiv(class = "form"):
      span: text "It"
      choice(pmode, @[("momentary", "On while held down"), ("toggle", "Toggles on and off"), ("disabled", "Nothing")],
             "What pushing does", proc (v: string) = pupd(%*{"send_mode": v}))
      if pmode != "disabled":
        span: text "Sends"
        cc_row(push, pupd, if pmode == "toggle": "127 when on, 0 when off" else: "127 while held, 0 on release")
      if pmode == "toggle":
        span: text "Its CC coming in"
        follows_choice(push{"feedback_mode"}.get_str("disabled"), proc (v: string) = pupd(%*{"feedback_mode": v}))
    p(class = "note"): text "Holding it down opens setup on the pedal."

proc expression_form(j: int, c: JsonNode): VNode =
  let upd = proc (patch: JsonNode) = commit(doc.update_control("expression", j, patch))
  let mode = c{"mode"}.get_str("continuous")
  buildHtml(tdiv(class = "form")):
    span: text "It"
    choice(mode, @[("continuous", "Sends where it is, as it moves"), ("momentary", "Works as a switch: on while down"),
                   ("toggle", "Works as a switch: toggles")], "What it does", proc (v: string) = upd(%*{"mode": v}))
    span: text "Sends"
    cc_row(c, upd, if mode == "continuous": "0 heel down to 127 toe down" elif mode == "toggle": "127 when on, 0 when off"
                   else: "127 while down, 0 when let up")
    if mode == "toggle":
      span: text "Its CC coming in"
      follows_choice(c{"feedback_mode"}.get_str("disabled"), proc (v: string) = upd(%*{"feedback_mode": v}))

proc knob_panel(kind: string, j: int): VNode =
  ## The encoder (and its push) or expression pedal `j`.
  let c = doc.find_control(kind, j)
  let title = if kind == "encoder": "The knob" else: "Expression pedal " & $j
  let upd = proc (patch: JsonNode) = commit(doc.update_control(kind, j, patch))
  buildHtml(tdiv(class = "panelbody")):
    tdiv(class = "kicker"): text(if kind == "encoder": "Encoder" else: "Expression pedal " & $j)
    h2: text(if c != nil and c{"name"}.get_str != "": c["name"].get_str else: title)
    if c == nil:
      p(class = "note"): text "Not set up in this pedal: it keeps whatever the pedal has for it now."
      tdiv:
        button(class = "btn"):
          text "Set it up here"
          proc onclick(ev: Event, v: VNode) = commit(doc.set_up_control(kind, j))
    else:
      if not c.is_standard_control:
        p(class = "advnote"): text "Uses advanced features, so it can't be changed on the pedal."
      tdiv(class = "form"):
        span: text "Name"
        text_input(c{"name"}.get_str, "Name", proc (v: string) = upd(%*{"name": v}))
      if c.is_standard_control:
        if kind == "encoder": encoder_form(c) else: expression_form(j, c)
        if kind == "expression":
          p(class = "note"): text "Its calibration stays as set on the pedal."
      else:
        let pn = if kind == "encoder": EncoderN else: EncoderN + j
        let events = if kind == "encoder": @["rotate", "click", "hold"] else: @["change", "press", "release"]
        let on = c{"on"}.obj
        for ev in events:
          if on.has_key(ev): event_section(pn, c, ev, on[ev], false)
          elif new_when.n == pn and new_when.ev == ev: event_section(pn, c, ev, nil, false)
        let missing = events.filter_it(not on.has_key(it) and not (new_when.n == pn and new_when.ev == it))
        if missing.len > 0:
          tdiv(class = "addstep"):
            button(class = "btn link", `aria-expanded` = $(when_menu == pn)):
              text "+ When…"
              proc onclick(e: Event, v: VNode) = when_menu = if when_menu == pn: 0 else: pn
            if when_menu == pn:
              tdiv(class = "addmenu", role = "menu"):
                for ev in missing: when_item(pn, ev)
      tdiv:
        button(class = "btn link danger"):
          text "Leave it as it is on the pedal"
          proc onclick(ev: Event, v: VNode) = discard commit(doc.clear_control(kind, j))

var midi_in = (kind: "cc", channel: 0, number: 20, value: 127)   ## channel 0: the default

proc send_to_pedal(kind: string, channel, number, value: int) =
  ## Send one message into the running pedal, as if over USB, and log it.
  if sim == nil: return
  let ch = (if channel == 0: doc{"device", "default_channel"}.get_int(1) else: channel) - 1
  let bytes = case kind
    of "pc": @[0xC0 or ch, number]
    of "note": @[0x90 or ch, number, value]
    else: @[0xB0 or ch, number, value]
  if not sim.send_midi(bytes):
    say("This simulator's firmware can't hear MIDI: rebuild it.")
    return
  for m in midi_text(bytes): midi_log.insert("Heard: " & m, 0)

proc midi_in_form(): VNode =
  let k = midi_in.kind
  buildHtml(tdiv(class = "row midiin")):
    choice(k, @[("cc", "CC"), ("pc", "PC"), ("note", "Note")], "Message type",
           proc (v: string) = midi_in.kind = v)
    input(class = "in num", `type` = "number", min = "0", max = "127", value = $midi_in.number,
          `aria-label` = (if k == "pc": "Program" elif k == "note": "Note" else: "CC number")):
      proc onchange(ev: Event, n: VNode) =
        try: midi_in.number = parse_int($n.value).clamp(0, 127) except ValueError: discard
    if k != "pc":
      input(class = "in num", `type` = "number", min = "0", max = "127", value = $midi_in.value,
            `aria-label` = (if k == "note": "Velocity" else: "Value")):
        proc onchange(ev: Event, n: VNode) =
          try: midi_in.value = parse_int($n.value).clamp(0, 127) except ValueError: discard
    choice((if midi_in.channel == 0: "" else: $midi_in.channel), channel_options(), "Channel",
           proc (v: string) = midi_in.channel = (if v == "": 0 else: parse_int(v)))
    button(class = "btn"):
      text "Send"
      proc onclick(ev: Event, v: VNode) =
        send_to_pedal(midi_in.kind, midi_in.channel, midi_in.number, midi_in.value)

proc play_panel(): VNode =
  buildHtml(tdiv(class = "panelbody")):
    tdiv(class = "kicker"): text "Playing"
    h2: text "The pedal, running this"
    p(class = "note"):
      text "This is the real firmware in an emulated pedal, started from the defaults with this document " &
        "on it, as if you'd sent it. Press switches, hold them, turn the knob, move the pedals. " &
        "Editing restarts it."
    if problem != "":
      p(class = "warn"): text "It doesn’t compile, so there's nothing to run: " & problem
    h4: text "Send it MIDI"
    midi_in_form()
    h4: text "MIDI it sent and heard"
    if midi_log.len == 0:
      p(class = "note"): text "Nothing yet."
    else:
      ol(class = "midilog", reversed = "reversed"):
        for m in midi_log: li: text m
    tdiv:
      button(class = "btn"):
        text "Restart"
        proc onclick(ev: Event, v: VNode) = restart_sim()

proc panel(): VNode =
  if playing: return play_panel()
  case sel.kind
  of sk_effect: effect_panel(sel.id)
  of sk_group: group_panel(sel.id)
  of sk_scene: snapshot_panel(sel.id)
  of sk_switch: switch_panel(parse_int(sel.id))
  of sk_encoder: knob_panel("encoder", 1)
  of sk_expression: knob_panel("expression", parse_int(sel.id))
  of sk_none:
    buildHtml(p(class = "note")): text "Pick an effect, a group, a snapshot, a switch, the knob or a pedal to set it up."

# --- the stage: the pedal ---------------------------------------------------------------------

proc control_label(c: JsonNode): string =
  for k in ["short", "name", "label"]:
    if c{k} != nil and c[k].kind == JString and c[k].get_str != "": return c[k].get_str
  if c{"kind"}.get_str("switch") == "switch": switch_title(c, c{"index"}.get_int)
  else: humanize(c{"id"}.get_str)

proc refresh_pedal() =
  for i in 0 ..< 10: pd.labels[i] = ""
  for c in doc{"controls"}.get_elems:
    let i = c{"index"}.get_int - 1
    if c{"kind"}.get_str("switch") == "switch" and i in 0 ..< 10: pd.labels[i] = control_label(c)
  pd.selected = if sel.kind == sk_switch and not playing: parse_int(sel.id) else: -1
  for j in 0 ..< 2:
    let e = doc.find_control("expression", j + 1)
    pd.exp_switch[j] = e != nil and (e{"mode"}.get_str in ["toggle", "momentary"] or
                                     e{"exp_mode"}.get_str in ["toggle", "momentary"])
  if not playing:
    # Editing: each standard switch shows its on colour.
    for i in 0 ..< 10: pd.leds[i] = ""
    for c in doc{"controls"}.get_elems:
      let i = c{"index"}.get_int - 1
      if c{"kind"}.get_str("switch") == "switch" and i in 0 ..< 10 and c.is_standard_switch and
         c{"feedback_mode"}.get_str("midi") != "disabled":
        pd.leds[i] = swatch_hex(c{"on_color"}.get_int(2))

# --- the page --------------------------------------------------------------------------------

proc header_bar(): VNode =
  var examples = @[("", "Start from…"), ("-new", "A new pedal")]
  for (k, _) in ExampleFiles: examples.add (k, "Example: " & k)
  let dev = doc{"device"}
  buildHtml(header):
    span(class = "brand"): text "iCap'n"
    text_input(dev{"name"}.get_str("My pedal"), "Pedal name", proc (v: string) =
      let d = doc.copy
      d["device"]["name"] = %(if v == "": "My pedal" else: v)
      commit(d), cls = "in name")
    label(class = "field"):
      text "Default channel"
      choice($dev{"default_channel"}.get_int(1), (1 .. 16).to_seq.map_it(($it, $it)), "Default channel",
             proc (v: string) =
               let d = doc.copy
               d["device"]["default_channel"] = %parse_int(v)
               commit(d))
    span(class = "grow")
    tdiv(class = "seg", role = "group", `aria-label` = "Mode"):
      button(class = "btn" & (if not playing: " on" else: ""), `aria-pressed` = $(not playing)):
        text "Edit"
        proc onclick(ev: Event, v: VNode) = set_playing(false)
      button(class = "btn" & (if playing: " on" else: ""), `aria-pressed` = $playing, disabled = not have_sim(),
             title = (if have_sim(): "Run it on the simulated pedal" else: "Build the simulator first: sim/web/build.sh")):
        text "Play"
        proc onclick(ev: Event, v: VNode) = set_playing(true)
    select(class = "in", `aria-label` = "Start from"):
      for (v, t) in examples:
        option(value = v, selected = (v == "")): text t
      proc onchange(ev: Event, n: VNode) =
        let k = $n.value
        if k == "": return
        let before = doc
        if k == "-new": load(fresh())
        else:
          for (name, text) in ExampleFiles:
            if name == k: load(parse_json(text))
        let d = doc
        doc = before
        commit(d)
        pick(sk_none)
        n.set_dom_value("")
    button(class = "btn", disabled = (past.len == 0), `aria-label` = "Undo"):
      text "Undo"
      proc onclick(ev: Event, v: VNode) = undo()
    button(class = "btn", disabled = (future.len == 0), `aria-label` = "Redo"):
      text "Redo"
      proc onclick(ev: Event, v: VNode) = redo()
    span(class = "status " & (if problem == "": "ok" else: "err"), title = problem):
      text(if problem == "": "Compiles" else: "Doesn’t compile")
    a(class = "btn", href = "../index.html"): text "Text editor"

# --- the lines -------------------------------------------------------------------------------

proc sel_key(): string =
  case sel.kind
  of sk_switch: "switch:" & $(parse_int(sel.id) + 1)
  of sk_encoder: "encoder"
  of sk_expression: "expression:" & sel.id
  of sk_effect: "effect:" & sel.id
  of sk_group: "group:" & sel.id
  of sk_scene: "scene:" & sel.id
  else: ""

proc inside_group(gid: string): seq[string] =
  ## The keys of what's in group `gid`: its effects, groups and snapshots, and theirs.
  let g = doc.find_group(gid)
  if g == nil: return
  for _, e in g{"members"}.obj: result.add "effect:" & e.get_str
  for x in g{"contains"}.get_elems:
    let id = x.get_str
    if doc.find_group(id) != nil: (result.add "group:" & id; result.add inside_group(id))
    else: result.add "effect:" & id
  for sid in doc.snapshots_of(gid): result.add "scene:" & sid

proc draw_links() =
  ## The lines for the document as it is, the picked thing's bright.
  let all = doc.links
  let key = if playing: "" else: sel_key()
  var lit_mems: seq[string]
  if key != "" and sel.kind in {sk_switch, sk_encoder, sk_expression}:
    for l in all:
      if l.control == key and l.target.starts_with("mem:"): lit_mems.add l.target
  var lit_targets = @[key]
  if sel.kind == sk_group: lit_targets.add inside_group(sel.id)
  if sel.kind == sk_scene and doc{"scenes", sel.id, "group"} != nil:
    lit_targets.add "group:" & doc["scenes"][sel.id]["group"].get_str
  var wires: seq[Wire]
  var hubs: seq[Hub]
  for m in lit_mems:
    var near: seq[string]
    for l in all:
      if l.target == m and l.control notin near: near.add l.control
    hubs.add Hub(key: m, text: humanize_first(doc.memory_name(m[4 .. ^1])), near: near)
  for l in all:
    let mem = l.target.starts_with("mem:")
    let bright = key != "" and (l.control == key or l.target in lit_targets or l.target in lit_mems)
    if mem and l.target notin lit_mems: continue
    let text = if mem: "" else: doc.link_text(l)
    if l.acts: wires.add Wire(src: l.control, dst: l.target, follow: mem, bright: bright, label: text)
    else: wires.add Wire(src: l.target, dst: l.control, follow: true, bright: bright, label: text)
  draw_wires(wires, hubs)

proc render(): VNode =
  valid_sel()
  refresh_pedal()
  buildHtml(tdiv(class = "app")):
    header_bar()
    rig()
    main:
      section(class = "stage", id = "stage"):
        pedal_view(pd, element_width("stage") - 40)
        if problem != "":
          p(class = "warn"): text problem
      aside(class = "panel", `aria-label` = "Details"):
        panel()
    if toast != "":
      tdiv(class = "toast", role = "status"): text toast
    if ctx_menu.what != "": context_menu()

# --- start -----------------------------------------------------------------------------------

proc start() =
  let t = $storage_get(Draft)
  var d = fresh()
  if t != "":
    try: d = parse_json(t)
    except CatchableError: discard
  load(d)
  problem = check_doc(doc)   # the draft isn't saved until something is edited
  pd.install_input(Input(
    switch: proc (i: int, down: bool) =
      if playing and sim != nil:
        if down: sim.switch_down(i) else: sim.switch_up(i)
      elif down: pick(sk_switch, $i),
    knob: proc (down: bool) =
      if playing and sim != nil:
        if down: sim.encoder_down() else: sim.encoder_up()
      elif down: pick(sk_encoder, "1"),
    turn: proc (dir: int) =
      if playing and sim != nil: sim.encoder_turn(dir, 1)
      else: pick(sk_encoder, "1"),
    pedal: proc (j, v: int) =
      if playing and sim != nil: sim.set_expression(j, v / 127)
      else: pick(sk_expression, $(j + 1))), keys = false)
  raf(sim_frame)
  listen_keys(proc (ev: Event) =
    if ev.in_text: return
    let key = $ev.key_of
    if key == "Escape" and ctx_menu.what != "":
      ctx_menu.what = ""
      redraw()
    elif (key == "Delete" or key == "Backspace") and not playing:
      let what = selected_thing()
      if what == "": return
      ev.prevent_default()
      ctx_menu.what = ""
      delete_thing(what)
      redraw()
    elif ev.key_z:
      ev.prevent_default()
      if ev.shift: redo() else: undo()
      redraw())
  # Any click, or scrolling, closes the right-click menu.
  for kind in ["mousedown", "scroll", "blur"]:
    listen_window(cstring(kind), proc (ev: Event) =
      if ctx_menu.what != "" and not ev.in_menu:
        ctx_menu.what = ""
        redraw())
  on_resize(proc () = redraw())
  setRenderer(render, "app", draw_links)
  when_fonts_ready(draw_links)

start()
