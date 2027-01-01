# Mirror mode

The editor showing exactly what a connected real pedal's screen shows, live.
Not by streaming pixels: the editor runs its own copy of core1 (the UI) on
everything the pedal's core1 takes from core0, pass by pass, with the pedal's
clock. Only the pedal processes inputs and runs the engine; both draw the
same UI from the same inputs. The editor's own inputs on that screen (its
buttons, scrolling and clicking it) go to the pedal (INPUT), and come back
in the stream as the pedal took them.

It's one firmware with a run-time mode, not a build: the same code runs live
on the pedal, recording on the pedal, and replaying in the editor (the host
engine, `sim/host/`). The pedal leads and the editor follows; the same cut
would let the editor lead, should that ever be wanted.

## The cut

Core1 reads no hardware. Everything it acts on crosses `xcore`: input events,
log entries, the status block, the editor's remote state (MODE, SHOW), and an
uploaded config. Its only other input is its clock: the `now` each pass gets
(`UiApp.tick(now)`, which also feeds LVGL's tick). So a copy of core1 given
exactly what the pedal's core1 took in each pass, and that pass's `now`, runs
the same passes and draws the same frames.

`xcore` has three link modes (`LinkMode`):

- **LM_LIVE**: no recording.
- **LM_RECORD** (the pedal's, from boot): as live, and each take is handed
  to `rec_sink` as core1 takes it (`ui_link_begin` the pass's start,
  `ui_link_tick` its end). `ui_mirror.nim` ties that to the session in
  `mirror.nim`, which records only while an editor wants the stream.
- **LM_REPLAY**: no core0. A pass takes what its driver put in `pass_take`
  (a decoded pass), and core1's sends (`send_config`, `send_ui_state`,
  `send_command`, `send_out_request`: the encoder's push, MIDI Teach's
  sends) go nowhere. The display flush stays on: that's the point.

## On the pedal

- **Core1** encodes each take into `xcore.mirror_ring` (4 KB, bytes; core1
  writes, core0 reads) as it takes it, a pass at a time: a pass is published
  whole or not at all. With no room for one, it writes a gap marker instead
  and the stream ends there (a new one starts once there's room). Core1 never
  waits.
- **Core0** (`sysex/mirror_tx.nim`) sends the ring's bytes on as MIRROR
  frames (0x46: seq the stream's epoch, the body its offset `num5` and up to
  96 bytes), last in its pass, one frame a pass, and only when USB takes it
  at once (`midi_try_send`, as MIRROR_TEST: it never waits, a frame it
  couldn't send goes whole next pass, so a channel message can't land inside
  one). Bytes wait up to 10 ms for more to fill a frame.
- **MIRROR_SUB** (0x28, SYSEX.md): 0 off, 1 on (again: the lease renewed),
  2 on from a new start; a lease as SUBSCRIBE's. Core0 tells core1 by a
  request number (`set_mirror_want`): a new one has core1 start a new stream
  (a new epoch), and core0 drops what's in the ring and skips to it. With no
  editor core1 records nothing.

## The stream

Every byte is 7-bit, so it goes in SysEx as it is. Records (`mirror.nim` has
the details):

| record | what | bytes |
|---|---|---|
| empty pass | a pass that took nothing; the opcode is its dt (0..63 ms) | 1 |
| PASS dt … END | a pass that took something | 3 + its records |
| CONFIG | an uploaded config: its fingerprint (FNV-1a of its blob), and its blob (7-to-8 packed) unless the stream sent it before (the last 8 are remembered both ends); one with a blob over 2 KB starts a new stream instead (it's sent ahead, below) | ~870 with blob (band-rig), ~8 without |
| REMOTE, STATUS | the byte runs that changed since the last one | a few to ~200 |
| LOG | an entry, field by field (time relative to the pass) | 6–7 |
| INPUT | an event, field by field | 5–6 |
| CFGFILL | ahead of a SYNC: a piece (≤ 1 KB) of one of core1's configs | ≤ ~1.2 KB |
| LOGFILL | ahead of a SYNC: a run of ≤ 64 of core1's log entries | ≤ ~450 |
| SYNC | the stream's start: its layout, core1's whole model | ~370 |
| CHECK | the last pass's frame signature and a hash of the model, once a second | ~12 |
| GAP | the pedal's ring had no room: this stream ends | 1 |
| BOOT | a stream from core1's starting config (tests) | ~870 |

A config is rebuilt the way a boot reads one: the first-run rig, its blob
over it; the advanced source never goes (core1's copy holds only a stand-in,
and the stream says whether it does). The player checks the rebuilt config's
fingerprint against the recorded one.

### A stream's start

A stream can start at any time: when the editor connects, asks again, or
after a gap. Core1, before a pass (nothing taken yet):

1. A marker with the new epoch (core0's: the next frame is at offset 0).
2. Its configs not yet sent, a 1 KB piece a pass (CFGFILL), and its log's
   entries, 64 a pass (LOGFILL), each only with 1 KB of the ring to spare.
   The passes meanwhile aren't recorded. The log runs on meanwhile (a MIDI
   flood: ~1000 entries a second): LOGFILL goes on up to where it stands until
   at most 128 entries are newer, so the SYNC that carries them fits the ring.
3. The snapshot (SYNC): the stream's layout hash (below), the model's shape
   (its types' and fields' names) and the board's name, then the whole
   `UiApp`, field by field (`put_model`, generic: numbers as varints,
   strings and lists with their lengths, configs by fingerprint, the log as
   it stands with the entries newer than LOGFILL's; the board isn't sent: the
   mirror has its own). Then that pass, recorded.
4. Both ends start drawing over at that pass (`render_reset`): the next
   `draw` builds its screen from scratch, the whole screen is invalidated,
   and LVGL's timers start their periods there, and the frame is drawn
   whatever its signature (`UiApp.start_over`). So the render state (LVGL's
   objects, scroll offsets, animations, `render.nim`'s globals) never has to
   be sent: only the model. On the pedal that's one full redraw; a list
   scrolled away from its selection scrolls back to it.

   **Accepted (the owner, 2026-12-28):** that jump, when an editor connects or
   the mirror asks for a new start, stays. Avoiding it means sending the render
   state too (every list's scroll offset, LVGL's objects and timers,
   `render.nim`'s globals) and keeping it in step on both ends, the complexity
   this design leaves out; the selection itself never moves, and the owner
   hadn't noticed it in use. Should it come to bother anyone, the cheapest fix
   is the scroll offsets alone: sent with the snapshot and set after the
   first `draw`.

The mirror (`take_sync`) takes the snapshot only once it's all there and
makes sense; before then nothing it runs changes.

### Keeping in step

- A frame missing (an offset other than the next) or garbled (its check),
  a stream that makes no sense, or a CHECK the mirror disagrees with: the
  mirror has lost its place. It asks for a new start (MIRROR_SUB 2, not more
  than once a second) and takes up the next stream at its offset 0.
- A gap: the pedal starts a new stream by itself; the mirror waits for it
  (and asks, if none comes within 3 s).
- ARM against wasm: STATUS and REMOTE go as raw bytes, so both ends must lay
  them out alike. SYNC (and BOOT) carry a hash of the stream's format and
  every raw struct's field names, offsets and sizes (`stream_layout`), and the
  model's shape: a mirror from another layout refuses the stream ("another
  layout"). The editor only makes a mirror when the pedal runs the firmware
  it carries (its host engine is built from the same source).
- CHECK's hash (`snapshot_hash`) is the snapshot's bytes hashed (configs by
  fingerprint, the whole log), so the pedal needs no second walk of the model.

## The editor

`web/editor/app/pedal.js` makes the mirror when a pedal connects running the
firmware the editor carries (state 'connected'; one on other firmware is
held in 'firmware', with no mirror, and the editor says it needs an
update): `IcapMirror.create` (`sim.bundle.js`; the host engine it runs on is
the editor's own, fetched as the page loads, or by `IcapMirror.load()` as a
pedal connects when the editor runs the emulator) makes a `MirrorView`
(`sim/mirror-view.mjs`: the host engine booted with `icap_mirror_boot`) and
attaches it to the pedal's link (`onMirrorStream`, MIRROR_SUB with the
connection's lease, asking again as above). `hasScreen` is then true;
`main/sim.nim` gives it the screen's canvas (`attachScreen`), and `main/playing.nim` paints it as
it paints the simulator's (`lcd.dirty`). The pedal's backlight comes in the
EVENT stream (event 12: 0..100 %): the canvas dims with it (a CSS
brightness filter, 0 dark). With no mirror (a page without IcapMirror, or
`mirror: false`), the screen's place says the pedal's own screen shows it.

## What it costs

### The stream (the host harness, `sim/host/mirror_selftest.mjs`)

| scenario | B/s | biggest pass |
|---|---:|---:|
| idle at home | 263 | 14 B |
| joining mid-session (preloads 1.9 KB, SYNC 370 B) | 341 | 867 B |
| MIDI flood into the log (50 msgs/s) | 664 | 14 B |
| switches on a rules program | 310 | 13 B |
| menus, a value edit | 318 | 194 B |
| knob editing | 332 | 56 B |
| the editor's MODE and SHOW | 304 | 16 B |
| MIDI Teach | 283 | 16 B |
| settings from the editor (2 writes) | 1334 | 869 B |
| a config upload mid-menu | 379 | 754 B |
| uploads back and forth | 381 | 956 B |

Mostly it's one byte a pass plus a CHECK a second: the host engine runs a
pass every 4 ms. On the pedal core1 runs only when woken (core0 sent
something, an LVGL timer is due, or 30 ms at most): on the emulator with the
real uf2 the whole lockstep run averaged 310 B/s, starts and resyncs
included (`sim/mirror_lockstep.mjs`).

### USB, on a real pedal

Measured by the owner (build 627dae1e, `web/tools/mirror-throughput.html`
in headless Chrome on macOS, 256 KB a run, every run complete, no gaps, no
bad frames):

| frame | frames a pass | data KB/s | wire KB/s | USB had no room |
|---|---:|---:|---:|---|
| 48 B | 1 | 7.5 | 11.6 | 0 of 8458 passes |
| 96 B | 1 | 18.6 | | 0 of 3320 |
| 96 B | 4 | 18.5 | | 3317 of 3318 |
| 192 B | 4 | 22.5 | | |
| 256 B | 8 | 24.9 | 26.6 | 2852 of 2853 |
| 256 B | 64 | 24.7 | | |

The pedal to Chrome saturates at ~25 KB/s of data (~27 on the wire): beyond
about one frame a pass TinyUSB's FIFO is full. HELLO's round trip was 9–15
ms idle and a median of 14.6–14.8 ms (max 19–20, none lost) while streaming
flat out. The mirror sends 96-byte frames, one a pass: 18 KB/s available,
20–80 times what it needs; a stream's start (~2–3 KB with band-rig; a 16 KB
rig ~17 KB) takes ~0.1–1 s at that rate, paced by the ring (a preload goes
only with 1 KB of it to spare, a piece a pass) and by the one-frame-a-pass
sender, so the EVENT stream and ACKs keep their room.

### The pedal

- Flash ~24 KB (the app 707 KB of its 960 KB slot); RAM ~6 KB (the 4 KB
  ring, the recorder and CHECK's hasher).
- Core1 (`sim/mirror_perf.mjs`: the real uf2 on the emulator, two cores,
  the instructions core1 ran with and without an editor): +0.2% of a 133 MHz
  core while mirrored (idle: a CHECK's hash, ~0.2 M instructions, once a
  second; a MIDI flood, menus, switches: within ±0.4%), and ~9.6 M
  instructions (~70 ms) spread over the second a stream starts (each
  config's blob made again for each 1 KB piece).

## Tests

- `tests/test_mirror.nim` (in test_all): the codec, the ring and sender
  (whole passes, gaps, no room in USB), MIRROR_SUB, a snapshot's round trip
  (preloads, the log, the log flooded meanwhile, a cut-short or foreign
  one), core1's session (nothing till wanted, a SYNC, a gap and a new stream,
  CHECKs).
- `node sim/host/mirror_selftest.mjs`: two host engines, A a pedal and B a
  mirror fed A's stream; from B's start, after every pass, the frame
  signature, a hash of every field of core1's state
  (`src/icaptain/model_hash.nim`) and the framebuffer, byte for byte, plus
  the stream's own CHECKs. B joins mid-session, gets a new start mid-menu,
  and A's ring overflows. `ICAP_MIRROR_SABOTAGE=1` puts one pass's clock
  1 ms off: it must fail.
- `node sim/mirror_lockstep.mjs`: ARM against wasm over the real SysEx path:
  nemu runs the uf2, the mirror is fed its MIRROR frames; at settled points
  the two screens must be the same pixel for pixel. It joins with the pedal
  in a menu, then a frame is dropped, one garbled, and the mirror's model
  nudged: each must be noticed and the mirror the same again after. Last, a
  new stream is asked for in a MIDI flood: it must come whole and keep coming.
- `node sim/editor_connect_selftest.mjs`: the editor connected to a
  simulated pedal shows its screen, the same pixels, turned from the editor,
  dimmed with its backlight.
- `node sim/mirror_perf.mjs`: core1's cost (above).

## Doubts

- Not yet run on a real pedal. The emulator runs the real uf2 on two cores,
  but not USB's timing; MIRROR_SUB's frames go the way MIRROR_TEST's did.
- The snapshot is generic (every field of `UiApp`): a field added that holds
  a ref, a pointer or a float won't compile into it (on purpose: it needs a
  form). A module-level variable core1 reads (outside `UiApp` and the render
  state reset at a start) would go unseen until a CHECK or the screens
  differ; there's none today.
- A mirror shows a frame ~30 ms after a stream's start (LVGL's refresh
  period starts over there); until then the pedal shows its last frame.
- The ring is 4 KB; a pass that doesn't fit (none seen above ~970 B) breaks
  the stream, and a rig over 2 KB uploaded while mirrored starts a new one.
- A MIDI flood heavier than ~1 KB/s of log for long, with USB slow, could
  fill the ring and loop through new starts; each costs ~2–3 KB.
