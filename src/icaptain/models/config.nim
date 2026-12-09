## The persisted configuration model (SPEC §3, §6) and its defaults.
##
## `Config` is the whole user configuration: system settings, every control,
## and the palette. It is the in-RAM form of `system.json` + `controls.json` +
## `palette.json` (serialization lives in `config_io.nim`). Runtime state
## (switch on/off, LED color, live encoder value, de-chunk latches) is NOT here
## — that belongs to the engine, so config stays a clean, serializable snapshot.

import ./controls, ./palette, ./midi

type
  SystemConfig* = object
    ## `system.json` (SPEC §6). `default_channel` lives under MIDI; brightness
    ## fields depend on `encoder_sets_brightness`.
    name*: string
    default_channel*: MidiChannel ## 1..16
    show_state*: bool          ## MAX-style switch bars on main (def on)
    show_battery*: bool        ## battery meter (Display) (def on)
    show_event_log*: bool      ## (def on)
    battery_charging*: bool    ## "Charge battery" (System) (def off, TBD-HW)
    encoder_sets_brightness*: bool
    brightness*: int           ## 0..100, when encoder_sets_brightness == false
    max_brightness*: int       ## when encoder_sets_brightness == true
    min_brightness*: int
    thru_usb*: bool            ## echo USB->USB (def off) (SPEC §5)
    thru_din*: bool            ## DIN<->USB (def off)
    boot_message*: seq[MidiMsg] ## one-shot message(s) emitted once at boot
                                ## (def none; Clovis = the CC119 Loopy resync ping)

  Config* = object
    system*: SystemConfig
    switches*: seq[Switch]
    encoder*: Encoder
    push*: Push
    expression*: seq[Expression]
    palette*: Palette

proc default_system*(): SystemConfig =
  SystemConfig(
    name: "iCap'n",
    default_channel: 1,
    show_state: true,
    show_battery: true,
    show_event_log: true,
    battery_charging: false,
    encoder_sets_brightness: true,
    brightness: 70,
    max_brightness: 100,
    min_brightness: 10,
    thru_usb: false,
    thru_din: false)

proc default_switch*(name: string, cc: uint8): Switch =
  Switch(
    name: name,
    send_mode: SEND_MOMENTARY,
    channel: default_channel(),
    cc: cc,
    cc_enabled: true,
    feedback_mode: FB_MIDI,
    on_color: 2,   # a dim palette entry by default
    off_color: 1,  # entry #1 = off/black (SPEC §15a.14)
    pad: pad_addr(false, 1))

proc default_encoder*(): Encoder =
  Encoder(
    name: "Enc", mode: ENC_ABSOLUTE, channel: default_channel(),
    cc: 43, min: 0, max: 127, init: 64, feedback_mode: FB_DISABLED)

proc default_push*(): Push =
  Push(name: "Enc Push", send_mode: PUSH_MOMENTARY,
    channel: default_channel(), cc: 40, feedback_mode: FB_DISABLED)

proc default_expression*(name: string, cc: uint8, mode: ExpressionMode): Expression =
  Expression(
    name: name, mode: mode, channel: default_channel(), cc: cc,
    cal_min: 0, cal_max: 127, feedback_mode: FB_DISABLED)

proc default_palette*(): Palette =
  ## Reversed order (SPEC §7): 0=off-adjacent black at #1, dim colors, then
  ## bright. Mirrors the prototype's seed palette (translated to 1-based).
  result.colors = @[
    parse_hex("000000"), parse_hex("360000"), parse_hex("361C00"),
    parse_hex("303000"), parse_hex("00330C"), parse_hex("002E29"),
    parse_hex("001838"), parse_hex("20002F"), parse_hex("FF2B2B"),
    parse_hex("FF7A00"), parse_hex("FFD400"), parse_hex("1FE04A"),
    parse_hex("00E0C0"), parse_hex("2F81FF"), parse_hex("9B3CFF"),
    parse_hex("F2F4FF")]

proc default_config*(switch_count = 10): Config =
  ## A blank-slate config sized to the board: the "Palette (host-driven)"
  ## first-run profile (SPEC §3b default).
  result.system = default_system()
  result.palette = default_palette()
  result.encoder = default_encoder()
  result.push = default_push()
  result.expression = @[
    default_expression("Exp 1", 25, EXP_CONTINUOUS),
    default_expression("Exp 2", 26, EXP_MOMENTARY)]
  for i in 0 ..< switch_count:
    result.switches.add default_switch($(i + 1), uint8(i + 1))
