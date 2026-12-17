## MIDI over Bluetooth LE (the MMA/Apple "BLE-MIDI" packet format): the
## wireless port of the ESP32-S3 boards (`RK_BLE_MIDI`, ESP32-S3.md). Pure
## byte work, so it runs (and is tested) on the host; the radio itself is C
## (`esp32/main/icap_esp_ble.c`), which only moves whole packets.
##
## A packet is one GATT write or notification on the MIDI I/O characteristic:
##
##   header (1 0 t12..t7) | timestamp (1 t6..t0) | MIDI message | timestamp | ...
##
## A 13-bit millisecond timestamp: its high six bits in the header, its low
## seven before each message. A message never spans packets, except SysEx:
## a long one goes on in the next packets as header + data bytes, and its F7
## has a timestamp before it. A data byte straight after a message is running
## status (no timestamp).
##
## Incoming, the timestamps are dropped and what's left is plain MIDI bytes,
## which the HAL feeds to the same parsers as USB's (the MIDI parser and the
## SysEx assembler). Outgoing, whole messages (or a SysEx frame) are packed
## into packets no bigger than the link allows (its ATT MTU less 3).

type
  BleMidiTx* = object
    ## Outgoing: messages packed into packets. `add` as they're sent, then
    ## `flush` at the end of the pass, then take `packets` to notify.
    payload*: int              ## the most bytes a packet may have (ATT MTU - 3)
    cur: seq[uint8]            ## the packet being filled
    packets*: seq[seq[uint8]]  ## full packets, waiting to go

const
  BLE_MIDI_MIN_PAYLOAD* = 20   ## the default ATT MTU (23) less 3
  BLE_MIDI_MAX_PAYLOAD* = 512  ## the most a characteristic value may be

proc header_byte(t: uint32): uint8 = 0x80'u8 or uint8((t shr 7) and 0x3F)
proc ts_byte(t: uint32): uint8 = 0x80'u8 or uint8(t and 0x7F)

proc init*(_: typedesc[BleMidiTx], payload = BLE_MIDI_MIN_PAYLOAD): BleMidiTx =
  result.payload = clamp(payload, BLE_MIDI_MIN_PAYLOAD, BLE_MIDI_MAX_PAYLOAD)

proc set_payload*(tx: var BleMidiTx, payload: int) =
  ## The link's MTU changed (after its exchange). Packets already made keep
  ## their size.
  tx.payload = clamp(payload, BLE_MIDI_MIN_PAYLOAD, BLE_MIDI_MAX_PAYLOAD)

proc flush*(tx: var BleMidiTx) =
  ## Close the packet being filled (if it has a message in it).
  if tx.cur.len > 1: tx.packets.add move(tx.cur)
  tx.cur = @[]

proc room(tx: BleMidiTx): int = tx.payload - tx.cur.len

proc start(tx: var BleMidiTx, t: uint32) =
  if tx.cur.len == 0: tx.cur.add header_byte(t)

proc put_message(tx: var BleMidiTx, msg: open_array[uint8], t: uint32) =
  ## One whole non-SysEx message (status first): timestamp + message, in this
  ## packet if it fits, else the next.
  if msg.len == 0: return
  if tx.cur.len > 0 and tx.room < 1 + msg.len: tx.flush()
  tx.start(t)
  tx.cur.add ts_byte(t)
  for b in msg: tx.cur.add b

proc put_sysex(tx: var BleMidiTx, msg: open_array[uint8], t: uint32) =
  ## A SysEx message F0 .. F7: spread over as many packets as it takes.
  ## `msg` ends in F7 (an unterminated one is sent without it).
  let ended = msg.len > 1 and msg[^1] == 0xF7
  let body_end = if ended: msg.len - 1 else: msg.len   # F0 and the data bytes
  # Its start needs a timestamp and the F0, at least, in this packet.
  if tx.cur.len > 0 and tx.room < 2 + min(body_end - 1, 1): tx.flush()
  tx.start(t)
  tx.cur.add ts_byte(t)
  var i = 0
  while i < body_end:
    if tx.room < 1:
      tx.flush()
      tx.start(t)                 # a continuation: header, then data straight on
    tx.cur.add msg[i]
    inc i
  if ended:
    if tx.room < 2:
      tx.flush()
      tx.start(t)
    tx.cur.add ts_byte(t)
    tx.cur.add 0xF7'u8

proc data_len(status: uint8): int =
  ## Data bytes after a status byte (not SysEx's).
  if status < 0xF0:
    (if (status and 0xE0'u8) == 0xC0'u8: 1 else: 2)   # C0/D0 one, the rest two
  else:
    case status
    of 0xF1, 0xF3: 1
    of 0xF2: 2
    else: 0

proc add*(tx: var BleMidiTx, bytes: open_array[uint8], now_ms: uint32) =
  ## MIDI bytes to send: whole messages, each with its status byte (as the
  ## firmware sends them), SysEx frames whole.
  let t = now_ms and 0x1FFF'u32
  var i = 0
  while i < bytes.len:
    let s = bytes[i]
    if (s and 0x80'u8) == 0:          # a stray data byte: nothing to attach it to
      inc i
      continue
    if s == 0xF0:
      var j = i + 1
      while j < bytes.len and bytes[j] != 0xF7 and (bytes[j] and 0x80'u8) == 0: inc j
      let last = (if j < bytes.len and bytes[j] == 0xF7: j else: j - 1)
      tx.put_sysex(bytes.to_open_array(i, last), t)
      i = last + 1
      continue
    let n = min(data_len(s), bytes.len - i - 1)
    tx.put_message(bytes.to_open_array(i, i + n), t)
    i += 1 + n

proc pending*(tx: BleMidiTx): bool = tx.packets.len > 0 or tx.cur.len > 1

type
  BleMidiRx* = object
    ## Incoming: packets back to plain MIDI bytes.
    in_sysex: bool               ## a SysEx goes on into the next packet

proc decode*(rx: var BleMidiRx, packet: open_array[uint8], output: var seq[uint8]) =
  ## Append the MIDI bytes in one packet to `output`. A byte with its top bit
  ## set is a timestamp, unless it follows one (then it's a status byte); data
  ## bytes pass as they are (running status is the MIDI parser's).
  if packet.len < 2 or (packet[0] and 0xC0'u8) != 0x80'u8: return   # not a BLE-MIDI header
  var after_ts = false
  for k in 1 ..< packet.len:
    let b = packet[k]
    if (b and 0x80'u8) != 0:
      if after_ts:
        output.add b                   # a status byte
        after_ts = false
        if b == 0xF0: rx.in_sysex = true
        elif b < 0xF8: rx.in_sysex = false   # F7, or any other message: it's over
      else:
        after_ts = true                # a timestamp (dropped)
    else:
      output.add b                     # data: a message's, running status, or SysEx's
      after_ts = false
