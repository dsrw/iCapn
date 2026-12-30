// The firmware an editor carries, read from the uf2 it boots the simulator
// with (the same image a pedal is flashed with): its build and version (the
// "ICAPBLD1" tag, csource/icap_build.c), and, for an update over SysEx
// (SYSEX-DFU.md), each slot's image as the pedal would run it from there.
// The uf2 holds the bootloader, slot A and the slot record; slot B's image
// (linked at 0x010000 + the slot size) and the updater's (for slot A) come
// besides it (build_pico.sh: sim/icaptain-sim-b.bin, sim/icap-updater.bin),
// given as `extra` (a uf2 from before them has B in it).
//
//   const fw = readFirmware(uf2Bytes, { b: bBytes, updater: updaterBytes });
//   fw.build        '1a2b3c4d' (the id a pedal reports in INFO), or null
//   fw.version      '0.1.0'
//   fw.slots        [{offset, length, crc}] (A, B), or [] for an image without slots
//   fw.slotSize     the bytes each slot has, as it's built (the record's A: 576 KB unless said)
//   fw.updater      {length, crc} of the updater, or null
//   fw.layout       the flash map it's for (`FLASH_LAYOUT`), or 0 for one without slots
//   fw.image(slot)  that slot's bytes (Uint8Array), to send as target 6
//   fw.updaterImage()  the updater's
//   fw.uf2          the uf2 itself (for flashing the usual way)
//
// The editor doesn't carry the uf2 itself but its parts (`remoteFirmware`, below):
// the same fields, with `image(slot)`, `updaterImage()` and `uf2()` resolving.

const FLASH_START = 0x10000000;
export const FLASH_SPAN = 0x200000;          // what the image and its slots fit in (2 MB)
export const META_OFFSET = 0x1F6000;         // the slot record (src/icaptain/dfu/layout.nim)
export const FLASH_LAYOUT = 2;               // that map (INFO's firmware flags, bit 4: SYSEX.md)
export const SLOT_A = 0x010000, V1_SLOT_LEN = 0x0A0000;   // slot A's place; slots of the first format
const META_MAGIC = 0x49434644;               // 'ICFD'
const TAG = [0x49, 0x43, 0x41, 0x50, 0x42, 0x4c, 0x44, 0x31];   // ICAPBLD1

const u32 = (b, o) => (b[o] | b[o + 1] << 8 | b[o + 2] << 16 | b[o + 3] << 24) >>> 0;

// The uf2's blocks laid out as flash (erased bytes 0xFF).
export function uf2Flash(uf2) {
  const flash = new Uint8Array(FLASH_SPAN).fill(0xff);
  const dv = new DataView(uf2.buffer, uf2.byteOffset, uf2.byteLength);
  for (let o = 0; o + 512 <= uf2.length; o += 512) {
    if (dv.getUint32(o, true) !== 0x0a324655 || dv.getUint32(o + 4, true) !== 0x9e5d5157) continue;
    const addr = dv.getUint32(o + 12, true) - FLASH_START, size = dv.getUint32(o + 16, true);
    if (addr >= 0 && addr + size <= FLASH_SPAN) flash.set(uf2.subarray(o + 32, o + 32 + size), addr);
  }
  return flash;
}

function findTag(flash, from = 0, to = flash.length) {
  outer: for (let i = from; i + 16 <= to; i += 4) {
    for (let k = 0; k < 8; k++) if (flash[i + k] !== TAG[k]) continue outer;
    return i;
  }
  return -1;
}

// The newest good record in the slot record's sector (dfu/meta.nim's layout).
export function metaRecord(flash) {
  let best = null;
  for (let p = 0; p < 16; p++) {
    const o = META_OFFSET + p * 256;
    if (u32(flash, o) !== META_MAGIC) continue;
    if (u32(flash, o + 36) !== crc32(flash.subarray(o, o + 36))) continue;
    const r = {
      seq: u32(flash, o + 4), active: flash[o + 8], trial: !!(flash[o + 9] & 1), trialBoots: flash[o + 28],
      slots: [{ valid: !!flash[o + 10], length: u32(flash, o + 12), crc: u32(flash, o + 16) },
              { valid: !!flash[o + 11], length: u32(flash, o + 20), crc: u32(flash, o + 24) }],
      // The second format (dfu/meta.nim): each slot's place, the saved rigs' floor.
      format: 1, places: [{ at: SLOT_A, size: V1_SLOT_LEN }, { at: SLOT_A + V1_SLOT_LEN, size: V1_SLOT_LEN }],
      floor: 0x150000,
    };
    if (flash[o + 29] !== 0xff) {
      const ext = flash[o + 40];
      if (ext < 24 || ext > 212 || u32(flash, o + 40 + ext) !== crc32(flash.subarray(o + 40, o + 40 + ext))) continue;
      r.format = flash[o + 29];
      r.places = [{ at: u32(flash, o + 44), size: u32(flash, o + 48) }, { at: u32(flash, o + 52), size: u32(flash, o + 56) }];
      r.floor = u32(flash, o + 60);
    }
    if (!best || r.seq >= best.seq) best = r;
  }
  return best;
}

// The slots of the first format (protocol 14's firmware and before).
export const SLOT_OFFSETS = [SLOT_A, SLOT_A + V1_SLOT_LEN];

export function readFirmware(uf2, extra = {}) {
  const flash = uf2Flash(uf2);
  const at = findTag(flash);
  const hex = (n) => n.toString(16).padStart(8, '0');
  const meta = metaRecord(flash);
  const slotSize = meta ? meta.places[0].size : 0;
  const slots = meta ? meta.slots.map((s, k) => ({ offset: SLOT_A + k * slotSize, length: s.valid ? s.length : 0, crc: s.crc })) : [];
  const b = extra.b ? new Uint8Array(extra.b) : null, upd = extra.updater ? new Uint8Array(extra.updater) : null;
  if (slots.length && b) slots[1] = { offset: SLOT_A + slotSize, length: b.length, crc: crc32(b) };
  return {
    uf2,
    build: at >= 0 ? hex(u32(flash, at + 8)) : null,
    version: at >= 0 ? `${flash[at + 12]}.${flash[at + 13]}.${flash[at + 14]}` : '',
    slots, slotSize,
    updater: upd ? { length: upd.length, crc: crc32(upd) } : null,
    layout: slots.length ? FLASH_LAYOUT : 0,
    image(slot) {
      const s = slots[slot];
      if (!s?.length) return null;
      return slot === 1 && b ? b.slice() : flash.slice(s.offset, s.offset + s.length);
    },
    updaterImage: () => upd?.slice() ?? null,
  };
}

let table = null;
export function crc32(bytes) {
  if (!table) {
    table = new Uint32Array(256);
    for (let n = 0; n < 256; n++) {
      let c = n;
      for (let k = 0; k < 8; k++) c = c & 1 ? 0xedb88320 ^ (c >>> 1) : c >>> 1;
      table[n] = c >>> 0;
    }
  }
  let c = 0xffffffff;
  for (let i = 0; i < bytes.length; i++) c = table[(c ^ bytes[i]) & 0xff] ^ (c >>> 8);
  return (c ^ 0xffffffff) >>> 0;
}

// ---- the firmware as the editor fetches it (sim/web/build.sh) ----------------------------
// Not the uf2 (a block is 512 bytes for 256 of flash): its runs of flash, each a
// gzipped file of its own, the images that come besides it (slot B's, the
// updater's) the same, and a small description (`packFirmware`'s `meta`):
//   {version, build, layout, slots: [{offset, length, crc}], slotSize, active (the slot it runs),
//    uf2: {familyId, flags}, parts: [{offset, length, file}],
//    images: {b, updater: {length, crc, file}}}
// so the editor fetches the description on Connect and only the part a slot's
// image is in when it updates a pedal (`remoteFirmware`); a download takes them
// all, made back into the uf2 byte for byte (`toUf2`), and the emulator all but
// the slot it doesn't run (it boots the same without).

const UF2_MAGIC = [0x0a324655, 0x9e5d5157], UF2_END = 0x0ab16f30;

// The uf2's runs of flash: [{offset, bytes}] (offsets from the flash's start),
// and its blocks' family and flags.
export function uf2Runs(uf2) {
  const dv = new DataView(uf2.buffer, uf2.byteOffset, uf2.byteLength);
  const runs = [];
  let familyId = 0, flags = 0, end = -1;
  for (let o = 0; o + 512 <= uf2.length; o += 512) {
    if (dv.getUint32(o, true) !== UF2_MAGIC[0] || dv.getUint32(o + 4, true) !== UF2_MAGIC[1]) continue;
    flags = dv.getUint32(o + 8, true); familyId = dv.getUint32(o + 28, true);
    const addr = dv.getUint32(o + 12, true) - FLASH_START, size = dv.getUint32(o + 16, true);
    const data = uf2.subarray(o + 32, o + 32 + size);
    if (addr === end) runs[runs.length - 1].chunks.push(data);
    else runs.push({ offset: addr, chunks: [data] });
    end = addr + size;
  }
  return {
    familyId, flags,
    runs: runs.map((r) => {
      const bytes = new Uint8Array(r.chunks.reduce((n, c) => n + c.length, 0));
      let at = 0;
      for (const c of r.chunks) { bytes.set(c, at); at += c.length; }
      return { offset: r.offset, bytes };
    }),
  };
}

// Runs of flash as a uf2 (256 bytes a block, numbered in order, as tools/mkimage.py writes it).
export function toUf2(runs, { familyId, flags }) {
  const blocks = runs.reduce((n, r) => n + Math.ceil(r.bytes.length / 256), 0);
  const out = new Uint8Array(blocks * 512);
  const dv = new DataView(out.buffer);
  let k = 0;
  for (const r of runs) {
    for (let p = 0; p < r.bytes.length; p += 256, k++) {
      const o = k * 512, size = Math.min(256, r.bytes.length - p);
      dv.setUint32(o, UF2_MAGIC[0], true); dv.setUint32(o + 4, UF2_MAGIC[1], true);
      dv.setUint32(o + 8, flags, true); dv.setUint32(o + 12, FLASH_START + r.offset + p, true);
      dv.setUint32(o + 16, size, true); dv.setUint32(o + 20, k, true);
      dv.setUint32(o + 24, blocks, true); dv.setUint32(o + 28, familyId, true);
      out.set(r.bytes.subarray(p, p + size), o + 32);
      dv.setUint32(o + 508, UF2_END, true);
    }
  }
  return out;
}

// The uf2 as the editor ships it: `meta` (without the parts' file names, which
// the build gives them) and each part's bytes.
// `extra` as readFirmware's; `images` their bytes, by name.
export function packFirmware(uf2, extra = {}) {
  const fw = readFirmware(uf2, extra);
  const { familyId, flags, runs } = uf2Runs(uf2);
  const images = {};
  for (const [name, bytes] of Object.entries(extra)) if (bytes) images[name] = new Uint8Array(bytes);
  return {
    meta: { version: fw.version, build: fw.build, layout: fw.layout, slots: fw.slots, slotSize: fw.slotSize,
            active: metaRecord(uf2Flash(uf2))?.active ?? 0,
            uf2: { familyId, flags },
            parts: runs.map((r) => ({ offset: r.offset, length: r.bytes.length })),
            images: Object.fromEntries(Object.entries(images).map(([k, b]) => [k, { length: b.length, crc: crc32(b) }])) },
    parts: runs.map((r) => r.bytes),
    images,
  };
}

// Bytes, gunzipped if they're gzip (a server may have done it already).
export async function gunzip(bytes) {
  if (bytes[0] !== 0x1f || bytes[1] !== 0x8b) return bytes;
  const s = new Blob([bytes]).stream().pipeThrough(new DecompressionStream('gzip'));
  return new Uint8Array(await new Response(s).arrayBuffer());
}

// The firmware from its description and `fetchPart(file)` (resolving to its bytes,
// as stored: gzipped or not): what readFirmware gives, but `image(slot)`,
// `uf2()` and `bootUf2()` resolve, fetching what they need (each part once); a
// slot's image is checked against its CRC.
export function remoteFirmware(meta, fetchPart) {
  const got = new Map();
  const part = (p) => {
    let q = got.get(p);
    if (!q) {
      q = Promise.resolve().then(() => fetchPart(p.file)).then(gunzip).then((b) => {
        if (b.length !== p.length) throw new Error(`firmware: ${p.file} is ${b.length} bytes, not ${p.length}`);
        return b;
      });
      q.catch(() => got.delete(p));        // (fetched again next time)
      got.set(p, q);
    }
    return q;
  };
  const holds = (p, s) => s && p.offset <= s.offset && s.offset + s.length <= p.offset + p.length;
  const asUf2 = async (parts) => {
    const bytes = await Promise.all(parts.map(part));
    return toUf2(parts.map((p, k) => ({ offset: p.offset, bytes: bytes[k] })), meta.uf2);
  };
  const besides = async (name) => {
    const d = meta.images?.[name];
    if (!d) return null;
    const img = (await part(d)).slice();
    if (crc32(img) !== d.crc) throw new Error('The firmware arrived damaged: try again.');
    return img;
  };
  const updater = meta.images?.updater;
  return {
    version: meta.version, build: meta.build, layout: meta.layout ?? 0, slots: meta.slots, meta,
    slotSize: meta.slotSize ?? V1_SLOT_LEN, updater: updater ? { length: updater.length, crc: updater.crc } : null,
    async image(slot) {
      const s = meta.slots[slot];
      if (!s?.length) return null;
      if (slot === 1 && meta.images?.b) return besides('b');
      const p = meta.parts.find((q) => holds(q, s));
      if (!p) throw new Error(`firmware: no part holds slot ${slot}`);
      const img = (await part(p)).slice(s.offset - p.offset, s.offset - p.offset + s.length);
      if (crc32(img) !== s.crc) throw new Error('The firmware arrived damaged: try again.');
      return img;
    },
    updaterImage: () => besides('updater'),
    // The whole uf2 (to flash by hand).
    uf2: () => asUf2(meta.parts),
    // What the emulator boots: the uf2 without the slot that isn't running.
    bootUf2: () => asUf2(meta.parts.filter((p) => !meta.slots.some((s, k) => k !== (meta.active ?? 0) && holds(p, s)))),
  };
}
