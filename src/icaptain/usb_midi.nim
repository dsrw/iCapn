## USB-MIDI 1.0 event packets (4 bytes: cable and Code Index Number, then up to
## 3 MIDI bytes), for the pedal's two USB ports: cable 0 the main one, cable 1
## "iCap'n Controllers" (csource/usb_descriptors.c, CONTROLLERS.md). TinyUSB's
## stream calls take no cable on the way in and keep one message in progress
## for every cable on the way out, so the HALs read packets and split them by
## cable (`packet_bytes`), and write the Controllers port's as packets of their
## own (`packets`). Plain code: the host tests run it.

type UsbPacket* = array[4, uint8]

const CIN_LEN: array[16, int8] = [0'i8, 0, 2, 3, 3, 1, 2, 3, 3, 3, 3, 3, 2, 2, 3, 1]
  ## The MIDI bytes a packet of each Code Index Number carries (0, 1: reserved, none).

proc packet_cable*(p: UsbPacket): int = int(p[0] shr 4)

proc packet_bytes*(p: UsbPacket, into: var open_array[uint8], at: int): int =
  ## Packet `p`'s MIDI bytes into `into` from `at` (room for 3 there); how many.
  result = CIN_LEN[p[0] and 0x0F]
  for k in 0 ..< result: into[at + k] = p[1 + k]

proc message_len(status: uint8): int =
  ## A message's length by its status (a channel or system common message).
  case status shr 4
  of 0x8, 0x9, 0xA, 0xB, 0xE: 3
  of 0xC, 0xD: 2
  else:
    case status
    of 0xF1, 0xF3: 2
    of 0xF2: 3
    else: 1

proc packets*(cable: int, bytes: open_array[uint8]): seq[UsbPacket] =
  ## Whole messages (status bytes, running status too, SysEx, real-time) as
  ## packets on `cable`. A SysEx cut short by another status goes as far as it
  ## got; a stray data byte with no status before it is dropped.
  let c = uint8((cable and 0x0F) shl 4)
  var status = 0'u8                  # the running status (a channel message's)
  var i = 0
  while i < bytes.len:
    let b = bytes[i]
    if b >= 0xF8:                    # real-time: a packet of its own, anywhere
      result.add [c or 0x0F, b, 0, 0]
      inc i
    elif b == 0xF0:                  # SysEx: three bytes a packet, the last 1..3 with its end
      var part: array[3, uint8]
      var n = 0
      var ended = false
      while i < bytes.len:
        let x = bytes[i]
        if x >= 0xF8:
          result.add [c or 0x0F, x, 0, 0]
          inc i
          continue
        if n > 0 and x >= 0x80 and x != 0xF7: break   # (another status: cut short)
        part[n] = x
        inc n
        inc i
        if x == 0xF7:
          result.add [c or uint8(4 + n), part[0], (if n > 1: part[1] else: 0), (if n > 2: part[2] else: 0)]
          ended = true
          break
        if n == 3:
          result.add [c or 0x04, part[0], part[1], part[2]]
          n = 0
      if not ended and n > 0:        # (cut short: what it had, a byte a packet)
        for k in 0 ..< n: result.add [c or 0x0F, part[k], 0, 0]
      status = 0
    elif b == 0xF7:                  # (an end with no start)
      inc i
    else:
      var st = b
      var first = i + 1
      if b < 0x80:                   # a data byte: running status
        if status == 0:
          inc i
          continue
        st = status
        first = i
      elif b < 0xF0: status = b
      else: status = 0               # (system common cancels running status)
      let n = message_len(st)
      var p: UsbPacket = [c, st, 0, 0]
      var k = 1
      while k < n and first + k - 1 < bytes.len and bytes[first + k - 1] < 0x80:
        p[1 + k] = bytes[first + k - 1]
        inc k
      i = first + k - 1
      if k < n: continue             # (cut short)
      let cin = if st >= 0xF0: (if n == 1: 0x05'u8 elif n == 2: 0x02'u8 else: 0x03'u8) else: st shr 4
      p[0] = c or cin
      result.add p
