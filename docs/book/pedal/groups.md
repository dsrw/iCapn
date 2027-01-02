# Groups

Some switches should never be on together. A guitar amp has one channel at a time, so the Clean, Crunch and Lead switches should take turns. A radio group does that. Turning on one switch in the group turns the others off first.

## Playing a radio group

In this rig, switches 1, 2 and 3 are the amp's Clean, Crunch and Lead channels, in a group called Amp channel. Pressing CLN turns Clean on. Pressing CRN then turns Clean off and Crunch on. The pedal sends Clean's "off" message before Crunch's "on", so your gear never has two channels on at once.

<img class="screens" src="../images/pedal/group-first.png" alt="CLN on, lit purple, with CRN and LEAD dim."><img class="screens" src="../images/pedal/group-second.png" alt="After pressing CRN: CRN lit orange, CLN back to dim.">

A few more things are worth knowing:

- Pressing the switch that's on turns it off, and then none of the group is on.
- A group works across pages. A switch of the group on another page turns off too.
- Only Latching and Momentary switches can be in a group. A Momentary switch that its group turns off sends nothing more when you let go.
- If your gear reports that one of its parts is on, the pedal believes it, and doesn't turn the others off.

A rig can have up to eight groups. You make them in the editor, where they're called radio groups. See [Groups](../editor/groups.html) in the editor chapter.

## Groups in the Setup menu

Hold the encoder to open Setup, then open **Rig**, then **Groups**. The list shows each group that has a switch in it.

<img class="screens" src="../images/pedal/groups-list.png" alt="Groups: Amp channel."><img class="screens" src="../images/pedal/group-settings.png" alt="Amp channel opened: Name Amp channel, and Footswitches FS1, FS2, FS3.">

Open a group to see which footswitches are in it. **Name** opens the keyboard to rename it, up to 12 characters. The new name goes back to the editor.

A rig with no groups says "No groups yet. Give a switch a Group to add one."

## Putting a switch in a group

You can put a switch in a group, or take it out, on the pedal:

1. Open Setup, then **Rig**, then **Controls**, and press the switch.
2. Highlight **Group** and press the encoder.
3. Turn to pick a group, or "none", and press again.

<img class="screen" src="../images/pedal/switch-group.png" alt="Footswitch 1's settings, scrolled down to Group: Amp channel.">

Only switches the pedal runs by itself have this setting. A group the editor sets up with more going on, such as switches with their own steps, runs in the rig's program. It doesn't appear in the Groups menu.
