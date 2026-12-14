# schema -> GBNF findings (iCap'n authoring spike)

De-risking the question from `research/ondevice-model.md` §2a / §3: **is `dsl/schema.json`
grammar-compilable, and does a valid tree round-trip under the generated grammar?**

Tooling: llama.cpp's `json_schema_to_grammar.py` (vendored at `vendor/`, from tag `b4404`
of `ggml-org/llama.cpp`; the `.py`/`.mjs` converters were removed from `master`, only the
C++ one remains there now, so we pin a tag that still ships the Python CLI).

## Headline

- **YES, the canonical `dsl/schema.json` compiles to GBNF** with the stock converter,
  **exit 0, 398 rules**, no errors. See `schema.gbnf`.
- The research note's worry — *"the converter supports a subset — no `anyOf/oneOf`
  mixing"* — is **outdated for the current converter.** It implements
  `_generate_union_rule()` and compiles our tagged-union nodes (`action` by `op`,
  `control` by `kind`, `midi`/`valueExpr`/`expr` anyOf, the `type:[...]` scalar unions)
  without complaint. The tagged-union design in `schema.json` is exactly what makes this
  clean — no re-encoding of the unions is required.
- A **single, small** semantic delta blocks round-tripping valid trees (below). It is not
  a union problem and not a compile failure; it is the converter's handling of one
  match-anything subschema.

## The one blocker: `stateDecl.default: {}` compiles to the `object` primitive

`$defs.stateDecl.properties.default` is the empty schema `{}` (JSON-Schema "any value").
The converter maps an empty schema to its **`object`** primitive (accepts only `{...}`),
not to its **`value`** primitive (any JSON). So the generated grammar rejects a scalar
default — and every real state default is a scalar (`false`, `64`, `"champ"`). This makes
`demo-pedal.json` and all three eval goldens fail to parse under the as-is grammar.

**Proposed minimal re-encoding (NOT applied to the shared `schema.json`):** give `default`
an explicit scalar union so it compiles to a union rule that accepts bool/int/string:

```json
"default": { "type": ["boolean", "integer", "string"] }
```

This is applied, in a local copy only, by `patch_schema.py` -> `schema.patched.json`
(canonical file untouched, per the spike guardrail). With that one change the grammar
(`schema.patched.gbnf`) accepts all four goldens plus the two added evals.

> Note the schema's `enum` default values are strings and int defaults are small ints, so
> the scalar union is sufficient; no enum-value coupling is needed in the grammar (the
> validator checks default-vs-type semantics, not the grammar).

## Two inherent GBNF properties (handled by a canonicalizer, not schema bugs)

The generated grammar is correct but **narrower than JSON** in two ways that any
grammar-constrained decoder shares. The model satisfies them *by construction*; to verify
an existing hand-written tree we canonicalize first (`gbnf.py` `Canonicalizer`):

1. **Fixed key order.** The converter emits each object's `required` keys first (schema
   order) then its optional keys (schema order), each omittable but not reorderable. E.g.
   a `cc` midi node must be `{type, cc, channel?, value?}` — `channel` cannot precede `cc`.
   The canonicalizer reorders tree keys to match.
2. **No `^_` comment keys.** The converter ignores `patternProperties`, and with the
   top-level `additionalProperties:false` the grammar forbids the `_note`/`_prompt`
   free-form comment keys the schema otherwise allows. The canonicalizer strips `_`-keys.
   (Fine in practice: the model never needs to emit comments; this only affects verifying
   hand-authored files that contain them.)

`schema.md` §6 already anticipates this ("GBNF generation normalizes the … expr union into
a fully-tagged form; the human/canonical JSON keeps the shorthand"). The canonicalizer is
the host-side implementation of that normalization step.

## Round-trip result

`python make_grammar.py --check` (and `tests.py` §2):

| tree | round-trip under `schema.patched.gbnf` |
|---|---|
| `engine/trees/demo-pedal.json` (E0, the north-star demo) | ACCEPT |
| `evals/eval-solo-boost.json` (E1) | ACCEPT |
| `evals/eval-radio-channels.json` (E2) | ACCEPT |
| `evals/eval-looper.json` (E3) | ACCEPT |
| `authoring/evals_added/eval-tap-subdiv.json` (E4) | ACCEPT |
| `authoring/evals_added/eval-panic.json` (E10) | ACCEPT |

The recognizer is shown to **discriminate** (not vacuously accept): it rejects missing
required props, bad `const` discriminators, out-of-range integers, unknown keys, and bad
enum values (`tests.py` §3).

## What this de-risks / what it does not

- De-risked: the schema's **shape** is GBNF-viable today with an off-the-shelf converter,
  and one trivial scalar-union edit makes valid trees round-trip. The expr/action/midi
  tagged unions — the parts the research note flagged as risky — are fine.
- NOT covered here (needs hardware, out of scope): running the grammar inside a real
  decoder (llama.cpp Metal / MLX logit mask) on device, Apple `@Generable` mirroring, and
  decode-time latency. `gbnf.py` is a spike recognizer for round-trip proof, not llama.cpp's
  C++ grammar engine.

## Recommended canonical-schema change

Apply the one `default` re-encoding to `dsl/schema.json` (owned by others — proposed, not
done here):

```
- "default": {},
+ "default": { "type": ["boolean", "integer", "string"] },
```

Everything else in `schema.json` is already GBNF-ready.
