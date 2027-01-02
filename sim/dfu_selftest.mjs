// Updating a pedal's firmware from the editor, end to end with no hardware
// (SYSEX-DFU.md): the editor's Pedal (web/editor/app/pedal.js) over a fake Web
// MIDI cable to a simulated pedal on the Nim emulator with `flashWrites` on,
// so its flash erase/program land and the watchdog restarts it, as silicon.
// The image is the real one build_pico.sh makes (tools/mkimage.py): the
// bootloader, slot A and the slot record, with slot B's image and the
// updater's besides. The pedal starts on an "older" build (the same image, its
// build id changed in slot A), and the editor carries the real one:
//   - update: the slot not running written over SysEx (deflated), the restart
//     into it on trial, found again on the new build, confirmed by the editor's HELLO;
//   - a firmware that isn't what BEGIN said (and one for the wrong slot):
//     refused, the pedal keeps running the one it had;
//   - the cable pulled part way: a clear error, the old firmware still runs,
//     plugged back in it's found and the update goes through;
//   - a new firmware that hangs at start: the watchdog restarts it, and after
//     its three trial boots the bootloader goes back to the one before.
//   - an update that stops (let go part way, the cable pulled and put straight
//     back, a refused BEGIN, a pedal gone quiet, let go while it restarts):
//     nothing of it left running (no timer: sim/timer-watch.mjs), nothing more
//     sent, and a pedal that was connected keeps its keep-alive.
//   - the previous protocol's firmware (`../build/old-firmware.uf2`, made by
//     sim/old_firmware.sh: protocol 14, its bootloader from before the slots
//     could move, 640 KB each): this build's slots aren't its (by hand, once:
//     nothing sent); by hand it gets the new bootloader, its rigs and settings kept;
//   - bigger slots (the 704 KB build, `../csource/build-704`: ICAP_SLOT_KB=704
//     ICAP_BUILD_DIR=csource/build-704 ./build_pico.sh): from slot A, saved rigs
//     in the way moved up first (each still there, read back as it was), the
//     firmware into B at its new place; from slot B, the updater into A, then
//     the firmware into B from it; refused with nothing changed when the rigs
//     have no room; a power cut at each step of it leaves a pedal that starts,
//     and the update finishes from there;
//   - smaller slots (SYSEX-DFU.md, "Shrinking the slots"): the last firmware
//     with 640 KB slots (`../build/slots-640.uf2`, its B image and updater:
//     sim/old_firmware.sh 7bd4f49 slots-640), B placed as an update leaves it,
//     its saved rigs right above its slots, updated to this build from A and
//     from B (the updater first) through the editor's update: nothing moved,
//     every rig kept, and once it's confirmed the floor lowered to just above
//     the new B, the store that much bigger; a power cut at each step of both
//     leaves a pedal that starts, the update finishing from there;
//   - a power cut while a 64 KB block's being erased (ahead of its data): the
//     old firmware starts, and the update goes through from there; each update
//     erases its slot in 64 KB blocks where they start and the image covers
//     them, 4 KB sectors at the edges, nothing outside it (the emulator's erase log);
//   - a pedal on the first flash layout (`../build/first-layout.uf2`,
//     `sim/old_firmware.sh d64af7e first-layout`: before saved rigs): its slots
//     aren't where this firmware's are, so the editor never updates it over
//     SysEx (it says to, by hand, once), and neither firmware's target is the
//     other's (4 there, 6 here: NAK 8). Flashed by hand with this uf2 it runs
//     this build, its rig and settings kept, and then updates as usual.
// Each update says how many DATA frames it took and how long, emulated (the
// emulator's MIDI is a ring in RAM read once a pass, not USB: its times are
// the mechanism's, not a real pedal's).
// The host engine can't do any of this: it isn't a firmware image (no flash,
// no bootloader); stock rp2040js doesn't write flash or restart either.
//   node sim/dfu_selftest.mjs       (needs icaptain-sim.uf2, its -b.bin and the updater, ../build/nemu.wasm)
//   node sim/dfu_selftest.mjs --bench    this build updated at each pace (chunk, window), raw and deflated
import { readFileSync, existsSync, mkdirSync } from 'node:fs';
import { execFileSync } from 'node:child_process';
import { createRequire } from 'node:module';
import { join, dirname } from 'node:path';
import { fileURLToPath } from 'node:url';
import * as IcapLink from './pedal-link.mjs';
import { newCore } from './engine.mjs';
import { readFirmware, metaRecord, META_OFFSET, crc32, packFirmware, remoteFirmware } from './firmware.mjs';
import { carriedFirmware } from './carried.mjs';
import { gzipSync } from 'node:zlib';
import { exitWhenIdle } from './exit-when-idle.mjs';
import { watchTimers } from './timer-watch.mjs';

const HERE = dirname(fileURLToPath(import.meta.url));
const require = createRequire(import.meta.url);
const Pedal = require('../web/editor/app/pedal.js');
const ROOT = join(HERE, '..');
const { uf2: UF2, extra: EXTRA, firmware: carried } = carriedFirmware();
// What the editor carries is the uf2's parts and the images besides, gzipped,
// fetched as needed (sim/web/pack.mjs): the editor's Pedal gets that, and
// fetches what it sends.
const ship = (uf2, extra) => {
  const packed = packFirmware(new Uint8Array(uf2), extra);
  packed.meta.parts.forEach((p, k) => { p.file = k; });
  for (const k of Object.keys(packed.meta.images)) packed.meta.images[k].file = k;
  return { packed, fw: remoteFirmware(packed.meta, async (k) => gzipSync(typeof k === 'number' ? packed.parts[k] : packed.images[k])) };
};
const { packed, fw: shipped } = ship(UF2, EXTRA);
// The 704 KB build (bigger slots), carried the same way.
const BIG_DIR = process.env.ICAP_BIG_BUILD ?? join(ROOT, 'csource/build-704');
const bigFiles = existsSync(join(BIG_DIR, 'icaptain.uf2')) ? {
  uf2: readFileSync(join(BIG_DIR, 'icaptain.uf2')),
  extra: { b: readFileSync(join(BIG_DIR, 'icaptain_b.bin')), updater: readFileSync(join(BIG_DIR, 'icap_updater.bin')) },
} : null;
const big = bigFiles && ship(bigFiles.uf2, bigFiles.extra).fw;
const bigImage = bigFiles && readFirmware(bigFiles.uf2, bigFiles.extra);
const SLOT_A = 0x10000;
// Rigs to save (sim/connect_bridge.nim: a document as the editor uploads it):
// this checkout's, or an earlier firmware's own (`bridge(name)`: its upload and
// its example rigs, built beside its uf2 by sim/old_firmware.sh), so a rig saved
// on that firmware is in its config's layout, as its editor would have sent it.
const bridges = new Map();
function bridge(name = null) {
  if (bridges.has(name)) return bridges.get(name);
  let out = join(ROOT, 'build/connect_bridge.js'), examples = join(ROOT, 'dsl/examples');
  if (name) {
    out = join(ROOT, `build/${name}-bridge.js`);
    examples = join(ROOT, `build/${name}-examples`);
    if (!existsSync(out) || !existsSync(examples)) return null;
  } else {
    mkdirSync(join(ROOT, 'build'), { recursive: true });
    execFileSync('nim', ['js', '-d:nodejs', '-d:release', '--hints:off', '--warnings:off', `-o:${out}`,
                         join(HERE, 'connect_bridge.nim')], { stdio: ['ignore', 'ignore', 'inherit'] });
  }
  require(out);
  const upload = globalThis.icapConnect.upload;     // (each bridge sets the global: its own kept)
  const b = {
    upload: (doc) => JSON.parse(upload(JSON.stringify(doc))),
    doc: (rigName, id, example) => {
      const d = JSON.parse(readFileSync(join(examples, `${example}.json`), 'utf8'));
      d.name = rigName;
      d.editor = { id };
      return d;
    },
  };
  bridges.set(name, b);
  return b;
}

const timers = watchTimers();
let failed = 0;
const check = (name, ok, extra = '') => { if (!ok) { failed++; console.log('FAIL', name, extra); } else console.log('ok  ', name); };

// ---- a fake cable (as connect_selftest.mjs's) ------------------------------------------
const PORT = "iCap'n";
class FakePort {
  constructor(type, name, n) { this.type = type; this.name = name; this.id = `${type}-${n}`; this.state = 'connected'; this.onmidimessage = null; }
  send(bytes) { if (this.state === 'connected') this.to(Array.from(bytes)); }
}
let portCount = 0;
const fakeAccess = () => ({ inputs: new Map(), outputs: new Map(), onstatechange: null });
// `data`: the DATA frames the editor sent down it (while plugged in);
// `mute(true)`: the bytes lost both ways, the ports still there (gone quiet).
function plugIn(access, core) {
  const n = portCount++;
  const inp = new FakePort('input', PORT, n), out = new FakePort('output', PORT, n);
  let muted = false;
  const usb = { data: 0 };
  out.to = (bytes) => {
    for (let i = 0; i < bytes.length;) {
      let j = bytes.indexOf(0xf7, i);
      j = j < 0 ? bytes.length : j + 1;
      if (bytes[i + 4] === IcapLink.CMD.DATA) usb.data++;
      if (!muted) core.sendMidi(bytes.slice(i, j));
      i = j;
    }
  };
  core._reply = (m) => { if (inp.state === 'connected' && !muted) inp.onmidimessage?.({ data: Uint8Array.from(m) }); };
  const set = (state) => { for (const p of [inp, out]) { p.state = state; access.onstatechange?.({ port: p }); } };
  access.inputs.set(inp.id, inp);
  access.outputs.set(out.id, out);
  return Object.assign(usb, { unplug: () => set('disconnected'), replug: () => set('connected'), mute: (m) => { muted = m; } });
}
const envFor = (access) => ({ navigator: { requestMIDIAccess: async () => access }, isSecureContext: true });

// ---- the pedal, run between awaits ------------------------------------------------------
let core = null, pumping = true, pumpHook = null;
(function pump() {
  if (core) { core.runFor({ untilNs: core.clock.nanos + 20e6, maxWallMs: 2000 }); core._readMidi(); pumpHook?.(); }
  if (pumping) setTimeout(pump, 0);
})();
const tick = () => new Promise((r) => setImmediate(r));
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));
async function waitNs(ms) { const end = core.clock.nanos + ms * 1e6; while (core.clock.nanos < end) await tick(); }

// A pedal flashed with the image, on an older build: slot A's build id changed.
function oldPedal() {
  const c = newCore({ uf2: UF2, lcd: { push() {} }, flashWrites: true }, 'nemu');
  const f = c._flash();
  const at = findTag(f, SLOT_A, SLOT_A + carried.slotSize);
  f[at + 8] ^= 0x5a;
  // ...and the slot record says so (A's CRC), as one flashed with that build would.
  const rec = META_OFFSET, len = new DataView(f.buffer, f.byteOffset).getUint32(rec + 12, true);
  const dv = new DataView(f.buffer, f.byteOffset);
  dv.setUint32(rec + 16, crc32(f.subarray(SLOT_A, SLOT_A + len)), true);
  dv.setUint32(rec + 36, crc32(f.subarray(rec, rec + 36)), true);
  c.runFor({ untilNs: 3000e6, maxWallMs: 60_000 });
  return c;
}
function findTag(f, from, to) {
  const tag = [73, 67, 65, 80, 66, 76, 68, 49];
  outer: for (let i = from; i < to; i += 4) { for (let k = 0; k < 8; k++) if (f[i + k] !== tag[k]) continue outer; return i; }
  throw new Error('no build tag');
}
const flashRecord = () => metaRecord(core._flash());
const quiet = () => {};

async function connect(access, opts = {}) {
  return Pedal.connect({ env: envFor(access), IcapLink, leaseS: 0, timeoutMs: 3000, firmware: shipped, ...opts });
}

// Nothing of the editor's pedal code left running (sim/timer-watch.mjs).
const leftOver = (name) => { const t = timers.pending(); check(name, t.length === 0, JSON.stringify(t)); };

// An update, timed: emulated from its first progress to its last (sending), and
// to it found again (all); the editor's own log line kept.
async function timedUpdate(p, opts = {}) {
  let first = 0, last = 0;
  const lines = [];
  const n0 = core.clock.nanos, t0 = Date.now();
  core.takeErases();
  const r = await p.update({ ...opts, log: (m) => { lines.push(m); opts.log?.(m); },
    onProgress: (a, b) => { const t = core.clock.nanos; if (!first) first = t; last = t; opts.onProgress?.(a, b); } });
  const s = r.stats ?? {};
  console.log(`  ${s.frames} DATA frames of ${s.chunk} B, ${s.window} in flight (${s.resent} sent again); ` +
              `sending ${((last - first) / 1e9).toFixed(1)} s emulated (${(s.bytes / 1024 / ((last - first) / 1e9)).toFixed(1)} KB/s), ` +
              `all ${((core.clock.nanos - n0) / 1e9).toFixed(1)} s; ${((Date.now() - t0) / 1000).toFixed(1)} s here`);
  for (const m of lines) if (!/%/.test(m)) console.log(`  [editor] ${m}`);
  r.erases = core.takeErases();
  console.log(`  ${eraseSummary(r.erases)}`);
  return r;
}

// The erases an update did (the emulator's log: nemu doesn't time them), and
// what they'd take on a pedal's flash (a W25Q16JV's typical: 45 ms a 4 KB
// sector, 150 ms a 64 KB block; its most: 400 ms and 2 s).
const SECTOR_MS = 45, BLOCK_MS = 150;
function eraseSummary(es) {
  const blocks = es.filter((x) => x.len === 0x10000).length, sectors = es.filter((x) => x.len === 0x1000).length;
  return `erases: ${blocks} blocks of 64 KB, ${sectors} sectors of 4 KB (${(blocks * 64 + sectors * 4)} KB): ` +
         `~${((blocks * BLOCK_MS + sectors * SECTOR_MS) / 1000).toFixed(1)} s on a pedal`;
}

// The erases a firmware of `len` bytes at `at` should take: a 64 KB block
// where one starts and the image's sectors cover it, else a 4 KB sector,
// nothing past the sector it ends in.
const BLOCK = 0x10000;
function expectedErases(at, len) {
  const end = at + Math.ceil(len / 4096) * 4096, out = [];
  for (let a = at; a < end;) { const n = a % BLOCK === 0 && a + BLOCK <= end ? BLOCK : 4096; out.push({ at: a, len: n }); a += n; }
  return out;
}
const sameErases = (a, b) => a.length === b.length && a.every((x, i) => x.at === b[i].at && x.len === b[i].len);
const within = (es, from, to) => es.filter((x) => x.at >= from && x.at < to);
const showErases = (es) => es.map((x) => `${x.at.toString(16)}+${x.len / 1024}K`).join(' ');

async function update() {
  console.log('-- update');
  core = oldPedal();
  const access = fakeAccess();
  plugIn(access, core);
  const p = await connect(access);
  const old = p.info.firmware.build;
  check('an older build: held, and it can be updated', p.state === 'firmware' && p.firmware.pedal.canUpdate &&
        old !== carried.build && p.info.firmware.slot === 0, JSON.stringify(p.firmware));
  check('...on protocol 11 or later: 1 KB chunks, several in flight', p.info.protocol >= 11 && p.info.chunk === 1024 && p.info.window > 1,
        JSON.stringify({ protocol: p.info.protocol, chunk: p.info.chunk, window: p.info.window }));
  const seen = [];
  const r = await timedUpdate(p, { onProgress: (a, b) => seen.push([a, b]) });
  check('updated: connected, on the new build', r.ok && p.state === 'connected' && p.info.firmware.build === carried.build,
        JSON.stringify({ r, state: p.state, fw: p.info.firmware }));
  check('...from slot B, after one restart', p.info.firmware.slot === 1 && core.resets === 1, `resets ${core.resets}`);
  check('...with progress all the way', seen.length > 50 && seen.at(-1)[0] === seen.at(-1)[1] &&
        seen.at(-1)[1] === r.stats.sent, JSON.stringify(seen.at(-1)));
  {
    const b = carried.slots[1], es = r.erases, mine = within(es, b.offset, b.offset + carried.slotSize);
    check('...B erased in 64 KB blocks, 4 KB sectors only for its last part, nothing past its image\'s sectors',
          !es.lost && sameErases(mine, expectedErases(b.offset, b.length)) && mine.filter((x) => x.len === BLOCK).length ===
          Math.floor(Math.ceil(b.length / 4096) * 4096 / BLOCK) && es.every((x) => mine.includes(x) || (x.at === META_OFFSET && x.len === 4096)),
          showErases(es));
  }
  check('...deflated, in 1 KB frames, none sent twice', r.stats.deflated && r.stats.sent < carried.slots[1].length * 0.8 &&
        r.stats.bytes === carried.slots[1].length && r.stats.chunk === 1024 && r.stats.resent === 0 &&
        r.stats.frames === Math.ceil(r.stats.sent / 1024), JSON.stringify(r.stats));
  const info = await p.link.readInfo();
  const rec = flashRecord();
  check('...confirmed by the editor\'s HELLO: not on trial', !info.firmware.trial && !rec.trial && rec.active === 1 &&
        rec.slots[1].valid && rec.slots[1].crc === carried.slots[1].crc, JSON.stringify({ fw: info.firmware, rec }));
  check('...B placed where this build has it (the record\'s second format), the bootloader version 2',
        rec.format === 2 && rec.places[1].at === carried.slots[1].offset && rec.places[1].size === carried.slotSize &&
        info.firmware.bootVersion === 2 && info.firmware.b.at === carried.slots[1].offset, JSON.stringify({ rec, fw: info.firmware }));
  // Again: it runs from B now, so A's image goes to A.
  core.takeErases();
  const again = await p.update({ image: carried.image(0), log: quiet });
  const rec2 = flashRecord();
  const es = core.takeErases(), a = carried.slots[0];
  check('...A erased the same way', sameErases(within(es, a.offset, a.offset + carried.slotSize), expectedErases(a.offset, a.length)) &&
        es.every((x) => (x.at >= a.offset && x.at < a.offset + carried.slotSize) || x.at === META_OFFSET), showErases(es));
  check('...and again, into A (the slot it now isn\'t running)', again.ok && p.info.firmware.slot === 0 && core.resets === 2 &&
        rec2.active === 0 && !rec2.trial && rec2.slots[0].valid && rec2.slots[1].valid, JSON.stringify({ again, rec2 }));
  await p.close();
}

async function refused() {
  console.log('-- refused');
  core = oldPedal();
  const access = fakeAccess();
  plugIn(access, core);
  const p = await connect(access);
  const L = IcapLink, l = p._raw;
  // A firmware whose bytes aren't what BEGIN said (damaged before it was sent).
  const img = carried.image(1), bad = Uint8Array.from(img);
  bad[100_000] ^= 0x01;
  let r = await l.request(L.CMD.BEGIN, [L.TARGET_FIRMWARE, ...L.num(img.length, 5), ...L.num(crc32(img), 5)]);
  for (let off = 0; off < bad.length && r.cmd === L.CMD.ACK; off += 256) {
    r = await l.request(L.CMD.DATA, [...L.num(off, 3), ...L.pack7(bad.subarray(off, off + 256))]);
  }
  r = await l.request(L.CMD.COMMIT);
  check('a firmware that isn\'t what BEGIN said: NAK at COMMIT', r.cmd === L.CMD.NAK && r.body[0] === 2, JSON.stringify(r));
  await waitNs(500);
  const info = await l.readInfo();
  const rec = flashRecord();
  check('...no restart, still the old build from A', core.resets === 0 && info.firmware.slot === 0 &&
        info.firmware.build !== carried.build && rec.active === 0 && !rec.trial && !rec.slots[1].valid, JSON.stringify({ rec }));
  // A's image sent to B (the slot it isn't running): refused at its first DATA.
  const wrong = await p.update({ image: carried.image(0), log: quiet });
  check('an image linked for the other slot: refused', !wrong.ok && /other slot/.test(wrong.error), JSON.stringify(wrong));
  check('...still running the old one', core.resets === 0 && flashRecord().active === 0);
  await p.close();
  leftOver('...and let go: nothing left running');
}

async function pulled() {
  console.log('-- the cable pulled');
  core = oldPedal();
  const access = fakeAccess();
  const usb = plugIn(access, core);
  const p = await connect(access);
  const old = p.info.firmware.build;
  let cut = false;
  const r = await p.update({ log: quiet, onProgress: (a, b) => { if (!cut && a > b * 0.4) { cut = true; usb.unplug(); } } });
  check('pulled part way: a clear error', !r.ok && /stopped answering|disconnected/.test(r.error), JSON.stringify(r));
  await waitNs(12_000);                     // (its session lapses)
  usb.replug();
  const back = await (async () => { for (let i = 0; i < 200 && p.state !== 'firmware'; i++) await waitNs(100); return p.state; })();
  const info = p.info;
  const rec = flashRecord();
  check('...the old firmware still runs, found again when plugged back in', back === 'firmware' && core.resets === 0 &&
        info.firmware.build === old && rec.active === 0 && !rec.trial && !rec.slots[1].valid, JSON.stringify({ back, rec }));
  const again = await p.update({ log: quiet });
  check('...and updated then', again.ok && p.state === 'connected' && p.info.firmware.build === carried.build,
        JSON.stringify(again));
  await p.close();
  leftOver('...and let go: nothing left running');
}

// A pedal on this build (the one the editor carries): connected.
function freshPedal() {
  const c = newCore({ uf2: UF2, lcd: { push() {} }, flashWrites: true }, 'nemu');
  c.runFor({ untilNs: 3000e6, maxWallMs: 60_000 });
  return c;
}

// An update that stops, each way it can: it says so, and nothing of it
// carries on: no timer, no more DATA down the cable (in a browser, a stray
// frame would land on the pedal once it's back, or on the next connection).
async function stops() {
  console.log('-- an update that stops: nothing left behind');
  let access, usb, p, r, at = 0;

  // Let go part way (Disconnect while it updates).
  core = oldPedal();
  access = fakeAccess();
  usb = plugIn(access, core);
  p = await connect(access);
  let closing = null;
  const pending = p.update({ log: quiet, onProgress: (a, b) => {
    if (!closing && a > b * 0.3) { at = usb.data; closing = p.close(); }
  } });
  while (!closing) await tick();
  await closing;
  leftOver('let go part way: nothing of the update left running');
  const t0 = Date.now();
  r = await pending;
  check('...it stops then, and says so', !r.ok && /disconnected/.test(r.error) && p.state === 'closed' && Date.now() - t0 < 1000,
        JSON.stringify({ r, state: p.state, ms: Date.now() - t0 }));
  await sleep(4000);                         // (longer than a frame waits for its answer)
  check('...and nothing more sent', usb.data === at, `${usb.data - at} DATA frames after`);

  // The cable pulled and put straight back: found again, and the update that
  // stopped sends nothing more (its frames would land on the pedal, back).
  core = oldPedal();
  access = fakeAccess();
  usb = plugIn(access, core);
  p = await connect(access);
  let cut = false;
  r = await p.update({ log: quiet, onProgress: (a, b) => {
    if (!cut && a > b * 0.4) { cut = true; usb.unplug(); at = usb.data; setTimeout(() => usb.replug(), 20); }
  } });
  check('pulled and put straight back: the update stops, and says so', !r.ok && /stopped answering|disconnected/.test(r.error), JSON.stringify(r));
  for (let t = Date.now(); p.state !== 'firmware' && Date.now() - t < 10_000;) await sleep(20);
  check('...found again', p.state === 'firmware', p.state);
  leftOver('...nothing left running');
  await sleep(4000);
  check('...and nothing more sent', usb.data === at, `${usb.data - at} DATA frames after`);
  await p.close();
  leftOver('...and let go: nothing left running');

  // Refused at BEGIN (too big for the slot), on a connected pedal: it stays
  // connected, its keep-alive going again.
  core = freshPedal();
  access = fakeAccess();
  usb = plugIn(access, core);
  p = await connect(access, { leaseS: 30 });
  check('a connected pedal', p.state === 'connected' && !!p._keepAlive, p.state);
  r = await p.update({ log: quiet, image: new Uint8Array(8 << 20) });
  check('refused at BEGIN: says so', !r.ok && /too big/.test(r.error) && usb.data === 0, JSON.stringify({ r, data: usb.data }));
  check('...still connected, its keep-alive going again', p.state === 'connected' && !!p._keepAlive);
  await p.close();
  leftOver('...and let go: nothing left running');

  // Gone quiet part way (a radio link out of range: the ports still there).
  core = oldPedal();
  access = fakeAccess();
  usb = plugIn(access, core);
  p = await connect(access, { timeoutMs: 500 });
  let muted = false;
  r = await p.update({ log: quiet, onProgress: (a, b) => { if (!muted && a > b * 0.4) { muted = true; usb.mute(true); } } });
  check('gone quiet part way: the update stops, and says so', !r.ok && /stopped answering/.test(r.error) && p.state === 'firmware',
        JSON.stringify({ r, state: p.state }));
  leftOver('...nothing left running');
  at = usb.data;
  await sleep(1500);
  check('...and nothing more sent', usb.data === at, `${usb.data - at} DATA frames after`);
  usb.mute(false);
  await p.close();
  leftOver('...and let go: nothing left running');

  // Let go while it restarts into the new firmware (after COMMIT).
  core = oldPedal();
  access = fakeAccess();
  usb = plugIn(access, core);
  p = await connect(access);
  const resets = core.resets;
  const restarting = p.update({ log: quiet, timeoutMs: 20_000 });
  while (core.resets === resets) await tick();
  await p.close();
  leftOver('let go while it restarts: nothing of the update left running');
  const t1 = Date.now();
  r = await restarting;
  check('...it stops then, and says so', !r.ok && /disconnected/i.test(r.error) && Date.now() - t1 < 1000,
        JSON.stringify({ r, ms: Date.now() - t1 }));
}

// A pedal on the first flash layout (the firmware before saved rigs): never
// updated over SysEx, by this editor or by an older one's target; by hand,
// once, it keeps its rig and settings, and runs this build.
async function oldLayout() {
  console.log('-- a pedal on the first flash layout');
  const path = process.env.ICAP_FIRST_UF2 ?? join(HERE, '../build/first-layout.uf2');
  if (!existsSync(path)) {
    failed++;
    console.log(`FAIL no ${path}: build it with sim/old_firmware.sh d64af7e first-layout, or set ICAP_FIRST_UF2`);
    return;
  }
  const L = IcapLink;
  core = newCore({ uf2: readFileSync(path), lcd: { push() {} }, flashWrites: true }, 'nemu');
  core.runFor({ untilNs: 3000e6, maxWallMs: 60_000 });
  let access = fakeAccess();
  let usb = plugIn(access, core);
  let p = await connect(access);
  check('a pedal on the first layout: held, never updated over USB', p.state === 'firmware' && p.info.firmware.canUpdate &&
        p.info.firmware.layout === 1 && !p.info.savedRigs && p.firmware.pedal.layoutChanged && !p.firmware.pedal.canUpdate,
        JSON.stringify({ state: p.state, fw: p.info.firmware, firmware: p.firmware }));
  let r = await p.update({ log: quiet });
  check('...an update says: by hand, once; nothing sent', !r.ok && /by hand/.test(r.error) && usb.data === 0, JSON.stringify(r));
  r = await p.update({ log: quiet, image: carried.image(1 - p.info.firmware.slot) });
  check('...not even an image given', !r.ok && /by hand/.test(r.error) && usb.data === 0, JSON.stringify(r));
  const l = p._raw, img = carried.image(1);
  const begin = await l.request(L.CMD.BEGIN, [L.TARGET_FIRMWARE, ...L.num(img.length, 5), ...L.num(crc32(img), 5)]);
  check('...and this build\'s firmware target is unknown to it (NAK 8)', begin.cmd === L.CMD.NAK && begin.body[0] === 8,
        JSON.stringify(begin));
  await l.writeSettings({ brightness: 40 });       // (its own settings, kept through it all)
  await waitNs(4000);                              // (saved 2.5 s after)
  const before = Buffer.from(await l.readConfig()).toString('hex');   // (the rig as it holds it: a
  const old = core._flash().slice();                                  // fingerprint is this build's sum)
  await p.close();
  // By hand (picotool load, or BOOTSEL and copy): what the uf2 holds is
  // written, the rest of the flash stays.
  core = newCore({ uf2: UF2, lcd: { push() {} }, flashWrites: true }, 'nemu');
  const f = core._flash(), runs = packed.meta.parts;
  const ours = (i) => runs.some((q) => i >= q.offset && i < q.offset + q.length);
  for (let i = 0; i < Math.min(f.length, old.length); i += 256) if (!ours(i)) f.set(old.subarray(i, i + 256), i);
  core.runFor({ untilNs: 3000e6, maxWallMs: 60_000 });
  access = fakeAccess();
  usb = plugIn(access, core);
  p = await connect(access);
  check('flashed by hand: this build, from A, on the second layout, keeping rigs', p.state === 'connected' &&
        p.info.firmware.build === carried.build && p.info.firmware.slot === 0 && p.info.firmware.layout === 2 &&
        p.info.savedRigs && p.firmware.pedal.canUpdate && !p.firmware.pedal.layoutChanged,
        JSON.stringify({ state: p.state, fw: p.info.firmware }));
  const set = await p.link.readSettings();
  const after = Buffer.from(await p._raw.readConfig()).toString('hex');
  // (Kept while the config's format and layout are the same; a change to either, as
  // any before a release, starts this build on the factory rig: FIRMWARE-CHANGES 68, 116.)
  const layout = (hex) => hex.slice(6, 16);       // ("ICB", then the format and the layout)
  if (layout(before) === layout(after))
    check('...its rig and settings kept', after === before && set.brightness === 40,
          JSON.stringify({ before: before.length, after: after.length, set }));
  else
    check('...its config\'s layout older than this build\'s: the factory rig', set.brightness === 100 &&
          after.startsWith(before.slice(0, 6)), JSON.stringify({ before: layout(before), after: layout(after), set }));
  const saved = await p.link.savedRigs();
  check('...no saved rigs (what was in their place isn\'t one)', saved.count === 0 && saved.free === saved.total && saved.total > 0 &&
        saved.rigs.length === 0, JSON.stringify(saved));
  const four = await p._raw.request(L.CMD.BEGIN, [4, ...L.num(img.length, 5), ...L.num(crc32(img), 5)]);
  check('...an older editor\'s firmware target (4) is unknown to it (NAK 8)', four.cmd === L.CMD.NAK && four.body[0] === 8,
        JSON.stringify(four));
  const again = await timedUpdate(p, { image: carried.image(1) });
  check('...then updated as usual, into B', again.ok && p.info.firmware.slot === 1 && p.state === 'connected',
        JSON.stringify(again));
  await p.close();
  leftOver('...and let go: nothing left running');
}

async function hangs() {
  console.log('-- a new firmware that hangs');
  core = oldPedal();
  const access = fakeAccess();
  plugIn(access, core);
  const p = await connect(access);
  const old = p.info.firmware.build;
  // B's image with its reset handler a WFI loop: it starts, then nothing (the
  // watchdog's the only way out).
  const bad = Uint8Array.from(carried.image(1));
  const dv = new DataView(bad.buffer);
  const reset = (dv.getUint32(4, true) & ~1) - (0x10000000 + carried.slots[1].offset);
  dv.setUint16(reset, 0xbf30, true);        // wfi
  dv.setUint16(reset + 2, 0xe7fd, true);    // b <the wfi>
  const t0 = Date.now(), n0 = core.clock.nanos;
  const r = await p.update({ image: bad, timeoutMs: 300_000, log: quiet });
  const rec = flashRecord();
  check('it hangs: after three trial boots, back to the old one', !r.ok && /went back/.test(r.error) && core.resets === 4 &&
        rec.active === 0 && !rec.trial && !rec.slots[1].valid, JSON.stringify({ r, resets: core.resets, rec }));
  check('...the old build answering, from A', p.info.firmware.build === old && p.info.firmware.slot === 0, JSON.stringify(p.info.firmware));
  console.log(`  ${((core.clock.nanos - n0) / 1e9).toFixed(1)} s emulated, ${((Date.now() - t0) / 1000).toFixed(1)} s here`);
  const again = await p.update({ log: quiet });
  check('...and a good one goes in after', again.ok && p.info.firmware.build === carried.build, JSON.stringify(again));
  await p.close();
  leftOver('...and let go: nothing left running');
}

// ---- slots that move (SYSEX-DFU.md, "Growing the slots") ------------------------------

const RIGS_LOW = 0x130000, OLD_RIGS_LOW = 0x150000, LIVE = 0x1F2000, SECTOR = 4096;
// (this build's lowest the saved rigs go, and 640 KB slots')

// A pedal booted from `flash` (a power cut: whatever was in it then).
function bootFlash(flash, uf2 = UF2) {
  const c = newCore({ uf2, lcd: { push() {} }, flashWrites: true }, 'nemu');
  c._flash().set(flash);
  c.runFor({ untilNs: 3000e6, maxWallMs: 60_000 });
  return c;
}

// The saved rigs' sectors moved down to the lowest the store goes (`low`: as
// they'd be on a pedal whose rigs filled it from the top): any sector is any part.
function rigsLow(flash, low = RIGS_LOW) {
  const used = [];
  for (let at = LIVE - SECTOR; at >= low; at -= SECTOR) {
    if (flash.subarray(at, at + SECTOR).some((b) => b !== 0xff)) used.push(at);
  }
  const out = flash.slice();
  used.forEach((at, k) => { out.fill(0xff, at, at + SECTOR); });
  used.forEach((at, k) => { out.set(flash.subarray(at, at + SECTOR), low + k * SECTOR); });
  return out;
}

// Rigs saved over SysEx, and what each reads back as. `programs: false`: their
// configs alone, for a firmware that takes only programs of an older format
// (the previous protocol's runs format 15; this one's are 16).
// Five rigs saved on the pedal, made by `B` (the firmware's own: `bridge(name)`).
async function saveRigs(p, { programs = true, B = bridge() } = {}) {
  const rigs = [['Band', 'rig-band', 'snapshot-groups'], ['Solo set', 'rig-solo', 'band-rig'], ['Loops', 'rig-loops', 'loop-modes'],
                ['Band 2', 'rig-band-2', 'snapshot-groups'], ['Solo 2', 'rig-solo-2', 'band-rig']];
  for (const [name, id, ex] of rigs) {
    const up = B.upload(B.doc(name, id, ex));
    await p._raw.saveRig({ config: Uint8Array.from(up.config), program: Uint8Array.from(programs ? up.program : []) });
  }
  return rigsNow(p);
}
async function rigsNow(p) {
  const list = await p._raw.savedRigs();
  const out = [];
  for (const r of list.rigs) {
    const back = await p._raw.readSavedRig(r.serial);
    out.push({ name: r.name, id: r.id, config: Buffer.from(back.config).toString('hex'), program: Buffer.from(back.program).toString('hex') });
  }
  return out.sort((a, b) => a.name.localeCompare(b.name));
}
const sameRigs = (a, b) => JSON.stringify(a) === JSON.stringify(b);

// Protocol 14's firmware (its bootloader from before, its slots fixed at 640
// KB): this build's slots only by hand; by hand, the new bootloader, rigs kept;
// then the slots grow from A over SysEx, the rigs in the way moved first.
async function fromPrevious() {
  console.log('-- the previous protocol\'s firmware, then bigger slots from A');
  const path = process.env.ICAP_OLD_UF2 ?? join(HERE, '../build/old-firmware.uf2');
  if (!existsSync(path)) {
    failed++;
    console.log(`FAIL no ${path}: build it with sim/old_firmware.sh (protocol 14's firmware), or set ICAP_OLD_UF2`);
    return;
  }
  if (!big) { failed++; console.log(`FAIL no ${BIG_DIR}: ICAP_SLOT_KB=704 ICAP_BUILD_DIR=csource/build-704 ./build_pico.sh`); return; }
  const oldB = bridge(process.env.ICAP_OLD_UF2 ? null : 'old-firmware');
  if (!oldB) { failed++; console.log('FAIL no build/old-firmware-bridge.js and -examples/: sim/old_firmware.sh'); return; }
  const OLD = readFileSync(path);
  core = newCore({ uf2: OLD, lcd: { push() {} }, flashWrites: true }, 'nemu');
  core.runFor({ untilNs: 3000e6, maxWallMs: 60_000 });
  let access = fakeAccess();
  let usb = plugIn(access, core);
  let p = await connect(access);
  check('protocol 14\'s firmware: held; this build\'s slots aren\'t its bootloader\'s (640 KB, fixed): by hand, once',
        p.state === 'firmware' && p.info.protocol === 14 && p.firmware.pedal.resize && p.firmware.pedal.bootOld &&
        !p.firmware.pedal.canUpdate && p.info.firmware.bootVersion === 1 && p.info.firmware.b.at === 0xB0000,
        JSON.stringify({ state: p.state, fw: p.info.firmware, firmware: p.firmware }));
  const kept = await saveRigs(p, { programs: false, B: oldB });   // (in its config's layout)
  check('...five rigs saved on it', kept.length === 5, JSON.stringify(kept.map((r) => r.name)));
  const sent = usb.data;                                                     // (the rigs' saves)
  let no = await p.update({ log: quiet });
  check('...an update says so; nothing sent', !no.ok && /by hand, once/.test(no.error) && usb.data === sent, JSON.stringify(no));
  await p.close();
  // An editor with bigger slots: not over SysEx either.
  access = fakeAccess();
  usb = plugIn(access, core);
  p = await connect(access, { firmware: big });
  check('bigger slots, an old bootloader: by hand, once', p.state === 'firmware' && p.firmware.pedal.bootOld &&
        !p.firmware.pedal.canUpdate, JSON.stringify(p.firmware));
  no = await p.update({ log: quiet });
  check('...an update says so; nothing sent', !no.ok && /by hand, once/.test(no.error) && usb.data === 0, JSON.stringify(no));
  await p.close();
  // By hand (picotool load, or BOOTSEL and copy): what the uf2 holds is
  // written, the rest of the flash stays. The rigs as a full store has them
  // (low: in the way of bigger slots).
  const old = rigsLow(core._flash().slice(), OLD_RIGS_LOW);
  core = newCore({ uf2: UF2, lcd: { push() {} }, flashWrites: true }, 'nemu');
  const f = core._flash(), runs = packed.meta.parts;
  const ours = (i) => runs.some((q) => i >= q.offset && i < q.offset + q.length);
  for (let i = 0; i < Math.min(f.length, old.length); i += 256) if (!ours(i)) f.set(old.subarray(i, i + 256), i);
  core.runFor({ untilNs: 3000e6, maxWallMs: 60_000 });
  access = fakeAccess();
  usb = plugIn(access, core);
  p = await connect(access, { firmware: big });
  check('flashed by hand: the new bootloader, from A, B not placed', p.state === 'firmware' && p.info.firmware.slot === 0 &&
        p.info.firmware.bootVersion === 2 && p.info.firmware.b.size === 0 && p.firmware.pedal.canUpdate,
        JSON.stringify({ state: p.state, fw: p.info.firmware }));
  check('...its rigs kept (low, in the way of bigger slots)', sameRigs(await rigsNow(p), kept) &&
        p.info.firmware.rigsLowest < 0x170000, JSON.stringify(p.info.firmware));
  const resized = await timedUpdate(p);
  check('bigger slots from A: updated, B at its new place', resized.ok && p.state === 'connected' && p.info.firmware.slot === 1 &&
        p.info.firmware.build === big.build && p.info.firmware.b.at === 0xC0000 && p.info.firmware.b.size === 0xB0000,
        JSON.stringify({ resized, fw: p.info.firmware }));
  check('...the rigs in the way moved up, each read back as it was', sameRigs(await rigsNow(p), kept) &&
        p.info.firmware.rigsLowest >= 0x170000 && p.info.firmware.floor >= 0x170000, JSON.stringify(p.info.firmware));
  const rec = flashRecord();
  check('...the record: A up to B, B at 0x0C0000, confirmed', rec.format === 2 && rec.places[0].size === 0xB0000 &&
        rec.places[1].at === 0xC0000 && rec.active === 1 && !rec.trial, JSON.stringify(rec));
  const again = await p.update({ log: quiet, image: bigImage.image(0) });
  check('...and an ordinary update after, into A', again.ok && p.info.firmware.slot === 0 && p.state === 'connected', JSON.stringify(again));
  await p.close();
  leftOver('...and let go: nothing left running');
}

// From slot B: the updater into A, then the firmware into B from it. Its
// steps' flash kept (`snaps`) for power cuts.
async function resizeFromB(snaps = null) {
  console.log('-- bigger slots from B: the updater');
  if (!big) { failed++; console.log(`FAIL no ${BIG_DIR}`); return; }
  core = freshPedal();
  let access = fakeAccess();
  plugIn(access, core);
  let p = await connect(access);
  const kept = await saveRigs(p);
  await p.close();
  core = bootFlash(rigsLow(core._flash().slice()));
  access = fakeAccess();
  plugIn(access, core);
  p = await connect(access);
  const first = await p.update({ log: quiet, image: carried.image(1) });
  check('a pedal running from B (this build\'s slots), its rigs low', first.ok && p.info.firmware.slot === 1 &&
        p.info.firmware.rigsLowest < 0x170000, JSON.stringify({ first, fw: p.info.firmware }));
  await p.close();
  access = fakeAccess();
  const usb = plugIn(access, core);
  p = await connect(access, { firmware: big });
  check('...an editor with bigger slots: it can, moving them', p.state === 'firmware' && p.firmware.pedal.resize &&
        p.firmware.pedal.canUpdate, JSON.stringify(p.firmware));
  const lines = [];
  let updaterSeen = false;
  const snap = (what) => snaps?.push({ what, flash: core._flash().slice() });
  const resets0 = core.resets;
  let phase = 0, resets = core.resets;
  if (snaps) {
    // Each restart (into the updater, into the new firmware: on trial), and the rigs part way moved.
    pumpHook = () => { if (core.resets !== resets) { resets = core.resets; snap(`restarted (${resets - resets0})`); } };
    const l = p._raw, room = l.makeRoom.bind(l);
    l.makeRoom = (below) => room(below, (left) => { if (left && !snaps.some((x) => /rigs part way/.test(x.what))) snap(`the rigs part way moved (${left} left)`); });
  }
  const r = await timedUpdate(p, {
    log: (m) => { lines.push(m); if (/moving saved rigs/.test(m)) snap('before the rigs move'); },
    onProgress: (a, b) => {
      if (p.info.firmware.updater) updaterSeen = true;
      if (a === 0) { phase++; snap(phase === 1 ? 'the rigs moved, before the updater\'s BEGIN' : 'the updater running, before the firmware\'s BEGIN'); }
      if (a > b / 2 && !snaps?.some((x) => x.what === `half of step ${phase}`)) snap(`half of step ${phase}`);
    },
  });
  snap('done');
  pumpHook = null;
  check('updated through the updater: two restarts, on the new build from B', r.ok && p.state === 'connected' &&
        p.info.firmware.slot === 1 && p.info.firmware.build === big.build && core.resets === resets0 + 2 && updaterSeen &&
        r.stats.steps.length === 2 && r.stats.steps[0].bytes === bigImage.updater.length, JSON.stringify({ r, fw: p.info.firmware }));
  {
    // The updater into A (up to the new B), then the firmware into B at its new place; the rigs' moves
    // (4 KB sectors above the new B, before either) and the slot record's sector: nothing else.
    const es = r.erases, newB = 0xC0000, floor = newB + 0xB0000;
    const upd = within(es, SLOT_A, newB), fw = within(es, newB, floor);
    const rest = es.filter((x) => !upd.includes(x) && !fw.includes(x));
    check('...the updater and the firmware each erased in 64 KB blocks where they can, the rigs\' moves in sectors above B',
          !es.lost && sameErases(upd, expectedErases(SLOT_A, r.stats.steps[0].bytes)) &&
          sameErases(fw, expectedErases(newB, r.stats.steps[1].bytes)) &&
          rest.every((x) => x.len === 4096 && ((x.at >= floor && x.at < LIVE) || x.at === META_OFFSET)),
          showErases(es));
  }
  check('...B at its new place, the rigs moved up and read back as they were', p.info.firmware.b.at === 0xC0000 &&
        p.info.firmware.rigsLowest >= 0x170000 && sameRigs(await rigsNow(p), kept), JSON.stringify(p.info.firmware));
  const rec = flashRecord();
  check('...A holds the updater until the next update', rec.slots[0].valid && rec.slots[0].length === bigImage.updater.length &&
        !rec.trial, JSON.stringify(rec));
  const again = await p.update({ log: quiet, image: bigImage.image(0) });
  check('...then an ordinary update into A', again.ok && p.info.firmware.slot === 0 && p.info.firmware.build === big.build,
        JSON.stringify(again));
  await p.close();
  leftOver('...and let go: nothing left running');
  return kept;
}

// ---- slots that shrink (SYSEX-DFU.md, "Shrinking the slots") ---------------------------

// The last firmware with 640 KB slots (what a pedal updated before this has), carried the same way.
const OLD640 = (() => {
  const f = (n) => join(ROOT, 'build', n);
  if (!['slots-640.uf2', 'slots-640-b.bin', 'slots-640-updater.bin', 'slots-640-bridge.js', 'slots-640-examples']
    .every((n) => existsSync(f(n)))) return null;
  const uf2 = readFileSync(f('slots-640.uf2')), extra = { b: readFileSync(f('slots-640-b.bin')), updater: readFileSync(f('slots-640-updater.bin')) };
  return { uf2, fw: ship(uf2, extra).fw, image: readFirmware(uf2, extra) };
})();
const NEW_B = SLOT_A + carried.slotSize, NEW_FLOOR = NEW_B + carried.slotSize;

// The 640 KB firmware on a pedal as its updates leave it (B placed at
// 0x0B0000), running from `from`, five rigs saved and moved right above its
// slots; then this editor updates it. Its steps' flash kept (`snaps`) for power cuts.
async function shrink(from, snaps = null) {
  console.log(`-- smaller slots from ${from ? 'B: the updater' : 'A'} (the 640 KB firmware updated to this build's)`);
  if (!OLD640) {
    failed++;
    console.log('FAIL no build/slots-640.uf2, -b.bin, -updater.bin, -bridge.js, -examples/: sim/old_firmware.sh 7bd4f49 slots-640');
    return null;
  }
  core = newCore({ uf2: OLD640.uf2, lcd: { push() {} }, flashWrites: true }, 'nemu');
  core.runFor({ untilNs: 3000e6, maxWallMs: 60_000 });
  let access = fakeAccess();
  plugIn(access, core);
  let p = await connect(access, { firmware: OLD640.fw });
  let r = await p.update({ log: quiet });                                    // (into B: placed)
  if (r.ok && from === 0) r = await p.update({ log: quiet });                // (and back into A)
  check(`the 640 KB firmware, B placed at 0x0B0000, running from ${from ? 'B' : 'A'}`, r.ok && p.info.firmware.slot === from &&
        p.info.firmware.b.at === 0xB0000 && p.info.firmware.b.size === 0xA0000 && p.info.firmware.floor === OLD_RIGS_LOW,
        JSON.stringify({ r, fw: p.info.firmware }));
  const kept = await saveRigs(p, { B: bridge('slots-640') });   // (in its config's layout)
  await p.close();
  core = bootFlash(rigsLow(core._flash().slice(), OLD_RIGS_LOW));
  access = fakeAccess();
  plugIn(access, core);
  p = await connect(access);
  check('...its rigs right above its slots; this editor: smaller slots, moved over USB', p.state === 'firmware' &&
        p.firmware.pedal.resize && p.firmware.pedal.canUpdate && p.info.firmware.rigsLowest === OLD_RIGS_LOW &&
        sameRigs(await rigsNow(p), kept), JSON.stringify({ firmware: p.firmware, fw: p.info.firmware }));
  const snap = (what) => snaps?.push({ what, flash: core._flash().slice() });
  const resets0 = core.resets;
  let phase = 0, resets = core.resets;
  if (snaps) pumpHook = () => { if (core.resets !== resets) { resets = core.resets; snap(`restarted (${resets - resets0})`); } };
  const lines = [];
  r = await timedUpdate(p, {
    log: (m) => lines.push(m),
    onProgress: (a, b) => {
      if (a === 0) { phase++; snap(`before step ${phase}'s BEGIN`); }
      if (a > b / 2 && !snaps?.some((x) => x.what === `half of step ${phase}`)) snap(`half of step ${phase}`);
    },
  });
  snap('done');
  pumpHook = null;
  const steps = from ? 2 : 1;
  check(`updated: this build, from B, B at 0x${NEW_B.toString(16)} (${steps} step${steps > 1 ? 's: the updater first' : ''})`,
        r.ok && p.state === 'connected' && p.info.firmware.build === carried.build && p.info.firmware.slot === 1 &&
        p.info.firmware.b.at === NEW_B && p.info.firmware.b.size === carried.slotSize && core.resets === resets0 + steps &&
        r.stats.steps.length === steps && (!from || r.stats.steps[0].bytes === carried.updater.length) &&
        !lines.some((m) => /moving saved rigs/.test(m)), JSON.stringify({ r, fw: p.info.firmware }));
  {
    // Nothing moved: the images' erases below the new B's end, the slot record's sector; nothing in the rigs' region.
    const es = r.erases;
    check('...no rigs moved: nothing erased at or above the new B\'s end but the slot record',
          !es.lost && es.every((x) => x.at + x.len <= NEW_FLOOR || (x.at === META_OFFSET && x.len === 4096)), showErases(es));
  }
  const info = await p.link.readInfo();
  const rec = flashRecord();
  const list = await p._raw.savedRigs();
  check('...confirmed, the floor lowered to just above the new B: the store bigger by what the slots freed',
        !info.firmware.trial && !rec.trial && rec.floor === NEW_FLOOR && info.firmware.floor === NEW_FLOOR &&
        rec.places[0].at === SLOT_A && rec.places[0].size === carried.slotSize && rec.places[1].at === NEW_B &&
        rec.places[1].size === carried.slotSize && list.total === (LIVE - NEW_FLOOR) / SECTOR * 4096,
        JSON.stringify({ fw: info.firmware, rec, total: list.total }));
  check('...every rig kept, read back as it was', sameRigs(await rigsNow(p), kept));
  const again = await p.update({ log: quiet, image: carried.image(0) });
  check('...then an ordinary update into A', again.ok && p.info.firmware.slot === 0 && p.info.firmware.build === carried.build,
        JSON.stringify(again));
  await p.close();
  leftOver('...and let go: nothing left running');
  return kept;
}

// A power cut at each step of a shrink, from A and from B: the pedal starts
// (the old firmware, the updater, or the new one on trial), and the update
// finishes from there: every rig there, the floor lowered once it's confirmed.
async function shrinkCuts() {
  for (const from of [0, 1]) {
    console.log(`-- power cuts while the slots shrink, from ${from ? 'B' : 'A'}`);
    const snaps = [];
    const kept = await shrink(from, snaps);
    if (!kept) return;
    for (const { what, flash } of snaps) {
      core = bootFlash(flash);
      const access = fakeAccess();
      plugIn(access, core);
      let p = null;
      try { p = await connect(access, { timeoutMs: 20_000 }); } catch (e) { p = null; }
      const fw = p?.info?.firmware;
      check(`cut ${what}: it starts (${fw?.updater ? 'the updater' : fw ? `slot ${fw.slot}${fw.trial ? ', on trial' : ''}` : 'nothing'})`, !!fw, '');
      if (!p) continue;
      let r = { ok: true };
      if (p.state !== 'connected') r = await p.update({ log: quiet, timeoutMs: 200_000 });
      const info = r.ok ? await p.link.readInfo() : null;
      check('...and the update finishes from there, the floor lowered', r.ok && p.state === 'connected' &&
            p.info.firmware.build === carried.build && p.info.firmware.b.at === NEW_B && info?.firmware.floor === NEW_FLOOR &&
            flashRecord().floor === NEW_FLOOR, JSON.stringify({ r, state: p.state, fw: info?.firmware }));
      check('...every rig there, as it was', sameRigs(await rigsNow(p), kept));
      await p.close();
    }
  }
}

// A power cut while a 64 KB block is being erased, ahead of its data: the
// block torn (some of it erased, the rest anything). B was marked invalid at
// BEGIN, so the pedal starts the firmware it had, and the update goes through.
async function tornBlock() {
  console.log('-- a power cut in a block erase');
  core = oldPedal();
  let access = fakeAccess();
  plugIn(access, core);
  let p = await connect(access);
  const b = carried.slots[1], torn = b.offset + 2 * BLOCK;   // (B's third block)
  const before = core._flash().slice();
  let snap = null;
  const seen = [];
  core.takeErases();
  pumpHook = () => {
    const es = core.takeErases();
    seen.push(...es);
    if (!snap && es.some((x) => x.at === torn && x.len === BLOCK)) snap = core._flash().slice();
  };
  const r = await p.update({ log: quiet });
  pumpHook = null;
  await p.close();
  check('a block of B erased ahead of its data, in one erase', r.ok && !!snap &&
        seen.filter((x) => x.at >= torn && x.at < torn + BLOCK).length === 1, showErases(seen));
  // Torn: its first 20 KB erased, the rest whatever it was (the old B's) with bits gone here and there.
  for (let i = 20 * 1024; i < BLOCK; i++) snap[torn + i] = before[torn + i] & (i % 7 ? 0xff : 0x5a);
  snap.fill(0xff, torn, torn + 20 * 1024);
  let same = true;
  for (let i = 0; i < 0x200000; i++) {
    if ((i >= b.offset && i < b.offset + carried.slotSize) || (i >= META_OFFSET && i < META_OFFSET + 4096)) continue;
    if (snap[i] !== before[i]) { same = false; console.log(`  changed at ${i.toString(16)}`); break; }
  }
  check('...nothing outside B and the slot record changed by then', same);
  core = bootFlash(snap);
  access = fakeAccess();
  plugIn(access, core);
  p = await connect(access, { timeoutMs: 20_000 });
  const rec = flashRecord();
  check('...cut then: it starts the firmware it had, from A, B not valid', p.state === 'firmware' && p.info.firmware.slot === 0 &&
        p.info.firmware.build !== carried.build && rec.active === 0 && !rec.slots[1].valid, JSON.stringify({ state: p.state, rec }));
  const again = await p.update({ log: quiet });
  check('...and the update goes through from there', again.ok && p.state === 'connected' && p.info.firmware.slot === 1 &&
        p.info.firmware.build === carried.build, JSON.stringify(again));
  await p.close();
}

// Not enough room for the rigs above the new slot B: refused before anything changes.
async function noRoom() {
  console.log('-- no room for the rigs');
  core = freshPedal();
  const access = fakeAccess();
  plugIn(access, core);
  const huge = { ...shipped, slotSize: 0xF0000, image: shipped.image, updaterImage: shipped.updaterImage, build: 'ffffffff' };
  let p = await connect(access, { firmware: huge });
  const kept = await saveRigs(p);
  const before = core._flash().slice();
  const r = await p.update({ log: quiet });
  check('slots that leave the rigs no room: refused, saying what to do', !r.ok && /delete a few saved rigs/.test(r.error),
        JSON.stringify(r));
  const after = core._flash();
  let same = true;
  for (let i = 0; i < 0x1F7000; i++) if (before[i] !== after[i]) { same = false; break; }
  check('...nothing in flash changed, the rigs as they were', same && sameRigs(await rigsNow(p), kept));
  await p.close();
}

// A power cut at each step of a resize from B: the pedal starts (the old
// firmware, or the updater), and the update finishes from there.
async function powerCuts() {
  console.log('-- power cuts while the slots grow');
  const snaps = [];
  const kept = await resizeFromB(snaps);
  for (const { what, flash } of snaps) {
    core = bootFlash(flash);
    const access = fakeAccess();
    plugIn(access, core);
    let p = null;
    try { p = await connect(access, { firmware: big, timeoutMs: 20_000 }); } catch (e) { p = null; }
    const fw = p?.info?.firmware;
    check(`cut ${what}: it starts (${fw?.updater ? 'the updater' : fw ? `slot ${fw.slot}` : 'nothing'})`, !!fw, '');
    if (!p) continue;
    let r = { ok: true };
    if (p.state !== 'connected') r = await p.update({ log: quiet, timeoutMs: 200_000 });
    check(`...and the update finishes from there`, r.ok && p.state === 'connected' && p.info.firmware.build === big.build &&
          p.info.firmware.b.at === 0xC0000, JSON.stringify({ r, state: p.state, fw: p.info.firmware }));
    check('...every rig there, as it was', sameRigs(await rigsNow(p), kept));
    await p.close();
  }
  // The updater left on its own (no editor comes back): after its trial's
  // boots, the bootloader goes back to the firmware in B.
  const alone = snaps.find((x) => x.what === 'restarted (1)');
  core = bootFlash(alone.flash);
  const t0 = Date.now();
  for (let i = 0; i < 1500 && core.resets < 3; i++) await waitNs(100);
  await waitNs(4000);
  const access = fakeAccess();
  plugIn(access, core);
  const p = await connect(access, { timeoutMs: 20_000 });
  check(`the updater left alone: back to the firmware it had, in B (${core.resets} restarts, ${((Date.now() - t0) / 1000).toFixed(0)} s here)`,
        core.resets === 3 && p.state === 'connected' && p.info.firmware.slot === 1 && !p.info.firmware.updater &&
        p.info.firmware.build === carried.build && sameRigs(await rigsNow(p), kept), JSON.stringify(p.info.firmware));
  await p.close();
}

// This build, updated at each pace: what the chunk and the window each do.
async function bench() {
  core = oldPedal();
  const access = fakeAccess();
  plugIn(access, core);
  const p = await connect(access);
  for (const [chunk, window, deflate] of [[256, 1, false], [1024, 1, false], [1024, 4, false], [1024, 8, false],
                                         [1024, 4, true], [1024, 8, true]]) {
    console.log(`-- chunk ${chunk}, window ${window}, ${deflate ? 'deflated' : 'raw'}`);
    const slot = 1 - p.info.firmware.slot;
    const r = await timedUpdate(p, { image: carried.image(slot), pace: { chunk, window }, deflate });
    check(`updated at chunk ${chunk}, window ${window}`, r.ok && p.info.firmware.slot === slot, JSON.stringify(r));
  }
  await p.close();
}

if (process.argv.includes('--bench')) {
  try { await bench(); } catch (e) { failed++; console.log('FAIL', e.stack); }
  pumping = false;
  exitWhenIdle(failed ? 1 : 0);
} else {
  try {
    check('the editor carries both slots\' images', carried.slots.length === 2 && carried.slots.every((s) => s.length > 0) &&
          crc32(carried.image(0)) === carried.slots[0].crc && crc32(carried.image(1)) === carried.slots[1].crc);
    const same = (a, b) => a.length === b.length && a.every((x, i) => x === b[i]);
    check('...as it ships them: each slot\'s part, and the whole uf2 again', same(await shipped.image(0), carried.image(0)) &&
          same(await shipped.image(1), carried.image(1)) && same(await shipped.uf2(), UF2) && shipped.build === carried.build);
    check('...and the updater, and slot B\'s image linked where this build has B', !!carried.updater && carried.slotSize > 0 &&
          carried.slots[1].offset === 0x10000 + carried.slotSize);
    const only = process.argv.find((a) => a.startsWith('--only='))?.slice(7);
    const run = async (name, fn) => { if (!only || only.split(',').includes(name)) await fn(); };
    await run('update', update);
    await run('previous', fromPrevious);
    await run('fromB', () => resizeFromB());
    await run('noroom', noRoom);
    await run('cuts', powerCuts);
    await run('torn', tornBlock);
    await run('firstLayout', oldLayout);
    await run('refused', refused);
    await run('pulled', pulled);
    await run('stops', stops);
    await run('hangs', hangs);
    await run('shrinkA', () => shrink(0));
    await run('shrinkB', () => shrink(1));
    await run('shrinkCuts', shrinkCuts);
  } catch (e) {
    failed++;
    console.log('FAIL', e.stack);
  }
  pumping = false;
  console.log(failed ? `${failed} failed` : 'all passed');
  exitWhenIdle(failed ? 1 : 0);
}
