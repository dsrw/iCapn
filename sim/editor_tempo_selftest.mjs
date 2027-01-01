// The rig's tempo in the editor (ADVANCED-EDITOR.md, "Tempo"; FIRMWARE-CHANGES 119), on the
// simulator: a footswitch's Tap tempo step (its ⓘ) and its LED's Blink with tempo (on by
// itself; off writes `"blink": false`, on again takes it out); a toggle's Blink with tempo
// (`"blink": "tempo"`); the Start / Stop / Continue step (Start at first, its ⓘ, Stop
// written). Settings: Tempo (120 BPM, its ⓘ; 60 written in the rig) and MIDI clock out
// (the STD10's USB and DIN, no Wireless; USB ticked: `clock_out`). The pedal live: the Tap
// tempo switch's LED flashes with the beat, twice as often at 120 BPM as at 60, and taps
// in Play at 300 ms (200 BPM) quicken it.
//   node sim/editor_tempo_selftest.mjs
//   ICAP_SIM_ENGINE=nemu node sim/editor_tempo_selftest.mjs     the emulator (the host engine by default)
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
  const { proc: chrome, ws } = await launch_chrome(CHROME, mkdtempSync(join(tmpdir(), 'icapn-tempo-')));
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

const AMP = { name: 'Amp', channel: 1, toggles: [{ id: 'boost', name: 'Boost', cc: 20 }] };
const SWITCHES = [
  { kind: 'switch', index: 1, label: 'TAP', on: { press: [{ op: 'tap_tempo' }] }, light: 6 },
  { kind: 'switch', index: 2, label: 'BST', on: { press: [{ op: 'toggle', gear: 'amp', part: 'boost' }] },
    light: { when: { on: 'amp', part: 'boost' }, color: 1 } },
  { kind: 'switch', index: 3, label: 'GO', on: { press: [{ op: 'transport', message: 'start' }] }, light: { while: 'down', color: 4 } }];

const H = `window.__t = {
  doc() { const r = JSON.parse(localStorage.getItem('icapn-rigs')); return JSON.parse(localStorage.getItem('icapn-rig:' + r.current)); },
  text: (sel) => document.querySelector(sel)?.textContent ?? '',
  click(sel, words) { const b = [...document.querySelectorAll(sel)].find((e) => !words || e.textContent.trim().includes(words)); if (!b) return 0; b.click(); return 1; },
  hit(el) {
    const o = { bubbles: true, cancelable: true, button: 0 };
    el.dispatchEvent(new PointerEvent('pointerdown', o));
    window.dispatchEvent(new PointerEvent('pointerup', o));
    el.dispatchEvent(new MouseEvent('click', o));
    return 1;
  },
  down(i) { const el = document.querySelector('#left .sw[data-id="' + i + '"]');
    el.dispatchEvent(new PointerEvent('pointerdown', { bubbles: true, cancelable: true, button: 0 })); return 1; },
  up(i) { const el = document.querySelector('#left .sw[data-id="' + i + '"]');
    window.dispatchEvent(new PointerEvent('pointerup', { bubbles: true, cancelable: true, button: 0 }));
    el.dispatchEvent(new MouseEvent('click', { bubbles: true, cancelable: true, button: 0 })); return 1; },
  led: (i) => document.querySelector('#left .sw[data-id="' + i + '"] .ring')?.style.cssText ?? '',
  box: (aria) => [...document.querySelectorAll('input[type=checkbox]')].find((e) => e.getAttribute('aria-label') === aria),
  sel: (aria) => [...document.querySelectorAll('select.in')].find((e) => e.getAttribute('aria-label') === aria),
  input: (aria) => [...document.querySelectorAll('input')].find((e) => e.getAttribute('aria-label') === aria),
  set(aria, v) { const s = __t.sel(aria); s.value = v; s.dispatchEvent(new Event('change', { bubbles: true })); return 1; },
  type(aria, v) { const s = __t.input(aria); s.value = String(v); s.dispatchEvent(new Event('input', { bubbles: true }));
    s.dispatchEvent(new Event('change', { bubbles: true })); s.dispatchEvent(new KeyboardEvent('keydown', { key: 'Enter', bubbles: true }));
    s.blur(); return 1; },
  ctl: (i) => __t.doc().controls.find((c) => c.kind === 'switch' && c.index === i),
  // Footswitch i's LED sampled every 20 ms for ms: how many times it went bright.
  flashes(i, ms) { return new Promise((r) => { const seen = []; const t0 = performance.now();
    const go = () => { seen.push(__t.led(i)); if (performance.now() - t0 < ms) setTimeout(go, 20); else {
      const lv = seen.map((s) => { const m = s.match(/rgb\\((\\d+), (\\d+), (\\d+)\\)/) || s.match(/#([0-9a-f]{6})/i);
        if (!m) return 0; if (m.length === 4) return Math.max(+m[1], +m[2], +m[3]);
        const n = parseInt(m[1], 16); return Math.max(n >> 16, (n >> 8) & 255, n & 255); });
      const top = Math.max(...lv), low = Math.min(...lv); let n = 0;
      for (let k = 1; k < lv.length; k++) if (lv[k] > (top + low) / 2 && lv[k - 1] <= (top + low) / 2) n++;
      r({ n, top, low }); } }; go(); }); },
}; 1`;

async function scenario(base) {
  const b = await browser();
  const { evaluate: ev } = b;
  const until = async (js, ms = 5000) => {
    const end = Date.now() + ms;
    for (;;) { const v = await ev(js).catch(() => false); if (v || Date.now() > end) return v; await sleep(50); }
  };
  const probs = async () => !/\d/.test(await ev(`document.querySelector('.bar .btn.probs')?.textContent ?? ''`));
  try {
    await b.send('Page.navigate', { url: `${base}/web/editor/app/?example&engine=${ENGINE}` });
    await until(`typeof IcapSim !== 'undefined' && !!document.querySelector('.btn.connect')`, 15000);
    await ev(`(() => { const r = JSON.parse(localStorage.getItem('icapn-rigs')); const k = 'icapn-rig:' + r.current;
      const was = JSON.parse(localStorage.getItem(k));     // (a rig of its own, the example's id)
      const d = { icapn: 1, name: 'Tempo rig', gear: { amp: ${JSON.stringify(AMP)} }, controls: ${JSON.stringify(SWITCHES)},
                  editor: was.editor };
      localStorage.setItem(k, JSON.stringify(d)); return 1; })()`);
    await b.send('Page.reload');
    await until(`__sims.length > 0 && !!document.querySelector('#left .sw[data-id="1"]')`, 15000);
    await ev(H);
    await ev(`document.querySelector('.bar .seg .btn.pick').click(); 1`);
    await sleep(200);

    // Footswitch 1: Tap tempo, blinking with the tempo by itself.
    await ev(`__t.hit(document.querySelector('#left .sw[data-id="1"]'))`);
    check('footswitch 1: its step is Tap tempo, with its ⓘ', await until(`__t.sel('Step 1')?.value === 'tap_tempo' &&
          !!__t.sel('Step 1').closest('.step').querySelector('.info, [class*=info]')`), await ev(`__t.sel('Step 1')?.value`));
    check('...Start / Stop / Continue among the steps', await ev(`[...__t.sel('Step 1').options].some((o) => o.value === 'transport' && o.textContent === 'Start / Stop / Continue')`));
    check('...its LED: Blink with tempo, on', await until(`__t.box('Blink with tempo')?.checked === true`), await ev(`__t.text('.right')`));
    await ev(`__t.box('Blink with tempo').click(); 1`);
    check('...off: "blink": false in the rig', await until(`__t.ctl(1).blink === false`), JSON.stringify(await ev(`__t.ctl(1)`)));
    await ev(`__t.box('Blink with tempo').click(); 1`);
    check('...on again: nothing written', await until(`__t.ctl(1).blink === undefined`), JSON.stringify(await ev(`__t.ctl(1)`)));
    await sleep(300);                                   // (drawn again before another's picked)

    // Footswitch 2: a toggle, off unless chosen; chosen, "blink": "tempo".
    await ev(`__t.hit(document.querySelector('#left .sw[data-id="2"]'))`);
    await sleep(300);
    check('footswitch 2 (a toggle): Blink with tempo, off', await until(`__t.box('Blink with tempo')?.checked === false`),
          await ev(`JSON.stringify([__t.text('.right .title'), __t.box('Blink with tempo')?.checked, __t.ctl(2).blink ?? null])`));
    await ev(`__t.box('Blink with tempo').click(); 1`);
    check('...on: "blink": "tempo"', await until(`__t.ctl(2).blink === 'tempo'`), JSON.stringify(await ev(`__t.ctl(2)`)));

    // Footswitch 3: Start / Stop / Continue.
    await ev(`__t.hit(document.querySelector('#left .sw[data-id="3"]'))`);
    check('footswitch 3: Start / Stop / Continue, Start, with its ⓘ', await until(`__t.sel('Step 1')?.value === 'transport' &&
          __t.sel('Step 1: which')?.value === 'start' && !!__t.sel('Step 1').closest('.step').querySelector('.info, [class*=info]')`),
          await ev(`[__t.sel('Step 1')?.value, __t.sel('Step 1: which')?.value]`));
    await ev(`__t.set('Step 1: which', 'stop')`);
    check('...Stop: in the rig', await until(`__t.ctl(3).on.press[0].message === 'stop'`), JSON.stringify(await ev(`__t.ctl(3)`)));
    check('...no problems', await probs());

    // Settings: Tempo and MIDI clock out (the STD10's ports).
    await ev(`__t.click('button', 'Settings')`);
    check('Settings: Tempo 120 BPM, with its ⓘ', await until(`__t.input('Tempo')?.value === '120' &&
          !!__t.input('Tempo').closest('.field').querySelector('.info, [class*=info]')`), await ev(`__t.input('Tempo')?.value`));
    check('...MIDI clock out: USB and DIN (the STD10 has no wireless port of its own)',
          await until(`!!__t.box('MIDI clock out: USB') && !!__t.box('MIDI clock out: DIN') && !__t.box('MIDI clock out: Wireless')`),
          await ev(`[...document.querySelectorAll('.clockout input')].map((e) => e.getAttribute('aria-label')).join()`));
    // The pedal live: the Tap tempo switch flashing at 120 BPM (about 3 times in 1.6 s).
    const f120 = await ev(`__t.flashes(1, 1600)`);
    check('the pedal live: footswitch 1 flashes with the beat at 120 BPM', f120.n >= 2 && f120.n <= 5 && f120.top > f120.low, JSON.stringify(f120));
    await ev(`__t.type('Tempo', 60)`);
    check('Tempo 60: in the rig', await until(`__t.doc().tempo === 60`), JSON.stringify(await ev(`__t.doc().tempo`)));
    await sleep(800);
    const f60 = await ev(`__t.flashes(1, 3200)`);
    check('...the pedal flashes at 60 BPM (about 3 times in 3.2 s)', f60.n >= 2 && f60.n <= 4, JSON.stringify(f60));
    await ev(`__t.box('MIDI clock out: USB').click(); 1`);
    check('MIDI clock out: USB ticked: in the rig', await until(`JSON.stringify(__t.doc().clock_out) === '["usb"]'`), JSON.stringify(await ev(`__t.doc().clock_out`)));
    check('...no problems', await probs());

    // Taps in Play, 300 ms apart (200 BPM): the flashes quicken.
    await ev(`document.querySelector('.bar .seg .btn.play').click(); 1`);
    await sleep(200);
    for (let k = 0; k < 5; k++) { await ev(`__t.down(1)`); await sleep(50); await ev(`__t.up(1)`); await sleep(250); }
    await sleep(200);
    const f200 = await ev(`__t.flashes(1, 1600)`);
    check('taps in Play at 300 ms: it flashes at 200 BPM (about 5 times in 1.6 s)', f200.n >= 4 && f200.n <= 7, JSON.stringify(f200));
    check('...the rig\'s tempo stays 60 (a tap is the one playing)', await ev(`__t.doc().tempo === 60`));
    check('no errors on the page', b.errors.length === 0, b.errors.join('\n'));
  } finally { b.close(); }
}

const srv = await serve(ROOT);
try { await scenario(`http://127.0.0.1:${srv.port}`); } catch (e) { failed++; console.log('FAIL', e.stack || e); } finally { srv.stop(); }
console.log(failed ? `${failed} FAILED` : 'all passed');
process.exitCode = failed ? 1 : 0;
exitWhenIdle();
