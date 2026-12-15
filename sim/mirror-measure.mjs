// How fast the pedal can stream to the editor (MIRROR.md): ask for a
// MIRROR_TEST and time the MIRROR frames as they come. Browser-safe: the same
// code runs on a real pedal over Web MIDI (web/tools/mirror-throughput.html)
// and on the simulators (mirror_bench.mjs).
//
//   const r = await measureMirror(link, { bytes, frameBytes, perPass, now, wait });
//
// `link`: a PedalLink. `now()`: a clock in ms. `wait(ms)`: lets that much time
// pass (a real wait, or a simulator's run). While the stream runs, the pedal is
// asked HELLO every `probeMs`: how long its answers take, against the same
// asked with nothing streaming, is what the stream costs core0 (its replies
// share the USB FIFO with the stream).

import { CMD, getNum } from './pedal-link.mjs';

async function probe(link, now, wait, deadline) {
  const t = now();
  let done = false;
  link.request(CMD.HELLO).then(() => (done = true), () => (done = true));
  while (!done && now() < deadline) await wait(1);
  return done ? now() - t : null;
}

const median = (xs) => { const s = [...xs].sort((a, b) => a - b); return s.length ? s[s.length >> 1] : null; };

export async function measureMirror(link, { bytes = 256 * 1024, frameBytes = 96, perPass = 4, now, wait,
                                            probeMs = 100, timeoutMs = 120_000 } = {}) {
  // Idle first: what a HELLO takes with nothing streaming.
  const idle = [];
  for (let k = 0; k < 5; k++) {
    const ms = await probe(link, now, wait, now() + 2000);
    if (ms != null) idle.push(ms);
    await wait(20);
  }
  const got = { frames: 0, data: 0, wire: 0, first: null, last: null, gaps: 0, bad: 0, expect: 0, end: null };
  link.onMirror = (body, msg) => {
    const t = now(), off = getNum(body, 0, 5);
    if (off >= bytes) {
      got.end = { at: t, pedalMs: getNum(body, 5, 5), frames: getNum(body, 10, 5),
                  noRoom: getNum(body, 15, 5), passes: getNum(body, 20, 5) };
      got.wire += msg.length;
      return;
    }
    if (got.first == null) got.first = t;
    got.last = t;
    got.frames++;
    got.wire += msg.length;
    if (off !== got.expect) got.gaps++;
    for (let i = 5; i < body.length; i++) if (body[i] !== ((off + i - 5) & 0x7f)) { got.bad++; break; }
    got.data += body.length - 5;
    got.expect = off + body.length - 5;
  };
  const busy = [];
  const t0 = now();
  try {
    let acked = false, refused = null;
    link.mirrorTest(bytes, frameBytes, perPass).then(() => (acked = true), (e) => (refused = e));
    while (!acked && !refused && now() - t0 < 5000) await wait(1);
    if (!acked) throw refused ?? new Error('no answer to MIRROR_TEST (an older firmware?)');
    let next = now() + probeMs;
    while (!got.end && now() - t0 < timeoutMs) {
      if (now() >= next) {
        const ms = await probe(link, now, wait, now() + 2000);
        busy.push(ms);
        next = now() + probeMs;
      } else await wait(2);
    }
  } finally {
    link.onMirror = null;
  }
  if (!got.end) {
    try { await link.mirrorTest(0); } catch {}
  }
  const secs = got.first == null ? 0 : ((got.end?.at ?? got.last) - got.first) / 1000;
  return {
    bytes, frameBytes, perPass,
    complete: !!got.end && got.data === bytes && !got.gaps && !got.bad,
    frames: got.frames, dataBytes: got.data, wireBytes: got.wire, gaps: got.gaps, bad: got.bad,
    seconds: secs,
    dataPerSec: secs > 0 ? got.data / secs : 0,
    wirePerSec: secs > 0 ? got.wire / secs : 0,
    pedal: got.end,                               // its own time, frames, tries with no room, passes
    helloIdleMs: median(idle),
    helloBusyMs: median(busy.filter((x) => x != null)),
    helloBusyMaxMs: busy.length ? Math.max(...busy.map((x) => x ?? Infinity)) : null,
    helloLost: busy.filter((x) => x == null).length,
  };
}
