## Host/sim HAL backend (included by hal.nim on non-pico builds).
##
## Keeps hardware state in memory so the firmware runs on a laptop: switches are
## driven programmatically (tests, a future serial console), pixels and the
## backlight are recorded, MIDI out is captured, MIDI in is a feed queue. This
## is also the substrate for the headless DIY path during development.

import std/[times, monotimes]
from ../dfu/layout import CONFIG_MAX, PROGRAM_MAX, LIVE_LEN

type
  Hal* = object
    board*: Board
    sw_down*: seq[bool]           ## current switch states (driven by tests)
    pixels*: seq[Color]           ## per-pixel color, len = switches*per_switch
    adc*: seq[int]                ## each expression jack's position, 0..127 (before calibration)...
    adc_counts*: seq[int]         ## ...or its reading in the ADC's counts (0..4095; -1: `adc`'s)
    enc_delta*: int               ## encoder detents turned since the last read (tests)
    enc_pushed*: bool             ## the encoder's button held down (tests)
    battery_pct*: int
    on_usb*: bool                 ## USB power present (tests set it)
    usb_mounted*: bool            ## a computer mounted it, or gear's ready (tests set it; true at first)
    backlight_pct*: int           ## TBD-HW: recorded only
    charge_on*: bool              ## TBD-HW: recorded only
    radio_on*: bool               ## recorded only
    radio_id*: int
    midi_out*: seq[seq[uint8]]    ## captured outgoing MIDI frames
    sent*: seq[tuple[bytes: seq[uint8], port: MidiPort]]   ## ...the same, each with its port
    midi_in_queue*: seq[HalMidiIn]
    sysex_in_queue*: seq[HalSysex]  ## tests push whole messages here
    rebooted*: bool
    watchdog_feeds*: int          ## a trial's watchdog, fed...
    watchdog_stopped*: bool       ## ...and stopped (confirmed)
    serial*: string               ## captured serial (probe output)
    gear*: bool                   ## gear mode (`usb_start`)
    bends*: bool                  ## the tuner's up: pitch bends are queued (TUNER.md); else dropped
    gear_attached*, gear_midi*: bool   ## the device on the port, in gear mode (tests set it)
    gear_name*: string
    gear_change_count*: uint32    ## bumped by the tests with each change
    start*: MonoTime              ## the clock's zero: `ticks_ms` is sim_epoch - start (tests move it back)

let sim_epoch* = get_mono_time()
  ## The host HAL's clock stands still: a Hal's `ticks_ms` is how far a test has
  ## moved its `start` back from this (0 as it starts), never real time, so a
  ## test sees the same times on a slow machine as on a fast one.

var sim_usb_at_power_on* = true
  ## USB up as the next Hal starts (tests: plugged in later).

var sim_held_at_power_on*: seq[int]
  ## Switches held down as the next Hal starts (tests: a switch held at power-on).

proc init*(_: typedesc[Hal], board: Board): Hal =
  result.board = board
  result.sw_down = new_seq[bool](board.switch_count)
  for i in sim_held_at_power_on:
    if i in 0 ..< board.switch_count: result.sw_down[i] = true
  result.pixels = new_seq[Color](max(1, board.switch_count * max(1, board.leds.per_switch)))
  result.adc = new_seq[int](board.expression.len)
  result.adc_counts = new_seq[int](board.expression.len)
  for v in result.adc_counts.mitems: v = -1
  result.battery_pct = 82
  result.usb_mounted = sim_usb_at_power_on
  result.backlight_pct = 100
  result.start = sim_epoch

proc deinit*(self: var Hal) = discard

proc usb_task*(self: var Hal) = discard ## no USB stack to pump on the host

proc usb_start*(self: var Hal, gear: bool) = self.gear = gear

proc gear_changes*(self: Hal): uint32 = self.gear_change_count

proc gear_state*(self: Hal): tuple[attached, midi: bool, name: string] =
  if self.gear: (self.gear_attached, self.gear_midi, self.gear_name) else: (false, false, "")

proc ticks_ms*(self: Hal): uint32 =
  uint32((sim_epoch - self.start).in_milliseconds)

proc ticks_us*(self: Hal): uint64 =
  ## Microseconds, on the clock `ticks_ms` is of (the MIDI clock out is timed on it).
  uint64((sim_epoch - self.start).in_microseconds)

proc read_switches*(self: Hal): seq[bool] = self.sw_down

proc read_encoder*(self: var Hal): tuple[delta: int, pushed: bool, presses: int] =
  ## Host stub: tests set `enc_delta` and `enc_pushed` (or drive the engine directly).
  result = (self.enc_delta, self.enc_pushed, 0)
  self.enc_delta = 0

proc set_pixel*(self: var Hal, index: int, color: Color) =
  if index >= 0 and index < self.pixels.len: self.pixels[index] = color

proc show_pixels*(self: var Hal) = discard ## no-op on host

proc read_adc*(self: Hal, channel: int): int =
  ## Expression channel -> the ADC's 12-bit counts (0..4095), as hal_pico's.
  if channel < 0 or channel >= self.adc.len: return 0
  if channel < self.adc_counts.len and self.adc_counts[channel] >= 0: return clamp(self.adc_counts[channel], 0, 4095)
  (clamp(self.adc[channel], 0, 127) * 4095 + 63) div 127      # (`jack.raw_of_position`)

proc read_battery_pct*(self: Hal): int = self.battery_pct
proc usb_powered*(self: Hal): bool = self.on_usb
proc usb_ready*(self: Hal): bool = self.usb_mounted

proc midi_send*(self: var Hal, bytes: seq[uint8], port: MidiPort) =
  self.midi_out.add bytes
  self.sent.add (bytes, port)

proc midi_try_send*(self: var Hal, bytes: open_array[uint8], port: MidiPort): bool =
  self.midi_out.add @bytes
  self.sent.add (@bytes, port)
  true

proc midi_poll*(self: var Hal): seq[HalMidiIn] =
  result = self.midi_in_queue
  self.midi_in_queue = @[]

proc sysex_poll*(self: var Hal): seq[HalSysex] =
  result = self.sysex_in_queue
  self.sysex_in_queue = @[]

proc reboot*(self: var Hal) = self.rebooted = true

proc unique_id*(self: Hal): array[8, uint8] =
  for i, c in "ICAPTEST": result[i] = uint8(ord(c))

const SIM_BUILD_ID* = 0x7E57B11D'u32 ## the tests' firmware build

var sim_build_id* = SIM_BUILD_ID  ## (a test can make it another build: an update)

proc build_id*(self: Hal): uint32 = sim_build_id

var sim_slot*: uint8   ## the firmware slot the tests' firmware "runs" from

proc running_slot*(self: Hal): uint8 = sim_slot
proc can_update*(self: Hal): bool = true   ## over dfu/flash_region_sim
proc watchdog_feed*(self: var Hal) = inc self.watchdog_feeds
proc watchdog_stop*(self: var Hal) = self.watchdog_stopped = true

proc serial_write*(self: var Hal, text: string) =
  self.serial.add text

proc backlight_set*(self: var Hal, percent: int) =
  ## TBD-HW (SPEC §12a #1): the backlight GPIO is unknown, so this only records
  ## the request. Wire it once the probe finds the pin.
  self.backlight_pct = percent

proc radio_set*(self: var Hal, on: bool, id, power: int): bool =
  ## Host sim: record the settings; "replies" when on and the board has a radio.
  self.radio_on = on
  self.radio_id = id
  on and self.board.radio.present

# --- the kept state (live_store.nim): the same NOR model, its own power cut ----

const SIM_LIVE_LEN = int(LIVE_LEN)

var
  sim_live_on* = false            ## the region's there (off: none, as on the ESP32-S3, so
                                  ## the tests of other things don't share a pedal's state)
  sim_live*: seq[uint8]
  sim_live_ops_left* = -1         ## erases and programs before the power's cut (-1: never)
  sim_live_ops* = 0               ## erases and programs done (to cut at each in turn)

proc sim_live_ready() =
  if sim_live.len == 0:
    sim_live = new_seq[uint8](SIM_LIVE_LEN)
    for b in sim_live.mitems: b = 0xFF

proc sim_live_reset*() =
  ## A blank region (tests).
  sim_live = @[]
  sim_live_ops_left = -1
  sim_live_ops = 0

proc sim_live_power_on*() = sim_live_ops_left = -1

proc sim_live_powered(): bool =
  inc sim_live_ops
  if sim_live_ops_left == 0: return false
  if sim_live_ops_left > 0: dec sim_live_ops_left
  true

proc live_len*(self: Hal): int = (if sim_live_on: SIM_LIVE_LEN else: 0)

proc live_ptr*(self: Hal, offset: uint32): ptr UncheckedArray[uint8] =
  sim_live_ready()
  cast[ptr UncheckedArray[uint8]](sim_live[int(offset)].addr)

proc live_erase*(self: var Hal, offset, len: uint32) =
  sim_live_ready()
  do_assert offset mod 0x1000 == 0 and len mod 0x1000 == 0
  do_assert int(offset + len) <= sim_live.len
  if not sim_live_powered(): return
  for k in int(offset) ..< int(offset + len): sim_live[k] = 0xFF

proc live_program*(self: var Hal, offset: uint32, page: open_array[uint8]) =
  sim_live_ready()
  do_assert offset mod 256 == 0 and page.len mod 256 == 0
  do_assert int(offset) + page.len <= sim_live.len
  if not sim_live_powered(): return
  for k in 0 ..< page.len:
    let o = int(offset) + k
    do_assert page[k] == 0xFF or (page[k] and not sim_live[o]) == 0,
      "program needs a 0->1 (no erase) at " & $o
    sim_live[o] = sim_live[o] and page[k]

proc charge_enable*(self: var Hal, on: bool) =
  ## Host sim: the real STD10 drives GP6 (active-high); here we just record it.
  self.charge_on = on

# --- config persistence ----------------------------------------------------
# A module-global stands in for NVM so it survives repeated boot() calls within
# one process (lets the persistence round-trip be unit-tested). Stores the bare
# payload; the device backend adds a magic/hash header on real flash.

var sim_flash: array[CONFIG_MAX, char]   ## the config region (less its header)
var sim_flash_len = 0

proc flash_save*(self: Hal, payload: string) =
  ## Into a region that stays where it is, as flash does (the config reads its
  ## advanced source there in place: `config_in_place`).
  if payload.len > sim_flash.len: return       # (as the device: too big, refused)
  for i, c in payload: sim_flash[i] = c
  sim_flash_len = payload.len
proc flash_load*(self: Hal): string =
  result = new_string(sim_flash_len)
  for i in 0 ..< sim_flash_len: result[i] = sim_flash[i]
proc flash_clear*(self: Hal) = sim_flash_len = 0
proc config_in_place*(self: Hal): tuple[data: ptr UncheckedArray[char], len: int] =
  ## The stored config where it is (nil, 0: none).
  if sim_flash_len == 0: (nil, 0)
  else: (cast[ptr UncheckedArray[char]](addr sim_flash[0]), sim_flash_len)

var sim_cfg_stage: array[CONFIG_MAX, char]   ## (the device's staging buffer: `config_staging`)

proc config_staging*(self: Hal, n: int): ptr UncheckedArray[char] =
  ## Where a config of `n` bytes is put to be saved (`flash_save_staged`).
  if n <= 0 or n > sim_cfg_stage.len: nil else: cast[ptr UncheckedArray[char]](addr sim_cfg_stage[0])

proc flash_save_staged*(self: Hal, n: int) =
  if n <= 0 or n > sim_cfg_stage.len: return
  for i in 0 ..< n: sim_flash[i] = sim_cfg_stage[i]
  sim_flash_len = n

var sim_rules: seq[uint8]

proc rules_load*(self: Hal): tuple[data: ptr UncheckedArray[uint8], len: int] =
  if sim_rules.len == 0: (nil, 0)
  else: (cast[ptr UncheckedArray[uint8]](sim_rules[0].addr), sim_rules.len)

proc rules_save*(self: Hal, program: open_array[uint8]): bool =
  sim_rules = @program
  true

# --- saved rigs (rig_store.nim): a NOR-flash model -----------------------------
# Like dfu/flash_region_sim: erase sets a 4 KB sector to 0xFF, programming only
# clears bits (a program needing a 0->1 trips an assert), and the tests can cut
# the power: after `sim_rigs_ops_left` more erases or programs, nothing more is
# written (as if it went dark there), until `sim_rigs_power_on`. It holds the
# flash from the saved rigs' region to `sim_flash_size` (2 MB unless a test
# says more), and refuses an erase or program outside the store's areas.

var
  sim_rigs*: seq[uint8]           ## flash from RIGS_OFFSET on
  sim_flash_size* = 0x200000'u32  ## the flash the pedal's said to use (`flash_chip.flash_size`)
  sim_rigs_ops_left* = -1         ## erases and programs before the power's cut (-1: never)
  sim_rigs_ops* = 0               ## erases and programs done (to cut at each in turn)

from ../dfu/layout import RIGS_OFFSET, LIVE_OFFSET

const SIM_RIGS_AT* = RIGS_OFFSET ## (where the store's region starts at the lowest)

proc sim_rigs_ready() =
  let want = int(sim_flash_size - SIM_RIGS_AT)
  if sim_rigs.len != want:
    sim_rigs = new_seq[uint8](want)
    for b in sim_rigs.mitems: b = 0xFF

proc sim_rigs_reset*(size = 0x200000'u32) =
  ## A blank flash of `size` (tests).
  sim_flash_size = size
  sim_rigs = @[]
  sim_rigs_ops_left = -1
  sim_rigs_ops = 0

proc sim_rigs_power_on*() = sim_rigs_ops_left = -1

proc sim_rigs_powered(): bool =
  inc sim_rigs_ops
  if sim_rigs_ops_left == 0: return false
  if sim_rigs_ops_left > 0: dec sim_rigs_ops_left
  true

proc sim_in_areas(offset, len: uint32): bool =
  ## (flash_chip.in_rig_areas)
  (offset >= SIM_RIGS_AT and offset + len <= LIVE_OFFSET) or
    (offset >= 0x200000'u32 and offset + len <= sim_flash_size)

proc flash_size*(self: Hal): uint32 = sim_flash_size

proc rigs_ptr*(self: Hal, offset: uint32): ptr UncheckedArray[uint8] =
  sim_rigs_ready()
  do_assert offset >= SIM_RIGS_AT and offset < sim_flash_size
  cast[ptr UncheckedArray[uint8]](sim_rigs[int(offset - SIM_RIGS_AT)].addr)

proc rigs_erase*(self: var Hal, sector: uint32) =
  sim_rigs_ready()
  do_assert sector mod 0x1000 == 0 and sim_in_areas(sector, 0x1000)
  if not sim_rigs_powered(): return
  let o = int(sector - SIM_RIGS_AT)
  for k in o ..< o + 0x1000: sim_rigs[k] = 0xFF

proc rigs_program*(self: var Hal, offset: uint32, page: open_array[uint8]) =
  sim_rigs_ready()
  do_assert offset mod 256 == 0 and page.len mod 256 == 0 and sim_in_areas(offset, uint32(page.len))
  if not sim_rigs_powered(): return
  for k in 0 ..< page.len:
    let o = int(offset - SIM_RIGS_AT) + k
    # (0xFF leaves a byte as it is: how a commit or a delete programs part of a page)
    do_assert page[k] == 0xFF or (page[k] and not sim_rigs[o]) == 0,
      "program needs a 0->1 (no erase) at " & $o
    sim_rigs[o] = sim_rigs[o] and page[k]

# --- the rules program, made in place (a saved rig's, inflated) ------------

var sim_stage: seq[uint8]

proc rules_stage*(self: var Hal): ptr UncheckedArray[uint8] =
  if sim_stage.len == 0: sim_stage = new_seq[uint8](PROGRAM_MAX)
  cast[ptr UncheckedArray[uint8]](sim_stage[0].addr)

proc rules_save_staged*(self: var Hal, n: int): bool =
  if n <= 0: return self.rules_save([])
  result = self.rules_save(sim_stage.to_open_array(0, n - 1))
  sim_stage = @[]

proc rules_unstage*(self: var Hal) = sim_stage = @[]
