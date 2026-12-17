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
// Engine: the Nim emulator (../nemu) running the firmware's uf2, or the host
// engine (../host: the firmware's own code built to wasm, no CPU emulated; any
// board, not only an RP2040's). The `engine` option ('nemu' or 'host'), else the
// page's URL (?engine=host, ?engine=nemu), else the script tag's `data-engine`
// (the editor's: host), else ENGINE_DEFAULT (the simulator page's: the emulator).
// Dual-core (the emulator only: the firmware's core1 emulated too, as on
// silicon): the `dual` option, else the URL (?dual=1 or ?dual=0), else
// DUAL_DEFAULT.
//
// Loading: this script is code only. The engines and the firmware are files of
// their own beside it (pack.mjs, run by build.sh: web/assets/, each named by its
// content), fetched when needed: the page's engine as this script loads, another
// when asked for (`IcapSimLoader.load(engine)`, which `new IcapSim` needs done
// first), the firmware's description on Connect, its image only for an update
// (or for the emulator, which boots it: all of it but the slot it doesn't run).
// Unbundled (node), there are none: pass `nemu`/`host` (compiled modules) and
// `uf2` yourself (../engine.mjs has them).

import { NemuCore } from '../nemu/nemu-core.mjs';
import { HostCore } from '../host/host-core.mjs';
import { remoteFirmware } from '../firmware.mjs';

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

// The build's files ({dir, host, nemu, firmware}: pack.mjs defines it), found
// beside this script.
const ASSETS = typeof __ICAP_ASSETS__ === 'undefined' ? null : __ICAP_ASSETS__;
const SCRIPT = typeof document !== 'undefined' ? document.currentScript : null;
const BASE = ASSETS && SCRIPT?.src ? new URL(ASSETS.dir, SCRIPT.src) : null;
const PAGE_ENGINE = SCRIPT?.dataset?.engine;
const pageEngine = () => urlParam('engine') ?? PAGE_ENGINE ?? ENGINE_DEFAULT;
const assetUrl = (file) => {
  if (!BASE) throw new Error('IcapSim: no files to fetch here (unbundled): pass the compiled modules and the uf2');
  return new URL(file, BASE);
};

async function fetchOk(url) {
  const r = await fetch(url);
  if (!r.ok) throw new Error(`couldn't fetch ${url.pathname ?? url} (${r.status})`);
  return r;
}
async function compileWasm(url) {
  if (WebAssembly.compileStreaming) {
    try { return await WebAssembly.compileStreaming(fetchOk(url)); } catch (e) {
      if (!(e instanceof TypeError)) throw e;       // (served as something other than application/wasm)
    }
  }
  return WebAssembly.compile(await (await fetchOk(url)).arrayBuffer());
}

// Each thing fetched once (again after a failure).
const once = (fn) => {
  let p = null;
  return () => p ??= fn().catch((e) => { p = null; throw e; });
};
const compiled = { host: null, nemu: null };
let carried = null, uf2Bytes = null;
const loadHost = once(() => compileWasm(assetUrl(ASSETS.host)).then((m) => (compiled.host = m)));
const loadNemu = once(() => compileWasm(assetUrl(ASSETS.nemu)).then((m) => (compiled.nemu = m)));
const loadFirmware = once(() => fetchOk(assetUrl(ASSETS.firmware)).then((r) => r.json()).then((meta) =>
  (carried = remoteFirmware(meta, async (file) => new Uint8Array(await (await fetchOk(assetUrl(file))).arrayBuffer())))));
const loadUf2 = once(() => loadFirmware().then((f) => f.bootUf2()).then((u) => (uf2Bytes = u)));

// What a page asks before it makes a sim: `engine` (else the page's) loaded?
// `load(engine)` resolves when it is (the emulator: its wasm and the firmware
// it boots); `engine` the page's.
export const IcapSimLoader = {
  get engine() { return pageEngine(); },
  loaded(engine = pageEngine()) { return engine === 'host' ? !!compiled.host : !!compiled.nemu && !!uf2Bytes; },
  load(engine = pageEngine()) {
    return engine === 'host' ? loadHost().then(() => {}) : Promise.all([loadNemu(), loadUf2()]).then(() => {});
  },
  // The emulator's wasm, as bytes (diagnostics: to compile it another way).
  async nemuBytes() { return new Uint8Array(await (await fetchOk(assetUrl(ASSETS.nemu))).arrayBuffer()); },
};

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
  // What holding the push does, at once (SysEx INPUT 5, as an editor sends it).
  encoderHold() { return this.link.hold().catch((e) => this.onError?.(e)); }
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
  uf2, lcd: null, onLeds, store, nemu, lcdDirect: true,
  dual: dual ?? dualFromUrl() ?? DUAL_DEFAULT, quantum }));
const IcapSimHost = simClass(HostCore, ({ onLeds, store, host, board, uniqueId }) => ({
  host, lcdDirect: true, onLeds, store, board: board ?? urlParam('board') ?? '', uniqueId }));

// `new IcapSim(options)`: a sim on the Nim emulator, or with `engine: 'host'`
// (or ?engine=host, or the page's) on the host engine. `options.nemu` /
// `options.host` may be a WebAssembly.Module compiled elsewhere (and `uf2` the
// firmware); else the ones fetched here, which IcapSimLoader.load must have
// done. The host engine also takes `board` (or ?board=): 'std10', 'diy', ...
export function IcapSim(options = {}) {
  const engine = options.engine ?? pageEngine();
  const unloaded = () => new Error(`IcapSim: the ${engine === 'host' ? 'host engine' : 'emulator'} isn't loaded: IcapSimLoader.load('${engine}') first`);
  if (engine === 'host') {
    const host = options.host ?? compiled.host;
    if (!host) throw unloaded();
    return new IcapSimHost({ ...options, host });
  }
  const nemu = options.nemu ?? compiled.nemu, uf2 = options.uf2 ?? uf2Bytes;
  if (!nemu || !uf2) throw unloaded();
  return new IcapSimNemu({ ...options, nemu, uf2 });
}

if (typeof window !== 'undefined') {
  window.IcapSim = IcapSim;
  window.IcapSimLoader = IcapSimLoader;
  // The page's engine, fetched as it loads (with the page's own scripts).
  if (BASE) IcapSimLoader.load().catch((e) => console.error('the simulator:', e.message));
}
import * as IcapLink from '../pedal-link.mjs'; if (typeof window !== 'undefined') window.IcapLink = IcapLink;
// A connected pedal's screen, live (MIRROR.md): its core1 on the host engine, fed
// the stream the pedal sends (the editor's pedal.js makes one when the pedal runs
// the firmware this page carries: the host engine here is the same build's).
// `load()` first (pedal.js's connect does): the host engine, if it isn't yet.
import { MirrorView } from '../mirror-view.mjs';
const IcapMirror = {
  load: () => loadHost().then(() => {}),
  create(options = {}) {
    const host = options.host ?? compiled.host;
    if (!host) throw new Error('IcapMirror: the host engine isn\'t loaded: IcapMirror.load() first');
    return new MirrorView({ ...options, host });
  },
};
if (typeof window !== 'undefined') window.IcapMirror = IcapMirror;
// The firmware this page carries (what the simulator boots): what a connected
// pedal should run, and what the editor updates it to (firmware.mjs). `load()`
// fetches its description (version, build, slots); its `image(slot)` and `uf2()`
// fetch the image itself, as needed. `get()`: the description, once loaded (else null).
const IcapFirmware = { load: loadFirmware, get: () => carried };
if (typeof window !== 'undefined') window.IcapFirmware = IcapFirmware;
