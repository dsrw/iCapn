// Saved rigs, end to end with no hardware (SYSEX.md, "Saved rigs";
// FIRMWARE-CHANGES 59): the editor's Pedal (web/editor/app/pedal.js) over a
// fake Web MIDI cable to a simulated pedal, the rigs made by the editor's own
// code (connect_bridge.nim, as connect_selftest.mjs). A rig uploaded, then
// kept with the pedal's own menus (Setup > Rig > Save rig, driven with its
// encoder over INPUT); another kept from the editor (target 5); both listed
// (RIGS) and read back (READ 5 and its serial: deflated, as kept) as they went;
// one loaded with the pedal's menus (Load rig > it > Load > Yes): the pedal
// plays it, in step with the editor (its id, the version it was saved at, not
// edited); one deleted (CLEAR 5 and its serial). On the emulator, with its flash
// written (`flashWrites`), they're still there after a restart.
//   node sim/saved_rigs_selftest.mjs            both engines (the emulator, then the host engine)
//   ICAP_SIM_ENGINE=host node sim/saved_rigs_selftest.mjs     one
// Needs nim, icaptain-sim.uf2, ../build/nemu.wasm and ../build/host.wasm (web/build.sh).
import { readFileSync, mkdirSync } from 'node:fs';
import { execFileSync } from 'node:child_process';
import { createRequire } from 'node:module';
import { join, dirname } from 'node:path';
import { fileURLToPath } from 'node:url';
import * as IcapLink from './pedal-link.mjs';
import { newCore } from './engine.mjs';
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
  fromPedal: (blob) => JSON.parse(globalThis.icapConnect.fromPedal(JSON.stringify(Array.from(blob)))),
};
const Pedal = require('../web/editor/app/pedal.js');
const UF2 = readFileSync(join(HERE, 'icaptain-sim.uf2'));

const timers = watchTimers();
let failed = 0;
const check = (name, ok, extra = '') => { if (!ok) { failed++; console.log('FAIL', name, extra); } else console.log('ok  ', name); };

// ---- a fake cable (as connect_selftest.mjs's) ------------------------------------------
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

// ---- the pedal, run between awaits ------------------------------------------------------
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

function boot(engine, flash = null, flashLog2 = 21) {
  const c = newCore({ uf2: UF2, lcd: { push() {} }, flashWrites: engine === 'nemu', flashLog2 }, engine);
  if (flash) c._flash().set(flash);
  c.runFor({ untilNs: 3000e6, maxWallMs: 60_000 });
  return c;
}
async function connect() {
  const access = fakeAccess();
  plugIn(access, core);
  return Pedal.connect({ env: envFor(access), IcapLink, leaseS: 0, timeoutMs: 20_000 });
}

// The pedal's own menus, driven with its encoder (INPUT): a click is a push
// down and up; `hold` what holding it does (home: Setup, on Rig).
async function click(p) { await p.link.push(true); await wait(60); await p.link.push(false); await wait(200); }
async function turn(p, n) { if (n) { await p.link.turn(n); await wait(200); } }
async function toRig(p) { await p.link.hold(); await wait(300); await click(p); }   // home > Setup > Rig (on Controls)

const doc = (name, id, example) => {
  const d = JSON.parse(readFileSync(join(ROOT, `dsl/examples/${example}.json`), 'utf8'));
  d.name = name;
  d.editor = { id };
  return d;
};
const same = (a, b) => a.length === b.length && a.every((x, i) => x === b[i]);
const byName = (a, b) => a.name.toLowerCase().localeCompare(b.name.toLowerCase());

async function scenario(engine) {
  console.log(`-- ${engine}`);
  core = boot(engine);
  let p = await connect();
  check('connected: it keeps rigs, none yet', p.connected && p.info.savedRigs && p.info.protocol >= 14,
        JSON.stringify(p.info.firmware));
  let list = await p.link.savedRigs();
  check('RIGS: none, its store (162 sectors of 4 KB on 2 MB) all free', list.count === 0 && list.total === 162 * 4096 &&
        list.free === list.total && list.rigs.length === 0, JSON.stringify(list));

  // A rig from the editor, then Save rig in the pedal's menus.
  const band = doc('Band', 'rig-band', 'snapshot-groups');
  const upBand = C.upload(band);
  const r = await p.upload({ program: Uint8Array.from(upBand.program), config: upBand.config });
  check('a rig uploaded', r.ok && p.info.rig.id === 'rig-band' && p.info.rig.fingerprint === upBand.fingerprint, JSON.stringify(p.info.rig));
  await wait(3000);                                  // (the menus are free: no touch in the last 2.5 s)
  await toRig(p);
  await turn(p, -2);                                 // up from Controls: Load rig, then Save rig
  await click(p);                                    // a new name: kept at once
  await wait(600);
  list = await p.link.savedRigs();
  const kept = list.rigs.find((x) => x.name === 'Band');
  check('Save rig, in its menus: kept under its name, which rig it is, in step', list.rigs.length === 1 && !!kept &&
        kept.id === 'rig-band' && kept.fingerprint === upBand.fingerprint && kept.version === upBand.fingerprint &&
        !kept.edited && list.free < list.total && kept.serial > 0, JSON.stringify(list));
  const freeOne = list.free;
  let back = await p.link.readSavedRig(kept.serial);
  check('READ 5 and its serial: its config (which rig) and its program', same(Array.from(back.program), upBand.program) &&
        C.fromPedal(back.config).doc?.editor?.id === 'rig-band', JSON.stringify({ prog: back.program.length, want: upBand.program.length }));

  // Another, kept from the editor (target 5): not played, kept.
  const solo = doc('Solo set', 'rig-solo', 'band-rig');
  const upSolo = C.upload(solo);
  const serial = await p.link.saveRig({ config: Uint8Array.from(upSolo.config), program: Uint8Array.from(upSolo.program) });
  list = await p.link.savedRigs();
  const s2 = list.rigs.find((x) => x.name === 'Solo set');
  check('kept from the editor (target 5, deflated): its serial, listed, in step; the pedal still plays its rig', !!s2 && s2.serial === serial &&
        s2.id === 'rig-solo' && s2.fingerprint === upSolo.fingerprint && s2.version === upSolo.fingerprint && !s2.edited &&
        (await p.link.readInfo()).rig.id === 'rig-band', JSON.stringify(list));
  back = await p.link.readSavedRig(serial);
  check('...read back as it went', same(Array.from(back.config), upSolo.config) && same(Array.from(back.program), upSolo.program));
  const again = await p.link.saveRig({ config: Uint8Array.from(upSolo.config), program: Uint8Array.from(upSolo.program) });
  list = await p.link.savedRigs();
  check('...again: the one of its name replaced (a new serial)', list.rigs.length === 2 &&
        list.rigs.filter((x) => x.name === 'Solo set').length === 1 && again > serial &&
        list.rigs.find((x) => x.name === 'Solo set').serial === again, JSON.stringify(list));
  check('...the old one gone: READ of its serial, NAK 8', await p.link.readSavedRig(serial).then(() => false, (e) => e.code === 8));

  // Load rig in its menus: Solo set (the list by name), Load, Yes.
  const order = [...list.rigs].sort(byName);
  const k = order.findIndex((x) => x.name === 'Solo set');
  const events = [];
  p.link.subscribe((e) => { if (e.type === 'config') events.push(e); });
  await wait(3000);
  await toRig(p);
  await turn(p, -1);                                 // Load rig
  await click(p);
  await turn(p, k);
  await click(p);                                    // Solo set: Load, Delete
  await click(p);                                    // Load: "Load this rig?"
  await turn(p, -1);                                // (No is chosen first)
  await click(p);                                    // Yes
  await until(() => events.length > 0, 3000);
  const info = await p.link.readInfo();
  check('Load rig, in its menus: it plays that rig, in step with the editor (its id, its version, not edited)',
        info.rig.id === 'rig-solo' && info.rig.fingerprint === upSolo.fingerprint && info.rig.version === upSolo.fingerprint &&
        !info.rig.edited && events.some((e) => e.rig && e.fingerprint === upSolo.fingerprint), JSON.stringify({ rig: info.rig, events }));
  const now = await p.readRig();
  check('...its program with it', same(Array.from(now.program), upSolo.program) && info.rules.length === upSolo.program.length,
        JSON.stringify({ got: now.program.length, want: upSolo.program.length }));

  // Deleted from the editor (CLEAR 5 and its serial); a serial with nothing: NAK 8.
  const freeTwo = list.free;
  await p.link.deleteSavedRig(kept.serial);
  list = await p.link.savedRigs();
  check('CLEAR 5 and its serial: deleted', list.rigs.length === 1 && list.rigs[0].name === 'Solo set' &&
        list.free === freeTwo + (list.total - freeOne), JSON.stringify(list));
  check('...nothing there: NAK 8', await p.link.readSavedRig(kept.serial).then(() => false, (e) => e.code === 8) &&
        await p.link.deleteSavedRig(kept.serial).then(() => false, (e) => e.code === 8));

  // The rig it plays keeps its saved copy up to date when another takes its place
  // (FIRMWARE-CHANGES 110): from its own menus (Load rig, New rig) and from an editor.
  const other = doc('Other', 'rig-other', 'loop-modes');
  const upOther = C.upload(other);
  await p.link.saveRig({ config: Uint8Array.from(upOther.config), program: Uint8Array.from(upOther.program) });
  const copy = async (id) => (await p.link.savedRigs()).rigs.filter((x) => x.id === id);
  async function editOnPedal() {                     // Rig > Footswitches, toggled in its menus
    events.length = 0;
    await wait(3000);
    await toRig(p);
    await turn(p, 5);
    await click(p);
    await until(() => events.some((e) => e.rig), 3000);
    await p.link.hold(); await wait(300); await p.link.hold(); await wait(300);   // (back home)
    await wait(1000);                                // (settled: what it plays now)
    return { ...(await p.link.readInfo()).rig };     // (a copy: the link's is updated in place)
  }
  async function loadInMenus(name) {
    const names = (await p.link.savedRigs()).rigs.map((x) => x.name).sort((a, b) => a.toLowerCase().localeCompare(b.toLowerCase()));
    await wait(3000);
    await toRig(p);
    await turn(p, -1);                               // Load rig
    await click(p);
    await turn(p, names.indexOf(name));
    await click(p);                                  // the rig: Load, Delete
    await click(p);                                  // Load: "Load this rig?"
    await turn(p, -1);                               // (No is chosen first)
    events.length = 0;
    await click(p);                                  // Yes
    await until(() => events.some((e) => e.rig), 3000);
    return { ...(await p.link.readInfo()).rig };
  }
  const soloEdited = await editOnPedal();
  check('an edit in its menus: the rig it plays is edited, its copy not yet', soloEdited.id === 'rig-solo' && soloEdited.edited &&
        (await copy('rig-solo'))[0].fingerprint === upSolo.fingerprint, JSON.stringify(soloEdited));
  let now2 = await loadInMenus('Other');
  let solo2 = await copy('rig-solo');
  check('Load rig in its menus: the rig it played saved first, as edited (one copy)', now2.id === 'rig-other' && solo2.length === 1 &&
        solo2[0].fingerprint === soloEdited.fingerprint && solo2[0].edited, JSON.stringify({ now2, solo2, soloEdited }));
  const otherEdited = await editOnPedal();
  const before = (await p.link.savedRigs()).rigs.length;
  await wait(3000);
  await toRig(p);
  await turn(p, -3);                                 // New rig (Load rig, Save rig, then it)
  await click(p);                                    // "Start a new rig?"
  await turn(p, -1);
  events.length = 0;
  await click(p);                                    // Yes
  await until(() => events.some((e) => e.rig), 3000);
  const fresh = { ...(await p.link.readInfo()).rig };
  const other2 = await copy('rig-other');
  check('New rig in its menus: the rig it played saved first', other2.length === 1 && other2[0].fingerprint === otherEdited.fingerprint &&
        (await p.link.savedRigs()).rigs.length === before, JSON.stringify(other2));
  check('...the new one a rig of its own: a new id, never synced', /^[0-9a-f]{16}$/.test(fresh.id) && fresh.version === '00000000' &&
        !fresh.edited, JSON.stringify(fresh));
  now2 = await loadInMenus('Other');
  check('...it had no copy: none made (Load rig from it saves nothing)', now2.id === 'rig-other' &&
        (await p.link.savedRigs()).rigs.length === before && !(await p.link.savedRigs()).rigs.some((x) => x.id === fresh.id));
  const otherAgain = await editOnPedal();
  await wait(3000);
  const up2 = await p.upload({ program: Uint8Array.from(upSolo.program), config: upSolo.config });
  const other3 = await copy('rig-other');
  check('an editor\'s rig of another id: the one it played saved first', up2.ok && p.info.rig.id === 'rig-solo' && other3.length === 1 &&
        other3[0].fingerprint === otherAgain.fingerprint && other3[0].edited, JSON.stringify({ up2: up2.ok, other3, otherAgain }));
  await p.link.deleteSavedRig(other3[0].serial);
  list = await p.link.savedRigs();

  if (engine === 'nemu') {
    // Restarted (its flash as it is): still there.
    const flash = core._flash().slice();
    await p.close();
    core = boot(engine, flash);
    p = await connect();
    list = await p.link.savedRigs();
    check('restarted: still kept, and it plays the rig it loaded', list.rigs.length === 1 && list.rigs[0].name === 'Solo set' &&
          p.info.rig.id === 'rig-solo', JSON.stringify({ list, rig: p.info.rig }));
  }
  if (engine === 'nemu') {
    // On a bigger chip (its JEDEC ID says 8 MB, as the STD10's board does): rigs
    // past 2 MB too, the top first; the rig kept below 2 MB still there.
    const flash = core._flash().slice();
    await p.close();
    core = boot(engine, flash, 23);
    p = await connect();
    list = await p.link.savedRigs();
    const before = list.free;
    check('an 8 MB chip: its store is 2 MB to the end too', list.total === (162 + 1536) * 4096 && list.rigs.length === 1,
          JSON.stringify({ total: list.total, free: list.free }));
    const top = await p.link.saveRig({ config: Uint8Array.from(upBand.config), program: Uint8Array.from(upBand.program) });
    const f = core._flash();
    const at = 8 * 1024 * 1024 - 4096;
    const magic = String.fromCharCode(...f.slice(at, at + 4));
    list = await p.link.savedRigs();
    check('...a rig saved there goes in its top sector', top > 0 && magic === 'ICR2' && list.free < before && list.rigs.length === 2,
          JSON.stringify({ magic, free: list.free }));
  }
  await p.close();
  const t = timers.pending();
  check('let go: nothing left running', t.length === 0, JSON.stringify(t));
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
