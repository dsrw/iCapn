// The advanced editor's document model (ADVANCED-EDITOR.md): pure functions
// that take a DSL document and return a changed copy. Nothing here touches the
// page, so the tests run it in Node.
//
// Things the editor shows by name keep a stable id and an optional `name` (the
// compiler ignores `name`), so renaming never rewrites references.
(function (root) {
'use strict';

const clone = (x) => JSON.parse(JSON.stringify(x));

function humanize(id) {
  return String(id).replace(/[_-]+/g, ' ').replace(/\b\w/g, (c) => c.toUpperCase()).trim();
}

// An id from a name, unique among `taken` (an array or a Set of ids).
function slug(name, taken) {
  const has = (x) => (taken instanceof Set ? taken.has(x) : taken.includes(x));
  let base = String(name).toLowerCase().replace(/[^a-z0-9]+/g, '_').replace(/^_+|_+$/g, '') || 'item';
  if (/^[0-9]/.test(base)) base = 'x' + base;
  let id = base, n = 2;
  while (has(id)) id = base + '_' + n++;
  return id;
}

function all_ids(doc) {
  const ids = new Set();
  for (const k of Object.keys(doc.bindings || {})) ids.add(k);
  for (const s of doc.state || []) ids.add(s.id);
  for (const g of doc.groups || []) ids.add(g.id);
  for (const k of Object.keys(doc.scenes || {})) ids.add(k);
  for (const s of doc.snapshots || []) ids.add(s.id);
  return ids;
}

// --- a new pedal ---------------------------------------------------------------

function fresh() {
  return {
    icapn_dsl: '0.2',
    device: { name: 'My pedal', default_channel: 1 },
    bindings: {},
    state: [],
    groups: ['A', 'B', 'C'].map((n) => ({ id: n.toLowerCase(), name: n, kind: 'radio', members: {} })),
    scenes: {},
    controls: [],
  };
}

// --- who uses what ---------------------------------------------------------------

function control_name(c) {
  if (c.kind === 'encoder') return 'Encoder';
  if (c.kind === 'expression') return 'Pedal ' + c.index;
  return 'Switch ' + c.index;
}

// Walk every handler and output of every control (and on_midi), calling
// visit(node, where) on each object.
function walk_logic(doc, visit) {
  const walk = (n, where) => {
    if (Array.isArray(n)) { for (const x of n) walk(x, where); return; }
    if (!n || typeof n !== 'object') return;
    visit(n, where);
    for (const v of Object.values(n)) walk(v, where);
  };
  for (const c of doc.controls || []) {
    const where = control_name(c);
    for (const k of ['on', 'color', 'label', 'blink']) if (c[k] !== undefined) walk(c[k], where);
  }
  for (const h of doc.on_midi || []) walk(h, 'Incoming MIDI');
}

function add_use(map, id, where) {
  if (!map[id]) map[id] = [];
  if (!map[id].includes(where)) map[id].push(where);
}

// What the controls refer to, each with the places that do.
function uses(doc) {
  const u = { effects: {}, groups: {}, scenes: {}, states: {} };
  walk_logic(doc, (n, where) => {
    if (n.op === 'effect' && typeof n.ref === 'string') add_use(u.effects, n.ref, where);
    if (n.op === 'select' && typeof n.group === 'string') add_use(u.groups, n.group, where);
    if (typeof n.group === 'string' && n.prop) add_use(u.groups, n.group, where);
    if ((n.op === 'apply_scene' || n.op === 'clear_scene') && typeof n.scene === 'string') add_use(u.scenes, n.scene, where);
    for (const k of ['target', 'get']) if (typeof n[k] === 'string') add_use(u.states, n[k], where);
  });
  return u;
}

// --- effects ----------------------------------------------------------------------

function effect_name(doc, id) {
  const b = (doc.bindings || {})[id];
  return (b && b.name) || humanize(id);
}

function group_of(doc, effect_id) {
  for (const g of doc.groups || [])
    for (const v of Object.values(g.members || {})) if (v === effect_id) return g;
  return null;
}

// The effect's message: the one the compiler uses (bypass, else select).
function effect_message(b) { return b.bypass || b.select || null; }

function used_ccs(doc) {
  const s = new Set();
  for (const b of Object.values(doc.bindings || {})) {
    for (const m of [b.bypass, b.select, b.position]) if (m && m.type === 'cc') s.add(m.cc);
    for (const p of b.params || []) if (p.midi && p.midi.type === 'cc') s.add(p.midi.cc);
  }
  return s;
}

function free_cc(doc, from = 20) {
  const s = used_ccs(doc);
  for (let cc = from; cc < 128; cc++) if (!s.has(cc)) return cc;
  return 0;
}

// A new effect with its own on/off memory, so scenes, snapshots and lights
// agree about it. In a group it's added as a member.
function add_effect(doc, name, group_id) {
  const d = clone(doc);
  d.bindings = d.bindings || {};
  d.state = d.state || [];
  const ids = all_ids(d);
  const id = slug(name, ids);
  ids.add(id);
  const st = slug(id + '_on', ids);
  d.state.push({ id: st, type: 'bool', default: false });
  d.bindings[id] = { name, bypass: { type: 'cc', cc: free_cc(d) }, state: st };
  if (group_id) return { doc: add_member(d, group_id, id), id };
  return { doc: d, id };
}

function update_effect(doc, id, patch) {
  const d = clone(doc);
  const b = d.bindings[id];
  for (const [k, v] of Object.entries(patch)) {
    if (v === undefined || v === null || v === '') delete b[k];
    else b[k] = v;
  }
  return d;
}

// Patch the effect's main message (bypass or select).
function update_message(doc, id, patch) {
  const d = clone(doc);
  const b = d.bindings[id];
  const key = b.bypass ? 'bypass' : b.select ? 'select' : 'bypass';
  b[key] = set_message(b[key] || { type: 'cc', cc: 0 }, patch);
  return d;
}

// A MIDI message with fields changed; switching type keeps the channel and the
// number. A null channel means the pedal's default.
function set_message(m, patch) {
  const out = Object.assign({}, m);
  if (patch.type && patch.type !== m.type) {
    const n = m.cc ?? m.program ?? m.note ?? 0;
    for (const k of ['cc', 'program', 'note', 'value', 'velocity', 'bank']) delete out[k];
    out.type = patch.type;
    out[number_key(patch.type)] = n;
  }
  if ('channel' in patch) {
    if (patch.channel === null || patch.channel === '') delete out.channel;
    else out.channel = patch.channel;
  }
  if ('number' in patch) out[number_key(out.type)] = patch.number;
  return out;
}

function number_key(type) { return type === 'pc' ? 'program' : type === 'note' ? 'note' : 'cc'; }

function add_param(doc, id, label) {
  const d = clone(doc);
  const b = d.bindings[id];
  b.params = b.params || [];
  const taken = b.params.map((p) => p.id);
  const ch = (effect_message(b) || {}).channel;
  const midi = { type: 'cc', cc: free_cc(d) };
  if (ch !== undefined) midi.channel = ch;
  b.params.push({ id: slug(label, taken), label, midi });
  return d;
}

function update_param(doc, id, i, patch) {
  const d = clone(doc);
  const p = d.bindings[id].params[i];
  for (const [k, v] of Object.entries(patch)) {
    if (k === 'midi') p.midi = set_message(p.midi || { type: 'cc', cc: 0 }, v);
    else if (v === undefined || v === null || v === '') delete p[k];
    else p[k] = v;
  }
  return d;
}

function remove_param(doc, id, i) {
  const d = clone(doc);
  d.bindings[id].params.splice(i, 1);
  if (!d.bindings[id].params.length) delete d.bindings[id].params;
  return d;
}

// Remove an effect, its memory (if nothing else uses it), and it from scenes
// and groups. Refused, with the places, while controls still use it.
function remove_effect(doc, id) {
  const u = uses(doc);
  const where = (u.effects[id] || []).slice();
  const g = group_of(doc, id);
  if (g) {
    const v = Object.keys(g.members).find((k) => g.members[k] === id);
    for (const w of value_uses(doc, g, v)) if (!where.includes(w)) where.push(w);
  }
  if (where.length) return { doc, refused: where };
  let d = clone(doc);
  if (g) d = remove_member(d, g.id, id).doc;
  const b = d.bindings[id];
  delete d.bindings[id];
  if (b.state && !(u.states[b.state] || []).length && !Object.values(d.bindings).some((x) => x.state === b.state))
    d.state = d.state.filter((s) => s.id !== b.state);
  for (const sc of Object.values(d.scenes || {}))
    if (sc.effects_on) sc.effects_on = sc.effects_on.filter((e) => e !== id);
  if (!Object.keys(d.bindings).length) delete d.bindings;
  if (d.state && !d.state.length) delete d.state;
  return { doc: d };
}

// --- groups (one at a time) ----------------------------------------------------

function group_name(g) { return g.name || humanize(g.id); }

function add_group(doc, name) {
  const d = clone(doc);
  d.groups = d.groups || [];
  d.groups.push({ id: slug(name, all_ids(d)), name, kind: 'radio', members: {} });
  return d;
}

function rename_group(doc, gid, name) {
  const d = clone(doc);
  d.groups.find((g) => g.id === gid).name = name;
  return d;
}

// Places that name an enum value of the group's memory: selects, matches and
// comparisons in the controls, and scenes that pick it.
function value_uses(doc, g, value) {
  const out = [];
  if (!g.state) return out;
  walk_logic(doc, (n, where) => {
    const hit =
      (n.op === 'select' && n.group === g.id && n.value === value) ||
      ((n.op === 'set') && n.target === g.state && n.value === value) ||
      (n.cases && Object.prototype.hasOwnProperty.call(n.cases, value) && refers_state(n.value ?? n.match, g)) ||
      ((n.eq || n.ne) && (n.eq || n.ne).includes(value) && (n.eq || n.ne).some((x) => refers_state(x, g)));
    if (hit && !out.includes(where)) out.push(where);
  });
  for (const [sid, sc] of Object.entries(doc.scenes || {}))
    if (sc.amp === value) out.push('Scene ' + scene_name(doc, sid));
  return out;
}

function refers_state(x, g) {
  return x && typeof x === 'object' && (x.get === g.state || (x.group === g.id));
}

function remove_group(doc, gid) {
  const g = doc.groups.find((x) => x.id === gid);
  const u = uses(doc);
  const where = [...(u.groups[gid] || []), ...(g.state ? u.states[g.state] || [] : [])];
  if (where.length) return { doc, refused: [...new Set(where)] };
  const d = clone(doc);
  d.groups = d.groups.filter((x) => x.id !== gid);
  if (g.state && !d.groups.some((x) => x.state === g.state)) d.state = (d.state || []).filter((s) => s.id !== g.state);
  for (const sc of Object.values(d.scenes || {}))
    if (sc.amp !== undefined && Object.keys(g.members || {}).includes(sc.amp)) delete sc.amp;
  return { doc: d };
}

// Put an effect in a group. The group's memory (an enum of its members) is made
// with the first member and kept in step.
function add_member(doc, gid, effect_id) {
  let d = clone(doc);
  const old = group_of(d, effect_id);
  if (old && old.id === gid) return d;
  if (old) d = remove_member(d, old.id, effect_id).doc;
  const g = d.groups.find((x) => x.id === gid);
  g.members = g.members || {};
  const value = slug(effect_id, Object.keys(g.members));
  g.members[value] = effect_id;
  d.state = d.state || [];
  if (!g.state) {
    const st = slug(gid + '_choice', all_ids(d));
    d.state.push({ id: st, type: 'enum', values: [value], default: value });
    g.state = st;
    g.kind = g.kind || 'radio';
    g.min_active = 1; g.max_active = 1;
  } else {
    const s = d.state.find((x) => x.id === g.state);
    if (s && !s.values.includes(value)) s.values.push(value);
  }
  return d;
}

// Take an effect out of its group. Refused while something names its value.
function remove_member(doc, gid, effect_id) {
  const g0 = doc.groups.find((x) => x.id === gid);
  const value = Object.keys(g0.members || {}).find((k) => g0.members[k] === effect_id);
  if (value === undefined) return { doc };
  const where = value_uses(doc, g0, value).filter((w) => !w.startsWith('Scene '));
  if (where.length) return { doc, refused: where };
  const d = clone(doc);
  const g = d.groups.find((x) => x.id === gid);
  delete g.members[value];
  for (const sc of Object.values(d.scenes || {})) if (sc.amp === value) delete sc.amp;
  const s = (d.state || []).find((x) => x.id === g.state);
  if (s) {
    s.values = s.values.filter((v) => v !== value);
    if (!s.values.length) {
      d.state = d.state.filter((x) => x.id !== g.state);
      delete g.state; delete g.min_active; delete g.max_active;
    } else if (s.default === value) s.default = s.values[0];
  }
  return { doc: d };
}

// --- scenes ----------------------------------------------------------------------

function scene_name(doc, sid) {
  const sc = (doc.scenes || {})[sid];
  return (sc && sc.name) || humanize(sid);
}

function add_scene(doc, name) {
  const d = clone(doc);
  d.scenes = d.scenes || {};
  const id = slug(name, all_ids(d));
  d.scenes[id] = { name, effects_on: [] };
  return { doc: d, id };
}

function rename_scene(doc, sid, name) {
  const d = clone(doc);
  d.scenes[sid].name = name;
  return d;
}

function remove_scene(doc, sid) {
  const where = (uses(doc).scenes[sid] || []).slice();
  if (where.length) return { doc, refused: where };
  const d = clone(doc);
  delete d.scenes[sid];
  return { doc: d };
}

// Effects the scenes manage: on in at least one scene. Applying a scene turns
// the managed ones it doesn't list off; the rest it leaves alone.
function managed(doc) {
  const s = new Set();
  for (const sc of Object.values(doc.scenes || {})) for (const e of sc.effects_on || []) s.add(e);
  return s;
}

// What a scene does to an effect: 'on', 'off' or 'leave'.
function scene_cell(doc, sid, eid) {
  const sc = doc.scenes[sid];
  if ((sc.effects_on || []).includes(eid)) return 'on';
  return managed(doc).has(eid) ? 'off' : 'leave';
}

function set_scene_effect(doc, sid, eid, on) {
  const d = clone(doc);
  const sc = d.scenes[sid];
  const list = (sc.effects_on || []).filter((e) => e !== eid);
  if (on) list.push(eid);
  sc.effects_on = list;
  return d;
}

// The scene's choice in a group (the compiler allows one, `amp`); null clears it.
function set_scene_amp(doc, sid, value) {
  const d = clone(doc);
  if (value === null || value === undefined || value === '') delete d.scenes[sid].amp;
  else d.scenes[sid].amp = value;
  return d;
}

// The group and member effect a scene's amp value picks.
function amp_target(doc, value) {
  for (const g of doc.groups || [])
    if (g.members && g.members[value] !== undefined) return { group: g, effect: g.members[value] };
  return null;
}

const api = {
  clone, humanize, slug, fresh, uses, control_name,
  effect_name, effect_message, group_of, free_cc, add_effect, update_effect, update_message,
  set_message, number_key, add_param, update_param, remove_param, remove_effect,
  group_name, add_group, rename_group, remove_group, add_member, remove_member, value_uses,
  scene_name, add_scene, rename_scene, remove_scene, managed, scene_cell, set_scene_effect,
  set_scene_amp, amp_target,
};
if (typeof module !== 'undefined' && module.exports) module.exports = api;
root.icapnModel = api;
})(typeof globalThis !== 'undefined' ? globalThis : this);
