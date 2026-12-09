## Hardware probe / dump action (SPEC §12b) — SCAFFOLD (M6).
##
## A shipped, READ-ONLY mode that reports detected hardware over USB serial and
## emits a candidate `board.json`. Two purposes (SPEC §12b): add other
## PaintAudio models when someone has the hardware, and help DIY builders
## describe their wiring. It never writes to GPIO or flash — it only reads.
##
## This module builds the *report*; the actual GPIO scanning is a HAL concern
## (hal.read_switches as pins are pressed, ADC channels, display presence). The
## report format is a candidate board.json plus a human-readable summary.
##
## TODO(M6): drive an interactive scan loop ("press each switch in turn") via
## the HAL, detect the WS2812 LED count and ADC channels, and stream progress.
## Keep it strictly read-only; never probe the backlight/charge pins in a way
## that could damage the unit (SPEC §12a: careful, read-only first).

import std/strutils
import ./models/board
import ./config_io

proc candidate_board_json*(detected: Board): string =
  ## Serialize a detected/edited board as a starting `board.json`. Reuses the
  ## board override writer shape (SPEC §2b).
  var sw: seq[string]
  for p in detected.switches: sw.add $p
  result = "{\"name\":\"" & detected.name & "\"," &
    "\"switches\":[" & sw.join(",") & "]," &
    "\"leds\":{\"pin\":" & $detected.leds.pin &
      ",\"per_switch\":" & $detected.leds.per_switch & "}," &
    "\"display\":{\"present\":" & (if detected.display.present: "true" else: "false") &
      ",\"width\":" & $detected.display.width &
      ",\"height\":" & $detected.display.height & "}}"

proc summary*(detected: Board): string =
  ## Human-readable probe summary for the serial console.
  result = "iCap'n hardware probe (read-only)\n"
  result.add "board: " & detected.name & "\n"
  result.add "switches: " & $detected.switch_count & "\n"
  result.add "leds/switch: " & $detected.leds.per_switch & "\n"
  result.add "display: " & (if detected.display.present: detected.display.driver else: "none (headless)") & "\n"
  result.add "expression channels: " & $detected.expression.len & "\n"
  result.add "NOTE: backlight + charge-enable pins are TBD-HW (SPEC §12).\n"
