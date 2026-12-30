// Pages on the pedal (UNIFIED-CONFIG.md, "Pages"), end to end with no hardware:
// the editor's Pedal (web/editor/app/pedal.js) over a fake Web MIDI cable to a
// simulated pedal, the rigs made by the editor's own code (connect_bridge.nim).
// A rig whose paged switches are all standard goes up with no program; its
// switches change pages (Next page, Go to page) and so does the encoder; each
// page's switches keep their own on/off; the stream says the page; a page added
// in the pedal's menus (Setup > Rig > Pages > Add page) reads back into the
// editor and goes back the same (the same rig, still no program); kept with
// Save rig and loaded again with Load rig, its pages come with it. Then an
// exclusive group: a switch turned on turns the others in it off.
//   node sim/pages_selftest.mjs            both engines (the emulator, then the host engine)
//   ICAP_SIM_ENGINE=host node sim/pages_selftest.mjs     one
// Needs nim, icaptain-sim.uf2, ../build/nemu.wasm and ../build/host.wasm (web/build.sh).
import { readFileSync, mkdirSync } from 'node:fs';
import { execFileSync } from 'node:child_process';
import { createRequire } from 'node:module';
import { join, dirname } from 'node:path';
import { fileURLToPath } from 'node:url';
import * as IcapLink from './pedal-link.mjs';
import { newCore } from './engine.mjs';
import { exitWhenIdle } from './exit-when-idle.mjs';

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
  fromPedal: (blob) => JSON.parse(globalThis.icapConnect.fromPedal(JSON.stringify(Array.from(blob)))),
};
const Pedal = require('../web/editor/app/pedal.js');
const UF2 = readFileSync(join(HERE, 'icaptain-sim.uf2'));

let failed = 0;
const check = (name, ok, extra = '') => { if (!ok) { failed++; console.log('FAIL', name, extra); } else console.log('ok  ', name); };

// ---- a fake cable (as saved_rigs_selftest.mjs's) -----------------------------------------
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
let core = null, pumping = true;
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
async function click(p) { await p.link.push(true); await wait(60); await p.link.push(false); await wait(200); }
async function turn(p, n) { if (n) { await p.link.turn(n); await wait(200); } }
async function toRig(p) { await p.link.hold(); await wait(300); await click(p); }   // home > Setup > Rig (on Controls)
async function press(i) {
  // A footswitch pressed and let go: the MIDI it sent.
  core.takeMidi();
  core.switchDown(i); await wait(80); core.switchUp(i); await wait(150);
  return core.takeMidi();
}
const dark = (i) => core.getLeds()[i] === '#000000';
const same = (a, b) => a.length === b.length && a.every((x, i) => x === b[i]);

// The rig: switch 1 its own on each page (Drive on Main, Delay on Effects,
// nothing on Keys), switch 2 the same on every page, 9 goes to Effects (lit
// there), 10 the next page, the encoder steps them. As the editor has it: the
// gear named as the pedal's records name it, so the records say it all.
const RIG = {
  icapn: 1, name: 'Paged', editor: { id: 'rig-paged' },
  gear: { drv: { name: 'DRV', channel: 1, toggles: [{ id: 'on', cc: 20 }] },
          dly: { name: 'DLY', channel: 1, toggles: [{ id: 'on', cc: 21 }], follows: true },
          rev: { name: 'REV', channel: 2, toggles: [{ id: 'on', cc: 22 }] } },
  pages: [{ id: 'main', name: 'Main' }, { id: 'fx', name: 'Effects' }, { id: 'keys', name: 'Keys' }],
  controls: [
    { kind: 'switch', index: 1, page: 'main', label: 'DRV', on: { press: [{ op: 'toggle', gear: 'drv', part: 'on' }] },
      light: { when: { on: 'drv', part: 'on' }, color: 2 } },
    { kind: 'switch', index: 1, page: 'fx', label: 'DLY', on: { press: [{ op: 'toggle', gear: 'dly', part: 'on' }] },
      light: { when: { on: 'dly', part: 'on' }, color: 3 } },
    { kind: 'switch', index: 2, label: 'REV', on: { press: [{ op: 'toggle', gear: 'rev', part: 'on' }] },
      light: { when: { on: 'rev', part: 'on' }, color: 4 } },
    { kind: 'switch', index: 9, label: 'FX', on: { press: [{ op: 'pick', gear: 'pedal', part: 'page', option: 'fx' }] },
      light: { when: { eq: [{ option: 'pedal', part: 'page' }, 'fx'] }, color: 5, off: 'off' } },
    { kind: 'switch', index: 10, label: 'PAGE', on: { press: [{ op: 'next', gear: 'pedal', part: 'page' }] }, light: 8 },
    { kind: 'encoder', turn: 'page' }],
};

async function scenario(engine) {
  console.log(`-- ${engine}`);
  core = newCore({ uf2: UF2, lcd: { push() {} }, flashWrites: engine === 'nemu' }, engine);
  core.runFor({ untilNs: 3000e6, maxWallMs: 60_000 });
  let p = await connect();
  check('connected', p.connected, JSON.stringify(p.info?.firmware));

  const up = C.upload(RIG);
  check('an all-standard paged rig: no program, every switch the pedal\'s own', !up.error && up.program.length === 0 &&
        up.advanced.length === 0, JSON.stringify({ error: up.error, program: up.program.length, advanced: up.advanced }));
  const r = await p.upload({ program: Uint8Array.from(up.program), config: up.config });
  check('...uploaded: the pedal plays it', r.ok && p.info.rig.fingerprint === up.fingerprint && !p.info.rules?.length,
        JSON.stringify({ r, rig: p.info.rig }));
  const pages = [], knobEdits = [];
  p.link.subscribe((e) => {
    if (e.type === 'page') pages.push(e.page);
    if (e.type === 'knobEdit') knobEdits.push(e.switch);
  });
  await wait(800);                                   // (the rig's state, sent once it's in)

  let m = await press(0);
  check('switch 1 on Main: Drive on', same(m, [0xb0, 20, 127]), JSON.stringify(m));
  check('switch 9 dark off its page', dark(8), core.getLeds()[8]);
  m = await press(9);
  check('switch 10: the next page (Effects), sending nothing; the stream says so', m.length === 0 && pages.at(-1) === 1, JSON.stringify({ m, pages }));
  check('...switch 9 lit on it', !dark(8), core.getLeds()[8]);
  m = await press(0);
  check('switch 1 on Effects: Delay on', same(m, [0xb0, 21, 127]), JSON.stringify(m));
  m = await press(1);
  check('switch 2 the same on every page: Reverb', same(m, [0xb1, 22, 127]), JSON.stringify(m));
  await turn(p, 1);
  check('the encoder: Keys', pages.at(-1) === 2, JSON.stringify(pages));
  m = await press(0);
  check('switch 1 on Keys: nothing', m.length === 0, JSON.stringify(m));
  await turn(p, 1);
  check('...and it stops at the last page', pages.at(-1) === 2, JSON.stringify(pages));
  await turn(p, -2);
  check('back to Main', pages.at(-1) === 0, JSON.stringify(pages));
  m = await press(0);
  check('switch 1 kept Drive on while away: now off', same(m, [0xb0, 20, 0]), JSON.stringify(m));
  core.sendMidi([0xb0, 21, 0]); await wait(100);            // the delay says it's off (follows)
  m = await press(8);
  check('switch 9: Effects', m.length === 0 && pages.at(-1) === 1, JSON.stringify(pages));
  m = await press(0);
  check('the delay\'s word reached its page while away: on again', same(m, [0xb0, 21, 127]), JSON.stringify(m));

  // The pedal's menus: Setup > Rig > Pages > Add page.
  await wait(3000);                                  // (the menus are free: no touch in the last 2.5 s)
  await toRig(p);
  await turn(p, 1);                                  // Controls, then Pages
  await click(p);                                    // Main, Effects, Keys, Add page
  await turn(p, 3);
  await click(p);                                    // Add page: Page 4
  await wait(3000);                                  // (saved, and the editor told)
  let back = C.fromPedal((await p.readRig()).config);
  check('Add page in its menus: the editor reads four pages', back.doc?.pages?.length === 4 &&
        back.doc.pages[3].name === 'Page 4', JSON.stringify(back.doc?.pages));
  const info = await p.link.readInfo();
  const again = C.upload(back.doc);
  check('...and sends it back the same: no program, the same rig', !again.error && again.program.length === 0 &&
        again.fingerprint === info.rig.fingerprint, JSON.stringify({ e: again.error, prog: again.program.length, fp: [again.fingerprint, info.rig.fingerprint] }));
  check('...switch 1 still its own on Main and Effects', back.doc.controls.filter((c) => c.kind === 'switch' && c.index === 1)
        .map((c) => c.page).join() === 'main,fx', JSON.stringify(back.doc.controls.filter((c) => c.index === 1)));
  await p.link.hold(); await wait(300);              // (home)

  // Kept with Save rig, another rig played, then Load rig: the pages come back.
  await wait(3000);
  await toRig(p);
  await turn(p, -2);                                 // Save rig
  await click(p);
  await wait(800);
  const list = await p.link.savedRigs();
  check('Save rig: kept', list.rigs.some((x) => x.name === 'Paged'), JSON.stringify(list));
  const flat = C.upload({ icapn: 1, name: 'Flat', editor: { id: 'rig-flat' }, gear: {}, controls: [] });
  await p.upload({ program: Uint8Array.from(flat.program), config: flat.config });
  await wait(800);
  const n = pages.length;
  m = await press(9);
  check('another rig: no pages', pages.length === n || pages.at(-1) === null, JSON.stringify(pages.slice(n)));
  await wait(3000);
  await toRig(p);
  await turn(p, -1);                                 // Load rig
  await click(p);                                    // on the first saved rig: Paged
  await click(p);                                    // Load, Delete
  await click(p);                                    // Load this rig?
  await turn(p, -1);                                // (No is chosen first)
  await click(p);                                    // Yes
  await wait(1000);
  back = C.fromPedal((await p.readRig()).config);
  check('Load rig: its four pages again', back.doc?.pages?.length === 4, JSON.stringify(back.doc?.pages));
  check('...on the page it was left on (Effects: the pedal keeps each rig\'s state)', pages.at(-1) === 1,
        JSON.stringify(pages.slice(-3)));
  m = await press(0);
  check('...and they work: switch 1 on Effects', same(m, [0xb0, 21, 127]) || same(m, [0xb0, 21, 0]),
        JSON.stringify({ m, pages: pages.slice(-3) }));

  // Exclusive groups (UNIFIED-CONFIG.md, "Exclusive groups"): switches 1-3 turning the
  // toggles of a group one at a time, the pedal's Group 1.
  const amp = (i, cc) => ({ kind: 'switch', index: i, label: 'AMP' + i,
    on: { press: [{ op: 'toggle', gear: 'amp' + i, part: 'on' }] }, light: { when: { on: 'amp' + i, part: 'on' }, color: 2 + i } });
  const grouped = { icapn: 1, name: 'Amps', editor: { id: 'rig-amps' }, gear: {}, controls: [amp(1), amp(2), amp(3)],
    groups: { amps: { name: 'Amps', exclusive: 1, sets: { amp1: { on: false }, amp2: { on: false }, amp3: { on: false } } } } };
  for (let i = 1; i <= 3; i++) grouped.gear['amp' + i] = { name: 'AMP' + i, channel: 1, toggles: [{ id: 'on', cc: 40 + i }] };
  const ug = C.upload(grouped);
  check('an exclusive group: the pedal\'s own switches', !ug.error && ug.advanced.length === 0, JSON.stringify(ug.error));
  await p.upload({ program: Uint8Array.from(ug.program), config: ug.config });
  await wait(800);
  m = await press(0);
  check('switch 1 on', same(m, [0xb0, 41, 127]), JSON.stringify(m));
  m = await press(1);
  check('switch 2 on: switch 1 off first, its light off', same(m, [0xb0, 41, 0, 0xb0, 42, 127]) && core.getLeds()[0] !== core.getLeds()[1],
        JSON.stringify({ m, leds: core.getLeds().slice(0, 3) }));
  m = await press(1);
  check('switch 2 off: nothing else', same(m, [0xb0, 42, 0]), JSON.stringify(m));

  // Editing a switch's knobs ends when the pedal goes to another page: switch 3
  // edits the delay's knobs on Main, and turns the drive on and off on Effects.
  const knobbed = JSON.parse(JSON.stringify(RIG));
  knobbed.name = 'Knobs'; knobbed.editor = { id: 'rig-knobs' };
  knobbed.gear.dly.knobs = [{ id: 'mix', name: 'Mix', cc: 30 }, { id: 'time', name: 'Time', cc: 31 }];
  knobbed.controls.push(
    { kind: 'switch', index: 3, page: 'main', label: 'DLY', on: { press: [{ op: 'toggle', gear: 'dly', part: 'on' }] },
      edit_knobs: [{ gear: 'dly', part: 'mix' }, { gear: 'dly', part: 'time' }] },
    { kind: 'switch', index: 3, page: 'fx', label: 'DRV', on: { press: [{ op: 'toggle', gear: 'drv', part: 'on' }] } });
  const uk = C.upload(knobbed);
  check('a rig with knobs to edit on a page: footswitch 3 advanced', !uk.error && uk.advanced.includes('footswitch 3'),
        JSON.stringify({ e: uk.error, advanced: uk.advanced }));
  await p.upload({ program: Uint8Array.from(uk.program), config: uk.config });
  await wait(800);
  await p.link.setPage(0); await wait(200);
  core.switchDown(2); await wait(2300); core.switchUp(2); await wait(200);   // (a 2 s hold)
  check('held on Main: switch 3 edits its knobs', knobEdits.at(-1) === 2, JSON.stringify(knobEdits));
  await p.link.setPage(1); await wait(200);
  check('...the editor\'s page tab to Effects: the editing ends', pages.at(-1) === 1 && knobEdits.at(-1) === null,
        JSON.stringify({ pages: pages.slice(-2), knobEdits }));
  m = await press(2);
  check('...and switch 3 is Effects\' own: the drive', m.length === 3 && m[0] === 0xb0 && m[1] === 20, JSON.stringify(m));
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
