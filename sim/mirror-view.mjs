// A connected pedal's screen, live (MIRROR.md): the firmware's core1 alone on
// the host engine (sim/host: `icap_mirror_boot`), fed the record stream the
// pedal sends in MIRROR frames (PedalLink.onMirrorStream), so it runs the
// pedal's own UI passes and draws what the pedal draws. Browser-safe.
//
//   const view = new MirrorView({ host: compiledHostWasm, board: 'std10' });
//   link.onMirrorStream = (f) => view.frame(f);
//   await link.mirrorSub(true, leaseS);
//   view.lcdFrame()      the RGBA frame if it changed since the last call (else null)
//   view.state           'waiting' (no stream yet), 'live', or 'broken' (`why`)
//
// A stream is told by its epoch (the frames' seq): a frame of another epoch
// starts a new stream only at offset 0; a frame at an offset other than the
// next one expected (one lost, or garbled on the way) breaks it, as does the
// pedal saying it broke (GAP: its ring had no room). `onBroken(why)` says so.

import { instantiateHost } from './host/host-core.mjs';

export class MirrorView {
  constructor({ host, board = '', onBroken = null, onPass = null } = {}) {
    if (!(host instanceof WebAssembly.Module)) throw new Error('MirrorView: pass host: a compiled host.wasm module');
    this.x = instantiateHost(host);
    const name = new TextEncoder().encode(board);
    this._put(name);
    this.switches = this.x.icap_mirror_boot(name.length);
    this.width = this.x.icap_lcd_w();
    this.height = this.x.icap_lcd_h();
    this.onBroken = onBroken;
    this.onPass = onPass;          // (after each pass it runs; tests compare there)
    this.epoch = 0;                // the stream it's on (0: none)
    this.expect = 0;               // the next offset in it
    this.state = 'waiting';
    this.why = '';
    this.bytes = 0;                // stream bytes taken
    this.frames = 0;
    this.passes = 0;
  }

  _put(bytes) {
    const p = this.x.icap_buf(bytes.length);
    new Uint8Array(this.x.memory.buffer, p, bytes.length).set(bytes);
  }

  _text(ptr, len) { return len ? new TextDecoder().decode(new Uint8Array(this.x.memory.buffer, ptr, len)) : ''; }

  // A MIRROR frame of the stream: {epoch, offset, data} (or {garbled: true}).
  frame(f) {
    if (f.garbled) { if (this.state === 'live') this._break('a frame came garbled'); return; }
    if (f.epoch !== this.epoch) {
      if (f.offset !== 0) return;          // the middle of a stream we don't have
      this.epoch = f.epoch;
      this.expect = 0;
      this.x.icap_mirror_restart();
      this.state = 'live';
      this.why = '';
    }
    if (this.state !== 'live') return;
    if (f.offset !== this.expect) { this._break(`a frame went missing (at ${this.expect}, got ${f.offset})`); return; }
    this.expect += f.data.length;
    this.frames++;
    this.feed(f.data);
  }

  // Stream bytes, as they come (whole passes or not).
  feed(data) {
    if (!data.length) return 0;
    this.bytes += data.length;
    let ran = 0;
    if (this.onPass) {
      // One byte at a time, so each pass can be looked at as it runs.
      for (const b of data) {
        this._put([b]);
        const r = this.x.icap_mirror_feed(1);
        if (r < 0) return this._failed(r);
        for (let k = 0; k < r; k++) this.onPass(this);
        ran += r;
      }
    } else {
      this._put(data);
      ran = this.x.icap_mirror_feed(data.length);
      if (ran < 0) return this._failed(ran);
    }
    this.passes += ran;
    return ran;
  }

  _failed(r) {
    const x = this.x;
    const why = r === -1 ? 'the mirror stopped: ' + this._text(x.icap_fault_ptr(), x.icap_fault_len())
      : this._text(x.icap_mirror_why_ptr(), x.icap_mirror_why_len());
    this._break(why);
    return r;
  }

  _break(why) {
    if (this.state === 'broken') return;
    this.state = 'broken';
    this.why = why;
    this.onBroken?.(why);
  }

  // Start over on whatever stream comes next (at its offset 0).
  reset() {
    this.epoch = 0;
    this.expect = 0;
    this.state = 'waiting';
    this.why = '';
  }

  // The RGBA frame (a view into the module's memory: copy it) if it changed since the last call, else null.
  lcdFrame() {
    const x = this.x;
    if (!x.icap_fb_take_dirty()) return null;
    return new Uint8ClampedArray(x.memory.buffer, x.icap_fb_ptr(), this.width * this.height * 4);
  }
  // The frame as it is (a view: copy it).
  fb() { return new Uint8ClampedArray(this.x.memory.buffer, this.x.icap_fb_ptr(), this.width * this.height * 4); }
  frameSig() { return this.x.icap_frame_sig(); }
  modelHash() { return this.x.icap_model_hash(); }
  // The pedal's clock at the last pass run (ms).
  get nowMs() { return this.x.icap_now_us() / 1000; }
}
