# iCap'n DSL v0.2 — bounded reactive-rules typed-node-tree

**Status:** v0.2 (2026-12-11): v0 (2026-12-08) plus `match`, timers, `add`/`sub`
and the execution rules in §5, which close the gaps found while encoding the evals (see
`evals/README.md`). Trees declaring `"icapn_dsl": "0.1"` stay valid. Canonical serialization = **JSON**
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
  "on_midi":  [ /* optional: global inbound feedback handlers */ ],
  "start":    [ /* optional: actions run once at power-on and on a rig loaded on the pedal (not on an upload) */ ],
  "resync":   [ /* optional: sends only: the rig's state as it stands, sent after the start steps
                   and after an upload (v1 lowering writes it: each toggle, list, knob) */ ],
  "touched":  [ /* optional: actions run when anything is touched, before what it does */ ],
  "power_changed": [ /* optional: actions run when the pedal goes onto or off power (USB) */ ],
  "tuner_changed": [ /* optional: actions run when the pedal's tuner opens or closes */ ],
  "timers":   [ /* optional: {"id", "do": [action...]}: steps an `after` without `do` runs */ ],
  "applies":  [ /* optional: {"id", "do": [action...]}: a v1 group's steps, run by its id (SysEx DO) */ ]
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
- `send_on` / `send_off` — optional actions run after the effect turns on / off, however it's
  turned (`effect`, a radio group, a scene). A binding with these and no
  `bypass` sends only them.
- `params[]` — editable params for param-edit mode (also referenced by a control's `params`).
- `position` — CC that carries an expression pedal's continuous position.
- `actions[]` — named messages sent as they are: `{"id":"play","name":"Play","midi":{"type":"cc","cc":115,"value":127}}`.
  A binding with only actions is gear (a DAW, a keyboard). An action is referred to as
  `{"ref": bindingId, "action": actionId}`; an effect's built-in actions are `"on"` and `"off"`.
- `name` — what the editor calls it.

### 2.2 `state[]` — named state (persistent + cross-switch)
```jsonc
{ "id":"reverb_on", "type":"bool", "default":false }
{ "id":"amp",  "type":"enum", "values":["champ","jcm800"], "default":"champ" }
{ "id":"sel",  "type":"enum", "values":["clear","blue","purple","white"], "default":"clear" }
{ "id":"wah_on","type":"bool","default":false }
{ "id":"n",    "type":"int",  "min":0, "max":127, "default":64 }
```
Any control may read/write any named state → this is how buttons share state (cross-reference).
Every state survives a power cycle: the pedal keeps each rig's states itself
(`live_store.nim`, kept on the pedal, never in the rig). `persist` (format 14 and before) is
ignored.

An enum may have **chosen** steps, `"chosen": {value: [actions]}`: what choosing that value
does (a v1 list's option: its messages, the toggles it turns on, its own steps), stored once.
`choose` runs them, even when the value was already current; `set` (and the default at
power-on) only remembers. Steps that run steps of their own (chosen steps, a
binding's `send_on` / `send_off`) nest at most 8 deep and 256 times in one event: past that,
that chain is skipped (a loop stops instead of running away).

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

A group with `"kind":"scenes"` chooses among **scenes** (the editor calls them snapshots). It lists
what it `contains` — effects, and plain or one-at-a-time groups (not another scenes group) — and its
enum `state` holds its scenes' ids, in order; each of those scenes says `"group": <this id>`. Its
scenes manage exactly what it contains: applying one turns its `effects_on` on and every other
contained effect (including the members of a contained `set` group) off, selects its `picks` in the
contained one-at-a-time groups, and makes it the group's choice. `select` on the group applies the
chosen scene, and so does `cycle` on its state; `{"group":id,"prop":"active"}` reads the choice.

```jsonc
{ "id":"songs", "kind":"scenes", "state":"song", "contains":["amps","drives","delay"] }
"scenes": { "verse":  { "group":"songs", "effects_on":["delay"], "picks":{"amps":"champ"} },
            "chorus": { "group":"songs", "effects_on":["ts"],    "picks":{"amps":"plexi"} } }
```

A group with `"kind":"set"` just keeps its members together (the editor draws them as one box);
nothing is enforced and it has no `state`. A radio group with no members yet has no `state`
either. Neither is compiled. Groups, bindings and scenes may carry a `name` for the editor to show;
the id stays the same when it's renamed.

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
- `picks{}` — the scene's choice in each one-at-a-time group, by group id:
  `"picks": {"amp_select": "jcm800", "cabs": "v30"}`. `amp` is the older form of one pick: a value
  of whichever group owns it. Both may appear; `picks` wins for the same group.
- `group` — the scenes group the scene belongs to (§2.3); it then manages what that group contains,
  and the rest of this list doesn't apply to it.
- **Scene-managed set** (scenes in no group) = the union of `effects_on` across the scenes in no group. Applying a scene turns its
  listed effects on and **every other scene-managed effect off** ("any effect not mentioned is turned
  off"). The picks (and `amp`) are applied only by `apply_scene` with `touch_amp:true` (default),
  never by `clear_scene`. See actions below.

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
  "blink": <expr -> bool> | "tempo",   // reactive (optional; param-edit sets blink automatically);
                                       // "tempo": flashing with the tempo while lit (the beat's first quarter)
  "label": <expr -> string> }          // reactive
```

**encoder**
```jsonc
{ "id":"enc", "kind":"encoder",
  "on": { "rotate":[<action>...], "click":[<action>...], "hold":[<action>...] } }
```
(In param-edit mode the encoder is owned by the runtime: rotate = value, click = next param.)

**Standard controls.** A control with a standard `mode` and no handlers, reactive outputs or params
is *standard*: it's written as its `controls.json` record (`kind`, `index`, `name`, `short`, `mode`,
`channel`, `cc`, `color`, …) and runs on the pedal's config engine, where the pedal's own settings
can edit it. Everything else is *advanced* and runs as the compiled program. A whole-pedal document
mixes both; `rules/document` splits it for the pedal and merges it back (see `UNIFIED-CONFIG.md`).
```jsonc
{ "kind":"switch", "index":1, "name":"Drive", "short":"DRV", "mode":"toggle", "cc":20,
  "feedback_mode":"auto", "color":2, "off_level":0 }
```
Standard modes: switch `momentary|toggle|pad|disabled`, encoder `absolute|relative`, expression
`continuous|momentary|toggle`. Any control may also carry `name` and `short` (≤ 4 characters, for the
pedal's screen).

**The bridge.** An advanced control reaches a *standard* switch by its number: read it with
`{"switch":1}` / `{"switch":1,"prop":"value"}`, set it with `set_switch`, and react to it with
`"on": {"switch": [{"match":1, "do":[…]}]}` (`match` omitted = any standard switch;
`{"input":"switch"}` is its number). The handler runs whenever the switch changes, by a press,
incoming MIDI, or `set_switch` — a set takes effect after the handler, so reads in the same handler
still see the old state. A program can't bridge to its own advanced switches (use their states).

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
{ "type":"cc",   "channel":2, "cc":40, "value":<valueExpr> }       // channel null -> the pedal's default channel, looked up when sent
{ "type":"pc",   "channel":1, "program":5, "bank":{"msb":0,"lsb":0} }   // bank optional
{ "type":"note", "channel":1, "note":60, "velocity":<valueExpr> }
```
`value`/`velocity` accept an int (0–127), the strings `"on"`/`"off"` (→127/0), or an expr node.
Any of them may say where it goes: `"output": "usb"` (the pedal's USB only) or `"din"` (5-pin MIDI
only: the DIN jack, and the Mate over the radio); without, both. v1 documents never set it (gear
has no `output` since FIRMWARE-CHANGES 42), so their messages go everywhere.

### 2.8 (gone) `snapshots[]`
v0.2 had user scenes here, `snapshots` with `store` / `recall`; they're gone (program format 16,
FIRMWARE-CHANGES 79). A v1 document keeps live state in a group instead (`{"op":"store","group":id}`,
recalled by `apply`: SCHEMA-V1.md), which lowers to ordinary states and `set`s.

---

## 3. Actions (statement nodes, tagged by `op`)

| op | form | meaning |
|---|---|---|
| `set` | `{"op":"set","target":stateId,"value":expr}` | assign named state |
| `toggle` | `{"op":"toggle","target":stateId}` | flip a bool |
| `cycle` | `{"op":"cycle","target":enumStateId}` | advance enum to next value (wraps) |
| `select` | `{"op":"select","group":groupId,"value":expr}` | set a radio group's active member |
| `choose` | `{"op":"choose","target":enumStateId,"value":expr}`, or `"by": n` | set the enum (`by`: n values on, wrapping), then run that value's `chosen` steps, even if it was already so |
| `send` | `{"op":"send","midi":midi}` or `{"op":"send","ref":bindingId,"action":actionId}` | emit a MIDI message, or a binding's action (`"on"` / `"off"` work as `effect`) |
| `effect` | `{"op":"effect","ref":effectId,"on":expr}` | send `bindings[ref].bypass` with on/off |
| `apply_scene` | `{"op":"apply_scene","scene":expr,"touch_amp":true}` | turn scene's effects on, others (scene-managed) off; set amp if `touch_amp` |
| `clear_scene` | `{"op":"clear_scene","scene":expr}` | turn the scene's listed effects **off**; leave amp |
| `if` | `{"op":"if","cond":expr,"then":[action...],"else":[action...]}` | branch; `else` optional |
| `match` | `{"op":"match","value":expr,"cases":{"k":[action...],...},"else":[...]}` | run exactly one case (key = enum name, int, or `true`/`false`); the way to write state machines |
| `after` | `{"op":"after","timer":id,"ms":10..600000,"do":[action...]}` | start or restart the one-shot timer `id`; `do` runs once when it falls due |
| `after` (declared) | `{"op":"after","timer":id,"ms":n}` | the same for a timer declared in `timers`: its steps are its own (so they can start it again) |
| `cancel` | `{"op":"cancel","timer":id}` | stop a running timer (no-op if not running) |
| `set_light` | `{"op":"set_light","switch":expr,"color":expr,"level":expr}` | show the color (at `level`%, or its own without) on switch n (1-based) above its own light, until cleared |
| `clear_lights` | `{"op":"clear_lights","switch":expr}` | that switch back to its own light; without `switch`, every switch |
| `set_brightness` | `{"op":"set_brightness","value":expr}` | the brightness the pedal shows (0..100: LEDs and screen), for now: never saved; its own brightness changing (the encoder, setup, an editor), another `set_brightness`, or the rig replaced ends it |
| `set_tempo` | `{"op":"set_tempo","value":expr}` | the rig's tempo (BPM, clamped to 40..300), kept with the rig's state; nothing while a MIDI clock comes in (it has the tempo) |
| `tap_tempo` | `{"op":"tap_tempo"}` | a tap: the rig's tempo from the time between taps (the average of the last 4 intervals; the first tap, and the first after a gap of 2 s or more, only starts the count); nothing while a MIDI clock comes in |
| `transport` | `{"op":"transport","message":"start"}` | MIDI Start, Continue (`"continue"`) or Stop (`"stop"`): real-time, no channel, everywhere |
| `set_switch` | `{"op":"set_switch","switch":n,"on":expr}` / `…"value":expr` | put standard switch n in that state as if pressed: it sends its own messages (toggles: value ≥ 64 is on) |
| `script` | `{"op":"script","lang":"nim","src":"...","note":"escape hatch"}` | **STUB, off required path** |

`then`/`else`/handler bodies are ordered action lists executed top-to-bottom. No loops. A timer's
`do` may start timers (including itself), so periodic behavior is possible, but each run is
bounded by the tree's size and timers are at least 10 ms apart.

---

## 4. Expressions (value nodes, pure)

A value expr is **either** a bare JSON literal (`true`, `12`, `"champ"`, `"00FF00"`) **or** one
tagged object below.

| node | form | yields |
|---|---|---|
| state read | `{"get":stateId}` | the state's value |
| control prop | `{"ctl":controlId,"prop":"held"}` | `held`\|`pressed`\|`down` (bool) — **cross-reference** |
| group active | `{"group":groupId,"prop":"active"}` | the active enum member |
| event input | `{"input":"position"}` | triggering event's bound value: `position` (exp), `value` (inbound cc value or velocity, or a bridged switch's value), `rotate` (encoder delta), `switch` (which standard switch changed), `number` / `channel` (inbound: the cc, program or note number; its channel) |
| the pedal | `{"pedal":"power"}` | `power` (bool: on USB power, or a pedal with no battery), `battery` (its charge 0..100; 100 without one), `has_battery` (bool), `brightness` (what it shows now, 0..100), `tuner` (bool), `tempo` (the rig's tempo, BPM) |
| standard switch | `{"switch":n,"prop":"on"}` | `on` (bool, the default) or `value` (int: what it last sent, 127/0 for toggles) — the bridge |
| equality | `{"eq":[a,b]}` / `{"ne":[a,b]}` | bool |
| ordering | `{"lt":[a,b]}` `{"le":...}` `{"gt":...}` `{"ge":...}` | bool |
| logic | `{"and":[...]}` `{"or":[...]}` `{"not":a}` | bool |
| arithmetic | `{"add":[a,b]}` `{"sub":[a,b]}` | int (`set` clamps to the state's `min`/`max`) |
| scale | `{"scale":[x,lo,hi]}` | int: `x` (0..127) over `lo`..`hi` (either way round), rounded half away from zero |
| mod | `{"mod":[a,b]}` | int: `a` mod `b` (0..b-1; `a` when b <= 0) |
| lerp | `{"lerp":[a,b,n,d]}` | int: `n` of `d` of the way from `a` to `b`, rounded half away from zero (`b` when d <= 0): a sweep's value part way (program format 25) |
| pick | `{"pick":i,"from":["RRGGBB",...]}` | color `i` of the list, from 0, wrapping round |
| timer | `{"timer":id,"prop":"running"}` | bool: the timer is running |
| cond (ladder) | `{"cond":[{"when":a,"then":b},...],"else":z}` | first matching `then`, else `z` |
| match (enum) | `{"match":expr,"cases":{"v1":b1,...},"else":z}` | branch for the value |
| concat | `{"concat":[a,b,...]}` | string (labels) |
| script-expr | `{"script":{"lang":"...","src":"..."}}` | **STUB, off required path** |

Colors are `"RRGGBB"` strings at full brightness, or `"RRGGBB/NN"` at NN% (the program's color is
`0xRRGGBB | (100 - NN) << 24`; the LED gamma-corrects the hue, then dims it, keeping a faint color
lit). Common color words may be accepted as aliases by the authoring layer but the canonical tree
stores hex.

---

## 5. Reactivity & execution model
- **Events fire actions.** Actions mutate named state and/or send MIDI, top-to-bottom.
- **Reactive outputs** (`color`/`blink`/`label`) are **pure exprs recomputed whenever any state they
  read changes** — no polling (SCRIPTING-DRAFT §4i; §2 reactive-block idea). v0 may simply recompute
  all reactive blocks after any handler that mutated state.
- **Inbound MIDI** (`on_midi`, or a control's `on.cc/pc/note`) updates state → drives reactivity =
  host feedback.
- **Any number:** an inbound case without `match` runs for every number of its event (and
  channel, if it has one).
- **Touched:** `touched` runs on a switch press or double-tap, an encoder turn or click, and an
  expression change or press, before that control's own handler.
- **Power:** `power_changed` runs when the pedal goes onto power or off it (reading
  `{"pedal":"power"}` gives the new state). Not at power-on, and not for a rig that arrives: it
  starts knowing the state. On a pedal, a battery is found by a probe a few seconds after boot,
  so one started unplugged sees the change then.
- **Tuner:** `tuner_changed` runs once each time the tuner opens or closes, however it does: a
  `set_tuner` that changes it (run in its place, as steps that steps run: nested, capped as
  they are), or the pedal itself (a Tuner switch, the encoder leaving its screen, the menus, an
  editor). `{"pedal":"tuner"}` reads which. Not for the state a program starts with (the
  tuner as it is when it arrives), and not for a `set_tuner` that leaves it as it was.
- **Ordering** when several handlers react to one inbound event: document order — global `on_midi`
  handlers first, then controls in `controls` order.
- **State reads are live and sequential.** An action sees the effects of the actions before it in
  the same handler (`toggle x` then `send … {"get":"x"}` sends the new value). Write state
  machines with `match` (exactly one case runs) or nested `if/else`, never a flat list of `if`s
  that each test and change the same state.
- **`set` keeps state in range:** int states clamp to `min`/`max`; an enum ignores a value that
  isn't one of its `values` (the validator flags literal ones).
- **`held` during release:** `{"ctl":id,"prop":"held"}` still reads true inside that switch's
  own `release` handler when the press became a hold, so `release` can tell a tap from the end
  of a hold. It clears afterwards.
- **Gestures (the runtime's job, before the engine sees events):** `hold` fires after
  `param_edit.hold_ms` (default 2000) with the switch still down. On a switch with a `doubletap`
  handler, `press` is delayed until the double-tap window (300 ms) passes without a second
  press; a second press fires `doubletap` instead, never `press`. Switches without `doubletap`
  get `press` immediately.
- **Timers** fire in deadline order (ties: the one started first). Re-starting a running timer
  moves its deadline. Timers don't survive a power cycle; states do (the pedal keeps them).

---

## 6. Open questions / deferred
- Whether the double-tap window should be configurable per switch.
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
| state machine, exactly one branch | `match` action |
| time-based behavior (auto-off, debounce) | `after` / `cancel` + `{"timer":…}` |
| capture live state into a user scene | ordinary states: v1's group `store` lowers to them (§2.8) |
| counters, next/prev | `add` / `sub` + int `min`/`max` clamping |
| escape hatch (off required path) | `script` action + script-expr |
