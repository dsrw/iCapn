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

function allIds(doc) {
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

function controlName(c) {
  if (c.kind === 'encoder') return 'Encoder';
  if (c.kind === 'expression') return 'Pedal ' + c.index;
  return 'Switch ' + c.index;
}

// Walk every handler and output of every control (and on_midi), calling
// visit(node, where) on each object.
function walkLogic(doc, visit) {
  const walk = (n, where) => {
    if (Array.isArray(n)) { for (const x of n) walk(x, where); return; }
    if (!n || typeof n !== 'object') return;
    visit(n, where);
    for (const v of Object.values(n)) walk(v, where);
  };
  for (const c of doc.controls || []) {
    const where = controlName(c);
    for (const k of ['on', 'color', 'label', 'blink']) if (c[k] !== undefined) walk(c[k], where);
  }
  for (const h of doc.on_midi || []) walk(h, 'Incoming MIDI');
}

function addUse(map, id, where) {
  if (!map[id]) map[id] = [];
  if (!map[id].includes(where)) map[id].push(where);
}

// What the controls refer to, each with the places that do.
function uses(doc) {
  const u = { effects: {}, groups: {}, scenes: {}, states: {} };
  walkLogic(doc, (n, where) => {
    if (n.op === 'effect' && typeof n.ref === 'string') addUse(u.effects, n.ref, where);
    if (n.op === 'select' && typeof n.group === 'string') addUse(u.groups, n.group, where);
    if (typeof n.group === 'string' && n.prop) addUse(u.groups, n.group, where);
    if ((n.op === 'apply_scene' || n.op === 'clear_scene') && typeof n.scene === 'string') addUse(u.scenes, n.scene, where);
    for (const k of ['target', 'get']) if (typeof n[k] === 'string') addUse(u.states, n[k], where);
  });
  return u;
}

// --- effects ----------------------------------------------------------------------

function effectName(doc, id) {
  const b = (doc.bindings || {})[id];
  return (b && b.name) || humanize(id);
}

function groupOf(doc, effectId) {
  for (const g of doc.groups || [])
    for (const v of Object.values(g.members || {})) if (v === effectId) return g;
  return null;
}

// The effect's message: the one the compiler uses (bypass, else select).
function effectMessage(b) { return b.bypass || b.select || null; }

function usedCcs(doc) {
  const s = new Set();
  for (const b of Object.values(doc.bindings || {})) {
    for (const m of [b.bypass, b.select, b.position]) if (m && m.type === 'cc') s.add(m.cc);
    for (const p of b.params || []) if (p.midi && p.midi.type === 'cc') s.add(p.midi.cc);
  }
  return s;
}

function freeCc(doc, from = 20) {
  const s = usedCcs(doc);
  for (let cc = from; cc < 128; cc++) if (!s.has(cc)) return cc;
  return 0;
}

// A new effect with its own on/off memory, so scenes, snapshots and lights
// agree about it. In a group it's added as a member.
function addEffect(doc, name, groupId) {
  const d = clone(doc);
  d.bindings = d.bindings || {};
  d.state = d.state || [];
  const ids = allIds(d);
  const id = slug(name, ids);
  ids.add(id);
  const st = slug(id + '_on', ids);
  d.state.push({ id: st, type: 'bool', default: false });
  d.bindings[id] = { name, bypass: { type: 'cc', cc: freeCc(d) }, state: st };
  if (groupId) return { doc: addMember(d, groupId, id), id };
  return { doc: d, id };
}

function updateEffect(doc, id, patch) {
  const d = clone(doc);
  const b = d.bindings[id];
  for (const [k, v] of Object.entries(patch)) {
    if (v === undefined || v === null || v === '') delete b[k];
    else b[k] = v;
  }
  return d;
}

// Patch the effect's main message (bypass or select).
function updateMessage(doc, id, patch) {
  const d = clone(doc);
  const b = d.bindings[id];
  const key = b.bypass ? 'bypass' : b.select ? 'select' : 'bypass';
  b[key] = setMessage(b[key] || { type: 'cc', cc: 0 }, patch);
  return d;
}

// A MIDI message with fields changed; switching type keeps the channel and the
// number. A null channel means the pedal's default.
function setMessage(m, patch) {
  const out = Object.assign({}, m);
  if (patch.type && patch.type !== m.type) {
    const n = m.cc ?? m.program ?? m.note ?? 0;
    for (const k of ['cc', 'program', 'note', 'value', 'velocity', 'bank']) delete out[k];
    out.type = patch.type;
    out[numberKey(patch.type)] = n;
  }
  if ('channel' in patch) {
    if (patch.channel === null || patch.channel === '') delete out.channel;
    else out.channel = patch.channel;
  }
  if ('number' in patch) out[numberKey(out.type)] = patch.number;
  return out;
}

function numberKey(type) { return type === 'pc' ? 'program' : type === 'note' ? 'note' : 'cc'; }

function addParam(doc, id, label) {
  const d = clone(doc);
  const b = d.bindings[id];
  b.params = b.params || [];
  const taken = b.params.map((p) => p.id);
  const ch = (effectMessage(b) || {}).channel;
  const midi = { type: 'cc', cc: freeCc(d) };
  if (ch !== undefined) midi.channel = ch;
  b.params.push({ id: slug(label, taken), label, midi });
  return d;
}

function updateParam(doc, id, i, patch) {
  const d = clone(doc);
  const p = d.bindings[id].params[i];
  for (const [k, v] of Object.entries(patch)) {
    if (k === 'midi') p.midi = setMessage(p.midi || { type: 'cc', cc: 0 }, v);
    else if (v === undefined || v === null || v === '') delete p[k];
    else p[k] = v;
  }
  return d;
}

function removeParam(doc, id, i) {
  const d = clone(doc);
  d.bindings[id].params.splice(i, 1);
  if (!d.bindings[id].params.length) delete d.bindings[id].params;
  return d;
}

// Remove an effect, its memory (if nothing else uses it), and it from scenes
// and groups. Refused, with the places, while controls still use it.
function removeEffect(doc, id) {
  const u = uses(doc);
  const where = (u.effects[id] || []).slice();
  const g = groupOf(doc, id);
  if (g) {
    const v = Object.keys(g.members).find((k) => g.members[k] === id);
    for (const w of valueUses(doc, g, v)) if (!where.includes(w) && !w.startsWith('Scene ')) where.push(w);
  }
  if (where.length) return { doc, refused: where };
  let d = clone(doc);
  if (g) d = removeMember(d, g.id, id).doc;
  const b = d.bindings[id];
  delete d.bindings[id];
  if (b.state && !(u.states[b.state] || []).length && !Object.values(d.bindings).some((x) => x.state === b.state))
    d.state = (d.state || []).filter((s) => s.id !== b.state);
  for (const sc of Object.values(d.scenes || {}))
    if (sc.effects_on) sc.effects_on = sc.effects_on.filter((e) => e !== id);
  if (!Object.keys(d.bindings).length) delete d.bindings;
  if (d.state && !d.state.length) delete d.state;
  return { doc: d };
}

// --- groups ----------------------------------------------------------------------
// A group is a box of effects. Its kind says what it does: 'radio' turns one
// member on at a time (it has an enum memory of its members, made with the first
// one), 'set' just keeps them together.

function groupName(g) { return g.name || humanize(g.id); }
function isRadio(g) { return (g.kind || 'radio') === 'radio'; }

function addGroup(doc, name, kind = 'radio') {
  const d = clone(doc);
  d.groups = d.groups || [];
  const id = slug(name, allIds(d));
  d.groups.push({ id, name, kind, members: {} });
  return { doc: d, id };
}

function renameGroup(doc, gid, name) {
  const d = clone(doc);
  d.groups.find((g) => g.id === gid).name = name;
  return d;
}

// Places that name an enum value of the group's memory: selects, matches and
// comparisons in the controls, and scenes that pick it.
function valueUses(doc, g, value) {
  const out = [];
  if (!g.state) return out;
  walkLogic(doc, (n, where) => {
    const hit =
      (n.op === 'select' && n.group === g.id && n.value === value) ||
      ((n.op === 'set') && n.target === g.state && n.value === value) ||
      (n.cases && Object.prototype.hasOwnProperty.call(n.cases, value) && refersState(n.value ?? n.match, g)) ||
      ((n.eq || n.ne) && (n.eq || n.ne).includes(value) && (n.eq || n.ne).some((x) => refersState(x, g)));
    if (hit && !out.includes(where)) out.push(where);
  });
  for (const sid of Object.keys(doc.scenes || {}))
    if (scenePick(doc, sid, g.id) === value) out.push('Scene ' + sceneName(doc, sid));
  return out;
}

function refersState(x, g) {
  return x && typeof x === 'object' && (x.get === g.state || (x.group === g.id));
}

// Controls that use the group itself (select, its active member, its memory).
function groupUses(doc, g) {
  const u = uses(doc);
  return [...new Set([...(u.groups[g.id] || []), ...(g.state ? u.states[g.state] || [] : [])])];
}

// Take a scene's pick in a group out of the document, whichever form it's in.
function dropPicks(d, g, value) {
  for (const sc of Object.values(d.scenes || {})) {
    if (sc.picks && sc.picks[g.id] !== undefined && (value === undefined || sc.picks[g.id] === value)) {
      delete sc.picks[g.id];
      if (!Object.keys(sc.picks).length) delete sc.picks;
    }
    if (sc.amp !== undefined && Object.keys(g.members || {}).includes(sc.amp) && (value === undefined || sc.amp === value))
      delete sc.amp;
  }
}

function removeGroup(doc, gid) {
  const g = doc.groups.find((x) => x.id === gid);
  const where = groupUses(doc, g);
  if (where.length) return { doc, refused: where };
  const d = clone(doc);
  dropPicks(d, g);
  d.groups = d.groups.filter((x) => x.id !== gid);
  if (g.state && !d.groups.some((x) => x.state === g.state)) d.state = (d.state || []).filter((s) => s.id !== g.state);
  return { doc: d };
}

// The enum memory behind a radio group, made from its members, or taken away.
function giveMemory(d, g) {
  const values = Object.keys(g.members || {});
  if (!values.length) return;
  d.state = d.state || [];
  const st = slug(g.id + '_choice', allIds(d));
  d.state.push({ id: st, type: 'enum', values, default: values[0] });
  g.state = st;
  g.min_active = 1; g.max_active = 1;
}
function takeMemory(d, g) {
  if (g.state) d.state = (d.state || []).filter((x) => x.id !== g.state);
  delete g.state; delete g.min_active; delete g.max_active;
  if (d.state && !d.state.length) delete d.state;
}

// One at a time ('radio') or just together ('set'). Refused while a control
// uses the one-at-a-time memory.
function setGroupKind(doc, gid, kind) {
  const g0 = doc.groups.find((x) => x.id === gid);
  if ((g0.kind || 'radio') === kind) return doc;
  if (kind === 'set') {
    const where = groupUses(doc, g0);
    if (where.length) return { doc, refused: where };
  }
  const d = clone(doc);
  const g = d.groups.find((x) => x.id === gid);
  g.kind = kind;
  if (kind === 'set') { dropPicks(d, g); takeMemory(d, g); }
  else giveMemory(d, g);
  return d;
}

// Put an effect in a group (out of any other), before `before` or at the end.
function addMember(doc, gid, effectId, before) {
  let d = clone(doc);
  const old = groupOf(d, effectId);
  if (old && old.id !== gid) {
    const r = removeMember(d, old.id, effectId);
    if (r.refused) return r;
    d = r.doc;
  }
  const g = d.groups.find((x) => x.id === gid);
  const entries = Object.entries(g.members || {}).filter(([, e]) => e !== effectId);
  const mine = (old && old.id === gid)
    ? Object.entries(g.members).find(([, e]) => e === effectId)
    : [slug(effectId, entries.map(([v]) => v)), effectId];
  const at = before ? entries.findIndex(([, e]) => e === before) : -1;
  entries.splice(at < 0 ? entries.length : at, 0, mine);
  g.members = Object.fromEntries(entries);
  if (isRadio(g)) {
    if (!g.state) giveMemory(d, g);
    else {
      // The memory's values follow the order on screen (it's the order `cycle` uses).
      const s = d.state.find((x) => x.id === g.state);
      if (s) s.values = entries.map(([v]) => v);
    }
  }
  return d;
}

// Take an effect out of its group. Refused while a control names its value.
function removeMember(doc, gid, effectId) {
  const g0 = doc.groups.find((x) => x.id === gid);
  const value = Object.keys(g0.members || {}).find((k) => g0.members[k] === effectId);
  if (value === undefined) return { doc };
  const where = valueUses(doc, g0, value).filter((w) => !w.startsWith('Scene '));
  if (where.length) return { doc, refused: where };
  const d = clone(doc);
  const g = d.groups.find((x) => x.id === gid);
  dropPicks(d, g, value);
  delete g.members[value];
  const s = (d.state || []).find((x) => x.id === g.state);
  if (s) {
    s.values = s.values.filter((v) => v !== value);
    if (!s.values.length) takeMemory(d, g);
    else if (s.default === value) s.default = s.values[0];
  }
  return { doc: d };
}

// Move an effect: into a group (or none), before another effect or at the end.
// This is what dragging does.
function moveEffect(doc, effectId, gid, before) {
  const old = groupOf(doc, effectId);
  if (gid) return addMember(doc, gid, effectId, before);
  let d = doc;
  if (old) {
    const r = removeMember(doc, old.id, effectId);
    if (r.refused) return r;
    d = r.doc;
  } else d = clone(doc);
  const keys = Object.keys(d.bindings).filter((k) => k !== effectId);
  const at = before ? keys.indexOf(before) : -1;
  keys.splice(at < 0 ? keys.length : at, 0, effectId);
  d.bindings = Object.fromEntries(keys.map((k) => [k, d.bindings[k]]));
  return d;
}

// --- scenes ----------------------------------------------------------------------

function sceneName(doc, sid) {
  const sc = (doc.scenes || {})[sid];
  return (sc && sc.name) || humanize(sid);
}

function addScene(doc, name) {
  const d = clone(doc);
  d.scenes = d.scenes || {};
  const id = slug(name, allIds(d));
  d.scenes[id] = { name, effects_on: [] };
  return { doc: d, id };
}

function renameScene(doc, sid, name) {
  const d = clone(doc);
  d.scenes[sid].name = name;
  return d;
}

function removeScene(doc, sid) {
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
function sceneCell(doc, sid, eid) {
  const sc = doc.scenes[sid];
  if ((sc.effects_on || []).includes(eid)) return 'on';
  return managed(doc).has(eid) ? 'off' : 'leave';
}

function setSceneEffect(doc, sid, eid, on) {
  const d = clone(doc);
  const sc = d.scenes[sid];
  const list = (sc.effects_on || []).filter((e) => e !== eid);
  if (on) list.push(eid);
  sc.effects_on = list;
  return d;
}

// The scene's choice in a one-at-a-time group (a member value), or null.
function scenePick(doc, sid, gid) {
  const sc = doc.scenes[sid];
  if (sc.picks && sc.picks[gid] !== undefined) return sc.picks[gid];
  const g = (doc.groups || []).find((x) => x.id === gid);
  if (g && sc.amp !== undefined && Object.keys(g.members || {}).includes(sc.amp)) {
    // `amp` belongs to the first group that has the value, as the compiler reads it.
    const owner = (doc.groups || []).find((x) => isRadio(x) && Object.keys(x.members || {}).includes(sc.amp));
    if (owner && owner.id === gid) return sc.amp;
  }
  return null;
}

// Set (or with null clear) a scene's pick in a group; an older `amp` for that
// group becomes a pick.
function setScenePick(doc, sid, gid, value) {
  const d = clone(doc);
  const sc = d.scenes[sid];
  const g = d.groups.find((x) => x.id === gid);
  if (sc.amp !== undefined && Object.keys(g.members || {}).includes(sc.amp)) delete sc.amp;
  sc.picks = sc.picks || {};
  if (value === null || value === undefined || value === '') delete sc.picks[gid];
  else sc.picks[gid] = value;
  if (!Object.keys(sc.picks).length) delete sc.picks;
  return d;
}

const api = {
  clone, humanize, slug, fresh, uses, controlName,
  effectName, effectMessage, groupOf, freeCc, addEffect, updateEffect, updateMessage,
  setMessage, numberKey, addParam, updateParam, removeParam, removeEffect,
  groupName, isRadio, addGroup, renameGroup, removeGroup, setGroupKind, groupUses,
  addMember, removeMember, moveEffect, valueUses,
  sceneName, addScene, renameScene, removeScene, managed, sceneCell, setSceneEffect,
  scenePick, setScenePick,
};
if (typeof module !== 'undefined' && module.exports) module.exports = api;
root.icapnModel = api;
})(typeof globalThis !== 'undefined' ? globalThis : this);
