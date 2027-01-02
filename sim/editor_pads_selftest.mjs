// Pads you play in the editor (CONTROLLERS.md, "Pads you play"; ADVANCED-EDITOR.md, "The
// pedal"), in a real browser on its own simulator: a rig with an MPK's pads, A1 a
// control. Its pads are cells under the pedal; the pedal's light for A1 reaches
// its cell; a click in Play presses it (its Note On to the pedal, its steps run:
// the light changes); a click in Select opens the pad's panel; one without a
// control is dashed, and its first edit makes it one. The controller's state
// beside the pads ("?", "connected"), as the pedal's stream says it.
//   node sim/editor_pads_selftest.mjs                  both engines
//   ICAP_SIM_ENGINE=host node sim/editor_pads_selftest.mjs   one
// Needs Google Chrome (CHROME=path to override) and the built editor and
// simulator (web/editor/build.sh, sim/web/build.sh).
import { mkdtempSync } from 'node:fs';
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
  const { proc: chrome, ws } = await launch_chrome(CHROME, mkdtempSync(join(tmpdir(), 'icapn-pads-')));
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

const MPK = {
  name: 'MPK pads', channel: 10,
  pads: Array.from({ length: 8 }, (_, n) => ({ id: 'a' + (n + 1), name: 'A' + (n + 1), note: 36 + n })),
};
const CONTROL = {
  kind: 'pad', gear: 'mpk', part: 'a1', label: 'REC',
  on: { press: [{ op: 'toggle', gear: 'daw', part: 'rec' }] },
  light: { when: { on: 'daw', part: 'rec' }, color: 1 },
};

const H = `
  window.__t = {
    mac: /mac|iphone|ipad/i.test((navigator.userAgentData && navigator.userAgentData.platform) || navigator.platform),
    doc() { const r = JSON.parse(localStorage.getItem('icapn-rigs')); return JSON.parse(localStorage.getItem('icapn-rig:' + r.current)); },
    hit(el, sel) {
      const o = { bubbles: true, cancelable: true, button: 0 };
      if (sel) o[__t.mac ? 'metaKey' : 'ctrlKey'] = true;
      el.dispatchEvent(new PointerEvent('pointerdown', o));
      window.dispatchEvent(new PointerEvent('pointerup', o));
      el.dispatchEvent(new MouseEvent('click', o));
      return 'ok';
    },
    pad: (id) => document.querySelector('#left .padc[data-id="mpk/' + id + '"]'),
    light: (id) => __t.pad(id)?.querySelector('.padl')?.style.background ?? '',
    sel: () => document.querySelector('.rbody')?.dataset.sel ?? '',
    title: () => document.querySelector('.form .title')?.textContent ?? '',
    play: () => document.querySelector('.bar .btn.pick')?.getAttribute('aria-pressed') === 'false',
    setting(v) { document.querySelector('.bar .seg .btn.' + (v === 'play' ? 'play' : 'pick')).click(); return 1; },
  }; 1`;

async function scenario(engine, base) {
  console.log(`-- ${engine}`);
  const b = await browser();
  const { evaluate: ev } = b;
  const until = async (js, ms = 8000) => {
    const end = Date.now() + ms;
    for (;;) { const v = await ev(js).catch(() => false); if (v || Date.now() > end) return v; await sleep(50); }
  };
  try {
    await b.send('Page.navigate', { url: `${base}/web/editor/app/?example&engine=${engine}` });
    await until(`typeof IcapSim !== 'undefined' && !!document.querySelector('.btn.connect')`, 15000);
    await ev(H);
    // The open rig, given the MPK's pads, a DAW to record on and A1 a control.
    await ev(`(() => { const r = JSON.parse(localStorage.getItem('icapn-rigs')); const k = 'icapn-rig:' + r.current;
      const d = JSON.parse(localStorage.getItem(k));
      d.gear.mpk = ${JSON.stringify(MPK)};
      d.gear.daw = { name: 'DAW', channel: 1, toggles: [{ id: 'rec', cc: 20 }] };
      d.controls.push(${JSON.stringify(CONTROL)});
      localStorage.setItem(k, JSON.stringify(d)); return 1; })()`);
    await b.send('Page.reload');
    await until(`__sims.length > 0 && !!document.querySelector('#left .padc')`, 15000);
    await ev(H);
    await ev(`window.__esim = __sims.at(-1); window.__in = [];
      const s = __esim.sendMidi.bind(__esim); __esim.sendMidi = (m = []) => { __in.push(...m); return s(m); }; 1`);
    check('the MPK\'s pads: a cell each under the pedal', await ev(`document.querySelectorAll('#left .padc').length`) === 8);
    check('A1 shows its label; the others, dashed (no control)',
          await ev(`__t.pad('a1').textContent.includes('REC') && !__t.pad('a1').classList.contains('unset') && __t.pad('a2').classList.contains('unset')`));
    check('A1 lit as the pedal lights it: off red (10%)', await until(`/rgb\\(25, 7, 7\\)/.test(__t.light('a1'))`, 10000), await ev(`__t.light('a1')`));
    await ev(`__t.setting('play')`);
    await until(`__t.play()`, 2000);
    await ev(`__t.hit(__t.pad('a1'))`);
    check('Play, a click: its Note On to the pedal, then the Note Off', await until(`__in.join() === '153,36,127,137,36,0'`, 3000), await ev(`__in.join()`));
    check('...its steps ran: lit red at full', await until(`/rgb\\(255, 76, 76\\)/.test(__t.light('a1'))`, 5000), await ev(`__t.light('a1')`));
    check('...nothing selected', !(await ev(`__t.sel()`)).includes('Pad'));
    await ev(`__t.setting('edit')`);
    await until(`!__t.play()`, 2000);
    await ev(`__in.length = 0; __t.hit(__t.pad('a1'))`);
    check('Select, a click: the pad\'s panel', await until(`__t.title() === 'Pad A1'`, 3000), await ev(`__t.title()`));
    check('...not pressed', (await ev(`__in.length`)) === 0);
    await ev(`__t.hit(__t.pad('a3'))`);
    check('A3 (no control yet): its panel too', await until(`__t.title() === 'Pad A3'`, 3000), await ev(`__t.title()`));
    await ev(`(() => { const i = [...document.querySelectorAll('.form label.field input')][0];
      i.value = 'loop'; i.dispatchEvent(new Event('change', { bubbles: true })); return 1; })()`);
    check('its first edit makes it a control', await until(`(__t.doc().controls || []).some((c) => c.kind === 'pad' && c.part === 'a3' && c.label === 'loop')`, 3000));
    // The controller's state, from the pedal's stream: nothing answers the simulator's
    // Device Inquiry, so "?"; an Akai Identity Reply, "connected"; none for 7 s, gray again.
    const badge = `document.querySelector('#left .padrow .padlink')?.getAttribute('aria-label') ?? ''`;   // (a dot: green Connected, gray Not answering)
    check('the pads\' controller: gray (nothing answers the simulator)', await until(`${badge} === 'Not answering'`, 5000), await ev(badge));
    await ev(`__esim.sendMidi([0xf0, 0x7e, 0x00, 0x06, 0x02, 0x47, 0x55, 0x00, 0x19, 0x00, 1, 0, 0, 0, 0xf7]); 1`);
    check('...an Akai Identity Reply: green', await until(`${badge} === 'Connected'`, 5000), await ev(badge));
    check('...none for 7 s: gray again', await until(`${badge} === 'Not answering'`, 25000), await ev(badge));
    check('no errors on the page', b.errors.length === 0, b.errors.join('\n'));
  } finally { b.close(); }
}

const srv = await serve(ROOT);
try {
  const engines = process.env.ICAP_SIM_ENGINE ? [process.env.ICAP_SIM_ENGINE] : ['host', 'nemu'];
  for (const e of engines) await scenario(e, `http://127.0.0.1:${srv.port}`);
} finally { srv.stop(); }
console.log(failed ? `${failed} FAILED` : 'all passed');
process.exitCode = failed ? 1 : 0;
exitWhenIdle();
