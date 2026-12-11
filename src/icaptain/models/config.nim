## The persisted configuration model (SPEC §3, §6) and its defaults.
##
## `Config` is the whole user configuration: system settings, every control,
## and the palette. It is the in-RAM form of `system.json` + `controls.json` +
## `palette.json` (serialization lives in `config_io.nim`). Runtime state
## (switch on/off, LED color, live encoder value, de-chunk latches) is NOT here
## — that belongs to the engine, so config stays a clean, serializable snapshot.

import ./controls, ./palette, ./midi

type
  EncoderUse* = enum
    ## What turning the encoder does on the main screen ("Encoder scroll").
    EU_BRIGHTNESS  ## screen/LED brightness
    EU_LOG         ## scroll back through the event log (default)
    EU_MIDI        ## send the encoder's MIDI CC

  LogMidi* = enum
    ## Which MIDI the main-screen event log records ("Log MIDI", Display).
    ## LM_NONE hides the log.
    LM_IN, LM_OUT, LM_BOTH, LM_NONE

  SystemConfig* = object
    ## `system.json` (SPEC §6). `default_channel` lives under MIDI.
    name*: string
    default_channel*: MidiChannel ## 1..16
    show_state*: bool          ## MAX-style switch bars on main (def on)
    show_battery*: bool        ## battery meter (Display) (def on)
    log_midi*: LogMidi         ## (def both)
    battery_charging*: bool    ## "Charge battery" (System) (def off, TBD-HW)
    encoder_use*: EncoderUse   ## main-screen encoder turn (System, def scroll log)
    brightness*: int           ## 0..100
    max_brightness*: int       ## (unused)
    min_brightness*: int
    thru_usb*: bool            ## echo USB->USB (def off) (SPEC §5)
    thru_din*: bool            ## DIN<->USB (def off)
    radio_on*: bool            ## the 2.4 GHz radio (def on)
    radio_id*: int             ## its Wireless ID, 0..255: units sharing one
                               ## hear each other (def 8, the Mate's default)
    boot_message*: seq[MidiMsg] ## one-shot message(s) emitted once at boot
                                ## (def none; Clovis = the CC119 Loopy resync ping)

  Config* = object
    system*: SystemConfig
    switches*: seq[Switch]
    encoder*: Encoder
    push*: Push
    expression*: seq[Expression]
    palette*: Palette
    advanced_src*: string
      ## The advanced editor's source for the advanced controls
      ## (UNIFIED-CONFIG.md): stored and handed back, never read here.

proc default_system*(): SystemConfig =
  SystemConfig(
    name: "iCap'n",
    default_channel: 1,
    show_state: true,
    show_battery: true,
    log_midi: LM_BOTH,
    battery_charging: false,
    encoder_use: EU_LOG,
    brightness: 70,
    max_brightness: 100,
    min_brightness: 10,
    thru_usb: false,
    thru_din: false,
    radio_on: true,
    radio_id: 8)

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
  for hex in ["000000", "360000", "361C00", "303000", "00330C", "002E29",
              "001838", "20002F", "FF2B2B", "FF7A00", "FFD400", "1FE04A",
              "00E0C0", "2F81FF", "9B3CFF", "F2F4FF"]:
    result.entries.add baked(parse_hex(hex))   # split baked -> base hue + brightness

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
