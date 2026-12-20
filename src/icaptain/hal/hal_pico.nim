## RP2040 HAL backend (included by hal.nim on `-d:pico` builds).
##
## Board-descriptor-driven bring-up and I/O: switch GPIOs (active-low +
## pull-ups), the WS2812 chain, encoder, expression and battery ADC, the LC12S
## radio UART, the ST7789 panel, USB-MIDI via TinyUSB, and a small MIDI byte
## parser. The peripheral drivers are in hal/pico/ (on sdk.nim's pico-sdk
## bindings); the USB descriptors and TinyUSB config stay in csource/. Nothing
## here compiles on the host build, so the logic above stays testable.
##
## IMPORTANT: never reset the MCU from firmware, and verify boots-with-VBUS is
## clean (SPEC §2c) before trusting USB.

import ./pico/[sdk, backlight, ws2812, radio, encoder, flash, usb, display]
import std/volatile
import ../dfu/[layout, flash_region]
import ../flash_chip

const
  ADC_BASE_GPIO = 26   ## GP26..29 are ADC inputs 0..3
  ADC_FULL = 4095      ## 12-bit ADC
  ADC_REF_MV = 3300    ## 3.3V reference
  # Battery (STD10: GP29 sense). Divider ratio ~0.345 measured 2026-12-08 against
  # a 2x NiMH pack (2.87V -> 991mV); APPROXIMATE one-point cal, recalibrate with
  # fresh cells. Percent mapped across a 2x-NiMH span (per cell ~1.0V..1.45V).
  BATT_DIV_NUM = 345     ## adc_mv = vbat_mv * 0.345  (ratio x1000)
  BATT_EMPTY_MV = 2000
  BATT_FULL_MV = 2900
  # Battery-presence probe by DECAY SLOPE (measured on-device 2026-12-09). A pack
  # being charged reads the same charger-ceiling voltage as an empty socket, and
  # the absolute voltage after charge-off is charge-dependent, so neither tells us
  # presence. The slope does: with charge-enable dropped, a real pack HOLDS its
  # voltage dead flat (source), while an empty socket's node bleeds steadily (the
  # input cap discharging through the divider). Measured: OUT 2915→2500→2068→1481
  # over 120/500/1000/2000 ms; IN flat ~2919 throughout. So read at EARLY and LATE
  # and call it absent if it dropped more than BATT_DROP_MV — charge-level
  # independent (a weak pack still holds flat at its own voltage).
  BATT_EARLY_MS* = 250'u32     ## first read, charger just dropped
  BATT_LATE_MS*  = 900'u32     ## second read; OUT has bled ~800 mV by now, IN ~0
  BATT_DROP_MV*  = 350         ## early-late drop above this => no pack (gap is ~600 vs 0)
  BATT_ABSENT_MV* = 700        ## ...and a flat node below this is an empty, bled socket
  BATT_PROBE_MS* = 8000'u32    ## idle gap between probes (charger off ~900 ms each)
  BATT_FIRST_PROBE_MS* = 3000'u32  ## delay the first probe so the charger tops the cap
  # GP26 (ADC input 0) reads a steady ~1658 mV on USB — a VBUS/3 divider (5 V*1/3).
  # On battery-only it drops to ~0, so it's our "external power present" signal
  # (the RP2040 PHY's VBUS_DETECTED bit is force-enabled by the SDK and useless).
  VBUS_PRESENT_MV* = 1000
  LED_REFRESH_MS = 500'u32     ## re-stream unchanged WS2812 pixels this often (noise guard)
  MIDI_IN_BYTES = 512          ## MIDI in taken a pass: TinyUSB's whole RX FIFO (CFG_TUD_MIDI_RX_BUFSIZE:
                               ## 128 packets, 384 bytes of stream), or the simulator's whole ring

type
  MidiParser = object
    ## Minimal running-status MIDI byte parser for the incoming USB-MIDI stream.
    status: uint8
    data1: uint8
    have_d1: bool

  Hal* = object
    board*: Board
    pixels*: seq[Color]           ## per-pixel GRB-source colors
    pixels_dirty: bool            ## a pixel changed since the last stream
    pixels_shown_ms: uint32       ## when the chain was last streamed
    midi_in_queue*: seq[HalMidiIn]
    usb_parser: MidiParser        ## incoming USB-MIDI byte parser
    air_parser: MidiParser        ## incoming radio-MIDI byte parser
    sysex_in_queue: seq[HalSysex]
    enc_ab: uint8                 ## last encoder quadrature state (A<<1|B)
    enc_accum: int                ## accumulated quarter-steps
    gear*: bool                   ## USB is the host of a MIDI device (gear mode, `usb_start`)
    bends*: bool                  ## the tuner's up: pitch bends are queued (TUNER.md); else dropped
    flash_bytes: uint32           ## the flash the pedal uses (`flash_chip.flash_size`: the chip's and the board's)

# --- helpers ---------------------------------------------------------------

proc grb_word(c: Color): uint32 =
  ## Pack a Color into the WS2812 0x00GGRRBB word (SPEC §7, GRB order).
  (uint32(c.g) shl 16) or (uint32(c.r) shl 8) or uint32(c.b)

proc adc_input_of(gpio: Pin): int =
  ## Map an ADC-capable GPIO to its ADC input index, or -1.
  if gpio >= ADC_BASE_GPIO and gpio <= ADC_BASE_GPIO + 3: gpio - ADC_BASE_GPIO
  else: -1

# --- lifecycle -------------------------------------------------------------

proc sdk_flash_do_cmd(tx: ptr uint8, rx: ptr uint8, count: csize_t) {.
  importc: "flash_do_cmd", header: "hardware/flash.h".}

proc read_jedec_id(): array[3, uint8] =
  ## The flash chip's JEDEC ID (command 0x9F): maker, type, capacity. At boot,
  ## before core1 runs; interrupts off meanwhile (XIP is off while it's asked).
  var tx = [0x9F'u8, 0, 0, 0]
  var rx: array[4, uint8]
  let saved = save_and_disable_interrupts()
  sdk_flash_do_cmd(addr tx[0], addr rx[0], 4)
  restore_interrupts(saved)
  [rx[1], rx[2], rx[3]]

proc init*(_: typedesc[Hal], board: Board): Hal =
  result.board = board
  result.pixels = new_seq[Color](max(1, board.switch_count * max(1, board.leds.per_switch)))
  result.pixels_dirty = true            # stream the first frame even if all-off

  stdio_init_all()
  result.flash_bytes = flash_size(read_jedec_id(), uint32(board.flash_size))

  # Backlight FIRST (STD10: GP8, active-high — confirmed by probe). backlight_init
  # starts it at 0 (off), so the panel's power-on RAM is never lit during ST7789
  # bring-up below. The main loop lights it only after core1 flushes frame one.
  if board.display.present and board.display.backlight.is_known:
    backlight_init(cuint(board.display.backlight))

  # Switch inputs: active-low with internal pull-ups (SPEC §4a / §12c).
  for p in board.switches:
    if p.is_known:
      gpio_init(cuint(p))
      gpio_set_dir(cuint(p), false)  # input
      gpio_pull_up(cuint(p))

  # Encoder GPIOs as pulled-up inputs (edges decoded in P2).
  if board.encoder.present:
    for p in [board.encoder.a, board.encoder.b, board.encoder.push]:
      if p.is_known:
        gpio_init(cuint(p))
        gpio_set_dir(cuint(p), false)
        gpio_pull_up(cuint(p))

  # NeoPixel chain on the WS2812 PIO driver.
  if board.leds.pin.is_known:
    ws2812_init(cuint(board.leds.pin))

  # ADC for expression + battery (readings scaled in read_adc / read_battery).
  var adc_up = false
  for p in board.expression:
    if adc_input_of(p) >= 0:
      if not adc_up: adc_init(); adc_up = true
      adc_gpio_init(cuint(p))
      # Weak pull-DOWN so an UNPLUGGED jack reads a stable ~0 (user's preference)
      # instead of a floating input that drifts/wobbles. A connected pedal/pot
      # overrides it; any offset is absorbed by calibration.
      #
      # NOTE (2026-12-08): the pull-up experiment proved the Captain senses the
      # expression WIPER on the jack RING, not the tip. A plain TS footswitch
      # (switch across tip↔sleeve) therefore can't reach the sense line and does
      # nothing. A real TRS expression pedal works; a footswitch would need a TRS
      # cable shorting RING↔sleeve (which, with a pull-up, would read 127/0). Full
      # footswitch support = mode-dependent pull (continuous→down, switch→up) +
      # the right cable; left for the joint hardware session.
      gpio_pull_down(cuint(p))
  if adc_input_of(board.battery_adc) >= 0:
    if not adc_up: adc_init(); adc_up = true
    adc_gpio_init(cuint(board.battery_adc))

  # LC12S radio: UART0 at 31250 MIDI (SPEC §0), module asleep until the app
  # applies the radio settings (`radio_set`).
  if board.radio.present and board.radio.uart_tx.is_known and
      board.radio.uart_rx.is_known:
    radio_init(cuint(board.radio.uart_tx), cuint(board.radio.uart_rx),
      cuint(board.radio.cs), cuint(board.radio.set_pin),
      cuint(board.radio.midi_baud))

  # Encoder quadrature: decode A/B in a GPIO IRQ (the main loop is far too slow to
  # poll a detented encoder without aliasing). encoder_init seeds its own
  # state and installs the handler; read_encoder just drains the accumulator.
  if board.encoder.present and board.encoder.a.is_known and board.encoder.b.is_known:
    # A/B passed swapped: the panel's phase order is reversed vs the descriptor,
    # so CW reads as positive (confirmed on hardware 2026-12-08).
    encoder_init(cuint(board.encoder.b), cuint(board.encoder.a))
    if board.encoder.push.is_known:
      encoder_push_init(cuint(board.encoder.push))  # latch push edges in the IRQ

  # ST7789 panel on hardware SPI1 (probe-confirmed pins). Brought up here so it is
  # ready before LVGL's first flush; init_display() (called from boot) registers
  # the LVGL driver whose flush_cb streams into this panel.
  if board.display.present and board.display.spi_sck.is_known and
      board.display.spi_mosi.is_known and board.display.spi_cs.is_known and
      board.display.spi_dc.is_known:
    panel_init(cuint(board.display.spi_sck), cuint(board.display.spi_mosi),
               cuint(board.display.spi_cs), cuint(board.display.spi_dc))

  # (Backlight is initialized FIRST, up top, so the panel is never lit during
  # bring-up — see the start of this proc.)

  # DIN: on the STD10 the radio's UART (above), up whether the radio's on or not.

  # USB comes up last, once the role is known (`usb_start`).

proc usb_start*(self: var Hal, gear: bool) =
  ## Start USB in its role for this power-on: a device (a computer) or the
  ## host of a MIDI device (gear). Called once the config's been read, after
  ## the slow one-time init (radio, ST7789 panel), so a computer's enumeration
  ## isn't starved while that runs: as a device it pumps the stack until the
  ## computer mounts it (short cap). The simulator has no USB: there gear
  ## mode starts nothing, and MIDI keeps to its ring.
  self.gear = gear
  if gear and in_simulator(): return
  usb_init(gear, self.board.usb_vbus_en)

proc gear_changes*(self: Hal): uint32 =
  ## Bumped by every mount, name and unmount (gear mode).
  usb.gear_changes()

proc gear_state*(self: Hal): tuple[attached, midi: bool, name: string] =
  ## The device on the port, in gear mode.
  usb.gear_state()

proc usb_ready*(self: Hal): bool = usb.usb_ready()
  ## A computer mounted the pedal, or (gear mode) a MIDI device is ready.

proc deinit*(self: var Hal) = discard

proc usb_task*(self: var Hal) =
  ## Pump the TinyUSB stack (device or host); call every main-loop iteration.
  usb.usb_task()

proc ticks_ms*(self: Hal): uint32 =
  ## Milliseconds since boot: the hardware timer, which both cores read, so
  ## core1's clock and the timestamps core0 puts on input events agree.
  uint32(time_us_64() div 1000'u64)

# --- switches --------------------------------------------------------------

proc read_switches*(self: Hal): seq[bool] =
  result = new_seq[bool](self.board.switch_count)
  for i in 0 ..< self.board.switches.len:
    let p = self.board.switches[i]
    if p.is_known:
      result[i] = not gpio_get(cuint(p))  # active-low: pressed pulls to ground

# --- pixels ----------------------------------------------------------------

proc set_pixel*(self: var Hal, index: int, color: Color) =
  if index >= 0 and index < self.pixels.len and self.pixels[index] != color:
    self.pixels[index] = color
    self.pixels_dirty = true

proc show_pixels*(self: var Hal) =
  ## Stream the shadow buffer to the WS2812 chain (GRB). The first pixel in the
  ## buffer is the first on the wire. WS2812s latch their color, so only stream
  ## when a pixel changed — plus a slow refresh (LED_REFRESH_MS) so a pixel
  ## corrupted by line noise can't stay wrong.
  if not self.board.leds.pin.is_known: return
  let now = self.ticks_ms
  if not self.pixels_dirty and now - self.pixels_shown_ms < LED_REFRESH_MS: return
  for c in self.pixels:
    ws2812_put(grb_word(c))
  self.pixels_dirty = false
  self.pixels_shown_ms = now

# --- ADC -------------------------------------------------------------------

proc read_adc*(self: Hal, channel: int): int =
  ## Expression channel index -> scaled 0..127.
  if channel < 0 or channel >= self.board.expression.len: return 0
  let input = adc_input_of(self.board.expression[channel])
  if input < 0: return 0
  adc_select_input(cuint(input))
  discard adc_read()                      # settle after the mux switch (crosstalk)
  var acc = 0
  for i in 0 ..< 16: acc += int(adc_read())
  (acc div 16) * 127 div ADC_FULL

proc read_battery_mv*(self: Hal): int =
  ## Battery pack voltage in millivolts via the GP29 sense divider (STD10).
  ## Averages a burst of samples to kill ADC jitter. Returns 0 when unwired.
  let input = adc_input_of(self.board.battery_adc)
  if input < 0: return 0
  adc_select_input(cuint(input))
  var acc = 0
  for i in 0 ..< 64: acc += int(adc_read())
  let raw = acc div 64
  let adc_mv = raw * ADC_REF_MV div ADC_FULL
  adc_mv * 1000 div BATT_DIV_NUM        # vbat_mv = adc_mv / 0.345

proc read_battery_pct*(self: Hal): int =
  ## Rough state-of-charge for the STD10's 2x-NiMH pack, from the sensed voltage.
  ## APPROXIMATE (one-point divider cal on old cells); good enough for a meter.
  if adc_input_of(self.board.battery_adc) < 0: return 100
  let vbat = self.read_battery_mv()
  clamp((vbat - BATT_EMPTY_MV) * 100 div (BATT_FULL_MV - BATT_EMPTY_MV), 0, 100)

proc read_gp26_mv*(self: Hal): int =
  ## Raw voltage on GP26 (ADC input 0): the STD10's VBUS/3 sense (~1658 mV on
  ## USB, ~0 on battery). Direct pin, no divider scaling. Re-selects the mux.
  adc_gpio_init(cuint(ADC_BASE_GPIO))
  adc_select_input(0)
  discard adc_read()                      # settle after the mux switch (crosstalk)
  var acc = 0
  for i in 0 ..< 8: acc += int(adc_read())
  (acc div 8) * ADC_REF_MV div ADC_FULL

proc usb_powered*(self: Hal): bool =
  ## True when USB bus power is present (external power, so charging is possible).
  ## Read from the GP26 VBUS-sense divider — tud_mounted() does not clear on
  ## unplug, and the PHY VBUS_DETECTED bit is force-enabled by the SDK.
  self.read_gp26_mv() > VBUS_PRESENT_MV

proc battery_present_slope*(early_mv, late_mv: int): bool =
  ## Presence from the charge-off decay: a real pack holds FLAT at a non-trivial
  ## voltage; an empty socket either bleeds (charger had topped the cap -> big
  ## early-late drop) or sits bled-out near zero (charger off -> flat but low). So
  ## present = flat slope AND above the empty-socket floor. Charge-level
  ## independent for any usable pack. See the const block above. Both reads are
  ## taken by the app's non-blocking probe so core0 is never parked.
  (early_mv - late_mv) < BATT_DROP_MV and early_mv > BATT_ABSENT_MV

# --- MIDI out --------------------------------------------------------------

proc midi_send*(self: var Hal, bytes: seq[uint8], port: MidiPort) =
  if bytes.len == 0: return
  case port
  of PORT_USB:
    midi_write(bytes)
  of PORT_AIR:
    if self.board.radio.present: radio_write(bytes)
  of PORT_DIN:
    # On the radio's UART (`din_shares_radio`, the STD10) the PORT_AIR send
    # carries it (io_core sends both); a board with a UART of its own for DIN
    # has yet to be built.
    discard

proc midi_try_send*(self: var Hal, bytes: open_array[uint8], port: MidiPort): bool =
  ## A whole SysEx frame, only if it can go at once (`usb.midi_try_write`):
  ## for streams that must never hold core0 up. USB only.
  port == PORT_USB and midi_try_write(bytes)

# --- encoder (P2) ----------------------------------------------------------

proc read_encoder*(self: var Hal): tuple[delta: int, pushed: bool, presses: int] =
  ## Decode the panel encoder's quadrature into detent steps, report the push
  ## button level (active-low, for hold), and the count of press edges latched by
  ## the IRQ since the last read (alias-proof, for fast double-click detection).
  ## Returns zeros when the encoder is absent/unknown.
  let e = self.board.encoder
  if not (e.present and e.a.is_known and e.b.is_known):
    return (0, false, 0)
  # Drain the IRQ decoder's signed quarter-steps and fold into detent clicks.
  # The STD10 encoder detents on a half quadrature cycle = 2 quarter-steps per
  # click (confirmed on hardware 2026-12-08).
  const QUARTERS_PER_DETENT = 2
  self.enc_accum += encoder_read()
  let steps = self.enc_accum div QUARTERS_PER_DETENT
  self.enc_accum -= steps * QUARTERS_PER_DETENT
  result.delta = steps
  if e.push.is_known:
    result.pushed = not gpio_get(cuint(e.push)) # active-low (level, for hold)
    result.presses = encoder_push_take()

# --- MIDI in ---------------------------------------------------------------

proc feed(self: var Hal, parser: var MidiParser, b: uint8, port: MidiPort) =
  ## Push one raw MIDI byte through a running-status parser, enqueuing a
  ## completed MidiMsg (CC/PC/Note) tagged with `port`.
  if b >= 0xF8'u8:
    # Real-time bytes (anywhere, even inside a message): the clock and Start
    # pace pads' pulsing and blinking (PADS.md); the rest are dropped.
    if b in [0xF8'u8, 0xFA'u8, 0xFB'u8, 0xFC'u8]:
      self.midi_in_queue.add HalMidiIn(realtime: b, port: port)
    return
  if (b and 0x80'u8) != 0:
    # status byte
    let hi = b and 0xF0'u8
    if hi in [0x80'u8, 0x90'u8, 0xA0'u8, 0xB0'u8, 0xC0'u8, 0xD0'u8, 0xE0'u8]:
      parser.status = b
      parser.have_d1 = false
    else:
      parser.status = 0 # system common / sysex: drop in v1
    return
  if parser.status == 0: return
  let hi = parser.status and 0xF0'u8
  let ch = int(parser.status and 0x0F'u8) + 1
  case hi
  of 0xC0'u8: # program change: 1 data byte
    self.midi_in_queue.add HalMidiIn(
      msg: program_change(ch, b and 0x7F'u8), port: port)
  of 0xD0'u8: # channel pressure: 1 data byte, ignored
    discard
  of 0x80'u8, 0x90'u8, 0xA0'u8, 0xB0'u8, 0xE0'u8: # 2 data bytes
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
  usb_sysex, air_sysex: SysexAssembler
    ## Static, not in the Hal: MAX_FRAME each, kept off the heap and off core0's stack.
  midi_in_buf: array[MIDI_IN_BYTES, uint8]

proc midi_poll*(self: var Hal): seq[HalMidiIn] =
  # USB-MIDI in: what TinyUSB holds (or the simulator's ring), up to a buffer's
  # worth a pass. Every whole SysEx message in it is handled this same pass
  # (io_core.handle_sysex), so nothing waits downstream; what TinyUSB can't
  # hold meanwhile stays with the host (it re-arms the endpoint only when its
  # FIFO has room for a packet: the host is NAKed, nothing is dropped).
  # In gear mode the device's SysEx is its own: no editor talks to the pedal there.
  let nu = midi_read(midi_in_buf)
  for i in 0 ..< nu:
    let b = midi_in_buf[i]
    if not self.gear and usb_sysex.feed(b):
      self.sysex_in_queue.add HalSysex(bytes: usb_sysex.message, port: PORT_USB)
    self.feed(self.usb_parser, b, PORT_USB)
  # Radio (air) MIDI in.
  if self.board.radio.present:
    let na = radio_read(midi_in_buf.to_open_array(0, 63))
    for i in 0 ..< na:
      let b = midi_in_buf[i]
      if air_sysex.feed(b):
        self.sysex_in_queue.add HalSysex(bytes: air_sysex.message, port: PORT_AIR)
      self.feed(self.air_parser, b, PORT_AIR)
  result = self.midi_in_queue
  self.midi_in_queue = @[]

proc sysex_poll*(self: var Hal): seq[HalSysex] =
  ## Whole SysEx messages gathered by midi_poll.
  result = self.sysex_in_queue
  self.sysex_in_queue = @[]

proc unique_id*(self: Hal): array[8, uint8] =
  ## The flash chip's unique ID (the SDK reads it at boot); in the simulator,
  ## a fixed one ("ICAPSIM1").
  if in_simulator():
    for i, c in "ICAPSIM1": result[i] = uint8(ord(c))
  else:
    var id: PicoUniqueBoardId
    pico_get_unique_board_id(addr id)
    result = id.id

var icap_build_tag {.importc, header: "icap_build.h".}: array[16, uint8]
  ## "ICAPBLD1", the build id (little-endian), the version: csource/icap_build.c,
  ## from the header build_pico.sh writes. The editor finds the same tag in the
  ## firmware it carries.

proc build_id*(self: Hal): uint32 =
  ## This firmware's build: a hash of what it was built from (build_pico.sh),
  ## so two builds of the same source match and any other doesn't.
  for k in 0 .. 3: result = result or (uint32(icap_build_tag[8 + k]) shl (8 * k))

var flash_binary_start {.importc: "__flash_binary_start".}: uint8
  ## Where this image is linked to start: a slot's (dfu/layout.nim), or the
  ## start of flash for an image without the bootloader.

proc running_slot*(self: Hal): uint8 =
  ## A is at 0x010000 always; B wherever the slot record has it (`dfu/meta`).
  if cast[uint32](addr flash_binary_start) > 0x10000000'u32 + SLOT_A_OFFSET: 1 else: 0

proc can_update*(self: Hal): bool =
  ## Running from a slot, behind the bootloader: a new firmware can go in the other.
  cast[uint32](addr flash_binary_start) >= 0x10000000'u32 + SLOT_A_OFFSET

proc watchdog_disable() {.importc, header: "hardware/watchdog.h".}

proc watchdog_feed*(self: var Hal) =
  ## A new firmware on trial runs under the bootloader's watchdog until it
  ## confirms itself. Its load is written here: the SDK's watchdog_update()
  ## writes what watchdog_enable() set in this image, and the bootloader
  ## enabled it (here that's 0: the chip would restart at once).
  const WATCHDOG_LOAD = 0x40058004'u32
  volatile_store(cast[ptr uint32](WATCHDOG_LOAD), TRIAL_WATCHDOG_MS * 1000 * 2) # it counts twice a tick (RP2040)

proc watchdog_stop*(self: var Hal) = watchdog_disable()

proc reboot*(self: var Hal) =
  ## Restart the firmware (after the reply has had time to leave).
  for _ in 0 ..< 20:
    usb_task(self)
    sleep_ms(5)
  watchdog_reboot(0, 0, 10)
  while true: tight_loop_contents()

# --- serial / probe --------------------------------------------------------

proc serial_write*(self: var Hal, text: string) =
  cdc_write(text)

# --- TBD-HW no-ops (SPEC §12) ----------------------------------------------

proc backlight_set*(self: var Hal, percent: int) =
  ## PWM-dim the LCD backlight (STD10: GP8, active-high).
  if self.board.display.present and self.board.display.backlight.is_known:
    backlight.backlight_set(percent)

proc radio_set*(self: var Hal, on: bool, id, power: int): bool =
  ## Apply the radio settings: configure and wake it, or put it to sleep. Off,
  ## or no radio, returns false. Blocks ~350 ms when on (see radio.nim).
  if not self.board.radio.present: return false
  if not on:
    radio_enable(false)
    return false
  radio_configure(id, power)

proc charge_enable*(self: var Hal, on: bool) =
  ## Drive the battery charge-enable GPIO. STD10: GP6, ACTIVE-HIGH — confirmed
  ## on-device (che6 probe 2026-12-09): HIGH => ~48 mA into the 2x-NiMH pack, LOW
  ## => off. Gated by the "Charge battery" setting; no-op on boards without the pin.
  let p = self.board.battery_charge_en
  if p.is_known:
    gpio_init(cuint(p))
    gpio_set_dir(cuint(p), true)   # output
    gpio_put(cuint(p), on)         # active-high: on => HIGH => charging

# --- config persistence (reserved flash region) ----------------------------
# On-flash layout: "ICF1" magic (4) | payload_len u32 LE (4) | FNV-1a hash of
# payload u32 LE (4) | payload. A bad magic/len/hash => treated as empty, so a
# first boot or a power-loss-torn write safely falls back to the preset.

const FLASH_MAGIC = "ICF1"

proc fnv1a(s: string): uint32 =
  result = 2166136261'u32
  for c in s:
    result = (result xor uint32(ord(c))) * 16777619'u32

proc flash_save*(self: Hal, payload: string) =
  let region = FLASH_REGION
  let total = 12 + payload.len
  if total > region: return            # oversized config; refuse rather than corrupt
  var head: array[12, uint8]             # (the payload isn't copied: `flash_write_framed`)
  for i in 0 .. 3: head[i] = uint8(FLASH_MAGIC[i])
  let n = uint32(payload.len)
  head[4] = uint8(n); head[5] = uint8(n shr 8)
  head[6] = uint8(n shr 16); head[7] = uint8(n shr 24)
  let h = fnv1a(payload)
  head[8] = uint8(h); head[9] = uint8(h shr 8)
  head[10] = uint8(h shr 16); head[11] = uint8(h shr 24)
  flash_write_framed(head, payload)

proc config_in_place*(self: Hal): tuple[data: ptr UncheckedArray[char], len: int] =
  ## The stored config, in place in flash (XIP: read there, no copy), or
  ## (nil, 0). It stays there until the next `flash_save`.
  let f = config_ptr()
  for i in 0 .. 3:
    if f[i] != uint8(FLASH_MAGIC[i]): return (nil, 0)
  let n = int(f[4]) or (int(f[5]) shl 8) or (int(f[6]) shl 16) or (int(f[7]) shl 24)
  if n <= 0 or 12 + n > FLASH_REGION: return (nil, 0)
  let h = uint32(f[8]) or (uint32(f[9]) shl 8) or (uint32(f[10]) shl 16) or (uint32(f[11]) shl 24)
  var x = 2166136261'u32
  for i in 0 ..< n: x = (x xor uint32(f[12 + i])) * 16777619'u32
  if x != h: return (nil, 0)
  (cast[ptr UncheckedArray[char]](f[12].addr), n)

proc flash_load*(self: Hal): string =
  ## The stored config, copied ("" if none).
  let (p, n) = self.config_in_place()
  result = new_string(n)
  if n > 0: copy_mem(addr result[0], p, n)

proc flash_clear*(self: Hal) =
  flash_write([uint8(0)])               # break the magic => next load returns ""

# --- the rules program (its own flash region, read in place) ----------------
# "IRP1" (4) | length u32 LE (4) | FNV-1a of the program (4) | program.

const RULES_MAGIC = "IRP1"

proc fnv1a_bytes(p: ptr UncheckedArray[uint8], n: int): uint32 =
  result = 2166136261'u32
  for i in 0 ..< n:
    result = (result xor uint32(p[i])) * 16777619'u32

var sim_rules: seq[uint8]
var sim_rules_saved = false
  ## The simulator can't erase or program flash, so an upload there is kept
  ## in RAM instead (until it restarts, which boots from the flash it was given).

proc frame_head(buf: ptr UncheckedArray[uint8], magic: string, n: int) =
  ## A framed region's 12-byte header, at `buf`: its magic, the length and
  ## FNV-1a of the `n` bytes after it.
  for i in 0 .. 3: buf[i] = uint8(magic[i])
  for k in 0 .. 3: buf[4 + k] = uint8((uint32(n) shr (8 * k)) and 0xFF)
  let h = fnv1a_bytes(cast[ptr UncheckedArray[uint8]](buf[12].addr), n)
  for k in 0 .. 3: buf[8 + k] = uint8((h shr (8 * k)) and 0xFF)

proc rules_load*(self: Hal): tuple[data: ptr UncheckedArray[uint8], len: int] =
  ## The stored program, in place in flash, or (nil, 0).
  if sim_rules_saved:
    if sim_rules.len == 0: return (nil, 0)
    return (cast[ptr UncheckedArray[uint8]](sim_rules[0].addr), sim_rules.len)
  let f = flash_ptr(RULES_OFFSET)
  for i in 0 .. 3:
    if f[i] != uint8(RULES_MAGIC[i]): return (nil, 0)
  let n = int(f[4]) or (int(f[5]) shl 8) or (int(f[6]) shl 16) or (int(f[7]) shl 24)
  if n <= 0 or 12 + n > RULES_REGION: return (nil, 0)
  let h = uint32(f[8]) or (uint32(f[9]) shl 8) or (uint32(f[10]) shl 16) or (uint32(f[11]) shl 24)
  let body = cast[ptr UncheckedArray[uint8]](f[12].addr)
  if fnv1a_bytes(body, n) != h: return (nil, 0)
  (body, n)

proc rules_save*(self: Hal, program: open_array[uint8]): bool =
  ## Store a program (empty: remove it). False if it doesn't fit.
  if 12 + program.len > RULES_REGION: return false
  let sim = in_simulator()
  if sim:
    sim_rules = @[]             # (the old one's RAM back first: a pedal keeps its program in
    sim_rules_saved = false     # flash, so the old and the new needn't both fit in RAM here)
  if program.len == 0:
    rules_write([uint8(0)])
  else:
    let buf = stage()           # (straight into the buffer flash is programmed from: no copy)
    copy_mem(buf[12].addr, unsafe_addr program[0], program.len)
    frame_head(buf, RULES_MAGIC, program.len)
    rules_write_staged(12 + program.len)
  if sim:
    # An emulator that writes its flash (nemu's `flashWrites`) has it there now,
    # read in place as on a pedal; one that doesn't keeps it in RAM.
    let (d, n) = self.rules_load()
    if n != program.len or (n > 0 and cmp_mem(d, unsafe_addr program[0], n) != 0):
      sim_rules = @program
      sim_rules_saved = true
  true

proc config_staging*(self: Hal, n: int): ptr UncheckedArray[char] =
  ## Where a config of `n` bytes is put to be saved (`flash_save_staged`):
  ## straight into the buffer flash is programmed from, not a copy on the
  ## heap. Nil if it's too big (`flash_save` refuses it too).
  if n <= 0 or 12 + n > FLASH_REGION: return nil
  cast[ptr UncheckedArray[char]](stage()[12].addr)

proc flash_save_staged*(self: Hal, n: int) =
  ## Save the config put at `config_staging(n)`, as `flash_save` would.
  if n <= 0 or 12 + n > FLASH_REGION: return
  frame_head(staged(), FLASH_MAGIC, n)
  config_write_staged(12 + n)

# --- saved rigs (rig_store.nim): their sectors, read in place --------------------
# (Erased and programmed as the firmware update is: dfu/flash_region, core1
# parked and interrupts off for each. In the simulator without nemu's
# `flashWrites` nothing's written, and the store's read-back says so.) Never
# outside `flash_chip.rig_areas`: past the chip's end a write lands on the
# bootloader.

proc flash_size*(self: Hal): uint32 = self.flash_bytes
  ## The flash the pedal uses (the chip's and the board's smaller: `flash_chip`).

proc rigs_ptr*(self: Hal, offset: uint32): ptr UncheckedArray[uint8] =
  flash_ptr(offset)

proc rigs_erase*(self: var Hal, sector: uint32) =
  do_assert sector mod SECTOR_LEN == 0 and in_rig_areas(sector, SECTOR_LEN, self.flash_bytes)
  region_erase(sector, SECTOR_LEN)

proc rigs_program*(self: var Hal, offset: uint32, page: open_array[uint8]) =
  do_assert offset mod PAGE_LEN == 0 and in_rig_areas(offset, uint32(page.len), self.flash_bytes)
  region_program(offset, page)

# --- the rules program, made in place (a saved or demo rig's, inflated) ------------

proc rules_stage*(self: var Hal): ptr UncheckedArray[uint8] =
  ## Where a program of up to RULES_REGION - 12 bytes is made, to be kept
  ## (`rules_save_staged`) or only looked at (the config's staging area: no heap).
  rules_staging()

proc rules_save_staged*(self: var Hal, n: int): bool =
  ## Keep the program made at `rules_stage` (`n` bytes: 0 removes it).
  if n <= 0 or 12 + n > RULES_REGION: return self.rules_save([])
  let p = rules_staging()
  let sim = in_simulator()
  if sim:
    sim_rules = @[]             # (as `rules_save`: the old one's RAM back first)
    sim_rules_saved = false
  let h = fnv1a_bytes(p, n)
  var head: array[12, uint8]
  for i in 0 .. 3: head[i] = uint8(RULES_MAGIC[i])
  for k in 0 .. 3: head[4 + k] = uint8(uint32(n) shr (8 * k))
  for k in 0 .. 3: head[8 + k] = uint8(h shr (8 * k))
  rules_write_staged(head, n)
  if sim:
    # In flash now with nemu's `flashWrites` (read in place, as on a pedal);
    # otherwise kept in RAM (still in the staging area: programming doesn't change it).
    let (d, k) = self.rules_load()
    if k != n or cmp_mem(d, p, n) != 0:
      sim_rules = new_seq[uint8](n)
      copy_mem(addr sim_rules[0], p, n)
      sim_rules_saved = true
  true

proc rules_unstage*(self: var Hal) = discard
  ## Done with `rules_stage` without keeping it.

# --- the kept state (live_store.nim): its flash region, read in place ------------
# (As the saved rigs': erased and programmed through dfu/flash_region; in the
# simulator without nemu's `flashWrites` nothing's written, and the store's
# read-back says so.)

proc live_len*(self: Hal): int = int(LIVE_LEN)

proc live_ptr*(self: Hal, offset: uint32): ptr UncheckedArray[uint8] =
  flash_ptr(LIVE_OFFSET + offset)

proc live_erase*(self: var Hal, offset, len: uint32) =
  do_assert offset + len <= LIVE_LEN
  region_erase(LIVE_OFFSET + offset, len)

proc live_program*(self: var Hal, offset: uint32, page: open_array[uint8]) =
  do_assert offset + uint32(page.len) <= LIVE_LEN
  region_program(LIVE_OFFSET + offset, page)
