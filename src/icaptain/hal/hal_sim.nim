## Host/sim HAL backend (included by hal.nim on non-pico builds).
##
## Keeps hardware state in memory so the firmware runs on a laptop: switches are
## driven programmatically (tests, a future serial console), pixels and the
## backlight are recorded, MIDI out is captured, MIDI in is a feed queue. This
## is also the substrate for the headless DIY path during development.

import std/[times, monotimes]

type
  Hal* = object
    board*: Board
    sw_down*: seq[bool]           ## current switch states (driven by tests)
    pixels*: seq[Color]           ## per-pixel color, len = switches*per_switch
    adc*: seq[int]                ## last raw ADC per expression channel (0..127)
    enc_delta*: int               ## encoder detents turned since the last read (tests)
    battery_pct*: int
    on_usb*: bool                 ## USB power present (tests set it)
    backlight_pct*: int           ## TBD-HW: recorded only
    charge_on*: bool              ## TBD-HW: recorded only
    radio_on*: bool               ## recorded only
    radio_id*: int
    midi_out*: seq[seq[uint8]]    ## captured outgoing MIDI frames
    midi_in_queue*: seq[HalMidiIn]
    sysex_in_queue*: seq[HalSysex]  ## tests push whole messages here
    rebooted*: bool
    watchdog_feeds*: int          ## a trial's watchdog, fed...
    watchdog_stopped*: bool       ## ...and stopped (confirmed)
    serial*: string               ## captured serial (probe output)
    gear*: bool                   ## gear mode (`usb_start`)
    gear_attached*, gear_midi*: bool   ## the device on the port, in gear mode (tests set it)
    gear_name*: string
    gear_change_count*: uint32    ## bumped by the tests with each change
    start*: MonoTime

var sim_held_at_power_on*: seq[int]
  ## Switches held down as the next Hal starts (tests: a switch held at power-on).

proc init*(_: typedesc[Hal], board: Board): Hal =
  result.board = board
  result.sw_down = new_seq[bool](board.switch_count)
  for i in sim_held_at_power_on:
    if i in 0 ..< board.switch_count: result.sw_down[i] = true
  result.pixels = new_seq[Color](max(1, board.switch_count * max(1, board.leds.per_switch)))
  result.adc = new_seq[int](board.expression.len)
  result.battery_pct = 82
  result.backlight_pct = 100
  result.start = get_mono_time()

proc deinit*(self: var Hal) = discard

proc usb_task*(self: var Hal) = discard ## no USB stack to pump on the host

proc usb_start*(self: var Hal, gear: bool) = self.gear = gear

proc gear_changes*(self: Hal): uint32 = self.gear_change_count

proc gear_state*(self: Hal): tuple[attached, midi: bool, name: string] =
  if self.gear: (self.gear_attached, self.gear_midi, self.gear_name) else: (false, false, "")

proc ticks_ms*(self: Hal): uint32 =
  uint32((get_mono_time() - self.start).in_milliseconds)

proc read_switches*(self: Hal): seq[bool] = self.sw_down

proc read_encoder*(self: var Hal): tuple[delta: int, pushed: bool, presses: int] =
  ## Host stub: tests set `enc_delta` (or drive the engine directly).
  result = (self.enc_delta, false, 0)
  self.enc_delta = 0

proc set_pixel*(self: var Hal, index: int, color: Color) =
  if index >= 0 and index < self.pixels.len: self.pixels[index] = color

proc show_pixels*(self: var Hal) = discard ## no-op on host

proc read_adc*(self: Hal, channel: int): int =
  if channel >= 0 and channel < self.adc.len: self.adc[channel] else: 0

proc read_battery_pct*(self: Hal): int = self.battery_pct
proc usb_powered*(self: Hal): bool = self.on_usb

proc midi_send*(self: var Hal, bytes: seq[uint8], port: MidiPort) =
  self.midi_out.add bytes

proc midi_try_send*(self: var Hal, bytes: open_array[uint8], port: MidiPort): bool =
  self.midi_out.add @bytes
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

proc build_id*(self: Hal): uint32 = SIM_BUILD_ID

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

proc charge_enable*(self: var Hal, on: bool) =
  ## Host sim: the real STD10 drives GP6 (active-high); here we just record it.
  self.charge_on = on

# --- config persistence ----------------------------------------------------
# A module-global stands in for NVM so it survives repeated boot() calls within
# one process (lets the persistence round-trip be unit-tested). Stores the bare
# payload; the device backend adds a magic/hash header on real flash.

var sim_flash = ""

proc flash_save*(self: Hal, payload: string) = sim_flash = payload
proc flash_load*(self: Hal): string = sim_flash
proc flash_clear*(self: Hal) = sim_flash = ""

var sim_rules: seq[uint8]

proc rules_load*(self: Hal): tuple[data: ptr UncheckedArray[uint8], len: int] =
  if sim_rules.len == 0: (nil, 0)
  else: (cast[ptr UncheckedArray[uint8]](sim_rules[0].addr), sim_rules.len)

proc rules_save*(self: Hal, program: open_array[uint8]): bool =
  sim_rules = @program
  true
