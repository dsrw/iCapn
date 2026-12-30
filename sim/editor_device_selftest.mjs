// The device a rig is drawn for (web/editor/app/device.nim; ADVANCED-EDITOR.md, "The device"):
// the editor draws its switches by its rows, its jacks, its encoder and its screen, from
// the rig's `editor.board`, and the simulator runs as that board (the host engine). A rig
// that names none is an STD10's; one for the ESP32-S3 SuperMini has six switches in two
// rows of three, no jacks, encoder or screen; one for no device, nothing of its own.
//   node sim/editor_device_selftest.mjs
// Needs Google Chrome (CHROME=path to override) and the built editor and simulator
// (web/editor/build.sh, sim/web/build.sh).
import { mkdtempSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join, dirname } from 'node:path';
import { fileURLToPath } from 'node:url';
import { exitWhenIdle } from './exit-when-idle.mjs';
import { server as serve, chrome as launch_chrome } from './editor-harness.mjs';

const HERE = dirname(fileURLToPath(import.meta.url));
const ROOT = join(HERE, '..');
const CHROME = process.env.CHROME ?? '/Applications/Google Chrome.app/Contents/MacOS/Google Chrome';
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));

let failed = 0;
const check = (name, ok, extra = '') => {
  if (!ok) { failed++; console.log('FAIL', name, extra); } else console.log('ok  ', name);
};

const SHIM = `(() => {
  window.__sims = [];
  let S = null;
  Object.defineProperty(window, 'IcapSim', { configurable: true, get: () => S, set(v) {
    S = function (o) { const s = new v(o); window.__sims.push(s); return s; };
  } });
})();`;

async function browser() {
  const { proc: chrome, ws } = await launch_chrome(CHROME, mkdtempSync(join(tmpdir(), 'icapn-device-')));
  let id = 0;
  const pending = new Map();
  const errors = [];
  ws.addEventListener('message', (e) => {
    const m = JSON.parse(e.data);
    if (m.id && pending.has(m.id)) { pending.get(m.id)(m); pending.delete(m.id); }
    if (m.method === 'Runtime.exceptionThrown') errors.push(m.params.exceptionDetails.exception?.description ?? m.params.exceptionDetails.text);
  });
  const send = (method, params = {}) => new Promise((r) => { const i = ++id; pending.set(i, r); ws.send(JSON.stringify({ id: i, method, params })); });
  await send('Runtime.enable');
  await send('Page.enable');
  await send('Emulation.setDeviceMetricsOverride', { width: 1400, height: 900, deviceScaleFactor: 1, mobile: false });
  await send('Page.addScriptToEvaluateOnNewDocument', { source: SHIM });
  const evaluate = async (js) => {
    const r = await send('Runtime.evaluate', { expression: js, returnByValue: true, awaitPromise: true });
    if (r.result?.exceptionDetails) throw new Error(r.result.exceptionDetails.exception?.description ?? 'error');
    return r.result?.result?.value;
  };
  return { send, evaluate, errors, close: () => { ws.close(); chrome.kill(); } };
}


const H = `window.__t = {
  doc() { const r = JSON.parse(localStorage.getItem('icapn-rigs')); return JSON.parse(localStorage.getItem('icapn-rig:' + r.current)); },
  sws: () => document.querySelectorAll('#left .sws .sw').length,
  cols: () => document.querySelector('#left .sws.hw') ? 'hw' : getComputedStyle(document.querySelector('#left .sws')).getPropertyValue('--cols').trim(),
  order: () => [...document.querySelectorAll('#left .sws > *')].map((x) => x.dataset.id ?? (x.matches('.scr') ? 'S' : '-')).join(),
  jacks: () => document.querySelectorAll('#left .exps > *').length,
  enc: () => !!document.querySelector('#left .encctl'),
  screen: () => !!document.querySelector('#left .pedal .scr canvas#screen'),
  lit: (sel) => { const c = document.querySelector(sel); if (!c) return false; const d = c.getContext('2d').getImageData(0, 0, 240, 240).data;
    for (let i = 3; i < d.length; i += 4) if (d[i - 1] || d[i - 2] || d[i - 3]) return true; return false; },
  // the Pedal's panel (a click on the drawing's body), then its Screen →: the screen large, drawn
  panel() { document.querySelector('#left .pedal').click(); return 1; },
  screenPanel() { [...document.querySelectorAll('.right .btn')].find((b) => b.textContent === 'Screen →')?.click(); return 1; },
  big: () => document.querySelector('.right .title')?.textContent === 'Screen' && __t.lit('#screenbig') && !!document.querySelector('.sim.bigscreen .enc [data-hold]'),
  // (the section says Pedal; the device, the Device menu beside it, a board described in full by its name)
  head: () => { const m = document.querySelector('#left .devmenu select'); return m?.selectedOptions[0]?.textContent ?? ''; },
  board: () => __sims.at(-1)?.board?.name ?? '',
}; 1`;

async function scenario(base) {
  const b = await browser();
  const { evaluate: ev } = b;
  const until = async (js, ms = 8000) => {
    const end = Date.now() + ms;
    for (;;) { const v = await ev(js).catch(() => false); if (v || Date.now() > end) return v; await sleep(50); }
  };
  const drawnFor = async (board) => {
    await ev(`(() => { const r = JSON.parse(localStorage.getItem('icapn-rigs')); const k = 'icapn-rig:' + r.current;
      const d = JSON.parse(localStorage.getItem(k)); d.editor = d.editor || {};
      if (${JSON.stringify(board)} === null) delete d.editor.board; else d.editor.board = ${JSON.stringify(board)};
      localStorage.setItem(k, JSON.stringify(d)); return 1; })()`);
    await b.send('Page.reload');
    await until(`typeof IcapSim !== 'undefined' && !!document.querySelector('#left .pedalhead')`, 15000);
    await ev(H);
  };
  try {
    await b.send('Page.navigate', { url: `${base}/web/editor/app/?example&engine=host` });
    await until(`typeof IcapSim !== 'undefined' && !!document.querySelector('.btn.connect')`, 15000);
    await drawnFor(null);
    check('a rig that names no device: an STD10 (10 switches in rows of five, its screen and encoder among them as on it, 2 jacks; "Pedal")',
          await until(`__t.sws() === 10 && __t.cols() === 'hw' && __t.order() === '1,2,3,4,5,6,7,8,9,10,S,0' && __t.jacks() === 2 && __t.enc() &&
                       !!document.querySelector('#left .sws.hw .encctl') && __t.screen() && __t.lit('#screen') && __t.head() === 'STD10'`, 10000),
          JSON.stringify(await ev(`[__t.sws(), __t.cols(), __t.order(), __t.jacks(), __t.enc(), __t.screen(), __t.head()]`)));
    check('...the simulator as an STD10', await until(`/STD10/.test(__t.board())`, 10000), await ev(`__t.board()`));
    // This rig: a chip first in the Gear row, whatever the device, saying what's in it; it opens the
    // rig's own steps and parts. The pedal's body opens the device's own panel (ADVANCED-EDITOR.md, "The Pedal").
    const chip = `document.querySelector('#left .chips').firstElementChild`;
    check('This rig: the Gear row\'s first chip, with what it has ("None yet", "2 steps, 1 timer")',
          await ev(`${chip}.classList.contains('thisrig') && ${chip}.dataset.t === 'rig' && /^This rig/.test(${chip}.textContent) &&
                    /^(None yet|\d+ [a-zA-Z ]+(, \d+ [a-zA-Z ]+)*)$/.test(${chip}.querySelector('small')?.textContent ?? '')`),
          await ev(`${chip}.outerHTML.slice(0, 300)`));
    await ev(`${chip}.click(); 1`);
    check('...clicked: its panel, the rig\'s own steps and its parts', await until(`document.querySelector('.form .title')?.textContent === 'This rig' &&
          [...document.querySelectorAll('.form h3')].map((h) => h.textContent).join() === 'Rig steps,Its parts' && ${chip}.classList.contains('sel')`, 3000),
          await ev(`[...document.querySelectorAll('.form h3')].map((h) => h.textContent).join()`));
    await ev(`(() => { const p = document.querySelector('#left .pedal'); const r = p.getBoundingClientRect();
      p.dispatchEvent(new MouseEvent('click', { bubbles: true, clientX: r.left + 3, clientY: r.top + 3 })); return 1; })()`);
    check('...the pedal\'s body: The pedal, the device\'s own (no rig steps), pointing at This rig',
          await until(`document.querySelector('.form .title')?.textContent === 'The pedal' && !document.querySelector('.form h3') &&
                       /This rig/.test(document.querySelector('.form').textContent) && document.querySelector('#left .pedal').classList.contains('picked')`, 3000),
          await ev(`document.querySelector('.form')?.textContent?.slice(0, 200)`));
    await ev(`[...document.querySelectorAll('.form .btn')].find((x) => /This rig →/.test(x.textContent)).click(); 1`);
    check('...This rig →: This rig', await until(`document.querySelector('.form .title')?.textContent === 'This rig'`, 3000));
    check('...Settings has no Rig steps any more', await ev(`(() => { [...document.querySelectorAll('button')].find((x) => /Settings/.test(x.textContent))?.click();
          return true; })()`) && await until(`document.querySelector('.form .title')?.textContent === 'Settings' &&
          ![...document.querySelectorAll('.form h4')].some((h) => h.textContent === 'Rig steps')`, 3000));
    // A gear with one on and off: the table's row, as with several, its details open to begin with (⋯ closes them).
    await ev(`document.querySelector('#left [data-t="gear"][data-id="drive"]').click(); 1`);
    const rows = `document.querySelectorAll('.form table.kinds tbody.kindrow')`;
    check('one on and off: a row of the table, its details open (On when the pedal starts in them), no ✕ by the heading',
          await until(`${rows}.length === 1 && !!document.querySelector('.form table.kinds tr.more') &&
                       /On when the pedal starts/.test(document.querySelector('.form table.kinds tr.more').textContent) &&
                       ![...document.querySelectorAll('.form h4.sech')].some((h) => !!h.querySelector('.x'))`, 3000),
          await ev(`document.querySelector('.form')?.textContent?.slice(0, 300)`));
    check('...its ✕ says Remove this toggle', await ev(`document.querySelector('.form table.kinds tbody.kindrow .x')?.title === 'Remove this toggle'`));
    await ev(`document.querySelector('.form table.kinds .btn.more').click(); 1`);
    check('...⋯ closes them', await until(`!document.querySelector('.form table.kinds tr.more')`, 3000));
    await ev(`document.querySelector('.form table.kinds .btn.more').click(); 1`);
    check('...and opens them again', await until(`!!document.querySelector('.form table.kinds tr.more')`, 3000));
    await drawnFor({ key: 's3_supermini' });
    check('the SuperMini: six switches in rows of three, no jacks, encoder or screen, its name heading it',
          await until(`__t.sws() === 6 && __t.cols() === '3' && __t.order() === '1,2,3,4,5,6' && __t.jacks() === 0 && !__t.enc() && !__t.screen() &&
                       __t.head() === 'ESP32-S3 SuperMini'`, 10000),
          JSON.stringify(await ev(`[__t.sws(), __t.cols(), __t.order(), __t.jacks(), __t.enc(), __t.screen(), __t.head()]`)));
    check('...the simulator as the SuperMini', await until(`/SuperMini/.test(__t.board())`, 10000),
          await ev(`JSON.stringify([__sims.length, __t.board(), document.querySelector('.simnote')?.textContent, document.querySelector('.pedalscreen')?.textContent])`));
    check('...its places not known: drawn as before (no screen among the switches, the drawing no wider)',
          await ev(`!document.querySelector('#left .pedal.hw, #left .sws.hw, #left .scr') && getComputedStyle(document.querySelector('#left .pedal')).maxWidth === '480px'`));
    await ev(`__t.panel()`);
    check('...the Pedal\'s panel: no screen in it, a Screen → to it', await until(`document.querySelector('.right .title')?.textContent === 'The pedal' &&
          !document.querySelector('#screenbig') && [...document.querySelectorAll('.right .btn')].some((b) => b.textContent === 'Screen →')`, 5000));
    await ev(`__t.screenPanel()`);
    check('...no screen of its own: Screen shows the simulator\'s all the same, saying so',
          await until(`__t.big() && /has no screen/.test(document.querySelector('.sim.bigscreen .hint')?.textContent)`, 5000),
          await ev(`document.querySelector('.rbody')?.textContent.slice(0, 200)`));
    await drawnFor({ name: 'My board', switches: 5, rows: [[0, 1], [2, 3, 4]], leds: 1, expression: 1, encoder: true, label_chars: 0 });
    check('a board described in full: its rows (2, then 3: a gap), a jack, the encoder, no screen',
          await until(`__t.sws() === 5 && __t.cols() === '3' && __t.order() === '1,2,-,3,4,5' && __t.jacks() === 1 && __t.enc() && !__t.screen() &&
                       __t.head() === 'My board'`, 10000),
          JSON.stringify(await ev(`[__t.sws(), __t.cols(), __t.order(), __t.jacks(), __t.enc(), __t.screen(), __t.head()]`)));
    await drawnFor({ name: 'My screen board', switches: 6, rows: [[0, 1, 2], [3, 4, 5]], leds: 1, expression: 2, encoder: true, label_chars: 4 });
    check('a board with a screen whose places aren\'t known: drawn as before, its screen small beside the encoder, under the switches',
          await until(`__t.sws() === 6 && __t.cols() === '3' && !document.querySelector('#left .sws .scr') && !!document.querySelector('#left .ctlrow .encctl + .scr canvas#screen') &&
                       __t.lit('#screen')`, 10000),
          JSON.stringify(await ev(`[__t.sws(), __t.cols(), __t.order(), __t.screen(), document.querySelector('#left .ctlrow')?.innerHTML.slice(0, 200)]`)));
    await drawnFor({ key: 'none' });
    check('no device: no switches, jacks or encoder of its own', await until(`__t.sws() === 0 && __t.jacks() === 0 && !__t.enc() && !__t.screen()`, 10000),
          JSON.stringify(await ev(`[__t.sws(), __t.jacks(), __t.enc(), __t.screen(), __t.head()]`)));
    check('...no drawing; a This rig chip, which opens the rig\'s own steps', !(await ev(`!!document.querySelector('#left .pedal')`)) &&
          await ev(`!!document.querySelector('#left .thisrig')`), await ev(`document.querySelector('#left .chips')?.textContent`));
    await ev(`document.querySelector('#left .thisrig').click(); 1`);
    check('...(the rig\'s panel)', await until(`document.querySelector('.form .title')?.textContent === 'This rig'`, 3000),
          await ev(`document.querySelector('.form .title')?.textContent ?? ''`));
    const pick = (v) => `(() => { const m = document.querySelector('#left .devmenu select'); m.value = '${v}'; m.dispatchEvent(new Event('change', { bubbles: true })); return 1; })()`;
    await ev(pick('s3_supermini'));
    check('the Device menu: the SuperMini, drawn, kept, the simulator as one', await until(`__t.sws() === 6 && /SuperMini/.test(__t.board()) &&
          __t.doc().editor.board.key === 's3_supermini'`, 10000), JSON.stringify(await ev(`[__t.sws(), __t.board(), __t.doc().editor.board]`)));
    await ev(`document.dispatchEvent(new KeyboardEvent('keydown', { key: 'z', metaKey: true, ctrlKey: true, bubbles: true })); 1`);
    check('...Undo: no device again', await until(`__t.sws() === 0 && __t.doc().editor.board.key === 'none'`, 5000),
          JSON.stringify(await ev(`[__t.sws(), __t.doc().editor.board]`)));
    await ev(`[...document.querySelectorAll('.bar .btn')].find((b) => /\\+ Gear/.test(b.textContent)).click(); 1`);
    check('no device: Add gear starts with the iCap\'n (Connect one, the boards)', await until(`/^iCap'n/.test(document.querySelector('.picker h6')?.textContent ?? '') &&
          /Connect one/.test(document.querySelector('.picker .prows')?.textContent ?? '')`, 3000), await ev(`document.querySelector('.picker .prows')?.textContent?.slice(0, 200) ?? ''`));
    await ev(`[...document.querySelectorAll('.picker .prow')].find((b) => /SuperMini/.test(b.textContent)).click(); 1`);
    check('...the SuperMini picked: drawn as one', await until(`!document.querySelector('.picker') && __t.sws() === 6 && __t.doc().editor.board.key === 's3_supermini'`, 10000));
    await ev(pick('std10'));
    check('...the STD10 again', await until(`__t.sws() === 10 && __t.jacks() === 2 && /STD10/.test(__t.board())`, 10000));
    check('no errors on the page', b.errors.length === 0, b.errors.join('\n'));
  } finally { b.close(); }
}

const srv = await serve(ROOT);
try { await scenario(`http://127.0.0.1:${srv.port}`); } finally { srv.stop(); }
console.log(failed ? `${failed} FAILED` : 'all passed');
process.exitCode = failed ? 1 : 0;
exitWhenIdle();
