## Shared constants, the event log, and common imports for iCap'n.
##
## Timing constants mirror SPEC §10. The event log backs the main-screen
## scrolling MIDI/event display (§9a) and the hardware-probe serial output.

import std/strformat
export strformat

import ./results
export results

const
  # --- Timing & behaviour (SPEC §10) ---------------------------------------
  HOLD_MS* = 1000          ## hold to enter setup (main screen) — 1s, matches back
  HOLD_BACK_MS* = 1000     ## hold to go back / up (in setup)
  HOLD_SHOW_DELAY* = 400   ## delay before the countdown ring appears (above a slow click)
  CTRL_DBL_MS* = 350       ## Controls screen: window to detect a double-click (list)
  EXP_ON_PCT* = 90         ## expression de-chunk: on at >= 90%
  EXP_OFF_PCT* = 10        ## expression de-chunk: off at <= 10%
  SWITCH_SEND_BUDGET_MS* = 10 ## target: switch edge -> MIDI out in < 10 ms

  # --- Palette limits (SPEC §7) --------------------------------------------
  PALETTE_MIN_INDEX* = 1   ## CC values 1..126 index the palette directly
  PALETTE_MAX_INDEX* = 126 ## hard cap: 126 entries
  CC_OFF_SENTINEL* = 0     ## incoming CC value 0  -> off_color
  CC_ON_SENTINEL* = 127    ## incoming CC value 127 -> on_color
  OFF_COMPONENT_FLOOR* = 0x04 ## off colors need a component >= this to be visible

  # --- Resync ping (SPEC §10) ----------------------------------------------
  RESYNC_CC* = 119         ## "ready" ping so Loopy resync fires
  RESYNC_CHANNEL* = 16
  RESYNC_VALUE* = 127

  EVENT_LOG_CAP* = 100     ## ring-buffer size of the on-screen event log
  LOG_STR_MAX* = 32        ## max chars stored per log token (POD, truncated)

type
  LogText* = object
    ## A small FIXED-capacity inline string for log entries. Deliberately NOT a
    ## Nim `string`: the event log is read by the core1 render loop while core0
    ## appends to it, and a heap string's buffer could be freed by core0's
    ## reassignment mid-read on core1 (a use-after-free that atomicArc's atomic
    ## refcounts can't prevent). As plain inline bytes the worst case is a torn
    ## read — one cosmetically garbled frame — never a crash.
    data*: array[LOG_STR_MAX, char]
    n*: uint8   ## number of valid chars (<= LOG_STR_MAX)

  EventKind* = enum
    ## Categorises a log line so the UI can tint it (SPEC §9a colours the event
    ## column) and the probe action can filter.
    EV_READY
    EV_MIDI_OUT
    EV_MIDI_IN
    EV_SYSTEM
    EV_PROBE
    EV_INFO

  LogEntry* = object
    kind*: EventKind
    ticks_ms*: uint32 ## monotonic timestamp from the HAL (0 on host unless set)
    event*: LogText   ## short event token, e.g. "CC5=127"
    label*: LogText   ## human label, e.g. the control name

  EventLog* = object
    ## Fixed-capacity ring buffer. Newest entries render at the bottom (§9a).
    entries*: array[EVENT_LOG_CAP, LogEntry]
    head*: int     ## index of the oldest entry
    len*: int      ## number of valid entries (<= EVENT_LOG_CAP)
    writes*: uint32  ## monotonic push count — lets the render loop cheaply detect
                     ## new entries (head+len alone can repeat when the ring is full).
                     ## Entry number `w` (1-based) is the w-th push ever made.
    local_seq*: uint32  ## bumped by anything the player did (a logged entry that
                        ## isn't incoming MIDI, or `mark_local` when outgoing MIDI
                        ## isn't logged), so a scrolled-back log can jump to the
                        ## bottom on it

proc len*(t: LogText): int = int(t.n)

proc `$`*(t: LogText): string =
  result = newStringOfCap(int(t.n))
  for i in 0 ..< int(t.n): result.add t.data[i]

proc set_text*(t: var LogText, s: string) =
  let m = min(s.len, LOG_STR_MAX)
  for i in 0 ..< m: t.data[i] = s[i]
  t.n = uint8(m)

proc push*(self: var EventLog, kind: EventKind, event: string, label = "",
    ticks_ms: uint32 = 0) =
  ## Append a line, dropping the oldest when full.
  let slot = (self.head + self.len) mod EVENT_LOG_CAP
  var e: LogEntry
  e.kind = kind
  e.ticks_ms = ticks_ms
  e.event.set_text(event)
  e.label.set_text(label)
  self.entries[slot] = e
  inc self.writes
  if kind != EV_MIDI_IN: inc self.local_seq
  if self.len < EVENT_LOG_CAP:
    inc self.len
  else:
    self.head = (self.head + 1) mod EVENT_LOG_CAP

iterator items*(self: EventLog): LogEntry =
  ## Oldest first.
  for i in 0 ..< self.len:
    yield self.entries[(self.head + i) mod EVENT_LOG_CAP]

proc mark_local*(self: var EventLog) =
  ## The player did something that wasn't logged (outgoing MIDI logging off).
  inc self.local_seq

proc oldest_write*(self: EventLog): uint32 =
  ## Entry number of the oldest entry still held (== writes + 1 when empty).
  self.writes - uint32(self.len) + 1

iterator window_items*(self: EventLog, bottom: uint32, count: int): LogEntry =
  ## Up to `count` entries ending at entry number `bottom`, oldest first.
  if self.len > 0:
    let b = clamp(int64(bottom), int64(self.oldest_write), int64(self.writes))
    let last = int(b - int64(self.oldest_write))       # offset from head
    for i in max(0, last - count + 1) .. last:
      yield self.entries[(self.head + i) mod EVENT_LOG_CAP]

proc window*(self: EventLog, bottom: uint32, count: int): seq[LogEntry] =
  for e in self.window_items(bottom, count): result.add e

proc age_key*(age_ms: uint32): uint32 =
  ## What the log's age column shows for an entry this old, packed as
  ## unit (top bits: s, m, h, d) + count, so a frame signature can tell when the
  ## visible text would change: every second under a minute, then every minute,
  ## hour, day.
  let s = age_ms div 1000
  if s < 60: s
  elif s < 3600: (1'u32 shl 28) or (s div 60)
  elif s < 86400: (2'u32 shl 28) or (s div 3600)
  else: (3'u32 shl 28) or (s div 86400)

proc age_text*(age_ms: uint32): string =
  ## "12s", "3m", "2h", "1d".
  const units = ['s', 'm', 'h', 'd']
  let k = age_key(age_ms)
  $(k and 0x0FFF_FFFF'u32) & units[k shr 28]

proc newest*(self: EventLog, count: int): seq[LogEntry] =
  ## The last `count` entries, oldest-first within that window (for the main
  ## screen, which shows a tail of the log).
  let start = max(0, self.len - count)
  for i in start ..< self.len:
    result.add self.entries[(self.head + i) mod EVENT_LOG_CAP]
