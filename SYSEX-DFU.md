# SysEx firmware update

**Status:** built (2026-12-15), design B over USB-MIDI: the editor updates a
pedal to the firmware it carries. Verified on the emulator and in host tests;
**not yet run on a real pedal** (see "What's verified where"). The scoping
below is kept for the why; "As built" is what the code does, and supersedes
the Milestone 1 notes after it (and `SYSEX-DFU-M1-SPEC.md`).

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

The second layout (firmware from protocol 11; INFO's firmware flags, bit 4):

```
0x000000  boot2 + the bootloader           64 KB   never updated over SysEx
0x010000  slot A                           640 KB  the app, linked to run here
0x0B0000  slot B                           640 KB  the app, linked to run here
0x150000  saved rigs                       648 KB  162 sectors of 4 KB (rig_store.nim)
0x1F2000  the kept state                   16 KB   two halves of a log (live_store.nim)
0x1F6000  the slot record                  4 KB    a log of 256 B records
0x1F7000  the simulator's mark             4 KB    (hal/pico/flash.nim)
0x1F8000  rules program                    16 KB   (as before)
0x1FC000  config                           16 KB   (as before)
0x200000  saved rigs, on a bigger chip     to its end (flash_chip.nim)
```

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
and program refuse anything past it) and links the app to its slot. The app is ~510 KB of a
640 KB slot (the build says how much is to spare, and the link fails if it
outgrows one: `csource/CMakeLists.txt`). Rules and config don't move, so a
pedal keeps its rig and settings through updates, and through the change of
layout. Saved rigs are kept deflated in 4 KB sectors, any free one (from the
top down), each a part of one rig with a 16-byte header, and a commit record
written last (`rig_store.nim`; SYSEX.md, "Saved rigs"): a rig made in the
editor usually takes one sector, so 162 on 2 MB (255 at most, which an 8 MB
chip reaches).

The kept state is what the pedal remembers of each rig as it was left (its
toggles, lists, knobs, snapshots, page, the standard switches' and encoder's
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

### Flashing by hand, once (a pedal on the first layout)

1. Unplug the pedal; hold BOOTSEL while plugging it back in (or, from a
   computer, a 1200-baud touch on its serial port: `ls /dev/cu.usbmodem*`).
2. `picotool load -x csource/build/icaptain.uf2`, or copy that file onto the
   RPI-RP2 drive. (The editor's **Download the firmware** gives the same file.)
3. It starts on this firmware from slot A, its rig and settings as they were.
   From then on the editor updates it over USB as before.

## The build (`build_pico.sh`)

- The app is linked twice, once per slot (`icaptain_a`, `icaptain_b`;
  `csource/CMakeLists.txt` derives their linker scripts from the SDK's, without
  boot2), and the bootloader (`src/icap_boot.nim`, `icap_boot`) once at the
  start of flash with boot2.
- `tools/mkimage.py` puts them together: `csource/build/icaptain.uf2` holds
  the bootloader, both slots and a first slot record (A runs, both valid, their
  lengths and CRCs), covering the record's whole sector. That's what a pedal is
  flashed with by hand, what the simulator boots, and where the editor finds
  the slot image it sends (`sim/firmware.mjs`). Flashing it by hand always
  starts over: A, nothing on trial, rules and config kept.
- The bootloader is ~27 KB of its 64 KB (Nim, the SDK's runtime).

## The bootloader (`dfu/boot_flow.nim`, `src/icap_boot.nim`, `csource/icap_boot.c`)

Each boot: read the newest good slot record; check the slots (valid in the
record and a vector table pointing into the slot; the CRC too on a trial boot,
or when a fallback might be needed); decide (`dfu/decide.nim`); write what the
decision says; jump (quiet SysTick and the NVIC, VTOR, MSP, the reset handler).

- **A trial boot** (a new firmware not yet confirmed) counts itself in the
  record before it starts, so a power cut counts as a failed boot too (the
  scoping's watchdog scratch wouldn't), and starts under the watchdog (8 s).
- **After three trial boots without confirming**, or if the active slot is bad,
  it goes back to the other slot and marks the failed one invalid.
- **No record** (an image without one, or the sector torn mid-erase): A if its
  vectors look right, else B, else BOOTSEL.

## The running firmware (`io_core`, `dfu/receive.nim`)

- **Receiving** (SysEx target 6, `SYSEX.md`; 4 on the first layout): BEGIN marks the slot not running
  invalid (so a half-written one is never booted), DATA erases each 4 KB sector
  as the data reaches it and programs whole pages, with a running CRC (the image
  doesn't fit in RAM, and a whole slot's erase would hold up BEGIN's answer for
  ~10 s), and checks the first chunk's vector table points into the slot it's
  going to. COMMIT checks the running CRC against BEGIN's, then reads the slot
  back from flash and checks it again; only then a TRIAL record makes it the
  active slot, COMMIT is ACKed, and the pedal restarts.
- **DATA in 1 KB chunks, four in flight** (protocol 7: INFO's chunk and
  window). A chunk is four pages, so each one programs whole pages, and every
  fourth starts a sector (its erase). Each DATA is ACKed once it's in flash;
  the editor keeps up to four unanswered, and a lost or garbled one sends
  again from the first the pedal hasn't got (go-back-N). The pedal takes only
  the DATA at the offset it's up to, and ACKs again one it has: nothing is
  written twice or out of order, whatever arrives. While it erases or programs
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
- **Refused:** BEGIN while the running firmware is still on trial (its fallback
  is the slot it would overwrite), a firmware too big for a slot, one linked for
  the other slot, one whose CRC doesn't match (twice checked). Each leaves the
  running firmware and its record as they were.
- **INFO** says the build, that it can update, whether it's on trial, and the
  slot it runs from (`SYSEX.md`).

## The editor (`web/editor/app/pedal.js` `update()`, `main.nim`)

It carries both slots' images in the uf2 it boots its simulator with. A pedal
on another build gets the firmware dialog (`PEDAL-CONNECT.md`); **Update the
pedal** sends the image for the slot it isn't running, at the pace its INFO
says (`PedalLink.sendData`: protocol 7's 1 KB chunks, four in flight; a pedal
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
the same 667 KB image (683,020 bytes):

| DATA | frames | sending, emulated |
|---|---|---|
| 256 B, one at a time (protocol 6) | 2,669 | 53.4 s |
| 1 KB, one at a time | 668 | 13.4 s |
| 1 KB, two in flight | 668 | 6.7 s |
| 1 KB, four in flight (protocol 7) | 668 | 6.2 s |
| 1 KB, eight in flight | 668 | 6.2 s |

The emulator's MIDI isn't USB (a 512-byte ring in RAM, read once a 4 ms pass,
answers picked up every 20 ms of emulated time), so these show the mechanism:
one at a time, each frame costs a round trip (here 20 ms); with two or more in
flight the round trip is hidden and the ring's rate is the limit. A whole
update there, restart and reconnect included, went from ~61 s to ~14 s.

A real pedal is (frames waited on) × (the round trip: Chrome, CoreMIDI, USB's
polling, ~3-10 ms, unmeasured) + (the bytes) / (USB-MIDI's rate, ~40 KB/s of
data, unmeasured) + the flash's own time (167 sector erases at ~45 ms, ~7.5 s,
and 2,669 page programs, ~1.3 s; core0 does nothing else meanwhile, and nor
does USB). Before: 2,669 × 3-10 ms + ~17 s + ~9 s, ~34-53 s. Now: the round
trips hidden, ~17 s + ~9 s, ~26 s, and the bytes and the erases are what's
left. The erases are the next lever: 64 KB block erases (the ROM's
`flash_range_erase` uses one for an aligned 64 KB, ~150 ms each, up to 2 s)
would make them ~1.6 s instead of ~7.5 s, at the price of a longer stall
each. Not done: measure first.

## What's verified where

- **Host tests** (`tests/test_dfu.nim`, in `test_all`): the record, the
  decision's truth table, receiving (lazy erase, invalid-first, wrong slot,
  CRC, a bad write, too big, during a trial), the bootloader's flow (normal,
  trial counted, confirmed, three boots then back, a damaged trial image, bad
  vectors, the record sector filling), and io_core taking a firmware over SysEx
  (ACKs, the restart, INFO's trial and slot, confirm on HELLO and after 30 s,
  NAKs).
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
  left running (`sim/timer-watch.mjs`) and no DATA sent after.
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
  coming back; power cuts mid-erase; how long an update takes (668 frames,
  four in flight: the console says, above); that Chrome and CoreMIDI hold the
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
