## USB: TinyUSB device stack (CDC debug serial + one USB-MIDI port). The
## descriptors and TinyUSB config stay in C (csource/usb_descriptors.c,
## tusb_config.h): that's the form TinyUSB expects.

import std/volatile
import ./sdk
import ./recovery   # the bootloader escape hatches (exported C symbols)

proc usb_init*() =
  ## Enumeration must be serviced promptly after the pull-up goes on, and the
  ## main loop only pumps the stack once per pass, so pump it here until the
  ## host has configured us. Capped so a standalone (no-host) boot starts fast.
  tusb_init()
  let deadline = make_timeout_time_ms(400)
  while not tud_mounted() and not time_reached(deadline):
    tud_task()
    sleep_ms(1)

proc usb_task*() = tud_task()

# --- the simulator's MIDI tap -----------------------------------------------------
# The emulator has no USB device, so there MIDI out also goes into a ring in
# RAM that the simulator finds by its tag and reads (sim/pedal-core.mjs), and
# MIDI in comes from another. Only turned on in the simulator, which tags its
# flash (flash.in_simulator), never on a device.

const SimRing = 512

type
  SimMidi = object
    tag: array[8, uint8]        ## "ICAPMIDI", written when the tap is turned on
    head: uint32                ## bytes written so far (the ring wraps at SimRing)
    ring: array[SimRing, uint8]
    tail: uint32                ## bytes the simulator has read, if it says (`midi_try_write`)

  SimMidiIn = object
    ## MIDI in, the other way: the simulator writes bytes at `head` and
    ## advances it; the firmware reads from `tail`. Its own tag, so the
    ## simulator can tell an image that has it from one that doesn't.
    tag: array[8, uint8]        ## "ICAPMIIN"
    head: uint32                ## bytes the simulator has written
    tail: uint32                ## bytes the firmware has read
    ring: array[SimRing, uint8]

var sim_midi {.exportc: "icap_sim_midi".}: SimMidi
var sim_midi_in {.exportc: "icap_sim_midi_in".}: SimMidiIn
var sim_tap = false

proc sim_tap_on*() =
  ## Copy MIDI out into the simulator's ring from now on, and take MIDI in
  ## from its other one.
  for i, c in "ICAPMIDI": sim_midi.tag[i] = uint8(ord(c))
  for i, c in "ICAPMIIN": sim_midi_in.tag[i] = uint8(ord(c))
  sim_tap = true

# --- writes that never wait (MIRROR.md) --------------------------------------------
# TinyUSB takes what fits in its TX FIFO and keeps a SysEx it was given half of
# going on the next write. So a frame is started only if some of it goes now;
# what didn't fit waits in `tx_rest` and goes before anything else is written
# (here or by `midi_write`), so nothing lands inside it.

var tx_rest: seq[uint8]        ## the rest of a started frame
var tx_rest_at = 0

proc flush_rest(): bool =
  ## Send what's left of a started frame. True once none is.
  while tx_rest_at < tx_rest.len:
    let n = int(tud_midi_stream_write(0, addr tx_rest[tx_rest_at], uint32(tx_rest.len - tx_rest_at)))
    if n == 0: return false
    tx_rest_at += n
  tx_rest.set_len(0)
  tx_rest_at = 0
  true

proc midi_try_write*(data: openArray[uint8]): bool =
  ## A whole SysEx frame (F0..F7), if it can start now without waiting; false
  ## and nothing written if not. For streams that must never hold up core0.
  if sim_tap:
    # The simulator reads the ring when it likes: a frame goes only into room
    # it has said it has read.
    let tail = volatile_load(addr sim_midi.tail)
    if sim_midi.head - tail + uint32(data.len) > SimRing: return false
    for b in data:
      sim_midi.ring[sim_midi.head mod SimRing] = b
      sim_midi.head += 1
    return true
  if data.len == 0 or not tud_midi_mounted(): return false
  if not flush_rest(): return false
  let n = int(tud_midi_stream_write(0, unsafe_addr data[0], uint32(data.len)))
  if n == 0: return false                    # nothing went: try again later
  if n < data.len:                           # it started: the rest goes first
    tx_rest = @(data.to_open_array(n, data.len - 1))
    tx_rest_at = 0
  true

proc midi_write*(data: openArray[uint8]) =
  ## The TX FIFO is small (CFG_TUD_MIDI_TX_BUFSIZE) and a write takes only
  ## what fits, so pump the stack until a long SysEx reply is all out (or the
  ## host stops reading). (What's left of a started frame goes first.)
  if tx_rest.len > 0 and not sim_tap:
    let deadline = make_timeout_time_ms(100)
    while tud_midi_mounted() and not flush_rest() and not time_reached(deadline): tud_task()
    if tx_rest.len > 0:                      # (the host stopped reading)
      tx_rest.set_len(0)
      tx_rest_at = 0
  if sim_tap:
    for b in data:
      sim_midi.ring[sim_midi.head mod SimRing] = b
      sim_midi.head += 1
  if data.len == 0 or not tud_midi_mounted(): return
  var sent = 0
  let deadline = make_timeout_time_ms(100)
  while sent < data.len and tud_midi_mounted():
    let n = int(tud_midi_stream_write(0, unsafe_addr data[sent], uint32(data.len - sent)))
    sent += n
    if sent < data.len:
      if time_reached(deadline): break
      tud_task()

proc midi_read*(buf: var openArray[uint8]): int =
  ## Drain up to buf.len bytes of incoming USB-MIDI stream; returns the count.
  ## In the simulator, from its ring (it has no USB).
  if sim_tap:
    let head = volatile_load(addr sim_midi_in.head)
    if head - sim_midi_in.tail > SimRing: sim_midi_in.tail = head - SimRing   # overrun: keep the newest
    while result < buf.len and sim_midi_in.tail != head:
      buf[result] = sim_midi_in.ring[sim_midi_in.tail mod SimRing]
      sim_midi_in.tail += 1
      result += 1
    return
  if not tud_midi_mounted(): return 0
  while result < buf.len and tud_midi_available() > 0:
    let got = tud_midi_stream_read(addr buf[result], uint32(buf.len - result))
    if got == 0: break
    result += int(got)

proc cdc_write*(text: string) =
  if text.len > 0 and tud_cdc_connected():
    tud_cdc_write(unsafe_addr text[0], uint32(text.len))
    tud_cdc_write_flush()
