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
import ../src/icaptain/[io_core, config_json, boards, factory]
import ../src/icaptain/hal/hal
import ../src/icaptain/sysex/receiver

proc bytes(s: string): seq[uint8] =
  result = new_seq[uint8](s.len)
  for i, c in s: result[i] = uint8(c)

proc pattern(n: int): seq[uint8] =
  ## Deterministic non-trivial image bytes.
  result = new_seq[uint8](n)
  for i in 0 ..< n: result[i] = uint8((i * 37 + 11) and 0xFF)

suite "dfu crc32 (CRC-32/ISO-HDLC)":
  test "known-answer vector 123456789 -> 0xCBF43926":
    check crc32(bytes("123456789")) == 0xCBF43926'u32

  test "empty input is 0":
    var empty: seq[uint8] = @[]
    check crc32(empty) == 0'u32

  test "incremental equals one-shot":
    let whole = bytes("123456789")
    let a = crc32_update(CRC32_INIT, bytes("1234"))
    let b = crc32_update(a, bytes("56789"))
    check crc32_finish(b) == crc32(whole)

suite "dfu flash_region_sim (NOR model)":
  setup:
    flash_sim_reset()

  test "erase sets a sector to 0xFF":
    # dirty the sector first, then erase it
    region_erase(META_OFFSET, SECTOR_LEN)
    var zeros = new_seq[uint8](int(PAGE_LEN))
    region_program(META_OFFSET, zeros)       # all 0x00
    region_erase(META_OFFSET, SECTOR_LEN)
    let back = flash_sim_peek(META_OFFSET, int(SECTOR_LEN))
    for b in back: check b == 0xFF'u8

  test "program only clears bits":
    region_erase(META_OFFSET, SECTOR_LEN)
    var p = new_seq[uint8](int(PAGE_LEN))
    for i in 0 ..< p.len: p[i] = 0x0F'u8
    region_program(META_OFFSET, p)
    check flash_sim_peek(META_OFFSET, 1)[0] == 0x0F'u8
    # a further program can clear more bits (0x0F & 0x03 = 0x03)
    for i in 0 ..< p.len: p[i] = 0x03'u8
    region_program(META_OFFSET, p)
    check flash_sim_peek(META_OFFSET, 1)[0] == 0x03'u8

  test "program needing a 0->1 without erase trips":
    region_erase(META_OFFSET, SECTOR_LEN)
    var zeros = new_seq[uint8](int(PAGE_LEN))
    region_program(META_OFFSET, zeros)       # now all 0x00
    var ones = new_seq[uint8](int(PAGE_LEN))
    for i in 0 ..< ones.len: ones[i] = 0xFF'u8
    expect AssertionDefect:
      region_program(META_OFFSET, ones)      # 0->1 impossible

  test "alignment assertions fire":
    var page = new_seq[uint8](int(PAGE_LEN))
    expect AssertionDefect:                  # erase offset not 4 KB-aligned
      region_erase(META_OFFSET + 0x100'u32, SECTOR_LEN)
    expect AssertionDefect:                  # erase len not 4 KB-aligned
      region_erase(META_OFFSET, 0x100'u32)
    expect AssertionDefect:                  # program offset not page-aligned
      region_program(META_OFFSET + 1'u32, page)
    expect AssertionDefect:                  # program len not a multiple of 256
      region_program(META_OFFSET, page.to_open_array(0, 254))

suite "dfu meta (record log)":
  setup:
    flash_sim_reset()

  proc sample(seq_no: uint32): MetaRecord =
    MetaRecord(seq: seq_no, active_slot: 1'u8, flags: FLAG_TRIAL, format: FORMAT,
               places: [SlotPlace(at: 0x10000, size: 0xB0000), SlotPlace(at: 0xC0000, size: 0xB0000)],
               floor: 0x170000,
               slot_a_valid: 1'u8, slot_b_valid: 1'u8,
               slot_a_len: 1234'u32, slot_a_crc: 0xDEADBEEF'u32,
               slot_b_len: 5678'u32, slot_b_crc: 0x0BADF00D'u32, trial_boots: 2'u8)

  test "encode -> decode round-trips":
    let rec = sample(7)
    let dec = meta_decode(meta_encode(rec))
    check dec.is_some
    check dec.get == rec
    check dec.get.is_trial

  test "bad CRC decodes to None":
    var page = meta_encode(sample(7))
    page[20] = page[20] xor 0xFF'u8          # corrupt a covered byte
    check meta_decode(page).is_none

  test "fresh (erased) meta scans to None":
    check meta_scan().is_none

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
    flash_sim_seed(META_OFFSET + RECORD_LEN, junk)
    check meta_scan().get.seq == 2'u32

  test "append advances to the next free page":
    meta_append(sample(1))
    check meta_decode(flash_sim_peek(META_OFFSET, int(RECORD_LEN))).get.seq == 1'u32
    # page 1 still free
    for b in flash_sim_peek(META_OFFSET + RECORD_LEN, int(RECORD_LEN)): check b == 0xFF'u8
    meta_append(sample(2))
    check meta_decode(flash_sim_peek(META_OFFSET + RECORD_LEN, int(RECORD_LEN))).get.seq == 2'u32

  test "sector-full erases and carries forward to page 0":
    for s in 1'u32 .. RECORDS_PER_META:      # fill all 16 pages
      meta_append(sample(s))
    meta_append(sample(RECORDS_PER_META + 1)) # one too many -> erase + page 0
    check meta_scan().get.seq == RECORDS_PER_META + 1
    check meta_decode(flash_sim_peek(META_OFFSET, int(RECORD_LEN))).get.seq == RECORDS_PER_META + 1
    # page 1 is free again (fresh sector)
    for b in flash_sim_peek(META_OFFSET + RECORD_LEN, int(RECORD_LEN)): check b == 0xFF'u8

suite "dfu decide_boot (truth table, both active slots)":
  test "active=0 rows":
    # row 1: active good, not trial
    block:
      let d = decide_boot(0, false, 0, true, false)
      check d.action == BA_BOOT_SLOT and d.slot == 0 and not d.bump_trial and not d.write_revert
    # row 2: trial within budget
    block:
      let d = decide_boot(0, true, 0, true, false)
      check d.action == BA_BOOT_SLOT and d.slot == 0 and d.bump_trial and not d.write_revert
    # row 3: trial exhausted, other good -> revert
    block:
      let d = decide_boot(0, true, TRIAL_LIMIT, true, true)
      check d.action == BA_REVERT and d.slot == 1 and not d.bump_trial and d.write_revert
    # row 4: trial exhausted, no fallback -> keep trying
    block:
      let d = decide_boot(0, true, TRIAL_LIMIT, true, false)
      check d.action == BA_BOOT_SLOT and d.slot == 0 and d.bump_trial and not d.write_revert
    # row 5: active bad, other good -> revert
    block:
      let d = decide_boot(0, false, 0, false, true)
      check d.action == BA_REVERT and d.slot == 1 and not d.bump_trial and d.write_revert
    # row 6: neither good -> bootsel
    block:
      let d = decide_boot(0, false, 0, false, false)
      check d.action == BA_BOOTSEL

  test "active=1 rows":
    block:
      let d = decide_boot(1, false, 0, false, true)
      check d.action == BA_BOOT_SLOT and d.slot == 1 and not d.bump_trial and not d.write_revert
    block:
      let d = decide_boot(1, true, 0, false, true)
      check d.action == BA_BOOT_SLOT and d.slot == 1 and d.bump_trial and not d.write_revert
    block:
      let d = decide_boot(1, true, TRIAL_LIMIT, true, true)
      check d.action == BA_REVERT and d.slot == 0 and not d.bump_trial and d.write_revert
    block:
      let d = decide_boot(1, true, TRIAL_LIMIT, false, true)
      check d.action == BA_BOOT_SLOT and d.slot == 1 and d.bump_trial and not d.write_revert
    block:
      let d = decide_boot(1, false, 0, true, false)
      check d.action == BA_REVERT and d.slot == 0 and not d.bump_trial and d.write_revert
    block:
      let d = decide_boot(1, false, 0, false, false)
      check d.action == BA_BOOTSEL

# helpers shared by the receive, boot and trial suites -----------------------------

proc image_for(slot: uint8, n: int, salt = 0): seq[uint8] =
  ## An image linked for `slot`: a stack pointer in SRAM and a reset handler in
  ## the slot, then pattern bytes.
  result = pattern(n)
  for i in 8 ..< n: result[i] = uint8((i * 37 + 11 + salt) and 0xFF)
  let sp = SRAM_END
  let reset = XIP_BASE + slot_offset(slot) + 0xF7'u32
  for k in 0 .. 3:
    result[k] = uint8((sp shr (8 * k)) and 0xFF)
    result[4 + k] = uint8((reset shr (8 * k)) and 0xFF)

proc flash_slot(slot: uint8, img: seq[uint8]) =
  var padded = img
  while padded.len mod int(PAGE_LEN) != 0: padded.add 0xFF'u8
  region_erase(slot_offset(slot), SLOT_LEN)
  region_program(slot_offset(slot), padded)

proc plan(slot: uint8, watchdog = false, wrote = false): BootPlan =
  BootPlan(slot: slot, at: slot_offset(slot), watchdog: watchdog, wrote: wrote)

proc flashed_by_hand(a, b: seq[uint8], format = 1'u8) =
  ## Both slots, A active, both valid: as the image before protocol 15 had it
  ## (a record of the first format), or (`format` 2) with the record's places.
  flash_sim_reset()
  flash_slot(0, a)
  flash_slot(1, b)
  meta_append(MetaRecord(seq: 1'u32, active_slot: 0'u8, format: format,
                         places: v1_places(), floor: RIGS_OFFSET,
                         slot_a_valid: 1'u8, slot_a_len: uint32(a.len), slot_a_crc: crc32(a),
                         slot_b_valid: 1'u8, slot_b_len: uint32(b.len), slot_b_crc: crc32(b)))

proc stream(s: var RxSession, img: seq[uint8], chunk = 256): bool =
  var off = 0
  while off < img.len:
    let n = min(chunk, img.len - off)
    if not rx_chunk(s, img.to_open_array(off, off + n - 1)): return false
    off += n
  true

proc update(running: uint8, img: seq[uint8], chunk = 256): RxStatus =
  var s: RxSession
  if not s.rx_begin(uint32(img.len), crc32(img), running): return RX_FAILED
  if not s.stream(img, chunk): return RX_FAILED
  s.rx_finish()

const IMG_LEN = 40_000

suite "dfu receive: into the slot not running, as it comes":
  test "a firmware goes into B, checked, and B's on trial":
    flashed_by_hand(image_for(0, IMG_LEN), image_for(1, IMG_LEN))
    let img = image_for(1, IMG_LEN + 123, salt = 5)
    check update(0, img, chunk = 200) == RX_DONE
    check flash_sim_peek(SLOT_B_OFFSET, img.len) == img
    let m = meta_scan().get
    check m.active_slot == 1 and m.is_trial and m.trial_boots == 0
    check m.slot_valid(1) and m.slot_len(1) == uint32(img.len) and m.slot_crc(1) == crc32(img)
    check m.slot_valid(0) and m.slot_crc(0) == crc32(image_for(0, IMG_LEN))   # A: the fallback

  test "running from B, it goes into A":
    flashed_by_hand(image_for(0, IMG_LEN), image_for(1, IMG_LEN))
    var m = meta_next(meta_scan()); m.active_slot = 1; meta_append(m)
    let img = image_for(0, IMG_LEN, salt = 9)
    check update(1, img) == RX_DONE
    check meta_scan().get.active_slot == 0 and flash_sim_peek(SLOT_A_OFFSET, img.len) == img

  test "BEGIN marks the slot invalid first: a transfer cut short leaves it unbootable, A running":
    flashed_by_hand(image_for(0, IMG_LEN), image_for(1, IMG_LEN))
    let img = image_for(1, IMG_LEN, salt = 3)
    var s: RxSession
    check s.rx_begin(uint32(img.len), crc32(img), 0)
    check s.rx_chunk(img.to_open_array(0, 9999))    # ...and the cable's pulled
    let m = meta_scan().get
    check m.active_slot == 0 and not m.is_trial and not m.slot_valid(1) and m.slot_valid(0)
    check boot_plan().slot == 0'u8                  # it starts the old one

  test "erased as it goes: only the sectors reached":
    flashed_by_hand(image_for(0, IMG_LEN), image_for(1, IMG_LEN))
    let img = image_for(1, 9000)
    var s: RxSession
    check s.rx_begin(uint32(img.len), crc32(img), 0)
    check s.rx_chunk(img.to_open_array(0, 4999))
    check s.erased == 2 * SECTOR_LEN                # 5000 bytes: two sectors
    check flash_sim_peek(SLOT_B_OFFSET + 3 * SECTOR_LEN, 4) == image_for(1, IMG_LEN)[3 * int(SECTOR_LEN) ..< 3 * int(SECTOR_LEN) + 4]

  test "a CRC that doesn't match: refused, nothing switched":
    flashed_by_hand(image_for(0, IMG_LEN), image_for(1, IMG_LEN))
    let img = image_for(1, IMG_LEN, salt = 1)
    var bad = img
    bad[20_000] = bad[20_000] xor 0x10
    var s: RxSession
    check s.rx_begin(uint32(img.len), crc32(img), 0)
    check s.stream(bad)
    check s.rx_finish() == RX_FAILED and s.err == RE_CRC
    let m = meta_scan().get
    check m.active_slot == 0 and not m.is_trial
    check boot_plan() == plan(0)

  test "a bad write: what's in flash is checked too":
    flashed_by_hand(image_for(0, IMG_LEN), image_for(1, IMG_LEN))
    let img = image_for(1, IMG_LEN)
    var s: RxSession
    check s.rx_begin(uint32(img.len), crc32(img), 0)
    check s.stream(img)
    flash_sim_seed(SLOT_B_OFFSET + 100, [0x00'u8]) # a bit that didn't take
    check s.rx_finish() == RX_FAILED and s.err == RE_VERIFY
    check meta_scan().get.active_slot == 0

  test "an image linked for the other slot is refused at once":
    flashed_by_hand(image_for(0, IMG_LEN), image_for(1, IMG_LEN))
    let img = image_for(0, IMG_LEN)                # A's, going to B
    var s: RxSession
    check s.rx_begin(uint32(img.len), crc32(img), 0)
    check not s.rx_chunk(img.to_open_array(0, 255)) and s.err == RE_WRONG_SLOT

  test "too big, or more than it said: refused":
    flashed_by_hand(image_for(0, IMG_LEN), image_for(1, IMG_LEN))
    var s: RxSession
    check not s.rx_begin(SLOT_LEN + 1, 0, 0) and s.err == RE_TOO_BIG
    let img = image_for(1, 1000)
    check s.rx_begin(500, crc32(img), 0)
    check not s.rx_chunk(img) and s.err == RE_OVERRUN

  test "not while the running firmware is on trial (its fallback is the other slot)":
    flashed_by_hand(image_for(0, IMG_LEN), image_for(1, IMG_LEN))
    check update(0, image_for(1, IMG_LEN, salt = 2)) == RX_DONE
    var s: RxSession
    check not s.rx_begin(1000, 0, 1) and s.err == RE_TRIAL

suite "dfu bootloader: which slot, and the trial":
  test "flashed by hand: A, no watchdog, nothing written":
    flashed_by_hand(image_for(0, IMG_LEN), image_for(1, IMG_LEN))
    check boot_plan() == plan(0)

  test "no record at all: A if it looks like an image, else B, else BOOTSEL":
    flash_sim_reset()
    check boot_plan() == BootPlan(bootsel: true)
    flash_slot(1, image_for(1, 1000))
    check boot_plan() == plan(1)
    flash_slot(0, image_for(0, 1000))
    check boot_plan() == plan(0)

  test "a new firmware: started under the watchdog, each boot counted; confirmed, normal again":
    flashed_by_hand(image_for(0, IMG_LEN), image_for(1, IMG_LEN))
    check update(0, image_for(1, IMG_LEN, salt = 4)) == RX_DONE
    check boot_plan() == plan(1, watchdog = true, wrote = true)
    check meta_scan().get.trial_boots == 1
    check on_trial(1) and not on_trial(0)
    check confirm(1)
    check not on_trial(1) and not confirm(1)
    let m = meta_scan().get
    check m.active_slot == 1 and not m.is_trial and m.trial_boots == 0
    check boot_plan() == plan(1)

  test "never confirmed: after the trial's boots it goes back, and the new one isn't a fallback":
    flashed_by_hand(image_for(0, IMG_LEN), image_for(1, IMG_LEN))
    check update(0, image_for(1, IMG_LEN, salt = 6)) == RX_DONE
    for i in 1 .. int(TRIAL_LIMIT):
      check boot_plan() == plan(1, watchdog = true, wrote = true)   # hangs: the watchdog restarts it
    check boot_plan() == plan(0, wrote = true)
    let m = meta_scan().get
    check m.active_slot == 0 and not m.is_trial and not m.slot_valid(1)
    check boot_plan() == plan(0)
    check update(0, image_for(1, IMG_LEN, salt = 7)) == RX_DONE        # and it can be updated again

  test "a trial image gone bad in flash: back at once":
    flashed_by_hand(image_for(0, IMG_LEN), image_for(1, IMG_LEN))
    check update(0, image_for(1, IMG_LEN, salt = 8)) == RX_DONE
    flash_sim_seed(SLOT_B_OFFSET + 30_000, [0x00'u8])
    check boot_plan() == plan(0, wrote = true)
    check meta_scan().get.active_slot == 0

  test "the active slot's vectors bad and the other good: back to it":
    flashed_by_hand(image_for(0, IMG_LEN), image_for(1, IMG_LEN))
    var m = meta_next(meta_scan()); m.active_slot = 1; meta_append(m)
    flash_sim_seed(SLOT_B_OFFSET, [0x00'u8, 0, 0, 0])          # B's stack pointer gone
    check boot_plan() == plan(0, wrote = true)

  test "the record sector filling up as the boots are counted":
    flashed_by_hand(image_for(0, IMG_LEN), image_for(1, IMG_LEN))
    for round in 1 .. 6:                                       # > 16 records
      check update(uint8((round + 1) mod 2), image_for(uint8(round mod 2), IMG_LEN, salt = round)) == RX_DONE
      discard boot_plan()
      check confirm(uint8(round mod 2))
    check meta_scan().get.active_slot == 0 and boot_plan() == plan(0)

suite "dfu over SysEx (io_core, host HAL)":
  # The pedal's side, as SYSEX.md has it: target 4 into the slot not running,
  # COMMIT's ACK then a restart; on trial until a HELLO (or 30 s), then confirmed.
  setup:
    flashed_by_hand(image_for(0, IMG_LEN), image_for(1, IMG_LEN))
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
    var app = booted(STD10, default_config())
    var i = app.hello()
    check i.can_update and i.slot == 0 and not i.trial
    let img = image_for(1, IMG_LEN + 77, salt = 11)
    app.fw_send(host_frames(TARGET_FIRMWARE, img))
    let r = app.fw_replies()
    check r.len == 2 + (img.len + CHUNK_BYTES - 1) div CHUNK_BYTES
    for f in r: check f.cmd == CMD_ACK
    check get_num(r[^1].body, 1, 5) == uint32(img.len)
    check app.hal.rebooted                                   # after COMMIT's ACK
    check flash_sim_peek(SLOT_B_OFFSET, img.len) == img
    # The restart: the bootloader, then this firmware from B.
    check boot_plan() == plan(1, watchdog = true, wrote = true)
    sim_slot = 1
    var after = booted(STD10, default_config())
    discard after.tick()
    check after.hal.watchdog_feeds > 0                       # on trial: feeding it
    i = after.hello()
    check i.trial and i.slot == 1                            # the first INFO says so...
    check after.hal.watchdog_stopped and not meta_scan().get.is_trial   # ...and it's confirmed
    check not after.hello().trial
    check boot_plan() == plan(1)

  test "nobody asks: it confirms itself after 30 s of running":
    check update(0, image_for(1, IMG_LEN, salt = 12)) == RX_DONE
    sim_slot = 1
    var app = booted(STD10, default_config())
    discard app.tick()
    check meta_scan().get.is_trial
    app.hal.start = app.hal.start - init_duration(seconds = 31)
    discard app.tick()
    check not meta_scan().get.is_trial and app.hal.watchdog_stopped

  test "a firmware that isn't what BEGIN said: NAK at COMMIT, no restart, A still the one":
    var app = booted(STD10, default_config())
    let img = image_for(1, IMG_LEN, salt = 13)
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
    check boot_plan() == plan(0)

  test "an image for the other slot: NAK at the first DATA":
    var app = booted(STD10, default_config())
    let frames = host_frames(TARGET_FIRMWARE, image_for(0, IMG_LEN))
    app.fw_send(frames[0 .. 1])
    let r = app.fw_replies()
    check r[0].cmd == CMD_ACK and r[1].cmd == CMD_NAK and r[1].body[0] == uint8(ord(SE_INVALID))

  test "several frames in flight, some lost and garbled: resent from the gap, each byte written once":
    var app = booted(STD10, default_config())
    check app.hello().window == UPLOAD_WINDOW and app.hello().chunk == CHUNK_BYTES
    let img = image_for(1, IMG_LEN + 333, salt = 15)
    let frames = host_frames(TARGET_FIRMWARE, img)           # 1 KB chunks
    check frames.len == 2 + (img.len + CHUNK_BYTES - 1) div CHUNK_BYTES
    app.fw_send(frames[0 .. 3])
    var r = app.fw_replies()
    check r.len == 4 and r[3].cmd == CMD_ACK and get_num(r[3].body, 1, 5) == 3 * CHUNK_BYTES
    # The window's next four: the first lost, the second garbled.
    var bad = frames[5]
    bad[40] = bad[40] xor 2
    app.fw_send(@[bad, frames[6], frames[7]])
    r = app.fw_replies()
    check r[0].cmd == CMD_NAK and r[0].body[0] == uint8(ord(SE_CHECK))
    for f in r[1 .. 2]:
      check f.cmd == CMD_NAK and f.body[0] == uint8(ord(SE_ORDER)) and get_num(f.body, 1, 5) == 3 * CHUNK_BYTES
    # Go back to the first unanswered (an already written one before it is
    # ACKed again, not written: the NOR model would trip on a second program).
    app.fw_send(frames[2 .. ^1])
    r = app.fw_replies()
    check r[0].cmd == CMD_ACK and get_num(r[0].body, 1, 5) == 3 * CHUNK_BYTES
    for f in r: check f.cmd == CMD_ACK
    check app.hal.rebooted and flash_sim_peek(SLOT_B_OFFSET, img.len) == img
    check meta_scan().get.active_slot == 1

  test "protocol 6's editor (256-byte chunks, one at a time) still updates it":
    var app = booted(STD10, default_config())
    let img = image_for(1, IMG_LEN, salt = 16)
    app.fw_send(host_frames(TARGET_FIRMWARE, img, 256))
    let r = app.fw_replies()
    check r.len == 2 + (img.len + 255) div 256
    for f in r: check f.cmd == CMD_ACK
    check app.hal.rebooted and flash_sim_peek(SLOT_B_OFFSET, img.len) == img

  test "cut off part way: the session lapses, nothing switched; it can start again":
    var app = booted(STD10, default_config())
    let img = image_for(1, IMG_LEN, salt = 14)
    let frames = host_frames(TARGET_FIRMWARE, img)
    app.fw_send(frames[0 .. 40])
    discard app.fw_replies()
    check meta_scan().get.active_slot == 0 and not app.hal.rebooted
    app.fw_send(frames)                                      # again from BEGIN
    check app.fw_replies()[^1].cmd == CMD_ACK and app.hal.rebooted
    check meta_scan().get.active_slot == 1
