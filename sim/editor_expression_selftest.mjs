// An expression pedal's panel in the editor (ADVANCED-EDITOR.md; FIRMWARE-CHANGES 116), on the
// simulator: its Calibration says the full range; Calibrate… and EXP 1's slider dragged from
// 20% to 80%: the reading and the heel and toe found, Save; it's the simulator's (SETTINGS
// says so), kept through a change to the rig and put back when the simulator restarts, never
// in the rig; Reset to full range puts it back. Its Curve (the rig's): Linear unless set,
// Logarithmic written in the rig, Linear taken out. A footswitch's Sweep a knob step: its fields
// (to, over ms, and back) and its ⓘ.
//   node sim/editor_expression_selftest.mjs
//   ICAP_SIM_ENGINE=nemu node sim/editor_expression_selftest.mjs     the emulator (the host engine by default)
// Needs Google Chrome (CHROME=path to override) and the built editor and simulator
// (web/editor/build.sh, sim/web/build.sh).
import { mkdtempSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join, dirname } from 'node:path';
import { fileURLToPath } from 'node:url';
import { exitWhenIdle } from './exit-when-idle.mjs';
import { server as serve, chrome as launch_chrome } from './editor-harness.mjs';

const HERE = dirname(fileURLToPath(import.meta.url));
const ROOT = join(HERE, '..');
const CHROME = process.env.CHROME ?? '/Applications/Google Chrome.app/Contents/MacOS/Google Chrome';
const ENGINE = process.env.ICAP_SIM_ENGINE ?? 'host';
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
  const { proc: chrome, ws } = await launch_chrome(CHROME, mkdtempSync(join(tmpdir(), 'icapn-exp-')));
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

const WAH = { name: 'Wah', channel: 1, knobs: [{ id: 'pos', name: 'Position', cc: 11 }] };
const EXP1 = { kind: 'expression', index: 1, on: { change: [{ op: 'knob', gear: 'wah', part: 'pos', value: { input: 'position' } }] } };
const SW1 = { kind: 'switch', index: 1, label: 'SWP', on: { press: [{ op: 'sweep', gear: 'wah', part: 'pos', to: 127, ms: 400 }] } };

const H = `window.__t = {
  doc() { const r = JSON.parse(localStorage.getItem('icapn-rigs')); return JSON.parse(localStorage.getItem('icapn-rig:' + r.current)); },
  text: (sel) => document.querySelector(sel)?.textContent ?? '',
  click(sel, words) { const b = [...document.querySelectorAll(sel)].find((e) => !words || e.textContent.trim() === words); if (!b) return 0; b.click(); return 1; },
  hit(el) {
    const o = { bubbles: true, cancelable: true, button: 0 };
    el.dispatchEvent(new PointerEvent('pointerdown', o));
    window.dispatchEvent(new PointerEvent('pointerup', o));
    el.dispatchEvent(new MouseEvent('click', o));
    return 1;
  },
  slide(v) { const s = document.querySelector('#left .exp[data-id="1"] input[type=range]'); s.value = String(v);
    s.dispatchEvent(new Event('input', { bubbles: true })); return 1; },
  sim: () => __sims.at(-1),
  async cal() { const x = await __t.sim().link.readSettings(); return [x.exp1_cal_min, x.exp1_cal_max]; },
}; 1`;

async function scenario(base) {
  const b = await browser();
  const { evaluate: ev } = b;
  const until = async (js, ms = 5000) => {
    const end = Date.now() + ms;
    for (;;) { const v = await ev(js).catch(() => false); if (v || Date.now() > end) return v; await sleep(50); }
  };
  try {
    await b.send('Page.navigate', { url: `${base}/web/editor/app/?example&engine=${ENGINE}` });
    await until(`typeof IcapSim !== 'undefined' && !!document.querySelector('.btn.connect')`, 15000);
    await ev(`(() => { const r = JSON.parse(localStorage.getItem('icapn-rigs')); const k = 'icapn-rig:' + r.current;
      const d = JSON.parse(localStorage.getItem(k));
      d.gear.wah = ${JSON.stringify(WAH)};
      d.name = 'Wah rig';
      d.controls = (d.controls || []).filter((c) => !(c.kind === 'expression' && c.index === 1) && !(c.kind === 'switch' && c.index === 1));
      d.controls.push(${JSON.stringify(EXP1)}, ${JSON.stringify(SW1)});
      localStorage.setItem(k, JSON.stringify(d)); return 1; })()`);
    await b.send('Page.reload');
    await until(`__sims.length > 0 && !!document.querySelector('#left .exp[data-id="1"]')`, 15000);
    await ev(H);
    await ev(`document.querySelector('.bar .seg .btn.pick').click(); 1`);
    await sleep(200);
    await ev(`__t.hit(document.querySelector('#left .exp[data-id="1"]'))`);
    check('Expression pedal 1 selected: its Calibration says the full range',
          await until(`/Not calibrated, so it uses the full range/.test(__t.text('.calib'))`, 8000), await ev(`__t.text('.right')`));

    await ev(`__t.slide(64)`); await sleep(150);                   // (where it rests: the heel and toe start there)
    await ev(`__t.click('.calib button', 'Calibrate…')`);
    check('Calibrate…: drag the slider, Save not yet', await until(`/Drag the EXP 1 slider/.test(__t.text('.calib')) &&
          document.querySelector('.calib .btn.primary')?.disabled === true`), await ev(`__t.text('.calib')`));
    for (const v of [64, 26, 102, 70]) { await ev(`__t.slide(${v})`); await sleep(150); }
    check('...rocked from 20% to 80%: the reading and the heel and toe', await until(`/Now 55% · heel 20% to toe 80%/.test(__t.text('.calnow'))`),
          await ev(`__t.text('.calnow')`));
    await ev(`__t.click('.calib .btn.primary', 'Save')`);
    check('Save: "Heel is at 20% and toe at 80%."', await until(`/Heel is at 20% and toe at 80%\\./.test(__t.text('.calib'))`), await ev(`__t.text('.calib')`));
    const want = [Math.round(26 * 4095 / 127), Math.round(102 * 4095 / 127)];
    const near = (c) => Array.isArray(c) && Math.abs(c[0] - want[0]) <= 2 && Math.abs(c[1] - want[1]) <= 2;
    const kept = await ev(`__t.cal()`);
    check('...the simulator has it (SETTINGS)', near(kept), JSON.stringify([kept, want]));
    check('...not in the rig', !JSON.stringify(await ev(`__t.doc()`)).includes('cal_'));

    // A change to the rig goes to the simulator as an upload: the calibration stays (the pedal's own).
    await ev(`(() => { const s = [...document.querySelectorAll('select.in')].find((e) => e.getAttribute('aria-label') === 'Range');
      s.value = 'own'; s.dispatchEvent(new Event('change', { bubbles: true })); return 1; })()`);
    check('a change to the rig: the range its own', await until(`!!__t.doc().controls.find((c) => c.kind === 'expression' && c.index === 1).range`));
    await sleep(500);
    check('...the calibration kept', near(await ev(`__t.cal()`)), JSON.stringify(await ev(`__t.cal()`)));
    // Restarted (↻ Restart, or drawn for another board): the editor puts it back.
    const n = await ev(`__sims.length`);
    await ev(`__t.click('button', '↻ Restart')`);
    check('↻ Restart: a new simulator', await until(`__sims.length > ${n}`, 8000));
    check('...with the calibration back on it', await until(`(async () => { const c = await __t.cal(); return ${JSON.stringify(want)}.every((w, k) => Math.abs(c[k] - w) <= 2); })()`, 5000),
          JSON.stringify(await ev(`__t.cal()`)));
    check('...the panel says it still', await until(`/Heel is at 20% and toe at 80%\\./.test(__t.text('.calib'))`), await ev(`__t.text('.calib')`));

    await ev(`__t.click('.calib button', 'Reset to full range')`);
    check('Reset to full range: the full range again', await until(`/Not calibrated, so it uses the full range/.test(__t.text('.calib'))`) &&
          await until(`(async () => (await __t.cal()).join() === '0,4095')()`), JSON.stringify(await ev(`__t.cal()`)));

    // Curve (the rig's): Linear unless set; Logarithmic written down, Linear takes it out.
    const curve = `[...document.querySelectorAll('select.in')].find((e) => e.getAttribute('aria-label') === 'Curve')`;
    const exp1 = `__t.doc().controls.find((c) => c.kind === 'expression' && c.index === 1)`;
    check('Curve: Linear, with its ⓘ', await until(`${curve}?.value === 'linear' && ${curve}.closest('.field').querySelector('.info, [class*=info]') !== null`),
          await ev(`${curve}?.value`));
    await ev(`(() => { const s = ${curve}; s.value = 'logarithmic'; s.dispatchEvent(new Event('change', { bubbles: true })); return 1; })()`);
    check('...Logarithmic: in the rig', await until(`${exp1}.curve === 'logarithmic'`), JSON.stringify(await ev(exp1)));
    check('...the rig still has no problems', !/\d/.test(await ev(`document.querySelector('.bar .btn.probs')?.textContent ?? ''`)));
    await ev(`(() => { const s = ${curve}; s.value = 'linear'; s.dispatchEvent(new Event('change', { bubbles: true })); return 1; })()`);
    check('...Linear: none written', await until(`${exp1}.curve === undefined`), JSON.stringify(await ev(exp1)));

    // A footswitch's Sweep a knob step: to, over (ms), and back, its ⓘ.
    await ev(`__t.hit(document.querySelector('#left .sw[data-id="1"]'))`);
    const kindSel = `[...document.querySelectorAll('.step select.in')].find((e) => e.getAttribute('aria-label') === 'Step 1')`;
    check('footswitch 1: its step is Sweep a knob', await until(`${kindSel}?.value === 'sweep'`), await ev(`${kindSel}?.value`));
    const field = (aria) => `[...document.querySelectorAll('.step input')].find((e) => e.getAttribute('aria-label') === '${aria}')`;
    check('...to 127 over 400 ms', await until(`${field('Step 1: to')}?.value === '127' && ${field('Step 1: milliseconds')}?.value === '400'`),
          await ev(`[${field('Step 1: to')}?.value, ${field('Step 1: milliseconds')}?.value]`));
    check('...and back, with an ⓘ', await ev(`/and back/.test(document.querySelector('.step').textContent) && !!document.querySelector('.step .info, .step [class*=info]')`));
    await ev(`(() => { const c = [...document.querySelectorAll('.step input[type=checkbox]')][0]; c.click(); return 1; })()`);
    const sw1 = `__t.doc().controls.find((c) => c.kind === 'switch' && c.index === 1)`;
    check('...and back ticked: in the step', await until(`${sw1}.on.press[0].back === true`), JSON.stringify(await ev(sw1)));
    check('...no problems', !/\d/.test(await ev(`document.querySelector('.bar .btn.probs')?.textContent ?? ''`)));
    check('no errors on the page', b.errors.length === 0, b.errors.join('\n'));
  } finally { b.close(); }
}

const srv = await serve(ROOT);
try { await scenario(`http://127.0.0.1:${srv.port}`); } catch (e) { failed++; console.log('FAIL', e.stack || e); } finally { srv.stop(); }
console.log(failed ? `${failed} FAILED` : 'all passed');
process.exitCode = failed ? 1 : 0;
exitWhenIdle();
