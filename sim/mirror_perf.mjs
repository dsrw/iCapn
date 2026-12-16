// What mirror mode costs the pedal's core1 (MIRROR.md): the real uf2 on the
// emulator with two cores, the same scenario run twice, once with nobody
// asking for the stream and once with the editor's mirror attached, and the
// instructions core1 ran in each part compared (core1 parks between passes,
// so its instructions are its work). The stream's start (the preloads and the
// SYNC) is timed on its own.
//
//   node mirror_perf.mjs      (needs icaptain-sim.uf2, ../build/nemu.wasm, ../build/host.wasm, ../build/rulesc)

import { readFileSync, mkdtempSync } from 'node:fs';
import { execFileSync } from 'node:child_process';
import { tmpdir } from 'node:os';
import { join, dirname } from 'node:path';
import { fileURLToPath } from 'node:url';
import { newCore, hostModule } from './engine.mjs';
import { ST7789 } from './st7789.mjs';
import { MirrorView } from './mirror-view.mjs';

const HERE = dirname(fileURLToPath(import.meta.url));
const ROOT = join(HERE, '..');
const dir = mkdtempSync(join(tmpdir(), 'icap-perf-doc-'));
execFileSync(join(ROOT, 'build/rulesc'), ['upload', join(ROOT, 'dsl/examples/band-rig.json'), join(dir, 'doc')]);
const bandRig = { program: readFileSync(join(dir, 'doc.rules')), config: readFileSync(join(dir, 'doc.cfg')) };

async function measure(mirrored) {
  const core = newCore({ uf2: readFileSync(join(HERE, 'icaptain-sim.uf2')), lcd: new ST7789(240, 240), store: bandRig }, 'nemu');
  if (!core.coreInstrs || !core.dual) throw new Error('needs the emulator with two cores');
  const run = (ms) => {
    const until = core.clock.nanos + ms * 1e6;
    while (core.clock.nanos < until && !core.faulted) {
      core.runFor({ untilNs: Math.min(until, core.clock.nanos + 5e6), maxWallMs: 60_000 });
      core._readMidi();
    }
  };
  const settle = async (p) => { let done = false; p.then(() => (done = true), () => (done = true)); while (!done) { run(4); await null; } };
  const tap = (i) => { core.switchDown(i); run(60); core.switchUp(i); run(150); };
  const holdEnc = () => { core.encoderDown(); run(1300); core.encoderUp(); run(300); };
  const rows = [];
  const part = async (name, body) => {
    const [, c0] = core.coreInstrs();
    const t0 = core.clock.nanos;
    await body();
    const [, c1] = core.coreInstrs();
    rows.push({ name, instrs: c1 - c0, secs: (core.clock.nanos - t0) / 1e9 });
  };
  run(2000);
  for (let k = 0; k < 150; k++) { core.sendMidi([0xB0, k & 0x7f, 1]); run(15); }   // a full-ish log
  const view = new MirrorView({ host: hostModule(), board: '', clock: () => core.clock.nanos / 1e6 });
  await part('the stream starting (preloads, SYNC)', async () => {
    if (mirrored) await settle(view.attach(core.link, 0));
    run(1000);
  });
  await part('idle at home', async () => run(5000));
  await part('MIDI in, 50 a second', async () => { for (let k = 0; k < 250; k++) { core.sendMidi([0xB0 | (k % 3), k & 0x7f, 9]); run(20); } });
  await part('switches', async () => { for (let k = 0; k < 10; k++) tap(k % 4); });
  await part('menus', async () => { holdEnc(); for (let k = 0; k < 8; k++) { core.encoderTurn(1, 1); run(200); } holdEnc(); });
  if (mirrored && !view.up) throw new Error('the mirror never took the stream: ' + view.why);
  return rows;
}

const off = await measure(false);
const on = await measure(true);
console.log('core1 instructions: no editor -> mirror attached');
for (let i = 0; i < off.length; i++) {
  const a = off[i], b = on[i];
  const d = b.instrs - a.instrs;
  console.log(`${a.name.padEnd(38)} ${(a.instrs / 1e6).toFixed(2).padStart(7)} M -> ${(b.instrs / 1e6).toFixed(2).padStart(7)} M`
    + `  ${d >= 0 ? '+' : ''}${(100 * d / a.instrs).toFixed(1)}%  (${(d / b.secs / 1e3).toFixed(0)} K instr/s more: `
    + `${(100 * d / b.secs / 133e6).toFixed(2)}% of a 133 MHz core)`);
}
