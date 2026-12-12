# The advanced editor

How the web editor should look and work once it replaces the Text and Blocks
tabs as the main way to set up advanced controls. Settled in discussion
(2026-12-11/12); the mockup is the "iCap'n advanced editor proposal" canvas.
The data side (standard vs advanced, the program, the pedal as the truth) is in
`UNIFIED-CONFIG.md`; this is the editor on top of it.

## Why not blocks

Two things nest in the format: steps (`if`, `match` and `after` hold other
steps) and values (and/or/compare/`cond`/`match`/`concat`). In practice it's
shallow: across all the examples no step list goes deeper than two levels, and
most of what's written is a handful of patterns (flip an effect, lit while
something is on, different per mode). Everything else in the document (effects,
groups, scenes, snapshots) has a fixed shape. So the editor is forms for the
fixed parts and sentence-like step lists for behaviour. The Blocks tab (Blockly)
goes once this replaces it.

## Words

The UI uses these, everywhere, and never "state", "binding" or "enum":

| UI | Document |
|---|---|
| effect | `bindings` entry |
| group (one at a time) | `groups` entry, plus its enum state |
| scene | `scenes` entry: an amp and which effects are on, applied by any switch |
| snapshot | `snapshots` entry: a set of memories saved live on the pedal and recalled later |
| memory | `state` entry |
| modes | an enum state's `values` |
| step | action |
| when… | event (`on` key) |

## Layout

- **Header:** pedal name, Edit | Play | JSON, Send to pedal. Pages (banks) will
  get a selector here when they exist; nothing else should depend on where it
  goes.
- **Rig strip** (top): effects as stompboxes (LED, name, CC, a knob per param),
  the groups as "one at a time" boxes, and the scenes. Each opens a form.
- **The pedal** (middle): drawn like the physical pedal. Switches 6–10 on top,
  1–5 below, the encoder between switches 3/4 and 8/9, the expression pedals
  along the bottom. An expression pedal in a continuous mode (anything that uses
  the whole range) looks like a treadle; in toggle or momentary it looks like a
  footswitch. The picture comes from a layout description (positions and kinds
  of controls) rather than being hard-coded, so custom pedals can supply their
  own later.
- **Side panel** (right): the selected control. Everything that isn't a switch
  (encoder, expression pedals, "when the pedal hears MIDI" for global `on_midi`)
  opens in the same panel with the same step lists.

## The rig

- **Effects** own their params: the knobs on the stompbox are the effect's
  `params`. A switch says "hold edits Reverb's params" (or picks some of them);
  it doesn't declare its own copies. Each effect has an on/off memory made and
  kept for it, so scenes, snapshots and LEDs agree without anyone declaring a
  state.
- **Groups:** a new pedal has none. Grouping is done with the mouse: drag
  effects between groups, out of them, or onto the narrow + at the end of the
  rig to make a new group. A group's effects go on **one at a time** (amps,
  channels: the editor makes and maintains the enum memory behind it) or in
  **any combination** (`"kind": "set"`: just kept together). Empty and
  any-combination groups aren't compiled.
- **Adding things:** the + for another effect sits in the corner of the last
  one; groups and scenes have theirs in their title bar. Where there's none of
  something yet, a narrow + stands where the first would go; at the end of the
  rig it asks whether to make a group or a scene (just a group once scenes
  exist). Stompboxes keep one width and grow taller for long names.
- **Scenes** are edited as a grid: every effect the scenes manage, on or off,
  per scene, plus a pick in each one-at-a-time group (`picks`, program
  format 3). Nothing is implied, because a scene turns off every
  managed effect it doesn't list, and adding an effect to one scene changes the
  others.

## Lines

All relationships are drawn as faint lines; the selected control's are bright.
Arrows point the way control flows: from what sets a thing, to the thing, to
what uses it.

- Orange, solid: a control acts on an effect, group or scene.
- Blue: one control follows something another sets. What's shared sits on the
  line as a chip ("Scene choice: Blue"), so it reads "Switch 5 sets it, Switch
  10 follows it", never as two switches tied together.
- Clicking a line highlights the step that made it. Lines are for seeing and
  finding; editing happens in the panel.
- The relationships come from the compiler's dependents data, so they're exact.

## The side panel

- Name and short name, and a Standard/Advanced badge that says why ("Advanced:
  double-tap").
- **A standard control is shown as the standard form**: mode, channel, CC,
  colours, as on the pedal. Advanced is never a choice up front: it's what
  happens when you add something the standard form can't do, and removing that
  thing drops it back to standard.
- **When pressed / released / held / double-tapped / it hears MIDI / switch N
  changes:** each a list of steps written as sentences ("Flip **Reverb**",
  "Apply scene **chosen on Switch 5**, amp too"). Bold words are pickers of
  things that exist; "+ new memory…" makes one in place. `if`/otherwise,
  "depending on…" and "after a delay" are indented cards with their own
  "+ step". Steps drag to reorder; order matters (a step sees the ones before
  it).
- **How it looks:** a table, "While [condition] → light, label, blink", with an
  Otherwise row. Conditions are sentences too ("Loop is Recording and Switch 2
  is held"); anything they can't show opens as JSON in place.
- **By mode:** when a control's press and looks all branch on one memory's
  modes (looper, scene selector), it shows as one row per mode: light, label,
  what a press does. "As steps" flips back.
- The memories it uses of its own are listed at the bottom.

## Patterns

Some jobs take several raw steps; the editor shows them as one.

| Shown as | Written as |
|---|---|
| Flip / turn on / turn off *effect* | `toggle` or `set` its memory, then `effect` from it |
| Pick *option* in a group | `select` |
| Next mode of *memory* | `cycle` |
| Momentary *effect* | press: turn on; release: turn off |
| Tap does A, hold does B | release: `if` not held → A; hold → B |
| Apply / clear the chosen scene | `toggle` + `if` → `apply_scene` / `clear_scene` |
| Lit while *X* is on | colour `cond` on one bool |

- Only exact, canonical matches fold. The same thing written differently stays
  as raw steps, so folding never changes what's written back.
- **Unfold in place:** "show the parts" on a pattern step swaps it for its raw
  steps, indented the same. Parts that still match fold up again next time;
  parts that don't stay as parts. Nothing about folding is stored.
- The add-step menu leads with patterns ("Turn an effect on / off / flip"); the
  raw steps are under their own headings (Memory, MIDI, Decide, Time…).

The same idea one level up is the recognizer in `UNIFIED-CONFIG.md`: steps
that amount to a standard toggle are stored as a standard toggle. With this UI
you don't produce those (a toggle is made as a standard toggle), so recognizers
are a cleanup pass for documents written as JSON. They fold only when it's the
same in practice: incoming CC moves the LED (a standard toggle follows its CC
for free), colours from the palette, and every other control that read its
memory rewritten to read the switch through the bridge.

## Play

Play is the same screen. Pressing a switch runs the simulator: the steps that
ran flash, the lines pulse, the stompbox LEDs follow. Compile errors show on the
step that caused them, in plain words.

## Things the UI has to show

- A double-tap delays that switch's press by 300 ms: say so where it's added.
- On a switch with params, hold already means "edit params": adding a hold
  handler asks which.
- An advanced control can't watch another advanced one directly; pickers offer
  the memory they share instead, so it never comes up as an error.
- The pedal is the truth: when one is connected the editor opens what's on it;
  browser drafts are for working offline, and if the pedal changed since a
  draft, the editor shows which controls differ before sending.

## How it's built

- Preact with htm (MIT, no build step). htmx was considered: it swaps HTML
  from a server, and here everything (the document, compiler, simulator, undo,
  MIDI) runs in the page with no server, so it doesn't fit.
- Components don't assume the page around them, so the mobile app can show
  them in a web view. Talking to the pedal goes through a small transport
  interface (send, read): WebMIDI on desktop, the app's native side in a web
  view (iOS web views have no WebMIDI).
- Undo and redo for every edit from the start.
- The JSON tab gets CodeMirror 6 (MIT) and a JSON Schema for the format.
- Desktop and laptop split screen first; the page stays readable on a phone
  (the panel becomes a bottom sheet), but phones use the app.

## Order

1. The rig forms: effects, groups, scenes. **Built:** `web/editor/app/`
   (`model.js` edits the document, `main.js` is the page; tested by
   `node web/editor/test-model.mjs`). It shares the text editor's draft, so
   controls are still set up there until step 2.
2. The pedal picture with the side panel, standard controls first.
3. Steps and patterns.
4. Play-mode tracing.
