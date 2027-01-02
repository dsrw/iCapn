## The device's side of the SysEx protocol (SYSEX.md): one upload session at
## a time, in RAM until COMMIT. Pure: it never touches flash. On COMMIT,
## CLEAR or REBOOT it tells the caller, which validates and stores, then calls
## `finish` for the reply. A firmware (target 6) and a saved rig (target 5)
## aren't held in RAM: the receiver keeps their order, and hands each part to
## the caller to write to flash as it comes (RA_FW_*, `target` saying which),
## which answers with `fw_reply`.

import ./codec
import ../dfu/crc32

export codec

const
  SESSION_TIMEOUT_MS* = 10_000 ## an upload idle this long is dropped
  REPEAT_MS* = 3_000          ## a command sent again this soon (same seq and check) is answered
                              ## again, not done again: its answer was lost
  REPEATS = 8

type
  RxAction* = enum
    RA_NONE      ## just send `reply` (if any)
    RA_COMMIT    ## `data()` holds the whole item for `target`: store it, then finish()
    RA_CLEAR     ## remove the stored item for `target`, then finish()
    RA_REBOOT    ## send `reply`, then restart
    RA_INFO      ## answer with info(), given the config's length and CRC
    RA_READ      ## answer with read_reply(), given `target`'s bytes
    RA_CONNECT   ## a command for the editor's connection (`cmd`, `body`): the caller answers
    RA_FW_BEGIN  ## a firmware or a saved rig (`target`) is coming (`length`, `crc`; a saved
                 ## rig: `rig`, the one it may replace): get ready, then fw_reply()
    RA_FW_DATA   ## its next bytes, in order (`body`): write them, then fw_reply()
    RA_FW_COMMIT ## all of it's here: check it and keep it (a firmware: the one to boot),
                 ## then fw_reply()

  RxOut* = object
    reply*: seq[uint8]
    action*: RxAction
    target*: uint8
    offset*: int               ## RA_READ: where from
    rig*: uint32               ## RA_READ, RA_CLEAR of a saved rig: its serial; RA_FW_BEGIN of
                               ## one: the rig it may replace if there's no room (0: none)
    seq*: uint8                ## RA_INFO / RA_READ / RA_CONNECT: the request's seq
    cmd*: uint8                ## RA_CONNECT: which command
    body*: seq[uint8]          ## ...and its body; RA_FW_DATA: the bytes
    length*: int               ## RA_FW_BEGIN: the image's length...
    crc*: uint32               ## ...and CRC
    fw_slot_size*: uint32      ## RA_FW_BEGIN of a firmware (protocol 15): its slot size (0: not said)...
    fw_deflated*: bool         ## ...whether it comes deflated (segments: SYSEX-DFU.md)...
    fw_raw_len*: uint32        ## ...the image's length and CRC, inflated...
    fw_raw_crc*: uint32
    fw_segment*: uint32        ## ...and its bytes a segment
    value*: int                ## RA_FW_COMMIT: what its ACK says (a saved rig: its serial)
    check*: uint32             ## the request's check, to `remember` its answer by
    rcmd: uint8                ## the request's command
    remember*: bool            ## a command that does something: keep its answer for a resend

  Answered = object
    cmd: uint8
    seq: uint8
    check: uint32
    at: int64
    reply: seq[uint8]

  InfoExtra* = object
    ## What INFO says beyond the uploads: who the pedal is and which rig it holds.
    config_len*: int           ## the live config blob's length and CRC
    config_crc*: uint32
    unique_id*: array[8, uint8]
    version*: array[3, uint8]  ## the firmware's major, minor, patch
    program_format*: int       ## the rules program format it runs
    mode*: uint8               ## MODE_PLAYING / MODE_EDITING
    subscribed*, locked*: bool
    rig_edited*: bool
    busy*: bool                ## someone's using its menus: an upload waits (SE_BUSY)
    rules_broken*: bool        ## advanced controls with no program that fits them (its "connect
                               ## the editor"): not while the rest of an upload is on its way
    rig_fingerprint*: uint32   ## the rig as it is now
    rig_version*: uint32       ## ...and as it was last synced
    rig_id*: string
    build_id*: uint32          ## the firmware's build (0: not a firmware image: the host engine)
    can_update*: bool          ## it takes a new firmware over SysEx (target 6)
    layout*: uint8             ## its flash's layout (dfu/layout.nim's FLASH_LAYOUT; 0: none, another chip)
    saved_rigs*: bool          ## it keeps saved rigs (RIGS, targets 5 and 32 + slot)
    trial*: bool               ## it runs a new firmware that hasn't been confirmed yet
    slot*: uint8               ## the firmware slot it runs from (0 A, 1 B)
    foreign*: bool             ## a firmware for another chip (the ESP32-S3's) or another board: not
                               ## the STD10's image the editor carries, so its build isn't compared
    window*: int               ## DATA frames the asker may send ahead of their ACKs (UPLOAD_WINDOW over
                               ## USB, 1 over the radio); 0 is taken as 1
    updater*: bool             ## it runs the updater (SYSEX-DFU.md): it takes a firmware, nothing else
    boot_version*: uint8       ## its bootloader's (0: none; 1: the one before protocol 15)
    b_at*, b_size*: uint32     ## where its slot B is (size 0: not placed)...
    a_size*: uint32            ## ...and slot A's size (A starts at 0x010000)
    floor*: uint32             ## the lowest flash its saved rigs may use
    rigs_lowest*: uint32       ## the lowest its saved rigs do use (0: none)

  Receiver* = object
    max_len*: array[7, int]    ## per target (index 1 rules, 2 config, 5 a saved rig, 6 firmware); 0 = none
    firmware*: string          ## for INFO
    stored_len*: int           ## the stored rules program, for INFO
    stored_crc*: uint32
    busy*: bool                ## someone's using the pedal's menus: a rig upload (BEGIN, target
                               ## 1 or 2) is refused, SE_BUSY, to be sent again once they're done
    active: bool
    target: uint8
    length: int
    crc: uint32
    data: string               ## the item so far (bytes; a string, so a config is
                               ## parsed and kept without a copy: the heap is small)
    received: int              ## a firmware's or saved rig's bytes written so far (not kept here)
    taken: int                 ## the length of the item take_data() moved out
    last_ms: int64
    pending_seq: uint8         ## seq of the COMMIT/CLEAR awaiting finish
    answered: array[REPEATS, Answered]   ## the last commands' answers, for resends
    next_answer: int

proc reply*(cmd, sq: uint8, body: seq[uint8]): seq[uint8] =
  encode(Frame(cmd: cmd, seq: sq, body: body))

proc ack*(sq: uint8, value: int): seq[uint8] =
  var b = @[0'u8]
  b.put_num(uint32(value), 5)
  reply(CMD_ACK, sq, b)

proc nak*(sq: uint8, err: SysexError, value = 0): seq[uint8] =
  var b = @[uint8(ord(err))]
  b.put_num(uint32(value), 5)
  reply(CMD_NAK, sq, b)

proc data*(self: Receiver): seq[uint8] =
  ## The item so far, as bytes (a copy: for tests).
  result = new_seq[uint8](self.data.len)
  for i, ch in self.data: result[i] = uint8(ord(ch))

proc take_data*(self: var Receiver): string =
  ## After RA_COMMIT: the item (its bytes), moved out; its length is kept
  ## for finish().
  self.taken = self.data.len
  move self.data
proc active*(self: Receiver): bool = self.active

proc drop(self: var Receiver) =
  self.active = false
  self.data = ""               # give the RAM back
  self.received = 0
  self.taken = 0

proc tick*(self: var Receiver, now: int64) =
  if self.active and now - self.last_ms > SESSION_TIMEOUT_MS: self.drop()

const
  INFO_UNIQUE_ID* = 25         ## INFO's body offsets past the uploads' part
  INFO_VERSION* = 35
  INFO_FORMAT* = 38
  INFO_MODE* = 39
  INFO_FLAGS* = 40             ## bit 0 subscribed, 1 screen locked, 2 rig edited, 3 busy (its menus
                               ## in use: uploads wait), 4 its advanced controls need their program
  INFO_RIG_FINGERPRINT* = 41
  INFO_RIG_VERSION* = 46
  INFO_BUILD* = 51             ## the firmware's build id
  INFO_FIRMWARE* = 56          ## bit 0 it can update, 1 an unconfirmed new firmware, 2 it runs from slot B,
                               ## 3 it's another chip's firmware (ESP32-S3.md), 4 its flash is laid out
                               ## the second way (dfu/layout.nim: 640 KB slots; protocol 11), 5 it
                               ## keeps saved rigs
  INFO_WINDOW* = 57            ## DATA frames a host may send ahead of their ACKs (protocol 7)
  INFO_FLASH* = 58             ## (protocol 15) the bootloader's version, B's start and size, A's size, the
                               ## saved rigs' floor and the lowest they use (5 each): SYSEX-DFU.md
  INFO_RIG_ID* = 84            ## length, then the id's characters, then the firmware name (58 before
                               ## protocol 15, 57 before 7)
  RIG_ID_MAX* = 63

proc info*(self: Receiver, sq: uint8, x: InfoExtra): seq[uint8] =
  ## INFO: who the pedal is and what it holds. The config's length and CRC
  ## are passed in: it's the live one, which the caller serializes.
  var b: seq[uint8]
  b.add PROTOCOL_VERSION
  b.put_num(CHUNK_BYTES, 2)
  b.put_num(uint32(self.max_len[TARGET_RULES]), 3)
  b.put_num(uint32(self.max_len[TARGET_CONFIG]), 3)
  b.put_num(uint32(self.stored_len), 3)
  b.put_num(self.stored_crc, 5)
  b.put_num(uint32(x.config_len), 3)
  b.put_num(x.config_crc, 5)
  b.add pack7(x.unique_id)                      # 8 bytes -> 10
  for v in x.version: b.add(v and 0x7F)
  b.add uint8(x.program_format and 0x7F)
  b.add x.mode
  b.add uint8(ord(x.subscribed) or (ord(x.locked) shl 1) or (ord(x.rig_edited) shl 2) or
              (ord(x.busy) shl 3) or (ord(x.rules_broken) shl 4))
  b.put_num(x.rig_fingerprint, 5)
  b.put_num(x.rig_version, 5)
  b.put_num(x.build_id, 5)
  b.add uint8(ord(x.can_update) or (ord(x.trial) shl 1) or (int(x.slot and 1) shl 2) or
              (ord(x.foreign) shl 3) or (ord(x.layout == 2) shl 4) or (ord(x.saved_rigs) shl 5) or
              (ord(x.updater) shl 6))
  b.add uint8(clamp(x.window, 1, 127))
  b.add(x.boot_version and 0x7F)
  for v in [x.b_at, x.b_size, x.a_size, x.floor, x.rigs_lowest]: b.put_num(v, 5)
  let n = min(x.rig_id.len, RIG_ID_MAX)
  b.add uint8(n)
  for k in 0 ..< n: b.add(uint8(ord(x.rig_id[k])) and 0x7F)
  for c in self.firmware: b.add(uint8(ord(c)) and 0x7F)
  reply(CMD_INFO, sq, b)

proc read_reply_part*(sq: uint8, total, offset: int, part: open_array[uint8]): seq[uint8] =
  ## DATA_OUT: `part` (up to READ_BYTES of an item of `total` bytes) from `offset`.
  if offset < 0 or offset > total: return nak(sq, SE_SIZE, total)
  var b: seq[uint8]
  b.put_num(uint32(offset), 3)
  b.put_num(uint32(total), 3)
  if part.len > 0: b.add pack7(part)
  reply(CMD_DATA_OUT, sq, b)

proc read_reply*(sq: uint8, item: open_array[uint8], offset: int): seq[uint8] =
  ## DATA_OUT: up to READ_BYTES of `item` from `offset` (none at the end).
  if offset < 0 or offset > item.len: return nak(sq, SE_SIZE, item.len)
  var b: seq[uint8]
  b.put_num(uint32(offset), 3)
  b.put_num(uint32(item.len), 3)
  let n = min(READ_BYTES, item.len - offset)
  if n > 0: b.add pack7(item.to_open_array(offset, offset + n - 1))
  reply(CMD_DATA_OUT, sq, b)

proc remember*(self: var Receiver, o: RxOut, reply: seq[uint8], now: int64) =
  ## Keep a command's answer: sent again (its answer lost), it's answered
  ## again rather than done twice.
  if not o.remember or reply.len == 0: return
  self.answered[self.next_answer] = Answered(cmd: o.rcmd, seq: o.seq, check: o.check, at: now, reply: reply)
  self.next_answer = (self.next_answer + 1) mod REPEATS

proc handle*(self: var Receiver, msg: open_array[uint8], now: int64): RxOut =
  ## One complete SysEx message from the host. Messages that aren't ours are
  ## ignored (no reply); ours but garbled get NAK SE_CHECK, to be sent again.
  self.tick(now)
  var f: Frame
  case decode_frame(msg, f)
  of DC_NOT_OURS: return
  of DC_BAD:
    let sq = if msg.len > 5 and msg[5] < 0x80: msg[5] else: 0'u8
    return RxOut(reply: nak(sq, SE_CHECK))
  of DC_OK: discard
  let sq = f.seq
  let body = f.body
  let check = get_num(msg, msg.len - 1 - CHECK_LEN, CHECK_LEN)
  if f.cmd == CMD_BEGIN:                                # a new upload: no COMMIT before it is resent
    for a in self.answered.mitems:
      if a.cmd in [CMD_COMMIT, CMD_CLEAR]: a.reply = @[]
  if f.cmd notin [CMD_HELLO, CMD_READ, CMD_SETTINGS_READ, CMD_RIGS, CMD_CONTROLLERS, CMD_DATA, CMD_BEGIN, CMD_ABORT]:
    for a in self.answered.mitems:
      if a.reply.len == 0 or a.seq != sq: continue
      if a.check == check and now - a.at <= REPEAT_MS:
        return RxOut(reply: a.reply)                    # a resend: its answer again
      a.reply = @[]                                     # the seq is used again: a new request
    result.remember = true
    result.check = check
    result.rcmd = f.cmd
  result.seq = sq
  case f.cmd
  of CMD_HELLO:
    result.action = RA_INFO
    result.seq = sq
  of CMD_READ:
    if body.len < 4 or body[0] notin [TARGET_RULES, TARGET_CONFIG, TARGET_BOARD, TARGET_SAVED_RIG]:
      return RxOut(reply: nak(sq, SE_TARGET))
    if body[0] == TARGET_SAVED_RIG and body.len < 9: return RxOut(reply: nak(sq, SE_FRAME))
    result.action = RA_READ
    result.target = body[0]
    result.offset = int(get_num(body, 1, 3))
    if body[0] == TARGET_SAVED_RIG: result.rig = get_num(body, 4, 5)
    result.seq = sq
  of CMD_BEGIN:
    if body.len < 11: return RxOut(reply: nak(sq, SE_FRAME))
    let target = body[0]
    if target notin [TARGET_RULES, TARGET_CONFIG, TARGET_SAVED_RIG, TARGET_FIRMWARE] or
       self.max_len[target] == 0:
      return RxOut(reply: nak(sq, SE_TARGET))
    let length = int(get_num(body, 1, 5))
    if length <= 0 or length > self.max_len[target]:
      return RxOut(reply: nak(sq, SE_SIZE, self.max_len[target]))
    if self.busy and target in [TARGET_RULES, TARGET_CONFIG]:
      return RxOut(reply: nak(sq, SE_BUSY))             # (nothing's sent before it's taken)
    self.drop()
    self.active = true
    self.target = target
    self.length = length
    self.crc = get_num(body, 6, 5)
    self.last_ms = now
    self.received = 0
    self.pending_seq = sq
    if target in [TARGET_FIRMWARE, TARGET_SAVED_RIG]:
      result.action = RA_FW_BEGIN
      result.target = target
      result.length = length
      result.crc = self.crc
      if target == TARGET_SAVED_RIG and body.len >= 16: result.rig = get_num(body, 11, 5)
      if target == TARGET_FIRMWARE and body.len >= 28:   # (protocol 15)
        result.fw_slot_size = get_num(body, 11, 5)
        result.fw_deflated = (body[16] and 1) != 0
        result.fw_raw_len = get_num(body, 17, 5)
        result.fw_raw_crc = get_num(body, 22, 5)
        result.fw_segment = uint32(body[27]) * 1024
    else:
      self.data = new_string_of_cap(length)
      result.reply = ack(sq, 0)
  of CMD_DATA:
    if not self.active: return RxOut(reply: nak(sq, SE_NO_SESSION))
    if body.len < 3: return RxOut(reply: nak(sq, SE_FRAME))
    self.last_ms = now
    let offset = int(get_num(body, 0, 3))
    let chunk = unpack7(body.to_open_array(3, body.len - 1))
    if self.target in [TARGET_FIRMWARE, TARGET_SAVED_RIG]:
      if offset < self.received and offset + chunk.len <= self.received:
        return RxOut(reply: ack(sq, self.received))    # a resend: already written
      if offset != self.received:
        return RxOut(reply: nak(sq, SE_ORDER, self.received))
      if self.received + chunk.len > self.length:
        self.drop()
        return RxOut(reply: nak(sq, SE_SIZE, self.length))
      self.pending_seq = sq
      result.action = RA_FW_DATA
      result.target = self.target
      result.body = chunk
      return
    if offset < self.data.len and offset + chunk.len <= self.data.len:
      return RxOut(reply: ack(sq, self.data.len))      # a resend we already have
    if offset != self.data.len:
      return RxOut(reply: nak(sq, SE_ORDER, self.data.len))
    if self.data.len + chunk.len > self.length:
      self.drop()
      return RxOut(reply: nak(sq, SE_SIZE, self.length))
    for b in chunk: self.data.add char(b)
    result.reply = ack(sq, self.data.len)
  of CMD_COMMIT:
    if not self.active: return RxOut(reply: nak(sq, SE_NO_SESSION))
    if self.target in [TARGET_FIRMWARE, TARGET_SAVED_RIG]:
      if self.received != self.length:
        return RxOut(reply: nak(sq, SE_SHORT, self.received))
      self.pending_seq = sq
      result.action = RA_FW_COMMIT
      result.target = self.target
      return
    if self.data.len != self.length:
      return RxOut(reply: nak(sq, SE_SHORT, self.data.len))
    if crc32(self.data.to_open_array_byte(0, self.data.high)) != self.crc:
      self.drop()
      return RxOut(reply: nak(sq, SE_CRC))
    self.pending_seq = sq
    result.action = RA_COMMIT
    result.target = self.target
  of CMD_ABORT:
    self.drop()
    result.reply = ack(sq, 0)
  of CMD_CLEAR:
    if body.len < 1 or body[0] notin [TARGET_RULES, TARGET_CONFIG, TARGET_SAVED_RIG]:
      return RxOut(reply: nak(sq, SE_TARGET))
    if body[0] == TARGET_SAVED_RIG and body.len < 6: return RxOut(reply: nak(sq, SE_FRAME))
    self.pending_seq = sq
    result.action = RA_CLEAR
    result.target = body[0]
    if body[0] == TARGET_SAVED_RIG: result.rig = get_num(body, 1, 5)
  of CMD_REBOOT:
    result.reply = ack(sq, 0)
    result.action = RA_REBOOT
  of CMD_SUBSCRIBE, CMD_INPUT, CMD_MODE, CMD_SHOW, CMD_SETTINGS_READ, CMD_SETTINGS_WRITE,
     CMD_SEND_MIDI, CMD_MIRROR_TEST, CMD_MIRROR_SUB, CMD_PAGE, CMD_DO, CMD_RIGS, CMD_ROOM, CMD_CALIBRATE,
     CMD_CONTROLLERS:
    result.action = RA_CONNECT
    result.cmd = f.cmd
    result.seq = sq
    result.body = body
  else: discard

proc fw_reply*(self: var Receiver, o: RxOut, err: SysexError): seq[uint8] =
  ## After RA_FW_*: the reply, given how writing went. A failure ends the session.
  if err != SE_NONE:
    self.drop()
    return nak(self.pending_seq, err)
  case o.action
  of RA_FW_BEGIN: ack(self.pending_seq, 0)
  of RA_FW_DATA:
    self.received += o.body.len
    ack(self.pending_seq, self.received)
  of RA_FW_COMMIT:
    let n = if o.target == TARGET_SAVED_RIG: o.value else: self.received
    self.drop()
    ack(self.pending_seq, n)
  else: @[]

proc finish*(self: var Receiver, err: SysexError): seq[uint8] =
  ## After RA_COMMIT / RA_CLEAR: the reply, given how storing went.
  let n = max(self.data.len, self.taken)
  self.drop()
  if err == SE_NONE: ack(self.pending_seq, n) else: nak(self.pending_seq, err)

# --- the host side (tests, tools; the web editor has the same in JS) -------------

proc firmware_begin*(slot_size: uint32, deflated = false, raw: open_array[uint8] = [],
                     segment = 8192): seq[uint8] =
  ## BEGIN's body past target, length and CRC for a firmware (protocol 15):
  ## its slot size, whether it's deflated, the image's length and CRC, a segment's KB.
  result.put_num(slot_size, 5)
  result.add uint8(ord(deflated))
  result.put_num(uint32(raw.len), 5)
  result.put_num(crc32(raw), 5)
  result.add uint8(segment div 1024)

proc host_frames*(target: uint8, item: open_array[uint8], chunk = CHUNK_BYTES,
                  begin: seq[uint8] = @[]): seq[seq[uint8]] =
  ## The frames that upload `item`: BEGIN (then `begin`), DATA... (`chunk`
  ## bytes each), COMMIT (seq numbers 0..).
  var sq = 0'u8
  var b = @[target]
  b.put_num(uint32(item.len), 5)
  b.put_num(crc32(item), 5)
  b.add begin
  result.add encode(Frame(cmd: CMD_BEGIN, seq: sq, body: b))
  var off = 0
  while off < item.len:
    sq = (sq + 1) and 0x7F
    let n = min(chunk, item.len - off)
    var d: seq[uint8]
    d.put_num(uint32(off), 3)
    d.add pack7(item.to_open_array(off, off + n - 1))
    result.add encode(Frame(cmd: CMD_DATA, seq: sq, body: d))
    off += n
  sq = (sq + 1) and 0x7F
  result.add encode(Frame(cmd: CMD_COMMIT, seq: sq))

proc read_frame*(target: uint8, offset: int, sq = 0'u8, rig = 0'u32): seq[uint8] =
  ## READ: ask for `target` from `offset` (a saved rig: the one with serial `rig`).
  var b = @[target]
  b.put_num(uint32(offset), 3)
  if target == TARGET_SAVED_RIG: b.put_num(rig, 5)
  encode(Frame(cmd: CMD_READ, seq: sq, body: b))

type
  Info* = object
    ## INFO, decoded (host side).
    protocol*: int
    chunk*, window*: int       ## DATA's most bytes, and how many may be sent ahead (1 before protocol 7)
    rules_len*, config_len*: int
    rules_crc*, config_crc*: uint32
    unique_id*: seq[uint8]
    version*: array[3, int]
    program_format*: int
    mode*: uint8
    subscribed*, locked*, rig_edited*: bool
    rig_fingerprint*, rig_version*: uint32
    rig_id*, firmware*: string
    build_id*: uint32
    can_update*, trial*: bool
    slot*: uint8
    foreign*: bool
    layout*: uint8             ## 2: the second layout (bit 4); 1: the first, before protocol 11
    saved_rigs*: bool
    updater*: bool             ## (protocol 15) the updater runs
    boot_version*: int         ## (protocol 15; 1 before: the bootloader then)
    b_at*, b_size*, a_size*, floor*, rigs_lowest*: uint32

proc decode_info*(body: open_array[uint8]): Info =
  result.protocol = int(body[0])
  result.chunk = int(get_num(body, 1, 2))
  result.window = if result.protocol >= 7: max(1, int(body[INFO_WINDOW])) else: 1
  let rig_at = if result.protocol >= 15: INFO_RIG_ID elif result.protocol >= 7: INFO_FLASH else: INFO_WINDOW
  result.rules_len = int(get_num(body, 9, 3))
  result.rules_crc = get_num(body, 12, 5)
  result.config_len = int(get_num(body, 17, 3))
  result.config_crc = get_num(body, 20, 5)
  result.unique_id = unpack7(body.to_open_array(INFO_UNIQUE_ID, INFO_VERSION - 1))
  for k in 0 .. 2: result.version[k] = int(body[INFO_VERSION + k])
  result.program_format = int(body[INFO_FORMAT])
  result.mode = body[INFO_MODE]
  let fl = body[INFO_FLAGS]
  result.subscribed = (fl and 1) != 0
  result.locked = (fl and 2) != 0
  result.rig_edited = (fl and 4) != 0
  result.rig_fingerprint = get_num(body, INFO_RIG_FINGERPRINT, 5)
  result.rig_version = get_num(body, INFO_RIG_VERSION, 5)
  result.build_id = get_num(body, INFO_BUILD, 5)
  let ff = body[INFO_FIRMWARE]
  result.can_update = (ff and 1) != 0
  result.trial = (ff and 2) != 0
  result.slot = (ff shr 2) and 1
  result.foreign = (ff and 8) != 0
  result.layout = if (ff and 16) != 0: 2 elif result.can_update: 1 else: 0
  result.saved_rigs = (ff and 32) != 0
  result.updater = (ff and 64) != 0
  result.boot_version = 1
  if result.protocol >= 15:
    result.boot_version = int(body[INFO_FLASH])
    result.b_at = get_num(body, INFO_FLASH + 1, 5)
    result.b_size = get_num(body, INFO_FLASH + 6, 5)
    result.a_size = get_num(body, INFO_FLASH + 11, 5)
    result.floor = get_num(body, INFO_FLASH + 16, 5)
    result.rigs_lowest = get_num(body, INFO_FLASH + 21, 5)
  let n = int(body[rig_at])
  for k in 0 ..< n: result.rig_id.add char(body[rig_at + 1 + k])
  for k in rig_at + 1 + n ..< body.len: result.firmware.add char(body[k])

var host_seq = 0'u8           ## the host side's next seq: a new one for each request

proc next_seq*(): uint8 =
  result = host_seq
  host_seq = (host_seq + 1) and 0x7F

proc connect_frame*(cmd: uint8, body: seq[uint8] = @[], sq = -1): seq[uint8] =
  ## Any of the connect commands (SUBSCRIBE .. SETTINGS_WRITE), with the next
  ## seq unless one is given (the same one only to send it again).
  encode(Frame(cmd: cmd, seq: (if sq >= 0: uint8(sq and 0x7F) else: next_seq()), body: body))
