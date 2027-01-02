# Footswitches

Each footswitch has a panel with everything it does. To open it, turn on Select and click the switch in the drawing. In Play, ⌘-click the switch instead.

![Footswitch 1's whole panel: Label, Global, Radio group, State, On press, + Event…, Hold, LED and Move.](../images/editor/sw-panel.png)

The panel has these parts, from the top.

| Part | What it sets |
| --- | --- |
| **Label** | The switch's name on the pedal's screen. |
| **Global** | Whether the switch does the same thing on every page. This appears only when the rig has pages. |
| **Radio group** | The radio group the switch belongs to. This appears only when the rig has groups. |
| **State** | Whether the switch remembers a state, such as on or off. See [States](states.html). |
| **On press** | The steps that run when you press the switch. |
| **+ Event…** | Steps for other events, such as letting go or a double tap. |
| **Hold** | What holding the switch down does. |
| **LED** | The color of the switch's LED, and when it lights. See [LEDs](leds.html). |
| **Move** | Swaps this switch's job with another switch, or clears it. |

## Label

![The Label box, with DRV typed in it, and the hint "Shown under the switch on the pedal's screen, up to 4 characters."](../images/editor/sw-label.png)

The label is shown under the switch on the pedal's screen. It can have up to 4 characters, and the pedal shows it in capitals. If you leave the label empty, the drawing shows the switch's number.

## Global

When the rig has pages, a switch can be global. A global switch does the same thing on every page. Page switches are often global, so that you can always move to another page.

![Footswitch 10's panel on Every page. Its label is PAGE and Global is ticked.](../images/editor/sw-global.png)

The line above the switch's name shows "Every page" for a global switch. For any other switch, it shows the page's name. Turn Global off to give each page its own setup for this switch again. [Pages](pages.html) explains pages.

## Radio group

When the rig has groups, the panel shows the switch's radio group. In a radio group, turning one switch on turns the others in the group off, like the buttons on an old car radio. To add a switch to a radio group, pick the switch in a group, then turn on that group's Radio group setting. [Groups](groups.html) explains this.

## State

**State** decides whether the switch remembers something, such as on or off.

![State set to Follows Drive · on, with the button + A color and steps for each state under it.](../images/editor/sw-state.png)

**None:** The switch has no states. Every press runs the same steps.

**Internal:** The switch has its own states, such as On and Off. Each state has its own color and steps, and each press moves to the next state.

**Follows:** The switch shows the state of something else, such as a toggle on your gear. Pressing the switch moves that thing to its next value. The switch updates whenever that thing changes.

[States](states.html) covers each choice in detail.

## On press

**On press** lists the steps that run, in order, when you press the switch.

![On press with three steps: Turn on Drive, Turn off Boost, and Toggle Chorus, then + Add a step.](../images/editor/sw-on-press.png)

Click **+ Add a step** to add a step. A new step starts as a Toggle. Pick another kind in its menu, then pick what it acts on. [Steps](steps.html) lists every kind of step.

When the switch follows a toggle or list, the press already moves that toggle or list. The hint under On press says so, for example "Each press turns Drive on or off, then runs these steps." The steps you add run after that.

## Other events

The **+ Event…** menu adds steps for other things you can do with a switch.

![An On release box with a Toggle step, and an On double-tap box with a hint, then the + Event… menu.](../images/editor/sw-events.png)

**On release:** Steps that run when you let go of the switch.

**On double-tap:** Steps that run when you tap the switch twice quickly. These run instead of the press steps. The press steps then wait 0.3 s to see whether a second tap comes.

Click the **✕** at the top of an event's box to remove the event and its steps.

## Hold

**Hold** decides what happens when you hold the switch down. The hold time is 1 s unless you change it in [Settings](settings.html).

**None:** A hold works like a normal press.

**Edit knobs:** While you hold the switch, the encoder adjusts knobs on the gear the switch controls.

**Run steps:** A hold runs its own steps instead of the press steps.

**Momentary:** A tap switches the switch as usual. After a hold, it switches back when you let go.

Edit knobs appears only when the gear the switch acts on has knobs. Momentary needs the switch to have a state, or a first step that toggles something.

### Edit knobs

![Hold set to Edit knobs, with Drive Gain and Drive Level ticked and labeled GAIN and LEVE. Under them is the layout of the switches while editing.](../images/editor/sw-hold-knobs.png)

The list shows the knobs of the gear the switch acts on. Tick up to 7 knobs to edit. Each knob has a label box for its name on the switch. Leave the label empty to use the knob's name.

While editing, the pedal's switches pick the knob to turn. The grid under the list shows which switch picks which knob. The ↺ and ↻ switches turn the knob's value down and up. To move a knob to another switch, drag it onto another switch, or click two switches to swap them. **Back to the board's places** puts the knobs back where they started.

On the pedal, you hold the switch for 1 s to start. Then ↺ and ↻ turn the value, and the labeled switches pick the knob. Tap the switch again to finish.

### Run steps

![Hold set to Run steps, with an On hold (1 s) box, its time box, and the hint "This uses the rig's hold time, set in Settings." Under it is + Longer hold.](../images/editor/sw-hold-steps.png)

The **On hold** box holds the steps a hold runs. Its time box shows how long you hold the switch. Type another time to give this switch its own hold time.

**+ Longer hold** adds another hold with its own, longer time and its own steps. For example, a 1 s hold can run one set of steps, and a 3 s hold another.

### Momentary

![Hold set to Momentary, with the hint "A tap turns it on or off. If you hold it for 1 s, it goes back when you let go."](../images/editor/sw-hold-momentary.png)

With Hold set to Momentary, a tap latches the switch as usual. If you hold the switch, it goes back when you let go. This suits a boost that you sometimes want only for a few notes.

For a switch that is on only while you hold it down, every time, use Momentary under State instead. [States](states.html) explains it.

## LED

The **LED** section sets the LED's color and when it lights.

![The LED section: The LED is lit while Drive is on. Lights when, Color, On brightness, Dim level, Blink with tempo and No LED.](../images/editor/sw-led.png)

[LEDs](leds.html) covers this section.

## Mirror

A switch can be a copy of another switch. Pressing the copy is the same as pressing the other switch, and the copy's LED matches. This is useful on a pedal with pages, or when you want the same job under both feet.

1. Click the switch that should be the copy.
2. Under **State**, click **Follows…**.
3. Click the other switch in the drawing.
4. Tick **Mirror**.

![Footswitch 5's panel. State shows Mirrors Footswitch 3 · NEXT, and Mirror is ticked.](../images/editor/sw-mirror.png)

**Mirror on:** This switch is a copy of the other switch. It has no steps of its own.

**Mirror off:** This switch follows the other switch's state, but has its own colors and steps.

The other switch's panel lists its copies under **Mirrored by**. A switch that follows its state, without mirroring, is listed under **Followed by**. Click an entry to go to it.

![Mirrored by, listing Footswitch 5, with the hint "Each of these is a copy of this one."](../images/editor/sw-mirrored-by.png)

## Move

![The Move section: Swap with and its menu, then the Clear this switch button.](../images/editor/sw-move.png)

**Swap with:** Moves this switch's job to another switch, and that switch's job here. Pick the other switch in the menu. On a rig with pages, both switches must be global, or neither.

**Clear this switch:** Removes everything the switch does. Undo brings it back.
