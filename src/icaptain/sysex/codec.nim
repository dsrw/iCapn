## The iCap'n SysEx protocol's framing (see SYSEX.md): 7-bit packing, numbers
## as 7-bit groups, and building/parsing frames. Pure; the device, the host
## tests and (ported to JS) the web editor all speak exactly this.
##
##   F0 7D 49 43 <cmd> <seq> <body...> <check> F7
##
## <check> is the CRC-32 of cmd, seq and body, as 5 7-bit groups: every
## frame, both ways, so a garbled one is told from a good one (SYSEX.md).
##
## 7D is MIDI's non-commercial/educational ID: fine for development, but a
## shipping product needs its own manufacturer ID. "IC" after it keeps us
## apart from other 7D users.

import ../dfu/crc32

const
  SYSEX_ID* = [0x7D'u8, 0x49, 0x43]
  PROTOCOL_VERSION* = 19         ## 4: every frame carries a check; 5: INFO says the firmware's build, and it updates over SysEx; 6: the config is binary;
                                 ## 7: DATA up to 1 KB, several in flight (INFO's chunk and window); 8: PAGE; 9: DO
                                 ## 10: INPUT 5 (a hold, at once), EVENT 13 (home or not)
                                 ## 11: saved rigs (RIGS, target 5, READ and CLEAR of 32 + slot), and the
                                 ## firmware is target 6, for the flash's second layout (dfu/layout.nim)
                                 ## 12: TUNER, the pedal's tuner opening and closing (TUNER.md)
                                 ## 13: PITCH, a tuner reading (the app's AUv3) as SysEx, not note + bend
                                 ## 14: saved rigs by their serial (RIGS from one, READ and CLEAR of
                                 ## target 5 name one), sent and read deflated (rig_store.nim)
                                 ## 15: firmware slots that grow (SYSEX-DFU.md): BEGIN of target 6 says the
                                 ## firmware's slot size and whether it's deflated; INFO the bootloader's
                                 ## version, where the slots are and the saved rigs' floor; ROOM
                                 ## 16: EVENT 14, the pads' controller answering or not (CONTROLLERS.md); INFO's
                                 ## config CRC the one the blob stores (before, always CRC-32's residue)
                                 ## 17: EVENT 14 is 1 plus a bit for each dialect answering: 1 Akai's, 2
                                 ## Arturia's (a MiniLab 3: CONTROLLERS.md); an MPK answering is still 2
                                 ## 18: CALIBRATE and EVENT 15 (a jack calibrated), SETTINGS 11..18 (each jack's
                                 ## calibration, the ADC's counts); INPUT 4 a position as the rig reads it
                                 ## 19: CONTROLLERS (the rig's controllers, asked on either port), and
                                 ## USB's second port, "iCap'n Controllers" (CONTROLLERS.md)
  CHUNK_BYTES* = 1024          ## the most data bytes a DATA frame carries (before packing): INFO's chunk.
                               ## 4 flash pages, a quarter of a sector; any less is taken too (protocol 6 sent 256)
  UPLOAD_WINDOW* = 4           ## DATA frames a host may send ahead of their ACKs over USB (INFO's window;
                               ## 1 over the radio, which has no flow control): SYSEX.md, "An upload"
  READ_BYTES* = 256            ## data bytes per DATA_OUT (READ's answer)
  MAX_FRAME* = 1200            ## longest frame the device accepts, F0..F7: a whole DATA (1186)

  # host -> device
  CMD_HELLO* = 0x01'u8         ## -> INFO
  CMD_BEGIN* = 0x10'u8         ## target, length(5), crc32(5) -> ACK/NAK
  CMD_DATA* = 0x11'u8          ## offset(3), packed bytes -> ACK/NAK
  CMD_COMMIT* = 0x12'u8        ## -> ACK (stored) / NAK
  CMD_ABORT* = 0x13'u8         ## -> ACK
  CMD_CLEAR* = 0x14'u8         ## target -> ACK: remove the stored item
  CMD_REBOOT* = 0x15'u8        ## -> ACK, then restart
  CMD_READ* = 0x16'u8          ## target, offset(3) -> DATA_OUT / NAK
  # host -> device: connecting the editor (PEDAL-CONNECT.md)
  CMD_SUBSCRIBE* = 0x20'u8     ## on, lease seconds(2) -> ACK; EVENT frames follow
  CMD_INPUT* = 0x21'u8         ## kind, index, value(2) -> ACK / NAK: drive an input
  CMD_MODE* = 0x22'u8          ## mode (0 playing, 1 editing) -> ACK / NAK
  CMD_SHOW* = 0x23'u8          ## screen, kind, index -> ACK / NAK: show a screen, locked
  CMD_SETTINGS_READ* = 0x24'u8 ## -> SETTINGS
  CMD_SETTINGS_WRITE* = 0x25'u8 ## (setting, value(2))... -> ACK count / NAK
  CMD_SEND_MIDI* = 0x26'u8     ## output, (kind, channel, data1, data2)... -> ACK / NAK: send these (MIDI learn)
  CMD_MIRROR_TEST* = 0x27'u8   ## bytes(5), frame bytes(2), frames a pass -> ACK; MIRROR frames follow (MIRROR.md)
  CMD_MIRROR_SUB* = 0x28'u8    ## on (1) / off (0), lease seconds(2) -> ACK epoch; MIRROR frames follow (MIRROR.md)
  CMD_PAGE* = 0x29'u8          ## page(2), 0-based -> ACK page / NAK 8: the pedal goes to that page (protocol 8)
  CMD_DO* = 0x2A'u8            ## what (DO_*), id (ASCII) -> ACK / NAK 8: apply a group, flip gear (protocol 9)
  CMD_RIGS* = 0x2B'u8          ## from serial(5) -> RIG_LIST: the saved rigs (protocol 11; 14: by serial)
  CMD_ROOM* = 0x2D'u8          ## below(5) -> ACK rigs left (0: done) / NAK 13: the saved rigs moved up
                               ## out of the way of bigger firmware slots, a few a call (protocol 15)
  CMD_CALIBRATE* = 0x2E'u8     ## jack, on (1) / off (0) -> ACK / NAK 8: EVENT 15 says its reading, lowest
                               ## and highest while on (protocol 18); SETTINGS 11.. keep a calibration
  CMD_CONTROLLERS* = 0x2F'u8   ## -> CONTROLLER_LIST: the controllers the rig plays (protocol 19), answered
                               ## on the Controllers port too (the only frame there that is)
  CMD_PITCH* = 0x2C'u8         ## note, cents(2) (hundredths, offset binary), or nothing (no pitch): a tuner
                               ## reading, read only while the tuner's up; never answered (TUNER.md, protocol 13)
  # device -> host
  CMD_ACK* = 0x40'u8           ## status 0, value(5): next offset / length
  CMD_INFO* = 0x41'u8
  CMD_NAK* = 0x42'u8           ## error code, value(5): the offset expected
  CMD_DATA_OUT* = 0x43'u8      ## offset(3), total(3), packed bytes (none: the end)
  CMD_EVENT* = 0x44'u8         ## the stream: events (sysex/stream)
  CMD_SETTINGS* = 0x45'u8      ## (setting, value(2))...: the pedal's own settings
  CMD_MIRROR* = 0x46'u8        ## offset(5), data: the mirror's stream (seq: its epoch, 1..127), or
                               ## MIRROR_TEST's (seq 0; offset = its length: the end, and its counts)
  CMD_RIG_LIST* = 0x47'u8      ## count, room, next serial (0: none), then a saved rig each (SYSEX.md)
  CMD_TUNER_STATE* = 0x48'u8   ## open (1) or closed (0): the pedal's tuner, unasked, seq 0, on every
                               ## output (TUNER.md: what the app's tuner listens for, protocol 12)
  CMD_CONTROLLER_LIST* = 0x49'u8  ## count, then each controller: dialect, name (length, ASCII): CONTROLLERS' answer

  TARGET_RULES* = 1'u8         ## a compiled rules program (rules/program)
  TARGET_CONFIG* = 2'u8        ## the config blob (config_io); applies at once
  TARGET_BOARD* = 3'u8         ## the board descriptor (board.json); read only
  TARGET_SAVED_RIG* = 5'u8     ## a saved rig (rig_store.nim): kept (written to flash as it comes), and
                               ## READ and CLEAR of one by its serial (protocol 14)
  TARGET_FIRMWARE* = 6'u8      ## a new firmware, into the slot not running (SYSEX-DFU.md); write only.
                               ## (4 was the flash's first layout's: refused, NAK 8)

  # CMD_INPUT's kinds
  INPUT_SWITCH* = 1'u8         ## index, value 1 down / 0 up
  INPUT_TURN* = 2'u8           ## value: detents + 8192 (signed)
  INPUT_PUSH* = 3'u8           ## value 1 down / 0 up
  INPUT_JACK* = 4'u8           ## index, value 0..127 (as the rig reads it: after calibration, protocol 18)
  INPUT_HOLD* = 5'u8           ## what holding the push does, at once (protocol 10)
  TURN_BIAS* = 8192

  # CMD_MODE's modes
  MODE_PLAYING* = 0'u8         ## as ever
  MODE_EDITING* = 1'u8         ## inputs reported, not acted on

  # CMD_SHOW's screens (kind and index: SHOW_CONTROL's)
  SHOW_RELEASE* = 0'u8         ## unlock, and go home (kind 1: unlock, and stay where it is)
  RELEASE_STAY* = 1'u8         ## SHOW_RELEASE's kind: stay on the screen up
  SHOW_HOME* = 1'u8
  SHOW_SETUP* = 2'u8
  SHOW_CONTROLS* = 3'u8        ## the list of every control
  SHOW_CONTROL* = 4'u8         ## one control's settings: kind, index (0-based)
  SHOW_DISPLAY* = 5'u8
  SHOW_SYSTEM* = 6'u8
  SHOW_PALETTE* = 7'u8
  SHOW_LEARN* = 8'u8           ## MIDI learn: kind 0 the message, 1 "Sent"; index: its place in the pedal's list
  KIND_SWITCH* = 1'u8
  KIND_ENCODER* = 2'u8
  KIND_EXPRESSION* = 3'u8
  KIND_PUSH* = 4'u8

  # CMD_DO's whats
  DO_APPLY* = 0'u8             ## apply group `id`, as an `apply` step does
  DO_TOGGLE* = 1'u8            ## turn on/off memory `id` (`<gear>.<part>`) the other way
  DO_ID_MAX* = 64              ## the longest id

  # CMD_SEND_MIDI's outputs and message kinds
  SEND_BOTH* = 0'u8            ## USB and DIN
  SEND_USB* = 1'u8
  SEND_DIN* = 2'u8
  MSG_CC* = 1'u8
  MSG_PC* = 2'u8
  MSG_NOTE_ON* = 3'u8
  MSG_NOTE_OFF* = 4'u8
  SEND_MIDI_MAX* = 4           ## messages one SEND_MIDI carries

type
  SysexError* = enum
    SE_NONE = 0
    SE_FRAME = 1               ## malformed frame
    SE_CRC = 2                 ## whole-item CRC mismatch at COMMIT
    SE_ORDER = 3               ## DATA at the wrong offset (value: the expected one)
    SE_SIZE = 4                ## too large for the target
    SE_NO_SESSION = 5          ## DATA/COMMIT without BEGIN
    SE_INVALID = 6             ## the item failed validation (program verify, JSON)
    SE_STORE = 7               ## couldn't store it
    SE_TARGET = 8              ## unknown target
    SE_SHORT = 9               ## COMMIT before all the bytes arrived
    SE_CHECK = 10              ## the frame's check didn't match: garbled on the way, send it again
    SE_BUSY = 11               ## someone's using the pedal's menus: an upload waits; send it again
                               ## once they're done (PEDAL-CONNECT.md, "Both at once")
    SE_FULL = 12               ## no room for another saved rig (target 5)
    SE_ROOM = 13               ## the firmware's slots would reach the saved rigs (ROOM first), or
                               ## ROOM: not enough free above for those below (protocol 15)
    SE_BOOT = 14               ## its bootloader can't boot from slots there (the one before 15:
                               ## flashed by hand, once)
    SE_LAYOUT = 15             ## those slots would overwrite the running firmware (the updater first)

  Decoded* = enum
    DC_OK                      ## ours, and whole
    DC_NOT_OURS                ## not ours (or not SysEx): ignore it
    DC_BAD                     ## ours, but garbled (the check, a byte, too short)

  Frame* = object
    cmd*: uint8
    seq*: uint8
    body*: seq[uint8]

proc pack7*(data: open_array[uint8]): seq[uint8] =
  ## 8-bit bytes -> 7-bit: each group of up to 7 bytes becomes a byte of their
  ## high bits (bit k = byte k's bit 7) followed by the 7 low-bit bytes.
  var i = 0
  while i < data.len:
    let n = min(7, data.len - i)
    var hi = 0'u8
    for k in 0 ..< n:
      if (data[i + k] and 0x80) != 0: hi = hi or uint8(1 shl k)
    result.add hi
    for k in 0 ..< n: result.add(data[i + k] and 0x7F)
    i += n

proc unpack7*(data: open_array[uint8]): seq[uint8] =
  var i = 0
  while i < data.len:
    let hi = data[i]
    let n = min(7, data.len - i - 1)
    for k in 0 ..< n:
      result.add(data[i + 1 + k] or (if (hi and uint8(1 shl k)) != 0: 0x80'u8 else: 0))
    i += 1 + n

proc put_num*(dst: var seq[uint8], v: uint32, groups: int) =
  ## v as `groups` 7-bit groups, least significant first.
  for k in 0 ..< groups: dst.add uint8((v shr (7 * k)) and 0x7F)

proc get_num*(src: open_array[uint8], at, groups: int): uint32 =
  for k in 0 ..< groups:
    result = result or (uint32(src[at + k] and 0x7F) shl (7 * k))

const CHECK_LEN* = 5            ## the check's 7-bit groups

proc frame_check*(msg: open_array[uint8], first, last: int): uint32 =
  ## The check over msg[first..last] (cmd, seq and body).
  crc32(msg.to_open_array(first, last))

proc encode*(f: Frame): seq[uint8] =
  result = @[0xF0'u8]
  result.add SYSEX_ID
  result.add(f.cmd and 0x7F)
  result.add(f.seq and 0x7F)
  for b in f.body: result.add(b and 0x7F)
  result.put_num(frame_check(result, 4, result.len - 1), CHECK_LEN)
  result.add 0xF7

proc tuner_frame*(open: bool): seq[uint8] =
  ## TUNER: the pedal's tuner opened (or closed), for whoever listens (the
  ## app's AUv3 detects pitch only while it's open: TUNER.md).
  encode(Frame(cmd: CMD_TUNER_STATE, seq: 0, body: @[uint8(ord(open))]))

const
  PITCH_CENTER* = 8192         ## PITCH's cents: 14-bit hundredths of a cent, offset binary (8192: in tune)
  PITCH_LEN* = 15              ## PITCH with a note, F0..F7
  NO_PITCH_LEN* = 12           ## ...with none

proc pitch_frame*(note = -1, hundredths = 0): seq[uint8] =
  ## PITCH: `note` (MIDI, 0..127) `hundredths` of a cent off (+ sharp); no
  ## note (-1): no pitch. What the app's AUv3 sends (apple/TunerKit).
  var b: seq[uint8]
  if note >= 0:
    b.add uint8(note)
    b.put_num(uint32(clamp(hundredths, -PITCH_CENTER, PITCH_CENTER - 1) + PITCH_CENTER), 2)
  encode(Frame(cmd: CMD_PITCH, seq: 0, body: b))

proc decode_frame*(msg: open_array[uint8], f: var Frame): Decoded =
  ## A whole F0..F7 message -> frame, its check checked.
  if msg.len < 6 or msg[0] != 0xF0 or msg[^1] != 0xF7: return DC_NOT_OURS
  for k in 0 ..< SYSEX_ID.len:
    if msg[1 + k] != SYSEX_ID[k]: return DC_NOT_OURS
  for k in 1 ..< msg.len - 1:
    if (msg[k] and 0x80) != 0: return DC_BAD
  if msg.len < 6 + CHECK_LEN + 1: return DC_BAD
  let at = msg.len - 1 - CHECK_LEN
  if get_num(msg, at, CHECK_LEN) != frame_check(msg, 4, at - 1): return DC_BAD
  f.cmd = msg[4]
  f.seq = msg[5]
  f.body = @(msg.to_open_array(6, at - 1))
  DC_OK

proc decode*(msg: open_array[uint8], f: var Frame): bool =
  ## A whole F0..F7 message -> frame. False if it isn't ours or is garbled.
  decode_frame(msg, f) == DC_OK

# --- the assembler: raw MIDI bytes -> whole SysEx messages ------------------------

type
  SysexAssembler* = object
    ## A fixed buffer (static where the HAL is), not a seq: it never grows
    ## past MAX_FRAME, so a frame's bytes never take the heap.
    buf: array[MAX_FRAME, uint8]
    n: int
    active: bool
    overflow: bool

proc feed*(a: var SysexAssembler, b: uint8): bool =
  ## Feed one byte of the incoming stream. True when `message` is a complete
  ## F0..F7 message (take it before the next byte). Real-time bytes pass
  ## through; any other status byte abandons a message in progress.
  if b >= 0xF8: return false
  if b == 0xF0:
    a.buf[0] = b
    a.n = 1
    a.active = true; a.overflow = false
    return false
  if not a.active: return false
  if b == 0xF7:
    a.active = false
    if a.overflow: return false
    a.buf[a.n] = b
    inc a.n
    return true
  if (b and 0x80) != 0:
    a.active = false
    return false
  if a.n < MAX_FRAME - 1:
    a.buf[a.n] = b
    inc a.n
  else: a.overflow = true
  false

proc message*(a: SysexAssembler): seq[uint8] =
  ## The message `feed` just completed (a copy).
  @(a.buf.to_open_array(0, a.n - 1))
