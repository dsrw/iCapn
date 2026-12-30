// Rigs as big as the pedal takes (the most gear, the most program, the most
// pages, the most working memory, the most standard switches), each uploaded
// again and again by the editor's Pedal
// (web/editor/app/pedal.js) to the emulated pedal, as an editor session does on
// every change, and each then booted from flash: each upload must go through,
// and the pedal's heap and core0's stack must keep their room (the pedal's heap
// is the hardware's). The editor's host engine has no such limits, so this is
// what says a rig the editor takes (check.nim: within the flash regions) runs.
// The emulator writes its flash (`flashWrites`), as the pedal does: a config's
// advanced source is read there once it's saved, not held in RAM.
// The heap is read from the firmware's own malloc state (its symbols from
// csource/build/icaptain_a.elf), core0's stack by painting it. Then a
// firmware's DATA (the first 128 KB of one, then ABORT), in 1 KB frames as
// many in flight as INFO says, the same.
// Then each kept as a saved rig on a fresh pedal: saved in its menus, sent from
// the editor, loaded in its menus (deflate and inflate), the same.
//   node upload_heap_selftest.mjs            (N=4 uploads each; PEAK=1 also finds
//                                             the most in use at once: slow)
//   SHAPE=std_pages STD_MSGS=1 node ...      (some shapes, a,b; std_pages' extra messages)
// Needs nim, the firmware build (build_pico.sh), ../build/nemu.wasm (web/build.sh).
import { readFileSync, mkdirSync } from 'node:fs';
import { execFileSync } from 'node:child_process';
import { createRequire } from 'node:module';
import { join, dirname } from 'node:path';
import { fileURLToPath } from 'node:url';
import * as IcapLink from './pedal-link.mjs';
import { newCore } from './engine.mjs';
import { carriedFirmware } from './carried.mjs';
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
// ICAP_ELF: a build elsewhere's (ICAP_BUILD_DIR), with its uf2 copied to sim/icaptain-sim.uf2.
const SYM = symbols(process.env.ICAP_ELF ?? join(ROOT, 'csource/build/icaptain_a.elf'));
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
let wordOf = null;    // (another pedal's, for a moment: `heapOf`)
const word = (a) => { const s = (wordOf ?? core)._sram(), o = a - SRAM; return (s[o] | s[o + 1] << 8 | s[o + 2] << 16 | s[o + 3] << 24) >>> 0; };
const heapOf = (c) => { wordOf = c; try { return heap(); } finally { wordOf = null; } };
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
const UF2 = readFileSync(join(HERE, 'icaptain-sim.uf2'));
core = newCore({ uf2: UF2, lcd: { push() {} }, flashWrites: true }, 'nemu');
core.runFor({ untilNs: 3000e6, maxWallMs: 60_000 });
const pedal = await Pedal.connect({ env: plugIn(core), IcapLink, leaseS: 0, timeoutMs: 20_000, onLeds: () => {} });
pedal.link.subscribe(() => {});               // as the editor: the stream on, as well
check('connected', !!pedal.info);

// Rigs as big as the pedal takes (the editor refuses bigger: web/editor/app/check.nim),
// the band rig four ways: with gear added (the config's settings), with switch 1's
// press made of more and more steps (the program as big as a rig can make it:
// the config holds their source too, deflated: the program fills first), with pages of
// switches doing several things (both), and with the most working memory a
// program can need; and the biggest standard config.
const MAX = pedal.info.configMax, RULES_MAX = pedal.info.rulesMax;   // (the firmware's: dfu/layout's CONFIG_MAX, PROGRAM_MAX)
const base = JSON.parse(readFileSync(join(ROOT, 'dsl/examples/band-rig.json'), 'utf8'));
base.editor = { id: 'rig-1' };
const SHAPES = {
  gear: (k) => {
    const d = structuredClone(base);
    for (let g = 0; g < k; g++) d.gear['spare' + g] = { name: 'Spare unit ' + g, channel: 1 + (g % 16), toggles: [{ id: 'on', name: 'On', cc: 20 + (g % 80) }] };
    return d;
  },
  steps: (k) => {
    const d = structuredClone(base);
    const c = d.controls.find((c) => c.kind === 'switch' && c.index === 1 && c.page === 'main');
    c.on.press = Array.from({ length: k }, (_, i) => ({ op: 'knob', gear: 'delay', part: 'mix', value: i % 128 }));
    return d;
  },
  pages: (k) => {     // (k switches, 9 a page)
    const d = structuredClone(base);
    for (let n = 0; n < k; n++) {
      const p = Math.floor(n / 9), i = 1 + n % 9;
      if (i === 1) d.pages.push({ id: 'x' + p, name: 'More ' + p });
      d.controls.push({ kind: 'switch', index: i, page: 'x' + p, label: 'S' + i,
        on: { press: [{ op: 'toggle', gear: 'drive', part: 'on' }, { op: 'toggle', gear: 'boost', part: 'on' }],
              hold: [{ op: 'knob', gear: 'delay', part: 'mix', value: i }] },
        light: { when: { on: 'drive', part: 'on' }, color: 1 + (i - 1) % 8 } });
    }
    return d;
  },
  // The most memories a program can have (WORKING_MEMORY_MAX, rules/program.nim,
  // is more than any rig the editor takes can need, now that there are no
  // snapshots: about 1 KB here; timers can need the most, about 2.3 KB): the
  // Pedal's own memories, all in a group a Store in group step keeps values in
  // (a memory more for each), switch 1 holding to store it, switch 2 to apply it. (Not on std_pages' records: a rig with
  // a program stores its source, which names their gear, and 80 of them with
  // that are more than the config holds.)
  memory: (k) => {
    const d = structuredClone(base);
    d.gear.pedal = { toggles: Array.from({ length: k }, (_, i) => ({ id: 'm' + i })) };
    d.groups = Object.assign({}, d.groups, { big: { name: 'Big', sets: { pedal: Object.fromEntries(
      Array.from({ length: k }, (_, i) => ['m' + i, true])) } } });
    for (const [i, op] of [[1, 'store'], [2, 'apply']]) {
      const c = d.controls.find((c) => c.kind === 'switch' && c.index === i && c.page === 'main');
      c.on.hold = [{ op, group: 'big' }];
    }
    return d;
  },
  // The pedal's own pages: its most pages (8), every switch its own on each, a
  // standard toggle sending k program changes on and off besides its CC: all the
  // config's records, the gear named as the pedal's records name it (so no
  // source, no program). The biggest standard rig: a standard switch has one
  // extra message each way at most (what the pedal's menus edit), so k is 1
  // (STD_MSGS=). More makes every switch advanced (the program's: a source and
  // a program, and records of only a label), which is the other shapes' size.
  std_pages: (k) => {
    const d = { icapn: 1, name: 'Standard pages', editor: { id: 'rig-2' }, gear: {}, pages: [],
                controls: [{ kind: 'encoder', turn: 'page' }] };
    for (let p = 0; p < 8; p++) d.pages.push({ id: 'p' + p, name: 'Page ' + (p + 1) });
    for (let i = 1; i <= 10; i++) {
      for (let p = 0; p < 8; p++) {
        const label = `P${p + 1}S${i}`, g = label.toLowerCase();
        const msgs = Array.from({ length: k }, (_, j) => ({ pc: (p * 10 + i + j) % 128 }));
        const t = { id: 'on', cc: (p * 10 + i) % 120 };
        if (k) Object.assign(t, { do_on: [{ op: 'send', midi: msgs }], do_off: [{ op: 'send', midi: msgs }] });
        d.gear[g] = { name: label, channel: 1 + p, toggles: [t] };
        d.controls.push({ kind: 'switch', index: i, page: 'p' + p, label,
          on: { press: [{ op: 'toggle', gear: g, part: 'on' }] }, light: { when: { on: g, part: 'on' }, color: 1 + (i - 1) % 8 } });
      }
    }
    return d;
  },
};
const takes = (u) => !u.error && u.config.length <= MAX && u.program.length <= RULES_MAX;
const workingMemory = (prog) => {     // (rules/program.nim's `working_memory`, from the header)
  const h = (k) => (prog[2 * k] | prog[2 * k + 1] << 8) << 16 >> 16;
  return 4 * h(4) + 2 * h(17) + 16 * h(12) + 3 * 8;     // (memories, knobs, timers, the lists' own)
};
const WORKING_MEMORY_MAX = 8 * 1024;
const MAX_PAGES = 8;             // (models/config.nim's: the pages shape reaches it before either region fills)
const changed = (d, i) => Object.assign(d, { display: Object.assign({}, d.display, { switches: i % 2 === 0 }) });
const biggest = (make) => {      // (as big as the pedal takes, with the change each upload makes)
  let lo = 0, hi = 16000;          // (gear, deflated in the source: thousands of them)
  while (lo < hi) {
    const m = (lo + hi + 1) >> 1;
    if (takes(upload(changed(make(m), 0))) && takes(upload(changed(make(m), 1)))) lo = m; else hi = m - 1;
  }
  return { k: lo, doc: make(lo) };
};

const N = +(process.env.N || 4);
const kb = (n) => (n / 1024).toFixed(1) + ' KB';
let deepest = 0;
const used = [], rigs = {};
for (const [shape, make] of Object.entries(SHAPES)) {
  if (process.env.SHAPE && !process.env.SHAPE.split(',').includes(shape)) continue;   // (some of them)
  const std = shape === 'std_pages';
  const { k, doc } = std ? { k: +(process.env.STD_MSGS ?? 1), doc: make(+(process.env.STD_MSGS ?? 1)) } : biggest(make);
  const u0 = upload(doc);
  rigs[shape] = u0;
  if (std && k <= 1)
    check('std_pages: 80 records, the pedal\'s own switches, every one: no program', !u0.error && takes(u0) &&
          (u0.advanced ?? []).length === 0 && u0.program.length === 0,
          `(${k} messages each way: ${u0.config.length} bytes of config; ${(u0.advanced ?? []).join(', ')} ${u0.error ?? ''})`);
  else if (std) {
    // Every switch the program's: as big as the advanced shapes, or (k 3 and
    // more, with its 80 switches) too big for the pedal: the editor refuses it.
    check('std_pages: more than one extra message each way: every switch the program\'s',
          (u0.advanced ?? []).length === 10 && u0.program.length > 0 && (takes(u0) || /too big/.test(u0.error ?? '')),
          `(${k} messages each way: ${u0.config.length} bytes of config, ${u0.program.length} of program; ${u0.error ?? ''})`);
    if (!takes(u0)) { delete rigs[shape]; continue; }
  }
  else if (shape === 'memory') {
    const wm = workingMemory(u0.program);
    check('memory: the most memories a program the pedal takes can have', takes(u0) &&
          wm <= WORKING_MEMORY_MAX && !takes(upload(make(k + 1))),
          `(${k} memories: ${wm} of ${WORKING_MEMORY_MAX} bytes; ${u0.config.length} of config, ${u0.program.length} of program)`);
  } else
    // (the config or the program full, whichever fills first: the config keeps the source deflated)
    check(`${shape}: a rig as big as the pedal takes`, (u0.config.length > MAX - 1024 || u0.program.length > RULES_MAX - 1024 ||
          (doc.pages ?? []).length >= MAX_PAGES) && u0.config.length <= MAX && u0.program.length <= RULES_MAX,
          `(${k}: ${u0.config.length} of ${MAX} bytes of config, ${u0.program.length} of program, ${(doc.pages ?? []).length} pages; ` +
          `one more: ${upload(make(k + 1)).error ?? 'taken'})`);
  let ok = true;
  for (let i = 0; i < N; i++) {
    const up = upload(changed(doc, i));          // a change: a new rig each time
    paintStack();
    fine = !!process.env.PEAK;
    const r = await pedal.upload({ program: Uint8Array.from(up.program), config: up.config });
    fine = false;
    deepest = Math.max(deepest, stackDepth());
    const went = r.ok && pedal.info?.rig?.fingerprint === up.fingerprint;
    if (!went) { ok = false; console.log('  upload', i, r.error ?? '', JSON.stringify(pedal.info?.rig), core.faulted ?? '', JSON.stringify(heap())); break; }
    used.push(heap().used);
  }
  check(`${shape}: ${N} uploads, each taken`, ok);
}
// A firmware's DATA, as an update sends it: 1 KB frames, INFO's window of them in flight.
{
  const L = IcapLink, l = pedal._raw;
  const img = carriedFirmware().firmware.image(1).subarray(0, 128 * 1024);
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
check('the heap keeps its room', h.peak <= LIMIT - HEAP0 - 16 * 1024,
      `(break at most ${kb(h.peak)} of ${kb(LIMIT - HEAP0)}; in use after each: ${used.map(kb).join(', ')}` +
      (process.env.PEAK ? `; most at once ${kb(peakUsed)}` : '') + ')');
check("core0's stack stays in its 8 KB", deepest > 0 && deepest <= STACK_TOP - STACK_LIMIT, `(${deepest} bytes at most)`);
// Each of them kept as a saved rig, on a pedal whose flash is written
// (`flashWrites`): Save rig in its menus (deflated on the pedal: its tables on
// the heap), sent again from the editor (target 5: inflated to check it), then
// Load rig in its menus after another rig (inflated: its program straight into
// the rules region's staging buffer), the heap and core0's stack keeping their room.
{
  const quiet = core;
  core = newCore({ uf2: UF2, lcd: { push() {} }, flashWrites: true }, 'nemu');
  core.runFor({ untilNs: 3000e6, maxWallMs: 60_000 });
  const p2 = await Pedal.connect({ env: plugIn(core), IcapLink, leaseS: 0, timeoutMs: 20_000, onLeds: () => {} });
  const tick = () => new Promise((r) => setImmediate(r));
  const wait = async (ms) => { const end = core.clock.nanos + ms * 1e6; while (core.clock.nanos < end) await tick(); };
  const click = async () => { await p2.link.push(true); await wait(60); await p2.link.push(false); await wait(200); };
  const turn = async (n) => { if (n) { await p2.link.turn(n); await wait(200); } };
  const toRig = async () => { await p2.link.hold(); await wait(300); await click(); };   // home > Setup > Rig
  const other = upload({ icapn: 1, name: 'Other', editor: { id: 'rig-other' }, gear: {}, controls: [] });
  let deepest2 = 0;
  const watch = async (f) => { paintStack(); const r = await f(); deepest2 = Math.max(deepest2, stackDepth()); return r; };
  for (const [shape, u] of Object.entries(rigs)) {
    for (const r of (await p2.link.savedRigs()).rigs) await p2.link.deleteSavedRig(r.serial);
    const up = await p2.upload({ program: Uint8Array.from(u.program), config: u.config });
    await wait(3000);
    await watch(async () => { await toRig(); await turn(-2); await click(); await wait(1500); });   // Save rig
    let list = await p2.link.savedRigs();
    const kept = list.rigs.length === 1 && list.rigs[0].fingerprint === u.fingerprint;
    const serial = await watch(() => p2.link.saveRig({ config: Uint8Array.from(u.config), program: Uint8Array.from(u.program) }));
    list = await p2.link.savedRigs();
    const sent = list.rigs.length === 1 && list.rigs[0].serial === serial;
    await p2.upload({ program: Uint8Array.from(other.program), config: other.config });
    await wait(3000);
    await watch(async () => { await toRig(); await turn(-1); await click(); await click(); await click(); await turn(-1); await click(); await wait(1500); });   // (its confirm starts on No)
    const info = await p2.link.readInfo();
    const hb = heap();
    check(`${shape}: saved on the pedal, sent as a saved rig, loaded: the heap keeps its room`,
          up.ok && kept && sent && info.rig.fingerprint === u.fingerprint && !core.faulted && hb.peak <= LIMIT - HEAP0 - 16 * 1024,
          `(${list.rigs[0]?.length} bytes deflated of ${u.config.length + u.program.length + 4}; break at most ${kb(hb.peak)}; in use ${kb(hb.used)})` +
          (kept && sent ? '' : JSON.stringify(list)));
  }
  check("...core0's stack stays in its 8 KB", deepest2 > 0 && deepest2 <= STACK_TOP - STACK_LIMIT, `(${deepest2} bytes at most)`);
  await p2.close();
  core = quiet;
}
// Each of them stored, as a pedal powered on with it (and as the editor boots its
// simulator): loaded from flash, the same room.
for (const [shape, u] of Object.entries(rigs)) {
  const c = newCore({ uf2: UF2, lcd: { push() {} }, flashWrites: true,
                      store: { program: Uint8Array.from(u.program), config: Uint8Array.from(u.config) } }, 'nemu');
  c.runFor({ untilNs: 3000e6, maxWallMs: 60_000 });
  const hb = heapOf(c);
  check(`${shape}: powered on with it, the heap keeps its room`, !c.faulted && hb.peak <= LIMIT - HEAP0 - 16 * 1024,
        `(break at most ${kb(hb.peak)}; in use ${kb(hb.used)})`);
}
pumping = false;
console.log(failed ? `${failed} failed` : 'all passed');
exitWhenIdle(failed ? 1 : 0);
