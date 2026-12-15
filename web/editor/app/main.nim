## The editor, in Nim with Karax (the layout of web/editor/proto/). The left
## is what you have and where you pick things: groups, gear, the pedal and
## its pages. The right is how the selected thing works, under the pedal's
## own screen. Every edit goes through `model` and can be undone; after each
## one the simulator (the real firmware, sim/web/sim.bundle.js) boots with
## what an upload of the document would store. In Play it is the pedal.
##
##   nim js -d:release --path:web/vendor/karax -o:web/editor/app/app.js web/editor/app/main.nim

import std/[json, strutils, tables, sequtils, math]
import karax/[karax, karaxdsl, vdom, kdom]
import ./[model, check, connect]
from ../../../src/icaptain/rules/knob_edit import KnobRole, role
from ../../../src/icaptain/models/palette import FullLevel

const
  OldDraft = "icapn-draft"          ## the one document, before there were rigs
  SimHiddenKey = "icapn-sim-hidden"  ## "0" once the pedal's screen is shown; hidden otherwise
  RigsKey = "icapn-rigs"            ## {"current": id, "order": [ids, last opened first]}
  RigKey = "icapn-rig:"             ## & id: a rig
  ExampleDocs = [
    ("band-rig", "Band rig: three pages", static_read("../../../dsl/examples/band-rig.json")),
    ("demo-pedal", "Helix demo", static_read("../../../dsl/examples/demo-pedal.json")),
    ("snapshot-groups", "Songs as groups", static_read("../../../dsl/examples/snapshot-groups.json")),
    ("loop-modes", "Loop modes: if and depending", static_read("../../../dsl/examples/loop-modes.json"))]
  PageCc = 102
    ## The simulator's build only: CC 102 + k on channel 16 takes the pedal
    ## to page k (so a page tab can, in Play). Never in a real upload.

# --- browser bits ------------------------------------------------------------------------

const
  UndoIcon = """<svg viewBox="0 0 24 24" width="16" height="16" aria-hidden="true"><path d="M9 14 4 9l5-5"/><path d="M4 9h10.5a5.5 5.5 0 0 1 0 11H11"/></svg>"""
  RedoIcon = """<svg viewBox="0 0 24 24" width="16" height="16" aria-hidden="true"><path d="m15 14 5-5-5-5"/><path d="M20 9H9.5a5.5 5.5 0 0 0 0 11H13"/></svg>"""
  TurnDownIcon = """<svg viewBox="0 0 24 24" width="16" height="16" aria-hidden="true"><path d="M5.0 12.5A7 7 0 1 0 10.5 6.2" fill="none" stroke="currentColor" stroke-width="2.4"/><path d="M11.4 10.1L5.2 7.3L9.7 2.2Z" fill="currentColor"/></svg>"""   ## ↺: knob editing's arrow that turns the value down, drawn as the pedal's
  TurnUpIcon = """<svg viewBox="0 0 24 24" width="16" height="16" aria-hidden="true"><path d="M19.0 12.5A7 7 0 1 1 13.5 6.2" fill="none" stroke="currentColor" stroke-width="2.4"/><path d="M12.6 10.1L18.8 7.3L14.3 2.2Z" fill="currentColor"/></svg>"""     ## ↻: ... and up

proc storage_get(key: cstring): cstring {.importjs: "((k) => { try { return localStorage.getItem(k) || ''; } catch (e) { return ''; } })(#)".}
proc storage_set(key, value: cstring) {.importjs: "((k, v) => { try { localStorage.setItem(k, v); } catch (e) {} })(#, #)".}
proc listen_storage(cb: proc (key: cstring)) {.importjs: "window.addEventListener('storage', (e) => #(e.key || ''))".}
proc panel_scroll(): int {.importjs: "((e) => e ? Math.round(e.scrollTop) : 0)(document.querySelector('.rbody'))".}
proc set_panel_scroll(y: int) {.importjs: "((y) => { const e = document.querySelector('.rbody'); if (e) e.scrollTop = y; })(#)".}
proc storage_drop(key: cstring) {.importjs: "((k) => { try { localStorage.removeItem(k); } catch (e) {} })(#)".}
proc fresh_id(): cstring {.importjs: "(() => (crypto.randomUUID ? crypto.randomUUID() : String(Math.random()).slice(2) + Date.now().toString(36)).replace(/-/g, '').slice(0, 16))()".}
proc set_timeout(cb: proc (), ms: int): int {.importjs: "setTimeout(#, #)".}
proc clear_timeout(t: int) {.importjs: "clearTimeout(#)".}
proc listen(kind: cstring, cb: proc (ev: Event)) {.importjs: "window.addEventListener(#, #, {passive: false})".}
proc key_of(ev: Event): cstring {.importjs: "#.key".}
proc repeated(ev: Event): bool {.importjs: "#.repeat".}
proc mod_z(ev: Event): bool {.importjs: "((e) => (e.metaKey || e.ctrlKey) && e.key.toLowerCase() === 'z')(#)".}
proc shift(ev: Event): bool {.importjs: "#.shiftKey".}
proc in_field(ev: Event): bool {.importjs: "((e) => !!(e.target && e.target.closest && e.target.closest('input, select, textarea')))(#)".}
proc blur_target(ev: Event) {.importjs: "#.target.blur()".}
proc checked_of(ev: Event): bool {.importjs: "#.target.checked".}
proc value_of(ev: Event): cstring {.importjs: "#.target.value".}
proc delta_y(ev: Event): float {.importjs: "#.deltaY".}
proc closest_data(ev: Event, sel, key: cstring): cstring {.
  importjs: "((e, s, k) => { const x = e.target && e.target.closest && e.target.closest(s); return x ? (x.dataset[k] || '') : ''; })(#, #, #)".}
proc inside(ev: Event, sel: cstring): bool {.importjs: "((e, s) => !!(e.target && e.target.closest && e.target.closest(s)))(#, #)".}
proc dev_flag(): bool {.importjs: """(() => { try {
  if (/[?&]dev\b/.test(location.search)) localStorage.setItem('icapn-dev', '1');
  return localStorage.getItem('icapn-dev') === '1'; } catch (e) { return false; } })()""".}
proc download(name, text: cstring) {.importjs: """((n, t) => { const a = document.createElement('a');
  a.href = URL.createObjectURL(new Blob([t], {type: 'application/json'})); a.download = n; a.click();
  setTimeout(() => URL.revokeObjectURL(a.href), 1000); })(#, #)""".}
proc choose_file(cb: proc (text: cstring)) {.importjs: """((cb) => { const i = document.createElement('input');
  i.type = 'file'; i.accept = '.json,application/json'; i.onchange = () => i.files[0] && i.files[0].text().then(cb); i.click(); })(#)""".}
proc draw_lines(pairs: seq[cstring]) {.importjs: """((ps) => {
  const left = document.getElementById('left'); if (!left) return;
  let svg = document.getElementById('lines');
  if (!svg) { svg = document.createElementNS('http://www.w3.org/2000/svg', 'svg'); svg.id = 'lines'; svg.setAttribute('class', 'lines'); left.appendChild(svg); }
  svg.setAttribute('width', left.scrollWidth); svg.setAttribute('height', left.scrollHeight);
  const r0 = left.getBoundingClientRect();
  const box = (e) => { const r = e.getBoundingClientRect(); return {x: r.left - r0.left + left.scrollLeft, y: r.top - r0.top + left.scrollTop, w: r.width, h: r.height}; };
  let out = '';
  for (let k = 0; k + 1 < ps.length; k += 2) {
    const a = document.querySelector(ps[k]), b = document.querySelector(ps[k + 1]);
    if (!a || !b) continue;
    const A = box(a), B = box(b);
    const x1 = A.x + A.w / 2, y1 = A.y + (a.classList.contains('sw') ? 4 : A.h / 2);
    const x2 = B.x + B.w / 2, y2 = B.y + B.h;
    const dy = Math.max(40, (y1 - y2) / 2);
    out += '<path d="M' + x1 + ',' + y1 + ' C' + x1 + ',' + (y1 - dy) + ' ' + x2 + ',' + (y2 + dy) + ' ' + x2 + ',' + y2 + '"/><circle cx="' + x2 + '" cy="' + y2 + '" r="3"/>';
  }
  svg.innerHTML = out; })(#)""".}

proc slug_file(name: string): string =
  for c in name.to_lower_ascii:
    if c in {'a'..'z', '0'..'9'}: result.add c
    elif result.len > 0 and result[^1] != '-': result.add '-'
  result = result.strip(chars = {'-'})
  if result == "": result = "my-rig"

proc styled(n: VNode, css: string): VNode =
  ## Karax's `style` drops CSS custom properties; set the attribute itself.
  n.set_attr("style", css)
  n

# --- the simulator: the real firmware in an emulated RP2040 (sim/web/sim.bundle.js) ---------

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
proc link_show(s: JsSim, screen, kind: cstring, index: int) {.
  importjs: "((s, sc, k, i) => s.link && s.link.showScreen({screen: sc, kind: k, index: i}).catch((e) => s.onError && s.onError(e)))(#, #, #, #)".}
proc link_release(s: JsSim) {.importjs: "((s) => s.link && s.link.releaseScreen().catch((e) => s.onError && s.onError(e)))(#)".}
proc link_full_brightness(s: JsSim) {.
  importjs: "((s) => s.link && s.link.writeSettings({brightness: 100}).catch(() => {}))(#)".}
proc link_mode(s: JsSim, mode: cstring) {.importjs: "((s, m) => s.link && s.link.setMode(m).catch((e) => s.onError && s.onError(e)))(#, #)".}
proc link_subscribe(s: JsSim, cb: proc (kind: cstring, index, value: int)) {.
  importjs: "((s, cb) => s.link && s.link.subscribe((e) => cb(e.type, e.type === 'page' ? (e.page ?? -1) : (e.index ?? -1), e.type === 'switch' || e.type === 'push' ? +!!e.down : e.type === 'config' ? (e.rig ? 1 : 0) + (e.settings ? 2 : 0) : e.type === 'jack' ? (e.position ?? 0) : (e.value ?? 0))).catch(() => {}))(#, #)".}
proc upload(s: JsSim, program: seq[int], config: cstring, done: proc (ok: bool)) {.
  importjs: "((s, p, c, d) => s.upload({program: new Uint8Array(p), config: new TextEncoder().encode(c)}).then((r) => d(!!r.ok), () => d(false)))(#, #, #, #)".}
proc image_data(id: cstring): JsImage {.
  importjs: "((c) => c ? c.getContext('2d').createImageData(240, 240) : null)(document.getElementById(#))".}
proc has_element(id: cstring): bool {.importjs: "(document.getElementById(#) != null)".}
proc paint(img: JsImage, id: cstring) {.
  importjs: "((i, c) => c && i && c.getContext('2d').putImageData(i, 0, 0))(#, document.getElementById(#))".}
proc clear_screen(id: cstring) {.
  importjs: "((c) => c && c.getContext('2d').clearRect(0, 0, 240, 240))(document.getElementById(#))".}
proc raf(cb: proc (t: float)) {.importjs: "requestAnimationFrame(#)".}

# --- a real pedal (pedal.js, PEDAL-CONNECT.md): the simulator's calls, over Web MIDI -------------------

proc have_pedal_js(): bool {.importjs: "(typeof IcapPedal !== 'undefined' && typeof IcapLink !== 'undefined')".}
proc pedal_unavailable(): cstring {.
  importjs: "((a) => a.ok ? '' : a.reason === 'no-webmidi' ? 'Connecting needs Chrome or Edge' : a.reason === 'insecure' ? 'Connecting needs the editor over https' : a.message)(IcapPedal.available())".}
proc connect_pedal(on_leds: proc (cols: seq[cstring]), on_state: proc (state: cstring, p: JsSim),
                   on_error: proc (words: cstring), done: proc (reason: cstring)) {.
  importjs: "((ol, os, oe, d) => IcapPedal.connect({onLeds: (c) => ol(c), onState: (s, p) => os(s, p), onError: (e) => oe(String((e && e.message) || e))}).then(() => d(''), (e) => d((e && e.reason) || 'error')))(#, #, #, #)".}
proc pedal_rig_of(p: JsSim): cstring {.importjs: "((p) => JSON.stringify((p.info && p.info.rig) || {}))(#)".}
proc pedal_board_of(p: JsSim): cstring {.importjs: "((p) => JSON.stringify(p.board || {}))(#)".}
proc pedal_leds(p: JsSim): seq[cstring] {.importjs: "#.getLeds()".}
proc read_rig(p: JsSim, done: proc (config: cstring, ok: bool)) {.
  importjs: "((p, d) => p.readRig().then((r) => d(r.config, true), () => d('', false)))(#, #)".}
proc read_settings(p: JsSim, done: proc (json: cstring)) {.
  importjs: "((p, d) => p.link.readSettings().then((s) => d(JSON.stringify(s)), () => d('')))(#, #)".}
proc write_setting(p: JsSim, key: cstring, v: int) {.
  importjs: "((p, k, v) => p.link.writeSettings({[k]: v}).catch((e) => p.onError(e)))(#, #, #)".}
proc pedal_firmware(p: JsSim): cstring {.importjs: "((p) => JSON.stringify(p.firmware || {}))(#)".}
proc carried_firmware(): cstring {.
  importjs: "(() => { try { const f = IcapFirmware.get(); return JSON.stringify({version: f.version, build: f.build}); } catch (e) { return '{}'; } })()".}
proc download_firmware() {.
  importjs: "(() => { const f = IcapFirmware.get(); const a = document.createElement('a'); a.href = URL.createObjectURL(new Blob([f.uf2], {type: 'application/octet-stream'})); a.download = 'icaptain-' + f.version + '-' + f.build + '.uf2'; document.body.appendChild(a); a.click(); a.remove(); setTimeout(() => URL.revokeObjectURL(a.href), 10000); })()".}
proc update_pedal(p: JsSim, progress: proc (done, total: int), finished: proc (ok: bool, words: cstring)) {.
  importjs: "((p, pr, d) => p.update({onProgress: (a, b) => pr(a, b)}).then((r) => d(!!r.ok, r.error || ''), (e) => d(false, String((e && e.message) || e))))(#, #, #)".}
proc midi_allowed(done: proc (ok: bool)) {.
  importjs: "((d) => { try { navigator.permissions.query({name: 'midi', sysex: true}).then((r) => d(r.state === 'granted'), () => d(false)); } catch (e) { d(false); } })(#)".}

# --- state ----------------------------------------------------------------------------------

type
  Sel = object
    t, id: string     ## t: "" | "gear" | "group" | "memory" | "switch" | "exp" | "enc" | "page" | "settings" | "rig"
    scroll: int       ## in the history: where the panel was scrolled when it was left

  Pick = ref object
    ## The right panel asking for something on the left.
    key, prompt: string
    want: Want
    current: seq[(string, string)]
    many: bool
    memories: bool    ## a memory will do as well as gear
    done: proc (t, id: string)

var
  doc: JsonNode
  past, future: seq[JsonNode]
  sel: Sel
  hist: seq[Sel]
  shown_place: string           ## what the panel showed last render (selection and page)
  sim_showing: string           ## what the simulator was last told to show ("" after a restart)
  sim_touched: string           ## the selection the simulated pedal was touched under (it went home)
  back_scroll = -1              ## going back: where to scroll the panel to (else the top)
  page = ""                 ## the page shown (in Play, the pedal's)
  playing = false
  picking: Pick
  group_edit = ""           ## a group while choosing its gear
  notice = ""
  notice_act: proc ()           ## the notice's button ("Undo"), if any
  rig_order: seq[string]        ## the rigs' ids, last opened first (the current one first)
  notice_timer = 0
  up: Upload                ## what the simulator boots with, or why it can't
  probs: seq[Problem]
  open_menu = ""            ## "name" | "problems" | ""
  sim_closed = true         ## the pedal's screen hidden (kept across reloads; hidden at first)
  sim_repaint = false       ## paint the screen next frame, though the pedal hasn't drawn
  dev = false
  sim: JsSim
  sim_image: JsImage
  leds: array[Switches, string]
  sw_down: array[Switches, bool]
  exp_pos: array[Pedals, int]
  toe_down: array[Pedals, bool]
  push_down = false
  g_on: Table[string, bool]       ## what the pedal last sent, per gear
  g_opt: Table[string, string]
  g_knob: Table[string, int]      ## "gear.knob"
  sim_states: seq[tuple[id: string, names: seq[string]]]   ## the running program's memories, by number
  midi_log: seq[string]           ## newest last
  pedal: JsSim                    ## a real pedal, connected or coming back (nil: the simulator)
  pedal_state = ""                ## "connecting" | "connected" | "lost" | ""
  pedal_ready = false             ## synced since it connected: edits go to it
  pedal_sent = ""                 ## the fingerprint the pedal has from us
  pedal_listening = false         ## pedal_event is on its stream
  pedal_page = -1                 ## the page the pedal is on, by number
  pedal_rows: seq[PedalSettingRow]  ## its own settings, as its board has them
  pedal_settings: JsonNode        ## their values, as it last said
  sync_open = false               ## the sync dialog is up
  sync_dlg: SyncDialog
  sync_pedal_doc: JsonNode        ## the pedal's rig, read for the dialog (nil if it couldn't be)
  sync_pedal_old = false          ## it couldn't be because it's in an older format
  sync_pedal_fp = ""
  fw_pedal: JsSim                 ## a pedal with other firmware: held to update it, not standing in for the simulator
  fw_dlg: JsonNode                ## the firmware dialog (nil: closed): {kind: "other" | "old", firmware}
  fw_progress = -1.0              ## updating the pedal: 0..1 (-1: not updating)
  fw_error = ""

proc say(text: string, act: proc () = nil) =
  notice = text
  notice_act = act
  clear_timeout(notice_timer)
  notice_timer = set_timeout(proc () = notice = ""; redraw(), 6000)

proc cur_page(): string =
  if not doc.paged: return ""
  if page in doc.page_ids: page else: doc.page_ids[0]

proc sw_slot(i: int): Slot = Slot(kind: "switch", index: i)
proc exp_slot(j: int): Slot = Slot(kind: "expression", index: j)
const EncSlot = Slot(kind: "encoder", index: 0)

proc slot_of_sel(s: Sel): Slot =
  case s.t
  of "switch": sw_slot(parse_int(s.id))
  of "exp": exp_slot(parse_int(s.id))
  else: EncSlot

proc ctl_of(s: Sel): JsonNode = doc.control(slot_of_sel(s), cur_page())

# --- the document ------------------------------------------------------------------------------

proc restart_sim()
proc update_sim()
proc stop_sim()
proc pedal_sync(connecting = false)

proc sim_doc(d: JsonNode): JsonNode =
  ## What the simulator runs: the document, and (with pages) a way in for the tabs.
  result = d.copy
  if d.paged:
    var cases = new_j_array()
    for k, id in d.page_ids:
      cases.add %*{"match": PageCc + k, "do": [{"op": "page", "to": id}]}
    if result{"on_midi"} == nil: result["on_midi"] = new_j_array()
    result["on_midi"].add %*{"event": "cc", "channel": 16, "cases": cases}

proc valid_sel() =
  let ok = case sel.t
    of "gear": doc.gear(sel.id) != nil
    of "group": doc.group(sel.id) != nil
    of "memory": doc.memory(sel.id) != nil
    of "page": doc.page_index(sel.id) >= 0
    else: true
  if not ok: sel = Sel()
  var keep: seq[Sel]
  for h in hist:
    if (h.t == "gear" and doc.gear(h.id) == nil) or (h.t == "group" and doc.group(h.id) == nil) or
       (h.t == "memory" and doc.memory(h.id) == nil) or
       (h.t == "page" and doc.page_index(h.id) < 0): continue
    keep.add h
  hist = keep
  if group_edit != "" and doc.group(group_edit) == nil: group_edit = ""

proc changed() =
  probs = problems(doc, label_chars())
  up = pedal_upload(sim_doc(doc))
  storage_set(cstring(RigKey & doc.rig_id), cstring(doc.pretty))
  valid_sel()
  update_sim()

proc commit(d: JsonNode) =
  ## A new version of the document: one undo step. (JSON's == ignores the
  ## order of keys, which a reorder changes, so a match is checked as text.)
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
  ## Change the control in a slot on the page shown (made if it isn't there).
  let p = cur_page()
  edit(proc (d: JsonNode) =
    let c = d.ensure_control(s, p)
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

proc relabel(d: JsonNode) =
  ## Drafts from before controls lost their names: the short name is the label.
  for c in d{"controls"}.get_elems & d{"editor"}{"kept"}.get_elems:
    if c{"short"} != nil and c{"label"} == nil: c["label"] = c["short"]
    c.drop "short"
    c.drop "name"
  if d{"display"}{"show_state"} != nil:                 # before the home screen had parts
    d["display"]["switches"] = d["display"]["show_state"]
    d["display"].drop "show_state"

proc save_rigs() =
  storage_set(RigsKey, cstring($(%*{"current": doc.rig_id, "order": rig_order})))

proc stored_rig(id: string): JsonNode =
  let t = $storage_get(cstring(RigKey & id))
  if t == "": return nil
  try:
    result = parse_json(t)
    if result.kind != JObject or result{"icapn"}.get_int(0) != 1: result = nil
  except: result = nil

proc rig_names(): seq[string] =
  for id in rig_order:
    let d = stored_rig(id)
    if d != nil: result.add d.rig_name

proc show(d: JsonNode) =
  ## Open a rig: its own undo history starts empty.
  d.relabel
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
    say("That rig couldn't be read.")
    return
  if d.rig_id != id: d.set_rig_id(id)
  show(d)

proc add_rig(d: JsonNode, name = "") =
  ## A new rig, opened. (Its id is new even when the file it came from had one.)
  var x = d
  if x == nil or x.kind != JObject or x{"icapn"}.get_int(0) != 1: x = parse_json(ExampleDocs[0][2])
  x = x.copy
  x.set_rig_id($fresh_id())
  x["name"] = %unused_name(if name != "": name else: x.rig_name, rig_names())
  show(x)

proc delete_rig() =
  ## This rig goes (Undo brings it back); the last opened before it opens.
  let gone = doc.copy
  storage_drop(cstring(RigKey & doc.rig_id))
  rig_order.keep_it_if(it != doc.rig_id)
  var next: JsonNode = nil
  while next == nil and rig_order.len > 0:
    next = stored_rig(rig_order[0])
    if next == nil: rig_order.delete 0
  if next == nil: add_rig(new_doc("My rig"))
  else: show(next)
  say("Deleted " & gone.rig_name & ".", proc () = show(gone))

proc storage_changed(key: string) =
  ## Another tab changed the stored rigs: follow it (the rig open here, too).
  if key == RigsKey:
    let t = $storage_get(RigsKey)
    if t == "": return
    var order: seq[string]
    try:
      for x in parse_json(t){"order"}.get_elems: order.add x.get_str
    except: return
    order.keep_it_if(it != doc.rig_id)
    rig_order = @[doc.rig_id] & order
  elif key == RigKey & doc.rig_id:
    let d = stored_rig(doc.rig_id)
    if d == nil: return
    if d != doc or $d != $doc:                 # (a reorder is a change too)
      show(d)
      say("This rig was changed in another tab; it's shown as it is now.")
  redraw()

proc start_rigs() =
  ## The rigs as stored; the one draft from before there were rigs becomes the first.
  let t = $storage_get(RigsKey)
  if t != "":
    try:
      for x in parse_json(t){"order"}.get_elems: rig_order.add x.get_str
    except: discard           # (in the browser a bad parse is a JS error, not a CatchableError)
  var d: JsonNode = nil
  if rig_order.len == 0:
    let t = $storage_get(OldDraft)
    if t != "":
      try: d = parse_json(t)
      except: discard
      if d != nil and (d.kind != JObject or d{"icapn"}.get_int(0) != 1): d = nil
    if d == nil: d = parse_json(ExampleDocs[0][2])
    d.set_rig_id($fresh_id())
    show(d)
    storage_drop(OldDraft)
    return
  while rig_order.len > 0:
    d = stored_rig(rig_order[0])
    if d != nil: break
    rig_order.delete 0
  if d == nil: add_rig(nil)
  else:
    if d.rig_id != rig_order[0]: d.set_rig_id(rig_order[0])
    show(d)

# --- the simulator -----------------------------------------------------------------------------

proc reset_sliders(sel: cstring) {.importjs: "document.querySelectorAll(#).forEach((e) => { e.value = 0; })".}

proc reset_state() =
  for j in 0 ..< Pedals: exp_pos[j] = 0
  reset_sliders("#left [data-exp]")
  g_on.clear
  g_opt.clear
  g_knob.clear
  for id, g in doc{"gear"}.get_fields:
    if g.has_onoff: g_on[id] = g{"start"}{"on"}.get_bool(false)
    if g.options.len > 0: g_opt[id] = g{"start"}{"option"}.get_str(g.options[0]{"id"}.get_str)

proc pedal_input(kind: string, index, value: int)

proc pedal_event(kind: cstring, index, value: int) =
  ## The simulated pedal's stream: its memories (gear on, options, knobs) and
  ## its page, as the pedal has them; editing, a touch takes it home. A real
  ## pedal's: also its inputs while editing, and edits made in its menus.
  if pedal != nil and sim == pedal and $kind in ["switch", "turn", "push", "jack", "config", "page"]:
    pedal_input($kind, index, value)
    if $kind != "page": return
  elif $kind in ["switch", "turn", "push", "jack"] and not playing and sim != nil and
     sim_showing.starts_with("edit:") and sim_touched != sim_showing:
    sim_touched = sim_showing
    sim.link_show("home", "switch", 0)
    return
  case $kind
  of "state":
    if index < 0 or index >= sim_states.len: return
    let (id, names) = sim_states[index]
    if id.ends_with(".on"):
      let g = id[0 ..< id.len - 3]
      if doc.gear(g) != nil: g_on[g] = value != 0
    elif id.ends_with(".option"):
      let g = id[0 ..< id.len - 7]
      if doc.gear(g) != nil and value in 0 ..< names.len: g_opt[g] = names[value]
    elif ".knob." in id:
      let k = id.find(".knob.")
      if value >= 0: g_knob[id[0 ..< k] & "." & id[k + 6 .. ^1]] = value
    else: return
  of "page":
    let ids = doc.page_ids
    if not playing or index < 0 or index >= ids.len or ids.len < 2 or page == ids[index]: return
    page = ids[index]
  else: return
  redraw()

proc stop_sim() =
  if sim != nil and sim != pedal: sim.halt()
  sim = nil
  for i in 0 ..< Switches: leds[i] = ""
  clear_screen("screen")

proc restart_sim() =
  ## Boot with what an upload stores: a fresh pedal with the document on it,
  ## on its first page.
  stop_sim()
  reset_state()
  sim_showing = ""
  sim_touched = ""
  midi_log = @[]
  page = if doc.paged: doc.page_ids[0] else: ""
  if pedal != nil:                # a real pedal stands in: never the emulator meanwhile
    sim = pedal
    let cols = pedal.pedal_leds
    for i in 0 ..< min(Switches, cols.len): leds[i] = $cols[i]
    return
  if up.error != "" or not have_sim(): return
  sim_image = image_data("screen")
  if sim_image == nil:
    discard set_timeout(proc () = restart_sim(); redraw(), 50)    # the canvas isn't drawn yet
    return
  var bytes: seq[int]
  for b in up.program: bytes.add int(b)
  sim = new_sim(sim_image, proc (cols: seq[cstring]) =
    var any = false
    for i in 0 ..< min(Switches, cols.len):
      if leds[i] != $cols[i]:
        leds[i] = $cols[i]
        any = true
    if any: redraw(), bytes, cstring(up.config))
  sim.boot_fast()
  sim.start()
  sim.link_full_brightness()      # the pedal's own dimming isn't the rig's: show colours as they are
  sim_states = program_states(up.program)
  sim.link_subscribe(pedal_event)

var
  uploading = false             ## an upload to the simulator is under way
  upload_again = false          ## and the document changed again meanwhile

var
  pedal_uploading = false       ## an upload to the real pedal is under way
  pedal_again = false           ## and the rig changed again meanwhile

proc send_to_pedal() =
  ## Live sync: the rig as it is now to the real pedal (once they're synced),
  ## then noted in the rig's history (not an undo step). Changes made while
  ## one is on its way go next, together.
  if pedal == nil or pedal_state != "connected" or not pedal_ready: return
  let pu = pedal_upload(doc)
  if pu.error != "": return                  # the pedal keeps what it has till it's fixed
  let fp = fp_hex(pu.fingerprint)
  if fp == pedal_sent: return
  if pedal_uploading:
    pedal_again = true
    return
  pedal_uploading = true
  var bytes: seq[int]
  for b in pu.program: bytes.add int(b)
  let to = pedal
  let id = doc.rig_id
  to.upload(bytes, cstring(pu.config), proc (ok: bool) =
    pedal_uploading = false
    if to != pedal: return
    if ok:
      pedal_sent = fp
      sim_states = program_states(pu.program)
      if doc.rig_id == id:
        doc.record_sync fp
        storage_set(cstring(RigKey & doc.rig_id), cstring(doc.pretty))
    elif pedal_state == "connected": say("The change didn't reach the pedal. Check the cable: it goes again with the next change.")
    if pedal_again:
      pedal_again = false
      send_to_pedal()
    redraw())

proc update_sim() =
  ## The document's new version, sent to the running pedal as an upload: it
  ## keeps its state (switches, memories, the page), as a real pedal does.
  if pedal != nil:
    if sim == nil: restart_sim()
    send_to_pedal()
    return
  if sim == nil or up.error != "":
    restart_sim()
    return
  for id, g in doc{"gear"}.get_fields:       # gear that's new starts as the pedal will have it
    if g.has_onoff and id notin g_on: g_on[id] = g{"start"}{"on"}.get_bool(false)
    if g.options.len > 0 and id notin g_opt:
      g_opt[id] = g{"start"}{"option"}.get_str(g.options[0]{"id"}.get_str)
  if uploading:
    upload_again = true
    return
  uploading = true
  var bytes: seq[int]
  for b in up.program: bytes.add int(b)
  let to = sim
  let prog = up.program
  to.upload(bytes, cstring(up.config), proc (ok: bool) =
    uploading = false
    if to != sim: return                     # restarted meanwhile
    if not ok: restart_sim()
    else: sim_states = program_states(prog)
    if ok and upload_again:
      upload_again = false
      update_sim()
    redraw())

proc gear_heard(ch, kind, n, v: int): string =
  ## Follow what the pedal sent (gear on, an option, a knob) and say what it was.
  for id, g in doc{"gear"}.get_fields:
    if g{"channel"}.get_int(1) != ch: continue
    let name = g.name_of(id)
    case kind
    of 0xB0:
      if g.has_onoff and g["on_off"]{"cc"}.get_int == n:
        let on = v == g["on_off"]{"on"}.get_int(127)
        g_on[id] = on
        return name & (if on: " on" else: " off")
      if g.option_send == "cc" and g["options"]["send"]{"cc"}.get_int == n:
        for o in g.options:
          if o{"value"}.get_int == v:
            g_opt[id] = o{"id"}.get_str
            return name & ": " & o.name_of("?")
      for k in g.knobs:
        if k{"cc"}.get_int == n:
          g_knob[id & "." & k{"id"}.get_str] = v
          return name & " " & k.name_of("?")
      for a in g.actions:
        if a.action_kind == "cc" and a.action_number == n:
          return name & ": " & a.name_of("?") & (if v == a.action_value: "" else: " (let go)")
    of 0xC0:
      if g.options.len > 0 and g.option_send == "pc":
        for o in g.options:
          if o{"value"}.get_int == n:
            g_opt[id] = o{"id"}.get_str
            return name & ": " & o.name_of("?")
      for a in g.actions:
        if a.action_kind == "pc" and a.action_number == n: return name & ": " & a.name_of("?")
    of 0x90, 0x80:
      for a in g.actions:
        if a.action_kind == "note" and a.action_number == n:
          return name & ": " & a.name_of("?") & (if kind == 0x80 or v == 0: " (let go)" else: "")
    else: discard
  ""

proc follow_turns_on() =
  ## Options that turn other gear on: the option is the one whose gear is on.
  for id, g in doc{"gear"}.get_fields:
    for o in g.options:
      let t = o{"turns_on"}.get_str
      if t != "" and g_on.get_or_default(t): g_opt[id] = o{"id"}.get_str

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
      let what = gear_heard(ch, kind, bytes[k + 1], bytes[k + 2])
      if what != "": line &= "   " & what
      k += 3
    of 0xF0:
      var e = k
      while e < bytes.len and bytes[e] != 0xF7: inc e
      line = "SysEx, " & $(e - k + 1) & " bytes"
      k = e + 1
    else:
      k += 1
      continue
    midi_log.add line
  follow_turns_on()
  if midi_log.len > 80: midi_log = midi_log[^80 .. ^1]

proc sim_frame(t: float) =
  if sim != nil:
    if sim.lcd_dirty:
      paint(sim_image, "screen")
      sim.clear_dirty
    let bytes = sim.take_midi
    if bytes.len > 0:
      heard(bytes)
      redraw()
  raf(sim_frame)

proc follow_page(steps: JsonNode) =
  ## The pedal's page after these steps (the program changes it; the editor
  ## follows, to show the right switches).
  let ids = doc.page_ids
  if ids.len < 2: return
  for a in steps.get_elems:
    if a.step_kind != "page" or doc.step_missing(a) != "": continue
    let k = ids.find(cur_page())
    page = case a{"to"}.get_str("next")
      of "next": ids[(k + 1) mod ids.len]
      of "prev": ids[(k - 1 + ids.len) mod ids.len]
      else: a["to"].get_str

proc press(i: int, down: bool) =
  if sim == nil or sw_down[i - 1] == down: return
  sw_down[i - 1] = down
  if down:
    let c = doc.control(sw_slot(i), cur_page())
    if c != nil: follow_page(c{"on"}{"press"})
    sim.switch_down(i - 1)
  else: sim.switch_up(i - 1)
  redraw()

proc push(down: bool) =
  if sim == nil or push_down == down: return
  push_down = down
  if down:
    follow_page(doc.control(EncSlot){"on"}{"press"})
    sim.encoder_down()
  else: sim.encoder_up()
  redraw()

proc turn(dir: int) =
  if sim == nil: return
  let e = doc.control(EncSlot)
  if e{"turn"}.get_str == "page" and doc.paged:
    let ids = doc.page_ids
    page = ids[clamp(ids.find(cur_page()) + dir, 0, ids.len - 1)]
  sim.encoder_turn(dir, 1)
  redraw()

proc toe(j: int, down: bool) =
  if sim == nil or toe_down[j - 1] == down: return
  toe_down[j - 1] = down
  if down: follow_page(doc.control(exp_slot(j)){"on"}{"press"})
  sim.set_expression(j - 1, if down: 1.0 else: 0.0)
  redraw()

proc go_to_page(id: string) =
  ## Play: the pedal goes to a page (through the simulator's own way in).
  let k = doc.page_index(id)
  if sim == nil or k < 0: return
  if sim == pedal:
    say("Change the page on the pedal itself.")
    return
  discard sim.send_midi(@[0xBF, PageCc + k, 127])
  page = id

# --- selecting and picking ------------------------------------------------------------------------

proc same(a, b: Sel): bool = a.t == b.t and a.id == b.id

proc select(t, id: string, push_history = false) =
  let s = Sel(t: t, id: id)
  if same(sel, s): return
  if push_history and sel.t != "":
    var here = sel
    here.scroll = panel_scroll()
    hist.add here
  elif not push_history: hist = @[]
  if hist.len > 20: hist = hist[^20 .. ^1]
  sel = s

proc label_text(c: JsonNode): string =
  ## A switch's label as words: "" without one, "…" for one that changes.
  let l = c{"label"}
  if l == nil: "" elif l.kind == JString: l.get_str else: "…"

proc moves_text(c: JsonNode): string =
  ## What an expression jack does, for the drawing: "Amp Volume", "switch".
  if c{"on"}{"press"} != nil: return "switch"
  let xs = c{"on"}{"change"}.get_elems
  if xs.len == 0: return "unused"
  let g = doc.gear(xs[0]{"gear"}.get_str)
  result = if g == nil: "a knob" else: g.name_of("?") & " " & g.knob(xs[0]{"knob"}.get_str).name_of("?")
  if xs.len > 1: result &= " +" & $(xs.len - 1)

proc sel_label(s: Sel): string =
  case s.t
  of "switch":
    let l = label_text(ctl_of(s))
    "Footswitch " & s.id & (if l != "": " · " & l else: "")
  of "exp":
    "Expression jack " & s.id
  of "enc": "Encoder"
  of "page":
    let k = doc.page_index(s.id)
    "Page: " & (if k >= 0: doc.pages[k].name_of(s.id) else: "?")
  of "settings": "Pedal settings"
  of "rig": "Rig steps"
  of "gear": doc.gear(s.id).name_of(s.id)
  of "group": doc.group(s.id).name_of(s.id)
  of "memory": doc.memory(s.id).name_of(s.id)
  else: ""

proc is_control(t: string): bool = t in ["switch", "exp", "enc"]

proc links(s: Sel): seq[(string, string)] =
  ## Everything one thing is connected to: what lights up on the left.
  if s.t == "": return
  if is_control(s.t):
    return ctl_of(s).control_targets
  if s.t == "group":
    for id, _ in doc.group(s.id){"sets"}.get_fields:
      result.add (if doc.memory(id) != nil: ("memory", id) else: ("gear", id))
  if s.t in ["gear", "group", "memory"]:
    for i in 1 .. Switches:
      let c = doc.control(sw_slot(i), cur_page())
      if c != nil and (s.t, s.id) in c.control_targets: result.add ("switch", $i)
    let e = doc.control(EncSlot)
    if e != nil and (s.t, s.id) in e.control_targets: result.add ("enc", "0")
    for j in 1 .. Pedals:
      let c = doc.control(exp_slot(j))
      if c != nil and (s.t, s.id) in c.control_targets: result.add ("exp", $j)
  if s.t in ["gear", "memory"]:
    for gid in doc.groups_with(s.id): result.add ("group", gid)

proc pick_ok(t, id: string): bool =
  if picking.want == w_group: t == "group"
  elif t == "memory": picking.memories and doc.memory(id).mem_can(picking.want)
  else: t == "gear" and doc.gear(id).can(picking.want)

proc start_pick(key, prompt: string, want: Want, current: seq[(string, string)], many: bool,
                done: proc (t, id: string), memories = false) =
  if picking != nil and picking.key == key:
    picking = nil
    return
  group_edit = ""
  picking = Pick(key: key, prompt: prompt, want: want, current: current, many: many, done: done,
                 memories: memories)

proc click_item(t, id: string) =
  if picking != nil:
    if pick_ok(t, id):
      let p = picking
      picking = nil
      p.done(t, id)
    else: say("Pick one of the ones marked on the left, or Esc to stop.")
    return
  if group_edit != "":
    if t == "gear": edit(proc (d: JsonNode) = d.toggle_member(group_edit, id))
    elif t == "memory": edit(proc (d: JsonNode) = d.toggle_mem_member(group_edit, id))
    else: say("Click gear or a memory to add it to the group or take it out; Done when finished.")
    return
  select(t, id)

proc item_class(t, id: string, rel: seq[(string, string)]): string =
  if picking != nil:
    if not pick_ok(t, id): return "dimmed"
    return if (t, id) in picking.current: "target current" else: "target"
  if group_edit != "":
    if t notin ["gear", "memory"]: return "dimmed"
    return if doc.group(group_edit){"sets"}{id} != nil: "member" else: "out"
  if sel.t == t and sel.id == id: return "sel"
  if (t, id) in rel: return "rel"
  ""

# --- small inputs --------------------------------------------------------------------------------

proc text_in(value, aria: string, commit_to: proc (v: string), cls = "in", placeholder = "", maxlen = 0): VNode =
  ## Text that commits on change (blur or Enter): one undo step per edit.
  result = buildHtml(input(class = cls, value = value, `aria-label` = aria, placeholder = placeholder)):
    proc onchange(ev: Event, n: VNode) = commit_to(($ev.value_of).strip)
    proc onkeydown(ev: Event, n: VNode) =
      if ev.key_of == "Enter": ev.blur_target
  if maxlen > 0: result.set_attr("maxlength", $maxlen)

type Stepper = object
  lo, hi: int
  commit: proc (v: int)

var
  steppers: seq[Stepper]   ## this render's number boxes, by their buttons' data-k
  step_hold: tuple[on: bool, s: Stepper, box: Element, dir, cur, timer, n: int]

proc step_button_of(ev: Event): Element {.importjs: "((e) => e.target.closest ? e.target.closest('.stepper .step') : null)(#)".}
proc data_of(e: Element, key: cstring): cstring {.importjs: "(#.dataset[#] || '')".}
proc box_of(e: Element): Element {.importjs: "#.parentNode.querySelector('input')".}
proc box_text(e: Element): cstring {.importjs: "#.value".}
proc set_box_text(e: Element, v: cstring) {.importjs: "#.value = #".}

proc parse_box(s: string, lo, hi: int): int =
  try: clamp(int(parse_float(s.strip) + 0.5), lo, hi) except ValueError: lo

proc step_once() =
  ## One step of the held button, shown in the box; committed on release.
  template h: untyped = step_hold
  h.cur = clamp(h.cur + h.dir, h.s.lo, h.s.hi)
  h.box.set_box_text(cstring($h.cur))

proc step_tick() =
  if not step_hold.on: return
  step_once()
  inc step_hold.n
  step_hold.timer = set_timeout(step_tick, if step_hold.n > 12: 30 else: 90)

proc step_start(ev: Event) =
  ## − / + pressed: one step now; held, it repeats after 400 ms and speeds up.
  let b = ev.step_button_of
  if b == nil: return
  ev.prevent_default()                       # no focus, no text selected
  let k = parse_int($b.data_of("k"))
  if k >= steppers.len: return
  let s = steppers[k]
  let box = b.box_of
  step_hold = (on: true, s: s, box: box, dir: parse_int($b.data_of("d")),
               cur: parse_box($box.box_text, s.lo, s.hi), timer: -1, n: 0)
  step_once()
  step_hold.timer = set_timeout(step_tick, 400)

proc step_end() =
  if not step_hold.on: return
  step_hold.on = false
  if step_hold.timer >= 0: clear_timeout(step_hold.timer)
  step_hold.s.commit(step_hold.cur)
  redraw()

proc num_in(value: int, aria: string, commit_to: proc (v: int), lo = 0, hi = 127): VNode =
  ## A number box with − and + beside it (held, they repeat), the same in every
  ## browser and on touch. Typing commits on Enter or leaving; ↑ ↓ step it.
  steppers.add Stepper(lo: lo, hi: hi, commit: commit_to)
  let k = $(steppers.len - 1)
  buildHtml(span(class = "stepper")):
    button(class = "step", tabindex = "-1", `data-k` = k, `data-d` = "-1", `aria-label` = aria & " down",
           disabled = value <= lo):
      text "−"
    input(class = "in num", `type` = "text", inputmode = "numeric", value = $value, `aria-label` = aria):
      proc onchange(ev: Event, n: VNode) =
        try: commit_to(clamp(int(parse_float(($ev.value_of).strip) + 0.5), lo, hi))
        except ValueError: redraw()
      proc onkeydown(ev: Event, n: VNode) =
        let key = $ev.key_of
        if key in ["ArrowUp", "ArrowDown"]:
          ev.prevent_default()
          let cur = parse_box($ev.value_of, lo, hi)
          commit_to(clamp(cur + (if key == "ArrowUp": 1 else: -1), lo, hi))
        elif key == "Enter": ev.blur_target
    button(class = "step", tabindex = "-1", `data-k` = k, `data-d` = "1", `aria-label` = aria & " up",
           disabled = value >= hi):
      text "+"

proc choice(value: string, options: seq[(string, string)], aria: string, commit_to: proc (v: string)): VNode =
  buildHtml(select(class = "in", `aria-label` = aria)):
    for (v, t) in options:
      option(value = v, selected = (v == value)): text t
    proc onchange(ev: Event, n: VNode) = commit_to($ev.value_of)

proc button_to(label: string, act: proc (), cls = "btn", title = ""): VNode =
  buildHtml(button(class = cls, title = title)):
    text label
    proc onclick(ev: Event, n: VNode) = act()

proc go_link(t, id: string, words = ""): VNode =
  let s = Sel(t: t, id: id)
  buildHtml(a(class = "go")):
    text(if words != "": words else: sel_label(s))
    proc onclick(ev: Event, n: VNode) =
      if picking != nil or group_edit != "":
        say("Finish picking first (or Esc).")
        return
      select(t, id, push_history = true)

proc hint(words: string): VNode = buildHtml(p(class = "hint")): text words

# --- the left: what you have ------------------------------------------------------------------------

proc knob_angle(v: int): string = $(-135 + 270 * v div 127) & "deg"

proc knob_icon(v: int, name: string): VNode =
  result = buildHtml(italic(class = if v < 0: "kn unk" else: "kn",
                       title = name & (if v < 0: ": not sent yet" else: ": " & $v)))
  discard result.styled("--a:" & (if v < 0: "0deg" else: knob_angle(v)))

proc gear_chip(id: string, rel: seq[(string, string)]): VNode =
  let g = doc.gear(id)
  let cls = "chip " & item_class("gear", id, rel)
  if g.does_nothing:
    return buildHtml(button(class = cls & " unset", `data-t` = "gear", `data-id` = id, `data-drag` = "gear")):
      span(class = "ct"): bold: text g.name_of(id)
      small: text "Not set up yet"
      proc onclick(ev: Event, n: VNode) = click_item("gear", id)
  result = buildHtml(button(class = cls, `data-t` = "gear", `data-id` = id, `data-drag` = "gear")):
    span(class = "ct"):
      if g.has_onoff:
        let on = g_on.get_or_default(id)
        italic(class = if on: "led on" else: "led", title = if on: "On" else: "Off")
      bold: text g.name_of(id)
    if g.options.len > 0:
      span(class = "lcd"): text g.option(g_opt.get_or_default(id)).name_of("—")
    if g.knobs.len > 0:
      span(class = "kns"):
        for k, kn in g.knobs:
          if k < 4: knob_icon(g_knob.get_or_default(id & "." & kn{"id"}.get_str, -1), kn.name_of("?"))
        if g.knobs.len > 4:
          em: text "+" & $(g.knobs.len - 4)
    if not g.has_onoff and g.options.len == 0 and g.knobs.len == 0:
      small: text $g.actions.len & (if g.actions.len == 1: " action" else: " actions")
    proc onclick(ev: Event, n: VNode) = click_item("gear", id)

proc group_pill(id: string, rel: seq[(string, string)]): VNode =
  let on = doc.matches(id, g_on, g_opt, g_knob)
  buildHtml(button(class = "pill " & item_class("group", id, rel), `data-t` = "group", `data-id` = id, `data-drag` = "group")):
    italic(class = if on: "dot lit" else: "dot")
    text doc.group(id).name_of(id)
    proc onclick(ev: Event, n: VNode) = click_item("group", id)

proc mem_words(m: JsonNode): string =
  ## What a memory holds, briefly: "yes or no", "Verse, Chorus", "0–127".
  case m.mem_kind
  of "enum": m.mem_values.map_it(m.value_name(it)).join(", ")
  of "int": $m.mem_lo & "–" & $m.mem_hi
  else: "yes or no"

proc memory_chip(id: string, rel: seq[(string, string)]): VNode =
  let m = doc.memory(id)
  buildHtml(button(class = "mchip " & item_class("memory", id, rel), `data-t` = "memory", `data-id` = id)):
    text m.name_of(id)
    small: text mem_words(m)
    proc onclick(ev: Event, n: VNode) = click_item("memory", id)

proc led_glow(seen: string): string =
  ## A ring's colour, "#rrggbb" as it looks, glowing when it's bright.
  if seen.len != 7 or seen == "#000000": return "--c:#111;--g:0"
  let v = parse_hex_int(seen[1 .. ^1])
  let m = max(v shr 16, max((v shr 8) and 255, v and 255))
  "--c:" & seen & ";--g:" & (if m > 200: "1" else: "0")

proc switch_cell(i: int, rel: seq[(string, string)]): VNode =
  let c = doc.control(sw_slot(i), cur_page())
  let shared = doc.shared(sw_slot(i))
  var colour = led_hex(leds[i - 1])                       # the simulator's LED, as it looks
  if colour == "" and c != nil and c{"light"} != nil:     # unlit (an always-lit one: lit)
    let k = light_colours(c)
    if doc.light_mode(c) == "always": colour = doc.shade_hex(k.colour, k.level)
    else:
      let (uc, ul) = doc.unlit_shade(k)
      colour = doc.shade_hex(uc, ul)
  let short = label_text(c)
  result = buildHtml(button(class = "sw " & item_class("switch", $i, rel) & (if sw_down[i - 1]: " down" else: ""),
                            `data-t` = "switch", `data-id` = $i,
                            title = "Footswitch " & $i & (if shared: ", the same on every page" else: "") &
                                    (if playing: " (key " & $(i mod 10) & ")" else: ""))):
    italic(class = "ring")
    span(class = if short == "": "num" else: ""): text(if short == "": $i else: short)
    if shared: small(class = "all"): text "ALL PAGES"
    proc onclick(ev: Event, n: VNode) =
      if playing: select("switch", $i)
      else: click_item("switch", $i)
  discard result[0].styled(led_glow(colour))

proc exp_row(j: int, rel: seq[(string, string)]): VNode =
  let c = doc.control(exp_slot(j))
  let name = moves_text(c)
  let toe_mode = c{"on"}{"press"} != nil     # a switch on the jack
  let cls = "exp " & item_class("exp", $j, rel)
  if toe_mode:
    result = buildHtml(tdiv(class = cls, `data-t` = "exp", `data-id` = $j)):
      span: text "EXP " & $j & " · " & name
      button(class = if toe_down[j - 1]: "toe down" else: "toe", `data-toe` = $j,
             title = if playing: "Press the switch" else: "A switch on the expression jack"): text "SWITCH"
      output()
      proc onclick(ev: Event, n: VNode) =
        if not playing: click_item("exp", $j)
    return
  result = buildHtml(label(class = cls, `data-t` = "exp", `data-id` = $j)):
    span: text "EXP " & $j & " · " & name
    # Its value attribute stays put: when an element's attributes change,
    # Karax sets them all again, `type` too, and the browser drops the drag.
    # A listener on the document (in `start`) moves the pedal instead.
    input(`type` = "range", min = "0", max = "127", value = "0", disabled = not playing,
          `data-exp` = $j, `aria-label` = "Expression pedal " & $j)
    output: text $exp_pos[j - 1]
    proc onclick(ev: Event, n: VNode) =
      if not playing: click_item("exp", $j)

proc enc_button(rel: seq[(string, string)]): VNode =
  let e = doc.control(EncSlot)
  let use = e{"turn"}.get_str("")
  var v = 64
  var what = "nothing yet"
  if use == "midi" and e{"knob"} != nil:
    let g = doc.gear(e["knob"]{"gear"}.get_str)
    let kid = e["knob"]{"knob"}.get_str
    v = g_knob.get_or_default(e["knob"]{"gear"}.get_str & "." & kid, 64)
    what = g.name_of("?") & " " & g.knob(kid).name_of("?")
  result = buildHtml(button(class = "encctl " & item_class("enc", "0", rel), `data-t` = "enc", `data-id` = "0",
                            title = if playing: "The encoder: scroll over it to turn it" else: "The encoder")):
    italic(class = "encknob")
    span(class = "enct"):
      bold: text "ENC"
      if use == "midi":
        em(class = "midi"): text "MIDI"
        small: text what
      else:
        small: text(case use
          of "scroll": "scrolls log"
          of "brightness": "brightness"
          of "page": "changes page"
          else: "does nothing")
    proc onclick(ev: Event, n: VNode) =
      if playing: select("enc", "0")
      else: click_item("enc", "0")
  discard result[0].styled("--a:" & knob_angle(v))

# (A closure made in a loop shares the loop's variables in Nim, so each row
# with its own handlers is built by a proc of its own.)

proc page_tab(k: int): VNode =
  let pg = doc.pages[k]
  let id = pg{"id"}.get_str
  let uses = sel.t in ["gear", "group"] and id != cur_page() and
    doc{"controls"}.get_elems.any_it(it{"page"}.get_str == id and (sel.t, sel.id) in it.control_targets)
  let cls = "ptab" & (if id == cur_page() or not doc.paged: " on" else: "") & (if sel.t == "page" and sel.id == id: " sel" else: "") &
            (if uses: " rel" else: "")
  result = buildHtml(button(class = cls, `data-id` = id)):
    text pg.name_of("Page " & $(k + 1))
    if not doc.goes_elsewhere(id):
      span(class = "warn", title = "No switch on this page goes to another page"): text "!"
    proc onclick(ev: Event, n: VNode) =
      if playing:
        if doc.paged: go_to_page(id)
      elif picking == nil and group_edit == "":
        page = id
        select("page", id)
  if doc.paged: result.set_attr("data-drag", "page")

proc page_tabs(rel: seq[(string, string)]): VNode =
  result = buildHtml(tdiv(class = "pages")):
    span(class = "plabel"): text "Pages"
    for k in 0 ..< doc.pages.len: page_tab(k)
    if not playing:
      button(class = "ptab add", title = "Another page: a different set of switch assignments, switched with a “Go to page” step"):
        text "+"
        proc onclick(ev: Event, n: VNode) =
          var id = ""
          edit(proc (d: JsonNode) = id = d.add_page())
          page = id
          select("page", id)

proc example_item(k: int): VNode =
  button_to(ExampleDocs[k][1], proc () =
    add_rig(parse_json(ExampleDocs[k][2])), "item",
    "A copy of the example, as a rig of your own")

proc rig_item(id: string): VNode =
  let d = stored_rig(id)
  let here = id == doc.rig_id
  let name = if here: doc.rig_name elif d != nil: d.rig_name else: "(unreadable)"
  buildHtml(button(class = if here: "item on" else: "item", `aria-current` = (if here: "true" else: "false"))):
    text (if here: "✓ " else: "") & name
    proc onclick(ev: Event, n: VNode) =
      open_menu = ""
      open_rig(id)

proc name_menu(): VNode =
  buildHtml(tdiv(class = "menu")):
    label(class = "field"):
      text "Name"
      text_in(doc.rig_name, "Name", proc (v: string) =
        edit(proc (d: JsonNode) = d["name"] = %(if v == "": "My rig" else: v)))
    h6: text "Your rigs"
    for id in rig_order: rig_item(id)
    hr()
    button_to("+ New rig", proc () = add_rig(new_doc(), "My rig"), "item")
    button_to("Duplicate", proc () = add_rig(doc, doc.rig_name & " copy"), "item")
    button_to("Delete this rig", proc () = delete_rig(), "item danger")
    h6: text "Examples"
    for k in 0 ..< ExampleDocs.len: example_item(k)
    h6: text "File"
    button_to("Open a file…", proc () =
      open_menu = ""
      choose_file(proc (t: cstring) =
        try:
          let d = parse_json($t)
          if d{"icapn"}.get_int(0) != 1: say("That file isn't an iCap'n document.")
          else: add_rig(d)
        except: say("That file isn't JSON.")
        redraw()), "item", "Opens as a new rig")
    button_to("Save as a file", proc () =
      open_menu = ""
      download(cstring(slug_file(doc.rig_name) & ".json"), cstring(doc.pretty)), "item")

proc problem_sel(p: Problem): (Sel, string) =
  ## Where a problem is: what to select, and the page.
  var what = p.what
  var pg = ""
  let at = what.find('@')
  if at >= 0:
    pg = what[at + 1 .. ^1]
    what = what[0 ..< at]
  let parts = what.split(' ')
  case parts[0]
  of "switch": (Sel(t: "switch", id: parts[1]), pg)
  of "exp": (Sel(t: "exp", id: parts[1]), pg)
  of "encoder": (Sel(t: "enc", id: "0"), pg)
  of "page": (Sel(t: "page", id: parts[1]), parts[1])
  of "start", "touched", "power_changed", "timer", "hears": (Sel(t: "rig", id: "0"), pg)
  else: (Sel(), pg)

proc problem_item(pr: Problem): VNode =
  let (s, pg) = problem_sel(pr)
  buildHtml(button(class = "item")):
    bold: text(if s.t != "": sel_label(s) else: pr.what)
    text " " & pr.text
    proc onclick(ev: Event, n: VNode) =
      open_menu = ""
      if pg != "": page = pg
      if s.t != "": select(s.t, s.id)

proc problems_menu(): VNode =
  buildHtml(tdiv(class = "menu wide")):
    if up.error != "":
      p(class = "warn-box"): text "The pedal can't run this yet: " & up.error
    for pr in probs: problem_item(pr)

proc add_memory_clicked() =
  ## A new memory: picked for the step asking, if one is (of the kind it
  ## wants), else shown.
  if group_edit != "":
    say("Finish choosing the group's gear first (Done).")
    return
  let w = if picking != nil and picking.memories: picking.want else: w_none
  if picking != nil and not picking.memories:
    say("This needs " & (if picking.want == w_group: "a group" else: "gear") & ", not a memory.")
    return
  let kind = case w
    of w_options: "enum"
    of w_knob: "int"
    else: "bool"
  var id = ""
  edit(proc (d: JsonNode) = id = d.add_memory(kind))
  if picking != nil:
    let p = picking
    picking = nil
    p.done("memory", id)
  else:
    playing = false
    select("memory", id)

proc left(): VNode =
  let rel = links(sel)
  let n_probs = probs.len + (if up.error != "": 1 else: 0)
  result = buildHtml(section(class = "left", id = "left")):
    tdiv(class = "bar"):
      span(class = "brand"): text "iCap'n"
      tdiv(class = "menuwrap"):
        button(class = "docname", title = "Your rigs, examples, files"):
          text doc.rig_name & " ▾"
          proc onclick(ev: Event, n: VNode) = open_menu = (if open_menu == "name": "" else: "name")
        if open_menu == "name": name_menu()
      button(class = "btn icon", title = "Undo (⌘Z)", disabled = past.len == 0):
        verbatim(UndoIcon)
        proc onclick(ev: Event, n: VNode) = undo()
      button(class = "btn icon", title = "Redo (⇧⌘Z)", disabled = future.len == 0):
        verbatim(RedoIcon)
        proc onclick(ev: Event, n: VNode) = redo()
      if n_probs > 0:
        tdiv(class = "menuwrap"):
          button(class = "btn probs", title = "What keeps parts of this from reaching the pedal"):
            text "⚠ " & $n_probs
            proc onclick(ev: Event, n: VNode) = open_menu = (if open_menu == "problems": "" else: "problems")
          if open_menu == "problems": problems_menu()
      span(class = "grow")
      if dev:
        a(class = "btn link", href = "../index.html", title = "The document as text (for development)"): text "Text"
      button_to("+ Group", proc () =
        if group_edit != "": say("Finish choosing the group's gear first (Done).")
        elif picking != nil and picking.want != w_group: say("This step needs gear, not a group.")
        else:
          var id = ""
          edit(proc (d: JsonNode) = id = d.add_group())
          if picking != nil:
            let p = picking
            picking = nil
            p.done("group", id)
          else:
            playing = false
            select("group", id)
            group_edit = id)
      button_to("+ Gear", proc () =
        if group_edit != "": say("Finish choosing the group's gear first (Done).")
        elif picking != nil and picking.want == w_group: say("This step needs a group, not gear.")
        else:
          var id = ""
          let w = if picking != nil: picking.want else: w_none
          edit(proc (d: JsonNode) =
            id = d.add_gear()
            if w != w_none: d.add_capability(id, w))
          if picking != nil:
            let p = picking
            picking = nil
            p.done("gear", id)
          else: select("gear", id))
    tdiv(class = "sec"):
      h6: text "Groups"
      tdiv(class = "pills"):
        if doc.group_ids.len == 0: span(class = "empty"): text "No groups yet"
        for id in doc.group_ids: group_pill(id, rel)
    tdiv(class = "sec"):
      h6: text "Gear"
      tdiv(class = "chips"):
        if doc.gear_ids.len == 0: span(class = "empty"): text "No gear yet"
        for id in doc.gear_ids: gear_chip(id, rel)
    tdiv(class = "sec mems"):
      tdiv(class = "sechead"):
        h6: text "Memories"
        button(class = "btn small", title = "Something for the rig's steps to keep: yes or no, one of a list, a number"):
          text "+ Memory"
          proc onclick(ev: Event, n: VNode) = add_memory_clicked()
      tdiv(class = "mchips"):
        if doc.memories.len == 0: span(class = "empty"): text "None: steps can keep things here"
        for id in doc.memory_ids: memory_chip(id, rel)
    tdiv(class = "sec"):
      tdiv(class = "sechead"):
        h6: text "Pedal"
        button(class = "btn small" & (if sel.t == "settings": " on" else: ""),
               title = "The pedal's own settings: palette, screen, wireless, MIDI"):
          text "⚙ Settings"
          proc onclick(ev: Event, n: VNode) =
            if picking == nil and group_edit == "": select("settings", "0")
      tdiv(class = (if playing: "pedal playing" else: "pedal") & (if sel.t == "rig": " picked" else: ""),
           title = "The pedal: click around the switches for the rig's own steps"):
        proc onclick(ev: Event, n: VNode) =
          # Its body, not a switch, a jack or the encoder.
          if picking != nil or group_edit != "" or ev.inside("[data-t]") or ev.inside("button") or
             ev.inside("input") or ev.inside("label"): return
          select("rig", "0")
        tdiv(class = "sws"):
          for i in 1 .. Switches: switch_cell(i, rel)
        tdiv(class = "ctlrow"):
          tdiv(class = "exps"):
            for j in 1 .. Pedals: exp_row(j, rel)
          enc_button(rel)
      page_tabs(rel)

# --- the right: the pedal's screen and how things work ----------------------------------------------

proc go_back(k: int) =
  ## Back to an earlier place in the history, scrolled where it was left.
  sel = hist[k]
  back_scroll = sel.scroll
  sel.scroll = 0
  hist.set_len(k)

proc crumb(k: int): VNode =
  buildHtml(a):
    text sel_label(hist[k])
    proc onclick(ev: Event, n: VNode) = go_back(k)

proc crumbs(): VNode =
  buildHtml(tdiv(class = "crumbs")):
    if hist.len > 0:
      button(class = "btn link", title = "Back"):
        text "‹"
        proc onclick(ev: Event, n: VNode) = go_back(hist.len - 1)
    let first = max(0, hist.len - 2)
    for k in first ..< hist.len:
      crumb(k)
      text " › "
    bold: text(if sel.t == "": "Nothing selected" else: sel_label(sel))

proc banner(): VNode =
  if picking != nil:
    let now = if picking.current.len > 0:
                (if picking.many: "The ones marked “now” are already in it. " else: "The one marked “now” is what it has. ")
              else: ""
    return buildHtml(tdiv(class = "banner")):
      p:
        text picking.prompt
        br()
        small: text now & "Click one on the left, or + " & (if picking.want == w_group: "Group" else: "Gear") &
                    " to make a new one. Esc cancels."
      button_to("Cancel", proc () = picking = nil)
  if group_edit != "":
    return buildHtml(tdiv(class = "banner")):
      p: text "Choosing what " & doc.group(group_edit).name_of("the group") & " sets: click gear on the left to add it or take it out."
      button_to("Done", proc () = group_edit = "", "btn primary")
  buildHtml(tdiv())

proc set_sim_closed(closed: bool) =
  sim_closed = closed
  storage_set(SimHiddenKey, if closed: "1" else: "0")
  if not closed: sim_repaint = true      # a canvas shown again starts blank

# --- a real pedal: connecting, syncing, and what it does while connected ---------------------------

const PedalSays = [("no-sysex", "MIDI access wasn't allowed. Allow it for this site, then connect again."),
                   ("not-found", "No pedal found. Plug it in over USB, then connect again."),
                   ("no-answer", "The pedal didn't answer. Its firmware may be too old to connect."),
                   ("no-webmidi", "Connecting needs Chrome or Edge."),
                   ("insecure", "Connecting needs the editor over https.")]

proc pedal_rig(p: JsSim): PedalRig =
  let r = try: parse_json($p.pedal_rig_of) except: new_j_object()
  PedalRig(id: r{"id"}.get_str, version: r{"version"}.get_str, fingerprint: r{"fingerprint"}.get_str,
           edited: r{"edited"}.get_bool)

proc store_rig(d: JsonNode) =
  ## Another rig kept in the editor, not opened.
  storage_set(cstring(RigKey & d.rig_id), cstring(d.pretty))
  rig_order.keep_it_if(it != d.rig_id)
  rig_order.add d.rig_id
  save_rigs()

proc load_pedal_settings() =
  if pedal == nil: return
  let p = pedal
  p.read_settings(proc (j: cstring) =
    if p != pedal or $j == "": return
    try: pedal_settings = parse_json($j)
    except: return
    redraw())

var syncing = false               ## deciding (opening the pedal's rig mustn't start it again)

proc run_choice(action: SyncAction) =
  ## The dialog's choice, step by step (connect.nim's `plan`).
  let pl = plan(action)
  let pd = sync_pedal_doc
  sync_open = false
  if (pl.take or pl.open) and pd == nil:
    say("The pedal's rig couldn't be read. Connect again to try once more.")
    return
  var names = rig_names()
  if pd != nil: names.add pd.rig_name
  if pl.keep_editor: store_rig(kept_rig(doc, names, $fresh_id()))     # renamed, a new id
  syncing = true
  if pl.take:
    let t = taken_rig(pd, doc, sync_pedal_fp, doc.rig_id)
    if t.rig_id == doc.rig_id: commit(t)          # the same rig: an undo step
    else:                                         # another: it stands in for this one, kept above
      storage_drop(cstring(RigKey & doc.rig_id))
      rig_order.keep_it_if(it != doc.rig_id)
      show(t)
  if pl.open:
    let t = taken_rig(pd, nil, sync_pedal_fp, $fresh_id())
    t["name"] = %unused_name(t.rig_name, rig_names())
    show(t)
  syncing = false
  if pl.take or pl.open: pedal_sent = sync_pedal_fp     # it has that one already
  pedal_ready = true
  if pl.upload: send_to_pedal()
  redraw()

proc pedal_sync(connecting = false) =
  ## On each connect (and opening another rig while connected): which rig is
  ## newer (connect.nim); the same needs nothing, a new pedal takes this one,
  ## anything else asks. Connecting, a pedal with one of the editor's other
  ## rigs opens that one first; opening another rig is a choice, so it stays.
  if pedal == nil or pedal_state != "connected" or syncing: return
  pedal_ready = false
  sync_open = false
  let pr = pedal.pedal_rig
  if connecting and pr.id != "" and pr.id != doc.rig_id and pr.id in rig_order and stored_rig(pr.id) != nil:
    syncing = true
    open_rig(pr.id)               # the pedal's rig is one of these: decide against it
    syncing = false
  let pu = pedal_upload(doc)
  let kind = doc.sync_case(fp_hex(pu.fingerprint), pr)
  case kind
  of SC_SAME:
    pedal_sent = pr.fingerprint
    pedal_ready = true
    say("Connected. The pedal has this rig.")
  of SC_FACTORY:
    pedal_ready = true
    send_to_pedal()
    say("Connected. This rig was sent to the pedal.")
  else:
    let p = pedal
    p.read_rig(proc (config: cstring, ok: bool) =
      if p != pedal: return
      let r = if ok: doc_from_pedal($config) else: FromPedal(error: "unread")
      sync_pedal_doc = r.doc
      sync_pedal_fp = pr.fingerprint
      sync_dlg = sync_dialog(kind, doc, r.doc, rig_names())
      sync_open = true
      redraw())

proc take_pedal_edit() =
  ## A change made in the pedal's own menus: taken here as an undo step.
  let p = pedal
  let fp = p.pedal_rig.fingerprint
  p.read_rig(proc (config: cstring, ok: bool) =
    if p != pedal or not pedal_ready: return
    let r = if ok: doc_from_pedal($config) else: FromPedal(error: "unread")
    if r.doc == nil:
      say("The pedal's rig changed but couldn't be read.")
      return
    pedal_sent = fp
    commit(taken_rig(r.doc, doc, fp, doc.rig_id))
    say("Changed on the pedal, and taken here.", proc () = undo())
    redraw())

proc pedal_input(kind: string, index, value: int) =
  ## A real pedal's stream: editing, an input opens what it touched (on the
  ## pedal's page); its menus' edits come here.
  case kind
  of "page": pedal_page = index
  of "config":
    if (value and 1) != 0: take_pedal_edit()
    if (value and 2) != 0: load_pedal_settings()
  else:
    if playing or sync_open: return
    let ids = doc.page_ids
    if doc.paged and pedal_page in 0 ..< ids.len: page = ids[pedal_page]
    case kind
    of "switch":
      if value == 1 and index in 0 ..< Switches: select("switch", $(index + 1), true)
    of "jack":
      if index in 0 ..< Pedals and not (sel.t == "exp" and sel.id == $(index + 1)): select("exp", $(index + 1), true)
    of "turn", "push":
      if sel.t != "enc": select("enc", "", true)
    else: discard
  redraw()

proc pedal_changed(state: cstring, p: JsSim) =
  case $state
  of "connected":
    pedal = p
    fw_pedal = nil
    pedal_state = "connected"
    if fw_progress < 0: fw_dlg = nil          # (updated by hand, and plugged back in)
    if sim != nil and sim != pedal: sim.halt()     # one simulator at a time: the pedal's the pedal
    sim = nil
    restart_sim()
    sim_showing = ""
    sim_touched = ""
    if not pedal_listening:
      pedal_listening = true
      pedal.link_subscribe(pedal_event)
    pedal_rows = try: pedal_setting_rows(parse_json($p.pedal_board_of)) except: @[]
    load_pedal_settings()
    pedal_sync(connecting = true)
  of "firmware":
    # It runs other firmware than this editor carries: nothing's synced or
    # driven until it's updated (the simulator carries on meanwhile).
    fw_pedal = p
    pedal_state = "firmware"
    if fw_progress < 0:
      fw_dlg = %*{"kind": "other", "firmware": parse_json($p.pedal_firmware)}
  of "lost":
    if p == pedal or p == fw_pedal:
      pedal_state = "lost"
      pedal_ready = false
      sync_open = false
  else: discard
  redraw()

proc connect_now(asked: bool) =
  ## Connect (asked: the button; else quietly, to the last pedal, on load).
  if pedal != nil or fw_pedal != nil or pedal_state == "connecting": return
  pedal_state = "connecting"
  connect_pedal(proc (cols: seq[cstring]) =
    var any = false
    for i in 0 ..< min(Switches, cols.len):
      if leds[i] != $cols[i]:
        leds[i] = $cols[i]
        any = true
    if any: redraw(),
    pedal_changed,
    proc (words: cstring) =                  # an input, a setting or a screen it didn't get
      if pedal != nil and pedal_state == "connected":
        say($words)
        redraw(),
    proc (reason: cstring) =
      if $reason == "": return
      if pedal_state == "connecting": pedal_state = ""
      if asked and $reason == "no-answer":
        # Something's there but doesn't speak this protocol: older firmware.
        fw_dlg = %*{"kind": "old", "firmware": {"editor": parse_json($carried_firmware())}}
      elif asked:
        var words = "Couldn't connect to the pedal."
        for (k, w) in PedalSays:
          if k == $reason: words = w
        say(words)
      redraw())
  redraw()

proc disconnect() =
  ## Let the pedal go; the simulator takes over, booted with the rig as it is.
  let p = pedal
  if fw_pedal != nil: fw_pedal.halt()
  fw_pedal = nil
  pedal = nil
  pedal_state = ""
  pedal_ready = false
  pedal_listening = false
  pedal_sent = ""
  pedal_uploading = false
  pedal_again = false
  sync_open = false
  pedal_rows = @[]
  pedal_settings = nil
  if p != nil: p.halt()
  sim = nil
  restart_sim()
  redraw()

proc sync_view(): VNode =
  buildHtml(tdiv(class = "scrim")):
    tdiv(class = if sync_dlg.loud: "dialog loud" else: "dialog", role = "dialog", `aria-modal` = "true"):
      h3: text sync_dlg.title
      p: text sync_dlg.text
      tdiv(class = "choices"):
        for k, c in sync_dlg.choices:
          let action = c.action
          button(class = if k == 0: "choice first" else: "choice"):
            bold: text c.label
            small: text c.detail
            proc onclick(ev: Event, v: VNode) = run_choice(action)
      button(class = "btn link"):
        text "Disconnect instead"
        proc onclick(ev: Event, v: VNode) = disconnect()

proc fw_words(f: JsonNode): string =
  ## "0.1.0 (build 1a2b3c4d)"
  let v = f{"version"}.get_str("")
  let b = f{"build"}.get_str("")
  if v == "" and b == "": "unknown"
  elif b == "": v
  else: v & " (build " & b & ")"

const FlashByHand = "Unplug the pedal, then hold its BOOTSEL button while you plug it back in. " &
                    "A drive called RPI-RP2 appears: copy the firmware file onto it. The pedal restarts " &
                    "with it and connects again by itself."

proc fw_bar(): VNode =
  buildHtml(tdiv(class = "bar")).styled("width:" & $int(fw_progress * 100) & "%")

proc firmware_view(): VNode =
  ## The pedal runs other firmware than this editor carries: update it, or
  ## say how to by hand.
  let kind = fw_dlg{"kind"}.get_str("")
  let f = fw_dlg{"firmware"}
  let can = f{"pedal"}{"canUpdate"}.get_bool(false) and fw_pedal != nil
  buildHtml(tdiv(class = "scrim")):
    tdiv(class = "dialog", role = "dialog", `aria-modal` = "true"):
      if fw_progress >= 0:
        h3: text "Updating the pedal"
        p: text "Keep it plugged in. It restarts with the new firmware at the end; until then it runs the one it has."
        tdiv(class = "progress"): fw_bar()
      elif kind == "old":
        h3: text "The pedal didn't answer"
        p: text "Something's plugged in that doesn't speak to this editor: probably a pedal with older firmware, " &
                "which can't be updated from here. This editor needs " & fw_words(f{"editor"}) & "."
        p: text FlashByHand
        tdiv(class = "choices"):
          button(class = "choice first"):
            bold: text "Download the firmware"
            small: text "The file to copy onto the pedal"
            proc onclick(ev: Event, v: VNode) = download_firmware()
        button(class = "btn link"):
          text "Close"
          proc onclick(ev: Event, v: VNode) = (fw_dlg = nil; redraw())
      else:
        h3: text "The pedal needs a firmware update"
        p: text "This pedal runs firmware " & fw_words(f{"pedal"}) & "; this editor works with " &
                fw_words(f{"editor"}) & ". Nothing is sent to it until it runs that."
        if fw_error != "": p(class = "error"): text fw_error
        tdiv(class = "choices"):
          if can:
            button(class = "choice first"):
              bold: text "Update the pedal"
              small: text "Takes a minute. Its rig and settings stay."
              proc onclick(ev: Event, v: VNode) =
                let p = fw_pedal
                fw_error = ""
                fw_progress = 0
                redraw()
                p.update_pedal(proc (done, total: int) =
                  fw_progress = (if total > 0: done / total else: 0.0)
                  redraw(),
                proc (ok: bool, words: cstring) =
                  fw_progress = -1
                  if ok:
                    fw_dlg = nil
                    say("The pedal's firmware is updated.")
                  else:
                    fw_error = (if $words != "": $words else: "The update didn't finish.") &
                               " The pedal still runs the firmware it had."
                  redraw())
          button(class = if can: "choice" else: "choice first"):
            bold: text "Download the firmware"
            small: text(if can: "To update it by hand instead" else: "The file to copy onto the pedal")
            proc onclick(ev: Event, v: VNode) = download_firmware()
        if not can: p: text FlashByHand
        button(class = "btn link"):
          text "Disconnect"
          proc onclick(ev: Event, v: VNode) = (fw_dlg = nil; disconnect())

proc pedal_controls(): VNode =
  ## The header's Connect, or the pedal connected (or coming back) and Disconnect.
  if pedal == nil and fw_pedal == nil:
    let why = if have_pedal_js(): $pedal_unavailable() else: "Connecting isn't available here"
    return buildHtml(button(class = "btn connect", disabled = why != "" or pedal_state == "connecting",
                            title = if why != "": why else: "Connect a pedal over USB: it plays and edits like the simulator")):
      text(if pedal_state == "connecting": "Connecting…" else: "Connect")
      proc onclick(ev: Event, v: VNode) = connect_now(true)
  buildHtml(span(class = "pedalconn " & pedal_state)):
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
    return buildHtml(label(class = "field")):
      input(`type` = "checkbox", checked = v.get_bool(false)):
        proc onchange(ev: Event, n: VNode) =
          let x = ev.checked_of
          pedal_settings[key] = %x
          pedal.write_setting(cstring(key), ord(x))
      text r.label
  buildHtml(label(class = "field")):
    text r.label
    num_in(v.get_int(r.lo), r.label, proc (x: int) =
      if pedal_settings == nil: return
      pedal_settings[key] = %x
      pedal.write_setting(cstring(key), x)
      redraw(), r.lo, r.hi)

proc sim_strip(): VNode =
  result = buildHtml(tdiv(class = if sim_closed: "sim closed" else: "sim")):
    tdiv:
      if pedal != nil:
        tdiv(class = "pedalscreen"): text "The pedal's own screen shows this."
      else:
        canvas(id = "screen", width = "240", height = "240")
      tdiv(class = "enc"):
        button(title = "Turn left", `data-turn` = "-1"): text "↺"
        button(title = "Push", `data-push` = "1"): text "●"
        button(title = "Turn right", `data-turn` = "1"): text "↻"
      tdiv(class = "simnote"):
        if up.error != "": text "Can't run this yet"
        else:
          text(if playing: "The pedal · " else: "Keeps its state as you edit · ")
          a(class = "go", title = "A fresh pedal with this rig, on its first page"):
            text "Restart"
            proc onclick(ev: Event, n: VNode) = restart_sim()
    tdiv(class = "log"):
      h6: text "MIDI out"
      if midi_log.len == 0: tdiv: text "Nothing sent yet"
      for k in countdown(midi_log.len - 1, max(0, midi_log.len - 60)):
        tdiv: text midi_log[k]
    button(class = "simclose", title = "Hide the pedal's screen"):
      text "▾ Hide"
      proc onclick(ev: Event, n: VNode) = set_sim_closed(true)

proc sim_bar(): VNode =
  buildHtml(tdiv(class = "simbar")):
    h6: text "Pedal screen"
    span(class = "mono"): text(if midi_log.len > 0: midi_log[^1] else: "")
    button(class = "simclose", title = "Show the pedal's screen"):
      text "▸ Show"
      proc onclick(ev: Event, n: VNode) = set_sim_closed(false)

# The details of each kind of thing.

proc gear_options(w: Want): seq[(string, string)] =
  for id in doc.gear_ids:
    if doc.gear(id).can(w): result.add (id, doc.gear(id).name_of(id))

proc option_pairs(g: JsonNode): seq[(string, string)] =
  for o in g.options: result.add (o{"id"}.get_str, o.name_of("?"))

proc action_pairs(g: JsonNode, prefix = ""): seq[(string, string)] =
  for x in g.actions: result.add (x{"id"}.get_str, prefix & x.name_of("?"))

proc knob_pairs(g: JsonNode): seq[(string, string)] =
  for k in g.knobs: result.add (k{"id"}.get_str, k.name_of("?"))

proc target_button(key, prompt: string, w: Want, t, id: string, memories: bool,
                   done: proc (t, id: string)): VNode =
  ## Click, then pick gear (a memory, a group) on the left.
  let target = case t
    of "memory": doc.memory(id)
    of "group": doc.group(id)
    else: doc.gear(id)
  let empty_words = if w == w_group: "Pick a group…" elif memories: "Pick gear or a memory…" else: "Pick gear…"
  buildHtml(button(class = "pickbtn" & (if target == nil: " empty" else: "") &
                           (if t == "memory" and target != nil: " mem" else: "") &
                           (if picking != nil and picking.key == key: " active" else: ""),
                   title = "Click, then pick on the left")):
    text(if target != nil: target.name_of(id) else: empty_words)
    proc onclick(ev: Event, v: VNode) =
      let words = case w
        of w_onoff: (if memories: "gear that turns on and off, or a yes/no memory" else: "gear that turns on and off")
        of w_options: (if memories: "gear with options, or a memory with a list" else: "gear with options")
        of w_action: "gear with actions"
        of w_knob: (if memories: "gear with a knob, or a number memory" else: "gear with a knob")
        else: "a group"
      start_pick(key, prompt & ": pick " & words & ".", w, (if id == "": @[] else: @[(t, id)]), false,
                 done, memories)

type SourceEdit = proc (f: proc (d, v: JsonNode): JsonNode)
  ## Changes a value: `f` gets it and gives the new one.

proc value_pairs(m: JsonNode): seq[(string, string)] =
  for v in m.mem_values: result.add (v, m.value_name(v))

proc number_memories(): seq[(string, string)] =
  for m in doc.memories:
    if m.mem_kind == "int": result.add (m{"id"}.get_str, m.name_of("?"))

proc source_editor(key, prompt: string, v: JsonNode, self_read: JsonNode, heard: bool, lo, hi: int,
                   upd: SourceEdit): VNode =
  ## Where a value comes from: a number, stepping, a knob, a memory, what
  ## came in; all but a number optionally scaled (0–127 over lo–hi).
  let k = v.source_kind
  if k in ["gear_on", "option", "page"]:               # (written by "Undo these when let go")
    return buildHtml(span(class = "hint")): text doc.source_text(v)
  let b = v.source_base
  let (sc, slo, shi) = v.scaled_of
  var kinds: seq[(string, string)]
  if k == "": kinds.add ("", "Something else")
  for (x, t) in SourceKinds:
    if x == k or x in ["number", "knob", "memory", "brightness", "battery"] or (x == "step" and self_read != nil) or
       (x in ["note", "velocity", "channel"] and heard): kinds.add (x, t)
  proc rebase(f: proc (b: JsonNode): JsonNode) =
    upd(proc (d, v: JsonNode): JsonNode =
      let (sc, lo, hi) = v.scaled_of
      with_scale(f(v.source_base), sc, lo, hi))
  buildHtml(span(class = "source")):
    if kinds.len > 1 or k != "number":
      choice(k, kinds, prompt & ": from", proc (x: string) =
        picking = nil
        upd(proc (d, v: JsonNode): JsonNode =
          let base = new_source(x, self_read, d)
          if x == "number": %clamp(64, lo, hi)
          elif x == "step": base
          else: with_scale(base, sc, (if sc: slo else: lo), (if sc: shi else: hi))))
    case k
    of "number":
      num_in(clamp(b.get_int, lo, hi), prompt, proc (n: int) = upd(proc (d, v: JsonNode): JsonNode = %n), lo, hi)
    of "step":
      num_in(b["add"][1].get_int, prompt & ": by", proc (n: int) =
        rebase(proc (b: JsonNode): JsonNode =
          b["add"].elems[1] = %n
          b), -(hi - lo), hi - lo)
    of "knob":
      let gid = b["knob"].get_str
      target_button(key & ":src", prompt, w_knob, "gear", gid, false, proc (t, id: string) =
        rebase(proc (b: JsonNode): JsonNode =
          let g = doc.gear(id)
          %*{"knob": id, "id": (if g.knobs.len > 0: g.knobs[0]{"id"}.get_str else: "")}))
      let g = doc.gear(gid)
      if g != nil:
        choice(b["id"].get_str, knob_pairs(g), prompt & ": which knob", proc (x: string) =
          rebase(proc (b: JsonNode): JsonNode =
            b["id"] = %x
            b))
    of "memory":
      choice(b["get"].get_str, @[("", "Pick a number memory…")] & number_memories(), prompt & ": which memory",
        proc (x: string) =
          rebase(proc (b: JsonNode): JsonNode = %*{"get": x}))
    else: discard
    if k notin ["number", "step", ""]:
      label(class = "scaled"):
        input(`type` = "checkbox", checked = sc):
          proc onchange(ev: Event, n: VNode) =
            let on = ev.checked_of
            upd(proc (d, v: JsonNode): JsonNode = with_scale(v.source_base, on, lo, hi))
        text "scaled to"
      if sc:
        num_in(slo, prompt & ": scaled from", proc (n: int) =
          upd(proc (d, v: JsonNode): JsonNode = with_scale(v.source_base, true, n, shi)), -127, 127)
        text "–"
        num_in(shi, prompt & ": scaled to", proc (n: int) =
          upd(proc (d, v: JsonNode): JsonNode = with_scale(v.source_base, true, slo, n)), -127, 127)

proc step_kinds(kind: string, held: bool, depth: int): seq[(string, string)] =
  for (v, t) in StepKinds:
    if v == kind or ((v != "page" or doc.paged) and (not held or v in MomentaryKinds) and
                     (v notin ["if", "match"] or depth < MaxDepth)): result.add (v, t)

proc page_choices(): seq[(string, string)] =
  result = @[("next", "Next page"), ("prev", "Previous page")]
  for pg in doc.pages: result.add (pg{"id"}.get_str, pg.name_of("?"))

proc switchable_gear(except_id: string): seq[(string, string)] =
  result = @[("", "—")]
  for oid in doc.gear_ids:
    if oid != except_id and doc.gear(oid).has_onoff: result.add (oid, doc.gear(oid).name_of(oid))

proc steps_changed(d, c: JsonNode, fresh = false, was = true, was_momentary = false) =
  ## After a step changed: a momentary switch's release, and the light, follow
  ## (`was`: the light followed the first step before). A switch with no light
  ## keeps none, unless it just got its first step; a light of its own stays;
  ## one starting with a condition has nothing to follow, so its light stays too.
  c.sync_release(was_momentary)
  if c{"on"}{"press"}{0}.conditional: return
  if (c{"light"} != nil and was) or (fresh and c{"light"} == nil): d.auto_light(c)

proc steps_any(c: JsonNode): bool =
  ## It does something when pressed.
  c{"on"}{"press"}.get_elems.len > 0

type StepList = object
  ## Steps being edited: a control's (its slot, and its list: "press",
  ## "release", "doubletap", "held:<n>"), or one of the rig's own (`root`:
  ## "start", "touched", "timer:<id>", "hears:<n>"); `path` goes into a
  ## step's branch (an If's "then", a Depending step's option), step by step.
  s: Slot
  evn: string
  root: string
  path: seq[(int, string)]

proc ctl_steps(s: Slot, evn = "press"): StepList = StepList(s: s, evn: evn)

proc child(at: StepList, k: int, key: string): StepList =
  result = at
  result.path.add (k, key)

proc path_key(at: StepList): string =
  for (k, key) in at.path: result &= "/" & $k & "." & key

proc nested(xs: JsonNode, path: seq[(int, string)]): JsonNode =
  ## The list at a path (made if missing).
  result = xs
  for (k, key) in path: result = result[k].branch(key)

proc read_nested(xs: JsonNode, path: seq[(int, string)]): JsonNode =
  ## The list at a path, or nil.
  result = xs
  for (k, key) in path:
    if result == nil or result.kind != JArray or k >= result.len: return nil
    let a = result[k]
    result = if key.starts_with("case:"): a{"cases"}{key[5 .. ^1]} else: a{key}

proc doc_steps_of(root: string): StepList = StepList(root: root, evn: root)

proc edit_steps(at: StepList, f: proc (d, xs: JsonNode)) =
  if at.root != "":
    edit(proc (d: JsonNode) =
      let xs = d.doc_steps(at.root)
      f(d, nested(xs, at.path))
      tidy_steps(xs)
      if xs.len == 0 and at.root in ["start", "touched", "power_changed"]: d.drop at.root)
  else:
    edit_ctl(at.s, proc (d, c: JsonNode) =
      let had = c.steps(at.evn).len
      let was = d.follows(c)
      let was_momentary = c.momentary
      f(d, nested(c.steps(at.evn), at.path))
      tidy_steps(c.steps(at.evn))
      if at.evn == "press": d.steps_changed(c, fresh = had == 0, was = was, was_momentary = was_momentary)
      elif at.evn == "release" and c.steps("release").len == 0: c["on"].drop "release")

# --- drag to reorder: gear, groups, pages, and steps (by their grip) ------------------------------
# Window-level pointer events (karax has none); drag.js draws it. A drag starts
# after a few px of movement (on touch, after holding still a moment), so a
# click still selects.

proc drag_item_of(ev: Event): Element {.importjs: """((e) => {
  const t = e.target; if (!t || !t.closest) return null;
  const g = t.closest('.grip'); if (g) return g.closest('[data-drag="step"]');
  return t.closest('[data-drag]:not([data-drag="step"])'); })(#)""".}
proc client_x(ev: Event): float {.importjs: "#.clientX".}
proc client_y(ev: Event): float {.importjs: "#.clientY".}
proc button_of(ev: Event): int {.importjs: "#.button".}
proc pointer_type(ev: Event): cstring {.importjs: "#.pointerType".}
proc swallow(ev: Event) {.importjs: "((e) => { e.stopPropagation(); e.preventDefault(); })(#)".}
proc listen_capture(kind: cstring, cb: proc (ev: Event)) {.importjs: "window.addEventListener(#, #, {capture: true, passive: false})".}
proc drag_begin(el: Element, x, y: float): int {.importjs: "window.icapDrag.begin(#, #, #)".}
proc drag_move(x, y: float): int {.importjs: "window.icapDrag.move(#, #)".}
proc drag_finish(): int {.importjs: "window.icapDrag.end()".}

const DragPx = 5.0          ## movement before a press becomes a drag
const DragTouchMs = 350     ## on touch, held still this long first (else it scrolls)

var
  drag_lists: seq[StepList]   ## this render's step lists, by their rows' data-list
  drag: tuple[armed, on, touch, ready: bool, el: Element, kind, id: string, at: StepList,
              k: int, x0, y0: float, timer: int]
  drag_swallow = false        ## the click that ends a drag isn't a click

proc drag_reset() =
  if drag.timer >= 0: clear_timeout(drag.timer)
  drag.armed = false
  drag.on = false
  drag.timer = -1

proc drag_down(ev: Event) =
  if playing or picking != nil or group_edit != "" or ev.button_of != 0: return
  let el = ev.drag_item_of
  if el == nil: return
  drag_reset()
  let kind = $el.data_of("drag")
  drag.armed = true
  drag.el = el
  drag.kind = kind
  drag.id = $el.data_of("id")
  drag.k = if kind == "step": parse_int($el.data_of("k")) else: -1
  if kind == "step":
    let n = parse_int($el.data_of("list"))
    if n notin 0 ..< drag_lists.len:
      drag.armed = false
      return
    drag.at = drag_lists[n]
  drag.x0 = ev.client_x
  drag.y0 = ev.client_y
  drag.touch = $ev.pointer_type == "touch" and kind != "step"   # a step's grip doesn't scroll
  drag.ready = not drag.touch
  if drag.touch:
    drag.timer = set_timeout(proc () =
      drag.timer = -1
      if drag.armed: drag.ready = true, DragTouchMs)

proc drag_moved(ev: Event) =
  if not drag.armed: return
  let x = ev.client_x
  let y = ev.client_y
  if not drag.on:
    if abs(x - drag.x0) + abs(y - drag.y0) < DragPx: return
    if not drag.ready:                 # touch that moved before it was held: a scroll
      drag_reset()
      return
    drag.on = true
    open_menu = ""
    discard drag_begin(drag.el, x, y)
  ev.prevent_default()
  discard drag_move(x, y)

proc drag_drop() =
  ## Where it landed, as one undo step (none if it's where it was).
  let to = drag_finish()
  if to < 0: return
  let id = drag.id
  case drag.kind
  of "gear":
    if to != doc.gear_ids.find(id): edit(proc (d: JsonNode) = d.move_gear(id, to))
  of "group":
    if to != doc.group_ids.find(id): edit(proc (d: JsonNode) = d.move_group(id, to))
  of "page":
    if to != doc.page_index(id): edit(proc (d: JsonNode) = d.move_page_to(id, to))
  of "step":
    let k = drag.k
    if to != k: edit_steps(drag.at, proc (d, xs: JsonNode) = xs.move_item(k, to))
  else: discard

proc drag_up(ev: Event) =
  if not drag.armed: return
  let was_on = drag.on
  drag_reset()
  if was_on:
    drag_swallow = true
    discard set_timeout(proc () = drag_swallow = false, 0)
    drag_drop()
    redraw()

proc drag_cancel() =
  if drag.on: discard drag_finish()
  drag_reset()

proc move_step(at: StepList, k, to: int) =
  edit_steps(at, proc (d, xs: JsonNode) = xs.move_item(k, to))

proc order_buttons(i, n: int, move: proc (to: int)): VNode =
  ## "Earlier" and "Later", for keyboard and touch: what dragging does.
  buildHtml(tdiv(class = "order")):
    button(class = "btn small", disabled = i <= 0):
      text "‹ Earlier"
      proc onclick(ev: Event, v: VNode) = move(i - 1)
    button(class = "btn small", disabled = i >= n - 1):
      text "Later ›"
      proc onclick(ev: Event, v: VNode) = move(i + 1)

proc cycle_chip(at: StepList, k, n: int, gid: string): VNode =
  buildHtml(span(class = "tchip")):
    go_link("group", gid)
    button(class = "x", title = "Take out"):
      text "×"
      proc onclick(ev: Event, v: VNode) =
        edit_steps(at, proc (d, xs: JsonNode) = xs[k]["groups"].elems.delete n)

proc page_pairs(): seq[(string, string)] =
  for pg in doc.pages: result.add (pg{"id"}.get_str, pg.name_of("?"))

proc light_modes(c: JsonNode, now: string): seq[(string, string)] =
  ## What a switch's light can follow.
  if doc.derived_light(c, light_colours(c)) != nil: result.add ("first", "Following its first step")
  result.add ("down", "While pressed")
  result.add ("cond", "While…")
  var options = now == "by"
  for _, g in doc{"gear"}.get_fields:
    if g.options.len > 0: options = true
  if options: result.add ("by", "Depending on…")
  result.add ("always", "Always")

type CondEdit = proc (f: proc (d, x: JsonNode): JsonNode)
  ## Changes a condition: `f` gets it and gives the new one.

proc cond_editor(key: string, x: JsonNode, prompt: string, upd: CondEdit, switch_own = false): VNode =
  ## What a condition checks: a kind, then its gear or memory (and option,
  ## knob, number), group, page, or how long it's been held.
  let k = x.cond_kind
  var kinds: seq[(string, string)]
  if k == "": kinds.add ("", "Something else")
  for (v, t) in CondKinds:
    if v == k or ((v != "page" or doc.paged) and (v != "held" or switch_own)): kinds.add (v, t)
  buildHtml(span(class = "cond")):
    choice(k, kinds, prompt & ": what it checks", proc (v: string) =
      picking = nil
      if v != "": upd(proc (d, x: JsonNode): JsonNode = new_cond(v, x)))
    case k
    of "":
      span(class = "hint"): text "A condition the editor doesn't show yet"
    of "power", "battery": discard
    of "pedal_at_least":
      choice(x["ge"][0]["pedal"].get_str, @PedalReads, prompt & ": which", proc (v: string) =
        upd(proc (d, x: JsonNode): JsonNode =
          x["ge"].elems[0] = %*{"pedal": v}
          x))
      text "is at least"
      num_in(x["ge"][1].get_int, prompt & ": at least", proc (n: int) =
        upd(proc (d, x: JsonNode): JsonNode =
          x["ge"].elems[1] = %n
          x), 0, 100)
      text "%"
    of "page":
      choice(x.cond_target, @[("", "Pick a page…")] & page_pairs(), prompt & ": which page", proc (v: string) =
        upd(proc (d, x: JsonNode): JsonNode = d.set_cond_target(x, v)))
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
      target_button(key & ":cond", prompt, w_group, "group", tid, false, proc (tt, id: string) =
        upd(proc (d, x: JsonNode): JsonNode = d.set_cond_target(x, id)))
    else:
      let (t, tid) = x.cond_subject
      let w = case k
        of "option": w_options
        of "at_least": w_knob
        else: w_onoff
      target_button(key & ":cond", prompt, w, (if t == "": "gear" else: t), tid, true, proc (tt, id: string) =
        upd(proc (d, x: JsonNode): JsonNode = d.set_cond_target(x, id, tt)))
      if t == "memory" and doc.memory(tid) != nil:
        let m = doc.memory(tid)
        if k == "option":
          choice(x["eq"][1].get_str, @[("", "Pick a value…")] & value_pairs(m), prompt & ": which value", proc (v: string) =
            upd(proc (d, x: JsonNode): JsonNode =
              x["eq"].elems[1] = %v
              x))
      elif doc.gear(tid) != nil:
        let g = doc.gear(tid)
        if k == "option":
          choice(x["eq"][1].get_str, @[("", "Pick an option…")] & option_pairs(g), prompt & ": which option",
            proc (v: string) =
              upd(proc (d, x: JsonNode): JsonNode =
                x["eq"].elems[1] = %v
                x))
        if k == "at_least":
          choice(x["ge"][0]{"id"}.get_str, knob_pairs(g), prompt & ": which knob", proc (v: string) =
            upd(proc (d, x: JsonNode): JsonNode =
              x["ge"][0]["id"] = %v
              x))
      if k == "at_least":
        text "is at least"
        num_in(x["ge"][1].get_int, prompt & ": at least", proc (n: int) =
          upd(proc (d, x: JsonNode): JsonNode =
            x["ge"].elems[1] = %n
            x), -127, 127)

proc steps_editor(at: StepList, owner: string): VNode

proc branch_block(at: StepList, k: int, a: JsonNode, key, owner: string): VNode =
  buildHtml(tdiv(class = "branch")):
    tdiv(class = "bname"): text doc.branch_name(a, key)
    steps_editor(at.child(k, key), owner)

proc step_grip(at: StepList, k, n: int, key: string): VNode =
  ## Drag it to move the step; click for Move up / Move down; ↑ ↓ when focused.
  let menu = "step:" & key
  buildHtml(span(class = "menuwrap")):
    button(class = "grip", title = "Drag to move (or click; ↑ ↓)", `aria-label` = "Move step " & $(k + 1),
           disabled = n < 2):
      text "⠿"
      proc onclick(ev: Event, v: VNode) =
        if drag_swallow: return
        open_menu = (if open_menu == menu: "" else: menu)
      proc onkeydown(ev: Event, v: VNode) =
        let kk = $ev.key_of
        if kk == "ArrowUp" and k > 0:
          ev.prevent_default()
          move_step(at, k, k - 1)
        elif kk == "ArrowDown" and k < n - 1:
          ev.prevent_default()
          move_step(at, k, k + 1)
    if open_menu == menu:
      tdiv(class = "menu narrow"):
        button(class = "item", disabled = k == 0):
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
  ## Palette colour n, shown at `level`; dimmed, ringed in the colour at full
  ## brightness, so you can tell which it is.
  result = buildHtml(button(class = if n == cur: "swatch on" else: "swatch", title = title & $n)):
    proc onclick(ev: Event, v: VNode) = pick(n)
  discard result.styled("background:" & doc.shade_hex(n, level) &
                        (if level < FullLevel: ";--full:" & doc.shade_hex(n, FullLevel) else: ""))

proc swatches(cur, level: int, title: string, pick: proc (n: int)): VNode =
  buildHtml(tdiv(class = "swatches")):
    for n in 1 .. doc.colours: swatch(n, cur, level, title, pick)

proc timer_choice(cur, prompt: string, pick: proc (id: string)): VNode =
  var xs = @[("", "Pick a timer…")]
  for t in doc.timers: xs.add (t{"id"}.get_str, t.name_of("?") & " (" & secs_text(t{"ms"}.get_int(1000)) & ")")
  xs.add ("+", "+ New timer")
  choice(cur, xs, prompt & ": which timer", proc (v: string) =
    if v == "+":
      var id = ""
      edit(proc (d: JsonNode) = id = d.add_timer())
      pick(id)
      say("Made a timer: its steps and time are in Pedal settings.")
    else: pick(v))

proc light_step(key, prompt: string, a: JsonNode, heard: bool, upd: proc (f: proc (d, x: JsonNode))): VNode =
  ## Set a light: which switch, its colour (a palette colour, off, or one
  ## from a value), how bright.
  let c = a{"colour"}
  let ckind = if c.kind == JInt: "colour" elif c.kind == JString: "off" else: "from"
  let level = a{"level"}
  let lv = if level == nil: FullLevel elif level.kind == JInt: level.get_int else: FullLevel
  buildHtml(span(class = "lightstep")):
    text "switch"
    source_editor(key & ":sw", prompt & ": switch", a{"switch"}, nil, heard, 1, Switches,
      proc (f: proc (d, v: JsonNode): JsonNode) = upd(proc (d, x: JsonNode) = x["switch"] = f(d, x{"switch"})))
    choice(ckind, @[("colour", "a colour"), ("off", "off"), ("from", "a colour by number")], prompt & ": colour",
      proc (v: string) =
        upd(proc (d, x: JsonNode) =
          case v
          of "off": x["colour"] = %"off"
          of "from": x["colour"] = %*{"palette": 1}
          else: x["colour"] = %DefaultLit))
    if ckind == "from":
      source_editor(key & ":col", prompt & ": colour number", c["palette"], nil, heard, 1, doc.colours,
        proc (f: proc (d, v: JsonNode): JsonNode) =
          upd(proc (d, x: JsonNode) = x["colour"]["palette"] = f(d, x["colour"]["palette"])))
    if ckind != "off":
      text "brightness"
      source_editor(key & ":lv", prompt & ": brightness", (if level == nil: %FullLevel else: level), nil, heard,
        0, 100, proc (f: proc (d, v: JsonNode): JsonNode) =
          upd(proc (d, x: JsonNode) =
            let n = f(d, (if x{"level"} == nil: %FullLevel else: x["level"]))
            if n.kind == JInt and n.get_int == FullLevel: x.drop "level" else: x["level"] = n))
      if level == nil or level.kind == JInt: text "%"
    if ckind == "colour":
      tdiv(class = "swatches-row"):
        swatches(c.get_int, lv, "Colour ", proc (n: int) = upd(proc (d, x: JsonNode) = x["colour"] = %n))

proc step_row(at: StepList, k, n, list: int, a: JsonNode, owner: string, held: bool): VNode =
  let kind = a.step_kind
  let key = owner & ":" & at.evn & at.path_key & ":" & $k
  let prompt = (if at.path.len > 0: "That step" else: "Step " & $(k + 1))
  let heard = at.root.starts_with("hears:")
  let switch_own = at.root == "" and at.s.kind == "switch"
  proc upd(f: proc (d, x: JsonNode)) =
    edit_steps(at, proc (d, xs: JsonNode) = f(d, xs[k]))
  let (st, sid) = a.subject
  result = buildHtml(tdiv(class = "step", `data-drag` = "step", `data-list` = $list, `data-k` = $k)):
    step_grip(at, k, n, key)
    if kind == "":
      span(class = "hint"): text "A step the editor doesn't show yet (" & a{"op"}.get_str("?") & ")"
    else:
      if held and kind notin MomentaryKinds:
        span(class = "warn-chip", title = "A momentary switch can't undo this when it's let go, so it's left out"): text "!"
      choice(kind, step_kinds(kind, held, at.path.len), "Step " & $(k + 1), proc (v: string) =
        picking = nil
        edit_steps(at, proc (d, xs: JsonNode) =
          xs.elems[k] = new_step(v, xs[k])))
      case kind
      of "if":
        cond_editor(key, a{"cond"}, prompt, proc (f: proc (d, x: JsonNode): JsonNode) =
          upd(proc (d, x: JsonNode) = x["cond"] = f(d, x{"cond"})), switch_own)
      of "match":
        let (mt, mid) = a.match_subject
        if mt == "page":
          span(class = "pickbtn"): text "the page"
        else:
          target_button(key, prompt, w_options, mt, mid, true, proc (tt, id: string) =
            upd(proc (d, x: JsonNode) = d.set_step_target(x, id, tt)))
        if doc.paged and mt != "page":
          button_to("the page", proc () = upd(proc (d, x: JsonNode) = d.set_step_target(x, "", "page")),
                    "btn small", "Depending on the page the pedal is on")
      of "page":
        if a{"to"}.kind == JObject:
          span(class = "hint"): text "the page " & doc.memory(a["to"]{"get"}.get_str).name_of("?") & " holds"
        else:
          choice(a{"to"}.get_str("next"), page_choices(), "Which page", proc (v: string) =
            upd(proc (d, x: JsonNode) = x["to"] = %v))
      of "cycle":
        for n, g in a{"groups"}.get_elems: cycle_chip(at, k, n, g.get_str)
        button(class = "pickbtn empty" & (if picking != nil and picking.key == key: " active" else: "")):
          text "+ group"
          proc onclick(ev: Event, v: VNode) =
            start_pick(key, "Pick a group to cycle through.", w_group, a.step_targets, true,
              proc (t, id: string) = upd(proc (d, x: JsonNode) = d.set_step_target(x, id)))
      of "apply":
        target_button(key, prompt, w_group, "group", a{"group"}.get_str, false, proc (tt, id: string) =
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
          source_editor(key & ":sw", prompt & ": switch", a["switch"], nil, heard, 1, Switches,
            proc (f: proc (d, v: JsonNode): JsonNode) = upd(proc (d, x: JsonNode) = x["switch"] = f(d, x{"switch"})))
      of "start", "stop":
        timer_choice(a{"timer"}.get_str, prompt, proc (id: string) =
          upd(proc (d, x: JsonNode) = x["timer"] = %id))
      of "brightness":
        # the pedal's, for now: its own setting changing ends it
        text "to"
        source_editor(key & ":v", prompt & ": brightness", a{"value"}, %*{"pedal": "brightness"}, heard, 0, 100,
          proc (f: proc (d, v: JsonNode): JsonNode) = upd(proc (d, x: JsonNode) = x["value"] = f(d, x{"value"})))
        if a{"value"}.kind == JInt: text "%"
      else:
        let w = want(kind)
        let mems = w in {w_onoff, w_options, w_knob}
        target_button(key, prompt, w, (if st == "": "gear" else: st), sid, mems, proc (tt, id: string) =
          upd(proc (d, x: JsonNode) = d.set_step_target(x, id, tt)))
        if st == "memory" and doc.memory(sid) != nil:
          let m = doc.memory(sid)
          case kind
          of "pick":
            choice(a{"value"}.get_str, @[("", "Pick a value…")] & value_pairs(m), "Value", proc (v: string) =
              upd(proc (d, x: JsonNode) = x["value"] = %v))
          of "set":
            text "to"
            source_editor(key & ":v", prompt, a{"value"}, %*{"get": sid}, heard, m.mem_lo, m.mem_hi,
              proc (f: proc (d, v: JsonNode): JsonNode) = upd(proc (d, x: JsonNode) = x["value"] = f(d, x{"value"})))
          else: discard
        elif st == "gear" and doc.gear(sid) != nil:
          let g = doc.gear(sid)
          case kind
          of "pick":
            if a{"option"}.kind == JObject:
              span(class = "hint"): text "the option " & doc.memory(a["option"]{"get"}.get_str).name_of("?") & " holds"
            else:
              choice(a{"option"}.get_str, option_pairs(g), "Option", proc (v: string) =
                upd(proc (d, x: JsonNode) = x["option"] = %v))
          of "trigger":
            choice(a{"action"}.get_str, action_pairs(g), "Action", proc (v: string) =
              upd(proc (d, x: JsonNode) = x["action"] = %v))
          of "set":
            choice(a{"knob"}.get_str, knob_pairs(g), "Knob", proc (v: string) =
              upd(proc (d, x: JsonNode) = x["knob"] = %v))
            text "to"
            source_editor(key & ":v", prompt, a{"value"}, %*{"knob": sid, "id": a{"knob"}.get_str}, heard, 0, 127,
              proc (f: proc (d, v: JsonNode): JsonNode) = upd(proc (d, x: JsonNode) = x["value"] = f(d, x{"value"})))
          else: discard
    button(class = "x", title = "Remove this step"):
      text "✕"
      proc onclick(ev: Event, v: VNode) =
        picking = nil
        edit_steps(at, proc (d, xs: JsonNode) = xs.elems.delete k)
    if kind == "if":
      tdiv(class = "branches"):
        branch_block(at, k, a, "then", owner)
        branch_block(at, k, a, "else", owner)
    elif kind == "match":
      let keys = doc.match_keys(a)
      tdiv(class = "branches"):
        if keys.len == 0: hint("Pick gear with options or a memory with a list: each gets its own steps.")
        for (x, _) in keys: branch_block(at, k, a, "case:" & x, owner)
        if a{"else"} != nil: branch_block(at, k, a, "else", owner)

proc steps_editor(at: StepList, owner: string): VNode =
  let c = if at.root != "": nil else: doc.control(at.s, cur_page())
  let root = if at.root != "": doc.read_doc_steps(at.root) else: c.read_steps(at.evn)
  let xs = read_nested(root, at.path).get_elems
  let held = c != nil and c.momentary and at.path.len == 0 and at.evn == "press"
  drag_lists.add at
  let list = drag_lists.len - 1
  buildHtml(tdiv):
    tdiv(class = "steps"):
      if xs.len == 0: hint(if at.path.len > 0: "Nothing." else: "Does nothing yet.")
      for k, a in xs: step_row(at, k, xs.len, list, a, owner, held)
    tdiv:
      button_to("+ Add a step", proc () =
        edit_steps(at, proc (d, xs: JsonNode) =
          xs.add new_step("toggle")), if at.path.len > 0: "btn small" else: "btn")

proc percent_in(value: int, aria: string, commit_to: proc (v: int), lo = 1): VNode =
  buildHtml(span(class = "pct")):
    num_in(value, aria, commit_to, lo, 100)
    text "%"

const UnlitChoices = ["rig", "off", "level", "other"]

proc look_editor(k: Look, what: string, commit: proc (k: Look), unlit = true): VNode =
  ## A light's colour, how bright it is lit, and (with `unlit`) unlit: dim
  ## (at the rig's brightness, or its own), off, or another colour.
  let rig = doc.rig_unlit
  let (uc, ul) = doc.unlit_shade(k)
  buildHtml(tdiv(class = "light")):
    span: text "Colour"
    swatches(k.colour, FullLevel, "Colour ", proc (n: int) =
      var x = k
      x.colour = n
      commit(x))
    span: text "Brightness"
    tdiv(class = "lit-when"):
      percent_in(k.level, what & " lit brightness", proc (v: int) =
        var x = k
        x.level = v
        commit(x))
    if unlit:
      span: text "Unlit"
      tdiv(class = "lit-when"):
        let sw = buildHtml(italic(class = "pswatch", title = "Unlit"))
        discard sw.styled("background:" & doc.shade_hex(uc, ul) &
                          (if ul < FullLevel and ul > 0: ";--full:" & doc.shade_hex(uc, FullLevel) else: ""))
        sw
        choice(UnlitChoices[ord(k.unlit)],
               @[("rig", "Dim (" & $rig & "%, the rig's)"), ("off", "Off"), ("level", "Dim to…"),
                 ("other", "Another colour")], what & " unlit", proc (v: string) =
          var x = k
          x.unlit = Unlit(UnlitChoices.find(v))
          if x.unlit == UL_LEVEL: x.unlit_level = (if k.unlit_level >= 0: k.unlit_level else: rig)
          if x.unlit == UL_OTHER and x.unlit_colour <= 0:
            x.unlit_colour = if k.colour == 1: min(2, doc.colours) else: 1
          commit(x))
        if k.unlit in {UL_LEVEL, UL_OTHER}:
          percent_in(ul, what & " unlit brightness", proc (v: int) =
            var x = k
            x.unlit_level = v
            commit(x), lo = 0)
      if k.unlit == UL_OTHER:
        span()
        swatches(k.unlit_colour, ul, "Unlit colour ", proc (n: int) =
          var x = k
          x.unlit_colour = n
          commit(x))

# --- a light depending on an option -----------------------------------------------------

proc by_row(s: Slot, i: int, o: JsonNode, e: JsonNode): VNode =
  ## One option's light: dark, a colour, or lit while a condition holds.
  let oid = o{"id"}.get_str
  let name = o.name_of(oid)
  let kind = if e == nil or (e.kind == JString and e.get_str == "off"): "dark"
             elif e.kind == JObject and e{"when"} != nil: "cond"
             else: "colour"
  buildHtml(tdiv(class = "branch")):
    tdiv(class = "bname"): text name
    tdiv(class = "lit-when"):
      choice(kind, @[("dark", "Dark"), ("colour", "A colour"), ("cond", "While…")], "Its light on " & name,
        proc (v: string) =
          picking = nil
          edit_ctl(s, proc (d, c: JsonNode) = d.set_by_entry(c, oid, v)))
      if kind == "cond":
        cond_editor("light:sw" & $i & ":" & oid, e{"when"}, "Its light on " & name,
          proc (f: proc (d, x: JsonNode): JsonNode) =
            edit_ctl(s, proc (d, c: JsonNode) =
              let x = c["light"]["colours"][oid]
              x["when"] = f(d, x{"when"})))
    if kind != "dark":
      look_editor(look_of(e), "Its light on " & name, proc (k: Look) =
        edit_ctl(s, proc (d, c: JsonNode) = d.set_by_look(c, oid, k)), unlit = kind == "cond")

proc by_light_editor(s: Slot, i: int, c: JsonNode): VNode =
  ## Which gear the light depends on, and each of its options' light.
  let l = c["light"]
  let gid = l["by"]{"option"}.get_str
  let g = doc.gear(gid)
  let key = "light-by:sw" & $i
  buildHtml(tdiv(class = "bylight")):
    tdiv(class = "lit-when"):
      text "On"
      button(class = "pickbtn" & (if g == nil: " empty" else: "") &
                     (if picking != nil and picking.key == key: " active" else: ""),
             title = "Click, then pick on the left"):
        text(if g != nil: g.name_of(gid) & "’s option" else: "Pick gear…")
        proc onclick(ev: Event, v: VNode) =
          start_pick(key, "Its light: pick gear with options.", w_options,
                     (if gid == "": @[] else: @[("gear", gid)]), false,
            proc (tt, id: string) = edit_ctl(s, proc (d, c: JsonNode) = d.set_light_by(c, id)))
    for o in g.options: by_row(s, i, o, l{"colours"}{o{"id"}.get_str})

proc edit_knob_box(s: Slot, gid, kid, words: string, on, full: bool): VNode =
  buildHtml(label(class = "field")):
    input(`type` = "checkbox", checked = on, disabled = not on and full):
      proc onchange(ev: Event, v: VNode) =
        let want_it = ev.checked_of
        edit_ctl(s, proc (d, c: JsonNode) =
          var xs = new_j_array()
          for e in d.edit_knobs(c):
            if not (e{"gear"}.get_str == gid and e{"knob"}.get_str == kid): xs.add e
          if want_it: xs.add %*{"gear": gid, "knob": kid}
          c["edit_knobs"] = xs)
    text words

proc knob_layout_view(s: Slot, c: JsonNode): VNode =
  ## The pedal's switches while this one edits its knobs: the arrows, a
  ## switch per knob (with the name it shows), and itself.
  let names = doc.edit_knob_names(c)
  let lay = knob_layout_for(s.index, names.len)
  let held = s.index - 1
  buildHtml(tdiv):
    tdiv(class = "kl"):
      for row in board_rows():
        tdiv(class = "klrow"):
          for sw in row:
            let (r, k) = lay.role(held, sw)
            case r
            of KR_HELD:
              span(class = "klsw held", title = "Footswitch " & $(sw + 1) & ": tap to finish"):
                text(if label_text(c) != "": label_text(c) else: $(sw + 1))
            of KR_DOWN:
              span(class = "klsw arrow", title = "Footswitch " & $(sw + 1) & ": turns it down"):
                verbatim(TurnDownIcon)
            of KR_UP:
              span(class = "klsw arrow", title = "Footswitch " & $(sw + 1) & ": turns it up"):
                verbatim(TurnUpIcon)
            of KR_KNOB:
              span(class = "klsw knob", title = "Footswitch " & $(sw + 1) & ": " & names[k]):
                text knob_label(names[k], label_chars())
            else:
              span(class = "klsw")
    if lay.down < 0:
      hint("Hold it for two seconds, then turn the encoder; push it for the next knob. This board has no two switches free at the end of a row for arrows.")
    else:
      hint("Hold it for two seconds: ↺ ↻ turn the value down and up (hold one to go faster)" &
           (if lay.knobs.len > 0: ", the switches with knob names pick the knob" elif names.len > 1: "; push the encoder for the next knob (no room for a switch each)" else: "") &
           ". Tap it again to finish; 10 s without a press finishes too. The encoder works as well.")

proc edit_knobs_form(s: Slot, c: JsonNode): VNode =
  ## Which knobs holding the switch edits with the encoder: up to three, of
  ## the gear it acts on.
  var options: seq[(string, string, string)]      # gear, knob, words
  for (t, id) in c.control_targets:
    if t != "gear": continue
    let g = doc.gear(id)
    for k in g.knobs: options.add (id, k{"id"}.get_str, g.name_of(id) & " " & k.name_of("?"))
  let now = doc.edit_knobs(c)
  proc chosen(g, k: string): bool =
    for e in now:
      if e{"gear"}.get_str == g and e{"knob"}.get_str == k: return true
  buildHtml(tdiv):
    if options.len == 0:
      hint("The gear it acts on has no knobs.")
    else:
      tdiv(class = "adds"):
        for (g, k, words) in options: edit_knob_box(s, g, k, words, chosen(g, k), now.len >= 3)
      if now.len > 0: knob_layout_view(s, c)

proc mode_button(s: Slot, mode, title, words: string, now: string): VNode =
  buildHtml(button(class = if mode == now: "on" else: "")):
    bold: text title
    small: text words
    proc onclick(ev: Event, v: VNode) =
      if mode == now: return
      edit_ctl(s, proc (d, c: JsonNode) =
        case mode
        of "continuous":
          if c{"on"} != nil:
            c["on"].drop "press"
            c["on"].drop "release"
            if c["on"].len == 0: c.drop "on"
        of "toggle":
          if c{"on"}{"change"} != nil: c["on"].drop "change"
          discard c.steps("press")
          if now != "toggle": c.set_momentary(false)    # (a toggle's own let-go steps stay)
        of "tap_or_hold":
          if c{"on"}{"change"} != nil: c["on"].drop "change"
          if not d.tap_or_hold(c):
            say("Tap or hold needs a first step that turns gear (or a memory) on and off.")
        else:
          if c{"on"}{"change"} != nil: c["on"].drop "change"
          discard c.steps("press")
          c.set_momentary(true)
        if c{"light"} != nil: d.auto_light(c))

proc mode_of(c: JsonNode, continuous: bool): string =
  if continuous and c{"on"}{"press"} == nil: "continuous"
  elif c.momentary: "momentary"
  elif c.is_tap_or_hold: "tap_or_hold"
  else: "toggle"

proc event_title(d, c: JsonNode, ev: string): string =
  case ev
  of "release": "When let go"
  of "doubletap": "When double-tapped"
  else: "When held for " & secs_text(d.held_ms(c, parse_int(ev[5 .. ^1])))

proc undo_button(s: Slot, ev, what: string): VNode =
  ## "Undo these when let go": writes their undoing into When let go.
  result = new_vnode(VNodeKind.tdiv)
  result.add button_to("Undo these when let go", proc () =
    var skipped = 0
    var before = 0
    var after = 0
    edit_ctl(s, proc (d, c: JsonNode) =
      before = c{"on"}{"release"}.get_elems.len
      skipped = d.undo_on_let_go(c, ev, what)
      after = c{"on"}{"release"}.get_elems.len)
    let wrote = after - before
    if wrote == 0: say("Nothing here it can undo.")
    else:
      say("Wrote " & $wrote & (if wrote == 1: " step" else: " steps") & " into When let go" &
          (if skipped > 0: " (" & $skipped & " it can't undo: If, Depending on, lights, timers, cycling)" else: "") &
          ".", undo), "btn small", "Writes steps into When let go that put back what these change")

proc when_adds(c: JsonNode, knob_hold: bool): seq[(string, string)] =
  result = @[("", "+ When…")]
  if c{"on"}{"release"} == nil: result.add ("release", "When let go")
  if not knob_hold: result.add ("held", "When held for…")
  if c{"on"}{"doubletap"} == nil: result.add ("doubletap", "When double-tapped")

proc event_block(s: Slot, i: int, c: JsonNode, ev: string): VNode =
  ## One of a switch's other lists: When let go, double-tapped, held.
  buildHtml(tdiv(class = "eventbox")):
    tdiv(class = "evhead"):
      h4: text event_title(doc, c, ev)
      if ev.starts_with("held:"):
        let k = parse_int(ev[5 .. ^1])
        text_in(secs_text(doc.held_ms(c, k)), "Held for", proc (v: string) =
          let ms = parse_secs(v)
          if ms < 100 or ms > 60000: (say("A time in seconds, like 0.5 or 2."); redraw())
          else: edit_ctl(s, proc (d, c: JsonNode) =
            if ms == d.hold_ms: c["on"]["held"][k].drop "ms" else: c["on"]["held"][k]["ms"] = %ms), "in secs")
      button(class = "x", title = "Take these steps out"):
        text "✕"
        proc onclick(ev2: Event, n: VNode) =
          edit_ctl(s, proc (d, c: JsonNode) =
            if ev.starts_with("held:"):
              c["on"]["held"].elems.delete parse_int(ev[5 .. ^1])
              if c["on"]["held"].len == 0: c["on"].drop "held"
            else: c["on"].drop ev)
    if ev == "doubletap":
      hint("Double-tapping does these instead of its press steps. So that it can tell, its press waits " &
           secs_text(DoubletapMs) & " before doing anything.")
    if ev.starts_with("held:") and c{"on"}{"held"}{parse_int(ev[5 .. ^1])}{"ms"} == nil:
      hint("The rig's hold time (Pedal settings).")
    steps_editor(StepList(s: s, evn: ev), "sw" & $i)
    if ev.starts_with("held:") and c.read_steps(ev).get_elems.len > 0:
      undo_button(s, ev, "held")

proc switch_panel(i: int): VNode =
  let s = sw_slot(i)
  let c = doc.control(s, cur_page())
  let pg = cur_page()
  let shared = doc.shared(s)
  buildHtml(tdiv(class = "form")):
    tdiv(class = "kind"):
      text(if not doc.paged: "Switch" elif shared: "Every page" else: doc.pages[doc.page_index(pg)].name_of("?"))
    tdiv(class = "title"): text "Footswitch " & $i
    label(class = "field"):
      text "Label"
      text_in(c{"label"}.get_str, "Label", proc (v: string) =
        edit_ctl(s, proc (d, c: JsonNode) =
          if v == "": c.drop "label" else: c["label"] = %v.to_upper_ascii), "in short", $i, label_chars())
    if c{"label"} != nil and c["label"].kind != JString:
      hint("It has a label of its own that changes as it goes. Typing one replaces it.")
    else:
      hint("What the pedal's screen shows under it, up to " & $label_chars() & " characters. Without one, its number.")
    if doc.paged:
      label(class = "field"):
        input(`type` = "checkbox", checked = shared):
          proc onchange(ev: Event, v: VNode) =
            let on = ev.checked_of
            edit(proc (d: JsonNode) = d.set_shared(s, pg, on))
        text "The same on every page"
      if shared: hint("Each page’s own switch " & $i & " is kept, and comes back if you turn this off.")
    let mode = mode_of(c, false)
    tdiv(class = "modes three"):
      mode_button(s, "toggle", "Toggle", "Each press does its steps", mode)
      mode_button(s, "momentary", "Momentary", "Its steps while held, undone when let go", mode)
      mode_button(s, "tap_or_hold", "Tap or hold", "A tap turns it on or off; held, only while held", mode)
    if mode == "tap_or_hold":
      hint("Written as ordinary steps: When pressed turns it on or off; When let go, if it was held at least the hold time (" &
           secs_text(doc.hold_ms) & "), turns it back.")
    h4: text(if mode == "momentary": "While held" else: "When pressed")
    steps_editor(ctl_steps(s), "sw" & $i)
    if mode == "momentary": hint("Letting go undoes them: what it turned on goes off, and the other way round.")
    elif mode == "toggle" and c.steps_any: undo_button(s, "press", "pressed")
    let knob_hold = c != nil and not c.momentary and doc.edit_knobs(c).len > 0
    if c != nil and mode != "momentary":
      for ev in c.event_keys:
        if ev != "press": event_block(s, i, c, ev)
    if c != nil and mode != "momentary":
      tdiv(class = "adds"):
        choice("", when_adds(c, knob_hold), "Add steps for", proc (v: string) =
          if v == "": return
          edit_ctl(s, proc (d, c: JsonNode) =
            case v
            of "held": d.add_held(c)
            of "release": c.steps("release").add new_step("toggle")   # (empty, it would read as momentary)
            else: discard c.steps(v)))
      if knob_hold:
        hint("No When held: holding this switch edits its knobs. Untick them under Hold to edit knobs to use it.")
    elif c != nil and mode == "momentary" and c{"on"}{"held"} != nil:
      for ev in c.event_keys:
        if ev.starts_with("held:"): event_block(s, i, c, ev)
    h4: text "Light"
    let lmode = if c != nil: doc.light_mode(c) else: "none"
    if c != nil and c{"light"} == nil and c.steps_any:
      hint("No light: it stays dark. Picking a colour gives it one.")
    elif c != nil: hint("Lit " & doc.lit_text(c) & ".")
    if c != nil and c{"light"} != nil:
      tdiv(class = "field lit-when"):
        text "Lit"
        choice(lmode, light_modes(c, lmode), "Lit", proc (v: string) =
          picking = nil
          edit_ctl(s, proc (d, c: JsonNode) = d.set_light_mode(c, v)))
        if lmode == "cond":
          cond_editor("light:sw" & $i, c["light"]["when"], "Its light", proc (f: proc (d, x: JsonNode): JsonNode) =
            edit_ctl(s, proc (d, c: JsonNode) = c["light"]["when"] = f(d, c["light"]{"when"})))
    if lmode == "by":
      by_light_editor(s, i, c)
    else:
      look_editor(if c != nil: light_colours(c) else: look_of(nil), "Its light", proc (k: Look) =
        edit_ctl(s, proc (d, c: JsonNode) = d.recolour(c, k)), unlit = lmode != "always")
    if c != nil and c{"light"} != nil:
      tdiv: button_to("No light", proc () =
        edit_ctl(s, proc (d, c: JsonNode) = c.drop "light"), "btn small")
    if mode != "momentary":
      h4: text "Hold to edit knobs"
      if c != nil and c{"on"}{"held"} != nil:
        hint("Holding it does its When held steps, so it doesn't edit knobs.")
      elif c != nil: edit_knobs_form(s, c) else: hint("Give it a step first.")
    if c != nil:
      tdiv(class = "danger-zone"):
        button_to("Clear this switch", proc () =
          edit(proc (d: JsonNode) = d.clear_control(d.control(s, pg)))
          say("Cleared switch " & $i & ".", undo), "btn danger")

proc elsewhere_item(pg: string, i: int, c: JsonNode): VNode =
  ## A switch on another page.
  buildHtml(li):
    a(class = "go"):
      text "Footswitch " & $i & (if label_text(c) != "": " · " & label_text(c) else: "")
      proc onclick(ev: Event, v: VNode) =
        page = pg
        select("switch", $i, push_history = true)
    span(class = "hint"): text " on " & doc.pages[doc.page_index(pg)].name_of(pg)

proc used_list(t, id: string): VNode =
  var here: seq[Sel]
  for (tt, ii) in links(Sel(t: t, id: id)):
    if is_control(tt) or tt == "group": here.add Sel(t: tt, id: ii)
  var other: seq[(string, int, JsonNode)]      # switches on other pages
  if doc.paged:
    for c in doc{"controls"}.get_elems:
      let p = c{"page"}.get_str
      if p != "" and p != cur_page() and (t, id) in c.control_targets: other.add (p, c.slot_of.index, c)
  buildHtml(tdiv):
    if here.len == 0 and other.len == 0: hint("Nothing uses it yet.")
    else:
      ul(class = "used"):
        for h in here:
          li:
            go_link(h.t, h.id)
            if h.t == "group": text " (in it)"
        for (p, i, c) in other: elsewhere_item(p, i, c)

proc upd_gear(id: string, f: proc (g: JsonNode)) =
  edit(proc (d: JsonNode) =
    f(d.gear(id))
    d.prune)

proc template_button(id: string, k: int): VNode =
  let (tpl, title, words) = Templates[k]
  buildHtml(button):
    bold: text title
    small: text words
    proc onclick(ev: Event, v: VNode) = edit(proc (d: JsonNode) = d.apply_template(id, tpl))

proc remove_button(f: proc ()): VNode =
  buildHtml(button(class = "x", title = "Remove")):
    text "✕"
    proc onclick(ev: Event, v: VNode) = f()

# --- messages gear sends of its own ({"cc": n, "value": v}, {"pc": n}, {"note": n, "velocity": v}, {"note_off": n})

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

proc msg_row(id, list: string, n: int): VNode =
  ## One message in the gear's send_on or send_off.
  let m = doc.gear(id)["on_off"][list][n]
  let kind = m.msg_kind
  let number = m{kind}.get_int
  let value = if kind == "note": m{"velocity"}.get_int(100) else: m{"value"}.get_int(127)
  proc put(k: string, num, val: int) =
    edit(proc (d: JsonNode) =
      var x = msg_of(k, num, val)
      if m{"channel"} != nil: x["channel"] = m["channel"]
      d.gear(id)["on_off"][list].elems[n] = x)
  buildHtml(tdiv(class = "step")):
    choice(kind, @[("cc", "CC"), ("pc", "Program change"), ("note", "Note on"), ("note_off", "Note off")], "Message", proc (v: string) =
      put(v, number, if v == "note": 100 else: 127))
    num_in(number, (if kind == "pc": "Program" elif kind in ["note", "note_off"]: "Note" else: "CC"), proc (v: int) =
      put(kind, v, value))
    if kind in ["cc", "note"]:
      text(if kind == "note": "velocity" else: "value")
      num_in(value, "Value", proc (v: int) = put(kind, number, v))
    span(class = "grow")
    button(class = "x", title = "Remove"):
      text "✕"
      proc onclick(ev: Event, v: VNode) =
        edit(proc (d: JsonNode) =
          let oo = d.gear(id)["on_off"]
          oo[list].elems.delete n
          if oo[list].len == 0: oo.delete list)

proc msg_list(id, list, words: string): VNode =
  let oo = doc.gear(id)["on_off"]
  buildHtml(tdiv(class = "msgs")):
    span(class = "hint"): text words
    for n in 0 ..< oo{list}.get_elems.len: msg_row(id, list, n)
    button_to("+ Message", proc () =
      edit(proc (d: JsonNode) =
        let oo = d.gear(id)["on_off"]
        if oo{list} == nil: oo[list] = new_j_array()
        oo[list].add %*{"cc": 0, "value": 127}), "btn small")

proc option_row(id: string, n: int): VNode =
  let o = doc.gear(id).options[n]
  proc upd(f: proc (o: JsonNode)) = upd_gear(id, proc (g: JsonNode) = f(g["options"]["list"][n]))
  buildHtml(tr):
    td: text_in(o.name_of(""), "Option name", proc (v: string) = upd(proc (o: JsonNode) = o["name"] = %v))
    td(class = "n"): num_in(o{"value"}.get_int, "Value", proc (v: int) = upd(proc (o: JsonNode) = o["value"] = %v))
    td: choice(o{"turns_on"}.get_str, switchable_gear(id), "Turns on", proc (v: string) =
      upd(proc (o: JsonNode) =
        if v == "": o.drop "turns_on" else: o["turns_on"] = %v))
    td: remove_button(proc () =
      upd_gear(id, proc (g: JsonNode) =
        g["options"]["list"].elems.delete n
        if g["options"]["list"].len == 0: g.drop "options"))

proc set_knob_start(d: JsonNode, gid, kid: string, v: int) =
  ## A knob's value when the pedal starts (-1: not known).
  let g = d.gear(gid)
  if v < 0:
    if g{"start"}{"knobs"}{kid} != nil:
      g["start"]["knobs"].drop kid
      if g["start"]["knobs"].len == 0: g["start"].drop "knobs"
      if g["start"].len == 0: g.drop "start"
    return
  if g{"start"} == nil: g["start"] = new_j_object()
  if g["start"]{"knobs"} == nil: g["start"]["knobs"] = new_j_object()
  g["start"]["knobs"][kid] = %v

proc knob_row(id: string, n: int): VNode =
  let k = doc.gear(id).knobs[n]
  let kid = k{"id"}.get_str
  let start = doc.gear(id){"start"}{"knobs"}{kid}
  buildHtml(tr):
    td: text_in(k.name_of(""), "Knob name", proc (v: string) =
      upd_gear(id, proc (g: JsonNode) = g["knobs"][n]["name"] = %v))
    td(class = "n"): num_in(k{"cc"}.get_int, "CC", proc (v: int) =
      upd_gear(id, proc (g: JsonNode) = g["knobs"][n]["cc"] = %v))
    td(class = "n"): text_in((if start != nil: $start.get_int else: ""), "Starts at", proc (v: string) =
      var x = -1
      try: x = clamp(parse_int(v), 0, 127)
      except ValueError: x = -1
      edit(proc (d: JsonNode) = d.set_knob_start(id, kid, x)), "in num", "—")
    td: remove_button(proc () =
      upd_gear(id, proc (g: JsonNode) =
        g["knobs"].elems.delete n
        if g["knobs"].len == 0: g.drop "knobs"))

proc action_row(id: string, n: int): VNode =
  let x = doc.gear(id).actions[n]
  let (kind, num, value, held) = (x.action_kind, x.action_number, x.action_value, x.action_held)
  proc message(kind: string, num, value: int, held: bool) =
    upd_gear(id, proc (g: JsonNode) = g["actions"][n].set_action_message(kind, num, value, held))
  buildHtml(tr):
    td: text_in(x.name_of(""), "Action name", proc (v: string) =
      upd_gear(id, proc (g: JsonNode) = g["actions"][n]["name"] = %v))
    if x.action_custom:
      td(colspan = "4"): span(class = "hint"): text "Sends " & $x{"send"}.len & " messages"
    else:
      td: choice(kind, @[("cc", "CC"), ("pc", "PC"), ("note", "Note")], "Sends", proc (v: string) =
        message(v, num, value, held))
      td(class = "n"): num_in(num, "Number", proc (v: int) = message(kind, v, value, held))
      td(class = "n"):
        if kind != "pc": num_in(value, "Value", proc (v: int) = message(kind, num, v, held))
      td(class = "c"):
        if kind != "pc":
          input(`type` = "checkbox", checked = held):
            proc onchange(ev: Event, v: VNode) = message(kind, num, value, ev.checked_of)
    td: remove_button(proc () =
      upd_gear(id, proc (g: JsonNode) =
        g["actions"].elems.delete n
        if g["actions"].len == 0: g.drop "actions"))

proc upd_member(grp, gid: string, f: proc (m: JsonNode)) =
  edit(proc (d: JsonNode) = f(d.group(grp)["sets"][gid]))

proc member_knob(grp, gid, kid: string): VNode =
  let k = doc.gear(gid).knob(kid)
  let v = doc.group(grp)["sets"][gid]{"knobs"}{kid}
  buildHtml(label(class = if v != nil: "mknob set" else: "mknob")):
    text k.name_of(kid)
    input(class = "in num", `type` = "number", min = "0", max = "127", placeholder = "leave",
          value = (if v != nil: $v.get_int else: "")):
      proc onchange(ev: Event, n: VNode) =
        let t = ($ev.value_of).strip
        upd_member(grp, gid, proc (m: JsonNode) =
          if m{"knobs"} == nil: m["knobs"] = new_j_object()
          if t == "": m["knobs"].delete kid
          else:
            try: m["knobs"][kid] = %clamp(parse_int(t), 0, 127)
            except ValueError: discard
          if m["knobs"].len == 0: m.drop "knobs")

proc member_row(grp, gid: string): VNode =
  ## What a group sets one piece of gear to.
  let g = doc.gear(gid)
  let m = doc.group(grp)["sets"][gid]
  buildHtml(tdiv(class = "mrow")):
    tdiv(class = "mtop"):
      go_link("gear", gid)
      span(class = "mctl"):
        if g.has_onoff:
          tdiv(class = "seg"):
            button(class = if m{"on"}.get_bool: "on" else: ""):
              text "On"
              proc onclick(ev: Event, v: VNode) = upd_member(grp, gid, proc (m: JsonNode) = m["on"] = %true)
            button(class = if m{"on"}.get_bool: "" else: "on"):
              text "Off"
              proc onclick(ev: Event, v: VNode) = upd_member(grp, gid, proc (m: JsonNode) = m["on"] = %false)
        if g.options.len > 0:
          choice(m{"option"}.get_str, option_pairs(g), "Option", proc (v: string) =
            upd_member(grp, gid, proc (m: JsonNode) = m["option"] = %v))
        if g.actions.len > 0:
          choice(m{"action"}.get_str, @[("", if g.has_onoff or g.options.len > 0: "No action" else: "Do nothing")] &
                 action_pairs(g, "Trigger "), "Action", proc (v: string) =
            upd_member(grp, gid, proc (m: JsonNode) =
              if v == "": m.drop "action" else: m["action"] = %v))
        if not g.has_onoff and g.options.len == 0 and g.actions.len == 0 and g.knobs.len == 0:
          span(class = "hint"): text "Nothing to set"
    if g.knobs.len > 0:
      tdiv(class = "mknobs"):
        for k in g.knobs: member_knob(grp, gid, k{"id"}.get_str)

proc mem_member_row(grp, mid: string): VNode =
  ## What a group sets a memory to.
  let m = doc.memory(mid)
  let v = doc.group(grp)["sets"][mid]{"value"}
  proc put(x: JsonNode) =
    edit(proc (d: JsonNode) = d.group(grp)["sets"][mid] = %*{"value": x})
  buildHtml(tdiv(class = "mrow")):
    tdiv(class = "mtop"):
      go_link("memory", mid)
      span(class = "mctl"):
        case m.mem_kind
        of "enum":
          choice(v.get_str, value_pairs(m), m.name_of("?"), proc (x: string) = put(%x))
        of "int":
          num_in(v.get_int, m.name_of("?"), proc (n: int) = put(%n), m.mem_lo, m.mem_hi)
        else:
          tdiv(class = "seg"):
            button(class = if v.get_bool: "on" else: ""):
              text "Yes"
              proc onclick(ev: Event, x: VNode) = put(%true)
            button(class = if v.get_bool: "" else: "on"):
              text "No"
              proc onclick(ev: Event, x: VNode) = put(%false)

proc memory_panel(id: string): VNode =
  let m = doc.memory(id)
  proc upd(f: proc (m: JsonNode)) = edit(proc (d: JsonNode) = f(d.memory(id)))
  let kind = m.mem_kind
  buildHtml(tdiv(class = "form")):
    tdiv(class = "kind"): text "Memory"
    text_in(m.name_of(id), "Name", proc (v: string) =
      if v != "": upd(proc (m: JsonNode) = m["name"] = %v), "in name")
    hint("Something the rig's steps keep: steps set it, If and Depending on check it, a light or a group can follow it. The pedal sends nothing for it.")
    label(class = "field"):
      text "It holds"
      choice(kind, @[("bool", "Yes or no"), ("enum", "One of a list"), ("int", "A number")], "It holds",
        proc (v: string) =
          if v != kind:
            edit(proc (d: JsonNode) =
              d.memory(id).set_memory_kind(v)
              d.prune))
    case kind
    of "enum":
      h4: text "Its list"
      tdiv(class = "mvals"):
        for k, v in m.mem_values:
          tdiv(class = "mval"):
            text_in(m.value_name(v), "Value " & $(k + 1), proc (x: string) =
              if x != "": upd(proc (m: JsonNode) = m.rename_mem_value(k, x)), "in")
            if m.mem_values.len > 1:
              button(class = "x", title = "Take it out"):
                text "✕"
                proc onclick(ev: Event, n: VNode) = edit(proc (d: JsonNode) = d.remove_mem_value(id, k))
      tdiv: button_to("+ Value", proc () = upd(proc (m: JsonNode) = discard m.add_mem_value()), "btn small")
      label(class = "field"):
        text "Starts at"
        choice(m{"default"}.get_str(m.mem_values[0]), value_pairs(m), "Starts at", proc (v: string) =
          upd(proc (m: JsonNode) = m["default"] = %v))
    of "int":
      label(class = "field"):
        text "From"
        num_in(m.mem_lo, "From", proc (n: int) =
          upd(proc (m: JsonNode) =
            m["min"] = %n
            if m{"max"}.get_int(127) < n: m["max"] = %n
            m["default"] = %clamp(m{"default"}.get_int(n), n, m["max"].get_int)), -32768, 32767)
        text "to"
        num_in(m.mem_hi, "To", proc (n: int) =
          upd(proc (m: JsonNode) =
            m["max"] = %n
            if m{"min"}.get_int(0) > n: m["min"] = %n
            m["default"] = %clamp(m{"default"}.get_int(n), m["min"].get_int, n)), -32768, 32767)
      label(class = "field"):
        text "Starts at"
        num_in(m{"default"}.get_int(m.mem_lo), "Starts at", proc (n: int) =
          upd(proc (m: JsonNode) = m["default"] = %n), m.mem_lo, m.mem_hi)
    else:
      label(class = "field"):
        text "Starts at"
        choice(if m{"default"}.get_bool(false): "yes" else: "no", @[("no", "No"), ("yes", "Yes")], "Starts at",
          proc (v: string) = upd(proc (m: JsonNode) = m["default"] = %(v == "yes")))
    h4: text "Used by"
    used_list("memory", id)
    let rig_uses = doc.doc_uses("memory", id)
    if rig_uses.len > 0:
      hint("And the rig's own steps (" & rig_uses.map_it(
        if it == "start": "when the pedal starts" elif it == "touched": "when anything is touched"
        elif it == "power_changed": "when the power changes"
        elif it.starts_with("timer:"): "timer " & doc.timer(it[6 .. ^1]).name_of("?")
        else: "when it hears").join(", ") & "): see Rig steps.")
    tdiv(class = "danger-zone"):
      button_to("Delete " & m.name_of(id), proc () =
        let name = m.name_of(id)
        edit(proc (d: JsonNode) = d.delete_memory(id))
        say("Deleted " & name & ".", undo), "btn danger")

proc gear_panel(id: string): VNode =
  let g = doc.gear(id)
  proc upd(f: proc (g: JsonNode)) =
    edit(proc (d: JsonNode) =
      f(d.gear(id))
      d.prune)
  proc sec_head(title: string, w: Want): VNode =
    buildHtml(h4(class = "sech")):
      text title
      if w != w_none:
        button(class = "x", title = "It can't do this"):
          text "✕"
          proc onclick(ev: Event, v: VNode) =
            edit(proc (d: JsonNode) =
              d.remove_capability(id, w)
              d.prune)
  var channels: seq[(string, string)]
  for n in 1 .. 16: channels.add ($n, $n)
  buildHtml(tdiv(class = "form")):
    tdiv(class = "kind"): text "Gear"
    text_in(g.name_of(id), "Name", proc (v: string) =
      if v != "": upd(proc (g: JsonNode) = g["name"] = %v), "in name")
    if g.does_nothing:
      h4: text "What is it?"
      hint("Picks a starting point. You can change everything afterwards.")
      tdiv(class = "tpls"):
        for k in 0 ..< Templates.len: template_button(id, k)
    label(class = "field"):
      text "MIDI channel"
      choice($g{"channel"}.get_int(1), channels, "MIDI channel", proc (v: string) =
        upd(proc (g: JsonNode) = g["channel"] = %parse_int(v)))
    label(class = "field"):
      text "Sends to"
      choice(g{"output"}.get_str("both"), @[("both", "USB and MIDI out"), ("usb", "USB only"), ("din", "MIDI out only")],
             "Sends to", proc (v: string) =
        upd(proc (g: JsonNode) =
          if v == "both":
            if g{"output"} != nil: g.drop "output"
          else: g["output"] = %v))
    if g{"output"}.get_str("") == "din":
      hint("MIDI out: the 5-pin jack and the wireless link to a Mate.")
    if not g.does_nothing:
      label(class = "field"):
        input(`type` = "checkbox", checked = g{"follows"}.get_bool(false)):
          proc onchange(ev: Event, v: VNode) =
            let on = ev.checked_of
            upd(proc (g: JsonNode) =
              if on: g["follows"] = %true
              elif g{"follows"} != nil: g.drop "follows")
        text "Follows what it sends back"
      hint("When the gear changes itself (its own switch, a preset), the pedal's lights and groups follow. Without it, the pedal remembers only what it sent.")
    if g.has_onoff:
      sec_head("On and off", w_onoff)
      let has_cc = g["on_off"]{"cc"} != nil
      tdiv(class = "field"):
        input(`type` = "checkbox", checked = has_cc, `aria-label` = "Sends a CC"):
          proc onchange(ev: Event, v: VNode) =
            let on = ev.checked_of
            upd(proc (g: JsonNode) =
              if on: g["on_off"]["cc"] = %doc.free_cc(g{"channel"}.get_int(1))
              else:
                for k in ["cc", "on", "off"]:
                  if g["on_off"]{k} != nil: g["on_off"].delete k)
        if has_cc:
          span(class = "mono"): text "CC"
          num_in(g["on_off"]["cc"].get_int, "CC", proc (v: int) = upd(proc (g: JsonNode) = g["on_off"]["cc"] = %v))
        else: text "Sends a CC"
      if has_cc:
        tdiv(class = "field sub"):
          text "On"
          num_in(g["on_off"]{"on"}.get_int(127), "On value", proc (v: int) = upd(proc (g: JsonNode) = g["on_off"]["on"] = %v))
          text "Off"
          num_in(g["on_off"]{"off"}.get_int(0), "Off value", proc (v: int) = upd(proc (g: JsonNode) = g["on_off"]["off"] = %v))
      msg_list(id, "send_on", "Also sends, when it turns on")
      msg_list(id, "send_off", "Also sends, when it turns off")
      if not has_cc and g["on_off"]{"send_on"} == nil and g["on_off"]{"send_off"} == nil:
        hint("It sends nothing: the pedal just remembers whether it's on, for lights and groups.")
      label(class = "field"):
        input(`type` = "checkbox", checked = g{"start"}{"on"}.get_bool(false)):
          proc onchange(ev: Event, v: VNode) =
            let on = ev.checked_of
            upd(proc (g: JsonNode) =
              if g{"start"} == nil: g["start"] = new_j_object()
              if on: g["start"]["on"] = %true else: g["start"].drop "on")
        text "On when the pedal starts"
    if g.options.len > 0:
      sec_head("Options", w_options)
      label(class = "field"):
        text "Picks with"
        choice(g.option_send, @[("pc", "Program change"), ("cc", "CC")], "Picks with", proc (v: string) =
          upd(proc (g: JsonNode) =
            g["options"]["send"] = if v == "cc": %*{"cc": doc.free_cc(g{"channel"}.get_int(1))} else: %"pc"))
        if g.option_send == "cc":
          num_in(g["options"]["send"]{"cc"}.get_int, "Option CC", proc (v: int) =
            upd(proc (g: JsonNode) = g["options"]["send"]["cc"] = %v))
      table(class = "t"):
        tr:
          th: text "Option"
          th: text(if g.option_send == "pc": "Program" else: "Value")
          th: text "Turns on"
          th()
        for n in 0 ..< g.options.len: option_row(id, n)
      tdiv: button_to("+ Option", proc () = upd(proc (g: JsonNode) = g.add_option))
    if g.knobs.len > 0:
      sec_head("Knobs", w_none)
      table(class = "t"):
        tr:
          th: text "Knob"
          th: text "CC"
          th(title = "Its value when the pedal starts; blank: not known"): text "Starts"
          th()
        for n in 0 ..< g.knobs.len: knob_row(id, n)
    if g.actions.len > 0:
      sec_head("Actions", w_none)
      table(class = "t"):
        tr:
          th: text "Action"
          th: text "Sends"
          th: text "#"
          th: text "Value"
          th(title = "Sends again when you let go (CC 0, or note off)"): text "Held"
          th()
        for n in 0 ..< g.actions.len: action_row(id, n)
    h4: text "It can also"
    tdiv(class = "adds"):
      if not g.has_onoff:
        button_to("+ On and off", proc () = edit(proc (d: JsonNode) = d.add_capability(id, w_onoff)))
      if g.options.len == 0:
        button_to("+ Options", proc () = edit(proc (d: JsonNode) = d.add_capability(id, w_options)))
      button_to("+ Knob", proc () = edit(proc (d: JsonNode) = d.add_capability(id, w_knob)))
      button_to("+ Action", proc () = edit(proc (d: JsonNode) = d.add_capability(id, w_action)))
    h4: text "Used by"
    used_list("gear", id)
    if doc.gear_ids.len > 1:
      h4: text "Order"
      order_buttons(doc.gear_ids.find(id), doc.gear_ids.len, proc (to: int) =
        edit(proc (d: JsonNode) = d.move_gear(id, to)))
      hint("Where it sits on the left, nothing more (or drag it there).")
    tdiv(class = "danger-zone"):
      button_to("Delete " & g.name_of(id), proc () =
        let name = g.name_of(id)
        edit(proc (d: JsonNode) = d.delete_gear(id))
        say("Deleted " & name & ".", undo), "btn danger")

proc group_panel(id: string): VNode =
  let gr = doc.group(id)
  buildHtml(tdiv(class = "form")):
    tdiv(class = "kind"): text "Group"
    text_in(gr.name_of(id), "Name", proc (v: string) =
      if v != "": edit(proc (d: JsonNode) = d.group(id)["name"] = %v), "in name")
    h4: text "What it does"
    hint("Applying " & gr.name_of(id) & " sets each of these. Gear that isn't listed is left alone, and so is a knob with no value.")
    if gr{"sets"}.len == 0: hint("It doesn't set anything yet.")
    else:
      tdiv(class = "members"):
        for gid, _ in gr["sets"].pairs:
          if doc.gear(gid) != nil: member_row(id, gid)
          elif doc.memory(gid) != nil: mem_member_row(id, gid)
    tdiv:
      if group_edit == id: button_to("Done choosing", proc () = group_edit = "", "btn primary")
      else: button_to("Choose gear and memories…", proc () =
        picking = nil
        group_edit = id)
    label(class = "field"):
      input(`type` = "checkbox", checked = gr{"show"}.get_bool(false)):
        proc onchange(ev: Event, v: VNode) =
          let x = ev.checked_of
          edit(proc (d: JsonNode) = d.group(id)["show"] = %x)     # off stays off, even in a cycle
      text "Show on the pedal when the rig is in it"
    hint("For groups that are places, like a song’s verse and chorus: the pedal’s status names the one you’re in. Groups you cycle through start with it on.")
    h4: text "Used by"
    used_list("group", id)
    if doc.group_ids.len > 1:
      h4: text "Order"
      order_buttons(doc.group_ids.find(id), doc.group_ids.len, proc (to: int) =
        edit(proc (d: JsonNode) = d.move_group(id, to)))
      hint("Where it sits on the left, nothing more (or drag it there).")
    tdiv(class = "danger-zone"):
      button_to("Delete " & gr.name_of(id), proc () =
        let name = gr.name_of(id)
        group_edit = ""
        edit(proc (d: JsonNode) = d.delete_group(id))
        say("Deleted " & name & ".", undo), "btn danger")

proc moves_knob(gid, kid: string): JsonNode =
  %*{"op": "knob", "gear": gid, "knob": kid, "value": {"input": "position"}}

proc exp_knob_row(j, n: int): VNode =
  ## One of the knobs an expression pedal moves.
  let s = exp_slot(j)
  let a = doc.control(s){"on"}{"change"}[n]
  let gid = a{"gear"}.get_str
  let g = doc.gear(gid)
  let key = "exp" & $j & ":" & $n
  buildHtml(tdiv(class = "step")):
    button(class = "pickbtn" & (if g == nil: " empty" else: "") & (if picking != nil and picking.key == key: " active" else: "")):
      text(if g != nil: g.name_of(gid) else: "Pick gear…")
      proc onclick(ev: Event, v: VNode) =
        start_pick(key, "Pick gear with a knob for expression pedal " & $j & " to turn.", w_knob,
                   (if g != nil: @[("gear", gid)] else: @[]), false, proc (t, id: string) =
          edit_ctl(s, proc (d, c: JsonNode) =
            c["on"]["change"].elems[n] = moves_knob(id, d.gear(id).knobs[0]{"id"}.get_str)))
    if g != nil:
      choice(a{"knob"}.get_str, knob_pairs(g), "Knob", proc (v: string) =
        edit_ctl(s, proc (d, c: JsonNode) = c["on"]["change"].elems[n] = moves_knob(gid, v)))
    span(class = "grow")
    button(class = "x", title = "Remove"):
      text "✕"
      proc onclick(ev: Event, v: VNode) =
        picking = nil
        edit_ctl(s, proc (d, c: JsonNode) =
          c["on"]["change"].elems.delete n
          if c["on"]["change"].len == 0:
            c["on"].drop "change"
            if c["on"].len == 0: c.drop "on")

proc exp_knobs(j: int): VNode =
  let s = exp_slot(j)
  let xs = doc.control(s){"on"}{"change"}.get_elems
  let key = "exp" & $j & ":add"
  buildHtml(tdiv):
    tdiv(class = "steps"):
      if xs.len == 0: hint("Doesn't turn anything yet.")
      for n in 0 ..< xs.len: exp_knob_row(j, n)
    tdiv:
      button(class = "btn" & (if picking != nil and picking.key == key: " active" else: "")):
        text "+ Add a knob"
        proc onclick(ev: Event, v: VNode) =
          start_pick(key, "Pick gear with a knob for expression pedal " & $j & " to turn.", w_knob, @[], false,
            proc (t, id: string) =
              edit_ctl(s, proc (d, c: JsonNode) =
                c.steps("change").add moves_knob(id, d.gear(id).knobs[0]{"id"}.get_str)))

proc knob_target(s: Slot, c: JsonNode, key: string, with_range: bool): VNode =
  ## What the encoder moves: a knob on some gear.
  let ref_gear = c{"knob"}{"gear"}.get_str
  let ref_knob = c{"knob"}{"knob"}.get_str
  let g = doc.gear(ref_gear)
  proc set_knob(d, c: JsonNode, gid, kid: string) =
    c["turn"] = %"midi"
    c["knob"] = %*{"gear": gid, "knob": kid}
  buildHtml(tdiv):
    tdiv(class = "field"):
      text "Turns"
      button(class = "pickbtn" & (if g == nil: " empty" else: "") & (if picking != nil and picking.key == key: " active" else: "")):
        text(if g != nil: g.name_of(ref_gear) else: "Pick gear…")
        proc onclick(ev: Event, v: VNode) =
          start_pick(key, "Pick the gear the encoder turns a knob on.", w_knob, (if g != nil: @[("gear", ref_gear)] else: @[]), false,
            proc (t, id: string) =
              edit_ctl(s, proc (d, c: JsonNode) = set_knob(d, c, id, d.gear(id).knobs[0]{"id"}.get_str)))
      if g != nil:
        choice(ref_knob, knob_pairs(g), "Knob", proc (v: string) =
          edit_ctl(s, proc (d, c: JsonNode) = set_knob(d, c, ref_gear, v)))
    if with_range:
      let r = c{"range"}
      tdiv(class = "field"):
        text "From"
        num_in(r{0}.get_int(0), "From", proc (v: int) =
          edit_ctl(s, proc (d, c: JsonNode) = c["range"] = %*[v, c{"range"}{1}.get_int(127)]))
        text "to"
        num_in(r{1}.get_int(127), "To", proc (v: int) =
          edit_ctl(s, proc (d, c: JsonNode) = c["range"] = %*[c{"range"}{0}.get_int(0), v]))

proc exp_panel(j: int): VNode =
  let s = exp_slot(j)
  let c = doc.control(s)
  let mode = mode_of(c, true)
  buildHtml(tdiv(class = "form")):
    tdiv(class = "kind"): text "Jack"
    tdiv(class = "title"): text "Expression jack " & $j
    tdiv(class = "modes three"):
      mode_button(s, "continuous", "Continuous", "A pedal: rocking it turns knobs", mode)
      mode_button(s, "toggle", "Toggle", "A switch: each press does its steps", mode)
      mode_button(s, "momentary", "Momentary", "A switch: steps while held, undone when let go", mode)
    if mode == "continuous":
      h4: text "Moving it turns"
      exp_knobs(j)
      let r = c{"range"}
      let heel = r{0}.get_int(0)
      let toe = r{1}.get_int(127)
      proc set_range(d, c: JsonNode, h, t: int) =
        if h == 0 and t == 127: c.drop "range" else: c["range"] = %*[h, t]
      tdiv(class = "field"):
        text "Heel"
        num_in(heel, "Heel", proc (v: int) = edit_ctl(s, proc (d, c: JsonNode) = set_range(d, c, v, c{"range"}{1}.get_int(127))))
        text "toe"
        num_in(toe, "Toe", proc (v: int) = edit_ctl(s, proc (d, c: JsonNode) = set_range(d, c, c{"range"}{0}.get_int(0), v)))
      hint(if heel == 0 and toe == 127: "Each knob goes through its whole range, 0 to 127."
           else: "Heel down sends " & $heel & ", toe down " & $toe & ".")
    else:
      h4: text(if mode == "momentary": "While held" else: "When pressed")
      steps_editor(ctl_steps(s), "exp" & $j)
      if mode == "momentary": hint("Letting go undoes them: what it turned on goes off, and the other way round.")

proc enc_use_button(u, title, words: string, on: bool): VNode =
  buildHtml(button(class = if on: "on" else: "")):
    bold: text title
    small: text words
    proc onclick(ev: Event, v: VNode) =
      edit_ctl(EncSlot, proc (d, c: JsonNode) =
        c["turn"] = %u
        if u != "midi":
          c.drop "knob"
          c.drop "range")

proc enc_panel(): VNode =
  let c = doc.control(EncSlot)
  let use = c{"turn"}.get_str("")
  var uses = @[("midi", "Sends MIDI", "Turns a knob on your gear"),
               ("scroll", "Scrolls the log", "Turning scrolls the MIDI log"),
               ("brightness", "Brightness", "Turning sets the screen")]
  if doc.paged or use == "page": uses.add ("page", "Changes the page", "Turning goes to the next or previous page")
  buildHtml(tdiv(class = "form")):
    tdiv(class = "title"): text "Encoder"
    h4: text "Turning it"
    tdiv(class = "modes"):
      for (u, t, words) in uses: enc_use_button(u, t, words, use == u)
    if use == "midi":
      knob_target(EncSlot, c, "enc", not c{"relative"}.get_bool(false))
      let rel = c{"relative"}.get_bool(false)
      tdiv(class = "modes"):
        button(class = if rel: "" else: "on"):
          bold: text "Absolute"
          small: text "Sends the knob's value, which the pedal remembers"
          proc onclick(ev: Event, v: VNode) =
            edit_ctl(EncSlot, proc (d, c: JsonNode) = c.drop "relative")
        button(class = if rel: "on" else: ""):
          bold: text "Relative"
          small: text "Sends up (1) or down (127) each click; the gear keeps the value"
          proc onclick(ev: Event, v: VNode) =
            edit_ctl(EncSlot, proc (d, c: JsonNode) =
              c["relative"] = %true
              c.drop "range")
      let gid = c{"knob"}{"gear"}.get_str
      let kid = c{"knob"}{"knob"}.get_str
      if not rel and doc.gear(gid) != nil and kid != "":
        let lo = c{"range"}{0}.get_int(0)
        let hi = c{"range"}{1}.get_int(127)
        let start = doc.gear(gid){"start"}{"knobs"}{kid}
        tdiv(class = "field"):
          text "Starts at"
          num_in(if start != nil: start.get_int else: (lo + hi + 1) div 2, "Starts at", proc (v: int) =
            edit(proc (d: JsonNode) = d.set_knob_start(gid, kid, v)), lo, hi)
        hint("Where the knob is when the pedal starts (the gear's own starting value).")
    h4: text "Pushing it"
    tdiv(class = "modes"):
      mode_button(EncSlot, "toggle", "Toggle", "Each push does its steps", mode_of(c, false))
      mode_button(EncSlot, "momentary", "Momentary", "Its steps while held, undone when let go", mode_of(c, false))
    steps_editor(ctl_steps(EncSlot), "enc")
    hint("Holding it always opens the pedal's settings, so a momentary push is for short presses.")

proc page_switch_item(id: string, i: int, c: JsonNode): VNode =
  buildHtml(li):
    a(class = "go"):
      text "Footswitch " & $i & (if label_text(c) != "": " · " & label_text(c) else: "")
      proc onclick(ev: Event, v: VNode) =
        page = id
        select("switch", $i, push_history = true)
    if doc.shared(sw_slot(i)): span(class = "hint"): text " every page"

proc page_panel(id: string): VNode =
  let k = doc.page_index(id)
  let pg = doc.pages[k]
  buildHtml(tdiv(class = "form")):
    tdiv(class = "kind"): text(if doc.paged: "Page " & $(k + 1) & " of " & $doc.pages.len else: "Page")
    text_in(pg.name_of(""), "Name", proc (v: string) =
      if v != "": edit(proc (d: JsonNode) = d.ensure_pages[k]["name"] = %v), "in name", "Page " & $(k + 1))
    if not doc.goes_elsewhere(id):
      p(class = "warn-box"): text "No switch on this page goes to another page: once the pedal is here, it stays here. Give a switch a “Go to page” step, or make one the same on every page."
    h4: text "Switches"
    ul(class = "used"):
      var any = false
      for i in 1 .. Switches:
        let c = doc.control(sw_slot(i), id)
        if c != nil and (c{"label"} != nil or c{"on"} != nil):
          any = true
          page_switch_item(id, i, c)
      if not any: li(class = "hint"): text "None set up yet."
    if not doc.paged:
      hint("It's the only page. Add another with + under the pedal to give the switches a second set of jobs.")
    else:
      hint("The expression pedals and the encoder are the same on every page.")
      h4: text "Order"
      order_buttons(k, doc.pages.len, proc (to: int) = edit(proc (d: JsonNode) = d.move_page_to(id, to)))
      hint("“Next page” and “Previous page” go in this order, and wrap around. Drag the tabs to move them too.")
      tdiv(class = "danger-zone"):
        button_to("Delete this page", proc () =
          let name = pg.name_of(id)
          edit(proc (d: JsonNode) = d.delete_page(id))
          page = doc.page_ids[0]
          sel = Sel(t: "page", id: page)
          say("Deleted the page " & name & ".", undo), "btn danger")

proc colour_row(n: int): VNode =
  ## One palette colour.
  let used = doc.colour_used(n)
  let sw = buildHtml(italic(class = "pswatch"))
  discard sw.styled("background:" & doc.hex_of(n))
  buildHtml(tdiv(class = "prow")):
    span(class = "pnum"): text $n
    sw
    input(`type` = "color", value = doc.base_hex(n), `aria-label` = "Colour " & $n):
      proc onchange(ev: Event, v: VNode) =
        let hex = $ev.value_of
        edit(proc (d: JsonNode) = d.set_colour(n, hex))
    if used: span(class = "hint"): text "in use"

proc display_of(d: JsonNode): JsonNode =
  if d{"display"} == nil: d["display"] = %*{"switches": true, "status": "always", "log_midi": "both"}
  d["display"]

proc hears_block(k: int, h: JsonNode): VNode =
  ## One "When it hears…": what (a note, CC, PC), which number (or any),
  ## which channel (or any), and its steps.
  proc upd(f: proc (h: JsonNode)) = edit(proc (d: JsonNode) = f(d["on_midi"][k]))
  let c = h{"cases"}{0}
  let any_num = c{"match"} == nil
  let any_ch = h{"channel"} == nil
  buildHtml(tdiv(class = "eventbox")):
    tdiv(class = "evhead"):
      text "When it hears"
      choice(h{"event"}.get_str("note"), @[("note", "a note"), ("cc", "a CC"), ("pc", "a program change")],
             "What it hears", proc (v: string) = upd(proc (h: JsonNode) = h["event"] = %v))
      choice(if any_num: "any" else: "one", @[("any", "any number"), ("one", "number…")], "Which number",
        proc (v: string) =
          upd(proc (h: JsonNode) =
            if h{"cases"}.get_elems.len == 0: h["cases"] = %*[{"do": []}]
            let c = h["cases"][0]
            if v == "any": c.drop "match" else: c["match"] = %60))
      if not any_num:
        num_in(c["match"].get_int, "Number", proc (n: int) =
          upd(proc (h: JsonNode) = h["cases"][0]["match"] = %n))
      choice(if any_ch: "any" else: "one", @[("any", "on any channel"), ("one", "on channel…")], "Which channel",
        proc (v: string) =
          upd(proc (h: JsonNode) =
            if v == "any": h.drop "channel" else: h["channel"] = %1))
      if not any_ch:
        num_in(h["channel"].get_int, "Channel", proc (n: int) =
          upd(proc (h: JsonNode) = h["channel"] = %n), 1, 16)
      button(class = "x", title = "Take it out"):
        text "✕"
        proc onclick(ev: Event, n: VNode) =
          edit(proc (d: JsonNode) =
            d["on_midi"].elems.delete k
            if d["on_midi"].len == 0: d.drop "on_midi")
    steps_editor(doc_steps_of("hears:" & $k), "hears" & $k)

proc timer_block(id: string): VNode =
  ## One timer: its name, its time and its steps.
  let t = doc.timer(id)
  proc upd(f: proc (t: JsonNode)) = edit(proc (d: JsonNode) = f(d.timer(id)))
  buildHtml(tdiv(class = "eventbox")):
    tdiv(class = "evhead"):
      text_in(t.name_of(id), "Timer name", proc (v: string) =
        if v != "": upd(proc (t: JsonNode) = t["name"] = %v), "in")
      text "after"
      text_in(secs_text(t{"ms"}.get_int(1000)), "Timer time", proc (v: string) =
        let ms = parse_secs(v)
        if ms < 10: (say("A time in seconds, like 0.2 or 300."); redraw())
        else: upd(proc (t: JsonNode) = t["ms"] = %ms), "in secs")
      button(class = "x", title = "Delete this timer"):
        text "✕"
        proc onclick(ev: Event, n: VNode) =
          let name = t.name_of(id)
          edit(proc (d: JsonNode) = d.delete_timer(id))
          say("Deleted " & name & ".", undo)
    steps_editor(doc_steps_of("timer:" & id), "timer:" & id)

proc rig_steps_count(): string =
  ## How much the rig does on its own, in a few words.
  var n = 0
  for k in ["start", "touched", "power_changed"]: n += doc{k}.get_elems.len
  let hears = doc{"on_midi"}.get_elems.len
  let timers = doc.timers.len
  if n + hears + timers == 0: return "None yet"
  var parts: seq[string]
  if n > 0: parts.add $n & (if n == 1: " step" else: " steps")
  if hears > 0: parts.add $hears & " MIDI " & (if hears == 1: "listener" else: "listeners")
  if timers > 0: parts.add $timers & (if timers == 1: " timer" else: " timers")
  parts.join(", ")

proc rig_panel(): VNode =
  ## The rig's own steps: not a control's, so the pedal itself (its body in
  ## the drawing) opens them.
  buildHtml(tdiv(class = "form")):
    tdiv(class = "title"): text "Rig steps"
    hint("What the rig does on its own, not when a particular switch is pressed.")
    h4: text "When the pedal starts"
    hint("Steps run once at power-on: waking gear, a looper's resync. Not when the rig changes while it's running.")
    steps_editor(doc_steps_of("start"), "start")
    h4: text "When anything is touched"
    hint("Any switch pressed, the encoder turned or pushed, a pedal moved: after that switch's own steps. For a screensaver: stop it, start its timer again.")
    steps_editor(doc_steps_of("touched"), "touched")
    h4: text "When the power changes"
    hint("Plugged in or unplugged: the pedal on power (USB) or on its battery. Its steps can check which with If… (\"The pedal is on power\"). For a screensaver that sleeps on the battery: wake it, start its timer again.")
    steps_editor(doc_steps_of("power_changed"), "power_changed")
    h4: text "When it hears…"
    hint("MIDI coming in, from gear or a computer: a note, a CC or a program change. Its steps can use the number, value and channel heard.")
    for k, h in doc{"on_midi"}.get_elems: hears_block(k, h)
    tdiv: button_to("+ When it hears…", proc () = edit(proc (d: JsonNode) = discard d.add_hears()), "btn")
    h4: text "Timers"
    hint("A Start a timer step starts one; when its time is up it does its steps. Starting it again starts it over, so a timer that starts itself repeats. Stop a timer stops it.")
    for t in doc.timers: timer_block(t{"id"}.get_str)
    tdiv: button_to("+ Timer", proc () = edit(proc (d: JsonNode) = discard d.add_timer()), "btn")

proc settings_panel(): VNode =
  let d = doc{"display"}
  let switches = d{"switches"}.get_bool(true)
  let status = d{"status"}.get_str("always")
  let log_what = d{"log_midi"}.get_str("both")
  buildHtml(tdiv(class = "form")):
    tdiv(class = "title"): text "Pedal settings"
    if pedal_state == "connected" and pedal_rows.len > 0 and pedal_settings != nil:
      h4: text "On this pedal"
      hint("The pedal’s own: they stay with it whatever rig it has.")
      for r in pedal_rows: pedal_setting(r)
    hint("The palette and the screen go with this rig.")
    if has_screen():
      h4: text "Screen"
      label(class = "field"):
        input(`type` = "checkbox", checked = switches):
          proc onchange(ev: Event, v: VNode) =
            let x = ev.checked_of
            edit(proc (d: JsonNode) = d.display_of["switches"] = %x)
        text "Switches"
      hint("Each switch’s label, in its colour.")
      label(class = "field"):
        text "Status"
        choice(status, @[("always", "Always"), ("changes", "When something changes")], "Status", proc (v: string) =
          edit(proc (d: JsonNode) = d.display_of["status"] = %v))
      hint("At rest: the page, and the group the rig is in (if it shows on the pedal). Editing a knob and changing page always show; a knob moving shows briefly.")
      label(class = "field"):
        text "MIDI log"
        choice(log_what, @[("both", "Sent and received"), ("out", "Sent"), ("in", "Received"), ("none", "Off")],
               "MIDI log", proc (v: string) =
          edit(proc (d: JsonNode) = d.display_of["log_midi"] = %v))
    h4: text "Hold time"
    label(class = "field"):
      text "A switch is held after"
      text_in(secs_text(doc.hold_ms), "Hold time", proc (v: string) =
        let ms = parse_secs(v)
        if ms < 100 or ms > 10000: (say("A time in seconds, between 0.1 and 10."); redraw())
        else: edit(proc (d: JsonNode) = d.set_hold_ms(ms)), "in secs")
    hint("For a switch's When held steps and \"it's been held at least\". (Holding a switch to edit its knobs takes 2 s.)")
    h4: text "Rig steps"
    hint("What the rig does on its own: when the pedal starts, when anything is touched, when it hears MIDI, and its timers. " &
         rig_steps_count() & ".")
    tdiv: button_to("Open rig steps →", proc () = select("rig", "0"), "btn")
    h4: text "Lights"
    label(class = "field"):
      text "Unlit brightness"
      percent_in(doc.rig_unlit, "Unlit brightness", proc (v: int) =
        edit(proc (d: JsonNode) = d.set_rig_unlit(v)), lo = 0)
    hint("How bright a switch's colour is when it's off, unless the switch says.")
    h4: text "Palette"
    hint("The colours the lights use, by number. Each light sets how bright.")
    tdiv(class = "palette"):
      for n in 1 .. doc.colours: colour_row(n)
    tdiv(class = "adds"):
      button_to("+ Colour", proc () =
        edit(proc (d: JsonNode) = discard d.add_colour()))
      button(class = "btn", disabled = doc.colours <= 1 or doc.colour_used(doc.colours)):
        text "Remove colour " & $doc.colours
        proc onclick(ev: Event, v: VNode) = edit(proc (d: JsonNode) = discard d.remove_last_colour())
      if doc{"palette"} != nil:
        button_to("Back to the default", proc () =
          edit(proc (d: JsonNode) = d.reset_palette))

proc detail_panel(): VNode =
  if sel.t == "":
    return buildHtml(tdiv(class = "intro")):
      p:
        bold: text "Pick something on the left"
        text " to see how it works and change it."
      p: text "The left is what you have: groups, gear and the pedal. Everything about what they do lives here."
  case sel.t
  of "switch": switch_panel(parse_int(sel.id))
  of "gear": gear_panel(sel.id)
  of "group": group_panel(sel.id)
  of "memory": memory_panel(sel.id)
  of "exp": exp_panel(parse_int(sel.id))
  of "enc": enc_panel()
  of "page": page_panel(sel.id)
  of "rig": rig_panel()
  else: settings_panel()

proc right(): VNode =
  buildHtml(aside(class = "right")):
    tdiv(class = "rhead"):
      crumbs()
      span(class = "grow")
      tdiv(class = if playing: "seg play" else: "seg"):
        button(class = if playing: "" else: "on"):
          text "Edit"
          proc onclick(ev: Event, v: VNode) =
            if playing: playing = false
        button(class = if playing: "on" else: "", `data-v` = "play", disabled = up.error != "",
               title = if up.error != "": "Fix the problems first" else: "Play the pedal"):
          text "Play"
          proc onclick(ev: Event, v: VNode) =
            if not playing:
              playing = true
              picking = nil
              group_edit = ""
              open_menu = ""
      pedal_controls()
    banner()
    if sim_closed: sim_bar()
    sim_strip()
    tdiv(class = "rbody"):
      if playing: p(class = "ro"): text "Read-only while playing. Switch to Edit to change it."
      fieldset(disabled = playing):
        detail_panel()

proc render(): VNode =
  steppers.set_len 0
  drag_lists.set_len 0
  valid_sel()
  buildHtml(tdiv(class = if playing: "app play" else: "app edit")):
    left()
    right()
    if sync_open: sync_view()
    if fw_dlg != nil: firmware_view()
    if notice != "":
      tdiv(class = "notice", role = "status"):
        span: text notice
        if notice_act != nil:
          button_to("Undo", proc () =
            let act = notice_act
            notice = ""
            notice_act = nil
            act(), "btn link")

proc follow_on_sim() =
  ## Editing, the simulated pedal shows the selected control's own screen, and
  ## plays as ever; touched, it goes home (still kept out of setup, whose edits
  ## wouldn't reach the rig) until something else is selected. Playing, it's
  ## the pedal as ever.
  if sim == nil: return
  let want = if playing: "play" else: "edit:" & sel.t & ":" & sel.id
  if want == sim_showing or want == sim_touched: return
  let was = sim_showing
  sim_showing = want
  sim_touched = ""
  if playing:
    sim.link_release()
    if sim == pedal: sim.link_mode("playing")
    return
  if sim == pedal:                # a real pedal edits: inputs come to the editor, not acted on
    if was == "" or was == "play": sim.link_mode("editing")
  elif was == "": sim.link_mode("playing")
  case sel.t
  of "switch": sim.link_show("control", "switch", parse_int(sel.id) - 1)
  of "exp": sim.link_show("control", "expression", parse_int(sel.id) - 1)
  of "enc": sim.link_show("control", "encoder", 0)
  of "settings": sim.link_show("display", "switch", 0)
  else: sim.link_release()

proc after_render() =
  follow_on_sim()
  if sim_repaint and sim != nil and has_element("screen"):   # shown again: a new, blank canvas
    paint(sim_image, "screen")
    sim_repaint = false
  # Somewhere new starts at the top; going back returns to where it was left.
  let place = sel.t & ":" & sel.id & "@" & cur_page()
  if place != shown_place:
    set_panel_scroll(max(back_scroll, 0))
    shown_place = place
  back_scroll = -1
  var pairs: seq[cstring]
  if sel.t != "" and picking == nil and group_edit == "":
    let me = "#left [data-t=\"" & sel.t & "\"][data-id=\"" & sel.id & "\"]"
    for (t, id) in links(sel):
      let other = "#left [data-t=\"" & t & "\"][data-id=\"" & id & "\"]"
      if is_control(sel.t):
        pairs.add cstring(me)
        pairs.add cstring(other)
      elif is_control(t):
        pairs.add cstring(other)
        pairs.add cstring(me)
  draw_lines(pairs)

# --- start ------------------------------------------------------------------------------------------

proc start() =
  sim_closed = $storage_get(SimHiddenKey) != "0"
  dev = dev_flag()
  start_rigs()
  if have_pedal_js() and $pedal_unavailable() == "" and $storage_get("icapn-pedal-id") != "":
    midi_allowed(proc (ok: bool) = (if ok: connect_now(false)))
  listen_storage(proc (key: cstring) = storage_changed($key))
  # Play: switches, the jacks' switches, the push and the encoder's buttons are pressed
  # while held, wherever the pointer goes before it's let go.
  listen("pointerdown", proc (ev: Event) =
    # Editing, the drawing's switches and jacks select; the screen's buttons play.
    if playing:
      let sw = ev.closest_data("#left .sw", "id")
      if sw != "": press(parse_int($sw), true)
      let toe_j = ev.closest_data("[data-toe]", "toe")
      if toe_j != "": toe(parse_int($toe_j), true)
    if ev.closest_data("[data-push]", "push") != "": push(true)
    let dir = ev.closest_data("[data-turn]", "turn")
    if dir != "": turn(parse_int($dir)))
  listen("pointerup", proc (ev: Event) =
    for i in 1 .. Switches:
      if sw_down[i - 1]: press(i, false)
    for j in 1 .. Pedals:
      if toe_down[j - 1]: toe(j, false)
    if push_down: push(false))
  listen("input", proc (ev: Event) =
    let j = ev.closest_data("#left [data-exp]", "exp")
    if j == "": return
    let v = parse_int($ev.value_of)
    exp_pos[parse_int($j) - 1] = v
    if sim != nil: sim.set_expression(parse_int($j) - 1, v / 127)
    redraw())
  listen("wheel", proc (ev: Event) =
    if playing and ev.inside(".encctl"):
      ev.prevent_default()
      turn(if ev.delta_y > 0: -1 else: 1))
  listen("keydown", proc (ev: Event) =
    let k = $ev.key_of
    if k == "Escape":
      if drag.on: drag_cancel()
      elif picking != nil: picking = nil
      elif group_edit != "": group_edit = ""
      elif open_menu != "": open_menu = ""
      else: return
      redraw()
      return
    if ev.in_field: return
    if ev.mod_z:
      ev.prevent_default()
      if playing: return
      if ev.shift: redo() else: undo()
      redraw()
      return
    if k.len == 1 and k[0] in Digits and not ev.repeated:
      press((parse_int(k) + 9) mod 10 + 1, true))
  listen("keyup", proc (ev: Event) =
    let k = $ev.key_of
    if k.len == 1 and k[0] in Digits and not ev.in_field: press((parse_int(k) + 9) mod 10 + 1, false))
  listen("pointerdown", drag_down)
  listen("pointermove", drag_moved)
  listen("pointerup", drag_up)
  listen("pointercancel", proc (ev: Event) =
    drag_cancel()
    redraw())
  listen("touchmove", proc (ev: Event) =
    if drag.on: ev.prevent_default())         # the page doesn't scroll under a drag
  listen("contextmenu", proc (ev: Event) =
    if drag.armed and drag.touch: ev.prevent_default())
  listen_capture("click", proc (ev: Event) =
    if drag_swallow:
      drag_swallow = false
      ev.swallow)
  listen("pointerdown", step_start)
  listen("pointerup", proc (ev: Event) = step_end())
  listen("pointercancel", proc (ev: Event) = step_end())
  listen("blur", proc (ev: Event) = step_end())
  listen("mousedown", proc (ev: Event) =
    if open_menu != "" and not ev.inside(".menuwrap"):
      open_menu = ""
      redraw())
  listen("resize", proc (ev: Event) = after_render())
  raf(sim_frame)
  setRenderer(render, "root", after_render)

start()
