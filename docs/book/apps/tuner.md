# iCap'n Tuner

**iCap'n Tuner** is an audio plugin that comes with the app. It does two jobs:

- **The tuner.** While the pedal's tuner is open, the plugin listens to your guitar and sends the pitch to the pedal. The pedal shows it on its screen.
- **The bridge.** It passes MIDI between the pedal and your other gear, for hosts that don't pass it themselves, such as Cubasis.

You can use either job alone.

## The tuner

The pedal's tuner needs something to tell it the pitch. With an iPhone or iPad in your rig, iCap'n Tuner does that.

1. Open the tuner on the pedal, with a Tuner footswitch or from the Setup menu.
2. The pedal tells the plugin its tuner is open.
3. The plugin listens to your guitar and sends the pitch to the pedal about 25 times a second.
4. Close the tuner on the pedal, and the plugin stops listening.

![The pedal's tuner, waiting for a note.](../images/apps/tuner-waiting.png) ![The pedal's tuner, showing E flat 2, four cents flat.](../images/apps/tuner-reading.png)

The screen shows the note, how many cents sharp or flat it is, a needle and a strobe. The needle turns green when you're within 2 cents. The note is always named with sharps, so E flat shows as D#. For more about the tuner on the pedal, see [The tuner](../pedal/tuner.html).

The plugin never mutes your sound. While the tuner is closed, your audio passes through untouched and the plugin doesn't analyze anything. To mute while tuning, add steps to the tuner that mute your amp. See [The screen](../editor/screen.html).

### In AUM

1. On your guitar's input channel, add **iCap'n Tuner** as an effect. You'll find it under Audio Unit Extensions, by ICap. Put it first, before anything that changes the pitch.
2. Give a footswitch on the pedal the Tuner mode, or a step that turns on the Pedal's **Tuner**.
3. Press it and play a string.

That's all you need. If you like, you can also route MIDI in AUM's routing matrix. Route the pedal's **iCap'n** output to iCap'n Tuner, and iCap'n Tuner's **Tuner** output to the pedal's input. It does no harm, because the plugin already talks to the pedal itself.

<!-- TODO: screenshot from AUM: iCap'n Tuner first on the guitar channel. -->

### In Loopy Pro

1. On the channel strip your guitar goes through, add the effect **iCap'n Tuner**.
2. Open the tuner from the pedal, and play.

As in AUM, you can also route the pedal's MIDI into the plugin and the plugin's **Tuner** output to the pedal, but you don't need to.

### In Cubasis

Add **iCap'n Tuner** as an insert effect on your guitar's audio track. You don't need to route anything for the tuner.

## The bridge

Some of what the pedal sends its controllers is SysEx. It sends a MiniLab 3 the text for its screen and the colors for its pads. It also asks each controller who it is, and needs the answer back. Cubasis passes notes and CCs, but drops all SysEx. So in Cubasis, a MiniLab's screen stays blank, and the pedal never hears it answer.

iCap'n Tuner fixes this. It passes MIDI between the pedal and each piece of gear you choose, without going through the host.

<!-- TODO: screenshot from the app: iCap'n Tuner's window, with a MiniLab 3 at SysEx. -->

### The plugin's window

Open iCap'n Tuner's window in the host. Under **Passed between the pedal and your gear**, each piece of MIDI gear on the device has its own row, with three choices.

**None:** The plugin passes nothing for this device. The host carries its MIDI.

**SysEx:** The plugin passes SysEx both ways between this device and the pedal. The host still carries notes, CCs and clock. This is what a controller needs in Cubasis. In a host that passes SysEx too, such as AUM, the messages arrive twice, which does no harm.

**All:** The plugin passes everything both ways between this device and the pedal. Use it for a device the host routes nothing for. If the host routes the device as well, every note and knob turn arrives twice.

The controllers your rig plays start at **SysEx**, and everything else starts at **None**. Under each of the rig's controllers, the window says "In the rig" and the controller's name. Your choice for each device is kept by its name, for every song and every copy of the plugin.

The pedal itself isn't listed, and neither are thru ports. A line at the bottom says which pedal the plugin found and which controllers its rig plays. If nothing else is plugged in, the window says "No other MIDI gear connected."

### With a MiniLab 3 in Cubasis

1. Plug the pedal and the MiniLab 3 into the iPhone or iPad, through a hub.
2. In Cubasis, route the MiniLab's MIDI to the pedal, as for any MIDI gear.
3. Add **iCap'n Tuner** as an insert effect on any audio track.
4. Open the plugin's window. The MiniLab is listed with "In the rig", at **SysEx**.

The MiniLab's screen now shows the rig's names and values, and its pads show their colors.

### Bridge test

Under the list, **Bridge test ▸** opens a test screen. **Run test** lists the MIDI ports the plugin sees, and asks every device who it is. **MiniLab text** sends a line of text to a MiniLab's screen. **Copy log** copies the results, so you can send them with a question or a bug report. You won't need it to play.
