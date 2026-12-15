## MIDI learn (FIRMWARE-CHANGES 40): the messages a rig's gear answers to,
## offered one at a time so the gear can learn each in its MIDI learn mode.
##
## A rig from the editor carries its own list (`Config.learn`, in
## controls.json under "learn"): one entry per part of its gear that sends
## something, named as the editor names it. The pedal adds its standard
## controls' own messages (a switch set up on the pedal) to the end, unless
## the list already has them.
##
## **Packed.** The list travels and is kept as one string, a line per entry:
## `gear TAB part TAB output TAB messages`, output "" (USB and DIN), "u" or
## "d", each message its bytes in hex ("b0177f"), several space-separated.
## A config is copied whole between the cores and kept twice on each, and the
## pedal's heap is small: one string is one allocation, where a list of
## entries is three each. It's unpacked only while MIDI learn is up.

import ./[midi, controls]

const
  LearnMax* = 120            ## entries a rig carries (SHOW's index is 7 bits)
  LearnNameMax* = 24         ## characters of a gear's or a part's name
  LearnMsgsMax* = 4          ## messages one entry sends
  LearnTextMax* = 8 * 1024   ## the packed list's length, at most

type
  LearnEntry* = object
    gear*: string            ## what it belongs to: a gear's name ("Tremolo"), or the pedal's ("Switches")
    part*: string            ## what it is ("On/off", "Mix", "Scene: A", "Switch 4 DLY")
    msgs*: seq[MidiMsg]      ## what it sends, in order (one, usually)
    output*: MidiOutput      ## where: the gear's

proc same_message(a, b: MidiMsg): bool =
  ## The same control on the gear: kind, channel and number (not the value).
  a.kind == b.kind and a.channel == b.channel and a.data1 == b.data1

proc covers*(list: seq[LearnEntry], m: MidiMsg): bool =
  ## Something in `list` already sends to what `m` does.
  for e in list:
    for x in e.msgs:
      if same_message(x, m): return true

proc cut_name*(s: string): string =
  ## A name as the list keeps it: short, and nothing that would split a line.
  for c in s:
    if result.len >= LearnNameMax: break
    result.add(if c in {'\t', '\n', '\r'}: ' ' else: c)

# --- packed ------------------------------------------------------------------------

const Hex = "0123456789abcdef"

proc pack_learn*(list: seq[LearnEntry]): string =
  for e in list:
    if e.msgs.len == 0: continue
    result.add cut_name(e.gear)
    result.add '\t'
    result.add cut_name(e.part)
    result.add '\t'
    case e.output
    of OUT_USB: result.add 'u'
    of OUT_DIN: result.add 'd'
    of OUT_BOTH: discard
    result.add '\t'
    for k, m in e.msgs:
      if k >= LearnMsgsMax: break
      if k > 0: result.add ' '
      for b in m.to_bytes:
        result.add Hex[int(b shr 4)]
        result.add Hex[int(b and 0x0F)]
    result.add '\n'

proc hex_digit(c: char): int =
  case c
  of '0'..'9': ord(c) - ord('0')
  of 'a'..'f': ord(c) - ord('a') + 10
  of 'A'..'F': ord(c) - ord('A') + 10
  else: -1

proc message_of(hex: string, m: var MidiMsg): bool =
  ## "b0177f" -> CC 23 = 127 on channel 1. False if it isn't a message MIDI
  ## learn sends.
  if hex.len notin [4, 6]: return false
  var b: array[3, int]
  for i in 0 ..< hex.len div 2:
    let hi = hex_digit(hex[2 * i])
    let lo = hex_digit(hex[2 * i + 1])
    if hi < 0 or lo < 0: return false
    b[i] = hi * 16 + lo
  let ch = (b[0] and 0x0F) + 1
  let d1 = uint8(b[1] and 0x7F)
  let d2 = uint8(b[2] and 0x7F)
  case b[0] shr 4
  of 0xB: m = cc(ch, d1, d2)
  of 0xC: m = program_change(ch, d1)
  of 0x9: m = note_on(ch, d1, d2)
  of 0x8: m = note_off(ch, d1, d2)
  else: return false
  hex.len == (if b[0] shr 4 == 0xC: 4 else: 6)

proc unpack_learn*(text: string): seq[LearnEntry] =
  ## The list `pack_learn` made (a line it can't read is left out).
  var fields: seq[string]
  var cur = ""
  template line_done() =
    fields.add cur
    cur = ""
    if fields.len == 4 and result.len < LearnMax:
      var e = LearnEntry(gear: cut_name(fields[0]), part: cut_name(fields[1]),
                         output: case fields[2]
                           of "u": OUT_USB
                           of "d": OUT_DIN
                           else: OUT_BOTH)
      var hex = ""
      for c in fields[3] & " ":
        if c == ' ':
          var m: MidiMsg
          if hex.len > 0 and e.msgs.len < LearnMsgsMax and message_of(hex, m): e.msgs.add m
          hex = ""
        else: hex.add c
      if e.msgs.len > 0: result.add e
    fields.set_len(0)
  for c in text:
    case c
    of '\t':
      fields.add cur
      cur = ""
    of '\n': line_done()
    else: cur.add c
  if cur.len > 0 or fields.len > 0: line_done()
