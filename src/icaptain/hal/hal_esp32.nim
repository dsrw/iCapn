## ESP32-S3 HAL backend (included by hal.nim on `-d:esp32` builds; ESP32-S3.md).
##
## The same proc set as hal_pico, over ESP-IDF through the small C layer in
## `esp32/main/` (`hal/esp32/glue.nim`): footswitch GPIOs (active-low,
## pull-ups, an edge wakes the pedal task), the WS2812 chain on the RMT,
## expression pedals on ADC1, USB (a TinyUSB MIDI + CDC device, or the host of
## a MIDI device: gear mode), BLE MIDI as the wireless port (`PORT_AIR`), and
## the config and the rules program in NVS.
##
## Firmware updates go into the other OTA slot (`dfu/receive_esp32.nim`,
## `esp32/main/icap_esp_ota.c`). Not here (yet): the display (the boards are
## headless), DIN, a battery.

import std/sequtils
import ./esp32/glue
import ../ble_midi
from ../dfu/layout import CONFIG_MAX, PROGRAM_MAX

const
  ADC_FULL = 4095              ## 12-bit ADC1
  LED_REFRESH_MS = 500'u32     ## re-stream unchanged WS2812 pixels this often (noise guard)
  MIDI_IN_BYTES = 512          ## USB MIDI in taken a pass (as hal_pico)
  BLE_IN_PACKETS = 16          ## BLE MIDI packets taken a pass
  BLE_OUT_MAX = 96             ## BLE packets waiting at most (a central that stopped
                               ## reading: the oldest go, rather than the heap)
  BLE_NAME = "iCap'n MIDI"     ## what the central lists (the editor finds /icap'?n/i)
  KEY_CONFIG = "config"        ## NVS keys
  KEY_RULES = "rules"

type
  MidiParser = object
    ## Running-status MIDI byte parser (as hal_pico.nim's).
    status: uint8
    data1: uint8
    have_d1: bool

  Hal* = object
    board*: Board
    pixels*: seq[Color]
    pixels_dirty: bool
    pixels_shown_ms: uint32
    midi_in_queue*: seq[HalMidiIn]
    usb_parser: MidiParser
    air_parser: MidiParser
    sysex_in_queue: seq[HalSysex]
    enc_accum: int
    gear*: bool                   ## USB is the host of a MIDI device (gear mode)
    bends*: bool                  ## the tuner's up: pitch bends are queued (TUNER.md); else dropped
    usb_up: bool                  ## the USB stack's started
    ble_up: bool                  ## the BLE stack's started
    ble_on: bool                  ## ...and advertising / connectable (Wireless on)
    ble_tx: BleMidiTx
    ble_rx: BleMidiRx
    wire: seq[uint8]              ## the WS2812 bytes, GRB

proc is_ble(b: Board): bool = b.radio.present and b.radio.kind == RK_BLE_MIDI

# --- lifecycle -------------------------------------------------------------

proc init*(_: typedesc[Hal], board: Board): Hal =
  result.board = board
  result.pixels = new_seq[Color](max(1, board.switch_count * max(1, board.leds.per_switch)))
  result.pixels_dirty = true
  # Footswitches: to ground, with the internal pull-ups; any edge wakes the
  # pedal task, which then reads them all.
  for p in board.switches:
    if p.is_known: icap_esp_pin_input(cint(p), 1, true)
  if board.encoder.present:
    # Pulled up, decoded in their interrupt (which wakes the pedal task too).
    if board.encoder.a.is_known and board.encoder.b.is_known:
      # A/B passed swapped, as hal_pico does (the STD10's phase order); a board
      # that turns the wrong way swaps them in its descriptor.
      icap_esp_encoder_init(cint(board.encoder.b), cint(board.encoder.a),
        cint(if board.encoder.push.is_known: board.encoder.push else: -1))
  if board.leds.pin.is_known:
    discard icap_esp_ws2812_init(cint(board.leds.pin))
  for p in board.expression:
    # ADC1, pulled down so an unplugged jack reads a steady 0 (as on the Pico).
    if p.is_known: discard icap_esp_adc_setup(cint(p))
  result.ble_tx = BleMidiTx.init()
  # BLE comes up here, idle: `radio_set` (the Wireless setting) starts it advertising.
  if board.is_ble: result.ble_up = icap_esp_ble_init(BLE_NAME)
  # USB comes up last, once the role is known (`usb_start`).

proc usb_start*(self: var Hal, gear: bool) =
  ## Start USB in its role for this power-on: a device (a computer, the editor)
  ## or the host of a MIDI device (gear mode). As a device it's pumped here
  ## until a computer has set it up (capped), as hal_pico does.
  self.gear = gear
  self.usb_up = icap_esp_usb_init(gear)
  if self.usb_up and not gear:
    let t0 = icap_esp_time_us()
    while not icap_esp_usb_ready() and icap_esp_time_us() - t0 < 400_000'u64:
      icap_esp_usb_task()
      icap_esp_wait_ms(1)

proc gear_changes*(self: Hal): uint32 =
  if self.gear and self.usb_up: icap_esp_gear_changes() else: 0

proc gear_state*(self: Hal): tuple[attached, midi: bool, name: string] =
  if not (self.gear and self.usb_up): return
  let st = icap_esp_gear_state()
  result.attached = (st and 1) != 0
  result.midi = (st and 2) != 0
  if (st and 4) != 0: result.name = $icap_esp_gear_name()

proc deinit*(self: var Hal) = discard

proc ticks_ms*(self: Hal): uint32 = uint32(icap_esp_time_us() div 1000'u64)

# --- BLE MIDI out --------------------------------------------------------------

proc ble_pump(self: var Hal) =
  ## Notify what's waiting, while the stack takes it.
  if not self.ble_up: return
  if not icap_esp_ble_ready():
    self.ble_tx.packets.set_len(0)            # nobody listening: nothing to keep
    return
  var sent = 0
  while sent < self.ble_tx.packets.len:
    let p = self.ble_tx.packets[sent]
    if not icap_esp_ble_notify(unsafe_addr p[0], uint32(p.len)): break
    inc sent
  if sent > 0: self.ble_tx.packets.delete(0 ..< sent)
  if self.ble_tx.packets.len > BLE_OUT_MAX:
    self.ble_tx.packets.delete(0 ..< self.ble_tx.packets.len - BLE_OUT_MAX)

proc ble_send(self: var Hal, bytes: open_array[uint8]) =
  if not (self.ble_up and self.ble_on and icap_esp_ble_ready()): return
  self.ble_tx.set_payload(icap_esp_ble_payload())
  self.ble_tx.add(bytes, self.ticks_ms)
  self.ble_tx.flush()
  self.ble_pump()

proc usb_task*(self: var Hal) =
  ## Pump USB (device or host) and whatever BLE couldn't take last time;
  ## call every pass.
  if self.usb_up: icap_esp_usb_task()
  if self.ble_tx.packets.len > 0: self.ble_pump()

# --- switches --------------------------------------------------------------

proc read_switches*(self: Hal): seq[bool] =
  result = new_seq[bool](self.board.switch_count)
  for i in 0 ..< self.board.switches.len:
    let p = self.board.switches[i]
    if p.is_known: result[i] = not icap_esp_pin_get(cint(p))   # active-low

# --- pixels ----------------------------------------------------------------

proc set_pixel*(self: var Hal, index: int, color: Color) =
  if index >= 0 and index < self.pixels.len and self.pixels[index] != color:
    self.pixels[index] = color
    self.pixels_dirty = true

proc show_pixels*(self: var Hal) =
  ## Stream the chain (GRB) when a pixel changed, and every LED_REFRESH_MS
  ## regardless (a pixel garbled by noise doesn't stay wrong).
  if not self.board.leds.pin.is_known: return
  let now = self.ticks_ms
  if not self.pixels_dirty and now - self.pixels_shown_ms < LED_REFRESH_MS: return
  self.wire.set_len(self.pixels.len * 3)
  for i, c in self.pixels:
    self.wire[i * 3] = c.g
    self.wire[i * 3 + 1] = c.r
    self.wire[i * 3 + 2] = c.b
  icap_esp_ws2812_show(addr self.wire[0], uint32(self.wire.len))
  self.pixels_dirty = false
  self.pixels_shown_ms = now

# --- ADC -------------------------------------------------------------------

proc read_adc*(self: Hal, channel: int): int =
  ## Expression channel -> 0..127 (a 16-sample average, as hal_pico).
  if channel < 0 or channel >= self.board.expression.len: return 0
  let p = self.board.expression[channel]
  if not p.is_known: return 0
  var acc = 0
  for i in 0 ..< 16:
    let v = icap_esp_adc_read(cint(p))
    if v < 0: return 0
    acc += int(v)
  (acc div 16) * 127 div ADC_FULL

proc read_battery_mv*(self: Hal): int = 0
  ## No battery on these boards.
proc read_battery_pct*(self: Hal): int = 100

proc usb_powered*(self: Hal): bool = icap_esp_usb_powered()

proc usb_ready*(self: Hal): bool = self.usb_up and icap_esp_usb_ready()
  ## A computer mounted the pedal, or (gear mode) a MIDI device is ready.

# --- MIDI out --------------------------------------------------------------

proc usb_write_all(self: var Hal, bytes: open_array[uint8]) =
  ## Everything, pumping the stack while its FIFO's full (up to 100 ms: a
  ## computer that stopped reading isn't waited on forever).
  if bytes.len == 0 or not icap_esp_usb_ready(): return
  var sent = 0
  let t0 = icap_esp_time_us()
  while sent < bytes.len and icap_esp_usb_ready():
    sent += int(icap_esp_usb_write(unsafe_addr bytes[sent], uint32(bytes.len - sent)))
    if sent < bytes.len:
      if icap_esp_time_us() - t0 > 100_000'u64: break
      icap_esp_usb_task()

proc midi_send*(self: var Hal, bytes: seq[uint8], port: MidiPort) =
  if bytes.len == 0: return
  case port
  of PORT_USB:
    if self.usb_up: self.usb_write_all(bytes)
  of PORT_AIR:
    if self.board.is_ble: self.ble_send(bytes)
  of PORT_DIN: discard          # no DIN on these boards yet

proc midi_try_send*(self: var Hal, bytes: open_array[uint8], port: MidiPort): bool =
  ## A whole SysEx frame, only if it all goes at once (the mirror's streams,
  ## which must never hold the pedal up). USB only, as on the Pico.
  if port != PORT_USB or not self.usb_up or self.gear or bytes.len == 0: return false
  if not icap_esp_usb_ready(): return false
  let n = int(icap_esp_usb_write(unsafe_addr bytes[0], uint32(bytes.len)))
  if n == bytes.len: return true
  if n > 0: self.usb_write_all(bytes.to_open_array(n, bytes.len - 1))   # started: finish it
  n > 0

# --- encoder ----------------------------------------------------------------

proc read_encoder*(self: var Hal): tuple[delta: int, pushed: bool, presses: int] =
  let e = self.board.encoder
  if not (e.present and e.a.is_known and e.b.is_known): return (0, false, 0)
  const QUARTERS_PER_DETENT = 2
  self.enc_accum += int(icap_esp_encoder_take())
  let steps = self.enc_accum div QUARTERS_PER_DETENT
  self.enc_accum -= steps * QUARTERS_PER_DETENT
  result.delta = steps
  if e.push.is_known:
    result.pushed = not icap_esp_pin_get(cint(e.push))
    result.presses = int(icap_esp_encoder_presses_take())

# --- MIDI in ---------------------------------------------------------------

proc feed(self: var Hal, parser: var MidiParser, b: uint8, port: MidiPort) =
  ## One raw MIDI byte through a running-status parser (as hal_pico's).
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

var
  usb_sysex, air_sysex: SysexAssembler   ## static: MAX_FRAME each, off the heap
  midi_in_buf: array[MIDI_IN_BYTES, uint8]
  ble_packet: array[BLE_MIDI_MAX_PAYLOAD + 8, uint8]
  ble_bytes: seq[uint8]

proc midi_poll*(self: var Hal): seq[HalMidiIn] =
  # USB: what's come in (from a computer, or the gear). In gear mode the
  # device's SysEx is its own: no editor talks to the pedal there.
  if self.usb_up:
    let nu = int(icap_esp_usb_read(addr midi_in_buf[0], uint32(MIDI_IN_BYTES)))
    for i in 0 ..< nu:
      let b = midi_in_buf[i]
      if not self.gear and usb_sysex.feed(b):
        self.sysex_in_queue.add HalSysex(bytes: usb_sysex.message, port: PORT_USB)
      self.feed(self.usb_parser, b, PORT_USB)
  # BLE MIDI (the wireless port): packets back to bytes, then as USB's.
  if self.ble_up:
    for _ in 0 ..< BLE_IN_PACKETS:
      let n = icap_esp_ble_take(addr ble_packet[0], uint32(ble_packet.len))
      if n <= 0: break
      ble_bytes.set_len(0)
      if self.ble_on: self.ble_rx.decode(ble_packet.to_open_array(0, n - 1), ble_bytes)
      for b in ble_bytes:
        if air_sysex.feed(b):
          self.sysex_in_queue.add HalSysex(bytes: air_sysex.message, port: PORT_AIR)
        self.feed(self.air_parser, b, PORT_AIR)
  result = self.midi_in_queue
  self.midi_in_queue = @[]

proc sysex_poll*(self: var Hal): seq[HalSysex] =
  result = self.sysex_in_queue
  self.sysex_in_queue = @[]

proc unique_id*(self: Hal): array[8, uint8] =
  ## The chip's MAC (eFuse), padded: unique per board.
  icap_esp_unique_id(addr result[0])

proc build_id*(self: Hal): uint32 =
  for k in 0 .. 3: result = result or (uint32(icap_build_tag[8 + k]) shl (8 * k))

proc running_slot*(self: Hal): uint8 = uint8(icap_esp_ota_running_slot())
  ## The OTA slot running: 0 (ota_0) or 1 (ota_1).
proc can_update*(self: Hal): bool = icap_esp_ota_slot_len() > 0'u32
  ## Over SysEx, into the other OTA slot (ESP32-S3.md).
proc watchdog_feed*(self: var Hal) = icap_esp_wdt_feed()
  ## (A new firmware on trial: the task watchdog restarts a hang, and the
  ## bootloader goes back to the old one.)
proc watchdog_stop*(self: var Hal) = icap_esp_wdt_stop()

proc reboot*(self: var Hal) =
  ## Restart (after the reply has had time to leave).
  for _ in 0 ..< 20:
    self.usb_task()
    icap_esp_wait_ms(5)
  icap_esp_restart()

# --- serial ------------------------------------------------------------------

proc serial_write*(self: var Hal, text: string) =
  ## The USB CDC serial (computer mode), and the console UART.
  if text.len == 0: return
  if self.usb_up and not self.gear: icap_esp_cdc_write(cstring(text), uint32(text.len))
  icap_esp_log(cstring(text))

# --- what these boards don't have --------------------------------------------

proc backlight_set*(self: var Hal, percent: int) = discard
proc charge_enable*(self: var Hal, on: bool) = discard

proc radio_set*(self: var Hal, on: bool, id, power: int): bool =
  ## The Wireless setting: BLE MIDI advertising (and connectable), or off
  ## (a connection's dropped). The ID is the LC12S's; BLE has none.
  if not (self.board.is_ble and self.ble_up): return false
  self.ble_on = on
  icap_esp_ble_enable(on)
  if not on: self.ble_tx.packets.set_len(0)
  on

# --- storage: the config and the rules program, in NVS -----------------------------
# NVS keeps each as a blob with its own checksum, and writes a new one before
# it lets the old go: a write cut short by power loss leaves the old.

# Each holds what the Pico's flash region does (dfu/layout's CONFIG_MAX, PROGRAM_MAX).

proc flash_save*(self: Hal, payload: string) =
  if payload.len == 0 or payload.len > CONFIG_MAX: return
  discard icap_esp_store_put(KEY_CONFIG, cast[ptr uint8](unsafe_addr payload[0]), uint32(payload.len))

proc flash_load*(self: Hal): string =
  let n = icap_esp_store_size(KEY_CONFIG)
  if n <= 0 or n > CONFIG_MAX: return ""
  result = new_string(n)
  if not icap_esp_store_get(KEY_CONFIG, cast[ptr uint8](addr result[0]), uint32(n)): return ""

proc flash_clear*(self: Hal) =
  discard icap_esp_store_put(KEY_CONFIG, nil, 0)

proc config_in_place*(self: Hal): tuple[data: ptr UncheckedArray[char], len: int] = (nil, 0)
proc config_staging*(self: Hal, n: int): ptr UncheckedArray[char] = nil
  ## None: `flash_save` takes the config as a string.
proc flash_save_staged*(self: Hal, n: int) = discard
  ## None: NVS isn't read in place (the config's read into RAM, of which there's plenty).

var
  rules_ram: seq[uint8]      ## the program, read once from NVS (it runs from RAM)
  rules_read = false

proc rules_load*(self: Hal): tuple[data: ptr UncheckedArray[uint8], len: int] =
  ## The stored program, or (nil, 0).
  if not rules_read:
    rules_read = true
    let n = icap_esp_store_size(KEY_RULES)
    if n > 0 and n <= PROGRAM_MAX:
      rules_ram = new_seq[uint8](n)
      if not icap_esp_store_get(KEY_RULES, addr rules_ram[0], uint32(n)): rules_ram = @[]
  if rules_ram.len == 0: return (nil, 0)
  (cast[ptr UncheckedArray[uint8]](rules_ram[0].addr), rules_ram.len)

proc rules_save*(self: Hal, program: open_array[uint8]): bool =
  ## Store a program (empty: remove it). False if it doesn't fit, or NVS refused.
  if program.len > PROGRAM_MAX: return false
  rules_ram = @[]              # the old one's RAM back first (as hal_pico's sim path)
  rules_read = true
  if program.len == 0:
    return icap_esp_store_put(KEY_RULES, nil, 0)
  if not icap_esp_store_put(KEY_RULES, unsafe_addr program[0], uint32(program.len)):
    rules_read = false         # (NVS still has the old one, if anything: read it again)
    return false
  rules_ram = @program
  true

# --- saved rigs (rig_store.nim): none here (ESP32-S3.md) ----------------------------

proc flash_size*(self: Hal): uint32 = 0      ## (no saved rigs' store)
proc rigs_ptr*(self: Hal, offset: uint32): ptr UncheckedArray[uint8] = nil
proc rigs_erase*(self: var Hal, sector: uint32) = discard
proc rigs_program*(self: var Hal, offset: uint32, page: open_array[uint8]) = discard

# --- the rules program, made in place (a demo rig's, inflated) -----------------------

var esp_stage: seq[uint8]

proc rules_stage*(self: var Hal): ptr UncheckedArray[uint8] =
  if esp_stage.len == 0: esp_stage = new_seq[uint8](PROGRAM_MAX)
  cast[ptr UncheckedArray[uint8]](esp_stage[0].addr)

proc rules_save_staged*(self: var Hal, n: int): bool =
  if n <= 0: return self.rules_save([])
  result = self.rules_save(esp_stage.to_open_array(0, n - 1))
  esp_stage = @[]

proc rules_unstage*(self: var Hal) = esp_stage = @[]

# --- the kept state (live_store.nim): none here either (ESP32-S3.md) ---------------

proc live_len*(self: Hal): int = 0
proc live_ptr*(self: Hal, offset: uint32): ptr UncheckedArray[uint8] = nil
proc live_erase*(self: var Hal, offset, len: uint32) = discard
proc live_program*(self: var Hal, offset: uint32, page: open_array[uint8]) = discard
