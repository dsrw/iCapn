// CPU speed: the same Thumb loops on rp2040js (fast core: block compiler on;
// and its interpreter) and on the Nim emulator (wasm), in guest instructions per
// second. Also writes the programs to build/nemu-bench-progs.json for the native
// build (build.sh native; build/nemu-bench reads them).
//   node bench_cpu.mjs [Minstr per run, default 100] [--only name]
import { readFileSync, writeFileSync, mkdirSync } from 'node:fs';
import { fileURLToPath } from 'node:url';
import { dirname, resolve } from 'node:path';
import { loadNemu } from './nemu.mjs';
import { makeRnd, genProgram } from '../vendor/rp2040js/fuzz-gen.mjs';

const HERE = dirname(fileURLToPath(import.meta.url));
const ROOT = resolve(HERE, '../..');
const M = +(process.argv[2] || 100) * 1e6;
const only = process.argv.includes('--only') ? process.argv[process.argv.indexOf('--only') + 1] : null;

// ---- a tiny Thumb assembler: halfwords, labels, branches, literal loads ----
function asm(base, build) {
  const items = [], labels = {}, lits = [];
  const a = {
    h: (...hs) => items.push(...hs),
    label: (n) => { labels[n] = items.length; },
    b: (n) => items.push({ b: n }),
    bne: (n) => items.push({ bc: n, cond: 1 }),
    bl: (n) => items.push({ bl: n }, null),
    ldr: (rd, value) => { lits.push(value >>> 0); items.push({ lit: lits.length - 1, rd }); },
  };
  build(a);
  let n = items.length;
  if (n & 1) { items.push(0xbf00); n++; }
  const pool = n;
  const hw = new Uint16Array(pool + lits.length * 2);
  const addr = (i) => base + i * 2;
  items.forEach((it, i) => {
    if (it === null) return;
    if (typeof it === 'number') { hw[i] = it; return; }
    if (it.lit !== undefined) {
      const off = (base + pool * 2 + it.lit * 4 - ((addr(i) + 4) & ~3)) >> 2;
      hw[i] = 0x4800 | it.rd << 8 | off;
    } else if (it.b !== undefined) {
      hw[i] = 0xe000 | (((addr(labels[it.b]) - addr(i) - 4) >> 1) & 0x7ff);
    } else if (it.bc !== undefined) {
      hw[i] = 0xd000 | it.cond << 8 | (((addr(labels[it.bc]) - addr(i) - 4) >> 1) & 0xff);
    } else if (it.bl !== undefined) {
      const off = (addr(labels[it.bl]) - (addr(i) + 4)) >> 1;
      const S = off < 0 ? 1 : 0, imm = off & 0x3fffff;
      const I1 = (imm >> 21) & 1, I2 = (imm >> 20) & 1;
      hw[i] = 0xf000 | S << 10 | ((imm >> 11) & 0x3ff);
      hw[i + 1] = 0xd000 | ((1 - I1) ^ S) << 13 | ((1 - I2) ^ S) << 11 | (imm & 0x7ff);
    }
  });
  new Uint32Array(hw.buffer, pool * 2, lits.length).set(lits);
  return new Uint8Array(hw.buffer);
}

const CODE = 0x10000100, SRC = 0x20010000, DST = 0x20020000;
const programs = {
  // memset: 16 bytes per STMIA, 1024 per pass over 16 KB
  fill: asm(CODE, (a) => {
    a.label('top'); a.ldr(0, DST); a.ldr(1, 1024);
    a.label('l'); a.h(0xc03c, 0x3901); a.bne('l'); a.b('top');
  }),
  // memcpy: LDMIA/STMIA four words at a time
  copy: asm(CODE, (a) => {
    a.label('top'); a.ldr(0, SRC); a.ldr(1, DST); a.ldr(6, 1024);
    a.label('l'); a.h(0xc83c /* ldmia r0!,{r2-r5} */, 0xc13c /* stmia r1!,{r2-r5} */, 0x3e01); a.bne('l'); a.b('top');
  }),
  // an RGB565 blend-ish per-pixel loop: halfword loads/stores, shifts, a multiply
  blend: asm(CODE, (a) => {
    a.label('top'); a.ldr(0, SRC); a.ldr(1, DST); a.ldr(3, 8192); a.h(0x2280 /* movs r2,#128 */);
    a.label('l');
    a.h(0x8804, 0x880d, 0x0ae6, 0x0aef, 0x1bf6, 0x4356, 0x1236, 0x19f6, 0x02f6, 0x273f,
      0x0964, 0x403c, 0x4326, 0x800e, 0x3002, 0x3102, 0x3b01);
    a.bne('l'); a.b('top');
  }),
  // calls: BL, PUSH/POP, a little ALU work
  calls: asm(CODE, (a) => {
    a.label('top'); a.ldr(3, 100000);
    a.label('l'); a.bl('f'); a.h(0x3b01); a.bne('l'); a.b('top');
    a.label('f'); a.h(0xb510, 0x1844, 0x4060, 0x0049, 0xbd10);
  }),
};
// and one of the fuzzer's programs (no interrupts here: just its code)
programs.fuzz = genProgram(CODE, makeRnd(7));

mkdirSync(resolve(ROOT, 'build'), { recursive: true });
writeFileSync(resolve(ROOT, 'build/nemu-bench-progs.json'),
  JSON.stringify({ base: CODE, programs: Object.fromEntries(Object.entries(programs).map(([k, v]) => [k, Array.from(v)])) }));

const initRegs = [1, 2, 3, 4, 5, 9, 0x20020000, 0x20020400, 0x40054000, 0xd0000000, CODE, 0x1234, 0xabcd, 0x20030000, 0x10000001, CODE];
const BATCH = 100_000;

async function runJs(prog, jit) {
  const { Simulator } = await import(resolve(HERE, '../vendor/rp2040js/dist/esm/index.js'));
  const sim = new Simulator();
  const mcu = sim.rp2040, core = mcu.core, clock = sim.clock;
  mcu.logger = { debug() {}, info() {}, warn() {}, error() {} };
  mcu.flash.set(prog, CODE - 0x10000000);
  for (let r = 0; r < 16; r++) core.registers[r] = initRegs[r];
  if (jit) core.enableJIT();
  let n = 0;
  const t0 = performance.now();
  while (n < M) {
    if (core.waiting) { clock.tick(1000); n++; continue; }
    n += core.executeBatch(BATCH, clock, 8, Infinity);
  }
  return n / (performance.now() - t0) / 1e3;
}

const N = await loadNemu(readFileSync(resolve(ROOT, 'build/nemu.wasm')));
function runNim(prog) {
  const e = N.nemu_new();
  new Uint8Array(N.memory.buffer, N.nemu_flash(e), 16 << 20).set(prog, CODE - 0x10000000);
  new Uint32Array(N.memory.buffer, N.nemu_regs(e), 16).set(initRegs);
  let n = 0;
  const t0 = performance.now();
  while (n < M) {
    if (N.nemu_waiting(e)) { N.nemu_tick(e, 1000); n++; continue; }
    n += N.nemu_execute_batch(e, BATCH, 8, Infinity);
  }
  const mips = n / (performance.now() - t0) / 1e3;
  N.nemu_free(e);
  return mips;
}

console.log('M guest instructions / s'.padEnd(12), '  js-interp   js-fast   nim-wasm');
for (const [name, prog] of Object.entries(programs)) {
  if (only && name !== only) continue;
  const i = await runJs(prog, false), f = await runJs(prog, true), w = runNim(prog);
  console.log(name.padEnd(12), i.toFixed(0).padStart(10), f.toFixed(0).padStart(9), w.toFixed(0).padStart(10),
    `  (${(w / f).toFixed(2)}x fast)`);
}
