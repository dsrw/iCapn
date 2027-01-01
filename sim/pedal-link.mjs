// The editor's side of the pedal's SysEx protocol (SYSEX.md): a client for a
// pedal, over any byte transport. The simulators (pedal-core.mjs, the
// emulator; host/host-core.mjs, the host engine) each have one as `core.link`;
// a real pedal gets one over Web MIDI, the iOS app's MIDI or a radio link, with
// the same API. Browser-safe, no dependencies.
//
//   const link = new PedalLink((bytes) => output.send(bytes));
//   input.onmidimessage = (m) => link.receive(m.data);   // whole messages; false if not ours
//
//   await link.readInfo()          who's there: unique ID, firmware, the rig it holds
//   await link.readBoard()         the board descriptor (board.json)
//   await link.subscribe(onEvent)  the stream: inputs, LEDs, MIDI both ways, pages, config changes
//   await link.setMode('editing')  inputs reported, not acted on ('playing': as ever)
//   await link.showScreen({ screen: 'control', kind: 'switch', index: 0 })   locked
//   await link.setPage(1)          to its second page (protocol 8; NAK 8: no such page)
//   await link.applyGroup('solo')  apply a group, as a step does (protocol 9; NAK 8: no such group)
//   await link.toggleGear('drive.on')   flip an on/off memory, as a step does (protocol 9)
//   await link.press(0); await link.release(0); link.turn(-2); link.push(true); link.move(0, 0.5)
//   await link.hold()              what holding the push does, at once (protocol 10)
//   await link.readSettings() / writeSettings({ brightness: 40 })
//   await link.upload({ program, config })
//   await link.savedRigs()         the rigs it keeps (protocol 14): {count, free, total, rigs: [{serial, name, id, ...}]}
//   await link.readSavedRig(serial)  one of them: {config, program}
//   await link.saveRig({ config, program }, { replace })   kept under its config's name: its serial
//   await link.deleteSavedRig(serial)
//   await link.makeRoom(below)     saved rigs moved up out of [.., below) for bigger firmware slots (protocol 15)
//   link.onTuner = (open) => ...   the pedal's tuner opened or closed (protocol 12; TUNER.md): unasked
//   link.close()                   done with it: nothing more sent, everything waiting stops
//
// Requests resolve with the pedal's answer; a NAK rejects with a PedalError.
// Replies are matched by sequence number, so requests may overlap.

export const SYSEX_ID = [0x7d, 0x49, 0x43];
export const CMD = {
  HELLO: 0x01, BEGIN: 0x10, DATA: 0x11, COMMIT: 0x12, ABORT: 0x13, CLEAR: 0x14, REBOOT: 0x15,
  READ: 0x16, SUBSCRIBE: 0x20, INPUT: 0x21, MODE: 0x22, SHOW: 0x23, SETTINGS_READ: 0x24,
  SETTINGS_WRITE: 0x25, SEND_MIDI: 0x26, MIRROR_TEST: 0x27, MIRROR_SUB: 0x28, PAGE: 0x29,
  DO: 0x2a, RIGS: 0x2b, ROOM: 0x2d, CALIBRATE: 0x2e,
  ACK: 0x40, INFO: 0x41, NAK: 0x42, DATA_OUT: 0x43, EVENT: 0x44, SETTINGS: 0x45, MIRROR: 0x46,
  RIG_LIST: 0x47, TUNER: 0x48,
};
// Targets (SYSEX.md). The firmware was 4 on the first flash layout; 6 is the
// second's (SYSEX-DFU.md), so neither firmware is ever written into the other's map.
export const TARGET_RULES = 1, TARGET_CONFIG = 2, TARGET_BOARD = 3, TARGET_SAVED_RIG = 5, TARGET_FIRMWARE = 6;
const CHUNK = 256;                   // DATA's bytes every protocol takes (protocol 7's INFO says more: 1024)
const TURN_BIAS = 8192;
const SCREENS = { release: 0, home: 1, setup: 2, controls: 3, control: 4, display: 5, system: 6, palette: 7, learn: 8 };
const KINDS = { switch: 1, encoder: 2, expression: 3, push: 4 };
// The pedal's own settings by number (src/icaptain/rig.nim), named by their system.json keys.
// 11 + 2j and 12 + 2j: jack j's calibration, its heel and toe readings in the ADC's counts
// (0..4095; protocol 18): `exp1_cal_min`, `exp1_cal_max`, ... (controls.json's `cal_min`, `cal_max`).
const SETTINGS = ['', 'brightness', 'min_brightness', 'max_brightness', 'show_battery',
  'battery_charging', 'radio_on', 'radio_id', 'thru_usb', 'thru_din', 'usb_role',
  'exp1_cal_min', 'exp1_cal_max', 'exp2_cal_min', 'exp2_cal_max',
  'exp3_cal_min', 'exp3_cal_max', 'exp4_cal_min', 'exp4_cal_max'];
const BOOL_SETTINGS = new Set(['show_battery', 'battery_charging', 'radio_on', 'thru_usb', 'thru_din', 'usb_role']);
const ERRORS = ['', 'malformed frame', 'CRC mismatch', 'out of order', 'too large', 'no upload',
  'invalid', 'could not store', 'unknown target', 'short', 'garbled on the way', 'busy in its menus',
  'no room for another rig', 'no room for the firmware', 'its bootloader is too old', 'not this layout'];
export const SE_ORDER = 3;           // NAK: DATA at the wrong offset; its value is the one the pedal wants
export const SE_CHECK = 10;          // NAK: the frame's check didn't match; send it again
export const SE_BUSY = 11;           // NAK: someone's using its menus; send the upload again once they're done
export const SE_FULL = 12;           // NAK: no room for another saved rig (protocol 11)
export const SE_ROOM = 13;           // NAK: no room for the slots the firmware wants, its saved rigs moved (protocol 15)
export const SE_BOOT = 14;           // NAK: its bootloader can't move the slots (one from before protocol 15)
export const SE_LAYOUT = 15;         // NAK: the firmware it runs wouldn't fit the slots asked for
const LOST = "The pedal didn't get that. Check the cable.";
const CLOSED = 'The connection to the pedal was closed.';
// What a request (or DATA) waiting on a link that's closed fails with.
const closedError = () => Object.assign(new Error(CLOSED), { lost: true, closed: true });

// ---- encodings ----------------------------------------------------------------
let crcTable = null;
export function crc32(bytes) {
  if (!crcTable) {
    crcTable = new Uint32Array(256);
    for (let n = 0; n < 256; n++) {
      let c = n;
      for (let k = 0; k < 8; k++) c = c & 1 ? 0xedb88320 ^ (c >>> 1) : c >>> 1;
      crcTable[n] = c >>> 0;
    }
  }
  let c = 0xffffffff;
  for (const b of bytes) c = crcTable[(c ^ b) & 0xff] ^ (c >>> 8);
  return (c ^ 0xffffffff) >>> 0;
}
export const num = (v, groups) => Array.from({ length: groups }, (_, k) => Math.floor(v / 2 ** (7 * k)) & 0x7f);
export const getNum = (b, at, groups) => {
  let v = 0;
  for (let k = 0; k < groups; k++) v += (b[at + k] & 0x7f) * 2 ** (7 * k);
  return v;
};
export function pack7(bytes) {
  const out = [];
  for (let i = 0; i < bytes.length; i += 7) {
    const n = Math.min(7, bytes.length - i);
    let hi = 0;
    for (let k = 0; k < n; k++) if (bytes[i + k] & 0x80) hi |= 1 << k;
    out.push(hi);
    for (let k = 0; k < n; k++) out.push(bytes[i + k] & 0x7f);
  }
  return out;
}
export function unpack7(data) {
  const out = [];
  for (let i = 0; i < data.length;) {
    const hi = data[i], n = Math.min(7, data.length - i - 1);
    for (let k = 0; k < n; k++) out.push(data[i + 1 + k] | (hi & (1 << k) ? 0x80 : 0));
    i += 1 + n;
  }
  return out;
}
// A frame: F0 7D 49 43 cmd seq body... check F7. The check is the CRC-32 of
// cmd, seq and body (5 7-bit groups): every frame, both ways (SYSEX.md, v4).
export const frame = (cmd, seq, body = []) => {
  const inner = [cmd & 0x7f, seq & 0x7f, ...body.map((b) => b & 0x7f)];
  return [0xf0, ...SYSEX_ID, ...inner, ...num(crc32(inner), 5), 0xf7];
};
export const isOurs = (m) => m.length >= 6 && m[0] === 0xf0 && m[1] === SYSEX_ID[0] &&
  m[2] === SYSEX_ID[1] && m[3] === SYSEX_ID[2];
// One of ours, whole: {cmd, seq, body}; null if it was garbled on the way.
export function parseFrame(m) {
  if (!isOurs(m) || m.length < 12 || m[m.length - 1] !== 0xf7) return null;
  const at = m.length - 6;
  for (let k = 1; k < m.length - 1; k++) if (m[k] & 0x80) return null;
  const inner = Array.from(m.slice(4, at));
  if (getNum(m, at, 5) !== crc32(inner)) return null;
  return { cmd: inner[0], seq: inner[1], body: inner.slice(2) };
}

// The frames that upload `item` (bytes) to `target`: BEGIN, DATA... (`size`
// bytes each), COMMIT, numbered from `seq`.
export function uploadFrames(target, item, seq = 0, size = CHUNK) {
  const out = [frame(CMD.BEGIN, seq, [target, ...num(item.length, 5), ...num(crc32(item), 5)])];
  for (let off = 0; off < item.length; off += size) {
    const chunk = item.subarray ? item.subarray(off, off + size) : item.slice(off, off + size);
    out.push(frame(CMD.DATA, ++seq, [...num(off, 3), ...pack7(chunk)]));
  }
  out.push(frame(CMD.COMMIT, ++seq));
  return out;
}

const hex = (n, w) => n.toString(16).padStart(w, '0');
const ascii = (b) => String.fromCharCode(...b);
const idBytes = (s) => [...String(s)].map((c) => c.charCodeAt(0) & 0x7f);

// INFO's body (SYSEX.md "Who's there"). A pedal on an older protocol (4: no
// build id, the rig's id at 51) still says who it is, and `firmware.build` is
// null: the editor can't work with it until it's updated. Before protocol 7
// there's no window (the rig's id at 57): DATA goes one frame at a time.
// Since protocol 15 it says where its slots are (SYSEX-DFU.md, "Growing the
// slots"): the bootloader's version, slot B's place, slot A's size, the
// lowest the saved rigs may use and the lowest they do (the rig's id at 84).
// A firmware's BEGIN body (target 6, SYSEX-DFU.md): its length and CRC as sent;
// from protocol 15 also the slot size it's built for, and whether it's deflated
// (then the image's length and CRC, and a segment's bytes).
export function firmwareBegin({ length, crc, slotSize = 0, deflated = false, rawLength = 0, rawCrc = 0, segment = 0 }, protocol = 15) {
  const b = [TARGET_FIRMWARE, ...num(length, 5), ...num(crc, 5)];
  if (protocol >= 15) b.push(...num(slotSize, 5), deflated ? 1 : 0, ...num(rawLength, 5), ...num(rawCrc, 5), segment >> 10);
  return b;
}

// A firmware deflated as the pedal inflates it (SYSEX-DFU.md): each `segment`
// bytes of it a raw deflate stream of its own, after its length (2 bytes, low
// first). The browser's CompressionStream does it; null where there's none.
export async function deflateSegments(bytes, segment = 8192) {
  if (typeof CompressionStream === 'undefined') return null;
  try { new CompressionStream('deflate-raw'); } catch { return null; }
  const parts = [];
  for (let at = 0; at < bytes.length; at += segment) {
    const s = new Blob([bytes.subarray(at, Math.min(bytes.length, at + segment))]).stream()
      .pipeThrough(new CompressionStream('deflate-raw'));
    const z = new Uint8Array(await new Response(s).arrayBuffer());
    parts.push(Uint8Array.of(z.length & 0xff, z.length >> 8), z);
  }
  const out = new Uint8Array(parts.reduce((n, p) => n + p.length, 0));
  let o = 0;
  for (const p of parts) { out.set(p, o); o += p.length; }
  return out;
}

export function decodeInfo(b) {
  const v5 = b[0] >= 5, v7 = b[0] >= 7, v15 = b[0] >= 15;
  const rid = v15 ? 84 : v7 ? 58 : v5 ? 57 : 51, ridLen = b[rid];
  const ff = v5 ? b[56] : 0;
  const V1 = 0xa0000;
  const flash = v15 ? { bootVersion: b[58], b: { at: getNum(b, 59, 5), size: getNum(b, 64, 5) }, aSize: getNum(b, 69, 5),
                        floor: getNum(b, 74, 5), rigsLowest: getNum(b, 79, 5) }
    : { bootVersion: ff & 1 ? 1 : 0, b: { at: 0x10000 + V1, size: V1 }, aSize: V1, floor: 0x150000, rigsLowest: 0 };
  return {
    protocol: b[0],
    chunk: getNum(b, 1, 2) || CHUNK,   // the most bytes a DATA may carry
    window: v7 ? Math.max(1, b[57]) : 1,   // DATA frames that may be sent ahead of their ACKs
    rulesMax: getNum(b, 3, 3), configMax: getNum(b, 6, 3),
    rules: { length: getNum(b, 9, 3), crc: getNum(b, 12, 5) },
    config: { length: getNum(b, 17, 3), crc: getNum(b, 20, 5) },
    uniqueId: unpack7(b.slice(25, 35)).map((x) => hex(x, 2)).join(''),
    firmware: {
      version: `${b[35]}.${b[36]}.${b[37]}`, name: ascii(b.slice(rid + 1 + ridLen)),
      build: v5 ? hex(getNum(b, 51, 5), 8) : null,      // '00000000': not a firmware image (the host engine)
      canUpdate: !!(ff & 1), trial: !!(ff & 2), slot: (ff >> 2) & 1,
      foreign: !!(ff & 8),             // another chip's firmware (the ESP32-S3's): its build isn't the editor's to compare
      // The flash map its slots are in (SYSEX-DFU.md): 2 since protocol 11 (bit 4), 1 before; 0 if it can't update.
      layout: ff & 16 ? 2 : ff & 1 ? 1 : 0,
      updater: !!(ff & 64),            // the updater (protocol 15): it takes a firmware into slot B, nothing else
      ...flash,
    },
    // It keeps rigs (protocol 11): RIGS, target 5; as this speaks to it since
    // protocol 14 (by serial, deflated); an older one's are left alone.
    savedRigs: !!(ff & 32) && b[0] >= 14,
    programFormat: b[38],
    mode: b[39] ? 'editing' : 'playing',
    subscribed: !!(b[40] & 1), locked: !!(b[40] & 2),
    busy: !!(b[40] & 8),               // its menus in use: an upload waits (SE_BUSY)
    rulesBroken: !!(b[40] & 16),       // advanced controls with no program that fits ("connect the editor")
    rig: { id: ascii(b.slice(rid + 1, rid + 1 + ridLen)), version: hex(getNum(b, 46, 5), 8),
           fingerprint: hex(getNum(b, 41, 5), 8), edited: !!(b[40] & 4) },
  };
}

const ROUTES = [[1, 'usb'], [2, 'radio'], [4, 'din']];
const LENS = { 1: 3, 2: 3, 3: 2, 4: 3, 5: 6, 6: 5, 7: 3, 8: 7, 9: 3, 10: 3, 11: 6, 12: 2, 13: 2, 14: 2, 15: 8 };
const STATE_BIAS = 1 << 20;

// An EVENT frame's body -> events (SYSEX.md "The stream").
export function decodeEvents(b) {
  const out = [];
  for (let i = 0; i < b.length;) {
    const k = b[i], n = LENS[k];
    if (!n || i + n > b.length) break;
    const driven = (f) => !!(f & 2);
    switch (k) {
      case 1: out.push({ type: 'switch', index: b[i + 1], down: !!(b[i + 2] & 1), driven: driven(b[i + 2]) }); break;
      case 2: out.push({ type: 'turn', steps: b[i + 1] - 64, driven: driven(b[i + 2]) }); break;
      case 3: out.push({ type: 'push', down: !!(b[i + 1] & 1), driven: driven(b[i + 1]) }); break;
      case 4: out.push({ type: 'jack', index: b[i + 1], position: b[i + 2] }); break;
      case 5: out.push({ type: 'led', index: b[i + 1], color: '#' + hex(getNum(b, i + 2, 4), 6) }); break;
      case 6: {
        const route = b[i + 1], status = b[i + 2] | 0x80, hi = status & 0xf0;
        const bytes = hi === 0xc0 || hi === 0xd0 ? [status, b[i + 3]] : [status, b[i + 3], b[i + 4]];
        out.push({ type: 'midi', dir: route & 8 ? 'out' : 'in',
                   ports: ROUTES.filter(([bit]) => route & bit).map(([, name]) => name), bytes });
        break;
      }
      case 7: { const p = getNum(b, i + 1, 2); out.push({ type: 'page', page: p === 0x3fff ? null : p }); break; }
      case 8: out.push({ type: 'config', rig: !!(b[i + 1] & 1), settings: !!(b[i + 1] & 2),
                         fingerprint: hex(getNum(b, i + 2, 5), 8) }); break;
      case 9: out.push({ type: 'dropped', count: getNum(b, i + 1, 2) }); break;
      case 10: out.push(b[i + 1] === 0x7f ? { type: 'knobEdit', switch: null }
                                          : { type: 'knobEdit', switch: b[i + 1], knob: b[i + 2] }); break;
      case 11: out.push({ type: 'state', index: getNum(b, i + 1, 2), value: getNum(b, i + 3, 3) - STATE_BIAS }); break;
      case 12: out.push({ type: 'backlight', value: b[i + 1] }); break;
      case 13: out.push({ type: 'screen', home: b[i + 1] === 0, value: b[i + 1] }); break;
      case 14: out.push({ type: 'pads', value: b[i + 1] }); break;
      case 15: out.push({ type: 'calibrating', index: b[i + 1], reading: getNum(b, i + 2, 2),
                          lowest: getNum(b, i + 4, 2), highest: getNum(b, i + 6, 2) }); break;
    }
    i += n;
  }
  return out;
}

// A saved rig's bytes (its *bundle*): the config's length (4 bytes, LE), the
// config's blob, the program.
export function joinRig(config, program = []) {
  const out = new Uint8Array(4 + config.length + program.length);
  new DataView(out.buffer).setUint32(0, config.length, true);
  out.set(config, 4);
  out.set(program, 4 + config.length);
  return out;
}
export function splitRig(bytes) {
  const n = bytes.length >= 4 ? new DataView(bytes.buffer, bytes.byteOffset).getUint32(0, true) : 0;
  if (n < 1 || 4 + n > bytes.length) throw new Error('not a saved rig');
  return { config: bytes.slice(4, 4 + n), program: bytes.slice(4 + n) };
}

// A saved rig goes to and comes from the pedal deflated (raw deflate, RFC 1951:
// protocol 14), as it keeps it.
async function throughStream(bytes, stream) {
  const out = new Response(new Blob([bytes]).stream().pipeThrough(stream));
  return new Uint8Array(await out.arrayBuffer());
}
export const deflateRaw = (bytes) => throughStream(bytes, new CompressionStream('deflate-raw'));
export const inflateRaw = (bytes) => throughStream(bytes, new DecompressionStream('deflate-raw'));

export class PedalError extends Error {
  constructor(code, value) {
    super(`the pedal refused: ${ERRORS[code] ?? 'error ' + code}${value ? ` (${value})` : ''}`);
    this.code = code;
    this.value = value;
  }
}

export class PedalLink {
  // `send(bytes)`: write bytes to the pedal. `timeoutMs`: how long a request
  // waits for its answer (0: for ever; the simulators', whose clocks the
  // caller runs).
  // `tries`: how many times a request is sent before it fails (its answer
  // lost, or the pedal saying it came garbled: NAK 10), with the same seq, so
  // the pedal answers a resent command again rather than doing it twice.
  constructor(send, { timeoutMs = 2000, tries = 4 } = {}) {
    this._send = send;
    this.timeoutMs = timeoutMs;
    this.tries = tries;
    this.garbled = 0;             // frames from the pedal that came garbled (dropped)
    this._seq = 0;
    this._waiting = new Map();    // seq -> [{resolve, reject, timer}] (oldest first)
    this._eventSeq = -1;
    this._keepAlive = null;
    this._closed = false;
    this._sending = new Set();    // sendData's in progress: each one's end(err)
    this.onEvent = null;
    this.onMirror = null;         // MIRROR_TEST's MIRROR frames (seq 0, MIRROR.md): (body, frame) => {}
    this.onMirrorStream = null;   // the mirror's stream (MIRROR.md): ({epoch, offset, data}) => {}
    this.chunk = CHUNK;           // DATA's size for upload(): the last INFO's (readInfo)
  }

  // Waiting for answers, or subscribed: the transport should be read.
  get busy() { return this._waiting.size > 0 || !!this.onEvent || !!this.onMirror || !!this.onMirrorStream; }

  // Done with this link (its pedal unplugged, let go, or found again over
  // another): nothing more is sent through it, and what's waiting stops at
  // once (requests and sendData fail, `closed` and `lost` set) rather than
  // carrying on sending again and timing out by itself. The link owns every
  // timer it starts; this stops them all.
  close() {
    if (this._closed) return;
    this._closed = true;
    clearInterval(this._keepAlive);
    this._keepAlive = null;
    this.onEvent = this.onMirror = this.onMirrorStream = null;
    for (const end of [...this._sending]) end(closedError());
    const waiting = [...this._waiting.values()].flat();
    this._waiting.clear();
    for (const w of waiting) { clearTimeout(w.timer); w.reject(closedError()); }
  }

  _out(bytes) { if (!this._closed) this._send(bytes); }

  // A whole message from the pedal. True if it was ours (taken), else false.
  receive(msg) {
    if (!isOurs(msg)) return false;
    const f = parseFrame(msg);
    if (!f) {
      // Garbled on the way: an answer is as good as lost (asked again); a
      // stream frame's events are missed, which the listener hears as a gap.
      this.garbled++;
      if (msg[4] === CMD.EVENT && this.onEvent) this.onEvent({ type: 'gap', missed: 1, garbled: true });
      if (msg[4] === CMD.MIRROR && msg[5] !== 0) this.onMirrorStream?.({ garbled: true });
      return true;
    }
    const { cmd, seq, body } = f;
    if (cmd === CMD.MIRROR) {
      if (seq === 0) this.onMirror?.(body, msg);
      else this.onMirrorStream?.({ epoch: seq, offset: getNum(body, 0, 5), data: body.slice(5) });
      return true;
    }
    if (cmd === CMD.TUNER) {             // unasked (seq 0): never an answer
      this.onTuner?.(body[0] === 1);
      return true;
    }
    if (cmd === CMD.EVENT) {
      if (this.onEvent) {
        if (this._eventSeq >= 0 && seq !== ((this._eventSeq + 1) & 0x7f))
          this.onEvent({ type: 'gap', missed: (seq - this._eventSeq - 1) & 0x7f });
        for (const e of decodeEvents(body)) {
          if (e.type === 'calibrating') this.calibrating = e;   // (the latest: `calibrate`)
          this.onEvent(e);
        }
      }
      this._eventSeq = seq;
      return true;
    }
    const q = this._waiting.get(seq);
    if (!q) return true;
    const w = q.shift();
    if (!q.length) this._waiting.delete(seq);
    clearTimeout(w.timer);
    w.resolve({ cmd, seq, body });
    return true;
  }

  _nextSeq() { const s = this._seq; this._seq = (this._seq + 1) & 0x7f; return s; }
  // Wait for seq's answer with `fn` (no timer); the returned function stops waiting.
  _expect(seq, fn) {
    const w = { resolve: fn, reject() {}, timer: null };
    if (!this._waiting.has(seq)) this._waiting.set(seq, []);
    this._waiting.get(seq).push(w);
    return () => {
      const q = this._waiting.get(seq);
      const i = q ? q.indexOf(w) : -1;
      if (i >= 0) { q.splice(i, 1); if (!q.length) this._waiting.delete(seq); }
    };
  }
  _await(seq) {
    return new Promise((resolve, reject) => {
      if (this._closed) return reject(closedError());
      const w = { resolve, reject, timer: null };
      if (!this._waiting.has(seq)) this._waiting.set(seq, []);
      this._waiting.get(seq).push(w);
      if (this.timeoutMs) {
        w.timer = setTimeout(() => {
          const q = this._waiting.get(seq);
          if (q) { q.splice(q.indexOf(w), 1); if (!q.length) this._waiting.delete(seq); }
          reject(new Error('the pedal did not answer'));
        }, this.timeoutMs);
      }
    });
  }
  // One request, its answer ({cmd, seq, body}). Sent again, as it was, when
  // its answer doesn't come or the pedal says it came garbled; after `tries`,
  // it fails with `lost` set.
  async request(cmd, body = []) {
    const seq = this._nextSeq();
    const bytes = frame(cmd, seq, body);
    for (let k = 1; ; k++) {
      const p = this._await(seq);
      this._out(bytes);
      let r;
      try { r = await p; } catch (e) {
        if (e.closed) throw e;
        if (k >= this.tries) { const err = new Error(LOST); err.lost = true; throw err; }
        continue;
      }
      if (r.cmd === CMD.NAK && r.body[0] === SE_CHECK) {
        if (k >= this.tries) { const err = new Error(LOST); err.lost = true; throw err; }
        continue;
      }
      return r;
    }
  }
  // A request answered by ACK: its value (a NAK rejects).
  async command(cmd, body = []) {
    const r = await this.request(cmd, body);
    if (r.cmd === CMD.NAK) throw new PedalError(r.body[0], getNum(r.body, 1, 5));
    return getNum(r.body, 1, 5);
  }

  // ---- who's there ------------------------------------------------------------
  async readInfo() {
    const info = decodeInfo((await this.request(CMD.HELLO)).body);
    this.chunk = info.chunk;
    return info;
  }

  async read(target, rest = []) {
    const out = [];
    for (;;) {
      const r = await this.request(CMD.READ, [target, ...num(out.length, 3), ...rest]);
      if (r.cmd === CMD.NAK) throw new PedalError(r.body[0], getNum(r.body, 1, 5));
      const chunk = unpack7(r.body.slice(6));
      if (!chunk.length) return Uint8Array.from(out);
      out.push(...chunk);
    }
  }
  async readBoard() { return JSON.parse(new TextDecoder().decode(await this.read(TARGET_BOARD))); }

  // ---- saved rigs (protocol 14; SYSEX.md, "Saved rigs") ------------------------
  // The rigs it keeps, one of each name: {count, free and total (bytes of its
  // store), rigs: [{serial, name, id, fingerprint, version ('xxxxxxxx'), edited,
  // length (as kept: deflated)}]}, by name. A serial names one rig for good:
  // saved again, a rig gets a new one.
  async savedRigs() {
    const rigs = [];
    let count = 0, free = 0, total = 0;
    for (let from = 1; from;) {
      const r = await this.request(CMD.RIGS, num(from, 5));
      if (r.cmd === CMD.NAK) throw new PedalError(r.body[0], getNum(r.body, 1, 5));
      const b = r.body;
      count = getNum(b, 0, 2); free = getNum(b, 2, 5); total = getNum(b, 7, 5); from = getNum(b, 12, 5);
      for (let i = 17; i < b.length;) {
        const e = { serial: getNum(b, i, 5), fingerprint: hex(getNum(b, i + 5, 5), 8), version: hex(getNum(b, i + 10, 5), 8),
                    edited: b[i + 15] === 1, length: getNum(b, i + 16, 3) };
        i += 19;
        const texts = [];
        for (let t = 0; t < 2; t++) {
          const n = b[i], packed = n + Math.ceil(n / 7);
          texts.push(new TextDecoder().decode(Uint8Array.from(unpack7(b.slice(i + 1, i + 1 + packed)))));
          i += 1 + packed;
        }
        [e.name, e.id] = texts;
        rigs.push(e);
      }
    }
    rigs.sort((x, y) => x.name.localeCompare(y.name) || x.serial - y.serial);   // (by name, as its menu lists them)
    return { count, free, total, rigs };
  }
  // One: {config (its blob, bytes), program (bytes; empty: none)}.
  async readSavedRig(serial) {
    return splitRig(await inflateRaw(await this.read(TARGET_SAVED_RIG, num(serial, 5))));
  }
  // Kept on the pedal under its config's name (a saved rig of that name is
  // replaced once it's in); `replace`: the rig it may delete first when there's
  // no room for both. Its serial.
  async saveRig({ config, program = new Uint8Array(0) }, { replace = 0 } = {}) {
    const bytes = await deflateRaw(joinRig(config, program));
    const crc = crc32(bytes);
    await this.command(CMD.BEGIN, [TARGET_SAVED_RIG, ...num(bytes.length, 5), ...num(crc, 5),
                                   ...num(replace > 0 ? replace : 0, 5)]);
    await this.sendData(bytes, { chunk: this.chunk });
    return this.command(CMD.COMMIT);
  }
  deleteSavedRig(serial) { return this.command(CMD.CLEAR, [TARGET_SAVED_RIG, ...num(serial, 5)]); }

  // Saved rigs moved up, out of flash below `below`, a few at a time (ROOM,
  // protocol 15: SYSEX-DFU.md); then it never puts one there again. Resolves
  // when none is left there; a NAK 13 (no room above for them all) rejects
  // with nothing moved. `onStep(left)` after each go.
  async makeRoom(below, onStep = null) {
    for (;;) {
      const left = await this.command(CMD.ROOM, num(below, 5));
      onStep?.(left);
      if (!left) return;
    }
  }
  readConfig() { return this.read(TARGET_CONFIG); }
  readRules() { return this.read(TARGET_RULES); }

  // ---- the stream ---------------------------------------------------------------
  // `onEvent(e)` gets each event: {type: 'switch', index, down, driven},
  // {type: 'turn', steps, driven}, {type: 'push', down, driven}, {type: 'jack',
  // index, position (0..127)}, {type: 'led', index, color '#rrggbb'}, {type:
  // 'midi', dir 'in'|'out', ports ['usb', 'radio', 'din'], bytes}, {type:
  // 'page', page (null: none)}, {type: 'config', rig, settings, fingerprint},
  // {type: 'knobEdit', switch (0-based; null: not editing), knob},
  // {type: 'state', index (the program's memory, by number), value} (gear on
  // or off, an option by number, a knob: the program's memories by number;
  // the program that was uploaded names them), {type: 'backlight', value (%)},
  // {type: 'screen', home, value (0 home, 1 elsewhere)} (protocol 10),
  // {type: 'pads', value (the rig's controllers, CONTROLLERS.md: 0 none
  // played, else 1 plus 1 while Akai's answer, plus 2 while Arturia's; 1 and 2
  // as protocol 16's: not answering, an MPK answering)} (protocol 16, 17),
  // {type: 'dropped', count}, {type: 'gap', missed}. The first frame has every
  // LED, jack and the page as they are.
  // `leaseS`: the pedal drops the subscription (and goes back to playing,
  // unlocked) this long after the last frame it hears from us; the link sends
  // a HELLO every leaseS/3 to keep it (0: no lease, as for the simulators).
  async subscribe(onEvent, { leaseS = 0 } = {}) {
    this.onEvent = onEvent;
    this._eventSeq = -1;
    await this.command(CMD.SUBSCRIBE, [1, ...num(leaseS, 2)]);
    clearInterval(this._keepAlive);
    if (leaseS > 0) this._keepAlive = setInterval(() => this.request(CMD.HELLO).catch(() => {}), leaseS * 1000 / 3);
  }
  async unsubscribe() {
    clearInterval(this._keepAlive);
    this._keepAlive = null;
    try { await this.command(CMD.SUBSCRIBE, [0, 0, 0]); } finally { this.onEvent = null; }
  }

  // ---- driving --------------------------------------------------------------------
  _input(kind, index, value) { return this.command(CMD.INPUT, [kind, index, ...num(value, 2)]); }
  press(i) { return this._input(1, i, 1); }
  release(i) { return this._input(1, i, 0); }
  turn(steps) { return this._input(2, 0, TURN_BIAS + Math.max(-TURN_BIAS, Math.min(TURN_BIAS - 1, steps))); }
  push(down) { return this._input(3, 0, down ? 1 : 0); }
  // What holding the push does, at once: home opens setup, elsewhere it goes
  // back (protocol 10; an older pedal NAKs it).
  hold() { return this._input(5, 0, 0); }
  // Jack j to `position`, 0..1 (heel..toe, as the rig reads it: after its calibration),
  // until the real pedal moves.
  move(j, position) { return this._input(4, j, Math.round(Math.max(0, Math.min(1, position)) * 127)); }
  // Calibrating jack j (0-based; protocol 18): while on, the stream has {type:
  // 'calibrating', index, reading, lowest, highest} (the ADC's counts, 0..4095);
  // writeSettings({exp1_cal_min, exp1_cal_max}) keeps a heel and toe.
  calibrate(j, on = true) {
    this.calibrating = null;           // (the stream's latest reading of it, from the next frame)
    return this.command(CMD.CALIBRATE, [j, on ? 1 : 0]);
  }

  setMode(mode) { return this.command(CMD.MODE, [mode === 'editing' ? 1 : 0]); }

  // To page k (0-based), as the editor's page tabs do (protocol 8). Rejects
  // (NAK 8) for a page the rig doesn't have, or a rig with one page.
  setPage(k) { return this.command(CMD.PAGE, num(k, 2)); }
  // DO (protocol 9): what 0 applies a group, 1 flips an on/off memory; by id.
  applyGroup(id) { return this.command(CMD.DO, [0, ...idBytes(id)]); }
  toggleGear(memory) { return this.command(CMD.DO, [1, ...idBytes(memory)]); }

  // Show a screen and lock the pedal to it: screen 'home', 'setup', 'controls'
  // (the list), 'control' (with kind 'switch', 'encoder', 'push' or
  // 'expression', and index from 0), 'display', 'system', 'palette', or
  // 'learn' (MIDI learn: index the entry in the pedal's list, kind 'sent'
  // once it's sent).
  showScreen({ screen, kind = 'switch', index = 0 }) {
    if (!(screen in SCREENS)) throw new Error(`no screen '${screen}'`);
    const k = screen === 'control' ? KINDS[kind] ?? 0 : screen === 'learn' && kind === 'sent' ? 1 : 0;
    return this.command(CMD.SHOW, [SCREENS[screen], k, index]);
  }
  // Unlock: home, or (stay) on the screen that's up, so the menus carry on.
  releaseScreen(stay = false) { return this.command(CMD.SHOW, [0, stay ? 1 : 0, 0]); }

  // MIDI learn: the pedal sends these, as the rig's gear would. `msgs` are
  // raw messages ([status, data1, data2?]: 0x8n..0xCn), `output` 'usb',
  // 'din' or 'both'. Up to four.
  sendMidi(msgs, output = 'both') {
    const body = [{ both: 0, usb: 1, din: 2 }[output] ?? 0];
    for (const m of msgs.slice(0, 4)) {
      const kind = { 0xB: 1, 0xC: 2, 0x9: 3, 0x8: 4 }[m[0] >> 4];
      if (!kind) throw new Error('not a message MIDI learn sends');
      body.push(kind, (m[0] & 0x0F) + 1, m[1] & 0x7F, (m[2] ?? 0) & 0x7F);
    }
    return this.command(CMD.SEND_MIDI, body);
  }

  // MIRROR_TEST (MIRROR.md): the pedal streams `bytes` of a test pattern back
  // in MIRROR frames `frameBytes` long (on the wire), at most `perPass` a pass
  // of its loop, only as fast as USB takes them without waiting. 0: stop one.
  mirrorTest(bytes, frameBytes = 96, perPass = 4) {
    return this.command(CMD.MIRROR_TEST, [...num(bytes, 5), ...num(frameBytes, 2), perPass & 0x7f]);
  }

  // The mirror's stream (MIRROR.md): the pedal sends its core1's record stream
  // in MIRROR frames (`onMirrorStream`) while on, for `leaseS` after the last
  // frame it hears from us (0: no lease). On again keeps the stream going (a
  // lease renewed); `over`: a new stream from its start (a mirror that lost
  // its place). A new stream has a new epoch (the frames' seq) and starts at offset 0.
  mirrorSub(on = true, leaseS = 0, over = false) {
    return this.command(CMD.MIRROR_SUB, [on ? (over ? 2 : 1) : 0, ...num(leaseS, 2)]);
  }

  // ---- the pedal's own settings (system.json's keys) ----------------------------
  async readSettings() {
    const r = await this.request(CMD.SETTINGS_READ);
    const out = {};
    for (let i = 0; i + 3 <= r.body.length; i += 3) {
      const key = SETTINGS[r.body[i]], v = getNum(r.body, i + 1, 2);
      if (key) out[key] = BOOL_SETTINGS.has(key) ? !!v : v;
    }
    return out;
  }
  writeSettings(settings) {
    const body = [];
    for (const [key, v] of Object.entries(settings)) {
      const k = SETTINGS.indexOf(key);
      if (k <= 0) throw new Error(`no setting '${key}'`);
      body.push(k, ...num(typeof v === 'boolean' ? +v : v, 2));
    }
    return this.command(CMD.SETTINGS_WRITE, body);
  }

  // ---- uploads ----------------------------------------------------------------------
  // An upload's DATA, after its BEGIN was ACKed (SYSEX.md, "An upload"): `bytes`
  // in frames of `chunk` bytes, up to `window` of them sent ahead of their ACKs
  // (INFO's; a pedal before protocol 7 says 256 and takes one at a time). Each
  // ACK says how much the pedal has, in order. A frame lost or garbled either
  // way (no answer in `timeoutMs`, a NAK 10, or a NAK 3 for the ones after it)
  // goes back to the first the pedal hasn't got and sends from there again
  // (go-back-N); the pedal ACKs again what it already has, and never takes
  // anything twice or out of order. After `tries` goes with no progress, it
  // fails as lost; a NAK of another kind fails it with a PedalError.
  // `onProgress(has, total)` on every step. Resolves {frames, resent, acks}:
  // DATA frames sent, how many of them again, and the ACKs that moved it on.
  // close() ends it at once (failed, `closed`).
  sendData(bytes, { chunk = CHUNK, window = 1, onProgress = null, tries = this.tries, timeoutMs = this.timeoutMs } = {}) {
    const total = bytes.length;
    return new Promise((resolve, reject) => {
      let has = 0, next = 0, stuck = 0, frames = 0, resent = 0, sentTo = 0, done = false, timer = null;
      const acks = [];
      const flight = new Map();          // seq -> stop waiting for it
      const end = (err) => {
        if (done) return;
        done = true;
        this._sending.delete(end);
        clearTimeout(timer);
        for (const stop of flight.values()) stop();
        flight.clear();
        if (err) reject(err); else resolve({ frames, resent, acks });
      };
      const arm = () => {
        clearTimeout(timer);
        if (timeoutMs && flight.size) timer = setTimeout(() => back(), timeoutMs);
      };
      // Back to where the pedal is: what's in flight is forgotten (its answers
      // come to nothing), and it's all sent again from there.
      const back = () => {
        if (done) return;
        if (++stuck >= tries) { const err = new Error(LOST); err.lost = true; return end(err); }
        for (const stop of flight.values()) stop();
        flight.clear();
        next = has;
        send();
      };
      const answer = (seq, f) => {
        if (done || !flight.has(seq)) return;
        flight.delete(seq);
        const v = getNum(f.body, 1, 5);
        if (f.cmd === CMD.ACK) {
          if (v > has) { has = Math.min(v, total); stuck = 0; acks.push(f); onProgress?.(has, total); }
          if (has >= total) return end();
          send();
        } else if (f.cmd === CMD.NAK && f.body[0] === SE_ORDER) {
          if (v > has && v <= total) { has = v; stuck = 0; onProgress?.(has, total); }   // (its ACKs lost)
          back();
        } else if (f.cmd === CMD.NAK && f.body[0] === SE_CHECK) back();
        else end(new PedalError(f.body[0], v));
      };
      const send = () => {
        while (!done && flight.size < window && next < total) {
          const off = next, n = Math.min(chunk, total - off);
          const seq = this._nextSeq();
          flight.set(seq, this._expect(seq, (f) => answer(seq, f)));
          frames++;
          if (off < sentTo) resent++;
          next = off + n;
          sentTo = Math.max(sentTo, next);
          this._out(frame(CMD.DATA, seq, [...num(off, 3), ...pack7(bytes.subarray(off, off + n))]));
        }
        arm();
      };
      if (this._closed) return end(closedError());
      if (!total) return end();
      this._sending.add(end);
      send();
    });
  }

  // The config, then the program (Uint8Arrays; either may be left out), sent
  // at once (the simulators' MIDI-in rings pace them); resolves to {ok, busy,
  // replies} once every frame is answered, ok false if any was refused (a NAK),
  // busy if that was because someone's using its menus (send it again later).
  upload({ program, config } = {}) {
    const frames = [];
    const add = (target, item) => {
      const fs = uploadFrames(target, item, this._seq, this.chunk);
      this._seq = (this._seq + fs.length) & 0x7f;
      frames.push(...fs);
    };
    if (config?.length) add(TARGET_CONFIG, config);
    if (program?.length) add(TARGET_RULES, program);
    if (!frames.length) return Promise.resolve({ ok: true, replies: [] });
    const waits = frames.map((f) => this._await(f[5]));
    this._out(frames.flat());
    return Promise.all(waits).then((replies) => ({ ok: replies.every((r) => r.cmd === CMD.ACK), replies,
      busy: replies.some((r) => r.cmd === CMD.NAK && r.body[0] === SE_BUSY) }));
  }
}
