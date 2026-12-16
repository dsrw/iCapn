// Emulator speed benchmark + determinism trace: boots sim/icaptain-sim.uf2 and
// plays a fixed session scripted in EMULATED time, timing three phases and
// hashing everything the firmware puts out, so two builds of the emulator
// (rp2040js versions, the Nim emulator) can be compared
// for speed and for bit-identical behaviour.
//
//   node emu_bench.mjs [--uf2 path] [--json] [--reps n] [--nemu [path]] [--dual [quantum]]
//
// --nemu runs the Nim emulator (nemu/, built by nemu/build.sh) instead of
// rp2040js; path defaults to ../build/nemu.wasm.
// --dual (or ICAP_SIM_DUAL=1; the Nim emulator only) emulates the second core
// too, so the firmware runs dual-core as on silicon; `quantum` is the cores'
// turn in cycles. Single-core by default here: the mode that must match
// rp2040js's hashes.
//
// Phases:
//   boot  power-on to the first full UI frame (1.5 frames of pixels, as the
//         headless driver's boot does)
//   busy  switch presses, encoder turns, a hold into Setup and back: screen
//         rebuilds and redraws
//   idle  10 s of emulated time with no input (the core parked in WFI between
//         main-loop passes)
//   busy2 the busy session again, after idle (a warmed-up emulator)
// Trace: every SPI byte (with its DC level and emulated timestamp), every WS2812
// word, the MIDI ring, the final framebuffer, instruction count and core
// registers, folded into FNV-1a hashes per phase.

import { readFileSync } from 'node:fs';
import { fileURLToPath } from 'node:url';
import { dirname, resolve } from 'node:path';
import { IcapCore } from './core.mjs';
import { NemuCore } from './nemu/nemu-core.mjs';
import { ST7789 } from './st7789.mjs';
import { exitWhenIdle } from './exit-when-idle.mjs';

const HERE = dirname(fileURLToPath(import.meta.url));
const arg = (name, dflt) => {
  const i = process.argv.indexOf(name);
  return i >= 0 ? process.argv[i + 1] : dflt;
};
const UF2 = resolve(arg('--uf2', resolve(HERE, 'icaptain-sim.uf2')));
const REPS = +arg('--reps', 1);
const JSON_OUT = process.argv.includes('--json');
const DUAL = process.argv.includes('--dual') || process.env.ICAP_SIM_DUAL === '1';
const QUANTUM = (() => { const q = arg('--dual', ''); return /^\d+$/.test(q) ? +q : 0; })();
const NEMU = process.argv.includes('--nemu')
  ? new WebAssembly.Module(readFileSync(resolve((() => { const a = arg('--nemu', ''); return a && !a.startsWith('--') ? a : resolve(HERE, '../build/nemu.wasm'); })())))
  : null;

class Hash {
  constructor() { this.h = 2166136261 >>> 0; }
  byte(b) { this.h = Math.imul(this.h ^ (b & 0xff), 16777619) >>> 0; }
  word(w) { for (let i = 0; i < 4; i++) this.byte(w >>> (i * 8)); }
  num(n) { this.word(n % 4294967296); this.word(Math.floor(n / 4294967296)); }
  hex() { return this.h.toString(16).padStart(8, '0'); }
}

let lastCore = null;
function runOnce() {
  const lcd = new ST7789(240, 240);
  let trace = new Hash();
  let core;
  const tracedLcd = {
    push(dc, b) { trace.byte(dc ? 1 : 0); trace.byte(b); trace.num(core.clock.nanos); lcd.push(dc, b); },
  };
  core = NEMU ? new NemuCore({ uf2: readFileSync(UF2), lcd: tracedLcd, nemu: NEMU, dual: DUAL, quantum: QUANTUM })
    : new IcapCore({ uf2: readFileSync(UF2), lcd: tracedLcd, dual: DUAL });
  core.onPioWord = (w) => { trace.word(w); trace.num(core.clock.nanos); };
  lastCore = core;

  const phases = [];
  const phase = (name, fn) => {
    const n0 = core.clock.nanos, i0 = core.instrs, t0 = performance.now();
    fn();
    const wallMs = performance.now() - t0;
    const midi = core.takeMidi();
    for (const b of midi) trace.byte(b);
    for (const b of lcd.fb) trace.byte(b);
    for (const c of core.leds) trace.word(c);
    trace.num(core.instrs); trace.num(core.clock.nanos);
    for (const r of core.registers()) trace.word(r);
    if (core.faulted) throw new Error('fault: ' + core.faulted);
    const emuMs = (core.clock.nanos - n0) / 1e6;
    phases.push({
      name, wallMs: +wallMs.toFixed(1), emuMs: +emuMs.toFixed(1),
      instrs: core.instrs - i0,
      mips: +((core.instrs - i0) / wallMs / 1e3).toFixed(2),
      speed: +(emuMs / wallMs).toFixed(3),
      hash: trace.hex(), midi: midi.length,
    });
    trace = new Hash();
  };
  const run = (ms) => core.runFor({ untilNs: core.clock.nanos + ms * 1e6, maxWallMs: 1e9 });
  const tap = (i) => { core.switchDown(i); core.switchUp(i); run(400); };
  const turn = (d, n) => { core.encoderTurn(d, n); run(400); };

  phase('boot', () => {
    const FRAME_PX = 240 * 240;
    core.runFor({ maxWallMs: 1e9, stop: () => lcd.pixelsWritten >= FRAME_PX * 1.5 });
  });
  const busy = () => {
    run(300);
    tap(0); tap(1); tap(4); tap(5);
    turn(1, 3); turn(-1, 2);
    core.holdEncoder(1600); run(2500);       // into Setup
    turn(1, 2); turn(1, 1);
    core.encoderDown(); core.encoderUp(); run(600);   // open an entry
    turn(1, 2);
    core.holdEncoder(1600); run(2500);       // back
    core.holdEncoder(1600); run(2500);
    tap(2); tap(7); tap(9);
    core.switchDown(3); run(1200); core.switchUp(3); run(400);  // a long hold
  };
  phase('busy', busy);
  phase('idle', () => run(10_000));
  phase('busy2', busy);     // the same again: code the emulator has seen before
  return phases;
}

const all = [];
for (let r = 0; r < REPS; r++) all.push(runOnce());
const best = all[0].map((p, k) => {
  const runs = all.map((a) => a[k]);
  const b = runs.reduce((x, y) => (y.wallMs < x.wallMs ? y : x));
  if (runs.some((x) => x.hash !== b.hash)) b.hash += ' (NONDETERMINISTIC)';
  return b;
});
if (JSON_OUT) console.log(JSON.stringify(best));
else {
  for (const p of best) {
    console.log(`${p.name.padEnd(5)} wall ${String(p.wallMs).padStart(8)} ms  emu ${String(p.emuMs).padStart(8)} ms  ` +
      `${(p.instrs / 1e6).toFixed(1).padStart(6)} M instr  ${String(p.mips).padStart(6)} MIPS  ` +
      `${String(p.speed).padStart(7)}x realtime  midi ${p.midi}  hash ${p.hash}`);
  }
}
if (DUAL && !JSON_OUT) {
  const [c0, c1] = lastCore.coreInstrs();
  console.log(`dual-core: core0 ${(c0 / 1e6).toFixed(1)} M instr, core1 ${(c1 / 1e6).toFixed(1)} M instr`);
}
if (NEMU && lastCore.unsupported) console.log('nemu: reached unported behaviour, flags', lastCore.unsupported);
exitWhenIdle(0);
