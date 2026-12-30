// MIDI learn (FIRMWARE-CHANGES 40), end to end on the firmware: a rig with gear
// (dsl/examples/band-rig.json, as `rulesc upload` stores it), then on the pedal:
// Setup > MIDI learn, a gear, push to send (the MIDI it sends, then the next
// one comes up by itself), turning on and back, the footswitches (back, next,
// send, done). Then as the editor does it (pedal-link.mjs): SHOW learn at an
// entry, SEND_MIDI, SHOW learn "Sent", release.
//   node learn_selftest.mjs                 both engines (the emulator, then the host engine)
//   ICAP_SIM_ENGINE=host node learn_selftest.mjs     one
//   node learn_selftest.mjs --shots DIR     also writes the screens it passes through
// Needs ../build/rulesc, icaptain-sim.uf2, ../build/nemu.wasm and ../build/host.wasm (web/build.sh).
import { readFileSync, writeFileSync, mkdtempSync, mkdirSync } from 'node:fs';
import { execFileSync } from 'node:child_process';
import { tmpdir } from 'node:os';
import { join, dirname } from 'node:path';
import { fileURLToPath } from 'node:url';
import { newCore } from './engine.mjs';
import { ST7789 } from './st7789.mjs';
import { exitWhenIdle } from './exit-when-idle.mjs';

const HERE = dirname(fileURLToPath(import.meta.url));
const ROOT = join(HERE, '..');
const shotsAt = process.argv.indexOf('--shots');
const SHOTS = shotsAt > 0 ? process.argv[shotsAt + 1] : null;
if (SHOTS) mkdirSync(SHOTS, { recursive: true });
const out = join(mkdtempSync(join(tmpdir(), 'icap-learn-')), 'doc');
execFileSync(join(ROOT, 'build/rulesc'), ['upload', join(ROOT, 'dsl/examples/band-rig.json'), out]);

let failed = 0;
const check = (name, ok, extra = '') => { if (!ok) { failed++; console.log('FAIL', name, extra); } else console.log('ok  ', name); };
const msgs = (bytes) => { const r = []; for (let k = 0; k + 2 < bytes.length; k += 3) r.push(bytes.slice(k, k + 3).join(' ')); return r; };

async function scenario(engine) {
  console.log(`-- ${engine}`);
  const core = newCore({
    uf2: readFileSync(join(HERE, 'icaptain-sim.uf2')),
    lcd: new ST7789(240, 240),
    store: { program: readFileSync(out + '.rules'), config: readFileSync(out + '.cfg') },
  }, engine);
  const run = (ms) => core.runFor({ untilNs: core.clock.nanos + ms * 1e6, maxWallMs: 60_000 });
  const shot = (name) => { if (SHOTS && engine === 'nemu') writeFileSync(join(SHOTS, name + '.png'), core.lcd.toPNG()); };
  const screen = () => { let h = 2166136261; for (let i = 0; i < core.lcd.fb.length; i += 4) h = Math.imul(h ^ core.lcd.fb[i] ^ (core.lcd.fb[i + 1] << 8), 16777619); return h >>> 0; };
  const click = () => { core.encoderDown(); run(60); core.encoderUp(); run(250); };
  const turn = (n) => { core.encoderTurn(n > 0 ? 1 : -1, Math.abs(n)); run(250); };
  const tap = (i) => { core.switchDown(i); run(60); core.switchUp(i); run(250); };
  async function settle(p, ms = 3000) {
    let done = false, val, err;
    p.then((v) => { done = true; val = v; }, (e) => { done = true; err = e; });
    for (let t = 0; !done && t < ms; t += 10) { run(10); await new Promise((r) => setTimeout(r, 0)); }
    if (err) throw err;
    if (!done) throw new Error('the pedal did not answer');
    return val;
  }

  run(3000);
  check('boots', !core.faulted, core.faulted || '');
  core.takeMidi();
  // Setup (hold the push), Rig (its first row), then MIDI Teach (Rig's fourth).
  core.encoderDown(); run(1500); core.encoderUp(); run(300);
  click();                                     // Rig
  turn(3);                                     // MIDI Teach (past Pages and Groups)
  const rig = screen();
  click();
  check('Setup > Rig > MIDI Teach: the gear', screen() !== rig);
  shot('learn_gear');
  // band-rig's gear: Amp, Drive, Boost, Chorus, Delay, Reverb, DAW; Delay is row 5 (after All gear).
  turn(5);
  click();
  shot('learn_preamble');
  check('nothing sent before a push', core.takeMidi().length === 0);
  const first = screen();
  click();
  check('push sends the first: the Delay on (CC 23 = 127, channel 1)', msgs(core.takeMidi()).join() === '176 23 127');
  shot('learn_sent');
  check('"Sent" shows', screen() !== first);
  run(1500);
  check('...then the next comes up by itself', screen() !== first);
  click();
  check('push: the Delay\'s next (Digital, CC 50 = 0)', msgs(core.takeMidi()).join() === '176 50 0');
  run(1500);
  turn(1);                                     // skip Analog's turn: Tape is up now, skip it
  click();
  check('turning skips one: Analog (CC 50 = 2)', msgs(core.takeMidi()).join() === '176 50 2', '');
  run(1500);
  turn(-1);
  click();
  check('turning back sends again: Analog', msgs(core.takeMidi()).join() === '176 50 2');
  // The footswitches (STD10: 9 and 10 back and next, 8 sends, 7 is done); none plays.
  run(1500);
  tap(9);                                      // next
  tap(8);                                      // back
  check('the arrows move, and play nothing', core.takeMidi().length === 0);
  shot('learn_switches');
  tap(7);                                      // send
  check('switch 8 sends', msgs(core.takeMidi()).join() === '176 30 63');
  run(1500);
  const before = screen();
  tap(6);                                      // done
  check('switch 7 is done: back to the gear', screen() !== before && core.takeMidi().length === 0);
  // Boost has one message: past it, the end.
  turn(-2);
  click();
  click();
  check('Boost on (CC 21 = 127)', msgs(core.takeMidi()).join() === '176 21 127');
  const sentBoost = screen();
  run(1500);
  shot('learn_done');
  check('past the last: the end', screen() !== sentBoost);
  // Leave setup (holds), then the editor's way.
  for (let k = 0; k < 4; k++) { core.encoderDown(); run(1500); core.encoderUp(); run(300); }
  core.takeMidi();
  const link = core.link;
  await settle(link.setMode('editing'));
  await settle(link.showScreen({ screen: 'learn', index: 7 }));
  run(300);
  shot('learn_editor');
  const shown = screen();
  await settle(link.sendMidi([[0xB0, 23, 127]], 'usb'));
  run(100);
  check('SEND_MIDI: the pedal sends it', msgs(core.takeMidi()).join() === '176 23 127');
  await settle(link.showScreen({ screen: 'learn', kind: 'sent', index: 7 }));
  run(300);
  check('SHOW learn, sent', screen() !== shown);
  run(2000);
  const held = screen();
  core.encoderDown(); run(60); core.encoderUp(); run(300);
  core.switchDown(0); run(60); core.switchUp(0); run(300);
  check('it stays as the editor has it; its own inputs send nothing', screen() === held && core.takeMidi().length === 0);
  let refused = false;
  try { await settle(link.showScreen({ screen: 'learn', index: 120 })); } catch (e) { refused = true; }
  check('an entry it doesn\'t have is refused', refused);
  await settle(link.releaseScreen());
  await settle(link.setMode('playing'));
  run(300);
  check('released', screen() !== held);
}

const engines = process.env.ICAP_SIM_ENGINE ? [process.env.ICAP_SIM_ENGINE] : ['nemu', 'host'];
for (const e of engines) await scenario(e);
console.log(failed ? `${failed} FAILED` : 'all ok');
exitWhenIdle(failed ? 1 : 0);
