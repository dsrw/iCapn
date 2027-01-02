// A MiniLab 3 beside the simulated pedal (CONTROLLERS.md): a fake MiniLab that
// behaves as the owner's did in DAW mode (2026-12-26), its knobs', fader's and
// pads' messages sent in on the pedal's Controllers port (CONTROLLERS.md, "Where it
// goes") as Cubasis would route them, and what the pedal sends it there taken as the
// MiniLab would take it (none of it on the main port):
//   - its knobs absolute, its own 0..127 from 0, past either end sending the end
//     again; knobs and faders on channel 1 (CC 86, 87; fader 1 CC 14), pads on 10;
//   - the init answered with its bank report and its own "Bank A" popup, which
//     covers its screen for a moment: popups and text sent then are lost;
//   - a popup shown only in answer to one of its knob or fader messages (sent
//     within POPUP_WINDOW_MS of it), never otherwise; plain text any time.
// A rig with a Muff (Level, Tone 0..10) and the MiniLab, whose knob 1 and fader
// 1 move the Level and knob 2 the Tone, its pad 2 Record on and off. Checks: at
// boot the pad's color and the init, the rig's name as text once its popup's
// gone; turns moving the Muff's knob (its CC), each answered with a popup at
// once; past its bottom, each 0 again a step on, and back up at once; the pedal
// showing the knob 2 s after a turn, display only (Status on change, always;
// never off), a footswitch working meanwhile; a footswitch's step and the
// pedal's own knob editing as the MiniLab's text, then its resting text 2 s on;
// the fader picking the knob up only once it crosses it; the pad on its channel
// 10 (not 1), lit at 100%; Arturia's reply after none: the init and the colors
// again; a relative MiniLab; the pedal's output looped back into it; and its
// controls the same as the pedal's (CONTROLLERS.md, "The same as"): a pad as a
// footswitch (its step, its LED), a held pad's knob editing turned by the MiniLab's
// encoder as the pedal's, a knob and a fader against expression jack 1 (the jack
// itself rocked winning), Setup by the encoder's hold.
// Throughout, nothing the pedal sends the fake is lost (a popup unasked, text
// under its init's popup).
//   node sim/minilab_selftest.mjs                      (the emulator: needs build/rulesc, sim/icaptain-sim.uf2)
//   ICAP_SIM_ENGINE=host node sim/minilab_selftest.mjs   (the host engine)
//   PNG=/some/dir node sim/minilab_selftest.mjs        the pedal's knob view as a picture too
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
const PNG = process.env.PNG;

let failed = 0;
const check = (name, ok, extra = '') => { if (!ok) { failed++; console.log('FAIL', name, extra); } else console.log('ok  ', name); };

// The MiniLab 3's DAW mode, as the owner's sent it (controllers.nim).
const KNOB_CCS = [86, 87], FADER_CC = 14, PAD_NOTES = [36, 37], CH = 1, PAD_CH = 10;

// A knob (or a controller's knob, fader or encoder) turning a gear knob, as an expression pedal's step.
const turns = (gear, part) => ({ op: 'knob', gear, part, value: { input: 'position' } });

function rig({ encoding = 'absolute', status = 'changes' } = {}) {
  const lab = { name: 'MiniLab 3', channel: CH, pad_channel: PAD_CH, controller: 'minilab3',
                dials: [{ id: 'k1', name: 'Knob 1', cc: KNOB_CCS[0] }, { id: 'k2', name: 'Knob 2', cc: KNOB_CCS[1] }],
                faders: [{ id: 'f1', name: 'Fader 1', cc: FADER_CC }],
                pads: [{ id: 'p1', name: 'Pad 1', note: PAD_NOTES[0] }, { id: 'p2', name: 'Pad 2', note: PAD_NOTES[1] }] };
  if (encoding !== 'absolute') lab.encoding = encoding;
  return {
    icapn: 1, name: 'Lab',
    display: { status, log_midi: 'none' },   // (the home screen still: its MIDI log off)
    hold_ms: 1000,
    gear: {
      muff: { name: 'Guitar', channel: 2, knobs: [{ id: 'level', name: 'Muff Level', cc: 20 },   // (named as
                                                  { id: 'tone', name: 'Muff Tone', cc: 21, min: 0, max: 10 }],  // the pedal's knob screen names it)
             toggles: [{ id: 'on', cc: 22 }] },
      lab,
      daw: { name: 'DAW', channel: 3, toggles: [{ id: 'rec', cc: 30 }] } },
    controls: [
      { kind: 'dial', gear: 'lab', part: 'k1', on: { change: [turns('muff', 'level')] } },
      { kind: 'dial', gear: 'lab', part: 'k2', on: { change: [turns('muff', 'tone')] } },
      { kind: 'fader', gear: 'lab', part: 'f1', on: { change: [turns('muff', 'level')] } },
      { kind: 'pad', gear: 'lab', part: 'p2', on: { press: [{ op: 'toggle', gear: 'daw', part: 'rec' }] },
        light: { when: { on: 'daw', part: 'rec' }, color: 1 } },
      { kind: 'switch', index: 1, on: { press: [{ op: 'turn', gear: 'muff', part: 'on', on: true }] },  // (its knobs to edit: those of gear it acts on)
      edit_knobs: [{ gear: 'muff', part: 'level' }, { gear: 'muff', part: 'tone' }] },
      { kind: 'switch', index: 2, on: { press: [{ op: 'knob', gear: 'muff', part: 'level', value: 100 }] } }],
  };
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

// The MiniLab's messages (controllers.nim).
const HEADER = [0xf0, 0x00, 0x20, 0x6b, 0x7f, 0x42];
const INIT = [...HEADER, 0x02, 0x02, 0x40, 0x6a, 0x21, 0xf7];
const BANK_REPORT = (bank) => [...HEADER, 0x02, 0x00, 0x40, 0x63, bank, 0xf7];
const color = (place, r, g, b) => [...HEADER, 0x02, 0x02, 0x16, [0x34, 0x35][place], r, g, b, 0xf7];
const isMiniLab = (m) => m.length > 6 && HEADER.every((b, k) => m[k] === b);
const INQUIRY = [0xf0, 0x7e, 0x7f, 0x06, 0x01, 0xf7];
const ARTURIA_REPLY = [0xf0, 0x7e, 0x7f, 0x06, 0x02, 0x00, 0x20, 0x6b, 0x02, 0x00, 0x04, 0x04, 0x45, 0x00, 0x02, 0x01, 0xf7];
// Pad 2's red (palette 1, 0xFF2B2B) as 7-bit RGB: at 100%, and at the rig's off 10%
const P2_LIT = color(1, 0x7f, 0x15, 0x15), P2_OFF = color(1, 0x0d, 0x02, 0x02);

function lines(m, k) {
  let l1 = '', l2 = '';
  while (m[k] !== 0) l1 += String.fromCharCode(m[k++]);
  k += 2;
  while (m[k] !== 0) l2 += String.fromCharCode(m[k++]);
  return `${l1}|${l2}`;
}
// A popup "<type> <bar> <line 1>|<line 2>" (type 3 knob, 4 fader), plain text "<line 1>|<line 2>".
const popupOf = (m) => (isMiniLab(m) && m[6] === 0x04 && m[9] === 0x1f ? `${m[10]} ${m[12]} ${lines(m, 16)}` : null);
const textOf = (m) => (isMiniLab(m) && m[6] === 0x04 && m[9] === 0x01 ? lines(m, 10) : null);

const POPUP_WINDOW_MS = 10;   // a popup within this of its knob's message shows (the owner's: within 1 ms)
const INIT_COVER_MS = 1200;   // its "Bank A" popup after an init covers what's sent meanwhile

// The fake MiniLab: what it sends the pedal, and what the pedal's messages do to it.
class MiniLab {
  constructor(core) {
    this.core = core;
    this.knobs = [0, 0];           // (DAW mode starts each at 0)
    this.turnedAt = -1e9;
    this.initAt = null;
    this.text = null;              // the plain text it shows
    this.popups = [];              // the popups it showed
    this.texts = [];               // the plain text it took, in order
    this.lost = [];                // what it didn't show (a popup unasked; anything under its init's popup)
    this.inits = 0;
    this.onMain = [];              // its SysEx on the main port (never)
  }
  now() { return this.core.clock.nanos / 1e6; }
  hear(m) {
    if (!isMiniLab(m)) return;
    const t = this.now();
    if (m.join() === INIT.join()) {
      this.inits++;
      this.initAt = t;
      this.send(BANK_REPORT(0));                  // (and its own "Bank A" popup)
      return;
    }
    const p = popupOf(m), x = textOf(m);
    if (p === null && x === null) return;        // (a color)
    const covered = this.initAt === null || t - this.initAt < INIT_COVER_MS;
    if (covered) { this.lost.push(`${p ?? 'text ' + x} at ${Math.round(t)} (${this.initAt === null ? 'no init' : 'under its init'})`); return; }
    if (p !== null) {
      if (t - this.turnedAt > POPUP_WINDOW_MS) { this.lost.push(`${p} at ${Math.round(t)} (unasked)`); return; }
      this.popups.push(p);
    } else { this.text = x; this.texts.push(x); }
  }
  send(m) { this.core.sendMidi(m, PORT_CONTROLLERS); }
  take() {                          // what went out (both ports'); the MiniLab hears its port's
    const main = messages(this.core.takeMidi());
    this.onMain.push(...main.filter(isMiniLab));
    for (const m of main) this.out.push(m);
    for (const m of messages(this.core.takeMidi(PORT_CONTROLLERS))) { this.out.push(m); this.hear(m); }
  }
  turn(k, clicks) {                // a knob turned, a message a click (its end again, past it)
    const dir = Math.sign(clicks);
    const sent = [];
    for (let n = 0; n < Math.abs(clicks); n++) {
      this.knobs[k] = Math.max(0, Math.min(127, this.knobs[k] + dir));
      this.send(cc(CH, KNOB_CCS[k], this.knobs[k]));
      this.turnedAt = this.now();
      sent.push(this.knobs[k]);
      this.step(15);
    }
    return sent;
  }
  fader(v) { this.send(cc(CH, FADER_CC, v)); this.turnedAt = this.now(); this.step(15); }
  pad(n, down, ch = PAD_CH) { this.send(down ? [0x90 + ch - 1, PAD_NOTES[n], 100] : [0x80 + ch - 1, PAD_NOTES[n], 0]); }
  // run the pedal `ms`, 1 ms at a time (when each message went matters), the
  // MiniLab hearing what it sends; what went out kept for the checks
  step(ms) {
    for (let t = 0; t < ms; t++) {
      this.core.runFor({ untilNs: this.core.clock.nanos + 1e6, maxWallMs: 60_000 });
      this.take();
    }
  }
  run(ms) {                         // the same, 10 ms at a time (nothing turned meanwhile)
    for (let t = 0; t < ms; t += 10) {
      this.core.runFor({ untilNs: this.core.clock.nanos + 10e6, maxWallMs: 60_000 });
      this.take();
    }
  }
  took() { const o = this.out; this.out = []; return o; }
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
  const lab = new MiniLab(core);
  lab.out = [];
  return { core, lcd, lab };
}

// How much of the screen differs from a picture taken before.
const shot = (lcd) => lcd.fb.slice();
function differs(lcd, before) {
  let n = 0;
  for (let i = 0; i < before.length; i += 4) if (lcd.fb[i] !== before[i] || lcd.fb[i + 1] !== before[i + 1] || lcd.fb[i + 2] !== before[i + 2]) n++;
  return n;
}

// --- the MiniLab as it is (absolute knobs), Status on change (the default) ---------------
{
  const { core, lcd, lab } = boot(rig());
  lab.run(1000);
  check('boots', !core.faulted, core.faulted || '');
  let out = lab.took();
  check('at boot: Pad 2\'s color (7-bit RGB, 10%) and the MiniLab\'s init, once', has(out, P2_OFF) && count(out, INIT) === 1,
        JSON.stringify(out.filter(isMiniLab)));
  check('...only the pad with a control', !out.some((m) => isMiniLab(m) && m[6] === 0x02 && m[9] === 0x34));
  check('...and a Device Inquiry', has(out, INQUIRY));
  check('...nothing to its screen while its init\'s popup shows', !out.some((m) => popupOf(m) || textOf(m)),
        JSON.stringify(out.map((m) => popupOf(m) ?? textOf(m)).filter((x) => x)));
  lab.run(1500);
  check('...then the rig\'s name, as text', lab.text === 'Lab|' && lab.texts.length === 1, JSON.stringify(lab.texts));
  lab.took();
  const rest = shot(lcd);
  if (PNG) writeFileSync(join(PNG, 'minilab-rest.png'), lcd.toPNG());

  let sent = lab.turn(0, 3);                            // knob 1 right, 3 clicks: 1, 2, 3
  out = lab.took();
  check('knob 1 turned (1, 2, 3): the first where it is, then the Muff\'s Level +2 (CC 20 on channel 2)',
        sent.join() === '1,2,3' && has(out, cc(2, 20, 65)) && has(out, cc(2, 20, 66)) && !has(out, cc(2, 20, 67)),
        JSON.stringify(out.filter((m) => m[0] === 0xb1)));
  check('...each message answered with its popup, shown: "Muff Level", the value, its bar',
        lab.popups.join() === '3 64 Muff Level|64,3 65 Muff Level|65,3 66 Muff Level|66', JSON.stringify(lab.popups));
  lab.run(150);
  check('the pedal shows the knob (display only)', differs(lcd, rest) > 1500, String(differs(lcd, rest)));
  if (PNG) writeFileSync(join(PNG, 'minilab-view.png'), lcd.toPNG());
  sent = lab.turn(0, -6);                               // back: 2, 1, 0, then 0 again twice (its bottom)
  out = lab.took();
  check('turned left past its bottom (2, 1, 0, 0, 0, 0): each 0 again a step down, 66 to 60',
        sent.join() === '2,1,0,0,0,0' && has(out, cc(2, 20, 60)) && !has(out, cc(2, 20, 59)), JSON.stringify(out.filter((m) => m[0] === 0xb1)));
  sent = lab.turn(0, 1);
  check('...and right (1): up at once (61)', has(lab.took(), cc(2, 20, 61)) && lab.popups.at(-1) === '3 61 Muff Level|61',
        JSON.stringify(lab.popups.slice(-2)));
  lab.popups.length = 0;
  core.switchDown(1); lab.run(60); core.switchUp(1); lab.run(60);
  out = lab.took();
  check('a footswitch while it shows: its step runs (Level 100), on the MiniLab as text (not a popup it\'d not show)',
        has(out, cc(2, 20, 100)) && lab.text === 'Muff Level|100' && !out.some(popupOf), JSON.stringify(lab.texts.slice(-2)));
  lab.run(2300);
  if (PNG) writeFileSync(join(PNG, 'minilab-after.png'), lcd.toPNG());
  check('...2 s on: the pedal\'s home screen again, and the MiniLab\'s the rig\'s name', differs(lcd, rest) < 300 && lab.text === 'Lab|',
        `${differs(lcd, rest)} ${lab.text}`);

  // the 0..10 Tone: knob 2's 127 a turn spread over its range
  lab.turn(1, 1);                                       // (where it is)
  lab.turn(1, 50);                                      // +50 of 127: its position from 64 (the Tone's 5) to 114
  out = lab.took();
  check('knob 2 (+50 of 127) on the 0..10 Tone: from 5 to 9, step by step', has(out, cc(2, 21, 9)) && !has(out, cc(2, 21, 10)),
        JSON.stringify(out.filter((m) => m[0] === 0xb1)));
  check('...its popup\'s bar the value over the range (9 of 10: 114)', lab.popups.at(-1) === '3 114 Muff Tone|9',
        JSON.stringify(lab.popups.slice(-1)));
  lab.run(150);
  {                                                     // (switch 1 edits it second: teal, not the first's orange)
    const near = (rgb) => { let n = 0; for (let i = 0; i < lcd.fb.length; i += 4)
      if (Math.abs(lcd.fb[i] - (rgb >> 16)) < 24 && Math.abs(lcd.fb[i + 1] - ((rgb >> 8) & 255)) < 24 && Math.abs(lcd.fb[i + 2] - (rgb & 255)) < 24) n++;
      return n; };
    const teal = near(0x00c8b4), orange = near(0xff7a00);
    check('...the pedal shows it in its color as editing it there does (switch 1\'s second knob: teal)', teal > 100 && orange < teal / 4,
          `teal ${teal}, orange ${orange}`);
  }
  lab.run(2500); lab.took();

  // The pedal's own knob editing: switch 1 held, the encoder.
  core.switchDown(0); lab.run(1300);
  core.encoderTurn(1, 1); lab.run(100);
  out = lab.took();
  check('editing the Level on the pedal (the encoder): its CC, and the MiniLab\'s text',
        out.some((m) => m[0] === 0xb1 && m[1] === 20 && m[2] === 101) && lab.text === 'Muff Level|101', JSON.stringify(lab.texts.slice(-2)));
  lab.turn(0, 1);                                       // (knob 1 at 2: +1)
  out = lab.took();
  check('...the MiniLab\'s knob while the pedal edits it: one value (102), its popup', has(out, cc(2, 20, 102)) &&
        lab.popups.at(-1) === '3 102 Muff Level|102', JSON.stringify(out));
  core.switchUp(0); lab.run(100);
  core.switchDown(0); lab.run(60); core.switchUp(0); lab.run(400);   // done editing
  lab.took();

  // The fader: soft takeover.
  lab.fader(10);
  out = lab.took();
  check('fader 1 far below the Level (102): nothing yet', !out.some((m) => m[0] === 0xb1), JSON.stringify(out));
  check('...its popup says which way: "Move up to 102"', lab.popups.at(-1) === '4 102 Muff Level|Move up to 102', JSON.stringify(lab.popups.slice(-1)));
  lab.fader(60);
  check('...still below: nothing', !lab.took().some((m) => m[0] === 0xb1));
  lab.fader(110);
  out = lab.took();
  check('...it crosses the Level: picked up (110)', has(out, cc(2, 20, 110)) && lab.popups.at(-1) === '4 110 Muff Level|110', JSON.stringify(out));
  lab.fader(90);
  check('...and follows (90)', has(lab.took(), cc(2, 20, 90)));

  // Pad 2: Record, lit at 100%; on its channel (10), not the knobs' (1).
  lab.pad(1, true, CH); lab.run(60); lab.pad(1, false, CH); lab.run(60);
  check('Pad 2\'s note on channel 1: not the pad (nothing)', !lab.took().some((m) => m[0] === 0xb2));
  lab.pad(1, true); lab.run(60);
  out = lab.took();
  check('Pad 2 pressed (channel 10): Record on, and the pad lit red at 100% (7-bit RGB)', has(out, cc(3, 30, 127)) && has(out, P2_LIT),
        JSON.stringify(out));
  lab.pad(1, false); lab.run(60); lab.took();

  // Nobody's answered the Device Inquiry: the colors again every couple of
  // seconds. Arturia's reply, after none: the init and the colors once more,
  // the text after its popup, and the stream's bit for it; while it answers, no refresh.
  lab.run(5000);
  out = lab.took();
  check('no reply: the colors again every couple of seconds', count(out, P2_LIT) >= 1, String(out.filter(isMiniLab).length));
  const padsSaid = [];
  const sub = core.link.subscribe((e) => { if (e.type === 'pads') padsSaid.push(e.value); });
  const textsBefore = lab.texts.length;
  lab.send(ARTURIA_REPLY); lab.run(100);
  out = lab.took();
  check('Arturia\'s reply after none: the init and the colors again', has(out, INIT) && has(out, P2_LIT), JSON.stringify(out.filter(isMiniLab)));
  let refreshed = 0, asked = 0;
  for (let t = 0; t < 7000; t += 100) {
    lab.run(100);
    for (const m of lab.took()) {
      if (m.join() === INQUIRY.join()) { asked++; lab.send(ARTURIA_REPLY); }
      else if (m.join() === P2_LIT.join() || m.join() === INIT.join()) refreshed++;
    }
  }
  await sub;
  check('...its text again once its popup\'s gone', lab.texts.length === textsBefore + 1 && lab.text === 'Lab|', JSON.stringify(lab.texts.slice(textsBefore)));
  check('...answering each inquiry: no refresh, no init', refreshed === 0 && asked >= 2, `${refreshed} sent, ${asked} inquiries`);
  check('...the stream: 1 + Arturia\'s bit (3)', padsSaid.at(-1) === 3, JSON.stringify(padsSaid));
  check('nothing the pedal sent the MiniLab was lost (a popup unasked, text under its init\'s popup)', lab.lost.length === 0,
        JSON.stringify(lab.lost));
  check('...all of it on the Controllers port: none on the main one', lab.inits >= 1 && lab.onMain.length === 0, String(lab.onMain.length));
}

// --- a relative MiniLab, Status always -----------------------------------------------------
{
  const { core, lcd, lab } = boot(rig({ encoding: 'relative', status: 'always' }));
  lab.run(3000); lab.took();
  const rest = shot(lcd);
  lab.send(cc(CH, KNOB_CCS[0], 67)); lab.turnedAt = lab.now(); lab.step(15);   // +3 (64 is still)
  let out = lab.took();
  check('relative: +3 from the start (64): 67', has(out, cc(2, 20, 67)) && lab.popups.at(-1) === '3 67 Muff Level|67', JSON.stringify(out));
  lab.send(cc(CH, KNOB_CCS[0], 51)); lab.turnedAt = lab.now(); lab.step(15);   // -13
  check('...(-13): 54', has(lab.took(), cc(2, 20, 54)));
  lab.run(150);
  check('Status always: the pedal shows the knob', differs(lcd, rest) > 1500, String(differs(lcd, rest)));
  lab.run(2300);
  check('...and goes back', differs(lcd, rest) < 300, String(differs(lcd, rest)));
  check('...nothing lost', lab.lost.length === 0, JSON.stringify(lab.lost));
}

// --- Status off, and the output looped back ------------------------------------------------
{
  const { core, lcd, lab } = boot(rig({ status: 'off' }));
  const heard = [];
  const looped = (ms) => {                             // everything it sends, back in at once
    for (let t = 0; t < ms; t += 10) {
      core.runFor({ untilNs: core.clock.nanos + 10e6, maxWallMs: 60_000 });
      for (const port of [0, PORT_CONTROLLERS]) {
        const m = core.takeMidi(port);
        if (m.length) { heard.push(...messages(m)); core.sendMidi(m, port); }
      }
    }
  };
  looped(3500);
  check('looped back: it boots, sends its init once', !core.faulted && count(heard, INIT) === 1, String(heard.filter(isMiniLab).length));
  const rest = shot(lcd);
  heard.length = 0;
  lab.send(cc(CH, KNOB_CCS[0], 1));                    // where it is
  lab.send(cc(CH, KNOB_CCS[0], 3));                    // +2
  looped(150);
  check('Status off: a turn moves the knob, the pedal doesn\'t show it', has(heard, cc(2, 20, 66)) && differs(lcd, rest) < 300,
        String(differs(lcd, rest)));
  looped(3000);
  check('...its CC and popups heard back: no more turns, no runaway',
        heard.filter((m) => m[0] === 0xb1).length === 1 && heard.filter(popupOf).length <= 2 && heard.filter(textOf).length <= 2,
        JSON.stringify(heard.slice(0, 12)));
}

// --- its controls the same as the pedal's (CONTROLLERS.md, "The same as") -------------------
{
  const doc = rig();
  doc.gear.lab.encoders = [{ id: 'enc', name: 'Encoder', cc: 28, push_cc: 118 }];
  doc.gear.amp = { name: 'Amp', channel: 4, knobs: [{ id: 'vol', name: 'Volume', cc: 7 }] };
  doc.controls = [
    { kind: 'switch', index: 1, on: { press: [{ op: 'turn', gear: 'muff', part: 'on', on: true }] },  // (its knobs to edit: those of gear it acts on)
      edit_knobs: [{ gear: 'muff', part: 'level' }, { gear: 'muff', part: 'tone' }] },
    { kind: 'switch', index: 3, on: { press: [{ op: 'toggle', gear: 'daw', part: 'rec' }] },
      light: { when: { on: 'daw', part: 'rec' }, color: 1 } },
    { kind: 'expression', index: 1, on: { change: [turns('amp', 'vol')] } },
    { kind: 'pad', gear: 'lab', part: 'p1', same_as: { kind: 'switch', index: 3 } },
    { kind: 'pad', gear: 'lab', part: 'p2', same_as: { kind: 'switch', index: 1 } },
    { kind: 'dial', gear: 'lab', part: 'k1', same_as: { kind: 'expression', index: 1 } },
    { kind: 'dial', gear: 'lab', part: 'k2', on: { change: [turns('amp', 'vol')] } },   // (the Volume's own too)
    { kind: 'fader', gear: 'lab', part: 'f1', same_as: { kind: 'expression', index: 1 } },
    { kind: 'encoder', gear: 'lab', part: 'enc', same_as: { kind: 'encoder' } }];
  const { core, lcd, lab } = boot(doc);
  const P1_LIT = color(0, 0x7f, 0x15, 0x15), P1_OFF = color(0, 0x0d, 0x02, 0x02);
  const screens = [];
  const sub = core.link.subscribe((e) => { if (e.type === 'screen') screens.push(e.home); });
  lab.run(3000);
  await sub;
  let out = lab.took();
  check('same as: boots; Pad 1 as footswitch 3\'s LED, off', !core.faulted && has(out, P1_OFF), JSON.stringify(out.filter(isMiniLab)));
  lab.pad(0, true); lab.run(60); lab.pad(0, false); lab.run(100);
  out = lab.took();
  check('Pad 1 pressed: footswitch 3\'s step (Record on), and the pad lit as its LED', has(out, cc(3, 30, 127)) && has(out, P1_LIT),
        JSON.stringify(out));
  core.switchDown(2); lab.run(60); core.switchUp(2); lab.run(100);
  out = lab.took();
  check('...footswitch 3 itself: Record off, the pad off again', has(out, cc(3, 30, 0)) && has(out, P1_OFF), JSON.stringify(out));

  lab.pad(1, true); lab.run(1300);                      // Pad 2 held: footswitch 1's knob editing
  out = lab.took();
  check('Pad 2 held (footswitch 1 edits knobs): its LED, the knob editing\'s, on the pad',
        out.some((m) => isMiniLab(m) && m[6] === 0x02 && m[9] === 0x35), JSON.stringify(out.filter(isMiniLab)));
  lab.pad(1, false); lab.run(100);
  lab.send(cc(CH, 28, 65)); lab.run(100);               // the MiniLab's encoder: the pedal's, editing the Level
  out = lab.took();
  check('...the MiniLab\'s encoder, the same as the pedal\'s, turns the knob it edits (64 to 65)', has(out, cc(2, 20, 65)),
        JSON.stringify(out.filter((m) => !isMiniLab(m))));
  lab.pad(1, true); lab.run(60); lab.pad(1, false); lab.run(400);   // tapped again: done
  lab.send(cc(CH, 28, 65)); lab.run(100);
  check('...done (Pad 2 tapped): the encoder no longer turns it', !lab.took().some((m) => m[0] === 0xb1));

  lab.knobs[0] = 10; lab.send(cc(CH, KNOB_CCS[0], 10)); lab.turnedAt = lab.now(); lab.step(15);   // where it is
  lab.knobs[0] = 30; lab.send(cc(CH, KNOB_CCS[0], 30)); lab.turnedAt = lab.now(); lab.step(30);   // +20
  out = lab.took();
  check('knob 1, the same as jack 1: +20 moves the jack from heel (0) to 20, which turns the Amp\'s Volume',
        has(out, cc(4, 7, 20)) && !has(out, cc(4, 7, 30)), JSON.stringify(out.filter((m) => !isMiniLab(m))));
  check('...its popup: the knob the jack turns, as the pedal names it', lab.popups.at(-1) === '3 20 Volume|20', JSON.stringify(lab.popups.slice(-2)));
  check('...and no text for it after its popup, though knob 2 turns the Volume too (the popup said it)',
        !lab.texts.some((t) => /^Volume\|/.test(t)), JSON.stringify(lab.texts.slice(-3)));
  core.setExpression(0, 1); lab.run(200);               // the jack itself, rocked to the toe: it wins
  out = lab.took();
  check('...the jack itself rocked (127): it sets the Volume', has(out, cc(4, 7, 127)), JSON.stringify(out.filter((m) => !isMiniLab(m))));
  lab.knobs[0] = 25; lab.send(cc(CH, KNOB_CCS[0], 25)); lab.turnedAt = lab.now(); lab.step(30);   // -5, from where the jack is
  out = lab.took();
  check('...knob 1 turned again (-5): from the jack\'s 127, to 122', has(out, cc(4, 7, 122)), JSON.stringify(out.filter((m) => !isMiniLab(m))));
  lab.fader(10);
  out = lab.took();
  check('fader 1, the same as jack 1: far below it (122), nothing; its popup says which way',
        !out.some((m) => m[0] === 0xb3) && lab.popups.at(-1) === '4 122 Volume|Move up to 122', JSON.stringify(lab.popups.slice(-1)));
  lab.fader(125); lab.step(15);
  check('...crossing it: picked up (125)', has(lab.took(), cc(4, 7, 125)));

  const rest = shot(lcd);
  lab.send(cc(CH, 118, 127)); lab.run(1700); lab.send(cc(CH, 118, 0)); lab.run(300);   // its push held
  check('the MiniLab\'s encoder held: the pedal\'s setup (its screen not home)', screens.at(-1) === false && differs(lcd, rest) > 1500,
        `${JSON.stringify(screens)} ${differs(lcd, rest)}`);
  const menu = shot(lcd);
  lab.send(cc(CH, 28, 65)); lab.run(200);
  check('...turned: the menu moves', differs(lcd, menu) > 100, String(differs(lcd, menu)));
  lab.send(cc(CH, 118, 127)); lab.run(1700); lab.send(cc(CH, 118, 0)); lab.run(300);
  check('...held again: home', screens.at(-1) === true, JSON.stringify(screens));
  check('...nothing lost', lab.lost.length === 0, JSON.stringify(lab.lost));
}

console.log(failed ? `${failed} FAILED` : 'all passed');
process.exitCode = failed ? 1 : 0;
exitWhenIdle();
