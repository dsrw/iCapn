## The device's side of the SysEx protocol (SYSEX.md): one upload session at
## a time, in RAM until COMMIT. Pure: it never touches flash. On COMMIT,
## CLEAR or REBOOT it tells the caller, which validates and stores, then calls
## `finish` for the reply.

import ./codec
import ../dfu/crc32

export codec

const SessionTimeoutMs* = 10_000  ## an upload idle this long is dropped

type
  RxAction* = enum
    RA_NONE      ## just send `reply` (if any)
    RA_COMMIT    ## `data()` holds the whole item for `target`: store it, then finish()
    RA_CLEAR     ## remove the stored item for `target`, then finish()
    RA_REBOOT    ## send `reply`, then restart
    RA_INFO      ## answer with info(), given the config's length and CRC
    RA_READ      ## answer with read_reply(), given `target`'s bytes

  RxOut* = object
    reply*: seq[uint8]
    action*: RxAction
    target*: uint8
    offset*: int               ## RA_READ: where from
    seq*: uint8                ## RA_INFO / RA_READ: the request's seq

  Receiver* = object
    max_len*: array[3, int]    ## per target (index 1 rules, 2 config); 0 = none
    firmware*: string          ## for INFO
    stored_len*: int           ## the stored rules program, for INFO
    stored_crc*: uint32
    active: bool
    target: uint8
    length: int
    crc: uint32
    data: seq[uint8]
    last_ms: int64
    pending_seq: uint8         ## seq of the COMMIT/CLEAR awaiting finish

proc reply(cmd, sq: uint8, body: seq[uint8]): seq[uint8] =
  encode(Frame(cmd: cmd, seq: sq, body: body))

proc ack(sq: uint8, value: int): seq[uint8] =
  var b = @[0'u8]
  b.put_num(uint32(value), 5)
  reply(CMD_ACK, sq, b)

proc nak(sq: uint8, err: SysexError, value = 0): seq[uint8] =
  var b = @[uint8(ord(err))]
  b.put_num(uint32(value), 5)
  reply(CMD_NAK, sq, b)

proc data*(self: Receiver): lent seq[uint8] = self.data
proc active*(self: Receiver): bool = self.active

proc drop(self: var Receiver) =
  self.active = false
  self.data = @[]              # give the RAM back

proc tick*(self: var Receiver, now: int64) =
  if self.active and now - self.last_ms > SessionTimeoutMs: self.drop()

proc info*(self: Receiver, sq: uint8, config_len: int, config_crc: uint32): seq[uint8] =
  ## INFO: what the pedal holds. The config is passed in: it's the live one,
  ## which the caller serializes.
  var b: seq[uint8]
  b.add ProtocolVersion
  b.put_num(ChunkBytes, 2)
  b.put_num(uint32(self.max_len[TARGET_RULES]), 3)
  b.put_num(uint32(self.max_len[TARGET_CONFIG]), 3)
  b.put_num(uint32(self.stored_len), 3)
  b.put_num(self.stored_crc, 5)
  b.put_num(uint32(config_len), 3)
  b.put_num(config_crc, 5)
  for c in self.firmware: b.add(uint8(ord(c)) and 0x7F)
  reply(CMD_INFO, sq, b)

proc read_reply*(sq: uint8, item: openArray[uint8], offset: int): seq[uint8] =
  ## DATA_OUT: up to ChunkBytes of `item` from `offset` (none at the end).
  if offset < 0 or offset > item.len: return nak(sq, SE_SIZE, item.len)
  var b: seq[uint8]
  b.put_num(uint32(offset), 3)
  b.put_num(uint32(item.len), 3)
  let n = min(ChunkBytes, item.len - offset)
  if n > 0: b.add pack7(item.to_open_array(offset, offset + n - 1))
  reply(CMD_DATA_OUT, sq, b)

proc handle*(self: var Receiver, msg: openArray[uint8], now: int64): RxOut =
  ## One complete SysEx message from the host. Messages that aren't ours are
  ## ignored (no reply).
  self.tick(now)
  var f: Frame
  if not decode(msg, f): return
  let sq = f.seq
  let body = f.body
  case f.cmd
  of CMD_HELLO:
    result.action = RA_INFO
    result.seq = sq
  of CMD_READ:
    if body.len < 4 or body[0] notin [TARGET_RULES, TARGET_CONFIG]:
      return RxOut(reply: nak(sq, SE_TARGET))
    result.action = RA_READ
    result.target = body[0]
    result.offset = int(get_num(body, 1, 3))
    result.seq = sq
  of CMD_BEGIN:
    if body.len < 11: return RxOut(reply: nak(sq, SE_FRAME))
    let target = body[0]
    if target notin [TARGET_RULES, TARGET_CONFIG] or self.max_len[target] == 0:
      return RxOut(reply: nak(sq, SE_TARGET))
    let length = int(get_num(body, 1, 5))
    if length <= 0 or length > self.max_len[target]:
      return RxOut(reply: nak(sq, SE_SIZE, self.max_len[target]))
    self.active = true
    self.target = target
    self.length = length
    self.crc = get_num(body, 6, 5)
    self.data = new_seq_of_cap[uint8](length)
    self.last_ms = now
    result.reply = ack(sq, 0)
  of CMD_DATA:
    if not self.active: return RxOut(reply: nak(sq, SE_NO_SESSION))
    if body.len < 3: return RxOut(reply: nak(sq, SE_FRAME))
    self.last_ms = now
    let offset = int(get_num(body, 0, 3))
    let chunk = unpack7(body.to_open_array(3, body.len - 1))
    if offset < self.data.len and offset + chunk.len <= self.data.len:
      return RxOut(reply: ack(sq, self.data.len))      # a resend we already have
    if offset != self.data.len:
      return RxOut(reply: nak(sq, SE_ORDER, self.data.len))
    if self.data.len + chunk.len > self.length:
      self.drop()
      return RxOut(reply: nak(sq, SE_SIZE, self.length))
    self.data.add chunk
    result.reply = ack(sq, self.data.len)
  of CMD_COMMIT:
    if not self.active: return RxOut(reply: nak(sq, SE_NO_SESSION))
    if self.data.len != self.length:
      return RxOut(reply: nak(sq, SE_SHORT, self.data.len))
    if crc32(self.data) != self.crc:
      self.drop()
      return RxOut(reply: nak(sq, SE_CRC))
    self.pending_seq = sq
    result.action = RA_COMMIT
    result.target = self.target
  of CMD_ABORT:
    self.drop()
    result.reply = ack(sq, 0)
  of CMD_CLEAR:
    if body.len < 1 or body[0] notin [TARGET_RULES, TARGET_CONFIG]:
      return RxOut(reply: nak(sq, SE_TARGET))
    self.pending_seq = sq
    result.action = RA_CLEAR
    result.target = body[0]
  of CMD_REBOOT:
    result.reply = ack(sq, 0)
    result.action = RA_REBOOT
  else: discard

proc finish*(self: var Receiver, err: SysexError): seq[uint8] =
  ## After RA_COMMIT / RA_CLEAR: the reply, given how storing went.
  let n = self.data.len
  self.drop()
  if err == SE_NONE: ack(self.pending_seq, n) else: nak(self.pending_seq, err)

# --- the host side (tests, tools; the web editor has the same in JS) -------------

proc host_frames*(target: uint8, item: openArray[uint8]): seq[seq[uint8]] =
  ## The frames that upload `item`: BEGIN, DATA..., COMMIT (seq numbers 0..).
  var sq = 0'u8
  var b = @[target]
  b.put_num(uint32(item.len), 5)
  b.put_num(crc32(item), 5)
  result.add encode(Frame(cmd: CMD_BEGIN, seq: sq, body: b))
  var off = 0
  while off < item.len:
    sq = (sq + 1) and 0x7F
    let n = min(ChunkBytes, item.len - off)
    var d: seq[uint8]
    d.put_num(uint32(off), 3)
    d.add pack7(item.to_open_array(off, off + n - 1))
    result.add encode(Frame(cmd: CMD_DATA, seq: sq, body: d))
    off += n
  sq = (sq + 1) and 0x7F
  result.add encode(Frame(cmd: CMD_COMMIT, seq: sq))

proc read_frame*(target: uint8, offset: int, sq = 0'u8): seq[uint8] =
  ## READ: ask for `target` from `offset`.
  var b = @[target]
  b.put_num(uint32(offset), 3)
  encode(Frame(cmd: CMD_READ, seq: sq, body: b))
