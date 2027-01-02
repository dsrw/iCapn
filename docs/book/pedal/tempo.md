# Tempo

Each rig has a tempo, between 40 and 300 BPM, and 120 BPM unless the rig sets another. The tempo drives three things: MIDI clock sent to your gear, LEDs that blink with the beat, and anything in the rig that reads the tempo, such as a delay time.

## Tap tempo

A Tap tempo switch sets the tempo from your presses. Tap it in time with the music, four times or more. The pedal takes the average of the last four gaps between taps, rounded to a whole BPM. Each tap shows the tempo on the screen for two seconds.

<img class="screen" src="../images/pedal/tap-tempo.png" alt="After five taps half a second apart: Tempo 120, with a bar over the home screen.">

If you pause for two seconds or more, the count starts over, so the first tap of a new count doesn't drag the average.

A Tap tempo switch blinks with the beat to begin with, so you can see the tempo you tapped. A Tap tempo step can also sit beside other steps on any switch, for example a switch that taps the pedal's tempo and your delay's own tap at once. That's set up in the editor.

The tempo you tap lasts until you change it again. The pedal remembers it with the rest of the rig's state, so the rig comes back at that tempo after a power cycle.

## The Tempo menu

Hold the encoder to open Setup, then open **Rig**. The **Tempo** row shows the tempo now. Open it to see:

- **Tempo:** press, turn to change it one BPM a click, and press again. This sets the rig's own tempo, which it starts at, as well as the tempo playing now.
- **Following MIDI clock:** shown while a MIDI clock is coming in and setting the tempo.
- **Clock out: USB** and **Clock out: DIN:** whether the pedal sends MIDI clock on that port. On the STD10, the MIDI jacks and the wireless link share one connection, so Clock out: DIN sends on both.

<img class="screen" src="../images/pedal/tempo-menu.png" alt="Rig > Tempo: the tempo at 96 BPM, and Clock out: USB and Clock out: DIN, both off.">

## Sending MIDI clock

With a port's clock out on, the pedal sends MIDI clock on it all the time, 24 ticks a beat, at the rig's tempo. It doesn't send Start, Stop or Continue by itself. A switch built in the editor can send those with a Transport step.

## Following a MIDI clock

When a MIDI clock comes in on any port, it sets the tempo while it runs. Tap tempo and the Tempo menu can't change it meanwhile. When the clock stops for half a second, the pedal keeps the last tempo it heard. A Start message that comes in starts the beat with it.

MIDI thru passes Start, Stop and Continue along, so gear downstream starts and stops with the clock's source. On a port where the pedal sends its own clock, it doesn't pass the incoming clock ticks as well. It sends its own, at the tempo it's following.

## Blinking with the tempo

A switch's LED can blink with the beat. Tap tempo switches do so to begin with, and you can turn it on for any switch under Rig, Controls, **Blink with tempo**, or in the editor.

While the switch is on, its LED flashes at its on brightness for a quarter of each beat, and stays at the rig's off brightness in between. While the switch is off, it doesn't blink. Its label on the screen blinks along with the LED.

Pads on a controller beside the pedal blink with the same beat.
