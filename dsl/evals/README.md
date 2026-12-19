# iCap'n DSL evals — schema-coverage spec + small-model eval set

These plain-English prompts are **both** (a) the coverage spec the schema must express and (b) the
eval set a small on-device authoring model must pass (through the guided-generation + validate→repair
loop). Each is written like the demo prompt. They deliberately include things that **break flat-config
pedals**: cross-button state, radio groups, scenes, buttons whose meaning depends on another,
momentary-vs-latching, state machines.

Pass criteria (per prompt): the model emits a tree that (1) validates against `schema.json` and
(2) is semantically correct on a hand-checked rubric. Three are hand-encoded here as the reference
("golden") trees and to prove schema coverage; the rest are the backlog to encode as the schema and
model mature.

Legend: ★ = hand-encoded golden tree in this folder. ⚠ = surfaces a known gap/semantic decision.

---

## The prompts

**E0 — the demo (★ `../engine/trees/demo-pedal.json`).** The §4i north-star: 10 switches incl. a 4-state
selector (sw5) driving sw10's scene, exactly-one amp (sw3/4), 6 effect stomps, param-edit on hold,
Exp1 wah on/off + Exp2 wah position.

**E1 — Hold-to-modify solo lift (★ `eval-solo-boost.json`).** Button A is a latching clean boost.
While you HOLD button B ("SELECT"), A instead becomes a **momentary** solo lift (on while pressed,
off on release) and glows amber to preview; releasing B restores A's boost behavior. *(cross-control
read, context-dependent action, momentary-vs-latching on one switch, reactive preview color.)*

**E2 — Radio channels + stacking boost (★ `eval-radio-channels.json`).** Buttons 1–3 pick amp channel
Clean/Crunch/Lead via Program Change (0/1/2), exactly one active and lit. Button 4 is an independent
boost (CC20, latching) that stacks on any channel and keeps its state across channel switches.
*(radio/exactly-one-of with PC recall, independent latch, persistence, cross-member LED.)*

**E3 — Looper state machine (★ `eval-looper.json`). ⚠** One footswitch cycles a looper
empty→record→play→overdub→play→overdub…; a second stops+clears to empty. Main LED: dark=empty,
red=recording, green=playing, yellow=overdubbing. *(enum state machine, reactive color by state;
surfaces the "conditions see pre-handler vs mutated state" decision — handled here with nested
if/else so exactly one branch runs.)*

**E4 — Tap tempo + subdivision (★ `../authoring/evals_added/eval-tap-subdiv.json`).** One button sends a tap-tempo CC on every press (Helix CC64,
64–127). A second button cycles the delay subdivision 1/4 → 1/8 → dotted-1/8, each sending a distinct
CC value, and its label shows the current subdivision. *(cycle enum → value map, tap, reactive label.)*

**E5 — Snapshot navigator with readout (★ `eval-snapshot-nav.json`).** Two buttons = next/prev snapshot (CC69 val 8/9). Four
buttons jump directly to snapshots 1–4 (CC69 val 0–3). The screen shows the current snapshot number,
updated both when we send and when the Helix reports a change inbound. *(int state, inbound-feedback
sync, reactive label.)*

**E6 — Dual-function footswitch (★ `eval-dual-function.json`).** One switch: single tap toggles delay; double-tap sends tap tempo;
hold enters param-edit for delay time/mix. *(press vs doubletap vs hold on one switch.)*

**E7 — Preset + snapshot combo (★ `eval-preset-combo.json`).** Four bank buttons each load a preset via Bank-Select + Program
Change AND reset to snapshot 1 (CC69 val 0) in one action. *(ordered multi-message action list, Bank+PC.)*

**E8 — Cross-device / multi-channel (★ `eval-cross-device.json`).** One button toggles reverb on the modeler (ch2 CC) AND sends a
bypass CC to a separate outboard delay on ch3 simultaneously; LED reflects the shared on/off.
*(one action → multiple targets/channels.)*

**E9 — Momentary-while-held latch (★ `eval-momentary-while-held.json`).** A boost that latches normally, but behaves momentary while a
"MOM" button is held down. *(mode of one switch depends on another's live state — like E1 but the
inverse default.)*

**E10 — Panic / all-off (★ `../authoring/evals_added/eval-panic.json`).** A button that turns every effect off and resets the amp to Clean in one
press (a baseline reset), without disturbing the selector. *(bulk set across many states.)*

**E11 — Exclusive mute group (radio over Notes).** Four buttons mute backing-track stems; the "solo"
variant: holding one solos it (others mute) and releasing restores. *(radio + momentary override.
Its v0.2 tree was on snapshots, which are gone: in v1 a group's `store` keeps the mutes and `apply`
puts them back.)*

**E12 — Encoder as mode selector driving the grid (★ `eval-encoder-modes.json`, 4 of the 8 switches).** Rotating the encoder cycles 3 global modes
(Stomp / Scene / Looper); the 8 footswitches change meaning per mode, each with its own per-mode LED.
*(encoder → enum, large-scale context-dependence; stresses tree size and the per-mode branching —
good scaling test for the small model.)*

**E13 — Auto-engage wah (★ `eval-auto-wah.json`).** An expression pedal that auto-engages the wah when pushed past the heel
position and auto-disengages after sitting at full heel for 1 second. *(conditional on `input:position`
works; the **1-second timer does NOT** — see gaps. Good probe of the bounded model's edge.)*

**E14 — Hold-to-store user scene.** Eight stomp toggles plus a SCENE button: holding SCENE 2s
**captures** the current stomp states into a user slot; tapping SCENE recalls them. *(capturing live
state. Its v0.2 tree was on snapshots, which are gone: in v1 a group's `store` captures, `apply`
recalls, much as `dsl/v1/evals/start-recall` does.)*

---

Every ★ tree validates against `schema.json` and has a step spec in `../engine/evals/` (scripted
presses with the MIDI, LED and state expected after each); `cd ../engine && nim c -r
eval_runner.nim` runs them all. The v0.2 trees and specs are generated by
`make_evals_v02.py`. E3 also has a `match` version (`eval-looper-match.json`).

## Gaps / ambiguities found while encoding (feed back into schema + spec)

**v0.2 (2026-12-11) resolved 1–3 below and two more found while encoding E5–E14:**
1. → sequential live reads stay; the new `match` action runs exactly one case, which is the
   model-friendly way to write a state machine (schema.md §5).
2. → `after` / `cancel` one-shot timers and a `{"timer":…,"prop":"running"}` expr (E13).
3. → `snapshots` + `store` / `recall` (E14, E11); since gone: v1's groups keep what `store` puts
   in them, and `apply` sets it.
- **No arithmetic** (E5's next/prev and "Snapshot N" label) → `add` / `sub`, with int states
  clamped to `min`/`max` by `set`.
- **A release couldn't tell a tap from the end of a hold** (E11, E14) → `held` stays readable
  inside the switch's own `release` handler.
- **Double-tap vs press** (E6): a switch with a `doubletap` handler gets `press` only after the
  double-tap window, so a double-tap never also toggles (schema.md §5, gesture rules).

The original notes:

1. **Within-handler state visibility (E3). [RESOLVED for v0 by convention]** Sequential `set` then a
   later `if` that reads the same state cascades. v0 convention: **author state machines with nested
   `if/else` so exactly one branch runs** (as `eval-looper.json` does). Open: should the runtime
   instead snapshot state at handler entry so flat condition lists are safe? Recommend documenting the
   snapshot rule — it's friendlier for a model to emit flat lists. *(Add to schema.md §6.)*

2. **Timers / delays (E13 "for 1 second") — NOT expressible.** No time-based triggers beyond
   hold/doubletap. Options: add a bounded `after(ms)` debounce primitive, or route to the escape hatch.
   Deliberately out of v0 core.

3. **Capturing live state into a scene (E14) — NOT expressible.** Scenes are author-time constants;
   there's no "copy current state → named slot." Needs a `capture_scene`/`store` action + a user-scene
   store. *(Now v1's `store` into a group.)*

4. **Radio groups with PC-recall members (E2).** The group `members` auto-send is modeled as per-member
   `bypass` on/off (fits amp blocks). PC-recall channels have no "off" message, so E2 uses a **plain
   `select` (no `members`) + an explicit `send pc`** in each button. Both patterns are valid; documented.

5. **Expression toggle event name.** Used `on.press` for a toggle-mode expression (the "coconut"
   switch crossing threshold); `exp_mode:"toggle"` implies the runtime debounces to a single edge
   (SPEC §4d de-chunk). Confirm the event vocabulary for expression toggles (press/release vs change).

6. **Color words vs hex.** Prompts say "bright yellow", "brownish orange". The canonical tree stores
   hex ("RRGGBB"); the authoring layer must map words→hex (a device-DB/palette concern). The demo used
   hand-picked hex — a real system needs a color-name resolver + nearest-palette mapping.

7. **≤3 params rule is advisory.** The demo prompt caps param-edit at 3 "highest value" params; schema
   enforces `maxItems:3` on a control's `params`, but *which* 3 is a curation/device-DB judgment the
   model (or DB) makes.
