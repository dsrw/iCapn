# The tuner

The pedal has a chromatic tuner on its own screen. It has no audio input: something
that hears the instrument tells it the pitch over MIDI, either the app's tuner (an
AUv3 audio unit for AUM, Loopy Pro and the like) or a modeller that sends its own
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

**The screen.** The note (D#2: the octave when the source gives it), the cents
("-4 cents"), a needle on a strip (±50 cents across it, amber off, green within ±2
cents), and below it a strobe: stripes that drift right when sharp and left when
flat, faster the further off (4 pixels a second per cent), and stand still when in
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
- **Stray notes.** Other notes come in on the same cable: Loopy Pro's pad colours (on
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
**iCap'n: Tuner**, by ICap. It's a music effect (`aumf`: an audio effect that takes
MIDI in) with a MIDI output named "Tuner". Its code is `apple/TunerKit`.

- **Closed** (the start, and whenever the pedal says TUNER closed): bypassed. The audio
  goes through untouched and nothing is analysed or sent; its detecting thread sleeps.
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
closing, the audio unchanged throughout.

A real string's upper partials run slightly sharp (inharmonicity), which pulls a
time-domain method like YIN a little sharp on low wound strings: about a cent at most
on a typical set. Fine for tuning by ear; a strobe tuner reading the fundamental alone
is the reference if it matters.

### Setting it up in AUM

1. Add the guitar's input channel, and on it, as an effect, **iCap'n: Tuner** (under
   Audio Unit Extensions, ICap). Put it first, before anything that changes the pitch.
2. In AUM's MIDI routing matrix:
   - the pedal's output (`iCap'n MIDI Controller`, or the radio's Mate) → iCap'n: Tuner
     (so it hears TUNER);
   - iCap'n: Tuner's MIDI output ("Tuner") → the pedal's input.
3. Give a switch on the pedal the Tuner mode (or a step on the Pedal's tuner), press it,
   and play a string.

### Setting it up in Loopy Pro

1. On the input's channel strip (or the bus the guitar goes through), add an effect:
   **iCap'n: Tuner**.
2. In its MIDI routing (the audio unit's MIDI input and output): the pedal's MIDI
   into iCap'n: Tuner, and iCap'n: Tuner's MIDI output ("Tuner") to the pedal.
3. As in AUM: open the tuner from the pedal and play.

Neither has been tried on a real iPad with the pedal yet (TODO.md).

## Licences

Our code is MIT. The tuner uses no library: YIN is implemented from the paper above,
and the AUv3 uses only Apple's frameworks (AudioToolbox, AVFoundation, Accelerate).
Fractal's message format is from Fractal's published document; its note numbering is
a fact read from AxeFxControl (GPL-3.0), with no code taken. Nothing derived from
Csound's ptrack, AudioKit's or Soundpipe's pitch trackers, or any GPL or LGPL code.

## Where it is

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
  between the readings), `swift test` in `apple/TunerKit`.
