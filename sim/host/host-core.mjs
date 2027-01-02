// The pedal on the host engine: the firmware's own code built to wasm over a
// host HAL (api.nim, build.sh -> build/host.wasm), with no CPU emulated. The
// same API as the emulator's pedal (../pedal-core.mjs: runFor, the inputs,
// getLeds, takeMidi, sendMidi, upload, clock.nanos, lastSpiNs, ...), so the
// page, the editor's Play and the node tools can run on either. Browser-safe.
//
//   const core = new HostCore({ host: compiledHostWasmModule, lcd, store, board });
//
// Time is the host's: runFor advances it, and the firmware runs a pass of each
// core's loop every 4 ms of it (and at once after an input), as the device's
// single-core main loop does. A pass takes no simulated time, so nothing
// here runs slower than the clock: what costs time on the device (a redraw,
// the panel bring-up, flash writes) is free.
//
// `board`: the board's name ('std10', the default; 'diy': the headless DIY
// demo; 's3_devkitc', 's3_supermini': the ESP32-S3 boards; or a board's full
// name, src/icaptain/boards.nim; or a board described as JSON; any of them with
// '+screen' after it: one with no screen given the STD10's, as the editor draws
// a headless board's, sim/host/api.nim). `lcd`: a display
// decoder (anything with push(dc, byte), e.g. ../st7789.mjs) fed what each
// flush drew, as the emulator feeds it SPI bytes; or `lcdDirect` and
// lcdFrame() for the RGBA frame.

import { PedalCore, PedalLink, REGION, REGION_HEAD, PORT_MAIN, PORT_CONTROLLERS } from '../pedal-core.mjs';

const MIN_PRESS_NS = 30_000_000;   // a click is held at least this long (as the emulator's)
const STEP_NS = 4_000_000;         // with a stop() to check: one pass at a time
const CHUNK_NS = 50_000_000;       // without: this much per call

// The WASI imports Nim's runtime links (its fatal-error path): print, then stop.
function wasiStubs(getMemory) {
  const ENOSYS = 52;
  const known = {
    fd_write: (fd, iovs, n, nwritten) => {
      const dv = new DataView(getMemory().buffer);
      let s = '', total = 0;
      for (let i = 0; i < n; i++) {
        const p = dv.getUint32(iovs + i * 8, true), len = dv.getUint32(iovs + i * 8 + 4, true);
        s += new TextDecoder().decode(new Uint8Array(getMemory().buffer, p, len));
        total += len;
      }
      dv.setUint32(nwritten, total, true);
      (fd === 2 ? console.error : console.log)(s);
      return 0;
    },
    fd_close: () => 0,
    fd_seek: () => 0,
    proc_exit: (code) => { throw new Error('host: exit ' + code); },
  };
  return new Proxy(known, { get: (t, name) => t[name] ?? (() => ENOSYS) });
}

// A fresh instance's exports (each has its own memory: its own pedal).
export function instantiateHost(module) {
  let memory = null;
  const inst = new WebAssembly.Instance(module, { wasi_snapshot_preview1: wasiStubs(() => memory) });
  memory = inst.exports.memory;
  const x = inst.exports;
  x._initialize();
  x.icap_init();
  return x;
}

const text = (x, ptr, len) => new TextDecoder().decode(new Uint8Array(x.memory.buffer, ptr, len));
const bytesOf = (v) => (v == null ? null : v instanceof Uint8Array ? v : new Uint8Array(v));

export class HostCore {
  // `uniqueId`: the pedal's unique ID (8 bytes; default "ICAPHOST").
  constructor({ host, lcd = null, lcdDirect = false, onLeds, store, board = '', uniqueId = null } = {}) {
    if (!(host instanceof WebAssembly.Module)) throw new Error('HostCore: pass host: a compiled host.wasm module');
    this.module = host;
    this.lcd = lcd;
    this.lcdDirect = lcdDirect;
    this.onLeds = onLeds;
    this.boardName = board;
    this.engine = 'host';
    this.dual = false;
    this._baseNs = 0;        // the clock before the last restart
    this._sx = null;         // a SysEx message coming out, while it's incomplete
    this._midiOut = [];      // MIDI out not yet taken
    this._ctlOut = [];       // ...the Controllers port's
    this._link = null;       // the protocol's client (`link`)
    this.uniqueId = uniqueId ? Uint8Array.from(uniqueId) : null;
    this._pending = [];      // {at: ns, fn} actions scheduled in simulated time
    this._downNs = {};
    this.lastInputNs = 0;
    this.lastSpiNs = 0;      // the last flush (the emulator's last SPI byte)
    this.lastBusyNs = 0;
    this.working = false;    // (the emulator's long runs: a pass here takes no time)
    this.everParked = false;
    this.faulted = null;
    this.instrs = 0;         // passes run (the emulator counts instructions)
    this.power = { usb: true, batteryMv: 2600 };
    const self = this;
    this.clock = { get nanos() { return self._baseNs + self.x.icap_now_us() * 1000; } };
    this._boot(store);
  }

  _boot(store) {
    const x = this.x = instantiateHost(this.module);
    const program = bytesOf(store?.program), config = bytesOf(store?.config);
    // (As the emulator's flash regions: no more than a pedal holds, though nothing here would stop it.)
    if (Math.max(program?.length ?? 0, config?.length ?? 0) + REGION_HEAD > REGION) throw new Error('too big for its flash region');
    if (program?.length) { this._put(program); x.icap_store_set(0, program.length); }
    if (config?.length) { this._put(config); x.icap_store_set(1, config.length); }
    if (this.uniqueId) { this._put(this.uniqueId); x.icap_set_unique_id(); }
    const name = new TextEncoder().encode(this.boardName);
    this._put(name);
    const switches = x.icap_boot(name.length);
    this.board = {
      name: text(x, x.icap_board_name_ptr(), x.icap_board_name_len()),
      switches,
      pedals: x.icap_expression_count(),
      display: { present: !!x.icap_lcd_present(), width: x.icap_lcd_w(), height: x.icap_lcd_h() },
    };
    this.leds = new Array(switches).fill(0);
    this.exp = new Array(this.board.pedals).fill(0);
    this._applyPower();
  }

  // Copy bytes into the module's scratch buffer.
  _put(bytes) {
    const p = this.x.icap_buf(bytes.length);
    new Uint8Array(this.x.memory.buffer, p, bytes.length).set(bytes);
  }

  // The store as it is now (after uploads and saves): {program, config}.
  store() {
    const x = this.x, copy = (k) => {
      const n = x.icap_store_len(k);
      return n ? new Uint8Array(x.memory.buffer, x.icap_store_ptr(k), n).slice() : new Uint8Array(0);
    };
    return { program: copy(0), config: copy(1) };
  }

  // ---- running -------------------------------------------------------------
  // Advance the clock to `untilNs`, or until `maxWallMs` of wall time passes,
  // or `stop()` returns true (checked after every pass when given).
  runFor({ untilNs = Infinity, maxWallMs = 1e9, stop = null } = {}) {
    const t0 = performance.now();
    while (!this.faulted && this.clock.nanos < untilNs && performance.now() - t0 < maxWallMs) {
      const now = this.clock.nanos;
      let to = Math.min(untilNs, now + (stop ? STEP_NS : CHUNK_NS));
      for (const p of this._pending) if (p.at < to) to = Math.max(p.at, now);
      try {
        // (the clock counts whole microseconds: round up, so it reaches `to`)
        this.x.icap_run(Math.max(1, Math.ceil((to - now) / 1000)) / 1000);
      } catch (e) { this.faulted = e.message; return; }
      this._firePending();
      this._afterRun();
      if (stop && stop()) return;
    }
  }

  get busy() { return this._pending.length > 0; }

  _firePending() {
    if (!this._pending.length) return;
    const now = this.clock.nanos;
    this._pending = this._pending.filter((p) => {
      if (now >= p.at) { p.fn(); this.lastInputNs = now; return false; }
      return true;
    });
    try { this.x.icap_run(0); } catch (e) { this.faulted = e.message; }   // the pass the input wakes
  }

  // After a run: faults, MIDI out, the LEDs, the display, a restart.
  _afterRun() {
    const x = this.x;
    if (x.icap_fault_len()) { this.faulted = text(x, x.icap_fault_ptr(), x.icap_fault_len()); return; }
    this.instrs = x.icap_passes();
    this._readMidi();
    this._readCtl();
    if (x.icap_pixels_take_dirty()) {
      const px = new Uint32Array(x.memory.buffer, x.icap_pixels_ptr(), this.leds.length * x.icap_pixels_per_switch());
      const per = x.icap_pixels_per_switch();
      let changed = false;
      for (let i = 0; i < this.leds.length; i++) {
        if (px[i * per] !== this.leds[i]) { this.leds[i] = px[i * per]; changed = true; }
      }
      if (changed && this.onLeds) this.onLeds(this.getLeds());
    }
    const flush = x.icap_last_flush_us();
    if (flush) this.lastSpiNs = this._baseNs + flush * 1000;
    if (this.lcd && !this.lcdDirect) this._replayAreas();
    if (x.icap_rebooted()) this._restart();
  }

  // The firmware asked for a restart: boot a fresh instance on what's stored.
  _restart() {
    const store = this.store(), at = this.clock.nanos;
    this._boot(store);
    this._baseNs = at;
    this._afterRun();
  }

  // What the flushes since the last call drew, as ST7789 bytes for `lcd`.
  _replayAreas() {
    const x = this.x, n = x.icap_areas_len();
    if (!n) return;
    const areas = new Int16Array(x.memory.buffer, x.icap_areas_ptr(), n).slice();
    x.icap_areas_clear();
    const w = x.icap_lcd_w(), wire = new Uint8Array(x.memory.buffer, x.icap_fb_wire_ptr(), w * x.icap_lcd_h() * 2);
    const lcd = this.lcd;
    for (let k = 0; k < n; k += 4) {
      const [x1, y1, x2, y2] = areas.subarray(k, k + 4);
      lcd.push(false, 0x2a); for (const b of [x1 >> 8, x1 & 0xff, x2 >> 8, x2 & 0xff]) lcd.push(true, b);
      lcd.push(false, 0x2b); for (const b of [y1 >> 8, y1 & 0xff, y2 >> 8, y2 & 0xff]) lcd.push(true, b);
      lcd.push(false, 0x2c);
      for (let y = y1; y <= y2; y++) {
        for (let o = (y * w + x1) * 2, end = (y * w + x2) * 2 + 2; o < end; o++) lcd.push(true, wire[o]);
      }
    }
  }

  // With lcdDirect: the RGBA frame (a view into the module's memory; copy it
  // out) if anything was drawn since the last call, else null.
  lcdFrame() {
    const x = this.x;
    if (!x.icap_fb_take_dirty()) return null;
    return new Uint8ClampedArray(x.memory.buffer, x.icap_fb_ptr(), x.icap_lcd_w() * x.icap_lcd_h() * 4);
  }

  // ---- inputs (as the emulator's: literal, a too-quick release deferred) ----
  _press(key, set) {
    set(true);
    this._downNs[key] = this.clock.nanos;
    this.lastInputNs = this.clock.nanos;
  }
  _release(key, set) {
    const at = (this._downNs[key] ?? 0) + MIN_PRESS_NS;
    const fn = () => set(false);
    if (this.clock.nanos >= at) { fn(); this.lastInputNs = this.clock.nanos; }
    else this._pending.push({ at, fn });
  }
  switchDown(i) {
    if (i >= 0 && i < this.leds.length) this._press('s' + i, (d) => this.x.icap_switch(i, d ? 1 : 0));
  }
  switchUp(i) {
    if (i >= 0 && i < this.leds.length) this._release('s' + i, (d) => this.x.icap_switch(i, d ? 1 : 0));
  }
  encoderDown() { this._press('enc', (d) => this.x.icap_encoder_push(d ? 1 : 0)); }
  encoderUp() { this._release('enc', (d) => this.x.icap_encoder_push(d ? 1 : 0)); }
  holdEncoder(emuMs = 1600) {
    this.encoderDown();
    this._pending.push({ at: this.clock.nanos + emuMs * 1e6, fn: () => this.x.icap_encoder_push(0) });
  }
  // One step = one detent.
  encoderTurn(dir = 1, steps = 1) {
    this.x.icap_encoder_turn(dir > 0 ? steps : -steps);
    this.lastInputNs = this.clock.nanos;
  }
  // Expression pedal j position, 0..1 (heel..toe), as a 12-bit ADC reading.
  setExpression(j, frac) {
    if (j < 0 || j >= this.exp.length) return;
    this.exp[j] = Math.max(0, Math.min(1, frac));
    this.x.icap_expression(j, Math.round(this.exp[j] * 4095));
  }
  setPower({ usb, batteryMv } = {}) {
    if (usb !== undefined) this.power.usb = !!usb;
    if (batteryMv !== undefined) this.power.batteryMv = Math.max(0, batteryMv);
    this._applyPower();
  }
  _applyPower() { this.x.icap_power(this.power.usb ? 1 : 0, this.power.batteryMv); }

  // ---- outputs -------------------------------------------------------------
  getLeds() { return this.leds.map((c) => '#' + c.toString(16).padStart(6, '0')); }
  emuMs() { return this.clock.nanos / 1e6; }
  // What the firmware wrote to the serial port (the hardware probe's report).
  takeSerial() {
    const x = this.x, s = text(x, x.icap_serial_ptr(), x.icap_serial_len());
    x.icap_serial_clear();
    return s;
  }

  // MIDI out since the last call, as bytes; the pedal's replies to an upload
  // are kept out of it (PedalCore's handling, shared).
  // `port` PORT_CONTROLLERS: the Controllers port's (CONTROLLERS.md), all of it.
  takeMidi(port = PORT_MAIN) {
    if (port !== PORT_CONTROLLERS) return PedalCore.prototype.takeMidi.call(this);
    this._readCtl();
    const out = this._ctlOut;
    this._ctlOut = [];
    return out;
  }
  _readCtl() {
    const x = this.x, n = x.icap_ctl_out_len?.() ?? 0;
    if (!n) return;
    this._ctlOut.push(...new Uint8Array(x.memory.buffer, x.icap_ctl_out_ptr(), n));
    x.icap_ctl_out_clear();
    if (this._ctlOut.length > 65536) this._ctlOut.splice(0, this._ctlOut.length - 65536);   // (never taken: the newest)
  }
  _readMidi() {
    const x = this.x, n = x.icap_midi_out_len();
    if (!n) return;
    const bytes = new Uint8Array(x.memory.buffer, x.icap_midi_out_ptr(), n).slice();
    x.icap_midi_out_clear();
    for (const b of bytes) this._midiByte(b);
  }
  _midiByte(b) { PedalCore.prototype._midiByte.call(this, b); }
  _reply(m) { this.link.receive(m); }
  // The protocol's client, as PedalCore's (pedal-link.mjs).
  get link() {
    return this._link ??= new PedalLink((bytes) => this.sendMidi(bytes), { timeoutMs: 0 });
  }

  // MIDI in, as if over USB: raw bytes, read on the firmware's next pass (`port`
  // PORT_CONTROLLERS: on the Controllers port).
  sendMidi(bytes = [], port = PORT_MAIN) {
    if (!bytes.length) return true;
    const ctl = port === PORT_CONTROLLERS;
    if (ctl && !this.x.icap_ctl_in) return false;
    this._put(Uint8Array.from(bytes, (b) => b & 0xff));
    if (ctl) this.x.icap_ctl_in(bytes.length); else this.x.icap_midi_in(bytes.length);
    return true;
  }

  // Change the running pedal without a restart, over SysEx as an editor does
  // (PedalCore.upload): resolves to {ok, replies} once every frame is answered.
  upload(items = {}) { return PedalCore.prototype.upload.call(this, items); }
}
