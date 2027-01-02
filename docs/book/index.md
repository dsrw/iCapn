# iCap'n

iCap'n turns a MIDI foot controller into a pedal you set up yourself. You decide what each footswitch, expression pedal and knob does, and which of your gear it talks to. You build that setup, called a rig, in a visual editor. Then you send it to the pedal, and the pedal plays it on its own.

![The editor with the Clovis Comet example open: the gear on the left, the pedal drawn in the middle, and a footswitch's panel on the right.](images/editor/tour-editor.png)

## What you can do with it

- **Switch effects and presets.** A footswitch can turn an effect on and off, step through presets, or pick one of a group. Its LED and its label on the screen show what it's doing.
- **Control several devices at once.** One press can send Program Change and Control Change messages to many pieces of gear, each on its own MIDI channel.
- **Turn knobs with your feet.** An expression pedal or the encoder can move any knob on your gear, over the range you choose.
- **Keep time.** The pedal can tap a tempo, send MIDI clock, and follow a clock it hears.
- **Tune.** The pedal's screen can show a tuner, fed by the iCap'n Tuner plugin or by gear that sends pitch.
- **Add more controls.** A pad controller or an Arturia MiniLab 3 beside the pedal can play parts of the same rig.

<img class="screen" src="images/pedal/home.png" alt="The pedal's home screen: the rig's name in the title bar, the switch labels above and below, and the MIDI log in between.">

## What you need

- **A pedal.** These pages are written around the PaintAudio MIDI Captain STD10, with ten footswitches, a color screen, an encoder and two expression jacks. Other pedals and home-built boards work too, and [Devices](editor/devices.html) lists them.
- **The editor.** It runs in Chrome or Edge on a computer, and as an app on an iPhone, iPad or Mac. You don't need a pedal to try it, because the editor has a simulator of the pedal built in.
- **A USB cable** to send rigs to the pedal and to keep its firmware up to date.

## How these pages are organized

- [Getting started](start.html) names the parts of the pedal and walks you through your first rig.
- [The pedal](pedal.html) covers everything you do on the pedal itself: playing, the encoder, the Setup menu, saved rigs and the pedal's own settings.
- [The editor](editor.html) covers building rigs: gear, footswitches, states, steps, LEDs, groups, pages and more.
- [The apps](apps.html) covers the iPhone, iPad and Mac app, and the two audio plugins that come with it.
