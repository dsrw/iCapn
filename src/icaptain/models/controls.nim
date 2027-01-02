## The per-control configuration model (SPEC §4).
##
## Each switch, the rotary encoder, the encoder push, and each expression input
## is configured independently (SPEC §2a). `send_mode` and `feedback_mode` are
## independent axes (§4a). Pad-mode switches suppress CC/color config; the host
## owns color via the MPK protocol (§4a, pad emulation).

import ./midi

type
  SendMode* = enum
    ## A switch's action (UI label "Mode", SPEC §4a).
    SEND_MOMENTARY  ## on-edge -> on, off-edge -> off
    SEND_TOGGLE     ## each press flips on<->off; release ignored
    SEND_PAD        ## emulate a pad (MPK); CC/color suppressed
    SEND_DISABLED   ## sends nothing
    SEND_NEXT_PAGE  ## goes to the next page (round to the first); sends nothing
    SEND_PREV_PAGE  ## goes to the previous page (round to the last)
    SEND_GO_PAGE    ## goes to page `to_page`; lit while the pedal's on it
    SEND_TUNER      ## opens the tuner, or closes it (TUNER.md); lit while it's up
    SEND_TAP        ## Tap tempo: sets the rig's tempo from its presses (`tempo.nim`); lit in
                    ## its color, flashing with the tempo unless `tempo_light` is off

  PushMode* = enum
    ## Encoder push (SPEC §4c). Hold is reserved for setup, so no hold action.
    PUSH_MOMENTARY
    PUSH_TOGGLE
    PUSH_DISABLED

  EncoderMode* = enum
    ## Rotary encoder (SPEC §4b). `disabled` was dropped 2026-12-07.
    ENC_ABSOLUTE
    ENC_RELATIVE

  ExpressionMode* = enum
    ## Expression jack (SPEC §4d). One control per jack.
    EXP_CONTINUOUS
    EXP_MOMENTARY
    EXP_TOGGLE
    EXP_DISABLED    ## sends nothing (a jack the rig doesn't use)

  ExpressionCurve* = enum
    ## How a continuous expression pedal's travel maps to what it sends, after its
    ## calibration and before its heel and toe values (`jack_input.curved`).
    CURVE_LINEAR        ## as far as it's rocked
    CURVE_LOGARITHMIC   ## most of the change near the heel, fine control near the toe
    CURVE_EXPONENTIAL   ## fine control near the heel, most of the change near the toe

  FeedbackMode* = enum
    ## Unified across controls (SPEC §4a CALL, §15a.15).
    ## LED controls (switches) allow auto|midi|disabled; no-LED controls
    ## (encoder/push/expression) allow only midi|disabled.
    FB_AUTO      ## LED from the control's own state
    FB_MIDI      ## state (and LED) from what the gear sends back: the on or off
                 ## value on the control's CC (the document's gear `follows`); any
                 ## other value is ignored
    FB_DISABLED  ## nothing

  MidiOutput* = enum
    ## Where a message goes. Controls and gear send everywhere (FIRMWARE-CHANGES
    ## 42); the program and SEND_MIDI still carry it. Ordinals match the
    ## program's OUT_BOTH / OUT_USB / OUT_DIN.
    OUT_BOTH     ## everywhere: USB and DIN
    OUT_USB      ## the pedal's USB only (a computer, an iPad)
    OUT_DIN      ## 5-pin MIDI only: the board's DIN jack, and the Mate over the radio
    OUT_CONTROLLERS  ## the controllers the rig plays (their pads' lights): USB's Controllers
                     ## port, and DIN as OUT_BOTH's (the player's only, never a program's)

  PadAddr* = object
    ## Which MPK pad a pad-switch maps to (SPEC §4a). bank A/B + pad 1..8.
    bank_b*: bool ## false = bank A, true = bank B
    index*: int   ## 1..8

  Switch* = object
    ## A footswitch (SPEC §4a). Controls have no names: it's "Footswitch N".
    label*: string                ## what the home screen shows under it, up to the
                                  ## board's `label_chars` ("" = its number)
    advanced*: bool               ## run by the rules program; the rest is unused
    paged*: bool                  ## a record of its own on each page (`Config.pages`);
                                  ## false: the same on every page
    send_mode*: SendMode
    channel*: MidiChannel          ## 1..16: every control has its own
    cc*: uint8
    cc_enabled*: bool             ## false = suppress the standard CC ("CC: disabled")
    on_value*: uint8              ## what the CC sends for on (127) ...
    off_value*: uint8             ## ... and for off (0)
    on_messages*: seq[MidiMsg]    ## an optional extra message sent alongside the CC (at most
                                  ## MAX_EXTRA_MESSAGES: what the pedal's menus edit)
    off_messages*: seq[MidiMsg]
    feedback_mode*: FeedbackMode  ## auto|midi|disabled (LED control)
    color*: int                   ## palette index lit, and off unless `off_color` (0 = none: dark)
    on_level*: int               ## brightness lit, 0..100 (def 100; CC value 127 shows this)
    off_color*: int             ## palette index off (0 = `color`)
    off_level*: int             ## brightness off, 0..100 (-1 = the rig's; 0 = dark; CC value 0 shows this)
    pad*: PadAddr                 ## valid when send_mode == SEND_PAD
    to_page*: int                 ## SEND_GO_PAGE: the page it goes to (0-based)
    group*: int                   ## an exclusive group (1..MAX_SWITCH_GROUPS; 0: none): turned
                                  ## on, it turns the others in it off (toggles and momentaries)
    tempo_light*: bool            ## its light flashes with the tempo while it's lit (a Tap tempo
                                  ## switch's, by default: the document's `"blink": "tempo"`)

  Encoder* = object
    ## Rotary encoder (SPEC §4b).
    advanced*: bool               ## turns and clicks go to the rules program
    mode*: EncoderMode
    channel*: MidiChannel          ## 1..16: every control has its own
    cc*: uint8
    min*: int
    max*: int
    init*: int
    feedback_mode*: FeedbackMode  ## midi|disabled, absolute only

  Push* = object
    ## Encoder push-switch (SPEC §4c).
    send_mode*: PushMode
    channel*: MidiChannel          ## 1..16: every control has its own
    cc*: uint8
    feedback_mode*: FeedbackMode  ## midi|disabled, toggle only

  Expression* = object
    ## Expression-jack input (SPEC §4d).
    advanced*: bool               ## the rules program reads this pedal
    mode*: ExpressionMode
    channel*: MidiChannel          ## 1..16: every control has its own
    cc*: uint8
    cal_min*: int                 ## calibration: the jack's heel and toe as the ADC reads them
    cal_max*: int                 ## (12-bit counts, 0..JACK_FULL; full range by default; the
                                  ## pedal's own, never the rig's: `jack_input.nim`)
    min*, max*: int               ## continuous: what heel and toe send (0, 127 by default;
                                  ## either way round), the knob's range
    curve*: ExpressionCurve       ## continuous (or the program's): the travel's shape (the rig's)
    feedback_mode*: FeedbackMode  ## midi|disabled, toggle only

const JACK_FULL* = 4095
  ## An expression jack's reading at the toe end: the ADC's 12-bit counts (every HAL's `read_adc`).

const MAX_SWITCH_GROUPS* = 8
  ## Exclusive groups a rig's switches can be in (Switch.group).

const MAX_EXTRA_MESSAGES* = 1
  ## A standard switch's extra messages each way (`on_messages`, `off_messages`):
  ## what the pedal's menus edit ("Extra message"). A switch sending more is
  ## advanced (`split` compiles it into the program), and a config with more is
  ## refused (`config_io`): every copy of the config holds every record, on both
  ## cores, so a record's size is bounded by what the menus can make of it.

const PAGE_MODES* = {SEND_NEXT_PAGE, SEND_PREV_PAGE, SEND_GO_PAGE}
  ## A switch that changes the page (sends nothing).
const QUIET_MODES* = PAGE_MODES + {SEND_TUNER, SEND_TAP}
  ## A switch that moves the pedal itself (its page, its tuner, its tempo): it
  ## sends nothing, and has only its label and colors.

# --- pad helpers -----------------------------------------------------------

proc pad_addr*(bank_b: bool, index: int): PadAddr =
  PadAddr(bank_b: bank_b, index: clamp(index, 1, 8))

proc linear*(self: PadAddr): int =
  ## 0..15 address across both banks (A1..A8 = 0..7, B1..B8 = 8..15).
  (if self.bank_b: 8 else: 0) + (self.index - 1)

proc from_linear*(_: typedesc[PadAddr], n: int): PadAddr =
  PadAddr(bank_b: n >= 8, index: n mod 8 + 1)

proc label*(self: PadAddr): string =
  (if self.bank_b: "B" else: "A") & $int(self.index)
