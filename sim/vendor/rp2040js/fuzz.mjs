// Differential fuzz of the block compiler: random Thumb programs (loops, calls, loads/stores,
// peripheral reads, interrupts, self-modifying stores) run on the stock rp2040js interpreter and
// on the patched core with the JIT (hot threshold 1), both driven by the same clock alarms;
// the full CPU state, clock and SRAM are compared after every chunk.
//   node fuzz.mjs <stock dist/esm/index.js> <patched dist/esm/index.js> [programs] [seed]
// e.g. against npm's rp2040js@1.4.3 unpacked somewhere, and sim/vendor/rp2040js/dist/esm/index.js
// (the patch was checked with 4 seeds x 1000 programs, ~215M instructions).
import { DATA, VT, HANDLER, makeRnd, genProgram } from './fuzz-gen.mjs';

const [stockPath, newPath, progArg, seedArg] = process.argv.slice(2);
const A = await import(stockPath);
const B = await import(newPath);
const PROGRAMS = +(progArg || 300);
const rnd = makeRnd(+(seedArg || 1));
const silent = { debug() {}, info() {}, warn() {}, error() {} };
console.log = console.warn = console.error = console.info = console.debug = () => {};
const out = (...x) => process.stdout.write(x.join(' ') + '\n');

// ---- sides --------------------------------------------------------------------
function makeSide(lib, jit, prog, codeBase, init) {
  const sim = new lib.Simulator();
  const mcu = sim.rp2040, clock = sim.clock, core = mcu.core;
  mcu.logger = silent;
  mcu.onBreak = () => {};
  if (codeBase >= 0x20000000) mcu.sram.set(prog, codeBase - 0x20000000);
  else mcu.flash.set(prog, codeBase - 0x10000000);
  const dv = new DataView(mcu.sram.buffer);
  for (let i = 0; i < 48; i++) dv.setUint32(i * 4, (HANDLER | 1) >>> 0, true);  // vector table
  const handler = [0x1c40, 0x4048, 0x3101, 0x4770];   // adds r0,#1; eors r0,r1; adds r1,#1; bx lr
  for (let i = 0; i < handler.length; i++) dv.setUint16(HANDLER - 0x20000000 + i * 2, handler[i], true);
  for (let i = 0; i < 1024; i++) dv.setUint32(DATA - 0x20000000 + i * 4, (init[i % init.length] * (i + 1)) >>> 0, true);
  core.VTOR = VT;
  core.enabledInterrupts = 1 << 5;
  const regs = [1, 2, 3, 4, 5, 9, DATA, DATA + 0x400, 0x40054000, 0xd0000000, codeBase, 0x1234, 0xabcd, 0x20030000, 0x10000001, codeBase];
  for (let r = 0; r < 16; r++) core.registers[r] = regs[r];
  core.registers[15] = codeBase;
  // the same deterministic alarm on both sides: pokes SRAM, toggles IRQ 5
  let k = 0;
  const alarm = clock.createAlarm(() => {
    k++;
    dv.setUint32(DATA - 0x20000000 + (k % 64) * 4, k * 2654435761 >>> 0, true);
    core.setInterrupt(5, k % 3 === 0);
    if (k % 7 === 0) mcu.writeUint32(DATA + 0x100, k);   // a bus write too
    alarm.schedule(200 + (k * 7919) % 5000);
  });
  alarm.schedule(300);
  if (jit) { core.enableJIT(); core.jit.hotThreshold = 1 + (codeBase & 3); }
  return { mcu, clock, core };
}

function runStock(s, n, stop) {
  let i = 0;
  while (i < n && s.clock.nanos < stop && !s.core.waiting) { s.clock.tick(s.core.executeInstruction() * 8); i++; }
  return i;
}
function step(s, isNew, n, stop) {
  if (s.core.waiting) { const na = s.clock.nanosToNextAlarm; s.clock.tick(na > 0 ? na : 1000); return 1; }
  return isNew ? s.core.executeBatch(n, s.clock, 8, stop) : runStock(s, n, stop);
}
const state = (s) => JSON.stringify([Array.from(s.core.registers), s.core.N, s.core.Z, s.core.C, s.core.V,
  s.core.cycles, s.clock.nanos, s.core.waiting, s.core.PM, s.core.IPSR, s.core.pendingInterrupts, s.core.SPSEL, s.core.bankedSP]);
const memEq = (x, y) => Buffer.compare(Buffer.from(x.buffer, x.byteOffset, x.length), Buffer.from(y.buffer, y.byteOffset, y.length)) === 0;

let fails = 0, totalSteps = 0, jitInstrs = 0;
for (let p = 0; p < PROGRAMS && fails < 3; p++) {
  const codeBase = rnd() % 2 ? 0x20001000 + (rnd() % 4) * 2 : 0x10001000 + (rnd() % 4) * 2;
  const prog = genProgram(codeBase, rnd);
  const init = Array.from({ length: 16 }, () => rnd());
  const a = makeSide(A, false, prog, codeBase, init);
  const b = makeSide(B, true, prog, codeBase, init);
  for (let c = 0; c < 400; c++) {
    const n = 1 + rnd() % 300;
    const stop = rnd() % 4 === 0 ? a.clock.nanos + rnd() % 3000 : Infinity;
    let ea = null, eb = null, na = 0, nb = 0;
    try { na = step(a, false, n, stop); } catch (e) { ea = String(e); }
    try { nb = step(b, true, n, stop); } catch (e) { eb = String(e); }
    totalSteps += na;
    const sa = state(a), sb = state(b);
    if (na !== nb || ea !== eb || sa !== sb || !memEq(a.mcu.sram, b.mcu.sram)) {
      fails++;
      out('MISMATCH program', p, 'chunk', c, 'base', codeBase.toString(16), { na, nb, ea, eb });
      out(' A', sa); out(' B', sb);
      break;
    }
    if (ea) break;
  }
  jitInstrs += b.core.jit.compiled;
}
out(fails ? `${fails} mismatching programs` : `ok: ${PROGRAMS} programs, ${totalSteps} instructions identical (${jitInstrs} regions compiled)`);
process.exit(fails ? 1 : 0);
