// The editor as the app has it (apple/, native.js; apple/README.md), in Chrome with the app's
// part faked: `window.icapNative` set before the page loads, its messages kept, its calls
// made through `icap_app_do`. The page's top bar gives way to the app's toolbar, and its right
// side goes into a window of its own (the app's panel) and goes on working there: a selection
// on the left shows in it, an edit in it changes the rig (one undo step), keys typed in its
// fields stay there, the pedal's screen draws in it. The toolbar's calls: Undo, Select and
// Play, + Gear, a rig renamed, Save as a file; what the app is told as it changes.
//   node sim/editor_app_selftest.mjs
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
const SHOTS = process.env.SHOTS ?? '';
const sleep = (ms) => new Promise((r) => setTimeout(r, ms));

let failed = 0;
const check = (name, ok, extra = '') => {
  if (!ok) { failed++; console.log('FAIL', name, extra); } else console.log('ok  ', name);
};

// The app's part: what the page posts, kept.
const APP = `window.__posts = [];
window.__hit = (el) => { const o = { bubbles: true, cancelable: true, button: 0 };
  el.dispatchEvent(new PointerEvent('pointerdown', o)); window.dispatchEvent(new PointerEvent('pointerup', o));
  el.dispatchEvent(new MouseEvent('click', o)); return 1; };
window.icapNative = { platform: 'test', compact: false, post: (m) => window.__posts.push(JSON.parse(m)) };`;

const srv = await serve(ROOT);
const { proc, ws } = await launch_chrome(CHROME, mkdtempSync(join(tmpdir(), 'icapn-app-')), ['--disable-popup-blocking']);
let id = 0;
const pend = new Map();
const errors = [];
ws.addEventListener('message', (m) => {
  const d = JSON.parse(m.data);
  if (d.method === 'Runtime.exceptionThrown') errors.push(d.params.exceptionDetails?.exception?.description ?? d.params.exceptionDetails?.text);
  if (pend.has(d.id)) { pend.get(d.id)(d); pend.delete(d.id); }
});
const send = (method, params = {}) => new Promise((r) => { const i = ++id; pend.set(i, r); ws.send(JSON.stringify({ id: i, method, params })); });
const ev = async (e) => {
  const r = await send('Runtime.evaluate', { expression: e, returnByValue: true, awaitPromise: true });
  if (r.result?.exceptionDetails) throw new Error(e + ': ' + JSON.stringify(r.result.exceptionDetails).slice(0, 400));
  return r.result?.result?.value;
};
const until = async (e, ms = 5000) => {
  for (let t = 0; t < ms; t += 50) { if (await ev(e)) return true; await sleep(50); }
  return false;
};
const state = () => ev(`(() => { const s = window.__posts.filter((p) => p.type === 'state'); return s[s.length - 1] || null; })()`);
const app = (action, arg = '') => ev(`icap_app_do(${JSON.stringify(action)}, ${JSON.stringify(arg)}); 1`);
const P = 'window.icapPanelDoc';

try {
  await send('Page.enable');
  await send('Runtime.enable');
  await send('Emulation.setDeviceMetricsOverride', { width: 1000, height: 800, deviceScaleFactor: 1, mobile: false });
  await send('Page.addScriptToEvaluateOnNewDocument', { source: APP });
  await send('Page.navigate', { url: `http://127.0.0.1:${srv.port}/web/editor/app/?example` });
  check('the editor loads', await until(`!!document.querySelector('#left .sw')`, 20000));

  check('its top bar gives way to the app’s', await ev(`getComputedStyle(document.querySelector('#left .bar')).display === 'none'`));
  check('its right side goes into the panel’s window', await until(`!!(${P} && ${P}.querySelector('aside.right'))`, 5000));
  check('...and isn’t in its own any more', await ev(`!document.querySelector('aside.right')`));
  // (Headless Chrome shows one page at a time, and a hidden page gets no frames: the
  // editor's back in front. In the app both are on screen.)
  await send('Page.bringToFront');
  let s = await state();
  check('the app is told: the rig, Select, nothing to undo', s && s.rig !== '' && s.mode === 'select' && !s.canUndo && s.rigs.length > 0,
        JSON.stringify(s).slice(0, 300));
  check('...the examples', s && s.examples.length > 0);

  // A selection on the left shows in the panel.
  await ev(`__hit(document.querySelector('#left .sw[data-id="2"]'))`);
  check('a switch selected on the left: the panel shows it',
        await until(`(${P}.querySelector('.rbody')?.dataset.sel || '').includes('Footswitch 2')`), await ev(`${P}.querySelector('.rbody')?.dataset.sel`));
  s = await state();
  check('...and the app gets its title', s && s.title.includes('2'), s && s.title);

  // An edit in the panel changes the rig, as one undo step.
  const before = await ev(`document.querySelector('#left .sw[data-id="2"]').textContent`);
  await ev(`(() => { const i = ${P}.querySelector('.rbody input[aria-label="Label"]'); i.value = 'ZZ'; i.dispatchEvent(new Event('change', { bubbles: true })); return 1; })()`);
  check('an edit in the panel: the pedal on the left shows it', await until(`document.querySelector('#left .sw[data-id="2"]').textContent.includes('ZZ')`),
        await ev(`document.querySelector('#left .sw[data-id="2"]').textContent`));
  s = await state();
  check('...and there’s something to undo', s && s.canUndo);
  await app('undo');
  check('Undo (the app’s): back as it was', await until(`document.querySelector('#left .sw[data-id="2"]').textContent === ${JSON.stringify(before)}`));
  check('...and the panel too', await until(`${P}.querySelector('.rbody input[aria-label="Label"]').value !== 'ZZ'`));

  // Keys typed in the panel's fields stay there; elsewhere they're the editor's.
  await ev(`(() => { const i = ${P}.querySelector('.rbody input[aria-label="Label"]'); i.focus();
    i.dispatchEvent(new KeyboardEvent('keydown', { key: 'h', bubbles: true })); return 1; })()`);
  await sleep(200);
  s = await state();
  check('H typed in the panel’s field: still Select', s && s.mode === 'select', s && s.mode);
  await ev(`(() => { ${P}.activeElement.blur(); ${P}.body.dispatchEvent(new KeyboardEvent('keydown', { key: 'h', bubbles: true })); return 1; })()`);
  check('H in the panel, not in a field: Play', await until(`(() => { const s = window.__posts.filter((p) => p.type === 'state'); return s[s.length - 1].mode === 'play'; })()`));
  await app('select_mode');
  check('Select (the app’s)', await until(`(() => { const s = window.__posts.filter((p) => p.type === 'state'); return s[s.length - 1].mode === 'select'; })()`));
  await app('play_mode');
  check('Play (the app’s)', await until(`(() => { const s = window.__posts.filter((p) => p.type === 'state'); return s[s.length - 1].mode === 'play'; })()`));
  await app('select_mode');

  // The pedal's screen draws on the left, in the pedal's drawing; a click on it, Screen's panel
  // (in the app's own panel) with the screen larger at its top, drawn there too.
  const drawnIn = (d, id) => `(() => { const c = ${d}.getElementById('${id}'); if (!c) return false;
    const x = c.getContext('2d').getImageData(0, 0, 240, 240).data; for (let k = 0; k < x.length; k += 4) if (x[k] + x[k + 1] + x[k + 2] > 0) return true; return false; })()`;
  check('the pedal’s screen draws on the left, in the pedal', await until(`!!document.querySelector('#left .pedal .scr #screen') && !${P}.getElementById('screen') && ${drawnIn('document', 'screen')}`, 15000));
  await ev(`document.querySelector('#left .scr').click(); 1`);
  check('...a click on it: Screen’s panel, the screen larger at its top, drawn in the panel’s document',
        await until(`${P}.querySelector('.rbody .title')?.textContent === 'Screen' && !!${P}.querySelector('.sim.bigscreen .enc [data-hold]') &&
          !document.getElementById('screenbig') && ${drawnIn(P, 'screenbig')}`, 5000));

  // The toolbar's other calls.
  const gear = await ev(`document.querySelectorAll('#left [data-t="gear"]').length`);
  await app('add_gear');
  check('+ Gear (the app’s): Add gear', await until(`!!document.querySelector('.picker .prow.starter')`));
  await ev(`[...document.querySelectorAll('.picker .prow.starter')].find((b) => /Something else/.test(b.textContent))?.click(); 1`);
  check('...Something else: new gear, selected in the panel', await until(`document.querySelectorAll('#left [data-t="gear"]').length === ${gear + 1}`) &&
        await until(`${P}.querySelector('.rbody')?.dataset.sel !== ''`));
  await app('rename', 'Night rig');
  s = await state();
  check('a rig renamed (the app’s)', s && s.rig === 'Night rig', s && s.rig);
  await app('export');
  const exp = await ev(`window.__posts.filter((p) => p.type === 'export').pop() || null`);
  check('Save as a file: the app gets the rig', exp && exp.name.endsWith('.json') && JSON.parse(exp.text).name === 'Night rig', exp && exp.name);

  // A phone: the panel's a sheet, up when something's selected, as the page's slide-over was.
  await ev(`window.icapNative.compact = true; icap_app_do('panel', '0'); 1`);
  await ev(`__hit(document.querySelector('#left .sw[data-id="3"]'))`);
  check('a phone: selecting opens the panel (the sheet)', await until(`(() => { const s = window.__posts.filter((p) => p.type === 'state'); return s[s.length - 1].panelOpen; })()`));
  // Picking (gear for a step): the sheet down while it runs, back when it ends (Cancel, or a pick).
  const last = `window.__posts.filter((p) => p.type === 'state').pop()`;
  check('...a pick button in it', await until(`!!${P}?.querySelector('.rbody .pickbtn, .rbody .seg .pick')`, 5000));
  await ev(`${P}.querySelector('.rbody .pickbtn, .rbody .seg .pick').click(); 1`);
  check('...picking: the sheet down (panelOpen false), the pick in the bar', await until(`(() => { const s = ${last}; return !s.panelOpen && s.pick !== ''; })()`, 3000),
        JSON.stringify(await ev(`(() => { const s = ${last}; return [s.panelOpen, s.pick]; })()`)));
  await app('end_pick');
  check('...Cancel: the sheet back', await until(`(() => { const s = ${last}; return s.panelOpen && s.pick === ''; })()`, 3000),
        JSON.stringify(await ev(`(() => { const s = ${last}; return [s.panelOpen, s.pick]; })()`)));
  // A group's gear chosen: the sheet down while choosing, back on Done, gear added or not.
  for (const add of [false, true]) {
    await ev(`__hit(document.querySelector('#left .pills .pill[data-t="group"]')); 1`);
    await until(`!![...${P}?.querySelectorAll('.rbody button') || []].find((b) => b.textContent.startsWith('Choose gear'))`, 3000);
    await ev(`[...${P}.querySelectorAll('.rbody button')].find((b) => b.textContent.startsWith('Choose gear')).click(); 1`);
    check(`a group's gear${add ? ', one added' : ''}: the sheet down`, await until(`(() => { const s = ${last}; return !s.panelOpen && s.pick !== ''; })()`, 3000));
    if (add) await ev(`__hit(document.querySelector('#left .chip[data-t="gear"]:not(.member)') || document.querySelector('#left [data-t="gear"]')); 1`);
    await app('end_pick');
    check(`...Done: the sheet back`, await until(`(() => { const s = ${last}; return s.panelOpen && s.pick === ''; })()`, 3000),
          JSON.stringify(await ev(`(() => { const s = ${last}; return [s.panelOpen, s.pick, s.title]; })()`)));
  }
  await app('panel', '0');
  await until(`(() => { const s = window.__posts.filter((p) => p.type === 'state'); return !s[s.length - 1].panelOpen; })()`);
  await ev(`document.querySelector('#left .scr').click(); 1`);
  check('...a click on the pedal’s screen: the sheet, its screen at the top', await until(`(() => { const s = window.__posts.filter((p) => p.type === 'state');
    return s[s.length - 1].panelOpen && s[s.length - 1].title === 'Screen' && ${P}.querySelector('.rbody .title')?.textContent === 'Screen'; })() && ${drawnIn(P, 'screenbig')}`, 5000));
  await app('panel', '0');
  check('...the sheet swiped away: closed', await until(`(() => { const s = window.__posts.filter((p) => p.type === 'state'); return !s[s.length - 1].panelOpen; })()`));

  // What the app's sheet covers at the bottom (icapBelow): as much room at the end of the left,
  // where it was scrolled kept.
  const room = `(() => { const l = document.getElementById('left'); return [l.scrollHeight, l.scrollTop]; })()`;
  await send('Emulation.setDeviceMetricsOverride', { width: 1000, height: 500, deviceScaleFactor: 1, mobile: false });   // (the left longer than the window)
  await sleep(300);
  await ev(`document.getElementById('left').scrollTop = 40; 1`);
  const [h0, t0] = await ev(room);
  await ev(`icapBelow(300); 1`);
  await sleep(400);
  const [h1, t1] = await ev(room);
  check('the sheet up (--below 300px): the left 300px longer, scrolled where it was', h1 - h0 >= 299 && h1 - h0 <= 301 && t1 === t0, `${h0},${t0} -> ${h1},${t1}`);
  await ev(`icapBelow(0); 1`);
  await sleep(600);
  const [h2] = await ev(room);
  check('...gone: as long as before', Math.abs(h2 - h0) <= 1, `${h0} -> ${h2}`);
  await send('Emulation.setDeviceMetricsOverride', { width: 1000, height: 800, deviceScaleFactor: 1, mobile: false });

  // A phone on its side: a short window, one section at a time; of the page's bar only its tabs.
  await send('Emulation.setDeviceMetricsOverride', { width: 852, height: 393, deviceScaleFactor: 1, mobile: false });
  check('on its side: the short layout', await until(`document.querySelector('.app').classList.contains('short')`));
  check('...its tabs shown', await until(`(() => { const t = document.querySelector('#left .bar .shorttabs');
    return !!t && t.getBoundingClientRect().height > 0 && t.querySelectorAll('.tab').length >= 3; })()`));
  check('...and nothing else of the bar', await ev(`[...document.querySelector('#left .bar').children]
    .filter((c) => !c.classList.contains('shorttabs')).every((c) => getComputedStyle(c).display === 'none')`));
  await ev(`__hit([...document.querySelectorAll('#left .shorttabs .tab')].find((t) => /gear/i.test(t.textContent)))`);
  check('...a tab chooses the section', await until(`!!document.querySelector('#left .band.on') &&
    /gear/i.test(document.querySelector('#left .band.on').textContent)`));
  await send('Emulation.setDeviceMetricsOverride', { width: 1000, height: 800, deviceScaleFactor: 1, mobile: false });
  check('upright again: the bar gone', await until(`getComputedStyle(document.querySelector('#left .bar')).display === 'none'`));

  if (SHOTS) {
    const shot = await send('Page.captureScreenshot', { format: 'png' });
    writeFileSync(join(SHOTS, 'app-main.png'), Buffer.from(shot.result.data, 'base64'));
  }

  // The rigs as the app keeps them (RigFolder.swift: files, never the page's storage). The page
  // is handed them before it starts; this page's localStorage still holds the rigs above
  // ("Night rig"), which mustn't be read.
  const rig = JSON.parse(await ev(`(() => { const r = JSON.parse(localStorage.getItem('icapn-rigs')); return localStorage.getItem('icapn-rig:' + r.current); })()`));
  rig.name = 'Seeded rig';
  rig.editor.id = 'seedrig1';
  const seed = { rigs: { seedrig1: JSON.stringify(rig, null, 2) }, index: JSON.stringify({ current: 'seedrig1', order: ['seedrig1'] }), cloud: true };
  await send('Page.addScriptToEvaluateOnNewDocument', { source: `window.__rigPosts = [];
    window.webkit = { messageHandlers: { icapRigs: { postMessage: (m) => window.__rigPosts.push(m) } } };
    window.icapRigSeed = ${JSON.stringify(seed)};` });
  await send('Page.navigate', { url: `http://127.0.0.1:${srv.port}/web/editor/app/` });
  check('rigs from the app: the editor loads', await until(`!!document.querySelector('#left .sw')`, 20000));
  s = await state();
  check('...the rig the app handed it', s && s.rig === 'Seeded rig', s && s.rig);
  check('...and only the app’s rigs (none of this page’s storage)', s && s.rigs.length === 1, s && JSON.stringify(s.rigs));
  await app('rename', 'Cloud rig');
  check('an edit goes to the app', await until(`window.__rigPosts.some((m) => m.op === 'put' && m.id === 'seedrig1' && JSON.parse(m.text).name === 'Cloud rig')`));
  check('...not into the page’s storage', await ev(`localStorage.getItem('icapn-rig:seedrig1') === null`));
  const other = { ...rig, name: 'From the iPad', editor: { ...rig.editor, id: 'otherrig' } };
  await ev(`icapRigsUpdate(${JSON.stringify({ rigs: { otherrig: JSON.stringify(other) }, index: JSON.stringify({ current: 'seedrig1', order: ['otherrig', 'seedrig1'] }) })}); 1`);
  check('a rig added elsewhere: listed', await until(`(() => { const s = window.__posts.filter((p) => p.type === 'state'); return s[s.length - 1].rigs.length === 2; })()`));
  const changed = { ...rig, name: 'Changed on the Mac' };
  await ev(`icapRigsUpdate(${JSON.stringify({ rigs: { seedrig1: JSON.stringify(changed) } })}); 1`);
  check('the open rig changed elsewhere: shown as it is now', await until(`(() => { const s = window.__posts.filter((p) => p.type === 'state'); return s[s.length - 1].rig === 'Changed on the Mac'; })()`));
  await ev(`icapRigsUpdate({ rigs: { otherrig: null }, index: ${JSON.stringify(JSON.stringify({ current: 'seedrig1', order: ['seedrig1'] }))} }); 1`);   // (as RigFolder sends it: the index with it)
  check('a rig deleted elsewhere: gone from the list', await until(`(() => { const s = window.__posts.filter((p) => p.type === 'state'); return s[s.length - 1].rigs.length === 1; })()`));
  // What the page says goes to the app (an error: its alert; a status: its pill), not its toast.
  await app('open_text', 'not a rig');
  check('an error: to the app, marked an error', await until(`(() => { const s = window.__posts.filter((p) => p.type === 'state');
    const n = s[s.length - 1].notice; return n && n.error && /isn.t JSON/.test(n.text) && n.action === ''; })()`), JSON.stringify((await state())?.notice));
  check('...the page’s own toast not shown', await ev(`(() => { const t = document.querySelector('.notice'); return !t || getComputedStyle(t).display === 'none'; })()`));
  await app('notice_done', String((await state()).notice.id));
  check('...closed in the app: gone from the page too', await until(`(() => { const s = window.__posts.filter((p) => p.type === 'state'); return s[s.length - 1].notice === null; })()`));
  check('no page errors', errors.length === 0, errors.join(' | ').slice(0, 500));
} catch (e) {
  failed++;
  console.log('FAIL', e.message);
}
console.log(failed ? `${failed} failed` : 'all passed');
ws.close();
proc.kill();
srv.stop();
process.exitCode = failed ? 1 : 0;
exitWhenIdle();
