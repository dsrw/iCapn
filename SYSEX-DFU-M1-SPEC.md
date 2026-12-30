# Milestone 1 build spec — self-flash over serial + A/B trampoline

**Superseded** (2026-12-15): what was built is in `SYSEX-DFU.md`, "As built" (over
SysEx, a 2 MB map, the trial counted in the record, streamed receive).

Authoritative implementation spec for M1 (see `SYSEX-DFU.md` for the why/boot
background). M1 delivers the image over the **existing CDC serial**; no SysEx,
codec, Mate, or picotool/BOOTSEL in the normal path. Scope is split into two
pieces that meet at a fixed seam so they can be built independently.

## Pieces & ownership

- **Piece S (subagent, host-only, no hardware):** the pure logic + a sim flash +
  tests. CRC32, the metadata log, the boot/rollback decision, and the serial
  receive FSM. All runs and is unit-tested under `tests/test_all.nim`.
- **Piece C (Claude, later, needs silicon):** the bootloader binary, the
  linker/build split, the RP2040 backends for the seam (`flash_region_pico`,
  `trial_pico`), CDC wiring of the receive FSM, warm-reset, and on-device
  bring-up/verification.

The two meet at the **seam**: two backend modules (`flash_region`, `trial`) with a
fixed proc set, chosen at compile time exactly like `hal.nim`
(`when defined(pico): include ..._pico else: include ..._sim`). Piece S writes the
`_sim` backends and the logic that calls the seam; Piece C writes the `_pico`
backends. The logic modules compile into **both** the app and the bootloader.

```
          +------------------- pure logic (Piece S) -------------------+
          |  crc32   meta (log)   decide (boot/rollback)   receive FSM |
          +----------------------------+-------------------------------+
                                       | seam (fixed proc set)
                 +---------------------+----------------------+
                 | flash_region.{sim|pico}   trial.{sim|pico} |
                 |   S writes _sim             S writes _sim   |
                 |   C writes _pico            C writes _pico  |
                 +---------------------------------------------+
```

## Layout on disk (new `src/icaptain/dfu/`)

```
dfu/crc32.nim            Piece S   CRC-32/ISO-HDLC, pure
dfu/meta.nim             Piece S   MetaRecord encode/decode, log scan, append
dfu/decide.nim           Piece S   decide_boot() — pure decision
dfu/receive.nim          Piece S   serial upload FSM
dfu/flash_region.nim     Piece S   when-include dispatcher (writes it; only _sim exists after S)
dfu/flash_region_sim.nim Piece S   in-memory backend
dfu/flash_region_pico.nim Piece C  real flash (generalize hal/pico/flash.nim offsets)
dfu/trial.nim            Piece S   when-include dispatcher
dfu/trial_sim.nim        Piece S   in-memory scratch model
dfu/trial_pico.nim       Piece C   RP2040 watchdog scratch register
tests/test_dfu.nim       Piece S   unit tests, wired into tests/test_all.nim
```

`flash_region.nim` dispatches `when defined(pico): include ./flash_region_pico
else: include ./flash_region_sim`. Piece S does **not** create
`flash_region_pico.nim` (host builds never take that branch); leave a comment that
Piece C owns it. Same for `trial.nim`.

## Constants (flash map, offsets from `XIP_BASE` = 0x10000000)

```nim
const
  XIP_BASE*       = 0x10000000'u32
  BOOT_REGION_LEN* = 0x010000'u32   # 64 KB: boot2 + bootloader (never updated remotely)
  SLOT_A_OFFSET*   = 0x200000'u32   # 2 MB
  SLOT_B_OFFSET*   = 0x300000'u32   # 3 MB
  SLOT_LEN*       = 0x100000'u32   # 1 MB per slot (image ~0.5 MB today; headroom)
  META_OFFSET*    = 0x400000'u32   # 4 MB
  META_LEN*       = 0x001000'u32   # one 4 KB sector
  RECORD_LEN*     = 0x100'u32      # 256 B = one flash page (program granularity)
  RECORDS_PER_META* = META_LEN div RECORD_LEN   # 16
  TRIAL_LIMIT*    = 3'u32          # trial boots allowed before auto-revert
```

Slots and meta live above the declared 2 MB (`PICO_BOARD=pico`), valid on the real
8 MB part — the same assumption the existing config region (0x1FC000, untouched)
already documents. `flash_range_*` addresses by absolute offset, and XIP can
execute from >2 MB offsets on the 8 MB chip.

Flash rules the logic must respect (enforced by the sim too, see below): **erase is
per 4 KB sector; program is per 256 B page; reads are any alignment.**

## Seam interface — `flash_region` (both backends expose exactly this)

```nim
proc region_erase*(offset, len: uint32)
  ## Erase [offset, offset+len). offset and len MUST be 4 KB-sector aligned.
proc region_program*(offset: uint32, src: openArray[uint8])
  ## Program src at offset. offset page-aligned; src.len a multiple of 256.
proc region_read*(offset: uint32, dst: var openArray[uint8])
  ## Copy dst.len bytes from offset (any alignment).
```

`flash_region_sim` backs these with a `seq[uint8]` sized to cover up to
`META_OFFSET + META_LEN` (sparse is fine). It MUST assert the alignment rules (erase
sets bytes to 0xFF; program ANDs into existing bytes to model NOR flash — i.e. a
program can only clear bits, never set them without an erase; tests rely on this
to catch "program without erase" bugs). Expose a test helper to pre-seed/inspect
bytes and to reset state between tests.

## Seam interface — `trial` (watchdog-scratch abstraction)

```nim
proc trial_count*(): uint32   ## current trial-boot count (0 if none/fresh)
proc trial_bump*()            ## increment, persists across a WARM reset
proc trial_clear*()           ## reset to 0 (app calls on healthy confirm; boot clears on non-trial)
```

`trial_sim` models it as a module-level `uint32` plus a test helper to read/set it
and a `sim_power_cycle()` that zeroes it (power-loss clears scratch; a warm reset
does not — tests exercise both).

## MetaRecord — binary format (little-endian, 40 bytes used in a 256 B page)

```
off size field
0   4    magic        = 0x49434644   ('ICFD')
4    4   seq          monotonic; highest valid record wins
8    1   active_slot  0 = A, 1 = B
9    1   flags        bit0 = TRIAL (active slot is an unconfirmed new image)
10   1   slot_a_valid 0/1  (image present & CRC-good as last known)
11   1   slot_b_valid 0/1
12   4   slot_a_len
16   4   slot_a_crc
20   4   slot_b_len
24   4   slot_b_crc
28   8   reserved (0xFF…)
36   4   record_crc   CRC-32/ISO-HDLC over bytes [0,36)
```

Stored one record per 256 B page (rest of the page 0xFF), so appends are
page-aligned programs. The meta sector is a **log**: `meta_scan` reads each of the
`RECORDS_PER_META` pages, treats a record as *present* iff `magic` matches AND
`record_crc` verifies, and returns the present record with the highest `seq` (plus
its page index). `meta_append` programs the next free page; if the sector is full
it erases the sector and writes the carried-forward record at the next `seq`
(page 0). A partially-written/garbage page simply fails the CRC and is ignored.

`meta.nim` API:
```nim
type MetaRecord* = object   # fields above, as typed members
proc meta_decode*(page: openArray[uint8]): Option[MetaRecord]   # None if absent/bad CRC
proc meta_encode*(rec: MetaRecord): array[RECORD_LEN, uint8]     # pads page with 0xFF, fills record_crc
proc meta_scan*(): Option[MetaRecord]                           # highest-seq present (uses flash_region)
proc meta_append*(rec: MetaRecord)                              # seq handled by caller or here — SPEC: caller sets seq = prev+1
```
No valid meta anywhere (fresh device) → `meta_scan` returns None; callers treat
that as "slot A is active, validity unknown" (Piece C's initial flash seeds a
seq=1 record; see Piece C).

## `decide.nim` — boot/rollback decision (pure; the testable heart)

```nim
type
  BootAction* = enum BA_BOOT_SLOT, BA_REVERT, BA_BOOTSEL
  BootDecision* = object
    action*: BootAction
    slot*: uint8        # target slot for BA_BOOT_SLOT / BA_REVERT
    bump_trial*: bool   # bootloader bumps the scratch before jumping
    write_revert*: bool # bootloader appends a record: active=slot, TRIAL cleared, seq+1

proc decide_boot*(active_slot: uint8, trial: bool, trial_count: uint32,
                  a_ok, b_ok: bool): BootDecision
```
`a_ok`/`b_ok` = "slot image present and CRC-verified" (Piece C computes these by
CRC over the slot; here they are inputs so the decision is pure). `other = 1 -
active_slot`. Truth table (implement exactly):

| active_ok | trial | trial_count | other_ok | → action | slot | bump | write_revert |
|---|---|---|---|---|---|---|---|
| yes | no  | –            | –   | BA_BOOT_SLOT | active | no  | no  |
| yes | yes | `< TRIAL_LIMIT`| –   | BA_BOOT_SLOT | active | yes | no  |
| yes | yes | `>= TRIAL_LIMIT` | yes | BA_REVERT | other | no | yes |
| yes | yes | `>= TRIAL_LIMIT` | no  | BA_BOOT_SLOT | active | yes | no  |  (no good fallback: keep trying, never strand to BOOTSEL)
| no  | –   | –            | yes | BA_REVERT | other | no  | yes |
| no  | –   | –            | no  | BA_BOOTSEL | –      | no  | no  |

(`active_ok` = `a_ok` when active_slot==0 else `b_ok`.)

## `receive.nim` — serial upload FSM (host side; CDC-driven in Piece C)

```nim
type
  RxStatus* = enum RX_IDLE, RX_RECEIVING, RX_DONE, RX_FAILED
  RxSession* = object   # target_slot, expected_len, expected_crc, written, page buffer, status, err
proc rx_begin*(s: var RxSession, image_len, image_crc: uint32): bool
  ## Reject if image_len > SLOT_LEN. Pick target = inactive slot (1 - meta.active_slot;
  ## A if no meta). region_erase the whole target slot. status = RX_RECEIVING.
proc rx_chunk*(s: var RxSession, data: openArray[uint8]): bool
  ## Append into a 256 B page buffer; flush full pages via region_program at the
  ## running offset. Reject overrun past image_len. 
proc rx_finish*(s: var RxSession): RxStatus
  ## Flush the final partial page (0xFF-padded). region_read the slot's image_len
  ## bytes, CRC-32 it, compare to expected. Mismatch → RX_FAILED, DO NOT append meta.
  ## Match → meta_append a record: active=target, TRIAL set, target valid+len+crc,
  ## other slot's validity carried forward, seq = prev+1. status = RX_DONE.
```
The FSM must be byte-exact and page-correct against the sim (the thing most likely
to brick a device). It does not perform any reset — Piece C calls the warm reset
after `RX_DONE`.

## Piece S — deliverables & required tests

Create the `dfu/` modules above (except the two `_pico` files) + `tests/test_dfu.nim`
wired into `tests/test_all.nim`, all green on host. Required test coverage:

- **crc32:** known-answer vectors (e.g. `"123456789"` → 0xCBF43926); empty input;
  incremental == one-shot.
- **flash_region_sim:** erase→0xFF; program clears bits; **assert** program without
  prior erase that needs a 0→1 fails/trips (model NOR); alignment assertions fire.
- **meta:** encode→decode round-trips; bad CRC → None; `meta_scan` picks highest
  seq among several; ignores a corrupt page; append advances the page; sector-full
  → erase + carry-forward at page 0; fresh (erased) meta → None.
- **decide_boot:** every row of the truth table above, both `active_slot` values.
- **receive FSM:** happy path (begin→chunks of varied sizes incl. non-256
  multiples→finish) writes the right slot, leaves the other untouched, appends a
  correct TRIAL record, and picks the inactive slot; CRC mismatch → RX_FAILED and
  **no** meta change and old active unchanged; `image_len > SLOT_LEN` → rx_begin
  false; overrun chunk rejected.
- **integration (sim):** simulate a full cycle — receive into B, then run
  `decide_boot` with B as a TRIAL that (a) confirms (app clears TRIAL → next boot
  normal B) and (b) fails `TRIAL_LIMIT` times → reverts to A, including a
  `sim_power_cycle()` mid-trial.

Constraints: **host only** — do not attempt a pico build, do not touch the device,
do not create the `_pico` backends or any bootloader/linker/build files (Piece C).
Follow repo conventions (snake_case idents; types/consts PascalCase; CLAUDE.md).
Build/test with `nim c -r --hints:off tests/test_all.nim`. Clean-room rules apply
(never read MAX firmware / max-backup / CIRCUITPY / iCloud clovis).

## Piece C — deliverables (Claude, later; spec'd so it can be picked up cold)

1. **`flash_region_pico.nim`** — implement the seam over `hal/pico/flash.nim`,
   generalized from the fixed config offset to arbitrary (offset,len) erase/program
   with the existing **dual-core lockout** (`cores.lockout_*`) + interrupt mask.
   Add `erase_at/program_at/read_at` to `hal/pico/flash.nim` as needed.
2. **`trial_pico.nim`** — RP2040 watchdog SCRATCH register (pick one, e.g.
   SCRATCH[4]) with a magic tag so an uninitialized/power-on value reads as 0;
   survives warm reset, cleared on power-on-reset.
3. **Bootloader** (new small C/Nim program linked at `0x10000100`): on entry XIP is
   already up (boot2). CRC-verify slot A/B → `a_ok/b_ok`; read `trial_count`; call
   `decide_boot`; execute (append revert record / bump scratch as directed); then
   set `VTOR` to the chosen slot's vector table, load its SP, jump to its reset
   handler. `BA_BOOTSEL` → `reset_usb_boot`. Reuses `crc32`, `meta`, `decide`
   compiled into the bootloader.
4. **Linker/build split:** linker scripts for bootloader @ `0x10000100` and the app
   at `SLOT_A_OFFSET` / `SLOT_B_OFFSET` (two ORIGINs → two app binaries from the same
   objects); app vector table at its slot base; build emits `bootloader.uf2`,
   `app_slotA.bin`, `app_slotB.bin`, and a combined initial image
   (boot2+bootloader + app in slot A + a seq=1 meta record: active=A, A valid with
   its CRC) for the one-time picotool flash.
5. **CDC wiring:** a framed serial upload command (`BEGIN <len> <crc32>`, then raw
   chunked bytes) that drives `rx_begin/rx_chunk/rx_finish`; on `RX_DONE`,
   `watchdog_reboot(0,0,0)`.
6. **Healthy-confirm:** once the app reaches its main loop + a short delay, if the
   booted record had TRIAL set, append a record clearing TRIAL (commit) and
   `trial_clear()`.
7. **On-silicon bring-up:** verify VTOR jump, flash-under-lockout, warm-reset lands
   in the chosen slot, watchdog scratch survives reset, and a forced-bad image
   auto-reverts — all on office USB with picotool/BOOTSEL as the dev-time net.
   Optional earlier de-risk: an `rp2040js`/Wokwi emulator pass.

## Integration & ordering

Piece S is self-contained and merges first (pure modules + sim + green tests).
Piece C then adds the two `_pico` backends (the logic already calls the seam), the
bootloader, the build split, and CDC wiring, and does the silicon bring-up. The
seam means neither piece blocks the other, and the whole logic half is proven on
host before any flash is touched.

## Simulator testability (finding, 2026-12-10)

The new `sim/` rp2040js harness runs the real firmware and can drive input, so it
is a natural place to test the bootloader before silicon — BUT two gaps stand in
the way of an end-to-end DFU trial on the sim today:

1. **rp2040js does not emulate flash erase/program.** Its SSI peripheral
   (`peripherals/ssi.js`) only answers the `READ_STATUS` (0x05) poll with
   "write-complete"; it never modifies the flash array (the array is read-only
   XIP). Verified empirically (`sim/flash_test.mjs`, since removed): changing brightness in the
   sim triggers the config auto-save, no fault occurs, but the reserved region at
   `0x1FC000` stays `0xFF`. So config persistence AND a real DFU slot-write /
   metadata-flip are no-ops under the stock emulator. **Path:** add a flash-chip
   SSI model (WREN 0x06, sector-erase 0x20, page-program 0x02, status 0x05) as a
   harness-level monkeypatch on the SSI peripheral (~100 lines; the fiddly part is
   CS/transaction framing from the bootrom flash routines) — reusable for config
   testing too. Alternatively intercept `flash_range_erase/program` by PC/symbol
   and emulate them against `mcu.flash` directly.
2. **No USB in rp2040js**, so the real SysEx/CDC transport can't deliver the image
   in-sim; the receive FSM is already host-tested (Piece S), so a sim trial would
   inject the image bytes directly into the `rx_*` path rather than over USB.

Once (1) lands and Piece C's bootloader exists, a sim trial is: seed slot A as the
running image, inject a new image into slot B via the receive FSM, flip metadata,
`watchdog_reboot`, and assert the bootloader's `decide_boot` runs the new slot (and
reverts after `TRIAL_LIMIT` forced-bad boots). The decision logic itself is already
green on host; the sim would prove the VTOR jump + warm-reset wiring.
