# The gear library: a device's record

The editor's Known gear is **OpenMIDI** (Morningstar's MIDI Dictionary,
https://github.com/Morningstar-Engineering/openmidi, Apache-2.0), vendored in `db/openmidi/`
(`NOTICE`, `UPSTREAM`: the commit; `tools/openmidi_refresh.sh` refreshes it), with our own
records in `db/gear/` over it. `tools/gear_library.nim` converts every OpenMIDI device
(below, "OpenMIDI's devices"), puts ours in place of the ones they name, checks them all and
writes the editor's copy (`web/editor/app/gear_library_data.nim`; run it after a change:
`tests/test_editor_model.nim` fails while it's stale) and `db/openmidi-diffs.md`, where ours
and OpenMIDI's disagree. Picked in the editor, the gear goes into the rig without the sources.

**Our records only enrich OpenMIDI, or hold what it can't:** a device whose map we've worked
out with more structure (presets, scenes, toggles with their values, short names) and a
source per fact; a device OpenMIDI hasn't got yet; something that isn't a device it would
hold (the Akai pads). A device missing upstream, or a correction to one, goes to OpenMIDI
(db/SOURCING.md); ours stays until it's there.

One file per device in `db/gear/`, named after its id (`helix.json`). The record is
the device's gear as a rig holds it (dsl/SCHEMA-V1.md: toggles, lists, knobs,
actions, pads), plus where each fact came from and how sure we are of it.

(v0.1, 2026-12-09, had a shape of its own against the v0.2 DSL's bindings: its one
record, the Ampero's, is now `gear/ampero.json`.)

## The record

```json
{
  "icapn_gear": 1,
  "id": "helix",
  "openmidi": {"brand": "line6", "model": "helix", "also": ["helixfloor", "helixlt", "helixrackandcontrol"]},
  "featured": true,
  "title": "Line 6 Helix",
  "maker": "Line 6",
  "model": "Helix (Floor, LT, Rack)",
  "kind": "modeler",
  "covers": "firmware 3.80",
  "sources": [
    {"id": "manual", "ref": "Helix 3.80 owner's manual, \"MIDI\"", "url": "https://…",
     "kind": "official", "confidence": "high"},
    {"id": "forum1", "ref": "a Line 6 forum post listing the looper CCs", "url": "https://…",
     "kind": "forum", "confidence": "low", "note": "one user, not confirmed"}
  ],
  "source": "manual",
  "setup": "Only what isn't obvious in setting it up, if anything.",
  "notes": "The research: what's left out, what it sends back, what the sources leave unsaid.",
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
| `openmidi` | the OpenMIDI device it stands for: `brand` and `model` (its keys: `data/brands/<brand>/<model>.yaml`), and `also`, other models of the brand it covers (variants with the same map); those aren't converted, and `db/openmidi-diffs.md` compares each with ours. With none, `model` is `""` and `why` says why (missing upstream, or not a device OpenMIDI holds); `brand` is still OpenMIDI's when it has the maker |
| `featured` | `true`: first in Known gear's menu (the owner's gear and the popular modelers) |
| `name` | optional: a shorter name for the gear than OpenMIDI's model name, for a record without `gear` |
| `title` | what Known gear's menu shows: maker and model (under its brand's group, without the maker) |
| `maker`, `model` | as the maker writes them; `model` may list the variants it covers |
| `kind` | `modeler`, `plugin`, `pedal`, `looper`, `amp`, `synth`, `app`, `controller`, `other` |
| `covers` | the firmware or version the map is for, and anything it assumes (a mode, a setting) |
| `sources` | every source used, each with `id`, `ref` (what it is), `url` (where; "" when there's none, e.g. a capture), `kind`, `confidence`, and an optional `note` |
| `source` | the source of every fact that doesn't name its own |
| `setup` | optional: what the gear panel says to whoever adds it, only what isn't obvious (a setting to turn on, CCs to assign on the device, a missing port, a guess to check), a line or two (at most 240 characters); left out when there's nothing |
| `notes` | the research, for us (never shown in the editor): what's left out (a list trimmed to fit the pedal), what the device sends back, what the sources leave unsaid or contradict |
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

## A record that only changes how a device shows

A record with `openmidi` naming a device and no `gear` (nor `title`, `maker`, `sources`...)
keeps OpenMIDI's conversion and changes only how it shows: `featured`, `name`, `title`.

## OpenMIDI's devices, converted

Each OpenMIDI file's CCs are read into a plain form first (`ParsedCc` in
`tools/gear_library.nim`, kept apart from the gear so another format can use it), each kind
only where the file says it plainly, everything else a range:

| kind | when | gear |
|---|---|---|
| toggle | a description naming two values off and on (`Off = 0, On = 127`, `0-63: off, 64-127: on`, bypass / engage, disabled / enabled), or two entries on one CC whose values never meet (one value each, or ranges such as 0-63 and 64-127), named ... On / ... Off (Bypass / Enable, ...) | a toggle with those values (the ends of two ranges) |
| momentary | the same, release and press | an action: press sent, release when let go |
| trigger | an entry sending one value (`min` = `max`) | an action |
| choice | a description that is only `value = name` pairs (or a few words before them in brackets), or entries on one CC whose values never meet, with a name in common (`Mic B: Dynamic 57`, `Mic B: Ribbon 121`) | a list on the CC |
| range | anything else (no description, prose, a scale such as `0 = 0%`, a list ending "etc.") | a knob over `min`..`max` |

Program change: a list of presets (`PC 0` to `PC 7`) when its PC description says it takes
them. Parts past what fits the pedal (about 3 KB of gear: the tests add each device to a rig,
under 6 KB of settings) are left out (presets, toggles, actions, lists, knobs, in that
order), and its `notes` say how many. Its one source is its OpenMIDI file (`community`,
`medium`), so every fact still has one. The editor holds a converted device's gear in a
compact form (`web/editor/app/gear_compact.nim`) and expands it when it's picked.

**Ids:** a converted device is `<brand>_<model>` from its OpenMIDI keys (`line6_hxeffects`);
ours keep theirs.
