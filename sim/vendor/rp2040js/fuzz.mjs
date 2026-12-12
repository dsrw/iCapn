// Differential fuzz of the block compiler: random Thumb programs (loops, calls, loads/stores,
// peripheral reads, interrupts, self-modifying stores) run on the stock rp2040js interpreter and
// on the patched core with the JIT (hot threshold 1), both driven by the same clock alarms;
// the full CPU state, clock and SRAM are compared after every chunk.
//   node fuzz.mjs <stock dist/esm/index.js> <patched dist/esm/index.js> [programs] [seed]
// e.g. against npm's rp2040js@1.4.3 unpacked somewhere, and sim/vendor/rp2040js/dist/esm/index.js
// (the patch was checked with 4 seeds x 1000 programs, ~215M instructions).
const [stockPath, newPath, progArg, seedArg] = process.argv.slice(2);
const A = await import(stockPath);
const B = await import(newPath);
const PROGRAMS = +(progArg || 300);
let seed = +(seedArg || 1);
const rnd = () => { seed = (Math.imul(seed, 1103515245) + 12345) >>> 0; return seed >>> 8; };
const pick = (a) => a[rnd() % a.length];
const silent = { debug() {}, info() {}, warn() {}, error() {} };
console.log = console.warn = console.error = console.info = console.debug = () => {};
const out = (...x) => process.stdout.write(x.join(' ') + '\n');

const DATA = 0x20020000, VT = 0x20000000, HANDLER = 0x20000800;

// ---- program generator ------------------------------------------------------
function genProgram(codeBase) {
  const code = [];   // halfwords or {fix: fn(addrOf) -> halfword(s)}
  const labels = {};
  const lits = [];   // literal words
  const emit = (h) => code.push(h);
  const r03 = () => rnd() % 5;               // destinations r0-r4
  const rl = () => rnd() % 8;                // any low reg as source
  const body = () => {
    const k = rnd() % 40;
    const rd = r03(), rn = rl(), rm = rl();
    switch (k) {
      case 0: return emit(0x2000 | rd << 8 | (rnd() & 0xff));                     // MOVS
      case 1: return emit(0x1c00 | (rnd() & 7) << 6 | rn << 3 | rd);              // ADDS imm3
      case 2: return emit(0x1e00 | (rnd() & 7) << 6 | rn << 3 | rd);              // SUBS imm3
      case 3: return emit(0x3000 | rd << 8 | (rnd() & 0xff));                     // ADDS imm8
      case 4: return emit(0x3800 | rd << 8 | (rnd() & 0xff));                     // SUBS imm8
      case 5: return emit(0x2800 | rn << 8 | (rnd() & 0xff));                     // CMP imm
      case 6: return emit(0x1800 | rm << 6 | rn << 3 | rd);                       // ADDS reg
      case 7: return emit(0x1a00 | rm << 6 | rn << 3 | rd);                       // SUBS reg
      case 8: case 9: case 10: {                                                  // data processing
        const op = rnd() % 16;
        return emit(0x4000 | op << 6 | rm << 3 | rd);
      }
      case 11: return emit([0x0000, 0x0800, 0x1000][rnd() % 3] | (rnd() & 31) << 6 | rm << 3 | rd); // shifts imm
      case 12: return emit(0x4600 | (8 + rnd() % 5) << 3 | rd);                   // MOV rd, r8-r12
      case 13: { const h = 8 + rnd() % 4; return emit(0x4600 | (h & 8) << 4 | rn << 3 | (h & 7)); } // MOV r8-r11, rn
      case 14: return emit(0x4400 | rm << 3 | rd);                                // ADD rd, rm (low)
      case 15: return emit(0x4500 | (8 + rnd() % 5) << 3 | rn);                   // CMP rn, hi
      case 16: return emit(pick([0xba00, 0xba40, 0xbac0, 0xb200, 0xb240, 0xb280, 0xb2c0]) | rm << 3 | rd);
      case 17: case 18: {                                                         // LDR/STR imm, base r6/r7
        const base = 6 + rnd() % 2, op = pick([0x6800, 0x6000, 0x7800, 0x7000, 0x8800, 0x8000]);
        return emit(op | (rnd() & 31) << 6 | base << 3 | rd);
      }
      case 19: {                                                                  // reg-offset forms, offset r4 masked
        emit(0x4000 | 0 << 6 | 0 << 3 | 4);                                       // ANDS r4, r0 (random-ish)
        const base = 6 + rnd() % 2;
        return emit(pick([0x5000, 0x5200, 0x5400, 0x5600, 0x5800, 0x5a00, 0x5c00, 0x5e00]) | 4 << 6 | base << 3 | rd);
      }
      case 20: { lits.push(rnd() * 977 >>> 0); return code.push({ lit: lits.length - 1, rt: rd }); } // LDR literal
      case 21: return emit(0xa000 | rd << 8 | (rnd() & 0x3f));                    // ADR
      case 22: return emit(0xa800 | rd << 8 | (rnd() & 0x3f));                    // ADD rd, sp, #
      case 23: return emit(pick([0x9800, 0x9000]) | rd << 8 | (rnd() & 0x3f));     // LDR/STR sp
      case 24: { const l = (1 << (rnd() % 5)) | (1 << (rnd() % 5)); emit(0xb400 | l); return emit(0xbc00 | l); } // PUSH/POP pair
      case 25: {                                                                  // LDMIA/STMIA r6/r7 (writeback)
        const base = 6 + rnd() % 2; const l = ((rnd() & 0x1f) | 1);
        return emit(pick([0xc000, 0xc800]) | base << 8 | l);
      }
      case 26: {                                                                  // peripheral read: timer / SIO
        emit(0x4600 | (8 + rnd() % 2) << 3 | 3);                                  // MOV r3, r8|r9
        return emit(0x6800 | (rnd() % 16) << 6 | 3 << 3 | rd);                    // LDR rd, [r3, #]
      }
      case 27: if (rnd() % 8 === 0) return emit(0xdf00 | (rnd() & 0xff)); return emit(0xbf00); // SVC / NOP
      case 28: if (rnd() % 6 === 0) return emit(pick([0xb672, 0xb662])); return emit(0xbf00);  // CPSID/CPSIE
      case 29: if (rnd() % 20 === 0) return emit(0xbf30); return emit(0xbf00);    // WFI
      case 30: emit(0xf3bf); return emit(pick([0x8f5f, 0x8f4f, 0x8f6f]));         // DMB/DSB/ISB
      case 31: if (rnd() % 30 === 0) return emit(rnd() & 0xffff); return emit(0xbf00); // raw halfword
      case 32: {                                                                  // store into the code (self-modifying)
        if (rnd() % 10) return emit(0xbf00);
        emit(0x4600 | 10 << 3 | 3);                                               // MOV r3, r10 (code base)
        return emit(pick([0x6000, 0x7000, 0x8000]) | (rnd() & 31) << 6 | 3 << 3 | rd);
      }
      default: return emit(0x4000 | (rnd() % 16) << 6 | rm << 3 | rd);
    }
  };
  const nBlocks = 4 + rnd() % 10, nSubs = 1 + rnd() % 3;
  for (let b = 0; b < nBlocks; b++) {
    labels['b' + b] = code.length;
    if (rnd() % 3 === 0) emit(0x2500 | (1 + rnd() % 20));                       // MOVS r5, #count
    const n = 1 + rnd() % 8;
    for (let i = 0; i < n; i++) body();
    const term = rnd() % 6;
    if (term === 0) { emit(0x3d01); code.push({ bcond: 1, to: 'b' + (rnd() % (b + 1)) }); }  // SUBS r5,#1; BNE back
    else if (term === 1) code.push({ bl: 's' + (rnd() % nSubs) });
    else if (term === 2) code.push({ bcond: rnd() % 14, to: 'b' + Math.min(nBlocks - 1, b + 1 + rnd() % 3) });
    else if (term === 3) code.push({ b: 'b' + Math.min(nBlocks - 1, b + 1 + rnd() % 2) });
  }
  code.push({ b: 'b0' });
  for (let s = 0; s < nSubs; s++) {
    labels['s' + s] = code.length;
    const pushLr = rnd() % 2;
    if (pushLr) emit(0xb500 | 0x10);                                            // PUSH {r4, lr}
    const n = 1 + rnd() % 6;
    for (let i = 0; i < n; i++) body();
    if (pushLr) emit(0xbd00 | 0x10); else emit(0x4770);                         // POP {r4, pc} / BX lr
  }
  // layout: 32-bit items (BL) take two halfwords; literal pool after, word-aligned
  const addr = [];
  let h = 0;
  for (const it of code) { addr.push(h); h += it.bl ? 2 : 1; }
  if (h & 1) h++;
  const poolH = h;
  const words = new Uint16Array(poolH + lits.length * 2);
  const A2 = (i) => codeBase + addr[i] * 2;
  code.forEach((it, i) => {
    const at = addr[i];
    if (typeof it === 'number') words[at] = it;
    else if (it.lit !== undefined) {
      const litAddr = codeBase + poolH * 2 + it.lit * 4;
      const pcv = (A2(i) + 4) & ~3;
      const off = (litAddr - pcv) >> 2;
      words[at] = off >= 0 && off < 256 ? 0x4800 | it.rt << 8 | off : 0xbf00;
    } else if (it.bcond !== undefined || it.b !== undefined) {
      const target = codeBase + addr[labels[it.to ?? it.b]] * 2;
      const off = (target - (A2(i) + 4)) >> 1;
      if (it.b !== undefined) words[at] = off >= -1024 && off < 1024 ? 0xe000 | (off & 0x7ff) : 0xbf00;
      else words[at] = off >= -128 && off < 128 ? 0xd000 | it.bcond << 8 | (off & 0xff) : 0xbf00;
    } else if (it.bl) {
      const target = codeBase + addr[labels[it.bl]] * 2;
      const off = (target - (A2(i) + 4)) >> 1;
      const S = off < 0 ? 1 : 0, imm = off & 0x3fffff;
      const imm10 = (imm >> 11) & 0x3ff, imm11 = imm & 0x7ff;
      const I1 = (imm >> 21) & 1, I2 = (imm >> 20) & 1;
      const J1 = (1 - I1) ^ S, J2 = (1 - I2) ^ S;
      words[at] = 0xf000 | S << 10 | imm10;
      words[at + 1] = 0xd000 | J1 << 13 | J2 << 11 | imm11;
    }
  });
  const lw = new Uint32Array(words.buffer, poolH * 2, lits.length);
  lits.forEach((v, i) => (lw[i] = v));
  return new Uint8Array(words.buffer);
}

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
  const prog = genProgram(codeBase);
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
