// The firmware an editor carries, read from the uf2 it boots the simulator
// with (the same image a pedal is flashed with): its build and version (the
// "ICAPBLD1" tag, csource/icap_build.c), and, for an update over SysEx
// (SYSEX-DFU.md), each slot's image as the pedal would run it from there.
//
//   const fw = readFirmware(uf2Bytes);
//   fw.build        '1a2b3c4d' (the id a pedal reports in INFO), or null
//   fw.version      '0.1.0'
//   fw.slots        [{offset, length, crc}] (A, B), or [] for an image without slots
//   fw.image(slot)  that slot's bytes (Uint8Array), to send as target 4
//   fw.uf2          the uf2 itself (for flashing the usual way)

const FLASH_START = 0x10000000;
export const FLASH_SPAN = 0x200000;          // what the image and its slots fit in (2 MB)
export const META_OFFSET = 0x1F0000;         // the slot record (src/icaptain/dfu/layout.nim)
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
      seq: u32(flash, o + 4), active: flash[o + 8], trial: !!(flash[o + 9] & 1),
      slots: [{ valid: !!flash[o + 10], length: u32(flash, o + 12), crc: u32(flash, o + 16) },
              { valid: !!flash[o + 11], length: u32(flash, o + 20), crc: u32(flash, o + 24) }],
    };
    if (!best || r.seq >= best.seq) best = r;
  }
  return best;
}

export const SLOT_OFFSETS = [0x010000, 0x100000];

export function readFirmware(uf2) {
  const flash = uf2Flash(uf2);
  const at = findTag(flash);
  const hex = (n) => n.toString(16).padStart(8, '0');
  const meta = metaRecord(flash);
  const slots = meta ? meta.slots.map((s, k) => ({ offset: SLOT_OFFSETS[k], length: s.valid ? s.length : 0, crc: s.crc })) : [];
  return {
    uf2,
    build: at >= 0 ? hex(u32(flash, at + 8)) : null,
    version: at >= 0 ? `${flash[at + 12]}.${flash[at + 13]}.${flash[at + 14]}` : '',
    slots,
    image(slot) {
      const s = slots[slot];
      return s && s.length ? flash.slice(s.offset, s.offset + s.length) : null;
    },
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
