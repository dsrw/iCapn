// Gear that remembers its device, and the first launch (web/editor/app/gear_change.nim;
// ADVANCED-EDITOR.md, "Adding gear" and "The device"): a new user's empty rig and its Start a
// rig card (Add an iCap'n, Open an example: Clovis Comet in its place); gear added from the gear
// list says so in its panel (From the gear list, its setup notes); Change… puts another device
// in its place after saying what carries over and what's left to pick again (Undo brings it
// back); Update to the list's map adds what it lacks and keeps the user's own names unless
// ticked; gear whose device the list no longer has works on, without either.
//   node sim/editor_gear_change_selftest.mjs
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
  const { proc: chrome, ws } = await launch_chrome(CHROME, mkdtempSync(join(tmpdir(), 'icapn-change-')));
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
  rigs: () => JSON.parse(localStorage.getItem('icapn-rigs')).order.length,
  gear: () => Object.keys(__t.doc().gear || {}).filter((k) => k !== 'pedal').length,
  open: () => !!document.querySelector('.picker'),
  type(v) { const i = document.querySelector('.picker input'); i.value = v; i.dispatchEvent(new Event('input', { bubbles: true })); return 1; },
  key(k) { (document.activeElement || document.body).dispatchEvent(new KeyboardEvent('keydown', { key: k, bubbles: true, cancelable: true })); return 1; },
  heads: () => [...document.querySelectorAll('.picker h6')].map((h) => h.textContent).join('|'),
  click(sel, words) { const b = [...document.querySelectorAll(sel)].find((e) => !words || e.textContent.includes(words)); if (!b) return 0; b.click(); return 1; },
  text: (sel) => document.querySelector(sel)?.textContent ?? '',
  step: (i) => (__t.doc().controls || []).find((c) => c.kind === 'switch' && c.index === i)?.on?.press?.[0] ?? null,
  undo() { document.dispatchEvent(new KeyboardEvent('keydown', { key: 'z', metaKey: true, ctrlKey: true, bubbles: true })); return 1; },
}; 1`;

async function scenario(base) {
  const b = await browser();
  const { evaluate: ev } = b;
  const until = async (js, ms = 6000) => {
    const end = Date.now() + ms;
    for (;;) { const v = await ev(js).catch(() => false); if (v || Date.now() > end) return v; await sleep(50); }
  };
  const ready = async () => {
    await until(`typeof IcapSim !== 'undefined' && !!document.querySelector('#left .pedalhead')`, 15000);
    await ev(H);
  };
  const patch = async (fn) => {          // the rig open, changed as `fn` says (d => ...), then the page again
    await ev(`(() => { const r = JSON.parse(localStorage.getItem('icapn-rigs')); const k = 'icapn-rig:' + r.current;
      const d = JSON.parse(localStorage.getItem(k)); (${fn})(d); localStorage.setItem(k, JSON.stringify(d)); return 1; })()`);
    await b.send('Page.reload');
    await ready();
  };
  const gear = (id) => ev(`__t.click('#left [data-t="gear"][data-id="${id}"]')`);
  try {
    // A new user: an empty rig, on no device, and the card.
    await b.send('Page.navigate', { url: `${base}/web/editor/app/?engine=host` });
    await ready();
    check('the first launch: an empty rig on App (no device: the screen alone, no switches), and Start a rig',
          await until(`!!document.querySelector('#left .startcard')`) && (await ev(`__t.gear()`)) === 0 &&
          await ev(`__t.doc().editor.board.key === 'none' && !document.querySelector('#left .sw') && !!document.querySelector('#left .pedal.cpu .scr')`),
          JSON.stringify(await ev(`[__t.gear(), __t.doc().editor?.board, __t.text('#left .startcard')]`)));
    check('...Connect, Add an iCap\'n, Open an example', /Connect.*Add an iCap'n.*Open an example/.test(await ev(`__t.text('#left .startcard')`)));
    await ev(`__t.click('#left .startcard .choice', "Add an iCap'n")`);
    check('...Add an iCap\'n: Add gear, the iCap\'n first', await until(`__t.open() && /^iCap'n/.test(__t.heads())`), await ev(`__t.heads()`));
    await ev(`__t.key('Escape')`);
    await until(`!__t.open()`);
    await ev(`__t.click('#left .startcard .choice', 'Open an example')`);
    check('...Open an example: Clovis Comet, in the empty rig\'s place, drawn for its pedal',
          await until(`__t.doc().name === 'Clovis Comet' && __t.rigs() === 1 && document.querySelectorAll('#left .sws .sw').length === 10 &&
                       !document.querySelector('#left .startcard')`),
          JSON.stringify(await ev(`[__t.doc().name, __t.rigs(), document.querySelectorAll('#left .sws .sw').length]`)));

    // Sections with nothing in them folded; something added to one opens it.
    const band = (name) => `[...document.querySelectorAll('#left .bandhead')].find((h) => h.querySelector('h6')?.textContent === '${name}')`;
    check('...its groups (none): folded, saying so', await ev(`${band('Groups')}.classList.contains('shut') &&
          ${band('Groups')}.querySelector('.said')?.textContent === 'none'`), await ev(`${band('Groups')}.outerHTML`));
    await patch(`(d) => { for (const k of Object.keys(d.gear)) if (k !== 'pedal') delete d.gear[k];
      d.controls = (d.controls || []).filter((c) => c.kind === 'switch' && !JSON.stringify(c).includes('"gear"')); d.groups = []; }`);
    check('...no gear: folded', await until(`${band('Gear')}?.classList.contains('shut') && !document.querySelector('#left .chips')`),
          await ev(`${band('Gear')}?.outerHTML`));
    await ev(`${band('Gear')}.click(); 1`);
    check('...opened (empty): No gear yet', await until(`/No gear yet/.test(__t.text('#left .chips'))`));
    await ev(`${band('Gear')}.click(); 1`);
    await until(`${band('Gear')}.classList.contains('shut')`);

    // A Helix from the gear list, used by two switches.
    await ev(`__t.click('.bar .btn', '+ Gear')`);
    await until(`__t.open()`);
    await ev(`__t.type('line 6 helix'); __t.key('Enter')`);
    const hid = await until(`Object.entries(__t.doc().gear).find(([k, g]) => g.device === 'helix')?.[0]`);
    check('...the gear, folded while it had none, opened by the Helix added', await until(`!${band('Gear')}.classList.contains('shut') &&
          !!document.querySelector('#left .chips [data-t="gear"]')`), await ev(`${band('Gear')}.outerHTML`));
    check('a Helix added from the gear list remembers it (device: "helix")', !!hid, JSON.stringify(await ev(`Object.values(__t.doc().gear).map((g) => [g.name, g.device])`)));
    await patch(`(d) => { d.controls = (d.controls || []).filter((c) => !(c.kind === 'switch' && (c.index === 7 || c.index === 8)));
      d.controls.push({ kind: 'switch', index: 7, on: { press: [{ op: 'pick', gear: '${hid}', part: 'preset', option: '01b' }] } },
                      { kind: 'switch', index: 8, on: { press: [{ op: 'toggle', gear: '${hid}', part: 'looper' }] } }); }`);
    await gear(hid);
    check('its panel: From the gear list, the Helix, Detailed, its setup notes, Change…',
          await until(`/From the gear list/.test(__t.text('.fromlist')) && /Line 6 Helix/.test(__t.text('.fromlist')) &&
                       /Detailed/.test(__t.text('.fromlist')) && /MIDI PC Receive/.test(__t.text('.fromlist p.notes')) &&
                       /Change…/.test(__t.text('.fromlist'))`), await ev(`__t.text('.fromlist').slice(0, 200)`));
    check('...no Update while it\'s as the list has it', !/Update to the list/.test(await ev(`__t.text('.fromlist')`)));
    await ev(`__t.click('.fromlist .btn', 'Change…')`);
    check('Change…: Add gear to change it, no starters, not the Helix itself',
          await until(`__t.open() && /Change “Helix” to/.test(__t.text('.picker h3')) && !/Set it up yourself/.test(__t.heads())`), await ev(`__t.heads()`));
    await ev(`__t.type('hx stomp'); __t.key('Enter')`);
    check('...the HX Stomp: what it does, before it does it', await until(`/Replace Helix with Line 6 HX Stomp/.test(__t.text('.dialog.change h3'))`),
          await ev(`__t.text('.dialog.change')`));
    const said = await ev(`__t.text('.dialog.change')`);
    check('...its name becomes the HX Stomp\'s, channel stays; Preset carried over; Looper not on it, switch 8 to pick again',
          /called “HX Stomp”/.test(said) && /Channel 1 stays/.test(said) && /Carried over: Preset/.test(said) && /Not on the HX Stomp: Looper/.test(said) &&
          /To pick again/.test(said) && /Footswitch 8/.test(said), said);
    check('...nothing changed yet', (await ev(`__t.doc().gear['${hid}'].device`)) === 'helix');
    await ev(`__t.click('.dialog.change .btn', 'Replace')`);
    check('Replace: the HX Stomp, switch 7\'s preset its 01B, switch 8\'s looper to pick again',
          await until(`__t.doc().gear['${hid}'].device === 'line6_hx_stomp' && __t.doc().gear['${hid}'].name === 'HX Stomp' &&
                       __t.step(7).option === 'p01b' && __t.step(8).part === ''`),
          JSON.stringify(await ev(`[__t.doc().gear['${hid}'].device, __t.step(7), __t.step(8)]`)));
    await ev(`__t.undo()`);
    check('...Undo: the Helix again, its looper picked', await until(`__t.doc().gear['${hid}'].device === 'helix' && __t.step(8).part === 'looper'`),
          JSON.stringify(await ev(`[__t.doc().gear['${hid}'].device, __t.step(8)]`)));

    // The user's own changes, with the list's map as it was: nothing to update.
    check('...its fingerprint of the list\'s map (device_hash)', /^[0-9a-f]{8}$/.test(await ev(`__t.doc().gear['${hid}'].device_hash`)));
    await patch(`(d) => { const g = d.gear['${hid}']; g.actions = g.actions.filter((a) => a.id !== 'tap');
      g.lists.find((l) => l.id === 'snapshot').name = 'Snap'; }`);
    await gear(hid);
    check('a part deleted and one renamed, the list\'s map unchanged: no Update', await until(`/From the gear list/.test(__t.text('.fromlist'))`) &&
          !/Update to the list/.test(await ev(`__t.text('.fromlist')`)), await ev(`__t.text('.fromlist')`));
    // The list's map changed since (its fingerprint another): one action it lacks, a list renamed by the user.
    await patch(`(d) => { d.gear['${hid}'].device_hash = '00000000'; }`);
    await gear(hid);
    check('a part it lacks and one renamed: Update to the list\'s map… (1 new, 1 differ)',
          await until(`/Update to the list's map… \\(1 new, 1 differ\\)/.test(__t.text('.fromlist'))`), await ev(`__t.text('.fromlist')`));
    await ev(`__t.click('.fromlist .btn', 'Update to the list')`);
    check('...what would change: Tap tempo ticked, Snapshot (named “Snap” here) not',
          await until(`!!document.querySelector('.dialog.change .uitem')`) &&
          await ev(`(() => { const r = [...document.querySelectorAll('.dialog.change .uitem')].map((l) => [l.textContent, l.querySelector('input').checked]);
            return r.length === 2 && r.some(([t, c]) => /Tap tempo/.test(t) && c) && r.some(([t, c]) => /Snapshot/.test(t) && /“Snap” here/.test(t) && !c); })()`),
          await ev(`__t.text('.dialog.change')`));
    await ev(`__t.click('.dialog.change .btn', 'Update')`);
    check('...Update: Tap tempo back, the user\'s Snap kept (theirs now: not offered again), nothing more to update',
          await until(`!document.querySelector('.dialog.change') && __t.doc().gear['${hid}'].actions.some((a) => a.id === 'tap') &&
                       __t.doc().gear['${hid}'].lists.find((l) => l.id === 'snapshot').name === 'Snap' &&
                       !/Update to the list/.test(__t.text('.fromlist'))`),
          JSON.stringify(await ev(`[__t.text('.fromlist')]`)));

    // A device the list no longer has: it works on, without Change… or Update.
    await patch(`(d) => { d.gear['${hid}'].device = 'no_such_device'; }`);
    await gear(hid);
    check('a device the list no longer has: said, no Change… or Update', await until(`/no longer has it/.test(__t.text('.fromlist'))`) &&
          !(await ev(`/Change…|Update/.test(__t.text('.fromlist'))`)), await ev(`__t.text('.fromlist')`));

    // Gear set up by hand: Find it in the gear list…
    await ev(`__t.click('.bar .btn', '+ Gear')`);
    await until(`__t.open()`);
    await ev(`__t.click('.picker .prow.starter', 'Looper')`);
    await until(`/Set up by hand/.test(__t.text('.fromlist'))`);
    await ev(`__t.click('.fromlist a.find')`);
    check('gear set up by hand: Find it in the gear list… changes it', await until(`__t.open() && /Change “Looper” to/.test(__t.text('.picker h3'))`),
          await ev(`__t.text('.picker h3')`));
    await ev(`__t.key('Escape'); __t.key('Escape')`);
    check('no errors on the page', b.errors.length === 0, b.errors.join('\n'));
  } finally { b.close(); }
}

const srv = await serve(ROOT);
try { await scenario(`http://127.0.0.1:${srv.port}`); } finally { srv.stop(); }
console.log(failed ? `${failed} FAILED` : 'all passed');
process.exitCode = failed ? 1 : 0;
exitWhenIdle();
