# Steps

A step is one thing the pedal does, such as turning on a delay or moving to the next page. A switch's steps run in order, top to bottom, when you press it. States, holds, double taps, a gear's toggles and options, and the rig itself have lists of steps too. They all work the same way.

![On press with three steps: Turn on Drive, Turn off Boost and Toggle Chorus, then + Add a step.](../images/editor/sw-on-press.png)

## Working with steps

**Adding a step:** Click **+ Add a step** under a list. A new step starts as a Toggle. In a state or an option's When chosen, it starts as Turn on.

**Changing its kind:** Pick another kind in the step's first menu. The step keeps what it acts on when the new kind can use it.

**Picking what it acts on:** Click the outlined button beside the kind, such as **Pick gear…**. A banner then asks you to pick it on the left. [A tour](tour.html) explains picking.

**Removing a step:** Click the **✕** at the end of the step.

**Moving a step:** Drag the step by its grip, the ⠿ at its left. You can also click the grip and choose **Move up** or **Move down**.

![The grip of the second step clicked, with a menu offering Move up and Move down.](../images/editor/steps-grip.png)

An empty list says "It does nothing yet."

## The kinds of step

The step menu lists every kind. Some kinds appear only when the rig has what they need. The page steps need two or more pages, and the group steps need a group.

| Step | What it does |
| --- | --- |
| Turn on, Turn off, Toggle | Turns a toggle on or off, or switches it. |
| Pick an option, Next option, Previous option | Chooses an option in a list. |
| Go to page, Next page, Previous page | Moves the pedal to another page. |
| Set a knob or number | Sets a knob or a Pedal number. |
| Sweep a knob | Moves a knob smoothly over a time. |
| Apply group, Clear group, Store in group | Sets, clears or stores a group. |
| Trigger | Sends a gear's action. |
| Press a pad | Presses a controller's pad. |
| Send MIDI | Sends MIDI messages that you type in. |
| Tap tempo | Sets the rig's tempo from your taps. |
| Start / Stop / Continue | Sends MIDI Start, Stop or Continue. |
| Set an LED, Clear LEDs | Changes a switch's LED directly. |
| Start a timer, Stop a timer | Starts or stops one of the rig's timers. |
| If… | Runs steps only when a condition is true. |

## Turning things on and off

### Turn on

Turns a toggle on. Pick the gear, and the toggle if the gear has several. A toggle that is already on stays on.

![A Turn on step for Drive.](../images/editor/steps-turn-on.png)

### Turn off

Turns a toggle off.

![A Turn off step for Boost.](../images/editor/steps-turn-off.png)

### Toggle

Turns a toggle on if it is off, and off if it is on.

![A Toggle step for Chorus.](../images/editor/steps-toggle.png)

These three steps also work on Pedal on/off variables. [Gear](gear.html) explains variables.

## Choosing options

### Pick an option

Chooses one option in a list. Pick the gear, then the option in the last menu.

![A Pick an option step for Amp, set to Lead.](../images/editor/steps-pick.png)

### Next option

Chooses the option after the current one. After the last option, it goes back to the first.

![A Next option step for Delay.](../images/editor/steps-next.png)

### Previous option

Chooses the option before the current one. Before the first option, it goes to the last.

![A Previous option step for Keys.](../images/editor/steps-prev.png)

These steps work on gear lists, on Pedal list variables, and on the states of a switch.

## Moving between pages

These steps appear when the rig has two or more pages. [Pages](pages.html) explains pages.

### Go to page

Moves the pedal to the page you pick.

![A Go to page step, set to Effects.](../images/editor/steps-go-to-page.png)

### Next page

Moves the pedal to the next page. After the last page, it goes back to the first.

![A Next page step.](../images/editor/steps-next-page.png)

### Previous page

Moves the pedal to the page before. Before the first page, it goes to the last.

![A Previous page step.](../images/editor/steps-prev-page.png)

## Knobs and numbers

### Set a knob or number

Sets a gear knob or a Pedal number. Pick the gear, then the knob. Under it, choose where the value comes from.

**A number:** Sets the knob to the number you type.

![Set a knob or number for Delay's Mix, set to A number, 100.](../images/editor/steps-set-number.png)

**Step by:** Adds the number to the knob's current value. Use a negative number to turn the knob down.

![Set a knob or number for Delay's Time, set to Step by 10.](../images/editor/steps-set-step.png)

**From a knob…:** Sets the knob from another knob, or from a Pedal number such as the brightness. Pick the other knob on the left. The **At** rows then say what this knob gets at each end of the other knob's range. Values in between are spread evenly.

![Set a knob or number for Reverb's Mix, from Amp's Volume. At 0 gives 0, and At 127 gives 127.](../images/editor/steps-set-from-knob.png)

### Sweep a knob

Moves a knob smoothly from its current value to a new value over the time you give. With **and back** ticked, the knob then returns over the same time. Use it for a wah or a volume swell without rocking a pedal.

![A Sweep a knob step for Amp's Volume, to 127 over 1500 ms, and back.](../images/editor/steps-sweep.png)

The pedal sends the knob's CC as the value changes, at most every 10 ms. Moving an expression pedal that turns this knob stops the sweep where it is.

## Groups

These steps appear when the rig has a group. [Groups](groups.html) explains groups.

Each group step can act on a group you pick, or on **From a list…**. From a list uses the group that a list's current option names, such as a switch's states that name groups. [States](states.html) explains states that name groups.

### Apply group

Sets every part in the group to the value the group gives it.

![An Apply group step for Verse.](../images/editor/steps-apply.png)

### Clear group

Turns off the toggles that the group turns on. Lists stay as they are.

![A Clear group step for Bridge.](../images/editor/steps-clear.png)

### Store in group

Keeps the current values of the group's parts in the group. The next Apply group then sets those values. The pedal keeps what you store, so you can save a sound while you play.

![A Store in group step for Solo.](../images/editor/steps-store.png)

For example, a hold on a switch can store a group, and a tap can apply it.

## Sending MIDI

### Trigger

Sends one of a gear's actions, such as Play on a DAW or tap tempo on a delay. Pick the gear, then the action.

![A Trigger step for DAW's Play.](../images/editor/steps-trigger.png)

If the action is Momentary, it sends again when you let go of the switch. [Gear](gear.html) explains actions.

### Press a pad

Presses a pad on a controller, such as a pad in Loopy Pro. It sends Note on while the switch is held and Note off when you let go. Pick the controller, then the pad.

![A Press a pad step for Pads, pad A1.](../images/editor/steps-press.png)

A switch whose first step presses a pad lights in the color the computer gives that pad. [Controllers](controllers.html) explains pads.

### Send MIDI

Sends MIDI messages that you set up in the step. Pick the channel, then add messages with **+ Message**. Each message is a CC, a Program Change, a Note on or a Note off.

![A Send MIDI step on channel 2, with two messages: CC 64 with value 127, and Program Change 5.](../images/editor/steps-send.png)

In a gear's own steps, such as a toggle's When it turns on, the step sends on that gear's channel unless you pick another.

Click **⋯** beside the channel and choose **Make it an action…** to turn the messages into a named action of a gear. The step then becomes a Trigger step for that action.

![The ⋯ menu beside the channel, with Make it an action….](../images/editor/steps-send-more.png)

![The Make it an action dialog, with a name, the gear to put it on, and Cancel and Make it an action buttons.](../images/editor/steps-make-action.png)

An action is easier to reuse than a Send MIDI step. Other switches can trigger it by name, and MIDI Teach can send it.

## Tempo

### Tap tempo

Sets the rig's tempo from the time between your presses, averaged over the last four. A pause of 2 seconds starts the count again.

![A Tap tempo step.](../images/editor/steps-tap-tempo.png)

While a MIDI clock is coming in, the clock sets the tempo instead. A switch with this step blinks with the tempo. To tap a delay's or looper's tempo too, add that gear's own tap step next to this one. [Tempo](../pedal/tempo.html) explains the rig's tempo.

### Start / Stop / Continue

Sends MIDI Start, Stop or Continue on every port. These messages start, stop or resume a drum machine, looper or DAW that follows MIDI clock.

![A Start / Stop / Continue step, set to Start.](../images/editor/steps-transport.png)

**Start:** Plays from the beginning.

**Stop:** Stops.

**Continue:** Picks up where it stopped.

These messages have no channel. The pedal never sends them on its own.

## LEDs

A switch's LED normally follows its own settings. These steps change an LED directly. [LEDs](leds.html) explains a switch's own LED settings.

### Set an LED

Sets one switch's LED to a color and brightness. The LED stays that way until a Clear LEDs step runs or the pedal restarts.

![Set an LED for Footswitch 3, a teal color, at 60% brightness.](../images/editor/steps-set-led.png)

**Switch:** The switch whose LED changes. Pick it in the drawing, or choose **From a knob…** to pick the switch by a knob's or number's value.

**Color:** A color from the palette, **Off**, or **From a knob…**, which picks the palette color by a value.

**Brightness:** A percentage, or **From a knob…**.

### Clear LEDs

Gives LEDs back to their switches' own settings, after a Set an LED step.

![A Clear LEDs step, set to All of them.](../images/editor/steps-clear-leds.png)

**All of them:** Clears every LED.

**One…:** Clears one switch's LED. Pick it in the drawing.

**From a knob…:** Clears the LED of the switch a value picks.

## Timers

A timer runs its own steps after a time. You set up timers and their steps in the Cap'n panel. [Rig steps and timers](rig_steps.html) explains them.

### Start a timer

Starts a timer. If the timer is already running, it starts again from the beginning. Pick the timer in the menu. The menu also has **+ New timer**, which makes a new timer for you to set up in the Cap'n panel.

![A Start a timer step for Fade (2 s).](../images/editor/steps-start-timer.png)

### Stop a timer

Stops a timer before its time is up, so that its steps don't run.

![A Stop a timer step for Fade (2 s).](../images/editor/steps-stop-timer.png)

## If…

An If… step runs some steps only when a condition is true, and other steps when it is not. [Conditions](conditions.html) explains it.
