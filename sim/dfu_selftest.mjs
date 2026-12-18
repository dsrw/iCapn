// Updating a pedal's firmware from the editor, end to end with no hardware
// (SYSEX-DFU.md): the editor's Pedal (web/editor/app/pedal.js) over a fake Web
// MIDI cable to a simulated pedal on the Nim emulator with `flashWrites` on,
// so its flash erase/program land and the watchdog restarts it, as silicon.
// The image is the real one build_pico.sh makes (tools/mkimage.py): the
// bootloader, both slots, the slot record. The pedal starts on an "older"
// build (the same image, its build id changed in slot A), and the editor
// carries the real one:
//   - update: the slot not running written over SysEx, the restart into it on
//     trial, found again on the new build, confirmed by the editor's HELLO;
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
//   - a pedal on the first flash layout (`../build/old-firmware.uf2`, made by
//     sim/old_firmware.sh: the last build before saved rigs, or ICAP_OLD_UF2):
//     its slots aren't where this firmware's are, so the editor never updates
//     it over SysEx (it says to, by hand, once), and neither firmware's target
//     is the other's (4 there, 6 here: NAK 8). Flashed by hand with this uf2
//     it runs this build, its rig and settings kept, and then updates as usual.
// Each update says how many DATA frames it took and how long, emulated (the
// emulator's MIDI is a ring in RAM read once a pass, not USB: its times are
// the mechanism's, not a real pedal's).
// The host engine can't do any of this: it isn't a firmware image (no flash,
// no bootloader); stock rp2040js doesn't write flash or restart either.
//   node sim/dfu_selftest.mjs       (needs icaptain-sim.uf2 and ../build/nemu.wasm)
//   node sim/dfu_selftest.mjs --bench    this build updated at each pace (chunk, window): frames, emulated time
import { readFileSync, existsSync } from 'node:fs';
import { createRequire } from 'node:module';
import { join, dirname } from 'node:path';
import { fileURLToPath } from 'node:url';
import * as IcapLink from './pedal-link.mjs';
import { newCore } from './engine.mjs';
import { readFirmware, metaRecord, SLOT_OFFSETS, META_OFFSET, crc32, packFirmware, remoteFirmware } from './firmware.mjs';
import { gzipSync } from 'node:zlib';
import { exitWhenIdle } from './exit-when-idle.mjs';
import { watchTimers } from './timer-watch.mjs';

const HERE = dirname(fileURLToPath(import.meta.url));
const require = createRequire(import.meta.url);
const Pedal = require('../web/editor/app/pedal.js');
const UF2 = readFileSync(join(HERE, 'icaptain-sim.uf2'));
const carried = readFirmware(UF2);
// What the editor carries is the uf2's parts, gzipped, fetched as needed (sim/web/pack.mjs):
// the editor's Pedal gets that, and fetches the slot it sends.
const packed = packFirmware(new Uint8Array(UF2));
packed.meta.parts.forEach((p, k) => { p.file = k; });
const shipped = remoteFirmware(packed.meta, async (k) => gzipSync(packed.parts[k]));

const timers = watchTimers();
let failed = 0;
const check = (name, ok, extra = '') => { if (!ok) { failed++; console.log('FAIL', name, extra); } else console.log('ok  ', name); };

// ---- a fake cable (as connect_selftest.mjs's) ------------------------------------------
const PORT = "iCap'n MIDI Controller";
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
let core = null, pumping = true;
(function pump() {
  if (core) { core.runFor({ untilNs: core.clock.nanos + 20e6, maxWallMs: 2000 }); core._readMidi(); }
  if (pumping) setTimeout(pump, 0);
})();
const tick = () => new Promise((r) => setImmediate(r));
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));
async function waitNs(ms) { const end = core.clock.nanos + ms * 1e6; while (core.clock.nanos < end) await tick(); }

// A pedal flashed with the image, on an older build: slot A's build id changed.
function oldPedal() {
  const c = newCore({ uf2: UF2, lcd: { push() {} }, flashWrites: true }, 'nemu');
  const f = c._flash();
  const at = findTag(f, SLOT_OFFSETS[0], SLOT_OFFSETS[1]);
  f[at + 8] ^= 0x5a;
  // ...and the slot record says so (A's CRC), as one flashed with that build would.
  const rec = META_OFFSET, len = new DataView(f.buffer, f.byteOffset).getUint32(rec + 12, true);
  const dv = new DataView(f.buffer, f.byteOffset);
  dv.setUint32(rec + 16, crc32(f.subarray(SLOT_OFFSETS[0], SLOT_OFFSETS[0] + len)), true);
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
  const r = await p.update({ ...opts, log: (m) => lines.push(m),
    onProgress: (a, b) => { const t = core.clock.nanos; if (!first) first = t; last = t; opts.onProgress?.(a, b); } });
  const s = r.stats ?? {};
  console.log(`  ${s.frames} DATA frames of ${s.chunk} B, ${s.window} in flight (${s.resent} sent again); ` +
              `sending ${((last - first) / 1e9).toFixed(1)} s emulated (${(s.bytes / 1024 / ((last - first) / 1e9)).toFixed(1)} KB/s), ` +
              `all ${((core.clock.nanos - n0) / 1e9).toFixed(1)} s; ${((Date.now() - t0) / 1000).toFixed(1)} s here`);
  for (const m of lines) if (!/%/.test(m)) console.log(`  [editor] ${m}`);
  return r;
}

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
  check('...with progress all the way', seen.length > 100 && seen.at(-1)[0] === seen.at(-1)[1] &&
        seen.at(-1)[1] === carried.slots[1].length, JSON.stringify(seen.at(-1)));
  check('...in 1 KB frames, none sent twice', r.stats.chunk === 1024 && r.stats.resent === 0 &&
        r.stats.frames === Math.ceil(carried.slots[1].length / 1024), JSON.stringify(r.stats));
  const info = await p.link.readInfo();
  const rec = flashRecord();
  check('...confirmed by the editor\'s HELLO: not on trial', !info.firmware.trial && !rec.trial && rec.active === 1 &&
        rec.slots[1].valid && rec.slots[1].crc === carried.slots[1].crc, JSON.stringify({ fw: info.firmware, rec }));
  // Again: it runs from B now, so A's image goes to A.
  const again = await p.update({ image: carried.image(0), log: quiet });
  const rec2 = flashRecord();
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
  check('pulled part way: a clear error', !r.ok && /unplugged/.test(r.error), JSON.stringify(r));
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
  check('pulled and put straight back: the update stops, and says so', !r.ok && /unplugged/.test(r.error), JSON.stringify(r));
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
  const path = process.env.ICAP_OLD_UF2 ?? join(HERE, '../build/old-firmware.uf2');
  if (!existsSync(path)) {
    failed++;
    console.log(`FAIL no ${path}: build it with sim/old_firmware.sh (the last build on the first layout), or set ICAP_OLD_UF2`);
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
  // (Kept while the config's layout is the same; a change to it, as any before
  // a release, starts this build on the factory rig: FIRMWARE-CHANGES 68.)
  const layout = (hex) => hex.slice(8, 16);       // ("ICB", the format, then the layout)
  if (layout(before) === layout(after))
    check('...its rig and settings kept', after === before && set.brightness === 40,
          JSON.stringify({ before: before.length, after: after.length, set }));
  else
    check('...its config\'s layout older than this build\'s: the factory rig', set.brightness === 100 &&
          after.startsWith(before.slice(0, 8)), JSON.stringify({ before: layout(before), after: layout(after), set }));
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
  const reset = (dv.getUint32(4, true) & ~1) - (0x10000000 + SLOT_OFFSETS[1]);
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

// This build, updated at each pace: what the chunk and the window each do.
async function bench() {
  core = oldPedal();
  const access = fakeAccess();
  plugIn(access, core);
  const p = await connect(access);
  for (const [chunk, window] of [[256, 1], [1024, 1], [1024, 2], [1024, 4], [1024, 8]]) {
    console.log(`-- chunk ${chunk}, window ${window}`);
    const slot = 1 - p.info.firmware.slot;
    const r = await timedUpdate(p, { image: carried.image(slot), pace: { chunk, window } });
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
    await update();
    await oldLayout();
    await refused();
    await pulled();
    await stops();
    await hangs();
  } catch (e) {
    failed++;
    console.log('FAIL', e.stack);
  }
  pumping = false;
  console.log(failed ? `${failed} failed` : 'all passed');
  exitWhenIdle(failed ? 1 : 0);
}
