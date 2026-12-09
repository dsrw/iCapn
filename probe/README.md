# iCap'n pin-probe (read-only GPIO discovery)

Standalone firmware for the joint hardware session: flash it, open the USB
serial port, then press each footswitch, turn the encoder and move the pedals.
The log tells you which **GPIO** each control is wired to, so the ASSUMED pin
map in `../src/icaptain/boards.nim` (STD10) can be replaced with facts.

**Safety:** every scanned GPIO is configured as an **INPUT with a pull-up**. No
pin is ever driven as an output, so a mis-wired pin can't be contended. The
firmware never resets the MCU.

## Build

```sh
source /Volumes/Data/scott/opt/picoenv.sh
cd probe
./build_pico.sh          # -> csource/build/probe.uf2
```

## Use (flashing done by the user — see ../PICO_BUILD.md)

1. Flash `csource/build/probe.uf2`.
2. Open the CDC serial port (`/dev/cu.usbmodem*`, any baud) — e.g.
   `screen /dev/cu.usbmodem* 115200` or `../scratchpad/read_serial.py`.
3. You'll see a banner, then a baseline dump of GP0–GP22 (idle HIGH) and the
   three ADC inputs, then live lines:
   - `GPIO  7 -> LOW` / `GPIO  7 -> HIGH` — a digital pin changed (a switch, the
     encoder A/B, the encoder push).
   - `ADC0 (GP26) = 1850` — an analog reading (expression pedal / battery),
     printed every ~0.5 s and whenever it jumps.

## What it scans

- **Digital:** GP0–GP22 (skips GP23/24/25 = Pico internal, and the ADC pins).
- **ADC:** GP26=ADC0, GP27=ADC1, GP28=ADC2.

Map each printed GPIO to the control you actuated and feed the result back into
`STD10` in `boards.nim` (switches, `leds.pin`, encoder a/b/push, expression,
battery). GP29/ADC3 (VSYS battery sense) is not scanned here because it's an
internal Pico divider, not a user pin.
