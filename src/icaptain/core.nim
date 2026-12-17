## Shared constants, the event log, and common imports for iCap'n.
##
## Timing constants mirror SPEC §10. The event log backs the main-screen
## scrolling MIDI log (§9a).

import std/strformat
export strformat

import ./results
export results
import ./models/midi
export midi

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
  PALETTE_MIN_INDEX* = 1   ## palette numbers are 1..126 (0: none)
  PALETTE_MAX_INDEX* = 126 ## hard cap: 126 entries
  CC_OFF_SENTINEL* = 0     ## incoming CC value 0  -> the switch unlit
  CC_ON_SENTINEL* = 127    ## incoming CC value 127 -> the switch lit
  OFF_COMPONENT_FLOOR* = 0x04 ## off colors need a component >= this to be visible

  # --- Resync ping (SPEC §10) ----------------------------------------------
  RESYNC_CC* = 119         ## "ready" ping so Loopy resync fires
  RESYNC_CHANNEL* = 16
  RESYNC_VALUE* = 127

  EVENT_LOG_CAP* = 1000    ## ring-buffer size of the on-screen MIDI log

  # --- Who's there (SysEx INFO) ---------------------------------------------
  FIRMWARE_NAME* = when defined(esp32): "iCap'n ESP32-S3" else: "iCap'n"
  FIRMWARE_VERSION* = [0'u8, 1, 0]  ## major, minor, patch

type
  EventKind* = enum
    ## What a log line is: drawn with an in/out arrow for MIDI.
    EV_READY      ## "ready  iCap'n v1", the first line after boot
    EV_MIDI_OUT
    EV_MIDI_IN
    EV_RADIO      ## the radio settings were applied: data1 = ID, data2 = RadioState
    EV_RULES      ## rules/config over SysEx: data2 = RulesEvent
    EV_USB        ## what USB connects to (USB-HOST.md): data2 = UsbEvent

  UsbEvent* = enum
    ## An EV_USB line.
    UE_GEAR_MODE      ## started in gear mode (the pedal is the USB host)
    UE_ATTACHED       ## a device was attached (its name: the MIDI menu)
    UE_DETACHED       ## ...and taken away
    UE_NOT_MIDI       ## ...one with no MIDI
    UE_SET_COMPUTER   ## switch 1 was held at power-on: USB connects to a computer
    UE_SET_GEAR       ## switch 6 was held at power-on: USB connects to gear

  LogEntry* = object
    ## One log line, 12 bytes. Plain data (the message itself, not its text,
    ## which is formatted when drawn): the core1 render loop reads the log while
    ## core0 appends, so the worst case is a torn read — one cosmetically
    ## garbled frame — never a freed buffer.
    ticks_ms*: uint32 ## monotonic timestamp from the HAL (0 on host unless set)
    kind*: EventKind
    midi_kind*: MidiKind
    channel*: uint8
    data1*, data2*: uint8

  EventLog* = object
    ## Fixed-capacity ring buffer. Newest entries render at the bottom (§9a).
    ## The entries live on the heap (allocated once, never resized), so the
    ## engine object stays small however big the log is.
    entries*: seq[LogEntry]
    head*: int     ## index of the oldest entry
    len*: int      ## number of valid entries (<= capacity)
    writes*: uint32  ## monotonic push count — lets the render loop cheaply detect
                     ## new entries (head+len alone can repeat when the ring is full).
                     ## Entry number `w` (1-based) is the w-th push ever made.
    local_seq*: uint32  ## bumped by anything the player did (a logged entry that
                        ## isn't incoming MIDI, or `mark_local` when outgoing MIDI
                        ## isn't logged), so a scrolled-back log can jump to the
                        ## bottom on it

proc init*(self: var EventLog, capacity = EVENT_LOG_CAP) =
  ## Allocate the ring (once; later calls keep it).
  if self.entries.len == 0: self.entries.set_len(capacity)

proc capacity*(self: EventLog): int = self.entries.len

proc msg*(e: LogEntry): MidiMsg =
  MidiMsg(kind: e.midi_kind, channel: int(e.channel), data1: e.data1, data2: e.data2)

proc text*(e: LogEntry): string =
  ## The line's text (without the in/out arrow).
  case e.kind
  of EV_READY: "ready  iCap'n v1"
  of EV_RADIO:
    case e.data2
    of 0: "radio off"
    of 1: "radio ID " & $e.data1 & " ok"
    else: "radio ID " & $e.data1 & " no reply"
  of EV_RULES:
    case e.data2
    of 0: "rules removed"
    of 1: "rules loaded"
    of 2: "rules rejected"
    of 3: "config received"
    else: "rules out of date"
  of EV_USB:
    case e.data2
    of ord(UE_GEAR_MODE): "USB host mode"
    of ord(UE_ATTACHED): "gear attached"
    of ord(UE_DETACHED): "gear detached"
    of ord(UE_NOT_MIDI): "gear: no MIDI"
    of ord(UE_SET_COMPUTER): "switch 1: host off"
    else: "switch 6: host on"
  of EV_MIDI_OUT, EV_MIDI_IN: e.msg.short_token

proc push*(self: var EventLog, kind: EventKind, m = MidiMsg(), ticks_ms: uint32 = 0) =
  ## Append a line, dropping the oldest when full.
  self.init()
  let slot = (self.head + self.len) mod self.capacity
  self.entries[slot] = LogEntry(ticks_ms: ticks_ms, kind: kind, midi_kind: m.kind,
    channel: uint8(m.channel), data1: m.data1, data2: m.data2)
  inc self.writes
  if kind != EV_MIDI_IN: inc self.local_seq
  if self.len < self.capacity:
    inc self.len
  else:
    self.head = (self.head + 1) mod self.capacity

iterator items*(self: EventLog): LogEntry =
  ## Oldest first.
  for i in 0 ..< self.len:
    yield self.entries[(self.head + i) mod self.capacity]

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
      yield self.entries[(self.head + i) mod self.capacity]

proc window*(self: EventLog, bottom: uint32, count: int): seq[LogEntry] =
  for e in self.window_items(bottom, count): result.add e

proc stamp_text*(ticks_ms: uint32): string =
  ## Log timestamp: time since boot as mm:ss, always 5 characters, wrapping
  ## from 99:59 back to 00:00.
  let s = (ticks_ms div 1000) mod 6000
  let m = s div 60
  let sec = s mod 60
  result = new_string_of_cap(5)
  result.add char(ord('0') + int(m div 10)); result.add char(ord('0') + int(m mod 10))
  result.add ':'
  result.add char(ord('0') + int(sec div 10)); result.add char(ord('0') + int(sec mod 10))
