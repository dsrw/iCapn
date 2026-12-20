// The firmware running a document, as the editor's Play does: boot with what
// an upload of dsl/examples/snapshot-groups.json stores (`rulesc upload`), press
// switches, and check the MIDI it sends (read from its RAM tap: core.takeMidi);
// then MIDI in (core.sendMidi) to a switch that follows it.
//   node play_selftest.mjs        (needs ../build/rulesc and icaptain-sim.uf2)
//   ICAP_SIM_ENGINE=host node play_selftest.mjs   (on the host engine: ../build/host.wasm)
import { readFileSync, writeFileSync, mkdtempSync } from 'node:fs';
import { execFileSync } from 'node:child_process';
import { tmpdir } from 'node:os';
import { join, dirname } from 'node:path';
import { fileURLToPath } from 'node:url';
import { newCore } from './engine.mjs';
import { ST7789 } from './st7789.mjs';
import { exitWhenIdle } from './exit-when-idle.mjs';

const HERE = dirname(fileURLToPath(import.meta.url));
const ROOT = join(HERE, '..');
const out = join(mkdtempSync(join(tmpdir(), 'icap-play-')), 'doc');
execFileSync(join(ROOT, 'build/rulesc'), ['upload', join(ROOT, 'dsl/examples/snapshot-groups.json'), out]);
const core = newCore({
  uf2: readFileSync(join(HERE, 'icaptain-sim.uf2')),
  lcd: new ST7789(240, 240),
  store: { program: readFileSync(out + '.rules'), config: readFileSync(out + '.cfg') },
});
const run = (ms) => core.runFor({ untilNs: core.clock.nanos + ms * 1e6, maxWallMs: 60_000 });
const press = (i) => { core.switchDown(i); run(60); core.switchUp(i); run(200); return core.takeMidi(); };
const cc = (bytes) => { const m = {}; for (let k = 0; k + 2 < bytes.length; k += 3) if ((bytes[k] & 0xf0) === 0xb0) m[bytes[k + 1]] = bytes[k + 2]; return m; };

let failed = 0;
const check = (name, ok, extra = '') => { if (!ok) { failed++; console.log('FAIL', name, extra); } else console.log('ok  ', name); };

run(3000);
check('boots', !core.faulted, core.faulted || '');
core.takeMidi();
let m = cc(press(1));       // switch 2: the Chorus snapshot
check('chorus: drive and plexi on, delay and champ off', m[70] === 127 && m[51] === 127 && m[71] === 0 && m[50] === 0, JSON.stringify(m));
check('chorus leaves the reverb alone', !(72 in m));
m = cc(press(3));           // switch 4: reverb, by hand
check('reverb on', m[72] === 127, JSON.stringify(m));
m = cc(press(2));           // switch 3: its states go to the next (from Chorus, the last, where it starts: Verse)
check('next snapshot: verse', m[70] === 0 && m[71] === 127 && m[51] === 0 && m[50] === 127 && !(72 in m), JSON.stringify(m));

// An upload while it runs (core.upload, SysEx as an editor sends it): the pedal
// changes without a restart and keeps its state. The same rig with the reverb's
// light another color and a new piece of gear.
const doc1 = JSON.parse(readFileSync(join(ROOT, 'dsl/examples/snapshot-groups.json'), 'utf8'));
doc1.controls.find((c) => c.index === 4).light.color = 1;
doc1.gear.flanger = { name: 'Flanger', channel: 1, toggles: [{ id: 'on', cc: 73 }] };
const doc1Path = join(dirname(out), 'changed.json');
writeFileSync(doc1Path, JSON.stringify(doc1));
execFileSync(join(ROOT, 'build/rulesc'), ['upload', doc1Path, out + '1']);
const ledBefore = core.getLeds()[3];
const sent = core.upload({ program: readFileSync(out + '1.rules'), config: readFileSync(out + '1.cfg') });
run(1500);
const result = await sent;
check('an upload is taken while it runs', result.ok, JSON.stringify(result.replies.filter((r) => r.cmd !== 0x40)));
{ // once it's all in, the rig's state as it stands (FIRMWARE-CHANGES 73), each message once
  // (the new flanger's nowhere in the rig yet: nothing of it)
  const after = core.takeMidi(), ccs = [];
  for (let k = 0; k + 2 < after.length; k += 3) if ((after[k] & 0xf0) === 0xb0) ccs.push(after[k + 1]);
  const got = cc(after);
  check('it sends the rig\'s state, once, and its replies stay out of the MIDI', !after.includes(0xf0) &&
        ccs.length === new Set(ccs).size && got[72] === 127 && !(73 in got) && got[71] === 127 && got[70] === 0,
        JSON.stringify(after));
}
check('the reverb light shows its new color at once', core.getLeds()[3] !== ledBefore,
      `${ledBefore} -> ${core.getLeds()[3]}`);
m = cc(press(3));           // the reverb was on: kept, so this turns it off
check('the reverb stayed on', m[72] === 0, JSON.stringify(m));
m = cc(press(2));           // next snapshot: verse was current, so chorus
check('the snapshot switch stayed on verse', m[70] === 127 && m[51] === 127, JSON.stringify(m));

// Connecting the editor (core.link: pedal-link.mjs, the SysEx protocol an
// editor speaks to a real pedal, here over the sim's MIDI). Its requests
// resolve as the pedal runs: `settle` runs it until they do.
async function settle(p, ms = 3000, step = run) {
  let done = false, val, err;
  p.then((v) => { done = true; val = v; }, (e) => { done = true; err = e; });
  for (let t = 0; !done && t < ms; t += 10) { step(10); await new Promise((r) => setTimeout(r, 0)); }
  if (err) throw err;
  if (!done) throw new Error('the pedal did not answer');
  return val;
}
const screen = () => { let h = 2166136261; for (let i = 0; i < core.lcd.fb.length; i += 4) h = Math.imul(h ^ core.lcd.fb[i] ^ (core.lcd.fb[i + 1] << 8), 16777619); return h >>> 0; };
const link = core.link;
const info = await settle(link.readInfo());
const idHex = (s) => [...s].map((c) => c.charCodeAt(0).toString(16).padStart(2, '0')).join('');
check('who: the unique ID, the firmware, the rig', info.firmware.name === "iCap'n" && info.programFormat > 0 &&
      info.uniqueId === idHex(core.engine === 'host' ? 'ICAPHOST' : 'ICAPSIM1') && !info.rig.edited &&
      info.rig.version === info.rig.fingerprint, JSON.stringify(info));
const board = await settle(link.readBoard());
check('the board', board.switches.length === 10 && board.display.label_chars > 0, JSON.stringify(board));
const settings = await settle(link.readSettings());
check('the pedal\'s own settings', settings.brightness >= 0 && typeof settings.radio_on === 'boolean', JSON.stringify(settings));
await settle(link.writeSettings({ brightness: 55 }));
check('...written on their own', (await settle(link.readSettings())).brightness === 55 &&
      !(await settle(link.readInfo())).rig.edited);
const events = [];
await settle(link.subscribe((e) => events.push(e)));
run(100);
check('subscribed: the LEDs as they are', events.filter((e) => e.type === 'led').length === 10,
      JSON.stringify(events.map((e) => e.type)));
check('...and the program\'s memories', events.some((e) => e.type === 'state' && e.index === 0),
      JSON.stringify(events.filter((e) => e.type === 'state')));
events.length = 0;
core.takeMidi();
core.switchDown(3); run(60); core.switchUp(3); run(200);
check('a press on the pedal comes back: the switch, the MIDI it sent, its light',
      events.some((e) => e.type === 'switch' && e.index === 3 && e.down && !e.driven) &&
      events.some((e) => e.type === 'midi' && e.dir === 'out' && e.bytes[1] === 72) &&
      events.some((e) => e.type === 'led' && e.index === 3), JSON.stringify(events));
check('...and stays out of the MIDI', cc(core.takeMidi())[72] !== undefined);
events.length = 0;
core.sendMidi([0xB0, 20, 99]); run(50);
check('MIDI it hears comes back too', events.some((e) => e.type === 'midi' && e.dir === 'in' && e.ports[0] === 'usb' && e.bytes[2] === 99));
await settle(link.press(3)); run(60); await settle(link.release(3)); run(200);
check('the editor presses a switch: it plays', cc(core.takeMidi())[72] !== undefined &&
      events.some((e) => e.type === 'switch' && e.index === 3 && e.driven));
await settle(link.setMode('editing'));
events.length = 0;
const ledsBefore = core.getLeds().join();
await settle(link.press(3)); run(60); await settle(link.release(3)); run(60);
core.switchDown(1); run(60); core.switchUp(1); run(200);
check('editing: presses are reported, not played', events.filter((e) => e.type === 'switch').length === 4 &&
      !events.some((e) => e.type === 'midi' || e.type === 'led') && core.takeMidi().length === 0 &&
      core.getLeds().join() === ledsBefore, JSON.stringify(events));
const home = screen();
await settle(link.showScreen({ screen: 'control', kind: 'switch', index: 3 }));
run(500);
const shown = screen();
core.holdEncoder(1500); run(2000);
check('SHOW: the switch\'s settings, and a hold can\'t leave them', shown !== home && screen() === shown &&
      (await settle(link.readInfo())).locked);
await settle(link.setMode('playing'));
await settle(link.releaseScreen());
run(500);
core.takeMidi();
core.switchDown(3); run(60); core.switchUp(3); run(200);
check('released and playing again', cc(core.takeMidi())[72] !== undefined && !(await settle(link.readInfo())).locked);
await settle(link.unsubscribe());
events.length = 0;
core.switchDown(3); run(60); core.switchUp(3); run(200);
check('unsubscribed: quiet', events.length === 0);
core.takeMidi();

// MIDI in (core.sendMidi): a standard switch whose light follows its CC.
const doc2 = join(dirname(out), 'midi-in.json');
writeFileSync(doc2, JSON.stringify({ icapn: 1, name: 'MIDI in',
  gear: { drive: { name: 'Drive', channel: 1, toggles: [{ id: 'on', cc: 20 }] } },
  controls: [{ kind: 'switch', index: 1, label: 'DRV', on: { press: [{ op: 'toggle', gear: 'drive', part: 'on' }] },
    light: { when: { on: 'drive', part: 'on' }, color: 4 }, pedal: { feedback_mode: 'midi' } }] }));
execFileSync(join(ROOT, 'build/rulesc'), ['upload', doc2, out + '2']);
const core2 = newCore({ uf2: readFileSync(join(HERE, 'icaptain-sim.uf2')), lcd: { push() {} },
                        store: { config: readFileSync(out + '2.cfg') } });
const run2 = (ms) => core2.runFor({ untilNs: core2.clock.nanos + ms * 1e6, maxWallMs: 60_000 });
run2(1500);
const off = core2.getLeds()[0];
check('hears MIDI', core2.sendMidi([0xB0, 20, 127]));
run2(50);
const lit = core2.getLeds()[0];
core2.sendMidi([0xB0, 20, 0]);
run2(50);
check('a CC in lights the switch that follows it, and puts it out', lit !== off && core2.getLeds()[0] === off,
      `${off} -> ${lit} -> ${core2.getLeds()[0]}`);

// Editing a switch's knobs from the footswitches (FIRMWARE-CHANGES 32): hold
// switch 3, and switches 9 and 10 step the selected knob down and up; a minute
// without a press and it's over; holding the push (or the editor's button for it) backs
// out of it, staying home (the stream says "not home" while it lasts: a hold goes back).
const doc3 = join(dirname(out), 'knobs.json');
writeFileSync(doc3, JSON.stringify({ icapn: 1, name: 'Knobs',
  gear: { delay: { name: 'Delay', channel: 2, toggles: [{ id: 'on', cc: 20 }],
                   knobs: [{ id: 'mix', name: 'Mix', cc: 30 }, { id: 'time', name: 'Time', cc: 31 }] } },
  controls: [{ kind: 'switch', index: 3, label: 'DLY', on: { press: [{ op: 'toggle', gear: 'delay', part: 'on' }] },
    light: { when: { on: 'delay', part: 'on' }, color: 1 },
    edit_knobs: [{ gear: 'delay', part: 'mix' }, { gear: 'delay', part: 'time' }] }] }));
execFileSync(join(ROOT, 'build/rulesc'), ['upload', doc3, out + '3']);
const core3 = newCore({ uf2: readFileSync(join(HERE, 'icaptain-sim.uf2')), lcd: { push() {} },
                        store: { program: readFileSync(out + '3.rules'), config: readFileSync(out + '3.cfg') } });
const run3 = (ms) => core3.runFor({ untilNs: core3.clock.nanos + ms * 1e6, maxWallMs: 60_000 });
run3(2000);
const knobEvents = [], screens = [];
await settle(core3.link.subscribe((e) => {
  if (e.type === 'knobEdit') knobEvents.push(e);
  if (e.type === 'screen') screens.push(e.home);
}), 3000, run3);
core3.takeMidi();
core3.switchDown(2); run3(2300); core3.switchUp(2); run3(100);
check('holding a switch with knobs edits them', knobEvents.at(-1)?.switch === 2 && knobEvents.at(-1)?.knob === 0,
      JSON.stringify(knobEvents));
core3.takeMidi();
const leds3 = core3.getLeds();
check('...the arrows light, the rest are dark', leds3[8] === leds3[9] && leds3[9] !== leds3[0], JSON.stringify(leds3));
{ // over two blink periods (250 ms each way): the arrows never change; the held switch does
  const arrows = new Set(), held = new Set();
  for (let k = 0; k < 10; k++) { run3(100); const l = core3.getLeds(); arrows.add(l[8] + l[9]); held.add(l[2]); }
  check('...steady: only the held switch blinks', arrows.size === 1 && held.size === 2, JSON.stringify([[...arrows], [...held]]));
}
core3.switchDown(9); run3(60); core3.switchUp(9); run3(100);
const up = core3.takeMidi();
check('switch 10 steps the knob up', up.length === 3 && up[0] === 0xb1 && up[1] === 30 && up[2] === 65, JSON.stringify(up));
run3(30_000);
check('half a minute without a press: still editing', knobEvents.at(-1)?.switch === 2, JSON.stringify(knobEvents));
run3(30_500);
check('a minute without a press: editing ends', knobEvents.at(-1)?.switch === null, JSON.stringify(knobEvents));
core3.switchDown(9); run3(60); core3.switchUp(9); run3(100);
check('...and switch 10 is the rig\'s again', !core3.takeMidi().some((b, k) => k % 3 === 1 && b === 30));
core3.switchDown(2); run3(2300); core3.switchUp(2); run3(200);
check('editing again: the pedal says a hold goes back', knobEvents.at(-1)?.switch === 2 && screens.at(-1) === false,
      JSON.stringify({ knobEvents: knobEvents.slice(-2), screens }));
core3.holdEncoder(1500); run3(2000);
check('...holding the push ends it, and it stays home (no setup)', knobEvents.at(-1)?.switch === null && screens.at(-1) === true,
      JSON.stringify({ knobEvents: knobEvents.slice(-2), screens }));
core3.switchDown(2); run3(2300); core3.switchUp(2); run3(200);
await settle(core3.link.hold(), 3000, run3);
run3(300);
check('...the editor\'s hold button too', knobEvents.at(-1)?.switch === null && screens.at(-1) === true,
      JSON.stringify({ knobEvents: knobEvents.slice(-2), screens }));

// Rig patterns (FIRMWARE-CHANGES 35): the example rigs in dsl/v1/evals, on the firmware.
function boot(name, change = (d) => d) {
  const d = change(JSON.parse(readFileSync(join(ROOT, 'dsl/v1/evals', name + '.doc.json'), 'utf8')));
  const path = join(dirname(out), name + '.json');
  writeFileSync(path, JSON.stringify(d));
  execFileSync(join(ROOT, 'build/rulesc'), ['upload', path, out + name]);
  const c = newCore({ uf2: readFileSync(join(HERE, 'icaptain-sim.uf2')), lcd: { push() {} },
                      store: { program: readFileSync(out + name + '.rules'), config: readFileSync(out + name + '.cfg') } });
  const r = (ms) => c.runFor({ untilNs: c.clock.nanos + ms * 1e6, maxWallMs: 60_000 });
  r(2000);
  c.takeMidi();
  return [c, r];
}

// A MIDI lightshow: a note lights the switch it names, as bright as it's
// played, for 150 ms.
{
  const [c, r] = boot('lightshow');
  const dark = c.getLeds().join();
  c.sendMidi([0x90, 60, 100]); r(40);
  const lit = c.getLeds();
  check('lightshow: a note lights the switch it names (60: switch 5)', lit[4] !== dark.split(',')[4] &&
        lit.filter((x, k) => x !== dark.split(',')[k]).length === 1, `${dark} -> ${lit.join()}`);
  r(300);
  check('...and it fades', c.getLeds().join() === dark, c.getLeds().join());
}

// A screensaver, its 5 minutes cut to 5 s (from power-on): the lights chase; a touch stops it.
{
  const [c, r] = boot('screensaver', (d) => { d.timers[0].ms = 5000; return d; });
  r(200);
  const still = c.getLeds().join();
  r(1000);
  check('screensaver: not yet', c.getLeds().join() === still);
  const seen = new Set();
  for (let k = 0; k < 20; k++) { r(200); seen.add(c.getLeds().join()); }
  check('...then the lights chase', seen.size >= 5, `${seen.size} looks`);
  c.switchDown(1); r(60); c.switchUp(1); r(100);
  const m = cc(c.takeMidi());
  const after = c.getLeds().join();
  r(1000);
  check('a touch stops it (and the switch still does its own)', m[31] === 127 && c.getLeds().join() === after &&
        after.split(',').slice(2).join() === still.split(',').slice(2).join(), `${still} / ${after} ${JSON.stringify(m)}`);
}

// The same on its battery (FIRMWARE-CHANGES 36): no chase, the pedal goes
// dark; a touch puts its brightness back; plugged in, it chases again.
{
  const [c, r] = boot('screensaver', (d) => { d.timers[0].ms = 5000; return d; });
  const dark = (leds) => leds.every((x) => x === '#000000');
  c.setPower({ usb: false });
  // The battery's found by its probe a few seconds after boot; its power steps
  // start the 5 s again, then it sleeps.
  let at = 0;
  while (at < 15000 && !dark(c.getLeds())) { r(250); at += 250; }
  check('on the battery, 5 s untouched: dark', dark(c.getLeds()), `${at} ms: ${c.getLeds().join()}`);
  const asleep = new Set();
  for (let k = 0; k < 10; k++) { r(200); asleep.add(c.getLeds().join()); }
  check('...and stays dark: no chase', asleep.size === 1 && dark([...asleep][0].split(',')), [...asleep].join(' / '));
  c.switchDown(1); r(60); c.switchUp(1); r(100);
  const m = cc(c.takeMidi());
  check('a touch: the lights are back (and the switch does its own)', !dark(c.getLeds()) && m[31] === 127,
        `${c.getLeds().join()} ${JSON.stringify(m)}`);
  r(4000);
  c.setPower({ usb: true });
  r(1500);
  check('plugged in before it slept: still lit', !dark(c.getLeds()), c.getLeds().join());
  const seen = new Set();
  for (let k = 0; k < 25; k++) { r(200); seen.add(c.getLeds().join()); }
  check('...and on power, 5 s untouched: the chase', seen.size >= 5 && ![...seen].some((x) => dark(x.split(','))),
        `${seen.size} looks`);
}

// A staged hold: a tap toggles; held it's momentary; held 2 s a second effect
// comes in until it's let go.
{
  const [c, r] = boot('staged-hold');
  c.switchDown(0); r(150); c.switchUp(0); r(100);
  let m = cc(c.takeMidi());
  check('staged hold: a tap turns the drive on', m[30] === 127 && !(31 in m), JSON.stringify(m));
  c.switchDown(0); r(1000);
  m = cc(c.takeMidi());
  check('...held: off while held', m[30] === 0 && !(31 in m), JSON.stringify(m));
  r(1200);
  m = cc(c.takeMidi());
  check('...held 2 s: the boost comes in', m[31] === 127, JSON.stringify(m));
  c.switchUp(0); r(100);
  m = cc(c.takeMidi());
  check('...let go: the drive back on, the boost off', m[30] === 127 && m[31] === 0, JSON.stringify(m));
}

// The same with a double-tap on the switch: its press waits out the window
// (300 ms), but held still counts from the switch going down.
{
  const [c, r] = boot('staged-hold', (d) => {
    d.controls[0].on.doubletap = [{ op: 'turn', gear: 'boost', part: 'on', on: true }];
    return d;
  });
  c.switchDown(0); r(1900);
  let m = cc(c.takeMidi());
  check('staged hold with a double-tap: the press, after the window', m[30] === 127 && !(31 in m), JSON.stringify(m));
  r(200);
  m = cc(c.takeMidi());
  check('...held 2 s: the boost comes in at 2 s, not 2.3', m[31] === 127, JSON.stringify(m));
  c.switchUp(0); r(100);
  m = cc(c.takeMidi());
  check('...let go: the boost off', m[31] === 0, JSON.stringify(m));
  c.switchDown(0); r(700); c.switchUp(0); r(100);
  const b = c.takeMidi();
  check('...held 0.7 s (its hold is 0.5): momentary, the drive on and off again',
        b.length === 6 && b[1] === 30 && b[2] === 127 && b[4] === 30 && b[5] === 0, JSON.stringify(b));
}

console.log(failed ? `${failed} failed` : 'all passed');
exitWhenIdle(failed ? 1 : 0);
