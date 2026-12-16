// One mode (PEDAL-CONNECT.md, "One mode"; ADVANCED-EDITOR.md, "The pedal"),
// end to end in a real browser on the editor's own simulator: the pedal is
// always live and the panel always editable; the click setting (Play, Both,
// Edit) and its modifiers decide what a click on a switch does; a press made
// on the pedal itself selects its switch only in Both and Edit; the page tabs
// move the pedal (and its page moves the tabs); Undo keeps what's been played;
// a rig that can't run leaves the last one that could running; a touch
// screen starts in Play. It prints how long the simulator's uploads take.
// (The same over a fake cable to a "real" pedal: editor_connect_selftest.)
//   node sim/editor_onemode_selftest.mjs            both engines
//   ICAP_SIM_ENGINE=host node sim/editor_onemode_selftest.mjs     one
// Needs Google Chrome (CHROME=path to override), python3, and the built
// editor and simulator (web/editor/build.sh, sim/web/build.sh).
import { spawn } from 'node:child_process';
import { mkdtempSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join, dirname } from 'node:path';
import { fileURLToPath } from 'node:url';
import { exitWhenIdle } from './exit-when-idle.mjs';

const HERE = dirname(fileURLToPath(import.meta.url));
const ROOT = join(HERE, '..');
const CHROME = process.env.CHROME ?? '/Applications/Google Chrome.app/Contents/MacOS/Google Chrome';
const SHOTS = process.env.SHOTS ?? '';          // a folder for screenshots, if wanted
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));

let failed = 0;
const check = (name, ok, extra = '') => {
  if (!ok) { failed++; console.log('FAIL', name, extra); } else console.log('ok  ', name);
};

// Every simulator the page makes, in window.__sims.
const SHIM = `(() => {
  window.__sims = [];
  let S = null;
  Object.defineProperty(window, 'IcapSim', { configurable: true, get: () => S, set(v) {
    S = function (o) { const s = new v(o); window.__sims.push(s); return s; };
  } });
})();`;

async function server() {
  const port = 8900 + Math.floor(Math.random() * 400);
  const p = spawn('python3', [join(ROOT, 'tools/serve.py'), String(port)], { cwd: ROOT, stdio: 'ignore' });
  for (let i = 0; i < 50; i++) {
    await sleep(100);
    try { await fetch(`http://127.0.0.1:${port}/web/editor/app/`); return { port, stop: () => p.kill() }; } catch {}
  }
  p.kill();
  throw new Error('the server did not start');
}

async function browser({ touch = false, width = 1400, height = 900 } = {}) {
  const port = 9300 + Math.floor(Math.random() * 500);
  const profile = mkdtempSync(join(tmpdir(), 'icapn-onemode-'));
  const chrome = spawn(CHROME, ['--headless=new', `--remote-debugging-port=${port}`, `--user-data-dir=${profile}`,
    '--no-first-run', '--no-default-browser-check', 'about:blank'], { stdio: 'ignore' });
  let ws;
  for (let i = 0; i < 50 && !ws; i++) {
    await sleep(200);
    try {
      const page = (await (await fetch(`http://127.0.0.1:${port}/json`)).json()).find((t) => t.type === 'page');
      if (page) ws = new WebSocket(page.webSocketDebuggerUrl);
    } catch {}
  }
  if (!ws) throw new Error('Chrome did not start');
  await new Promise((r) => ws.addEventListener('open', r));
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
  await send('Emulation.setDeviceMetricsOverride', { width, height, deviceScaleFactor: 1, mobile: touch });
  if (touch) {
    await send('Emulation.setTouchEmulationEnabled', { enabled: true, maxTouchPoints: 5 });
    await send('Emulation.setEmulatedMedia', { features: [{ name: 'pointer', value: 'coarse' }, { name: 'hover', value: 'none' }] });
  }
  await send('Page.addScriptToEvaluateOnNewDocument', { source: SHIM });
  const evaluate = async (js) => {
    const r = await send('Runtime.evaluate', { expression: js, returnByValue: true, awaitPromise: true });
    if (r.result?.exceptionDetails) throw new Error(r.result.exceptionDetails.exception?.description ?? 'error');
    return r.result?.result?.value;
  };
  const shot = async (name) => {
    if (!SHOTS) return;
    const r = await send('Page.captureScreenshot', { format: 'png' });
    writeFileSync(join(SHOTS, `${name}.png`), Buffer.from(r.result.data, 'base64'));
  };
  return { send, evaluate, shot, errors, close: () => { ws.close(); chrome.kill(); } };
}

// In the page: what's on it; a click on one of the drawing's switches with
// its modifiers (`sel`: the one that selects here, ⌘ on a Mac, else Ctrl);
// the simulator's own switch, as if pressed on it; what it was pressed.
const H = `
  window.__t = {
    mac: /mac|iphone|ipad/i.test((navigator.userAgentData && navigator.userAgentData.platform) || navigator.platform),
    text: (s) => [...document.querySelectorAll(s)].map((e) => e.textContent.trim()).join(' | '),
    click(sel, words) {
      const b = [...document.querySelectorAll(sel)].find((e) => !words || e.textContent.includes(words));
      if (!b) return 'no ' + sel + ' ' + (words || '');
      b.click(); return 'ok';
    },
    doc() { const r = JSON.parse(localStorage.getItem('icapn-rigs')); return JSON.parse(localStorage.getItem('icapn-rig:' + r.current)); },
    mods(m) { const o = { bubbles: true, cancelable: true, button: 0 };
      if (m.includes('sel')) o[__t.mac ? 'metaKey' : 'ctrlKey'] = true;
      if (m.includes('alt')) o.altKey = true;
      if (m.includes('ctrl')) o.ctrlKey = true;
      if (m.includes('right')) o.button = 2;
      return o; },
    hit(el, m = '') {
      const o = __t.mods(m);
      el.dispatchEvent(new PointerEvent('pointerdown', o));
      window.dispatchEvent(new PointerEvent('pointerup', o));
      if (o.button === 0) el.dispatchEvent(new MouseEvent('click', o));
      return 'ok';
    },
    sw(i, m = '') { return __t.hit(document.querySelector('#left .sw[data-id="' + i + '"]'), m); },
    tab(words, m = '') { return __t.hit([...document.querySelectorAll('.ptab')].find((e) => e.textContent.includes(words)), m); },
    sel: () => __t.text('.crumbs b'),
    setting: (v) => __t.click('.seg.clickuse button[data-click="' + v + '"]'),
    on: () => __t.text('.ptab.on'),
    drive: () => !!document.querySelector('.chip[data-id="drive"] .led.on'),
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
    await b.send('Page.navigate', { url: `${base}/web/editor/app/?engine=${engine}` });
    await until(`typeof IcapSim !== 'undefined' && !!document.querySelector('.btn.connect')`, 15000);
    await ev(`localStorage.setItem('icapn-sim-hidden', '0'); 1`);
    await b.send('Page.reload');
    await until(`__sims.length > 0 && !!document.querySelector('#left .sw')`, 15000);
    await ev(H);
    check('the band rig (the first example) is open', /Band rig/.test(await ev(`__t.doc().name`)), await ev(`__t.doc().name`));
    // The simulator: its switches' presses counted; its pages, as it says them.
    await ev(`window.__esim = __sims.at(-1); window.__downs = [];
      const d = __esim.switchDown.bind(__esim); __esim.switchDown = (i) => { __downs.push(i + 1); return d(i); };
      window.__simUps = []; const u = __esim.upload.bind(__esim);
      __esim.upload = (x) => { const t = performance.now(); return u(x).then((r) => { __simUps.push(Math.round(performance.now() - t)); return r; }); }; 1`);
    await sleep(1500);                                          // booted, on its first page
    check('no Edit/Play: the panel is a plain fieldset, never disabled', await ev(`!document.querySelector('fieldset:disabled') && !document.querySelector('.ro')`));
    check('a mouse: Both, at first', await ev(`!!document.querySelector('.seg.clickuse button.on[data-click="both"]')`),
          await ev(`__t.text('.seg.clickuse button.on')`));

    // A click, each setting, each modifier: [setting, modifiers, pressed?, selected?]
    const CASES = [['both', '', true, true], ['both', 'sel', false, true], ['both', 'alt', true, false],
      ['play', '', true, false], ['play', 'sel', false, true], ['play', 'alt', true, false],
      ['edit', '', false, true], ['edit', 'sel', false, true], ['edit', 'alt', true, false]];
    if (await ev(`__t.mac`)) CASES.push(['both', 'ctrl', false, false], ['edit', 'ctrl', false, false]);   // (a right-click there)
    CASES.push(['both', 'right', false, false]);
    let sw = 2;
    for (const [use, mods, wantPress, wantSel] of CASES) {
      await ev(`__t.setting('${use}')`);
      await ev(`__t.click('.chip', 'Drive')`);                  // something else selected first
      await sleep(150);
      const n = await ev(`__downs.length`);
      await ev(`__t.sw(${sw}, '${mods}')`);
      await sleep(900);                                         // (its press streams back meanwhile)
      const pressed = (await ev(`__downs.slice(${n})`)).includes(sw);
      const selected = (await ev(`__t.sel()`)).includes(`Footswitch ${sw}`);
      check(`${use}${mods ? ', ' + mods + '-click' : ', a click'}: ${wantPress ? 'pressed' : 'not pressed'}, ${wantSel ? 'selected' : 'selection unchanged'}`,
            pressed === wantPress && selected === wantSel, JSON.stringify({ pressed, selected, sel: await ev(`__t.sel()`) }));
      sw = sw === 5 ? 2 : sw + 1;
    }

    // The setting stays, on this device.
    await ev(`__t.setting('edit')`);
    await b.send('Page.reload');
    await until(`__sims.length > 0 && !!document.querySelector('#left .sw')`, 15000);
    await ev(H);
    check('the setting is remembered (Edit after a reload)', await ev(`!!document.querySelector('.seg.clickuse button.on[data-click="edit"]') && localStorage.getItem('icapn-click') === 'edit'`));
    await ev(`window.__esim = __sims.at(-1); window.__simUps = []; const u = __esim.upload.bind(__esim);
      __esim.upload = (x) => { const t = performance.now(); return u(x).then((r) => { __simUps.push(Math.round(performance.now() - t)); return r; }); }; 1`);
    await sleep(1500);

    // A press on the pedal itself (the simulator's own input): its switch selected, in Both and Edit.
    const pedalPress = async (i) => { await ev(`__esim.switchDown(${i - 1}); setTimeout(() => __esim.switchUp(${i - 1}), 80); 1`); await sleep(700); };
    for (const [use, follows] of [['edit', true], ['both', true], ['play', false]]) {
      await ev(`__t.setting('${use}')`);
      await ev(`__t.click('.chip', 'Drive')`);
      await sleep(150);
      await pedalPress(3);
      const s = await ev(`__t.sel()`);
      check(`${use}: a press on the pedal ${follows ? 'selects its switch' : 'leaves the selection'}`, s.includes('Footswitch 3') === follows, s);
    }
    await ev(`__t.setting('both')`);
    await ev(`__t.click('.chip', 'Drive')`);
    await sleep(200);
    await ev(`document.querySelector('.rbody input.in')?.focus(); 1`);
    await pedalPress(4);
    check('...not while a text field has focus', !(await ev(`__t.sel()`)).includes('Footswitch'), await ev(`__t.sel()`));
    await ev(`document.activeElement?.blur(); __t.click('.docname'); 1`);
    await sleep(200);
    await pedalPress(4);
    check('...nor with a menu open', !(await ev(`__t.sel()`)).includes('Footswitch') && await ev(`!!document.querySelector('.menu')`), await ev(`__t.sel()`));
    await ev(`window.dispatchEvent(new KeyboardEvent('keydown', { key: 'Escape', bubbles: true })); 1`);
    await sleep(200);
    await pedalPress(4);
    check('...and does once they\'re gone', (await ev(`__t.sel()`)).includes('Footswitch 4'), await ev(`__t.sel()`));

    // Pages: the tabs move the pedal; the pedal moves the tabs.
    check('on the first page', /Main/.test(await ev(`__t.on()`)), await ev(`__t.on()`));
    await ev(`__t.tab('Effects')`);
    check('a tab: the editor on that page', await until(`/Effects/.test(__t.on())`, 3000), await ev(`__t.on()`));
    await sleep(500);
    check('...and the pedal too: its next page from there is the third', (await pedalPress(10), await until(`/Keys/.test(__t.on())`, 3000)),
          await ev(`__t.on()`));
    await pedalPress(10);
    check('the pedal\'s page: the tabs follow (round to the first)', await until(`/Main/.test(__t.on())`, 3000), await ev(`__t.on()`));
    await ev(`__t.tab('Keys', 'sel')`);
    await sleep(500);
    check(`${'⌘'}-click (Ctrl) on a tab: its settings, the pedal stays`, /Page: Keys/.test(await ev(`__t.sel()`)) && /Main/.test(await ev(`__t.on()`)),
          await ev(`__t.sel() + ' / ' + __t.on()`));
    await ev(`__t.tab('Effects')`);
    await sleep(400);
    await ev(`document.querySelector('.ptab.on .pedit').click(); 1`);
    await sleep(300);
    check('the current tab\'s ✎: its settings', /Page: Effects/.test(await ev(`__t.sel()`)), await ev(`__t.sel()`));
    // A new page: the pedal goes there once it has it.
    await ev(`__t.click('.ptab.add')`);
    const added = await until(`document.querySelectorAll('.ptab:not(.add)').length === 4 && /Page 4/.test(__t.on())`, 3000);
    await sleep(1500);
    check('+ page: the editor on it, and so is the pedal (it stays there)', added && /Page 4/.test(await ev(`__t.on()`)), await ev(`__t.on()`));
    await pedalPress(10);
    check('...the pedal\'s next from the new last page: round to the first', await until(`/Main/.test(__t.on())`, 3000), await ev(`__t.on()`));
    await ev(`window.dispatchEvent(new KeyboardEvent('keydown', { key: 'z', metaKey: true, ctrlKey: !__t.mac, bubbles: true })); 1`);
    check('Undo: the page goes again', await until(`document.querySelectorAll('.ptab:not(.add)').length === 3`, 3000));
    await sleep(800);

    // Undo while playing keeps what's been played.
    await ev(`__t.setting('play')`);
    const was = await ev(`__t.drive()`);
    await ev(`__t.sw(1)`);                                       // DRV: the drive toggles
    check('a click plays: the drive toggles', await until(`__t.drive() === ${!was}`, 3000));
    await ev(`__t.click('.sechead .btn', 'Settings')`);
    await sleep(300);
    const n0 = await ev(`__simUps.length`);
    await ev(`[...document.querySelectorAll('.rbody label.field')].find((l) => l.textContent.trim() === 'Switches').querySelector('input').click(); 1`);
    await until(`__simUps.length > ${n0}`, 5000);
    await ev(`window.dispatchEvent(new KeyboardEvent('keydown', { key: 'z', metaKey: true, ctrlKey: !__t.mac, bubbles: true })); 1`);
    const undone = await until(`__simUps.length > ${n0 + 1}`, 5000);
    await sleep(600);
    check('Undo (⌘Z) while it plays: the change goes, as an upload', !!undone);
    check('...and the drive is as it was played', (await ev(`__t.drive()`)) === !was);
    await ev(`__t.sw(1)`);
    check('...and plays on from there', await until(`__t.drive() === ${was}`, 3000));

    // A rig that can't run: the pedal carries on with the last that could.
    const sims = await ev(`__sims.length`);
    const nUp = await ev(`__simUps.length`);
    await ev(`(() => { const d = __t.doc(); const c = d.controls.find((c) => c.kind === 'switch' && c.index === 1 && c.page === 'main');
      c.on.press = [{ op: 'knob', gear: 'delay', part: 'mix', value: { input: 'bogus' } }]; icapCommit(JSON.stringify(d)); return 1; })()`);
    await sleep(800);
    check('a rig it can\'t run: said so', /last version/.test(await ev(`__t.text('.simnote')`)) && /⚠/.test(await ev(`__t.text('.btn.probs')`)),
          await ev(`__t.text('.simnote') + ' / ' + __t.text('.btn.probs')`));
    check('...the simulator not stopped or restarted, nothing sent', (await ev(`__sims.length`)) === sims &&
          (await ev(`__simUps.length`)) === nUp && await ev(`!!__esim && !!document.getElementById('screen')`));
    const before = await ev(`__t.drive()`);
    await ev(`__t.sw(1)`);
    check('...it plays the last rig that could run (switch 1 still the drive)', await until(`__t.drive() === ${!before}`, 3000));
    await ev(`window.dispatchEvent(new KeyboardEvent('keydown', { key: 'z', metaKey: true, ctrlKey: !__t.mac, bubbles: true })); 1`);
    check('...fixed (Undo): it holds this rig again', await until(`!/last version/.test(__t.text('.simnote')) && (() => { const p = JSON.parse(icapLiveProbe()).sim; return p && p.sent === p.doc; })()`, 5000),
          await ev(`icapLiveProbe() + ' ' + __t.text('.simnote')`));
    await b.shot(`${engine}-onemode`);

    // How long the simulator's uploads take (an edit each).
    const ups = await ev(`__simUps`);
    const sorted = [...ups].sort((x, y) => x - y);
    console.log(`  ${engine}: ${ups.length} uploads to the simulator, ms: ${JSON.stringify(ups)} (median ${sorted[sorted.length >> 1]})`);
    check('no page errors', b.errors.length === 0, b.errors.slice(0, 3).join('\n'));
  } finally {
    b.close();
  }
}

// A touch screen: Play at first, and the page fits a phone.
async function touch(base) {
  console.log('-- touch');
  const b = await browser({ touch: true, width: 390, height: 844 });
  const { evaluate: ev } = b;
  const until = async (js, ms = 8000) => {
    const end = Date.now() + ms;
    for (;;) { const v = await ev(js).catch(() => false); if (v || Date.now() > end) return v; await sleep(50); }
  };
  try {
    await b.send('Page.navigate', { url: `${base}/web/editor/app/` });
    await until(`__sims.length > 0 && !!document.querySelector('#left .sw')`, 15000);
    await ev(H);
    check('a touch screen: Play, at first', await ev(`!!document.querySelector('.seg.clickuse button.on[data-click="play"]')`),
          await ev(`__t.text('.seg.clickuse button.on') + ' ' + matchMedia('(pointer: coarse)').matches`));
    check('...no sideways scrolling', await ev(`document.documentElement.scrollWidth <= innerWidth + 1`),
          await ev(`document.documentElement.scrollWidth + ' > ' + innerWidth`));
    await b.shot('touch');
    check('no page errors', b.errors.length === 0, b.errors.slice(0, 3).join('\n'));
  } finally {
    b.close();
  }
}

const srv = await server();
try {
  const engines = process.env.ICAP_SIM_ENGINE ? [process.env.ICAP_SIM_ENGINE] : ['nemu', 'host'];
  for (const e of engines) await scenario(e === 'js' ? 'nemu' : e, `http://127.0.0.1:${srv.port}`);
  await touch(`http://127.0.0.1:${srv.port}`);
} finally {
  srv.stop();
}
console.log(failed ? `${failed} failed` : 'all passed');
exitWhenIdle(failed ? 1 : 0);
