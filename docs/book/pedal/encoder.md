# The encoder

The encoder is the knob to the right of the screen. You can turn it, and you can push it like a button. It does different things on the home screen and in the menus.

## On the home screen

### Turning

A rig chooses what turning the encoder does on the home screen. You can change it under Setup, Rig, **Encoder**.

- **scroll log** (the usual choice): turning counterclockwise scrolls back through the MIDI log, and turning clockwise comes forward again. One click moves one line. If you spin it fast for a while, it speeds up, but never by more than a screenful. While you're scrolled back, the hint line says how many newer lines are below.
- **brightness:** turning changes the pedal's brightness, the screen and every LED together, in steps of 5%. A box shows the new brightness for a moment.
- **send MIDI:** turning sends the encoder's own Control Change, as set up under Rig, Controls. A rig built in the editor can have the encoder move a knob on your gear instead. Then the knob shows on the screen as it moves.
- **page:** turning steps through the rig's pages, one click a page. It stops at the first and the last page. See [Pages](pages.html).

<img class="screens" src="../images/pedal/log-scrolled.png" alt="The log scrolled back four lines, with 4 newer at the bottom."><img class="screens" src="../images/pedal/brightness-popup.png" alt="A box over the home screen: Brightness: 85%.">

### Pressing

A short press does whatever the rig gives the encoder's button. Out of the box that's nothing. Under Rig, Controls, **Encoder press** can make it send a CC, either momentary or toggle.

### Holding

Hold the encoder for a second to open the Setup menu. After a moment a ring appears with a gear in it, and it fills up. When it's full, Setup opens. If you let go before the ring is full, nothing happens.

Holding always opens Setup, whatever the rig does with the button.

<img class="screens" src="../images/pedal/hold-setup.png" alt="A green ring half full around a gear symbol, over the home screen."><img class="screens" src="../images/pedal/setup.png" alt="The Setup menu: Rig, MIDI, Display, System, Tuner.">

## While you edit knobs

When you hold a switch to edit its knobs, the encoder helps:

- **Turn** to change the selected knob's value.
- **Press** to pick the next knob.
- **Hold** to stop editing.

See "Editing knobs from the footswitches" in [Footswitches](footswitches.html).

## In the menus

In the Setup menu the encoder does all the work:

- **Turn** to move the highlight up and down the list.
- **Press** to open the highlighted item, flip a switch on or off, or start changing a value.
- While you change a value, it shows between arrows, like "< 90 >". **Turn** to change it and **press** to keep it.
- **Hold** to go back one step. The ring shows a back arrow and fills the other way.

<img class="screens" src="../images/pedal/brightness-edit.png" alt="Display, with Brightness being changed: less than 90 greater than."><img class="screens" src="../images/pedal/hold-back.png" alt="A ring with a back arrow over the Rig menu, filling counterclockwise.">

[The Setup menu](setup.html) has more about getting around.

## In the tuner

In the tuner, a press closes it. Turning does nothing there.
