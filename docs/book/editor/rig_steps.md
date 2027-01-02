# Rig steps and timers

Most steps belong to a control: a footswitch press, a pad, an expression pedal. Rig steps belong to the rig itself. They run when something happens to the pedal as a whole: it powers on, it hears a MIDI message, the power is plugged in, or a timer runs out.

You'll find them in **Cap'n**, the rig's own panel. To open it, click the body of the pedal in the drawing, anywhere around the footswitches.

![Cap'n, the rig's own panel, with a step that runs at power-on.](../images/editor/rigsteps-capn.png)

Cap'n has these sections:

- **Screen →** opens the screen's panel. See [The screen](screen.html).
- **Rig steps** holds the steps on this page.
- **Its parts** lists the values the pedal keeps, described at the end of this page.

Each list of rig steps works like any other list of steps. Click **+ Add a step**, then pick what the step does. See [Steps](steps.html) for every kind of step.

## On startup

These steps run once, when the pedal powers on. They don't run when you switch rigs, or when the editor sends the pedal a change.

Use them to wake up your gear, or to put a looper or modeler into a known state. The example below sends Program Change 0 on channel 1 at every power-on.

![On startup: a Program Change at power-on.](../images/editor/rigsteps-startup.png)

## On any input

These steps run every time you use a footswitch, the encoder, an expression pedal or a pad the rig plays.

![On any input: brighten the pedal and restart the screensaver's timer.](../images/editor/rigsteps-input.png)

They're useful for a screensaver. The example above is one half of it: any input sets the pedal's brightness back to 100% and starts the Screensaver timer again. The timer, further down, dims the pedal when two minutes go by with no input.

## On power change

These steps run when the pedal's power is plugged in or unplugged. They're for a pedal with a battery.

To tell which happened, use an **If…** step with **Something is…**, the Pedal, and **On power**. It is on while the pedal runs on USB power, and off while it runs on its battery.

![On power change: full brightness on USB power, 40% on the battery.](../images/editor/rigsteps-power.png)

These steps don't run at power-on. The pedal starts up knowing whether it's on power.

## On MIDI in

These steps run when the pedal hears a note, a CC or a Program Change. Click **+ On MIDI in** to add one. You can add as many as you like, one for each message you want to react to.

![On MIDI in: a Program Change on channel 16 applies the Verse group.](../images/editor/rigsteps-midi.png)

Each one has three settings:

**Hears:** **Note**, **CC** or **Program Change**.

**Note**, **CC** or **Program:** **Any**, or **Set…** to react to one number only. A note's number shows its name, such as C4 for 60.

**Channel:** **Any**, or **Set…** to listen on one channel only.

Steps here can use the message that came in. Where a step takes a value, choose **Heard** and pick **The note (or CC) heard**, **The velocity (or value) heard** or **The channel heard**. For example, a CC heard can set a knob to the CC's value.

**✕** removes the MIDI in and its steps.

A message a controller's pad or knob sends is that control's. It doesn't reach On MIDI in.

## Timers

A timer waits, then runs its steps once. Click **+ Timer** to add one.

![The Screensaver timer dims the pedal to 10% after 120 seconds.](../images/editor/rigsteps-timers.png)

Each timer has a name and a time, such as "Screensaver after 120 s". Type the time in seconds. It can be as short as 0.01 seconds.

A timer does nothing until a **Start a timer** step starts it. When the time is up, the timer runs its steps. Starting a timer that is already running starts it over from the beginning. **Stop a timer** stops it before it runs.

A timer that starts itself again in its own steps repeats, like a clock. Use this to blink LEDs in a pattern or to send a message at a steady rate.

A new MIDI in and a new timer look like this:

![A new On MIDI in and a new timer, before anything is set.](../images/editor/rigsteps-new.png)

**✕** beside a timer deletes it. Steps that started or stopped it are left with nothing picked.

## Its parts

The rest of Cap'n lists the rig's own values, which steps can read and set.

![Its parts: the pedal's built-in values, controls with states, and variables.](../images/editor/rigsteps-parts.png)

**Built in:** The pedal's own values, such as the page it's on, its brightness, the tuner and the tempo. Steps can change the ones that aren't marked "Only read". On a pedal with a battery, the battery's charge and whether it's on power are here too.

**Controls with states:** The states each switch steps through. Edit them on the switch itself. See [States](states.html).

**Variables:** Values the rig remembers that send nothing: an on/off, a list or a number. Use them to keep track of a mode, or to count presses. See [Gear](gear.html) for how their parts work.

**Used by** lists every control and rig step that uses these values.
