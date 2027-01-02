# Playing

The home screen is what the pedal shows while you play. This page goes through it from top to bottom.

<img class="screen" src="../images/pedal/home.png" alt="The home screen of the rig Saturday gig. The title bar says Saturday gig, with a battery on the right. Below it are five labels: CLN, CRN, LEAD, DRV, TAP. In the middle is the MIDI log. Under the log it says Hold for setup. At the bottom are five more labels: DLY, REV, BST, 9, TUNE.">

## The title bar

The title bar shows the rig's name on the left. On the right are a few small signs:

- **The battery meter.** On battery power, it shows the charge in green, amber when it's getting low, and red when it's nearly empty. On USB power it shows gray, or a lightning bolt while the battery charges. You can hide it under Setup, Display.
- **The controllers' dot.** A rig that plays a controller beside the pedal, such as a MiniLab 3, shows a dot left of the battery. The dot is green while the controller answers the pedal, and gray while it doesn't. See [Controllers](controllers.html).
- **The USB mark.** In USB host mode, a USB symbol shows left of the battery. It's dim until a MIDI device is plugged in, and bright once one is. See [MIDI connections](connections.html).

<img class="screens" src="../images/pedal/battery.png" alt="The title bar on battery power: a green, full battery."><img class="screens" src="../images/pedal/controller-connected.png" alt="The Clovis Comet rig with a green dot left of the battery, and MiniLab 3 connected at the bottom.">

## The switch labels

The top row of labels belongs to footswitches 1 to 5, and the bottom row to switches 6 to 10. Each label sits right over or under its switch.

A label's box takes its switch's LED color. When the switch is on, the box is filled with its color at full strength. When it's off, the box is a darker shade of the same color. A switch with no label shows its number instead, such as the 9 in the picture above.

<img class="screens" src="../images/pedal/switch-off.png" alt="DRV off: its box is a dark yellow."><img class="screens" src="../images/pedal/switch-on.png" alt="DRV on: its box is bright yellow.">

A rig can turn the labels off. Then the log or the status takes the whole screen. The labels still appear while you edit knobs, because they show what each switch does then.

<img class="screen" src="../images/pedal/no-switches.png" alt="A home screen without switch labels: the MIDI log fills the space between the title bar and the hint.">

## The MIDI log

The middle of the screen is the MIDI log. It lists the messages the pedal sends and receives, newest at the bottom. Each line has three columns:

- **The message.** A right arrow marks a message the pedal sent, and a left arrow one it received. "CC20=127" is Control Change 20 with the value 127. A note shows its name and velocity, such as "A1=100".
- **The channel**, such as "ch1".
- **The time** since the pedal started, in minutes and seconds.

The log also notes a few events that aren't messages, such as a device plugged in while the pedal is in USB host mode.

Turn the encoder counterclockwise to scroll back through the log. While you're scrolled back, the line under the log says how many newer lines are below, such as "4 newer". New messages coming in don't move your place. Pressing a footswitch that sends something, or scrolling back down to the newest line, goes back to following the log.

<img class="screen" src="../images/pedal/log-scrolled.png" alt="The log scrolled back, with 4 newer and a down arrow in place of Hold for setup.">

A rig chooses which messages the log lists: the ones received, the ones sent, both, or none. With no log, the middle of the screen shows the rig's name in large letters.

<img class="screen" src="../images/pedal/no-log.png" alt="A home screen with no log: the rig's name, Saturday gig, in large gray letters between the rows of labels.">

## The status

The status shows, in large letters, what the rig is doing right now. It names the page the pedal is on, if the rig has pages. It also names the rig's groups that are in effect, if the editor set them to show.

A rig chooses when the status shows:

- **Always:** the status sits in a band above the log the whole time.
- **On change:** the status shows over the log for a moment when something changes, such as the page. This is the usual choice.
- **Off:** the status never shows.

<img class="screens" src="../images/pedal/status-page.png" alt="The status band shows Main, the page the pedal is on."><img class="screens" src="../images/pedal/status-groups.png" alt="The status band shows Verse, the group the rig is in.">

## Knobs on the screen

When something moves a knob on your gear, the knob shows on the screen for two seconds. You see its name, its value and a bar. It happens when you move an expression pedal, turn the encoder that moves a knob, turn a knob on a controller, or tap a tempo. The switch labels stay, and the switches keep working.

<img class="screen" src="../images/pedal/knob-popup.png" alt="An expression pedal moved: Amp Volume 64, with an orange bar half full.">

Holding a switch can also open its knobs for editing from the footswitches. See "Editing knobs from the footswitches" in [Footswitches](footswitches.html).

## The hint line

The line just above the bottom row of labels usually says **Hold for setup**. It's a reminder that holding the encoder opens the Setup menu. It changes to say other things for a moment:

- "4 newer" and a down arrow while you're scrolled back in the log.
- "MiniLab 3 connected" or "MiniLab 3 disconnected" when a controller comes or goes.
- "Advanced: connect the editor" in red when some of the rig's controls were set up in the editor and the pedal can't run them right now. Connect the editor and send the rig again.

## Messages over the screen

A few things show a message in a box over the home screen for a couple of seconds. Saving or loading a rig says "Rig saved" or "Rig loaded" with the rig's name. Starting in USB host mode says so, with the way back.

<img class="screen" src="../images/pedal/rig-saved.png" alt="A box over the home screen: Rig saved, Saturday gig.">

## While a menu is open

The footswitches play only from the home screen and the tuner. While the Setup menu is open, the switches don't send anything and their LEDs go dark. Hold the encoder until you're back home to play again.
