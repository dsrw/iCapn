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
    MIDI_REALTIME   ## a real-time message a step sends: Start, Continue or Stop
                    ## (`data1`: its byte; no channel). The clock itself is core0's (`tempo`)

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
    PORT_USB   ## USB: the main port (cable 0), or the gear in gear mode (USB-HOST.md)
    PORT_AIR   ## LC12S radio <-> the user's existing Mate
    PORT_DIN   ## 5-pin DIN, if the board has it (TBD-HW)
    PORT_CTL   ## USB's second port, "iCap'n Controllers" (cable 1): the traffic of the
               ## controllers the rig plays (CONTROLLERS.md, "Where it goes"); on USB's one
               ## port where there's no second (gear mode, a HAL with one)

proc cc*(channel: MidiChannel, controller, value: uint8): MidiMsg =
  MidiMsg(kind: MIDI_CC, channel: channel, data1: controller, data2: value)

proc program_change*(channel: MidiChannel, program: uint8): MidiMsg =
  MidiMsg(kind: MIDI_PROGRAM_CHANGE, channel: channel, data1: program)

proc note_on*(channel: MidiChannel, note, velocity: uint8): MidiMsg =
  MidiMsg(kind: MIDI_NOTE_ON, channel: channel, data1: note, data2: velocity)

proc note_off*(channel: MidiChannel, note, velocity: uint8 = 0): MidiMsg =
  MidiMsg(kind: MIDI_NOTE_OFF, channel: channel, data1: note, data2: velocity)

proc realtime_msg*(b: uint8): MidiMsg =
  ## A real-time message (Start 0xFA, Continue 0xFB, Stop 0xFC).
  MidiMsg(kind: MIDI_REALTIME, channel: 1, data1: b)

proc status_byte*(self: MidiMsg): uint8 =
  let ch = uint8(clamp(self.channel, 1, 16) - 1)
  case self.kind
  of MIDI_CC: 0xB0'u8 or ch
  of MIDI_PROGRAM_CHANGE: 0xC0'u8 or ch
  of MIDI_NOTE_ON: 0x90'u8 or ch
  of MIDI_NOTE_OFF: 0x80'u8 or ch
  of MIDI_REALTIME: self.data1

proc byte_count*(self: MidiMsg): int =
  ## Program Change is 2 bytes, a real-time message 1; everything else here is 3.
  case self.kind
  of MIDI_PROGRAM_CHANGE: 2
  of MIDI_REALTIME: 1
  else: 3

proc to_bytes*(self: MidiMsg): seq[uint8] =
  ## Serialize to raw MIDI bytes (for USB-MIDI / DIN / air). Data bytes are
  ## masked to 7 bits as the spec requires.
  result.add self.status_byte
  if self.byte_count == 1: return
  result.add (self.data1 and 0x7F'u8)
  if self.byte_count == 3:
    result.add (self.data2 and 0x7F'u8)

proc realtime_name*(b: uint8): string =
  ## What a real-time message is called: "Start", "Continue", "Stop" (the clock: "Clock").
  case b
  of 0xFA'u8: "Start"
  of 0xFB'u8: "Continue"
  of 0xFC'u8: "Stop"
  of 0xF8'u8: "Clock"
  else: "RT"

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
  of MIDI_REALTIME: realtime_name(self.data1)

proc scaled*(x, lo, hi: int): int =
  ## A 0..127 position over [lo, hi] (either way round), rounded: an
  ## expression pedal moving a knob over part of its range. The rules
  ## runtime's `scale` and the standard expression record both use it.
  let r = (hi - lo) * clamp(x, 0, 127)
  lo + (if r >= 0: (r + 63) div 127 else: -((-r + 63) div 127))

# --- MIDI in: raw bytes to messages ---------------------------------------------------

type
  MidiParser* = object
    ## Incoming raw MIDI bytes (USB-MIDI's stream, the radio's), one at a time
    ## (`feed`), with running status. Every HAL's MIDI in goes through one per
    ## port (hal.nim's `midi_byte`).
    status: uint8      ## the running status: a channel message's (0: none)
    data1: uint8
    have_d1: bool

  MidiInKind* = enum
    MI_NONE      ## nothing complete yet (or a byte that's dropped)
    MI_MSG       ## a CC, a program change, a note on or off
    MI_REALTIME  ## a real-time byte: the clock, Start, Continue or Stop
    MI_BEND      ## a pitch bend: its channel, and its value's low and high 7 bits as data1, data2

  MidiIn* = object
    ## What a byte completes.
    kind*: MidiInKind
    msg*: MidiMsg      ## MI_MSG, MI_BEND
    realtime*: uint8   ## MI_REALTIME: the byte

proc feed*(p: var MidiParser, b: uint8): MidiIn =
  ## One raw byte in. Real-time bytes come anywhere, even inside a message, and
  ## leave it be: the clock, Start, Continue and Stop pace pads' pulsing and
  ## blinking (PADS.md), the rest go. A channel status byte starts a message
  ## (and the running status); any other (SysEx and its end, system common)
  ## ends it, and the data bytes after it go until the next: whole SysEx
  ## messages are the SysexAssembler's. A note on of velocity 0 is a note off;
  ## channel pressure and poly aftertouch are read and dropped.
  if b >= 0xF8'u8:
    if b in [0xF8'u8, 0xFA'u8, 0xFB'u8, 0xFC'u8]: return MidiIn(kind: MI_REALTIME, realtime: b)
    return
  if (b and 0x80'u8) != 0:
    p.status = (if b < 0xF0'u8: b else: 0'u8)
    p.have_d1 = false
    return
  if p.status == 0: return
  let hi = p.status and 0xF0'u8
  let ch = int(p.status and 0x0F'u8) + 1
  case hi
  of 0xC0'u8: result = MidiIn(kind: MI_MSG, msg: program_change(ch, b))
  of 0xD0'u8: discard
  else:                                   # 0x80, 0x90, 0xA0, 0xB0, 0xE0: two data bytes
    if not p.have_d1:
      p.data1 = b
      p.have_d1 = true
      return
    p.have_d1 = false
    let d1 = p.data1
    case hi
    of 0xB0'u8: result = MidiIn(kind: MI_MSG, msg: cc(ch, d1, b))
    of 0x90'u8: result = MidiIn(kind: MI_MSG, msg: (if b == 0: note_off(ch, d1) else: note_on(ch, d1, b)))
    of 0x80'u8: result = MidiIn(kind: MI_MSG, msg: note_off(ch, d1, b))
    of 0xE0'u8: result = MidiIn(kind: MI_BEND, msg: MidiMsg(channel: ch, data1: d1, data2: b))
    else: discard                         # poly aftertouch
