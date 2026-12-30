# A better MIDI device database: design (draft, 2026-12-18)

What we want from a database of how gear takes MIDI, how it extends OpenMIDI, and
how we'd build the data. The plan: settle this, then offer it to OpenMIDI as a pull
request with a few example devices (the owner writes the prose: who we are, that we
make a controller of our own, that the data is agent-generated and sourced). If they
decline, the same format lives in a public repo of ours.

## Decisions

1. **A superset of OpenMIDI's YAML.** Every existing field stays as it is; every new
   field is optional, so their site, app and files keep working and a file can be
   upgraded one control at a time.
2. **Roles are a growable list:** a short fixed vocabulary to start (below), extended
   by pull request.
3. **Apache-2.0**, as OpenMIDI is. It shuts out only GPLv2-only projects (the FSF
   counts Apache-2.0's patent clause as an extra restriction), and asks anyone who
   ships the data to include the license and NOTICE. Facts aren't copyrightable in
   most places anyway; the license covers the structure and the prose.
4. **Protocols are files of their own**, which devices reference with parameters
   (Fractal's third-party SysEx: one file, the Axe-Fx III / FM3 / FM9 each with their
   model byte; Roland's RQ1/DT1: one framing, a different address map per device). A
   protocol only one device speaks may be written inline in that device. Models with
   identical MIDI share one file through `mapping.json` (several models, one file);
   there's no `extends` (near-identical families like HX Stomp and HX Stomp XL just
   keep two files).

## What a device record says

Everything below is new and optional, beside OpenMIDI's fields (`brand`,
`device_name`, `midi_in`, `midi_thru`, `midi_clock`, `phantom_power`,
`midi_channel.instructions`, `pc.description`, `cc: [{name, value, min, max, type,
description}]`).

### Identity
- `covers`: the models the file describes, when several share it.
- `firmware`: the range the record is for (`">=3.80"`).
- `kind`: modeler, pedal, amp, synth, drum, looper, plugin, app, controller, other.
- `ports`: DIN, TRS (type A / type B), USB device, USB host, BLE.
- `channel`: the default, and whether it listens on every channel (`omni`).

### Controls
Each entry in `cc:` (and in the new `nrpn:`, `notes:`, `sysex:` lists) can add:
- `label`: a short name for small screens (up to 8 characters).
- `role`: what it does, from the vocabulary below, with `slot` where it names one of
  several (a block, a footswitch, an expression pedal).
- `kind` and its values, as data rather than prose:
  - `toggle`: `off` and `on` values sent, and `on_from` (the value from which input
    reads as on: 64 for most);
  - `momentary`: `press` and `release`;
  - `trigger`: `send`, and `any_value: true` when any value does it;
  - `range`: `min`, `max`, and optionally `unit` and points mapping values to real
    ones (`{0: 0, 127: 2000}` ms);
  - `choice`: `values: [{value | from..to, name}]` (a delay's note divisions by
    range, "8 = next").
- `channel`: an offset or a fixed channel, for gear that listens on several (Helix
  Stadium's mixer on channels 3–5).
- `source` and `confidence` (below).

OpenMIDI's `description` stays and keeps saying the same in words.

### Message types
`cc` (and 14-bit pairs: `lsb: <cc>`), `nrpn`, `pc`, bank select, `notes` (pads,
drum triggers), pitch bend, and `sysex` templates with named fields
(`"F0 00 01 74 {model} 11 {note} {string} {cents} F7"`).

### Programs
```yaml
programs:
  numbering: {banks: 32, per_bank: 4, label: "{bank:02}{slot:A}", first_pc: 0}
  bank_select: {cc: 0, values: [0, 1, 2, 3, 4, 5, 6, 7]}   # or msb/lsb
  source: manual
```
Scenes and snapshots are controls with the `scene_select` role.

### Assignable gear
`assignable: true` with a note, for gear with no fixed CCs (Boss CONTROL ASSIGN,
Fractal). A suggested mapping is allowed, marked `suggested: true`, and the device's
own documentation is the source of the procedure, not of the numbers.

### What it sends back
```yaml
sends:
  - {message: program_change, when: preset_change, setting: "Global Settings > MIDI/Tempo > MIDI PC Send"}
  - {message: {cc: 69}, when: snapshot_change, setting: "Snapshot CC Send"}
  - {message: clock}
protocols:
  - ref: fractal_third_party
    params: {model: 0x10}
    supports: [tuner, preset_name, scene_name, bypass, tempo]
    setting: "Setup > MIDI > Send Realtime Sysex"
```

### Quirks
`quirks:` a list of short, sourced statements a controller has to know: "toggles only
on 127", "needs MIDI mode X", "drops messages faster than N a second", "doesn't echo
its state".

### Provenance
- `sources:` named, each with `kind` (official, mirror, community, forum, capture,
  inferred), `url`, `title`, the document's `version`.
- Every fact may name its `source` (default: the record's first) and `confidence`
  (high, medium, low; default by the source's kind).
- `tested:` who checked it on hardware, with which firmware, when.
- `generated: {by: agent | person, reviewed: false | <who>}` on the record.

## Roles (the starting vocabulary)

Presets and banks: `preset_select`, `preset_up`, `preset_down`, `bank_select`,
`bank_up`, `bank_down`, `setlist_select`. Scenes: `scene_select`, `scene_up`,
`scene_down`. Effects: `bypass` (the whole unit), `block_toggle` (with `slot`),
`block_channel`. Time: `tap_tempo`, `tempo`. Tuner: `tuner`. Looper: `looper_record`,
`looper_overdub`, `looper_play`, `looper_stop`, `looper_undo`, `looper_clear`,
`looper_half_speed`, `looper_reverse`. Continuous: `expression` (with `slot`),
`volume`, `wah`, `mix`, `gain`, `parameter` (with `slot`: a "knob 1–8"). Footswitch
emulation: `footswitch` (with `slot`). Display: `view`, `page_next`, `page_prev`.

A role says what a control does, not how it's sent: a tuner that toggles on any value
and one with an off/on pair both have `role: tuner`.

## Building the data

1. **Import OpenMIDI** (done in iCap'n: `db/openmidi/`, `tools/gear_library.nim`):
   610 devices, about 20,000 CCs. About 24% read as structured from their
   descriptions (toggles, choices, triggers); 76% are plain ranges, 12,776 of them with
   no description at all. Each imported fact is `OpenMIDI, medium`.
2. **Our 36 hand-mapped devices** (`db/gear/`) go into the new format: they already
   carry sources per fact.
3. **An agent per brand,** featured gear first: the official MIDI documentation,
   then kinds, roles, programs, what the device sends back, and a source on every
   fact. A validator (JSON Schema) catches structure; a diff against OpenMIDI's
   previous values flags disagreements for a second look (the first pass found one
   real error: HeadRush Gigboard's footswitches, `db/openmidi-diffs.md`); whatever
   needs a login goes to a blocked list for a person.
4. **Upkeep:** `firmware` and the sources' versions make "which records are older
   than the current manual" a query.

## The pull request to OpenMIDI

- The JSON Schema and a validator (for their CI and ours), and a README section on the
  new fields.
- Three devices upgraded in place: Helix Floor (programs, snapshots, what it sends),
  a pedal with choices and real units (a Strymon or Chase Bliss), and the Axe-Fx III
  (assignable, a protocol file).
- One protocol file: Fractal's third-party SysEx.
- Prepared on a fork under the owner's account; opened only with the owner's
  description.

## Revisions from building the examples (2026-12-18)

Building the proposal's draft (`db/proposal/`, removed 2026-12-30, in git at 7bd4f49: the
schema, the validator, Helix Floor, TimeLine MX, Axe-Fx III, Fractal's protocol, our 36
records converted by `tools/gear_to_proposal.py`) changed these; its `README-proposal.md` is
the last word on field names.

- `on`/`off` keys read as booleans in YAML: a toggle has `on_value`, `off_value`,
  `on_from`. A choice's list is `choices` (not `values`, too close to OpenMIDI's
  `value`, the CC). Real-unit points are a list of pairs (`[[0, -3], [30, 0]]`): number
  keys become strings in `all.json`.
- **No new device `kind` or `ports`:** OpenMIDI's `device_type` and `midi_inputs` /
  `midi_outputs` already say it; their vocabularies are extended (`amp`, `looper`,
  `plugin`, `app`; `ble`, `trs_type_b_*`). (To confirm with the owner.)
- Several models in one file: a `file` key on a model in `mapping.json` (upstream's two
  scripts build the path from the model's value: a one-line change each).
- `part_of` links OpenMIDI's one-entry-per-value lists to the choice or toggle they form.
- Adding sources to an existing file names the earlier contribution as a source of its
  own (`openmidi_contrib`), so the unchecked entries aren't claimed by the new source.
- A note's number is `number` (`note` is a fact's note); `scene_change`, not
  `snapshot_change`; a source's `read` date.
- `programs` gained `count`, `first_bank`, `named` (Katana channels, a fixed PC), and
  `bank_select.meaning` (`setlist` | `more_presets`) and `size`; `sends` gained `default`
  and `ports`; `assignable` is an object (`note`, `setting`).
- Firmware ranges are space-separated comparators (`'>=20.0 <21.0'`).
- The validator needs `jsonschema` beside PyYAML (OpenMIDI's CI installs only PyYAML).
- Roles added: `looper_once`, `looper_redo`, `freeze`, `drum_play`.

**Gaps the converter found** (the format, not the data): an exclusive group spanning
several CCs (scenes each on their own CC, Kemper's rig slots); a device's short name
(a device-level `label`); the settings a map assumes (MIDI PC Receive on, Performance
Mode); a pad's release as a Note Off; gear with no CCs (OpenMIDI requires a non-empty
`cc`); roles for advanced looper verbs, transport, morph, capture, tone controls.

**Errors found upstream** (worth reporting with the proposal): Helix Floor's Looper
Block on/off swapped; TimeLine MX's Looper Full/Half Speed is CC 126 (not 26) and
Looper Redo CC 99 (not 90); HeadRush Gigboard's footswitches are CC 50–53 (not 49–52,
`db/openmidi-diffs.md`).
