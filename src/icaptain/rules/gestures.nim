## Switch edges -> the DSL's gestures (`dsl/schema.md` §5): press, release,
## hold after `hold_ms` with the switch still down, and double-tap.
##
## A switch with a double-tap handler gets its press held back until the
## double-tap window passes without a second press; a second press inside the
## window fires double-tap instead. Releases pair with presses: a release
## whose press was held back is held back with it, and the release after a
## double-tap is dropped. Switches without double-tap get press at once.
##
## Pure (times are passed in), so it runs the same on the host and the pedal.

const DOUBLETAP_MS* = 300

type
  Gesture* = enum G_PRESS, G_RELEASE, G_HOLD, G_DOUBLETAP

  GestureEvent* = object
    switch*: int
    gesture*: Gesture

  SwitchTrack = object
    has_doubletap: bool
    down: bool
    down_at: int64
    hold_fired: bool
    waiting: bool        ## press held back for the double-tap window
    wait_from: int64
    released_early: bool ## ...and released while held back
    pressed: bool        ## a press went out and its release hasn't
    swallow: bool        ## this press was a double-tap: no press/release/hold

  Gestures* = object
    hold_ms*: int
    sw: seq[SwitchTrack]

proc init*(_: type Gestures, switches: int, hold_ms = 2000): Gestures =
  Gestures(hold_ms: hold_ms, sw: new_seq[SwitchTrack](switches))

proc set_doubletap*(self: var Gestures, i: int, on: bool) =
  if i >= 0 and i < self.sw.len: self.sw[i].has_doubletap = on

proc fire(out_events: var seq[GestureEvent], i: int, g: Gesture) =
  out_events.add GestureEvent(switch: i, gesture: g)

proc edge*(self: var Gestures, i: int, down: bool, now: int64,
           out_events: var seq[GestureEvent]) =
  ## A debounced edge on switch i.
  if i < 0 or i >= self.sw.len: return
  template t: untyped = self.sw[i]
  if down == t.down: return
  t.down = down
  if down:
    t.down_at = now
    t.hold_fired = false
    t.swallow = false
    if t.waiting:                       # second press inside the window
      t.waiting = false
      t.swallow = true
      out_events.fire(i, G_DOUBLETAP)
    elif t.has_doubletap:
      t.waiting = true
      t.wait_from = now
      t.released_early = false
    else:
      t.pressed = true
      out_events.fire(i, G_PRESS)
  else:
    if t.waiting:
      t.released_early = true           # release goes out with the press
    elif t.pressed:
      t.pressed = false
      out_events.fire(i, G_RELEASE)

proc tick*(self: var Gestures, now: int64, out_events: var seq[GestureEvent]) =
  ## Fire what time has made due: held-back presses, holds.
  for i in 0 ..< self.sw.len:
    template t: untyped = self.sw[i]
    if t.waiting and now - t.wait_from >= DOUBLETAP_MS:
      t.waiting = false
      t.pressed = true
      out_events.fire(i, G_PRESS)
      if t.released_early:
        t.pressed = false
        out_events.fire(i, G_RELEASE)
    if t.down and t.pressed and not t.hold_fired and not t.swallow and
        now - t.down_at >= self.hold_ms:
      t.hold_fired = true
      out_events.fire(i, G_HOLD)

proc hold_from*(self: Gestures, i: int): int64 =
  ## When switch i went down, if a hold is still to come on it (down, its hold
  ## not fired, not a double-tap's second press), else -1.
  if i < 0 or i >= self.sw.len: return -1
  let t = self.sw[i]
  if t.down and not t.hold_fired and not t.swallow: t.down_at else: -1

proc next_due*(self: Gestures): int64 =
  ## When `tick` next has something to do, or -1.
  result = -1
  for t in self.sw:
    var due = -1'i64
    if t.waiting: due = t.wait_from + DOUBLETAP_MS
    elif t.down and t.pressed and not t.hold_fired and not t.swallow:
      due = t.down_at + self.hold_ms
    if due >= 0 and (result < 0 or due < result): result = due
