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

proc default_pad_for*(index, count: int, assigned: openArray[bool]): PadAddr =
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
    result.switches[i].on_color = 12   # green-ish bright
    result.switches[i].off_color = 1   # off

proc clovis_palette(): Palette =
  ## The user's REAL Clovis page-0 colors (from the MAX host-palette JSON).
  ## Index 1 = off/black (SPEC §7 convention); 2-12 = the per-effect BRIGHT
  ## (effect-on) colors + the orange/blue selector; 13-21 = the faint DIM
  ## (effect-off) tell-tales. Each switch's on_color/off_color points here.
  # Authored as baked RGB; each is split into base hue + brightness by baked()
  # (so the LED stays the same, but the hex editor shows the full-brightness hue
  # and the brightness slider is separate). The dim tell-tales (13-21) therefore
  # become their hue at a very low brightness.
  for hex in ["000000",                        # 1  off / black
              "FF2000", "0030FF",               # 2  selector orange, 3 selector blue
              "C0C0C0",                         # 4  VERB  on (silver)
              "FFD000",                         # 5  TREM  on (amber)
              "00FF6B",                         # 6  ECHO  on (green)
              "FF0000",                         # 7  BST   on (red)
              "20FF00",                         # 8  MUFF  on (green)
              "FF6400",                         # 9  BMUF  on (orange)
              "9E2CFF",                         # 10 GTR   on (purple)
              "002BFF",                         # 11 BASS  on (blue)
              "FFFFFF",                         # 12 NUT   on (white)
              "040404", "040400", "000404", "040000", "000400",  # 13-17 off (dim)
              "060400", "040004", "000004", "040404"]:           # 18-21 off (dim)
    result.entries.add baked(parse_hex(hex))

proc clovis_comet*(): Config =
  ## The user's live rig (SPEC §3c): top CC1-5 / bottom CC20-24 on ch1, the
  ## user's REAL page-0 palette, with each switch's on/off colors pointing at it.
  result = default_config(10)
  result.system.name = "Clovis"
  result.system.default_channel = 1
  result.system.boot_message = @[cc(RESYNC_CHANNEL, RESYNC_CC, RESYNC_VALUE)]
  result.palette = clovis_palette()
  # name, cc, on_color index, off_color index  (into clovis_palette above)
  const specs = [
    ("VERB", 1'u8, 4, 13), ("TREM", 2'u8, 5, 14), ("ECHO", 3'u8, 6, 15),
    ("BST", 4'u8, 7, 16), ("SEL", 5'u8, 2, 3),
    ("MUFF", 20'u8, 8, 17), ("BMUF", 21'u8, 9, 18), ("GTR", 22'u8, 10, 19),
    ("BASS", 23'u8, 11, 20), ("NUT", 24'u8, 12, 21)]
  for i, (name, cc, on, off) in specs:
    result.switches[i].name = name
    result.switches[i].cc = cc
    # Local toggle so the device is self-contained and shows the real on/off
    # colors without a host (config only; engine behavior unchanged). Flip to
    # SEND_MOMENTARY + FB_MIDI per switch for Loopy's host-driven feedback.
    result.switches[i].send_mode = SEND_TOGGLE
    result.switches[i].feedback_mode = FB_AUTO
    result.switches[i].on_color = on
    result.switches[i].off_color = off

proc apply_preset*(c: var Config, id: PresetId) =
  case id
  of PRESET_PALETTE_HOST: apply_palette_host(c)
  of PRESET_SIMPLE_LOCAL: apply_simple_local(c)
  of PRESET_PAD_MPK: apply_pad_mpk(c)
  of PRESET_LOOPY_GENERIC, PRESET_CLOVIS_COMET:
    # A gear preset is the rig: switches, palette, encoder, push, pedals, plus
    # its name, default channel and boot message. The player's own Display and
    # System preferences (brightness, log, encoder use, charging, thru, ...)
    # carry over.
    let keep = c.system
    c = (if id == PRESET_LOOPY_GENERIC: loopy_generic(c.switches.len) else: clovis_comet())
    var sys = keep
    sys.name = c.system.name
    sys.default_channel = c.system.default_channel
    sys.boot_message = c.system.boot_message
    c.system = sys
