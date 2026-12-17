// What USB connects to (USB-HOST.md), on the Nim emulator with `flashWrites`
// on (so the pedal's config is saved as on silicon), from power-on to power-on:
//   - footswitch 6 held while it powers on: gear mode. The screen says so (the
//     notice over the home screen), the editor's SysEx goes unanswered (no
//     editor in gear mode), and letting 6 go plays nothing;
//   - the next power-on, nothing held: still gear mode (the hold was kept);
//   - footswitch 1 held: back to a computer, answered, the setting read as 0;
//   - the setting written over SysEx (SETTINGS_WRITE): kept, but nothing
//     changes till the pedal restarts: its MIDI menu offers "Restart now",
//     which restarts it in gear mode.
// The emulators have no USB: gear mode there starts no USB host (the sim's
// MIDI ring stands in for the gear), so what's checked is the choice, the
// screen and the editor's way in, not a device's enumeration.
//   node sim/usb_role_selftest.mjs        (needs icaptain-sim.uf2 and ../build/nemu.wasm)
//   PNG=dir node sim/usb_role_selftest.mjs   also writes the screens there
import { readFileSync, writeFileSync } from 'node:fs';
import { join, dirname } from 'node:path';
import { fileURLToPath } from 'node:url';
import { newCore } from './engine.mjs';
import { ST7789 } from './st7789.mjs';
import { CONFIG_OFFSET, REGION } from './pedal-core.mjs';
import { exitWhenIdle } from './exit-when-idle.mjs';

const HERE = dirname(fileURLToPath(import.meta.url));
const UF2 = readFileSync(join(HERE, 'icaptain-sim.uf2'));
const PNG = process.env.PNG;

let failed = 0;
const check = (name, ok, extra = '') => { if (!ok) { failed++; console.log('FAIL', name, extra); } else console.log('ok  ', name, extra); };

// A power-on: the config region from the pedal before (if any), switches held.
function powerOn(before, held = []) {
  const lcd = new ST7789();
  const core = newCore({ uf2: UF2, lcd, flashWrites: true }, 'nemu');
  core.lcdDev = lcd;
  if (before) core._flash().set(before._flash().subarray(CONFIG_OFFSET, CONFIG_OFFSET + REGION), CONFIG_OFFSET);
  for (const i of held) core.switchDown(i);
  return core;
}
const run = (core, ms) => core.runFor({ untilNs: core.clock.nanos + ms * 1e6, maxWallMs: 120_000 });

// The notice over the home screen: its box's colour (render.nim's popup), in the middle.
function noticeShown(core) {
  const fb = core.lcdDev.fb;
  let n = 0;
  for (let y = 90; y < 150; y++) {
    for (let x = 20; x < 220; x++) {
      const o = (y * 240 + x) * 4;
      if (Math.abs(fb[o] - 0x2a) < 6 && Math.abs(fb[o + 1] - 0x32) < 6 && Math.abs(fb[o + 2] - 0x44) < 6) n++;
    }
  }
  return n > 4000;
}
// The USB host mark in the title bar, left of the battery (render.nim's USB_MARK_X):
// pixels there unlike the bar's own grey.
function usbMark(core) {
  const fb = core.lcdDev.fb, px = (x, y) => (y * 240 + x) * 4;
  const g = px(150, 4);
  let n = 0;
  for (let y = 3; y < 19; y++) {
    for (let x = 182; x < 204; x++) {
      const o = px(x, y);
      if (Math.abs(fb[o] - fb[g]) + Math.abs(fb[o + 1] - fb[g + 1]) + Math.abs(fb[o + 2] - fb[g + 2]) > 60) n++;
    }
  }
  return n > 20;
}
const snap = (core, name) => { if (PNG) writeFileSync(join(PNG, name + '.png'), core.lcdDev.toPNG()); };

// A request the pedal answers within `ms` emulated, or null.
async function answered(core, req, ms = 600) {
  let got = null, done = false;
  req.then((r) => { got = r; done = true }, (e) => { got = e; done = true });
  const end = core.clock.nanos + ms * 1e6;
  while (!done && core.clock.nanos < end) {
    run(core, 20);
    await new Promise((r) => setImmediate(r));
  }
  return done ? got : null;
}

// ---- 6 held: gear mode ---------------------------------------------------------------
const a = powerOn(null, [5]);
run(a, 2500);
snap(a, 'gear-boot');
check('6 held at power-on: the screen says host mode', noticeShown(a));
check('...and the USB mark is in the title bar', usbMark(a));
check('...and the editor gets no answer', (await answered(a, a.link.readInfo())) === null);
a.takeMidi();
a.switchUp(5);
run(a, 1500);
check('...letting 6 go plays nothing', a.takeMidi().length === 0);
a.switchDown(1); run(a, 100); a.switchUp(1); run(a, 200);
check('...the others play as ever (MIDI to the gear)', a.takeMidi().length > 0);
run(a, 8000);
check('...the notice goes after a while', !noticeShown(a));
check('...the USB mark stays', usbMark(a));
check('nothing unmodelled reached (no USB host started in the simulator)', a.unsupported === 0, `${a.unsupported}`);

// ---- the next power-on, nothing held: still gear -----------------------------------
const b = powerOn(a);
run(b, 2500);
check('the next power-on, nothing held: still gear mode', noticeShown(b));
check('...still no answer', (await answered(b, b.link.readInfo())) === null);

// ---- 1 held: a computer again ----------------------------------------------------------
const c = powerOn(b, [0]);
run(c, 2500);
snap(c, 'computer-boot');
check('1 held at power-on: no host notice', !noticeShown(c));
check('...and no USB mark', !usbMark(c));
const info = await answered(c, c.link.readInfo(), 2000);
check('...the editor is answered', info !== null && !(info instanceof Error), String(info?.message ?? ''));
c.switchUp(0); run(c, 300);
const s1 = await answered(c, c.link.readSettings(), 2000);
check('...the setting reads host mode off', s1?.usb_role === false, JSON.stringify(s1));
const w = await answered(c, c.link.writeSettings({ usb_role: 1 }), 2000);
check('the setting written over SysEx', w !== null && !(w instanceof Error));
const s2 = await answered(c, c.link.readSettings(), 2000);
check('...reads host mode on', s2?.usb_role === true, JSON.stringify(s2));
check('...but nothing changes till it restarts: still answered',
      (await answered(c, c.link.readInfo(), 2000)) !== null);
// On the pedal's menus: MIDI, "Restart now" (offered: the setting isn't what it runs).
c.holdEncoder(1600); run(c, 2500);                // setup
c.encoderTurn(1, 1); run(c, 300);                 // MIDI
c.encoderDown(); run(c, 100); c.encoderUp(); run(c, 600);
c.encoderTurn(1, 1); run(c, 300);                 // (past "Takes effect on restart") Restart now
snap(c, 'restart-offered');
const resets = c.resets;
c.encoderDown(); run(c, 100); c.encoderUp(); run(c, 1000);
check('Restart now: the pedal restarts', c.resets === resets + 1, `${c.resets}`);
run(c, 2500);
check('...in gear mode', noticeShown(c));
check('...where the editor gets no answer', (await answered(c, c.link.readInfo())) === null);
const d = powerOn(c);
run(d, 2500);
check('the next power-on: gear mode, kept', noticeShown(d));

for (const core of [a, b, c, d]) core.link.close?.();
console.log(failed ? `${failed} FAILED` : 'all ok');
exitWhenIdle(failed ? 1 : 0);
