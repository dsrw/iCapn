// Browser driver: runs the real iCap'n firmware uf2 in rp2040js, renders the
// ST7789 to a canvas ImageData, surfaces the WS2812 LED colors, and injects
// switch/encoder input by driving the emulated GPIO pins. Exposes window.IcapSim
// and (once constructed by the page) window.sim for easy scripting/automation.

import { Simulator, ConsoleLogger, LogLevel } from 'rp2040js';
import { bootromB1 } from '../vendor/bootrom.mjs';
import { UF2_B64 } from './uf2-data.mjs';
import { ST7789Canvas } from './st7789-canvas.mjs';

// STD10 wiring (src/icaptain/boards.nim, csource/icap_*.c)
const SWITCH_PINS = [1, 25, 24, 23, 20, 9, 10, 11, 18, 19]; // SW1..SW10, active-low
const ENC_A = 2, ENC_B = 3, ENC_PUSH = 0, DC = 12;
const FLASH_START = 0x10000000;

function b64ToBytes(b64) {
  const bin = atob(b64);
  const u = new Uint8Array(bin.length);
  for (let i = 0; i < bin.length; i++) u[i] = bin.charCodeAt(i);
  return u;
}

export class IcapSim {
  constructor({ imageData, onLeds } = {}) {
    this.sim = new Simulator();
    this.mcu = this.sim.rp2040;
    this.mcu.logger = new ConsoleLogger(LogLevel.Error);
    this.mcu.loadBootrom(bootromB1);
    this._loadUF2(b64ToBytes(UF2_B64));

    this.lcd = new ST7789Canvas(imageData);
    this.mcu.spi[1].onTransmit = (v) => {
      this.lcd.push(this.mcu.gpio[DC].outputValue, v);
      this.mcu.spi[1].completeTransmit(0);
    };

    // WS2812: 10 switches x 3 pixels. Keep the FIFO empty so put_blocking never
    // stalls; every 30 writes is one show_pixels round.
    this.leds = new Array(10).fill(0);
    this.onLeds = onLeds;
    this._ledBuf = [];
    this.mcu.pio[0].machines[0].writeFIFO = (w) => {
      this._ledBuf.push((w >>> 8) & 0xffffff);
      if (this._ledBuf.length >= 30) {
        const round = this._ledBuf.slice(-30);
        for (let i = 0; i < 10; i++) this.leds[i] = round[i * 3];
        this._ledBuf.length = 0;
        if (this.onLeds) this.onLeds(this.getLeds());
      }
    };

    // Idle input state: switches released (high), encoder at rest (A=B=1), push up.
    for (const p of SWITCH_PINS) this.mcu.gpio[p].setInputValue(true);
    this.mcu.gpio[ENC_A].setInputValue(true);
    this.mcu.gpio[ENC_B].setInputValue(true);
    this.mcu.gpio[ENC_PUSH].setInputValue(true);

    this.mcu.core.PC = FLASH_START; // boot2; bootrom resident for rom lookups
    this.instrs = 0;
    this._encQueue = [];
    this._pending = [];   // {at: emuUs, fn} releases scheduled in EMULATED time
    this._downEmu = {};   // per-input press timestamp (emu us)
    this._timer = null;
  }

  _loadUF2(buf) {
    for (let o = 0; o + 512 <= buf.length; o += 512) {
      const dv = new DataView(buf.buffer, o, 512);
      if (dv.getUint32(0, true) !== 0x0a324655 || dv.getUint32(4, true) !== 0x9e5d5157) continue;
      const addr = dv.getUint32(12, true), size = dv.getUint32(16, true);
      this.mcu.flash.set(buf.subarray(o + 32, o + 32 + size), addr - FLASH_START);
    }
  }

  // Run ~budgetMs of wall time worth of instructions. Encoder phase changes are
  // spaced out so each edge IRQ is serviced before the next.
  emuUs() { return this.sim.clock.micros; }

  _firePending() {
    if (!this._pending.length) return;
    const now = this.sim.clock.micros;
    this._pending = this._pending.filter((p) => { if (now >= p.at) { p.fn(); return false; } return true; });
  }

  _step(budgetMs) {
    const cyc = 1e9 / 125_000_000;
    const t = performance.now();
    while (performance.now() - t < budgetMs) {
      for (let i = 0; i < 50_000; i++) {
        if (this._encQueue.length && (this.instrs & 0x1fff) === 0) {
          const s = this._encQueue.shift();
          this.mcu.gpio[ENC_A].setInputValue(!!(s & 2));
          this.mcu.gpio[ENC_B].setInputValue(!!(s & 1));
        }
        if (this.mcu.core.waiting) { const na = this.sim.clock.nanosToNextAlarm; this.sim.clock.tick(Number.isFinite(na) ? na : 1000); }
        else { const c = this.mcu.core.executeInstruction(); this.sim.clock.tick(c * cyc); }
        this.instrs++;
      }
      this._firePending();
    }
  }

  start(fps = 60) {
    if (this._timer) return;
    this._timer = setInterval(() => this._step(10), 1000 / fps);
  }
  stop() { if (this._timer) { clearInterval(this._timer); this._timer = null; } }

  // ---- input API ----------------------------------------------------------
  // Releases are scheduled in EMULATED time (the emulator runs ~0.25x realtime,
  // so a wall-clock release can be far too short: a quick click would pass zero
  // emulated time with the switch down, and a 1s hold would never reach the
  // firmware's 1s threshold). A minimum emulated press guarantees the edge is
  // seen; a longer physical hold still releases on pointer-up.
  _releaseAt(key, pin, minUs) {
    const min = (this._downEmu[key] || 0) + minUs;
    if (this.emuUs() >= min) this.mcu.gpio[pin].setInputValue(true);
    else this._pending.push({ at: min, fn: () => this.mcu.gpio[pin].setInputValue(true) });
  }
  switchDown(i) { if (i >= 0 && i < 10) { this.mcu.gpio[SWITCH_PINS[i]].setInputValue(false); this._downEmu['s' + i] = this.emuUs(); } }
  switchUp(i) { if (i >= 0 && i < 10) this._releaseAt('s' + i, SWITCH_PINS[i], 120_000); }
  tapSwitch(i) { this.switchDown(i); this.switchUp(i); }

  encoderPush(down) {
    if (down) { this.mcu.gpio[ENC_PUSH].setInputValue(false); this._downEmu.enc = this.emuUs(); }
    else this._releaseAt('enc', ENC_PUSH, 120_000);
  }
  tapEncoder() { this.encoderPush(true); this.encoderPush(false); }
  // Hold past the firmware's 1s threshold (in emulated time) to open setup/back.
  holdEncoder(emuMs = 1500) { this.mcu.gpio[ENC_PUSH].setInputValue(false); this._downEmu.enc = this.emuUs(); this._pending.push({ at: this.emuUs() + emuMs * 1000, fn: () => this.mcu.gpio[ENC_PUSH].setInputValue(true) }); }

  // One detent per step. Rest phase = 11; change one bit per transition.
  encoderTurn(dir = 1, steps = 1) {
    const seq = dir > 0 ? [1, 0, 2, 3] : [2, 0, 1, 3];
    for (let s = 0; s < steps; s++) for (const ph of seq) this._encQueue.push(ph);
  }

  getLeds() {
    return this.leds.map((c) => {
      const g = (c >> 16) & 0xff, r = (c >> 8) & 0xff, b = c & 0xff;
      return '#' + ((r << 16) | (g << 8) | b).toString(16).padStart(6, '0');
    });
  }
  stats() { return { instrs: this.instrs, emuMs: +(this.sim.clock.micros / 1000).toFixed(0) }; }
}

if (typeof window !== 'undefined') window.IcapSim = IcapSim;
