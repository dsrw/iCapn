## Host-side tests for the M1 self-flash DFU logic (Piece S). No hardware: the
## flash and the watchdog scratch are the in-memory sims. Wired into
## `tests/test_all.nim`.

import std/[unittest, options]
import ../src/icaptain/dfu/crc32
import ../src/icaptain/dfu/layout
import ../src/icaptain/dfu/flash_region
import ../src/icaptain/dfu/trial
import ../src/icaptain/dfu/meta
import ../src/icaptain/dfu/decide
import ../src/icaptain/dfu/receive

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
               slot_b_len: 5678'u32, slot_b_crc: 0x0BADF00D'u32)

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

# helpers shared by the receive + integration suites ---------------------------

proc seed_slot_a(img: seq[uint8]) =
  ## Program `img` into slot A and append a seq=1 record (active=A, TRIAL clear),
  ## standing in for Piece C's one-time initial flash.
  flash_sim_reset()
  var padded = img
  while padded.len mod int(PageLen) != 0: padded.add 0xFF'u8
  region_erase(SlotAOffset, SlotLen)
  region_program(SlotAOffset, padded)
  meta_append(MetaRecord(seq: 1'u32, active_slot: 0'u8, flags: 0'u8,
                         slot_a_valid: 1'u8, slot_a_len: uint32(img.len),
                         slot_a_crc: crc32(img)))

proc read_slot(slot: uint8, n: int): seq[uint8] =
  flash_sim_peek((if slot == 0'u8: SlotAOffset else: SlotBOffset), n)

proc stream(s: var RxSession, img: seq[uint8], chunk_sizes: seq[int]): bool =
  var off = 0
  for sz in chunk_sizes:
    let n = min(sz, img.len - off)
    if not rx_chunk(s, img.toOpenArray(off, off + n - 1)): return false
    off += n
  true

suite "dfu receive FSM":
  test "happy path: no meta targets A, varied chunks, correct record, B untouched":
    flash_sim_reset()
    let img = pattern(700)
    var s: RxSession
    check rx_begin(s, uint32(img.len), crc32(img))
    check s.target_slot == 0'u8               # A when no meta
    check stream(s, img, @[100, 256, 300, 44])
    check rx_finish(s) == rxDone
    check s.status == rxDone
    check read_slot(0, img.len) == img        # slot A holds the image
    for b in read_slot(1, 4096): check b == 0xFF'u8   # slot B never touched
    let m = meta_scan().get
    check m.active_slot == 0'u8 and m.is_trial
    check m.slot_a_len == uint32(img.len) and m.slot_a_crc == crc32(img)
    check m.seq == 1'u32

  test "picks the inactive slot (B) when active is A, carries A forward":
    seed_slot_a(pattern(512))
    let prev = meta_scan().get
    let img = pattern(400)
    var s: RxSession
    check rx_begin(s, uint32(img.len), crc32(img))
    check s.target_slot == 1'u8               # inactive = B
    check stream(s, img, @[256, 144])
    check rx_finish(s) == rxDone
    check read_slot(1, img.len) == img
    let m = meta_scan().get
    check m.active_slot == 1'u8 and m.is_trial
    check m.seq == prev.seq + 1
    # A carried forward unchanged
    check m.slot_a_valid == 1'u8 and m.slot_a_len == prev.slot_a_len
    check m.slot_a_crc == prev.slot_a_crc

  test "CRC mismatch -> rxError, no meta change, old active unchanged":
    let img_a = pattern(512)
    seed_slot_a(img_a)
    let before = meta_scan().get
    let img = pattern(400)
    var s: RxSession
    check rx_begin(s, uint32(img.len), crc32(img) xor 0x1'u32)   # wrong CRC
    check stream(s, img, @[400])
    check rx_finish(s) == rxError
    check s.status == rxError
    check meta_scan().get == before           # log unchanged
    check read_slot(0, img_a.len) == img_a     # slot A untouched

  test "image larger than a slot is rejected by rx_begin":
    flash_sim_reset()
    var s: RxSession
    check not rx_begin(s, SlotLen + 1'u32, 0'u32)
    check s.status == rxError

  test "overrun chunk is rejected":
    flash_sim_reset()
    let img = pattern(300)
    var s: RxSession
    check rx_begin(s, uint32(img.len), crc32(img))
    check rx_chunk(s, img.toOpenArray(0, 255))          # 256 ok
    check not rx_chunk(s, pattern(100))                 # 256+100 > 300
    check s.status == rxError

# bootloader / app models for the integration cycle ---------------------------

proc sim_boot(): BootDecision =
  ## Model one bootloader pass: scan meta, treat the record's validity flags as
  ## the CRC-ok result, decide, and apply the side effects (bump / revert record).
  let m = meta_scan().get
  let a_ok = m.slot_a_valid != 0'u8
  let b_ok = m.slot_b_valid != 0'u8
  result = decide_boot(m.active_slot, m.is_trial, trial_count(), a_ok, b_ok)
  if result.bump_trial: trial_bump()
  if result.write_revert:
    var rec = m
    rec.seq = m.seq + 1'u32
    rec.active_slot = result.slot
    rec.flags = 0'u8
    meta_append(rec)
    trial_clear()

proc sim_confirm() =
  ## Model the app reaching a healthy main loop: if TRIAL was set, commit (clear
  ## TRIAL) and reset the scratch.
  let m = meta_scan().get
  if m.is_trial:
    var rec = m
    rec.seq = m.seq + 1'u32
    rec.flags = 0'u8
    meta_append(rec)
    trial_clear()

suite "dfu integration (sim full cycle)":
  test "receive into B, then TRIAL confirm -> next boot is a normal B":
    seed_slot_a(pattern(512))
    sim_power_cycle()                          # fresh scratch
    let img_b = pattern(600)
    var s: RxSession
    check rx_begin(s, uint32(img_b.len), crc32(img_b))
    check s.target_slot == 1'u8
    check stream(s, img_b, @[256, 256, 88])
    check rx_finish(s) == rxDone
    # boot the trial image
    let d1 = sim_boot()
    check d1.action == baBootSlot and d1.slot == 1'u8 and d1.bump_trial
    check trial_count() == 1'u32
    # app healthy -> confirm
    sim_confirm()
    check trial_count() == 0'u32
    # next boot is a plain B boot (TRIAL cleared)
    let d2 = sim_boot()
    check d2.action == baBootSlot and d2.slot == 1'u8 and not d2.bump_trial
    check not meta_scan().get.is_trial

  test "receive into B, TRIAL fails x TrialLimit (with a mid-trial power cycle) -> revert to A":
    seed_slot_a(pattern(512))
    sim_power_cycle()
    let img_b = pattern(600)
    var s: RxSession
    check rx_begin(s, uint32(img_b.len), crc32(img_b))
    check stream(s, img_b, @[300, 300])
    check rx_finish(s) == rxDone
    # first trial boot; app crashes before confirming
    let b1 = sim_boot()
    check b1.action == baBootSlot and b1.slot == 1'u8
    check trial_count() == 1'u32
    # power loss mid-trial wipes the scratch (treated as "not confirmed")
    sim_power_cycle()
    check trial_count() == 0'u32
    # warm-reset trials now accumulate to the limit
    discard sim_boot()                         # 0 -> 1
    discard sim_boot()                         # 1 -> 2
    discard sim_boot()                         # 2 -> 3
    check trial_count() == TrialLimit
    # the next boot exhausts the budget and reverts to A
    let r = sim_boot()
    check r.action == baRevert and r.slot == 0'u8 and r.write_revert
    let m = meta_scan().get
    check m.active_slot == 0'u8 and not m.is_trial
    check trial_count() == 0'u32
    # and a normal boot now lands in A
    let after = sim_boot()
    check after.action == baBootSlot and after.slot == 0'u8 and not after.bump_trial
