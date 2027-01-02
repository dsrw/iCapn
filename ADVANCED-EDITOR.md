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
fixed parts and sentence-like step lists for behavior. (It replaced the Blocks
tab, Blockly, which is gone.)

## Words

The UI uses these, everywhere, and never "state", "binding" or "enum":

| UI | Document |
|---|---|
| effect | `bindings` entry with an on/off message (`bypass`) |
| gear | `bindings` entry with only `actions` |
| action | an `actions` entry, or an effect's "on" / "off" |
| group | `groups` entry; its mode is its `kind` |
| one at a time | `"kind": "radio"`, plus its enum state |
| any combination | `"kind": "set"` |
| snapshots (a group's mode) | `"kind": "scenes"`: it `contains` effects and groups, its state is the current snapshot |
| snapshot | a `scenes` entry with `group`: which effects in its group are on, and a pick in each one-at-a-time group in it |
| memory | `state` entry |
| modes | an enum state's `values` |
| step | action |
| when… | event (`on` key) |

(That table is the first design's.) **Its terms now** (2026-12-31, the owner: "specific, well
known terms", with an ⓘ for the fuller story, friendly even if a little long). A label is the
term; the ⓘ beside it (`info` in main/widgets.nim: over it with a mouse, a click or a tap; Esc or a click
elsewhere closes it) says what it does. Terms: **Radio group** (a group's toggles one at a time),
**Show in status**, **Global** (the same on every page), **State**: None / Internal / Follows…
(see "State" below), **Mirror**, **Runs on every change**, **On press**, **On release**, **On double-tap**, **On hold (N s)**,
**Hold**: None / Edit knobs / Run steps / Momentary, a states switch's **Momentary**, **LED** (a
switch's or pad's light), **Dim level** (off brightness), **Initial state** / **Initial value** /
**Initial option** / **Initially on**, **MIDI feedback** (gear that follows), **Toggle** / **List** (gear's
parts), **MIDI Teach** (the pedal's own name: it sends, the gear's MIDI Learn takes; in the ⓘ), **Min** / **Max**, **Encoding** (a controller's knobs), **Pickup** (a
fader's soft takeover), **Variables** (the Pedal's memories: On/off, List, Number), **On startup**,
**On any input**, **On power change**, **On MIDI in**, **On page enter**, **Unchanged** (a group
leaving a part as it is), **Tempo** (BPM), **MIDI clock out**, **Tap tempo**, **Start / Stop / Continue**,
**Blink with tempo** (the pedal's own name for it, its Setup's). The pedal's own menus keep theirs for now.

## Layout

- **Buttons in a row, not menus** (2027-01-01): a setting with two to four short, fixed choices shows
  them as buttons side by side, the chosen one black on green (`radio` in main/widgets.nim, the same
  `aria-label` a menu had); a choice that's a number holds its − and + in its button (`num_choice`:
  "− 100% +", "Step by − 1 +", "Channel − 2 +"), one picked on the left says what it is ("Footswitch 3",
  "From Bass"). Menus stay for lists that grow (gear, parts, options, pages, timers, groups, channels
  1–16), a step's kind, what a condition checks, the device, menus that do something (Add steps for…,
  Swap with…), choices needing long words (a pad dialect, a knob encoding), and rows of gear's parts
  table (too narrow). Checked by `node sim/editor_radio_selftest.mjs` (Chrome).
- **A − or + held** repeats, and what it changes is drawn as it goes (a swatch's brightness, a dot, a
  preview): each step goes into the document shown but isn't an edit (no undo step, nothing stored,
  the simulator as it was: `live_step`, `live_from` in main/editing.nim); let go, it's one edit. A
  number that isn't the rig's (a connected pedal's setting, sent to it) waits for the release.
- **No header over the panel:** the panel's own title says what's selected (with
  "‹ <where it was>" above it to go back). Select and Play (what a click on a
  switch, a group or gear does, "The pedal" below: an arrow and a hand, side by
  side) sit in the top bar over the pedal, left of + Group, and Connect right of Redo (the bar stays at the
  top as the rest scrolls, a line under it once scrolled); "Sending…" sits in the
  Cap'n section's own bar (the pedal's section, so headed whatever the device: 2026-12-30), beside ⚙ Settings. The pedal is always live
  either way. Pages are tabs under the pedal.
- **Nothing selected** (at load, and whenever Play is chosen: its button, H or
  Esc): the panel is the MIDI log, with a line on how to select something. In Play a click on
  the pedal's body does nothing (⌘-click selects it, as anything). The MIDI log is there only:
  with something selected it's nowhere. As on the pedal, the newest is at the bottom, and
  whatever the pedal sends (the simulator, or a connected pedal, a press made on it too)
  brings it back there; scrolled up, it stays put till then.
- **The pedal's screen** is in the pedal's drawing, where it is on the pedal (the simulator's,
  or a connected pedal's mirrored), small: the pedal isn't made bigger to read it. A click on it,
  in Select or Play (it's hard to read there), opens its own panel, Screen (the owner,
  2026-12-31): the screen larger, the encoder's buttons under it, then what it shows: the rig's
  choices (Footswitches, Status, MIDI log) and, connected, the pedal's own (the battery meter);
  last, its Tuner: When it opens and When it closes, the tuner's own steps (TUNER.md, "Its own
  steps"; `gear.pedal.tuner`). Cap'n's panel has a Screen → to it. **The screen is always drawn**
  (the owner, 2026-12-30: "the CPU is here"): on the STD10 where it is; on a DIY board at the
  pedal's right, in a box of its own; on This device (no hardware: the rig runs here) alone in that
  box, larger (as Screen's panel draws it, but kept in sight in a short window: a phone on its side, a
  plugin's window), the encoder's buttons under it: its screen is a real one, this device's (Status a
  choice, the Tuner offered; no footswitches, so no labels). A headless board (the ESP32-S3 boards,
  the DIY demo, one described with none) shows the
  screen it would have ("if this DID have a screen, this is what it would look like"): the
  simulator runs as the board given the STD10's screen (the host engine's `+screen`), its MIDI
  log and menus drawn. Its Screen panel offers only the MIDI log: Status is when something
  changes and the footswitches aren't shown (the simulator runs the rig so, `sim_doc`; the rig
  keeps what it says, for a pedal with a screen). What needs a real screen isn't offered there:
  the Tuner (not in pickers, step choices or the Pedal's parts, `lacking_parts`; Screen's panel has
  no Tuner section). A rig that has tuner steps, or opens or reads the tuner, keeps them: a note
  (⚠, not blocking) says the device has no screen to show it on, and Screen's panel shows the
  Tuner's steps with that said.
- **Picking** (a step's gear, a group's gear, a control): its banner is in the left's top bar,
  under its buttons, so it's in sight as the left scrolls: a line on what to do ("Pick gear to
  turn on and off, or + Gear for new gear."; what it can pick is marked) and Cancel (Done). The
  rest of the bar is off while it lasts, but + Gear (or + Group), marked, when it makes the one
  picked; a MiniLab's banks dim when none of its pads picks. In a narrow window the panel steps
  aside; a pick made brings it back, the button it was made from focused and lit a moment. The
  bar's right-hand buttons (Select / Play, + Group, + Gear) keep together at its right, on a
  row of their own when it wraps (600 px wide or less); a narrow window's panel button is the
  bar's last, or, wrapped, the first row's, at its right end.
- **A short window** (450 px tall or less: a plugin's window in a host, a phone on its side):
  a thinner top bar, and under it a row of tabs, the left's sections one at a time (Groups,
  Gear, the pedal, each controller; their own title bars hidden, the pedal's Restart and
  Settings at the row's end, a controller's dot: green connected, gray not answering); the tab is kept. The pedal, its
  screen and a controller are scaled to fit the height (down to half size). A pick opens the
  tab its targets are on (the groups, the gear, the pedal's controls); something added, its own.
  Screen's panel there fits its screen to the window's height, its buttons in sight.
  No lines between what's selected and what it's related to (a section at a time).
  Picking, the tab shown is solid orange (as what's "now"), the tabs with something to pick are
  washed and dashed (as the targets), the rest dimmed.
  Long menus scroll in themselves, inside the window (as everywhere).
- **The button under the pedal's screen** (in Screen's panel) is what holding the push does:
  ⚙ (setup) at home, back elsewhere, and back while a switch's knobs are being edited (it ends that).
- **+ Gear and + Group** work in either: adding is editing, so Select comes on
  with the new one selected (on a phone the panel opens).
- **The panel's width** is the same in Play and Select: 440 px while the
  pedal's side has its full width (520 px), then narrowing to 300 px. Below 820 px (a phone, a narrow window) the pedal has the window
  and the panel opens over it, from the right: by its button (a sidebar icon, at
  the top bar's top right, where the panel's own is, so one is over the other), or by selecting something; its
  button, the ✕ at the left of its header, Esc, turning Select off, or a click
  on the pedal's side that selects nothing closes it. On a phone (Chrome on Android,
  which has Web MIDI), or whenever it doesn't all fit on one (connected, a ⚠:
  `icapBarRows` measures), the top bar takes two rows: the rig, Undo, Redo,
  Connect and ⚠ beside the panel's button (it never wraps), over the picker,
  + Group and + Gear at the right.
- **Rig strip** (top): effects as stompboxes (LED, name, CC, a knob per param)
  and the groups as boxes, snapshots groups holding their effects, groups and
  snapshots. Each opens a form.
- **The pedal** (middle): drawn like the physical pedal (the editor's own drawing; the
  simulator page has its own, `web/pedal/`). Switches 1–5 along the top, 6–10 below, the
  screen between switches 2/3 and 7/8, the encoder between 3/4 and 8/9, the expression
  pedals side by side along the bottom. An expression pedal in a continuous mode (anything that uses
  the whole range) looks like a treadle; in toggle or momentary it looks like a
  footswitch. The picture comes from a layout description (positions and kinds
  of controls) rather than being hard-coded, so custom pedals can supply their
  own later.
- **Side panel** (right): the selected control. Everything that isn't a switch
  (encoder, expression pedals, "when the pedal hears MIDI" for global `on_midi`)
  opens in the same panel with the same step lists.

## The rig

The rig is the gear the pedal controls, and every control controls something
in it: nothing on the pedal sends a bare message. A message belongs to the
thing it's for, so a switch says what it controls ("turns Reverb on and off",
"press: Play on the DAW"), and changing a number in the rig changes it for
every control that uses it. Settled 2026-12-14.

- **Things** are `bindings` entries. Each may have:
  - an on/off message (`bypass`): it's an **effect**, a stompbox with an on/off
    memory;
  - **actions** (`actions`: `[{"id", "name", "midi"}]`): named messages, sent
    as they are ("Play" = CC 115 127, "Middle C", "Preset 3");
  - a pick message (`select`), a position (`position`), params (`params`), as
    before.
  A thing with actions and no on/off is **gear** (a DAW, a keyboard, a
  looper), drawn as a box of its actions. Every thing's actions include its
  built-in ones: an effect's "on" and "off".
- **Referring to one:** a standard switch's `effect` is the effect it turns on
  and off (toggle) or holds on (momentary); its `on_actions` / `off_actions`
  (`[{"ref", "action"}]`) are the actions it also does when it goes on and
  off. A step sends one with `{"op": "send", "ref", "action"}`. **Built:** the
  switch panel picks the effect ("Turns [Reverb]", or "A new effect") with
  its CC and channel beside it, edited there for every control that uses
  it, and lists the actions it also does when on and off, each with its
  message (click to open its thing), from a picker of every action in the
  rig (or "New gear"). Gear sits in its own box in the rig; its panel edits
  the actions (name, message, value, channel), and an effect's panel has
  actions too (tap tempo, say). A thing or action a control uses can't be
  deleted.
- **On the pedal** a standard switch only has numbers (`cc`, `channel`,
  `on_messages`, …): `rules/document.split` writes them from the things, and
  `merge` (reading a pedal back) finds each number's thing again, making a
  new one, named after the message, for any it doesn't find. A number changed
  on the pedal therefore lands on the thing it now matches. The rig is stored
  with the advanced source, even when every control is standard.
- **Not yet, in order (the first pass did standard switches):** advanced steps that still send raw messages (`send`
  with `midi`), the knob and expression pedals (still a CC of their own),
  "When it hears" matching a thing's message, and a checkbox for incoming MIDI
  keeping a gear's state (gear `follows`, which documents and the pedal
  already have: a DAW that reports "playing"). An effect's on/off memory
  doesn't yet follow a standard switch that turns it on (the bridge can).
  No document compatibility is kept before the first release: the examples
  are updated with the format.

- **Effects** own their params: the knobs on the stompbox are the effect's
  `params`. A switch says "hold edits Reverb's params" (or picks some of them);
  it doesn't declare its own copies. Each effect has an on/off memory made and
  kept for it, so scenes, snapshots and LEDs agree without anyone declaring a
  state.
- **Groups:** a new pedal has none. Grouping is done with the mouse: drag
  effects between groups, out of them, or onto the narrow + at the end of the
  rig to make a new group; drag a group by its name into a snapshots group, or
  onto the + to take it out again. A group has a **mode**:
  - **One at a time** (amps, channels): the editor makes and maintains the enum
    memory behind it.
  - **Any combination**: the effects are just kept together.
  - **Snapshots**: the group holds effects and one-at-a-time or any-combination
    groups (one level), and each snapshot sets everything in it: its effects on
    or off, and a pick in each one-at-a-time group (or leave it). What's in the
    box is what the snapshots control; a group around everything is
    whole-board snapshots. Switching modes converts: one at a time becomes
    snapshots that each turn on one effect; snapshots go back to one at a time
    only if each turns on exactly one.
- **Adding things:** the + for another effect sits in the corner of the last
  one, and the + for another snapshot on the last snapshot; groups have theirs
  (another effect) in their title bar. Where there's none of something yet, a
  narrow + stands where the first would go. The narrow + at the end of the rig
  makes a group. Stompboxes keep one width and grow taller for long names.
- **Snapshots** are edited as a grid per group: a row per effect it sets (On or
  Off) and per one-at-a-time group in it (a pick, or Leave), a column per
  snapshot. Under the covers they're scenes (`"kind": "scenes"`, program
  format 4); older documents' scenes, which manage every effect any scene turns
  on, become a snapshots group around those effects when they're opened, if
  that changes nothing.

## Lines

All relationships are drawn as faint lines; the picked thing's are bright, with
words on them. Arrows point the way control flows: from what sets a thing, to
the thing, to what uses it. **Built** (`app/lines.nim` draws, `links` in
`app/model.nim` works them out):

- Orange: a control acts on an effect, group or snapshot, and the line points
  at it ("press: turns it on and off", "move: sets its position", "press:
  applies or clears the chosen one"). A control that also follows it (its
  light, its label) has the one line, which says so ("· light follows it").
- Blue: a control only follows something (its light shows an effect another
  switch turns on): the line points at the control.
- Blue, through a chip: controls that share a memory of their own meet at a
  chip with its name, among them ("The choice on Switch 5"), so it reads
  "Switch 5 sets it, Switch 10 follows it", never as two switches tied
  together. Shown while one of them is picked.
- What counts: steps that name an effect, a group's pick or a snapshot; a
  message that is an effect's own (its on/off, select or position message, or a
  param's), from a step, a standard switch, the knob or a pedal; a switch's
  params on hold; a scene a memory names (the box its scenes are in); and the
  light, label and conditions that read any of those. A standard switch's
  effect and actions are references, so its lines are certain; a gear
  action's line says the action ("press: Play").
- Picking an effect, group or snapshot lights the lines to it (a group's
  include what's in it). An effect's or group's "Used by" lists the same
  controls.
- Not yet: clicking a line to find the step that made it, and lines pulsing in
  Play.

## The side panel

- Name and short name, and a Standard/Advanced badge that says why ("Advanced:
  double-tap").
- **A standard control is shown as the standard form**: mode, channel, CC,
  colors, as on the pedal. Advanced is never a choice up front: it's what
  happens when you add something the standard form can't do, and removing that
  thing drops it back to standard.
- **When pressed / released / held / double-tapped / it hears MIDI / switch N
  changes:** each a list of steps written as sentences ("Flip **Reverb**",
  "Apply scene **chosen on Switch 5**, amp too"). Bold words are pickers of
  things that exist; "+ new memory…" makes one in place. `if`/else
  if/otherwise and "after a delay" are indented cards with their own
  "+ step". Steps drag to reorder; order matters (a step sees the ones before
  it).
- **How it looks:** a table, "While [condition] → light, label, blink", with an
  Otherwise row. Conditions are sentences too ("Loop is Recording and Switch 2
  is held"); anything they can't show opens as JSON in place.
- **By mode:** when a control's press and looks all branch on one memory's
  modes (looper, scene selector), it shows as one row per mode: light, label,
  what a press does. "As steps" flips back.
- The memories it uses of its own are listed at the bottom.

**Built (2026-12-15): events, memories and lights.** New cases are built from
plain steps, not from features of their own. A convenience only writes
ordinary steps, which can then be seen and edited like any others.

- **A switch's lists.** "On press" comes first. Below it, "+ Event…" adds
  these, each in a box with its own ✕:
  - **On release** (`on.release`). (Momentary is two states now, below.)
  - **On double-tap** (`on.doubletap`). Its box says the switch's press
    now waits 0.3 s.

- **Holding a switch** (2026-12-29, after the review: holding did five jobs on
  two timers, with hints for their clashes). One choice, **Hold**, on
  every switch and pad, below its lists (`model.holding`, `set_holding`):
  - **None** (the default): a hold is just a press.
  - **Edit knobs** (footswitches): the list below (`edit_knobs`). No list
    is None: the editor writes the first three knobs of the gear it acts on
    when it's chosen, and a list that loses its last knob gets the first of
    what it acts on then.
  - **Run steps**: **On hold (N s)** (`on.held: [{ms?, do}]`) under it,
    and "+ Longer hold" for another, a second past the last (the first
    at the rig's hold time, no `ms`). A file's `hold` steps read as this too.
  - **Momentary**: a tap latches it, a hold lasts while it's
    down. Its press must already go to and fro (a state: State Internal or Follows; or a
    first step that toggles; else it says so): nothing of the owner's is rewritten. It writes
    one step first in When let go, never shown (`release_skip`, as a state's link): if it's
    been held at least the hold time, toggle again, or back to the state before (`prev`). It
    was the mode Tap or hold.

  Only one can be chosen, so they can't clash. The states' **Momentary**
  (back to the first state on release: a true momentary, every press) is a press option, not
  a hold: Hold isn't offered then. Its When let go stays its own: the step back to the first
  state comes first, never shown (`release_skip`); unticked, that step goes and the rest stay.
  Three options are called Momentary, each the standard word where it is (CLAUDE.md, "Editor
  and pedal wording"): the states' (only while held), Hold's (a tap latches, a hold springs
  back), a gear action's (sends again when let go); each ⓘ says which. Changing the mode keeps the choice
  where it fits (`set_mode`: Momentary written again for the
  new mode; the states' momentary drops it). A file with two at once (knobs and When held
  steps, say) is a problem, with "Untick its knobs".

  **One hold time**, the rig's (`hold_ms`, 1 s unless it says; Settings):
  On hold, Momentary, "it's been held at least", and knob
  editing (the program's `param_edit.hold_ms`: no setting of its own).

  **Edit knobs** is one list, a row per knob of the gear it acts on:
  `[x] (color) Gear - Knob [name]`. It ticks up to 7 (the first three when
  chosen); a ticked knob's color dot opens the palette (and Automatic: the
  color its place gets, `knob_rgb`);
  with a switch for each, a ticked knob's box names its switch (up to the
  board's label characters, in capitals); empty, it's the knob's name less
  the words all of them start or end with ("Muff - Tone", "Muff - Level":
  TONE, LEVE), shown as the box's placeholder. Two knobs that would read the
  same are a problem. The pedal below shows the switches while it edits; any
  but the held one moves: dragged onto another, or clicked and then another,
  the two swap (the rig then places the arrows, `edit_arrows`, and every
  knob's switch, `switch`), and "Back to the board's places" undoes that.
- **Modes:** Steps, States and Momentary (2026-12-17; Toggle and Momentary
  were modes of their own before, Momentary writing its press steps undone
  into When let go). Tap or hold was one too, till it became Holding it's
  Keeps it only while held (2026-12-29).
- **Undo these when let go** (writing a list's steps undone into When let go,
  keeping what they changed in parts of the Pedal) is gone (2026-12-17): it
  wrote steps nobody would write by hand, and a switch's states, momentary or
  not, do the common case (pressed one way, let go back) plainly.
- **Steps:**
  - "Pick an option";
  - "Set a knob or number" sets from A number, Step by ±n, From a knob… (another knob or
    the Pedal's number: its brightness, battery, memories, picked on the left, its Which under it), or (in a
    When it hears list) Heard (the note, velocity or channel), each but a number with its two ends under it, a row each ("At 0", "At 127": the knob's own ends, or
    "Heard 0" / "Heard 127"), each the knob's own value or Set… (a number, − and +, starting a step in),
    the rest spread between them (the rig's `scale`, dropped when both are the knob's own);
  - "Set an LED": a row each, each buttons in a row (no menus): Switch, a footswitch picked on the
    drawing or From a knob… (a knob or the Pedal's number, picked on the left: its Which and Range under it);
    Color, A color (swatches at the step's brightness, ringed at full), Off, or From a knob… (a palette
    number); Brightness, a number (%) or From a knob…; in a When it hears list, Heard too (the note,
    velocity or channel);
  - "Clear LEDs": All of them, One… (a footswitch picked on the drawing), or From a knob…;
  - Apply / Clear / Store group: the group (picked on the left), or From a list… (the group a list's
    option names: a switch's states naming groups, say);
  - "Start a timer" / "Stop a timer", with "+ New timer" in the list;
  - **"Send MIDI"** (2026-12-17): one or more messages (CC, program change,
    note on, note off), in every list. In a gear's part's own steps (a
    toggle's When it turns on / off, an option's When chosen) it goes on the
    gear's channel unless it picks another; anywhere else it picks one (a new
    one starts on the rig's first gear's). A toggle's "Also sends, when it
    turns on / off" went: its messages are Send MIDI steps in its When it
    turns on / off. A toggle whose When it turns on / off holds only Send
    MIDI steps (nothing in an If) is still a switch the pedal runs by
    itself: they're the switch record's messages, and the pedal's menus'
    come back as them, a step per run on one channel.
  - **Make it an action…** (2026-12-30, behind a Send MIDI step's ⋯): its
    messages become an action of a gear's (a name, typed or "Action n"), and
    the step "Trigger <name>" (`model.make_action`). It asks which gear: the
    one whose part's steps hold it, else the one on its channel, first; with
    none on its channel, any gear (the action keeps the step's channel, each
    message saying it) or "+ New gear on channel n". The other Send MIDI steps
    sending exactly the same on that channel are listed, all ticked, to
    Trigger it too (`same_sends`). One edit: one Undo takes it all back.
    Messages to send when let go are never guessed: the action's Held, added
    afterwards. Offered for messages of plain numbers on a channel (not a
    value heard). The action's message and a Send MIDI step's say the same:
    CC, Program change, Note on (and Note off, a step's).

  The step list starts Turn on, Turn off, Toggle (2026-12-18: "Turn on and off" became
  Toggle, third). A new step is a Toggle where a switch acts on gear (each press flips
  it), and in a switch's states Turn off in its first state (usually its off one) and
  Turn on in the others: a state's steps say what it is, so it can't drift from what
  other switches or groups did.

  Turn on, Turn off, Toggle, Pick an option, Next / Previous and Set all take gear (the
  Pedal too), picked on the left, then which of its parts when it has two
  or more of the kind (knobs and actions, and the Pedal's: always). A step
  is offered only the parts it can set: not the Pedal's battery or power.
- **Conditions:**
  - **Something is…** (2026-12-17): gear (the Pedal too), then any of its
    parts with a value, toggles, lists and knobs in one menu, each saying
    what it is ("Delay (on/off)", "Preset (options)", "Mix (knob)"), then
    what fits it: a toggle is on or off (the Pedal's: yes or no, on power,
    has a battery); a list is one of its options (the Pedal's lists too: the
    page is one); a knob or a number is at least, or below, a number (the
    Pedal's brightness and battery too). Written as before (`on`, `not on`,
    `eq`, `ge`; below is `not ge`). Another part keeps what it can (on or
    off; at least or below, inside the new knob's range), else starts on,
    on the list's first option, or at least the middle of the knob's range.
    A part that goes away leaves the condition to be picked again (a
    problem), rather than checking another;
  - a group;
  - in a switch's own lists, "it's been held at least" (the hold time, or a
    time of its own: the `{"held"}` condition, timer-based).

  **If** has Then, any number of **Else if**s (each its own condition, ✕
  to take it out; "+ Else if" adds one before the Otherwise) and Otherwise
  (2026-12-17; Depending on, a list of steps per option, went: an Else if
  per option does it). An Else if is stored as the only step of its If's
  `else`, so an Otherwise holding nothing but an If shows as an Else if (it
  runs the same). Else ifs don't count toward the two-deep nesting. An
  unfinished Else if (no condition picked, or what it checks gone) is a
  problem, "Step 1, Else if 2 has no gear picked.", and is left out of
  what the pedal gets (what's after it in the chain stays).
- **The Pedal** (SCHEMA-V1 §4) is the pedal itself as gear: never deleted,
  no channel, MIDI, Follows or actions, and no chip: the drawing stands for it
  (2026-12-17; a **This rig** chip in the Gear row came and went on
  2026-12-30). Clicking the drawing around the switches (in Select, or
  ⌘-clicked), or the screen's box (a DIY board's, This device's), opens its panel,
  **Cap'n**: what the device is (its name, its controls to click, the Device
  menu), **Screen →**, then the rig's own steps
  (When the pedal starts, When anything is touched, When the power changes,
  When it hears… (a row each, a label and its buttons: Hears, Note / CC / Program Change; the
  number, labeled Note, CC or Program, Any or Set… (a note's name by its number: 60 C4); Channel, Any
  or Set…), and Timers, each named, with a time and its own steps),
  then its parts: its built-in parts (the page, with two pages or more; the
  brightness; the battery, on power and has a battery, marked "Only read"),
  its switches with states, and its memories: any number of "Yes or no",
  "One of a list" (named options) and "A number" (from–to), each with a
  start, added there; in Play, what it holds now at the top. Picking, the
  body (or the screen's box) is the Pedal. Wherever the editor points at the
  rig's own steps (a problem, a toast) it's Cap'n. Going to a page is a step on the Pedal's page (shown
  as Go to page, Next page, Previous page with two pages or more); setting
  the brightness a step on its brightness (Set a knob or number). Groups set
  its memories, page and brightness as they set gear.
- **Picking on the drawing** (2026-12-17). A picker wanting something the
  Pedal offers marks the drawing in the picking style, as gear's chips:
  - a switch (an expression jack's switch, the encoder's push) with states
    is its list, picked by itself: Pick (a state by name), Next, Previous,
    "Something is…", a light by its list;
  - a switch acting on exactly one part of gear that fits picks that part
    (switch 6 "Toggle Big Muff": Big Muff's on and off);
  - around the switches, the Pedal, then which of its parts as for any gear;
  - the page tabs still change the page, to reach a page's switches.
  A two-state switch (one state lit, one not) is something to turn on and
  off too: Turn on picks its lit state, Turn off its off one, Turn on and
  off is Next, and those steps show so (written as `pick` / `next` on its
  list). Choosing a state runs its steps. Choosing a group's gear, a switch
  with states adds its list to the group, the screen the tuner, the body the Pedal's own parts
  (its variables, page and brightness: marked only for those, never for a switch or the tuner in
  it, and a click on it leaves those; 2026-12-31, the owner), any other control
  goes in as itself, under its own gear (a footswitch under the Pedal, a controller's pad, knob or
  fader under the controller: 2026-12-30, the owner, "I'd like the gear I clicked to go into the
  group, not the thing it maps to"), set as what it stands for takes (dsl/SCHEMA-V1.md §3: On / Off /
  Leave, its states, a number), Leave taking it out. Two that come to the same part differently (pad 3
  On, Space Echo Off) can't run, saying which. A controller itself sets nothing: its chip is out of
  it, saying to click its pads, knobs or faders.
  What a control's lines pointed at on the Pedal's chip they point at on the
  drawing: the switch whose states it names (or the body, highlighted).
  A switch's states' steps count as what it acts on (its lines, its knobs
  to edit when held).

**Built (2026-12-15): gear's parts.** A gear has any number of toggles ("On
and off"), lists ("Options"), knobs and actions; a part has a name of its
own once there are two of its kind. The chip shows an LED per toggle, a
display per list (named with two or more), the knobs; the Pedal's numbers as
values. The panel has a section per kind, each part a row with its name and ✕
(below). Knobs have a range (From, To; 0..127 on gear), which the encoder and an
expression pedal use unless they set one of their own inside it. A group
sets each part, or leaves it ("Leave").

### Adding gear

**Built (2026-12-27): Add gear** (`web/editor/app/gear_picker.nim`; the design:
the proposal of 2026-12-27). **+ Gear** (or **G**) opens the gear list's search,
its box focused, nothing made until something's chosen (Esc clears the search,
then closes, leaving the rig as it was). Before typing: **Controllers** ("the
pedal reads and lights them": a MiniLab 3, Akai pads, each saying what
comes back: "Lights its pads · Names on its screen"), **Recent** (what this browser
added lately), **Popular**, and **Set it up yourself** (the starters). Typing
searches the whole list (620 devices): every word must match the device's model,
brand or name, letters and digits alone so "gp200", "GP-200" and "gp 200" meet
and "axefx" finds the Axe-Fx; the best first, the recent and ours ("Detailed":
our records, `db/gear`) ahead among equals; the first 40, then "Show all". Each
row says what the device has ("Presets · Snapshots · 3 on/off · 5 knobs"). One
not in the list: "Nothing called …", and the starters, named as typed. ↑ ↓ and
Enter, or a click, add it: one edit (Undo), the gear selected. For a step's pick
("or + Gear"), it shows only gear with what the step needs (how many hidden),
adds the part it lacks, and goes back to the step. Blank gear's **What is it?**
has **Find it in the gear list…**, which fills that gear in. Under 820 px it's a
full sheet. (`node sim/editor_gear_picker_selftest.mjs`, Chrome; the search in
`tests/test_editor_model.nim`.) **iCap'n** comes first while the rig has no device
(above); a controller is added from its **Controllers** (there was a + Controller
under the pedal too: one way is enough). Still to come: devices plugged in, Learn.

**Built (2026-12-27, later): gear that remembers its device** (`web/editor/app/gear_change.nim`;
the format's `device`, dsl/SCHEMA-V1.md §2: the gear list's id, kept with the rig's source on the
pedal and read back with it). Gear added from the gear list says which device it is; its panel
has **From the gear list**: the device's title, Detailed or "from OpenMIDI", a line or two on
setting it up when something isn't obvious (ours' `setup`, db/SCHEMA.md; OpenMIDI's instructions
and how many parts were left out to fit the pedal: in the library, `tools/gear_library.nim`;
nothing for most devices), and:
- **Change…**: Add gear for another device (devices only: no starters, not the one it is).
  Chosen, it says first what happens: its name (kept if the user gave it one, else the other's),
  its channel (kept), the parts the rig uses that carry over ("Snapshot", "Reverse → Looper
  reverse") and those the other has none of, and what's left to pick again (each place, as the
  Problems list says it); Replace is one edit (Undo). Parts go on to the other device's of the
  same kind with the same id, else the same name (letters and digits alone); a list's options by
  id, name, then value (the same program change). Steps, conditions, lights, groups, the
  controls it plays and knobs to edit follow; a part's own steps (When chosen, When it turns
  on) and where it starts go with it; what doesn't match is left to pick again, never something
  else in its place (a pad played that's gone takes its control with it, as deleting it does).
- **Update to the list's map…** ("2 new, 1 differ"), once the list's map of the device has
  changed since the gear was added, changed or last updated (the gear keeps a fingerprint of
  it, `device_hash`; till it changes every difference is the user's own: a part renamed, given
  another CC, deleted, and none is offered), when that map has parts the gear lacks (by id) or
  has otherwise. It lists them, ticked: what the gear lacks; not ticked: what it has otherwise
  ("“Snap” here", "CC 70 here, 69 in the list"): a difference may be the user's own or the
  list's since (the fingerprint says the map changed, not which part), and stays as it is
  unless ticked. A part ticked takes the list's form, keeping its own steps and where it
  starts; what used an option the list's lacks is left to pick again (said before). Updating
  takes the map's fingerprint: what was left unticked is the user's from then on, not offered
  again till the list changes again. The gear's own parts, name and channel stay.
- Gear whose device the list no longer has works as it is ("which no longer has it"), without
  either. Gear set up by hand says so, with **Find it in the gear list…** (Change…, its uses
  kept where the names match); blank gear's What is it? fills itself in, as before.

(`node sim/editor_gear_change_selftest.mjs`, Chrome; `tests/test_editor_model.nim`, "gear that
remembers its device"; `sim/connect_selftest.mjs`: read back from the pedal with it.)

**Built (2026-12-15, later; its menu replaced by Add gear, 2026-12-27): Known gear.** "What is it?" has one "Known gear"
choice for gear whose MIDI is documented; chosen, a menu asks which device,
and the gear gets that device's parts and its name (TH-U, Helix, Pocket
Master; channel 1 for the last two). The devices are a table in
`web/editor/app/known_gear.nim` (a proc per device; its id is stable, and
`apply_template` takes it). A new option on a list goes on from the last
option's number, so a short preset list is extended in order.
- **Overloud TH-U**, its default MIDI: presets by PC (the first bank's,
  1–8), scenes A–D on CCs 20–23, eight effects on CCs 33–40, the volume
  pedal and output level, and preset, bank and looper actions.
- **Sonicake Pocket Master** (manual V1.3.0, "MIDI LIST"): presets by CC 1
  (P01–P10 listed; 1–50 are P01–P50, 51–100 F01–F50), its nine modules,
  tuner, looper, looper play and the drums as toggles (127/0), the master,
  preset, looper and drum volumes as knobs 0–100, looper placement and the
  drum rhythm (0–9) as lists, and bank, preset, record and delete-loop
  actions. The manual gives no channel.
- **Line 6 Helix** (Helix 3.80 owner's manual, "MIDI CC"): presets by PC in
  the current setlist (01A–02D listed; 01A–32D are 0–127), snapshots 1–8 on
  CC 69, the setlist by CC 32 (0–7), EXP 1–3 (CC 1–3), the looper block,
  play, reverse and half speed as toggles, and actions for the footswitches
  (CC 49–59), looper buttons, tap, tuner, next and previous snapshot and
  preset, and MODE (CC 71). Helix LT shares the table (it has no EXP 3); HX
  Stomp and HX Effects (fewer footswitches and snapshots) and Helix Stadium
  (its own numbering) aren't here.
- **Akai pads (MPK / APC colors)** (PADS.md): sixteen pads, A1–A8 and
  B1–B8 on notes 36–51, channel 10.
- **Arturia MiniLab 3 (knobs, faders, pads)** (CONTROLLERS.md): 8 knobs
  (absolute, CC 86, 87, 89, 90, 110, 111, 116, 117), 4 faders (CC 14, 15, 30,
  31), its main encoder (CC 28, pushed CC 118), all on channel 1, and 16 pads (notes 36–51) on channel 10
  (`pad_channel`), as its DAW mode sends them, `controller` "minilab3";
  checked on the owner's (2026-12-26).

**Built (2026-12-17): pads (PADS.md).** Gear has a fifth kind of part, pads:
a row each (name, note, the color it has now), "+ Pad" (the next note on).
A "Press a pad" step presses one: Note On while held, Note Off when let go.
A switch whose first step presses a pad takes the pad's color as its light
(State: Follows that pad; nothing to pick, the computer colors it; dark till
then), and with that alone it's the pedal's own Pad record. The chip shows
each pad in the color the computer last sent (heard in the pedal's stream),
pulsing or blinking as it said; the drawing and Play show the pedal's LEDs.
Anything more runs in the rig's program: "Press a pad" in any steps (Note
Off when the switch is let go; at once from a rig event), State's Follows a pad
for any footswitch's light (above, "State"), "Something is…"
on a pad (is lit, is dark, is Red … White, has color number…), and a pad's
own steps, "+ When its color changes" behind its row's ⋯.
The Pads section's **Pads' channel** is the channel the pads send on, the
gear's own unless set (`pad_channel`: a MiniLab 3's pads are on 10, its knobs
and faders on 1); set to the gear's channel, it's left out.

**Built (2026-12-15, later): rows and opened chips.** Toggles and lists are
a row each (a toggle: name, CC, On, Off, ⋯, ✕; a list: name, how it picks,
its options' count, which opens them); ⋯ opens the rest ("On when the pedal
starts", its own steps), and stays open on a toggle that uses any of it.
"Open all" opens a kind's rows, with two or more. One alone is the same row,
opened to begin with (2026-12-30: one toggle or list had a form of its own
before, which the row's opened details do: its CC blank for none). Knobs were
already a row each. A chip that can't show every part (+3, +19) has ▸: opened,
it takes the gear's row, every part in columns (each toggle's light and name,
each list's choice, each knob's name and value), live; ▾ closes it.
Which are open is kept per rig in the browser. Gear's knobs have a CC and
its lists send (a list's "Picks with": Program change, CC, or A CC each); a
number or a list the rig only remembers is the Pedal's (2026-12-17: "Nothing
(only what it turns on)" and a blank knob CC are gone). Gear has no
"Sends to": everything goes everywhere (FIRMWARE-CHANGES 42).
**Built (2026-12-17): When chosen, and a toggle's own steps.** Steps belong
to the value they give, not only to the press that gives it:
- **An option's "When chosen"** steps (`do`): "+ When chosen" on its row (a
  gear's list, or one of the Pedal's lists) opens a box of steps under it.
  They run after its messages whenever anything chooses it: a step on any
  control or rig event, a group; again when it's already chosen. Not when
  the pedal only remembers it: the gear reporting its own change, power-on
  (only its messages and Send MIDI steps go out then, with the rest of the
  rig's state), "Pick… without sending".
- **"Turns on", one at a time** (a list's column writing turn steps into every option's When
  chosen): gone (2026-12-31). A choice never writes steps; an option's When chosen turning its
  toggle on, the toggles in a Radio group, does it.
- **A toggle's "When it turns on" / "When it turns off"** (`do_on`,
  `do_off`), under its messages (behind ⋯ when there are several; a Pedal
  yes/no's behind its ⋯): after its CC and messages, however it's turned.
- **A page's "When the pedal goes to it"** steps (the page's panel): a step
  going there, the encoder, a group, the page tabs.
- Steps that run steps can't loop (Blue's steps pick a list whose steps
  pick Blue): the Problems list says where, and the rig won't go to the
  pedal until one is taken out.

**Built (2026-12-17): switch states.** A switch's modes are **Steps** (each
press does its steps, as Toggle was), **States**, **Momentary** and **Tap or
hold**. With States, the switch is a list of its own on the Pedal (`sw5`,
named by its label, else "Switch 5"): its panel lists the states, each with a
color dot (click: the palette, and Bright / Dim / At… / Dark), a name, its
When chosen steps ("+ step") and, with "+ a group it names", a group; "+
state" adds one. Each press goes to the next. Momentary is two states:
pressed into the second, let go back to the first. Each state's color is
the switch's light. Turning a toggle switch (its press turning gear on and
off, its light following) into States gives Off and On turning the gear off
and on, in its colors (lit: On, off: Off); the pedal still runs that one
by itself (UNIFIED-CONFIG.md). Back to Steps, the two become the toggle step
and its light again; other states' second state's steps become the press's.
- The expression jacks (as switches) and the encoder's push have Steps,
  States and Momentary too, without colors.
- **What a change keeps, and what goes** (2026-12-18, after the review):
  changing a switch's mode keeps its steps where they fit (into Remembers its
  own state: a toggle's other steps in both states, When let go kept) and
  says, with Undo, what went when they don't. A switch that remembers its
  state edits the knobs of the gear its states act on, when chosen (momentary
  doesn't). Deleting a
  part, an option, a page, a group or a Pedal number leaves what used it with
  an empty pick (a problem to fix), never something else in its place.
  **Clearing a shared switch clears it on every page** (Undo brings it back).
- **State** (2026-12-31, named State from at first, replacing the modes Run steps / Cycle states / Mirror; the owner:
  "no modes, and instead the first thing we set is what controls the state"). A switch's, a
  pad's, a jack's used as a switch (its Continuous / Switch / Mirror stay) and the encoder's
  press first setting: **None** (no state: each press runs its steps, its LED of its own),
  **Internal** (its own states: what Cycle states was, with Momentary and Initial state), or
  **Follows…** (named Gear, then External, at first: it also picks switches, pads, groups and
  the Pedal's variables; the owner liked Follows), picked on the left as a group's gear is (`pick_source`: gear with a toggle or a
  list, the pedal's body for the Pedal's, a group, or a control on the drawing; itself and what
  can't be dimmed). Gear with several toggles and lists asks **Which** beside it. The three are one radio group, its last button the picker: it starts a pick, and once
  picked names what it follows ("Follows Drive · on", "Mirrors Footswitch 2"); Which, under it,
  when the gear has more than one. Then what was
  picked decides the rest: a toggle or a list, the states are its Off and On or its options,
  read-only names (no + State, no ✕), each a color and steps of its own, following it however it
  changes (the list's options kept in step: `sync_following` in `prune`); its steps run only when
  a press here moves to that state, or with **Runs on every change** (off by default) whenever it
  changes (the control's `every_change`: the steps stay where they're shown, on its states; the
  pedal runs them with the source's). A control with states: its states followed the same way
  (Runs on every change too; that control's own state steps are its own), with **Mirror** (`same_as`: pressing it presses that one; a control without
  states can only be mirrored, so picking one mirrors it). A group: each press applies it, lit
  while the rig matches it. A pad the computer colors (a footswitch's, with such pads in the rig: not
  pads the pedal plays, which it colors, nor a MiniLab's: `computer_pads`;
  2027-01-01: it was "A pad's color" in Lights when): lit in that pad's color as the computer sends it
  ("Follows Pads · A2", Which among the gear's pads), its LED just a line saying so, its steps its
  own (the light `{"pad", "part"}`; a press pressing a pad, the pedal's own Pad record, reads so too).
  Mirror stays what a press does; following a pad, what it shows. A press turning a toggle with its light following (the plain shape)
  reads as Follows too, its toggle step hidden; Which another toggle keeps it plain; "+ A color and
  steps for each state" makes it the states, and **Back to one color** (`unstate`: while they have no
  steps of their own and aren't Momentary) the plain shape again, lit in On's color. Each state's link (its first step, the turn or pick) is never shown (`StepList.skip`,
  `link_skip`). Changing it keeps what fits (the states' steps by id with the same source, else
  by name, never by place; one state's steps alone to None or a group; another control's colors
  for new states) and says how many steps had nowhere to go, with Undo. It's written down
  (`state_from`, `pin_state_from` before any edit of the control and of its states' steps), so
  no other edit changes it: a first step that toggles and a light following it stay None,
  steps after a plain toggle or another LED stay Follows, two Internal states turning one
  toggle stay Internal. A following control's states can't name a group (that would stop it
  following); the drawing's pickers don't offer a following control's states (it's what it
  follows); a control's panel says what follows it (**Followed by**, beside Mirrored by);
  Cap'n's **Controls with states** says "follows X" for them. A new step in a state's or an
  option's When chosen is Turn on.
- **Switch modes, smaller** (2026-12-17; named 2026-12-31; State above replaced the modes):
  **Run steps** (each press runs its steps, its LED following what they turn on), **Cycle
  states**. Momentary went into Cycle states as its **Momentary**, offered with two
  states (it's still the two states, pressed into the second, released into
  the first). **Initial state** (without Momentary) picks the state
  it's in at power-on, shown without running its steps: by default the one
  state shown off, else the first; for two states turning a toggle, where
  the toggle starts (its "Initially on"). The jacks and the
  push have Acts on gear and Remembers its own state too.
- Cap'n's panel lists **Footswitches with states** (the list, its states,
  "open" to the switch). Anything reads and sets them as it does any list:
  Pick, Next, If, lights, groups.
- **Apply group**, **Clear group** and **Store in group** take "a group" or
  "the group a list names" (a list, typically a switch's states, whose options
  name groups). Store in group makes what the group's parts are when it runs
  what the group sets, kept on the pedal (a user's scene: hold to store, tap
  to apply); the group's panel says so, and what it lists is where it starts
  (SCHEMA-V1 §3). It replaced the snapshots the editor never made (2026-12-18).
  The owner's case: switch 5 is Clear / Orange / Blue, Orange and Blue naming
  groups; switch 10 is Off / On, On applying "the group COLR names", Off
  clearing it.
- **Swap with** (the switch panel's Move): the job goes to another
  switch, and that one's comes here; what names their states follows. Pages
  added or deleted, and a switch made the same on every page (or not), carry
  references to its states the same way.

- **Settings** has the rig's hold time (the rig's own steps are Cap'n's:
  "The Pedal", above).
- **Tempo** (Settings, under Hold time; UNIFIED-CONFIG.md, "Tempo"; FIRMWARE-CHANGES 119): the
  rig's **Tempo** in BPM (40 to 300, 120 left out of the rig), and **MIDI clock out**, a box
  a port: USB always, DIN on a device with DIN jacks, Wireless on one with a wireless port of
  its own (the ESP32-S3's BLE MIDI; the STD10's radio is DIN's wire, so it shows DIN alone, as
  its menus do), and any port the rig has on anyway, so it can be turned off (`clock_out`,
  none left out). Tempo's ⓘ: "The rig's tempo as it starts, in BPM (beats a minute). A Tap
  tempo step changes it as you play, and the pedal keeps it where you left it; a MIDI clock
  coming in sets it while it runs. Steps and If… can use it: the Pedal's Tempo." MIDI clock
  out's: "Sends MIDI clock (24 ticks a beat) at the rig's tempo on these ports, all the time,
  so delays, loopers and drum machines that follow MIDI clock keep time with it. It doesn't
  start or stop them: a Start / Stop / Continue step does. MIDI thru doesn't pass on a clock
  heard on these ports: the pedal sends its own." The rig's tempo changed reaches the pedal
  at once (the tempo playing with it); a tap changes only the one playing, never the rig.
  The live tempo isn't shown apart from the pedal's screen (its popup after a tap): a real
  pedal's would need a stream event, a SysEx protocol change.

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
| Lit while *X* is on | color `cond` on one bool |

- Only exact, canonical matches fold. The same thing written differently stays
  as raw steps, so folding never changes what's written back.
- **Unfold in place:** "show the parts" on a pattern step swaps it for its raw
  steps, indented the same. Parts that still match fold up again next time;
  parts that don't stay as parts. Nothing about folding is stored.
- The add-step menu leads with patterns ("Turn an effect on / off / flip"); the
  raw steps are under their own headings (Memory, MIDI, Decide, Time…).

The same idea one level up is the recognizer in `UNIFIED-CONFIG.md`: steps
that amount to a standard switch are stored as one. Adding the first step to a
standard switch rewrites it as steps doing the same job (`model.as_steps`): a
memory of its own for on/off (`<id>_on`), its CC and extra messages sent from
that (a toggle's reads "Toggle on and off, sending CC 20 (127 on, 0 off)"), an
incoming CC on its number setting that memory when its light follows MIDI, and
a light that follows the memory in its palette colors. After every step edit
the switch is checked the other way (`settle`): if its steps rewrite back into
exactly the same steps, and nothing else uses its memory, it's standard again,
so taking the extra steps out undoes it.

## The device

The rig's own switches, jacks, encoder and screen are a device's, and the editor
draws the one the rig is for (`web/editor/app/device.nim`, 2026-12-27): an iCap'n
pedal, a board of one's own, or **This device** (no hardware: the rig runs here, in the app, its
plugin or the editor's simulator, with a screen of its own: this device's; "No device", then "App",
before 2026-12-30). In the plugin its MIDI goes out through the host; in the app and a browser the
simulator's MIDI reaches no port yet. The rig says which in its `editor` block
(`editor.board`), never sent to the pedal, fingerprinted or synced (`rig_key`
drops `editor`): absent, the STD10 (every rig from before, the examples); a
shipped board by its key (`{"key": "s3_supermini"}`, `boards.nim`'s `board_by_key`);
one described in full (its name, its switches' rows, LEDs a switch, jacks,
encoder, how much of a label its screen shows: 0, none, and whether it has a
battery); or `{"key": "none"}` (This device).
The drawing follows it, under the **Cap'n** heading whatever the device (its
Device menu names it): the switches by its rows (a gap where a row is short),
a dot for one LED a switch, its jacks and encoder if it has them, and its screen,
always (one it hasn't, drawn as it would be: "Layout", above). Where a board's screen and encoder
are is known for the STD10 (`device.hardware_layout`): between its switch columns as
on it, the screen between 2 and 3 (and 7 and 8), the encoder between 3 and 4 (8 and
9), across both rows, the expression pedals side by side under them. Anywhere else
(the DIY boards, one described in full) it's drawn as before: the switches, then the
jacks stacked beside the encoder; its screen in a box of its own at the pedal's right
(the box is the body too: a click opens Cap'n, picking it's the Pedal). This device draws
that box alone, larger, with the encoder's buttons (a Start a rig card under it while the rig has
nothing). The simulator runs as
that board (the host engine's `board`: a shipped one's key, one described in full
its description, `board_io.board_from_description`; This device, the STD10; one with no screen
of its own with `+screen`, given the STD10's: `sim/host/api.nim`), and the label
checks, the knob layouts and the Screen settings go by it (`check.drawn`).

What the device hasn't (2026-12-29): the rig's controls past its switches or jacks,
or the encoder on one without, are problems that don't block (`check.device_problems`:
"The ESP32-S3 SuperMini has 6 footswitches: Footswitch 8 does nothing there"; on This device,
every one of the pedal's own: "This device has no footswitches"; on one with no
screen of its own, what opens or reads the tuner, and its own steps); nothing is trimmed,
since the rig may be for another device too. The Pedal's built-in parts follow it in
pickers and its panel (`device.lacking_parts`, `model.lacking`): with no battery, its
charge, On power and Has a battery aren't offered; with no screen, the tuner; on This device, the
brightness neither (the firmware reads them anyway: 100, yes, no).

Connecting a pedal (its READ target 3, `board_to_json`): a rig that names none
(or nothing) is drawn for it and keeps it (`adopt_device`: not an edit, nothing
to undo; one naming nothing on an STD10 stays so). A rig for another device stays
drawn for its own (nothing is trimmed: what the connected one lacks does nothing
there), and a note says so, with **Draw it for the …**. Cap'n's heading has a
**Device** menu (the shipped boards, a connected one described in full, This device: one
edit, Undo); on This device the drawing is the screen alone, in its box (a click there: Cap'n,
the rig's own steps and memories).
Add gear starts with **iCap'n** (Connect one…, the boards) while the rig has none,
and finds them when searched ("icap", "pedal"). **Built** (`node sim/editor_device_selftest.mjs`: the STD10, the
SuperMini (its screen drawn at its right, only the MIDI log offered, no Tuner), a board described in full, This device (its screen larger, with its buttons; Status and the log offered, the Tuner too); `node sim/editor_connect_selftest.mjs`'s
"another board": a SuperMini connected, drawn, kept, still drawn disconnected).

**Built (2026-12-27, later): the first launch.** A new user (no rig stored) starts with
an empty rig on This device ("My rig", `{"key": "none"}`), and under its screen, a
**Start a rig** card while the rig has nothing (no device, gear, controls or groups):
**Connect** (a pedal connected draws the rig for itself, as above), **Add an iCap'n** (Add
gear, its iCap'n first) and **Open an example** (Clovis Comet, in the empty rig's place).
The examples keep their device (the STD10). `?example` on the
editor's address (or `?example=<id>`, `snapshot-groups`, say) opens that example instead, on a
first launch only: the editor's tests start from the band rig so.
(`node sim/editor_gear_change_selftest.mjs`.)

A second iCap'n (the owner, 2026-12-29) is a controller like the MiniLab, never a second
leader: a rig or mode loaded on it makes its switches send and take known CCs, mapped as
the lab is (gear data and that rig; nothing new here or in the firmware).

## The pedal

There is one mode. The pedal on the screen is always live and always
playing: the simulator (the firmware's own code on the host engine, `sim/host/`;
`?engine=nemu`: the real firmware image on the emulator; booted with what sending
the document to a pedal with the default config would store: `rules/upload`'s
program and config blob), or a real pedal once one is connected (its own
screen, mirrored: `MIRROR.md`). The panel, Undo (⌘Z), dragging and "+ page"
are always there too. Every edit goes to the pedal as an upload, which keeps
its state (what's switched on, the memories, the page): nothing restarts.
Undo is an edit like any other, so undoing while playing keeps what's been
played. Its screen and LEDs are the pedal's; the MIDI it sends is listed under
its screen and lights the gear's chips. **↻ Restart**, beside ⚙ Settings over the
pedal, restarts the simulator: a fresh pedal with this rig, on its first page (a
real pedal restarts itself, so it isn't there when one's connected). The left is
in sections, full width and shaded in turn (two close colors): Groups, Gear, the
pedal (its page tabs with it), then each controller. Each has a title bar, all of it
a button but its own buttons and menus (the pedal's device menu, Restart, Settings):
a click **folds** the section to it (folded, the groups' and gear's say how many),
kept per rig in the browser; one with nothing in it starts folded, and anything added
to a section opens it; picking something for a step or choosing a group's gear
shows them all again meanwhile. The lines from what's selected to what it's
connected to leave each from the side facing the other, at the nearest point of it.
**Built.**

- **A click on a switch** does what the toolbar says: **Select** (the arrow, at
  every load, the pointer an arrow) selects it without pressing; **Play** (the
  hand, the pointer a hand over the left's switches, groups and gear) presses it.
  V picks Select, H Play, and so does Esc (when nothing else is open for Esc to
  close); none of them while a text field has focus. For one
  click, ⌘-click (Ctrl-click off a Mac;
  on a Mac Ctrl-click is a right-click) does what the other setting's click
  does (in Play it selects, in Select it presses), and ⌥-click (Alt) only
  presses, in either. Shift and the right button are kept free (several
  selected; a context menu). While gear is being picked for a step, or a
  group's gear chosen, a click that selects goes to that, as on the left.
  The keys 1–0 press the switches.
- **In Play, the left shows only what's live:** lit switches, gear's state
  (LEDs, options, knobs), the groups the rig is in, the screen. What's related
  to the selection and the lines to it don't show (they do in Select);
  what a ⌘-click selected is still marked, while the panel shows it. A click
  on a **group** applies it on the pedal, and on **gear** with one on/off part
  turns that on or off, exactly as a step would (its MIDI, the memory, the
  lights, the log; SysEx DO, `SYSEX.md`). Gear with no on/off part, or
  several, does nothing (which one?). Gear a standard footswitch runs is the
  pedal's own, so that switch is pressed instead. ⌘-click selects either; in
  Select a click selects as ever, and ⌘-click or ⌥-click (Alt) applies or
  flips. A tap on a touch screen is a click.
- **A controller's pads** (gear with `pads`: Known gear "Akai pads (MPK / APC
  colors)") are a row of cells under the pedal, each lit as the pedal lights
  it (the color message it sends: CONTROLLERS.md, "Pads you play"). In Select a click
  opens the panel a footswitch gets (label, its steps and their events, states,
  light; no exclusive group or knobs to edit), the control made at its
  first edit; a pad without one is dashed. In Play a click presses it: its
  Note On to the pedal (the simulator, or a real one), Note Off when let go,
  as the controller would send it. A pad played this way is always the
  program's. **Built** (`node sim/editor_pads_selftest.mjs`, Chrome, both engines).
- **A controller's knobs and faders** (gear with `dials` or `faders`: Known
  gear "Arturia MiniLab 3 (knobs, faders, pads)"; CONTROLLERS.md) are cells
  above its pads, each showing the first gear knob it turns (named as the
  pedal's knob screen names it: "Muff Level 70") at the value the pedal says,
  dashed while it does nothing. **Each controller is drawn as
  the pedal is**, under it: a panel of the same metal (a MiniLab's wider, as
  it is), its labels in the switches' type; a knob as the pedal's encoder,
  its pointer where it is on a scale filled to it (orange, as the expression
  sliders); a fader a track filled to where it is, with its cap; a pad a
  square lit as the pedal's rings are (an LED's look, glowing when bright).
  Where it is: a fader where Play left it (till then, at the gear knob's value:
  it takes over from there); a knob at the gear knob's value, however that got
  there (one turning none, where Play left it). A
  MiniLab 3's is laid out roughly as it is (a click around its cells selects the gear, as the
  pedal's body does the pedal): its screen and main encoder on
  the left (the screen about 20 characters across, as small as the MiniLab's against its knobs;
  it shows what the pedal sends the MiniLab's, two lines as on it, a
  popup's knob dial or fader gauge beside them: the simulator's,
  or a connected pedal's as it comes out its USB port, since its stream carries
  no SysEx; its pads' colors the same) (the encoder a cell of its own when the gear has its `encoders`
  part: selected, it opens the same panel as a knob's), its knobs
  in rows of four, its faders, its pads in rows of eight (a MiniLab's 16 a
  bank at a time, as on it: a **Bank A** / **Bank B** switch over them, B's
  still Pad 9 to 16; a pad selected from elsewhere shows its bank); a narrow window
  puts the screen and encoder on a row of their own, then the knobs, then
  the faders. In Select
  a click opens its panel: its CC, read only ("From the MiniLab 3: CC 86 on
  channel 1": the gear's Knobs set it), its modes (**Turns gear knobs** or
  **Mirrors a knob or expression pedal**), and, turning knobs,
  **Moving it turns** as an expression pedal's (the knobs it turns,
  "+ Add a knob", ✕ each, the first leading; the last one gone, the control
  goes), and its Range (the first knob's, or its own inside it).
  **Mirroring** (CONTROLLERS.md, "Mirroring") is a mode beside a control's
  others, named for what it can mirror: "Mirrors a pad or switch" (a
  footswitch, a pad), "Mirrors a switch, pad or knob" (a jack), "Mirrors a
  knob or expression pedal" (a knob, a fader, the pedal's encoder among its
  uses), "Mirrors an encoder, knob or pedal" (a controller's encoder). Picked,
  it picks on the pedal's drawing (a banner says so; Esc cancels): the
  footswitches, jacks, encoder, pads and a controller's knobs, faders and
  encoder are all there to pick. What it can't mirror is dimmed, and a click
  on one says why (`model.same_refusal`: the shape, pressed or turned; one
  level; not itself). Mirroring, the panel says what (a link to it, **Pick
  another…**) and how it behaves; another mode makes it its own again, empty.
  Its own steps, states, light, knob editing and knobs go. A pad's cell is named as
  the control it mirrors ("CHO", "FS3"), a knob's or fader's as the gear knob that
  control turns ("Muff Level", its value under it; turning none, as the control:
  "EXP 1"; a cell's name shrinks to fit, from 10px to the value's 8.5px, then takes two lines), with a bare link mark in its top right corner (its own name in its title;
  a footswitch's mark says what it mirrors: "⇄ Pad 2"; a jack's row and the encoder
  say it as their name), and the mirrored control's panel lists its mirrors (**Mirrored by**),
  each a link. The gear's table of knobs says "Mirrors Footswitch 3" in its
  Turns column. A footswitch mirroring one, without a label of its own, shows
  that one's (a pad's: its label, else its name); the pad's panel lists it. In Play a drag up or down, or the wheel, turns it: the CCs it would
  send to the pedal (the simulator, or a real one), as the gear's Knobs turn
  says (relative 64 ± the turn; absolute, and a fader, where it is: Play
  keeps that position, starting at 64; an absolute knob turned on past an end
  sends the end again, as a MiniLab's does). A MiniLab's pads are lit in the RGB
  the pedal sends them (solid: it has no blink), drawn as that looks on an
  LED as the pedal's own are (`model.minilab_led_hex`); a pad the rig doesn't
  play is dark (the pedal sends it nothing). Its screen is drawn as the
  hardware's, white on black, two lines: the pedal's last popup for 2 s (its
  title, the value, and a bar at it, framed), else the text it last sent it
  (a change from the pedal, then the rig's name and page); dark until the
  pedal sends it something (the simulator only: a real pedal's stream
  doesn't carry SysEx). A dot, green connected or gray not answering, by its maker (the stream's EVENT 14 bit). The
  gear's panel sets the Controller (Akai, MiniLab 3), Knobs turn (relative,
  absolute, two's complement), the Pads' channel, and its knobs', faders' and encoders' names and CCs (an encoder's pushed CC too);
  "+ Controller knob" and "+ Fader" add them. **Built**
  (`node sim/editor_minilab_selftest.mjs`, Chrome, both engines).
- **The expression pedals** are always playable (the slider, a jack's
  switch); their names select them (as the setting says). **The encoder**:
  scrolling over it, or over the pedal's screen, turns it; in Play it's handled as
  the real one: dragged up or down, turned (a click every 10 px), clicked, pushed,
  held, pushed till let go (the pedal times the hold: its setup); in Select a click
  selects it. A MiniLab's encoder on its drawing the same, its turns a message a
  click (65, 63) and its push its push CC. Both are drawn as the simulator draws
  its own: ridges round the rim (8: the simulator's 16 crowd one this small) that turn 11.25° a click (animated; one
  mirroring the pedal's turns it too), and sunk while pushed (a click shows a
  moment after).
- **A press on the pedal itself** (a real one, or the simulator's own input)
  only plays, whatever the setting: it never selects (2026-12-18; it selected
  in Select before), so a rig edited here can be tried on the pedal without
  losing one's place.
- **Pages:** the editor's page is the pedal's. Its page changing (a switch's
  step on the Pedal's page, the encoder) moves the tabs; a tab moves the pedal (SysEx
  PAGE, `SYSEX.md`, for a real pedal and the simulator alike). A page just
  added goes on the pedal once the upload that brings it is in. A page's
  own settings: the ✎ on the current tab (any tab, hovered), or ⌘-click on a
  tab, which leaves the pedal where it is. The pages are the pedal's own
  (UNIFIED-CONFIG.md, "Pages"): a switch with a plain job on each page, and a
  switch whose only step goes to the next, the previous or a page, is
  standard, so a rig of those has no program; pages the pedal's menus add,
  rename, move or delete come back with the rig. The pedal has at most 8
  pages: a rig with more can't go (the ⚠ says so). These are the pedal's
  alone: there are no pages of the rig's.
- **What's each page's own** (the owner's rule, 2026-12-30, the pedal and
  controllers alike: `model.paged_by_default`): only what has a state of its
  own that software can't change is the same on every page as it starts, the
  pedal's expression pedals and a controller's faders. The rest is each page's
  own: the footswitches, the encoder, a controller's pads, knobs and encoder.
  The first page added makes what there is the first page's, and a new page's
  do nothing till they're set up (a pad dark, a knob turning nothing). A
  control's **Global** (a footswitch's, the encoder's, a pad's, a
  knob's, a fader's) changes it: on, every page takes this page's (each page's
  own kept meanwhile); off, each page its own, from what it had before, else a
  copy of this one (as the pedal's menu does). Two stay the same on every page
  whatever: the encoder doing one of the pedal's own jobs (scrolling the log,
  the brightness, changing the page: `pedal_wide`; choosing one makes it so),
  and a mirror of whatever page (CONTROLLERS.md, "Mirroring"; choosing that
  makes it so). An expression pedal has no Same on every page: it's always so.
  The encoder its own on each page is the program's (the config's records have
  no page for it: UNIFIED-CONFIG.md, "Pages"), so a rig with one has a program.
- **A controller's pages** are its own (CONTROLLERS.md, "Pages"), handled as
  the pedal's: tabs on its drawing (the one it's on lit; + adds one and goes
  there; a click takes it there, on the pedal too: SysEx DO `<gear>.page=<page>`,
  and the pedal saying its `<gear>.page` memory moves them; a select-click or
  ✎ opens the page's settings: its name, the pads and knobs on it, Earlier /
  Later, Delete; drag them to reorder; When the MiniLab 3 goes to it, its steps, as the
  pedal's page's: the page's `do`). The tabs and the page's settings are
  the pedal's own (`page_tabs`, `page_panel`, given whose pages), and in a short
  window they shrink with its drawing as the pedal's do. Its gear panel has
  nothing of pages, as the pedal's own hasn't. Steps change its page as the
  pedal's: Pick an option on its Page, or Next / Previous option. What's each
  page's own is as on the pedal (below): its pads, knobs and encoder are, its
  faders the same on every page.
- **Mirroring one that's its own on each page**: picked, the mirror is that
  page's (the one shown), whatever page shows; its panel's "Which page's" picks
  another page or "On whatever page … is on". What it mirrors made the same
  on every page, it mirrors that; made its own on each again, the page that
  was shown's. A page deleted takes the mirrors of its controls with it.
- **A radio group** (UNIFIED-CONFIG.md, "Exclusive groups") is made in the group: its
  panel's **Radio group**, its footswitches clicked in as any group's (each the toggle it turns;
  its number on the pedal the lowest free, never shown; with all 8 taken, the program's). A
  switch's panel says the radio group it's in, linked, or None (its ⓘ: how to put it in one)
  (2026-12-30, the owner: no Group menu on a switch, the pedal's numbered groups the pedal's only). A switch with
  steps in one is fine: the program does it. So is a switch with states of its own (State: Internal) with two,
  one lit and one not: its lit state on, its unlit one off (clicked into a radio group, it starts at its unlit
  one). One with other states shows None, its ⓘ saying why: "In a radio group, turning a switch on turns the
  others off, so a switch with states of its own needs two: one lit for on, one unlit for off." and "This one
  has 3 states.", "Both its states are lit." or "Both its states are dark or dim." A radio group setting two
  members on (two toggles, or a switch's lit state) is a problem: only the last stays on. The pedal calls a group by its name (Setup >
  Rig > Groups renames it there, and the editor's group takes the new one).
- **A rig it can't run** (a problem the ⚠ lists, too big for the pedal's
  flash, or a program needing more working memory than the pedal gives one:
  "The rig needs too much memory on the pedal: its memories and timers take
  N bytes, X over the 8192 the pedal gives them": `rules/upload.nim`, the
  same on either engine; a document with a key nothing reads, opened from a
  file: the compiler's message naming where, SCHEMA-V1 §1) isn't sent: the pedal keeps
  running the last one that could, and the next edit that fixes it goes. It says
  so the same way everywhere (2026-12-30): the ⚠ button solid red, the list
  headed "This rig can't run: …" (the compiler's reason, unless a problem says it
  plainly; "Till then the pedal runs the last version that could"), its errors
  (`Problem.blocks`) first and in red, then under **Notes** what doesn't stop it
  (a step with nothing picked left out, a label cut short, what the device hasn't);
  under the pedal's screen, in red, "This rig can't run: the pedal runs the last
  version that could (⚠)". With only notes the button is quiet (gray) and the list
  has no heading. The app's ⚠ menu lists them in the same order, its errors red.
- **Sending:** "Sending…" in the Pedal bar while an upload is on its way (after a
  quarter of a second, so the simulator's quick ones don't flicker), or
  "Waiting for the pedal's menus…" while someone's using them
  (`PEDAL-CONNECT.md`, "Kept in step"). On the Nim emulator an edit of the band
  rig (13 KB) takes about 0.53 s to upload; on the host engine about 5 ms.
- **The pedal's screen** is never taken over: it shows what the pedal shows.
  It's in the drawing (2026-12-30), small (in a narrow window, a plugin's or a
  phone's, smaller still: the pedal is fitted as before), and a click on it, in
  Select or Play, opens Screen's panel, which has it at its top, larger
  (240 px at most; the simulator's for a board with none): scrolling it turns
  the encoder, a click pushes it, a hold opens setup or goes back. Under it: a
  button that does what holding the encoder's push does, at once
  (no hold ring, no wait): at home a gear (Settings) that opens setup,
  anywhere else an arrow (Back) that goes back, or cancels the keyboard or a
  confirm (the pedal's stream says which: SysEx INPUT 5 and EVENT 13); then
  ↺, ● (push; hold for setup) and ↻. MIDI Teach steps through its list there.
  Scrolling over the drawing's screen turns the encoder too (a detent every
  12 px), and over the encoder itself (a detent every 36 px, the first at once:
  by how far a trackpad goes, not how many events it sends; a wheel's notch is
  one).
- **Picking on the screen:** while gear is picked for a step or a condition (a
  part at once), the screen stands for what the pedal shows on it: the Pedal's
  Tuner, still a part of the Pedal underneath. It shows the tuner (as the
  firmware draws a reading: E2 four cents flat, `screen.nim`), marked as the
  switches are, and a click picks the Tuner. Picking only gear (no part), or
  something the tuner can't be, it's the pedal's body. Choosing a group's gear, it's the tuner
  too, in the group or out (the Pedal's row in the group's panel lists its switches and the
  tuner only when they're in, its own settings only while the Pedal itself is: its body clicked,
  remembered by the editor alone when none is set yet). What the screen stands
  for is a list (`SCREEN_BINDS`): with more than the tuner, a pick shows each it
  takes in turn and a click picks the one shown. **Built**
  (`node sim/editor_onemode_selftest.mjs`, `node sim/editor_device_selftest.mjs`).

Still to come: the steps that ran flash and the lines pulse; compile errors on
the step that caused them, in plain words.

Why the firmware and not a second simulation: the editor would otherwise
carry its own model of standard switches, LEDs and the screen (the text
editor's Play does: `bridge.nim`'s `Standard`), which drifts from the pedal.
With the firmware there's nothing to keep in step, and what you play is what
the pedal does, screen included. The rules runtime is still checked against
the reference engine natively (`tests/test_rules.nim`), which is faster.

What it costs, today:
- It boots at full speed to the home screen (about a quarter of a second),
  then runs in real time.
- There's no USB in the emulator, so the firmware also copies MIDI out into a
  tagged ring in RAM when it finds no second core (only ever in the
  emulator); the simulator reads that (`takeMidi`). MIDI in is the same in
  reverse (`sendMidi`).
- The page loads the simulator's code (`sim.bundle.js`, 138 KB) and the host
  engine (1.06 MB; 0.37 MB gzipped); the firmware only as a pedal connects (its
  description, 0.5 KB) and for an update (one slot, 0.45 MB). The emulator
  (`?engine=nemu`) fetches its wasm and the firmware it boots instead (0.5 MB
  gzipped together). The editor's own app.js is the biggest part (3.3 MB, 0.44
  MB gzipped; minified on the published site, 0.3 MB).
- The host engine has none of the pedal's memory limits: the editor refuses a
  rig past the pedal's flash regions or its program's working-memory budget
  (`rules/program.nim`, `WORKING_MEMORY_MAX`), and `sim/upload_heap_selftest.mjs`
  checks on the emulator that rigs that size fit its heap (`sim/README.md`,
  "Memory").
- It starts from the default config, not the connected pedal's.

## Things the UI has to show

- A double-tap delays that switch's press by 300 ms: say so where it's added.
- On a switch with params, hold already means "edit params": adding a hold
  handler asks which.
- An advanced control can't watch another advanced one directly; pickers offer
  the memory they share instead, so it never comes up as an error.
- The editor keeps several rigs (the name menu lists them; each has an id of
  its own, `editor.id`, made when it's created). Examples and files open as
  new rigs, so nothing replaces the one you're on; an example opens under the
  name it's listed with (the document's own; what it shows beside it, in
  small type). Deleting one offers Undo. Each rig has its own undo history,
  starting empty when it's opened. Connected to a pedal that keeps rigs, the
  list is both places' rigs, one row a rig, marked only where it's in one
  (`PEDAL-CONNECT.md`, "Your rigs: one list"): there are no rigs built into
  the pedal, the examples are the rigs to start from.
- Connecting to a pedal syncs the rig through a dialog when the two differ
  (`PEDAL-CONNECT.md`).

## How it's built

- Nim, compiled to JS, with Karax (MIT, vendored in `web/vendor/karax` with
  a one-line fix for Nim 2.4). The document model (`app/model.nim`) is plain
  Nim over `JsonNode`, so its tests run natively, and the page compiles
  documents with the same compiler the pedal's programs come from, in-process.
  Preact (with htm) was the first choice and the first version; driving it from
  Nim would have meant a hand-kept bridge, and htmx swaps HTML from a server,
  where everything here runs in the page.
- Components don't assume the page around them, so the mobile app can show
  them in a web view. Talking to the pedal goes through a small transport
  interface (send, read): WebMIDI on desktop, the app's native side in a web
  view (iOS web views have no WebMIDI).
- Undo and redo for every edit from the start.
- The JSON tab gets CodeMirror 6 (MIT) and a JSON Schema for the format.
- Desktop and laptop split screen first; the page stays readable on a phone
  (the panel becomes a bottom sheet), but phones use the app.

## Order

1. The rig forms: effects, groups (three modes), snapshots. **Built:**
   `web/editor/app/` (`model.nim` edits the document, `main.nim` is the page, its areas in `main/`,
   `web/editor/build.sh` builds it; tested by
   `nim c -r --hints:off tests/test_editor_model.nim`). It shares the text
   editor's draft, so controls are still set up there until step 2. The pedal
   is drawn on the stage, with each switch's name.
2. The pedal picture with the side panel, standard controls first. The
   picture and Play (the simulator) are built, and the switch panel edits
   standard switches (name, short name, mode, CC and channel, light and its
   colors from the default palette). It's one panel for every switch: an
   advanced one says which features make it advanced ("so it can't be
   changed on the pedal"). A switch or expression pedal the document doesn't
   mention, or gives nothing to do, is disabled on the pedal: it sends
   nothing, as the editor shows it (what it would send stays on the pedal). A standard switch's extra messages are edited there too:
   one each way, as on the pedal (more either way makes the switch advanced,
   UNIFIED-CONFIG.md, "Which switches are standard").
   The knob (the encoder, and its push) and the expression pedals open the
   same panel when clicked: standard ones are edited as on the pedal (what
   it sends, on which CC, its range, whether it follows its CC coming in);
   a pedal's calibration stays the pedal's own (the document leaves it out,
   and `rules/document.split` keeps the stored one). Advanced ones show
   their steps as sentences for now.
   A continuous expression pedal's panel has **Calibration** while a pedal or the
   simulator runs (FIRMWARE-CHANGES 116): what the pedal keeps ("Not calibrated: the
   full range", or "Heel at 10%, toe at 90%"), **Calibrate…** ("Rock it heel to toe,
   then Save": the reading and the heel and toe found so far, live; Save once they're
   an eighth of the range apart, Cancel) and **Reset to full range**; ⓘ: what it's
   for, and that it's the pedal's, not the rig's. Over SysEx: CALIBRATE and SETTINGS
   11.. (SYSEX.md, "Calibrating a jack"). On the simulator its slider is the jack's
   reading (the ADC's 12 bits), so dragging it part way calibrates as rocking a real
   pedal does; the editor keeps the simulator's calibration and puts it back each time
   the simulator restarts with the rig (it isn't the rig's, so the restart drops it).
   Its **Curve** (the rig's, under its range, FIRMWARE-CHANGES 117): Linear, Logarithmic or
   Exponential (the document's `curve`, left out when Linear); ⓘ: "How the knob follows the
   pedal. Linear: evenly, heel to toe. Logarithmic: most of the change comes in the first part
   of the travel from the heel, leaving fine control near the toe (half way is three quarters
   of the range). Exponential: fine control near the heel, most of the change near the toe
   (half way is a quarter)." Set up as a switch, or mirroring, it has none.
   A step **Sweep a knob** (FIRMWARE-CHANGES 118; after Set a knob or number in the step
   kinds): the knob (a gear's, from the part picker), "to" a value (in its range, 127 at
   first), "over" so many ms (1000 at first, 1 to 30000), and **and back**; ⓘ: "Moves the knob
   smoothly from where it is now to this value over the time given; with and back, back again
   over as long. A wah or a volume swell without rocking a pedal. It sends the knob's CC as the
   value changes, every 10 ms at most. Moving an expression pedal that turns this knob stops the
   sweep where it is." One on a number or the Pedal's says it sends nothing (a problem).
   A step **Tap tempo** (FIRMWARE-CHANGES 119; after Send MIDI in the step kinds), nothing to
   pick; ⓘ: "Sets the rig's tempo from the time between presses: the average of the last four,
   and a pause of 2 seconds starts the count again. To tap a delay's or a looper's tempo as
   well, put its own tap step beside this one. While a MIDI clock comes in, the clock has the
   tempo. A switch with this step blinks with the tempo (its LED's Blink with tempo)." A switch
   whose first step it is gets a light that's Always lit (in its color: it flashes with the
   beat), and with nothing else it's the pedal's own Tap tempo switch (standard).
   A step **Start / Stop / Continue** (after it): which (Start at first); ⓘ: "Sends MIDI Start,
   Stop or Continue on every port (real-time messages: no channel), to start, stop or carry on
   a drum machine, looper or DAW that follows MIDI clock. Start goes from the top, Continue from
   where it stopped. The pedal never sends these by itself."
   A footswitch's LED has **Blink with tempo** when it has a light (its own or its states') and
   isn't mirroring: on by itself with a Tap tempo step in its press (off writes `"blink":
   false`), off for the rest (on writes `"blink": "tempo"`), nothing written while it's what the
   switch does anyway; ⓘ: "Flashes its LED on each beat of the rig's tempo while it's lit (a
   quarter of the beat, at the dim level between), so the tempo shows at a glance. On by itself
   for a switch with a Tap tempo step." A light with a reactive `blink` of a file's has none. The
   editor has no switch modes of its own: a Tap tempo switch is a switch whose step is Tap tempo.
   The Pedal's built-in **Tempo** (a number, 40 to 300) is among its knobs wherever one is
   picked: Set a knob or number ("to 100 BPM"), If… ("the tempo is at least 100 BPM"), its
   Built in table ("The tempo playing, 40–300 BPM: the rig's to start (Settings), then Tap
   tempo's, a MIDI clock heard's"); Sweep a knob refuses it (it sends nothing).
3. Steps and patterns. **Built, first pass:**
   - Each "when…" lists its steps as items (`model.step_items`), common jobs
     folded with their pickers in place: flip / turn on / turn off an effect,
     pick or go to a snapshot, next in a group, send a message, flip / set /
     step through a memory, and the switch's own toggle-and-send. Items move
     with ↑ ↓ and come out with −.
   - "If [subject] is [state]" (the switch itself, an effect, a memory and
     its modes, a standard switch) with its then and otherwise lists, and
     "After [ms] ms" with its own, are edited in place like the top lists.
   - "+ step" offers the jobs, a new memory, if and wait. "+ When…" adds
     released, held, double-tapped, "when it hears a CC" (which number),
     "when another switch changes" (which standard switch), or "when
     tapped" (let go before it's held: a release whose one step is "if it
     wasn't held", shown as its own list), so a tap and a hold can do
     different things.
   - The light is a form when it's a common rule: following its first step
     (and, for a toggle, **While … is off**: lit while it's off, still so when the steps change),
     while pressed, one color (Always), or **If…**, last in the menu (a condition and its color; each **Else if**, its
     condition and its color; **Otherwise**: the rig's dim level, or Another color: the switch's own
     color to start, at the rig's level, its brightness set and another color picked if wanted; 0% is
     off), or off. (2026-12-18: If… took "While…" and
     "Depending on…": a color per option is an Else if per option. One from a
     file still shows as Depending on…; If… turns it into Else ifs when each
     option's light is a color, else starts afresh. Chosen, If… stays up for
     a condition the first step would give too, so "is off" is one pick away; one as written stays up
     too, though a color picked makes it the same as following the first step.) Colors come from the palette; others are kept and
     shown as they are. What the screen shows is a form too: its short
     name, some text, or a word for each mode.
   - Memories of their own (not an effect's or a group's) are listed under
     the switch: name (its id, so renaming rewrites what reads it) and modes
     (renamed everywhere; one still named by a step or condition can't be
     taken away).
   - Not yet: other raw steps (scenes, set_switch, match…) show as sentences
     and can only be moved or taken out; "show the parts"; the "By mode"
     table. A pedal's send can take where the pedal is as its value. An
     advanced knob or pedal's steps (turned / clicked / held, moved /
     pressed / released) are edited like a switch's.
4. Tracing: the steps that ran, on the live pedal.
