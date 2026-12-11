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
expression pedals. Instead:

- "Advanced" appears as a choice in the switch's Mode list, but it's stored as
  its own `advanced` flag. Choosing it sets the flag and keeps the rest of the
  switch's config, which is the starting point for the advanced editor.
  Switching back to another mode clears the flag; the old config is still there.
- The flag alone decides where the switch goes. Advanced switches go to the
  rules program, and every other switch stays on the config engine.
- An advanced switch that the program has no control for yet keeps running on
  its config, so nothing changes until the program covers it.
- The web editor converts the kept config into an equivalent rules control
  without being asked. That needs a SysEx command to read the config from the
  pedal (today the protocol only uploads).
- The switch settings for an advanced switch say it's set up in the app or on
  the web.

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
