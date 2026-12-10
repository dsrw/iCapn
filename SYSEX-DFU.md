# SysEx firmware update — scoping

**Status:** scoping only (2026-12-09). Not started. Goal captured so we can pick it
up later.

## Why we want it

Two drivers:

1. **iOS app** (longer term): the app should be able to push firmware to the
   Captain without picotool / BOOTSEL.
2. **Night testing** (the near-term itch): at night Scott is in the bedroom and
   Claude runs on the office computer. To *test* a build Scott has to physically
   press the Captain's switches, so the pedal has to be in the bedroom — which is
   exactly when it is **not** plugged into the office Mac, so the current
   flash path (1200-baud touch → `picotool`) can't reach it.

Key framing: **the pedal must be with Scott (to test), not on my USB (to flash).**
Scott is on a **different floor** — a cable / USB-over-IP is not an option. So remote
update means reaching a device over the air.

The fit here is good: the Captain already has to bring up its **air link to the
existing Mate** (LC12S 2.4 GHz bridge) in v1 (SPEC §0). So the workable topology is
**office Mac → Mate dongle (USB) → 2.4 GHz → Captain on the other floor**, and if
firmware update is just a vendor SysEx stream over MIDI it rides that same link.
Once the Mate link works (needed anyway), wireless flashing is **essentially free** —
the incremental cost on top of "DFU + working Mate" is pacing/tuning, not a new
design.

## What already exists in our favor

- **Flash erase/program with dual-core lockout** — `hal/pico/flash.nim` already
  parks core1 (`cores.lockout_*`), masks core0 interrupts, and does sector-granular
  erase + page program. The hard RP2040 plumbing is done; config persistence uses
  it today (reserved region at `0x1FC000` = 2 MB − 16 KB).
- **8 MB flash, app is tens of KB** — plenty of room for a second image slot.
  (Note: build compiles as `PICO_BOARD=pico` = "2 MB"; the 2 MB→8 MB range is all
  free. Config sits just under 2 MB at `0x1FC000`.)
- **`reset_usb_boot` wired**, plus hardfault→BOOTSEL and the physical 2-pad BOOTSEL
  jumper — so a bad update can always be recovered; we cannot hard-brick.
- **USB-MIDI in/out works** today (enumerates as a MIDI device).

## What's missing

- **SysEx is currently dropped** on receive (`hal_pico.nim`, `parser.status = 0`
  for system-common/sysex). Would need a real SysEx assembler + a vendor format.
- **No bootloader / no self-flash.** The app runs execute-in-place from flash and
  cannot erase the region it is running from.

## The two designs

### A. SysEx → BOOTSEL trigger (hours)
A magic SysEx just calls `reset_usb_boot`. Trivial, but it only drops to the ROM
bootloader — **picotool/USB still has to finish the flash**, so it does nothing the
1200-baud touch doesn't already do and does **not** remove the USB dependency.
Not worth it on its own for the night-testing goal.

### B. True self-flashing DFU (the real thing — est. ~3–4 focused days on-device)
Enables the iOS app and wireless. Components:

1. **Resident bootloader** at the base of flash that app updates never overwrite.
   Because the app can't erase its own XIP region, the app writes the incoming
   image to a **download slot**, sets a pending flag, and reboots; the bootloader
   copies the slot into the app region, verifies CRC, clears the flag, jumps.
   - Flash map: `[ boot2 | bootloader | app slot | download slot | config @0x1FC000 ]`
     — put the download slot above 2 MB where there's free space.
   - RP2040 is Cortex-**M0+** (has VTOR), so the bootloader sets `VTOR` to the app's
     vector table and jumps — clean, no copy-to-RAM needed.
   - **Power-loss safe:** if a copy is interrupted, the download slot is still
     intact, so the bootloader just re-applies on next boot. Fall back to BOOTSEL
     if both slots fail CRC.
   - Cost is mostly the **build/linker split**: build two binaries (bootloader +
     app-linked-at-offset), a CRC32 trailer, and the jump glue.

2. **SysEx receive + transfer protocol** (est. ~1 day on-device):
   - Enable SysEx assembly (stop dropping it).
   - Vendor format: `F0 <id> <cmd> <seq> <7-bit-encoded chunk> <crc> F7`. MIDI data
     bytes are 7-bit, so the binary image is 8→7 encoded (~14% overhead).
   - Per-chunk sequence + CRC, a device→host **ACK SysEx** per chunk for flow
     control (MIDI has no native backpressure), and a whole-image CRC before commit.

3. **Host-side sender** (est. ~0.5 day): a small tool that reads a `.bin`/`.uf2`,
   chunks + 7-bit-encodes it, and streams SysEx with ACK/retry.

## The transport: wireless-over-the-Mate is nearly free, and safe-by-construction

On-device DFU (B) is necessary but **not sufficient** — something still has to carry
the image to the pedal. Because the protocol is just vendor SysEx over MIDI, it is
**transport-agnostic**: the same bytes ride USB-MIDI *or* the air/Mate path. So the
transport choice is about reach + throughput, not a different design.

- **Air via the Mate** *(the fit for different-floor night testing).* office Mac →
  Mate dongle (USB) → 2.4 GHz → Captain. The Captain-side air MIDI is a v1 goal
  regardless, so this is ~free once that works.
- **USB-MIDI to the iPad** *(the iOS-app path).* Same SysEx stream, faster/cleaner
  link. Also free once DFU exists.

**Lossy link ≠ unsafe flash.** With per-chunk CRC + ACK/NAK + retransmit and a
whole-image CRC that gates the bootloader's commit, link quality only costs
**time/retries**, never a bad flash. The one true failure mode is "link so bad no
clean chunk ever gets through" → the update times out and the **old image is kept**.
So worst case on a flaky radio is a few tries, not a brick.

### The real transport risk (not a design risk)
The **existing, unmodified Mate firmware** is tuned for small note/CC traffic. It is
*unverified* whether it relays long SysEx transparently and losslessly enough for a
bulk image (its own retransmit / running-status handling could mangle or choke a
large stream). If it does, wireless flashing is free today; if it doesn't, clean
bulk transfer may have to wait for **v2's custom Mate firmware** (SPEC §0). Either
way our side is unchanged — transport-agnostic and verify-gated. Worth a quick
probe (push a few KB of SysEx through the Mate and check it round-trips intact)
*before* committing to air as the primary path.

## Recommendation

- Build **design B** (the real self-flashing DFU) — that's the shared foundation for
  night testing, the iOS app, and wireless. Keep the SysEx protocol strictly
  transport-agnostic and verify-before-commit.
- First transport to light up = whichever is easier to stand up: **USB-MIDI to the
  iPad** (iOS path) or **air via the Mate** (night testing). They're the same code.
- **Probe the existing Mate's SysEx passthrough early** — it's the one thing that
  could force air-flashing to wait for v2's custom Mate firmware.
- **Don't** bother with design A alone (it still needs picotool/USB, so it's useless
  over the air).

## Rough effort (design B, USB-MIDI transport)

| Piece | Est. |
|---|---|
| Bootloader + linker/build split + VTOR jump + CRC | ~2 days |
| SysEx assembler + 7-bit codec + chunk/ACK/retry on device | ~1 day |
| Host-side sender tool | ~0.5 day |
| Transport relay to the bedroom (per option chosen) | varies |

Recovery nets (hardfault→BOOTSEL, 1200-baud touch, 2-pad jumper) stay as the
ultimate backstop throughout.

---

# Milestone 1 — self-flash over serial + A/B trampoline (no transport)

The on-device self-flash is independent of the transport: by the time the
bootloader runs, the image is just bytes in a flash slot. So M1 builds and
validates the hard part — bootloader, A/B slots, record-flip, warm-reset,
rollback — delivering the image over the **CDC serial port we already have**. No
SysEx, no codec, no Mate, no picotool/BOOTSEL in the normal path.

A normal **warm reset** (watchdog reboot / `SYSRESETREQ`) runs bootrom → boot2 →
our bootloader → VTOR-jump to the active slot. BOOTSEL is only reached via the
1200-baud touch, the button, or an invalid boot2 — so "flip the record, reboot,
land in the new slot" needs no BOOTSEL.

## Flash map (proposed; relies on the real 8 MB part, as the config region already does)

Offsets from `XIP_BASE` (0x10000000). `flash_range_*` addresses by absolute
offset, so >2 MB offsets work on the 8 MB chip; XIP can execute from them too.

```
0x000000  boot2 (256 B) + bootloader      reserve 64 KB → 0x010000   (NEVER updated remotely)
0x010000  (free / future)
0x1FC000  user config (EXISTING)           16 KB  — untouched
0x200000  slot A (app image)               1 MB
0x300000  slot B (app image)               1 MB
0x400000  DFU metadata sector              4 KB
0x401000  (free → 0x800000 / 8 MB)
```

The app is linked to run from **its slot address** (A or B) — not position
independent — so the build produces two app binaries (same objects, two linker
ORIGINs). The bootloader is linked at `0x10000100` and is never shipped over the
wire. The SysEx/serial payload is the **slot image only** (no boot2).

## DFU metadata record

Flash bits only clear on program (1→0); erase is per-sector. So the metadata
sector is a **log of fixed-size records**; the bootloader scans for the
highest-`seq` record whose CRC checks, and we only erase the sector when it fills
(wear-friendly, and a half-written record is simply ignored). Record:

```
magic:u32  seq:u32  active_slot:u8(0=A/1=B)  flags:u8(TRIAL)  _pad
slot_a_valid:u8  slot_a_len:u32  slot_a_crc:u32
slot_b_valid:u8  slot_b_len:u32  slot_b_crc:u32
record_crc:u32
```

Transient trial state (how many times we've booted an unconfirmed image) lives in
a **watchdog scratch register**, not flash — it survives a warm reset and is lost
on power-loss (which we treat as "not confirmed" → safe).

## Receive → verify → flip → reset (app side, over CDC serial in M1)

1. Host sends `BEGIN <len> <crc32>` over CDC; target = the **inactive** slot.
2. App erases the inactive slot.
3. Host streams the image in chunks; app programs each into the slot at the
   running offset (existing dual-core lockout per flash op — generalize
   `hal/pico/flash.nim` from the fixed config offset to an arbitrary offset).
4. App reads the slot back, computes CRC32, compares to `<crc32>`. Mismatch →
   abort, report error, **do not flip** (old image still active).
5. Match → append a metadata record: `active = inactive slot`, `TRIAL` set,
   both slots' len/crc updated, `seq++`.
6. `watchdog_reboot(0,0,0)` — warm reset.

## Bootloader boot + rollback

1. Scan metadata → highest-`seq` valid record.
2. If the active slot's stored CRC verifies against its image:
   - **TRIAL set:** read the watchdog trial-count. If it already booted this trial
     without the app confirming (count over limit) → **revert**: write a record
     with `active = the other (previous-good) slot`, `TRIAL` cleared, and boot
     that. Otherwise bump the trial-count and boot the trial slot.
   - **TRIAL clear:** boot the active slot normally.
3. Active slot CRC fails → boot the other valid slot; neither valid → drop to
   BOOTSEL (last-resort, needs physical access — should be unreachable in normal
   use because we verify before flipping).
4. Set `VTOR` to the chosen slot's vector table, load its SP, jump to its reset
   handler.

The app, once healthy (main loop reached + a short delay), if `TRIAL` was set,
appends a record clearing `TRIAL` (commits the new image permanently) and clears
the watchdog trial-count. A new image that crashes before confirming therefore
auto-reverts on the next boot with **no physical access** — the property the
remote use case requires.

## What can be built/validated WITHOUT the Captain

Most of it. With the Pico toolchain (no device) + the host test harness:

- **Fully host-unit-testable** (sim flash = in-memory byte array, sim watchdog
  scratch): the metadata log scan + CRC, the slot-selection + rollback decision,
  and the receive FSM (begin→erase→program→verify→flip). This is the logic most
  likely to harbor subtle bugs, and it can be nailed cold.
- **Compiles without the device:** the bootloader C, the dual-linked app, the
  linker/flash-map split — the build either places sections correctly or fails,
  and the `.elf`/`.map` can be inspected for addresses/sizes.
- **Optional emulator pass:** `rp2040js`/Wokwi can actually *run* an RP2040 image,
  so the VTOR jump + flash writes could be exercised in an emulator — caveat that
  reset/watchdog-scratch/XIP fidelity is imperfect, so it de-risks but doesn't
  replace silicon.
- **Needs the Captain (final sign-off):** the real VTOR jump, real erase/program
  under dual-core lockout, warm-reset landing in the chosen slot, and
  watchdog-scratch survival across reset. Iterated safely on office USB with
  picotool/BOOTSEL as the dev-time net.

Net: essentially the whole implementation + its tests can be written and compiled
cold; only on-silicon verification + timing waits for the device on USB.
