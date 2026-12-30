// Add gear (web/editor/app/gear_picker.nim; ADVANCED-EDITOR.md, "Adding gear"): + Gear (or G)
// opens the gear list's search with nothing made yet; Esc clears, then closes, leaving the
// rig as it was; a search ("hx stomp") lists the device first, Enter adds it, named and
// mapped, and selects it; one not in the list ("zorblatt fuzz") offers the starters named
// as typed; blank gear's What is it? finds what it is in the list (a MiniLab 3 into it).
//   node sim/editor_gear_picker_selftest.mjs
//   PNG=/some/dir node sim/editor_gear_picker_selftest.mjs     Add gear, as pictures too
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
  const { proc: chrome, ws } = await launch_chrome(CHROME, mkdtempSync(join(tmpdir(), 'icapn-picker-')));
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
  gear: () => Object.keys(__t.doc().gear || {}).length,
  open: () => !!document.querySelector('.picker'),
  focused: () => document.activeElement === document.querySelector('.picker input'),
  type(v) { const i = document.querySelector('.picker input'); i.value = v; i.dispatchEvent(new Event('input', { bubbles: true })); return 1; },
  key(k) { (document.activeElement || document.body).dispatchEvent(new KeyboardEvent('keydown', { key: k, bubbles: true, cancelable: true })); return 1; },
  rows: () => [...document.querySelectorAll('.picker .prow')].map((r) => r.querySelector('.ptitle,b')?.textContent.trim()),
  heads: () => [...document.querySelectorAll('.picker h6')].map((h) => h.textContent).join('|'),
  click(sel, words) { const b = [...document.querySelectorAll(sel)].find((e) => !words || e.textContent.includes(words)); if (!b) return 0; b.click(); return 1; },
  title: () => document.querySelector('.form input.name')?.value ?? '',
  named: (n) => Object.values(__t.doc().gear || {}).find((g) => g.name === n),
}; 1`;

async function scenario(base) {
  const b = await browser();
  const { evaluate: ev } = b;
  const until = async (js, ms = 5000) => {
    const end = Date.now() + ms;
    for (;;) { const v = await ev(js).catch(() => false); if (v || Date.now() > end) return v; await sleep(50); }
  };
  try {
    await b.send('Page.navigate', { url: `${base}/web/editor/app/?example&engine=host` });
    await until(`typeof IcapSim !== 'undefined' && !!document.querySelector('.btn.connect')`, 15000);
    await ev(H);
    const n0 = await ev(`__t.gear()`);
    await ev(`__t.click('.bar .btn', '+ Gear')`);
    check('+ Gear: Add gear open, its search focused, nothing made', await until(`__t.open() && __t.focused()`) && (await ev(`__t.gear()`)) === n0,
          JSON.stringify(await ev(`[__t.open(), __t.focused(), __t.gear()]`)));
    check('...Controllers, Popular, Set it up yourself', /Controllers.*Popular.*Set it up yourself/.test(await ev(`__t.heads()`)), await ev(`__t.heads()`));
    await ev(`__t.key('Escape')`);
    check('Esc: closed, the rig as it was', await until(`!__t.open()`) && (await ev(`__t.gear()`)) === n0);
    await ev(`document.activeElement?.blur(); __t.key('g')`);
    check('G: open again', await until(`__t.open() && __t.focused()`));
    check('...closed with Cancel at its foot, as the other dialogs (no ✕ in its corner)',
          await ev(`!document.querySelector('.picker .x') && document.querySelector('.picker .pfoot .choices.row .btn')?.textContent === 'Cancel'`));
    await ev(`document.querySelector('.picker .pfoot .btn').click(); 1`);
    check('...Cancel: closed, the rig as it was', await until(`!__t.open()`) && (await ev(`__t.gear()`)) === n0);
    await ev(`document.activeElement?.blur(); __t.key('g')`);
    await until(`__t.open() && __t.focused()`);
    if (process.env.PNG) {
      const shot = async (name) => { const r = await b.send('Page.captureScreenshot', { format: 'png' });
        (await import('node:fs')).writeFileSync(join(process.env.PNG, name), Buffer.from(r.result.data, 'base64')); };
      await shot('picker-empty.png'); await ev(`__t.type('strymon')`); await sleep(300); await shot('picker-strymon.png'); await ev(`__t.type('')`);
    }
    await ev(`__t.type('hx stomp')`);
    check('"hx stomp": the HX Stomp first', await until(`/HX Stomp$/.test(__t.rows()[0] ?? '') || /HX StompDetailed/.test(__t.rows()[0] ?? '')`),
          JSON.stringify(await ev(`__t.rows().slice(0, 3)`)));
    await ev(`__t.key('Escape')`);
    check('...Esc: the search cleared, still open', await until(`__t.open() && document.querySelector('.picker input').value === ''`));
    await ev(`__t.type('hx stomp'); __t.key('Enter')`);
    check('...Enter: added, named, mapped, selected', await until(`!__t.open() && __t.gear() === ${n0 + 1} && /HX Stomp/.test(__t.title())`) &&
          await ev(`(() => { const g = Object.values(__t.doc().gear).find((g) => /HX Stomp/.test(g.name)); return !!g && (g.lists || []).length > 0; })()`),
          JSON.stringify(await ev(`[__t.open(), __t.gear(), __t.title()]`)));
    await ev(`__t.click('.bar .btn', '+ Gear')`);
    await until(`__t.open()`);
    await ev(`__t.type('zorblatt fuzz')`);
    check('"zorblatt fuzz": nothing called so, the starters named as typed',
          await until(`/Nothing called/.test(__t.heads()) && /Zorblatt Fuzz/.test(document.querySelector('.picker').textContent)`), await ev(`__t.heads()`));
    await ev(`__t.click('.picker .prow.starter', 'Effect pedal')`);
    check('...Effect pedal: "Zorblatt Fuzz", on and off and a level', await until(`!!__t.named('Zorblatt Fuzz')`) &&
          await ev(`(__t.named('Zorblatt Fuzz').toggles || []).length === 1 && (__t.named('Zorblatt Fuzz').knobs || []).length === 1`));
    await ev(`__t.click('.bar .btn', '+ Gear')`);
    await until(`__t.open()`);
    await ev(`__t.click('.picker .prow.starter', 'Something else')`);
    check('Something else: blank gear, its What is it? with Find it in the gear list', await until(`!!document.querySelector('.tpls .find')`));
    await ev(`__t.click('.tpls .find')`);
    check('...Find it: Add gear asks what it is', await until(`__t.open() && /What is/.test(document.querySelector('.picker h3').textContent)`));
    const n1 = await ev(`__t.gear()`);
    await ev(`__t.type('minilab'); __t.key('Enter')`);
    check('...the MiniLab 3, into that gear (none added)', await until(`!__t.open() && __t.gear() === ${n1} && !!__t.named('MiniLab 3')`) &&
          await ev(`(__t.named('MiniLab 3').dials || []).length === 8`), JSON.stringify(await ev(`[__t.gear(), Object.values(__t.doc().gear).map((g) => g.name)]`)));
    await ev(`document.dispatchEvent(new KeyboardEvent('keydown', { key: 'g', bubbles: true })); 1`);
    check('+ Gear (G): its Controllers', await until(`__t.open() && __t.heads().includes('Controllers')`), await ev(`__t.heads()`));
    await ev(`__t.click('.picker .prow', 'Akai')`);
    check('...Akai pads: under the pedal, 16 pads', await until(`!__t.open() && document.querySelectorAll('#left .padc').length >= 16`, 5000),
          await ev(`document.querySelectorAll('#left .padc').length`));
    await ev(`__t.click('.bar .btn', '+ Gear')`);
    await until(`__t.open()`);
    await ev(`__t.type('icap')`);
    check('"icap": the iCap\'n boards', await until(`/iCap'n/.test(__t.heads()) && /SuperMini/.test(document.querySelector('.picker .prows').textContent)`), await ev(`__t.heads()`));
    await ev(`__t.key('Escape'); __t.key('Escape')`);
    await b.send('Emulation.setDeviceMetricsOverride', { width: 390, height: 800, deviceScaleFactor: 1, mobile: true });
    await ev(`__t.click('.bar .btn', '+ Gear')`);
    await until(`__t.open()`);
    check('390 px wide: a full sheet', await until(`document.querySelector('.dialog.picker').getBoundingClientRect().height >= 780`),
          await ev(`document.querySelector('.dialog.picker').getBoundingClientRect().height`));
    check('no errors on the page', b.errors.length === 0, b.errors.join('\n'));
  } finally { b.close(); }
}

const srv = await serve(ROOT);
try { await scenario(`http://127.0.0.1:${srv.port}`); } finally { srv.stop(); }
console.log(failed ? `${failed} FAILED` : 'all passed');
process.exitCode = failed ? 1 : 0;
exitWhenIdle();
