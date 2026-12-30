// Mirror mode on the real firmware (MIRROR.md): the emulator (nemu) runs the
// firmware's uf2 as the pedal, and the editor's mirror (the host engine's
// core1 alone, sim/mirror-view.mjs) is fed the stream the pedal sends over its
// SysEx path (MIRROR_SUB, MIRROR frames: the same bytes USB would carry). So
// it's ARM against wasm, as a real pedal and the editor are. At settled points
// (the pedal's screen quiet) the two screens must be the same, pixel for pixel;
// every frame must come whole and in order, and the pedal's other SysEx (the
// EVENT stream, replies) must never be broken up by it. The mirror joins
// mid-session (the pedal in a menu, its log full), and loses its place on
// purpose (a frame dropped, one garbled, its model nudged): each time it asks
// for a new stream and must be the same as the pedal again.
//
//   node mirror_lockstep.mjs [outDir]
//     (needs icaptain-sim.uf2, ../build/nemu.wasm, ../build/host.wasm, ../build/rulesc;
//      ICAP_SIM_DUAL as the other tools: two cores by default)

import { readFileSync, writeFileSync, mkdtempSync, mkdirSync } from 'node:fs';
import { execFileSync } from 'node:child_process';
import { tmpdir } from 'node:os';
import { join, dirname, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';
import { newCore, hostModule } from './engine.mjs';
import { ST7789 } from './st7789.mjs';
import { MirrorView } from './mirror-view.mjs';

const HERE = dirname(fileURLToPath(import.meta.url));
const ROOT = join(HERE, '..');
const outDir = resolve(process.argv[2] ?? mkdtempSync(join(tmpdir(), 'icap-lockstep-')));
mkdirSync(outDir, { recursive: true });

function compile(docPath) {
  const dir = mkdtempSync(join(tmpdir(), 'icap-lockstep-doc-'));
  execFileSync(join(ROOT, 'build/rulesc'), ['upload', docPath, join(dir, 'doc')]);
  return { program: readFileSync(join(dir, 'doc.rules')), config: readFileSync(join(dir, 'doc.cfg')) };
}
const bandRig = compile(join(ROOT, 'dsl/examples/band-rig.json'));
const snapshots = compile(join(ROOT, 'dsl/examples/snapshot-groups.json'));

const engine = process.env.ICAP_SIM_ENGINE || 'nemu';
const lcd = new ST7789(240, 240);
const core = newCore({ uf2: readFileSync(join(HERE, 'icaptain-sim.uf2')), lcd, store: bandRig }, engine);
const link = core.link;
const view = new MirrorView({ host: hostModule(), board: '', clock: () => core.clock.nanos / 1e6 });
let events = 0, eventGaps = 0;

const t0 = performance.now();
const run = (ms) => {
  const until = core.clock.nanos + ms * 1e6;
  while (core.clock.nanos < until && !core.faulted) {
    core.runFor({ untilNs: Math.min(until, core.clock.nanos + 5e6), maxWallMs: 60_000 });
    core._readMidi();
  }
  if (core.faulted) throw new Error('the pedal faulted: ' + core.faulted);
};
async function settle(promise, ms = 5000, step = () => run(4)) {
  let done = false, err = null, value;
  promise.then((v) => { done = true; value = v; }, (e) => { done = true; err = e; });
  const until = core.clock.nanos + ms * 1e6;
  while (!done && core.clock.nanos < until) { step(); await null; }
  if (err) throw err;
  if (!done) throw new Error('no answer');
  return value;
}

let failed = 0, checks = 0;
const shot = (fb, name) => { const l = new ST7789(240, 240); l.fb.set(fb); writeFileSync(join(outDir, name), l.toPNG()); };

// The pedal's screen quiet for a while, and the mirror caught up with it: the two the same.
async function check(name) {
  run(300);
  for (let k = 0; k < 40 && (core.clock.nanos - core.lastSpiNs < 250e6); k++) run(100);
  run(60);                                   // (the stream's last frame: it waits up to 10 ms for more)
  checks++;
  const a = lcd.fb, b = view.fb();
  let diff = 0;
  for (let i = 0; i < 240 * 240; i++) {
    if (a[i * 4] !== b[i * 4] || a[i * 4 + 1] !== b[i * 4 + 1] || a[i * 4 + 2] !== b[i * 4 + 2]) diff++;
  }
  const ok = diff === 0 && view.up;
  const file = name.replace(/\W+/g, '_');
  shot(b, `${file}.png`);
  if (!ok) {
    failed++;
    shot(a, `${file}-pedal.png`);
    shot(b, `${file}-mirror.png`);
  }
  console.log(`${ok ? 'ok  ' : 'FAIL'} ${name.padEnd(40)} ${diff ? diff + ' pixels differ' : 'the same'}`
    + `  (pedal ${(core.clock.nanos / 1e9).toFixed(1)} s, mirror at ${(view.nowMs / 1000).toFixed(1)} s, ${view.state}${view.why ? ': ' + view.why : ''})`);
}

const click = () => { core.encoderDown(); run(60); core.encoderUp(); run(150); };
const turn = (n) => { core.encoderTurn(Math.sign(n), Math.abs(n)); run(120); };
const tap = (i) => { core.switchDown(i); run(60); core.switchUp(i); run(150); };
const holdEnc = (ms = 1300) => { core.encoderDown(); run(ms); core.encoderUp(); run(300); };

// The pedal busy before the editor comes: its log full, someone in a menu.
run(1000);
for (let k = 0; k < 150; k++) {
  core.sendMidi(k % 5 === 0 ? [0xC0 | (k % 4), k & 0x7f] : [0xB0 | (k % 3), 20 + (k % 30), (k * 7) & 0x7f]);
  run(20);
}
holdEnc(); turn(1); click();
await settle(link.subscribe(() => { events++; }));
link.onEvent = ((on) => (e) => { if (e.type === 'gap') eventGaps++; on(e); })(link.onEvent);
await settle(view.attach(link, 0));
// Faults on the way, on demand: a frame dropped, or garbled.
let dropNext = false, garbleNext = false;
const deliver = link.onMirrorStream;
link.onMirrorStream = (f) => {
  if (dropNext && !f.garbled && f.offset > 0) { dropNext = false; return; }
  if (garbleNext && f.offset > 0) { garbleNext = false; return deliver({ garbled: true }); }
  deliver(f);
};
await check('joined mid-session: a menu');
turn(-1); holdEnc(); holdEnc();
await check('home: the log as it was');
for (let k = 0; k < 150; k++) {
  core.sendMidi(k % 5 === 0 ? [0xC0 | (k % 4), k & 0x7f] : [0xB0 | (k % 3), 20 + (k % 30), (k * 7) & 0x7f]);
  run(20);
}
await check('home: MIDI flood into the log');
for (const i of [0, 1, 2, 3, 1, 0]) tap(i);
await check('home: switches (rules program)');
holdEnc();
await check('setup');
turn(1); turn(1); click();
await check('a menu');
click(); turn(2); turn(-1);                                  // Display's Brightness
await check('a value being edited');
click(); holdEnc(); holdEnc();
await check('back home');
core.switchDown(0); run(2300); core.switchUp(0); run(200);   // knob editing (hold switch 1: band-rig's edit_knobs)
tap(9); run(400);
run(11_000);                                                 // 10 s without a press: it ends
await check('knob editing, and its end');
await settle(link.setMode('editing'));
await settle(link.showScreen({ screen: 'control', kind: 'switch', index: 2 }));
await check("the editor's SHOW: a switch");
await settle(link.showScreen({ screen: 'display' }));
await check("the editor's SHOW: display");
await settle(link.releaseScreen(false));
await settle(link.setMode('playing'));
await check('released');
await settle(link.writeSettings({ brightness: 60 }));
await check('settings from the editor');
run(3000);
const r = await settle(core.upload(snapshots), 20_000);
if (!r.ok) { failed++; console.log('FAIL the upload was refused'); }
await check('a config and program uploaded');
for (const i of [0, 1, 2]) tap(i);
await check('switches on the new rig');
let losses = view.losses;
dropNext = true;
for (const i of [0, 1, 0]) tap(i);
await check('a frame lost: a new stream');
if (view.losses !== losses + 1) { failed++; console.log('FAIL the lost frame went unnoticed'); }
losses = view.losses;
garbleNext = true;
holdEnc(); turn(2);
await check('a frame garbled: a new stream');
if (view.losses !== losses + 1) { failed++; console.log('FAIL the garbled frame went unnoticed'); }
holdEnc(); holdEnc();
// The mirror's model nudged off the pedal's (as a bug would): its next CHECK says so.
losses = view.losses;
view.x.icap_mirror_nudge();
run(2500);
await check('drifted: a CHECK, and a new stream');
if (view.losses !== losses + 1) { failed++; console.log(`FAIL the drift went unnoticed (${view.why})`); }
run(5000);
await check('idle after it all');
// A MIDI flood with the mirror off, and a new stream asked for in the middle of it:
// the log runs on while the stream's preloads go. The stream must come whole (its
// SYNC), keep coming, and be the same after (FIRMWARE-CHANGES 103: a real pedal's
// stalled before its SYNC under ~900 CCs a second). The flood is 3000 a second: the
// emulator's tap takes the pedal's MIDI as fast as it's made, where a real pedal's
// USB, the EVENT stream on it too, leaves the mirror a fraction of that, so its
// preloads take longer and the log runs on further.
await settle(view.stop());
run(500);
const FLOOD_CCS = [1, 2, 3, 20, 10, 11, 12, 13, 14, 15];
let floodN = 0;
const flood = (ms) => {
  for (let k = 0; k < ms / 4; k++) {
    for (let j = 0; j < 12; j++, floodN++) core.sendMidi([0xB0, FLOOD_CCS[floodN % 10], (floodN >> 4) & 0x7f]);
    run(4);
  }
};
flood(1500);
const startsBefore = view.starts;
await settle(view.attach(link, 0), 5000, () => flood(4));
flood(6000);
const bytesAtFloodEnd = view.bytes;
await check('a new stream under a MIDI flood');
if (view.starts !== startsBefore + 1) { failed++; console.log(`FAIL ${view.starts - startsBefore} streams taken up under the flood (1 wanted)`); }
if (!(view.bytes > bytesAtFloodEnd)) { failed++; console.log('FAIL the stream stopped coming'); }
run(3000);
await check('after the flood');

if (view.checked < 20) { failed++; console.log(`FAIL only ${view.checked} CHECKs agreed`); }
const secs = core.clock.nanos / 1e9;
if (link.garbled) { failed++; console.log(`FAIL ${link.garbled} frames from the pedal came garbled (a frame broken up?)`); }
if (eventGaps) { failed++; console.log(`FAIL ${eventGaps} gaps in the EVENT stream`); }
console.log(`\n${checks} checks, ${view.starts} streams taken up, ${view.losses} places lost, ${view.checked} CHECKs agreed; `
  + `the stream: ${view.bytes} B in ${view.frames} frames over ${secs.toFixed(1)} s `
  + `(${(view.bytes / secs).toFixed(0)} B/s), ${view.passes} passes; ${events} events alongside; `
  + `${((performance.now() - t0) / 1000).toFixed(1)} s wall (${engine}${core.dual ? ', two cores' : ''}). Screens: ${outDir}`);
view.stop();      // (its ask-again timer goes by the pedal's clock, which stops here)
console.log(failed ? `${failed} FAILED` : 'the mirror kept up');
process.exitCode = failed ? 1 : 0;
