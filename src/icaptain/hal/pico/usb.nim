## USB: TinyUSB, as a device (CDC debug serial + a USB-MIDI interface of two
## ports: cable 0 the main one, a computer, the editor; cable 1 "iCap'n
## Controllers", the controllers the rig plays: CONTROLLERS.md) or, in gear
## mode, as the host of one USB-MIDI device (USB-HOST.md). The role is chosen at power-on (`usb_init`) and kept till
## the next. The descriptors, the TinyUSB config and the MIDI host class stay
## in C (csource/usb_descriptors.c, tusb_config.h, icap_midi_host.c): that's
## the form TinyUSB expects.
##
## In gear mode MIDI out goes to the device and MIDI in comes from it through
## the same `midi_*` calls (the Controllers port's too: the device has one
## port); the CDC serial isn't there.

import std/volatile
import ./sdk
import ./recovery   # the bootloader escape hatches (exported C symbols)
import ../../usb_midi

var gear_mode = false   ## the USB host (gear mode), since power-on
var usb_up = false      ## the stack's been started (never in the simulator: it has no USB)

proc usb_init*(gear: bool, vbus_en: int) =
  ## Start the stack in its role. A device: enumeration must be serviced
  ## promptly after the pull-up goes on, and the main loop only pumps the
  ## stack once per pass, so pump it here until the host has configured us
  ## (capped, so a standalone boot starts fast). The host: power the port
  ## (`vbus_en`, a board pin, if it has one: driven low as a device), then
  ## it enumerates on its own.
  gear_mode = gear
  usb_up = true
  if vbus_en >= 0:                  # the port's 5 V: on as the host, off (never back-powering a computer) else
    gpio_init(cuint(vbus_en))
    gpio_set_dir(cuint(vbus_en), true)
    gpio_put(cuint(vbus_en), gear)
  if gear:
    icap_usb_init(true)
    return
  icap_usb_init(false)
  let deadline = make_timeout_time_ms(400)
  while not tud_mounted() and not time_reached(deadline):
    tud_task()
    sleep_ms(1)

proc usb_task*() =
  if not usb_up: return
  if gear_mode: icap_gear_task() else: tud_task()

proc gear_changes*(): uint32 =
  ## Bumped by every mount, name and unmount of the device (gear mode).
  if gear_mode and usb_up: icap_gear_changes() else: 0

proc gear_state*(): tuple[attached, midi: bool, name: string] =
  ## The device on the port (gear mode): there, a MIDI one, and its name ("" till read).
  if not (gear_mode and usb_up): return
  let st = icap_gear_state()
  result.attached = (st and 1) != 0
  result.midi = (st and 2) != 0
  if (st and 4) != 0: result.name = $icap_gear_name()

proc usb_mounted(): bool =
  ## Something to send MIDI to (in the simulator: never; it has its ring).
  usb_up and (if gear_mode: icap_gear_ready() else: tud_midi_mounted())

proc usb_ready*(): bool =
  ## USB is there to send MIDI to: a computer mounted the pedal (a device), or
  ## a MIDI device is ready (gear mode). Never in the simulator.
  usb_mounted()

proc stream_write(data: ptr uint8, n: uint32): uint32 =
  if gear_mode: icap_gear_write(data, n) else: tud_midi_stream_write(0, data, n)

proc pump() =
  if gear_mode: icap_gear_task() else: tud_task()

# --- the simulator's MIDI tap -----------------------------------------------------
# The emulator has no USB device, so there MIDI out also goes into a ring in
# RAM that the simulator finds by its tag and reads (sim/pedal-core.mjs), and
# MIDI in comes from another. Only turned on in the simulator, which tags its
# flash (flash.in_simulator), never on a device.

const SIM_RING = 512

type
  SimMidi = object
    tag: array[8, uint8]        ## "ICAPMIDI", written when the tap is turned on
    head: uint32                ## bytes written so far (the ring wraps at SIM_RING)
    ring: array[SIM_RING, uint8]
    tail: uint32                ## bytes the simulator has read, if it says (`midi_try_write`)

  SimMidiIn = object
    ## MIDI in, the other way: the simulator writes bytes at `head` and
    ## advances it; the firmware reads from `tail`. Its own tag, so the
    ## simulator can tell an image that has it from one that doesn't.
    tag: array[8, uint8]        ## "ICAPMIIN"
    head: uint32                ## bytes the simulator has written
    tail: uint32                ## bytes the firmware has read
    ring: array[SIM_RING, uint8]

var sim_midi {.exportc: "icap_sim_midi".}: SimMidi
var sim_midi_in {.exportc: "icap_sim_midi_in".}: SimMidiIn
var sim_ctl {.exportc: "icap_sim_ctl".}: SimMidi        ## the Controllers port's: "ICAPCTLO"...
var sim_ctl_in {.exportc: "icap_sim_ctl_in".}: SimMidiIn  ## ...and "ICAPCTLI"
var sim_tap = false

proc sim_tap_on*() =
  ## Copy MIDI out into the simulator's ring from now on, and take MIDI in
  ## from its other one; the Controllers port's the same, in two more.
  for i, c in "ICAPMIDI": sim_midi.tag[i] = uint8(ord(c))
  for i, c in "ICAPMIIN": sim_midi_in.tag[i] = uint8(ord(c))
  for i, c in "ICAPCTLO": sim_ctl.tag[i] = uint8(ord(c))
  for i, c in "ICAPCTLI": sim_ctl_in.tag[i] = uint8(ord(c))
  sim_tap = true

proc ring_take(r: var SimMidiIn, buf: var open_array[uint8], at: int): int =
  ## What the simulator wrote into ring `r`, into `buf` from `at`: how many.
  let head = volatile_load(addr r.head)
  if head - r.tail > SIM_RING: r.tail = head - SIM_RING     # overrun: keep the newest
  while at + result < buf.len and r.tail != head:
    buf[at + result] = r.ring[r.tail mod SIM_RING]
    r.tail += 1
    result += 1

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
    let n = int(stream_write(addr tx_rest[tx_rest_at], uint32(tx_rest.len - tx_rest_at)))
    if n == 0: return false
    tx_rest_at += n
  tx_rest.set_len(0)
  tx_rest_at = 0
  true

proc midi_try_write*(data: open_array[uint8]): bool =
  ## A whole SysEx frame (F0..F7), if it can start now without waiting; false
  ## and nothing written if not. For streams that must never hold up core0.
  if sim_tap:
    # The simulator reads the ring when it likes: a frame goes only into room
    # it has said it has read.
    let tail = volatile_load(addr sim_midi.tail)
    if sim_midi.head - tail + uint32(data.len) > SIM_RING: return false
    for b in data:
      sim_midi.ring[sim_midi.head mod SIM_RING] = b
      sim_midi.head += 1
    return true
  if data.len == 0 or not usb_mounted() or gear_mode: return false   # (no editor on gear)
  if not flush_rest(): return false
  let n = int(stream_write(unsafe_addr data[0], uint32(data.len)))
  if n == 0: return false                    # nothing went: try again later
  if n < data.len:                           # it started: the rest goes first
    tx_rest = @(data.to_open_array(n, data.len - 1))
    tx_rest_at = 0
  true

proc midi_write*(data: open_array[uint8]) =
  ## The TX FIFO is small (CFG_TUD_MIDI_TX_BUFSIZE) and a write takes only
  ## what fits, so pump the stack until a long SysEx reply is all out (or the
  ## host stops reading). (What's left of a started frame goes first.)
  if tx_rest.len > 0 and not sim_tap:
    let deadline = make_timeout_time_ms(100)
    while usb_mounted() and not flush_rest() and not time_reached(deadline): pump()
    if tx_rest.len > 0:                      # (the host stopped reading)
      tx_rest.set_len(0)
      tx_rest_at = 0
  if sim_tap:
    for b in data:
      sim_midi.ring[sim_midi.head mod SIM_RING] = b
      sim_midi.head += 1
  if data.len == 0 or not usb_mounted(): return
  var sent = 0
  let deadline = make_timeout_time_ms(100)
  while sent < data.len and usb_mounted():
    let n = int(stream_write(unsafe_addr data[sent], uint32(data.len - sent)))
    sent += n
    if sent < data.len:
      if time_reached(deadline): break
      pump()

proc ctl_write*(data: open_array[uint8]) =
  ## Whole messages to the Controllers port (cable 1) as packets of its own, so
  ## they never land inside a message the main port has in progress; pumping the
  ## stack while its FIFO's full (up to 100 ms). In gear mode the device's one port.
  if sim_tap:
    for b in data:
      sim_ctl.ring[sim_ctl.head mod SIM_RING] = b
      sim_ctl.head += 1
  if data.len == 0 or not usb_mounted(): return
  if gear_mode:
    midi_write(data)
    return
  let deadline = make_timeout_time_ms(100)
  for p in packets(1, data):
    var q = p
    while not tud_midi_packet_write(addr q[0]):
      if not usb_mounted() or time_reached(deadline): return
      pump()

proc midi_read*(buf, ctl: var open_array[uint8]): tuple[main, ctl: int] =
  ## Drain incoming USB-MIDI: the main port's bytes into `buf`, the Controllers
  ## port's into `ctl`, up to what each holds; the counts. In the simulator,
  ## from its rings (it has no USB); in gear mode all the device's, the main port's.
  if sim_tap:
    return (ring_take(sim_midi_in, buf, 0), ring_take(sim_ctl_in, ctl, 0))
  if not usb_up: return
  if gear_mode:
    if buf.len > 0: result.main = int(icap_gear_read(addr buf[0], uint32(buf.len)))
    return
  if not tud_midi_mounted(): return
  var p: UsbPacket
  while result.main + 3 <= buf.len and result.ctl + 3 <= ctl.len and tud_midi_packet_read(addr p[0]):
    case p.packet_cable
    of 0: result.main += p.packet_bytes(buf, result.main)
    of 1: result.ctl += p.packet_bytes(ctl, result.ctl)
    else: discard

proc cdc_write*(text: string) =
  if text.len > 0 and usb_up and not gear_mode and tud_cdc_connected():
    tud_cdc_write(unsafe_addr text[0], uint32(text.len))
    tud_cdc_write_flush()
