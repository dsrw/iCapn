## The factory rig (`factory_rig`): what a pedal starts with, what Factory reset
## brings back, and what Setup > Rig > New rig starts from (its rig part: the
## pedal's own settings stay). Plain, and all the pedal's own: each switch turns
## a CC on and off, in its own colour; nothing runs in a program. (Rigs to start
## from are the demo rigs, `demo_rigs_data`, in Load rig.)
##
## `clovis_comet` is the owner's live rig as it was first built in (SPEC §3c),
## kept as the tests' rig: a boot message, a palette of its own, a two-colour
## switch. (The demo rig of that name is the document the editor made since.)
##
## Note (resolved ambiguity): the Clovis rig uses a distinct **feedback channel
## (ch16)** while sending on ch1 (SPEC §3c). v1's frozen control model (§4a)
## carries a single `channel` per control, so a separate feedback channel is
## not representable; Clovis switches here send and listen on ch1. Flagged as a
## queued tweak (a per-control `feedback_channel`) for hardware testing.

import ./models/[config, controls, palette, midi]
import ./core
import ./rig

const FACTORY_RIG_NAME* = "iCap'n"   ## its name (New rig's question says it)

proc clovis_palette(): Palette =
  ## The user's REAL Clovis page-0 colours (from the MAX host-palette JSON):
  ## the orange/blue selector and each effect's colour. Its effect-off
  ## tell-tales were each effect's colour, very faint: the rig's unlit
  ## brightness (1%) below.
  for hex in ["FF2000", "0030FF",               # 1  selector orange, 2 selector blue
              "C0C0C0",                         # 3  VERB (silver)
              "FFD000",                         # 4  TREM (amber)
              "00FF6B",                         # 5  ECHO (green)
              "FF0000",                         # 6  BST  (red)
              "20FF00",                         # 7  MUFF (green)
              "FF6400",                         # 8  BMUF (orange)
              "9E2CFF",                         # 9  GTR  (purple)
              "002BFF",                         # 10 BASS (blue)
              "FFFFFF"]:                        # 11 AYE  (white)
    result.colors.add parse_hex(hex)

proc clovis_comet*(): Config =
  ## The user's live rig (SPEC §3c): top CC1-5 / bottom CC20-24 on ch1, the
  ## user's REAL page-0 palette, with each switch's on/off colors pointing at it.
  result = default_config(10)
  result.system.name = FACTORY_RIG_NAME
  result.system.boot_message = @[cc(RESYNC_CHANNEL, RESYNC_CC, RESYNC_VALUE)]
  result.palette = clovis_palette()
  result.system.unlit_level = 1        # the faint effect-off tell-tales
  # label, cc, colour (into clovis_palette above)
  const SPECS = [
    ("VERB", 1'u8, 3), ("TREM", 2'u8, 4), ("ECHO", 3'u8, 5),
    ("BST", 4'u8, 6), ("SEL", 5'u8, 1),
    ("MUFF", 20'u8, 7), ("BMUF", 21'u8, 8), ("GTR", 22'u8, 9),
    ("BASS", 23'u8, 10), ("AYE", 24'u8, 11)]
  for i, (label, cc, colour) in SPECS:
    result.switches[i].label = label
    result.switches[i].cc = cc
    # Local toggle so the device is self-contained and shows the real on/off
    # colors without a host (config only; engine behavior unchanged). Flip to
    # SEND_MOMENTARY + FB_MIDI per switch for Loopy's host-driven feedback.
    result.switches[i].send_mode = SEND_TOGGLE
    result.switches[i].feedback_mode = FB_AUTO
    result.switches[i].color = colour
  result.switches[4].unlit_color = 2     # SEL: orange one way, blue the other
  result.switches[4].unlit_level = FULL_LEVEL

proc factory_rig*(): Config =
  ## The plain rig: switch n toggles CC 19 + n (20..29: undefined in MIDI, so free
  ## for anything) on channel 1, lit in the palette's colours in turn, its number
  ## for a label.
  result = default_config(10)
  result.system.name = FACTORY_RIG_NAME
  for i in 0 ..< result.switches.len:
    result.switches[i].cc = uint8(20 + i)
    result.switches[i].send_mode = SEND_TOGGLE
    result.switches[i].feedback_mode = FB_AUTO
    result.switches[i].color = 1 + i mod result.palette.colors.len

proc new_rig*(c: var Config) =
  ## Setup > Rig > New rig: the factory rig takes this one's place: its
  ## controls, palette, name, home screen, encoder use and boot message. The
  ## pedal's own settings (brightness, battery, charging, the radio, thru,
  ## USB), each jack's calibration and which rig the editor last synced stay.
  let was = c
  c = factory_rig()
  c.keep_pedal_own(was)
  c.system.keep_sync_fields(was.system)
