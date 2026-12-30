// The device a rig is drawn for (web/editor/app/device.nim; ADVANCED-EDITOR.md, "The device"):
// the editor draws its switches by its rows, its jacks, its encoder and its screen, from
// the rig's `editor.board`, and the simulator runs as that board (the host engine). A rig
// that names none is an STD10's; one for the ESP32-S3 SuperMini has six switches in two
// rows of three, no jacks, encoder or screen (the simulator's drawn at its right all the same,
// as if it had one); one for App (no device), the screen alone. The body (or the screen's box)
// opens Cap'n, the rig's own steps and parts.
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
  // the screen in a box of its own: at a board's right, or App's alone
  boxed: () => !!document.querySelector('#left .capn > .pedal:not(.cpu) + .pedal.cpu > .scr canvas#screen'),
  alone: () => !!document.querySelector('#left .fit > .pedal.cpu > .scr canvas#screen') && !document.querySelector('#left .pedal:not(.cpu)'),
  section: () => document.querySelector('#left .pedalhead h6')?.textContent ?? '',
  title: () => document.querySelector('.right .title')?.textContent ?? '',
  // Screen's panel: the rig's choices offered (Footswitches, Status, MIDI log), and the Tuner's section
  choices: () => [...document.querySelectorAll('.right .form > label.field')].map((l) => l.textContent.match(/Footswitches|Status|MIDI log/)?.[0] ?? '?').join(),
  tuner: () => !!document.querySelector('.right .tunersteps'),
  // a click on an element's corner (its body, not what's in it)
  corner(sel) { const p = document.querySelector(sel); const r = p.getBoundingClientRect();
    p.dispatchEvent(new MouseEvent('click', { bubbles: true, clientX: r.left + 3, clientY: r.top + 3 })); return 1; },
  capn: () => __t.title() === "Cap'n" && [...document.querySelectorAll('.form h3')].map((h) => h.textContent).join() === 'Rig steps,Its parts' &&
    [...document.querySelectorAll('.right .btn')].some((b) => b.textContent === 'Screen →'),
  builtins: () => [...document.querySelectorAll('.right table.t td:first-child')].map((t) => t.textContent).join(),
  lit: (sel) => { const c = document.querySelector(sel); if (!c) return false; const d = c.getContext('2d').getImageData(0, 0, 240, 240).data;
    for (let i = 3; i < d.length; i += 4) if (d[i - 1] || d[i - 2] || d[i - 3]) return true; return false; },
  // Cap'n's panel (a click on the drawing's body), then its Screen →: the screen large, drawn
  panel() { document.querySelector('#left .pedal').click(); return 1; },
  screenPanel() { [...document.querySelectorAll('.right .btn')].find((b) => b.textContent === 'Screen →')?.click(); return 1; },
  big: () => document.querySelector('.right .title')?.textContent === 'Screen' && __t.lit('#screenbig') && !!document.querySelector('.sim.bigscreen .enc [data-hold]'),
  // (the section says Cap'n; the device, the Device menu beside it, a board described in full by its name)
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
  const drawnFor = async (board, more = '') => {
    await ev(`(() => { const r = JSON.parse(localStorage.getItem('icapn-rigs')); const k = 'icapn-rig:' + r.current;
      const d = JSON.parse(localStorage.getItem(k)); d.editor = d.editor || {}; ${more};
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
    check('a rig that names no device: an STD10 (10 switches in rows of five, its screen and encoder among them as on it, 2 jacks; "Cap\'n", the menu "STD10")',
          await until(`__t.sws() === 10 && __t.cols() === 'hw' && __t.order() === '1,2,3,4,5,6,7,8,9,10,S,0' && __t.jacks() === 2 && __t.enc() &&
                       !!document.querySelector('#left .sws.hw .encctl') && __t.screen() && __t.lit('#screen') && __t.head() === 'STD10' &&
                       __t.section() === "Cap'n" && !__t.boxed() && !document.querySelector('#left .pedal.cpu')`, 10000),
          JSON.stringify(await ev(`[__t.sws(), __t.cols(), __t.order(), __t.jacks(), __t.enc(), __t.screen(), __t.head()]`)));
    check('...the simulator as an STD10', await until(`/STD10/.test(__t.board())`, 10000), await ev(`__t.board()`));
    // No This rig chip: the Gear row is gear. The pedal's body opens Cap'n: what the device is, Screen →, the
    // rig's own steps and its parts (ADVANCED-EDITOR.md, "The Pedal").
    check('no This rig chip: the Gear row has only gear', await ev(`!document.querySelector('#left .thisrig, #left .chips [data-t="rig"]') &&
          [...document.querySelectorAll('#left .chips > *')].every((c) => c.dataset.t === 'gear')`), await ev(`__t.text?.('#left .chips') ?? document.querySelector('#left .chips')?.textContent`));
    await ev(`__t.corner('#left .pedal')`);
    check('...the pedal\'s body: Cap\'n, the device (its name), Screen →, the rig\'s own steps and its parts',
          await until(`__t.capn() && /STD10/.test(document.querySelector('.form .kind')?.textContent) && /STD10 this rig is drawn for/.test(document.querySelector('.form').textContent) &&
                       document.querySelector('#left .pedal').classList.contains('picked')`, 3000),
          await ev(`document.querySelector('.form')?.textContent?.slice(0, 300)`));
    check('...its built-in parts with the Tuner (a screen)', await ev(`/Tuner/.test(__t.builtins())`), await ev(`__t.builtins()`));
    await ev(`__t.screenPanel()`);
    check('...Screen →: Screen, every choice, and the Tuner\'s steps', await until(`__t.big() && __t.choices() === 'Footswitches,Status,MIDI log' && __t.tuner()`, 5000),
          await ev(`[__t.title(), __t.choices(), __t.tuner()]`));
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
    check('the SuperMini: six switches in rows of three, no jacks or encoder, its name in the menu',
          await until(`__t.sws() === 6 && __t.cols() === '3' && __t.order() === '1,2,3,4,5,6' && __t.jacks() === 0 && !__t.enc() &&
                       __t.head() === 'ESP32-S3 SuperMini' && __t.section() === "Cap'n"`, 10000),
          JSON.stringify(await ev(`[__t.sws(), __t.cols(), __t.order(), __t.jacks(), __t.enc(), __t.screen(), __t.head()]`)));
    check('...the simulator as the SuperMini, given a screen', await until(`/SuperMini/.test(__t.board()) && __sims.at(-1)?.board?.display?.present === true`, 10000),
          await ev(`JSON.stringify([__sims.length, __t.board(), __sims.at(-1)?.board?.display, document.querySelector('.simnote')?.textContent])`));
    check('...headless, its screen drawn all the same: in a box of its own at its right, the simulator\'s, lit',
          await until(`__t.boxed() && __t.lit('#screen') && !document.querySelector('#left .pedal.hw, #left .sws.hw, #left .sws .scr') &&
                       getComputedStyle(document.querySelector('#left .pedal')).maxWidth === '480px'`, 10000),
          await ev(`document.querySelector('#left .fit')?.innerHTML.slice(0, 300)`));
    await ev(`__t.corner('#left .pedal.cpu')`);
    check('...the screen\'s box clicked: Cap\'n, its body as much as the pedal\'s', await until(`__t.capn() && /SuperMini/.test(document.querySelector('.form .kind')?.textContent) &&
          document.querySelector('#left .pedal.cpu').classList.contains('picked') && document.querySelector('#left .pedal:not(.cpu)').classList.contains('picked')`, 3000),
          await ev(`[__t.title(), document.querySelector('#left .pedal.cpu')?.className]`));
    check('...no Tuner among its built-in parts, saying why', await ev(`!/Tuner/.test(__t.builtins()) && /no screen to show the tuner on/.test(document.querySelector('.right .form').textContent)`),
          await ev(`__t.builtins()`));
    await ev(`document.querySelector('#left .pedal.cpu .scr').click(); 1`);
    check('...its screen clicked: Screen, saying it has none of its own; only the MIDI log offered; no Tuner',
          await until(`__t.big() && /has no screen: this is what one would show/.test(document.querySelector('.sim.bigscreen .hint')?.textContent) &&
                       __t.choices() === 'MIDI log' && !__t.tuner() && /Status shows when something changes/.test(document.querySelector('.right .form').textContent)`, 5000),
          await ev(`JSON.stringify([__t.title(), __t.choices(), __t.tuner(), document.querySelector('.rbody')?.textContent.slice(0, 300)])`));
    await ev(`__t.panel()`);
    check('...the pedal\'s body: Cap\'n too', await until(`__t.capn()`, 3000), await ev(`__t.title()`));
    // A rig with Status always and the footswitches shown, on the SuperMini: the screen shows when something
    // changes, no footswitches (its simulator's); the rig keeps what it says. With tuner steps: kept, said.
    await drawnFor({ key: 's3_supermini' }, `d.display = { switches: true, status: 'always', log_midi: 'both' };
      d.gear.pedal = d.gear.pedal || {}; d.gear.pedal.tuner = { do_on: [{ op: 'send', channel: 1, midi: [{ cc: 7, value: 0 }] }] }`);
    await until(`!!document.querySelector('.btn.probs')`, 10000);
    await ev(`document.querySelector('.btn.probs').click(); 1`);
    check('...a rig with tuner steps: a note that the SuperMini can\'t show its tuner (under Screen)',
          await until(`/Screen The ESP32-S3 SuperMini has no screen: its tuner shows nowhere there/.test(document.querySelector('.probsmenu')?.textContent ?? '')`, 5000),
          await ev(`document.querySelector('.probsmenu')?.textContent?.slice(0, 600)`));
    await ev(`document.querySelector('.btn.probs').click(); 1`);
    await ev(`document.querySelector('#left .pedal.cpu .scr').click(); 1`);
    check('...Screen shows its Tuner section (the steps kept), saying so', await until(`__t.tuner() && /kept for a pedal that has one/.test(document.querySelector('.right .tunersteps').textContent)`, 5000));
    check('...the rig keeps Status always (the simulator shows it when something changes)', await ev(`__t.doc().display.status === 'always' && __t.doc().display.switches === true`));
    await drawnFor({ name: 'My board', switches: 5, rows: [[0, 1], [2, 3, 4]], leds: 1, expression: 1, encoder: true, label_chars: 0 });
    check('a board described in full: its rows (2, then 3: a gap), a jack, the encoder, the screen in its box',
          await until(`__t.sws() === 5 && __t.cols() === '3' && __t.order() === '1,2,-,3,4,5' && __t.jacks() === 1 && __t.enc() && __t.boxed() &&
                       __t.head() === 'My board' && __t.lit('#screen')`, 10000),
          JSON.stringify(await ev(`[__t.sws(), __t.cols(), __t.order(), __t.jacks(), __t.enc(), __t.screen(), __t.head()]`)));
    await drawnFor({ name: 'My screen board', switches: 6, rows: [[0, 1, 2], [3, 4, 5]], leds: 1, expression: 2, encoder: true, label_chars: 4 });
    check('a board with a screen whose places aren\'t known: the switches, the jacks and encoder under them, its screen in a box at their right',
          await until(`__t.sws() === 6 && __t.cols() === '3' && !document.querySelector('#left .sws .scr, #left .ctlrow .scr') && !!document.querySelector('#left .ctlrow .encctl') &&
                       __t.boxed() && __t.lit('#screen')`, 10000),
          JSON.stringify(await ev(`[__t.sws(), __t.cols(), __t.order(), __t.screen(), document.querySelector('#left .fit')?.innerHTML.slice(0, 200)]`)));
    await ev(`document.querySelector('#left .pedal.cpu .scr').click(); 1`);
    check('...its Screen: every choice and the Tuner (a screen of its own)', await until(`__t.big() && __t.choices() === 'Footswitches,Status,MIDI log' && __t.tuner()`, 5000),
          await ev(`[__t.title(), __t.choices(), __t.tuner()]`));
    await drawnFor({ key: 'none' }, `if (d.gear.pedal) delete d.gear.pedal.tuner; delete d.display`);
    check('This device: no switches, jacks or encoder of its own; the menu says so', await until(`__t.sws() === 0 && __t.jacks() === 0 && !__t.enc() && __t.head() === 'This device' &&
          __t.section() === "Cap'n"`, 10000),
          JSON.stringify(await ev(`[__t.sws(), __t.jacks(), __t.enc(), __t.screen(), __t.head()]`)));
    check('...the screen alone in its box, larger, the encoder\'s buttons under it, drawn (the simulator as an STD10, its screen)', await until(`__t.alone() && __t.lit('#screen') && /STD10/.test(__t.board()) &&
          document.querySelector('#left .pedal.cpu.here .enc [data-turn]') && document.querySelector('#left .pedal.cpu.here .scr').getBoundingClientRect().width > 150`, 10000),
          await ev(`document.querySelector('#left .fit')?.innerHTML.slice(0, 300)`));
    check('...no This rig chip', await ev(`!document.querySelector('#left .thisrig, #left .chips [data-t="rig"]')`));
    await ev(`__t.corner('#left .pedal.cpu')`);
    check('...its box clicked: Cap\'n, for This device', await until(`__t.capn() && document.querySelector('.form .kind')?.textContent === 'This device' &&
          /runs here, on this device/.test(document.querySelector('.form').textContent)`, 3000),
          await ev(`document.querySelector('.form')?.textContent?.slice(0, 200)`));
    await ev(`__t.screenPanel()`);
    check('...Screen: Status and the MIDI log (no footswitches\' labels), and the Tuner: its screen\'s its own', await until(`__t.big() && __t.choices() === 'Status,MIDI log' && __t.tuner() &&
          !document.querySelector('.sim.bigscreen .hint')`, 5000),
          await ev(`[__t.title(), __t.choices(), __t.tuner()]`));
    const pick = (v) => `(() => { const m = document.querySelector('#left .devmenu select'); m.value = '${v}'; m.dispatchEvent(new Event('change', { bubbles: true })); return 1; })()`;
    await ev(pick('s3_supermini'));
    check('the Device menu: the SuperMini, drawn, kept, the simulator as one', await until(`__t.sws() === 6 && /SuperMini/.test(__t.board()) &&
          __t.doc().editor.board.key === 's3_supermini'`, 10000), JSON.stringify(await ev(`[__t.sws(), __t.board(), __t.doc().editor.board]`)));
    await ev(`document.dispatchEvent(new KeyboardEvent('keydown', { key: 'z', metaKey: true, ctrlKey: true, bubbles: true })); 1`);
    check('...Undo: App again', await until(`__t.sws() === 0 && __t.alone() && __t.doc().editor.board.key === 'none'`, 5000),
          JSON.stringify(await ev(`[__t.sws(), __t.doc().editor.board]`)));
    await ev(`[...document.querySelectorAll('.bar .btn')].find((b) => /\\+ Gear/.test(b.textContent)).click(); 1`);
    check('App: Add gear starts with the iCap\'n (Connect one, the boards)', await until(`/^iCap'n/.test(document.querySelector('.picker h6')?.textContent ?? '') &&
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
