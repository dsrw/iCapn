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

// A new pedal: three empty groups, nothing else, and it compiles.
let d = M.fresh();
check('fresh has A, B, C', d.groups.map(M.group_name).join() === 'A,B,C');
compiles('fresh', d);

// Effects get their own memory and a free CC.
let r = M.add_effect(d, 'Tube Screamer'); d = r.doc;
check('effect id', r.id === 'tube_screamer');
check('effect memory', d.bindings.tube_screamer.state === 'tube_screamer_on' && d.state.some((s) => s.id === 'tube_screamer_on'));
check('first CC is 20', d.bindings.tube_screamer.bypass.cc === 20);
d = M.add_effect(d, 'Delay').doc;
check('next CC is 21', d.bindings.delay.bypass.cc === 21);
compiles('two effects', d);

// The message: number, channel (null = the pedal's default), type.
d = M.update_message(d, 'delay', { number: 45, channel: 2 });
check('message set', d.bindings.delay.bypass.cc === 45 && d.bindings.delay.bypass.channel === 2);
d = M.update_message(d, 'delay', { channel: null });
check('default channel', !('channel' in d.bindings.delay.bypass));
d = M.update_message(d, 'delay', { type: 'pc' });
check('to PC keeps the number', d.bindings.delay.bypass.program === 45 && !('cc' in d.bindings.delay.bypass));
d = M.update_message(d, 'delay', { type: 'cc' });
compiles('message edits', d);

// Params.
d = M.add_param(d, 'delay', 'Time');
d = M.add_param(d, 'delay', 'Mix');
check('params', d.bindings.delay.params.map((p) => p.id).join() === 'time,mix');
d = M.update_param(d, 'delay', 0, { midi: { number: 72 }, max: 100 });
check('param edit', d.bindings.delay.params[0].midi.cc === 72 && d.bindings.delay.params[0].max === 100);
d = M.remove_param(d, 'delay', 1);
check('param removed', d.bindings.delay.params.length === 1);
compiles('params', d);

// Groups: the first member makes the memory, the last one removes it.
d = M.rename_group(d, 'a', 'Amp');
r = M.add_effect(d, 'Champ', 'a'); d = r.doc;
d = M.add_effect(d, 'JCM800', 'a').doc;
const ga = () => d.groups.find((g) => g.id === 'a');
check('group memory', ga().state === 'a_choice' && d.state.find((s) => s.id === 'a_choice').values.join() === 'champ,jcm800');
compiles('group of two', d);

// Scenes: on, off (managed by another scene), leave (no scene has it).
r = M.add_scene(d, 'Lead'); d = r.doc;
d = M.add_scene(d, 'Clean').doc;
d = M.set_scene_effect(d, 'lead', 'tube_screamer', true);
d = M.set_scene_amp(d, 'lead', 'jcm800');
check('scene on', M.scene_cell(d, 'lead', 'tube_screamer') === 'on');
check('scene off', M.scene_cell(d, 'clean', 'tube_screamer') === 'off');
check('scene leave', M.scene_cell(d, 'clean', 'delay') === 'leave');
compiles('scenes', d);

// Taking the chosen amp out of the group clears it from the scene.
d = M.remove_member(d, 'a', 'jcm800').doc;
check('amp cleared', d.scenes.lead.amp === undefined);
check('effect stays', !!d.bindings.jcm800 && !M.group_of(d, 'jcm800'));
d = M.remove_member(d, 'a', 'champ').doc;
check('empty group again', !ga().state && !d.state.some((s) => s.id === 'a_choice'));
compiles('emptied group', d);

// Removing an effect takes its memory and its scene entries.
d = M.remove_effect(d, 'tube_screamer').doc;
check('effect gone', !d.bindings.tube_screamer && !d.state.some((s) => s.id === 'tube_screamer_on'));
check('scene entry gone', !d.scenes.lead.effects_on.includes('tube_screamer'));
compiles('after removals', d);

// The demo: what the controls use, and refusals.
const demo = EX['demo-pedal'];
const u = M.uses(demo);
check('reverb used by switch 1', (u.effects.reverb || []).join() === 'Switch 1');
check('remove used effect refused', M.remove_effect(demo, 'reverb').refused?.join() === 'Switch 1');
check('remove named member refused', (M.remove_member(demo, 'amp_select', 'amp_champ').refused || []).includes('Switch 3'));
check('remove used group refused', !!M.remove_group(demo, 'amp_select').refused);
check('remove used scene ok (picked by memory, not by name)', !M.remove_scene(demo, 'white').refused);
check('demo cells', M.scene_cell(demo, 'clear', 'reverb') === 'on' && M.scene_cell(demo, 'clear', 'delay') === 'off' &&
  M.scene_cell(demo, 'clear', 'wah') === 'leave');

// Every example survives adding and removing an effect unchanged.
for (const [name, ex] of Object.entries(EX)) {
  const a = M.add_effect(ex, 'Probe');
  compiles(name + ' + effect', a.doc);
  const b = M.remove_effect(a.doc, a.id).doc;
  check(name + ' round trip', JSON.stringify(b) === JSON.stringify(ex));
}

console.log(failed ? `${failed} of ${n} checks failed` : `all ${n} checks passed`);
process.exit(failed ? 1 : 0);
