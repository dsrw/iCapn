// The rig's tempo end to end on the firmware (FIRMWARE-CHANGES 119, tempo.nim): a rig at
// 100 BPM with its clock out on USB, footswitch 1 a Tap tempo switch (blinking with the
// beat), footswitch 2 a toggle lit with the tempo. Its clock out: 24 a quarter note at
// the tempo, as evenly as the pedal can (the jitter measured and printed: each tick's time
// against a perfect grid); taps (450 ms apart) set it to 133; the Tap tempo switch's light
// flashes with the beat, once a beat, at the rig's off level between; a clock coming in at
// 140 BPM wins (the clock out follows, taps meanwhile change nothing), stops, and the
// tempo stays; thru on, the clock heard isn't passed on (the pedal sends its own) but
// Start, Stop and Continue are, and with the clock out off the clock is passed. On the
// emulator, restarted with its flash: the tempo tapped is kept. The host engine keeps
// nothing across a restart (RAM).
//   node sim/tempo_selftest.mjs            both engines (the emulator, then the host engine)
//   ICAP_SIM_ENGINE=host node sim/tempo_selftest.mjs     one
// Needs ../build/rulesc, icaptain-sim.uf2, ../build/nemu.wasm and ../build/host.wasm (web/build.sh).
import { readFileSync, writeFileSync, mkdtempSync } from 'node:fs';
import { execFileSync } from 'node:child_process';
import { tmpdir } from 'node:os';
import { join, dirname } from 'node:path';
import { fileURLToPath } from 'node:url';
import { newCore } from './engine.mjs';
import { exitWhenIdle } from './exit-when-idle.mjs';

const HERE = dirname(fileURLToPath(import.meta.url));
const ROOT = join(HERE, '..');
const UF2 = readFileSync(join(HERE, 'icaptain-sim.uf2'));

function rig(name, doc) {
  const dir = mkdtempSync(join(tmpdir(), 'icap-tempo-'));
  writeFileSync(join(dir, `${name}.json`), JSON.stringify(doc));
  execFileSync(join(ROOT, 'build/rulesc'), ['upload', join(dir, `${name}.json`), join(dir, name)]);
  return { program: readFileSync(join(dir, `${name}.rules`)), config: readFileSync(join(dir, `${name}.cfg`)) };
}
const TEMPO = { icapn: 1, name: 'Tempo', tempo: 100, clock_out: ['usb'],
  gear: { amp: { name: 'Amp', channel: 1, toggles: [{ id: 'boost', cc: 20 }] } },
  controls: [
    { kind: 'switch', index: 1, label: 'TAP', on: { press: [{ op: 'tap_tempo' }] }, light: 6 },
    { kind: 'switch', index: 2, label: 'BST', on: { press: [{ op: 'toggle', gear: 'amp', part: 'boost' }] },
      light: { when: { on: 'amp', part: 'boost' }, color: 1 }, blink: 'tempo' }] };
const STORE = rig('tempo', TEMPO);
const NO_CLOCK = rig('noclock', { ...TEMPO, clock_out: undefined });

let failed = 0;
const check = (name, ok, extra = '') => { if (!ok) { failed++; console.log('FAIL', name, extra); } else console.log('ok  ', name); };
const near = (a, b, d) => Math.abs(a - b) <= d;

// ---- the pedal, in small steps: each byte out stamped with when it came -----------------
const STEP_NS = 100e3;                            // (0.1 ms: the stamps' resolution)
let core = null, out = [];                        // out: [ms, byte]
const ms = () => core.clock.nanos / 1e6;
function run(forMs, each = null) {
  const end = core.clock.nanos + forMs * 1e6;
  while (core.clock.nanos < end && !core.faulted) {
    core.runFor({ untilNs: Math.min(end, core.clock.nanos + STEP_NS), maxWallMs: 2000 });
    const t = ms();
    for (const b of core.takeMidi()) out.push([t, b]);
    if (each) each(t);
  }
}
// What the link asks of the pedal, the pedal run meanwhile.
async function linked(promise) {
  let done = false;
  promise.then(() => { done = true; }, () => { done = true; });
  while (!done && !core.faulted) { run(5); await new Promise((r) => setImmediate(r)); }
  return promise;
}
const take = () => { const r = out; out = []; return r; };
const ticksOf = (r) => r.filter(([, b]) => b === 0xf8).map(([t]) => t);
const bytesOf = (r, b) => r.filter(([, x]) => x === b).length;
const tap = (i) => { core.switchDown(i); run(40); core.switchUp(i); };
// Taps `n` times, `gapMs` apart.
function taps(i, n, gapMs) { for (let k = 0; k < n; k++) { tap(i); if (k + 1 < n) run(gapMs - 40); } }
// The clock out's rate over `forMs` (BPM, from the mean interval) and its jitter: each
// tick's distance from the best straight line through them (ms).
function clockOut(forMs) {
  take(); run(forMs);
  const t = ticksOf(take());
  if (t.length < 3) return { n: t.length, bpm: 0, jitter: Infinity, gaps: [] };
  const n = t.length, xs = t.map((_, k) => k);
  const mx = (n - 1) / 2, my = t.reduce((a, b) => a + b) / n;
  let sxy = 0, sxx = 0;
  for (let k = 0; k < n; k++) { sxy += (xs[k] - mx) * (t[k] - my); sxx += (xs[k] - mx) ** 2; }
  const slope = sxy / sxx;
  const dev = t.map((y, k) => y - (my + slope * (k - mx)));
  const gaps = t.slice(1).map((y, k) => y - t[k]);
  return { n, bpm: 60000 / (slope * 24), jitter: Math.max(...dev.map(Math.abs)),
           rms: Math.sqrt(dev.reduce((a, d) => a + d * d, 0) / n), gaps,
           gapMin: Math.min(...gaps), gapMax: Math.max(...gaps) };
}
const fmt = (c) => `${c.n} ticks, ${c.bpm.toFixed(2)} BPM, intervals ${c.gapMin?.toFixed(2)}..${c.gapMax?.toFixed(2)} ms, ` +
                   `jitter ${c.jitter.toFixed(3)} ms max, ${c.rms?.toFixed(3)} ms rms`;
// A clock coming in at `bpm` over `forMs` (USB), each tick when it's due.
function clockIn(bpm, forMs, also = null) {
  const every = 60000 / (bpm * 24);
  let next = ms();
  run(forMs, (t) => { if (t >= next) { core.sendMidi([0xf8]); next += every; } if (also) also(t); });
}
// A switch's light over `forMs`, sampled each 5 ms: its brightness (the brightest channel).
function lightOf(i, forMs) {
  const r = [];
  const end = ms() + forMs;
  let next = ms();
  run(forMs, (t) => {
    if (t < next || t > end) return;
    next += 5;
    const c = core.getLeds()[i];
    r.push([t, Math.max(parseInt(c.slice(1, 3), 16), parseInt(c.slice(3, 5), 16), parseInt(c.slice(5, 7), 16))]);
  });
  return r;
}
// The times a light went bright (from dim) and how long it stayed.
function flashes(samples) {
  const top = Math.max(...samples.map(([, v]) => v));
  const r = [];
  let on = null;
  for (const [t, v] of samples) {
    const bright = v > top / 2;
    if (bright && on === null) on = t;
    if (!bright && on !== null) { r.push({ at: on, ms: t - on }); on = null; }
  }
  return { top, low: Math.min(...samples.map(([, v]) => v)), flashes: r };
}

function boot(engine, flash = null) {
  core = newCore({ uf2: UF2, lcd: { push() {} }, flashWrites: engine === 'nemu', ...(flash ? {} : { store: STORE }) }, engine);
  if (flash) core._flash().set(flash);
  out = [];
}

const jitter = {};
async function scenario(engine) {
  console.log(`-- ${engine}`);
  boot(engine);
  run(3000);
  check('boots', !core.faulted, core.faulted || '');

  // The clock out, at the rig's 100 BPM.
  let c = clockOut(3000);
  console.log(`     clock out at 100 BPM: ${fmt(c)}`);
  jitter[engine] = c;
  check('clock out: 24 a quarter note at the rig\'s 100 BPM', near(c.bpm, 100, 0.05) && near(c.n, 120, 1), fmt(c));
  check('...evenly: each tick within 0.5 ms of a perfect grid', c.jitter <= 0.5, fmt(c));
  check('...and no Start, Stop or Continue of its own', bytesOf(take(), 0xfa) === 0);

  // Taps 450 ms apart: 133 BPM.
  taps(0, 5, 450);
  run(300);
  c = clockOut(3000);
  console.log(`     tapped to 133 BPM: ${fmt(c)}`);
  check('taps 450 ms apart: the clock out at 133 BPM', near(c.bpm, 133, 0.05), fmt(c));

  // The Tap tempo switch blinks with the beat (133 BPM: every 451 ms, lit a quarter of it).
  let l = flashes(lightOf(0, 2000));
  const beat = 60000 / 133;
  const apart = l.flashes.slice(1).map((f, k) => f.at - l.flashes[k].at);
  check('the Tap tempo switch flashes once a beat', l.flashes.length >= 3 && apart.every((g) => near(g, beat, 12)),
        JSON.stringify({ apart, n: l.flashes.length }));
  check('...lit about a quarter of the beat, dim (not dark) between', l.flashes.every((f) => near(f.ms, beat / 4, 15)) &&
        l.low > 0 && l.low < l.top / 4, JSON.stringify(l));
  // The toggle, lit with the tempo once it's on; off, it's dark.
  let d = flashes(lightOf(1, 1000));
  check('a switch off stays dark, its light with the tempo or not', d.top === d.low, JSON.stringify(d));
  tap(1); run(100);
  d = flashes(lightOf(1, 1500));
  check('...on, it flashes with the beat too', d.flashes.length >= 2 && d.low > 0, JSON.stringify(d));
  tap(1);

  // A clock coming in at 140 BPM wins: the clock out follows; taps meanwhile change nothing.
  clockIn(140, 1500);
  take();
  let tapAt = ms() + 100, tapped = 0;
  clockIn(140, 1800, (t) => {                      // (taps 300 ms apart: 200 BPM, if they counted)
    if (tapped < 5 && t >= tapAt) { core.switchDown(0); tapAt += 300; tapped++; }
    if (t >= tapAt - 260) core.switchUp(0);
  });
  core.switchUp(0);
  take();
  let follow = [];
  clockIn(140, 2000);
  follow = ticksOf(take());
  const followBpm = 60000 / (24 * (follow.at(-1) - follow[0]) / (follow.length - 1));
  check('a clock in at 140 BPM: the clock out follows it, taps meanwhile ignored', near(followBpm, 140, 0.5) &&
        near(follow.length, 112, 2), `${follow.length} ticks, ${followBpm.toFixed(2)} BPM`);
  // Stopped: the tempo stays.
  run(800);
  c = clockOut(2000);
  check('...the clock stopped: the tempo stays at 140', near(c.bpm, 140, 0.05), fmt(c));

  // Thru: on, the clock heard isn't passed on while the pedal sends its own; Start, Stop and Continue are.
  await linked(core.link.writeSettings({ thru_usb: true }));
  run(100);
  take();
  core.sendMidi([0xfa]);
  clockIn(140, 2000);
  core.sendMidi([0xfc]); run(20); core.sendMidi([0xfb]); run(20);
  let r = take();
  check('thru, the clock out on: the clock heard isn\'t passed on (the pedal\'s own instead, once)',
        near(ticksOf(r).length, 112, 3), `${ticksOf(r).length} ticks in 2 s`);
  check('...Start, Stop and Continue are', bytesOf(r, 0xfa) === 1 && bytesOf(r, 0xfc) === 1 && bytesOf(r, 0xfb) === 1,
        JSON.stringify([bytesOf(r, 0xfa), bytesOf(r, 0xfc), bytesOf(r, 0xfb)]));
  const up = await linked(core.upload(NO_CLOCK));
  run(1500); take();
  clockIn(140, 1000);
  r = take();
  check('...the clock out off: the clock heard is passed, tick for tick', up.ok && near(ticksOf(r).length, 56, 2),
        `${ticksOf(r).length} ticks in 1 s`);
  await linked(core.link.writeSettings({ thru_usb: false }));
  check('the rig back (its clock out on)', (await linked(core.upload(STORE))).ok);
  run(1500);

  // Tapped to 133 again, then restarted with the flash as it is: the tempo tapped kept.
  run(600);
  taps(0, 5, 450);
  run(300);
  c = clockOut(2000);
  check('tapped to 133 again', near(c.bpm, 133, 0.05), fmt(c));
  if (engine !== 'nemu') { core = null; return; }
  run(2000);                                        // (kept 1 s after the last change)
  const flash = core._flash().slice();
  boot(engine, flash);
  run(3000);
  check('restarted: boots', !core.faulted, core.faulted || '');
  c = clockOut(2000);
  check('...the tempo tapped kept: the clock out at 133 BPM', near(c.bpm, 133, 0.05), fmt(c));
  core = null;
}

try {
  const engines = process.env.ICAP_SIM_ENGINE ? [process.env.ICAP_SIM_ENGINE] : ['nemu', 'host'];
  for (const e of engines) await scenario(e);
} catch (e) {
  failed++;
  console.log('FAIL', e.stack || e);
}
for (const [e, c] of Object.entries(jitter)) console.log(`jitter (${e}, 100 BPM): ${fmt(c)}`);
console.log(failed ? `${failed} failed` : 'all passed');
exitWhenIdle(failed ? 1 : 0);
