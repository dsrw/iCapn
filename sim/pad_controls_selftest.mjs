// Pads you play (CONTROLLERS.md, "Pads you play") on the simulated pedal: a rig whose
// `pad` controls are an MPK's pads (channel 10, notes 36..38). Sends the pads'
// notes in on its Controllers port (CONTROLLERS.md, "Where it goes") as Cubasis would
// route them, and checks the steps
// ran, the color messages the pedal sends each pad (Akai's: Note On on the
// pad's note, velocity the palette entry, channel how it shows), a footswitch
// changing a pad's light, a pad held and double-tapped, and finding the
// controller: a Device Inquiry every few seconds, the lights again every
// couple of seconds while nothing Akai has answered, and once more when Akai's
// Identity Reply comes late (then no more of the refresh, until it stops
// answering: the refresh again, and the stream says "?"). Then its output
// looped back into it, as a host can route it: no presses, no runaway. What the
// controller's sent (lights, inquiries) only ever on the Controllers port, what the pads
// play only on the main one.
//   node sim/pad_controls_selftest.mjs                     (the emulator: needs build/rulesc, sim/icaptain-sim.uf2)
//   ICAP_SIM_ENGINE=host node sim/pad_controls_selftest.mjs  (the host engine)
//   PNG=/some/dir node sim/pad_controls_selftest.mjs       the title bar's PAD / PAD? as pictures too
import { readFileSync, writeFileSync, mkdtempSync, rmSync } from 'node:fs';
import { execFileSync } from 'node:child_process';
import { tmpdir } from 'node:os';
import { join, dirname } from 'node:path';
import { fileURLToPath } from 'node:url';
import { newCore } from './engine.mjs';
import { PORT_CONTROLLERS } from './pedal-core.mjs';
import { ST7789 } from './st7789.mjs';
import { exitWhenIdle } from './exit-when-idle.mjs';

const HERE = dirname(fileURLToPath(import.meta.url));
const ROOT = join(HERE, '..');
const dir = mkdtempSync(join(tmpdir(), 'icap-padctl-'));
const pads = [];
for (let n = 0; n < 8; n++) pads.push({ id: 'a' + (n + 1), name: 'A' + (n + 1), note: 36 + n });
writeFileSync(join(dir, 'mpk.json'), JSON.stringify({
  icapn: 1, name: 'MPK',
  gear: { mpk: { name: 'MPK pads', channel: 10, pads },
          daw: { name: 'DAW', channel: 1, toggles: [{ id: 'rec', cc: 20 }] } },
  hold_ms: 1000,
  controls: [
    // A1: Record on and off, lit red while it's on (off: 10%); held, a CC of its own
    { kind: 'pad', gear: 'mpk', part: 'a1', label: 'REC',
      on: { press: [{ op: 'toggle', gear: 'daw', part: 'rec' }],
            hold: [{ op: 'send', channel: 2, midi: [{ cc: 5, value: 1 }] }] },
      light: { when: { on: 'daw', part: 'rec' }, color: 1 } },
    // A2: two states of its own, green dim then blue; double-tapped, a CC
    { kind: 'pad', gear: 'mpk', part: 'a2',
      states: [{ id: 'x', name: 'X', color: 4, dim: true }, { id: 'y', name: 'Y', color: 6 }],
      on: { press: [{ op: 'next', gear: 'pedal', part: 'pad_mpk_a2' }],
            doubletap: [{ op: 'send', channel: 3, midi: [{ cc: 9, value: 9 }] }] } },
    // A3: lit white while it's down
    { kind: 'pad', gear: 'mpk', part: 'a3', light: { while: 'down', color: 8, off: 'off' } },
    // Footswitch 1: Record too (the pad's light follows)
    { kind: 'switch', index: 1, on: { press: [{ op: 'toggle', gear: 'daw', part: 'rec' }] },
      light: { when: { on: 'daw', part: 'rec' }, color: 1 } }],
}));

execFileSync(join(ROOT, 'build/rulesc'), ['upload', join(dir, 'mpk.json'), join(dir, 'out')]);
const lcd = new ST7789(240, 240);
const PNG = process.env.PNG;
const snap = (name) => { if (PNG) writeFileSync(join(PNG, `pads-${name}.png`), lcd.toPNG()); };
const core = newCore({
  uf2: readFileSync(join(HERE, 'icaptain-sim.uf2')),
  lcd,
  store: { program: readFileSync(join(dir, 'out.rules')), config: readFileSync(join(dir, 'out.cfg')) },
});
rmSync(dir, { recursive: true, force: true });
const run = (ms) => core.runFor({ untilNs: core.clock.nanos + ms * 1e6, maxWallMs: 60_000 });

let failed = 0;
const check = (name, ok, extra = '') => { if (!ok) { failed++; console.log('FAIL', name, extra); } else console.log('ok  ', name); };

// MIDI out as messages: [status, data...] each (a SysEx whole).
function messages(bytes) {
  const out = [];
  for (let k = 0; k < bytes.length;) {
    const b = bytes[k];
    if (b === 0xf0) { let e = k; while (e < bytes.length && bytes[e] !== 0xf7) e++; out.push(bytes.slice(k, e + 1)); k = e + 1; }
    else if (b >= 0xf8) k++;
    else if ((b & 0xf0) === 0xc0 || (b & 0xf0) === 0xd0) { out.push(bytes.slice(k, k + 2)); k += 2; }
    else if (b & 0x80) { out.push(bytes.slice(k, k + 3)); k += 3; }
    else k++;
  }
  return out;
}
// Both ports' (the checks below: which went where, `onCtl`, `onMain`).
let onMain = [], onCtl = [];
const took = () => {
  onMain = messages(core.takeMidi());
  onCtl = messages(core.takeMidi(PORT_CONTROLLERS));
  return [...onMain, ...onCtl];
};
const ctl = (bytes) => core.sendMidi(bytes, PORT_CONTROLLERS);   // the MPK's, in
const has = (ms, m) => ms.some((x) => x.join() === m.join());
const count = (ms, m) => ms.filter((x) => x.join() === m.join()).length;
const INQUIRY = [0xf0, 0x7e, 0x7f, 0x06, 0x01, 0xf7];
const akaiReply = [0xf0, 0x7e, 0x00, 0x06, 0x02, 0x47, 0x55, 0x00, 0x19, 0x00, 1, 0, 0, 0, 0xf7];
const rolandReply = [0xf0, 0x7e, 0x10, 0x06, 0x02, 0x41, 0x10, 0x01, 0x00, 0x00, 1, 0, 0, 0, 0xf7];
// The lights: A1 red (palette 4) at 10% (channel 1) / 100% (channel 7); A2 green
// (29) at 10% / blue (40) at 100%; A3 dark / white (3) at 100%.
const A1_OFF = [0x90, 36, 4], A1_LIT = [0x96, 36, 4];
const A2_X = [0x90, 37, 29], A2_Y = [0x96, 37, 40];
const A3_DARK = [0x90, 38, 0], A3_LIT = [0x96, 38, 3];

run(3000);
check('boots', !core.faulted, core.faulted || '');
let out = took();
check('the lights go with the rig\'s state: A1 red 10%, A2 green 10%, A3 dark',
      has(out, A1_OFF) && has(out, A2_X) && has(out, A3_DARK), JSON.stringify(out));
check('...one message a pad (only the pads with controls)', out.filter((m) => (m[0] & 0xf0) === 0x90 && m[1] >= 39).length === 0);
check('a Device Inquiry went out', has(out, INQUIRY), JSON.stringify(out));
check('...the lights and the inquiry on the Controllers port, none of it on the main one',
      has(onCtl, A1_OFF) && has(onCtl, INQUIRY) && !has(onMain, A1_OFF) && !has(onMain, INQUIRY), JSON.stringify(onMain));

// Pressing A1: its steps (Record on), then its light (red, 100%).
ctl([0x99, 36, 100]); run(60);
out = took();
check('A1 pressed (Note On, ch 10): Record on (CC 20 127)', has(out, [0xb0, 20, 127]), JSON.stringify(out));
check('...and A1 lit: red at 100% (Note On ch 7, velocity 4)', has(out, A1_LIT), JSON.stringify(out));
check('...Record on the main port, the light on the Controllers port', has(onMain, [0xb0, 20, 127]) && !has(onCtl, [0xb0, 20, 127]) &&
      has(onCtl, A1_LIT) && !has(onMain, A1_LIT));
ctl([0x89, 36, 0]); run(60);
check('let go (Note Off): nothing more', took().filter((m) => m[0] !== 0xf0).length === 0);
ctl([0x99, 36, 90]); run(60); ctl([0x99, 36, 0]); run(60);
out = took();
check('pressed again, let go by velocity 0: Record off, A1 back to 10%', has(out, [0xb0, 20, 0]) && has(out, A1_OFF),
      JSON.stringify(out));
ctl([0x9a, 36, 100, 0x8a, 36, 0]); run(60);
check('the note on another channel: nothing', took().filter((m) => m[0] !== 0xf0).length === 0);

// Footswitch 1 turns Record on: A1's light follows.
core.switchDown(0); run(60); core.switchUp(0); run(60);
out = took();
check('footswitch 1: Record on, and A1 lit red', has(out, [0xb0, 20, 127]) && has(out, A1_LIT), JSON.stringify(out));
core.switchDown(0); run(60); core.switchUp(0); run(60);
took();

// A2: its states; double-tapped, its own steps instead.
ctl([0x99, 37, 100]); run(40); ctl([0x89, 37, 0]); run(400);
out = took();
check('A2 pressed: its next state, blue at 100%', has(out, A2_Y), JSON.stringify(out));
ctl([0x99, 37, 100]); run(40); ctl([0x89, 37, 0]); run(80);
ctl([0x99, 37, 100]); run(40); ctl([0x89, 37, 0]); run(400);
out = took();
check('A2 double-tapped: its CC, not its press', has(out, [0xb2, 9, 9]) && !has(out, A2_X), JSON.stringify(out));

// A3: lit while it's down.
ctl([0x99, 38, 100]); run(60);
check('A3 down: white', has(took(), A3_LIT));
ctl([0x89, 38, 0]); run(60);
check('A3 let go: dark', has(took(), A3_DARK));

// A1 held (the rig's hold time, 1 s): its hold steps.
ctl([0x99, 36, 100]); run(1200);
out = took();
check('A1 held: its hold steps (CC 5 on channel 2)', has(out, [0xb1, 5, 1]), JSON.stringify(out));
ctl([0x89, 36, 0]); run(60);
took();

// Nothing Akai has answered: the lights again every couple of seconds, an
// inquiry every few.
run(8000);
out = took();
check('no Akai reply: every pad\'s light again every couple of seconds (8 s: 3 to 5 times)',
      count(out, A1_LIT) >= 3 && count(out, A1_LIT) <= 5 && count(out, A3_DARK) === count(out, A1_LIT),
      JSON.stringify(out.slice(0, 12)));
check('...and an inquiry every few seconds (2 or 3)', count(out, INQUIRY) >= 2 && count(out, INQUIRY) <= 3);

// Someone else answers: nothing. Akai answers, late: the lights once, then no
// more refresh while it keeps answering.
// (just after a refresh, so the next isn't due for a couple of seconds)
const afterRefresh = () => { for (let t = 0; t < 3000; t += 50) { run(50); if (has(took(), A1_LIT)) return; } };
afterRefresh();
ctl(rolandReply); run(100);
out = took(); check('a Roland Identity Reply: nothing', out.filter((m) => m[0] !== 0xf0).length === 0, JSON.stringify(out));
afterRefresh();
ctl(akaiReply); run(100);
out = took();
check('Akai\'s reply, late: every pad\'s light again', count(out, A1_LIT) === 1 && count(out, A2_Y) === 1 &&
      count(out, A3_DARK) === 1, JSON.stringify(out));
let lights = 0, asked = 0;
for (let t = 0; t < 9000; t += 100) {
  run(100);
  for (const m of took()) {
    if (m.join() === INQUIRY.join()) { asked++; ctl(akaiReply); }
    else if ((m[0] & 0xf0) === 0x90) lights++;
  }
}
check('...then, answering each inquiry, no more of the refresh', lights === 0 && asked >= 2, `${lights} lights, ${asked} inquiries`);

// The controller's state in the pedal's stream (EVENT 14: the editor shows it):
// answering, 2; it stops answering (gone, or the host stopped passing SysEx):
// 7 s on, 1 ("?": not known), and the refresh again.
const padsSaid = [];
const sub = core.link.subscribe((e) => { if (e.type === 'pads') padsSaid.push(e.value); });
for (let t = 0; t < 1000; t += 100) {
  run(100);
  for (const m of took()) if (m.join() === INQUIRY.join()) ctl(akaiReply);
}
await sub;
snap('answering');
check('the stream: the controller answering (2)', padsSaid.at(-1) === 2, JSON.stringify(padsSaid));
let again = 0;
for (let t = 0; t < 12000; t += 100) {
  run(100);
  for (const m of took()) if ((m[0] & 0xf0) === 0x90 && m[1] === 36) again++;
}
snap('not-answering');
check('...it stops answering: "?" (1) in the stream', padsSaid.at(-1) === 1, JSON.stringify(padsSaid));
check('...and the refresh again (every 2 s once 7 s from the last reply have gone: 2 to 5 times in 12 s)', again >= 2 && again <= 5, String(again));

// The pedal's output routed straight back into it (as Cubasis can): its color
// messages heard back aren't presses. The MPK on channel 7 (the channel a lit
// pad's color goes on, so an echo lands on the pad) and A1 on note 4 (an MPK
// mode's: a pad's note is what it sends).
{
  const d2 = mkdtempSync(join(tmpdir(), 'icap-padecho-'));
  const mpk = { name: 'MPK pads', channel: 7, pads: [{ id: 'a1', name: 'A1', note: 4 }, { id: 'a2', name: 'A2', note: 5 }] };
  writeFileSync(join(d2, 'echo.json'), JSON.stringify({
    icapn: 1, name: 'Echo',
    gear: { mpk, daw: { name: 'DAW', channel: 1, toggles: [{ id: 'rec', cc: 20 }] } },
    controls: [
      { kind: 'pad', gear: 'mpk', part: 'a1', on: { press: [{ op: 'toggle', gear: 'daw', part: 'rec' }] },
        light: { when: { on: 'daw', part: 'rec' }, color: 1 } },
      { kind: 'pad', gear: 'mpk', part: 'a2', light: { while: 'down', color: 8, off: 'off' } }],
  }));
  execFileSync(join(ROOT, 'build/rulesc'), ['upload', join(d2, 'echo.json'), join(d2, 'out')]);
  const c2 = newCore({
    uf2: readFileSync(join(HERE, 'icaptain-sim.uf2')),
    lcd: new ST7789(240, 240),
    store: { program: readFileSync(join(d2, 'out.rules')), config: readFileSync(join(d2, 'out.cfg')) },
  });
  rmSync(d2, { recursive: true, force: true });
  const run2 = (ms) => c2.runFor({ untilNs: c2.clock.nanos + ms * 1e6, maxWallMs: 60_000 });
  const heard = [];
  const looped = (ms) => {                              // everything it sends, back in at once
    for (let t = 0; t < ms; t += 10) {
      run2(10);
      for (const port of [0, PORT_CONTROLLERS]) {
        const m = c2.takeMidi(port);
        if (m.length) { heard.push(...messages(m)); c2.sendMidi(m, port); }
      }
    }
  };
  looped(3000);
  check('looped back: it boots, its lights and state go once', !c2.faulted && count(heard, [0xb0, 20, 0]) === 1, JSON.stringify(heard.slice(0, 10)));
  heard.length = 0;
  c2.sendMidi([0x96, 4, 100], PORT_CONTROLLERS); run2(40); c2.sendMidi([0x86, 4, 0], PORT_CONTROLLERS);
  looped(6000);
  const lit = [0x96, 4, 4];
  check('A1 pressed once: Record on once, never off (its light heard back on channel 7: no press)',
        count(heard, [0xb0, 20, 127]) === 1 && count(heard, [0xb0, 20, 0]) === 0, JSON.stringify(heard.slice(0, 12)));
  check('...its light, then only the refresh: no runaway (6 s: 2 to 5 times)',
        count(heard, lit) >= 2 && count(heard, lit) <= 5 && heard.filter((m) => (m[0] & 0xf0) === 0x90).length <= 12,
        JSON.stringify(heard.filter((m) => (m[0] & 0xf0) === 0x90)));
}

console.log(failed ? `${failed} FAILED` : 'all passed');
process.exitCode = failed ? 1 : 0;
exitWhenIdle();
