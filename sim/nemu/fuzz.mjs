// Differential fuzz of the Nim emulator against rp2040js: the random Thumb
// programs of ../vendor/rp2040js/fuzz-gen.mjs (loops, calls, loads/stores,
// peripheral reads, interrupts, WFI, self-modifying stores) run side by side on
// rp2040js's interpreter and on the Nim core (wasm), both driven by the same
// clock alarm; the CPU state, clock, SRAM and the code's flash are compared
// after every chunk.
//   node fuzz.mjs [programs] [seed] [--rp2040js dist/esm/index.js] [--wasm nemu.wasm]
// --rp2040js defaults to the vendored build (its interpreter: the block compiler
// stays off); pass npm's stock rp2040js@1.4.3 to check against that instead.
import { readFileSync } from 'node:fs';
import { fileURLToPath } from 'node:url';
import { dirname, resolve } from 'node:path';
import { DATA, VT, HANDLER, makeRnd, genProgram } from '../vendor/rp2040js/fuzz-gen.mjs';
import { loadNemu } from './nemu.mjs';

const HERE = dirname(fileURLToPath(import.meta.url));
const argv = process.argv.slice(2);
const opt = (name, dflt) => {
  const i = argv.indexOf(name);
  if (i < 0) return dflt;
  const v = argv[i + 1];
  argv.splice(i, 2);
  return v;
};
const libPath = resolve(opt('--rp2040js', resolve(HERE, '../vendor/rp2040js/dist/esm/index.js')));
const wasmPath = resolve(opt('--wasm', resolve(HERE, '../../build/nemu.wasm')));
const PROGRAMS = +(argv[0] || 300);
const rnd = makeRnd(+(argv[1] || 1));

const A = await import(libPath);
const N = await loadNemu(readFileSync(wasmPath));
const silent = { debug() {}, info() {}, warn() {}, error() {} };
const quiet = console.warn;
console.warn = () => {};   // rp2040js's SIO warns through console
const out = (...x) => process.stdout.write(x.join(' ') + '\n');

const regsInit = (codeBase) => [1, 2, 3, 4, 5, 9, DATA, DATA + 0x400, 0x40054000, 0xd0000000, codeBase,
  0x1234, 0xabcd, 0x20030000, 0x10000001, codeBase];
const handler = [0x1c40, 0x4048, 0x3101, 0x4770];   // adds r0,#1; eors r0,r1; adds r1,#1; bx lr

// ---- rp2040js -------------------------------------------------------------------
function jsSide(prog, codeBase, init) {
  const sim = new A.Simulator();
  const mcu = sim.rp2040, clock = sim.clock, core = mcu.core;
  mcu.logger = silent;
  mcu.onBreak = () => {};
  if (codeBase >= 0x20000000) mcu.sram.set(prog, codeBase - 0x20000000);
  else mcu.flash.set(prog, codeBase - 0x10000000);
  const dv = new DataView(mcu.sram.buffer);
  for (let i = 0; i < 48; i++) dv.setUint32(i * 4, (HANDLER | 1) >>> 0, true);
  for (let i = 0; i < handler.length; i++) dv.setUint16(HANDLER - 0x20000000 + i * 2, handler[i], true);
  for (let i = 0; i < 1024; i++) dv.setUint32(DATA - 0x20000000 + i * 4, (init[i % init.length] * (i + 1)) >>> 0, true);
  core.VTOR = VT;
  core.enabledInterrupts = 1 << 5;
  const regs = regsInit(codeBase);
  for (let r = 0; r < 16; r++) core.registers[r] = regs[r];
  let k = 0;
  const alarm = clock.createAlarm(() => {
    k++;
    dv.setUint32(DATA - 0x20000000 + (k % 64) * 4, k * 2654435761 >>> 0, true);
    core.setInterrupt(5, k % 3 === 0);
    if (k % 7 === 0) mcu.writeUint32(DATA + 0x100, k);
    alarm.schedule(200 + (k * 7919) % 5000);
  });
  alarm.schedule(300);
  return {
    step(n, stop) {
      if (core.waiting) { const na = clock.nanosToNextAlarm; clock.tick(na > 0 ? na : 1000); return 1; }
      return core.executeBatch(n, clock, 8, stop);
    },
    get nanos() { return clock.nanos; },
    state: () => JSON.stringify([Array.from(core.registers), core.N, core.Z, core.C, core.V,
      core.cycles, clock.nanos, core.waiting, core.PM, core.IPSR >>> 0, core.pendingInterrupts >>> 0,
      core.SPSEL, core.bankedSP >>> 0]),
    sram: () => mcu.sram,
    flash: () => mcu.flash.subarray(0x1000, 0x3000),
    free() {},
  };
}

// ---- Nim (wasm) ------------------------------------------------------------------
function nimSide(prog, codeBase, init) {
  const e = N.nemu_new();
  const buf = () => N.memory.buffer;
  const sram = () => new Uint8Array(buf(), N.nemu_sram(e), 264 * 1024);
  const flash = () => new Uint8Array(buf(), N.nemu_flash(e), 16 * 1024 * 1024);
  if (codeBase >= 0x20000000) sram().set(prog, codeBase - 0x20000000);
  else flash().set(prog, codeBase - 0x10000000);
  const dv = new DataView(buf(), N.nemu_sram(e), 264 * 1024);
  for (let i = 0; i < 48; i++) dv.setUint32(i * 4, (HANDLER | 1) >>> 0, true);
  for (let i = 0; i < handler.length; i++) dv.setUint16(HANDLER - 0x20000000 + i * 2, handler[i], true);
  for (let i = 0; i < 1024; i++) dv.setUint32(DATA - 0x20000000 + i * 4, (init[i % init.length] * (i + 1)) >>> 0, true);
  N.nemu_set_vtor(e, VT);
  N.nemu_set_enabled_interrupts(e, 1 << 5);
  const regs = regsInit(codeBase);
  const rv = () => new Uint32Array(buf(), N.nemu_regs(e), 16);
  for (let r = 0; r < 16; r++) rv()[r] = regs[r];
  N.nemu_start_fuzz_alarm(e);
  return {
    step(n, stop) {
      if (N.nemu_waiting(e)) { const na = N.nemu_nanos_to_next_alarm(e); N.nemu_tick(e, na > 0 ? na : 1000); return 1; }
      return N.nemu_execute_batch(e, n, 8, stop);
    },
    get nanos() { return N.nemu_nanos(e); },
    state() {
      const f = N.nemu_flags(e);
      return JSON.stringify([Array.from(rv()), !!(f & 0x80000000), !!(f & 0x40000000), !!(f & 0x20000000),
        !!(f & 0x10000000), N.nemu_cycles(e), N.nemu_nanos(e), !!(f & 8), !!(f & 1), N.nemu_ipsr(e) >>> 0,
        N.nemu_pending_interrupts(e) >>> 0, (f >> 1) & 1, N.nemu_banked_sp(e) >>> 0]);
    },
    sram,
    flash: () => flash().subarray(0x1000, 0x3000),
    free() { N.nemu_free(e); },
  };
}

const memEq = (x, y) => Buffer.compare(Buffer.from(x.buffer, x.byteOffset, x.length), Buffer.from(y.buffer, y.byteOffset, y.length)) === 0;

// Replays a mismatching program one instruction at a time through its last chunk
// and reports the first instruction after which the two sides differ.
function pinpoint(prog, codeBase, init, sched) {
  const a = jsSide(prog, codeBase, init), b = nimSide(prog, codeBase, init);
  for (let c = 0; c < sched.length - 1; c++) { a.step(...sched[c]); b.step(...sched[c]); }
  const [n, stop] = sched[sched.length - 1];
  for (let i = 0; i < n; i++) {
    const before = a.state();
    const pc = JSON.parse(before)[0][15];
    const at = (pc & ~1) >>> 0, mem = at >= 0x20000000 ? a.sram() : null;
    const op = mem ? mem[at - 0x20000000] | mem[at - 0x20000000 + 1] << 8 : -1;
    a.step(1, stop); b.step(1, stop);
    const sa = a.state(), sb = b.state();
    if (sa !== sb || !memEq(a.sram(), b.sram())) {
      out(' first difference after the instruction at', at.toString(16), 'opcode', op >= 0 ? op.toString(16) : '(flash)');
      out('  before', before); out('  A', sa); out('  B', sb);
      break;
    }
  }
  b.free();
}

let fails = 0, total = 0;
for (let p = 0; p < PROGRAMS && fails < 3; p++) {
  const codeBase = rnd() % 2 ? 0x20001000 + (rnd() % 4) * 2 : 0x10001000 + (rnd() % 4) * 2;
  const prog = genProgram(codeBase, rnd);
  const init = Array.from({ length: 16 }, () => rnd());
  const a = jsSide(prog, codeBase, init);
  const b = nimSide(prog, codeBase, init);
  const sched = [];
  for (let c = 0; c < 400; c++) {
    const n = 1 + rnd() % 300;
    const stop = rnd() % 4 === 0 ? a.nanos + rnd() % 3000 : Infinity;
    sched.push([n, stop]);
    let ea = null, eb = null, na = 0, nb = 0;
    try { na = a.step(n, stop); } catch (e) { ea = String(e); }
    try { nb = b.step(n, stop); } catch (e) { eb = String(e); }
    total += na;
    const sa = a.state(), sb = b.state();
    if (na !== nb || ea !== eb || sa !== sb || !memEq(a.sram(), b.sram()) || !memEq(a.flash(), b.flash())) {
      fails++;
      out('MISMATCH program', p, 'chunk', c, 'base', codeBase.toString(16), JSON.stringify({ na, nb, ea, eb }));
      out(' A', sa); out(' B', sb);
      if (sa === sb) {
        const x = a.sram(), y = b.sram();
        for (let i = 0; i < x.length; i++) if (x[i] !== y[i]) { out(' sram differs at', (0x20000000 + i).toString(16), x[i], y[i]); break; }
      }
      pinpoint(prog, codeBase, init, sched);
      break;
    }
    if (ea) break;
  }
  b.free();
}
console.warn = quiet;
out(fails ? `${fails} mismatching programs` : `ok: ${PROGRAMS} programs, ${total} instructions identical`);
process.exit(fails ? 1 : 0);
