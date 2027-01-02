# Expression pedals

The STD10 has two expression jacks, EXP 1 and EXP 2. Plug an expression pedal into either one.

## What a pedal does

The rig decides what each expression pedal does. Most often it moves a knob on your gear, such as a volume, a wah or a delay's mix. As you rock the pedal from heel to toe, the pedal sends the knob's value from its lowest to its highest.

Whenever a pedal moves a knob, the knob shows on the screen for two seconds, with its name, its value and a bar. The switches keep working meanwhile.

<img class="screen" src="../images/pedal/knob-popup.png" alt="The expression pedal halfway: Amp Volume 64, with the bar half full.">

While you edit a switch's knobs from the footswitches, moving a pedal sets the knob you're editing instead. The knob jumps to the pedal's position only once you actually move the pedal, so a pedal resting somewhere doesn't change anything by itself. When you finish editing, the pedal goes back to its own job the next time you move it.

## A pedal's settings on the pedal

To see or change a pedal's settings:

1. Hold the encoder to open Setup, then open **Rig**, then **Controls**.
2. Move the expression pedal. Its settings open, titled "Expression pedal 1" or "Expression pedal 2".

<img class="screens" src="../images/pedal/controls.png" alt="The Controls screen, waiting: Press a switch, move a pedal, or press the encoder to set it up."><img class="screens" src="../images/pedal/exp-settings.png" alt="Expression pedal 1's settings: Mode continuous, Channel 1, CC 7, Heel 0, Toe 127, Curve linear, Calibrate.">

| Setting | What it does |
|---|---|
| Mode | **continuous** sends a value all along the sweep. **momentary** and **toggle** treat the pedal as a switch. **disabled** sends nothing. |
| Channel, CC | The Control Change the pedal sends, and its channel. |
| Heel, Toe | The values it sends at the heel and at the toe. Set Heel higher than Toe to turn the pedal around. |
| Curve | **linear** moves evenly along the sweep. **logarithmic** and **exponential** change faster at one end than the other, which can suit a volume pedal. |
| Calibrate | Teaches the pedal your expression pedal's sweep. See below. |

A pedal set up in the editor shows "Set up in the editor" instead of these settings, but it still has Calibrate.

## Calibrating

Every expression pedal sweeps a slightly different range. Calibrating teaches the pedal where your expression pedal's heel and toe are, so the whole range of the knob is under your foot. Do it once for each expression pedal you plug in.

1. Open the pedal's settings as described above, then open **Calibrate**.
2. Rock the expression pedal slowly all the way back to the heel and all the way forward to the toe, once or twice.
3. Watch the screen. **Now** shows where the pedal is, and **Heel to toe** shows the lowest and highest points it has seen so far.
4. When the range looks right, highlight **Save** and press the encoder.

<img class="screens" src="../images/pedal/calibrate.png" alt="Calibrate EXP 1 as it opens: Rock it heel to toe, Now 70%, Heel to toe 70% to 70%, and only Cancel."><img class="screens" src="../images/pedal/calibrate-rocked.png" alt="After rocking the pedal: Heel to toe 4% to 95%, and Save is there to pick.">

**Save** appears only once the pedal has moved far enough to make a sensible range. **Cancel** leaves the old calibration as it was. **Reset to full range** appears when the pedal is already calibrated, and forgets the calibration.

The calibration belongs to the pedal, not the rig. It stays the same when you load another rig. The editor can calibrate a pedal too, while it's connected.
