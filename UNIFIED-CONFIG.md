# One config for the whole pedal: design note

**Status:** draft for review. Nothing here is built yet.

**Names:**
- The **pedal editor** is the on-device settings.
- The **advanced editor** is the web editor (and later the visual one).
- A **standard** switch is one the pedal editor can show.
- An **advanced** switch is one that only the advanced editor can show.

## Goals

1. There is one config for the pedal, and it lives on the pedal. Every switch
   is in it, whether it was set up on the pedal or in the advanced editor. Any
   computer can read it back and keep editing.
2. A switch is standard whenever its setup fits what the pedal editor can
   show, however it was built. Advanced is never chosen; it's what happens
   when the advanced editor is asked for something the pedal editor can't
   show.
3. Advanced is set only by an upload from the advanced editor. On the pedal it
   can only be turned off: one way, behind a confirmation.
4. An advanced switch can watch and change a standard switch, and the standard
   switch stays standard and editable on the pedal.
5. The pedal never runs the rules compiler. Editing on the pedal never needs a
   recompile.

## The document

There's one document, in DSL form. Its `controls` hold every control, written
in one of two shapes.

**Standard control:** the same fields as today's `controls.json` switch record,
with `kind` and `index` added. It has no `on` handlers and no `color` /
`label` / `blink` expressions.

```jsonc
{ "kind": "switch", "index": 1, "name": "Drive", "short": "DRV",
  "mode": "toggle", "channel": "default", "cc": 20,
  "on_messages": [], "off_messages": [],
  "feedback_mode": "midi", "on_color": 12, "off_color": 1 }
```

**Advanced control:** today's DSL control, with `id`, `on` handlers, and the
reactive `color` / `label` / `blink` expressions.

```jsonc
{ "id": "sw3", "kind": "switch", "index": 3, "name": "Scene", "short": "SCN",
  "on": { "press": [ … ], "hold": [ … ] },
  "color": { … }, "label": { … } }
```

The rest of the DSL (`bindings`, `state`, `groups`, `scenes`, `snapshots`,
`on_midi`, `param_edit`) is used only by advanced controls.

The document's `device` block isn't stored. The advanced editor fills it from
the system settings, so `default_channel` has one home.

The new standard modes from `TODO.md` (cycle, program change, step,
exclusive groups, …) are added to the standard shape as the pedal editor
learns them. Each one widens what stays standard.

### Which switches are standard

This is decided by the advanced editor, at upload, by one rule: **a control is
standard if it has the standard shape.** If you build something in the
advanced editor that a standard mode can express (a toggle sending CC 20, say),
the editor rewrites it into the standard shape before upload. The pedal then
shows it as an ordinary toggle.

That rewriting is the hardest part of the advanced editor. Each standard mode
needs a recognizer that turns the handlers a user would naturally write back
into that mode. Where none matches, the switch stays advanced. That's
acceptable, just less tidy.

The editor shows a Standard/Advanced badge on every control as you edit. An
edit that turns a switch advanced says why, e.g. "double-tap can't be edited on
the pedal".

## On flash

The pedal doesn't parse the advanced part. Storing it as one opaque piece
keeps parsing cheap and memory low.

**Config region** (0x1FC000, 16 KB, unchanged): today's `config_blob`, plus a
fourth section.

| section | content | pedal reads it? |
|---|---|---|
| 1 | system JSON | yes |
| 2 | controls JSON: standard records; advanced ones are only `{index, name, short, advanced: true}` | yes |
| 3 | palette JSON | yes |
| 4 | **advanced source**: the advanced controls and the rest of the DSL, deflate-compressed by the editor | no, kept as bytes |

- The pedal editor rewrites sections 1–3 as it does now and copies section 4
  across unchanged.
- The demo pedal's source is about 9 KB as JSON and about 1.8 KB compressed.
  Today's config is about 2.5 KB, so the whole thing fits with lots of room.
- Compression happens only in the editor: the browser's `CompressionStream`,
  or zlib in the Mac tool. The pedal never decompresses.

**Rules region** (0x1F8000, unchanged): the compiled program, a cache of
section 4. Format version 2 adds three header slots (slots 27–31 are free):
- **Source hash:** FNV-1a of section 4's bytes, so the pedal can tell whether
  the program belongs to the stored source.
- **Advanced mask:** which switch indices the program drives.
- **Bridge mask:** which standard switches it reads or sets, for "Used by" and
  the warnings.

At load the pedal compares the hash with section 4, and the advanced mask
with the controls' `advanced` flags:
- If they agree, the advanced switches go to the program.
- If they don't (an interrupted upload, say), advanced switches are inert: no
  MIDI, LED off, and the event log says "rules out of date". Standard switches
  are unaffected.

Every combination of a stored program and a stored config therefore has safe
behaviour. That's what makes it fine to write the two regions in two steps.

## The bridge to standard switches

New DSL nodes, referring to a standard switch by its number:

| node | form | meaning |
|---|---|---|
| read | `{"switch": 1, "prop": "on"}` | bool: the switch is on (lit) |
| read | `{"switch": 1, "prop": "value"}` | int: the value it last sent (cycle and step: the current value; toggle: on/off value) |
| set | `{"op": "set_switch", "switch": 1, "on": expr}` | puts the switch in that state as if it had been pressed: it sends its own MIDI and shows its own colours |
| set | `{"op": "set_switch", "switch": 1, "value": expr}` | for cycle and step switches |
| event | `"on": {"switch_change": [ … ]}` on a control, with `{"input": "switch"}` = which one changed | react when a standard switch changes, by press or by incoming MIDI |

- These go only by switch number and state, never by the switch's settings.
  Retuning switch 1 on the pedal (new CC, colours, even toggle → cycle) needs
  no recompile.
- Reactive `color` / `label` / `blink` expressions that read a standard switch
  are recomputed when it changes, the same as for states now.
- **Compile time:** the compiler can't know switch 1's mode, because the pedal
  can change it. `on` is meaningful for every mode. `value` reads 0 for modes
  without a value, and `set_switch … value` is ignored for them.
- **On the pedal:** the program's bridge mask lets the pedal editor show "Used
  by SW3" on switch 1's settings. Changing switch 1 to disabled or pad warns
  first, naming the switches that use it.
- **In the runtime** (all on core0): the engine notifies the player when a
  standard switch changes. Two new opcodes read and set it through the engine.

## Turning advanced off on the pedal

An advanced switch's settings screen shows its names (still editable), a note
that it's set up in the advanced editor, and "Make standard…". After the
confirmation:

- The switch becomes a default standard switch, keeping its names.
- The program's part for it is ignored from then on: the runtime has a
  per-control enable mask. The program isn't rewritten.
- Section 4 isn't touched, so the source hash still matches.
- If other advanced switches read or set its states, the prompt names them
  first. They keep running, but nothing drives those states any more.

The next time the advanced editor reads the pedal, it sees the switch is
standard. It drops that control from the source and offers to repair anything
that referred to it.

## Who wins

The pedal is the truth. The advanced editor always reads the document from the
pedal before editing and writes the whole document back. If the pedal changed
in between (its config hash differs from what the editor read), the editor
reports a conflict and re-reads instead of overwriting.

## SysEx changes

Protocol version 2 (`SYSEX.md`):

- **READ** (new, host → device): `target, offset num3`. The pedal replies with
  **DATA_OUT** (new, device → host): `offset num3`, up to 256 packed bytes, and
  `total num3`. The host asks for each chunk in turn. The pedal keeps no read
  state, so a dropped reply is just asked for again.
- Readable targets: 2 = config (all four sections) and 1 = rules program, for
  diagnostics.
- **The whole-document write** is two existing uploads: the rules program
  first, then the config. The hash check covers the moment in between. The
  config now applies **at once** instead of at the next boot, so the whole
  document changes in one go without a restart.
- INFO adds the config's length and CRC, for the conflict check above.

## Encoder and expression pedals

These are the same model, controls with an `advanced` flag. Param edit, which
borrows the encoder while a switch is being edited, belongs to the advanced
switch that owns the params. The encoder itself can stay standard.

## Migration

- A config without section 4 or `advanced` flags loads as all standard,
  exactly as now.
- A rules program stored by today's branch (format 1, no hash) is treated as
  out of date and ignored. Only test pedals have one.

## Pages (not designed here)

Pages aren't designed yet. This design leaves room for them: a control can
later gain a `page` alongside its `index`, and the bridge refers to a switch by
number, which can become page + number.

## Work, roughly in order

1. Models and `config_io`: `short`, `advanced`, section 4 passthrough,
   migration.
2. Per-switch routing on core0, the runtime enable mask, the hash and mask
   check.
3. Program format 2 and the compiler: bridge nodes and opcodes, the header
   slots, the engine hooks.
4. SysEx v2: READ / DATA_OUT, applying the config at once, the INFO additions.
5. Pedal editor: the advanced switch screen, "Make standard…", "Used by", the
   warnings.
6. Advanced editor: read from the pedal, whole-pedal view, badges, recognizers
   that rewrite into standard modes, conflict check, compressed section 4.

Steps 1–4 can be tested in the host tests and the simulator. Step 6 can start
on recognizers for the existing modes (momentary, toggle) before the new
standard modes exist.

## Questions for you

1. **Exclusive groups with an advanced member.** If a group mixes standard and
   advanced switches, the simple answer is that the whole group becomes
   advanced. The alternative is letting a standard group include an advanced
   switch through the bridge. I'd start with the simple answer.
2. **The bridge's `value`** for a toggle: its on/off CC value, or just 1/0?
   I've written the sent value, which is more useful for "send what switch 1
   sends".
3. **Applying a config at once** after upload, rather than at reboot. It's
   needed for the whole-document write, but it changes the protocol's current
   promise. It's not a problem now because nothing uses that promise yet.
