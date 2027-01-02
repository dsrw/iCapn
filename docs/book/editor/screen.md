# The screen

The pedal's screen is part of the drawing, between footswitches 2 and 3 and 7 and 8, as it is on the STD10. It always shows what the pedal's screen shows: the simulator's, or a connected pedal's own screen, live.

![The pedal's screen in the drawing: the rig's name, the footswitch labels and the MIDI log.](../images/editor/screen-drawing.png)

The editor never takes the screen over for itself. What you see there is what you'd see on the pedal.

## The Screen panel

Click the screen in the drawing to open the **Screen** panel. This works in Select and in Play. You can also open it from Cap'n, the rig's own panel, with **Screen →**.

![The Screen panel.](../images/editor/screen-panel.png)

### The screen, larger

The top of the panel shows the screen at a size you can read, with four buttons under it. Together they stand in for the pedal's encoder.

![The screen, larger, with the encoder's buttons.](../images/editor/screen-big.png)

| Button | What it does |
|--------|--------------|
| ⚙ | Opens the pedal's Setup menu, as holding the encoder does, but at once. In a menu, this button is an arrow that goes back. |
| ↺ | Turns the encoder one click to the left. |
| ● | Presses the encoder. Hold it down to open the Setup menu. |
| ↻ | Turns the encoder one click to the right. |

You can also work the screen itself. Scrolling over it turns the encoder, a click presses it, and holding it down opens Setup or goes back. Scrolling over the small screen in the drawing turns the encoder too.

![The pedal's Setup menu, opened with the ⚙ button.](../images/editor/screen-setup.png)

This lets you use the pedal's own menus from the editor, on the simulator or on a connected pedal. For what's in them, see [The Setup menu](../pedal/setup.html).

### This rig's settings

These settings are saved with the rig, so each rig can show the screen its own way.

![This rig's screen settings.](../images/editor/screen-rig.png)

**Footswitches:** Shows each footswitch's label on the screen, in the switch's color. On the STD10, the top row of labels is for footswitches 1 to 5, and the bottom row is for footswitches 6 to 10. Turn this off for more room for the MIDI log.

**Status:** The status line shows the page the pedal is on, and the name of any group the rig matches that has **Show in status** on.

- **Always:** The status line is always there.
- **When it changes:** The status line appears for a moment when something changes, such as a page change or a knob being turned. This is the default.
- **Off:** The status line never shows.

**MIDI log:** Which messages the log on the screen lists.

- **Both:** What the pedal sends and what it receives.
- **Sent:** Only what the pedal sends.
- **Received:** Only what it receives.
- **Off:** No log.

A device with no screen of its own has fewer choices here. See [Devices](devices.html).

### On this pedal

While a pedal is connected, the panel also has **On this pedal**. These settings belong to the pedal, whatever rig it's running. On a pedal with a battery, **Battery meter** is here. It shows the battery's charge in the corner of the screen.

![On this pedal, in the Screen panel.](../images/editor/screen-pedal.png)

## The tuner's steps

The pedal has a chromatic tuner that shows on its screen. You open it with a Tuner footswitch, a step that turns on the Pedal's **Tuner**, or the Setup menu. For how the tuner works and where its pitch comes from, see [The tuner](../pedal/tuner.html) and [The tuner plugin](../apps/tuner.html).

The **Tuner** section of the Screen panel holds the tuner's own steps.

![The tuner's steps: mute the amp while tuning, and bring it back after.](../images/editor/screen-tuner.png)

**When it opens:** Steps that run each time the tuner opens.

**When it closes:** Steps that run each time the tuner closes.

They run however the tuner is opened or closed: by a footswitch, by a step, by a click of the encoder, or from the menus. So the usual way to mute while tuning is to mute in **When it opens** and unmute in **When it closes**. Then the sound comes back even if you leave the tuner with the encoder.

On a device with no screen, the tuner can't show, so the editor doesn't offer it. If a rig already has tuner steps, the panel keeps them and says they're kept for a pedal that has a screen.

## The tuner on the drawing

When you pick something for a step or a condition, and the Pedal's Tuner is one of the choices, the screen in the drawing shows the tuner. Click it to pick the Tuner. The same happens while you choose gear for a group: click the screen to add the tuner to the group or take it out.
