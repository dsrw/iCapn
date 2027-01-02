// The pedal chapter's screenshots (and "The pedal at a glance"'s home screen): the real firmware on the
// emulator, each moment set up from a fresh boot. `node docs/shots/pedal.mjs` makes them all;
// `ONLY=<regex> node docs/shots/pedal.mjs` only the ones whose names match.
// Writes docs/book/images/pedal/*.png. Needs sim/icaptain-sim.uf2 and build/rulesc.
import { readFileSync, writeFileSync, mkdtempSync, rmSync } from 'node:fs';
import { execFileSync } from 'node:child_process';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { pedal, example, out, wanted, ROOT } from './lib.mjs';
import { exitWhenIdle } from '../../sim/exit-when-idle.mjs';

// ---- rigs ------------------------------------------------------------------------------------
const PAL = ['FF0000', 'FF6400', 'FFD000', '00FF40', '00E0FF', '0030FF', '9E2CFF', 'FF20C0', 'FFFFFF'];
const lit = (gear, part, color) => ({ when: { on: gear, part }, color });
const toggle = (index, label, gear, part, color) =>
  ({ kind: 'switch', index, label, on: { press: [{ op: 'toggle', gear, part }] }, light: lit(gear, part, color) });

// A whole rig of the pedal's own kinds of switch: three amp channels in a radio group, toggles, Tap tempo,
// a momentary boost, a delay whose knobs a hold edits, the tuner, a volume pedal.
const STAGE = {
  icapn: 1, name: 'Saturday gig', tempo: 96, palette: PAL,
  gear: {
    clean: { name: 'Clean', channel: 1, toggles: [{ id: 'on', cc: 20, name: 'Clean' }] },
    crunch: { name: 'Crunch', channel: 1, toggles: [{ id: 'on', cc: 21, name: 'Crunch' }] },
    lead: { name: 'Lead', channel: 1, toggles: [{ id: 'on', cc: 22, name: 'Lead' }] },
    drive: { name: 'Drive', channel: 2, toggles: [{ id: 'on', cc: 30, name: 'Drive' }] },
    delay: { name: 'Delay', channel: 2, toggles: [{ id: 'on', cc: 31, name: 'Delay' }],
      knobs: [{ id: 'mix', name: 'Mix', cc: 40 }, { id: 'time', name: 'Time', cc: 41 }, { id: 'fb', name: 'Feedback', cc: 42 }] },
    reverb: { name: 'Reverb', channel: 2, toggles: [{ id: 'on', cc: 32, name: 'Reverb' }] },
    boost: { name: 'Boost', channel: 2, toggles: [{ id: 'on', cc: 33, name: 'Boost' }] },
    amp: { name: 'Amp', channel: 1, knobs: [{ id: 'volume', name: 'Volume', cc: 7 }] },
  },
  groups: { amps: { name: 'Amp channel', exclusive: 1,
    sets: { clean: { on: false }, crunch: { on: false }, lead: { on: false } } } },
  controls: [
    toggle(1, 'CLN', 'clean', 'on', 7), toggle(2, 'CRN', 'crunch', 'on', 2), toggle(3, 'LEAD', 'lead', 'on', 1),
    toggle(4, 'DRV', 'drive', 'on', 3),
    { kind: 'switch', index: 5, label: 'TAP', on: { press: [{ op: 'tap_tempo' }] }, light: 6 },
    { ...toggle(6, 'DLY', 'delay', 'on', 5),
      edit_knobs: [{ gear: 'delay', part: 'mix' }, { gear: 'delay', part: 'time' }, { gear: 'delay', part: 'fb' }] },
    toggle(7, 'REV', 'reverb', 'on', 4),
    { kind: 'switch', index: 8, label: 'BST', light: lit('boost', 'on', 8),
      on: { press: [{ op: 'turn', gear: 'boost', part: 'on', on: true }], release: [{ op: 'turn', gear: 'boost', part: 'on', on: false }] } },
    { kind: 'switch', index: 10, label: 'TUNE', on: { press: [{ op: 'toggle', gear: 'pedal', part: 'tuner' }] },
      light: { when: { on: 'pedal', part: 'tuner' }, color: 9 } },
    { kind: 'expression', index: 1, on: { change: [{ op: 'knob', gear: 'amp', part: 'volume', value: { input: 'position' } }] } },
    { kind: 'encoder', turn: 'scroll' },
  ],
  display: { switches: true, status: 'changes', log_midi: 'both' },
};
const withEncoder = (turn) => ({ ...STAGE, controls: [...STAGE.controls.filter((c) => c.kind !== 'encoder'), { kind: 'encoder', turn }] });
const withDisplay = (display) => ({ ...STAGE, display: { ...STAGE.display, ...display } });

// Three pages: switch 1 is its own on each, switch 2 the same on all; 6 and 7 go to a page, 9 and 10 step.
const PAGED = {
  icapn: 1, name: 'Three pages', palette: PAL,
  gear: { drv: { name: 'Drive', channel: 1, toggles: [{ id: 'on', cc: 20 }] },
          dly: { name: 'Delay', channel: 1, toggles: [{ id: 'on', cc: 21 }] },
          rev: { name: 'Reverb', channel: 2, toggles: [{ id: 'on', cc: 22 }] },
          syn: { name: 'Synth', channel: 3, toggles: [{ id: 'on', cc: 23 }] } },
  pages: [{ id: 'main', name: 'Main' }, { id: 'fx', name: 'Effects' }, { id: 'keys', name: 'Keys' }],
  controls: [
    { ...toggle(1, 'DRV', 'drv', 'on', 2), page: 'main' },
    { ...toggle(1, 'DLY', 'dly', 'on', 3), page: 'fx' },
    { ...toggle(1, 'SYN', 'syn', 'on', 5), page: 'keys' },
    toggle(2, 'REV', 'rev', 'on', 4),
    { kind: 'switch', index: 6, label: 'MAIN', on: { press: [{ op: 'pick', gear: 'pedal', part: 'page', option: 'main' }] },
      light: { when: { eq: [{ option: 'pedal', part: 'page' }, 'main'] }, color: 7, off: 'off' } },
    { kind: 'switch', index: 7, label: 'FX', on: { press: [{ op: 'pick', gear: 'pedal', part: 'page', option: 'fx' }] },
      light: { when: { eq: [{ option: 'pedal', part: 'page' }, 'fx'] }, color: 7, off: 'off' } },
    { kind: 'switch', index: 9, label: 'PREV', on: { press: [{ op: 'prev', gear: 'pedal', part: 'page' }] }, light: 8 },
    { kind: 'switch', index: 10, label: 'NEXT', on: { press: [{ op: 'next', gear: 'pedal', part: 'page' }] }, light: 8 },
    { kind: 'encoder', turn: 'page' }],
  display: { switches: true, status: 'always', log_midi: 'both' },
};

// ---- helpers ---------------------------------------------------------------------------------
// The lib's pedal, with the menus' gestures: a hold that runs its full second, turns one detent at a time.
async function boot(doc, opts) {
  const p = await pedal(doc, opts);
  p.hold1 = () => { p.core.holdEncoder(1300); p.run(1700); };          // setup from home, else back
  p.step = (k = 1) => {
    for (let i = 0; i < Math.abs(k); i++) { p.core.encoderTurn(k > 0 ? 1 : -1, 1); p.run(120); }
    p.run(300);
  };
  p.click = () => { p.core.encoderDown(); p.run(100); p.core.encoderUp(); p.run(450); };
  p.go = (...rows) => { for (const r of rows) { p.step(r); p.click(); } };   // each: that row down, then in
  p.press = (i, ms = 100) => { p.core.switchDown(i); p.run(ms); p.core.switchUp(i); p.run(400); };
  p.dbl = () => { const c = p.core; c.encoderDown(); p.run(60); c.encoderUp(); p.run(120); c.encoderDown(); p.run(60); c.encoderUp(); p.run(600); };
  p.px = (x, y) => { const o = (y * 240 + x) * 4; return [p.lcd.fb[o], p.lcd.fb[o + 1], p.lcd.fb[o + 2]]; };
  return p;
}
const S = 'pedal';
const any = (...names) => names.some(wanted);

// A power-on with footswitches held (the lib's pedal boots with none).
async function powerOnHolding(doc, held, ms) {
  const { newCore } = await import(join(ROOT, 'sim/engine.mjs'));
  const { ST7789 } = await import(join(ROOT, 'sim/st7789.mjs'));
  const dir = mkdtempSync(join(tmpdir(), 'icapn-shots-'));
  writeFileSync(join(dir, 'rig.json'), JSON.stringify(doc));
  execFileSync(join(ROOT, 'build/rulesc'), ['upload', join(dir, 'rig.json'), join(dir, 'out')]);
  const store = { program: readFileSync(join(dir, 'out.rules')), config: readFileSync(join(dir, 'out.cfg')) };
  rmSync(dir, { recursive: true, force: true });
  const lcd = new ST7789(240, 240);
  const core = newCore({ uf2: readFileSync(join(ROOT, 'sim/icaptain-sim.uf2')), lcd, store }, 'nemu');
  for (const i of held) core.switchDown(i);
  core.runFor({ untilNs: core.clock.nanos + ms * 1e6, maxWallMs: 120_000 });
  return { core, lcd };
}

// ---- the home screen (Playing; the glance's too) ----------------------------------------------
if (any('home', 'log-scrolled', 'knob-popup')) {
  const p = await boot(STAGE);
  p.press(0); p.press(3); p.press(5);
  p.shot(S, 'home');
  p.expression(0, 0.5);
  p.shot(S, 'knob-popup');
  p.run(2500);
  for (let i = 0; i < 4; i++) p.step(-1);
  p.shot(S, 'log-scrolled');
}
if (any('status-page')) {
  const p = await boot(PAGED);
  p.shot(S, 'status-page');
}
if (any('status-groups')) {
  const p = await boot({ ...example('snapshot-groups'), display: { switches: true, status: 'always', log_midi: 'both' } });
  p.press(0);
  p.shot(S, 'status-groups');
}
if (any('no-switches')) {
  const p = await boot(withDisplay({ switches: false }));
  p.shot(S, 'no-switches');
}
if (any('no-log')) {
  const p = await boot(withDisplay({ log_midi: 'none' }));
  p.shot(S, 'no-log');
}
if (any('battery')) {
  const p = await boot(STAGE);
  p.core.setPower({ usb: false, batteryMv: 3900 }); p.run(6000);
  p.shot(S, 'battery');
}

// ---- footswitches -----------------------------------------------------------------------------
if (any('switch-off', 'switch-on', 'momentary-down', 'group-first', 'group-second')) {
  const p = await boot(STAGE);
  p.shot(S, 'switch-off');
  p.press(3);
  p.shot(S, 'switch-on');
  p.core.switchDown(7); p.run(300);
  p.shot(S, 'momentary-down');
  p.core.switchUp(7); p.run(400);
  p.press(0);
  p.shot(S, 'group-first');
  p.press(1);
  p.shot(S, 'group-second');
}
if (any('knob-hold', 'knob-edit', 'knob-edit-time', 'knob-edit-turned', 'knob-edit-done')) {
  const p = await boot(STAGE);
  p.core.switchDown(5); p.run(720);
  p.shot(S, 'knob-hold');
  p.run(700); p.core.switchUp(5); p.run(300);
  // the held switch blinks: catch it lit (its cell, bottom left, not the title bar's gray)
  const gray = (c) => c[0] === 0x1e && c[1] === 0x0b && c[2] === 0x2b;
  for (let k = 0; k < 12 && gray(p.px(24, 222)); k++) p.run(60);
  p.shot(S, 'knob-edit');
  p.press(3, 80);                           // switch 4: the Time knob
  for (let k = 0; k < 12 && gray(p.px(24, 222)); k++) p.run(60);
  p.shot(S, 'knob-edit-time');
  for (let i = 0; i < 5; i++) p.press(9, 80);   // up, five steps
  for (let k = 0; k < 12 && gray(p.px(24, 222)); k++) p.run(60);
  p.shot(S, 'knob-edit-turned');
  p.press(5);
  p.run(2500);
  p.shot(S, 'knob-edit-done');
}

// ---- the encoder ------------------------------------------------------------------------------
if (any('hold-setup', 'setup')) {
  const p = await boot(STAGE);
  p.core.encoderDown(); p.run(720);
  p.shot(S, 'hold-setup');
  p.run(700); p.core.encoderUp(); p.run(500);
  p.shot(S, 'setup');
}
if (any('brightness-popup')) {
  const p = await boot(withEncoder('brightness'));
  p.step(-3);
  p.shot(S, 'brightness-popup');
}

// ---- expression pedals ------------------------------------------------------------------------
if (any('controls', 'exp-settings', 'calibrate', 'calibrate-rocked')) {
  const p = await boot(STAGE);
  p.hold1(); p.go(0, 0);
  p.shot(S, 'controls');
  p.expression(0, 0.3); p.expression(0, 0.7);
  p.shot(S, 'exp-settings');
  p.go(6);
  p.shot(S, 'calibrate');
  p.expression(0, 0.04); p.expression(0, 0.96); p.expression(0, 0.5);
  p.shot(S, 'calibrate-rocked');
}

// ---- pages ------------------------------------------------------------------------------------
if (any('page-main', 'page-effects', 'page-keys')) {
  const p = await boot(PAGED);
  p.press(0);
  p.shot(S, 'page-main');
  p.press(9);
  p.shot(S, 'page-effects');
  p.press(9);
  p.shot(S, 'page-keys');
}
if (any('pages-list', 'page-settings')) {
  const p = await boot(PAGED);
  p.hold1(); p.go(0, 1);
  p.shot(S, 'pages-list');
  p.go(1);
  p.shot(S, 'page-settings');
}
if (any('pages-none')) {
  const p = await boot(STAGE);
  p.hold1(); p.go(0, 1);
  p.shot(S, 'pages-none');
}
if (any('pages-added')) {
  const p = await boot(STAGE);
  p.hold1(); p.go(0, 1);
  p.click();                                   // Add page: the rig's one page and the new one
  p.shot(S, 'pages-added');
}

// ---- groups -----------------------------------------------------------------------------------
if (any('groups-list', 'group-settings')) {
  const p = await boot(STAGE);
  p.hold1(); p.go(0, 2);
  p.shot(S, 'groups-list');
  p.click();
  p.shot(S, 'group-settings');
}
if (any('switch-settings', 'switch-group')) {
  const p = await boot(STAGE);
  p.hold1(); p.go(0, 0);
  p.press(0, 150);
  p.shot(S, 'switch-settings');
  p.step(7);
  p.shot(S, 'switch-group');
}

// ---- tempo ------------------------------------------------------------------------------------
if (any('tap-tempo')) {
  const p = await boot(STAGE);
  for (let i = 0; i < 5; i++) { p.core.switchDown(4); p.run(100); p.core.switchUp(4); p.run(400); }
  p.shot(S, 'tap-tempo');
}
if (any('tempo-menu')) {
  const p = await boot(STAGE);
  p.hold1(); p.go(0, 10);
  p.shot(S, 'tempo-menu');
}

// ---- the tuner --------------------------------------------------------------------------------
if (any('tuner-idle', 'tuner-flat', 'tuner-in-tune')) {
  const p = await boot(STAGE);
  p.press(9);
  p.shot(S, 'tuner-idle');
  const bend = (cents) => { const v = 8192 + Math.round(cents / 200 * 8192); return [0xe0, v & 0x7f, v >> 7]; };
  p.midi([0x90, 40, 100]); p.midi(bend(-12)); p.run(300);
  p.shot(S, 'tuner-flat');
  p.midi(bend(0)); p.run(300);
  p.shot(S, 'tuner-in-tune');
}

// ---- the Setup menu ---------------------------------------------------------------------------
if (any('rig-menu', 'rig-menu-end', 'hold-back')) {
  const p = await boot(STAGE);
  p.hold1(); p.click();
  p.shot(S, 'rig-menu');
  p.step(14);
  p.shot(S, 'rig-menu-end');
  p.core.encoderDown(); p.run(720);
  p.shot(S, 'hold-back');
  p.core.encoderUp(); p.run(400);
}
if (any('confirm-new-rig')) {
  const p = await boot(STAGE);
  p.hold1(); p.go(0, 12);
  p.shot(S, 'confirm-new-rig');
}
if (any('keyboard')) {
  const p = await boot(STAGE);
  p.hold1(); p.go(0, 0);
  p.press(1, 150); p.click();
  p.shot(S, 'keyboard');
}
if (any('teach', 'teach-message')) {
  const p = await boot(STAGE);
  p.hold1(); p.go(0, 3);
  p.shot(S, 'teach');
  p.click();
  p.shot(S, 'teach-message');
}
if (any('palette')) {
  const p = await boot(STAGE);
  p.hold1(); p.go(0, 4);
  p.shot(S, 'palette');
}

// ---- saved rigs (the host engine keeps them in RAM; the emulator here doesn't write its flash) ----
if (any('load-none')) {
  const p = await boot(STAGE);
  p.hold1(); p.go(0, 14);
  p.shot(S, 'load-none');
}
if (any('rig-saved', 'load-list', 'saved-rig', 'load-question', 'rig-loaded', 'replace-question')) {
  const p = await boot(STAGE, { engine: 'host' });
  p.hold1(); p.go(0, 13); p.run(300);
  p.shot(S, 'rig-saved');
  p.hold1(); p.go(0, 12); p.step(-1); p.click(); p.run(500);      // New rig: Yes
  p.hold1(); p.go(0, 14);
  p.shot(S, 'load-list');
  p.click();
  p.shot(S, 'saved-rig');
  p.click();
  p.shot(S, 'load-question');
  p.step(1); p.click(); p.run(300);                                // Yes
  p.shot(S, 'rig-loaded');
  p.hold1(); p.go(0, 13);
  p.shot(S, 'replace-question');
}

// ---- the pedal's own settings -----------------------------------------------------------------
if (any('midi-menu', 'display-menu', 'brightness-edit', 'system-menu', 'factory-reset', 'usb-host-restart')) {
  const p = await boot(STAGE);
  p.hold1(); p.go(1);
  p.shot(S, 'midi-menu');
  p.click();
  p.shot(S, 'usb-host-restart');
  p.click(); p.hold1();                                             // (back off again)
  p.go(1); p.click(); p.step(-2);
  p.shot(S, 'brightness-edit');
  p.click();
  p.shot(S, 'display-menu');
  p.hold1(); p.go(1);
  p.shot(S, 'system-menu');
  p.step(1); p.click();
  p.shot(S, 'factory-reset');
}
if (wanted('gear-mode')) {
  const { lcd } = await powerOnHolding(STAGE, [5], 2200);
  writeFileSync(out(S, 'gear-mode'), lcd.toPNG());
  console.log('pedal', S + '/gear-mode');
}

// ---- controllers ------------------------------------------------------------------------------
if (any('controller-gray', 'controller-connected', 'controller-knob', 'controller-disconnected')) {
  const p = await boot(example('clovis-comet'));
  p.shot(S, 'controller-gray');
  p.midi([0xf0, 0x7e, 0x7f, 0x06, 0x02, 0x00, 0x20, 0x6b, 0x02, 0x00, 0x04, 0x04, 0x01, 0x00, 0x00, 0x00, 0xf7]);
  p.run(200);
  p.shot(S, 'controller-connected');
  p.midi([0xb0, 86, 90]);
  p.shot(S, 'controller-knob');
  p.run(9000);
  p.shot(S, 'controller-disconnected');
}

exitWhenIdle(0);
