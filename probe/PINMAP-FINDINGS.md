# iCap'n STD10 pin-map — SOLVED (2026-12-08)

Full footswitch + encoder map resolved by on-device probing (clean-room; no OEM/MAX source consulted).

## Complete map
| Input | GPIO | Notes |
|-------|------|-------|
| Footswitch 1 | GP1 | digital, active-low (pull-up, pressed = low) |
| Footswitch 2 | **GP25** | special-function pin on a stock Pico (LED) — plain input here |
| Footswitch 3 | **GP24** | special-function pin on a stock Pico (VBUS sense) — plain input here |
| Footswitch 4 | **GP23** | special-function pin on a stock Pico (SMPS mode) — plain input here |
| Footswitch 5 | GP20 | digital |
| Footswitch 6 | GP9 | digital |
| Footswitch 7 | GP10 | digital |
| Footswitch 8 | GP11 | digital |
| Footswitch 9 | GP18 | digital |
| Footswitch 10 | GP19 | digital |
| Encoder button | GP0 | direct-to-ground; low when pressed |
| Encoder rotary A/B | GP2, GP3 | quadrature; rest state reads low |

All footswitches are **direct digital inputs, active-low** with internal pull-ups. There is **no
switch matrix** in the row×column sense and **no analog ladder**. GP6 & GP8 (earlier mis-read as
"columns") are a low-ish net that is NOT needed to read switches; `aprobe` drove them low only as a
cross-check. ADC0/GP26 (~2105) and ADC3/GP29 (~1228) are fixed sense dividers (battery/VSYS and/or
expression-input rest points — TBD); ADC1/GP27 & ADC2/GP28 float (unused).

## Why it took so long (the "7 of 10" mystery)
Every prior probe scanned GP0..GP22 and **excluded GP23/24/25** (sensibly — they're power/LED/VBUS
pins on a reference Pico). Switches 2, 3, 4 live on exactly those three pins, so they were invisible
to every run → a consistent 7/10. Extending the digital scan to GP25 found them in one shot. The
column/ADC-ladder detours were dead ends; the answer was "scan the special pins."

## How it was found
`probe/src/aprobe.nim` v2 — scans digital GP0..GP25 (+ ADC0..3 as a check), active-low with pull-ups,
GP6/GP8 driven low as anchors. Timestamped serial capture + encoder-bracketed press runs decoded each
press. Logs in scratchpad: matrix-press2.log (SW1,5–10 + encoder), aprobe-test2.log (SW2=GP25,
SW3=GP24, SW4=GP23).

## LEDs (WS2812) — FULLY MAPPED ✓
**LED data pin = GP7** (NOT the old assumed GP22). Found with `probe/src/lprobe.nim` (blink-count =
candidate position; the correct pin blinked 3× = position 3 = GP7).
**Chain mapped** with `probe/src/cmap.nim` (single-dot walk, pixel 0 = red marker):
- **3 NeoPixels per switch** in a triangle. 30 pixels total.
- Chain runs **SW1 → SW10 in order**; within each switch, chain sub-order = idx 0, 1, 2.
- ⇒ `pixel index = (switch-1)*3 + {0,1,2}` → `order = [0,3,6,…,27]`, `per_switch = 3`.
- **Physical triangle orientation flips ~180° between rows** (approx, user-observed):
  top row (SW1-5) idx 0/1/2 ≈ 10:00 / 2:00 / 6:00; bottom row (SW6-10) ≈ 8:00 / 12:00 / 4:00.
  Only matters for positional/directional effects — normal per-switch coloring is unaffected.
- Full control confirmed available (per-pixel 24-bit GRB color; brightness via software value scaling;
  individual addressing). This is all independent of the display/SPI work.
- Baked into `boards.nim` (`leds`: pin 7, per_switch 3, order confirmed).

## Display backlight — CONFIRMED
**Backlight enable = GP8** (found via `bprobe` blink-count ~10, confirmed with a steady GP8-only
blinker `blink1`: backlight blinked in lockstep). It's a clean backlight on/off (NOT a reset/power
line — the image isn't corrupted, only the backlight toggles). Baked into `boards.nim`
(`display.backlight = 8`). **Polarity = ACTIVE-HIGH** (confirmed with `blpwm` 1 kHz software PWM:
smooth dark→bright as duty 0→100; HIGH=on, LOW=off, brightness ∝ duty; ship with HW PWM slice 4 ch A).
GP8 was one of the two mystery
"always-low" pins from the switch probe — now explained.

## Display SPI (ST7789) — CONFIRMED ✓
Found with `probe/src/dprobe.nim` + clean-room `csource/st7789.{c,h}` (public-datasheet init only).
**Hardware SPI1: SCK=GP14, MOSI=GP15, CS=GP13, DC=GP12.** SCK/MOSI/CS were forced by RP2040
pin-muxing (the only free pins that mux to those SPI1 functions); DC was found by sweeping GP6/12/21/22/28
and watching for a clean red→green→blue (only **GP12** gave clean RGB; wrong DC gave garbled
"R→darkR→B"). **No RST pin needed** — the panel inits on SWRESET alone (clean image with RST undriven).
Driver details: SPI mode 3 (CPOL1/CPHA1), 24 MHz, COLMOD RGB565, INVON, MADCTL 0x00, 240×240 no offset.
Baked into `boards.nim` (`display`: spi_sck 14, spi_mosi 15, spi_cs 13, spi_dc 12, spi_rst NO_PIN,
backlight 8).
- **GP6 still unidentified** (idle-low, not SCK/MOSI/CS/DC, not RST). Leading guess: the panel's **TE
  (tearing-effect) output** — not required for v1. Confirm later if tear-free updates are wanted.

## ADCs (expression + battery) — CONFIRMED ✓
Found with `probe/src/adcmon.nim` (reads GP26–29 as raw+mV to a tailable log).
- **Battery sense = GP29/ADC3.** GP29 jumped 23mV → 991mV the instant 2× NiMH (measured 1.43+1.44 =
  **2.87 V**) were inserted; nothing else tracked. Divider ratio ≈ **0.345** ⇒ `VBAT_mV ≈ adc_mV × 2.90`
  (≈ raw × 2.33 mV). **APPROXIMATE** — one-point cal on old LADDA cells; recalibrate with fresh cells.
- **Expression jack 1 = GP27/ADC1; jack 2 = GP28/ADC2.** With a switch (TS) plugged in, each tip
  swung to ~0 mV on engage and floats (~0.9 V, drifting) when open/unplugged. A real pedal's pot
  sweeps the tip 0→Vref (calibrate range later). Exp jacks double as external **switch** inputs.
- **GP26/ADC0** sits at a steady ~1.67 V independent of battery and both exp jacks → some other
  rail/reference. Role unknown; unused by firmware.
- Baked into `boards.nim` (`expression: @[27,28]`, `battery_adc: 29`).

## MIDI DIN — CONFIRMED ✓ (2026-12-17)
**DIN OUT = GP16, DIN IN = GP17**: the LC12S radio's UART0 (TX/RX) is the DIN jacks too. Found
with `probe/src/dinloop.nim` and a MIDI cable from the OUT jack to the IN jack: GP17 followed GP16
on every toggle, and 256 bytes at 31250 baud (every value, one at a time) all came back, with the
radio asleep (CS high) or awake. GP21/GP22 (pulled high on the board) don't reach the jack. The
earlier `dinout` probe's "GP16 doesn't reach the jack" was wrong. Baked into `boards.nim` (`din`).

## LC12S radio ↔ a Mate — NO LINK YET (2026-12-17)
`probe/src/radiokeep.nim` wakes the module without configuring it, sends a CC over the air each
second and prints what comes in; a digit configures Wireless ID 0..9, `x` tries every ID 0..255
(byte 2 of the frame; 500 ms each, sending and listening). The module answers the config frame
(`AA 5B` + the frame echoed), but with a Mate plugged into the Mac (sent to 10 times a second)
nothing crossed either way, unconfigured, on ID 8, or on any ID. Per the datasheets (lchstar,
jjgurley's translation) bytes 2–3 are the module's 2-byte ID and 4–5 the network ID ("must be the
same"), byte 9 the serial baud code (5 = 19200 in that table, though we run the UART at 31250),
byte 11 the channel (100). Neither datasheet says whether settings survive power-off, and the
query command (V1.05) isn't documented there. Still to find: the Mate's ID and frame.

## STD10 map — COMPLETE. Remaining leftovers (minor/optional)
- Recalibrate the battery divider with fresh cells (one reading).
- Identify GP26 (steady ~1.67 V rail) and GP6 (idle-low, likely display TE) — neither needed for v1.
- `battery_charge_en` still TBD-HW (unwired).
- LC12S radio pins are FACTs already (GP4 CS, GP5 SET, GP16 TX, GP17 RX — SPEC §0).
