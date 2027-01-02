# Devices

A rig is drawn for one device. The device decides what the drawing shows: how many footswitches, whether there's a screen, an encoder and expression jacks. The same rig can play on another device, but what that device lacks does nothing there.

## The Device menu

The **Device** menu is in the Cap'n section's header, beside its name.

![The Cap'n header, with the Device menu, ↻ Restart and ⚙ Settings.](../images/editor/devices-menu.png)

| Device | What it is |
|--------|------------|
| **STD10** | The PaintAudio MIDI Captain STD10, with 10 footswitches, a screen, an encoder and two expression jacks. |
| **DIY** | A home-built controller with 8 footswitches, an encoder and one expression jack, and no screen. |
| **ESP32-S3 DevKitC** | A home-built controller on an ESP32-S3 DevKitC board, with 10 footswitches, two expression jacks and Bluetooth MIDI. |
| **ESP32-S3 SuperMini** | A home-built controller on the thumb-sized ESP32-S3 SuperMini, with 6 footswitches and Bluetooth MIDI. |
| **This device** | No hardware at all. The rig runs here, on the computer, phone or tablet. |

While a pedal of another kind is connected, the menu also lists it, marked "(connected)".

Changing the device is one edit, so **Undo** takes it back. It never changes the rig's switches or steps. It only changes how they're drawn and which ones reach the device.

## The STD10

The STD10 is drawn as it looks. Its screen sits between footswitches 2 and 3 and 7 and 8, and its encoder between 3 and 4 and 8 and 9. The expression pedals' sliders are under the switches.

![A rig drawn for the STD10.](../images/editor/devices-std10.png)

A rig that names no device is drawn for the STD10.

## Other pedals and home-built boards

Other devices are drawn with their own footswitches, encoder and jacks. Their screen is drawn in a box to the right.

![The same rig drawn for the DIY board: 8 footswitches, one expression pedal and the encoder.](../images/editor/devices-diy.png)

A board with no screen still gets a screen in the drawing. It shows what a screen would show if the board had one, so you can still see the rig's MIDI log and use the menus. The Screen panel says so, and offers only the **MIDI log** setting. No tuner is offered on a device with no screen.

![The rig drawn for the ESP32-S3 SuperMini, which has 6 footswitches and no screen.](../images/editor/devices-supermini.png)

### What doesn't fit

When the rig uses something the device doesn't have, the **⚠** button in the top bar counts it. Click it to see each one. Click a line to go to that part of the rig.

![The ⚠ menu for the Band rig drawn for the SuperMini.](../images/editor/devices-notes.png)

These don't stop the rig from running. A footswitch the device lacks simply does nothing there. If you draw the rig for a bigger device again, those switches work again.

## This device

**This device** has no footswitches, screen or jacks of its own. The rig runs here, in the editor or in the iCap'n plugin. You play it with a controller's pads and knobs, or with MIDI that comes in.

The drawing shows only the screen, larger, with the encoder's buttons under it.

![A rig drawn for This device.](../images/editor/devices-this.png)

This is the device the iCap'n plugin runs as. See [The iCap'n plugin](../apps/plugin.html).

## What Cap'n has

Click the body of the drawing, away from the switches, to open **Cap'n**. Its kind line names the device the rig is drawn for. For what's in it, see [Rig steps](rig_steps.html).

![Cap'n for a rig drawn for the STD10.](../images/editor/devices-capn.png)

The Pedal's built-in parts follow the device too:

- A device with no battery has no **Battery**, **On power** or **Has a battery**.
- A device with no screen has no **Tuner**.
- This device has no **Brightness**.

## When you connect a pedal

When you connect a pedal, a rig that names no device is drawn for that pedal. A rig drawn for another device keeps its device, and the editor says so: "This rig is drawn for the DIY, not the STD10: what the STD10 lacks does nothing." Click **Draw it for the STD10** to draw it for the connected pedal. See [Connecting a pedal](connecting.html).

## The first launch

The first time you open the editor, the rig is empty and drawn for This device. A **Start a rig** card offers three ways to begin.

![The first launch, with Start a rig.](../images/editor/devices-start.png)

**Connect:** Connects your iCap'n over USB, and draws the rig for it.

**Add an iCap'n:** Opens the gear list at the pedals and boards iCap'n runs on. Pick yours to draw the rig for it.

**Open an example:** Opens Clovis Comet, a whole rig that's ready to play.

After that, click **+ Gear** to add what the rig controls. See [Gear](gear.html).
