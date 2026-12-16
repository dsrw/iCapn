## Known board descriptors (SPEC §2b, §12c).
##
## A compile-time `const` ships per model. `board.json` on the drive overrides
## any of it (see `config_io.nim`). Pins the probe has yet to confirm are
## `TBD_PIN`; the HAL treats a `TBD_PIN`/`NO_PIN` as unwired (no-op) so the
## firmware boots and runs even before the joint hardware probe (§12).

import ./models/board

const STD10* = Board(
  ## PaintAudio MIDI Captain STD10. Confirmed (SPEC §12c): a stock Raspberry Pi
  ## Pico (RP2040), 2 MB flash, standard Pico pinout baseline, 10 switches,
  ## 3 NeoPixels/switch, a 240x240 ST7789, and the LC12S radio to the Mate.
  ##
  ## FACTS (SPEC §0): radio CS=GP4, SET=GP5, UART GP16(TX)/GP17(RX), config
  ## @9600 then 31250 MIDI. Everything below the radio is an **ASSUMPTION**.
  ##
  ## CONFIRMED by on-device probe (2026-12-08, see probe/PINMAP-FINDINGS.md):
  ## the 10 switch GPIOs and the encoder (push + rotary) — mapping below, validated
  ## with a full physical-layout press pass (10 for 10, exact order).
  ##
  ## Also CONFIRMED: WS2812 LEDs fully mapped — data pin GP7, 3 pixels/switch at the
  ## 9:00/3:00/6:00 positions, chain = SW1..SW10 in order (see leds below); and the
  ## display BACKLIGHT enable = GP8 (clean on/off, PWM-dimmable); the full ST7789
  ## SPI link — SPI1 SCK=GP14, MOSI=GP15, CS=GP13, DC=GP12 (RST unneeded, SWRESET-only),
  ## verified by driving the panel to clean R/G/B; and the ADCs — exp jack 1=GP27,
  ## exp jack 2=GP28, battery sense=GP29 (~x2.90, approx one-point cal).
  ##
  ## The STD10 hardware map is now essentially COMPLETE. Minor leftovers only:
  ##  * battery divider ratio is a one-point cal on old cells — recalibrate (see below).
  ##  * GP26/ADC0 is a steady ~1.67V rail (not battery/exp) — role unknown, unused
  ##    (likely an analog charge-status/battery sense, not required to enable charging).
  ##  * GP6 = battery charge-enable, ACTIVE-HIGH (confirmed 2026-12-09, below).
  name: "PaintAudio MIDI Captain STD10",
  switches: @[1, 25, 24, 23, 20,       # CONFIRMED: SW1..SW10, active-low direct GPIO
              9, 10, 11, 18, 19],      # (no matrix), inputs w/ pull-ups. Layout:
                                       # top row=SW1-5, bottom=SW6-10, each L->R.
                                       # NB SW2=GP25/SW3=GP24/SW4=GP23 are Pico special
                                       # pins (LED/VBUS/SMPS) reused as inputs — the HAL
                                       # must force plain SIO input + pull-up on these.
  rows: @[@[0, 1, 2, 3, 4], @[5, 6, 7, 8, 9]],
  leds: LedLayout(
    pin: 7,                            # CONFIRMED (lprobe blink-count 2026-12-08):
                                       #   WS2812 data on GP7 (NOT the old assumed GP22)
    per_switch: 3,                     # CONFIRMED (cmap walk): 3 NeoPixels/switch = 30 total
    order: @[0, 3, 6, 9, 12, 15, 18, 21, 24, 27]),
                                       # CONFIRMED (cmap walk): chain = SW1..SW10 in order;
                                       # 3 pixels/switch in a triangle, chain sub-order idx 0,1,2.
                                       # pixel index = (switch-1)*3 + {0,1,2}.
                                       # Physical triangle is rotated ~180 between rows (approx):
                                       #   TOP row (SW1-5):  idx0,1,2 ~= 10:00, 2:00, 6:00
                                       #   BOTTOM row (SW6-10): idx0,1,2 ~=  8:00, 12:00, 4:00
                                       # Only matters for positional/directional effects;
                                       # "light switch K <color>" is unaffected by orientation.
  encoder: EncoderPins(present: true,
    a: 2, b: 3, push: 0),              # CONFIRMED: push=GP0, rotary GP2/GP3
                                       # (A/B order TBD — swap if direction inverts)
  expression: @[27, 28],               # CONFIRMED (adcmon 2026-12-08): exp jack 1 =
                                       # GP27/ADC1, exp jack 2 = GP28/ADC2 (each tip
                                       # swung to ~0 when a switch shorted it to sleeve;
                                       # both float when unplugged). A real pedal's pot
                                       # sweeps the tip 0->Vref — calibrate range later.
                                       # Exp jacks double as external switch inputs.
                                       # NB GP26/ADC0 is a steady ~1.67V rail (NOT exp).
  display: DisplaySpec(
    present: true, driver: "st7789",
    # CONFIRMED (dprobe 2026-12-08): ST7789 on hardware SPI1. SCK/MOSI/CS are forced
    # by RP2040 pin-muxing (only free pins that mux to SPI1); DC found by sweep
    # (clean R/G/B only on GP12). SPI mode 3, RGB565, INVON. 240x240, no offset.
    spi_sck: 14, spi_mosi: 15, spi_cs: 13, spi_dc: 12,
    spi_rst: NO_PIN,          # CONFIRMED unneeded: panel inits fine on SWRESET alone
                              # (clean image with no reset pin driven). No free GPIO
                              # appears to be a hardware RST. (GP6, once suspected to be
                              # panel TE, is actually the battery charge-enable — below.)
    backlight: 8,             # CONFIRMED (blink1 + blpwm 2026-12-08): backlight enable
                              # = GP8, ACTIVE-HIGH (HIGH=on, LOW=off; brightness tracks
                              # PWM duty, confirmed smooth dark->bright as duty rises).
                              # Clean on/off (not a reset line). Was a mystery
                              # "always-low" pin earlier. Use HW PWM slice4A for dimming.
    width: 240, height: 240,
    label_chars: 4),          # what fits under each switch on the home screen
  battery_adc: 29,            # CONFIRMED (adcmon 2026-12-08): GP29/ADC3 = battery sense.
                              # GP29 jumped 23mV -> 991mV the instant 2x NiMH (2.87V)
                              # were inserted; nothing else tracked. Divider ratio ~0.345
                              # => VBAT_mV ~= adc_mV * 2.90 (~= raw * 2.33mV). APPROXIMATE:
                              # one-point cal on old cells — recalibrate with fresh cells.
                              # (GP26's steady 1675mV is a different rail, NOT the battery.)
  battery_charge_en: 6,       # CONFIRMED (che6 probe 2026-12-09): GP6, ACTIVE-HIGH.
                              # HIGH => ~48 mA into the 2x-NiMH pack, LOW => ~0.2 mA
                              # (off). Found via OEM-FW RE (BATTERY_CHARGE=[ON] does
                              # gpio_put(6,1)) then confirmed on the series meter. This
                              # also resolves GP6's old "maybe panel TE" guess: it is
                              # the charge enable, not TE.
  usb_vbus_en: TBD_PIN,       # The stock STD10 has no way to power its USB port: gear
                              # mode needs a 5 V regulator off the 9 V input and a
                              # current-limited load switch, enabled by a free GPIO
                              # (USB-HOST.md). Until one's wired, the HAL leaves it be.
  din: DinSpec(present: false, tx: TBD_PIN, rx: TBD_PIN, baud: 31250),
  radio: RadioSpec(
    present: true,
    uart_tx: 16, uart_rx: 17, cs: 4, set_pin: 5,  # FACT (SPEC §0)
    config_baud: 9600, midi_baud: 31250))

const DIY_DEMO* = Board(
  ## The reference DIY controller (SPEC §13b): a bare RP2040 + a 2x4 of
  ## switches, headless (no display => JSON-config only). Concrete, buildable
  ## pins so the board abstraction and the headless path have a real target.
  name: "iCap'n DIY demo (8-switch headless)",
  switches: @[2, 3, 4, 5, 6, 7, 8, 9],
  rows: @[@[0, 1, 2, 3], @[4, 5, 6, 7]],   # a 2x4
  leds: LedLayout(pin: 28, per_switch: 1, order: @[0, 1, 2, 3, 4, 5, 6, 7]),
  encoder: EncoderPins(present: true, a: 10, b: 11, push: 12),
  expression: @[26],          # ADC0
  display: DisplaySpec(present: false),
  battery_adc: NO_PIN,
  battery_charge_en: NO_PIN,
  usb_vbus_en: NO_PIN,
  din: DinSpec(present: false),
  radio: RadioSpec(present: false))

proc board_by_name*(name: string): Board =
  ## Look up a shipped descriptor by name; defaults to the STD10.
  case name
  of DIY_DEMO.name: DIY_DEMO
  else: STD10

const DEFAULT_BOARD* = STD10
