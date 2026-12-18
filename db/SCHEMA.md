# The gear library: a device's record

One file per device in `db/gear/`, named after its id (`helix.json`). The record is
the device's gear as a rig holds it (dsl/SCHEMA-V1.md: toggles, lists, knobs,
actions, pads), plus where each fact came from and how sure we are of it. The
editor's Known gear offers every device; `tools/gear_library.nim` checks them and
writes the editor's copy (`web/editor/app/gear_library_data.nim`; run it after a
change: `tests/test_editor_model.nim` fails while it's stale). Picked in the editor,
the gear goes into the rig without the sources.

(v0.1, 2026-12-09, had a shape of its own against the v0.2 DSL's bindings:
`devices/hotone-ampero.json` is the one record made in it, to convert.)

## The record

```json
{
  "icapn_gear": 1,
  "id": "helix",
  "title": "Line 6 Helix",
  "maker": "Line 6",
  "model": "Helix (Floor, LT, Rack)",
  "kind": "modeller",
  "covers": "firmware 3.80",
  "sources": [
    {"id": "manual", "ref": "Helix 3.80 owner's manual, \"MIDI\"", "url": "https://…",
     "kind": "official", "confidence": "high"},
    {"id": "forum1", "ref": "a Line 6 forum post listing the looper CCs", "url": "https://…",
     "kind": "forum", "confidence": "low", "note": "one user, not confirmed"}
  ],
  "source": "manual",
  "notes": "What a user should know: what's left out, what it sends back, how to set it up.",
  "gear": {
    "name": "Helix", "channel": 1,
    "lists": [{"id": "snapshot", "name": "Snapshot", "send": {"cc": 69},
               "options": [{"id": "s1", "name": "Snapshot 1", "value": 0}, …]}],
    "toggles": [{"id": "looper", "name": "Looper", "cc": 67, "source": "forum1"}],
    …
  }
}
```

| key | |
|---|---|
| `icapn_gear` | `1` |
| `id` | stable (rigs, tests and the editor name the device by it): `a-z`, `0-9`, `_` |
| `title` | what Known gear's menu shows: maker and model |
| `maker`, `model` | as the maker writes them; `model` may list the variants it covers |
| `kind` | `modeller`, `plugin`, `pedal`, `looper`, `amp`, `synth`, `app`, `controller`, `other` |
| `covers` | the firmware or version the map is for, and anything it assumes (a mode, a setting) |
| `sources` | every source used, each with `id`, `ref` (what it is), `url` (where; "" when there's none, e.g. a capture), `kind`, `confidence`, and an optional `note` |
| `source` | the source of every fact that doesn't name its own |
| `notes` | for the person picking it: what's left out (a list trimmed to fit the pedal), what the device sends back, what to set up on it |
| `gear` | the gear: dsl/SCHEMA-V1.md, its `name` what the rig calls it, its `channel` the device's default (left out: the rig's) |

**A fact's source:** any part, and any list option, may say `"source": "<id>"` (its
own, not the record's `source`) and `"confidence"` (overriding its source's, e.g. a
CC an official chart gives but the forum says is wrong on this firmware).

**Source kinds:**

| kind | |
|---|---|
| `official` | the maker's manual, MIDI chart or support page |
| `mirror` | a copy of the maker's document elsewhere (manualslib, manuals.plus, a retailer) |
| `community` | a map people keep and confirm: a wiki, a maintained GitHub project, a pinned forum post |
| `forum` | a single post, a video, a comment |
| `capture` | what the device was seen to send or do (the pedal's MIDI log, a MIDI monitor) |
| `inferred` | worked out, not read: a pattern, a sibling model, the default of a MIDI-learn scheme we chose |

**Confidence:** `high` (official, or confirmed on the device), `medium` (a mirror, a
community map others confirm, an official source for another firmware), `low` (one
post, an inference, unconfirmed).

## What fits

The pedal holds a rig's settings in 16 KB: a long list (128 presets) is trimmed to
what's useful (the first bank, say) and `notes` says so. Names are the maker's,
short. The gear has to upload (the test adds each device to a rig and uploads it, at
most 6 KB).
