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
    ## Where a control's messages go (its gear's `output` in the document).
    ## Ordinals match the program's OutBoth / OutUsb / OutDin.
    OUT_BOTH     ## everywhere: USB and DIN
    OUT_USB      ## the pedal's USB only (a computer, an iPad)
    OUT_DIN      ## 5-pin MIDI only: the board's DIN jack, and the Mate over the radio

  PadAddr* = object
    ## Which MPK pad a pad-switch maps to (SPEC §4a). bank A/B + pad 1..8.
    bank_b*: bool ## false = bank A, true = bank B
    index*: int   ## 1..8

  Switch* = object
    ## A footswitch (SPEC §4a). Controls have no names: it's "Footswitch N".
    label*: string                ## what the home screen shows under it, up to the
                                  ## board's `label_chars` ("" = its number)
    advanced*: bool               ## run by the rules program; the rest is unused
    send_mode*: SendMode
    channel*: MidiChannel          ## 1..16: every control has its own
    cc*: uint8
    cc_enabled*: bool             ## false = suppress the standard CC ("CC: disabled")
    on_value*: uint8              ## what the CC sends for on (127) ...
    off_value*: uint8             ## ... and for off (0)
    on_messages*: seq[MidiMsg]    ## optional extra message(s) sent alongside the CC
    off_messages*: seq[MidiMsg]
    feedback_mode*: FeedbackMode  ## auto|midi|disabled (LED control)
    color*: int                   ## palette index lit, and unlit unless `unlit_color` (0 = none: dark)
    lit_level*: int               ## brightness lit, 0..100 (def 100; CC value 127 shows this)
    unlit_color*: int             ## palette index unlit (0 = `color`)
    unlit_level*: int             ## brightness unlit, 0..100 (-1 = the rig's; 0 = dark; CC value 0 shows this)
    pad*: PadAddr                 ## valid when send_mode == SEND_PAD
    output*: MidiOutput           ## where its CC and messages go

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
    output*: MidiOutput

  Push* = object
    ## Encoder push-switch (SPEC §4c).
    send_mode*: PushMode
    channel*: MidiChannel          ## 1..16: every control has its own
    cc*: uint8
    feedback_mode*: FeedbackMode  ## midi|disabled, toggle only
    output*: MidiOutput

  Expression* = object
    ## Expression-jack input (SPEC §4d).
    advanced*: bool               ## the rules program reads this pedal
    mode*: ExpressionMode
    channel*: MidiChannel          ## 1..16: every control has its own
    cc*: uint8
    cal_min*: int                 ## raw ADC calibration (SPEC §4d, default full)
    cal_max*: int
    min*, max*: int               ## continuous: what heel and toe send (0, 127 by default;
                                  ## either way round), the knob's range
    feedback_mode*: FeedbackMode  ## midi|disabled, toggle only
    output*: MidiOutput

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
