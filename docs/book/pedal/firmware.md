# Updating the firmware

The firmware is the software that runs on the pedal. New versions come with the editor. Each version of the editor carries the firmware it was made with, and it keeps your pedal on that firmware.

## From the editor

This is the usual way, and it takes about a minute.

1. Plug the pedal into the computer with a USB cable.
2. Open the editor and click **Connect**. See [Connecting the editor](../start/connecting.html).
3. If the pedal runs other firmware than the editor carries, the editor says "The pedal needs a firmware update". The top bar shows **Needs an update**.
4. Click **Update the pedal**.
5. Keep the pedal plugged in while the progress bar fills. The pedal restarts on the new firmware when it's done, and the editor connects to it again.

The pedal keeps its rig, its own settings and its saved rigs through an update.

Until the pedal is updated, the editor leaves it alone and sends it nothing.

<!-- TODO: a screenshot of the update window and its progress bar. -->

### If something goes wrong

An update is safe to interrupt. The pedal writes the new firmware beside the old one and only switches over once it's all there.

- **If the cable comes out, or the computer sleeps,** the pedal keeps running the firmware it had. Connect again and click **Update the pedal** to start over.
- **If the new firmware doesn't start,** the pedal goes back to the firmware it had, by itself.
- **If the pedal stopped part way through an update,** the editor offers **Update** when it next connects, to finish the job.

Sometimes a new firmware needs more room than the old one. Then the editor says so before it starts. Saved rigs in the way are moved, and none are lost. The pedal may restart twice during such an update.

### When the editor can't update the pedal

The editor can't update the pedal over USB in these cases:

- The pedal is in USB host mode. Power it on holding footswitch 1 to bring it back. See [MIDI connections](connections.html).
- The pedal's firmware is so old that it doesn't answer the editor. The editor says "The pedal didn't answer".
- The pedal's firmware is older than iCap'n's own update system, or the editor says "This update can't go over USB".
- The pedal is still running the firmware it came with, not iCap'n.

In each of these cases, update the pedal by hand once, as described below. From then on, the editor can update it.

## By hand

Updating by hand takes the firmware file and puts the pedal into its loader, a mode in which the pedal's chip takes a new firmware over USB.

### 1. Get the firmware file

In the editor's update window, click **Download the firmware**. You get a file that ends in `.uf2`.

### 2. Put the pedal into its loader

There are two ways. Use whichever you can.

**With the button:** Unplug the pedal. Hold its BOOTSEL button down while you plug it back in, then let go.

<!-- TODO: where the STD10's BOOTSEL button is, and how to reach it. -->

**From a computer:** If the pedal runs iCap'n, open its USB serial port at 1200 baud, and it restarts into its loader. On a Mac, open Terminal and type:

```
ls /dev/cu.usbmodem*
```

That lists the pedal's serial port, such as `/dev/cu.usbmodem24301`. Then type this, with your port's name:

```
stty -f /dev/cu.usbmodem24301 1200
```

The pedal's screen goes dark. That's normal while it's in its loader.

### 3. Copy the firmware onto it

In its loader, the pedal appears as a drive called **RPI-RP2**. Copy the `.uf2` file onto that drive. The pedal restarts on the new firmware by itself, and the editor connects to it again.

Recent versions of macOS may not show the RPI-RP2 drive. If the drive doesn't appear, use [picotool](https://github.com/raspberrypi/picotool), Raspberry Pi's tool for the chip, instead:

```
picotool load -x icaptain.uf2
```

If the pedal already ran iCap'n, updating by hand keeps its rig, its own settings and its saved rigs, just like an update from the editor. A pedal getting iCap'n for the first time starts with the factory rig. Connect the editor to send it yours.
