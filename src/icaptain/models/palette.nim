## The colour palette and how a colour is shown at a brightness.
##
## The palette holds colours only: each is a hue at full brightness. A palette
## index is the number shown in the UI, 1..126
## (`PALETTE_MIN_INDEX`..`PALETTE_MAX_INDEX`); 0 is "none". There's no black
## entry: dark is brightness 0, or no colour.
##
## Brightness belongs to where a colour is used (`Shade`): a switch lit is its
## colour at 100%, unlit at the rig's unlit brightness (10% unless the rig or
## the switch says otherwise). A rules program's colours carry their brightness
## the same way (`pack_look`).
##
import ../core

type
  Color* = object
    ## 24-bit RGB. Serialized as an "RRGGBB" hex string (SPEC §3a).
    r*, g*, b*: uint8

  Palette* = object
    colors*: seq[Color]  ## hues at full brightness; logical indices 1..len, len <= PALETTE_MAX_INDEX

  Shade* = object
    ## A palette colour as it's shown: at a brightness.
    color*: int   ## palette index 1..; 0 = none (dark)
    level*: int   ## brightness, 0..100 percent; 0 = dark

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
  const DIGITS = "0123456789ABCDEF"
  result = new_string_of_cap(6)
  for comp in [self.r, self.g, self.b]:
    result.add DIGITS[int(comp shr 4)]
    result.add DIGITS[int(comp and 0x0F)]

# --- brightness ------------------------------------------------------------

proc is_black(c: Color): bool = c.r == 0 and c.g == 0 and c.b == 0

const
  FULL_LEVEL* = 100
  DEFAULT_UNLIT_LEVEL* = 10 ## a rig's unlit brightness unless it says otherwise
  LEVEL_STEPS* = [1, 2, 3, 5, 10, 15, 20, 25, 30, 40, 50, 60, 70, 80, 90, 100]
    ## the brightnesses the pedal's menus step through

proc step_level*(level, dir: int, lo = 1): int =
  ## The next brightness in `LEVEL_STEPS` up or down (from `lo`, which may be
  ## 0 for "dark"), from wherever `level` is.
  if dir > 0:
    if level < lo: return lo
    for v in LEVEL_STEPS:
      if v > level: return v
    FULL_LEVEL
  else:
    var best = lo
    for v in LEVEL_STEPS:
      if v < level and v >= lo: best = v
    if level <= lo: lo else: best

proc scale_linear*(c: Color, pct: int): Color =
  ## Linear per-component scale by 0..100. The GLOBAL display brightness goes
  ## through the gamma curve separately (scale_brightness).
  let p = clamp(pct, 0, 100)
  Color(r: uint8(int(c.r) * p div 100),
        g: uint8(int(c.g) * p div 100),
        b: uint8(int(c.b) * p div 100))

proc scale_kept(c: Color, num, den: int): Color =
  ## Each channel times num/den, rounded to the nearest (not down: a faint
  ## colour's lesser channels, half a step or more, stay in it, so it keeps its
  ## hue), and the colour's main channels (a quarter of the strongest or more)
  ## at least 1, so a faint colour stays lit. The one rounding rule for both an
  ## unlit level and the pedal's brightness: lit and unlit stay alike at any.
  if num <= 0: return Color()
  let top = max(int(c.r), max(int(c.g), int(c.b)))
  proc one(v: uint8): uint8 =
    let x = (int(v) * num + den div 2) div den
    if v == 0 or int(v) * 4 < top: uint8(x) else: uint8(max(1, x))
  Color(r: one(c.r), g: one(c.g), b: one(c.b))

proc scale_floored*(c: Color, pct: int): Color =
  ## Scale by 0..100 (`scale_kept`: rounded, the main channels kept lit; 0% is dark).
  scale_kept(c, clamp(pct, 0, 100), 100)

proc shade*(color: int, level = FULL_LEVEL): Shade = Shade(color: color, level: clamp(level, 0, 100))

proc dark*(s: Shade): bool = s.color <= 0 or s.level <= 0

# --- a rules program's colours: RGB with a brightness ------------------------
# A program colour is an int: 0xRRGGBB in the low 24 bits and (100 - brightness)
# above them, so a plain RGB is at full brightness ("RRGGBB/40" in a tree).

proc pack_look*(rgb, level: int): int = (rgb and 0xFFFFFF) or ((100 - clamp(level, 0, 100)) shl 24)
proc look_rgb*(v: int): int = v and 0xFFFFFF
proc look_level*(v: int): int = 100 - clamp((v shr 24) and 0x7F, 0, 100)
proc rgb_color*(v: int): Color =
  Color(r: uint8((v shr 16) and 0xFF), g: uint8((v shr 8) and 0xFF), b: uint8(v and 0xFF))
proc color_rgb*(c: Color): int = (int(c.r) shl 16) or (int(c.g) shl 8) or int(c.b)

proc look_text*(v: int): string =
  ## "RRGGBB", or "RRGGBB/NN" below full brightness (as a tree writes it).
  const DIGITS = "0123456789ABCDEF"
  let x = look_rgb(v)
  for k in countdown(5, 0): result.add DIGITS[(x shr (4 * k)) and 0xF]
  let l = look_level(v)
  if l < FULL_LEVEL: result.add "/" & $l

# --- palette access --------------------------------------------------------

proc count*(self: Palette): int = self.colors.len

proc valid_index*(self: Palette, index: int): bool =
  index >= PALETTE_MIN_INDEX and index <= self.colors.len

proc hue*(self: Palette, index: int): Color =
  ## The colour at full brightness; out of range: black.
  if self.valid_index(index): self.colors[index - 1] else: OFF

proc set_hue*(self: var Palette, index: int, c: Color) =
  if self.valid_index(index): self.colors[index - 1] = c

proc look*(self: Palette, s: Shade): int =
  ## A shade as a program colour (RGB + brightness).
  if s.dark: 0 else: pack_look(color_rgb(self.hue(s.color)), s.level)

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
  ## MAX parity). Integer math, MCU-friendly. Rounded as an unlit level is
  ## (`scale_kept`): a faint colour (a switch unlit at 1%) stays lit, in its hue
  ## (its main channels kept, not every channel: a lesser one held at 1 would
  ## tint it), at any brightness.
  scale_kept(self, gamma8(percent), 255)

const LED_GAMMA = block:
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

const LED_SEEN = block:
  ## The inverse of LED_GAMMA: an LED's output back to the colour it shows, so a
  ## picture of the LEDs (the editor's pedal) reads as they look, not as dark as
  ## their duty cycle.
  var t: array[256, uint8]
  var x = 0
  for o in 0 .. 255:
    while x < 255 and int(LED_GAMMA[x + 1]) <= o: inc x
    t[o] = uint8(x)
  t

proc led_seen*(c: Color): Color =
  ## How an LED output (`led_of`, scaled by the pedal's brightness) looks, as
  ## a colour to draw: the LED gamma undone. The blue trim is left in.
  Color(r: LED_SEEN[int(c.r)], g: LED_SEEN[int(c.g)], b: LED_SEEN[int(c.b)])

const LED_BLUE_TRIM = 3   # 0..10: saturation-aware blue trim strength (3 = 30%)

proc led_correct*(self: Color): Color =
  ## WS2812 output correction (output-only; stored colours stay sRGB):
  ##  1. per-channel gamma (LED_GAMMA) to undo the strip's linear PWM, and
  ##  2. a saturation-aware blue trim — pull blue toward the pixel's MIN channel by
  ##     LED_BLUE_TRIM. That's zero when blue ~= the other channels (greys, white
  ##     stay neutral) but tames blue on blue-forward colors (e.g. the #00FF6B
  ##     teal still read a touch too blue even after gamma). Knob: LED_BLUE_TRIM.
  let r = int(LED_GAMMA[int(self.r)])
  let g = int(LED_GAMMA[int(self.g)])
  var b = int(LED_GAMMA[int(self.b)])
  let m = min(r, min(g, b))
  b = m + (b - m) * (10 - LED_BLUE_TRIM) div 10
  Color(r: uint8(r), g: uint8(g), b: uint8(b))

proc led_of*(base: Color, level: int): Color =
  ## LED output: gamma-correct the full hue, then dim it linearly by the
  ## brightness, floored so a faint colour stays lit. Doing it in this order
  ## keeps low brightnesses proportional (10% of a bright hue stays visible)
  ## instead of the gamma squaring tiny channels to 0. Global display brightness
  ## is applied on top. Output-only; the screen uses `screen_of`.
  if base.is_black or level <= 0: return OFF
  scale_floored(base.led_correct, level)

proc led_of*(self: Palette, s: Shade): Color =
  if s.dark: OFF else: led_of(self.hue(s.color), s.level)

proc led_of_look*(v: int): Color = led_of(rgb_color(v), look_level(v))

# --- the screen ----------------------------------------------------------------
# Swatches show the hue itself. A colour at a brightness below full (a switch
# unlit) is drawn dimmed only modestly, floored well above black, so it stays
# clearly coloured on the screen; LED output (led_of) is separate.

const
  SCREEN_FLOOR_PCT = 25   # the fill of a faint colour (% of its hue)
  SCREEN_TOP_PCT   = 88   # just under full; full jumps to 100 so lit pops
  SWATCH_OFF_BG*   = Color(r: 0x26, g: 0x2c, b: 0x3a)  # an empty slot's fill (a dark slate)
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

const BLUE_LIFT = block:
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
  Color(r: c.r, g: c.g, b: BLUE_LIFT[int(c.b)])

proc shown_of*(base: Color, level: int): Color =
  ## A colour at a brightness as it's drawn: dimmed modestly and floored well
  ## above black. The screen adds its blue lift (`screen_of`); the editor
  ## draws this as it is.
  if base.is_black or level <= 0: return OFF
  if level >= FULL_LEVEL: return base
  scale_linear(base, SCREEN_FLOOR_PCT + (SCREEN_TOP_PCT - SCREEN_FLOOR_PCT) * level div 100)

proc shown_of*(self: Palette, s: Shade): Color =
  if s.dark: OFF else: shown_of(self.hue(s.color), s.level)

proc screen_of*(base: Color, level: int): Color =
  ## How the screen draws a colour at a brightness: `shown_of` with the LCD's
  ## blue lift.
  let c = shown_of(base, level)
  if c.is_black: OFF else: lift_blue(c)

proc screen_of*(self: Palette, s: Shade): Color =
  if s.dark: OFF else: screen_of(self.hue(s.color), s.level)

proc screen_of_look*(v: int): Color = screen_of(rgb_color(v), look_level(v))

proc swatch_color*(self: Palette, index: int): Color =
  ## A palette swatch's fill: the hue (an empty slot: the slate).
  if not self.valid_index(index): return SWATCH_OFF_BG
  let c = self.colors[index - 1]
  if c.is_black: OFF else: lift_blue(c)

proc swatch_edge*(self: Palette, index: int): Color =
  ## The outline: the hue, so a black colour still shows its slot.
  if not self.valid_index(index): return SWATCH_OFF_EDGE
  let c = self.colors[index - 1]
  if c.is_black: SWATCH_OFF_EDGE else: lift_blue(c)

# --- editing (SPEC §9g color-detail) ---------------------------------------

type RefShift* = object
  ## Describes how a palette edit moves indices, so the caller can fix up
  ## switch `color`/`unlit_color` references (SPEC §9g). After an insert at
  ## `pivot`, every ref `> pivot` gains `delta`. After a renumber-delete at
  ## `pivot`, refs `== pivot` become `cleared` and refs `> pivot` gain `delta`.
  pivot*: int
  delta*: int
  clear_at*: int  ## ref value that should be reset to `cleared` (or 0 = none)
  cleared*: int

proc append*(self: var Palette, c: Color): bool =
  ## Append a colour (the "+" tile). Returns false at the 126 cap.
  if self.colors.len >= PALETTE_MAX_INDEX: return false
  self.colors.add c
  true

proc insert_after*(self: var Palette, index: int): RefShift =
  ## Insert a copy of entry `index` right after it; entries after shift up one
  ## (SPEC §9g "Insert color after"). Returns the ref shift to apply, or a
  ## no-op shift (delta 0) when at the cap or index invalid.
  if self.colors.len >= PALETTE_MAX_INDEX or not self.valid_index(index):
    return RefShift(pivot: index, delta: 0)
  self.colors.insert(self.colors[index - 1], index) # insert at 0-based `index`
  RefShift(pivot: index, delta: 1)

proc delete_renumber*(self: var Palette, index: int): RefShift =
  ## Delete entry `index`; entries after shift down one. Refs == index -> OFF
  ## (index 0 / cleared), refs > index -> -1 (SPEC §9g delete + renumber yes).
  if not self.valid_index(index):
    return RefShift(pivot: index, delta: 0)
  self.colors.delete(index - 1)
  RefShift(pivot: index, delta: -1, clear_at: index, cleared: 0)

proc delete_replace*(self: var Palette, index: int) =
  ## Delete without renumber: the slot just becomes black (SPEC §9g delete No).
  if self.valid_index(index):
    self.colors[index - 1] = OFF
