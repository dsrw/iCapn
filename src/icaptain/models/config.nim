## The persisted configuration model (SPEC §3, §6) and its defaults.
##
## `Config` is the whole user configuration: system settings, every control,
## and the palette. It is the in-RAM form of `system.json` + `controls.json` +
## `palette.json` (serialization lives in `config_io.nim`). Runtime state
## (switch on/off, LED color, live encoder value, de-chunk latches) is NOT here
## — that belongs to the engine, so config stays a clean, serializable snapshot.

import ./controls, ./palette, ./midi

type
  SharedText* = ref object
    ## Text that's set once and then only read, shared by every copy of the
    ## object holding it (a `Config` is copied for the engine, the saved copy,
    ## the UI...; a string would be copied each time, and the heap is small).
    s: string
    withheld: bool   ## a stand-in: the text stays on the other core (`withhold`)

  EncoderUse* = enum
    ## What turning the encoder does on the main screen ("Encoder scroll").
    EU_BRIGHTNESS  ## screen/LED brightness
    EU_LOG         ## scroll back through the event log (default)
    EU_MIDI        ## send the encoder's MIDI CC
    EU_PAGE        ## step through the rig's pages (its program's)

  StatusShow* = enum
    ## When the home screen shows the status (Rig: "Status").
    SS_ALWAYS      ## at rest too: the page and the shown group the rig is in
    SS_CHANGES     ## only while something changes (a knob, a page)
    SS_OFF         ## never

  LogMidi* = enum
    ## Which MIDI the main-screen event log records ("MIDI log", Rig).
    ## LM_NONE hides the log.
    LM_IN, LM_OUT, LM_BOTH, LM_NONE

  UsbRole* = enum
    ## What the pedal's USB port connects to ("USB host mode", MIDI; USB-HOST.md).
    ## Chosen at power-on: a change takes effect at the next restart.
    UR_COMPUTER    ## a USB device: a computer, the editor (default)
    UR_GEAR        ## the USB host: it drives a class-compliant MIDI device

  SystemConfig* = object
    ## `system.json` (SPEC §6). There's no pedal-wide channel: each control
    ## has its own.
    name*: string
    switches*: bool            ## the switches' labels in their colours on main (def on)
    unlit_level*: int          ## how bright a switch's colour is unlit, 0..100 (def 10): the rig's
    status*: StatusShow        ## the home screen's status (def on change)
    show_battery*: bool        ## battery meter (Display) (def on)
    log_midi*: LogMidi         ## (def both)
    battery_charging*: bool    ## "Charge battery" (System) (def off, TBD-HW)
    encoder_use*: EncoderUse   ## main-screen encoder turn (Rig: "Encoder", def scroll log)
    brightness*: int           ## 0..100
    max_brightness*: int       ## (unused)
    min_brightness*: int
    thru_usb*: bool            ## echo USB->USB (def off) (SPEC §5)
    thru_din*: bool            ## DIN<->USB (def off)
    radio_on*: bool            ## the 2.4 GHz radio (def on)
    radio_id*: int             ## its Wireless ID, 0..255: units sharing one
                               ## hear each other (def 8, the Mate's default)
    usb_role*: UsbRole         ## what USB connects to, from the next power-on (def computer)
    boot_message*: seq[MidiMsg] ## one-shot message(s) emitted once at boot
                                ## (def none; Clovis = the CC119 Loopy resync ping)
    # Which rig this is, for the editor's sync (PEDAL-CONNECT.md): neither the
    # rig's content nor a pedal setting, and kept by core0 (`io_core`).
    rig_id*: string            ## the document's `editor.id` ("" = none)
    rig_version*: uint32       ## the rig's fingerprint (`rig.nim`) when it was last synced
    rig_edited*: bool          ## the pedal's menus changed the rig since

  Config* = object
    system*: SystemConfig
    switches*: seq[Switch]
    encoder*: Encoder
    push*: Push
    expression*: seq[Expression]
    palette*: Palette
    learn*: string
      ## What MIDI learn offers: the rig's, from the editor, packed
      ## (`models/learn`: one string, as the heap is small).
    adv: SharedText
      ## The advanced editor's source for the advanced controls
      ## (UNIFIED-CONFIG.md): stored and handed back, never read here. Shared
      ## by the config's copies (`advanced_src` reads and sets it), on core0
      ## only: core1's copy has a stand-in (`withhold`).

proc default_system*(): SystemConfig =
  SystemConfig(
    name: "iCap'n",
    switches: true,
    unlit_level: DEFAULT_UNLIT_LEVEL,
    status: SS_CHANGES,
    show_battery: true,
    log_midi: LM_BOTH,
    battery_charging: false,
    encoder_use: EU_LOG,
    brightness: 100,
    max_brightness: 100,
    min_brightness: 10,
    thru_usb: false,
    thru_din: false,
    radio_on: false,
    radio_id: 8)

proc default_switch*(cc: uint8): Switch =
  Switch(
    send_mode: SEND_MOMENTARY,
    channel: 1,
    cc: cc,
    cc_enabled: true,
    on_value: 127,
    off_value: 0,
    feedback_mode: FB_MIDI,
    color: 1,
    lit_level: FULL_LEVEL,
    unlit_level: -1,
    pad: pad_addr(false, 1))

proc lit_shade*(s: Switch): Shade = shade(s.color, s.lit_level)

proc unlit_shade*(s: Switch, rig_unlit: int): Shade =
  ## The switch unlit: its unlit colour (or its colour) at its unlit
  ## brightness (or the rig's).
  shade(if s.unlit_color > 0: s.unlit_color else: s.color,
        if s.unlit_level < 0: rig_unlit else: s.unlit_level)

proc default_encoder*(): Encoder =
  Encoder(
    mode: ENC_ABSOLUTE, channel: 1,
    cc: 43, min: 0, max: 127, init: 64, feedback_mode: FB_DISABLED)

proc default_push*(): Push =
  Push(send_mode: PUSH_MOMENTARY,
    channel: 1, cc: 40, feedback_mode: FB_DISABLED)

proc default_expression*(cc: uint8, mode: ExpressionMode): Expression =
  Expression(
    mode: mode, channel: 1, cc: cc,
    cal_min: 0, cal_max: 127, min: 0, max: 127, feedback_mode: FB_DISABLED)

const DEFAULT_PALETTE_HEX* = ["FF2B2B", "FF7A00", "FFD400", "1FE04A",
                            "00E0C0", "2F81FF", "9B3CFF", "F2F4FF"]
  ## red, orange, yellow, green, teal, blue, purple, white

proc default_palette*(): Palette =
  for hex in DEFAULT_PALETTE_HEX: result.colors.add parse_hex(hex)

proc default_config*(switch_count = 10): Config =
  ## A blank-slate config sized to the board: the "Palette (host-driven)"
  ## first-run profile (SPEC §3b default).
  result.system = default_system()
  result.palette = default_palette()
  result.encoder = default_encoder()
  result.push = default_push()
  result.expression = @[
    default_expression(25, EXP_CONTINUOUS),
    default_expression(26, EXP_MOMENTARY)]
  for i in 0 ..< switch_count:
    result.switches.add default_switch(uint8(i + 1))


# --- the advanced source, shared by a config's copies ------------------------------

when defined(js):   # (the JS backend's `lent` can't return a global's)
  proc text*(t: SharedText): string =
    if t == nil: "" else: t.s
else:
  var no_text = ""  ## (never changed: what a config without a source reads)
  var no_text_ct {.compile_time.} = "" ## (the same, for a config made at compile time)

  proc text*(t: SharedText): lent string =
    if t == nil:
      when nimvm: return no_text_ct
      else: return no_text
    t.s

proc is_withheld(t: SharedText): bool = t != nil and t.withheld

proc `==`*(a, b: SharedText): bool =
  ## The same text (not necessarily the same copy); a stand-in is only the
  ## same as a stand-in.
  a.is_withheld == b.is_withheld and a.text == b.text

when defined(js):
  proc advanced_src*(c: Config): string = c.adv.text
else:
  proc advanced_src*(c: Config): lent string = c.adv.text

proc withhold*(c: var Config) =
  ## For a copy going to the other core: the advanced source is replaced by a
  ## stand-in of its own (core1 never reads it, and core0 keeps it). The cores
  ## must never both hold the same ref: its count isn't atomic here
  ## (`--threads:off`).
  if c.adv != nil: c.adv = SharedText(withheld: true)

proc source_withheld*(c: Config): bool = c.adv.is_withheld
  ## Its source is a stand-in (`withhold`): a copy core1 holds.

proc withhold_source*(c: var Config) =
  ## Give it a stand-in for a source, as `withhold` would have (a mirror
  ## rebuilding core1's copy, which has no source to withhold: MIRROR.md).
  c.adv = SharedText(withheld: true)

proc restore_withheld*(c: var Config, src: Config) =
  ## A config back from core1: where it kept the stand-in, the source is
  ## `src`'s again (core0's); where it has none, its rig was replaced (a gear
  ## preset) and so was the source.
  if c.adv.is_withheld: c.adv = src.adv

proc `advanced_src=`*(c: var Config, src: sink string) =
  ## A new source (never changes the one other copies share).
  c.adv = if src.len == 0: nil else: SharedText(s: src)
