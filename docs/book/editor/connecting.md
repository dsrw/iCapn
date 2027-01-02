# Connecting a pedal

The editor works with or without a pedal. With no pedal connected, your rig runs on a simulator of the pedal, right in the editor. When you connect a pedal over USB, the pedal takes the simulator's place, and every change you make goes straight to it.

## With nothing connected

The pedal in the editor's drawing is always live. With nothing connected, it's a simulator running the pedal's own firmware with your rig. When you make a change, the simulator takes it and keeps playing, just as a connected pedal would.

**↻ Restart**, in the Cap'n header, starts a fresh simulator, as if you had just plugged in the pedal. The rig's **On startup** steps run again. It's offered only while no pedal is connected.

You can play the simulator from real MIDI gear on your computer. Tick the device under **MIDI devices on this computer** in Settings. See [Settings](settings.html).

## Connecting

You need Chrome or Edge, with the editor opened over https. Other browsers can't connect to the pedal. The iCap'n app for iPhone, iPad and Mac connects over USB too. See [The app](../apps/app.html).

1. Plug the pedal into the computer with a USB cable.
2. Click **Connect** in the top bar.

   ![The top bar, with Connect.](../images/editor/connect-bar.png)

3. The first time, the browser asks to let the editor use MIDI devices. Allow it.

Once it's connected, the top bar shows a green dot and **Disconnect**.

![The top bar while the pedal is connected.](../images/editor/connect-connected.png)

A message says what happened to the rig:

![The pedal had its factory setup, so the editor sent it this rig.](../images/editor/connect-notice.png)

| The message | What it means |
|-------------|---------------|
| Connected. The pedal has this rig. | The pedal and the editor already had the same rig. |
| Connected. This rig was sent to the pedal. | The pedal had only its factory setup, so it took this rig. |
| Connected. The pedal plays … | The pedal had another of your rigs, and the editor opened it. |

If the two sides disagree, the editor asks you which to keep. See "When the rigs differ", below.

### When it doesn't connect

**No pedal found.** The editor can't see a pedal. Plug it in over USB, then connect again. Some USB cables carry only power, so if it still isn't found, try another cable.

**The pedal didn't answer.** The pedal's firmware is too old to talk to this editor. Update it by hand. See [Updating the firmware](../pedal/firmware.html).

**Connecting needs Chrome or Edge.** Open the editor in Chrome or Edge, or use the app.

**Connecting needs the editor over https.** Open the editor from an https address.

A pedal in USB host mode never shows up, because it's the host for other gear then. To turn USB host mode off, hold footswitch 1 while you power the pedal on.

### Unplugging and disconnecting

If the pedal is unplugged or restarts, the bar says **Looking…**. The editor reconnects by itself when the pedal comes back. To stop waiting and go back to the simulator, click **Use the simulator**.

Click **Disconnect** to let the pedal go. The simulator takes over with the rig as it is. The editor stays disconnected, even after a reload, until you click **Connect** again.

## While connected

### Kept in step

The pedal and the editor keep the same rig the whole time, and either side can change it.

- **A change in the editor** goes to the pedal at once. The top bar says **Sending…** while it's on its way.
- **A change in the pedal's menus** comes back to the editor. It's an undo step like any other, so **Undo** takes it back on both sides.
- **While someone is using the pedal's menus,** the editor waits. The top bar says **Waiting for the pedal's menus…**, and the change goes as soon as the menus are free. The editor never interrupts what you're doing on the pedal.
- **If both sides change the rig at once,** each side's changes are kept. If both changed the same setting, the pedal's change wins.
- **Load rig on the pedal** opens that rig in the editor.

### Playing

The drawing shows the pedal itself now. Pressing a footswitch on the pedal lights it in the editor, and the screen in the drawing shows the pedal's own screen. A press on the pedal always plays. It never selects anything in the editor.

In Play, clicking a footswitch in the editor presses it on the pedal. The page tabs move the pedal to that page. Gear in the editor follows what the pedal sends, and what it hears from other gear. See [A tour of the editor](tour.html).

### The pedal's own settings

While a pedal is connected, Settings and Screen also show the settings that belong to the pedal, such as its brightness and MIDI thru. A change on either side shows on the other. See [Settings](settings.html) and [The screen](screen.html).

## When the rigs differ

If the rig changed in the editor and on the pedal since they were last together, the editor asks which to keep when you connect.

![The editor's rig changed since it was last sent.](../images/editor/connect-dialog.png)

**This editor's rig is newer:** The rig changed here while the pedal was away.

- **Keep the newer:** Sends the editor's version to the pedal.
- **Keep the older:** Goes back to the pedal's version here.
- **Keep both:** Takes the pedal's version here, and keeps the editor's version as a separate rig.

**The pedal's rig is newer:** The rig changed in the pedal's menus. The choices are the same.

**Both have changed:** Each side changed the rig.

- **Keep the pedal's:** Takes the pedal's version here. The editor's changes are lost.
- **Keep this one:** Sends the editor's version to the pedal. The pedal's changes are lost.
- **Keep both:** Takes the pedal's version here, and keeps the editor's version as a separate rig.

**The pedal has a rig this editor doesn't:** The pedal plays a rig that isn't one of yours here. You can send the open rig and keep the pedal's in your rigs, open the pedal's rig here, or send the open rig and replace the pedal's.

Each dialog also has **Disconnect instead**, which leaves both sides as they are.

## Firmware updates

The editor carries the firmware it needs. When you connect a pedal that runs other firmware, the editor offers to update it, and sends nothing to the pedal until then. The top bar says **Needs an update**. Click it to see the choices again.

![The editor offers to update the pedal.](../images/editor/connect-firmware.png)

**Update the pedal:** Updates the pedal over USB. It takes about a minute. Keep the pedal plugged in. It restarts when it's done, and its rig, settings and saved rigs stay.

**Download the firmware:** Saves the firmware file, so you can update the pedal by hand.

**Disconnect:** Leaves the pedal as it is.

If the pedal's firmware is too old to update from the editor, the editor says so and offers the file to copy onto the pedal by hand. For both ways, see [Updating the firmware](../pedal/firmware.html).
