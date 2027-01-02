// The editor chapter's first half (docs/book/editor.md and editor/: tour, rigs, gear, footswitches,
// states, steps, conditions, leds): the editor in headless Chrome, drawn for an STD10, written to
// docs/book/images/editor/ with a prefix per page (tour-, rigs-, gear-, sw-, states-, steps-, cond-,
// leds-). `ONLY=<regex> node docs/shots/editor-a.mjs` remakes just the shots whose names match.
import { writeFileSync } from 'node:fs';
import { join } from 'node:path';
import { editor, example, out, wanted, sleep, ROOT } from './lib.mjs';
import { exitWhenIdle } from '../../sim/exit-when-idle.mjs';

const S = 'editor';
const TALL = 2600;            // a viewport tall enough that the whole panel shows, for panel shots

// ---- rigs made for the shots -------------------------------------------------------------------

// The band rig with a page of its own, "Steps", whose switches show every kind of step (one switch
// a few kinds), a switch whose press is an If with Else ifs, and a pad controller for Press a pad.
function steps_rig() {
  const d = example('band-rig');
  d.name = 'Steps tour';
  d.pages.push({ id: 'steps', name: 'Steps' });
  d.gear.pads = { name: 'Pads', channel: 10, pads: [{ id: 'a1', name: 'A1', note: 36 }, { id: 'a2', name: 'A2', note: 37 }] };
  d.timers = [{ id: 'fade', name: 'Fade', ms: 2000, do: [] }];
  const sw = (index, label, press, more = {}) => d.controls.push({ kind: 'switch', index, page: 'steps', label, on: { press }, ...more });
  sw(1, 'ONOF', [
    { op: 'turn', gear: 'drive', part: 'on', on: true },
    { op: 'turn', gear: 'boost', part: 'on', on: false },
    { op: 'toggle', gear: 'chorus', part: 'on' }]);
  sw(2, 'OPT', [
    { op: 'pick', gear: 'amp', part: 'option', option: 'lead' },
    { op: 'next', gear: 'delay', part: 'option' },
    { op: 'prev', gear: 'keys', part: 'option' }]);
  sw(3, 'PGS', [
    { op: 'pick', gear: 'pedal', part: 'page', option: 'fx' },
    { op: 'next', gear: 'pedal', part: 'page' },
    { op: 'prev', gear: 'pedal', part: 'page' }]);
  sw(4, 'KNOB', [
    { op: 'knob', gear: 'delay', part: 'mix', value: 100 },
    { op: 'knob', gear: 'delay', part: 'time', value: { add: [{ knob: 'delay', part: 'time' }, 10] } },
    { op: 'knob', gear: 'reverb', part: 'mix', value: { knob: 'amp', part: 'volume' } },
    { op: 'sweep', gear: 'amp', part: 'volume', to: 127, ms: 1500, back: true }]);
  sw(5, 'GRP', [
    { op: 'apply', group: 'verse' },
    { op: 'clear', group: 'bridge' },
    { op: 'store', group: 'solo' }]);
  sw(6, 'MIDI', [
    { op: 'trigger', gear: 'daw', part: 'play' },
    { op: 'press', gear: 'pads', part: 'a1' },
    { op: 'send', channel: 2, midi: [{ cc: 64, value: 127 }, { pc: 5 }] }]);
  sw(7, 'TAP', [
    { op: 'tap_tempo' },
    { op: 'transport', message: 'start' }], { light: 3 });
  sw(8, 'LED', [
    { op: 'light', switch: 3, color: 5, level: 60 },
    { op: 'clear_lights' }]);
  sw(9, 'TIME', [
    { op: 'start', timer: 'fade' },
    { op: 'stop', timer: 'fade' }]);
  // An If with Else ifs and an Otherwise, and a release that checks how long it was held: the
  // Effects page's switch 7 (free there).
  d.controls.push({
    kind: 'switch', index: 7, page: 'fx', label: 'IF',
    on: {
      press: [{
        op: 'if', cond: { on: 'drive', part: 'on' },
        then: [{ op: 'turn', gear: 'boost', part: 'on', on: true }],
        else: [{
          op: 'if', cond: { eq: [{ option: 'amp', part: 'option' }, 'lead'] },
          then: [{ op: 'pick', gear: 'amp', part: 'option', option: 'crunch' }],
          else: [{
            op: 'if', cond: { ge: [{ knob: 'delay', part: 'mix' }, 64] },
            then: [{ op: 'knob', gear: 'delay', part: 'mix', value: 40 }],
            else: [{ op: 'apply', group: 'verse' }],
          }],
        }],
      }],
      release: [{ op: 'if', cond: { held: true }, then: [{ op: 'trigger', gear: 'daw', part: 'marker' }] }],
    },
  });
  return d;
}

// The snapshot groups example with footswitch 5 a copy of footswitch 3 (Mirror).
function mirror_rig() {
  const d = example('snapshot-groups');
  d.name = 'Mirror';
  d.controls.push({ kind: 'switch', index: 5, label: '', same_as: { kind: 'switch', index: 3 } });
  return d;
}

// ---- the page ----------------------------------------------------------------------------------

const e = await editor();
const W = (ms = 350) => sleep(ms);

// Helpers in the page, beside lib's __t: an element by its exact text; a <select> set by its
// aria-label; a button clicked by its text.
const X = `
  window.__x = {
    all: (root) => [...document.querySelectorAll(root || '.right *')],
    el(text, root, exact = true) {   // the deepest element whose text is (or starts with) text
      const els = __x.all(root).filter((e) => e.getClientRects().length && (exact ? e.textContent.trim() === text : e.textContent.trim().startsWith(text)));
      return els.find((e) => !els.some((f) => f !== e && e.contains(f))) || null;
    },
    pick(aria, v) {
      const s = [...document.querySelectorAll('select')].find((s) => s.getAttribute('aria-label') === aria && s.getClientRects().length);
      if (!s) return 'no select ' + aria;
      s.value = v; s.dispatchEvent(new Event('change', { bubbles: true })); return 'ok';
    },
    btn(text, root) {
      const b = [...document.querySelectorAll((root || '') + ' button')].find((b) => b.getClientRects().length && b.textContent.trim() === text);
      if (!b) return 'no button ' + text;
      b.click(); return 'ok';
    },
    // The children of the nearest common ancestor of a and b, from a's to b's.
    span(a, b) {
      if (!a || !b) return [];
      let p = a.parentElement;
      while (p && !p.contains(b)) p = p.parentElement;
      const up = (x) => { while (x.parentElement !== p) x = x.parentElement; return x; };
      const kids = [...p.children];
      return kids.slice(kids.indexOf(up(a)), kids.indexOf(up(b)) + 1);
    },
    // From the h4 reading \`from\` to the last element before the next h4 (or the end).
    section(from, root = '.right .form') {
      const f = [...document.querySelectorAll(root + ' h4')].find((h) => h.textContent.trim().startsWith(from));
      if (!f) return [];
      const out = [f];
      for (let n = f.nextElementSibling; n && n.tagName !== 'H4' && !n.classList.contains('danger-zone'); n = n.nextElementSibling) out.push(n);
      return out;
    },
  }; 1`;

async function open(q = '?example=band-rig', opts) {
  await e.open(q, opts);
  await e.ev(X);
  await W(300);
}

// A rig of our own: stored as the editor stores rigs, then the editor loaded with it.
async function open_doc(d, h = 900) {
  await e.size(1400, h);
  await open('?example=band-rig');
  const id = 'shots-' + d.name.toLowerCase().replace(/\W+/g, '-');
  d.editor = { ...(d.editor || {}), id };
  await e.ev(`localStorage.setItem('icapn-rig:${id}', ${JSON.stringify(JSON.stringify(d))});
              localStorage.setItem('icapn-rigs', JSON.stringify({ current: '${id}', order: ['${id}'] })); 1`);
  await open('', { fresh: false });
}

// A shot of the elements `js` gives (an array, or one), `pad` pixels around them all.
async function shot_els(name, js, pad = 10) {
  if (!wanted(name)) return;
  await e.frame();
  const r = await e.ev(`(() => { let els = (${js}); if (!Array.isArray(els)) els = els ? [els] : [];
    els = els.filter((x) => x && x.getClientRects().length);
    if (!els.length) return null;
    const rs = els.map((x) => x.getBoundingClientRect());
    const x = Math.min(...rs.map((r) => r.left)), y = Math.min(...rs.map((r) => r.top));
    return { x, y, w: Math.max(...rs.map((r) => r.right)) - x, h: Math.max(...rs.map((r) => r.bottom)) - y }; })()`);
  if (!r) { console.log('MISSING', name, js); return; }
  const clip = { x: Math.max(0, r.x - pad), y: Math.max(0, r.y - pad), width: r.w + 2 * pad, height: r.h + 2 * pad, scale: 1 };
  const s = await e.send('Page.captureScreenshot', { format: 'png', clip });
  writeFileSync(out(S, name), Buffer.from(s.result.data, 'base64'));
  console.log('editor', S + '/' + name);
}

const shot = (name, sel, pad) => e.shot(S, name, sel, pad);
const panel = (name, pad = 14) => shot_els(name, `document.querySelector('.right .rbody')`, pad);
const ev = (js) => e.ev(js);

const sections = {};

// ---- editor.md and the tour --------------------------------------------------------------------

sections.tour = async () => {
  // The first launch: an empty rig on This device, and Start a rig.
  await e.size(1400, 900);
  await open('');
  await shot_els('tour-first-launch', `[document.querySelector('#left .bar'), document.querySelector('.startcard')]`, 0);

  // The whole editor, the band rig, footswitch 4 selected.
  await open('?example=band-rig');
  await shot_els('tour-pedal', `[document.querySelector('#left .pedal'), ...document.querySelectorAll('#left .ptab')]`, 16);
  await ev(`__t.sw(4)`); await W();
  await shot('tour-editor');
  await shot('tour-topbar', '#left .bar', 0);
  await shot('tour-select-play', '.bar .seg', 6);
  await shot_els('tour-left-sections', `[...document.querySelectorAll('#left .sec.band')].slice(0, 2)`, 0);

  // Gear selected: its lines to the switches that use it.
  await ev(`__t.gear('delay')`); await W();
  await shot_els('tour-lines', `[...document.querySelectorAll('#left .sec.band')].slice(1, 3)`, 0);

  // Play: nothing selected, the MIDI log in the panel.
  await ev(`__t.setting('play')`); await W();
  for (const i of [1, 4, 6]) { await ev(`__t.sw(${i})`); await W(250); }
  await shot_els('tour-midi-log', `(() => { const ls = [...document.querySelectorAll('.right .intro *')].filter((x) => !x.children.length && x.textContent.trim());
    return [document.querySelector('.right .intro p'), ls[ls.length - 1]]; })()`, 14);

  // Picking: a step's gear, picked on the left.
  await ev(`__t.setting('pick')`); await W();
  await ev(`__t.sw(8)`); await W();
  await ev(`__x.btn('+ Add a step')`); await W();
  await ev(`[...document.querySelectorAll('.right .pickbtn')].pop().click()`); await W();
  await shot_els('tour-picking', `[document.querySelector('#left .bar'), ...[...document.querySelectorAll('#left .sec.band')].slice(0, 2)]`, 0);
  await ev(`document.dispatchEvent(new KeyboardEvent('keydown', { key: 'Escape', bubbles: true }))`); await W();
};

// ---- rigs --------------------------------------------------------------------------------------

sections.rigs = async () => {
  await e.size(1400, 900);
  await open('?example=band-rig');
  await ev(`__t.click('.docname')`); await W();
  await shot_els('rigs-menu', `[document.querySelector('.docname'), document.querySelector('.menuwrap.rig .menu')]`, 8);
  // A second rig, then Delete this rig: the toast with Undo.
  await ev(`__x.btn('+ New rig')`); await W();
  await shot_els('rigs-new', `[document.querySelector('#left .bar'), document.querySelector('#left .sec.band.alt')]`, 0);
  await ev(`__t.click('.docname')`); await W();
  await ev(`__x.btn('Delete this rig')`); await W();
  await shot('rigs-undo', '.notice', 6);
};

// ---- gear -------------------------------------------------------------------------------------

const typed = (q) => ev(`(() => { const i = document.querySelector('.dialog input[type=search]'); i.value = ${JSON.stringify(q)};
  i.dispatchEvent(new Event('input', { bubbles: true })); return 1; })()`);

sections.gear = async () => {
  await e.size(1400, 900);
  await open('?example=band-rig');
  // Add gear: the list before typing, then a search.
  await ev(`__t.click('.bar .btn', '+ Gear')`); await W();
  await shot('gear-add', '.dialog.picker', 0);
  await typed('helix'); await W();
  await shot('gear-search', '.dialog.picker', 0);
  await ev(`document.querySelector('.dialog .prow').click()`); await W(600);
  await e.size(1400, TALL); await W();
  await shot_els('gear-from-list', `[document.querySelector('.right .form .kind'), ...__x.span(document.querySelector('.right .form .kind'), __x.el('MIDI feedback', '.right label', false))]`, 14);
  // Change…: another device in its place, said first.
  await e.size(1400, 900); await W();
  await ev(`__x.btn('Change…')`); await W();
  await typed('hx stomp'); await W();
  await ev(`document.querySelector('.dialog .prow').click()`); await W();
  await shot('gear-change', '.dialog', 0);
  await ev(`__x.btn('Cancel', '.dialog')`); await W();

  // The list's map changed since the gear was added (its fingerprint, as the rig stores it,
  // made older), and one of its knobs given another CC here: Update to the list's map.
  const stored = await ev(`(() => { const r = JSON.parse(localStorage.getItem('icapn-rigs')); return localStorage.getItem('icapn-rig:' + r.current); })()`);
  const d = JSON.parse(stored);
  const hid = Object.keys(d.gear).find((k) => d.gear[k].device);
  d.gear[hid].device_hash = '0';
  d.gear[hid].knobs[0].cc = 99;
  d.gear[hid].toggles.pop();
  await e.ev(`localStorage.setItem('icapn-rig:' + JSON.parse(localStorage.getItem('icapn-rigs')).current, ${JSON.stringify(JSON.stringify(d))}); 1`);
  await open('', { fresh: false });
  await ev(`__t.gear(${JSON.stringify(hid)})`); await W();
  await shot('gear-update-button', '.right .fromlist', 10);
  await ev(`__x.btn([...document.querySelectorAll('.right .fromlist button')].map((b) => b.textContent.trim()).find((t) => t.startsWith('Update')))`); await W();
  await shot('gear-update', '.dialog', 0);
  await ev(`__x.btn('Cancel', '.dialog')`); await W();

  // Gear set up by hand: the band rig's Delay, every kind of part.
  await e.size(1400, TALL);
  await open('?example=band-rig');
  await shot('gear-chip', '#left [data-t="gear"][data-id="delay"]', 8);
  await ev(`__t.gear('delay')`); await W();
  await shot_els('gear-top', `__x.span(document.querySelector('.right .form .kind'), __x.el('MIDI feedback', '.right label', false))`, 14);
  await shot_els('gear-toggles', `__x.section('Toggles')`, 12);
  await shot_els('gear-lists', `__x.section('Lists')`, 12);
  await shot_els('gear-knobs', `__x.section('Knobs')`, 12);
  await shot_els('gear-actions', `__x.section('Actions')`, 12);
  await shot_els('gear-add-parts', `__x.section('Add')`, 12);
  await shot_els('gear-used-by', `__x.section('Used by')`, 12);
  // An option's When chosen steps.
  await ev(`[...document.querySelectorAll('.right .form button')].find((b) => b.textContent.trim() === '+ When chosen').click()`); await W();
  await shot_els('gear-when-chosen', `__x.section('Lists')`, 12);
  await ev(`document.dispatchEvent(new KeyboardEvent('keydown', { key: 'z', metaKey: true, ctrlKey: true, bubbles: true }))`); await W();
  // MIDI Teach.
  await e.size(1400, 900); await W();
  await ev(`__x.btn('MIDI Teach…')`); await W();
  await shot('gear-teach', '.dialog.learn', 0);
  await ev(`__x.btn('Close', '.dialog')`); await W();

  // New gear from a starter: Something else, and its What is it?
  await e.size(1400, TALL);
  await ev(`__t.click('.bar .btn', '+ Gear')`); await W();
  await ev(`[...document.querySelectorAll('.dialog .prow.starter')].find((b) => b.textContent.startsWith('Something else')).click()`); await W(500);
  await shot_els('gear-what-is-it', `__x.span(document.querySelector('.right .form .kind'), __x.el('MIDI channel', '.right label', false))`, 14);

  // The Pedal's variables (Cap'n's panel), the Helix demo's.
  await e.size(1400, 4000);
  await open('?example=demo-pedal');
  await ev(`__t.hit(document.querySelector('#left .pedal'))`); await W();
  await shot_els('gear-variables', `__x.span([...document.querySelectorAll('.right .form h4')].find((h) => h.textContent.startsWith('Variables')),
    [...document.querySelectorAll('.right .form button')].find((b) => b.textContent.trim() === '+ Number'))`, 12);
};

// ---- footswitches --------------------------------------------------------------------------------

const state_block = `document.querySelector('.right .seg.statefrom').closest('.field').parentElement`;
const click_btn = (text, root = '.right') => ev(`__x.btn(${JSON.stringify(text)}, ${JSON.stringify(root)})`);

sections.sw = async () => {
  await e.size(1400, TALL);
  await open('?example=band-rig');
  await ev(`__t.sw(1)`); await W();
  await shot('sw-panel', '.right .form', 14);
  await shot_els('sw-label', `__x.span(document.querySelector('.right .form .kind'), __x.el('Shown under the switch', '.right .form *', false))`, 14);
  await shot_els('sw-state', state_block, 12);
  await shot_els('sw-hold-knobs', `__x.section('Hold')`, 12);
  await shot_els('sw-led', `__x.section('LED')`, 12);
  await shot_els('sw-move', `[...__x.section('Move'), document.querySelector('.right .danger-zone')]`, 12);
  // Other events: On release and On double-tap.
  await ev(`__x.pick('Add steps for', 'release')`); await W();
  await ev(`__x.pick('Add steps for', 'doubletap')`); await W();
  await shot_els('sw-events', `[...document.querySelectorAll('.right .eventbox'), document.querySelector('.right .adds select')]`, 12);
  // Hold: Run steps.
  await ev(`[...document.querySelectorAll('.right .seg[aria-label="Hold"] button')].find((b) => b.textContent.trim() === 'Run steps').click()`); await W();
  await shot_els('sw-hold-steps', `__x.section('Hold')`, 12);
  await ev(`[...document.querySelectorAll('.right .seg[aria-label="Hold"] button')].find((b) => b.textContent.trim() === 'Momentary').click()`); await W();
  await shot_els('sw-hold-momentary', `__x.section('Hold')`, 12);
  // A global switch: the band rig's PAGE, the same on every page.
  await ev(`__t.sw(10)`); await W();
  await shot_els('sw-global', `__x.span(document.querySelector('.right .form .kind'), __x.el('Global', '.right .form label', false))`, 8);

  // Steps on a press: the Steps tour's switch 1.
  await open_doc(steps_rig(), TALL);
  await ev(`__t.tab('Steps')`); await W(600);
  await ev(`__t.sw(1)`); await W();
  await shot_els('sw-on-press', `__x.section('On press')`, 12);

  // Mirror: the snapshot groups example's footswitch 5, a copy of footswitch 3.
  await open_doc(mirror_rig(), TALL);
  await ev(`__t.sw(5)`); await W();
  await shot_els('sw-mirror', `__x.span(document.querySelector('.right .form .kind'), document.querySelector('.right .same'))`, 14);
  await ev(`__t.sw(3)`); await W();
  await shot_els('sw-mirrored-by', `__x.section('Mirrored by')`, 12);
};

// ---- states ----------------------------------------------------------------------------------------

sections.states = async () => {
  await e.size(1400, TALL);
  // Internal: Clovis Comet's SEL, three states.
  await open('?example=clovis-comet');
  await ev(`__t.sw(5)`); await W();
  await shot_els('states-internal', `[${state_block}, ${state_block}.nextElementSibling]`, 12);
  await ev(`document.querySelectorAll('.right .eventbox.state .pswatch')[1].click()`); await W();
  await shot_els('states-color', `document.querySelectorAll('.right .eventbox.state')[1]`, 12);
  // Follows: VERB follows the TH-U's Reverb.
  await ev(`__t.sw(1)`); await W();
  await shot_els('states-follows', `[${state_block}, ${state_block}.nextElementSibling]`, 12);
  await shot_els('states-choice', state_block, 12);
  // Picking what it follows.
  await ev(`document.querySelector('.right .seg.statefrom .pick').click()`); await W();
  await shot_els('states-picking', `[document.querySelector('#left .bar'), ...document.querySelectorAll('#left .sec.band')].slice(0, 3)`, 0);
  await ev(`document.dispatchEvent(new KeyboardEvent('keydown', { key: 'Escape', bubbles: true }))`); await W();

  // Internal on an empty switch (the band rig's Keys page, switch 4), each state turning Drive
  // off or on; then Momentary.
  await open('?example=band-rig');
  await ev(`__t.tab('Keys')`); await W(600);
  await ev(`__t.sw(4)`); await W();
  await ev(`document.querySelector('.right .seg.statefrom button[data-v="internal"]').click()`); await W();
  await shot_els('states-new', `[${state_block}, ${state_block}.nextElementSibling]`, 12);
  await click_btn('+ Step'); await W();
  await ev(`__x.pick('Step 1', 'off')`); await W();
  await ev(`document.querySelector('.right .eventbox.state .pickbtn').click()`); await W();
  await ev(`__t.gear('drive')`); await W();
  await click_btn('+ Step'); await W();
  await ev(`document.querySelectorAll('.right .eventbox.state')[1].querySelector('.pickbtn').click()`); await W();
  await ev(`__t.gear('drive')`); await W();
  await shot_els('states-two', `[${state_block}, ${state_block}.nextElementSibling]`, 12);
  await ev(`(() => { const l = [...document.querySelectorAll('.right label.field')].find((l) => l.textContent.trim().startsWith('Momentary')); l.querySelector('input').click(); return 1; })()`); await W();
  await shot_els('states-momentary', `[${state_block}, ${state_block}.nextElementSibling]`, 12);

  // States naming groups: the Helix demo's SCN.
  await open('?example=demo-pedal');
  await ev(`__t.sw(5)`); await W();
  await click_btn('+ Named groups'); await W();
  await shot_els('states-groups', `document.querySelector('.right .states')`, 12);
};

// ---- steps -----------------------------------------------------------------------------------------

// The On press list's step rows (not those inside an If).
const rows = `[...document.querySelector('.right .steps').children].filter((x) => x.classList.contains('step'))`;

sections.steps = async () => {
  await open_doc(steps_rig(), TALL);
  await ev(`__t.tab('Steps')`); await W(600);
  const each = async (sw, names) => {
    await ev(`__t.sw(${sw})`); await W();
    for (let k = 0; k < names.length; k++) if (names[k]) await shot_els('steps-' + names[k], `${rows}[${k}]`, 8);
  };
  await each(1, ['turn-on', 'turn-off', 'toggle']);
  await ev(`__t.sw(1)`); await W();
  await each(2, ['pick', 'next', 'prev']);
  await each(3, ['go-to-page', 'next-page', 'prev-page']);
  await each(4, ['set-number', 'set-step', 'set-from-knob', 'sweep']);
  await each(5, ['apply', 'clear', 'store']);
  await each(6, ['trigger', 'press', 'send']);
  await each(7, ['tap-tempo', 'transport']);
  await each(8, ['set-led', 'clear-leds']);
  await each(9, ['start-timer', 'stop-timer']);
  // A step's grip: Move up and Move down.
  await ev(`__t.sw(1)`); await W();
  await ev(`${rows}[1].querySelector('.grip').click()`); await W();
  await shot_els('steps-grip', `[${rows}[1], ${rows}[2], ${rows}[1].querySelector('.menu')]`, 8);
  await ev(`document.dispatchEvent(new KeyboardEvent('keydown', { key: 'Escape', bubbles: true }))`); await W();
  // Send MIDI's ⋯: Make it an action…
  await e.size(1400, 900);
  await ev(`__t.sw(6)`); await W();
  await ev(`${rows}[2].querySelector('.more').click()`); await W();
  await shot_els('steps-send-more', `[${rows}[2], ${rows}[2].querySelector('.menu')]`, 8);
  await click_btn('Make it an action…'); await W();
  await shot('steps-make-action', '.dialog', 0);
  await ev(`__x.btn('Cancel', '.dialog')`); await W();
};

// ---- conditions ------------------------------------------------------------------------------------

sections.cond = async () => {
  await open_doc(steps_rig(), TALL);
  await ev(`__t.tab('Effects')`); await W(600);
  await ev(`__t.sw(7)`); await W();
  await shot_els('cond-if', `${rows}[0]`, 8);
  await shot_els('cond-held', `[...document.querySelectorAll('.right .eventbox')].find((b) => b.textContent.startsWith('On release'))`, 8);
  // A new If: its condition not picked yet.
  await ev(`__t.sw(8)`); await W();
  await click_btn('+ Add a step'); await W();
  await ev(`__x.pick('Step 1', 'if')`); await W();
  await shot_els('cond-new', `${rows}[0]`, 8);
  // A condition on a group: inside Loop modes' FX.
  await open('?example=loop-modes');
  await ev(`__t.sw(10)`); await W();
  await shot_els('cond-group', `${rows}[0].querySelector('.branch .step')`, 8);
};

// ---- LEDs --------------------------------------------------------------------------------------

sections.leds = async () => {
  await e.size(1400, TALL);
  await open('?example=band-rig');
  await ev(`__t.sw(1)`); await W();
  await shot_els('leds-led', `__x.section('LED')`, 12);
  await ev(`__t.sw(3)`); await W();
  await shot_els('leds-rig-dim', `__x.section('LED')`, 12);
  await ev(`__x.pick('Lights when', 'always')`); await W();
  await shot_els('leds-always', `__x.section('LED')`, 12);
  await click_btn('No LED'); await W();
  await shot_els('leds-none', `__x.section('LED')`, 12);
  await ev(`__t.tab('Effects')`); await W(600);
  await ev(`__t.sw(2)`); await W();
  await shot_els('leds-by-option', `__x.section('LED')`, 12);
  // If…: Loop modes' LOOP.
  await open('?example=loop-modes');
  await ev(`__t.sw(5)`); await W();
  await shot_els('leds-if', `__x.section('LED')`, 12);
  // Blink with tempo: a switch whose press taps the tempo.
  await open_doc(steps_rig(), TALL);
  await ev(`__t.tab('Steps')`); await W(600);
  await ev(`__t.sw(7)`); await W();
  await shot_els('leds-blink', `__x.section('LED')`, 12);
  // The rig's dim level and palette (Settings).
  await ev(`__x.btn('⚙ Settings', '#left')`); await W();
  await shot_els('leds-settings', `[...__x.section('LEDs'), ...__x.section('Palette')]`, 12);
};

const only = process.argv[2] ? process.argv[2].split(',') : Object.keys(sections);
try {
  for (const k of only) { console.log('--', k); await sections[k](); }
  if (e.errors.length) console.log('page errors:', e.errors);
} finally {
  e.close();
}
exitWhenIdle(0);
