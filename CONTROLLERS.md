# Controllers beside the pedal

Pads, knobs and faders on another device (an Akai MPK mini, an Arturia
MiniLab 3) that a rig plays: pressing a pad does its steps, as a footswitch
does, and the pedal lights it; turning a knob moves one of the rig's gear
knobs, as the pedal's knob editing does. The setup they're for: an iPhone
running a DAW (Cubasis) as the USB host, the pedal and the controller on a
hub, the DAW routing the controller's MIDI to the pedal.

A controller is gear with pads (`pads`), knobs (`dials`), faders
(`faders`) or encoders (`encoders`), and its `controller`, the messages it takes: `"akai"` (the
default: Akai's pad color notes, PADS.md) or `"minilab3"` (a MiniLab 3 in
its DAW mode: SysEx for its pads' colors and its screen). Every MiniLab 3
byte is in one table, `src/icaptain/controllers.nim`, with its source.
Code: `rules/player.nim` (presses, turns, lights, popups), `io_core.nim`
(finding the controller, sending what the player made), `rules/v1.nim` and
`rules/compiler.nim` (the rig's controllers block: program format 19).

## Where it goes

The pedal's USB has two MIDI ports (cables of one USB-MIDI interface,
`csource/usb_descriptors.c`): the main one, "iCap'n MIDI Controller" (cable
0), and **"iCap'n Controllers"** (cable 1). Everything the pedal sends a
controller goes on the Controllers port, never the main one, so a DAW
recording the pedal records none of it:

- the pads' lights (Akai's color notes: with the rig's state, when they
  change, and the refresh; DIN gets them as before, `OUT_CONTROLLERS`);
- a MiniLab's SysEx (its init, screen text, popups, pad colors);
- the Device Inquiry.

Everything else stays on the main port: what the rig sends its gear, the
clock, thru, the editor's protocol (`SYSEX.md`: answered there only),
TUNER, and a footswitch in Pad mode (PADS.md: its notes are for the
computer's software). The pedal hears controllers on either port: a press,
a turn or an Identity Reply on the Controllers port is the same as on the
main one. What comes in on the Controllers port is never passed thru (the
USB thru setting echoes the main port's only), and the only frame of ours
answered there is CONTROLLERS (`SYSEX.md`: the rig's controllers, for a
plugin that asks). So route the controller to and from "iCap'n
Controllers", the gear to and from the main port.

Where there's no second port it's all on the one: gear mode (USB-HOST.md:
the pedal the device's host; its controller traffic goes to the device), a
HAL with one (the ESP32-S3 on Espressif's QEMU, its UART). Firmware:
`models/midi.nim`'s `PORT_CTL`, the HALs' cable 1 as USB-MIDI packets
(`usb_midi.nim`: TinyUSB's stream calls keep one message in progress for
every cable, and say no cable on the way in). The simulators have it too:
`takeMidi(PORT_CONTROLLERS)` and `sendMidi(bytes, PORT_CONTROLLERS)`
(`sim/README.md`), and the plugin a second MIDI output, "Controllers"
(`apple/PLUGIN.md`). Checked by `test_live_store` ("the Controllers port"),
`node sim/pad_controls_selftest.mjs` and `node sim/minilab_selftest.mjs`
(both engines: what goes where), `node sim/connect_selftest.mjs` (a pedal
with two ports: connected to by its main one, a controller passed to and
from the other).

The pedal never claims another product's identity: it doesn't answer a
Device Inquiry as Akai or Arturia, and nothing it sends poses as Analog Lab
or any other Arturia software. It speaks to a controller only as a host
script would.

## Pads you play

Pads on a controller beside the pedal (an Akai MPK mini, both plugged into
an iPhone running a DAW that routes the MPK's notes to the pedal) can be
controls of the rig: pressing one does its steps, as a footswitch does, and
the pedal lights it. In a rig, a control of kind `pad` naming gear's pad
(`dsl/SCHEMA-V1.md` §5, "Pads you play"); in the editor, the gear's pads
under the pedal, each opened (Select) to the panel a footswitch gets and
pressed in Play; Known gear "Akai pads (MPK / APC colors)" is the MPK's
sixteen. Always the rig's program (program format 17: `CK_PAD`, its index
the pad's channel and note; `rules/player.nim` plays it, `io_core.nim`
finds the controller).

**In**: a Note On with velocity above 0 on the pad's note and its gear's
pads' channel (`pad_channel`, else the gear's `channel`: a MiniLab 3 sends
its pads on 10 and its knobs and faders on 1) presses it; a Note Off, or velocity 0, lets it go. Held and
double-tapped as a switch is (the rig's hold time; 300 ms to tell a double
tap). Those notes are the pad's: nothing else hears them.

**Out** (an Akai controller, the gear's `controller` left out or `"akai"`;
a MiniLab 3's pads: "The MiniLab 3" below): its light as Akai's color
message, a Note On on the pad's note:

- the **color**: the rig palette's color's nearest entry in Akai's palette
  (`pad.nearest_pad_index`, by RGB distance);
- **lit** (full brightness): channel 7, solid 100%;
- **off** or any lower brightness: the nearest of channels 1–7's
  brightnesses (10, 25, 50, 65, 75, 90, 100%): the rig's off 10% is
  channel 1, the pad's dimmest solid (Akai's protocol has no off-but-tinted;
  10% is what the pedal's own LEDs do for off, so a pad reads like a
  footswitch beside it);
- **blinking**: channel 15, blinking every 1/4 note (at 120 BPM with no
  clock, 250 ms on and off: as the pedal's own blink);
- **dark** (no color, brightness 0): velocity 0 (channel 1);
- a light showing another pad's color (`{"pad": ...}`): that color as the
  computer sent it.

It goes with the rig's state (power-on, a rig loaded, USB coming up), then
whenever it changes, everywhere the pedal sends MIDI.

**Its own messages heard back aren't presses.** A host can route the pedal's
output straight back into it (Cubasis does, as the owner found), and a color
message lands on a pad's note; on the pad's channel too when the gear's
channel is one the colors use (1 and 7 off and lit, 15 blinking), where
it would read as a press, change the light, send another color, and so on.
So a Note On that is exactly (channel, note, velocity) a color message the
pedal sent a pad in the last second (`PAD_ECHO_MS`) is ignored: not a press,
and not heard by `on_midi` either. That covers the lights sent with the
rig's state, on change, and the refresh below. A real press that happens to
match one within that second is missed (the MPK's velocity would have to be
the color's palette number); one arriving later is a press as ever.

**A pad's note is whatever the controller sends.** The MPK's modes differ:
Known gear's 36–51 are its default program's, but in another mode (DAW mode
on an MPK mini IV, say) A1 may send another note (the owner's sends 4, E-2).
Each pad's note is editable in the gear (Pads, Note); the pedal's MIDI log
shows what a pad sends. A pad with a control is
the pedal's to color: color messages on its note don't change it (they're
presses). Pads without controls keep the old behavior above.

## Knobs and faders you turn

A controller's knob (`dials`), fader (`faders`) or encoder (`encoders`) turns
the rig's gear knobs as an expression pedal does: a control of kind `dial`,
`fader` or `encoder` naming the controller's part, its `on.change` the knobs
it turns (`{"op": "knob", "gear", "part", "value": {"input": "position"}}`
steps, nothing else; `dsl/SCHEMA-V1.md` §5) and, optionally, its `range`.
Turning it is the pedal's knob editing from outside: the gear knob's value
changes (one value, wherever it's changed from: the controller, the pedal's
knob editing, a step, a group), its CC goes to the gear, and the pedal's
lights, groups and the editor follow. A knob a footswitch edits
(`edit_knobs`) and the knob's memory are one (a knob edited is linked to its
memory, `param`'s state).

It keeps a **position**, 0–127, as a pedal's heel to toe: a turn moves the
position, and each knob it turns goes to the position over its own range
(or the control's `range`, inside the knob's own), as an expression pedal's
knobs do. The **first knob leads**: changed elsewhere (a step, the pedal's
knob editing), the position moves to where that knob is, so the next turn
goes on from there; the others follow it only when it's turned. (Program
format 19: a dial's knobs are its params, the first leading.)

```json
"gear": {
  "muff": {"name": "Muff", "channel": 2, "knobs": [{"id": "level", "name": "Level", "cc": 20},
                                                  {"id": "tone", "name": "Tone", "cc": 21}]},
  "lab":  {"name": "MiniLab 3", "channel": 1, "pad_channel": 10, "controller": "minilab3",
           "dials":    [{"id": "k1", "name": "Knob 1", "cc": 86}],
           "faders":   [{"id": "f1", "name": "Fader 1", "cc": 14}],
           "encoders": [{"id": "enc", "name": "Encoder", "cc": 28, "push_cc": 118}],
           "pads":     [{"id": "p1", "name": "Pad 1", "note": 36}]}
},
"controls": [
  {"kind": "dial",  "gear": "lab", "part": "k1", "range": [0, 100],
   "on": {"change": [{"op": "knob", "gear": "muff", "part": "level", "value": {"input": "position"}},
                     {"op": "knob", "gear": "muff", "part": "tone",  "value": {"input": "position"}}]}},
  {"kind": "fader", "gear": "lab", "part": "f1",
   "on": {"change": [{"op": "knob", "gear": "muff", "part": "level", "value": {"input": "position"}}]}}
]
```

(The form before format 19, `"knob": {"gear", "part"}`, is gone: the
document check says so.)

- **In**: a CC on the dial's or fader's number and its gear's channel.
  Those CCs are the controller's: nothing else hears them (no `on_midi`).
- **A knob's turn**, as the gear's `encoding` says (`controllers.turn_of`):
  `"absolute"` (the default: the knob sends 0–127 where it is; the pedal
  takes the change from the last it heard, so the gear knob moves from where
  it is, not to where the controller's knob is; the first message after the
  rig's state goes, or after the controller answers again, only says where
  it is; turned on past either end a MiniLab's knob sends the end again, so
  an end heard again is a step past it, and a first message at an end a step
  too (`controllers.absolute_turn`): the gear knob never sticks where the
  controller's does, and the two move together), `"relative"` (64 is still, 65 and
  up turn up by the difference, 63 and down turn down) or
  `"twos_complement"` (1–63 up, 127 down to 65 down). A turn of 127 sweeps
  the gear knob's whole range (a 0–10 knob: about 13 a step), the remainder
  kept for the next.
- **A fader** sends where it is (0–127: the position), but only once it's
  picked the position up (soft takeover): when it gets to where the position
  is (within a step), or crosses it. Till then nothing changes, and a
  MiniLab's popup says "Move up to 64" or "Move down to 64" (the first knob's
  value). It lets go when the first knob is changed from elsewhere, and
  picks it up again the same way.
- **An encoder** (`encoders`: `cc`, and its push's `push_cc`) sends a turn,
  64 plus the clicks (65 one right, 62 two left: the owner's MiniLab sends
  62 a click left; the pedal takes it as −2), and its push 127 and 0. Turned,
  it moves its knobs as a relative knob does; its push does nothing (unless
  it's the same as the pedal's encoder, below).
- **Its own messages heard back aren't turns**: a CC exactly as the pedal
  sent one on the same channel and number in the last second is ignored (a
  host looping the pedal's output back; only matters when a gear knob sends
  the dial's own channel and CC).

## Mirroring

A control can **mirror** another (`same_as`, naming it as a control is named):
touching it is touching that one, below the rig, as if it were that one: its
steps, its holds and double taps (the pedal's own timing), the knob editing a
held footswitch opens, the Setup menus the encoder's hold opens and its turns
and clicks there, the pages, the encoder's use (brightness, the log, MIDI,
pages).

```json
{"kind": "pad",        "gear": "lab", "part": "p1",  "same_as": {"kind": "switch", "index": 1}},
{"kind": "switch",     "index": 6,                    "same_as": {"kind": "switch", "index": 2}},
{"kind": "pad",        "gear": "lab", "part": "p2",  "same_as": {"kind": "pad", "gear": "lab", "part": "p9"}},
{"kind": "encoder",    "gear": "lab", "part": "enc", "same_as": {"kind": "encoder"}},
{"kind": "dial",       "gear": "lab", "part": "k8",  "same_as": {"kind": "expression", "index": 1}},
{"kind": "dial",       "gear": "lab", "part": "k2",  "same_as": {"kind": "dial", "gear": "lab", "part": "k1"}},
{"kind": "expression", "index": 2,                    "same_as": {"kind": "fader", "gear": "lab", "part": "f1"}},
{"kind": "encoder",                                   "same_as": {"kind": "expression", "index": 1}}
```

- **One shape.** Pressed: a footswitch, a pad, an expression jack set up as a
  switch (its control has `press`, `release` or states and no `change`); any of
  them mirrors any other. Turned: an expression jack that's rocked, a
  controller's knob, fader or encoder; any of them mirrors any other, and the
  pedal's encoder mirrors one too. A jack mirrors either shape: what it mirrors
  says which it is. **The pedal's encoder** is mirrored only by a controller's
  encoder (its push and hold open the menus). Nothing pressed mirrors anything
  turned, nor the other way round. **One level**: what it mirrors mirrors
  nothing; not itself. Several can mirror one. Anything else is refused, saying
  why (the editor's `same_refusal` and `rules/v1.nim`'s `same_target`). It has
  nothing of its own: no `on`, `states`, `light`, `blink`, `start`, `range`,
  `knob`, `relative`, `turn` (a pad's `label` stays: its name in the editor;
  a footswitch's too: its label on the screen).
- **Pressed, mirroring a footswitch** (a pad, a footswitch, a jack): its
  presses go in as the footswitch's (`io_core`'s `ctl_sw`, beside the editor's
  drive), so a hold is the footswitch's hold, timed by the pedal, a standard
  footswitch's too. A pad or footswitch shows exactly that footswitch's LED, as
  the pedal draws it: its light, a menu's or knob editing's colors (its blink
  as far as a pad can: a MiniLab's shows solid; RGB on a MiniLab, Akai's
  palette on an Akai, sent when it changes and with the refresh as any pad's).
  A footswitch's label on the screen is its own, else that footswitch's. In the
  menus and knob editing a footswitch keeps the pedal's own roles (they come
  before the rig).
- **Pressed, mirroring a pad or a jack set up as a switch**: a footswitch plays
  that control's steps (its holds and double taps by its own gestures) and its
  LED shows that control's light; its label on the screen is its own, else the
  pad's label, else the pad's name (`switch_ctl`, `switch_own`). A pad or a jack
  mirroring a pad presses it (its gestures); mirroring a jack, the jack is
  rocked to the toe and let go (`drive_jack`). A pad mirroring a pad shows its
  light.
- **A jack set up as a switch** is pressed at `EXP_ON_PCT` of its travel and let
  go at `EXP_OFF_PCT`, as a standard one (its first reading is where it is, not
  a press).
- **Turned, mirroring a jack**: a knob or encoder moves the jack's position by
  its turn (an absolute knob as `absolute_turn` takes it: it never jumps), from
  wherever the jack is; a fader picks the jack's position up (soft takeover) and
  then sets it; a jack sets it where it is; the pedal's encoder moves it a step a
  detent. The jack itself moved sets the position directly. The last one moved
  wins (`drive_jack`: the jack moved 3 or more takes it back). A turn below the
  jack's deadband (2) can be lost. On a MiniLab, its popup names the knob the
  jack turns first and its value, as the pedal's knob screen names it (the
  jack's name, "EXP 1", when it turns none), shown once the jack has
  turned it.
- **Turned, mirroring a controller's knob, fader or encoder**: the same, against
  that one's position (`dial_lead`): its knobs move, and on a MiniLab the
  popup is that one's knob, on the screen of the controller turned. A jack or the
  pedal's encoder moving it brings no popup (a MiniLab shows one only for its own
  turn): its text says the change.
- **A controller's encoder mirroring the pedal's**: turned, the pedal's encoder
  turned; pushed, pushed (127) and let go (0), so held it's the hold.
- **Pages.** What it mirrors may be its own on each of its owner's pages (a
  footswitch on the pedal's, a pad or knob on its controller's: "Pages"). With
  a `page` in `same_as` it's that page's, whatever page shows: the editor sets
  it to the page shown when it's picked, and to the page shown when the one it
  mirrors is made its own on each; its panel's "Which page's" can make it
  whatever page that one's owner is on (no `page`), as it is when what it
  mirrors is the same on every page. A pressed mirror of one page's is lowered
  as a copy of that page's control (`v1.lower_mirror`: its steps and light, the
  same memories, so pressing either is pressing the one), so a footswitch it
  copies is the program's (`document.split`); a turned one names that page's
  dial record. Of whatever page: a footswitch's presses go in as now, on the
  pedal's page; a pad's control plays its controller's page's; a knob turns
  the record on its controller's page (`SAME_FOLLOW`, `Player.mirrored_dial`).
  A mirror can be its own on each page itself (each page's mirroring one
  page's, or one the same on every page; a mirror of whatever page is the same
  on every page). A page deleted takes the mirrors of its controls with it.

In the program (format 20): a control's word 16 says what it mirrors
(`same_word`: a footswitch, a jack (`SAME_PRESS`: set up as a switch), the
encoder, a pad (its control), or a dial (`same_dial_word`; `SAME_FOLLOW`, format
22: the one on its controller's page)); a dial's word 5.
`rules/player.nim` turns a mirror's input into `Follow`s (`take_follows`),
which `io_core` feeds in beside the hardware's, or plays the pad's, jack's or
dial's control itself; it sends a pad the LED's look (`follow_light`, from
`push_pixels`), which a footswitch mirroring one shows too.

## Pages

Each controller has pages of its own, as the pedal has its own
(UNIFIED-CONFIG.md, "Pages"): its gear's `pages` (`[{"id", "name"}]`, two or
more; none: one page). There are no pages of the rig's: the pedal's are its
footswitches', a MiniLab's its pads' and knobs'. To change several at once,
a control's steps change each one's page.

- **Its page** is a list of the controller's, built in as the Pedal's page
  is (`parts.parts` makes it: `<gear>.page`, its options the pages): a step
  picks it (Pick an option), steps it (Next option, Previous option), reads it (a light's or a
  condition's "on page"); any control's steps, the pedal's or a controller's,
  change any controller's page. It starts on the first, and is kept as the
  rest of the rig's state is.
- **A page's own steps** (`"do"` on one of its `pages`, the editor's "When the
  MiniLab 3 goes to it"): run whenever the controller goes there, by a step, a
  group or its tab in the editor, not when it starts on it, as the pedal's
  pages' are. They're its Page list's option's When chosen steps
  (`v1.lower_chosen`, the program's `chosen` on `<gear>.page`): no program
  format of their own.
- **A pad, knob, fader or encoder** is the same on every page, as a control
  with no `page`, or its own on each, a control a page (`"page"`: one of its
  controller's pages), as a footswitch is on the pedal's. A page without one:
  the pad dark and doing nothing there, the knob turning nothing. In the editor
  (ADVANCED-EDITOR.md, "What's each page's own") a pad, knob or encoder is its
  own on each page as it starts, as a footswitch is, and a fader the same on
  every page, as an expression pedal is (it stays where it was put: the owner,
  2026-12-30); a control's "Same on every page" changes it.
- **Pads** are one control on the pedal (`v1.lower_slot`): each page's steps
  and light, the page its controller is on choosing; a release goes to the
  page the press was on. Their lights follow the page (the pedal sends a
  pad's color when it changes: `Player.refresh`).
- **Knobs, faders and encoders** are a dial record a page (a dial's word 9
  its page, 0-based, -1 every page; at most 128 dials): a dial's CC moves the
  knobs of the one on the page its controller is on (`Player.dial_of`); with
  none there it does nothing (not the program's `on_midi` either). One on
  every page and one on a page, or two on one page, for one CC: refused
  (`v1.lower_dials`, the compiler). The controller's knob is one knob, so its
  copies share what it last sent (`share_last`): an absolute knob turned on
  another page moves from where it is, not where it was, and a fader is
  picked up again on each page (soft takeover). A MiniLab's screen announces
  a knob changed elsewhere only for the page's (`knob_changes`).
- **The program** (format 22): each controller's record its page memory and
  its pages' names (`controller_page_state`, `controller_page_name`); a
  MiniLab with pages shows its page's name on its screen's second line (the
  pedal's otherwise). The editor's tabs go to one with SysEx DO 0 and the id
  `<gear>.page=<page>` (the program's `applies`).

The editor (ADVANCED-EDITOR.md, "Pages"): tabs on its drawing as the pedal's
(+ for another; a page's settings: name, what's on it, order, delete), a
control's "Same on every page". Checked by `test_rules` ("pages: a knob, a fader or a pad its
own on each of its controller's pages", "mirrors: one page's control") and
`test_editor_model` ("pages: a controller's own").

## The MiniLab 3

Arturia's MiniLab 3 in its DAW mode (Shift + pad 3 chooses it): 8 knobs, 4
faders, 16 pads (two banks of 8: Shift + pad 1 / pad 2), a screen. Known gear
"Arturia MiniLab 3 (knobs, faders, pads)" is all of them
(`db/gear/arturia_minilab3.json`), as the owner's sent them (2026-12-26): its
knobs and faders on channel 1, its pads on 10 (`pad_channel`), its knobs
absolute.

- **Its screen, answering it**: a knob or fader turned on the MiniLab is
  answered at once with a popup: line 1 the knob's name as the pedal's knob
  screen shows it (a TH-U Guitar's "Muff Level": its gear left out), line
  2 the value (a fader not yet picked up: "Move up to 64"), its bar the value
  over the knob's range scaled to 0–127. Every message it sends gets one, the
  value as it now is (at the knob's end too). The MiniLab shows a popup only
  so: sent at any other time it shows nothing.
- **Its screen, otherwise**: a gear knob a MiniLab knob or fader moves,
  changed from anywhere else (the pedal's knob editing, a switch's step, a
  group), goes to its screen as plain text ("Muff Level" / "64") for 2 s (as
  the pedal's own view), then its resting text: the rig's name on line 1 and
  the page's on line 2 (none: empty), sent after its init, on a rig loaded
  and when the page changes. One knob a pass (the first of several); no more
  than one message every 50 ms (`MINILAB_TEXT_GAP_MS`: a burst goes as the
  first at once, then the latest). 31 characters a line at most.
- **The pedal's screen**: a knob or fader turned on the MiniLab shows the
  knob on the pedal for 2 s after the last turn (`player.VIEW_MS`): the
  knob-editing panel (gear, name, value, its bar) over the home screen, in
  the color editing it on the pedal gives it (the first switch whose knobs to
  edit have it: the rig's color for it, else its place's; the first place's
  when no switch edits it: `player.view_rgb`), display only: no footswitch labels change, the switches play as ever, the
  encoder is the encoder, nothing to end it. Only with the rig's Status on
  change or always (never off); not for the pedal's own changes. A knob the
  pedal is editing just updates its edit screen.
- **Its pads' colors**: the rig palette's color exactly, as 7-bit RGB
  (`controllers.minilab_rgb`): lit at 100%, off at the rig's off
  brightness, floored as the pedal's LEDs are (a faint color stays colored;
  brightness 0 dark). Blinking shows solid. Pad n is color id 0x34 + n (pads
  1–8; 9–16 at 0x44), kept across bank switches and presses. Sent on USB's
  Controllers port only, with the rig's state and when they change.
- **Its init**: only when the MiniLab may be newly there: at power-on, USB
  coming up, and Arturia's reply after none (`io_core.lab_init_due`; not the
  reply to the inquiry that went with the init: it had it), once the rig
  plays a MiniLab's knobs, faders or pads; never on a rig loaded. It
  answers with its bank report and its own "Bank A" popup, which covers what's
  sent in the next moment, so nothing goes to its screen for 1.5 s after
  (`MINILAB_INIT_HOLD_MS`: a turn meanwhile moves the knob without a popup).
- **Cubasis**: it may pass no SysEx between the pedal and the MiniLab. Then
  the knobs, faders and pads still work (their CCs and notes are routed),
  but the MiniLab's screen shows nothing of the pedal's and its pads no
  colors, and the dot stays gray (the Device Inquiry needs SysEx too). The pedal's own
  2 s view works either way.

Every MiniLab byte is in `src/icaptain/controllers.nim`; "checked" is on
the owner's MiniLab 3 in DAW mode, its "Minilab3 MIDI" port, 2026-12-26
(`tools/minilab_probe.swift`):

| what | bytes (`F0 00 20 6B 7F 42` first, `F7` last) | source | checked on the unit | to check |
|---|---|---|---|---|
| its Identity Reply | `F0 7E 7F 06 02 00 20 6B 02 00 04 04 ...` | Arturia's MIDI ID | yes: to every Device Inquiry on "Minilab3 MIDI" (MCU/HUI and ALV don't answer) | |
| the mode | the byte after the command (`02 02`, `04 02`): 02 DAW (`MINILAB_MODE`) | [gist] | yes: works in DAW mode; in Arturia mode nothing sent shows (it draws its own "Knob 1") | |
| init | `02 02 40 6A 21` | [gist] | yes: the screen's text needs it; answered with the bank report and its "Bank A" popup | how long that popup covers the screen (1.5 s assumed) |
| its bank report | `02 00 40 63 <bank>` (00 A, 01 B), from it | [unit] | yes: after each init and bank switch | |
| a pad's color | `02 02 16 <id> <r> <g> <b>`, each 00–7F | [gist] | yes: ids 34–3B, 44–4B kept across bank switches and presses (04–0B lost on a bank switch) | |
| its screen's text | `04 02 60 01 <line 1> 00 02 <line 2> 00` | [gist] | yes: shows any time after the init, stays till the next | |
| a popup | `04 02 60 1F <type> 02 <value> 00 00 01 <line 1> 00 02 <line 2> 00` | [gist] ([hb785] reads Arturia's own as `1F 03 01 VV 00`) | yes, a knob's (03): only in answer to a knob turn (within ~1 ms), following it, no flicker; never unsolicited | how long after a turn it's still taken; a fader's (04) in answer to a fader; how long it stays (autohide 02) |
| a line | printable ASCII, 31 characters at most (the rest `?`) | [hb785] | | the 31 |
| knobs 1–8 | CC 86 87 89 90 110 111 116 117, channel 1; absolute, 0 at the start, 1 a step (2 fast), the end sent again past it; the host can't set them | [unit] | yes | |
| faders 1–4 | CC 14 15 30 31, channel 1 | [unit] | yes | |
| pads 1–16 | notes 36–43 (bank A), 44–51 (bank B), channel 10 | [unit] | yes | |
| Shift | CC 27 (127 down, 0 up), channel 1 | [unit] | yes (not used by the pedal) | |
| main encoder | CC 28, 64 plus the turn (65 right, 62 left), pushed CC 118 (127, 0); channel 1 (Known gear's `encoders`) | [unit] (2026-12-26) | yes | whether 62 is one click left or two (the pedal takes it as −2); fast turns |

[gist]: github.com/Janiczek gist 04a87c2534b9d1435a1d8159c742d260;
[hb785]: github.com/helgoboss/helgobox issue 785. Community; facts only (no
code taken: the gist's license is unknown, helgobox is GPL). [unit]: the
owner's MiniLab 3. Its MCU/HUI port also mirrors some controls (the faders as
pitch bend): the pedal ignores it.

**Not done, or not shown:**

- An editor connected to a real pedal doesn't see what the pedal sends a
  MiniLab (its stream carries 3-byte channel messages): no pad colors or
  screen there. On the simulator it does (the editor reads its MIDI out).
- Putting the MiniLab into DAW mode: the pedal sends DAW-mode messages and
  assumes it's there.

## Finding the controller

The controller plugs into the phone, not the pedal: the pedal hears only
what the DAW routes, and doesn't know when the controller arrives (it may be
plugged in after the pedal sent its lights). While the rig plays a
controller's pads, knobs, faders or encoders:

- every 3 s the pedal sends a Universal Device Inquiry
  (`F0 7E 7F 06 01 F7`) on USB's Controllers port ("Where it goes");
- a controller is **answering** while an Identity Reply
  (`F0 7E <id> 06 02 <manufacturer> ...`) with its maker's manufacturer ID
  has come in the last 7 s: Akai's `47` for the rig's Akai gear, Arturia's
  `00 20 6B` for its MiniLab 3s (`controllers.reply_manufacturer`). One after
  none for 7 s (the controller newly there, or back) sends that maker's
  controllers everything again: a MiniLab its init, then every pad control's
  light (`io_core.identity_reply`, `player.pad_lights`). Replies from anything
  else are ignored, and the pedal only reads them: it never answers as Akai
  or Arturia;
- **refresh**: the host may not pass SysEx between devices (Cubasis passes
  the pedal's notes to the MPK but no SysEx either way, as the owner found).
  While the controller isn't answering, the pedal sends the lights of each
  gear's pad controls again every so often: the gear's `refresh`, in
  whole seconds, 0 (never: the lights go only with the rig's state and when
  they change) to 31, 2 when it's left out (the editor: the gear's Pads, "Lights
  again every"). Each gear keeps its own interval, from the rig's state sent.
  While it answers, the refresh stops and the replies say when (a reply after
  a gap, above); when they stop (the controller gone, or the host no longer
  passing SysEx), the refresh resumes 7 s after the last.
- **the indicator**: one state for each maker (a reply doesn't say which of
  its gear sent it), shown only while the rig plays a controller: on the
  pedal's title bar, left of the battery, a dot, green while all the rig's
  controllers' makers answer, gray while one doesn't; in the editor beside each
  controller's cells under the pedal, the same dot for its maker, from the
  pedal's stream (EVENT 14, `SYSEX.md`: 1, plus 1 while Akai answers, plus 2
  while Arturia does) or the simulator's. Gray means not known, not unplugged:
  with a host that passes no SysEx and no bridge (TUNER.md) it stays gray while
  the pads work (the refresh keeps their lights); the simulator, with nothing to
  answer, shows gray too.
- **the notes**: in the hint's place at the bottom of the screen ("Hold for
  setup", "Hold to go back"), only while it would show one of those, for 3 s:
  "<gear> connected" when a maker starts answering, "<gear> disconnected" when
  it stops, and again every 15 s while one isn't (the first 15 s after a rig
  with controllers starts, nothing: a first look). The gear's name is the rig's
  first controller of that maker (`controller_notes`, io_core.nim).

**On the computer instead.** A controller plugged into the computer running the
editor, not into the pedal or the phone (the MiniLab beside a pedal on a desk):
while a pedal's connected, the editor passes its MIDI to the pedal's Controllers port and what the pedal sends
there back to it ("Where it goes"; a pedal with one port: its USB port, all of it). Other gear passed (a
Helix over USB: a device the rig doesn't name as a controller, by the rule below) goes to and from the
main port instead, so it gets what the rig sends its gear. Everything passes both
ways but the pedal's own SysEx with the editor (`F0 7D`) and active sensing,
as if it were plugged into the pedal (`pedal.js`: `thruPorts`, `setThru`;
PEDAL-CONNECT.md). The editor finds the pedal by its main port and takes the one
named "Controllers" (or a second port's system name: "... Port 2", "MIDIIN2 (...)")
as its Controllers port (`isControllersPort`), never as a pedal or a device to pass.
With no pedal connected the editor's simulator takes its place
(`LocalMidi`), the same way: its Controllers port to and from the rig's controllers,
its main port to and from other gear. Only ever one of them: connecting moves the devices to the
pedal, Disconnect back to the simulator. (The simulator runs while the editor's
tab shows, so a hidden tab passes nothing.) A device's echo of a message it was
sent in the last 300 ms (a loopback port such as an IAC bus) goes no further, so
nothing goes round and round (`Thru`).
Settings lists the computer's other devices (those with an input and an output of
one name) under **MIDI devices on this computer**, a box each; one named as a
controller in the rig is passed at first (a MiniLab 3's "Minilab3 MIDI", an "MPK
mini IV"), never one named THRU, DIN, MCU, HUI or ALV (a MiniLab's other ports),
and a box changed is kept in the browser (`icapn-thru`). With no pedal, the
editor never asks for MIDI as it loads: it takes it at once where it's already
allowed (the browser's permission granted, or the app's MIDI, which asks
nothing: `midi-shim.js`), else the list is an **Allow MIDI** button that asks
(without SysEx: a pedal's connection asks for its own; SysEx, a MiniLab's screen
and pad colors, reaches a device from the simulator only where SysEx is already
allowed). Checked by `node sim/connect_selftest.mjs` (the pedal and a fake
MiniLab: both ways, none of the editor's SysEx, let go; then the simulator and
the MiniLab: allowed or asked, both ways, SysEx, an echo, let go) and
`node sim/editor_connect_selftest.mjs` (Settings' box with no pedal: asked by the
button, the simulator both ways; connecting moves it to the pedal, Disconnect
back; kept, its DIN THRU never).

These resends aren't in the pedal's MIDI log or the editor's (only a light
that changes is). Checked by `node sim/pad_controls_selftest.mjs` (both
engines: an Akai reply late, a Roland one, and none; the replies stopping,
the refresh again and the stream's state; then its output looped back into it),
`node sim/editor_pads_selftest.mjs` (Chrome: the editor's pads, and its dot)
and `test_live_store` (the timing, the indicator, the notes, the loop).

## To check

On the real MPK:

- The MPK mini IV's pads in the DAW routed to the pedal: which notes and
  channel each mode sends (the owner's A1 sends note 4), velocity 0 or Note
  Off on release.
- The MPK's pads take the APC mini mk2's color messages: checked with
  Cubasis, all eight pads took the colors on channel 7. Still to see: how
  near the colors are to the rig's, channel 1 (10%) visible as off,
  channel 15's blink.
- Cubasis passes no SysEx between the pedal and the MPK, so there the
  refresh is what relights the pads; the Device Inquiry is for hosts and
  routers that pass it.


On the owner's MiniLab 3 (its DAW mode; the table's "to check" column, and):

- Whether Cubasis passes the pedal's SysEx to it (its screen and colors);
  over a plain USB hub with a computer, whether they land.
- A fader's popup (04) in answer to a fader; the popup's bar and how long it
  stays; how long after a turn a popup is still taken (the pedal answers at
  once).
- How its pads' LEDs take the 7-bit RGB: the editor draws them as the
  pedal's own LEDs (the value a linear duty, `model.minilab_led_hex`), so
  the rig's off 10% shows as a dim but plainly colored pad; one that
  corrects for gamma itself would show it darker.
- How long its "Bank A" popup after an init covers the screen (the pedal
  holds back 1.5 s); whether text under a popup shows once it hides (the
  probe's text 35 ms after an init did).
- The resting text (the rig's name, the page's) and a change's text, as they
  look there; 31 characters a line.
- Its controls the same as the pedal's: a pad as a footswitch (its LED's
  colors, knob editing's, a menu's; a hold), the encoder as the pedal's (its
  62 a click left: one click or two), a knob or fader as a jack (a slow turn
  under the jack's deadband).

Checked by `test_rules` ("a MiniLab 3's knobs, faders and pads": the
messages, the init and its hold, absolute knobs with their ends sent again,
relative ones, the fader's pickup, popups answering turns and text for
everything else, the coalescing, the pads on their own channel, the colors,
the echo, the format's refusals, the Pad record's channel), `test_all`
(`test_live_store`: the init at power-on and after Arturia's reply, never on
a rig loaded, the text after its hold, a turn's popup in the same pass, the
2 s view with Status on change, always and off), `test_editor_model` ("a
MiniLab 3": Known gear against `controllers.nim`'s numbers, the pads'
channel), `node sim/minilab_selftest.mjs` (a fake MiniLab that behaves as the
owner's: ends sent again, the init answered and covering its screen, popups
taken only right after its own turns; both engines) and
`node sim/editor_minilab_selftest.mjs` (Chrome). Mirroring: `test_rules`
("a pad the same as a footswitch", "the MiniLab's encoder the same as the
pedal's", "a knob the same as an expression jack", "a fader the same as...",
"a footswitch mirroring a footswitch", "a pad mirroring a pad", "a jack set up
as a switch", "a jack mirroring a footswitch, a pad, a jack", "knobs mirroring
knobs", the refusals, "read back from the pedal"), `test_editor_model`
("mirroring: one shape", "mirroring a controller's knob"), `test_live_store` ("a MiniLab 3's
controls the same as the pedal's": a pad playing a standard footswitch and
showing its LED, a held pad opening knob editing, a knob moving the jack's
knob, the encoder setting the brightness and opening Setup),
`test_editor_model`, `node sim/minilab_selftest.mjs` (both engines: a pad's
press and LED, a held pad's knob editing turned by the encoder, a knob and a
fader against the jack, Setup by the encoder's hold) and
`node sim/editor_minilab_selftest.mjs` (Same as… picked on the drawing, the
link mark, the footswitch's panel listing it, a refused shape).
