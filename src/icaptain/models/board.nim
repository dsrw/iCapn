## Board abstraction / descriptor (SPEC §2b) — central to v1.
##
## The firmware must not hardcode the STD10. A `Board` describes the hardware:
## switch GPIOs, the NeoPixel chain layout, encoder, expression ADCs, display,
## battery ADC, DIN, and the LC12S radio. A compile-time `const` ships per known
## model; an optional `board.json` on the drive overrides it so a DIY builder
## can describe their wiring without recompiling (SPEC §2b CALL).
##
## `display == none` means **headless** (SPEC §2b): no LVGL UI, JSON-config only;
## everything else still works. That is the DIY "RP2040 + switches" path.
##
## Pins marked **TBD-HW** in the SPEC (screen backlight, battery charge-enable,
## and the exact non-primary GPIOs) are carried as `TBD_PIN` here and left
## unwired behind the HAL until the joint hardware probe fills them in (§12).

type
  Pin* = int
    ## A GPIO number (the board's chip's: RP2040 or ESP32-S3), or `TBD_PIN`
    ## when not yet known.

  LedOrder* = seq[int]

  LedLayout* = object
    pin*: Pin
    per_switch*: int        ## NeoPixels per switch (STD10 = 3)
    order*: LedOrder        ## switch -> first pixel index (len = switch count)

  EncoderPins* = object
    present*: bool
    a*, b*, push*: Pin

  DisplaySpec* = object
    present*: bool          ## false => HEADLESS
    driver*: string         ## e.g. "st7789"
    spi_sck*, spi_mosi*, spi_cs*, spi_dc*, spi_rst*: Pin
    backlight*: Pin         ## TBD-HW (SPEC §12): declared, left unwired
    width*, height*: int
    label_chars*: int       ## how much of a switch's label the home screen fits

  DinSpec* = object
    present*: bool
    tx*, rx*: Pin
    baud*: int

  RadioKind* = enum
    RK_LC12S                ## the LC12S 2.4 GHz module, to the user's Mate (UART + CS/SET pins)
    RK_BLE_MIDI             ## the chip's own Bluetooth LE, as a BLE MIDI peripheral
                            ## (ESP32-S3, ESP32-S3.md): no pins, and no ID

  RadioSpec* = object
    ## The wireless MIDI port (`PORT_AIR`, "Wireless" in the settings).
    present*: bool          ## LC12S 2.4 GHz -> the user's current Mate
    kind*: RadioKind        ## what it is (the LC12S unless it says)
    uart_tx*, uart_rx*: Pin
    cs*, set_pin*: Pin
    config_baud*: int       ## config-frame baud (9600) then run at midi_baud
    midi_baud*: int         ## 31250

  Board* = object
    name*: string
    switches*: seq[Pin]       ## count defines switch count
    rows*: seq[seq[int]]      ## where the switches are: 0-based switch numbers by row,
                              ## the row furthest from the player first, each left to
                              ## right (empty: rows of five, `switch_rows`)
    leds*: LedLayout
    encoder*: EncoderPins
    expression*: seq[Pin]     ## ADC-capable GPIOs
    display*: DisplaySpec
    battery_adc*: Pin
    battery_charge_en*: Pin   ## TBD-HW (SPEC §12): declared, left unwired
    usb_vbus_en*: Pin         ## drives the switch that puts 5 V on the USB port when the
                              ## pedal is the USB host (gear mode, USB-HOST.md); active-high
    din*: DinSpec
    radio*: RadioSpec
    flash_size*: int          ## the flash chip it's built with, in bytes (0: 2 MB, what
                              ## every RP2040 pedal has); the pedal uses the smaller of
                              ## this and what the chip says (`flash_chip`)

const
  TBD_PIN* = -1 ## a hardware pin the probe has yet to confirm (SPEC §12)
  NO_PIN* = -2  ## feature intentionally absent on this board

proc switch_count*(self: Board): int = self.switches.len

proc switch_rows*(self: Board): seq[seq[int]] =
  ## The switches by row (`rows`), or without that, rows of five in order (as
  ## the home screen draws them), the last row nearest the player.
  if self.rows.len > 0: return self.rows
  var row: seq[int]
  for i in 0 ..< self.switches.len:
    row.add i
    if row.len == 5:
      result.add row
      row = @[]
  if row.len > 0: result.add row

proc is_headless*(self: Board): bool = not self.display.present

proc is_known*(self: Pin): bool = self >= 0

proc din_shares_radio*(b: Board): bool =
  ## The DIN jacks on the radio's UART (the STD10: GP16 drives DIN OUT and the
  ## radio, DIN IN and the radio both reach GP17). One wire: what goes to the
  ## radio goes out DIN too, and what's heard on it may be either.
  b.din.present and b.radio.present and b.radio.kind == RK_LC12S and
    b.din.tx == b.radio.uart_tx and b.din.rx == b.radio.uart_rx
