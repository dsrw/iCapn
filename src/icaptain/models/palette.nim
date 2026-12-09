## The color palette and the value->color rule (SPEC §7 and §4a).
##
## ## Indexing (resolved ambiguity)
##
## SPEC §7 says "the palette index IS the CC value that selects the color", that
## CC values 0 and 127 are reserved sentinels, and that the palette holds 126
## entries at indices **1..126** with entry #1 defaulting to off/black. The UI
## prototype stores a 0-based JS array and *displays* `index + 1`.
##
## iCap'n adopts the SPEC's numbering as the canonical one: a palette index here
## is the number shown in the UI and the CC value that selects it — i.e. 1..126.
## Internally the colors live in a 0-based `seq`, so logical index `i` is
## `colors[i - 1]`. When translating the prototype's Clovis example (0-based JS)
## into a preset we add 1 to every stored color index (see `presets.nim`).
##
## The value->color rule for incoming MIDI (`feedback_mode: midi`) is:
##   * V == 0   -> the control's `off_color`
##   * V == 127 -> the control's `on_color`
##   * 1..126   -> `palette[V]` directly

import ../core

type
  Color* = object
    ## 24-bit RGB. Serialized as an "RRGGBB" hex string (SPEC §3a).
    r*, g*, b*: uint8

  Palette* = object
    colors*: seq[Color] ## logical indices 1..len, len <= PALETTE_MAX_INDEX

const OFF* = Color(r: 0, g: 0, b: 0)

# --- hex <-> Color ---------------------------------------------------------

proc hex_nibble(c: char): int =
  case c
  of '0'..'9': ord(c) - ord('0')
  of 'a'..'f': ord(c) - ord('a') + 10
  of 'A'..'F': ord(c) - ord('A') + 10
  else: 0

proc parse_hex*(s: string): Color =
  ## Accepts "RRGGBB" or "#RRGGBB"; missing/short input yields black.
  var h = s
  if h.len > 0 and h[0] == '#': h = h[1 .. ^1]
  while h.len < 6: h.add '0'
  Color(
    r: uint8(hex_nibble(h[0]) * 16 + hex_nibble(h[1])),
    g: uint8(hex_nibble(h[2]) * 16 + hex_nibble(h[3])),
    b: uint8(hex_nibble(h[4]) * 16 + hex_nibble(h[5])))

proc to_hex*(self: Color): string =
  const digits = "0123456789ABCDEF"
  result = newStringOfCap(6)
  for comp in [self.r, self.g, self.b]:
    result.add digits[int(comp shr 4)]
    result.add digits[int(comp and 0x0F)]

# --- palette access --------------------------------------------------------

proc count*(self: Palette): int = self.colors.len

proc valid_index*(self: Palette, index: int): bool =
  index >= PALETTE_MIN_INDEX and index <= self.colors.len

proc resolve*(self: Palette, index: int): Color =
  ## Palette index (1-based) -> Color; out-of-range -> OFF (black).
  if self.valid_index(index): self.colors[index - 1] else: OFF

proc value_to_color*(self: Palette, value: int, on_color, off_color: int): Color =
  ## The unified value->color rule (SPEC §4a). `value` is an incoming CC value.
  if value <= CC_OFF_SENTINEL: self.resolve(off_color)
  elif value >= CC_ON_SENTINEL: self.resolve(on_color)
  else: self.resolve(value)

proc with_floor*(self: Color): Color =
  ## An "off" color still wants a visible component (SPEC §7, hardware floor).
  ## Lifts a fully-black color to the minimum visible gray; leaves lit colors
  ## alone.
  if self.r == 0 and self.g == 0 and self.b == 0:
    self
  elif int(self.r) < OFF_COMPONENT_FLOOR and int(self.g) < OFF_COMPONENT_FLOOR and
      int(self.b) < OFF_COMPONENT_FLOOR:
    Color(r: OFF_COMPONENT_FLOOR, g: OFF_COMPONENT_FLOOR, b: OFF_COMPONENT_FLOOR)
  else:
    self

const GAMMA28* = [0'u8, 0, 0, 1, 3, 5, 9, 13, 20, 27, 37,
                  48, 61, 76, 94, 114, 137, 162, 190, 221, 255]
  ## 2.8-gamma LUT (matches the MAX firmware's LED curve). Indexed by the 5%
  ## brightness step (0,5,..,100 -> 0..20); value is the 0..255 output scale so
  ## perceived dimming is even and low settings stay usably lit.

proc gamma8*(percent: int): int =
  ## 2.8-gamma: brightness percent (0..100) -> 0..255 scale (rounds to 5% steps).
  int(GAMMA28[clamp(percent, 0, 100) div 5])

proc scale_brightness*(self: Color, percent: int): Color =
  ## Scale a color by a 0..100 brightness through the 2.8 gamma curve (SPEC §6/§7,
  ## MAX parity). Integer math, MCU-friendly. ROUNDS (+127) rather than truncating
  ## so the user's faint dim tell-tales (~4/255) survive well down the range
  ## instead of collapsing to 0 — matches CircuitPython's NeoPixel scaling on MAX.
  let g = gamma8(percent)
  Color(
    r: uint8((int(self.r) * g + 127) div 255),
    g: uint8((int(self.g) * g + 127) div 255),
    b: uint8((int(self.b) * g + 127) div 255))

# --- swatch display: color+brightness split (UI punch-list #1) -------------
# Dim palette entries are stored as near-black RGB, so in the picker they all
# read as black/brown. For the SCREEN swatch we decompose each color into a base
# hue (at full brightness) + a brightness level, then wash the swatch toward a
# light neutral by (1 - brightness): dim entries become distinguishable pastels,
# bright ones barely change, and a saturated outline shows the true hue. This is
# DISPLAY-ONLY — `resolve()` (the LED color) and the stored config are untouched.

const
  SWATCH_WASH*     = Color(r: 0xd8, g: 0xdd, b: 0xe6)  # light neutral dim swatches wash toward
  SWATCH_OFF_BG*   = Color(r: 0x26, g: 0x2c, b: 0x3a)  # the OFF/black slot's fill (a dark slate)
  SWATCH_OFF_EDGE* = Color(r: 0x44, g: 0x4c, b: 0x5c)

proc is_black(c: Color): bool = c.r == 0 and c.g == 0 and c.b == 0

proc decompose(c: Color): tuple[base: Color, bright: int] =
  ## base = hue at full brightness (max component scaled to 255); bright = 0..100.
  let m = int(max(c.r, max(c.g, c.b)))
  if m == 0: return (OFF, 0)
  (Color(r: uint8(int(c.r) * 255 div m),
         g: uint8(int(c.g) * 255 div m),
         b: uint8(int(c.b) * 255 div m)), m * 100 div 255)

proc mix(a, b: Color, t: int): Color =
  ## t in 0..100: 0 => a, 100 => b.
  let u = clamp(t, 0, 100)
  Color(r: uint8((int(a.r) * (100 - u) + int(b.r) * u) div 100),
        g: uint8((int(a.g) * (100 - u) + int(b.g) * u) div 100),
        b: uint8((int(a.b) * (100 - u) + int(b.b) * u) div 100))

proc swatch_color*(self: Palette, index: int): Color =
  ## Screen swatch fill (washed pastel for dim entries). Display-only.
  let c = self.resolve(index)
  if c.is_black: return SWATCH_OFF_BG
  let (base, bright) = decompose(c)
  mix(SWATCH_WASH, base, bright)      # bright=100 => base; low => mostly wash

proc swatch_edge*(self: Palette, index: int): Color =
  ## Saturated outline so even a washed swatch shows its true hue. Display-only.
  let c = self.resolve(index)
  if c.is_black: return SWATCH_OFF_EDGE
  decompose(c).base

# --- editing (SPEC §9g color-detail) ---------------------------------------

type RefShift* = object
  ## Describes how a palette edit moves indices, so the caller can fix up
  ## switch `on_color`/`off_color` references (SPEC §9g). After an insert at
  ## `pivot`, every ref `> pivot` gains `delta`. After a renumber-delete at
  ## `pivot`, refs `== pivot` become `cleared` and refs `> pivot` gain `delta`.
  pivot*: int
  delta*: int
  clear_at*: int  ## ref value that should be reset to `cleared` (or 0 = none)
  cleared*: int

proc append*(self: var Palette, color: Color): bool =
  ## Append a color (the "+" tile). Returns false at the 126 cap.
  if self.colors.len >= PALETTE_MAX_INDEX: return false
  self.colors.add color
  true

proc insert_after*(self: var Palette, index: int): RefShift =
  ## Insert a copy of color `index` right after it; colors after shift up one
  ## (SPEC §9g "Insert color after"). Returns the ref shift to apply, or a
  ## no-op shift (delta 0) when at the cap or index invalid.
  if self.colors.len >= PALETTE_MAX_INDEX or not self.valid_index(index):
    return RefShift(pivot: index, delta: 0)
  self.colors.insert(self.colors[index - 1], index) # insert at 0-based `index`
  RefShift(pivot: index, delta: 1)

proc delete_renumber*(self: var Palette, index: int): RefShift =
  ## Delete color `index`; colors after shift down one. Refs == index -> OFF
  ## (index 0 / cleared), refs > index -> -1 (SPEC §9g delete + renumber yes).
  if not self.valid_index(index):
    return RefShift(pivot: index, delta: 0)
  self.colors.delete(index - 1)
  RefShift(pivot: index, delta: -1, clear_at: index, cleared: 0)

proc delete_replace*(self: var Palette, index: int) =
  ## Delete without renumber: the slot just becomes OFF (SPEC §9g delete No).
  if self.valid_index(index):
    self.colors[index - 1] = OFF
