## Hardware-abstraction layer (SPEC §2b, §2c).
##
## The firmware talks only to these procs; the concrete backend is chosen at
## compile time. `-d:pico` selects the RP2040 backend (picostdlib FFI),
## `-d:esp32` the ESP32-S3 one (ESP-IDF, `hal_esp32`); the
## default host build selects the in-memory sim so every layer above compiles
## and the headless logic runs on a laptop and under `nim test`. `-d:sim_host`
## selects the host backend the simulator's wasm build runs on (`hal_host`).
##
## Backends expose an identical proc set operating on a `Hal` value:
##   init, deinit, ticks_ms, read_switches, pixel/show, read_adc,
##   read_battery_pct, midi_send, midi_poll, serial_write,
##   backlight_set (TBD-HW no-op), charge_enable (TBD-HW no-op), radio_set.

import ../models/[board, palette, midi]
import ../sysex/codec
export board, palette, midi

type
  HalMidiIn* = object
    msg*: MidiMsg
    port*: MidiPort
    realtime*: uint8  ## a real-time byte instead of `msg` (the clock, Start: PADS.md); 0: none
    bend*: bool       ## a pitch bend instead: its channel, and its value's low and high
                      ## 7 bits as `msg`'s data1 and data2 (only while the tuner's up, TUNER.md)

  HalSysex* = object
    ## A whole incoming SysEx message, F0..F7.
    bytes*: seq[uint8]
    port*: MidiPort

proc midi_byte*(queue: var seq[HalMidiIn], parser: var MidiParser, b: uint8, port: MidiPort, bends: bool) =
  ## One raw MIDI byte in, through `parser` (models/midi's, one a port): what it
  ## completes queued, tagged with `port`; a pitch bend only while `bends` (the
  ## tuner's up, TUNER.md). Every backend's MIDI in comes this way.
  let m = parser.feed(b)
  case m.kind
  of MI_NONE: discard
  of MI_MSG: queue.add HalMidiIn(msg: m.msg, port: port)
  of MI_REALTIME: queue.add HalMidiIn(realtime: m.realtime, port: port)
  of MI_BEND:
    if bends: queue.add HalMidiIn(msg: m.msg, bend: true, port: port)

when defined(pico):
  include ./hal_pico
elif defined(esp32):
  include ./hal_esp32    # the ESP32-S3 boards (ESP32-S3.md)
elif defined(sim_host):
  include ./hal_host     # the firmware on a host, no CPU emulated (sim/host/)
else:
  include ./hal_sim
