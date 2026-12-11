# TODO

Larger items still to do. Small gaps in finished work are listed in the docs
for that work (e.g. `OVERNIGHT.md`, `CLAUDE.md`).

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

A block-based editor (Blockly or similar) next to the text editor in
`web/editor/`. It builds the same DSL tree, so the compiler and runtime don't
change.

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

Proposed, to confirm:

- If switch B watches or changes switch A, both become advanced, so the rules
  program owns A's state and the two engines never share state. Disabling A on
  the pedal would break B, so that prompt names the switches that depend on it.
- Store the editor's source on the pedal next to the program (the demo pedal's
  is about 1.8 KB compressed), so any computer can open what's on the pedal.
  Needs a SysEx read command; the protocol only uploads today.

## Basic editor improvements

Agreed, all without rules:

- More than one extra message per switch (the config already holds a list; the
  editor shows only the first).
- Custom on/off values instead of 127/0.
- Short name per switch.
- Cycle mode: step through 2-4 values, each with its own colour.
- Program change mode, with optional bank select; lit while it's the current
  program.
- Step up/down a CC or PC value, with min, max and wrap.
- Expression output range and reverse.
- Startup state: whether a toggle starts on, and whether it sends at boot.
- Exclusive groups ("Group: A"), the one cross-switch feature allowed here.
- Maybe tap tempo as a built-in mode.
- Pages and bank up/down, after the pages discussion below.

## Pages and preset switching (discuss first)

Pages of switch assignments, or at least switching between whole presets on
the fly. Needs a design discussion before any work.
