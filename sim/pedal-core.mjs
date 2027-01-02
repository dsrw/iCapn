// The iCap'n pedal around an emulated RP2040: boots the real firmware uf2 with
// the STD10 wiring, and models its inputs (footswitches, rotary encoder + push,
// expression pedals, battery / USB-power sense) and outputs (display bytes, LED
// words, MIDI). Engine-independent and browser-safe: the emulator itself comes
// from a subclass's engine methods (_init, _setPin, _adcValues, _sram,
// registers, _runSteps): nemu/nemu-core.mjs (the Nim emulator, the default) or
// core.mjs (stock rp2040js, the reference). The headless MCP driver
// (mcp/driver.mjs) and the browser page (web/sim-entry.mjs) build on it and
// differ only in how they pace the emulator and present the display.
//
// `dual`: emulate the RP2040's second core too (the Nim emulator only), so the
// firmware runs as on silicon: core0 the I/O, core1 the UI. Off, one core, and
// the firmware runs the UI on core0 (as under stock rp2040js).
//
// The display decoder is injected (`lcd`: anything with push(dc, byte)), so the
// headless side can render PNGs and the browser side an ImageData.

// The SysEx protocol's host side (SYSEX.md) is pedal-link.mjs: `link`.
import { PedalLink, isOurs, uploadFrames, TARGET_RULES, TARGET_CONFIG } from './pedal-link.mjs';
export { PedalLink, uploadFrames, TARGET_RULES, TARGET_CONFIG };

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

// Copy a uf2's blocks into `flash` (the 16 MB flash, a Uint8Array), and tag
// the flash as the simulator's: the firmware looks for "ICAPSIM1" at
// SIM_MARK_OFFSET (src/icaptain/hal/pico/flash.nim) to know it has no USB and
// should take MIDI through RAM (takeMidi, sendMidi), with one core or two.
export const SIM_MARK_OFFSET = 0x1F7000;
export function uf2ToFlash(bytes, flash) {
  const dv = new DataView(bytes.buffer, bytes.byteOffset, bytes.byteLength);
  for (let o = 0; o + 512 <= bytes.length; o += 512) {
    if (dv.getUint32(o, true) !== 0x0a324655 || dv.getUint32(o + 4, true) !== 0x9e5d5157) continue;
    const addr = dv.getUint32(o + 12, true), size = dv.getUint32(o + 16, true);
    flash.set(bytes.subarray(o + 32, o + 32 + size), addr - FLASH_START);
  }
  for (let i = 0; i < 8; i++) flash[SIM_MARK_OFFSET + i] = 'ICAPSIM1'.charCodeAt(i);
}

// The flash regions the firmware keeps its rules program and config in
// (src/icaptain/hal/pico/flash.nim): magic, length, FNV-1a, then the bytes.
export const RULES_OFFSET = 0x1F8000, CONFIG_OFFSET = 0x1FC000, REGION = 16 * 1024, REGION_HEAD = 12;
// (dfu/layout.nim's RULES_OFFSET, CONFIG_OFFSET, their REGION and its REGION_HEAD: the most a
// region holds is REGION - REGION_HEAD, its PROGRAM_MAX and CONFIG_MAX)

function fnv1a(bytes) {
  let h = 2166136261 >>> 0;
  for (const b of bytes) h = Math.imul(h ^ b, 16777619) >>> 0;
  return h;
}

// The tags the firmware's MIDI rings start with (hal/pico/usb.nim). A ring is
// found by its tag, and dropped when its tag is gone: after a restart SRAM
// still holds what the chip had, and a tag found before the firmware sets its
// ring up again can be a stale copy (the bytes of a firmware image an update
// left in a buffer), which the firmware's stack then overwrites.
const MIDI_TAG = [73, 67, 65, 80, 77, 73, 68, 73];      // ICAPMIDI
const MIDI_IN_TAG = [73, 67, 65, 80, 77, 73, 73, 78];   // ICAPMIIN
const CTL_TAG = [73, 67, 65, 80, 67, 84, 76, 79];       // ICAPCTLO: the Controllers port's, out...
const CTL_IN_TAG = [73, 67, 65, 80, 67, 84, 76, 73];    // ICAPCTLI: ...and in
const findTag = (ram, tag) => {
  outer: for (let i = 0; i + 8 <= ram.length; i += 4) {
    for (let k = 0; k < 8; k++) if (ram[i + k] !== tag[k]) continue outer;
    return i;
  }
  return -1;
};

// The pedal's two USB ports (CONTROLLERS.md, "Where it goes"): `takeMidi(port)`,
// `sendMidi(bytes, port)`. The main one, and "iCap'n Controllers": the traffic of the
// controllers the rig plays (their pads' lights, a MiniLab's SysEx, the Device Inquiry).
export const PORT_MAIN = 0, PORT_CONTROLLERS = 1;
const hasTag = (ram, at, tag) => tag.every((c, k) => ram[at + k] === c);

export function storeToFlash(flash, offset, magic, bytes) {
  if (REGION_HEAD + bytes.length > REGION) throw new Error('too big for its flash region');
  const head = new Uint8Array(12);
  for (let i = 0; i < 4; i++) head[i] = magic.charCodeAt(i);
  const dv = new DataView(head.buffer);
  dv.setUint32(4, bytes.length, true);
  dv.setUint32(8, fnv1a(bytes), true);
  flash.set(head, offset);
  flash.set(bytes, offset + 12);
}

export class PedalCore {
  // `store`: {program, config} (Uint8Arrays) to boot with, as if uploaded:
  // the rules program and the config blob (UNIFIED-CONFIG.md, SYSEX.md).
  constructor({ uf2, lcd, onLeds, store, ...rest } = {}) {
    this._midiAt = -1;       // where the firmware's MIDI ring is in SRAM (found after boot)
    this._midiRead = 0;
    this._midiInAt = -1;     // and its MIDI-in ring
    this._midiInPending = [];
    this._midiOut = [];      // MIDI out read from the ring, not yet taken
    this._ctl = { at: -1, read: 0, out: [], inAt: -1, pending: [] };   // the Controllers port's rings
    this._sx = null;         // a SysEx message coming out, while it's incomplete
    this._link = null;       // the protocol's client (`link`), once asked for
    this.lcd = lcd;
    this.lastSpiNs = 0;
    // WS2812: 10 switches x 3 px, collected from the PIO's TX FIFO.
    this.leds = new Array(10).fill(0);
    this.onLeds = onLeds;
    this.onPioWord = null;   // (word) => void: every word, before the LED decode (emu_bench)
    this._ledBuf = [];

    this._init({ uf2, store, ...rest });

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
    if (this._midiInPending.length) this.sendMidi();
    if (this._ctl.pending.length) this._sendCtl();
    const t0 = performance.now();
    while (this.clock.nanos < untilNs && performance.now() - t0 < maxWallMs) {
      try {
        this._runSteps(batch, untilNs);
      } catch (e) { this.faulted = e.message; return; }
      this._firePending();
      if (this._midiInPending.length) this.sendMidi();   // (an upload fills the ring as it drains)
      if (this._ctl.pending.length) this._sendCtl();
      if (this._link?.busy) this._readMidi();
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
  // The pedal's own SysEx (replies, the stream) is kept out of it: `link` gets it.
  // `port` PORT_CONTROLLERS: the Controllers port's, all of it (a second ring, "ICAPCTLO";
  // an image without it sends the controllers' on the main port).
  takeMidi(port = PORT_MAIN) {
    if (port === PORT_CONTROLLERS) {
      this._readCtl();
      const out = this._ctl.out;
      this._ctl.out = [];
      return out;
    }
    this._readMidi();
    const out = this._midiOut;
    this._midiOut = [];
    return out;
  }

  _readCtl() {
    const ram = this._sram(), c = this._ctl;
    if (c.at >= 0 && !hasTag(ram, c.at, CTL_TAG)) { c.at = -1; c.read = 0; }
    if (c.at < 0 && (c.at = findTag(ram, CTL_TAG)) < 0) return;
    const RING = 512, h = c.at + 8;
    const head = (ram[h] | ram[h + 1] << 8 | ram[h + 2] << 16 | ram[h + 3] << 24) >>> 0;
    if (head - c.read > RING) c.read = head - RING;   // overrun: keep the newest
    for (; c.read < head; c.read++) c.out.push(ram[c.at + 12 + (c.read % RING)]);
  }

  _readMidi() {
    const ram = this._sram();
    if (this._midiAt >= 0 && !hasTag(ram, this._midiAt, MIDI_TAG)) { this._midiAt = -1; this._midiRead = 0; }
    if (this._midiAt < 0) {
      const tag = MIDI_TAG;
      outer: for (let i = 0; i + 8 <= ram.length; i += 4) {
        for (let k = 0; k < 8; k++) if (ram[i + k] !== tag[k]) continue outer;
        this._midiAt = i;
        break;
      }
      if (this._midiAt < 0) return;
    }
    const RING = 512;
    const h = this._midiAt + 8;
    const head = (ram[h] | ram[h + 1] << 8 | ram[h + 2] << 16 | ram[h + 3] << 24) >>> 0;
    if (head - this._midiRead > RING) this._midiRead = head - RING;   // overrun: keep the newest
    for (; this._midiRead < head; this._midiRead++) this._midiByte(ram[this._midiAt + 12 + (this._midiRead % RING)]);
    // What's been read (the firmware's streams that never wait fill only that
    // much: usb.nim's midi_try_write).
    const t = this._midiAt + 12 + RING, r = this._midiRead >>> 0;
    ram[t] = r & 0xff; ram[t + 1] = (r >>> 8) & 0xff; ram[t + 2] = (r >>> 16) & 0xff; ram[t + 3] = r >>> 24;
  }

  _midiByte(b) {
    if (this._sx) {
      if (b >= 0xf8) { this._midiOut.push(b); return; }          // real-time passes through
      if (b === 0xf7) {
        const m = [...this._sx, b];
        this._sx = null;
        if (isOurs(m)) this._reply(m);
        else this._midiOut.push(...m);
        return;
      }
      if (b & 0x80) { this._midiOut.push(...this._sx); this._sx = null; }   // abandoned
      else { this._sx.push(b); return; }
    }
    if (b === 0xf0) this._sx = [b];
    else this._midiOut.push(b);
  }

  _reply(m) { this.link.receive(m); }

  // The chip restarted (an engine with flashWrites: the watchdog): the
  // firmware sets its rings up again, maybe elsewhere (another slot's image),
  // and what was on its way in is lost, as over a cable to a rebooting pedal.
  _restarted() {
    this._midiAt = -1;
    this._midiRead = 0;
    this._midiInAt = -1;
    this._midiInPending = [];
    this._ctl = { at: -1, read: 0, out: [], inAt: -1, pending: [] };
    this._sx = null;
    this.onRestart?.();
  }

  // The protocol's client (pedal-link.mjs), as an editor talks to a real
  // pedal: info, the board, the stream, driving, the mode, SHOW, settings,
  // uploads. Its requests resolve as the pedal runs (runFor).
  get link() {
    return this._link ??= new PedalLink((bytes) => this.sendMidi(bytes), { timeoutMs: 0 });
  }

  // Change the running pedal without a restart: the program, then the config
  // (Uint8Arrays; either may be left out), uploaded over SysEx as an editor
  // would (SYSEX.md). The pedal applies each as it's committed and keeps what
  // it still has: switch states, memories, knob values (FIRMWARE-CHANGES 2).
  // Resolves to {ok, replies} once the pedal has answered every frame; ok is
  // false if anything was refused (a NAK: replies say why).
  upload(items = {}) { return this.link.upload(items); }

  // Send MIDI to the pedal, as if it came in over USB: raw bytes (status and
  // data, SysEx too). They go into a second ring in RAM ("ICAPMIIN", then the
  // count written, the count read, then 512 bytes) that the firmware drains
  // each pass. Bytes that don't fit yet, or come before the firmware has set
  // the ring up, wait for the next call or runFor. Returns false while there's
  // no ring (before boot, or an older image, which can't hear MIDI).
  // `port` PORT_CONTROLLERS: on the Controllers port (its ring "ICAPCTLI"; an image
  // without it: false, nothing sent).
  sendMidi(bytes = [], port = PORT_MAIN) {
    if (port === PORT_CONTROLLERS) return this._sendCtl(bytes);
    const ram = this._sram();
    if (this._midiInAt >= 0 && !hasTag(ram, this._midiInAt, MIDI_IN_TAG)) this._midiInAt = -1;
    if (this._midiInAt < 0) {
      const tag = MIDI_IN_TAG;
      outer: for (let i = 0; i + 8 <= ram.length; i += 4) {
        for (let k = 0; k < 8; k++) if (ram[i + k] !== tag[k]) continue outer;
        this._midiInAt = i;
        break;
      }
      if (this._midiInAt < 0) { this._midiInPending.push(...bytes); return false; }
    }
    this._midiInPending.push(...bytes);
    const RING = 512, at = this._midiInAt;
    const u32 = (o) => (ram[o] | ram[o + 1] << 8 | ram[o + 2] << 16 | ram[o + 3] << 24) >>> 0;
    let head = u32(at + 8);
    const tail = u32(at + 12);
    let n = 0;
    while (n < this._midiInPending.length && ((head - tail) >>> 0) < RING) {
      ram[at + 16 + (head % RING)] = this._midiInPending[n++] & 0xff;
      head = (head + 1) >>> 0;
    }
    this._midiInPending.splice(0, n);
    ram[at + 8] = head & 0xff; ram[at + 9] = (head >>> 8) & 0xff;
    ram[at + 10] = (head >>> 16) & 0xff; ram[at + 11] = (head >>> 24) & 0xff;
    return true;
  }

  _sendCtl(bytes = []) {
    const ram = this._sram(), c = this._ctl;
    c.pending.push(...bytes);
    if (c.inAt >= 0 && !hasTag(ram, c.inAt, CTL_IN_TAG)) c.inAt = -1;
    if (c.inAt < 0 && (c.inAt = findTag(ram, CTL_IN_TAG)) < 0) return false;
    const RING = 512, at = c.inAt;
    const u32 = (o) => (ram[o] | ram[o + 1] << 8 | ram[o + 2] << 16 | ram[o + 3] << 24) >>> 0;
    let head = u32(at + 8);
    const tail = u32(at + 12);
    let n = 0;
    while (n < c.pending.length && ((head - tail) >>> 0) < RING) {
      ram[at + 16 + (head % RING)] = c.pending[n++] & 0xff;
      head = (head + 1) >>> 0;
    }
    c.pending.splice(0, n);
    ram[at + 8] = head & 0xff; ram[at + 9] = (head >>> 8) & 0xff;
    ram[at + 10] = (head >>> 16) & 0xff; ram[at + 11] = (head >>> 24) & 0xff;
    return true;
  }
}
