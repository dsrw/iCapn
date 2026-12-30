// The pedal keeps its rig's live state across a power cycle (FIRMWARE-CHANGES 73,
// live_store.nim), end to end on the firmware: a rig with a toggle, a list and
// a knob (as `rulesc upload` stores it), booted: its start step, then its whole
// state, once (the knob where it starts). Then played on the pedal: the toggle on (switch 1), the list on
// (switch 2), the knob up 5 (holding switch 3, then switch 10). Past the 1 s the
// pedal waits after the last change, restarted with its flash as it is: the
// start step again, then the state as it was left, each message once; and it
// plays on from there (switch 1 turns the toggle off). On the emulator, with
// its flash written (`flashWrites`); the host engine keeps nothing across a
// restart (RAM), so there it's the boot alone.
//   node sim/live_state_selftest.mjs            both engines (the emulator, then the host engine)
//   ICAP_SIM_ENGINE=nemu node sim/live_state_selftest.mjs     one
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
const dir = mkdtempSync(join(tmpdir(), 'icap-live-'));
writeFileSync(join(dir, 'kept.json'), JSON.stringify({ icapn: 1, name: 'Kept',
  gear: { amp: { name: 'Amp', channel: 1,
                 toggles: [{ id: 'boost', cc: 20 }],
                 lists: [{ id: 'chan', send: { cc: 30 },
                           options: [{ id: 'clean', value: 0 }, { id: 'crunch', value: 64 }, { id: 'lead', value: 127 }] }],
                 knobs: [{ id: 'gain', name: 'Gain', cc: 40 }] } },
  start: [{ op: 'send', channel: 5, midi: [{ pc: 3 }] }],
  controls: [
    { kind: 'switch', index: 1, label: 'BST', on: { press: [{ op: 'toggle', gear: 'amp', part: 'boost' }] },
      light: { when: { on: 'amp', part: 'boost' }, color: 1 } },
    { kind: 'switch', index: 2, label: 'CH', on: { press: [{ op: 'next', gear: 'amp', part: 'chan' }] } },
    // (a switch's knobs to edit are those of gear it acts on, as the editor makes them:
    // the upload's playable drops the rest; turning the boost on leaves the state as played here)
    { kind: 'switch', index: 3, label: 'GAIN', on: { press: [{ op: 'turn', gear: 'amp', part: 'boost', on: true }] },
      edit_knobs: [{ gear: 'amp', part: 'gain' }] }] }));
execFileSync(join(ROOT, 'build/rulesc'), ['upload', join(dir, 'kept.json'), join(dir, 'kept')]);
const STORE = { program: readFileSync(join(dir, 'kept.rules')), config: readFileSync(join(dir, 'kept.cfg')) };

let failed = 0;
const check = (name, ok, extra = '') => { if (!ok) { failed++; console.log('FAIL', name, extra); } else console.log('ok  ', name); };
// The MIDI as messages (each a string), program changes two bytes, the rest three.
const msgs = (bytes) => {
  const r = [];
  for (let k = 0; k < bytes.length;) {
    const n = (bytes[k] & 0xf0) === 0xc0 || (bytes[k] & 0xf0) === 0xd0 ? 2 : 3;
    r.push(Array.from(bytes.slice(k, k + n)).join(' '));
    k += n;
  }
  return r;
};
const key = (m) => m.split(' ').slice(0, 2).join(' ');   // a CC's channel and number
const once = (ms) => new Set(ms.map(key)).size === ms.length;

function boot(engine, flash = null) {
  const c = newCore({ uf2: UF2, lcd: { push() {} }, flashWrites: engine === 'nemu', ...(flash ? {} : { store: STORE }) }, engine);
  if (flash) c._flash().set(flash);
  return c;
}

async function scenario(engine) {
  console.log(`-- ${engine}`);
  let core = boot(engine);
  let run = (ms) => core.runFor({ untilNs: core.clock.nanos + ms * 1e6, maxWallMs: 60_000 });
  const tap = (i) => { core.switchDown(i); run(60); core.switchUp(i); run(250); };

  run(3000);
  check('boots', !core.faulted, core.faulted || '');
  const first = msgs(core.takeMidi());
  const state0 = first.slice(1);
  check('at boot: the start step first, then the state (each toggle, list, knob), each once', first[0] === '196 3' &&
        state0.includes('176 20 0') && state0.includes('176 30 0') && state0.includes('176 40 64') && once(state0) &&
        !state0.includes('196 3'), JSON.stringify(first));
  run(2000);
  check('...and nothing after', core.takeMidi().length === 0);

  // Played: the boost on, the channel on to crunch, the gain up 5 from where it starts (64).
  tap(0);
  tap(1);
  core.switchDown(2); run(2300); core.switchUp(2); run(200);
  for (let k = 0; k < 5; k++) tap(9);
  tap(2);                                            // done editing
  const played = msgs(core.takeMidi());
  check('played: boost on, crunch, the gain to 69', played.includes('176 20 127') && played.includes('176 30 64') &&
        played.at(-1) === '176 40 69', JSON.stringify(played));
  if (engine !== 'nemu') return;

  // 1 s after the last change it's kept; restarted with the flash as it is.
  run(6000);
  const flash = core._flash().slice();
  core = boot(engine, flash);
  run(3000);
  check('restarted: boots', !core.faulted, core.faulted || '');
  const again = msgs(core.takeMidi());
  const state1 = again.slice(1);
  check('restarted: the start step first, then the state as it was left, each once', again[0] === '196 3' &&
        state1.includes('176 20 127') && state1.includes('176 30 64') && state1.includes('176 40 69') && once(state1),
        JSON.stringify(again));
  check('...the same messages as at first, no others',
        state1.map(key).sort().join() === state0.map(key).sort().join(),
        JSON.stringify({ state0, state1 }));
  run(2000);
  check('...and nothing after', core.takeMidi().length === 0);
  tap(0);
  check('it plays on from there: switch 1 turns the boost off', msgs(core.takeMidi()).includes('176 20 0'));
  core.switchDown(2); run(2300); core.switchUp(2); run(200);
  tap(9);
  tap(2);
  check('...the gain steps on from 69', msgs(core.takeMidi()).includes('176 40 70'));
}

try {
  const engines = process.env.ICAP_SIM_ENGINE ? [process.env.ICAP_SIM_ENGINE] : ['nemu', 'host'];
  for (const e of engines) await scenario(e);
} catch (e) {
  failed++;
  console.log('FAIL', e.stack);
}
console.log(failed ? `${failed} failed` : 'all passed');
exitWhenIdle(failed ? 1 : 0);
