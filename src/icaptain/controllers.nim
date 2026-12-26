## Controllers beside the pedal (CONTROLLERS.md): pads and knobs on another
## device (an Akai MPK, an Arturia MiniLab 3) that a rig plays, and what each
## speaks. A rig's controller is gear with a dialect (`controller`): Akai's
## pads take Akai's color notes (PADS.md, `pad.nim`); a MiniLab 3, in its DAW
## mode, takes SysEx for its pads' colors and its screen's popups.
##
## Every MiniLab 3 byte is here, in one table, each from the community's
## reverse engineering (never Arturia's documents: they publish none) and
## marked "to check" until seen on the owner's unit:
##   [gist]  github.com/Janiczek gist 04a87c2534b9d1435a1d8159c742d260 (the
##           init, the screen text and its popups, the pad colors and ids;
##           a comment's persistent ids and the mode byte's 01 / 00)
##   [hb785] github.com/helgoboss/helgobox issue 785 (Arturia's own Reason
##           script as read there: popups `1F 03 01 VV 00`, 31 characters a line)
## Facts only: no code is taken from either.
##
## The pedal only speaks to a controller as a host script would: it never
## answers a Device Inquiry as Arturia or Akai, and nothing here claims to be
## Analog Lab or any other Arturia software.

from ./models/palette import Color, scale_floored, rgb_color, color_rgb, look_rgb, look_level
from ./pad import PAD_PALETTE, is_pad_code, code_pad, pad_index, pad_behavior, PAD_LEVELS, PULSE_FIRST

type
  Dialect* = enum
    DL_AKAI       ## Akai's pad color notes (APC mini mk2, MPK mini IV: PADS.md)
    DL_MINILAB3   ## Arturia MiniLab 3 in DAW mode: SysEx pad colors and popups
  Encoding* = enum
    ## How a controller's endless knobs send a turn.
    EN_ABSOLUTE   ## its own 0..127, accumulated: the pedal takes the change from the last
    EN_RELATIVE   ## offset 64: 65 and up turn up by (v - 64), 63 and down by (64 - v)
    EN_TWOS       ## two's complement: 1..63 up, 127..65 down (127 is -1)
  PopupKind* = enum
    PK_KNOB, PK_FADER, PK_PAD

const
  AKAI_ID* = 0x47'u8                    ## Akai's manufacturer ID (one byte)
  ARTURIA_ID* = [0x00'u8, 0x20, 0x6B]   ## Arturia's (three bytes)

  # --- the MiniLab 3 (DAW mode) ---------------------------------------------
  MINILAB_HEADER* = [0xF0'u8, 0x00, 0x20, 0x6B, 0x7F, 0x42]
    ## Every message to it starts so: Arturia's ID, 7F, 42 [gist]. To check.
  MINILAB_MODE* = 0x02'u8
    ## The mode each message is for, the byte after its command byte (`02 02`
    ## in the colors and the init, `04 02` in the screen's): 02 DAW [gist's own
    ## messages]; a comment there has 01 Arturia and 00 User. Moving to
    ## Arturia mode is this byte. To check.
  MINILAB_INIT_CMD = [0x02'u8, MINILAB_MODE, 0x40, 0x6A, 0x21]
    ## The init, "needed for showing text on the display" [gist] (not for the
    ## colors): `F0 00 20 6B 7F 42 02 02 40 6A 21 F7`. To check: the last byte
    ## 20 is suggested there too, and one report sends `... 40 6A 10`.
  MINILAB_COLOR_CMD = [0x02'u8, MINILAB_MODE, 0x16]
    ## A pad's color: `... 02 02 16 <id> <r> <g> <b> F7`, each 00..7F [gist]. To check.
  MINILAB_TEXT_CMD = [0x04'u8, MINILAB_MODE, 0x60]
    ## The screen: `... 04 02 60 [popup] 01 <line 1> 00 02 <line 2> 00 F7` [gist]. To check.
  MINILAB_POPUP = 0x1F'u8
    ## A popup's block, before the lines: `1F <type> <autohide> <value> 00 00`
    ## [gist] (Arturia's Reason script, per [hb785]: `1F 03 01 VV 00` for a
    ## knob, `1F 04 01 VV 00` a fader, `1F 02 01` a status). To check which.
  MINILAB_POPUP_TYPE: array[PopupKind, uint8] = [0x03'u8, 0x04, 0x05]
    ## a knob's popup 03, a fader's 04, a pad's 05 [gist]. To check.
  MINILAB_AUTOHIDE = 0x02'u8
    ## 02: the popup hides itself after a few seconds; 00: it stays [gist]. To check.
  MINILAB_LINE_MAX* = 31
    ## A line's characters at most [hb785]. To check.
  MINILAB_PAD_IDS* = [0x34'u8, 0x35, 0x36, 0x37, 0x38, 0x39, 0x3A, 0x3B,
                      0x44, 0x45, 0x46, 0x47, 0x48, 0x49, 0x4A, 0x4B]
    ## Pads 1..8 (bank A) and 9..16 (bank B), each color kept until power-off
    ## across bank and program changes; 04..0B and 14..1B are the same, only
    ## until the next change [gist, a comment]. To check: persistent.
  MINILAB_PADS* = 16
  MINILAB_GRAY* = [0x19'u8, 0x19, 0x19]
    ## A pad's own color, unset (about 19 19 19). To check.

  # The MiniLab 3's defaults, the gear library's (db/gear/arturia_minilab3.json),
  # placeholders: DAW mode's own channel and numbers aren't known.
  MINILAB_KNOB_CCS* = [74, 71, 76, 77, 93, 18, 19, 16]
    ## Knobs 1..8: the CCs reported for its Arturia / user mode. To check in DAW mode.
  MINILAB_FADER_CCS* = [82, 83, 85, 17]
    ## Faders 1..4: placeholders. To check.
  MINILAB_FIRST_NOTE* = 36
    ## Pad 1's note (pads 1..16 on 36..51): a placeholder. To check.
  MINILAB_CHANNEL* = 1
    ## Its knobs', faders' and pads' channel: a placeholder. To check.

proc dialect_of*(n: int): Dialect =
  if n == ord(DL_MINILAB3): DL_MINILAB3 else: DL_AKAI

proc reply_manufacturer*(bytes: open_array[uint8]): int =
  ## An Identity Reply (`F0 7E <id> 06 02 <manufacturer> ...`): the dialect
  ## whose maker sent it (`ord(Dialect)`), -2 anyone else's; -1 not a reply.
  if bytes.len < 7 or bytes[0] != 0xF0 or bytes[1] != 0x7E or bytes[3] != 0x06 or bytes[4] != 0x02:
    return -1
  if bytes[5] == AKAI_ID: return ord(DL_AKAI)
  if bytes.len >= 9 and bytes[5] == ARTURIA_ID[0] and bytes[6] == ARTURIA_ID[1] and bytes[7] == ARTURIA_ID[2]:
    return ord(DL_MINILAB3)
  -2

proc is_minilab_message*(bytes: open_array[uint8]): bool =
  ## A message to a MiniLab (the pedal's own, heard back: nothing for it).
  if bytes.len < MINILAB_HEADER.len: return false
  for k, b in MINILAB_HEADER:
    if bytes[k] != b: return false
  true

proc framed(body: open_array[uint8]): seq[uint8] =
  result = @MINILAB_HEADER
  result.add body
  result.add 0xF7

proc minilab_init*(): seq[uint8] = framed(MINILAB_INIT_CMD)
  ## The init (its screen's text needs it).

proc line(s: string): seq[uint8] =
  ## A line of its screen: printable ASCII, the rest '?', MINILAB_LINE_MAX at most.
  for ch in s:
    if result.len >= MINILAB_LINE_MAX: break
    result.add (if ord(ch) in 0x20 .. 0x7E: uint8(ord(ch)) else: uint8(ord('?')))

proc minilab_popup*(kind: PopupKind, value: int, line1, line2: string): seq[uint8] =
  ## A popup over its screen, hidden after a few seconds: the two lines and a
  ## bar at `value` (0..127).
  var body = @MINILAB_TEXT_CMD
  body.add [MINILAB_POPUP, MINILAB_POPUP_TYPE[kind], MINILAB_AUTOHIDE, uint8(clamp(value, 0, 127)), 0x00, 0x00]
  body.add 0x01
  body.add line(line1)
  body.add [0x00'u8, 0x02]
  body.add line(line2)
  body.add 0x00
  framed(body)

proc minilab_rgb*(look: int): int =
  ## A pad's light (a program color: RGB and brightness, `pack_look`; or
  ## another pad's, `pad_code`) as the 7-bit RGB the MiniLab takes, packed
  ## 0xRRGGBB (each 0..127): the palette color exactly, at its brightness,
  ## floored as the pedal's LEDs are (`scale_floored`: a faint color stays
  ## colored; 0% dark).
  var rgb, level: int
  if look.is_pad_code:
    let c = code_pad(look)
    if pad_index(c) == 0: return 0
    rgb = PAD_PALETTE[pad_index(c)]
    level = if pad_behavior(c) < PULSE_FIRST: PAD_LEVELS[pad_behavior(c)] else: 100
  elif look < 0: return 0
  else:
    rgb = look_rgb(look)
    level = look_level(look)
  if level <= 0 or (rgb and 0xFFFFFF) == 0: return 0
  let c = rgb_color(rgb)
  let seven = Color(r: c.r shr 1, g: c.g shr 1, b: c.b shr 1)
  color_rgb(scale_floored(seven, level))

proc minilab_color*(place: int, rgb7: int): seq[uint8] =
  ## Pad `place`'s (0-based, 0..15) color message, `rgb7` from `minilab_rgb`.
  let id = MINILAB_PAD_IDS[clamp(place, 0, MINILAB_PADS - 1)]
  framed([MINILAB_COLOR_CMD[0], MINILAB_COLOR_CMD[1], MINILAB_COLOR_CMD[2], id,
          uint8((rgb7 shr 16) and 0x7F), uint8((rgb7 shr 8) and 0x7F), uint8(rgb7 and 0x7F)])

proc turn_of*(enc: Encoding, value: int): int =
  ## A relative knob's message as a turn (+ up, - down); 0 for the
  ## absolute one (the caller takes the change).
  case enc
  of EN_ABSOLUTE: 0
  of EN_RELATIVE: value - 64
  of EN_TWOS: (if value < 64: value else: value - 128)
