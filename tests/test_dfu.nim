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

const
  BIG = 0xB0000'u32              ## 704 KB slots...
  BIG_B = SLOT_A_OFFSET + BIG    ## ...B at 0x0C0000, ending at 0x170000

proc image_at(at: uint32, n: int, salt = 0, size = BIG): seq[uint8] =
  ## An image linked to run at `at`.
  result = pattern(n)
  for i in 8 ..< n: result[i] = uint8((i * 41 + 3 + salt) and 0xFF)
  let reset = XIP_BASE + at + 0x1F5'u32
  for k in 0 .. 3:
    result[k] = uint8((SRAM_END shr (8 * k)) and 0xFF)
    result[4 + k] = uint8((reset shr (8 * k)) and 0xFF)

proc put_at(at: uint32, img: seq[uint8]) =
  var padded = img
  while padded.len mod int(SECTOR_LEN) != 0: padded.add 0xFF'u8
  region_erase(at, uint32(padded.len))
  region_program(at, padded)

proc at_plan(slot: uint8, at: uint32, watchdog = false, wrote = false): BootPlan =
  BootPlan(slot: slot, at: at, watchdog: watchdog, wrote: wrote)

proc boot_tag(version: uint8) =
  ## The bootloader's tag in the boot region (csource/icap_boot.c).
  var page = new_seq[uint8](256)
  for b in page.mitems: b = 0xFF
  for k, c in BOOT_TAG: page[0x40 + k] = uint8(ord(c))
  page[0x48] = version
  page[0x49] = 0; page[0x4A] = 0; page[0x4B] = 0
  flash_sim_seed(0x3000, page)

proc this_places(): array[2, SlotPlace] =
  ## Where this build has the slots.
  [SlotPlace(at: SLOT_A_OFFSET, size: SLOT_LEN), SlotPlace(at: SLOT_B_OFFSET, size: SLOT_LEN)]

proc flashed_by_hand(a, b: seq[uint8], format = FORMAT) =
  ## Both slots, A active, both valid, where this build has them (`a` and `b`
  ## linked there: `image_for`); with `format` 1, the first format's record (the
  ## image before protocol 15), the slots at its fixed places (`flashed_v1`).
  flash_sim_reset()
  let places = if format == 1'u8: v1_places() else: this_places()
  region_erase(places[0].at, places[0].size)
  region_erase(places[1].at, places[1].size)
  for (p, img) in [(places[0], a), (places[1], b)]:
    var padded = img
    while padded.len mod int(PAGE_LEN) != 0: padded.add 0xFF'u8
    region_program(p.at, padded)
  meta_append(MetaRecord(seq: 1'u32, active_slot: 0'u8, format: format,
                         places: places, floor: (if format == 1'u8: V1_RIGS_OFFSET else: RIGS_OFFSET),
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
    put_at(V1_SLOT_B_OFFSET, image_at(V1_SLOT_B_OFFSET, 1000, size = V1_SLOT_LEN))   # (B where it always was)
    check boot_plan() == at_plan(1, V1_SLOT_B_OFFSET)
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
    boot_tag(BOOT_VERSION)                                     # (a bootloader that boots B where the record says)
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

# --- slots that grow (SYSEX-DFU.md, "Growing the slots") ------------------------------

import ../src/icaptain/deflate


proc flashed_v1(a = image_for(0, IMG_LEN)): seq[uint8] =
  ## The first format's record and its fixed places (640 KB slots, B at
  ## 0x0B0000: protocol 14's image), A running `a`, B an image linked there. B's image.
  result = image_at(V1_SLOT_B_OFFSET, IMG_LEN, salt = 40)
  flashed_by_hand(a, result, format = 1)


proc emit_seq(ctx: pointer, data: open_array[uint8]): bool =
  let s = cast[ptr seq[uint8]](ctx)
  for b in data: s[].add b
  true

proc segmented(img: seq[uint8], segment = 8192): seq[uint8] =
  ## The image as the editor sends it deflated: each `segment` bytes a raw
  ## deflate stream of its own, its length (2 bytes) before it.
  var at = 0
  while at < img.len:
    let n = min(segment, img.len - at)
    var d: Deflater
    var out_s: seq[uint8]
    d.add(unsafe_addr img[at], n)
    d.emit = emit_seq
    d.ctx = addr out_s
    discard d.deflate()
    result.add uint8(out_s.len and 0xFF)
    result.add uint8(out_s.len shr 8)
    result.add out_s
    at += n

proc fw_begin(img: seq[uint8], slot_size = 0'u32, deflated = false, segment = 8192): tuple[b: FwBegin, sent: seq[uint8]] =
  if deflated:
    let z = segmented(img, segment)
    (FwBegin(length: uint32(z.len), crc: crc32(z), raw_len: uint32(img.len), raw_crc: crc32(img),
             deflated: true, segment: uint32(segment), slot_size: slot_size), z)
  else:
    (FwBegin(length: uint32(img.len), crc: crc32(img), slot_size: slot_size), img)

proc send_fw(running: uint8, img: seq[uint8], slot_size = 0'u32, deflated = false, boot = BOOT_VERSION,
             updater = false, chunk = 1024): tuple[status: RxStatus, err: RxError] =
  var s: RxSession
  let (b, sent) = fw_begin(img, slot_size, deflated)
  if not s.rx_begin(b, running, boot, updater): return (RX_FAILED, s.err)
  if not s.stream(sent, chunk): return (RX_FAILED, s.err)
  (s.rx_finish(), s.err)


suite "dfu: the slot record's second format":
  setup:
    flash_sim_reset()

  test "a record of the first format (protocol 14's): the fixed places, read and carried on":
    discard flashed_v1()
    let m = meta_scan().get
    check m.format == 1 and m.places == v1_places() and m.floor == V1_RIGS_OFFSET and store_floor() == V1_RIGS_OFFSET
    check meta_encode(m)[29] == 0xFF and meta_encode(m)[40] == 0xFF    # (its 40 bytes, nothing after)
    check meta_next(meta_scan()).format == FORMAT                        # (written in the second from now)
    check boot_plan() == plan(0)

  test "the first 40 bytes are the first format's: what the bootloader before reads":
    var r = MetaRecord(seq: 3, active_slot: 1, slot_b_valid: 1, slot_b_len: 900, slot_b_crc: 7,
                       format: FORMAT, places: v1_places(), floor: 0x160000)
    let page = meta_encode(r)
    let crc = crc32(page.to_open_array(0, 35))
    check (uint32(page[36]) or (uint32(page[37]) shl 8) or (uint32(page[38]) shl 16) or
           (uint32(page[39]) shl 24)) == crc and page[29] == FORMAT
    r.format = 1
    check meta_decode(meta_encode(r)).get.slot_b_len == 900

  test "a later format's fields, carried through a record the bootloader writes":
    flashed_by_hand(image_for(0, IMG_LEN), image_for(1, IMG_LEN), format = FORMAT)
    check update(0, image_for(1, IMG_LEN, salt = 31)) == RX_DONE
    var m = meta_next(meta_scan())
    m.format = 3
    m.tail_len = 5
    for k in 0 ..< 5: m.tail[k] = uint8(0xA0 + k)
    meta_append(m)
    check boot_plan() == plan(1, watchdog = true, wrote = true)        # (a trial boot: counted)
    let after = meta_scan().get
    check after.trial_boots == 1 and after.format == 3 and after.tail_len == 5 and after.tail[4] == 0xA4

  test "a record torn as it was written (its extension not whole): the one before counts":
    flashed_by_hand(image_for(0, IMG_LEN), image_for(1, IMG_LEN), format = FORMAT)
    var m = meta_next(meta_scan())
    m.active_slot = 1
    var page = meta_encode(m)
    for k in 50 ..< 256: page[k] = 0xFF                                 # (cut part way through the page)
    flash_sim_seed(META_OFFSET + RECORD_LEN, page)
    check meta_scan().get.seq == 1 and meta_scan().get.active_slot == 0
    check boot_plan() == plan(0)

  test "the bootloader's version, from its tag":
    check boot_version() == 0                                          # (nothing there)
    flash_sim_seed(0x100, [0x00'u8, 0x10, 0x20, 0x30])
    check boot_version() == 1                                          # (a bootloader, no tag: the one before)
    boot_tag(2)
    check boot_version() == 2

suite "dfu: the bootloader, where the record says":
  setup:
    flash_sim_reset()

  proc record(active: uint8, a, b: SlotPlace, a_img, b_img: seq[uint8], trial = false) =
    meta_append(MetaRecord(seq: (if meta_scan().is_some: meta_scan().get.seq + 1 else: 1), active_slot: active,
                           flags: (if trial: FLAG_TRIAL else: 0), format: FORMAT, places: [a, b],
                           floor: RIGS_OFFSET,
                           slot_a_valid: 1, slot_a_len: uint32(a_img.len), slot_a_crc: crc32(a_img),
                           slot_b_valid: 1, slot_b_len: uint32(b_img.len), slot_b_crc: crc32(b_img)))

  test "B moved (704 KB slots): booted from where it is":
    let a = image_at(SLOT_A_OFFSET, IMG_LEN)
    let b = image_at(BIG_B, IMG_LEN, salt = 1)
    put_at(SLOT_A_OFFSET, a)
    put_at(BIG_B, b)
    record(1, SlotPlace(at: SLOT_A_OFFSET, size: BIG), SlotPlace(at: BIG_B, size: BIG), a, b)
    check boot_plan() == at_plan(1, BIG_B)
    record(1, SlotPlace(at: SLOT_A_OFFSET, size: BIG), SlotPlace(at: BIG_B, size: BIG), a, b, trial = true)
    check boot_plan() == at_plan(1, BIG_B, watchdog = true, wrote = true)

  test "places that aren't sane aren't booted from: back to the other slot":
    let a = image_at(SLOT_A_OFFSET, IMG_LEN)
    let b = image_at(BIG_B, IMG_LEN, salt = 2)
    put_at(SLOT_A_OFFSET, a)
    put_at(BIG_B, b)
    let good_a = SlotPlace(at: SLOT_A_OFFSET, size: BIG)
    for bad in [SlotPlace(at: BIG_B + 0x100, size: BIG),               # unaligned
                SlotPlace(at: BIG_B, size: BIG + 0x80),                # size unaligned
                SlotPlace(at: 0x8000, size: BIG),                      # in the boot region
                SlotPlace(at: 0x1F0000, size: 0x10000),                # over the record's sector
                SlotPlace(at: 0xFF0000, size: 0x20000),                # past 16 MB
                SlotPlace(at: BIG_B, size: 0)]:                        # not placed
      flash_sim_reset()
      put_at(SLOT_A_OFFSET, a)
      put_at(BIG_B, b)
      record(1, good_a, bad, a, b)
      check boot_plan() == at_plan(0, SLOT_A_OFFSET, wrote = true)     # (A, and B marked invalid)
      check meta_scan().get.active_slot == 0 and not meta_scan().get.slot_valid(1)

  test "overlapping slots: only the active one's place is believed (else the fixed places)":
    let a = image_at(SLOT_A_OFFSET, IMG_LEN)
    put_at(SLOT_A_OFFSET, a)
    record(0, SlotPlace(at: SLOT_A_OFFSET, size: BIG), SlotPlace(at: 0x20000, size: BIG), a, a)
    check boot_plan() == at_plan(0, SLOT_A_OFFSET)
    record(1, SlotPlace(at: SLOT_A_OFFSET, size: BIG), SlotPlace(at: 0x20000, size: BIG), a, a)
    check boot_plan() == at_plan(0, SLOT_A_OFFSET)                     # (B's no image: A by its vectors)
    check meta_scan().get.active_slot == 1                             # (nothing written)

  test "an image that's bigger than its place, or linked elsewhere: not good":
    let a = image_at(SLOT_A_OFFSET, IMG_LEN)
    let b = image_at(V1_SLOT_B_OFFSET, IMG_LEN, salt = 3)              # linked for the old B...
    put_at(SLOT_A_OFFSET, a)
    put_at(BIG_B, b)                                                   # ...where the new one is
    record(1, SlotPlace(at: SLOT_A_OFFSET, size: BIG), SlotPlace(at: BIG_B, size: BIG), a, b)
    check boot_plan() == at_plan(0, SLOT_A_OFFSET, wrote = true)
    flash_sim_reset()
    put_at(SLOT_A_OFFSET, a)
    record(0, SlotPlace(at: SLOT_A_OFFSET, size: 0x8000), SlotPlace(at: BIG_B, size: BIG), a, a)
    check boot_plan() == at_plan(0, SLOT_A_OFFSET)                     # (A's too big: the last resort, A by its vectors)
    check meta_scan().get.seq == 1                                     # (nothing written)

  test "nothing good in the record: the fixed places by their vectors, else BOOTSEL":
    let b = image_at(V1_SLOT_B_OFFSET, IMG_LEN, salt = 4)
    put_at(V1_SLOT_B_OFFSET, b)
    record(0, SlotPlace(at: 0x123, size: 7), SlotPlace(at: 0x999, size: 1), b, b)
    check boot_plan() == at_plan(1, V1_SLOT_B_OFFSET)
    flash_sim_reset()
    record(0, SlotPlace(at: SLOT_A_OFFSET, size: BIG), SlotPlace(at: BIG_B, size: BIG), b, b)
    check boot_plan() == BootPlan(bootsel: true)

suite "dfu: growing the slots (an update, then the updater)":
  setup:
    flash_sim_reset()
    boot_tag(BOOT_VERSION)
    discard flashed_v1()                                               # (a first-format record: 640 KB)
    boot_tag(BOOT_VERSION)

  test "from A: B written at its new place once room's made; A grows up to it":
    let b = image_at(BIG_B, IMG_LEN + 9, salt = 5)
    let before = meta_scan().get
    check send_fw(0, b, BIG) == (RX_FAILED, RE_ROOM)                  # the saved rigs' floor is in the way...
    check meta_scan().get == before                                    # ...nothing changed
    check raise_floor(BIG_B + BIG)                                     # (ROOM moved them: `rig_store.make_room`)
    check store_floor() == BIG_B + BIG
    check send_fw(0, b, BIG) == (RX_DONE, RE_NONE)
    let m = meta_scan().get
    check m.places == [SlotPlace(at: SLOT_A_OFFSET, size: BIG), SlotPlace(at: BIG_B, size: BIG)]
    check m.active_slot == 1 and m.is_trial and m.slot_valid(0) and m.slot_crc(0) == crc32(image_for(0, IMG_LEN))
    check flash_sim_peek(BIG_B, b.len) == b
    check boot_plan() == at_plan(1, BIG_B, watchdog = true, wrote = true)
    check confirm(1) and boot_plan() == at_plan(1, BIG_B)
    # Then an ordinary update into A, up to B.
    let a = image_at(SLOT_A_OFFSET, IMG_LEN, salt = 6)
    check send_fw(1, a, BIG) == (RX_DONE, RE_NONE)
    check boot_plan() == at_plan(0, SLOT_A_OFFSET, watchdog = true, wrote = true)

  test "a bootloader from before (no tag): the slots stay where they are":
    flash_sim_seed(0x3000, new_seq[uint8](256))                       # (its tag gone: code, no tag)
    check boot_version() == 1
    discard raise_floor(BIG_B + BIG)
    let before = meta_scan().get
    check send_fw(0, image_at(BIG_B, IMG_LEN), BIG, boot = 1) == (RX_FAILED, RE_BOOT)
    check meta_scan().get == before
    check send_fw(0, image_at(V1_SLOT_B_OFFSET, IMG_LEN, salt = 9), V1_SLOT_LEN, boot = 1) == (RX_DONE, RE_NONE)

  test "refused: A's image wouldn't fit below the new B; too big for the slot; linked elsewhere":
    discard raise_floor(0x1F0000)
    check send_fw(0, image_at(0x18000, 1000), 0x8000) == (RX_FAILED, RE_LAYOUT)        # (A's 40 KB: no)
    check send_fw(0, image_at(0x102000, 1000), 0xF2000) == (RX_FAILED, RE_TOO_BIG)     # (past the kept state)
    check send_fw(0, image_at(BIG_B, IMG_LEN), BIG + 0x40000) == (RX_FAILED, RE_WRONG_SLOT)

  test "from B: the updater into A, then it puts the new B where it goes; every step bootable":
    # B runs (the old 640 KB layout); A holds the firmware before.
    var m = meta_next(meta_scan()); m.active_slot = 1; meta_append(m)
    check boot_plan() == at_plan(1, V1_SLOT_B_OFFSET)
    discard raise_floor(BIG_B + BIG)                                   # (ROOM, done by the firmware in B)
    let updater = image_at(SLOT_A_OFFSET, 30_000, salt = 7)
    let fw = image_at(BIG_B, IMG_LEN + 5000, salt = 8)
    # 1. The updater into A, as an ordinary update (A's place: up to B).
    var s: RxSession
    check s.rx_begin(fw_begin(updater).b, 1, BOOT_VERSION)
    check boot_plan() == at_plan(1, V1_SLOT_B_OFFSET)                  # cut now: the old firmware
    check s.stream(updater, 1024) and s.rx_finish() == RX_DONE
    # 2. It starts on trial; with no editor it'd be counted, and B gone back to.
    check boot_plan() == at_plan(0, SLOT_A_OFFSET, watchdog = true, wrote = true)
    # 3. The editor sends the new B to the updater (which runs from A, on trial).
    var plain: RxSession
    check not plain.rx_begin(fw_begin(fw, BIG).b, 0, BOOT_VERSION) and plain.err == RE_TRIAL  # (the app wouldn't)
    var u: RxSession
    check u.rx_begin(fw_begin(fw, BIG, deflated = true).b, 0, BOOT_VERSION, updater = true)
    m = meta_scan().get
    check not m.is_trial and m.active_slot == 0 and not m.slot_valid(1)             # confirmed by BEGIN
    check m.places == [SlotPlace(at: SLOT_A_OFFSET, size: BIG), SlotPlace(at: BIG_B, size: BIG)]
    check boot_plan() == at_plan(0, SLOT_A_OFFSET)                     # cut now: the updater, again
    let z = segmented(fw)
    check u.stream(z[0 ..< z.len div 2], 1024)
    check boot_plan() == at_plan(0, SLOT_A_OFFSET)                     # ...and part way
    check u.stream(z[z.len div 2 .. ^1], 1024) and u.rx_finish() == RX_DONE
    check flash_sim_peek(BIG_B, fw.len) == fw
    check boot_plan() == at_plan(1, BIG_B, watchdog = true, wrote = true)
    check confirm(1)
    m = meta_scan().get
    check m.slot_valid(0) and m.slot_len(0) == uint32(updater.len)    # (A keeps the updater till the next update)

  test "the updater left on its own: after the trial's boots, back to the firmware in B":
    var m = meta_next(meta_scan()); m.active_slot = 1; meta_append(m)
    check send_fw(1, image_at(SLOT_A_OFFSET, 30_000, salt = 10)) == (RX_DONE, RE_NONE)
    for i in 1 .. int(TRIAL_LIMIT): check boot_plan() == at_plan(0, SLOT_A_OFFSET, watchdog = true, wrote = true)
    check boot_plan() == at_plan(1, V1_SLOT_B_OFFSET, wrote = true)

suite "dfu: shrinking the slots (SYSEX-DFU.md, \"Shrinking the slots\")":
  # From 704 KB slots (B at 0x0C0000, the rigs' floor at 0x170000) to this build's.
  setup:
    flash_sim_reset()
    boot_tag(BOOT_VERSION)
    let a0 = image_at(SLOT_A_OFFSET, IMG_LEN, salt = 50)
    let b0 = image_at(BIG_B, IMG_LEN, salt = 51)
    put_at(SLOT_A_OFFSET, a0)
    put_at(BIG_B, b0)
    meta_append(MetaRecord(seq: 1, active_slot: 0, format: FORMAT,
                           places: [SlotPlace(at: SLOT_A_OFFSET, size: BIG), SlotPlace(at: BIG_B, size: BIG)],
                           floor: BIG_B + BIG,
                           slot_a_valid: 1, slot_a_len: uint32(a0.len), slot_a_crc: crc32(a0),
                           slot_b_valid: 1, slot_b_len: uint32(b0.len), slot_b_crc: crc32(b0)))

  test "from A: B below the floor, no room needed; the floor lowered when it's confirmed, not before":
    check store_floor() == BIG_B + BIG
    check send_fw(0, image_for(1, IMG_LEN, salt = 52), SLOT_LEN) == (RX_DONE, RE_NONE)
    var m = meta_scan().get
    check m.places == this_places() and m.is_trial and m.floor == BIG_B + BIG
    var now = m
    check not now.lowered and store_floor() == BIG_B + BIG              # on trial: its fallback may not know
    check boot_plan() == plan(1, watchdog = true, wrote = true)
    check confirm(1)
    m = meta_scan().get
    check not m.is_trial and m.floor == SLOT_B_OFFSET + SLOT_LEN and store_floor() == SLOT_B_OFFSET + SLOT_LEN
    check not m.lowered                                                # (once is all)

  test "from B: the updater into A, then the new B from it; lowered at the new firmware's confirm":
    var m = meta_next(meta_scan()); m.active_slot = 1; meta_append(m)
    check send_fw(1, image_at(SLOT_A_OFFSET, 30_000, salt = 53)) == (RX_DONE, RE_NONE)   # (A: up to B)
    check boot_plan() == at_plan(0, SLOT_A_OFFSET, watchdog = true, wrote = true)
    check send_fw(0, image_for(1, IMG_LEN, salt = 54), SLOT_LEN, updater = true) == (RX_DONE, RE_NONE)
    m = meta_scan().get
    check m.places == this_places() and m.is_trial and m.floor == BIG_B + BIG     # (the updater doesn't lower it)
    check boot_plan() == plan(1, watchdog = true, wrote = true)
    check confirm(1) and meta_scan().get.floor == SLOT_B_OFFSET + SLOT_LEN

  test "a cut before the confirm: the floor where it was; confirmed on a later boot, lowered":
    check send_fw(0, image_for(1, IMG_LEN, salt = 55), SLOT_LEN) == (RX_DONE, RE_NONE)
    for i in 1 .. 2: check boot_plan() == plan(1, watchdog = true, wrote = true)   # (cut: boots counted)
    check meta_scan().get.floor == BIG_B + BIG and store_floor() == BIG_B + BIG
    check confirm(1) and store_floor() == SLOT_B_OFFSET + SLOT_LEN

  test "never back to a trial's fallback with the floor lowered: a failed trial keeps it":
    check send_fw(0, image_for(1, IMG_LEN, salt = 56), SLOT_LEN) == (RX_DONE, RE_NONE)
    for i in 1 .. int(TRIAL_LIMIT): check boot_plan() == plan(1, watchdog = true, wrote = true)
    check boot_plan() == plan(0, wrote = true)                         # (never confirmed: back to A)
    let m = meta_scan().get
    check not m.is_trial and m.active_slot == 0 and not m.slot_valid(1) and m.floor == BIG_B + BIG

  test "a first-format record is never lowered (its slots are fixed, the floor right above them)":
    discard flashed_v1()
    var m = meta_scan().get
    check not m.lowered and store_floor() == V1_RIGS_OFFSET
    m = meta_next(meta_scan())                                         # (a record of it written in the second format)
    check not m.lowered and m.store_floor == V1_RIGS_OFFSET

suite "dfu: a deflated firmware":
  setup:
    flashed_by_hand(image_for(0, IMG_LEN), image_for(1, IMG_LEN))
    boot_tag(BOOT_VERSION)

  test "inflated into its slot a segment at a time, as it comes, and checked":
    let img = image_for(1, 70_000, salt = 21)
    for chunk in [1024, 333, 9000]:
      check send_fw(0, img, deflated = true, chunk = chunk) == (RX_DONE, RE_NONE)
      check flash_sim_peek(SLOT_B_OFFSET, img.len) == img
      check meta_scan().get.slot_crc(1) == crc32(img) and meta_scan().get.slot_len(1) == uint32(img.len)
      flashed_by_hand(image_for(0, IMG_LEN), image_for(1, IMG_LEN))
      boot_tag(BOOT_VERSION)

  test "a damaged stream, a short one, an image that isn't BEGIN's: refused, A still the one":
    let img = image_for(1, 30_000, salt = 22)
    var (b, z) = fw_begin(img, deflated = true)
    z[100] = z[100] xor 0x40
    b.crc = crc32(z)
    var s: RxSession
    check s.rx_begin(b, 0, BOOT_VERSION)
    check not s.stream(z) or s.rx_finish() == RX_FAILED
    check s.err in [RE_STREAM, RE_CRC, RE_WRONG_SLOT]
    var (b2, z2) = fw_begin(img, deflated = true)
    b2.raw_crc = b2.raw_crc xor 1                                     # (an image other than it says)
    var s2: RxSession
    check s2.rx_begin(b2, 0, BOOT_VERSION) and s2.stream(z2)
    check s2.rx_finish() == RX_FAILED and s2.err == RE_CRC
    var (b3, z3) = fw_begin(img, deflated = true)
    b3.length -= 10
    b3.crc = crc32(z3.to_open_array(0, z3.len - 11))
    var s3: RxSession
    check s3.rx_begin(b3, 0, BOOT_VERSION) and s3.stream(z3[0 ..< z3.len - 10])
    check s3.rx_finish() == RX_FAILED and s3.err == RE_STREAM
    check meta_scan().get.active_slot == 0 and boot_plan() == plan(0)
    var bad_seg = fw_begin(img, deflated = true, segment = 6000).b
    var s4: RxSession
    check not s4.rx_begin(bad_seg, 0, BOOT_VERSION) and s4.err == RE_STREAM

  test "over SysEx (io_core): BEGIN says deflated and the slot size, DATA in 1 KB frames":
    sim_slot = 0
    var app = booted(STD10, default_config())
    let img = image_for(1, IMG_LEN + 3000, salt = 23)
    let z = segmented(img)
    var replies: seq[Frame]
    for fr in host_frames(TARGET_FIRMWARE, z, begin = firmware_begin(SLOT_LEN, true, img)):
      app.hal.sysex_in_queue.add HalSysex(bytes: fr, port: PORT_USB)
      discard app.tick()
    for msg in app.hal.midi_out:
      var f: Frame
      if decode(msg, f): replies.add f
    for f in replies: check f.cmd == CMD_ACK
    check app.hal.rebooted and flash_sim_peek(SLOT_B_OFFSET, img.len) == img
    check meta_scan().get.active_slot == 1 and meta_scan().get.slot_crc(1) == crc32(img)
    flash_sim_reset()

suite "dfu: erased in 64 KB blocks where it can":
  setup:
    flashed_by_hand(image_for(0, IMG_LEN), image_for(1, IMG_LEN))
    boot_tag(BOOT_VERSION)
    flash_sim_erases.set_len(0)

  proc expected(at: uint32, n: int): seq[tuple[at, len: uint32]] =
    ## A block where one starts and the image's sectors cover it, else a sector.
    let ends = at + ((uint32(n) + SECTOR_LEN - 1) and not (SECTOR_LEN - 1))
    var a = at
    while a < ends:
      let len = if a mod BLOCK_LEN == 0 and a + BLOCK_LEN <= ends: BLOCK_LEN else: SECTOR_LEN
      result.add (a, len)
      a += len

  test "into B (64 KB-aligned): blocks, then sectors for the last part; nothing past the image's sectors":
    let img = image_for(1, 200_123, salt = 40)
    check update(0, img, chunk = 1000) == RX_DONE and flash_sim_peek(SLOT_B_OFFSET, img.len) == img
    let blocks = 200_123 div int(BLOCK_LEN)
    check flash_sim_erases == expected(SLOT_B_OFFSET, img.len)
    check flash_sim_erases.len == blocks + (200_123 - blocks * int(BLOCK_LEN) + 4095) div 4096
    check flash_sim_erases[0] == (SLOT_B_OFFSET, BLOCK_LEN) and flash_sim_erases[^1].len == SECTOR_LEN
    check flash_sim_erases[^1].at + SECTOR_LEN == SLOT_B_OFFSET + 49 * SECTOR_LEN   # (200,123 B: 49 sectors)
    check confirm(1)
    flash_sim_erases.set_len(0)
    check send_fw(1, image_for(0, 70_000, salt = 41), deflated = true) == (RX_DONE, RE_NONE)  # (from B, into A)
    check flash_sim_erases == expected(SLOT_A_OFFSET, 70_000)
    check flash_sim_erases[0] == (SLOT_A_OFFSET, BLOCK_LEN) and flash_sim_erases.len == 1 + 2

  test "a slot that starts between blocks: sectors up to the first block, then blocks":
    const SIZE = 0x8F000'u32                    # (B at 0x09F000)
    let at = SLOT_A_OFFSET + SIZE
    let img = image_at(at, 150_000, salt = 42, size = SIZE)
    check send_fw(0, img, SIZE, deflated = true) == (RX_DONE, RE_NONE)
    check flash_sim_peek(at, img.len) == img
    check flash_sim_erases == expected(at, img.len)
    check flash_sim_erases == @[(0x9F000'u32, SECTOR_LEN), (0xA0000'u32, BLOCK_LEN), (0xB0000'u32, BLOCK_LEN),
                                (0xC0000'u32, SECTOR_LEN), (0xC1000'u32, SECTOR_LEN), (0xC2000'u32, SECTOR_LEN),
                                (0xC3000'u32, SECTOR_LEN)]
    for e in flash_sim_erases: check e.at >= at and e.at + e.len <= at + SIZE

  test "a block erased ahead of its data: a power cut in it (torn) leaves A running, and it's sent again":
    let img = image_for(1, 200_000, salt = 43)
    let old_a = flash_sim_peek(SLOT_A_OFFSET, IMG_LEN)
    let past = flash_sim_peek(SLOT_B_OFFSET + 0x40000, 0x1000)       # (past the image's sectors: kept)
    var s: RxSession
    check s.rx_begin(uint32(img.len), crc32(img), 0)
    check s.stream(img[0 ..< 70_000], 1024)
    check s.erased == 2 * BLOCK_LEN and flash_sim_erases[^1] == (SLOT_B_OFFSET + BLOCK_LEN, BLOCK_LEN)
    # The power's cut while the second block's being erased: anything in it.
    var torn = new_seq[uint8](int(BLOCK_LEN))
    for i in 0 ..< torn.len: torn[i] = (if i < 30_000: 0xFF'u8 else: uint8((i * 13) and 0xFF))
    flash_sim_seed(SLOT_B_OFFSET + BLOCK_LEN, torn)
    check boot_plan() == plan(0)                                     # A, as before
    check flash_sim_peek(SLOT_A_OFFSET, IMG_LEN) == old_a and not meta_scan().get.slot_valid(1)
    check flash_sim_peek(SLOT_B_OFFSET + 0x40000, 0x1000) == past
    check update(0, img, chunk = 1024) == RX_DONE                   # (sent again: erased again)
    check flash_sim_peek(SLOT_B_OFFSET, img.len) == img and meta_scan().get.active_slot == 1
