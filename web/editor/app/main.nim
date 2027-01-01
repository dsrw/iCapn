## The editor, in Nim with Karax (the layout of its prototype, since removed). The left
## is what you have and where you pick things: groups, gear, the pedal and
## its pages. The right is how the selected thing works, under the pedal's
## own screen. Every edit goes through `model` and can be undone; after each
## one it goes to the pedal (the simulator, the real firmware in
## sim/web/sim.bundle.js, or a real one connected) as an upload, which keeps
## its state: the pedal is always live, always playing. A click on one of the
## drawing's switches presses it (Play, `click_use`), or with the picker on
## (Select) selects it; in Play a click on a group applies it and on gear flips it,
## and the left shows only what's live (`quiet`).
##
##   nim js -d:release --path:web/vendor/karax -o:web/editor/app/app.js web/editor/app/main.nim

import std/[json, strutils, tables, sequtils, math, sets]
from std/unicode import rune_len
import karax/[karax, karaxdsl, vdom, kdom]
import ./[model, check, connect, gear_picker, gear_change, screen]
from ../../../src/icaptain/rules/document import standard_switch
from ../../../src/icaptain/rules/program import PAD_REFRESH_DEFAULT, MAX_PAD_REFRESH
from ../../../src/icaptain/rules/knob_edit import KnobLayout, KnobRole, role, knob_rgb, EDIT_KNOBS_MAX
from ../../../src/icaptain/models/palette import FULL_LEVEL, rgb_color, to_hex
from ../../../src/icaptain/rig import blob_fingerprint
from ../../../src/icaptain/jack_input import valid_calibration
from ../../../src/icaptain/models/controls import JACK_FULL
from ../../../src/icaptain/controllers import MINILAB_HEADER, MINILAB_PAD_IDS
from ../../../src/icaptain/pad import PAD_PALETTE, PAD_LEVELS, PULSE_FIRST, BLINK_FIRST, pad_color, pad_index,
  pad_behavior

const
  RIGS_KEY = "icapn-rigs"           ## {"current": id, "order": [ids, last opened first]}
  RIG_KEY = "icapn-rig:"            ## & id: a rig
  CHIPS_KEY = "icapn-chips:"        ## & rig id: its gear whose chips are opened, "id,id"
  FOLDED_KEY = "icapn-folded:"      ## & rig id: its drawings folded to their headings, "pedal,id"
  SHORT_TAB_KEY = "icapn-short-tab"  ## a short window's section of the left, kept
  THRU_KEY = "icapn-thru"           ## {port name: passed to and from the pedal or not}, where not the default
  EXAMPLE_DOCS = [  ## (id, name: the document's own, which it opens as; what it shows; the document)
    ("band-rig", "Band rig", "three pages", static_read("../../../dsl/examples/band-rig.json")),
    ("clovis-comet", "Clovis Comet", "", static_read("../../../dsl/examples/clovis-comet.json")),
    ("demo-pedal", "Helix demo", "", static_read("../../../dsl/examples/demo-pedal.json")),
    ("snapshot-groups", "Snapshot groups", "songs as groups", static_read("../../../dsl/examples/snapshot-groups.json")),
    ("loop-modes", "Loop modes", "if and else if", static_read("../../../dsl/examples/loop-modes.json"))]
  PEDAL_OFF_KEY = "icapn-pedal-off" ## "1": Disconnect was pressed, so loading doesn't connect
  LAB_POPUP_MS = 2000               ## a MiniLab's popup shows about this long, then its text (CONTROLLERS.md)
  CAPN = "Cap'n"                    ## the pedal's section and its panel (whatever the device: App's too)

# --- browser bits ------------------------------------------------------------------------

const
  UNDO_ICON = """<svg viewBox="0 0 24 24" width="16" height="16" aria-hidden="true"><path d="M9 14 4 9l5-5"/><path d="M4 9h10.5a5.5 5.5 0 0 1 0 11H11"/></svg>"""
  PICK_ICON = """<svg viewBox="-1.5 1.5 24 24" width="16" height="16" overflow="visible" aria-hidden="true"><path d="M4.04 4.69a.5.5 0 0 1 .65-.65l16 6.5a.5.5 0 0 1-.06.95l-6.13 1.58a2 2 0 0 0-1.43 1.43l-1.58 6.13a.5.5 0 0 1-.95.06z"/></svg>"""  ## the picker (Select): an arrow, as the pointer it makes (a little right, and up a pixel: where it looks centered)
  HAND_ICON = """<svg viewBox="0 0 24 24" width="16" height="16" aria-hidden="true"><path d="M22 14a8 8 0 0 1-8 8"/><path d="M18 11v-1a2 2 0 0 0-4 0"/><path d="M14 10V9a2 2 0 0 0-4 0v1"/><path d="M10 9.5V4a2 2 0 0 0-4 0v10"/><path d="M18 11a2 2 0 1 1 4 0v3a8 8 0 0 1-8 8h-2c-2.8 0-4.5-.86-6-2.3l-3.6-3.6a2 2 0 0 1 2.8-2.8L7 15"/></svg>"""  ## Play: a hand, as the pointer it makes
  PANEL_ICON = """<svg viewBox="0 0 24 24" width="16" height="16" aria-hidden="true"><rect x="3" y="4" width="18" height="16" rx="2"/><path d="M15 4v16"/></svg>"""   ## the panel (a narrow window: over the pedal), shown or hidden
  REDO_ICON = """<svg viewBox="0 0 24 24" width="16" height="16" aria-hidden="true"><path d="m15 14 5-5-5-5"/><path d="M20 9H9.5a5.5 5.5 0 0 0 0 11H13"/></svg>"""
  TURN_DOWN_ICON = """<svg viewBox="0 0 24 24" width="16" height="16" aria-hidden="true"><path d="M5.0 12.5A7 7 0 1 0 10.5 6.2" fill="none" stroke="currentColor" stroke-width="2.4"/><path d="M11.4 10.1L5.2 7.3L9.7 2.2Z" fill="currentColor"/></svg>""" ## ↺: knob editing's arrow that turns the value down, drawn as the pedal's
  SETTINGS_ICON = """<svg viewBox="0 0 24 24" width="16" height="16" aria-hidden="true" fill="none" stroke="currentColor" stroke-width="2" stroke-linejoin="round"><path d="M19.2 10.2L21.9 10.5L21.9 13.5L19.2 13.8L18.3 15.8L20 17.9L17.9 20L15.8 18.3L13.8 19.2L13.5 21.9L10.5 21.9L10.2 19.2L8.2 18.3L6.1 20L4 17.9L5.7 15.8L4.8 13.8L2.1 13.5L2.1 10.5L4.8 10.2L5.7 8.2L4 6.1L6.1 4L8.2 5.7L10.2 4.8L10.5 2.1L13.5 2.1L13.8 4.8L15.8 5.7L17.9 4L20 6.1L18.3 8.2Z"/><circle cx="12" cy="12" r="3"/></svg>"""   ## the pedal's setup: a gear
  BACK_ICON = """<svg viewBox="0 0 24 24" width="16" height="16" aria-hidden="true" fill="none" stroke="currentColor" stroke-width="2.4" stroke-linecap="round" stroke-linejoin="round"><path d="M11 18l-6-6 6-6"/><path d="M5 12h14"/></svg>"""   ## ...and back out of it
  TURN_UP_ICON = """<svg viewBox="0 0 24 24" width="16" height="16" aria-hidden="true"><path d="M19.0 12.5A7 7 0 1 1 13.5 6.2" fill="none" stroke="currentColor" stroke-width="2.4"/><path d="M12.6 10.1L18.8 7.3L14.3 2.2Z" fill="currentColor"/></svg>"""   ## ↻: ... and up

proc storage_get(key: cstring): cstring {.importjs: "icapStore.get(#)".}
  ## What the editor keeps (native.js: this page's storage; in the app and the plugin, rigs are
  ## the app's files: apple/README.md, "Rigs").
proc storage_set(key, value: cstring) {.importjs: "icapStore.set(#, #)".}
proc listen_storage(cb: proc (key: cstring)) {.importjs: "window.addEventListener('storage', (e) => #(e.key || ''))".}
proc panel_scroll(): int {.importjs: "((e) => e ? Math.round(e.scrollTop) : 0)(icapQ('.rbody'))".}
proc set_panel_scroll(y: int) {.importjs: "((y) => { const e = icapQ('.rbody'); if (e) e.scrollTop = y; })(#)".}
proc storage_drop(key: cstring) {.importjs: "icapStore.drop(#)".}
proc fresh_id(): cstring {.importjs: "(() => (crypto.randomUUID ? crypto.randomUUID() : String(Math.random()).slice(2) + Date.now().toString(36)).replace(/-/g, '').slice(0, 16))()".}
proc set_timeout(cb: proc (), ms: int): int {.importjs: "setTimeout(#, #)".}
proc clear_timeout(t: int) {.importjs: "clearTimeout(#)".}
proc listen(kind: cstring, cb: proc (ev: Event)) {.importjs: "icapListen(#, #, {passive: false})".}
  ## (On this window, and the panel's in the app: native.js.)
proc mouse_focus(on: bool) {.importjs: "((on) => icapForDocs((d) => d.documentElement.classList.toggle('mouse', on)))(#)".}
  ## Focus a click left (a switch is a button) gets no ring, though a key pressed after it
  ## (V, a digit) makes it keyboard focus to the browser; Tab brings the rings back.
proc narrow(): bool {.importjs: "icapNarrow()".}
proc short_window(): bool {.importjs: "icapShort()".}
proc fit_short(on: bool) {.importjs: "icapFitShort(#)".}
proc focus_picked(key: cstring) {.importjs: "icapFocusPicked(#)".}
proc clamp_menus() {.importjs: "icapClampMenus()".}
proc bar_rows() {.importjs: "icapBarRows()".}
proc native_app(): bool {.importjs: "(!!window.icapNative)".}
proc in_plugin(): bool {.importjs: "(!!window.icapPlugin)".}   ## the "iCap'n" plugin's window (apple/PLUGIN.md)
  ## The panel's over the pedal (a narrow window; in the app, a sheet: native.js).
  ## A window too narrow for the panel beside the pedal (app.css): it opens over it.
proc key_of(ev: Event): cstring {.importjs: "#.key".}
proc repeated(ev: Event): bool {.importjs: "#.repeat".}
proc mod_z(ev: Event): bool {.importjs: "((e) => (e.metaKey || e.ctrlKey) && e.key.toLowerCase() === 'z')(#)".}
proc shift(ev: Event): bool {.importjs: "#.shiftKey".}
proc meta_key(ev: Event): bool {.importjs: "!!#.metaKey".}
proc ctrl_key(ev: Event): bool {.importjs: "!!#.ctrlKey".}
proc alt_key(ev: Event): bool {.importjs: "!!#.altKey".}
proc on_mac(): bool {.importjs: "(() => { const n = navigator; return /mac|iphone|ipad|ipod/i.test((n.userAgentData && n.userAgentData.platform) || n.platform || ''); })()".}
  ## (On a Mac, Ctrl-click is a right-click: ⌘ selects there; Ctrl elsewhere.)
  ## A phone or tablet (no mouse to hover with): taps play there, by default.
proc text_focused(): bool {.importjs: "(() => { const e = icapActive(); return !!(e && e.matches && e.matches('textarea, select, [contenteditable], input:not([type=range]):not([type=checkbox]):not([type=radio]):not([type=button])')); })()".}
proc in_field(ev: Event): bool {.importjs: "((e) => !!(e.target && e.target.closest && e.target.closest('input, select, textarea')))(#)".}
proc blur_target(ev: Event) {.importjs: "#.target.blur()".}
proc checked_of(ev: Event): bool {.importjs: "#.target.checked".}
proc value_of(ev: Event): cstring {.importjs: "#.target.value".}
proc delta_y(ev: Event): float {.importjs: "((e) => e.deltaY * ([1, 16, 400][e.deltaMode] || 1))(#)".}
  ## (In px: a wheel in lines or pages, as about that many px.)
proc closest_data(ev: Event, sel, key: cstring): cstring {.
  importjs: "((e, s, k) => { const x = e.target && e.target.closest && e.target.closest(s); return x ? (x.dataset[k] || '') : ''; })(#, #, #)".}
proc inside(ev: Event, sel: cstring): bool {.importjs: "((e, s) => !!(e.target && e.target.closest && e.target.closest(s)))(#, #)".}
proc url_example(): cstring {.importjs: """(() => { try { const p = new URLSearchParams(location.search);
  return p.has('example') ? (p.get('example') || '*') : ''; } catch (e) { return ''; } })()""".}
  ## `?example` (the first example) or `?example=<id>`: a first launch opens that example, not an
  ## empty rig (the editor's tests start from the band rig so).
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
  svg.setAttribute('width', 0); svg.setAttribute('height', 0);    // (not its own size from before: what's under it)
  svg.setAttribute('width', left.clientWidth); svg.setAttribute('height', left.scrollHeight);   // (as wide as it shows: WebKit's
  // scrollWidth counts the bands, edge to edge, and the padding again, and the lines' width would widen it)
  const r0 = left.getBoundingClientRect();
  const box = (e) => { const r = e.getBoundingClientRect(); return {x: r.left - r0.left + left.scrollLeft, y: r.top - r0.top + left.scrollTop, w: r.width, h: r.height}; };
  let out = '';
  for (let k = 0; k + 1 < ps.length; k += 2) {
    const a = document.querySelector(ps[k]), b = document.querySelector(ps[k + 1]);
    if (!a || !b) continue;
    // From the side of each facing the other (above or below; beside, when they're further apart
    // that way), at the point of that side nearest the other (kept to its middle half).
    const A = box(a), B = box(b);
    const gapY = Math.max(B.y - (A.y + A.h), A.y - (B.y + B.h)), gapX = Math.max(B.x - (A.x + A.w), A.x - (B.x + B.w));
    const near = (c, lo, len) => Math.min(Math.max(c, lo + len / 4), lo + len * 3 / 4);
    let x1, y1, x2, y2, n;
    if (gapY >= gapX) {
      const up = B.y + B.h / 2 < A.y + A.h / 2;
      x1 = near(B.x + B.w / 2, A.x, A.w); y1 = up ? A.y : A.y + A.h;
      x2 = near(A.x + A.w / 2, B.x, B.w); y2 = up ? B.y + B.h : B.y;
      n = [0, up ? -1 : 1];
    } else {
      const lt = B.x + B.w / 2 < A.x + A.w / 2;
      x1 = lt ? A.x : A.x + A.w; y1 = near(B.y + B.h / 2, A.y, A.h);
      x2 = lt ? B.x + B.w : B.x; y2 = near(A.y + A.h / 2, B.y, B.h);
      n = [lt ? -1 : 1, 0];
    }
    const d = Math.max(30, Math.abs(n[0] ? x2 - x1 : y2 - y1) / 2);
    out += '<path d="M' + x1 + ',' + y1 + ' C' + (x1 + n[0] * d) + ',' + (y1 + n[1] * d) + ' ' + (x2 - n[0] * d) + ',' + (y2 - n[1] * d) +
           ' ' + x2 + ',' + y2 + '"/><circle cx="' + x2 + '" cy="' + y2 + '" r="3"/>';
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

# --- the simulator: the firmware's own code on the host engine (sim/web/sim.bundle.js; ?engine=nemu:
# the real firmware image in an emulated RP2040), its engine fetched as the page loads -----------

type
  JsSim = ref object of RootObj
  JsImage = ref object of RootObj

proc have_sim(): bool {.importjs: "(typeof IcapSim !== 'undefined' && typeof IcapSimLoader !== 'undefined')".}
proc sim_loaded(): bool {.importjs: "IcapSimLoader.loaded()".}
proc load_sim(done: proc (error: cstring)) {.
  importjs: "((d) => IcapSimLoader.load().then(() => d(''), (e) => d(String((e && e.message) || e))))(#)".}
  ## The page's engine (and, for the emulator, the firmware it boots), fetched.
proc new_sim(image: JsImage, on_leds: proc (cols: seq[cstring]), program: seq[int], config: seq[int], board: cstring): JsSim {.
  importjs: "new IcapSim({imageData: #, onLeds: (c) => #(c), store: {program: new Uint8Array(#), config: new Uint8Array(#)}, board: # || undefined})".}
proc start(s: JsSim) {.importjs: "#.start()".}
proc boot_fast(s: JsSim) {.importjs: "#.bootFast()".}
proc halt(s: JsSim) {.importjs: "#.stop()".}
proc switch_down(s: JsSim, i: int) {.importjs: "#.switchDown(#)".}
proc switch_up(s: JsSim, i: int) {.importjs: "#.switchUp(#)".}
proc encoder_down(s: JsSim) {.importjs: "#.encoderDown()".}
proc encoder_up(s: JsSim) {.importjs: "#.encoderUp()".}
proc encoder_hold(s: JsSim) {.importjs: "#.encoderHold()".}
  ## What holding the push does, at once (SysEx INPUT 5): home, setup; elsewhere, back.
proc encoder_turn(s: JsSim, dir, steps: int) {.importjs: "#.encoderTurn(#, #)".}
proc set_expression(s: JsSim, j: int, f: float) {.importjs: "#.setExpression(#, #)".}
proc lcd_dirty(s: JsSim): bool {.importjs: "#.lcd.dirty".}
proc clear_dirty(s: JsSim) {.importjs: "#.lcd.dirty = false".}
proc take_midi(s: JsSim): seq[int] {.importjs: "#.takeMidi()".}
proc send_midi(s: JsSim, bytes: seq[int]): bool {.importjs: "#.sendMidi(#)".}
proc link_show(s: JsSim, screen, kind: cstring, index: int) {.
  importjs: "((s, sc, k, i) => s.link && s.link.showScreen({screen: sc, kind: k, index: i}).catch((e) => s.onError && s.onError(e)))(#, #, #, #)".}
proc link_release(s: JsSim) {.importjs: "((s) => s.link && s.link.releaseScreen().catch((e) => s.onError && s.onError(e)))(#)".}
proc link_do(s: JsSim, toggle: bool, id: cstring, done: proc (ok: bool)) {.
  importjs: "((s, t, id, d) => { const l = s.link, f = l && (t ? l.toggleGear : l.applyGroup); if (!f) return d(false); f.call(l, id).then(() => d(true), () => d(false)); })(#, #, #, #)".}
  ## Apply group `id`, or flip on/off memory `id` (SysEx DO); false: refused (none such there yet), or it's gone.
proc link_set_page(s: JsSim, k: int, done: proc (ok: bool)) {.
  importjs: "((s, k, d) => s.link && s.link.setPage ? s.link.setPage(k).then(() => d(true), () => d(false)) : d(false))(#, #, #)".}
  ## The pedal to page `k` (SysEx PAGE); false: refused (no such page there yet), or it's gone.
proc now_ms(): float {.importjs: "Date.now()".}
proc link_send_midi(s: JsSim, msgs: seq[seq[int]]) {.
  importjs: "((s, m) => s.link && s.link.sendMidi(m, 'both').catch((e) => s.onError && s.onError(e)))(#, #)".}
proc link_full_brightness(s: JsSim) {.
  importjs: "((s) => s.link && s.link.writeSettings({brightness: 100}).catch(() => {}))(#)".}
proc link_mode(s: JsSim, mode: cstring) {.importjs: "((s, m) => s.link && s.link.setMode(m).catch((e) => s.onError && s.onError(e)))(#, #)".}
proc link_subscribe(s: JsSim, cb: proc (kind: cstring, index, value: int)) {.
  importjs: "((s, cb) => s.link && s.link.subscribe((e) => cb(e.type, e.type === 'page' ? (e.page ?? -1) : (e.index ?? -1), e.type === 'switch' || e.type === 'push' ? +!!e.down + (e.driven ? 2 : 0) : e.type === 'config' ? (e.rig ? 1 : 0) + (e.settings ? 2 : 0) : e.type === 'jack' ? (e.position ?? 0) : e.type === 'midi' ? (e.dir === 'in' ? (e.bytes[0] << 16) | (e.bytes[1] << 8) | (e.bytes[2] ?? 0) : -1) : (e.value ?? 0))).catch(() => {}))(#, #)".}
  ## (A switch's or the push's value: bit 0 down, bit 1 driven by an editor.)
proc upload(s: JsSim, program: seq[int], config: seq[int], done: proc (status: int)) {.
  importjs: "((s, p, c, d) => s.upload({program: new Uint8Array(p), config: new Uint8Array(c)}).then((r) => d(r.ok ? 1 : r.busy ? 2 : 0), () => d(0)))(#, #, #, #)".}
  ## `status`: 1 taken, 2 someone's using its menus (send it again later), 0 failed
proc new_image(): JsImage {.importjs: "document.createElement('canvas').getContext('2d').createImageData(240, 240)".}
  ## The pedal's screen, 240 x 240, that the simulator (or a connected pedal's mirror) draws
  ## into; every canvas showing it (`canvas.lcd`: the drawing's, the Pedal panel's) is painted from it.
proc has_element(id: cstring): bool {.importjs: "(icapById(#) != null)".}
proc paint_screens(img: JsImage, all: bool, filter: cstring) {.
  importjs: "((i, a, f) => { if (!i) return; for (const c of icapQAll('canvas.lcd')) { if (a || c.__icapImg !== i) { c.getContext('2d').putImageData(i, 0, 0); c.__icapImg = i; } if (c.style.filter !== f) c.style.filter = f; } })(#, #, #)".}
  ## The screen into each canvas showing it: all of them (`all`: it changed), else those not yet
  ## painted (just drawn); dimmed as a connected pedal's backlight is (`filter`).
proc clear_screens() {.
  importjs: "icapQAll('canvas.lcd').forEach((c) => { c.getContext('2d').clearRect(0, 0, 240, 240); c.__icapImg = null; })".}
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
proc thru_ports_of(p: JsSim): cstring {.importjs: "((p) => JSON.stringify(p.thruPorts ? p.thruPorts() : []))(#)".}
proc set_thru(p: JsSim, names: seq[cstring]) {.importjs: "((p, n) => p.setThru && p.setThru(n))(#, #)".}
proc new_local_midi(on_message: proc (bytes: seq[int]), on_change: proc ()): JsSim {.
  importjs: "new IcapPedal.LocalMidi({onMessage: (b) => #(b), onChange: () => #()})".}
  ## The devices on this computer for the simulator, with no pedal connected (pedal.js: `LocalMidi`):
  ## `check` never asks; `allow` does (a button).
proc local_check(m: JsSim) {.importjs: "#.check()".}
proc local_allow(m: JsSim) {.importjs: "#.allow()".}
proc local_state(m: JsSim): cstring {.importjs: "#.state".}
proc local_reason(m: JsSim): cstring {.importjs: "#.reason".}
proc local_send(m: JsSim, bytes: seq[int]) {.importjs: "#.send(#)".}
proc set_interval(cb: proc (), ms: int): int {.importjs: "setInterval(#, #)".}
proc has_mirror(p: JsSim): bool {.importjs: "!!#.hasScreen".}
proc screen_filter(p: JsSim): cstring {.importjs: "((p) => p.screenFilter ? p.screenFilter() : '')(#)".}
proc pedal_home_of(p: JsSim): bool {.importjs: "(#.home !== false)".}
  ## A real pedal's screen is home, as its stream last said (not yet said: home).
  ## A pedal whose screen the editor shows live (its mirror: MIRROR.md).
proc attach_screen(p: JsSim, img: JsImage, id: cstring) {.importjs: "#.attachScreen(#, #)".}
proc read_rig(p: JsSim, done: proc (config, program: seq[int], ok: bool)) {.
  importjs: "((p, d) => (p.readRig ? p.readRig() : Promise.all([p.link.readConfig(), p.link.readRules()]).then(([config, program]) => ({config, program}))).then((r) => d(Array.from(r.config), Array.from(r.program || []), true), () => d([], [], false)))(#, #)".}
  ## What a pedal (or the simulator) holds: its config blob and its program.

proc byte_list(s: string): seq[int] =
  ## A config blob (binary) as the bytes JS takes.
  for ch in s: result.add ord(ch)

proc blob_of(b: seq[int]): string =
  for x in b: result.add char(x and 0xFF)
proc read_settings(p: JsSim, done: proc (json: cstring)) {.
  importjs: "((p, d) => p.link.readSettings().then((s) => d(JSON.stringify(s)), () => d('')))(#, #)".}
proc write_setting(p: JsSim, key: cstring, v: int) {.
  importjs: "((p, k, v) => p.link.writeSettings({[k]: v}).catch((e) => p.onError(e)))(#, #, #)".}
proc pedal_firmware(p: JsSim): cstring {.importjs: "((p) => JSON.stringify(p.firmware || {}))(#)".}
proc carried_firmware(): cstring {.
  importjs: "(() => { try { const f = IcapFirmware.get(); return JSON.stringify({version: f.version, build: f.build}); } catch (e) { return '{}'; } })()".}
  ## (Its description: fetched as a pedal connects.)
proc download_firmware(failed: proc (words: cstring)) {.
  importjs: "((no) => IcapFirmware.load().then((f) => Promise.resolve(f.uf2()).then((u) => { const a = document.createElement('a'); a.href = URL.createObjectURL(new Blob([u], {type: 'application/octet-stream'})); a.download = 'icaptain-' + f.version + '-' + f.build + '.uf2'; document.body.appendChild(a); a.click(); a.remove(); setTimeout(() => URL.revokeObjectURL(a.href), 10000); })).catch((e) => no(String((e && e.message) || e))))(#)".}
  ## The carried firmware as a uf2, to flash by hand (fetched, then saved).
proc update_pedal(p: JsSim, progress: proc (done, total: int), finished: proc (ok: bool, words: cstring)) {.
  importjs: "((p, pr, d) => p.update({onProgress: (a, b) => pr(a, b)}).then((r) => d(!!r.ok, r.error || ''), (e) => d(false, String((e && e.message) || e))))(#, #, #)".}
proc keeps_rigs(p: JsSim): bool {.
  importjs: "((p) => !!(p.info && p.info.savedRigs) && !(window.icapPlugin && p.info.firmware && p.info.firmware.build === '00000000'))(#)".}
  ## It keeps rigs of its own (Setup > Rig > Save rig; SYSEX.md, "Saved rigs"). (The plugin's
  ## own engine keeps none of yours, apple/PLUGIN.md: its rigs are the app's files.)
proc saved_rigs_of(p: JsSim, done: proc (json: cstring)) {.
  importjs: "((p, d) => p.link.savedRigs().then((r) => d(JSON.stringify(r)), () => d('')))(#, #)".}
proc read_saved_rig(p: JsSim, serial: int, done: proc (config, program: seq[int], ok: bool)) {.
  importjs: "((p, s, d) => p.link.readSavedRig(s).then((r) => d(Array.from(r.config), Array.from(r.program), true), () => d([], [], false)))(#, #, #)".}
proc save_rig_on(p: JsSim, program, config: seq[int], replace: int, done: proc (code: int)) {.
  importjs: "((p, pr, c, r, d) => p.link.saveRig({config: Uint8Array.from(c), program: Uint8Array.from(pr)}, {replace: r}).then(() => d(0), (e) => d((e && e.code) || -1)))(#, #, #, #, #)".}
  ## Kept on the pedal under its name, over its saved rigs of that name or id and `replace`
  ## (0: none) (0: done; 12: no room; else it failed).
proc delete_saved_rig(p: JsSim, serial: int, done: proc (ok: bool)) {.
  importjs: "((p, s, d) => p.link.deleteSavedRig(s).then(() => d(true), () => d(false)))(#, #, #)".}
proc midi_allowed(done: proc (ok: bool)) {.
  importjs: "((d) => { try { navigator.permissions.query({name: 'midi', sysex: true}).then((r) => d(r.state === 'granted'), () => d(false)); } catch (e) { d(false); } })(#)".}

# --- state ----------------------------------------------------------------------------------

type
  LabScreen = object
    ## A MiniLab 3's screen as the pedal left it: two lines, and a popup's bar
    ## (0..127; -1: plain text). Nothing sent: `sent` false (its screen dark).
    sent: bool
    l1, l2: string
    bar: int
    knob: bool                    ## a knob's popup (a dial beside its lines), not a fader's or a pad's (a gauge)

  Sel = object
    t, id: string     ## t: "" | "gear" | "group" | "switch" | "exp" | "enc" | "pad" | "page" | "settings" | "rig"
                      ## (a pad the pedal plays: id "gear/pad")
    scroll: int       ## in the history: where the panel was scrolled when it was left

  Pick = ref object
    ## The right panel asking for something on the left.
    key, prompt: string
    want: Want
    current: seq[(string, string)]
    many: bool
    no_memory: bool   ## gear that sends: not the Pedal
    use: PartUse      ## which of its parts: any, those a step sets, or its own
    part: string      ## the part it has now ("": any of the gear's): a switch acting on it is "now"
    done: proc (t, id: string)
    part_done: proc (gid, pid: string)
      ## gear's part at once, picked on the pedal drawing (nil: the picker
      ## takes only gear, or a group)
    ctl_ok: proc (t, id: string): string
      ## a control on the drawing itself (one to mirror: CONTROLLERS.md): why one can't
      ## be picked ("": it can); nil: gear or a group
    src_ctl: proc (t, id: string): string
      ## State: gear with a toggle or a list, a group, or a control (this says why one
      ## can't be: "" it can); nil: any other pick

var
  doc: JsonNode
  past, future: seq[JsonNode]
  sel: Sel
  hist: seq[Sel]
  shown_place: string           ## what the panel showed last render (selection and page)
  back_scroll = -1              ## going back: where to scroll the panel to (else the top)
  page = ""                 ## the page shown: the pedal's
  page_going = ""           ## a page the pedal was asked to go to, not yet answered ("": none)
  click_use = CLICK_EDIT    ## what a click on a switch does: Select at every load
  mac = false               ## on a Mac: ⌘ selects (Ctrl-click is a right-click there)
  picking: Pick
  bind_was = ""             ## what the pedal's screen showed last, picking (`screen_bind`)
  sim_frames = 0            ## the simulator's frames drawn (now and then every screen painted again)
  lab_bank: Table[string, int]  ## per MiniLab: its pads' bank drawn (0: A, pads 1-8; 1: B, 9-16)
  group_edit = ""           ## a group while choosing its gear
  short_tab = ""            ## a short window (a plugin's, a phone on its side): the left's section shown
  short_was = false         ## the window short when last drawn (a resize across redraws)
  tab_pick: Pick            ## the pick, and the group choosing its gear, its tab was chosen for
  tab_group = ""
  pick_focus = ""           ## a pick just made: its button in the panel, focused next frame
  notice = ""
  notice_act: proc ()           ## the notice's button ("Undo"), if any
  notice_label = "Undo"         ## what its button says
  notice_error = false          ## something went wrong (the app: an alert), not a status (its pill)
  notice_id = 0                 ## (each notice's own number: the app shows each once)
  rig_order: seq[string]        ## the rigs' ids, last opened first (the current one first)
  notice_timer = 0
  up: Upload                ## what the simulator boots with, or why it can't
  probs: seq[Problem]
  open_menu = ""            ## "name" | "problems" | ""
  open_rows: seq[string]    ## gear's compact rows opened with ⋯: "gear/part"
  open_all: seq[string]     ## a gear's kinds opened with Open all: "gear/toggles"
  panel_open = false        ## a narrow window (a phone): the panel shown, over the pedal
  selects = 0               ## `select` calls: a click on the pedal's side that made none closes the panel
  selects_at_down = 0
  choosing_at_down = false  ## picking or choosing a group's gear when the click began: it doesn't close the panel
  sim_loading = false       ## its engine being fetched: it starts when that's done
  sim_load_error = ""       ## ...or why it couldn't be
  dev = false
  sim: JsSim
  sim_image: JsImage
  leds: array[MAX_SWITCHES, string]
  sw_down: array[MAX_SWITCHES, bool]
  exp_pos: array[MAX_JACKS, int]
  toe_down: array[MAX_JACKS, bool]
  push_down = false
  pedal_home = true               ## the pedal's screen is home (its stream says; till then, home)
  log_snap = false                ## the pedal sent something: the MIDI log goes to its newest
  if_lights: seq[string]          ## switches ("page:index") whose light was made If…: its form stays up
  g_on: Table[string, bool]       ## what the pedal last sent, per part: "gear.part"
  g_opt: Table[string, string]
  g_knob: Table[string, int]
  g_pad: Table[string, int]       ## a pad's color as the computer last sent it (PADS.md: `PadColor`)
  g_pad_out: Table[string, int]   ## a pad the pedal plays: the light it last sent it, by "gear/pad" (`PadColor`)
  pad_down: seq[string]           ## pads pressed here (Play), "gear/pad"
  g_pad_rgb: Table[string, int]   ## a MiniLab's pad the pedal plays: the color it last sent it (7-bit RGB,
                                  ## 0xRRGGBB each 0..127), by "gear/pad"
  lab_said: LabScreen             ## what a MiniLab's screen shows of what the pedal sent it (CONTROLLERS.md):
                                  ## its popup a moment, else its plain text
  lab_text: LabScreen             ## ...the plain text it last sent
  lab_popup_at = 0.0              ## ...when it last sent a popup
  dial_pos: Table[string, int]    ## a controller's fader, or an absolute knob, where Play left it, by "gear/part"
  dial_drag = ""                  ## the knob or fader a drag is turning (Play), "gear/part"
  enc_angle: Table[string, float] ## an encoder's ridges, as turned here: "pedal", or a controller's ("gear/part")
  dial_drag_y = 0.0               ## ...where the pointer was when it last sent
  pads_link = 0                   ## the rig's controllers as the pedal says (its stream, CONTROLLERS.md): 0
                                  ## none played; else 1, plus 1 while Akai's answer, plus 2 while Arturia's
  sim_states: seq[tuple[id: string, names: seq[string]]]   ## the running program's memories, by number
  midi_log: seq[string]           ## newest last
  pedal: JsSim                    ## a real pedal, connected or coming back (nil: the simulator)
  local_midi: JsSim               ## the MIDI devices on this computer for the simulator (pedal.js: LocalMidi;
                                  ## nil: none here, or the plugin's)
  pedal_state = ""                ## "connecting" | "connected" | "lost" | ""
  pedal_ready = false             ## synced since it connected: edits go to it
  pedal_listening = false         ## pedal_event is on its stream
  pedal_page = -1                 ## the page the pedal (or the simulator) last said it's on, by number
  pedal_rows: seq[PedalSettingRow]  ## its own settings, as its board has them
  pedal_settings: JsonNode        ## their values, as it last said
  sync_open = false               ## the sync dialog is up
  sync_dlg: SyncDialog
  sync_pedal_doc: JsonNode        ## the pedal's rig, read for the dialog (nil if it couldn't be)
  sync_pedal_old = false          ## it couldn't be because it's in an older format
  sync_pedal_fp = ""
  sync_pedal_blob = ""            ## ...as it holds it: its config blob and program
  sync_pedal_prog: seq[uint8]
  fw_pedal: JsSim                 ## a pedal with other firmware: held to update it, not standing in for the simulator
  fw_dlg: JsonNode                ## the firmware dialog (nil: closed): {kind: "other" | "old", firmware}
  fw_progress = -1.0              ## updating the pedal: 0..1 (-1: not updating)
  fw_error = ""
  learn_gear = ""                 ## the gear whose MIDI learn is open ("": none)
  learn_step = -1                 ## stepping through on the pedal: the row up (-1: the list)
  learn_sent: seq[int]            ## the rows sent since it opened: "Sent" shows by each
  learn_timer = 0
  deleted_rig = ""                ## the rig just deleted while connected: the pedal's, it goes without asking
  pedal_saved: JsonNode           ## the connected pedal's saved rigs (RIGS: {count, free, total, rigs}), as last read; nil: not yet
  pedal_full: seq[string]         ## rigs opened while connected the pedal had no room to keep (this connection)
  keep_id = ""                    ## the rig opened while connected, to keep on the pedal once it plays it (`keep_on_pedal`)
  keep_replace = 0                ## ...over this saved rig of the pedal's (0: none, or its own copy, which the pedal keeps)
  sync_copy = 0                   ## the dialog's pedal rig is its saved rig of this serial (0: the one it plays)
  listed_for = ""                 ## the rig open when the pedal's list was last asked for
  pedal_saving = 0                ## saves on the pedal on their way (an upload waits for them: one transfer at a time)
  pedal_uploads = 0               ## uploads to the pedal on their way, whichever `Live` sent them (a save, or another's upload, waits)

proc say(text: string, act: proc () = nil, label = "Undo", error = false) =
  ## A notice: a status (a toast here; the app's pill), or with `error` something that went wrong
  ## (a toast marked so; the app's alert). With a button (`act`, `label`): Undo, or what to do about
  ## it, which stays until it's pressed or closed.
  notice = text
  notice_act = act
  notice_label = label
  notice_error = error
  inc notice_id
  clear_timeout(notice_timer)
  if act == nil or label == "Undo":
    notice_timer = set_timeout(proc () = notice = ""; redraw(), (if error: 10000 else: 6000))

proc oops(text: string, act: proc () = nil, label = "") =
  ## Something went wrong: `say`'s error.
  say(text, act, label, error = true)

var ctl_pages: Table[string, string]
var ctl_pages_coming: seq[string]          # controllers to take to their page shown once the upload's in (a page just added)
  ## The page each controller with pages is on (CONTROLLERS.md, "Pages": each its own),
  ## as the pedal says (its `<gear>.page` memory) or its tabs here took it.

proc cur_page(owner = PEDAL_ID): string =
  ## The page shown of the pedal's, or of a controller's (`owner`); "": one page.
  if not doc.paged(owner): return ""
  let ids = doc.page_ids(owner)
  let p = if owner == PEDAL_ID: page else: ctl_pages.get_or_default(owner)
  if p in ids: p else: ids[0]

proc page_of(s: Slot): string = cur_page(s.owner_of)
  ## The page a control's place shows: its owner's.

const PADS_A_BANK = 8           ## a MiniLab's pads a bank

proc sw_slot(i: int): Slot = Slot(kind: "switch", index: i)
proc exp_slot(j: int): Slot = Slot(kind: "expression", index: j)
const ENC_SLOT = Slot(kind: "encoder", index: 0)

proc slot_of_sel(s: Sel): Slot =
  case s.t
  of "switch": sw_slot(parse_int(s.id))
  of "exp": exp_slot(parse_int(s.id))
  of "pad": Slot(kind: "pad", pad: s.id)
  of "dial":
    let k = s.id.find('/')
    doc.dial_slot(s.id[0 ..< k], s.id[k + 1 .. ^1])
  else: ENC_SLOT

proc ctl_of(s: Sel): JsonNode = doc.control(slot_of_sel(s), page_of(slot_of_sel(s)))

proc drawn_slot(s: Slot): (string, string) =
  ## Where a place is on the drawing.
  case s.kind
  of "switch": ("switch", $s.index)
  of "expression": ("exp", $s.index)
  of "pad": ("pad", s.pad)
  of "dial", "fader": ("dial", s.pad)
  else: (if s.pad != "": ("dial", s.pad) else: ("enc", "0"))

# --- the document ------------------------------------------------------------------------------

proc restart_sim()
proc resend_sim_cal()

# --- an expression pedal's calibration (the pedal's own: SYSEX.md, "Calibrating a jack") ----------

proc link_can_calibrate(s: JsSim): bool {.importjs: "((s) => !!(s.link && s.link.calibrate))(#)".}
proc link_calibrate(s: JsSim, j: int, on: bool) {.
  importjs: "((s, j, on) => s.link.calibrate(j, on).catch((e) => s.onError && s.onError(e)))(#, #, #)".}
proc link_calibrating(s: JsSim, j: int): seq[int] {.
  importjs: "((s, j) => { const c = s.link && s.link.calibrating; return c && c.index === j ? [c.reading, c.lowest, c.highest] : []; })(#, #)".}
  ## Jack j's reading, lowest and highest since Calibrate… (the ADC's counts); none yet: empty.
proc link_read_cal(s: JsSim, done: proc (cal: seq[int])) {.
  importjs: "((s, d) => s.link.readSettings().then((x) => d([1, 2, 3, 4].flatMap((n) => [x['exp' + n + '_cal_min'] ?? -1, x['exp' + n + '_cal_max'] ?? -1])), () => d([])))(#, #)".}
proc link_write_cal(s: JsSim, j, lo, hi: int, done: proc (ok: bool)) {.
  importjs: "((s, j, lo, hi, d) => s.link.writeSettings({['exp' + (j + 1) + '_cal_min']: lo, ['exp' + (j + 1) + '_cal_max']: hi}).then(() => d(true), () => d(false)))(#, #, #, #, #)".}

var
  cal_jack = 0                          ## the expression pedal (1-based) being calibrated (0: none)
  cal_of: JsSim                         ## the pedal (or simulator) `cal_known` is of
  cal_known: seq[int]                   ## its jacks' heel and toe, as it said (empty: not yet read)
  cal_reading = false
  sim_cal: array[MAX_JACKS, (int, int)] ## the simulator's, kept here: it restarts with every change

proc update_sim()
proc stop_sim()
proc pedal_sync(connecting = false)
proc store_rig(d: JsonNode)

var syncing = false               ## deciding (opening the pedal's rig mustn't start it again)

type
  Adding = ref object
    ## Add gear open (`gear_picker`): what's typed, the row Enter adds, the gear it fills in.
    query: string
    hi: int
    fill: string                  ## blank gear it says what is ("": new gear)
    replace: string               ## gear Change… puts another device in place of ("": none)
    focus: bool                   ## its search box to be focused (just opened)

  Replacing = ref object
    ## Change… chosen: what putting device `k` in place of gear `gid` does, to confirm.
    gid: string
    k: int
    plan: ReplacePlan

  Updating = ref object
    ## Update to the list's map: where gear `gid` and its device's map differ, and those picked.
    gid: string
    items: seq[UpdateItem]
    picked: seq[string]

const
  RECENT_GEAR_KEY = "icapn-recent-gear"   ## the gear list's devices added lately (ids), here
  PICKER_ROWS = 40                        ## the most results shown (then "Show all")

var adding: Adding                ## Add gear, open
var replacing: Replacing          ## Change…'s choice, to confirm
var updating: Updating            ## Update to the list's map, open

type Making = ref object
  ## Make it an action…, open: the Send MIDI step (its place among `send_steps`), the
  ## action's name, the gear it goes on ("": none picked; NEW_GEAR: new gear on its
  ## channel), the other steps sending the same and those ticked to switch too.
  k: int
  name: string
  gid: string
  others: seq[int]
  picked: seq[int]

const NEW_GEAR = "\u0001new"
var making: Making                ## Make it an action…, open
var adding_all = false            ## every result shown
var sim_board = ""                 ## the board the simulator runs as ("": the STD10)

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
    say("This rig is drawn for the " & doc.device.short_name & ", not the " & dv.short_name &
        ": what the " & dv.short_name & " lacks does nothing.", proc () = edit(proc (d: JsonNode) = d.set_device(dv)),
        "Draw it for the " & dv.short_name)
    return
  if pedal == nil or not pedal_device_known or doc.own_device or syncing or
     (doc{"editor"}{"board"} == nil and pedal_device.key == "std10"): return
  doc.set_device(pedal_device)
  drawn = pedal_device
  storage_set(cstring(RIG_KEY & doc.rig_id), cstring(doc.pretty))

proc commit(d: JsonNode) =
  ## A new version of the document: one undo step. (JSON's == ignores the
  ## order of keys, which a reorder changes, so a match is checked as text.)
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
    for (id, _, _, text) in EXAMPLE_DOCS:
      if d == nil and (id == ex or ex == "*"): d = parse_json(text)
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

# --- kept in step, live: the real pedal, or the simulator --------------------------------------

proc live_ok(l: Live): bool =
  if l == nil: false
  elif l.is_sim: sim != nil and sim == l.to and pedal == nil
  else: pedal != nil and l.to == pedal and pedal_state == "connected" and pedal_ready

proc live_upload(l: Live): Upload =
  ## The document as this pedal takes it: what it holds, if the document is
  ## the one taken from it.
  if l.key != "" and rig_key(doc) == l.key: l.held
  elif l.is_sim: up
  else: upload(doc)

proc live_send(l: Live)

# Its states (`Outgoing`, `Incoming`): every move is one of these.

proc uploading(l: Live): bool = l.outgoing in {OUT_SENDING, OUT_SENDING_AGAIN}
  ## An upload under way.

proc reading(l: Live): bool = l.incoming in {IN_READING, IN_READING_AGAIN}
  ## A change made in its menus being read back.

proc coming(l: Live): bool =
  ## Something of this editor's on its way to it, or going after (what it does now is
  ## older: a moment).
  l.live_ok and l.outgoing != OUT_IDLE

proc send_wanted(l: Live) =
  ## A change to send while an upload or a read is under way: it goes after it.
  case l.outgoing
  of OUT_IDLE: l.outgoing = OUT_QUEUED            # (behind a read: `take_ends`)
  of OUT_SENDING: l.outgoing = OUT_SENDING_AGAIN
  of OUT_QUEUED, OUT_SENDING_AGAIN, OUT_WAITING: discard   # (waiting: its timer, or the read's end)

proc send_starts(l: Live) =
  ## An upload goes: from nothing, a change queued, or waiting for its menus (that
  ## timer dropped: this is the try).
  if l.retry != 0:
    clear_timeout(l.retry)
    l.retry = 0
  l.outgoing = OUT_SENDING

proc send_ends(l: Live): bool =
  ## The upload's answered (or no longer matters): true if the rig changed meanwhile,
  ## to go next.
  result = l.outgoing == OUT_SENDING_AGAIN
  l.outgoing = OUT_IDLE

proc retry_due(l: Live) =
  ## Waited RETRY_MS for its menus: sent again.
  l.retry = 0
  if l.outgoing == OUT_WAITING: l.outgoing = OUT_IDLE
  l.live_send()

proc send_refused(l: Live) =
  ## Its menus are in use (NAK busy): sent again in RETRY_MS, or with the next change.
  l.outgoing = OUT_WAITING
  l.retry = set_timeout(proc () = l.retry_due(), RETRY_MS)

proc menus_changed(l: Live) =
  ## Its menus changed the rig (its stream's `config` event, the rig flag): read back
  ## now, or after the read under way, or once it's live.
  case l.incoming
  of IN_IDLE: l.incoming = IN_MOVED
  of IN_READING: l.incoming = IN_READING_AGAIN
  of IN_MOVED, IN_READING_AGAIN: discard
  l.live_take()

proc take_starts(l: Live) =
  ## A read of its rig goes (it changed, or holds what it wasn't last seen to).
  l.incoming = IN_READING

proc take_ends(l: Live) =
  ## The read's back: changed again meanwhile, it's read again next, before anything's
  ## sent (IN_MOVED).
  l.incoming = if l.incoming == IN_READING_AGAIN: IN_MOVED else: IN_IDLE

proc unqueue(l: Live) =
  ## A change queued behind the read that's back goes now (`live_send`, merged with
  ## what it took), or, no longer live, is dropped (connecting puts them in step).
  if l.outgoing == OUT_QUEUED: l.outgoing = OUT_IDLE

proc live_send(l: Live) =
  ## The rig as it is now, to the pedal. Changes made while one is on its way
  ## go next, together; one made in its menus meanwhile is taken here first
  ## (merged with this one: never undone by it). Someone using its menus: it
  ## waits till they're done.
  if not l.live_ok: return
  let pu = l.live_upload
  if pu.error != "": return                  # it keeps what it has till it's fixed
  let fp = fp_hex(pu.fingerprint)
  if fp == l.sent and not l.mark: return
  if l.uploading or l.reading:
    l.send_wanted()
    return
  if l.incoming == IN_MOVED or (not l.is_sim and l.to.pedal_rig.fingerprint notin ["", l.seen]):
    l.live_take()
    return
  if not l.is_sim and (pedal_saving > 0 or pedal_uploads > 0): return   # (one transfer at a time: after it, `save_on` / below)
  l.send_starts()
  var bytes: seq[int]
  for b in pu.program: bytes.add int(b)
  let to = l.to
  let id = doc.rig_id
  if not l.is_sim: inc pedal_uploads
  to.upload(bytes, byte_list(pu.config), proc (status: int) =
    let again = l.send_ends()
    if not l.is_sim:
      dec pedal_uploads
      if pedal_live != l and pedal_uploads == 0: send_to_pedal()   # (another's, held back by this one)
    if to != l.to or not l.live_ok:          # (it's in step again by connecting: nothing to go next)
      l.told_busy = false
      return
    case status
    of 1:
      l.told_busy = false
      l.sent = fp
      l.base = pu.config
      l.mark = false
      if not l.is_sim: l.seen = to.pedal_rig.fingerprint
      sim_states = program_states(pu.program)
      if not l.is_sim and doc.rig_id == id:
        doc.record_sync fp
        storage_set(cstring(RIG_KEY & doc.rig_id), cstring(doc.pretty))
      page_in_step()
      if not l.is_sim:                       # (another rig on it: the one it played may be saved since)
        if id != listed_for: load_pedal_saved() else: keep_on_pedal()
    of 2:
      if not l.told_busy and not l.is_sim and fp != l.sent:   # (not for saying they're in step)
        say("The pedal's menus are open: this change goes once they close.")
        l.told_busy = true
      l.send_refused()
    else:
      l.told_busy = false
      if l.is_sim:
        restart_sim()
        return
      if pedal_state == "connected": oops("The change didn't reach the pedal: check the cable. It goes again with the next change.")
    if again: l.live_send()
    redraw())

proc took_other(l: Live, pd: JsonNode, blob: string, prog: seq[uint8], fp: string) =
  ## Another rig on the pedal (Load rig, in its menus): it opens here. One of
  ## yours as the pedal has it opens as it is; one the pedal has another
  ## version of comes in as the pedal has it, yours kept beside it, renamed.
  let id = pd.rig_id
  let mine = stored_rig(id)
  var t: JsonNode
  var kept = ""
  if mine != nil and fp_hex(upload(mine).fingerprint) == fp:
    t = mine
  else:
    t = taken_rig(pd, mine, fp, id)
    if mine != nil:
      let k = kept_rig(mine, rig_names() & @[t.rig_name], $fresh_id())
      store_rig(k)
      kept = k.rig_name
  if not l.is_sim: t.note_held(fp_hex(blob_fingerprint(blob)))
  syncing = true
  show(t)
  syncing = false
  l.sent = fp
  l.base = blob
  l.key = rig_key(doc)
  l.held = Upload(config: in_step(blob), program: prog, fingerprint: blob_fingerprint(blob))
  l.mark = not l.is_sim
  pedal_ready = true
  if not l.is_sim: load_pedal_saved()          # (it kept the one it played: its list again)
  say("The pedal loaded “" & doc.rig_name & "”: it's open here" &
      (if kept != "": " (your version of it is “" & kept & "”)." else: "."))

proc live_take(l: Live) =
  ## A change made in its own menus, taken here (a run of them: one undo
  ## step). What this editor changed that it doesn't have yet stays, on top:
  ## a setting both changed is the pedal's, as it was being changed there.
  if not l.live_ok: return
  if l.reading:
    l.incoming = IN_READING_AGAIN            # (changed meanwhile: as `menus_changed` has it)
    return
  l.take_starts()
  let to = l.to
  let seen = if l.is_sim: "" else: to.pedal_rig.fingerprint
  to.read_rig(proc (config, program: seq[int], ok: bool) =
    l.take_ends()
    if to != l.to or not l.live_ok:          # (changed again meanwhile: read once it's live again)
      l.unqueue()
      return
    if ok: l.seen = seen                     # (a change since: its event says so)
    let theirs = blob_of(config)
    let fp = if ok: fp_hex(blob_fingerprint(theirs)) else: ""
    if ok and fp != l.sent:
      let mine = l.live_upload
      var blob = theirs
      var prog: seq[uint8]
      for b in program: prog.add uint8(b and 0xFF)
      if mine.error == "" and l.base != "" and fp_hex(mine.fingerprint) != l.sent:
        # Changed here too, and not sent yet (its menus were in use): both.
        blob = merge_configs(l.base, mine.config, theirs)
        if source_of(blob) != source_of(theirs): prog = mine.program
      let r = doc_from_pedal(blob)
      if r.doc == nil:
        oops(if OLD_FORMAT in r.error: PEDAL_RIG_OLD else: "The pedal's rig changed but couldn't be read.")
      elif r.doc.rig_id != "" and r.doc.rig_id != doc.rig_id:
        l.took_other(r.doc, theirs, prog, fp)
      else:
        var t = taken_rig(r.doc, doc, fp, doc.rig_id)
        if not l.is_sim: t.note_held(fp_hex(blob_fingerprint(blob)))
        l.sent = fp
        l.base = theirs
        l.key = rig_key(t)
        l.held = Upload(config: in_step(blob), program: prog, fingerprint: blob_fingerprint(blob))
        l.mark = not l.is_sim
        if now_ms() - l.took_at < TAKE_RUN_MS and l.took != "" and $doc == l.took:
          doc = t                            # the same run of changes: the same undo step
          future = @[]
          changed()
        else: commit(t)
        l.took_at = now_ms()
        l.took = $doc
        say(if l.is_sim: "Changed in the simulator's menus, and taken here."
            else: "Changed on the pedal, and taken here.", proc () = undo())
    elif not ok and not l.is_sim:
      oops("The pedal's rig changed but couldn't be read.")
    if l.incoming == IN_MOVED: l.live_take() # (read again first: a change queued here waits for it)
    else:
      l.unqueue()
      l.live_send()                          # (merged: this editor's part goes to it)
    redraw())

proc live_probe(): cstring {.exportc: "icapLiveProbe".} =
  ## For the tests (sim/editor_sync_selftest.mjs): what each pedal kept in
  ## step holds, as this editor knows it, and the document's fingerprint for it.
  var r = new_j_object()
  for (name, l) in [("pedal", pedal_live), ("sim", sim_live)]:
    if l.live_ok:
      r[name] = %*{"sent": l.sent, "doc": fp_hex(l.live_upload.fingerprint),
                   "taken": l.key != "" and rig_key(doc) == l.key}
  cstring($r)

proc test_commit(text: cstring) {.exportc: "icapCommit".} =
  ## For the tests (sim/editor_onemode_selftest.mjs): a new version of the
  ## document, as an edit makes one (one the pedal can't run, say).
  commit(parse_json($text))
  redraw()

proc send_to_pedal() =
  ## Live sync with the real pedal (once they're synced): `live_send`; and the rig opened
  ## kept there, once it plays it (`keep_on_pedal`).
  if pedal_live != nil: pedal_live.live_send()
  keep_on_pedal()

proc update_sim() =
  ## The document's new version, sent to the running pedal as an upload: it
  ## keeps its state (switches, memories, the page), as a real pedal does.
  ## One that can't run yet (a problem to fix) isn't sent: the pedal carries
  ## on with the last that could. (Drawn for another board: the simulator
  ## starts over as that one.)
  drawn = rig_device(doc)
  if pedal == nil and sim != nil and sim_board_of(drawn) != sim_board:
    restart_sim()
    return
  if pedal != nil:
    if sim == nil: restart_sim()
    send_to_pedal()
    return
  if sim == nil:
    restart_sim()
    return
  starting_parts()                           # parts that are new start as the pedal will have them
  if sim_live != nil: sim_live.live_send()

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
    if bytes.len > 0:
      if sim != pedal and local_midi != nil: local_midi.local_send(bytes)   # (to the devices passed: `sync_thru`)
      heard(bytes)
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
    discard sim.send_midi(@[0x90 or ch, p.pad_note, 127])
  else:
    pad_down.keep_it_if(it != key)
    discard sim.send_midi(@[0x80 or ch, p.pad_note, 0])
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
    for _ in 1 .. min(abs(n), 16): discard sim.send_midi(@[0xB0 or ch, cc, (if n > 0: 65 else: 63)])
  elif g.part_kind(p.part_id) == FADERS or g.encoding == "absolute":
    let was = dial_pos.get_or_default(key, 64)
    if key notin dial_pos: discard sim.send_midi(@[0xB0 or ch, cc, was])   # (where it is, first)
    let at = clamp(was + n, 0, 127)
    dial_pos[key] = at
    # (an absolute knob turned on past an end sends the end again, as a MiniLab 3's does)
    if at != was or (at in [0, 127] and g.part_kind(p.part_id) == DIALS):
      discard sim.send_midi(@[0xB0 or ch, cc, at])
  elif g.encoding == "relative": discard sim.send_midi(@[0xB0 or ch, cc, clamp(64 + n, 1, 127)])
  else: discard sim.send_midi(@[0xB0 or ch, cc, (if n > 0: min(n, 63) else: 128 + max(n, -64))])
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
  discard sim.send_midi(@[0xB0 or (clamp(g{"channel"}.get_int(1), 1, 16) - 1), p["push_cc"].get_int, (if down: 127 else: 0)])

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

# --- selecting and picking ------------------------------------------------------------------------

proc same(a, b: Sel): bool = a.t == b.t and a.id == b.id

proc select(t, id: string, push_history: bool) =
  inc selects
  let s = if t == "gear" and id == PEDAL_ID: Sel(t: "rig", id: "0")   # the Pedal: Cap'n's panel (its parts)
          else: Sel(t: t, id: id)
  if s.t != "": panel_open = true          # (a narrow window: over the pedal; again when it's selected already)
  if same(sel, s): return
  if push_history and sel.t != "":
    var here = sel
    here.scroll = panel_scroll()
    hist.add here
  elif not push_history: hist = @[]
  if hist.len > 20: hist = hist[^20 .. ^1]
  sel = s
  if s.t == "pad":                         # a MiniLab's pad: its bank drawn
    let k = s.id.find('/')
    if k > 0:
      let g = doc.gear(s.id[0 ..< k])
      for n, p in g.pads:
        if p.part_id == s.id[k + 1 .. ^1] and g.dialect == "minilab3": lab_bank[s.id[0 ..< k]] = n div PADS_A_BANK

proc pad_name(key: string): string =
  ## A pad's name ("A1"), by "gear/pad".
  let k = key.find('/')
  let pid = key[k + 1 .. ^1]
  doc.gear(key[0 ..< k]).find_part(pid).name_of(pid)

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
  result = if g == nil: "a knob" else: doc.ref_text(xs[0]{"gear"}.get_str, xs[0]{"part"}.get_str)
  if xs.len > 1: result &= " +" & $(xs.len - 1)

proc sel_label(s: Sel): string =
  case s.t
  of "switch":
    let l = label_text(ctl_of(s))
    "Footswitch " & s.id & (if l != "": " · " & l else: "")
  of "exp":
    "Expression pedal " & s.id
  of "enc": "Encoder"
  of "pad": "Pad " & pad_name(s.id)
  of "dial":
    let k = s.id.find('/')
    let g = doc.gear(s.id[0 ..< k])
    g.name_of(s.id[0 ..< k]) & " " & g.find_part(s.id[k + 1 .. ^1]).name_of("?")
  of "page":
    let (owner, id) = page_split(s.id)
    let k = doc.page_index(id, owner)
    (if owner == PEDAL_ID: "" else: doc.gear(owner).name_of(owner) & " ") &
      "Page: " & (if k >= 0: doc.pages(owner)[k].name_of(id) else: "?")
  of "settings": "Settings"
  of "rig": CAPN
  of "screen": "Screen"
  of "gear": doc.gear(s.id).name_of(s.id)
  of "group": doc.group(s.id).name_of(s.id)
  else: ""

proc is_control(t: string): bool = t in ["switch", "exp", "enc", "pad"]

proc mirrorable(t: string): bool = is_control(t) or t == "dial"
  ## One to pick for a control to mirror: the pedal's, a pad, a controller's knob, fader or encoder.

proc drawn_at(c: JsonNode): (string, string) =
  ## Where a control is on the drawing.
  drawn_slot(c.slot_of)

proc slot_name(s: Slot): string =
  ## A place as the panel names it: "Footswitch 3 · BST", "Expression pedal 1", "Pad A1".
  case s.kind
  of "switch":
    let l = label_text(doc.control(s, page_of(s)))
    "Footswitch " & $s.index & (if l != "": " · " & l else: "")
  of "expression": "Expression pedal " & $s.index
  of "pad": "Pad " & pad_name(s.pad)
  of "encoder": (if s.pad == "": "The encoder" else: sel_label(Sel(t: "dial", id: s.pad)))
  else: sel_label(Sel(t: "dial", id: s.pad))

proc slot_short(s: Slot): string =
  ## A place as a link mark names it: its label, else "FS3", "EXP 1", "ENC", the pad's name.
  case s.kind
  of "switch":
    let l = label_text(doc.control(s, page_of(s)))
    if l != "": l else: "FS" & $s.index
  of "expression": "EXP " & $s.index
  of "encoder": (if s.pad == "": "ENC" else: sel_label(Sel(t: "dial", id: s.pad)))
  of "pad":
    let l = doc.control(s, page_of(s)){"label"}.get_str
    if l != "": l else: pad_name(s.pad)
  else: sel_label(Sel(t: "dial", id: s.pad))

proc same_mark(s: Slot, bare = false): VNode =
  ## A control that mirrors another: a small link mark and what it mirrors, in its
  ## top right corner (`bare`: the mark alone, for a cell already named as what it mirrors).
  let t = doc.same_of(s, page_of(s))
  if t.kind == "": return nil
  build_html(span(class = "samemark", title = "Mirrors " & slot_name(t))):
    text(if bare: "⇄" else: "⇄ " & slot_short(t))

proc cell_name(s: string): VNode =
  ## A controller cell's name, its font shrunk to fit the cell (app.css `.dialc span`:
  ## its length in characters, `--n`), no smaller than the value under it.
  build_html(span(text s)).styled("--n:" & $max(1, s.rune_len))

proc same_knob(t: Slot): (string, string) =
  ## The first gear knob the control in place `t` turns (("", "") none): what a knob
  ## mirroring it shows.
  for a in doc.control(t, page_of(t)){"on"}{"change"}.get_elems:
    if a{"op"}.get_str == "knob": return (a{"gear"}.get_str, a{"part"}.get_str)

proc pedal_links(n: JsonNode): seq[(string, string)] =
  ## Where the Pedal's parts `n` names are on the drawing: a switch (a jack,
  ## the encoder) whose states they are, else the pedal's body.
  for pid in pedal_refs(n):
    let c = doc.states_control(pid)
    let t = if c == nil: ("rig", "0") else: drawn_at(c)
    if t notin result: result.add t

proc links(s: Sel): seq[(string, string)] =
  ## Everything one thing is connected to: what lights up on the left (the
  ## Pedal's parts: on the drawing).
  if s.t == "": return
  if is_control(s.t):
    let c = ctl_of(s)
    for t in c.control_targets:
      if t != ("gear", PEDAL_ID): result.add t
    if c.same_as != nil: result.add drawn_slot(c.same_as.same_slot)    # what it's the same as,
    for f in doc.followers(slot_of_sel(s)):                            # and what's the same as it
      if drawn_at(f) notin result: result.add drawn_at(f)
    for t in pedal_links(c):
      if t != (s.t, s.id) and t notin result: result.add t
    if c.has_states:                       # what reads or sets its states
      let me = states_list_id(c)
      for x in doc{"controls"}.get_elems:
        if x == c or me notin pedal_refs(x): continue
        let t = drawn_at(x)
        if t notin result: result.add t
    return
  if s.t == "dial":
    let k = s.id.find('/')
    for (kg, _) in doc.dial_knobs(s.id[0 ..< k], s.id[k + 1 .. ^1], cur_page(s.id[0 ..< k])):
      if kg != "" and ("gear", kg) notin result: result.add ("gear", kg)
    let t = doc.same_of(doc.dial_slot(s.id[0 ..< k], s.id[k + 1 .. ^1]), page_of(doc.dial_slot(s.id[0 ..< k], s.id[k + 1 .. ^1])))
    if t.kind != "": result.add drawn_slot(t)
    return
  if s.t == "gear":
    for t in doc.dials_moving(s.id): result.add t
  if s.t == "group":
    for id, _ in doc.group(s.id){"sets"}.get_fields: result.add ("gear", id)
  if s.t in ["gear", "group"]:
    for i in 1 .. drawn.switches:
      let c = doc.control(sw_slot(i), page_of(sw_slot(i)))
      if c != nil and (s.t, s.id) in c.control_targets: result.add ("switch", $i)
    let e = doc.control(ENC_SLOT, page_of(ENC_SLOT))
    if e != nil and (s.t, s.id) in e.control_targets: result.add ("enc", "0")
    for j in 1 .. drawn.jacks:
      let c = doc.control(exp_slot(j))
      if c != nil and (s.t, s.id) in c.control_targets: result.add ("exp", $j)
    for c in doc{"controls"}.get_elems:
      if c{"kind"}.get_str == "pad" and (s.t, s.id) in c.control_targets: result.add ("pad", c.slot_of.pad)
  if s.t == "gear":
    for gid in doc.groups_with(s.id): result.add ("group", gid)

proc choosing(): bool = picking != nil or group_edit != ""
  ## Picking something for the right, or choosing a group's gear: a click on
  ## the left is that, not a press.

proc source_parts(gid: string, own = ""): seq[JsonNode] =
  ## Gear's toggles and lists a control's state can come from (not its own states: `own`).
  let g = doc.gear(gid)
  if g == nil: return
  for k in [TOGGLES, LISTS]:
    for x in g.use_parts(k, PU_SET):
      if not (gid == PEDAL_ID and x{"id"}.get_str == own): result.add x

proc pick_ok(t, id: string): bool =
  if picking.ctl_ok != nil: false
  elif picking.src_ctl != nil: t == "group" or (t == "gear" and source_parts(id).len > 0)
  elif picking.want == W_GROUP: t == "group"
  else: t == "gear" and doc.gear(id).can_use(picking.want, picking.use) and not (picking.no_memory and doc.gear(id).is_memory)

proc control_at(t, id: string): JsonNode =
  ## The control a drawing item is (on the page shown).
  case t
  of "switch": doc.control(sw_slot(parse_int(id)), page_of(sw_slot(parse_int(id))))
  of "exp": doc.control(exp_slot(parse_int(id)))
  of "enc": doc.control(ENC_SLOT, page_of(ENC_SLOT))
  of "pad": doc.control(Slot(kind: "pad", pad: id), page_of(Slot(kind: "pad", pad: id)))
  else: nil

proc control_pick(t, id: string): (string, string) =
  ## What clicking a control picks now (("", "") nothing).
  if picking == nil or picking.part_done == nil or picking.want == W_GROUP or picking.ctl_ok != nil: return
  let (g, p) = doc.control_pick(control_at(t, id), picking.want, picking.use)
  if g == "" or (picking.no_memory and doc.gear(g).is_memory): return
  (g, p)

proc pedal_pickable(): bool =
  ## The pedal's body picks the Pedal (then which of its parts).
  picking != nil and pick_ok("gear", PEDAL_ID)

proc screen_binds(): seq[string] =
  ## What the pedal's screen stands for in this pick (`SCREEN_BINDS`: the Pedal's parts it
  ## shows; today its tuner): those the pick takes, a part at once.
  if picking == nil or picking.part_done == nil or picking.ctl_ok != nil or picking.want == W_GROUP or
     picking.no_memory or not drawn.screen: return
  for pid in SCREEN_BINDS:
    if pid notin lacking and doc.part_fits(PEDAL_ID, pid, picking.want, picking.use): result.add pid

var pedal_shown: HashSet[string]   ## groups whose Pedal's own settings are shown, its body clicked
                                   ## with none set yet (the editor's: never in the rig)

proc pedal_in(grp: string): bool =
  ## The Pedal itself in a group (its body marked, its own settings in the group's panel).
  doc.pedal_own_in(grp) or grp in pedal_shown and doc.group(grp){"sets"}{PEDAL_ID} != nil

proc screen_tuner(): bool =
  ## Choosing a group's gear, the screen stands for the tuner (the body for the Pedal's own parts).
  group_edit != "" and drawn.screen and PEDAL_TUNER notin lacking

proc screen_bind(): string =
  ## The one the screen shows and a click on it picks now ("": none: the screen is the pedal's body).
  result = bind_shown(screen_binds(), now_ms())
  bind_was = result

proc drawing_offers(): bool =
  ## The pedal drawing has something the picker takes: the Pedal, or a switch.
  if picking == nil or picking.want == W_GROUP: return false
  if picking.ctl_ok != nil: return true
  if pedal_pickable() or screen_binds().len > 0: return true
  for c in doc{"controls"}.get_elems:
    if c{"page"} != nil and c["page"].get_str != cur_page(c.owner_of): continue
    let (t, id) = drawn_at(c)
    if control_pick(t, id)[0] != "": return true

proc drawn_control(t, id: string): JsonNode =
  ## The control a drawn item is, a controller's knob or fader too.
  if t == "dial": ctl_of(Sel(t: t, id: id)) else: control_at(t, id)

proc group_entry_class(t, id: string): string =
  ## Choosing a group's gear: a control in the group ("member"), one a click adds ("out"), or one
  ## that stands for nothing a group sets ("dimmed").
  let c = drawn_control(t, id)
  let (g, p) = doc.control_entry(c)
  if g == "" or doc.stands_for(c).kind == "": return "dimmed"
  if doc.group(group_edit){"sets"}{g}{p} != nil: "member" else: "out"

proc start_pick(key, prompt: string, want: Want, current: seq[(string, string)], many: bool,
                done: proc (t, id: string), no_memory = false, use = PU_READ,
                part_done: proc (gid, pid: string) = nil, part = "",
                ctl_ok: proc (t, id: string): string = nil) =
  if picking != nil and picking.key == key:
    picking = nil
    return
  group_edit = ""
  # Made: the panel shown again (a narrow window's was put aside), what it was picked for focused.
  proc made() =
    panel_open = true
    pick_focus = key
  let done_then = proc (t, id: string) =
    done(t, id)
    made()
  var part_then: proc (gid, pid: string) = nil
  if part_done != nil:
    part_then = proc (gid, pid: string) =
      part_done(gid, pid)
      made()
  picking = Pick(key: key, prompt: prompt, want: want, current: current, many: many, done: done_then,
                 no_memory: no_memory, use: use, part_done: part_then, part: part, ctl_ok: ctl_ok)

proc click_item(t, id: string) =
  if picking != nil and picking.src_ctl != nil and mirrorable(t):   # State: a control
    let why = picking.src_ctl(t, id)
    if why == "":
      let p = picking
      picking = nil
      p.done(t, id)
    else: say("Its state can't come from that: " & why & ". Esc stops.")
    return
  if picking != nil and picking.ctl_ok != nil:     # a control to mirror: the control itself
    let why = if mirrorable(t): picking.ctl_ok(t, id) else: "pick one of the controls"
    if why == "":
      let p = picking
      picking = nil
      p.done(t, id)
    else: say("It can't mirror that: " & why & ". Esc stops.")
    return
  if picking != nil:
    if is_control(t):
      let (g, pid) = control_pick(t, id)
      if g != "":
        let p = picking
        picking = nil
        p.part_done(g, pid)
        return
    elif t == "screen" and screen_bind() != "":     # the screen: what it shows (the tuner)
      let (p, pid) = (picking, screen_bind())
      picking = nil
      p.part_done(PEDAL_ID, pid)
      return
    elif t == "rig" and pedal_pickable():
      let p = picking
      picking = nil
      p.done("gear", PEDAL_ID)
      return
    if pick_ok(t, id):
      let p = picking
      picking = nil
      p.done(t, id)
    else: say("Pick one of the ones marked on the left, or Esc to stop.")
    return
  if group_edit != "":
    if t == "gear":
      if doc.gear(id).group_sets_any: edit(proc (d: JsonNode) = d.toggle_member(group_edit, id))
      else: say(doc.gear(id).name_of(id) & " has nothing a group sets itself: click its pads, knobs or faders.")
    elif t == "rig":
      let (grp, was) = (group_edit, pedal_in(group_edit))
      if was: pedal_shown.excl grp else: pedal_shown.incl grp
      edit(proc (d: JsonNode) = d.toggle_pedal_own(grp, was))
    elif t == "screen" and screen_tuner():
      edit(proc (d: JsonNode) = d.toggle_member_part(group_edit, PEDAL_ID, PEDAL_TUNER))
    elif mirrorable(t):
      # (A control: in the group as itself, under its own gear, standing for what it does:
      # dsl/SCHEMA-V1.md §3.)
      if group_entry_class(t, id) != "dimmed":
        let c = drawn_control(t, id)
        edit(proc (d: JsonNode) = d.toggle_entry(group_edit, c))
      else: say("That sets nothing a group can: add the gear it acts on instead.")
    else: say("Click gear, a control or the pedal to add or remove it; then Done.")
    return
  select(t, id)

proc to_play() =
  ## The picker off: Play, and nothing selected (the panel: a line on selecting and the MIDI log; a narrow
  ## window's, over the pedal, closed to play it).
  click_use = CLICK_PLAY
  sel = Sel()
  hist = @[]
  panel_open = false

proc quiet(): bool = click_use == CLICK_PLAY
  ## Play: the left shows only what's live (lit switches, gear's state, the
  ## screen), not what's related to the selection, nor its lines. What a
  ## ⌘-click selected is still marked, while the panel shows it.

proc item_class(t, id: string, rel: seq[(string, string)]): string =
  if picking != nil and picking.src_ctl != nil and mirrorable(t):
    return if picking.src_ctl(t, id) == "": (if (t, id) in picking.current: "target current" else: "target")
           else: "dimmed"
  if picking != nil and picking.ctl_ok != nil:
    if mirrorable(t) and picking.ctl_ok(t, id) == "":
      return if (t, id) in picking.current: "target current" else: "target"
    return "dimmed"
  if picking != nil:
    if t == "rig":                                   # the drawing's body (or App's box): the Pedal
      if not pedal_pickable(): return "dimmed"
      return if ("gear", PEDAL_ID) in picking.current: "target current" else: "target"
    if is_control(t):
      let (g, p) = control_pick(t, id)
      if g == "": return "dimmed"
      # "now": what it acts on is what the picker has (that gear, and that part when it has one)
      let now = ("gear", g) in picking.current and g != PEDAL_ID and (picking.part == "" or p == picking.part)
      return if now: "target current" else: "target"
    if not pick_ok(t, id): return "dimmed"
    return if (t, id) in picking.current: "target current" else: "target"
  if group_edit != "":
    if mirrorable(t): return group_entry_class(t, id)
    if t != "gear": return "dimmed"
    if not doc.gear(id).group_sets_any:             # (a controller: in it while its controls are)
      return if doc.group(group_edit){"sets"}{id} != nil: "member" else: "dimmed"
    return if doc.group(group_edit){"sets"}{id} != nil: "member" else: "out"
  if sel.t == t and sel.id == id: return "sel"
  if quiet(): return ""
  if (t, id) in rel: return "rel"
  ""

# --- small inputs --------------------------------------------------------------------------------

proc text_in(value, aria: string, commit_to: proc (v: string), cls = "in", placeholder = "", maxlen = 0): VNode =
  ## Text that commits on change (blur or Enter): one undo step per edit.
  result = build_html(input(class = cls, value = value, `aria-label` = aria, placeholder = placeholder)):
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

var turn_timer = -1                ## a turn button held: its repeat's timer (-1: none)
var page_scroll_at = 0.0           ## the page (or a part of it) last scrolled (ms): nothing changes state during a scroll
var page_wheel_at = 0.0            ## a wheel last scrolled the page, not a knob (ms)

proc turn_stop() =
  if turn_timer >= 0: clear_timeout(turn_timer)
  turn_timer = -1

proc turn_held(dir, n: int) =
  ## A turn button held: a click now, then again and again (faster after a few), until it's let go.
  turn(dir)
  turn_timer = set_timeout(proc () = turn_held(dir, n + 1), (if n == 0: 400 elif n < 8: 110 else: 60))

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
  build_html(span(class = "stepper")):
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
  build_html(select(class = "in", `aria-label` = aria)):
    for (v, t) in options:
      option(value = v, selected = (v == value)): text t
    proc onchange(ev: Event, n: VNode) = commit_to($ev.value_of)

proc button_to(label: string, act: proc (), cls = "btn", title = ""): VNode =
  build_html(button(class = cls, title = title)):
    text label
    proc onclick(ev: Event, n: VNode) = act()

proc go_link(t, id: string, words = ""): VNode =
  let s = Sel(t: t, id: id)
  build_html(a(class = "go")):
    text(if words != "": words else: sel_label(s))
    proc onclick(ev: Event, n: VNode) =
      if picking != nil or group_edit != "":
        say("Finish picking first (or Esc).")
        return
      select(t, id, push_history = true)

proc hint(words: string): VNode = build_html(p(class = "hint")): text words

const RADIO_WORDS = "Like the buttons on a car radio: turning one member on turns the others off."

var tip_open = ""        ## the words of the ⓘ whose bubble is open ("": none)
var tip_pinned = false   ## opened by a click or a tap (else by the mouse over it: it goes when the mouse does)

proc fit_tip() {.importjs: """(() => { const fit = () => icapForDocs((d) => {
  const t = d.querySelector('.info.open .tip'); if (!t) return;
  const i = t.parentElement.getBoundingClientRect(), v = d.defaultView, r = t.getBoundingClientRect();
  let top = i.bottom + 6; if (top + r.height > v.innerHeight - 8 && i.top - r.height - 6 > 8) top = i.top - r.height - 6;
  const left = Math.max(8, Math.min(i.left - 10, v.innerWidth - r.width - 8));
  t.style.top = '0px'; t.style.left = '0px';
  const o = t.getBoundingClientRect();     /* (a transformed panel moves fixed's origin: measured, not assumed) */
  t.style.top = (top - o.top) + 'px'; t.style.left = (left - o.left) + 'px'; t.style.visibility = 'visible'; });
  fit(); setTimeout(fit, 350); })()""".}
proc hover_device(): bool {.importjs: "(!!(window.matchMedia && matchMedia('(hover: hover)').matches))".}

proc info(words: string): VNode =
  ## An ⓘ: what's beside it said more fully, in a bubble: over it with a mouse, or a click or a tap
  ## (again, Esc or a click elsewhere: gone).
  let open = tip_open == words
  build_html(span(class = (if open: "info open" else: "info"), role = "button", tabindex = "0",
                  `aria-label` = "About this", `aria-expanded` = (if open: "true" else: "false"))):
    text "i"
    if open: span(class = "tip", role = "tooltip"): text words
    proc onclick(ev: Event, n: VNode) =
      ev.prevent_default()                       # (in a label: its box not ticked)
      ev.stop_propagation()
      if tip_open == words and tip_pinned: tip_open = ""
      else: (tip_open = words; tip_pinned = true)
    proc onkeydown(ev: Event, n: VNode) =
      if $ev.key_of in ["Enter", " "]:
        ev.prevent_default()
        if tip_open == words: tip_open = "" else: (tip_open = words; tip_pinned = true)
    proc onmouseenter(ev: Event, n: VNode) =
      if hover_device() and tip_open != words: (tip_open = words; tip_pinned = false)
    proc onmouseleave(ev: Event, n: VNode) =
      if tip_open == words and not tip_pinned: tip_open = ""

proc hint(words, more: string): VNode =
  ## A hint with an ⓘ saying more.
  build_html(p(class = "hint")):
    text words
    info(more)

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
  ## connected one described in full, or none. One edit (Undo); the simulator follows.
  var opts: seq[(string, string)]
  for (k, n) in SHIPPED: opts.add (k, n)
  let cur = if not drawn.present: NO_DEVICE elif drawn.key != "": drawn.key else: "own"
  if cur == "own": opts.add ("own", drawn.short_name)
  elif pedal != nil and pedal_device_known and pedal_device.key == "":
    opts.add ("own", pedal_device.short_name & " (connected)")
  opts.add (NO_DEVICE, APP)
  build_html(tdiv(class = "devmenu", title = "The pedal this rig is drawn for")):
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
    if ev.inside("[data-t]") or ev.inside("button") or ev.inside("input") or ev.inside("label"): return
    if not choosing() and not rig_click(ev).select: return
    click_item("gear", gid)

proc pad_link(gid: string, arturia: bool): seq[VNode] =
  ## A controller's title bar's "connected" or "?": whether it answers the pedal's Device Inquiry.
  if pads_link > 0 and drives(gid):
    if pads_link >= 2 and ((pads_link - 1) and (if arturia: 2 else: 1)) != 0:
      let v = build_html(span(class = "padlink on", title = "The controller answers the pedal's Device Inquiry")):
        text "connected"
      result.add v
    else:
      let v = build_html(span(class = "padlink", title = "No response from the controller: the pedal can't reach it")):
        text "?"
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
          let picked = item_class("gear", gid, rel)
          tdiv(class = "fit"):                     # (a short window: scaled to fit, its tabs too, as the pedal's)
            tdiv(class = "lab" & (if picked in ["sel", "rel"]: " " & picked else: ""), onclick = lab_click(gid),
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
      add_rig(parse_json(EXAMPLE_DOCS[k][3]), EXAMPLE_DOCS[k][1])

# --- your rigs: here and on the pedal (PEDAL-CONNECT.md, "Your rigs"; SYSEX.md, "Saved rigs") ------
# One list: the rigs here (this browser's storage, or the app's files) and, with a pedal
# connected, the rigs it keeps, one row a rig by its id. Only the open rig is copied: opened
# while connected, it's played and kept on the pedal too (`keep_on_pedal`); the pedal keeps
# its copy up to date itself when another takes its place (FIRMWARE-CHANGES 110).

proc pedal_keeps(): bool = pedal != nil and pedal_state == "connected" and pedal.keeps_rigs

proc pedal_listed(): bool = pedal_keeps() and pedal_saved != nil
  ## The pedal's rigs are known (read since it connected): the list is both places'. Not
  ## connected, it's this one's alone: nothing's guessed.

proc pedal_rigs(): seq[JsonNode] =
  ## What the pedal keeps, one of each id (the newest: one a power cut left is older).
  if not pedal_listed(): return
  let all = pedal_saved{"rigs"}.get_elems
  for r in all:
    let id = r{"id"}.get_str
    if id == "" or not all.any_it(it{"id"}.get_str == id and it{"serial"}.get_int > r{"serial"}.get_int):
      result.add r

proc pedal_copy(id: string): JsonNode =
  ## The pedal's saved rig of this id (nil: none, or not known).
  if id == "": return nil
  for r in pedal_rigs():
    if r{"id"}.get_str == id: return r

proc all_names(): seq[string] =
  ## The names taken, here and on the pedal (a new rig's is another: the pedal keeps one
  ## rig of each name).
  result = rig_names()
  for r in pedal_rigs(): result.add r{"name"}.get_str

type RigRow = object
  ## A row of Your rigs: a rig here, on the pedal, or both (by id).
  id: string            ## here: its id ("": only on the pedal)
  pedal: JsonNode       ## on the pedal: its saved rig (RIGS); nil: not
  name: string

proc rig_rows(): seq[RigRow] =
  ## Yours here (last opened first), then those only on the pedal (by name, as it lists them).
  for id in rig_order:
    let d = if id == doc.rig_id: doc else: stored_rig(id)
    result.add RigRow(id: id, pedal: pedal_copy(id), name: if d != nil: d.rig_name else: "(unreadable)")
  for r in pedal_rigs():
    let id = r{"id"}.get_str
    if id == "" or id notin rig_order:
      let n = r{"name"}.get_str
      result.add RigRow(pedal: r, name: if n != "": n else: "No name")

proc row_tag(r: RigRow): string =
  ## Only what's in one place is marked; with no pedal's list, nothing is.
  if not pedal_listed(): ""
  elif r.id == "": "Only on the pedal"
  elif r.pedal != nil: ""
  elif r.id in pedal_full: "Only here (the pedal is full)"
  else: "Only here"

proc save_on(p: JsSim, program, config: seq[int], replace: int, done: proc (code: int)) =
  ## `save_rig_on`, one transfer at a time: after an upload on its way, and the next waits
  ## for it (`live_send`).
  if pedal_uploads > 0:
    discard set_timeout(proc () = p.save_on(program, config, replace, done), 150)
    return
  inc pedal_saving
  p.save_rig_on(program, config, replace, proc (code: int) =
    dec pedal_saving
    done(code)
    if pedal_saving == 0 and p == pedal: send_to_pedal())

proc keep_on_pedal() =
  ## The open rig, once the pedal plays it, kept there too: a rig open while connected is
  ## in both places. Saved as the pedal has it if the pedal has no copy of it (one it has,
  ## the pedal keeps up to date itself), or over `keep_replace`. Another rig on the pedal
  ## with its name would go (it keeps one of each name), so this one's renamed first.
  if keep_id == "" or keep_id != doc.rig_id:
    keep_id = ""
    return
  if not pedal_listed() or not pedal_live.live_ok or pedal_live.uploading: return
  let pu = pedal_live.live_upload
  if pu.error != "" or fp_hex(pu.fingerprint) != pedal_live.sent: return    # (not on it yet: after the upload)
  let copy = pedal_copy(doc.rig_id)
  if copy != nil and keep_replace == 0:
    keep_id = ""
    return
  let name = doc.rig_name
  for r in pedal_rigs():
    if r{"name"}.get_str == name and r{"id"}.get_str != doc.rig_id and r{"serial"}.get_int != keep_replace:
      let n = unused_name(name, all_names())
      edit(proc (d: JsonNode) = d["name"] = %n)
      say("Renamed “" & n & "”: the pedal keeps another rig called “" & name & "”.")
      return                                  # (kept once that's on it)
  let replace = if keep_replace != 0: keep_replace elif copy != nil: copy{"serial"}.get_int else: 0
  keep_id = ""
  keep_replace = 0
  let id = doc.rig_id
  let p = pedal
  var prog: seq[int]
  for b in pu.program: prog.add int(b)
  p.save_on(prog, byte_list(pu.config), replace, proc (code: int) =
    if p != pedal: return
    case code
    of 0: pedal_full.keep_it_if(it != id)
    of 12:
      if id notin pedal_full: pedal_full.add id
      oops("The pedal is full, so “" & name & "” is only here. Remove a rig from the pedal to make room.")
    else: oops("“" & name & "” couldn't be kept on the pedal.")
    load_pedal_saved()
    redraw())

proc load_pedal_saved() =
  ## What the pedal keeps, read again (the list shows it).
  if not pedal_keeps(): return
  let p = pedal
  listed_for = doc.rig_id
  p.saved_rigs_of(proc (j: cstring) =
    if p != pedal: return
    pedal_saved = try: parse_json($j) except: new_j_object()
    keep_on_pedal()
    redraw())

proc play_on_pedal(held: Upload, replace = 0) =
  ## The rig just opened, to the pedal: as `held` (what the pedal keeps for it: sent as it
  ## is), else as it is here; then kept there (`keep_on_pedal`, over `replace`).
  let pr = pedal.pedal_rig
  pedal_live = Live(to: pedal, sent: pr.fingerprint, seen: pr.fingerprint)
  if held.config != "":
    pedal_live.key = rig_key(doc)
    pedal_live.held = held
    pedal_live.base = held.config
  pedal_ready = true
  keep_id = doc.rig_id
  keep_replace = replace
  send_to_pedal()
  keep_on_pedal()

proc delete_row(r: RigRow)

proc open_pedal_rig(r: JsonNode) =
  ## One only on the pedal, opened: read off it, it's one of yours now, under its own id
  ## (so the same rig in both places), and the pedal plays it.
  let p = pedal
  let serial = r{"serial"}.get_int
  let name = r{"name"}.get_str
  p.read_saved_rig(serial, proc (config, program: seq[int], ok: bool) =
    if p != pedal: return
    let blob = blob_of(config)
    let fr = if ok: doc_from_pedal(blob) else: FromPedal(error: "unread")
    if fr.doc == nil:
      if OLD_FORMAT in fr.error:                # (nothing reads it: deleting it is all there is to do)
        oops("“" & name & "” on the pedal was saved by an older firmware, so it can't be opened.",
             proc () = delete_row(RigRow(id: "", pedal: r, name: name)), "Delete")
      else: oops("“" & name & "” couldn't be read off the pedal.")
      redraw()
      return
    let id = fr.doc.rig_id
    if id != "" and stored_rig(id) != nil:      # (yours after all: the list was older)
      open_rig(id)
      redraw()
      return
    let fp = fp_hex(blob_fingerprint(blob))
    let t = taken_rig(fr.doc, nil, fp, $fresh_id())
    if t.rig_name in rig_names(): t["name"] = %unused_name(t.rig_name, rig_names())
    var prog: seq[uint8]
    for b in program: prog.add uint8(b and 0xFF)
    let as_kept = id != "" and t.rig_name == fr.doc.rig_name   # (else it goes as it is here, over that one)
    if as_kept: t.note_held(fp)
    syncing = true
    show(t)
    syncing = false
    play_on_pedal(if as_kept: Upload(config: blob, program: prog, fingerprint: blob_fingerprint(blob)) else: Upload(),
                  if as_kept: 0 else: serial)
    redraw())

proc open_row(r: RigRow) =
  open_menu = ""
  if r.id != "": open_rig(r.id)
  elif r.pedal != nil and pedal_listed(): open_pedal_rig(r.pedal)

proc delete_here(id: string, also: proc () = nil) =
  ## Another of yours goes from here (Undo brings it back, and `also`: the pedal's copy).
  let d = stored_rig(id)
  let at = rig_order.find(id)
  storage_drop(cstring(RIG_KEY & id))
  if at >= 0: rig_order.delete at
  save_rigs()
  say("Deleted “" & (if d != nil: d.rig_name else: "that rig") & "”.", proc () =
    if d != nil:
      storage_set(cstring(RIG_KEY & id), cstring(d.pretty))
      rig_order.keep_it_if(it != id)
      rig_order.insert(id, clamp(at, 0, rig_order.len))
      save_rigs()
    if also != nil: also())

proc off_pedal(r: JsonNode, done: proc (back: proc (), gone: bool)) =
  ## One the pedal keeps, deleted there: read first, so `back` saves it there again.
  let p = pedal
  let serial = r{"serial"}.get_int
  p.read_saved_rig(serial, proc (config, program: seq[int], ok: bool) =
    if p != pedal: return
    p.delete_saved_rig(serial, proc (gone: bool) =
      if p != pedal: return
      done(proc () =
        if ok and p == pedal: p.save_on(program, config, 0, proc (code: int) = load_pedal_saved()), gone)
      if gone and doc.rig_id in pedal_full:       # (room made: the open rig the pedal couldn't keep, kept now)
        pedal_full.keep_it_if(it != doc.rig_id)
        keep_id = doc.rig_id
        keep_replace = 0
      load_pedal_saved()
      redraw()))

proc delete_row(r: RigRow) =
  ## A row's Delete: the rig goes from both places (Undo brings it back to both). There's
  ## no deleting it here alone while connected: Remove from pedal is the other way round.
  open_menu = ""
  let name = r.name
  if r.id == "":                                # only on the pedal
    if r.pedal != nil and pedal_listed():
      off_pedal(r.pedal, proc (back: proc (), gone: bool) =
        if gone: say("Deleted “" & name & "” from the pedal.", back)
        else: oops("“" & name & "” couldn't be deleted from the pedal."))
    return
  let here = r.id
  if r.pedal == nil or not pedal_listed():
    if here == doc.rig_id: delete_rig() else: delete_here(here)
    return
  # In both: off the pedal first (so the pedal, switching from it, keeps no copy), then here.
  off_pedal(r.pedal, proc (back: proc (), gone: bool) =
    if not gone:
      oops("“" & name & "” couldn't be deleted from the pedal, so it's kept in both places.")
    elif here == doc.rig_id: delete_rig()       # (Undo opens it again: kept on the pedal as it is here)
    else: delete_here(here, back))

proc remove_from_pedal(r: RigRow) =
  ## Room made on the pedal: the rig stays here, only here now.
  if r.pedal == nil or not pedal_listed(): return
  let name = r.name
  off_pedal(r.pedal, proc (back: proc (), gone: bool) =
    if gone: say("Removed “" & name & "” from the pedal: it's only here now.", back)
    else: oops("“" & name & "” couldn't be removed from the pedal."))

proc rig_row(r: RigRow): VNode =
  let here = r.id != "" and r.id == doc.rig_id
  let tag = row_tag(r)
  let both = r.id != "" and r.pedal != nil and pedal_listed()
  build_html(tdiv(class = "itemrow")):
    button(class = (if here: "item on" else: "item"), `aria-current` = (if here: "true" else: "false"),
           title = (if r.id == "": "Open it here (and keep it here)" else: "")):
      text (if here: "✓ " else: "") & r.name
      if tag != "": small(class = "tag"): text tag
      proc onclick(ev: Event, n: VNode) = open_row(r)
    if both:
      button(class = "item off", title = "From the pedal only: it stays here"):
        text "Remove from pedal"
        proc onclick(ev: Event, n: VNode) = remove_from_pedal(r)
    button(class = "item x", `aria-label` = "Delete " & r.name,
           title = (if both: "Delete it, here and on the pedal" elif r.id == "": "Delete it from the pedal" else: "Delete it")):
      text "×"
      proc onclick(ev: Event, n: VNode) = delete_row(r)

proc open_row_of(): RigRow =
  ## The open rig's row.
  RigRow(id: doc.rig_id, pedal: pedal_copy(doc.rig_id), name: doc.rig_name)

proc name_menu(): VNode =
  let rows = rig_rows()
  build_html(tdiv(class = "menu")):
    label(class = "field"):
      text "Name"
      text_in(doc.rig_name, "Name", proc (v: string) =
        edit(proc (d: JsonNode) = d["name"] = %(if v == "": "My rig" else: v)))
    h6: text "Your rigs"
    for r in rows: rig_row(r)
    if pedal_keeps() and pedal_saved == nil:
      p(class = "menunote"): text "Reading the pedal's rigs…"
    elif rows.any_it(it.id in pedal_full and it.pedal == nil and pedal_listed()):
      p(class = "menunote"): text "The pedal is full: Remove from pedal makes room there."
    hr()
    button_to("+ New rig", proc () = add_rig(new_doc(), "My rig"), "item")
    button_to("Duplicate", proc () = add_rig(doc, doc.rig_name & " copy"), "item")
    button_to("Delete this rig", proc () = delete_row(open_row_of()), "item danger",
              if pedal_listed() and pedal_copy(doc.rig_id) != nil: "Here and on the pedal" else: "")
    h6: text "Examples"
    for k in 0 ..< EXAMPLE_DOCS.len: example_item(k)
    h6: text "File"
    button_to("Open a file…", proc () =
      open_menu = ""
      choose_file(proc (t: cstring) = (open_text($t); redraw())), "item", "Opens as a new rig")
    button_to("Save as a file", proc () =
      open_menu = ""
      download(cstring(slug_file(doc.rig_name) & ".json"), cstring(doc.pretty)), "item")

proc err_shown(): bool =
  ## The compiler's reason the rig can't run, unless a problem says it plainly.
  up.error != "" and not probs.any_it(it.blocks)

proc cant_run(): bool =
  ## The rig can't go to the pedal (an error: the compiler's, or a problem that blocks it);
  ## the pedal runs the last version that could.
  up.error != "" or probs.any_it(it.blocks)

const CANT_RUN = "This rig can't run"

proc deleted(what: string, f: proc (d: JsonNode)) =
  ## Something deleted (Undo brings it back): what used it has its pick
  ## empty, and the toast says so when that made problems.
  let before = probs.len
  edit(f)
  say(what & (if probs.len > before: " What used it needs a new pick (⚠)." else: ""), undo)

proc followers_words(gid, lid, oid: string): string =
  ## " Footswitch 1's Crunch state went too.": switches following the list (State) lose their
  ## state for an option that goes, its color and steps with it.
  var who: seq[string]
  for c in doc{"controls"}.get_elems:
    let (g, p, picks) = c.following_list
    if (g, p) == (gid, lid) and oid in picks: who.add slot_name(c.slot_of) & "'s"
  if who.len == 0: ""
  else: " " & who.join(" and ") & " state for it went too."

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
  of "pad": (Sel(t: "pad", id: parts[1]), pg)
  of "dial": (Sel(t: "dial", id: parts[1]), pg)
  of "page": (Sel(t: "page", id: parts[1]), parts[1])
  of "gear": (Sel(t: "gear", id: parts[1]), pg)
  of "group": (Sel(t: "group", id: parts[1]), pg)
  of "rig", "start", "touched", "power_changed", "timer", "hears": (Sel(t: "rig", id: "0"), pg)
  of "screen": (Sel(t: "screen", id: "0"), pg)     # (the tuner's own steps)
  else: (Sel(), pg)

proc problem_item(pr: Problem): VNode =
  let (s, pg) = problem_sel(pr)
  build_html(button(class = if pr.blocks: "item bad" else: "item")):
    bold: text(if s.t != "": sel_label(s) else: pr.what)
    text " " & pr.text
    proc onclick(ev: Event, n: VNode) =
      open_menu = ""
      if pg != "" and s.t in ["pad", "dial"]: ctl_pages[s.id.split('/')[0]] = pg   # (a controller's page)
      elif pg != "": page = pg
      if s.t != "": select(s.t, s.id)

proc problems_menu(): VNode =
  ## Errors first, in red, under what they mean (the rig can't run); then the notes:
  ## parts left out, labels cut short, what the device hasn't (the rest runs).
  let notes = probs.filter_it(not it.blocks)
  build_html(tdiv(class = "menu wide probsmenu")):
    if cant_run():
      p(class = "warn-box"):
        bold: text CANT_RUN & ": "
        text(if err_shown(): up.error & ". "
             else: "fix what's in red. ")
        text "Till then the pedal runs the last version that could."
    for pr in probs:
      if pr.blocks: problem_item(pr)
    if notes.len > 0 and cant_run(): h6: text "Notes"
    for pr in notes: problem_item(pr)

proc add_gear_clicked() =
  ## New gear: picked for the step asking, if one is, with a part of the kind
  ## it wants; else selected, with Select on (adding is editing: in Play too).
  open_menu = ""
  if group_edit != "":
    say("Finish choosing the group's gear first (Done).")
    return
  if picking != nil and picking.want == W_GROUP:
    say("This step needs a group, not gear.")
    return
  if picking != nil and picking.ctl_ok != nil:
    say("Pick one of the pedal's controls (or Esc).")
    return
  adding = Adding(focus: true)

proc picked_want(): Want =
  ## What the step asking needs of new gear (W_NONE: nothing asks).
  result = if picking != nil: picking.want else: W_NONE
  if result == W_STATE: result = W_ONOFF        # (something with a value: on and off, to start)

proc gear_added(id: string) =
  ## Gear added from Add gear: picked for the step asking, if one is; else selected, with
  ## Select on (adding is editing: in Play too).
  adding = nil
  if picking != nil:
    let p = picking
    picking = nil
    p.done("gear", id)
  else:
    click_use = CLICK_EDIT
    select("gear", id)

proc remember_recent(k: int) =
  ## Device `k` first among the recent (Add gear's Recent: this browser's, the last 6).
  var recent = @[known_devices[k].id]
  for r in ($storage_get(RECENT_GEAR_KEY)).split(','):
    if r != "" and r notin recent and recent.len < 6: recent.add r
  storage_set(RECENT_GEAR_KEY, cstring(recent.join(",")))

proc add_listed(k: int) =
  ## A device from the gear list: new gear with its MIDI and name (or the gear being
  ## filled in), with what the step asking needs if it lacks it; kept among the recent.
  let fill = adding.fill
  let w = picked_want()
  let use = if picking != nil: picking.use else: PU_READ
  var id = fill
  edit(proc (d: JsonNode) =
    if id == "" or d.gear(id) == nil: id = d.add_gear("")
    d.apply_template(id, known_devices[k].id)
    if w != W_NONE and not d.gear(id).can_use(w, use): discard d.add_capability(id, w))
  remember_recent(k)
  gear_added(id)

proc add_starter(tpl: string) =
  ## One set up by hand: a starter (`TEMPLATES`), named as searched.
  let fill = adding.fill
  let name = title_case(adding.query)
  let w = picked_want()
  var id = fill
  edit(proc (d: JsonNode) =
    if id == "" or d.gear(id) == nil: id = d.add_gear(name)
    elif name != "": d.gear(id)["name"] = %name
    d.apply_template(id, tpl)
    if w != W_NONE: discard d.add_capability(id, w))
  gear_added(id)

# --- Add gear: the gear list, searched (gear_picker.nim; ADVANCED-EDITOR.md, "Adding gear") ---

proc focus_picker() {.importjs: "(() => { const i = document.querySelector('.picker input'); if (i) { i.focus(); i.select(); } })()".}
proc on_self(ev: Event): bool {.importjs: "((e) => e.target === e.currentTarget)(#)".}

type PickRow = tuple[device: int, tpl: string]   ## a device of the list (its index), or a starter

proc fits_step(k: int): bool =
  ## Device `k` has what the step asking needs (nothing asks: any).
  let w = picked_want()
  w == W_NONE or listed_gear(k).can_use(w, if picking != nil: picking.use else: PU_READ)

proc picker_sections(): seq[(string, string, seq[PickRow])] =
  ## Add gear's sections: a heading, a line under it, its rows.
  var starters: seq[PickRow]
  for (k, _, _) in TEMPLATES:
    if k != "known": starters.add (-1, k)
  let q = adding.query.strip
  let swap = adding.replace != ""                # Change…: devices only, not the one it is
  let now = if swap: doc.gear(adding.replace).listed_device else: -1
  if swap: starters = @[]
  var devices: seq[PickRow]
  if picking == nil and adding.fill == "" and not swap and
     (q == "" and not drawn.present or q != "" and ("icapn".starts_with(squash_words(q)) or "midicaptain".contains(squash_words(q)) or
                                                   squash_words(q) == "pedal")):
    if pedal == nil: devices.add (-1, "dev:connect")
    for (k, _) in SHIPPED: devices.add (-1, "dev:" & k)
  if devices.len > 0: result.add ("iCap'n", "Where the rig runs", devices)
  if q == "":
    if picking == nil:
      var cs: seq[PickRow]
      for k in controllers(): cs.add (k, "")
      result.add ("Controllers", "The pedal reads and lights them", cs)
    var rs, ps: seq[PickRow]
    for id in ($storage_get(RECENT_GEAR_KEY)).split(','):
      let k = known_device(id)
      if k >= 0 and k != now and fits_step(k): rs.add (k, "")
    if rs.len > 0: result.add ("Recent", "", rs)
    for k in popular():
      if k != now and fits_step(k) and (k, "") notin rs: ps.add (k, "")
    result.add ("Popular", "Or search: " & $known_devices.len & " in the gear list", ps)
    if not swap: result.add ("Set it up yourself", "Not in the list? Start from one of these", starters)
  else:
    var hs: seq[PickRow]
    var hidden = 0
    for h in search(q, ($storage_get(RECENT_GEAR_KEY)).split(','), controllers = picking == nil):
      if h.k == now: continue
      if not fits_step(h.k): inc hidden
      elif hs.len < PICKER_ROWS or adding_all: hs.add (h.k, "")
    if hs.len > 0:
      result.add ("", (if hidden > 0: $hidden & " without what the step needs, hidden" else: ""), hs)
    if swap:
      if hs.len == 0: result.add ("Nothing called “" & q & "” in the gear list", "", hs)
    else:
      result.add ((if hs.len == 0: "Nothing called “" & q & "” in the gear list" else: "Not it?"),
                  "Set it up yourself, named “" & title_case(q) & "”", starters)

proc picker_rows(): seq[PickRow] =
  for (_, _, rows) in picker_sections(): result.add rows

proc connect_now(asked: bool)

proc pick_row(r: PickRow) =
  if r.tpl == "dev:connect":
    adding = nil
    connect_now(true)
  elif r.tpl.starts_with("dev:"):
    adding = nil
    let dv = device_of_json(%*{"key": r.tpl[4 .. ^1]})
    edit(proc (d: JsonNode) = d.set_device(dv))
  elif r.device >= 0 and adding.replace != "":
    let gid = adding.replace
    adding = nil
    replacing = Replacing(gid: gid, k: r.device, plan: replace_plan(doc, gid, r.device))
  elif r.device >= 0: add_listed(r.device)
  else: add_starter(r.tpl)

proc picker_row(r: PickRow, at: int): VNode =
  let hi = adding.hi == at
  if r.device < 0:
    var title, words = ""
    for (k, t, w) in TEMPLATES:
      if k == r.tpl: (title, words) = (t, w)
    if r.tpl == "dev:connect": (title, words) = ("Connect one…", "Your iCap'n, drawn as it is")
    elif r.tpl.starts_with("dev:"):
      let dv = device_of_json(%*{"key": r.tpl[4 .. ^1]})
      title = "iCap'n · " & dv.short_name
      words = (if dv.switches > 0: $dv.switches & " footswitches" else: "no footswitches") &
              (if dv.jacks > 0: " · " & $dv.jacks & " expression pedal" & (if dv.jacks == 1: "" else: "s") else: "") & (if dv.encoder: " · encoder" else: "") &
              (if dv.screen: " · screen" else: " · no screen") & " (" & dv.name & ")"
    return build_html(button(class = "prow starter" & (if hi: " hi" else: ""), `data-row` = $at)):
      bold: text title
      small: text words
      proc onclick(ev: Event, n: VNode) = pick_row(r)
  let dv = known_devices[r.device]
  let back = if is_controller(r.device): lights_back(r.device) else: ""
  build_html(button(class = "prow" & (if hi: " hi" else: ""), `data-row` = $at,
                    title = (if detailed(r.device): "Mapped by us, with its setup" else: "Mapped by OpenMIDI"))):
    span(class = "ptitle"):
      if dv.title.to_lower_ascii.starts_with(dv.brand.to_lower_ascii & " "):
        span(class = "pbrand"): text dv.brand & " "
        bold: text dv.model
      else: bold: text dv.title
      if detailed(r.device): em(class = "badge"): text "Detailed"
    small: text has_line(r.device) & (if back != "": " · " & back else: "")
    proc onclick(ev: Event, n: VNode) = pick_row(r)

proc gear_picker(): VNode =
  let secs = picker_sections()
  var at = 0
  let head = if adding.fill != "": "What is “" & doc.gear(adding.fill).name_of(adding.fill) & "”?"
             elif adding.replace != "": "Change “" & doc.gear(adding.replace).name_of(adding.replace) & "” to…"
             elif picking != nil: "New gear for this step"
             else: "Add gear"
  build_html(tdiv(class = "scrim")):
    tdiv(class = "dialog picker", role = "dialog", `aria-modal` = "true", `aria-label` = head):
      h3: text head
      if picking != nil: p(class = "hint"): text picking.prompt
      input(class = "in", `type` = "search", placeholder = "Search the gear list: Helix, Strymon, MiniLab…",
            value = adding.query, `aria-label` = "Search the gear list"):
        proc oninput(ev: Event, n: VNode) =
          adding.query = $ev.value_of
          adding.hi = 0
          adding_all = false
        proc onkeydown(ev: Event, n: VNode) =
          if adding == nil: return            # (closed by a key before it was drawn again)
          let k = $ev.key_of
          let n_rows = picker_rows().len
          if k == "ArrowDown":
            ev.prevent_default()
            adding.hi = min(adding.hi + 1, n_rows - 1)
          elif k == "ArrowUp":
            ev.prevent_default()
            adding.hi = max(adding.hi - 1, 0)
          elif k == "Enter":
            ev.prevent_default()
            let rows = picker_rows()
            if adding.hi in 0 ..< rows.len: pick_row(rows[adding.hi])
      tdiv(class = "prows"):
        for (title, words, rows) in secs:
          if title != "": h6: text title
          if words != "": p(class = "hint"): text words
          for r in rows:
            picker_row(r, at)
            inc at
        if adding.query.strip != "" and not adding_all and
           search(adding.query.strip, controllers = picking == nil).len > PICKER_ROWS:
          button(class = "btn link"):
            text "Show all"
            proc onclick(ev: Event, n: VNode) = adding_all = true
      tdiv(class = "pfoot"):
        p(class = "hint small"):
          text "From OpenMIDI (Apache-2.0); “Detailed”: mapped by us."
        tdiv(class = "choices row"):                 # (as the other dialogs: Esc too)
          button(class = "btn", title = "Esc"):
            text "Cancel"
            proc onclick(ev: Event, n: VNode) = adding = nil
    proc onclick(ev: Event, n: VNode) =
      if ev.on_self: adding = nil

# --- Change… and Update: gear from the gear list (gear_change.nim) ------------------------------------

proc words_list(xs: seq[string], most = 8): string =
  ## "A, B, C and 4 more"
  if xs.len <= most: xs.join(", ")
  else: xs[0 ..< most].join(", ") & " and " & $(xs.len - most) & " more"

proc unpicked_list(ps: seq[Problem]): VNode =
  build_html(ul(class = "unpicked")):
    for pr in ps:
      let (s, _) = problem_sel(pr)
      li:
        bold: text(if s.t != "": sel_label(s) else: pr.what)
        text " " & pr.text

proc replace_view(): VNode =
  ## What Change… does, before it's done: Cancel or Replace (one edit: Undo).
  let r = replacing
  let g = doc.gear(r.gid)
  let dv = known_devices[r.k]
  let pl = r.plan
  build_html(tdiv(class = "scrim")):
    tdiv(class = "dialog change", role = "dialog", `aria-modal` = "true"):
      h3: text "Replace " & g.name_of(r.gid) & " with " & dv.title & "?"
      p:
        text(if pl.named: "Its name stays “" & pl.name & "”" else: "It's called “" & pl.name & "”")
        text " · Channel " & $pl.channel & " stays."
      if pl.kept.len > 0:
        p:
          bold: text "Carried over: "
          text words_list(pl.kept) & (if pl.more > 0: " (and " & $pl.more & " more it doesn't use yet)" else: "")
      elif pl.more > 0:
        p: text $pl.more & " of its parts carry over; the rig uses none of them yet."
      if pl.lost.len > 0:
        p:
          bold: text "Not on the " & dv.name & ": "
          text words_list(pl.lost)
      if pl.unpicked.len > 0:
        p:
          bold: text "To pick again:"
        unpicked_list(pl.unpicked)
      elif pl.lost.len == 0:
        p: text "Everything the rig uses of it carries over."
      tdiv(class = "choices row"):
        button(class = "btn"):
          text "Cancel"
          proc onclick(ev: Event, v: VNode) = replacing = nil
        button(class = "btn primary"):
          text "Replace"
          proc onclick(ev: Event, v: VNode) =
            let (gid, k) = (r.gid, r.k)
            replacing = nil
            edit(proc (d: JsonNode) = d.replace_device(gid, k))
            remember_recent(k)
            say(doc.gear(gid).name_of(gid) & " is the " & known_devices[k].title & " now.")
    proc onclick(ev: Event, n: VNode) =
      if ev.on_self: replacing = nil

proc open_update(gid: string) =
  ## Update to the list's map: what it lacks picked, what differs (the user's own, maybe) not.
  let items = update_items(doc, gid)
  var picked: seq[string]
  for it in items:
    if it.added: picked.add it.id
  updating = Updating(gid: gid, items: items, picked: picked)

proc update_item(u: Updating, it: UpdateItem): VNode =
  let id = it.id
  build_html(label(class = "uitem")):
    input(`type` = "checkbox", checked = id in u.picked):
      proc onchange(ev: Event, v: VNode) =
        if ev.checked_of:
          if id notin u.picked: u.picked.add id
        else: u.picked.keep_it_if(it != id)
    span:
      bold: text it.name
      if it.what != "": small: text " · " & it.what

proc update_view(): VNode =
  let u = updating
  let g = doc.gear(u.gid)
  let k = g.listed_device
  var after = doc.copy
  after.apply_update(u.gid, u.picked)
  let lost = new_problems(doc, after)
  var adds, diffs: seq[UpdateItem]
  for it in u.items:
    if it.added: adds.add it else: diffs.add it
  build_html(tdiv(class = "scrim")):
    tdiv(class = "dialog change", role = "dialog", `aria-modal` = "true"):
      h3: text "Update " & g.name_of(u.gid) & " to the gear list's map?"
      p: text "What's ticked comes from the list's " & known_devices[k].title & "; the rest stays as it is here."
      tdiv(class = "uitems"):
        if adds.len > 0:
          h6: text "In the list, not here"
          for it in adds: update_item(u, it)
        if diffs.len > 0:
          h6: text "Here otherwise"
          for it in diffs: update_item(u, it)
      if lost.len > 0:
        p:
          bold: text "To pick again:"
        unpicked_list(lost)
      tdiv(class = "choices row"):
        button(class = "btn"):
          text "Cancel"
          proc onclick(ev: Event, v: VNode) = updating = nil
        button(class = "btn primary", disabled = u.picked.len == 0):
          text "Update"
          proc onclick(ev: Event, v: VNode) =
            let (gid, picked) = (u.gid, u.picked)
            updating = nil
            edit(proc (d: JsonNode) = d.apply_update(gid, picked))
    proc onclick(ev: Event, n: VNode) =
      if ev.on_self: updating = nil

proc from_list_box(id: string): VNode =
  ## The gear panel's "From the gear list": the device it came from, its setup notes, Change…
  ## and Update; gear set up by hand, Find it in the gear list…
  let g = doc.gear(id)
  let k = g.listed_device
  if k < 0:
    let said = g{"device"}.get_str
    return build_html(tdiv(class = "fromlist")):
      if said != "":
        p(class = "hint"): text "From the gear list (“" & said & "”), which no longer has it. It still works."
      else:
        p(class = "hint"):
          text "Set up by hand. "
          a(class = "find"):
            text "Find it in the gear list…"
            proc onclick(ev: Event, v: VNode) = adding = Adding(replace: id, focus: true)
  let dv = known_devices[k]
  let setup = known_setup(k)
  let n = update_items(doc, id)
  var adds = 0
  for it in n:
    if it.added: inc adds
  build_html(tdiv(class = "fromlist")):
    h4: text "From the gear list"
    p:
      bold: text dv.title
      if detailed(k):
        em(class = "badge"): text "Detailed"
      else:
        small: text " · from OpenMIDI"
    if setup != "":
      p(class = "notes"): text setup
    tdiv(class = "row"):
      button(class = "btn small", title = "Another device from the gear list in its place"):
        text "Change…"
        proc onclick(ev: Event, v: VNode) = adding = Adding(replace: id, focus: true)
      if n.len > 0:
        button(class = "btn small", title = "The gear list's map differs from this"):
          text "Update to the list's map… (" &
               (if adds > 0: $adds & " new" else: "") & (if adds > 0 and n.len > adds: ", " else: "") &
               (if n.len > adds: $(n.len - adds) & " differ" else: "") & ")"
          proc onclick(ev: Event, v: VNode) = open_update(id)

proc pick_button(): VNode
proc panel_button(): VNode
proc pedal_controls(): VNode

proc add_group_clicked() =
  ## A new group: picked for the step asking, if one is; else selected, with Select on
  ## (adding is editing: in Play too), choosing its gear.
  if group_edit != "": say("Finish choosing the group's gear first (Done).")
  elif picking != nil and picking.ctl_ok != nil: say("Pick one of the pedal's controls (or Esc).")
  elif picking != nil and picking.want != W_GROUP: say("This step needs gear, not a group.")
  else:
    var id = ""
    edit(proc (d: JsonNode) = id = d.add_group())
    if picking != nil:
      let p = picking
      picking = nil
      p.done("group", id)
    else:
      click_use = CLICK_EDIT
      select("group", id)
      group_edit = id

proc empty_rig(): bool =
  ## A rig with nothing yet: no device, no gear, no controls (a new user's first).
  not drawn.present and doc.own_gear_ids.len == 0 and doc{"controls"}.get_elems.len == 0 and
    doc{"groups"}.get_fields.len == 0

const START_EXAMPLE = "clovis-comet"   ## Start a rig's example

proc open_start_example() =
  ## The example, in place of the empty rig it starts from (nothing done to it yet).
  if empty_rig() and past.len == 0:
    storage_drop(cstring(RIG_KEY & doc.rig_id))
    rig_order.keep_it_if(it != doc.rig_id)
  for (id, name, _, text) in EXAMPLE_DOCS:
    if id == START_EXAMPLE: add_rig(parse_json(text), name)

proc start_card(): VNode =
  ## Where the drawing goes, while the rig has nothing: what it runs on, or an example.
  build_html(tdiv(class = "startcard")):
    h3: text "Start a rig"
    p(class = "hint"): text "First what it runs on; then + Gear for what it controls."
    tdiv(class = "choices"):
      button(class = "choice first"):
        bold: text "Connect"
        small: text "Your iCap'n over USB: the rig drawn for it"
        proc onclick(ev: Event, v: VNode) = connect_now(true)
      button(class = "choice"):
        bold: text "Add an iCap'n"
        small: text "From the list: a pedal, or a board of your own"
        proc onclick(ev: Event, v: VNode) = add_gear_clicked()
      button(class = "choice"):
        bold: text "Open an example"
        small: text "Clovis Comet: a whole rig, ready to play"
        proc onclick(ev: Event, v: VNode) = open_start_example()

proc body_class(rel: seq[(string, string)]): string =
  ## The pedal's body: picked, pickable (the Pedal), in a group being chosen.
  if picking != nil: return (if pedal_pickable(): " target" else: "")
  if group_edit != "":     # (the Pedal's own parts: its switches' states are on them, its tuner on the screen)
    return if pedal_in(group_edit): " member" else: ""
  if sel.t == "rig": return " picked"
  if not quiet() and ("rig", "0") in rel: return " rel"
  ""

proc pedal_rest(): seq[VNode] =
  ## The pedal's buttons in its title bar (a short window's, in its tab row): the rig's last
  ## change on its way, Restart, Settings.
  var rest: seq[VNode]
  let going = sending()
  if going != "":
    let v = build_html(span(class = "sending", role = "status", title = "The rig's last change, on its way to the pedal")):
      text going
    rest.add v
  if pedal == nil and fw_pedal == nil and up.error == "":     # (the simulator: a real one restarts itself)
    let v = build_html(button(class = "btn small", title = "Restart the pedal with this rig")):
      text "↻"
      span(class = "words"): text " Restart"
      proc onclick(ev: Event, n: VNode) = restart_sim()
    rest.add v
  let v = build_html(button(class = "btn small" & (if sel.t == "settings": " on" else: ""),
         title = "The rig's settings, and a connected pedal's")):
    text "⚙"
    span(class = "words"): text " Settings"
    proc onclick(ev: Event, n: VNode) =
      if picking == nil and group_edit == "": select("settings", "0")
  rest.add v
  rest

proc pedal_head(dname: string): VNode =
  ## The pedal's title bar: its device, and `pedal_rest`.
  result = band_head("pedal", dname, pedal_rest(), cls = "pedalhead", lead = @[device_menu()])
  if drawn.name != dname: result.set_attr("title", (if folded("pedal"): "Show " else: "Fold away ") & drawn.name)

# A short window (a plugin's, a phone on its side): the left one section at a time, chosen in a
# row of tabs under the top bar (the sections' own title bars hidden), each drawing scaled to fit
# the window's height (`icapFitShort`). A pick shows where its targets are; something added, its section.

proc groups_shown(): bool =
  ## The Groups section is there with a group, or while a group's being picked (+ Group makes one);
  ## a rig with none has none (gear always: nearly every rig has some).
  doc.group_ids.len > 0 or picking != nil and picking.ctl_ok == nil and picking.want == W_GROUP

proc short_tabs_of(): seq[(string, string)] =
  if groups_shown(): result.add ("groups", "Groups")
  result.add [("gear", "Gear"), ("pedal", CAPN)]
  for gid in doc.own_gear_ids:
    if doc.gear(gid).is_controller: result.add (gid, doc.gear(gid).name_of(gid))

proc tab_offers(id: string): bool

proc short_follow() =
  ## The tab shown: a pick's targets' (the pedal's controls, the groups, else the gear), a group
  ## choosing its gear's, else the one chosen (kept), else the pedal.
  if picking != nil and picking != tab_pick:
    short_tab = if picking.ctl_ok != nil: "pedal" elif picking.want == W_GROUP: "groups"
                elif not tab_offers("gear") and tab_offers("pedal"): "pedal" else: "gear"   # (only the Pedal: its body)
  tab_pick = picking
  if group_edit != "" and group_edit != tab_group: short_tab = "gear"
  tab_group = group_edit
  if short_tab == "": short_tab = $storage_get(SHORT_TAB_KEY)
  if short_tabs_of().all_it(it[0] != short_tab): short_tab = "pedal"

proc offers(c: string): bool = c.starts_with("target") or c in ["member", "out"]
  ## An item's class while picking (or choosing a group's gear): one it takes.

proc tab_offers(id: string): bool =
  ## Picking (or choosing a group's gear): a short window's section with something it takes.
  if not choosing(): return false
  case id
  of "groups": doc.group_ids.any_it(offers(item_class("group", it, @[])))
  of "gear": doc.own_gear_ids.any_it(offers(item_class("gear", it, @[])))
  of "pedal":
    pedal_pickable() or screen_binds().len > 0 or group_edit != "" or
      (1 .. drawn.switches).to_seq.any_it(offers(item_class("switch", $it, @[]))) or
      (1 .. drawn.jacks).to_seq.any_it(offers(item_class("exp", $it, @[]))) or
      (drawn.encoder and offers(item_class("enc", "0", @[])))
  else:
    let g = doc.gear(id)
    g != nil and (offers(item_class("gear", id, @[])) or
      g.pads.any_it(offers(item_class("pad", id & "/" & it.part_id, @[]))) or
      (g.dials & g.faders & g.encoders).any_it(offers(item_class("dial", id & "/" & it.part_id, @[]))))

proc short_tab_button(id, name: string): VNode =
  let pick = choosing()
  build_html(button(class = "tab" & (if id == short_tab: " on" else: "") &
                            (if not pick: "" elif tab_offers(id): " offers" else: " none"), role = "tab",
                    `aria-selected` = (if id == short_tab: "true" else: "false"), title = name)):
    text name
    proc onclick(ev: Event, n: VNode) =
      short_tab = id
      storage_set(SHORT_TAB_KEY, cstring(id))

proc short_tabs(): VNode =
  result = build_html(tdiv(class = "shorttabs", role = "tablist")):
    for (id, name) in short_tabs_of(): short_tab_button(id, name)
    span(class = "grow")
    if short_tab == "pedal":
      for r in pedal_rest(): r
    else:
      let g = doc.gear(short_tab)
      if g != nil and g.is_controller:
        for r in pad_link(short_tab, g.dialect == "minilab3"): r

proc banner(): VNode =
  ## Picking (or a group's gear chosen): what to do, in a line (what it can pick is marked), and
  ## Cancel (Done).
  if picking != nil:
    return build_html(tdiv(class = "banner", role = "status")):
      p: text picking.prompt
      button_to("Cancel", proc () = picking = nil)
  if group_edit != "":
    return build_html(tdiv(class = "banner", role = "status")):
      p: text "Click gear to add it to " & doc.group(group_edit).name_of("the group") & " or take it out."
      button_to("Done", proc () = group_edit = "", "btn primary")
  build_html(tdiv(class = "nobanner"))

proc sim_note(): VNode =
  ## Under the pedal's drawing: the simulator loading, failing to, or running the last version
  ## of the rig that could.
  build_html(tdiv(class = "simnote" & (if cant_run(): " bad" else: ""))):
    if cant_run() and sim == nil: text CANT_RUN & " (⚠)"
    elif sim == nil and pedal == nil and sim_load_error != "":
      text "Couldn't load the pedal (" & sim_load_error & ") · "
      a(class = "go", title = "Fetch it again"):
        text "Try again"
        proc onclick(ev: Event, n: VNode) = restart_sim()
    elif sim == nil and pedal == nil and sim_loading: text "Loading the pedal…"
    elif cant_run(): text CANT_RUN & ": the pedal runs the last version that could (⚠)"

proc enc_buttons(): VNode =
  ## The encoder's buttons, under a screen drawn larger (Screen's panel; This device's).
  build_html(tdiv(class = "enc")):
    button(title = (if pedal_home: "Settings" else: "Back"), `data-hold` = "1"):
      verbatim(if pedal_home: SETTINGS_ICON else: BACK_ICON)
    button(title = "Turn left", `data-turn` = "-1"): text "↺"
    button(title = "Press (hold " & (if pedal_home: "for setup)" else: "to go back)"), `data-push` = "1"): text "●"
    button(title = "Turn right", `data-turn` = "1"): text "↻"

proc screen_view(): VNode =
  ## The top of Screen's panel: the screen, larger than on the drawing (the simulator's, or a
  ## connected pedal's mirrored; a device with none, the simulator's as if it had one), and under
  ## it the encoder's buttons.
  build_html(tdiv(class = "sim bigscreen")):
    if pedal != nil and not pedal.has_mirror:
      tdiv(class = "pedalscreen"): text "The pedal's own screen shows this."
    else:
      canvas(id = "screenbig", class = "lcd", width = "240", height = "240",
             title = "Scroll or drag to turn, click to press, hold for setup (or back)")
    enc_buttons()
    if not drawn.screen:
      p(class = "hint"):
        text "The " & drawn.short_name & " has no screen: this is what one would show."

proc body_clicked(ev: Event) =
  ## The pedal's body clicked (or the screen's box), not a switch, a jack or the encoder: Cap'n's
  ## panel; picking, the Pedal; a group's gear chosen, the Pedal in it or out.
  if ev.inside("[data-t]") or ev.inside("button") or ev.inside("input") or ev.inside("label"): return
  # Play: nothing (it has nothing to press), unless ⌘-clicked, or picked for a step or a group.
  if picking == nil and group_edit == "" and not rig_click(ev).select: return
  click_item("rig", "0")

proc pedal_body(rel: seq[(string, string)]): VNode =
  ## The pedal drawn: its switches by row, its jacks and encoder (the STD10's: its screen and
  ## encoder among the switches, as on it).
  let hw = drawn.hardware_layout
  build_html(tdiv(class = "pedal" & (if hw.screen > 0: " hw" else: "") & body_class(rel),
                  title = (if pedal_pickable(): "The pedal itself: click around the switches to pick it"
                           else: "The pedal: click around the switches for its panel"))):
    proc onclick(ev: Event, n: VNode) = body_clicked(ev)
    switch_grid(rel)
    let enc_here = drawn.encoder and hw.screen == 0
    if drawn.jacks > 0 or enc_here:
      tdiv(class = "ctlrow"):
        tdiv(class = "exps"):              # (side by side on the STD10's, stacked otherwise)
          for j in 1 .. drawn.jacks: exp_row(j, rel)
        if enc_here: enc_button(rel)

proc screen_box(rel: seq[(string, string)]): VNode =
  ## The screen in a box of its own, beside a board's switches (where it is on the board isn't
  ## known; on a headless one, the screen it would have), or This device's alone, larger, with
  ## the encoder's buttons under it (as Screen's panel has it): where the rig runs, its menus
  ## reached there. The box is the pedal's body as much as the pedal is.
  let here = not drawn.present
  build_html(tdiv(class = "pedal cpu" & (if here: " here" else: "") & body_class(rel),
                  title = (if pedal_pickable(): "The pedal itself: click around its screen to pick it"
                           else: "Where the rig runs: click around its screen for its panel"))):
    proc onclick(ev: Event, n: VNode) = body_clicked(ev)
    screen_cell()
    if here: enc_buttons()

proc left(): VNode =
  unfold_added()
  short_was = short_window()
  if short_was: short_follow()
  let rel = links(sel)
  let n_probs = probs.len + (if err_shown(): 1 else: 0)
  let busy = choosing()                    # (picking: the bar's buttons off, but what makes one)
  let makes_group = picking != nil and picking.ctl_ok == nil and picking.want == W_GROUP
  let makes_gear = picking != nil and picking.ctl_ok == nil and picking.want != W_GROUP
  result = build_html(section(class = "left", id = "left")):
    tdiv(class = "bar"):
      tdiv(class = "barstart"):                      # (the first row: it gives way, the panel's button never wraps)
        span(class = "brand"): text "iCap'n"
        tdiv(class = "menuwrap rig"):
          button(class = "docname", title = "Your rigs, examples, files", disabled = busy):
            text doc.rig_name & " ▾"
            proc onclick(ev: Event, n: VNode) =
              open_menu = (if open_menu == "name": "" else: "name")
              if open_menu == "name": load_pedal_saved()
          if open_menu == "name": name_menu()
        button(class = "btn icon", title = "Undo (⌘Z)", disabled = past.len == 0 or busy):
          verbatim(UNDO_ICON)
          proc onclick(ev: Event, n: VNode) = undo()
        button(class = "btn icon", title = "Redo (⇧⌘Z)", disabled = future.len == 0 or busy):
          verbatim(REDO_ICON)
          proc onclick(ev: Event, n: VNode) = redo()
        pedal_controls()
        if n_probs > 0:
          tdiv(class = "menuwrap"):
            button(class = "btn probs" & (if cant_run(): " bad" else: ""),
                   title = (if cant_run(): CANT_RUN & ": the pedal runs the last version that could"
                            else: "What won't reach the pedal")):
              text "⚠ " & $n_probs
              proc onclick(ev: Event, n: VNode) = open_menu = (if open_menu == "problems": "" else: "problems")
            if open_menu == "problems": problems_menu()
      panel_button()                                 # (the first row's right end, always: app.css)
      span(class = "grow")
      tdiv(class = "barend"):                        # (wrapped to a second row: at its right)
        if dev:
          a(class = "btn link", href = "../index.html", title = "The document as text (for development)"): text "Text"
        pick_button()
        button(class = "btn" & (if makes_group: " target" else: ""), disabled = busy and not makes_group,
               title = (if makes_group: "A new group, picked" else: "A group: gear set together")):
          text "+ Group"
          proc onclick(ev: Event, n: VNode) = add_group_clicked()
        button(class = "btn" & (if makes_gear: " target" else: ""), disabled = busy and not makes_gear,
               title = (if makes_gear: "New gear, picked" else: "Something you send MIDI to")):
          text "+ Gear"
          proc onclick(ev: Event, n: VNode) = add_gear_clicked()
      if short_was: short_tabs()
      banner()                                       # (picking: under the bar, where it stays in sight)
    if groups_shown():
      tdiv(class = "sec band alt" & band_cls("groups")):
        let ng = doc.group_ids.len
        band_head("groups", "Groups", said = (if ng == 0: "none" else: $ng))
        if not folded("groups"):
          tdiv(class = "pills"):
            if ng == 0: span(class = "empty"): text "No groups yet: + Group makes one"
            for id in doc.group_ids: group_pill(id, rel)
    tdiv(class = "sec band" & band_cls("gear")):
      let ngear = doc.own_gear_ids.len
      band_head("gear", "Gear", said = (if ngear == 0: "none" else: $ngear))
      if not folded("gear"):
        tdiv(class = "chips"):
          for id in doc.own_gear_ids: gear_chip(id, rel)   # (the Pedal's controls are the drawing below)
          if doc.own_gear_ids.len == 0: span(class = "empty"): text "No gear yet"
    tdiv(class = "sec band alt" & band_cls("pedal")):
      pedal_head(CAPN)
      if not folded("pedal"):
        tdiv(class = "fit"):                       # (a short window: scaled to fit)
          if drawn.present:
            if drawn.hardware_layout.screen > 0: pedal_body(rel)
            else:
              tdiv(class = "capn"):                # (its screen to its right: where it is isn't known)
                pedal_body(rel)
                screen_box(rel)
          else:
            screen_box(rel)                        # App: the screen alone, where the rig runs
            if empty_rig(): start_card()
          sim_note()
          page_tabs(PEDAL_ID)
    pad_rows(rel)

# --- the right: the pedal's screen and how things work ----------------------------------------------

proc go_back(k: int) =
  ## Back to an earlier place in the history, scrolled where it was left.
  sel = hist[k]
  back_scroll = sel.scroll
  sel.scroll = 0
  hist.set_len(k)

proc back_link(): VNode =
  ## Back to where it was before (the panel's own title says where it is).
  let k = hist.len - 1
  build_html(a(class = "back", title = "Back")):
    text "‹ " & sel_label(hist[k])
    proc onclick(ev: Event, n: VNode) = go_back(k)

# --- a real pedal: connecting, syncing, and what it does while connected ---------------------------

const PEDAL_SAYS = [("no-sysex", "MIDI access wasn't allowed. Allow it for this site, then connect again."),
                   ("not-found", "No pedal found. Plug it in over USB, then connect again."),
                   ("no-answer", "The pedal didn't answer. Its firmware may be too old to connect."),
                   ("no-webmidi", "Connecting needs Chrome or Edge."),
                   ("insecure", "Connecting needs the editor over https."),
                   ("no-firmware", "Couldn't load what connecting needs. Check the internet connection, then connect again.")]

proc pedal_rig(p: JsSim): PedalRig =
  let r = try: parse_json($p.pedal_rig_of) except: new_j_object()
  PedalRig(id: r{"id"}.get_str, version: r{"version"}.get_str, fingerprint: r{"fingerprint"}.get_str,
           edited: r{"edited"}.get_bool)

proc store_rig(d: JsonNode) =
  ## Another rig kept in the editor, not opened.
  storage_set(cstring(RIG_KEY & d.rig_id), cstring(d.pretty))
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



proc copy_choice(pl: SyncPlan, serial: int) =
  ## The dialog's choice for a rig the pedal keeps another version of (opened here while
  ## connected; it plays another): the version kept goes to the pedal, and is the one it keeps.
  let pd = sync_pedal_doc
  let live = pedal.pedal_rig.fingerprint
  if pl.keep_editor: store_rig(kept_rig(doc, all_names() & @[pd.rig_name], $fresh_id()))   # renamed, a new id
  if pl.take:                                     # the pedal's: here (an undo step), and played as it keeps it
    let t = taken_rig(pd, doc, sync_pedal_fp, doc.rig_id)
    t.note_held(fp_hex(blob_fingerprint(sync_pedal_blob)))
    syncing = true
    commit(t)
    syncing = false
    play_on_pedal(Upload(config: sync_pedal_blob, program: sync_pedal_prog, fingerprint: blob_fingerprint(sync_pedal_blob)))
  else:                                           # this one: played, and kept over the pedal's
    pedal_live = Live(to: pedal, sent: live, seen: live)
    play_on_pedal(Upload(), serial)
  redraw()

proc run_choice(action: SyncAction) =
  ## The dialog's choice, step by step (connect.nim's `plan`).
  let pl = plan(action)
  let pd = sync_pedal_doc
  let copy = sync_copy
  sync_copy = 0
  sync_open = false
  if (pl.take or pl.open or pl.save) and pd == nil:
    if sync_pedal_old: oops(PEDAL_RIG_OLD)
    else: oops("The pedal's rig couldn't be read. Connect again to try once more.")
    return
  if copy != 0:
    copy_choice(pl, copy)
    return
  var names = rig_names()
  if pd != nil: names.add pd.rig_name
  if pl.keep_editor: store_rig(kept_rig(doc, names, $fresh_id()))     # renamed, a new id
  syncing = true
  if pedal_live == nil or pedal_live.to != pedal: pedal_live = Live(to: pedal)
  if pl.take:
    let t = taken_rig(pd, doc, sync_pedal_fp, doc.rig_id)
    if t.rig_id == doc.rig_id: commit(t)          # the same rig: an undo step
    else:                                         # another: it stands in for this one, kept above
      storage_drop(cstring(RIG_KEY & doc.rig_id))
      rig_order.keep_it_if(it != doc.rig_id)
      show(t)
  if pl.open:
    let t = taken_rig(pd, nil, sync_pedal_fp, $fresh_id())
    t["name"] = %unused_name(t.rig_name, rig_names())
    show(t)
  if pl.save:                                     # kept here, not opened: this one goes
    let t = taken_rig(pd, nil, sync_pedal_fp, $fresh_id())
    t["name"] = %unused_name(t.rig_name, rig_names())
    store_rig(t)
    say("“" & t.rig_name & "” is in your rigs; the pedal plays “" & doc.rig_name & "”.")
  syncing = false
  pedal_live.sent = sync_pedal_fp                 # what it holds, decided on
  pedal_live.seen = pedal.pedal_rig.fingerprint
  pedal_live.base = sync_pedal_blob
  if pl.take or pl.open:                          # it has that one already: never sent back
    pedal_live.key = rig_key(doc)
    pedal_live.held = Upload(config: sync_pedal_blob, program: sync_pedal_prog,
                             fingerprint: blob_fingerprint(sync_pedal_blob))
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
  let dropped = pr.id != "" and pr.id == deleted_rig
  deleted_rig = ""
  let copy = if pr.id != doc.rig_id: pedal_copy(doc.rig_id) else: nil
  if pr.id != doc.rig_id and (dropped or pedal_rig_kept(pr, stored_rig(pr.id)) or
                              not connecting and pedal_copy(pr.id) != nil) and copy != nil:
    # Nothing's lost on the pedal (the rig it plays is yours as it has it, or it keeps
    # a copy of it, which it brings up to date as this one takes its place), and it keeps
    # a version of this one: the same, it goes; another, which is kept is asked.
    let pu = upload(doc)
    let held = doc.held_fp
    let kind = doc.sync_case(if held != "": held else: fp_hex(pu.fingerprint),
                             PedalRig(id: copy{"id"}.get_str, version: copy{"version"}.get_str,
                                      fingerprint: copy{"fingerprint"}.get_str, edited: copy{"edited"}.get_bool))
    let p = pedal
    let serial = copy{"serial"}.get_int
    if kind == SC_SAME and (held == "" or held == fp_hex(pu.fingerprint)):
      play_on_pedal(Upload())
      redraw()
      return
    p.read_saved_rig(serial, proc (config, program: seq[int], ok: bool) =
      if p != pedal: return
      let blob = blob_of(config)
      var prog: seq[uint8]
      for b in program: prog.add uint8(b and 0xFF)
      if kind == SC_SAME:                         # taken from it, unchanged since: what it keeps is what goes
        if ok: play_on_pedal(Upload(config: blob, program: prog, fingerprint: blob_fingerprint(blob)))
        else: play_on_pedal(Upload())
        redraw()
        return
      let r = if ok: doc_from_pedal(blob) else: FromPedal(error: "unread")
      sync_pedal_doc = r.doc
      sync_pedal_old = OLD_FORMAT in r.error
      sync_pedal_blob = blob
      sync_pedal_fp = if ok: fp_hex(blob_fingerprint(blob)) else: copy{"fingerprint"}.get_str
      sync_pedal_prog = prog
      sync_copy = serial
      sync_dlg = sync_dialog(kind, doc, r.doc, rig_names())
      sync_open = true
      redraw())
    return
  if pr.id != doc.rig_id and (dropped or pedal_rig_kept(pr, stored_rig(pr.id)) or
                              not connecting and pedal_copy(pr.id) != nil):
    # The pedal's rig is in this editor's rigs as it has it (or the pedal keeps a copy of
    # it, which it brings up to date first): nothing's lost, so the rig open here goes to
    # it (connecting, opening or making another).
    pedal_live = Live(to: pedal, sent: pr.fingerprint, seen: pr.fingerprint)
    pedal_ready = true
    send_to_pedal()
    if connecting and not dropped:
      let was = stored_rig(pr.id).rig_name
      say("Connected. The pedal plays “" & doc.rig_name & "”" &
          (if was != doc.rig_name: " (“" & was & "” is in your rigs)." else: "."))
    redraw()
    return
  if connecting and pr.id != "" and pr.id != doc.rig_id and pr.id in rig_order and stored_rig(pr.id) != nil:
    syncing = true
    open_rig(pr.id)               # the pedal's rig is one of these: decide against it
    syncing = false
  let pu = upload(doc)
  let held = doc.held_fp                      # taken from it, unchanged since: what it holds
  let kind = doc.sync_case(if held != "": held else: fp_hex(pu.fingerprint), pr)
  pedal_live = Live(to: pedal, sent: pr.fingerprint, seen: pr.fingerprint)   # (nothing to take)
  case kind
  of SC_SAME:
    pedal_live.base = pu.config
    if held != "" and held != fp_hex(pu.fingerprint):
      # Taken from it: what it holds is what goes (not this split again).
      let p = pedal
      let l = pedal_live
      p.read_rig(proc (config, program: seq[int], ok: bool) =
        if p != pedal or l != pedal_live: return
        if ok and fp_hex(blob_fingerprint(blob_of(config))) == held:
          var prog: seq[uint8]
          for b in program: prog.add uint8(b and 0xFF)
          l.base = blob_of(config)
          l.key = rig_key(doc)
          l.held = Upload(config: in_step(l.base), program: prog, fingerprint: blob_fingerprint(l.base))
          l.mark = pr.edited                  # (still "edited" there: say they're in step)
        pedal_ready = true
        say("Connected. The pedal has this rig.")
        send_to_pedal()
        redraw())
      return
    pedal_ready = true
    say("Connected. The pedal has this rig.")
    keep_on_pedal()
  of SC_FACTORY:
    pedal_ready = true
    send_to_pedal()
    say("Connected. This rig was sent to the pedal.")
  else:
    let p = pedal
    p.read_rig(proc (config, program: seq[int], ok: bool) =
      if p != pedal: return
      let r = if ok: doc_from_pedal(blob_of(config)) else: FromPedal(error: "unread")
      sync_pedal_doc = r.doc
      sync_pedal_old = OLD_FORMAT in r.error
      sync_pedal_blob = blob_of(config)
      sync_pedal_fp = if ok: fp_hex(blob_fingerprint(sync_pedal_blob)) else: pr.fingerprint
      sync_pedal_prog = @[]
      for b in program: sync_pedal_prog.add uint8(b and 0xFF)
      sync_dlg = sync_dialog(kind, doc, r.doc, rig_names())
      sync_open = true
      redraw())

proc pedal_input(kind: string, index, value: int) =
  ## A real pedal's stream: its menus' edits come here. (Its presses and its
  ## page: `pedal_event`, as the simulator's.)
  case kind
  of "config":
    if (value and 1) != 0 and pedal_live != nil:    # changed in its menus: taken here
      pedal_live.menus_changed()
    if (value and 2) != 0: load_pedal_settings()
  else: discard
  redraw()

# --- MIDI devices on this computer, passed to and from the pedal (pedal.js: setThru) or, with none ----------
# connected, the simulator (pedal.js: LocalMidi) ----------------------------------------------------------------

var
  thru_ports: seq[(string, bool, bool)]   ## (name, has an input, has an output): the other ports, as last seen
  thru_seen = ""                          ## their names, to redraw when they change

proc thru_choices(): JsonNode =
  result = try: parse_json($storage_get(THRU_KEY)) except: new_j_object()
  if result.kind != JObject: result = new_j_object()

proc thru_by_default(name: string): bool =
  ## A port named as a controller in the rig is (a MiniLab 3's "Minilab3 MIDI", an "MPK mini IV"), but
  ## never one that goes on elsewhere (its DIN THRU) or is a DAW's (MCU/HUI, ALV).
  let n = squash_words(name)
  if n.len == 0 or ["thru", "mcu", "hui", "alv", "din"].any_it(n.contains(it)): return false
  for gid in doc.own_gear_ids:
    let g = doc.gear(gid)
    if not g.is_controller: continue
    let w = squash_words(g.name_of(gid))
    if w.len >= 3 and n.contains(w): return true
    if g.dialect == "minilab3" and n.contains("minilab3"): return true

proc thru_on(name: string): bool =
  let c = thru_choices(){name}
  if c != nil and c.kind == JBool: c.get_bool else: thru_by_default(name)

proc sim_plays(): bool =
  ## The simulator plays the rig: no pedal connected or being looked for (nor the plugin's, whose
  ## MIDI is its host's).
  pedal == nil and local_midi != nil

proc sync_thru() =
  ## Every second (and as the rig or a choice changes): the ports passed to whichever plays the rig,
  ## never both, and the Settings list kept up with what's plugged in.
  var ports: seq[(string, bool, bool)]
  let on_pedal = pedal != nil and pedal_state == "connected"
  let json =
    if on_pedal: $pedal.thru_ports_of
    elif sim_plays() and $local_midi.local_state == "ready": $local_midi.thru_ports_of
    else: "[]"
  try:
    for x in parse_json(json):
      ports.add (x{"name"}.get_str, x{"input"}.get_bool, x{"output"}.get_bool)
  except: discard
  var want: seq[cstring]
  for (n, i, o) in ports:
    if i and o and thru_on(n): want.add cstring(n)
  # (The one not playing let go first: the app's MIDI gives both the same ports.)
  if local_midi != nil: local_midi.set_thru(if sim_plays(): want else: @[])
  if on_pedal: pedal.set_thru(want)
  let seen = ports.map_it(it[0]).join("\n")
  thru_ports = ports
  if seen != thru_seen:
    thru_seen = seen
    redraw()

proc set_thru_choice(name: string, on: bool) =
  var c = thru_choices()
  if on == thru_by_default(name): c.delete(name) else: c[name] = %on
  if c.len == 0: storage_drop(THRU_KEY) else: storage_set(THRU_KEY, cstring($c))
  sync_thru()

proc start_local_midi() =
  ## The devices for the simulator: taken at once only where MIDI's already allowed (never asked on load).
  if not have_pedal_js() or in_plugin(): return
  local_midi = new_local_midi(
    proc (bytes: seq[int]) =
      if sim_plays() and sim != nil: discard sim.send_midi(bytes),
    proc () =
      sync_thru()
      redraw())
  discard set_timeout(proc () = local_midi.local_check, 0)   # (once the page has drawn)

proc thru_section(): VNode =
  let state = if pedal_state == "connected" or local_midi == nil: "ready" else: $local_midi.local_state
  build_html(tdiv):
    h4:
      text "MIDI devices on this computer"
      info("Ticked, a device gets the MIDI the pedal sends, and what it sends plays the pedal, as if " &
           "plugged into it: the connected pedal or, with none, the simulator.")
    case state
    of "none":
      hint(if $local_midi.local_reason == "insecure": "Needs the editor over https."
           else: "Needs Chrome or Edge.")
    of "ask", "asking", "denied":
      if state == "denied":
        hint("MIDI isn't allowed for this site: allow it in the browser's site settings.")
      else:
        hint("The browser asks before the editor can reach them.")
      button(class = "btn small", disabled = state == "asking"):
        text "Allow MIDI"
        proc onclick(ev: Event, v: VNode) = local_midi.local_allow
    of "ready":
      var any = false
      for (n, i, o) in thru_ports:
        if not (i and o): continue
        any = true
        let name = n
        label(class = "field"):
          input(`type` = "checkbox", checked = thru_on(name)):
            proc onchange(ev: Event, v: VNode) = set_thru_choice(name, ev.checked_of)
          text name
      if not any: hint("None plugged in.")
    else: discard

proc pedal_changed(state: cstring, p: JsSim) =
  case $state
  of "connected":
    pedal = p
    fw_pedal = nil
    pedal_state = "connected"
    pedal_saved = nil
    if fw_progress < 0: fw_dlg = nil          # (updated by hand, and plugged back in)
    if sim != nil and sim != pedal: sim.halt()     # one simulator at a time: the pedal's the pedal
    sim = nil
    pedal_page = -1
    restart_sim()
    pedal.link_mode("playing")      # (the pedal plays while the editor's connected: always)
    if not pedal_listening:
      pedal_listening = true
      pedal.link_subscribe(pedal_event)
    let pb = try: parse_json($p.pedal_board_of) except: new_j_object()
    pedal_rows = try: pedal_setting_rows(pb) except: @[]
    pedal_device_known = pb.len > 0
    if pedal_device_known: pedal_device = device_of_json(pb)
    load_pedal_settings()
    pedal_full = @[]
    keep_id = doc.rig_id                         # (the rig open as it connects: kept there too)
    keep_replace = 0
    if p.keeps_rigs:                             # what it keeps, read first: the list is both places'
      p.saved_rigs_of(proc (j: cstring) =
        if p != pedal or pedal_state != "connected": return
        pedal_saved = try: parse_json($j) except: new_j_object()
        listed_for = doc.rig_id
        pedal_sync(connecting = true)
        adopt_device()
        redraw())
    else:
      pedal_sync(connecting = true)
      adopt_device()
    sync_thru()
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
  if asked: storage_drop(PEDAL_OFF_KEY)
  pedal_state = "connecting"
  connect_pedal(proc (cols: seq[cstring]) =
    var any = false
    for i in 0 ..< min(drawn.switches, cols.len):
      if leds[i] != $cols[i]:
        leds[i] = $cols[i]
        any = true
    if any: redraw(),
    pedal_changed,
    proc (words: cstring) =                  # an input, a setting or a screen it didn't get
      if pedal != nil and pedal_state == "connected":
        oops($words)
        redraw(),
    proc (reason: cstring) =
      if $reason == "": return
      if pedal_state == "connecting": pedal_state = ""
      if asked and $reason == "no-answer":
        # Something's there but doesn't speak this protocol: older firmware.
        fw_dlg = %*{"kind": "old", "firmware": {"editor": parse_json($carried_firmware())}}
      elif asked:
        var words = "Couldn't connect to the pedal."
        for (k, w) in PEDAL_SAYS:
          if k == $reason: words = w
        oops(words)
      redraw())
  redraw()

proc disconnect() =
  ## Let the pedal go; the simulator takes over, booted with the rig as it is.
  let p = pedal
  storage_set(PEDAL_OFF_KEY, "1")           # (reloading doesn't connect again)
  if fw_pedal != nil: fw_pedal.halt()
  fw_pedal = nil
  pedal = nil
  pedal_state = ""
  pedal_ready = false
  pedal_listening = false
  pedal_live = nil
  sync_open = false
  pedal_rows = @[]
  pedal_settings = nil
  pedal_saved = nil
  pedal_full = @[]
  keep_id = ""
  sync_copy = 0
  if p != nil: p.halt()
  sim = nil
  restart_sim()
  sync_thru()                               # (the devices passed to the simulator now)
  redraw()

proc sync_choice_button(k: int, c: SyncChoice): VNode =
  ## (Its own proc: a closure made in a loop would run the last choice.)
  let action = c.action
  build_html(button(class = if k == 0: "choice first" else: "choice")):
    bold: text c.label
    small: text c.detail
    proc onclick(ev: Event, v: VNode) = run_choice(action)

proc sync_view(): VNode =
  build_html(tdiv(class = "scrim")):
    tdiv(class = if sync_dlg.loud: "dialog loud" else: "dialog", role = "dialog", `aria-modal` = "true"):
      h3: text sync_dlg.title
      p: text sync_dlg.text
      tdiv(class = "choices"):
        for k, c in sync_dlg.choices: sync_choice_button(k, c)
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

const FLASH_BY_HAND = "Unplug the pedal, then hold its BOOTSEL button while you plug it back in. " &
                    "A drive called RPI-RP2 appears: copy the firmware file onto it. The pedal restarts " &
                    "and connects again by itself."

proc fw_bar(): VNode =
  build_html(tdiv(class = "bar")).styled("width:" & $int(fw_progress * 100) & "%")

proc firmware_view(): VNode =
  ## The pedal runs other firmware than this editor carries: update it, or
  ## say how to by hand.
  let kind = fw_dlg{"kind"}.get_str("")
  let f = fw_dlg{"firmware"}
  let can = f{"pedal"}{"canUpdate"}.get_bool(false) and fw_pedal != nil
  build_html(tdiv(class = "scrim")):
    tdiv(class = "dialog", role = "dialog", `aria-modal` = "true"):
      if fw_progress >= 0:
        h3: text "Updating the pedal"
        p: text "Keep it plugged in. It restarts when it's done."
        tdiv(class = "progress"): fw_bar()
      elif kind == "old":
        h3: text "The pedal didn't answer"
        p: text "It probably has older firmware, which can't be updated from here. This editor needs " &
                fw_words(f{"editor"}) & "."
        p: text FLASH_BY_HAND
        tdiv(class = "choices"):
          button(class = "choice first"):
            bold: text "Download the firmware"
            small: text "The file to copy onto the pedal"
            proc onclick(ev: Event, v: VNode) = download_firmware(proc (words: cstring) =
              oops("Couldn't download the firmware: " & $words); redraw())
        button(class = "btn link"):
          text "Close"
          proc onclick(ev: Event, v: VNode) = (fw_dlg = nil; redraw())
      else:
        h3: text "The pedal needs a firmware update"
        p: text "The pedal runs " & fw_words(f{"pedal"}) & "; this editor needs " &
                fw_words(f{"editor"}) & ". Nothing is sent to it till then."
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
            proc onclick(ev: Event, v: VNode) = download_firmware(proc (words: cstring) =
              oops("Couldn't download the firmware: " & $words); redraw())
        if f{"pedal"}{"layoutChanged"}.get_bool(false):
          p: text "This update can't go over USB: update it by hand, once. Its rig and settings stay."
        elif f{"pedal"}{"bootOld"}.get_bool(false):
          p: text "This update can't go over USB: update it by hand, once (its rig, settings and saved rigs " &
                  "stay). After that, updates go over USB again."
        elif f{"pedal"}{"updater"}.get_bool(false):
          p: text "The pedal is part way through an update: update it to finish. Left alone, it goes back to " &
                  "its old firmware."
        elif f{"pedal"}{"resize"}.get_bool(false) and can:
          p: text "This firmware takes more room: saved rigs in its way are moved, and stay. It may restart twice."
        if not can: p: text FLASH_BY_HAND
        button(class = "btn link"):
          text "Disconnect"
          proc onclick(ev: Event, v: VNode) = (fw_dlg = nil; disconnect())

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

# The details of each kind of thing.

proc option_pairs(l: JsonNode): seq[(string, string)] =
  for o in l.options: result.add (o{"id"}.get_str, o.name_of("?"))

proc action_pairs(g: JsonNode, prefix = ""): seq[(string, string)] =
  for x in g.actions: result.add (x.part_id, prefix & x.name_of("?"))

proc target_button(key, prompt: string, w: Want, t, id: string, done: proc (t, id: string),
                   no_memory = false, use = PU_READ, part_done: proc (gid, pid: string) = nil,
                   shown = "", part = ""): VNode =
  ## Click, then pick gear (the Pedal too, unless `no_memory`: on the pedal
  ## drawing) or a group on the left. `part_done`: a part at once, picked on
  ## the drawing (a switch's states, or the one part a switch acts on).
  ## `shown`: what it says it has, when not the gear's name.
  let target = if t == "group": doc.group(id) else: doc.gear(id)
  let mem = t != "group" and target.is_memory
  let empty_words = if w == W_GROUP: "Pick a group…" else: "Pick gear…"
  build_html(button(class = "pickbtn" & (if target == nil: " empty" else: "") & (if mem: " mem" else: "") &
                           (if picking != nil and picking.key == key: " active" else: ""),
                   title = "Click, then pick on the left", `data-pk` = key)):
    text(if shown != "": shown elif target != nil: target.name_of(id) else: empty_words)
    proc onclick(ev: Event, v: VNode) =
      # (What it can pick is marked on the left: the banner says what it's for, and + Gear or + Group.)
      let words = case w
        of W_ONOFF: "Pick gear to turn on and off"
        of W_OPTIONS: "Pick gear with options"
        of W_ACTION: "Pick gear with actions"
        of W_KNOB: "Pick gear with a knob"
        of W_STATE: "Pick gear"
        of W_PAD: "Pick gear with pads"
        else: "Pick a group"
      start_pick(key, words & (if w == W_GROUP: ", or + Group for a new one." else: ", or + Gear for new gear."),
                 w, (if id == "": @[] else: @[(t, id)]), false, done, no_memory, use, part_done, part)

proc part_choice_shown(g: JsonNode, kind: string, use: PartUse): bool =
  ## Which of its parts, beside the gear: the Pedal's, gear's knobs and
  ## actions always, other parts when it has two or more of the kind.
  g != nil and (g.is_memory or g.use_parts(kind, use).len >= 2 or kind in [KNOBS, ACTIONS, PADS])

proc part_choice_shown(g: JsonNode, kind: string, use: PartUse, pid: string): bool =
  ## The same, and whenever the part it had is gone (to pick again).
  part_choice_shown(g, kind, use) or (g != nil and g.find_in(kind, pid) == nil and g.use_parts(kind, use).len > 0)

proc part_picker(key, prompt: string, w: Want, gid, pid: string, gear_done: proc (gid: string),
                 part_done: proc (pid: string), no_memory = false, use = PU_READ,
                 both_done: proc (gid, pid: string) = nil): VNode =
  ## Gear (picked on the left), then which of its parts (`use`: those a
  ## picker offers); or both at once on the pedal drawing (`both_done`, else
  ## the gear then the part).
  let g = doc.gear(gid)
  let kind = kind_of(w)
  var both = both_done
  if both == nil:
    both = proc (gid, pid: string) =
      gear_done(gid)
      part_done(pid)
  build_html(span(class = "parts")):
    target_button(key, prompt, w, "gear", gid, proc (t, id: string) = gear_done(id), no_memory, use, both, part = pid)
    if part_choice_shown(g, kind, use, pid):
      let here = g.find_in(kind, pid)
      let none = if here == nil or not here.part_ok(use): @[("", "Pick one…")] else: @[]
      let pairs = g.part_pairs(kind, use).filter_it(it[0] == pid or not g.find_in(kind, it[0]){"follows"}.get_bool(false))
      choice(pid, none & pairs, prompt & ": which", part_done)     # (a switch following X: X itself, not a second name)

type SourceEdit = proc (f: proc (d, v: JsonNode): JsonNode)
  ## Changes a value: `f` gets it and gives the new one.

proc source_editor(key, prompt: string, v: JsonNode, self_read: JsonNode, heard: bool, lo, hi: int,
                   upd: SourceEdit): VNode =
  ## Where a value comes from: a number, stepping, a knob or a number (the
  ## Pedal's too: its brightness, its battery), what came in; all but a
  ## number optionally scaled (0–127 over lo–hi).
  let k = v.source_kind
  if k in ["gear_on", "option"]:                       # (written by "Undo these when let go")
    return build_html(span(class = "hint")): text doc.source_text(v)
  let b = v.source_base
  let (sc, slo, shi) = v.scaled_of
  var kinds: seq[(string, string)]
  if k == "": kinds.add ("", "Something else")
  for (x, t) in SOURCE_KINDS:
    if x == k or x in ["number", "knob"] or (x == "step" and self_read != nil) or
       (x in ["note", "velocity", "channel"] and heard): kinds.add (x, t)
  proc rebase(f: proc (b: JsonNode): JsonNode) =
    upd(proc (d, v: JsonNode): JsonNode =
      let (sc, lo, hi) = v.scaled_of
      with_scale(f(v.source_base), sc, lo, hi))
  build_html(span(class = "source")):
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
      part_picker(key & ":src", prompt, W_KNOB, b["knob"].get_str, b["part"].get_str, proc (id: string) =
        rebase(proc (b: JsonNode): JsonNode = %*{"knob": id, "part": doc.gear(id).first_part(KNOBS)}),
        proc (x: string) =
          rebase(proc (b: JsonNode): JsonNode =
            b["part"] = %x
            b))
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

proc step_kinds(kind: string, depth: int): seq[(string, string)] =
  let paged = doc.page_ids.len > 1
  let grouped = doc.group_ids.len > 0
  for (v, t) in STEP_KINDS:
    if v != kind and v in ["page", "next_page", "prev_page"] and not paged: continue   # (a rig with pages)
    if v != kind and v in ["apply", "clear", "store"] and not grouped: continue     # (a rig with groups)
    if v == kind or v != "if" or depth < MAX_DEPTH: result.add (v, t)

proc steps_changed(d, c: JsonNode, fresh = false, was = true) =
  ## After a step changed: the light follows (`was`: it followed the first
  ## step before). A switch with no light keeps none, unless it just got its
  ## first step; a light of its own stays; one starting with a condition has
  ## nothing to follow, so its light stays too.
  if c{"on"}{"press"}{0}.conditional: return
  if (c{"light"} != nil and was) or (fresh and c{"light"} == nil): d.auto_light(c)

proc steps_any(c: JsonNode): bool =
  ## It does something when pressed.
  c{"on"}{"press"}.get_elems.len > 0

type StepList = object
  ## Steps being edited: a control's (its slot, and its list: "press",
  ## "release", "doubletap", "held:<n>"), or one of the rig's own (`root`:
  ## "start", "touched", "timer:<id>", "hears:<n>"); `path` goes into a
  ## step's branch (an If's "then" or "else"), step by step; `depth`: how
  ## many Ifs deep, an Else if no deeper than its If.
  s: Slot
  evn: string
  root: string
  path: seq[(int, string)]
  depth: int
  skip: int          ## its first steps not shown (a state's link to what it follows: `link_skip`)

proc ctl_steps(s: Slot, evn = "press"): StepList = StepList(s: s, evn: evn)

proc child(at: StepList, k: int, key: string): StepList =
  result = at
  result.skip = 0
  result.path.add (k, key)
  inc result.depth

proc hop(at: StepList, k: int): StepList =
  ## An If's Else, holding its Else if: no deeper.
  result = at
  result.skip = 0
  result.path.add (k, "else")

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
    result = a{key}

proc doc_steps_of(root: string): StepList = StepList(root: root, evn: root)

proc edit_steps(at: StepList, f: proc (d, xs: JsonNode)) =
  if at.root != "":
    edit(proc (d: JsonNode) =
      d.pin_state_from(d.control_of_root(at.root))      # (a state's steps: its control's State stays)
      let xs = d.doc_steps(at.root)
      f(d, nested(xs, at.path))
      tidy_steps(xs)
      if xs.len == 0 and at.root in ["start", "touched", "power_changed"]: d.drop at.root
      if at.root.is_part_steps: d.tidy_part_steps(at.root))
  else:
    edit_ctl(at.s, proc (d, c: JsonNode) =
      let had = c.steps(at.evn).len
      let was = d.follows(c)
      f(d, nested(c.steps(at.evn), at.path))
      tidy_steps(c.steps(at.evn))
      if at.evn == "press": d.steps_changed(c, fresh = had == 0, was = was)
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
proc listen_capture(kind: cstring, cb: proc (ev: Event)) {.importjs: "icapListen(#, #, {capture: true, passive: false})".}
proc drag_begin(el: Element, x, y: float): int {.importjs: "window.icapDrag.begin(#, #, #)".}
proc drag_move(x, y: float): int {.importjs: "window.icapDrag.move(#, #)".}
proc drag_finish(): int {.importjs: "window.icapDrag.end()".}

const DRAG_PX = 5.0         ## movement before a press becomes a drag
const DRAG_TOUCH_MS = 350   ## on touch, held still this long first (else it scrolls)

var
  drag_lists: seq[StepList]   ## this render's step lists, by their rows' data-list
  drag: tuple[armed, on, touch, ready: bool, el: Element, kind, id: string, at: StepList,
              k: int, x0, y0: float, timer: int]
  drag_swallow = false        ## the click that ends a drag isn't a click
  kl_pick = (-1, -1)          ## the knob layout's switch picked to swap (the slot's index, the switch)
  kl_swap: proc (a, b: int)   ## swaps two of the knob layout's switches (the slot it shows)

proc drag_reset() =
  if drag.timer >= 0: clear_timeout(drag.timer)
  drag.armed = false
  drag.on = false
  drag.timer = -1

proc drag_down(ev: Event) =
  if picking != nil or group_edit != "" or ev.button_of != 0: return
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
      if drag.armed: drag.ready = true, DRAG_TOUCH_MS)

proc drag_moved(ev: Event) =
  if not drag.armed: return
  let x = ev.client_x
  let y = ev.client_y
  if not drag.on:
    if abs(x - drag.x0) + abs(y - drag.y0) < DRAG_PX: return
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
    if to != doc.own_gear_ids.find(id): edit(proc (d: JsonNode) = d.move_gear(id, to))
  of "group":
    if to != doc.group_ids.find(id): edit(proc (d: JsonNode) = d.move_group(id, to))
  of "page":
    let (owner, pid) = page_split(id)
    if to != doc.page_index(pid, owner): edit(proc (d: JsonNode) = d.move_page_to(pid, to, owner))
  of "step":
    let k = drag.k
    let to = to + drag.at.skip                # (the rows shown: past its link)
    if to != k: edit_steps(drag.at, proc (d, xs: JsonNode) = xs.move_item(k, to))
  of "kl":                       # the knob layout's switches: swapped
    let src = parse_int(id)
    if to >= 0 and to != src and kl_swap != nil:
      kl_pick = (-1, -1)
      kl_swap(src, to)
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
  build_html(tdiv(class = "order")):
    button(class = "btn small", disabled = i <= 0):
      text "‹ Earlier"
      proc onclick(ev: Event, v: VNode) = move(i - 1)
    button(class = "btn small", disabled = i >= n - 1):
      text "Later ›"
      proc onclick(ev: Event, v: VNode) = move(i + 1)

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
          if is_builtin_part(gid, pid): text "%"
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

proc light_step(key, prompt: string, a: JsonNode, heard: bool, upd: proc (f: proc (d, x: JsonNode))): VNode =
  ## Set a light: which switch, its color (a palette color, off, or one
  ## from a value), how bright.
  let c = a{"color"}
  let ckind = if c.kind == JInt: "color" elif c.kind == JString: "off" else: "from"
  let level = a{"level"}
  let lv = if level == nil: FULL_LEVEL elif level.kind == JInt: level.get_int else: FULL_LEVEL
  build_html(span(class = "lightstep")):
    text "switch"
    source_editor(key & ":sw", prompt & ": switch", a{"switch"}, nil, heard, 1, drawn.switches,
      proc (f: proc (d, v: JsonNode): JsonNode) = upd(proc (d, x: JsonNode) = x["switch"] = f(d, x{"switch"})))
    choice(ckind, @[("color", "a color"), ("off", "off"), ("from", "a color by number")], prompt & ": color",
      proc (v: string) =
        upd(proc (d, x: JsonNode) =
          case v
          of "off": x["color"] = %"off"
          of "from": x["color"] = %*{"palette": 1}
          else: x["color"] = %DEFAULT_LIT))
    if ckind == "from":
      source_editor(key & ":col", prompt & ": color number", c["palette"], nil, heard, 1, doc.colors,
        proc (f: proc (d, v: JsonNode): JsonNode) =
          upd(proc (d, x: JsonNode) = x["color"]["palette"] = f(d, x["color"]["palette"])))
    if ckind != "off":
      text "brightness"
      source_editor(key & ":lv", prompt & ": brightness", (if level == nil: %FULL_LEVEL else: level), nil, heard,
        0, 100, proc (f: proc (d, v: JsonNode): JsonNode) =
          upd(proc (d, x: JsonNode) =
            let n = f(d, (if x{"level"} == nil: %FULL_LEVEL else: x["level"]))
            if n.kind == JInt and n.get_int == FULL_LEVEL: x.drop "level" else: x["level"] = n))
      if level == nil or level.kind == JInt: text "%"
    if ckind == "color":
      tdiv(class = "swatches-row"):
        swatches(c.get_int, lv, "Color ", proc (n: int) = upd(proc (d, x: JsonNode) = x["color"] = %n))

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
      of "start", "stop":
        timer_choice(a{"timer"}.get_str, prompt, proc (id: string) =
          upd(proc (d, x: JsonNode) = x["timer"] = %id))
      of "page":
        let l = doc.gear(PEDAL_ID).list_part(PEDAL_PAGE)
        if l != nil:
          choice(a{"option"}.get_str, (if l.option(a{"option"}.get_str) == nil: @[("", "Pick a page…")] else: @[]) &
                 option_pairs(l), prompt & ": which page", proc (v: string) =
            upd(proc (d, x: JsonNode) = x["option"] = %v))
      of "next_page", "prev_page": discard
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
            if is_builtin_part(sg, sp) and a{"value"}.kind == JInt: text "%"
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
    tdiv:
      button_to("+ Add a step", proc () =
        edit_steps(at, proc (d, xs: JsonNode) =
          xs.add new_step(first_step_kind(at.root))), if at.path.len > 0: "btn small" else: "btn")

proc percent_in(value: int, aria: string, commit_to: proc (v: int), lo = 1): VNode =
  build_html(span(class = "pct")):
    num_in(value, aria, commit_to, lo, 100)
    text "%"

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

# --- a light depending on an option -----------------------------------------------------

proc by_row(s: Slot, tag: string, o: JsonNode, e: JsonNode): VNode =
  ## One option's light: dark, a color, or lit while a condition holds.
  let oid = o{"id"}.get_str
  let name = o.name_of(oid)
  let kind = if e == nil or (e.kind == JString and e.get_str == "off"): "dark"
             elif e.kind == JObject and e{"when"} != nil: "cond"
             elif e.is_read("pad"): "pad"
             else: "color"
  var kinds = @[("dark", "Dark"), ("color", "A color"), ("cond", "While…")]
  if kind == "pad" or doc.first_pad[0] != "": kinds.add ("pad", "A pad's color")
  build_html(tdiv(class = "branch")):
    tdiv(class = "bname"): text name
    tdiv(class = "lit-when"):
      choice(kind, kinds, "Its LED on " & name,
        proc (v: string) =
          picking = nil
          edit_ctl(s, proc (d, c: JsonNode) = d.set_by_entry(c, oid, v)))
      if kind == "cond":
        cond_editor("light:" & tag & ":" & oid, e{"when"}, "Its LED on " & name,
          proc (f: proc (d, x: JsonNode): JsonNode) =
            edit_ctl(s, proc (d, c: JsonNode) =
              let x = c["light"]["colors"][oid]
              x["when"] = f(d, x{"when"})))
      if kind == "pad":
        part_picker("light-by-pad:" & tag & ":" & oid, "Its LED on " & name, W_PAD, e["pad"].get_str,
          e["part"].get_str,
          proc (id: string) = edit_ctl(s, proc (d, c: JsonNode) =
            c["light"]["colors"][oid] = %*{"pad": id, "part": d.gear(id).first_part(PADS)}),
          proc (v: string) = edit_ctl(s, proc (d, c: JsonNode) = c["light"]["colors"][oid]["part"] = %v),
          no_memory = true)
    if kind notin ["dark", "pad"]:
      look_editor(look_of(e), "Its LED on " & name, proc (k: Look) =
        edit_ctl(s, proc (d, c: JsonNode) = d.set_by_look(c, oid, k)), with_off = kind == "cond")

proc light_if_editor(s: Slot, tag: string, c: JsonNode): VNode =
  ## If… (a condition, its color), each Else if (its condition, its color), Otherwise (off).
  let l = c["light"]
  let k = look_of(l)
  build_html(tdiv(class = "iflight")):
    tdiv(class = "branch"):
      tdiv(class = "bname"): text "If"
      tdiv(class = "lit-when"):
        cond_editor("light:" & tag, l["when"], "Its LED", proc (f: proc (d, x: JsonNode): JsonNode) =
          edit_ctl(s, proc (d, c: JsonNode) = c["light"]["when"] = f(d, c["light"]{"when"})))
      look_editor(k, "Its LED", proc (k: Look) =
        edit_ctl(s, proc (d, c: JsonNode) = c["light"].put_look(k)), with_off = false)
    for n, e in c.light_elifs:
      tdiv(class = "branch"):
        tdiv(class = "bname"): text "Else if"
        tdiv(class = "lit-when"):
          cond_editor("light:" & tag & ":elif" & $n, e{"when"}, "Its LED, Else if " & $(n + 1),
            proc (f: proc (d, x: JsonNode): JsonNode) =
              edit_ctl(s, proc (d, c: JsonNode) =
                let x = c["light"]["elif"][n]
                x["when"] = f(d, x{"when"})))
          button(class = "x", title = "Remove this Else if"):
            text "✕"
            proc onclick(ev: Event, v: VNode) =
              picking = nil
              edit_ctl(s, proc (d, c: JsonNode) = c.remove_light_elif(n))
        look_editor(look_of(e), "Its LED, Else if " & $(n + 1), proc (k: Look) =
          edit_ctl(s, proc (d, c: JsonNode) = c.set_elif_look(n, k)), with_off = false)
    tdiv: button_to("+ Else if", proc () = edit_ctl(s, proc (d, c: JsonNode) = d.add_light_elif(c)), "btn small")
    look_editor(k, "Its LED", proc (k: Look) =
      edit_ctl(s, proc (d, c: JsonNode) = c["light"].put_look(k)), lit = false, off_label = "Otherwise")

proc by_light_editor(s: Slot, tag: string, c: JsonNode): VNode =
  ## Which list the light depends on (gear's, or the Pedal's), and each of its options' light.
  let l = c["light"]
  let (gid, pid) = c.light_by
  let key = "light-by:" & tag
  build_html(tdiv(class = "bylight")):
    tdiv(class = "lit-when"):
      text "On"
      part_picker(key, "Its LED", W_OPTIONS, gid, pid,
        proc (id: string) = edit_ctl(s, proc (d, c: JsonNode) = d.set_light_by(c, id)),
        proc (v: string) = edit_ctl(s, proc (d, c: JsonNode) = d.set_light_by(c, gid, v)))
    for o in doc.gear(gid).list_part(pid).options: by_row(s, tag, o, l{"colors"}{o{"id"}.get_str})

proc rgb_hex(rgb: int): string = "#" & rgb_color(rgb).to_hex

proc flip(s: var seq[string], key: string) =
  let k = s.find(key)
  if k >= 0: s.delete k else: s.add key

proc edit_knob_row(s: Slot, gid, kid, words: string, on, full: bool, named: bool,
                   own, auto: string, color, rgb: int): VNode =
  ## A knob holding the switch can edit: ticked, it does; its color then (its own palette
  ## `color`, else its place's; `rgb` as shown), and while each knob gets a switch, the
  ## name its switch shows (`own`; empty: `auto`, the box's placeholder).
  let key = "kcol:" & $s.index & "/" & gid & "/" & kid
  proc set_entry(f: proc (x: JsonNode)) =
    edit_ctl(s, proc (d, c: JsonNode) =
      var xs = d.edit_knobs(c).copy
      for x in xs:
        if x{"gear"}.get_str == gid and x{"part"}.get_str == kid: f(x)
      c["edit_knobs"] = xs)
  build_html(tdiv):
    tdiv(class = "krow"):
      label(class = "field"):
        input(`type` = "checkbox", checked = on, disabled = not on and full):
          proc onchange(ev: Event, v: VNode) =
            let want_it = ev.checked_of
            edit_ctl(s, proc (d, c: JsonNode) =
              var xs = new_j_array()
              for e in d.edit_knobs(c):
                if not (e{"gear"}.get_str == gid and e{"part"}.get_str == kid): xs.add e
              if want_it: xs.add %*{"gear": gid, "part": kid}
              c["edit_knobs"] = xs)
      if on:
        let dot = build_html(button(class = "pswatch", title = "Its color while editing",
                                    `aria-label` = words & ": its color")):
          proc onclick(ev: Event, v: VNode) = open_rows.flip(key)
        discard dot.styled("background:" & rgb_hex(rgb))
        dot
      span(class = "grow"): text words
      if on and named:
        text_in(own, words & ": its switch's name", proc (v: string) =
          set_entry(proc (x: JsonNode) =
            if v == "": x.drop "label" else: x["label"] = %v.to_upper_ascii),
          "in short", auto, label_chars())
    if on and key in open_rows:
      tdiv(class = "kcolor"):
        swatches(color, FULL_LEVEL, "Color ", proc (n: int) =
          set_entry(proc (x: JsonNode) = x["color"] = %n))
        button(class = "btn small" & (if color <= 0: " on" else: "")):
          text "Automatic"
          proc onclick(ev: Event, v: VNode) = set_entry(proc (x: JsonNode) = x.drop "color")

proc knob_cell(sw, k: int, name, full: string, rgb: int): VNode =
  ## A knob's switch in the layout, in its knob's color as the pedal shows it.
  let hex = "#" & rgb_color(rgb).to_hex
  let ink = if ((rgb shr 16) and 0xFF) * 3 + ((rgb shr 8) and 0xFF) * 6 + (rgb and 0xFF) < 1300: "#fff" else: "#000"
  result = build_html(span(class = "klsw knob", title = "Footswitch " & $(sw + 1) & ": " & full)):
    text knob_label(name, label_chars())
  discard result.styled("background:" & hex & ";border-color:" & hex & ";color:" & ink)

proc doc_knob_layout(s: Slot, c: JsonNode): KnobLayout =
  ## Where the arrows and knob switches are while this switch edits its knobs: the rig's
  ## places, else the board's.
  let (arrows, places) = doc.edit_places(c)
  knob_layout_for(s.index, doc.edit_knobs(c).len, arrows, places)

proc swap_knob_places(s: Slot, a, b: int) =
  ## Swaps what switches `a` and `b` (0-based) do while `s` edits its knobs; the rig then
  ## places all of them (the arrows and every knob's switch).
  edit_ctl(s, proc (d, c: JsonNode) =
    let (arrows, places) = d.edit_places(c)
    let lay = knob_layout_for(s.index, d.edit_knobs(c).len, arrows, places)
    if lay.down < 0: return
    proc moved(x: int): int = (if x == a: b elif x == b: a else: x)
    c["edit_arrows"] = %*[moved(lay.down) + 1, moved(lay.up) + 1]
    var xs = d.edit_knobs(c).copy
    for k, e in xs.get_elems:
      if k < lay.knobs.len: e["switch"] = %(moved(lay.knobs[k]) + 1) else: e.drop "switch"
    c["edit_knobs"] = xs)

proc knob_layout_view(s: Slot, c: JsonNode): VNode =
  ## The pedal's switches while this one edits its knobs: the arrows, a
  ## switch per knob (with the name it shows), and itself. Any but itself
  ## moves: pressed and let go on another, or clicked and then another, the two swap.
  let names = doc.edit_knob_shorts(c)
  let full = doc.edit_knob_names(c)
  let rgbs = doc.edit_knob_rgbs(c)
  let lay = doc_knob_layout(s, c)
  let held = s.index - 1
  let idx = s.index
  kl_swap = proc (a, b: int) = swap_knob_places(s, a, b)
  proc movable(n: VNode, sw: int): VNode =
    n.set_attr("data-kl", $sw)
    n.set_attr("data-drag", "kl")
    n.set_attr("data-id", $sw)
    if kl_pick == (idx, sw): n.class = cstring($n.class & " picked")
    n
  let custom = c{"edit_arrows"} != nil or doc.edit_knobs(c).get_elems.any_it(it{"switch"} != nil)
  build_html(tdiv):
    tdiv(class = "kl" & (if lay.down >= 0: " moves" else: "")):
      for row in board_rows():
        tdiv(class = "klrow"):
          for sw in row:
            let (r, k) = lay.role(held, sw)
            case r
            of KR_HELD:
              span(class = "klsw held", title = "Footswitch " & $(sw + 1) & ": tap to finish"):
                text(if label_text(c) != "": label_text(c) else: $(sw + 1))
            of KR_DOWN:
              movable(build_html(span(class = "klsw arrow", title = "Footswitch " & $(sw + 1) & ": turns it down")) do:
                verbatim(TURN_DOWN_ICON), sw)
            of KR_UP:
              movable(build_html(span(class = "klsw arrow", title = "Footswitch " & $(sw + 1) & ": turns it up")) do:
                verbatim(TURN_UP_ICON), sw)
            of KR_KNOB:
              movable(knob_cell(sw, k, names[k], full[k], rgbs[k]), sw)
            else:
              movable(build_html(span(class = "klsw", title = "Footswitch " & $(sw + 1))), sw)
    if lay.down < 0:
      hint("Hold it (" & secs_text(doc.hold_ms) & "), then turn the encoder; press the encoder for the next knob.")
    else:
      hint("Hold it (" & secs_text(doc.hold_ms) & "): ↺ ↻ turn the value" &
           (if lay.knobs.len > 0: ", the named switches pick the knob" elif names.len > 1: "; press the encoder for the next knob" else: "") &
           ". Tap it again to finish.")
      tdiv(class = "hint"):
        text "Drag one onto another, or click two, to swap them."
        if custom:
          text " "
          a:
            text "Back to the board's places"
            proc onclick(ev: Event, v: VNode) =
              kl_pick = (-1, -1)
              edit_ctl(s, proc (d, c: JsonNode) =
                c.drop "edit_arrows"
                if c{"edit_knobs"} != nil:
                  for e in c["edit_knobs"]: e.drop "switch")

proc edit_knobs_form(s: Slot, c: JsonNode): VNode =
  ## Which knobs holding the switch edits: up to `EDIT_KNOBS_MAX`, of the gear it acts on,
  ## each with its switch's name when each gets a switch.
  var options: seq[(string, string, string)]      # gear, knob, words
  var gear = 0
  for id in doc.edit_knobs_targets(c):             # (the Pedal's aren't edited from a switch)
    let g = doc.gear(id)
    inc gear
    for k in g.knobs:
      if not g.is_number(k): options.add (id, k.part_id, doc.ref_text(id, k.part_id))
  let now = doc.edit_knobs(c)
  let auto = doc.auto_knob_shorts(c)
  let rgbs = doc.edit_knob_rgbs(c)
  let named = now.len >= 2 and doc_knob_layout(s, c).knobs.len > 0
  proc at(g, k: string): int =
    for i, e in now.get_elems:
      if e{"gear"}.get_str == g and e{"part"}.get_str == k: return i
    -1
  build_html(tdiv):
    if options.len == 0:
      hint(if gear == 0: "It edits the knobs of the gear its steps act on: none yet."
           elif gear == 1: "The gear it acts on has no knobs."
           else: "None of the gear it acts on has knobs.")
    else:
      tdiv(class = "knames"):
        for (g, k, words) in options:
          let i = at(g, k)
          edit_knob_row(s, g, k, words, i >= 0, now.len >= EDIT_KNOBS_MAX, named,
                        (if i >= 0: now[i]{"label"}.get_str else: ""),
                        (if i >= 0: knob_label(auto[i], label_chars()) else: ""),
                        (if i >= 0: now[i]{"color"}.get_int(0) else: 0),
                        (if i >= 0: rgbs[i] else: 0))
      if named:
        hint("Each knob's switch label, up to " & $label_chars() & " characters (empty: from its name).")
      if now.len > 0: knob_layout_view(s, c)

proc mirror_key(me: Slot): string = "same:" & me.kind & ":" & $me.index & ":" & me.pad

proc picking_mirror(me: Slot): bool =
  ## What `me` mirrors being picked (Mirrors…, clicked): its mode the one shown on, the others off.
  picking != nil and picking.key == me.mirror_key

proc mode_button(s: Slot, mode, title, words: string, now: string): VNode =
  build_html(button(class = if mode == now and not picking_mirror(s): "on" else: "")):
    bold: text title
    small: text words
    proc onclick(ev: Event, v: VNode) =
      if mode == now:
        if picking_mirror(s): picking = nil        # (Mirrors… picked, then not: as it was)
        return
      let before = doc.control(s, page_of(s))
      let was = if before == nil: nil else: before.copy
      var lost = ""
      if now == "mirror": picking = nil
      edit_ctl(s, proc (d, c: JsonNode) =
        if now == "mirror": d.set_same(s, Slot(), page_of(s))   # (its own again, empty)
        case mode
        of "continuous":
          if c.has_states: d.from_states(c)
          c.drop "start"
          if c{"on"} != nil:
            c["on"].drop "press"
            c["on"].drop "release"
            if c["on"].len == 0: c.drop "on"
        of "toggle":
          if c{"on"}{"change"} != nil: c["on"].drop "change"
          c.drop "curve"                        # (a continuous pedal's)
          d.set_mode(c, "toggle")
          discard c.steps("press")
        else: discard
        if c{"light"} != nil or c.has_states: d.auto_light(c)
        lost = d.lost_words(was, c))
      if lost != "":
        say("What it did on " & lost & " doesn't fit " & title & ", so it went: Undo brings it back.", undo)

proc mode_of(c: JsonNode, continuous: bool): string =
  ## "continuous" (a jack moving knobs), "states", "momentary" (two states:
  ## pressed, let go), "toggle" (plain steps on each press).
  if continuous and c{"on"}{"press"} == nil and not c.has_states: "continuous"
  elif c.has_states: c.states_mode
  else: "toggle"

proc event_title(d, c: JsonNode, ev: string): string =
  case ev
  of "release": "On release"
  of "doubletap": "On double-tap"
  else: "On hold (" & secs_text(d.held_ms(c, parse_int(ev[5 .. ^1]))) & ")"

proc when_adds(c: JsonNode): seq[(string, string)] =
  ## (When held is Holding it's: Its own steps.)
  result = @[("", "+ Event…")]
  if c{"on"}{"release"}.get_elems.len <= c.release_skip: result.add ("release", "On release")
  if c{"on"}{"doubletap"} == nil: result.add ("doubletap", "On double-tap")

proc event_block(s: Slot, tag: string, c: JsonNode, ev: string): VNode

proc holding_block(s: Slot, tag: string, c: JsonNode, knobs: bool): VNode =
  ## Holding it (ADVANCED-EDITOR.md, "Holding a switch"): Nothing, Edits its
  ## knobs (`knobs`: a footswitch), Its own steps, Keeps it only while held.
  let h = c.holding
  var choices = @[("", "None")]
  if knobs: choices.add ("knobs", "Edit knobs")
  choices.add ("steps", "Run steps")
  choices.add ("while_held", "Momentary")
  let secs = secs_text(doc.hold_ms)
  build_html(tdiv):
    h4:
      text "Hold"
      info("What holding the switch past the hold time (" & secs & ", in Settings) does:\n" &
           "None: nothing more; a hold is just a press.\n" &
           (if knobs: "Edit knobs: while it's held, the encoder adjusts the knobs of the gear it acts on.\n" else: "") &
           "Run steps: a hold runs steps of its own.\n" &
           "Momentary: a tap latches as usual; held past the hold time, it goes back when let go.")
    tdiv(class = "field"):
      choice(h, choices, "Hold", proc (v: string) =
        var ok = true
        edit_ctl(s, proc (d, c: JsonNode) = ok = d.set_holding(c, v))
        if not ok:
          say(if v == "knobs": "None of the gear it acts on has knobs to edit."
              else: "Momentary needs something to go back to: a state (State: Internal or Follows), " &
                    "or a first step that toggles something."))
    case h
    of "knobs":
      hint("Held (" & secs & "), it edits these knobs.")
      edit_knobs_form(s, c)
    of "steps":
      for ev in c.event_keys:
        if ev.starts_with("held:"): event_block(s, tag, c, ev)
      if c{"on"}{"hold"}.get_elems.len > 0:
        hint("Held, it does its hold steps (from the file it came in).")
      tdiv: button_to("+ Longer hold", proc () =
        edit_ctl(s, proc (d, c: JsonNode) = d.add_held(c)), "btn small")
    of "while_held":
      hint("A tap " & (if c.has_states: "goes to its next state" else: "turns it on or off") &
           "; held (" & secs & "), it goes back on release.")
    else:
      hint("A hold is just a press.")
    if knobs and c{"edit_knobs"}.get_elems.len > 0 and c.hold_used != "":   # (from a file: both)
      hint("It also has knobs to edit, which a hold can't do as well.")
      tdiv: button_to("Untick its knobs", proc () =
        edit_ctl(s, proc (d, c: JsonNode) = c.drop "edit_knobs"), "btn small")

proc event_block(s: Slot, tag: string, c: JsonNode, ev: string): VNode =
  ## One of a switch's other lists: When let go, double-tapped, held. (When let go with only Hold:
  ## Momentary's step, never shown: none.)
  let skip = if ev == "release": c.release_skip else: 0
  if skip > 0 and c{"on"}{"release"}.get_elems.len <= skip: return build_html(tdiv())
  build_html(tdiv(class = "eventbox")):
    tdiv(class = "evhead"):
      h4: text event_title(doc, c, ev)
      if ev.starts_with("held:"):
        let k = parse_int(ev[5 .. ^1])
        text_in(secs_text(doc.held_ms(c, k)), "Held for", proc (v: string) =
          let ms = parse_secs(v)
          if ms < 100 or ms > 60000: (say("A time in seconds, like 0.5 or 2."); redraw())
          else: edit_ctl(s, proc (d, c: JsonNode) =
            if ms == d.hold_ms: c["on"]["held"][k].drop "ms" else: c["on"]["held"][k]["ms"] = %ms), "in secs")
      button(class = "x", title = "Remove these steps"):
        text "✕"
        proc onclick(ev2: Event, n: VNode) =
          edit_ctl(s, proc (d, c: JsonNode) =
            if ev.starts_with("held:"):
              c["on"]["held"].elems.delete parse_int(ev[5 .. ^1])
              if c["on"]["held"].len == 0: c["on"].drop "held"
            elif skip > 0: c["on"][ev] = %*[c["on"][ev][0]]     # (Hold: Momentary's stays)
            else: c["on"].drop ev)
    if ev == "doubletap":
      hint("Instead of its press steps, which then wait " & secs_text(DOUBLETAP_MS) & " to tell.")
    if ev.starts_with("held:") and c{"on"}{"held"}{parse_int(ev[5 .. ^1])}{"ms"} == nil:
      hint("The rig's hold time (Settings).")
    steps_editor(StepList(s: s, evn: ev, skip: skip), tag)

proc part_steps_block(root, title: string): VNode =
  ## A part's own steps: what giving it this value does, wherever that's
  ## done from (a step, a group); not when it's only remembered.
  build_html(tdiv(class = "eventbox partsteps")):
    tdiv(class = "evhead"): h4: text title
    steps_editor(doc_steps_of(root), root)

proc part_steps_add(root, words: string): VNode =
  ## "+ When chosen": the part's first step.
  button_to(words, proc () = edit(proc (d: JsonNode) = d.doc_steps(root).add new_step(first_step_kind(root))), "btn small")

proc has_part_steps(root: string): bool = doc.read_doc_steps(root).get_elems.len > 0

proc state_row(s: Slot, k: int, momentary, colors: bool, follow = false): VNode =
  ## One state: its color (a switch's), name, and When chosen steps. `follow`: following
  ## something, its name that one's, its steps past its link.
  let c = doc.control(s, page_of(s))
  let x = c["states"][k]
  let sid = states_list_id(c)
  let root = "do:" & PEDAL_ID & "/" & sid & "/" & x{"id"}.get_str
  let key = "state:" & sid & "/" & $k
  proc upd(f: proc (x: JsonNode)) = edit_ctl(s, proc (d, c: JsonNode) = f(c["states"][k]))
  let (sc, sl) = doc.state_shade(x)
  build_html(tdiv(class = "eventbox state")):
    tdiv(class = "evhead statehead"):
      if colors:
        let dot = build_html(button(class = "pswatch" & (if sc == 0: " dark" else: ""), title = "Its color")):
          proc onclick(ev: Event, v: VNode) = open_rows.flip(key)
        discard dot.styled("background:" & (if sc == 0: "transparent" else: doc.shade_hex(sc, sl)))
        dot
      if follow:
        span(class = "statename"): text x.name_of(x{"id"}.get_str)
      else:
        text_in(x.name_of(""), "State name", proc (v: string) =
          upd(proc (x: JsonNode) = (if v == "": x.drop "name" else: x["name"] = %v)), "in")
      span(class = "hint"):
        text(if momentary: (if k == 0: "let go (it starts here)" else: "while held")
             elif not follow and doc.starts_at(c) == x{"id"}.get_str: "it starts here" else: "")
      if not momentary and not follow and c["states"].len > 1:
        button(class = "x", title = "Remove this state"):
          text "✕"
          proc onclick(ev: Event, v: VNode) =
            let oid = x{"id"}.get_str
            deleted("Took out " & x.name_of(oid) & "." & followers_words(PEDAL_ID, sid, oid),
                    proc (d: JsonNode) = d.remove_state(d.control(s, page_of(s)), k))
    if colors and key in open_rows:
      tdiv(class = "statecolor"):
        swatches(x{"color"}.get_int(0), FULL_LEVEL, "Color ", proc (n: int) =
          upd(proc (x: JsonNode) = x.set_state_look(n, x{"level"}.get_int(FULL_LEVEL), x{"dim"}.get_bool(false))))
        tdiv(class = "lit-when"):
          let how = if sc == 0: "off" elif x{"dim"}.get_bool(false): "dim" elif x{"level"} != nil: "level" else: "full"
          choice(how, @[("full", "Full"), ("dim", "The rig's (" & $doc.rig_off_level & "%)"), ("level", "Set…"), ("off", "0%")],
                 "How bright", proc (v: string) =
            upd(proc (x: JsonNode) =
              let col = if x{"color"}.get_int(0) > 0: x["color"].get_int else: DEFAULT_LIT
              case v
              of "off": x.set_state_look(0, FULL_LEVEL, false)
              of "dim": x.set_state_look(col, FULL_LEVEL, true)
              of "level": x.set_state_look(col, 50, false)
              else: x.set_state_look(col, FULL_LEVEL, false)))
          if how == "level":
            percent_in(x{"level"}.get_int(FULL_LEVEL), "Its brightness", proc (v: int) =
              upd(proc (x: JsonNode) = x.set_state_look(x{"color"}.get_int(DEFAULT_LIT), v, false)))
    let skip = c.link_skip
    if doc.read_doc_steps(root).get_elems.len > skip:
      var at = doc_steps_of(root)
      at.skip = skip
      steps_editor(at, root)
    else: tdiv: part_steps_add(root, "+ Step")
    if (k > 0 or not momentary) and not follow:     # (following: a state naming a group would stop it)
      if x{"group"} != nil or (key & "/g") in open_rows:
        tdiv(class = "field"):
          text "Names the group"
          choice(x{"group"}.get_str, @[("", "None")] & doc.group_ids.map_it((it, doc.group(it).name_of(it))),
                 "Names the group", proc (v: string) =
            upd(proc (x: JsonNode) = (if v == "": x.drop "group" else: x["group"] = %v)))
          info("An Apply group or Clear group step can take “the group a list names”: the group named by " &
               "whichever state the switch is in, so one step follows the switch.")

proc states_options(s: Slot, c: JsonNode, momentary: bool, let_go = "released", follow = false): VNode =
  ## A control that remembers its own state: with two, back to the first
  ## when let go (pressed, the second; the old Momentary); else where it starts.
  let names = c["states"].get_elems.map_it((it{"id"}.get_str, it.name_of(it{"id"}.get_str)))
  build_html(tdiv):
    if c["states"].len == 2 or momentary:
      label(class = "field"):
        input(`type` = "checkbox", checked = momentary):
          proc onchange(ev: Event, v: VNode) =
            let on = ev.checked_of
            edit_ctl(s, proc (d, c: JsonNode) = d.to_states(c, on))
        text "Momentary"
        info("Pressed, it goes to " & c["states"][^1].name_of("the second") & "; " & let_go & ", back to " &
             c["states"][0].name_of("the first") & ": it's there only while held, every press. " &
             "(Hold: Momentary is the other kind: a tap latches, a hold goes back when let go.)")
    if not momentary and not follow:              # (following: where what it follows starts)
      tdiv(class = "field"):
        text "Initial state"
        choice(doc.starts_at(c), names, "Initial state", proc (v: string) =
          edit_ctl(s, proc (d, c: JsonNode) = d.set_starts_at(c, v)))
        info("Its state at power-on. Its steps don't run then.")

proc states_editor(s: Slot, momentary, colors: bool, follow = false): VNode =
  ## A control's states, each with its color, name and steps; + state (not `follow`ing something:
  ## its states are that one's).
  let c = doc.control(s, page_of(s))
  let f = doc.state_from(c)
  let followed = if not follow: ""
                 elif f.kind == "control" and doc.states_control(f.part) != nil: slot_name(doc.states_control(f.part).slot_of)
                 else: doc.ref_text(f.gear, f.part)
  build_html(tdiv(class = "states")):
    for k in 0 ..< c{"states"}.get_elems.len: state_row(s, k, momentary, colors, follow)
    tdiv(class = "adds"):
      if not momentary and not follow:
        button_to("+ State", proc () = edit_ctl(s, proc (d, c: JsonNode) = d.add_state(c)), "btn small")
      if doc.group_ids.len > 0 and not follow:
        button_to("+ Named groups", proc () =
          let sid = states_list_id(c)
          for k in 0 ..< c["states"].len: open_rows.add("state:" & sid & "/" & $k & "/g")
          redraw(), "btn small link")
    hint((if momentary: "Pressed, the second state; released, the first. "
          elif follow: "Each press moves it to the next state. Its states follow " & followed & " however it changes. "
          else: "Each press moves to the next state and runs its steps. ") &
         "Other steps use it as the Pedal's " & states_list_name(doc, c) & "." &
         (if c["states"].get_elems.any_it(it{"group"} != nil):
            " Group steps can take “the group " & states_list_name(doc, c) & " names”."
          else: ""))

proc swap_choices(i: int, pg: string): seq[(string, string)] =
  ## The other switches, by number and label.
  result = @[("", "Pick a switch…")]
  for k in 1 .. drawn.switches:
    if k == i: continue
    let l = label_text(doc.control(sw_slot(k), pg))
    result.add ($k, "Footswitch " & $k & (if l != "": " · " & l else: ""))

proc moves_knob(gid, kid: string): JsonNode =
  %*{"op": "knob", "gear": gid, "part": kid, "value": {"input": "position"}}

proc knob_row(s: Slot, key, who: string, n: int): VNode =
  ## One of the knobs an expression pedal (or a controller's knob, fader or encoder:
  ## only gear's own knobs, with a CC) turns.
  let a = doc.control(s, page_of(s)){"on"}{"change"}[n]
  let gid = a{"gear"}.get_str
  let dial = s.turns_slot
  let use = if dial: PU_OWN else: PU_SET
  build_html(tdiv(class = "step")):
    part_picker(key & ":" & $n, who, W_KNOB, gid, a{"part"}.get_str,
      proc (id: string) = edit_ctl(s, proc (d, c: JsonNode) =
        c["on"]["change"].elems[n] = moves_knob(id, d.gear(id).first_use(KNOBS, use))),
      proc (v: string) = edit_ctl(s, proc (d, c: JsonNode) = c["on"]["change"].elems[n] = moves_knob(gid, v)),
      no_memory = dial, use = use)
    span(class = "grow")
    button(class = "x", title = "Remove this knob"):
      text "✕"
      proc onclick(ev: Event, v: VNode) =
        picking = nil
        if dial:
          let k = s.pad.find('/')
          edit(proc (d: JsonNode) = d.set_dial_knob(s.pad[0 ..< k], s.pad[k + 1 .. ^1], n, "", "", cur_page(s.pad[0 ..< k])))
          return
        edit_ctl(s, proc (d, c: JsonNode) =
          c["on"]["change"].elems.delete n
          if c["on"]["change"].len == 0:
            c["on"].drop "change"
            if c["on"].len == 0: c.drop "on")

proc turn_knobs(s: Slot, key, who: string): VNode =
  ## The knobs a control turns, "+ Add a knob": an expression pedal's, or a
  ## controller's knob's, fader's or encoder's (the first leads).
  let xs = doc.control(s, page_of(s)){"on"}{"change"}.get_elems
  let add = key & ":add"
  let dial = s.turns_slot
  let use = if dial: PU_OWN else: PU_SET
  build_html(tdiv):
    tdiv(class = "steps"):
      if xs.len == 0: hint("Doesn't turn anything yet.")
      for n in 0 ..< xs.len: knob_row(s, key, who, n)
    tdiv:
      button(class = "btn" & (if picking != nil and picking.key == add: " active" else: ""), `data-pk` = add):
        text "+ Add a knob"
        proc onclick(ev: Event, v: VNode) =
          start_pick(add, "Pick gear with a knob for " & who & " to turn, or + Gear for new gear.",
                     W_KNOB, @[], false, proc (t, id: string) =
              edit_ctl(s, proc (d, c: JsonNode) =
                c.drop "same_as"
                c.steps("change").add moves_knob(id, d.gear(id).first_use(KNOBS, use))), no_memory = dial, use = use)

proc exp_knobs(j: int): VNode = turn_knobs(exp_slot(j), "exp" & $j, "expression pedal " & $j)

proc range_fields(s: Slot, c: JsonNode, kn: JsonNode, lo_word, hi_word: string): VNode =
  ## A control's range: its knob's own, or one of its own inside it.
  let lo = if kn != nil: kn.knob_lo else: KNOB_LO
  let hi = if kn != nil: kn.knob_hi else: KNOB_HI
  let r = c{"range"}
  let own = r != nil
  build_html(tdiv):
    label(class = "field"):
      text "Range"
      choice(if own: "own" else: "knob", @[("knob", "The knob's (" & $lo & "–" & $hi & ")"), ("own", "Its own")],
             "Range", proc (v: string) =
        edit_ctl(s, proc (d, c: JsonNode) =
          if v == "own": c["range"] = %*[lo, hi] else: c.drop "range"))
    if own:
      tdiv(class = "field sub"):
        text lo_word
        num_in(r{0}.get_int(lo), lo_word, proc (v: int) =
          edit_ctl(s, proc (d, c: JsonNode) = c["range"] = %*[v, c{"range"}{1}.get_int(hi)]), lo, hi)
        text hi_word
        num_in(r{1}.get_int(hi), hi_word, proc (v: int) =
          edit_ctl(s, proc (d, c: JsonNode) = c["range"] = %*[c{"range"}{0}.get_int(lo), v]), lo, hi)

proc mirror_words(me: Slot): string =
  ## What `me` can mirror (CONTROLLERS.md, "Mirroring").
  case me.kind
  of "pad", "switch": "a footswitch, a pad, or an expression pedal set up as a switch"
  of "expression": "a footswitch, a pad, another jack, or a controller's knob, fader or encoder"
  of "encoder":
    if me.pad == "": "an expression pedal, or a controller's knob, fader or encoder"
    else: "the pedal's encoder, an expression pedal, or a controller's knob, fader or encoder"
  else: "an expression pedal, or a controller's knob, fader or encoder"

proc pick_mirror(me: Slot, what: string) =
  ## What `me` mirrors, picked on the pedal's drawing (one of its shape: `same_refusal`).
  start_pick(me.mirror_key,
             "Pick what " & what & " mirrors: " & mirror_words(me) & ".",
             W_NONE, @[], false, proc (tt, ii: string) =
      let to = slot_of_sel(Sel(t: tt, id: ii))
      edit(proc (d: JsonNode) = d.set_same(me, to, page_of(me), page_of(to))),   # (its own on each page: the one shown)
    ctl_ok = proc (tt, ii: string): string = doc.same_refusal(me, slot_of_sel(Sel(t: tt, id: ii))))

proc mirror_button(me: Slot, what: string, on: bool): VNode =
  ## The mode beside a control's others: it mirrors another ("Mirrors a pad or switch").
  build_html(button(class = if on or picking_mirror(me): "on" else: "")):
    bold: text "Mirror"
    small: text(case me.kind
      of "switch", "pad": "Pressing it presses another pad or switch, lit as that one is"
      of "expression": "Rocked or pressed, it moves another switch, pad, knob or expression pedal"
      of "encoder": (if me.pad == "": "Turning it moves a knob or expression pedal"
                     else: "Turning it moves an encoder, knob or expression pedal (or the pedal's encoder)")
      else: "Moving it moves a knob or expression pedal, from where it is")
    proc onclick(ev: Event, v: VNode) =
      if not on: pick_mirror(me, what)

proc mirror_block(me: Slot, what: string, head = true): VNode =
  ## A control that mirrors another: which (a link; not `head`: State says), and what that means.
  let t = doc.same_of(me, page_of(me))
  let name = slot_name(t)
  let pressed = doc.pressed_slot(t)
  # Its own on each page: that page's, or whichever's on the page shown (CONTROLLERS.md, "Mirroring").
  let o = t.owner_of
  let at = doc.same_page(me, page_of(me))
  var opts: seq[(string, string)]
  for pg in doc.pages(o): opts.add (pg{"id"}.get_str, "On " & pg.name_of(pg{"id"}.get_str))
  opts.add ("", "On whatever page " & (if o == PEDAL_ID: "the pedal" else: doc.gear(o).name_of(o)) & " is on")
  build_html(tdiv(class = "same")):
    if head:
      tdiv(class = "field"):
        text "Mirrors "
        let (tt, ii) = drawn_slot(t)
        go_link(tt, ii, name)
        button_to("Pick another…", proc () = pick_mirror(me, what), "btn small")
    if doc.own_on_pages(t) and t.kind != "expression":
      tdiv(class = "field"):
        text "Which page's"
        choice(at, opts, "Which page's", proc (v: string) =
          edit(proc (d: JsonNode) = d.set_same_page(me, page_of(me), v)))
    hint(if t.kind == "encoder" and t.pad == "":
           "Turned, pressed and held, in the menus too."
         elif pressed:
           (if me.kind == "expression": "Toe down presses " & name & "; heel back lets go"
            else: "Pressing it presses " & name) &
           (case me.kind
            of "pad": ", in the menus too; lit as it is."
            of "switch": "; lit as it is. In the menus it keeps its own role."
            else: ".")
         else:
           (case me.kind
            of "fader": "It moves " & name & " once it reaches where that is"
            of "expression": "Heel to toe, it sets " & name
            else: "A turn moves " & name & " by as much") &
           "; the last one moved wins.")

proc followers_block(s: Slot): VNode =
  ## The controls that mirror this one, and those whose states follow its states (State).
  let fs = doc.followers(s)
  let me = doc.control(s, page_of(s))
  var by: seq[JsonNode]
  if me != nil and me.has_states:
    let sid = states_list_id(me)
    for c in doc{"controls"}.get_elems:
      let (g, p, _) = c.following_list
      if (g, p) == (PEDAL_ID, sid): by.add c
  if fs.len == 0 and by.len == 0: return build_html(tdiv())
  build_html(tdiv):
    if fs.len > 0:
      h4: text "Mirrored by"
      ul(class = "uses"):
        for f in fs:
          let (t, id) = drawn_at(f)
          li: go_link(t, id, slot_name(f.slot_of))
      hint("Each does what it does, as if it were touched.")
    if by.len > 0:
      h4: text "Followed by"
      ul(class = "uses"):
        for f in by:
          let (t, id) = drawn_at(f)
          li: go_link(t, id, slot_name(f.slot_of))
      hint("Their states follow this one's, each with its own color and steps.")


# --- State (ADVANCED-EDITOR.md, "State") -------------------------------------------------

const STATE_FROM_WORDS = "Where its state comes from.\n" &
  "None: it has no state; each press runs its steps.\n" &
  "Internal: its own states; each press moves to the next.\n" &
  "Follows: something else's, picked on the left: gear's on/off or list, one of the Pedal's variables, " &
  "another switch or pad, or a group. Its states are that one's, following it however it changes, each " &
  "with its own color and steps; a press moves it to the next. A group: a press applies it, lit while " &
  "the rig matches it."

var from_pick: tuple[key, gear: string]   ## State: Follows picked, its toggle or list not yet

proc from_key(s: Slot): string = "from:" & s.kind & ":" & $s.index & ":" & s.pad

proc set_from(s: Slot, kind: string, gear = "", part = "") =
  ## Where its state comes from, as one undo step (a mirror its own again first); what didn't fit
  ## said in a toast.
  from_pick = ("", "")
  picking = nil
  let before = doc.control(s, page_of(s))
  let was = if before == nil: nil else: before.copy
  let had = doc.user_steps(before)
  var lost = ""
  var gone = 0
  edit_ctl(s, proc (d, c: JsonNode) =
    if c.same_as != nil: d.set_same(s, Slot(), page_of(s))
    let c = d.control(s, page_of(s))
    d.set_state_from(c, kind, gear, part)
    gone = had - d.user_steps(c)
    if was != nil: lost = d.lost_words(was, c))
  var words: seq[string]
  if gone > 0: words.add (if gone == 1: "A step of its states had nowhere to go." else: $gone &
                          " steps of its states had nowhere to go.")
  if lost != "": words.add "It no longer does anything with " & lost & "."
  if words.len > 0: say(words.join(" ") & " Undo brings that back.", undo)

proc pick_source(s: Slot, what: string, mirrorable: bool) =
  ## State: picked on the left. Gear with a toggle or a list (one: that; more: which, in the
  ## panel), a group, a control with states (followed), or (`mirrorable`) another to mirror.
  let key = from_key(s)
  let own = block:
    let c = doc.control(s, page_of(s))
    if c.has_states: states_list_id(c) else: ""
  let f = doc.state_from(doc.control(s, page_of(s)))
  var current: seq[(string, string)]
  if f.kind in ["toggle", "list"]: current.add ("gear", f.gear)
  elif f.kind == "group": current.add ("group", f.part)
  start_pick(key, "Pick where " & what & "'s state comes from: gear with a toggle or a list, " &
             (if mirrorable: "a switch or pad" else: "a switch") & (if doc.group_ids.len > 0: ", or a group." else: "."),
             W_STATE, current, false, proc (t, id: string) =
      case t
      of "group": set_from(s, "group", part = id)
      of "gear":
        let parts = source_parts(id, own)
        if parts.len == 1:
          let pid = parts[0]{"id"}.get_str
          set_from(s, (if doc.gear(id).part_kind(pid) == TOGGLES: "toggle" else: "list"), id, pid)
        else:
          from_pick = (key, id)
          redraw()
      else:
        let to = slot_of_sel(Sel(t: t, id: id))
        let tc = doc.control(to, page_of(to))
        if tc != nil and tc.has_states:
          set_from(s, "control", PEDAL_ID, states_list_id(tc))
        else:
          edit(proc (d: JsonNode) = d.set_same(s, to, page_of(s), page_of(to))))
  if picking != nil and picking.key == key:
    picking.src_ctl = proc (t, id: string): string =
      let to = slot_of_sel(Sel(t: t, id: id))
      if to == s: return "it's this one"
      let tc = doc.control(to, page_of(to))
      if tc != nil and tc.has_states and t in ["switch", "pad", "exp", "enc"]: return ""
      if not mirrorable: return "it has no states"
      doc.same_refusal(s, to)

proc source_words(f: StateFrom, s: Slot): string =
  ## What it follows, on its button: "TH-U Guitar · Muff", "Footswitch 5 · SEL", "Clean".
  case f.kind
  of "toggle", "list":
    let g = doc.gear(f.gear)
    if g == nil: "?" else: g.name_of(f.gear) & " · " & g.find_part(f.part).name_of(f.part)
  of "group": doc.group(f.part).name_of(f.part)
  of "control":
    if f.mirror: slot_name(doc.same_of(s, page_of(s)))
    else:
      let t = doc.states_control(f.part)
      if t == nil: "?" else: slot_name(t.slot_of)
  else: ""

proc state_choice(name, value, shown: string, pick: proc ()): VNode =
  ## One of State's own choices (None, Internal), as a radio group's button.
  build_html(button(class = (if shown == value: "on" else: ""), `data-v` = value,
                    `aria-pressed` = (if shown == value: "true" else: "false"))):
    text name
    proc onclick(ev: Event, v: VNode) =
      if shown != value: pick()

proc state_from_block(s: Slot, c: JsonNode, what: string, mirrorable: bool): VNode =
  ## State: None, Internal, or Follows (what, picked on the left: a toggle or a list, a
  ## control, a group); then what that one offers.
  let key = from_key(s)
  let f = doc.state_from(c)
  let pending = from_pick.key == key
  let shown = if pending or (picking != nil and picking.key == key) or
                 f.kind in ["toggle", "list", "group", "control"]: "gear" else: f.kind
  let own = if c.has_states: states_list_id(c) else: ""
  let active = picking != nil and picking.key == key
  let gid = if pending: from_pick.gear elif f.kind in ["toggle", "list"]: f.gear else: ""
  let which = gid != "" and (pending or source_parts(gid, own).len > 1)   # (which of its parts: under it)
  let following = shown == "gear" and not (f.kind in ["none", "internal"] and not pending)
  let pick_words = if not following: "Follows…"
                   elif which: "Follows " & doc.gear(gid).name_of(gid)
                   elif f.mirror: "Mirrors " & source_words(f, s)
                   else: "Follows " & source_words(f, s)
  build_html(tdiv):
    tdiv(class = "field"):
      text "State"
      # (A radio group whose last button is the picker: None, Internal, or what it follows, named
      # once picked; a click on it picks again.)
      tdiv(class = "seg statefrom", role = "group", `aria-label` = "State"):
        state_choice("None", "none", shown, proc () = set_from(s, "none"))
        state_choice("Internal", "internal", shown, proc () = set_from(s, "internal"))
        button(class = "pick" & (if shown == "gear": " on" else: "") & (if active: " picking" else: ""),
               `data-v` = "gear", `data-pk` = key, `aria-pressed` = (if shown == "gear": "true" else: "false"),
               title = (if following: pick_words & ": click, then pick another on the left"
                        else: "Click, then pick on the left what its state follows")):
          text pick_words
          proc onclick(ev: Event, v: VNode) = pick_source(s, what, mirrorable)
      info(STATE_FROM_WORDS)
      if f.kind == "group" and not pending: go_link("group", f.part, "Open")
    if shown == "gear":
      if which:
        tdiv(class = "field"):
          text "Which"
          let parts = source_parts(gid, own)
          let now = if pending: "" else: f.part
          choice(now, (if now == "": @[("", "Which?")] else: @[]) &
                      parts.map_it((it{"id"}.get_str, it.name_of(it{"id"}.get_str))), "Which", proc (v: string) =
            if v == "": return
            set_from(s, (if doc.gear(gid).part_kind(v) == TOGGLES: "toggle" else: "list"), gid, v))
      if f.kind == "control" and mirrorable and not pending:
        let t = if f.mirror: doc.same_of(s, page_of(s)) else: doc.states_control(f.part).slot_of
        let tc = doc.control(t, page_of(t))
        let can_follow = tc != nil and tc.has_states
        label(class = "field"):
          input(`type` = "checkbox", checked = f.mirror, disabled = f.mirror and not can_follow):
            proc onchange(ev: Event, v: VNode) =
              if ev.checked_of:
                edit(proc (d: JsonNode) = d.set_same(s, t, page_of(s), page_of(t)))
              elif can_follow: set_from(s, "control", PEDAL_ID, states_list_id(tc))
          text "Mirror"
          info("Mirrored, it's the same as the other: pressing it presses that one, lit as it is, and it has " &
               "nothing of its own. Not mirrored, its states follow that one's, each with its own color and steps." &
               (if can_follow: "" else: " (That one has no states to follow: only mirroring.)"))
    if f.kind in ["toggle", "list", "control"] and not f.mirror and c.has_states and not pending:
      let here = if s.kind == "pad": "pad" else: "switch"
      let what = case f.kind
                 of "toggle": "the toggle"
                 of "list": "the list"
                 else: source_words(f, s)
      label(class = "field"):
        input(`type` = "checkbox", checked = c.every_change):
          proc onchange(ev: Event, v: VNode) =
            let on = ev.checked_of
            edit_ctl(s, proc (d, c: JsonNode) = c.set_every_change(on))
        text "Runs on every change"
        info("Off: a state's steps run only when a press on this " & here & " moves " & what & " to it.\n" &
             "On: they run whenever " & what & " changes, however it's changed (" &
             (if f.kind == "control": "pressing it, " else: "") &
             "another switch or pad, a step, a group), though not at power-on or when the gear itself " &
             "reports a change.")
    if f.kind == "toggle" and not c.has_states:
      tdiv: button_to("+ A color and steps for each state", proc () =
        edit_ctl(s, proc (d, c: JsonNode) = d.set_state_from(c, "toggle", f.gear, f.part)), "btn small")

proc state_body(s: Slot, c: JsonNode, tag: string, colors: bool): VNode =
  ## What State leaves to edit: its steps (None, a group, a plain toggle: those after its
  ## link), or its states (its own, with Momentary and where it starts; following: their colors and
  ## steps).
  let f = doc.state_from(c)
  build_html(tdiv):
    case f.kind
    of "internal":
      let momentary = c.states_mode == "momentary"
      states_options(s, c, momentary)
      h4: text "States"
      states_editor(s, momentary, colors)
    of "toggle", "list", "control":
      if c.has_states:
        states_options(s, c, c.states_mode == "momentary", follow = true)
        h4: text "States"
        states_editor(s, c.states_mode == "momentary", colors, follow = true)
      else:
        h4: text "On press"
        var at = ctl_steps(s)
        at.skip = 1
        steps_editor(at, tag)
        hint("Each press turns " & doc.ref_text(f.gear, f.part) & " on or off, then runs these.")
    of "group":
      h4: text "On press"
      var at = ctl_steps(s)
      at.skip = 1
      steps_editor(at, tag)
      hint("Each press applies " & doc.group(f.part).name_of(f.part) & ", then runs these.")
    else:
      h4: text "On press"
      steps_editor(ctl_steps(s), tag)

proc switch_panel(i: int): VNode =
  let s = sw_slot(i)
  let c = doc.control(s, page_of(s))
  let pg = cur_page()
  let shared = doc.shared(s)
  build_html(tdiv(class = "form")):
    tdiv(class = "kind"):
      text(if not doc.paged: "Footswitch" elif shared: "Every page" else: doc.pages[doc.page_index(pg)].name_of("?"))
    tdiv(class = "title"): text "Footswitch " & $i
    label(class = "field"):
      text "Label"
      text_in(c{"label"}.get_str, "Label", proc (v: string) =
        edit_ctl(s, proc (d, c: JsonNode) =
          if v == "": c.drop "label" else: c["label"] = %v.to_upper_ascii), "in short", $i, label_chars())
    if c{"label"} != nil and c["label"].kind != JString:
      hint("Its label changes as it goes; typing one replaces it.")
    else:
      hint("Shown under it on the pedal's screen, up to " & $label_chars() & " characters.")
    if doc.paged:
      label(class = "field"):
        input(`type` = "checkbox", checked = shared):
          proc onchange(ev: Event, v: VNode) =
            let on = ev.checked_of
            edit(proc (d: JsonNode) = d.set_shared(s, pg, on))
        text "Global"
        info("Global: the same on every page. Turned off, each page has its own again, as it was before.")
    let mirrored = c.same_as != nil
    if mirrored:
      state_from_block(s, c, "the footswitch", true)
      mirror_block(s, "the footswitch", head = false)
    else:
      if c != nil and c.switch_toggle[0] != "" and doc.group_ids.len > 0:   # (a group one at a time it's in: set from the group; no groups, none of it)
        let now = doc.exclusive_group(c)
        tdiv(class = "field"):
          text "Radio group"
          if now != "":
            go_link("group", now, doc.group(now).name_of(now))
            info(RADIO_WORDS)
          else:
            span(class = "none"): text "None"
            info("In a radio group, turning this switch on turns the group's others off. To put it in one, " &
                 "choose it as a group's gear, then turn on the group's Radio group.")
      let mode = mode_of(c, false)
      let stated = mode in ["states", "momentary"]
      state_from_block(s, c, "the footswitch", true)
      state_body(s, c, "sw" & $i, true)
      if c != nil:                                 # (momentary: When let go's first step its own, never shown)
        for ev in c.event_keys:
          if ev != "press" and not ev.starts_with("held:"): event_block(s, "sw" & $i, c, ev)
        tdiv(class = "adds"):
          choice("", when_adds(c), "Add steps for", proc (v: string) =
            if v == "": return
            edit_ctl(s, proc (d, c: JsonNode) =
              case v
              of "release": c.steps("release").add new_step("toggle")   # (empty, it would go)
              else: discard c.steps(v)))
      if c != nil and mode != "momentary":
        holding_block(s, "sw" & $i, c, true)
      elif c != nil and mode == "momentary" and c{"on"}{"held"} != nil:   # (from a file)
        for ev in c.event_keys:
          if ev.starts_with("held:"): event_block(s, "sw" & $i, c, ev)
      h4: text "LED"
      let if_key = cur_page() & ":" & $i
      var lmode = if c != nil: doc.light_mode(c) else: "none"
      if lmode == "first" and if_key in if_lights: lmode = "cond"     # (chosen: its If stays up)
      if stated:
        hint("Its LED: each state's color (click a dot to change it).")
      elif c != nil and c{"light"} == nil and c.steps_any:
        hint("No LED: it stays dark. Picking a color gives it one.")
      elif c != nil: hint("Lit " & doc.lit_text(c) & ".")
      if c != nil and c{"light"} != nil:
        tdiv(class = "field lit-when"):
          text "Lights when"
          choice(lmode, light_modes(c, lmode), "Lights when", proc (v: string) =
            picking = nil
            if v == "cond": (if if_key notin if_lights: if_lights.add if_key)
            else: if_lights.keep_it_if(it != if_key)
            edit_ctl(s, proc (d, c: JsonNode) = d.set_light_mode(c, v)))
          if lmode == "pad":
            let l = c["light"]
            part_picker("light-pad:sw" & $i, "Its LED", W_PAD, l["pad"].get_str, l["part"].get_str,
              proc (id: string) = edit_ctl(s, proc (d, c: JsonNode) =
                c["light"] = %*{"pad": id, "part": d.gear(id).first_part(PADS)}),
              proc (v: string) = edit_ctl(s, proc (d, c: JsonNode) = c["light"]["part"] = %v), no_memory = true)
      if stated: discard
      elif lmode == "cond":
        light_if_editor(s, "sw" & $i, c)
      elif lmode == "by":
        by_light_editor(s, "sw" & $i, c)
      elif c != nil and c{"light"}{"pad"} != nil: discard    # (the computer's colors: nothing to pick)
      else:
        look_editor(if c != nil: light_colors(c) else: look_of(nil), "Its LED", proc (k: Look) =
          edit_ctl(s, proc (d, c: JsonNode) = d.recolor(c, k)), with_off = lmode != "always")
      if c != nil and c{"light"} != nil and not stated:
        tdiv: button_to("No LED", proc () =
          edit_ctl(s, proc (d, c: JsonNode) = c.drop "light"), "btn small")
    followers_block(s)
    if c != nil:
      h4: text "Move"
      tdiv(class = "field"):
        text "Swap with"
        choice("", swap_choices(i, pg), "Swap with", proc (v: string) =
          if v == "": return
          let to = parse_int(v)
          var ok = false
          edit(proc (d: JsonNode) = ok = d.move_job(i, to, pg))
          if ok:
            select("switch", $to, push_history = true)
            say("Footswitch " & $i & "'s job is on footswitch " & $to & " now.", undo)
          else:
            say("Only one of them is global: make them match first."))
      tdiv(class = "danger-zone"):
        button_to("Clear this switch", proc () =
          deleted("Cleared footswitch " & $i & (if shared: " on every page" else: "") & ".",
                  proc (d: JsonNode) = d.clear_control(d.control(s, pg))), "btn danger")

proc pages_block(s: Slot, c: JsonNode, what: string): VNode =
  ## A controller's pad, knob, fader or encoder, with several pages: the same on every
  ## page (as it starts), or its own on each (CONTROLLERS.md, "Pages").
  let pg = page_of(s)
  let own = doc.own_on_pages(s)
  build_html(tdiv):
    label(class = "field"):
      input(`type` = "checkbox", checked = not own):
        proc onchange(ev: Event, v: VNode) =
          let on = ev.checked_of
          edit(proc (d: JsonNode) = d.set_shared(s, pg, on))
      text "Global"
      info("Global: the same on every page. Turn it off to give each page its own " & what & ".")
    if own and c == nil: hint("Nothing on this page.")

proc page_word(s: Slot): string =
  ## " · Page 2" for a controller's control that's its own on each page ("": the same on every page).
  let o = s.owner_of
  if doc.own_on_pages(s): " · " & doc.pages(o)[doc.page_index(page_of(s), o)].name_of("?") else: ""

proc pad_panel(key: string): VNode =
  ## A controller's pad the pedal plays (CONTROLLERS.md, "Pads you play"): what a
  ## footswitch has, but no screen or knobs to edit; its own on each page or not. Always
  ## the program's (an advanced control).
  let s = Slot(kind: "pad", pad: key)
  let c = doc.control(s, page_of(s))
  let k = key.find('/')
  let (gid, pid) = (key[0 ..< k], key[k + 1 .. ^1])
  let g = doc.gear(gid)
  let tag = "pad:" & key
  build_html(tdiv(class = "form")):
    tdiv(class = "kind"): text "Pad · " & g.name_of(gid) & page_word(s)
    tdiv(class = "title"): text "Pad " & pad_name(key)
    if doc.paged(s.owner_of) and (c != nil or doc.own_on_pages(s)): pages_block(s, c, "pad " & pad_name(key))
    label(class = "field"):
      text "Label"
      text_in(c{"label"}.get_str, "Label", proc (v: string) =
        edit_ctl(s, proc (d, c: JsonNode) =
          if v == "": c.drop "label" else: c["label"] = %v), "in short", pad_name(key))
    hint("Its name here (a pad has no screen). Note " & $g.find_part(pid).pad_note & " on channel " &
         $g.pad_channel & ".")
    followers_block(s)
    if c.same_as != nil:
      state_from_block(s, c, "the pad", true)
      mirror_block(s, "the pad", head = false)
    else:
      let mode = mode_of(c, false)
      let stated = mode in ["states", "momentary"]
      state_from_block(s, c, "the pad", true)
      state_body(s, c, tag, true)
      if c != nil:                                 # (momentary: When let go's first step its own, never shown)
        for ev in c.event_keys:
          if ev != "press" and not ev.starts_with("held:"): event_block(s, tag, c, ev)
        tdiv(class = "adds"):
          choice("", when_adds(c), "Add steps for", proc (v: string) =
            if v == "": return
            edit_ctl(s, proc (d, c: JsonNode) =
              case v
              of "release": c.steps("release").add new_step("toggle")
              else: discard c.steps(v)))
      if c != nil and mode != "momentary":
        holding_block(s, tag, c, false)
      elif c != nil and mode == "momentary" and c{"on"}{"held"} != nil:   # (from a file)
        for ev in c.event_keys:
          if ev.starts_with("held:"): event_block(s, tag, c, ev)
      h4: text "LED"
      var lmode = if c != nil: doc.light_mode(c) else: "none"
      if lmode == "first" and tag in if_lights: lmode = "cond"
      if stated:
        hint("Its LED: each state's color (click a dot to change it).")
      elif c != nil and c{"light"} == nil and c.steps_any:
        hint("No LED: it stays dark. Picking a color gives it one.")
      elif c != nil: hint("Lit " & doc.lit_text(c) & ".")
      if c != nil and c{"light"} != nil:
        tdiv(class = "field lit-when"):
          text "Lights when"
          choice(lmode, light_modes(c, lmode).filter_it(it[0] != "pad"), "Lights when", proc (v: string) =
            picking = nil
            if v == "cond": (if tag notin if_lights: if_lights.add tag)
            else: if_lights.keep_it_if(it != tag)
            edit_ctl(s, proc (d, c: JsonNode) = d.set_light_mode(c, v)))
      if stated: discard
      elif lmode == "cond": light_if_editor(s, tag, c)
      elif lmode == "by": by_light_editor(s, tag, c)
      else:
        look_editor(if c != nil: light_colors(c) else: look_of(nil), "Its LED", proc (k: Look) =
          edit_ctl(s, proc (d, c: JsonNode) = d.recolor(c, k)), with_off = lmode != "always")
      if c != nil and c{"light"} != nil and not stated:
        tdiv: button_to("No LED", proc () =
          edit_ctl(s, proc (d, c: JsonNode) = c.drop "light"), "btn small")
      if g.dialect == "minilab3":
        hint("Sent to the MiniLab over USB (SysEx); blinking shows solid.")
      else:
        hint("Sent as the nearest of Akai's colors.")
    if c != nil:
      tdiv(class = "danger-zone"):
        button_to("Clear this pad", proc () =
          deleted("Cleared pad " & pad_name(key) & ".", proc (d: JsonNode) = d.clear_control(d.control(s, page_of(s)))), "btn danger")

proc elsewhere_item(pg: string, i: int, c: JsonNode): VNode =
  ## A switch on another page.
  build_html(li):
    a(class = "go"):
      text "Footswitch " & $i & (if label_text(c) != "": " · " & label_text(c) else: "")
      proc onclick(ev: Event, v: VNode) =
        page = pg
        select("switch", $i, push_history = true)
    span(class = "hint"): text " on " & doc.pages[doc.page_index(pg)].name_of(pg)

proc used_list(t, id: string): VNode =
  var here: seq[Sel]
  for (tt, ii) in links(Sel(t: t, id: id)):
    if is_control(tt) or tt in ["group", "dial"]: here.add Sel(t: tt, id: ii)
  var other: seq[(string, int, JsonNode)]      # switches on other pages
  if doc.paged:
    for c in doc{"controls"}.get_elems:
      let p = c{"page"}.get_str
      if p != "" and c.owner_of == PEDAL_ID and p != cur_page() and (t, id) in c.control_targets:
        other.add (p, c.slot_of.index, c)
  build_html(tdiv):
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

proc upd_part(gid, pid: string, f: proc (p: JsonNode)) =
  upd_gear(gid, proc (g: JsonNode) = f(g.find_part(pid)))

proc template_button(id: string, k: int): VNode =
  let (tpl, title, words) = TEMPLATES[k]
  build_html(button):
    bold: text title
    small: text words
    proc onclick(ev: Event, v: VNode) = edit(proc (d: JsonNode) = d.apply_template(id, tpl))

proc remove_button(what: string, f: proc ()): VNode =
  ## A part's ✕: "Remove this knob" (Undo brings it back; no toast, as for every part).
  build_html(button(class = "x", title = "Remove this " & what)):
    text "✕"
    proc onclick(ev: Event, v: VNode) = f()

proc part_head(id, pid, words: string, named: bool): VNode =
  ## A part's name (when it needs one) and its ✕.
  let g = doc.gear(id)
  let p = g.find_part(pid)
  build_html(tdiv(class = "parthead")):
    if named:
      text_in(p.name_of(""), words & " name", proc (v: string) =
        upd_part(id, pid, proc (p: JsonNode) =
          if v == "": p.drop "name" else: p["name"] = %v), "in", g.name_of(id))
    else: span(class = "grow")
    remove_button(words.to_lower_ascii, proc () = edit(proc (d: JsonNode) = d.delete_part(id, pid)))

proc toggle_steps(id, pid: string): VNode =
  ## A toggle's own steps, after its messages: When it turns on, When it
  ## turns off (however it's turned: a step, a group applied).
  let on_root = "do_on:" & id & "/" & pid
  let off_root = "do_off:" & id & "/" & pid
  build_html(tdiv):
    if has_part_steps(on_root): part_steps_block(on_root, "When it turns on")
    if has_part_steps(off_root): part_steps_block(off_root, "When it turns off")
    if not has_part_steps(on_root) or not has_part_steps(off_root):
      tdiv(class = "adds"):
        if not has_part_steps(on_root): part_steps_add(on_root, "+ When it turns on")
        if not has_part_steps(off_root): part_steps_add(off_root, "+ When it turns off")

proc remove_option_clicked(id, lid: string, k: int) =
  ## A list's option goes, with Undo.
  let o = doc.gear(id).list_part(lid).options[k]
  let oid = o{"id"}.get_str
  deleted("Took out " & o.name_of(oid) & "." & followers_words(id, lid, oid),
          proc (d: JsonNode) = d.remove_option(id, lid, k))

proc option_row(id, lid: string, n: int): VNode =
  let l = doc.gear(id).list_part(lid)
  let o = l.options[n]
  let send = l.option_send
  let root = "do:" & id & "/" & lid & "/" & o{"id"}.get_str
  proc upd(f: proc (o: JsonNode)) = upd_part(id, lid, proc (l: JsonNode) = f(l["options"][n]))
  build_html(tbody):
   tr:
    td: text_in(o.name_of(""), "Option name", proc (v: string) = upd(proc (o: JsonNode) = o["name"] = %v))
    td(class = "n"):
      if send != "":
        num_in(o{"value"}.get_int, "Value", proc (v: int) = upd(proc (o: JsonNode) = o["value"] = %v))
      elif o{"send"}.get_elems.len == 1 and o["send"][0]{"cc"} != nil:
        num_in(o["send"][0]["cc"].get_int, "CC", proc (v: int) = upd(proc (o: JsonNode) = o["send"][0]["cc"] = %v))
      else:
        span(class = "hint"): text(if o{"send"}.get_elems.len == 0: "nothing" else: $o["send"].len & " messages")
    td(class = "c"):
      if not has_part_steps(root): part_steps_add(root, "+ When chosen")
    td: remove_button("option", proc () = remove_option_clicked(id, lid, n))
   if has_part_steps(root):
    tr(class = "more"):
      td(colspan = "5"): part_steps_block(root, "When " & o.name_of(o{"id"}.get_str) & " is chosen")

proc set_option_send(d: JsonNode, gid, lid, how: string) =
  ## A list picks by program change, by one CC's values, or by each option's
  ## own CC. (A list that sends nothing is the Pedal's: gear's lists send.)
  let g = d.gear(gid)
  let l = g.list_part(lid)
  let ch = g{"channel"}.get_int(1)
  case how
  of "own":
    l.drop "send"
    let base = d.free_cc(ch)
    for k, o in l.options:
      o.drop "value"
      o["send"] = %*[{"cc": base + k, "value": 127}]
  else:
    l["send"] = if how == "cc": %*{"cc": d.free_cc(ch)} else: %"pc"
    for k, o in l.options:
      o.drop "send"
      if o{"value"} == nil: o["value"] = %k

proc int_box(v: JsonNode, aria, blank: string, lo, hi: int, commit_to: proc (v: JsonNode)): VNode =
  ## A number typed in, or blank (nil).
  text_in((if v != nil: $v.get_int else: ""), aria, proc (t: string) =
    if t == "": commit_to(nil)
    else:
      try: commit_to(%clamp(parse_int(t), lo, hi))
      except ValueError: discard, "in num", blank)

proc knob_row(id, kid: string): VNode =
  ## A knob: its CC, range and start.
  let g = doc.gear(id)
  let k = g.knob(kid)
  let (lo, hi) = g.knob_range(k)
  let number = g.is_number(k)
  build_html(tr):
    td: text_in(k.name_of(""), "Knob name", proc (v: string) =
      upd_part(id, kid, proc (k: JsonNode) = k["name"] = %v))
    td(class = "n"): int_box(k{"cc"}, "CC", "", 0, 127, proc (v: JsonNode) =
      if v != nil:                     # (gear's knobs send: a number only remembered is the Pedal's)
        upd_part(id, kid, proc (k: JsonNode) =
          k["cc"] = v
          doc.gear(id).set_knob_range(k, k.knob_lo, k.knob_hi)))   # back inside 0..127
    td(class = "s"): int_box(%k.knob_lo, "From", "0", lo, hi, proc (v: JsonNode) =
      upd_part(id, kid, proc (k: JsonNode) =
        doc.gear(id).set_knob_range(k, (if v == nil: KNOB_LO else: v.get_int), k.knob_hi)))
    td(class = "s"): int_box(%k.knob_hi, "To", "127", lo, hi, proc (v: JsonNode) =
      upd_part(id, kid, proc (k: JsonNode) =
        doc.gear(id).set_knob_range(k, k.knob_lo, (if v == nil: KNOB_HI else: v.get_int))))
    td(class = "s"): int_box(k{"start"}, "Starts at", (if number: $k.knob_lo else: "—"), k.knob_lo, k.knob_hi, proc (v: JsonNode) =
      upd_part(id, kid, proc (k: JsonNode) =
        if v == nil: k.drop "start" else: k["start"] = v))
    td: remove_button("knob", proc () = edit(proc (d: JsonNode) = d.delete_part(id, kid)))

# --- a kind's parts: a row each, the rest behind ⋯ (a lone one's open till it's closed) ---------

proc shut_key(id, pid: string): string = id & "/" & pid & "/shut"

proc row_open(id, pid, kind: string, lone = false): bool =
  if lone: shut_key(id, pid) notin open_rows
  else: (id & "/" & pid) in open_rows or (id & "/" & kind) in open_all

proc flip_row(id, pid: string, lone: bool) =
  open_rows.flip(if lone: shut_key(id, pid) else: id & "/" & pid)

proc toggle_extras(t: JsonNode): bool =
  ## A toggle uses what's behind its ⋯: its row stays open.
  t{"start"}.get_bool(false) or t{"do_on"} != nil or t{"do_off"} != nil

proc more_button(id, pid: string, held_open: bool, lone = false): VNode =
  let shown = held_open or (if lone: shut_key(id, pid) notin open_rows else: (id & "/" & pid) in open_rows)
  build_html(button(class = "btn small more" & (if shown: " on" else: ""),
                   title = (if held_open: "It uses these, so they stay open" else: "More"),
                   disabled = held_open)):
    text "⋯"
    proc onclick(ev: Event, v: VNode) = flip_row(id, pid, lone)

proc toggle_row(id, pid: string, lone: bool): VNode =
  ## One toggle: name, CC (blank: none), on and off values; the rest (its own
  ## messages, how it starts) behind ⋯, open to begin with when it's the gear's only one.
  let g = doc.gear(id)
  let t = g.toggle_part(pid)
  let has_cc = t{"cc"} != nil
  let used = t.toggle_extras
  build_html(tbody(class = "kindrow")):
    tr:
      td: text_in(t.name_of(""), "Toggle name", proc (v: string) =
        upd_part(id, pid, proc (t: JsonNode) = (if v == "": t.drop "name" else: t["name"] = %v)), "in", g.name_of(id))
      td(class = "n"): int_box(t{"cc"}, "CC (blank: none)", "none", 0, 127, proc (v: JsonNode) =
        upd_part(id, pid, proc (t: JsonNode) =
          if v != nil: t["cc"] = v
          else:
            for k in ["cc", "on", "off"]: t.drop k))
      td(class = "n"):
        if has_cc: int_box(t{"on"}, "On value (blank: 127)", "127", 0, 127, proc (v: JsonNode) =
          upd_part(id, pid, proc (t: JsonNode) = (if v == nil: t.drop "on" else: t["on"] = v)))
      td(class = "n"):
        if has_cc: int_box(t{"off"}, "Off value (blank: 0)", "0", 0, 127, proc (v: JsonNode) =
          upd_part(id, pid, proc (t: JsonNode) = (if v == nil: t.drop "off" else: t["off"] = v)))
      td(class = "c"): more_button(id, pid, used, lone)
      td: remove_button("toggle", proc () = edit(proc (d: JsonNode) = d.delete_part(id, pid)))
    if used or row_open(id, pid, TOGGLES, lone):
      tr(class = "more"):
        td(colspan = "6"):
          tdiv(class = "extras"):
            if not has_cc and t{"do_on"} == nil and t{"do_off"} == nil:
              hint("It sends nothing: the pedal only remembers whether it's on. To send MIDI, add steps for when it turns on or off.")
            toggle_steps(id, pid)
            label(class = "field"):
              input(`type` = "checkbox", checked = t{"start"}.get_bool(false)):
                proc onchange(ev: Event, v: VNode) =
                  let on = ev.checked_of
                  upd_part(id, pid, proc (t: JsonNode) =
                    if on: t["start"] = %true else: t.drop "start")
              text "Initially on"

proc toggle_rows(id: string): VNode =
  build_html(table(class = "t kinds")):
    thead:
      tr:
        th: text "Name"
        th: text "CC"
        th(title = "The value it sends to turn on"): text "On"
        th(title = "The value it sends to turn off"): text "Off"
        th()
        th()
    let ts = doc.gear(id).toggles
    for t in ts: toggle_row(id, t.part_id, ts.len == 1)

proc list_row(id, lid: string, lone: bool): VNode =
  ## One list: name, how it picks; its options behind their count, open to begin
  ## with when it's the gear's only one.
  let g = doc.gear(id)
  let l = g.list_part(lid)
  let send = l.option_send
  let open = row_open(id, lid, LISTS, lone)
  build_html(tbody(class = "kindrow")):
    tr:
      td: text_in(l.name_of(""), "List name", proc (v: string) =
        upd_part(id, lid, proc (l: JsonNode) = (if v == "": l.drop "name" else: l["name"] = %v)), "in", g.name_of(id))
      td:
        tdiv(class = "how"):
          choice(if send == "": "own" else: send, @[("pc", "Program Change"), ("cc", "CC"), ("own", "A CC each")],
                 "Picks with", proc (v: string) = edit(proc (d: JsonNode) = d.set_option_send(id, lid, v)))
          if send == "cc":
            num_in(l["send"]{"cc"}.get_int, "Option CC", proc (v: int) =
              upd_part(id, lid, proc (l: JsonNode) = l["send"]["cc"] = %v))
      td(class = "c"):
        button(class = "btn small more" & (if open: " on" else: ""), title = "Its options"):
          text $l.options.len & (if l.options.len == 1: " option " else: " options ") & (if open: "▾" else: "▸")
          proc onclick(ev: Event, v: VNode) = flip_row(id, lid, lone)
      td: remove_button("list", proc () = edit(proc (d: JsonNode) = d.delete_part(id, lid)))
    if open:
      tr(class = "more"):
        td(colspan = "4"):
          tdiv(class = "extras"):
            table(class = "t"):
              tr:
                th: text "Option"
                th: text(case send
                         of "pc": "Program"
                         of "cc": "Value"
                         else: "CC")
                th()
                th()
              for n in 0 ..< l.options.len: option_row(id, lid, n)
            tdiv: button_to("+ Option", proc () = upd_part(id, lid, proc (l: JsonNode) = l.add_option), "btn small")

proc list_rows(id: string): VNode =
  build_html(table(class = "t kinds")):
    thead:
      tr:
        th: text "Name"
        th: text "Picks with"
        th()
        th()
    let ls = doc.gear(id).lists.filter_it(not it.is_builtin)
    for l in ls: list_row(id, l.part_id, ls.len == 1)

proc action_row(id: string, n: int): VNode =
  let x = doc.gear(id).actions[n]
  let (kind, num, value, held) = (x.action_kind, x.action_number, x.action_value, x.action_held)
  let aid = x.part_id
  proc message(kind: string, num, value: int, held: bool) =
    upd_part(id, aid, proc (a: JsonNode) = a.set_action_message(kind, num, value, held))
  build_html(tr):
    td: text_in(x.name_of(""), "Action name", proc (v: string) =
      upd_part(id, aid, proc (a: JsonNode) = a["name"] = %v))
    if x.action_custom:
      td(colspan = "4"): span(class = "hint"): text "Sends " & $x{"send"}.len & " messages"
    else:
      td: choice(kind, @[("cc", "CC"), ("pc", "Program Change"), ("note", "Note on")], "Sends", proc (v: string) =
        message(v, num, value, held))
      td(class = "n"): num_in(num, "Number", proc (v: int) = message(kind, v, value, held))
      td(class = "n"):
        if kind != "pc": num_in(value, "Value", proc (v: int) = message(kind, num, v, held))
      td(class = "c"):
        if kind != "pc":
          input(`type` = "checkbox", checked = held):
            proc onchange(ev: Event, v: VNode) = message(kind, num, value, ev.checked_of)
    td: remove_button("action", proc () = edit(proc (d: JsonNode) = d.delete_part(id, aid)))

proc pad_row(id: string, p: JsonNode): VNode =
  ## A pad: its name and its note (pressed: Note On, let go: Note Off, on the
  ## gear's channel; the computer colors it with a Note On on that note:
  ## PADS.md); behind ⋯, its When its color changes steps.
  let pid = p.part_id
  let root = "pad:" & id & "/" & pid
  let has = has_part_steps(root)
  build_html(tbody(class = "kindrow")):
   tr:
    td: text_in(p.name_of(""), "Pad name", proc (v: string) =
      upd_part(id, pid, proc (x: JsonNode) = x["name"] = %v))
    td(class = "n"): num_in(p.pad_note, "Note", proc (v: int) =
      upd_part(id, pid, proc (x: JsonNode) = x["note"] = %v))
    td(class = "c"): pad_dot(id, p)
    td(class = "c"): more_button(id, pid, has)
    td: remove_button("pad", proc () = edit(proc (d: JsonNode) = d.delete_part(id, pid)))
   if has or (id & "/" & pid) in open_rows:
    tr(class = "more"):
      td(colspan = "5"):
        if has: part_steps_block(root, "When its color changes")
        else: tdiv(class = "adds"): part_steps_add(root, "+ When its color changes")

proc dial_panel(key: string): VNode =
  ## A controller's knob, fader or encoder (CONTROLLERS.md): the gear knobs it
  ## turns, as an expression pedal's (the first leads), or the pedal control it's
  ## the same as; the CC it sends, the gear's.
  let k = key.find('/')
  let (gid, pid) = (key[0 ..< k], key[k + 1 .. ^1])
  let g = doc.gear(gid)
  let p = g.find_part(pid)
  if p == nil: return build_html(tdiv(class = "form"))
  let kind = g.part_kind(pid)
  let fader = kind == FADERS
  let enc = kind == ENCODERS
  let s = doc.dial_slot(gid, pid)
  let c = doc.control(s, page_of(s))
  let same = doc.same_of(s, page_of(s))
  # One mirroring another control shows the gear knob that one turns.
  let (kg, kp) = if same.kind != "": same_knob(same) else: doc.dial_knob(gid, pid, cur_page(gid))
  let kn = if kg != "": doc.gear(kg).knob(kp) else: nil
  let who = p.name_of(pid)
  build_html(tdiv(class = "form")):
    tdiv(class = "kind"): text (if fader: "Fader" elif enc: "Encoder" else: "Knob") & " · " & g.name_of(gid) & page_word(s)
    tdiv(class = "title"): text who
    if doc.paged(s.owner_of) and (c != nil or doc.own_on_pages(s)): pages_block(s, c, (if fader: "fader" elif enc: "encoder" else: "knob"))
    tdiv(class = "field"):
      text "From the " & g.name_of(gid) & ": CC " & $p{"cc"}.get_int & " on channel " & $g{"channel"}.get_int(1) &
           (if enc and p{"push_cc"} != nil: " (pressed: CC " & $p["push_cc"].get_int & ")" else: "")
    hint("Set in the gear's " & (if enc: "Encoders" elif fader: "Faders" else: "Knobs") & ".")
    tdiv(class = "modes"):
      button(class = if same.kind == "" and not picking_mirror(s): "on" else: ""):
        bold: text "Turns gear knobs"
        small: text(if enc: "Each turn turns the knobs below" else: "Moving it turns the knobs below")
        proc onclick(ev: Event, v: VNode) =
          if picking_mirror(s): picking = nil
          if same.kind != "": edit(proc (d: JsonNode) = d.set_same(s, Slot(), page_of(s)))
      mirror_button(s, "it", same.kind != "")
    if same.kind != "": mirror_block(s, "it")
    else:
      followers_block(s)
      h4: text (if enc: "Turning it turns" else: "Moving it turns")
      turn_knobs(s, "dial:" & key, who)
      if c != nil and kn != nil:
        range_fields(s, c, kn, "From", "to")
      if kg == "":
        hint("It turns nothing yet: add a knob.")
      elif fader:
        hint("Pickup: it takes over " & doc.ref_text(kg, kp) & " once it passes that knob's value; the others follow.",
             "Soft takeover: a fader stays where you left it, so it does nothing until it passes the knob's " &
             "current value. Nothing jumps.")
      elif enc:
        hint("It turns " & doc.ref_text(kg, kp) & " from where it is; the others follow. Its press does nothing.")
      else:
        hint("It turns " & doc.ref_text(kg, kp) & " from where it is; the others follow, each over its own range.")
    if g.dialect == "minilab3":
      hint("The MiniLab's screen shows the " & (if same.kind != "": "knob the expression pedal turns first" else: "first knob") &
           " as it changes (if the host passes SysEx).")

proc dial_row(id: string, p: JsonNode): VNode =
  ## A controller's knob, fader or encoder: its name, its CC (an encoder's push's), what it turns.
  let pid = p.part_id
  let enc = doc.gear(id).part_kind(pid) == ENCODERS
  let (kg, kp) = doc.dial_knob(id, pid, cur_page(id))
  let same = doc.same_of(doc.dial_slot(id, pid), page_of(doc.dial_slot(id, pid)))
  let more = doc.dial_knobs(id, pid, cur_page(id)).len - 1
  build_html(tbody(class = "kindrow")):
   tr:
    td: text_in(p.name_of(""), "Name", proc (v: string) =
      upd_part(id, pid, proc (x: JsonNode) = x["name"] = %v))
    td(class = "n"): num_in(p{"cc"}.get_int, "CC", proc (v: int) =
      upd_part(id, pid, proc (x: JsonNode) = x["cc"] = %v))
    if enc:
      td(class = "n"): num_in(p{"push_cc"}.get_int(-1), "Pressed CC", proc (v: int) =
        upd_part(id, pid, proc (x: JsonNode) = x["push_cc"] = %v))
    td:
      if same.kind != "": go_link("dial", id & "/" & pid, "Mirrors " & slot_name(same))
      elif kg == "": go_link("dial", id & "/" & pid, "Pick…")
      else: go_link("dial", id & "/" & pid, doc.ref_text(kg, kp) & (if more > 0: " +" & $more else: ""))
    td: remove_button((if enc: "encoder" elif doc.gear(id).part_kind(pid) == FADERS: "fader" else: "knob"), proc () = edit(proc (d: JsonNode) = d.delete_part(id, pid)))

proc controller_block(id: string): VNode =
  ## A controller's own settings (CONTROLLERS.md): whose messages it takes,
  ## how its knobs send a turn, its knobs and faders.
  let g = doc.gear(id)
  build_html(tdiv):
    label(class = "field"):
      text "Controller"
      choice(g.dialect, @[("akai", "Akai (MPK, APC): pads' colors as notes"),
                          ("minilab3", "Arturia MiniLab 3, in its DAW mode")], "Controller", proc (v: string) =
        upd_gear(id, proc (g: JsonNode) =
          if v == "akai": g.drop "controller" else: g["controller"] = %v))
    if g.dialect == "minilab3":
      hint("Put it in DAW mode (Shift + pad 3). Its screen and pad colors need SysEx over USB (Cubasis may not " &
           "pass it); the knobs and pads work without.")
    if g.dials.len > 0:
      label(class = "field"):
        text "Encoding"
        choice(g.encoding, @[("absolute", "Absolute (0–127)"), ("relative", "Relative (64 = no change)"),
                             ("twos_complement", "Relative (two's complement)")], "Encoding", proc (v: string) =
          upd_gear(id, proc (g: JsonNode) =
            if v == "absolute": g.drop "encoding" else: g["encoding"] = %v))
        info("How the controller's knobs send: set it as the controller is set up. Absolute knobs send their " &
             "position and stop at their ends; relative ones send how far they turned, and turn endlessly.")
    for (kind, title) in [(DIALS, "Knobs"), (FADERS, "Faders"), (ENCODERS, "Encoders")]:
      if g.parts(kind).len > 0:
        h4: text title
        table(class = "t"):
          tr:
            th: text(case kind
                     of DIALS: "Knob"
                     of FADERS: "Fader"
                     else: "Encoder")
            th: text "CC"
            if kind == ENCODERS: th(title = "The CC its press sends (127 pressed, 0 let go)"): text "Pressed"
            th(title = "The gear knobs it turns, or the pedal control it mirrors"): text "Turns"
            th()
          for p in g.parts(kind): dial_row(id, p)

# --- the Pedal: its own values, and the rig's memories (its parts that are only remembered) ------

proc mem_toggle_row(id, pid: string): VNode =
  let t = doc.gear(id).toggle_part(pid)
  build_html(tbody):
   tr:
    td: text_in(t.name_of(""), "Name", proc (v: string) =
      upd_part(id, pid, proc (t: JsonNode) = (if v == "": t.drop "name" else: t["name"] = %v)), "in", doc.gear(id).name_of(id))
    td: choice(if t{"start"}.get_bool(false): "yes" else: "no", @[("no", "Off"), ("yes", "On")], "Initial",
      proc (v: string) = upd_part(id, pid, proc (t: JsonNode) =
        if v == "yes": t["start"] = %true else: t.drop "start"))
    td(class = "c"): more_button(id, pid, t{"do_on"} != nil or t{"do_off"} != nil)
    td: remove_button("on/off", proc () = edit(proc (d: JsonNode) = d.delete_part(id, pid)))
   if t{"do_on"} != nil or t{"do_off"} != nil or (id & "/" & pid) in open_rows:
    tr(class = "more"):
      td(colspan = "4"): toggle_steps(id, pid)

proc mem_option(id, lid: string, k: int): VNode =
  let l = doc.gear(id).list_part(lid)
  let o = l.options[k]
  let root = "do:" & id & "/" & lid & "/" & o{"id"}.get_str
  build_html(tdiv(class = "mval")):
    text_in(o.name_of(""), "Option " & $(k + 1), proc (x: string) =
      if x != "": upd_part(id, lid, proc (l: JsonNode) = l["options"][k]["name"] = %x), "in")
    if not has_part_steps(root):
      button(class = "btn small link", title = "Steps that run when something chooses it"):
        text "+ When chosen"
        proc onclick(ev: Event, n: VNode) = edit(proc (d: JsonNode) = d.doc_steps(root).add new_step(first_step_kind(root)))
    if l.options.len > 1:
      button(class = "x", title = "Remove this option"):
        text "✕"
        proc onclick(ev: Event, n: VNode) = remove_option_clicked(id, lid, k)

proc mem_option_steps(id, lid: string): VNode =
  ## A memory's options' When chosen steps, those that have some.
  let l = doc.gear(id).list_part(lid)
  build_html(tdiv):
    for o in l.options:
      let root = "do:" & id & "/" & lid & "/" & o{"id"}.get_str
      if has_part_steps(root): part_steps_block(root, "When " & o.name_of(o{"id"}.get_str) & " is chosen")

proc mem_list_block(id, lid: string): VNode =
  let g = doc.gear(id)
  let l = g.list_part(lid)
  build_html(tdiv(class = "part")):
    part_head(id, lid, "List", true)
    tdiv(class = "mvals"):
      for k in 0 ..< l.options.len: mem_option(id, lid, k)
    tdiv: button_to("+ Option", proc () = upd_part(id, lid, proc (l: JsonNode) = l.add_option), "btn small")
    mem_option_steps(id, lid)
    label(class = "field"):
      text "Initial option"
      choice(part_start(g, l).get_str, option_pairs(l), "Initial option", proc (v: string) =
        upd_part(id, lid, proc (l: JsonNode) =
          if l.options.len > 0 and v == l.options[0]{"id"}.get_str: l.drop "start" else: l["start"] = %v))

proc mem_number_row(id, kid: string): VNode =
  let g = doc.gear(id)
  let k = g.knob(kid)
  build_html(tr):
    td: text_in(k.name_of(""), "Name", proc (v: string) =
      upd_part(id, kid, proc (k: JsonNode) = (if v == "": k.drop "name" else: k["name"] = %v)), "in", g.name_of(id))
    td(class = "s"): int_box(%k.knob_lo, "From", "0", MEMORY_LO, MEMORY_HI, proc (v: JsonNode) =
      upd_part(id, kid, proc (k: JsonNode) =
        let lo = if v == nil: 0 else: v.get_int
        doc.gear(id).set_knob_range(k, lo, max(lo, k.knob_hi))))
    td(class = "s"): int_box(%k.knob_hi, "To", "127", MEMORY_LO, MEMORY_HI, proc (v: JsonNode) =
      upd_part(id, kid, proc (k: JsonNode) =
        let hi = if v == nil: 127 else: v.get_int
        doc.gear(id).set_knob_range(k, min(hi, k.knob_lo), hi)))
    td(class = "s"): int_box(part_start(g, k), "Starts at", $k.knob_lo, k.knob_lo, k.knob_hi, proc (v: JsonNode) =
      upd_part(id, kid, proc (k: JsonNode) =
        if v == nil or v.get_int == k.knob_lo: k.drop "start" else: k["start"] = v))
    td: remove_button("number", proc () = edit(proc (d: JsonNode) = d.delete_part(id, kid)))

proc rig_uses_hint(id: string): VNode =
  let uses = doc.doc_uses("gear", id)
  if uses.len == 0: return build_html(span())
  hint("And the rig's own steps (" & uses.map_it(
    if it == "start": "when the pedal starts" elif it == "touched": "when anything is touched"
    elif it == "power_changed": "when the power changes"
    elif it.starts_with("timer:"): "timer " & doc.timer(it[6 .. ^1]).name_of("?")
    else: "when it hears").join(", ") & "): see Rig steps.")

proc builtin_row(name, words: string, read_only: bool): VNode =
  build_html(tr):
    td: text name
    td: text words
    td: text(if read_only: "Only read" else: "")

proc states_row(c: JsonNode): VNode =
  ## A control's states, on Cap'n's panel: its name, its states, open.
  let s = c.slot_of
  let pg = c{"page"}.get_str("")
  build_html(tr):
    td: text states_list_name(doc, c)
    td:
      let f = doc.state_from(c)
      if f.kind in ["toggle", "list", "control"]: text "follows " & source_words(f, s)
      else: text c["states"].get_elems.map_it(it.name_of(it{"id"}.get_str)).join(", ")
    td:
      a(class = "go"):
        text "open"
        proc onclick(ev: Event, v: VNode) =
          if pg != "": page = pg
          let (t, id) = drawn_slot(s)                # (a pad's, a jack's, the encoder's: each its own)
          select(t, id, push_history = true)

proc pedal_now(): VNode =
  ## What the pedal holds now: its page, switches' states, memories (in Play).
  let g = chip_gear(PEDAL_ID)
  let id = PEDAL_ID
  build_html(tdiv(class = "chip memory open live")):
    span(class = "ct"): bold: text "Now"
    span(class = "all"):
      for t in g.toggles:
        let on = g_on.get_or_default(memory_name(id, t.part_id))
        span(class = "tg"):
          led_icon(on, t.name_of("?"))
          text t.name_of("?") & (if on: ": on" else: ": off")
      for l in g.lists:
        span(class = "lcd"):
          em: text l.name_of("?")
          text l.option(g_opt.get_or_default(memory_name(id, l.part_id))).name_of("—")
      for kn in g.knobs: knob_shown(g, id, kn, true)

proc pedal_parts(): VNode =
  ## The Pedal's parts: its own values (built in, the page only with two
  ## pages or more), its switches' states, and the memories the rig keeps
  ## on it; no channel, nothing to send.
  let id = PEDAL_ID
  let g = doc.gear(id)
  let own = proc (kind: string): seq[JsonNode] = g.use_parts(kind, PU_OWN).filter_it(not it.is_states)
  build_html(tdiv):
    h4: text "Built in"
    table(class = "t"):
      tr:
        th: text "Part"
        th: text "What it is"
        th()
      if doc.paged:
        builtin_row("Page", "The page it's on", false)
      if PEDAL_BRIGHTNESS notin lacking:
        builtin_row("Brightness", "Its LEDs and screen, 0–100%, till a restart", false)
      if PEDAL_TUNER notin lacking:
        builtin_row("Tuner", "On while its tuner shows (its steps: Screen)", false)
      if PEDAL_BATTERY notin lacking:
        builtin_row("Battery", "Its charge, 0–100% (100 with no battery)", true)
        builtin_row("On power", "Yes on power (USB), no on its battery", true)
        builtin_row("Has a battery", "Yes when it has one", true)
    if not doc.paged: hint("With two pages or more it has a page too.")
    if PEDAL_BATTERY in lacking:
      hint((if drawn.present: "The " & drawn.short_name & " has no battery" else: "This device's battery isn't read") &
           ", so its battery parts aren't offered.")
    if PEDAL_TUNER in lacking:
      hint("The " & drawn.short_name & " has no screen, so no tuner.")
    let stated = doc.states_with
    if stated.len > 0:
      h4: text "Controls with states"
      table(class = "t"):
        tr:
          th: text "List"
          th: text "States"
          th()
        for c in stated: states_row(c)
      hint("The lists the switches step through. Edit their states on the switch.")
    h4:
      text "Variables"
      info("Values the rig keeps for its steps, LEDs and groups to use. Nothing is sent for them: " &
           "a step sets one, another reads it.")
    if quiet(): hint("Their values now: at the top.")
    if own(TOGGLES).len > 0:
      h4: text "On/off"
      table(class = "t"):
        tr:
          th: text "Name"
          th: text "Initial"
          th()
          th()
        for t in own(TOGGLES): mem_toggle_row(id, t.part_id)
    if own(LISTS).len > 0:
      h4: text "Lists"
      for l in own(LISTS): mem_list_block(id, l.part_id)
    if own(KNOBS).len > 0:
      h4: text "Numbers"
      table(class = "t"):
        tr:
          th: text "Name"
          th: text "Min"
          th: text "Max"
          th: text "Initial"
          th()
        for k in own(KNOBS): mem_number_row(id, k.part_id)
    tdiv(class = "adds"):
      button_to("+ On/off", proc () = edit(proc (d: JsonNode) = discard d.add_capability(id, W_ONOFF)))
      button_to("+ List", proc () = edit(proc (d: JsonNode) = discard d.add_capability(id, W_OPTIONS)))
      button_to("+ Number", proc () = edit(proc (d: JsonNode) = discard d.add_capability(id, W_KNOB)))
    h4: text "Used by"
    used_list("gear", id)
    rig_uses_hint(id)

proc rig_panel(): VNode

proc gear_panel(id: string): VNode =
  if id == PEDAL_ID: return rig_panel()
  let g = doc.gear(id)
  proc upd(f: proc (g: JsonNode)) = upd_gear(id, f)
  proc sec_head(title: string, all_kind = ""): VNode =
    ## A kind's heading; with several in rows, Open all.
    build_html(h4(class = "sech")):
      text title
      if all_kind != "":
        let key = id & "/" & all_kind
        button(class = "btn small link"):
          text(if key in open_all: "Close all" else: "Open all")
          proc onclick(ev: Event, v: VNode) = open_all.flip(key)
  var channels: seq[(string, string)]
  for n in 1 .. 16: channels.add ($n, $n)
  let ts = g.toggles
  let ls = g.lists.filter_it(not it.is_builtin)   # (a controller's page: its Pages, below)
  build_html(tdiv(class = "form")):
    tdiv(class = "kind"): text "Gear"
    text_in(g.name_of(id), "Name", proc (v: string) =
      if v != "": upd(proc (g: JsonNode) = g["name"] = %v), "in name")
    if not g.does_nothing or g{"device"} != nil: from_list_box(id)
    if g.does_nothing:
      h4: text "What is it?"
      hint("A starting point: you can change everything later.")
      tdiv(class = "tpls"):
        button(class = "find"):
          bold: text "Find it in the gear list…"
          small: text $known_devices.len & " devices whose MIDI is mapped"
          proc onclick(ev: Event, v: VNode) = adding = Adding(fill: id, focus: true)
        for k in 0 ..< TEMPLATES.len:
          if TEMPLATES[k][0] != "known": template_button(id, k)
    label(class = "field"):
      text "MIDI channel"
      choice($g{"channel"}.get_int(1), channels, "MIDI channel", proc (v: string) =
        edit(proc (d: JsonNode) =
          d.gear(id)["channel"] = %parse_int(v)
          d.prune))
    block:
      if not g.does_nothing:
        label(class = "field"):
          input(`type` = "checkbox", checked = g{"follows"}.get_bool(false)):
            proc onchange(ev: Event, v: VNode) =
              let on = ev.checked_of
              upd(proc (g: JsonNode) =
                if on: g["follows"] = %true
                elif g{"follows"} != nil: g.drop "follows")
          text "MIDI feedback"
          info("The gear sends its changes back (from its own switches, or a preset change) and the pedal's " &
               "LEDs follow them. Needs the gear's MIDI out connected to the pedal.")
      if ts.len > 0:                       # (one or several: a row each, a lone one open)
        sec_head("Toggles", (if ts.len > 1: TOGGLES else: ""))
        toggle_rows(id)
      if ls.len > 0:
        sec_head("Lists", (if ls.len > 1: LISTS else: ""))
        list_rows(id)
      if g.knobs.len > 0:
        sec_head("Knobs")
        table(class = "t"):
          tr:
            th: text "Knob"
            th: text "CC"
            th(title = "The least it sends"): text "Min"
            th(title = "The most it sends"): text "Max"
            th(title = "Its value at power-on; blank: not known"): text "Initial"
            th()
          for k in g.knobs: knob_row(id, k.part_id)
      if g.actions.len > 0:
        sec_head("Actions")
        table(class = "t"):
          tr:
            th: text "Action"
            th: text "Sends"
            th: text "#"
            th: text "Value"
            th(title = "Momentary: sends again when let go (CC 0, or Note Off); else only when pressed"): text "Momentary"
            th()
          for n in 0 ..< g.actions.len: action_row(id, n)
      if g.pads.len > 0:
        sec_head("Pads")
        hint("Click a pad under the pedal to give it steps and an LED, as a footswitch has.")
        if doc.plays_pads(id):
          tdiv(class = "field"):
            text "Refresh LEDs every"
            num_in(g{"refresh"}.get_int(PAD_REFRESH_DEFAULT), "Refresh LEDs every (seconds)", proc (v: int) =
              upd_gear(id, proc (g: JsonNode) =
                if v == PAD_REFRESH_DEFAULT: g.drop "refresh" else: g["refresh"] = %v), 0, MAX_PAD_REFRESH)
            text " s"
            info("While the controller isn't answering, the pedal sends its pads' colors again this often, " &
                 "so they come back after it's unplugged or restarted. 0: never.")
        tdiv(class = "field"):
          text "Pads' channel"
          num_in(g.pad_channel, "Pads' channel", proc (v: int) =
            upd_gear(id, proc (g: JsonNode) =
              if v == g{"channel"}.get_int(1): g.drop "pad_channel" else: g["pad_channel"] = %v), 1, 16)
        hint("The gear's (" & $g{"channel"}.get_int(1) & ") unless set. A MiniLab 3's pads are on 10.")
        table(class = "t"):
          tr:
            th: text "Pad"
            th(title = "Note On when pressed, Note Off on release"): text "Note"
            th(title = "The color the computer last gave it"): text "Now"
            th()
            th()
          for p in g.pads: pad_row(id, p)
      if g.is_controller:
        controller_block(id)
      h4: text "Add"
      tdiv(class = "adds"):
        button_to("+ Toggle", proc () =
          edit(proc (d: JsonNode) = discard d.add_capability(id, W_ONOFF)))
        button_to("+ List", proc () =
          edit(proc (d: JsonNode) = discard d.add_capability(id, W_OPTIONS)))
        button_to("+ Knob", proc () = edit(proc (d: JsonNode) = discard d.add_capability(id, W_KNOB)))
        button_to("+ Action", proc () = edit(proc (d: JsonNode) = discard d.add_capability(id, W_ACTION)))
        button_to("+ Pad", proc () = edit(proc (d: JsonNode) = discard d.add_capability(id, W_PAD)))
        button_to("+ Controller knob", proc () = edit(proc (d: JsonNode) = discard d.add_capability(id, W_DIAL)),
                  title = "A controller's knob that turns gear knobs")
        button_to("+ Fader", proc () = edit(proc (d: JsonNode) = discard d.add_capability(id, W_FADER)),
                  title = "A controller's fader that turns gear knobs")
      if not g.does_nothing:
        h4:
          text "MIDI Learn"
          info("For gear that learns MIDI: start learning a control on the gear, then send its message from " &
               "here, and the gear takes it as that control's.")
        button_to("MIDI Learn…", proc () =
          learn_gear = id
          learn_step = -1
          learn_sent = @[]
          redraw())
    h4: text "Used by"
    used_list("gear", id)
    if doc.own_gear_ids.len > 1:
      h4: text "Order"
      order_buttons(doc.own_gear_ids.find(id), doc.own_gear_ids.len, proc (to: int) =
        edit(proc (d: JsonNode) = d.move_gear(id, to)))
      hint("Its place on the left (or drag it).")
    tdiv(class = "danger-zone"):
      button_to("Delete " & g.name_of(id), proc () =
        let name = g.name_of(id)
        deleted("Deleted " & name & ".", proc (d: JsonNode) = d.delete_gear(id)), "btn danger")

# --- what a group sets: each part, or leaves it ----------------------------------------------

proc member_label(g: JsonNode, p: JsonNode, kind: string): VNode =
  let named = g.is_memory or g.two_or_more(kind)
  build_html(span(class = if named: "mpart" else: "")):
    if named: text p.name_of(g.name_of("?"))

proc member_toggle(grp, gid, pid: string): VNode =
  let g = doc.gear(gid)
  let v = doc.group(grp)["sets"][gid]{pid}
  proc put(x: JsonNode) = edit(proc (d: JsonNode) = d.set_member_part(grp, gid, pid, x))
  build_html(span(class = "mset")):
    member_label(g, g.toggle_part(pid), TOGGLES)
    tdiv(class = "seg"):
      button(class = if v != nil and v.get_bool: "on" else: ""):
        text "On"
        proc onclick(ev: Event, n: VNode) = put(%true)
      button(class = if v != nil and not v.get_bool: "on" else: ""):
        text "Off"
        proc onclick(ev: Event, n: VNode) = put(%false)
      button(class = if v == nil: "on" else: "", title = "The group leaves it as it is"):
        text "Unchanged"
        proc onclick(ev: Event, n: VNode) = put(nil)

proc seg_button(name: string, on: bool, value: string, put: proc (v: string)): VNode =
  build_html(button(class = if on: "on" else: "")):
    text name
    proc onclick(ev: Event, n: VNode) = put(value)

proc member_list(grp, gid, lid: string): VNode =
  let g = doc.gear(gid)
  let l = g.list_part(lid)
  let v = doc.group(grp)["sets"][gid]{lid}
  let gone = v != nil and v.kind == JString and l.option(v.get_str) == nil   # (its option went)
  proc put(x: string) = edit(proc (d: JsonNode) = d.set_member_part(grp, gid, lid, (if x == "": nil else: %x)))
  # (A few short options: buttons, as a switch's On, Off, Unchanged; more, a menu.)
  var chars = 0
  for o in l.options: chars += o.name_of("?").len
  let few = l.options.len <= 3 and chars <= 14 and not gone
  build_html(span(class = "mset")):
    member_label(g, l, LISTS)
    if few:
      tdiv(class = "seg"):
        for (oid, name) in option_pairs(l): seg_button(name, v.get_str("") == oid, oid, put)
        button(class = if v == nil: "on" else: "", title = "The group leaves it as it is"):
          text "Unchanged"
          proc onclick(ev: Event, n: VNode) = put("")
    else: choice((if gone: "\u0001" else: v.get_str("")),
           (if gone: @[("\u0001", "Pick one…")] else: @[]) & @[("", "Unchanged")] & option_pairs(l),
           l.name_of(g.name_of("?")), put)

proc member_knob(grp, gid, kid: string): VNode =
  let k = doc.gear(gid).knob(kid)
  let v = doc.group(grp)["sets"][gid]{kid}
  # (A number, or Unchanged lit: as a switch's On, Off, Unchanged.)
  build_html(label(class = if v != nil: "mknob set" else: "mknob")):
    text k.name_of(kid)
    tdiv(class = "seg kseg"):
      input(class = "in num", `type` = "number", min = $k.knob_lo, max = $k.knob_hi,
            placeholder = $k.knob_lo & "–" & $k.knob_hi, value = (if v != nil: $v.get_int else: "")):
        proc onchange(ev: Event, n: VNode) =
          let t = ($ev.value_of).strip
          var x: JsonNode = nil
          if t != "":
            try: x = %clamp(parse_int(t), k.knob_lo, k.knob_hi)
            except ValueError: return
          edit(proc (d: JsonNode) = d.set_member_part(grp, gid, kid, x))
      button(class = if v == nil: "on" else: "", title = "The group leaves it as it is"):
        text "Unchanged"
        proc onclick(ev: Event, n: VNode) =
          ev.prevent_default                    # (in a label: not a click on its field too)
          edit(proc (d: JsonNode) = d.set_member_part(grp, gid, kid, nil))

proc member_entry(grp, gid, pid: string): VNode =
  ## A control in a group, under its own gear (a footswitch, a controller's pad, knob or fader): set
  ## as what it stands for takes (`stands_for`: on or off, one of its states, a number); Remove takes
  ## it out.
  let c = doc.entry_control(gid, pid)
  let st = doc.stands_for(c)
  let v = doc.group(grp)["sets"][gid]{pid}
  let name = if gid == PEDAL_ID: doc.entry_name(gid, pid)
             else: doc.entry_label(gid, pid, doc.gear(gid).find_part(pid).name_of(pid))   # (mirroring: MUFF, not Pad 1)
  proc put(x: JsonNode) =
    edit(proc (d: JsonNode) =
      let s = d.group(grp).obj("sets")
      if x != nil: s.obj(gid)[pid] = x
      elif s{gid} != nil:
        s[gid].drop pid
        if s[gid].len == 0: s.delete gid)
  proc leave(): VNode =
    build_html(button(title = "Out of the group")):
      text "Remove"
      proc onclick(ev: Event, n: VNode) =
        ev.prevent_default
        put(nil)
  case st.kind
  of "knob":
    build_html(label(class = "mknob set")):
      text name
      tdiv(class = "seg kseg"):
        input(class = "in num", `type` = "number", min = $st.lo, max = $st.hi,
              placeholder = $st.lo & "–" & $st.hi, value = (if v != nil and v.kind == JInt: $v.get_int else: "")):
          proc onchange(ev: Event, n: VNode) =
            let t = ($ev.value_of).strip
            if t == "": return
            try: put(%clamp(parse_int(t), st.lo, st.hi))
            except ValueError: discard
        leave()
  of "states":
    build_html(span(class = "mset")):
      span(class = "mpart"): text name
      tdiv(class = "seg"):
        for (oid, oname) in option_pairs(st.list): seg_button(oname, v.get_str("") == oid, oid, proc (x: string) = put(%x))
        leave()
  else:
    build_html(span(class = "mset")):
      span(class = "mpart"): text name
      tdiv(class = "seg"):
        button(class = if v == %true: "on" else: ""):
          text "On"
          proc onclick(ev: Event, n: VNode) = put(%true)
        if st.can_off:
          button(class = if v == %false: "on" else: ""):
            text "Off"
            proc onclick(ev: Event, n: VNode) = put(%false)
        leave()

proc member_row(grp, gid: string): VNode =
  ## What a group sets one piece of gear's parts to, and its controls in the group (`member_entry`).
  let g = doc.gear(gid)
  let m = doc.group(grp)["sets"][gid]
  var did = ""
  for a in g.actions:
    if m{a.part_id}.get_bool(false) and did == "": did = a.part_id
  var entries: seq[string]
  for pid, _ in m.get_fields:
    if doc.entry_control(gid, pid) != nil: entries.add pid
  # (The Pedal: what's in it, each switch and the tuner added on the drawing; its own parts (its
  # variables, page, brightness) while it's in itself, its body clicked: `pedal_in`.)
  let own_in = gid == PEDAL_ID and pedal_in(grp)
  let shown = proc (p: JsonNode): bool =
    gid != PEDAL_ID or m{p.part_id} != nil or own_in and not (p.is_states or p.part_id == PEDAL_TUNER)
  let toggles = g.use_parts(TOGGLES, PU_SET).filter(shown)
  let lists = g.lists.filter(shown)
  let knobs = g.use_parts(KNOBS, PU_SET).filter(shown)
  let rows = toggles.len + lists.len + (if g.actions.len > 0: 1 else: 0) + entries.len
  # (More than one thing to set, or one and knobs: the gear's name above them and its knobs too, in
  # a table; one alone: beside it; only knobs: under it, side by side.)
  let stack = rows > 1 or rows == 1 and knobs.len > 0
  build_html(tdiv(class = if stack: "mrow stack" else: "mrow")):
    tdiv(class = "mtop"):
      go_link("gear", gid)
      span(class = "mctl"):
        for t in toggles: member_toggle(grp, gid, t.part_id)
        for l in lists: member_list(grp, gid, l.part_id)
        if g.actions.len > 0:
          choice(did, @[("", if g.toggles.len + g.lists.len > 0: "No action" else: "Do nothing")] &
                 action_pairs(g, "Trigger "), "Action", proc (v: string) =
            edit(proc (d: JsonNode) =
              for a in d.gear(gid).actions: d.set_member_part(grp, gid, a.part_id, nil)
              if v != "": d.set_member_part(grp, gid, v, %true)))
        for pid in entries: member_entry(grp, gid, pid)
        if rows == 0 and knobs.len == 0:
          span(class = "hint"): text "Nothing to set"
        if stack:                                   # (in the table, under its switches)
          for k in knobs: member_knob(grp, gid, k.part_id)
    if not stack and knobs.len > 0:
      tdiv(class = "mknobs"):
        for k in knobs: member_knob(grp, gid, k.part_id)

proc group_panel(id: string): VNode =
  let gr = doc.group(id)
  build_html(tdiv(class = "form")):
    tdiv(class = "kind"): text "Group"
    text_in(gr.name_of(id), "Name", proc (v: string) =
      if v != "": edit(proc (d: JsonNode) = d.group(id)["name"] = %v), "in name")
    h4:
      text "Sets"
      info("Applying " & gr.name_of(id) & " sets each of these. Anything not listed here, or set to Unchanged, " &
           "is left as it is.")
    if doc.stored_in(id):
      hint("A Store in group step changes these on the pedal; what's here is where they start.")
    if gr{"sets"}.len == 0: hint("It doesn't set anything yet.")
    else:
      tdiv(class = "members"):
        for gid, _ in gr["sets"].pairs:
          if doc.gear(gid) != nil: member_row(id, gid)
    tdiv:
      if group_edit == id: button_to("Done", proc () = group_edit = "", "btn primary")
      else: button_to("Choose gear…", proc () =
        picking = nil
        group_edit = id)
    label(class = "field"):
      input(`type` = "checkbox", checked = gr.is_exclusive):
        proc onchange(ev: Event, v: VNode) =
          let x = ev.checked_of
          edit(proc (d: JsonNode) = d.set_exclusive(id, x))
      text "Radio group"
      info(RADIO_WORDS)
    if gr.is_exclusive and gr.pedal_number == 0:
      hint("The pedal's Groups menu has room for 8 radio groups and they're taken, so this one can " &
           "only be changed here.")
    label(class = "field"):
      input(`type` = "checkbox", checked = gr{"show"}.get_bool(false)):
        proc onchange(ev: Event, v: VNode) =
          let x = ev.checked_of
          edit(proc (d: JsonNode) = d.group(id)["show"] = %x)
      text "Show in status"
      info("While the rig matches everything this group sets, the pedal's status line shows its name. " &
           "Handy for song sections like Verse and Chorus.")
    h4: text "Used by"
    used_list("group", id)
    if doc.group_ids.len > 1:
      h4: text "Order"
      order_buttons(doc.group_ids.find(id), doc.group_ids.len, proc (to: int) =
        edit(proc (d: JsonNode) = d.move_group(id, to)))
      hint("Its place on the left (or drag it).")
    tdiv(class = "danger-zone"):
      button_to("Delete " & gr.name_of(id), proc () =
        let name = gr.name_of(id)
        group_edit = ""
        deleted("Deleted " & name & ".", proc (d: JsonNode) = d.delete_group(id)), "btn danger")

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
      info("Teaches the pedal where this expression pedal's heel and toe are, so it sends every value " &
           "from heel to toe, even on a pedal that doesn't reach its ends. It's the pedal's own " &
           "(it fits the expression pedal plugged in), so it isn't part of the rig.")
    if cal_jack == j:
      let now = sim.link_calibrating(j - 1)
      hint(if real: "Rock it heel to toe, then Save." else: "Drag EXP " & $j & "'s slider from heel to toe, then Save.")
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
      hint(if not known: "Reading it…" elif (lo, hi) == (0, JACK_FULL): "Not calibrated: the full range."
           else: "Heel at " & cal_pct(lo) & ", toe at " & cal_pct(hi) & ".")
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
      hint(if r == nil: "Heel to toe, each knob goes through its own range."
           else: "Heel down sends " & $r{0}.get_int & ", toe down " & $r{1}.get_int & ".")
      label(class = "field"):
        text "Curve"
        choice(c{"curve"}.get_str("linear"), @[("linear", "Linear"), ("logarithmic", "Logarithmic"),
                                                ("exponential", "Exponential")], "Curve", proc (v: string) =
          edit_ctl(s, proc (d, c: JsonNode) =
            if v == "linear": c.drop "curve" else: c["curve"] = %v))
        info("How the knob follows the pedal. Linear: evenly, heel to toe. Logarithmic: most of the change " &
             "comes in the first part of the travel from the heel, leaving fine control near the toe (half way " &
             "is three quarters of the range). Exponential: fine control near the heel, most of the change near " &
             "the toe (half way is a quarter).")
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
        info("Global: the same on every page. Turn it off to give each page its own encoder.")
      if c.pedal_wide: hint("Scrolling, brightness and changing the page are always global.")
      elif own and c == nil: hint("Nothing on this page.")
    h4: text "Turning it"
    tdiv(class = "modes"):
      for (u, t, words) in uses: enc_use_button(u, t, words, use == u and not mirrored and not picking_mirror(ENC_SLOT))
      mirror_button(ENC_SLOT, "the encoder", mirrored)
    if mirrored:
      mirror_block(ENC_SLOT, "the encoder")
      hint("Its press does nothing while it mirrors; holding it opens the pedal's settings.")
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
            small: text "Sends up (1) or down (127) each click; the gear keeps the value"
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
            info("Its value at power-on: the " & (if g.is_memory: "number's" else: "knob's") & " own, so it changes there too.")
      h4: text "Pressing it"
      state_from_block(ENC_SLOT, c, "the encoder", false)
      state_body(ENC_SLOT, c, "enc", false)
      hint("Holding it opens the pedal's settings.")
      followers_block(ENC_SLOT)

proc page_slots(owner: string): seq[Slot] =
  ## What a page has: the pedal's footswitches, or a controller's pads, knobs, faders and encoder.
  if owner == PEDAL_ID:
    for i in 1 .. drawn.switches: result.add sw_slot(i)
    if drawn.encoder: result.add ENC_SLOT
  else:
    let g = doc.gear(owner)
    for p in g.pads: result.add pad_slot(owner, p.part_id)
    for p in g.dials & g.faders & g.encoders: result.add doc.dial_slot(owner, p.part_id)

proc page_item(owner, id: string, s: Slot, c: JsonNode): VNode =
  let pedal = owner == PEDAL_ID
  let name = if s == ENC_SLOT: "Encoder" elif pedal: "Footswitch " & $s.index
             else: (let pid = s.pad[s.pad.find('/') + 1 .. ^1]; doc.gear(owner).find_part(pid).name_of(pid))
  let (t, sid) = if s == ENC_SLOT: ("enc", "0") elif pedal: ("switch", $s.index) elif s.kind == "pad": ("pad", s.pad) else: ("dial", s.pad)
  build_html(li):
    a(class = "go"):
      text name & (if label_text(c) != "": " · " & label_text(c) else: "")
      proc onclick(ev: Event, v: VNode) =
        if pedal: page = id else: ctl_pages[owner] = id
        select(t, sid, push_history = true)
    if doc.shared(s): span(class = "hint"): text " global"

proc page_panel(owner, id: string): VNode =
  ## A page's settings, the pedal's or a controller's: its name, what's on it, its order.
  let pedal = owner == PEDAL_ID
  let k = doc.page_index(id, owner)
  let pg = doc.pages(owner)[k]
  let n = doc.pages(owner).len
  let paged = doc.paged(owner)
  let who = if pedal: "pedal" else: doc.gear(owner).name_of(owner)
  build_html(tdiv(class = "form")):
    tdiv(class = "kind"):
      text (if pedal: "" else: who & " · ") & (if paged: "Page " & $(k + 1) & " of " & $n else: "Page")
    text_in(pg.name_of(""), "Name", proc (v: string) =
      if v != "": edit(proc (d: JsonNode) = d.ensure_pages(owner)[k]["name"] = %v), "in name", "Page " & $(k + 1))
    if pedal and not doc.goes_elsewhere(id):
      p(class = "warn-box"): text "No switch on this page goes to another page: the pedal would stay here. Give one a “Go to page” or “Next page” step."
    h4: text(if pedal: "Footswitches and encoder" else: "Pads and knobs")
    ul(class = "used"):
      var any = false
      for s in page_slots(owner):
        let c = doc.control(s, id)
        if c != nil and (not pedal or c{"label"} != nil or c{"on"} != nil or s == ENC_SLOT):
          any = true
          page_item(owner, id, s, c)
      if not any: li(class = "hint"): text "None set up yet."
    if not paged:
      hint(if pedal: "The only page: + under the pedal adds another set of jobs for the footswitches."
           else: "The only page: + under the " & who & " adds another set of jobs for its pads and knobs.")
    else:
      if pedal: hint("Each page has its own footswitches and encoder; expression pedals are always global.")
      else:
        hint("Each page has its own pads, knobs and encoder; faders are always global. A step on the " & who &
             "'s Page changes it.")
      h4: text "On page enter"
      let root = "page:" & page_key(owner, id)
      if has_part_steps(root): steps_editor(doc_steps_of(root), root)
      else:
        hint("Runs whenever the " & who & " goes to this page, not when it starts on it.")
        tdiv: part_steps_add(root, "+ Add a step")
      h4: text "Order"
      order_buttons(k, n, proc (to: int) = edit(proc (d: JsonNode) = d.move_page_to(id, to, owner)))
      hint("The order “Next page” goes in (or drag the tabs).")
      tdiv(class = "danger-zone"):
        button_to("Delete this page", proc () =
          let name = pg.name_of(id)
          deleted("Deleted the page " & name & (if pedal: "" else: " of the " & who & "'s") & ".", proc (d: JsonNode) = d.delete_page(id, owner))
          let first = doc.page_ids(owner)[0]
          if pedal: page = first else: ctl_pages[owner] = first
          sel = Sel(t: "page", id: page_key(owner, first)), "btn danger")

proc color_row(n: int): VNode =
  ## One palette color.
  let uses = doc.color_uses(n)
  let used = uses.len > 0
  let sw = build_html(italic(class = "pswatch"))
  discard sw.styled("background:" & doc.hex_of(n))
  build_html(tdiv(class = "prow")):
    span(class = "pnum"): text $n
    sw
    input(`type` = "color", value = doc.base_hex(n), `aria-label` = "Color " & $n):
      proc onchange(ev: Event, v: VNode) =
        let hex = $ev.value_of
        edit(proc (d: JsonNode) = d.set_color(n, hex))
    if used: span(class = "hint", title = "Used by " & uses.join(", ")): text "in use"

proc display_of(d: JsonNode): JsonNode =
  if d{"display"} == nil: d["display"] = %*{"switches": true, "status": "changes", "log_midi": "both"}
  d["display"]

proc hears_block(k: int, h: JsonNode): VNode =
  ## One "When it hears…": what (a note, CC, PC), which number (or any),
  ## which channel (or any), and its steps.
  proc upd(f: proc (h: JsonNode)) = edit(proc (d: JsonNode) = f(d["on_midi"][k]))
  let c = h{"cases"}{0}
  let any_num = c{"match"} == nil
  let any_ch = h{"channel"} == nil
  build_html(tdiv(class = "eventbox")):
    tdiv(class = "evhead"):
      text "Hears"
      choice(h{"event"}.get_str("note"), @[("note", "a note"), ("cc", "a CC"), ("pc", "a Program Change")],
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
      button(class = "x", title = "Remove this MIDI in"):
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
  build_html(tdiv(class = "eventbox")):
    tdiv(class = "evhead"):
      text_in(t.name_of(id), "Timer name", proc (v: string) =
        if v != "": upd(proc (t: JsonNode) = t["name"] = %v), "in")
      text "after"
      text_in(secs_text(t{"ms"}.get_int(1000)), "Timer time", proc (v: string) =
        let ms = parse_secs(v)
        if ms < 10: (say("A time in seconds, like 0.2 or 300."); redraw())
        else: upd(proc (t: JsonNode) = t["ms"] = %ms), "in secs")
      button(class = "x", title = "Remove this timer"):
        text "✕"
        proc onclick(ev: Event, n: VNode) =
          let name = t.name_of(id)
          deleted("Deleted " & name & ".", proc (d: JsonNode) = d.delete_timer(id))
    steps_editor(doc_steps_of("timer:" & id), "timer:" & id)

proc rig_panel(): VNode =
  ## Cap'n (the pedal's body clicked, or App's screen box): the device the rig is drawn for, then
  ## the rig's own steps, not a control's, and its parts (the Pedal as gear: built in, switches'
  ## states, memories), live in Play.
  build_html(tdiv(class = "form")):
    tdiv(class = "kind"): text drawn.name
    tdiv(class = "title"): text CAPN
    if drawn.present:
      hint("Click a footswitch" & (if drawn.jacks > 0: ", an expression pedal" else: "") &
           (if drawn.encoder: " or the encoder" else: "") & " to set it up. The Device menu draws the rig for another pedal.")
    else:
      hint("The rig runs here, played by a controller's pads and knobs or MIDI it hears (no footswitches). " &
           "The Device menu draws it for a pedal.")
    tdiv(class = "adds"):
      button_to("Screen →", proc () = select("screen", "0", push_history = true), "btn")
    hint("What the rig does on its own, and what the pedal keeps: its page, brightness and variables.")
    if quiet(): pedal_now()
    h3: text "Rig steps"
    h4:
      text "On startup"
      info("Runs once at power-on, not when the rig changes: for waking gear, or a looper's resync.")
    steps_editor(doc_steps_of("start"), "start")
    h4:
      text "On any input"
      info("Runs after any switch, the encoder or an expression pedal does its own steps. " &
           "For a screensaver: stop it here and restart its timer.")
    steps_editor(doc_steps_of("touched"), "touched")
    h4:
      text "On power change"
      info("Runs when the power is plugged in or unplugged. An If… step with “The pedal is on power” tells which.")
    steps_editor(doc_steps_of("power_changed"), "power_changed")
    h4:
      text "On MIDI in"
      info("Runs when a note, CC or Program Change comes in; its steps can use what was heard.")
    for k, h in doc{"on_midi"}.get_elems: hears_block(k, h)
    tdiv: button_to("+ On MIDI in", proc () = edit(proc (d: JsonNode) = discard d.add_hears()), "btn")
    h4:
      text "Timers"
      info("A Start a timer step starts one; when it's up, it runs its steps. One that starts itself repeats.")
    for t in doc.timers: timer_block(t{"id"}.get_str)
    tdiv: button_to("+ Timer", proc () = edit(proc (d: JsonNode) = discard d.add_timer()), "btn")
    h3: text "Its parts"
    pedal_parts()

proc tuner_steps_section(): VNode =
  ## The Pedal's tuner's own steps (`gear.pedal.tuner`, TUNER.md): what opening and
  ## closing it do, however it's done. (On a device with no screen of its own, none, unless
  ## the rig has some: they're kept, and said to do nothing there.)
  let tun = tuner_steps_home(doc)
  let has_steps = tun{"do_on"}.get_elems.len + tun{"do_off"}.get_elems.len > 0
  if PEDAL_TUNER in lacking and not has_steps: return build_html(tdiv())
  build_html(tdiv(class = "tunersteps")):
    h4: text "Tuner"
    if PEDAL_TUNER in lacking:
      hint("The " & drawn.short_name & " has no screen: these are kept for a pedal with one.")
    hint("Whenever the tuner opens or closes. To mute while tuning: mute when it opens, unmute when it closes.")
    part_steps_block("do_on:" & PEDAL_ID & "/" & PEDAL_TUNER, "When it opens")
    part_steps_block("do_off:" & PEDAL_ID & "/" & PEDAL_TUNER, "When it closes")

const SCREEN_SETTINGS = ["show_battery"]   ## the pedal's own settings that are the screen's (Screen's panel)

proc screen_panel(): VNode =
  ## The pedal's screen (a click on it in the drawing, or Cap'n's Screen →): it larger, with
  ## the encoder's buttons, and what it shows: the rig's choices, and the pedal's own.
  let d = doc{"display"}
  let switches = d{"switches"}.get_bool(true)
  let status = d{"status"}.get_str("changes")
  let log_what = d{"log_midi"}.get_str("both")
  var mine: seq[PedalSettingRow]
  if pedal_state == "connected" and pedal_settings != nil:
    for r in pedal_rows:
      if r.key in SCREEN_SETTINGS: mine.add r
  build_html(tdiv(class = "form")):
    tdiv(class = "kind"): text drawn.name
    tdiv(class = "title"): text "Screen"
    screen_view()
    if mine.len > 0:
      h4: text "On this pedal"
      hint("The pedal’s own, whatever rig it has.")
      for r in mine: pedal_setting(r)
    h4: text "This rig's"
    hint("These go with this rig." &
         (if not has_screen(): " With no screen of its own, Status shows when something changes, and no footswitches."
          elif not drawn.present: " This device has no footswitches: their labels don't show."
          else: ""))
    if has_screen() and drawn.present:
      label(class = "field"):
        input(`type` = "checkbox", checked = switches):
          proc onchange(ev: Event, v: VNode) =
            let x = ev.checked_of
            edit(proc (d: JsonNode) = d.display_of["switches"] = %x)
        text "Footswitches"
      hint("Each footswitch’s label, in its color.")
    if has_screen():
      label(class = "field"):
        text "Status"
        choice(status, @[("always", "Always"), ("changes", "When something changes"), ("off", "Off")], "Status", proc (v: string) =
          edit(proc (d: JsonNode) = d.display_of["status"] = %v))
      hint("At rest: the page, and the group the rig is in.")
    label(class = "field"):
      text "MIDI log"
      choice(log_what, @[("both", "Sent and received"), ("out", "Sent"), ("in", "Received"), ("none", "Off")],
             "MIDI log", proc (v: string) =
        edit(proc (d: JsonNode) = d.display_of["log_midi"] = %v))
    tuner_steps_section()

proc settings_panel(): VNode =
  build_html(tdiv(class = "form")):
    tdiv(class = "title"): text "Settings"
    let own = pedal_state == "connected" and pedal_rows.len > 0 and pedal_settings != nil
    if own:
      h4: text "On this pedal"
      hint("The pedal’s own, whatever rig it has (the battery meter's in Screen).")
      for r in pedal_rows:
        if r.key notin SCREEN_SETTINGS: pedal_setting(r)
    if pedal_state == "connected" or sim_plays(): thru_section()
    hint((if own: "The rest goes" else: "These go") & " with this rig.")
    h4: text "Hold time"
    label(class = "field"):
      text "Held after"
      text_in(secs_text(doc.hold_ms), "Hold time", proc (v: string) =
        let ms = parse_secs(v)
        if ms < 300 or ms > 10000: (say("A time in seconds, between 0.3 and 10."); redraw())
        else: edit(proc (d: JsonNode) = d.set_hold_ms(ms)), "in secs")
      info("How long a press lasts before it counts as a hold, for everything a hold does: " &
           "Edit knobs, Run steps, Momentary, and an If… that checks how long it's held.")
    h4: text "LEDs"
    label(class = "field"):
      text "Dim level"
      percent_in(doc.rig_off_level, "Dim level", proc (v: int) =
        edit(proc (d: JsonNode) = d.set_rig_off_level(v)), lo = 0)
      info("How bright an LED is while its switch is off, so you can still see its color. " &
           "0% turns it off. A switch can set its own.")
    h4: text "Palette"
    hint("The colors the LEDs use, by number. Each LED sets its own brightness.")
    tdiv(class = "palette"):
      for n in 1 .. doc.colors: color_row(n)
    tdiv(class = "adds"):
      button_to("+ Color", proc () =
        edit(proc (d: JsonNode) = discard d.add_color()))
      button(class = "btn", disabled = doc.colors <= 1 or doc.color_used(doc.colors)):
        text "Remove color " & $doc.colors
        proc onclick(ev: Event, v: VNode) = edit(proc (d: JsonNode) = discard d.remove_last_color())
      if doc{"palette"} != nil:
        button_to("Back to the default", proc () =
          edit(proc (d: JsonNode) = d.reset_palette))
    let last_uses = doc.color_uses(doc.colors)
    if doc.colors > 1 and last_uses.len > 0:
      hint("Color " & $doc.colors & " can't go while it's used: by " & last_uses.join(", ") & ".")

proc detail_panel(): VNode =
  if sel.t == "":
    return build_html(tdiv(class = "intro")):
      if click_use == CLICK_EDIT:
        p(class = "small"): text "Click something to change it."
      else:
        p(class = "small"): text "To change something, turn on Select (the arrow) and click it."
        midi_log_view()
  case sel.t
  of "switch": switch_panel(parse_int(sel.id))
  of "gear": gear_panel(sel.id)
  of "group": group_panel(sel.id)
  of "exp": exp_panel(parse_int(sel.id))
  of "enc": enc_panel()
  of "pad": pad_panel(sel.id)
  of "dial": dial_panel(sel.id)
  of "page":
    let (owner, id) = page_split(sel.id)
    page_panel(owner, id)
  of "rig": rig_panel()
  of "screen": screen_panel()
  else: settings_panel()

proc pick_button(): VNode =
  ## Select (the arrow, at every load: a click on a switch, a group or gear
  ## selects it) or Play (the hand: a click plays it: presses a switch,
  ## applies a group, flips gear), side by side, one of them on. V and H pick
  ## them; Esc goes to Play.
  let on = click_use == CLICK_EDIT
  build_html(tdiv(class = "seg", role = "group", `aria-label` = "What a click does")):
    button(class = "btn icon pick" & (if on: " on" else: ""), `aria-label` = "Select", `aria-pressed` = (if on: "true" else: "false"), disabled = choosing(),
           title = "Select (V): click to edit; " & select_words() & "-click plays"):
      verbatim(PICK_ICON)
      proc onclick(ev: Event, v: VNode) = click_use = CLICK_EDIT
    button(class = "btn icon play" & (if on: "" else: " on"), `aria-label` = "Play", `aria-pressed` = (if on: "false" else: "true"), disabled = choosing(),
           title = "Play (H, Esc): click to press, apply or turn on and off; " & select_words() & "-click selects"):
      verbatim(HAND_ICON)
      proc onclick(ev: Event, v: VNode) = (if on: to_play())

proc panel_button(): VNode =
  ## A narrow window's panel (over the pedal) shown or hidden; a wide one has no such button (app.css).
  build_html(button(class = "btn icon panelbtn" & (if panel_open: " on" else: ""),
                   title = (if panel_open: "Hide the panel" else: "Show the panel"),
                   `aria-label` = "Panel", `aria-pressed` = (if panel_open: "true" else: "false"), disabled = choosing())):
    verbatim(PANEL_ICON)
    proc onclick(ev: Event, v: VNode) = panel_open = not panel_open

proc right(): VNode =
  build_html(aside(class = "right" & (if panel_open: " open" else: ""))):
    tdiv(class = "panelhead"):        # (a narrow window: the panel over the pedal: ✕ and its button close it)
      button(class = "btn icon panelx", title = "Close the panel", `aria-label` = "Close the panel"):
        text "✕"
        proc onclick(ev: Event, v: VNode) = panel_open = false
      span(class = "grow")
      panel_button()
    tdiv(class = "rbody", `data-sel` = (if sel.t == "": "" else: sel_label(sel))):
      if hist.len > 0: back_link()
      fieldset:
        detail_panel()

proc render(): VNode =
  drawn = rig_device(doc)
  if drawn != probs_drawn: find_problems()     # (another device: connected, or picked)
  steppers.set_len 0
  drag_lists.set_len 0
  valid_sel()
  freeze_controls(true)                        # (the document stays as it is while it's drawn)
  defer: freeze_controls(false)
  build_html(tdiv(class = "app" & (if click_use == CLICK_PLAY: " play" else: "") & (if native_app(): " native" else: "") &
                  (if short_window(): " short" else: "") & (if picking != nil or group_edit != "": " picking" else: ""))):
    left()
    right()
    if adding != nil: gear_picker()
    if replacing != nil: replace_view()
    if updating != nil: update_view()
    if making != nil: making_view()
    if sync_open: sync_view()
    if fw_dlg != nil: firmware_view()
    if learn_gear != "": learn_view()
    if notice != "":
      tdiv(class = "notice" & (if notice_error: " bad" else: ""), role = (if notice_error: "alert" else: "status")):
        span: text notice
        if notice_act != nil:
          button_to(notice_label, proc () =
            let act = notice_act
            notice = ""
            notice_act = nil
            act(), "btn link")
        if notice_error or (notice_act != nil and notice_label != "Undo"):
          button(class = "btn link close", `aria-label` = "Close"):
            text "×"
            proc onclick(ev: Event, n: VNode) =
              notice = ""
              notice_act = nil

# --- the app (apple/: native.js) --------------------------------------------------------------------
# Its toolbar does what the top bar does here, and its panel holds the right side: after each
# draw the right side goes into the panel's window (the first time, opening it), and what
# the toolbar shows goes to the app when it changes. The app's buttons call `icap_app_do`.

proc panel_attach() {.importjs: "icapPanelAttach(icapQ('aside.right'))".}
proc native_post(state: cstring) {.importjs: "icapNativePost(#)".}

proc native_state(): string =
  var rigs = new_j_array()
  for r in rig_rows():                    # (Your rigs: here and, connected, on the pedal)
    rigs.add %*{"id": r.id, "name": r.name, "tag": row_tag(r), "onPedal": r.pedal != nil and pedal_listed(),
                "serial": (if r.pedal != nil: r.pedal{"serial"}.get_int else: 0)}
  var examples = new_j_array()
  for e in EXAMPLE_DOCS: examples.add %e[1]
  var problems = new_j_array()
  if err_shown(): problems.add %*{"label": CANT_RUN, "text": up.error, "blocks": true}
  for pr in probs:
    let (s, _) = problem_sel(pr)
    problems.add %*{"label": (if s.t != "": sel_label(s) else: pr.what), "text": pr.text, "blocks": pr.blocks}
  let why = if have_pedal_js(): $pedal_unavailable() else: "Connecting isn't available here"
  let ped = if pedal == nil and fw_pedal == nil: (if pedal_state == "connecting": "connecting" else: "none")
            elif pedal_state == "": "connected" else: pedal_state
  # Picking, or a group's gear chosen (the page's banner, which the app's bars stand for): what to do,
  # its button (Cancel, Done), and what + makes for it ("gear", "group", or nothing).
  let (pick, pick_end, pick_add) =
    if picking != nil:
      (picking.prompt, "Cancel",
       if picking.ctl_ok != nil: "" elif picking.want == W_GROUP: "group" else: "gear")
    elif group_edit != "":
      ("Pick gear to add it to " & doc.group(group_edit).name_of("the group") & " or take it out.", "Done", "")
    else: ("", "", "")
  $(%*{"type": "state", "rig": doc.rig_name, "rigId": doc.rig_id, "rigs": rigs, "examples": examples,
       "canUndo": past.len > 0, "canRedo": future.len > 0,
       "mode": (if click_use == CLICK_PLAY: "play" else: "select"),
       "panelOpen": panel_open and picking == nil and group_edit == "",   # (picking, the sheet down: back after)
       "title": (if sel.t == "": "" else: sel_label(sel)), "problems": problems,
       "pedal": ped, "unavailable": why,
       "busy": picking != nil or group_edit != "" or sync_open or fw_dlg != nil or learn_gear != "" or making != nil,
       "pick": pick, "pickEnd": pick_end, "pickAdd": pick_add,
       "notice": (if notice == "": new_j_null() else: %*{"id": notice_id, "text": notice, "error": notice_error,
                                                     "action": (if notice_act != nil: notice_label else: "")})})

proc native_after_render() =
  panel_attach()
  native_post(cstring(native_state()))

proc open_text(t: string) =
  ## A rig from a file's text, as a new rig (Open a file).
  try:
    let d = parse_json(t)
    let bad = version_error(d)
    if bad == "": add_rig(d)
    elif OLD_FORMAT in bad: oops("That rig is in a format this editor can't open.")
    else: oops("That file isn't an iCap'n document.")
  except: oops("That file isn't JSON.")

proc icap_app_do(action, arg: cstring) {.exportc.} =
  ## What the app's toolbar and menus ask for.
  let a = $arg
  case $action
  of "undo": undo()
  of "redo": redo()
  of "select_mode": click_use = CLICK_EDIT
  of "play_mode": to_play()
  of "add_group": add_group_clicked()
  of "add_gear": add_gear_clicked()
  of "notice_act", "notice_done":         # the app's alert or pill: its button, or closed
    if a == $notice_id:
      let act = if $action == "notice_act": notice_act else: nil
      notice = ""
      notice_act = nil
      if act != nil: act()
  of "end_pick":                          # (the app's Cancel or Done: the banner's)
    if picking != nil: picking = nil
    elif group_edit != "": group_edit = ""
  of "panel": panel_open = a == "1"
  of "rig": (if a != doc.rig_id: open_rig(a))
  of "pedal_rig":                         # one only on the pedal, by its serial
    for r in rig_rows():
      if r.id == "" and r.pedal != nil and $r.pedal{"serial"}.get_int == a: open_row(r)
  of "new_rig": add_rig(new_doc(), "My rig")
  of "duplicate": add_rig(doc, doc.rig_name & " copy")
  of "delete_rig": delete_row(open_row_of())           # (connected: here and on the pedal)
  of "remove_from_pedal": remove_from_pedal(open_row_of())
  of "rename": edit(proc (d: JsonNode) = d["name"] = %(if a.strip == "": "My rig" else: a.strip))
  of "example":
    let k = try: parse_int(a) except ValueError: -1
    if k in 0 ..< EXAMPLE_DOCS.len: add_rig(parse_json(EXAMPLE_DOCS[k][3]), EXAMPLE_DOCS[k][1])
  of "open_text": open_text(a)
  of "open_file": choose_file(proc (t: cstring) = (open_text($t); redraw()))
  of "export":
    native_post(cstring($(%*{"type": "export", "name": slug_file(doc.rig_name) & ".json", "text": doc.pretty})))
  of "problem":
    let k = (try: parse_int(a) except ValueError: -1) - (if err_shown(): 1 else: 0)
    if k in 0 ..< probs.len:
      let (s, pg) = problem_sel(probs[k])
      if pg != "": page = pg
      if s.t != "": select(s.t, s.id)
  of "connect": connect_now(true)
  of "disconnect": disconnect()
  of "update":
    if fw_pedal != nil:
      fw_dlg = %*{"kind": "other", "firmware": parse_json($fw_pedal.pedal_firmware)}
  else: discard
  redraw()

proc icap_app_redraw() {.exportc.} = redraw()


proc logs_follow(snap: bool) {.importjs: "icapLogsFollow(#)".}

proc after_render() =
  if tip_open != "": fit_tip()
  if adding != nil and adding.focus:
    adding.focus = false
    focus_picker()
  # Somewhere new starts at the top; going back returns to where it was left.
  let place = sel.t & ":" & sel.id & "@" & cur_page()
  if place != shown_place:
    set_panel_scroll(max(back_scroll, 0))
    shown_place = place
  back_scroll = -1
  var pairs: seq[cstring]
  if sel.t != "" and picking == nil and group_edit == "" and not quiet() and not short_window():   # (short: a section at a time)
    let me = "#left [data-t=\"" & sel.t & "\"][data-id=\"" & sel.id & "\"]"
    for (t, id) in links(sel):
      let other = "#left [data-t=\"" & t & "\"][data-id=\"" & id & "\"]"
      if is_control(sel.t):
        pairs.add cstring(me)
        pairs.add cstring(other)
      elif is_control(t):
        pairs.add cstring(other)
        pairs.add cstring(me)
  if pick_focus != "":                      # (a pick made: what it was for, in sight and focused)
    focus_picked(cstring(pick_focus))
    pick_focus = ""
  if open_menu != "": clamp_menus()        # (inside the window: a narrow one's ⚠ ran off its right)
  bar_rows()                               # (one row or two: the panel's button never wrapped)
  fit_short(short_window())                # (first: the lines go where the drawings are, scaled)
  draw_lines(pairs)
  logs_follow(log_snap)
  log_snap = false
  if native_app(): native_after_render()

# --- start ------------------------------------------------------------------------------------------

proc start() =
  discard set_interval(sync_thru, 1000)    # (MIDI devices on this computer, passed to and from what plays the rig)
  mac = on_mac()
  dev = dev_flag()
  start_rigs()
  start_local_midi()
  if have_pedal_js() and $pedal_unavailable() == "" and
     ($storage_get("icapn-pedal-id") != "" or in_plugin()) and   # (the plugin's engine always there)
     $storage_get(PEDAL_OFF_KEY) != "1":
    if in_plugin():                             # (its Web MIDI is the plugin's: nothing to allow)
      discard set_timeout(proc () = connect_now(false), 0)   # (once the page has drawn)
    else: midi_allowed(proc (ok: bool) = (if ok: connect_now(false)))
  listen_storage(proc (key: cstring) = storage_changed($key))
  # Switches (when a click presses them: `click_use`), the jacks' switches, the push
  # and the encoder's buttons are pressed while held, wherever the pointer goes
  # before it's let go. (A click that selects: the switch's onclick.)
  listen_capture("scroll", proc (ev: Event) = page_scroll_at = now_ms())
  listen("pointerdown", proc (ev: Event) =
    selects_at_down = selects
    choosing_at_down = choosing()
    mouse_focus(true)
    if ev.button_of != 0: return              # (the right button's kept for a menu)
    # A touch that stops a scroll (a flick still moving) only stops it: nothing pressed or turned.
    if $ev.pointer_type == "touch" and now_ms() - page_scroll_at < 250: return
    let sw = ev.closest_data("#left .sw", "id")
    if sw != "" and ev.click_of.press and not choosing(): press(parse_int($sw), true)
    let pd = ev.closest_data("#left [data-pad]", "pad")
    if pd != "" and ev.click_of.press and not choosing(): pad_press($pd, true)
    let dl = ev.closest_data("#left [data-dial]", "dial")
    if dl != "" and ev.click_of.press and not choosing():
      if ev.inside(".labenc"): enc_down($dl, ev.client_y)    # (a controller's encoder: pushed too)
      else:
        dial_drag = $dl
        dial_drag_y = ev.client_y
    if ev.inside("#left .encctl") and ev.click_of.press and not choosing(): enc_down("pedal", ev.client_y)
    let toe_j = ev.closest_data("[data-toe]", "toe")
    if toe_j != "": toe(parse_int($toe_j), true)
    if ev.closest_data("[data-push]", "push") != "": push(true)
    if ev.inside("#screenbig"):         # (the panel's screen, as the encoder: dragged, turned; pressed, pushed)
      enc_down("pedal", ev.client_y)
    if ev.closest_data("[data-hold]", "hold") != "": sim_hold()
    let dir = ev.closest_data("[data-turn]", "turn")
    if dir != "":                            # (held: it repeats, after a moment, as − and + do)
      ev.prevent_default()
      turn_stop()
      turn_held(parse_int($dir), 0))
  # Over the pedal (a narrow window), the panel closes at a click on the pedal's side that
  # selects nothing (in Play, a press; in Select, something that can't be): not the top
  # bar, a menu or a field. Not while choosing (a pick, a group's gear): the panel's back after.
  listen("click", proc (ev: Event) =
    if panel_open and selects == selects_at_down and not choosing_at_down and narrow() and ev.inside("#left") and
       not ev.inside("#left .bar, .menu") and not ev.in_field:
      panel_open = false
      redraw())
  # An ⓘ's bubble goes at a click elsewhere, or a scroll.
  listen("click", proc (ev: Event) =
    if tip_open != "" and not ev.inside(".info"):
      tip_open = ""
      redraw())
  listen_capture("scroll", proc (ev: Event) =
    if tip_open != "":
      tip_open = ""
      redraw())
  # The knob layout preview: a click picks a switch, and a click on another swaps them
  # (dragging one onto another swaps too: `drag_drop`).
  listen("click", proc (ev: Event) =
    let k = ev.closest_data("[data-kl]", "kl")
    if drag_swallow or k == "" or sel.t != "switch" or kl_swap == nil: return
    let idx = parse_int(sel.id)
    let a = parse_int($k)
    if kl_pick == (idx, a): kl_pick = (-1, -1)
    elif kl_pick[0] == idx and kl_pick[1] >= 0:
      let p = kl_pick[1]
      kl_pick = (-1, -1)
      kl_swap(p, a)
    else: kl_pick = (idx, a)
    redraw())
  listen("pointerup", proc (ev: Event) =
    for i in 1 .. drawn.switches:
      if sw_down[i - 1]: press(i, false)
    for j in 1 .. drawn.jacks:
      if toe_down[j - 1]: toe(j, false)
    let pads_down = pad_down
    for key in pads_down: pad_press(key, false)
    dial_drag = ""
    enc_up()
    if push_down: push(false))
  listen("input", proc (ev: Event) =
    let j = ev.closest_data("#left [data-exp]", "exp")
    if j == "": return
    let v = parse_int($ev.value_of)
    exp_pos[parse_int($j) - 1] = v
    if sim != nil: sim.set_expression(parse_int($j) - 1, v / 127)
    redraw())
  listen("pointermove", proc (ev: Event) =
    enc_move(ev.client_y)
    if dial_drag == "": return
    let steps = int((dial_drag_y - ev.client_y) / 3)      # up turns it up, a step every 3 px
    if steps == 0: return
    dial_drag_y -= float(steps * 3)
    dial_turn(dial_drag, steps))
  listen("wheel", proc (ev: Event) =
    # A scroll of the page goes on over a knob (or the encoder, or the screen) it reaches: only a
    # wheel that starts there turns it (a pause in the scroll starts over).
    let t = now_ms()
    # (Picking, or choosing a group's gear: nothing turns; the page scrolls.)
    let over = not choosing() and (ev.inside("#left [data-dial]") or ev.inside(".encctl") or ev.inside("canvas.lcd"))
    if not over or t - page_wheel_at < 400:
      page_wheel_at = t
      return
    let dl = ev.closest_data("#left [data-dial]", "dial")
    if dl != "" and click_use != CLICK_EDIT:
      ev.prevent_default()
      dial_turn($dl, if ev.delta_y > 0: -1 else: 1)
    elif ev.inside(".encctl"):
      ev.prevent_default()
      if ev.delta_y != 0: encoder_scrolled(ev.delta_y)
    elif ev.inside("canvas.lcd"):         # the screen (either) turns the encoder: down the list is clockwise
      ev.prevent_default()
      screen_scrolled(ev.delta_y))
  listen("keydown", proc (ev: Event) =
    let k = $ev.key_of
    if k == "Tab": mouse_focus(false)
    if k == "Escape":
      if tip_open != "": tip_open = ""
      elif adding != nil:                   # Add gear: its search cleared, then it closed
        if adding.query != "":
          adding.query = ""
          adding.hi = 0
        else: adding = nil
      elif replacing != nil: replacing = nil
      elif updating != nil: updating = nil
      elif making != nil: making = nil
      elif learn_gear != "": learn_close()
      elif drag.on: drag_cancel()
      elif picking != nil: picking = nil
      elif group_edit != "": group_edit = ""
      elif open_menu != "": open_menu = ""
      elif panel_open and narrow() and not ev.in_field: panel_open = false   # (over the pedal)
      elif click_use == CLICK_EDIT and not ev.in_field: to_play()             # the picker off
      else: return
      redraw()
      return
    if ev.in_field: return
    if ev.mod_z:
      ev.prevent_default()
      if ev.shift: redo() else: undo()
      redraw()
      return
    if k.len == 1 and k[0] in Digits and not ev.repeated:
      press((parse_int(k) + 9) mod 10 + 1, true)
    elif k in ["g", "G"] and not (ev.meta_key or ev.ctrl_key or ev.alt_key) and adding == nil:   # Add gear
      add_gear_clicked()
      redraw()
    elif k in ["v", "V", "h", "H"] and not (ev.meta_key or ev.ctrl_key or ev.alt_key):   # Select, Play
      if k in ["v", "V"]: click_use = CLICK_EDIT
      elif click_use == CLICK_EDIT: to_play()
      redraw())
  listen("keyup", proc (ev: Event) =
    let k = $ev.key_of
    if k.len == 1 and k[0] in Digits and not ev.in_field: press((parse_int(k) + 9) mod 10 + 1, false))
  listen("pointerdown", drag_down)
  listen("pointermove", drag_moved)
  listen("pointerup", drag_up)
  listen("pointercancel", proc (ev: Event) =
    dial_drag = ""                          # (a touch that became a scroll: no knob turning on)
    enc_cancel()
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
  listen("pointerup", proc (ev: Event) = (step_end(); turn_stop()))
  listen("pointercancel", proc (ev: Event) = (step_end(); turn_stop()))
  listen("blur", proc (ev: Event) = (step_end(); turn_stop()))
  listen("mousedown", proc (ev: Event) =
    if open_menu != "" and not ev.inside(".menuwrap"):
      open_menu = ""
      redraw())
  listen("resize", proc (ev: Event) =
    if short_window() != short_was: redraw()     # (taller or shorter than a short window's: its layout)
    after_render())
  raf(sim_frame)
  set_renderer(render, "root", after_render)

start()
