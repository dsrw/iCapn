# Controllers

A rig can play a controller beside the pedal, such as an Arturia MiniLab 3 or a pad controller in the style of Akai's APC. Its knobs turn your gear's knobs, as an expression pedal does, and its pads can be played like footswitches. The pedal also lights the controller. It colors the pads, and on a MiniLab 3 it writes on the MiniLab's screen.

You add a controller to a rig in the editor, as a piece of gear. See [Controllers](../editor/controllers.html) in the editor chapter. This page is about what you see on the pedal.

The Clovis Comet example has a MiniLab 3, so it's a good rig to try this with.

## Connecting a controller

The pedal and the controller both plug into a computer, phone or tablet. A host app, such as AUM, Loopy Pro or Cubasis, or the computer's own MIDI setup, passes MIDI between them.

1. Route the controller's output to the pedal's **iCap'n Controllers** port.
2. Route the pedal's **iCap'n Controllers** port back to the controller.
3. On a MiniLab 3, choose its DAW mode, with Shift and pad 3.

The pedal hears a controller on its main port too, so a controller routed there still plays. But the pad colors and screen text go out on the Controllers port only. See [MIDI connections](connections.html).

In the editor, with no pedal connected, a controller plugged into the computer plays the simulator instead.

## Is it answering?

Every few seconds, the pedal asks over the Controllers port who is there. A controller that replies is answering. The pedal shows what it knows with a dot in the title bar, left of the battery. The dot appears only when the rig plays a controller.

- **Green:** every controller in the rig is answering.
- **Gray:** the pedal hasn't heard a reply. The controller may be unplugged or off, or the host may not pass the pedal's question along.

<img class="screens" src="../images/pedal/controller-gray.png" alt="Clovis Comet with a gray dot in the title bar."><img class="screens" src="../images/pedal/controller-connected.png" alt="The dot turned green, and MiniLab 3 connected in the hint line.">

When a controller starts answering, the hint line says so for a few seconds, for example "MiniLab 3 connected". When it stops, the hint line says "MiniLab 3 disconnected". The pedal repeats that note every 15 seconds while the controller stays silent. It says nothing during its first 15 seconds after starting, to give the controller time to reply.

<img class="screen" src="../images/pedal/controller-disconnected.png" alt="The dot gray again, and MiniLab 3 disconnected in the hint line.">

Gray doesn't always mean a problem. Some host apps, Cubasis among them, may not pass the messages the pedal uses to ask. Then the dot stays gray and the notes keep coming, but the knobs and pads still play your rig. What goes missing is the pedal's side: the pad colors on a MiniLab, and the MiniLab's screen.

## Turning knobs

When you turn a controller's knob or move its fader, the knob it moves on your gear shows on the pedal's screen for two seconds, with its name, its value and a bar.

<img class="screen" src="../images/pedal/controller-knob.png" alt="A MiniLab knob turned: Muff Level 100, with a bar, over Clovis Comet's home screen.">

On a MiniLab 3, the MiniLab's own screen shows the knob's name and value too. At rest, it shows the rig's name and the page the pedal is on.

A fader picks up from where your gear's knob already is, so the knob doesn't jump. Until you've moved the fader to the knob's value, nothing changes, and the MiniLab's screen tells you which way to move, such as "Move up to 64".

## Pads

A controller's pads can be played like footswitches, with presses, holds and double taps. The pedal sets each pad's color to match its state, lit or dim, and blinking with the tempo if the rig says so.

- **A MiniLab 3** takes any color, so its pads show the rig's colors exactly.
- **An Akai-style pad controller** has its own list of colors. The pedal picks the closest one for each pad.

While a controller isn't answering, the pedal sends its pad colors again every couple of seconds. So the colors come back by themselves after the controller is unplugged or restarted.
