## Bundled gear presets (SPEC §3c). A preset seeds `controls.json` defaults; all
## editable afterwards. v1 ships **Loopy generic** + **Clovis Comet** (SPEC
## CALL §3c: ship these two at launch). Helix/HX, Kemper, Sonicake and the
## conditional Donner Pocket X are scaffolded in `PRESET_NAMES` for the picker
## but not yet filled — they are content, verified against each manual, not a
## build blocker (SPEC §3c CALL, M6).
##
## Note (resolved ambiguity): the Clovis rig uses a distinct **feedback channel
## (ch16)** while sending on ch1 (SPEC §3c). v1's frozen control model (§4a)
## carries a single `channel` per control, so a separate feedback channel is
## not representable; Clovis switches here send and listen on ch1. Flagged as a
## queued tweak (a per-control `feedback_channel`) for hardware testing.

import ./models/[config, controls, palette, midi]
import ./core
import ./rig
from ./pad import PAD_CHANNEL

type PresetId* = enum
  PRESET_PALETTE_HOST   ## first-run "Palette (host-driven)" default
  PRESET_SIMPLE_LOCAL   ## first-run "Simple / local"
  PRESET_PAD_MPK        ## first-run "Pad (MPK)"
  PRESET_LOOPY_GENERIC
  PRESET_CLOVIS_COMET

const PRESET_NAMES* = [
  PRESET_PALETTE_HOST: "Palette (host-driven)",
  PRESET_SIMPLE_LOCAL: "Simple / local",
  PRESET_PAD_MPK: "Pad (MPK)",
  PRESET_LOOPY_GENERIC: "Loopy generic",
  PRESET_CLOVIS_COMET: "Clovis Comet"]

## Presets verified later against their manuals (SPEC §3c), picker-visible only.
const UNVERIFIED_PRESETS* = ["Line 6 Helix / HX", "Kemper",
  "Sonicake Pocket Master", "Donner Pocket X (needs OpenPocket CFW)"]

proc apply_palette_host*(c: var Config) =
  ## Default host-driven palette profile: momentary switches, midi feedback.
  for s in c.switches.mitems:
    s.send_mode = SEND_MOMENTARY
    s.feedback_mode = FB_MIDI

proc apply_simple_local*(c: var Config) =
  ## "Simple / local": toggle switches that own their own LED (SPEC §3b).
  for s in c.switches.mitems:
    s.send_mode = SEND_TOGGLE
    s.feedback_mode = FB_AUTO

proc default_pad_for*(index, count: int, assigned: open_array[bool]): PadAddr =
  ## Pad auto-assign (SPEC §4a CALL): sw 1-4 -> pads 1-4, sw 6-9 -> pads 5-8,
  ## sw 5 & 10 -> first unassigned bank-A pad, else physically-closest (4/8).
  if index in 0 .. 3: return pad_addr(false, index + 1)
  if index in 5 .. 8: return pad_addr(false, index)
  for p in 1 .. 8:
    if p - 1 < assigned.len and not assigned[p - 1]:
      return pad_addr(false, p)
  pad_addr(false, if index == 4: 4 else: 8)

proc apply_pad_mpk*(c: var Config) =
  ## "Pad (MPK)": every switch becomes a pad, always assigned (SPEC §4a).
  var used: array[8, bool]
  # Reading order so the first-free logic matches the prototype's [0..3,5..8,4,9].
  for i in [0, 1, 2, 3, 5, 6, 7, 8, 4, 9]:
    if i >= c.switches.len: continue
    c.switches[i].send_mode = SEND_PAD
    c.switches[i].channel = PAD_CHANNEL         # the MPK's pads' channel (PADS.md)
    let pad = default_pad_for(i, c.switches.len, used)
    c.switches[i].pad = pad
    if not pad.bank_b: used[pad.index - 1] = true

proc loopy_generic*(switch_count = 10): Config =
  ## Sensible CC map for Loopy Pro: CC1..N, momentary, midi feedback.
  result = default_config(switch_count)
  result.system.name = "Loopy"
  for i in 0 ..< result.switches.len:
    result.switches[i].cc = uint8((i + 1) and 0x7F)
    result.switches[i].send_mode = SEND_MOMENTARY
    result.switches[i].feedback_mode = FB_MIDI
    result.switches[i].color = 4         # green
    result.switches[i].unlit_level = 0   # dark when off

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
              "FFFFFF"]:                        # 11 NUT  (white)
    result.colors.add parse_hex(hex)

proc clovis_comet*(): Config =
  ## The user's live rig (SPEC §3c): top CC1-5 / bottom CC20-24 on ch1, the
  ## user's REAL page-0 palette, with each switch's on/off colors pointing at it.
  result = default_config(10)
  result.system.name = "Clovis"
  result.system.boot_message = @[cc(RESYNC_CHANNEL, RESYNC_CC, RESYNC_VALUE)]
  result.palette = clovis_palette()
  result.system.unlit_level = 1        # the faint effect-off tell-tales
  # label, cc, colour (into clovis_palette above)
  const SPECS = [
    ("VERB", 1'u8, 3), ("TREM", 2'u8, 4), ("ECHO", 3'u8, 5),
    ("BST", 4'u8, 6), ("SEL", 5'u8, 1),
    ("MUFF", 20'u8, 7), ("BMUF", 21'u8, 8), ("GTR", 22'u8, 9),
    ("BASS", 23'u8, 10), ("NUT", 24'u8, 11)]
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

proc apply_preset*(c: var Config, id: PresetId) =
  case id
  of PRESET_PALETTE_HOST: apply_palette_host(c)
  of PRESET_SIMPLE_LOCAL: apply_simple_local(c)
  of PRESET_PAD_MPK: apply_pad_mpk(c)
  of PRESET_LOOPY_GENERIC, PRESET_CLOVIS_COMET:
    # A gear preset is a new rig (`rig.nim`): its controls, palette, name,
    # home screen, encoder use and boot message. The pedal's own settings
    # (brightness, battery, charging, the radio, thru, USB), each jack's
    # calibration and which rig the editor last synced stay.
    let was = c
    c = (if id == PRESET_LOOPY_GENERIC: loopy_generic(c.switches.len) else: clovis_comet())
    c.keep_pedal_own(was)
    c.system.keep_sync_fields(was.system)
