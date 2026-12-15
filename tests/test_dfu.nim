## Firmware updates (SYSEX-DFU.md) on the host: the slot record, the boot
## decision, receiving into the other slot, the bootloader's flow, the trial,
## and io_core taking a firmware over SysEx. The flash is the in-memory NOR
## model (dfu/flash_region_sim). Included from `tests/test_all.nim`.

import std/[unittest, options, times, monotimes]
import ../src/icaptain/dfu/crc32
import ../src/icaptain/dfu/layout
import ../src/icaptain/dfu/flash_region
import ../src/icaptain/dfu/meta
import ../src/icaptain/dfu/decide
import ../src/icaptain/dfu/receive
import ../src/icaptain/dfu/boot_flow
import ../src/icaptain/[io_core, config_json, boards, presets]
import ../src/icaptain/hal/hal
import ../src/icaptain/sysex/receiver

proc bytes(s: string): seq[uint8] =
  result = newSeq[uint8](s.len)
  for i, c in s: result[i] = uint8(c)

proc pattern(n: int): seq[uint8] =
  ## Deterministic non-trivial image bytes.
  result = newSeq[uint8](n)
  for i in 0 ..< n: result[i] = uint8((i * 37 + 11) and 0xFF)

suite "dfu crc32 (CRC-32/ISO-HDLC)":
  test "known-answer vector 123456789 -> 0xCBF43926":
    check crc32(bytes("123456789")) == 0xCBF43926'u32

  test "empty input is 0":
    var empty: seq[uint8] = @[]
    check crc32(empty) == 0'u32

  test "incremental equals one-shot":
    let whole = bytes("123456789")
    let a = crc32_update(Crc32Init, bytes("1234"))
    let b = crc32_update(a, bytes("56789"))
    check crc32_finish(b) == crc32(whole)

suite "dfu flash_region_sim (NOR model)":
  setup:
    flash_sim_reset()

  test "erase sets a sector to 0xFF":
    # dirty the sector first, then erase it
    region_erase(MetaOffset, SectorLen)
    var zeros = newSeq[uint8](int(PageLen))
    region_program(MetaOffset, zeros)        # all 0x00
    region_erase(MetaOffset, SectorLen)
    let back = flash_sim_peek(MetaOffset, int(SectorLen))
    for b in back: check b == 0xFF'u8

  test "program only clears bits":
    region_erase(MetaOffset, SectorLen)
    var p = newSeq[uint8](int(PageLen))
    for i in 0 ..< p.len: p[i] = 0x0F'u8
    region_program(MetaOffset, p)
    check flash_sim_peek(MetaOffset, 1)[0] == 0x0F'u8
    # a further program can clear more bits (0x0F & 0x03 = 0x03)
    for i in 0 ..< p.len: p[i] = 0x03'u8
    region_program(MetaOffset, p)
    check flash_sim_peek(MetaOffset, 1)[0] == 0x03'u8

  test "program needing a 0->1 without erase trips":
    region_erase(MetaOffset, SectorLen)
    var zeros = newSeq[uint8](int(PageLen))
    region_program(MetaOffset, zeros)        # now all 0x00
    var ones = newSeq[uint8](int(PageLen))
    for i in 0 ..< ones.len: ones[i] = 0xFF'u8
    expect AssertionDefect:
      region_program(MetaOffset, ones)       # 0->1 impossible

  test "alignment assertions fire":
    var page = newSeq[uint8](int(PageLen))
    expect AssertionDefect:                  # erase offset not 4 KB-aligned
      region_erase(MetaOffset + 0x100'u32, SectorLen)
    expect AssertionDefect:                  # erase len not 4 KB-aligned
      region_erase(MetaOffset, 0x100'u32)
    expect AssertionDefect:                  # program offset not page-aligned
      region_program(MetaOffset + 1'u32, page)
    expect AssertionDefect:                  # program len not a multiple of 256
      region_program(MetaOffset, page.toOpenArray(0, 254))

suite "dfu meta (record log)":
  setup:
    flash_sim_reset()

  proc sample(seq_no: uint32): MetaRecord =
    MetaRecord(seq: seq_no, active_slot: 1'u8, flags: FlagTrial,
               slot_a_valid: 1'u8, slot_b_valid: 1'u8,
               slot_a_len: 1234'u32, slot_a_crc: 0xDEADBEEF'u32,
               slot_b_len: 5678'u32, slot_b_crc: 0x0BADF00D'u32, trial_boots: 2'u8)

  test "encode -> decode round-trips":
    let rec = sample(7)
    let dec = meta_decode(meta_encode(rec))
    check dec.isSome
    check dec.get == rec
    check dec.get.is_trial

  test "bad CRC decodes to None":
    var page = meta_encode(sample(7))
    page[20] = page[20] xor 0xFF'u8          # corrupt a covered byte
    check meta_decode(page).isNone

  test "fresh (erased) meta scans to None":
    check meta_scan().isNone

  test "scan picks the highest seq across pages":
    meta_append(sample(1))
    meta_append(sample(5))
    meta_append(sample(3))
    check meta_scan().get.seq == 5'u32

  test "scan ignores a corrupt page":
    meta_append(sample(2))
    # drop a garbage page into the next slot (right magic, wrong CRC)
    var junk = meta_encode(sample(99))
    junk[16] = junk[16] xor 0xAA'u8
    flash_sim_seed(MetaOffset + RecordLen, junk)
    check meta_scan().get.seq == 2'u32

  test "append advances to the next free page":
    meta_append(sample(1))
    check meta_decode(flash_sim_peek(MetaOffset, int(RecordLen))).get.seq == 1'u32
    # page 1 still free
    for b in flash_sim_peek(MetaOffset + RecordLen, int(RecordLen)): check b == 0xFF'u8
    meta_append(sample(2))
    check meta_decode(flash_sim_peek(MetaOffset + RecordLen, int(RecordLen))).get.seq == 2'u32

  test "sector-full erases and carries forward to page 0":
    for s in 1'u32 .. RecordsPerMeta:        # fill all 16 pages
      meta_append(sample(s))
    meta_append(sample(RecordsPerMeta + 1))  # one too many -> erase + page 0
    check meta_scan().get.seq == RecordsPerMeta + 1
    check meta_decode(flash_sim_peek(MetaOffset, int(RecordLen))).get.seq == RecordsPerMeta + 1
    # page 1 is free again (fresh sector)
    for b in flash_sim_peek(MetaOffset + RecordLen, int(RecordLen)): check b == 0xFF'u8

suite "dfu decide_boot (truth table, both active slots)":
  test "active=0 rows":
    # row 1: active good, not trial
    block:
      let d = decide_boot(0, false, 0, true, false)
      check d.action == baBootSlot and d.slot == 0 and not d.bump_trial and not d.write_revert
    # row 2: trial within budget
    block:
      let d = decide_boot(0, true, 0, true, false)
      check d.action == baBootSlot and d.slot == 0 and d.bump_trial and not d.write_revert
    # row 3: trial exhausted, other good -> revert
    block:
      let d = decide_boot(0, true, TrialLimit, true, true)
      check d.action == baRevert and d.slot == 1 and not d.bump_trial and d.write_revert
    # row 4: trial exhausted, no fallback -> keep trying
    block:
      let d = decide_boot(0, true, TrialLimit, true, false)
      check d.action == baBootSlot and d.slot == 0 and d.bump_trial and not d.write_revert
    # row 5: active bad, other good -> revert
    block:
      let d = decide_boot(0, false, 0, false, true)
      check d.action == baRevert and d.slot == 1 and not d.bump_trial and d.write_revert
    # row 6: neither good -> bootsel
    block:
      let d = decide_boot(0, false, 0, false, false)
      check d.action == baBootsel

  test "active=1 rows":
    block:
      let d = decide_boot(1, false, 0, false, true)
      check d.action == baBootSlot and d.slot == 1 and not d.bump_trial and not d.write_revert
    block:
      let d = decide_boot(1, true, 0, false, true)
      check d.action == baBootSlot and d.slot == 1 and d.bump_trial and not d.write_revert
    block:
      let d = decide_boot(1, true, TrialLimit, true, true)
      check d.action == baRevert and d.slot == 0 and not d.bump_trial and d.write_revert
    block:
      let d = decide_boot(1, true, TrialLimit, false, true)
      check d.action == baBootSlot and d.slot == 1 and d.bump_trial and not d.write_revert
    block:
      let d = decide_boot(1, false, 0, true, false)
      check d.action == baRevert and d.slot == 0 and not d.bump_trial and d.write_revert
    block:
      let d = decide_boot(1, false, 0, false, false)
      check d.action == baBootsel

# helpers shared by the receive, boot and trial suites -----------------------------

proc image_for(slot: uint8, n: int, salt = 0): seq[uint8] =
  ## An image linked for `slot`: a stack pointer in SRAM and a reset handler in
  ## the slot, then pattern bytes.
  result = pattern(n)
  for i in 8 ..< n: result[i] = uint8((i * 37 + 11 + salt) and 0xFF)
  let sp = SramEnd
  let reset = XipBase + slot_offset(slot) + 0xF7'u32
  for k in 0 .. 3:
    result[k] = uint8((sp shr (8 * k)) and 0xFF)
    result[4 + k] = uint8((reset shr (8 * k)) and 0xFF)

proc flash_slot(slot: uint8, img: seq[uint8]) =
  var padded = img
  while padded.len mod int(PageLen) != 0: padded.add 0xFF'u8
  region_erase(slot_offset(slot), SlotLen)
  region_program(slot_offset(slot), padded)

proc flashed_by_hand(a, b: seq[uint8]) =
  ## As tools/mkimage.py's image: both slots, A active, both valid.
  flash_sim_reset()
  flash_slot(0, a)
  flash_slot(1, b)
  meta_append(MetaRecord(seq: 1'u32, active_slot: 0'u8,
                         slot_a_valid: 1'u8, slot_a_len: uint32(a.len), slot_a_crc: crc32(a),
                         slot_b_valid: 1'u8, slot_b_len: uint32(b.len), slot_b_crc: crc32(b)))

proc stream(s: var RxSession, img: seq[uint8], chunk = 256): bool =
  var off = 0
  while off < img.len:
    let n = min(chunk, img.len - off)
    if not rx_chunk(s, img.toOpenArray(off, off + n - 1)): return false
    off += n
  true

proc update(running: uint8, img: seq[uint8], chunk = 256): RxStatus =
  var s: RxSession
  if not s.rx_begin(uint32(img.len), crc32(img), running): return rxError
  if not s.stream(img, chunk): return rxError
  s.rx_finish()

const ImgLen = 40_000

suite "dfu receive: into the slot not running, as it comes":
  test "a firmware goes into B, checked, and B's on trial":
    flashed_by_hand(image_for(0, ImgLen), image_for(1, ImgLen))
    let img = image_for(1, ImgLen + 123, salt = 5)
    check update(0, img, chunk = 200) == rxDone
    check flash_sim_peek(SlotBOffset, img.len) == img
    let m = meta_scan().get
    check m.active_slot == 1 and m.is_trial and m.trial_boots == 0
    check m.slot_valid(1) and m.slot_len(1) == uint32(img.len) and m.slot_crc(1) == crc32(img)
    check m.slot_valid(0) and m.slot_crc(0) == crc32(image_for(0, ImgLen))    # A: the fallback

  test "running from B, it goes into A":
    flashed_by_hand(image_for(0, ImgLen), image_for(1, ImgLen))
    var m = meta_next(meta_scan()); m.active_slot = 1; meta_append(m)
    let img = image_for(0, ImgLen, salt = 9)
    check update(1, img) == rxDone
    check meta_scan().get.active_slot == 0 and flash_sim_peek(SlotAOffset, img.len) == img

  test "BEGIN marks the slot invalid first: a transfer cut short leaves it unbootable, A running":
    flashed_by_hand(image_for(0, ImgLen), image_for(1, ImgLen))
    let img = image_for(1, ImgLen, salt = 3)
    var s: RxSession
    check s.rx_begin(uint32(img.len), crc32(img), 0)
    check s.rx_chunk(img.toOpenArray(0, 9999))      # ...and the cable's pulled
    let m = meta_scan().get
    check m.active_slot == 0 and not m.is_trial and not m.slot_valid(1) and m.slot_valid(0)
    check boot_plan().slot == 0'u8                  # it starts the old one

  test "erased as it goes: only the sectors reached":
    flashed_by_hand(image_for(0, ImgLen), image_for(1, ImgLen))
    let img = image_for(1, 9000)
    var s: RxSession
    check s.rx_begin(uint32(img.len), crc32(img), 0)
    check s.rx_chunk(img.toOpenArray(0, 4999))
    check s.erased == 2 * SectorLen                 # 5000 bytes: two sectors
    check flash_sim_peek(SlotBOffset + 3 * SectorLen, 4) == image_for(1, ImgLen)[3 * int(SectorLen) ..< 3 * int(SectorLen) + 4]

  test "a CRC that doesn't match: refused, nothing switched":
    flashed_by_hand(image_for(0, ImgLen), image_for(1, ImgLen))
    let img = image_for(1, ImgLen, salt = 1)
    var bad = img
    bad[20_000] = bad[20_000] xor 0x10
    var s: RxSession
    check s.rx_begin(uint32(img.len), crc32(img), 0)
    check s.stream(bad)
    check s.rx_finish() == rxError and s.err == reCrc
    let m = meta_scan().get
    check m.active_slot == 0 and not m.is_trial
    check boot_plan() == BootPlan(slot: 0)

  test "a bad write: what's in flash is checked too":
    flashed_by_hand(image_for(0, ImgLen), image_for(1, ImgLen))
    let img = image_for(1, ImgLen)
    var s: RxSession
    check s.rx_begin(uint32(img.len), crc32(img), 0)
    check s.stream(img)
    flash_sim_seed(SlotBOffset + 100, [0x00'u8])   # a bit that didn't take
    check s.rx_finish() == rxError and s.err == reVerify
    check meta_scan().get.active_slot == 0

  test "an image linked for the other slot is refused at once":
    flashed_by_hand(image_for(0, ImgLen), image_for(1, ImgLen))
    let img = image_for(0, ImgLen)                 # A's, going to B
    var s: RxSession
    check s.rx_begin(uint32(img.len), crc32(img), 0)
    check not s.rx_chunk(img.toOpenArray(0, 255)) and s.err == reWrongSlot

  test "too big, or more than it said: refused":
    flashed_by_hand(image_for(0, ImgLen), image_for(1, ImgLen))
    var s: RxSession
    check not s.rx_begin(SlotLen + 1, 0, 0) and s.err == reTooBig
    let img = image_for(1, 1000)
    check s.rx_begin(500, crc32(img), 0)
    check not s.rx_chunk(img) and s.err == reOverrun

  test "not while the running firmware is on trial (its fallback is the other slot)":
    flashed_by_hand(image_for(0, ImgLen), image_for(1, ImgLen))
    check update(0, image_for(1, ImgLen, salt = 2)) == rxDone
    var s: RxSession
    check not s.rx_begin(1000, 0, 1) and s.err == reTrial

suite "dfu bootloader: which slot, and the trial":
  test "flashed by hand: A, no watchdog, nothing written":
    flashed_by_hand(image_for(0, ImgLen), image_for(1, ImgLen))
    check boot_plan() == BootPlan(slot: 0)

  test "no record at all: A if it looks like an image, else B, else BOOTSEL":
    flash_sim_reset()
    check boot_plan() == BootPlan(bootsel: true)
    flash_slot(1, image_for(1, 1000))
    check boot_plan() == BootPlan(slot: 1)
    flash_slot(0, image_for(0, 1000))
    check boot_plan() == BootPlan(slot: 0)

  test "a new firmware: started under the watchdog, each boot counted; confirmed, normal again":
    flashed_by_hand(image_for(0, ImgLen), image_for(1, ImgLen))
    check update(0, image_for(1, ImgLen, salt = 4)) == rxDone
    check boot_plan() == BootPlan(slot: 1, watchdog: true, wrote: true)
    check meta_scan().get.trial_boots == 1
    check on_trial(1) and not on_trial(0)
    check confirm(1)
    check not on_trial(1) and not confirm(1)
    let m = meta_scan().get
    check m.active_slot == 1 and not m.is_trial and m.trial_boots == 0
    check boot_plan() == BootPlan(slot: 1)

  test "never confirmed: after the trial's boots it goes back, and the new one isn't a fallback":
    flashed_by_hand(image_for(0, ImgLen), image_for(1, ImgLen))
    check update(0, image_for(1, ImgLen, salt = 6)) == rxDone
    for i in 1 .. int(TrialLimit):
      check boot_plan() == BootPlan(slot: 1, watchdog: true, wrote: true)   # hangs: the watchdog restarts it
    check boot_plan() == BootPlan(slot: 0, wrote: true)
    let m = meta_scan().get
    check m.active_slot == 0 and not m.is_trial and not m.slot_valid(1)
    check boot_plan() == BootPlan(slot: 0)
    check update(0, image_for(1, ImgLen, salt = 7)) == rxDone          # and it can be updated again

  test "a trial image gone bad in flash: back at once":
    flashed_by_hand(image_for(0, ImgLen), image_for(1, ImgLen))
    check update(0, image_for(1, ImgLen, salt = 8)) == rxDone
    flash_sim_seed(SlotBOffset + 30_000, [0x00'u8])
    check boot_plan() == BootPlan(slot: 0, wrote: true)
    check meta_scan().get.active_slot == 0

  test "the active slot's vectors bad and the other good: back to it":
    flashed_by_hand(image_for(0, ImgLen), image_for(1, ImgLen))
    var m = meta_next(meta_scan()); m.active_slot = 1; meta_append(m)
    flash_sim_seed(SlotBOffset, [0x00'u8, 0, 0, 0])            # B's stack pointer gone
    check boot_plan() == BootPlan(slot: 0, wrote: true)

  test "the record sector filling up as the boots are counted":
    flashed_by_hand(image_for(0, ImgLen), image_for(1, ImgLen))
    for round in 1 .. 6:                                       # > 16 records
      check update(uint8((round + 1) mod 2), image_for(uint8(round mod 2), ImgLen, salt = round)) == rxDone
      discard boot_plan()
      check confirm(uint8(round mod 2))
    check meta_scan().get.active_slot == 0 and boot_plan() == BootPlan(slot: 0)

suite "dfu over SysEx (io_core, host HAL)":
  # The pedal's side, as SYSEX.md has it: target 4 into the slot not running,
  # COMMIT's ACK then a restart; on trial until a HELLO (or 30 s), then confirmed.
  setup:
    flashed_by_hand(image_for(0, ImgLen), image_for(1, ImgLen))
    sim_slot = 0
  teardown:
    flash_sim_reset()
    sim_slot = 0

  proc fw_replies(app: var IoApp): seq[Frame] =
    for m in app.hal.midi_out:
      var f: Frame
      if decode(m, f): result.add f
    app.hal.midi_out = @[]

  proc fw_send(app: var IoApp, frames: seq[seq[uint8]]) =
    for fr in frames:
      app.hal.sysex_in_queue.add HalSysex(bytes: fr, port: PORT_USB)
      discard app.tick()

  proc hello(app: var IoApp): Info =
    app.fw_send(@[encode(Frame(cmd: CMD_HELLO, seq: 5))])
    decode_info(app.fw_replies()[^1].body)

  test "a firmware, written as it comes, checked, restarted into on trial; a HELLO confirms it":
    var app = IoApp.init(STD10, default_config())
    var i = app.hello()
    check i.can_update and i.slot == 0 and not i.trial
    let img = image_for(1, ImgLen + 77, salt = 11)
    app.fw_send(host_frames(TARGET_FIRMWARE, img))
    let r = app.fw_replies()
    check r.len == 2 + (img.len + ChunkBytes - 1) div ChunkBytes
    for f in r: check f.cmd == CMD_ACK
    check get_num(r[^1].body, 1, 5) == uint32(img.len)
    check app.hal.rebooted                                   # after COMMIT's ACK
    check flash_sim_peek(SlotBOffset, img.len) == img
    # The restart: the bootloader, then this firmware from B.
    check boot_plan() == BootPlan(slot: 1, watchdog: true, wrote: true)
    sim_slot = 1
    var after = IoApp.init(STD10, default_config())
    discard after.tick()
    check after.hal.watchdog_feeds > 0                       # on trial: feeding it
    i = after.hello()
    check i.trial and i.slot == 1                            # the first INFO says so...
    check after.hal.watchdog_stopped and not meta_scan().get.is_trial   # ...and it's confirmed
    check not after.hello().trial
    check boot_plan() == BootPlan(slot: 1)

  test "nobody asks: it confirms itself after 30 s of running":
    check update(0, image_for(1, ImgLen, salt = 12)) == rxDone
    sim_slot = 1
    var app = IoApp.init(STD10, default_config())
    discard app.tick()
    check meta_scan().get.is_trial
    app.hal.start = app.hal.start - init_duration(seconds = 31)
    discard app.tick()
    check not meta_scan().get.is_trial and app.hal.watchdog_stopped

  test "a firmware that isn't what BEGIN said: NAK at COMMIT, no restart, A still the one":
    var app = IoApp.init(STD10, default_config())
    let img = image_for(1, ImgLen, salt = 13)
    var frames = host_frames(TARGET_FIRMWARE, img)
    var bad = img
    bad[5000] = bad[5000] xor 1
    let bad_frames = host_frames(TARGET_FIRMWARE, bad)
    frames[1 .. ^2] = bad_frames[1 .. ^2]                    # BEGIN says img's CRC; the data's bad's
    app.fw_send(frames)
    let r = app.fw_replies()
    check r[^1].cmd == CMD_NAK and r[^1].body[0] == uint8(ord(SE_CRC))
    check not app.hal.rebooted
    let m = meta_scan().get
    check m.active_slot == 0 and not m.is_trial and not m.slot_valid(1)
    check boot_plan() == BootPlan(slot: 0)

  test "an image for the other slot: NAK at the first DATA":
    var app = IoApp.init(STD10, default_config())
    let frames = host_frames(TARGET_FIRMWARE, image_for(0, ImgLen))
    app.fw_send(frames[0 .. 1])
    let r = app.fw_replies()
    check r[0].cmd == CMD_ACK and r[1].cmd == CMD_NAK and r[1].body[0] == uint8(ord(SE_INVALID))

  test "several frames in flight, some lost and garbled: resent from the gap, each byte written once":
    var app = IoApp.init(STD10, default_config())
    check app.hello().window == UploadWindow and app.hello().chunk == ChunkBytes
    let img = image_for(1, ImgLen + 333, salt = 15)
    let frames = host_frames(TARGET_FIRMWARE, img)           # 1 KB chunks
    check frames.len == 2 + (img.len + ChunkBytes - 1) div ChunkBytes
    app.fw_send(frames[0 .. 3])
    var r = app.fw_replies()
    check r.len == 4 and r[3].cmd == CMD_ACK and get_num(r[3].body, 1, 5) == 3 * ChunkBytes
    # The window's next four: the first lost, the second garbled.
    var bad = frames[5]
    bad[40] = bad[40] xor 2
    app.fw_send(@[bad, frames[6], frames[7]])
    r = app.fw_replies()
    check r[0].cmd == CMD_NAK and r[0].body[0] == uint8(ord(SE_CHECK))
    for f in r[1 .. 2]:
      check f.cmd == CMD_NAK and f.body[0] == uint8(ord(SE_ORDER)) and get_num(f.body, 1, 5) == 3 * ChunkBytes
    # Go back to the first unanswered (an already written one before it is
    # ACKed again, not written: the NOR model would trip on a second program).
    app.fw_send(frames[2 .. ^1])
    r = app.fw_replies()
    check r[0].cmd == CMD_ACK and get_num(r[0].body, 1, 5) == 3 * ChunkBytes
    for f in r: check f.cmd == CMD_ACK
    check app.hal.rebooted and flash_sim_peek(SlotBOffset, img.len) == img
    check meta_scan().get.active_slot == 1

  test "protocol 6's editor (256-byte chunks, one at a time) still updates it":
    var app = IoApp.init(STD10, default_config())
    let img = image_for(1, ImgLen, salt = 16)
    app.fw_send(host_frames(TARGET_FIRMWARE, img, 256))
    let r = app.fw_replies()
    check r.len == 2 + (img.len + 255) div 256
    for f in r: check f.cmd == CMD_ACK
    check app.hal.rebooted and flash_sim_peek(SlotBOffset, img.len) == img

  test "cut off part way: the session lapses, nothing switched; it can start again":
    var app = IoApp.init(STD10, default_config())
    let img = image_for(1, ImgLen, salt = 14)
    let frames = host_frames(TARGET_FIRMWARE, img)
    app.fw_send(frames[0 .. 40])
    discard app.fw_replies()
    check meta_scan().get.active_slot == 0 and not app.hal.rebooted
    app.fw_send(frames)                                      # again from BEGIN
    check app.fw_replies()[^1].cmd == CMD_ACK and app.hal.rebooted
    check meta_scan().get.active_slot == 1
