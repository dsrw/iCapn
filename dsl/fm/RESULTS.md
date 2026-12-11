# Can Apple's on-device model author iCap'n configs? (spike results)

Branch `spike/fm-authoring`, night of 2026-12-10/11. Everything is in `dsl/fm/`;
raw runs (every prompt, model output, validator error and behaviour failure) are
in `dsl/fm/runs/main/`.

## TL;DR

**Not good enough to ship as the authoring path. Keep it as a candidate front end
for a narrow pattern menu, and keep the own-model + GBNF plan (Path B) alive.**

- **Structure is solved; meaning isn't.** Every multi-call pipeline produced
  schema-valid, validator-clean trees nearly every time (the pattern pipeline:
  35/36 runs valid first try across both devices, 36/36 after repair). But only
  **2 of 83 scored runs behaved fully correctly**: both on the Mac (20B), both the
  simplest eval (E4, tap tempo + subdivision). **No phone run fully passed.**
- **On the phone (3B, the real target), the best pipeline passed 44–85% of
  behaviour checks per eval** (patterns: E1 44%, E2 62%, E3 70%, E4 85%, E10 50%,
  demo 55%) at **10–20 s per small config, ~60 s for the demo**. The 20B Mac model
  is only a few points better on the same pipeline. Model size isn't the
  bottleneck; *how much the model has to decide* is.
- **One call can't do it.** The demo's generation schema alone is 4.2K of the 8K
  context; one-shot was invalid in 10/11 runs (6/6 Mac, 4/5 phone) and overflowed on
  repair in 4.
- **What moved the numbers was taking decisions away from the model**: closed
  id lists, ids and mirror states derived by code, facts (bindings) in the prompt
  rather than behind a tool, and finally a menu of behaviour patterns that code
  expands. Each step helped; staged → patterns roughly doubled the phone's scores
  on E1–E3 and cut its time ~5×.
- The remaining errors are of the "slot filled with a plausible wrong value" kind
  (CC number vs value swapped, wrong pattern from the menu, stray program change,
  "reset to clean" missed), which neither guided generation nor the validator can
  catch. Users would get configs that load fine and then do the wrong thing.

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

## 6. Verdict

**Compared with shipping our own 1.5–3B model with a GBNF grammar (Path B):**

| | Apple FM (as measured) | own model + GBNF |
|---|---|---|
| structurally valid output | yes (guided generation; same guarantee as GBNF) | yes |
| fits the DSL | only after heavy decomposition: 8K context, schema alone 2.4–4.2K | context and grammar are ours |
| teach it the DSL | prompt only (adapters obsoleted) | fine-tune on generated (prompt, tree) pairs; this is where the semantic errors above get fixed |
| size / cost to ship | 0 MB, free, already on device | ~1–2 GB download, our inference stack |
| devices | Apple Intelligence devices only; 3B on phones, 20B on recent Macs: *two different models to test against* | every device we choose |
| speed (phone) | 10–20 s small config, ~60 s demo | unmeasured; similar class of model |
| control over updates | Apple can change the model under us in any OS update | pinned |

**Recommendation:**
1. **Don't build the authoring UX on FM alone.** Semantic accuracy (44–85% of
   checks, 0 full passes on the phone) is far from a "describe it and it works"
   experience, and without adapters there's no lever left except more scaffolding.
2. **Keep the scaffolding, whichever model wins.** The pattern pipeline, closed
   ids, facts-from-DB and id-agnostic behaviour scoring are model-independent and
   are what made the numbers move. They are the right shape for Path B too, and
   they make the fine-tuning target small (choose a pattern + fill ~5 slots).
3. **Path B next, with a fair comparison.** Fine-tune a 1.5–3B model on
   synthetic pattern-level examples and run it through this same harness and
   specs. OS 27's `LanguageModel` protocol may let our model sit behind the same
   Swift API, so the app code wouldn't care which one is used. That's worth a
   quick check.
4. **FM is still useful for cheap, low-risk jobs now**: naming/labels, choosing
   colours, picking a pattern for a *single* control the user is editing, where a
   wrong answer is visible and one tap to fix.

Caveats: 3 seeds per eval; behaviour specs cover the prompt's stated behaviour,
not everything a user might want; Mac timings are inflated (two jobs shared the
one on-device model), the phone timings are clean.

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
| `summarize.py` | the table above |

Reproduce: `./build.sh` (Mac + phone), then e.g.
`./py fm_patterns.py --target phone --cases E1,E2,E3,E4,E10,E0 --seeds 1,2,3 --tag main`
and `./py summarize.py main`.
