// The two engines side by side: boot the same document on the emulator (the
// firmware's uf2) and on the host engine (its code built to wasm), drive both
// the same way, and compare what they show and light. Writes a PNG per step
// (emulator left, host right) and reports the pixels that differ, then times a
// boot and a minute of idle on each.
//
//   node host/compare.mjs [outDir] [doc.json]
//     (needs ../build/rulesc, ../build/nemu.wasm, ../build/host.wasm, icaptain-sim.uf2)
// ICAP_SIM_DUAL picks the emulator's cores as for the other tools (default two).

import { readFileSync, writeFileSync, mkdtempSync, mkdirSync } from 'node:fs';
import { execFileSync } from 'node:child_process';
import { tmpdir } from 'node:os';
import { join, dirname, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';
import { newCore } from '../engine.mjs';
import { ST7789 } from '../st7789.mjs';

const HERE = dirname(fileURLToPath(import.meta.url));
const SIM = join(HERE, '..'), ROOT = join(SIM, '..');
const outDir = resolve(process.argv[2] ?? mkdtempSync(join(tmpdir(), 'icap-compare-')));
const docPath = resolve(process.argv[3] ?? join(ROOT, 'dsl/examples/band-rig.json'));
mkdirSync(outDir, { recursive: true });

const base = join(mkdtempSync(join(tmpdir(), 'icap-compare-doc-')), 'doc');
execFileSync(join(ROOT, 'build/rulesc'), ['upload', docPath, base]);
const store = { program: readFileSync(base + '.rules'), config: readFileSync(base + '.cfg') };
const uf2 = readFileSync(join(SIM, 'icaptain-sim.uf2'));

function make(engine) {
  const lcd = new ST7789(240, 240);
  const t0 = performance.now();
  const core = newCore({ uf2, lcd, store }, engine);
  // Boot as the editor's Play does (bootFast): past 1.5 s, then 200 ms with
  // nothing drawn.
  core.runFor({ maxWallMs: 30_000, stop: () => core.clock.nanos >= 1500e6 && core.clock.nanos - core.lastSpiNs >= 200e6 });
  return { engine, core, lcd, bootWallMs: performance.now() - t0, bootEmuMs: core.clock.nanos / 1e6 };
}
const run = (p, ms) => p.core.runFor({ untilNs: p.core.clock.nanos + ms * 1e6, maxWallMs: 60_000 });

const sides = [make('nemu'), make('host')];
const steps = [];
function snap(name) {
  const [a, b] = sides.map((p) => p.lcd.fb);
  const both = new ST7789(240 * 2 + 10, 240);
  both.fb.fill(255);
  for (let y = 0; y < 240; y++) {
    both.fb.set(a.subarray(y * 960, (y + 1) * 960), y * both.w * 4);
    both.fb.set(b.subarray(y * 960, (y + 1) * 960), (y * both.w + 250) * 4);
  }
  let diff = 0, box = null;
  for (let i = 0; i < 240 * 240; i++) {
    if (a[i * 4] !== b[i * 4] || a[i * 4 + 1] !== b[i * 4 + 1] || a[i * 4 + 2] !== b[i * 4 + 2]) {
      diff++;
      const x = i % 240, y = Math.floor(i / 240);
      box = box ? [Math.min(box[0], x), Math.min(box[1], y), Math.max(box[2], x), Math.max(box[3], y)] : [x, y, x, y];
    }
  }
  const file = join(outDir, `host-${name}.png`);
  writeFileSync(file, both.toPNG());
  const leds = sides.map((p) => p.core.getLeds().join(' '));
  steps.push({ step: name, file, differentPixels: diff, diffBox: box, sameLeds: leds[0] === leds[1],
               ...(leds[0] === leds[1] ? {} : { leds }) });
}

// The home screen, once the battery probe has run (it takes ~4 s).
for (const p of sides) run(p, 5000);
snap('home');
// A status change: switch 6 applies a group (band-rig: "VRS", the verse).
for (const p of sides) { p.core.switchDown(5); run(p, 60); p.core.switchUp(5); run(p, 500); }
snap('status');
// The setup menu: hold the knob.
for (const p of sides) { p.core.holdEncoder(1600); run(p, 2500); }
snap('setup');

// A minute of idle (back on the home screen first).
for (const p of sides) { p.core.holdEncoder(1600); run(p, 2500); }
snap('home-again');
const idle = sides.map((p) => {
  const t = performance.now();
  run(p, 60_000);
  return performance.now() - t;
});

console.log(JSON.stringify({
  outDir, doc: docPath,
  steps,
  timing: sides.map((p, k) => ({
    engine: p.engine + (p.engine === 'nemu' ? (p.core.dual ? ' (two cores)' : ' (one core)') : ''),
    bootWallMs: Math.round(p.bootWallMs), bootEmuMs: Math.round(p.bootEmuMs),
    idleMinuteWallMs: Math.round(idle[k]),
    faulted: p.core.faulted,
  })),
}, null, 2));
