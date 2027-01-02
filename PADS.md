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

Both ways on the pedal's main USB port, "iCap'n MIDI Controller", as the rig's
other MIDI: the pedal is the pad controller here, for the computer's software.
(Its second port, "iCap'n Controllers", carries what it sends the controllers
a rig plays, their pads' lights among it: CONTROLLERS.md, "Where it goes".)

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

Pulsing and blinking keep time with the rig's beat (UNIFIED-CONFIG.md, "Tempo"): the
MIDI clock coming in (24 ticks a quarter note; Start puts the beat's first tick on the
next tick) while it runs, else the rig's tempo (120 BPM unless it says; a tap starts a
beat). The color is shown at the
pedal's brightness; the rig's off brightness and palette don't apply.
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

A controller's pads (an MPK's, a MiniLab 3's) as controls of the rig, pressed
on the controller and lit by the pedal, and how the pedal finds the
controller: `CONTROLLERS.md`, which has them with the MiniLab 3's knobs and
faders.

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
  any velocity) turns a pad dark as velocity 0 does; the rig's tempo with no clock;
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
