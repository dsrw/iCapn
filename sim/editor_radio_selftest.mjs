// The editor's radio groups (ADVANCED-EDITOR.md: a few short, fixed choices are buttons, not a
// menu), each clicked and what it writes checked in the rig. Steps: Set a knob or number's value
// (A number, Step by, From a knob… picked on the left, its Range's ends), Send MIDI's message, If…'s is on / is off,
// is at least / is below, held (the hold time / its own), Clear LEDs (All of them, One… picked on
// the drawing), Start / Stop / Continue, Apply group (a group / From a list…), Set an LED's
// color (A color, Off, From a knob…) and brightness. Panels: a switch's Hold and its LED's dim level, a state's brightness, an expression
// pedal's Range and Curve, Screen's Status and MIDI log, the rig's When it hears; a − or + held, drawn as it goes.
//   node sim/editor_radio_selftest.mjs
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

async function browser() {
  const { proc: chrome, ws } = await launch_chrome(CHROME, mkdtempSync(join(tmpdir(), 'icapn-radio-')));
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
  await send('Emulation.setDeviceMetricsOverride', { width: 1400, height: 1000, deviceScaleFactor: 1, mobile: false });
  const evaluate = async (js) => {
    const r = await send('Runtime.evaluate', { expression: js, returnByValue: true, awaitPromise: true });
    if (r.result?.exceptionDetails) throw new Error(r.result.exceptionDetails.exception?.description ?? 'error');
    return r.result?.result?.value;
  };
  return { send, evaluate, errors, close: () => { ws.close(); chrome.kill(); } };
}

const GEAR = {
  amp: { name: 'Amp', channel: 1, toggles: [{ id: 'boost', name: 'Boost', cc: 20 }],
         knobs: [{ id: 'gain', name: 'Gain', cc: 21 }],
         lists: [{ id: 'ch', name: 'Channel', send: 'pc', options: [{ id: 'clean', name: 'Clean', value: 0 }, { id: 'lead', name: 'Lead', value: 1 }] }] },
  amp2: { name: 'Bass', channel: 2, knobs: [{ id: 'level', name: 'Level', cc: 7 }] },
  pads: { name: 'Pads', channel: 10, pads: [{ id: 'a1', name: 'A1', note: 36 }, { id: 'a2', name: 'A2', note: 37 }] },
  lab: { name: 'MiniLab 3', channel: 1, pad_channel: 10, controller: 'minilab3', encoding: 'relative',
         pads: [{ id: 'p1', name: 'Pad 1', note: 36 }, { id: 'p2', name: 'Pad 2', note: 37 }] },
};
const STEPS = [
  { op: 'knob', gear: 'amp', part: 'gain', value: 64 },
  { op: 'send', channel: 1, midi: [{ cc: 20, value: 127 }] },
  { op: 'if', cond: { on: 'amp', part: 'boost' }, then: [] },
  { op: 'if', cond: { ge: [{ knob: 'amp', part: 'gain' }, 64] }, then: [] },
  { op: 'if', cond: { held: true }, then: [] },
  { op: 'clear_lights' },
  { op: 'transport', message: 'start' },
  { op: 'apply', group: 'grp' },
  { op: 'light', switch: 1, color: 2 },
];
const CONTROLS = [
  { kind: 'switch', index: 1, label: 'ALL', on: { press: STEPS } },
  { kind: 'switch', index: 2, label: 'BST', on: { press: [{ op: 'toggle', gear: 'amp', part: 'boost' }] },
    light: { when: { on: 'amp', part: 'boost' }, color: 1 } },
  // (its light If… as written, though the same as following its press but for its level written out)
  { kind: 'switch', index: 4, label: 'IF', on: { press: [{ op: 'toggle', gear: 'amp', part: 'boost' }] },
    light: { when: { on: 'amp', part: 'boost' }, color: 2, level: 100 } },
  // (the MiniLab's pads the pedal plays: one with states of its own, one plain)
  { kind: 'pad', gear: 'lab', part: 'p1', on: { press: [{ op: 'toggle', gear: 'amp', part: 'boost' }] },
    light: { when: { on: 'amp', part: 'boost' }, color: 4 } },
  { kind: 'pad', gear: 'lab', part: 'p2', state_from: 'internal', on: { press: [{ op: 'next', gear: 'pedal', part: 'labp2' }] },
    states: [{ id: 'off', name: 'Off', color: 5, dim: true }, { id: 'on', name: 'On', color: 5 }] },
  { kind: 'switch', index: 5, label: 'PAD', on: { press: [{ op: 'send', channel: 1, midi: [{ cc: 30, value: 127 }] }] } },
  { kind: 'switch', index: 3, label: 'ST', state_from: 'internal', on: { press: [{ op: 'next', gear: 'pedal', part: 'sw3' }] },
    states: [{ id: 'off', name: 'Off', color: 3, dim: true }, { id: 'on', name: 'On', color: 3 }] },
];

const H = `window.__t = {
  doc() { const r = JSON.parse(localStorage.getItem('icapn-rigs')); return JSON.parse(localStorage.getItem('icapn-rig:' + r.current)); },
  hit(el) {
    const o = { bubbles: true, cancelable: true, button: 0 };
    el.dispatchEvent(new PointerEvent('pointerdown', o));
    window.dispatchEvent(new PointerEvent('pointerup', o));
    el.dispatchEvent(new MouseEvent('click', o));
    return 1;
  },
  ctl: (i) => __t.doc().controls.find((c) => c.kind === 'switch' && c.index === i),
  step: (n) => __t.ctl(1).on.press[n - 1],
  // Step n's (top-level, 1 based) radio group choice whose words are these: clicked (once drawn again).
  steps: () => [...document.querySelectorAll('.rbody div.step')].filter((x) => !x.parentElement.closest('div.step')),
  frames: () => new Promise((r) => requestAnimationFrame(() => requestAnimationFrame(r))),
  async pick(n, words) { await __t.frames(); const b = [...__t.steps()[n - 1].querySelectorAll('.seg > button')].find((e) => e.textContent.trim() === words);
    if (!b) return 'no ' + words; b.click(); return 1; },
  // A radio group (by its label) choice.
  async seg(aria, words) { await __t.frames(); const g = [...document.querySelectorAll('.seg')].find((e) => e.getAttribute('aria-label') === aria);
    if (!g) return 'no group ' + aria; const b = [...g.querySelectorAll(':scope > button')].find((e) => e.textContent.trim() === words || e.textContent.trim().startsWith(words + ' ('));
    if (!b) return 'no ' + words; b.click(); return 1; },
  on: (aria) => [...document.querySelectorAll('.seg')].find((e) => e.getAttribute('aria-label') === aria)?.querySelector(':scope > .on')?.textContent.trim() ?? '',
}; 1`;

async function scenario(base) {
  const b = await browser();
  const { evaluate: ev } = b;
  const until = async (js, ms = 4000) => {
    const end = Date.now() + ms;
    for (;;) { const v = await ev(js).catch(() => false); if (v || Date.now() > end) return v; await sleep(50); }
  };
  const J = async (js) => JSON.stringify(await ev(js));
  const sw = async (i) => { await ev(`__t.hit(document.querySelector('#left .sw[data-id="${i}"]'))`); await sleep(250); };
  const left = async (q) => { await ev(`__t.hit(document.querySelector('${q}'))`); await sleep(250); };
  try {
    await b.send('Page.navigate', { url: `${base}/web/editor/app/?example` });
    await until(`!!document.querySelector('#left .sw')`, 15000);
    await ev(`(() => { const r = JSON.parse(localStorage.getItem('icapn-rigs')); const k = 'icapn-rig:' + r.current;
      const was = JSON.parse(localStorage.getItem(k));
      const d = { icapn: 1, name: 'Radio rig', gear: ${JSON.stringify(GEAR)}, controls: ${JSON.stringify(CONTROLS)},
                  groups: { grp: { name: 'Lead', sets: { amp: { boost: true } } } },
                  on_midi: [{ event: 'note', cases: [{ match: 60, do: [] }], channel: 2 }], editor: was.editor };
      localStorage.setItem(k, JSON.stringify(d)); return 1; })()`);
    await b.send('Page.reload');
    await until(`!!document.querySelector('#left .sw[data-id="1"]')`, 15000);
    await ev(H);
    await ev(`document.querySelector('.bar .seg .btn.pick').click(); 1`);
    await sleep(200);
    await sw(1);

    // Set a knob or number: A number, Step by, From a knob… (picked on the left).
    check('Set a knob: A number chosen, with its − and +', await until(`!!__t.steps()[0].querySelector('.seg .segnum.on .stepper')`));
    await ev(`__t.pick(1, 'Step by')`);
    check('...Step by: adds 1 to it', await until(`JSON.stringify(__t.step(1).value) === '{"add":[{"knob":"amp","part":"gain"},1]}'`), await J(`__t.step(1).value`));
    await ev(`__t.pick(1, 'A number')`);
    check('...A number again: 64', await until(`__t.step(1).value === 64`), await J(`__t.step(1).value`));
    await ev(`__t.pick(1, 'From a knob…')`);
    await sleep(150);
    await left('#left [data-t="gear"][data-id="amp2"]');
    check('...From a knob…, Bass picked: its Level', await until(`JSON.stringify(__t.step(1).value) === '{"knob":"amp2","part":"level"}'`), await J(`__t.step(1).value`));
    check('...named on its button', await until(`[...__t.steps()[0].querySelectorAll('.seg > button')].some((e) => e.textContent.trim() === 'From Bass')`));

    await ev(`__t.seg('Step 1: high end', 'Set…')`);
    check('...At 127, Set…: a step in (126), the knob\'s travel spread over 0–126', await until(`JSON.stringify(__t.step(1).value) === '{"scale":[{"knob":"amp2","part":"level"},0,126]}'`), await J(`__t.step(1).value`));
    check('...its number in its button, with − and +', await until(`!!document.querySelector('.seg[aria-label="Step 1: high end"] .segnum.on .stepper')`));
    await ev(`__t.seg('Step 1: low end', 'Set…')`);
    check('...At 0, Set… too: a step in (1), both ends in the scale', await until(`JSON.stringify(__t.step(1).value) === '{"scale":[{"knob":"amp2","part":"level"},1,126]}' && !!document.querySelector('.seg[aria-label="Step 1: low end"] .segnum.on')`), await J(`__t.step(1).value`));
    await ev(`__t.seg('Step 1: low end', '0')`);
    await ev(`__t.seg('Step 1: high end', '127')`);
    check('...both ends the knob\'s own (0, 127): as it is, no scale', await until(`JSON.stringify(__t.step(1).value) === '{"knob":"amp2","part":"level"}'`), await J(`__t.step(1).value`));

    // Send MIDI: the message's kind.
    await ev(`__t.pick(2, 'Program Change')`);
    check('Send MIDI: Program Change', await until(`__t.step(2).midi[0].pc !== undefined`), await J(`__t.step(2).midi`));

    // If…: is on / is off; is at least / is below; held: the hold time / its own.
    await ev(`__t.pick(3, 'is off')`);
    check('If…: is off', await until(`JSON.stringify(__t.step(3).cond) === '{"not":{"on":"amp","part":"boost"}}'`), await J(`__t.step(3).cond`));
    await ev(`__t.pick(4, 'is below')`);
    check('If…: is below', await until(`JSON.stringify(__t.step(4).cond) === '{"not":{"ge":[{"knob":"amp","part":"gain"},64]}}'`), await J(`__t.step(4).cond`));
    await ev(`__t.pick(5, 'Its own')`);
    check('If… held: Its own: a time of its own', await until(`typeof __t.step(5).cond.held === 'number'`), await J(`__t.step(5).cond`));
    await ev(`__t.pick(5, 'The hold time (1 s)')`);
    check('...The hold time again', await until(`__t.step(5).cond.held === true`), await J(`__t.step(5).cond`));

    // Clear LEDs: One… picked on the drawing, then All of them.
    await ev(`__t.pick(6, 'One…')`);
    await sleep(150);
    await sw(2);
    check('Clear LEDs: One…, footswitch 2 picked', await until(`__t.step(6).switch === 2`), await J(`__t.step(6)`));
    await ev(`__t.pick(6, 'All of them')`);
    check('...All of them: no switch', await until(`__t.step(6).switch === undefined`), await J(`__t.step(6)`));

    // Start / Stop / Continue.
    await ev(`__t.pick(7, 'Stop')`);
    check('Start / Stop / Continue: Stop', await until(`__t.step(7).message === 'stop'`), await J(`__t.step(7)`));

    // Apply group: From a list… (Amp's Channel), then a group picked on the left.
    await ev(`__t.pick(8, 'From a list…')`);
    await sleep(150);
    await left('#left [data-t="gear"][data-id="amp"]');
    check('Apply group: From a list…, Amp: its Channel', await until(`JSON.stringify(__t.step(8).group) === '{"option":"amp","part":"ch"}'`), await J(`__t.step(8).group`));
    await ev(`__t.pick(8, 'A group…')`);
    await sleep(150);
    await left('#left [data-t="group"][data-id="grp"]');
    check('...a group again: Lead', await until(`__t.step(8).group === 'grp'`), await J(`__t.step(8).group`));

    // Set an LED: brightness from a knob, then a number (100%: nothing written).
    await ev(`(() => { const r = __t.steps()[8].querySelectorAll('.lsrow')[2]; [...r.querySelectorAll('.seg > button')].find((e) => /From a knob/.test(e.textContent)).click(); return 1; })()`);
    await sleep(150);
    await left('#left [data-t="gear"][data-id="amp"]');
    check('Set an LED: brightness From a knob…, Amp: its Gain', await until(`JSON.stringify(__t.step(9).level) === '{"knob":"amp","part":"gain"}'`), await J(`__t.step(9)`));
    await ev(`__t.pick(9, 'A number')`);
    check('...A number: 100% (nothing written)', await until(`__t.step(9).level === undefined`), await J(`__t.step(9)`));

    // Set an LED's color: Off, From a knob…, then A color again (each its own choice).
    await ev(`__t.pick(9, 'Off')`);
    check('Set an LED: color Off', await until(`__t.step(9).color === 'off'`), await J(`__t.step(9)`));
    await ev(`__t.pick(9, 'A color')`);
    check('...A color from Off', await until(`typeof __t.step(9).color === 'number'`), await J(`__t.step(9)`));
    await ev(`(async () => { await __t.frames(); const r = __t.steps()[8].querySelectorAll('.lsrow')[1]; [...r.querySelectorAll('.seg > button')].find((e) => /From a knob/.test(e.textContent)).click(); return 1; })()`);
    await sleep(150);
    await left('#left [data-t="gear"][data-id="amp"]');
    check('...From a knob…: a palette number from Amp\'s Gain', await until(`JSON.stringify(__t.step(9).color) === '{"palette":{"knob":"amp","part":"gain"}}'`), await J(`__t.step(9)`));
    await ev(`__t.pick(9, 'A color')`);
    check('...A color from a knob', await until(`typeof __t.step(9).color === 'number'`), await J(`__t.step(9)`));

    // Footswitch 2: Hold, its LED's dim level.
    await sw(2);
    await ev(`__t.seg('Hold', 'Run steps')`);
    check('Hold: Run steps', await until(`__t.on('Hold') === 'Run steps'`), await ev(`__t.on('Hold')`));
    await ev(`__t.seg('Hold', 'None')`);
    check('...None', await until(`__t.on('Hold') === 'None'`));
    check('LED dim level: only The rig\'s and Another color', await until(`[...document.querySelectorAll('.seg[aria-label="Its LED dim level"] > *')].map((e) => e.textContent.replace(/ \\(.*/, '')).join('|') === "The rig's|Another color"`),
          await ev(`document.querySelector('.seg[aria-label="Its LED dim level"]')?.textContent`));
    await ev(`__t.seg('Its LED dim level', 'Another color')`);
    check('...Another color: its own color (kept as a level), at the rig\'s', await until(`JSON.stringify(__t.ctl(2).light.off) === JSON.stringify({ level: __t.doc().display?.off_level ?? 10 }) || (typeof __t.ctl(2).light.off?.level === 'number' && __t.ctl(2).light.off.color === undefined)`), await J(`__t.ctl(2).light`));
    check('...its color picked in the swatches', await until(`document.querySelectorAll('.swatches').length === 2 && !!document.querySelectorAll('.swatches')[1].querySelector('.swatch.on[title="Off color 1"]')`));
    await ev(`(async () => { await __t.frames(); document.querySelectorAll('.swatches')[1].querySelector('[title="Off color 3"]').click(); })()`);
    check('...another color: it and the level', await until(`__t.ctl(2).light.off?.color === 3 && typeof __t.ctl(2).light.off?.level === 'number'`), await J(`__t.ctl(2).light`));
    await ev(`(async () => { await __t.frames(); document.querySelectorAll('.swatches')[1].querySelector('[title="Off color 1"]').click(); })()`);
    check('...its own color again: a level', await until(`__t.ctl(2).light.off && __t.ctl(2).light.off.color === undefined`), await J(`__t.ctl(2).light`));
    await ev(`__t.seg('Its LED dim level', "The rig's")`);
    check('...The rig\'s: no off of its own', await until(`__t.ctl(2).light.off === undefined`), await J(`__t.ctl(2).light`));

    // Lights when: While Amp is on / is off (Boost its only toggle), While pressed, Always, If… last.
    check('Lights when: its choices, If… last', await until(`[...document.querySelector('select[aria-label="Lights when"]').options].map((o) => o.text).join('|') === 'While Amp is on|While Amp is off|While pressed|Always|If…'`),
          await ev(`[...document.querySelector('select[aria-label="Lights when"]').options].map((o) => o.text).join('|')`));
    await ev(`(() => { const s = document.querySelector('select[aria-label="Lights when"]'); s.value = 'first_off'; s.dispatchEvent(new Event('change', { bubbles: true })); return 1; })()`);
    check('...While Amp is off: lit while its toggle is off', await until(`JSON.stringify(__t.ctl(2).light.when) === '{"not":{"on":"amp","part":"boost"}}' && document.querySelector('select[aria-label="Lights when"]').value === 'first_off'`), await J(`__t.ctl(2).light`));
    await ev(`(() => { const s = document.querySelector('select[aria-label="Lights when"]'); s.value = 'first'; s.dispatchEvent(new Event('change', { bubbles: true })); return 1; })()`);
    await until(`JSON.stringify(__t.ctl(2).light.when) === '{"on":"amp","part":"boost"}'`);

    // Footswitch 5: State, Follows a pad (the computer's color for it), picked on the left, which under it.
    await sw(5);
    await ev(`(async () => { await __t.frames(); document.querySelector('.seg.statefrom .pick').click(); })()`);
    await sleep(150);
    await left('#left [data-t="gear"][data-id="pads"]');
    await ev(`(async () => { await __t.frames(); const s = document.querySelector('select[aria-label="Which"]'); s.value = 'a2'; s.dispatchEvent(new Event('change', { bubbles: true })); })()`);
    check('State: Follows a pad (Pads · A2), lit in its color', await until(`JSON.stringify(__t.ctl(5).light) === '{"pad":"pads","part":"a2"}' && __t.ctl(5).state_from === 'follows'`), await J(`__t.ctl(5)`));
    check('...its steps kept', await until(`__t.ctl(5).on.press.length === 1 && __t.ctl(5).on.press[0].op === 'send'`), await J(`__t.ctl(5).on`));
    check('...its LED: one line, no Lights when or colors', await until(`!document.querySelector('select[aria-label="Lights when"]') && /the color the computer sends Pads · A2/.test(document.querySelector('.rbody').textContent) && document.querySelectorAll('.swatches').length === 0`),
          await ev(`document.querySelector('select[aria-label="Lights when"]') ? 'Lights when shown' : document.querySelector('.rbody').textContent.slice(0, 400)`));
    await ev(`__t.seg('State', 'None')`);
    check('...None: no LED of its own', await until(`__t.ctl(5).light === undefined`), await J(`__t.ctl(5)`));
    // The MiniLab's pads (the pedal plays and colors them): not gear to follow, but picked as controls.
    await ev(`(async () => { await __t.frames(); document.querySelector('.seg.statefrom .pick').click(); })()`);
    await sleep(150);
    check('...the MiniLab\'s pads offered as controls on the drawing', await until(`document.querySelector('#left .padc[data-id="lab/p1"]')?.classList.contains('target') && document.querySelector('#left .padc[data-id="lab/p2"]')?.classList.contains('target')`));
    await left('#left .padc[data-id="lab/p2"]');
    check('...a MiniLab pad with states: followed', await until(`__t.ctl(5)?.states?.length === 2 && JSON.stringify(__t.ctl(5).states).includes('"pad_lab_p2"')`), await J(`__t.ctl(5)`));
    await ev(`__t.seg('State', 'None')`);
    await until(`!__t.ctl(5)?.states`);
    await ev(`(async () => { await __t.frames(); document.querySelector('.seg.statefrom .pick').click(); })()`);
    await sleep(150);
    await left('#left .padc[data-id="lab/p1"]');
    check('...a MiniLab pad without states: mirrored', await until(`!!__t.ctl(5)?.same_as`), await J(`__t.ctl(5)`));

    // A − or + held: what it changes drawn as it goes (the dim level's dot), committed once when let go.
    await sw(2);
    await ev(`__t.seg('Its LED dim level', 'Another color')`);
    await until(`__t.ctl(2).light.off?.level !== undefined`);
    const lv0 = await ev(`__t.ctl(2).light.off.level`);
    const dot = `document.querySelector('.offlab .pswatch')?.style.background`;
    const dot0 = await ev(dot);
    await ev(`(async () => { await __t.frames(); document.querySelector('[aria-label="Its LED dim level, set up"]').dispatchEvent(new PointerEvent('pointerdown', { bubbles: true, cancelable: true, button: 0 })); })()`);
    await sleep(1100);
    const held = await ev(`({ box: Number(document.querySelector('[aria-label="Its LED dim level, set"]').value), dot: ${dot}, stored: __t.ctl(2).light.off.level })`);
    check('held +: the dot follows the level as it goes', held.box > lv0 + 3 && held.dot !== dot0, JSON.stringify({ lv0, dot0, held }));
    check('...nothing committed yet', held.stored === lv0, JSON.stringify(held));
    await ev(`window.dispatchEvent(new PointerEvent('pointerup', { bubbles: true, button: 0 })); 1`);
    check('...let go: committed', await until(`__t.ctl(2).light.off.level === Number(document.querySelector('[aria-label="Its LED dim level, set"]').value) && __t.ctl(2).light.off.level > ${lv0}`), await J(`__t.ctl(2).light`));
    await ev(`(async () => { await __t.frames(); document.querySelector('button[title="Undo (⌘Z)"]').click(); })()`);
    check('...one Undo: back to before it was held', await until(`__t.ctl(2).light.off?.level === ${lv0}`), await J(`__t.ctl(2).light`));
    await ev(`__t.seg('Its LED dim level', "The rig's")`);
    await until(`__t.ctl(2).light.off === undefined`);

    // Footswitch 3: a state's brightness.
    await sw(3);
    await ev(`document.querySelector('.rbody .state .pswatch').click(); 1`);
    await sleep(200);
    await ev(`__t.seg('How bright', 'Set…')`);
    check('A state\'s brightness: Set… (50%)', await until(`__t.ctl(3).states[0].level === 50`), await J(`__t.ctl(3).states[0]`));
    await ev(`__t.seg('How bright', 'Full')`);
    check('...Full', await until(`__t.ctl(3).states[0].level === undefined && !__t.ctl(3).states[0].dim`), await J(`__t.ctl(3).states[0]`));

    // Footswitch 4: its LED an If…; Otherwise's Another color keeps the If (the light then the same as
    // following its press, it stays up).
    await sw(4);
    check('Footswitch 4: its LED an If…', await until(`!!document.querySelector('.iflight')`));
    await ev(`__t.seg('Its LED dim level', 'Another color')`);
    check('...Otherwise, Another color: an off look', await until(`!!__t.ctl(4).light?.off`), await J(`__t.ctl(4).light`));
    await ev(`__t.frames()`); await sleep(200);
    check('...its If still up (the light now the same as following its press)',
          (await ev(`document.querySelector('select[aria-label="Lights when"]')?.value`)) === 'cond' && await ev(`!!document.querySelector('.iflight')`),
          await ev(`document.querySelector('select[aria-label="Lights when"]')?.value`));

    // Expression pedal 1, continuous: Range, Curve.
    await left('#left [data-t="exp"][data-id="1"]');
    await ev(`[...document.querySelectorAll('.rbody .modes button')].find((e) => /Continuous/.test(e.textContent)).click(); 1`);
    await sleep(250);
    await ev(`__t.seg('Range', 'Its own')`);
    const exp = `__t.doc().controls.find((c) => c.kind === 'expression' && c.index === 1)`;
    check('Expression pedal: Range, Its own', await until(`Array.isArray(${exp}?.range)`), await J(exp));
    await ev(`__t.seg('Curve', 'Logarithmic')`);
    check('...Curve, Logarithmic', await until(`${exp}?.curve === 'logarithmic'`), await J(exp));

    // Screen: Status, MIDI log.
    await ev(`__t.hit(document.querySelector('#left .scr')); 1`);
    await sleep(300);
    await ev(`__t.seg('Status', 'Off')`);
    check('Screen: Status, Off', await until(`__t.doc().display?.status === 'off'`), await J(`__t.doc().display`));
    await ev(`__t.seg('MIDI log', 'Sent')`);
    check('...MIDI log, Sent', await until(`__t.doc().display?.log_midi === 'out'`), await J(`__t.doc().display`));

    // The rig: When it hears.
    await ev(`__t.hit(document.querySelector('#left .pedal')); 1`);
    await sleep(300);
    await ev(`__t.seg('What it hears', 'CC')`);
    check('When it hears: CC', await until(`__t.doc().on_midi[0].event === 'cc'`), await J(`__t.doc().on_midi`));
    check('...its number row says CC', await until(`[...document.querySelectorAll('.ends.hears .endlab')].map((e) => e.textContent).join('|') === 'Hears|CC|Channel'`), await ev(`[...document.querySelectorAll('.ends.hears .endlab')].map((e) => e.textContent).join('|')`));
    await ev(`__t.seg('What it hears', 'Note')`);
    check('...Note: the note\'s name by its number (60 C4)', await until(`(() => { const n = document.querySelector('.seg[aria-label="Which number"] .segnum.on'); return n?.querySelector('input')?.value === '60' && n.querySelector('.unit')?.textContent === 'C4'; })()`), await ev(`document.querySelector('.seg[aria-label="Which number"]')?.outerHTML`));
    await ev(`__t.seg('Which number', 'Any')`);
    check('...Any number', await until(`__t.doc().on_midi[0].cases[0].match === undefined`), await J(`__t.doc().on_midi`));
    await ev(`__t.seg('Which channel', 'Any')`);
    check('...Any channel', await until(`__t.doc().on_midi[0].channel === undefined`), await J(`__t.doc().on_midi`));
    await ev(`__t.seg('Which channel', 'Set…')`);
    check('...Channel, Set…: 1, with its − and +', await until(`__t.doc().on_midi[0].channel === 1 && !!document.querySelector('.seg[aria-label="Which channel"] .segnum.on .stepper')`), await J(`__t.doc().on_midi`));

    check('no errors on the page', b.errors.length === 0, b.errors.join('\n'));
  } finally { b.close(); }
}

const srv = await serve(ROOT);
try { await scenario(`http://127.0.0.1:${srv.port}`); } catch (e) { failed++; console.log('FAIL', e.stack || e); } finally { srv.stop(); }
console.log(failed ? `${failed} FAILED` : 'all passed');
process.exitCode = failed ? 1 : 0;
exitWhenIdle();
