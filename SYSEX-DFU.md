# SysEx firmware update

**Status:** built (2026-12-15), design B over USB-MIDI: the editor updates a
pedal to the firmware it carries. Verified on the emulator and in host tests;
**not yet run on a real pedal** (see "What's verified where"). The scoping
below is kept for the why; "As built" is what the code does, and supersedes
the Milestone 1 notes after it (and `SYSEX-DFU-M1-SPEC.md`).
Since protocol 15 (2026-12-18) the slots are where the slot record says, and
the editor grows them ("Growing the slots") or shrinks them ("Shrinking the slots"), with the same caveat: emulator
and host tests only.

The ESP32-S3 boards take the same protocol into their OTA slots, with ESP-IDF's
rollback for the trial (`ESP32-S3.md`); the image there is the ESP-IDF app, and
the editor doesn't send one yet.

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

# As built

## The flash map (2 MB, `dfu/layout.nim`)

The second layout (firmware from protocol 11; INFO's firmware flags, bit 4),
with the slots where the slot record says (protocol 15; "Growing the slots",
"Shrinking the slots"):

```
0x000000  boot2 + the bootloader           64 KB   never updated over SysEx
0x010000  slot A                           S       the app (or the updater), linked to run here
A + S     slot B                           S       the app, linked to run here
0x130000  saved rigs                       776 KB  194 sectors of 4 KB (rig_store.nim), from
                                                   the floor (the record's) up
0x1F2000  the kept state                   16 KB   two halves of a log (live_store.nim)
0x1F6000  the slot record                  4 KB    a log of 256 B records
0x1F7000  the simulator's mark             4 KB    (hal/pico/flash.nim)
0x1F8000  rules program                    16 KB   (as before)
0x1FC000  config                           16 KB   (as before)
0x200000  saved rigs, on a bigger chip     to its end (flash_chip.nim)
```

S, the slot size, is one build setting (`ICAP_SLOT_KB` in `dfu/layout.nim`,
576 by default; `ICAP_SLOT_KB=704 ./build_pico.sh` builds the bigger slots the
tests grow to): 576 KB puts B at 0x0A0000 and the saved rigs' floor at
0x130000, the lowest it goes (`RIGS_OFFSET`, fixed: no build puts a rig
below it). The floor is where the slot record says: right above B, raised
as the slots grow, lowered once smaller slots are confirmed. Protocol 14's
firmware and its bootloader had the slots fixed at 640 KB (B at 0x0B0000,
the rigs from 0x150000); a pedal still on 640 KB slots keeps its floor at
0x150000 (162 sectors) until an update brings it this build's.
Everything but more saved rigs sits in the first 2 MB, and boards with 2 MB
stay supported. A write past what the chip has would wrap round onto the
bootloader, so the pedal uses flash past 2 MB only when both its chip (its
JEDEC ID, read at boot: command 9F, capacity 2^byte 3) and its board (`Board.flash_size`:
the STD10's is 8 MB) say it's there: the smaller of the two, and 2 MB when the
chip's answer isn't sensible (not 2-16 MB) or the board doesn't say
(`flash_chip.flash_size`, unit-tested in `test_rig_store`). The emulator's chip
answers as a 2 MB one (`flashLog2` with `flashWrites` says otherwise; without
`flashWrites` it doesn't answer, as stock rp2040js, and the pedal takes 2 MB).
The build declares a 16 MB part to the SDK (`PICO_FLASH_SIZE_BYTES`, whose erase
and program refuse anything past it) and links the app to its slot. The app is ~538 KB of a
576 KB slot (the build says how much is to spare, and the link fails if it
outgrows one: `csource/CMakeLists.txt`). Rules and config don't move, so a
pedal keeps its rig and settings through updates, and through the change of
layout. Saved rigs are kept deflated in 4 KB sectors, any free one (from the
top down), each a part of one rig with a 16-byte header, and a commit record
written last (`rig_store.nim`; SYSEX.md, "Saved rigs"): a rig made in the
editor usually takes one sector, so 194 on 2 MB (255 at most, which an 8 MB
chip reaches: its 1,536 sectors past 2 MB, filled first, from the top).

The kept state is what the pedal remembers of each rig as it was left (its
toggles, lists, knobs, page, the standard switches' and encoder's
values: FIRMWARE-CHANGES 73), keyed by the rig's fingerprint: never part of a
rig, never read over SysEx, never in the uf2 (`tools/mkimage.py` writes only
the bootloader, the slots and the slot record, and fails if anything would
land in the pedal's own regions). It's an append-only log of checksummed
records (24 B header: `ICS1`, sequence, key, length, kind, body CRC-32, header
CRC-32) in one 8 KB half at a time; when one fills, the other half is erased,
each rig still kept copied over, and a seal record written last (with the
firmware's build id): until the seal's there, the old half is the one that
counts, so a power cut at any point leaves the old state or the new. A seal
from another build counts for nothing, so an updated pedal (or one flashed by
hand with another build) starts every rig from its initial values.

The first layout (protocol 10 and before) had two 960 KB slots (A at
0x010000, B at 0x100000) and the slot record at 0x1F0000. Its firmware is
target 4, the second's target 6, and neither takes the other's (NAK 8): a
firmware linked for one map is never written into the other's slots. The
editor, carrying a second-layout firmware (`layout` in its description,
`sim/firmware.mjs`), never offers to update a pedal on the first over SysEx
(`pedal.js`: `firmware.pedal.layoutChanged`): it says to update it by hand,
once, and offers the file. Flashing the uf2 by hand writes the bootloader,
both slots and a record at the new place; the rules and the config are where
they were, so the rig and settings stay. What the old layout left where the
saved rigs are now (its record, its slot B) is never taken for one (no part
or commit with its CRC), and a sector with anything but a part in it is
erased before it's used.

### Flashing by hand, once (a pedal on the first layout, or with the bootloader before)

1. Unplug the pedal; hold BOOTSEL while plugging it back in (or, from a
   computer, a 1200-baud touch on its serial port: `ls /dev/cu.usbmodem*`).
2. `picotool load -x csource/build/icaptain.uf2`, or copy that file onto the
   RPI-RP2 drive. (The editor's **Download the firmware** gives the same file.)
3. It starts on this firmware from slot A with this bootloader, its rig,
   settings and saved rigs as they were. From then on the editor updates it
   over USB, growing its slots when a firmware needs it.

## The build (`build_pico.sh`)

- The app is linked twice, once per slot (`icaptain_a` at 0x010000,
  `icaptain_b` at 0x010000 + S; `csource/CMakeLists.txt` derives their linker
  scripts from the SDK's, without boot2), the updater (`src/icap_updater.nim`,
  `icap_updater`) once for slot A, and the bootloader (`src/icap_boot.nim`,
  `icap_boot`) once at the start of flash with boot2. `ICAP_SLOT_KB` (env, else
  `layout.nim`'s) sets S for all of them; `ICAP_BUILD_DIR` builds elsewhere than
  `csource/build` (`csource/build-704`: the 704 KB build the tests use).
- `tools/mkimage.py` puts them together: `csource/build/icaptain.uf2` holds
  the bootloader, slot A and a first slot record (format 2: A runs, valid, in a
  slot of S; B not placed; the rigs' floor 0x130000, the lowest, or A's end
  if that's higher, so the firmware sees every rig wherever it is), covering the
  record's whole sector. Slot B's image (`icaptain_b.bin`) and the updater's
  (`icap_updater.bin`) come besides it, never flashed by hand: where B goes
  depends on the rigs (moved up for bigger slots, or not), so only an update
  places it. The uf2 is what a pedal is flashed with by hand and what the
  simulator boots; the editor carries it and the two images
  (`sim/firmware.mjs`; `sim/icaptain-sim-b.bin`, `sim/icap-updater.bin`,
  packed by `sim/web/pack.mjs`). Flashing it by hand always starts over: A,
  nothing on trial, rules, config, saved rigs and kept state as they were.
  mkimage fails if A would reach the saved rigs, an image isn't linked for its
  slot or outgrows it, or the updater outgrows 160 KB, and prints each size.
- Sizes (576 KB slots): the app 550,660 bytes (93%, 38 KB to spare), the
  updater 58,620 (57 KB of its 160), the bootloader 28,372 (27 KB of 64). With
  704 KB slots the app has 166 KB to spare.

## The slot record (`dfu/meta.nim`)

A log of 256-byte records in the sector at 0x1F6000, the newest good one
counting. Its first 40 bytes are the first format's (magic `ICFD`, sequence,
the active slot, flags (bit 0 TRIAL), each slot's valid flag, length and CRC,
the trial boots, then a CRC of bytes 0..35 at 36), which the bootloader before
this one reads and writes (its records say 0xFF at 29). The second format
says 2 at byte 29 and goes on at 40: the extension's length (24 for format
2), each slot's place (address and size, u32 each, at 44, 48, 52, 56), the
saved rigs' floor (60), whatever later formats add, and a CRC of the
extension after it. A record torn as it was written (its extension's CRC
wrong) doesn't count: the one before does. A record of the first format is
read as the fixed places (A at 0x010000, B at 0x0B0000, 640 KB each; floor
0x150000), and the next written is of the second. Fields a later format
adds are carried through every record this one writes (the bootloader's
trial counts included), so an older bootloader or firmware never drops them.

## The bootloader (`dfu/boot_flow.nim`, `src/icap_boot.nim`, `csource/icap_boot.c`)

Each boot: read the newest good slot record; take each slot's place from it;
check the slots (valid in the record, a sane place, and a vector table
pointing into it; the CRC too on a trial boot, or when a fallback might be
needed); decide (`dfu/decide.nim`); write what the decision says; jump to the
place (quiet SysTick and the NVIC, VTOR, MSP, the reset handler).

- **A place is sane** (`decide.place_ok`, `usable_places`) when its size isn't
  0, it's 4 KB-aligned, it starts past the boot region and inside the 16 MB
  XIP window, it doesn't touch the record's sector, and it doesn't overlap
  the other slot's (if they overlap, only the active slot's counts). A slot
  whose place isn't sane is bad, and the other slot is booted.
- **Nothing good in the record** (none, or neither slot usable): slot A at
  0x010000 if its vectors look right, else B at 0x0B0000 (the fixed places),
  else BOOTSEL.
- Its tag (`ICAPBOOT`, then its version, 2: `csource/icap_boot.c`) is in the
  boot region: the firmware finds it (`meta.boot_version`) and says it in INFO
  (1: a bootloader without one, from before; it boots only the fixed places).

- **A trial boot** (a new firmware not yet confirmed) counts itself in the
  record before it starts, so a power cut counts as a failed boot too (the
  scoping's watchdog scratch wouldn't), and starts under the watchdog (8 s).
- **After three trial boots without confirming**, or if the active slot is bad,
  it goes back to the other slot and marks the failed one invalid.
- **No record** (an image without one, or the sector torn mid-erase): A if its
  vectors look right, else B, else BOOTSEL (the fixed places, as above).

## The running firmware (`io_core`, `dfu/receive.nim`)

- **Receiving** (SysEx target 6, `SYSEX.md`; 4 on the first layout): BEGIN marks the slot not running
  invalid (so a half-written one is never booted), DATA erases as the data
  reaches each erase unit and programs whole pages, with a running CRC (the image
  doesn't fit in RAM, and a whole slot's erase would hold up BEGIN's answer for
  ~10 s), and checks the first chunk's vector table points into the slot it's
  going to. The unit is a 64 KB block (one block erase, ~150 ms, against ~45 ms
  for each of its sixteen 4 KB sectors) where the block starts on a 64 KB
  boundary and the image's sectors cover all of it, else a 4 KB sector: sectors
  up to the first block boundary when a slot doesn't start on one, blocks, then
  sectors for the image's last part, never past the sector it ends in. A block
  is erased up to 60 KB ahead of its data; that widens nothing a power cut can
  lose, since the slot was marked invalid at BEGIN and nothing outside the
  image's sectors is touched. COMMIT checks the running CRC against BEGIN's, then reads the slot
  back from flash and checks it again; only then a TRIAL record makes it the
  active slot, COMMIT is ACKed, and the pedal restarts.
- **DATA in 1 KB chunks, four in flight** (protocol 7: INFO's chunk and
  window). A chunk is four pages, so each one programs whole pages, and one
  in 64 starts a block (its erase; one in four, a sector, at the edges). Each DATA is ACKed once it's in flash;
  the editor keeps up to four unanswered, and a lost or garbled one sends
  again from the first the pedal hasn't got (go-back-N). The pedal takes only
  the DATA at the offset it's up to, and ACKs again one it has: nothing is
  written twice or out of order, whatever arrives. A block's erase holds up
  its frame's ACK by ~150 ms (a W25Q16JV's most: 2 s; ~0.4 s is a slow part),
  inside the editor's 1.5 s a request; one longer costs a go-back-N resend from
  what the pedal has (the update fails only after four with no progress). While it erases or programs
  (core0 stalled, interrupts off) it reads nothing from USB, and TinyUSB
  doesn't re-arm its OUT endpoint until its FIFO has room: the frames on
  their way wait at the host, NAKed by USB, rather than being dropped. So the
  pedal buffers no window: it needs one frame's RAM (the SysEx assembler's
  1200 bytes, static) and the same transient copies a frame always had
  (`sim/upload_heap_selftest.mjs`: 1 KB frames, four in flight, the heap's
  most in use at once 85.7 KB of 153 KB, as with the uploads; core0's stack
  2984 bytes of 8 KB).
- **On trial**, the firmware feeds the watchdog each pass (writing its load
  itself: the SDK's `watchdog_update()` writes what `watchdog_enable()` set in
  the same image, and only the bootloader called that) and confirms itself
  (a record clearing TRIAL, the watchdog off) on the first HELLO, or after 30 s
  of running if nothing asks. A crash on trial restarts through the watchdog
  (`recovery.nim`) instead of dropping to BOOTSEL, so the bootloader counts it.
- **Deflated** (protocol 15: BEGIN's flags bit 0, with the image's length and
  CRC, and a segment's size, 4-16 KB): the image in segments of that size, each
  a raw deflate stream of its own (the browser's `CompressionStream
  ('deflate-raw')`) after its length (2 bytes, low first). The pedal keeps a
  segment's bytes as they come (16 KB at most, on the heap while it updates)
  and inflates each whole one straight into the slot a page at a time
  (`inflate.nim`'s page sink), the window read back from the flash it just
  wrote, so nothing like an image's RAM is needed. COMMIT checks the stream's
  CRC, that every segment inflated to its whole length and the image to
  BEGIN's, and the image's CRC (as it was written, then read back from flash).
- **Where it goes:** into the slot it isn't running, at the place the
  firmware's slot size (BEGIN, protocol 15) gives it: A always at 0x010000, up
  to B; B at 0x010000 + S. When that isn't where B is now, BEGIN writes the
  record's new places (B marked invalid) before any byte is written.
- **Refused:** BEGIN while the running firmware is still on trial (its fallback
  is the slot it would overwrite; the updater's the exception, below), a
  firmware too big for its slot, one linked for the other slot, one whose CRC
  doesn't match (twice checked), slots that reach the saved rigs (NAK 13: ROOM
  first), slots that move with a bootloader before version 2 (NAK 14), and
  slots that leave the running A no room (NAK 15). Each leaves the running
  firmware and its record as they were.
- **INFO** says the build, that it can update, whether it's on trial, the slot
  it runs from, and (protocol 15) the bootloader's version, B's place, A's
  size, the rigs' floor and the lowest saved rig (`SYSEX.md`).

## Growing the slots

A firmware built for bigger slots (or smaller: "Shrinking the slots") changes where B goes. The
editor knows the slot size of the firmware it carries (the record in its
uf2) and the pedal's places (INFO), and:

1. **Room.** If the new B would reach past the rigs' floor, it sends ROOM
   (protocol 15) with the new B's end. The pedal moves the saved rigs below
   it up, a few a request (`rig_store.make_room`: each copied whole above,
   under a new serial, committed with the same name, id and fingerprint, then
   the old one deleted), answering how many are still in the way; at 0 it
   raises the floor in the slot record, and no rig goes below it again. If
   there's no room above for them all it refuses (NAK 13) before moving
   anything, and the editor says to delete a few saved rigs. A power cut at
   any flash operation of it leaves each rig there once and whole (the copy
   without its commit isn't one; both committed, the newer counts and the
   older's cleared next time); ROOM again finishes it.
2. **From slot A:** the new firmware into B at its new place, as an ordinary
   update (A's place becomes 0x010000 up to the new B), restarted into on
   trial and confirmed.
3. **From slot B:** B can't be written while it runs, and the new B overlaps
   it. So the updater goes into A first, as an ordinary update; the pedal
   restarts into it on trial; the editor finds it (INFO's firmware flags, bit
   6) and sends it the firmware, which goes into B at its new place; the
   pedal restarts into that on trial, and the editor's HELLO confirms it. A
   keeps the updater until the next update replaces it.

The updater (`src/icap_updater.nim`, 64 KB, slot A only: USB MIDI, the SysEx
receiver, `receive.nim`, flash; nothing else) answers HELLO (INFO says it's
the updater, the same build id as the app it came with), BEGIN, DATA, COMMIT,
ABORT and REBOOT; anything else NAK 8. On trial with no editor, it lets the
watchdog restart it after 30 s, so after its three trial boots (~1.5 min) the
bootloader goes back to the firmware in B. Its BEGIN confirms it (the record
it writes clears TRIAL and marks B invalid: the old firmware's being
overwritten); from then on it waits for an editor however long, through power
cuts too, until a firmware's in B. An editor that connects to a pedal running
the updater finishes the update (`firmware.pedal.updater`).

At every step something boots: before the updater's in A, the old firmware in
B; the updater on trial, it or (after three boots) B; once it's confirmed, the
updater, until the new B is whole; the new B on trial, it or (after three
boots) the updater, which takes the firmware again. `sim/dfu_selftest.mjs`
cuts the power at each of them (and part way through the rigs' move and each
image) and finishes the update from wherever it starts.

A pedal whose bootloader came before this (version 1: protocol 14's firmware,
or a firmware updated over SysEx onto one) can't boot from moved slots, so
the firmware refuses them (NAK 14) and the editor never tries
(`firmware.pedal.bootOld`): a firmware with the slots it has (640 KB) would
update over SysEx as ever, and one with other slots (this build's 576 KB
too) says to flash it by hand, once. That writes the new bootloader, slot A
and a record of the second format, never the rigs, the kept state, the
program or the config, so everything the pedal keeps stays; after it, the
editor changes the slots over USB.

## Shrinking the slots

A firmware built for smaller slots than the pedal has (576 KB on a pedal on
640 KB slots, the build before FIRMWARE-CHANGES 107) needs no room: its B
ends below the floor. The editor's update is the same as growing's without
ROOM:

1. **From slot A:** the new firmware into B at its new place (0x0A0000), as
   an ordinary update; A's place becomes 0x010000 up to it (A's image has to
   fit there, else NAK 15: an app bigger than the new slots never shrinks
   them). Restarted into on trial and confirmed.
2. **From slot B:** the updater into A, then the new B from it, as when
   growing (B's new place overlaps the running one).
3. **The floor.** The record written as the new firmware's confirmed (its
   first HELLO, or 30 s) lowers the floor to just above the new B (0x130000
   for 576 KB; `meta.lowered`), and the pedal rescans the store: what the
   slots freed (32 sectors, 128 KB) holds rigs from then on, and nothing
   moves (the rigs stay above the old floor, the store filling from the top).
   Not before: on trial the firmware the bootloader would go back to has
   the floor it knew, and never writes a rig below it. A first-format record
   is never lowered (its places are fixed, the floor right above them).

A power cut at any step leaves what growing's would: something boots (the
old firmware; the updater, on trial or not; the new one on trial), the
record says the floor it had until the confirm, which is one record (trial
cleared and the floor lowered at once). Every rig stays where it was
throughout: no image goes past the new B's end, and the slots' old sectors
above it, a part of B's old image, are read as free sectors (no rig's
magic) until a rig's saved over them. `sim/dfu_selftest.mjs` cuts the power
at each step of both (`--only=shrinkA,shrinkB,shrinkCuts`).

Sent a firmware with bigger slots again (640 KB), a pedal whose floor was
lowered gets ROOM first (the rigs below the new B's end moved up), as for any
bigger slots: the firmware running does it, knowing the floor. Accepted, not
handled: once the floor's lowered, the firmware before (which never puts its
floor below 0x150000) back in charge, only if the bootloader goes back to it
after the confirm (the confirmed slot damaged), wouldn't see the rigs saved
below 0x150000, and its next update into B (to 0x150000) would erase them.

## The editor (`web/editor/app/pedal.js` `update()`, `main/pedal_connect.nim`)

It carries the uf2 it boots its simulator with, slot B's image and the
updater's. A pedal on another build gets the firmware dialog
(`PEDAL-CONNECT.md`); **Update the pedal** makes room and goes through the
updater when the slots change ("Growing the slots"), and sends the image for
the slot it isn't running, deflated to a pedal on protocol 15 (8 KB segments),
at the pace its INFO says (`PedalLink.sendData`: protocol 7's 1 KB chunks, four in flight; a pedal
on protocol 6, the firmware before, 256 bytes one at a time, as it always
took them), with a progress bar, then waits for it to come back: the new
build answering is
success (it's then connected, synced as usual, and the HELLO confirmed it); the
old build answering after it went quiet means the new one didn't start and the
bootloader went back. The cable pulled part way: "The update stopped: the pedal
stopped answering. Was it unplugged? It still runs the firmware it had";
plugged back in, it's found again and can be updated. CRC and other refusals
say what happened, and that it still runs the firmware it had.

An update that stops leaves nothing running: the pedal lost (its port gone)
or let go (Disconnect, mid-send or while it restarts) closes the link it was
on (`PedalLink.close()`), which ends its DATA and every request waiting there
at once, so no frame is sent again after it, even when the pedal is back on
the same port a moment later. Let go, the update says so ("the pedal was
disconnected") and the editor stops looking for the pedal. Refused or timed out
on a connected pedal, its keep-alive starts again.

To time a real update: the browser's console gets a line every 10% (bytes,
seconds, KB/s), one when it's all sent ("firmware sent, 667 KB in … s (… KB/s):
668 DATA frames of 1024 B, 4 in flight, 0 sent again"), and one when the
pedal's back on the new build (the check, the restart and finding it again
included). `update()` returns the same numbers as its `stats`.

## How long it takes

`node sim/dfu_selftest.mjs --bench` updates the emulated pedal at each pace,
the same 604 KB image (618,580 bytes; 410 KB deflated in 8 KB segments by
node's `CompressionStream`, 68%):

| DATA | frames | sending, emulated |
|---|---|---|
| 256 B, one at a time (protocol 6) | 2,417 | 48.3 s |
| 1 KB, one at a time | 605 | 12.1 s |
| 1 KB, four in flight (protocol 7) | 605 | 5.6 s |
| 1 KB, eight in flight | 605 | 5.6 s |
| 1 KB, four in flight, deflated (protocol 15) | 410 | 6.0 s |
| 1 KB, eight in flight, deflated | 410 | 6.0 s |

The emulator's MIDI isn't USB (a 512-byte ring in RAM, read once a 4 ms pass,
answers picked up every 20 ms of emulated time), and its flash erases and
programs take no time, so these show the mechanism: one at a time, each frame
costs a round trip (here 20 ms); with two or more in flight the round trip is
hidden and the ring's rate (~108 KB/s) is the limit. Deflated, a third fewer
bytes cross, but core0 inflates them (the emulator counts the firmware's
cycles: ~2.2 s of CPU for 604 KB, ~450 cycles a byte, with `inflate.nim`
decoding a bit at a time; 4.2 s before it kept the bits in locals), and it
can't take DATA meanwhile: on the emulator's fast ring that's a wash.

A real pedal is (the bytes) / (USB-MIDI's rate, ~40 KB/s of data,
unmeasured) + the flash's own time (the erases: 150 sectors at ~45 ms, ~6.8 s,
before 64 KB blocks; now 9 blocks at ~150 ms and 6 sectors, ~1.6 s, or ~3.9 s
if a block takes 400 ms; and 2,417 page programs at ~0.7 ms, ~1.7 s; core0 does nothing else meanwhile,
and nor does USB) + inflating, deflated (~2.2 s, more if XIP's cache misses
cost what the emulator doesn't charge: say up to ~3.3 s), all one after
another; the round trips are hidden by the window. Raw: ~15 s + ~3.3 s,
~18 s (~24 s with sector erases). Deflated: ~10 s + ~3.3 s + ~2-3 s, ~15-17 s
(~21-22 s before, and a pedal took about 22 s). The link dominates now, then
the flash; deflating wins only while the link is slower than
~70 KB/s (USB-MIDI probably is; the radio certainly is, by far), and costs
time past that. Not measured on a pedal: the console says, as above. The
bench's emulated times don't change with the blocks (nemu's erases take no
time); it prints each update's erases from the emulator's log and what they'd
take at a W25Q16JV's typical times. Lever left: a table-driven Huffman decode (~1.5 KB more RAM while inflating) would cut the
inflating by perhaps half. Growing the slots adds the updater (48 KB
deflated, ~2 s; its 64 KB is one block erase) and a restart when it runs
from B, and ROOM's moves (a few sectors erased and programmed a rig: 4 KB
each, as each saved rig's sectors are its own, among others' in use).

## What's verified where

- **Host tests** (`tests/test_dfu.nim`, in `test_all`): the record, the
  decision's truth table, receiving (lazy erase in 64 KB blocks where they
  start and the image covers them, sectors at the edges, nothing past the
  image's sectors; a block torn by a power cut, the old firmware booted and the
  update sent again; invalid-first, wrong slot,
  CRC, a bad write, too big, during a trial), the bootloader's flow (normal,
  trial counted, confirmed, three boots then back, a damaged trial image, bad
  vectors, the record sector filling), and io_core taking a firmware over SysEx
  (ACKs, the restart, INFO's trial and slot, confirm on HELLO and after 30 s,
  NAKs). The second format: a first-format record read as the fixed places and
  written on as the second, its first 40 bytes the first's, a later format's
  fields carried through the bootloader's records, a torn extension ignored,
  the bootloader's version from its tag; the bootloader at B's new place, and
  back to the other slot for each kind of place that isn't sane (unaligned,
  in the boot region, over the record, past 16 MB, not placed, overlapping),
  an image linked elsewhere or bigger than its place, the fixed places as a
  last resort; growing the slots from A (refused until the floor's raised,
  nothing changed), with the bootloader before (refused, 640 KB still fine);
  shrinking them from A and from B through the updater (no room needed, the
  floor lowered at the confirm and not on trial, nor by a trial that fails;
  a first-format record never lowered);
  the refusals (A left no room, past the kept state, linked elsewhere), the
  updater's steps from B with each cut point bootable, the updater left alone
  going back to B; a deflated image in pieces of every size, a damaged or short
  stream and the wrong image refused, a segment size out of range, and over
  SysEx through io_core. `tests/test_rig_store.nim`: rigs moved out of the
  way (each whole and loadable, the rest left), refused with no room above
  (nothing moved), a power cut at every flash operation of a move (each rig
  there once and whole, then finished), ROOM over SysEx raising the floor
  (kept through a restart, INFO saying it), a full store on 640 KB slots
  updated to smaller ones (the floor where it was on trial, lowered by the
  HELLO that confirms it, every rig kept, the freed sectors used).
- **The emulator** (`sim/dfu_selftest.mjs`: nemu with `flashWrites`, the real
  image): an older pedal updated from the editor's `Pedal`, restarted into B on
  trial, found again on the new build and confirmed; again back into A; a
  pedal on the first flash layout (`sim/old_firmware.sh` builds the last
  firmware on it, `build/old-firmware.uf2`) never updated over SysEx (the
  editor says to by hand, sends nothing, even given an image; its own
  firmware target refuses this build's, and this build refuses target 4),
  then flashed by hand with this uf2 over its flash: this build from A, its
  rig and settings kept, no saved rigs, then updated as usual; a
  firmware that isn't what BEGIN said, and one for the wrong slot, refused with
  the old one still running; the cable pulled at 40%, the old firmware running,
  found again and updated; a new firmware that hangs at start, restarted by the
  watchdog three times, then back on the old one, and a good one going in after;
  updates that stop (let go part way, the cable pulled and put straight back,
  refused at BEGIN, gone quiet, let go while it restarts) with nothing of them
  left running (`sim/timer-watch.mjs`) and no DATA sent after. Growing the
  slots: protocol 14's firmware (`build/old-firmware.uf2`, `sim/old_firmware.sh`)
  with five saved rigs: this build's slots and a 704 KB firmware not offered
  to it (by hand, nothing sent); flashed by hand (the new bootloader, rigs kept, moved low as
  a full store has them), then the 704 KB firmware from A (rigs moved up, each
  read back as it was; B at 0x0C0000); from B through the updater (two
  restarts); refused with no room (nothing in flash changed); a power cut
  before, during and after the rigs' move, half way through each image, and
  at each restart, each starting and finishing the update from there; the
  updater left alone going back to B after three boots. Shrinking them: the
  last firmware on 640 KB slots (`build/slots-640.uf2`, `sim/old_firmware.sh
  7bd4f49 slots-640`), B placed, five rigs right above its slots, running
  from A and from B, updated to this build by the editor's update (B at
  0x0A0000, nothing erased above it, every rig read back as it was, the
  floor lowered to 0x130000 once confirmed, the store 194 sectors), then an
  ordinary update into A; a power cut before each step, half way through
  each image, and at each restart, of both, each starting and finishing the
  update from there with the floor lowered. Each update's erases
  (nemu logs them as the ROM does them, blocks and sectors) are blocks where
  they can be, nothing outside the slot being written but the slot record's
  sector; a power cut in a block's erase ahead of its data (the block torn)
  starts the old firmware, and the update goes through from there.
  nemu emulates the ROM's flash erase/program (`flashWrites`: the ROM's
  `flash_range_erase`/`flash_range_program` entries patched to `BKPT`s that do
  the work) and the watchdog's restart (timer or trigger: everything restarts
  but the flash, the time, the pins and the watchdog's scratch). Off by default,
  so `emu_bench` and the fuzzer still match stock rp2040js.
- **Not covered by either, needs a real pedal:** the real flash erase/program
  under the dual-core lockout at USB speed (the emulator doesn't model their
  timing, or XIP's cache); the watchdog on silicon (the 8 s trial window, the
  SDK runtime's clock setup run a second time after the bootloader's); the
  jump with real peripherals left running; a real USB port vanishing and
  coming back; power cuts mid-erase (the emulator's are torn by hand); a block
  erase's real time and the ACK it holds up; how long an update takes (605 frames, or
  410 deflated, four in flight: the console says, above); the updater on
  silicon (its USB, its watchdog); the bootloader's jump to a moved B; that Chrome and CoreMIDI hold the
  frames on their way while the pedal's USB NAKs them through an erase (if
  they didn't, frames would be lost and sent again: slower, never wrong). The **host engine** can't update at all (it isn't a firmware
  image: no flash, no bootloader; INFO says it can't), and stock rp2040js
  neither writes flash nor restarts.

---

# Milestone 1 (superseded by "As built" above) — self-flash over serial + A/B trampoline (no transport)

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
