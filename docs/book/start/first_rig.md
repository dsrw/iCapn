# Your first rig

A rig is everything the pedal does: what each footswitch sends, its colors, the expression pedals, the pages, and the gear it all controls. This page gets a complete rig onto your pedal in a few minutes. It starts from Clovis Comet, an example rig that comes with the editor.

## 1. Open the editor

Open the editor in Chrome or Edge at [dsrw.github.io/iCapn/editor/](https://dsrw.github.io/iCapn/editor/). On iPhone, iPad or Mac you can use the iCap'n app instead. It has the same editor inside.

The first time, the editor has an empty rig and a **Start a rig** card.

![The Start a rig card, with three choices: Connect, Add an iCap'n, and Open an example.](../images/start/start-card.png)

## 2. Open the example

Click **Open an example**. Clovis Comet opens, drawn on an STD10.

![The editor with Clovis Comet open: the rig's gear across the top, the pedal drawing in the middle, and a MiniLab 3 controller underneath.](../images/start/editor-clovis.png)

The top of the page lists the rig's gear. Clovis Comet controls two amp simulators, a delay and a boost. Under the gear is the pedal, with each footswitch's label and color. The example also uses an Arturia MiniLab 3 controller, drawn at the bottom. You don't need one to try the rig.

## 3. Try it in the simulator

The pedal in the drawing is a simulator. It runs the real iCap'n firmware, so it behaves exactly as your pedal will.

1. Click the hand button at the top of the page to switch to Play.
2. Click the footswitches in the drawing. Their LEDs light, and the screen in the drawing shows the messages they send.
3. Drag an expression pedal's slider under the drawing to sweep it.

![The pedal drawing: ten footswitches with their colored rings, the screen, the encoder, and the two expression sliders.](../images/start/pedal-drawing.png)

Click the arrow button beside the hand to go back to Select. In Select, clicking a footswitch opens its settings. [A tour](../editor/tour.html) walks through the rest of the editor.

## 4. Send it to the pedal

1. Plug the pedal into the computer with a USB cable.
2. Click **Connect** at the top of the editor.
3. Pick the pedal if the browser asks, and allow MIDI access.

If the pedal still has the setup it came with, Clovis Comet goes to it right away. If the pedal already plays another rig, the editor asks which one to keep. [Connecting the editor](connecting.html) explains those choices.

While the pedal is connected, every change you make in the editor goes to the pedal as you make it. There is no separate save or upload step.

## 5. Play it

Unplug the pedal from the computer if you like. It keeps the rig and plays it on its own.

<img class="screens" src="../images/start/clovis-home.png" alt="Clovis Comet on the pedal, as it starts."><img class="screens" src="../images/start/clovis-played.png" alt="The same screen after pressing switches 2 and 7: TREM and BMUF lit.">

Press a footswitch and its LED and label light up. [Playing](../pedal/playing.html) explains what the screen shows.

## Next steps

- Change a label or a color in the editor and watch the pedal follow.
- Read [Footswitches](../pedal/footswitches.html) to learn holds, double taps and knob editing.
- Build your own rig from scratch with [Rigs](../editor/rigs.html) and [Gear](../editor/gear.html).
