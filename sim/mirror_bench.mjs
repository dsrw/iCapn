// MIRROR_TEST on the simulators (MIRROR.md): the pedal streams a test pattern
// back as fast as it can without waiting; this checks it arrives whole and in
// order, and that the pedal still answers promptly while it streams. The
// numbers are the simulator's, not USB's (there's no USB here: the frames go
// through a 512-byte ring in RAM, read as often as the simulator looks); the
// real pedal's come from web/tools/mirror-throughput.html.
//
//   node mirror_bench.mjs [bytes]      (needs icaptain-sim.uf2, ../build/nemu.wasm)
//   ICAP_SIM_ENGINE=host node mirror_bench.mjs     (the host engine)

import { readFileSync } from 'node:fs';
import { join, dirname } from 'node:path';
import { fileURLToPath } from 'node:url';
import { newCore } from './engine.mjs';
import { measureMirror } from './mirror-measure.mjs';

const HERE = dirname(fileURLToPath(import.meta.url));
const bytes = Number(process.argv[2] ?? 32 * 1024);
const core = newCore({ uf2: readFileSync(join(HERE, 'icaptain-sim.uf2')), lcd: { push() {} } });
const run = (ms) => core.runFor({ untilNs: core.clock.nanos + ms * 1e6, maxWallMs: 60_000 });
run(2500);

let failed = 0;
console.log(`engine ${core.engine ?? 'nemu'}${core.dual ? ' (two cores)' : ''}, ${bytes} bytes a run`);
for (const [frameBytes, perPass] of [[48, 1], [96, 1], [96, 4], [192, 4], [256, 8]]) {
  const wall = performance.now();
  const r = await measureMirror(core.link, {
    bytes, frameBytes, perPass, now: () => core.clock.nanos / 1e6, wait: async (ms) => { run(ms); await null; },
  });
  const ok = r.complete;
  if (!ok) failed++;
  console.log(`${ok ? 'ok  ' : 'FAIL'} frames of ${String(frameBytes).padStart(3)} B, ${perPass} a pass: `
    + `${(r.dataPerSec / 1024).toFixed(1)} KB/s of data (${(r.wirePerSec / 1024).toFixed(1)} KB/s on the wire), `
    + `${r.frames} frames, no room ${r.pedal?.noRoom ?? '?'} times in ${r.pedal?.passes ?? '?'} passes; `
    + `HELLO ${r.helloIdleMs?.toFixed(1)} ms idle, ${r.helloBusyMs?.toFixed(1)} ms streaming (max ${r.helloBusyMaxMs?.toFixed(1)}, lost ${r.helloLost})`
    + (ok ? '' : ` gaps ${r.gaps} bad ${r.bad} data ${r.dataBytes}`)
    + `  [${((performance.now() - wall) / 1000).toFixed(1)} s wall]`);
}
// And MIDI still flows: a switch press while a stream runs comes out whole.
core.takeMidi();
async function settle(promise) {
  let done = false;
  promise.then(() => (done = true), () => (done = true));
  while (!done) { run(2); await null; }
}
core.link.onMirror = () => {};
await settle(core.link.mirrorTest(bytes * 4, 96, 4));
core.switchDown(0); run(60); core.switchUp(0); run(300);
const midi = core.takeMidi();
await settle(core.link.mirrorTest(0));
core.link.onMirror = null;
const sane = midi.length > 0 && midi.every((b, k) => (k % 3 === 0 ? b >= 0x80 && b < 0xf0 : b < 0x80));
if (!sane) failed++;
console.log(`${sane ? 'ok  ' : 'FAIL'} a switch's MIDI during a stream: ${JSON.stringify(midi)}`);
console.log(failed ? `${failed} FAILED` : 'all ok');
process.exitCode = failed ? 1 : 0;
