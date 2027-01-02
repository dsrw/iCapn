# States

A switch with states remembers something between presses, such as whether it is on or off. Each state can have its own LED color and its own steps. A press moves the switch to its next state.

You set this up with **State**, near the top of the switch's panel. It has three choices.

**None:** The switch has no states. Every press runs the same steps.

**Internal:** The switch has its own states, such as On and Off. Each state has its own color and steps. Each press moves to the next state.

**Follows:** The switch shows the state of something else. That can be a toggle or list on your gear, a Pedal variable, another switch or pad, or a group. Pressing the switch moves that thing to its next value. The switch updates whenever that thing changes.

## None

With State set to None, the switch has just one list of steps, **On press**. It runs the same steps every time you press it. This suits a switch that sends the same message each time, such as tap tempo or a preset change.

## Internal

Click **Internal** to give the switch its own states. A new switch gets two states, Off and On.

![State set to Internal, with Momentary, Initial state Off, and the two states Off and On. Each state has a color dot, a name and a + Step button.](../images/editor/states-new.png)

Each state has a row with these parts.

**The color dot:** The LED's color while the switch is in this state.

**The name:** The state's name. Other steps and conditions use it.

**+ Step:** Adds a step that runs when the switch moves to this state.

**✕:** Removes the state.

Click **+ State** to add another state. A switch can have as many states as you need. Each press moves to the next one, and after the last one it goes back to the first.

![A switch with three states: Clear, Orange and Blue. Clear has no color, and "it starts here" is shown beside it.](../images/editor/states-internal.png)

### Steps for each state

Each state's steps run when the switch moves into that state. Here, the Off state turns Drive off and the On state turns Drive on.

![The Off state with a Turn off Drive step, and the On state with a Turn on Drive step.](../images/editor/states-two.png)

### The color of a state

Click a state's color dot to pick its color and brightness.

![The Orange state's dot clicked. Under it are the palette's colors, and the brightness choices Full, The rig's (2%), Set… and 0%.](../images/editor/states-color.png)

The colors are the rig's palette. Under them, pick how bright the LED is in this state.

**Full:** The LED is at full brightness.

**The rig's:** The LED uses the rig's dim level, which is shown in brackets. This suits an Off state.

**Set…:** You type a brightness of your own.

**0%:** The LED is off in this state.

[LEDs](leds.html) explains the palette and the dim level.

### Initial state

**Initial state** is the state the switch starts in at power-on. Its steps don't run then. The state it starts in says "it starts here".

### Momentary

A switch with two states can be Momentary. The switch is in its second state only while you hold it down. It goes back to its first state when you let go.

![Momentary ticked. The Off state says "let go (it starts here)" and the On state says "while held".](../images/editor/states-momentary.png)

This suits a boost or a freeze that should last only while your foot is down.

For a switch that stays on after a tap but springs back after a hold, use Momentary under Hold instead. [Footswitches](footswitches.html) explains it.

### States that name groups

When the rig has groups, **+ Named groups** lets each state name a group. A state's **Names the group** menu picks the group.

![Four states, Clean, Blue, Purple and White. Each applies a group of the same name, and each has a Names the group menu.](../images/editor/states-groups.png)

An Apply group or Clear group step can then use "the group a list names". That step acts on the group named by the switch's current state. So a single step follows the switch. [Groups](groups.html) explains groups.

### The switch's state as a variable

The hint under the states says how other steps can read them. For example, "Other steps can use this state as the Pedal variable SEL." The variable has the switch's label as its name. A switch without a label uses its number, such as Footswitch 4. A condition such as "SEL is Orange" can then test the switch's state. [Conditions](conditions.html) explains conditions.

## Follows

Click **Follows…** to make the switch follow something else. A banner asks you to pick it on the left.

![Picking: the banner says "Pick where the footswitch's state comes from: gear with a toggle or a list, a switch or pad." The gear cards and the switches are outlined.](../images/editor/states-picking.png)

You can pick gear with a toggle or a list, another switch, or a pad. To follow a Pedal variable, click the pedal's body, around the switches. To follow a group, pick a group pill.

After you pick, the State button names what the switch follows, such as **Follows TH-U Guitar**. If the gear has more than one toggle or list, **Which** picks the one to follow.

![State set to Follows TH-U Guitar, with Which set to Reverb and the Runs on every change checkbox.](../images/editor/states-choice.png)

Each press moves that toggle or list to its next value. The switch's LED follows it, however it changes.

### Following a toggle

When a switch follows a toggle, it lights while the toggle is on and dims while it is off. Steps you add under On press run after the press turns the toggle on or off.

To give each state its own color and steps, click **+ A color and steps for each state**.

![State set to Follows TH-U Guitar, with the states Off and On, each with its own color and + Step. Under them are the hint and Back to one color.](../images/editor/states-follows.png)

The states are named after the toggle's or list's values. You pick their colors and add their steps as for Internal states.

**Back to one color** appears when none of the states have steps. It turns the switch back into a plain switch. The switch then lights in the On color while the toggle is on, and dims while it is off.

### Runs on every change

A switch that follows a toggle or list can also run its states' steps when that thing changes some other way.

**Off:** A state's steps run only when you press this switch.

**On:** The steps also run when the toggle or list changes another way, such as from another switch, a step or a group. They don't run at power-on, or when the gear reports a change itself.

### Following a group

When a switch follows a group, each press applies the group. The switch lights while the rig matches the group. The steps under On press run after the group is applied. [Groups](groups.html) explains groups.

### Following another switch

When a switch follows another switch, it takes on that switch's states. It has its own colors and steps for them. Tick **Mirror** to make it a full copy of the other switch instead. [Footswitches](footswitches.html) explains mirroring.

A switch whose states others follow lists them under **Followed by** in its panel.
