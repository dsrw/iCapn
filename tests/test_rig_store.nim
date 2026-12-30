## Saved rigs (rig_store.nim): deflate and inflate, how much flash the pedal
## uses (flash_chip.nim), the store on a NOR model that can lose power, the
## pedal's Save, Load and Delete, and the SysEx for them (SYSEX.md, "Saved
## rigs"). Included by test_all.nim (after test_connect and test_sysex, whose
## helpers it uses).

import std/[random, strutils]
import ../src/icaptain/[rig_store, inflate, deflate, flash_chip]
import ../src/icaptain/dfu/layout

# --- deflate and inflate -----------------------------------------------------------

proc emit_to(ctx: pointer, data: open_array[uint8]): bool =
  let s = cast[ptr seq[uint8]](ctx)
  for b in data: s[].add b
  true

proc deflated(data: open_array[uint8], stored_only = false): seq[uint8] =
  ## `data` deflated by the pedal's own encoder.
  var d: Deflater
  if data.len > 0: d.add(unsafe_addr data[0], data.len)
  d.emit = emit_to
  d.ctx = addr result
  do_assert d.deflate(stored_only) == result.len

proc inflated(stream: open_array[uint8], room: int, pieces = 1): tuple[status: InflateStatus, data: seq[uint8]] =
  ## `stream` inflated by the pedal's decoder, read in `pieces` pieces.
  var z: Inflater
  let step = max(1, (stream.len + pieces - 1) div pieces)
  var at = 0
  while at < stream.len:
    z.add_in(unsafe_addr stream[at], min(step, stream.len - at))
    at += step
  result.data = new_seq[uint8](room)
  if room > 0: z.add_out(addr result.data[0], room)
  result.status = z.inflate()
  result.data.set_len(z.total)

proc bytes_of(s: string): seq[uint8] =
  for c in s: result.add uint8(ord(c))

proc bundle_of(cfg: Config, program: seq[uint8] = @[]): seq[uint8] =
  ## A saved rig's bundle: the config's length, the config, the program.
  let blob = config_blob(cfg).to_bytes
  for k in 0 .. 3: result.add uint8((blob.len shr (8 * k)) and 0xFF)
  result.add blob
  result.add program

const RIGS_SECTORS = int(RIGS_LEN div SECTOR_LEN)   ## the store's sectors on 2 MB, at the lowest floor
const ZLIB_9 = "cb744e2c50cf53284e2c4b4d5128ca4cb7526060646266616563e7e0e4e2e6e1e5e3171014121611151397909492969195935750545256515553d7d0d4d2d6d1d5d33730343236313533b7b0b4b2b6b1b5b37770747276717573f7f0f4f2f6f1f5f30f080c0a0e090d0b8f888c8a8e898d8b4f484c4a4e494d4bcfc8cccacec9cdcb2f282c2a2e292d2bafa8acaaaea9adab6f686c6a6e696d6befe8eceaeee9edeb9f3071d2e42953a74d9f3173d6ec3973e7cd5fb070d1e2254b972d5fb172d5ea356bd7addfb071d3e62d5bb76ddfb173d7ee3d7bf7ed3f70f0d0e123478f1d3f71f2d4e93367cf9dbf70f1d2e52b57af5dbf71f3d6ed3b77efdd7ff0f0d1e3274f9f3d7ff1f2d5eb376fdfbdfff0f1d3e72f5fbf7dfff1f3d7ef3f7ffffd2fc94855282ccd4cce56482aca2fcf5348cbaf50c82acd2d2856c82f4b2d520049e72456552aa4e4a7eb298c2a1e553caa7854f1a8e251c5c34c3100"
  ## zlib's (Python's zlib.compressobj(9, DEFLATED, -15)) of `zlib_text`: a
  ## dynamic-code block, as the browser's and the demo rigs' are.

proc zlib_text(): seq[uint8] =
  result = bytes_of("iCap'n saved rig: ")
  for b in 0 .. 255: result.add uint8(b)
  for k in 0 ..< 40: result.add bytes_of("the quick brown fox jumps over the lazy dog. ")

suite "deflate and inflate (deflate.nim, inflate.nim)":
  test "zlib's stream (a dynamic code) inflates as it was, read in pieces or whole":
    var z: seq[uint8]
    for k in countup(0, ZLIB_9.len - 2, 2): z.add uint8(parse_hex_int(ZLIB_9[k .. k + 1]))
    let want = zlib_text()
    for pieces in [1, 2, 7, 16]:
      let r = inflated(z, want.len, pieces)
      check r.status == IS_DONE and r.data == want
    check inflated(z, want.len - 1).status == IS_OVER         # no room for the last byte
    check inflated(z[0 ..< z.len - 2], want.len).status == IS_SHORT
    var bad = z
    bad[0] = bad[0] or 0x06                                     # block type 3: none
    check inflated(bad, want.len).status == IS_BAD

  test "the pedal's own round trips: text, every byte, runs, nothing much, and a rig":
    randomize(7)
    var noise = new_seq[uint8](20000)
    for b in noise.mitems: b = uint8(rand(255))
    var runs: seq[uint8]
    for k in 0 ..< 3000: runs.add uint8(k div 700)
    var long_way: seq[uint8]                                    # a match further back than its window
    for k in 0 ..< 6000: long_way.add uint8(rand(255))
    long_way.add long_way[0 ..< 500]
    let up = demo_upload()
    let rig = bundle_of(default_config()) & up.config & up.program
    for data in [zlib_text(), noise, runs, @[42'u8], @[1'u8, 2, 3], long_way, rig]:
      let s = deflated(data)
      let r = inflated(s, data.len, pieces = 3)
      check r.status == IS_DONE and r.data == data
      check s.len <= data.len + 5                               # (stored, if it wouldn't shrink)
      let st = deflated(data, stored_only = true)
      check inflated(st, data.len).data == data
    check deflated(noise).len == noise.len + 5                  # noise doesn't shrink: stored
    check deflated(rig).len * 3 < rig.len * 2                   # a rig does (its source deflated already: less)

  test "inflating into flash a page at a time, the window read back from what's written":
    # (as a program could be inflated straight into its region: no copy in RAM)
    let data = zlib_text() & demo_upload().config
    let s = deflated(data)
    var flash = new_seq[uint8](16384)
    for b in flash.mitems: b = 0xFF
    proc to_flash(ctx: pointer, at: int, page: open_array[uint8]): bool {.nimcall.} =
      let f = cast[ptr seq[uint8]](ctx)
      for k, b in page: f[][at + k] = f[][at + k] and b       # NOR: bits only cleared
      true
    var z: Inflater
    z.add_in(unsafe_addr s[0], s.len)
    z.add_out(addr flash[0], flash.len)                         # (where it's read back from)
    z.sink = to_flash
    z.sink_ctx = addr flash
    check z.inflate() == IS_DONE and z.total == data.len
    check flash[0 ..< data.len] == data and flash[data.len] == 0xFF

# --- how much flash -----------------------------------------------------------------

suite "how much flash the pedal uses (flash_chip.nim)":
  test "the chip's JEDEC ID and the board's size: the smaller; 2 MB unless both say more":
    const MB = 1024'u32 * 1024
    check flash_size([0xEF'u8, 0x40, 0x17], 8 * MB) == 8 * MB      # an 8 MB chip, an 8 MB board
    check flash_size([0xEF'u8, 0x40, 0x18], 8 * MB) == 8 * MB      # 16 MB chip: the board's 8
    check flash_size([0xEF'u8, 0x40, 0x15], 8 * MB) == 2 * MB      # a 2 MB chip on it: 2
    check flash_size([0xEF'u8, 0x40, 0x16], 0) == 2 * MB           # a board that doesn't say: 2
    check flash_size([0xEF'u8, 0x40, 0x16], 2 * MB) == 2 * MB
    check flash_size([0xC8'u8, 0x40, 0x16], 16 * MB) == 4 * MB
    for bad in [[0'u8, 0, 0], [0xFF'u8, 0xFF, 0xFF], [0xEF'u8, 0x40, 0x14], [0xEF'u8, 0x40, 0x19],
                [0xEF'u8, 0x40, 0x00], [0x00'u8, 0x40, 0x17]]:
      check flash_size(bad, 8 * MB) == 2 * MB                      # not sensible: 2 MB
    check flash_size(@[0xEF'u8], 8 * MB) == 2 * MB                 # (no answer)

  test "where saved rigs go: the region below the kept state, and past 2 MB on more":
    const MB = 1024'u32 * 1024
    check rig_areas(2 * MB) == @[FlashArea(at: RIGS_OFFSET, len: RIGS_LEN)]
    check rig_areas(8 * MB) == @[FlashArea(at: RIGS_OFFSET, len: RIGS_LEN), FlashArea(at: 2 * MB, len: 6 * MB)]
    check rig_areas(0).len == 0
    check in_rig_areas(RIGS_OFFSET, SECTOR_LEN, 2 * MB) and not in_rig_areas(LIVE_OFFSET, SECTOR_LEN, 2 * MB)
    check not in_rig_areas(SLOT_B_OFFSET, SECTOR_LEN, 8 * MB) and not in_rig_areas(0, SECTOR_LEN, 8 * MB)
    check not in_rig_areas(2 * MB, SECTOR_LEN, 2 * MB) and in_rig_areas(2 * MB, SECTOR_LEN, 4 * MB)
    check not in_rig_areas(4 * MB - SECTOR_LEN, 2 * SECTOR_LEN, 4 * MB)

# --- the store -----------------------------------------------------------------------

proc fresh_app(size = 0x200000'u32): IoApp =
  ## A pedal with no saved rigs, no program, the factory rig.
  sim_rigs_reset(size)
  flash_sim_reset()                      # (no slot record: the floor's the lowest)
  discard app_rules_reset()
  var h = Hal.init(STD10)
  h.flash_save("")                       # (the host HAL's config "flash" is a global too)
  booted(STD10, clovis_comet())

proc named_rig(app: var IoApp, name: string, cc = 7) =
  ## The rig on the pedal becomes another (as the menus would make it: no id, a
  ## rig of its own, since a rig of an id is the same rig, whatever its name).
  app.engine.config.system.name = name
  app.engine.config.system.rig_id = ""
  app.engine.config.switches[0].cc = uint8(cc)
  app.rig_fp = rig_fingerprint(app.engine.config)

proc big_rig(app: var IoApp, name: string, n: int) =
  ## ...one that doesn't deflate much (its advanced source: `n` letters of noise).
  app.named_rig(name)
  var s = ""
  for k in 0 ..< n: s.add char(rand(25) + ord('a'))
  app.engine.config.advanced_src = s
  app.rig_fp = rig_fingerprint(app.engine.config)

proc both_cores(app: var IoApp, ui: var UiApp, ms = 25) =
  app.later(ms)
  discard app.tick()
  discard ui.tick(app.hal.ticks_ms)
  discard app.tick()

proc names(app: IoApp): seq[string] =
  for r in listed(app.hal, app.store): result.add name_of(app.hal, r)

proc serial_of(app: IoApp, name: string): int =
  let k = named(app.hal, app.store, name)
  if k < 0: -1 else: int(app.store.rigs[k].serial)

proc rig_of(app: IoApp, name: string): SavedRig =
  app.store.rigs[named(app.hal, app.store, name)]

proc all_whole(app: IoApp): bool =
  ## Every rig the store lists has the stream its commit says.
  for r in app.store.rigs:
    if not stream_whole(app.hal, app.store, r): return false
  true

proc rig_frames(item: seq[uint8], replace = 0'u32): seq[seq[uint8]] =
  ## A saved rig's upload (target 5, deflated): BEGIN with the rig it may replace.
  result = host_frames(TARGET_SAVED_RIG, deflated(item))
  var f: Frame
  do_assert decode(result[0], f)
  f.body.put_num(replace, 5)
  result[0] = encode(f)

proc send_all(app: var IoApp, frames: seq[seq[uint8]]): seq[Frame] =
  for fr in frames: result.add app.send(fr)

proc read_all(app: var IoApp, target: uint8, rig = 0'u32): tuple[bytes: seq[uint8], nak: int] =
  var off = 0
  while true:
    let r = app.send(read_frame(target, off, rig = rig)).reply_of
    if r.cmd == CMD_NAK: return (@[], int(r.body[0]))
    let total = int(get_num(r.body, 3, 3))
    let got = unpack7(r.body.to_open_array(6, r.body.len - 1))
    result.bytes.add got
    off += got.len
    if got.len == 0 or off >= total: return

proc read_rig(app: var IoApp, serial: int): tuple[bytes: seq[uint8], nak: int] =
  ## READ of target 5: its stream, inflated (as the editor does).
  let r = app.read_all(TARGET_SAVED_RIG, uint32(serial))
  if r.nak != 0: return r
  (inflated(r.bytes, BUNDLE_MAX).data, 0)

proc clear_rig(serial: int, sq = 9'u8): seq[uint8] =
  var b = @[TARGET_SAVED_RIG]
  b.put_num(uint32(serial), 5)
  encode(Frame(cmd: CMD_CLEAR, seq: sq, body: b))

proc rig_list(app: var IoApp): tuple[count, room, total: int, rigs: seq[tuple[serial: int, name, id: string, edited: bool, len: int]]] =
  ## RIGS, every page of it.
  var start = 0'u32
  while true:
    var q: seq[uint8]
    q.put_num(start, 5)
    let r = app.send(connect_frame(CMD_RIGS, q)).reply_of
    do_assert r.cmd == CMD_RIG_LIST
    let b = r.body
    result.count = int(get_num(b, 0, 2))
    result.room = int(get_num(b, 2, 5))
    result.total = int(get_num(b, 7, 5))
    start = get_num(b, 12, 5)
    var i = 17
    while i < b.len:
      let serial = int(get_num(b, i, 5))
      let edited = b[i + 15] == 1
      let len = int(get_num(b, i + 16, 3))
      i += 5 + 5 + 5 + 1 + 3
      var texts: array[2, string]
      for t in 0 .. 1:
        let n = int(b[i])
        let packed = n + (n + 6) div 7
        for c in unpack7(b.to_open_array(i + 1, i + packed)): texts[t].add char(c)
        i += 1 + packed
      result.rigs.add (serial, texts[0], texts[1], edited, len)
    if start == 0: return

proc fill(app: var IoApp, noise = 5000): int =
  ## Rigs saved until there's no room (each its own name, two sectors deflated
  ## unless `noise` says otherwise): how many.
  while true:
    app.big_rig("Fill " & $result, noise)
    if app.save_rig() != RN_SAVED: return
    inc result

proc cut_each(setup: proc (app: var IoApp), act: proc (app: var IoApp),
              after: proc (app: IoApp)) =
  ## `act` cut short before each of its flash operations in turn (and not at all).
  var app = fresh_app()
  setup(app)
  sim_rigs_ops = 0
  act(app)
  let ops = sim_rigs_ops
  check ops >= 1
  for cut in 0 .. ops:
    app = fresh_app()
    setup(app)
    sim_rigs_ops_left = cut
    act(app)
    sim_rigs_power_on()
    let b = booted(STD10, clovis_comet())
    check b.all_whole                                # nothing half there is listed
    after(b)

suite "saved rigs: the store (rig_store.nim)":
  test "a rig saved is listed by name, whole; saved again under its name, replaced":
    var app = fresh_app()
    check app.saved.len == 0 and app.store.free == RIGS_SECTORS and app.store.sectors == RIGS_SECTORS
    app.named_rig("Band", 11)
    check app.save_rig() == RN_SAVED
    app.named_rig("Acoustic", 12)
    check app.save_rig() == RN_SAVED
    check app.names == @["Acoustic", "Band"]           # by name
    app.named_rig("band", 13)                          # (names are told apart by case)
    check app.save_rig() == RN_SAVED
    check app.names == @["Acoustic", "Band", "band"]   # (by name whatever the case, then capitals first)
    app.named_rig("Band", 14)
    let was = app.serial_of("Band")
    check app.save_rig() == RN_SAVED                   # replaced: written anew, the old one deleted
    check app.names == @["Acoustic", "Band", "band"] and app.saved.len == 3
    check app.serial_of("Band") > was and app.all_whole
    check app.store.free == RIGS_SECTORS - 3                    # (a Clovis Comet deflated: a sector)
    check booted(STD10, clovis_comet()).names == app.names   # (as flash has them, after a restart)

  test "sectors from the top down; one rig bigger than a sector takes several":
    var app = fresh_app()
    app.named_rig("One")
    check app.save_rig() == RN_SAVED
    check app.rig_of("One").at div SECTOR_LEN == (LIVE_OFFSET - SECTOR_LEN) div SECTOR_LEN
    app.big_rig("Big", 6000)                           # (noise: about 6.4 KB deflated)
    check app.save_rig() == RN_SAVED
    let big = app.rig_of("Big")
    check big.parts == 2
    let s = part_sectors(app.hal, app.store, big)
    check s == @[LIVE_OFFSET - 2 * SECTOR_LEN, LIVE_OFFSET - 3 * SECTOR_LEN]
    check app.store.free == RIGS_SECTORS - 3 and app.all_whole
    check app.load_rig(int(big.serial)) == RN_LOADED
    check app.engine.config.advanced_src.len == 6000

  test "past 2 MB on a bigger chip: the top first, then the region below the kept state":
    var app = fresh_app(0x400000)                      # a 4 MB chip
    check app.store.sectors == RIGS_SECTORS + 512 and app.store.free == RIGS_SECTORS + 512
    app.named_rig("Top")
    check app.save_rig() == RN_SAVED
    check app.rig_of("Top").at div SECTOR_LEN == (0x400000'u32 - SECTOR_LEN) div SECTOR_LEN
    proc lowest(app: IoApp): uint32 =
      result = 0xFFFFFFFF'u32
      for r in app.saved:
        for s in part_sectors(app.hal, app.store, r): result = min(result, s)
    for k in 0 ..< 100:
      app.big_rig("Next " & $k, 9000)                  # (three sectors each)
      check app.save_rig() == RN_SAVED
    check app.lowest >= FLASH_MIN                      # all past 2 MB yet...
    check app.lowest == 0x400000'u32 - uint32(app.store.sectors - app.store.free) * SECTOR_LEN
    let n = app.fill(9000)
    check app.saved.len == 101 + n and app.store.free < 3
    check app.lowest == RIGS_OFFSET + uint32(app.store.free) * SECTOR_LEN   # ...then down to just above slot B
    check booted(STD10, clovis_comet()).saved.len == app.saved.len and app.all_whole

  test "full: a new name has no room; one of a saved name goes over it (the old one first)":
    var app = fresh_app()
    let n = app.fill()
    check n == RIGS_SECTORS div 2 and app.store.free == 0   # (two sectors a rig)
    app.named_rig("One more")
    check app.save_rig() == RN_FULL
    let was = app.serial_of("Fill 5")
    app.big_rig("Fill 5", 600)
    check app.save_rig() == RN_SAVED
    check app.serial_of("Fill 5") > was and app.saved.len == n and app.all_whole

  test "delete: that one (and any older copy of its name) is gone, the rest stay":
    var app = fresh_app()
    for n in ["A", "B", "C"]:
      app.named_rig(n)
      check app.save_rig() == RN_SAVED
    let free = app.store.free
    check app.delete_rig(app.serial_of("B"))
    check app.names == @["A", "C"] and app.all_whole and app.store.free == free + 1
    check not app.delete_rig(app.serial_of("B"))       # (not there)
    check booted(STD10, clovis_comet()).names == @["A", "C"]

  test "serials count up, never one flash still has (a save cut short included)":
    var app = fresh_app()
    app.named_rig("A")
    discard app.save_rig()
    let a = app.serial_of("A")
    sim_rigs_ops_left = 2                              # cut after its part's written
    app.named_rig("B")
    discard app.save_rig()
    sim_rigs_power_on()
    var after = booted(STD10, clovis_comet())
    check after.names == @["A"] and after.store.next_serial > uint32(a + 1)
    after.named_rig("C")
    check after.save_rig() == RN_SAVED and after.serial_of("C") > a + 1

  test "a power cut at any point of a save leaves the old rig or the new, whole":
    var app = fresh_app()
    app.named_rig("Live", 20)
    let old_fp = app.rig_fp
    app.named_rig("Live", 21)
    let new_fp = app.rig_fp
    cut_each(
      proc (app: var IoApp) =
        app.named_rig("Keep")
        discard app.save_rig()
        app.named_rig("Live", 20)
        discard app.save_rig(),
      proc (app: var IoApp) =
        app.named_rig("Live", 21)
        discard app.save_rig(),
      proc (app: IoApp) =
        check app.names == @["Keep", "Live"]
        check app.rig_of("Live").fingerprint in [old_fp, new_fp])

  test "a power cut while saving a new one: it's there whole, or not at all":
    cut_each(
      proc (app: var IoApp) =
        app.named_rig("Keep")
        discard app.save_rig(),
      proc (app: var IoApp) =
        app.big_rig("New", 9000)                       # (three parts)
        discard app.save_rig(),
      proc (app: IoApp) =
        check app.names in [@["Keep"], @["Keep", "New"]])

  test "a power cut while saving over a rig when full (the old one goes first): that name whole or gone":
    var kept: int
    cut_each(
      proc (app: var IoApp) =
        kept = app.fill(),
      proc (app: var IoApp) =
        app.big_rig("Fill 3", 600)
        discard app.save_rig(),
      proc (app: IoApp) =
        check app.saved.len in kept - 1 .. kept
        for k in 0 ..< kept:
          if k != 3: check app.serial_of("Fill " & $k) >= 0)

  test "a power cut while deleting: it's there or it's gone, and the rest stay":
    cut_each(
      proc (app: var IoApp) =
        for n in ["A", "B", "C"]:
          app.named_rig(n)
          discard app.save_rig(),
      proc (app: var IoApp) = discard app.delete_rig(app.serial_of("B")),
      proc (app: IoApp) =
        check app.names in [@["A", "B", "C"], @["A", "C"]])

  test "a torn commit, a damaged stream: not listed, or not loaded":
    var app = fresh_app()
    app.named_rig("Torn")
    check app.save_rig() == RN_SAVED
    let at = int(app.rig_of("Torn").at - SIM_RIGS_AT)
    sim_rigs[at + 37] = 0x00                           # a byte of its commit (its name) gone
    check booted(STD10, clovis_comet()).saved.len == 0
    app = fresh_app()
    app.named_rig("Damaged")
    check app.save_rig() == RN_SAVED
    let r = app.rig_of("Damaged")
    let s = int(part_sectors(app.hal, app.store, r)[0] - SIM_RIGS_AT)
    sim_rigs[s + 100] = sim_rigs[s + 100] xor 0xFF
    check not app.all_whole
    app.named_rig("Playing")
    let before = app.engine.config
    check app.load_rig(int(r.serial)) == RN_NOT_LOADED
    check app.engine.config == before                  # the rig it plays, untouched

suite "saved rigs: Load (and its program)":
  test "a rig with a program, saved, then loaded over another: both back; the pedal's own stay":
    var app = fresh_app()
    let up = demo_upload()
    for fr in host_frames(TARGET_CONFIG, up.config): discard app.send(fr)
    for fr in host_frames(TARGET_RULES, up.program): discard app.send(fr)
    check app.rules_on
    app.engine.config.system.name = "Demo"
    app.engine.config.system.rig_id = "demo-id"
    app.rig_fp = rig_fingerprint(app.engine.config)
    var saved_rig = app.engine.config
    saved_rig.advanced_src = app.engine.config.advanced_src   # (its own: the one in flash is written over)
    check app.save_rig() == RN_SAVED
    let serial = app.serial_of("Demo")
    let i = info(app.hal, app.rig_of("Demo"))
    check i.raw_len == 4 + i.config_len + up.program.len and i.id == "demo-id" and i.name == "Demo"
    # Another rig, and the pedal's own settings changed meanwhile.
    new_rig(app.engine.config)
    app.engine.config.system.brightness = 33
    app.engine.config.expression[0].cal_min = 7
    check app.load_rig(serial) == RN_LOADED
    check same_rig(app.engine.config, saved_rig)
    check app.engine.config.system.rig_id == "demo-id" and app.engine.config.system.name == "Demo"
    check app.engine.config.system.brightness == 33 and app.engine.config.expression[0].cal_min == 7
    check app.rules_on                                  # its program, back with it
    let (data, n) = app.hal.rules_load()
    check n == up.program.len and data.to_open_array(0, n - 1) == up.program
    check app.hal.flash_load().len > 0                  # saved as the rig it plays

  test "a rig without a program loads without one (the old program goes)":
    var app = fresh_app()
    let up = demo_upload()
    app.named_rig("Plain", 30)
    check app.save_rig() == RN_SAVED
    for fr in host_frames(TARGET_CONFIG, up.config): discard app.send(fr)
    for fr in host_frames(TARGET_RULES, up.program): discard app.send(fr)
    check app.rules_on
    check app.load_rig(app.serial_of("Plain")) == RN_LOADED
    check not app.rules_on and app.hal.rules_load().len == 0
    check app.engine.config.switches[0].cc == 30

  test "a program that isn't the rig's isn't saved with it":
    var app = fresh_app()
    let up = demo_upload()
    for fr in host_frames(TARGET_RULES, up.program): discard app.send(fr)   # no config for it
    app.named_rig("Stale")
    check app.save_rig() == RN_SAVED
    let i = info(app.hal, app.rig_of("Stale"))
    check i.raw_len == 4 + i.config_len

suite "saved rigs: the rig it plays keeps its saved copy up to date when another takes its place":
  proc kept_rig(app: var IoApp, name, id: string, cc = 7) =
    ## A rig of an id, played and saved.
    app.named_rig(name, cc)
    app.engine.config.system.rig_id = id
    app.rig_fp = rig_fingerprint(app.engine.config)
    check app.save_rig() == RN_SAVED

  proc edited(app: var IoApp, cc: int) =
    ## An edit on the pedal (its menus).
    app.engine.config.switches[0].cc = uint8(cc)
    app.engine.config.system.rig_edited = true
    app.rig_fp = rig_fingerprint(app.engine.config)

  proc ids(app: IoApp, id: string): seq[SavedRig] =
    for r in app.store.rigs:
      if info(app.hal, r).id == id: result.add r

  test "Load rig: the one it played, edited on the pedal, is saved again first (one copy, edited)":
    var app = fresh_app()
    app.kept_rig("B", "b-id", 30)
    app.kept_rig("A", "a-id", 20)
    app.edited(21)
    let fp = app.rig_fp
    check app.load_rig(app.serial_of("B")) == RN_LOADED
    check app.engine.config.system.rig_id == "b-id"
    let a = app.ids("a-id")
    check a.len == 1 and a[0].fingerprint == fp and info(app.hal, a[0]).edited and app.all_whole
    check app.load_rig(app.serial_of("A")) == RN_LOADED
    check app.engine.config.switches[0].cc == 21 and app.engine.config.system.rig_edited

  test "...nothing written when its copy is as it is, or it has none; Load rig on its own copy goes back to it":
    var app = fresh_app()
    app.kept_rig("B", "b-id", 30)
    app.kept_rig("A", "a-id", 20)
    let a = app.serial_of("A")
    sim_rigs_ops = 0
    check app.load_rig(app.serial_of("B")) == RN_LOADED
    check sim_rigs_ops == 0 and app.serial_of("A") == a           # (unchanged: not written again)
    app.named_rig("Unsaved", 40)                                   # (a rig with no copy)
    app.engine.config.system.rig_id = "u-id"
    app.rig_fp = rig_fingerprint(app.engine.config)
    check app.load_rig(app.serial_of("B")) == RN_LOADED
    check app.ids("u-id").len == 0 and sim_rigs_ops == 0
    app.edited(31)                                                 # B edited, then B loaded: back as it was saved
    check app.load_rig(app.serial_of("B")) == RN_LOADED
    check app.engine.config.switches[0].cc == 30 and app.ids("b-id")[0].fingerprint == app.rig_fp

  test "...renamed on the pedal: saved under its new name, the old name's copy gone (a rig is its id)":
    var app = fresh_app()
    app.kept_rig("B", "b-id", 30)
    app.kept_rig("A", "a-id", 20)
    app.engine.config.system.name = "A two"
    app.edited(22)
    check app.load_rig(app.serial_of("B")) == RN_LOADED
    check app.names == @["A two", "B"] and app.ids("a-id").len == 1

  test "...another saved rig with its name (another id) is never written over: its copy stays as it was":
    var app = fresh_app()
    app.kept_rig("Other", "o-id", 50)
    app.kept_rig("B", "b-id", 30)
    app.kept_rig("A", "a-id", 20)
    let was = app.ids("a-id")[0].fingerprint
    app.engine.config.system.name = "Other"                       # renamed on the pedal to Other's name
    app.edited(23)
    check app.load_rig(app.serial_of("B")) == RN_LOADED
    check app.ids("o-id").len == 1 and app.ids("a-id").len == 1 and app.ids("a-id")[0].fingerprint == was

  test "...a rig with no id: its copy is the one of its name":
    var app = fresh_app()
    app.kept_rig("B", "b-id", 30)
    app.named_rig("Plain", 20)
    check app.save_rig() == RN_SAVED
    app.edited(24)
    let fp = app.rig_fp
    check app.load_rig(app.serial_of("B")) == RN_LOADED
    check app.rig_of("Plain").fingerprint == fp and app.saved.len == 2

  test "...no room for both: the old copy goes first only if that makes room":
    var app = fresh_app()
    app.kept_rig("B", "b-id", 30)
    app.big_rig("A", 600)
    app.engine.config.system.rig_id = "a-id"
    app.rig_fp = rig_fingerprint(app.engine.config)
    check app.save_rig() == RN_SAVED
    let a_parts = app.rig_of("A").parts
    discard app.fill()
    check app.load_rig(app.serial_of("A")) == RN_LOADED            # (playing A again: Fill n has no copy)
    app.edited(25)                                                 # a little different: it fits where it was
    let fp = app.rig_fp
    check app.load_rig(app.serial_of("B")) == RN_LOADED
    check app.ids("a-id").len == 1 and app.ids("a-id")[0].fingerprint == fp
    # Much bigger than its copy, with no room: the copy stays as it was (never lost for nothing).
    check app.load_rig(app.serial_of("A")) == RN_LOADED
    var s = ""
    for k in 0 ..< 14000: s.add char(rand(25) + ord('a'))
    app.engine.config.advanced_src = s
    app.edited(26)
    check app.store.free + a_parts < 3                             # (it deflates to three parts or so)
    check app.load_rig(app.serial_of("B")) == RN_LOADED
    check app.ids("a-id").len == 1 and app.ids("a-id")[0].fingerprint == fp

  test "an editor's rig of another id: the one it played keeps its copy up to date; of the same id, nothing's saved":
    var app = fresh_app()
    app.kept_rig("A", "a-id", 20)
    app.edited(27)
    let fp = app.rig_fp
    var c = default_config()
    c.system.name = "From editor"
    c.system.rig_id = "a-id"                                       # the same rig, changed there: an edit, no save
    sim_rigs_ops = 0
    for fr in host_frames(TARGET_CONFIG, config_blob(c).to_bytes): discard app.send(fr)
    check app.engine.config.system.name == "From editor" and sim_rigs_ops == 0
    check app.ids("a-id")[0].fingerprint != app.rig_fp
    app.edited(28)                                                 # (then edited on the pedal)
    let now = app.rig_fp
    c.system.rig_id = "e-id"                                       # another rig: A saved first
    for fr in host_frames(TARGET_CONFIG, config_blob(c).to_bytes): discard app.send(fr)
    check app.engine.config.system.rig_id == "e-id"
    check app.ids("a-id").len == 1 and app.ids("a-id")[0].fingerprint == now and now != fp and app.all_whole

  test "New rig: the one it played saved first; the new one a rig of its own (a new id, never synced)":
    var app = fresh_app()
    app.kept_rig("A", "a-id", 20)
    app.edited(28)
    let fp = app.rig_fp
    app.engine.config.system.brightness = 33
    app.new_rig_here()
    check app.ids("a-id")[0].fingerprint == fp
    template sys: untyped = app.engine.config.system
    check same_rig(app.engine.config, factory_rig()) and sys.brightness == 33
    check sys.rig_id.len == 16 and sys.rig_id.all_it(it in HexDigits and it notin 'A' .. 'F') and
          sys.rig_id != "a-id" and sys.rig_version == 0 and not sys.rig_edited
    let first = sys.rig_id
    app.later(5)
    app.new_rig_here()                                             # again: the one before has no copy, so none
    check sys.rig_id != first and app.saved.len == 1

  test "a power cut at any point of that save: its copy old or new, whole, and the rest stay":
    var old_fp, new_fp: uint32
    cut_each(
      proc (app: var IoApp) =
        app.kept_rig("B", "b-id", 30)
        app.kept_rig("A", "a-id", 20)
        old_fp = app.rig_fp
        app.edited(29)
        new_fp = app.rig_fp,
      proc (app: var IoApp) = discard app.load_rig(app.serial_of("B")),
      proc (app: IoApp) =
        check app.names == @["A", "B"]
        check app.rig_of("A").fingerprint in [old_fp, new_fp])

  test "...and when there's room only once the old copy goes: its copy whole or gone, the rest stay":
    var kept: int
    cut_each(
      proc (app: var IoApp) =
        app.kept_rig("B", "b-id", 30)
        kept = app.fill()
        app.big_rig("Fill 3", 600)                                 # (playing Fill 3, edited: bigger)
        app.engine.config.system.rig_edited = true
        app.rig_fp = rig_fingerprint(app.engine.config),
      proc (app: var IoApp) = discard app.load_rig(app.serial_of("B")),
      proc (app: IoApp) =
        check app.names.len in kept .. kept + 1                    # (cut after the new one: both, the newer listed)
        check app.serial_of("B") > 0
        for k in 0 ..< kept:
          if k != 3: check app.serial_of("Fill " & $k) >= 0)

suite "saved rigs: the pedal's menus, end to end":
  test "Setup > Rig > Save rig, then Load rig > a rig > Load, then Delete":
    var app = fresh_app()
    var ui = UiApp.init(STD10, app.engine.config)
    block:                       # what earlier tests left between the cores
      var ev: InputEvent
      while take_input(ev): discard
      var e: LogEntry
      while take_log(e): discard
      var c: Config
      discard take_uploaded_config(c)
    app.both_cores(ui)
    check ui.ui.keeps_rigs and ui.ui.saved.len == 0 and ui.ui.saved_room
    proc pick(ui: var UiApp, act: ItemAct) =
      ui.ui.sel = ui.ui.item_row(ui.view.config, act)
      ui.ui.click(ui.view.config)
    ui.ui.stack = @[NavEntry(screen: SC_MAIN), NavEntry(screen: SC_SETUP), NavEntry(screen: SC_RIG)]
    ui.view.config.system.name = "Gig"                  # (the editor names it; here, by hand)
    ui.pick(AC_RIG_SAVE)                                # a new name: saved at once
    check ui.ui.screen == SC_MAIN
    app.both_cores(ui); app.both_cores(ui)
    check app.names == @["Gig"] and app.engine.config.system.name == "Gig"
    check ui.ui.saved.len == 1 and ui.ui.saved[0].name == "Gig" and ui.ui.saved_as == app.serial_of("Gig")
    check ui.ui.notice == "Rig saved\nGig"
    # Another rig on the pedal (New rig), then Load rig brings Gig back.
    ui.ui.stack = @[NavEntry(screen: SC_MAIN), NavEntry(screen: SC_SETUP), NavEntry(screen: SC_RIG)]
    ui.pick(AC_RIG_NEW)
    ui.ui.confirm_sel = 0          # (No is chosen first)
    ui.ui.click(ui.view.config)                         # Yes
    app.both_cores(ui, 60); app.both_cores(ui)
    check app.engine.config.system.name == clovis_comet().system.name
    ui.ui.stack = @[NavEntry(screen: SC_MAIN), NavEntry(screen: SC_SETUP), NavEntry(screen: SC_RIG)]
    ui.pick(AC_RIG_LOAD)
    check ui.ui.screen == SC_SAVED_RIGS
    ui.ui.sel = 0
    ui.ui.click(ui.view.config)                         # Gig
    ui.pick(AC_SAVED_LOAD)
    ui.ui.confirm_sel = 0          # (No is chosen first)
    ui.ui.click(ui.view.config)                         # Yes
    app.both_cores(ui); app.both_cores(ui)
    check app.engine.config.system.name == "Gig" and ui.view.config.system.name == "Gig"
    check ui.ui.notice == "Rig loaded\nGig"
    # Delete it from the list.
    ui.ui.stack = @[NavEntry(screen: SC_MAIN), NavEntry(screen: SC_SETUP), NavEntry(screen: SC_RIG),
                    NavEntry(screen: SC_SAVED_RIGS)]
    ui.ui.click(ui.view.config)
    ui.pick(AC_SAVED_DELETE)
    ui.ui.confirm_sel = 0          # (No is chosen first)
    ui.ui.click(ui.view.config)                         # Yes
    check ui.ui.screen == SC_SAVED_RIGS
    app.both_cores(ui); app.both_cores(ui)
    check app.saved.len == 0 and ui.ui.saved.len == 0

  test "a name too long to list whole is cut, and ends in ...":
    var app = fresh_app()
    app.named_rig("The Sunday evening worship band rig", 0)
    check app.save_rig() == RN_SAVED
    app.named_rig("Exactly twenty-three ch", 1)               # (as much as is listed: whole)
    check app.save_rig() == RN_SAVED
    var ui = UiApp.init(STD10, app.engine.config)
    app.both_cores(ui); app.both_cores(ui)
    check ui.ui.saved.len == 2
    check ui.ui.saved[0].name == "Exactly twenty-three ch"
    check ui.ui.saved[1].name == "The Sunday evening w..."

  test "Load rig lists the first SAVED_MAX by name, and says how many more":
    var app = fresh_app()
    for k in 0 ..< SAVED_MAX + 3:
      app.named_rig("Rig " & align($k, 2, '0'), k)
      check app.save_rig() == RN_SAVED
    var ui = UiApp.init(STD10, app.engine.config)
    app.both_cores(ui); app.both_cores(ui)
    check ui.ui.saved.len == SAVED_MAX and ui.ui.saved_more == 3
    check ui.ui.saved[0].name == "Rig 00" and ui.ui.saved[^1].name == "Rig " & $(SAVED_MAX - 1)
    ui.ui.stack = @[NavEntry(screen: SC_MAIN), NavEntry(screen: SC_SETUP), NavEntry(screen: SC_RIG),
                    NavEntry(screen: SC_SAVED_RIGS)]
    var labels: seq[string]
    for it in ui.ui.items(ui.view.config): labels.add it.label
    check labels[SAVED_MAX] == "And 3 more:" and labels.len == SAVED_MAX + 2   # (no demo rigs after them)

suite "saved rigs over SysEx (SYSEX.md, protocol 14)":
  test "INFO says the layout and that it keeps rigs; a firmware as target 4 is refused":
    var app = fresh_app()
    let r = app.send(encode(Frame(cmd: CMD_HELLO, seq: 3))).reply_of
    let i = decode_info(r.body)
    check i.protocol >= 13 and i.layout == 2 and i.saved_rigs and i.can_update
    var b = @[4'u8]
    b.put_num(1000, 5)
    b.put_num(0, 5)
    check app.send(encode(Frame(cmd: CMD_BEGIN, seq: 4, body: b))).reply_of.body[0] == uint8(ord(SE_TARGET))

  test "RIGS lists them by serial; READ of 5 gives one's stream (deflated); CLEAR of 5 deletes it":
    var app = fresh_app()
    app.named_rig("Band", 11)
    app.engine.config.system.rig_id = "band-id"
    check app.save_rig() == RN_SAVED
    app.named_rig("Solo", 12)
    app.engine.config.system.rig_edited = true
    check app.save_rig() == RN_SAVED
    let l = app.rig_list
    check l.count == 2 and l.rigs.len == 2 and l.total == RIGS_SECTORS * 4096 and l.room == (RIGS_SECTORS - 2) * 4096
    check l.rigs[0].serial < l.rigs[1].serial
    var band, solo: int
    for e in l.rigs:
      if e.name == "Band": band = e.serial
      if e.name == "Solo": solo = e.serial
    check band == app.serial_of("Band") and solo == app.serial_of("Solo")
    for e in l.rigs:
      if e.name == "Band": check e.id == "band-id" and not e.edited and e.len == info(app.hal, app.rig_of("Band")).stored_len
      if e.name == "Solo": check e.edited
    let got = app.read_rig(band)
    var c = clovis_comet()
    c.system.name = "Band"
    c.switches[0].cc = 11
    c.system.rig_id = "band-id"
    var want = rig_part(c)
    want.system.keep_sync_fields(c.system)
    check got.bytes == bundle_of(want)
    check app.read_rig(solo + 1000).nak == ord(SE_TARGET)            # (no such rig)
    check app.send(clear_rig(band)).reply_of.cmd == CMD_ACK
    check app.names == @["Solo"]
    check app.send(clear_rig(band)).reply_of.cmd == CMD_ACK   # (the same again: its answer again)
    check app.send(clear_rig(band, 10)).reply_of.body[0] == uint8(ord(SE_TARGET))

  test "RIGS in pages: a frame each, from the serial it says":
    var app = fresh_app()
    for k in 0 ..< 30:
      app.named_rig("A rig with a long name, number " & $k, k)
      app.engine.config.system.rig_id = "id-" & $k & "-0123456789abcdef"
      check app.save_rig() == RN_SAVED
    let l = app.rig_list
    check l.count == 30 and l.rigs.len == 30
    for k in 1 ..< 30: check l.rigs[k].serial > l.rigs[k - 1].serial

  test "a rig sent (target 5, deflated) is kept under its name; one of a saved name replaces it":
    var app = fresh_app()
    var c = default_config()
    c.system.name = "From editor"
    c.system.rig_id = "ed-1"
    let up = demo_upload()
    let r = app.send_all(rig_frames(bundle_of(c, up.program)))
    check r[^1].cmd == CMD_ACK
    let serial = int(get_num(r[^1].body, 1, 5))
    check app.serial_of("From editor") == serial and app.all_whole
    let i = info(app.hal, app.rig_of("From editor"))
    check i.id == "ed-1" and not i.edited
    check i.version == i.fingerprint                    # (as an upload: the version the editor sent)
    check app.read_rig(serial).bytes == bundle_of(c, up.program)
    check app.load_rig(serial) == RN_LOADED
    check app.engine.config.system.rig_id == "ed-1" and not app.engine.config.system.rig_edited
    check app.engine.config.system.rig_version == app.rig_fp
    c.switches[0].cc = 55                               # again, changed: replaced
    check app.send_all(rig_frames(bundle_of(c)))[^1].cmd == CMD_ACK
    check app.names == @["From editor"] and app.saved.len == 1
    check app.load_rig(app.serial_of("From editor")) == RN_LOADED
    check app.engine.config.switches[0].cc == 55

  test "refused: a broken config (its sectors free again), no room (unless it replaces one)":
    var app = fresh_app()
    var bad = bundle_of(default_config())
    bad[10] = bad[10] xor 0x55                          # its config's CRC won't hold
    let r = app.send_all(rig_frames(bad))
    check r[^1].cmd == CMD_NAK and r[^1].body[0] == uint8(ord(SE_INVALID))
    check app.saved.len == 0 and app.store.free == RIGS_SECTORS
    let n = app.fill()
    var c = default_config()
    c.system.name = "New"
    let full = app.send_all(rig_frames(bundle_of(c)))
    check full[0].cmd == CMD_NAK and full[0].body[0] == uint8(ord(SE_FULL))
    let over = uint32(app.serial_of("Fill 2"))
    let ok = app.send_all(rig_frames(bundle_of(c), replace = over))
    check ok[^1].cmd == CMD_ACK
    check app.serial_of("New") > 0 and app.serial_of("Fill 2") < 0 and app.saved.len == n

  test "on an 8 MB chip: one sent goes in its top sector":
    var app = fresh_app(0x800000)
    var c = default_config()
    c.system.name = "Top"
    let up = demo_upload()
    let r = app.send_all(rig_frames(bundle_of(c, up.program)))
    check r[^1].cmd == CMD_ACK
    check app.rig_of("Top").at div SECTOR_LEN == (0x800000'u32 - SECTOR_LEN) div SECTOR_LEN
    check app.read_rig(app.serial_of("Top")).bytes == bundle_of(c, up.program)

suite "saved rigs: room made for bigger firmware slots (SYSEX-DFU.md, \"Growing the slots\")":
  const BELOW = 0x170000'u32         # B's end with 704 KB slots

  proc rigs_low(app: var IoApp): int =
    ## The store filled from the top, then rigs deleted from the top: those left
    ## reach down to the floor. How many are kept.
    let n = app.fill()
    for k in 0 ..< 40:                               # (the first saved are the highest)
      discard app.delete_rig(app.serial_of("Fill " & $k))
    n - 40

  proc fingerprints(app: IoApp): seq[uint32] =
    for r in listed(app.hal, app.store): result.add r.fingerprint

  proc make_all_room(app: var IoApp, below = BELOW): RoomStatus =
    for _ in 0 .. 100:
      result = make_room(app.hal, app.store, below).status
      if result != RS_MORE: return

  test "rigs below a point moved up, each still whole and loadable, the rest left":
    var app = fresh_app()
    let kept = app.rigs_low()
    let fps = app.fingerprints
    check lowest_used(app.hal, app.store) < BELOW and in_the_way(app.hal, app.store, BELOW).len > 4
    let (need, free) = room_needed(app.hal, app.store, BELOW)
    check need <= free
    let first = make_room(app.hal, app.store, BELOW)
    check first.status == RS_MORE and first.left > 0          # (four a call)
    check app.make_all_room() == RS_DONE
    check lowest_used(app.hal, app.store) >= BELOW and in_the_way(app.hal, app.store, BELOW).len == 0
    check app.saved.len == kept and app.fingerprints == fps and app.all_whole
    for r in app.saved: check app.load_rig(int(r.serial)) == RN_LOADED
    check make_room(app.hal, app.store, BELOW) == (RS_DONE, 0)   # (again: nothing to do)

  test "not enough room above: refused before anything moves":
    var app = fresh_app()
    discard app.fill()                                         # (no sector free)
    let before = sim_rigs
    let r = make_room(app.hal, app.store, BELOW)
    check r.status == RS_NO_ROOM and r.left > 0 and sim_rigs == before
    check make_room(app.hal, app.store, LIVE_OFFSET + SECTOR_LEN).status == RS_NO_ROOM

  test "a power cut at each flash operation: every rig whole, there once, and made room for after":
    var app = fresh_app()
    let kept = app.rigs_low()
    let names = app.names
    let fps = app.fingerprints
    const LOW = RIGS_OFFSET + 6 * SECTOR_LEN                 # (three rigs in the way: each cut is a whole run)
    let snap = sim_rigs                                       # (the same store each time)
    sim_rigs_ops = 0
    check app.make_all_room(LOW) == RS_DONE
    let ops = sim_rigs_ops
    check ops > 30
    for cut in 0 .. ops:
      sim_rigs = snap
      var a = booted(STD10, clovis_comet())
      sim_rigs_ops_left = cut
      discard a.make_all_room(LOW)
      sim_rigs_power_on()
      var b = booted(STD10, clovis_comet())
      check b.all_whole and b.names == names                  # each there, whole (a copy cut short isn't)
      check b.make_all_room(LOW) == RS_DONE                      # ...and the rest done after
      check b.names == names and b.fingerprints == fps and b.saved.len == kept and b.all_whole
      check lowest_used(b.hal, b.store) >= LOW

  test "slots that shrank (SYSEX-DFU.md, \"Shrinking the slots\"): the floor lowered at boot, every rig kept, what they freed used":
    var app = fresh_app()
    # A pedal on 640 KB slots (B at 0x0B0000), its floor right above them, its store full.
    meta_append(MetaRecord(seq: 1, format: FORMAT, places: v1_places(), floor: V1_RIGS_OFFSET,
                           slot_a_valid: 1, slot_a_len: 1000))
    app = booted(STD10, clovis_comet())
    check app.store.floor == V1_RIGS_OFFSET and app.store.sectors == int((LIVE_OFFSET - V1_RIGS_OFFSET) div SECTOR_LEN)
    let n = app.fill()
    let names = app.names
    check n > 0 and app.store.free < 3 and lowest_used(app.hal, app.store) >= V1_RIGS_OFFSET
    # Updated to smaller slots: on trial, the floor where it was; its first HELLO confirms it,
    # and the floor comes down to just above the slots.
    var m = meta_next(meta_scan())
    m.places = [SlotPlace(at: SLOT_A_OFFSET, size: 0x90000), SlotPlace(at: 0xA0000, size: 0x90000)]
    m.active_slot = app.hal.running_slot
    m.flags = FLAG_TRIAL
    meta_append(m)
    var b = booted(STD10, clovis_comet())
    check b.store.floor == V1_RIGS_OFFSET and b.saved.len == n
    discard b.send(encode(Frame(cmd: CMD_HELLO, seq: 3)))
    check not meta_scan().get.is_trial and meta_scan().get.floor == RIGS_OFFSET
    check b.store.floor == RIGS_OFFSET and b.store.sectors == RIGS_SECTORS
    check b.names == names and b.saved.len == n and b.all_whole
    discard b.fill()                                           # (as many as fit: some over a name kept)
    check b.saved.len > n and lowest_used(b.hal, b.store) < V1_RIGS_OFFSET and b.all_whole
    check booted(STD10, clovis_comet()).saved.len == b.saved.len

  test "ROOM over SysEx: a few at a time, then the floor raised; INFO says it":
    var app = fresh_app()
    discard app.rigs_low()
    var q: seq[uint8]
    q.put_num(BELOW, 5)
    var left = -1
    for _ in 0 .. 50:
      let r = app.send(connect_frame(CMD_ROOM, q)).reply_of
      check r.cmd == CMD_ACK
      left = int(get_num(r.body, 1, 5))
      if left == 0: break
    check left == 0 and app.store.floor == BELOW and store_floor() == BELOW
    let i = decode_info(app.send(encode(Frame(cmd: CMD_HELLO, seq: 3))).reply_of.body)
    check i.floor == BELOW and i.rigs_lowest >= BELOW
    check booted(STD10, clovis_comet()).store.floor == BELOW   # (kept: the slot record says)
    discard app.fill()
    var none: seq[uint8]
    none.put_num(0x190000'u32, 5)
    let r = app.send(connect_frame(CMD_ROOM, none)).reply_of
    check r.cmd == CMD_NAK and r.body[0] == uint8(ord(SE_ROOM))
    flash_sim_reset()

suite "Setup up: the pedal quiet (FIRMWARE-CHANGES 96)":
  test "an expression pedal moved in Setup sends nothing, and after, picks up where it is":
    var app = fresh_app()
    app.engine.config.expression[0].mode = EXP_CONTINUOUS
    app.engine.config.expression[0].advanced = false
    var ui = UiApp.init(STD10, app.engine.config)
    block:
      var ev: InputEvent
      while take_input(ev): discard
      var e: LogEntry
      while take_log(e): discard
    let cc_of = app.engine.config.expression[0].cc
    proc jack_ccs(app: var IoApp): seq[seq[uint8]] =
      for m in app.midi_of():
        if m.len == 3 and (m[0] and 0xF0) == 0xB0 and m[1] == cc_of: result.add m
    app.hal.adc[0] = 20
    for k in 0 ..< 6: app.both_cores(ui)
    discard app.jack_ccs()
    ui.ui.stack = @[NavEntry(screen: SC_MAIN), NavEntry(screen: SC_SETUP)]
    for k in 0 ..< 3: app.both_cores(ui)
    app.hal.adc[0] = 100                                       # moved in Setup
    for k in 0 ..< 6: app.both_cores(ui)
    check app.jack_ccs().len == 0
    ui.ui.stack = @[NavEntry(screen: SC_MAIN)]                 # back home: no jump
    for k in 0 ..< 6: app.both_cores(ui)
    check app.jack_ccs().len == 0
    app.hal.adc[0] = 60                                        # moved again: it sends
    for k in 0 ..< 6: app.both_cores(ui)
    check app.jack_ccs().len > 0
