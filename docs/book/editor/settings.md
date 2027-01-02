# Settings

Click **⚙ Settings** above the pedal's drawing to open the Settings panel. It has two kinds of settings:

- **The pedal's own settings,** which stay with the pedal whatever rig it plays. They appear only while a pedal is connected.
- **The rig's settings,** which are saved with the rig and go to the pedal with it.

In between is **MIDI devices on this computer**, which is neither. It's kept by this browser.

![The Settings panel with no pedal connected.](../images/editor/settings-panel.png)

## On this pedal

While a pedal is connected, the panel starts with **On this pedal**. These are the same settings as in the pedal's own Setup menu, and a change on either side shows on the other. The editor shows only the ones your pedal has.

![The pedal's own settings, while it's connected.](../images/editor/settings-pedal.png)

**Brightness:** How bright the pedal's screen and LEDs are, from 0 to 100.

**Charge battery:** Lets the pedal charge its battery from USB power. Turn it on only with rechargeable cells.

**Thru: USB to USB** and **Thru: DIN and USB:** Pass MIDI that comes into the pedal on to its other outputs.

**Wireless** and **Wireless ID:** The pedal's wireless MIDI link, and the ID that pairs it with its receiver.

**USB host mode:** Makes the pedal the USB host for a MIDI device such as a modeler. It takes effect at the next power-on. While it's on, no editor can reach the pedal. To turn it off, hold footswitch 1 while you power the pedal on.

**Battery meter** is also a pedal setting, but it's in the Screen panel. See [The screen](screen.html).

For what each setting does in detail, see [Pedal settings](../pedal/settings.html) and [MIDI connections](../pedal/connections.html).

## MIDI devices on this computer

This section connects MIDI gear plugged into your computer to the pedal, as if by a MIDI cable. A ticked device receives what the pedal sends, and the pedal receives what the device sends. With no pedal connected, the devices connect to the simulator instead, so you can play the simulator from a real keyboard or controller.

The first time, the browser has to allow the editor to use MIDI. Click **Allow MIDI** and accept the browser's question.

![Before MIDI is allowed.](../images/editor/connect-allow.png)

Then each MIDI device on the computer is listed with a checkbox. Tick the ones to connect.

![Two devices on the computer, not yet connected.](../images/editor/connect-devices.png)

A controller the rig plays, such as a MiniLab 3, is ticked for you when it's plugged in. Your choices are kept in this browser, not in the rig.

This section needs Chrome or Edge, and the editor opened over https.

## Hold time

**Held after** is how long you have to hold a switch before it counts as a hold. It's 1 second unless you change it, and it can be from 0.3 to 10 seconds.

![Hold time, with its ⓘ open.](../images/editor/settings-hold.png)

The hold time applies to everything a hold does: **Edit knobs**, **Run steps**, **Momentary**, and an If… step that checks how long a switch has been held.

## Tempo

![The rig's tempo and MIDI clock out.](../images/editor/settings-tempo.png)

**Tempo:** The rig's starting tempo, in beats per minute, from 40 to 300. A **Tap tempo** step changes it as you play. An incoming MIDI clock sets the tempo while it runs. Steps and If… can read the tempo as the Pedal's **Tempo**.

**MIDI clock out:** Sends MIDI clock at the rig's tempo on the ports you tick, all the time. Delays, loopers and drum machines that follow MIDI clock then keep time with the rig. The ports offered depend on the device, such as **USB** and **DIN** on the STD10.

![MIDI clock out, with its ⓘ open.](../images/editor/settings-clock.png)

MIDI clock keeps gear in time, but it doesn't start or stop it. To start or stop a drum machine or a looper, use a **Start / Stop / Continue** step. MIDI thru doesn't pass on a clock that comes in on a port the pedal sends its own clock on.

## LEDs

**Dim level** is how bright an LED is while its switch is off, so you can still see its color. It's 10% unless you change it. Set it to 0% to turn off the LEDs of switches that are off.

![Dim level, with its ⓘ open.](../images/editor/settings-dim.png)

Each switch can set its own dim level in its LED settings. See [LEDs](leds.html).

## Palette

The palette is the list of colors the LEDs use, by number. When you pick a color for a switch, you pick one of these.

![The palette.](../images/editor/settings-palette.png)

Each row is one color: its number, how it looks, and a box to change it. Click the box to choose a new color. "In use" marks the colors something in the rig uses.

The palette holds colors at full brightness. Each LED sets its own brightness where the color is used.

**+ Color:** Adds a color at the end of the list.

**Remove color:** Removes the last color. You can't remove a color while something uses it. The panel says what uses it.

**Back to the default:** Puts back the default palette. This button appears once the rig's palette differs from it.
