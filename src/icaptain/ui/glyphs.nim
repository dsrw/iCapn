## Small icons the fonts don't have, drawn once at compile time as 8-bit alpha
## masks (LVGL's A8 images, colored when drawn). Kept packed (`pack`): most of
## an icon is clear or solid, so runs of those are a value and a length, the
## edges' antialiased pixels themselves; `mask_pixels` gives them back as they
## were (the image made from them on first use: `scene.alpha_image`).
##
## The turning arrows: knob editing's two arrow switches turn the value down
## (↺, counter-clockwise) and up (↻, clockwise). The stock symbol font has a
## clockwise arrow but no counter-clockwise one, so both are drawn here: a
## ring open at the top with an arrowhead pointing into the gap, the
## counter-clockwise one the mirror of the other.

import std/math

const
  TURN_PX* = 18          ## the arrows are TURN_PX x TURN_PX
  TURN_RADIUS = 6.0      ## the ring's center line
  TURN_STROKE = 2.2      ## the ring's thickness
  TURN_HEAD = -78.0      ## where the head starts, in degrees (0 = right, clockwise on screen)
  TURN_SPAN = 286.0      ## the ring, from its tail clockwise to the head
  HEAD_LEN = 4.6         ## the arrowhead's length, along the ring
  HEAD_HALF = 3.7        ## ... and half its width
  SAMPLES = 8            ## per side of a pixel, for antialiasing

type AlphaMask* = array[TURN_PX * TURN_PX, uint8]

func pack(mask: open_array[uint8]): seq[uint8] =
  ## A mask packed: a run of clear (0) or solid (255) pixels as that value then
  ## the run's length (1..255); any other pixel as itself.
  var k = 0
  while k < mask.len:
    let a = mask[k]
    if a == 0'u8 or a == 255'u8:
      var n = 1
      while k + n < mask.len and mask[k + n] == a and n < 255: inc n
      result.add a
      result.add uint8(n)
      k += n
    else:
      result.add a
      inc k

iterator mask_pixels*(packed: open_array[uint8]): uint8 =
  ## A packed mask's pixels, in order (row by row).
  var k = 0
  while k < packed.len:
    let a = packed[k]
    if a == 0'u8 or a == 255'u8:
      for _ in 1 .. int(packed[k + 1]): yield a
      k += 2
    else:
      yield a
      inc k

func covered(x, y: float): bool =
  ## Is the point (pixel units, y down) on the clockwise arrow?
  let c = TURN_PX / 2
  let cy = c + 1.0             # the head reaches higher than the ring's bottom
  let dx = x - c
  let dy = y - cy
  # The ring: within the stroke, and between the tail and the head.
  let r = sqrt(dx * dx + dy * dy)
  if abs(r - TURN_RADIUS) <= TURN_STROKE / 2:
    let a = arctan2(dy, dx).rad_to_deg
    let tail = TURN_HEAD - TURN_SPAN
    let along = floor_mod(a - tail, 360.0)
    if along <= TURN_SPAN: return true
  # The head: a triangle whose base sits on the ring's end, pointing along it.
  let h = TURN_HEAD.deg_to_rad
  let bx = c + TURN_RADIUS * cos(h)
  let by = cy + TURN_RADIUS * sin(h)
  let tx = -sin(h)             # the clockwise tangent there
  let ty = cos(h)
  let px = x - bx
  let py = y - by
  let fwd = px * tx + py * ty      # distance ahead of the base
  let side = px * (-ty) + py * tx  # distance off the tangent
  fwd >= 0 and fwd <= HEAD_LEN and abs(side) <= HEAD_HALF * (1 - fwd / HEAD_LEN)

func turn_arrow(clockwise: bool): AlphaMask =
  for row in 0 ..< TURN_PX:
    for col in 0 ..< TURN_PX:
      var hits = 0
      for sy in 0 ..< SAMPLES:
        for sx in 0 ..< SAMPLES:
          var x = float(col) + (float(sx) + 0.5) / SAMPLES
          let y = float(row) + (float(sy) + 0.5) / SAMPLES
          if not clockwise: x = TURN_PX.float - x
          if covered(x, y): inc hits
      result[row * TURN_PX + col] = uint8((hits * 255 + SAMPLES * SAMPLES div 2) div (SAMPLES * SAMPLES))

const
  TURN_CLOCKWISE* = pack(turn_arrow(true))         ## ↻: the value up (packed)
  TURN_COUNTER_CLOCKWISE* = pack(turn_arrow(false)) ## ↺: the value down (packed)

# --- a knob: the ring a switch held toward knob editing shows -------------------
# A knob seen from above: a disc with a pointer slot (at about one o'clock), and
# a scale of ticks around it, open at the bottom as on a real knob.

const
  KNOB_PX* = 44          ## the knob is KNOB_PX x KNOB_PX
  KNOB_BODY = 13.0       ## the disc's radius
  KNOB_POINTER = -60.0   ## the pointer, in degrees (0 = right, clockwise on screen)
  KNOB_POINTER_FROM = 3.0 ## ...from this far out from the center to the edge
  KNOB_POINTER_HALF = 1.8 ## ...and half its width
  KNOB_TICK_IN = 16.5    ## the scale's ticks run from here...
  KNOB_TICK_OUT = 20.5   ## ...to here
  KNOB_TICK_HALF = 1.25
  KNOB_TICKS = 7         ## from 135 degrees clockwise round to 405, the gap at the bottom

type KnobMask* = array[KNOB_PX * KNOB_PX, uint8]

func off_ray(dx, dy, deg: float): tuple[along, side: float] =
  ## Where (dx, dy) is against a ray from the center at `deg`.
  let a = deg.deg_to_rad
  (dx * cos(a) + dy * sin(a), abs(-dx * sin(a) + dy * cos(a)))

func knob_covered(x, y: float): bool =
  let c = KNOB_PX / 2
  let dx = x - c
  let dy = y - c
  let r = sqrt(dx * dx + dy * dy)
  if r <= KNOB_BODY:
    let (along, side) = off_ray(dx, dy, KNOB_POINTER)
    return not (along >= KNOB_POINTER_FROM and side <= KNOB_POINTER_HALF)
  if r >= KNOB_TICK_IN and r <= KNOB_TICK_OUT:
    for k in 0 ..< KNOB_TICKS:
      let (along, side) = off_ray(dx, dy, 135.0 + 270.0 * float(k) / float(KNOB_TICKS - 1))
      if along > 0 and side <= KNOB_TICK_HALF: return true
  false

func knob_mask(): KnobMask =
  for row in 0 ..< KNOB_PX:
    for col in 0 ..< KNOB_PX:
      var hits = 0
      for sy in 0 ..< SAMPLES:
        for sx in 0 ..< SAMPLES:
          if knob_covered(float(col) + (float(sx) + 0.5) / SAMPLES,
                          float(row) + (float(sy) + 0.5) / SAMPLES): inc hits
      result[row * KNOB_PX + col] = uint8((hits * 255 + SAMPLES * SAMPLES div 2) div (SAMPLES * SAMPLES))

const KNOB_ICON* = pack(knob_mask())  ## the knob, as an alpha mask (packed)

static:
  # Packed and given back, every pixel as it was.
  for (mask, packed) in [(@(turn_arrow(true)), TURN_CLOCKWISE), (@(turn_arrow(false)), TURN_COUNTER_CLOCKWISE),
                         (@(knob_mask()), KNOB_ICON)]:
    var back: seq[uint8]
    for a in mask_pixels(packed): back.add a
    do_assert back == mask
