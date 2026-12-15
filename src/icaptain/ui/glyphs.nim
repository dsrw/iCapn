## Small icons the fonts don't have, drawn once at compile time as 8-bit alpha
## masks (LVGL's A8 images, coloured when drawn).
##
## The turning arrows: knob editing's two arrow switches turn the value down
## (↺, counter-clockwise) and up (↻, clockwise). The stock symbol font has a
## clockwise arrow but no counter-clockwise one, so both are drawn here: a
## ring open at the top with an arrowhead pointing into the gap, the
## counter-clockwise one the mirror of the other.

import std/math

const
  TurnPx* = 18           ## the arrows are TurnPx x TurnPx
  TurnRadius = 6.0       ## the ring's centre line
  TurnStroke = 2.2       ## the ring's thickness
  TurnHead = -78.0       ## where the head starts, in degrees (0 = right, clockwise on screen)
  TurnSpan = 286.0       ## the ring, from its tail clockwise to the head
  HeadLen = 4.6          ## the arrowhead's length, along the ring
  HeadHalf = 3.7         ## ... and half its width
  Samples = 8            ## per side of a pixel, for antialiasing

type AlphaMask* = array[TurnPx * TurnPx, uint8]

func covered(x, y: float): bool =
  ## Is the point (pixel units, y down) on the clockwise arrow?
  let c = TurnPx / 2
  let cy = c + 1.0             # the head reaches higher than the ring's bottom
  let dx = x - c
  let dy = y - cy
  # The ring: within the stroke, and between the tail and the head.
  let r = sqrt(dx * dx + dy * dy)
  if abs(r - TurnRadius) <= TurnStroke / 2:
    let a = arctan2(dy, dx).radToDeg
    let tail = TurnHead - TurnSpan
    let along = floor_mod(a - tail, 360.0)
    if along <= TurnSpan: return true
  # The head: a triangle whose base sits on the ring's end, pointing along it.
  let h = TurnHead.degToRad
  let bx = c + TurnRadius * cos(h)
  let by = cy + TurnRadius * sin(h)
  let tx = -sin(h)             # the clockwise tangent there
  let ty = cos(h)
  let px = x - bx
  let py = y - by
  let fwd = px * tx + py * ty      # distance ahead of the base
  let side = px * (-ty) + py * tx  # distance off the tangent
  fwd >= 0 and fwd <= HeadLen and abs(side) <= HeadHalf * (1 - fwd / HeadLen)

func turn_arrow(clockwise: bool): AlphaMask =
  for row in 0 ..< TurnPx:
    for col in 0 ..< TurnPx:
      var hits = 0
      for sy in 0 ..< Samples:
        for sx in 0 ..< Samples:
          var x = float(col) + (float(sx) + 0.5) / Samples
          let y = float(row) + (float(sy) + 0.5) / Samples
          if not clockwise: x = TurnPx.float - x
          if covered(x, y): inc hits
      result[row * TurnPx + col] = uint8((hits * 255 + Samples * Samples div 2) div (Samples * Samples))

const
  TurnClockwise* = turn_arrow(true)          ## ↻: the value up
  TurnCounterClockwise* = turn_arrow(false)  ## ↺: the value down
