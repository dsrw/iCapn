// Browser driver: the shared sim core (../core.mjs) paced against the wall
// clock, rendering the ST7789 into a canvas ImageData. Exposes window.IcapSim
// and (once constructed by the page) window.sim for scripting/automation.
//
// Pacing: each animation frame advances the emulated clock to match wall time
// (1x), within a per-frame CPU budget. The firmware parks its core between
// main-loop passes, and the core fast-forwards a parked core to its next timer
// alarm, so an idle device costs a few percent of one host core; busy stretches
// (full redraws) use the budget and briefly run slower than realtime. Lag beyond
// MAX_DEBT_MS is dropped rather than replayed, so the sim never "catches up" in a
// burst after a stall (or a backgrounded tab).
//
// Engine: the Nim emulator (../nemu, about 3x faster) when build.sh bundled it
// (it does when ../../build/nemu.wasm exists), else rp2040js. `?engine=js` or
// `?engine=nemu` in the page's URL, or `engine` in the options, picks one.

import { IcapCore } from '../core.mjs';
import { NemuCore } from '../nemu/nemu-core.mjs';
import { UF2_B64 } from './uf2-data.mjs';
import { NEMU_WASM_B64 } from './nemu-data.mjs';
import { ST7789Canvas } from './st7789-canvas.mjs';

const FRAME_BUDGET_MS = 12;   // max emulation CPU per animation frame
const MAX_DEBT_MS = 100;      // max emulated-time lag carried between frames

function b64ToBytes(b64) {
  const bin = atob(b64);
  const u = new Uint8Array(bin.length);
  for (let i = 0; i < bin.length; i++) u[i] = bin.charCodeAt(i);
  return u;
}

const simClass = (Engine) => class extends Engine {
  constructor({ imageData, onLeds, uf2, store, nemu } = {}) {
    const lcd = new ST7789Canvas(imageData);
    super({ uf2: uf2 ?? b64ToBytes(UF2_B64), lcd, onLeds, store, nemu });
    this._raf = null;
    this._lastWall = 0;
    this._debtMs = 0;
    this._busyMs = 0;     // emulation CPU spent, for the load readout
    this._wallMs = 0;
    this._emuAdvNs = 0;   // emulated time advanced, for the speed readout
  }

  // Advance emulated time by `wallMs` of wall time (1x), within the budget.
  step(wallMs) {
    const t0 = performance.now();
    const n0 = this.clock.nanos;
    const debt = Math.min(MAX_DEBT_MS, this._debtMs + wallMs);
    this.runFor({ untilNs: n0 + debt * 1e6, maxWallMs: FRAME_BUDGET_MS, batch: 5_000 });
    const advMs = (this.clock.nanos - n0) / 1e6;
    this._debtMs = Math.max(0, debt - advMs);
    this._busyMs += performance.now() - t0;
    this._wallMs += wallMs;
    this._emuAdvNs += this.clock.nanos - n0;
  }

  start() {
    if (this._raf) return;
    this._debtMs = 0;
    this._lastWall = performance.now();
    const frame = (now) => {
      const dt = Math.min(now - this._lastWall, MAX_DEBT_MS);
      this._lastWall = now;
      this.step(dt);
      this._raf = requestAnimationFrame(frame);
    };
    this._raf = requestAnimationFrame(frame);
  }
  stop() { if (this._raf) { cancelAnimationFrame(this._raf); this._raf = null; } }

  // Back-compat convenience (automation): a click, and one-shot hold.
  tapSwitch(i) { this.switchDown(i); this.switchUp(i); }
  tapEncoder() { this.encoderDown(); this.encoderUp(); }
  encoderPush(down) { if (down) this.encoderDown(); else this.encoderUp(); }
  emuUs() { return this.clock.nanos / 1000; }

  // Since the last call: emulated/wall speed and the share of wall time spent
  // emulating (≈ one host core's load).
  takeLoad() {
    const w = this._wallMs || 1;
    const r = { speed: this._emuAdvNs / 1e6 / w, load: this._busyMs / w };
    this._busyMs = 0; this._wallMs = 0; this._emuAdvNs = 0;
    return r;
  }
  stats() { return { instrs: this.instrs, emuMs: Math.round(this.emuMs()) }; }
};

export const IcapSimJs = simClass(IcapCore);
export const IcapSimNemu = simClass(NemuCore);

let nemuModule = null;
function pickEngine(engine) {
  if (!engine && typeof location !== 'undefined') engine = new URLSearchParams(location.search).get('engine');
  if (engine === 'nemu' && !NEMU_WASM_B64) throw new Error('this bundle has no Nim emulator (build it: sim/nemu/build.sh)');
  return engine || (NEMU_WASM_B64 ? 'nemu' : 'js');
}

// `new IcapSim(options)`: a sim on the chosen engine (see the top).
export function IcapSim(options = {}) {
  if (pickEngine(options.engine) === 'nemu') {
    nemuModule ??= new WebAssembly.Module(b64ToBytes(NEMU_WASM_B64));
    return new IcapSimNemu({ ...options, nemu: nemuModule });
  }
  return new IcapSimJs(options);
}

if (typeof window !== 'undefined') window.IcapSim = IcapSim;
