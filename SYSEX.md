# iCap'n SysEx protocol (v2)

How a computer talks to the pedal over MIDI: upload a rules program (the
compiled DSL, `src/icaptain/rules/`) or a whole config, and read either back.
The two belong together: the advanced editor splits a whole-pedal document
into a config and a program (`UNIFIED-CONFIG.md`, `rules/document`) and sends
the program first, then the config.
It works over USB-MIDI and over the radio (through a Mate). The device side is
`src/icaptain/sysex/` plus `io_core.handle_sysex`. The web editor (`web/`) has
the host side in JS, and `tests/test_sysex.nim` holds both sides to this
document.

Firmware updates are a separate, later protocol (`SYSEX-DFU.md`). This
protocol leaves room for one as another target.

## Frames

```
F0 7D 49 43 <cmd> <seq> <body...> F7
```

- `7D` is MIDI's non-commercial manufacturer ID. That's fine for development.
  **A shipping product needs its own ID** (MMA/AMEI), and changing it means
  changing `SysexId` in `sysex/codec.nim` and the web editor.
- `49 43` ("IC") separates our frames from other people's `7D` traffic.
- `seq` is 0..127, chosen by the host. Replies echo it.
- Every byte between F0 and F7 is 7-bit. The device ignores any frame that
  isn't ours.
- The longest frame the device accepts, F0..F7 inclusive, is **600 bytes**.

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
| 10 | BEGIN | target, length `num5`, crc `num5` | ACK 0 / NAK |
| 11 | DATA | offset `num3`, packed bytes (≤ 256 before packing) | ACK next offset / NAK |
| 12 | COMMIT | — | ACK length (stored and applied, live) / NAK |
| 13 | ABORT | — | ACK |
| 14 | CLEAR | target | ACK / NAK |
| 15 | REBOOT | — | ACK, then the pedal restarts |
| 16 | READ | target, offset `num3` | DATA_OUT / NAK |

Device → host:

| cmd | name | body |
|---|---|---|
| 40 | ACK | status 0, value `num5` |
| 41 | INFO | protocol version, chunk size `num2`, rules max `num3`, config max `num3`, stored rules length `num3`, stored rules crc `num5`, config length `num3`, config crc `num5`, firmware name (ASCII) |
| 42 | NAK | error, value `num5` |
| 43 | DATA_OUT | offset `num3`, total length `num3`, packed bytes (≤ 256 before packing; none at the end) |

INFO's byte offsets in the body: version 0, chunk 1, rules max 3, config max
6, rules length 9, rules crc 12, config length 17, config crc 20, firmware
from 25.

### Targets

| id | what | stored | applied |
|---|---|---|---|
| 1 | rules program (`rules/program` format) | 16 KB flash region at 0x1F8000 | at once |
| 2 | config: the `config_blob` (system, controls and palette JSON, then the advanced source if any) | the config region at 0x1FC000 | at once |

- **Applied live, keeping state.** No restart: a program keeps the memories,
  knob values and snapshots it still has (matched by memory id and type), a
  config the state of every control that still sends the same thing, and the
  screen redraws. Nothing is sent when an upload applies.
- **A program runs only with its config.** It runs the controls the config
  marks advanced, and only if its source hash matches the config's advanced
  source. Between the two uploads, or if they don't match, the advanced
  controls are inert; standard ones are never affected.
- **CLEAR** on target 1 removes the program. Target 2 can't be cleared, only
  replaced.

## Reading

READ asks for up to 256 bytes of a target from an offset; DATA_OUT answers
with them and the target's total length. The host asks for each chunk in
turn, and an empty DATA_OUT means the end. The pedal keeps no state between
READs, so a lost reply is just asked for again.

Reading target 2 gives the **live** config, as the pedal would save it now
(it may not have reached flash yet). INFO's config length and CRC are for that
same blob, so an editor can tell whether the pedal changed since it read it.

### Errors (NAK)

| code | meaning | value |
|---|---|---|
| 1 | malformed frame | |
| 2 | whole-item CRC mismatch at COMMIT (the session is dropped) | |
| 3 | DATA at the wrong offset | the offset expected: resend from there |
| 4 | too large for the target (or a READ past the end) | the maximum (the length) |
| 5 | no upload in progress | |
| 6 | the item failed validation (program `verify`, config JSON) | |
| 7 | couldn't store it | |
| 8 | unknown target | |
| 9 | COMMIT before all the bytes arrived | bytes received |

## An upload

```
host                                device
HELLO                     ──▶
                          ◀──       INFO (limits, what's stored)
BEGIN 1, len, crc         ──▶
                          ◀──       ACK 0
DATA @0    (256 bytes)    ──▶
                          ◀──       ACK 256
DATA @256  ...            ──▶
                          ◀──       ACK ...
COMMIT                    ──▶       CRC check, verify, write flash, reload
                          ◀──       ACK len
```

- **Wait for each ACK before sending the next frame.** MIDI has no flow
  control, and the device takes in one frame per main-loop pass.
- **On a lost frame:** a DATA at the wrong offset gets NAK 3 with the offset
  the device wants, and the host resends from there. A DATA the device already
  has is ACKed again. If an ACK goes missing, resend the same DATA after a
  timeout (500 ms is ample on USB).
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
A DATA frame may carry fewer than 256 bytes; the device takes whatever arrives
at the right offset. The lost-frame rules above are what make the radio usable.
