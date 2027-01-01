## The rig's tempo (FIRMWARE-CHANGES 119): where the beat is (`Beat`), the
## MIDI clock heard and the rig's own tempo when none is (`TempoClock`), taps
## (`TapTempo`), and the clock the pedal sends (`ClockOut`).
##
## One beat for everything: pads pulse and blink to it (PADS.md), lights
## flash with it, and the clock out is sent on it. With no clock coming in
## it goes at the rig's tempo (the Pedal's `tempo`, a number the rig's steps,
## taps and the pedal's menus set); a clock coming in wins while it runs, the
## rig's tempo following it, and when it stops the last tempo stays. Pure:
## times are passed in (ms, and µs for the clock out).

const
  MIN_BPM* = 40
  MAX_BPM* = 300
  DEFAULT_BPM* = 120          ## a rig's tempo when it says none
  TICKS_PER_QUARTER* = 24     ## MIDI clock: 24 ticks a quarter note (a beat)
  US_PER_MINUTE_TICKS = 2_500_000'u32   ## 60 s / 24 ticks, in µs: a tick at `bpm` is this / bpm
  CYCLE_TICKS* = 48           ## every pad period divides this: phases only need the ticks mod 48
  DEFAULT_TICK_US* = 20833'u32  ## 120 BPM (500 ms a quarter note)
  CLOCK_LOST_MS* = 500'u32    ## no clock tick for this long: the clock's stopped (its tempo stays)
  RESYNC_MS = 2               ## the clock this far from where the beat says it is: re-anchored
  CLOCK_TICK* = 0xF8'u8       ## MIDI real-time messages (`HalMidiIn.realtime`)
  CLOCK_START* = 0xFA'u8
  CLOCK_CONTINUE* = 0xFB'u8
  CLOCK_STOP* = 0xFC'u8
  TAP_GAP_MS* = 2000          ## taps this far apart or more: the count starts again
  TAP_INTERVALS* = 4          ## a tapped tempo is the average of the last this many intervals
  FLASH_MAX_MS* = 150         ## a light with the tempo is lit for a quarter of each beat,
                              ## this long at most (50 ms at 300 BPM, 125 ms at 120)
  FOLLOW_HYSTERESIS = 75      ## a clock's tempo is taken when it's this far (hundredths of a
                              ## BPM) from the one the rig has: its jitter never flaps it
  CLOCK_OUT_BEHIND = 8        ## the clock out more ticks than this behind (a long stall):
                              ## it starts again from now rather than catch up

type
  Beat* = object
    ## Where the beat is: tick 0 at `anchor_ms`, a tick every `tick_us`. Core0
    ## keeps it (`TempoClock`); core1 is handed it in the status, so both
    ## animate a pad alike (and a mirror, on the pedal's clock).
    anchor_ms*: uint32
    tick_us*: uint32

  TempoClock* = object
    ## Core0's: the beat, at the rig's tempo (`bpm`) or the incoming MIDI clock's.
    beat*: Beat
    bpm*: int          ## the rig's tempo, as the beat goes without a clock
    running*: bool     ## a clock is coming in (it's the tempo's: one master)
    restart*: bool     ## Start came: the next tick is the beat's first
    starts*: uint32    ## Starts that have come and their first tick with them (`ClockOut`)
    count*: uint32     ## ticks since `beat.anchor_ms` (kept below 48 at each re-anchor)
    last_ms*: uint32   ## the last tick
    beat_ms*: uint32   ## the last tick on a beat (count a multiple of 24)
    beat_seen*: bool   ## ...there's been one since the clock started

  TapTempo* = object
    ## Taps (a Tap tempo step): the average of the last `TAP_INTERVALS` intervals.
    tapped: bool       ## there's been a tap since the count started
    last: int64        ## ...when (ms)
    gaps: array[TAP_INTERVALS, int32]
    n: int             ## intervals in `gaps`

  ClockOut* = object
    ## The MIDI clock the pedal sends, on the beat: tick n at the beat's
    ## anchor + n ticks. A beat moved (a new tempo, a tap, the clock heard
    ## re-anchoring it) carries on from the next tick on the new grid, at
    ## least half a tick after the last one sent; a Start heard sends the
    ## first tick with the clock's.
    seen: Beat         ## the beat the grid is of
    seen_starts: uint32
    base_us: int64     ## tick 0's time (µs)
    n: int64           ## the next tick's number
    last_us: int64     ## the last tick sent (µs)
    sent_any: bool
    on: bool

proc tick_us_of*(bpm: int): uint32 =
  ## A MIDI clock tick's length at `bpm`, in µs (rounded).
  let b = uint32(clamp(bpm, MIN_BPM, MAX_BPM))
  (US_PER_MINUTE_TICKS + b div 2) div b

proc bpm_hundredths*(tick_us: uint32): int =
  ## The tempo of a tick `tick_us` long, in hundredths of a BPM.
  if tick_us == 0: DEFAULT_BPM * 100 else: int(250_000_000'u64 div uint64(tick_us))

proc clamp_bpm*(bpm: int): int = clamp(bpm, MIN_BPM, MAX_BPM)

# --- the beat ---------------------------------------------------------------

proc init*(_: typedesc[Beat]): Beat = Beat(anchor_ms: 0, tick_us: DEFAULT_TICK_US)

proc position*(b: Beat, now: uint32): int =
  ## Where the beat is at `now`, in 1/256 ticks, within its 48-tick cycle.
  let us = if b.tick_us == 0: DEFAULT_TICK_US else: b.tick_us
  let elapsed = uint64(now - b.anchor_ms)          # (wraps with the clock)
  int((elapsed * 256_000'u64 div uint64(us)) mod uint64(CYCLE_TICKS * 256))

proc on_flash*(b: Beat, now: uint32): bool =
  ## The first part of each beat (a quarter of it, `FLASH_MAX_MS` at most): a
  ## light with the tempo lit.
  let us = uint64(if b.tick_us == 0: DEFAULT_TICK_US else: b.tick_us)
  let into = uint64(b.position(now) mod (TICKS_PER_QUARTER * 256))       # 1/256 ticks into the beat
  let flash_us = min(us * TICKS_PER_QUARTER div 4, uint64(FLASH_MAX_MS) * 1000)
  into * us < flash_us * 256

# --- the clock heard, and the rig's tempo ------------------------------------------

proc init*(_: typedesc[TempoClock], bpm = DEFAULT_BPM): TempoClock =
  result = TempoClock(bpm: clamp_bpm(bpm))
  result.beat = Beat(anchor_ms: 0, tick_us: tick_us_of(result.bpm))

proc anchor(c: var TempoClock, now: uint32) =
  ## The beat's tick `count` (taken mod 48) at `now`.
  c.count = c.count mod uint32(CYCLE_TICKS)
  c.beat.anchor_ms = now - uint32(uint64(c.count) * uint64(c.beat.tick_us) div 1000)

proc retime(c: var TempoClock, tick_us: uint32, now: uint32) =
  ## The beat at another rate, carrying on from where it is at `now`.
  let pos = c.beat.position(now)
  c.beat.tick_us = tick_us
  c.beat.anchor_ms = now - uint32(uint64(pos) * uint64(tick_us) div 256_000)

proc set_bpm*(c: var TempoClock, bpm: int, now: uint32) =
  ## The rig's tempo: the beat goes at it (carrying on from where it is) while
  ## no clock comes in. A clock coming in keeps the beat its own.
  let b = clamp_bpm(bpm)
  if b == c.bpm and (c.running or c.beat.tick_us == tick_us_of(b)): return
  c.bpm = b
  if not c.running: c.retime(tick_us_of(b), now)

proc tap_beat*(c: var TempoClock, at: uint32) =
  ## A tap set the tempo: the beat starts on it (tick 0 at the tap), at the rig's tempo.
  if c.running: return
  c.beat = Beat(anchor_ms: at, tick_us: tick_us_of(c.bpm))

proc followed_bpm*(c: TempoClock, now_bpm: int): int =
  ## The tempo of the clock coming in, as the rig's (whole BPM), kept at `now_bpm`
  ## unless it's moved away from it by more than its jitter.
  let h = bpm_hundredths(c.beat.tick_us)
  if abs(h - now_bpm * 100) < FOLLOW_HYSTERESIS: now_bpm else: clamp_bpm((h + 50) div 100)

proc tick*(c: var TempoClock, now: uint32) =
  ## A MIDI clock tick (0xF8) at `now`.
  if c.beat.tick_us == 0: c.beat = Beat.init
  if c.restart:                       # Start: this is the beat's first tick
    c.restart = false
    c.count = 0
    c.beat.anchor_ms = now
    c.beat_ms = now
    c.beat_seen = true
    inc c.starts
  elif not c.running:                 # a clock appears: it carries on from where the beat is
    c.count = uint32((c.beat.position(now) + 128) div 256)
    c.anchor(now)
    c.beat_seen = false
  else:
    inc c.count
    if c.count mod uint32(TICKS_PER_QUARTER) == 0:
      if c.beat_seen and now != c.beat_ms:
        # Its tempo over the last beat; the beat moves to it when it's off by
        # more than a little (the clock's own jitter stays out).
        let measured = uint32(uint64(now - c.beat_ms) * 1000 div uint64(TICKS_PER_QUARTER))
        let predicted = c.beat.anchor_ms + uint32(uint64(c.count) * uint64(c.beat.tick_us) div 1000)
        let off = abs(int(cast[int32](now - predicted)))
        if off > RESYNC_MS or abs(int(measured) - int(c.beat.tick_us)) * 100 > int(c.beat.tick_us):
          c.beat.tick_us = max(measured, 1'u32)
          c.anchor(now)
      c.beat_ms = now
      c.beat_seen = true
  c.running = true
  c.last_ms = now

proc start*(c: var TempoClock) =
  ## MIDI Start (0xFA): the next tick is the beat's first.
  c.restart = true

proc idle*(c: var TempoClock, now: uint32) =
  ## Each pass: no tick for a while is no clock. The beat goes on at the rig's
  ## tempo (which followed the clock: the last tempo stays), from where it is.
  if c.running and now - c.last_ms > CLOCK_LOST_MS:
    c.running = false
    c.restart = false
    c.retime(tick_us_of(c.bpm), now)

proc realtime*(c: var TempoClock, b: uint8, now: uint32) =
  ## A MIDI real-time byte heard (clock, Start; Continue and Stop change nothing).
  if b == CLOCK_TICK: c.tick(now)
  elif b == CLOCK_START: c.start()

# --- taps ---------------------------------------------------------------------

proc tap*(t: var TapTempo, now: int64): int =
  ## A tap at `now` (ms): the tempo it makes (BPM, `MIN_BPM`..`MAX_BPM`), or 0
  ## (the first tap, or the first after a gap of `TAP_GAP_MS`: only the count
  ## starts). Each tap after the first averages the intervals so far, the last
  ## `TAP_INTERVALS` of them.
  let gap = now - t.last
  if not t.tapped or gap >= TAP_GAP_MS or gap < 0:
    t = TapTempo(tapped: true, last: now)
    return 0
  if gap == 0: return 0                  # (the same moment: not another tap)
  t.last = now
  for k in countdown(TAP_INTERVALS - 1, 1): t.gaps[k] = t.gaps[k - 1]
  t.gaps[0] = int32(gap)
  t.n = min(t.n + 1, TAP_INTERVALS)
  var sum = 0
  for k in 0 ..< t.n: sum += int(t.gaps[k])
  clamp_bpm((60_000 * t.n + sum div 2) div sum)

# --- the clock out --------------------------------------------------------------

proc us_of(now_ms: uint32, now_us: uint64, at_ms: uint32): int64 =
  ## A time on the ms clock (`at_ms`, near `now_ms`) on the µs clock.
  int64(now_us) - int64(cast[int32](now_ms - at_ms)) * 1000

proc rebase(g: var ClockOut, c: TempoClock, now_ms: uint32, now_us: uint64) =
  let tick = int64(max(c.beat.tick_us, 1'u32))
  g.base_us = us_of(now_ms, now_us, c.beat.anchor_ms)
  let started = c.starts != g.seen_starts
  let after = if started or not g.sent_any: int64(now_us) - 1     # (a Start: the first tick now, with the clock's)
              else: g.last_us + tick div 2
  g.n = if after < g.base_us: 0 else: (after - g.base_us) div tick + 1
  if started: g.n = max(0'i64, (int64(now_us) - g.base_us + tick div 2) div tick)
  g.seen = c.beat
  g.seen_starts = c.starts

proc set_on*(g: var ClockOut, on: bool) =
  ## Sent on some port or none: turned on, it starts at the next tick.
  if on == g.on: return
  g.on = on
  g.sent_any = false
  g.seen = Beat()

proc is_on*(g: ClockOut): bool = g.on

proc due_us*(g: var ClockOut, c: TempoClock, now_ms: uint32, now_us: uint64): int64 =
  ## When the next tick is due (µs; -1: off).
  if not g.on: return -1
  if g.seen != c.beat or g.seen_starts != c.starts: g.rebase(c, now_ms, now_us)
  g.base_us + g.n * int64(max(c.beat.tick_us, 1'u32))

proc pump*(g: var ClockOut, c: TempoClock, now_ms: uint32, now_us: uint64): bool =
  ## A tick's due now: true, and it's counted as sent (the caller sends it).
  ## Behind (a pass held up), one a call till it's caught up; far behind, it
  ## starts again from now.
  let due = g.due_us(c, now_ms, now_us)
  if due < 0 or int64(now_us) < due: return false
  let tick = int64(max(c.beat.tick_us, 1'u32))
  if int64(now_us) - due > CLOCK_OUT_BEHIND * tick:
    g.n = (int64(now_us) - g.base_us) div tick
  inc g.n
  g.last_us = int64(now_us)
  g.sent_any = true
  true
