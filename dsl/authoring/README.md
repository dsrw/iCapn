# iCap'n authoring pipeline — spike (PROOF, not production)

Proves a model can emit valid iCap'n DSL config trees in the bounded IR, end-to-end:
**schema → GBNF grammar · validator + semantic checks · repair loop · eval harness**,
demonstrated with **Claude (API) as a labeled STAND-IN generator only**.

> **This is a pipeline proof, not the shipped authoring path.** The on-device model is
> Apple Foundation Models (`@Generable` guided generation) or an on-device Qwen-class
> model with real llama.cpp/MLX GBNF decoding — which needs the user's hardware and is out
> of scope here. Claude does not do GBNF; the stand-in puts the schema + few-shot in the
> prompt and uses tool/JSON output, then relies on the validator + repair loop. See
> `research/ondevice-model.md`. Everything in this folder runs host-side; nothing ships to
> the device. The only thing that leaves the machine is DSL/prompt content, via the
> explicit Claude stand-in gated on `ANTHROPIC_API_KEY`.

All writes are confined to this directory (`dsl/authoring/`); the canonical
`dsl/schema.json` and the Spike-1 source tree are never edited.

## Setup

```sh
cd dsl/authoring
python3 -m venv .venv
./.venv/bin/pip install -r requirements.txt
```

## Run

```sh
# 1. schema -> GBNF (canonical + round-trippable patched copy) and round-trip the goldens
./.venv/bin/python make_grammar.py --check

# 2. validate any tree (schema 2020-12 + semantic checks, structured errors)
./.venv/bin/python validate.py ../engine/trees/demo-pedal.json

# 3. end-to-end eval: generate -> validate -> repair -> score
#    no key  -> offline proof (golden replay + scripted repair demo)
#    key set -> live Claude STAND-IN
./.venv/bin/python eval_harness.py --json summary.json

# 4. self-tests (no network): grammar accept/reject, validator firing, repair, standin path
./.venv/bin/python tests.py
```

To exercise the live Claude stand-in: `export ANTHROPIC_API_KEY=...`
(optionally `ANTHROPIC_MODEL=...`; default `claude-opus-5-5`) then run `eval_harness.py`.

## Files

| file | role |
|---|---|
| `vendor/json_schema_to_grammar.py` | llama.cpp converter (pinned tag b4404), run `-I` isolated |
| `make_grammar.py` | schema → `schema.gbnf` (canonical) + `schema.patched.gbnf`; `--check` round-trips |
| `patch_schema.py` / `schema.patched.json` | proposed minimal re-encoding (one scalar-union edit) — canonical schema untouched |
| `gbnf.py` | spike GBNF recognizer + schema-driven canonicalizer; round-trip proof |
| `validate.py` | **Task 2** — JSON-Schema 2020-12 + semantic/referential checks, structured errors |
| `repair.py` | **Task 3** — JSON extraction, repair-prompt builder, validate→repair loop |
| `generator.py` | **Task 5** — `ClaudeStandIn` (live) + offline `ReplayGenerator`/`ScriptedGenerator` |
| `eval_harness.py` | **Task 4** — scores a generator; primary metric = valid-after-repair rate |
| `eval_prompts.json` | eval set: E0 demo + E1–E3 goldens + E4/E10 added here |
| `evals_added/` | the two golden trees added by this spike (E4 tap/subdiv, E10 panic) |
| `tests.py` | self-contained checks (26 assertions, no network) |
| `SCHEMA-GBNF-NOTES.md` | the schema→GBNF findings + proposed canonical change |

See `SCHEMA-GBNF-NOTES.md` for the grammar-compilability answer and the one proposed schema edit.
