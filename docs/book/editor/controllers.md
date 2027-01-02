# Controllers

A controller is a pad controller or a keyboard with knobs that plays the pedal's rig alongside its footswitches. The pedal reads the controller's pads and knobs, and lights its pads. iCap'n knows two kinds:

- **Akai-style pads.** Any pad controller that takes Akai's colors as notes, such as an Akai MPK or APC.
- **An Arturia MiniLab 3.** Its knobs, faders and encoder, its pads, and its screen.

A controller plugs into the computer, phone or tablet, not into the pedal. The host passes its MIDI to and from the pedal's second USB port, **iCap'n Controllers**. In the editor, **MIDI devices on this computer** in Settings does the same. See [Settings](settings.html).

## Adding a controller

1. Click **+ Gear** in the top bar.
2. Under **Controllers**, pick **Akai pads (MPK / APC colors)** or **MiniLab 3 (knobs, faders, pads)**.

![Add gear, with the two controllers at the top.](../images/editor/ctl-add.png)

The controller is added as gear, and drawn in its own band under the pedal.

## Akai-style pads

The pads are drawn under the pedal as two rows of eight.

![Akai pads under the pedal. Three pads have controls, and the rest are dashed.](../images/editor/ctl-pads.png)

A dashed pad does nothing yet. Click it to give it a label, a state, steps and an LED, as you would a footswitch. For what each part does, see [Footswitches](footswitches.html).

![A pad's panel. It turns the Delay on and off, and its LED shows whether the Delay is on.](../images/editor/ctl-pad-panel.png)

**Label:** The pad's name in the editor. Pads have no screen, so the label shows only in the drawing.

**LED:** The color goes to the controller, which shows the nearest color in Akai's palette.

In Play, click a pad to press it.

### The gear's pad settings

Click the controller's gear to see its own settings. The **Pads** section lists each pad and the note it sends.

![The pads' settings in the controller's gear panel.](../images/editor/ctl-pads-gear.png)

**Refresh LEDs every:** How often the pedal sends the pad colors again while the controller isn't answering. This brings the colors back after the controller is unplugged or restarted. It's 2 seconds unless you change it. Set it to 0 to turn this off.

![Refresh LEDs every, with its ⓘ open.](../images/editor/ctl-refresh.png)

**Pads' channel:** The MIDI channel the pads send on. It's the gear's channel unless you set one.

Each pad's row has its name and its note. **Now** shows whether the pad is pressed. The **⋯** button opens steps that run when the pad's color changes. **✕** removes the pad.

## The MiniLab 3

A MiniLab 3 is drawn with its screen, its main encoder, eight knobs, four faders and eight pads. The **Bank A** and **Bank B** buttons show each bank of pads, as the MiniLab's own bank button does.

![The MiniLab 3 in the Clovis Comet example.](../images/editor/ctl-minilab.png)

Put the MiniLab in its DAW mode first. Hold Shift and press pad 3.

In Play, drag or scroll over a knob or fader to turn it, and click a pad to press it. In Select, click any of them to open its panel.

The MiniLab's screen shows the rig's name. When you turn a knob, it shows the knob's name and value. Its screen and pad colors need SysEx over USB. Some hosts, such as Cubasis, don't pass SysEx. The knobs and pads still work without it.

### Knobs and faders

![A knob's panel.](../images/editor/ctl-knob.png)

The panel starts with the CC number and channel the knob sends. You can change them in the gear's Knobs section.

**Turns gear knobs:** Moving it turns the knobs listed under **Moving it turns**. Click **+ Add a knob** to add one. **Range** is the same as for an expression pedal. See [Expression pedals](expression.html).

**Mirror:** Moving it moves another knob or an expression pedal, from where that one is. See "Mirroring", below.

A knob turns the gear from its current value. A fader works by pickup. When you move a fader, the gear's knob doesn't jump. The fader takes over once you move it past the knob's current value.

![A fader that turns one knob, with the pickup hint.](../images/editor/ctl-fader.png)

### The encoder

The MiniLab's main encoder can turn gear knobs step by step, or it can mirror the pedal's encoder. When it mirrors the pedal's encoder, turning, pressing and holding it work like the pedal's encoder, in the pedal's menus too. So you can work the pedal's menus from the MiniLab.

![The encoder, mirroring the pedal's encoder.](../images/editor/ctl-encoder.png)

### Pads

The MiniLab's pads work like Akai pads. Their colors go to the MiniLab over USB as SysEx. The MiniLab can't blink, so a blinking LED shows solid.

![A MiniLab pad's panel.](../images/editor/ctl-pad-minilab.png)

### The gear's controller settings

Click the MiniLab's gear to see its own settings.

![The MiniLab's gear settings: the controller, the encoding, and the knobs, faders and encoders.](../images/editor/ctl-gear.png)

**Controller:** What kind of controller this is. It decides how the pedal lights the pads and whether it writes to a screen.

**Encoding:** How the knobs send their values. Match the setting on the controller itself.

- **Absolute (0–127):** The knob sends its position, and stops at its ends.
- **Relative (64 = no change)** and **Relative (two's complement):** The knob sends how far it turned, and turns endlessly. Controllers do this in one of two ways, so pick the one yours uses.

![Encoding, with its ⓘ open.](../images/editor/ctl-encoding.png)

**Knobs**, **Faders** and **Encoders** list each one with its name and CC number. An encoder also has the CC it sends when pressed. **Turns** shows what it turns. Click it to open that knob's panel. **+ Controller knob** and **+ Fader** add more.

## Is it connected?

A dot beside the controller's name shows whether the controller is answering the pedal. The pedal asks the controller who it is every few seconds.

![The MiniLab's band, with its dot at the right.](../images/editor/ctl-dot.png)

**Green:** The controller is connected and answering.

**Gray:** The controller isn't answering. It may be unplugged, or a host in between may not pass SysEx. The pads and knobs can still work when the dot is gray.

## Mirroring

A control can mirror another control of the same shape. A pad can mirror a footswitch or another pad. Pressing it is the same as pressing that one, and its LED matches. A knob or fader can mirror another knob or an expression pedal. Each turn moves that one by the same amount, and whichever was moved last wins.

To make a pad mirror a footswitch:

1. Click the pad to open its panel.
2. In **State**, click **Follows…**.
3. Click the footswitch in the drawing. A banner at the top says what you can pick. Press Esc to cancel.

![Picking what Pad 4 follows.](../images/editor/ctl-mirror-pick.png)

The pad now mirrors the footswitch, and **Mirror** is ticked.

![Pad 4 mirrors Footswitch 3.](../images/editor/ctl-mirror-panel.png)

**Mirror on:** The pad is a copy of the footswitch. Pressing it is the same as pressing the footswitch, in the menus too, and its LED matches. It has no steps of its own.

**Mirror off:** The pad follows the footswitch's state, but has its own colors and steps.

A control that mirrors another shows a small ⇄ mark in the drawing.

![The MiniLab's pads, with Pad 4 now mirroring Footswitch 3.](../images/editor/ctl-mirror-done.png)

For a knob, fader or encoder, choose **Mirror** at the top of its panel, then click what it mirrors in the drawing. **Pick another…** changes it. Only a controller's encoder can mirror the pedal's encoder.

## Pages

A controller has its own pages, as the pedal does. Its pages are separate from the pedal's, and a step can move both together. See [Pages](pages.html).
