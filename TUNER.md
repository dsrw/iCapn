# The tuner

The pedal has a chromatic tuner on its own screen. It has no audio input: something
that hears the instrument tells it the pitch over MIDI, either the app's tuner (an
AUv3 audio unit for AUM, Loopy Pro and the like) or a modeler that sends its own
tuner (Fractal's). There's nothing to set: it shows the nearest note, in sharps, and
how far off it is, so any tuning just works (E♭ standard reads D#, G#, C#, F#, A#, D#).

FIRMWARE-CHANGES 72 and 74 have the firmware's side, and SYSEX.md "The tuner" the messages.

## On the pedal

**Opening it.** Any of these opens it, and the same ones close it:

- **a Tuner switch**: Controls > a switch > Mode > tuner. It sends no MIDI, and it's
  lit while the tuner's up. In the editor, a switch whose step is "Toggle the tuner"
  (the Pedal's Tuner) is that switch.
- **a step** on the Pedal's built-in toggle `tuner` (`dsl/SCHEMA-V1.md` §4): Turn on,
  Turn off or Toggle, from any switch, event or timer. Conditions and lights read it
  ("the tuner is up").
- **Setup > Tuner** in the pedal's menus.

Leaving its screen closes it: a click of the encoder, the hold, or the Tuner switch
again. It goes back to the screen it came from. The switches keep working while it's
up (that's how a Tuner switch closes it; it also means the LEDs don't show flat or
sharp).

**Its own steps.** The Pedal's Tuner has a When it opens and a When it closes
(`gear.pedal.tuner`'s `do_on` and `do_off`, `dsl/SCHEMA-V1.md` §4; in the editor,
the Screen panel's Tuner). They run once each time it opens or closes, whichever of
the ways above did it, so a switch that mutes everything and opens the tuner can
leave the unmute to When it closes: closed by a click, the hold or the menus, it
still unmutes. Not for the tuner as it is when the pedal starts or a rig arrives.

**A device with no screen.** The editor doesn't offer the tuner for a rig drawn for a
device with no screen of its own (a headless DIY board): nothing to show it on
(ADVANCED-EDITOR.md, "Layout"). What a rig already has of it stays, with a note.

**The screen.** The note (D#2: the octave when the source gives it), the cents
("-4 cents"), a needle on a strip (±50 cents across it, amber off, green within ±2
cents), and below it a strobe: stripes that drift right when sharp and left when
flat, faster the further off (4 pixels a second percent), and stand still when in
tune. With nothing heard it says "Play a note".

**What it reads, only while it's up.** While it's closed, the pedal reads none of
this: one check per message, pitch bends aren't even queued, and PITCH is dropped
(never answered) at the cost of comparing its first bytes.

- **PITCH**, our own SysEx reading (SYSEX.md, protocol 13), what the app's tuner
  sends: `F0 7D 49 43 2C 00 <note> <cents lo> <cents hi> <check> F7`, the note as a
  MIDI number (0..127, A4 = 69: so it has the octave) and the cents in hundredths, 14
  bits offset binary (8192 in tune, ±81.91 cents; past ±50 it's the next note's). With
  no note and cents (`F0 7D 49 43 2C 00 <check> F7`) it's no pitch: "Play a note".
  E♭2 four cents flat is `F0 7D 49 43 2C 00 27 70 3C 0C 40 05 7A 0F F7`. Each frame is
  the whole reading, so nothing else can change what it says.
- **A note and a 14-bit pitch bend**, for other pitch-to-MIDI trackers (ThumbJam, Jam
  Synth, MIDI Guitar), on any channel and any input: the pitch is the note plus the
  bend at MIDI's default bend range, ±2 semitones, so a tracker can split it either
  way (D#2 four cents flat is note 39 with bend 8028, or note 40 with bend 3932). A
  note off for the note showing, or 1.5 seconds with nothing new, is "Play a note".
  Each channel keeps its own note and bend (the one heard last shows), so a channel
  per string can come later; a bend moves only its own channel's note.
- **Stray notes.** Other notes come in on the same cable: Loopy Pro's pad colors (on
  every channel: `PADS.md`), a keyboard. Ports and channels can't tell them from a
  tracker's (Loopy and the app's tuner share the iPhone's one USB connection), so:
  - once a SysEx reading (PITCH, or Fractal's) has been heard, notes and bends are
    ignored until the tuner closes: with the app's tuner, stray notes change nothing;
  - before that, once any channel has sent a bend, a note on a channel that never has
    is held but not shown (pads and keys don't bend; trackers do). A stray note on the
    tracker's own channel still takes its next bend: note + bend can't do better.
- **Fractal's tuner message** (Axe-Fx III, FM3, FM9, with "Send Realtime Sysex" on; it
  comes from their MIDI Out jack): `F0 00 01 74 <model> 11 nn ss cc F7`, the note
  `nn` (0..11), the string `ss`, the cents `cc` (63 = in tune, offset binary). The
  pedal only ever receives it. Fractal's document ("Axe-Fx III MIDI for 3rd Party
  Devices", rev 1.4) doesn't say which note 0 is; the pedal takes it as A (then A#, B,
  C, ...), as the community AxeFxControl library does: a fact taken from it, no code.
  **Unconfirmed:** that "0 = A" traces to the Fractal wiki's page on the older Axe-Fx
  II tuner message (a different message, its strings the other way round), so it
  needs checking on a real Axe-Fx III / FM3 / FM9 (`db/BROWSER-PASS-2026-12-18.md`).
  It has no octave, so the note shows alone ("D#").

**Telling the app.** Each time the tuner opens or closes, however it happened, the
pedal sends TUNER (`F0 7D 49 43 48 00 01 <check> F7` opening, `... 00 00 ...`
closing: SYSEX.md, protocol 12) on every output: USB, the radio, and DIN where it has
its own wire. The app's tuner listens for it.

## The app's tuner (AUv3)

`apple/iCapnTuner` is an Audio Unit extension in the iCap'n app (iPhone, iPad and Mac):
**iCap'n Tuner**, by ICap (it was "iCap'n"; the tuner and the bridge below; the app's
other plugin, **iCap'n**, is the firmware as a MIDI plugin: `apple/PLUGIN.md`). It's a music effect (`aumf`: an audio effect that takes MIDI in) with a
MIDI output named "Tuner". Its code is `apple/TunerKit`.

- **Closed** (the start, and whenever the pedal says TUNER closed): bypassed. The audio
  goes through untouched and nothing is analyzed or sent; its detecting thread sleeps.
  It reads its MIDI input only for TUNER.
- **Open:** it detects the pitch of the first channel it hears, about 25 times a second
  over a 2048-sample window (43 ms at 48 kHz), off the audio thread, and sends each
  reading on its MIDI output as PITCH: the note and its cents. A gap of a few readings
  while a note sounds sends nothing (the pedal keeps showing it); about 0.3 s with no
  pitch, and every reading after that while nothing sounds, sends no pitch. When the
  pedal says closed it sends no pitch once more. (Before protocol 13 it sent a note and
  pitch bend, which a stray note on the same cable could throw off.)
- The audio always goes through untouched: it never mutes. Mute in the host (or with a
  step that mutes your amp) if you want silence while tuning.

**Pitch detection** is YIN, implemented from the paper: A. de Cheveigné and H.
Kawahara, "YIN, a fundamental frequency estimator for speech and music", J. Acoust.
Soc. Am. 111 (4), 2002, pp. 1917-1930 (its difference function, cumulative mean
normalized difference, absolute threshold 0.15 and parabolic interpolation). It
looks for 60 Hz to 1.5 kHz. Silence (RMS below 0.003) and noise give no reading. Its
tests (`swift test` in `apple/TunerKit`) check sines across the range and A4 = 440
within half a cent, E♭2 (77.78 Hz) a few cents off and every string of E♭ standard,
as sines and as a plucked-string-like tone, within 1 to 1.5 cents, and noise and
silence give nothing; PITCH as the firmware makes it, both ways; and the audio unit
rendered in-process: nothing sent while closed, nothing but PITCH once open (note 39,
-400 ± 60 hundredths for E♭2 four cents flat, more than 15 a second), no pitch on
closing, the audio unchanged throughout; and the same with the host's MIDI left out (as
in Cubasis), TUNER coming over the bridge and PITCH going to the pedal over it.

A real string's upper partials run slightly sharp (inharmonicity), which pulls a
time-domain method like YIN a little sharp on low wound strings: about a cent at most
on a typical set. Fine for tuning by ear; a strobe tuner reading the fundamental alone
is the reference if it matters.

### Setting it up in AUM

1. Add the guitar's input channel, and on it, as an effect, **iCap'n Tuner** (under
   Audio Unit Extensions, ICap). Put it first, before anything that changes the pitch.
2. In AUM's MIDI routing matrix:
   - the pedal's output (`iCap'n MIDI Controller`, or the radio's Mate) → iCap'n
     (so it hears TUNER);
   - iCap'n's MIDI output ("Tuner") → the pedal's input.

   The bridge (below) hears TUNER and sends PITCH itself, so neither is needed. AUM
   passes SysEx, so either way works; both at once is harmless.
3. Give a switch on the pedal the Tuner mode (or a step on the Pedal's tuner), press it,
   and play a string.

### Setting it up in Loopy Pro

1. On the input's channel strip (or the bus the guitar goes through), add an effect:
   **iCap'n Tuner**.
2. In its MIDI routing (the audio unit's MIDI input and output): the pedal's MIDI
   into iCap'n, and iCap'n's MIDI output ("Tuner") to the pedal (or neither: the bridge does both).
3. As in AUM: open the tuner from the pedal and play.

Neither has been tried on a real iPad with the pedal yet.

### Cubasis

Cubasis drops SysEx, so there the plugin works through the bridge: add **iCap'n Tuner** as an
insert effect on the guitar's audio track, and nothing needs routing for the tuner; the
rig's controllers are at SysEx in its window (the pedal says which they are). Not tried yet:
"Testing the bridge" below is the first check.

## The bridge: the pedal and your gear, past the host

Cubasis passes notes and CCs between the pedal and other MIDI gear on the iPhone, but drops
all SysEx (Steinberg's staff said so in 2021; a user found its MIDI Thru dropped it in 2024).
The pedal needs SysEx both ways with a controller: it sends a MiniLab 3 its screen text,
popups and pad colors (Arturia's `F0 00 20 6B ...`), and asks controllers who they are with
a Device Inquiry (`F0 7E 7F 06 01 F7`) whose Identity Replies have to come back (PADS.md);
and the tuner's TUNER and PITCH are SysEx too. So the plugin carries them itself, with a
CoreMIDI client of its own (an app extension may have one; it can't make virtual ports, and
needs none).

**The pedal's two ports.** Over USB the pedal has its main port ("iCap'n MIDI Controller":
the rig's MIDI, the editor, TUNER) and **iCap'n Controllers** (cable 1): everything it sends
the controllers the rig plays (a MiniLab 3's SysEx, an MPK's pad colors, the Device
Inquiry); it hears controllers on either. The bridge passes controller traffic to and from
the Controllers port. A pedal with one port (older firmware, the radio's Mate "Midi Mate", a
board with one) has it all on that port, and the bridge uses it.

**A row a device.** The plugin's window lists the gear it finds, each **None | SysEx | All**:

- **None**: nothing passed. The host carries it.
- **SysEx**: SysEx both ways between the device and the pedal's Controllers port: the
  pedal's to every port of the device but a thru, the device's to the pedal. Notes, CCs,
  clock: never; the host carries those, and doubling them would play every note twice.
- **All**: every message both ways, for a device the host routes nothing of (route it
  anyway and every note and knob turn arrives twice). A device's DAW or DIN ports (a
  MiniLab's MCU/HUI and ALV) still get and give SysEx alone.

Gear is hardware, a CoreMIDI device each (a MiniLab's several ports are one): other apps'
virtual ports, the network session and the IAC bus are left alone, and so is a thru port (a
name with "thru": a MiniLab's "DIN THRU" goes out its MIDI jack to whatever's plugged in
there). The pedal isn't listed. Gear comes and goes (a hub replugged): the bridge follows
CoreMIDI's setup changes, listening to each new port.

In every mode:

- our frames (`F0 7D`, our manufacturer ID: SYSEX.md) never go to other gear. The plugin
  reads them from every port of the pedal: TUNER opens and closes its tuner, so in Cubasis
  the tuner works with nothing routed to it; CONTROLLERS (below) says the rig's controllers;
- PITCH goes to the pedal's main port directly, and on the plugin's MIDI output as before;
- SysEx split across packets is put back together before it's passed on, and sent in runs
  of at most 252 bytes (hardware has taken 256-byte packets: AUM's note on SysEx to
  hardware). In All, a message split across packets is passed whole too.

**Which are the rig's.** The plugin asks the pedal CONTROLLERS (SYSEX.md: each controller
the rig plays, its dialect and name) on the Controllers port (else its one port): when it
finds the pedal, when the ports change, and every 10 s. A device is the rig's when one of its
ports is named for a controller, as the editor matches a port (`thru_by_default`,
`web/editor/app/main/pedal_connect.nim`): both names squashed to lowercase letters and
digits, the gear's (3 or more) inside the port's, or "minilab3" in it for a MiniLab 3; never
a port with thru, mcu, hui, alv or din in it. The rig's are listed first, "In the rig" and the
gear's name under them. A pedal that doesn't answer (older firmware, not connected, or three
asks in a row with none): nothing marked.

**The first mode** is just the one selected when the plugin first sees a device with the pedal
saying which are the rig's: SysEx for the rig's controllers, None for the rest. It's kept as a
pick is, and the rig changing later moves no device's mode (a controller added to the rig is
marked, and set by hand). Till the pedal has said, a new device shows None and nothing's kept.
Every mode is kept by the device's name: the plugin's, not a song's, for every instance. Every instance in a host shares one bridge, so two tracks with the plugin still pass
each message once. The window's ⓘ says what each mode does.

**Twice is harmless.** A host that passes SysEx itself (AUM, with the Controllers port routed to
the MiniLab, or the plugin's MIDI output routed to the pedal) delivers those messages twice: a
Device Inquiry gets two replies, screen text and pad colors are drawn twice the same, TUNER
twice is the same state. PITCH twice is the same reading twice: each frame is the whole
reading, and the pedal shows each as it comes (`tuner.pitch`, `src/icaptain/tuner.nim`). If
the host's path lags by more than a reading (40 ms), an old reading can show for that long;
both paths end on the same frame, so it settles. The host's path stays because it's what
works where the bridge can't. Set a device None where the host passes SysEx if you'd rather it
did it alone. There's no loop: the bridge passes only between the pedal and hardware, and the
pedal echoes no SysEx (its USB thru is channel messages). In All on a pedal with one port and
USB thru on, a device gets its own notes and CCs back from the pedal (harmless to a controller
that doesn't echo them; turn thru off otherwise).

**What only a phone can tell.** Shipping AUv3s (RouteMIDI, MIDI Tools' Route, Wotja) send
to hardware from their own CoreMIDI client, so sending should work. Whether a plugin can
also receive from hardware (`MIDIPortConnectSource` in an app extension), and SysEx that
way, has no public evidence either way. CoreMIDI also goes quiet while a process is
suspended: the plugin lives as long as its host has it loaded and is running (Cubasis keeps
running in the background while it plays audio). The test screen answers both.

**If receiving from hardware doesn't work** (the plan, not built): the sending half still
does, so the pedal would encode its controller messages (screen text, popups, pad colors,
the Device Inquiry, TUNER) as CCs on a private channel, which Cubasis does pass to the
plugin's MIDI input (the pedal routed to the guitar track). The plugin would decode them and
send the SysEx to the gear itself, and PITCH to the pedal directly. Replies couldn't come
back that way, so the pedal would take its controller as not answering and keep refreshing
the pads' lights, as it does with any host that passes no SysEx (PADS.md).

### Testing the bridge

The plugin's window has a **Bridge test ▸** button under the list. It opens the test: Run
test lists every MIDI port the plugin sees (and whether it's listening to each), sends a
Device Inquiry to every piece of gear and HELLO to the pedal (answered INFO: SYSEX.md), and
lists the answers with when and where they came from. MiniLab text puts "iCap'n bridge" and
the time on a MiniLab's screen: the sending half alone. From Run test on, a ♥ line every 5
seconds says what came and went since the last, whether the host was rendering audio ("audio
N cycles"), and whether it's in front or in the background. Copy log copies all of it.
"Send with" picks CoreMIDI's way of sending: event lists (the default) or packet lists, in
case one doesn't reach the gear.

1. Build and install the app on the iPhone (Xcode, a team set under Signing for both
   targets, iCapn and iCapnTuner: apple/README.md), and open it once, so iOS registers the
   plugin.
2. The pedal and the MiniLab 3 on the hub into the iPhone, as usual. Open Cubasis.
3. On the guitar's audio track, add **iCap'n Tuner** as an insert effect (Audio Unit effects,
   ICap), and open its window. The list should have the MiniLab at SysEx, "In the rig" under
   it, and the line under the list name the pedal and its Controllers port.
4. **In front:** tap Bridge test ▸, then Run test. Within a second, Answers should show
   `INFO: "iCap'n", protocol ..., firmware ...` from the pedal and `Identity Reply: Arturia
   (00 20 6B) ...` from the MiniLab. Tap MiniLab text and look at the MiniLab's screen.
   Press a few of the pedal's switches and turn a MiniLab knob; wait for two ♥ lines.
5. **In the background:** start Cubasis playing (with its background audio setting on), and
   go to the Home Screen for about a minute. Meanwhile, press the pedal's switches (one that
   changes the MiniLab's screen, if the rig has one), and open the pedal's tuner and play a
   string. Come back to Cubasis and open the plugin's window.
6. Copy log, and paste it to us.

What it means:

- **"MIDI client: made (OSStatus 0)"**: the plugin may use CoreMIDI. Any other number (say
  -10844, kMIDINotPermitted): not in this host, and nothing of the bridge can work there:
  tell us the number.
- **Sources "listening"**: connecting to the gear worked. "not listening (OSStatus n)":
  connecting was refused, so receiving can't work (the fallback above).
- **INFO and an Identity Reply under Answers**: receiving from hardware works, SysEx both
  ways. The bridge does the whole job.
- **Device Inquiry "sent", no answers, and ♥ lines saying "SysEx in 0" and "other MIDI in 0
  bytes" while you pressed switches**: receiving from hardware doesn't work in a plugin. If
  MiniLab text showed on the MiniLab's screen, sending does: the fallback above is the plan.
- **Nothing on the MiniLab's screen either**: try Send with: Packet lists, and MiniLab text
  again. If that doesn't show either, sending from the plugin doesn't work in this host.
- **♥ lines every 5 seconds while it was away**, after "the host is in the background", with
  counts above 0 when you pressed switches: it keeps working with Cubasis in the
  background. A gap in the ♥ lines from "the host is in the background" to "the host is in
  front": the plugin was suspended, and the bridge works only with Cubasis in front (or
  playing: "audio N cycles" says whether it was).
- **"TUNER opened" in the log, and the pedal's tuner showing the string**: the tuner works in
  Cubasis through the bridge.
- **Cubasis doesn't list iCap'n among its insert effects**: it's a music effect (`aumf`, an
  effect with MIDI in); tell us. A plain audio effect (`aufx`) would do with the bridge,
  since TUNER comes over it.

## Licenses

Our code is MIT. The tuner uses no library: YIN is implemented from the paper above,
and the AUv3 uses only Apple's frameworks (AudioToolbox, AVFoundation, Accelerate).
Fractal's message format is from Fractal's published document; its note numbering is
a fact read from AxeFxControl (GPL-3.0), with no code taken. Nothing derived from
Csound's ptrack, AudioKit's or Soundpipe's pitch trackers, or any GPL or LGPL code.

## Where it is

- `apple/TunerKit`: the plugin. The detector (`PitchDetector.swift`), PITCH and TUNER
  (`TunerMIDI.swift`), the audio unit (`TunerAudioUnit.swift`), the bridge
  (`SysExBridge.swift`: the rules, behind a MIDI layer the tests fake; `BridgeDevices.swift`:
  the modes, CONTROLLERS, the rig's rule; `CoreMIDILayer.swift`, `UMP.swift`, `BridgeHub.swift`:
  the kept modes, the asking) and its test screen's log (`BridgeMonitor.swift`);
  `apple/iCapnTuner/PluginViewController.swift` makes the unit and draws its window.
- `src/icaptain/tuner.nim`: the reading (PITCH, note + bend, Fractal's), idle, the names.
  `sysex/codec.nim`: `CMD_PITCH`, `pitch_frame`.
- `src/icaptain/engine.nim` (`Engine.tuner`, the Tuner switch), `io_core.nim` (MIDI in
  to it, `tell_tuner`: TUNER out), `ui_core.nim` (the screen opening and closing, the
  strobe), `ui/render.nim` (the screen), `ui/model.nim` (Setup > Tuner).
- Programs: `PV_TUNER` and `OP_SET_TUNER` (`rules/program.nim`, `runtime.nim`,
  `compiler.nim`), the Pedal's part (`rules/parts.nim`, `v1.nim`), the standard switch
  (`rules/document.nim`).
- Tests: `tests/test_tuner.nim` (in `test_all`), `tests/test_rules.nim`,
  `tests/test_editor_model.nim`, `node sim/tuner_selftest.mjs` (both engines: a Tuner
  switch, TUNER, the needle, Fractal's message, PITCH with stray notes on every channel
  between the readings), `swift test` in `apple/TunerKit` (the bridge too, on a fake MIDI
  layer: our frames kept from other gear, the Device Inquiry fanned out, replies to the
  pedal, None, SysEx (notes and CCs never) and All (everything, a DAW port SysEx only), split
  messages put back together, the Controllers port and the one-port pedal, CONTROLLERS asked,
  answered and read, the rig's rule, the defaults and the modes kept, ports coming and going,
  the test screen's test; `ICAPN_COREMIDI_TEST=1` adds the CoreMIDI layer on this
  Mac's CoreMIDI, to and from virtual ports the test makes).
