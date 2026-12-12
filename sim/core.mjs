// Shared iCap'n sim core: boots the real firmware uf2 in rp2040js with the STD10
// wiring, and models its inputs (footswitches, rotary encoder + push, expression
// pedals, battery / USB-power sense) on the emulated GPIO and ADC. Browser-safe
// (no Node imports): the headless MCP driver (mcp/driver.mjs) and the browser
// page (web/sim-entry.mjs) both build on it and differ only in how they pace the
// emulator and present the display.
//
// The display decoder is injected (`lcd`: anything with push(dc, byte)), so the
// headless side can render PNGs and the browser side an ImageData.

import { Simulator, ConsoleLogger, LogLevel } from 'rp2040js';
import { bootromB1 } from './vendor/bootrom.mjs';

// STD10 wiring (src/icaptain/boards.nim, csource/icap_*.c)
export const SWITCH_PINS = [1, 25, 24, 23, 20, 9, 10, 11, 18, 19]; // SW1..SW10, active-low
export const ENC_A = 2, ENC_B = 3, ENC_PUSH = 0, DC = 12;
export const FLASH_START = 0x10000000;
export const CYC_NS = 1e9 / 125_000_000;

// ADC inputs (RP2040 ADC n = GP26+n). Values are 12-bit raw counts.
const ADC_VBUS = 0;          // GP26: VBUS/3 sense (~1658 mV on USB power)
const ADC_EXP = [1, 2];      // GP27/GP28: expression jacks 1/2
const ADC_BATT = 3;          // GP29: battery sense divider (adc_mV = vbat_mV * 0.345)
const mvToRaw = (mv) => Math.max(0, Math.min(4095, Math.round(mv * 4095 / 3300)));

// CW gray-code walk of the (A<<1 | B) encoder pins, starting from both high. The
// STD10 encoder detents every HALF quadrature cycle (QUARTERS_PER_DETENT = 2 in
// hal_pico.nim), so one detent = two transitions.
const ENC_GRAY = [3, 1, 0, 2];
const ENC_PHASE_NS = 300_000;     // spacing between quadrature edges (emulated)
const MIN_PRESS_NS = 30_000_000;  // a click is held at least this long (emulated)
export const LONG_RUN_NS = 2_000_000;    // a run of execution this long between parks = real work

// Copy a uf2's blocks into `flash` (the 16 MB flash, a Uint8Array).
export function uf2ToFlash(bytes, flash) {
  const dv = new DataView(bytes.buffer, bytes.byteOffset, bytes.byteLength);
  for (let o = 0; o + 512 <= bytes.length; o += 512) {
    if (dv.getUint32(o, true) !== 0x0a324655 || dv.getUint32(o + 4, true) !== 0x9e5d5157) continue;
    const addr = dv.getUint32(o + 12, true), size = dv.getUint32(o + 16, true);
    flash.set(bytes.subarray(o + 32, o + 32 + size), addr - FLASH_START);
  }
}

// The flash regions the firmware keeps its rules program and config in
// (src/icaptain/hal/pico/flash.nim): magic, length, FNV-1a, then the bytes.
export const RULES_OFFSET = 0x1F8000, CONFIG_OFFSET = 0x1FC000, REGION = 16 * 1024;

function fnv1a(bytes) {
  let h = 2166136261 >>> 0;
  for (const b of bytes) h = Math.imul(h ^ b, 16777619) >>> 0;
  return h;
}

export function storeToFlash(flash, offset, magic, bytes) {
  if (12 + bytes.length > REGION) throw new Error('too big for its flash region');
  const head = new Uint8Array(12);
  for (let i = 0; i < 4; i++) head[i] = magic.charCodeAt(i);
  const dv = new DataView(head.buffer);
  dv.setUint32(4, bytes.length, true);
  dv.setUint32(8, fnv1a(bytes), true);
  flash.set(head, offset);
  flash.set(bytes, offset + 12);
}

export class IcapCore {
  // `store`: {program, config} (Uint8Arrays) to boot with, as if uploaded:
  // the rules program and the config blob (UNIFIED-CONFIG.md, SYSEX.md).
  constructor({ uf2, lcd, onLeds, store, jit = true, ...rest } = {}) {
    this._midiAt = -1;       // where the firmware's MIDI ring is in SRAM (found after boot)
    this._midiRead = 0;
    this.lcd = lcd;
    this.lastSpiNs = 0;
    // WS2812: 10 switches x 3 px, collected from the PIO's TX FIFO.
    this.leds = new Array(10).fill(0);
    this.onLeds = onLeds;
    this.onPioWord = null;   // (word) => void: every word, before the LED decode (emu_bench)
    this._ledBuf = [];

    this._init({ uf2, store, jit, ...rest });

    // Idle inputs: switches released (pulled high), encoder at rest (A=B=1), push up.
    for (const p of SWITCH_PINS) this._setPin(p, true);
    this._setPin(ENC_A, true);
    this._setPin(ENC_B, true);
    this._setPin(ENC_PUSH, true);
    // Analog: on USB power with a healthy pack fitted; pedals heel-down.
    this.power = { usb: true, batteryMv: 2600 };
    this.exp = [0, 0];
    this._applyAdc();

    this.instrs = 0;
    this.faulted = null;
    this._encQueue = [];
    this._encNextNs = 0;
    this._encPos = 0;
    this._pending = [];      // {at: ns, fn} actions scheduled in EMULATED time
    this._downNs = {};       // per-input press timestamp
    this.lastInputNs = 0;
    // Work tracking: the firmware parks its core (WFI) between main-loop passes;
    // an idle pass is ~0.1 ms of execution, so a longer stretch without parking
    // is real work (a redraw, a screen build). `lastBusyNs` is when the last such
    // stretch ended; `everParked` is false for old images that never park.
    this._runStartNs = 0;
    this._running = false;
    this.lastBusyNs = 0;
    this.everParked = false;
  }

  // ---- the engine: rp2040js (sim/vendor/rp2040js). nemu/nemu-core.mjs
  // replaces these methods with the Nim emulator's.
  _init({ uf2, store, jit }) {
    this.sim = new Simulator();
    this.clock = this.sim.clock;
    this.mcu = this.sim.rp2040;
    this.mcu.logger = new ConsoleLogger(LogLevel.Error);
    this.mcu.loadBootrom(bootromB1);
    uf2ToFlash(uf2, this.mcu.flash);
    if (store?.program?.length) storeToFlash(this.mcu.flash, RULES_OFFSET, 'IRP1', store.program);
    if (store?.config?.length) storeToFlash(this.mcu.flash, CONFIG_OFFSET, 'ICF1', store.config);
    this.mcu.spi[1].onTransmit = (v) => {
      this.lcd.push(this.mcu.gpio[DC].outputValue, v);
      this.lastSpiNs = this.clock.nanos;
      this.mcu.spi[1].completeTransmit(0);
    };
    // The PIO TX FIFO MUST be drained or pio_sm_put_blocking spins forever and
    // the firmware never draws.
    this.mcu.pio[0].machines[0].writeFIFO = (w) => this._pioWord(w);
    this.mcu.core.PC = FLASH_START; // boot2; bootrom resident for ROM lookups
    if (jit) this.mcu.core.enableJIT();   // compile hot code (vendor/rp2040js; README "Fast core")
  }
  _setPin(pin, value) { this.mcu.gpio[pin].setInputValue(value); }
  _adcValues() { return this.mcu.adc.channelValues; }
  _sram() { return this.mcu.sram; }
  // The core's registers r0..r15.
  registers() { return this.mcu.core.registers; }

  // `left` steps of runFor (an instruction, or one fast-forward of a parked
  // core), until `untilNs`.
  _runSteps(left, untilNs) {
    const { clock, mcu } = this, core = mcu.core;
    while (left > 0 && clock.nanos < untilNs) {
      if (this._encQueue.length && clock.nanos >= this._encNextNs) this._encEdge();
      if (core.waiting) {
        if (this._running) {
          this._running = false; this.everParked = true;
          if (clock.nanos - this._runStartNs > LONG_RUN_NS) this.lastBusyNs = clock.nanos;
        }
        const na = clock.nanosToNextAlarm;
        let dt = Number.isFinite(na) && na > 0 ? na : 1000;
        if (clock.nanos + dt > untilNs) dt = Math.max(1, untilNs - clock.nanos);
        clock.tick(dt);
        left--; this.instrs++;
      } else {
        if (!this._running) { this._running = true; this._runStartNs = clock.nanos; }
        // Run instructions until the core parks, `untilNs`, or the next encoder edge
        // is due (it is applied between instructions, above).
        const stopNs = this._encQueue.length ? Math.min(untilNs, this._encNextNs) : untilNs;
        const n = core.executeBatch(left, clock, CYC_NS, stopNs);
        left -= n; this.instrs += n;
      }
    }
  }

  // A word for the LED strip, from PIO0 SM0's TX FIFO.
  _pioWord(w) {
    if (this.onPioWord) this.onPioWord(w);
    this._ledBuf.push((w >>> 8) & 0xffffff);
    if (this._ledBuf.length >= 30) {
      let changed = false;
      for (let i = 0; i < 10; i++) {
        const c = this._ledBuf[i * 3];
        if (c !== this.leds[i]) { this.leds[i] = c; changed = true; }
      }
      this._ledBuf.length = 0;
      if (changed && this.onLeds) this.onLeds(this.getLeds());
    }
  }

  // The next quadrature edge of a queued encoder turn.
  _encEdge() {
    const s = this._encQueue.shift();
    this._setPin(ENC_A, !!(s & 2));
    this._setPin(ENC_B, !!(s & 1));
    this._encNextNs = this.clock.nanos + ENC_PHASE_NS;
    this.lastInputNs = this.clock.nanos;
  }

  // True while the core is in the middle of a long (non-idle) run.
  get working() { return this._running && this.clock.nanos - this._runStartNs > LONG_RUN_NS; }

  // ---- running -------------------------------------------------------------
  // Execute until the emulated clock reaches `untilNs`, or `maxWallMs` of wall
  // time passes, or `stop()` returns true (checked every batch). A WFI/WFE-parked
  // core is fast-forwarded to its next timer alarm, so idle time is nearly free.
  runFor({ untilNs = Infinity, maxWallMs = 1e9, stop = null, batch = 20_000 } = {}) {
    const t0 = performance.now();
    while (this.clock.nanos < untilNs && performance.now() - t0 < maxWallMs) {
      try {
        this._runSteps(batch, untilNs);
      } catch (e) { this.faulted = e.message; return; }
      this._firePending();
      if (stop && stop()) return;
    }
  }

  get busy() { return this._pending.length > 0 || this._encQueue.length > 0; }

  _firePending() {
    if (!this._pending.length) return;
    const now = this.clock.nanos;
    this._pending = this._pending.filter((p) => {
      if (now >= p.at) { p.fn(); this.lastInputNs = now; return false; }
      return true;
    });
  }

  // ---- inputs --------------------------------------------------------------
  // Presses are LITERAL: down drives the pin low now, up releases it. A release
  // that arrives sooner than MIN_PRESS_NS of emulated time after the press is
  // deferred to that point, so even a click the emulator lags behind is a real
  // press the firmware sees. Holds are timed by the firmware itself.
  _press(key, pin) {
    this._setPin(pin, false);
    this._downNs[key] = this.clock.nanos;
    this.lastInputNs = this.clock.nanos;
  }
  _release(key, pin) {
    const at = (this._downNs[key] ?? 0) + MIN_PRESS_NS;
    const fn = () => this._setPin(pin, true);
    if (this.clock.nanos >= at) { fn(); this.lastInputNs = this.clock.nanos; }
    else this._pending.push({ at, fn });
  }
  switchDown(i) { if (i >= 0 && i < 10) this._press('s' + i, SWITCH_PINS[i]); }
  switchUp(i) { if (i >= 0 && i < 10) this._release('s' + i, SWITCH_PINS[i]); }
  encoderDown() { this._press('enc', ENC_PUSH); }
  encoderUp() { this._release('enc', ENC_PUSH); }
  // One-shot hold (agents / automation): press now, release after emuMs.
  holdEncoder(emuMs = 1600) {
    this.encoderDown();
    this._pending.push({ at: this.clock.nanos + emuMs * 1e6, fn: () => this._setPin(ENC_PUSH, true) });
  }
  // One step = one detent, walking two gray-code transitions from where the
  // A/B pins currently rest.
  encoderTurn(dir = 1, steps = 1) {
    for (let s = 0; s < steps * 2; s++) {
      this._encPos = (this._encPos + (dir > 0 ? 1 : 3)) & 3;
      this._encQueue.push(ENC_GRAY[this._encPos]);
    }
  }

  // Expression pedal j (0/1) position, 0..1 (heel..toe).
  setExpression(j, frac) {
    if (j < 0 || j > 1) return;
    this.exp[j] = Math.max(0, Math.min(1, frac));
    this._applyAdc();
  }
  // USB power present (VBUS sense) and battery pack voltage (0 = no pack).
  setPower({ usb, batteryMv } = {}) {
    if (usb !== undefined) this.power.usb = !!usb;
    if (batteryMv !== undefined) this.power.batteryMv = Math.max(0, batteryMv);
    this._applyAdc();
  }
  _applyAdc() {
    const v = this._adcValues();
    v[ADC_VBUS] = this.power.usb ? mvToRaw(1658) : 0;
    v[ADC_BATT] = mvToRaw(this.power.batteryMv * 0.345);
    for (let j = 0; j < 2; j++) v[ADC_EXP[j]] = Math.round(this.exp[j] * 4095);
  }

  // ---- outputs -------------------------------------------------------------
  getLeds() {
    return this.leds.map((c) => {
      const g = (c >> 16) & 0xff, r = (c >> 8) & 0xff, b = c & 0xff;
      return '#' + ((r << 16) | (g << 8) | b).toString(16).padStart(6, '0');
    });
  }
  emuMs() { return this.clock.nanos / 1e6; }

  // MIDI the firmware sent since the last call, as bytes. There's no USB here,
  // so it copies MIDI out into a tagged ring in RAM ("ICAPMIDI", then the count
  // written, then 512 bytes: src/icaptain/hal/pico/usb.nim). Older images have
  // no ring: always [].
  takeMidi() {
    const ram = this._sram();
    if (this._midiAt < 0) {
      const tag = [73, 67, 65, 80, 77, 73, 68, 73];   // ICAPMIDI
      outer: for (let i = 0; i + 8 <= ram.length; i += 4) {
        for (let k = 0; k < 8; k++) if (ram[i + k] !== tag[k]) continue outer;
        this._midiAt = i;
        break;
      }
      if (this._midiAt < 0) return [];
    }
    const RING = 512;
    const h = this._midiAt + 8;
    const head = (ram[h] | ram[h + 1] << 8 | ram[h + 2] << 16 | ram[h + 3] << 24) >>> 0;
    const out = [];
    if (head - this._midiRead > RING) this._midiRead = head - RING;   // overrun: keep the newest
    for (; this._midiRead < head; this._midiRead++) out.push(ram[this._midiAt + 12 + (this._midiRead % RING)]);
    return out;
  }
}
