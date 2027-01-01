## The browser's own calls for the editor (main.nim): storage, timers, events, the page, as JS;
## and its icons.

import std/strutils
import karax/vdom
from karax/kdom import Event

# --- browser bits ------------------------------------------------------------------------

const
  UNDO_ICON* = """<svg viewBox="0 0 24 24" width="16" height="16" aria-hidden="true"><path d="M9 14 4 9l5-5"/><path d="M4 9h10.5a5.5 5.5 0 0 1 0 11H11"/></svg>"""
  PICK_ICON* = """<svg viewBox="-1.5 1.5 24 24" width="16" height="16" overflow="visible" aria-hidden="true"><path d="M4.04 4.69a.5.5 0 0 1 .65-.65l16 6.5a.5.5 0 0 1-.06.95l-6.13 1.58a2 2 0 0 0-1.43 1.43l-1.58 6.13a.5.5 0 0 1-.95.06z"/></svg>"""  ## the picker (Select): an arrow, as the pointer it makes (a little right, and up a pixel: where it looks centered)
  HAND_ICON* = """<svg viewBox="0 0 24 24" width="16" height="16" aria-hidden="true"><path d="M22 14a8 8 0 0 1-8 8"/><path d="M18 11v-1a2 2 0 0 0-4 0"/><path d="M14 10V9a2 2 0 0 0-4 0v1"/><path d="M10 9.5V4a2 2 0 0 0-4 0v10"/><path d="M18 11a2 2 0 1 1 4 0v3a8 8 0 0 1-8 8h-2c-2.8 0-4.5-.86-6-2.3l-3.6-3.6a2 2 0 0 1 2.8-2.8L7 15"/></svg>"""  ## Play: a hand, as the pointer it makes
  PANEL_ICON* = """<svg viewBox="0 0 24 24" width="16" height="16" aria-hidden="true"><rect x="3" y="4" width="18" height="16" rx="2"/><path d="M15 4v16"/></svg>"""   ## the panel (a narrow window: over the pedal), shown or hidden
  REDO_ICON* = """<svg viewBox="0 0 24 24" width="16" height="16" aria-hidden="true"><path d="m15 14 5-5-5-5"/><path d="M20 9H9.5a5.5 5.5 0 0 0 0 11H13"/></svg>"""
  TURN_DOWN_ICON* = """<svg viewBox="0 0 24 24" width="16" height="16" aria-hidden="true"><path d="M5.0 12.5A7 7 0 1 0 10.5 6.2" fill="none" stroke="currentColor" stroke-width="2.4"/><path d="M11.4 10.1L5.2 7.3L9.7 2.2Z" fill="currentColor"/></svg>""" ## ↺: knob editing's arrow that turns the value down, drawn as the pedal's
  SETTINGS_ICON* = """<svg viewBox="0 0 24 24" width="16" height="16" aria-hidden="true" fill="none" stroke="currentColor" stroke-width="2" stroke-linejoin="round"><path d="M19.2 10.2L21.9 10.5L21.9 13.5L19.2 13.8L18.3 15.8L20 17.9L17.9 20L15.8 18.3L13.8 19.2L13.5 21.9L10.5 21.9L10.2 19.2L8.2 18.3L6.1 20L4 17.9L5.7 15.8L4.8 13.8L2.1 13.5L2.1 10.5L4.8 10.2L5.7 8.2L4 6.1L6.1 4L8.2 5.7L10.2 4.8L10.5 2.1L13.5 2.1L13.8 4.8L15.8 5.7L17.9 4L20 6.1L18.3 8.2Z"/><circle cx="12" cy="12" r="3"/></svg>"""   ## the pedal's setup: a gear
  BACK_ICON* = """<svg viewBox="0 0 24 24" width="16" height="16" aria-hidden="true" fill="none" stroke="currentColor" stroke-width="2.4" stroke-linecap="round" stroke-linejoin="round"><path d="M11 18l-6-6 6-6"/><path d="M5 12h14"/></svg>"""   ## ...and back out of it
  TURN_UP_ICON* = """<svg viewBox="0 0 24 24" width="16" height="16" aria-hidden="true"><path d="M19.0 12.5A7 7 0 1 1 13.5 6.2" fill="none" stroke="currentColor" stroke-width="2.4"/><path d="M12.6 10.1L18.8 7.3L14.3 2.2Z" fill="currentColor"/></svg>"""   ## ↻: ... and up

proc storage_get*(key: cstring): cstring {.importjs: "icapStore.get(#)".}
  ## What the editor keeps (native.js: this page's storage; in the app and the plugin, rigs are
  ## the app's files: apple/README.md, "Rigs").
proc storage_set*(key, value: cstring) {.importjs: "icapStore.set(#, #)".}
proc listen_storage*(cb: proc (key: cstring)) {.importjs: "window.addEventListener('storage', (e) => #(e.key || ''))".}
proc panel_scroll*(): int {.importjs: "((e) => e ? Math.round(e.scrollTop) : 0)(icapQ('.rbody'))".}
proc set_panel_scroll*(y: int) {.importjs: "((y) => { const e = icapQ('.rbody'); if (e) e.scrollTop = y; })(#)".}
proc storage_drop*(key: cstring) {.importjs: "icapStore.drop(#)".}
proc fresh_id*(): cstring {.importjs: "(() => (crypto.randomUUID ? crypto.randomUUID() : String(Math.random()).slice(2) + Date.now().toString(36)).replace(/-/g, '').slice(0, 16))()".}
proc set_timeout*(cb: proc (), ms: int): int {.importjs: "setTimeout(#, #)".}
proc clear_timeout*(t: int) {.importjs: "clearTimeout(#)".}
proc listen*(kind: cstring, cb: proc (ev: Event)) {.importjs: "icapListen(#, #, {passive: false})".}
  ## (On this window, and the panel's in the app: native.js.)
proc mouse_focus*(on: bool) {.importjs: "((on) => icapForDocs((d) => d.documentElement.classList.toggle('mouse', on)))(#)".}
  ## Focus a click left (a switch is a button) gets no ring, though a key pressed after it
  ## (V, a digit) makes it keyboard focus to the browser; Tab brings the rings back.
proc narrow*(): bool {.importjs: "icapNarrow()".}
proc short_window*(): bool {.importjs: "icapShort()".}
proc fit_short*(on: bool) {.importjs: "icapFitShort(#)".}
proc focus_picked*(key: cstring) {.importjs: "icapFocusPicked(#)".}
proc clamp_menus*() {.importjs: "icapClampMenus()".}
proc bar_rows*() {.importjs: "icapBarRows()".}
proc native_app*(): bool {.importjs: "(!!window.icapNative)".}
proc in_plugin*(): bool {.importjs: "(!!window.icapPlugin)".}   ## the "iCap'n" plugin's window (apple/PLUGIN.md)
  ## The panel's over the pedal (a narrow window; in the app, a sheet: native.js).
  ## A window too narrow for the panel beside the pedal (app.css): it opens over it.
proc key_of*(ev: Event): cstring {.importjs: "#.key".}
proc repeated*(ev: Event): bool {.importjs: "#.repeat".}
proc mod_z*(ev: Event): bool {.importjs: "((e) => (e.metaKey || e.ctrlKey) && e.key.toLowerCase() === 'z')(#)".}
proc shift*(ev: Event): bool {.importjs: "#.shiftKey".}
proc meta_key*(ev: Event): bool {.importjs: "!!#.metaKey".}
proc ctrl_key*(ev: Event): bool {.importjs: "!!#.ctrlKey".}
proc alt_key*(ev: Event): bool {.importjs: "!!#.altKey".}
proc on_mac*(): bool {.importjs: "(() => { const n = navigator; return /mac|iphone|ipad|ipod/i.test((n.userAgentData && n.userAgentData.platform) || n.platform || ''); })()".}
  ## (On a Mac, Ctrl-click is a right-click: ⌘ selects there; Ctrl elsewhere.)
  ## A phone or tablet (no mouse to hover with): taps play there, by default.
proc text_focused*(): bool {.importjs: "(() => { const e = icapActive(); return !!(e && e.matches && e.matches('textarea, select, [contenteditable], input:not([type=range]):not([type=checkbox]):not([type=radio]):not([type=button])')); })()".}
proc in_field*(ev: Event): bool {.importjs: "((e) => !!(e.target && e.target.closest && e.target.closest('input, select, textarea')))(#)".}
proc blur_target*(ev: Event) {.importjs: "#.target.blur()".}
proc checked_of*(ev: Event): bool {.importjs: "#.target.checked".}
proc value_of*(ev: Event): cstring {.importjs: "#.target.value".}
proc delta_y*(ev: Event): float {.importjs: "((e) => e.deltaY * ([1, 16, 400][e.deltaMode] || 1))(#)".}
  ## (In px: a wheel in lines or pages, as about that many px.)
proc closest_data*(ev: Event, sel, key: cstring): cstring {.
  importjs: "((e, s, k) => { const x = e.target && e.target.closest && e.target.closest(s); return x ? (x.dataset[k] || '') : ''; })(#, #, #)".}
proc inside*(ev: Event, sel: cstring): bool {.importjs: "((e, s) => !!(e.target && e.target.closest && e.target.closest(s)))(#, #)".}
proc url_example*(): cstring {.importjs: """(() => { try { const p = new URLSearchParams(location.search);
  return p.has('example') ? (p.get('example') || '*') : ''; } catch (e) { return ''; } })()""".}
  ## `?example` (the first example) or `?example=<id>`: a first launch opens that example, not an
  ## empty rig (the editor's tests start from the band rig so).
proc dev_flag*(): bool {.importjs: """(() => { try {
  if (/[?&]dev\b/.test(location.search)) localStorage.setItem('icapn-dev', '1');
  return localStorage.getItem('icapn-dev') === '1'; } catch (e) { return false; } })()""".}
proc download*(name, text: cstring) {.importjs: """((n, t) => { const a = document.createElement('a');
  a.href = URL.createObjectURL(new Blob([t], {type: 'application/json'})); a.download = n; a.click();
  setTimeout(() => URL.revokeObjectURL(a.href), 1000); })(#, #)""".}
proc choose_file*(cb: proc (text: cstring)) {.importjs: """((cb) => { const i = document.createElement('input');
  i.type = 'file'; i.accept = '.json,application/json'; i.onchange = () => i.files[0] && i.files[0].text().then(cb); i.click(); })(#)""".}
proc draw_lines*(pairs: seq[cstring]) {.importjs: """((ps) => {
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

proc slug_file*(name: string): string =
  for c in name.to_lower_ascii:
    if c in {'a'..'z', '0'..'9'}: result.add c
    elif result.len > 0 and result[^1] != '-': result.add '-'
  result = result.strip(chars = {'-'})
  if result == "": result = "my-rig"

proc styled*(n: VNode, css: string): VNode =
  ## Karax's `style` drops CSS custom properties; set the attribute itself.
  n.set_attr("style", css)
  n
