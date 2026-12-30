# iCap'n

**Loyal firmware that does your bidding.**

Open firmware for the PaintAudio MIDI Captain and home-built controllers.

Commandeer your controller: iCap'n is a from-scratch, **MIT-licensed**, **Nim**
firmware for RP2040 foot controllers, starting with the PaintAudio MIDI Captain,
where it replaces the stock PaintAudio firmware.

**[Try it in your browser →](https://dsrw.github.io/iCapn/)** The simulator runs
the real firmware image in an emulated RP2040: press the footswitches, turn and
hold the encoder, and sweep the expression pedals.

iCap'n is an independent implementation; no proprietary firmware source was used.

The editor's Known gear comes from [OpenMIDI](https://github.com/Morningstar-Engineering/openmidi),
Morningstar's MIDI Dictionary (Apache-2.0: [`db/openmidi/NOTICE`](db/openmidi/NOTICE)).

## What it does

- Footswitches send USB-MIDI (CC, PC, notes or custom messages), momentary or
  toggle, with LED rings that show each switch's state in color, either from
  the switch itself or from MIDI feedback sent back by your software.
- The encoder and two expression pedals send MIDI too, with smoothing so a
  pedal sweep doesn't jitter. Or set the encoder to change brightness, or to
  scroll back through the last 100 events, MIDI in and out.
- Everything is set up on the device's own screen: hold the encoder for Setup.
  Setup's **Rig** holds what goes with the rig (its controls, MIDI Teach, palette,
  home screen, encoder, boot message, and New rig); **MIDI**, **Display** and
  **System** are the pedal's own settings, which stay with it whatever rig it
  has. Settings are saved to flash automatically.
- Rigs kept on the pedal (Rig > Save rig, Load rig: up to 18, by name), a
  plain starting rig (Rig > New rig), factory reset, battery meter and charge
  control, and a hardware probe for working out a new board's wiring.
- Wireless MIDI through the MIDI Captain's built-in radio.
- USB gear mode: the pedal drives a USB MIDI device (a modeler, a synth)
  from its own USB port, with no computer between (`USB-HOST.md`, "Setting
  it up"; the parts list there is still unverified).

## Building

### Logic tests (no hardware needed)

The hardware sits behind a compile-time HAL, so all of the firmware logic builds
and runs natively on a laptop:

```sh
nimble test          # host-side logic tests (Nim >= 2.4.0, no other deps)
nimble host          # build build/icaptain_host, a headless smoke binary
```

### Device firmware

Needs the [Pico SDK](https://github.com/raspberrypi/pico-sdk) 2.1.1 and the
[Arm GNU toolchain](https://developer.arm.com/downloads/-/arm-gnu-toolchain-downloads)
(15.x). Put `PICO_SDK_PATH` and the toolchain's `bin` on your `PATH` in a
`local.env` file in the repo root (it's gitignored and `build_pico.sh` sources
it), then:

```sh
./build_pico.sh      # -> csource/build/icaptain.uf2 (first run builds the SDK: a few minutes)
```

The same image also runs in the browser simulator (see [`sim/`](sim/README.md)).
[`PICO_BUILD.md`](PICO_BUILD.md) has the details of the build and of flashing.

**Flashing:** open the device's USB serial port at 1200 baud to reboot it into
the bootloader, then `picotool load -x csource/build/icaptain.uf2`.

> **USB identity:** the device currently uses a placeholder USB vendor/product ID
> (`0xcafe`/`0x4d49`) and the name "iCap'n". Real IDs are needed before a public
> release.

## Status

| Milestone | Status | Notes |
|---|---|---|
| **M1** boot, display, event log, board abstraction | **done** | Board descriptors, boot sequence, event log, and the ST7789 display driven by LVGL 8.3. |
| **M2** switches → MIDI, palette, LED feedback | **done** | Momentary / toggle switches, palette colors, LED feedback from the switch or from incoming MIDI. USB-MIDI in/out, plus wireless MIDI over the MIDI Captain's LC12S radio (writing the radio's own configuration isn't implemented; the stock setup works as is). |
| **M3** on-device setup UI, saved settings | **done** | The full setup UI on the screen. Settings auto-save to flash a couple of seconds after a change; a damaged or empty save falls back to defaults; factory reset. |
| **M4** encoder, expression pedals, battery | **done** | Absolute / relative encoder, encoder push, expression pedals with smoothing, LED and backlight brightness, battery meter and charge control. |
| **M5** pad / Launchpad emulation | **done, unverified** | Pad switches send notes and take Akai's pad color messages (solid, pulsing, blinking, in step with MIDI clock): `PADS.md`. Not yet tried with Loopy Pro or a real MPK. |
| **M6** first-run picker, presets, hardware probe | **done** | The custom-message editor and the hardware probe. The first-run profiles and gear presets are gone: New rig starts from the factory rig, and rigs are kept on the pedal (Save rig, Load rig) or in the editor. |
| **M7** home-built controllers | **in progress** | Boards without a screen are supported, and a demo board plus [`board.example.json`](board.example.json) describe custom wiring. Loading a `board.json` on the device isn't wired up yet. |

## Hardware

- **PaintAudio MIDI Captain STD (10 switches):** fully supported. Its wiring
  (switches, encoder, LEDs, display, expression pedals, battery, radio) was
  mapped on real hardware; see [`src/icaptain/boards.nim`](src/icaptain/boards.nim).
- **Home-built:** an RP2040 board with footswitches is enough for a basic
  controller; LEDs (WS2812), an encoder and a 240×240 ST7789 screen are
  optional. Support for custom wiring is the M7 work above.

Settings are stored in binary (`config_io.nim`: the system, controls and palette) in a
reserved flash sector; the editor and the tools convert them to JSON (`config_json.nim`),
and [`dsl/examples/`](dsl/examples/) has whole rigs.
