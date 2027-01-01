# Learning a device: design note

A guided way to find out what a MIDI device sends and what it takes, check that against what a
map says, and keep the answer: as gear a rig plays, as a record in our gear library, and as a
contribution to OpenMIDI. It's what `tools/minilab_probe.swift` did for the owner's MiniLab 3
(`tools/MINILAB-PROBE.md`), for any device, without a Mac tool or an agent reading the log.

The owner's asks (2026-12-27): "a learn function on the device/in the editor that would let us do
the same kind of work you did with your probe ... it would be nice if we could configure a
hardware variant that iCap'n doesn't support directly." And: "We discussed making our own extended
db based on OpenMIDI's, then attempting to contribute it back. I think this should also fit into
that plan. Ideally the probe tool could just be a part of OpenMIDI's process. It can be used to
verify our existing mapping or contribute new ones. This would be built into the editor, but
ideally it will be possible to run it in a way mostly disconnected from iCap'n."

Status: a plan; nothing here is built. Where it says "today" it means the code as of
FIRMWARE-CHANGES 84, and OpenMIDI as of the vendored snapshot (`db/openmidi/UPSTREAM`: 7f58992,
2026-12-16) and its repository on 2026-12-27.

**The name.** The pedal already has "MIDI learn", renamed MIDI Teach (FIRMWARE-CHANGES 40, 44):
the pedal sends the rig's messages so *gear* can learn them (`ui/learn.nim`,
`rules/learn_table.nim`, `sim/learn_selftest.mjs`). This is the other way round: the editor
learns a *device*. In the editor it's **Learn**, in "What is it?" beside Known gear; in code
`device_learn` (never bare `learn`, which is MIDI Teach's). The page of its own (§9) needs a name
that says what it is without iCap'n around it (open question 10).

## 1. Goals and non-goals

Two jobs, one flow:

- **Contribute**: learn a device no map covers, or the parts a map is missing.
- **Verify**: check a map we have, ours (`db/gear`) or OpenMIDI's (`db/openmidi`), on a real
  device, part by part, and keep the result with who checked it, when, on which firmware and in
  which mode (§5).

Goals:

- **A controller's controls**: for each knob, encoder, fader, pad and button, the message it sends
  (CC, note, pitch bend, aftertouch, program change; channel; port), how a knob sends a turn
  (absolute, relative offset 64, two's complement, sign-magnitude), its range, whether it
  accelerates, what it does past its ends (stops, or sends the end again, as a MiniLab's
  does: `controllers.absolute_turn`), what a press and a release send (Note Off or velocity 0,
  CC 127 / 0, latching), and how banks and modes change any of that.
- **Its feedback**: what it takes back and shows: pad colors (a palette index, RGB), brightness
  and blinking, screen text and popups, knob rings and motor faders set to a value; and what
  it needs first (an init, a mode).
- **Gear that takes MIDI** (a modeler, a pedal: everything OpenMIDI holds): each message its map
  lists, sent, and the owner says what it did (§5). What it sends back on its own (a program
  change echoed, a CC per snapshot) is heard and kept too.
- **The result is gear and data** (§8): the rig's gear with `dials`, `faders`, `pads` (and toggles
  or actions for buttons), its `channel`, `pad_channel`, `encoding` and how it takes feedback, the
  same gear Known gear gives (`dsl/SCHEMA-V1.md` §2, §5 "Pads you play", "Knobs and faders you
  turn"); a `db/gear` record with its sources (`db/SCHEMA.md`), a verified fact's source a kind of
  its own; an OpenMIDI file for what fits OpenMIDI's schema; and a portable report anyone can
  attach to a contribution.
- **Mostly without iCap'n** (§9): the same Learn as a page of its own, needing a browser with Web
  MIDI and the device, no pedal; the editor stays the main path.
- **A device we don't support directly** (another vendor's controller, another model of one
  we know, a firmware with other numbers, a user program) configured by data, with no firmware
  change, wherever its feedback fits what the pedal already knows how to do (§10).
- Short: about 5 minutes and 20 prompts for an 8-knob, 16-pad controller (the probe took 10
  minutes and 130 prompts: it was checking every assumption, this only needs the answers).

Non-goals:

- Reverse engineering a device's SysEx. Learn never guesses a SysEx message: it sends only
  messages a record gives or the owner pastes and confirms (§6). Working out a new SysEx
  protocol stays a probe's job (a tool like `minilab_probe.swift`, an agent, community
  sources), whose findings go into a record that Learn then uses.
- Finding gear's CCs by trying them. Learn sends gear only what a map lists or the owner types
  from a manual (§5), never a sweep of unlisted CCs (one may save, reset or change a global
  setting). A device with no map gets one from its manual (as gear in the editor, then
  verified), from MIDI Teach, or from a capture of what it sends.
- Learning on the pedal alone, with no editor (§2).
- Submitting anything for anyone. Learn writes files; whoever ran it sends them (for us, the
  owner: db/SOURCING.md §0). It posts nothing, opens no pull request, fills in no form.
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

**Without the editor**: the same Learn on a page of its own, `web/learn/` (§9), for anyone with
a device and Chrome or Edge, or the Apple app; no pedal, no rig.

**Through the pedal**, when the editor can't see the device (the controller on the phone and the
editor on a laptop connected to the pedal; a device on the pedal's DIN or radio). Editor only:

- **Today, with no firmware change**: the pedal's stream (SUBSCRIBE, EVENT 6, `SYSEX.md`) carries
  every channel message the pedal hears, before the rig acts on it (`io_core`: `stream.add_midi`
  ahead of `rules.midi_in`), at up to 80 a 20 ms frame. That's enough to learn CCs, notes and
  program changes. Not pitch bend (`io_core` drops a bend unless the tuner is open), not
  aftertouch, not SysEx, and the rig still plays what it hears (a CC the rig's `on_midi` takes
  does its steps), so learn with a rig that does nothing with that channel, or with Phase 4's
  listen.
- **Phase 4, a listen lease** (`LISTEN`, below): the pedal relays everything heard, raw (bends,
  aftertouch, SysEx that isn't ours, the port it came on), and, if asked, doesn't act on it
  while the lease lasts. It also forwards messages the editor sends to the device, through the
  same send guard (§6), for feedback tests, and for verifying gear on the pedal's DIN out (§5).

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

**OpenMIDI** (Morningstar Engineering's MIDI Dictionary: https://github.com/Morningstar-Engineering/openmidi,
www.openmidi.com, Apache-2.0) is what Known gear is (db/SCHEMA.md). The snapshot (`db/openmidi/data`,
134 brands, 610 devices) is what devices *accept*: a YAML per device
(`data/brands/<brand>/<model>.yaml`: `brand`, `model`, `device_type`, `midi_inputs` /
`midi_outputs`, `midi_channel.instructions`, `pc.description`, and `cc` entries of `name`,
`value`, `min`, `max`, `type`, `description`), named in `data/mapping.json`. It has no notes, no
NRPN (upstream issue #193 asks for it), no Identity Reply bytes, no SysEx, no sources, and nothing
a controller *sends*: none of the MiniLab 3, an MPK, a Launchkey or an APC is in it. Its
`device_type: midi_controller` (17 devices) labels pedals and routers that take CCs (Morningstar's
MC6), its one `daw_control_surface` is REAPER's Realive (software taking commands). So for
controllers the starting point is our own records (`db/gear/`, extended: §7); for gear the pedal
controls, OpenMIDI stays the base it is, and Learn verifies it (§5).

**MIDI Guide** (Pencil Research: https://github.com/pencilresearch/midi, https://midi.guide), a
separate database, is synths' CCs and NRPNs, one CSV per device (`<Maker>/<Device>.csv`, 18 fixed
columns: `cc_msb`, `cc_lsb`, `nrpn_msb`, ..., `orientation`, `usage` in its own range grammar), and
note triggers in a sibling `<Device>.triggers.csv` (11 columns). Also nothing a controller sends
(its Arturia and Novation folders are synths). Its license is CC BY-SA 4.0, which contributors
agree to (its CONTRIBUTING.md): share-alike, so not something to vendor into our Apache-2.0
library. Learn could write its CSV for a synth's verified CCs (open question 11); nothing else
here depends on it.

**A record's starting point** (new keys on a `db/gear` record of `kind: "controller"`, §7):

- `identity`: the Identity Reply's manufacturer, family and model bytes (the MiniLab 3: `00 20
  6B`, `02 00`, `04 04`: `controllers.ARTURIA_ID`, `ARTURIA_FAMILY`, `MINILAB_MODEL`), its USB
  port names (`Minilab3 MIDI`), which port is its main one and which to leave alone (`DIN THRU`
  passes messages out its MIDI jack; `MCU/HUI` mirrors controls as other messages).
- `modes`: how to choose each (Shift + pad 3: DAW), which the record's map is for, and how to
  tell it's in that mode (the MiniLab's bank report after an init; a control's message).
- `init`: what it needs before feedback shows (the MiniLab's `02 02 40 6A 21`), and how it
  answers.
- `sends`: every SysEx the record says is safe to send it, as templates (§7), each with its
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
   editor) and the model bytes, for the record Learn writes, and its four version bytes, the
   firmware a verification is for (§5).
4. Then one of:
   - **A record matches**: "This is an Arturia MiniLab 3. Use Known gear, or check it against
     yours?" Known gear is the quick way. Checking is verifying (§5): the guided flow with the
     record's answers as the expected ones; a step whose messages match is ticked at once, and
     only what differs is asked about (a user program's other CCs, a newer firmware).
   - **A maker we know, a model we don't** (another Arturia): the guided flow learns the
     controls; for feedback it offers the maker's sibling's templates as *candidates*, each to
     be confirmed on the device (§4, "Feedback"), never assumed.
   - **No reply, or no record**: listen-only. The controls are learned completely; feedback only
     as channel messages (§4), and SysEx only if the owner pastes it (§6). Gear that takes MIDI
     and doesn't answer (most pedals) is picked from the library by name instead.

## 4. The guided flow

The panel shows one step at a time, with what's coming in below it as it arrives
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
kind: §10).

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
    the knob (§10: no pickup needed, and the knob can show the gear knob's value).

**7. Name and keep.** The parts it found, in order, named as the device labels them ("Knob 1",
"Pad A1"), each editable. Then, in the editor, **Make gear**: one undoable edit adding the gear to
the rig (as Known gear's `model.apply_template` is). On either, **Save** writes the files of §8:
our record, the OpenMIDI file where it fits, and the report, as the probe wrote
`build/minilab-probe-*.json` and `.log`.

**Keeping it short**: sweeps instead of one step per control; one knob and one pad looked at
closely, the rest assumed alike and only asked about when they differ; nothing asked that a
matching record already says; feedback one test each, then all; steps the owner didn't ask for
(step 0) never shown. A step with nothing coming in for 10 s says "Nothing came in: is it plugged
in, and in the mode you'll play it in?" and offers Skip.

## 5. Verifying a map

**What's checked**: a record of ours (`db/gear/<id>.json`) or an OpenMIDI device
(`data/brands/<brand>/<model>.yaml`, as Known gear converts it: SCHEMA.md "OpenMIDI's devices,
converted"), picked by name or matched by its identity (§3). The owner may tick only the parts
they use; a partial check is kept as one.

**Before any step**, what the map is for and what the device runs, as a verification is only
worth its provenance:

- the **firmware**: the Identity Reply's version bytes when it answers, else asked ("What firmware
  does it run? It's on its About or System page"), shown against the record's `covers`;
- the **mode** and settings the map assumes (`covers`; a controller's `modes`), confirmed or
  corrected: "It's in DAW mode?";
- **who**: a handle the tester picks for the record (a GitHub username, or nothing), kept between
  sessions on that browser; never an email (§8).

**A controller** (what it sends): the guided flow of §4 with the map's answers expected. Each
part's sweep either matches (ticked, no question) or doesn't, and then the difference is the
question: "Knob 3 sent CC 89, the map says 88. Is this the knob you turned?" Feedback is step 6
with the record's templates. Nothing is sent but the inquiry and those templates.

**Gear that takes MIDI** (all of OpenMIDI): Learn sends what the map lists and asks what
happened. First: "Learn will change its presets, blocks and settings as it goes: save anything
you want kept, and start on a preset you don't mind changing." Then, in the map's order, grouped
as Known gear groups them:

- the **channel**: the first message on the map's channel, then the same on another: "Did it
  answer only the first?" (a device in omni answers both: noted);
- **program changes**, when the map lists them: PC 0, 1, 2 (with bank select only as the map
  gives it): "Did presets 1, 2 and 3 load?", which also says how it numbers them;
- each **control** by its kind (`ParsedCc` in `tools/gear_library.nim`): a toggle off then on
  ("Did the delay turn off? On again?"), a trigger once, a choice at two of its values, a range
  at its min, middle and max ("Did <name> move, end to end?"), a list (`Snapshot 1` .. `8`) as
  one question ("Did the snapshots step 1 to 8?");
- each answered yes / partly / no / skip, with a note ("it did something else: the looper
  cleared"); a no can take the right message from the owner ("the manual says CC 99"), which
  Learn sends once, after a confirm, and asks about again (the same rule as pasted SysEx: §6);
- **meanwhile, listening**: anything the device sends back (its program change echoed, a CC per
  snapshot, a tuner's SysEx) is recorded as what it sends, the evidence for `follows` and for the
  proposal's `sends` (§8).

Skipped by default, each offered only one at a time with its own warning: parts whose name or
role says save, store, write, reset, factory, delete, erase, initialize or format, and anything
`assignable` gear lists only as `suggested` (it's not set up on the device yet).

**Which way the messages go.** From the computer to the device: its USB MIDI port, or an
interface's DIN out (Learn sends only to the port the owner picked). Through the pedal, to gear
on the pedal's DIN or TRS out, once Phase 4's relay forwards the editor's messages (editor only).

**The result** is a session: per part, its message and values as sent, the answer and the note,
and what came back; the firmware, mode, who and when; and which map it checked (the record's id,
or OpenMIDI's file and commit). §8 says where it goes.

## 6. Safety

One guard, as the probe's (`refusal` / `formRefusal` in `minilab_probe.swift`), every message
Learn sends goes through: `device_guard.nim` (§9), pure (natively tested, like `known_gear.nim`),
the same in the editor and the page of its own, and the firmware's relay (Phase 4) checks the
same rules on its side.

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
- **Channel messages to a controller**: only the device's own keys back (a note it sent, a CC it
  sent), at values the test needs; never program change or bank select (they change a
  controller's preset or user program), never RPN / NRPN, never a note on a keyboard's key range
  (a controller with its own sound would play it).
- **Channel messages to gear being verified** (§5): only messages the map lists, on its channel
  (and one other, for the channel test), at values inside the entry's `min`..`max`; the
  dangerous names above only one at a time, each after its own confirm; a CC the owner types,
  once, after a confirm; never RPN / NRPN or SysEx the map doesn't give.
- **Rate**: at most 50 messages a second, one test at a time; a verify step's values at least
  300 ms apart, so the owner sees each; a test that's answered "no" isn't sent again.
- **Timeouts**: a step waits 20 s; a session holds the device's ports only while its panel is
  open; Phase 4's listen lease ends 10 s after the editor's last frame, and the pedal plays as
  ever again.
- **Undo**: Learn changes nothing in the rig until Make gear, and that's one edit, undone as any
  other. On a controller, it sets back what it lit (the record's `reset`, else dark), on Stop
  too, and never writes its memory. Gear being verified is changed as the owner was warned (its
  preset and blocks); Learn doesn't try to set it back (it can't know where it was).
- `node sim/device_learn_selftest.mjs` checks the guard against the probe's cases (its
  `checkGuard`: a settings write, a factory reset, a write hidden in a color, a program select,
  a template save, an unknown id, a note on, someone else's SysEx, the inquiry to another port)
  and its own (a verify step outside a map's range, a "Save preset" CC unconfirmed, a typed CC
  sent twice).

## 7. The data model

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
program, not the firmware. Phase 4's listen (a command, an event type, the relay of bends,
aftertouch and SysEx) about 0.5 KB. Nothing else Learn does is on the pedal.

**Where it lives:** the rig (the gear and its `controller` block, compiled into the program),
always; the files of §8; and the editor's own gear (open question 4): a list of learned devices
kept with the editor's rigs, offered in Known gear under "Yours", so a second rig doesn't learn
it again.

## 8. Into the database

**A tested fact's source.** `db/SCHEMA.md`'s source kinds gain **`tested`**: a person ran a
guided test on the device (Learn, or a probe) and said what it did; confidence `high` for a yes,
`medium` for a partly. `capture` stays for what was seen with no test asked (the pedal's MIDI
log, a MIDI monitor). A session is one source:

```json
{"id": "learn1", "kind": "tested", "confidence": "high", "url": "",
 "ref": "Learn on a MiniLab 3, firmware 1.2.1, DAW mode",
 "by": "a-github-handle", "date": "2026-12-28", "firmware": "1.2.1", "mode": "DAW (Shift + pad 3)",
 "tool": "Learn <build id>", "report": "learn-arturia-minilab3-2026-12-28.json",
 "checked": {"record": "arturia_minilab3"},
 "results": [{"msg": "cc 86", "result": "yes"},
             {"msg": "cc 88", "result": "no", "saw": "cc 89", "note": "knob 3 sends 89 in user program 1"}]}
```

- `results` name each fact by its message (`"cc 67 = 0/127"`, `"pc 0..2"`, `"note 36 ch10"`), not
  by our part ids, so one session reads the same against OpenMIDI's file and our record, and
  survives a refresh of the snapshot. `checked` names the map: our record's id, or OpenMIDI's
  `{"openmidi": "line6/helixfloor", "commit": "7f58992"}`.
- `tools/gear_library.nim` reads them: a fact a session confirmed is `high` whatever its own
  source; a denied one keeps its source and is listed, with what was seen, in a new section of
  `db/openmidi-diffs.md` ("Tested on a device"), for a person to settle; Known gear can say
  "tested on a device" per device.
- **A record that only verifies**: `openmidi` naming the device and `sources` holding sessions,
  no `gear`: OpenMIDI's conversion stands, with the results over it (as "A record that only
  changes how a device shows" does with `featured`). So checking an OpenMIDI device needs no
  copy of its map.
- The MiniLab record's `unit` source (the probe, with the owner's answers) becomes `tested`.

**What Save writes**, all from one session, by one writer (`device_record.nim`, §9), each a file
for a person to look at and send:

1. **Our record**, `db/gear/<id>.json`: a new one for a device learned (its sources: the session,
   `tested`; pasted SysEx `forum` or `official` as the owner says, low until a session confirms
   it), or the session added to an existing record's `sources`, or a verify-only record. Added to
   `db/gear/`, `tools/gear_library.nim` checks it (its `PART_LISTS` already has `dials` and
   `faders`; it learns the new keys) and it's Known gear.
2. **An OpenMIDI file**, `data/brands/<brand>/<model>.yaml` and its `data/mapping.json` entry, in
   OpenMIDI's format as their README's template and their CI's `validate_brand_yaml.py` take it
   (`brand`, `model`, `brandName`, `modelName`, `device_type`, `midi_inputs` / `midi_outputs`,
   `midi_channel.instructions`, `pc.description`, `cc` entries with `type` one of `variable`,
   `fixed`, `group`): for a device that takes MIDI, the verified map; for a correction, only the
   entries that change, against upstream's current file (fetched when Save runs, so the diff is
   against what's there now, not the snapshot); for a controller, what it *accepts* (a ring's CC,
   a mode switch) and its ports, `device_type: midi_controller`. `email` is always left out: the
   web form puts the submitter's email into a public issue ("New submission: ..."), and a file
   from Learn shouldn't carry one. Beside it, a short text for the pull request or the form:
   what was tested, on which firmware, by whom, and that the report is attached (their files have
   nowhere to say it).
3. **The proposal's format** (drafted in `db/proposal/`, removed 2026-12-30, in git at 7bd4f49: the superset of OpenMIDI's YAML we mean to offer
   them: db/DESIGN.md): the same file with `sources` (`tested` added to its kinds), `tested`
   (`by`, `firmware`, `date`, `what`: the proposal has it already), per-entry `source` and
   `confidence`, `notes`, `sysex`, `protocols` with `to_device` / `from_device` messages,
   `sends`, `quirks`. Checked by the draft's `tools/validate.py`. Whichever of 2 and 3 upstream
   takes by then is the one sent.
4. **The report**, `learn-<brand>-<model>-<date>.json` and `.log`: the probe's two files,
   generalized and versioned (`icapn_learn_report: 1`): the tool and its build, the date, the
   tester's handle if given, the device's port names and Identity Reply, firmware and mode, the
   map checked, every step's raw recording (timestamped `IN` / `OUT` / `REFUSED` lines, as the
   probe's log), every question, answer and note, and what was inferred. Nothing else of the
   computer's (no other ports, no machine name). Anyone can attach it to a pull request, an
   issue or a forum post, and the inference can be run again from it (`device_learn.nim` reads
   it, natively too), so a reviewer needn't trust the summary.

**What doesn't fit OpenMIDI today**, and how to offer it rather than force it in:

| ours | OpenMIDI | the way in |
|---|---|---|
| sources, confidence, who tested it | none | the proposal's `sources`, `tested`, per-entry `source` (drafted in `db/proposal/`, in git at 7bd4f49) |
| notes (pads, a looper's note map), NRPN | `cc` and `pc` only (NRPN: their issue #193) | the proposal's `notes`, `nrpn` |
| SysEx a device takes (feedback: init, colors, text) | none | the proposal's `sysex` and `protocols` (a file per protocol, messages `to_device` / `from_device`) |
| the Identity Reply's bytes | none | a device field, `identity` (new to the proposal: it serves every device, for recognizing it) |
| what a controller *sends*: a message per physical control, its channel, encoding, range and ends, release, banks and modes | none (a device file is what it accepts) | a file of its own, below |

A controller's outgoing controls aren't a device's accepted CCs with another flag: they're
physical controls, each with a message, an encoding, banks and modes. Offered as **a file per
device in a folder of its own**, `data/controls/<brand>/<model>.yaml` (`identity`, `modes`,
`controls`: `{name, kind: knob | encoder | fader | pad | button, message: {cc | note | pitch_bend
| aftertouch, channel}, encoding, range, ends, release, bank}`, `ignore`, `feedback`: a protocol
reference), keyed by the same brand and model values, with a schema of its own. A separate
folder because of how their pipeline works: `compile_yaml.py` reads only the files
`mapping.json` names (so a file elsewhere is invisible to their site, app and `all.json`), while
their CI validates every changed `data/brands/**/*.yaml` as a device (a sibling file there would
fail for having no `cc`, `pc` or `midi_channel`). MIDI Guide's `.triggers.csv` beside a device's
CSV is the precedent: another direction, another file, its own columns. The example would be the
MiniLab 3 (tested) and the APC-style pads (`akai_pads.json`). It's a second, independent part of
the proposal, after the device-file fields; whether and when is the owner's (open question 5).

**How it fits OpenMIDI's process**, as far as it can without them adopting anything:
contributions there come by pull request to their `staging` branch (merged on to `master` by the
maintainers) or by the web form on www.openmidi.com (posted as a "New submission" issue, which a
maintainer turns into a pull request); CI checks the changed YAML and `mapping.json`. Learn's
file 2 is what either takes; its report is what a reviewer can check against; the standalone
page (§9) is what a contributor without iCap'n can run, and a link to it with the device named
(`learn/?openmidi=<brand>/<model>`) is all their site or a pull request template would need to
point at it. Asking them to link it is the owner's call.

## 9. Running without iCap'n

Learn's work (the flow, the guard, the inference, the files) needs a device and MIDI, not the
pedal, the rig or the compiler. So it's built as a core with no iCap'n in it, which the editor
hosts and a page of its own hosts too.

**Options:**

- **(a) A page of its own in this repo, `web/learn/`**: the same Nim modules compiled with Karax
  as the editor is, a small page around them; Web MIDI only, no pedal, no simulator; published
  on the project's GitHub Pages beside the simulator and the editor (`tools/stage_site.mjs`'s
  `PAGES` gains `['web/learn/index.html', 'learn/index.html']`, `.github/workflows/pages.yml`
  builds it). HTTPS there, which Web MIDI needs. Works in Chrome, Edge and other Chromium
  browsers (desktop and Android); Firefox asks for a site add-on first (as `pedal.js`'s message
  says); Safari has no Web MIDI on the Mac or iOS, and iOS browsers run on Safari's engine, so
  on an iPhone or iPad the route is the Apple app, whose `MIDIBridge.swift` and `midi-shim.js`
  give a page Web MIDI over CoreMIDI: the app bundles `web/learn/` beside the editor
  (`apple/copy_site.sh`) and opens it from its menu.
- **(b) A library others embed**: the core as an ES module (`learn.mjs`: start a session on
  ports, feed it messages, answer its questions, take its files), the guard inside so an
  embedder can't go round it. It falls out of (a) if the core has no UI in it; Nim's JS output
  isn't what others would want to maintain, though, so it's offered when someone asks (OpenMIDI's
  site, say), not first.
- **(c) The Swift probe as a CLI**: Mac only, and written for one device (its guard and its
  SysEx forms are the MiniLab's). Generalizing it would be writing Learn twice. It stays the
  deep tool for a device whose SysEx nobody has mapped (trying forms is what Learn refuses to
  do), and its report moves to Learn's format, so Learn and the writer read it.
- A node CLI was looked at and left: MIDI in node needs a native addon the repo doesn't have, and
  it would ask its questions in a terminal, the probe's weakness.

**Recommended: (a)**, the core built so (b) comes cheap, and (c) kept as it is. The editor stays
the main path; the page is the same panel with the iCap'n parts left out.

| shared (`web/learn/`) | iCap'n only (`web/editor/app/`) |
|---|---|
| `device_flow.nim`: the steps, prompts and their order, contribute and verify | Make gear: the gear into the rig, one undoable edit (`model.apply_template`) |
| `device_learn.nim`: the inference (the classifier, the port rule, banks, the report read back) | the pedal's relay: EVENT 6 today, the listen lease later (Phase 4) |
| `device_guard.nim`: every send | the `controller` block compiled into the program (Phase 3) |
| `device_record.nim`: the files of §8 (our record, OpenMIDI's, the proposal's, the report) | Known gear's "Yours" |
| `learn_view.nim`: the Karax panel | the editor's "What is it?" entry and its port list beside the pedal's |
| `midi_ports.js`: Web MIDI access, ports grouped by device (the part of `pedal.js` that isn't the pedal's) | |
| the library: our records and OpenMIDI's devices, as `tools/gear_library.nim` writes them (a JSON the page fetches when verifying, not the editor's 600 KB compiled table) | |

The page says what it is in a line ("from the iCap'n project; needs no pedal") and its files
carry no iCap'n concept except file 1, which is offered as "for iCap'n's gear library" among the
others. It runs on one device at a time; a session left open holds that device's ports only.

## 10. Devices iCap'n doesn't support directly

**Data only** (Learn and a record, no firmware change, once Phase 3 is in):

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

## 11. Phases

1. **Learn, controls only, in the editor and on its own page** (no firmware change). The shared
   core in `web/learn/` (§9): the port list and picking a device; the baseline, the inquiry and
   matching records (`identity` on `db/gear/arturia_minilab3.json` and `akai_pads.json`); steps
   0..5 and 7; the inference in `device_learn.nim` (pure: recordings in, gear JSON and questions
   out), the guard in `device_guard.nim`, the report (file 4) in `device_record.nim`. In the
   editor: the panel in `main/learn.nim` ("What is it?" > Learn), the ports beside `pedal.js`'s, Make
   gear, through the pedal over today's EVENT 6; feedback only as the existing dialects
   (`controller: "akai"` when the owner says its pads took Akai's colors, `"minilab3"` when the
   record matched). The page: `web/learn/index.html`, staged at `learn/`, in the Apple app. Save
   writes our record and the report. Already useful: any controller's knobs, faders and pads as
   dials, faders and pads a rig plays, and a record anyone can make without a pedal.
2. **Verify, and the database's files** (no firmware change): §5 for controllers and for gear
   that takes MIDI, with its guard rules; the `tested` source kind in `db/SCHEMA.md`,
   `tools/gear_library.nim` (results over a fact's confidence, "Tested on a device" in
   `db/openmidi-diffs.md`, verify-only records) and the proposal's draft (its schema's source kinds,
   `identity`); files 2 and 3 in `device_record.nim`, a correction diffed against upstream's
   current file; the MiniLab record's `unit` source moved to `tested`; the probe's report in
   Learn's format. Drafting `data/controls/` in the proposal's draft (schema, validator, the MiniLab 3
   and APC pads) with it, for the owner to send when they choose.
3. **Feedback as data**: the `controller` object, the expander and policies in
   `controllers.nim` and `player.nim`, `H_CONTROLLERS`' feedback block, a program format bump,
   EVENT 14 a bit per controller; the MiniLab and Akai moved to records, byte for byte; step 6
   in Learn, with templates from records, siblings and pasted messages (on the page too: its
   feedback tests need no pedal, only the record).
4. **Listen through the pedal** (editor only): SysEx `LISTEN` (on with a lease, relay only or
   relay and play) and EVENT 15 (a raw message: its port, its length, up to 64 bytes a frame,
   longer SysEx in parts), `stream.add_raw`, the relay of bends, aftertouch and SysEx not ours in
   `io_core`; messages from the editor to the device (and to gear on the pedal's outs, for §5)
   through the pedal's guard. On the ESP32-S3 in gear mode, over BLE.
5. **Value feedback and new message kinds** (§10, "Needs code"), as devices that need them come.

**Tests:**

- `tests/test_device_learn.nim` (or in `test_editor_model`): the inference on recorded sessions,
  natively: the probe's own logs (`build/minilab-probe-2026-12-26-3.log` must give
  `arturia_minilab3.json`'s gear exactly, including choosing CC 14 over the MCU port's pitch
  bend), and made-up ones for each encoding, a pot's ends, latching pads, a bank invisible to
  the host, two knobs on one CC, a jittering fader in the baseline. A report written and read
  back gives the same result.
- `node sim/device_learn_selftest.mjs` (Chrome, as `editor_minilab_selftest.mjs`): fake devices
  behind fake Web MIDI ports (the probe's `--fake` MiniLab, ported: its made-up controls, one of
  each encoding, ports that answer the inquiry and ports that don't, a DIN THRU it must never
  send to), driven through the panel with scripted answers; the guard's cases; Make gear and
  Undo; the rig then played on both engines with the fake device as `minilab_selftest.mjs`
  plays its fake.
- `node sim/learn_page_selftest.mjs` (Chrome): the page of its own with the same fakes and no
  pedal: a session to its files, our record checked by `tools/gear_library.nim`, the report
  read back to the same gear.
- Phase 2: a fake modeler (it takes a map's CCs, changes its state, echoes a program change)
  verified through the panel with scripted answers, a no among them; the guard's verify cases;
  `gear_library.nim` on a record with sessions (a confirmed fact high, a denied one in the
  diffs); file 2 through the checks of OpenMIDI's `validate_brand_yaml.py` (run from a pinned
  copy in the test, not vendored) and file 3 through the proposal draft's `tools/validate.py`.
- Phase 3: `test_rules` and `sim/minilab_selftest.mjs`, `sim/pad_controls_selftest.mjs` unchanged
  in what they expect; a fake Launchkey-like device (channel-message colors, its own palette) in
  `device_learn_selftest`.
- Phase 4: `node sim/device_listen_selftest.mjs` (both engines: a bend, aftertouch and a SysEx
  relayed, the rig not playing them in relay-only, the lease ending, the guard on the pedal).

## Open questions for the owner

1. **Which device next, and which to verify first?** Learn is only shown working on a second
   controller: one you have or want (the MPK mini IV, a Launchkey, a knob box)? And for verify,
   your own gear first (the TH-U, the Helix, the Pocket Master: db/SOURCING.md §4), whose
   OpenMIDI maps and ours disagree in places (`db/openmidi-diffs.md`)?
2. **The Device Inquiry to an unknown device**: send it by default (the pedal already sends it
   to everything every 3 s while a rig plays a controller), or ask first each time?
3. **Pasted SysEx and typed CCs**: should Learn let you paste a message from a manual, or type
   the CC a manual gives where a map's is wrong, and try it (guarded, confirmed, once, marked
   unverified until it works), or should only records in `db/gear` (reviewed in the repo) bring
   messages?
4. **Your learned gear**: only in the rig and as a file, or also a list the editor keeps
   ("Yours" in Known gear) for every rig?
5. **Upstream**: the proposal (db/DESIGN.md) offers OpenMIDI richer device files; what a
   controller sends would be a second part, a folder of its own (`data/controls/`, §8). Offer
   both together, the controls part only once the device fields are in, or keep controllers in
   `db/gear` only? And are verified corrections sent as plain OpenMIDI files now (they fit today),
   ahead of the proposal?
6. **Feedback as data (Phase 3) now, or with the third controller?** It's firmware churn (program
   format bump, protocol bump) that changes nothing for the MiniLab and the MPK; it pays off once
   a device that isn't either needs feedback.
7. **Gear mode on the pedal**: learning a device plugged straight into the pedal, with no
   editor reachable (RP2040), would need a capture kept in flash across the restart into
   computer mode. Worth it, or is "plug it into the phone or computer to learn it" enough?
8. **Knobs the pedal can set** (rings, motor faders): wanted? It's a new behavior (no pickup,
   the controller showing the gear knob's value), not only a learned fact.
9. **Names in code**: rename MIDI Teach's code (`ui/learn.nim`, `rules/learn_table.nim`,
   `sim/learn_selftest.mjs`) to `teach`, so "learn" means this alone?
10. **The page of its own**: its name outside the editor ("Learn" says little without iCap'n
    around it: "MIDI device check"?), and is it published at `learn/` on the project's Pages
    now, or once the repo is public again before a release?
11. **Verifying gear sends it messages**: Learn changes a modeler's preset and blocks as it checks
    them (after a "save first" warning, the save / reset names skipped). Fine, or verify gear only
    by listening to what it sends (no sends at all)? And who is named in a session's `by`: a
    handle you choose, or nobody? Should Learn also write MIDI Guide's CSV for a synth (its data
    is CC BY-SA, so contributions only, never vendored)?
