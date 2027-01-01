# iCap'n document, v1

**Status:** 2026-12-14. Lowered to v0.2 by `src/icaptain/rules/v1.nim`
(`rulesc lower doc.json`; `rulesc doc.json` compiles a v1 document), and
gated against every verified model run (§11). `split` / `merge`
(`rules/document.nim`) and the examples (`dsl/examples/`) are v1; it replaces
`schema.md` (v0.2) once the editor moves over. No back-compat: documents are
v1 only. v0.2 trees live on as the reference engine's fixtures
(`dsl/engine/trees/`), and the model pipeline writes v0.2 and is re-expanded
(`dsl/v1/expand_v1.py`).

**Why change.** v0.2 describes MIDI and memories: `bindings`, hand-declared
`state`, radio, set and scenes groups, `scenes`, raw `send`s. The editor (see
`web/editor/app/`) describes the rig: gear, what each gear can do, and groups
that set gear. v1 makes the document say what the editor says, so that:

- everything the model writes opens in the editor;
- every number lives on the gear (switches, pedals, the encoder and groups
  name gear, never a CC);
- the pedal's memory of each gear (on or off, which option, a knob's value)
  comes from declaring the gear, not from a `state` entry kept in step by hand.

**What stays.** The rules language: event handlers (`press`, `release`,
`hold`, `doubletap`, `change`, `rotate`, `click`), ordered action lists, `if`,
timers, reactive `label` / `blink`, the
execution rules (v0.2 §5), and the no-loops guarantee. v1 changes what actions
and expressions refer to, not how they run.

**How we know it covers everything.** The 966 cases in `dsl/fm/cases` (on
`spike/fm-authoring`) are behavior specs that don't depend on the schema.
Every model run that passed its spec under v0.2, re-expanded as v1, lowered,
compiled and run on the pedal's rules runtime, still passes it (§11).

---

## 1. Document shape

**The format is closed.** Every object is checked against the keys its
place allows (`rules/keys.nim`, one table that the lowering and `split`, so
`rulesc` and the editor, both use): a key nothing reads is an error naming
where it is and, when an allowed key is close, which it could have meant
(`controls[0].light: no key \`colour\` in a light: did you mean \`color\`?`;
`the document: no key \`control\` in the document: did you mean
\`controls\`?`; a handler on the control: `controls[0]: \`press\` isn't a
key here: a control's steps for an event go under \`on\``). So is a list
given as an object (`controls[0].on.press: is a list of steps`), a step with
an `op` there isn't (`no step \`tggle\`: did you mean \`toggle\`?`) and a
color past the rig's palette (§5, "light"). A form that's gone says what does
it now. (Before 2026-12-18 unknown keys were ignored.)

```jsonc
{
  "icapn": 1,
  "name": "My rig",
  "gear":     { /* id -> gear: everything the pedal talks to (§2), and the Pedal's memories (§4) */ },
  "groups":   { /* id -> group: settings applied together (§3) */ },
  "pages":    [ /* {"id", "name"}: sets of switches the pedal steps through (§5a) */ ],
  "controls": [ /* switches, the encoder and its push, expression pedals (§5) */ ],
  "start":    [ /* actions run once when the pedal starts (§6) */ ],
  "touched":  [ /* actions run when anything on the pedal is touched (§6a) */ ],
  "power_changed": [ /* actions run when it goes onto or off power (§6a) */ ],
  "on_midi":  [ /* what the pedal does when it hears MIDI (§6a) */ ],
  "timers":   [ /* named timers with their own steps (§6a) */ ],
  "hold_ms":  1000, /* the rig's one hold time: "held" without a time of its own, `hold`, editing knobs (§5) */
  "tempo":    120,  /* the rig's tempo, 40..300 BPM (below) */
  "clock_out": [ "usb", "din", "wireless" ], /* the ports it sends MIDI clock on; none when left out */
  "display":  { "switches": true, "status": "always", "log_midi": "both", "off_level": 10 }, /* screen, lights */
  "palette":  [ "FF2B2B", ... ],  /* color n is entry n; none: the default */
  "editor":   { /* the editor's own notes; never lowered (§5a): `id`, the rig's own */ }
}
```

`display` is the pedal's own Display settings, carried in the document so a
rig brings its screen with it:
- `switches`: each switch's label in its color (on by default);
- `status`: `"always"` shows the page and the shown group the rig is in at
  rest; `"changes"` (the default) only shows the status while something
  changes; `"off"` never shows it, not even then. A knob moving shows for
  about 1.5 s, a page change for about 2 s;
- `log_midi`: which MIDI the log shows (`"both"`, the default, `"out"`,
  `"in"` or `"none"`, the pedal's own four);
- `off_level`: how bright a switch's color is when it's off, 0..100 percent (10 when
  left out), unless its light says otherwise (the pedal's Rig
  "Off brightness").

An upload writes them to `system.json` and `merge` reads them back.

`tempo` is the rig's tempo as it starts (40..300 BPM, 120 when left out), and
`clock_out` the ports the pedal sends MIDI clock on at it (`"usb"`, `"din"`,
`"wireless"`: 24 a quarter note, all the time; Start, Stop and Continue only from a
Transport step, §6). The tempo playing is the Pedal's `tempo` (§4): Tap tempo and steps
move it, a MIDI clock heard has it while it runs (UNIFIED-CONFIG.md, "Tempo"). Both go
to `system.json` and `merge` reads them back (`tempo` only when it isn't 120).

`palette` is the rig's: the lights are palette numbers, and pedals don't share
a palette, so a rig brings its own (palette.json's `colors`: each an "RRGGBB"
hue at full brightness; how bright is the light's). Without one, the rig uses
the default palette (1 red, 2 orange, 3 yellow, 4 green, 5 teal, 6 blue,
7 purple, 8 white), never whatever the pedal had. `merge` writes the pedal's palette into
the document unless it's the default. The pedal's own settings (brightness,
wireless, MIDI thru) aren't in the document, and neither is a jack's
calibration: it fits the expression pedal plugged in, so an upload keeps the
pedal's.

Gone: `device` (the name moves to `name`; there's no default channel, every
gear has its own), `bindings` (now `gear`), the old `groups` and `scenes` (now
`groups` and gear options), `param_edit` (now `edit_knobs`).

Ids are snake_case and unique across gear and groups; a part's id is unique
within its gear. Names are what
the editor shows; renaming never changes an id.

## 2. Gear

Anything the pedal sends MIDI to. What it can do decides how the editor draws
it; there are no gear kinds. Everything is optional except `channel` (the
pedal itself is gear too, the Pedal, with no channel: §4).

A gear's abilities are its **parts**, in five lists: `toggles` (on and off),
`lists` (one of several options), `knobs` (a number), `actions` (messages,
nothing remembered) and `pads` (Akai-style pads the computer colors,
PADS.md). A gear has any number of each; most have one toggle, or
one list. Every part has an `id`, unique within its gear across all five
lists, so `"part": "delay"` names one thing whatever its kind. A part's
`name` is what the editor shows; one toggle or one list goes by its gear's
name and needs none.

```jsonc
"helix": {
  "name": "Helix",
  "channel": 1,                      // 1..16; messages below use it unless they say otherwise
  "follows": false,                  // true: what the gear sends back updates the pedal's memory of it
  "toggles": [ { "id": "on", "cc": 23, "on": 127, "off": 0 },
               { "id": "delay", "name": "Delay", "cc": 24, "start": true } ],
  "lists":   [ { "id": "option", "send": "pc", "start": "tape",   // pc | {"cc": 50}: how an option is chosen
                 "options": [ { "id": "digital", "name": "Digital", "value": 0 },
                              { "id": "tape",    "name": "Tape",    "value": 1 } ] } ],
  "knobs":   [ { "id": "mix", "name": "Mix", "cc": 30, "min": 0, "max": 100, "start": 64 } ],
  "actions": [ { "id": "tap", "name": "Tap tempo",
                 "send": [ { "cc": 64, "value": 127 } ],
                 "release": [ { "cc": 64, "value": 0 } ] } ]
}
```

- **`toggles`**: turning one on sends `cc` = `on` (127 if left out), off
  sends `cc` = `off` (0). The pedal remembers whether it's on. It may also
  have steps of its own, run after the CC: `do_on` when it turns on,
  `do_off` when it turns off (`"do_on": [{"op": "turn", "gear": "thu",
  "part": "muff", "on": false}]`), however it's turned (a step, a group, an
  option's steps); not when the pedal only remembers it
  (the gear reporting its own change, power-on: then only its CC and its
  Send MIDI steps go out, with the rest of the rig's state). Messages of its own are
  Send MIDI steps there, on the gear's channel unless they say
  (`{"id": "on", "cc": 23, "do_on": [{"op": "send", "midi": [{"pc": 4}]}],
  "do_off": [{"op": "send", "midi": [{"pc": 5}]}]}`). Without a `cc` it
  sends only those (a looper's note on and off), or nothing at all. A
  gear's first toggle is `on` by convention (`<gear>.on`, as before parts).
  (`send_on` / `send_off`, its messages before 2026-12-17, are refused: the
  editor and a merge write them as Send MIDI steps first in `do_on` /
  `do_off`, `parts.upgrade`.)
- Gear has no `output`: everything goes everywhere the pedal sends (USB,
  and the radio to a Mate when it's on). An `output` key is refused (it was
  ignored until 2026-12-18).
- **`follows`**: the gear tells the pedal when it changes, and the pedal
  believes it. A toggle's CC with its `on` or `off` value (any other value is
  ignored), a list's PC or CC value, and a knob's CC, on the gear's channel
  (a knob's own, if it has one), set the pedal's memory of it, so its
  lights, groups and the status follow, without sending anything. Without
  `follows` the pedal remembers only what it sent. A gear that follows has
  at most one list chosen by program change (a PC can't say which list).
- **`lists`**: one of several, remembered. Choosing an option sends `value`
  as a program change or on the list's CC. Without a list `send`, each option
  sends its own messages (scenes on CCs of their own). Whatever chooses it (a
  step on any control, a rig event, a group) sends it, even when it's already
  the current option, as applying a group sends everything; what only sets
  the pedal's memory of it sends nothing: the gear reporting its own change
  (`follows`), `start` values, a `pick` with `"send": false`. (At power-on and when the pedal loads a rig, the rig's state is
  sent as it stands: each list's current option's messages, once.) A list on gear sends: a list the rig only remembers is
  the Pedal's (§4). An option may instead or also:
  - `send`: its own messages (a looper whose record and play are different
    CCs; a modeler that needs PC then CC);
  - `do`: steps of its own, **When chosen**, run after its messages whenever
    it's chosen (and never when it's only remembered): `{"id": "clean",
    "value": 2, "do": [{"op": "knob", "gear": "thu", "part": "mix", "value":
    30}]}`. The Pedal's lists' options have them too (§4). Amp blocks that
    are each switched on by their own CC become "one at a time" so: each
    option's steps turn its block on and the others' off (the editor's "turns
    on" column writes these steps);
  - `group`: a group it names, for "the group a list names" (§3).
- **Steps that run steps** (an option's `do`, a toggle's `do_on` /
  `do_off`, a page's `do`) can't loop: an option whose steps choose
  another whose steps choose the first again is refused, as is a toggle
  whose steps turn it on again, through any If's branch (a
  loop a condition happens to stop is still refused); a timer's or
  `after`'s steps run later on their own, so they're no loop. On the pedal a
  chain of steps running steps stops 8 deep, and after 256 in one event.
- **`knobs`**: a CC with a value in `min`..`max` (0..127 when left out; a
  knob with a CC stays inside 0..127). The pedal remembers the last value it
  sent or heard; until then it's unknown. A value written past the range is
  clamped to it.
- **Gear's parts send.** A list on gear has a `send` or options with
  messages, and a knob has a `cc`; either without is refused: what the rig
  only remembers is the Pedal's (§4: a list, a number). A toggle with no
  `cc` stays (the pedal's CC "disabled", a looper's notes): with no steps
  either, it's only remembered.
- **`actions`**: named messages with nothing remembered. `release` is sent when
  the control that did the action is let go (looper "record while held",
  note on/off).
- **`device`**: the gear list's device the gear came from (`"helix"`, the editor's library:
  db/SCHEMA.md), a word. The editor's (its panel's setup notes, Change…, Update to the list's
  map: ADVANCED-EDITOR.md, "Adding gear"); the pedal keeps it with the rig's source and
  ignores it. Refused on the Pedal, and when it isn't a word; one the list no longer has is
  fine.
- **`device_hash`**: beside `device`, a fingerprint of the list's map of that device when the
  gear was added, changed or last updated (`"3fa91c02"`, the editor's): Update to the list's
  map offers nothing till the list's map has changed since (every difference till then is the
  user's own). The pedal keeps it and ignores it, as `device`. Refused on the Pedal, without a
  `device`, and when it isn't a word.
- **`refresh`** (gear with pads): how often, in whole seconds, the pedal sends
  the lights of the pads it plays again until their controller answers its
  Device Inquiry (CONTROLLERS.md, "Finding the controller"): 0 (never) to 31, 2 when
  left out. Refused on gear without pads.
- **`pad_channel`** (gear with pads): the channel its pads send on, 1..16,
  when it isn't the gear's `channel` (a MiniLab 3's pads are on 10, its knobs
  and faders on 1: `{"channel": 1, "pad_channel": 10}`). Pressing a pad, a pad
  you play, and the pedal's own Pad record all go by it. Refused on gear
  without pads and on the Pedal.
- **`pages`** (a controller: CONTROLLERS.md, "Pages"): its own pages,
  `[{"id", "name", "do"?}]`, two or more (none: one page); its built-in
  `page` list is them. `do`: steps run when it goes to that page (a step, a
  group, the editor's tab; not when it starts on it), as the Pedal's pages'.
- **`pads`** (PADS.md): `{"id": "a1", "name": "A1", "note": 36, "do": [...]}`.
  Pressed (`press`), Note On `note` velocity 127 on the gear's pads' channel
  (`pad_channel`, else its channel); let go, Note Off. The computer colors it with a Note On on that note (any
  channel: the channel says solid, pulsing or blinking, the velocity the
  color in Akai's palette); the pedal remembers the last. `do`: its own
  steps, When its color changes (a color message that changes it; Send
  MIDI goes on the gear's channel). `{"pad": g, "part": p}` reads its color
  number (0..127, 0 dark) in a condition, and is a light showing its color.
  A switch whose one step presses a pad, its light that pad's, the pad read
  nowhere else and with no `do`, is the pedal's own Pad record; anything else
  is the program's (its memory `<gear>.<pad>`: the channel's behavior times
  128 plus the velocity). A pad can instead be a control the pedal plays
  (§5, "Pads you play"); then nothing presses it, reads its color or gives
  it `do`: the pedal lights it.
- **`dials`**, **`faders`** (CONTROLLERS.md): a controller's knobs and
  faders, `{"id": "k1", "name": "Knob 1", "cc": 74}`, each the CC it sends on
  the gear's channel. They move nothing until a control names one (§5,
  "Knobs and faders you turn"); no two on one channel and CC. Not on the
  Pedal.
- **`encoders`** (CONTROLLERS.md): a controller's encoders, `{"id": "enc",
  "name": "Encoder", "cc": 28, "push_cc": 118}`: its turn on `cc` (64 plus
  the clicks), its push on `push_cc` (optional; 127 pushed, 0 let go). As
  the dials: nothing till a control names one, no CC twice, not on the Pedal.
- **`controller`** (gear with pads, dials, faders or encoders): the messages it takes,
  `"akai"` (left out: Akai's pad color notes) or `"minilab3"` (an Arturia
  MiniLab 3 in DAW mode: its pads colored in RGB and its screen showing a
  knob's popup, over SysEx). Refused on other gear.
- **`encoding`** (gear with dials): how its knobs send a turn: `"absolute"`
  (left out: where the knob is, 0..127; the pedal takes the change, and the
  end sent again, as a MiniLab 3 does turned on past it, a step past it),
  `"relative"` (64 still, above up, below down) or `"twos_complement"` (1..63
  up, 127..65 down).
- **`start`**, per part: where the rig starts the first time a pedal plays
  it. A toggle's is `true` or `false` (off when left out), a list's an option
  id (the first when left out), a knob's a value in its range (unknown when
  left out; the encoder moving that knob starts there). After that the pedal
  remembers where each rig was left, across a power cycle (FIRMWARE-CHANGES
  73: kept on the pedal, never in the rig or the document). At power-on and
  when the pedal loads a rig, the document's `start` steps run, then the
  rig's state is sent as it stands: each toggle's on or off message, each
  list's current option's, each knob's value once it's known, with their Send
  MIDI steps (no other steps, and nothing for actions).

A message inside gear is `{"cc": n, "value": v}`, `{"pc": n}`,
`{"note": n, "velocity": v}` or `{"note_off": n}`; `"channel": c` overrides the
gear's channel for that one message.

Gear ids the pedal's own memories start with are taken: `doc`, `sw1`..`sw10`,
`exp1`, `exp2`, `enc`, `push`; `pedal` is the Pedal's (§4).

## 3. Groups

Settings applied together: what the editor calls a group and v0.2 called a
scene or snapshot.

```jsonc
"solo": {
  "name": "Solo",
  "show": true,
  "sets": {
    "amp":   { "option": "lead", "volume": 120 },
    "drive": { "on": true },
    "boost": { "on": true },
    "daw":   { "marker": true }
  }
}
```

- `sets` is by gear, then by part id: a toggle `true` or `false`, a list's
  option id, a knob's value, an action `true` (done). A group sets only what
  it lists; every other part is left alone.
- A group names controls too, as they were added: a footswitch or an expression
  pedal under `pedal` by its states list's id (`sw3`, `sw3_fx` on a page of its
  own; with states it is that list), a controller's pad, knob or fader under the
  controller by its part (`"lab": {"p3": true, "k1": 64}`). Each stands for what
  the control does (`playable.stands_for`): what it's the same as does; its
  states (a value is one of them); what its light follows (`true` sets that, as
  a press would when needed; `false` only when that's a toggle); the knobs it
  turns (a number in the first's range, the others following over theirs).
  Lowering sets that (`resolved_sets`); two entries coming to the same part
  with different values can't run, the error naming both.
- `exclusive`: its toggles go on one at a time: one turning on (however:
  a switch, a step, the group applied) turns the others that are on off,
  each sending what it sends for off, before its own on; turned off, one only sends if it's on
  (a momentary its group turned off sends nothing more when let go). A footswitch whose
  states turn no toggle is a member when it has two states, one lit and one not: its lit
  state is on, its unlit one off (chosen, its steps running; chosen while it's off, nothing). A
  number (1..8, one group each) is its Group on the pedal; `true`, one
  with none (all 8 taken). A numbered group setting only toggles, named by
  no step, light or state, each of its toggles turned by one switch the
  pedal runs, is the pedal's own: its switches' records' `group` (§9),
  no program; any other is the program's, and so its switches. (A switch's
  own `exclusive` is gone: 2026-12-29, the owner, "We shouldn't have special
  groups just for standard switches".)
- `show`: the group is a place (a song's verse, chorus, solo), so the pedal's
  status names it while the rig matches it. Groups that are shortcuts ("Drive
  stack") leave it out, since several can match at once. The editor turns it
  on for groups a switch's states apply.
- `{"op": "apply", "group": "solo"}` sends everything the group lists, even
  what the pedal thinks is already so (gear drifts: someone touched it, it
  missed a message), and runs listed actions. The cases' specs expect this of
  scenes and all-off, as v0.2 did.
- `{"op": "clear", "group": "solo"}` turns off the toggles the group turns on,
  and puts a footswitch's own two states (one lit, one not) it sets lit back to
  unlit when it's lit (that state's steps running, as a radio group turns it off:
  UNIFIED-CONFIG.md, "Exclusive groups"), and leaves the rest (v0.2's `clear_scene`).
- `{"op": "store", "group": "mine"}` makes what the parts the group lists are
  now what it sets (sending nothing): a user's scene, saved from the pedal.
  What `sets` says is where it starts; what's stored is kept with the rig's
  state on the pedal (across a power cycle, through an upload), until the
  group's `sets` change in the document, which starts it again from them.
  `apply` then sends what was stored, every kind (a list's option with its
  messages and steps, a knob's value; a knob stored before the pedal knew it
  is left alone), `clear` turns off the toggles it turns on as stored (and the two-state switches it has lit), and
  `{"group": id}` matches what was stored. Its actions are done as written.
  (It replaces v0.2's snapshots, 2026-12-18: a `store` with nothing more,
  `recall` and the document's `snapshots` are refused. It lowers to ordinary
  memories and `set`s; v0.2's own snapshots are gone from the tree, the
  program and the pedal too: program format 16, FIRMWARE-CHANGES 79.)
- Any of them can take **the group a list names** instead of a fixed one:
  `{"op": "apply", "group": {"option": "pedal", "part": "sw5"}}`. A list's
  options may each name a group (`"group": "orange"`); the step applies (or
  clears, or stores into) the one its current option names, and does nothing
  on an option that names none. Switch 5 picks a color, switch 10 applies the
  color's group and clears it again (§5, states).
- `{"group": "solo"}` as an expression is true while the rig matches the group
  (every listed toggle, option and knob is as the group says, or as stored;
  actions don't count). A group's switch is lit from that.

## 4. The Pedal: the pedal itself as gear

Gear `pedal`, the **Pedal**, is always there: it needn't be in `gear`, it has
no channel, `follows`, actions or messages, and nothing deletes it. Its parts
are named like any gear's (`{"gear": "pedal", "part": ...}`), and work
wherever gear's do: steps, conditions, lights, values and
groups.

**Built in** (never written in the document; their ids are the Pedal's):

| part | kind | what it is |
|---|---|---|
| `page` | list | the page the pedal is on, its options the document's `pages` (§5a); only with two pages or more |
| `brightness` | knob, 0..100 | the brightness the pedal shows, for now (§6a) |
| `battery` | knob, 0..100, read only | its battery's charge (100 with no battery) |
| `power` | toggle, read only | on power (USB), or a pedal with no battery |
| `has_battery` | toggle, read only | it has a battery |
| `tuner` | toggle | its tuner is up: its own screen, fed the pitch over MIDI (`TUNER.md`) |
| `tempo` | knob, 40..300 | the tempo playing, in BPM: the rig's `tempo` as it starts (§1), then Tap tempo's and steps', a MIDI clock heard's while it runs; kept with the rig's state |

Steps and groups set the page (`pick`, and `next` / `prev`, which wrap), the
brightness and the tempo (`knob`; the tempo too by `tap_tempo`, §6) and the tuner (`turn`, `toggle`: on opens its screen, off
closes it); nothing sets the read-only ones: a step or a group that tries is
refused. The tuner is on however it opened (a step, a Tuner switch, Setup >
Tuner) until it closes (leaving its screen closes it too), and a condition or
a light reads it. A switch whose only step toggles it, lit while it's up or in
one color, is standard: the pedal's own Tuner switch (`UNIFIED-CONFIG.md`).

**The tuner's own steps** are the one thing about a built-in part the document
writes: under its id on the Pedal, with a toggle's keys for When it turns on /
off (§2), `do_on` as it opens and `do_off` as it closes.

```jsonc
"pedal": { "tuner": { "do_on":  [ { "op": "send", "channel": 1, "midi": [ { "cc": 7, "value": 0 } ] } ],
                      "do_off": [ { "op": "send", "channel": 1, "midi": [ { "cc": 7, "value": 100 } ] } ] } }
```

They run once each time it opens or closes, however it does: a step (in that
step's place, as a toggle's own steps run in the step that turns it), a Tuner
switch, a click or the hold leaving its screen, Setup > Tuner, an editor. A
step that leaves it as it was (opening it while it's up) runs neither, and
nothing runs for how it is when the pedal starts or a rig arrives. So a mute
put on as it opens comes off as it closes, whatever closes it. Steps that open
or close it again in a loop (`do_off` opening it) are refused as a toggle's
are; `do_on` closing it runs both, once each. Only the Pedal has a `tuner`.

**Memories**: logic the rig can't hold (a mode selector, which song you're
on, a modifier flag, a counter) goes on the Pedal as parts of its own:
toggles (yes or no), lists (one of a list) and knobs (a number). They send
nothing, and are never standard (`split` leaves a control using one to the
program: the pedal's own records need a channel). Their ids can't be the
built-in ones', nor a control's states' (below). Memories about one gear can
instead be parts with no message on that gear (§2); the Pedal holds what
belongs to the whole rig.

**A control's states** are the Pedal's lists too (§5): `sw5` for switch 5's
(`exp1`, `push`; `sw5_<page>` for a switch on a page of its own), named by
the switch's label, else "Switch 5". They're written on the control, not
here; the Pedal's own parts can't take those ids.

```jsonc
"pedal": { "lists": [ { "id": "song", "name": "Song", "start": "verse",
                        "options": [ { "id": "intro", "name": "Intro" }, { "id": "verse", "name": "Verse" } ] } ],
           "toggles": [ { "id": "solo", "name": "Solo" } ],
           "knobs": [ { "id": "step", "name": "Step", "min": 0, "max": 9 } ] }
```

A number (the Pedal's knob) may range over
-32767..32767 and starts at its `start`, else its `min`; it can't be on a
relative encoder or among a switch's `edit_knobs`. Setting a list from
another list's value (a gear's option, the page) goes by the option's id;
one the list doesn't have is ignored.

Every other gear has a channel. The pedal is gear (rather than special
forms for its page, brightness and power, and a separate kind of gear for
memories) so a document has one way to name a value, `{gear, part}`, and one
way to set or read it, and the editor one way to pick it. The pipeline's
`expand()` puts memories it needs on the Pedal (§9).

## 5. Controls

Each control has `kind` and `index`; its id is implicit (`sw1`..`sw10`,
`exp1`, `exp2`, `enc`, `push`) unless it sets `id`. Controls have no names:
a switch is "Footswitch 1", the jacks and the encoder are what they are. Gear
has the names (the pedal says "Reverb on").

```jsonc
{ "kind": "switch", "index": 1, "label": "DRV",
  "on": { "press": [ { "op": "toggle", "gear": "drive", "part": "on" } ] },
  "light": { "when": { "on": "drive", "part": "on" }, "color": 2 } }
```

- **`states`**: the control is a list of its own on the Pedal (§4),
  `pedal.sw5` (`exp1`, `push`; one per page for a switch on a page of its own:
  `sw5_<page>`), named by its label, else "Switch 5". Each state is an
  option: `{"id": "ts", "name": "TS", "color": 4, "level": 40, "dim": true,
  "do": [steps], "group": "solo"}`: its color while it's the current one
  (`level`%, or `dim`, the rig's off brightness; no color: dark), its When
  chosen steps, and a group it names. The switch's press steps through them
  as any list's: `{"op": "next", "gear": "pedal", "part": "sw5"}` (round to
  the first); momentary, `press` picks the second and `release` the first.
  Anything can read and set it as it does any list (If, a
  light, a group, another switch's steps), and a state's steps run however
  it's chosen. **`start`** (on the control, a state's id; 2026-12-17) is
  where it starts at power-on, shown in its color without running its
  steps; left out: the one state shown off (dark, `dim`, or below full
  brightness), else the first; two states that turn a toggle off and on
  (in either order) start where the toggle starts: in the state that turns
  it on if it starts on, else the other, whichever is dimmer. (A cycle through groups, converted to
  states, starts on its last state, so its first press applies its first
  group.) Only a switch starting on its first state is the pedal's own
  record. A switch with states and
  no `light` is lit in its current state's color.

  **State** (2026-12-31: where a control's states come from, the editor's first setting on
  a switch, pad, jack used as a switch and the encoder's press; ADVANCED-EDITOR.md, "State").
  The shapes say it; **`state_from`** (on the control: "none", "internal", "follows";
  the editor writes it) keeps it so whatever else changes: "internal" never follows (states
  shaped as following are its own), "none" and "internal" without states never read as a plain
  toggle switch; left out, the shapes alone. Two states whose first steps turn one toggle off and
  on (Off then On or On then Off: which is which is read from each `turn`; steps of their own
  may follow) follow the toggle (`following_toggle`); two or more whose first steps each pick a
  different option of one list (a gear's, a Pedal list, another control's states) follow the
  list (`following_list`). Following, they move with it however it's changed (a step, a group,
  another switch, the gear reporting it), quietly (the pedal sets the state, sending nothing and
  running nothing), so the light shows the gear; a state's steps after its first run only when
  a press on this control moves to it; with **`every_change`** (on the control, `true`;
  2026-12-31: the editor's "Runs on every change") whenever the source changes however it's
  changed (a step, a group, another switch, a press here), after the source's own steps, though
  not when the gear reports it or at power-on. The steps stay the states' own. With just that one `turn` in each state it's the toggle switch
  (`toggle_states`), the pedal's own record when it starts on its first state.

  ```jsonc
  { "kind": "switch", "index": 3, "label": "DRV",
    "states": [ { "id": "ts", "name": "TS", "color": 4, "dim": true,
                  "do": [ { "op": "turn", "gear": "thu", "part": "ts", "on": true },
                          { "op": "turn", "gear": "thu", "part": "muff", "on": false } ] },
                { "id": "muff", "name": "Muff", "color": 7,
                  "do": [ { "op": "turn", "gear": "thu", "part": "muff", "on": true },
                          { "op": "turn", "gear": "thu", "part": "ts", "on": false } ] } ],
    "on": { "press": [ { "op": "next", "gear": "pedal", "part": "sw3" } ] } }
  ```
- **`label`** (switches): what the home screen shows under the switch, a
  string or a reactive expression (`{"cond": ...}`). How much fits is the
  pedal's (`display.label_chars` in its board descriptor: 4 on the STD10), not
  the document's. Without one the pedal shows the switch's number.
- **`on`**: event handlers, as v0.2: switch `press`, `release` (let go),
  `hold` (v0.2's, at the rig's `hold_ms`; a switch with
  knobs to edit can't have one, since holding it edits them: pick one), `doubletap` (its
  `press` waits 0.3 s for a second tap), and `held`; encoder `rotate` (turning), `press` (its push) and `release`
  (`hold` on the push always opens the pedal's setup (or, while a switch's knobs are
  being edited, ends that), so a press is known
  when the push is let go, and its `release` follows at once); expression
  `change`, and `press` / `release` when a switch is plugged into the jack.
- **`held`** (switches): `[{"ms": 2000, "do": [...]}, {"do": [...]}]`, each
  run once the switch has been held that long (without `ms`: the rig's
  `hold_ms`, 1 s when left out). Letting go first, it doesn't run. A
  switch's steps can ask `{"held": ms}` (`true`: the rig's hold time): true
  once it has been held at least that long, so `release` can tell a hold
  from a tap. Both are timers the press starts and letting go stops
  (`<id>.held.<n>`), separate from editing knobs. Held counts from the
  switch going down, with a `doubletap` too (its press waits 0.3 s; its
  held timers are that much shorter); held steps can't come before the
  press, so a time under 0.3 s on such a switch comes with it.
- **`light`** (switches): the editor's form of a reactive color.
  - `{"when": expr, "color": n, "level": l, "off": u}`: lit while `expr` is
    true, in palette color `n` at `l`% (100 when left out). Off, `u` is
    `"off"` (dark), or `{"color": m, "level": k}` (either left out: the
    lit color, the rig's `display.off_level`); without `off`, the same color
    at the rig's off brightness. `"elif": [{"when": expr, "color": n, "level": l}, ...]`:
    else, the first of these whose `expr` is true, in its color; off only when none is
    (the editor's If… / Else if / Otherwise).
  - `{"while": "down", "color": n, ...}`: the same, lit while pressed.
  - `{"by": {"option": "looper", "part": "mode"}, "colors": {"recording": s, ...}, "labels": {...}, "else": s}`:
    one color (and label) per option of a gear's list (the Pedal's too: its page). An option's color can
    instead be `{"when": expr, "color": n, ...}`: lit while `expr` holds
    (switch 10 of `examples/loop-modes.json`: lit while the current mode's
    set is on). Options it doesn't list are `else` (dark when left out).
  - `s`: always that color.
  - `{"pad": g, "part": p}`: the color the computer last gave pad `p`
    (pulsing or blinking as it said; dark till then), at the pedal's
    brightness, not the rig's off one (PADS.md). A `by` light's option can
    be one too.

  A color `s` on its own is a palette number (at full brightness),
  `"off"`, or `{"color": n, "level": l}`. A palette number is one of the
  rig's palette's, 1 to its size (the default's 8; a palette holds up to
  126), 0 none; one past it is refused, wherever a color goes (a light, a
  state, a knob to edit, a `light` step). Without a light the switch is dark.
  A switch has no `color` of its own (v0.2's reactive form, gone
  2026-12-18: its light is `light`); the reactive `label` and `blink` stay.
  `"blink": "tempo"`: lit, it flashes with the rig's beat (a quarter of the beat, 150 ms
  at most, at its level; the rig's off brightness between); off, it's as it is. A switch
  or pad whose press has a Tap tempo step has it unless `"blink": false`.
- **Encoder**: `"turn"` is one of
  - `"midi"` with `"knob": {"gear": g, "part": k}` and an optional
    `"range": [min, max]` inside the knob's own (the knob's when left out):
    each detent moves the knob one step, clamped, from its last value (the
    knob's `start`, else the middle of the range rounding up, while unknown).
    With `"relative": true` each turn is sent as a relative CC instead (1 up,
    127 down; two's complement), from wherever the gear's knob is: no range,
    the pedal remembers nothing, and the Pedal's numbers can't be turned so
    (nor its brightness: that's the encoder's own `"brightness"`);
  - `"page"`: the next or previous page, stopping at the ends;
  - `"scroll"` (the MIDI log) or `"brightness"`: the pedal's own uses.

  Or no `turn` and a `rotate` handler of its own.
- **Expression pedal**: `change` with `{"input": "position"}`, 0 (heel) to
  127 (toe). `"range": [heel, toe]` (either way round, inside the knob's)
  scales the position to it wherever `change` reads it; without one, a
  `knob` step set from the position sweeps that knob's own range. Several `knob` steps move several knobs.
  `"curve"`: `"linear"` (left out), `"logarithmic"` (most of the change near the heel: half
  way reads 95) or `"exponential"` (most near the toe: half way reads 32), the pedal's travel
  shaped before the position is read (after its calibration, before the `range`): the pedal
  applies it to the jack, whoever runs the control (its record's `curve`). As a
  **switch** (a footswitch plugged into the jack), it has `press` (and
  `release`, momentary) instead; that sets the pedal's exp mode to toggle or
  momentary.
- **`edit_knobs`** on a switch: `[{"gear": "delay", "part": "mix"}, ...]`, up
  to 7 (gear's knobs, not the Pedal's numbers): holding the switch for the rig's `hold_ms` edits those knobs (v0.2 `params`); without it, holding edits none. Two switches
  then step the selected knob down and up, and with two or more knobs one
  switch each picks one; tapping the held switch, a minute without input,
  or the pedal going to another page finishes. An entry's `label` is what its knob's switch says meanwhile
  (`{"gear": "muff", "part": "level", "label": "LVL"}`); without one it's
  the knob's name less the words every one of the switch's knobs starts or
  ends with (`knob_shorts`); the screen's panel says the knob's whole name.
  An entry's `switch` (1-based) is the footswitch that picks it, and the
  switch's `edit_arrows` (`[down, up]`, 1-based) the arrows'; what isn't
  given, or isn't on the board, the board's places fill (`arranged`). An
  entry's `color` (a palette number) is its switch's color meanwhile,
  else the one its place gets (`knob_rgb`: orange, teal, magenta, ...). Which switches is the board's (FIRMWARE-CHANGES 32,
  `rules/knob_edit.nim`); the encoder edits too (a turn steps, a click picks
  the next knob), and alone on a board without two free switches at a row's
  end.

### Pads you play

A controller's pad (gear's `pads`, §2) as a control (CONTROLLERS.md, "Pads you play";
program format 17): the controller sends its notes to the pedal (through the
computer), and the pedal plays it as it plays a footswitch, and lights it.

```jsonc
{ "kind": "pad", "gear": "mpk", "part": "a1", "label": "REC",
  "on": { "press": [ { "op": "toggle", "gear": "daw", "part": "rec" } ],
          "hold": [ ... ], "release": [ ... ], "doubletap": [ ... ] },
  "light": { "when": { "on": "daw", "part": "rec" }, "color": 1 } }
```

- **`gear`**, **`part`**: the pad (no `index`). One control a pad; the
  Pedal has none.
- Pressed: a Note On (velocity above 0) on the pad's `note` and its gear's
  pads' channel (`pad_channel`, else the gear's); let go: a Note Off or velocity 0. Those notes are the pad's: no
  `on_midi` hears them. The pad's `note` is whatever the controller sends (an
  MPK's modes differ). A Note On that is exactly one of the pedal's own color
  messages, sent in the last second, is its echo (a host routing the pedal's
  output back in): ignored. `press`, `release`, `held`, `doubletap` and `hold` as
  a switch's, with the rig's hold time; no `edit_knobs`, `exclusive` or
  `page` (a pad is on every page).
- **`states`** as a switch's: the Pedal's list `pad_<gear>_<pad>`
  (`pedal.pad_mpk_a1`), named by its label, else "Pad A1".
- **`light`** as a switch's (a pad's color too, which passes through as the
  computer sent it). The pedal sends it as Akai's color message (PADS.md).
- **`label`**: the editor's name for it, a word (a pad has no screen); not
  in the program.
- Always advanced (the program's): the pedal's own records have no pads.
- That pad can't be pressed (`press`), read (`{"pad": ...}`) or given `do`:
  the pedal lights it, the computer doesn't.
- A MiniLab 3's (`"controller": "minilab3"`): lit in RGB, the color itself,
  lit at 100% and off at the rig's off brightness (blinking shows solid).

### Knobs and faders you turn

A controller's knob (gear's `dials`, §2), fader (`faders`) or encoder
(`encoders`) turning the rig's gear knobs as an expression pedal does
(CONTROLLERS.md, "Knobs and faders you turn"; program format 19):

```jsonc
{ "kind": "dial",  "gear": "lab", "part": "k1", "range": [0, 100],
  "on": { "change": [ { "op": "knob", "gear": "muff", "part": "level", "value": { "input": "position" } },
                      { "op": "knob", "gear": "muff", "part": "tone",  "value": { "input": "position" } } ] } }
{ "kind": "fader",   "gear": "lab", "part": "f1",  "on": { "change": [ ... ] } }
{ "kind": "encoder", "gear": "lab", "part": "enc", "on": { "change": [ ... ] } }
```

- **`gear`**, **`part`**: the controller's knob, fader or encoder (an
  `encoder` control naming `gear` is the controller's, not the pedal's).
  One control each; no `label`, `page`, `light`, or any `on` but `change`.
- **`on.change`**: the knobs it turns, each a `knob` step to the `position`
  (a gear knob with a CC: not the Pedal's numbers), as an expression
  pedal's. It keeps a position, 0..127, its turns move: each knob goes to it
  over its range; the first leads (changed elsewhere, the position goes to
  where it is). **`range`** `[lo, hi]`: the knobs' range instead, inside
  each one's own.
- Its CC on its gear's channel turns it (as the gear's `encoding` says:
  absolute, the change from the last, an end sent again a step past it; a
  fader sends where it is, and picks the position up only when it gets to
  it; an encoder sends 64 plus the clicks, its push nothing). The knobs move
  as the pedal's knob editing moves them: their CCs to the gear, their
  values the knobs' (`<gear>.<knob>`), whoever changed them. Those CCs are
  the controller's: no `on_midi` hears them.
- On a MiniLab 3, turned there: a popup on its screen (the first knob, its
  value), and the pedal shows the knob for 2 s (Status on change or always);
  changed from anywhere else: its screen's text for 2 s, then the rig's name
  and page.
- `knob` (`{"gear", "part"}`, before format 19) is gone: the check says so.
- Always advanced; its id `dial_<gear>_<part>`.

### The same as one of the pedal's controls

A controller's pad, knob, fader or encoder can be the same as one of the
pedal's controls (CONTROLLERS.md, "The same as"; program format 19):
touched, that control is touched, below the rig (its steps and holds, knob
editing, the Setup menus, pages, the encoder's use).

```jsonc
{ "kind": "pad",     "gear": "lab", "part": "p1",  "same_as": { "kind": "switch", "index": 1 } }
{ "kind": "encoder", "gear": "lab", "part": "enc", "same_as": { "kind": "encoder" } }
{ "kind": "dial",    "gear": "lab", "part": "k8",  "same_as": { "kind": "expression", "index": 1 } }
{ "kind": "fader",   "gear": "lab", "part": "f1",  "same_as": { "kind": "expression", "index": 2 } }
```

- **`same_as`** names a control as a control is named: `{"kind": "switch",
  "index"}`, `{"kind": "expression", "index"}`, `{"kind": "encoder"}`.
- One shape: a pad with a footswitch, or with a jack set up as a switch
  (`press`, `release` or states, no `change`); a knob or fader with a jack
  that's rocked; the controller's encoder with the pedal's. One level (what
  it names isn't itself the same as something); several may name one.
  Anything else is refused.
- Nothing of its own: no `on`, `states`, `light`, `blink`, `start`,
  `edit_knobs`, `edit_arrows`, `exclusive`, `page`, `range`, `curve` (a pad's `label`
  stays, the editor's name for it).
- A pad shows what it's the same as: the footswitch's LED, menus and knob
  editing included. A knob moves the jack's position by its turn, a fader
  picks it up and sets it; the jack moved itself sets it (the last wins).
- **A footswitch the same as a pad** the rig plays (`{"kind": "switch",
  "index": 6, "same_as": {"kind": "pad", "gear": "lab", "part": "p5"}}`):
  pressed, the pad's steps; its LED the pad's light; its `label` its own,
  else the pad's, else the pad's name; its `page` as any footswitch's; in
  the menus and knob editing the pedal's own roles.
- Always advanced.

**Standard or advanced** isn't written down. `split` (UNIFIED-CONFIG.md) makes
a control standard when it fits the pedal's own settings, and advanced
otherwise:

| control | standard when |
|---|---|
| switch, toggle | two `states` turning a gear's toggle that starts off off and on, in that order (nothing else in them; written On then Off they're the program's, since a record has no order and reads back Off, On), `press` the `next` of them, no `light` (the states' colors: the second's lit, the first's off; none: then the gear can't `follow`), nothing else naming the states, and the label a plain string (or none). Also the older form: `press` one `toggle` of it with a light following it |
| switch, momentary | those two states, `press` picking the second and `release` the first (or the older form: `press` turning the toggle on, `release` off) |
| switch, disabled | no handlers and no light |
| expression | `change` moves one knob with the position (over any `range`), or a switch (two states, no colors, as a switch's) toggling or holding a toggle that is a CC sending 127 / 0 and nothing else |
| encoder | `turn` is `scroll`, `brightness` or `page`, or `midi` moving one knob (absolute or relative); its push does nothing, or toggles or holds gear as an expression pedal's switch does |
| switch, next / previous page | `press` only `next` / `prev` on `pedal.page`; `light` none, a palette number, or `{color, level}` (one color always) |
| switch, go to page | `press` only `pick` of a page on `pedal.page`; `light` as above, or `{"when": {"eq": [{"option": "pedal", "part": "page"}, that page]}, color, level, off}` (lit on its page) |
| a switch on a page of its own | its control on each page that has one is standard (a page without one: disabled there); else the switch is advanced on every page |
| a switch turning a toggle of a group with `exclusive` | standard as a toggle or momentary above when the group is the pedal's own (§3: numbered, only toggles, every one turned by a standard switch): its record's `group`; else advanced, the group lowered into the program |
| a switch a group the program runs sets as clicked (`pedal.sw3`; a radio group with a switch's own states in it, say) | advanced: the group sets it, or turns it off one at a time, in the program |
| an encoder or expression pedal on a page, on the Pedal, a pad, anything else | advanced |

Standard is decided per part: two switches toggling two toggles of one gear
are both standard.

What the pedal's menus set, in the document's terms:

| on the pedal | in the document |
|---|---|
| a switch's CC channel and CC | its gear's `channel` and its toggle's `cc`; CC "disabled" is a toggle with no `cc` |
| a switch's on and off values | its toggle's `on` and `off` |
| a switch's extra (custom) messages | Send MIDI steps, all its toggle's `do_on` / `do_off` holds (a step per run of messages on one channel; the gear's needn't say). Anything more there (another step, an If) and the switch is the program's |
| feedback auto | the switch's states with colors |
| feedback MIDI | that, and the gear `follows` |
| feedback off | states with no colors |
| a switch's color, lit and off | the second state's `color` and `level`; the first's (`dim`: the rig's; none: off) |
| Rig's "Off brightness" | `display.off_level` |
| the push's or an expression switch's feedback | its gear `follows` (MIDI) or not (off) |
| the encoder's feedback | its knob's gear `follows` |
| the push (an expression switch) momentary / toggle | two states, `press` picking the second and `release` the first / `press` stepping through them |
| the encoder's mode absolute / relative | `turn: "midi"`, with `"relative": true` for relative |
| the encoder's min, max and start | its `range` (left out when it's the knob's), and its knob's `start` (left out at the range's middle) |
| an expression pedal's heel and toe | its `range` (left out when it's the knob's) |
| an expression pedal's curve | its `curve` (left out when linear) |
| a switch's Group | the group with that `exclusive` number holding the switch (`sw3`, its first state) or the toggle it turns (`false`), as it had it; made ("Group n") when the rig has none; one emptied goes |
| Rig's boot message | `start` steps: a `trigger` of an action sending it, on the channel's gear (`midi<n>`, made if needed) |

A standard control's gear must not appear anywhere else in the document (another
control, a group, a light, an option's steps; a part counts on its own): the pedal runs a standard
control by itself, and the program would never hear about it. So one switch
toggling the drive is standard; add a group that sets the drive and that switch
becomes advanced. (A knob counts on its own: the encoder and an expression
pedal moving different knobs of one gear are both standard.) What the pedal
has and the document can't say yet rides along in `"pedal": {...}` on the
control: a switch in pad mode (FIRMWARE-CHANGES.md 30). What the document
leaves out because it does nothing (a
disabled switch's or push's CC, a switch's color with no light, a switch's
CC when it's turned off) stays as the pedal has it. The pedal's records have
no names: a switch's `label` is its record's `label`.

`merge` turns standard records back into controls (a switch, the push and an
expression switch as two states, Off and On, as above): a switch's channel and
on/off (CC, values, messages) find the toggle with them on gear with that
`follows` (or make gear with one toggle, `on`, named after the switch's
label, else "CC n"), and the record's
`label` is the switch's; an expression pedal's or the encoder's find the knob
(or add it to gear `midi<n>` for that channel).

## 5a. Pages

```jsonc
"pages": [ { "id": "main", "name": "Main" }, { "id": "fx", "name": "Effects" } ],
"controls": [
  { "kind": "switch", "index": 1, "page": "main", "on": { "press": [ { "op": "toggle", "gear": "drive" } ] } },
  { "kind": "switch", "index": 1, "page": "fx",   "on": { "press": [ { "op": "toggle", "gear": "delay" } ] } },
  { "kind": "switch", "index": 10, "on": { "press": [ { "op": "next", "gear": "pedal", "part": "page" } ] }, "light": 8 }
]
```

- A slot (switch 1, the encoder, exp 1) is either one control with no `page`,
  the same on every page, or one control per page that has it (a page
  without one leaves the slot dark and inert there).
- The pedal starts on the first page. The page is the Pedal's list `page`
  (§4): `pick` goes to one, `next` / `prev` step through them (wrapping);
  the encoder's `"turn": "page"` steps and stops at the ends (the pedal's
  own encoder use, so the encoder stays standard).
- A page's `do` steps run when the pedal goes to it: a step, the encoder,
  a group setting the page, the editor's page tab (not the pedal starting
  on it, nor a step picking it with `"send": false`). They're its option's
  When chosen steps.
  `{"eq": [{"option": "pedal", "part": "page"}, id]}` is true on that page.
  The pedal's status shows the page by its `name`, else its id.
- A press that changes the page still gets its own `release` (a `trigger`'s
  release goes out, whatever page is showing by then).
- With fewer than two pages the Pedal has no `page` (a step or a read naming
  it is refused) and `page` on a control is ignored.
- Pages don't change MIDI or gear; they only change what the controls do.
  The pages are the pedal's own (UNIFIED-CONFIG.md, "Pages"): at most 8, and
  a switch whose control on every page is standard is the pedal's on each
  (§5's table), so a rig of standard switches on pages needs no program. An
  encoder or expression pedal on a page of its own is advanced. Each page's
  switches keep their own on/off while another page shows.
- Pages added, renamed, moved or deleted on the pedal come back in `merge`
  in its order; a page's `do` steps come from the source by its id.
- Making a switch the same on every page drops the pages' own controls for
  that slot; the editor keeps them in `"editor": {"kept": [controls]}` so
  turning it back restores them. Nothing else reads `editor`.

## 6. Actions

v0.2's actions, with the MIDI and scene ones replaced by gear ones.

| op | form | meaning |
|---|---|---|
| `turn` | `{"op":"turn","gear":g,"part":t,"on":expr}` | a toggle on or off (sends it; the Pedal's: yes or no) |
| `toggle` | `{"op":"toggle","gear":g,"part":t}` | a toggle flips |
| `pick` | `{"op":"pick","gear":g,"part":l,"option":expr}` | choose a list's option (sends it, then its steps; the Pedal's `page`: go to that page). The option may come from a value: another list's (`{"option": g2, "part": l2}`, the page's too). `"send": false`: the pedal only remembers it (a reset that mustn't reach the rig, or gear that changed by itself) |
| `next` / `prev` | `{"op":"next","gear":g,"part":l}` | the list's next / previous option, wrapping (the Pedal's `page`: the next or previous page) |
| `knob` | `{"op":"knob","gear":g,"part":k,"value":expr}` | set a knob (sends it; the Pedal's number: remembered; its `brightness`: shown, for now, §6a; its `tempo`: the tempo playing, §4), clamped to its range. The value from anything: a number, `{"knob": g, "part": k}` (`{"knob": "pedal", "part": "battery"}` too), `{"input": "number"}`, `{"scale": [x, lo, hi]}`, `{"add": [{"knob": g, "part": k}, 1]}` to step |
| `sweep` | `{"op":"sweep","gear":g,"part":k,"to":expr,"ms":n,"back":true}` | **Sweep**: a gear's knob (one with a CC; not a number or the Pedal's) from where it is to `to` (clamped to its range) over `ms` (1..30000), sending its CC as the value changes, every 10 ms at most; `"back": true` (left out: false) then back to where it started over as long. A sweep of the knob starting again starts from where it's got to; anything else setting the knob (its expression pedal moved, a `knob` step, a group) stops it there |
| `trigger` | `{"op":"trigger","gear":g,"part":a}` | an action's `send`; its `release` when the control is let go (only if this press did it) |
| `press` | `{"op":"press","gear":g,"part":p}` | a pad: Note On, and Note Off when the control is let go (only if this press did it; outside a control, at once) (PADS.md) |
| `apply` / `clear` / `store` | `{"op":"apply","group":id}` | a group's (§3): sets what it lists, turns off the toggles it turns on (a two-state switch it lights back to unlit), or keeps what its parts are now in it |
| `light` | `{"op":"light","switch":n,"color":c,"level":l}` | show color `c` at `l`% (100 left out) on switch `n`, above its own light, until cleared (§6a) |
| `clear_lights` | `{"op":"clear_lights","switch":n}` | switch `n` back to its own light; without `switch`, every switch |
| `start` / `stop` | `{"op":"start","timer":id}` | start (or restart) one of the document's `timers`, at its `ms` (`"ms"` overrides); `stop` stops it |
| `if` | `{"op":"if","cond":expr,"then":[...],"else":[...]}` | as v0.2. An `else` holding one `if` and nothing else is an **Else if** (the editor's): `{"op":"if","cond":{"eq":[{"option":"amp","part":"ch"},"clean"]},"then":[...],"else":[{"op":"if","cond":{"eq":[{"option":"amp","part":"ch"},"lead"]},"then":[...],"else":[...]}]}`; the last one's `else` is the chain's Otherwise |
| `send` | `{"op":"send","midi":[messages],"channel":c}` | **Send MIDI**: messages as gear's (`{"cc": n, "value": v}`, `{"pc": n}`, `{"note": n, "velocity": v}`, `{"note_off": n}`, no `channel` of their own) on channel `c`. In a gear's part's own steps (an option's `do`, a toggle's `do_on` / `do_off`) `channel` may be left out: the gear's; anywhere else it's needed. `"midi"` an object (`{"op":"send","midi":{...,"channel":c}}`) is a raw message, kept for the compiler's own use and internal tests |
| `tap_tempo` | `{"op":"tap_tempo"}` | **Tap tempo**: the Pedal's `tempo` from the taps, the average of the last 4 intervals (a gap of 2 s starts over); nothing while a MIDI clock comes in. A switch or pad whose press has one blinks with the beat unless it says `"blink": false` (§5) |
| `transport` | `{"op":"transport","message":"start"}` | **Transport**: MIDI Start, Stop or Continue (`"start"`, `"stop"`, `"continue"`) on every port. Real-time messages have no channel, so not Send MIDI; the pedal never sends them by itself |
| `after`, `cancel` | as v0.2 | |

`match` (Depending on: a list of steps per option) is gone (2026-12-17): an
If with an Else if per option does it, and lowering refuses it (the editor
and a merge rewrite a stored one so, `parts.upgrade`). A chain of Ifs on one
list's options compiles no bigger than the `match` did.

The document's `start` steps run once when the pedal powers on (not when a
rig is uploaded: that keeps the rig as it is), after its parts take their
`start` values. Steps that only send messages (`trigger`s of actions without
a `release`) are the pedal's boot message, which its Rig menu edits;
anything else runs in the program.

Gone: `effect`, `select`, `apply_scene`, `clear_scene`, `set_switch` (the
compiler bridges to standard switches itself), `script`, memories as
`target` / `get` (they're the Pedal's parts, §4), and `page` and `set` (the
page and the brightness are the Pedal's: `pick` / `next` / `prev`, `knob`).

## 6a. Rig events, timers and lights

```jsonc
"touched": [ { "op": "clear_lights" }, { "op": "start", "timer": "idle" } ],
"on_midi": [ { "event": "note", "channel": 1,
               "cases": [ { "match": 60, "do": [...] }, { "do": [...] } ] } ],
"timers":  [ { "id": "chase", "name": "Chase", "ms": 200, "do": [ ..., { "op": "start", "timer": "chase" } ] } ]
```

- `touched`: anything on the pedal touched (a switch pressed, standard or
  not; the encoder turned or pushed; a pedal moved; a pad it plays
  pressed), before what it does.
- `on_midi`: when the pedal hears a note, CC or PC (`event`), on a channel
  or any (no `channel`), a number (`match`) or any (no `match`). Its steps
  read `{"input": "number"}`, `{"input": "value"}` (the velocity or value;
  a note off is velocity 0) and `{"input": "channel"}`.
- `timers`: each runs its steps once, `ms` after a `start`; a `start` while
  it runs restarts it, and steps that start their own timer repeat it.
- `power_changed`: the pedal went onto power (USB) or off it, onto its
  battery; its steps read which with `{"on": "pedal", "part": "power"}`. Not at power-on
  and not for a rig that arrives (each starts knowing the state). A pedal
  finds its battery a few seconds after it starts, so one started
  unplugged sees the change then.
- The pedal's brightness a step (`knob` on the Pedal's `brightness`) or a
  group sets is for now: it isn't saved, isn't a change to the rig, and an
  editor isn't told of it as a setting. The pedal's own brightness changing
  (the encoder, its setup menu, an editor), another such step, or the rig
  replaced ends it; a restart forgets it. `{"knob": "pedal", "part":
  "brightness"}` reads what it shows now. At 0 the switches are dark and so
  is the screen (its backlight goes out below 40).
- Lights a step sets (`light`): `switch` and `level` are numbers or from a
  value (`{"scale": [{"input": "number"}, 1, 10]}`), the color a palette
  number, `"off"`, or `{"palette": x}`: palette color x from a value,
  wrapping round the palette (note 61 on an 8-color palette is color 5).
  They show above every other light, standard switches too, don't blink,
  and are gone after `clear_lights` or a restart (or an upload).

## 7. Expressions

v0.2's (literals, `ctl`, `input`, comparisons, logic, `add`/`sub`,
`scale` (`[x, lo, hi]`: 0..127 over lo..hi, rounded), `cond`, `match`,
`concat`, `timer`), plus gear's parts (the Pedal's alike: its page, power,
battery, brightness and memories, §4):

| node | yields |
|---|---|
| `{"on": g, "part": t}` | bool: the toggle is on |
| `{"option": g, "part": l}` | the list's current option id (for `match` and `eq`) |
| `{"knob": g, "part": k}` | its last value; gear's is -1 while unknown |
| `{"pad": g, "part": p}` | the pad's color number, 0..127 (0: dark), however it shows (PADS.md) |
| `{"group": id}` | bool: the rig matches the group |
| `{"held": ms}` | bool, in a switch's own steps: held at least `ms` (`true`: the rig's `hold_ms`) |
| `{"palette": x}` | a color, where colors go: palette color `x`, wrapping round |

Gone: `{"group": id, "prop": "active"}` (use `{"option": g}`), `{"switch": n}`
(the bridge; gear state replaces it), and the pedal's own values as
`{"pedal": ...}`, `{"on_page": id}` and `{"page": true}` (they're the
Pedal's parts, §4).

## 8. Compiling

`rules/v1.nim` lowers a document to a v0.2 tree, which the compiler turns
into the pedal's program (format 12 added what choosing an option does,
stored once: `choose` and an enum's `chosen` steps, `dsl/schema.md` §2.2):

- each part is a memory named `<gear>.<part>`: a toggle a bool (mirrored by
  a binding on gear that sends), a list an enum of its option ids, a knob
  an int (a knob with a CC: -1 until sent; a number over its range, from
  its `start`). Ids can't contain `.`, and part ids are unique in their gear, so
  these never clash; the pedal's own memories start with the reserved ids
  (§2);
- `toggle` of a toggle is v0.2's `toggle` + `effect`; what choosing each
  option does (its messages and its steps) is the
  enum's `chosen` steps, stored once (only the options something can choose);
  `pick`, `next` / `prev` and a group setting the list are a `choose` (`by`
  ±1 for next / prev), which runs them even when the option is already
  chosen, and `"send": false`, gear that `follows` and power-on only `set`
  it; an option's `do` follows its messages there (the
  Pedal's lists and the page too); the encoder stepping the page, and the
  editor's tab, run the page's;
- `apply` is the group's settings as actions; a group a `store` keeps values
  in has a memory for each part it sets (named for the group, the part and
  the value it's written with), which `store` sets and `apply`, `clear` and
  `{"group": id}` read; `{"group": id}` is otherwise the `and` of
  its settings (by a list, a `match` on the list over the groups its options
  name); every group's
  `apply` is also the tree's `applies`, by its id, so the editor's Play can
  apply it on the pedal (SysEx DO; one that can't be lowered is left out);
- `trigger` with a `release` sets a hidden flag, and the control's `release`
  handler sends the release only if it's set;
- pages are an enum memory `pedal.page` (the Pedal's `page`); a slot with a control per page is one
  v0.2 control whose handlers, color and label `match` on it, and whose
  `release` matches on `<id>.pressed_on`, the page its press happened on;
- the encoder's `turn` becomes a `rotate` handler, its `press` a `click`
  (and `release` stays `release`);
- a knob a `sweep` moves has memories of its own (`<gear>.<knob>.sweep_from`, `_to`,
  `_ms`, `_t`, and `_back`, `_return` when one sweeps it back) and a timer
  (`<gear>.<knob>.sweep`): the step sets them and starts the timer, which every
  10 ms moves the time on and sets the knob to `{"lerp": [from, to, t, ms]}` (v0.2's
  `lerp`: n of d of the way from a to b, rounded half away from zero) when that's a
  change, then starts itself again until the time's up (then back, or done); every
  other write of the knob cancels the timer first;
- an expression pedal's `range` wraps each `{"input": "position"}` in its
  `change` in a `scale`; without one, a `knob` step set from the position
  is scaled to the knob's range; a knob's `start` is its memory's default;
  every knob write is clamped to the knob's range;
- the document's `start` is the tree's `start`, the program's start hook;
  `touched`, `power_changed` and `timers` are the tree's (`start` / `stop`
  are `after` without `do` / `cancel`), and the tuner's own steps its
  `tuner_changed` (an If on the tuner: `do_on`, else `do_off`; the program's
  tuner hook, run by `set_tuner` when it changes it and by the pedal when it
  opens or closes the tuner itself); setting the Pedal's brightness is
  `set_brightness`, and reading its brightness, battery and power is v0.2's
  `{"pedal": ...}`;
- a switch's `held` lists are `after` timers its `press` starts and its
  `release` cancels (after its own release steps), each `ms` less the
  double-tap window on a switch with a `doubletap` (any page's); `{"held": ms}` is
  `{"not": {"timer": ...}}` of the timer for that time (one that does
  nothing if no list has it);
- `light` is `set_light`, `{"palette": x}` a `pick` from the palette's
  colors;
- every toggle of gear that sends is a binding (its CC as `bypass` if it
  has one, its `do_on` / `do_off` as the binding's `send_on` / `send_off`
  code), and `turn` / `toggle` is an `effect` of it, so a group applied
  sends the same; the Pedal's toggles are plain bools, but for one
  with steps, a binding with no messages;
- gear that `follows` adds `on_midi` handlers (before the document's own)
  that `set` its memories from the incoming value, sending nothing;
- palette numbers become the rig's palette colors (the default's without
  one), at their brightness: `"RRGGBB"` at full, `"RRGGBB/NN"` at NN% (the
  program's color is `0xRRGGBB | (100 - NN) << 24`, `palette.pack_look`);
  an off with no level takes the rig's `display.off_level`.

`split` (rules/document) stores the document minus its standard controls as
the source and compiles the lowered result, stamped with the source's hash.

## 9. The model's patterns in v1

What `expand()` writes for each pattern in the menu. Facts given to the model
convert first: a binding with `bypass` becomes gear with a toggle `on` (its
`params` become knobs, its `position` a knob); a device group
`{"amp": ["amp_a", "amp_b"]}` becomes gear `amp` with a list `option` whose
options' `turns_on` are those gears' `on`. One part per gear, as before
parts. (This section is what `expand_v1.py` writes, which predates the
format of 2026-12-17: it still writes `turns_on`, lists on gear that send
nothing and `cycle`, all gone since; it needs bringing up to date before
it's used again.) A device named like one of the reserved ids gets `_gear` after it.

| pattern | v1 |
|---|---|
| toggle_effect | `toggle` the effect's gear; light when it's on |
| momentary_cc | gear (one per device and channel) with an action whose `send`/`release` are the two values; `trigger` on press; light `while: down` |
| send_on_press | same, an action (with `release` if asked) |
| choose | the group becomes gear with options (a PC each, or `turns_on` the member); `pick` on press; light when that option is current |
| cycle | gear with options (one CC with a value each, or each option its own message); `next` on press; light `by` option with each step's color and label |
| looper | gear `looper` with options empty / recording / playing / overdubbing / stopped and an action per message (with `release` if the device wants one); press is an If with an Else if per option of `{"option": "looper"}` (`eq`), each picking the next option and `trigger`ing its message; light `by` option |
| state_machine | the same shape as the looper, from the transitions |
| set_value | `pick` on that gear (stop, clear); `"send": false` plus a `trigger` when its message isn't the option's own, or there's none |
| scene_switch | one group per scene; the selector is a list on the Pedal (which scene); press toggles `apply` / `clear` of the chosen group |
| all_off | a group turning those off (and its default amp option); `apply` on press |
| toggle_with_override | `if` `{"ctl": w, "prop": "down"}`: `trigger` an action, else `toggle` the gear |
| modifier | no handlers; light `while: down` |
| (param edit) | `edit_knobs` on the switch (a switch edits up to 7), held for the rig's `hold_ms`, and an encoder control |
| pedal_toggle | expression `press`: `toggle` the gear |
| pedal_position | expression `change`: `knob` on gear (made from the CC if the facts don't have it) |
| pedal_toggle_and_position | both |

Only `scene_switch`'s selector needs a memory. Everything else is gear and
groups, so it opens in the editor. `toggle_with_override`, the looper and the
state machine need conditions (`if`, with Else ifs). The editor shows them as
If steps: an If checks one condition (gear on or off, an option, a group, a
page), with any number of Else ifs, each its own condition, then an
Otherwise; nested two deep (an Else if is no deeper than its If); a light
can be lit while one condition holds.

## 10. Decisions

Approved 2026-12-14: colors are palette indices (the document stores what the
pedal stores; `fm_eval` still reads color families, from the lowered
colors at their brightness). Approved 2026-12-15: the palette is hues only,
and a light says how bright (lit 100%, off the rig's 10% unless it says); `turns_on` for one-at-a-time effects; one gear per device and
channel for raw CCs (`midi<n>`, "MIDI ch n", in `expand()`); a group
`cycle`'s place is kept per control; nothing is sent at power-on unless
`start` says so. (Since 2026-12-17 `turns_on` and `cycle` are gone: an
option's When chosen steps and a switch's states do both.)

Also 2026-12-14: pages are part of one document, not separate configs (a page
is which control each switch is; the rig and its memories are shared); the
pedal's status (the page, a knob being edited) is automatic, never an action;
the only option is the display's `status`, always on or only while
something changes. The firmware side of pages and status is in
FIRMWARE-CHANGES.md (12, 16 to 18).

Decided 2026-12-15, gear's parts: a gear has `toggles`, `lists`, `knobs`
and `actions`, any number of each, ids unique in the gear; everything names
a part by `{gear, part}`, and the pedal's memory of it is `<gear>.<part>`.
There's no gear-level "on" any more (a group's `clear` turns off the toggles
it turns on; `follows` stays the gear's). `start` and a knob's range are
per part; real gear's knobs stay inside 0..127, a Memory's numbers inside
-32767..32767, and writes are clamped. Memories are gear (§4; then marked
`"memory": true`, now gear with no channel), never standard; `state`, `target` and `get` are gone. Standard
is decided per part. A gear that follows has at most one list chosen by
program change. The program format didn't change. Documents from before
parts aren't converted: the lowering, `merge` and the editor refuse them,
saying they're in an older format (nothing has been released).

Decided 2026-12-15, later: a Memory is gear with no `channel` (no
`"memory": true` flag); a part with no message is only remembered on any
gear, and a knob with no CC is a number (any int16 range, always known).
(Since 2026-12-17 memories are the Pedal's parts, below, and gear's lists
and knobs send: only a toggle may have no message.)
Gear has no `output` (FIRMWARE-CHANGES 42): everything goes everywhere,
since nothing in a prompt says how a pedal is wired and a wrong one would
silence gear without a word. (An `output` key was ignored; since 2026-12-18,
the format being closed, it's refused.)

Decided 2026-12-17: the pedal itself is gear, the Pedal (`pedal`, no
channel, never deleted), so its values have no forms of their own. Its
built-in parts are `page` (a list of the pages), `brightness` (a knob) and,
read only, `battery`, `power` and `has_battery`; the rig's memories are its
other parts. `{"op": "page"}`, `{"op": "set", "pedal": "brightness"}`,
`{"pedal": ...}`, `{"on_page": id}`, `{"page": true}` and Memories (other gear
with no channel) are gone; every other gear has a channel. Documents with
the old forms are refused as in an older format.

Decided 2026-12-17, later: what choosing an option does is its own steps
(`do`, When chosen), run however it's chosen but never on a quiet write;
toggles have `do_on` / `do_off`; a control may have `states`, a list of its
own on the Pedal that its press steps through (§5), the editor's toggle and
momentary switches among them; Apply and Clear group take the group a list
names. Kept only what makes cases easier and is cheap, so these are gone:
an option's `turns_on` (its steps turn gear on and off), `cycle` (a switch's
states each applying a group), and lists and knobs on gear that send nothing
(the Pedal's lists and numbers). The lowering refuses each, saying what does
it now. A toggle with no CC stays (the pedal's CC "disabled"), as do a list
sending a CC per option and a toggle's own messages.

Decided 2026-12-30: no document is converted before v1. A document is read
only when its `"icapn"` is this version's (1); one of another version is
refused with one message, "saved in another version of the format" (the
lowering, `split`, `merge`, and the editor, which opens no such file and
skips such a stored rig). The old forms above aren't looked for any more: a
document saying `"icapn": 1` with one is refused as any unknown key or step
is, and the bump of `"icapn"` is what marks a format change.

## 11. The coverage gate

`python3 dsl/v1/gate.py <dsl/fm> [--runs 'runs/*/*.json']`, with `<dsl/fm>`
from a checkout of `spike/fm-authoring`. For every run whose behavior passed
every check, the passing round's pattern fills go through
`dsl/v1/expand_v1.py` (the v1 `expand()`), `rulesc lower`, and then:

1. `fm_eval` (the reference engine) against the case's spec, with the recorded
   v0.2 tree scored the same way as a baseline;
2. `runtime_gate`: compiled, verified and run on the firmware's rules runtime
   beside the reference engine; MIDI, every LED and every state must agree.

2026-12-14: 2,496 passing runs (961 of the 966 cases; the other five have no
passing run) pass both. `dsl/v1/evals/` holds hand-written v1 documents that
`tests/test_rules.nim` runs the same way.
