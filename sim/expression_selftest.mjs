// Expression pedals end to end on the firmware (FIRMWARE-CHANGES 116): a rig whose
// expression pedal 1 turns a knob (CC 11), its jack read through the pedal's calibration.
// Calibrate as an editor does (CALIBRATE, the stream's EVENT 15, SETTINGS_WRITE of the
// heel and toe found; SYSEX.md, "Calibrating a jack"), the jack quiet meanwhile: rocked only from 20% to
// 80% of the ADC's range then sends the knob from 0 to 127, its readings in between
// spread over the whole range; SETTINGS_READ says the heel and toe kept; one too
// narrow is refused; Reset to full range gives the ADC's whole range back. Then the rig's
// curve (uploaded as an editor does): half way, logarithmic sends about 95, exponential 32. And a
// footswitch's Sweep step: the wah up and back, stopped by the pedal moving.
//   node sim/expression_selftest.mjs            both engines (the emulator, then the host engine)
//   ICAP_SIM_ENGINE=host node sim/expression_selftest.mjs     one
// Needs ../build/rulesc, icaptain-sim.uf2, ../build/nemu.wasm and ../build/host.wasm (web/build.sh).
import { readFileSync, writeFileSync, mkdtempSync } from 'node:fs';
import { execFileSync } from 'node:child_process';
import { tmpdir } from 'node:os';
import { join, dirname } from 'node:path';
import { fileURLToPath } from 'node:url';
import { newCore } from './engine.mjs';
import { exitWhenIdle } from './exit-when-idle.mjs';

const HERE = dirname(fileURLToPath(import.meta.url));
const ROOT = join(HERE, '..');
const UF2 = readFileSync(join(HERE, 'icaptain-sim.uf2'));
const FULL = 4095;

function rig(name, doc) {
  const dir = mkdtempSync(join(tmpdir(), 'icap-exp-'));
  writeFileSync(join(dir, `${name}.json`), JSON.stringify(doc));
  execFileSync(join(ROOT, 'build/rulesc'), ['upload', join(dir, `${name}.json`), join(dir, name)]);
  return { program: readFileSync(join(dir, `${name}.rules`)), config: readFileSync(join(dir, `${name}.cfg`)) };
}
const WAH = { icapn: 1, name: 'Wah',
  gear: { wah: { name: 'Wah', channel: 1, knobs: [{ id: 'pos', name: 'Position', cc: 11 }] } },
  controls: [{ kind: 'expression', index: 1, on: { change: [{ op: 'knob', gear: 'wah', part: 'pos', value: { input: 'position' } }] } }] };
const STORE = rig('wah', WAH);

let failed = 0;
const check = (name, ok, extra = '') => { if (!ok) { failed++; console.log('FAIL', name, extra); } else console.log('ok  ', name); };

// ---- the pedal, run between awaits --------------------------------------------------------
let core = null, pumping = true, midi = [];
(function pump() {
  if (core) { core.runFor({ untilNs: core.clock.nanos + 10e6, maxWallMs: 2000 }); midi.push(...core.takeMidi()); }
  if (pumping) setTimeout(pump, 0);
})();
const tick = () => new Promise((r) => setImmediate(r));
async function wait(ms) {
  const end = core.clock.nanos + ms * 1e6;
  while (core.clock.nanos < end) await tick();
}
// The CC 11 values sent since last asked.
function knob() {
  const r = [];
  for (let k = 0; k + 2 < midi.length; k++) if (midi[k] === 0xb0 && midi[k + 1] === 11) { r.push(midi[k + 2]); k += 2; }
  midi = [];
  return r;
}
const at = async (frac, ms = 80) => { core.setExpression(0, frac); await wait(ms); };

async function scenario(engine) {
  console.log(`-- ${engine}`);
  core = newCore({ uf2: UF2, lcd: { push() {} }, store: STORE }, engine);
  await wait(2500);
  check('boots', !core.faulted, core.faulted || '');
  const link = core.link;
  let cal = null;
  await link.subscribe((e) => { if (e.type === 'calibrating') cal = e; });
  await at(0.5);
  knob();

  // Not calibrated: 20% to 80% of the jack is 25 to 102.
  let s = await link.readSettings();
  check('not calibrated: the full range', s.exp1_cal_min === 0 && s.exp1_cal_max === FULL, JSON.stringify(s));
  await at(0.2); await at(0.8);
  let k = knob();
  check('uncalibrated: 20% and 80% send about 25 and 102', k.length === 2 && Math.abs(k[0] - 25) <= 1 && Math.abs(k[1] - 102) <= 1, JSON.stringify(k));

  // Calibrate, rocked from 20% to 80%: the stream says the reading, lowest and highest.
  await at(0.5);
  await link.calibrate(0, true);
  knob();
  await at(0.5);
  await at(0.2); await at(0.8); await at(0.6);
  check('CALIBRATE: EVENT 15 says the reading and the heel and toe found', cal && cal.index === 0 &&
        Math.abs(cal.reading - 0.6 * FULL) <= 2 && Math.abs(cal.lowest - 0.2 * FULL) <= 2 &&
        Math.abs(cal.highest - 0.8 * FULL) <= 2, JSON.stringify(cal));
  await link.writeSettings({ exp1_cal_min: cal.lowest, exp1_cal_max: cal.highest });
  await link.calibrate(0, false);
  await wait(100);
  k = knob();
  check('calibrating, the jack sends nothing (as in Setup); saved, it picks up from where it is', k.length === 0, JSON.stringify(k));
  s = await link.readSettings();
  check('saved: SETTINGS says the heel and toe kept', s.exp1_cal_min === cal.lowest && s.exp1_cal_max === cal.highest, JSON.stringify(s));
  await at(0.2); await at(0.8); await at(0.5);
  k = knob();
  check('calibrated: 20% sends 0, 80% 127, half way 64', k.length === 3 && k[0] === 0 && k[1] === 127 && Math.abs(k[2] - 64) <= 1,
        JSON.stringify(k));
  await at(0.1); await at(0.95);
  k = knob();
  check('...and past them, still 0 and 127', k.join() === '0,127', JSON.stringify(k));
  let missed = [];
  for (let v = 0; v <= 127; v++) {                     // (from the far end each time: the pedal's deadband)
    await at(v < 64 ? 0.95 : 0.05, 30); knob();
    await at(0.2 + 0.6 * v / 127 + 0.3 / FULL, 30);
    if (knob().at(-1) !== v) missed.push(v);
  }
  check('...and the readings between them reach every value (no step lost before calibrating)', missed.length === 0, JSON.stringify(missed));

  // Too narrow: refused; Reset to full range.
  let refused = false;
  try { await link.writeSettings({ exp1_cal_min: 1000, exp1_cal_max: 1100 }); } catch (e) { refused = true; }
  check('a heel and toe too close together is refused', refused);
  await link.writeSettings({ exp1_cal_min: 0, exp1_cal_max: FULL });
  await at(0.5); knob();
  await at(0.2); await at(0.8);
  k = knob();
  check('Reset to full range: 20% and 80% back to about 25 and 102', k.length === 2 && Math.abs(k[0] - 25) <= 1 && Math.abs(k[1] - 102) <= 1, JSON.stringify(k));

  // Curves (FIRMWARE-CHANGES 117), the rig's: uploaded in place; half way sends three quarters, then a quarter.
  for (const [curve, half] of [['logarithmic', 95], ['exponential', 32], ['linear', 64]]) {
    const up = await core.upload(rig(curve, { ...WAH, controls: [{ ...WAH.controls[0], curve }] }));
    await at(0.1); knob();
    await at(0.5);
    k = knob();
    check(`${curve}: half way sends about ${half}`, up.ok && k.length === 1 && Math.abs(k[0] - half) <= 1, JSON.stringify([up.ok, k]));
  }
  s = await link.readSettings();
  check('...an upload keeps the calibration (the full range, as reset)', s.exp1_cal_min === 0 && s.exp1_cal_max === FULL);

  // A Sweep step (FIRMWARE-CHANGES 118): footswitch 1 sweeps the wah to 127 over 300 ms and back;
  // the expression pedal moving part way through stops it.
  const SWEEP = { ...WAH, controls: [...WAH.controls,
    { kind: 'switch', index: 1, label: 'SWP', on: { press: [{ op: 'sweep', gear: 'wah', part: 'pos', to: 127, ms: 300, back: true }] } }] };
  check('a Sweep step: uploaded', (await core.upload(rig('sweep', SWEEP))).ok);
  await at(0); await wait(1500); knob();        // (a rig loaded sends its state: past that)
  core.switchDown(0); await wait(60); core.switchUp(0);
  await wait(800);
  k = knob();
  const top = k.indexOf(127);
  check('...up to 127, then back to 0, each value once, rising then falling', k.length >= 40 && top > 0 && k.at(-1) === 0 &&
        k.slice(0, top + 1).every((v, n) => n === 0 || v > k[n - 1]) && k.slice(top).every((v, n) => n === 0 || v < k[top + n - 1]),
        JSON.stringify(k));
  core.switchDown(0); await wait(60); core.switchUp(0);
  await wait(100);
  knob();
  await at(0.5);
  await wait(500);
  k = knob();
  check('...the expression pedal moved part way: the sweep stops, the pedal has it', k.length >= 1 && Math.abs(k.at(-1) - 64) <= 1 &&
        k.filter((v) => Math.abs(v - 64) > 1).length <= 3, JSON.stringify(k));
  await link.unsubscribe();
  core = null;
}

try {
  const engines = process.env.ICAP_SIM_ENGINE ? [process.env.ICAP_SIM_ENGINE] : ['nemu', 'host'];
  for (const e of engines) await scenario(e);
} catch (e) {
  failed++;
  console.log('FAIL', e.stack || e);
}
pumping = false;
console.log(failed ? `${failed} failed` : 'all passed');
exitWhenIdle(failed ? 1 : 0);
