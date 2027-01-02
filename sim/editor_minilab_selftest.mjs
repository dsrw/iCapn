// A MiniLab 3 in the editor (CONTROLLERS.md; ADVANCED-EDITOR.md, "The pedal"), in a
// real browser on its own simulator: a rig with a Muff and a MiniLab 3 whose knob 1
// moves the Muff's Level, its pad 2 a control (its pads on channel 10, its knobs on 1).
// Its knobs, faders and pads are cells under the pedal; knob 1 shows the Level at the
// value the pedal says; Play turns it (a drag up, the wheel: relative CCs to the pedal,
// the Level following; a long drag a CC a move and nothing else, a draw meanwhile going through
// the rig's controls once); the pedal's popup, then (after it) its text, and Pad 2's RGB
// color reach the editor; a footswitch's step on the Level shows as the MiniLab's text;
// Pad 2 pressed sends on channel 10; the gear's panel shows the pads' channel, and
// sets it; Select opens a knob's panel, where Moving it turns adds a gear knob; a pad's
// Mirrors a footswitch (a mode) picks footswitch 3 on the drawing (a link mark on the pad; the switch's panel
// lists it), a fader's an expression jack (a footswitch refused), a footswitch's a pad
// (pressed, the pad's step); the
// gear's panel sets the knobs' encoding (absolute: Play sends where the knob is, and
// its end again turned on past it); "?" / "connected" from the stream's Arturia bit.
//   node sim/editor_minilab_selftest.mjs                  both engines
//   ICAP_SIM_ENGINE=host node sim/editor_minilab_selftest.mjs   one
//   PNG=/some/dir node sim/editor_minilab_selftest.mjs        the editor, with the knob's panel open, as a picture too
// Needs Google Chrome (CHROME=path to override) and the built editor and
// simulator (web/editor/build.sh, sim/web/build.sh).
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
  const { proc: chrome, ws } = await launch_chrome(CHROME, mkdtempSync(join(tmpdir(), 'icapn-minilab-')));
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

const LAB = {
  name: 'MiniLab 3', channel: 1, pad_channel: 10, controller: 'minilab3', encoding: 'relative',
  dials: [{ id: 'k1', name: 'Knob 1', cc: 86 }, { id: 'k2', name: 'Knob 2', cc: 87 }],
  faders: [{ id: 'f1', name: 'Fader 1', cc: 14 }],
  pads: [{ id: 'p1', name: 'Pad 1', note: 36 }, { id: 'p2', name: 'Pad 2', note: 37 }],
};
const MUFF = { name: 'Guitar', channel: 2, knobs: [{ id: 'level', name: 'Muff Level', cc: 20 }, { id: 'tone', name: 'Muff Tone', cc: 21 }] };
const CONTROLS = [
  { kind: 'dial', gear: 'lab', part: 'k1', on: { change: [{ op: 'knob', gear: 'muff', part: 'level', value: { input: 'position' } }] } },
  { kind: 'pad', gear: 'lab', part: 'p2', on: { press: [{ op: 'toggle', gear: 'host', part: 'rec' }] },
    light: { when: { on: 'host', part: 'rec' }, color: 1 } },
  { kind: 'switch', index: 9, on: { press: [{ op: 'knob', gear: 'muff', part: 'level', value: 100 }] } },
];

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
    drag(el, dy) {                                   // pressed, moved up dy px, let go
      const r = el.getBoundingClientRect(), x = r.x + r.width / 2, y = r.y + r.height / 2;
      const o = (y) => ({ bubbles: true, cancelable: true, button: 0, clientX: x, clientY: y });
      el.dispatchEvent(new PointerEvent('pointerdown', o(y)));
      for (let k = 1; k <= 4; k++) window.dispatchEvent(new PointerEvent('pointermove', o(y - dy * k / 4)));
      window.dispatchEvent(new PointerEvent('pointerup', o(y - dy)));
      return 'ok';
    },
    wheel(el, up) { el.dispatchEvent(new WheelEvent('wheel', { bubbles: true, cancelable: true, deltaY: up ? -100 : 100 })); return 1; },
    dial: (id) => document.querySelector('#left .dialc[data-id="lab/' + id + '"]'),
    dtext: (id) => [...__t.dial(id).querySelectorAll('span:not(.samemark), small')].map((x) => x.textContent).join(' '),
    pad: (id) => document.querySelector('#left .padc[data-id="lab/' + id + '"]'),
    light: (id) => __t.pad(id)?.querySelector('.padl')?.style.background ?? '',
    sel: () => document.querySelector('.rbody')?.dataset.sel ?? '',
    title: () => document.querySelector('.form .title')?.textContent ?? '',
    play: () => document.querySelector('.bar .btn.pick')?.getAttribute('aria-pressed') === 'false',
    setting(v) { document.querySelector('.bar .seg .btn.' + (v === 'play' ? 'play' : 'pick')).click(); return 1; },
    choose(aria, v) {
      const s = document.querySelector('.form select[aria-label="' + aria + '"]');
      if (!s) return 0;
      s.value = v; s.dispatchEvent(new Event('change', { bubbles: true })); return 1;
    },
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
    const probs = `document.querySelector('.bar .btn.probs')?.textContent ?? ''`;
    const before = await ev(probs);
    await ev(`(() => { const r = JSON.parse(localStorage.getItem('icapn-rigs')); const k = 'icapn-rig:' + r.current;
      const d = JSON.parse(localStorage.getItem(k));
      d.gear.muff = ${JSON.stringify(MUFF)};
      d.gear.lab = ${JSON.stringify(LAB)};
      d.gear.host = { name: 'Host', channel: 3, toggles: [{ id: 'rec', cc: 30 }] };   // (the rig's DAW kept)
      d.name = 'Lab rig';
      d.controls = (d.controls || []).filter((c) => !(c.kind === 'switch' && c.index === 9));
      d.controls.push(...${JSON.stringify(CONTROLS)});
      localStorage.setItem(k, JSON.stringify(d)); return 1; })()`);
    await b.send('Page.reload');
    await until(`__sims.length > 0 && !!document.querySelector('#left .dialc')`, 15000);
    await ev(H);
    await ev(`window.__esim = __sims.at(-1); window.__in = [];
      const s = __esim.sendMidi.bind(__esim); __esim.sendMidi = (m = []) => { __in.push(...m); return s(m); }; 1`);
    check('the MiniLab adds no problems', (await ev(probs)) === before, `${before} -> ${await ev(probs)}`);
    check('the MiniLab under the pedal: 2 knobs and a fader, 2 pads',
          await ev(`document.querySelectorAll('#left .dialc').length === 3 && document.querySelectorAll('#left .padc').length === 2`));
    check('knob 1 moves the Muff\'s Level, at the pedal\'s value (64); knob 2, dashed (moves nothing)',
          await until(`/Muff Level 64/.test(__t.dtext('k1')) && __t.dial('k2').classList.contains('unset')`, 10000),
          await ev(`__t.dtext('k1')`));
    check('Pad 2 lit as the pedal lights it: RGB, off red (10%: 13, 2, 2, drawn as an LED looks)', await until(`/rgb\\(93, 42, 42\\)/.test(__t.light('p2'))`, 10000),
          await ev(`__t.light('p2')`));
    const said = `document.querySelector('#left .labscr')?.dataset.said ?? ''`;
    check('the MiniLab\'s screen: the rig\'s name, once its init\'s popup is gone (the pedal holds back till then)',
          await until(`/^Lab rig/.test(${said})`, 10000), await ev(said));
    const rest = JSON.stringify(await ev(said));
    check('...Pad 1, which the rig doesn\'t play: dark (the pedal sends it nothing)', (await ev(`__t.light('p1')`)) === '',
          await ev(`__t.light('p1')`));
    // A touch drag over a knob scrolls the page (a MiniLab is mostly knobs and faders), but in
    // Play from the knob or fader itself, which it turns.
    const touch = (sel) => `getComputedStyle(__t.dial('k1')${sel}).touchAction`;
    check('Select: a touch over a knob scrolls', (await ev(touch('.querySelector(".dialk")'))) !== 'none',
          await ev(touch('.querySelector(".dialk")')));
    await ev(`__t.setting('play')`);
    await until(`__t.play()`, 2000);
    check('Play: a touch drag on the knob itself turns it (no scrolling there)', (await ev(touch('.querySelector(".dialk")'))) === 'none',
          await ev(touch('.querySelector(".dialk")')));
    check('...on its name, it scrolls', (await ev(touch(''))) !== 'none', await ev(touch('')));
    await ev(`__in.length = 0; __t.drag(__t.dial('k1'), 9)`);
    check('Play, knob 1 dragged up 9 px: relative turns to the pedal (CC 86, 65 and up)',
          await until(`__in.length >= 3 && __in.every((b, k) => k % 3 !== 0 || b === 0xb0) && __in.filter((b, k) => k % 3 === 2).every((v) => v > 64)`, 3000),
          await ev(`__in.join()`));
    check('...the Level follows (67), as the pedal says it', await until(`/Muff Level 67/.test(__t.dtext('k1'))`, 5000),
          await ev(`__t.dtext('k1')`));
    check('...the pedal\'s popup on the MiniLab\'s screen, shown by its name', await until(`/Muff Level 67/.test(${said})`, 5000),
          await ev(said));
    const scr = `(() => { const s = document.querySelector('#left .labscr'); return [...s.children].map((e) => e.className + ':' + e.textContent).join('|') +
      ' ' + s.className + ' ' + s.style.getPropertyValue('--v'); })()`;
    check('...drawn as its screen, two lines: a knob\'s dial at it, the knob\'s name and its value beside',
          /^dial:\|l1:Muff Level\|l2:67 labscr popup 0\.\d+$/.test(await ev(scr)), await ev(scr));
    check('...then, its popup gone, its text: the rig\'s name', await until(`${said} === ${rest}`, 5000), await ev(said));
    await ev(`__in.length = 0; __t.wheel(__t.dial('k1'), false)`);
    check('...the wheel down: one turn down (63)', await until(`__in.join() === '176,86,63'`, 3000), await ev(`__in.join()`));
    check('...66', await until(`/Muff Level 66/.test(__t.dtext('k1'))`, 5000));
    // A turn is a CC, and nothing more: no feedback (what the pedal says back sends nothing), no upload.
    await ev(`__in.length = 0; (() => { const el = __t.dial('k1'), r = el.getBoundingClientRect(), x = r.x + r.width / 2, y = r.y + r.height / 2;
      const o = (y) => ({ bubbles: true, cancelable: true, button: 0, clientX: x, clientY: y });
      el.dispatchEvent(new PointerEvent('pointerdown', o(y)));
      for (let k = 1; k <= 30; k++) window.dispatchEvent(new PointerEvent('pointermove', o(y - 3 * k)));
      window.dispatchEvent(new PointerEvent('pointerup', o(y - 90))); })(); 1`);
    check('...dragged up 90 px a move at a time (3 px): 30 turns up, and nothing else sent', await until(`__in.join() === Array(30).fill('176,86,65').join()`, 3000) &&
          (await sleep(1500), (await ev(`__in.join()`)) === Array(30).fill('176,86,65').join()), await ev(`__in.join()`));
    check('...the Level 96', await until(`/Muff Level 96/.test(__t.dtext('k1'))`, 5000), await ev(`__t.dtext('k1')`));
    // What a draw costs while a knob turns (a draw a frame): the rig's controls gone through once
    // for every place drawn (model.nim's freeze_controls), not once for each look at a place.
    const scans = await ev(`new Promise((done) => { const n = window.control_scans; icap_app_redraw();
      requestAnimationFrame(() => requestAnimationFrame(() => done(window.control_scans - n))); })`);
    check('...a draw goes through the controls once, not for every cell', typeof scans === 'number' && scans >= 1 && scans <= 4, `${scans}`);
    await ev(`__esim.switchDown(8); setTimeout(() => __esim.switchUp(8), 100); 1`);
    check('a footswitch\'s step on the Level: the MiniLab\'s text (no popup: it\'d show none)',
          await until(`${said} === 'Muff Level 100'`, 5000), await ev(said));
    check('...then its resting text again', await until(`${said} === ${rest}`, 6000), await ev(said));
    await ev(`__in.length = 0; __t.hit(__t.pad('p2'))`);
    check('Pad 2 pressed: its note to the pedal on its channel (10); lit red at full (RGB 127, 21, 21, as an LED looks)',
          (await until(`/rgb\\(255, 115, 115\\)/.test(__t.light('p2'))`, 5000)) && (await ev(`__in.slice(0, 3).join()`)) === '153,37,127',
          await ev(`__t.light('p2') + ' ' + __in.join()`));
    await ev(`__t.setting('edit')`);
    await until(`!__t.play()`, 2000);
    await ev(`__in.length = 0; __t.hit(__t.dial('k2'))`);
    check('Select, a click on knob 2: its panel', await until(`__t.title() === 'Knob 2'`, 3000), await ev(`__t.title()`));
    check('...not turned', (await ev(`__in.length`)) === 0);
    check('...Moving it turns (as an expression pedal\'s), its CC the gear\'s, read only',
          await ev(`[...document.querySelectorAll('.form h4')].some((h) => h.textContent === 'Moving it turns') &&
                    /From the MiniLab 3: CC 87 on channel 1/.test(document.querySelector('.form').textContent) &&
                    !document.querySelector('.form input[aria-label="CC"]')`));
    await ev(`(() => { const b = [...document.querySelectorAll('.form button')].find((x) => x.textContent === '+ Add a knob'); b.click(); return 1; })()`);
    await until(`!!document.querySelector('#left .gear.target, #left [data-t="gear"].target')`, 3000);
    await ev(`__t.hit(document.querySelector('#left [data-t="gear"][data-id="muff"]'))`);
    check('...+ Add a knob: the Muff picked, then its Tone', (await until(`__t.choose('Knob 2: which', 'tone')`, 3000)) &&
          (await until(`(__t.doc().controls || []).some((c) => c.kind === 'dial' && c.part === 'k2' && c.on.change[0].part === 'tone')`, 3000)),
          JSON.stringify(await ev(`__t.doc().controls`)));
    if (process.env.PNG) {
      const shot = await b.send('Page.captureScreenshot', { format: 'png' });
      writeFileSync(join(process.env.PNG, `editor-minilab-${engine}.png`), Buffer.from(shot.result.data, 'base64'));
    }
    check('...knob 2 shows it, named as the pedal\'s knob screen does', await until(`/Muff Tone/.test(__t.dtext('k2')) && !/Guitar/.test(__t.dtext('k2'))`, 5000),
          await ev(`__t.dtext('k2')`));
    // Mirroring (a mode): a pad a footswitch, a fader an expression jack.
    const clickBtn = (words) => `(() => { const b = [...document.querySelectorAll('.form button')].find((x) => x.textContent === ${JSON.stringify(words)} ||
      x.querySelector('b')?.textContent === ${JSON.stringify(words)});
      if (!b) return 0; b.click(); return 1; })()`;
    // A switch or pad: State: Follows, picked on the left (one with no states: mirrored).
    const setFrom = (v) => `(() => { const b = document.querySelector('.form [aria-label="State"] button[data-v=${JSON.stringify(v)}]');
      if (!b) return 0; b.click(); return 1; })()`;
    const fromPicking = `!!document.querySelector('.pick.picking[data-pk^="from:"]')`;
    const mirrorBox = `[...document.querySelectorAll('.form label.field')].find((l) => /^Mirror/.test(l.textContent))?.querySelector('input')`;
    await ev(`__t.hit(__t.pad('p1'))`);
    await until(`__t.title() === 'Pad Pad 1'`, 3000);
    check('Pad 1\'s panel: State: Follows', await until(setFrom('gear'), 3000));
    check('...picking where its state comes from', await until(fromPicking, 3000));
    const modesOn = `[...document.querySelectorAll('.form .modes button.on b')].map((b) => b.textContent).join()`;
    check('...the drawing offers the footswitches; the jacks (not set up as switches) dimmed',
          await until(`document.querySelector('#left .sw[data-id="3"]').classList.contains('target') &&
                       document.querySelector('#left [data-t="exp"][data-id="1"]').classList.contains('dimmed')`, 3000));
    await ev(`__t.hit(document.querySelector('#left .sw[data-id="3"]'))`);
    await sleep(300);
    await ev(`(() => { const i = ${mirrorBox}; if (i && !i.checked) i.click(); return 1; })()`);   // (one with states: followed, then Mirror)
    check('...footswitch 3 picked: the pad the same as it', await until(`(__t.doc().controls || []).some((c) => c.kind === 'pad' && c.part === 'p1' &&
          c.same_as && c.same_as.kind === 'switch' && c.same_as.index === 3)`, 3000), JSON.stringify(await ev(`__t.doc().controls`)));
    check('...its cell: named as it is (its label), a bare link mark', await until(`__t.pad('p1').querySelector('span')?.textContent === 'CHO' &&
          __t.pad('p1').querySelector('.samemark')?.textContent === '⇄' && /Pad 1: mirrors Footswitch 3/.test(__t.pad('p1').title)`, 3000),
          await ev(`__t.pad('p1').textContent + ' | ' + __t.pad('p1').title + ' | ' + __t.pad('p1').querySelector('span')?.textContent`));
    await ev(`__t.hit(document.querySelector('#left .sw[data-id="3"]'))`);
    check('...footswitch 3\'s panel lists it', await until(`[...document.querySelectorAll('.form ul.uses a')].some((a) => a.textContent === 'Pad Pad 1')`, 3000),
          await ev(`__t.title() + ' ' + document.querySelector('.form')?.textContent.slice(-300)`));
    await ev(`__t.hit(__t.dial('f1'))`);
    check('Fader 1\'s panel', await until(`__t.title() === 'Fader 1'`, 3000), await ev(`__t.title()`));
    check('...Turns gear knobs on', await until(`${modesOn} === 'Turns gear knobs'`, 3000), await ev(modesOn));
    await until(clickBtn('Mirror'), 3000);
    check('...picking what it mirrors: that mode alone on', await until(`${modesOn} === 'Mirror'`, 3000), await ev(modesOn));
    await until(clickBtn('Turns gear knobs'), 3000);
    check('...Turns gear knobs clicked: the pick put away, that mode on again', await until(`${modesOn} === 'Turns gear knobs' &&
          !document.querySelector('#left .target')`, 3000), await ev(modesOn));
    await until(clickBtn('Mirror'), 3000);
    check('Fader 1\'s Mirrors a knob or expression pedal: a footswitch refused (dimmed), jack 1 offered',
          await until(`document.querySelector('#left .sw[data-id="3"]').classList.contains('dimmed') &&
                       document.querySelector('#left [data-t="exp"][data-id="1"]').classList.contains('target')`, 3000));
    await ev(`__t.hit(document.querySelector('#left [data-t="exp"][data-id="1"]'))`);
    check('...jack 1 picked: the fader the same as it, named as the knob the jack turns (the amp\'s Volume; its value once the jack moves: FIRMWARE-CHANGES 99), a bare link mark',
          await until(`(__t.doc().controls || []).some((c) => c.kind === 'fader' && c.same_as?.kind === 'expression') &&
                       /^Volume( \\d+)?$/.test(__t.dtext('f1').trim()) && __t.dial('f1').querySelector('.samemark')?.textContent === '⇄'`, 3000),
          JSON.stringify(await ev(`[__t.dtext('f1'), __t.doc().controls]`)));
    check('...its panel: Mirrors Expression pedal 1 (that mode on), no knobs of its own', await until(`/Mirrors Expression pedal 1/.test(document.querySelector('.form').textContent) &&
          ![...document.querySelectorAll('.form h4')].some((h) => h.textContent === 'Moving it turns')`, 3000));
    await ev(clickBtn('Turns gear knobs'));
    check('...Turns gear knobs: no control (turning nothing)', await until(`!(__t.doc().controls || []).some((c) => c.kind === 'fader')`, 3000));
    // A footswitch the same as a pad (the pad played, its steps the footswitch's).
    await ev(`__t.hit(document.querySelector('#left .sw[data-id="9"]'))`);
    check('Footswitch 9\'s panel: State: Follows', (await until(`__t.title() === 'Footswitch 9'`, 3000)) && (await until(setFrom('gear'), 3000)));
    check('...the pads the rig plays offered (Pad 2); Pad 1, itself the same as a footswitch, dimmed',
          await until(`__t.pad('p2').classList.contains('target') && __t.pad('p1').classList.contains('dimmed')`, 3000));
    await ev(`__t.hit(__t.pad('p2'))`);
    check('...Pad 2 picked: the footswitch the same as it, nothing of its own; its mark, its label the pad\'s name',
          await until(`(__t.doc().controls || []).some((c) => c.kind === 'switch' && c.index === 9 && c.same_as?.kind === 'pad' &&
                       c.same_as.part === 'p2' && !c.on) && document.querySelector('#left .sw[data-id="9"] .samemark')?.textContent === '⇄ Pad 2'`, 3000),
          JSON.stringify(await ev(`(__t.doc().controls || []).filter((c) => c.index === 9)`)));
    check('...its panel: no steps of its own', await ev(`![...document.querySelectorAll('.form h4')].some((h) => h.textContent === 'On press')`));
    check('...its panel: State: Follows, mirroring Pad 2', await ev(`document.querySelector('.form [aria-label="State"] button.on')?.dataset.v === 'gear' &&
          ${mirrorBox}?.checked === true && /Pad 2/.test(document.querySelector('[data-pk^="from:"]').textContent)`));
    await sleep(1500);                              // (the rig to the simulator)
    await ev(`if (__sims.at(-1) !== __esim) { window.__esim = __sims.at(-1);
      const s3 = __esim.sendMidi.bind(__esim); __esim.sendMidi = (m = []) => { __in.push(...m); return s3(m); }; } 1`);
    const p2Was = await ev(`__t.light('p2')`);
    await ev(`__esim.switchDown(8); setTimeout(() => __esim.switchUp(8), 100); 1`);
    check('...footswitch 9 pressed: Pad 2\'s step (Record), its light changes', await until(`__t.light('p2') !== ${JSON.stringify(p2Was)} && __t.light('p2') !== ''`, 5000),
          `${p2Was} -> ${await ev(`__t.light('p2')`)}`);
    await ev(`__t.hit(document.querySelector('#left .sw[data-id="9"]'))`);
    await until(`__t.title() === 'Footswitch 9'`, 3000);
    await ev(setFrom('none'));
    check('...State: None: it mirrors nothing, its own (empty) steps', await until(`(__t.doc().controls || []).some((c) => c.kind === 'switch' &&
          c.index === 9 && !c.same_as) && [...document.querySelectorAll('.form h4')].some((h) => h.textContent === 'On press')`, 3000),
          JSON.stringify(await ev(`(__t.doc().controls || []).filter((c) => c.index === 9)`)));
    await until(setFrom('gear'), 3000);
    check('...Gear again: the other footswitches offered too (3), itself dimmed',
          await until(`document.querySelector('#left .sw[data-id="3"]').classList.contains('target') &&
                       document.querySelector('#left .sw[data-id="9"]').classList.contains('dimmed')`, 3000));
    await ev(`__t.hit(document.querySelector('#left .sw[data-id="3"]'))`);
    await sleep(300);
    await ev(`(() => { const i = ${mirrorBox}; if (i && !i.checked) i.click(); return 1; })()`);
    check('...footswitch 3 picked, Mirror: it mirrors footswitch 3', await until(`(__t.doc().controls || []).some((c) => c.kind === 'switch' &&
          c.index === 9 && c.same_as?.kind === 'switch' && c.same_as.index === 3)`, 3000),
          JSON.stringify(await ev(`(__t.doc().controls || []).filter((c) => c.index === 9)`)));
    await ev(`__t.hit(__t.dial('k2'))`);
    await until(`__t.title() === 'Knob 2'`, 3000);
    await until(clickBtn('Mirror'), 3000);
    check('Knob 2 mirroring: Knob 1 offered, itself dimmed',
          await until(`__t.dial('k1').classList.contains('target') && __t.dial('k2').classList.contains('dimmed')`, 3000));
    await ev(`__t.hit(__t.dial('k1'))`);
    check('...Knob 1 picked: Knob 2 mirrors it, named as the knob Knob 1 turns, its value under it, its mark on the cell',
          await until(`(__t.doc().controls || []).some((c) => c.kind === 'dial' && c.part === 'k2' && c.same_as?.kind === 'dial' &&
                       c.same_as.part === 'k1') && !!__t.dial('k2').querySelector('.samemark') && /^Muff Level \\d+$/.test(__t.dtext('k2'))`, 3000),
          JSON.stringify(await ev(`[__t.dtext('k2'), (__t.doc().controls || []).filter((c) => c.kind === 'dial')]`)));
    await ev(`__t.hit(document.querySelector('#left .lab'))`);     // its drawing, around the cells
    check('the MiniLab\'s panel, from a click around its cells: Controller, Knobs turn, its knobs and faders',
          await until(`!!document.querySelector('.form select[aria-label="Controller"]') && !!document.querySelector('.form select[aria-label="Encoding"]')`, 3000));
    const padCh = `document.querySelector('.form input[aria-label="Pads\\' channel"]')`;
    check('...its pads\' channel: 10', await until(`${padCh}?.value === '10'`, 3000), await ev(`${padCh}?.value`));
    await ev(`(() => { const i = ${padCh}; i.value = '1'; i.dispatchEvent(new Event('change', { bubbles: true }));
      i.dispatchEvent(new KeyboardEvent('keydown', { key: 'Enter', bubbles: true })); i.blur(); return 1; })()`);
    check('...set to the gear\'s own (1): left out', await until(`!('pad_channel' in __t.doc().gear.lab)`, 3000),
          JSON.stringify(await ev(`__t.doc().gear.lab.pad_channel`)));
    await ev(`__t.choose('Encoding', 'absolute')`);
    check('...Knobs turn: absolute', await until(`!('encoding' in __t.doc().gear.lab)`, 3000), JSON.stringify(await ev(`__t.doc().gear.lab`)));
    await until(`/Muff Level/.test(__t.dtext('k1')) && __sims.length > 0`, 5000);
    await sleep(1500);                              // (the rig to the simulator)
    await ev(`window.__in.length = 0; if (__sims.at(-1) !== __esim) { window.__esim = __sims.at(-1);   // (a new simulator: listened to)
      const s2 = __esim.sendMidi.bind(__esim); __esim.sendMidi = (m = []) => { __in.push(...m); return s2(m); }; } 1`);
    await ev(`__t.setting('play')`);
    await until(`__t.play()`, 2000);
    await ev(`__t.wheel(__t.dial('k1'), true); __t.wheel(__t.dial('k1'), true)`);
    check('...Play: where the knob is (64 first), then 65, 66', await until(`__in.join() === '176,86,64,176,86,65,176,86,66'`, 3000), await ev(`__in.join()`));
    // The pedal's encoder on the drawing, as the real one: dragged up, turned clockwise a click
    // every 10 px; clicked, pushed and let go; held, pushed until let go (the pedal times it).
    await ev(`window.__enc = []; for (const m of ['encoderTurn', 'encoderDown', 'encoderUp']) { const f = __esim[m].bind(__esim);
      __esim[m] = (...a) => { __enc.push(m + a.join(':')); return f(...a); }; } 1`);
    const encAt = (t, dy) => `(() => { const e = document.querySelector('#left .encctl'); const r = e.getBoundingClientRect();
      e.dispatchEvent(new PointerEvent('${t}', { bubbles: true, clientX: r.x + r.width / 2, clientY: r.y + r.height / 2 + ${dy}, button: 0, isPrimary: true })); return 1; })()`;
    const encKnob = `document.querySelector('#left .encctl .encknob')`;
    const ridges0 = parseFloat(await ev(`${encKnob}.style.getPropertyValue('--a') || '0'`));
    await ev(encAt('pointerdown', 0)); await ev(encAt('pointermove', -12)); await ev(encAt('pointermove', -25)); await ev(encAt('pointerup', -25));
    check('the pedal\'s encoder dragged up 25 px: two clicks clockwise', await until(`__enc.join() === 'encoderTurn1:1,encoderTurn1:1'`, 2000), await ev(`__enc.join()`));
    check('...its ridges turned with it (11.25deg a click, as the simulator\'s)',
          await until(`parseFloat(${encKnob}.style.getPropertyValue('--a')) === ${ridges0 + 22.5}`, 2000),
          `${ridges0} -> ${await ev(`${encKnob}.style.getPropertyValue('--a')`)}`);
    await ev(`__enc.length = 0`); await ev(encAt('pointerdown', 0)); await ev(encAt('pointerup', 0));
    check('...clicked: pushed, let go', await until(`__enc.join() === 'encoderDown,encoderUp'`, 2000), await ev(`__enc.join()`));
    await ev(`__enc.length = 0`); await ev(encAt('pointerdown', 0)); await sleep(500);
    check('...held: pushed while held', await ev(`__enc.join() === 'encoderDown'`), await ev(`__enc.join()`));
    check('...drawn pushed (sunk) while held', await ev(`${encKnob}.classList.contains('down')`));
    await ev(encAt('pointerup', 0));
    check('...then let go', await until(`__enc.join() === 'encoderDown,encoderUp'`, 2000), await ev(`__enc.join()`));
    check('...drawn up again a moment after', await until(`!${encKnob}.classList.contains('down')`, 2000));
    await sleep(300);
    const badge = `document.querySelector('#left .padrow .padlink')?.getAttribute('aria-label') ?? ''`;   // (a dot: green Connected, gray Not answering)
    check('the MiniLab: gray (nothing answers the simulator)', await until(`${badge} === 'Not answering'`, 8000), await ev(badge));
    await ev(`__esim.sendMidi([0xf0, 0x7e, 0x7f, 0x06, 0x02, 0x00, 0x20, 0x6b, 0x02, 0x00, 0x04, 0x00, 1, 0, 0, 0, 0xf7]); 1`);
    check('...an Arturia Identity Reply: green', await until(`${badge} === 'Connected'`, 5000), await ev(badge));
    await ev(`__esim.sendMidi([0xf0, 0x7e, 0x00, 0x06, 0x02, 0x47, 0x55, 0x00, 0x19, 0x00, 1, 0, 0, 0, 0xf7]); 1`);
    // Its 16 pads, a bank at a time.
    await ev(`__t.setting('edit'); (() => { const r = JSON.parse(localStorage.getItem('icapn-rigs')); const k = 'icapn-rig:' + r.current;
      const d = JSON.parse(localStorage.getItem(k));
      for (let n = 3; n <= 16; n++) d.gear.lab.pads.push({ id: 'p' + n, name: 'Pad ' + n, note: 35 + n });
      d.controls.push({ kind: 'pad', gear: 'lab', part: 'p10', on: { press: [{ op: 'toggle', gear: 'host', part: 'rec' }] } });
      localStorage.setItem(k, JSON.stringify(d)); return 1; })()`);
    await b.send('Page.reload');
    await until(`!!document.querySelector('#left .padbank')`, 15000);
    await ev(H);
    const shown = `[...document.querySelectorAll('#left .padcells > *')].map((x) => x.textContent).join()`;
    check('16 pads: Bank A shown (Pad 1 to 8; Pad 1 named as footswitch 3, which it mirrors)', await until(`${shown}.startsWith('CHO⇄,Pad 2') && ${shown}.endsWith('Pad 8') &&
          document.querySelectorAll('#left .padcells > *').length === 8`, 3000), await ev(shown));
    await ev(`[...document.querySelectorAll('#left .padbank button')][1].click(); 1`);
    check('...Bank B: Pad 9 to 16', await until(`${shown}.startsWith('Pad 9,') && ${shown}.endsWith('Pad 16')`, 3000), await ev(shown));
    await ev(`[...document.querySelectorAll('#left .padbank button')][0].click(); 1`);
    await ev(`__t.hit(document.querySelector('#left [data-t="gear"][data-id="host"]'))`);
    await until(`!!document.querySelector('.form ul.uses a')`, 3000);
    await ev(`[...document.querySelectorAll('.form a')].find((a) => /Pad 10/.test(a.textContent))?.click(); 1`);
    check('...Pad 10 selected from elsewhere (a link): its bank shown', await until(`${shown}.startsWith('Pad 9,') && __t.title() === 'Pad Pad 10'`, 3000),
          `${await ev(shown)} / ${await ev('__t.title()')}`);
    // Folding: each section of the left (the groups, the gear, the pedal, a controller) to its
    // title bar, all of it a button; kept across a reload.
    const labFold = `document.querySelector('#left .padrow .bandhead')`, pedFold = `document.querySelector('#left .pedalhead')`;
    const bands = `[...document.querySelectorAll('#left .band')].map((b) => b.classList.contains('alt') ? 1 : 0).join('')`;
    check('the left\'s sections shaded in turn: groups, gear, the pedal (its screen in it), the MiniLab', (await ev(bands)) === '1010', await ev(bands));
    const gearFold = `[...document.querySelectorAll('#left .bandhead')].find((h) => h.querySelector('h6')?.textContent === 'Gear')`;
    await ev(`${gearFold}.click(); 1`);
    check('the gear folded: its chips gone, its title bar saying how many', await until(`!document.querySelector('#left .chips') &&
          /^[0-9]+$/.test(${gearFold}.querySelector('.said')?.textContent ?? '')`, 3000), await ev(`${gearFold}.textContent`));
    await ev(`${gearFold}.querySelector('h6').click(); 1`);
    check('...a click on its title opens it again', await until(`!!document.querySelector('#left .chips')`, 3000));
    await ev(`document.querySelector('#left .pedalhead select')?.dispatchEvent(new MouseEvent('click', {bubbles: true})); 1`);
    check('...a click on the pedal\'s device menu doesn\'t fold it', await ev(`!!document.querySelector('#left .pedal')`));
    await ev(`${labFold}.click(); 1`);
    check('a controller folded: its heading alone', await until(`!document.querySelector('#left .padrow .lab') && !!document.querySelector('#left .padrow .bandhead h6')`, 3000) &&
          await ev(`${labFold}.getAttribute('aria-expanded') === 'false'`));
    await ev(`${pedFold}.click(); 1`);
    check('...the pedal folded too: no drawing, no page tabs', await until(`!document.querySelector('#left .pedal') && !document.querySelector('#left .ptabs')`, 3000));
    await b.send('Page.reload');
    await until(`!!document.querySelector('#left .padrow .bandhead')`, 15000);
    await ev(H);
    check('...still folded after a reload', !(await ev(`!!document.querySelector('#left .pedal') || !!document.querySelector('#left .padrow .lab')`)));
    await ev(`${labFold}.click(); ${pedFold}.click(); 1`);
    check('...unfolded: both drawn again', await until(`!!document.querySelector('#left .pedal') && !!document.querySelector('#left .padrow .lab')`, 3000));
    // Pages, the MiniLab's own (the pedal's are separate): added in its panel, tabs on its drawing; knob 1
    // and pad 2 each page's own as they start (the owner's rule: a fader, as an expression pedal, the same
    // on every page), the same on every page when the box is on, each page's again (each a copy) when it's
    // off; knob 2, which mirrors knob 1 on whatever page, then the page's knob 1 it was made its own on.
    await ev(`__t.setting('edit')`);
    await until(`!__t.play()`, 2000);
    const pedalPages = await ev(`(__t.doc().pages || []).length`);
    const tabs = `[...document.querySelectorAll('#left .ctlpages .ptab:not(.add)')]`;
    const addTab = `document.querySelector('#left .ctlpages .ptab.add')`;
    check('pages: the MiniLab\'s own tabs under it, as the pedal\'s: its one page and +', await until(`${tabs}.length === 1 && !!${addTab}`, 3000));
    await ev(`${addTab}.click(); 1`);
    check('...+: two of its own, the new one shown, its settings open, the pedal\'s as they were',
          await until(`(__t.doc().gear.lab.pages || []).length === 2 && ${tabs}.length === 2 &&
                       ${tabs}.find((x) => x.classList.contains('on'))?.dataset.page === __t.doc().gear.lab.pages[1].id &&
                       /Page 2 of 2/.test(document.querySelector('.form .kind')?.textContent ?? '')`, 3000) &&
          (await ev(`(__t.doc().pages || []).length`)) === pedalPages, await ev(`document.querySelector('.form .kind')?.textContent`));
    check('...no Pages in its gear panel (as the pedal\'s own panel)', await ev(`(() => { __t.hit(document.querySelector('#left .padrow .lab'));
          return ![...document.querySelectorAll('.form button')].some((x) => x.textContent === '+ Page'); })()`));
    const box = `[...document.querySelectorAll('.form label.field')].find((l) => /^Global/.test(l.textContent))?.querySelector('input')`;
    const setBox = (on) => ev(`(() => { const i = ${box}; i.checked = ${on}; i.dispatchEvent(new Event('change', { bubbles: true })); return 1; })()`);
    await ev(`__t.hit(__t.dial('k1'))`);
    check('...knob 1 (knob 2 mirrors it): its own on each page as it starts (the first page\'s), and can be otherwise',
          await until(`__t.title() === 'Knob 1' && ${box}?.checked === false && ${box}?.disabled === false &&
                       (__t.doc().controls || []).filter((c) => c.part === 'k1').map((c) => c.page).join() === __t.doc().gear.lab.pages[0].id &&
                       !(__t.doc().controls || []).find((c) => c.part === 'k2')?.page &&
                       !(__t.doc().controls || []).find((c) => c.part === 'k2')?.same_as?.page`, 3000),
          await ev(`__t.title() + ' ' + (${box}?.checked) + ' ' + JSON.stringify((__t.doc().controls || []).filter((c) => c.part === 'k2' || c.part === 'k1'))`));
    await ev(`${tabs}[0].click(); 1`);                       // (from the first page, whose it is: the box makes this page's the same on every page)
    await until(`${tabs}[0].classList.contains('on') && __t.title() === 'Knob 1'`, 3000);
    await setBox(true);
    check('...the box on, on the first page: its knob the same on every page', await until(`(__t.doc().controls || []).filter((c) => c.part === 'k1').length === 1 &&
          !(__t.doc().controls || []).find((c) => c.part === 'k1').page && (__t.doc().controls || []).find((c) => c.part === 'k1').on?.change?.[0]?.part === 'level'`, 3000),
          JSON.stringify(await ev(`(__t.doc().controls || []).filter((c) => c.part === 'k1')`)));
    await ev(`${tabs}[1].click(); 1`);
    await until(`${tabs}[1].classList.contains('on')`, 3000);
    await setBox(false);
    const first = await ev(`${tabs}.find((x) => x.classList.contains('on')).dataset.page`);
    check('...its own on each: knob 2 mirrors the one on the page shown', await until(`(__t.doc().controls || []).filter((c) => c.part === 'k1').length === 2 &&
          (__t.doc().controls || []).find((c) => c.part === 'k2')?.same_as?.page === ${JSON.stringify(first)}`, 3000),
          JSON.stringify(await ev(`(__t.doc().controls || []).filter((c) => c.part === 'k2' || c.part === 'k1')`)));
    await ev(`__t.hit(__t.pad('p2'))`);
    check('...pad 2\'s panel: its own on each page as it starts', await until(`__t.title() === 'Pad Pad 2' && ${box}?.checked === false && !${box}.disabled &&
          (__t.doc().controls || []).filter((c) => c.kind === 'pad' && c.part === 'p2').length === 1`, 3000),
          await ev(`__t.title() + ' ' + (${box}?.checked)`));
    const here = await ev(`${tabs}.find((x) => x.classList.contains('on'))?.textContent ?? ''`);
    await setBox(true);
    check('...the same on every page', await until(`(__t.doc().controls || []).filter((c) => c.kind === 'pad' && c.part === 'p2').every((c) => !c.page)`, 3000));
    await setBox(false);
    check('...turned off: its own on each page, each a copy', await until(`(__t.doc().controls || []).filter((c) => c.kind === 'pad' && c.part === 'p2' && !!c.page).length === 2 &&
          / · /.test(document.querySelector('.form .kind').textContent)`, 3000), JSON.stringify(await ev(`(__t.doc().controls || []).filter((c) => c.part === 'p2')`)));
    await ev(`${tabs}.find((x) => !x.classList.contains('on')).click(); 1`);
    check('...its other page: its tab, the pedal\'s page as it was', await until(`${tabs}.find((x) => x.classList.contains('on'))?.textContent !== ${JSON.stringify(here)} &&
          !__t.pad('p2').classList.contains('unset')`, 3000), await ev(`__t.pad('p2').className`));
    await sleep(1500);                                         // (the simulator says its page: the same)
    check('...kept there (the simulator went too)', (await ev(`${tabs}.find((x) => x.classList.contains('on'))?.textContent`)) !== here);
    if ((await ev(probs)) !== before) { await ev(`document.querySelector('.bar .btn.probs').click(); 1`); await sleep(300);
      console.log('  probs:', await ev(`[...document.querySelectorAll('.menu.wide')].map((x) => x.textContent).join(' | ')`)); }
    check('...the rig still goes (no ⚠ more)', (await ev(probs)) === before, `${before} -> ${await ev(probs)}`);
    await ev(`${tabs}.find((x) => x.textContent === ${JSON.stringify(here)}).click(); 1`);
    check('...its page again', await until(`${tabs}.find((x) => x.classList.contains('on'))?.textContent === ${JSON.stringify(here)}`, 3000));
    await ev(`(() => { const i = ${box}; i.checked = true; i.dispatchEvent(new Event('change', { bubbles: true })); return 1; })()`);
    check('...on again: the same on every page', await until(`(__t.doc().controls || []).filter((c) => c.kind === 'pad' && c.part === 'p2').every((c) => !c.page)`, 3000));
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
