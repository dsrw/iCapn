## MPK Mini pad emulation (SPEC §4a pad emulation) — SCAFFOLD (M5).
##
## Pad mode presents iCap'n's switches as Akai MPK-Mini-style pads so a host
## (Loopy Pro) drives their colors "for free". The host sends pad color as a
## Note-On where velocity = a fixed-palette color index (Akai style; channel may
## encode solid/blink/pulse like the APC family). We do NOT spoof USB
## VID/PID/name (SPEC §4a, ethics): the user selects "MPK Mini 2" as the device
## type in their software.
##
## TODO(M5):
##  * Capture the exact MPK color->Note-On velocity map on the user's unit
##    (SPEC Q-pad-colors) and seed `color_to_velocity` / `velocity_to_color`.
##  * Handle incoming pad-color Note-On -> set the pad-switch LED (bypassing the
##    palette value->color rule, since the host owns pad color).
##  * Map behavior channel -> solid/blink/pulse if we support it.
##  * The lineart MPK pad picker is already wired in the UI (SC_PAD); this module
##    only owns the MIDI protocol.

import ./models/[controls, palette]

type PadBehavior* = enum PAD_SOLID, PAD_BLINK, PAD_PULSE

proc note_for*(pad: PadAddr): uint8 =
  ## Placeholder MPK pad -> note number. Bank A pads 1..8, bank B 1..8.
  ## Real MPK note numbers to be confirmed at build time (SPEC Q-pad-colors).
  uint8(36 + pad.linear)

proc velocity_to_color*(velocity: uint8): Color =
  ## STUB: map an incoming pad-color velocity to an RGB. Needs the captured
  ## Akai palette. For now, a crude ramp so the feature is observable.
  let v = uint8(min(255, int(velocity) * 2))
  Color(r: v, g: 0, b: 255'u8 - v)

proc color_to_velocity*(color: Color): uint8 =
  ## STUB inverse, for any case where we originate a color.
  uint8(min(127, (int(color.r) + int(color.g) + int(color.b)) div 6))
