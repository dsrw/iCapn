// The advanced editor (ADVANCED-EDITOR.md), step 1: the rig. Effects, the
// one-at-a-time groups and the scenes, edited as forms; every edit goes
// through app/model.js and can be undone.
(function () {
'use strict';
const { html, render, useState, useEffect, useMemo, useRef } = window.htmPreact;
const M = window.icapnModel;
const api = window.icapn;
const EX = window.ICAPN_EXAMPLES || {};
const DRAFT = 'icapn-draft';

function loadDraft() {
  try {
    const t = localStorage.getItem(DRAFT);
    if (t) return JSON.parse(t);
  } catch (e) {}
  return M.fresh();
}
function saveDraft(doc) {
  try { localStorage.setItem(DRAFT, JSON.stringify(doc, null, 2)); } catch (e) {}
}

// A dark tint per effect, so the stompboxes are told apart.
function tint(id) {
  let h = 0;
  for (const c of id) h = (h * 31 + c.charCodeAt(0)) >>> 0;
  return `light-dark(hsl(${h % 360} 30% 92%), hsl(${h % 360} 22% 17%))`;
}

function msgText(m) {
  if (!m) return 'no message';
  const ch = m.channel ? ' · ch ' + m.channel : '';
  if (m.type === 'pc') return 'PC ' + m.program + ch;
  if (m.type === 'note') return 'Note ' + m.note + ch;
  return 'CC ' + m.cc + ch;
}

// --- small inputs ---------------------------------------------------------------

// Text that commits on change (blur or Enter), so each edit is one undo step.
function Text({ value, onCommit, cls = 'in', label, placeholder }) {
  return html`<input class=${cls} value=${value ?? ''} aria-label=${label} placeholder=${placeholder}
    onChange=${(e) => onCommit(e.target.value.trim())}
    onKeyDown=${(e) => { if (e.key === 'Enter') e.target.blur(); }} />`;
}

function Num({ value, onCommit, min = 0, max = 127, label, placeholder }) {
  return html`<input class="in num" type="number" min=${min} max=${max} value=${value ?? ''} aria-label=${label}
    placeholder=${placeholder}
    onChange=${(e) => {
      const t = e.target.value;
      if (t === '') return onCommit(null);
      const v = Math.max(min, Math.min(max, Math.round(+t)));
      e.target.value = v;
      onCommit(v);
    }} />`;
}

function Channel({ value, onCommit, label = 'Channel' }) {
  return html`<select class="in" aria-label=${label} value=${value ?? ''}
    onChange=${(e) => onCommit(e.target.value === '' ? null : +e.target.value)}>
    <option value="">Default</option>
    ${Array.from({ length: 16 }, (_, i) => html`<option value=${i + 1}>${i + 1}</option>`)}
  </select>`;
}

function TypePick({ value, onCommit, label }) {
  return html`<select class="in" aria-label=${label} value=${value}
    onChange=${(e) => onCommit(e.target.value)}>
    <option value="cc">CC</option><option value="pc">PC</option><option value="note">Note</option>
  </select>`;
}

// --- the rig strip -------------------------------------------------------------

// A stompbox. `plus`, on the last one of a row, is the + in its corner that adds
// another.
function Stomp({ doc, id, sel, pick, dragging, dnd, plus }) {
  const b = doc.bindings[id];
  const n = (b.params || []).length;
  return html`<div class="slot">
    <button class=${'stomp' + (sel ? ' sel' : '') + (dragging ? ' dragging' : '')}
      style=${{ '--tint': tint(id) }} onClick=${pick} aria-pressed=${sel} ...${dnd}>
      <span class="led"></span>
      <b>${M.effectName(doc, id)}</b>
      <small>${msgText(M.effectMessage(b))}</small>
      <span class="knobs" aria-hidden="true">${Array.from({ length: n }, () => html`<i></i>`)}</span>
    </button>
    ${plus && html`<button class="corner" onClick=${plus.onClick} aria-label=${plus.label}>+</button>`}
  </div>`;
}

const nextGroupName = (d) => 'Group ' + ((d.groups || []).length + 1);

// The rig: loose effects, the groups and the scenes. Effects are dragged
// between them; dropping one on the narrow + at the end makes a new group.
function Rig({ doc, sel, select, edit }) {
  const [drag, setDrag] = useState(null);   // the effect being dragged
  const [over, setOver] = useState(null);   // the box it's over
  const [menu, setMenu] = useState(false);  // the "new group or scene" choice
  const loose = Object.keys(doc.bindings || {}).filter((id) => !M.groupOf(doc, id));
  const sids = Object.keys(doc.scenes || {});
  const is = (kind, id) => sel && sel.kind === kind && sel.id === id;
  const newEffect = (gid) => edit((d) => {
    const r = M.addEffect(d, 'Effect ' + (Object.keys(d.bindings || {}).length + 1), gid);
    return { doc: r.doc, sel: { kind: 'effect', id: r.id } };
  });
  const newGroup = () => edit((d) => {
    const r = M.addGroup(d, nextGroupName(d));
    return { doc: r.doc, sel: { kind: 'group', id: r.id } };
  });
  const newScene = () => edit((d) => {
    const r = M.addScene(d, 'Scene ' + (Object.keys(d.scenes || {}).length + 1));
    return { doc: r.doc, sel: { kind: 'scene', id: r.id } };
  });
  const end = () => { setDrag(null); setOver(null); };
  // Drop into a group (null: no group, '+': a new one), before an effect or at the end.
  const drop = (gid, before) => (e) => {
    e.preventDefault(); e.stopPropagation();
    const id = drag || e.dataTransfer.getData('text/plain');
    end();
    if (!id || id === before) return;
    edit((d) => {
      if (gid !== '+') return M.moveEffect(d, id, gid, before);
      const g = M.addGroup(d, nextGroupName(d));
      const m = M.moveEffect(g.doc, id, g.id);
      return m.refused ? m : { doc: m, sel: { kind: 'group', id: g.id } };
    });
  };
  const target = (key, gid) => ({
    onDragOver: (e) => { if (!drag) return; e.preventDefault(); e.dataTransfer.dropEffect = 'move'; if (over !== key) setOver(key); },
    onDragLeave: (e) => { if (!e.currentTarget.contains(e.relatedTarget)) setOver((o) => (o === key ? null : o)); },
    onDrop: drop(gid),
  });
  const stomp = (id, gid, plus) => html`<${Stomp} doc=${doc} id=${id} sel=${is('effect', id)} plus=${plus}
    dragging=${drag === id} pick=${() => select({ kind: 'effect', id })}
    dnd=${{
      draggable: true,
      onDragStart: (e) => { e.dataTransfer.setData('text/plain', id); e.dataTransfer.effectAllowed = 'move'; setDrag(id); setMenu(false); },
      onDragEnd: end,
      onDragOver: (e) => { if (drag) { e.preventDefault(); e.stopPropagation(); setOver(gid || '-'); } },
      onDrop: drop(gid, id),
    }} />`;
  const boxCls = (key, extra) => 'box' + (extra || '') + (over === key ? ' over' : '');
  // What the narrow + at the end can make: a group, and a scene while there are none.
  const kinds = sids.length ? ['group'] : ['group', 'scene'];
  const make = (k) => { setMenu(false); k === 'scene' ? newScene() : newGroup(); };
  return html`<section class="rig" aria-label="Your rig">
    <div class=${boxCls('-')} ...${target('-', null)}>
      <h3><span>Effects</span></h3>
      <div class="row">
        ${loose.length
          ? loose.map((id, i) => stomp(id, null, i === loose.length - 1 && { onClick: () => newEffect(), label: 'Add an effect' }))
          : html`<button class="add narrow" onClick=${() => newEffect()} aria-label="Add an effect">+</button>`}
      </div>
    </div>
    ${(doc.groups || []).map((g) => {
      const members = Object.values(g.members || {});
      return html`<div class=${boxCls(g.id, (is('group', g.id) ? ' sel' : '') + (members.length ? '' : ' empty'))} ...${target(g.id, g.id)}>
        <h3><button class="title" onClick=${() => select({ kind: 'group', id: g.id })}>${M.groupName(g)}</button>
          <button class="tplus" onClick=${() => newEffect(g.id)} aria-label=${'Add an effect to ' + M.groupName(g)}>+</button></h3>
        <div class="row">
          ${members.length ? members.map((id) => stomp(id, g.id)) : html`<p class="hint">Drag effects here</p>`}
        </div>
      </div>`;
    })}
    ${sids.length > 0 && html`<div class=${'box' + (sel && sel.kind === 'scene' ? ' sel' : '')}>
      <h3><span>Scenes</span><button class="tplus" onClick=${newScene} aria-label="Add a scene">+</button></h3>
      <div class="row">
        ${sids.map((sid) => html`<button class=${'chip' + (is('scene', sid) ? ' sel' : '')}
          onClick=${() => select({ kind: 'scene', id: sid })}>${M.sceneName(doc, sid)}</button>`)}
      </div>
    </div>`}
    <div class="maker">
      <button class=${'add narrow' + (over === '+' ? ' over' : '') + (drag ? ' drop' : '')} ...${target('+', '+')}
        aria-label=${drag ? 'Drop here for a new group' : kinds.length > 1 ? 'Add a group or a scene' : 'Add a group'}
        aria-expanded=${kinds.length > 1 ? menu : undefined}
        onClick=${() => (kinds.length > 1 ? setMenu(!menu) : make('group'))}>${drag ? 'New group' : '+'}</button>
      ${menu && html`<div class="menu" role="menu" onKeyDown=${(e) => e.key === 'Escape' && setMenu(false)}>
        ${kinds.map((k) => html`<button role="menuitem" onClick=${() => make(k)}>${k === 'group' ? 'Group' : 'Scene'}</button>`)}
      </div>`}
    </div>
  </section>`;
}

// --- side panels ------------------------------------------------------------------

function UsedBy({ list }) {
  if (!list || !list.length) return html`<p class="note">Not used by any control yet.</p>`;
  return html`<p class="note">Used by ${list.join(', ')}.</p>`;
}

function EffectPanel({ doc, id, edit, select }) {
  const b = doc.bindings[id];
  if (!b) return null;
  const m = M.effectMessage(b) || { type: 'cc', cc: 0 };
  const kind = b.select && !b.bypass ? 'select' : 'bypass';
  const g = M.groupOf(doc, id);
  const u = M.uses(doc).effects[id];
  const setMsg = (patch) => edit((d) => M.updateMessage(d, id, patch));
  const numKey = M.numberKey(m.type);
  return html`<div class="kicker">Effect${g ? ' in ' + M.groupName(g) : ''}</div>
    <h2>${M.effectName(doc, id)}</h2>
    <div class="form">
      <span>Name</span>
      <${Text} label="Name" value=${M.effectName(doc, id)} onCommit=${(v) => v && edit((d) => M.updateEffect(d, id, { name: v }))} />
      <span>Sends</span>
      <div class="row">
        <${TypePick} label="Message type" value=${m.type} onCommit=${(t) => setMsg({ type: t })} />
        <${Num} label=${m.type === 'pc' ? 'Program' : m.type === 'note' ? 'Note' : 'CC number'} value=${m[numKey]}
          onCommit=${(v) => setMsg({ number: v ?? 0 })} />
        <${Channel} value=${m.channel} onCommit=${(v) => setMsg({ channel: v })} />
      </div>
      ${kind === 'bypass' && m.type === 'cc' && html`
        <span>On / off</span>
        <div class="row">
          <${Num} label="Value for on" placeholder="127" value=${b.on_value} onCommit=${(v) => edit((d) => M.updateEffect(d, id, { on_value: v }))} />
          <${Num} label="Value for off" placeholder="0" value=${b.off_value} onCommit=${(v) => edit((d) => M.updateEffect(d, id, { off_value: v }))} />
        </div>`}
      <span>Pedal</span>
      <div class="row">
        ${b.position
          ? html`<${Num} label="Position CC" value=${b.position.cc} onCommit=${(v) => edit((d) => v === null
              ? M.updateEffect(d, id, { position: null })
              : M.updateEffect(d, id, { position: M.setMessage(b.position, { number: v }) }))} />
            <span class="note">CC an expression pedal sends its position on</span>`
          : html`<button class="btn link" onClick=${() => edit((d) => M.updateEffect(d, id,
              { position: Object.assign({ type: 'cc', cc: M.freeCc(d) }, m.channel ? { channel: m.channel } : {}) }))}>
              + an expression pedal controls it</button>`}
      </div>
    </div>

    <h4>Params</h4>
    <p class="note">The knobs a switch can edit when it's held.</p>
    ${(b.params || []).length > 0 && html`<table class="params">
      <thead><tr><th>Name</th><th>CC</th><th>Min</th><th>Max</th><th>Start</th><th></th></tr></thead>
      <tbody>${b.params.map((p, i) => html`<tr>
        <td><${Text} label="Param name" value=${p.label || p.id} onCommit=${(v) => v && edit((d) => M.updateParam(d, id, i, { label: v }))} /></td>
        <td><${Num} label="Param CC" value=${p.midi && (p.midi.cc ?? p.midi.program ?? p.midi.note)} onCommit=${(v) => edit((d) => M.updateParam(d, id, i, { midi: { number: v ?? 0 } }))} /></td>
        <td><${Num} label="Min" placeholder="0" value=${p.min} onCommit=${(v) => edit((d) => M.updateParam(d, id, i, { min: v }))} /></td>
        <td><${Num} label="Max" placeholder="127" value=${p.max} onCommit=${(v) => edit((d) => M.updateParam(d, id, i, { max: v }))} /></td>
        <td><${Num} label="Starting value" placeholder="64" value=${p.default} onCommit=${(v) => edit((d) => M.updateParam(d, id, i, { default: v }))} /></td>
        <td><button class="btn link" aria-label=${'Remove ' + (p.label || p.id)} onClick=${() => edit((d) => M.removeParam(d, id, i))}>✕</button></td>
      </tr>`)}</tbody></table>`}
    <div><button class="btn" onClick=${() => edit((d) => M.addParam(d, id, 'Param ' + ((b.params || []).length + 1)))}>+ param</button></div>

    <${UsedBy} list=${u} />
    <div><button class="btn danger" onClick=${() => edit((d) => {
      const r = M.removeEffect(d, id);
      return r.refused ? r : { doc: r.doc, sel: null };
    })}>Delete effect</button></div>`;
}

function GroupPanel({ doc, id, edit }) {
  const g = (doc.groups || []).find((x) => x.id === id);
  if (!g) return null;
  return html`<div class="kicker">Group</div>
    <h2>${M.groupName(g)}</h2>
    <div class="form">
      <span>Name</span>
      <${Text} label="Group name" value=${M.groupName(g)} onCommit=${(v) => v && edit((d) => M.renameGroup(d, id, v))} />
      <span>Effects</span>
      <select class="in" aria-label="How the group's effects go on" value=${g.kind || 'radio'}
        onChange=${(e) => edit((d) => M.setGroupKind(d, id, e.target.value))}>
        <option value="radio">One at a time</option>
        <option value="set">Any combination</option>
      </select>
    </div>
    ${!Object.keys(g.members || {}).length && html`<p class="note">Drag effects here, or pick this group on an effect.</p>`}
    <${UsedBy} list=${M.groupUses(doc, g)} />
    <div><button class="btn danger" onClick=${() => edit((d) => {
      const r = M.removeGroup(d, id);
      return r.refused ? r : { doc: r.doc, sel: null };
    })}>Delete group</button></div>`;
}

function ScenePanel({ doc, id, edit, select }) {
  const sids = Object.keys(doc.scenes || {});
  // Effects of one-at-a-time groups are picked per group; the rest are on or off.
  const effects = Object.keys(doc.bindings || {}).filter((e) => { const g = M.groupOf(doc, e); return !g || !M.isRadio(g); });
  const choices = (doc.groups || []).filter((g) => M.isRadio(g) && Object.keys(g.members || {}).length);
  const u = M.uses(doc).scenes;
  const next = { on: false, off: true, leave: true };
  return html`<div class="kicker">Scenes</div>
    <h2>Which effects each scene turns on</h2>
    <p class="note">Applying a scene turns on what it lists and turns off the other effects the scenes use. Effects no scene uses are left alone. For each one-at-a-time group, it can pick one.</p>
    <div class="grid" style=${{ '--n': sids.length }}><table>
      <thead><tr><th></th>${sids.map((sid) => html`<th class=${'sc' + (sid === id ? ' sel' : '')}>
        <${Text} label="Scene name" value=${M.sceneName(doc, sid)} onCommit=${(v) => v && edit((d) => M.renameScene(d, sid, v))} />
      </th>`)}</tr></thead>
      <tbody>
        ${choices.map((g) => html`<tr><td title=${M.groupName(g)}>${M.groupName(g)}</td>${sids.map((sid) => html`<td>
          <select class="in" aria-label=${M.groupName(g) + ' in ' + M.sceneName(doc, sid)} value=${M.scenePick(doc, sid, g.id) ?? ''}
            onChange=${(e) => edit((d) => M.setScenePick(d, sid, g.id, e.target.value || null))}>
            <option value="">Leave</option>
            ${Object.entries(g.members).map(([v, e]) => html`<option value=${v}>${M.effectName(doc, e)}</option>`)}
          </select></td>`)}</tr>`)}
        ${effects.map((e) => html`<tr><td>${M.effectName(doc, e)}</td>${sids.map((sid) => {
          const c = M.sceneCell(doc, sid, e);
          return html`<td><button class=${'cell ' + c} aria-label=${M.effectName(doc, e) + ' in ' + M.sceneName(doc, sid) + ': ' + c}
            onClick=${() => edit((d) => M.setSceneEffect(d, sid, e, next[c]))}>${c === 'on' ? 'On' : c === 'off' ? 'Off' : 'Leave'}</button></td>`;
        })}</tr>`)}
        <tr><td></td>${sids.map((sid) => html`<td>
          <button class="btn link danger" title=${u[sid] ? 'Used by ' + u[sid].join(', ') : ''}
            onClick=${() => edit((d) => {
              const r = M.removeScene(d, sid);
              return r.refused ? r : { doc: r.doc, sel: null };
            })}>Delete</button></td>`)}</tr>
      </tbody>
    </table></div>
    ${!effects.length && html`<p class="note">Add some effects first.</p>`}`;
}

function Panel(props) {
  const { sel } = props;
  if (!sel) return html`<p class="note">Pick an effect, a group or a scene to set it up.</p>`;
  if (sel.kind === 'effect') return html`<${EffectPanel} ...${props} id=${sel.id} />`;
  if (sel.kind === 'group') return html`<${GroupPanel} ...${props} id=${sel.id} />`;
  if (sel.kind === 'scene') return html`<${ScenePanel} ...${props} id=${sel.id} />`;
  return null;
}

// --- the app ---------------------------------------------------------------------

function App() {
  const [st, setSt] = useState(() => ({ doc: loadDraft(), past: [], future: [], sel: null }));
  const [toast, setToast] = useState(null);
  const toastTimer = useRef(0);
  const { doc } = st;

  const say = (text) => {
    setToast(text);
    clearTimeout(toastTimer.current);
    toastTimer.current = setTimeout(() => setToast(null), 4000);
  };

  // Apply an edit: fn(doc) gives a document, or {doc, sel}, or {refused: [...]}.
  const edit = (fn) => setSt((s) => {
    let r = fn(s.doc);
    if (r && r.refused) { say('Can’t yet: used by ' + r.refused.join(', ') + '.'); return s; }
    const out = r && r.doc && !r.icapn_dsl ? r : { doc: r };
    if (JSON.stringify(out.doc) === JSON.stringify(s.doc)) return 'sel' in out ? { ...s, sel: out.sel } : s;
    return { doc: out.doc, past: [...s.past.slice(-199), s.doc], future: [], sel: 'sel' in out ? out.sel : s.sel };
  });
  const undo = () => setSt((s) => s.past.length
    ? { ...s, doc: s.past[s.past.length - 1], past: s.past.slice(0, -1), future: [s.doc, ...s.future] } : s);
  const redo = () => setSt((s) => s.future.length
    ? { ...s, doc: s.future[0], past: [...s.past, s.doc], future: s.future.slice(1) } : s);
  const select = (sel) => setSt((s) => ({ ...s, sel }));

  // Not on first load: a draft that didn't parse stays until something is edited.
  const loaded = useRef(true);
  useEffect(() => { if (loaded.current) { loaded.current = false; return; } saveDraft(doc); }, [doc]);
  useEffect(() => {
    const key = (e) => {
      if (!(e.metaKey || e.ctrlKey) || e.key.toLowerCase() !== 'z') return;
      if (e.target.matches && e.target.matches('input[type=text], input:not([type]), textarea')) return;
      e.preventDefault();
      e.shiftKey ? redo() : undo();
    };
    addEventListener('keydown', key);
    return () => removeEventListener('keydown', key);
  }, []);

  // Drop a selection that no longer exists (after undo, say).
  const sel = st.sel && (
    (st.sel.kind === 'effect' && !(doc.bindings || {})[st.sel.id]) ||
    (st.sel.kind === 'group' && !(doc.groups || []).some((g) => g.id === st.sel.id)) ||
    (st.sel.kind === 'scene' && !(doc.scenes || {})[st.sel.id] && !Object.keys(doc.scenes || {}).length)
  ) ? null : st.sel;

  const result = useMemo(() => (api ? api.compile(JSON.stringify(doc)) : null), [doc]);

  return html`<header>
      <span class="brand">iCap'n</span>
      <${Text} cls="in name" label="Pedal name" value=${(doc.device || {}).name} onCommit=${(v) => edit((d) => {
        const nd = M.clone(d); nd.device = Object.assign({}, nd.device, { name: v || 'My pedal' }); return nd;
      })} />
      <label class="field">Default channel
        <select class="in" value=${(doc.device || {}).default_channel || 1} onChange=${(e) => edit((d) => {
          const nd = M.clone(d); nd.device = Object.assign({}, nd.device, { default_channel: +e.target.value }); return nd;
        })}>${Array.from({ length: 16 }, (_, i) => html`<option value=${i + 1}>${i + 1}</option>`)}</select>
      </label>
      <span class="grow"></span>
      <select class="in" aria-label="Start from" value="" onChange=${(e) => {
        const k = e.target.value;
        if (!k) return;
        edit(() => ({ doc: k === '-new' ? M.fresh() : M.clone(EX[k]), sel: null }));
        e.target.value = '';
      }}>
        <option value="">Start from…</option>
        <option value="-new">A new pedal</option>
        ${Object.keys(EX).map((k) => html`<option value=${k}>Example: ${k}</option>`)}
      </select>
      <button class="btn" onClick=${undo} disabled=${!st.past.length} aria-label="Undo">Undo</button>
      <button class="btn" onClick=${redo} disabled=${!st.future.length} aria-label="Redo">Redo</button>
      ${result && html`<span class=${'status ' + (result.ok ? 'ok' : 'err')} title=${result.ok ? '' : result.error}>
        ${result.ok ? 'Compiles' : 'Doesn’t compile'}</span>`}
      <a class="btn" href="../index.html">Text editor</a>
    </header>
    <${Rig} doc=${doc} sel=${sel} select=${select} edit=${edit} />
    <main>
      <section class="stage">
        <div class="placeholder">The pedal, its switches and the lines between them come next.<br/>
          Until then, set up controls in the text editor: it shares this draft.</div>
        ${result && !result.ok && html`<p class="warn">${result.error}</p>`}
      </section>
      <aside class="panel" aria-label="Details">
        <${Panel} doc=${doc} sel=${sel} edit=${edit} select=${select} />
      </aside>
    </main>
    ${toast && html`<div class="toast" role="status">${toast}</div>`}`;
}

render(html`<${App} />`, document.getElementById('app'));
})();
