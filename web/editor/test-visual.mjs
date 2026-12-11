// Round-trips every bundled example through the visual editor's blocks (a
// headless Blockly workspace) and checks the document comes back the same and
// compiles to the same program. Run: node web/editor/test-visual.mjs
import { createRequire } from 'node:module';
const require = createRequire(import.meta.url);
const here = new URL('.', import.meta.url).pathname;
globalThis.window = globalThis;
globalThis.Blockly = require(here + 'vendor/blockly/blockly_compressed.js');
Object.assign(Blockly.Msg, require(here + 'vendor/blockly/msg-en.js'));
require(here + 'visual.js');
require(here + 'examples.js');
await import(here + 'icapn.js');
const V = globalThis.icapnVisual, api = globalThis.icapn;
V.define();

// What may legitimately differ: spellings with the same meaning.
function norm(x, key) {
  if (Array.isArray(x)) return x.map(v => norm(v));
  if (!x || typeof x !== 'object') return x;
  const o = {};
  for (const k of Object.keys(x).sort()) {
    let v = x[k];
    if (k === 'persist' && v === false) continue;
    if (k === 'else' && Array.isArray(v) && v.length === 0) continue;
    if (k === 'touch_amp' && v === true) continue;
    if (k === 'channel' && v === 'default') continue;
    if (k === 'prop' && (v === 'on' || v === 'active' || v === 'running')) continue;
    o[k] = norm(v, k);
  }
  return o;
}
function diff(a, b, path = '') {
  if (JSON.stringify(a) === JSON.stringify(b)) return [];
  if (a && b && typeof a === 'object' && typeof b === 'object') {
    const out = [];
    for (const k of new Set([...Object.keys(a), ...Object.keys(b)])) out.push(...diff(a[k], b[k], path + '/' + k));
    return out;
  }
  return [`${path}: ${JSON.stringify(a)} -> ${JSON.stringify(b)}`];
}

let failed = 0;
for (const [name, doc] of Object.entries(globalThis.ICAPN_EXAMPLES)) {
  const ws = new Blockly.Workspace();
  Blockly.serialization.workspaces.load(V.to_state(doc), ws);
  const back = V.from_state(Blockly.serialization.workspaces.save(ws));
  const again = V.from_state((() => { const w2 = new Blockly.Workspace(); Blockly.serialization.workspaces.load(V.to_state(back), w2); return Blockly.serialization.workspaces.save(w2); })());
  const d = diff(norm(doc), norm(back));
  const a = api.compile(JSON.stringify(doc)), b = api.compile(JSON.stringify(back));
  const same = a.ok && b.ok && a.bytes.length === b.bytes.length && a.bytes.every((x, i) => x === b.bytes[i]);
  const stable = JSON.stringify(back) === JSON.stringify(again);
  const raws = JSON.stringify(Blockly.serialization.workspaces.save(ws)).match(/"type":"[ae]_raw"/g) || [];
  const ok = d.length === 0 && same && stable;
  if (!ok) failed++;
  console.log(`${ok ? 'ok  ' : 'FAIL'} ${name}${raws.length ? `  (${raws.length} raw JSON blocks)` : ''}${same ? '' : '  program differs' + (b.ok ? '' : ': ' + b.error)}${stable ? '' : '  not stable'}`);
  for (const line of d.slice(0, 8)) console.log('     ' + line);
}
// Every toolbox block can be made, and a pedal built only from new blocks compiles.
{
  const ws = new Blockly.Workspace();
  // (Shadows need an XML DOM, which node lacks: make them plain blocks here.)
  const unshadow = b => JSON.parse(JSON.stringify(b).replaceAll('"shadow":', '"block":'));
  for (const cat of V.toolbox.contents) for (const b of cat.contents) Blockly.serialization.blocks.append(unshadow(b), ws);
  const st = { blocks: { languageVersion: 0, blocks: [
    { type: 'pedal', fields: { NAME: 'Scratch' }, inputs: { STATE: { block: { type: 'state_decl', fields: { ID: 'on', TYPE: 'bool' } } } } },
    { type: 'switch', fields: { ID: 'a', INDEX: 3 }, inputs: {
      HANDLERS: { block: { type: 'on_event', fields: { EVENT: 'press' }, inputs: { DO: { block: {
        type: 'a_toggle', fields: { TARGET: 'on' }, next: { block: { type: 'a_send', inputs: { MIDI: { block: {
          type: 'midi_msg', fields: { TYPE: 'cc', NUM: 30 }, inputs: { VALUE: { block: { type: 'e_get', fields: { STATE: 'on' } } } } } } } } } } } } } },
      COLOR: { block: { type: 'e_cond', extraState: { n: 1 }, inputs: {
        W0: { block: { type: 'e_get', fields: { STATE: 'on' } } }, T0: { block: { type: 'e_color', fields: { COLOR: '00FF00' } } },
        ELSE: { block: { type: 'e_color', fields: { COLOR: '000000' } } } } } } } },
    { type: 'std_control', fields: { KIND: 'switch', INDEX: 1, NAME: 'Drive', MODE: 'toggle', CC: 20 } },
  ] } };
  V.preload = { state: ['on'] };
  const w2 = new Blockly.Workspace();
  Blockly.serialization.workspaces.load(st, w2);
  const doc = V.from_state(Blockly.serialization.workspaces.save(w2));
  const r = api.compile(JSON.stringify(doc));
  if (process.env.DEBUG) console.log(JSON.stringify(doc), JSON.stringify(r).slice(0, 300));
  const ok = r.ok && r.advanced.length === 1 && r.standard.length === 1 && doc.controls.map(c => c.index).join() === '1,3';
  if (!ok) failed++;
  console.log(`${ok ? 'ok  ' : 'FAIL'} toolbox blocks; a pedal from new blocks compiles${r.ok ? '' : ': ' + r.error}`);
}
process.exit(failed ? 1 : 0);
