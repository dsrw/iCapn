# MIDI Pedal Control Taxonomy — what the DSL must express

**Purpose.** Survey how guitar pedals, multi-effects and amp modelers are controlled over MIDI, and
distill the *recurring control patterns* into a behavior taxonomy. The iCap'n DSL schema
(`dsl/schema.json`) must be able to express every pattern marked **[MUST]** below. This is the
coverage spec for the schema and the eval set (`dsl/evals/`).

Scope note: this catalogs the controller→device *and* device→controller (feedback) behaviors a
foot controller needs to drive. It is deliberately device-agnostic; device-specific CC maps live in
`target-device-midi.md` and (eventually) the device DB.

---

## 0. The two halves of "MIDI control"

1. **Outbound** — the pedal sends messages to a target (amp modeler, plugin, looper, DAW).
2. **Inbound / feedback** — the target echoes state back (CC/PC/SysEx) so the controller's LEDs and
   labels reflect reality. Loopy Pro, Helix, Kemper all emit state. The DSL's **reactive outputs**
   (color/label recompute) are the controller side of this loop.

A controller that only does (1) is a "dumb sender." Everything that makes iCap'n interesting —
cross-button state, radio groups, scenes — lives in the controller's *own* state model, with (2)
used to stay in sync. **[MUST]** support both directions.

---

## 1. Message-type patterns (the MIDI primitives)

| Pattern | What it is | Typical use | DSL need |
|---|---|---|---|
| **Program Change (PC)** | 0–127 preset index | Recall a whole preset/patch/rig | **[MUST]** `send pc` |
| **Bank Select + PC** | CC0 (MSB) / CC32 (LSB) then PC | >128 presets, setlists/folders | **[MUST]** `send pc` with bank |
| **Control Change (CC)** | CC# + value 0–127 | Everything continuous or switch-like | **[MUST]** `send cc` |
| **CC as momentary/latching** | value 0/127, or 0–63=off / 64–127=on | Block bypass, tap, scene select | **[MUST]** value exprs + 0/127 + range semantics |
| **NRPN** | CC99/98 (param MSB/LSB) + CC6/38 (data) | Fine (14-bit) or deep param addressing (Boss GT, Eventide) | **[SHOULD]** express as a macro of 4 CCs; not needed for demo |
| **14-bit CC** | CC n (MSB) + CC n+32 (LSB) | Hi-res expression/params | **[SHOULD]** |
| **Note On/Off** | note + velocity | Pad/clip triggering (MPK/Launchpad), some loopers | **[MUST]** `send note` |
| **SysEx** | vendor blob | Deep editing, Kemper param set, firmware | **[LATER]** escape-hatch only (v1 SPEC defers SysEx sends) |
| **MIDI Clock / tap** | clock pulses, or a "tap" CC | Tempo sync | **[MUST]** tap CC; clock-gen = escape-hatch |
| **MMC / transport** | start/stop/continue, or CCs | Looper/DAW transport | **[MUST]** via CC |

**Key recurring value conventions the DSL must encode cleanly:**
- `0/127` toggle (most common bypass convention).
- `0–63 = off, 64–127 = on` (Helix block bypass, many loopers).
- `value = position` (expression pedals, absolute params).
- `value = index` (snapshot/scene select: CC69 val 0–7 on Helix).
- `each received value toggles` (Helix CC36 toe-switch — stateless host-side toggle).

---

## 2. Device-function patterns (what gets controlled)

### 2a. Preset / patch recall **[MUST]**
PC (optionally Bank+PC). The simplest pedal relationship: one switch = one preset. Flat-config
pedals stop here. Snapshots within a preset usually ride a dedicated CC (Helix CC69).

### 2b. Per-effect-block enable / bypass **[MUST]**
Independent on/off of each DSP block (drive, mod, delay, reverb, amp, cab…), each on its own CC.
This is the backbone of the demo prompt. Requires **per-effect state** + a **bypass CC per effect**.
Convention varies: 0/127 vs 0–63/64–127. The device DB stores which.

### 2c. Parameter control **[MUST]**
Set a continuous parameter (drive gain, delay time, reverb mix, mod rate/depth) via CC/NRPN.
Two sub-modes:
- **Direct**: a control is permanently a param knob (encoder/expression → CC).
- **Param-edit mode** (the demo's hold-2s behavior): a *switch* temporarily becomes a param editor —
  blink, show param+value, encoder rotates value, click cycles params, press exits. The DSL must
  attach a **bounded list of editable params** (id, label, CC, min/max/default) to a control and a
  **mode transition** to enter/exit. **[MUST]**

### 2d. Scenes / snapshots **[MUST]**
A named set of block states (+ sometimes amp/preset) applied together. Two flavors:
- **Host-native snapshot** (Helix CC69, Kemper performance slots): one CC recalls it; host owns the
  contained state.
- **Controller-composed scene** (the demo): the *controller* defines "blue = champ + TS + delay +
  reverb" and emits the individual block CCs. This is exactly what flat config can't do and the DSL
  must. Requires **scene composition** + **"turn off everything not listed"** semantics.

### 2e. Radio group / exclusive selection ("exactly one of") **[MUST]**
A set of options where exactly one is active (amp A vs amp B; channel clean/crunch/lead; cab IR
slot). Pressing one deactivates the others. Needs a **group constraint** (min/max active, usually
1/1) and **cross-button awareness** (each member reflects group state in its LED). Demo buttons 3/4.

### 2f. Tap tempo **[MUST]**
A switch that sends a tap CC (Helix CC64 64–127) on each press; host derives tempo. Optional:
tempo-math (BPM↔ms) is the canonical *escape-hatch* case (genuine computation).

### 2g. Expression pedals **[MUST]**
Continuous position → CC value (wah, volume, whammy, morph). Also:
- **Toggle on a pedal** (toe-switch / "coconut" switch in the jack) → momentary/latching CC.
- **Auto-engage** (heel/toe threshold engages an effect) — a conditional on position. Demo uses
  Exp1 = wah on/off (toggle) + Exp2 = wah position (continuous).

### 2h. Looper control **[SHOULD]**
Record / overdub / play / stop / undo / reverse / half-speed — a cluster of CCs, often with
split-range values (Helix CC58: 0–63 overdub / 64–127 record) and a **state machine** (empty →
recording → playing → overdubbing). Good cross-button-state test; not required for the demo but in
the eval set.

### 2i. Momentary vs latching behavior **[MUST]**
- **Momentary**: on at press, off at release (hold-to-boost, spillover-safe bypass).
- **Latching/toggle**: press flips state; release ignored.
Same physical switch, different semantics — a per-control mode. The DSL must distinguish, and must
let a control be momentary in one context and latching in another (cross-reference, below).

### 2j. Context-dependent / modal buttons **[MUST — the hard one]**
A button whose action depends on *another* control's live state (demo button 10 does what button 5's
4-state selector says; "hold SELECT → this footswitch becomes a solo-lift"). Requires **cross-control
reads** and **conditionals keyed on another control/state**. This is the signature capability that
justifies a tree over flat config.

### 2k. Pages / layers / modes **[SHOULD]**
Banks of assignments toggled by a mode switch (stomp mode vs preset mode vs snapshot mode). Can be
modeled as a state enum + conditionals, or explicit scene-like layers. Helix CC37 sets footswitch
mode. Covered by state + conditionals; no dedicated node needed for v0.

---

## 3. Gesture vocabulary (events the controller originates)

| Event | Meaning | DSL token |
|---|---|---|
| press | switch down edge | `press` **[MUST]** |
| release | switch up edge | `release` **[MUST]** |
| hold(ms) | held past threshold (demo: 2000 ms → param edit) | `hold` **[MUST]** |
| doubletap | two presses within a window | `doubletap` **[MUST]** |
| rotate (+/−) | encoder relative/absolute | `rotate` / param-edit **[MUST]** |
| click | encoder push | `click` **[MUST]** |
| expression change | pedal position crossed/moved | `change` **[MUST]** |
| inbound cc(n)/pc(n)/note(n) | host feedback | `on cc/pc/note` **[MUST]** |

(These mirror the v1 SPEC's gestures: `HOLD_MS=2000`, `HOLD_BACK_MS=1000`, doubletap window TBD.)

---

## 4. Reactive-output patterns (controller → human)

| Output | Driven by | DSL need |
|---|---|---|
| LED color | current state (own + cross-ref) | **[MUST]** reactive `color` expr → "RRGGBB" (SPEC palette) |
| LED animation | blink/pulse (param-edit blink; pending/active) | **[MUST]** at least `blink` flag; pulse [SHOULD] |
| screen label | state/param name+value | **[MUST]** reactive `label` expr |
| per-pixel (3 NeoPixels/switch) | future | [LATER] (v1 lights all 3 same) |

Reactive = **recomputed on any state change it reads** (no polling), per SCRIPTING-DRAFT §4i.

---

## 5. State patterns (the controller's own memory)

- **Per-control latch** (bool on/off) **[MUST]**
- **Enum / N-state cycle** (demo button 5: clear→blue→purple→white) **[MUST]**
- **Shared/named state read by multiple controls** (cross-reference) **[MUST]**
- **Transient live props** of a control: `.held`, `.pressed`, `.down` **[MUST]**
- **Group state** (which radio member is active) **[MUST]**
- **Persistence across power-cycle** — SHOULD (save latches/enums to flash); demo doesn't require it.

---

## 6. What is explicitly OUT (keeps the model non-Turing-complete)

- No unbounded loops, recursion, or user-defined functions on the required path.
- No arithmetic beyond comparisons and enum/index mapping in core exprs. Genuine computation
  (tap→BPM math, LFO generation, custom curves) is confined to the documented **escape-hatch node**
  (`expr_script`), which is off the small-model path and may stay unimplemented in v0.
- The bounded set above is provably sufficient for 2a–2k. Anything needing more is a signal to reach
  for the escape hatch, not to grow the core grammar.

---

## 7. Coverage checklist (schema must satisfy)

- [ ] PC + Bank+PC + CC + Note send, with value expressions and 0/127 & 0–63/64–127 conventions
- [ ] Per-effect bypass state + per-param editing (param-edit mode)
- [ ] Controller-composed scenes with "turn off the rest" semantics + optional amp/preset touch
- [ ] Radio group / exactly-one-of with cross-member LED reflection
- [ ] Tap tempo; expression continuous + toggle
- [ ] Momentary vs latching; context-dependent buttons (cross-control reads)
- [ ] Press/release/hold/doubletap/rotate/click/change + inbound cc/pc/note
- [ ] Reactive color (incl. blink) + label
- [ ] State: bool / enum-cycle / shared-named / live props / group
- [ ] Documented escape-hatch stub, off the required path

Every box maps to a node type in `dsl/schema.md §node reference`.

---

## Sources
- Line 6 Helix Stadium MIDI implementation (CC69 snapshots, CC64 tap, CC1/CC2 exp, CC58/59 looper
  split-range, block-bypass via MIDI Learn): <https://manuals.line6.com/en/helix-stadium/live/midi>
- General MIDI message-type behavior and MIDI-Learn conventions corroborated across vendor docs
  (Roland GT/GX MIDI implementation charts; UA, Cherry Audio MIDI-learn guides).
- iCap'n v1 SPEC §4 (control model, gesture timings, palette/color conventions) and SCRIPTING-DRAFT
  §4i (bounded reactive model definition).
