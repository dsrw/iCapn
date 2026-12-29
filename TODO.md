# TODO

Larger items still to do. Small gaps in finished work are listed in the docs
for that work (e.g. `OVERNIGHT.md`, `CLAUDE.md`).

## Flash: link-time optimization (later)

17.6 KB more off the app (measured 2026-12-29, after FIRMWARE-CHANGES 101's 75 KB):
`-flto` on the Nim and LVGL sources and `-flto -Os` at the link. Not the SDK's
sources: LTO there breaks the SDK's `--wrap` of `puts` and the like. GCC keeps the
per-file `-O3` (`csource/CMakeLists.txt`'s hot files) through LTO. It passed the
pages, live state, saved rigs, tuner and MiniLab selftests on the emulator, and
`emu_bench`'s MIDI counts matched, with about 6% fewer instructions. Before it ships: inlining across modules
can reorder accesses to memory the two cores share, where a call used to be a
barrier, so it needs every selftest dual-core (the default) and a session on the
real pedal.

## Labels and the feedback area

- Switch labels on the main screen show only 4 characters, so programs need
  short names.
- Add a feedback area with a larger font. It replaces the MIDI log, either
  for a few seconds or permanently if the user chooses. It's used for param
  editing and for messages like "Fender Champ: On", where long names fit.
- Set conventions for when the user doesn't give a short name:
  - Short names for well-known gear: Tube Screamer → "TS", Big Muff → "MUFF".
  - Generic numbered names when there's nothing better: "DST1", "DST2" for two
    distortions.
  - Decide where the table of known gear lives: the compiler, the editor or
    the presets.

## Visual rules editor

The design is settled in `ADVANCED-EDITOR.md`: forms for the rig (effects,
groups, scenes), the pedal drawn as it is with lines for who uses what, and a
side panel of sentence-like steps with patterns that unfold in place. Built in
Nim with Karax (`web/editor/app/`), on schema v1; the Blocks tab is gone. Still
to come: conditions in steps, and the firmware's pages and status band
(`FIRMWARE-CHANGES.md`).

## Rules per switch, not global

Today a stored rules program takes over every switch, the encoder and the
expression pedals. Instead, "advanced" means "the on-pedal editor can't show
this switch's setup":

- The external editor (web, and later the visual editor) works on the whole
  pedal. On upload it splits it: each switch whose setup fits the standard
  config is sent as a standard switch, however it was built. The rest go into
  the rules program and are marked advanced.
- Advanced can't be turned on from the pedal. It's set only by an upload.
- The external editor shows a Standard/Advanced badge per switch that updates
  as you edit, and says when an edit tips a switch over.
- On the pedal, an advanced switch's settings are replaced by a note that it's
  set up in the editor; only the long and short names stay editable.
- A one-way "disable advanced" on the pedal, behind an "are you sure?" prompt,
  turns it back into a default standard switch (names kept). The pedal ignores
  that switch's part of the rules program from then on.

Names: the *pedal editor* is the on-device one; the *advanced editor* is the
web one (and later the visual one).

Decided:

- If advanced switch B watches or changes switch A, A stays standard. The rules
  program reaches A through a bridge: it reads A's live state (on/off, or the
  value for Cycle/Step) and can set it, which makes the config engine act as
  if A had been pressed, so A sends its own MIDI and shows its own colors.
  The bridge goes by switch number and state only, so editing A's settings on
  the pedal needs no recompile. A's settings show "Used by SW3 (advanced)",
  and a change that breaks B's references (e.g. A disabled) gets a warning.
- One config document for the whole pedal. Standard switches are in the form
  the pedal editor understands; advanced switches carry their rules source in
  the same document, which the pedal editor keeps but doesn't read. The
  compiled program is a cache, stamped with a hash of the advanced part, so
  the pedal can tell when they disagree. The pedal never runs the compiler.
  This merges `controls.json` and the DSL: the DSL becomes a superset of the
  standard switch config.
- Needs SysEx read (and whole-document write) commands.

Design note: `UNIFIED-CONFIG.md` (draft, for review before any code).

## Basic editor improvements

Agreed, all without rules:

- More than one extra message per switch (the config already holds a list; the
  editor shows only the first).
- Custom on/off values instead of 127/0.
- Short name per switch.
- Cycle mode: step through 2-4 values, each with its own color.
- Program change mode, with optional bank select; lit while it's the current
  program.
- Step up/down a CC or PC value, with min, max and wrap.
- Expression output range and reverse.
- Startup state: whether a toggle starts on, and whether it sends at boot.
- Exclusive groups ("Group: A"), the one cross-switch feature allowed here.
- Maybe tap tempo as a built-in mode.
- Pages and bank up/down, after the pages discussion below.

## Setlists (discuss first)

Pages are built (FIRMWARE-CHANGES 68), and whole rigs switch from Load rig (18
saved, plus the demos). Still to decide: setlists, songs in order with Next / Previous
song switches and the song's name on the screen. Options discussed 2026-12-18:
songs as a Pedal list (what works today, without the screen), as pages (up to 8), or
as rigs (needs a Load rig step). Market survey item 4.

## A tuner, and modelers that report their state

From the market survey (item 1), and a tuner the owner wanted anyway. The pedal
has no audio in: it draws what another device sends it over MIDI.

- **The tuner: built** (`TUNER.md`, FIRMWARE-CHANGES 72). The pedal's tuner screen
  (chromatic, sharps: the nearest note and cents, a needle and a strobe, green within
  ±2 cents), opened by a Tuner switch, a step on the Pedal's `tuner`, or Setup > Tuner;
  fed PITCH (our SysEx reading, protocol 13), note + 14-bit pitch bend or Fractal's
  tuner message, read only while it's up; TUNER (SysEx protocol 12) tells every output
  when it opens and closes. The app's AUv3 (`apple/iCapnTuner`, YIN from the paper)
  detects pitch only while the pedal says the tuner's up, and sends PITCH (FIRMWARE-CHANGES 74). Still to do:
  - try it for real: the AUv3 in AUM and in Loopy Pro on an iPad with the pedal, and
    with a Fractal unit (its message's note 0 = A is from a community library, not
    Fractal's document);
  - the switches' LEDs as flat / in tune / sharp (left out: the switches stay live, so
    the Tuner switch can close it);
  - poly: a channel per string (the tuner keeps each channel's note and bend already);
  - the AUv3 has no view of its own (a host shows its name only); a small one showing
    the note would help when setting it up;
  - Kemper's and others' tuner messages, where published.
- **Modeler profiles:** gear whose own protocol (usually SysEx) the pedal speaks:
  preset and scene names on the screen, block on / off on the LEDs when presets
  change, the tuner, the tempo. A profile is gear whose toggles and lists a driver in
  the firmware fills in. New: SysEx to and from gear, text (names) parts can carry
  and the screen shows, a two-way connection (DIN, or USB gear mode). Only devices
  with published protocols to start; Helix as far as it reports anything (it's
  already in Known gear).

## Clock, tap tempo and a tempo blink

From the market survey (`MARKET-SURVEY-2026-12-18.md`, item 3): nearly every
mid- and high-end controller has these, and users ask for a clear blink.

- **Tap tempo:** a step (and a standard switch mode) that sets the rig's tempo
  from the time between presses, averaged over the last few taps, and sends it on:
  a CC or a message gear takes as a tap.
- **MIDI clock:** the pedal sends clock (24 per beat) at the rig's tempo, per
  port, and can follow clock it hears instead (priority settled: one master).
  Start / Stop with it.
- **The blink:** a switch (the tap switch, or any) flashes its color in time,
  as the RGB LEDs can do far better than other pedals' small screen dot.
- **Tempo-synced timers:** a timer's length in beats as well as ms, so steps,
  LFO-like sweeps and the looper can follow the tempo.
- Where the tempo lives: a Pedal number (a knob, BPM), so the editor, steps and
  conditions see it like any other.

## Expression pedals: calibration, curves and sweeps

From the market survey (item 5): calibration is a real pain point (pedals that
won't reach 0 or 127), curves and sweeps are asked for now and then.

- **Calibration:** heel and toe learned on the pedal (Setup: rock it end to end),
  kept with the pedal, not the rig. Check what `Expression` calibration does today
  first: it may only need a friendlier way in.
- **Curves:** linear, log, exponential, reversed, per expression pedal (and per
  knob it drives), applied before the knob's range.
- **Sweeps:** a step that moves a knob from where it is to a value over a time
  (and back), so a switch can ramp a wah or a volume without a pedal; built on
  timers. With the tempo above: a sweep in beats.

## The gear library (restart)

Started 2026-12-09 in `db/` (`SCHEMA.md`, `SOURCING.md`: the crawl's brief and
priority list, one record: the Ampero's), against the v0.2 DSL's
bindings. The editor's own table is `web/editor/app/known_gear.nim` (Helix, TH-U,
Pocket Master, Akai pads), in today's gear. To restart:

1. Done (2026-12-18): the record is today's gear with its sources (`db/SCHEMA.md`),
   `db/gear/` holds the four Known gear devices, and Known gear reads the library
   (`tools/gear_library.nim` writes the editor's copy).
2. Done (2026-12-18): the Ampero's v0.1 record converted (`db/gear/ampero.json`).
3. The crawl, from `SOURCING.md`'s order (everything with any spec, every fact with
   its source and confidence), with the owner's logged-in Chrome for what needs a
   login (its §6 table).
