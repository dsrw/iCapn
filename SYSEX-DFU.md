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

- **Flash erase/program with dual-core lockout** — `csource/icap_flash.c` already
  parks core1 (`icap_lockout_*`), masks core0 interrupts, and does sector-granular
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
