## What crosses between the cores, and the primitives that carry it.
##
## Core0 owns the hardware and the engine; core1 owns the UI. Neither reads the
## other's memory. What crosses:
##
## - core0 -> core1: input events, log entries, and a status block (switch,
##   pedal and battery state).
## - core1 -> core0: the config (on change), the UI state (the screen and the
##   LED preview), and commands that need the engine, like firing the encoder's
##   push control.
##
## Two transports carry it, chosen at compile time:
## - `xcore/plain_link` (default): rings, seqlocks and a config mailbox, each with
##   one writer.
## - `xcore/ed_link` (`-d:icap_ed`): a `Shared` object with synced Ed fields, one
##   instance per core. Single-core only for now: Ed's thread-local state is
##   plain globals without OS threads.
##
## Both offer the same procs, below; the loops don't know which they use.
##
## On the single-core build (the sim) both loops run on core0, one pass each in
## turn; the transport carries the same data either way.

import ./core
import ./models/[config, palette]
import ./ui/model

const
  MaxSwitches* = 16
  MaxPedals* = 4

# --- what crosses ---------------------------------------------------------------

type
  InputKind* = enum
    IN_SWITCH      ## a footswitch edge (index, down)
    IN_ENC_TURN    ## encoder detents since the last pass (delta)
    IN_ENC_DOWN    ## encoder button pressed
    IN_ENC_UP      ## encoder button released

  InputEvent* = object
    ## core0 -> core1. Core0 forwards every input, whatever it does with it
    ## itself, so the UI can react to a footswitch even on the main screen.
    kind*: InputKind
    index*: uint8
    down*: bool
    delta*: int16
    ticks_ms*: uint32   ## when core0 saw it (core1 may be mid-draw)

  Command* = enum
    CMD_ENCODER_PUSH  ## fire the encoder's push control (a click on main)

  Status* = object
    ## core0 -> core1: the engine and hardware state the UI shows.
    sw_on*: array[MaxSwitches, bool]
    sw_led*: array[MaxSwitches, int16]
    exp_latched*, exp_toggle*: array[MaxPedals, bool]
    exp_sent*: array[MaxPedals, int16]
    exp_raw*: array[MaxPedals, int16]   ## raw ADC; only kept current on Controls
    exp_raw_valid*: bool                ## exp_raw is current (core0 saw Controls)
    enc_value*: int32
    push_on*: bool
    battery_pct*: int16
    battery_present*, on_usb*: bool
    local_seq*: uint32   ## EventLog.local_seq (bumped by player activity)

  LedBase* = enum
    LB_ENGINE   ## each switch shows the engine's colour
    LB_OFF      ## all dark (setup screens)
    LB_ALL      ## all one colour (palette preview)

  UiState* = object
    ## core1 -> core0: what core0 needs to know about the UI.
    screen*: Screen       ## routes switch presses (MIDI only on SC_MAIN)
    led_base*: LedBase
    led_all*: Color
    led_one*: int16       ## one switch shown in `led_one_color` (-1 = none)
    led_one_color*: Color

# --- the transport ---------------------------------------------------------------
#
# core0: send_input, send_log, send_status, take_ui_state, take_config,
#        take_command, io_link_tick
# core1: take_input, take_log, take_status, send_ui_state, send_config,
#        send_command, ui_link_tick
# Each `take_*` returns false when there's nothing new.

when defined(icap_ed):
  include ./xcore/ed_link
else:
  include ./xcore/plain_link
