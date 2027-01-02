# LEDs

Each footswitch has an LED. Its color tells you what the switch does, and its brightness tells you whether it is on. A lit switch shows its color at full brightness. A switch that is off shows the same color, dimmed, so that you can still see what it is.

You set up a switch's LED in the **LED** section of its panel.

![The LED section. "The LED is lit while Drive is on." Then Lights when, Color, On brightness, Dim level with Another color chosen, Blink with tempo, and No LED.](../images/editor/leds-led.png)

When you give a switch its first step, the editor gives it an LED that follows that step. A switch that turns Drive on and off lights while Drive is on. The line at the top of the section says when the LED lights, for example "The LED is lit while Drive is on."

## Lights when

**Lights when** chooses what the LED follows. The choices depend on the switch's steps.

**While … is on:** The LED lights while the thing the first step acts on is on. The menu names it, for example "While Chorus is on".

**While … is off:** The LED lights while that thing is off. Use this for a switch that mutes or bypasses.

**Following its first step:** The LED follows whatever the switch's first step sets. This choice appears instead of the two above when the first step sets something other than a toggle.

**While pressed:** The LED lights only while you hold the switch down.

**Always:** The LED is always lit.

**If…:** Each condition gives the LED its own color. Colors from conditions, below, explains it.

![Lights when set to Always. "The LED is always lit." Only Color and On brightness are shown, with no Dim level.](../images/editor/leds-always.png)

A switch with states doesn't have Lights when. Its LED shows each state's color instead. Click a state's color dot to change it. [States](states.html) explains this.

## Color and brightness

**Color:** The LED's color, from the rig's palette.

**On brightness:** How bright the LED is when lit, as a percentage.

**Dim level:** How the LED looks while the switch is off. The dot beside the label shows the result.

**The rig's:** The LED shows its color at the rig's dim level, which is shown in brackets. This is 10% unless you change it in Settings.

**Another color:** The LED uses a color and brightness of its own while off. It can be the same color at another brightness, or a different color. Set the brightness to 0% to turn the LED off while the switch is off.

![Dim level set to The rig's (10%), with the dot showing the purple color dimmed.](../images/editor/leds-rig-dim.png)

Low brightnesses stay visibly colored on the pedal. Only 0% turns an LED fully off.

## Blink with tempo

Tick **Blink with tempo** to flash the LED on each beat of the rig's tempo while the switch is lit. You can then see the tempo at a glance. A switch with a Tap tempo step blinks with the tempo unless you turn this off.

![Lights when set to Always, with a yellow color and Blink with tempo ticked.](../images/editor/leds-blink.png)

## No LED

Click **No LED** to keep the switch's LED dark. The section then says "It has no LED color, so it stays dark. Pick a color to light it." Pick a color to light the LED again.

![The LED section after No LED: "It has no LED color, so it stays dark. Pick a color to light it." The colors and Dim level are still shown.](../images/editor/leds-none.png)

## Colors from conditions

With **Lights when** set to **If…**, the LED's color depends on conditions. Each condition has its own color and brightness.

1. Set **Lights when** to **If…**.
2. Under **If**, set up the first condition and pick its color.
3. Click **+ Else if** to add another condition with another color.
4. Under **Otherwise**, pick how the LED looks when no condition is true.

![An LED set to If…. If Loop mode is Orange, the LED is orange. Else if Loop mode is Blue, it is blue. Otherwise, it is dark.](../images/editor/leds-if.png)

The conditions are checked from the top down, and the first one that is true sets the color. **Otherwise** can use the rig's dim level, or another color and brightness. [Conditions](conditions.html) explains what a condition can test.

### Depending on an option

Some switches in the examples, or in rigs opened from a file, light **Depending on…** a list. Each of the list's options has its own color.

![Lights when set to Depending on…, on Delay. Digital is blue, Tape is orange and Analog is green.](../images/editor/leds-by-option.png)

Choose **If…** in Lights when to turn such an LED into conditions that you can change freely.

## The rig's LED settings

Click **⚙ Settings** beside Cap'n to open the rig's settings. Its **LEDs** section sets the dim level and the palette for the whole rig. [Settings](settings.html) covers the other settings.

![The LEDs settings: Dim level 10%, then the Palette with eight numbered colors, each in use, and + Color and Remove color 8.](../images/editor/leds-settings.png)

**Dim level:** How bright an LED is while its switch is off, so that you can still see its color. 0% turns the LEDs off. Each switch can set its own level.

**Palette:** The colors the LEDs use, by number. Click a color's box to change the color. The palette holds colors only. Each LED sets its own brightness.

**+ Color:** Adds a color at the end of the palette.

**Remove color:** Removes the last color. A color can't be removed while a switch uses it. The hint under the palette says which switches use it.

**Back to the default:** Puts the palette back to the standard colors. This button appears once you change the palette.

## LEDs from steps

Two steps change an LED directly, whatever its settings say. **Set an LED** sets a switch's LED to a color and brightness. **Clear LEDs** gives LEDs back to their own settings. [Steps](steps.html) describes them.
