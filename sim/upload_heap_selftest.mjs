// A config as big as the pedal takes, uploaded again and again by the editor's
// Pedal (web/editor/app/pedal.js) to the emulated pedal, as an editor session
// does on every change: each one must go through, and the pedal's heap and
// core0's stack must keep their room (the pedal's heap is the hardware's).
// The heap is read from the firmware's own malloc state (its symbols from
// csource/build/icaptain_a.elf), core0's stack by painting it. Then a
// firmware's DATA (the first 128 KB of one, then ABORT; this emulator doesn't
// write flash), in 1 KB frames as many in flight as INFO says, the same.
//   node upload_heap_selftest.mjs            (N=8 uploads; PEAK=1 also finds
//                                             the most in use at once: slow)
// Needs nim, the firmware build (build_pico.sh), ../build/nemu.wasm (web/build.sh).
import { readFileSync, mkdirSync } from 'node:fs';
import { execFileSync } from 'node:child_process';
import { createRequire } from 'node:module';
import { join, dirname } from 'node:path';
import { fileURLToPath } from 'node:url';
import * as IcapLink from './pedal-link.mjs';
import { newCore } from './engine.mjs';
import { readFirmware } from './firmware.mjs';
import { exitWhenIdle } from './exit-when-idle.mjs';

const HERE = dirname(fileURLToPath(import.meta.url));
const ROOT = join(HERE, '..');
const require = createRequire(import.meta.url);
mkdirSync(join(ROOT, 'build'), { recursive: true });
const BRIDGE = join(ROOT, 'build/connect_bridge.js');
execFileSync('nim', ['js', '-d:nodejs', '-d:release', '--hints:off', '--warnings:off', `-o:${BRIDGE}`,
                     join(HERE, 'connect_bridge.nim')], { stdio: ['ignore', 'ignore', 'inherit'] });
require(BRIDGE);
const upload = (doc) => JSON.parse(globalThis.icapConnect.upload(JSON.stringify(doc)));
const Pedal = require('../web/editor/app/pedal.js');

let failed = 0;
const check = (name, ok, extra = '') => { if (!ok) { failed++; console.log('FAIL', name, extra); } else console.log('ok  ', name, extra); };

// ---- the firmware's symbols (ELF32 little-endian: .symtab and its strings) ----------
function symbols(path) {
  const b = readFileSync(path), u32 = (o) => b.readUInt32LE(o), u16 = (o) => b.readUInt16LE(o);
  const shoff = u32(0x20), shsize = u16(0x2e), shnum = u16(0x30), out = {};
  for (let i = 0; i < shnum; i++) {
    const sh = shoff + i * shsize;
    if (u32(sh + 4) !== 2) continue;                                  // SHT_SYMTAB
    const off = u32(sh + 16), size = u32(sh + 20), str = shoff + u32(sh + 24) * shsize, stroff = u32(str + 16);
    for (let s = off; s < off + size; s += 16) {
      let n = stroff + u32(s), e = n;
      while (b[e]) e++;
      out[b.toString('latin1', n, e)] = u32(s + 4);
    }
  }
  return out;
}
const SYM = symbols(join(ROOT, 'csource/build/icaptain_a.elf'));
const HEAP0 = SYM.__end__, LIMIT = SYM.__HeapLimit, STACK_TOP = SYM.__StackTop, STACK_LIMIT = SYM.__StackLimit;
const SRAM = 0x20000000;

// ---- a fake Web MIDI: ports that pipe to the emulated pedal -------------------------
class FakePort {
  constructor(type, n) { this.type = type; this.name = "iCap'n MIDI Controller"; this.id = `${type}-${n}`; this.state = 'connected'; this.onmidimessage = null; }
  send(bytes) { this.to(Array.from(bytes)); }
}
function plugIn(core) {
  const access = { inputs: new Map(), outputs: new Map(), onstatechange: null };
  const inp = new FakePort('input', 0), out = new FakePort('output', 0);
  out.to = (bytes) => {
    for (let i = 0; i < bytes.length;) {
      let j = bytes.indexOf(0xf7, i);
      j = j < 0 ? bytes.length : j + 1;
      core.sendMidi(bytes.slice(i, j));
      i = j;
    }
  };
  core._reply = (m) => inp.onmidimessage?.({ data: Uint8Array.from(m) });
  access.inputs.set(inp.id, inp);
  access.outputs.set(out.id, out);
  return { navigator: { requestMIDIAccess: async () => access }, isSecureContext: true };
}

// ---- the pedal's memory -------------------------------------------------------------
let core;
const word = (a) => { const s = core._sram(), o = a - SRAM; return (s[o] | s[o + 1] << 8 | s[o + 2] << 16 | s[o + 3] << 24) >>> 0; };
function heap() {
  // newlib's chunks, from the start of the heap to its break: size in the
  // second word, the next chunk's low bit says this one's in use.
  const base = word(SYM.__malloc_sbrk_base), top = word(SYM['heap_end.0']);
  let q = (base + 7) & ~7, used = 0, n = 0;
  while (q + 8 <= top && n < 100000) {
    const size = word(q + 4) & ~3;
    if (size < 16 || q + size > top) return { used: -1, top };   // (mid-malloc: not readable now)
    if (q + size + 8 <= top && (word(q + size + 4) & 1)) used += size;
    q += size; n++;
  }
  return { used, top, peak: word(SYM.__malloc_max_sbrked_mem) };
}
const PAINT = 0xdeadbeef;
let paintLo = 0;
function paintStack() {
  // Below core0's stack pointer, down past its 8 KB into the top of the heap
  // (where an overflow would land), as far as the heap's break.
  const sp = core.coreRegisters()[0][13] >>> 0, s = core._sram();
  paintLo = Math.max(word(SYM['heap_end.0']) + 64, STACK_LIMIT - 0x4000);
  for (let a = paintLo; a < sp - 64; a += 4) { const o = a - SRAM; s[o] = 0xef; s[o + 1] = 0xbe; s[o + 2] = 0xad; s[o + 3] = 0xde; }
}
function stackDepth() {
  // The lowest word written below the scratch banks (a run of paint below it), else in them.
  let lo = 0, run = 0;
  for (let a = STACK_LIMIT - 4; a >= paintLo; a -= 4) {
    if (word(a) === PAINT) { if (++run >= 128) break; } else { run = 0; lo = a; }
  }
  if (!lo) for (let a = STACK_LIMIT; a < STACK_TOP; a += 4) if (word(a) !== PAINT) { lo = a; break; }
  return STACK_TOP - lo;
}

// ---- running the pedal between awaits: 10 ms of its time a turn ------------------------
let pumping = true, fine = false, peakUsed = 0;
(function pump() {
  if (!core) return setTimeout(pump, 0);
  const end = core.clock.nanos + 10e6;
  if (fine) {
    while (core.clock.nanos < end) {
      core.runFor({ untilNs: Math.min(end, core.clock.nanos + 0.02e6), maxWallMs: 2000 });
      peakUsed = Math.max(peakUsed, heap().used);
    }
  } else core.runFor({ untilNs: end, maxWallMs: 2000 });
  core._readMidi();
  if (pumping) setTimeout(pump, 0);
})();

// ---- the run ------------------------------------------------------------------------------
core = newCore({ uf2: readFileSync(join(HERE, 'icaptain-sim.uf2')), lcd: { push() {} } }, 'nemu');
core.runFor({ untilNs: 3000e6, maxWallMs: 60_000 });
const pedal = await Pedal.connect({ env: plugIn(core), IcapLink, leaseS: 0, timeoutMs: 20_000, onLeds: () => {} });
pedal.link.subscribe(() => {});               // as the editor: the stream on, as well
check('connected', !!pedal.info);

// The band rig, with gear added until its config is as big as the pedal takes.
const MAX = pedal.info.configMax ?? 16 * 1024 - 12;
const base = JSON.parse(readFileSync(join(ROOT, 'dsl/examples/band-rig.json'), 'utf8'));
base.editor = { id: 'rig-1' };
const withGear = (k) => {
  const d = structuredClone(base);
  for (let g = 0; g < k; g++) d.gear['spare' + g] = { name: 'Spare unit ' + g, channel: 1 + (g % 16), toggles: [{ id: 'on', name: 'On', cc: 20 + (g % 80) }] };
  return d;
};
let lo = 0, hi = 2000;
while (lo < hi) { const m = (lo + hi + 1) >> 1; const u = upload(withGear(m)); if (!u.error && u.config.length <= MAX) lo = m; else hi = m - 1; }
const doc = withGear(lo);
const size = upload(doc).config.length;
check('a config as big as the pedal takes', size > MAX - 512 && size <= MAX, `(${size} of ${MAX} bytes, ${lo} gear added)`);

const N = +(process.env.N || 8);
const kb = (n) => (n / 1024).toFixed(1) + ' KB';
let deepest = 0, ok = true;
const used = [];
for (let i = 0; i < N; i++) {
  doc.display = Object.assign({}, doc.display, { switches: i % 2 === 0 });   // a change: a new rig each time
  const up = upload(doc);
  paintStack();
  fine = !!process.env.PEAK;
  const r = await pedal.upload({ program: Uint8Array.from(up.program), config: up.config });
  fine = false;
  deepest = Math.max(deepest, stackDepth());
  const went = r.ok && pedal.info?.rig?.fingerprint === up.fingerprint;
  if (!went) { ok = false; console.log('  upload', i, r.error ?? '', JSON.stringify(pedal.info?.rig)); break; }
  used.push(heap().used);
}
// A firmware's DATA, as an update sends it: 1 KB frames, INFO's window of them in flight.
{
  const L = IcapLink, l = pedal._raw;
  const img = readFirmware(readFileSync(join(HERE, 'icaptain-sim.uf2'))).image(1).subarray(0, 128 * 1024);
  paintStack();
  fine = !!process.env.PEAK;
  const begin = await l.request(L.CMD.BEGIN, [L.TARGET_FIRMWARE, ...L.num(img.length, 5), ...L.num(L.crc32(img), 5)]);
  let sent = null;
  try { sent = await l.sendData(img, { chunk: pedal.info.chunk, window: pedal.info.window }); } catch (e) { console.log('  ', e.message); }
  await l.request(L.CMD.ABORT);
  fine = false;
  deepest = Math.max(deepest, stackDepth());
  check(`a firmware's DATA, ${pedal.info.chunk} B frames, ${pedal.info.window} in flight: taken`,
        begin.cmd === L.CMD.ACK && sent && sent.resent === 0, `(${sent?.frames} frames)`);
  used.push(heap().used);
}
const h = heap();
check(`${N} uploads, each taken`, ok);
check('the heap keeps its room', h.peak <= LIMIT - HEAP0 - 16 * 1024,
      `(break at most ${kb(h.peak)} of ${kb(LIMIT - HEAP0)}; in use after each: ${used.map(kb).join(', ')}` +
      (process.env.PEAK ? `; most at once ${kb(peakUsed)}` : '') + ')');
check("core0's stack stays in its 8 KB", deepest > 0 && deepest <= STACK_TOP - STACK_LIMIT, `(${deepest} bytes at most)`);
pumping = false;
console.log(failed ? `${failed} failed` : 'all passed');
exitWhenIdle(failed ? 1 : 0);
