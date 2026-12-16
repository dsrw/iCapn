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
// Engine: the Nim emulator (../nemu, built to wasm and embedded by build.sh)
// running the firmware's uf2, or the host engine (../host: the firmware's own
// code built to wasm, no CPU emulated; any board, not only an RP2040's). The
// `engine` option ('nemu' or 'host'), else the page's URL (?engine=host: the
// sim page, the editor's Play), else ENGINE_DEFAULT.
// Dual-core (the emulator only: the firmware's core1 emulated too, as on
// silicon): the `dual` option, else the URL (?dual=1 or ?dual=0), else
// DUAL_DEFAULT.

import { NemuCore } from '../nemu/nemu-core.mjs';
import { HostCore } from '../host/host-core.mjs';
import { UF2_B64 } from './uf2-data.mjs';
import { NEMU_WASM_B64 } from './nemu-data.mjs';
import { HOST_WASM_B64 } from './host-data.mjs';

export const ENGINE_DEFAULT = 'nemu';
export const DUAL_DEFAULT = true;    // not slower than one core (bench_dual.sh), and as on silicon
const FRAME_BUDGET_MS = 12;   // max emulation CPU per animation frame
const MAX_DEBT_MS = 100;      // max emulated-time lag carried between frames

const urlParam = (name) => {
  try { return new URLSearchParams(globalThis.location?.search ?? '').get(name) ?? undefined; } catch { return undefined; }
};
function dualFromUrl() {
  const v = urlParam('dual');
  return v === undefined ? undefined : v !== '0' && v !== 'false';
}

function b64ToBytes(b64) {
  const bin = atob(b64);
  const u = new Uint8Array(bin.length);
  for (let i = 0; i < bin.length; i++) u[i] = bin.charCodeAt(i);
  return u;
}

// What the pages read as `sim.lcd`: `dirty` copies a changed frame into the
// ImageData they paint.
class FrameView {
  constructor(core, imageData) { this.core = core; this.data = imageData.data; this._dirty = true; }
  get dirty() {
    const f = this.core.lcdFrame();
    if (f) { this.data.set(f); this._dirty = true; }
    return this._dirty;
  }
  set dirty(v) { this._dirty = v; }
}

// `engineOptions`: the engine's constructor options from the page's.
const simClass = (Engine, engineOptions) => class extends Engine {
  constructor(options = {}) {
    // The engine decodes the display itself; `lcd` copies its frame into the
    // page's ImageData when the page asks whether it changed (`lcd.dirty`).
    super(engineOptions(options));
    this.lcd = new FrameView(this, options.imageData);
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

  // Boot at full speed instead of in real time: run until the home screen has
  // been drawn (past `minMs` of emulated time, then `quietMs` with no display
  // traffic), at most `maxMs` emulated or `maxWallMs` of wall time. Then
  // start() paces from there. The editor's Play uses it, so a restart is quick.
  bootFast({ minMs = 1500, quietMs = 200, maxMs = 4000, maxWallMs = 2000 } = {}) {
    const t = performance.now();
    while (this.clock.nanos < maxMs * 1e6 && performance.now() - t < maxWallMs && !this.faulted) {
      this.runFor({ untilNs: this.clock.nanos + 50e6, maxWallMs: 500 });
      if (this.clock.nanos >= minMs * 1e6 && this.clock.nanos - this.lastSpiNs >= quietMs * 1e6) break;
    }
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
  stats() {
    const s = { engine: this.engine ?? 'nemu', instrs: this.instrs, emuMs: Math.round(this.emuMs()), dual: this.dual };
    if (this.dual) s.coreInstrs = this.coreInstrs();
    return s;
  }
};

const IcapSimNemu = simClass(NemuCore, ({ onLeds, uf2, store, nemu, dual, quantum }) => ({
  uf2: uf2 ?? b64ToBytes(UF2_B64), lcd: null, onLeds, store, nemu, lcdDirect: true,
  dual: dual ?? dualFromUrl() ?? DUAL_DEFAULT, quantum }));
const IcapSimHost = simClass(HostCore, ({ onLeds, store, host, board, uniqueId }) => ({
  host, lcdDirect: true, onLeds, store, board: board ?? urlParam('board') ?? '', uniqueId }));
let nemuModule = null, hostModule = null;

// `new IcapSim(options)`: a sim on the Nim emulator, or with `engine: 'host'`
// (or ?engine=host) on the host engine. `options.nemu` / `options.host` may be
// a WebAssembly.Module compiled elsewhere; else the embedded one is compiled
// here. The host engine also takes `board` (or ?board=): 'std10', 'diy', ...
export function IcapSim(options = {}) {
  const engine = options.engine ?? urlParam('engine') ?? ENGINE_DEFAULT;
  if (engine === 'host') {
    if (options.host) return new IcapSimHost(options);
    hostModule ??= new WebAssembly.Module(b64ToBytes(HOST_WASM_B64));
    return new IcapSimHost({ ...options, host: hostModule });
  }
  if (options.nemu) return new IcapSimNemu(options);
  nemuModule ??= new WebAssembly.Module(b64ToBytes(NEMU_WASM_B64));
  return new IcapSimNemu({ ...options, nemu: nemuModule });
}

// The embedded emulator's bytes (for compiling it another way: diagnostics).
export const nemuWasmBytes = () => b64ToBytes(NEMU_WASM_B64);
if (typeof window !== 'undefined') window.IcapSimWasmBytes = nemuWasmBytes;

if (typeof window !== 'undefined') window.IcapSim = IcapSim;
import * as IcapLink from '../pedal-link.mjs'; if (typeof window !== 'undefined') window.IcapLink = IcapLink;
// A connected pedal's screen, live (MIRROR.md): its core1 on the host engine, fed
// the stream the pedal sends (the editor's pedal.js makes one when the pedal runs
// the firmware this page carries: the host engine here is the same build's).
import { MirrorView } from '../mirror-view.mjs';
const IcapMirror = {
  create(options = {}) {
    hostModule ??= new WebAssembly.Module(b64ToBytes(HOST_WASM_B64));
    return new MirrorView({ ...options, host: hostModule });
  },
};
if (typeof window !== 'undefined') window.IcapMirror = IcapMirror;
// The firmware this page carries (the uf2 it boots the simulator with): what a
// connected pedal should run, and what the editor updates it to (firmware.mjs).
import { readFirmware } from '../firmware.mjs';
let firmware = null;
const IcapFirmware = { get() { return firmware ??= readFirmware(b64ToBytes(UF2_B64)); } };
if (typeof window !== 'undefined') window.IcapFirmware = IcapFirmware;
