# iCap'n DSL v0 — bounded reactive-rules typed-node-tree

**Status:** v0 draft (2026-12-08), first-pass de-risking. Canonical serialization = **JSON**
(`schema.json` is the JSON-Schema). YAML is a human view only (see `examples/*.yaml`).

**What this is (per SCRIPTING-DRAFT §4i):** a **typed node tree / IR** that is the single source of
truth — what the runtime interprets, the validator checks, and the authoring model emits via
guided/grammar-constrained generation. It is **not flat config** (it expresses *relationships*) and
**not Turing-complete** (no loops, recursion, or user functions on the required path). It covers the
taxonomy in `research/midi-pedal-taxonomy.md §7`.

**Why bounded.** Flat config can't express cross-button state, radio groups, scenes, or
context-dependent buttons. A general language a 1–3B on-device model can't reliably write. A bounded
tree gives programming-language *power* for those patterns while letting **constrained decoding make
malformed programs impossible** — the model only has to get *semantics* right, backstopped by a
validator + repair loop.

**Non-Turing-completeness (the guarantee).** The only control-flow node is `if` (finite, no backward
edges). There are no loops, no recursion, no user-defined/callable functions, no mutable iteration.
Evaluation of any handler terminates in a number of steps bounded by the static size of the tree.
Expressions are pure (side-effect free). Genuine computation is quarantined in the documented
`script` escape-hatch node, which is **off the required path** and may be unimplemented in v0.

---

## 1. Document shape

```jsonc
{
  "icapn_dsl": "0.1",
  "device":   { "name": "Line6 Helix (demo)", "default_channel": 1 },
  "bindings": { /* effectId -> MIDI map (THIS is the device-DB resolution output) */ },
  "state":    [ /* named persistent/shared state declarations */ ],
  "groups":   [ /* radio-groups / exactly-one-of constraints */ ],
  "scenes":   { /* sceneId -> composed effect/amp set */ },
  "param_edit": { "enabled": true, "enter": "hold", "hold_ms": 2000 },
  "controls": [ /* switches, encoder, expression inputs */ ],
  "on_midi":  [ /* optional: global inbound feedback handlers */ ]
}
```

Everything except `icapn_dsl`, `device`, and `controls` is optional.

---

## 2. Node reference

### 2.1 `bindings` — the device map (effect → MIDI)
The resolution of a device-DB lookup. Keeps *facts* (which CC) out of the logic tree.
```jsonc
"bindings": {
  "reverb":    { "bypass": {"type":"cc","channel":2,"cc":40} },
  "tremolo":   { "bypass": {"type":"cc","channel":2,"cc":41},
                 "params": [ {"id":"rate","label":"Rate","midi":{"type":"cc","channel":2,"cc":70},"min":0,"max":127,"default":64},
                             {"id":"depth","label":"Depth","midi":{"type":"cc","channel":2,"cc":71},"min":0,"max":127,"default":64} ] },
  "amp_champ": { "select": {"type":"pc","channel":1,"program":0} },   // or a bypass cc for an amp block
  "wah":       { "bypass": {"type":"cc","channel":2,"cc":48},
                 "position": {"type":"cc","channel":2,"cc":1} }
}
```
- `bypass` — CC sent as 127 (on) / 0 (off) by the `effect` action. (A binding may set
  `on_value`/`off_value` to use the 0–63/64–127 or other convention.)
- `select` — message sent to *select* this option (amps use this; radio members).
- `state` — optional named bool state this effect's on/off **mirrors**. When present, `apply_scene`
  and `clear_scene` set it (and individual buttons set it via `toggle`/`set`), so a scene and a
  stomp button that touch the same effect share **one truth** and both LEDs stay correct.
- `params[]` — editable params for param-edit mode (also referenced by a control's `params`).
- `position` — CC that carries an expression pedal's continuous position.

### 2.2 `state[]` — named state (persistent + cross-switch)
```jsonc
{ "id":"reverb_on", "type":"bool", "default":false }
{ "id":"amp",  "type":"enum", "values":["champ","jcm800"], "default":"champ" }
{ "id":"sel",  "type":"enum", "values":["clear","blue","purple","white"], "default":"clear" }
{ "id":"wah_on","type":"bool","default":false }
{ "id":"n",    "type":"int",  "min":0, "max":127, "default":64 }
```
Any control may read/write any named state → this is how buttons share state (cross-reference).
`persist:true` (optional) saves across power-cycle.

### 2.3 `groups[]` — radio / exactly-one-of
```jsonc
{ "id":"amp_select", "kind":"radio", "state":"amp", "min_active":1, "max_active":1,
  "members": { "champ":"amp_champ", "jcm800":"amp_jcm800" } }
```
Binds an enum `state`; `min_active=max_active=1` ⇒ "exactly one." The `select` action sets the
group's state; members reflect `{"group":"amp_select","prop":"active"}` in their color. `members`
maps each enum value to an effect binding; **on any change of the group's state the runtime sends
each member's `bypass` — selected = on, the rest = off** (so switching amps is one `select`, and a
scene's `touch_amp` reuses the same path). `scenes[*].amp` holds an enum value (e.g. `"champ"`).

### 2.4 `scenes{}` — controller-composed scenes
```jsonc
"scenes": {
  "clear":  { "amp":"champ",  "effects_on":["reverb"] },
  "blue":   { "amp":"champ",  "effects_on":["tube_screamer","delay","reverb"] },
  "purple": { "amp":"jcm800", "effects_on":["tube_screamer","flanger"] },
  "white":  { "amp":"jcm800", "effects_on":["big_muff"] }
}
```
- `effects_on[]` — effect bindings to turn **on**.
- **Scene-managed set** = the union of all `effects_on` across all scenes. Applying a scene turns its
  listed effects on and **every other scene-managed effect off** ("any effect not mentioned is turned
  off"). `amp` is applied only by `apply_scene` with `touch_amp:true` (default), never by
  `clear_scene`. See actions below.

### 2.5 `controls[]` — the switches/encoder/expression
Tagged by `kind`:

**switch**
```jsonc
{ "id":"sw1", "kind":"switch", "index":1,
  "mode":"custom",                     // momentary | latch | custom (handlers below)
  "on": {
    "press":   [ <action>... ],
    "release": [ <action>... ],
    "hold":    [ <action>... ],        // runtime enters param-edit if `params` present + param_edit.enter=="hold"
    "doubletap":[ <action>... ],
    "cc":  [ {"match":40,"as":"v","do":[<action>...]} ],   // inbound feedback
    "pc":  [ ... ], "note": [ ... ]
  },
  "params": [ <param>... ],            // presence enables param-edit on this switch
  "color": <expr -> "RRGGBB">,         // reactive
  "blink": <expr -> bool>,             // reactive (optional; param-edit sets blink automatically)
  "label": <expr -> string> }          // reactive
```

**encoder**
```jsonc
{ "id":"enc", "kind":"encoder",
  "on": { "rotate":[<action>...], "click":[<action>...], "hold":[<action>...] } }
```
(In param-edit mode the encoder is owned by the runtime: rotate = value, click = next param.)

**expression**
```jsonc
{ "id":"exp2", "kind":"expression", "index":2, "exp_mode":"continuous",   // continuous|toggle|momentary
  "on": { "change":[<action>...], "press":[<action>...], "release":[<action>...] } }
```

### 2.6 `param` node
```jsonc
{ "id":"time", "label":"Delay Time", "midi":{"type":"cc","channel":2,"cc":72},
  "min":0, "max":127, "default":64, "step":1 }
```
Param-edit mode (global `param_edit` + a control's `params[]`): hold → blink + show `label`+value;
encoder rotate adjusts value (sends `midi`); encoder click → next param; press switch → exit. At most
3 params per control (demo rule; not enforced by schema, advised by validator).

### 2.7 MIDI message node (tagged by `type`)
```jsonc
{ "type":"cc",   "channel":2, "cc":40, "value":<valueExpr> }       // channel null -> device.default_channel
{ "type":"pc",   "channel":1, "program":5, "bank":{"msb":0,"lsb":0} }   // bank optional
{ "type":"note", "channel":1, "note":60, "velocity":<valueExpr> }
```
`value`/`velocity` accept an int (0–127), the strings `"on"`/`"off"` (→127/0), or an expr node.

---

## 3. Actions (statement nodes, tagged by `op`)

| op | form | meaning |
|---|---|---|
| `set` | `{"op":"set","target":stateId,"value":expr}` | assign named state |
| `toggle` | `{"op":"toggle","target":stateId}` | flip a bool |
| `cycle` | `{"op":"cycle","target":enumStateId}` | advance enum to next value (wraps) |
| `select` | `{"op":"select","group":groupId,"value":expr}` | set a radio group's active member |
| `send` | `{"op":"send","midi":midi}` | emit a MIDI message |
| `effect` | `{"op":"effect","ref":effectId,"on":expr}` | send `bindings[ref].bypass` with on/off |
| `apply_scene` | `{"op":"apply_scene","scene":expr,"touch_amp":true}` | turn scene's effects on, others (scene-managed) off; set amp if `touch_amp` |
| `clear_scene` | `{"op":"clear_scene","scene":expr}` | turn the scene's listed effects **off**; leave amp |
| `if` | `{"op":"if","cond":expr,"then":[action...],"else":[action...]}` | the only branch; `else` optional |
| `script` | `{"op":"script","lang":"nim","src":"...","note":"escape hatch"}` | **STUB, off required path** |

`then`/`else`/handler bodies are ordered action lists executed top-to-bottom. No loops.

---

## 4. Expressions (value nodes, pure)

A value expr is **either** a bare JSON literal (`true`, `12`, `"champ"`, `"00FF00"`) **or** one
tagged object below.

| node | form | yields |
|---|---|---|
| state read | `{"get":stateId}` | the state's value |
| control prop | `{"ctl":controlId,"prop":"held"}` | `held`\|`pressed`\|`down` (bool) — **cross-reference** |
| group active | `{"group":groupId,"prop":"active"}` | the active enum member |
| event input | `{"input":"position"}` | triggering event's bound value: `position` (exp), `value` (inbound cc), `rotate` (encoder delta) |
| equality | `{"eq":[a,b]}` / `{"ne":[a,b]}` | bool |
| ordering | `{"lt":[a,b]}` `{"le":...}` `{"gt":...}` `{"ge":...}` | bool |
| logic | `{"and":[...]}` `{"or":[...]}` `{"not":a}` | bool |
| cond (ladder) | `{"cond":[{"when":a,"then":b},...],"else":z}` | first matching `then`, else `z` |
| match (enum) | `{"match":expr,"cases":{"v1":b1,...},"else":z}` | branch for the value |
| concat | `{"concat":[a,b,...]}` | string (labels) |
| script-expr | `{"script":{"lang":"...","src":"..."}}` | **STUB, off required path** |

Colors are `"RRGGBB"` strings (SPEC §7 palette convention); the runtime maps/approximates to the
nearest palette entry. Common color words may be accepted as aliases by the authoring layer but the
canonical tree stores hex.

---

## 5. Reactivity & execution model
- **Events fire actions.** Actions mutate named state and/or send MIDI, top-to-bottom.
- **Reactive outputs** (`color`/`blink`/`label`) are **pure exprs recomputed whenever any state they
  read changes** — no polling (SCRIPTING-DRAFT §4i; §2 reactive-block idea). v0 may simply recompute
  all reactive blocks after any handler that mutated state.
- **Inbound MIDI** (`on_midi`, or a control's `on.cc/pc/note`) updates state → drives reactivity =
  host feedback.
- **Ordering** when several handlers react to one inbound event: document order (open question, §6).

---

## 6. Open questions / deferred
- Exact doubletap window + hold durations → reuse v1 SPEC (`HOLD_MS=2000`).
- Concurrency/order when multiple controls handle the same inbound MIDI (SCRIPTING-DRAFT §5).
- Whether `mode:"momentary"|"latch"` convenience is sugar over explicit handlers (lean: yes — the
  compiler expands them) or first-class.
- `script` escape-hatch language + sandbox (only if a real computation case lands; off the small-model
  path by design).
- Per-pixel LED (v1 lights 3 NeoPixels the same) — out of v0.
- GBNF generation normalizes the "bare literal OR tagged object" expr union into a fully-tagged form
  (see `research/ondevice-model.md §2a`); the human/canonical JSON keeps the shorthand.

---

## 7. Coverage map (taxonomy §7 → schema)
| Taxonomy need | Schema mechanism |
|---|---|
| PC / Bank+PC / CC / Note send, value conventions | `send` + MIDI node (`value` expr, `bank`, on/off) |
| per-effect bypass + per-param edit | `effect` action + `bindings.params` + `param_edit` + control `params` |
| controller-composed scenes + "turn off the rest" | `scenes` + `apply_scene`/`clear_scene` |
| radio / exactly-one-of + cross-member LED | `groups(kind:radio,1/1)` + `select` + `{"group":...,"prop":"active"}` |
| tap tempo | `send` CC on `press` |
| expression continuous + toggle | `expression` control + `input:"position"` + `effect`/`send` |
| momentary vs latching | handlers (`press`/`release`) or `mode` sugar |
| context-dependent button | `if` on `{"ctl":...}` / `{"get":...}` / `{"group":...}` |
| events press/release/hold/doubletap/rotate/click/change + inbound | control `on.*` + `on_midi` |
| reactive color (+blink) + label | `color`/`blink`/`label` exprs |
| state bool/enum-cycle/shared/live-props/group | `state` + `cycle` + `get`/`ctl`/`group` |
| escape hatch (off required path) | `script` action + script-expr |
