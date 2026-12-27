## The SysEx upload protocol (SYSEX.md): codec, assembler and receiver.
## Included from test_all.

import std/[unittest, random]
from std/json import JsonNode, `%*`, `%`, `[]`, `[]=`, `$`, copy
from std/json as std_json import nil
import ../src/icaptain/sysex/receiver
import ../src/icaptain/dfu/crc32
import ../src/icaptain/rules/[compiler, document]
from ../src/icaptain/rules/runtime import value, str, state_id, count, H_STATES, page
import ../src/icaptain/[io_core, config_json, board_io, boards, factory, xcore]
import ../src/icaptain/hal/hal

const DEMO_TREE = static_read("../dsl/examples/demo-pedal.json")

proc demo_program(): seq[uint8] = compile(lower(std_json.parse_json(DEMO_TREE))).bytes

proc to_bytes(s: string): seq[uint8] =
  for c in s: result.add uint8(ord(c))

proc demo_upload(): tuple[program, config: seq[uint8]] =
  ## The demo pedal as the advanced editor would send it: its program, and a
  ## config whose switches are advanced and which holds its source.
  let base = default_config()
  let sp = document.split(std_json.parse_json(DEMO_TREE), std_json.parse_json(controls_to_json(base)))
  (sp.program, build_blob(system_to_json(base.system), sp.controls,
                          palette_to_json(base.palette), sp.source).to_bytes)

proc app_rules_reset(): bool =
  ## The host HAL's rules "flash" is a global: start each test without one.
  var h = Hal.init(STD10)
  h.rules_save([])

proc rx_for_test(): Receiver =
  result.max_len[TARGET_RULES] = 16 * 1024 - 12
  result.max_len[TARGET_CONFIG] = 16 * 1024 - 12
  result.firmware = "iCap'n test"

proc reply_frame(bytes: seq[uint8]): Frame =
  do_assert decode(bytes, result)

proc item(n: int, seed = 1): seq[uint8] =
  var r = init_rand(seed)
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
      if a.feed(b): got.add a.message
    check got == @[msg]

suite "sysex receiver":
  test "INFO's config CRC: the one the blob ends with (protocol 16), not CRC-32's residue":
    for c in [default_config(), factory_rig()]:
      let blob = config_blob(c)
      let (n, crc) = blob_size_crc(c)
      var stored = 0'u32
      for k in 0 .. 3: stored = stored or (uint32(ord(blob[blob.len - 4 + k])) shl (8 * k))
      check n == blob.len and crc == stored and crc != 0x2144DF1C'u32
      check crc == crc32(blob.to_bytes[0 ..< blob.len - 4])

  test "HELLO answers with INFO":
    var rx = rx_for_test()
    let o = rx.handle(encode(Frame(cmd: CMD_HELLO, seq: 9)), 0)
    check o.action == RA_INFO
    let x = InfoExtra(config_len: 1234, config_crc: 0xDEADBEEF'u32,
                      unique_id: [0xE6'u8, 0x61, 0x38, 0x50, 0x83, 0x2F, 0x1A, 0xFF],
                      version: [1'u8, 2, 3], program_format: 7, mode: MODE_EDITING,
                      subscribed: true, rig_edited: true, rig_fingerprint: 0x89ABCDEF'u32,
                      rig_version: 0x01234567'u32, rig_id: "rig-k3x9",
                      build_id: 0xC0FFEE42'u32, can_update: true, slot: 1, window: 4,
                      boot_version: 2, b_at: 0xC0000, b_size: 0xB0000, a_size: 0xB0000,
                      floor: 0x170000, rigs_lowest: 0x1F0000)
    let f = reply_frame(rx.info(o.seq, x))
    check f.cmd == CMD_INFO and f.seq == 9
    check f.body[0] == PROTOCOL_VERSION
    check get_num(f.body, 1, 2) == CHUNK_BYTES
    check get_num(f.body, 17, 3) == 1234
    check get_num(f.body, 20, 5) == 0xDEADBEEF'u32
    let i = decode_info(f.body)
    check i.config_len == 1234 and i.config_crc == 0xDEADBEEF'u32
    check i.unique_id == @(x.unique_id)
    check i.version == [1, 2, 3] and i.program_format == 7
    check i.mode == MODE_EDITING and i.subscribed and not i.locked and i.rig_edited
    check i.rig_fingerprint == 0x89ABCDEF'u32 and i.rig_version == 0x01234567'u32
    check i.rig_id == "rig-k3x9" and i.firmware == "iCap'n test"
    check i.build_id == 0xC0FFEE42'u32 and i.can_update and not i.trial and i.slot == 1
    check i.chunk == CHUNK_BYTES and i.window == 4
    check i.boot_version == 2 and i.b_at == 0xC0000 and i.b_size == 0xB0000 and i.a_size == 0xB0000
    check i.floor == 0x170000 and i.rigs_lowest == 0x1F0000 and not i.updater
    # A pedal on protocol 6 (no window: the rig's id at 57) still reads right:
    # one frame at a time.
    var old = f.body
    old[0] = 6
    old.delete(INFO_FLASH ..< INFO_RIG_ID)
    old.delete(INFO_WINDOW)
    let j = decode_info(old)
    check j.protocol == 6 and j.window == 1 and j.rig_id == "rig-k3x9" and j.firmware == "iCap'n test"
    check j.build_id == 0xC0FFEE42'u32 and j.slot == 1

  test "READ asks for a target from an offset; DATA_OUT carries it":
    var rx = rx_for_test()
    let o = rx.handle(read_frame(TARGET_CONFIG, 256, 5), 0)
    check o.action == RA_READ and o.target == TARGET_CONFIG and o.offset == 256
    let data = item(600)
    var f = reply_frame(read_reply(o.seq, data, 256))
    check f.cmd == CMD_DATA_OUT and f.seq == 5
    check get_num(f.body, 0, 3) == 256 and get_num(f.body, 3, 3) == 600
    check unpack7(f.body.to_open_array(6, f.body.len - 1)) == data[256 ..< 512]
    f = reply_frame(read_reply(0, data, 600))
    check f.cmd == CMD_DATA_OUT and f.body.len == 6     # the end: no bytes
    f = reply_frame(read_reply(0, data, 601))
    check f.cmd == CMD_NAK and f.body[0] == uint8(ord(SE_SIZE))
    f = reply_frame(rx.handle(read_frame(9, 0), 0).reply)
    check f.cmd == CMD_NAK and f.body[0] == uint8(ord(SE_TARGET))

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
    let frames = host_frames(TARGET_RULES, item(800), 256)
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

  test "several in flight, one lost: the rest NAKed, resent from the gap, nothing taken twice":
    var rx = rx_for_test()
    let data = item(4500)
    let frames = host_frames(TARGET_RULES, data)     # BEGIN, 5 DATA of up to 1 KB, COMMIT
    check frames.len == 7 and frames[1].len <= MAX_FRAME
    check reply_frame(rx.handle(frames[0], 0).reply).cmd == CMD_ACK
    check get_num(reply_frame(rx.handle(frames[1], 0).reply).body, 1, 5) == 1024
    # frames[2] lost; the window's next two arrive anyway
    for k in [3, 4]:
      let f = reply_frame(rx.handle(frames[k], 0).reply)
      check f.cmd == CMD_NAK and f.body[0] == uint8(ord(SE_ORDER)) and get_num(f.body, 1, 5) == 2048 - 1024
    # go back to the first unanswered one; one the pedal has is ACKed, not taken again
    check get_num(reply_frame(rx.handle(frames[1], 0).reply).body, 1, 5) == 1024
    for k in 2 .. 5:
      let f = reply_frame(rx.handle(frames[k], 0).reply)
      check f.cmd == CMD_ACK and get_num(f.body, 1, 5) == uint32(min(data.len, k * 1024))
    check get_num(reply_frame(rx.handle(frames[3], 0).reply).body, 1, 5) == uint32(data.len)   # (a stale one)
    check rx.handle(frames[^1], 0).action == RA_COMMIT
    check rx.data == data

  test "a pedal takes protocol 6's 256-byte chunks too":
    var rx = rx_for_test()
    let data = item(1000)
    var last: RxOut
    for fr in host_frames(TARGET_RULES, data, 256): last = rx.handle(fr, 0)
    check last.action == RA_COMMIT and rx.data == data

  test "a garbled frame is NAKed to be sent again; sent again, it carries on":
    var rx = rx_for_test()
    let frames = host_frames(TARGET_RULES, item(300), 256)
    discard rx.handle(frames[0], 0)
    var bad = frames[1]
    bad[12] = bad[12] xor 1                  # a bit flipped on the way
    let f = reply_frame(rx.handle(bad, 0).reply)
    check f.cmd == CMD_NAK and f.body[0] == uint8(ord(SE_CHECK)) and f.seq == frames[1][5]
    check reply_frame(rx.handle(frames[1], 0).reply).cmd == CMD_ACK
    for k in 2 ..< frames.len - 1: discard rx.handle(frames[k], 0)
    check rx.handle(frames[^1], 0).action == RA_COMMIT
    var cut = frames[2]
    cut.delete(9)                            # a byte lost
    check reply_frame(rx.handle(cut, 0).reply).body[0] == uint8(ord(SE_CHECK))

  test "a corrupted item fails its CRC and stores nothing":
    var rx = rx_for_test()
    var wrong = item(300)
    wrong[5] = wrong[5] xor 1                # whole frames, each good, of the wrong bytes
    var frames = host_frames(TARGET_RULES, wrong)
    frames[0] = host_frames(TARGET_RULES, item(300))[0]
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
    let frames = host_frames(TARGET_CONFIG, item(600), 256)
    discard rx.handle(frames[0], 0)
    discard rx.handle(frames[1], 0)
    f = reply_frame(rx.handle(frames[^1], 0).reply)
    check f.cmd == CMD_NAK and f.body[0] == uint8(ord(SE_SHORT))
    rx.tick(SESSION_TIMEOUT_MS + 1)
    check not rx.active
    f = reply_frame(rx.handle(frames[2], SESSION_TIMEOUT_MS + 2).reply)
    check f.body[0] == uint8(ord(SE_NO_SESSION))

  test "frames fit the device's limit":
    for fr in host_frames(TARGET_RULES, item(5000)):
      check fr.len <= MAX_FRAME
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

  proc read_all(app: var IoApp, target: uint8): seq[uint8] =
    var off = 0
    while true:
      app.send_all(@[read_frame(target, off)])
      let f = app.replies()[0]
      do_assert f.cmd == CMD_DATA_OUT
      let chunk = unpack7(f.body.to_open_array(6, f.body.len - 1))
      if chunk.len == 0: break
      result.add chunk
      off += chunk.len

  test "a program runs only with the config it belongs to":
    discard app_rules_reset()
    var app = booted(STD10, default_config())
    check not app.rules_on
    let (prog, cfg) = demo_upload()
    app.send_all(host_frames(TARGET_RULES, prog))
    let r = app.replies()
    check r.len == 2 + (prog.len + CHUNK_BYTES - 1) div CHUNK_BYTES
    for f in r: check f.cmd == CMD_ACK
    check not app.rules_on                   # no advanced switches yet
    app.send_all(host_frames(TARGET_CONFIG, cfg))
    check app.replies()[^1].cmd == CMD_ACK
    check app.rules_on                       # the config applied at once
    check app.engine.config.switches[0].advanced
    # it answers HELLO with what's stored, and reads both back
    app.send_all(@[encode(Frame(cmd: CMD_HELLO))])
    let info = app.replies()[0]
    check get_num(info.body, 9, 3) == uint32(prog.len)
    check get_num(info.body, 12, 5) == crc32(prog)
    check app.read_all(TARGET_RULES) == prog
    let back = app.read_all(TARGET_CONFIG)     # the live config, as the pedal writes it
    check get_num(info.body, 17, 3) == uint32(back.len)
    check get_num(info.body, 20, 5) == crc32(back[0 ..< back.len - 4])   # (the CRC it ends with: protocol 16)
    var text = ""
    for b in back: text.add char(b)
    var again = default_config()
    load_config_blob(text, again)
    check again == app.engine.config
    app.send_all(@[encode(Frame(cmd: CMD_CLEAR, body: @[TARGET_RULES]))])
    check app.replies()[0].cmd == CMD_ACK
    check not app.rules_on

  test "the advanced source is read in flash once it's saved, and still goes everywhere it went":
    # Uploaded, it's in RAM till the config's saved; then flash holds it, read
    # there in place (no copy on the heap), for a READ, a save, the program's check.
    discard app_rules_reset()
    var app = booted(STD10, default_config())
    let (prog, cfg) = demo_upload()
    var blob = ""
    for b in cfg: blob.add char(b)
    var want = default_config()
    check load_config_blob(blob, want) and want.source_len > 1000
    app.send_all(host_frames(TARGET_RULES, prog))
    app.send_all(host_frames(TARGET_CONFIG, cfg))
    check app.rules_on
    discard app.replies()
    template live: untyped = app.engine.config
    check live.source_in_flash and live.advanced_src == want.advanced_src
    let (at, n) = app.hal.config_in_place()
    let sp = source_span(at.to_open_array(0, n - 1))
    check n > 0 and sp.len == live.source_len and live.source_matches(at.to_open_array(sp.at, sp.at + sp.len - 1))
    # Save rig's pieces (deflated where each is): the records around the source, which stays put.
    let (parts, src_at) = config_blob_around_source(live, room = 4)
    check src_at > 4 and parts.len + live.source_len - 4 == config_blob(live).len
    check parts[4 ..< src_at] & live.advanced_src & parts[src_at .. ^1] == config_blob(live)
    let (plain, none) = config_blob_around_source(default_config())
    check none == -1 and plain == config_blob(default_config())
    # READ: the live config, as flash has it (read in place) ...
    var back = ""
    for b in app.read_all(TARGET_CONFIG): back.add char(b)
    check back == app.hal.flash_load()
    var again = default_config()
    check load_config_blob(back, again) and again.advanced_src == want.advanced_src
    # ... and as it is when a change isn't saved yet (made, then: the source from flash)
    var edited = live
    edited.withhold()                           # (core1's: a stand-in for the source)
    edited.switches[0].label = "LONGER"
    send_config(edited)
    discard app.tick()
    check live.switches[0].label == "LONGER" and live.source_in_flash
    discard app.replies()
    back = ""
    for b in app.read_all(TARGET_CONFIG): back.add char(b)
    check back == config_blob(live) and back != app.hal.flash_load()
    check load_config_blob(back, again) and again.advanced_src == want.advanced_src
    # Saved, 2.5 s on: its place in the blob moved with the label, and it's read there.
    app.hal.start = app.hal.start - init_duration(milliseconds = 3000)
    discard app.tick()
    check live.source_in_flash and live.advanced_src == want.advanced_src
    check app.hal.flash_load() == config_blob(live)
    check app.rules_on
    # A restart reads it in place too.
    var boot = booted(STD10, default_config())
    check boot.engine.config.source_in_flash and boot.engine.config.advanced_src == want.advanced_src
    check boot.rules_on

  test "a program with someone else's source doesn't run":
    discard app_rules_reset()
    var app = booted(STD10, default_config())
    var (prog, cfg) = demo_upload()
    stamp(prog, "\0{}")                      # points at a different source
    app.send_all(host_frames(TARGET_RULES, prog))
    app.send_all(host_frames(TARGET_CONFIG, cfg))
    discard app.replies()
    check not app.rules_on
    app.engine.pending.set_len(0)
    app.hal.sw_down[0] = true             # an advanced switch: inert
    discard app.tick()
    check app.hal.midi_out.len == 0

  test "a switch made standard on the pedal leaves the program; the rest keep running":
    discard app_rules_reset()
    var app = booted(STD10, default_config())
    let (prog, cfg) = demo_upload()
    app.send_all(host_frames(TARGET_RULES, prog))
    app.send_all(host_frames(TARGET_CONFIG, cfg))
    discard app.replies()
    check app.rules_on
    var edited = app.engine.config            # what core1 sends after "Make standard"
    edited.switches[0] = default_switch(7)
    xcore.send_config(edited)
    discard app.tick()
    check app.rules_on                         # the program still fits: SW1 is just ignored
    proc press(app: var IoApp, i: int): seq[seq[uint8]] =
      app.hal.midi_out = @[]
      app.hal.sw_down[i] = true
      discard app.tick()
      app.hal.sw_down[i] = false
      discard app.tick()
      for _ in 0 .. 40: discard app.tick()   # (no double-tap window in the demo, but be safe)
      app.hal.midi_out
    let one = app.press(0)
    check one == @[@[0xB0'u8, 7, 127], @[0xB0'u8, 7, 127], @[0xB0'u8, 7, 0], @[0xB0'u8, 7, 0]]
      # the config engine's CC7, on and off, on USB and the radio
    let two = app.press(1)
    check two.len > 0 and two[0] != @[0xB0'u8, 7, 127]       # still the program's

  test "the pedal knows who uses whom, follows its default channel, and says when it can't run":
    discard app_rules_reset()
    var app = booted(STD10, default_config())
    # A program reading standard switches (the firmware's bridge). v1
    # documents don't make one (a standard switch's gear is its own), so the
    # upload is put together by hand from the engine's v0.2 fixture.
    const TEXT = static_read("../dsl/engine/trees/bridge-demo.json")
    let tree = std_json.parse_json(TEXT.replace("\"channel\": 2, ", ""))   # MIR on the default channel
    let base = default_config()
    var ctl = std_json.parse_json(controls_to_json(base))
    ctl["switches"].elems[0] = %*{"name": "Drive", "send_mode": "toggle", "cc": 20, "channel": "default"}
    ctl["switches"].elems[1] = %*{"name": "Boost", "send_mode": "toggle", "cc": 21, "channel": "default"}
    ctl["switches"].elems[2] = %*{"name": "Both", "advanced": true}
    ctl["switches"].elems[3] = %*{"name": "Mirror", "advanced": true}
    var program_tree = tree.copy
    program_tree["controls"] = %*[tree["controls"][2], tree["controls"][3]]
    let source = SOURCE_JSON & $program_tree
    let sp = (controls: $ctl, source: source, program: compile(program_tree, fnv1a(source)).bytes)
    let cfg = build_blob(system_to_json(base.system), sp.controls,
                         palette_to_json(base.palette), sp.source).to_bytes
    app.send_all(host_frames(TARGET_RULES, sp.program))
    app.send_all(host_frames(TARGET_CONFIG, cfg))
    discard app.replies()
    check app.rules_on
    discard app.tick()
    var st: Status
    check take_status(st)
    check not st.rules_broken
    check st.links[0] == 0b1100'u32          # Drive: used by BOTH and MIR
    check st.links[1] == 0b0100'u32          # Boost: by BOTH
    check st.links[2] == 0 and st.links[3] == 0   # nothing depends on BOTH or MIR
    proc press(app: var IoApp, i: int): seq[seq[uint8]] =
      app.hal.midi_out = @[]
      app.hal.sw_down[i] = true
      for _ in 0 .. 3: discard app.tick()
      app.hal.sw_down[i] = false
      for _ in 0 .. 3: discard app.tick()
      app.hal.midi_out
    check @[0xB0'u8, 20, 127] in app.press(0) # Drive on: the engine's and MIR's CC20, channel 1
    var edited = app.engine.config            # the switch's channel changed on the pedal
    edited.switches[0].channel = 5
    xcore.send_config(edited)
    discard app.tick()
    let out5 = app.press(0)                   # Drive off: the switch's own CC moves to channel 5;
    var on5 = false                           # the program's messages keep the channel they were given
    for m in out5:
      check m[0] in [0xB0'u8, 0xB4'u8]
      if m[0] == 0xB4'u8: on5 = true
    check on5
    var prog2 = sp.program                    # a program for some other source
    stamp(prog2, "\0{}")
    app.send_all(host_frames(TARGET_RULES, prog2))
    discard app.replies()
    check not app.rules_on
    discard app.tick()
    check take_status(st)
    check not st.rules_broken                 # a moment: its config may be on its way
    app.rest_until = 0                        # (the wait over: none came)
    discard app.tick()
    check take_status(st)
    check st.rules_broken                     # the red "connect the editor" line

  test "a program that fails verification is refused; the old one stays":
    discard app_rules_reset()
    var app = booted(STD10, default_config())
    let (prog, cfg) = demo_upload()
    app.send_all(host_frames(TARGET_RULES, prog))
    app.send_all(host_frames(TARGET_CONFIG, cfg))
    check app.rules_on
    discard app.replies()
    var bad = prog
    bad[0] = 0                               # wrong magic
    app.send_all(host_frames(TARGET_RULES, bad))
    let r = app.replies()
    check r[^1].cmd == CMD_NAK and r[^1].body[0] == uint8(ord(SE_INVALID))
    check app.rules_on

  test "a config upload is checked, stored and applied; REBOOT restarts":
    discard app_rules_reset()
    var app = booted(STD10, default_config())
    var cfg = default_config()
    cfg.system.name = "Uploaded"
    cfg.system.brightness = 42              # the pedal's own: it keeps its own
    app.send_all(host_frames(TARGET_CONFIG, config_blob(cfg).to_bytes))
    check app.replies()[^1].cmd == CMD_ACK
    var back = default_config()
    load_config_blob(app.hal.flash_load(), back)
    check back.system.name == "Uploaded" and back.system.brightness == default_system().brightness
    check app.engine.config.system.name == "Uploaded"
    check app.engine.config.system.brightness == default_system().brightness
    app.send_all(host_frames(TARGET_CONFIG, @[0x30'u8, 0x30, 0x30, 0x31, 0x7B]))
    check app.replies()[^1].body[0] == uint8(ord(SE_INVALID))
    app.send_all(@[encode(Frame(cmd: CMD_REBOOT))])
    check app.hal.rebooted

  test "a config uploaded again applies live: switches that send the same keep their state":
    discard app_rules_reset()
    var app = booted(STD10, default_config())
    var cfg = default_config()
    for i in 0 .. 2:
      cfg.switches[i].send_mode = SEND_TOGGLE
      cfg.switches[i].feedback_mode = FB_AUTO
    app.send_all(host_frames(TARGET_CONFIG, config_blob(cfg).to_bytes))
    discard app.replies()
    for i in 0 .. 2:
      app.hal.sw_down[i] = true
      discard app.tick()
      app.hal.sw_down[i] = false
      discard app.tick()
      check app.engine.sw[i].is_on
    app.hal.midi_out = @[]
    var next = cfg
    next.switches[0].color = 6              # its colors changed: still the same switch
    next.switches[1].cc = 99                # sends something else now: starts off
    next.switches[2].send_mode = SEND_MOMENTARY
    next.system.name = "Next"
    app.send_all(host_frames(TARGET_CONFIG, config_blob(next).to_bytes))
    check app.replies()[^1].cmd == CMD_ACK
    check app.engine.config.system.name == "Next"
    check app.engine.sw[0].is_on and app.engine.sw[0].led == LED_LIT
    check app.engine.shade_of(0) == shade(6, 100)
    check not app.engine.sw[1].is_on and app.engine.sw[1].led == LED_UNLIT
    check not app.engine.sw[2].is_on
    check app.hal.midi_out.len == 0         # nothing sent: the gear is where it was

  test "a program uploaded again applies live and keeps its memories":
    discard app_rules_reset()
    var app = booted(STD10, default_config())
    let (prog, cfg) = demo_upload()
    app.send_all(host_frames(TARGET_RULES, prog))
    app.send_all(host_frames(TARGET_CONFIG, cfg))
    discard app.replies()
    check app.rules_on
    proc memories(app: IoApp): seq[(string, int)] =
      let p = app.rules.rt.prog
      for s in 0 ..< p.count(H_STATES): result.add (p.str(p.state_id(s)), app.rules.rt.value(s))
    let fresh = app.memories
    for i in [0, 1, 2]:
      app.hal.sw_down[i] = true
      discard app.tick()
      app.hal.sw_down[i] = false
      for _ in 0 .. 40: discard app.tick()
    let played = app.memories
    check played != fresh                   # the presses changed something
    app.hal.midi_out = @[]
    app.send_all(host_frames(TARGET_RULES, prog))
    check app.replies()[^1].cmd == CMD_ACK
    check app.rules_on
    check app.memories == played            # kept, not back to the start
    check app.hal.midi_out.len == 0
    # Cleared and uploaded again, there's nothing to keep: it starts fresh.
    app.send_all(@[encode(Frame(cmd: CMD_CLEAR, body: @[TARGET_RULES]))])
    app.send_all(host_frames(TARGET_RULES, prog))
    discard app.replies()
    check app.memories == fresh

  test "someone in the menus: a rig upload waits (SE_BUSY), and goes once they're done":
    discard app_rules_reset()
    var app = booted(STD10, default_config())
    var cfg = default_config()
    cfg.system.name = "Busy"
    let frames = host_frames(TARGET_CONFIG, config_blob(cfg).to_bytes)
    xcore.send_ui_state(UiState(screen: SC_DISPLAY, busy: true))
    discard app.tick()
    app.send_all(frames)
    let r = app.replies()
    check r[0].cmd == CMD_NAK and r[0].body[0] == uint8(ord(SE_BUSY))   # at BEGIN: nothing's sent
    check app.engine.config.system.name != "Busy"
    app.send_all(host_frames(TARGET_RULES, demo_upload().program))
    check app.replies()[0].body[0] == uint8(ord(SE_BUSY))                # (its program too)
    xcore.send_ui_state(UiState(screen: SC_DISPLAY, busy: false))
    discard app.tick()
    app.send_all(frames)
    check app.replies()[^1].cmd == CMD_ACK
    check app.engine.config.system.name == "Busy"
    # One under way when someone starts on the menus: refused at its COMMIT.
    var next = cfg
    next.system.name = "Later"
    let fr2 = host_frames(TARGET_CONFIG, config_blob(next).to_bytes)
    app.send_all(fr2[0 ..< ^1])
    xcore.send_ui_state(UiState(screen: SC_DISPLAY, busy: true))
    discard app.tick()
    app.send_all(@[fr2[^1]])
    let c = app.replies()[^1]
    check c.cmd == CMD_NAK and c.body[0] == uint8(ord(SE_BUSY))
    check app.engine.config.system.name == "Busy"
    xcore.send_ui_state(UiState(screen: SC_MAIN, busy: false))
    discard app.tick()

  test "the rig it has, sent again: nothing changes but which version it's synced to":
    discard app_rules_reset()
    var app = booted(STD10, default_config())
    var cfg = default_config()
    cfg.system.name = "Same"
    app.send_all(host_frames(TARGET_CONFIG, config_blob(cfg).to_bytes))
    check app.replies()[^1].cmd == CMD_ACK
    var got: Config
    discard xcore.take_uploaded_config(got)           # (core1 had it)
    let t0 = app.hal.ticks_ms                         # its radio settings applied (and logged) on
    while app.hal.ticks_ms <= t0 + 1: discard app.tick()   # a later tick: had first
    let writes = app.engine.log.writes
    cfg.system.rig_id = "rig-1"
    cfg.system.brightness = 40                        # (the pedal's own: not the rig)
    app.send_all(host_frames(TARGET_CONFIG, config_blob(cfg).to_bytes))
    check app.replies()[^1].cmd == CMD_ACK
    check app.engine.config.system.rig_id == "rig-1"
    check app.engine.config.system.rig_version == app.rig_fp
    check app.engine.config.system.brightness != 40
    check not xcore.take_uploaded_config(got)          # the menus aren't touched
    check app.engine.log.writes == writes              # nor its log

  test "an upload's config and program: no \"connect the editor\" while the other's on its way":
    discard app_rules_reset()
    var app = booted(STD10, default_config())
    let (prog, cfg) = demo_upload()
    var st: Status
    app.send_all(host_frames(TARGET_CONFIG, cfg))      # the config first (the editor's order)
    check app.replies()[^1].cmd == CMD_ACK
    check not app.rules_on
    discard app.tick()
    check take_status(st)
    check not st.rules_broken
    app.send_all(host_frames(TARGET_RULES, prog))
    check app.replies()[^1].cmd == CMD_ACK
    check app.rules_on and app.rest_until == 0
    discard app.tick()
    check take_status(st)
    check not st.rules_broken

  test "an upload arriving mid-edit leaves the edit; the menu keeps what's still there":
    var ui = Ui.init()
    ui.stack.add NavEntry(screen: SC_SETUP, sel: 3)
    ui.stack.add NavEntry(screen: SC_PALETTE, sel: 15)
    ui.stack.add NavEntry(screen: SC_COLOR_DETAIL, sel: 2)
    ui.editing = true
    var small = default_config()
    small.palette.colors.set_len(4)
    ui.config_replaced(small)
    check ui.screen == SC_PALETTE and not ui.editing
    check ui.sel == 4                       # the last color's + tile, not color 16

  # The status on core0 (FIRMWARE-CHANGES 18).
  proc status_upload(): tuple[program, config: seq[uint8]] =
    ## A rig with two pages (the encoder steps them), two groups that show, a
    ## standard switch for the drive and a delay mix on expression pedal 1.
    let doc = std_json.parse_json("""{"icapn": 1, "display": {"status": "always"},
      "gear": {"dly": {"name": "Delay", "channel": 2, "knobs": [{"id": "mix", "name": "Mix", "cc": 30}]},
               "drv": {"name": "Drive", "channel": 1, "toggles": [{"id": "on", "cc": 21}]}},
      "groups": {"verse": {"name": "Verse", "show": true, "sets": {"drv": {"on": false}}},
                 "chorus": {"name": "Chorus", "show": true, "sets": {"drv": {"on": true}}}},
      "pages": [{"id": "main", "name": "Main"}, {"id": "fx", "name": "Effects"}],
      "controls": [
        {"kind": "switch", "index": 1, "on": {"press": [{"op": "toggle", "gear": "drv", "part": "on"}]}},
        {"kind": "encoder", "turn": "page"},
        {"kind": "expression", "index": 1, "on": {"change": [
          {"op": "knob", "gear": "dly", "part": "mix", "value": {"input": "position"}}]}}]}""")
    var base = default_config()
    base.system.status = SS_ALWAYS                 # (the rig says it too: a rig that doesn't gets "on change")
    let sp = document.split(doc, std_json.parse_json(controls_to_json(base)))
    let sys = system_for(std_json.parse_json(system_to_json(base.system)), doc, sp)
    (sp.program, build_blob($sys, sp.controls, palette_to_json(base.palette), sp.source).to_bytes)

  test "at rest: the page and the group the rig is in; a page change shows a moment, a knob moved as one a controller turns":
    discard app_rules_reset()
    var app = booted(STD10, default_config())
    let (prog, cfg) = status_upload()
    app.send_all(host_frames(TARGET_RULES, prog))
    app.send_all(host_frames(TARGET_CONFIG, cfg))
    discard app.replies()
    check app.rules_on and app.engine.config.system.encoder_use == EU_PAGE
    check not app.engine.config.encoder.advanced and not app.engine.config.expression[0].advanced
    var now = app.hal.ticks_ms
    check app.status_line(now) == ("Main\nVerse", false)
    app.hal.sw_down[0] = true; discard app.tick()             # drive on: Chorus
    app.hal.sw_down[0] = false; discard app.tick()
    check app.status_line(app.hal.ticks_ms).text == "Main\nChorus"
    app.hal.enc_delta = 1; discard app.tick()                  # the encoder steps the page:
    now = app.hal.ticks_ms                                     # with Status "always", at rest at once
    check app.status_line(now) == ("Effects\nChorus", false)
    app.hal.adc[0] = 64; discard app.tick()                    # the pedal moves the delay's mix:
    now = app.hal.ticks_ms                                     # its knob on the screen (FIRMWARE-CHANGES 91),
    check app.status_line(now) == ("Effects\nChorus", false)   # not in the status
    let s = app.last_status
    check s.view_on and not s.edit_on and cast[string](s.edit_name[0 .. 8]) == "Delay Mix" and
          s.edit_lo == 0 and s.edit_hi == 127 and s.edit_value in 1 .. 126
    app.engine.config.system.status = SS_CHANGES               # "when it changes": a page change shows
    app.hal.enc_delta = -3; discard app.tick()                 # back to the first page, and it stops there
    now = app.hal.ticks_ms
    check app.status_line(now) == ("Main", true)
    check app.status_line(now + 1600) == ("Main", true)
    check app.status_line(now + 2100).text == "Main\nChorus"   # (shown only over the log or large)

  test "a jack's knob in the program on the screen as a controller's: its name, gear and value (FIRMWARE-CHANGES 91)":
    discard app_rules_reset()
    Hal.init(STD10).flash_clear()
    var app = booted(STD10, default_config())
    # (switch 2 edits the mix too, so the jack's in the program, not the config's record)
    let doc = std_json.parse_json("""{"icapn": 1,
      "gear": {"dly": {"name": "Delay", "channel": 2, "knobs": [{"id": "mix", "name": "Mix", "cc": 30, "min": 10, "max": 90}]}},
      "controls": [
        {"kind": "switch", "index": 2, "edit_knobs": [{"gear": "dly", "part": "mix"}]},
        {"kind": "expression", "index": 1, "range": [20, 80], "on": {"change": [
          {"op": "knob", "gear": "dly", "part": "mix", "value": {"input": "position"}}]}}]}""")
    var base = default_config()
    let sp = document.split(doc, std_json.parse_json(controls_to_json(base)))
    let sys = system_for(std_json.parse_json(system_to_json(base.system)), doc, sp)
    app.send_all(host_frames(TARGET_RULES, sp.program))
    app.send_all(host_frames(TARGET_CONFIG, build_blob($sys, sp.controls, palette_to_json(base.palette), sp.source).to_bytes))
    discard app.replies()
    check app.rules_on and app.engine.config.expression[0].advanced
    app.hal.adc[0] = 30; discard app.tick()                    # (the first reading: where it is)
    app.hal.adc[0] = 4000; discard app.tick()                  # rocked to the toe: the range's top
    let s = app.last_status
    check s.view_on and cast[string](s.edit_name[0 .. 2]) == "Mix" and s.edit_name[3] == '\0'
    check cast[string](s.edit_gear[0 .. 4]) == "Delay"
    check s.edit_lo == 10 and s.edit_hi == 90 and s.edit_value == 80   # (the knob's range, the jack's top)

  test "a controller's knob on the screen, then a jack moved: the jack's at once (the newer)":
    discard app_rules_reset()
    Hal.init(STD10).flash_clear()
    var app = booted(STD10, default_config())
    let doc = std_json.parse_json("""{"icapn": 1,
      "gear": {"muff": {"name": "Guitar", "channel": 2, "knobs": [{"id": "level", "name": "Muff Level", "cc": 20},
                                                                   {"id": "tone", "name": "Muff Tone", "cc": 21}]},
               "lab": {"name": "MiniLab 3", "channel": 1, "controller": "minilab3", "dials": [{"id": "k1", "name": "Knob 1", "cc": 86}]}},
      "controls": [
        {"kind": "dial", "gear": "lab", "part": "k1", "on": {"change": [
          {"op": "knob", "gear": "muff", "part": "tone", "value": {"input": "position"}}]}},
        {"kind": "expression", "index": 1, "on": {"change": [
          {"op": "knob", "gear": "muff", "part": "level", "value": {"input": "position"}}]}}]}""")
    var base = default_config()
    let sp = document.split(doc, std_json.parse_json(controls_to_json(base)))
    let sys = system_for(std_json.parse_json(system_to_json(base.system)), doc, sp)
    app.send_all(host_frames(TARGET_RULES, sp.program))
    app.send_all(host_frames(TARGET_CONFIG, build_blob($sys, sp.controls, palette_to_json(base.palette), sp.source).to_bytes))
    discard app.replies()
    app.hal.adc[0] = 30                                        # (the jack settled where it is)
    for _ in 1 .. 30: discard app.tick()
    app.hal.midi_in_queue.add HalMidiIn(msg: cc(1, 86, 70), port: PORT_USB)   # Knob 1 turned
    discard app.tick(); discard app.tick()
    check app.last_status.view_on and cast[string](app.last_status.edit_name[0 .. 8]) == "Muff Tone"
    app.hal.adc[0] = 4000; discard app.tick()                  # the jack, before the knob's 2 s are up
                                                               # (the same ms here: the newer by order)
    let s = app.last_status                                    # (the config's record: the knob as the rig names it)
    check s.view_on and cast[string](s.edit_name[0 .. 16]) == "Guitar Muff Level" and s.edit_value == 127

  test "PAGE: the editor's page tab takes the pedal to a page (protocol 8)":
    discard app_rules_reset()
    Hal.init(STD10).flash_clear()                  # (no rig with pages from the test before)
    var app = booted(STD10, default_config())
    let page_frame = proc (k: int): seq[uint8] =
      var b: seq[uint8]
      b.put_num(uint32(k), 2)
      connect_frame(CMD_PAGE, b)
    app.send_all(@[page_frame(1)])
    var f = app.replies()[0]
    check f.cmd == CMD_NAK and f.body[0] == uint8(ord(SE_TARGET))   # no program, no pages
    let (prog, cfg) = status_upload()
    app.send_all(host_frames(TARGET_RULES, prog))
    app.send_all(host_frames(TARGET_CONFIG, cfg))
    discard app.replies()
    check app.rules.rt.page == 0
    app.send_all(@[page_frame(1)])
    f = app.replies()[0]
    check f.cmd == CMD_ACK and get_num(f.body, 1, 5) == 1
    check app.rules.rt.page == 1                              # (the stream says so: rt.page, each pass)
    check app.status_line(app.hal.ticks_ms).text.starts_with("Effects")
    app.send_all(@[page_frame(1)])                            # there already: fine
    check app.replies()[0].cmd == CMD_ACK
    app.send_all(@[page_frame(2)])                            # two pages: no third
    f = app.replies()[0]
    check f.cmd == CMD_NAK and f.body[0] == uint8(ord(SE_TARGET))
    check app.rules.rt.page == 1
    app.send_all(@[page_frame(0)])
    check app.replies()[0].cmd == CMD_ACK and app.rules.rt.page == 0

  test "DO: the editor's Play applies a group and flips gear, as a step would (protocol 9)":
    discard app_rules_reset()
    var app = booted(STD10, default_config())
    let do_frame = proc (what: uint8, id: string, sq = -1): seq[uint8] =
      var b = @[what]
      for ch in id: b.add uint8(ord(ch))
      connect_frame(CMD_DO, b, sq)
    let sent = proc (app: var IoApp): seq[seq[uint8]] =
      ## The MIDI it sent (not SysEx: the replies stay), once (it goes out
      ## more than one way).
      for _ in 0 .. 3: discard app.tick()
      for m in app.hal.midi_out:
        if m.len > 0 and m[0] != 0xF0 and m notin result: result.add m
    app.send_all(@[do_frame(DO_APPLY, "chorus")])
    var f = app.replies()[0]
    check f.cmd == CMD_NAK and f.body[0] == uint8(ord(SE_TARGET))   # no program
    let (prog, cfg) = status_upload()
    app.send_all(host_frames(TARGET_RULES, prog))
    app.send_all(host_frames(TARGET_CONFIG, cfg))
    discard app.replies()
    check app.status_line(app.hal.ticks_ms).text == "Main\nVerse"
    app.send_all(@[do_frame(DO_APPLY, "chorus")])              # the drive on: its CC, the status
    var got = app.sent()
    check app.replies()[0].cmd == CMD_ACK
    check got == @[@[0xB0'u8, 21, 127]]
    check app.status_line(app.hal.ticks_ms).text == "Main\nChorus"
    app.send_all(@[do_frame(DO_APPLY, "chorus")])              # applied again: sent again (gear drifts)
    check app.sent() == @[@[0xB0'u8, 21, 127]]
    discard app.replies()
    let flip = do_frame(DO_TOGGLE, "drv.on", 77)
    app.send_all(@[flip])                                      # flipped: off, as a step would
    got = app.sent()
    f = app.replies()[0]
    check f.cmd == CMD_ACK and got == @[@[0xB0'u8, 21, 0]]
    check app.status_line(app.hal.ticks_ms).text == "Main\nVerse"
    app.send_all(@[flip])                                      # sent again (its ACK lost): not done again
    check app.sent().len == 0 and app.replies()[0].cmd == CMD_ACK
    check app.status_line(app.hal.ticks_ms).text == "Main\nVerse"
    app.send_all(@[do_frame(DO_TOGGLE, "drv.on")])             # a new one: on
    check app.sent() == @[@[0xB0'u8, 21, 127]]
    discard app.replies()
    for (what, id) in [(DO_APPLY, "bridge"), (DO_TOGGLE, "drv.nope"), (DO_TOGGLE, "dly.mix"),
                       (DO_APPLY, "drv.on")]:
      app.send_all(@[do_frame(what, id)])                      # no such group; no such, or not on/off
      f = app.replies()[0]
      check f.cmd == CMD_NAK and f.body[0] == uint8(ord(SE_TARGET))
    app.send_all(@[connect_frame(CMD_DO, @[2'u8, 0x61])])      # what 2: not a thing
    check app.replies()[0].body[0] == uint8(ord(SE_FRAME))
    app.send_all(@[connect_frame(CMD_DO, @[DO_APPLY])])        # no id
    check app.replies()[0].body[0] == uint8(ord(SE_FRAME))
