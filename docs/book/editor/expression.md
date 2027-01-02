# Expression pedals and the encoder

The STD10 has two jacks for expression pedals and a push encoder beside its screen. This page covers setting up both in the editor. For using them on the pedal itself, see [Expression pedals](../pedal/expression.html) and [The encoder](../pedal/encoder.html) in the pedal's chapter.

## Expression pedals on the drawing

Each jack is a slider under the pedal's drawing. Its name says which knob it turns, and the number beside it is the value it sends.

![The two expression pedals on the drawing. EXP 1 turns the amp's volume and is most of the way down.](../images/editor/exp-drawing.png)

The sliders always play, in Select and in Play. Drag one to rock the pedal and hear what it does. Click the name of a slider, such as "EXP 1 · Amp Volume", to open its panel.

## An expression pedal's panel

![Expression pedal 1's panel.](../images/editor/exp-panel.png)

At the top you pick what the jack is:

**Continuous:** An ordinary expression pedal. Rocking it turns one or more knobs on your gear.

**Switch:** The jack acts as a footswitch. Toe down presses it. Use this for a pedal with a toe switch, or a footswitch plugged into the jack.

**Mirror:** The jack copies another control. Rocking it or pressing it moves that control instead, such as a footswitch, a pad, a controller's knob or the other expression pedal. See [Controllers](controllers.html) for how mirroring works.

### The knobs it turns

Under **Moving it turns**, each row is a knob on your gear.

1. Click **+ Add a knob**. A banner asks you to pick gear with a knob.
2. Click a piece of gear on the left. Its first knob is added.
3. To turn a different knob on that gear, pick it from the menu in the row.

One expression pedal can turn several knobs at once, such as a delay's mix and a reverb's mix together. Each knob moves through its own range from heel to toe. **✕** removes a knob. The first knob is the one the drawing and the pedal's screen name.

### Range

**The knob's:** From heel to toe, each knob moves through its whole range, usually 0 to 127.

**Its own:** You set the value at the heel and the value at the toe. Use this to keep a volume pedal from going all the way off, or a wah from going too far.

![Its own range: the heel and toe values.](../images/editor/exp-range.png)

### Curve

**Curve** sets how the knob follows the pedal.

![The Curve setting, with its ⓘ open.](../images/editor/exp-curve.png)

**Linear:** The knob moves evenly from heel to toe.

**Logarithmic:** Most of the change comes early, leaving fine control near the toe. Halfway down, the knob is at three quarters.

**Exponential:** Fine control near the heel, and most of the change near the toe. Halfway down, the knob is at one quarter.

### Calibration

Many expression pedals don't reach the very ends of their travel. Calibration measures how far yours actually moves, so heel down sends the lowest value and toe down the highest.

1. Connect the pedal, with the expression pedal plugged in. Without a pedal, you can try this on the simulator.
2. Open the expression pedal's panel and click **Calibrate…**.
3. Rock the expression pedal slowly from heel all the way to toe. On the simulator, drag the slider instead. The panel shows where it is now, and the lowest and highest points it has reached.
4. Click **Save**.

![Calibrating: the pedal has been rocked from 11% to 92% of its travel.](../images/editor/exp-calibrate.png)

The calibration is saved on the iCap'n, not in the rig, because it belongs to the expression pedal that's plugged in. Every rig you load uses it. **Reset to full range** removes it. You can also calibrate from the pedal's own Setup menu.

### An expression pedal as a switch

With **Switch** chosen, the panel looks like a footswitch's. It has a **State**, **On press** steps and the other events. Toe down is a press, and heel back lets go.

![Expression pedal 2 set up as a switch.](../images/editor/exp-switch.png)

See [Footswitches](footswitches.html), [States](states.html) and [Steps](steps.html) for what you can set there.

Expression pedals work the same on every page. They have no Global setting.

## The encoder

The encoder is the knob beside the screen. You can turn it, press it and hold it. Click it on the drawing to open its panel.

![The encoder's panel.](../images/editor/exp-encoder.png)

On the drawing, scrolling over the encoder turns it, in Select and in Play. In Play you can also drag it up or down, click it to press it, and hold it down.

### Turning it

Pick what turning the encoder does:

![The choices under Turning it.](../images/editor/exp-encoder-turning.png)

**Turns a gear knob:** Each click turns a knob on your gear. Pick the gear and the knob under **Turns**.

**Scrolls the log:** Turning it scrolls the MIDI log on the pedal's screen. This is what the encoder does when nothing else is set up.

**Sets the brightness:** Turning it sets the brightness of the pedal's LEDs and screen.

**Changes the page:** Turning it goes to the next or previous page. This choice appears once the rig has more than one page.

**Mirror:** The encoder copies a controller's knob, fader or encoder, or an expression pedal.

When the encoder turns a gear knob, choose how it sends the value:

**Absolute:** The pedal keeps the knob's value and sends it after each click. Use this for most gear. You can also give the encoder its own **Range** and the knob's **Initial value**, its value at power-on. The initial value belongs to the knob, so changing it here changes it in the gear's panel too.

**Relative:** Each click sends "up" (1) or "down" (127), and the gear keeps the value itself. Use this for gear that expects an endless encoder.

### Pressing it

**Pressing it** works like a footswitch. The encoder can have a **State** and **On press** steps, such as Tap tempo on a delay.

![Pressing the encoder triggers the delay's tap tempo.](../images/editor/exp-encoder-pressing.png)

Holding the encoder always opens the pedal's Setup menu, so a hold can't have steps of its own.

### Global

When the rig has more than one page, the encoder has a **Global** setting.

![The encoder's Global setting, with its ⓘ open.](../images/editor/exp-encoder-global.png)

**Global on:** The encoder does the same thing on every page.

**Global off:** Each page has its own encoder setup. A page with nothing set up shows "Nothing is set up on this page."

Scrolling the log, setting the brightness and changing the page are the pedal's own jobs. They always work on every page, so Global can't be turned off for them.
