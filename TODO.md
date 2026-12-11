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

- Switches the program doesn't declare a control for stay on the normal
  config engine (toggle, momentary, and so on).
- A switch the program controls shows as "Advanced" (or similar) in the
  pedal's switch settings. Its other settings are replaced by a note that it's
  set up in the app or on the web.
- Possibly a superset of the current config that the pedal's own editor can
  handle, so more switches stay editable on the device.

## Pages and preset switching (discuss first)

Pages of switch assignments, or at least switching between whole presets on
the fly. Needs a design discussion before any work.
