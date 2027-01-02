# The tuner

The pedal has a chromatic tuner on its screen. The pedal has no audio input of its own, so something that hears your instrument has to tell it the pitch over MIDI. That can be the iCap'n Tuner plugin in an app such as AUM or Loopy Pro, a modeler that sends its tuner over MIDI, or a pitch-to-MIDI app.

There's nothing to set. The tuner shows the nearest note and how far off you are, so any tuning works. It names notes with sharps, so E♭ standard reads D#, G#, C#, F#, A#, D#.

## Opening and closing it

Any of these opens the tuner:

- **A Tuner switch.** It sends no MIDI, and it's lit while the tuner is up. Press it again to close the tuner.
- **Setup, Tuner** in the pedal's menus.
- **A step in the rig**, from any switch, timer or event. For example, one switch can mute your amp and open the tuner.

To close it, press the encoder, hold the encoder, or press the Tuner switch again. The pedal goes back to the screen it came from.

The footswitches keep working while the tuner is up. That's how a Tuner switch can close it.

## Reading it

<img class="screens" src="../images/pedal/tuner-idle.png" alt="The tuner with nothing heard: Play a note."><img class="screens" src="../images/pedal/tuner-flat.png" alt="E2, -12 cents, in amber, the marker left of center, the strobe stripes in gray.">

The tuner shows:

- **The note,** with its octave when the source sends one, such as E2.
- **How far off it is,** in cents. A minus sign means flat, and a plus sign means sharp.
- **A marker on a strip.** The center line is in tune, and each end is 50 cents away.
- **A strobe** under the strip. Its stripes drift right when you're sharp and left when you're flat, faster the further off you are. They stand still when you're in tune.

Within 2 cents of the note, everything turns green.

<img class="screen" src="../images/pedal/tuner-in-tune.png" alt="E2, 0 cents, in green, the marker in the middle and the strobe stripes green.">

With nothing heard, the tuner says "Play a note".

## What it listens to

The tuner listens only while it's open. It understands three kinds of pitch information:

- **The iCap'n Tuner plugin.** It sends the pitch as its own message, with the note and the cents exactly. See [The tuner plugin](../apps/tuner.html).
- **Fractal's tuner message,** from an Axe-Fx III, FM3 or FM9 with "Send Realtime Sysex" turned on. Connect their MIDI out to the pedal. Fractal's message has no octave, so the note shows on its own.
- **A note plus pitch bend,** which pitch-to-MIDI apps such as MIDI Guitar, ThumbJam and Jam Synth send. The tuner reads the pitch bend at MIDI's usual range of two semitones.

Other notes can arrive on the same cable, such as a keyboard's or a looper's pad lights. The tuner does its best to ignore them. Once it hears the plugin's message or Fractal's, it ignores notes until it closes. Before that, once any channel has sent a pitch bend, notes on channels that have never bent are ignored.

## Letting other things know

Each time the tuner opens or closes, the pedal announces it on all its outputs. The iCap'n Tuner plugin listens for this.

A rig can also have steps that run when the tuner opens and when it closes. For example, the rig can mute your amp when the tuner opens and unmute it when it closes, however you close it. You set that up in the editor, on the screen's Tuner.
