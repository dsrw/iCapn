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
// The host engine can't do any of this: it isn't a firmware image (no flash,
// no bootloader); stock rp2040js doesn't write flash or restart either.
//   node sim/dfu_selftest.mjs       (needs icaptain-sim.uf2 and ../build/nemu.wasm)
import { readFileSync } from 'node:fs';
import { createRequire } from 'node:module';
import { join, dirname } from 'node:path';
import { fileURLToPath } from 'node:url';
import * as IcapLink from './pedal-link.mjs';
import { newCore } from './engine.mjs';
import { readFirmware, metaRecord, SLOT_OFFSETS, META_OFFSET, crc32 } from './firmware.mjs';

const HERE = dirname(fileURLToPath(import.meta.url));
const require = createRequire(import.meta.url);
const Pedal = require('../web/editor/app/pedal.js');
const UF2 = readFileSync(join(HERE, 'icaptain-sim.uf2'));
const carried = readFirmware(UF2);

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
function plugIn(access, core) {
  const n = portCount++;
  const inp = new FakePort('input', PORT, n), out = new FakePort('output', PORT, n);
  out.to = (bytes) => {
    for (let i = 0; i < bytes.length;) {
      let j = bytes.indexOf(0xf7, i);
      j = j < 0 ? bytes.length : j + 1;
      core.sendMidi(bytes.slice(i, j));
      i = j;
    }
  };
  core._reply = (m) => { if (inp.state === 'connected') inp.onmidimessage?.({ data: Uint8Array.from(m) }); };
  const set = (state) => { for (const p of [inp, out]) { p.state = state; access.onstatechange?.({ port: p }); } };
  access.inputs.set(inp.id, inp);
  access.outputs.set(out.id, out);
  return { unplug: () => set('disconnected'), replug: () => set('connected') };
}
const envFor = (access) => ({ navigator: { requestMIDIAccess: async () => access }, isSecureContext: true });

// ---- the pedal, run between awaits ------------------------------------------------------
let core = null, pumping = true;
(function pump() {
  if (core) { core.runFor({ untilNs: core.clock.nanos + 20e6, maxWallMs: 2000 }); core._readMidi(); }
  if (pumping) setTimeout(pump, 0);
})();
const tick = () => new Promise((r) => setImmediate(r));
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

async function connect(access) {
  return Pedal.connect({ env: envFor(access), IcapLink, leaseS: 0, timeoutMs: 3000, firmware: carried });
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
  const seen = [];
  const t0 = Date.now(), n0 = core.clock.nanos;
  const r = await p.update({ onProgress: (a, b) => seen.push([a, b]) });
  check('updated: connected, on the new build', r.ok && p.state === 'connected' && p.info.firmware.build === carried.build,
        JSON.stringify({ r, state: p.state, fw: p.info.firmware }));
  check('...from slot B, after one restart', p.info.firmware.slot === 1 && core.resets === 1, `resets ${core.resets}`);
  check('...with progress all the way', seen.length > 100 && seen.at(-1)[0] === seen.at(-1)[1] &&
        seen.at(-1)[1] === carried.slots[1].length, JSON.stringify(seen.at(-1)));
  const info = await p.link.readInfo();
  const rec = flashRecord();
  check('...confirmed by the editor\'s HELLO: not on trial', !info.firmware.trial && !rec.trial && rec.active === 1 &&
        rec.slots[1].valid && rec.slots[1].crc === carried.slots[1].crc, JSON.stringify({ fw: info.firmware, rec }));
  console.log(`  ${((core.clock.nanos - n0) / 1e9).toFixed(1)} s emulated, ${((Date.now() - t0) / 1000).toFixed(1)} s here`);
  // Again: it runs from B now, so A's image goes to A.
  const again = await p.update({ image: carried.image(0) });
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
  const wrong = await p.update({ image: carried.image(0) });
  check('an image linked for the other slot: refused', !wrong.ok && /other slot/.test(wrong.error), JSON.stringify(wrong));
  check('...still running the old one', core.resets === 0 && flashRecord().active === 0);
  await p.close();
}

async function pulled() {
  console.log('-- the cable pulled');
  core = oldPedal();
  const access = fakeAccess();
  const usb = plugIn(access, core);
  const p = await connect(access);
  const old = p.info.firmware.build;
  let cut = false;
  const r = await p.update({ onProgress: (a, b) => { if (!cut && a > b * 0.4) { cut = true; usb.unplug(); } } });
  check('pulled part way: a clear error', !r.ok && /unplugged/.test(r.error), JSON.stringify(r));
  await waitNs(12_000);                     // (its session lapses)
  usb.replug();
  const back = await (async () => { for (let i = 0; i < 200 && p.state !== 'firmware'; i++) await waitNs(100); return p.state; })();
  const info = p.info;
  const rec = flashRecord();
  check('...the old firmware still runs, found again when plugged back in', back === 'firmware' && core.resets === 0 &&
        info.firmware.build === old && rec.active === 0 && !rec.trial && !rec.slots[1].valid, JSON.stringify({ back, rec }));
  const again = await p.update();
  check('...and updated then', again.ok && p.state === 'connected' && p.info.firmware.build === carried.build,
        JSON.stringify(again));
  await p.close();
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
  const r = await p.update({ image: bad, timeoutMs: 300_000 });
  const rec = flashRecord();
  check('it hangs: after three trial boots, back to the old one', !r.ok && /went back/.test(r.error) && core.resets === 4 &&
        rec.active === 0 && !rec.trial && !rec.slots[1].valid, JSON.stringify({ r, resets: core.resets, rec }));
  check('...the old build answering, from A', p.info.firmware.build === old && p.info.firmware.slot === 0, JSON.stringify(p.info.firmware));
  console.log(`  ${((core.clock.nanos - n0) / 1e9).toFixed(1)} s emulated, ${((Date.now() - t0) / 1000).toFixed(1)} s here`);
  const again = await p.update();
  check('...and a good one goes in after', again.ok && p.info.firmware.build === carried.build, JSON.stringify(again));
  await p.close();
}

try {
  check('the editor carries both slots\' images', carried.slots.length === 2 && carried.slots.every((s) => s.length > 0) &&
        crc32(carried.image(0)) === carried.slots[0].crc && crc32(carried.image(1)) === carried.slots[1].crc);
  await update();
  await refused();
  await pulled();
  await hangs();
} catch (e) {
  failed++;
  console.log('FAIL', e.stack);
}
pumping = false;
console.log(failed ? `${failed} failed` : 'all passed');
process.exit(failed ? 1 : 0);
