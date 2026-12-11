# Handoff: can Apple's on-device model author iCap'n pedal configs?

Branch: `spike/fm-authoring`. You're on a Mac running macOS 27. Scott sets this
up and then leaves for the night: **anything that needs him (an Apple ID
sign-in, a licence click-through, a system setting behind his password) has to
be found in step 0, while he's still there.**

## The question

iCap'n is MIT-licensed firmware for a MIDI foot controller (the PaintAudio
MIDI Captain). Its next big feature is configs that a flat settings page can't
express: buttons whose meaning depends on other buttons, "exactly one of these
amps", scenes, a selector that decides what another button does. They're
written as a **bounded rules tree** (JSON, no loops, no functions) and authored
from a plain-English prompt by a **small on-device model**. A hard product rule:
**no paid model or subscription may be required.**

Apple's on-device foundation model (the Foundation Models framework, guided
generation with `@Generable`) is the free path on Apple devices. macOS 27 ships
the same system model as iOS 27, so this Mac can stand in for an iPhone.

**Spike question:** given our eval prompts, how often does Apple's model produce
a tree that validates and behaves correctly, after a validate → repair loop?
And what does it take to get there (prompt shape, decomposition, schema
changes)?

This is a measurement, not a product. Hacky code is fine; an honest number is
the deliverable.

## Read first (in this order, ~30 min)

| file | why |
|---|---|
| `SCRIPTING-DRAFT.md` §4i | the decided direction and the demo prompt (the north star) |
| `dsl/schema.md`, `dsl/schema.json` | the tree: state, groups, scenes, controls, actions, exprs |
| `dsl/examples/demo-pedal.json` | the full demo pedal, hand-written |
| `dsl/evals/README.md` | the 15 eval prompts (E0–E14) and the known schema gaps |
| `dsl/authoring/README.md` | existing Python pipeline: validator, repair loop, eval harness |
| `dsl/authoring/SCHEMA-GBNF-NOTES.md` | one schema quirk (`stateDecl.default`) and the "fully tagged" expr form |
| `dsl/engine/eval_runner.nim` | runs a tree against scripted presses, checks MIDI/LED/state |
| `research/ondevice-model.md` | model research; its OS 27 claims are marked "re-verify" |
| `db/SCHEMA.md`, `db/devices/hotone-ampero.json` | device facts the model would look up instead of inventing CCs |

Ignore the firmware (`src/`, `csource/`, `sim/`); nothing here touches it.

## Step 0: preflight (do this first, with Scott still there, 15 min max)

Check each item and tell Scott in one short message what's there, what you
installed, and what's missing. Anything missing that you can't fetch yourself
(see "Authorization") is a blocker to raise **now**.

1. **OS and hardware.** `sw_vers` shows macOS 27.x; `uname -m` is `arm64`.
2. **Apple Intelligence is on.** System Settings → Apple Intelligence & Siri, enabled
   and the model downloaded (the language must be a supported one, e.g. English
   US). Turning it on or finishing the model download may need Scott.
3. **Xcode toolchain with the macOS 27 SDK.** `xcode-select -p`,
   `xcodebuild -version`, `swift --version`. The framework needs the 27 SDK
   (Xcode 27). Command Line Tools alone may not have it. If Xcode 27 isn't
   installed, that's a Scott item (App Store / Apple ID). **No iOS SDK or
   simulator is needed**: the macOS model is the one under test.
4. **The model actually answers.** Build and run a ~10-line Swift program:
   ```swift
   import FoundationModels
   let model = SystemLanguageModel.default
   print(model.availability)
   let session = LanguageModelSession()
   print(try await session.respond(to: "Say hi in three words.").content)
   ```
   Then one guided-generation call with a tiny `@Generable` struct. If either
   fails, stop and report: that ends the spike for tonight.
5. **Python side.** `cd dsl/authoring && python3 -m venv .venv &&
   ./.venv/bin/pip install -r requirements.txt && ./.venv/bin/python tests.py`
   (26 assertions, no network). The `anthropic` package installs but must not
   be used (see constraints).
6. **Nim (optional, for behaviour scoring).** `nim -v` (2.x). If missing, try
   `brew install nim` or choosenim. Then `cd dsl/engine && nim c -r
   eval_runner.nim` should pass the existing evals. If Nim can't be had, score
   validity only and say so.
7. **Git.** You can commit and push to `spike/fm-authoring`.

## Authorization and constraints

- **You may download** what you can without Scott: Homebrew packages, pip/
  Swift packages, Nim, docs. **Not** anything that needs his Apple ID,
  passwords, a paid account, or a licence acceptance on his behalf.
- **No cloud models.** Don't call Claude, OpenAI or any hosted model as the
  generator; the point is the on-device floor. (The Claude "stand-in" in
  `generator.py` stays unused.) Using your own reasoning to write prompts, few-
  shot examples or code is fine.
- **Repo rules** (`CLAUDE.md`): snake_case for Nim identifiers; **no AI
  attribution in commits** (no `Co-Authored-By` trailer). Commit as you go on this
  branch and push. Don't touch `main`, and don't change the firmware.
- Changing `dsl/schema.json` is allowed on this branch if the model needs it,
  but every change goes in the write-up with its reason. Prefer an alternate
  "generation schema" plus a converter to canonical JSON over editing the
  canonical one.
- **Timebox:** ~8 hours. If something blocks for more than ~45 minutes, note
  it, take the simpler route, and move on.

## The plan

### 1. Probe the model (≈1 h)

Find out, with small experiments, and write the answers down:
- **Context size.** It was ~4K tokens in the 26 releases. Measure what fits
  (instructions + prompt + output). This decides everything below.
- **Guided generation for our shapes.** Does `@Generable` handle: enums with
  associated values (our tagged unions: `action` by `op`, `control` by `kind`,
  `midi` by `type`, `expr` by tag)? Recursive types (`if` holds action lists;
  `and`/`or` hold exprs)? Optional fields, arrays with `@Guide` counts, string
  choice lists (`anyOf` of fixed values)?
- **Tool calling.** Can the model call a `lookup_effect(device, name)` tool
  mid-generation, and does that combine with guided output?
- **Speed** per call on this machine.

### 2. A generation schema in Swift (≈1–2 h)

Mirror `schema.json` as `@Generable` Swift types, **fully tagged** (no "bare
literal OR object" unions; see SCHEMA-GBNF-NOTES), plus a converter that
writes canonical DSL JSON. Where a shape can't be expressed, simplify it and
record the gap (e.g. flatten exprs to a fixed depth, or represent colours as an
enum of named colours mapped to hex afterwards). `@Guide` descriptions are
your main lever for semantics; keep them short (context!).

### 3. Decompose to fit the context (≈1–2 h)

A whole demo tree won't come out of one ~4K call. Try, in order of simplicity:
1. **One shot** for the small evals (E1, E2, E4), as a baseline.
2. **Plan then fill:** call 1 produces the skeleton (state, groups, scenes,
   list of controls with one-line intents); then one call per control fills its
   handlers and colour exprs, given the skeleton; code assembles the tree.
3. **Facts by lookup:** give MIDI bindings either as a compact table in the
   prompt or via the tool from step 1. Either is fine, as long as the model
   doesn't invent CCs. For the demo, a bindings table with made-up but fixed
   CCs (like `demo-pedal.json`'s) is OK.

### 4. Harness (≈1 h)

- A Swift CLI (e.g. `dsl/fm/`, a SwiftPM package) that takes an eval id or
  prompt (+ bindings) and prints a canonical JSON tree, with a `--repair`
  mode that takes the previous tree and the validator's errors.
- Plug it into the Python harness as a new `Generator` subclass in
  `dsl/authoring/generator.py` (it shells out to the CLI), so `eval_harness.py`
  runs validate → repair (max 2–3 rounds) and scores it.
- **Behaviour scoring:** the engine's step specs (`dsl/engine/evals/*.json`)
  check against the golden tree's ids, but a generated tree names things its
  own way. Make id-agnostic copies keyed on switch **index** that check only
  emitted MIDI and LED colour, and run generated trees through
  `eval_runner`. If that's too much, score validity only and hand-check a
  few trees.

### 5. Run and measure (≈1–2 h)

Run E1, E2, E3, E4, E10 (they have goldens) and the demo E0; then as many prose
evals (E5–E14) as time allows. Several runs each if it's not deterministic.
Record per eval: valid on first try, valid after repair, behaviour pass, calls
and seconds taken. Keep the raw outputs (`dsl/fm/runs/`).

### 6. Write up (≈30 min)

`dsl/fm/RESULTS.md`, short and concrete:
- the step-0 environment, and anything that blocked;
- the model's limits as measured (context, union/recursion support, tools);
- the results table, and a failure taxonomy (wrong structure vs wrong
  semantics vs invented facts vs context overflow);
- what helped most (decomposition, `@Guide` text, examples, schema tweaks);
- a verdict: is Apple's model a viable free path for this, for which prompt
  sizes, and what would need to change? Compare with the "ship our own 1.5–3B
  model with GBNF" path from `research/ondevice-model.md` where you can.

Commit and push everything to `spike/fm-authoring`. Scott reads RESULTS.md
first.
