// Pads (PADS.md) on the simulated pedal: switches that press Akai-style pads,
// coloured by the computer with Akai's pad colour messages. Boots a rig whose
// switches 1 and 2 press pads A1 and A2 (`rulesc upload`: the pedal's own pad
// records), sends colour messages in (core.sendMidi), and checks the LEDs, the
// stream the editor hears, the beat (blinking with and without MIDI clock), and
// the notes a press sends. Switches 3 and 4 are the program's: 3 shows A3's
// colour, A3's steps run when its colour changes, and 4 checks whether it's red.
//   node sim/pads_selftest.mjs                     (the emulator: needs build/rulesc, sim/icaptain-sim.uf2)
//   ICAP_SIM_ENGINE=host node sim/pads_selftest.mjs  (the host engine)
import { readFileSync, writeFileSync, mkdtempSync, rmSync } from 'node:fs';
import { execFileSync } from 'node:child_process';
import { tmpdir } from 'node:os';
import { join, dirname } from 'node:path';
import { fileURLToPath } from 'node:url';
import { newCore } from './engine.mjs';
import { ST7789 } from './st7789.mjs';
import { exitWhenIdle } from './exit-when-idle.mjs';

const HERE = dirname(fileURLToPath(import.meta.url));
const ROOT = join(HERE, '..');
const dir = mkdtempSync(join(tmpdir(), 'icap-pads-'));
const pads = [];
for (let n = 0; n < 16; n++) {
  const name = (n < 8 ? 'A' : 'B') + (n % 8 + 1);
  pads.push({ id: name.toLowerCase(), name, note: 36 + n });
}
pads[2].do = [{ op: 'send', midi: [{ cc: 20, value: 1 }] }];      // A3: When its colour changes
const pad = (k, p) => ({ kind: 'switch', index: k, on: { press: [{ op: 'press', gear: 'pads', part: p }] },
                         light: { pad: 'pads', part: p } });
writeFileSync(join(dir, 'pads.json'), JSON.stringify({
  icapn: 1, name: 'Pads',
  gear: { pads: { name: 'Akai pads', channel: 10, pads } },
  controls: [pad(1, 'a1'), pad(2, 'a2'),
    { kind: 'switch', index: 3, on: { press: [{ op: 'press', gear: 'pads', part: 'a4' }] },
      light: { pad: 'pads', part: 'a3' } },
    { kind: 'switch', index: 4, on: { press: [{ op: 'if', cond: { eq: [{ pad: 'pads', part: 'a3' }, 5] },
      then: [{ op: 'send', channel: 1, midi: [{ cc: 30, value: 127 }] }],
      else: [{ op: 'send', channel: 1, midi: [{ cc: 30, value: 0 }] }] }] } }],
}));

execFileSync(join(ROOT, 'build/rulesc'), ['upload', join(dir, 'pads.json'), join(dir, 'out')]);
const core = newCore({
  uf2: readFileSync(join(HERE, 'icaptain-sim.uf2')),
  lcd: new ST7789(240, 240),
  store: { program: readFileSync(join(dir, 'out.rules')), config: readFileSync(join(dir, 'out.cfg')) },
});
rmSync(dir, { recursive: true, force: true });
const run = (ms) => core.runFor({ untilNs: core.clock.nanos + ms * 1e6, maxWallMs: 60_000 });
const rgb = (hex) => [1, 3, 5].map((k) => parseInt(hex.slice(k, k + 2), 16));
const led = (i) => rgb(core.getLeds()[i]);
const dark = (c) => c.every((x) => x === 0);

let failed = 0;
const check = (name, ok, extra = '') => { if (!ok) { failed++; console.log('FAIL', name, extra); } else console.log('ok  ', name); };
async function settle(p, ms = 3000) {
  let done = false, val, err;
  p.then((v) => { done = true; val = v; }, (e) => { done = true; err = e; });
  for (let t = 0; !done && t < ms; t += 10) { run(10); await new Promise((r) => setTimeout(r, 0)); }
  if (err) throw err;
  if (!done) throw new Error('the pedal did not answer');
  return val;
}

run(3000);
check('boots', !core.faulted, core.faulted || '');
check('dark before the computer colours them', dark(led(0)) && dark(led(1)), core.getLeds().slice(0, 2).join());

const events = [];
await settle(core.link.subscribe((e) => events.push(e)));
run(100);
events.length = 0;

// Solid: channel 7 (0-based 6) is 100%, velocity 5 is red (0xFF0000).
core.sendMidi([0x96, 36, 5]); run(100);
let c = led(0);
check('A1 red, at full brightness (channel 7; the LED at the pedal\'s brightness)', c[0] > 40 && c[1] === 0 && c[2] === 0,
      core.getLeds()[0]);
const full = c[0];
check('...and the stream says so (the editor\'s pedal drawing, a mirror)',
      events.some((e) => e.type === 'led' && e.index === 0 && e.color === '#ff0000'), JSON.stringify(events));
check('...and the editor hears the colour message', events.some((e) => e.type === 'midi' && e.dir === 'in' &&
      e.bytes[0] === 0x96 && e.bytes[1] === 36 && e.bytes[2] === 5));
// Channel 1 (0-based 0) is 10%: A2 dim blue (45: 0x0000FF).
core.sendMidi([0x90, 37, 45]); run(100);
c = led(1);
check('A2 blue, dim (channel 1: 10%)', c[2] > 0 && c[2] < full && c[0] === 0 && c[1] === 0, core.getLeds()[1]);
check('...A1 left alone', led(0)[0] === full);
// Off: velocity 0, and a Note Off on any channel.
core.sendMidi([0x96, 36, 0]); run(100);
check('velocity 0: dark', dark(led(0)), core.getLeds()[0]);
core.sendMidi([0x83, 37, 64]); run(100);
check('a Note Off (another channel): dark', dark(led(1)), core.getLeds()[1]);
// A note no pad has, and a CC: nothing.
core.sendMidi([0x96, 60, 5, 0xB6, 36, 5]); run(100);
check('another note, a CC: still dark', dark(led(0)) && dark(led(1)));

// Blinking (channel 15: 1/4 note) with no clock: 120 BPM, lit 250 ms, dark 250 ms.
function runs(i, ms, step = 10) {
  // lengths (ms) of the whole lit and dark runs seen over `ms`
  const out = { lit: [], dark: [] };
  let was = null, len = 0;
  for (let t = 0; t < ms; t += step) {
    run(step);
    const on = !dark(led(i));
    if (on === was) len += step;
    else { if (was !== null && len > 0) out[was ? 'lit' : 'dark'].push(len); was = on; len = step; }
  }
  out.lit.shift(); out.dark.shift();       // (the first of each may be cut short)
  return out;
}
const near = (xs, v, tol) => xs.length >= 2 && xs.every((x) => Math.abs(x - v) <= tol);
core.sendMidi([0x9e, 36, 21]); run(20);
let r = runs(0, 3000);
check('blinking 1/4 note with no clock: 250 ms lit, 250 ms dark (120 BPM)', near(r.lit, 250, 30) && near(r.dark, 250, 30),
      JSON.stringify(r));
// With MIDI clock at 100 BPM (a tick every 25 ms): 300 ms lit, 300 ms dark.
core.sendMidi([0xfa]);
const clocked = { lit: [], dark: [] };
let was = null, len = 0;
for (let t = 0; t < 3600; t += 25) {
  core.sendMidi([0xf8]);
  for (let k = 0; k < 5; k++) {
    run(5);
    const on = !dark(led(0));
    if (on === was) len += 5;
    else { if (was !== null && len > 0) clocked[was ? 'lit' : 'dark'].push(len); was = on; len = 5; }
  }
}
clocked.lit.splice(0, 2); clocked.dark.splice(0, 2);   // (settling onto the clock)
check('...with MIDI clock at 100 BPM: 300 ms lit, 300 ms dark', near(clocked.lit, 300, 30) && near(clocked.dark, 300, 30),
      JSON.stringify(clocked));
check('...and the clock sends nothing out', core.takeMidi().length === 0);
// The clock stops: back to 120 BPM.
run(1000);
r = runs(0, 3000);
check('the clock gone: back to 120 BPM', near(r.lit, 250, 30) && near(r.dark, 250, 30), JSON.stringify(r));
// Pulsing (channel 10: 1/2 note): brightness goes down and back up, never dark.
core.sendMidi([0x99, 36, 5]); run(20);
let lo = 255, hi = 0;
for (let t = 0; t < 2000; t += 5) { run(5); lo = Math.min(lo, led(0)[0]); hi = Math.max(hi, led(0)[0]); }
check('pulsing 1/2 note: fades and comes back, never dark', lo > 0 && hi >= full * 0.97 && lo < hi / 2, `${lo}..${hi} (full ${full})`);   // (sampled every 5 ms: near its top whatever the phase; gamma makes 20 ms too coarse)
core.sendMidi([0x80, 36, 0]); run(50);

// Pressing: Note On 127 on the pad's note and channel (10), Note Off when let go.
core.takeMidi();
core.switchDown(0); run(60);
const down = core.takeMidi();
core.switchUp(0); run(60);
const up = core.takeMidi();
check('switch 1 pressed: Note On 36, velocity 127, channel 10', down.join() === [0x99, 36, 127].join(), JSON.stringify(down));
check('...let go: Note Off 36', up.join() === [0x89, 36, 0].join(), JSON.stringify(up));
core.switchDown(1); run(60); core.switchUp(1); run(60);
check('switch 2: note 37', core.takeMidi().join() === [0x99, 37, 127, 0x89, 37, 0].join());
check('pressing leaves the light to the computer', dark(led(0)) && dark(led(1)));

// The program's (FORMAT_VERSION 13): switch 3 lit in A3's colour, A3's own
// steps when it changes, switch 4 checking it.
core.takeMidi();
check('switch 3 dark before A3 has a colour', dark(led(2)), core.getLeds()[2]);
core.sendMidi([0x96, 38, 5]); run(100);
c = led(2);
check('A3 coloured: switch 3 lights red', c[0] > 40 && c[1] === 0 && c[2] === 0, core.getLeds()[2]);
check('...and A3\'s steps ran (CC 20 on its gear\'s channel)', core.takeMidi().join() === [0xb9, 20, 1].join());
core.sendMidi([0x96, 38, 5]); run(100);
check('...the same colour again: they don\'t', core.takeMidi().length === 0);
core.switchDown(3); run(60); core.switchUp(3); run(100);
check('switch 4: A3 is red', core.takeMidi().join() === [0xb0, 30, 127].join());
core.sendMidi([0x9e, 38, 45]); run(20);              // blue, blinking 1/4
check('...a new colour runs them again', core.takeMidi().join() === [0xb9, 20, 1].join());
r = runs(2, 3000);
check('switch 3 blinks with A3 (120 BPM)', near(r.lit, 250, 30) && near(r.dark, 250, 30), JSON.stringify(r));
core.switchDown(3); run(60); core.switchUp(3); run(100);
check('switch 4: A3 isn\'t red now', core.takeMidi().join() === [0xb0, 30, 0].join());
core.switchDown(2); run(60);
const d3 = core.takeMidi();
core.switchUp(2); run(60);
check('switch 3 presses A4: Note On, then Note Off when let go', d3.join() === [0x99, 39, 127].join() &&
      core.takeMidi().join() === [0x89, 39, 0].join(), JSON.stringify(d3));
await settle(core.link.unsubscribe());

console.log(failed ? `${failed} FAILED` : 'all passed');
process.exitCode = failed ? 1 : 0;
exitWhenIdle();
