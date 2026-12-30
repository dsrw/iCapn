# M-VAVE FM-1 as an iCap'n board (looked at 2026-12-29, not pursued)

The owner asked whether iCap'n could run on the M-VAVE FM-1, a pocket FM synth (about
$70–100) whose maker opened its firmware in October 2026, as a MIDI controller only. Not
tracked: the owner will raise it again if they want to start. What we found, from the
community's FM-1 developers' wiki (fm1-dev.github.io/wiki: Teardown, Hardware Overview,
Display, Controls, MIDI and USB, Audio Output) and diyelectromusic.com (2026-12-21):

## The hardware

- **Chip:** JieLi AC791N (WL82): two pi32v2 cores (JieLi's own instruction set, not ARM;
  their compiler, `-mcpu=r3`), single-precision FPU, about 320 MHz (360 under M-VAVE's V15
  bootloader). About 512 KB of RAM usable (the SDK lists 578 KB), 1 MB of SPI flash run in
  place, one image.
- **Screen:** 240×240 color TFT, ST7789-class, SPI, write-only, no TE line: the pedal's size
  and controller. Newer units need M-VAVE's full panel init.
- **Controls:** 27 keys and 14 buttons, an LED in each; 7 endless encoders (no push); one
  volume pot. One matrix: 11 columns from two 74HC595s, 6 rows read with pull-ups, diodes
  on everything; the LEDs share the columns. The backlight's pin is also the 595s' enable.
  No velocity stock; community firmware reads velocity and pressure from the scan on 20 of
  the keys. LED colors not documented.
- **MIDI:** USB-C class-compliant MIDI (a full-speed device); USB host possible but the port
  gives no VBUS; TRS MIDI **in only** (no transmit line); BLE MIDI (JieLi's closed stack,
  or an open one in fm1-base).
- **Audio:** CS4344 DAC (probably), a speaker amp, a headphone out, about 44.1 kHz. The stock
  firmware is also a USB audio output (24-bit stereo, 44.1 kHz), so a phone can play through
  it while it sends MIDI; community firmware adds a USB audio input.
- **Power:** a 2000 mAh Li-po, replaceable (a three-pin plug), charged over USB-C.
- **Recovery:** a ROM download mode entered by SysEx (`F0 22 24 35 7D F7`), and M-VAVE's
  updater restores its firmware: a bad flash is recoverable over USB. No debug header.

## Software

- JieLi's AC79 SDK: closed libraries (USB, Bluetooth). M-VAVE's FM1 Open
  (github.com/m-vave/fm1_open): GPL-3.0 with a linking exception, the engine a binary.
  Community bases: fm1-base and felucca-bsp (MPL-2.0), Felucca (GPL-3.0). C throughout.
- Firmware goes on with M-VAVE's update protocol (`.fwsc`); open flashers exist (Adafruit's).

## As an iCap'n board

- **Fits:** the screen (the UI draws as it is), two cores (core0 I/O, core1 the screen), more
  RAM than the RP2040, USB MIDI for the editor, BLE MIDI as the wireless port (as on the
  ESP32-S3), buttons and keys as switches, the encoders as knobs. Nim compiles to C, and the
  host engine and the ESP32-S3 port already run the firmware off the RP2040.
- **The work:** a HAL for it: the matrix scan and LEDs, the encoders, the screen's SPI, USB and
  BLE MIDI through JieLi's libraries instead of TinyUSB, flash storage, a build with JieLi's
  compiler. fm1-base / felucca-bsp have drivers to start from (MPL-2.0: file-level).
- **The catches:** 1 MB of flash for everything, one image: the app was 554 KB (FIRMWARE-CHANGES
  102) before JieLi's USB and Bluetooth libraries, so no A/B slots (M-VAVE's updater instead)
  and little room for saved rigs and the kept state; USB audio, if wanted, more still. No MIDI
  out jack. Single-color LEDs, if so, put switch colors on the screen only.
- **First step, if ever:** measure JieLi's USB/BLE libraries against the app's size.
