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

  PaletteEntry* = object
    ## A palette slot = a base hue at FULL brightness (what the hex editor shows
    ## and a color picker produces) plus a per-entry brightness 0..100. The LED
    ## color is the base scaled by brightness; the stored hex never bakes in the
    ## dimming, so "dim red" and "bright red" share a hex and differ only in
    ## brightness (SPEC §7, UI punch-list #1).
    base*: Color
    level*: uint8       ## brightness level 0..10 (0 = off, 10 = full)

  Palette* = object
    entries*: seq[PaletteEntry] ## logical indices 1..len, len <= PALETTE_MAX_INDEX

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

# --- entries: base hue + brightness ----------------------------------------

proc is_black(c: Color): bool = c.r == 0 and c.g == 0 and c.b == 0

const MAX_LEVEL* = 10

proc scale_linear*(c: Color, pct: int): Color =
  ## Linear per-component scale by 0..100. The GLOBAL display brightness goes
  ## through the gamma curve separately (scale_brightness).
  let p = clamp(pct, 0, 100)
  Color(r: uint8(int(c.r) * p div 100),
        g: uint8(int(c.g) * p div 100),
        b: uint8(int(c.b) * p div 100))

proc level_pct*(level: int): int =
  ## Per-entry brightness curve: a 0..10 level maps to a linear scale percent of
  ## level^2 — i.e. a gamma-2 ramp (perceptually even steps). Level 0 = off (0%),
  ## level 1 = 1% (what "dim" was before the split), level 10 = 100% (full base).
  let l = clamp(level, 0, MAX_LEVEL)
  l * l

proc entry*(base: Color, level: int = MAX_LEVEL): PaletteEntry =
  PaletteEntry(base: base, level: uint8(clamp(level, 0, MAX_LEVEL)))

proc baked*(c: Color): PaletteEntry =
  ## Decompose an authored/legacy BAKED color into base hue (full brightness) +
  ## the nearest 0..10 brightness level, so base scaled by that level's gamma
  ## reproduces the original LED color as closely as 10 levels allow. Max
  ## component m => base scaled up by 255/m; level = nearest l with l^2% of 255 ~ m.
  let m = int(max(c.r, max(c.g, c.b)))
  if m == 0: return PaletteEntry(base: OFF, level: 0)
  let base = Color(r: uint8(int(c.r) * 255 div m),
                   g: uint8(int(c.g) * 255 div m),
                   b: uint8(int(c.b) * 255 div m))
  var best = 1
  var bestd = 10_000
  for l in 1 .. MAX_LEVEL:
    let d = abs(level_pct(l) * 255 div 100 - m)
    if d < bestd: bestd = d; best = l
  PaletteEntry(base: base, level: uint8(best))

proc level_from_pct*(pct: int): int =
  ## Migrate an old 0..100 linear brightness percent to the nearest 0..10 level.
  if pct <= 0: return 0
  var best = 1
  var bestd = 10_000
  for l in 1 .. MAX_LEVEL:
    let d = abs(level_pct(l) - clamp(pct, 0, 100))
    if d < bestd: bestd = d; best = l
  best

# --- palette access --------------------------------------------------------

proc count*(self: Palette): int = self.entries.len

proc valid_index*(self: Palette, index: int): bool =
  index >= PALETTE_MIN_INDEX and index <= self.entries.len

proc resolve*(self: Palette, index: int): Color =
  ## Palette index (1-based) -> LED Color (base scaled by brightness); out-of-range
  ## -> OFF (black).
  if self.valid_index(index):
    let e = self.entries[index - 1]
    scale_linear(e.base, level_pct(int(e.level)))
  else: OFF

proc base_of*(self: Palette, index: int): Color =
  ## The slot's base hue (full brightness) — what the hex editor shows/edits.
  if self.valid_index(index): self.entries[index - 1].base else: OFF

proc level_of*(self: Palette, index: int): int =
  ## The slot's 0..10 brightness level.
  if self.valid_index(index): int(self.entries[index - 1].level) else: 0

proc set_base*(self: var Palette, index: int, c: Color) =
  if self.valid_index(index): self.entries[index - 1].base = c

proc set_level*(self: var Palette, index: int, level: int) =
  if self.valid_index(index): self.entries[index - 1].level = uint8(clamp(level, 0, MAX_LEVEL))

proc value_to_color*(self: Palette, value: int, on_color, off_color: int): Color =
  ## The unified value->color rule (SPEC §4a). `value` is an incoming CC value.
  if value <= CC_OFF_SENTINEL: self.resolve(off_color)
  elif value >= CC_ON_SENTINEL: self.resolve(on_color)
  else: self.resolve(value)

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

const LedGamma = block:
  ## Per-channel gamma (~2.3, a 7:3 blend of v^2 and v^3) applied to the WS2812
  ## output. The strip is LINEAR PWM, but hex colors are sRGB, so sending raw
  ## values drives mid-level channels far too bright — e.g. #00FF6B's blue (107 ->
  ## 42% duty) read like #00FFEE on the LEDs. This pulls mids down (107 -> ~36) to
  ## match the intended color, while 0 and 255 stay put (pure colors + white
  ## unchanged). The exponent is the knob: more blend toward v^3 = stronger cut.
  var t: array[256, uint8]
  for v in 0 .. 255:
    let g2 = v * v div 255             # gamma 2.0
    let g3 = v * v * v div (255 * 255) # gamma 3.0
    t[v] = uint8((7 * g2 + 3 * g3) div 10)  # ~gamma 2.3
  t

const LED_BLUE_TRIM = 3   # 0..10: saturation-aware blue trim strength (3 = 30%)

proc led_correct*(self: Color): Color =
  ## WS2812 output correction (output-only; stored colors / `resolve()` stay sRGB):
  ##  1. per-channel gamma (LedGamma) to undo the strip's linear PWM, and
  ##  2. a saturation-aware blue trim — pull blue toward the pixel's MIN channel by
  ##     LED_BLUE_TRIM. That's zero when blue ~= the other channels (greys, white
  ##     stay neutral) but tames blue on blue-forward colors (e.g. the #00FF6B
  ##     teal still read a touch too blue even after gamma). Knob: LED_BLUE_TRIM.
  let r = int(LedGamma[int(self.r)])
  let g = int(LedGamma[int(self.g)])
  var b = int(LedGamma[int(self.b)])
  let m = min(r, min(g, b))
  b = m + (b - m) * (10 - LED_BLUE_TRIM) div 10
  Color(r: uint8(r), g: uint8(g), b: uint8(b))

proc resolve_led*(self: Palette, index: int): Color =
  ## LED output color: gamma-correct the FULL base hue, then apply the per-entry
  ## brightness level as a LINEAR dim. Doing it in this order keeps low levels
  ## proportional (level 3 of a bright hue stays visible) instead of the gamma
  ## squaring the already-tiny dimmed channels to 0. Global display brightness is
  ## applied on top by the engine. Output-only; `resolve` stays sRGB for the LCD.
  if not self.valid_index(index): return OFF
  let e = self.entries[index - 1]
  scale_linear(e.base.led_correct, level_pct(int(e.level)))

# --- swatch display (UI punch-list #1) -------------------------------------
# The picker swatch is drawn from the entry's base hue, dimmed only modestly by
# brightness (floored well above black) so dim entries stay clearly COLORED and
# distinguishable from bright ones — not near-black (the original problem) and
# not washed-out white (the first attempt). A saturated outline shows the exact
# base hue on every swatch. Display-only; LED output (resolve) is separate.

const
  SWATCH_FLOOR_PCT = 25   # level-1 swatch fill (% of base hue), everywhere a palette colour is drawn
  SWATCH_TOP_PCT   = 88   # level-9 swatch fill; level 10 jumps to 100 so full pops
  SWATCH_OFF_BG*   = Color(r: 0x26, g: 0x2c, b: 0x3a)  # the OFF/black slot's fill (a dark slate)
  SWATCH_OFF_EDGE* = Color(r: 0x44, g: 0x4c, b: 0x5c)

proc int_sqrt(n: int): int =
  ## Integer square root (VM-safe, so the LUT below is a compile-time const).
  if n <= 0: return 0
  var x = n
  var y = (x + 1) div 2
  while y < x:
    x = y
    y = (x + n div x) div 2
  x

const BlueLift = block:
  ## DISPLAY-ONLY gentle blue-channel lift for swatches (~gamma 0.85, as
  ## (sqrt(b)+3*b)/4). The LCD under-shows blue only a little, so this is a small
  ## nudge (107 -> ~121; 0 stays 0, 255 stays 255) — the heavy lifting for color
  ## accuracy is now the LED gamma correction (led_correct), not this. Swatches
  ## only — never the LEDs or stored config.
  var t: array[256, uint8]
  for b in 0 .. 255:
    t[b] = uint8(clamp((int_sqrt(b * 255) + 3 * b) div 4, 0, 255))  # ~ b^0.85
  t

proc lift_blue(c: Color): Color =
  Color(r: c.r, g: c.g, b: BlueLift[int(c.b)])

proc swatch_color*(self: Palette, index: int): Color =
  ## Screen swatch fill. A black entry (#000000) and any slot at level 0 both
  ## render as FULL BLACK; the outline distinguishes them (grey ring = a truly
  ## black color, colored ring = a color turned off). Levels 1..9 ramp across
  ## SWATCH_FLOOR_PCT..SWATCH_TOP_PCT; level 10 jumps to full base, so full
  ## brightness reads distinctly from level 9.
  if not self.valid_index(index): return SWATCH_OFF_BG
  let e = self.entries[index - 1]
  if e.base.is_black or e.level == 0: return OFF      # true black fill
  if int(e.level) >= MAX_LEVEL: return lift_blue(e.base)  # full
  lift_blue(scale_linear(e.base,
    SWATCH_FLOOR_PCT + (SWATCH_TOP_PCT - SWATCH_FLOOR_PCT) * (int(e.level) - 1) div (MAX_LEVEL - 2)))

proc swatch_edge*(self: Palette, index: int): Color =
  ## Saturated outline = the exact base hue, so the true color reads at a glance.
  if not self.valid_index(index): return SWATCH_OFF_EDGE
  let e = self.entries[index - 1]
  if e.base.is_black: return SWATCH_OFF_EDGE
  lift_blue(e.base)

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

proc append*(self: var Palette, e: PaletteEntry): bool =
  ## Append an entry (the "+" tile). Returns false at the 126 cap.
  if self.entries.len >= PALETTE_MAX_INDEX: return false
  self.entries.add e
  true

proc insert_after*(self: var Palette, index: int): RefShift =
  ## Insert a copy of entry `index` right after it; entries after shift up one
  ## (SPEC §9g "Insert color after"). Returns the ref shift to apply, or a
  ## no-op shift (delta 0) when at the cap or index invalid.
  if self.entries.len >= PALETTE_MAX_INDEX or not self.valid_index(index):
    return RefShift(pivot: index, delta: 0)
  self.entries.insert(self.entries[index - 1], index) # insert at 0-based `index`
  RefShift(pivot: index, delta: 1)

proc delete_renumber*(self: var Palette, index: int): RefShift =
  ## Delete entry `index`; entries after shift down one. Refs == index -> OFF
  ## (index 0 / cleared), refs > index -> -1 (SPEC §9g delete + renumber yes).
  if not self.valid_index(index):
    return RefShift(pivot: index, delta: 0)
  self.entries.delete(index - 1)
  RefShift(pivot: index, delta: -1, clear_at: index, cleared: 0)

proc delete_replace*(self: var Palette, index: int) =
  ## Delete without renumber: the slot just becomes OFF (SPEC §9g delete No).
  if self.valid_index(index):
    self.entries[index - 1] = entry(OFF)
