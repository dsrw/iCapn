## The ESP32-S3 port's host-testable parts (ESP32-S3.md): its boards and the
## BLE-MIDI packets. Included by test_all.nim.

import std/[unittest, strutils]
import ../src/icaptain/ble_midi
import ../src/icaptain/[boards, board_io]
import ../src/icaptain/models/board
import ../src/icaptain/sysex/[receiver, codec]

proc unpack(packets: seq[seq[uint8]]): seq[uint8] =
  var rx: BleMidiRx
  for p in packets: rx.decode(p, result)

proc frame(n: int): seq[uint8] =
  ## A SysEx frame of n bytes, F0 .. F7.
  result = @[0xF0'u8]
  for i in 0 ..< n - 2: result.add uint8(i mod 128)
  result.add 0xF7

suite "BLE MIDI packets":
  test "one message: header, timestamp, the message":
    var tx = BleMidiTx.init()
    tx.add([0xB0'u8, 7, 100], 0x1234)
    tx.flush()
    check tx.packets.len == 1
    let p = tx.packets[0]
    check p == @[0x80'u8 or uint8((0x1234 shr 7) and 0x3F), 0x80'u8 or (0x34'u8 and 0x7F), 0xB0, 7, 100]
    check unpack(tx.packets) == @[0xB0'u8, 7, 100]

  test "messages in a pass share a packet, each with its timestamp":
    var tx = BleMidiTx.init()
    tx.add([0xC0'u8, 5], 10)
    tx.add([0x90'u8, 60, 100, 0x80, 60, 0], 10)
    tx.flush()
    check tx.packets.len == 1
    check tx.packets[0].len == 1 + 3 + 4 + 4
    check unpack(tx.packets) == @[0xC0'u8, 5, 0x90, 60, 100, 0x80, 60, 0]

  test "a message never spans packets":
    var tx = BleMidiTx.init()                       # 20 bytes a packet
    for i in 0 ..< 10: tx.add([0xB0'u8, uint8(i), 1], 0)
    tx.flush()
    for p in tx.packets:
      check p.len <= 20
      check (p.len - 1) mod 4 == 0                   # whole timestamp + message groups
    check unpack(tx.packets).len == 30

  test "a long SysEx goes on in the next packets, its F7 after a timestamp":
    for payload in [20, 23, 100, 182, 244, 512]:
      for n in [2, 3, 17, 18, 19, 20, 21, 300, 1200]:
        var tx = BleMidiTx.init(payload)
        tx.add([0x90'u8, 1, 2], 5)                   # something before it
        tx.add(frame(n), 5)
        tx.add([0x80'u8, 1, 0], 5)                   # ...and after
        tx.flush()
        for p in tx.packets: check p.len <= payload
        check unpack(tx.packets) == @[0x90'u8, 1, 2] & frame(n) & @[0x80'u8, 1, 0]

  test "the payload follows the MTU, within limits":
    var tx = BleMidiTx.init()
    check tx.payload == BLE_MIDI_MIN_PAYLOAD
    tx.set_payload(247 - 3)
    check tx.payload == 244
    tx.set_payload(5)
    check tx.payload == BLE_MIDI_MIN_PAYLOAD
    tx.set_payload(5000)
    check tx.payload == BLE_MIDI_MAX_PAYLOAD

  test "incoming: running status, real time inside SysEx, continuation packets":
    var rx: BleMidiRx
    var out1: seq[uint8]
    # A note on, then running status with its own timestamp, then without one.
    rx.decode([0x80'u8, 0x81, 0x90, 60, 100, 0x82, 61, 100, 62, 100], out1)
    check out1 == @[0x90'u8, 60, 100, 61, 100, 62, 100]
    var out2: seq[uint8]
    rx.decode([0x80'u8, 0x80, 0xF0, 1, 2, 3], out2)      # SysEx starts
    rx.decode([0x80'u8, 4, 5, 0x81, 0xF8, 6], out2)       # continues, a clock inside
    rx.decode([0x80'u8, 7, 0x82, 0xF7], out2)             # ...and ends
    check out2 == @[0xF0'u8, 1, 2, 3, 4, 5, 0xF8, 6, 7, 0xF7]

  test "not a BLE-MIDI packet: nothing":
    var rx: BleMidiRx
    var o: seq[uint8]
    rx.decode([0x00'u8, 0x80, 0x90, 1, 2], o)
    rx.decode([0x80'u8], o)
    check o.len == 0

suite "the ESP32-S3 boards":
  test "their pins stay off the strapping, USB, console and PSRAM pins":
    const RESERVED = [0, 3, 45, 46, 19, 20, 43, 44, 26, 27, 28, 29, 30, 31, 32, 33, 34, 35, 36, 37, 48]
    for b in [S3_DEVKITC, S3_SUPERMINI]:
      var used: seq[int]
      for p in b.switches: used.add p
      used.add b.leds.pin
      for p in b.expression: used.add p
      if b.encoder.present: used.add [b.encoder.a, b.encoder.b, b.encoder.push]
      for p in used:
        check p notin RESERVED
        check p >= 0 and p <= 48
      for i, p in used:
        check p notin used[i + 1 .. ^1]              # no pin twice
      for p in b.expression: check p in 1 .. 10      # ADC1 (ADC2 is the radio's)

  test "the SuperMini's are on its header":
    for p in S3_SUPERMINI.switches & @[S3_SUPERMINI.leds.pin]:
      check p in 1 .. 13

  test "they're headless, with BLE MIDI as the wireless port":
    for b in [S3_DEVKITC, S3_SUPERMINI]:
      check b.is_headless
      check b.radio.present and b.radio.kind == RK_BLE_MIDI
      check b.leds.order.len == b.switch_count
      var all: seq[int]
      for r in b.switch_rows: all.add r
      check all.len == b.switch_count
      let j = board_to_json(b)
      check "\"radio\":true" in j and "\"radio_kind\":\"ble\"" in j
      check "BLE MIDI" in probe_report(b)
    check STD10.radio.kind == RK_LC12S
    check "radio_kind" notin board_to_json(STD10)

  test "found by key and by name":
    check board_by_key("s3_devkitc") == S3_DEVKITC
    check board_by_key("s3_supermini") == S3_SUPERMINI
    check board_by_key(S3_SUPERMINI.name) == S3_SUPERMINI
    check board_by_key("std10") == STD10 and board_by_key("nonesuch") == STD10
    check DEFAULT_BOARD == STD10                    # (the host build's)

suite "INFO from another chip's firmware":
  test "the firmware flags' bit 3 says so; the rest is as ever":
    var r: Receiver
    for foreign in [false, true]:
      let f = block:
        var fr: Frame
        check decode(r.info(9, InfoExtra(foreign: foreign, can_update: not foreign,
                                         build_id: 0x1234abcd'u32, window: 1)), fr)
        fr
      let i = decode_info(f.body)
      check i.foreign == foreign and i.can_update == not foreign
      check i.build_id == 0x1234abcd'u32 and i.window == 1
