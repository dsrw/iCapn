## The tuner (TUNER.md): a chromatic tuner screen fed over MIDI. The pedal has
## no audio in; something else hears the instrument and tells it the pitch:
##
## - **PITCH**, our own SysEx (SYSEX.md, protocol 13: the app's AUv3):
##   `F0 7D 49 43 2C <seq> <note> <cents lo> <cents hi> <check> F7`, the note
##   (MIDI, 0..127) and the cents (14-bit hundredths, offset binary: 8192 = 0),
##   or no note and cents (`F0 7D 49 43 2C <seq> <check> F7`): no pitch;
## - **a note and 14-bit pitch bend** (third-party pitch-to-MIDI trackers): the
##   pitch is the note plus the bend, at the default bend range of ±2
##   semitones, whatever way the tracker splits it between the two;
## - **Fractal's tuner message** (Axe-Fx III, FM3, FM9: "MIDI for 3rd Party
##   Devices", rev 1.4, "MIDI TUNE"): `F0 00 01 74 <model> 11 nn ss cc F7`,
##   the note (0..11, 0 = A), the string, the cents offset-binary (63 = 0).
##
## Any way the tuner shows the nearest note and how far off it is, so any
## tuning (E♭ standard, drop D) just works. Nothing is read while it's closed:
## the caller asks `open` first, and the HAL only queues pitch bends then.
##
## A SysEx reading (PITCH or Fractal's) is whole: nothing else can change what
## it says. Note + bend can't be told from other notes (pads' colours on every
## channel, a keyboard), so once a SysEx reading's been heard, until the tuner
## closes, notes and bends are ignored. Before that, each channel keeps its
## own note and bend, the reading the channel heard last (a channel per string,
## poly, can read them all later); a bend moves only its own channel's note,
## and once any channel has bent, a note on a channel that never has (a pad's
## colour, a key) shows nothing.

from std/math import floor_div
import ./sysex/codec

const
  BEND_CENTRE* = 8192        ## a 14-bit pitch bend's middle: no bend
  BEND_RANGE_CENTS* = 200    ## ±2 semitones, MIDI's default (RPN 0)
  IN_TUNE_TENTHS* = 20       ## within ±2 cents (in tenths): in tune
  TUNER_IDLE_MS* = 1500'u32  ## nothing heard this long: no note (the idle state)
  NO_NOTE* = -1              ## `Tuner.pc`: nothing heard
  NO_OCTAVE* = -1            ## `Tuner.octave`: the source doesn't say (Fractal's)
  FRACTAL_ID* = [0x00'u8, 0x01, 0x74]  ## Fractal Audio's SysEx manufacturer id
  FRACTAL_TUNE* = 0x11'u8    ## its tuner message's function (pushed, never asked for)
  FRACTAL_A_PC = 9           ## its note 0 is A (pitch class 9: C = 0)

type
  Tuner* = object
    open*: bool          ## the tuner's up: MIDI in is read for it
    pc*: int             ## the nearest note's pitch class, 0 = C .. 11 = B (NO_NOTE: none)
    octave*: int         ## ...its octave (scientific: A4 = 440 Hz, MIDI 69), or NO_OCTAVE
    tenths*: int         ## how far off, in tenths of a cent (-500 .. 500; + sharp)
    heard_at*: uint32    ## when the reading came
    sysex_heard*: bool   ## a SysEx reading came while it's been up: notes and bends ignored
    shown: int           ## the channel it came from (-1: SysEx, or none)
    bent: uint16         ## the channels that sent a bend while it's been up
    held: array[16, int8]   ## per channel: the note it holds (-1: none)
    bend: array[16, int16]  ## per channel: its last pitch bend (0 .. 16383)

proc nearest(note, tenths: int): tuple[note, tenths: int] =
  ## A note and how far off it is (tenths of a cent, any way: past ±50 cents
  ## it's another note's) as the nearest note (MIDI number) and how far off
  ## that is (-500 .. 499).
  let total = note * 1000 + tenths              # tenths of a cent from MIDI note 0
  let n = floor_div(total + 500, 1000)
  (n, total - n * 1000)

proc reading*(note, bend: int, range_cents = BEND_RANGE_CENTS): tuple[note, tenths: int] =
  ## A note and a 14-bit bend as the nearest note (MIDI number) and how far
  ## off it is, in tenths of a cent (-500 .. 499).
  let off = bend - BEND_CENTRE                  # -8192 .. 8191
  let num = off * range_cents * 10              # tenths of a cent, x 8192
  let bent = (if num >= 0: (num + 4096) div 8192 else: -((-num + 4096) div 8192))
  nearest(note, bent)

proc clear(t: var Tuner) =
  t.pc = NO_NOTE
  t.octave = NO_OCTAVE
  t.tenths = 0
  t.shown = -1
  t.sysex_heard = false
  t.bent = 0
  for c in 0 ..< 16:
    t.held[c] = -1
    t.bend[c] = int16(BEND_CENTRE)

proc init*(_: typedesc[Tuner]): Tuner =
  result.clear()

proc set_open*(t: var Tuner, on: bool) =
  ## Open or close it; either way it starts with nothing heard.
  if on == t.open: return
  t.open = on
  t.clear()

proc in_tune*(t: Tuner): bool = t.pc != NO_NOTE and abs(t.tenths) <= IN_TUNE_TENTHS

proc show(t: var Tuner, note, tenths: int, now: uint32) =
  t.pc = note mod 12
  t.octave = note div 12 - 1
  t.tenths = tenths
  t.heard_at = now

proc show_channel(t: var Tuner, c: int, now: uint32) =
  let (n, tenths) = reading(int(t.held[c]), int(t.bend[c]))
  if n in 0 .. 127:
    t.show(n, tenths, now)
    t.shown = c

proc note_on*(t: var Tuner, channel, note: int, now: uint32) =
  ## A note on (channel 1..16): the reading, with the channel's bend; but on
  ## a channel that's never bent, once another has, it's held and not shown.
  if not t.open or t.sysex_heard or channel notin 1 .. 16 or note notin 0 .. 127: return
  t.held[channel - 1] = int8(note)
  if t.bent != 0 and (t.bent and (1'u16 shl (channel - 1))) == 0: return
  t.show_channel(channel - 1, now)

proc note_off*(t: var Tuner, channel, note: int, now: uint32) =
  ## The channel's note let go: nothing heard (if it was the one showing).
  if not t.open or t.sysex_heard or channel notin 1 .. 16 or t.held[channel - 1] != note: return
  t.held[channel - 1] = -1
  if t.shown == channel - 1:
    t.pc = NO_NOTE
    t.tenths = 0

proc pitch_bend*(t: var Tuner, channel, value: int, now: uint32) =
  ## A pitch bend (0 .. 16383): the reading moves, with a note held.
  if not t.open or t.sysex_heard or channel notin 1 .. 16: return
  t.bend[channel - 1] = int16(clamp(value, 0, 16383))
  t.bent = t.bent or (1'u16 shl (channel - 1))
  if t.held[channel - 1] >= 0: t.show_channel(channel - 1, now)

proc is_fractal_tune*(msg: open_array[uint8]): bool =
  ## Fractal's tuner message: F0 00 01 74 <model> 11 nn ss cc F7.
  msg.len == 10 and msg[0] == 0xF0 and msg[1] == FRACTAL_ID[0] and msg[2] == FRACTAL_ID[1] and
    msg[3] == FRACTAL_ID[2] and msg[5] == FRACTAL_TUNE and msg[9] == 0xF7

proc fractal*(t: var Tuner, msg: open_array[uint8], now: uint32): bool =
  ## Fractal's tuner message, if it is one (true): the note (no octave: it
  ## doesn't say) and the cents. Only received, never sent.
  if not t.open or not is_fractal_tune(msg) or msg[6] > 11: return false
  t.pc = (int(msg[6]) + FRACTAL_A_PC) mod 12
  t.octave = NO_OCTAVE
  t.tenths = clamp(int(msg[8]) - 63, -50, 50) * 10
  t.heard_at = now
  t.shown = -1
  t.sysex_heard = true
  true

proc is_pitch*(msg: open_array[uint8]): bool =
  ## PITCH, by its head (F0 7D 49 43 2C): ours, whether it's whole or not.
  msg.len > 5 and msg[0] == 0xF0 and msg[1] == SYSEX_ID[0] and msg[2] == SYSEX_ID[1] and
    msg[3] == SYSEX_ID[2] and msg[4] == CMD_PITCH

proc pitch*(t: var Tuner, msg: open_array[uint8], now: uint32): bool =
  ## PITCH (SYSEX.md), if it is one (true, taken: closed, or garbled, it's
  ## dropped): the note and its cents, or no pitch.
  if not is_pitch(msg): return false
  result = true
  if not t.open or msg.len notin [PITCH_LEN, NO_PITCH_LEN] or msg[^1] != 0xF7: return
  for k in 1 ..< msg.len - 1:
    if msg[k] >= 0x80: return
  let at = msg.len - 1 - CHECK_LEN
  if get_num(msg, at, CHECK_LEN) != frame_check(msg, 4, at - 1): return
  t.sysex_heard = true
  t.shown = -1
  if msg.len == NO_PITCH_LEN:
    t.pc = NO_NOTE
    t.tenths = 0
    return
  let h = int(get_num(msg, 7, 2)) - PITCH_CENTRE      # hundredths of a cent
  let (n, tenths) = nearest(int(msg[6]), (if h >= 0: (h + 5) div 10 else: -((-h + 5) div 10)))
  if n in 0 .. 127: t.show(n, tenths, now)

proc sysex_in*(t: var Tuner, msg: open_array[uint8], now: uint32): bool =
  ## A reading over SysEx, ours (PITCH) or Fractal's: true if it's one, taken.
  ## PITCH is taken (and dropped) while the tuner's closed too, so it's never
  ## answered as a request; Fractal's is left alone then.
  t.pitch(msg, now) or (t.open and t.fractal(msg, now))

proc tick*(t: var Tuner, now: uint32) =
  ## Nothing heard for a while: the idle state.
  if t.open and t.pc != NO_NOTE and now - t.heard_at >= TUNER_IDLE_MS:
    t.pc = NO_NOTE
    t.tenths = 0

const SHARP_NAMES* = ["C", "C#", "D", "D#", "E", "F", "F#", "G", "G#", "A", "A#", "B"]
  ## The notes as the tuner names them: sharps (D#, not Eb).

proc note_text*(t: Tuner): string =
  ## "D#2", or "D#" with no octave; "" with nothing heard.
  if t.pc == NO_NOTE: return ""
  SHARP_NAMES[t.pc] & (if t.octave != NO_OCTAVE: $t.octave else: "")

proc cents_text*(tenths: int): string =
  ## "+3", "-12", "0": whole cents, rounded (a sign but on zero).
  let c = (if tenths >= 0: (tenths + 5) div 10 else: -((-tenths + 5) div 10))
  if c > 0: "+" & $c elif c < 0: $c else: "0"
