# Groups

A group is a snapshot of your rig. It lists some of your gear's parts and the value each one should have. Applying the group sets all of them at once. You can use groups for song sections like Verse and Chorus, for "all effects off", or for a set of effects you switch between.

Groups sit in their own section at the top of the left side, as round buttons. A rig starts with no groups. Click **+ Group** in the top bar to make the first one.

![The Groups section above the gear. Verse is lit because the rig matches it.](../images/editor/groups-play.png)

The dot on a group's button lights while the rig matches that group. In the picture above, the Verse group has just been applied. Its dot is lit, Chorus and Reverb are on, the amp is on its Clean channel and the keys are on the Pad sound.

## What a group sets

Click a group to open its panel. The **Sets** list shows each piece of gear in the group and what the group sets it to.

![The Verse group's panel: what it sets for each piece of gear.](../images/editor/groups-panel.png)

Each part has its own control:

| Part | What you can set |
|------|------------------|
| A toggle, such as an effect's on and off | **On**, **Off** or **Unchanged** |
| A list, such as an amp's channels | One of its options, or **Unchanged** |
| A knob | A number in the knob's range, or **Unchanged** |
| An action, such as a looper's Record | One action to trigger, or **No action** |

**Unchanged** means the group leaves that part as it is. Anything that isn't in the list stays as it is too.

![The ⓘ beside Sets.](../images/editor/groups-sets-info.png)

When a group is applied, the pedal sends every value the group lists, even the ones it thinks are already set. This brings your gear back in line if someone touched a knob on it, or if it missed a message.

## Making a group

1. Click **+ Group** in the top bar. A new group called "Group" appears, and its panel opens.
2. Type a name for it in the panel.
3. The editor is now choosing gear for the group. A banner across the top says "Click gear to add it to Group or take it out."
4. Click each piece of gear you want in the group. The gear you add is marked on the left, and it appears in the panel with its current values.
5. Click a footswitch on the drawing to add the switch itself. This works for a switch that has an on and off state, such as one that follows an effect.
6. Click **Done** in the banner or in the panel.

![A new group's panel, before any gear is in it.](../images/editor/groups-new.png)

![Choosing gear for a new group. Drive, Delay and Footswitch 3 are in it.](../images/editor/groups-choose.png)

Then set each part to the value you want. To change which gear is in the group later, click **Choose gear…** in the group's panel.

Footswitches in a group are listed under **Pedal**. Each one has **On** and **Off**, and **Remove** takes it out of the group. A switch with more than two states shows a button for each state instead.

![Drive, Delay and Footswitch 3 (CHO) in a group.](../images/editor/groups-members.png)

While you choose gear for a group, the pedal's screen in the drawing shows the tuner. Click the screen to add the Pedal's tuner to the group, so that applying the group opens or closes the tuner.

## Applying a group

A group does nothing until something applies it. There are several ways:

- **A footswitch.** Give a switch an **Apply group** step. The editor then shows the switch as following the group. It lights while the rig matches the group.
- **Any step.** **Apply group** is a step like any other, so a timer, an expression pedal, a pad or an If… step can apply a group too. See [Steps](steps.html).
- **A switch with states.** Each state of a switch can apply its own group. A switch that steps through Verse, Bridge and Solo is a common example. See [States](states.html).
- **Play in the editor.** In Play, a click on a group's button applies it on the pedal, exactly as a step would.

![Footswitch 6 follows the Verse group.](../images/editor/groups-switch.png)

Two more steps work with groups:

**Clear group:** Turns off the toggles the group turns on, and leaves everything else as it is. Use it to undo a group of effects with one press.

**Store in group:** Saves what the group's parts are set to right now into the group, without sending anything. The next time the group is applied, it sets those stored values. This lets you save a sound you dialed in on the pedal as you play.

When a rig has a Store in group step for a group, the group's panel says so. The values in the panel are where the group starts, and the stored values replace them on the pedal.

The condition **The rig matches a group** lets an If… step or an LED check whether the rig is as a group sets it. See [Conditions](conditions.html).

## Radio group

Turn on **Radio group** to make the group's members work like the buttons on an old car radio. Turning one member on turns the others off.

![A radio group with two footswitches, Drive and Boost.](../images/editor/groups-radio.png)

To make a radio group of footswitches:

1. Make a group and click the footswitches into it, as above.
2. Set one of them to **On** and the others to **Off**. This is what applying the group does.
3. Turn on **Radio group**.

From then on, pressing one of those switches turns the others off first. Only one of them is ever on, so your gear never gets two drives on at once. A footswitch's panel shows the radio group it's in, under **Radio group**, with a link to the group.

A radio group should set at most one member to On. If it sets two, only the last one stays on, and the ⚠ list in the top bar says so.

A footswitch with states of its own can be in a radio group if it has exactly two states, one lit and one unlit. Its lit state counts as on, and its unlit state as off. The switch's panel explains why when a switch can't be in one.

The pedal's own Groups menu has room for eight radio groups. If your rig has more, the panel says so, and you can change the extra ones only in the editor.

## Show in status

Turn on **Show in status** to show the group's name on the pedal's status line while the rig matches the group. This is handy for song sections: the screen says "Verse" while you're in the verse.

![Show in status, with its ⓘ open.](../images/editor/groups-show.png)

The status line is part of the pedal's home screen. To choose when it shows, see [The screen](screen.html).

## Order, and deleting a group

**Used by** lists every switch, step and condition that uses the group. Each one is a link.

**Earlier** and **Later** move the group in the list on the left. You can also drag the group's button there.

**Delete** removes the group. Steps that applied it are left with nothing picked. Undo brings the group back.

## Groups on the pedal

The pedal shows the rig's groups in its Setup menu, where you can rename them and change which footswitches a radio group has. A group renamed on the pedal takes the new name in the editor too. See [Groups](../pedal/groups.html) in the pedal's chapter.
