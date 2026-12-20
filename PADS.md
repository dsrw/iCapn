# Pads

A footswitch can act as an Akai-style pad: pressed, it sends a note; the
computer (Loopy Pro, a DAW) colors it back with Akai's pad color messages,
and the switch's LED and its cell on the screen show that color, solid,
pulsing or blinking. Code: `src/icaptain/pad.nim` (the protocol, the palette,
the beat), `engine.nim` (a pad switch's notes and color), `io_core.nim` (LEDs,
the status core1 draws from), the editor's `pads` gear part.

The pedal never says it is an Akai device: it doesn't answer a Device
Inquiry as one and has no Akai USB identity. The computer is told what it
is by hand (below).

## The messages

**Pressed**: Note On, velocity 127, on the pad's note and channel; **let go**:
Note Off (velocity 0). A pad switch is momentary: nothing is remembered.

**Color**: a Note On on the pad's note, on any channel.

- The **velocity** is an entry in Akai's 128-color palette (`PAD_PALETTE`):
  0 is dark, 5 red, 21 green, 45 blue, 3 white, and so on.
- The **channel** (1–16; Akai's documents count from 0) is how it shows:

  | channel | shows |
  |---|---|
  | 1–7 | solid at 10, 25, 50, 65, 75, 90, 100% |
  | 8–11 | pulsing every 1/16, 1/8, 1/4, 1/2 note |
  | 12–16 | blinking every 1/24, 1/16, 1/8, 1/4, 1/2 note |

- **Dark**: velocity 0, or a Note Off on the note (any channel).

Pulsing and blinking keep time with the MIDI clock coming in (24 ticks a
quarter note; Start puts the beat's first tick on the next tick); with no
clock, or none for half a second, 120 BPM. The color is shown at the
pedal's brightness; the rig's unlit brightness and palette don't apply.
Before the computer sends a color, the pad is dark; its label still shows.

### Defaults

As an MPK's pads: channel 10, bank A on notes 36–43 (A1–A8), bank B on
44–51 (B1–B8). On the pedal, a switch's Mode "Pad" has Pad (A1..B8) and
Channel (10 when a switch becomes a pad); the "Pad (MPK)" first-run profile
makes every switch a pad. In the editor, Known gear "Akai pads (MPK / APC
colors)" is sixteen pads on channel 10, and a switch whose one step is
"Press a pad" has the pad's color as its light (the pedal's own Pad record:
no program).

### In a rig's program

Anything more than a switch of its own runs in the rig's program
(`rules/v1.nim`): pressing a pad from any steps (Note On; Note Off when the
control is let go, or at once from an event's steps), a light showing any
pad's color (a switch's, or one option's in a light that depends on a
list), a condition on a pad's color (lit, dark, a named color, a color
number), and a pad's own steps, When its color changes (a color message
that changes it; the same color again runs nothing). A pad read that way
is a memory, `<gear>.<pad>`: the channel's behavior (0-based) times 128
plus the velocity, 0 dark, set by a note handler on any channel. A light
showing it is the pad's code below -1 (`pad.pad_code`), which the pedal
draws in time (program format 13).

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
channel presses it; a Note Off, or velocity 0, lets it go. Held and
double-tapped as a switch is (the rig's hold time; 300 ms to tell a double
tap). Those notes are the pad's: nothing else hears them.

**Out**: its light as Akai's color message, a Note On on the pad's note:

- the **color**: the rig palette's color's nearest entry in Akai's palette
  (`pad.nearest_pad_index`, by RGB distance);
- **lit** (full brightness): channel 7, solid 100%;
- **unlit** or any lower brightness: the nearest of channels 1–7's
  brightnesses (10, 25, 50, 65, 75, 90, 100%): the rig's unlit 10% is
  channel 1, the pad's dimmest solid (Akai's protocol has no off-but-tinted;
  10% is what the pedal's own LEDs do for unlit, so a pad reads like a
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
channel is one the colors use (1 and 7 unlit and lit, 15 blinking), where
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

### Finding the controller

The controller plugs into the phone, not the pedal: the pedal hears only
what the DAW routes, and doesn't know when the controller arrives (it may be
plugged in after the pedal sent its lights). While the rig has pad controls:

- every 3 s the pedal sends a Universal Device Inquiry
  (`F0 7E 7F 06 01 F7`) over USB;
- the controller is **answering** while an Identity Reply
  (`F0 7E <id> 06 02 <manufacturer> ...`) with Akai's manufacturer ID (`47`)
  has come in the last 7 s. One after none for 7 s (the controller newly
  there, or back) sends every pad control's light again. Replies from anything
  else are ignored, and the pedal only reads them: it never answers as Akai;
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
- **the indicator**: one state for the rig's pad controllers (a reply doesn't
  say which gear sent it), shown only while the rig has pad controls: on the
  pedal's title bar, left of the battery, `PAD` (answering) or a dim `PAD?`
  (not answering); in the editor beside each controller's pads under the
  pedal, "connected" or "?", from the pedal's stream (EVENT 14, `SYSEX.md`)
  or the simulator's. "?" means not known, not unplugged: in Cubasis no SysEx
  passes, so it shows "?" while the pads work (the refresh keeps their lights);
  the simulator, with nothing to answer, shows "?" too.

These resends aren't in the pedal's MIDI log or the editor's (only a light
that changes is). Checked by `node sim/pad_controls_selftest.mjs` (both
engines: an Akai reply late, a Roland one, and none; the replies stopping,
the refresh again and the stream's "?"; then its output looped back into it),
`node sim/editor_pads_selftest.mjs` (Chrome: the editor's pads, and its "?" and
"connected") and `test_live_store` (the timing, the indicator, the loop).

### To check on the real MPK

- The MPK mini IV's pads in the DAW routed to the pedal: which notes and
  channel each mode sends (the owner's A1 sends note 4), velocity 0 or Note
  Off on release.
- The MPK's pads take the APC mini mk2's color messages: checked with
  Cubasis, all eight pads took the colors on channel 7. Still to see: how
  near the colors are to the rig's, channel 1 (10%) visible as unlit,
  channel 15's blink.
- Cubasis passes no SysEx between the pedal and the MPK, so there the
  refresh is what relights the pads; the Device Inquiry is for hosts and
  routers that pass it.

## Loopy Pro

Loopy Pro has no MPK device type. It colors a controller's pads itself for
the controllers it knows (Akai APC40 mk2, APC mini mk2, APC Key 25 mk2,
Launchpads, MIDI Fighter Twister), picked by Device Inquiry or by the Device
Type in its MIDI settings. Since the pedal doesn't claim to be any of them,
**set the pedal's Device Type in Loopy Pro to an Akai APC** (the APC mini
mk2 uses this protocol). Left as Generic, Loopy echoes a binding's own
message back (a Note On, velocity 127, on the pad's channel), which the
pedal reads as palette color 127 shown as that channel says: a pad that
lights, but not in Loopy's colors. The pedal doesn't guess from what comes
in.

## Sources

- Akai, *APC mini mk2 Communication Protocol* v1.0, pp. 1–5
  (https://cdn.inmusicbrands.com/akai/attachments/APC%20mini%20mk2%20-%20Communication%20Protocol%20-%20v1.0.pdf):
  the Note On, velocity as palette index, channel as behavior, the
  brightnesses, the pulse and blink rates and their MIDI clock sync, and the
  palette.
- Bitwig's MPK mk4 extension
  (https://github.com/bitwig/bitwig-extensions/blob/main/src/main/java/com/bitwig/extensions/controllers/akai/mpkmk4/):
  `MpkColorLookup.java` (all 85 colors it uses are the APC table's) and
  `MpkMultiStateButton.java` (the same channel-as-behavior states).

### Documented, and what the pedal decides

- Documented: the color message, the palette, the brightness of channels
  1–7, the rates of 8–16, that they follow MIDI clock.
- The pedal's own choices (not in the documents): a Note Off (any channel,
  any velocity) turns a pad dark as velocity 0 does; 120 BPM with no clock;
  the clock lost after 500 ms; a pulse fades in a straight line from full to
  15% and back over its period; a blink is lit the first half of its period;
  the beat's phase is set by Start, else by the first tick after the clock
  comes back.
- Color names the editor gives conditions: Red 5, Orange 9, Yellow 13,
  Green 21, Teal 33, Blue 45, Purple 49, Pink 53, White 3 (each the
  palette's pure hue at full brightness; any other is "color n"). A
  condition compares the color number only, not how it shows.

### To check

On a real setup, not done yet:

- Loopy Pro with the Device Type set to each APC: which messages it sends
  (notes, channels, whether it sends Note Off or velocity 0), whether its
  colors land on the right pads with the MPK's notes (36–51) or it expects
  the APC's own (0–63 grid), and whether it needs a handshake.
- A real MPK (or APC) beside the pedal on the same messages: the same
  colors and rates.
