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

A first version is in `web/editor/` (the Blocks tab): Blockly 13 (Apache 2.0,
vendored in `web/editor/vendor/blockly`), blocks for the whole DSL in
`visual.js`, converting both ways with the JSON document, so the compiler,
simulator and upload don't change. `node web/editor/test-visual.mjs` round-trips
every example through it. Still to do:

- Use it for real and rework the blocks that feel clumsy (the effect and param
  blocks are wide; the pedal block's empty sections take room).
- Pick names from lists where text fields remain (scene amp and effects,
  snapshot states, enum values).
- Warn on blocks left loose on the workspace (they're ignored).
- Undo across a switch between Text and Blocks (each keeps its own).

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
  if A had been pressed, so A sends its own MIDI and shows its own colours.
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
