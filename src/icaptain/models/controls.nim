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
    FB_AUTO      ## LED from the control's own state (local, no host round-trip)
    FB_MIDI      ## LED + state (/value) from incoming MIDI on the control's CC
    FB_DISABLED  ## nothing

  ChannelSel* = object
    ## `default` resolves to system.default_channel; otherwise an explicit 1..16.
    is_default*: bool
    channel*: MidiChannel ## 1..16

  PadAddr* = object
    ## Which MPK pad a pad-switch maps to (SPEC §4a). bank A/B + pad 1..8.
    bank_b*: bool ## false = bank A, true = bank B
    index*: int   ## 1..8

  Switch* = object
    ## A footswitch (SPEC §4a).
    name*: string
    short_name*: string           ## up to 4 characters for the main screen ("" = from `name`)
    advanced*: bool               ## run by the rules program; the rest is unused
    send_mode*: SendMode
    channel*: ChannelSel
    cc*: uint8
    cc_enabled*: bool             ## false = suppress the standard CC ("CC: disabled")
    on_messages*: seq[MidiMsg]    ## optional extra message(s) sent alongside the CC
    off_messages*: seq[MidiMsg]
    feedback_mode*: FeedbackMode  ## auto|midi|disabled (LED control)
    on_color*: int                ## palette index (CC value 127 maps here)
    off_color*: int               ## palette index (CC value 0 maps here)
    pad*: PadAddr                 ## valid when send_mode == SEND_PAD

  Encoder* = object
    ## Rotary encoder (SPEC §4b).
    name*: string
    advanced*: bool               ## turns and clicks go to the rules program
    mode*: EncoderMode
    channel*: ChannelSel
    cc*: uint8
    min*: int
    max*: int
    init*: int
    feedback_mode*: FeedbackMode  ## midi|disabled, absolute only

  Push* = object
    ## Encoder push-switch (SPEC §4c).
    name*: string
    send_mode*: PushMode
    channel*: ChannelSel
    cc*: uint8
    feedback_mode*: FeedbackMode  ## midi|disabled, toggle only

  Expression* = object
    ## Expression-jack input (SPEC §4d).
    name*: string
    advanced*: bool               ## the rules program reads this pedal
    mode*: ExpressionMode
    channel*: ChannelSel
    cc*: uint8
    cal_min*: int                 ## raw ADC calibration (SPEC §4d, default full)
    cal_max*: int
    feedback_mode*: FeedbackMode  ## midi|disabled, toggle only

# --- channel helpers -------------------------------------------------------

proc default_channel*(): ChannelSel = ChannelSel(is_default: true, channel: 1)

proc explicit_channel*(ch: int): ChannelSel =
  ChannelSel(is_default: false, channel: clamp(ch, 1, 16))

proc resolve*(self: ChannelSel, system_default: MidiChannel): MidiChannel =
  if self.is_default: system_default else: self.channel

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
