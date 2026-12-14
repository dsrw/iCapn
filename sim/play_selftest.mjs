// The firmware running a document, as the editor's Play does: boot with what
// an upload of dsl/examples/snapshot-groups.json stores (`rulesc upload`), press
// switches, and check the MIDI it sends (read from its RAM tap: core.takeMidi);
// then MIDI in (core.sendMidi) to a switch that follows it.
//   node play_selftest.mjs        (needs ../build/rulesc and icaptain-sim.uf2)
import { readFileSync, writeFileSync, mkdtempSync } from 'node:fs';
import { execFileSync } from 'node:child_process';
import { tmpdir } from 'node:os';
import { join, dirname } from 'node:path';
import { fileURLToPath } from 'node:url';
import { newCore } from './engine.mjs';
import { ST7789 } from './st7789.mjs';

const HERE = dirname(fileURLToPath(import.meta.url));
const ROOT = join(HERE, '..');
const out = join(mkdtempSync(join(tmpdir(), 'icap-play-')), 'doc');
execFileSync(join(ROOT, 'build/rulesc'), ['upload', join(ROOT, 'dsl/examples/snapshot-groups.json'), out]);
const core = newCore({
  uf2: readFileSync(join(HERE, 'icaptain-sim.uf2')),
  lcd: new ST7789(240, 240),
  store: { program: readFileSync(out + '.rules'), config: readFileSync(out + '.cfg') },
});
const run = (ms) => core.runFor({ untilNs: core.clock.nanos + ms * 1e6, maxWallMs: 60_000 });
const press = (i) => { core.switchDown(i); run(60); core.switchUp(i); run(200); return core.takeMidi(); };
const cc = (bytes) => { const m = {}; for (let k = 0; k + 2 < bytes.length; k += 3) if ((bytes[k] & 0xf0) === 0xb0) m[bytes[k + 1]] = bytes[k + 2]; return m; };

let failed = 0;
const check = (name, ok, extra = '') => { if (!ok) { failed++; console.log('FAIL', name, extra); } else console.log('ok  ', name); };

run(3000);
check('boots', !core.faulted, core.faulted || '');
core.takeMidi();
let m = cc(press(1));       // switch 2: the Chorus snapshot
check('chorus: drive and plexi on, delay and champ off', m[70] === 127 && m[51] === 127 && m[71] === 0 && m[50] === 0, JSON.stringify(m));
check('chorus leaves the reverb alone', !(72 in m));
m = cc(press(3));           // switch 4: reverb, by hand
check('reverb on', m[72] === 127, JSON.stringify(m));
m = cc(press(2));           // switch 3: next snapshot (verse)
check('next snapshot: verse', m[71] === 127 && m[70] === 0 && m[50] === 127 && !(72 in m), JSON.stringify(m));

// MIDI in (core.sendMidi): a standard switch whose light follows its CC.
const doc2 = join(dirname(out), 'midi-in.json');
writeFileSync(doc2, JSON.stringify({ icapn: 1, name: 'MIDI in',
  gear: { drive: { name: 'Drive', channel: 1, on_off: { cc: 20 } } },
  controls: [{ kind: 'switch', index: 1, name: 'Drive', on: { press: [{ op: 'toggle', gear: 'drive' }] },
    light: { when: { on: 'drive' }, lit: 12, unlit: 3 }, pedal: { feedback_mode: 'midi' } }] }));
execFileSync(join(ROOT, 'build/rulesc'), ['upload', doc2, out + '2']);
const core2 = newCore({ uf2: readFileSync(join(HERE, 'icaptain-sim.uf2')), lcd: { push() {} },
                        store: { config: readFileSync(out + '2.cfg') } });
const run2 = (ms) => core2.runFor({ untilNs: core2.clock.nanos + ms * 1e6, maxWallMs: 60_000 });
run2(1500);
const off = core2.getLeds()[0];
check('hears MIDI', core2.sendMidi([0xB0, 20, 127]));
run2(50);
const lit = core2.getLeds()[0];
core2.sendMidi([0xB0, 20, 0]);
run2(50);
check('a CC in lights the switch that follows it, and puts it out', lit !== off && core2.getLeds()[0] === off,
      `${off} -> ${lit} -> ${core2.getLeds()[0]}`);
console.log(failed ? `${failed} failed` : 'all passed');
process.exit(failed ? 1 : 0);
