# The iCap'n plugin

The **iCap'n** plugin is the pedal without the pedal. It runs the pedal's own firmware inside a host such as AUM, Loopy Pro or Cubasis. MIDI from the host goes in, as it would into a pedal's USB port. What the rig sends comes out of the plugin, for the host to route to your gear.

You play it with a controller, such as a MiniLab 3, Akai pads or another iCap'n. The rig does everything it would on a pedal. It changes pages, applies groups, runs steps, turns knobs and lights the controller's pads.

## Setting it up

1. In the host, add **iCap'n** as a MIDI plugin. You'll find it by ICap.
2. Route your controller's MIDI to the plugin.
3. Route the plugin's **iCap'n** output to your gear.
4. Route the plugin's **Controllers** output to your controller.

<!-- TODO: screenshot from AUM: a MiniLab 3 routed to the iCap'n plugin, and its outputs to gear and back to the MiniLab. -->

## Its two outputs

The plugin has two MIDI outputs, as the pedal has two USB ports.

**iCap'n:** What the rig sends your gear. Route it to the gear the rig controls.

**Controllers:** What the rig sends the controllers it plays. This is the pads' colors, a MiniLab's screen and colors, and the question that asks each controller who it is. Route it to the controller.

## The editor in its window

Open the plugin's window to edit its rig. The window holds the same editor as the app and the browser, and it edits the plugin's own rig. Changes go to the plugin as you make them, and the screen in the drawing is the plugin's screen.

<!-- TODO: screenshot from the app: the iCap'n plugin's window in AUM, with the Clovis Comet example. -->

The plugin has no footswitches, screen or jacks, so its rig is drawn for **This device**. You play it with a controller's pads and knobs, or with MIDI that comes in. See [Devices](../editor/devices.html).

Some things are left out, because the plugin can't reach a pedal.

- There's no **Connect** and no Device menu.
- **+ Gear** doesn't offer iCap'n pedals and boards.
- Examples open drawn for This device.

To edit a pedal, use the app. On an iPad you can run the app beside the host in Split View.

### A rig made for a pedal

The plugin uses the same rigs as the app, in iCloud Drive. A rig made for a pedal keeps its device, and the editor says that the plugin runs it as This device. Click **Draw it for This device** to draw it that way. Nothing changes in the rig until you do. See [The app](app.html).

## Good to know

**One rig for every copy.** Every copy of the iCap'n plugin in a host shares one rig. Two windows open at once are two editors of the same rig.

**The pedal and the plugin both play.** If your pedal and the plugin are both routed to the same gear, the gear gets MIDI from both. Route one or the other.

**In Cubasis,** the controller's SysEx is dropped. A MiniLab's screen stays blank there, though its knobs and pads still work.
