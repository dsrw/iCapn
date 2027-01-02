# Footswitches

The STD10 has ten footswitches. Switches 1 to 5 are the top row, from left to right. Switches 6 to 10 are the bottom row, nearest your foot. Each one has a colored LED ring, and its label on the screen sits right over or under it.

## What a switch does

The rig decides what each switch does. These are the common kinds:

- **Latching.** The first press turns something on, and the next press turns it off. The pedal's menus call this "toggle".
- **Momentary.** It's on only while you hold it down, and goes off when you let go.
- **Radio group.** Turning one switch on turns the others in its group off, as with amp channels. See [Groups](groups.html).
- **Program Change.** A press picks a preset on your gear.
- **Tap tempo.** Your presses set the rig's tempo. See [Tempo](tempo.html).
- **Tuner.** A press opens the tuner, and the next press closes it. See [The tuner](tuner.html).
- **Page switches.** A press goes to the next page, the previous page, or one page in particular. See [Pages](pages.html).

A switch built in the editor can also step through several states, each with its own color and messages, or do a whole list of things at once.

<img class="screens" src="../images/pedal/switch-off.png" alt="Switch 4, DRV, off: its label box is dark yellow."><img class="screens" src="../images/pedal/switch-on.png" alt="DRV after a press: its box is bright yellow, and the log shows CC30=127 sent.">

A Momentary switch is lit only while your foot is on it.

<img class="screen" src="../images/pedal/momentary-down.png" alt="Switch 8, BST, held down: its box is bright pink.">

## Press, hold and double tap

A switch can do different things depending on how you press it. The rig sets these up in the editor.

- **Press.** The switch acts as soon as it goes down. A switch can also do something when you let it go.
- **Hold.** Keep the switch down for the rig's hold time, one second unless the rig sets another. The hold's action happens while your foot is still down.
- **Double tap.** Press the switch twice quickly, within about a third of a second.

A switch with a double tap has to wait a moment after the first press, to see whether a second one follows. So its single press happens a third of a second late. Switches without a double tap act at once.

## Editing knobs from the footswitches

A switch can have knobs to edit, such as a delay's mix, time and feedback. Hold that switch, and the footswitches turn into a small control surface for those knobs.

1. **Hold the switch.** After a moment a ring appears in the middle of the screen, with a knob in it. The ring fills in the switch's color. When it's full, knob editing starts.

   <img class="screen" src="../images/pedal/knob-hold.png" alt="A ring filling in cyan around a knob symbol, over the home screen, while switch 6 is held.">

2. **See what each switch does now.** The screen shows the gear's name, the knob's name, its value and a bar. The labels change to show what each switch does while you edit:

   - Two switches turn the value down and up. They show turning arrows. On the STD10 these are switches 9 and 10. If you're holding switch 9 or 10, they are switches 6 and 7 instead.
   - With two or more knobs, one switch picks each knob. Each shows the knob's name in its own color. The selected knob's switch is bright, and the others are dim.
   - The switch you held blinks. It means "done".
   - The other switches are blank and do nothing for now.

   <img class="screen" src="../images/pedal/knob-edit.png" alt="Editing the Delay's knobs: MIX, TIME and FEEDB on switches 3, 4 and 5, Delay Mix 64 in the middle, the turning arrows on switches 9 and 10, and DLY on switch 6.">

3. **Pick a knob** by pressing its switch.
4. **Change it** with the arrow switches. Each press moves the value one step. Hold an arrow to keep going, slowly at first and then faster.

   <img class="screens" src="../images/pedal/knob-edit-time.png" alt="Switch 4 pressed: the Time knob is selected, and TIME is bright."><img class="screens" src="../images/pedal/knob-edit-turned.png" alt="Five presses of the up arrow: Delay Time 69.">

5. **Finish** by pressing the blinking switch.

The encoder works while you edit, too. Turning it moves the value, and pressing it picks the next knob. Moving an expression pedal sets the selected knob as well, as soon as you move it. Holding the encoder also ends editing.

If you leave it alone for a minute, editing ends by itself. Going to another page ends it too.

Holding a switch still presses it. If the switch turns an effect on and off, the hold turns it on or off as well, and then opens its knobs.

## LEDs

Each switch's LED shows its state:

- **On:** the switch's color at its on brightness, which is full brightness unless the switch says otherwise.
- **Off:** the same color at the rig's off brightness, 10% unless the rig says otherwise. A switch can have its own off brightness, another color for off, or go completely dark when off.

Very dim colors are kept just bright enough to still look colored, so a faint red is still red. Only a brightness of 0 turns an LED off.

The pedal's own **Brightness** setting, under Setup, Display, scales everything: every LED and the screen. You can also set the encoder to change the brightness as you turn it. See [The encoder](encoder.html).

A switch can **blink with the tempo**. A Tap tempo switch does so to begin with. See [Tempo](tempo.html).

A switch can also **follow the gear**. Then its LED shows what the gear says it is, from the MIDI the gear sends back, not just what the pedal last sent.

While the Setup menu is open, the LEDs go dark. The exceptions are the color pickers, which show the color you're picking on the switch.

## Changing a switch on the pedal

You can change many of a switch's settings on the pedal itself:

1. Hold the encoder to open Setup, then open **Rig**, then **Controls**.
2. Press the footswitch you want to change. Its settings open, titled with its number.

   <img class="screens" src="../images/pedal/controls.png" alt="The Controls screen: Press a switch, move a pedal, or press the encoder to set it up."><img class="screens" src="../images/pedal/switch-settings.png" alt="Footswitch 1's settings: Label CLN, Mode toggle, CC Channel 1, CC 20, On value 127, Off value 0, Extra message disabled.">

3. Turn the encoder to highlight a setting, and press to change it. Turn to pick a value, and press again to keep it.

A double-click on the Controls screen lists every control instead: the footswitches, the encoder, the encoder's button and the expression pedals.

| Setting | What it does |
|---|---|
| Label | The name on the screen, up to four characters. |
| Mode | toggle (Latching), momentary, pad, disabled, tap tempo, tuner, and with pages, next page, prev page and go to page. |
| CC Channel, CC | The Control Change the switch sends, and its channel. Set the channel to disabled to send no CC. |
| On value, Off value | The CC's value when the switch turns on and off. |
| Extra message | One more message, a CC, Program Change or note, sent with the CC. With the CC disabled, it's called Custom message and is the switch's only message. |
| Group | The radio group the switch is in, or none. |
| Follows the gear | Whether the LED follows what the gear sends back. Choose "no LED" to keep the LED dark. |
| Color, On brightness, Off brightness, Off color | The LED, as described above. |
| Blink with tempo | Whether the LED blinks with the rig's tempo. |
| Same on every page | With pages, whether this switch is the same on every page or its own on each. |

A switch built in the editor with more than these settings shows "Set up in the editor" instead. You can change its label. **Make standard…** turns it into a plain switch you can set up here, but its editor setup is then gone for good, so only do it if you mean it.

Changes you make here go back to the editor the next time it connects.

## Holding a switch while powering on

Two switches do something special if you hold them while the pedal powers on:

- **Switch 1** sets the USB port to connect to a computer. This is the way back from USB host mode.
- **Switch 6** sets the USB port to USB host mode, for driving a USB MIDI device directly.

The pedal remembers the choice. Letting go of the switch afterwards doesn't play anything. See [MIDI connections](connections.html).
