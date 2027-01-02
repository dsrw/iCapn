# Gear

Gear is anything the pedal sends MIDI to: an amp modeler, an effect pedal, a synth, a looper or a DAW. Each piece of gear in a rig says what the gear can do, such as a delay that turns on and off, an amp with channels, or a knob for the mix. The footswitches then use those parts. A switch turns the delay on, or picks the lead channel.

Each piece of gear is a card in the **Gear** section on the left. Click a card to open the gear's panel.

![The Delay card: its name, a light that shows whether it is on, its current option, Digital, and two knobs.](../images/editor/gear-chip.png)

## Adding gear

Click **+ Gear** in the top bar, or press G. The **Add gear** dialog opens.

![The Add gear dialog: a search box, then Controllers, and Popular gear such as Fractal Audio Axe-Fx III, Kemper Profiler and Line 6 Helix.](../images/editor/gear-add.png)

The dialog lists gear from the gear list, a library of several hundred devices whose MIDI is already mapped. It has these sections.

**Controllers:** Controllers the pedal reads and lights, such as Akai pads and the Arturia MiniLab 3. [Controllers](controllers.html) describes them.

**Recent:** Gear you added before.

**Popular:** Gear that many players use.

**Set it up yourself:** Starting points for gear that isn't in the list.

Under each device, a line sums up what the gear list knows about it, such as "Presets · Snapshots · 1 list · 4 on/off · 9 knobs · 24 actions". A **Detailed** badge means that the device was mapped in detail for iCap'n. The other devices come from OpenMIDI, a shared library of MIDI maps.

### Searching

Type in the search box to search the gear list by maker or name.

![A search for "helix" finds Line 6 Helix and Line 6 Helix Stadium. Under them, "Not it?" offers to set it up yourself, named "Helix", and the starting points.](../images/editor/gear-search.png)

Use ↑ and ↓ to move through the results, and Enter to add the highlighted device. If the search finds many devices, the dialog shows the first 40 and a **Show all** button. Esc clears the search, and a second Esc closes the dialog.

If the device you want isn't there, click **Set it up yourself, named** followed by what you typed. You can also pick one of the starting points.

### Gear you set up yourself

The starting points give new gear a few typical parts. You can change everything later.

| Starting point | What it starts with |
| --- | --- |
| **Effect pedal** | On and off, and a level knob. |
| **Amp or modeler** | Channels picked by Program Change, and a volume knob. |
| **Keyboard or synth** | Sounds picked by Program Change. |
| **DAW** | Play, stop and record. |
| **Looper** | Record while held, play, undo and clear. |
| **Something else** | Nothing. You add what it can do. |

Gear that does nothing yet shows **What is it?** at the top of its panel, with the same starting points. **Find it in the gear list…** opens the gear list to search for it instead.

![What is it? with Find it in the gear list… and the starting points Effect pedal, Amp or modeler, Keyboard or synth, DAW, Looper and Something else.](../images/editor/gear-what-is-it.png)

## The gear's panel

The top of the panel has the gear's name, where the gear came from, its MIDI channel and MIDI feedback.

![The top of Delay's panel: the name, "Set up by hand. Find it in the gear list…", MIDI channel 1, and the MIDI feedback checkbox.](../images/editor/gear-top.png)

**Name:** The name shown on the gear's card and throughout the editor.

**MIDI channel:** The channel the gear listens on, from 1 to 16. Set the same channel on the gear itself.

**MIDI feedback:** Turn this on when the gear reports its own changes, such as a preset change or a press on its own switches. The pedal's LEDs then follow those changes. This needs the gear's MIDI out connected to the pedal.

### From the gear list

Gear you added from the gear list shows a **From the gear list** box. The box names the device. It also has any setup notes, which tell you what to turn on in the gear so that it answers the pedal.

![From the gear list: Line 6 Helix, Detailed, with a setup note about MIDI PC Receive, and the Change… and Update to the list's map buttons.](../images/editor/gear-from-list.png)

Gear you set up yourself says "Set up by hand" instead. Click **Find it in the gear list…** to replace its setup with the gear list's map of the device.

## Toggles

A toggle is something that turns on and off, such as an effect or a boost. Each toggle has a row.

![The Toggles section: a toggle named Delay on CC 23, with On 127 and Off 0. Under it are + When it turns on, + When it turns off, and Initially on.](../images/editor/gear-toggles.png)

**Name:** The toggle's name. If you leave it empty, the toggle uses the gear's name.

**CC:** The CC number the toggle sends.

**On and Off:** The values it sends to turn on and to turn off. These are 127 and 0 unless you change them.

Click **⋯** to see more.

**+ When it turns on and + When it turns off:** Steps that run whenever the toggle turns on or off, from anywhere in the rig. Use them when turning the gear on takes more than one message.

**Initially on:** The toggle starts on when the pedal powers on.

A toggle with no CC sends no MIDI. The pedal still keeps track of whether it is on. To make it send something, add steps for turning it on or off.

## Lists

A list is a set of options where only one is chosen at a time, such as presets, channels or delay types.

![The Lists section: a list named Delay that picks with CC 50. Its three options are Digital with value 0, Tape with 1 and Analog with 2. Each option has a + When chosen button.](../images/editor/gear-lists.png)

**Picks with:** How the gear is told which option to choose.

**Program Change:** Each option sends a Program Change with its own number.

**CC:** Each option sends the same CC, with its own value.

**A CC each:** Each option sends its own CC.

Click the button that counts the options, such as **3 options ▸**, to show the options. Click **+ Option** to add one.

**+ When chosen:** Steps that run whenever this option is chosen, from anywhere in the rig.

![The When Champ is chosen box under an option, with two steps: Turn on Helix Fender Champ, and Turn off Helix JCM800.](../images/editor/gear-when-chosen.png)

## Knobs

A knob is a continuous control, such as a mix, a volume or a delay time. The expression pedals, the encoder and steps can turn knobs.

![The Knobs section: Mix on CC 30 and Time on CC 31, each from 0 to 127, with no initial value.](../images/editor/gear-knobs.png)

**CC:** The CC number the knob sends.

**Min and Max:** The lowest and highest values the knob sends.

**Initial:** The knob's value at power-on. Leave it empty when you don't know the value. The knob's dial on the gear's card is dashed until the value is known.

## Actions

An action is a single message that does one thing, such as tap tempo or the next marker in a DAW. A Trigger step sends it.

![The Actions section: an action named Tap tempo that sends CC 64 with value 127. The Momentary box is not ticked.](../images/editor/gear-actions.png)

**Sends:** CC, Program Change or Note on.

**# and Value:** The number and value of the message.

**Momentary:** The action sends again when you let go of the switch. It sends CC value 0, or a Note off. When this is off, the action sends only when you press the switch.

## Adding parts

The **Add** buttons near the bottom of the panel add a part of each kind.

![The Add section: + Toggle, + List, + Knob, + Action, + Pad, + Controller knob and + Fader.](../images/editor/gear-add-parts.png)

**+ Pad**, **+ Controller knob** and **+ Fader** are for controllers, such as a pad controller or a MiniLab. [Controllers](controllers.html) describes them.

When gear has several toggles, lists or knobs, **Open all** and **Close all** beside the section's heading show or hide all their details at once.

## MIDI Teach

Many devices have MIDI Learn. You start MIDI Learn on the gear for one of its controls, then send it a message. The gear then assigns that message to the control. MIDI Teach sends those messages from the editor.

1. Click **MIDI Teach…** in the gear's panel.
2. On the gear, start MIDI Learn for a control.
3. In the dialog, click **Send** beside the matching part.
4. Repeat for each control you want to teach.

![The MIDI Teach dialog for Delay, with a Send button for each part, a Step through on the pedal button, and Close.](../images/editor/gear-teach.png)

**Step through on the pedal** goes through the parts one at a time. The pedal's screen shows the part that is up next. The dialog then has four buttons.

**Send:** Sends the part's message. After a moment, the next part comes up.

**Skip:** Moves to the next part without sending.

**Back:** Goes back to the part before.

**Done:** Stops stepping through.

The connected pedal sends the messages on the gear's channel. When no pedal is connected, the simulator sends them.

## Used by

**Used by** lists everything in the rig that uses this gear: switches, groups, steps and other controls. Click an entry to go to it. An entry on another page says which page.

![Used by, with links to the switches and the groups that use the gear.](../images/editor/gear-used-by.png)

If nothing uses the gear, the list says "Nothing uses it yet."

## Order and deleting

**Order** moves the gear's card earlier or later in the Gear section. You can also drag the card.

The button at the bottom of the panel deletes the gear. Undo brings it back. If a switch or step used the gear, it now needs a new pick, and the ⚠ in the top bar lists it.

## Changing the device

**Change…** in the From the gear list box replaces the gear with another device from the gear list. You might use it when you replace a Helix with an HX Stomp.

![The dialog Replace Helix with Line 6 HX Stomp? It keeps the name and channel, lists what carries over, and names what the HX Stomp doesn't have.](../images/editor/gear-change.png)

The dialog says what carries over to the new device. It also lists what the new device doesn't have, and what you need to pick again. Click **Replace** to go ahead.

## Updating to the gear list's map

The gear list improves over time. When the list's map of your device differs from the gear in your rig, the From the gear list box offers **Update to the list's map…**. The button counts the parts that are new and the parts that differ.

![The button Update to the list's map… (1 new, 1 differ).](../images/editor/gear-update-button.png)

Click it to see the differences.

![The dialog Update Helix to the gear list's map? "Looper half speed" is ticked under In the list, not here. "EXP 1", which uses CC 99 here and 1 in the list, is not ticked under Here otherwise.](../images/editor/gear-update.png)

**In the list, not here:** Parts the gear list has that your gear doesn't. These are ticked.

**Here otherwise:** Parts that you set up differently. These aren't ticked, so your own settings stay unless you tick them.

Click **Update** to take what is ticked. Everything else stays as it is.

## Variables

A variable is a value the rig keeps for its own use. It sends no MIDI. One step sets a variable, and another step, an LED or a group reads it. For example, a switch can choose a loop mode, and other switches can act on that mode.

Variables belong to the pedal itself. Click the pedal's body in the drawing to open the Cap'n panel, then scroll to **Variables**.

![The Variables section with a list named Amp. Its options are Champ and JCM800, each with When chosen steps, and the initial option is Champ. Under it are + On/off, + List and + Number.](../images/editor/gear-variables.png)

There are three kinds of variable.

**On/off:** A value that is on or off, like a toggle. It has an initial value.

**List:** A set of options, like a gear's list. Each option can have **When chosen** steps, and the list has an **Initial option**.

**Number:** A number between a lowest and a highest value, like a knob. It has an initial value.

The pedal also has built-in values that steps and conditions can read. They include Page, Brightness, Tuner, Tempo and, on a pedal with a battery, Battery. The Cap'n panel lists the ones your device has.
