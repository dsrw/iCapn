## The editor's calls (main.nim) into the simulator (sim/web/sim.bundle.js) and a real pedal
## (pedal.js, PEDAL-CONNECT.md), as JS: a pedal has the simulator's surface, so both are a `JsSim`.

# --- the simulator: the firmware's own code on the host engine (sim/web/sim.bundle.js; ?engine=nemu:
# the real firmware image in an emulated RP2040), its engine fetched as the page loads -----------

type
  JsSim* = ref object of RootObj
  JsImage* = ref object of RootObj

proc have_sim*(): bool {.importjs: "(typeof IcapSim !== 'undefined' && typeof IcapSimLoader !== 'undefined')".}
proc sim_loaded*(): bool {.importjs: "IcapSimLoader.loaded()".}
proc load_sim*(done: proc (error: cstring)) {.
  importjs: "((d) => IcapSimLoader.load().then(() => d(''), (e) => d(String((e && e.message) || e))))(#)".}
  ## The page's engine (and, for the emulator, the firmware it boots), fetched.
proc new_sim*(image: JsImage, on_leds: proc (cols: seq[cstring]), program: seq[int], config: seq[int], board: cstring): JsSim {.
  importjs: "new IcapSim({imageData: #, onLeds: (c) => #(c), store: {program: new Uint8Array(#), config: new Uint8Array(#)}, board: # || undefined})".}
proc start*(s: JsSim) {.importjs: "#.start()".}
proc boot_fast*(s: JsSim) {.importjs: "#.bootFast()".}
proc halt*(s: JsSim) {.importjs: "#.stop()".}
proc switch_down*(s: JsSim, i: int) {.importjs: "#.switchDown(#)".}
proc switch_up*(s: JsSim, i: int) {.importjs: "#.switchUp(#)".}
proc encoder_down*(s: JsSim) {.importjs: "#.encoderDown()".}
proc encoder_up*(s: JsSim) {.importjs: "#.encoderUp()".}
proc encoder_hold*(s: JsSim) {.importjs: "#.encoderHold()".}
  ## What holding the push does, at once (SysEx INPUT 5): home, setup; elsewhere, back.
proc encoder_turn*(s: JsSim, dir, steps: int) {.importjs: "#.encoderTurn(#, #)".}
proc set_expression*(s: JsSim, j: int, f: float) {.importjs: "#.setExpression(#, #)".}
proc lcd_dirty*(s: JsSim): bool {.importjs: "#.lcd.dirty".}
proc clear_dirty*(s: JsSim) {.importjs: "#.lcd.dirty = false".}
proc take_midi*(s: JsSim): seq[int] {.importjs: "#.takeMidi()".}
proc send_midi*(s: JsSim, bytes: seq[int]): bool {.importjs: "#.sendMidi(#)".}
const CONTROLLERS_PORT* = 1
  ## The pedal's second USB port, "iCap'n Controllers" (CONTROLLERS.md, "Where it goes"): the
  ## traffic of the controllers the rig plays (sim/pedal-core.mjs's PORT_CONTROLLERS).
proc take_midi_on*(s: JsSim, port: int): seq[int] {.importjs: "#.takeMidi(#)".}
proc send_midi_on*(s: JsSim, bytes: seq[int], port: int): bool {.importjs: "#.sendMidi(#, #)".}
  ## ...MIDI out on that port, and in on it (a connected pedal: its Controllers port, if it has one).
proc link_show*(s: JsSim, screen, kind: cstring, index: int) {.
  importjs: "((s, sc, k, i) => s.link && s.link.showScreen({screen: sc, kind: k, index: i}).catch((e) => s.onError && s.onError(e)))(#, #, #, #)".}
proc link_release*(s: JsSim) {.importjs: "((s) => s.link && s.link.releaseScreen().catch((e) => s.onError && s.onError(e)))(#)".}
proc link_do*(s: JsSim, toggle: bool, id: cstring, done: proc (ok: bool)) {.
  importjs: "((s, t, id, d) => { const l = s.link, f = l && (t ? l.toggleGear : l.applyGroup); if (!f) return d(false); f.call(l, id).then(() => d(true), () => d(false)); })(#, #, #, #)".}
  ## Apply group `id`, or flip on/off memory `id` (SysEx DO); false: refused (none such there yet), or it's gone.
proc link_set_page*(s: JsSim, k: int, done: proc (ok: bool)) {.
  importjs: "((s, k, d) => s.link && s.link.setPage ? s.link.setPage(k).then(() => d(true), () => d(false)) : d(false))(#, #, #)".}
  ## The pedal to page `k` (SysEx PAGE); false: refused (no such page there yet), or it's gone.
proc now_ms*(): float {.importjs: "Date.now()".}
proc link_send_midi*(s: JsSim, msgs: seq[seq[int]]) {.
  importjs: "((s, m) => s.link && s.link.sendMidi(m, 'both').catch((e) => s.onError && s.onError(e)))(#, #)".}
proc link_full_brightness*(s: JsSim) {.
  importjs: "((s) => s.link && s.link.writeSettings({brightness: 100}).catch(() => {}))(#)".}
proc link_mode*(s: JsSim, mode: cstring) {.importjs: "((s, m) => s.link && s.link.setMode(m).catch((e) => s.onError && s.onError(e)))(#, #)".}
proc link_subscribe*(s: JsSim, cb: proc (kind: cstring, index, value: int)) {.
  importjs: "((s, cb) => s.link && s.link.subscribe((e) => cb(e.type, e.type === 'page' ? (e.page ?? -1) : (e.index ?? -1), e.type === 'switch' || e.type === 'push' ? +!!e.down + (e.driven ? 2 : 0) : e.type === 'config' ? (e.rig ? 1 : 0) + (e.settings ? 2 : 0) : e.type === 'jack' ? (e.position ?? 0) : e.type === 'midi' ? (e.dir === 'in' ? (e.bytes[0] << 16) | (e.bytes[1] << 8) | (e.bytes[2] ?? 0) : -1) : (e.value ?? 0))).catch(() => {}))(#, #)".}
  ## (A switch's or the push's value: bit 0 down, bit 1 driven by an editor.)
proc upload*(s: JsSim, program: seq[int], config: seq[int], done: proc (status: int)) {.
  importjs: "((s, p, c, d) => s.upload({program: new Uint8Array(p), config: new Uint8Array(c)}).then((r) => d(r.ok ? 1 : r.busy ? 2 : 0), () => d(0)))(#, #, #, #)".}
  ## `status`: 1 taken, 2 someone's using its menus (send it again later), 0 failed
proc new_image*(): JsImage {.importjs: "document.createElement('canvas').getContext('2d').createImageData(240, 240)".}
  ## The pedal's screen, 240 x 240, that the simulator (or a connected pedal's mirror) draws
  ## into; every canvas showing it (`canvas.lcd`: the drawing's, the Pedal panel's) is painted from it.
proc has_element*(id: cstring): bool {.importjs: "(icapById(#) != null)".}
proc paint_screens*(img: JsImage, all: bool, filter: cstring) {.
  importjs: "((i, a, f) => { if (!i) return; for (const c of icapQAll('canvas.lcd')) { if (a || c.__icapImg !== i) { c.getContext('2d').putImageData(i, 0, 0); c.__icapImg = i; } if (c.style.filter !== f) c.style.filter = f; } })(#, #, #)".}
  ## The screen into each canvas showing it: all of them (`all`: it changed), else those not yet
  ## painted (just drawn); dimmed as a connected pedal's backlight is (`filter`).
proc clear_screens*() {.
  importjs: "icapQAll('canvas.lcd').forEach((c) => { c.getContext('2d').clearRect(0, 0, 240, 240); c.__icapImg = null; })".}
proc raf*(cb: proc (t: float)) {.importjs: "requestAnimationFrame(#)".}

# --- a real pedal (pedal.js, PEDAL-CONNECT.md): the simulator's calls, over Web MIDI -------------------

proc have_pedal_js*(): bool {.importjs: "(typeof IcapPedal !== 'undefined' && typeof IcapLink !== 'undefined')".}
proc pedal_unavailable*(): cstring {.
  importjs: "((a) => a.ok ? '' : a.reason === 'no-webmidi' ? 'Connecting needs Chrome or Edge' : a.reason === 'insecure' ? 'Connecting needs the editor over https' : a.message)(IcapPedal.available())".}
proc connect_pedal*(on_leds: proc (cols: seq[cstring]), on_state: proc (state: cstring, p: JsSim),
                   on_error: proc (words: cstring), done: proc (reason: cstring)) {.
  importjs: "((ol, os, oe, d) => IcapPedal.connect({onLeds: (c) => ol(c), onState: (s, p) => os(s, p), onError: (e) => oe(String((e && e.message) || e))}).then(() => d(''), (e) => d((e && e.reason) || 'error')))(#, #, #, #)".}
proc pedal_rig_of*(p: JsSim): cstring {.importjs: "((p) => JSON.stringify((p.info && p.info.rig) || {}))(#)".}
proc pedal_board_of*(p: JsSim): cstring {.importjs: "((p) => JSON.stringify(p.board || {}))(#)".}
proc pedal_leds*(p: JsSim): seq[cstring] {.importjs: "#.getLeds()".}
proc thru_ports_of*(p: JsSim): cstring {.importjs: "((p) => JSON.stringify(p.thruPorts ? p.thruPorts() : []))(#)".}
proc set_thru*(p: JsSim, names, ctl_names: seq[cstring]) {.importjs: "((p, n, c) => p.setThru && p.setThru(n, c))(#, #, #)".}
  ## `ctl_names`: those of them the rig's controllers (to and from the Controllers port; the rest the main one).
proc new_local_midi*(on_message: proc (bytes: seq[int], ctl: bool), on_change: proc ()): JsSim {.
  importjs: "new IcapPedal.LocalMidi({onMessage: (b, c) => #(b, !!c), onChange: () => #()})".}
  ## The devices on this computer for the simulator, with no pedal connected (pedal.js: `LocalMidi`):
  ## `check` never asks; `allow` does (a button).
proc local_check*(m: JsSim) {.importjs: "#.check()".}
proc local_allow*(m: JsSim) {.importjs: "#.allow()".}
proc local_state*(m: JsSim): cstring {.importjs: "#.state".}
proc local_reason*(m: JsSim): cstring {.importjs: "#.reason".}
proc local_send*(m: JsSim, bytes: seq[int], ctl: bool) {.importjs: "#.send(#, #)".}
  ## To the devices passed that are the rig's controllers (`ctl`), or the others.
proc set_interval*(cb: proc (), ms: int): int {.importjs: "setInterval(#, #)".}
proc has_mirror*(p: JsSim): bool {.importjs: "!!#.hasScreen".}
proc screen_filter*(p: JsSim): cstring {.importjs: "((p) => p.screenFilter ? p.screenFilter() : '')(#)".}
proc pedal_home_of*(p: JsSim): bool {.importjs: "(#.home !== false)".}
  ## A real pedal's screen is home, as its stream last said (not yet said: home).
  ## A pedal whose screen the editor shows live (its mirror: MIRROR.md).
proc attach_screen*(p: JsSim, img: JsImage, id: cstring) {.importjs: "#.attachScreen(#, #)".}
proc read_rig*(p: JsSim, done: proc (config, program: seq[int], ok: bool)) {.
  importjs: "((p, d) => (p.readRig ? p.readRig() : Promise.all([p.link.readConfig(), p.link.readRules()]).then(([config, program]) => ({config, program}))).then((r) => d(Array.from(r.config), Array.from(r.program || []), true), () => d([], [], false)))(#, #)".}
  ## What a pedal (or the simulator) holds: its config blob and its program.

proc byte_list*(s: string): seq[int] =
  ## A config blob (binary) as the bytes JS takes.
  for ch in s: result.add ord(ch)

proc blob_of*(b: seq[int]): string =
  for x in b: result.add char(x and 0xFF)
proc read_settings*(p: JsSim, done: proc (json: cstring)) {.
  importjs: "((p, d) => p.link.readSettings().then((s) => d(JSON.stringify(s)), () => d('')))(#, #)".}
proc write_setting*(p: JsSim, key: cstring, v: int) {.
  importjs: "((p, k, v) => p.link.writeSettings({[k]: v}).catch((e) => p.onError(e)))(#, #, #)".}
proc pedal_firmware*(p: JsSim): cstring {.importjs: "((p) => JSON.stringify(p.firmware || {}))(#)".}
proc carried_firmware*(): cstring {.
  importjs: "(() => { try { const f = IcapFirmware.get(); return JSON.stringify({version: f.version, build: f.build}); } catch (e) { return '{}'; } })()".}
  ## (Its description: fetched as a pedal connects.)
proc download_firmware*(failed: proc (words: cstring)) {.
  importjs: "((no) => IcapFirmware.load().then((f) => Promise.resolve(f.uf2()).then((u) => { const a = document.createElement('a'); a.href = URL.createObjectURL(new Blob([u], {type: 'application/octet-stream'})); a.download = 'icaptain-' + f.version + '-' + f.build + '.uf2'; document.body.appendChild(a); a.click(); a.remove(); setTimeout(() => URL.revokeObjectURL(a.href), 10000); })).catch((e) => no(String((e && e.message) || e))))(#)".}
  ## The carried firmware as a uf2, to flash by hand (fetched, then saved).
proc update_pedal*(p: JsSim, progress: proc (done, total: int), finished: proc (ok: bool, words: cstring)) {.
  importjs: "((p, pr, d) => p.update({onProgress: (a, b) => pr(a, b)}).then((r) => d(!!r.ok, r.error || ''), (e) => d(false, String((e && e.message) || e))))(#, #, #)".}
proc keeps_rigs*(p: JsSim): bool {.
  importjs: "((p) => !!(p.info && p.info.savedRigs) && !(window.icapPlugin && p.info.firmware && p.info.firmware.build === '00000000'))(#)".}
  ## It keeps rigs of its own (Setup > Rig > Save rig; SYSEX.md, "Saved rigs"). (The plugin's
  ## own engine keeps none of yours, apple/PLUGIN.md: its rigs are the app's files.)
proc saved_rigs_of*(p: JsSim, done: proc (json: cstring)) {.
  importjs: "((p, d) => p.link.savedRigs().then((r) => d(JSON.stringify(r)), () => d('')))(#, #)".}
proc read_saved_rig*(p: JsSim, serial: int, done: proc (config, program: seq[int], ok: bool)) {.
  importjs: "((p, s, d) => p.link.readSavedRig(s).then((r) => d(Array.from(r.config), Array.from(r.program), true), () => d([], [], false)))(#, #, #)".}
proc save_rig_on*(p: JsSim, program, config: seq[int], replace: int, done: proc (code: int)) {.
  importjs: "((p, pr, c, r, d) => p.link.saveRig({config: Uint8Array.from(c), program: Uint8Array.from(pr)}, {replace: r}).then(() => d(0), (e) => d((e && e.code) || -1)))(#, #, #, #, #)".}
  ## Kept on the pedal under its name, over its saved rigs of that name or id and `replace`
  ## (0: none) (0: done; 12: no room; else it failed).
proc delete_saved_rig*(p: JsSim, serial: int, done: proc (ok: bool)) {.
  importjs: "((p, s, d) => p.link.deleteSavedRig(s).then(() => d(true), () => d(false)))(#, #, #)".}
proc midi_allowed*(done: proc (ok: bool)) {.
  importjs: "((d) => { try { navigator.permissions.query({name: 'midi', sysex: true}).then((r) => d(r.state === 'granted'), () => d(false)); } catch (e) { d(false); } })(#)".}

# An expression pedal's calibration (the pedal's own: SYSEX.md, "Calibrating a jack").

proc link_can_calibrate*(s: JsSim): bool {.importjs: "((s) => !!(s.link && s.link.calibrate))(#)".}
proc link_calibrate*(s: JsSim, j: int, on: bool) {.
  importjs: "((s, j, on) => s.link.calibrate(j, on).catch((e) => s.onError && s.onError(e)))(#, #, #)".}
proc link_calibrating*(s: JsSim, j: int): seq[int] {.
  importjs: "((s, j) => { const c = s.link && s.link.calibrating; return c && c.index === j ? [c.reading, c.lowest, c.highest] : []; })(#, #)".}
  ## Jack j's reading, lowest and highest since Calibrate… (the ADC's counts); none yet: empty.
proc link_read_cal*(s: JsSim, done: proc (cal: seq[int])) {.
  importjs: "((s, d) => s.link.readSettings().then((x) => d([1, 2, 3, 4].flatMap((n) => [x['exp' + n + '_cal_min'] ?? -1, x['exp' + n + '_cal_max'] ?? -1])), () => d([])))(#, #)".}
proc link_write_cal*(s: JsSim, j, lo, hi: int, done: proc (ok: bool)) {.
  importjs: "((s, j, lo, hi, d) => s.link.writeSettings({['exp' + (j + 1) + '_cal_min']: lo, ['exp' + (j + 1) + '_cal_max']: hi}).then(() => d(true), () => d(false)))(#, #, #, #, #)".}
