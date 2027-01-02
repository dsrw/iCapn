# Pedal settings

The pedal's own settings stay with the pedal, whatever rig it plays. Loading a rig or sending one from the editor never changes them. They live in three parts of the Setup menu: **MIDI**, **Display** and **System**.

While the editor is connected, the pedal's own settings also appear at the top of the editor's Settings, and a change on either side shows on the other.

## Display

<img class="screens" src="../images/pedal/display-menu.png" alt="Display: Brightness 90, Battery meter on."><img class="screens" src="../images/pedal/brightness-edit.png" alt="Display with Brightness being changed: less than 90 greater than.">

**Brightness** sets how bright the whole pedal is, the screen and every LED together, from 0 to 100 in steps of 5. Press it, turn, and press again to keep the new value.

If you change the brightness often, for example between a dark stage and daylight, set the rig's encoder to "brightness". Then turning the encoder on the home screen changes it. See [The encoder](encoder.html).

**Battery meter** shows or hides the battery in the title bar.

## System

<img class="screen" src="../images/pedal/system-menu.png" alt="System: About iCap'n v1 . Nim, Charge battery off, Factory reset, Hardware probe.">

**About iCap'n** at the top is a heading. To see exactly which firmware the pedal runs, connect the editor, which compares it with its own. See [Updating the firmware](firmware.html).

**Charge battery** lets the pedal charge its battery while it's on USB power. The pedal asks before turning it on. Turn it on only with rechargeable NiMH cells. Charging cells that aren't rechargeable can make them leak or burst.

**Factory reset** puts the rig back to the factory rig and the pedal's own settings back to their defaults, after asking. Saved rigs stay.

<img class="screen" src="../images/pedal/factory-reset.png" alt="Factory reset? The rig back to the factory rig (iCap'n) and this pedal's own settings back to the defaults. Saved rigs stay. Yes and No.">

**Hardware probe** sends a report of the pedal's hardware to the USB serial port, and echoes the switches and the encoder there while its screen is open. It's for checking a pedal's wiring, and you won't need it to play.

## MIDI

**MIDI** holds USB host mode, MIDI thru and wireless. [MIDI connections](connections.html) explains each of them.

<img class="screen" src="../images/pedal/midi-menu.png" alt="MIDI: USB host mode off, Thru: USB to USB off, Thru: DIN and USB off, Wireless off, Wireless ID 8.">

## Defaults

| Setting | Default |
|---|---|
| Brightness | 100 |
| Battery meter | on |
| Charge battery | off |
| USB host mode | off |
| Thru: USB to USB | off |
| Thru: DIN and USB | off |
| Wireless | off |
| Wireless ID | 8 |

Each expression pedal's calibration belongs to the pedal too. See [Expression pedals](expression.html).
