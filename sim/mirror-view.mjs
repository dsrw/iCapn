// A connected pedal's screen, live (MIRROR.md): the firmware's core1 alone on
// the host engine (sim/host: `icap_mirror_boot`), fed the record stream the
// pedal sends in MIRROR frames (PedalLink.onMirrorStream), so it runs the
// pedal's own UI passes and draws what the pedal draws. Browser-safe.
//
//   const view = new MirrorView({ host: compiledHostWasm, board: 'std10' });
//   await view.attach(link, leaseS);   // onMirrorStream, MIRROR_SUB, and asking again as needed
//   view.lcdFrame()      the RGBA frame if it changed since the last call (else null)
//   view.state           'waiting' (no stream yet), 'live', or 'broken' (`why`)
//   view.stop()          MIRROR_SUB off
//
// A stream is told by its epoch (the frames' seq): a frame of another epoch
// starts a new stream only at offset 0, with a snapshot of the pedal's core1
// (its SYNC), so the mirror can join at any time. A frame at an offset other
// than the next one expected (one lost, or garbled on the way), a stream that
// makes no sense, or a CHECK the mirror doesn't agree with, loses its place:
// `onBroken(why)` says so, and attached, it asks the pedal for a new stream
// (MIRROR_SUB from a new start) and takes up the next. The pedal saying its
// stream broke (GAP: its ring had no room) just waits: the pedal starts a new
// one by itself (asked for, if none comes soon).

import { instantiateHost } from './host/host-core.mjs';

export class MirrorView {
  constructor({ host, board = '', onBroken = null, onPass = null, clock = () => Date.now() } = {}) {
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
    this.starts = 0;               // streams taken up
    this.losses = 0;               // places lost (asked again)
    this.link = null;
    this.leaseS = 0;
    this._asked = -Infinity;
    this._timer = null;
    this.clock = clock;            // (ms: the wall's, or a test's)
  }

  // Take the pedal's stream from `link` (a PedalLink): on, and again whenever
  // the mirror loses its place. Resolves once the pedal has said yes.
  attach(link, leaseS = 0) {
    this.link = link;
    this.leaseS = leaseS;
    link.onMirrorStream = (f) => this.frame(f);
    this._asked = this.clock();
    return link.mirrorSub(true, leaseS, true);
  }

  // Now and then (the owner's keep-alive): a stream that's stopped coming, or
  // a new one that hasn't come, is asked for again.
  poll() {
    if (!this.link) return;
    const quiet = this.clock() - Math.max(this._heard ?? 0, this._asked);
    if (quiet > 3000) this._askOver();
  }

  stop() {
    clearTimeout(this._timer);
    const l = this.link;
    this.link = null;
    if (l) { l.onMirrorStream = null; return l.mirrorSub(false).catch(() => {}); }
    return Promise.resolve();
  }

  // Ask the pedal for a new stream (not more than once a second).
  _askOver() {
    clearTimeout(this._timer);
    const l = this.link;
    if (!l) return;
    const wait = this._asked + 1000 - this.clock();
    if (wait > 0) { this._pending = true; this._timer = setTimeout(() => this._askOver(), wait); return; }
    this._pending = false;
    this._asked = this.clock();
    this.reset();
    l.mirrorSub(true, this.leaseS, true).catch(() => { if (this.link === l) this._timer = setTimeout(() => this._askOver(), 1000); });
  }

  _put(bytes) {
    const p = this.x.icap_buf(bytes.length);
    new Uint8Array(this.x.memory.buffer, p, bytes.length).set(bytes);
  }

  _text(ptr, len) { return len ? new TextDecoder().decode(new Uint8Array(this.x.memory.buffer, ptr, len)) : ''; }

  // A MIRROR frame of the stream: {epoch, offset, data} (or {garbled: true}).
  frame(f) {
    this._heard = this.clock();
    // (An ask held back: the frames still coming say when it may go.)
    if (this._pending && this.clock() - this._asked >= 1000) this._askOver();
    if (f.garbled) { if (this.state === 'live') this._break('a frame came garbled'); return; }
    if (f.epoch !== this.epoch) {
      if (f.offset !== 0) return;          // the middle of a stream we don't have
      this.epoch = f.epoch;
      this.expect = 0;
      this.x.icap_mirror_restart();
      this.state = 'live';
      this.why = '';
      this.starts++;
      clearTimeout(this._timer);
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
    if (r === -2) {
      // The pedal's ring had no room: it starts a new stream by itself (asked, if it doesn't soon).
      this.state = 'waiting';
      this.why = 'the pedal\'s stream broke (a gap)';
      if (this.link) { clearTimeout(this._timer); this._timer = setTimeout(() => this._askOver(), 3000); }
      return r;
    }
    const why = r === -1 ? 'the mirror stopped: ' + this._text(x.icap_fault_ptr(), x.icap_fault_len())
      : this._text(x.icap_mirror_why_ptr(), x.icap_mirror_why_len());
    this._break(why);
    return r;
  }

  _break(why) {
    if (this.state === 'broken') return;
    this.state = 'broken';
    this.why = why;
    this.losses++;
    this.onBroken?.(why);
    this._askOver();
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
  get up() { return this.state === 'live' && !!this.x.icap_mirror_up(); }
  get checked() { return this.x.icap_mirror_checked(); }
  frameSig() { return this.x.icap_frame_sig(); }
  modelHash() { return this.x.icap_model_hash(); }
  // The pedal's clock at the last pass run (ms).
  get nowMs() { return this.x.icap_now_us() / 1000; }
}
