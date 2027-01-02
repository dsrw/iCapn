# A tour

The editor has two halves. The left half shows the whole rig: the top bar, the rig's groups and gear, and the pedal drawing. The right half is the panel, which shows the settings of whatever you selected.

![The editor with the Band rig example open. The top bar, groups, gear and pedal drawing are on the left. Footswitch 4's panel is on the right.](../images/editor/tour-editor.png)

## The top bar

![The top bar: iCap'n, the rig's name, Undo, Redo, Connect, the Select and Play buttons, + Group and + Gear.](../images/editor/tour-topbar.png)

From left to right, the top bar has these parts.

| Part | What it does |
| --- | --- |
| The rig's name | Opens the rig menu, where you rename the rig, switch to another rig or open an example. See [Rigs](rigs.html). |
| Undo and Redo | Take back your last change, or make it again. |
| **Connect** | Connects to a pedal over USB. See [Connecting and the simulator](connecting.html). |
| Select and Play | Decide what a click in the drawing does. See below. |
| **+ Group** | Adds a group, which sets several pieces of gear at once. See [Groups](groups.html). |
| **+ Gear** | Adds gear for the pedal to control. See [Gear](gear.html). |

When the rig has something that won't reach the pedal, a ⚠ with a count appears after Connect. It turns red when the rig can't run at all. In that case the pedal keeps running the last version that could. Click the ⚠ to see the list of problems.

## The left half

![The Groups and Gear sections. Each group is a pill, and each piece of gear is a card with its name, its current option and its knobs.](../images/editor/tour-left-sections.png)

**Groups:** This section appears once the rig has a group. Each group is a pill. Click one to open its panel.

**Gear:** Each piece of gear is a card. The card shows the gear's name, the option its list is on, and a small dial for each knob. A light on the card shows whether the gear is on. A dashed dial means the editor doesn't know the knob's value yet.

**Cap'n:** This section holds the pedal drawing. The menu beside the heading shows the device the rig is drawn for, such as STD10. **Restart** restarts the pedal with this rig, and **⚙ Settings** opens the rig's settings.

Click the arrow beside a section's heading to fold it away.

### The pedal drawing

![The pedal drawing of an STD10: ten footswitches with their labels and LEDs, the screen, the encoder, two expression pedal sliders, and the page tabs underneath.](../images/editor/tour-pedal.png)

The drawing shows the pedal's footswitches with their labels and LED colors, the screen, and the encoder. Under them are a slider for each expression pedal. If the rig has pages, the page tabs are under the drawing. Click a tab to move the pedal to that page.

The screen in the drawing is the pedal's real screen. It shows what your pedal would show right now.

When you select gear, lines run from its card to the switches that use it.

![The Delay card selected, with a line from the card down to the DLY switch in the drawing.](../images/editor/tour-lines.png)

## The panel on the right

The panel shows the settings of the thing you selected. Click a footswitch, a piece of gear, a group, the encoder or the screen to open its panel. Click the pedal's body to open the Cap'n panel, which holds the rig's variables and steps.

With nothing selected, the panel shows the MIDI messages the rig has sent. This list is called **MIDI OUT**. Each line shows the channel, the message and what the message means.

![The panel with nothing selected: a short hint, then the MIDI OUT list of the messages the rig sent.](../images/editor/tour-midi-log.png)

## Select and Play

The two buttons beside + Group decide what a click in the drawing does.

![The Select button, an arrow, and the Play button, a hand.](../images/editor/tour-select-play.png)

**Select:** This is the arrow button. A click on a footswitch, a card or a pill selects it and opens its panel.

**Play:** This is the hand button. A click on a footswitch presses it, as your foot would. A click on a group applies it. A click on gear with a single on/off toggle turns it on or off. You can also drag the expression sliders and turn the encoder.

In either mode, the pedal is live. Pressing a real footswitch, or a switch in the drawing, never selects anything.

### Keys and modifiers

| Key | What it does |
| --- | --- |
| V | Turns on Select. |
| H | Turns on Play. |
| Esc | Closes a menu, dialog or ⓘ bubble. If nothing is open, it turns on Play. |
| 1 to 9, and 0 | Press footswitches 1 to 10. Hold the key to hold the switch. |
| G | Opens Add gear. |
| ⌘Z | Undo. |
| ⇧⌘Z | Redo. |

On Windows and Linux, use Ctrl in place of ⌘. The keys do nothing while you are typing in a text box.

A modifier changes a single click.

**⌘-click:** Does what the other mode's click does. In Play, it selects. In Select, it presses. On Windows and Linux, use Ctrl-click.

**⌥-click:** Only presses, in either mode. On Windows and Linux, use Alt-click.

Scrolling over the screen or the encoder turns the encoder. In Play, clicking the encoder presses it, and holding it opens the pedal's setup.

## Picking

Some settings ask you to pick something on the left, such as the gear a step turns on. When you click one of these, a banner appears under the top bar and tells you what to pick. The things you can pick are outlined with a dashed line.

![The banner under the top bar says "Pick gear to turn on and off, or + Gear for new gear.", with a Cancel button.](../images/editor/tour-picking.png)

Click the thing you want. To stop without picking, click **Cancel** or press Esc.

## Undo and Redo

Every change you make can be undone, including deleting gear or clearing a switch. Click Undo in the top bar, or press ⌘Z. Redo, or ⇧⌘Z, makes the change again.

Undo takes back changes to the open rig only. When you open another rig, its undo history starts empty.
