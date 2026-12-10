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
So remote update is fundamentally about reaching a device that is *not* on this
Mac's USB.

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

## The part that actually unblocks night testing: the transport

On-device DFU (B) is necessary but **not sufficient** — something still has to carry
the image from the office Mac to the bedroom pedal. Options, roughly best→worst for
full images:

1. **USB-MIDI to the iPad + a network relay** *(recommended near-term, and the
   iOS-app path anyway).* Pedal in the bedroom on the iPad's USB; office Mac → the
   iPad (CoreMIDI network session, or the iOS app pulls the image) → USB-MIDI →
   Captain self-flashes. Full image ~10–15 s, reliable. This is really "#2 + a
   network hop" and reuses everything the iOS app needs.

2. **LC12S air radio** *(the literal "#3", but slow/lossy).* ~9600 baud ≈ a full
   ~250 KB image in **4–5 minutes**, and the link drops packets, so it needs
   aggressive chunk retry. Fine for tiny deltas, painful for full images. Also
   needs a transmitter on the office side that can reach the Captain's radio.

3. **USB-over-IP** *(zero firmware work — worth a mention).* Forward the bedroom
   USB port to the office Mac over the LAN so `picotool` sees the pedal as local.
   No DFU needed at all. macOS USB/IP is finicky and this still means the pedal is
   tethered to *something* in the bedroom, but it sidesteps the whole bootloader
   effort for the night-testing case.

## Recommendation

- For **night testing specifically**, the cheapest real win is probably
  **USB-over-IP** (option 3) or just a long cable — no firmware changes — if we're
  willing to keep the pedal tethered to a bedroom machine.
- For the **durable** capability (iOS app + untethered updates), build **design B**
  with **USB-MIDI-to-iPad** as the first transport. Treat raw-radio DFU as a later
  stretch for small patches, not the first target.
- **Don't** bother with design A alone.

## Rough effort (design B, USB-MIDI transport)

| Piece | Est. |
|---|---|
| Bootloader + linker/build split + VTOR jump + CRC | ~2 days |
| SysEx assembler + 7-bit codec + chunk/ACK/retry on device | ~1 day |
| Host-side sender tool | ~0.5 day |
| Transport relay to the bedroom (per option chosen) | varies |

Recovery nets (hardfault→BOOTSEL, 1200-baud touch, 2-pad jumper) stay as the
ultimate backstop throughout.
