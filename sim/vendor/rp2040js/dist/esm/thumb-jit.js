import { bitCount9, decodeTable, FLASH_SIZE, SRAM_SIZE } from './thumb-decode.js';
const RAM = 0x20000000;
const RAM_END = RAM + SRAM_SIZE;
const FLASH = 0x10000000;
const FLASH_END = FLASH + FLASH_SIZE;
/** Word reads also see flash through its three XIP mirrors */
const XIP_END = 0x14000000;
const ROM_END = 0x4000;
export const PAGE_SHIFT = 8;
const MAX_BLOCK_INSTRUCTIONS = 64;
const MAX_REGION_BLOCKS = 16;
const MAX_REGION_INSTRUCTIONS = 160;
const CACHE_SIZE = 4096;
/** Times an address is reached (as a region entry) before it is compiled */
const HOT_THRESHOLD = 512;
/**
 * Helpers shared by all compiled code (small enough for V8 to inline into hot regions, and
 * shared, so they are optimized once rather than per region).
 */
function makeRuntime(core) {
    const { sram8, sram16, sram32, flash8, flash16, flash32, sramCodePages } = core;
    return {
        // Loads from SRAM / flash: the value, or -1 for any other address
        L32(A) {
            const a = A >>> 0;
            if (a >= RAM && a < RAM_END && !(a & 3)) {
                return sram32[(a - RAM) >>> 2];
            }
            if (a >= FLASH && a < XIP_END && !(a & 3)) {
                return flash32[(a & 0xffffff) >>> 2];
            }
            return -1;
        },
        L16(A) {
            const a = A >>> 0;
            if (a >= RAM && a < RAM_END && !(a & 1)) {
                return sram16[(a - RAM) >>> 1];
            }
            if (a >= FLASH && a < FLASH_END && !(a & 1)) {
                return flash16[(a - FLASH) >>> 1];
            }
            return -1;
        },
        L8(A) {
            const a = A >>> 0;
            if (a >= RAM && a < RAM_END) {
                return sram8[a - RAM];
            }
            if (a >= FLASH && a < FLASH_END) {
                return flash8[a - FLASH];
            }
            return -1;
        },
        // Stores to SRAM: 0, or 1 if the page held compiled code (now dropped); -1 for any other
        // address (nothing written)
        S32(A, value) {
            const a = A >>> 0;
            if (a >= RAM && a < RAM_END && !(a & 3)) {
                sram32[(a - RAM) >>> 2] = value;
                return codeCheck(a);
            }
            return -1;
        },
        S16(A, value) {
            const a = A >>> 0;
            if (a >= RAM && a < RAM_END && !(a & 1)) {
                sram16[(a - RAM) >>> 1] = value;
                return codeCheck(a);
            }
            return -1;
        },
        S8(A, value) {
            const a = A >>> 0;
            if (a >= RAM && a < RAM_END) {
                sram8[a - RAM] = value;
                return codeCheck(a);
            }
            return -1;
        },
        /**
         * A load through the bus, as the interpreter does it: the core's PC, cycle counter and
         * clock brought up to date first. Sets `core.jitCycles` to the instruction's cycles.
         */
        RD(clock, bits, A, pc, cycles, nanos) {
            core.registers[15] = pc;
            core.cycles += cycles;
            clock.setNanos(nanos);
            core.jitCycles = 1 + core.cyclesIO(A);
            // (not SRAM or flash, so the core's own accessors would hand it on to the RP2040's)
            const { rp2040 } = core;
            return bits === 32
                ? rp2040.readUint32(A)
                : bits === 16
                    ? rp2040.readUint16(A)
                    : rp2040.readUint8(A);
        },
        /** A store through the bus (see `RD`) */
        WR(clock, bits, A, value, pc, cycles, nanos) {
            core.registers[15] = pc;
            core.cycles += cycles;
            clock.setNanos(nanos);
            core.jitCycles = 1 + core.cyclesIO(A, true);
            if (bits === 32) {
                core.writeUint32(A, value);
            }
            else if (bits === 16) {
                core.writeUint16(A, value);
            }
            else {
                core.writeUint8(A, value);
            }
        },
        /** The interpreter's addUpdateFlags */
        ADD(addend1, addend2, carry) {
            const unsignedSum = (addend1 + addend2 + carry) >>> 0;
            const signedSum = (addend1 | 0) + (addend2 | 0) + carry;
            const result = addend1 + addend2 + carry;
            core.N = !!(result & 0x80000000);
            core.Z = (result & 0xffffffff) === 0;
            core.C = result === unsignedSum ? false : true;
            core.V = (result | 0) === signedSum ? false : true;
            return result & 0xffffffff;
        },
        /** The interpreter's substractUpdateFlags */
        SUB(minuend, subtrahend, borrow) {
            const result = minuend - subtrahend - borrow;
            core.N = !!(result & 0x80000000);
            core.Z = (result & 0xffffffff) === 0;
            core.C = minuend >= subtrahend + borrow;
            core.V =
                (!!(result & 0x80000000) && !(minuend & 0x80000000) && !!(subtrahend & 0x80000000)) ||
                    (!(result & 0x80000000) && !!(minuend & 0x80000000) && !(subtrahend & 0x80000000));
            return result;
        },
    };
    function codeCheck(a) {
        if (sramCodePages[(a - RAM) >>> PAGE_SHIFT]) {
            core.jitCodeWritten(a);
            return 1;
        }
        return 0;
    }
}
const RUNTIME_NAMES = ['L32', 'L16', 'L8', 'S32', 'S16', 'S8', 'RD', 'WR', 'ADD', 'SUB'];
function memoryEnd(address) {
    if (address < ROM_END) {
        return ROM_END;
    }
    else if (address >= FLASH && address < FLASH_END) {
        return FLASH_END;
    }
    else if (address >= RAM && address < RAM_END) {
        return RAM_END;
    }
    return 0;
}
export class ThumbJIT {
    constructor(core) {
        this.regions = new Map();
        this.hits = new Map();
        this.pages = new Map();
        this.compiled = 0;
        /** Times an address is reached (as a region entry) before it is compiled */
        this.hotThreshold = HOT_THRESHOLD;
        /** Direct-mapped cache of `regions` lookups, indexed by PC bits */
        this.cacheKeys = new Float64Array(CACHE_SIZE).fill(-1);
        this.cacheValues = new Array(CACHE_SIZE).fill(null);
        this.fetch16 = (address) => core.fetchUint16(address);
        this.read32 = (address) => core.readUint32(address);
        this.sramCodePages = core.sramCodePages;
        const runtime = makeRuntime(core);
        this.factoryArgs = [
            core.sram8,
            core.sram16,
            core.sram32,
            core.flash32,
            core.sramCodePages,
            ...RUNTIME_NAMES.map((name) => runtime[name]),
        ];
    }
    /** The region to run at `pc`, or null to interpret the next instruction. */
    regionAt(pc) {
        var _a;
        const slot = (pc >>> 1) & (CACHE_SIZE - 1);
        let region;
        if (this.cacheKeys[slot] === pc) {
            region = this.cacheValues[slot];
        }
        else {
            region = this.regions.get(pc);
            if (region !== undefined) {
                this.cacheKeys[slot] = pc;
                this.cacheValues[slot] = region;
            }
        }
        if (region === undefined) {
            const hits = ((_a = this.hits.get(pc)) !== null && _a !== void 0 ? _a : 0) + 1;
            if (hits < this.hotThreshold) {
                this.hits.set(pc, hits);
                return null;
            }
            this.hits.delete(pc);
            region = this.compile(pc);
            this.regions.set(pc, region);
            this.cacheKeys[slot] = pc;
            this.cacheValues[slot] = region;
        }
        return region;
    }
    /** Drops all compiled code, e.g. after loading new code by writing memory directly. */
    invalidateAll() {
        for (const region of this.regions.values()) {
            if (region) {
                region.dead = true;
            }
        }
        this.regions.clear();
        this.cacheKeys.fill(-1);
        this.cacheValues.fill(null);
        this.hits.clear();
        this.pages.clear();
        this.sramCodePages.fill(0);
    }
    /** Something wrote `address` through the bus: drop the regions compiled from its page. */
    codeWritten(address) {
        const page = (address >>> 0) >>> PAGE_SHIFT;
        const set = this.pages.get(page);
        if (set) {
            this.pages.delete(page);
            for (const region of set) {
                this.drop(region);
            }
        }
        const sramPage = page - (RAM >>> PAGE_SHIFT);
        if (sramPage >= 0 && sramPage < this.sramCodePages.length) {
            this.sramCodePages[sramPage] = 0;
        }
    }
    drop(region) {
        region.dead = true;
        if (this.regions.get(region.pc) === region) {
            this.regions.delete(region.pc);
        }
        const slot = (region.pc >>> 1) & (CACHE_SIZE - 1);
        if (this.cacheValues[slot] === region) {
            this.cacheKeys[slot] = -1;
            this.cacheValues[slot] = null;
        }
    }
    register(region, address) {
        const page = address >>> PAGE_SHIFT;
        let set = this.pages.get(page);
        if (!set) {
            set = new Set();
            this.pages.set(page, set);
        }
        set.add(region);
        const sramPage = page - (RAM >>> PAGE_SHIFT);
        if (sramPage >= 0 && sramPage < this.sramCodePages.length) {
            this.sramCodePages[sramPage] = 1;
        }
    }
    compile(pc) {
        const end = memoryEnd((pc & ~1) >>> 0);
        if (!end) {
            return null;
        }
        const blocks = [];
        const seen = new Set();
        const queue = [pc >>> 0];
        let instructions = 0;
        while (queue.length &&
            blocks.length < MAX_REGION_BLOCKS &&
            instructions < MAX_REGION_INSTRUCTIONS) {
            const start = queue.shift();
            if (seen.has(start) || memoryEnd((start & ~1) >>> 0) !== end) {
                continue;
            }
            seen.add(start);
            const gen = new BlockGenerator(start, this.fetch16, this.read32);
            while (gen.length < MAX_BLOCK_INSTRUCTIONS && gen.addr + 4 <= end) {
                if (!gen.translate() || gen.ended) {
                    break;
                }
            }
            if (gen.length === 0) {
                if (start === pc >>> 0) {
                    return null;
                }
                continue;
            }
            if (!gen.ended) {
                gen.successors.push(gen.pcRaw >>> 0);
            }
            blocks.push(gen);
            instructions += gen.length;
            queue.push(...gen.successors);
        }
        const region = {
            pc,
            run: null,
            dead: false,
        };
        const source = `const t = core.jitTime, stop = core.jitStop;\n` +
            `let budget = (Math.min(stop, clock.nextAlarmNanos) - t) / CN;\n` +
            `let n = 0, pc = ${hex(pc >>> 0)}, c = 0, cf = 0, A = 0, a = 0, v = 0, x = 0, y = 0, z = 0;\n` +
            `for (;;) {\nswitch (pc) {\n${blocks.map((b) => b.finish()).join('\n')}\n}\nbreak;\n}\n` +
            `r[15] = pc; core.cycles += c - cf; clock.setNanos(t + c * CN); return n;`;
        const factory = new Function('s8', 's16', 's32', 'f32', 'sc', ...RUNTIME_NAMES, 'R', `return function region_${pc.toString(16)}(core, r, clock, CN, maxN) {\n${source}\n};`);
        region.run = factory(...this.factoryArgs, region);
        // Pages it was compiled from (code and literal pools): a write there drops it
        for (const gen of blocks) {
            for (const addr of gen.checkAddrs) {
                this.register(region, addr & ~1);
            }
        }
        this.compiled++;
        return region;
    }
}
function hex(n) {
    return n < 0 ? '-0x' + (-n).toString(16) : '0x' + n.toString(16);
}
/**
 * One basic block's code, a `case` of its region's `switch`. The PC is tracked statically. At
 * run time, `t` is the clock's time at region entry, `c` the cycles run since (so the time is
 * `t + c * CN`), `cf` how many of those are already in `core.cycles`, `budget` how many cycles
 * it may run before reaching the next alarm or the stop time, and `n` the instructions executed
 * before this block.
 */
class BlockGenerator {
    constructor(pc, fetch16, read32) {
        this.fetch16 = fetch16;
        this.read32 = read32;
        this.length = 0;
        this.maxCycles = 0;
        this.ended = false;
        /** Static branch targets (PC register values) */
        this.successors = [];
        this.checkAddrs = [];
        this.checkValues = [];
        this.code = [];
        this.pcRaw = pc;
        this.startPc = pc >>> 0;
        this.addr = (pc & ~1) >>> 0;
    }
    /** The block's `case`. */
    finish() {
        let body = this.code.join('\n');
        // Worst-case cycles left in the block after each instruction (for the checks after a
        // peripheral access)
        body = body.replace(/@@REM(\d+)@@/g, (_, c) => String(this.maxCycles - Number(c) + 1));
        let tail = '';
        if (!this.ended) {
            tail = `pc = ${hex(this.pcRaw >>> 0)};\n`;
        }
        return (`case ${hex(this.startPc)}: {\n` +
            `if (c + ${this.maxCycles + 1} >= budget || n + ${this.length} > maxN) { core.jitBail = true; break; }\n` +
            `${body}\n${tail}n += ${this.length}; continue;\n}`);
    }
    fetch(addr) {
        const value = this.fetch16(addr);
        this.checkAddrs.push(addr);
        this.checkValues.push(value);
        return value;
    }
    /** Exits before the current instruction, for the interpreter to run it. */
    bail() {
        return `{ r[15] = ${hex(this.pcRaw >>> 0)}; core.cycles += c - cf; clock.setNanos(t + c * CN); core.jitBail = true; return n + ${this.length}; }`;
    }
    /** Translates the instruction at `addr`; false if it can't be compiled (the block ends before it). */
    translate() {
        const opcodePC = this.pcRaw & ~1;
        const opcode = this.fetch16(this.addr);
        const P = this.pcRaw + 2; // the PC register while the instruction executes
        let next = P;
        let cycles = 1; // static cycle count (when `dynamic` is false)
        let maxCycles = 1;
        let dynamic = false; // the body adds its own cycles to c
        let end = false;
        let wrote = false; // a store that may hit compiled code: check `z` after it
        let body = '';
        const R = (i) => (i === 15 ? hex(P) : `r[${i}]`);
        const nz = (v) => `core.N = !!(${v} & 0x80000000); core.Z = (${v} & 0xffffffff) === 0;`;
        const nz0 = (v) => `core.N = !!(${v} & 0x80000000); core.Z = ${v} === 0;`;
        const add = (a1, a2, c) => `v = ADD(${a1}, ${a2}, ${c});`;
        const sub = (m, s, b) => `v = SUB(${m}, ${s}, ${b});`;
        const bail = this.bail();
        const k = this.length + 1; // instructions done after this one
        // After a bus access: it may have raised an interrupt, scheduled an alarm or changed code.
        // Finish the instruction as the interpreter would (tick the clock), and return unless the
        // rest of the block can still run uninterrupted.
        const post = `budget = (Math.min(stop, clock.nextAlarmNanos) - t) / CN; ` +
            `if (core.interruptsUpdated || R.dead || c + @@REM@@ >= budget) { ` +
            `r[15] = ${hex(P >>> 0)}; core.cycles += c - cf; clock.tick((c - cf) * CN); return n + ${k}; }`;
        // Loads (`A`: the unwrapped address, as the interpreter computes it). Bus accesses get the
        // PC, cycle count so far and time.
        const load = (bits, Rt, sx = false) => {
            dynamic = true;
            maxCycles = 4;
            const w = (e) => (!sx ? e : `(${e} << ${32 - bits}) >> ${32 - bits}`);
            return (`v = L${bits}(A); if (v < 0) { v = RD(clock, ${bits}, A, ${hex(P >>> 0)}, c - cf, t + c * CN); ` +
                `cf = c; r[${Rt}] = ${w('v')}; c += core.jitCycles; ${post} } else { r[${Rt}] = ${w('v')}; c += 2; }`);
        };
        const load32 = (Rt) => load(32, Rt);
        const load16 = (Rt, sx) => load(16, Rt, sx);
        const load8 = (Rt, sx) => load(8, Rt, sx);
        // Stores: SRAM directly (stopping after one into a page of compiled code), else the bus
        const store = (bits, value) => {
            dynamic = true;
            maxCycles = 5;
            return (`z = S${bits}(A, ${value}); if (z === 0) c += 2; ` +
                `else if (z > 0) { c += 2; r[15] = ${hex(P >>> 0)}; core.cycles += c - cf; clock.setNanos(t + c * CN); return n + ${k}; } ` +
                `else { WR(clock, ${bits}, A, ${value}, ${hex(P >>> 0)}, c - cf, t + c * CN); cf = c; c += core.jitCycles; ${post} }`);
        };
        // A run of `count` words at `a` (already set) entirely in SRAM / in flash
        const inSram = (count) => `a >= ${hex(RAM)} && a + ${count * 4} <= ${hex(RAM_END)} && !(a & 3)`;
        const inXip = (count) => `a >= ${hex(FLASH)} && a < ${hex(XIP_END)} && !(a & 3) && (a & 0xffffff) + ${count * 4} <= 0x1000000`;
        switch (decodeTable[opcode]) {
            case 1 /* Op.ADCS */: {
                const Rm = (opcode >> 3) & 0x7;
                const Rdn = opcode & 0x7;
                body = `${add(`r[${Rdn}]`, `r[${Rm}]`, 'core.C ? 1 : 0')} r[${Rdn}] = v & 0xffffffff;`;
                break;
            }
            case 2 /* Op.ADD_RD_SP_IMM */: {
                const imm8 = opcode & 0xff;
                const Rd = (opcode >> 8) & 0x7;
                body = `r[${Rd}] = r[13] + ${imm8 << 2};`;
                break;
            }
            case 3 /* Op.ADD_SP_IMM */: {
                const imm32 = (opcode & 0x7f) << 2;
                body = `r[13] = (r[13] + ${imm32}) & ~0x3;`;
                break;
            }
            case 4 /* Op.ADDS_T1 */: {
                const imm3 = (opcode >> 6) & 0x7;
                const Rn = (opcode >> 3) & 0x7;
                const Rd = opcode & 0x7;
                body = `${add(`r[${Rn}]`, `${imm3}`, '0')} r[${Rd}] = v & 0xffffffff;`;
                break;
            }
            case 5 /* Op.ADDS_T2 */: {
                const imm8 = opcode & 0xff;
                const Rdn = (opcode >> 8) & 0x7;
                body = `${add(`r[${Rdn}]`, `${imm8}`, '0')} r[${Rdn}] = v & 0xffffffff;`;
                break;
            }
            case 6 /* Op.ADDS_REG */: {
                const Rm = (opcode >> 6) & 0x7;
                const Rn = (opcode >> 3) & 0x7;
                const Rd = opcode & 0x7;
                body = `${add(`r[${Rn}]`, `r[${Rm}]`, '0')} r[${Rd}] = v & 0xffffffff;`;
                break;
            }
            case 7 /* Op.ADD_REG */: {
                const Rm = (opcode >> 3) & 0xf;
                const Rdn = ((opcode & 0x80) >> 4) | (opcode & 0x7);
                const left = Rdn === 15 ? hex(P + 2) : `r[${Rdn}]`;
                const right = Rm === 15 ? hex(P + 2) : `r[${Rm}]`;
                if (Rdn === 15) {
                    body = `pc = (${left} + ${right}) & ~0x1;`;
                    cycles = maxCycles = 2;
                    end = true;
                }
                else if (Rdn === 13) {
                    body = `r[13] = (${left} + ${right}) & ~0x3;`;
                }
                else {
                    body = `r[${Rdn}] = ${left} + ${right};`;
                }
                break;
            }
            case 8 /* Op.ADR */: {
                const imm8 = opcode & 0xff;
                const Rd = (opcode >> 8) & 0x7;
                body = `r[${Rd}] = ${hex((opcodePC & 0xfffffffc) + 4 + (imm8 << 2))};`;
                break;
            }
            case 9 /* Op.ANDS */: {
                const Rm = (opcode >> 3) & 0x7;
                const Rdn = opcode & 0x7;
                body = `v = r[${Rdn}] & r[${Rm}]; r[${Rdn}] = v; ${nz('v')}`;
                break;
            }
            case 10 /* Op.ASRS_IMM */: {
                const imm5 = (opcode >> 6) & 0x1f;
                const Rm = (opcode >> 3) & 0x7;
                const Rd = opcode & 0x7;
                const shiftN = imm5 ? imm5 : 32;
                const result = shiftN < 32 ? `x >> ${shiftN}` : `(x & 0x80000000) >> 31`;
                body =
                    `x = r[${Rm}]; v = ${result}; r[${Rd}] = v; ${nz('v')} ` +
                        `core.C = x & ${hex(1 << (shiftN - 1))} ? true : false;`;
                break;
            }
            case 11 /* Op.ASRS_REG */: {
                const Rm = (opcode >> 3) & 0x7;
                const Rdn = opcode & 0x7;
                body =
                    `x = r[${Rdn}]; y = (r[${Rm}] & 0xff) < 32 ? r[${Rm}] & 0xff : 32; ` +
                        `v = y < 32 ? x >> y : (x & 0x80000000) >> 31; r[${Rdn}] = v; ${nz('v')} ` +
                        `core.C = y ? !!(x & (1 << (y - 1))) : core.C;`;
                break;
            }
            case 12 /* Op.B_COND */: {
                let imm8 = (opcode & 0xff) << 1;
                const cond = (opcode >> 8) & 0xf;
                if (imm8 & (1 << 8)) {
                    imm8 = (imm8 & 0x1ff) - 0x200;
                }
                const conds = [
                    'core.Z',
                    '!core.Z',
                    'core.C',
                    '!core.C',
                    'core.N',
                    '!core.N',
                    'core.V',
                    '!core.V',
                    '(core.C && !core.Z)',
                    '!(core.C && !core.Z)',
                    '(core.N === core.V)',
                    '(core.N !== core.V)',
                    '(core.N === core.V && !core.Z)',
                    '!(core.N === core.V && !core.Z)',
                ];
                body =
                    `if (${conds[cond]}) { pc = ${hex((P + imm8 + 2) >>> 0)}; c += 2; } ` +
                        `else { pc = ${hex(P >>> 0)}; c += 1; }`;
                this.successors.push((P + imm8 + 2) >>> 0, P >>> 0);
                dynamic = true;
                maxCycles = 2;
                end = true;
                break;
            }
            case 13 /* Op.B */: {
                let imm11 = (opcode & 0x7ff) << 1;
                if (imm11 & (1 << 11)) {
                    imm11 = (imm11 & 0x7ff) - 0x800;
                }
                body = `pc = ${hex((P + imm11 + 2) >>> 0)};`;
                this.successors.push((P + imm11 + 2) >>> 0);
                cycles = maxCycles = 2;
                end = true;
                break;
            }
            case 14 /* Op.BICS */: {
                const Rm = (opcode >> 3) & 0x7;
                const Rdn = opcode & 0x7;
                body = `v = r[${Rdn}] & ~r[${Rm}]; r[${Rdn}] = v; ${nz0('v')}`;
                break;
            }
            case 16 /* Op.WIDE */: {
                const opcode2 = this.fetch16(this.addr + 2);
                if (opcode2 >> 14 === 0b11 && ((opcode2 >> 12) & 0x1) == 1) {
                    // BL
                    const imm11 = opcode2 & 0x7ff;
                    const J2 = (opcode2 >> 11) & 0x1;
                    const J1 = (opcode2 >> 13) & 0x1;
                    const imm10 = opcode & 0x3ff;
                    const S = (opcode >> 10) & 0x1;
                    const I1 = 1 - (S ^ J1);
                    const I2 = 1 - (S ^ J2);
                    const imm32 = ((S ? 0b11111111 : 0) << 24) | ((I1 << 23) | (I2 << 22) | (imm10 << 12) | (imm11 << 1));
                    // (Compiled code only runs while `blTaken` is the default no-op: no hook call.)
                    const lr = ((P + 2) | 0x1) >>> 0;
                    const target = (P + 2 + imm32) >>> 0;
                    body = `r[14] = ${hex(lr)}; pc = ${hex(target)};`;
                    cycles = maxCycles = 3;
                    end = true;
                    // Follow the call, and compile where it returns to (LR without the Thumb bit)
                    this.successors.push(target, (lr & ~1) >>> 0);
                }
                else if (opcode === 0xf3bf &&
                    ((opcode2 & 0xfff0) === 0x8f50 ||
                        (opcode2 & 0xfff0) === 0x8f40 ||
                        (opcode2 & 0xfff0) === 0x8f60)) {
                    // DMB / DSB / ISB
                    next = P + 2;
                    cycles = maxCycles = 3;
                }
                else {
                    return false;
                }
                this.fetch(this.addr + 2);
                break;
            }
            case 17 /* Op.BLX */: {
                const Rm = (opcode >> 3) & 0xf;
                body = `r[14] = ${hex((P | 0x1) >>> 0)}; pc = ${R(Rm)} & ~1;`;
                cycles = maxCycles = 2;
                end = true;
                this.successors.push(((P | 0x1) & ~1) >>> 0);
                break;
            }
            case 18 /* Op.BX */: {
                const Rm = (opcode >> 3) & 0xf;
                body = `v = ${R(Rm)}; if ((v >>> 28) === 0xf) ${bail} pc = v & ~1;`;
                cycles = maxCycles = 2;
                end = true;
                break;
            }
            case 19 /* Op.CMN */: {
                const Rm = (opcode >> 3) & 0x7;
                const Rn = opcode & 0x7;
                body = add(`r[${Rn}]`, `r[${Rm}]`, '0');
                break;
            }
            case 20 /* Op.CMP_IMM */: {
                const Rn = (opcode >> 8) & 0x7;
                const imm8 = opcode & 0xff;
                body = sub(`r[${Rn}]`, `${imm8}`, '0');
                break;
            }
            case 21 /* Op.CMP_REG */: {
                const Rm = (opcode >> 3) & 0x7;
                const Rn = opcode & 0x7;
                body = sub(`r[${Rn}]`, `r[${Rm}]`, '0');
                break;
            }
            case 22 /* Op.CMP_REG_T2 */: {
                const Rm = (opcode >> 3) & 0xf;
                const Rn = ((opcode >> 4) & 0x8) | (opcode & 0x7);
                body = sub(R(Rn), R(Rm), '0');
                break;
            }
            case 25 /* Op.EORS */: {
                const Rm = (opcode >> 3) & 0x7;
                const Rdn = opcode & 0x7;
                body = `v = r[${Rm}] ^ r[${Rdn}]; r[${Rdn}] = v; ${nz0('v')}`;
                break;
            }
            case 26 /* Op.LDMIA */: {
                const Rn = (opcode >> 8) & 0x7;
                const regList = opcode & 0xff;
                const count = bitCount9[regList];
                const loads = (arr, index) => {
                    let s = '';
                    let k = 0;
                    for (let i = 0; i < 8; i++) {
                        if (regList & (1 << i)) {
                            s += `r[${i}] = ${arr}[${index} + ${k++}]; `;
                        }
                    }
                    return s;
                };
                body =
                    `A = r[${Rn}]; a = A >>> 0; ` +
                        `if (${inSram(count)}) { x = (a - ${hex(RAM)}) >>> 2; ${loads('s32', 'x')}} ` +
                        `else if (${inXip(count)}) { x = (a & 0xffffff) >>> 2; ${loads('f32', 'x')}} ` +
                        `else ${bail} ` +
                        (regList & (1 << Rn) ? '' : `r[${Rn}] = A + ${count * 4};`);
                cycles = maxCycles = 1 + count;
                break;
            }
            case 27 /* Op.LDR_IMM */: {
                const imm5 = ((opcode >> 6) & 0x1f) << 2;
                const Rn = (opcode >> 3) & 0x7;
                const Rt = opcode & 0x7;
                body = `A = r[${Rn}] + ${imm5}; ${load32(Rt)}`;
                cycles = maxCycles = 2;
                break;
            }
            case 28 /* Op.LDR_SP_IMM */: {
                const Rt = (opcode >> 8) & 0x7;
                const imm8 = opcode & 0xff;
                body = `A = r[13] + ${imm8 << 2}; ${load32(Rt)}`;
                cycles = maxCycles = 2;
                break;
            }
            case 29 /* Op.LDR_LIT */: {
                const imm8 = (opcode & 0xff) << 2;
                const Rt = (opcode >> 8) & 7;
                const addr = (((P + 2) & 0xfffffffc) + imm8) >>> 0;
                if (addr < ROM_END - 3 || (addr >= FLASH && addr + 4 <= FLASH_END)) {
                    // Literal pools in the bootrom and flash are constants (re-checked with the code)
                    const value = this.read32(addr);
                    this.checkAddrs.push(addr + 1);
                    this.checkValues.push(value);
                    body = `r[${Rt}] = ${hex(value)};`;
                }
                else if (addr >= RAM && addr + 4 <= RAM_END) {
                    body = `r[${Rt}] = s32[${hex((addr - RAM) >>> 2)}];`;
                }
                else {
                    return false;
                }
                cycles = maxCycles = 2;
                break;
            }
            case 30 /* Op.LDR_REG */: {
                const Rm = (opcode >> 6) & 0x7;
                const Rn = (opcode >> 3) & 0x7;
                const Rt = opcode & 0x7;
                body = `A = r[${Rm}] + r[${Rn}]; ${load32(Rt)}`;
                cycles = maxCycles = 2;
                break;
            }
            case 31 /* Op.LDRB_IMM */: {
                const imm5 = (opcode >> 6) & 0x1f;
                const Rn = (opcode >> 3) & 0x7;
                const Rt = opcode & 0x7;
                body = `A = r[${Rn}] + ${imm5}; ${load8(Rt, false)}`;
                cycles = maxCycles = 2;
                break;
            }
            case 32 /* Op.LDRB_REG */: {
                const Rm = (opcode >> 6) & 0x7;
                const Rn = (opcode >> 3) & 0x7;
                const Rt = opcode & 0x7;
                body = `A = r[${Rm}] + r[${Rn}]; ${load8(Rt, false)}`;
                cycles = maxCycles = 2;
                break;
            }
            case 33 /* Op.LDRH_IMM */: {
                const imm5 = (opcode >> 6) & 0x1f;
                const Rn = (opcode >> 3) & 0x7;
                const Rt = opcode & 0x7;
                body = `A = r[${Rn}] + ${imm5 << 1}; ${load16(Rt, false)}`;
                cycles = maxCycles = 2;
                break;
            }
            case 34 /* Op.LDRH_REG */: {
                const Rm = (opcode >> 6) & 0x7;
                const Rn = (opcode >> 3) & 0x7;
                const Rt = opcode & 0x7;
                body = `A = r[${Rm}] + r[${Rn}]; ${load16(Rt, false)}`;
                cycles = maxCycles = 2;
                break;
            }
            case 35 /* Op.LDRSB */: {
                const Rm = (opcode >> 6) & 0x7;
                const Rn = (opcode >> 3) & 0x7;
                const Rt = opcode & 0x7;
                body = `A = r[${Rm}] + r[${Rn}]; ${load8(Rt, true)}`;
                cycles = maxCycles = 2;
                break;
            }
            case 36 /* Op.LDRSH */: {
                const Rm = (opcode >> 6) & 0x7;
                const Rn = (opcode >> 3) & 0x7;
                const Rt = opcode & 0x7;
                body = `A = r[${Rm}] + r[${Rn}]; ${load16(Rt, true)}`;
                cycles = maxCycles = 2;
                break;
            }
            case 37 /* Op.LSLS_IMM */: {
                const imm5 = (opcode >> 6) & 0x1f;
                const Rm = (opcode >> 3) & 0x7;
                const Rd = opcode & 0x7;
                body =
                    `x = r[${Rm}]; v = x << ${imm5}; r[${Rd}] = v; ${nz0('v')}` +
                        (imm5 ? ` core.C = !!(x & ${hex(1 << (32 - imm5))});` : '');
                break;
            }
            case 38 /* Op.LSLS_REG */: {
                const Rm = (opcode >> 3) & 0x7;
                const Rdn = opcode & 0x7;
                body =
                    `x = r[${Rdn}]; y = r[${Rm}] & 0xff; v = y >= 32 ? 0 : x << y; r[${Rdn}] = v; ${nz0('v')} ` + `core.C = y ? y <= 32 && !!(x & (1 << (32 - y))) : core.C;`;
                break;
            }
            case 39 /* Op.LSRS_IMM */: {
                const imm5 = (opcode >> 6) & 0x1f;
                const Rm = (opcode >> 3) & 0x7;
                const Rd = opcode & 0x7;
                body =
                    `x = r[${Rm}]; v = ${imm5 ? `x >>> ${imm5}` : '0'}; r[${Rd}] = v; ${nz0('v')} ` +
                        `core.C = !!((x >>> ${imm5 ? imm5 - 1 : 31}) & 0x1);`;
                break;
            }
            case 40 /* Op.LSRS_REG */: {
                const Rm = (opcode >> 3) & 0x7;
                const Rdn = opcode & 0x7;
                body =
                    `y = r[${Rm}] & 0xff; x = r[${Rdn}]; v = y < 32 ? x >>> y : 0; r[${Rdn}] = v; ${nz0('v')} ` + `core.C = y ? y <= 32 && !!((x >>> (y - 1)) & 0x1) : core.C;`;
                break;
            }
            case 41 /* Op.MOV */: {
                const Rm = (opcode >> 3) & 0xf;
                const Rd = ((opcode >> 4) & 0x8) | (opcode & 0x7);
                const value = Rm === 15 ? hex(P + 2) : `r[${Rm}]`;
                if (Rd === 15) {
                    body = `pc = ${value} & ~1;`;
                    cycles = maxCycles = 2;
                    end = true;
                }
                else if (Rd === 13) {
                    body = `r[13] = ${value} & ~3;`;
                }
                else {
                    body = `r[${Rd}] = ${value};`;
                }
                break;
            }
            case 42 /* Op.MOVS */: {
                const value = opcode & 0xff;
                const Rd = (opcode >> 8) & 7;
                body = `r[${Rd}] = ${value}; core.N = false; core.Z = ${value === 0};`;
                break;
            }
            case 43 /* Op.MULS */: {
                const Rn = (opcode >> 3) & 0x7;
                const Rdm = opcode & 0x7;
                body = `v = Math.imul(r[${Rn}], r[${Rdm}]); r[${Rdm}] = v; ${nz('v')}`;
                break;
            }
            case 44 /* Op.MVNS */: {
                const Rm = (opcode >> 3) & 7;
                const Rd = opcode & 7;
                body = `v = ~r[${Rm}]; r[${Rd}] = v; ${nz0('v')}`;
                break;
            }
            case 45 /* Op.ORRS */: {
                const Rm = (opcode >> 3) & 0x7;
                const Rdn = opcode & 0x7;
                body = `v = r[${Rdn}] | r[${Rm}]; r[${Rdn}] = v; ${nz('v')}`;
                break;
            }
            case 46 /* Op.POP */: {
                const P_ = (opcode >> 8) & 1;
                const count = bitCount9[opcode & 0xff];
                let s = '';
                let k = 0;
                for (let i = 0; i <= 7; i++) {
                    if (opcode & (1 << i)) {
                        s += `r[${i}] = s32[x + ${k++}]; `;
                    }
                }
                body = `A = r[13]; a = A >>> 0; if (!(${inSram(count + P_)})) ${bail} x = (a - ${hex(RAM)}) >>> 2; `;
                if (P_) {
                    body +=
                        `v = s32[x + ${count}]; if ((v >>> 28) === 0xf) ${bail} ${s}` +
                            `r[13] = (A + ${count * 4 + 4}) & ~0x3; pc = v & ~1;`;
                    cycles = maxCycles = 1 + count + 2;
                    end = true;
                }
                else {
                    body += `${s}r[13] = (A + ${count * 4}) & ~0x3;`;
                    cycles = maxCycles = 1 + count;
                }
                break;
            }
            case 47 /* Op.PUSH */: {
                const bitCount = bitCount9[opcode & 0x1ff];
                const low = bitCount9[opcode & 0xff];
                let s = '';
                let k = 0;
                for (let i = 0; i <= 7; i++) {
                    if (opcode & (1 << i)) {
                        s += `s32[x + ${k++}] = r[${i}]; `;
                    }
                }
                if (opcode & (1 << 8)) {
                    s += `s32[x + ${k++}] = r[14]; `;
                }
                wrote = true;
                body =
                    `A = r[13] - ${4 * bitCount}; a = A >>> 0; if (!(${inSram(bitCount)})) ${bail} ` +
                        `x = (a - ${hex(RAM)}) >>> 2; ${s}` +
                        `z = sc[(a - ${hex(RAM)}) >>> ${PAGE_SHIFT}] | sc[(a + ${4 * bitCount - 1} - ${hex(RAM)}) >>> ${PAGE_SHIFT}]; ` +
                        `if (z) { core.jitCodeWritten(a); core.jitCodeWritten(a + ${4 * bitCount - 1}); } ` +
                        `r[13] = (r[13] - ${4 * bitCount}) & ~0x3;`;
                cycles = maxCycles = 1 + low;
                break;
            }
            case 48 /* Op.REV */: {
                const Rm = (opcode >> 3) & 0x7;
                const Rd = opcode & 0x7;
                body =
                    `x = r[${Rm}]; r[${Rd}] = ((x & 0xff) << 24) | (((x >> 8) & 0xff) << 16) | ` +
                        `(((x >> 16) & 0xff) << 8) | ((x >> 24) & 0xff);`;
                break;
            }
            case 49 /* Op.REV16 */: {
                const Rm = (opcode >> 3) & 0x7;
                const Rd = opcode & 0x7;
                body =
                    `x = r[${Rm}]; r[${Rd}] = (((x >> 16) & 0xff) << 24) | (((x >> 24) & 0xff) << 16) | ` +
                        `((x & 0xff) << 8) | ((x >> 8) & 0xff);`;
                break;
            }
            case 50 /* Op.REVSH */: {
                const Rm = (opcode >> 3) & 0x7;
                const Rd = opcode & 0x7;
                body = `x = r[${Rm}]; r[${Rd}] = ((((x & 0xff) << 8) | ((x >> 8) & 0xff)) << 16) >> 16;`;
                break;
            }
            case 51 /* Op.ROR */: {
                const Rm = (opcode >> 3) & 0x7;
                const Rdn = opcode & 0x7;
                body =
                    `x = r[${Rdn}]; y = r[${Rm}] & 0xff; z = y % 32; v = (x >>> z) | (x << (32 - z)); ` +
                        `r[${Rdn}] = v; ${nz0('v')} core.C = y ? !!(v & 0x80000000) : core.C;`;
                break;
            }
            case 52 /* Op.NEGS */: {
                const Rn = (opcode >> 3) & 0x7;
                const Rd = opcode & 0x7;
                body = `${sub('0', `r[${Rn}]`, '0')} r[${Rd}] = v;`;
                break;
            }
            case 53 /* Op.NOP */:
                break;
            case 54 /* Op.SBCS */: {
                const Rm = (opcode >> 3) & 0x7;
                const Rdn = opcode & 0x7;
                body = `${sub(`r[${Rdn}]`, `r[${Rm}]`, 'core.C ? 0 : 1')} r[${Rdn}] = v;`;
                break;
            }
            case 56 /* Op.STMIA */: {
                const Rn = (opcode >> 8) & 0x7;
                const regList = opcode & 0xff;
                const count = bitCount9[regList];
                let s = '';
                let k = 0;
                for (let i = 0; i < 8; i++) {
                    if (regList & (1 << i)) {
                        s += `s32[x + ${k++}] = r[${i}]; `;
                    }
                }
                wrote = true;
                body =
                    `A = r[${Rn}]; a = A >>> 0; if (!(${inSram(count)})) ${bail} x = (a - ${hex(RAM)}) >>> 2; ${s}` +
                        `z = sc[(a - ${hex(RAM)}) >>> ${PAGE_SHIFT}] | sc[(a + ${4 * count - 1} - ${hex(RAM)}) >>> ${PAGE_SHIFT}]; ` +
                        `if (z) { core.jitCodeWritten(a); core.jitCodeWritten(a + ${4 * count - 1}); } ` +
                        (regList & (1 << Rn) ? '' : `r[${Rn}] = A + ${count * 4};`);
                cycles = maxCycles = 1 + count;
                break;
            }
            case 57 /* Op.STR_IMM */: {
                const imm5 = ((opcode >> 6) & 0x1f) << 2;
                const Rn = (opcode >> 3) & 0x7;
                const Rt = opcode & 0x7;
                body = `A = r[${Rn}] + ${imm5}; ${store(32, `r[${Rt}]`)}`;
                cycles = maxCycles = 2;
                break;
            }
            case 58 /* Op.STR_SP_IMM */: {
                const Rt = (opcode >> 8) & 0x7;
                const imm8 = opcode & 0xff;
                body = `A = r[13] + ${imm8 << 2}; ${store(32, `r[${Rt}]`)}`;
                cycles = maxCycles = 2;
                break;
            }
            case 59 /* Op.STR_REG */: {
                const Rm = (opcode >> 6) & 0x7;
                const Rn = (opcode >> 3) & 0x7;
                const Rt = opcode & 0x7;
                body = `A = r[${Rm}] + r[${Rn}]; ${store(32, `r[${Rt}]`)}`;
                cycles = maxCycles = 2;
                break;
            }
            case 60 /* Op.STRB_IMM */: {
                const imm5 = (opcode >> 6) & 0x1f;
                const Rn = (opcode >> 3) & 0x7;
                const Rt = opcode & 0x7;
                body = `A = r[${Rn}] + ${imm5}; ${store(8, `r[${Rt}]`)}`;
                cycles = maxCycles = 2;
                break;
            }
            case 61 /* Op.STRB_REG */: {
                const Rm = (opcode >> 6) & 0x7;
                const Rn = (opcode >> 3) & 0x7;
                const Rt = opcode & 0x7;
                body = `A = r[${Rm}] + r[${Rn}]; ${store(8, `r[${Rt}]`)}`;
                cycles = maxCycles = 2;
                break;
            }
            case 62 /* Op.STRH_IMM */: {
                const imm5 = ((opcode >> 6) & 0x1f) << 1;
                const Rn = (opcode >> 3) & 0x7;
                const Rt = opcode & 0x7;
                body = `A = r[${Rn}] + ${imm5}; ${store(16, `r[${Rt}]`)}`;
                cycles = maxCycles = 2;
                break;
            }
            case 63 /* Op.STRH_REG */: {
                const Rm = (opcode >> 6) & 0x7;
                const Rn = (opcode >> 3) & 0x7;
                const Rt = opcode & 0x7;
                body = `A = r[${Rm}] + r[${Rn}]; ${store(16, `r[${Rt}]`)}`;
                cycles = maxCycles = 2;
                break;
            }
            case 64 /* Op.SUB_SP_IMM */: {
                const imm32 = (opcode & 0x7f) << 2;
                body = `r[13] = (r[13] - ${imm32}) & ~0x3;`;
                break;
            }
            case 65 /* Op.SUBS_T1 */: {
                const imm3 = (opcode >> 6) & 0x7;
                const Rn = (opcode >> 3) & 0x7;
                const Rd = opcode & 0x7;
                body = `${sub(`r[${Rn}]`, `${imm3}`, '0')} r[${Rd}] = v;`;
                break;
            }
            case 66 /* Op.SUBS_T2 */: {
                const imm8 = opcode & 0xff;
                const Rdn = (opcode >> 8) & 0x7;
                body = `${sub(`r[${Rdn}]`, `${imm8}`, '0')} r[${Rdn}] = v;`;
                break;
            }
            case 67 /* Op.SUBS_REG */: {
                const Rm = (opcode >> 6) & 0x7;
                const Rn = (opcode >> 3) & 0x7;
                const Rd = opcode & 0x7;
                body = `${sub(`r[${Rn}]`, `r[${Rm}]`, '0')} r[${Rd}] = v;`;
                break;
            }
            case 69 /* Op.SXTB */: {
                const Rm = (opcode >> 3) & 0x7;
                const Rd = opcode & 0x7;
                body = `r[${Rd}] = (r[${Rm}] << 24) >> 24;`;
                break;
            }
            case 70 /* Op.SXTH */: {
                const Rm = (opcode >> 3) & 0x7;
                const Rd = opcode & 0x7;
                body = `r[${Rd}] = (r[${Rm}] << 16) >> 16;`;
                break;
            }
            case 71 /* Op.TST */: {
                const Rm = (opcode >> 3) & 0x7;
                const Rn = opcode & 0x7;
                body = `v = r[${Rn}] & r[${Rm}]; ${nz0('v')}`;
                break;
            }
            case 73 /* Op.UXTB */: {
                const Rm = (opcode >> 3) & 0x7;
                const Rd = opcode & 0x7;
                body = `r[${Rd}] = r[${Rm}] & 0xff;`;
                break;
            }
            case 74 /* Op.UXTH */: {
                const Rm = (opcode >> 3) & 0x7;
                const Rd = opcode & 0x7;
                body = `r[${Rd}] = r[${Rm}] & 0xffff;`;
                break;
            }
            default:
                // BKPT, UDF, SVC, CPSID/CPSIE, SEV, YIELD, WFE, WFI, undefined: the interpreter's
                return false;
        }
        this.checkAddrs.push(this.addr);
        this.checkValues.push(opcode);
        const index = this.length;
        let s = `// ${hex(this.addr)}: ${hex(opcode)}\n${body}`;
        if (!dynamic) {
            s += ` c += ${cycles};`;
        }
        if (wrote) {
            // A store into a page of compiled code may have changed what comes next: stop here.
            s += ` if (z) { r[15] = ${hex(next >>> 0)}; core.cycles += c - cf; clock.setNanos(t + c * CN); return n + ${index + 1}; }`;
        }
        this.maxCycles += maxCycles;
        // (cycles the rest of the block can take, filled in by `finish`)
        s = s.replace('@@REM@@', `@@REM${this.maxCycles}@@`);
        this.code.push(s);
        this.length++;
        const size = next - P + 2;
        this.addr += size;
        this.pcRaw += size;
        if (end) {
            this.ended = true;
        }
        return true;
    }
}
