# Package

version       = "0.1.0"
author        = "iCap'n contributors"
description    = "iCap'n: clean-room MIT Nim firmware for PaintAudio MIDI Captain (RP2040)"
license       = "MIT"
srcDir         = "src"
bin            = @["icaptain"]

# Dependencies

requires "nim >= 2.4.0"
# On-device build also needs picostdlib + the Pico SDK 2.1.1 + LVGL (C lib).
# Those are not Nimble packages; see README.md "Building on real hardware".

# --- Tasks -----------------------------------------------------------------

task test, "Run the host-side logic tests (no hardware toolchain needed)":
  exec "nim c -r --hints:off tests/test_all.nim"

task host, "Build the headless host/sim binary (native, for development)":
  exec "nim c --hints:off -o:build/icaptain_host src/icaptain.nim"
