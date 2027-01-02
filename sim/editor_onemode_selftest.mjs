// One mode (PEDAL-CONNECT.md, "One mode"; ADVANCED-EDITOR.md, "The pedal"),
// end to end in a real browser on the editor's own simulator: the pedal is
// always live and the panel always editable; the picker (off: Play, at every
// load; on: Select) and the modifiers decide what a click on a switch does; a
// press made on the pedal itself selects its switch only in Select; the page tabs
// move the pedal (and its page moves the tabs); Undo keeps what's been played;
// a rig that can't run leaves the last one that could running; a touch
// screen starts in Play too. It prints how long the simulator's uploads take.
// (The same over a fake cable to a "real" pedal: editor_connect_selftest.)
//   node sim/editor_onemode_selftest.mjs            both engines
//   ICAP_SIM_ENGINE=host node sim/editor_onemode_selftest.mjs     one
//   ICAP_WORDS_ONLY=1 node sim/editor_onemode_selftest.mjs        only the panel's words
// Needs Google Chrome (CHROME=path to override) and the built
// editor and simulator (web/editor/build.sh, sim/web/build.sh).
import { mkdtempSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join, dirname } from 'node:path';
import { fileURLToPath } from 'node:url';
import { exitWhenIdle } from './exit-when-idle.mjs';
import { server as serve, chrome as launch_chrome } from './editor-harness.mjs';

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

const server = () => serve(ROOT);

async function browser({ touch = false, width = 1400, height = 900 } = {}) {
  const { proc: chrome, ws } = await launch_chrome(CHROME, mkdtempSync(join(tmpdir(), 'icapn-onemode-')));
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
    sel: () => document.querySelector('.rbody')?.dataset.sel ?? '',
    play: () => document.querySelector('.bar .btn.pick')?.getAttribute('aria-pressed') === 'false',
    setting(v) { document.querySelector('.bar .seg .btn.' + (v === 'play' ? 'play' : 'pick')).click(); return 1; },
    on: () => __t.text('.ptab.on'),
    drive: () => !!document.querySelector('.chip[data-id="drive"] .led.on'),
    item: (t, id) => document.querySelector('#left [data-t="' + t + '"][data-id="' + id + '"]'),
    pick: (id) => new Promise((r) => requestAnimationFrame(() => requestAnimationFrame(() =>   // (after a redraw: the picker's state)
      r(__t.hit(__t.item('gear', id), __t.play() ? 'sel' : ''))))),   // gear selected, in any setting
    lit: (id) => !!document.querySelector('.pill[data-id="' + id + '"] .dot.lit'),
    marks: () => ({ sel: document.querySelectorAll('#left .sel').length, rel: document.querySelectorAll('#left .rel').length,
                    lines: document.querySelectorAll('#lines path').length }),
    led: (i) => document.querySelector('#left .sw[data-id="' + i + '"] .ring').style.cssText,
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
    const lit = (sel) => `(() => { const c = document.querySelector('${sel}'); if (!c) return false; const d = c.getContext('2d').getImageData(0, 0, 240, 240).data;
      for (let i = 3; i < d.length; i += 4) if (d[i - 1] || d[i - 2] || d[i - 3]) return true; return false; })()`;
    check('a fresh start (nothing saved; ?example: the band rig, not an empty one) shows the pedal\'s screen in its drawing, no section of its own',
          await until(`!!document.querySelector('#left .pedal.hw .sws.hw .scr canvas#screen.lcd') && !document.querySelector('.screenband') &&
            !document.querySelector('.right .sim') && ${lit('#screen')}`, 8000),
          await ev(`document.querySelector('#screen')?.parentElement.className + ' / band: ' + !!document.querySelector('.screenband')`));
    // Where it is, as on the STD10: the screen between columns 2 and 3 (switches 2, 3, 7, 8 round it), the
    // encoder between 3 and 4 (3, 4, 8, 9), both across the rows; the expression pedals side by side.
    const at = await ev(`(() => { const r = (e) => e.getBoundingClientRect(), c = (e) => { const b = r(e); return [b.left + b.width / 2, b.top + b.height / 2]; };
      const sw = (i) => c(document.querySelector('#left .sw[data-id="' + i + '"]'));
      const [sx, sy] = c(document.querySelector('#left .scr')), [ex, ey] = c(document.querySelector('#left .sws .encctl'));
      const e1 = r(document.querySelector('#left .exp[data-id="1"]')), e2 = r(document.querySelector('#left .exp[data-id="2"]'));
      return { screen: sw(2)[0] < sx && sx < sw(3)[0] && sw(7)[0] < sx && sx < sw(8)[0] && sw(2)[1] < sy && sy < sw(7)[1],
               encoder: sw(3)[0] < ex && ex < sw(4)[0] && sw(8)[0] < ex && ex < sw(9)[0] && sw(3)[1] < ey && ey < sw(8)[1],
               sliders: Math.abs(e1.top - e2.top) < 2 && e1.right <= e2.left,
               small: r(document.querySelector('#left .scr canvas')).width < 170 }; })()`);
    check('...between switches 2, 3, 7 and 8; the encoder between 3, 4, 8 and 9; the expression pedals side by side; the screen small',
          at.screen && at.encoder && at.sliders && at.small, JSON.stringify(at));
    await ev(`document.querySelector('#left .scr').click(); 1`);
    check('a click on the screen: Screen selected, its panel with the screen larger at its top, its buttons under it',
          await until(`document.querySelector('.right .title')?.textContent === 'Screen' && !!document.querySelector('#left .scr.sel') &&
            !document.querySelector('#left .pedal.picked') &&
            document.querySelector('.rbody .form > .title + .sim.bigscreen canvas#screenbig.lcd') != null &&
            !!document.querySelector('.sim.bigscreen .enc [data-hold]') && ${lit('#screenbig')} &&
            document.querySelector('#screenbig').getBoundingClientRect().width > document.querySelector('#screen').getBoundingClientRect().width`, 5000),
          await ev(`document.querySelector('.right .title')?.textContent`));
    await ev(`document.querySelector('#left .pedalhead').click(); 1`);
    check('...the pedal folded: the panel\'s screen still drawn', await until(`!document.querySelector('#left .pedal') && ${lit('#screenbig')}`, 3000));
    await ev(`document.querySelector('#left .pedalhead').click(); 1`);
    check('...and opened again: the drawing\'s drawn', await until(lit('#screen'), 3000));
    await b.send('Page.reload');
    await until(`__sims.length > 0 && !!document.querySelector('#left .sw')`, 15000);
    await ev(H);
    check('?example: the band rig (the first example) is open, not an empty rig', /Band rig/.test(await ev(`__t.doc().name`)), await ev(`__t.doc().name`));
    // The tuner's own steps are Screen's: When it opens, When it closes; a step added there is the rig's
    // (`gear.pedal.tuner`), and Undo takes it out again.
    await ev(`document.querySelector('#left .scr').click(); 1`);
    check('Screen: its Tuner, with When it opens and When it closes',
          await until(`(() => { const t = document.querySelector('.rbody .tunersteps'); return !!t && t.querySelector('h4')?.textContent === 'Tuner' &&
            [...t.querySelectorAll('.partsteps .evhead h4')].map((h) => h.textContent).join('|') === 'When it opens|When it closes'; })()`, 3000),
          await ev(`document.querySelector('.rbody .tunersteps')?.textContent.slice(0, 200) ?? 'none'`));
    const tunerOn = `(__t.doc().gear?.pedal?.tuner?.do_on || []).length`;
    await ev(`[...document.querySelectorAll('.rbody .tunersteps .partsteps')][0].querySelector('.btn').click(); 1`);
    check('...+ Add a step in When it opens: in the rig, under the Pedal\'s tuner',
          await until(`${tunerOn} === 1 && !__t.doc().gear?.pedal?.tuner?.do_off && document.querySelectorAll('.rbody .tunersteps .partsteps')[0].querySelectorAll('[data-drag="step"]').length === 1`, 3000),
          await ev(`JSON.stringify(__t.doc().gear?.pedal ?? null)`));
    await ev(`window.dispatchEvent(new KeyboardEvent('keydown', { key: 'z', metaKey: true, ctrlKey: !__t.mac, bubbles: true })); 1`);
    check('...Undo: it goes, and nothing of the tuner\'s is left', await until(`!__t.doc().gear?.pedal?.tuner`, 3000),
          await ev(`JSON.stringify(__t.doc().gear?.pedal ?? null)`));
    // The simulator: its switches' presses counted; its pages, as it says them.
    await ev(`window.__esim = __sims.at(-1); window.__downs = [];
      const d = __esim.switchDown.bind(__esim); __esim.switchDown = (i) => { __downs.push(i + 1); return d(i); };
      window.__midi = []; const tm = __esim.takeMidi.bind(__esim);
      __esim.takeMidi = () => { const m = tm(); if (m && m.length) __midi.push(...m); return m; };
      window.__simUps = []; const u = __esim.upload.bind(__esim);
      __esim.upload = (x) => { const t = performance.now(); return u(x).then((r) => { __simUps.push(Math.round(performance.now() - t)); return r; }); }; 1`);
    await sleep(1500);                                          // booted, on its first page
    check('no Edit/Play: the panel is a plain fieldset, never disabled', await ev(`!document.querySelector('fieldset:disabled') && !document.querySelector('.ro')`));
    check('a mouse: Select, at first', !(await ev(`__t.play()`)));
    await ev(`__t.setting('play')`);
    check('Play: the pointer a hand over the drawing\'s switches', await until(`getComputedStyle(document.querySelector('#left .sw')).cursor === 'pointer'`, 2000));

    // A click, each setting, each modifier: [setting, modifiers, pressed?, selected?]
    const CASES = [['play', '', true, false], ['play', 'sel', false, true], ['play', 'alt', true, false],
      ['edit', '', false, true], ['edit', 'sel', true, false], ['edit', 'alt', true, false]];
    if (await ev(`__t.mac`)) CASES.push(['play', 'ctrl', false, false], ['edit', 'ctrl', false, false]);   // (a right-click there)
    CASES.push(['edit', 'right', false, false]);
    let sw = 2;
    for (const [use, mods, wantPress, wantSel] of CASES) {
      await ev(`__t.setting('${use}')`);
      await ev(`__t.pick('drive')`);                            // something else selected first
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

    // An expression pedal's slider: in Select a click there selects it (the slider takes no pointer), in Play it's the pedal.
    await ev(`__t.setting('edit')`);
    await ev(`__t.pick('drive')`);
    await sleep(150);
    const slider = `document.querySelector('#left .exp[data-id="1"] input[type=range]')`;
    check('Select: the expression pedal\'s slider takes no pointer', await until(`getComputedStyle(${slider}).pointerEvents === 'none'`, 2000));
    await ev(`__t.hit(document.querySelector('#left .exp[data-id="1"]'))`);
    check('...a click there selects it', await until(`/Expression|EXP/.test(__t.sel())`, 2000), await ev(`__t.sel()`));
    await ev(`__t.setting('play')`);
    check('Play: the slider is the pedal again', await until(`getComputedStyle(${slider}).pointerEvents !== 'none'`, 2000));

    // The screen in Play: the pedal's body (a click nothing, ⌘-click (Ctrl) the pedal selected).
    await ev(`__t.setting('play')`);
    await ev(`__t.pick('drive')`);
    await sleep(150);
    await ev(`__t.hit(document.querySelector('#left .scr'))`);
    await sleep(300);
    check('Play: a click on the screen opens it too (Screen: it larger, its buttons)', await until(`document.querySelector('.right .title')?.textContent === 'Screen' &&
          !!document.querySelector('.sim.bigscreen canvas#screenbig')`, 2000), await ev(`__t.sel()`));
    await ev(`__t.pick('drive')`);
    await sleep(150);
    await ev(`__t.hit(document.querySelector('#left .pedal'))`);
    await sleep(300);
    check('...a click on the pedal\'s body: nothing', /Drive/.test(await ev(`__t.sel()`)), await ev(`__t.sel()`));
    await ev(`__t.hit(document.querySelector('#left .scr'))`);
    await until(`!!document.querySelector('.sim.bigscreen canvas#screenbig')`, 2000);
    // The turn buttons under it: a click one turn; held, it repeats after a moment, until let go.
    await ev(`window.__turns = 0; const et = __esim.encoderTurn.bind(__esim);
      __esim.encoderTurn = (d, n) => { __turns++; return et(d, n); }; 1`);
    const turnBtn = `document.querySelector('.sim.bigscreen .enc [data-turn="1"]')`;
    const ptr = (type, el) => ev(`(${el}).dispatchEvent(new PointerEvent('${type}', { bubbles: true, button: 0, pointerType: 'touch' })); 1`);
    await ptr('pointerdown', turnBtn); await ptr('pointerup', turnBtn);
    await sleep(700);
    check('a turn button, pressed: one turn', (await ev(`__turns`)) === 1, String(await ev(`__turns`)));
    await ptr('pointerdown', turnBtn);
    await sleep(250);
    const early = await ev(`__turns`);
    await sleep(900);
    await ptr('pointerup', turnBtn);
    const heldTurns = await ev(`__turns`);
    await sleep(500);
    check('...held: a moment, then it repeats until let go', early === 2 && heldTurns >= 7 && (await ev(`__turns`)) === heldTurns,
          JSON.stringify({ early, heldTurns, after: await ev(`__turns`) }));
    // A scroll of the page that reaches the encoder goes on scrolling (it isn't turned); a wheel that starts on it turns it.
    const wheel = (el) => ev(`(${el}).dispatchEvent(new WheelEvent('wheel', { bubbles: true, cancelable: true, deltaY: 40 })); 1`);
    const enc = `document.querySelector('#left .encctl')`;
    await sleep(600);
    const t0 = await ev(`__turns`);
    await wheel(`document.querySelector('#left .pedal')`);
    await wheel(enc); await wheel(enc);
    await sleep(200);
    check('a page scroll that reaches the encoder: it isn\'t turned', (await ev(`__turns`)) === t0, String((await ev(`__turns`)) - t0));
    await sleep(600);
    await wheel(enc);
    check('...a wheel that starts on it: turned', await until(`__turns > ${t0}`, 2000));
    // A trackpad's stream of small events turns it by how far it went (a detent every 36 px), not one per event.
    await sleep(600);
    const t1 = await ev(`__turns`);
    await ev(`{ const e = ${enc}; for (let k = 0; k < 30; k++) e.dispatchEvent(new WheelEvent('wheel', { bubbles: true, cancelable: true, deltaY: 4 })); 1 }`);
    await sleep(300);
    const swiped = (await ev(`__turns`)) - t1;
    check('...a trackpad\'s 30 small events (120 px): 4 detents, not 30', swiped === 4, String(swiped));
    // Picking (a switch's gear): the encoder is out of it, and a wheel over it scrolls, never turns it.
    await ev(`__t.setting('edit')`);
    await until(`!__t.play()`, 2000);
    await ev(`document.querySelector('#left .sw[data-id="3"]').click(); 1`);
    if (await until(`!!document.querySelector('.right .pickbtn, .right .seg .pick')`, 3000)) {
      await ev(`document.querySelector('.right .pickbtn, .right .seg .pick').click(); 1`);
      await until(`!!document.querySelector('.app.picking')`, 2000);
      await sleep(600);
      const p0 = await ev(`__turns`);
      await wheel(enc);
      await sleep(600);
      await wheel(enc);
      await sleep(200);
      check('picking: a wheel on the encoder doesn\'t turn it', (await ev(`__turns`)) === p0, String((await ev(`__turns`)) - p0));
      await ev(`window.dispatchEvent(new KeyboardEvent('keydown', { key: 'Escape', bubbles: true })); 1`);
    } else check('picking: a pick button for switch 3', false);
    await ev(`__t.setting('play')`);
    await until(`__t.play()`, 2000);
    // A touch that stops a scroll (a flick still moving) presses nothing.
    await ev(`document.getElementById('left').dispatchEvent(new Event('scroll')); 1`);
    const d0 = await ev(`__downs.length`);
    await ev(`(() => { const sw = document.querySelector('#left .sw[data-id="2"]'); const o = { bubbles: true, button: 0, pointerType: 'touch' };
      sw.dispatchEvent(new PointerEvent('pointerdown', o)); window.dispatchEvent(new PointerEvent('pointerup', o)); return 1; })()`);
    await sleep(500);
    check('...a touch just after a scroll: nothing pressed', (await ev(`__downs.length`)) === d0);
    await ev(`__t.setting('edit')`);
    await until(`!__t.play() && getComputedStyle(document.querySelector('#left .sw')).cursor !== 'pointer'`, 2000);

    // The picker on: the pointer isn't a hand; Esc turns it off; after a reload it's off.
    await ev(`__t.setting('edit')`);
    check('Select: the pointer over a switch isn\'t a hand', await ev(`getComputedStyle(document.querySelector('#left .sw')).cursor !== 'pointer'`));
    await ev(`window.dispatchEvent(new KeyboardEvent('keydown', { key: 'Escape', bubbles: true })); 1`);
    check('Esc: Play', await until(`__t.play()`));
    const key = (k, more = '') => ev(`window.dispatchEvent(new KeyboardEvent('keydown', { key: '${k}', bubbles: true${more} })); 1`);
    await key('v');
    check('V: Select', await until(`!__t.play()`, 2000));
    await key('h');
    check('H: Play', await until(`__t.play()`, 2000));
    await key('v', ', metaKey: true');
    check('...⌘V: not', await ev(`__t.play()`));
    // Adding is editing: + Gear (Add gear's Something else) and + Group from Play turn Select on, the new one selected.
    for (const [words, key, name] of [['+ Gear', 'gear', 'Gear'], ['+ Group', 'groups', 'Group']]) {
      const count = `Object.keys(__t.doc().${key} || {}).length`;
      const n = await ev(count);
      await ev(`__t.click('.bar .btn', '${words}')`);
      if (key === 'gear') {                         // (Add gear: set up by hand, as it was)
        await until(`!!document.querySelector('.picker .prow.starter')`, 3000);
        await ev(`__t.click('.picker .prow.starter', 'Something else')`);
      }
      check(`${words} in Play: Select on, the new one selected`,
            await until(`!__t.play() && /^${name}/.test(__t.sel()) && ${count} === ${n + 1}`, 3000),
            await ev(`JSON.stringify({ play: __t.play(), sel: __t.sel() })`));
      if (key === 'groups') await ev(`__t.click('.btn', 'Done')`);
      await ev(`window.dispatchEvent(new KeyboardEvent('keydown', { key: 'z', metaKey: true, ctrlKey: !__t.mac, bubbles: true })); 1`);
      check('...Undo: it goes', await until(`${count} === ${n}`, 3000));
      await ev(`window.dispatchEvent(new KeyboardEvent('keydown', { key: 'Escape', bubbles: true })); 1`);
      await until(`__t.play()`, 2000);
    }
    await ev(`__t.setting('play')`);
    await b.send('Page.reload');
    await until(`__sims.length > 0 && !!document.querySelector('#left .sw')`, 15000);
    await ev(H);
    check('a reload: Select again', !(await ev(`__t.play()`)));
    await ev(`__t.setting('play')`);
    await ev(`window.__esim = __sims.at(-1); window.__simUps = []; const u = __esim.upload.bind(__esim);
      window.__midi = []; const tm = __esim.takeMidi.bind(__esim);
      __esim.takeMidi = () => { const m = tm(); if (m && m.length) __midi.push(...m); return m; };
      __esim.upload = (x) => { const t = performance.now(); return u(x).then((r) => { __simUps.push(Math.round(performance.now() - t)); return r; }); }; 1`);
    await sleep(1500);

    // A press on the pedal itself (the simulator's own input) plays, whatever the setting: the
    // selection stays, so the pedal can be tried without losing one's place.
    const pedalPress = async (i) => { await ev(`__esim.switchDown(${i - 1}); setTimeout(() => __esim.switchUp(${i - 1}), 80); 1`); await sleep(700); };
    for (const use of ['edit', 'play']) {
      await ev(`__t.setting('${use}')`);
      await ev(`__t.pick('drive')`);
      await sleep(150);
      await pedalPress(3);
      const s = await ev(`__t.sel()`);
      check(`${use}: a press on the pedal leaves the selection`, !s.includes('Footswitch 3'), s);
    }
    await ev(`__t.setting('edit')`);
    await ev(`document.querySelector('#left .scr').click(); 1`);       // the pedal's panel: its screen and buttons
    await until(`!!document.querySelector('.sim.bigscreen .enc [data-hold]')`, 3000);

    // The button under the screen where ⌂ was: what holding the push does, at
    // once (no ring, no second's wait): at home it opens setup (a gear), else
    // it goes back (an arrow); it follows the pedal's own holds too.
    const holdBtn = `document.querySelector('.sim .enc [data-hold]')`;
    const pressHold = `(${holdBtn}.dispatchEvent(new PointerEvent('pointerdown', { bubbles: true })),
      window.dispatchEvent(new PointerEvent('pointerup', { bubbles: true })), 1)`;
    const holdLook = `${holdBtn}.title + ' ' + ${holdBtn}.querySelector('svg path').getAttribute('d').slice(0, 12)`;
    const atHome = await ev(holdLook);
    check('under the screen: no ⌂; the hold button, a gear: Settings', /^Settings /.test(atHome) &&
          await ev(`![...document.querySelectorAll('.sim .enc button')].some((b) => b.textContent.includes('⌂'))`), atHome);
    let held = Date.now();
    await ev(pressHold);
    const toBack = await until(`${holdBtn}.title === 'Back'`, 3000);
    const msBack = Date.now() - held;
    const inSetup = await ev(holdLook);
    check(`...pressed: setup at once (${msBack} ms), the button an arrow: Back`, toBack && msBack < 900 && inSetup !== atHome, inSetup);
    await ev(`document.querySelector('.sim .enc [data-push]').dispatchEvent(new PointerEvent('pointerdown', { bubbles: true }));
      window.dispatchEvent(new PointerEvent('pointerup', { bubbles: true })); 1`);     // into Controls
    await sleep(600);
    await ev(pressHold);                                                               // back: Setup
    await sleep(600);
    check('...in a menu, back: still Back (Setup isn\'t home)', (await ev(`${holdBtn}.title`)) === 'Back');
    held = Date.now();
    await ev(pressHold);                                                               // back: home
    const toHome = await until(`${holdBtn}.title === 'Settings'`, 3000);
    check(`...back again: home (${Date.now() - held} ms), a gear again`, toHome && (await ev(holdLook)) === atHome);
    await ev(`__esim.encoderDown(); setTimeout(() => __esim.encoderUp(), 1800); 1`);   // a hold on the pedal itself
    check('...a hold on the pedal itself: the button follows (Back)', await until(`${holdBtn}.title === 'Back'`, 4000));
    await sleep(600);
    await ev(pressHold);
    check('...and back home from here', await until(`${holdBtn}.title === 'Settings'`, 3000));
    await sleep(300);
    // Knobs edited (switch 1 held): the button goes back, and the screen's drawn after (a canvas
    // whose attributes change is cleared: it stayed blank till the pedal drew again).
    const drawn = `(() => { const d = document.getElementById('screen').getContext('2d').getImageData(0, 0, 240, 240).data;
      let n = 0; for (let k = 3; k < d.length; k += 4) if (d[k]) n++; return n; })()`;
    await ev(`__esim.switchDown(0); setTimeout(() => __esim.switchUp(0), 2400); 1`);
    check('knobs edited (switch 1 held): the button goes back', await until(`${holdBtn}.title === 'Back'`, 5000));
    await sleep(500);
    await ev(pressHold);
    check('...pressed: home, the button a gear again', await until(`${holdBtn}.title === 'Settings'`, 3000));
    await sleep(800);
    const px = await ev(drawn);
    check('...and the screen drawn (not blank till the pedal draws again)', px === 240 * 240, `${px} pixels drawn`);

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
    await ev(`document.querySelector('#left .scr').click(); 1`);      // Screen: its Footswitches (a rig setting)
    await sleep(300);
    const n0 = await ev(`__simUps.length`);
    await ev(`[...document.querySelectorAll('.rbody label.field')].find((l) => l.textContent.trim() === 'Footswitches').querySelector('input').click(); 1`);
    await until(`__simUps.length > ${n0}`, 5000);
    await ev(`window.dispatchEvent(new KeyboardEvent('keydown', { key: 'z', metaKey: true, ctrlKey: !__t.mac, bubbles: true })); 1`);
    const undone = await until(`__simUps.length > ${n0 + 1}`, 5000);
    await sleep(600);
    check('Undo (⌘Z) while it plays: the change goes, as an upload', !!undone);
    check('...and the drive is as it was played', (await ev(`__t.drive()`)) === !was);
    await ev(`__t.sw(1)`);
    check('...and plays on from there', await until(`__t.drive() === ${was}`, 3000));

    // Play: the left shows only what's live; a click on a group applies it, on
    // gear with one on/off part flips it; ⌘ selects; ⌥ applies in any setting.
    await ev(`__t.setting('edit')`);
    await ev(`__t.pick('drive')`);
    await sleep(300);
    const edit = await ev(`__t.marks()`);
    check('Select: the selection, what it\'s related to and the lines show', edit.sel === 1 && edit.rel > 0 && edit.lines > 0, JSON.stringify(edit));
    check('...and no MIDI log (Select)', !(await ev(`!!document.querySelector('.right .log')`)));
    await b.shot(`${engine}-edit`);
    await ev(`__t.setting('play')`);
    await sleep(300);
    const none = await ev(`__t.marks()`);
    check('Select off (Play): nothing selected, nothing related, no lines; the panel the MIDI log',
          none.sel === 0 && none.rel === 0 && none.lines === 0 && (await ev(`__t.sel()`)) === '' && !!(await ev(`!!document.querySelector('.rbody .intro .log')`)),
          JSON.stringify(none));
    // The MIDI log, as on the pedal: the newest at the bottom; what the pedal sends brings it
    // back there; scrolled up, it stays till then.
    const LOG = `document.querySelector('.rbody .intro .log .lines')`;
    const log = () => ev(`(() => { const l = ${LOG}; return { top: Math.round(l.scrollTop), max: l.scrollHeight - l.clientHeight,
      last: l.lastElementChild.textContent, n: l.children.length }; })()`);
    for (let k = 0; k < 60 && (await log()).max <= 60; k++) { await ev(`__t.sw(1)`); await sleep(60); }
    await sleep(400);
    let l = await log();
    check('the MIDI log: the newest at the bottom, and it follows', l.max > 0 && l.top >= l.max - 2 && /CC/.test(l.last), JSON.stringify(l));
    await ev(`(() => { const e = ${LOG}; e.scrollTop = 0; e.dispatchEvent(new Event('scroll')); return 1; })()`);
    await ev(`window.dispatchEvent(new Event('resize')); 1`);
    await ev(`__t.setting('play')`);
    await sleep(400);
    l = await log();
    check('...scrolled up, it stays there (a redraw, nothing sent)', l.top === 0, JSON.stringify(l));
    await ev(`__t.sw(1)`);
    await sleep(600);
    l = await log();
    check('...a press that sends brings it back to the newest', l.max > 0 && l.top >= l.max - 2, JSON.stringify(l));
    await ev(`__t.sw(1)`);                       // (the drive as it was)
    await sleep(300);
    await ev(`__t.hit(__t.item('gear', 'drive'), 'sel')`);
    await sleep(300);
    const play = await ev(`__t.marks()`);
    check('Play: only what ⌘-click selected (the panel shows it): nothing related, no lines',
          play.sel === 1 && play.rel === 0 && play.lines === 0 && !!(await ev(`__t.item('gear', 'drive').classList.contains('sel')`)), JSON.stringify(play));
    await b.shot(`${engine}-play`);
    const midi = async (fn) => { const n = await ev(`__midi.length`); await fn(); await sleep(700); return (await ev(`__midi.length`)) > n; };
    check('Play: nothing lit for a group yet (none is in force)', !(await ev(`__t.lit('solo')`)));
    const led8 = await ev(`__t.led(8)`);
    let sent = await midi(() => ev(`__t.hit(__t.item('group', 'solo'))`));
    check('Play, a click on a group: applied on the pedal (its MIDI, the rig in it, its switch lit)',
          sent && await until(`__t.lit('solo')`, 3000) && await until(`__t.led(8) !== ${JSON.stringify(led8)}`, 3000),
          JSON.stringify({ sent, lit: await ev(`__t.lit('solo')`), led: await ev(`__t.led(8)`) }));
    check('...not selected', /Drive/.test(await ev(`__t.sel()`)) && await ev(`!__t.item('group', 'solo').classList.contains('sel')`), await ev(`__t.sel()`));
    const drv = await ev(`__t.drive()`);
    sent = await midi(() => ev(`__t.hit(__t.item('gear', 'drive'))`));
    check('Play, a click on gear with one on/off part: flipped on the pedal, not selected...',
          sent && await until(`__t.drive() === ${!drv}`, 3000) && /Drive/.test(await ev(`__t.sel()`)));
    check('...and the rig out of the group', await until(`!__t.lit('solo')`, 3000));
    await ev(`__t.pick('boost')`);
    await sleep(200);
    sent = await midi(() => ev(`__t.hit(__t.item('gear', 'amp'))`));
    check('Play, a click on gear with no on/off part: nothing (nothing sent, nothing selected)',
          !sent && /Boost/.test(await ev(`__t.sel()`)) && !(await ev(`__t.text('.notice')`)), await ev(`__t.sel() + ' / ' + __t.text('.notice')`));
    sent = await midi(() => ev(`__t.hit(__t.item('group', 'verse'), 'sel')`));
    check(`Play, ${'⌘'}-click (Ctrl) on a group: selected, not applied`, !sent && /Verse/.test(await ev(`__t.sel()`)) && !(await ev(`__t.lit('verse')`)),
          await ev(`__t.sel()`));
    sent = await midi(() => ev(`__t.hit(__t.item('group', 'verse'), 'alt')`));
    check('Play, ⌥-click (Alt) on a group: applied', sent && await until(`__t.lit('verse')`, 3000));
    for (const use of ['edit']) {
      await ev(`__t.setting('${use}')`);
      await ev(`__t.pick('boost')`);
      await sleep(200);
      sent = await midi(() => ev(`__t.hit(__t.item('group', 'bridge'))`));
      check(`${use}: a click on a group selects it, applies nothing`, !sent && /Bridge/.test(await ev(`__t.sel()`)) && !(await ev(`__t.lit('bridge')`)),
            await ev(`__t.sel()`));
      await ev(`__t.pick('boost')`);
      await sleep(200);
      const d0 = await ev(`__t.drive()`);
      sent = await midi(() => ev(`__t.hit(__t.item('gear', 'drive'), 'alt')`));
      check(`${use}: ⌥-click (Alt) on gear flips it, the selection stays`, sent && await until(`__t.drive() === ${!d0}`, 3000) && /Boost/.test(await ev(`__t.sel()`)),
            await ev(`__t.sel()`));
    }
    await ev(`__t.setting('play')`);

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
    // Too big for the pedal (its config past its flash region; the program too, else):
    // refused as one it can't run, on either engine (the host engine has no such limit
    // of its own: the editor's check.nim says it), the last that could carrying on.
    const nUp2 = await ev(`__simUps.length`), sims2 = await ev(`__sims.length`);
    await ev(`(() => { const d = __t.doc();
      // (names that don't deflate: the source is kept deflated)
      const abc = 'abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789';
      let seed = 7; const rnd = () => abc[(seed = (seed * 1103515245 + 12345) % 2147483648) % abc.length];
      for (let g = 0; g < 400; g++) d.gear['spare' + g] = { name: Array.from({ length: 48 }, rnd).join(''), channel: 1 + (g % 16), toggles: [{ id: 'on', name: 'On', cc: 20 + (g % 80) }] };
      icapCommit(JSON.stringify(d)); return 1; })()`);
    await sleep(800);
    await ev(`__t.click('.btn.probs')`);
    await sleep(200);
    check('a rig too big for the pedal: said so', /last version/.test(await ev(`__t.text('.simnote')`)) && /too big for the pedal/.test(await ev(`__t.text('.menu .warn-box')`)),
          await ev(`__t.text('.simnote') + ' / ' + __t.text('.menu .warn-box')`));
    check('...nothing sent, the simulator not restarted', (await ev(`__sims.length`)) === sims2 && (await ev(`__simUps.length`)) === nUp2);
    await ev(`__t.click('.btn.probs')`);
    await ev(`window.dispatchEvent(new KeyboardEvent('keydown', { key: 'z', metaKey: true, ctrlKey: !__t.mac, bubbles: true })); 1`);
    check('...Undo: it holds this rig again', await until(`!/last version/.test(__t.text('.simnote')) && (() => { const p = JSON.parse(icapLiveProbe()).sim; return p && p.sent === p.doc; })()`, 5000));
    await b.shot(`${engine}-onemode`);

    // The ⚠ list: what stops the rig running first and in red, under "This rig can't run", then the notes.
    const undoKey = `window.dispatchEvent(new KeyboardEvent('keydown', { key: 'z', metaKey: true, ctrlKey: !__t.mac, bubbles: true })); 1`;
    await ev(`(() => { const d = __t.doc(); d.gear.daw.follows = true;
      d.gear.daw.lists = [{ id: 'a', name: 'A', send: 'pc', options: [{ id: 'x', name: 'X', value: 0 }] },
                          { id: 'b', name: 'B', send: 'pc', options: [{ id: 'y', name: 'Y', value: 1 }] }];
      const c = d.controls.find((c) => c.kind === 'switch' && c.index === 1 && c.page === 'main');
      c.on.press.push({ op: 'toggle', gear: '', part: '' });
      icapCommit(JSON.stringify(d)); return 1; })()`);
    await until(`!!document.querySelector('.btn.probs.bad')`, 4000);
    await ev(`__t.click('.btn.probs')`);
    await sleep(200);
    await b.shot(`${engine}-probs`);
    const menuShape = `[...document.querySelector('.menu.probsmenu').children].map((e) => e.tagName === 'P' ? 'head' : e.tagName === 'H6' ? e.textContent :
                         e.classList.contains('bad') ? 'error' : 'note').join()`;
    check('errors first: "This rig can\'t run: …", its errors in red, then Notes; the ⚠ button solid red, the screen\'s note too',
          /^head,error(,error)*,Notes,note/.test(await ev(menuShape)) && /^This rig can't run: /.test(await ev(`__t.text('.probsmenu .warn-box')`)) &&
          /This rig can't run/.test(await ev(`__t.text('.simnote')`)) && await ev(`document.querySelector('.simnote').classList.contains('bad')`) &&
          await ev(`getComputedStyle(document.querySelector('.probsmenu .item.bad')).color !== getComputedStyle(document.querySelector('.probsmenu .item:not(.bad)')).color`),
          await ev(`${menuShape} + ' / ' + __t.text('.probsmenu .warn-box') + ' / ' + __t.text('.simnote')`));
    await ev(`__t.click('.btn.probs')`);
    await ev(undoKey);
    check('...Undo: no ⚠ error, nothing saying it can\'t run', await until(`!document.querySelector('.btn.probs.bad') && !/can't run/.test(__t.text('.simnote'))`, 4000));

    // Make it an action…: a Send MIDI step's messages an action of a gear's, the step and the
    // others sending the same Triggering it; one Undo takes it all back.
    await ev(`(() => { const d = __t.doc();
      for (const i of [6, 7]) { const c = d.controls.find((c) => c.kind === 'switch' && c.index === i && c.page === 'main');
        c.on = { press: [{ op: 'send', midi: [{ cc: 119, value: 64 }], channel: 16 }] }; delete c.states; }
      icapCommit(JSON.stringify(d)); return 1; })()`);
    await sleep(300);
    const sent0 = await ev(`JSON.stringify(__t.doc().controls.filter((c) => c.page === 'main' && [6, 7].includes(c.index)).map((c) => c.on))`);
    await ev(`__t.setting('edit')`);
    await ev(`__t.sw(6)`);
    await until(`/^switch/.test(__t.sel())`, 3000);
    await ev(`document.querySelector('.form .step .btn.more').click(); 1`);
    check('a Send MIDI step\'s ⋯: Make it an action…', await until(`/Make it an action/.test(__t.text('.form .step .menu .item'))`, 3000), await ev(`__t.text('.form .step .menu')`));
    await ev(`__t.click('.form .step .menu .item', 'Make it an action')`);
    check('...asks its name and its gear (the DAW: on its channel, 16), the other one sending the same listed, ticked',
          await until(`!!document.querySelector('.dialog.making') && document.querySelector('.dialog.making select').value === 'daw' &&
                       document.querySelectorAll('.dialog.making .uitem input:checked').length === 1 &&
                       /Footswitch 7/.test(__t.text('.dialog.making .uitem'))`, 3000), await ev(`__t.text('.dialog.making')`));
    await b.shot(`${engine}-make-action`);
    await ev(`window.dispatchEvent(new KeyboardEvent('keydown', { key: 'Escape', bubbles: true })); 1`);
    await until(`!document.querySelector('.dialog.making')`, 2000);
    check('...Esc closes it, nothing done', await ev(`!document.querySelector('.dialog.making')`) &&
          (await ev(`JSON.stringify(__t.doc().controls.filter((c) => c.page === 'main' && [6, 7].includes(c.index)).map((c) => c.on))`)) === sent0);
    await ev(`document.querySelector('.form .step .btn.more').click(); 1`);
    await until(`!!document.querySelector('.form .step .menu .item')`, 2000);
    await ev(`__t.click('.form .step .menu .item', 'Make it an action')`);
    await until(`!!document.querySelector('.dialog.making')`, 2000);
    await ev(`(() => { const i = document.querySelector('.dialog.making input.in'); i.value = 'Groove'; i.dispatchEvent(new Event('input', { bubbles: true })); return 1; })()`);
    await ev(`__t.click('.dialog.making .btn.primary')`);
    check('...made: the DAW\'s action Groove, both steps Trigger it',
          await until(`(__t.doc().gear.daw.actions || []).some((a) => a.id === 'groove' && a.name === 'Groove' && JSON.stringify(a.send) === '[{"cc":119,"value":64}]') &&
                       __t.doc().controls.filter((c) => c.page === 'main' && [6, 7].includes(c.index)).every((c) => c.on.press[0].op === 'trigger' &&
                         c.on.press[0].gear === 'daw' && c.on.press[0].part === 'groove')`, 3000),
          await ev(`JSON.stringify([__t.doc().gear.daw.actions, __t.doc().controls.filter((c) => c.page === 'main' && [6, 7].includes(c.index)).map((c) => c.on)])`));
    await ev(undoKey);
    check('...one Undo: the steps send their messages again, no Groove',
          await until(`!(__t.doc().gear.daw.actions || []).some((a) => a.id === 'groove') &&
                       JSON.stringify(__t.doc().controls.filter((c) => c.page === 'main' && [6, 7].includes(c.index)).map((c) => c.on)) === ${JSON.stringify(sent0)}`, 3000));
    await ev(undoKey);
    await sleep(300);

    // The encoder, in a rig with pages: Same on every page (its own on each now as it starts, unless it does one
    // of the pedal's own jobs); the band rig's, from before, is the same on every page.
    await ev(`__t.hit(__t.item('enc', '0'))`);
    const encBox = `[...document.querySelectorAll('.form label.field')].find((l) => /^Global/.test(l.textContent))?.querySelector('input')`;
    check('the encoder: Same on every page (on, as the band rig has it)', await until(`__t.sel() === 'Encoder' && ${encBox}?.checked === true && !${encBox}.disabled`, 3000),
          await ev(`__t.sel() + ' ' + ${encBox}?.checked`));
    await ev(`(() => { const i = ${encBox}; i.checked = false; i.dispatchEvent(new Event('change', { bubbles: true })); return 1; })()`);
    check('...off: one a page, each a copy (it turns the Delay Time on each)', await until(`__t.doc().controls.filter((c) => c.kind === 'encoder').length === 3 &&
          __t.doc().controls.filter((c) => c.kind === 'encoder').every((c) => !!c.page && c.knob?.part === 'time')`, 3000),
          await ev(`JSON.stringify(__t.doc().controls.filter((c) => c.kind === 'encoder'))`));
    await ev(`__t.click('.form .modes button', 'Sets the brightness')`);
    check('...Brightness, the pedal\'s own: the same on every page again, the box off limits',
          await until(`__t.doc().controls.filter((c) => c.kind === 'encoder').length === 1 && !__t.doc().controls.find((c) => c.kind === 'encoder').page &&
                       ${encBox}?.checked === true && ${encBox}?.disabled === true`, 3000));
    await ev(undoKey);
    await ev(undoKey);
    await ev(`(() => { const p = document.querySelector('#left .pedal'); const r = p.getBoundingClientRect();
      p.dispatchEvent(new MouseEvent('click', { bubbles: true, clientX: r.left + 3, clientY: r.top + 3 })); return 1; })()`);
    check("the pedal's body: Cap'n's panel (the rig's own steps)", await until(`__t.sel() === "Cap'n"`, 3000), await ev(`__t.sel()`));
    await b.shot(`${engine}-capn`);
    check('...Undo, Undo: as it was', await until(`__t.doc().controls.filter((c) => c.kind === 'encoder').length === 1 &&
          __t.doc().controls.find((c) => c.kind === 'encoder').turn === 'midi'`, 3000));
    // State (ADVANCED-EDITOR.md, "State"): Follows, picked on the left as a group's gear is; gear with several
    // toggles and lists asks which; the footswitch's states then follow it.
    await ev(`__t.setting('edit')`);
    await ev(`__t.sw(1)`);
    await until(`__t.sel().startsWith('Footswitch 1')`, 3000);
    check('State: Follows (it turns DRIVE on and off), From names it', await until(`document.querySelector('.form [aria-label="State"] button.on')?.dataset.v === 'gear' &&
          /Drive/.test(document.querySelector('[data-pk^="from:"]')?.textContent)`, 3000),
          await ev(`document.querySelector('[data-pk^="from:"]')?.textContent`));
    await ev(`document.querySelector('[data-pk^="from:"]').click()`);
    check('...From clicked: picking on the left, gear with toggles or lists offered, footswitch 1 itself dimmed',
          await until(`!!document.querySelector('.pick.picking[data-pk^="from:"]') && !!document.querySelector('#left [data-t="gear"].target') &&
                       document.querySelector('#left .sw[data-id="1"]').classList.contains('dimmed')`, 3000),
          await ev(`JSON.stringify({ sel: __t.sel(), from: document.querySelector('.form [aria-label="State"] button.on')?.dataset.v,
            active: !!document.querySelector('.pick.picking[data-pk^="from:"]'),
            gear: [...document.querySelectorAll('#left [data-t="gear"]')].map((g) => g.dataset.id + ':' + g.className),
            sw1: document.querySelector('#left .sw[data-id="1"]')?.className })`));
    const fromGear = await ev(`(() => { const g = document.querySelector('#left [data-t="gear"].target'); __t.hit(g); return g.dataset.id; })()`);
    await sleep(300);
    await ev(`(() => { const s = document.querySelector('.form select[aria-label="Which"]'); if (!s || s.value) return 1;
      s.value = s.options[1].value; s.dispatchEvent(new Event('change', { bubbles: true })); return 1; })()`);
    const sw1 = `(__t.doc().controls || []).find((c) => c.kind === 'switch' && c.index === 1 && (!c.page || c.page === 'main'))`;
    check('...picked (and which): its states follow it, each first turning or picking it', await until(`${sw1}?.states?.length >= 2 &&
          ${sw1}.states.every((x) => ['turn', 'pick'].includes(x.do?.[0]?.op) && x.do[0].gear === ${JSON.stringify(fromGear)})`, 3000),
          JSON.stringify(await ev(sw1)));
    check('...the panel: From names it, no + State', await ev(`document.querySelector('[data-pk^="from:"]').textContent.length > 0 &&
          ![...document.querySelectorAll('.form button')].some((b) => b.textContent === '+ State')`));
    await ev(undoKey);
    await sleep(300);
    await ev(`__t.setting('play')`);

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
    await b.send('Page.navigate', { url: `${base}/web/editor/app/?example` });
    await until(`__sims.length > 0 && !!document.querySelector('#left .sw')`, 15000);
    await ev(H);
    check('a phone: the panel\'s button at the top row\'s right end (the rest wrapping under it)', await ev(`(() => { const p = document.querySelector('.bar>.panelbtn').getBoundingClientRect(),
          d = document.querySelector('.docname').getBoundingClientRect(), g = [...document.querySelectorAll('.barend .btn')].pop().getBoundingClientRect();
          return Math.abs(p.top - d.top) < 6 && innerWidth - p.right <= 22 && g.top > p.bottom && innerWidth - g.right <= 22; })()`),
          await ev(`JSON.stringify([document.querySelector('.bar>.panelbtn'), document.querySelector('.docname'), [...document.querySelectorAll('.barend .btn')].pop()].map((e) => { const r = e.getBoundingClientRect(); return [Math.round(r.top), Math.round(r.right), Math.round(r.bottom)]; }).concat([innerWidth]))`));
    // The ⚠ menu, on a phone: inside the window (it opens under its button, near the middle).
    await ev(`(() => { const d = __t.doc(); const c = d.controls.find((c) => c.kind === 'switch' && c.index === 1 && c.page === 'main');
      c.on.press = [{ op: 'knob', gear: 'delay', part: 'mix', value: { input: 'bogus' } }]; icapCommit(JSON.stringify(d)); return 1; })()`);
    await until(`!!document.querySelector('.btn.probs')`, 4000);
    await ev(`__t.click('.btn.probs')`);
    check('a phone: the ⚠ menu inside the window', await until(`(() => { const m = document.querySelector('.bar .menu'); if (!m) return false;
          const r = m.getBoundingClientRect(); return r.left >= 0 && r.right <= innerWidth; })()`, 3000),
          await ev(`(() => { const r = document.querySelector('.bar .menu')?.getBoundingClientRect(); return r ? r.left + '..' + r.right + ' of ' + innerWidth : 'none'; })()`));
    await ev(`__t.click('.btn.probs'); window.dispatchEvent(new KeyboardEvent('keydown', { key: 'z', metaKey: true, ctrlKey: !__t.mac, bubbles: true })); 1`);
    check('a touch screen: Select, at first', await ev(`document.querySelector('.bar .btn.pick')?.getAttribute('aria-pressed') === 'true'`));
    await ev(`__t.setting('play')`);
    check('...no double-tap zoom, no text selected outside fields (the MIDI log\'s copyable)', await ev(`(() => {
      const cs = (e) => getComputedStyle(e), f = document.createElement('input'); document.body.append(f);
      const ok = cs(document.documentElement).touchAction === 'manipulation' && /none/.test(cs(document.body).webkitUserSelect || cs(document.body).userSelect) &&
        /text/.test(cs(f).webkitUserSelect || cs(f).userSelect); f.remove(); return ok; })()`));
    check('...no sideways scrolling', await ev(`document.documentElement.scrollWidth <= innerWidth + 1`),
          await ev(`document.documentElement.scrollWidth + ' > ' + innerWidth`));
    await sleep(1500);
    const tap = async (el) => {
      const r = await ev(`(() => { const r = ${el}.getBoundingClientRect(); return [r.x + r.width / 2, r.y + r.height / 2]; })()`);
      const p = [{ x: r[0], y: r[1] }];
      await b.send('Input.dispatchTouchEvent', { type: 'touchStart', touchPoints: p });
      await b.send('Input.dispatchTouchEvent', { type: 'touchEnd', touchPoints: [] });
    };
    await ev(`__t.item('group', 'solo').scrollIntoView({ block: 'center' }); 1`);
    await tap(`__t.item('group', 'solo')`);
    check('a tap on a group: applied, nothing selected', await until(`__t.lit('solo')`, 4000) && !(await ev(`__t.marks().sel`)),
          await ev(`__t.sel()`));
    const drv = await ev(`__t.drive()`);
    await ev(`__t.item('gear', 'drive').scrollIntoView({ block: 'center' }); 1`);
    await tap(`__t.item('gear', 'drive')`);
    check('a tap on gear: flipped', await until(`__t.drive() === ${!drv}`, 4000));
    // The panel over the pedal: a click on the pedal's side that selects nothing closes it.
    const open = `document.querySelector('.right').classList.contains('open')`;
    await ev(`__t.click('.bar .btn.panelbtn')`);
    check('the panel button: the panel over the pedal', await until(open, 2000));
    await ev(`__t.hit(__t.item('group', 'solo'))`);
    check('...a group applied in Play (nothing selected): the panel closes', await until(`!${open}`, 2000));
    await ev(`__t.setting('edit')`);
    await ev(`__t.hit(__t.item('gear', 'drive'))`);
    check('Select: gear selected, the panel opens', await until(`${open} && __t.sel() !== ''`, 2000));
    await ev(`__t.hit(__t.item('gear', 'drive'))`);
    check('...clicked again: it stays', await ev(open));
    await ev(`__t.click('.panelhead .panelx')`);
    check('...its ✕: it closes', await until(`!${open}`, 2000));
    await ev(`__t.hit(__t.item('gear', 'drive'))`);
    check('...the selected gear clicked again: it opens', await until(open, 2000));
    await ev(`__t.setting('play')`);
    await b.shot('touch');
    check('no page errors', b.errors.length === 0, b.errors.slice(0, 3).join('\n'));
  } finally {
    b.close();
  }
}

// The panel's words: what it says matches what the rig does (one engine: nothing here
// depends on it). A rig with a loop of steps, Tap or hold, an Else if, a step to pick.
const WORDS_RIG = {
  icapn: 1, name: 'Words',
  gear: { thu: { name: 'TH-U', channel: 1,
    toggles: [{ id: 'rot', name: 'Rot', cc: 20, do_on: [{ op: 'next', gear: 'thu', part: 'drive' }] }, { id: 'ts', name: 'TS', cc: 21 }],
    lists: [{ id: 'drive', name: 'Drive', send: 'pc', options: [
      { id: 'ts', name: 'TS', value: 0, do: [{ op: 'turn', gear: 'thu', part: 'rot', on: true }] }, { id: 'muff', name: 'Muff', value: 1 }] }],
    knobs: [{ id: 'mix', name: 'Mix', cc: 30 }] } },
  controls: [
    { kind: 'switch', index: 1, on: { press: [{ op: 'pick', gear: 'thu', part: 'drive', option: 'muff' }] } },
    { kind: 'switch', index: 2, on: { press: [{ op: 'toggle', gear: 'thu', part: 'ts' }],
      release: [{ op: 'if', cond: { held: true }, then: [{ op: 'toggle', gear: 'thu', part: 'ts' }] }] } },
    { kind: 'switch', index: 3, on: { press: [{ op: 'if', cond: { on: 'thu', part: 'ts' }, then: [],
      else: [{ op: 'if', cond: { on: 'thu', part: 'rot' }, then: [] }] }] } },
    { kind: 'switch', index: 4, on: { press: [{ op: 'toggle' }] } }],
};

// A radio group (UNIFIED-CONFIG.md, "Exclusive groups") with switches of their own states: 5 and 6
// (two each, one lit, one not) and a toggle switch in it; 7 (three states) can't be in one.
const RADIO_RIG = {
  icapn: 1, name: 'Radio',
  gear: { amp: { name: 'Amp', channel: 1, toggles: [{ id: 'clean', name: 'Clean', cc: 20 }] } },
  groups: { loops: { name: 'Loops', exclusive: 1, sets: { pedal: { sw1: false, sw5: 'off', sw6: 'off' } } } },
  controls: [
    { kind: 'switch', index: 1, light: { color: 2, when: { on: 'amp', part: 'clean' } },
      on: { press: [{ op: 'toggle', gear: 'amp', part: 'clean' }] } },
    ...[5, 6].map((i) => ({ kind: 'switch', index: i, state_from: 'internal',
      states: [{ id: 'off', name: 'Off', do: [{ op: 'send', channel: 1, midi: [{ cc: 25 + i, value: 0 }] }] },
               { id: 'on', name: 'On', color: 4, do: [{ op: 'send', channel: 1, midi: [{ cc: 25 + i, value: 127 }] }] }],
      on: { press: [{ op: 'next', gear: 'pedal', part: 'sw' + i }] } })),
    { kind: 'switch', index: 7, state_from: 'internal',
      states: [{ id: 'a', name: 'A' }, { id: 'b', name: 'B', color: 3 }, { id: 'c', name: 'C', color: 5 }],
      on: { press: [{ op: 'next', gear: 'pedal', part: 'sw7' }] } }],
};

async function words(base) {
  console.log('-- the panel\'s words');
  const b = await browser();
  const { evaluate: ev } = b;
  const until = async (js, ms = 8000) => {
    const end = Date.now() + ms;
    for (;;) { const v = await ev(js).catch(() => false); if (v || Date.now() > end) return v; await sleep(50); }
  };
  const frame = () => ev(`new Promise((r) => requestAnimationFrame(() => requestAnimationFrame(() => r(1))))`);
  const panel = () => ev(`document.querySelector('.rbody')?.textContent ?? ''`);
  try {
    await b.send('Page.navigate', { url: `${base}/web/editor/app/?example&engine=host` });
    await until(`__sims.length > 0 && !!document.querySelector('#left .sw')`, 15000);
    await ev(H);
    await ev(`__t.setting('edit')`);
    // the band rig: its Settings (nothing before "These go"), its palette's last color in use
    await ev(`__t.click('.btn', '⚙ Settings')`);
    await frame();
    check('Settings, no pedal connected: "These are saved with this rig", not "The rest"',
          /These are saved with this rig/.test(await panel()) && !/The rest is/.test(await panel()));
    check('...Remove color 8 says why it can\'t (switch 10 uses it)',
          /Color 8 can't be removed while it's in use\. It's used by switch 5 on Main, switch 5 on Effects, switch 10\./.test(await panel()), (await panel()).slice(-300));
    // its encoder: no Momentary any more
    await ev(`__t.hit(__t.item('enc', '0'))`);
    await frame();
    check('the encoder\'s panel: no "momentary push"', /Encoder/.test(await ev(`__t.sel()`)) && !/momentary/i.test(await panel()),
          await ev(`__t.sel()`));
    // a page's steps: the hint reads
    await ev(`__t.tab('Effects', 'sel')`);
    await frame();
    const pg = await panel();
    check('a page\'s panel: "On page enter", run whenever the pedal goes to this page',
          /On page enter[\s\S]*These steps run whenever the pedal goes to this page/.test(pg) && !/Steps going to this page does/.test(pg), await ev(`__t.sel()`));

    // the words rig
    await ev(`icap_app_do('open_text', ${JSON.stringify(JSON.stringify(WORDS_RIG))}); 1`);
    await until(`__t.doc().name === 'Words'`, 4000);
    await frame();
    await ev(`__t.click('.btn.probs')`);
    await frame();
    const items = await ev(`[...document.querySelectorAll('.menu .item')].map((e) => e.textContent)`);
    const loops = items.filter((t) => /a loop/.test(t));
    check('a loop of steps: one entry, named by its gear, no raw error beside it',
          loops.length === 1 && /^TH-U /.test(loops[0]) &&
          /^This rig can't run: fix what's in red\. /.test(await ev(`document.querySelector('.menu .warn-box')?.textContent ?? ''`)),
          JSON.stringify(items) + ' / ' + await ev(`document.querySelector('.menu .warn-box')?.textContent ?? ''`));
    await ev(`[...document.querySelectorAll('.menu .item')].find((e) => /a loop/.test(e.textContent)).click(); 1`);
    await frame();
    check('...clicked: the gear is selected', (await ev(`__t.sel()`)) === 'TH-U', await ev(`__t.sel()`));
    // taking out an option: a toast with Undo; what picked it has it to pick again
    const x = (name) => `[...document.querySelectorAll('.rbody input')].find((i) => i.value === '${name}')?.closest('tr')?.querySelector('button.x')`;
    await ev(`${x('Muff')}.click(); 1`);
    await frame();
    check('taking out an option: Undo offered, and what picked it is said',
          /Took out Muff\. What used it needs a new pick/.test(await ev(`__t.text('.notice')`)) &&
          (await ev(`__t.text('.notice button')`)) === 'Undo', await ev(`__t.text('.notice')`));
    await ev(`__t.click('.notice button', 'Undo')`);
    check('...Undo: it\'s back', await until(`__t.doc().gear.thu.lists[0].options.length === 2`, 3000));
    // Hold: Momentary says what it does, and how it's written
    await ev(`__t.sw(2)`);
    await frame();
    check('Hold: Momentary says what it does',
          /A tap turns it on or off\. If you hold it for 1 s, it goes back when you let go\./.test(await panel()) &&
          (await ev(`document.querySelector('.seg[aria-label="Hold"] > .on')?.textContent.trim() ?? 'none'`)) === 'Momentary',
          (await panel()).slice(0, 600));
    // an Else if: its condition as big as an If's, its ✕ on the same line
    await ev(`__t.sw(3)`);
    await frame();
    const el = await ev(`(() => {
      const b = document.querySelector('.branch.elif > .bname'); const c = b.querySelector('.cond'); const x = b.querySelector('.x');
      const top = document.querySelector('.step > .cond') || document.querySelector('.step .cond');
      const cr = c.getBoundingClientRect(), xr = x.getBoundingClientRect();
      return { elif: getComputedStyle(c).fontSize, iff: getComputedStyle(top).fontSize, same_line: xr.top < cr.bottom && xr.bottom > cr.top };
    })()`);
    check('an Else if: its condition the If\'s size, its ✕ on its line', el.elif === el.iff && el.same_line, JSON.stringify(el));
    // a step to pick gear that turns on and off: the Pedal has one (its tuner), so the drawing offers it
    await ev(`__t.sw(4)`);
    await frame();
    await ev(`document.querySelector('.rbody .pickbtn').click(); 1`);
    await frame();
    const banner = await ev(`__t.text('.banner')`);
    check('picking gear to turn on and off: a line on what to do (what it can pick is marked: the pedal too, its tuner)',
          banner === 'Pick gear to turn on and off, or + Gear for new gear.Cancel' && (await ev(`!!document.querySelector('#left .pedal.target')`)), banner);
    const tuner = await ev(`(() => { const c = document.querySelector('#left .scr.target canvas#tunerpv'); if (!c) return 'no tuner';
      const d = c.getContext('2d').getImageData(0, 0, 240, 240).data, px = (x, y) => [...d.slice((y * 240 + x) * 4, (y * 240 + x) * 4 + 3)];
      return JSON.stringify({ header: px(120, 3), marker: px(111, 140), live: !document.querySelector('#left canvas#screen') }); })()`);
    check('...the screen marked, showing the tuner (its title bar, its amber needle), not the live screen',
          /"header":\[28,34,48\]/.test(tuner) && /"marker":\[255,176,32\]/.test(tuner) && /"live":true/.test(tuner), tuner);
    await ev(`document.querySelector('#left .scr').click(); 1`);
    check('...a click on it: the step turns the Pedal\'s Tuner on and off', await until(`!document.querySelector('.banner') &&
          /Tuner/.test(document.querySelector('.rbody .step').textContent) && !!document.querySelector('#left canvas#screen')`, 3000),
          await ev(`document.querySelector('.rbody .step')?.textContent`));

    // the radio rig: a switch with states of its own in a radio group, one that can't be
    await ev(`icap_app_do('open_text', ${JSON.stringify(JSON.stringify(RADIO_RIG))}); 1`);
    await until(`__t.doc().name === 'Radio'`, 4000);
    await ev(`__t.setting('edit')`);
    await ev(`__t.sw(5)`);
    await frame();
    const row = () => ev(`document.querySelector('.rbody .radio-group')?.textContent ?? ''`);
    const tip = async () => { await ev(`document.querySelector('.rbody .radio-group .info')?.click(); 1`); await frame();
      const t = await ev(`document.querySelector('.rbody .radio-group .tip')?.textContent ?? ''`);
      await ev(`document.querySelector('.rbody .radio-group .info')?.click(); 1`); await frame(); return t; };
    check('a switch with two states of its own, one lit: its Radio group the group, linked, its ⓘ the radio\'s',
          /^Radio groupLoops/.test(await row()) && (await ev(`document.querySelector('.rbody .radio-group a.go')?.textContent`)) === 'Loops' &&
          /car radio/.test(await tip()), await row());
    await ev(`__t.sw(7)`);
    await frame();
    const why = await tip();
    check('...three states: None, the ⓘ saying why', /^Radio groupNone/.test(await row()) &&
          why === 'In a radio group, turning one switch on turns the others off. So a switch with its own states needs exactly two: ' +
                  'one lit for on, and one dark for off. This switch has 3 states.', await row() + ' / ' + why);
    await ev(`__t.setting('play')`);
    const off5 = await ev(`__t.led(5)`), off6 = await ev(`__t.led(6)`);
    await ev(`__t.sw(5)`);
    check('Play: 5 on (lit)', await until(`__t.led(5) !== ${JSON.stringify(off5)}`, 3000));
    await ev(`__t.sw(6)`);
    check('...6 on: 5 off (unlit again), one at a time', await until(`__t.led(6) !== ${JSON.stringify(off6)} && __t.led(5) === ${JSON.stringify(off5)}`, 3000),
          JSON.stringify([await ev(`__t.led(5)`), await ev(`__t.led(6)`)]));
    await ev(`__t.sw(1)`);
    check('...the toggle switch on: 6 off', await until(`__t.led(6) === ${JSON.stringify(off6)}`, 3000));
    check('no page errors', b.errors.length === 0, b.errors.join(' | '));
  } finally {
    b.close();
  }
}

// A short window (a plugin's in a host, a phone on its side): the left one section at a time, in tabs.
async function short(base) {
  console.log('-- short');
  const b = await browser({ touch: true, width: 800, height: 300 });
  const { evaluate: ev } = b;
  const until = async (js, ms = 8000) => {
    const end = Date.now() + ms;
    for (;;) { const v = await ev(js).catch(() => false); if (v || Date.now() > end) return v; await sleep(50); }
  };
  try {
    await b.send('Page.navigate', { url: `${base}/web/editor/app/?example=clovis-comet` });
    await until(`__sims.length > 0 && !!document.querySelector('#left .sw')`, 15000);
    await ev(H);
    const tabs = await ev(`[...document.querySelectorAll('.bar .shorttabs .tab')].map((x) => x.textContent).join(',')`);
    check('a short window: a row of tabs under the top bar (no Groups: the rig has none), the pedal\'s at first, no title bars',
          tabs === "Gear,Cap'n,MiniLab 3" && (await ev(`document.querySelector('.shorttabs .tab.on').textContent`)) === "Cap'n" &&
          !(await ev(`[...document.querySelectorAll('#left .bandhead')].some((h) => h.offsetParent)`)), tabs);
    const fits = `(() => { const l = document.getElementById('left'); return l.scrollHeight <= l.clientHeight + 1; })()`;
    for (const tab of ["Cap'n", 'MiniLab 3', 'Gear']) {
      await ev(`[...document.querySelectorAll('.shorttabs .tab')].find((x) => x.textContent === ${JSON.stringify(tab)}).click(); 1`);
      check(`...${tab}: its section alone, fitting the window`, await until(`document.querySelectorAll('#left .band.on').length === 1 &&
            document.querySelector('.shorttabs .tab.on').textContent === ${JSON.stringify(tab)} && ${fits}`, 3000),
            await ev(`(() => { const l = document.getElementById('left'); return l.scrollHeight + ' > ' + l.clientHeight; })()`));
    }
    check('...drawings scaled to fit (the MiniLab\'s), not below half', await ev(`[...document.querySelectorAll('#left .band.on .fit')].every((f) => { const z = Number(f.dataset.z || 1); return z >= .5 && z < 1; })`));
    await ev(`[...document.querySelectorAll('.shorttabs .tab')].find((x) => x.textContent === "Cap'n").click(); 1`);
    await b.send('Page.reload');
    await until(`__sims.length > 0 && !!document.querySelector('.shorttabs')`, 15000);
    await ev(H);
    await ev(`[...document.querySelectorAll('.shorttabs .tab')].find((x) => x.textContent === 'Gear').click(); 1`);
    await b.send('Page.reload');
    await until(`__sims.length > 0 && !!document.querySelector('.shorttabs')`, 15000);
    check('...the tab kept across a reload', await until(`document.querySelector('.shorttabs .tab.on')?.textContent === 'Gear'`, 4000));
    await ev(H);
    // The rig menu: in the window, scrolling in itself.
    await ev(`document.querySelector('.docname').click(); 1`);
    check('the rig menu inside the window, scrolling in itself', await until(`(() => { const m = document.querySelector('.bar .menu'); if (!m) return false;
            const s = getComputedStyle(m); return m.getBoundingClientRect().bottom <= innerHeight && s.overflowY === 'auto' && s.overscrollBehaviorY === 'contain' && m.scrollHeight > m.clientHeight; })()`, 3000));
    await ev(`document.querySelector('.docname').click(); 1`);
    // A pick: its targets' tab, the banner in the bar (Cancel in sight), the panel out of the way.
    await ev(`__t.setting('edit'); [...document.querySelectorAll('.shorttabs .tab')].find((x) => x.textContent === "Cap'n").click(); 1`);
    await until(`!!document.querySelector('#left .band.on .sw')`, 3000);
    await ev(`document.querySelector('#left .sw').click(); 1`);
    await until(`!!document.querySelector('.right.open .rbody .seg .pick')`, 3000);
    await ev(`document.querySelector('.rbody .seg .pick').click(); 1`);
    const inSight = (sel) => `(() => { const e = document.querySelector('${sel}'); if (!e) return false; const r = e.getBoundingClientRect();
      const at = document.elementFromPoint(r.x + r.width / 2, r.y + r.height / 2); return r.bottom <= innerHeight && !!at && e.contains(at); })()`;
    check('picking gear: the Gear tab, the banner\'s Cancel in sight over the panel', await until(`document.querySelector('.shorttabs .tab.on')?.textContent === 'Gear' &&
          ${inSight('.bar>.banner .btn')}`, 3000), await ev(`document.querySelector('.shorttabs .tab.on')?.textContent`));
    const marks = await ev(`[...document.querySelectorAll('.shorttabs .tab')].map((x) => x.textContent + ':' + ['on', 'offers', 'none'].filter((c) => x.classList.contains(c)).join('+')).join(',')`);
    check('...the tabs: the one shown solid, those with something to pick marked (the pedal: its switches), the rest dimmed',
          marks === "Gear:on+offers,Cap'n:offers,MiniLab 3:none", marks);
    check('...the panel\'s button at the top row\'s right end', await ev(`(() => { const p = document.querySelector('.bar>.panelbtn').getBoundingClientRect(),
          d = document.querySelector('.docname').getBoundingClientRect(); return Math.abs(p.top + p.height / 2 - (d.top + d.height / 2)) < 4 && innerWidth - p.right <= 14; })()`));
    // A first row too long for the rest beside it (connected, a ⚠): the rest wraps, never the panel's button.
    check('...the first row longer: the rest under it, the panel\'s button still at the first row\'s right end', await ev(`(() => {
          const x = document.createElement('span'); x.className = 'btn widen'; x.style.width = '400px'; document.querySelector('.barstart').append(x); icapBarRows();
          const p = document.querySelector('.bar>.panelbtn').getBoundingClientRect(), d = document.querySelector('.docname').getBoundingClientRect(),
                g = document.querySelector('.barend').getBoundingClientRect();
          const ok = Math.abs(p.top + p.height / 2 - (d.top + d.height / 2)) < 4 && innerWidth - p.right <= 14 && g.top >= p.bottom && innerWidth - g.right <= 14;
          x.remove(); icapBarRows(); return ok || JSON.stringify([p, d, g].map((r) => [r.left, r.top, r.right, r.bottom].map(Math.round)).concat([innerWidth])); })()`) === true,
          await ev(`(() => { const x = document.createElement('span'); x.className = 'btn widen'; x.style.width = '400px'; document.querySelector('.barstart').append(x); icapBarRows();
          const r = [document.querySelector('.bar>.panelbtn'), document.querySelector('.docname'), document.querySelector('.barend')].map((e) => { const r = e.getBoundingClientRect(); return [r.left, r.top, r.right, r.bottom].map(Math.round); });
          const rows = document.querySelector('#left>.bar').dataset.rows; x.remove(); icapBarRows(); return JSON.stringify(r) + ' rows ' + rows + ' of ' + innerWidth; })()`));
    const bar = await ev(`JSON.stringify({ made: [...document.querySelectorAll('.bar .btn.target')].map((x) => x.textContent),
      off: [...document.querySelectorAll('.bar button:disabled')].map((x) => x.getAttribute('aria-label') || x.textContent.trim()),
      banks: !!document.querySelector('.padbank.dimmed') && [...document.querySelectorAll('.padbank button')].every((x) => x.disabled) })`);
    check('...+ Gear marked (it makes the gear picked); the rest of the bar off; the MiniLab\'s banks dimmed (no pad picks gear)',
          (() => { const o = JSON.parse(bar); return o.made.join() === '+ Gear' && ['Select', 'Play', '+ Group', 'Panel'].every((x) => o.off.includes(x)) &&
            o.off.some((x) => /Clovis Comet/.test(x)) && o.banks; })(), bar);
    await ev(`document.querySelector('.bar>.banner .btn').click(); 1`);
    check('...cancelled: the panel back', await until(`!document.querySelector('.bar>.banner') && !!document.querySelector('.right.open') &&
          getComputedStyle(document.querySelector('.right')).visibility === 'visible'`, 3000));
    await ev(`document.querySelector('.rbody .seg .pick').click(); 1`);
    await until(`!!document.querySelector('.bar>.banner')`, 3000);
    await ev(`[...document.querySelectorAll('#left .target[data-t="gear"]')].find((e) => /TH-U Bass/.test(e.textContent)).click(); 1`);
    check('...a pick made: the panel back, the button it was made from focused, showing it', await until(`!!document.querySelector('.right.open') &&
          getComputedStyle(document.querySelector('.right')).visibility === 'visible' && document.activeElement?.matches('.rbody .seg .pick') &&
          /TH-U Bass/.test(document.activeElement.textContent)`, 3000), await ev(`document.activeElement?.className + ' ' + document.activeElement?.textContent`));
    check('no lines in a short window (a section at a time)', await ev(`!document.querySelector('#lines path')`));
    check('no page errors', b.errors.length === 0, b.errors.slice(0, 3).join(' | '));
  } finally {
    b.close();
  }
}

const srv = await server();
try {
  const engines = process.env.ICAP_SIM_ENGINE ? [process.env.ICAP_SIM_ENGINE] : ['nemu', 'host'];
  if (process.env.ICAP_WORDS_ONLY) { await words(`http://127.0.0.1:${srv.port}`); engines.length = 0; }
  for (const e of engines) await scenario(e === 'js' ? 'nemu' : e, `http://127.0.0.1:${srv.port}`);
  if (!process.env.ICAP_WORDS_ONLY) {
    await touch(`http://127.0.0.1:${srv.port}`);
    await short(`http://127.0.0.1:${srv.port}`);
    await words(`http://127.0.0.1:${srv.port}`);
  }
} finally {
  srv.stop();
}
console.log(failed ? `${failed} failed` : 'all passed');
exitWhenIdle(failed ? 1 : 0);
