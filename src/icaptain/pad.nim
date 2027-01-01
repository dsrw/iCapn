## Pads (PADS.md): switches that act as Akai-style pads, so a host (Loopy Pro,
## a DAW) colors them with Akai's pad color messages.
##
## A pad switch sends Note On (velocity 127) on its pad's note when pressed and
## Note Off when let go, on its own channel. The host colors it with a Note On
## on that note: the velocity is an entry in Akai's 128-color palette and the
## channel (any) is how it shows: solid at a brightness, pulsing or blinking at
## a rate in step with the MIDI clock (APC mini mk2 protocol, PADS.md). Velocity
## 0, or a Note Off on the note, turns it dark. The pedal never claims to be an
## Akai device (no Device Inquiry answer, no USB identity): the host is told
## what it is by hand.
##
## A pad's color, as the pedal keeps it, is one number (`PadColor`): the
## behavior (the channel, 0-based) times 128 plus the palette entry; 0 is dark.
## `pad_look` turns it into a program color (RGB and brightness,
## `palette.pack_look`) for a moment in time: pulsing and blinking follow the
## beat (`tempo.Beat`): the clock's when one comes in, else the rig's tempo.

import ./models/[controls, palette]
import ./tempo
export tempo

const
  PAD_FIRST_NOTE* = 36       ## A1's note (bank A 36..43, bank B 44..51: the MPK's defaults)
  PAD_CHANNEL* = 10          ## the MPK's pads' channel, a pad's default
  PAD_NOTES* = 16            ## the notes a pad record (bank and pad) reaches
  PAD_PALETTE*: array[128, int] = [
  0x000000, 0x1E1E1E, 0x7F7F7F, 0xFFFFFF, 0xFF4C4C, 0xFF0000, 0x590000, 0x190000,  # 0..7
  0xFFBD6C, 0xFF5400, 0x591D00, 0x271B00, 0xFFFF4C, 0xFFFF00, 0x595900, 0x191900,  # 8..15
  0x88FF4C, 0x54FF00, 0x1D5900, 0x142B00, 0x4CFF4C, 0x00FF00, 0x005900, 0x001900,  # 16..23
  0x4CFF5E, 0x00FF19, 0x00590D, 0x001902, 0x4CFF88, 0x00FF55, 0x00591D, 0x001F12,  # 24..31
  0x4CFFB7, 0x00FF99, 0x005935, 0x001912, 0x4CC3FF, 0x00A9FF, 0x004152, 0x001019,  # 32..39
  0x4C88FF, 0x0055FF, 0x001D59, 0x000819, 0x4C4CFF, 0x0000FF, 0x000059, 0x000019,  # 40..47
  0x874CFF, 0x5400FF, 0x190064, 0x0F0030, 0xFF4CFF, 0xFF00FF, 0x590059, 0x190019,  # 48..55
  0xFF4C87, 0xFF0054, 0x59001D, 0x220013, 0xFF1500, 0x993500, 0x795100, 0x436400,  # 56..63
  0x033900, 0x005735, 0x00547F, 0x0000FF, 0x00454F, 0x2500CC, 0x7F7F7F, 0x202020,  # 64..71
  0xFF0000, 0xBDFF2D, 0xAFED06, 0x64FF09, 0x108B00, 0x00FF87, 0x00A9FF, 0x002AFF,  # 72..79
  0x3F00FF, 0x7A00FF, 0xB21A7D, 0x402100, 0xFF4A00, 0x88E106, 0x72FF15, 0x00FF00,  # 80..87
  0x3BFF26, 0x59FF71, 0x38FFCC, 0x5B8AFF, 0x3151C6, 0x877FE9, 0xD31DFF, 0xFF005D,  # 88..95
  0xFF7F00, 0xB9B000, 0x90FF00, 0x835D07, 0x392B00, 0x144C10, 0x0D5038, 0x15152A,  # 96..103
  0x16205A, 0x693C1C, 0xA8000A, 0xDE513D, 0xD86A1C, 0xFFE126, 0x9EE12F, 0x67B50F,  # 104..111
  0x1E1E30, 0xDCFF6B, 0x80FFBD, 0x9A99FF, 0x8E66FF, 0x404040, 0x757575, 0xE0FFFF,  # 112..119
  0xA00000, 0x350000, 0x1AD000, 0x074200, 0xB9B000, 0x3F3100, 0xB35F00, 0x4B1502  # 120..127
  ]
    ## Akai's pad palette, 0xRRGGBB by velocity (the APC mini mk2's
    ## Communication Protocol v1.0, identical in the APC Key 25 mk2's; the
    ## MPK Mini IV's DAW port uses the same). 0 is black.
  PAD_LEVELS* = [10, 25, 50, 65, 75, 90, 100]
    ## Channels 0..6 (0-based): solid, this bright (%).
  PULSE_FIRST* = 7            ## channels 7..10: pulsing every 1/16, 1/8, 1/4, 1/2 note
  BLINK_FIRST* = 11           ## channels 11..15: blinking every 1/24, 1/16, 1/8, 1/4, 1/2 note
  PULSE_TICKS = [6, 12, 24, 48]
  BLINK_TICKS = [4, 6, 12, 24, 48]
    ## Each period in MIDI clock ticks (24 a quarter note).
  PULSE_FLOOR* = 15          ## a pulse fades to this brightness (%) and back

type
  PadColor* = int
    ## behavior (0..15) * 128 + palette entry (0..127); 0: dark.

proc pad_color*(channel, velocity: int): PadColor =
  ## A color message's color: its channel (1..16) and velocity.
  if velocity <= 0: 0 else: (clamp(channel, 1, 16) - 1) * 128 + (velocity and 127)

proc pad_index*(c: PadColor): int = c and 127
  ## Its palette entry (0: dark).

proc pad_behavior*(c: PadColor): int = (c shr 7) and 15
  ## How it shows: its channel, 0-based (0..6 solid, 7..10 pulsing, 11..15 blinking).

proc pad_note*(pad: PadAddr): int = PAD_FIRST_NOTE + pad.linear
  ## The note a pad record's pad sends (bank A 36..43, bank B 44..51).

proc pad_of_note*(note: int): tuple[ok: bool, pad: PadAddr] =
  ## The pad record's pad for a note, if it has one.
  if note in PAD_FIRST_NOTE ..< PAD_FIRST_NOTE + PAD_NOTES:
    (true, PadAddr.from_linear(note - PAD_FIRST_NOTE))
  else: (false, PadAddr())

# --- how it looks -------------------------------------------------------------

proc pad_look*(c: PadColor, b: Beat, now: uint32): int =
  ## A pad's color at `now`, as a program color (RGB and brightness; 0: dark).
  let idx = pad_index(c)
  if idx == 0: return 0
  let rgb = PAD_PALETTE[idx]
  let ch = pad_behavior(c)
  if ch < PULSE_FIRST: return pack_look(rgb, PAD_LEVELS[ch])
  let pos = b.position(now)
  if ch < BLINK_FIRST:
    let period = PULSE_TICKS[ch - PULSE_FIRST] * 256
    let p = pos mod period
    let full = abs(2 * p - period) * 100 div period   # 100 on the beat, 0 half way
    pack_look(rgb, PULSE_FLOOR + (100 - PULSE_FLOOR) * full div 100)
  else:
    let period = BLINK_TICKS[ch - BLINK_FIRST] * 256
    if pos mod period < period div 2: rgb else: 0

# --- a pad's color where a program color goes (the status, a light) ---------

proc pad_code*(c: PadColor): int = -2 - clamp(c, 0, 2047)
  ## A pad's color where a program color (0xRRGGBB and brightness, -1 none)
  ## goes: negative from -2 down, resolved as it's drawn (`look_now`).

proc is_pad_code*(v: int): bool = v <= -2
proc code_pad*(v: int): PadColor = -2 - v

proc look_now*(v: int, b: Beat, now: uint32): int =
  ## A program color, a pad's (`pad_code`) as it shows at `now`.
  if v.is_pad_code: pad_look(code_pad(v), b, now) else: v

# --- a pad the pedal plays: its light as Akai's color message ------------------
# A pad on a controller beside the pedal (an MPK's) that a rig's `pad` control
# runs: its presses come in as notes, and the pedal sends it its light
# (CONTROLLERS.md, "Pads you play").

const
  PAD_BLINK* = BLINK_FIRST + 3
    ## A light that blinks: blinking every 1/4 note (channel 15), as the
    ## pedal's own blink (250 ms lit, 250 ms dark) is at 120 BPM.

proc nearest_pad_index*(rgb: int): int =
  ## The palette entry (1..127) nearest a color (0xRRGGBB), by its red,
  ## green and blue; 0 for black.
  if (rgb and 0xFFFFFF) == 0: return 0
  let (r, g, b) = ((rgb shr 16) and 255, (rgb shr 8) and 255, rgb and 255)
  var best = high(int)
  for k in 1 ..< PAD_PALETTE.len:
    let p = PAD_PALETTE[k]
    let (dr, dg, db) = (((p shr 16) and 255) - r, ((p shr 8) and 255) - g, (p and 255) - b)
    let d = dr * dr + dg * dg + db * db
    if d < best:
      best = d
      result = k

proc nearest_pad_level*(level: int): int =
  ## The solid channel (0-based, 0..6) nearest a brightness (%): 100 is
  ## channel 7, the rig's off 10% channel 1.
  var best = high(int)
  for k, l in PAD_LEVELS:
    if abs(l - level) < best:
      best = abs(l - level)
      result = k

proc pad_light*(look: int, blink: bool): PadColor =
  ## A pad control's light (a program color: RGB and brightness,
  ## `pack_look`, or another pad's, `pad_code`) as the color the pedal sends
  ## it: the nearest palette entry, solid at the nearest brightness, or
  ## blinking every 1/4 note when the light blinks; another pad's color as it
  ## is. 0: dark (no color, or brightness 0).
  if look.is_pad_code:
    let c = code_pad(look)
    if pad_index(c) == 0: return 0
    return if blink: PAD_BLINK * 128 + pad_index(c) else: c
  if look < 0 or look_level(look) <= 0: return 0
  let idx = nearest_pad_index(look_rgb(look))
  if idx == 0: 0
  elif blink: PAD_BLINK * 128 + idx
  else: nearest_pad_level(look_level(look)) * 128 + idx

proc pad_message_of*(c: PadColor): tuple[channel, velocity: int] =
  ## The Note On that gives a pad color `c`: its channel (1..16) and velocity
  ## (0: dark, on channel 1).
  if pad_index(c) == 0: (1, 0) else: (pad_behavior(c) + 1, pad_index(c))
