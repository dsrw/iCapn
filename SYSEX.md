# iCap'n SysEx protocol (v15)

How a computer talks to the pedal over MIDI: upload a rules program (the
compiled DSL, `src/icaptain/rules/`) or a whole config, and read either back;
and, for an editor connected to the pedal (`PEDAL-CONNECT.md`), find out who's
there, watch what happens on it, drive it, and set the pedal's own settings.
The two belong together: the advanced editor splits a whole-pedal document
into a config and a program (`UNIFIED-CONFIG.md`, `rules/document`) and sends
the program first, then the config.
It works over USB-MIDI and over the radio (through a Mate). The device side is
`src/icaptain/sysex/` plus `io_core.handle_sysex`. The host side in JS is
`sim/pedal-link.mjs` (`PedalLink`: the simulators' `core.link`, and a real
pedal's over any byte transport), and `tests/test_sysex.nim` and
`tests/test_connect.nim` hold both sides to this document.

A new firmware is an upload too (target 6, below; `SYSEX-DFU.md`), and so is
a rig for the pedal to keep (target 5, "Saved rigs").


## Frames

```
F0 7D 49 43 <cmd> <seq> <body...> <check> F7
```

- `7D` is MIDI's non-commercial manufacturer ID. That's fine for development.
  **A shipping product needs its own ID** (MMA/AMEI), and changing it means
  changing `SYSEX_ID` in `sysex/codec.nim` and the web editor.
- `49 43` ("IC") separates our frames from other people's `7D` traffic.
- `seq` is 0..127, chosen by the host: a new one for each request (the same
  one only to send a request again). Replies echo it.
- `check` is the CRC-32 of `cmd`, `seq` and the body, as `num5`: on every
  frame, both ways (since v4). A frame whose check doesn't match came garbled
  (a byte flipped, lost or added): the device answers it NAK 10 and does
  nothing with it; a host drops it, as if lost.
- Every byte between F0 and F7 is 7-bit. The device ignores any frame that
  isn't ours.
- The longest frame the device accepts, F0..F7 inclusive, is **1200 bytes**
  (a whole 1 KB DATA is 1186; protocol 6 took 600).

### Encodings

- **Numbers** are 7-bit groups, least significant first: `num3` holds 21 bits
  and `num5` holds 32.
- **Binary data** is packed 8→7. Each group of up to 7 bytes becomes one byte
  of their top bits (bit k = byte k's bit 7), followed by the 7 bytes' low
  bits. The cost is 8 bytes on the wire per 7 of data.
- **CRC** is CRC-32/ISO-HDLC (zlib's `crc32`) over the whole item, sent as
  `num5`.

## Commands

Host → device:

| cmd | name | body | reply |
|---|---|---|---|
| 01 | HELLO | — | INFO |
| 10 | BEGIN | target, length `num5`, crc `num5` (6: then the firmware's slot size `num5`, flags (bit 0 deflated), the image's length `num5` and crc `num5`, a segment's KB: protocol 15; target 5: the rig it may replace) | ACK 0 / NAK |
| 11 | DATA | offset `num3`, packed bytes (≤ INFO's chunk before packing: 1024; fewer is fine) | ACK next offset / NAK |
| 12 | COMMIT | — | ACK length (stored and applied, live) / NAK |
| 13 | ABORT | — | ACK |
| 14 | CLEAR | target (5: then a saved rig's serial `num5`) | ACK / NAK |
| 15 | REBOOT | — | ACK, then the pedal restarts |
| 16 | READ | target, offset `num3` (5: then a saved rig's serial `num5`) | DATA_OUT / NAK |
| 20 | SUBSCRIBE | on (1) or off (0), lease seconds `num2` | ACK; EVENT frames follow |
| 21 | INPUT | kind, index, value `num2` | ACK / NAK |
| 22 | MODE | 0 playing, 1 editing | ACK / NAK |
| 23 | SHOW | screen, kind, index | ACK / NAK |
| 24 | SETTINGS_READ | — | SETTINGS |
| 25 | SETTINGS_WRITE | (setting, value `num2`)… | ACK count / NAK |
| 26 | SEND_MIDI | output, (kind, channel, data1, data2)… | ACK count / NAK |
| 27 | MIRROR_TEST | bytes `num5`, frame bytes `num2`, frames a pass | ACK 0 / NAK; MIRROR frames follow |
| 28 | MIRROR_SUB | 0 off, 1 on, 2 on from a new start; lease seconds `num2` | ACK 0 / NAK; MIRROR frames follow (below) |
| 29 | PAGE | page `num2` (0-based) | ACK page / NAK 8 (protocol 8) |
| 2A | DO | what (0 apply a group, 1 flip on/off memory), id (ASCII, 1..64) | ACK 0 / NAK 8 (protocol 9) |
| 2B | RIGS | from serial `num5` | RIG_LIST (protocol 14; "Saved rigs") |
| 2C | PITCH | note, cents `num2` (hundredths, 8192 = 0); none: no pitch | — (never answered; protocol 13; "The tuner") |
| 2E | CALIBRATE | jack (0-based), on (1) or off (0) | ACK 0 / NAK 8 (protocol 18; "Calibrating a jack") |
| 2F | CONTROLLERS | — | CONTROLLER_LIST (protocol 19; "The rig's controllers") |
| 2D | ROOM | below `num5`: a flash address | ACK saved rigs still below it (0: done, and none goes there again) / NAK 13 (no room above for them, nothing moved), 8 (it can't) (protocol 15; `SYSEX-DFU.md`, "Growing the slots") |

Device → host:

| cmd | name | body |
|---|---|---|
| 40 | ACK | status 0, value `num5` |
| 41 | INFO | protocol version, chunk size `num2`, rules max `num3`, config max `num3`, stored rules length `num3`, stored rules crc `num5`, config length `num3`, config crc `num5`, ... (below), firmware name (ASCII) |
| 42 | NAK | error, value `num5` |
| 43 | DATA_OUT | offset `num3`, total length `num3`, packed bytes (≤ 256 before packing; none at the end) |
| 44 | EVENT | events (below); seq counts frames, so a gap shows |
| 45 | SETTINGS | (setting, value `num2`)… |
| 46 | MIRROR | offset `num5`, data; seq: the stream's epoch (MIRROR_SUB), 0 for MIRROR_TEST (both below) |
| 47 | RIG_LIST | how many `num2`, free and total bytes `num5` each, next serial to ask from `num5` (0: no more), then a saved rig after another (protocol 14; "Saved rigs") |
| 48 | TUNER | 1 the pedal's tuner opened, 0 it closed; seq 0, never an answer (protocol 12; "The tuner") |
| 49 | CONTROLLER_LIST | how many (one byte), then each controller: its dialect (0 Akai, 1 MiniLab 3), its name's length (one byte), its name (ASCII) (protocol 19; "The rig's controllers") |

### INFO: who's there

| offset | what |
|---|---|
| 0 | protocol version (19: CONTROLLERS, the Controllers port (EVENT 6's bit 4); 18: CALIBRATE, EVENT 15, SETTINGS 11..18 (each jack's calibration), INPUT 4 a position as the rig reads it; 17: EVENT 14 a bit per controller's dialect, the MiniLab 3's; 16: EVENT 14, the pads' controller, and INFO's config CRC the one the config ends with; 15: a firmware's slots where the slot record says, ROOM, deflated firmware; 14: saved rigs by serial, sent and read deflated, any number; 13: PITCH; 12: TUNER; 11: saved rigs, and a firmware is target 6, for the second flash layout; 10: INPUT 5, a hold at once, and EVENT 13, the screen; 9: DO; 8: PAGE; 7: DATA up to 1 KB, several in flight; 6: the config is binary) |
| 1 | chunk size `num2`: the most bytes one DATA carries (1024; 256 before protocol 7) |
| 3, 6 | rules max, config max `num3` |
| 9, 12 | stored rules length `num3`, crc `num5` |
| 17, 20 | live config length `num3`, crc `num5` |
| 25 | the pedal's unique ID: 8 bytes packed (10). The flash chip's ID; the emulator says "ICAPSIM1", the host engine "ICAPHOST" (its `uniqueId` option) |
| 35 | firmware version: major, minor, patch |
| 38 | the rules program format it runs (11) |
| 39 | mode: 0 playing, 1 editing |
| 40 | flags: bit 0 subscribed, 1 a screen locked, 2 the rig edited on the pedal, 3 its menus in use (a rig upload waits: NAK 11), 4 its advanced controls need their program (it says "connect the editor") |
| 41 | the rig's fingerprint now `num5` |
| 46 | the fingerprint it was last synced to `num5` |
| 51 | the firmware's build id `num5`: a hash of what it was built from (`build_pico.sh`); 0 from the host engine, which isn't a firmware image |
| 56 | firmware flags: bit 0 it takes a new firmware over SysEx (`SYSEX-DFU.md`), 1 it runs a new one not yet confirmed, 2 it runs from slot B, 3 it's another chip's or another board's firmware (the ESP32-S3's, `ESP32-S3.md`, or an RP2040 build for a board other than the STD10, `-d:icap_board`: the editor carries only the STD10's, so it doesn't compare the build or offer its own), 4 its slots are on the second flash layout (protocol 11; without it, one that takes a firmware is on the first), 5 it keeps saved rigs ("Saved rigs"), 6 it's the updater (protocol 15: it takes a firmware into slot B, and answers nothing else) |
| 57 | the window: how many DATA frames a host may send ahead of their ACKs ("An upload"): 4 to a HELLO over USB, 1 over the radio |
| 58 | the bootloader's version (protocol 15): 2 moves the slots where the slot record says; 1 one from before (its slots fixed: A at 0x010000, B at 0x0B0000, 640 KB each); 0 none (the host engine, the ESP32-S3) |
| 59, 64 | slot B's place: its address and size `num5` each (0, 0: not placed yet) |
| 69 | slot A's size `num5` (it starts at 0x010000) |
| 74 | the lowest flash the saved rigs may use `num5` (raised by ROOM) |
| 79 | the lowest a saved rig is at `num5` (0: none) |
| 84 | the rig's id: length (≤ 63), then its characters |
| after | the firmware's name (ASCII, to the end): "iCap'n", or "iCap'n ESP32-S3" |

An editor works only with a pedal on the firmware it carries: the same build
id (`PEDAL-CONNECT.md`, "The pedal's firmware"). Protocol 5 moved the rig's id
from 51 to 57, protocol 7 to 58 (the window before it), and protocol 15 to 84
(the slots' places before it); a host reading an
older pedal reads the protocol and version (offsets 0 and 35, unchanged) to
say what it runs, and from protocol 5 its build and firmware flags (51, 56),
enough to update it. A pedal before protocol 7 has no window: one DATA at a
time, of at most its chunk size (256).

### Targets

| id | what | stored | applied |
|---|---|---|---|
| 1 | rules program (`rules/program` format) | 16 KB flash region at 0x1F8000 | at once |
| 2 | config: the `config_blob`, binary (`config_io.nim`, below) | the config region at 0x1FC000 | at once |
| 3 | the board descriptor (`board.json`, read only): pins, display size and label length, the switches by row (`rows`, furthest from the player first), plus `din` and `radio` | firmware | — |
| 5 | a saved rig: its bundle deflated (protocol 14; "Saved rigs"). Written; READ and CLEAR name one by its serial | free 4 KB sectors of the saved-rig store, written as it comes | — (kept: Load rig, on the pedal) |
| 6 | a firmware (write only): the slot image for the slot it isn't running (INFO's firmware flags say which), as it is or deflated (protocol 15: `SYSEX-DFU.md`) | that slot, written (inflated) as it comes | after COMMIT's ACK, it restarts into it |

Target 4 was a firmware on the first flash layout (960 KB slots, protocol 10
and before); from protocol 11 a firmware is target 6. Neither firmware takes
the other's (NAK 8), so a firmware is never written into slots laid out for
another: a pedal on the first layout is updated by hand, once (`SYSEX-DFU.md`).

- **Applied live, keeping state.** No restart: a program keeps the memories
  and knob values it still has (matched by memory id and type), a
  config the state of every control that still sends the same thing, and the
  screen redraws. Once it's all in (300 ms after its last part), the rig's
  state is sent as it stands (FIRMWARE-CHANGES 73), with no start steps.
- **A program runs only with its config.** It runs the controls the config
  marks advanced, and only if its source hash matches the config's advanced
  source. Between the two uploads, or if they don't match, the advanced
  controls are inert; standard ones are never affected. Send the config
  first, then the program (one the pedal holds already needn't be sent):
  after either half the pedal waits for the other (for as long as a session
  lasts, 10 s, and longer while its menus hold it off) before it says its
  advanced controls need the editor.
- **The rig it has, sent again** (a config whose rig, `rig.nim`, is the one
  it holds) changes nothing but which version it's synced to (`rig_id`,
  `rig_version`): the menus and the controls carry on.
- **Someone using its menus** (a value being changed, a name, a color, a
  question, MIDI Teach, or a menu touched in the last 2.5 s): BEGIN for target
  1 or 2 is refused with NAK 11, and so is a COMMIT if they started meanwhile.
  Send it again once they're done (INFO's flag 3 says when; the editor tries
  every second). An editor's own screens on the pedal (SHOW) aren't anyone's
  menus.
- **CLEAR** on target 1 removes the program. Target 2 can't be cleared, only
  replaced.
- **A firmware** (target 6, only when INFO says it can update) isn't kept in
  RAM: each DATA is written to flash as it comes, in order (a resend of one
  already written is ACKed again, never written twice). BEGIN is refused (7) while the running
  firmware is still on trial; the first DATA (6) if the image isn't linked
  for the slot it's going to; COMMIT (2) if what arrived, or what's in flash,
  doesn't match BEGIN's CRC. Each refusal leaves the running firmware as it
  was. COMMIT's ACK means it's checked and will start next, on trial: the
  pedal restarts ~0.1 s later, and confirms the new firmware at the first
  HELLO (or after 30 s); one that doesn't start goes back to the one before.
  COMMIT's answer lost: whether it took shows in the build INFO says once it's
  back. `SYSEX-DFU.md` has the rest.
- **A config is a rig.** An uploaded config keeps the pedal's own settings
  (below) and each jack's calibration, whatever it says; and the pedal takes
  its fingerprint as the version the rig was synced to, not edited.

### Saved rigs

A pedal (INFO's firmware flags, bit 5) keeps rigs besides the one it plays:
Setup > Rig > Save rig keeps the rig under its name (one of that name, or of
its id, replaced), and Load rig puts one back (keeping the pedal's own settings
and each jack's calibration). None on
the ESP32-S3. A saved rig is its *bundle*: the config's length (4 bytes, LE),
its config blob (the rig's part, with which rig it is: `rig_id`), then its
program (none: no bytes), kept **deflated** (raw deflate, RFC 1951: the
browser's `CompressionStream('deflate-raw')`, zlib's with window bits -15, or
the pedal's own `deflate.nim`), each up to a whole config and a whole program
(16 KB each) before deflating.

They're kept in 4 KB sectors (`rig_store.nim`, which has the format): the
Band rig example (14 KB) deflates to 3.9 KB sent from the editor, one sector, or
4.6 KB saved on the pedal (its own deflate is simpler), two; a rig that
doesn't deflate at all takes up to 9. On a 2 MB
chip the store is the 776 KB below the kept state (194 sectors, at 0x130000;
on a pedal still on 640 KB slots 648 KB, 162 sectors at 0x150000, until an
update to smaller slots lowers its floor: SYSEX-DFU.md, "Shrinking the slots");
on a bigger one, also everything from 2 MB to the chip's end
(`flash_chip.nim`), filled from the top down; at most 255 rigs. Each rig has
a **serial**, counting up: saved again (from the pedal or the editor), it's a
new rig with a new serial, so a serial never names another rig.

- **RIGS** (from serial `num5`: 1 to start) answers RIG_LIST: how many it keeps
  (`num2`, one of each name), its store's free and total bytes (`num5` each),
  the serial to ask from next for the rest (`num5`; 0: that's all), then for
  each saved rig from that serial on, by serial, as many as fit in a frame:
  serial `num5`, fingerprint `num5`, the version it was synced to `num5`,
  edited (1) or not (0), its length as kept (deflated) `num3`, its name
  (length, then packed bytes), its id (length, then packed bytes).
- **READ of 5** with a serial (after the offset) gives that rig's bundle as
  kept: deflated (NAK 8: no such rig; NAK 6: it's damaged). **CLEAR of 5** with
  a serial deletes it (NAK 8: no such rig).
- **BEGIN of target 5** takes one more `num5`: the serial of a rig it may
  replace (0: none). The length and CRC are of the deflated bundle. It goes
  into free sectors; when there are too few, the rig it may replace is
  deleted first; still too few: NAK 12. DATA is written to flash as it comes,
  and COMMIT checks it (2: not what BEGIN said; 6: it doesn't inflate, a
  config this firmware can't read, or a program that doesn't verify), then
  keeps it under its config's name, its version that config's fingerprint (as
  an upload), and deletes any other of that name or of its id (a rig is its id:
  renamed, it's still one) and the rig it replaces. COMMIT's ACK value is its
  serial.
- **The rig it plays keeps its copy** (FIRMWARE-CHANGES 110): when another rig
  takes its place (Load rig, New rig, or a config of another id uploaded), the
  pedal first saves the rig it played again, if it has a saved copy (the newest
  of its id; with no id, of its name) and it changed since, so the list an
  editor reads never has a stale copy of a rig edited on the pedal. A rig with
  no copy isn't saved by itself. New rig makes a rig of its own: a new id,
  never synced.
- **The editor** lists them with its own rigs, one row a rig by its id, and
  saves only the rig open while connected, once the pedal plays it, if the
  pedal has no copy of it (its copy the pedal keeps up to date itself, above);
  its Delete is a CLEAR as well as its own (PEDAL-CONNECT.md, "Your rigs: one
  list").

A saved rig survives a power cut at any point: its parts are written and read
back, then its commit record (with its own CRC) last; one not finished is never
listed, and saving one over another deletes the old one only once the new one
is committed (`test_rig_store` cuts the power at every flash operation of a
save, an overwrite and a delete).

Protocol 11 and 12 named saved rigs by slot (READ and CLEAR of 32 + slot, RIGS
from a slot) and sent bundles as they are; from 13 there are no slots. A pedal
updated to 13 starts with no saved rigs (FIRMWARE-CHANGES 74).

## Reading

READ asks for up to 256 bytes of a target from an offset (256 in every
protocol: the window and the bigger chunk are for uploads); DATA_OUT answers
with them and the target's total length. The host asks for each chunk in
turn, and an empty DATA_OUT means the end. The pedal keeps no state between
READs, so a lost reply is just asked for again.

Reading target 2 gives the **live** config, as the pedal would save it now
(it may not have reached flash yet). INFO's config length and CRC are for that
same blob, so an editor can tell whether the pedal changed since it read it.
The CRC is the one the blob ends with: CRC-32 of the blob before its last 4
bytes (protocol 16; before, INFO's was of the whole blob, its own CRC
included: always CRC-32's residue, 0x2144DF1C, so it told nothing).

### Errors (NAK)

| code | meaning | value |
|---|---|---|
| 1 | malformed frame | |
| 2 | whole-item CRC mismatch at COMMIT (the session is dropped) | |
| 3 | DATA at the wrong offset | the offset expected: resend from there |
| 4 | too large for the target (or a READ past the end) | the maximum (the length) |
| 5 | no upload in progress | |
| 6 | the item failed validation (program `verify`, config JSON), or a setting's value | the setting |
| 7 | couldn't store it | |
| 8 | unknown target (or a screen, control, switch or jack that isn't there) | |
| 9 | COMMIT before all the bytes arrived | bytes received |
| 10 | the frame came garbled (its check didn't match): send it again | |
| 11 | someone's using the pedal's menus: a rig upload waits; send it again once they're done | |
| 12 | no room for another saved rig (BEGIN of target 5, even with the rig it may replace deleted) | |
| 13 | no room for the firmware's slots: saved rigs in the way (BEGIN of target 6: ROOM first), or no room above for them (ROOM) | rigs in the way |
| 14 | its bootloader can't move the slots (one from before protocol 15): flash it by hand, once | |
| 15 | the firmware it runs wouldn't fit the slots asked for | |

### A link that loses or garbles frames

Every request has an answer, and every frame a check, so the host can tell
what got there:

- **No answer** (lost either way, or garbled on its way back) within a timeout
  (a second is ample on USB; allow more around COMMIT), **or NAK 10**: send the
  very same frame again, the same `seq`. A few tries (the editor and
  `icapn-upload` make 4), then tell the user the pedal didn't get it (the
  editor: "The pedal didn't get that. Check the cable.") rather than carry on
  as if it had.
- **A command sent again isn't done again.** For the commands that do
  something (COMMIT, CLEAR, REBOOT, SUBSCRIBE, INPUT, MODE, SHOW, PAGE, DO,
  SETTINGS_WRITE, SEND_MIDI) the device keeps its last 8 answers; the same `seq` and
  check within 3 s gets the same answer, and nothing else happens (so a press
  whose ACK was lost isn't pressed twice). A new request with an old `seq` (it
  wraps) has a different check, or comes later, and is done. BEGIN starts
  over, so it forgets any COMMIT's answer; HELLO, READ, SETTINGS_READ, DATA
  and ABORT are safe to do again.
- **Inputs go one at a time**, each once it's answered, so a press sent again
  can't land after its release.
- **The stream isn't answered.** EVENT frames count `seq` up, so a lost one
  shows as a gap, and a garbled one is seen and dropped. Either way the host
  sends SUBSCRIBE again: the next frame then holds every LED, jack, the page
  and the program's memories as they are (switches, pushes and MIDI in the gap
  are gone; they were moments).

## The rig

### The config's binary form

The pedal reads and writes no JSON config: target 2 and its flash region hold
the config in a compact binary form (`src/icaptain/config_io.nim`), read
straight into the pedal's `Config` a record at a time. The editor and the
tools convert to and from JSON (`config_json.nim`, `rules/document`'s
`build_blob` / `blob_parts`; `rulesc merge pedal.cfg` prints one as a
document).

    "ICB" | format (1) | layout (4, LE) | records... | CRC-32 (4, LE)

A record is a tag byte, its length (a varint) and its body: 1 the system
settings, 2 a switch (one each, in order), 3 the encoder, 4 the push, 5 a
pedal (one each), 6 the palette, 7 the MIDI Teach list, 8 the advanced
source (bytes, never parsed by the pedal), 9 a page (its id and name, in
order; none, or two to eight), 10 a paged switch's record on the page before
it (its index, then the switch; page 1's are the switch records, and a paged
switch a page leaves out does nothing there). A body is its object's fields in
declaration order: a bool a byte, numbers and enums varints (signed ones
zigzagged), strings and lists a count and then their items. `layout` is a
hash of those types, so a blob from a build with other types is refused (its
COMMIT NAKs `invalid`; the editor says the pedal's rig is in an older
format); there is no compatibility across formats. A blob whose CRC, framing
or values don't hold is refused whole; values out of range are brought in
range, and an advanced control keeps only its label, as before.

The system settings end with `group_names` (after `boot_message`): the exclusive groups'
names, Group 1's first, at most 8 (the pedal's keyboard makes up to 12 characters, as a page
name's); "" (or none past the list's end)
is "Group n", a name equal to that is kept as "", and empty ones at the end are dropped.
`split` sends each numbered group's name and `merge` brings a renamed one back (UNIFIED-CONFIG.md,
"Exclusive groups").

The config carries which rig it is, in its system settings: `rig_id` (the
document's `editor.id`), `rig_version` (8 hex digits) and `rig_edited`. The
pedal keeps them: an upload sets the version to the fingerprint of what came,
and a change the pedal's menus make to the rig (not to its own settings) marks
it edited. INFO has all three and the fingerprint now.

The **fingerprint** is `rig.rig_fingerprint`: FNV-1a (32-bit) over the binary
form of the rig's part of the config: the system settings with only the
rig's fields (name, switches, off_level, status, log_midi, encoder_use, boot_message,
group_names, tempo and clock out (`tempo`, `clock_usb`, `clock_din`, `clock_air`);
the rest at their defaults), the controls with each jack's calibration at its
default and no trailing default switches, the palette, the learn list and
the advanced source. The editor computes it
on the config a document becomes (`rig.blob_fingerprint`, the same code), so
the two agree.

## Connecting an editor

### The stream

SUBSCRIBE (on) starts EVENT frames to the port it came in on (again while
on: it starts over). The first holds every LED, jack and the page as they are; after that, what changes. At most
one frame every 20 ms; the LEDs, jacks, page and encoder go as they are at
the frame (a jack when it has moved 2 or reached an end); switches, the push,
MIDI and config changes queue, and past 400 bytes in a frame they're dropped
and counted. The lease: with seconds > 0, the subscription ends that long
after the last frame of ours from that port (an editor sends HELLO to keep
it); ending, the pedal lets go of what the editor held, goes back to playing
and unlocks its screen. SUBSCRIBE off does the same at once.

Each event is a type byte and a fixed length:

| type | event | bytes after the type |
|---|---|---|
| 1 | a switch | index, flags (bit 0 down, bit 1 driven by the editor) |
| 2 | the encoder turned | detents + 64, flags |
| 3 | the encoder's push | flags |
| 4 | a jack | index, position 0..127 (as read, before calibration; one an editor or a controller set, as set) |
| 5 | an LED | index, color 0xRRGGBB `num4`: the switch's color at its own lit or off level, before the pedal's overall brightness (so an editor's drawing reads the same in any room, at brightness 0 too) |
| 6 | MIDI | route (bit 3 sent, else heard; bits 0..2 USB, radio, DIN: on a pedal whose DIN jacks are the radio's UART, the STD10, what's heard there is both; bit 4 USB's Controllers port, protocol 19), status & 0x7F, data1, data2 (0 if none) |
| 7 | the page | `num2` (0x3FFF none) |
| 8 | the config changed on the pedal | flags (bit 0 the rig, bit 1 its own settings), the rig's fingerprint `num5` |
| 9 | events dropped | count `num2` |
| 10 | knob editing (FIRMWARE-CHANGES 32) | the switch editing its knobs (0x7F: it ended), the selected knob; sent when either changes |
| 11 | one of the program's memories | its number `num2`, value + 2^20 `num3`; all at first (and after a program upload), then when one changes; at most 12 a frame, the rest in the next. The program names them (each part of gear and Memories as `<gear>.<part>`: `drive.on`, `amp.option` with its options' names, `amp.volume`), so an editor that uploaded it knows what each is |
| 12 | the screen's backlight | 0..100 % (0: dark); at first, then when it changes (FIRMWARE-CHANGES 50) |
| 13 | the screen (protocol 10) | 0 home, 1 elsewhere or editing knobs on home (what a hold does there: setup from home, else back); at first, then when it changes |
| 15 | a jack being calibrated (protocol 18: CALIBRATE) | index, its reading, its lowest and highest since CALIBRATE `num2` each (the ADC's counts, 0..4095); while it's on, once a frame when one changes (the reading by 8 or more) |
| 14 | the rig's controllers (protocol 16, 17; `CONTROLLERS.md`, "Finding the controller") | 0 the rig plays no controller's pads, knobs or faders; else 1, plus 1 while Akai answers (an Akai Identity Reply to the pedal's Device Inquiry in the last 7 s), plus 2 while Arturia does (a MiniLab 3: its reply names 00 20 6B). 1 is "not answering": not known, not gone (a host may pass no SysEx); an MPK answering is 2, as in protocol 16. At first, then when it changes |

### Driving

INPUT presses as if on the pedal, one input a main-loop pass:

| kind | input | index | value |
|---|---|---|---|
| 1 | a switch | 0-based | 1 down, 0 up |
| 2 | the encoder turns | 0 | detents + 8192 |
| 3 | the push | 0 | 1 down, 0 up |
| 4 | a jack | 0-based | position 0..127 as the rig reads it (after the jack's calibration and its curve; before protocol 18, before them), until the real pedal moves |
| 5 | what holding the push does, at once (protocol 10) | 0 | 0 |

**MODE editing:** inputs are reported, not acted on: no MIDI, no state
change, no LED change, and the menus ignore them (but see SHOW). A press made
while playing still gets its release. Back to playing, a jack moved meanwhile
sends where it is.

**PAGE** (protocol 8) takes the pedal to a page of its rig, 0-based, as the
editor's page tabs do: as a switch going to a page would, but not a touch (the
rig's "when anything is touched" steps don't run). The stream says the page
as ever. NAK 8 for a page the rig doesn't have (or a rig with one page, or no
program); already there, it's ACKed and nothing changes. An editor that has
just sent a rig with a new page sends PAGE after that upload's COMMIT.

**DO** (protocol 9) is the editor's Play clicking the rig: what 0 applies the
group with that id (the document's `groups` key) as an `apply` step does,
sending everything it lists (or, with the id `<gear>.page=<page>`, takes a
controller to one of its own pages, as a step choosing it does: CONTROLLERS.md,
"Pages"); what 1 flips the on/off memory with that id
(`<gear>.<part>`, a toggle) as a step flipping it does: gear that sends sends
its message and runs its `do_on` / `do_off`. Either way the memory, the lights,
the status and the stream follow, as for a step, and it's not a touch. The
program holds each group's steps by its id (program format 11, `applies`).
NAK 8 with no program, or an id it doesn't have (a group that couldn't be
applied, a memory that isn't on/off, or gear a standard control runs: the
pedal runs that control itself, and the program has no say in it). Like
every command that does something, sent again it's answered, not done again.

**INPUT 5** (protocol 10) does what holding the push does, at once: no hold
ring, no second's wait, nothing pressed. Home, it opens setup; in the menus it
goes back, and on the keyboard, a confirm or a value being changed it cancels
or finishes that, as a hold would (`Ui.fire_hold`). Where a hold leads nowhere
it does nothing too: MODE editing, a screen held by SHOW, the editor's MIDI
Teach. A press under way then lets go without a click, as after a hold. The
editor's button under the pedal's screen sends it; EVENT 13 says whether the
screen is home, so the button shows what it will do (setup, or back).

The editor no longer uses MODE editing or SHOW for the selected control (its
one mode: the pedal always plays, `PEDAL-CONNECT.md`); the firmware keeps
both, and the editor still uses SHOW for MIDI Teach and to send the pedal home.

**SHOW** puts a screen up and holds it there. Screens: 0 release (unlock, and
home; kind 1: unlock, and stay on the screen that's up, so the menus carry on
from there), 1 home, 2 setup, 3 the list of controls, 4 a control's settings (kind
1 switch, 2 encoder, 3 expression, 4 push; index 0-based), 5 display, 6
system, 7 palette, 8 MIDI Teach (kind 0 the message, 1 "Sent"; index: the
entry in the pedal's list, below). While it's held: editing, the encoder only moves the
highlight (or scrolls the log at home) and the push and the switches do
nothing; playing, the switches play, the encoder does what it's set to, the
push fires its control, and a hold never leads anywhere. NAK 8 for a screen
or control that isn't there. MIDI Teach held, the pedal's inputs do nothing
either way, and it stays on that entry: the editor moves it on.

### MIDI Teach

**SEND_MIDI** sends messages from the pedal, as the rig's gear would, so gear
in its MIDI learn mode takes them as its own. Output: 0 USB and DIN, 1 USB, 2
DIN. Each message: kind 1 CC, 2 program change, 3 note on, 4 note off; channel
1..16; two data bytes (a program change's second is ignored). One to four
messages; anything else is NAK 1. They show in the stream as the pedal's MIDI
out. The editor sends an entry's messages, then SHOW 8 kind 1 at its index,
and a moment later SHOW 8 kind 0 at the next.

**The pedal's list** is the rig's (controls.json `learn`, which the editor's
upload carries: one string, a line per entry, `gear TAB part TAB messages`,
each message its bytes in hex (`b0177f`), several space-separated; at most 120 entries), then each standard
control's own message that the rig's list doesn't send already: the
switches', the encoder's (when it sends MIDI), the push's and the pedals'.
The editor works the list out as the pedal does (`ui/learn.nim`), so an index
means the same entry on both.

### The pedal's own settings

SETTINGS_READ and SETTINGS_WRITE take them without a config upload, and they
never make the rig edited. A write is all or none (NAK 6, value: the first bad
setting), is saved as a menu change is, and changing the radio applies a
second later (after the reply).

| setting | | values |
|---|---|---|
| 1 | brightness | 0..100 |
| 2 | min brightness | 0..100 |
| 3 | max brightness | 0..100 |
| 4 | show battery | 0/1 |
| 5 | battery charging | 0/1 |
| 6 | radio on | 0/1 |
| 7 | wireless ID | 0..255 |
| 8 | MIDI thru USB | 0/1 |
| 9 | MIDI thru DIN | 0/1 |
| 10 | USB host mode: what USB connects to (`usb_role`) | 0 off (a computer), 1 on (gear; from the next power-on: USB-HOST.md) |
| 11 + 2j | jack j's calibration: its heel (`cal_min`; protocol 18) | 0..4095, the ADC's counts |
| 12 + 2j | ...its toe (`cal_max`) | 0..4095; at least 512 (an eighth of the range) past the heel, else NAK 6 (value: 11 + 2j) |

SETTINGS lists 11 and 12 for each jack the pedal has (STD10: two, 11..14); 0 and 4095 is
the full range, not calibrated. A write of one jack's heel or toe alone is checked
against the other as it is.

### Calibrating a jack

A jack's **calibration** is where the expression pedal plugged in reads at its heel and at
its toe, in the ADC's 12-bit counts (`jack_input.nim`): every reading is stretched from those
to 0..127 before the rig's controls read it (a standard pedal's record and the program
alike), so a pedal that never reaches its ends still sends every value. It's the pedal's own,
never the rig's (it fits the pedal plugged in): an upload, Load rig and the rig's fingerprint
leave it be, and it's saved as the pedal's settings are. The pedal's menus set it (an
expression pedal's settings, Calibrate: rock it heel to toe, then Save; Reset to full range).

An editor does the same with **CALIBRATE** (jack, 1 on): from then on the stream (SUBSCRIBE
first) has EVENT 15, the jack's reading and its lowest and highest since, at full resolution,
and the jack itself sends nothing (as while the pedal's Setup is up; after, it carries on from
where it is);
Save is SETTINGS_WRITE of 11 + 2j and 12 + 2j with that lowest and highest, Cancel CALIBRATE
(jack, 0), which keeps nothing. Unsubscribing ends it too. A host's `PedalLink.calibrate(j, on)`
and `.calibrating` (the latest EVENT 15), and the settings `exp1_cal_min`, `exp1_cal_max`, ...

In gear mode (10 = 1 when the pedal started) the pedal is the USB host of a
MIDI device and answers no SysEx over USB: nothing in this document reaches
it that way (holding footswitch 1 while powering it on brings it back).

### The pedal's screen (mirror mode)

**MIRROR_SUB** (MIRROR.md, FIRMWARE-CHANGES 50) asks for the record stream of
the pedal's UI core: everything its core1 takes each pass, so the editor's
copy of the same firmware's core1 runs the same passes and draws the same
screen. While it's on (and its lease lasts: any frame from the editor renews
it, as for SUBSCRIBE), the pedal sends the stream in MIRROR frames, seq the
stream's epoch (1..127), the body the offset of its first byte in that
stream `num5` and then the bytes (7-bit, up to 96 a frame), closed by the
frame's check like any other. A stream starts at offset 0 with its preloads
and a snapshot (SYNC), so it can be taken up at any time; 1 again (the lease
renewed) keeps the stream going, 2 has the pedal start a new one (the
editor's copy lost its place: a frame missing or garbled, or a CHECK it
disagrees with). The pedal starts a new one by itself after a gap (its 4 KB
ring had no room: the stream's GAP record is the last of that one). Frames go
at the lowest priority, as MIRROR_TEST's: one a pass, and only when USB takes
it at once; the stream's format is in MIRROR.md and `src/icaptain/mirror.nim`.

### The tuner

**TUNER** (`TUNER.md`, FIRMWARE-CHANGES 72) is the one frame the pedal sends
unasked to anyone: whenever its tuner opens or closes (a Tuner switch, a step
on the Pedal's `tuner`, Setup > Tuner, leaving its screen), it sends TUNER, body
1 (open) or 0 (closed), seq 0, on every output: USB, the radio, and DIN where
it has its own wire. Nothing need be subscribed; nothing answers it. It's for
the app's tuner (the AUv3 in `apple/`), which detects pitch only while it's
open and sends the pedal PITCH (below), and it's harmless to anything else
(gear ignores SysEx that isn't its own). For example, open is
`F0 7D 49 43 48 00 01 7C 6B 3C 36 0F F7` and closed
`F0 7D 49 43 48 00 00 6A 0A 20 0E 08 F7`. A host's `PedalLink` gives it to
`onTuner(open)` (the editor's Pedal: `onTuner(open, pedal)`).

**PITCH** (protocol 13) is a tuner reading, to the pedal: what the app's tuner
sends about 25 times a second while the pedal's tuner is up. Body: the note, a
MIDI number (0..127, A4 = 69), then the cents as `num2`, hundredths of a cent
offset by 8192 (8192 in tune; 7792 four cents flat; ±81.91 cents, so a note
and its cents can be split either way within that). No body: no pitch
(nothing sounding; also sent once when the tuner closes). Seq 0 (any is
taken). The pedal reads it only while its tuner is up and never answers it,
not even garbled (no NAK: the next reading's along in 40 ms); closed, it drops
it after comparing its first five bytes. It's a whole reading: once one (or
Fractal's tuner message) has come, the pedal ignores note + pitch bend until
its tuner closes, so other notes on the same cable (pads' colors, a keyboard)
can't throw it off (`TUNER.md`). E♭2 four cents flat is
`F0 7D 49 43 2C 00 27 70 3C 0C 40 05 7A 0F F7`, and no pitch
`F0 7D 49 43 2C 00 51 72 21 47 07 F7`; the firmware's `pitch_frame` makes it,
the app's `PedalSysEx.withPitch` (`apple/TunerKit`).

### The rig's controllers

The pedal's USB has a second MIDI port, "iCap'n Controllers" (cable 1;
`CONTROLLERS.md`, "Where it goes"): what it sends the controllers the rig plays
(their pads' lights, a MiniLab's SysEx, the Device Inquiry) goes there, not on
the main port. Frames of ours are answered on the main port only, but for
**CONTROLLERS** (protocol 19), answered on whichever port asked: for a plugin
passing a controller's MIDI between it and the pedal, to know which it is. No
body; the answer, **CONTROLLER_LIST**, echoes the seq: how many controllers the
rig plays (one byte, 0..127; 0 with no rig, or one that plays none), then each
in the rig's order: its dialect (0 Akai's pad colors, 1 a MiniLab 3), the
length of its name (one byte, at most 63) and the name, the gear's, in ASCII
(any other character `?`). A rig playing one MiniLab 3 named "MiniLab 3",
asked with seq 7E:

```
F0 7D 49 43 49 7E 01 01 09 4D 69 6E 69 4C 61 62 20 33 <check> F7
```

PITCH is read on either port too (it's never answered). Anything else of ours
that comes in on the Controllers port is dropped unanswered, with no NAK.
Before protocol 19 there's no CONTROLLERS (a pedal on 18 doesn't answer it)
and no second port.

### A throughput test

**MIRROR_TEST** (MIRROR.md) has the pedal stream `bytes` of a test pattern
back in MIRROR frames, each `frame bytes` long on the wire (17 of them the
frame: header, offset, check, F7; the data at most 240), at most `frames a
pass` of core0's loop. It runs at the lowest priority: last in core0's pass,
a frame only when USB takes it at once (it never waits, so nothing else the
pedal does is slowed down). Data byte `i` of the frame at `offset` is
`(offset + i) & 0x7f`. After the data, a frame at offset = `bytes` carries the
pedal's counts: its milliseconds from start to end `num5`, data frames sent
`num5`, tries USB had no room for `num5`, passes it ran in `num5`. A new
MIRROR_TEST replaces one running; `bytes` 0 stops it. Up to 16 MB.

## An upload

```
host                                device
HELLO                     ──▶
                          ◀──       INFO (limits, what's stored, chunk 1024, window 4)
BEGIN 1, len, crc         ──▶
                          ◀──       ACK 0
DATA @0    (1024 bytes)   ──▶
DATA @1024                ──▶       (up to `window` sent before the first ACK)
DATA @2048                ──▶
DATA @3072                ──▶
                          ◀──       ACK 1024
DATA @4096                ──▶       (one more for each ACK)
                          ◀──       ACK 2048
...
COMMIT                    ──▶       (once every DATA is ACKed) CRC check, verify, write flash, reload
                          ◀──       ACK len
```

- **DATA in chunks of at most INFO's chunk size** (1024; any fewer is taken
  too, as protocol 6's 256), each at the offset after the one before.
- **Up to INFO's window of them unanswered** (go-back-N). Each ACK's value
  is how much the device has, in order (it ACKs each DATA once it has taken
  it: in RAM for a program or config, written to flash for a firmware). Send
  one more DATA for each ACK that moves it on. A pedal before protocol 7 has
  no window: wait for each ACK before sending the next DATA.
- **Why the window is safe: USB's flow control.** The device takes in what
  TinyUSB holds each main-loop pass (its 512-byte RX FIFO), and handles every
  whole frame in it that same pass; TinyUSB arms its OUT endpoint for the next
  packet only when its FIFO has room for it. A device busy (a flash sector
  erase stalls it ~45 ms, a page program ~1 ms, interrupts off) leaves the
  rest with the host: the USB host controller is NAKed and tries again, and
  nothing is dropped. So the window needs no buffer on the device; it's how
  much the host may have on its way, which hides the round trip (the browser,
  the OS's MIDI, USB's polling) behind sending. The radio has no such flow
  control, so a HELLO over it is told window 1.
- **On a lost frame (go back to the first unanswered DATA):** a DATA after a
  gap gets NAK 3 with the offset the device wants: send again from there, the
  frames still on their way NAKed the same (answers to frames sent before the
  host went back are stale: ignore them). A DATA garbled on the way gets NAK
  10; no answer at all for a while (a second is ample on USB, with the erase
  it may wait behind) is a frame or its answer lost: go back to the first
  unanswered DATA either way. A DATA the device already has is ACKed again,
  never taken twice or out of order. A few goes back without the device
  taking anything more (the editor's `tries`, 4): the link is gone. A COMMIT
  sent again gets its first answer; if even that is lost, INFO's length and
  CRC for the target say whether it was stored.
- **Nothing reaches flash before COMMIT.** The whole item, CRC and validation
  must all be good first, so a broken upload leaves the old program running.
- **An idle session** (no frame for 10 s) is dropped.
- **The bytes are held in RAM** until COMMIT (at most 16 KB, for the session
  only).
- **COMMIT stalls the pedal** for one flash sector erase per 4 KB written
  (~50 ms for a typical program), the same as a config save. Allow a second
  before calling its ACK missing.

## Over the radio

The radio link drops bytes now and then, so smaller chunks retry more cheaply.
A DATA frame may carry fewer than INFO's chunk; the device takes whatever
arrives at the right offset. It has no flow control, so a HELLO that came over
the radio gets window 1: one DATA at a time. The lost-frame rules above are
what make the radio usable.
