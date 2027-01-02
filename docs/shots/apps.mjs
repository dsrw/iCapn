// The apps chapter's screenshots (docs/book/apps.md, docs/book/apps/). The app and its plugins can't run
// here (their pages have TODOs for screenshots from the app), so these are the pedal's tuner as the
// iCap'n Tuner plugin feeds it. Writes docs/book/images/apps/*.png.
//   node docs/shots/apps.mjs            (ONLY=<regex> for some of them)
// Needs sim/icaptain-sim.uf2 and build/rulesc.
import { pedal, wanted } from './lib.mjs';
import { exitWhenIdle } from '../../sim/exit-when-idle.mjs';

const S = 'apps';
const any = (...names) => names.some(wanted);

// ---- the pedal's tuner, fed by the plugin's PITCH readings ---------------------------------------

const TUNER_RIG = {
  icapn: 1, name: 'Tuner', palette: ['FF0000', 'FF6400', 'FFD000', '00FF40', '00E0FF', '0030FF', '9E2CFF', 'FF20C0', 'FFFFFF'],
  gear: { amp: { name: 'Amp', channel: 1, knobs: [{ id: 'volume', name: 'Volume', cc: 7 }] } },
  controls: [
    { kind: 'switch', index: 10, label: 'TUNE', on: { press: [{ op: 'toggle', gear: 'pedal', part: 'tuner' }] },
      light: { when: { on: 'pedal', part: 'tuner' }, color: 9 } },
  ],
};

if (any('tuner-waiting', 'tuner-reading')) {
  const p = await pedal(TUNER_RIG);
  p.tap(9);
  p.run(500);
  p.shot(S, 'tuner-waiting');
  // What the plugin sends: E flat 2, four cents flat (TUNER.md, "PITCH").
  for (let i = 0; i < 4; i++) p.midi([0xF0, 0x7D, 0x49, 0x43, 0x2C, 0x00, 0x27, 0x70, 0x3C, 0x0C, 0x40, 0x05, 0x7A, 0x0F, 0xF7]);
  p.run(300);
  p.shot(S, 'tuner-reading');
}

exitWhenIdle(0);
