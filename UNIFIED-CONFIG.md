# One config for the whole pedal: design note

**Status:** agreed 2026-12-11. Being built on `v2/rules-runtime`.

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

**Standard control:** the pedal's own record (`controls.json`). In the
document it's a control naming gear, as any control does (`dsl/SCHEMA-V1.md`
§5 has the table): `split` writes the numbers the pedal stores; `merge` finds
the gear again, or makes it.

```jsonc
// the document                                  // the switch's record
"gear": { "drive": { "channel": 2,               { "label": "DRV", "send_mode": "toggle",
  "toggles": [{ "id": "on", "cc": 20, "on": 100,   "channel": 2, "cc": 20, "cc_enabled": true,
    "do_on": [{ "op": "send",                      "on_value": 100,
                "midi": [{ "pc": 4 }] }] }],
  "follows": true } },                             "on_messages": [{ "type": "pc", "channel": 2, "data1": 4 }],
{ "kind": "switch", "index": 1, "label": "DRV",    "feedback_mode": "midi",
  "states": [                                        "color": 4, "off_level": 0 }
    { "id": "off", "name": "Off",
      "do": [{ "op": "turn", "gear": "drive", "part": "on", "on": false }] },
    { "id": "on", "name": "On", "color": 4,
      "do": [{ "op": "turn", "gear": "drive", "part": "on", "on": true }] } ],
  "on": { "press": [{ "op": "next", "gear": "pedal", "part": "sw1" }] } }
```

A switch's record has one `color` (a palette number), lit at `on_level`%
(100 when left out) and off as `off_color` (0 or left out: `color`) at
`off_level`% (-1 or left out: the rig's, `system.json`'s `off_level`,
the document's `display.off_level`; 0: dark). The two states say the same: the
second's `color` and `level` lit, the first's off (`dim`: the rig's; no
color: dark). The editor's toggle and momentary switches are these two
states (a press stepping through them; momentary, pressed into the second and
let go into the first), and `merge` writes every standard switch, the push
and an expression switch so. The older form (a press toggling the gear, a
light following it) still splits as standard.

**Advanced control:** today's DSL control, with `id`, `on` handlers, and the
reactive `color` / `label` / `blink` expressions.

```jsonc
{ "id": "sw3", "kind": "switch", "index": 3, "label": "SCN",
  "on": { "press": [ … ], "hold": [ … ] },
  "color": { … }, "label": { … } }
```

Records have no `output`: everything goes everywhere (FIRMWARE-CHANGES 42;
an old record's `output` is ignored).

The rest of the DSL (`bindings`, `state`, `groups`, `scenes`, `snapshots`,
`on_midi`, `param_edit`) is stored with the advanced source. Standard switches
name `bindings` too, so the source is stored whenever there are any, even
with no advanced controls.

The document's `device` block isn't stored. The pedal has no default
channel: every message and every control record says its own.

New standard modes (cycle, program change, step,
exclusive groups, …) are added to the standard shape as the pedal editor
learns them. Each one widens what stays standard.

### Which switches are standard

This is decided by the advanced editor, at upload, by one rule: **a control is
standard if it has the standard shape.** If you build something in the
advanced editor that a standard mode can express (a toggle sending CC 20, say),
the editor rewrites it into the standard shape before upload. The pedal then
shows it as an ordinary toggle. A controller's pad the pedal plays (a `pad`
control, CONTROLLERS.md, "Pads you play") is always advanced: the pedal's own
records have no pads. So is a controller's knob, fader or encoder turning
gear knobs (a `dial`, `fader` or controller's `encoder` control,
CONTROLLERS.md, "Knobs and faders you turn"), or any of them the same as
one of the pedal's controls (`same_as`, CONTROLLERS.md, "The same as"): the
program's controllers block (program format 19) holds each, with its
controller's messages (`controller`) and its knobs' `encoding`. Read back
from the pedal (`merge`), they come from the rig's source, as its advanced
switches do.

There is one toggle, not two. In the advanced editor a toggle is made as a
standard toggle, and a control only becomes advanced when it gets something the
standard form can't do (`ADVANCED-EDITOR.md`). Recognizers are the cleanup pass
for documents written by hand as JSON: steps that amount to a standard mode are
rewritten into it. They match only when it's the same in practice (incoming CC
moves the LED, colors from the palette, other controls that read its memory
rewritten to use the bridge). Where none matches, the switch stays advanced.
That's acceptable, just less tidy.

A standard switch is exactly what the pedal's menus edit: besides its CC, one
extra message when it's turned on and one when it's turned off (its gear's
`do_on` and `do_off`, a Send MIDI step of one message each; `on_messages` and
`off_messages` in the record, `MAX_EXTRA_MESSAGES`). A toggle sending more
either way is advanced, its messages in the program, and comes back from the
pedal as it went (`split`, then `merge`). The pedal refuses a config whose
record holds more (`config_blob_valid`).

A switch that opens and closes the tuner (`TUNER.md`) is standard too: its press
is `toggle` on `pedal.tuner` and nothing else, lit while the tuner's up (`light`:
`{"when": {"on": "pedal", "part": "tuner"}, "color", "level", "off"}`) or in
one color (a palette number, `{color, level}`, or none: dark). Its record's
`send_mode` is `"tuner"`; it sends no MIDI. The tuner's own steps (When it
opens / closes: `gear.pedal.tuner`, `dsl/SCHEMA-V1.md` §4) are the program's,
which runs them however it opens or closes, this record's press too.

The editor shows a Standard/Advanced badge on every control as you edit. An
edit that turns a switch advanced says why, e.g. "double-tap can't be edited on
the pedal".

## On flash

The pedal doesn't parse the advanced part. Storing it as one opaque piece
keeps parsing cheap and memory low.

**Config region** (0x1FC000, 16 KB, unchanged): the `config_blob`, binary
(SYSEX.md, "The config's binary form"): the pedal handles no JSON config. The
editor and the tools convert, and speak of its parts by their JSON names.

| part | content | pedal reads it? |
|---|---|---|
| system (`system.json`) | the system settings | yes |
| controls (`controls.json`) | standard records; advanced ones are only `advanced` and a switch's `label`; the MIDI Teach list | yes |
| palette (`palette.json`) | the colors | yes |
| **advanced source** | a format byte (0 = JSON, 1 = deflate-compressed JSON), then the advanced controls and the rest of the DSL | no, kept as bytes |

- The pedal editor rewrites sections 1–3 as it does now and copies section 4
  across unchanged.
- What only the editor reads goes in section 4 too, and comes back with it: gear's
  `device` (the gear list's device it came from, `dsl/SCHEMA-V1.md` §2) is kept there,
  so a rig read back from a pedal still knows it. Gear with a `device` is more than its
  records say, so `split` always writes a source for it.
- The demo pedal's source is about 9 KB as JSON and about 1.8 KB compressed.
  Today's config is about 2.5 KB, so the whole thing fits with lots of room.
- Compression happens only in the editor and the tools: `split` stores the
  source raw-deflated (format byte 1, `rules/source_pack.nim`: the pedal's own
  encoder, `deflate.nim`, built into the editor's JS too), about a fifth of its
  JSON, so a rig's whole document fits beside its settings (a rig with two
  Ampero IIs, a MiniLab and 34 controls: 6.8 KB of the 16, where plain it was
  19.4). The pedal never decompresses: it keeps the bytes and hands them back;
  `source_json` inflates them. (Plain JSON, format byte 0, is still read: the
  demo pedal's build, made at compile time, stores that.)

**Rules region** (0x1F8000, unchanged): the compiled program, a cache of
section 4. Format version 2 adds header slots 29–31:
- **Source hash** (two words): FNV-1a of section 4's bytes, so the pedal can
  tell whether the program belongs to the stored source.
- **Bridge mask:** which standard switches it reads or sets, for "Used by" and
  the warnings.

Format 6 adds a status block (slot 24) for the pedal's home screen: the page
memory and the pages' names, the groups marked `show` (a name and a "the rig
is in it" expression each), and every gear knob's name by channel and CC.
`split` compiles a program whenever the document has gear, so standard
controls get their knob names from it too. The encoder's `"turn": "page"` is
the System setting's encoder use "page"; it steps the program's page memory.

Format 7 gives each binding two code offsets (slots 8 and 9: what its gear's
`do_on` and `do_off` lower to, run however it's turned) and adds a start
hook (slot 25): the document's `start` steps, run once at power-on, after the
config and program load, and never on an upload. Start steps that only send
messages (`trigger`s of actions with no `release`) are system.json's
`boot_message` instead, which the pedal's Rig menu edits; `merge` reads it
back as those steps, on the channel's gear (`midi<n>`).

Format 12 stores what choosing each option of a list does once (header slot
3, the chosen block: a table of code offsets per enum memory), run by a
"choose" write (`OP_CHOOSE`, `OP_CHOOSE_STEP`) wherever the option is chosen,
instead of a copy at every step and group that picks it; quiet writes (the
gear reporting itself, power-on) run none of it. Steps that run
steps (chosen steps, a binding's on/off code) nest at most 8 deep and 256
times in one event. Older firmware refuses a format 12 program ("unsupported
version"), and the editor offers it the update (PEDAL-CONNECT.md).

Which controls the program drives is already in its controls table. At load
the pedal compares the hash with section 4, and checks that the program has a
control for every control the config marks advanced:
- If they agree, the advanced switches go to the program.
- If they don't (an interrupted upload, say), advanced switches are inert: no
  MIDI, LED off, and the event log says "rules out of date". Standard switches
  are unaffected.

Every combination of a stored program and a stored config therefore has safe
behavior. That's what makes it fine to write the two regions in two steps.

Format 15 drops the `persist` bits (a state record is 7 words)
and adds the resync steps (then slot 35): sends only, each toggle's, list's and
known knob's message as it stands, which the v1 lowering writes for the parts
a control uses. Not a toggle only momentaries turn, nor a knob only expression
pedals move (FIRMWARE-CHANGES 99), as the records' resync sends neither.

Format 16 drops v0.2's snapshots: their table, `OP_STORE` / `OP_RECALL`, and
their three header slots (the header is 33 words; the slots after them move
down). A v1 group's `store` was ordinary memories already (FIRMWARE-CHANGES 79).
Older firmware refuses a format 16 program ("unsupported version"), and the
editor offers it the update.

### What the pedal remembers

Where each rig was left: its memories (by id; what a Store in group step kept
in a group is memories too), knob values (by channel and CC), page, and its standard switches', encoder's and expression
pedals' values, across a power cycle (FIRMWARE-CHANGES 73). It's the pedal's
own, kept apart from the rig (0x1F2000, `live_store.nim`, keyed by the rig's
fingerprint): never in the document, the config, the program or a saved rig,
and never sent to the editor. A rig a pedal has never played, or one played
since a firmware update, starts from its `start` values. At power-on and when
the pedal loads a rig, the start steps run, then the rig's state is sent as it
stands, once.

## The bridge to standard switches

New DSL nodes, referring to a standard switch by its number:

| node | form | meaning |
|---|---|---|
| read | `{"switch": 1}` (`"prop": "on"`) | bool: the switch is on (lit) |
| read | `{"switch": 1, "prop": "value"}` | int: the value it last sent (cycle and step: the current value; toggle: 127 / 0) |
| set | `{"op": "set_switch", "switch": 1, "on": expr}` | puts the switch in that state as if it had been pressed: it sends its own MIDI and shows its own colors |
| set | `{"op": "set_switch", "switch": 1, "value": expr}` | for cycle and step switches; a toggle is on from 64 |
| event | `"on": {"switch": [{"match": 1, "do": [ … ]}]}` on a control (`match` left out: any), with `{"input": "switch"}` = which one changed and `{"input": "value"}` its value | react when a standard switch changes, whatever changed it |

- These go only by switch number and state, never by the switch's settings.
  Retuning switch 1 on the pedal (new CC, colors, even toggle → cycle) needs
  no recompile.
- Reactive `color` / `label` / `blink` expressions that read a standard switch
  are recomputed when it changes, the same as for states now.
- **Compile time:** the compiler can't know switch 1's mode, because the pedal
  can change it. `on` is meaningful for every mode; `set_switch` does nothing
  to a disabled or pad switch.
- **Timing:** a `set_switch` is applied by core0 after the handler that asked
  for it, so a read later in the same handler still sees the old state. The
  `switch` handlers then run for the change, including ones the program made.
- **On the pedal:** the program's bridge mask lets the pedal editor show "Used
  by SW3" on switch 1's settings. Changing switch 1 to disabled or pad warns
  first, naming the switches that use it.
- **In the runtime** (all on core0): the standard switches are the pedal's
  own section of the program ("The pedal's records, run as the program"). A
  `set_switch` runs that switch's code, there and then. Each pass, core0 hands
  every standard switch's state to the editor's section, which runs its
  `switch` handlers on a change (`Player.sync_bridge`). Four opcodes read and
  set the state.
- **Channels:** every message in a program has its own channel, settled
  when compiling (a v0.2 tree's `device.default_channel` fills in the ones it
  leaves out). The pedal has no default channel to look up.
- **Anything else set on the pedal** must also work without a new program.
  Where it can't (a program that doesn't fit the config, or no program at
  all), the advanced controls go inert and the hint line at the bottom of
  the main and settings screens ("Hold for setup", "Hold to go back") turns
  bright red: "Advanced: connect the editor". It stays until a program that
  fits arrives or the controls are made standard.

## Turning advanced off on the pedal

An advanced switch's settings screen shows its label (still editable), a note
that it's set up in the advanced editor, and "Make standard…". After the
confirmation:

- The switch becomes a default standard switch, keeping its label.
- The program's part for it is ignored from then on: the runtime has a
  per-control enable mask. The program isn't rewritten.
- Section 4 isn't touched, so the source hash still matches.
- If other advanced switches read or set its states, the prompt names them
  first. They keep running, but nothing drives those states any more.
- The pedal doesn't read the source for this (it's the editor's, and may be
  compressed). The compiler writes it into the program instead: per control,
  the controls that depend on it (they read or set states it sets, or read
  it directly) and the standard switches it reaches.

The next time the advanced editor reads the pedal, it sees the switch is
standard. It drops that control from the source and offers to repair anything
that referred to it.

## The pedal's records, run as the program

The pedal runs every control through the rules runtime, the standard ones too
(FIRMWARE-CHANGES 100). Its records (the config's switches, encoder, push and
jacks) are compiled on the pedal into a second section of the program
(`rules/standard.nim`, `compile_standard`), made again whenever the config
changes: the menus, an upload's config, a rig loaded. The editor's program
stays untouched in flash, and the pedal's section is kept in RAM (`std_bytes`)
beside it. The runtime reads the two as one (`Program.std`): its memories,
controls, inbound handlers, code and strings are numbered after the editor's.
It also has a page (the config's pages) and a switches block: per switch, its
control, its on expression, and the code that turns it on and off, which the
bridge's opcodes use (`OP_SW_ON`, `OP_SET_SW_ON`).

- **What runs a control:** the editor's section's control where the config
  marks it advanced (and the program fits), else the pedal's own
  (`Player.route`). Out of date, the editor's section is off (`editor_on`):
  its hooks, its MIDI handlers and its resync don't run. The pedal's own still
  do.
- **The same as before:** each record runs as the engine ran it.
  `tests/test_both_ways.nim` checks this against the compiler's own program for
  the same controls (`split`'s `all_program`), on the example rigs and on
  random records.
- **Kept state:** the pedal's memories have ids starting `~`, from what the
  control sends (`~sw3@p1:<sig>`, `~enc:<sig>`, `~page`). What's kept of a rig
  across a power cycle is the program's memories, both sections' (the live
  store's format 3). A control keeps its state only while it sends the same.
  A menu edit swaps the pedal's section in place (`Runtime.set_std`): the
  editor's carries on, and the new section's memories take the old one's
  values by id.

A switch that turns a toggle as a record does and also has more steps (a
message before it, When held, a double tap) is advanced. The pedal's menus
say "Set up in the editor" and offer "Make standard…", as for any other
advanced switch. (The owner, 2026-12-29: if the pedal can't show its steps,
it's an advanced switch. A read-only view of them would need a describer for
every kind of step.)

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

A continuous expression record has `min` and `max`, what heel and toe send
(either way round): the document's `range`, else its knob's own range, and
`curve` (`"logarithmic"` or `"exponential"`; left out, linear): the document's,
which the pedal applies to the jack's calibrated reading before `min` and `max`.
The record of an expression pedal the program runs (`"advanced": true`) keeps the
document's `curve` too: the program reads the position curved. The pedal's
menus edit a continuous one's (Curve, under Heel and Toe); `merge` writes it back. The
encoder's record moving a knob is `"turn": "midi"`: absolute with the
`range` (else the knob's) as its min and max and its `init` the knob's
`start` (the range's middle, rounding up, without one), or relative
(`"relative": true`). `merge` writes a `range` back only when it isn't the
knob's.

## Migration

- A config without section 4 or `advanced` flags loads as all standard,
  exactly as now.
- A rules program stored by today's branch (format 1, no hash) is treated as
  out of date and ignored. Only test pedals have one.

## Pages

Pages are the config's (`FIRMWARE-CHANGES.md` 68; before that they were the
program's alone, 16 and 19). The config holds the page list (each page's id
and name, at most 8 pages) and, for each switch that is its own on each page
(`paged`), a record per page: page 1's in `switches`, the others' in each
page's `switches`. A switch that isn't paged is the same on every page. Core0
has the current page; each page's switches keep their own on/off, and the
LEDs, labels and screen follow a page change. The home screen's status shows
the page's name.

- **Standard, per switch.** A paged switch is standard when its control on
  every page that has one is standard; a page without one gets a disabled
  record there. Otherwise the whole switch is advanced and runs in the
  program on every page. Only switches are paged: an encoder or expression
  pedal that differs by page is advanced. These are the pedal's pages; a
  controller has pages of its own (its gear's `pages`, in the program alone:
  CONTROLLERS.md, "Pages"), and there are none of the rig's. A footswitch a
  mirror copies on one page (CONTROLLERS.md, "Mirroring") is advanced.
- **Page switches without a program.** Three switch modes: Next page (round
  to the first), Previous page (round to the last) and Go to page N. In the
  document they're a switch whose press is `next` / `prev` / `pick` on
  `pedal.page` and nothing else. Next and Previous show one color (`light`: a
  palette number, `{color, level}`, or none: dark). Go to page is lit on its
  page and off elsewhere (`light`: `{"when": {"eq": [{"option": "pedal",
  "part": "page"}, id]}, "color", "level", "off"}`). The encoder's "page"
  use steps the config's pages and stops at the ends.
- **One page system.** When the rig also has a program (advanced controls,
  a page's `do` steps), the program's page memory follows the config's page by
  id: the pedal going to a page (a switch, the encoder, the editor's page tab)
  sets the program's page and runs that page's `do`; the program going to a
  page (a step) takes the pedal there. A page added on the pedal that the
  program doesn't know leaves the program where it was.
- **The document.** `split` writes the pages into controls.json (`"pages":
  [{"id", "name", "switches": [...]}]`), and a document whose pages are only
  ids and names, and whose controls are all standard, splits to the config
  alone: no source, no program. `merge` writes the pages back in the config's
  order with their names, adding what the source says of each (its `do`); a
  paged record becomes a control per page (none where it's disabled). A
  control on a page deleted on the pedal is dropped and listed.
- **The pedal's menus.** Setup > Rig > Pages lists the pages: open one to
  rename it (the keyboard), go to it, move it up or down, or delete it (with a
  question). Add page adds one; the first makes every standard switch its own
  on each page (the new page's switches start disabled). Controls edits the
  switches of the page the pedal is on (its title says which), and a switch
  has "Same on every page" (on: every page takes this page's record; off: each
  page starts with a copy). Deleting down to one page leaves a rig with no
  pages.
- **What's each page's own** (the owner's rule, 2026-12-30, ADVANCED-EDITOR.md):
  as a page is added, only what has a state of its own that software can't
  change is the same on every page, the expression pedals (and a controller's
  faders); the rest is each page's own: the footswitches, the encoder (but one
  doing the pedal's own job, the log, the brightness or the page), a
  controller's pads, knobs and encoder. The pedal's Add page makes its
  footswitches so; its encoder has no per-page record, so it stays the same on
  every page there, and the editor's encoder of each page is the program's.

## Tempo

One per rig (FIRMWARE-CHANGES 119, `tempo.nim`): the document's `tempo`, 40..300 BPM
(120 when left out), and its `clock_out`, the ports the pedal sends MIDI clock on
(`["usb", "din", "wireless"]`, any of them; none when left out). Both are the config's
(`system.json`'s `tempo`, `clock_usb`, `clock_din`, `clock_air`), so a rig brings them,
the rig's fingerprint covers them, and `merge` writes them back (`tempo` only when it
isn't 120).

- **The tempo playing** starts at the rig's and moves with a Tap tempo step, a step
  setting the Pedal's built-in knob `tempo` (`{"op": "knob", "gear": "pedal", "part":
  "tempo", "value": ...}`), and Setup > Rig > Tempo; a condition or a value reads it
  (`{"knob": "pedal", "part": "tempo"}`). It's the program's (the runtime's `~tempo`,
  kept with the rest of what the pedal remembers), so a rig comes back at the tempo it
  was left at. The menus' Tempo sets the rig's (the config's) and the one playing; a
  tap or a step only the one playing.
- **Tap tempo** (`{"op": "tap_tempo"}`): the average of the last 4 intervals between
  taps, rounded to a whole BPM; a gap of 2 s or more starts the count over. It can sit
  beside a gear's own tap (a `trigger` in the same press).
- **MIDI clock out**: while a port's is on, the pedal sends 0xF8 on it all the time,
  24 a quarter note, timed from core0 on the µs timer (the main loop wakes for each
  tick: an alarm on the RP2040, the wait cut short on the ESP32-S3). It never sends
  Start, Stop or Continue by itself: the Transport step does (`{"op": "transport",
  "message": "start" | "stop" | "continue"}`, every port; real-time messages have no
  channel, so not Send MIDI). On the STD10 DIN and wireless are one wire (the radio's
  UART): either sends on it.
- **A clock coming in** (any port) has the tempo while it runs (within 0.75 BPM it
  keeps the whole BPM it has): the one playing follows it, Tap tempo and steps setting
  it change nothing meanwhile (the taps are still counted), and when it stops (no tick
  for 500 ms) the last tempo stays. A Start heard starts the beat with it.
- **Thru** passes real-time messages as it passes the rest, but the clock itself on a
  port with clock out on: the pedal sends its own there, at the tempo it follows.
  Start, Stop and Continue pass, so what's downstream starts and stops with the master.
- **The beat's light:** a switch or pad whose press has a Tap tempo step blinks with
  the beat unless it says `"blink": false`; any control's light can (`"blink":
  "tempo"`). Lit, it flashes at its level for a quarter of the beat (150 ms at most),
  at the rig's off brightness between; off, it stays as it is. The pedal's pads (PADS.md)
  go by the same beat.

Standard records: a switch whose press is only Tap tempo, its light one color, is the
pedal's own **Tap tempo** switch (`"send_mode": "tap_tempo"`, `"tempo_light"`: it
blinks, true unless `blink` is false). A toggle, momentary, page or Tuner switch's
`"tempo_light": true` is its `"blink": "tempo"`. Setup on the pedal: Rig > Tempo
(the tempo, set with the encoder; "Following MIDI clock" while a clock runs; Clock
out: USB, DIN, wireless, only those the board has), and a switch's mode "tap tempo"
with "Blink with tempo" (on for a Tap tempo switch, off for the others).

## Exclusive groups

A switch can be in an exclusive group (`Switch.group`, 1..8; 0: none): turned
on (a press, or a program setting it through the bridge), it turns the others
in its group off first (then its own on goes: the gear never has two on), each
sending its off messages and its LED following, on
every page (a member on a page that isn't showing turns off there). Only
toggles and momentaries are in groups; a momentary turned off by its group
sends nothing more when it's let go. Gear reporting a member on (feedback)
doesn't turn the others off: the gear says what it is.

In the document it's an ordinary group (§3 of SCHEMA-V1.md) with `exclusive`:
its toggles go on one at a time, and its number (1..8) is the pedal's Group
(2026-12-29, the owner: "We shouldn't have special groups just for standard
switches"). A switch is in it when the toggle it turns is. A switch with states of
its own (no toggle: State is Internal) is in it too when it has two, one lit and one
not (`playable.entry_member`, the test Turn on / Turn off uses; 2027-01-01, the owner:
"Internal doesn't need to mean that external things can't control it"): its lit
state is on, its unlit one off. Turned on (a press, a step, a group applied: its lit
state chosen), the others that are on go off first; the radio turning it off chooses
its unlit state, its steps running and its light following, as a toggle turned off
sends its off and runs its own steps; a step or a group choosing its unlit state while
it's off does nothing, as a toggle turned off while off. Such a switch is always the
program's, so its group is too (below), and the group's other switches with it. When the pedal can
run every switch in it (a numbered group setting only toggles, named by no
step, each toggle turned by one standard switch), `split` gives those
switches' records its number, and `merge` puts what the records say back into
it (taking out what they no longer turn, making "Group n" for a number the
rig has none of, dropping a group emptied that way). Otherwise the group is
lowered into the program (`v1.turn`, `others_off`: turned on, a toggle turns
the group's others off; turned off, it sends only if it was on; a switch's own
two states the same, its lit state's steps turning the others off first), and its
switches with it: every switch a group the program runs sets as clicked (`sw3`)
is the program's (`document.in_a_group`), so it's in the group there. A footswitch in the group (as clicked, `pedal: {sw3: …}`) is the toggle it
turns, to `split` as to the program; `merge` puts each back as the group had it (the footswitch
or the toggle), one put in a group on the pedal as the footswitch. In the editor: a group's
**Radio group**, its numbers never shown. On the pedal: Controls > a switch > Group
(none, or a group by its name), and Setup > Rig > Groups: each group a switch is in, its
name to edit and its footswitches. A group the program runs has no records in it, so it's
not in Setup > Rig > Groups (its name still goes by number, and a standard switch put in its
number there joins it at `merge`, the program's from then on).

Each numbered group's name goes to the pedal too, run there or not (`SystemConfig.group_names`,
by number; one named "Group n" as none; the pedal's keyboard makes up to 12 characters), and comes back the same:
renamed on the pedal, `merge` gives the document's group the new name (cleared, "Group n").

## Work, roughly in order

Steps 1–5 are built (`v2/rules-runtime`); 6 is partly built. What's done:
the config model and storage, per-control routing, the hash check, the bridge,
`rules/document` (split and merge), SysEx v2, `rulesc split|merge`,
`icapn-upload read|send`, and in the web editor reading the pedal, uploading
by splitting against its config, the conflict check, simulated standard
switches and the Standard/Advanced lists, and on the pedal the advanced
control screen, "Make standard..." naming its dependents, "Used by SW3",
the question when a used switch is made disabled or a pad, the default
channel looked up at run time, and the red hint line. Still to do:

- In the advanced editor: the recognizers, per-control badges in the text,
  and compression.
- On the real pedal (2026-12-11, over USB, hands-free): INFO, READ of both
  targets, a byte-identical config round trip, a program's MIDI handler, the
  bridge setting a standard switch and hearing it change, and the default
  channel changed by config alone all work. Still to try by hand: the
  switches themselves, the new settings screens and prompts, the red hint
  line, and the web editor over WebMIDI.

1. Models and `config_io`: `label` (was `short`), `advanced`, section 4 passthrough,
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

## Settled

1. **Exclusive groups with an advanced member:** the program's, every switch in
   it too ("Exclusive groups" above; it was refused before 2026-12-29).
2. **The bridge's `value` for a toggle** is the CC value it last sent (e.g.
   127 / 0), so "send what switch 1 sends" is easy.
3. **A config upload applies at once,** not at the next boot. `SYSEX.md`
   changes with protocol version 2.
