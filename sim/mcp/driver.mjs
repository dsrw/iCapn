// Headless iCap'n sim driver for the MCP server: boots the real firmware uf2 in
// rp2040js, decodes the ST7789 to a PNG, captures WS2812 LEDs, and injects
// switch/encoder input. One instance is kept warm by the server across tool
// calls; `reload()` re-reads the uf2 (after a firmware rebuild) and cold-boots.
//
// Ports the proven primitives from sim/web/sim-entry.mjs (STD10 wiring, emulated-
// time input scheduling, the required WS2812 FIFO drain) and renders to
// sim/st7789.mjs (PNG). Settling is judged in EMULATED time: after the last
// input event the firmware gets a reaction window, then the panel must have been
// quiet (no SPI) for a while. Counting instructions doesn't work: the firmware
// only redraws when content changes (so an idle screen sends no SPI at all), and
// a sleeping core advances emulated time without executing instructions. Input
// release timing is emulated too (the firmware measures holds with its timer).

import { readFileSync } from 'node:fs';
import { fileURLToPath } from 'node:url';
import { dirname, resolve } from 'node:path';
import { Simulator, ConsoleLogger, LogLevel } from 'rp2040js';
import { bootromB1 } from '../vendor/bootrom.mjs';
import { ST7789 } from '../st7789.mjs';

const HERE = dirname(fileURLToPath(import.meta.url));
export const DEFAULT_UF2 = resolve(HERE, '..', 'icaptain-sim.uf2');

// STD10 wiring (src/icaptain/boards.nim, csource/icap_*.c)
const SWITCH_PINS = [1, 25, 24, 23, 20, 9, 10, 11, 18, 19]; // SW1..SW10, active-low
const ENC_A = 2, ENC_B = 3, ENC_PUSH = 0, DC = 12;
const FLASH_START = 0x10000000;
const CYC = 1e9 / 125_000_000;
const FRAME_PX = 240 * 240;
// CW gray-code walk of the (A<<1 | B) encoder pins, starting from both high.
const ENC_GRAY = [3, 1, 0, 2];

export class IcapSimHeadless {
  constructor(uf2Path = DEFAULT_UF2) {
    this.uf2Path = uf2Path;
    this.boot();
  }

  // (Re)create the emulator from the uf2 currently on disk and run to first frame.
  boot() {
    this.sim = new Simulator();
    this.mcu = this.sim.rp2040;
    this.mcu.logger = new ConsoleLogger(LogLevel.Error);
    this.mcu.loadBootrom(bootromB1);
    this._loadUF2(readFileSync(this.uf2Path));

    this.lcd = new ST7789(240, 240);
    this._lastSpiNs = 0;
    this.mcu.spi[1].onTransmit = (v) => {
      this.lcd.push(this.mcu.gpio[DC].outputValue, v);
      this._lastSpiNs = this.sim.clock.nanos;
      this.mcu.spi[1].completeTransmit(0);
    };

    // WS2812: 10 switches x 3 px. MUST drain the PIO TX FIFO or pio_sm_put_blocking
    // spins forever and the firmware never draws. Every 30 writes = one show round.
    this.leds = new Array(10).fill(0);
    this._ledBuf = [];
    this.mcu.pio[0].machines[0].writeFIFO = (w) => {
      this._ledBuf.push((w >>> 8) & 0xffffff);
      if (this._ledBuf.length >= 30) {
        const round = this._ledBuf.slice(-30);
        for (let i = 0; i < 10; i++) this.leds[i] = round[i * 3];
        this._ledBuf.length = 0;
      }
    };

    for (const p of SWITCH_PINS) this.mcu.gpio[p].setInputValue(true);
    this.mcu.gpio[ENC_A].setInputValue(true);
    this.mcu.gpio[ENC_B].setInputValue(true);
    this.mcu.gpio[ENC_PUSH].setInputValue(true);

    this.mcu.core.PC = FLASH_START;
    this.instrs = 0;
    this.faulted = null;
    this.bootedAt = Date.now();
    this._encQueue = [];
    this._encNextNs = 0;
    this._encPos = 0; // index into ENC_GRAY; A=B=1 at rest
    this._lastInputNs = 0;
    this._pending = [];
    this._downEmu = {};

    // Pump PAST the initial black clear (240x240 fill = one frame) into the first
    // real UI paint — wait for ~1.5 frames like render.mjs — then let it settle so
    // the screenshot is the home screen, not the blank clear.
    this._pump({ maxWallMs: 20_000, untilPx: Math.round(FRAME_PX * 1.5) });
    this._pump({ maxWallMs: 4_000 });
    return this.stats();
  }

  reload() { return this.boot(); } // after ./build_pico.sh rewrites the uf2

  _loadUF2(buf) {
    for (let o = 0; o + 512 <= buf.length; o += 512) {
      const dv = new DataView(buf.buffer, buf.byteOffset + o, 512);
      if (dv.getUint32(0, true) !== 0x0a324655 || dv.getUint32(4, true) !== 0x9e5d5157) continue;
      const addr = dv.getUint32(12, true), size = dv.getUint32(16, true);
      this.mcu.flash.set(buf.subarray(o + 32, o + 32 + size), addr - FLASH_START);
    }
  }

  emuUs() { return this.sim.clock.micros; }
  _firePending() {
    if (!this._pending.length) return;
    const now = this.sim.clock.micros;
    this._pending = this._pending.filter((p) => {
      if (now >= p.at) { p.fn(); this._lastInputNs = this.sim.clock.nanos; return false; }
      return true;
    });
  }

  // Advance the emulator. Stops on the FIRST of: `untilPx` painted; SETTLED (no
  // input scheduled, >= reactMs of emulated time since the last input event, and
  // the panel quiet for >= quietMs); `maxEmuMs` of emulated time; `maxWallMs`; or
  // a CPU fault. Feeds the encoder quadrature queue (one phase per 0.3 emulated
  // ms — the firmware decodes it in a GPIO IRQ) and fires emulated-time releases.
  _pump({ maxWallMs = 15_000, maxEmuMs = Infinity, reactMs = 60, quietMs = 40, untilPx = 0 } = {}) {
    const clock = this.sim.clock, core = this.mcu.core;
    const t0 = Date.now();
    const startNs = clock.nanos;
    const basePx = this.lcd.pixelsWritten;
    while (Date.now() - t0 < maxWallMs) {
      for (let i = 0; i < 20_000; i++) {
        if (this._encQueue.length && clock.nanos >= this._encNextNs) {
          const s = this._encQueue.shift();
          this.mcu.gpio[ENC_A].setInputValue(!!(s & 2));
          this.mcu.gpio[ENC_B].setInputValue(!!(s & 1));
          this._encNextNs = clock.nanos + 300_000;
          this._lastInputNs = clock.nanos;
        }
        try {
          if (core.waiting) {
            const na = clock.nanosToNextAlarm;
            clock.tick(Number.isFinite(na) && na > 0 ? na : 1000);
          } else {
            clock.tick(core.executeInstruction() * CYC);
          }
        } catch (e) { this.faulted = e.message; return; }
        this.instrs++;
      }
      this._firePending();
      if (untilPx && this.lcd.pixelsWritten - basePx >= untilPx) return;
      const now = clock.nanos;
      if (now - startNs >= maxEmuMs * 1e6) return;
      const scheduled = this._pending.length > 0 || this._encQueue.length > 0;
      if (!untilPx && !scheduled &&
          now - Math.max(startNs, this._lastInputNs) >= reactMs * 1e6 &&
          now - this._lastSpiNs >= quietMs * 1e6) return;
    }
  }

  // ---- input (emulated-time release scheduling; see sim-entry.mjs) -----------
  _releaseAt(key, pin, minUs) {
    const min = (this._downEmu[key] || 0) + minUs;
    if (this.emuUs() >= min) this.mcu.gpio[pin].setInputValue(true);
    else this._pending.push({ at: min, fn: () => this.mcu.gpio[pin].setInputValue(true) });
  }
  switchDown(i) { if (i >= 0 && i < 10) { this.mcu.gpio[SWITCH_PINS[i]].setInputValue(false); this._downEmu['s' + i] = this.emuUs(); this._lastInputNs = this.sim.clock.nanos; } }
  switchUp(i) { if (i >= 0 && i < 10) this._releaseAt('s' + i, SWITCH_PINS[i], 120_000); }
  tapSwitch(i) { this.switchDown(i); this.switchUp(i); this._pump(); }

  encoderPush(down) {
    if (down) { this.mcu.gpio[ENC_PUSH].setInputValue(false); this._downEmu.enc = this.emuUs(); this._lastInputNs = this.sim.clock.nanos; }
    else this._releaseAt('enc', ENC_PUSH, 120_000);
  }
  tapEncoder() { this.encoderPush(true); this.encoderPush(false); this._pump(); }

  // Hold past the firmware's ~1s threshold in EMULATED time: the release fires
  // when the emulated clock passes +emuMs, then the usual settle applies.
  holdEncoder(emuMs = 1500) {
    this.mcu.gpio[ENC_PUSH].setInputValue(false);
    this._downEmu.enc = this.emuUs();
    this._pending.push({ at: this.emuUs() + emuMs * 1000, fn: () => this.mcu.gpio[ENC_PUSH].setInputValue(true) });
    this._pump({ maxWallMs: 40_000 });
  }

  // One step = one DETENT. The STD10 encoder clicks every HALF quadrature cycle
  // (2 quarter-steps; QUARTERS_PER_DETENT in hal_pico.nim), so a step walks two
  // gray-code transitions from wherever the A/B pins currently rest.
  encoderTurn(dir = 1, steps = 1) {
    for (let s = 0; s < steps * 2; s++) {
      this._encPos = (this._encPos + (dir > 0 ? 1 : 3)) & 3;
      this._encQueue.push(ENC_GRAY[this._encPos]);
    }
    this._pump({ maxWallMs: 18_000 });
  }

  // ---- outputs --------------------------------------------------------------
  screenshotPngBase64() { return this.lcd.toPNG().toString('base64'); }
  getLeds() {
    return this.leds.map((c) => {
      const g = (c >> 16) & 0xff, r = (c >> 8) & 0xff, b = c & 0xff;
      return '#' + ((r << 16) | (g << 8) | b).toString(16).padStart(6, '0');
    });
  }
  stats() {
    return {
      instrs: this.instrs,
      emuMs: +(this.sim.clock.micros / 1000).toFixed(0),
      pixelsWritten: this.lcd.pixelsWritten,
      fault: this.faulted,
      uptimeS: +((Date.now() - this.bootedAt) / 1000).toFixed(1),
      uf2: this.uf2Path,
    };
  }
}
