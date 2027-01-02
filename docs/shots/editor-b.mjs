// The editor's screenshots, second half (docs/book/editor/: groups, pages, expression, rig steps,
// screen, settings, controllers, devices, connecting). Writes docs/book/images/editor/<page>-….png.
//   node docs/shots/editor-b.mjs            (ONLY=<regex> for some of them)
// Needs the built editor and simulator (web/editor/build.sh, sim/web/build.sh) and Google Chrome.
import { editor, sleep, wanted } from './lib.mjs';
import { exitWhenIdle } from '../../sim/exit-when-idle.mjs';

const S = 'editor';
const e = await editor();
const W = 1400, H = 900;

// ---- helpers -----------------------------------------------------------------------------------

// Mark one element (a JS expression in the page) so `shot` can clip to it.
async function mark(js) {
  return e.ev(`(() => { document.querySelectorAll('.shotx').forEach((x) => x.classList.remove('shotx'));
    const el = (${js}); if (!el) return false; el.classList.add('shotx'); return true; })()`);
}
async function shotOf(name, js, pad = 8, also = '') {
  if (!wanted(name)) return;
  if (!(await mark(js))) { console.log('MISSING', name, js); return; }
  await e.shot(S, name, '.shotx' + (also ? ', ' + also : ''), pad);
}
const TIP = '.info.open .tip';   // an open ⓘ's bubble, to clip along with what it's beside
// The first element matching `sel` whose text includes `words`, and its ancestor matching `up`.
const find = (sel, words, up = null) =>
  `(() => { const x = [...document.querySelectorAll(${JSON.stringify(sel)})].find((x) => x.textContent.includes(${JSON.stringify(words)}));
    return x && ${up ? `x.closest(${JSON.stringify(up)})` : 'x'}; })()`;
// A clip from the top of element `a` to the bottom of element `b` (across the panel's width).
async function shotSpan(name, a, b, pad = 8) {
  if (!wanted(name)) return;
  const r = await e.ev(`(() => { const a = (${a}), b = (${b}); if (!a || !b) return null;
    const p = document.querySelector('.right .form').getBoundingClientRect();
    const ra = a.getBoundingClientRect(), rb = b.getBoundingClientRect();
    const d = document.createElement('div'); d.className = 'shotspan';
    Object.assign(d.style, { position: 'fixed', left: p.left + 'px', top: ra.top + 'px', width: p.width + 'px',
      height: (rb.bottom - ra.top) + 'px', pointerEvents: 'none' });
    document.querySelectorAll('.shotspan').forEach((x) => x.remove());
    document.body.append(d); return 1; })()`);
  if (!r) { console.log('MISSING', name); return; }
  await e.shot(S, name, '.shotspan', pad);
  await e.ev(`document.querySelectorAll('.shotspan').forEach((x) => x.remove()); 1`);
}
const heading = (words) => find('.right .form h4, .right .form h3', words);
const lastIn = (js) => `(() => { const x = (${js}); return x && x.lastElementChild; })()`;

// Open an example, change its document in storage with `f` (a function's source, given the
// document), and open it again.
async function openWith(query, f) {
  await e.open(query);
  await e.ev(`(() => { const r = JSON.parse(localStorage.getItem('icapn-rigs')); const k = 'icapn-rig:' + r.current;
    const d = JSON.parse(localStorage.getItem(k)); (${f})(d); localStorage.setItem(k, JSON.stringify(d)); return 1; })()`);
  await e.open(query, { fresh: false });
}
const select = (t, id, m = '') => e.ev(`__t.hit(__t.item(${JSON.stringify(t)}, ${JSON.stringify(id)}), ${JSON.stringify(m)})`);
const corner = (sel) => e.ev(`(() => { const p = document.querySelector(${JSON.stringify(sel)}); const r = p.getBoundingClientRect();
  p.dispatchEvent(new MouseEvent('click', { bubbles: true, clientX: r.left + 3, clientY: r.top + 3 })); return 1; })()`);
const click = (sel, words) => e.ev(`__t.click(${JSON.stringify(sel)}, ${JSON.stringify(words ?? '')})`);
const escape = () => e.ev(`window.dispatchEvent(new KeyboardEvent('keydown', { key: 'Escape', bubbles: true })); 1`);
const tall = (h = 2200) => e.size(W, h);
const normal = () => e.size(W, H);
const settle = (ms = 400) => sleep(ms);
// Set an input (text or number) to `v`, as typing and leaving it would.
const setInput = (js, v) => e.ev(`(() => { const i = (${js}); if (!i) return 0; i.value = ${JSON.stringify(String(v))};
  i.dispatchEvent(new Event('input', { bubbles: true })); i.dispatchEvent(new Event('change', { bubbles: true })); return 1; })()`);
const setSelect = (js, v) => e.ev(`(() => { const s = (${js}); if (!s) return 0; s.value = ${JSON.stringify(String(v))};
  s.dispatchEvent(new Event('change', { bubbles: true })); return 1; })()`);
const FORM = '.right .form';
// A page's shots are taken when ONLY is unset, or names that page ("groups", "groups-radio", …).
const part = (p) => !process.env.ONLY || process.env.ONLY.includes(p) || new RegExp(process.env.ONLY).test(p + '-');

// ---- Groups ------------------------------------------------------------------------------------

if (part('groups')) {
  await e.open('?example=band-rig');
  // Play: a click on Verse applies it; its dot lights, and the gear shows what it set.
  await e.ev(`__t.setting('play')`);
  await select('group', 'verse');
  await settle(1200);
  await e.shot(S, 'groups-play', '#left .sec.band:has(.pills), #left .sec.band:has(.chips)');
  await e.ev(`__t.setting('pick')`);
  await settle();

  // A group's panel: what it sets.
  await tall(2000);
  await select('group', 'verse');
  await settle();
  await e.shot(S, 'groups-panel', FORM);
  await e.ev(`__t.info('Sets')`);
  await settle();
  await shotOf('groups-sets-info', heading('Sets'), 10, TIP);
  await escape();
  await normal();

  // A new group, its gear chosen: the banner, the gear marked, the panel.
  await click('.bar button', '+ Group');
  await settle();
  await e.shot(S, 'groups-new', FORM);
  await select('gear', 'drive');
  await settle(200);
  await select('gear', 'delay');
  await settle(200);
  await e.ev(`__t.sw(3)`);
  await settle(500);
  await e.shot(S, 'groups-choose');
  await shotOf('groups-members', `document.querySelector('.right .members')`);
  await click('.right button', 'Done');
  await settle();

  // Radio group: three footswitches, one on at a time.
  await e.open('?example=band-rig');
  await click('.bar button', '+ Group');
  await settle();
  await setInput(`document.querySelector('.right input.name')`, 'Drives');
  await settle();
  for (const i of [1, 2]) { await e.ev(`__t.sw(${i})`); await settle(250); }
  await click('.right button', 'Done');
  await settle();
  // (Applying it turns Drive on and Boost off: a radio group turns on one member at most.)
  await e.ev(`[...${find('.right .mset', 'BST')}.querySelectorAll('button')].find((b) => b.textContent === 'Off').click()`);
  await settle();
  await e.ev(`(() => { const l = [...document.querySelectorAll('.right label.field')].find((l) => l.textContent.includes('Radio group'));
    l.querySelector('input').click(); return 1; })()`);
  await settle(600);
  await e.ev(`__t.info('Radio group')`);
  await settle();
  await e.shot(S, 'groups-radio', FORM);
  await escape();
  await e.ev(`(() => { const l = [...document.querySelectorAll('.right label.field')].find((l) => l.textContent.includes('Show in status'));
    l.querySelector('input').click(); return 1; })()`);
  await settle();
  await e.ev(`__t.info('Show in status')`);
  await settle();
  await shotOf('groups-show', find('.right label.field', 'Show in status'), 10, TIP);
  await escape();

  // A footswitch that applies a group: its step.
  await e.open('?example=band-rig');
  await e.ev(`__t.sw(6)`);
  await settle();
  await shotSpan('groups-switch', `[...document.querySelectorAll('.right .form > *')].find((x) => /^State/.test(x.textContent.trim()))`,
                 find('.right .hint', 'Each press applies'));
}


// ---- Pages -------------------------------------------------------------------------------------

if (part('pages')) {
  await e.open('?example=band-rig');
  await e.shot(S, 'pages-tabs', '#left .pages');
  // A page's settings: the ✎ on its tab.
  await tall(1400);
  await e.ev(`document.querySelector('#left .pages .ptab.on .pedit').click(); 1`);
  await settle();
  await e.shot(S, 'pages-panel', FORM);
  await normal();
  // A switch that's the same on every page: Global.
  await e.ev(`__t.sw(10)`);
  await settle();
  await e.ev(`__t.info('Global')`);
  await settle();
  await shotOf('pages-global', find('.right label.field', 'Global'), 10, TIP);
  await escape();
  // The second page: what each switch does there.
  await e.ev(`__t.tab('Effects')`);
  await settle(1200);
  await e.shot(S, 'pages-effects', '#left .sec.band:has(.pedalhead)');

  // A rig with one page: + adds the second.
  await e.open('?example=clovis-comet');
  await e.shot(S, 'pages-one', '#left .pages');
  await click('#left .pages .ptab.add');
  await settle(1500);
  await e.shot(S, 'pages-added', '#left .sec.band:has(.pedalhead)');
  await tall(1400);
  await e.shot(S, 'pages-added-panel', FORM);
  await normal();

  // A controller's own pages: the MiniLab's tabs.
  await e.open('?example=clovis-comet');
  await click('#left .ctlpages .ptab.add');
  await settle(1500);
  await e.shot(S, 'pages-controller', '#left .padrow');
  await tall(1400);
  await e.shot(S, 'pages-controller-panel', FORM);
  await normal();
}


// ---- Expression pedals and the encoder ---------------------------------------------------------

if (part('exp')) {
  await e.open('?example=band-rig');
  const slider = (j, v) => e.ev(`(() => { const i = document.querySelectorAll('#left .exps input[type=range]')[${j - 1}];
    i.value = ${v}; i.dispatchEvent(new Event('input', { bubbles: true })); return i.max; })()`);
  await slider(1, 90);
  await settle(800);
  await e.shot(S, 'exp-drawing', '#left .exps');
  await slider(1, 0);
  await select('exp', '1');
  await settle(800);
  await tall(1400);
  await e.shot(S, 'exp-panel', FORM);
  // Its own range.
  await e.ev(`[...document.querySelectorAll('.right .seg button, .right .seg label')].find((b) => b.textContent.trim() === 'Its own').click(); 1`);
  await settle();
  await shotSpan('exp-range', find('.right label.field', 'Range'), find('.right .hint', 'Heel down sends'));
  await e.ev(`document.querySelector('.right .form').scrollIntoView(); 1`);
  // The curve's ⓘ.
  await e.ev(`__t.info('Curve')`);
  await settle();
  await shotOf('exp-curve', find('.right label.field', 'Curve'), 10, TIP);
  await escape();
  // Calibrating: rocked (the slider dragged) from heel to toe.
  await slider(1, 14); await settle(300);
  await click('.right button', 'Calibrate');
  await settle();
  await slider(1, 118); await settle(300);
  await slider(1, 64); await settle(500);
  await shotOf('exp-calibrate', `document.querySelector('.right .calib')`);
  await click('.right button', 'Cancel');
  await settle();
  await normal();
  // Switch: toe down presses it.
  await select('exp', '2');
  await settle();
  await e.ev(`[...document.querySelectorAll('.right .modes button')].find((b) => b.textContent.includes('Switch')).click(); 1`);
  await settle(600);
  await tall(1600);
  await e.shot(S, 'exp-switch', FORM);
  await normal();

  // The encoder.
  await e.open('?example=band-rig');
  await tall(2000);
  await select('enc', '0');
  await settle(600);
  await e.shot(S, 'exp-encoder', FORM);
  await shotSpan('exp-encoder-turning', heading('Turning it'), find('.right label.field', 'Range'));
  await shotSpan('exp-encoder-pressing', heading('Pressing it'), find('.right .hint', 'Holding the encoder'));
  await e.ev(`__t.info('Global')`);
  await settle();
  await shotOf('exp-encoder-global', find('.right label.field', 'Global'), 10, TIP);
  await escape();
  await normal();
}


// ---- Rig steps and timers ----------------------------------------------------------------------

if (part('rigsteps')) {
  // The Band rig with rig steps: a Program Change at power-on, a screensaver (any input brightens the
  // pedal and starts a timer that dims it), power changes, and a Program Change heard on channel 16.
  await openWith('?example=band-rig', `(d) => {
    d.start = [{ op: 'send', channel: 1, midi: [{ pc: 0 }] }];
    d.touched = [{ op: 'knob', gear: 'pedal', part: 'brightness', value: 100 }, { op: 'start', timer: 'idle' }];
    d.power_changed = [{ op: 'if', cond: { on: 'pedal', part: 'power' },
      then: [{ op: 'knob', gear: 'pedal', part: 'brightness', value: 100 }],
      else: [{ op: 'knob', gear: 'pedal', part: 'brightness', value: 40 }] }];
    d.on_midi = [{ event: 'pc', channel: 16, cases: [{ do: [{ op: 'apply', group: 'verse' }] }] }];
    d.timers = [{ id: 'idle', name: 'Screensaver', ms: 120000, do: [{ op: 'knob', gear: 'pedal', part: 'brightness', value: 10 }] }];
  }`);
  await tall(2600);
  await corner('#left .pedal');
  await settle(600);
  await shotSpan('rigsteps-capn', `document.querySelector('.right .form .kind')`, lastIn(`(() => { const h = ${heading('On startup')}; let n = h; while (n.nextElementSibling && n.nextElementSibling.tagName !== 'H4') n = n.nextElementSibling; return n.parentElement && { lastElementChild: n }; })()`));
  const section = (from, to) => shotSpan(from[0], heading(from[1]),
    `(() => { const h = ${heading(to)}; return h && h.previousElementSibling; })()`);
  await section(['rigsteps-startup', 'On startup'], 'On any input');
  await section(['rigsteps-input', 'On any input'], 'On power change');
  await section(['rigsteps-power', 'On power change'], 'On MIDI in');
  await section(['rigsteps-midi', 'On MIDI in'], 'Timers');
  await section(['rigsteps-timers', 'Timers'], 'Its parts');
  await shotSpan('rigsteps-parts', heading('Its parts'), `document.querySelector('.right .form').lastElementChild`);
  await normal();

  // A new MIDI in and a new timer, as + adds them.
  await e.open('?example=band-rig');
  await tall(1800);
  await corner('#left .pedal');
  await settle();
  await click('.right .btn', '+ On MIDI in');
  await settle();
  await click('.right .btn', '+ Timer');
  await settle();
  await section(['rigsteps-new', 'On MIDI in'], 'Its parts');
  await normal();
}


// ---- The screen --------------------------------------------------------------------------------

if (part('screen')) {
  await openWith('?example=band-rig', `(d) => {
    d.gear.pedal = d.gear.pedal || {};
    d.gear.pedal.tuner = { do_on: [{ op: 'knob', gear: 'amp', part: 'volume', value: 0 }],
                           do_off: [{ op: 'knob', gear: 'amp', part: 'volume', value: 100 }] };
  }`);
  await e.shot(S, 'screen-drawing', '#left .pedal .scr', 14);
  await tall(1900);
  await e.ev(`document.querySelector('#left .pedal .scr').click(); 1`);
  await settle(1200);
  await e.shot(S, 'screen-panel', FORM);
  await e.shot(S, 'screen-big', '.right .sim.bigscreen');
  await shotSpan('screen-rig', heading("This rig's"), find('.right label.field', 'MIDI log'));
  await shotOf('screen-tuner', `document.querySelector('.right .tunersteps')`);
  // The Settings button under the screen: the pedal's Setup menu, drawn large.
  await e.ev(`__t.hit(document.querySelector('.right .sim.bigscreen .enc [data-hold]'))`);
  await settle(1500);
  await e.shot(S, 'screen-setup', '.right .sim.bigscreen');
  await e.ev(`__t.hit(document.querySelector('.right .sim.bigscreen .enc [data-hold]'))`);
  await settle(800);
  await normal();
}


// ---- Settings ----------------------------------------------------------------------------------

if (part('settings')) {
  await e.open('?example=band-rig');
  await tall(2000);
  await click('#left .pedalhead .btn', 'Settings');
  await settle(600);
  await e.shot(S, 'settings-panel', FORM);
  await e.ev(`__t.info('Held after')`);
  await settle();
  await shotOf('settings-hold', find('.right label.field', 'Held after'), 10, TIP);
  await escape();
  await shotSpan('settings-tempo', heading('Tempo'), find('.right .field', 'MIDI clock out'));
  await e.ev(`__t.info('MIDI clock out')`);
  await settle();
  await shotOf('settings-clock', find('.right .field', 'MIDI clock out'), 10, TIP);
  await escape();
  await e.ev(`__t.info('Dim level')`);
  await settle();
  await shotOf('settings-dim', find('.right label.field', 'Dim level'), 10, TIP);
  await escape();
  await shotSpan('settings-palette', heading('Palette'), `document.querySelector('.right .form').lastElementChild`);
  await normal();
}

// ---- Connecting (a pedal faked in the page: a second simulator behind a fake Web MIDI, as
// sim/editor_connect_selftest.mjs does; and a MiniLab 3 on the computer) ---------------------------

const FAKE_MIDI = `(() => {
  const NAME = "iCap'n";
  const access = { inputs: new Map(), outputs: new Map(), onstatechange: null, sysexEnabled: true };
  let sim = null, inp = null, out = null;
  function make() {
    sim = window.__pedalSim = new IcapSim({ imageData: new ImageData(240, 240), onLeds: () => {} });
    sim.bootFast();
    sim.start();
    inp = { type: 'input', name: NAME, id: 'in-0', state: 'connected', onmidimessage: null };
    out = { type: 'output', name: NAME, id: 'out-0', state: 'connected',
            send(b) { if (this.state === 'connected') sim.sendMidi(Array.from(b)); } };
    sim._reply = (m) => { if (inp.state === 'connected') inp.onmidimessage?.({ data: Uint8Array.from(m) }); };
    setInterval(() => {
      const b = sim.takeMidi();
      for (let i = 0; i < b.length;) {
        const st = b[i];
        const len = st === 0xF0 ? b.indexOf(0xF7, i) + 1 - i : st >= 0xF8 ? 1 : (st & 0xE0) === 0xC0 ? 2 : 3;
        if (len <= 0) break;
        if (inp.state === 'connected') inp.onmidimessage?.({ data: Uint8Array.from(b.slice(i, i + len)) });
        i += len;
      }
    }, 4);
    access.inputs.set(inp.id, inp);
    access.outputs.set(out.id, out);
  }
  const labIn = { type: 'input', name: 'Minilab3 MIDI', id: 'in-lab', state: 'connected', onmidimessage: null };
  access.inputs.set(labIn.id, labIn);
  access.outputs.set('out-lab', { type: 'output', name: 'Minilab3 MIDI', id: 'out-lab', state: 'connected', send() {} });
  const keysIn = { type: 'input', name: 'nanoKEY Studio', id: 'in-keys', state: 'connected', onmidimessage: null };
  access.inputs.set(keysIn.id, keysIn);
  access.outputs.set('out-keys', { type: 'output', name: 'nanoKEY Studio', id: 'out-keys', state: 'connected', send() {} });
  Object.defineProperty(navigator, 'requestMIDIAccess',
    { configurable: true, value: async () => { if (!sim) make(); return access; } });
})();`;

let fakeMidi = false;
const withFakeMidi = async () => {
  if (!fakeMidi) await e.send('Page.addScriptToEvaluateOnNewDocument', { source: FAKE_MIDI });
  fakeMidi = true;
};

if (part('connect') || part('settings-pedal') || part('screen-pedal')) {
  await withFakeMidi();
  await e.open('?example=band-rig');
  await e.shot(S, 'connect-bar', '#left .bar .barstart');
  // No pedal: the MIDI devices on this computer reach the simulator, once MIDI's allowed.
  await click('#left .pedalhead .btn', 'Settings');
  await settle();
  await shotSpan('connect-allow', heading('MIDI devices on this computer'), find('.right button', 'Allow MIDI'));
  await click('.right button', 'Allow MIDI');
  await settle(1200);
  await shotSpan('connect-devices', heading('MIDI devices on this computer'), find('.right label.field', 'nanoKEY'));
  // Connect.
  await settle(800);
  await click('.btn.connect');
  await e.until(`!!document.querySelector('.pedalconn') && /Connected/.test(document.querySelector('.notice')?.textContent ?? '')`, 15000);
  await e.shot(S, 'connect-notice', '.notice');
  await settle(2500);
  await e.shot(S, 'connect-connected', '#left .bar');
  // Its own settings, while connected.
  await tall(1600);
  await click('#left .pedalhead .btn', 'Settings');
  await e.until(`[...document.querySelectorAll('.right .form h4')].some((h) => h.textContent === 'On this pedal') &&
                 /Brightness/.test(document.querySelector('.right .form').textContent)`, 15000);
  await settle(600);
  await shotSpan('settings-pedal', heading('On this pedal'), `(() => { const h = ${heading('MIDI devices on this computer')}; return h && h.parentElement.previousElementSibling; })()`);
  await e.ev(`document.querySelector('#left .pedal .scr').click(); 1`);
  await settle(1000);
  await shotSpan('screen-pedal', heading('On this pedal'), find('.right label.field', 'Battery meter'));
  await normal();
  // Disconnected, then changed here: connecting again asks which to keep.
  await e.ev(`__t.click('.pedalconn button', 'Disconnect')`);
  await e.until(`!document.querySelector('.pedalconn')`, 10000);
  await settle(800);
  await e.ev(`__t.hit(__t.item('group', 'verse'))`);
  await settle();
  await e.ev(`(() => { const l = [...document.querySelectorAll('.right label.field')].find((l) => l.textContent.includes('Show in status'));
    l.querySelector('input').click(); return 1; })()`);
  await settle(600);
  await click('.btn.connect');
  await e.until(`!!document.querySelector('.dialog')`, 15000);
  await settle(600);
  await e.shot(S, 'connect-dialog', '.dialog', 16);
  await click('.dialog .choice', 'Keep the newer');
  await settle(1500);
}


// ---- Controllers -------------------------------------------------------------------------------

const AKAI = {
  name: 'Akai pads', channel: 10,
  pads: Array.from({ length: 16 }, (_, n) => ({ id: (n < 8 ? 'a' : 'b') + (n % 8 + 1), name: (n < 8 ? 'A' : 'B') + (n % 8 + 1), note: 36 + n })),
};
const AKAI_CONTROLS = [
  { kind: 'pad', gear: 'akai', part: 'a1', label: 'DLY', on: { press: [{ op: 'toggle', gear: 'delay', part: 'on' }] },
    light: { when: { on: 'delay', part: 'on' }, color: 6 } },
  { kind: 'pad', gear: 'akai', part: 'a2', label: 'VRB', on: { press: [{ op: 'toggle', gear: 'reverb', part: 'on' }] },
    light: { when: { on: 'reverb', part: 'on' }, color: 7 } },
  { kind: 'pad', gear: 'akai', part: 'a3', label: 'VRS', on: { press: [{ op: 'apply', group: 'verse' }] },
    light: { when: { group: 'verse' }, color: 4 } },
];

if (part('ctl')) {
  // Adding one: + Gear's Controllers.
  await e.open('?example=band-rig');
  await click('.bar button', '+ Gear');
  await settle(800);
  await shotOf('ctl-add', `[...document.querySelectorAll('h2, h3')].find((h) => h.textContent.trim() === 'Add gear').parentElement`);
  await escape();

  // Akai-style pads under the pedal.
  await openWith('?example=band-rig', `(d) => {
    d.gear.akai = ${JSON.stringify(AKAI)};
    d.controls.push(...${JSON.stringify(AKAI_CONTROLS)});
  }`);
  await settle(1500);
  await e.shot(S, 'ctl-pads', '#left .padrow');
  await tall(1800);
  await select('pad', 'akai/a1');
  await settle();
  await e.shot(S, 'ctl-pad-panel', FORM);
  await select('gear', 'akai');
  await settle();
  await shotSpan('ctl-pads-gear', heading('Pads'), `document.querySelector('.right .form table.t')`);
  await e.ev(`__t.info('Refresh LEDs every')`);
  await settle();
  await shotOf('ctl-refresh', find('.right .field', 'Refresh LEDs every'), 10, TIP);
  await escape();
  await normal();

  // The MiniLab 3 in Clovis Comet.
  await e.open('?example=clovis-comet');
  await settle(1500);
  await e.shot(S, 'ctl-minilab', '#left .padrow');
  await e.shot(S, 'ctl-dot', '#left .padrow .bandhead', 4);
  await tall(1800);
  await select('dial', 'gear_5/k2');
  await settle();
  await e.shot(S, 'ctl-knob', FORM);
  await select('dial', 'gear_5/f1');
  await settle();
  await click('.right button', '+ Add a knob');
  await settle();
  await select('gear', 'gear_2');
  await settle(600);
  await e.shot(S, 'ctl-fader', FORM);
  await select('dial', 'gear_5/enc');
  await settle();
  await e.shot(S, 'ctl-encoder', FORM);
  await select('pad', 'gear_5/p4');
  await settle();
  await e.shot(S, 'ctl-pad-minilab', FORM);
  await select('gear', 'gear_5');
  await settle();
  await shotSpan('ctl-gear', find('.right label.field', 'Controller'), `(() => { const h = ${heading('Add')}; return h && h.previousElementSibling; })()`);
  await e.ev(`__t.info('Encoding')`);
  await settle();
  await shotOf('ctl-encoding', find('.right label.field', 'Encoding'), 10, TIP);
  await escape();
  await normal();

  // Mirroring: Pad 4 picks what it mirrors on the drawing.
  await select('pad', 'gear_5/p4');
  await settle();
  await e.ev(`document.querySelector('.right .statefrom .pick').click(); 1`);
  await settle(600);
  await e.shot(S, 'ctl-mirror-pick');
  await e.ev(`__t.sw(3)`);
  await settle(800);
  await e.shot(S, 'ctl-mirror-done', '#left .padrow');
  await select('pad', 'gear_5/p4');
  await settle();
  await shotSpan('ctl-mirror-panel', `document.querySelector('.right .form .kind')`, find('.right .hint', 'Pressing it presses'));
}



// The editor carrying another build than the pedal runs: the update offered (the emulator, whose
// firmware has a build; the editor's build changed in the page, as sim/editor_connect_selftest.mjs does).
if (part('connect-firmware')) {
  await withFakeMidi();
  await e.open('?example=band-rig&engine=nemu', { fresh: true });
  await e.until(`typeof IcapFirmware !== 'undefined' && !!document.querySelector('.btn.connect')`, 20000);
  await e.ev(`IcapFirmware.load().then((f) => { const o = { ...f, build: 'deadbeef' }; IcapFirmware.get = () => o; IcapFirmware.load = async () => o; return 1; })`);
  await e.ev(`navigator.requestMIDIAccess().then(() => 1)`);
  await settle(1500);
  await click('.btn.connect');
  await e.until(`/firmware update/.test(document.querySelector('.dialog h3')?.textContent ?? '')`, 40000);
  await settle(600);
  await e.shot(S, 'connect-firmware', '.dialog', 16);
  await click('.dialog a, .dialog button', 'Disconnect');
  await settle(600);
}

// ---- Devices ----------------------------------------------------------------------------------

const onDevice = (key) => openWith('?example=band-rig', `(d) => { d.editor = Object.assign(d.editor || {}, { board: { key: '${key}' } }); }`);

if (part('devices')) {
  await e.open('?example=band-rig');
  await e.shot(S, 'devices-menu', '#left .pedalhead');
  await e.ev(`document.querySelector('#left .pedalhead .devmenu select').focus(); 1`);
  await e.shot(S, 'devices-std10', '#left .sec.band:has(.pedalhead)');
  await select('enc', 'pedal');
  await tall(1700);
  await e.ev(`document.querySelector('#left .pedal').click(); 1`);
  await settle(800);
  await e.shot(S, 'devices-capn', FORM);
  await normal();
  await onDevice('diy');
  await settle(1200);
  await e.shot(S, 'devices-diy', '#left .sec.band:has(.pedalhead)');
  await onDevice('s3_supermini');
  await settle(1200);
  await e.shot(S, 'devices-supermini', '#left .sec.band:has(.pedalhead)');
  await e.ev(`document.querySelector('.bar .btn.probs').click(); 1`);
  await settle(600);
  await e.shot(S, 'devices-notes', '.bar .btn.probs, .bar .probsmenu .item:nth-child(-n+3)', 10);
  await escape();
  await onDevice('none');
  await settle(1200);
  await e.shot(S, 'devices-this', '#left .sec.band:has(.pedalhead)');
  // The first launch: nothing stored yet.
  await e.open('', { fresh: true });
  await settle(1200);
  await e.shot(S, 'devices-start');
}

// ---- the end ------------------------------------------------------------------------------------

console.log('errors in the page:', e.errors.length ? e.errors : 'none');
e.close();
exitWhenIdle(0);
