# iCap'n Device DB — record schema (v0.1)

**Status:** v0.1 seed (2026-12-09). First fully-mapped device: `devices/hotone-ampero.json`.
JSON Schema: [`device-record.schema.json`](device-record.schema.json) (draft 2020-12).

## What this is

The device DB is the **product bottleneck** (per `research/ondevice-model.md §5`): a small on-device
authoring model is good at *structure + semantics* but must look up *facts* — which CC toggles the
reverb, which PC recalls the JCM patch, what "tube screamer" means on *this* box. The model calls a
`lookupEffect()` tool against this DB; the DB answers with records shaped so they drop straight into a
DSL program.

A **device record** = everything needed to drive one device over MIDI: its identity, its transport
(channel + how bypass/preset/params work), its controllable effects with MIDI bindings, a
canonical-effect taxonomy map, curated "sounds-like" substitutions, and **per-fact provenance**.

## The contract with `dsl/schema.json`

The record's `effects[].binding` objects **mirror `dsl/schema.json#/$defs/binding` exactly**
(`bypass` / `select` / `position` / `state` / `on_value` / `off_value` / `params[]`). A resolved
lookup therefore composes directly into a DSL program's top-level `bindings` map:

```
DB record  effects[id=fx1].binding   ──►   DSL  bindings["tube_screamer"]
  { bypass:{cc:48}, on_value:127, params:[{id,midi,...}] }
```

`params[].midi` and all message nodes use the same tagged `midi` union as the DSL (`cc` / `pc` /
`note`). The DB adds two fields the DSL binding doesn't need but the crawl does: `midi.cc_lsb` (the
LSB CC of a 14-bit param pair) and, on effects, a `models[]` catalog documenting what each slot can
load. When resolving to the DSL, drop `cc_lsb` (send 7-bit MSB) or expand to a 2-CC macro.

## Record shape (top level)

| key | required | meaning |
|---|---|---|
| `icapn_device_db` | ✓ | `"0.1"` |
| `identity` | ✓ | make / model / product_code / kind / firmware / **map_type** / **map_status** |
| `transport` | ✓ | default_channel, bypass_convention, preset, **param_control**, tap_tempo, expression, inbound_feedback, other_cc[] |
| `effects` | ✓ | the controllable blocks/slots; each has an `id` (the effectId), `category`, a `binding`, and an optional `models[]` catalog |
| `presets` | | patch/preset list (program/bank/name) |
| `taxonomy_map` | | canonical effect name → `{effect, model, based_on, match}` |
| `substitutions` | | **subjective** "sounds-like" swaps; every entry `subjective:true` + a `confidence` |
| `provenance` | ✓ | `sources[]` (id/url/type/trust) + `blocked[]` (login/paywall/unreadable) |
| `demo_note` | | how the north-star demo maps to this device + what was tweaked |

### `identity.map_type` / `map_status` — the owner's hard filter

The owner does **not** want to tell the model which patch to use or which CC maps to which effect.
So records are ranked by how fixed their map is:

- `map_type`: **`static-published`** (fixed factory CC/PC map in official docs — *preferred*) ·
  `static-community` (fixed map, but only community-sourced) · `midi-learn` (user must assign CCs —
  *disfavored*) · `mixed`.
- `map_status`: `verified-doc` · `verified-hardware` · `unverified` · `blocked`.

A device is demo-eligible only if its **bypass + preset** facts are `static-published`/`static-community`
and `verified`. Param control may be weaker (see below) as long as it's documented.

### `transport.bypass_convention`

Captures the value semantics once: `range-64` (0–63 off / 64–127 on, the Ampero/Helix convention),
`toggle-0-127`, `range-custom`, or `each-value-toggles`. Canonical `on_value`/`off_value` feed the
DSL binding.

### `transport.param_control` — be honest here

This is where cheap static-map devices differ most. `method` ∈ `fixed-cc` · `assignable-cc` ·
`quick-knobs` · `nrpn` · `sysex` · `midi-learn` · `none`, plus `max_live_targets` (how many params can
be addressed at once) and a `note` that **states plainly any limit bearing on the per-effect
param-edit demo**. Example: the Ampero exposes only 3 Quick Access Knobs (14-bit) + 1 expression, so
param-edit is "one headline param per effect," not three. Record the truth; the demo bends to it.

### `effects[]` and `models[]`

`effects[]` are the device's **fixed controllable blocks** (slots, for a modeler). Each `binding` is
the MIDI fact (which CC/PC, what on/off). `models[]` is a catalog of what can be *loaded* into a
slot, each with its documented params (`paramDoc`: name/range/desc). Model params are objective
(from the manual) but are only MIDI-addressable to the extent `param_control` allows.

### `taxonomy_map` vs `substitutions` (fact vs opinion)

- `taxonomy_map` holds **objective** matches: an explicit branded model (`"tube screamer" → Green
  Drive, based_on TS-808, match:"exact"`) or a clearly-correct category mapping (`match:"close"`).
- `substitutions` holds **subjective** "sounds-like" swaps for effects the device has no model of
  (`"fender champ" → Tweed Lux`). Every entry MUST be `subjective:true` with a `confidence`, and the
  UX MUST present it as a *suggested* substitute, never as fact. Keep opinion out of `taxonomy_map`.

### Provenance (required, per fact)

Every CC/PC/channel/model fact carries a `provenance: ["<sourceId>", ...]` referencing
`provenance.sources[]`. Sources carry `type` (manufacturer-manual / -midi-chart / -site / github /
forum / retailer / prior-research / hardware-capture) and `trust` (authoritative / corroborating /
weak). **MIDI CC/PC maps are facts, not copyrightable** — we store the numbers and cite the source;
we do **not** paste large verbatim manual prose. Anything paywalled/login-walled/unreadable goes in
`provenance.blocked[]` with what it would have confirmed, for the owner to log in and fetch later.

## Validation

```
npx -y ajv-cli@5 validate -c ajv-formats \
  -s db/device-record.schema.json -d "db/devices/*.json" --spec=draft2020
```

(`additionalProperties:false` throughout; underscore-prefixed `_comment` keys are allowed anywhere
at the top level for human notes.)
