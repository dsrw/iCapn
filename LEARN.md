# Learning a device: design note

A guided way, in the editor, to find out what a controller sends and what it takes, and keep the
answer as gear a rig plays: what `tools/minilab_probe.swift` did for the owner's MiniLab 3
(`tools/MINILAB-PROBE.md`), for any controller, without a Mac tool or an agent reading the log.
The owner's ask (2026-12-27): "a learn function on the device/in the editor that would let us do
the same kind of work you did with your probe ... it would be nice if we could configure a
hardware variant that iCap'n doesn't support directly."

Status: a plan; nothing here is built. Where it says "today" it means the code as of
FIRMWARE-CHANGES 84.

**The name.** The pedal already has "MIDI learn", renamed MIDI Teach (FIRMWARE-CHANGES 40, 44):
the pedal sends the rig's messages so *gear* can learn them (`ui/learn.nim`,
`rules/learn_table.nim`, `sim/learn_selftest.mjs`). This is the other way round: the editor
learns a *device*. In the editor it's **Learn**, in "What is it?" beside Known gear; in code
`device_learn` (never bare `learn`, which is MIDI Teach's).

## 1. Goals and non-goals

Goals:

- **Its controls**: for each knob, encoder, fader, pad and button, the message it sends (CC,
  note, pitch bend, aftertouch, program change; channel; port), how a knob sends a turn
  (absolute, relative offset 64, two's complement, sign-magnitude), its range, whether it
  accelerates, what it does past its ends (stops, or sends the end again, as a MiniLab's
  does: `controllers.absolute_turn`), what a press and a release send (Note Off or velocity 0,
  CC 127 / 0, latching), and how banks and modes change any of that.
- **Its feedback**: what it takes back and shows: pad colors (a palette index, RGB), brightness
  and blinking, screen text and popups, knob rings and motor faders set to a value; and what
  it needs first (an init, a mode).
- **The result is gear**: the rig's gear with `dials`, `faders`, `pads` (and toggles or actions
  for buttons), its `channel`, `pad_channel`, `encoding` and how it takes feedback, the same
  gear Known gear gives (`dsl/SCHEMA-V1.md` §2, §5 "Pads you play", "Knobs and faders you
  turn"). Kept in the rig; exportable as a `db/gear` record (`db/SCHEMA.md`) with its sources
  (`capture`, the owner's answers).
- **A device we don't support directly** (another vendor's controller, another model of one
  we know, a firmware with other numbers, a user program) configured by data, with no firmware
  change, wherever its feedback fits what the pedal already knows how to do (§7).
- Short: about 5 minutes and 20 prompts for an 8-knob, 16-pad controller (the probe took 10
  minutes and 130 prompts: it was checking every assumption, this only needs the answers).

Non-goals:

- Reverse engineering a device's SysEx. Learn never guesses a SysEx message: it sends only
  messages a record gives or the owner pastes and confirms (§5). Working out a new SysEx
  protocol stays a probe's job (a tool like `minilab_probe.swift`, an agent, community
  sources), whose findings go into a record that Learn then uses.
- Learning the gear the pedal *controls* (a modeler's CCs): that's what the gear itself
  documents, Known gear, and MIDI Teach. (Learn could hear a modeler's own footswitches, but
  `follows` already covers "what it sends back".)
- Learning on the pedal alone, with no editor (§2).
- Claiming an identity. As everywhere (CONTROLLERS.md, PADS.md): Learn never answers a Device
  Inquiry as another product and never sends what poses as a maker's software; a record's
  identity bytes are only for recognizing the device.

## 2. Where it runs

**The editor leads.** It has the screen to guide and to ask "is pad 1 red now?", the gear
library, the rig, the compiler (gear parts are the program's, `rules/v1.nim`, and only the
editor and `rulesc` make programs), and, most of the time, the device itself:

- **In a browser (Web MIDI)**, `pedal.js` already asks for `requestMIDIAccess({sysex: true})`,
  which gives every port, not only the pedal's. A controller plugged into the same computer
  (or the same hub as the pedal) is reachable directly, SysEx both ways, as the probe reached
  the MiniLab through CoreMIDI.
- **In the Apple app**, `MIDIBridge.swift` hands the page every CoreMIDI port (`midi-shim.js`).
  On the owner's iPhone, with the pedal and the controller on the hub, the app sees the
  controller directly with SysEx, Cubasis or not: CoreMIDI has a client per app, and the app's
  isn't Cubasis's. So the owner's own setup learns directly, in the app, in the foreground.

**Through the pedal**, when the editor can't see the device (the controller on the phone and the
editor on a laptop connected to the pedal; a device on the pedal's DIN or radio):

- **Today, with no firmware change**: the pedal's stream (SUBSCRIBE, EVENT 6, `SYSEX.md`) carries
  every channel message the pedal hears, before the rig acts on it (`io_core`: `stream.add_midi`
  ahead of `rules.midi_in`), at up to 80 a 20 ms frame. That's enough to learn CCs, notes and
  program changes. Not pitch bend (`io_core` drops a bend unless the tuner is open), not
  aftertouch, not SysEx, and the rig still plays what it hears (a CC the rig's `on_midi` takes
  does its steps), so learn with a rig that does nothing with that channel, or with Phase 3's
  listen.
- **Phase 3, a listen lease** (`LISTEN`, below): the pedal relays everything heard, raw (bends,
  aftertouch, SysEx that isn't ours, the port it came on), and, if asked, doesn't act on it
  while the lease lasts. It also forwards messages the editor sends to the device, through the
  same send guard (§5), for feedback tests through the pedal.

**Gear mode** (`USB-HOST.md`: the pedal as USB host of one device): on the RP2040 no editor
reaches the pedal then (its only USB port is the host), so nothing to relay to. On the ESP32-S3
the editor connects over BLE (`ESP32-S3.md`), and the listen lease works as above. Recording a
gear-mode session on an RP2040 to flash and reading it back after a restart into computer mode
is possible but not planned (open question 7).

**Not on the pedal alone.** A learned control is new gear parts, which live in the program; the
pedal has no compiler, and anything editable on the pedal has to round-trip with the editor.
The pedal's own help stays what it is: its MIDI log shows what it hears (Display, MIDI log), so
"what does this knob send?" can be read off the pedal's screen.

**Cubasis** passes notes and CCs and drops all SysEx (TUNER.md, "The bridge"). Learning doesn't
go through it (the app or the browser reaches the device directly). What it changes is playing
afterwards: feedback that's channel messages (Akai-style pad notes, a CC to a knob's ring) goes
wherever the host routes the pedal's output; SysEx feedback (a MiniLab's screen, RGB colors, the
Device Inquiry) needs the iCap'n AUv3's bridge or a host that passes SysEx. The summary at the end
of Learn says which a device's feedback needs.

## 3. Starting from a MIDI db

**What OpenMIDI holds and doesn't.** The vendored snapshot (`db/openmidi/data`, 134 brands, 610
devices) is what devices *accept*: CC and PC maps, a channel, a free-text `instructions`. It has
no Identity Reply bytes, no SysEx templates, no USB names, and nothing a controller *sends*:
none of the MiniLab 3, an MPK, a Launchkey or an APC is in it (its `midi_controller` device type
labels pedals and MIDI routers, Morningstar's MC6). So the starting point for controllers is
our own records (`db/gear/`), extended (§6), not OpenMIDI. For gear the pedal controls, OpenMIDI
stays the base it is.

**A record's starting point** (new keys on a `db/gear` record of `kind: "controller"`, §6):

- `identity`: the Identity Reply's manufacturer, family and model bytes (the MiniLab 3: `00 20
  6B`, `02 00`, `04 04`: `controllers.ARTURIA_ID`, `ARTURIA_FAMILY`, `MINILAB_MODEL`), its USB
  port names (`Minilab3 MIDI`), which port is its main one and which to leave alone (`DIN THRU`
  passes messages out its MIDI jack; `MCU/HUI` mirrors controls as other messages).
- `modes`: how to choose each (Shift + pad 3: DAW), which the record's map is for, and how to
  tell it's in that mode (the MiniLab's bank report after an init; a control's message).
- `init`: what it needs before feedback shows (the MiniLab's `02 02 40 6A 21`), and how it
  answers.
- `sends`: every SysEx the record says is safe to send it, as templates (§6), each with its
  source; `never`: patterns never to send (the MiniLab's settings write `7F 42 21`, factory
  reset `7F 42 07`, program select `7F 42 20`, template save `04 00`: the probe's
  `formRefusal`).
- the `gear` as today: the controls' numbers in the mode the record covers.

**Identifying the device.** The editor lists the ports it sees, grouped by device (CoreMIDI and
Web MIDI both give a port's device name), the pedal's own and virtual ports left out. The owner
picks one (or "Through the pedal"). Then:

1. It listens 2 s without sending: what the device sends unasked (clock, active sensing, a
   jittering fader) is noted and left out of every step after.
2. It asks "Ask it who it is?" and sends the Universal Device Inquiry (`F0 7E 7F 06 01 F7`) to
   that device's ports, three times, a second apart. It's the one SysEx sent to a device not yet
   identified: universal, read-only by the MIDI spec, and the pedal already sends it every 3 s
   to everything while a rig plays a controller (CONTROLLERS.md, "Finding the controller").
   Never to a thru port.
3. A reply is matched against the records' `identity` (manufacturer, then family and model);
   the port that answered is the device's main one. A reply no record names still gives the
   maker (a manufacturer ID table: MMA's assigned IDs are facts, kept as a small table in the
   editor) and the model bytes, for the record Learn writes.
4. Then one of:
   - **A record matches**: "This is an Arturia MiniLab 3. Use Known gear, or check it against
     yours?" Known gear is the quick way. Checking runs the guided flow with the record's
     answers as the expected ones: a step whose messages match is ticked at once, and only what
     differs is asked about (a user program's other CCs, a newer firmware).
   - **A maker we know, a model we don't** (another Arturia): the guided flow learns the
     controls; for feedback it offers the maker's sibling's templates as *candidates*, each to
     be confirmed on the device (§4, "Feedback"), never assumed.
   - **No reply, or no record**: listen-only. The controls are learned completely; feedback only
     as channel messages (§4), and SysEx only if the owner pastes it (§5).

## 4. The guided flow

The editor's panel shows one step at a time, with what's coming in below it as it arrives
(decoded, as the probe printed it: `CC 86 ch1 = 12`), and Skip, Back and Stop. Every question is
yes / partly / no, with a note (the probe's answers). Steps are recorded raw, timestamped, as the
probe's log; the inference runs on the recordings, so a step can be redone without the others.

**0. What it has.** "How many knobs, faders, pads and buttons do you want to use?" (from the
record if there is one). Only those are learned: the owner doesn't have to name the octave
buttons to use the knobs.

**1. Knobs.** One sweep: "Turn each knob a little right then left, knob 1 first, then 2, and on
to 8." The recording splits at each new message key (status, channel, number, port), in the
order they came: knob 1 is the first key, knob 2 the second. Then one knob more closely: "Turn
knob 1 all the way left, and keep turning a moment. Then all the way right, and keep turning.
Then fast." From these, per knob and for the gear:

- **its message**: the key with the most messages, *on the main port*. The probe's own report
  shows why the port goes first: on the MiniLab's fader step, the most messages were pitch
  bends from its `MCU/HUI` port, and the CC 14 the pedal uses came second
  (`build/minilab-probe-2026-12-26-3.json`, `daw.controls.fader1`). Other keys from the same
  movement are kept as the control's `others` (a mirror on another port, an NRPN pair, a 14-bit
  CC's LSB on number + 32) and shown, not used.
- **its encoding**: the probe's `classify` (ported to Nim): right values all 65..96 and left
  32..63 is offset 64; 1..31 and 97..127 two's complement; 1..31 and 65..95 sign-magnitude;
  17..31 and 1..15 offset 16; values that rise turning right and fall turning left, absolute.
  The pedal takes absolute, offset 64 and two's complement today (`controllers.Encoding`);
  sign-magnitude and offset 16 are one line each in `turn_of` (a new `encoding` value: a
  program format change).
- **its ends**: absolute values that stop at 0 and 127 while turning on (a pot) or repeat the
  end (a MiniLab's endless knob, `absolute_turn`); a relative knob has none. Its range (some
  send less than 0..127).
- **acceleration**: the fast turn's steps against the slow's (the probe's `stepsText`). Noted;
  the pedal takes a turn's size as it comes.
- **duplicates**: two knobs sending one key is a conflict ("Knob 3 sends what knob 1 sends:
  change one on the device, or leave one out"); a key heard in the 2 s listen before identifying it is noise.

The other knobs are taken to behave as knob 1 does (one `encoding` per gear, as today); a knob
whose sweep says otherwise is asked about.

**2. Faders.** The same sweep ("Move each fader from bottom to top, fader 1 first"). Absolute;
its range, and whether it's a CC or a pitch bend (a pitch-bend fader needs a new dial message
kind: §7).

**3. Pads.** "Press each pad in turn, 1 first, then 2, and on." Then pad 1 three ways: "Tap it.
Press and hold it two seconds, then let go. Press it hard." From these: each pad's note (or CC)
and channel (`pad_channel` when it isn't the knobs'); a release as Note Off, a Note On at
velocity 0, a CC 0, or nothing; latching (a press that sends 127, the next press 0, nothing on
release: a pad mode the device has; the pedal's pads are momentary, so Learn says to change the
device's mode); aftertouch while held (noted, left out); velocity's range.

**4. Banks and modes.** "Switch to the pads' second bank (how do you do it?), press pad 1, then
switch back." Pad 9 sends another note (the MiniLab: 36..43, then 44..51): bank B is eight more
pads. The same note on another channel: the same, by channel. Exactly the same message: the bank
isn't visible to the pedal, and Learn says so (pads 9..16 can't be told from 1..8). Anything the
device sends on a bank switch (the MiniLab's `02 00 40 63 <bank>` report) is kept in the
record's `ignore`, so the pedal doesn't take it for a press. Modes the same way, when the record
lists them or the owner says there are several: learn the mode the owner will play in, and
record how to choose it.

**5. Buttons** (only those asked for in step 0). "Press and release it." A CC 127 / 0 is an
action (press and release) or, if it latches, a toggle; a note is a pad without a light.

**6. Feedback.** Each capability is one test on one control, then one on all, and Learn sets
everything back at the end and on Stop (the probe's gray, `MINILAB_GRAY`; dark for a palette).

- *With a record or a sibling's templates*: send the template, ask what showed. "Pad 1 should
  now be red. Is it?" Then "Pads 1 to 8 should be red, green, blue, white, red, green, blue,
  white. Are they?" (the probe's order). Its init first when the record has one; the screen
  ("Does its screen say 'Learn' / 'line 2'?"); a popup, which on a MiniLab shows only in answer
  to its own turn ("Turn knob 1: does the screen show 'Knob 1' and the value?": Learn answers
  each turn at once, as `Player.dial_in` does).
- *Channel messages, for any device* (no SysEx), asked first ("Try lighting its pads with
  notes?"), sent only on keys the device itself sent in steps 1..5:
  - a pad's own note back with a few velocities (1, 5, 21, 45, 127): "Did pad 1 light? What
    color, each time?" Akai's palette (5 red, 21 green, 45 blue, 3 white: PADS.md) answered
    right is the Akai dialect; another palette is a palette to give (a maker's published table,
    or the colors the owner saw, by number); nothing lit is no pad feedback;
  - the same note on channels 1, 7 and 15: brightness and blink by channel (Akai's), or not;
  - a knob's own CC back at 0, 64, 127: "Did a ring or a light move?" Yes means the pedal can set
    the knob (§7: no pickup needed, and the knob can show the gear knob's value).

**7. Name and keep.** The parts it found, in order, named as the device labels them ("Knob 1",
"Pad A1"), each editable, then **Make gear**: one undoable edit adding the gear to the rig
(as Known gear's `model.apply_template` is). **Save as a file** writes the
`db/gear` record with its sources (§6) and the session's raw log beside it, as the probe wrote
`build/minilab-probe-*.json` and `.log`.

**Keeping it short**: sweeps instead of one step per control; one knob and one pad looked at
closely, the rest assumed alike and only asked about when they differ; nothing asked that a
matching record already says; feedback one test each, then all; steps the owner didn't ask for
(step 0) never shown. A step with nothing coming in for 10 s says "Nothing came in: is it plugged
in, and in the mode you'll play it in?" and offers Skip.

## 5. Safety

One guard, as the probe's (`refusal` / `formRefusal` in `minilab_probe.swift`), every message
Learn sends goes through: `web/editor/app/device_guard.nim`, pure (natively tested, like
`known_gear.nim`), and the firmware's relay (Phase 3) checks the same rules on its side.

- **Where**: only the chosen device's ports, never one named "thru" (SysExBridge's rule too),
  never a virtual port, another app's or the pedal's own, never a port it didn't pick.
- **SysEx**:
  - the Device Inquiry, to the chosen device, three times at most per identification;
  - a template from the matched record's `sends` (or a sibling's, as a candidate, after "Try
    this? It's for the MiniLab 3, not this model"), filled in by the guard's own placeholders,
    never raw bytes from elsewhere;
  - a message the owner pastes (from a manual), shown decoded with its maker and command
    bytes, sent only after a confirm, once per message, marked unverified in the record;
  - never: anything matching the record's `never` (or a sibling's, for a candidate), or the
    guard's own list for every device (a universal non-real-time message other than the
    inquiry: sample, file and data dumps, tuning, GM and GS resets); a SysEx over 256 bytes
    (the bridge's 252-byte runs).
  - With no record, nothing but the inquiry and pasted, confirmed messages.
- **Channel messages**: only the device's own keys back (a note it sent, a CC it sent), at
  values the test needs; never program change or bank select (they change a controller's
  preset or user program), never RPN / NRPN, never a note on a keyboard's key range (a
  controller with its own sound would play it).
- **Rate**: at most 50 messages a second, one test at a time; a test that's answered "no"
  isn't sent again.
- **Timeouts**: a step waits 20 s; a session holds the device's ports only while its panel is
  open; Phase 3's listen lease ends 10 s after the editor's last frame, and the pedal plays as
  ever again.
- **Undo**: Learn changes nothing in the rig until Make gear, and that's one edit, undone as any
  other. On the device, it sets back what it lit (the record's `reset`, else dark), on Stop
  too. It never writes the device's memory, so there's nothing on the device to undo.
- `node sim/device_learn_selftest.mjs` checks the guard against the probe's cases (its
  `checkGuard`: a settings write, a factory reset, a write hidden in a color, a program select,
  a template save, an unknown id, a note on, someone else's SysEx, the inquiry to another port)
  and its own.

## 6. The data model

**A learned device is gear**, as Known gear's is: the rig's `gear` entry with its parts, plus
what's new:

```json
"lab": {
  "name": "MiniLab 3", "channel": 1, "pad_channel": 10, "encoding": "absolute",
  "dials":  [{"id": "k1", "name": "Knob 1", "cc": 86}],
  "faders": [{"id": "f1", "name": "Fader 1", "cc": 14}],
  "pads":   [{"id": "p1", "name": "Pad 1", "note": 36}],
  "controller": "minilab3"
}
```

Today `controller` names a dialect the firmware has (`"akai"`, `"minilab3"`: `Dialect` in
`controllers.nim`, chosen in `program.controller_dialect`, used by `Player`'s
`pad_dialect` / `ctl_dialect` checks). The plan: `controller` may instead be an object, the
feedback **as data**, a dialect the firmware doesn't name:

```json
"controller": {
  "identity": {"manufacturer": "00 20 6B", "family": "02 00", "model": "04 04"},
  "init":   {"send": "F0 00 20 6B 7F 42 02 02 40 6A 21 F7", "when": "arrived", "hold_ms": 1500},
  "color":  {"send": "F0 00 20 6B 7F 42 02 02 16 {id} {r7} {g7} {b7} F7",
             "ids": ["34", "35", "36", "37", "38", "39", "3A", "3B", "44", "45", "46", "47", "48", "49", "4A", "4B"],
             "blink": "solid"},
  "text":   {"send": "F0 00 20 6B 7F 42 04 02 60 01 {line1:31} 00 02 {line2:31} 00 F7",
             "gap_ms": 50, "resting": "rig_page"},
  "popup":  {"send": "F0 00 20 6B 7F 42 04 02 60 1F {kind:03,04,05} 02 {value} 00 00 01 {line1:31} 00 02 {line2:31} 00 F7",
             "when": "answer"},
  "ignore": ["F0 00 20 6B 7F 42 02 00 40 63"]
}
```

and Akai's, which is channel messages:

```json
"controller": {
  "identity": {"manufacturer": "47"},
  "color": {"send": "{note_on:level} {note} {palette}", "palette": "akai",
            "levels": [10, 25, 50, 65, 75, 90, 100], "blink": {"channel": 15}, "dark": "{note_on:1} {note} 00"}
}
```

- **Templates**: bytes with placeholders the firmware fills: `{id}` (a per-pad table), `{note}`,
  `{cc}`, `{r7} {g7} {b7}` (the rig's color at its brightness, floored, as `minilab_rgb`),
  `{palette}` (an index in a palette), `{note_on:level}` (a status byte whose channel is the
  nearest of `levels`), `{value}` (0..127, the knob's over its range), `{kind:...}` (knob,
  fader, pad), `{line1:n}` `{line2:n}` (printable ASCII, n at most, the rest `?`, as
  `controllers.line`), later `{roland_sum}` (a Roland checksum) if a device needs one. In the
  program a placeholder is an escape byte that never occurs in MIDI (`F4` or `F5`, undefined
  system common) and its number, so a template is one byte string.
- **Policies**: the timing and when-to-send rules the MiniLab needed, each built once in the
  player and chosen by data: an init `when: "arrived"` (power-on, USB up, a reply after
  silence: `io_core.lab_init_due`) and `hold_ms` (`MINILAB_INIT_HOLD_MS`); a popup `when:
  "answer"` (only right after the device's own turn: `Player.dial_in`) or `"any"`; text
  `gap_ms` (`MINILAB_TEXT_GAP_MS`) and `resting` (the rig's name and page: `Player.lab_screen`);
  `blink` solid, the device's own, or by the pedal resending; `ignore` (messages from it that
  are nothing: `is_minilab_message`'s job today).
- **Palettes**: the rig's colors are known when it's compiled, so a palette that isn't Akai's
  (a Novation's, one the owner saw) costs no firmware: the compiler maps each of the rig
  palette's colors to the device's nearest index (as `pad.nearest_pad_index` does for Akai's)
  and puts the table in the controller's block. Akai's stays in the firmware (`PAD_PALETTE`:
  a pad showing a color the computer sent needs it at run time).
- **Identity**: the pedal's 3 s inquiry and its "answering" state go by each controller's
  `identity` instead of a maker per dialect (`controllers.reply_manufacturer`,
  `io_core.identity_reply`); EVENT 14 becomes a bit per controller (8 at most:
  `MAX_CONTROLLERS`), a protocol change.

**In the program**, `H_CONTROLLERS` (`rules/program.nim`: per controller its dialect, channel
and encoding, `CONTROLLER_WORDS = 3`) gains, per controller, an offset to its feedback block
(templates, ids, the palette table, policy numbers). The MiniLab's is about 150 bytes; an
Akai's under 20 plus a 126-byte palette table only if it isn't Akai's. A program format bump (after "same as" controls take 19); no
back-compat needed before v1.

**Could the MiniLab's table become data?** Yes, all of it the pedal sends: the init, colors,
text, popups and the bank report to ignore are templates and policies above; its numbers
(`MINILAB_KNOB_CCS` and the rest) are already the record's `gear`. Then
`db/gear/arturia_minilab3.json` is the one table, each template with its `source` and
`confidence` as every fact in a record has (the comments in `controllers.nim` move there), and
`controllers.nim` keeps only the expander, `turn_of` and `absolute_turn`. `dialect_of`'s two
names stay as the documents' shorthands: the compiler expands `"minilab3"` and `"akai"` to their
records' blocks, so a rig written today still lowers. `test_rules`' MiniLab and pad cases, and
`sim/minilab_selftest.mjs` and `sim/pad_controls_selftest.mjs`, must see the same bytes before
and after: that's the port's test.

**Firmware size.** Slot A is 630,868 bytes of the 640 KB slot (FIRMWARE-CHANGES 84), about 24
KB to spare. The expander and the policies, in place of the MiniLab's builders
(`minilab_popup`, `minilab_text`, `minilab_color`, `minilab_init`) and the dialect checks in
`player.nim`, should come out about even (estimate: +2 KB, −1.5 KB). The palette table is in the
program, not the firmware. Phase 3's listen (a command, an event type, the relay of bends,
aftertouch and SysEx) about 0.5 KB. Nothing else Learn does is on the pedal.

**Where it lives:**

- **The rig**: the gear and its `controller` block, as any gear (the document, compiled into
  the program). Always.
- **A file**: Save as a file writes a `db/gear` record (`icapn_gear` 1, `kind: "controller"`,
  `sources`: one `capture` source "the owner's <device>, Learn, <date>", high; the owner's
  feedback answers the same; pasted SysEx `forum` or `official` as the owner says, low until
  confirmed), plus the raw log. Added to `db/gear/`, `tools/gear_library.nim` checks it (its
  `PART_LISTS` already has `dials` and `faders`; it learns the new keys) and it's Known gear.
- **The editor's own gear** (open question 4): a list of learned devices kept with the editor's
  rigs, offered in Known gear under "Yours", so a second rig doesn't learn it again.
- **Upstream**: OpenMIDI describes what devices accept; a controller's outputs and feedback
  have no place in its schema today. Whether to propose one (a `controller` section) is the
  owner's to decide and to send (db/SOURCING.md §0); the CCs a controller *accepts* (its rings,
  a mode switch) fit OpenMIDI as it is.

## 7. Devices iCap'n doesn't support directly

**Data only** (Learn and a record, no firmware change, once Phase 2 is in):

- **Another Arturia model or firmware** (a KeyLab Essential mk3, a MiniLab 3 on another
  firmware or in a user program): its controls learned; feedback from the MiniLab's templates
  as candidates, each confirmed on the device (the same `00 20 6B 7F 42` header is likely, the
  ids, lines and screen size not); its identity bytes from its reply.
- **An Akai MPK variant**: an MPK whose pads take the APC mini mk2's color notes (the owner's
  MPK mini IV does: CONTROLLERS.md, "To check") is `akai` with its own notes and channel, which
  Learn finds (the owner's A1 sends note 4 in one mode); one whose pads' colors are fixed is
  input only.
- **A Novation Launchkey** (mk3 / mk4): Novation publishes a programmer's reference. Its DAW
  mode, entered and its pads colored by channel messages (notes with a palette index, the
  channel for solid, flashing, pulsing, as we read it; to check against Novation's document),
  fits a template, Novation's palette as a compiled table, and an init `when: "arrived"`.
- **A generic knob box** (a Behringer X-Touch Mini in standard mode, a Faderfox, a MIDI Fighter
  Twister): CCs in, absolute or relative, which Learn finds; rings set by the same CC back
  where the device takes it (step 6). Pure input boxes need no `controller` at all.

**Needs code:**

- **Value feedback**: the pedal setting a knob's ring or a motor fader to the gear knob's value
  (no pickup, the controller showing where the knob is). The template is data (`{cc} {value}`);
  *when* to send it (on every change of the gear knob it moves, not echoed back as a turn: the
  echo guard covers that) is a new policy. Small.
- **Message kinds the player doesn't take yet**: a fader or knob as pitch bend (MCU-style), a
  14-bit CC or NRPN knob, sign-magnitude and offset-16 encodings, aftertouch as a value. Each a
  case in `Player`'s dial input and `MidiMsg` (which has CC, PC, notes only: `models/midi.nim`),
  and a program format change.
- **Protocols beyond templates**: a handshake that reads the device's reply and answers it, a
  checksum other than the planned Roland one, a screen that needs bitmaps, anything over HID or
  a vendor USB interface (Native Instruments' Komplete Kontrol screens, Push 2's display): no
  MIDI to learn; out of scope.
- **The pedal's connection**: a controller needing the pedal as its USB host in gear mode is one
  device, no hub (USB-HOST.md), so beside the pedal it's the controller *or* other gear.

## 8. Phases

1. **Learn in the editor, controls only** (no firmware change). The port list and picking a
   device; the baseline, the inquiry and matching records (`identity` on
   `db/gear/arturia_minilab3.json` and `akai_pads.json`); steps 0..5 and 7; the inference in
   `web/editor/app/device_learn.nim` (pure: recordings in, gear JSON and questions out), the
   guard in `device_guard.nim`, the panel in `main.nim` ("What is it?" > Learn), the ports in
   `pedal.js`'s MIDI access (a second, device-side user of it); through the pedal over today's
   EVENT 6. Feedback only as the existing dialects (`controller: "akai"` when the owner says its
   pads took Akai's colors, `"minilab3"` when the record matched). Save as a file. Already
   useful: any controller's knobs, faders and pads as dials, faders and pads the rig plays.
2. **Feedback as data**: the `controller` object, the expander and policies in
   `controllers.nim` and `player.nim`, `H_CONTROLLERS`' feedback block, a program format bump,
   EVENT 14 a bit per controller; the MiniLab and Akai moved to records, byte for byte; step 6
   in Learn, with templates from records, siblings and pasted messages.
3. **Listen through the pedal**: SysEx `LISTEN` (on with a lease, relay only or relay and
   play) and EVENT 15 (a raw message: its port, its length, up to 64 bytes a frame, longer SysEx
   in parts), `stream.add_raw`, the relay of bends, aftertouch and SysEx not ours in `io_core`;
   messages from the editor to the device through the pedal's guard. On the ESP32-S3 in gear
   mode, over BLE.
4. **Value feedback and new message kinds** (§7, "Needs code"), as devices that need them come.

**Tests:**

- `tests/test_device_learn.nim` (or in `test_editor_model`): the inference on recorded sessions,
  natively: the probe's own logs (`build/minilab-probe-2026-12-26-3.log` must give
  `arturia_minilab3.json`'s gear exactly, including choosing CC 14 over the MCU port's pitch
  bend), and made-up ones for each encoding, a pot's ends, latching pads, a bank invisible to
  the host, two knobs on one CC, a jittering fader in the baseline.
- `node sim/device_learn_selftest.mjs` (Chrome, as `editor_minilab_selftest.mjs`): fake devices
  behind fake Web MIDI ports (the probe's `--fake` MiniLab, ported: its made-up controls, one of
  each encoding, ports that answer the inquiry and ports that don't, a DIN THRU it must never
  send to), driven through the panel with scripted answers; the guard's cases; Make gear and
  Undo; the rig then played on both engines with the fake device as `minilab_selftest.mjs`
  plays its fake.
- Phase 2: `test_rules` and `sim/minilab_selftest.mjs`, `sim/pad_controls_selftest.mjs` unchanged
  in what they expect; a fake Launchkey-like device (channel-message colors, its own palette) in
  `device_learn_selftest`.
- Phase 3: `node sim/device_listen_selftest.mjs` (both engines: a bend, aftertouch and a SysEx
  relayed, the rig not playing them in relay-only, the lease ending, the guard on the pedal).

## Open questions for the owner

1. **Which device next?** Learn is only shown working on a second controller. One you have or
   want (the MPK mini IV, a Launchkey, a knob box)?
2. **The Device Inquiry to an unknown device**: send it by default (the pedal already sends it
   to everything every 3 s while a rig plays a controller), or ask first each time?
3. **Pasted SysEx**: should Learn let you paste a message from a manual and try it (guarded,
   confirmed, marked unverified), or should only records in `db/gear` (reviewed in the repo)
   bring SysEx?
4. **Your learned gear**: only in the rig and as a file, or also a list the editor keeps
   ("Yours" in Known gear) for every rig?
5. **Upstream**: OpenMIDI has no place for what a controller sends. Propose a controller section
   to them, or keep controllers in `db/gear` only?
6. **Feedback as data (Phase 2) now, or with the third controller?** It's firmware churn (program
   format bump, protocol bump) that changes nothing for the MiniLab and the MPK; it pays off once
   a device that isn't either needs feedback.
7. **Gear mode on the pedal**: learning a device plugged straight into the pedal, with no
   editor reachable (RP2040), would need a capture kept in flash across the restart into
   computer mode. Worth it, or is "plug it into the phone or computer to learn it" enough?
8. **Knobs the pedal can set** (rings, motor faders): wanted? It's a new behavior (no pickup,
   the controller showing the gear knob's value), not only a learned fact.
9. **Names**: rename MIDI Teach's code (`ui/learn.nim`, `rules/learn_table.nim`,
   `sim/learn_selftest.mjs`) to `teach`, so "learn" means this alone?
10. **The probe**: keep `tools/minilab_probe.swift` as the deep tool for a device whose SysEx
    nobody has mapped, and have Learn read its reports? Or retire it once Learn does controls
    and feedback?
