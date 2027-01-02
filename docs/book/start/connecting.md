# Connecting the editor

The editor talks to the pedal over USB MIDI. Once they're connected, the pedal plays whatever you build, change for change, and the editor shows what happens on the pedal.

## What you need

- The pedal, plugged into the computer with a USB cable.
- Chrome or Edge on a computer, or the iCap'n app on iPhone, iPad or Mac. Other browsers can't reach MIDI devices from a web page.
- The pedal set to connect to a computer, which is how it comes. In USB host mode no editor can reach it. See [MIDI connections](../pedal/connections.html) for the way back.

## Connect

1. Plug the pedal in.
2. Click **Connect** at the top of the editor.

   ![The editor's top bar: the iCap'n name, the rig menu, Undo and Redo, the Connect button, then Select and Play, + Group and + Gear.](../images/start/connect-button.png)

3. The first time, the browser asks whether the editor may use MIDI devices. Allow it.

When it's connected, the button becomes **Disconnect** with a green dot beside it. The simulator stops, because the real pedal takes its place. The screen in the pedal drawing shows the pedal's own screen, live.

If the connection fails, the editor says why. For example, it tells you when MIDI access wasn't allowed or no pedal was found.

## Which rig wins

When the editor connects, it compares the rig it has open with the rig on the pedal.

- **The same rig, unchanged:** nothing happens. You just carry on.
- **A new pedal,** still playing the setup it came with: the open rig goes to it.
- **The same rig, changed on one side:** the editor asks which version to keep. You can keep the newer one, go back to the older one, or keep both as two rigs.
- **The same rig, changed on both sides:** the editor warns you, because keeping one loses the other's changes. Keep both if you're not sure.
- **A different rig:** the editor offers to send the open rig and keep the pedal's rig in your list, to open the pedal's rig instead, or to send the open rig and let the pedal's go.

**Disconnect instead** closes the question and leaves the pedal as it is.

## While it's connected

- Every change you make goes to the pedal right away. A small "Sending…" note shows while a change is on its way.
- A change you make in the pedal's own menus comes back to the editor, and you can undo it there.
- Pressing a footswitch on the pedal lights it in the editor too. In Select, it also opens that switch's settings.
- Moving to another page in the editor moves the pedal to that page, and the other way round.

If you unplug the pedal, the editor shows "Looking…" and connects again by itself when the pedal comes back. **Disconnect** lets the pedal go and starts the simulator again. After a Disconnect, the editor stays disconnected, even after a reload, until you click Connect.

[Connecting and the simulator](../editor/connecting.html) covers all of this in more detail.

## When the editor has newer firmware

The editor carries the firmware it was built with, and it only works with a pedal running that same firmware. When you connect a pedal with other firmware, the editor holds it but doesn't use it. The top bar says **Needs an update**, and a window explains:

> **The pedal needs a firmware update**
>
> The pedal runs 0.1.0 (build …); this editor needs 0.1.0 (build …). Nothing is sent to it till then.

It offers two buttons:

- **Update the pedal** sends the new firmware over USB. It takes about a minute. A progress bar shows how far it has got. Keep the pedal plugged in until the editor says "The pedal's firmware is updated." The pedal restarts on the new firmware and connects again. Its rig, its settings and its saved rigs stay.
- **Download the firmware** saves the firmware file, for updating the pedal by hand.

If the update stops part way, for example because the cable came out, the pedal keeps running the firmware it had. Plug it back in and update again.

A pedal with much older firmware may not answer at all. Then the window says "The pedal didn't answer" and offers only the download. [Updating the firmware](../pedal/firmware.html) explains how to update by hand.

<!-- TODO: a screenshot of the firmware update window (it needs a pedal on another build; the shots can't fake one yet). -->
