## MIDI message model and raw-byte encoding (SPEC §4a "MidiMsg").
##
## v1 models CC, Program Change and Note on/off. SysEx is deferred (SPEC Q6).
## Channels are 1..16 in config/UI; the wire format is 0-based, handled here.

type
  MidiKind* = enum
    MIDI_CC
    MIDI_PROGRAM_CHANGE
    MIDI_NOTE_ON
    MIDI_NOTE_OFF

  MidiChannel* = int ## 1..16; validated in constructors, not a range type
                     ## (range fields leave objects without a valid default,
                     ## which breaks `seq` growth and `result` init).

  MidiMsg* = object
    ## One MIDI message. `channel` is 1..16 (the on-wire 0..15 is produced only
    ## in `to_bytes`). For CC, `data1`=controller, `data2`=value. For PC,
    ## `data1`=program. For notes, `data1`=note number, `data2`=velocity.
    kind*: MidiKind
    channel*: MidiChannel
    data1*: uint8
    data2*: uint8

  MidiPort* = enum
    ## Where a message came from / goes to (SPEC §5).
    PORT_USB
    PORT_AIR   ## LC12S radio <-> the user's existing Mate
    PORT_DIN   ## 5-pin DIN, if the board has it (TBD-HW)

proc cc*(channel: MidiChannel, controller, value: uint8): MidiMsg =
  MidiMsg(kind: MIDI_CC, channel: channel, data1: controller, data2: value)

proc program_change*(channel: MidiChannel, program: uint8): MidiMsg =
  MidiMsg(kind: MIDI_PROGRAM_CHANGE, channel: channel, data1: program)

proc note_on*(channel: MidiChannel, note, velocity: uint8): MidiMsg =
  MidiMsg(kind: MIDI_NOTE_ON, channel: channel, data1: note, data2: velocity)

proc note_off*(channel: MidiChannel, note, velocity: uint8 = 0): MidiMsg =
  MidiMsg(kind: MIDI_NOTE_OFF, channel: channel, data1: note, data2: velocity)

proc status_byte*(self: MidiMsg): uint8 =
  let ch = uint8(self.channel - 1)
  case self.kind
  of MIDI_CC: 0xB0'u8 or ch
  of MIDI_PROGRAM_CHANGE: 0xC0'u8 or ch
  of MIDI_NOTE_ON: 0x90'u8 or ch
  of MIDI_NOTE_OFF: 0x80'u8 or ch

proc byte_count*(self: MidiMsg): int =
  ## Program Change is 2 bytes; everything else here is 3.
  if self.kind == MIDI_PROGRAM_CHANGE: 2 else: 3

proc to_bytes*(self: MidiMsg): seq[uint8] =
  ## Serialize to raw MIDI bytes (for USB-MIDI / DIN / air). Data bytes are
  ## masked to 7 bits as the spec requires.
  result.add self.status_byte
  result.add (self.data1 and 0x7F'u8)
  if self.byte_count == 3:
    result.add (self.data2 and 0x7F'u8)

const NOTE_NAMES = ["C", "C#", "D", "D#", "E", "F", "F#", "G", "G#", "A", "A#", "B"]

proc note_name*(n: uint8): string =
  ## "C#3" etc., with middle C (60) = C3 (Ableton/Logic/Yamaha numbering).
  NOTE_NAMES[int(n) mod 12] & $(int(n) div 12 - 2)

proc short_token*(self: MidiMsg): string =
  ## Compact token for the event log, e.g. "CC5=127" / "PC3" / "C3=100".
  case self.kind
  of MIDI_CC: "CC" & $self.data1 & "=" & $self.data2
  of MIDI_PROGRAM_CHANGE: "PC" & $self.data1
  of MIDI_NOTE_ON:
    if self.data2 == 0: note_name(self.data1) & " off"   # running-status note off
    else: note_name(self.data1) & "=" & $self.data2
  of MIDI_NOTE_OFF: note_name(self.data1) & " off"

proc scaled*(x, lo, hi: int): int =
  ## A 0..127 position over [lo, hi] (either way round), rounded: an
  ## expression pedal moving a knob over part of its range. The rules
  ## runtime's `scale` and the standard expression record both use it.
  let r = (hi - lo) * clamp(x, 0, 127)
  lo + (if r >= 0: (r + 63) div 127 else: -((-r + 63) div 127))
