## The SysEx upload protocol (SYSEX.md): codec, assembler and receiver.
## Included from test_all.

import std/[unittest, random]
from std/json import nil
import ../src/icaptain/sysex/receiver
import ../src/icaptain/dfu/crc32
import ../src/icaptain/rules/compiler
import ../src/icaptain/[io_core, config_io, boards, presets]
import ../src/icaptain/hal/hal

const DemoTree = staticRead("../dsl/examples/demo-pedal.json")

proc demo_program(): seq[uint8] = compile(json.parseJson(DemoTree)).bytes

proc app_rules_reset(): bool =
  ## The host HAL's rules "flash" is a global: start each test without one.
  var h = Hal.init(STD10)
  h.rules_save([])

proc rx_for_test(): Receiver =
  result.max_len[TARGET_RULES] = 16 * 1024 - 12
  result.max_len[TARGET_CONFIG] = 16 * 1024 - 12
  result.firmware = "iCap'n test"

proc reply_frame(bytes: seq[uint8]): Frame =
  doAssert decode(bytes, result)

proc item(n: int, seed = 1): seq[uint8] =
  var r = initRand(seed)
  for _ in 0 ..< n: result.add uint8(r.rand(255))

suite "sysex codec":
  test "7-bit packing round-trips any bytes":
    for n in [0, 1, 6, 7, 8, 13, 14, 255, 256, 1000]:
      let d = item(n, n)
      let p = pack7(d)
      for b in p: check b < 0x80
      check unpack7(p) == d
      check p.len == n + (n + 6) div 7

  test "frames round-trip; foreign SysEx is ignored":
    let f = Frame(cmd: CMD_DATA, seq: 5, body: @[1'u8, 2, 3])
    var g: Frame
    check decode(encode(f), g)
    check g == f
    check not decode([0xF0'u8, 0x43, 0x10, 0x4C, 0, 0, 0xF7], g)   # someone else's

  test "the assembler finds messages among other traffic":
    var a: SysexAssembler
    var got: seq[seq[uint8]]
    let msg = encode(Frame(cmd: CMD_HELLO, seq: 1))
    var stream = @[0xB0'u8, 7, 100]          # a CC first
    stream.add msg[0 .. 3]
    stream.add 0xF8                          # clock in the middle: harmless
    stream.add msg[4 .. ^1]
    stream.add [0xF0'u8, 0x7D, 0x01, 0x90]   # cut off by a note-on: dropped
    stream.add [0x3C'u8, 0x40]
    for b in stream:
      if a.feed(b): got.add a.buf
    check got == @[msg]

suite "sysex receiver":
  test "HELLO answers with INFO":
    var rx = rx_for_test()
    let o = rx.handle(encode(Frame(cmd: CMD_HELLO, seq: 9)), 0)
    let f = reply_frame(o.reply)
    check f.cmd == CMD_INFO and f.seq == 9
    check f.body[0] == ProtocolVersion
    check get_num(f.body, 1, 2) == ChunkBytes

  test "a whole upload arrives intact and asks to be stored":
    var rx = rx_for_test()
    let data = item(2326)
    var last: RxOut
    for fr in host_frames(TARGET_RULES, data):
      last = rx.handle(fr, 0)
      if last.action == RA_NONE:
        check reply_frame(last.reply).cmd == CMD_ACK
    check last.action == RA_COMMIT and last.target == TARGET_RULES
    check rx.data == data
    let done = reply_frame(rx.finish(SE_NONE))
    check done.cmd == CMD_ACK and get_num(done.body, 1, 5) == uint32(data.len)
    check not rx.active

  test "a lost chunk is NAKed with the offset to resend from":
    var rx = rx_for_test()
    let frames = host_frames(TARGET_RULES, item(800))
    discard rx.handle(frames[0], 0)          # BEGIN
    discard rx.handle(frames[1], 0)          # bytes 0..255
    let o = rx.handle(frames[3], 0)          # skip 256..511
    let f = reply_frame(o.reply)
    check f.cmd == CMD_NAK and f.body[0] == uint8(ord(SE_ORDER))
    check get_num(f.body, 1, 5) == 256
    discard rx.handle(frames[2], 0)          # resend, then carry on
    discard rx.handle(frames[1], 0)          # a duplicate is just ACKed
    for k in 3 ..< frames.len - 1: discard rx.handle(frames[k], 0)
    check rx.handle(frames[^1], 0).action == RA_COMMIT

  test "a corrupted item fails its CRC and stores nothing":
    var rx = rx_for_test()
    var frames = host_frames(TARGET_RULES, item(300))
    frames[1][12] = frames[1][12] xor 1      # flip a bit in the first chunk
    var last: RxOut
    for fr in frames: last = rx.handle(fr, 0)
    check last.action == RA_NONE
    let f = reply_frame(last.reply)
    check f.cmd == CMD_NAK and f.body[0] == uint8(ord(SE_CRC))
    check not rx.active

  test "oversize, unknown targets, early COMMIT and idle sessions":
    var rx = rx_for_test()
    var b = @[TARGET_RULES]
    b.put_num(100_000, 5); b.put_num(0, 5)
    var f = reply_frame(rx.handle(encode(Frame(cmd: CMD_BEGIN, body: b)), 0).reply)
    check f.cmd == CMD_NAK and f.body[0] == uint8(ord(SE_SIZE))
    b[0] = 9
    f = reply_frame(rx.handle(encode(Frame(cmd: CMD_BEGIN, body: b)), 0).reply)
    check f.body[0] == uint8(ord(SE_TARGET))
    let frames = host_frames(TARGET_CONFIG, item(600))
    discard rx.handle(frames[0], 0)
    discard rx.handle(frames[1], 0)
    f = reply_frame(rx.handle(frames[^1], 0).reply)
    check f.cmd == CMD_NAK and f.body[0] == uint8(ord(SE_SHORT))
    rx.tick(SessionTimeoutMs + 1)
    check not rx.active
    f = reply_frame(rx.handle(frames[2], SessionTimeoutMs + 2).reply)
    check f.body[0] == uint8(ord(SE_NO_SESSION))

  test "frames fit the device's limit":
    for fr in host_frames(TARGET_RULES, item(5000)):
      check fr.len <= MaxFrame
    check crc32(item(10)) == crc32(item(10))

suite "sysex uploads on core0 (host HAL)":
  proc replies(app: var IoApp): seq[Frame] =
    for m in app.hal.midi_out:
      var f: Frame
      if decode(m, f): result.add f
    app.hal.midi_out = @[]

  proc send_all(app: var IoApp, frames: seq[seq[uint8]]) =
    for fr in frames:
      app.hal.sysex_in_queue.add HalSysex(bytes: fr, port: PORT_USB)
      discard app.tick()

  test "a rules program uploads, runs, and can be removed":
    discard app_rules_reset()
    var app = IoApp.init(STD10, default_config())
    check not app.rules_on
    let prog = demo_program()
    app.send_all(host_frames(TARGET_RULES, prog))
    let r = app.replies()
    check r.len == 2 + (prog.len + ChunkBytes - 1) div ChunkBytes
    for f in r: check f.cmd == CMD_ACK
    check app.rules_on
    # it answers HELLO with what's stored
    app.send_all(@[encode(Frame(cmd: CMD_HELLO))])
    let info = app.replies()[0]
    check get_num(info.body, 9, 3) == uint32(prog.len)
    check get_num(info.body, 12, 5) == crc32(prog)
    app.send_all(@[encode(Frame(cmd: CMD_CLEAR, body: @[TARGET_RULES]))])
    check app.replies()[0].cmd == CMD_ACK
    check not app.rules_on

  test "a program that fails verification is refused; the old one stays":
    discard app_rules_reset()
    var app = IoApp.init(STD10, default_config())
    app.send_all(host_frames(TARGET_RULES, demo_program()))
    check app.rules_on
    discard app.replies()
    var bad = demo_program()
    bad[0] = 0                               # wrong magic
    app.send_all(host_frames(TARGET_RULES, bad))
    let r = app.replies()
    check r[^1].cmd == CMD_NAK and r[^1].body[0] == uint8(ord(SE_INVALID))
    check app.rules_on

  test "a config upload is checked, stored, and REBOOT restarts":
    discard app_rules_reset()
    var app = IoApp.init(STD10, default_config())
    var cfg = default_config()
    cfg.system.brightness = 42
    let blob = config_blob(cfg)
    var bytes: seq[uint8]
    for c in blob: bytes.add uint8(ord(c))
    app.send_all(host_frames(TARGET_CONFIG, bytes))
    check app.replies()[^1].cmd == CMD_ACK
    var back = default_config()
    load_config_blob(app.hal.flash_load(), back)
    check back.system.brightness == 42
    app.send_all(host_frames(TARGET_CONFIG, @[0x30'u8, 0x30, 0x30, 0x31, 0x7B]))
    check app.replies()[^1].body[0] == uint8(ord(SE_INVALID))
    app.send_all(@[encode(Frame(cmd: CMD_REBOOT))])
    check app.hal.rebooted
