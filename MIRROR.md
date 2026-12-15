# Mirror mode

The editor's simulated pedal showing exactly what a connected real pedal
shows, live. Not by streaming pixels: the editor runs its own copy of core1
(the UI) on everything the pedal's core1 takes from core0, pass by pass, with
the pedal's clock. Only the pedal processes inputs and runs the engine; both
draw the same UI from the same inputs.

It's one firmware with a run-time mode, not a build: the same code runs live
on the pedal, recording on the pedal, and replaying in the editor (the host
engine, `sim/host/`, or later the emulator). The same cut would let the editor
lead and the pedal follow, should that ever be wanted.

This was a spike: it answers whether lockstep holds, and what the stream
costs. Its code is worth keeping; what's left is below.

## The cut

Core1 reads no hardware. Everything it acts on crosses `xcore`: input events,
log entries, the status block, the editor's remote state (MODE, SHOW), and an
uploaded config. Its only other input is its clock: the `now` each pass gets
(`UiApp.tick(now)`, which also feeds LVGL's tick). So a copy of core1 given
exactly what the pedal's core1 took in each pass, and that pass's `now`, runs
the same passes and draws the same frames.

`xcore` has three link modes (`LinkMode`):

- **LM_LIVE**: as before.
- **LM_RECORD**: as live, and everything a pass takes goes in `pass_take`;
  `ui_link_tick` (the pass's end) hands it to `pass_sink`, the recorder
  (`src/icaptain/mirror.nim`), which encodes it.
- **LM_REPLAY**: no core0. A pass takes what its driver put in `pass_take`
  (a decoded pass), and core1's sends (`send_config`, `send_ui_state`,
  `send_command`, `send_out_request`: the encoder's push, MIDI Teach's
  sends) go nowhere. The display flush stays on: that's the point.

`ui_link_begin(now)` marks a pass's start (it replaced the first of the two
`ui_link_tick` calls in `UiApp.tick`).

## The stream

Every byte is 7-bit, so it goes in SysEx as it is. Per pass, in the order
core1 takes things (`mirror.nim` has the details):

| record | what | bytes |
|---|---|---|
| empty pass | a pass that took nothing; the opcode is its dt (0..63 ms) | 1 |
| PASS dt … END | a pass that took something | 3 + its records |
| CONFIG | an uploaded config: its fingerprint (FNV-1a of its blob), and its blob (7-to-8 packed) unless the stream sent that config before (the last 4 are remembered both ends) | ~870 with blob (band-rig), ~8 without |
| REMOTE, STATUS | the byte runs that changed since the last one | a few to ~200 |
| LOG | an entry, field by field (time relative to the pass) | 6–7 |
| INPUT | an event, field by field | 5–6 |
| BOOT | core1's starting config, as CONFIG (always with its blob) | ~870 |

A config is rebuilt the way a boot reads one: the first-run rig, its blob
over it; the advanced source never goes (core1's copy holds only a stand-in,
and the stream says whether it does). The player checks the rebuilt config's
fingerprint against the recorded one.

## What the spike proved

`sim/host/mirror_selftest.mjs`: two host engines. A is a whole pedal,
recording from boot (`icap_mirror_record`). B is core1 alone
(`icap_mirror_boot`), fed A's stream after every one of A's passes
(`icap_mirror_feed`), which must run exactly one pass. After every pass the
harness compares, exactly:

- the frame signature (`UiApp.frame_sig`),
- a hash of core1's whole state, every field of `UiApp` (the nav stack,
  menus, MIDI Teach, knob edit, the view's log and config, …:
  `sim/host/model_hash.nim`),
- the framebuffer, byte for byte.

All of them hold for every pass (19,107 of them, 75 s of pedal time) through:
boot; idle; a MIDI flood into the log (50 msgs/s); switches on a rules
program; hold to setup and back; menus with a value edit; knob editing (hold
a switch, step knobs, blink, its 10 s timeout); the editor's MODE and SHOW
(locked, released to stay, menus carried on); the brightness popup and its
timeout; MIDI Teach on the pedal (push sends, "Sent", 1.2 s on to the next)
and from the editor (SEND_MIDI, SHOW sent); settings written by the editor;
a config upload in the middle of a menu; uploads back and forth (one config
by fingerprint only). B's screens at each step are written as PNGs for a look.
`ICAP_MIRROR_SABOTAGE=1` puts one pass's clock 1 ms off: the harness catches
it at that pass.

`tests/test_mirror.nim` covers the codec (round trips, 7-bit, incremental
feeding, configs by fingerprint), REPLAY's takes and discarded sends, and
MIRROR_TEST.

The hold ring's progress was the one float in core1's own code; it's integer
now (`Ui.hold_percent`).

### What it costs (the encoded stream, from the harness)

| scenario | B/s | biggest pass |
|---|---:|---:|
| idle at home | 252 | 10 B |
| boot, then idle | 330 | 216 B |
| MIDI flood into the log (50 msgs/s) | 650 | 9 B |
| switches on a rules program | 370 | 29 B |
| hold to setup and back | 258 | 8 B |
| menus, a value edit | 273 | 8 B |
| knob editing | 264 | 47 B |
| the editor's MODE and SHOW | 294 | 16 B |
| brightness popup | 279 | 16 B |
| MIDI Teach | 270 | 16 B |
| settings from the editor (2 writes) | 1320 | 869 B |
| a config upload mid-menu | 452 | 755 B |
| uploads back and forth | 540 | 975 B |

Mostly it's one byte a pass: the host engine runs a pass every 4 ms (250/s).
On the pedal core1 only runs when woken (core0 sent something, an LVGL timer
is due, or 30 ms at most), so idle there should be nearer 35 B/s (not
measured). A config costs
~870 bytes once. Everything else is noise next to USB.

### USB: prepared, not yet measured

MIRROR_TEST (SYSEX.md, 0x27; `src/icaptain/sysex/mirror_test.nim`) has the
pedal stream N bytes of a test pattern back in MIRROR frames (0x46), at the
lowest priority: last in core0's pass, and a frame only when TinyUSB takes it
at once (`usb.midi_try_write`). It never waits: if nothing fits, it tries next
pass. If only part of a frame fits, the rest is sent before anything else
(by it or by `midi_write`), so a channel message can never land inside a
SysEx frame. It does nothing unless asked, ends by itself, and `bytes` 0 stops
it: safe to ship.

To measure a real pedal (with a firmware that has it): serve the repo
(`python3 tools/serve.py`), close the editor, open
`/web/tools/mirror-throughput.html` in Chrome, Sweep. It reports data and wire
KB/s per frame size, how often USB had no room, and how long the pedal takes
to answer HELLO while it streams against idle (what the stream costs
everything else). `sim/mirror-measure.mjs` is the shared measuring code.

On the simulators (`node sim/mirror_bench.mjs`, both engines), there's no USB
(a 512-byte ring in RAM the simulator reads), so the numbers are only the
mechanism's: 7.6 KB/s of data at 48-byte frames one a pass, 19 KB/s at 96
one a pass, 77 KB/s at 96 four a pass, 170 KB/s at 192 four a pass, every
frame whole and in order, HELLO as quick as idle, and a switch's MIDI out
whole in the middle of it. The mirror needs well under 1 KB/s, with ~1 KB
bursts on an upload, so even 96-byte frames one a pass would do; the real
question for the pedal is what the stream costs core0's MIDI, which is what
the page's HELLO column is for.

## What's left, and its scope

1. **The pedal's transport** (2–3 days). Core1 encodes as it records (the
   recorder is in `mirror.nim` already; on the pedal, encode a config at
   once rather than copying it into `pass_take`), into a ~4 KB byte ring to
   core0 (no pass takes 1 KB: the biggest seen was 975 B). Core0 sends it as
   MIRROR frames with stream offsets through `midi_try_write`, while an
   editor has asked for it (a SUBSCRIBE flag, with its lease). A full ring
   drops data and marks a gap: the editor resyncs (item 3). Core1 never waits.
2. **The editor** (2–3 days). A mirror host engine in the editor (the
   exports exist: `icap_mirror_boot`, `icap_mirror_feed`), fed from
   `PedalLink.onMirror`, drawn in the sim's place while a real pedal is
   connected; the sim's own inputs go to the pedal (INPUT) instead. The
   backlight is core0's: send a record for it, or work it out from the
   config's brightness.
3. **Joining mid-session, and resync** (4–6 days). The spike starts from
   boot only. Joining needs a snapshot of core1: the `UiApp` (its nav stack,
   menu state, MIDI Teach, knob edit, the view's 1000-entry log ~12 KB and
   config), the stream's status and remote baselines, and render state. The
   render side is the hard part (LVGL's objects, list scroll offsets,
   animations, `render.nim`'s globals): rather than serialize it, a snapshot
   should reset rendering on both ends at the same pass (drop the built
   screen, rebuild from scratch: one full redraw on the pedal), so only the
   model needs to go. The model hash's field walk shows what that model is.
   Snapshot ~2–3 KB plus the log.
4. **Divergence detection** (1 day). A CHECK record every so often (the
   frame signature and a state hash): on a mismatch the editor asks for a
   snapshot.
5. **The ARM build against the host's** (1–2 days). The spike's two sides
   are the same wasm build; the pedal's is ARM (gcc, `--opt:size`,
   `--mm:atomicArc`, against the host's clang, `--opt:speed`, `--mm:arc`). Raw STATUS/REMOTE deltas assume the same struct layout on both
   (true today: 32-bit little-endian, same Nim types): put a layout hash in
   BOOT. Then a nemu run (the real uf2, recording) feeding a host mirror,
   compared the same way, would show any ARM/wasm difference (floating
   point in LVGL drawing, uninitialized memory) before the pedal does.
6. **Measure USB on the pedal** with the page, once a firmware with
   MIRROR_TEST is on it.

So the full feature is roughly 10–16 days beyond this spike.

## Doubts

- Lockstep is proven host against host. ARM against wasm is not (item 5);
  if they differ it will be in drawing, not the model, and the frame
  comparison will show where.
- The config round trip relies on the blob carrying everything core1 uses.
  It does for every scenario here (the whole-state hash includes the
  config), but a field added to `Config` and not to the blob would only show
  up as a divergence.
- A dual-core pedal's core1 sees core0's state change mid-pass (the
  seqlocked status); recording what core1 took (not what core0 sent) makes
  that a non-issue, but the recorder's own cost on core1 (a status compare,
  ~670 bytes, when the status changes) is unmeasured on silicon.
