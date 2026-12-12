// The advanced editor's document model (app/model.js): every edit gives a
// document that still compiles, and refuses what would break a control.
// Run: node web/editor/test-model.mjs
import { createRequire } from 'node:module';
import { fileURLToPath } from 'node:url';
import { dirname } from 'node:path';

const here = dirname(fileURLToPath(import.meta.url)) + '/';
const require = createRequire(import.meta.url);
globalThis.window = globalThis;
const M = require(here + 'app/model.js');
require(here + 'examples.js');
await import(here + 'icapn.js');
const api = globalThis.icapn;
const EX = globalThis.ICAPN_EXAMPLES;

let failed = 0, n = 0;
function check(name, cond, extra = '') {
  n++;
  if (!cond) { failed++; console.log('FAIL', name, extra); }
}
function compiles(name, doc) {
  const r = api.compile(JSON.stringify(doc));
  check(name + ' compiles', r.ok, r.error || '');
  return r;
}

// A new pedal: nothing in it, and it compiles.
let d = M.fresh();
check('fresh has no groups', d.groups.length === 0);
compiles('fresh', d);

// Effects get their own memory and a free CC.
let r = M.addEffect(d, 'Tube Screamer'); d = r.doc;
check('effect id', r.id === 'tube_screamer');
check('effect memory', d.bindings.tube_screamer.state === 'tube_screamer_on' && d.state.some((s) => s.id === 'tube_screamer_on'));
check('first CC is 20', d.bindings.tube_screamer.bypass.cc === 20);
d = M.addEffect(d, 'Delay').doc;
check('next CC is 21', d.bindings.delay.bypass.cc === 21);
compiles('two effects', d);

// The message: number, channel (null = the pedal's default), type.
d = M.updateMessage(d, 'delay', { number: 45, channel: 2 });
check('message set', d.bindings.delay.bypass.cc === 45 && d.bindings.delay.bypass.channel === 2);
d = M.updateMessage(d, 'delay', { channel: null });
check('default channel', !('channel' in d.bindings.delay.bypass));
d = M.updateMessage(d, 'delay', { type: 'pc' });
check('to PC keeps the number', d.bindings.delay.bypass.program === 45 && !('cc' in d.bindings.delay.bypass));
d = M.updateMessage(d, 'delay', { type: 'cc' });
compiles('message edits', d);

// Params.
d = M.addParam(d, 'delay', 'Time');
d = M.addParam(d, 'delay', 'Mix');
check('params', d.bindings.delay.params.map((p) => p.id).join() === 'time,mix');
d = M.updateParam(d, 'delay', 0, { midi: { number: 72 }, max: 100 });
check('param edit', d.bindings.delay.params[0].midi.cc === 72 && d.bindings.delay.params[0].max === 100);
d = M.removeParam(d, 'delay', 1);
check('param removed', d.bindings.delay.params.length === 1);
compiles('params', d);

// Groups: the first member makes the memory, the last one removes it.
d = M.addGroup(d, 'A').doc;
d = M.renameGroup(d, 'a', 'Amp');
r = M.addEffect(d, 'Champ', 'a'); d = r.doc;
d = M.addEffect(d, 'JCM800', 'a').doc;
const ga = () => d.groups.find((g) => g.id === 'a');
check('group memory', ga().state === 'a_choice' && d.state.find((s) => s.id === 'a_choice').values.join() === 'champ,jcm800');
compiles('group of two', d);

// Scenes: on, off (managed by another scene), leave (no scene has it).
r = M.addScene(d, 'Lead'); d = r.doc;
d = M.addScene(d, 'Clean').doc;
d = M.setSceneEffect(d, 'lead', 'tube_screamer', true);
d = M.setScenePick(d, 'lead', 'a', 'jcm800');
check('scene on', M.sceneCell(d, 'lead', 'tube_screamer') === 'on');
check('scene off', M.sceneCell(d, 'clean', 'tube_screamer') === 'off');
check('scene leave', M.sceneCell(d, 'clean', 'delay') === 'leave');
compiles('scenes', d);

// Taking the chosen amp out of the group clears it from the scene.
d = M.removeMember(d, 'a', 'jcm800').doc;
check('pick cleared', M.scenePick(d, 'lead', 'a') === null && !d.scenes.lead.picks);
check('effect stays', !!d.bindings.jcm800 && !M.groupOf(d, 'jcm800'));
d = M.removeMember(d, 'a', 'champ').doc;
check('empty group again', !ga().state && !d.state.some((s) => s.id === 'a_choice'));
compiles('emptied group', d);

// Removing an effect takes its memory and its scene entries.
d = M.removeEffect(d, 'tube_screamer').doc;
check('effect gone', !d.bindings.tube_screamer && !d.state.some((s) => s.id === 'tube_screamer_on'));
check('scene entry gone', !d.scenes.lead.effects_on.includes('tube_screamer'));
compiles('after removals', d);

// The demo: what the controls use, and refusals.
const demo = EX['demo-pedal'];
const u = M.uses(demo);
check('reverb used by switch 1', (u.effects.reverb || []).join() === 'Switch 1');
check('remove used effect refused', M.removeEffect(demo, 'reverb').refused?.join() === 'Switch 1');
check('remove named member refused', (M.removeMember(demo, 'amp_select', 'amp_champ').refused || []).includes('Switch 3'));
check('remove used group refused', !!M.removeGroup(demo, 'amp_select').refused);
check('remove used scene ok (picked by memory, not by name)', !M.removeScene(demo, 'white').refused);
check('demo cells', M.sceneCell(demo, 'clear', 'reverb') === 'on' && M.sceneCell(demo, 'clear', 'delay') === 'off' &&
  M.sceneCell(demo, 'clear', 'wah') === 'leave');

// Two one-at-a-time groups, each picked by a scene.
{
  let e = M.addGroup(M.addGroup(M.fresh(), 'A').doc, 'B').doc;
  for (const [n, g] of [['Champ', 'a'], ['Plexi', 'a'], ['Cab 1', 'b'], ['Cab 2', 'b']]) e = M.addEffect(e, n, g).doc;
  let r2 = M.addScene(e, 'Lead'); e = r2.doc;
  e = M.setScenePick(e, 'lead', 'a', 'plexi');
  e = M.setScenePick(e, 'lead', 'b', 'cab_2');
  check('two picks', M.scenePick(e, 'lead', 'a') === 'plexi' && M.scenePick(e, 'lead', 'b') === 'cab_2');
  compiles('two groups picked', e);
  // A group that just keeps effects together has no memory and isn't picked.
  const s = M.setGroupKind(e, 'b', 'set');
  check('set group', !s.groups[1].state && M.scenePick(s, 'lead', 'b') === null && !s.state.some((x) => x.id === 'b_choice'));
  compiles('set group', s);
  const back = M.setGroupKind(s, 'b', 'radio');
  check('radio again', back.groups[1].state === 'b_choice');
  compiles('radio again', back);
  // Dragging: reorder within a group (the memory follows), move between groups, out.
  let m = M.moveEffect(e, 'plexi', 'a', 'champ');
  check('reorder', Object.values(m.groups[0].members).join() === 'plexi,champ' &&
    m.state.find((x) => x.id === 'a_choice').values.join() === 'plexi,champ');
  m = M.moveEffect(m, 'cab_1', 'a');
  check('move between', Object.values(m.groups[0].members).join() === 'plexi,champ,cab_1' &&
    Object.values(m.groups[1].members).join() === 'cab_2');
  m = M.moveEffect(m, 'champ', null, 'plexi');
  check('move out', !M.groupOf(m, 'champ') && Object.keys(m.bindings).indexOf('champ') < Object.keys(m.bindings).indexOf('plexi'));
  compiles('after moves', m);
}
// The demo's `amp` reads as a pick, and setting a pick replaces it.
{
  check('amp reads as pick', M.scenePick(demo, 'purple', 'amp_select') === 'jcm800');
  const p = M.setScenePick(demo, 'purple', 'amp_select', 'champ');
  check('pick replaces amp', p.scenes.purple.amp === undefined && p.scenes.purple.picks.amp_select === 'champ');
  compiles('demo with a pick', p);
  check('moving a named member refused', !!M.moveEffect(demo, 'amp_champ', null).refused);
}

// Every example survives adding and removing an effect unchanged.
for (const [name, ex] of Object.entries(EX)) {
  const a = M.addEffect(ex, 'Probe');
  compiles(name + ' + effect', a.doc);
  const b = M.removeEffect(a.doc, a.id).doc;
  check(name + ' round trip', JSON.stringify(b) === JSON.stringify(ex));
}

console.log(failed ? `${failed} of ${n} checks failed` : `all ${n} checks passed`);
process.exit(failed ? 1 : 0);
