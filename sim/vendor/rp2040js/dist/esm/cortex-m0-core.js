import { MAX_HARDWARE_IRQ } from './irq.js';
import { APB_START_ADDRESS, FLASH_END_ADDRESS, FLASH_START_ADDRESS, RAM_START_ADDRESS, SIO_START_ADDRESS, } from './rp2040.js';
import { bitCount9, decodeTable, FLASH_SIZE, SRAM_SIZE } from './thumb-decode.js';
import { PAGE_SHIFT, ThumbJIT } from './thumb-jit.js';
/* eslint-disable @typescript-eslint/no-unused-vars */
const EXC_RESET = 1;
const EXC_NMI = 2;
const EXC_HARDFAULT = 3;
const EXC_SVCALL = 11;
const EXC_PENDSV = 14;
const EXC_SYSTICK = 15;
const SYSM_APSR = 0;
const SYSM_IAPSR = 1;
const SYSM_EAPSR = 2;
const SYSM_XPSR = 3;
const SYSM_IPSR = 5;
const SYSM_EPSR = 6;
const SYSM_IEPSR = 7;
export const SYSM_MSP = 8;
export const SYSM_PSP = 9;
export const SYSM_PRIMASK = 16;
export const SYSM_CONTROL = 20;
/* eslint-enable @typescript-eslint/no-unused-vars */
// Lowest possible exception priority
const LOWEST_PRIORITY = 4;
var ExecutionMode;
(function (ExecutionMode) {
    ExecutionMode[ExecutionMode["Mode_Thread"] = 0] = "Mode_Thread";
    ExecutionMode[ExecutionMode["Mode_Handler"] = 1] = "Mode_Handler";
})(ExecutionMode || (ExecutionMode = {}));
function signExtend8(value) {
    return (value << 24) >> 24;
}
function signExtend16(value) {
    return (value << 16) >> 16;
}
function noBlTakenHook(core, blx) {
    void core; // surpress unused variable warnings
    void blx;
}
const spRegister = 13;
const pcRegister = 15;
var StackPointerBank;
(function (StackPointerBank) {
    StackPointerBank[StackPointerBank["SPmain"] = 0] = "SPmain";
    StackPointerBank[StackPointerBank["SPprocess"] = 1] = "SPprocess";
})(StackPointerBank || (StackPointerBank = {}));
const LOG_NAME = 'CortexM0Core';
export class CortexM0Core {
    constructor(rp2040) {
        this.rp2040 = rp2040;
        this.registers = new Uint32Array(16);
        this.bankedSP = 0;
        this.cycles = 0;
        this.eventRegistered = false;
        this.waiting = false;
        // APSR fields
        this.N = false;
        this.C = false;
        this.Z = false;
        this.V = false;
        // How many bytes to rewind the last break instruction
        this.breakRewind = 0;
        // PRIMASK fields
        this.PM = false;
        // CONTROL fields
        this.SPSEL = StackPointerBank.SPmain;
        this.nPRIV = false;
        this.currentMode = ExecutionMode.Mode_Thread;
        this.IPSR = 0;
        this.interruptNMIMask = 0;
        this.pendingInterrupts = 0;
        this.enabledInterrupts = 0;
        this.interruptPriorities = [0xffffffff, 0x0, 0x0, 0x0];
        this.pendingNMI = false;
        this.pendingPendSV = false;
        this.pendingSVCall = false;
        this.pendingSystick = false;
        this.interruptsUpdated = false;
        this.VTOR = 0;
        this.SHPR2 = 0;
        this.SHPR3 = 0;
        /**
         * Hook to listen for function calls - branch-link (BL/BLX) instructions. (While it is set,
         * the block compiler stays off: compiled code doesn't call it.)
         */
        this.blTaken = noBlTakenHook;
        /** The block compiler, when enabled (see `enableJIT`) */
        this.jit = null;
        /** Set by compiled code that stopped before an instruction it leaves to the interpreter */
        this.jitBail = false;
        /** For compiled code: the clock's time, and when to stop */
        this.jitTime = 0;
        this.jitStop = 0;
        /** For compiled code: the cycles of a load or store it left to the bus */
        this.jitCycles = 0;
        /** Per 256-byte SRAM page: set while compiled code was read from it */
        this.sramCodePages = new Uint8Array(SRAM_SIZE >> PAGE_SHIFT);
        const { sram, flash } = rp2040;
        this.sram8 = sram;
        this.sram16 = new Uint16Array(sram.buffer, sram.byteOffset, sram.length >> 1);
        this.sram32 = new Uint32Array(sram.buffer, sram.byteOffset, sram.length >> 2);
        this.flash8 = flash;
        this.flash16 = new Uint16Array(flash.buffer, flash.byteOffset, flash.length >> 1);
        this.flash32 = new Uint32Array(flash.buffer, flash.byteOffset, flash.length >> 2);
        this.SP = 0xfffffffc;
        this.bankedSP = 0xfffffffc;
    }
    get logger() {
        return this.rp2040.logger;
    }
    reset() {
        if (this.jit) {
            this.jit.invalidateAll();
        }
        this.jitBail = false;
        this.SP = this.rp2040.readUint32(this.VTOR);
        this.PC = this.rp2040.readUint32(this.VTOR + 4) & 0xfffffffe;
        this.cycles = 0;
    }
    get SP() {
        return this.registers[13];
    }
    set SP(value) {
        this.registers[13] = value & ~0x3;
    }
    get LR() {
        return this.registers[14];
    }
    set LR(value) {
        this.registers[14] = value;
    }
    get PC() {
        return this.registers[15];
    }
    set PC(value) {
        this.registers[15] = value;
    }
    get APSR() {
        return ((this.N ? 0x80000000 : 0) |
            (this.Z ? 0x40000000 : 0) |
            (this.C ? 0x20000000 : 0) |
            (this.V ? 0x10000000 : 0));
    }
    set APSR(value) {
        this.N = !!(value & 0x80000000);
        this.Z = !!(value & 0x40000000);
        this.C = !!(value & 0x20000000);
        this.V = !!(value & 0x10000000);
    }
    get xPSR() {
        return this.APSR | this.IPSR | (1 << 24);
    }
    set xPSR(value) {
        this.APSR = value;
        this.IPSR = value & 0x3f;
    }
    checkCondition(cond) {
        // Evaluate base condition.
        let result = false;
        switch (cond >> 1) {
            case 0b000:
                result = this.Z;
                break;
            case 0b001:
                result = this.C;
                break;
            case 0b010:
                result = this.N;
                break;
            case 0b011:
                result = this.V;
                break;
            case 0b100:
                result = this.C && !this.Z;
                break;
            case 0b101:
                result = this.N === this.V;
                break;
            case 0b110:
                result = this.N === this.V && !this.Z;
                break;
            case 0b111:
                result = true;
                break;
        }
        return cond & 0b1 && cond != 0b1111 ? !result : result;
    }
    // Memory access. SRAM and flash (XIP) are read and written straight from their arrays;
    // everything else goes through the RP2040's address decoding. Same results either way.
    /**
     * Turns the block compiler on or off. With it on, `executeBatch` runs hot code as compiled
     * JavaScript; the results are identical to the interpreter's.
     */
    enableJIT(enabled = true) {
        if (enabled && !this.jit) {
            this.jit = new ThumbJIT(this);
        }
        else if (!enabled && this.jit) {
            this.jit = null;
            this.sramCodePages.fill(0);
        }
        this.jitBail = false;
    }
    /**
     * Forgets all compiled code. Writes through the bus are tracked, but call this after
     * changing code by writing `rp2040.flash`, `rp2040.sram` or `rp2040.bootrom` directly
     * while the block compiler is on.
     */
    invalidateCompiledCode() {
        if (this.jit) {
            this.jit.invalidateAll();
        }
    }
    /** Memory at `address` was written through the bus: forget code compiled from it. */
    jitCodeWritten(address) {
        if (this.jit) {
            this.jit.codeWritten(address);
        }
    }
    /** Instruction fetch: a halfword-aligned read of the code at `address`. */
    fetchUint16(address) {
        const a = address >>> 0;
        if (a >= FLASH_START_ADDRESS && a < FLASH_START_ADDRESS + FLASH_SIZE && !(a & 1)) {
            return this.flash16[(a - FLASH_START_ADDRESS) >>> 1];
        }
        if (a >= RAM_START_ADDRESS && a < RAM_START_ADDRESS + SRAM_SIZE && !(a & 1)) {
            return this.sram16[(a - RAM_START_ADDRESS) >>> 1];
        }
        return this.rp2040.readUint16(address);
    }
    readUint32(address) {
        const a = address >>> 0;
        if (!(a & 3)) {
            if (a >= RAM_START_ADDRESS && a < RAM_START_ADDRESS + SRAM_SIZE) {
                return this.sram32[(a - RAM_START_ADDRESS) >>> 2];
            }
            // XIP and its three mirrors (0x10000000..0x13ffffff)
            if (a >= FLASH_START_ADDRESS && a < FLASH_END_ADDRESS) {
                return this.flash32[(a & 0x00ffffff) >>> 2];
            }
        }
        return this.rp2040.readUint32(address);
    }
    readUint16(address) {
        const a = address >>> 0;
        if (!(a & 1)) {
            if (a >= RAM_START_ADDRESS && a < RAM_START_ADDRESS + SRAM_SIZE) {
                return this.sram16[(a - RAM_START_ADDRESS) >>> 1];
            }
            if (a >= FLASH_START_ADDRESS && a < FLASH_START_ADDRESS + FLASH_SIZE) {
                return this.flash16[(a - FLASH_START_ADDRESS) >>> 1];
            }
        }
        return this.rp2040.readUint16(address);
    }
    readUint8(address) {
        const a = address >>> 0;
        if (a >= RAM_START_ADDRESS && a < RAM_START_ADDRESS + SRAM_SIZE) {
            return this.sram8[a - RAM_START_ADDRESS];
        }
        if (a >= FLASH_START_ADDRESS && a < FLASH_START_ADDRESS + FLASH_SIZE) {
            return this.flash8[a - FLASH_START_ADDRESS];
        }
        return this.rp2040.readUint8(address);
    }
    writeUint32(address, value) {
        const a = address >>> 0;
        if (a >= RAM_START_ADDRESS && a < RAM_START_ADDRESS + SRAM_SIZE && !(a & 3)) {
            this.sram32[(a - RAM_START_ADDRESS) >>> 2] = value;
            if (this.sramCodePages[(a - RAM_START_ADDRESS) >>> PAGE_SHIFT]) {
                this.jitCodeWritten(a);
            }
            return;
        }
        this.rp2040.writeUint32(address, value);
    }
    writeUint16(address, value) {
        const a = address >>> 0;
        if (a >= RAM_START_ADDRESS && a < RAM_START_ADDRESS + SRAM_SIZE && !(a & 1)) {
            this.sram16[(a - RAM_START_ADDRESS) >>> 1] = value;
            if (this.sramCodePages[(a - RAM_START_ADDRESS) >>> PAGE_SHIFT]) {
                this.jitCodeWritten(a);
            }
            return;
        }
        this.rp2040.writeUint16(address, value);
    }
    writeUint8(address, value) {
        const a = address >>> 0;
        if (a >= RAM_START_ADDRESS && a < RAM_START_ADDRESS + SRAM_SIZE) {
            this.sram8[a - RAM_START_ADDRESS] = value;
            if (this.sramCodePages[(a - RAM_START_ADDRESS) >>> PAGE_SHIFT]) {
                this.jitCodeWritten(a);
            }
            return;
        }
        this.rp2040.writeUint8(address, value);
    }
    switchStack(stack) {
        if (this.SPSEL !== stack) {
            const temp = this.SP;
            this.SP = this.bankedSP;
            this.bankedSP = temp;
            this.SPSEL = stack;
        }
    }
    get SPprocess() {
        return this.SPSEL === StackPointerBank.SPprocess ? this.SP : this.bankedSP;
    }
    set SPprocess(value) {
        if (this.SPSEL === StackPointerBank.SPprocess) {
            this.SP = value;
        }
        else {
            this.bankedSP = value >>> 0;
        }
    }
    get SPmain() {
        return this.SPSEL === StackPointerBank.SPmain ? this.SP : this.bankedSP;
    }
    set SPmain(value) {
        if (this.SPSEL === StackPointerBank.SPmain) {
            this.SP = value;
        }
        else {
            this.bankedSP = value >>> 0;
        }
    }
    exceptionEntry(exceptionNumber) {
        // PushStack:
        let framePtr = 0;
        let framePtrAlign = 0;
        if (this.SPSEL && this.currentMode === ExecutionMode.Mode_Thread) {
            framePtrAlign = this.SPprocess & 0b100 ? 1 : 0;
            this.SPprocess = (this.SPprocess - 0x20) & ~0b100;
            framePtr = this.SPprocess;
        }
        else {
            framePtrAlign = this.SPmain & 0b100 ? 1 : 0;
            this.SPmain = (this.SPmain - 0x20) & ~0b100;
            framePtr = this.SPmain;
        }
        /* only the stack locations, not the store order, are architected */
        this.writeUint32(framePtr, this.registers[0]);
        this.writeUint32(framePtr + 0x4, this.registers[1]);
        this.writeUint32(framePtr + 0x8, this.registers[2]);
        this.writeUint32(framePtr + 0xc, this.registers[3]);
        this.writeUint32(framePtr + 0x10, this.registers[12]);
        this.writeUint32(framePtr + 0x14, this.LR);
        this.writeUint32(framePtr + 0x18, this.PC & ~1); // ReturnAddress(ExceptionType);
        this.writeUint32(framePtr + 0x1c, (this.xPSR & ~(1 << 9)) | (framePtrAlign << 9));
        if (this.currentMode == ExecutionMode.Mode_Handler) {
            this.LR = 0xfffffff1;
        }
        else {
            if (!this.SPSEL) {
                this.LR = 0xfffffff9;
            }
            else {
                this.LR = 0xfffffffd;
            }
        }
        // ExceptionTaken:
        this.currentMode = ExecutionMode.Mode_Handler; // Enter Handler Mode, now Privileged
        this.IPSR = exceptionNumber;
        this.switchStack(StackPointerBank.SPmain);
        this.eventRegistered = true;
        const vectorTable = this.VTOR;
        this.PC = this.readUint32(vectorTable + 4 * exceptionNumber);
    }
    exceptionReturn(excReturn) {
        let framePtr = this.SPmain;
        switch (excReturn & 0xf) {
            case 0b0001: // Return to Handler
                this.currentMode = ExecutionMode.Mode_Handler;
                this.switchStack(StackPointerBank.SPmain);
                break;
            case 0b1001: // Return to Thread using Main stack
                this.currentMode = ExecutionMode.Mode_Thread;
                this.switchStack(StackPointerBank.SPmain);
                break;
            case 0b1101: // Return to Thread using Process stack
                framePtr = this.SPprocess;
                this.currentMode = ExecutionMode.Mode_Thread;
                this.switchStack(StackPointerBank.SPprocess);
                break;
            // Assigning CurrentMode to Mode_Thread causes a drop in privilege
            // if CONTROL.nPRIV is set to 1
        }
        // PopStack:
        this.registers[0] = this.readUint32(framePtr); // Stack accesses are performed as Unprivileged accesses if
        this.registers[1] = this.readUint32(framePtr + 0x4); // CONTROL<0>=='1' && EXC_RETURN<3>=='1' Privileged otherwise
        this.registers[2] = this.readUint32(framePtr + 0x8);
        this.registers[3] = this.readUint32(framePtr + 0xc);
        this.registers[12] = this.readUint32(framePtr + 0x10);
        this.LR = this.readUint32(framePtr + 0x14);
        this.PC = this.readUint32(framePtr + 0x18);
        const psr = this.readUint32(framePtr + 0x1c);
        const framePtrAlign = psr & (1 << 9) ? 0b100 : 0;
        switch (excReturn & 0xf) {
            case 0b0001: // Returning to Handler mode
                this.SPmain = (this.SPmain + 0x20) | framePtrAlign;
                break;
            case 0b1001: // Returning to Thread mode using Main stack
                this.SPmain = (this.SPmain + 0x20) | framePtrAlign;
                break;
            case 0b1101: // Returning to Thread mode using Process stack
                this.SPprocess = (this.SPprocess + 0x20) | framePtrAlign;
                break;
        }
        this.APSR = psr & 0xf0000000;
        const forceThread = this.currentMode == ExecutionMode.Mode_Thread && this.nPRIV;
        this.IPSR = forceThread ? 0 : psr & 0x3f;
        this.interruptsUpdated = true;
        // Thumb bit should always be one! EPSR<24> = psr<24>; // Load valid EPSR bits from memory
        this.eventRegistered = true;
        // if CurrentMode == Mode_Thread && SCR.SLEEPONEXIT == '1' then
        // SleepOnExit(); // IMPLEMENTATION DEFINED
    }
    get pendSVPriority() {
        return (this.SHPR3 >> 22) & 0x3;
    }
    get svCallPriority() {
        return this.SHPR2 >>> 30;
    }
    get systickPriority() {
        return this.SHPR3 >>> 30;
    }
    exceptionPriority(n) {
        switch (n) {
            case EXC_RESET:
                return -3;
            case EXC_NMI:
                return -2;
            case EXC_HARDFAULT:
                return -1;
            case EXC_SVCALL:
                return this.svCallPriority;
            case EXC_PENDSV:
                return this.pendSVPriority;
            case EXC_SYSTICK:
                return this.systickPriority;
            default: {
                if (n < 16) {
                    return LOWEST_PRIORITY;
                }
                const intNum = n - 16;
                for (let priority = 0; priority < 4; priority++) {
                    if (this.interruptPriorities[priority] & (1 << intNum)) {
                        return priority;
                    }
                }
                return LOWEST_PRIORITY;
            }
        }
    }
    get vectPending() {
        if (this.pendingNMI) {
            return EXC_NMI;
        }
        const { svCallPriority, systickPriority, pendSVPriority, pendingInterrupts } = this;
        for (let priority = 0; priority < LOWEST_PRIORITY; priority++) {
            const levelInterrupts = pendingInterrupts & this.interruptPriorities[priority];
            if (this.pendingSVCall && priority === svCallPriority) {
                return EXC_SVCALL;
            }
            if (this.pendingPendSV && priority === pendSVPriority) {
                return EXC_PENDSV;
            }
            if (this.pendingSystick && priority === systickPriority) {
                return EXC_SYSTICK;
            }
            if (levelInterrupts) {
                for (let interruptNumber = 0; interruptNumber < 32; interruptNumber++) {
                    if (levelInterrupts & (1 << interruptNumber)) {
                        return 16 + interruptNumber;
                    }
                }
            }
        }
        return 0;
    }
    setInterrupt(irq, value) {
        const irqBit = 1 << irq;
        if (value && !(this.pendingInterrupts & irqBit)) {
            this.pendingInterrupts |= irqBit;
            this.interruptsUpdated = true;
            if (this.waiting && this.checkForInterrupts()) {
                this.waiting = false;
            }
        }
        else if (!value) {
            this.pendingInterrupts &= ~irqBit;
        }
    }
    checkForInterrupts() {
        /* If we're waiting for an interrupt (i.e. WFI/WFE), the ARM says:
           > If PRIMASK.PM is set to 1, an asynchronous exception that has a higher group priority than any
           > active exception results in a WFI instruction exit. If the group priority of the exception is less than or
           > equal to the execution group priority, the exception is ignored.
        */
        const currentPriority = this.waiting
            ? this.PM
                ? this.exceptionPriority(this.IPSR)
                : LOWEST_PRIORITY
            : Math.min(this.exceptionPriority(this.IPSR), this.PM ? 0 : LOWEST_PRIORITY);
        const interruptSet = this.pendingInterrupts & this.enabledInterrupts;
        const { svCallPriority, systickPriority, pendSVPriority } = this;
        if (this.pendingNMI) {
            this.pendingNMI = false;
            this.exceptionEntry(EXC_NMI);
            return true;
        }
        for (let priority = 0; priority < currentPriority; priority++) {
            const levelInterrupts = interruptSet & this.interruptPriorities[priority];
            if (this.pendingSVCall && priority === svCallPriority) {
                this.pendingSVCall = false;
                this.exceptionEntry(EXC_SVCALL);
                return true;
            }
            if (this.pendingPendSV && priority === pendSVPriority) {
                this.pendingPendSV = false;
                this.exceptionEntry(EXC_PENDSV);
                return true;
            }
            if (this.pendingSystick && priority === systickPriority) {
                this.pendingSystick = false;
                this.exceptionEntry(EXC_SYSTICK);
                return true;
            }
            if (levelInterrupts) {
                for (let interruptNumber = 0; interruptNumber < 32; interruptNumber++) {
                    if (levelInterrupts & (1 << interruptNumber)) {
                        if (interruptNumber > MAX_HARDWARE_IRQ) {
                            this.pendingInterrupts &= ~(1 << interruptNumber);
                        }
                        this.exceptionEntry(16 + interruptNumber);
                        return true;
                    }
                }
            }
        }
        this.interruptsUpdated = false;
        return false;
    }
    readSpecialRegister(sysm) {
        switch (sysm) {
            case SYSM_APSR:
                return this.APSR;
            case SYSM_XPSR:
                return this.xPSR;
            case SYSM_IPSR:
                return this.IPSR;
            case SYSM_PRIMASK:
                return this.PM ? 1 : 0;
            case SYSM_MSP:
                return this.SPmain;
            case SYSM_PSP:
                return this.SPprocess;
            case SYSM_CONTROL:
                return (this.SPSEL === StackPointerBank.SPprocess ? 2 : 0) | (this.nPRIV ? 1 : 0);
            default:
                this.logger.warn(LOG_NAME, `MRS with unimplemented SYSm value: ${sysm}`);
                return 0;
        }
    }
    writeSpecialRegister(sysm, value) {
        switch (sysm) {
            case SYSM_APSR:
                this.APSR = value;
                break;
            case SYSM_XPSR:
                this.xPSR = value;
                break;
            case SYSM_IPSR:
                this.IPSR = value;
                break;
            case SYSM_PRIMASK:
                this.PM = !!(value & 1);
                this.interruptsUpdated = true;
                break;
            case SYSM_MSP:
                this.SPmain = value;
                break;
            case SYSM_PSP:
                this.SPprocess = value;
                break;
            case SYSM_CONTROL:
                this.nPRIV = !!(value & 1);
                if (this.currentMode === ExecutionMode.Mode_Thread) {
                    this.switchStack(value & 2 ? StackPointerBank.SPprocess : StackPointerBank.SPmain);
                }
                break;
            default:
                this.logger.warn(LOG_NAME, `MRS with unimplemented SYSm value: ${sysm}`);
                return 0;
        }
    }
    BXWritePC(address) {
        if (this.currentMode == ExecutionMode.Mode_Handler && address >>> 28 == 0b1111) {
            this.exceptionReturn(address & 0x0fffffff);
        }
        else {
            this.PC = address & ~1;
        }
    }
    substractUpdateFlags(minuend, subtrahend, borrow = 0) {
        const result = minuend - subtrahend - borrow;
        this.N = !!(result & 0x80000000);
        this.Z = (result & 0xffffffff) === 0;
        this.C = minuend >= subtrahend + borrow;
        this.V =
            (!!(result & 0x80000000) && !(minuend & 0x80000000) && !!(subtrahend & 0x80000000)) ||
                (!(result & 0x80000000) && !!(minuend & 0x80000000) && !(subtrahend & 0x80000000));
        return result;
    }
    addUpdateFlags(addend1, addend2, carry = 0) {
        const unsignedSum = (addend1 + addend2 + carry) >>> 0;
        const signedSum = (addend1 | 0) + (addend2 | 0) + carry;
        const result = addend1 + addend2 + carry;
        this.N = !!(result & 0x80000000);
        this.Z = (result & 0xffffffff) === 0;
        this.C = result === unsignedSum ? false : true;
        this.V = (result | 0) === signedSum ? false : true;
        return result & 0xffffffff;
    }
    cyclesIO(addr, write = false) {
        addr = addr >>> 0;
        if (addr >= SIO_START_ADDRESS && addr < SIO_START_ADDRESS + 0x10000000) {
            return 0;
        }
        if (addr >= APB_START_ADDRESS && addr < APB_START_ADDRESS + 0x10000000) {
            return write ? 4 : 3;
        }
        return 1;
    }
    /**
     * Executes one instruction and returns the cycles it took. The clock is not advanced:
     * that is the caller's job (see `executeBatch` for a loop that does both).
     */
    executeInstruction() {
        if (this.interruptsUpdated) {
            if (this.checkForInterrupts()) {
                this.waiting = false;
            }
        }
        // ARM Thumb instruction encoding - 16 bits / 2 bytes
        const registers = this.registers;
        const opcodePC = registers[15] & ~1; //ensure no LSB set PC are executed
        const opcode = this.fetchUint16(opcodePC);
        registers[15] += 2;
        let deltaCycles = 1;
        switch (decodeTable[opcode]) {
            case 1 /* Op.ADCS */: {
                const Rm = (opcode >> 3) & 0x7;
                const Rdn = opcode & 0x7;
                registers[Rdn] = this.addUpdateFlags(registers[Rdn], registers[Rm], this.C ? 1 : 0);
                break;
            }
            case 2 /* Op.ADD_RD_SP_IMM */: {
                const imm8 = opcode & 0xff;
                const Rd = (opcode >> 8) & 0x7;
                registers[Rd] = this.SP + (imm8 << 2);
                break;
            }
            case 3 /* Op.ADD_SP_IMM */: {
                const imm32 = (opcode & 0x7f) << 2;
                this.SP += imm32;
                break;
            }
            case 4 /* Op.ADDS_T1 */: {
                const imm3 = (opcode >> 6) & 0x7;
                const Rn = (opcode >> 3) & 0x7;
                const Rd = opcode & 0x7;
                registers[Rd] = this.addUpdateFlags(registers[Rn], imm3);
                break;
            }
            case 5 /* Op.ADDS_T2 */: {
                const imm8 = opcode & 0xff;
                const Rdn = (opcode >> 8) & 0x7;
                registers[Rdn] = this.addUpdateFlags(registers[Rdn], imm8);
                break;
            }
            case 6 /* Op.ADDS_REG */: {
                const Rm = (opcode >> 6) & 0x7;
                const Rn = (opcode >> 3) & 0x7;
                const Rd = opcode & 0x7;
                registers[Rd] = this.addUpdateFlags(registers[Rn], registers[Rm]);
                break;
            }
            case 7 /* Op.ADD_REG */: {
                const Rm = (opcode >> 3) & 0xf;
                const Rdn = ((opcode & 0x80) >> 4) | (opcode & 0x7);
                const leftValue = Rdn === pcRegister ? registers[15] + 2 : registers[Rdn];
                const rightValue = Rm === pcRegister ? registers[15] + 2 : registers[Rm];
                const result = leftValue + rightValue;
                if (Rdn !== spRegister && Rdn !== pcRegister) {
                    registers[Rdn] = result;
                }
                else if (Rdn === pcRegister) {
                    registers[Rdn] = result & ~0x1;
                    deltaCycles++;
                }
                else if (Rdn === spRegister) {
                    registers[Rdn] = result & ~0x3;
                }
                break;
            }
            case 8 /* Op.ADR */: {
                const imm8 = opcode & 0xff;
                const Rd = (opcode >> 8) & 0x7;
                registers[Rd] = (opcodePC & 0xfffffffc) + 4 + (imm8 << 2);
                break;
            }
            case 9 /* Op.ANDS */: {
                const Rm = (opcode >> 3) & 0x7;
                const Rdn = opcode & 0x7;
                const result = registers[Rdn] & registers[Rm];
                registers[Rdn] = result;
                this.N = !!(result & 0x80000000);
                this.Z = (result & 0xffffffff) === 0;
                break;
            }
            case 10 /* Op.ASRS_IMM */: {
                const imm5 = (opcode >> 6) & 0x1f;
                const Rm = (opcode >> 3) & 0x7;
                const Rd = opcode & 0x7;
                const input = registers[Rm];
                const shiftN = imm5 ? imm5 : 32;
                const result = shiftN < 32 ? input >> shiftN : (input & 0x80000000) >> 31;
                registers[Rd] = result;
                this.N = !!(result & 0x80000000);
                this.Z = (result & 0xffffffff) === 0;
                this.C = input & (1 << (shiftN - 1)) ? true : false;
                break;
            }
            case 11 /* Op.ASRS_REG */: {
                const Rm = (opcode >> 3) & 0x7;
                const Rdn = opcode & 0x7;
                const input = registers[Rdn];
                const shiftN = (registers[Rm] & 0xff) < 32 ? registers[Rm] & 0xff : 32;
                const result = shiftN < 32 ? input >> shiftN : (input & 0x80000000) >> 31;
                registers[Rdn] = result;
                this.N = !!(result & 0x80000000);
                this.Z = (result & 0xffffffff) === 0;
                this.C = shiftN ? !!(input & (1 << (shiftN - 1))) : this.C;
                break;
            }
            case 12 /* Op.B_COND */: {
                let imm8 = (opcode & 0xff) << 1;
                const cond = (opcode >> 8) & 0xf;
                if (imm8 & (1 << 8)) {
                    imm8 = (imm8 & 0x1ff) - 0x200;
                }
                if (this.checkCondition(cond)) {
                    registers[15] += imm8 + 2;
                    deltaCycles++;
                }
                break;
            }
            case 13 /* Op.B */: {
                let imm11 = (opcode & 0x7ff) << 1;
                if (imm11 & (1 << 11)) {
                    imm11 = (imm11 & 0x7ff) - 0x800;
                }
                registers[15] += imm11 + 2;
                deltaCycles++;
                break;
            }
            case 14 /* Op.BICS */: {
                const Rm = (opcode >> 3) & 0x7;
                const Rdn = opcode & 0x7;
                const result = (registers[Rdn] &= ~registers[Rm]);
                this.N = !!(result & 0x80000000);
                this.Z = result === 0;
                break;
            }
            case 15 /* Op.BKPT */: {
                const imm8 = opcode & 0xff;
                this.breakRewind = 2;
                this.rp2040.onBreak(imm8);
                break;
            }
            case 17 /* Op.BLX */: {
                const Rm = (opcode >> 3) & 0xf;
                this.LR = registers[15] | 0x1;
                registers[15] = registers[Rm] & ~1;
                deltaCycles++;
                this.blTaken(this, true);
                break;
            }
            case 18 /* Op.BX */: {
                const Rm = (opcode >> 3) & 0xf;
                this.BXWritePC(registers[Rm]);
                deltaCycles++;
                break;
            }
            case 19 /* Op.CMN */: {
                const Rm = (opcode >> 3) & 0x7;
                const Rn = opcode & 0x7;
                this.addUpdateFlags(registers[Rn], registers[Rm]);
                break;
            }
            case 20 /* Op.CMP_IMM */: {
                const Rn = (opcode >> 8) & 0x7;
                const imm8 = opcode & 0xff;
                this.substractUpdateFlags(registers[Rn], imm8);
                break;
            }
            case 21 /* Op.CMP_REG */: {
                const Rm = (opcode >> 3) & 0x7;
                const Rn = opcode & 0x7;
                this.substractUpdateFlags(registers[Rn], registers[Rm]);
                break;
            }
            case 22 /* Op.CMP_REG_T2 */: {
                const Rm = (opcode >> 3) & 0xf;
                const Rn = ((opcode >> 4) & 0x8) | (opcode & 0x7);
                this.substractUpdateFlags(registers[Rn], registers[Rm]);
                break;
            }
            case 23 /* Op.CPSID */:
                this.PM = true;
                break;
            case 24 /* Op.CPSIE */:
                this.PM = false;
                this.interruptsUpdated = true;
                break;
            case 25 /* Op.EORS */: {
                const Rm = (opcode >> 3) & 0x7;
                const Rdn = opcode & 0x7;
                const result = registers[Rm] ^ registers[Rdn];
                registers[Rdn] = result;
                this.N = !!(result & 0x80000000);
                this.Z = result === 0;
                break;
            }
            case 26 /* Op.LDMIA */: {
                const Rn = (opcode >> 8) & 0x7;
                const regList = opcode & 0xff;
                let address = registers[Rn];
                for (let i = 0; i < 8; i++) {
                    if (regList & (1 << i)) {
                        registers[i] = this.readUint32(address);
                        address += 4;
                        deltaCycles++;
                    }
                }
                // Write back
                if (!(regList & (1 << Rn))) {
                    registers[Rn] = address;
                }
                break;
            }
            case 27 /* Op.LDR_IMM */: {
                const imm5 = ((opcode >> 6) & 0x1f) << 2;
                const Rn = (opcode >> 3) & 0x7;
                const Rt = opcode & 0x7;
                const addr = registers[Rn] + imm5;
                deltaCycles += this.cyclesIO(addr);
                registers[Rt] = this.readUint32(addr);
                break;
            }
            case 28 /* Op.LDR_SP_IMM */: {
                const Rt = (opcode >> 8) & 0x7;
                const imm8 = opcode & 0xff;
                const addr = this.SP + (imm8 << 2);
                deltaCycles += this.cyclesIO(addr);
                registers[Rt] = this.readUint32(addr);
                break;
            }
            case 29 /* Op.LDR_LIT */: {
                const imm8 = (opcode & 0xff) << 2;
                const Rt = (opcode >> 8) & 7;
                const nextPC = registers[15] + 2;
                const addr = (nextPC & 0xfffffffc) + imm8;
                deltaCycles += this.cyclesIO(addr);
                registers[Rt] = this.readUint32(addr);
                break;
            }
            case 30 /* Op.LDR_REG */: {
                const Rm = (opcode >> 6) & 0x7;
                const Rn = (opcode >> 3) & 0x7;
                const Rt = opcode & 0x7;
                const addr = registers[Rm] + registers[Rn];
                deltaCycles += this.cyclesIO(addr);
                registers[Rt] = this.readUint32(addr);
                break;
            }
            case 31 /* Op.LDRB_IMM */: {
                const imm5 = (opcode >> 6) & 0x1f;
                const Rn = (opcode >> 3) & 0x7;
                const Rt = opcode & 0x7;
                const addr = registers[Rn] + imm5;
                deltaCycles += this.cyclesIO(addr);
                registers[Rt] = this.readUint8(addr);
                break;
            }
            case 32 /* Op.LDRB_REG */: {
                const Rm = (opcode >> 6) & 0x7;
                const Rn = (opcode >> 3) & 0x7;
                const Rt = opcode & 0x7;
                const addr = registers[Rm] + registers[Rn];
                deltaCycles += this.cyclesIO(addr);
                registers[Rt] = this.readUint8(addr);
                break;
            }
            case 33 /* Op.LDRH_IMM */: {
                const imm5 = (opcode >> 6) & 0x1f;
                const Rn = (opcode >> 3) & 0x7;
                const Rt = opcode & 0x7;
                const addr = registers[Rn] + (imm5 << 1);
                deltaCycles += this.cyclesIO(addr);
                registers[Rt] = this.readUint16(addr);
                break;
            }
            case 34 /* Op.LDRH_REG */: {
                const Rm = (opcode >> 6) & 0x7;
                const Rn = (opcode >> 3) & 0x7;
                const Rt = opcode & 0x7;
                const addr = registers[Rm] + registers[Rn];
                deltaCycles += this.cyclesIO(addr);
                registers[Rt] = this.readUint16(addr);
                break;
            }
            case 35 /* Op.LDRSB */: {
                const Rm = (opcode >> 6) & 0x7;
                const Rn = (opcode >> 3) & 0x7;
                const Rt = opcode & 0x7;
                const addr = registers[Rm] + registers[Rn];
                deltaCycles += this.cyclesIO(addr);
                registers[Rt] = signExtend8(this.readUint8(addr));
                break;
            }
            case 36 /* Op.LDRSH */: {
                const Rm = (opcode >> 6) & 0x7;
                const Rn = (opcode >> 3) & 0x7;
                const Rt = opcode & 0x7;
                const addr = registers[Rm] + registers[Rn];
                deltaCycles += this.cyclesIO(addr);
                registers[Rt] = signExtend16(this.readUint16(addr));
                break;
            }
            case 37 /* Op.LSLS_IMM */: {
                const imm5 = (opcode >> 6) & 0x1f;
                const Rm = (opcode >> 3) & 0x7;
                const Rd = opcode & 0x7;
                const input = registers[Rm];
                const result = input << imm5;
                registers[Rd] = result;
                this.N = !!(result & 0x80000000);
                this.Z = result === 0;
                this.C = imm5 ? !!(input & (1 << (32 - imm5))) : this.C;
                break;
            }
            case 38 /* Op.LSLS_REG */: {
                const Rm = (opcode >> 3) & 0x7;
                const Rdn = opcode & 0x7;
                const input = registers[Rdn];
                const shiftCount = registers[Rm] & 0xff;
                const result = shiftCount >= 32 ? 0 : input << shiftCount;
                registers[Rdn] = result;
                this.N = !!(result & 0x80000000);
                this.Z = result === 0;
                this.C = shiftCount ? shiftCount <= 32 && !!(input & (1 << (32 - shiftCount))) : this.C;
                break;
            }
            case 39 /* Op.LSRS_IMM */: {
                const imm5 = (opcode >> 6) & 0x1f;
                const Rm = (opcode >> 3) & 0x7;
                const Rd = opcode & 0x7;
                const input = registers[Rm];
                const result = imm5 ? input >>> imm5 : 0;
                registers[Rd] = result;
                this.N = !!(result & 0x80000000);
                this.Z = result === 0;
                this.C = !!((input >>> (imm5 ? imm5 - 1 : 31)) & 0x1);
                break;
            }
            case 40 /* Op.LSRS_REG */: {
                const Rm = (opcode >> 3) & 0x7;
                const Rdn = opcode & 0x7;
                const shiftAmount = registers[Rm] & 0xff;
                const input = registers[Rdn];
                const result = shiftAmount < 32 ? input >>> shiftAmount : 0;
                registers[Rdn] = result;
                this.N = !!(result & 0x80000000);
                this.Z = result === 0;
                this.C = shiftAmount
                    ? shiftAmount <= 32 && !!((input >>> (shiftAmount - 1)) & 0x1)
                    : this.C;
                break;
            }
            case 41 /* Op.MOV */: {
                const Rm = (opcode >> 3) & 0xf;
                const Rd = ((opcode >> 4) & 0x8) | (opcode & 0x7);
                let value = Rm === pcRegister ? registers[15] + 2 : registers[Rm];
                if (Rd === pcRegister) {
                    deltaCycles++;
                    value &= ~1;
                }
                else if (Rd === spRegister) {
                    value &= ~3;
                }
                registers[Rd] = value;
                break;
            }
            case 42 /* Op.MOVS */: {
                const value = opcode & 0xff;
                const Rd = (opcode >> 8) & 7;
                registers[Rd] = value;
                this.N = !!(value & 0x80000000);
                this.Z = value === 0;
                break;
            }
            case 43 /* Op.MULS */: {
                const Rn = (opcode >> 3) & 0x7;
                const Rdm = opcode & 0x7;
                const result = Math.imul(registers[Rn], registers[Rdm]);
                registers[Rdm] = result;
                this.N = !!(result & 0x80000000);
                this.Z = (result & 0xffffffff) === 0;
                break;
            }
            case 44 /* Op.MVNS */: {
                const Rm = (opcode >> 3) & 7;
                const Rd = opcode & 7;
                const result = ~registers[Rm];
                registers[Rd] = result;
                this.N = !!(result & 0x80000000);
                this.Z = result === 0;
                break;
            }
            case 45 /* Op.ORRS */: {
                const Rm = (opcode >> 3) & 0x7;
                const Rdn = opcode & 0x7;
                const result = registers[Rdn] | registers[Rm];
                registers[Rdn] = result;
                this.N = !!(result & 0x80000000);
                this.Z = (result & 0xffffffff) === 0;
                break;
            }
            case 46 /* Op.POP */: {
                const P = (opcode >> 8) & 1;
                let address = this.SP;
                for (let i = 0; i <= 7; i++) {
                    if (opcode & (1 << i)) {
                        registers[i] = this.readUint32(address);
                        address += 4;
                        deltaCycles++;
                    }
                }
                if (P) {
                    this.SP = address + 4;
                    this.BXWritePC(this.readUint32(address));
                    deltaCycles += 2;
                }
                else {
                    this.SP = address;
                }
                break;
            }
            case 47 /* Op.PUSH */: {
                const bitCount = bitCount9[opcode & 0x1ff];
                let address = this.SP - 4 * bitCount;
                for (let i = 0; i <= 7; i++) {
                    if (opcode & (1 << i)) {
                        this.writeUint32(address, registers[i]);
                        deltaCycles++;
                        address += 4;
                    }
                }
                if (opcode & (1 << 8)) {
                    this.writeUint32(address, registers[14]);
                }
                this.SP -= 4 * bitCount;
                break;
            }
            case 48 /* Op.REV */: {
                const Rm = (opcode >> 3) & 0x7;
                const Rd = opcode & 0x7;
                const input = registers[Rm];
                registers[Rd] =
                    ((input & 0xff) << 24) |
                        (((input >> 8) & 0xff) << 16) |
                        (((input >> 16) & 0xff) << 8) |
                        ((input >> 24) & 0xff);
                break;
            }
            case 49 /* Op.REV16 */: {
                const Rm = (opcode >> 3) & 0x7;
                const Rd = opcode & 0x7;
                const input = registers[Rm];
                registers[Rd] =
                    (((input >> 16) & 0xff) << 24) |
                        (((input >> 24) & 0xff) << 16) |
                        ((input & 0xff) << 8) |
                        ((input >> 8) & 0xff);
                break;
            }
            case 50 /* Op.REVSH */: {
                const Rm = (opcode >> 3) & 0x7;
                const Rd = opcode & 0x7;
                const input = registers[Rm];
                registers[Rd] = signExtend16(((input & 0xff) << 8) | ((input >> 8) & 0xff));
                break;
            }
            case 51 /* Op.ROR */: {
                const Rm = (opcode >> 3) & 0x7;
                const Rdn = opcode & 0x7;
                const input = registers[Rdn];
                const shiftN = registers[Rm] & 0xff;
                const shift = shiftN % 32;
                const result = (input >>> shift) | (input << (32 - shift));
                registers[Rdn] = result;
                this.N = !!(result & 0x80000000);
                this.Z = result === 0;
                this.C = shiftN ? !!(result & 0x80000000) : this.C;
                break;
            }
            case 52 /* Op.NEGS */: {
                const Rn = (opcode >> 3) & 0x7;
                const Rd = opcode & 0x7;
                registers[Rd] = this.substractUpdateFlags(0, registers[Rn]);
                break;
            }
            case 53 /* Op.NOP */:
                break;
            case 54 /* Op.SBCS */: {
                const Rm = (opcode >> 3) & 0x7;
                const Rdn = opcode & 0x7;
                registers[Rdn] = this.substractUpdateFlags(registers[Rdn], registers[Rm], this.C ? 0 : 1);
                break;
            }
            case 55 /* Op.SEV */:
                this.logger.info(LOG_NAME, 'SEV');
                break;
            case 56 /* Op.STMIA */: {
                const Rn = (opcode >> 8) & 0x7;
                const regList = opcode & 0xff;
                let address = registers[Rn];
                for (let i = 0; i < 8; i++) {
                    if (regList & (1 << i)) {
                        this.writeUint32(address, registers[i]);
                        address += 4;
                        deltaCycles++;
                    }
                }
                // Write back
                if (!(regList & (1 << Rn))) {
                    registers[Rn] = address;
                }
                break;
            }
            case 57 /* Op.STR_IMM */: {
                const imm5 = ((opcode >> 6) & 0x1f) << 2;
                const Rn = (opcode >> 3) & 0x7;
                const Rt = opcode & 0x7;
                const address = registers[Rn] + imm5;
                deltaCycles += this.cyclesIO(address, true);
                this.writeUint32(address, registers[Rt]);
                break;
            }
            case 58 /* Op.STR_SP_IMM */: {
                const Rt = (opcode >> 8) & 0x7;
                const imm8 = opcode & 0xff;
                const address = this.SP + (imm8 << 2);
                deltaCycles += this.cyclesIO(address, true);
                this.writeUint32(address, registers[Rt]);
                break;
            }
            case 59 /* Op.STR_REG */: {
                const Rm = (opcode >> 6) & 0x7;
                const Rn = (opcode >> 3) & 0x7;
                const Rt = opcode & 0x7;
                const address = registers[Rm] + registers[Rn];
                deltaCycles += this.cyclesIO(address, true);
                this.writeUint32(address, registers[Rt]);
                break;
            }
            case 60 /* Op.STRB_IMM */: {
                const imm5 = (opcode >> 6) & 0x1f;
                const Rn = (opcode >> 3) & 0x7;
                const Rt = opcode & 0x7;
                const address = registers[Rn] + imm5;
                deltaCycles += this.cyclesIO(address, true);
                this.writeUint8(address, registers[Rt]);
                break;
            }
            case 61 /* Op.STRB_REG */: {
                const Rm = (opcode >> 6) & 0x7;
                const Rn = (opcode >> 3) & 0x7;
                const Rt = opcode & 0x7;
                const address = registers[Rm] + registers[Rn];
                deltaCycles += this.cyclesIO(address, true);
                this.writeUint8(address, registers[Rt]);
                break;
            }
            case 62 /* Op.STRH_IMM */: {
                const imm5 = ((opcode >> 6) & 0x1f) << 1;
                const Rn = (opcode >> 3) & 0x7;
                const Rt = opcode & 0x7;
                const address = registers[Rn] + imm5;
                deltaCycles += this.cyclesIO(address, true);
                this.writeUint16(address, registers[Rt]);
                break;
            }
            case 63 /* Op.STRH_REG */: {
                const Rm = (opcode >> 6) & 0x7;
                const Rn = (opcode >> 3) & 0x7;
                const Rt = opcode & 0x7;
                const address = registers[Rm] + registers[Rn];
                deltaCycles += this.cyclesIO(address, true);
                this.writeUint16(address, registers[Rt]);
                break;
            }
            case 64 /* Op.SUB_SP_IMM */: {
                const imm32 = (opcode & 0x7f) << 2;
                this.SP -= imm32;
                break;
            }
            case 65 /* Op.SUBS_T1 */: {
                const imm3 = (opcode >> 6) & 0x7;
                const Rn = (opcode >> 3) & 0x7;
                const Rd = opcode & 0x7;
                registers[Rd] = this.substractUpdateFlags(registers[Rn], imm3);
                break;
            }
            case 66 /* Op.SUBS_T2 */: {
                const imm8 = opcode & 0xff;
                const Rdn = (opcode >> 8) & 0x7;
                registers[Rdn] = this.substractUpdateFlags(registers[Rdn], imm8);
                break;
            }
            case 67 /* Op.SUBS_REG */: {
                const Rm = (opcode >> 6) & 0x7;
                const Rn = (opcode >> 3) & 0x7;
                const Rd = opcode & 0x7;
                registers[Rd] = this.substractUpdateFlags(registers[Rn], registers[Rm]);
                break;
            }
            case 68 /* Op.SVC */:
                this.pendingSVCall = true;
                this.interruptsUpdated = true;
                break;
            case 69 /* Op.SXTB */: {
                const Rm = (opcode >> 3) & 0x7;
                const Rd = opcode & 0x7;
                registers[Rd] = signExtend8(registers[Rm]);
                break;
            }
            case 70 /* Op.SXTH */: {
                const Rm = (opcode >> 3) & 0x7;
                const Rd = opcode & 0x7;
                registers[Rd] = signExtend16(registers[Rm]);
                break;
            }
            case 71 /* Op.TST */: {
                const Rm = (opcode >> 3) & 0x7;
                const Rn = opcode & 0x7;
                const result = registers[Rn] & registers[Rm];
                this.N = !!(result & 0x80000000);
                this.Z = result === 0;
                break;
            }
            case 72 /* Op.UDF */: {
                const imm8 = opcode & 0xff;
                this.breakRewind = 2;
                this.rp2040.onBreak(imm8);
                break;
            }
            case 73 /* Op.UXTB */: {
                const Rm = (opcode >> 3) & 0x7;
                const Rd = opcode & 0x7;
                registers[Rd] = registers[Rm] & 0xff;
                break;
            }
            case 74 /* Op.UXTH */: {
                const Rm = (opcode >> 3) & 0x7;
                const Rd = opcode & 0x7;
                registers[Rd] = registers[Rm] & 0xffff;
                break;
            }
            case 75 /* Op.WFE */:
                deltaCycles++;
                if (this.eventRegistered) {
                    this.eventRegistered = false;
                }
                else {
                    this.waiting = true;
                }
                break;
            case 76 /* Op.WFI */:
                deltaCycles++;
                this.waiting = true;
                break;
            case 77 /* Op.YIELD */:
                // do nothing for now. Wait for event!
                this.logger.info(LOG_NAME, 'Yield');
                break;
            case 16 /* Op.WIDE */:
                deltaCycles = this.executeWide(opcode, opcodePC);
                break;
            default: {
                const wide = opcode >> 12 === 0b1111 || opcode >> 11 === 0b11101;
                const opcode2 = wide ? this.readUint16(opcodePC + 2) : 0;
                this.logger.warn(LOG_NAME, `Warning: Instruction at ${opcodePC.toString(16)} is not implemented yet!`);
                this.logger.warn(LOG_NAME, `Opcode: 0x${opcode.toString(16)} (0x${opcode2.toString(16)})`);
            }
        }
        this.cycles += deltaCycles;
        return deltaCycles;
    }
    /** The 32-bit instructions (first halfword 0b11110xxx_xxxxxxxx). PC already points past the first halfword. */
    executeWide(opcode, opcodePC) {
        const opcode2 = this.fetchUint16(opcodePC + 2);
        let deltaCycles = 1;
        // BL
        if (opcode2 >> 14 === 0b11 && ((opcode2 >> 12) & 0x1) == 1) {
            const imm11 = opcode2 & 0x7ff;
            const J2 = (opcode2 >> 11) & 0x1;
            const J1 = (opcode2 >> 13) & 0x1;
            const imm10 = opcode & 0x3ff;
            const S = (opcode >> 10) & 0x1;
            const I1 = 1 - (S ^ J1);
            const I2 = 1 - (S ^ J2);
            const imm32 = ((S ? 0b11111111 : 0) << 24) | ((I1 << 23) | (I2 << 22) | (imm10 << 12) | (imm11 << 1));
            this.LR = (this.PC + 2) | 0x1;
            this.PC += 2 + imm32;
            deltaCycles += 2;
            this.blTaken(this, false);
        }
        // DMB SY
        else if (opcode === 0xf3bf && (opcode2 & 0xfff0) === 0x8f50) {
            this.PC += 2;
            deltaCycles += 2;
        }
        // DSB SY
        else if (opcode === 0xf3bf && (opcode2 & 0xfff0) === 0x8f40) {
            this.PC += 2;
            deltaCycles += 2;
        }
        // ISB SY
        else if (opcode === 0xf3bf && (opcode2 & 0xfff0) === 0x8f60) {
            this.PC += 2;
            deltaCycles += 2;
        }
        // MRS
        else if (opcode === 0b1111001111101111 && opcode2 >> 12 == 0b1000) {
            const SYSm = opcode2 & 0xff;
            const Rd = (opcode2 >> 8) & 0xf;
            this.registers[Rd] = this.readSpecialRegister(SYSm);
            this.PC += 2;
            deltaCycles += 2;
        }
        // MSR
        else if (opcode >> 4 === 0b111100111000 && opcode2 >> 8 == 0b10001000) {
            const SYSm = opcode2 & 0xff;
            const Rn = opcode & 0xf;
            this.writeSpecialRegister(SYSm, this.registers[Rn]);
            this.PC += 2;
            deltaCycles += 2;
        }
        // UDF (Encoding T2)
        else if (opcode >> 4 === 0b111101111111 && opcode2 >> 12 === 0b1010) {
            const imm4 = opcode & 0xf;
            const imm12 = opcode2 & 0xfff;
            this.breakRewind = 4;
            this.rp2040.onBreak((imm4 << 12) | imm12);
            this.PC += 2;
        }
        else {
            this.logger.warn(LOG_NAME, `Warning: Instruction at ${opcodePC.toString(16)} is not implemented yet!`);
            this.logger.warn(LOG_NAME, `Opcode: 0x${opcode.toString(16)} (0x${opcode2.toString(16)})`);
        }
        return deltaCycles;
    }
    /**
     * Runs up to `maxInstructions` instructions, advancing `clock` by each one's cycles
     * (`cycleNanos` per cycle) as it goes, exactly as calling `executeInstruction()` and then
     * `clock.tick(cycles * cycleNanos)` that many times would. Stops early, before an
     * instruction, once the clock reaches `stopNanos`, or after one that leaves the core
     * waiting (WFI/WFE). Returns how many instructions it ran.
     */
    executeBatch(maxInstructions, clock, cycleNanos, stopNanos = Infinity) {
        // Between alarms, ticking the clock only adds to its counter: do that inline, and take
        // the full tick only when an alarm comes due. (An instruction can schedule or cancel an
        // alarm, so the next one is looked up after each.)
        const { registers } = this;
        // Compiled code counts time in whole cycles: it needs whole-nanosecond cycles (125 MHz:
        // 8 ns) and a whole-nanosecond clock; it doesn't call the BL hook, nor an
        // `executeInstruction` replaced to watch every instruction.
        const jit = this.jit &&
            Number.isInteger(cycleNanos) &&
            this.blTaken === noBlTakenHook &&
            this.executeInstruction === CortexM0Core.prototype.executeInstruction
            ? this.jit
            : null;
        if (jit === null) {
            return this.interpretBatch(maxInstructions, clock, cycleNanos, stopNanos);
        }
        let n = 0;
        // The interpreter just ran an instruction that didn't branch: no point looking for
        // compiled code (regions start at branch targets), which also keeps mid-block
        // addresses from being counted as hot.
        let sequential = false;
        while (n < maxInstructions && !this.waiting) {
            const nanos = clock.nanos;
            if (nanos >= stopNanos) {
                break;
            }
            // Compiled code runs only with no interrupt check pending (the interpreter does that
            // before each instruction); it stops short of the next alarm and `stopNanos` itself.
            if (jit &&
                !sequential &&
                !this.interruptsUpdated &&
                !this.jitBail &&
                Number.isInteger(nanos)) {
                const region = jit.regionAt(registers[15]);
                if (region !== null) {
                    this.jitTime = nanos;
                    this.jitStop = stopNanos;
                    const count = region.run(this, registers, clock, cycleNanos, maxInstructions - n);
                    if (count === 0) {
                        this.jitBail = true;
                    }
                    n += count;
                    continue;
                }
            }
            this.jitBail = false;
            const pc = registers[15];
            const delta = this.executeInstruction() * cycleNanos;
            const nextPc = registers[15];
            sequential = nextPc === pc + 2 || nextPc === pc + 4;
            n++;
            if (nanos + delta >= clock.nextAlarmNanos) {
                clock.tick(delta);
            }
            else {
                clock.setNanos(nanos + delta);
            }
        }
        return n;
    }
    /** `executeBatch` without compiled code */
    interpretBatch(maxInstructions, clock, cycleNanos, stopNanos) {
        let n = 0;
        while (n < maxInstructions && !this.waiting) {
            const nanos = clock.nanos;
            if (nanos >= stopNanos) {
                break;
            }
            const delta = this.executeInstruction() * cycleNanos;
            n++;
            if (nanos + delta >= clock.nextAlarmNanos) {
                clock.tick(delta);
            }
            else {
                clock.setNanos(nanos + delta);
            }
        }
        return n;
    }
}
