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

function load_draft() {
  try {
    const t = localStorage.getItem(DRAFT);
    if (t) return JSON.parse(t);
  } catch (e) {}
  return M.fresh();
}
function save_draft(doc) {
  try { localStorage.setItem(DRAFT, JSON.stringify(doc, null, 2)); } catch (e) {}
}

// A dark tint per effect, so the stompboxes are told apart.
function tint(id) {
  let h = 0;
  for (const c of id) h = (h * 31 + c.charCodeAt(0)) >>> 0;
  return `light-dark(hsl(${h % 360} 30% 92%), hsl(${h % 360} 22% 17%))`;
}

function msg_text(m) {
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

function Stomp({ doc, id, sel, pick, small }) {
  const b = doc.bindings[id];
  const n = (b.params || []).length;
  return html`<button class=${'stomp' + (small ? ' small' : '') + (sel ? ' sel' : '')}
    style=${{ '--tint': tint(id) }} onClick=${pick} aria-pressed=${sel}>
    <span class="led"></span>
    <b>${M.effect_name(doc, id)}</b>
    ${!small && html`<small>${msg_text(M.effect_message(b))}</small>
      <span class="knobs" aria-hidden="true">${Array.from({ length: n }, () => html`<i></i>`)}</span>`}
  </button>`;
}

function Rig({ doc, sel, select, edit }) {
  const loose = Object.keys(doc.bindings || {}).filter((id) => !M.group_of(doc, id));
  const is = (kind, id) => sel && sel.kind === kind && sel.id === id;
  const new_effect = (gid) => edit((d) => {
    const r = M.add_effect(d, 'Effect ' + (Object.keys(d.bindings || {}).length + 1), gid);
    return { doc: r.doc, sel: { kind: 'effect', id: r.id } };
  });
  return html`<section class="rig" aria-label="Your rig">
    <div class="box">
      <h3>Effects</h3>
      <div class="row">
        ${loose.map((id) => html`<${Stomp} doc=${doc} id=${id} sel=${is('effect', id)}
          pick=${() => select({ kind: 'effect', id })} />`)}
        <button class="add tall" onClick=${() => new_effect()} aria-label="Add an effect">+</button>
      </div>
    </div>
    ${(doc.groups || []).map((g) => html`<div class=${'box' + (is('group', g.id) ? ' sel' : '')}>
      <h3><button onClick=${() => select({ kind: 'group', id: g.id })}>${M.group_name(g)} · one at a time</button></h3>
      <div class="row">
        ${Object.values(g.members || {}).map((id) => html`<${Stomp} small doc=${doc} id=${id}
          sel=${is('effect', id)} pick=${() => select({ kind: 'effect', id })} />`)}
        <button class="add" onClick=${() => new_effect(g.id)} aria-label=${'Add an effect to ' + M.group_name(g)}>+</button>
      </div>
    </div>`)}
    <button class="add wide" onClick=${() => select({ kind: 'add-group' })}>+ group</button>
    <div class=${'box' + (sel && sel.kind === 'scene' ? ' sel' : '')}>
      <h3>Scenes · which effects are on, and the amp</h3>
      <div class="row">
        ${Object.keys(doc.scenes || {}).map((sid) => html`<button class=${'chip' + (is('scene', sid) ? ' sel' : '')}
          onClick=${() => select({ kind: 'scene', id: sid })}>${M.scene_name(doc, sid)}</button>`)}
        <button class="add" aria-label="Add a scene" onClick=${() => edit((d) => {
          const r = M.add_scene(d, 'Scene ' + (Object.keys(d.scenes || {}).length + 1));
          return { doc: r.doc, sel: { kind: 'scene', id: r.id } };
        })}>+</button>
      </div>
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
  const m = M.effect_message(b) || { type: 'cc', cc: 0 };
  const kind = b.select && !b.bypass ? 'select' : 'bypass';
  const g = M.group_of(doc, id);
  const u = M.uses(doc).effects[id];
  const set_msg = (patch) => edit((d) => M.update_message(d, id, patch));
  const num_key = M.number_key(m.type);
  return html`<div class="kicker">Effect${g ? ' in ' + M.group_name(g) : ''}</div>
    <h2>${M.effect_name(doc, id)}</h2>
    <div class="form">
      <span>Name</span>
      <${Text} label="Name" value=${M.effect_name(doc, id)} onCommit=${(v) => v && edit((d) => M.update_effect(d, id, { name: v }))} />
      <span>Group</span>
      <select class="in" aria-label="Group" value=${g ? g.id : ''} onChange=${(e) => edit((d) => {
        const to = e.target.value;
        if (!to) return g ? M.remove_member(d, g.id, id) : d;
        return M.add_member(d, to, id);
      })}>
        <option value="">None: on and off by itself</option>
        ${(doc.groups || []).map((x) => html`<option value=${x.id}>${M.group_name(x)}</option>`)}
      </select>
      <span>Sends</span>
      <div class="row">
        <${TypePick} label="Message type" value=${m.type} onCommit=${(t) => set_msg({ type: t })} />
        <${Num} label=${m.type === 'pc' ? 'Program' : m.type === 'note' ? 'Note' : 'CC number'} value=${m[num_key]}
          onCommit=${(v) => set_msg({ number: v ?? 0 })} />
        <${Channel} value=${m.channel} onCommit=${(v) => set_msg({ channel: v })} />
      </div>
      ${kind === 'bypass' && m.type === 'cc' && html`
        <span>On / off</span>
        <div class="row">
          <${Num} label="Value for on" placeholder="127" value=${b.on_value} onCommit=${(v) => edit((d) => M.update_effect(d, id, { on_value: v }))} />
          <${Num} label="Value for off" placeholder="0" value=${b.off_value} onCommit=${(v) => edit((d) => M.update_effect(d, id, { off_value: v }))} />
        </div>`}
      <span>Pedal</span>
      <div class="row">
        ${b.position
          ? html`<${Num} label="Position CC" value=${b.position.cc} onCommit=${(v) => edit((d) => v === null
              ? M.update_effect(d, id, { position: null })
              : M.update_effect(d, id, { position: M.set_message(b.position, { number: v }) }))} />
            <span class="note">CC an expression pedal sends its position on</span>`
          : html`<button class="btn link" onClick=${() => edit((d) => M.update_effect(d, id,
              { position: Object.assign({ type: 'cc', cc: M.free_cc(d) }, m.channel ? { channel: m.channel } : {}) }))}>
              + an expression pedal controls it</button>`}
      </div>
    </div>

    <h4>Params</h4>
    <p class="note">The knobs a switch can edit when it's held.</p>
    ${(b.params || []).length > 0 && html`<table class="params">
      <thead><tr><th>Name</th><th>CC</th><th>Min</th><th>Max</th><th>Start</th><th></th></tr></thead>
      <tbody>${b.params.map((p, i) => html`<tr>
        <td><${Text} label="Param name" value=${p.label || p.id} onCommit=${(v) => v && edit((d) => M.update_param(d, id, i, { label: v }))} /></td>
        <td><${Num} label="Param CC" value=${p.midi && (p.midi.cc ?? p.midi.program ?? p.midi.note)} onCommit=${(v) => edit((d) => M.update_param(d, id, i, { midi: { number: v ?? 0 } }))} /></td>
        <td><${Num} label="Min" placeholder="0" value=${p.min} onCommit=${(v) => edit((d) => M.update_param(d, id, i, { min: v }))} /></td>
        <td><${Num} label="Max" placeholder="127" value=${p.max} onCommit=${(v) => edit((d) => M.update_param(d, id, i, { max: v }))} /></td>
        <td><${Num} label="Starting value" placeholder="64" value=${p.default} onCommit=${(v) => edit((d) => M.update_param(d, id, i, { default: v }))} /></td>
        <td><button class="btn link" aria-label=${'Remove ' + (p.label || p.id)} onClick=${() => edit((d) => M.remove_param(d, id, i))}>✕</button></td>
      </tr>`)}</tbody></table>`}
    <div><button class="btn" onClick=${() => edit((d) => M.add_param(d, id, 'Param ' + ((b.params || []).length + 1)))}>+ param</button></div>

    <${UsedBy} list=${u} />
    <div><button class="btn danger" onClick=${() => edit((d) => {
      const r = M.remove_effect(d, id);
      return r.refused ? r : { doc: r.doc, sel: null };
    })}>Delete effect</button></div>`;
}

function GroupPanel({ doc, id, edit }) {
  const g = (doc.groups || []).find((x) => x.id === id);
  if (!g) return null;
  const members = Object.values(g.members || {});
  const others = Object.keys(doc.bindings || {}).filter((e) => !members.includes(e));
  const u = M.uses(doc);
  return html`<div class="kicker">Group · one at a time</div>
    <h2>${M.group_name(g)}</h2>
    <p class="note">Picking one of these turns the others off, like choosing an amp or a channel.</p>
    <div class="form">
      <span>Name</span>
      <${Text} label="Group name" value=${M.group_name(g)} onCommit=${(v) => v && edit((d) => M.rename_group(d, id, v))} />
    </div>
    <h4>In this group</h4>
    ${members.length
      ? html`<table><tbody>${members.map((e) => html`<tr>
          <td>${M.effect_name(doc, e)}</td>
          <td style="text-align:right"><button class="btn link" onClick=${() => edit((d) => M.remove_member(d, id, e))}>Take out</button></td>
        </tr>`)}</tbody></table>`
      : html`<p class="note">Empty. An empty group isn't sent to the pedal.</p>`}
    ${others.length > 0 && html`<div class="row">
      <select class="in" aria-label="Add an effect to this group" value="" onChange=${(e) => e.target.value && edit((d) => M.add_member(d, id, e.target.value))}>
        <option value="">Move an effect in…</option>
        ${others.map((e) => html`<option value=${e}>${M.effect_name(doc, e)}${M.group_of(doc, e) ? ' (from ' + M.group_name(M.group_of(doc, e)) + ')' : ''}</option>`)}
      </select>
    </div>`}
    <${UsedBy} list=${[...new Set([...(u.groups[id] || []), ...(g.state ? u.states[g.state] || [] : [])])]} />
    <div><button class="btn danger" onClick=${() => edit((d) => {
      const r = M.remove_group(d, id);
      return r.refused ? r : { doc: r.doc, sel: null };
    })}>Delete group</button></div>`;
}

function AddGroupPanel({ doc, edit }) {
  return html`<div class="kicker">New group</div>
    <h2>One at a time</h2>
    <p class="note">A group holds effects where only one is on at once: amps, amp channels, a set of drives.</p>
    <div><button class="btn" onClick=${() => edit((d) => {
      const name = 'Group ' + String.fromCharCode(65 + (d.groups || []).length);
      const nd = M.add_group(d, name);
      return { doc: nd, sel: { kind: 'group', id: nd.groups[nd.groups.length - 1].id } };
    })}>Add a group</button></div>`;
}

function ScenePanel({ doc, id, edit, select }) {
  const sids = Object.keys(doc.scenes || {});
  const effects = Object.keys(doc.bindings || {}).filter((e) => !M.group_of(doc, e));
  const choices = (doc.groups || []).filter((g) => Object.keys(g.members || {}).length);
  const u = M.uses(doc).scenes;
  const next = { on: false, off: true, leave: true };
  return html`<div class="kicker">Scenes</div>
    <h2>Which effects each scene turns on</h2>
    <p class="note">Applying a scene turns on what it lists and turns off the other effects the scenes use. Effects no scene uses are left alone.</p>
    <div class="grid" style=${{ '--n': sids.length }}><table>
      <thead><tr><th></th>${sids.map((sid) => html`<th class=${'sc' + (sid === id ? ' sel' : '')}>
        <${Text} label="Scene name" value=${M.scene_name(doc, sid)} onCommit=${(v) => v && edit((d) => M.rename_scene(d, sid, v))} />
      </th>`)}</tr></thead>
      <tbody>
        ${choices.length > 0 && html`<tr><td>Pick</td>${sids.map((sid) => html`<td>
          <select class="in" aria-label=${'Amp in ' + M.scene_name(doc, sid)} value=${doc.scenes[sid].amp ?? ''}
            onChange=${(e) => edit((d) => M.set_scene_amp(d, sid, e.target.value || null))}>
            <option value="">Leave</option>
            ${choices.map((g) => html`<optgroup label=${M.group_name(g)}>
              ${Object.entries(g.members).map(([v, e]) => html`<option value=${v}>${M.effect_name(doc, e)}</option>`)}
            </optgroup>`)}
          </select></td>`)}</tr>`}
        ${effects.map((e) => html`<tr><td>${M.effect_name(doc, e)}</td>${sids.map((sid) => {
          const c = M.scene_cell(doc, sid, e);
          return html`<td><button class=${'cell ' + c} aria-label=${M.effect_name(doc, e) + ' in ' + M.scene_name(doc, sid) + ': ' + c}
            onClick=${() => edit((d) => M.set_scene_effect(d, sid, e, next[c]))}>${c === 'on' ? 'On' : c === 'off' ? 'Off' : 'Leave'}</button></td>`;
        })}</tr>`)}
        <tr><td></td>${sids.map((sid) => html`<td>
          <button class="btn link danger" title=${u[sid] ? 'Used by ' + u[sid].join(', ') : ''}
            onClick=${() => edit((d) => {
              const r = M.remove_scene(d, sid);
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
  if (sel.kind === 'add-group') return html`<${AddGroupPanel} ...${props} />`;
  if (sel.kind === 'scene') return html`<${ScenePanel} ...${props} id=${sel.id} />`;
  return null;
}

// --- the app ---------------------------------------------------------------------

function App() {
  const [st, set_st] = useState(() => ({ doc: load_draft(), past: [], future: [], sel: null }));
  const [toast, set_toast] = useState(null);
  const toast_timer = useRef(0);
  const { doc } = st;

  const say = (text) => {
    set_toast(text);
    clearTimeout(toast_timer.current);
    toast_timer.current = setTimeout(() => set_toast(null), 4000);
  };

  // Apply an edit: fn(doc) gives a document, or {doc, sel}, or {refused: [...]}.
  const edit = (fn) => set_st((s) => {
    let r = fn(s.doc);
    if (r && r.refused) { say('Can’t yet: used by ' + r.refused.join(', ') + '.'); return s; }
    const out = r && r.doc && !r.icapn_dsl ? r : { doc: r };
    if (JSON.stringify(out.doc) === JSON.stringify(s.doc)) return 'sel' in out ? { ...s, sel: out.sel } : s;
    return { doc: out.doc, past: [...s.past.slice(-199), s.doc], future: [], sel: 'sel' in out ? out.sel : s.sel };
  });
  const undo = () => set_st((s) => s.past.length
    ? { ...s, doc: s.past[s.past.length - 1], past: s.past.slice(0, -1), future: [s.doc, ...s.future] } : s);
  const redo = () => set_st((s) => s.future.length
    ? { ...s, doc: s.future[0], past: [...s.past, s.doc], future: s.future.slice(1) } : s);
  const select = (sel) => set_st((s) => ({ ...s, sel }));

  // Not on first load: a draft that didn't parse stays until something is edited.
  const loaded = useRef(true);
  useEffect(() => { if (loaded.current) { loaded.current = false; return; } save_draft(doc); }, [doc]);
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
