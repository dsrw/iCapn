// The tuner (TUNER.md), end to end with no hardware: the editor's Pedal
// (web/editor/app/pedal.js) over a fake Web MIDI cable to a simulated pedal, the
// rig made by the editor's own code (connect_bridge.nim). A switch whose step
// toggles the Pedal's tuner goes up as the pedal's own Tuner switch (no
// program); pressed, the tuner's screen opens and the pedal says TUNER (open)
// to the editor's link; note + pitch bend for E♭2 four cents flat shows amber
// left of center, in tune shows green at the center, Fractal's tuner message
// shows too; pressed again, it closes (TUNER, closed) and home is back. Opened
// again: PITCH (our SysEx reading, the app's AUv3's) for E♭2 a few cents flat,
// stray note-ons on every channel between the readings changing nothing, and
// no pitch going back to "Play a note"; PITCH while it's closed, nothing. Then
// the tuner's own steps (When it opens: a mute; When it closes: the unmute,
// `gear.pedal.tuner`): sent once each time it opens or closes, opened by the Tuner
// switch or a step, closed by a click of the encoder, its hold, the Tuner switch.
//   node sim/tuner_selftest.mjs            both engines (the emulator, then the host engine)
//   ICAP_SIM_ENGINE=host node sim/tuner_selftest.mjs     one
//   PNG=/some/dir node sim/tuner_selftest.mjs            the screens as pictures too
// Needs nim, icaptain-sim.uf2, ../build/nemu.wasm and ../build/host.wasm (web/build.sh).
import { readFileSync, writeFileSync, mkdirSync } from 'node:fs';
import { execFileSync } from 'node:child_process';
import { createRequire } from 'node:module';
import { join, dirname } from 'node:path';
import { fileURLToPath } from 'node:url';
import * as IcapLink from './pedal-link.mjs';
import { newCore } from './engine.mjs';
import { ST7789 } from './st7789.mjs';
import { exitWhenIdle } from './exit-when-idle.mjs';

const HERE = dirname(fileURLToPath(import.meta.url));
const ROOT = join(HERE, '..');
const require = createRequire(import.meta.url);
mkdirSync(join(ROOT, 'build'), { recursive: true });
const BRIDGE = join(ROOT, 'build/connect_bridge.js');
execFileSync('nim', ['js', '-d:nodejs', '-d:release', '--hints:off', '--warnings:off', `-o:${BRIDGE}`,
                     join(HERE, 'connect_bridge.nim')], { stdio: ['ignore', 'ignore', 'inherit'] });
require(BRIDGE);
const C = { upload: (doc) => JSON.parse(globalThis.icapConnect.upload(JSON.stringify(doc))) };
const Pedal = require('../web/editor/app/pedal.js');
const UF2 = readFileSync(join(HERE, 'icaptain-sim.uf2'));
const PNG = process.env.PNG;

let failed = 0;
const check = (name, ok, extra = '') => { if (!ok) { failed++; console.log('FAIL', name, extra); } else console.log('ok  ', name); };

// ---- a fake cable (as pages_selftest.mjs's) ------------------------------------------------
const PORT = "iCap'n MIDI Controller";
class FakePort {
  constructor(type, name, n) { this.type = type; this.name = name; this.id = `${type}-${n}`; this.state = 'connected'; this.onmidimessage = null; }
  send(bytes) { if (this.state === 'connected') this.to(Array.from(bytes)); }
}
let portCount = 0;
const fakeAccess = () => ({ inputs: new Map(), outputs: new Map(), onstatechange: null });
function plugIn(access, core) {
  const n = portCount++;
  const inp = new FakePort('input', PORT, n), out = new FakePort('output', PORT, n);
  out.to = (bytes) => {
    for (let i = 0; i < bytes.length;) {
      let j = bytes.indexOf(0xf7, i);
      j = j < 0 ? bytes.length : j + 1;
      core.sendMidi(bytes.slice(i, j));
      i = j;
    }
  };
  core._reply = (m) => { if (inp.state === 'connected') inp.onmidimessage?.({ data: Uint8Array.from(m) }); };
  access.inputs.set(inp.id, inp);
  access.outputs.set(out.id, out);
}
const envFor = (access) => ({ navigator: { requestMIDIAccess: async () => access }, isSecureContext: true });

// ---- the pedal, run between awaits --------------------------------------------------------
let core = null, lcd = null, pumping = true;
(function pump() {
  if (core) { core.runFor({ untilNs: core.clock.nanos + 10e6, maxWallMs: 2000 }); core._readMidi(); }
  if (pumping) setTimeout(pump, 0);
})();
const tick = () => new Promise((r) => setImmediate(r));
async function until(cond, ms = 3000) {
  const end = core.clock.nanos + ms * 1e6;
  while (!cond() && core.clock.nanos < end) await tick();
  return cond();
}
const wait = (ms) => until(() => false, ms);
async function connect() {
  const access = fakeAccess();
  plugIn(access, core);
  return Pedal.connect({ env: envFor(access), IcapLink, leaseS: 0, timeoutMs: 20_000 });
}
async function press(i) {
  core.takeMidi();
  core.switchDown(i); await wait(80); core.switchUp(i); await wait(250);
  return core.takeMidi();
}
const snap = (name) => { if (PNG) writeFileSync(join(PNG, `tuner-${name}.png`), lcd.toPNG()); };

// The needle's marker (render.nim's tuner: 8 px wide, y 126..153): how many of
// its pixels are in this color, in x0..x1.
function marker(rgb, x0, x1) {
  const fb = lcd.fb;
  let n = 0;
  for (let y = 128; y < 152; y++) {
    for (let x = x0; x < x1; x++) {
      const o = (y * 240 + x) * 4;
      if (Math.abs(fb[o] - rgb[0]) < 24 && Math.abs(fb[o + 1] - rgb[1]) < 24 && Math.abs(fb[o + 2] - rgb[2]) < 24) n++;
    }
  }
  return n;
}
const AMBER = [0xff, 0xb0, 0x20], GREEN = [0xa8, 0xff, 0x60];
const anyMarker = () => marker(AMBER, 12, 228) + marker(GREEN, 12, 228);

// E♭2 (MIDI 39) four cents flat: the bend at ±2 semitones, then the note.
const bend = (cents) => { const v = 8192 + Math.round(cents / 200 * 8192); return [0xe0, v & 0x7f, v >> 7]; };
// PITCH (SYSEX.md, protocol 13): the note and its cents (14-bit hundredths,
// offset binary), or none: no pitch.
const PITCH = 0x2c;
const pitch = (note, cents) => IcapLink.frame(PITCH, 0, note == null ? [] :
  [note, (8192 + Math.round(cents * 100)) & 0x7f, (8192 + Math.round(cents * 100)) >> 7]);

const RIG = {
  icapn: 1, name: 'Tune', editor: { id: 'rig-tune' }, gear: {},
  controls: [
    { kind: 'switch', index: 10, label: 'TUNE', on: { press: [{ op: 'toggle', gear: 'pedal', part: 'tuner' }] },
      light: { when: { on: 'pedal', part: 'tuner' }, color: 3 } }],
};

const STEPS_RIG = {
  icapn: 1, name: 'Tune and mute', editor: { id: 'rig-tune-mute' },
  gear: { pedal: { tuner: {
    do_on: [{ op: 'send', channel: 1, midi: [{ cc: 7, value: 0 }] }],
    do_off: [{ op: 'send', channel: 1, midi: [{ cc: 7, value: 100 }] }] } } },
  controls: [
    { kind: 'switch', index: 10, label: 'TUNE', on: { press: [{ op: 'toggle', gear: 'pedal', part: 'tuner' }] },
      light: { when: { on: 'pedal', part: 'tuner' }, color: 3 } },
    { kind: 'switch', index: 1, label: 'MUTE', on: { press: [
      { op: 'send', channel: 2, midi: [{ cc: 20, value: 127 }] }, { op: 'turn', gear: 'pedal', part: 'tuner', on: true }] } }],
};
const msgs = (bytes) => {
  const r = [];
  for (let k = 0; k < bytes.length;) {
    const n = (bytes[k] & 0xf0) === 0xc0 || (bytes[k] & 0xf0) === 0xd0 ? 2 : 3;
    r.push(Array.from(bytes.slice(k, k + n)).join(' '));
    k += n;
  }
  return r;
};

async function scenario(engine) {
  console.log(`-- ${engine}`);
  lcd = new ST7789();
  core = newCore({ uf2: UF2, lcd }, engine);
  core.runFor({ untilNs: 3000e6, maxWallMs: 60_000 });
  const p = await connect();
  check('connected, on protocol 13 or later (PITCH)', p.connected && p.info.protocol >= 13, JSON.stringify(p.info?.protocol));
  const said = [];
  p.onTuner = (open) => said.push(open);
  const naks = [];                                // what the pedal answered with a NAK (PITCH never is)
  const reply = core._reply;
  core._reply = (m) => { if (IcapLink.parseFrame(m)?.cmd === IcapLink.CMD.NAK) naks.push(m); reply(m); };

  const up = C.upload(RIG);
  check('a switch toggling the Pedal\'s tuner: the pedal\'s own Tuner switch, no program',
        !up.error && up.program.length === 0 && up.advanced.length === 0, JSON.stringify({ e: up.error, a: up.advanced }));
  const r = await p.upload({ program: Uint8Array.from(up.program), config: up.config });
  check('...uploaded', r.ok, JSON.stringify(r));
  await wait(300);

  core.sendMidi([0x90, 39, 100]); core.sendMidi(bend(-4)); await wait(200);
  check('closed: a note and a bend show nothing', anyMarker() === 0 && said.length === 0);
  core.sendMidi([0x80, 39, 0]);
  const offLook = core.getLeds()[9];

  let m = await press(9);
  check('switch 10: the tuner opens, sending no MIDI; the pedal says TUNER (open)',
        m.length === 0 && said.join() === 'true', JSON.stringify({ m, said }));
  check('...its light lit', core.getLeds()[9] !== offLook, JSON.stringify([offLook, core.getLeds()[9]]));
  check('...idle: no needle yet', anyMarker() === 0);
  snap(`${engine}-idle`);

  core.sendMidi(bend(-4)); core.sendMidi([0x90, 39, 100]); await wait(250);
  // x = 12 + 108 - 4 * 108 / 50 - 4 = 107 (the marker 8 wide, left of the center at 120)
  check('E♭2 4 cents flat: an amber needle just left of center', marker(AMBER, 104, 116) > 100 && marker(AMBER, 120, 228) === 0,
        JSON.stringify({ left: marker(AMBER, 104, 116), right: marker(AMBER, 120, 228) }));
  snap(`${engine}-flat`);
  core.sendMidi(bend(1)); await wait(250);
  check('...a cent sharp: in tune, green at the center', marker(GREEN, 114, 128) > 100 && marker(AMBER, 12, 228) === 0,
        JSON.stringify({ green: marker(GREEN, 114, 128), amber: marker(AMBER, 12, 228) }));
  snap(`${engine}-in-tune`);
  core.sendMidi([0x80, 39, 0]); await wait(250);
  check('...let go: idle again', anyMarker() === 0);
  core.sendMidi([0xf0, 0x00, 0x01, 0x74, 0x10, 0x11, 6, 0, 73, 0xf7]); await wait(250);   // D#, 10 cents sharp
  // x = 12 + 108 + 10 * 108 / 50 - 4 = 137
  check('Fractal\'s tuner message: 10 cents sharp, amber right of center', marker(AMBER, 132, 146) > 100,
        JSON.stringify({ right: marker(AMBER, 132, 146) }));

  m = await press(9);
  check('switch 10 again: closed, the pedal says TUNER (closed)', said.join() === 'true,false', JSON.stringify(said));
  check('...home again: no needle, its light off', anyMarker() === 0 && core.getLeds()[9] === offLook);
  snap(`${engine}-closed`);

  // PITCH: closed, nothing (and never an answer); open, the reading, stray notes changing nothing.
  core.takeMidi();
  core.sendMidi(pitch(39, -4)); await wait(250);
  check('closed: PITCH shows nothing, and isn\'t answered', anyMarker() === 0 && core.takeMidi().length === 0 &&
        naks.length === 0, JSON.stringify(naks));
  await press(9);
  check('switch 10: open again', said.join() === 'true,false,true', JSON.stringify(said));
  core.takeMidi();
  core.sendMidi(pitch(39, -4.2)); await wait(120);
  check('PITCH, E♭2 4 cents flat: the amber needle just left of center', marker(AMBER, 104, 116) > 100 && marker(AMBER, 120, 228) === 0,
        JSON.stringify({ left: marker(AMBER, 104, 116), right: marker(AMBER, 120, 228) }));
  snap(`${engine}-pitch-flat`);
  for (let ch = 0; ch < 16; ch++) {               // pads' colors on every channel, a keyboard
    core.sendMidi([0x90 | ch, 60 + ch, 5 + ch]);
    if (ch % 4 === 0) core.sendMidi(bend(30).map((b, i) => i ? b : b | ch));
    core.sendMidi(pitch(39, -3.8 - (ch % 3) * 0.1));
  }
  await wait(250);
  check('...stray note-ons on every channel between readings change nothing', marker(AMBER, 104, 116) > 100 &&
        marker(AMBER, 120, 228) === 0 && marker(GREEN, 12, 228) === 0,
        JSON.stringify({ left: marker(AMBER, 104, 116), right: marker(AMBER, 120, 228), green: marker(GREEN, 12, 228) }));
  for (let ch = 0; ch < 16; ch++) core.sendMidi([0x90 | ch, 39 + ch, 100]);
  core.sendMidi(bend(1)); await wait(250);
  check('...and with no reading between them, still nothing', marker(AMBER, 104, 116) > 100 && marker(GREEN, 12, 228) === 0);
  core.sendMidi(pitch(39, 0.5)); await wait(250);
  check('...in tune: green at the center', marker(GREEN, 114, 128) > 100 && marker(AMBER, 12, 228) === 0);
  core.sendMidi(pitch(null)); await wait(250);
  check('no pitch: idle again ("Play a note")', anyMarker() === 0);
  check('...nothing sent back', core.takeMidi().length === 0 && naks.length === 0, JSON.stringify(naks));
  await press(9);
  check('closed again', said.join() === 'true,false,true,false' && anyMarker() === 0, JSON.stringify(said));

  // The tuner's own steps: mute as it opens, unmute as it closes, however it does.
  const up2 = C.upload(STEPS_RIG);
  check('the tuner\'s own steps: a program, switch 10 still the pedal\'s own Tuner switch',
        !up2.error && up2.program.length > 0 && !up2.advanced.includes('footswitch 10') && up2.advanced.includes('footswitch 1'), JSON.stringify({ e: up2.error, a: up2.advanced }));
  const r2 = await p.upload({ program: Uint8Array.from(up2.program), config: up2.config });
  check('...uploaded', r2.ok, JSON.stringify(r2));
  await wait(1500);                               // (the state it sends as it loads)
  core.takeMidi();
  const MUTE = '176 7 0', UNMUTE = '176 7 100', MARK = '177 20 127';
  const count = (bytes, m) => msgs(bytes).filter((x) => x === m).length;
  let got = await press(9);
  check('switch 10 opens it: When it opens sends the mute, once', count(got, MUTE) === 1 && count(got, UNMUTE) === 0 &&
        said.at(-1) === true, JSON.stringify(msgs(got)));
  core.encoderDown(); await wait(80); core.encoderUp(); await wait(400);
  got = core.takeMidi();
  check('...a click of the encoder closes it: When it closes sends the unmute, once', count(got, UNMUTE) === 1 &&
        count(got, MUTE) === 0 && said.at(-1) === false && anyMarker() === 0, JSON.stringify({ m: msgs(got), said }));
  got = await press(0);
  check('switch 1 (its own message, then a step opening it): the mute after its message', count(got, MUTE) === 1 &&
        msgs(got).indexOf(MARK) >= 0 && msgs(got).indexOf(MARK) < msgs(got).indexOf(MUTE) && said.at(-1) === true,
        JSON.stringify(msgs(got)));
  got = await press(0);
  check('...again while it\'s up: its message, no mute', count(got, MUTE) === 0 && count(got, MARK) === 1, JSON.stringify(msgs(got)));
  got = await press(9);
  check('switch 10 closes it: the unmute', count(got, UNMUTE) === 1 && count(got, MUTE) === 0 && said.at(-1) === false,
        JSON.stringify(msgs(got)));
  await press(9);
  core.takeMidi();
  core.encoderDown(); await wait(1800); core.encoderUp(); await wait(500);
  got = core.takeMidi();
  check('...opened again and closed by the hold: the unmute', count(got, UNMUTE) === 1 && count(got, MUTE) === 0 &&
        said.at(-1) === false, JSON.stringify({ m: msgs(got), said }));
  await wait(500);
  check('...and nothing more', core.takeMidi().length === 0);
  await p.close();
}

try {
  const engines = process.env.ICAP_SIM_ENGINE ? [process.env.ICAP_SIM_ENGINE] : ['nemu', 'host'];
  for (const e of engines) await scenario(e);
} catch (e) {
  failed++;
  console.log('FAIL', e.stack);
}
pumping = false;
console.log(failed ? `${failed} failed` : 'all passed');
exitWhenIdle(failed ? 1 : 0);
