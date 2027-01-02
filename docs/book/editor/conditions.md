# Conditions

An If… step runs some steps only when a condition is true. For example, a switch can pick the lead channel when the drive is on, and the clean channel when it is off. A condition can test your gear, the pedal's variables, a group, or how long you held the switch.

## Adding an If… step

1. Click **+ Add a step**.
2. Pick **If…** in the new step's menu.
3. Choose what the condition checks, and pick what it tests.
4. Add the steps that run when it is true under **Then**.

![A new If… step: Something is… with Pick gear…, then Then and Otherwise, each with "Nothing." and + Add a step, and a + Else if button.](../images/editor/cond-new.png)

## Then, Else if and Otherwise

An If… step has up to three parts.

**Then:** The steps that run when the condition is true.

**Else if:** Another condition, with its own steps. It is checked only when the conditions above it are false. Click **+ Else if** to add one, and its **✕** to remove it. You can add as many as you need.

**Otherwise:** The steps that run when none of the conditions are true. Leave it empty to do nothing in that case.

The pedal checks the conditions from the top down. It runs the steps of the first one that is true, and then goes on after the If… step.

![An If… step. If Drive is on, then Turn on Boost. Else if Amp is Lead, then Pick Amp's Crunch. Else if Delay's Mix is at least 64, then Set Delay's Mix to 40. Otherwise, Apply group Verse.](../images/editor/cond-if.png)

You can put an If… step inside another If… step's steps. The editor allows two levels of If… steps.

## What a condition can check

The condition's first menu chooses what it checks.

### Something is…

**Something is…** tests the value of a part. Click the outlined button and pick the gear on the left. If the gear has several parts, pick the one to test in the next menu. What you can test depends on the kind of part.

| Part | What you can test |
| --- | --- |
| A toggle | **is on** or **is off**. |
| A list | **is** one of its options. |
| A knob or number | **is at least** or **is below** a number. |
| A pad | **is lit**, **is dark**, **is** a named color, or **has color number…**. |

To test one of the pedal's own values, click the pedal's body, around the switches, when the banner asks you to pick. The pedal's values include its variables and the state of each switch with states. They also include built-in values such as Page, Tempo and Brightness, and Battery on a pedal with a battery.

For example, a switch with the states Clear, Orange and Blue is a Pedal list variable. A condition can then check whether that switch is on Orange.

### The rig matches a group

**The rig matches a group** is true while every part in the group has the value the group gives it. Pick the group on the left. This choice appears when the rig has groups.

![An If… step. If the rig matches the group Orange on, then Apply group Orange off. Otherwise, Apply group Orange on.](../images/editor/cond-group.png)

This example makes a switch flip a group. If the group is already set, the switch clears it by applying its opposite group. Otherwise, the switch applies the group.

### It's been held at least

**It's been held at least** is true when the switch has been held down for at least a given time. It is offered only in a footswitch's own steps.

**The hold time:** Uses the rig's hold time, set in [Settings](settings.html).

**Its own:** Uses a time in seconds that you type.

This condition is most useful under **On release**. There, it tells a short press from a long one when you let go.

![An On release box with an If… step. If it's been held at least the hold time (1 s), then Trigger DAW's Next marker. Otherwise, nothing.](../images/editor/cond-held.png)

## Conditions for LEDs

An LED can use conditions too. With **Lights when** set to **If…**, each condition gives the LED its own color. [LEDs](leds.html) explains this.

## An example to explore

The **Loop modes** example rig uses If… and Else if throughout. Open it from **Examples** in the rig menu, then click its switches to see how their steps are built.
