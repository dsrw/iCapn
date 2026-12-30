## Host HAL backend (included by hal.nim on `-d:sim_host` builds): the
## firmware's own code run on a host (the simulator's wasm build,
## `sim/host/`), with no CPU emulated. The hardware is plain memory
## (`host/state.nim`) the host writes inputs into and reads outputs from between
## passes; the display is LVGL flushing into a framebuffer (`host/display.nim`).
##
## What it reads mirrors the RP2040 HAL's arithmetic (ADC averaging and scaling,
## the battery divider), so the firmware sees the same numbers it does under the
## emulator. Not modeled: the radio (no module answers), DIN, real flash.

import ./host/state

const
  ADC_FULL = 4095      ## 12-bit ADC, as on the RP2040
  ADC_REF_MV = 3300
  BATT_DIV_NUM = 345   ## adc_mv = vbat_mv * 0.345 (hal_pico.nim)
  BATT_EMPTY_MV = 2000
  BATT_FULL_MV = 2900
  # The battery-presence probe's timing (io_core.nim; hal_pico.nim has the why).
  BATT_EARLY_MS* = 250'u32
  BATT_LATE_MS*  = 900'u32
  BATT_DROP_MV*  = 350
  BATT_ABSENT_MV* = 700
  BATT_PROBE_MS* = 8000'u32
  BATT_FIRST_PROBE_MS* = 3000'u32

type
  MidiParser = object
    ## Running-status MIDI byte parser (as hal_pico.nim's).
    status: uint8
    data1: uint8
    have_d1: bool

  Hal* = object
    board*: Board
    pixels*: seq[Color]
    midi_in_queue*: seq[HalMidiIn]
    usb_parser: MidiParser
    usb_sysex: SysexAssembler
    sysex_in_queue: seq[HalSysex]
    gear*: bool                   ## gear mode (`usb_start`): USB MIDI as ever, no SysEx for an editor
    bends*: bool                  ## the tuner's up: pitch bends are queued (TUNER.md); else dropped

proc init*(_: typedesc[Hal], board: Board): Hal =
  ## The host sizes `host_io` for the board (`host_io_reset`) before this.
  result.board = board
  result.pixels = new_seq[Color](max(1, board.switch_count * max(1, board.leds.per_switch)))

proc deinit*(self: var Hal) = discard
proc usb_task*(self: var Hal) = discard

proc usb_start*(self: var Hal, gear: bool) =
  ## The host has no USB: gear mode only keeps SysEx from an editor out.
  self.gear = gear

proc gear_changes*(self: Hal): uint32 = 0
proc gear_state*(self: Hal): tuple[attached, midi: bool, name: string] = discard

proc ticks_ms*(self: Hal): uint32 = uint32(host_io.now_us div 1000)

proc read_switches*(self: Hal): seq[bool] =
  result = new_seq[bool](self.board.switch_count)
  for i in 0 ..< min(result.len, host_io.switches.len):
    result[i] = host_io.switches[i]

proc read_encoder*(self: var Hal): tuple[delta: int, pushed: bool, presses: int] =
  if not self.board.encoder.present: return (0, false, 0)
  result = (host_io.enc_delta, host_io.enc_pushed, host_io.enc_presses)
  host_io.enc_delta = 0
  host_io.enc_presses = 0

proc set_pixel*(self: var Hal, index: int, color: Color) =
  if index >= 0 and index < self.pixels.len: self.pixels[index] = color

proc show_pixels*(self: var Hal) =
  for i, c in self.pixels:
    if i >= host_io.pixels.len: break
    let w = (uint32(c.r) shl 16) or (uint32(c.g) shl 8) or uint32(c.b)
    if host_io.pixels[i] != w:
      host_io.pixels[i] = w
      host_io.pixels_dirty = true

proc read_adc*(self: Hal, channel: int): int =
  ## Expression channel -> 0..127, as hal_pico's 16-sample average scales it.
  if channel < 0 or channel >= host_io.exp_raw.len: return 0
  clamp(host_io.exp_raw[channel], 0, ADC_FULL) * 127 div ADC_FULL

proc read_battery_mv*(self: Hal): int =
  if not self.board.battery_adc.is_known: return 0
  # The sense divider onto the 12-bit ADC and back, rounding as the RP2040 does.
  let raw = clamp(int(float(host_io.battery_mv) * 0.345 * float(ADC_FULL) / float(ADC_REF_MV) + 0.5),
                  0, ADC_FULL)
  (raw * ADC_REF_MV div ADC_FULL) * 1000 div BATT_DIV_NUM

proc read_battery_pct*(self: Hal): int =
  if not self.board.battery_adc.is_known: return 100
  clamp((self.read_battery_mv() - BATT_EMPTY_MV) * 100 div (BATT_FULL_MV - BATT_EMPTY_MV), 0, 100)

proc usb_powered*(self: Hal): bool = host_io.on_usb
proc usb_ready*(self: Hal): bool = true
  ## (The host's MIDI goes to the page from the start.)

proc battery_present_slope*(early_mv, late_mv: int): bool =
  (early_mv - late_mv) < BATT_DROP_MV and early_mv > BATT_ABSENT_MV

proc midi_send*(self: var Hal, bytes: seq[uint8], port: MidiPort) =
  ## USB MIDI goes to the host; the radio and DIN go nowhere.
  if port == PORT_USB: host_io.midi_out.add bytes

proc midi_try_send*(self: var Hal, bytes: open_array[uint8], port: MidiPort): bool =
  ## (The host's MIDI out never fills.)
  if port != PORT_USB: return false
  host_io.midi_out.add bytes
  true

proc feed(self: var Hal, parser: var MidiParser, b: uint8, port: MidiPort) =
  if b >= 0xF8'u8:
    # Real-time bytes (anywhere, even inside a message): the clock and Start
    # pace pads' pulsing and blinking (PADS.md); the rest are dropped.
    if b in [0xF8'u8, 0xFA'u8, 0xFB'u8, 0xFC'u8]:
      self.midi_in_queue.add HalMidiIn(realtime: b, port: port)
    return
  if (b and 0x80'u8) != 0:
    let hi = b and 0xF0'u8
    if hi in [0x80'u8, 0x90'u8, 0xA0'u8, 0xB0'u8, 0xC0'u8, 0xD0'u8, 0xE0'u8]:
      parser.status = b
      parser.have_d1 = false
    else:
      parser.status = 0
    return
  if parser.status == 0: return
  let hi = parser.status and 0xF0'u8
  let ch = int(parser.status and 0x0F'u8) + 1
  case hi
  of 0xC0'u8:
    self.midi_in_queue.add HalMidiIn(msg: program_change(ch, b and 0x7F'u8), port: port)
  of 0xD0'u8: discard
  of 0x80'u8, 0x90'u8, 0xA0'u8, 0xB0'u8, 0xE0'u8:
    if not parser.have_d1:
      parser.data1 = b and 0x7F'u8
      parser.have_d1 = true
    else:
      let d1 = parser.data1
      let d2 = b and 0x7F'u8
      parser.have_d1 = false
      case hi
      of 0xB0'u8: self.midi_in_queue.add HalMidiIn(msg: cc(ch, d1, d2), port: port)
      of 0x90'u8:
        let m = (if d2 == 0: note_off(ch, d1) else: note_on(ch, d1, d2))
        self.midi_in_queue.add HalMidiIn(msg: m, port: port)
      of 0x80'u8: self.midi_in_queue.add HalMidiIn(msg: note_off(ch, d1, d2), port: port)
      of 0xE0'u8:   # pitch bend: only the tuner's (TUNER.md), only while it's up
        if self.bends:
          self.midi_in_queue.add HalMidiIn(msg: MidiMsg(channel: ch, data1: d1, data2: d2), bend: true, port: port)
      else: discard # poly aftertouch
  else: discard

proc midi_poll*(self: var Hal): seq[HalMidiIn] =
  for b in host_io.midi_in:
    if not self.gear and self.usb_sysex.feed(b):
      self.sysex_in_queue.add HalSysex(bytes: self.usb_sysex.message, port: PORT_USB)
    self.feed(self.usb_parser, b, PORT_USB)
  host_io.midi_in.set_len(0)
  result = self.midi_in_queue
  self.midi_in_queue = @[]

proc sysex_poll*(self: var Hal): seq[HalSysex] =
  result = self.sysex_in_queue
  self.sysex_in_queue = @[]

proc reboot*(self: var Hal) = host_io.rebooted = true

proc unique_id*(self: Hal): array[8, uint8] = host_io.unique_id

proc build_id*(self: Hal): uint32 = 0
  ## None: the host engine isn't a firmware image (the editor doesn't check it).

proc running_slot*(self: Hal): uint8 = 0
proc can_update*(self: Hal): bool = false
  ## No: there's no flash or bootloader to update (SYSEX-DFU.md).
proc watchdog_feed*(self: var Hal) = discard
proc watchdog_stop*(self: var Hal) = discard

proc serial_write*(self: var Hal, text: string) =
  if host_io.serial.len < 65536: host_io.serial.add text

proc backlight_set*(self: var Hal, percent: int) = host_io.backlight = percent

proc radio_set*(self: var Hal, on: bool, id, power: int): bool =
  ## No radio module answers here (as under the emulator).
  false

proc charge_enable*(self: var Hal, on: bool) = host_io.charging = on

# --- flash: the config and the rules program, held by the host ------------------

proc flash_save*(self: Hal, payload: string) = host_io.config = payload
proc flash_load*(self: Hal): string = host_io.config
proc flash_clear*(self: Hal) = host_io.config = ""
proc config_in_place*(self: Hal): tuple[data: ptr UncheckedArray[char], len: int] = (nil, 0)
proc config_staging*(self: Hal, n: int): ptr UncheckedArray[char] = nil
  ## None: `flash_save` takes the config as a string.
proc flash_save_staged*(self: Hal, n: int) = discard
  ## None: the host's store is the page's, which can replace it (its config is
  ## read into RAM; the host engine has none of the pedal's limits).

proc rules_load*(self: Hal): tuple[data: ptr UncheckedArray[uint8], len: int] =
  if host_io.rules.len == 0: (nil, 0)
  else: (cast[ptr UncheckedArray[uint8]](host_io.rules[0].addr), host_io.rules.len)

proc rules_save*(self: Hal, program: open_array[uint8]): bool =
  if 12 + program.len > 16 * 1024: return false   # the device's flash region
  host_io.rules = @program
  true

# --- saved rigs (rig_store.nim): held by the host, in RAM ------------------------
# A 2 MB pedal's (the region below the kept state: no flash past 2 MB here).

from ../dfu/layout import RIGS_OFFSET, RIGS_LEN

const
  HOST_RIGS_AT = RIGS_OFFSET       ## (the region at the lowest floor: no slots here)
  HOST_RIGS_LEN = int(RIGS_LEN)

proc rigs_ready() =
  if host_io.rigs.len == 0:
    host_io.rigs = new_seq[uint8](HOST_RIGS_LEN)
    for b in host_io.rigs.mitems: b = 0xFF

proc flash_size*(self: Hal): uint32 = 0x200000'u32

proc rigs_ptr*(self: Hal, offset: uint32): ptr UncheckedArray[uint8] =
  rigs_ready()
  cast[ptr UncheckedArray[uint8]](host_io.rigs[int(offset - HOST_RIGS_AT)].addr)

proc rigs_erase*(self: var Hal, sector: uint32) =
  rigs_ready()
  let o = int(sector - HOST_RIGS_AT)
  for k in o ..< o + 0x1000: host_io.rigs[k] = 0xFF

proc rigs_program*(self: var Hal, offset: uint32, page: open_array[uint8]) =
  rigs_ready()
  let o = int(offset - HOST_RIGS_AT)
  for k in 0 ..< page.len: host_io.rigs[o + k] = host_io.rigs[o + k] and page[k]

# --- the rules program, made in place (a saved or demo rig's, inflated) ------------

var host_stage: seq[uint8]

proc rules_stage*(self: var Hal): ptr UncheckedArray[uint8] =
  if host_stage.len == 0: host_stage = new_seq[uint8](16 * 1024 - 12)
  cast[ptr UncheckedArray[uint8]](host_stage[0].addr)

proc rules_save_staged*(self: var Hal, n: int): bool =
  if n <= 0: return self.rules_save([])
  result = self.rules_save(host_stage.to_open_array(0, n - 1))
  host_stage = @[]

proc rules_unstage*(self: var Hal) = host_stage = @[]

# --- the kept state (live_store.nim): held by the host, in RAM -------------------

const HOST_LIVE_LEN = 0x4000       ## (dfu/layout.nim's LIVE_LEN)

proc live_ready() =
  if host_io.live.len == 0:
    host_io.live = new_seq[uint8](HOST_LIVE_LEN)
    for b in host_io.live.mitems: b = 0xFF

proc live_len*(self: Hal): int = HOST_LIVE_LEN

proc live_ptr*(self: Hal, offset: uint32): ptr UncheckedArray[uint8] =
  live_ready()
  cast[ptr UncheckedArray[uint8]](host_io.live[int(offset)].addr)

proc live_erase*(self: var Hal, offset, len: uint32) =
  live_ready()
  for k in int(offset) ..< int(offset + len): host_io.live[k] = 0xFF

proc live_program*(self: var Hal, offset: uint32, page: open_array[uint8]) =
  live_ready()
  for k in 0 ..< page.len: host_io.live[int(offset) + k] = host_io.live[int(offset) + k] and page[k]
