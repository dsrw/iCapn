// A MiniLab 3 beside the simulated pedal (CONTROLLERS.md): a fake MiniLab,
// its knobs' and fader's CCs sent in (core.sendMidi) as Cubasis would route
// them, and what the pedal sends it read back. A rig with a Muff (Level,
// Tone 0..10) and a MiniLab whose knob 1 and fader 1 move the Level and knob 2
// the Tone, its pad 2 Record on and off. Checks: the init and the pad's color
// (7-bit RGB, unlit at the rig's unlit brightness) at boot; a turn moving the
// Muff's knob (its CC) with the popup on the MiniLab's screen; relative and
// absolute knobs (the first absolute message only where it is); the pedal
// showing the knob 2 s after a turn, display only (Status on change, always;
// never off), a footswitch working meanwhile; the pedal's own knob editing and
// a switch's step popping up on the MiniLab; the fader picking the knob up
// only once it crosses it; the pad lit at 100%; a Device Inquiry, Arturia's
// reply after none: the init and the colors again, the stream's bit for it;
// and the pedal's output looped back into it: no turns, no runaway.
//   node sim/minilab_selftest.mjs                      (the emulator: needs build/rulesc, sim/icaptain-sim.uf2)
//   ICAP_SIM_ENGINE=host node sim/minilab_selftest.mjs   (the host engine)
//   PNG=/some/dir node sim/minilab_selftest.mjs        the pedal's knob view as a picture too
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
const PNG = process.env.PNG;

let failed = 0;
const check = (name, ok, extra = '') => { if (!ok) { failed++; console.log('FAIL', name, extra); } else console.log('ok  ', name); };

function rig({ encoding = 'relative', status = 'changes' } = {}) {
  return {
    icapn: 1, name: 'Lab',
    display: { status, log_midi: 'none' },   // (the home screen still: its MIDI log off)
    edit_knobs: { hold_ms: 1000 },
    gear: {
      muff: { name: 'Muff', channel: 2, knobs: [{ id: 'level', name: 'Level', cc: 20 },
                                                { id: 'tone', name: 'Tone', cc: 21, min: 0, max: 10 }] },
      lab: { name: 'MiniLab 3', channel: 1, controller: 'minilab3', encoding,
             dials: [{ id: 'k1', name: 'Knob 1', cc: 74 }, { id: 'k2', name: 'Knob 2', cc: 71 }],
             faders: [{ id: 'f1', name: 'Fader 1', cc: 82 }],
             pads: [{ id: 'p1', name: 'Pad 1', note: 36 }, { id: 'p2', name: 'Pad 2', note: 37 }] },
      daw: { name: 'DAW', channel: 3, toggles: [{ id: 'rec', cc: 30 }] } },
    controls: [
      { kind: 'dial', gear: 'lab', part: 'k1', knob: { gear: 'muff', part: 'level' } },
      { kind: 'dial', gear: 'lab', part: 'k2', knob: { gear: 'muff', part: 'tone' } },
      { kind: 'fader', gear: 'lab', part: 'f1', knob: { gear: 'muff', part: 'level' } },
      { kind: 'pad', gear: 'lab', part: 'p2', on: { press: [{ op: 'toggle', gear: 'daw', part: 'rec' }] },
        light: { when: { on: 'daw', part: 'rec' }, color: 1 } },
      { kind: 'switch', index: 1, edit_knobs: [{ gear: 'muff', part: 'level' }, { gear: 'muff', part: 'tone' }] },
      { kind: 'switch', index: 2, on: { press: [{ op: 'knob', gear: 'muff', part: 'level', value: 100 }] } }],
  };
}

function boot(doc) {
  const dir = mkdtempSync(join(tmpdir(), 'icap-minilab-'));
  writeFileSync(join(dir, 'lab.json'), JSON.stringify(doc));
  execFileSync(join(ROOT, 'build/rulesc'), ['upload', join(dir, 'lab.json'), join(dir, 'out')]);
  const lcd = new ST7789(240, 240);
  const core = newCore({
    uf2: readFileSync(join(HERE, 'icaptain-sim.uf2')),
    lcd,
    store: { program: readFileSync(join(dir, 'out.rules')), config: readFileSync(join(dir, 'out.cfg')) },
  });
  rmSync(dir, { recursive: true, force: true });
  const run = (ms) => core.runFor({ untilNs: core.clock.nanos + ms * 1e6, maxWallMs: 60_000 });
  return { core, lcd, run, took: () => messages(core.takeMidi()) };
}

// MIDI out as messages: [status, data...] each (a SysEx whole).
function messages(bytes) {
  const out = [];
  for (let k = 0; k < bytes.length;) {
    const b = bytes[k];
    if (b === 0xf0) { let e = k; while (e < bytes.length && bytes[e] !== 0xf7) e++; out.push(Array.from(bytes.slice(k, e + 1))); k = e + 1; }
    else if (b >= 0xf8) k++;
    else if ((b & 0xf0) === 0xc0 || (b & 0xf0) === 0xd0) { out.push(Array.from(bytes.slice(k, k + 2))); k += 2; }
    else if (b & 0x80) { out.push(Array.from(bytes.slice(k, k + 3))); k += 3; }
    else k++;
  }
  return out;
}
const has = (ms, m) => ms.some((x) => x.join() === m.join());
const count = (ms, m) => ms.filter((x) => x.join() === m.join()).length;
const cc = (ch, n, v) => [0xb0 + ch - 1, n, v];

// The MiniLab's messages (controllers.nim: community, unverified).
const HEADER = [0xf0, 0x00, 0x20, 0x6b, 0x7f, 0x42];
const INIT = [...HEADER, 0x02, 0x02, 0x40, 0x6a, 0x21, 0xf7];
const color = (place, r, g, b) => [...HEADER, 0x02, 0x02, 0x16, [0x34, 0x35][place], r, g, b, 0xf7];
const isMiniLab = (m) => m.length > 6 && HEADER.every((b, k) => m[k] === b);
// A popup: "<type> <bar> <line 1>|<line 2>" (type 3 knob, 4 fader).
function popup(m) {
  if (!(isMiniLab(m) && m[6] === 0x04 && m[9] === 0x1f)) return null;
  let k = 16, l1 = '', l2 = '';
  while (m[k] !== 0) l1 += String.fromCharCode(m[k++]);
  k += 2;
  while (m[k] !== 0) l2 += String.fromCharCode(m[k++]);
  return `${m[10]} ${m[12]} ${l1}|${l2}`;
}
const popups = (ms) => ms.map(popup).filter((p) => p);
const INQUIRY = [0xf0, 0x7e, 0x7f, 0x06, 0x01, 0xf7];
const ARTURIA_REPLY = [0xf0, 0x7e, 0x7f, 0x06, 0x02, 0x00, 0x20, 0x6b, 0x02, 0x00, 0x04, 0x00, 1, 0, 0, 0, 0xf7];
// Pad 2's red (palette 1, 0xFF2B2B) as 7-bit RGB: at 100%, and at the rig's unlit 10%
const P2_LIT = color(1, 0x7f, 0x15, 0x15), P2_UNLIT = color(1, 0x0d, 0x02, 0x02);

// How much of the screen differs from a picture taken before.
const shot = (lcd) => lcd.fb.slice();
function differs(lcd, before) {
  let n = 0;
  for (let i = 0; i < before.length; i += 4) if (lcd.fb[i] !== before[i] || lcd.fb[i + 1] !== before[i + 1] || lcd.fb[i + 2] !== before[i + 2]) n++;
  return n;
}

// --- relative knobs, Status on change (the default) ---------------------------------------
{
  const { core, lcd, run, took } = boot(rig());
  run(3000);
  check('boots', !core.faulted, core.faulted || '');
  let out = took();
  check('at boot: the MiniLab\'s init, then Pad 2\'s color (7-bit RGB, 10%)', has(out, INIT) && has(out, P2_UNLIT) &&
        out.findIndex((m) => m.join() === INIT.join()) < out.findIndex((m) => m.join() === P2_UNLIT.join()),
        JSON.stringify(out.filter(isMiniLab)));
  check('...only the pad with a control', !out.some((m) => isMiniLab(m) && m[6] === 0x02 && m[9] === 0x34));
  check('...and a Device Inquiry', has(out, INQUIRY));
  check('...and a popup, the first knob as it is (never shown)', popups(out).join() === '3 64 Muff Level|64', JSON.stringify(popups(out)));
  run(500); took();
  const rest = shot(lcd);
  if (PNG) writeFileSync(join(PNG, 'minilab-rest.png'), lcd.toPNG());

  core.sendMidi(cc(1, 74, 66)); run(60);              // knob 1: +2 (relative, 64 is still)
  out = took();
  check('knob 1 turned (+2): the Muff\'s Level, CC 20 on channel 2, from 64 to 66', has(out, cc(2, 20, 66)), JSON.stringify(out));
  check('...and its popup on the MiniLab: "Muff Level", the value, its bar', popups(out).at(-1) === '3 66 Muff Level|66',
        JSON.stringify(popups(out)));
  run(150);
  check('the pedal shows the knob (display only)', differs(lcd, rest) > 1500, String(differs(lcd, rest)));
  if (PNG) writeFileSync(join(PNG, 'minilab-view.png'), lcd.toPNG());
  core.sendMidi(cc(1, 74, 61)); run(60);              // -3
  out = took();
  check('turned back (-3): 63', has(out, cc(2, 20, 63)) && popups(out).at(-1) === '3 63 Muff Level|63', JSON.stringify(out));
  core.switchDown(1); run(60); core.switchUp(1); run(60);
  out = took();
  check('a footswitch while it shows: its step runs (Level 100), popping up on the MiniLab',
        has(out, cc(2, 20, 100)) && popups(out).at(-1) === '3 100 Muff Level|100', JSON.stringify(out));
  run(2300);
  if (PNG) writeFileSync(join(PNG, 'minilab-after.png'), lcd.toPNG());
  check('...2 s after the last turn: the pedal\'s home screen again', differs(lcd, rest) < 300, String(differs(lcd, rest)));

  // the 0..10 Tone: knob 2's 127 a turn spread over its range
  for (let k = 0; k < 10; k++) { core.sendMidi(cc(1, 71, 70)); run(20); }   // +6 ten times: 60 of 127
  out = took();
  check('knob 2 (+60 of 127) on the 0..10 Tone: from 5 to 9, step by step', has(out, cc(2, 21, 9)) && !has(out, cc(2, 21, 10)),
        JSON.stringify(out.filter((m) => m[0] === 0xb1)));
  check('...its popup\'s bar the value over the range (9 of 10: 114)', popups(out).at(-1) === '3 114 Muff Tone|9',
        JSON.stringify(popups(out)));
  run(2500); took();

  // The pedal's own knob editing: switch 1 held, the encoder.
  core.switchDown(0); run(1300);
  core.encoderTurn(1, 1); run(100);
  out = took();
  check('editing the Level on the pedal (the encoder): its CC, and the popup on the MiniLab',
        out.some((m) => m[0] === 0xb1 && m[1] === 20 && m[2] === 101) && popups(out).at(-1) === '3 101 Muff Level|101',
        JSON.stringify(out));
  core.sendMidi(cc(1, 74, 65)); run(100);
  out = took();
  check('...the MiniLab\'s knob while the pedal edits it: one value (102)', has(out, cc(2, 20, 102)), JSON.stringify(out));
  core.switchUp(0); run(100);
  core.switchDown(0); run(60); core.switchUp(0); run(400);   // done editing
  took();

  // The fader: soft takeover.
  core.sendMidi(cc(1, 82, 10)); run(60);
  out = took();
  check('fader 1 far below the Level (102): nothing yet', !out.some((m) => m[0] === 0xb1), JSON.stringify(out));
  check('...its popup says which way: "Move up to 102"', popups(out).at(-1) === '4 102 Muff Level|Move up to 102', JSON.stringify(popups(out)));
  core.sendMidi(cc(1, 82, 60)); run(60);
  check('...still below: nothing', !took().some((m) => m[0] === 0xb1));
  core.sendMidi(cc(1, 82, 110)); run(60);
  out = took();
  check('...it crosses the Level: picked up (110)', has(out, cc(2, 20, 110)), JSON.stringify(out));
  core.sendMidi(cc(1, 82, 90)); run(60);
  check('...and follows (90)', has(took(), cc(2, 20, 90)));

  // Pad 2: Record, lit at 100%.
  core.sendMidi([0x90, 37, 100]); run(60);
  out = took();
  check('Pad 2 pressed: Record on, and the pad lit red at 100% (7-bit RGB)', has(out, cc(3, 30, 127)) && has(out, P2_LIT),
        JSON.stringify(out));
  core.sendMidi([0x80, 37, 0]); run(60); took();

  // Nobody's answered the Device Inquiry: the colors again every couple of
  // seconds. Arturia's reply, after none: the init and the colors once more,
  // and the stream's bit for it; while it answers, no refresh.
  run(5000);
  out = took();
  check('no reply: the colors again every couple of seconds', count(out, P2_LIT) >= 1, JSON.stringify(out.filter(isMiniLab).length));
  const padsSaid = [];
  const sub = core.link.subscribe((e) => { if (e.type === 'pads') padsSaid.push(e.value); });
  core.sendMidi(ARTURIA_REPLY); run(100);
  out = took();
  check('Arturia\'s reply after none: the init and the colors again', has(out, INIT) && has(out, P2_LIT), JSON.stringify(out.filter(isMiniLab)));
  let refreshed = 0, asked = 0;
  for (let t = 0; t < 7000; t += 100) {
    run(100);
    for (const m of took()) {
      if (m.join() === INQUIRY.join()) { asked++; core.sendMidi(ARTURIA_REPLY); }
      else if (m.join() === P2_LIT.join() || m.join() === INIT.join()) refreshed++;
    }
  }
  await sub;
  check('...answering each inquiry: no refresh, no init', refreshed === 0 && asked >= 2, `${refreshed} sent, ${asked} inquiries`);
  check('...the stream: 1 + Arturia\'s bit (3)', padsSaid.at(-1) === 3, JSON.stringify(padsSaid));
}

// --- absolute knobs, Status always ---------------------------------------------------------
{
  const { core, lcd, run, took } = boot(rig({ encoding: 'absolute', status: 'always' }));
  run(3500); took();
  const rest = shot(lcd);
  core.sendMidi(cc(1, 74, 100)); run(60);
  let out = took();
  check('absolute: the first message after connecting only says where it is', !out.some((m) => m[0] === 0xb1), JSON.stringify(out));
  core.sendMidi(cc(1, 74, 103)); run(60);
  out = took();
  check('...then the change from it (+3): 67', has(out, cc(2, 20, 67)) && popups(out).at(-1) === '3 67 Muff Level|67', JSON.stringify(out));
  core.sendMidi(cc(1, 74, 90)); run(60);
  check('...(-13): 54', has(took(), cc(2, 20, 54)));
  run(150);
  check('Status always: the pedal shows the knob', differs(lcd, rest) > 1500, String(differs(lcd, rest)));
  run(2300);
  check('...and goes back', differs(lcd, rest) < 300, String(differs(lcd, rest)));
}

// --- Status off, and the output looped back ------------------------------------------------
{
  const { core, lcd, run } = boot(rig({ status: 'off' }));
  const heard = [];
  const looped = (ms) => {                             // everything it sends, back in at once
    for (let t = 0; t < ms; t += 10) {
      run(10);
      const m = core.takeMidi();
      if (m.length) { heard.push(...messages(m)); core.sendMidi(m); }
    }
  };
  looped(3500);
  check('looped back: it boots, sends its init once', !core.faulted && count(heard, INIT) === 1, JSON.stringify(heard.filter(isMiniLab).length));
  const rest = shot(lcd);
  heard.length = 0;
  core.sendMidi(cc(1, 74, 66));
  looped(150);
  check('Status off: a turn moves the knob, the pedal doesn\'t show it', has(heard, cc(2, 20, 66)) && differs(lcd, rest) < 300,
        String(differs(lcd, rest)));
  looped(3000);
  check('...its CC and popup heard back: no more turns, no runaway',
        heard.filter((m) => m[0] === 0xb1).length === 1 && popups(heard).length <= 2, JSON.stringify(heard.slice(0, 12)));
}

console.log(failed ? `${failed} FAILED` : 'all passed');
process.exitCode = failed ? 1 : 0;
exitWhenIdle();
