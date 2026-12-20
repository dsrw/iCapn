// PedalCore (../pedal-core.mjs) on the Nim emulator (this directory, built to wasm)
// instead of rp2040js: the same API, inputs, outputs and timing. Browser-safe.
//
//   const module = await WebAssembly.compile(bytesOfNemuWasm);
//   const core = new NemuCore({ uf2, lcd, nemu: module });
//
// The emulator runs whole stretches of runFor without calling out; what the
// sim's hooks see (display bytes, LED words) it logs with their emulated
// times, and they are replayed here after each stretch, in time order, with
// `clock.nanos` reading the logged time while they are.

import {
  PedalCore, uf2ToFlash, storeToFlash, RULES_OFFSET, CONFIG_OFFSET, DC, CYC_NS, FLASH_START,
} from '../pedal-core.mjs';
import { bootromB1 } from '../vendor/bootrom.mjs';
import { instantiateNemu } from './nemu.mjs';

const FLASH_SIZE = 16 * 1024 * 1024, SRAM_SIZE = 264 * 1024;

export class NemuCore extends PedalCore {
  // `lcdDirect`: decode the display inside the emulator (the page reads its
  // frame buffer: lcdFrame()) instead of replaying its bytes to `lcd`.
  // `dual`: emulate core1 too (`quantum`: the cores' turns, in cycles; 0 = the
  // emulator's default).
  // `flashWrites`: as silicon, the firmware's own flash writes land (its saved
  // config, a firmware update) and the watchdog restarts the chip (REBOOT, a
  // new firmware's trial); off, as stock rp2040js, which only logs both. With
  // it, the flash chip answers its JEDEC ID as one of `flashLog2` (21: 2 MB, the
  // default, to 24: 16 MB): how much of it the firmware uses (flash_chip.nim).
  _init({ uf2, store, nemu, lcdDirect = false, dual = false, quantum = 0, flashWrites = false, flashLog2 = 21 }) {
    if (!(nemu instanceof WebAssembly.Module)) throw new Error('NemuCore: pass nemu: a compiled nemu.wasm module');
    const x = this.x = instantiateNemu(nemu);
    const e = this.e = x.nemu_new();
    const self = this;
    this._replayNs = null;
    this.clock = { get nanos() { return self._replayNs ?? x.nemu_nanos(e); } };
    new Uint32Array(x.memory.buffer, x.nemu_bootrom(e), bootromB1.length).set(bootromB1);
    x.nemu_reset(e);
    this.flashWrites = !!flashWrites;
    if (flashWrites) x.nemu_set_flash_writes(e);
    if (flashWrites) x.nemu_set_flash_size(e, flashLog2);
    this._resets = 0;
    this.dual = !!dual;
    if (dual) x.nemu_set_dual(e, 1, quantum);
    const flash = new Uint8Array(x.memory.buffer, x.nemu_flash(e), FLASH_SIZE);
    uf2ToFlash(uf2, flash);
    if (store?.program?.length) storeToFlash(flash, RULES_OFFSET, 'IRP1', store.program);
    if (store?.config?.length) storeToFlash(flash, CONFIG_OFFSET, 'ICF1', store.config);
    x.nemu_set_lcd_dc_pin(e, DC);
    this.lcdDirect = lcdDirect;
    if (lcdDirect) x.nemu_set_lcd_direct(e, 1);
    this._regs()[15] = FLASH_START;
  }

  // views into the wasm memory (made afresh: the memory can grow)
  _regs() { return new Uint32Array(this.x.memory.buffer, this.x.nemu_regs(this.e), 16); }
  // With lcdDirect: the RGBA frame (a view into the emulator's memory; copy it
  // out) if it changed since the last call, else null.
  lcdFrame() {
    const { x, e } = this;
    if (!x.nemu_lcd_take_dirty(e)) return null;
    return new Uint8ClampedArray(x.memory.buffer, x.nemu_lcd_fb(e), 240 * 240 * 4);
  }
  _setPin(pin, value) { this.x.nemu_set_input(this.e, pin, value ? 1 : 0); }
  _adcValues() { return new Uint32Array(this.x.memory.buffer, this.x.nemu_adc_values(this.e), 5); }
  _sram() { return new Uint8Array(this.x.memory.buffer, this.x.nemu_sram(this.e), SRAM_SIZE); }
  _flash() { return new Uint8Array(this.x.memory.buffer, this.x.nemu_flash(this.e), FLASH_SIZE); }
  // How many times the chip has restarted (flashWrites: the watchdog).
  get resets() { return this._resets; }
  // flashWrites: the flash erases since the last call, as the ROM does them
  // ([{ at, len }]: len 4096, a sector, or 65536, a block), and how many fell
  // out of the emulator's log before they were taken (`lost`).
  takeErases() {
    const { x, e } = this, n = x.nemu_erase_n(e), SIZE = 1024;
    const from = Math.max(this._erasesTaken ?? 0, n - SIZE), lost = from - (this._erasesTaken ?? 0);
    const log = new Uint32Array(x.memory.buffer, x.nemu_erase_log(e), SIZE), out = [];
    for (let k = from; k < n; k++) { const v = log[k % SIZE]; out.push({ at: v & ~0xfff, len: 2 ** (v & 0xfff) }); }
    this._erasesTaken = n;
    return Object.assign(out, { lost });
  }
  registers() { return Array.from(this._regs()); }
  // Both cores' registers, [core0, core1] (debugging; one core: core1's are zero).
  coreRegisters() {
    const { x, e } = this, cur = Array.from(this._regs());
    if (!x.nemu_other_regs) return [cur, []];
    const other = Array.from(new Uint32Array(x.memory.buffer, x.nemu_other_regs(e), 16));
    return x.nemu_core(e) === 0 ? [cur, other] : [other, cur];
  }
  // With dual: the instructions each core has run ([core0, core1]).
  coreInstrs() { return [this.x.nemu_core_instrs(this.e, 0), this.x.nemu_core_instrs(this.e, 1)]; }
  // non-zero if the firmware reached something the Nim side does not model
  // (USB transfers, PIO instructions other than a forced JMP/SET)
  get unsupported() { return this.x.nemu_unsupported(this.e); }

  _runSteps(left, untilNs) {
    const { x, e } = this;
    while (left > 0 && x.nemu_nanos(e) < untilNs) {
      if (this._encQueue.length && x.nemu_nanos(e) >= this._encNextNs) this._encEdge();
      const enc = this._encQueue.length ? this._encNextNs : Infinity;
      left = x.nemu_run_steps(e, left, untilNs, enc, CYC_NS);
      this._replay();
      const r = x.nemu_resets(e);
      if (r !== this._resets) { this._resets = r; this._restarted(); }
    }
    this.instrs = x.nemu_instrs(e);
    if (this.lcdDirect) this.lastSpiNs = x.nemu_last_spi_ns(e);
    const st = x.nemu_run_state(e);
    this._running = !!(st & 1);
    this.everParked = !!(st & 2);
    this._runStartNs = x.nemu_run_start_ns(e);
    this.lastBusyNs = x.nemu_last_busy_ns(e);
  }

  // Hand the logged display bytes and LED words to the hooks, in time order.
  _replay() {
    const { x, e } = this;
    const nl = x.nemu_lcd_n(e), np = x.nemu_led_n(e);
    if (!nl && !np) return;
    const buf = x.memory.buffer;
    const lcd = new Uint16Array(buf, x.nemu_lcd_log(e), nl), lcdNs = new Float64Array(buf, x.nemu_lcd_ns(e), nl);
    const led = new Uint32Array(buf, x.nemu_led_log(e), np), ledNs = new Float64Array(buf, x.nemu_led_ns(e), np);
    let i = 0, j = 0;
    try {
      while (i < nl || j < np) {
        if (j >= np || (i < nl && lcdNs[i] <= ledNs[j])) {
          this._replayNs = lcdNs[i];
          const v = lcd[i++];
          this.lcd.push(!!(v & 0x100), v & 0xff);
          this.lastSpiNs = this._replayNs;
        } else {
          this._replayNs = ledNs[j];
          this._pioWord(led[j++]);
        }
      }
    } finally {
      this._replayNs = null;
      x.nemu_clear_logs(e);
    }
  }
}
