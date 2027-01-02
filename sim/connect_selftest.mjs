// Connecting the editor to a pedal, end to end with no hardware: the editor's
// Pedal (web/editor/app/pedal.js) over its Web MIDI transport, on a fake
// MIDIAccess whose ports pipe bytes to and from a simulated pedal, and the
// editor's own sync decision and uploads (connect.nim, check.nim: compiled to
// JS here, from connect_bridge.nim). Connect, who's there, which rig is newer
// (a new pedal; after an upload, the same; after an edit in the pedal's
// menus, the pedal's; the pedal's taken back, the same; edited here, this
// editor's), the stream (a press sent as INPUT comes back as its switch, its
// light and its MIDI), editing mode, then unplugging and plugging back in
// (another pedal in its place isn't taken), and letting go; let go while it's
// looking for the pedal again, it stays let go. After each letting go, nothing
// of the editor's pedal code is left running (sim/timer-watch.mjs).
//   node connect_selftest.mjs                 both engines (the emulator, then the host engine)
//   ICAP_SIM_ENGINE=host node connect_selftest.mjs     one
// Needs nim, icaptain-sim.uf2, ../build/nemu.wasm and ../build/host.wasm (web/build.sh).
import { readFileSync, mkdirSync } from 'node:fs';
import { execFileSync } from 'node:child_process';
import { createRequire } from 'node:module';
import { join, dirname } from 'node:path';
import { fileURLToPath } from 'node:url';
import * as IcapLink from './pedal-link.mjs';
import { newCore } from './engine.mjs';
import { carriedFirmware } from './carried.mjs';
import { exitWhenIdle } from './exit-when-idle.mjs';
import { watchTimers } from './timer-watch.mjs';

const HERE = dirname(fileURLToPath(import.meta.url));
const ROOT = join(HERE, '..');
const require = createRequire(import.meta.url);
mkdirSync(join(ROOT, 'build'), { recursive: true });
const BRIDGE = join(ROOT, 'build/connect_bridge.js');
execFileSync('nim', ['js', '-d:nodejs', '-d:release', '--hints:off', '--warnings:off', `-o:${BRIDGE}`,
                     join(HERE, 'connect_bridge.nim')], { stdio: ['ignore', 'ignore', 'inherit'] });
require(BRIDGE);
const C = {
  upload: (doc) => JSON.parse(globalThis.icapConnect.upload(JSON.stringify(doc))),
  decide: (doc, fp, rig) => JSON.parse(globalThis.icapConnect.decide(JSON.stringify(doc), fp, JSON.stringify(rig))),
  recordSync: (doc, fp) => JSON.parse(globalThis.icapConnect.recordSync(JSON.stringify(doc), fp)),
  fromPedal: (blob) => JSON.parse(globalThis.icapConnect.fromPedal(JSON.stringify(Array.from(blob)))),
  taken: (p, e, fp, id) => JSON.parse(globalThis.icapConnect.taken(JSON.stringify(p), JSON.stringify(e), fp, id)),
};
const Pedal = require('../web/editor/app/pedal.js');

const timers = watchTimers();
let failed = 0;
const check = (name, ok, extra = '') => { if (!ok) { failed++; console.log('FAIL', name, extra); } else console.log('ok  ', name); };
const leftOver = (name) => { const t = timers.pending(); check(name, t.length === 0, JSON.stringify(t)); };

// ---- a fake Web MIDI: ports that pipe to a simulated pedal --------------------------
const PORT = "iCap'n";
class FakePort {
  constructor(type, name, n) { this.type = type; this.name = name; this.id = `${type}-${n}`; this.state = 'connected'; this.onmidimessage = null; }
  send(bytes) { if (this.state === 'connected') this.to(Array.from(bytes)); }
}
let portCount = 0;
function fakeAccess() { return { inputs: new Map(), outputs: new Map(), onstatechange: null }; }
// The pedal's USB: its replies and stream come out of the input port.
// A bad cable (`noise`): each frame, either way, may be lost (`drop`), have a
// bit flipped (`flip`) or lose a byte (`cut`); a seeded RNG, so it's the same
// each run. `stats` counts what it did.
function mulberry(seed) { return () => { seed = (seed + 0x6d2b79f5) | 0; let t = seed; t = Math.imul(t ^ (t >>> 15), t | 1); t ^= t + Math.imul(t ^ (t >>> 7), t | 61); return ((t ^ (t >>> 14)) >>> 0) / 4294967296; }; }
function plugIn(access, core, name = PORT) {
  const n = portCount++;
  const inp = new FakePort('input', name, n), out = new FakePort('output', name, n);
  let muted = false;          // the bytes lost, the ports still there (a radio link out of range)
  let noise = null;
  const stats = { dropped: 0, flipped: 0, cut: 0 };
  const rnd = mulberry(7);
  const noisy = (m) => {
    if (!noise) return m;
    const r = rnd();
    if (r < noise.drop) { stats.dropped++; return null; }
    if (r < noise.drop + noise.flip && m.length > 8) {
      m = Array.from(m); const k = 4 + Math.floor(rnd() * (m.length - 5)); m[k] ^= 1 << Math.floor(rnd() * 7); stats.flipped++; return m;
    }
    if (r < noise.drop + noise.flip + (noise.cut ?? 0) && m.length > 8) {
      m = Array.from(m); m.splice(4 + Math.floor(rnd() * (m.length - 5)), 1); stats.cut++; return m;
    }
    return m;
  };
  out.to = (bytes) => {
    if (muted) return;
    for (let i = 0; i < bytes.length;) {          // each frame on its own
      let j = bytes.indexOf(0xf7, i);
      j = j < 0 ? bytes.length : j + 1;
      const m = noisy(bytes.slice(i, j));
      if (m) core.sendMidi(m);
      i = j;
    }
  };
  let garble = 0;             // the next stream frames to garble
  core._reply = (m) => {
    if (inp.state !== 'connected' || muted) return;
    let x = noisy(m);
    if (x && garble > 0 && x[4] === IcapLink.CMD.EVENT) { x = Array.from(x); x[7] ^= 0x10; garble--; }
    if (x) inp.onmidimessage?.({ data: Uint8Array.from(x) });
  };
  const set = (state) => { for (const p of [inp, out]) { p.state = state; access.onstatechange?.({ port: p }); } };
  access.inputs.set(inp.id, inp);
  access.outputs.set(out.id, out);
  return { inp, unplug: () => set('disconnected'), replug: () => set('connected'), mute: (m) => { muted = m; },
           noise: (x) => { noise = x; }, garbleEvents: (n) => { garble = n; }, stats };
}
const envFor = (access) => ({ navigator: { requestMIDIAccess: async () => access }, isSecureContext: true });

// ---- running the pedals: always, between awaits --------------------------------------
// 10 ms a turn, or (`realtime`) as much as the wall clock moved: the lease
// and the keep-alive are on the wall clock, the pedal's side on its own.
const cores = new Set();
let pumping = true, realtime = false, lastWall = performance.now();
const step = (core, ms = 10) => { core.runFor({ untilNs: core.clock.nanos + ms * 1e6, maxWallMs: 2000 }); core._readMidi(); };
(function pump() {
  const now = performance.now(), ms = realtime ? Math.min(50, now - lastWall) : 10;
  lastWall = now;
  for (const c of cores) step(c, ms);
  if (pumping) setTimeout(pump, realtime ? 2 : 0);
})();
const sleep = (ms) => new Promise((res) => setTimeout(res, ms));
const tick = () => new Promise((r) => setImmediate(r));
// Wait until `cond`, at most `ms` of the first pedal's time.
async function until(cond, ms = 3000) {
  const c = [...cores][0], end = c.clock.nanos + ms * 1e6;
  while (!cond() && c.clock.nanos < end) await tick();
  return cond();
}
const wait = (ms) => until(() => false, ms);

function boot(engine, opts = {}) {
  const core = newCore({ uf2: readFileSync(join(HERE, 'icaptain-sim.uf2')), lcd: { push() {} }, ...opts }, engine);
  core.runFor({ untilNs: 3000e6, maxWallMs: 60_000 });
  cores.add(core);
  return core;
}

async function scenario(engine) {
  console.log(`-- ${engine}`);
  cores.clear();
  const core = boot(engine);
  const access = fakeAccess();
  const usb = plugIn(access, core);
  const states = [], ledCalls = [], events = [];
  const pedal = await Pedal.connect({ env: envFor(access), IcapLink, leaseS: 0, timeoutMs: 20_000,
    onLeds: (c) => ledCalls.push(c), onState: (s) => states.push(s) });
  pedal.link.subscribe((e) => events.push(e));
  const id = engine === 'host' ? 'ICAPHOST' : 'ICAPSIM1';
  const hex = [...id].map((c) => c.charCodeAt(0).toString(16).padStart(2, '0')).join('');
  check('connects: who it is, its board, its rig', pedal.connected && pedal.info.uniqueId === hex &&
        pedal.board?.switches?.length === 10 && pedal.info.rig.id === '' && states.join() === 'connected',
        JSON.stringify({ info: pedal.info, states }));
  await until(() => ledCalls.length > 0);
  check('its lights, from the stream', ledCalls.at(-1)?.length === 10, JSON.stringify(ledCalls.at(-1)));
  check('no screen', pedal.hasScreen === false && pedal.lcd.dirty === false);

  // A new pedal: this rig goes to it, no questions.
  let doc = JSON.parse(readFileSync(join(ROOT, 'dsl/examples/snapshot-groups.json'), 'utf8'));
  doc.editor = { id: 'rig-1' };
  doc.gear.ts.device = 'boss_sd1';       // (gear from the gear list says which device: the pedal keeps it, ignored)
  let up = C.upload(doc);
  check('the editor makes an upload', up.error === '' && up.program.length > 0, up.error);
  let d = C.decide(doc, up.fingerprint, pedal.info.rig);
  check('a fresh pedal: a new pedal', d.case === 'SC_FACTORY', JSON.stringify(d));
  let r = await pedal.upload({ program: Uint8Array.from(up.program), config: up.config });
  check('uploaded, frame by frame', r.ok && r.replies.length > 4, JSON.stringify(r).slice(0, 300));
  check('the pedal\'s version is the fingerprint the editor computed', pedal.info.rig.id === 'rig-1' &&
        pedal.info.rig.version === up.fingerprint && pedal.info.rig.fingerprint === up.fingerprint &&
        !pedal.info.rig.edited, JSON.stringify(pedal.info.rig) + ' ' + up.fingerprint);
  doc = C.recordSync(doc, up.fingerprint);
  d = C.decide(doc, up.fingerprint, pedal.info.rig);
  check('then: the same', d.case === 'SC_SAME', JSON.stringify(d));

  // A press sent as INPUT: the switch, its light, its MIDI.
  await wait(300);
  pedal.takeMidi();
  events.length = 0;
  const ledsBefore = pedal.getLeds()[3];
  pedal.switchDown(3); await wait(80); pedal.switchUp(3);
  await until(() => events.some((e) => e.type === 'led' && e.index === 3) && events.some((e) => e.type === 'midi'), 2000);
  const sent = pedal.takeMidi();
  check('a press from the editor: the switch comes back', events.some((e) => e.type === 'switch' && e.index === 3 && e.down && e.driven));
  check('...its light', pedal.getLeds()[3] !== ledsBefore && ledCalls.at(-1)[3] === pedal.getLeds()[3],
        `${ledsBefore} -> ${pedal.getLeds()[3]}`);
  check('...and the MIDI it sent (takeMidi)', sent.length >= 3 && sent.some((b, k) => k % 3 === 1 && b === 72), JSON.stringify(sent));
  // In a dark room (brightness 0) the LEDs are off, but the stream has the rig's colors.
  await pedal.link.writeSettings({ brightness: 0 });
  events.length = 0;
  pedal.switchDown(3); await wait(80); pedal.switchUp(3);
  await until(() => events.some((e) => e.type === 'led' && e.index === 3), 2000);
  const dark = events.filter((e) => e.type === 'led' && e.index === 3).map((e) => e.color);
  check('brightness 0: the stream still has the colors', dark.length > 0 && dark.every((c) => c !== '#000000'), JSON.stringify(dark));
  await pedal.link.writeSettings({ brightness: 100 });
  check('the switch on the pedal itself too', (core.switchDown(1), await wait(80), core.switchUp(1), await until(() => events.some((e) => e.type === 'switch' && e.index === 1 && !e.driven))));

  // Editing: inputs reported, not played.
  await pedal.link.setMode('editing');
  await wait(100);
  events.length = 0;
  pedal.takeMidi();
  pedal.switchDown(3); await wait(80); pedal.switchUp(3); await wait(300);
  check('editing: a press is reported, not played', events.filter((e) => e.type === 'switch').length === 2 &&
        !events.some((e) => e.type === 'midi' || e.type === 'led') && pedal.takeMidi().length === 0, JSON.stringify(events));
  await pedal.link.setMode('playing');

  // PAGE (protocol 8; the editor's page tabs, which editor_connect_selftest
  // runs on a rig with pages): this rig has one page, so nowhere to go.
  check('PAGE: a rig with one page refuses it (NAK 8)', await pedal.link.setPage(1).then(() => false, (e) => e.code === 8));
  check('...on protocol 19', pedal.info.protocol === 19, String(pedal.info.protocol));

  // DO (protocol 9; the editor's Play: a click on a group or on gear): as a
  // step would, its MIDI and its lights (switch 2 is lit in the chorus).
  const midiOf = (b) => { const m = []; for (let k = 0; k + 2 < b.length; k += 3) m.push(b.slice(k, k + 3).join(' ')); return m; };
  await pedal.link.applyGroup('verse');                      // (switch 2 off)
  await wait(300);
  pedal.takeMidi();
  const led2 = pedal.getLeds()[1];
  await pedal.link.applyGroup('chorus');
  await until(() => pedal.getLeds()[1] !== led2, 2000);
  let did = midiOf(pedal.takeMidi());
  check('DO: a group applied, as its step does (the TS on, the delay off; switch 2 lit)',
        did.includes('176 70 127') && did.includes('176 71 0') && pedal.getLeds()[1] !== led2, JSON.stringify(did));
  await pedal.link.toggleGear('ts.on');
  await wait(300);
  did = midiOf(pedal.takeMidi());
  check('DO: gear flipped (the TS off), and the rig out of the chorus', did.includes('176 70 0') && pedal.getLeds()[1] === led2,
        JSON.stringify(did) + ' ' + pedal.getLeds()[1]);
  check('DO: what the pedal hasn\'t got: NAK 8', await pedal.link.applyGroup('solo').then(() => false, (e) => e.code === 8) &&
        await pedal.link.toggleGear('amp.option').then(() => false, (e) => e.code === 8));

  // The editor's hold button (protocol 10): what holding the push does, at
  // once (no hold's second); the stream says whether the screen is home.
  check('the stream says its screen is home', pedal.home === true);
  events.length = 0;
  let held = Date.now();
  pedal.encoderHold();
  const toSetup = await until(() => pedal.home === false, 3000), msSetup = Date.now() - held;
  check(`the hold, at once: setup, not home (${msSetup} ms)`, toSetup && msSetup < 800 &&
        events.some((e) => e.type === 'screen' && !e.home && e.value === 1), JSON.stringify(events.filter((e) => e.type !== 'led')));
  held = Date.now();
  pedal.encoderHold();
  const backHome = await until(() => pedal.home === true, 3000), msHome = Date.now() - held;
  check(`...and again: back home (${msHome} ms)`, backHome && msHome < 800 && events.some((e) => e.type === 'screen' && e.home));

  // An edit in the pedal's menus (driven from here: hold the encoder for
  // setup, then Rig, its controls, and change a setting): the pedal's is newer.
  events.length = 0;
  const pushes = async (n) => { for (let k = 0; k < n; k++) { pedal.encoderDown(); await wait(100); pedal.encoderUp(); await wait(300); } };
  pedal.encoderDown(); await wait(1700); pedal.encoderUp(); await wait(400);
  await pushes(3);                                      // Rig, Controls, the push's settings
  pedal.encoderTurn(1, 1); await wait(300);
  await pushes(1);
  pedal.encoderTurn(1, 1); await wait(300);
  await pushes(1);
  const edited = await until(() => events.some((e) => e.type === 'config' && e.rig), 3000);
  check('an edit on the pedal comes back as a config event', edited, JSON.stringify(events.filter((e) => e.type !== 'led')));
  const info = await pedal.link.readInfo();
  check('...and INFO says edited', info.rig.edited && info.rig.version === up.fingerprint && info.rig.fingerprint !== up.fingerprint,
        JSON.stringify(info.rig));
  d = C.decide(doc, up.fingerprint, info.rig);
  check('the pedal\'s is newer', d.case === 'SC_PEDAL_NEWER' && d.choices.map((c) => c.label).join() === 'Keep the newer,Keep the older,Keep both',
        JSON.stringify(d));
  // Home again, as the editor puts it (SHOW, then released).
  await pedal.link.showScreen({ screen: 'home' });
  await pedal.link.releaseScreen();

  // Keep the newer: the pedal's rig read back, taken, and sent straight back.
  const rig = await pedal.readRig();
  const back = C.fromPedal(rig.config);
  check('the pedal\'s rig read back as a document', back.error === '' && back.doc.editor?.id === 'rig-1' &&
        back.doc.name === doc.name, back.error);
  check('...its gear\'s device with it', back.doc.gear?.ts?.device === 'boss_sd1', JSON.stringify(back.doc.gear?.ts));
  const taken = C.taken(back.doc, doc, info.rig.fingerprint, 'unused');
  check('taken: the same id, the history and this sync', taken.editor.id === 'rig-1' &&
        taken.editor.synced.join() === [up.fingerprint, info.rig.fingerprint].join(), JSON.stringify(taken.editor));
  const up2 = C.upload(taken);
  r = await pedal.upload({ program: Uint8Array.from(up2.program), config: up2.config });
  doc = C.recordSync(taken, up2.fingerprint);
  check('sent back: the same', r.ok && C.decide(doc, up2.fingerprint, pedal.info.rig).case === 'SC_SAME',
        JSON.stringify(pedal.info.rig) + ' ' + up2.fingerprint);
  // Changed here (renamed): this editor's is newer.
  const doc3 = { ...doc, name: 'Renamed here' };
  const up3 = C.upload(doc3);
  d = C.decide(doc3, up3.fingerprint, pedal.info.rig);
  check('changed here: this editor\'s is newer', d.case === 'SC_EDITOR_NEWER', JSON.stringify(d));
  check('another rig on the pedal: different rigs',
        C.decide({ ...doc3, editor: { id: 'rig-2' } }, up3.fingerprint, pedal.info.rig).case === 'SC_DIFFERENT');

  // Unplugged and plugged back in: it reconnects by itself, mode and all.
  await pedal.link.setMode('editing');
  states.length = 0;
  usb.unplug();
  check('unplugged: lost', pedal.state === 'lost' && states.join() === 'lost', states.join());
  pedal.switchDown(3);                        // (nothing to send it to: dropped quietly)
  await wait(500);
  // Another pedal in its place isn't taken.
  if (engine === 'host') {
    const other = boot('host', { uniqueId: [...'OTHERPED'].map((c) => c.charCodeAt(0)) });
    const usb2 = plugIn(access, other);
    usb2.replug();
    await until(() => false, 1500);
    await new Promise((res) => setTimeout(res, 600));
    check('another pedal plugged in: not taken', pedal.state === 'lost' && states.join() === 'lost', states.join());
    usb2.unplug();
    cores.delete(other);
  }
  usb.replug();
  const t0 = Date.now();
  while (pedal.state !== 'connected' && Date.now() - t0 < 10_000) await new Promise((res) => setTimeout(res, 20));
  check('plugged back in: connected again, the same pedal', pedal.state === 'connected' && states.join() === 'lost,connected' &&
        pedal.uniqueId === hex, states.join());
  check('...still editing', (await pedal.link.readInfo()).mode === 'editing');
  await pedal.link.setMode('playing');
  events.length = 0;
  pedal.takeMidi();
  pedal.switchDown(3); await wait(80); pedal.switchUp(3);
  await until(() => pedal.takeMidi().length > 0 || events.some((e) => e.type === 'midi'), 2000);
  check('...and the stream again', events.some((e) => e.type === 'switch' && e.index === 3) && events.some((e) => e.type === 'midi'),
        JSON.stringify(events));

  // Letting go: playing, unlocked, no stream; it stays gone.
  await pedal.link.showScreen({ screen: 'home' });
  await pedal.close();
  check('let go', pedal.state === 'closed' && states.at(-1) === 'closed');
  events.length = 0;
  core.switchDown(3); await wait(80); core.switchUp(3); await wait(300);
  check('...quiet after', events.length === 0);
  const probe = await Pedal.connect({ env: envFor(access), IcapLink, leaseS: 0, timeoutMs: 20_000 });
  check('...and left playing, unlocked, unsubscribed', probe.info.mode === 'playing' && !probe.info.locked && !probe.info.subscribed,
        JSON.stringify(probe.info));
  await probe.close();
  leftOver('...nothing left running');
}

// The firmware it runs: the editor carries one (the uf2 it boots the
// simulator with); a pedal running that connects, any other is held in state
// 'firmware': nothing synced, subscribed or driven, both builds said.
async function firmware() {
  console.log('-- firmware');
  cores.clear();
  const carried = carriedFirmware().firmware;
  check('the carried firmware says its build and version', /^[0-9a-f]{8}$/.test(carried.build ?? '') && carried.version !== '',
        JSON.stringify({ build: carried.build, version: carried.version }));
  const core = boot('nemu');
  const access = fakeAccess();
  plugIn(access, core);
  const same = await Pedal.connect({ env: envFor(access), IcapLink, leaseS: 0, timeoutMs: 20_000, firmware: carried });
  check('the same firmware: connected', same.state === 'connected' && same.firmware.ok &&
        same.info.firmware.build === carried.build, JSON.stringify(same.firmware));
  await same.close();
  // An editor carrying another build (as after the firmware changed).
  const other = { ...carried, build: (parseInt(carried.build, 16) ^ 1).toString(16).padStart(8, '0') };
  const states = [];
  const held = await Pedal.connect({ env: envFor(access), IcapLink, leaseS: 0, timeoutMs: 20_000, firmware: other,
                                     onState: (s) => states.push(s) });
  check('another firmware: held, not connected', held.state === 'firmware' && !held.connected && states.join() === 'firmware' &&
        !held.firmware.ok && held.firmware.pedal.build === carried.build && held.firmware.editor.build === other.build,
        JSON.stringify({ state: held.state, states, fw: held.firmware }));
  let refused = false;
  try { await held.link.readInfo(); } catch { refused = true; }
  check('...and nothing sent through it', refused);
  const info = await held._raw.readInfo();
  check('...nothing subscribed, nothing taken over', !info.subscribed && info.mode === 'playing', JSON.stringify(info));
  await held.close();
  // The host engine isn't a firmware image (build 0): nothing to compare.
  const host = boot('host');
  const access2 = fakeAccess();
  plugIn(access2, host);
  const h = await Pedal.connect({ env: envFor(access2), IcapLink, leaseS: 0, timeoutMs: 20_000, firmware: other });
  check('the host engine: connects whatever the editor carries', h.state === 'connected' && h.info.firmware.build === '00000000');
  await h.close();
  leftOver('...let go: nothing left running');
}

// The lease, in real time: the keep-alive holds it, and a pedal gone quiet
// with its ports still there (a radio link) is noticed and found again.
async function lease(engine) {
  console.log(`-- the lease (${engine})`);
  cores.clear();
  const core = boot(engine);
  realtime = true;
  const access = fakeAccess();
  const usb = plugIn(access, core);
  const states = [];
  const pedal = await Pedal.connect({ env: envFor(access), IcapLink, leaseS: 2, timeoutMs: 400,
                                      onState: (s) => states.push(s) });
  await sleep(4500);
  check('the keep-alive holds the lease', pedal.connected && pedal.info.subscribed && states.join() === 'connected',
        JSON.stringify({ states, sub: pedal.info.subscribed }));
  usb.mute(true);
  const t0 = Date.now();
  while (pedal.state !== 'lost' && Date.now() - t0 < 5000) await sleep(20);
  check('gone quiet: lost', pedal.state === 'lost', states.join());
  await sleep(2500);
  const saved = core._reply;               // (asked straight, around the muted ports)
  const l = new IcapLink.PedalLink((b) => core.sendMidi(b), { timeoutMs: 0 });
  core._reply = (m) => l.receive(m);
  check('...and the pedal let go of the editor', !(await l.readInfo()).subscribed);
  core._reply = saved;
  usb.mute(false);
  const t1 = Date.now();
  while (pedal.state !== 'connected' && Date.now() - t1 < 8000) await sleep(20);
  check('heard again: connected', pedal.state === 'connected' && states.join() === 'connected,lost,connected', states.join());
  await pedal.close();
  leftOver('...let go: nothing left running (the keep-alive stopped)');
  realtime = false;
}

// A controller plugged into the computer, not the pedal (pedal.js: thruPorts, setThru): passed to and
// from the pedal while connected, the pedal's own SysEx with the editor never; nothing once let go.
// A pedal with one port (no Controllers port: older firmware, another board): all of it, there.
async function thru(engine) {
  console.log(`-- a controller on the computer, passed through (one port, ${engine})`);
  cores.clear();
  const core = boot(engine);
  const access = fakeAccess();
  const usb = plugIn(access, core);
  // The rest of what the pedal sends on USB (the fake cable passes only its own SysEx), message by message.
  const read = core._readMidi.bind(core);
  core._readMidi = () => {
    read();
    const b = core._midiOut;
    core._midiOut = [];
    for (let i = 0; i < b.length;) {
      const st = b[i];
      const len = st === 0xF0 ? b.indexOf(0xF7, i) + 1 - i : st >= 0xF8 ? 1 : (st & 0xE0) === 0xC0 ? 2 : 3;
      if (len <= 0) break;
      usb.inp.onmidimessage?.({ data: Uint8Array.from(b.slice(i, i + len)) });
      i += len;
    }
  };
  const n = portCount++;
  const labIn = new FakePort('input', 'Minilab3 MIDI', n), labOut = new FakePort('output', 'Minilab3 MIDI', n);
  const din = new FakePort('output', 'Minilab3 DIN THRU', n + 1);
  const toLab = [], toDin = [];
  labOut.to = (b) => toLab.push(b);
  din.to = (b) => toDin.push(b);
  access.inputs.set(labIn.id, labIn); access.outputs.set(labOut.id, labOut); access.outputs.set(din.id, din);
  const events = [];
  const pedal = await Pedal.connect({ env: envFor(access), IcapLink, leaseS: 0, timeoutMs: 20_000 });
  pedal.link.subscribe((e) => events.push(e));
  const doc = JSON.parse(readFileSync(join(ROOT, 'dsl/examples/snapshot-groups.json'), 'utf8'));
  doc.editor = { id: 'rig-thru' };
  const up = C.upload(doc);
  check('thru: a rig uploaded', (await pedal.upload({ program: Uint8Array.from(up.program), config: up.config })).ok);
  const ports = pedal.thruPorts();
  check('...the other ports listed, none passed yet', ports.length === 2 && ports.every((p) => !p.on) &&
        ports.some((p) => p.name === 'Minilab3 MIDI' && p.input && p.output), JSON.stringify(ports));
  await wait(300);
  pedal.switchDown(3); await wait(80); pedal.switchUp(3); await wait(300);
  check('...not passed: the controller hears nothing', toLab.length === 0, JSON.stringify(toLab));
  pedal.setThru(['Minilab3 MIDI']);
  pedal.setThru(['Minilab3 MIDI']);          // (again: nothing opened twice)
  check('...passed', pedal.thruPorts().find((p) => p.name === 'Minilab3 MIDI').on);
  await pedal.link.readInfo();                // (the editor's own SysEx: stays between it and the pedal)
  pedal.switchDown(3); await wait(80); pedal.switchUp(3);
  await until(() => toLab.some((m) => m[0] >> 4 === 0xB && m[1] === 72), 2000);
  check('...what the pedal sends reaches the controller', toLab.some((m) => m[0] >> 4 === 0xB && m[1] === 72), JSON.stringify(toLab) + ' ' + JSON.stringify(events.filter((e) => e.type === 'midi')));
  check('...but never the pedal\'s own SysEx with the editor', !toLab.some((m) => m[0] === 0xF0 && m[1] === 0x7D),
        JSON.stringify(toLab.filter((m) => m[0] === 0xF0).slice(0, 3)));
  check('...nor the ports not passed (its DIN THRU)', toDin.length === 0);
  events.length = 0;
  labIn.onmidimessage?.({ data: Uint8Array.from([0xB0, 86, 70]) });
  await until(() => events.some((e) => e.type === 'midi' && e.dir === 'in'), 2000);
  check('...and what the controller sends reaches the pedal', events.some((e) => e.type === 'midi' && e.dir === 'in' &&
        e.bytes[1] === 86 && e.bytes[2] === 70), JSON.stringify(events.filter((e) => e.type === 'midi')));
  pedal.setThru([]);
  check('...not passed again: its input let go', labIn.onmidimessage === null);
  toLab.length = 0;
  pedal.switchDown(3); await wait(80); pedal.switchUp(3); await wait(300);
  check('...and it hears nothing more', toLab.length === 0);
  pedal.setThru(['Minilab3 MIDI']);
  await pedal.close();
  check('let go of the pedal: the controller too', labIn.onmidimessage === null && pedal.thruPorts().every((p) => !p.on));
  leftOver('...nothing left running');
}

// With no pedal connected, the same devices passed to and from the editor's simulator (pedal.js:
// LocalMidi): MIDI access taken at once only where it's already allowed, else asked for when the
// button says (without SysEx); what the simulator sends reaches the ticked device (not one unticked,
// nor SysEx without SysEx access), what it sends reaches the simulator, and an echo goes no further.
async function localThru(engine) {
  console.log(`-- a device on the computer, passed to and from the simulator (${engine})`);
  cores.clear();
  const core = boot(engine);
  const n = portCount++;
  const access = fakeAccess();
  const labIn = new FakePort('input', 'Minilab3 MIDI', n), labOut = new FakePort('output', 'Minilab3 MIDI', n);
  const synthIn = new FakePort('input', 'Some Synth', n + 1), synthOut = new FakePort('output', 'Some Synth', n + 1);
  const pedalOut = new FakePort('output', PORT, n + 2);
  const toLab = [], toSynth = [], toPedal = [];
  labOut.to = (b) => toLab.push(b);
  synthOut.to = (b) => toSynth.push(b);
  pedalOut.to = (b) => toPedal.push(b);
  for (const p of [labIn, synthIn]) access.inputs.set(p.id, p);
  for (const p of [labOut, synthOut, pedalOut]) access.outputs.set(p.id, p);
  const asked = [];
  const envWith = (perm, extra = {}) => ({
    isSecureContext: true,
    navigator: {
      requestMIDIAccess: Object.assign(async (o) => { asked.push(o); return access; }, extra),
      permissions: perm && { query: async (d) => ({ state: perm(d), onchange: null }) },
    },
  });

  let m = new Pedal.LocalMidi({ env: envWith(() => 'prompt') });
  check('not yet allowed: it asks nothing as it loads', (await m.check()) === 'ask' && asked.length === 0);
  check('...no permissions to ask about: the same', (await new Pedal.LocalMidi({ env: envWith(null) }).check()) === 'ask' &&
        asked.length === 0);
  check('...refused before: said so, still unasked', (await new Pedal.LocalMidi({ env: envWith(() => 'denied') }).check()) === 'denied' &&
        asked.length === 0);
  check('...no Web MIDI here: none', (await new Pedal.LocalMidi({ env: { navigator: {}, isSecureContext: true } }).check()) === 'none');
  check('allowed already: taken at once, without SysEx', (await new Pedal.LocalMidi({ env: envWith((d) => (d.sysex ? 'prompt' : 'granted')) }).check()) === 'ready' &&
        asked.length === 1 && asked[0].sysex === false, JSON.stringify(asked));
  check('...with SysEx where that is', (await new Pedal.LocalMidi({ env: envWith(() => 'granted') }).check()) === 'ready' &&
        asked.length === 2 && asked[1].sysex === true, JSON.stringify(asked));
  check('the app\'s MIDI (it asks nothing): taken at once', (await new Pedal.LocalMidi({ env: envWith(null, { icapNoPrompt: true }) }).check()) === 'ready' &&
        asked.length === 3);
  asked.length = 0;
  const into = [];
  m = new Pedal.LocalMidi({ env: envWith(() => 'prompt'), onMessage: (b) => { into.push(b); core.sendMidi(b); } });
  await m.check();
  check('the button: asked, without SysEx', (await m.allow()) === 'ready' && asked.length === 1 && asked[0].sysex === false);
  const ports = m.thruPorts();
  check('...the devices listed (not a pedal), none passed yet', ports.length === 2 && ports.every((p) => !p.on && p.input && p.output) &&
        !ports.some((p) => p.name === PORT), JSON.stringify(ports));

  // The simulator, as the editor runs it: what it sends goes on to the devices passed.
  const events = [];
  core.link.subscribe((e) => events.push(e));
  const doc = JSON.parse(readFileSync(join(ROOT, 'dsl/examples/snapshot-groups.json'), 'utf8'));
  doc.editor = { id: 'rig-local' };
  const up = C.upload(doc);
  check('a rig on the simulator', (await core.link.upload({ program: Uint8Array.from(up.program), config: up.config })).ok);
  const pump = setInterval(() => { const b = core.takeMidi(); if (b.length) m.send(b); }, 5);
  const press = async (i) => { core.switchDown(i); await wait(80); core.switchUp(i); await wait(300); };
  await wait(300);
  await press(3);
  check('...not passed: the device hears nothing', toLab.length === 0 && toSynth.length === 0);
  m.setThru(['Minilab3 MIDI']);
  m.setThru(['Minilab3 MIDI']);              // (again: nothing opened twice)
  check('...ticked: passed', m.thruPorts().find((p) => p.name === 'Minilab3 MIDI').on);
  await core.link.readInfo();                // (the editor's own SysEx with the simulator: never passed)
  await press(3);
  await until(() => toLab.some((x) => x[0] >> 4 === 0xB && x[1] === 72), 2000);
  check('...what the simulator sends reaches it', toLab.some((x) => x[0] >> 4 === 0xB && x[1] === 72), JSON.stringify(toLab));
  check('...a message at a time, each whole', toLab.every((x) => x[0] >= 0x80 && (x[0] === 0xF0 ? x.at(-1) === 0xF7 : x.length <= 3)));
  check('...never the editor\'s own SysEx, nor the pedal\'s port or one unticked', !toLab.some((x) => x[0] === 0xF0 && x[1] === 0x7D) &&
        toPedal.length === 0 && toSynth.length === 0);
  m.send([0xF0, 0x00, 0x20, 0x6B, 0x7F, 0x42, 0x02, 0xF7]);
  check('...no SysEx without SysEx access', !toLab.some((x) => x[0] === 0xF0));
  access.sysexEnabled = true;
  m.send([0xF0, 0x00, 0x20, 0x6B, 0x7F, 0x42, 0x02, 0xF7, 0xF0, 0x7D, 0x01, 0xF7]);
  check('...with it, SysEx too (never the pedal\'s own)', toLab.filter((x) => x[0] === 0xF0).length === 1 &&
        toLab.some((x) => x[0] === 0xF0 && x[1] === 0x00));
  access.sysexEnabled = false;
  events.length = 0;
  labIn.onmidimessage?.({ data: Uint8Array.from([0xB0, 86, 70]) });
  await until(() => events.some((e) => e.type === 'midi' && e.dir === 'in'), 2000);
  check('...and what it sends reaches the simulator', events.some((e) => e.type === 'midi' && e.dir === 'in' &&
        e.bytes[1] === 86 && e.bytes[2] === 70), JSON.stringify(events.filter((e) => e.type === 'midi')));
  // A device that sends back everything it's sent (a loopback): heard once, never round again.
  into.length = 0;
  labOut.to = (b) => { toLab.push(b); labIn.onmidimessage?.({ data: Uint8Array.from(b) }); };
  toLab.length = 0;
  await press(3);
  await wait(300);
  check('an echo isn\'t heard back', toLab.length > 0 && into.length === 0, JSON.stringify({ toLab, into }));
  labOut.to = (b) => toLab.push(b);
  m.setThru([]);
  check('...unticked: its input let go', labIn.onmidimessage === null && m.thruPorts().every((p) => !p.on));
  toLab.length = 0;
  await press(3);
  check('...and it hears nothing more', toLab.length === 0);
  clearInterval(pump);
}

// A pedal with its Controllers port (CONTROLLERS.md, "Where it goes": "iCap'n Controllers", cable 1):
// connected to once (its main port), and a controller on the computer passed to and from that port
// only: the rig's controllers' traffic reaches it, the rest of what the pedal sends doesn't; what it
// sends goes in there, and plays the rig's pads.
// On the host engine its Controllers port is named as a browser may name it, by its own name alone
// ("Controllers", its maker "iCap'n"), where macOS shows "iCap'n Controllers".
async function thruControllers(engine) {
  const bare = engine === 'host';
  console.log(`-- a controller on the computer, passed through the Controllers port (${engine}${bare ? ', named "Controllers"' : ''})`);
  cores.clear();
  const core = boot(engine);
  const access = fakeAccess();
  const usb = plugIn(access, core);
  const n = portCount++;
  const ctlName = bare ? 'Controllers' : "iCap'n Controllers";
  const ctlIn = new FakePort('input', ctlName, n), ctlOut = new FakePort('output', ctlName, n);
  if (bare) ctlIn.manufacturer = ctlOut.manufacturer = "iCap'n";
  ctlOut.to = (b) => core.sendMidi(b, 1);
  access.inputs.set(ctlIn.id, ctlIn); access.outputs.set(ctlOut.id, ctlOut);
  const each = (b, fn) => {
    for (let i = 0; i < b.length;) {
      const st = b[i];
      const len = st === 0xF0 ? b.indexOf(0xF7, i) + 1 - i : st >= 0xF8 ? 1 : (st & 0xE0) === 0xC0 ? 2 : 3;
      if (len <= 0) break;
      fn(b.slice(i, i + len));
      i += len;
    }
  };
  const read = core._readMidi.bind(core);
  core._readMidi = () => {
    read();
    const b = core._midiOut;
    core._midiOut = [];
    each(b, (m) => usb.inp.onmidimessage?.({ data: Uint8Array.from(m) }));
    each(core.takeMidi(1), (m) => ctlIn.onmidimessage?.({ data: Uint8Array.from(m) }));
  };
  const labIn = new FakePort('input', 'MPK mini IV', n + 1), labOut = new FakePort('output', 'MPK mini IV', n + 1);
  const toLab = [];
  labOut.to = (b) => toLab.push(b);
  access.inputs.set(labIn.id, labIn); access.outputs.set(labOut.id, labOut);
  const events = [];
  const pedal = await Pedal.connect({ env: envFor(access), IcapLink, leaseS: 0, timeoutMs: 20_000 });
  pedal.link.subscribe((e) => events.push(e));
  check('two ports: one pedal, found by its main port', Pedal.webMidiTransport(access).candidates().length === 1 &&
        pedal.connected && !Pedal.isControllersPort(pedal._conn.key), pedal._conn?.key);
  check('...its Controllers port no device to pass', !pedal.thruPorts().some((p) => Pedal.isControllersPort(p.name)),
        JSON.stringify(pedal.thruPorts()));
  const doc = JSON.parse(readFileSync(join(ROOT, 'dsl/examples/snapshot-groups.json'), 'utf8'));
  doc.editor = { id: 'rig-thru-ctl' };
  doc.gear.mpk = { name: 'MPK mini IV', channel: 10, pads: [{ id: 'a1', name: 'A1', note: 36 }] };
  doc.controls.push({ kind: 'pad', gear: 'mpk', part: 'a1', light: { while: 'down', color: 8, off: 'off' } });
  const up = C.upload(doc);
  check('...a rig with a pad uploaded', (await pedal.upload({ program: Uint8Array.from(up.program), config: up.config })).ok);
  pedal.setThru(['MPK mini IV']);
  toLab.length = 0;
  await wait(300);
  pedal.switchDown(3); await wait(80); pedal.switchUp(3);
  await until(() => toLab.some((m) => m[0] === 0x90 && m[1] === 36), 6000);
  check('...the pad\'s light reaches the controller (its Controllers port)', toLab.some((m) => m[0] === 0x90 && m[1] === 36),
        JSON.stringify(toLab.slice(0, 8)));
  check('...but not what the rig sends its gear (the main port)', !toLab.some((m) => m[0] >> 4 === 0xB),
        JSON.stringify(toLab.filter((m) => m[0] >> 4 === 0xB).slice(0, 3)));
  events.length = 0;
  labIn.onmidimessage?.({ data: Uint8Array.from([0x99, 36, 100]) });
  await until(() => toLab.some((m) => m[0] === 0x96 && m[1] === 36), 2000);
  check('...its pad pressed, in on the Controllers port: lit', toLab.some((m) => m[0] === 0x96 && m[1] === 36),
        JSON.stringify(toLab.slice(-4)));
  labIn.onmidimessage?.({ data: Uint8Array.from([0x89, 36, 0]) });
  await pedal.close();
  check('let go of the pedal: its Controllers port too', ctlIn.onmidimessage === null && labIn.onmidimessage === null);
  leftOver('...nothing left running');
}

// Let go while it's looking for the pedal again (plugged back in, not
// answering yet): it stays let go, even when the pedal answers after.
async function letGoWhileLooking(engine) {
  console.log(`-- let go while it looks for the pedal again (${engine})`);
  cores.clear();
  const core = boot(engine);
  realtime = true;
  const access = fakeAccess();
  const usb = plugIn(access, core);
  const states = [];
  const pedal = await Pedal.connect({ env: envFor(access), IcapLink, leaseS: 2, timeoutMs: 400,
                                      onState: (s) => states.push(s) });
  usb.unplug();
  usb.mute(true);
  usb.replug();                             // (looked for again 300 ms after)
  await sleep(500);
  await pedal.close();
  leftOver('let go while it looks: nothing left running');
  usb.mute(false);
  await sleep(2500);                        // (longer than its question would have waited)
  check('...it stays let go', pedal.state === 'closed' && states.join() === 'connected,lost,closed', states.join());
  leftOver('...still nothing running');
  realtime = false;
}

// A bad cable: frames lost, garbled and cut both ways. Everything still gets
// there, once (a resent command is answered, not redone), and the stream
// catches up; a dead one says so.
async function badCable(engine) {
  console.log(`-- a bad cable (${engine})`);
  cores.clear();
  const core = boot(engine);
  realtime = true;
  const access = fakeAccess();
  const usb = plugIn(access, core);
  const errs = [], events = [];
  const pedal = await Pedal.connect({ env: envFor(access), IcapLink, leaseS: 0, timeoutMs: 300, tries: 10,
                                      onError: (e) => errs.push(e.message) });
  pedal.link.subscribe((e) => events.push(e));
  const doc = JSON.parse(readFileSync(join(ROOT, 'dsl/examples/snapshot-groups.json'), 'utf8'));
  doc.editor = { id: 'rig-noise' };
  const up = C.upload(doc);
  // One press with a good cable: what a press sends.
  await sleep(300);
  core.takeMidi();
  pedal.switchDown(3); await sleep(150); pedal.switchUp(3); await sleep(400);
  const once = core.takeMidi().length;
  usb.noise({ drop: 0.08, flip: 0.08, cut: 0.04 });
  const r = await pedal.upload({ program: Uint8Array.from(up.program), config: up.config });
  const info = await pedal.link.readInfo();
  check('an upload over a bad cable gets there whole', r.ok && info.rig.fingerprint === up.fingerprint && info.rig.id === 'rig-noise',
        JSON.stringify({ ok: r.ok, error: r.error, rig: info.rig, want: up.fingerprint, stats: usb.stats }));
  await pedal.link.writeSettings({ brightness: 37 });
  check('...a setting', (await pedal.link.readSettings()).brightness === 37);
  core.takeMidi();
  for (let k = 0; k < 6; k++) { pedal.switchDown(3); await sleep(150); pedal.switchUp(3); await sleep(150); }
  await sleep(1500);
  const sent = core.takeMidi().length;
  check('...presses, each once (a resent one is answered, not pressed again)', once > 0 && sent === 6 * once,
        JSON.stringify({ once, sent, stats: usb.stats, errs }));
  const rig = await pedal.readRig();
  check('...and reading the rig back', C.fromPedal(rig.config).error === '' && rig.config.length > 100);
  check('the cable really was bad', usb.stats.dropped > 3 && usb.stats.flipped > 3 && usb.stats.cut > 0, JSON.stringify(usb.stats));
  usb.noise(null);
  await pedal.link.writeSettings({ brightness: 100 });   // (so the pedal's lights are what it streams)
  await sleep(500);
  events.length = 0;
  usb.garbleEvents(2);                         // the press's lights, garbled on the way
  pedal.switchDown(3); await sleep(150); pedal.switchUp(3);
  await sleep(800);
  const same = () => JSON.stringify(pedal.getLeds()) === JSON.stringify(core.getLeds());
  check('a garbled stream frame is seen as a gap, and the stream caught up', events.some((e) => e.type === 'gap') && same(),
        JSON.stringify({ types: [...new Set(events.map((e) => e.type))], mine: pedal.getLeds(), its: core.getLeds() }));
  events.length = 0;
  pedal.switchDown(3); await sleep(150); pedal.switchUp(3);
  await sleep(600);
  check('...and carries on after', events.some((e) => e.type === 'led') && events.some((e) => e.type === 'switch') && same());
  check('no errors meanwhile', errs.length === 0, errs.join(' | '));
  // A dead one: said so, not silently wrong.
  usb.noise({ drop: 1, flip: 0 });
  pedal.switchDown(3);
  const t0 = Date.now();
  while (!errs.length && Date.now() - t0 < 8000) await sleep(20);
  check('a dead cable: "check the cable"', errs.some((m) => /Check the cable/.test(m)), errs.join(' | '));
  usb.noise(null);
  await pedal.close();
  leftOver('...let go: nothing left running');
  realtime = false;
}

async function errors() {
  console.log('-- errors');
  const why = (env) => Pedal.available(env).reason;
  check('no Web MIDI (Safari)', why({ navigator: {} }) === 'no-webmidi' && /Chrome or Edge/.test(Pedal.MESSAGES['no-webmidi']));
  check('not a secure page', why({ navigator: { requestMIDIAccess() {} }, isSecureContext: false }) === 'insecure');
  const reason = async (opts) => { try { await Pedal.connect({ IcapLink, ...opts }); return 'connected'; } catch (e) { return e.reason ?? e.message; } };
  check('SysEx refused', await reason({ env: { navigator: { requestMIDIAccess: async () => { throw Object.assign(new Error('no'), { name: 'NotAllowedError' }); } } } }) === 'no-sysex');
  check('no pedal plugged in', await reason({ env: envFor(fakeAccess()) }) === 'not-found');
  const silent = fakeAccess();
  const p = new FakePort('output', PORT, 99);
  p.to = () => {};
  silent.outputs.set(p.id, p);
  silent.inputs.set('i', new FakePort('input', PORT, 99));
  check('a pedal that doesn\'t answer', await reason({ env: envFor(silent), timeoutMs: 100 }) === 'no-answer');
  const other = fakeAccess();
  const o = new FakePort('output', 'Some Synth', 98);
  o.to = () => {};
  other.outputs.set(o.id, o);
  check('other MIDI devices aren\'t pedals', await reason({ env: envFor(other) }) === 'not-found');
  leftOver('connecting that failed: nothing left running');
}

const engines = process.env.ICAP_SIM_ENGINE ? [process.env.ICAP_SIM_ENGINE] : ['nemu', 'host'];
try {
  await errors();
  for (const e of engines) await scenario(e);
  if (engines.includes('nemu')) await firmware();
  await badCable(engines.includes('host') ? 'host' : engines[0]);
  await lease(engines.includes('host') ? 'host' : engines[0]);
  await letGoWhileLooking(engines.includes('host') ? 'host' : engines[0]);
  await thru(engines.includes('host') ? 'host' : engines[0]);
  for (const e of engines) await thruControllers(e);
  await localThru(engines.includes('host') ? 'host' : engines[0]);
} catch (e) {
  failed++;
  console.log('FAIL', e.stack);
}
pumping = false;
console.log(failed ? `${failed} failed` : 'all passed');
exitWhenIdle(failed ? 1 : 0);
