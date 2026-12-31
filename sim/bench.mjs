// Firmware benchmark: boots sim/icaptain-sim.uf2 headlessly and reports size,
// memory high-water marks, main-loop cost, switch->MIDI latency and redraw cost,
// so builds (branches, experiments) can be compared like for like.
//
//   node sim/bench.mjs [--json] [--elf csource/build/icaptain.elf] [--uf2 ...]
//
// The ELF must be the build the .uf2 came from (build_pico.sh writes both): its
// symbols locate the main-loop entry (`tick`), the USB-MIDI write, and newlib's
// malloc statistics.
//
// What the numbers mean (see PERF.md for the method):
// - Everything runs SINGLE-CORE here (rp2040js has no core1), so the UI render
//   runs inline on core0. Instruction counts per pass are the same on silicon;
//   "redraw" passes are core1's work there, not core0's.
// - The sim's SPI completes instantly, so a redraw's panel flush costs only its
//   instructions. Real draw durations come from a -d:icapDrawDebug device build.
// - Latency is emulated time from a footswitch pin going low to the firmware
//   entering its USB-MIDI write: the main loop's wake + scan + engine path.
// - Heap is newlib malloc's peak sbrk (the most heap ever claimed from the
//   system); stack is core0's deepest SP over the whole run.

import { readFileSync } from 'node:fs';
import { execFileSync } from 'node:child_process';
import { fileURLToPath } from 'node:url';
import { dirname, resolve } from 'node:path';
import { IcapCore } from './core.mjs';
import { exitWhenIdle } from './exit-when-idle.mjs';

const HERE = dirname(fileURLToPath(import.meta.url));
const ROOT = resolve(HERE, '..');
const arg = (name, dflt) => {
  const i = process.argv.indexOf(name);
  return i >= 0 ? process.argv[i + 1] : dflt;
};
const UF2 = resolve(arg('--uf2', resolve(HERE, 'icaptain-sim.uf2')));
const ELF = resolve(arg('--elf', resolve(ROOT, 'csource/build/icaptain.elf')));
const JSON_OUT = process.argv.includes('--json');

// --- toolchain (nm/size) ---------------------------------------------------------
function tool(name) {
  // build_pico.sh puts the toolchain on PATH via local.env; do the same here.
  try {
    const p = execFileSync('zsh', ['-c', `source ${ROOT}/local.env >/dev/null 2>&1; command -v arm-none-eabi-gcc`]).toString().trim();
    return resolve(dirname(p), `arm-none-eabi-${name}`);
  } catch { return `arm-none-eabi-${name}`; }
}
const syms = {};
for (const line of execFileSync(tool('nm'), [ELF]).toString().split('\n')) {
  const [addr, , name] = line.trim().split(/\s+/);
  if (name) syms[name] = parseInt(addr, 16);
}
const sym = (re) => {
  const k = Object.keys(syms).find((n) => re.test(n));
  if (!k) throw new Error(`symbol ${re} not found in ${ELF}`);
  return syms[k];
};
const [, sizeLine] = execFileSync(tool('size'), [ELF]).toString().trim().split('\n');
const [text, data, bss] = sizeLine.trim().split(/\s+/).map(Number);

// (LTO names a function it specialized with a suffix: `.constprop.0`, `.isra.0`.)
const TICK = sym(/^tick_u\d+__icaptain(Zio95core)?(\.\w+\.\d+)*$/) & ~1;  // core0's pass (io_core since the core split)
const MIDI_WRITE = sym(/^(midi_write_u\d+__icaptainZhalZpicoZusb|icap_midi_write)(\.\w+\.\d+)*$/) & ~1;  // (C name: pre-c-to-nim builds)
const MAX_SBRK = sym(/^__malloc_max_sbrked_mem$/);
const MAX_TOTAL = sym(/^__malloc_max_total_mem$/);
const STACK_TOP = sym(/^__StackTop$/);
const HEAP_START = sym(/^__end__$/);
const HEAP_LIMIT = sym(/^__HeapLimit$/);

// --- instrumented emulator ---------------------------------------------------------
const core = new IcapCore({ uf2: readFileSync(UF2), lcd: { push() {} } });
const cpu = core.mcu.core;
const clock = core.clock;
const ms = (n) => n * 1e6;

let executed = 0;          // instructions actually executed (not parked steps)
let minSp = 0xffffffff;
let passStart = -1;        // `executed` at the last tick entry
let passes = [];           // instructions per completed pass, in the current window
let midiAt = null;         // emulated ns of the first MIDI write since armed
let midiArmed = false;

const exec = cpu.executeInstruction.bind(cpu);
cpu.executeInstruction = () => {
  const pc = cpu.PC;
  if (pc === TICK) {
    if (passStart >= 0) passes.push(executed - passStart);
    passStart = executed;
  } else if (pc === MIDI_WRITE && midiArmed && midiAt === null) {
    midiAt = clock.nanos;
  }
  const sp = cpu.SP;
  if (sp < minSp && sp >= 0x20000000) minSp = sp;
  executed++;
  return exec();
};

const run = (emuMs) => core.runFor({ untilNs: clock.nanos + ms(emuMs), maxWallMs: 120_000 });
const window = (fn) => { passes = []; fn(); return passes.slice(); };
const word = (addr) => core.mcu.readUint32(addr);
const stats = (xs) => {
  if (!xs.length) return { n: 0 };
  const s = [...xs].sort((a, b) => a - b);
  const pick = (q) => s[Math.min(s.length - 1, Math.floor(q * s.length))];
  return { n: s.length, mean: Math.round(s.reduce((a, b) => a + b, 0) / s.length),
           median: pick(0.5), p95: pick(0.95), max: s[s.length - 1] };
};

// --- scenarios ------------------------------------------------------------------
const t0 = Date.now();

// Boot: until the main loop has run, then let the first frame and USB settle.
core.runFor({ maxWallMs: 60_000, stop: () => passStart >= 0 });
const bootEmuMs = clock.nanos / 1e6;
const bootInstrs = executed;
run(1500);

// Idle on the home screen: the steady-state cost of one main-loop pass.
const idleStart = { ns: clock.nanos, ex: executed };
const idle = window(() => run(2000));
const idleBusyPct = 100 * ((executed - idleStart.ex) * (1e9 / 125e6)) / (clock.nanos - idleStart.ns);

// Switch -> MIDI latency: press SW3 (a toggle on the default rig) 20 times at
// staggered phases relative to the 4 ms pacing timer; release each after 60 ms.
const lat = [];
const pressPasses = [];
for (let i = 0; i < 20; i++) {
  run(250 + (i * 0.37) % 4);
  midiAt = null; midiArmed = true;
  const pressNs = clock.nanos;
  pressPasses.push(...window(() => {
    core.switchDown(2);
    core.runFor({ untilNs: clock.nanos + ms(60), maxWallMs: 60_000 });
  }));
  midiArmed = false;
  if (midiAt !== null) lat.push((midiAt - pressNs) / 1000);
  core.switchUp(2);
  run(60);
}

// Screen changes: hold into setup, walk the menu, open its last entry (System), back out.
const nav = window(() => {
  core.holdEncoder(1700); run(2500);
  for (let i = 0; i < 3; i++) { core.encoderTurn(1, 1); run(200); }
  core.encoderDown(); run(60); core.encoderUp(); run(800);
  for (let i = 0; i < 4; i++) { core.encoderTurn(1, 1); run(200); }
  core.holdEncoder(1700); run(2500);
  core.holdEncoder(1700); run(2500);
});

// Log scroll on the home screen (the encoder's default use).
const scroll = window(() => {
  for (let i = 0; i < 10; i++) { core.encoderTurn(-1, 1); run(120); }
  for (let i = 0; i < 10; i++) { core.encoderTurn(1, 1); run(120); }
});

const result = {
  build: { text, data, bss, elf: ELF.replace(ROOT + '/', '') },
  boot: { emu_ms: Math.round(bootEmuMs), instrs: bootInstrs },
  memory: {
    heap_peak: word(MAX_SBRK),
    heap_peak_total: word(MAX_TOTAL),
    heap_room: HEAP_LIMIT - HEAP_START,
    stack0_peak: STACK_TOP - minSp,
  },
  idle_pass: { ...stats(idle), busy_pct: +idleBusyPct.toFixed(1) },
  switch_to_midi_us: stats(lat.map((x) => Math.round(x))),
  press_pass: stats(pressPasses),
  nav_pass: stats(nav),
  scroll_pass: stats(scroll),
  fault: core.faulted,
  wall_s: +((Date.now() - t0) / 1000).toFixed(1),
};

if (JSON_OUT) {
  console.log(JSON.stringify(result, null, 2));
} else {
  const k = (n) => (n / 1024).toFixed(1) + ' KB';
  const r = result;
  console.log(`build        text ${r.build.text}  bss ${r.build.bss}`);
  console.log(`boot         ${r.boot.emu_ms} ms to main loop, ${r.boot.instrs} instrs`);
  console.log(`heap peak    ${k(r.memory.heap_peak)} of ${k(r.memory.heap_room)}`);
  console.log(`stack0 peak  ${r.memory.stack0_peak} B`);
  const row = (name, s, unit = '') => console.log(
    `${name.padEnd(12)} mean ${s.mean}${unit}  median ${s.median}${unit}  p95 ${s.p95}${unit}  max ${s.max}${unit}  (n=${s.n})`);
  row('idle pass', r.idle_pass); console.log(`             core0 busy ${r.idle_pass.busy_pct}%`);
  row('sw->MIDI', r.switch_to_midi_us, ' us');
  row('press pass', r.press_pass);
  row('nav pass', r.nav_pass);
  row('scroll pass', r.scroll_pass);
  if (r.fault) console.log(`FAULT: ${r.fault}`);
  console.log(`(${r.wall_s} s wall)`);
}
exitWhenIdle(0);
