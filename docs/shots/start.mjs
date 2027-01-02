// "Getting started"'s screenshots: the Clovis Comet example on the pedal's screen (the emulator), and the
// editor in headless Chrome (its first launch, the example open, the pedal drawing, Connect).
// `node docs/shots/start.mjs`; `ONLY=<regex>` for some. Writes docs/book/images/start/*.png.
import net from 'node:net';
import { pedal, editor, example, wanted } from './lib.mjs';
import { exitWhenIdle } from '../../sim/exit-when-idle.mjs';

const S = 'start';

if (wanted('clovis-home') || wanted('clovis-played')) {
  const p = await pedal(example('clovis-comet'));
  p.shot(S, 'clovis-home');
  p.tap(1); p.tap(6);
  p.shot(S, 'clovis-played');
}

if (['first-launch', 'start-card', 'editor-clovis', 'pedal-drawing', 'connect-button'].some(wanted)) {
  const e = await editor();
  try {
    await e.open('');                                   // a first launch: an empty rig, Start a rig
    await e.shot(S, 'first-launch');
    await e.shot(S, 'start-card', '.startcard', 12);
    await e.open('?example=clovis-comet');
    await e.shot(S, 'editor-clovis');
    await e.shot(S, 'pedal-drawing', '#left .pedal', 12);
    await e.shot(S, 'connect-button', '#left > .bar', 6);
    if (e.errors.length) console.log('page errors:', e.errors);
  } finally {
    e.close();
    // (lib.mjs's close() leaves its web server listening: close it so node can finish.)
    for (const h of process._getActiveHandles()) if (h instanceof net.Server) { h.close(); h.closeAllConnections?.(); }
  }
}

exitWhenIdle(0);
