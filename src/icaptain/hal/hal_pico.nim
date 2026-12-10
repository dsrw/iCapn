## RP2040 HAL backend (included by hal.nim on `-d:pico` builds).
##
## P1 (flashable milestone): real bring-up for the headless MIDI foot-controller
## path — stdio/USB, switch GPIOs (active-low + pull-ups), the WS2812 NeoPixel
## chain (PIO, GRB), and USB-MIDI out/in via TinyUSB. The hard USB parts live in
## csource/ (tusb_config.h, usb_descriptors.c, icap_usb.c); this module is the
## thin Nim side plus the board-descriptor-driven pin wiring and a small MIDI
## byte parser. Nothing here compiles on the host build, so the logic above
## stays testable.
##
## P2 (TODO): encoder A/B + push edges, expression ADC de-chunk feed, the
## battery ADC divider scaling, and the LC12S radio UART (config frame @9600
## then 31250 MIDI) via hardware/uart.h FFI.
##
## IMPORTANT: never reset the MCU from firmware, and verify boots-with-VBUS is
## clean (SPEC §2c) before trusting USB.

# The pico stdlib include is needed in-module for stdio_init_all (PICO_BUILD.md).
{.emit: """/*INCLUDESECTION*/
#include "pico/stdlib.h"
""".}

# --- SDK + glue FFI --------------------------------------------------------
proc stdio_init_all() {.importc, cdecl, header: "pico/stdlib.h".}
proc time_us_64(): uint64 {.importc, cdecl, header: "pico/time.h".}

proc gpio_init(gpio: cuint) {.importc, cdecl, header: "hardware/gpio.h".}
proc gpio_set_dir(gpio: cuint, is_out: bool) {.importc, cdecl, header: "hardware/gpio.h".}
proc gpio_put(gpio: cuint, value: bool) {.importc, cdecl, header: "hardware/gpio.h".}
proc gpio_pull_up(gpio: cuint) {.importc, cdecl, header: "hardware/gpio.h".}
proc gpio_pull_down(gpio: cuint) {.importc, cdecl, header: "hardware/gpio.h".}
proc gpio_get(gpio: cuint): bool {.importc, cdecl, header: "hardware/gpio.h".}

proc adc_init() {.importc, cdecl, header: "hardware/adc.h".}
proc adc_gpio_init(gpio: cuint) {.importc, cdecl, header: "hardware/adc.h".}
proc adc_select_input(input: cuint) {.importc, cdecl, header: "hardware/adc.h".}
proc adc_read(): cushort {.importc, cdecl, header: "hardware/adc.h".}

proc icap_ws2812_init(pin: cuint) {.importc, cdecl, header: "icap_ws2812.h".}
proc icap_ws2812_put(grb: uint32) {.importc, cdecl, header: "icap_ws2812.h".}

proc icap_backlight_init(pin: cuint) {.importc, cdecl, header: "icap_backlight.h".}
proc icap_backlight_set(percent: uint8) {.importc, cdecl, header: "icap_backlight.h".}

proc icap_panel_init(sck, mosi, cs, dc: cuint) {.importc, cdecl, header: "icap_display.h".}

proc icap_usb_init() {.importc, cdecl, header: "icap_usb.h".}
proc icap_usb_task() {.importc, cdecl, header: "icap_usb.h".}
proc icap_usb_mounted(): bool {.importc, cdecl, header: "icap_usb.h".}
proc icap_midi_write(data: ptr uint8, len: uint32) {.importc, cdecl, header: "icap_usb.h".}
proc icap_midi_read(buf: ptr uint8, bufsize: uint32): uint32 {.importc, cdecl, header: "icap_usb.h".}
proc icap_cdc_write(data: cstring, len: uint32) {.importc, cdecl, header: "icap_usb.h".}

proc icap_encoder_init(pin_a, pin_b: cuint) {.importc, cdecl, header: "icap_encoder.h".}
proc icap_encoder_read(): cint {.importc, cdecl, header: "icap_encoder.h".}
proc icap_encoder_push_init(push_pin: cuint) {.importc, cdecl, header: "icap_encoder.h".}
proc icap_encoder_push_take(): cint {.importc, cdecl, header: "icap_encoder.h".}

proc icap_radio_init(tx, rx, cs, set_pin, midi_baud: cuint) {.importc, cdecl, header: "icap_radio.h".}
proc icap_radio_write(data: ptr uint8, len: uint32) {.importc, cdecl, header: "icap_radio.h".}
proc icap_radio_read(buf: ptr uint8, bufsize: uint32): uint32 {.importc, cdecl, header: "icap_radio.h".}

proc icap_flash_region_size(): uint32 {.importc, cdecl, header: "icap_flash.h".}
proc icap_flash_read(dst: ptr uint8, len: uint32) {.importc, cdecl, header: "icap_flash.h".}
proc icap_flash_write(src: ptr uint8, len: uint32) {.importc, cdecl, header: "icap_flash.h".}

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
    enc_ab: uint8                 ## last encoder quadrature state (A<<1|B)
    enc_accum: int                ## accumulated quarter-steps
    start_us: uint64

# --- helpers ---------------------------------------------------------------

proc grb_word(c: Color): uint32 =
  ## Pack a Color into the WS2812 0x00GGRRBB word (SPEC §7, GRB order).
  (uint32(c.g) shl 16) or (uint32(c.r) shl 8) or uint32(c.b)

proc adc_input_of(gpio: Pin): int =
  ## Map an ADC-capable GPIO to its ADC input index, or -1.
  if gpio >= ADC_BASE_GPIO and gpio <= ADC_BASE_GPIO + 3: gpio - ADC_BASE_GPIO
  else: -1

# --- lifecycle -------------------------------------------------------------

proc init*(_: typedesc[Hal], board: Board): Hal =
  result.board = board
  result.pixels = newSeq[Color](max(1, board.switch_count * max(1, board.leds.per_switch)))
  result.pixels_dirty = true            # stream the first frame even if all-off

  stdio_init_all()

  # Backlight FIRST (STD10: GP8, active-high — confirmed by probe). icap_backlight_init
  # starts it at 0 (off), so the panel's power-on RAM is never lit during ST7789
  # bring-up below. The main loop lights it only after core1 flushes frame one.
  if board.display.present and board.display.backlight.is_known:
    icap_backlight_init(cuint(board.display.backlight))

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
    icap_ws2812_init(cuint(board.leds.pin))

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

  # LC12S radio: run-mode bring-up + UART0 at 31250 MIDI (SPEC §0). The module's
  # RF config frame is left to a probe-confirmed step (see icap_radio.c).
  if board.radio.present and board.radio.uart_tx.is_known and
      board.radio.uart_rx.is_known:
    icap_radio_init(cuint(board.radio.uart_tx), cuint(board.radio.uart_rx),
      cuint(board.radio.cs), cuint(board.radio.set_pin),
      cuint(board.radio.midi_baud))

  # Encoder quadrature: decode A/B in a GPIO IRQ (the main loop is far too slow to
  # poll a detented encoder without aliasing). icap_encoder_init seeds its own
  # state and installs the handler; read_encoder just drains the accumulator.
  if board.encoder.present and board.encoder.a.is_known and board.encoder.b.is_known:
    # A/B passed swapped: the panel's phase order is reversed vs the descriptor,
    # so CW reads as positive (confirmed on hardware 2026-12-08).
    icap_encoder_init(cuint(board.encoder.b), cuint(board.encoder.a))
    if board.encoder.push.is_known:
      icap_encoder_push_init(cuint(board.encoder.push))  # latch push edges in the IRQ

  # ST7789 panel on hardware SPI1 (probe-confirmed pins). Brought up here so it is
  # ready before LVGL's first flush; init_display() (called from boot) registers
  # the LVGL driver whose flush_cb streams into this panel.
  if board.display.present and board.display.spi_sck.is_known and
      board.display.spi_mosi.is_known and board.display.spi_cs.is_known and
      board.display.spi_dc.is_known:
    icap_panel_init(cuint(board.display.spi_sck), cuint(board.display.spi_mosi),
                    cuint(board.display.spi_cs), cuint(board.display.spi_dc))

  # (Backlight is initialized FIRST, up top, so the panel is never lit during
  # bring-up — see the start of this proc.)

  # TODO: DIN UART if present.

  # USB comes up LAST, once the slow one-time init (radio, ST7789 panel) is done,
  # so the host's enumeration isn't starved while that runs. icap_usb_init() pumps
  # the stack until the host mounts us (short cap) before the main loop takes over.
  icap_usb_init()

  result.start_us = time_us_64()

proc deinit*(self: var Hal) = discard

proc usb_task*(self: var Hal) =
  ## Pump the TinyUSB device stack; call every main-loop iteration.
  icap_usb_task()

proc ticks_ms*(self: Hal): uint32 =
  uint32((time_us_64() - self.start_us) div 1000'u64)

# --- switches --------------------------------------------------------------

proc read_switches*(self: Hal): seq[bool] =
  result = newSeq[bool](self.board.switch_count)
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
    icap_ws2812_put(grb_word(c))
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
  let p = cast[ptr uint8](unsafeAddr bytes[0])
  case port
  of PORT_USB:
    icap_midi_write(p, uint32(bytes.len))
  of PORT_AIR:
    if self.board.radio.present: icap_radio_write(p, uint32(bytes.len))
  of PORT_DIN:
    discard # TODO(P2): 5-pin DIN UART at 31250 baud, if the board has it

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
  self.enc_accum += int(icap_encoder_read())
  let steps = self.enc_accum div QUARTERS_PER_DETENT
  self.enc_accum -= steps * QUARTERS_PER_DETENT
  result.delta = steps
  if e.push.is_known:
    result.pushed = not gpio_get(cuint(e.push)) # active-low (level, for hold)
    result.presses = int(icap_encoder_push_take())

# --- MIDI in ---------------------------------------------------------------

proc feed(self: var Hal, parser: var MidiParser, b: uint8, port: MidiPort) =
  ## Push one raw MIDI byte through a running-status parser, enqueuing a
  ## completed MidiMsg (CC/PC/Note) tagged with `port`.
  if b >= 0xF8'u8:
    return # real-time bytes: ignore in v1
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
      else: discard # poly aftertouch / pitch bend: not modeled in v1
  else: discard

proc midi_poll*(self: var Hal): seq[HalMidiIn] =
  var buf: array[64, uint8]
  # USB-MIDI in.
  let nu = icap_midi_read(cast[ptr uint8](addr buf[0]), uint32(buf.len))
  for i in 0 ..< int(nu):
    self.feed(self.usb_parser, buf[i], PORT_USB)
  # Radio (air) MIDI in.
  if self.board.radio.present:
    let na = icap_radio_read(cast[ptr uint8](addr buf[0]), uint32(buf.len))
    for i in 0 ..< int(na):
      self.feed(self.air_parser, buf[i], PORT_AIR)
  result = self.midi_in_queue
  self.midi_in_queue = @[]

# --- serial / probe --------------------------------------------------------

proc serial_write*(self: var Hal, text: string) =
  if text.len > 0:
    icap_cdc_write(text.cstring, uint32(text.len))

# --- TBD-HW no-ops (SPEC §12) ----------------------------------------------

proc backlight_set*(self: var Hal, percent: int) =
  ## PWM-dim the LCD backlight (STD10: GP8, active-high).
  if self.board.display.present and self.board.display.backlight.is_known:
    icap_backlight_set(uint8(clamp(percent, 0, 100)))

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
  let region = int(icap_flash_region_size())
  let total = 12 + payload.len
  if total > region: return            # oversized config; refuse rather than corrupt
  var buf = newSeq[uint8](total)
  for i in 0 .. 3: buf[i] = uint8(FLASH_MAGIC[i])
  let n = uint32(payload.len)
  buf[4] = uint8(n); buf[5] = uint8(n shr 8)
  buf[6] = uint8(n shr 16); buf[7] = uint8(n shr 24)
  let h = fnv1a(payload)
  buf[8] = uint8(h); buf[9] = uint8(h shr 8)
  buf[10] = uint8(h shr 16); buf[11] = uint8(h shr 24)
  for i in 0 ..< payload.len: buf[12 + i] = uint8(payload[i])
  icap_flash_write(addr buf[0], uint32(total))

proc flash_load*(self: Hal): string =
  let region = int(icap_flash_region_size())
  var buf = newSeq[uint8](region)
  icap_flash_read(addr buf[0], uint32(region))
  for i in 0 .. 3:
    if buf[i] != uint8(FLASH_MAGIC[i]): return ""
  let n = int(buf[4]) or (int(buf[5]) shl 8) or
          (int(buf[6]) shl 16) or (int(buf[7]) shl 24)
  if n <= 0 or 12 + n > region: return ""
  let h = uint32(buf[8]) or (uint32(buf[9]) shl 8) or
          (uint32(buf[10]) shl 16) or (uint32(buf[11]) shl 24)
  var payload = newString(n)
  for i in 0 ..< n: payload[i] = char(buf[12 + i])
  if fnv1a(payload) != h: return ""
  payload

proc flash_clear*(self: Hal) =
  var zero = [uint8(0)]                # break the magic => next load returns ""
  icap_flash_write(addr zero[0], 1)
