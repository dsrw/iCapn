# Authoring iCap'n configs with an on-device model (spike results)

Branch `spike/fm-authoring`, 2026-12-10/11. Everything is in `dsl/fm/`; raw runs
(every prompt, model output, validator error and behaviour failure) are in
`dsl/fm/runs/<tag>/`. Part 1 (sections 0–5) is Apple's Foundation Models; part 2
(section 6) adds extra passes and open-weight models; section 7 is the verdict.

## TL;DR

**Apple's on-device model isn't good enough; an open-weight model, Gemma 4 E4B, is
close, without any fine-tuning. Recommend: ship our own model (Gemma 4 E4B or a
fine-tune of it) behind the same pipeline.**

| model (Mac, same pipeline + specs, menu rev 4) | behaviour checks passed | fully correct runs | small config / demo |
|---|---|---|---|
| Inkling 2 Mini, LookAtMyQuant 1.65-bit (Apache 2.0 weights, 5.4 GB; Mac only, see 6.5) | 99.7% | 17/18 | 141 s / 14 min |
| **Gemma 4 E4B** (Apache 2.0, 4-bit 5.2 GB) | **95%** | **11/18** | 53 s / 4 min |
| Qwen3.5-4B (Apache 2.0, 3.0 GB) | 84% | 7/18 | 65 s / 5.6 min |
| Gemma 4 E2B (Apache 2.0, 2.8 GB) | 76% | 4/18 | 28 s / 2.2 min |
| Apple FM, Core Advanced 20B (Mac only) | 76% | 5/18 | 29 s / 3.3 min |
| Qwen3.5-2B (Apache 2.0, 1.3 GB) | 71% | 5/18 | 30 s / 3.4 min |
| *Apple FM, Core 3B on the iPhone (rev 1 menu)* | *68%* | *3/18* | *35 s / 3.3 min* |

- **Structure was solved early; meaning took the work.** Guided generation (Apple's
  or llama.cpp's JSON-schema grammar) makes every output parse. What raised
  behaviour scores was taking decisions away from the model: one call per control,
  closed id lists, ids and mirror states made by code, facts (bindings, MIDI
  numbers, device groups) given rather than inferred, a menu of behaviour patterns
  expanded by code, and the pattern *chosen* in its own voted call.
- **Apple's model is the weak link, not the pipeline.** The phone's 3B model
  reached 68% with every pass; the same pipeline gets 95% from Gemma 4 E4B. Apple's
  model can't be fine-tuned (adapters are gone in OS 27) and the 8K context rules
  out worked examples. Private Cloud Compute (32K context) is pending an
  entitlement (needs App Store Small Business Program enrolment; applied).
- **Open models give the same answers on the Mac and the phone** (same weights), so
  these Mac numbers carry over; only speed and memory must be checked on the
  phone. That check hasn't been done yet (Gemma 4 E4B is 5.2 GB at 4-bit; ~3.4 GB
  peak reported on an iPhone 17 Pro).
- **Remaining errors** are plausible-but-wrong fills (wrong pattern for a switch,
  layout dropping a control, colours). Several were fixed in code, not the model:
  see 6.3. Fine-tuning is the obvious next lever.
- **Small prompt changes move unrelated answers** (editing two pattern
  descriptions changed how a panic button was filled), another reason to prefer
  a fine-tuned model over prompt-tweaking.

## 0. Environment, and what blocked

| | |
|---|---|
| Mac | MacBook Air M4, 16 GB, macOS 27.2.1, Xcode 27.2 (selected via `DEVELOPER_DIR`; `xcode-select` still points at the CLT) |
| Mac's model | **AFM 3 Core Advanced** (20B), 8192-token context |
| iPhone 16 Pro | iOS 27.2.1, **AFM 3 Core** (3B), 8192-token context, driven over USB with `devicectl` |
| Python / Nim | validator tests 26/26; engine evals 116/116 |

- **The Mac is not a stand-in for the phone.** Every device has exactly one
  on-device model, chosen by chip and memory, and the API's `variant` is
  read-only. M3/M4 Macs with ≥12 GB get Core Advanced (20B); A17 Pro–A19 phones,
  including the iPhone 16 Pro, get Core (3B). The iOS Simulator reports
  `modelNotReady`, so it can't run Core either. So the generator runs on the phone
  itself: `ios-runner/` is a small app that runs a batch of jobs, launched from
  the Mac with `devicectl`. Mac numbers are reported alongside as a "bigger model"
  upper bound.
- **The phone was away 08:01–08:19** (it's also Scott's car key), and was locked
  again from ~08:48. Runs that hit
  the dead transport are excluded (kept in `runs/main/_phone_transport_failed/`);
  `phone_when_back.sh` waits until a test job really runs on the phone (connected
  *and* unlocked) and then reruns the phone set. Lesson for an unattended rig: a
  dedicated device, and a check that the phone is unlocked before every batch.
- Nothing else blocked. No cloud model was used; the Claude stand-in was never
  called.

## 1. The model's limits, as measured (`probes.py`, `runs/probes-*.json`)

| | Core (iPhone) | Core Advanced (Mac) |
|---|---|---|
| context | 8192 tokens (27.2; was 4K in 27.0/27.1 for Core) | 8192 |
| `reasoning` capability | no | no |
| tool calling | yes | yes |
| output speed | ~11 s for a 40-item JSON list (~55 tok/s) | same |
| typical call | 2–15 s; plus ~2 s per `devicectl` batch launch | 2–15 s |

**Token costs** (`tokenCount`, identical on both):

| item | tokens |
|---|---|
| canonical `schema.json` as text | 4,864 |
| the hand-written demo tree (`demo-pedal.json`, minified) | 2,997 |
| generation schema, whole tree in one call | 4,191 |
| per-control schema with the recursive Expr/Action defs | ~3,000–3,500 |
| Expr def alone | ~1,400 |
| skeleton / layout schemas | 270–880 |
| pattern-menu schema (v3) | 2,381–2,964 (+454 instructions) |

So the demo can't come out of one call: schema plus output alone exceed 8K, and
a one-shot repair that carries the previous tree overflowed at exactly 8,193
tokens. Decomposition isn't optional.

**Guided generation for our shapes:**
- Static `@Generable` **enums with associated values** work (tagged as
  `{"type":"toggle",...}`). **Classes** are rejected (`@Generable` is struct/enum
  only).
- A static **`indirect` recursive enum** (4 cases) worked on Core, but on Core
  Advanced the call failed with "8193 tokens exceeds 8192": the recursive schema
  blows up when rendered for that model. Don't rely on static recursion.
- `DynamicGenerationSchema` handles everything we need, built at runtime from
  Python: `anyOf` of tagged objects, recursion via `referenceTo`, closed string
  lists, integer ranges, array counts. Two things make it the key lever: id
  fields can be **closed lists of the ids declared so far**, so a dangling
  reference can't be generated; and the same code drives Mac and phone.
- **Tools + guided output** combine. But Core called `lookup_effect` correctly
  for all three effects and then wrote `reverb` six times, ignoring the results;
  given the same table in its instructions it was right. Tool schemas also cost
  120–270 tokens. **Put facts (bindings) in the prompt, not behind a tool.**
- **Structure is guaranteed; semantics are not.** Guided decoding makes every
  output parse and fit the schema, but the model fills every slot it's given:
  all four handlers on every switch, scenes and groups nobody asked for,
  enum values copied from the instructions' examples. Every empty-able list is
  an invitation.

## 2. What was tried

All pipelines: generate → convert to canonical JSON → `validate.py` → repair
(max 2 rounds) → behaviour score with `fm_eval` (index-keyed specs; exact MIDI,
LED colour by family; every golden scores 100% on its spec).

1. **oneshot**: one call, the whole tree, the fully tagged generation schema
   (`gen_schema.py`).
2. **plan_fill (v1, dev only)**: skeleton call + one call per control. Dropped
   after a dev run: the skeleton was unusable (0-based switch numbers,
   groups referencing undeclared states, invented scenes/encoders), 0/2 valid
   after repair.
3. **staged (v2)**: layout call (bindings + one line per switch/pedal; ids like
   `sw3` are derived by code) → design call (selectors, radio groups that own
   their values, scenes, flags; binding refs closed) → one fill per control
   (events list, Expr/Action defs; every id closed). Mirror states
   (`reverb_on` ↔ `reverb`) are derived by code, not asked for.
4. **patterns (v3)**: layout call, then one call per control that **picks a
   behaviour pattern** from a closed menu (toggle_effect, momentary_cc,
   send_on_press, choose, cycle, state_machine, set_value, scene_switch,
   all_off, toggle_with_override, modifier, pedal_toggle, pedal_position) and
   fills its typed slots. Code expands the pattern to canonical handlers,
   colours (dim "off" look derived) and labels. Calls run in order; each sees
   the selectors/groups earlier controls declared (closed lists). Bindings come
   from a facts table (the device-DB stand-in) for every eval.

## 3. Results

| eval | device | mode | runs | valid 1st | valid after repair | behaviour checks passed | all checks pass | calls | model s | wall s |
|---|---|---|---|---|---|---|---|---|---|---|
| E1_solo_boost | iPhone (Core) | oneshot | 1 | 0/1 | 0/1 | 58% (7/12) | 0/1 | 3 | 69 | 70 |
| E1_solo_boost | iPhone (Core) | staged | 3 | 3/3 | 3/3 | 11% (4/36) | 0/3 | 6 | 77 | 79 |
| E1_solo_boost | iPhone (Core) | patterns | 3 | 3/3 | 3/3 | 44% (16/36) | 0/3 | 3 | 10 | 12 |
| E1_solo_boost | Mac (Core Adv.) | oneshot | 1 | 0/1 | 0/1 | 25% (3/12) | 0/1 | 3 | 42 | 50 |
| E1_solo_boost | Mac (Core Adv.) | staged | 3 | 2/3 | 3/3 | 44% (16/36) | 0/3 | 9 | 89 | 92 |
| E1_solo_boost | Mac (Core Adv.) | patterns | 3 | 3/3 | 3/3 | 47% (17/36) | 0/3 | 3 | 84 | 103 |
| E2_radio_channels | iPhone (Core) | oneshot | 1 | 1/1 | 1/1 | 45% (9/20) | 0/1 | 1 | 40 | 41 |
| E2_radio_channels | iPhone (Core) | staged | 3 | 1/3 | 2/3 | 40% (24/60) | 0/3 | 11 | 132 | 136 |
| E2_radio_channels | iPhone (Core) | patterns | 3 | 3/3 | 3/3 | 62% (37/60) | 0/3 | 5 | 17 | 20 |
| E2_radio_channels | Mac (Core Adv.) | oneshot | 1 | 0/1 | 0/1 | 0% (0/20) | 0/1 | 3 | 49 | 240 |
| E2_radio_channels | Mac (Core Adv.) | staged | 3 | 3/3 | 3/3 | 47% (28/60) | 0/3 | 8 | 84 | 85 |
| E2_radio_channels | Mac (Core Adv.) | patterns | 3 | 3/3 | 3/3 | 58% (35/60) | 0/3 | 4 | 214 | 215 |
| E3_looper | iPhone (Core) | oneshot | 1 | 0/1 | 0/1 | 11% (2/19) | 0/1 | 3 | 72 | 74 |
| E3_looper | iPhone (Core) | staged | 3 | 3/3 | 3/3 | 32% (18/57) | 0/3 | 6 | 63 | 65 |
| E3_looper | iPhone (Core) | patterns | 3 | 2/3 | 3/3 | 70% (40/57) | 0/3 | 4 | 19 | 21 |
| E3_looper | Mac (Core Adv.) | oneshot | 1 | 0/1 | 0/1 | 0% (0/19) | 0/1 | 2 | 35 | 219 |
| E3_looper | Mac (Core Adv.) | staged | 3 | 3/3 | 3/3 | 42% (24/57) | 0/3 | 6 | 66 | 67 |
| E3_looper | Mac (Core Adv.) | patterns | 3 | 3/3 | 3/3 | 70% (40/57) | 0/3 | 3 | 24 | 25 |
| E4_tap_subdiv | iPhone (Core) | oneshot | 1 | 0/1 | 0/1 | 15% (2/13) | 0/1 | 3 | 64 | 66 |
| E4_tap_subdiv | iPhone (Core) | staged | 3 | 3/3 | 3/3 | 59% (23/39) | 0/3 | 5 | 42 | 44 |
| E4_tap_subdiv | iPhone (Core) | patterns | 3 | 3/3 | 3/3 | 85% (33/39) | 0/3 | 3 | 12 | 13 |
| E4_tap_subdiv | Mac (Core Adv.) | oneshot | 1 | 0/1 | 0/1 | 8% (1/13) | 0/1 | 3 | 78 | 87 |
| E4_tap_subdiv | Mac (Core Adv.) | staged | 3 | 3/3 | 3/3 | 44% (17/39) | 0/3 | 6 | 68 | 69 |
| E4_tap_subdiv | Mac (Core Adv.) | patterns | 3 | 3/3 | 3/3 | 95% (37/39) | 2/3 | 3 | 10 | 10 |
| E10_panic | iPhone (Core) | oneshot | 1 | 0/1 | 0/1 | 50% (1/2) | 0/1 | 3 | 80 | 257 |
| E10_panic | iPhone (Core) | staged | 3 | 3/3 | 3/3 | 33% (2/6) | 0/3 | 4 | 39 | 41 |
| E10_panic | iPhone (Core) | patterns | 3 | 3/3 | 3/3 | 50% (3/6) | 0/3 | 2 | 7 | 8 |
| E10_panic | Mac (Core Adv.) | oneshot | 1 | 0/1 | 0/1 | 0% (0/2) | 0/1 | 3 | 85 | 94 |
| E10_panic | Mac (Core Adv.) | staged | 3 | 3/3 | 3/3 | 17% (1/6) | 0/3 | 3 | 30 | 30 |
| E10_panic | Mac (Core Adv.) | patterns | 3 | 3/3 | 3/3 | 50% (3/6) | 0/3 | 2 | 6 | 6 |
| E0_demo | iPhone (Core) | staged | 3 | 3/3 | 3/3 | 44% (62/141) | 0/3 | 16 | 224 | 228 |
| E0_demo | iPhone (Core) | patterns | 3 | 3/3 | 3/3 | 55% (78/141) | 0/3 | 13 | 58 | 65 |
| E0_demo | Mac (Core Adv.) | oneshot | 1 | 0/1 | 0/1 | 9% (4/47) | 0/1 | 2 | 55 | 235 |
| E0_demo | Mac (Core Adv.) | staged | 3 | 3/3 | 3/3 | 55% (77/141) | 0/3 | 15 | 150 | 186 |
| E0_demo | Mac (Core Adv.) | patterns | 3 | 3/3 | 3/3 | 66% (93/141) | 0/3 | 14 | 57 | 161 |

**Prose evals E5–E14** (Mac, patterns, 1 seed, validity only, since there are no
behaviour specs; `runs/prose/`): 2/9 valid (E6, E7). See the taxonomy for why
the other 7 failed.

The phone was unplugged or locked twice during the run; the runs that hit a dead
transport were rerun afterwards (`phone_fill_gaps.sh`), so every row above is
complete. One-shot is one seed per eval on each device.

"behaviour checks passed" is the share of spec assertions (MIDI per event, LED
colour family, labels, blink) that hold; "all checks pass" is a run whose tree
behaves fully correctly.

## 4. Failure taxonomy

Counts are runs affected (a run can have several), from `summarize.py`:

- phone oneshot (5 runs): invalid tree after repair 4, wrong MIDI target 3, MIDI missing 2, wrong LED 2, stray MIDI 2, missing / misnumbered control 2, context overflow 1, wrong MIDI value/logic 1, wrong label 1
- phone staged (18 runs): stray MIDI 13, wrong MIDI target 13, wrong MIDI value/logic 10, wrong LED 9, MIDI missing 5, param-edit wrong 3, wrong label 3, invented MIDI number 2, invalid tree after repair 1
- phone patterns (18 runs): wrong MIDI target 15, wrong LED 11, stray MIDI 6, MIDI missing 6, wrong MIDI value/logic 4, param-edit wrong 3, invented MIDI number 3
- mac oneshot (6 runs): invalid tree after repair 6, missing / misnumbered control 5, invented MIDI number 4, context overflow 3, wrong MIDI target 2, wrong LED 1, MIDI missing 1, param-edit wrong 1, stray MIDI 1, wrong label 1
- mac staged (18 runs): MIDI missing 12, stray MIDI 10, wrong LED 9, invented MIDI number 8, wrong MIDI target 8, wrong MIDI value/logic 7, wrong label 3, missing / misnumbered control 2, context overflow 1, param-edit wrong 1
- mac patterns (18 runs): wrong MIDI target 13, wrong LED 9, stray MIDI 6, MIDI missing 5, invented MIDI number 3, wrong MIDI value/logic 3, missing / misnumbered control 2, param-edit wrong 1

**Wrong structure** (doesn't fit the schema/validator):
- *One-shot only*: invalid after 2 repairs in **10/11** runs (6/6 Mac, 4/5
  phone; missing or misnumbered controls, dangling references); 4 overflowed the context on
  repair. With the decomposed pipelines this nearly vanished: staged 3 of 36 runs
  needed repair and 1 stayed invalid; patterns 1 of 36 needed repair, none stayed
  invalid.
- *Prose evals (E5–E14, Mac, patterns, validity only)*: 2/9 valid. All 7 failures
  are the same harness gap, not the model: those prompts have no bindings table
  (the device-DB stand-in), so `toggle_effect` gets an empty effect list and the
  model writes `effect: "none"`. The pattern pipeline presumes the device DB.

**Wrong semantics** (valid tree, wrong behaviour): nearly all the remaining loss.
- *Number in the wrong slot*: tap tempo sent as `CC127 value 127` instead of
  `CC64 127` (E4, phone, all three seeds); the looper as `CC127 value 60/61/62`
  (E3). "CC64 value 127" in the prompt gets split the wrong way round.
- *Plausible but wrong pattern*: E1's "boost, but suppressed while B is held" →
  plain toggle or a radio `choose` (never `toggle_with_override`); E2's boost
  made a member of the amp-channel radio group, so every channel press also
  toggled it; the demo's latching stomps chosen as `momentary_cc` on the phone.
- *Over-filling*: every optional slot gets a value. `choose` always carried a
  program change, so E1's boost and the demo's tremolo/delay also sent
  `PC 0`/`PC 41`; the v2 design call invented groups and scenes; the v1 plan filled
  every array.
- *Missed clause*: E10 "panic = everything off *and back to the clean amp*" →
  everything off, clean amp never turned on (all 6 pattern runs, both devices).
- *LED colour*: wrong family or "off" picked as the lit colour (E2's boost
  `colour: off`); most "wrong LED" counts follow from a wrong state, though.

**Invented facts**: MIDI numbers not in the prompt appeared in 8/18 Mac and 2/18 phone
staged runs, 4/6 Mac one-shot, 3/18 pattern runs per device; almost all `0` or `127` (a
value written as a number). Giving bindings as facts removed invented CC
*numbers* for bound effects; the model still invents for free-standing sends
(tap tempo, looper).

**Context overflow**: one-shot only (3/6 Mac and 1/5 phone runs, always on repair, when the
previous tree plus errors are added). One staged demo run hit it once and
recovered. The decomposed pipelines keep each call under ~4.5K.

## 5. What helped, and what didn't

Roughly in order of effect:

1. **Decomposing the tree** (oneshot → per-control calls). Without it nothing is
   valid and repair overflows. Cost: 3–16 calls per config.
2. **Closed, derived ids.** Only valid ids can be generated (enum of declared
   states/bindings/groups); ids like `sw3`/`exp1` and mirror states
   (`reverb_on`) are made by code. This took the v1 plan's dangling references
   and 0-based switch numbers to zero.
3. **Facts in the prompt, not a tool.** The tool path wrote the right answer to
   the tool and then ignored it; the table in the prompt was used. Binding
   numbers stopped being invented once given as facts.
4. **A behaviour-pattern menu with typed slots** (v3) instead of free Expr/Action
   trees. Phone vs staged: E1 11→44%, E2 40→62%, E3 32→70%, E4 59→85%, E10 33→50%,
   demo 44→55%, with ~5× less model time (the per-call schema drops from ~3.3K to ~2.4K tokens and
   output is a few dozen tokens per control).
5. **Removing examples from instructions.** Example ids and values in the design
   instructions leaked straight into outputs.

Didn't help or wasn't possible:
- **Repair rounds** fix structure, not semantics: the validator can't tell
  `CC127 value 64` from `CC64 value 127`.
- **A bigger model.** Core Advanced (20B) scored −4 to +11 points against Core (3B) per
  eval on the same pipeline; it's the only one with full passes, on E4.
- **Reasoning**: not available on either device (`reasoning` capability false).
- **Adapters / fine-tuning the system model**: obsoleted in OS 27.0, so there's
  no way to teach the on-device model our DSL beyond the prompt.

**Schema**: `dsl/schema.json` is unchanged. The model writes a generation schema
(`gen_schema.py`, `fm_patterns.py`) that `convert.py` / `expand()` turn into
canonical JSON, which `validate.py` and the engine then check.

## 6. Part 2: extra passes, then open-weight models

### 6.1 Extra passes (`fm_v4.py`)

On top of the pattern pipeline, each switchable:
- **split**: the request as a list of requirements (user's wording kept), each
  tagged with its controls; a control's call sees its own.
- **facts**: channels, CCs and program changes parsed from the request by code;
  those fields become closed lists of the parsed numbers (no swapped CC/value, no
  invented numbers, no program change unless the request has one).
- **choose**: the pattern is picked in its own small call (with short examples),
  voted over 3 seeds; then only that pattern's fields are filled.

Ablation (Apple 20B, Mac): *choose* is the biggest single lever (E1 47→64%, E2
58→72%); *facts* and *split* alone don't help, but with *choose* they take E1 to
92% and E10 to 100%. On the phone (3B) all three passes: E1 44→69%, E4 85→100% (the
first fully correct phone runs), demo 55→65%; E2, E3, E10 flat; 2–3× the model time.

### 6.2 Open-weight models (`llama.py`)

Same jobs through `llama-server` (llama.cpp 1.1.1, Metal) with each job's schema
translated to JSON Schema, which llama.cpp enforces as a grammar: the same
"always parses" guarantee as Apple's guided generation. 4-bit GGUF builds, all
Apache 2.0 and ungated on Hugging Face: `ggml-org/gemma-4-E2B-it-GGUF` (Q4_0),
`google/gemma-4-E4B-it-qat-q4_0-gguf`, `ggml-org/Qwen3.5-4B-GGUF` (Q4_K_M),
`unsloth/Qwen3.5-2B-GGUF` (Q4_K_M). No fine-tuning; no extra examples beyond what
Apple's model got (the 128K context isn't used yet).

### 6.3 Pattern-menu revisions, driven by failures

- **rev 2–3**: every model failed the looper. A survey of 10 real loopers
  (`LOOPER_MIDI.md`) found three styles in the wild: a CC per function, one CC
  whose value picks the action, and "press this button" messages where the pedal
  runs its own state machine; some need press+release; none report state back.
  Changes: per-step CC in `cycle`; `cycle` vs `state_machine` described by whether
  the sequence wraps; optional release values.
- **rev 4**: rev 3's release option was over-filled (every model sent stray
  release messages), and Apple's model named LED states differently from
  transition states. Fixes, all code: a release value only if the request
  mentions release; `state_machine` states declared before transitions (closed
  names); the layout lists every control mentioned and is redone if it drops one;
  "dark" accepted as a colour (= off).
- **E10 facts**: "reset the amp radio group to Clean" failed for every model
  because the eval's facts listed the amps as plain effects. Giving the group as a
  device fact (what a device DB knows) fixed it for 4 of 5 models.

### 6.4 Results, menu rev 4 (Mac, 3 seeds each; fully correct runs in brackets)

| model | E1 | E2 | E3 looper | E4 | E10* | demo | overall | fully correct |
|---|---|---|---|---|---|---|---|---|
| Gemma 4 E4B | 94% (1) | 86% (2) | 100% (3) | 97% (2) | 100% (3) | 96% | **95%** | **11/18** |
| Qwen3.5-4B | 91% | 78% | 92% (1) | 100% (3) | 100% (3) | 78% | 84% | 7/18 |
| Gemma 4 E2B | 91% | 76% | 80% | 100% (3) | 66% (1) | 65% | 76% | 4/18 |
| Apple 20B | 77% | 85% (1) | 75% | 89% (1) | 100% (3) | 68% | 76% | 5/18 |
| Qwen3.5-2B | 75% | 65% | 75% | 92% (2) | 100% (3) | 64% | 71% | 5/18 |

\*E10 with the amp group given as a device fact (`runs/menu4-e10groups/`); the
rest from `runs/menu4/`. Model times are on a fanless M4 MacBook Air (one model at
a time; one earlier run overlapped a thermal shutdown and is excluded from timing).
The phone (3B) wasn't rerun on rev 4; its rev-1 numbers are in the TL;DR.

### 6.5 Inkling 2 Mini (added 2026-12-11 evening)

Thinking Machines' Inkling 2 Mini (26.4B-parameter looped MoE, 3.4–5.4B active, Apache 2.0)
as compressed to 1.65 bits/parameter by LookAtMyQuant
(`shinmegamiboson/Inkling-2-Mini-LookAtMyQuant-5.4GB`). Not a GGUF: it needs the LookAtMyQuant
MLX runtime, which has no structured output, so `lamq_server.py` drives the model token by token
with every step masked by an llguidance matcher compiled from the job's JSON schema (the same
guarantee as llama.cpp's grammar). Same suite, same passes, menu rev 4:

| | E1 | E2 | E3 looper | E4 | E10* | demo | overall | fully correct |
|---|---|---|---|---|---|---|---|---|
| Inkling 2 Mini 5.4 GB | 100% (3) | 100% (3) | 100% (3) | 100% (3) | 100% (3) | 99% (2) | **99.7%** | **17/18** |
| Gemma 4 E4B (for comparison) | 94% (1) | 86% (2) | 100% (3) | 97% (2) | 100% (3) | 96% | 95% | 11/18 |

The one miss: the demo's expression-pedal wah toggle sent CC 40 instead of CC 48 (seed 3).
Cost: ~2.4 min per small config and ~14 min for the demo on the M4 Air (~2.7× Gemma E4B; this
token-by-token path skips the runtime's fused decoder and drafter), ~7–7.7 GB peak memory. It
does not fit an 8 GB phone; the author's phone build (3.9 GB in RAM + 5.6 GB streamed from flash,
~9 tok/s on an iPhone Air) and a requantization of the full model are the follow-ups if this is
pursued. Caution when running: the first version of `lamq_server.py` used a generic prefill that
swapped the Mac into a hard lock; the current one uses the runtime's own prefill, caps MLX memory,
and `mem_watchdog.sh` kills the server near exhaustion.

### 6.6 Choosing a teacher for distillation (added 2026-12-12)

The plan is to fine-tune a small model (Gemma 4 E2B/E4B) on configs from a bigger teacher,
keeping only configs that pass every behaviour check. Claude writes the requests and specs
(`CASES.md`, `cases/*.jsonl`) but never the configs used as labels, since Anthropic's terms
bar training competing models. DeepSeek's API terms explicitly allow distillation.

Case files (`cases.py` format): `reference.jsonl` (the six evals above), `train-pilot.jsonl`
(40 training-style cases) and `heldout.jsonl` (20 cases used only for scoring, never training).

**First bake-off (v4 pipeline, menu rev 5):**
- Flash without thinking got 82% of the pilot fully correct.
- Thinking modes were worse and slower, and sometimes held a connection for 30+ min.
- Inkling (local) got 70% at ~4 min/case, too slow for thousands of configs.

Most failures were ours, not the models'. Two teachers failing the same looper cases pointed
at the menu.

**Fixes:**
- New `plan` mode (`fm_v4.py --passes plan`): one call configures every control with the whole
  request in view, plus the engine's conventions. On failure, the teacher is shown the failed
  checks, with a fresh seed, up to twice.
- Menu revs 6–8:
  - a `looper` pattern (starts empty; stop and clear via `set_value`; release value; stopped colour);
  - momentary on/off values;
  - scenes no longer list amp-group members as effects (which double-sent and switched the amp off on clear).

**Results (menu rev 7; held-out on rev 8):**

| teacher, thinking off | set | first answer fully correct | after corrections | median s/case | $/case |
|---|---|---|---|---|---|
| DeepSeek V4.1 Flash | pilot | 38/40 | 40/40 | 3 | 0.0026 |
| DeepSeek V4.1 Flash | 6 evals × 3 seeds | 15/18 | 18/18 | 3 | 0.0017 |
| DeepSeek V4.1 Flash | held-out | 18/20 | 20/20 | 3 | 0.0032 |
| DeepSeek V4 Pro | pilot | 38/40 | 40/40 | 6 | 0.0118 |
| DeepSeek V4 Pro | 6 evals × 3 seeds | 17/18 | 18/18 | 6 | 0.0093 |

**Teacher: DeepSeek V4.1 Flash, thinking off.**
- "After corrections" counts usable configs. Corrections see the specs' failed checks, so
  first-answer accuracy (~90–95%) is the teacher's own skill.
- The menu was fixed while looking at the pilot cases. The held-out set's rev-8 fix (stopped
  colour) came from a held-out miss, so treat the held-out figures as slightly optimistic.

`deepseek.py` (the bridge):
- The key is read from `~/.config/icapn/deepseek.env`.
- Every request has a hard deadline.
- During outages it waits for DeepSeek to answer a real request again (up to an hour).
- Cases lost to the network are re-run, not scored.
- Spend is capped by an estimate in `runs/deepseek-spend.json`.

The whole bake-off cost about $1.50.

### 6.7 First student: Gemma 4 E2B + LoRA (added 2026-12-13)

**Data:**
- 400 new requests in five areas (`cases/train-b1-*.jsonl`: loopers, amps, switches, rigs,
  messy wording), plus the 40 pilot cases.
- DeepSeek Flash generated configs for them (plan mode, seeds 1 and 2, `run_gen.sh`).
  869 of 880 runs passed every check, for about $1.
- `train/export.py` turns each passing run into two examples: the layout call and the plan
  call. That gives 1,566 training and 172 validation examples (`train/data-b1`).
  Held-out tags are refused. `train/exclude.txt` drops two requests that came too close to
  held-out ones.

**Training:**
- `run_train.sh` runs MLX LoRA on 16 layers for 800 steps at batch 1, capped at 9 GB
  (`train/lora_capped.py`). It took about 3 h on the M4 Air, plugged in and awake.
- Validation loss went from 1.67 to 0.20.

**Serving:** `mlx_student_server.py` serves base + adapter, with every token masked to the
job's JSON schema (llguidance). The student's prompt has no schema text, as in training.

**Held-out results (20 requests, one answer each, no corrections):**

| model | fully correct | checks passed | median s/case (Mac) |
|---|---|---|---|
| Gemma 4 E2B, untuned (schema text in prompt) | 5/20 | 77% | 15 |
| **Gemma 4 E2B + LoRA** | **11/20** | **93%** | 13 |
| DeepSeek Flash (teacher), for reference | 18/20 | | 3 |

H15 fails for both E2B models (invalid config) and needs a look. Next: E4B on the same data.

### Shipping decisions

- **Strip the vision and audio encoders from the shipped model.** Decided 2026-12-13.
  They are separate towers in front of the language model, whose soft tokens are projected
  into its input. Text-only requests never run them, so removing them can't change output.
  - In E2B 4-bit they are 0.95 GB of 3.55 GB (audio 610 MB, vision 335 MB).
    `mlx-lm` already loads only the language model (2.6 GB peak).
  - Do it when the runtime is chosen (MLX checkpoint, GGUF or Core ML): drop
    `audio_tower.*`, `vision_tower.*`, `embed_audio.*` and `embed_vision.*`, and save a
    text-only config.
- To check then: memory-map the per-layer embeddings (1.3 GB in E2B; one row read per token
  per layer) so they stay on flash, not in RAM.
- Only if size becomes a problem: trim the 262K vocabulary. This is riskier, because user
  text can be anything. The grammar mask would need to match, and the model would need
  re-checking.

## 7. Verdict

| | Apple FM | own open model (Gemma 4 E4B) |
|---|---|---|
| accuracy, this harness | 68% phone (3B), 76% Mac (20B) | **95%**, untuned |
| valid-output guarantee | guided generation | JSON-schema grammar (llama.cpp); same guarantee |
| teach it the DSL | prompt only; adapters obsoleted; 8K context | fine-tune (LoRA); 128K context for examples |
| ships as | nothing to download | ~5 GB download (4-bit) and an inference runtime |
| same model everywhere | no: 3B on phones, 20B on Macs | yes: Mac results carry to the phone |
| changes under us | in any OS update | pinned |
| licence | n/a | Apache 2.0 |

**Recommendation:**
1. **Build authoring on our own model, starting with Gemma 4 E4B**, behind the
   pattern pipeline (`fm_v4.py` with all passes) and with facts from the device
   database (bindings, device groups, looper behaviour).
2. **Next check: Gemma 4 E4B on the iPhone 16 Pro** (MLX Swift or llama.cpp in the
   runner app): memory alongside the app (may need the increased-memory-limit
   entitlement), speed, and whether the 4-bit build behaves the same. If it doesn't
   fit, Gemma 4 E2B (2.8 GB) is the fallback at 76%, and the case for fine-tuning
   it gets stronger.
3. **Fine-tune for the remaining gap**, on synthetic pattern-level examples, scored
   by this harness with held-out prompts. Until a fine-tune is planned, the 128K
   context allows many worked examples per pattern (untested).
4. **Keep a "here's what I understood" review step** in the UX: even at 95% of
   checks, 7 of 18 runs had some error, and the errors look plausible.
5. **Retest Private Cloud Compute** if the entitlement arrives: same API, 32K
   context; a cloud fallback for devices that can't hold the model.

Caveats: 3 seeds per eval and 6 scored evals; the specs check the prompt's stated
behaviour, not everything a user might want; the menu and passes were tuned while
looking at these evals (the examples avoid their wording, but a held-out set is
needed before trusting the numbers); prose evals E5–E14 were only run in part 1.

## Files

| file | what |
|---|---|
| `Sources/FMKit/Runner.swift` | generic runner: job (instructions, prompt, JSON schema descriptor) → `DynamicGenerationSchema` call → JSON, timing, token counts |
| `Sources/fmrun`, `ios-runner/` | the same runner as a Mac CLI and as an iPhone app (xcodegen; `build.sh`) |
| `fm_device.py` | runs job batches on the Mac or the phone (`devicectl copy` + `process launch --console`) |
| `probes.py` | step-1 probes |
| `gen_schema.py`, `convert.py` | generation schemas (oneshot, plan, v2) and the converters to canonical JSON |
| `fm_harness.py` | oneshot / plan_fill / staged pipelines + validate → repair + scoring |
| `fm_patterns.py` | v3 pattern pipeline |
| `fm_eval.nim`, `make_specs.py`, `specs/` | id-agnostic behaviour scoring |
| `fm_v4.py` | v4: patterns + split / facts / choose passes, menu rev 4 fixes |
| `lamq_server.py`, `mem_watchdog.sh`, `run_inkling.sh` | LookAtMyQuant models (Inkling 2 Mini) with llguidance schema enforcement, served to `llama.py` as `--target llama-inkling54`; needs `.venv-lamq` (`lookatmyquant`, `llguidance`) |
| `llama.py` | open-weight models via llama-server with schema-enforced output (`--target llama-<model>`; GGUFs in `models/`, gitignored) |
| `LOOPER_MIDI.md` | how 10 real loopers are controlled over MIDI |
| `run_menu.sh`, `run_e10.sh` | the rev-4 runs |
| `summarize.py` | results tables (`./py summarize.py <tag>`) |

Teacher runs: `./py fm_v4.py --case-file cases/heldout.jsonl --cases all --target deepseek-flash-nothink --passes plan --tag mine`
then `./py bake_summary.py mine` (needs `DEEPSEEK_API_KEY` in `~/.config/icapn/deepseek.env`).

Reproduce: `./build.sh` (Mac + phone) for Apple FM; `brew install llama.cpp` and the
GGUFs above in `models/` for open models; then e.g.
`./py fm_v4.py --target llama-gemma-e4b --cases E1,E2,E3,E4,E10,E0 --seeds 1,2,3 --tag mine`
and `./py summarize.py mine`.
