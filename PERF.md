# Main-loop performance notes (2026-12-10)

How the core0 main loop's cost was measured and cut, what is left, and what has
not been verified on silicon. All numbers are from the rp2040js sim idling on the
home screen (single-core: the UI render runs inline on core0). Guest
instructions per pass are the same on the device; the host speed figures only
apply to the sim.

## Method

A sampling profiler runs the firmware headlessly through `sim/mcp/driver.mjs`. It
samples the guest PC every 16 instructions, maps it to symbols from
`csource/build/icaptain.elf` (`arm-none-eabi-nm`), and counts entries to
`tick_u0__icaptain` to get passes and instructions per pass. To attribute
bootrom time, it walks the stack for return addresses. (The profiler is a
throwaway script and isn't checked in; the approach is easy to redo. The
headline numbers are what `sim/bench.mjs` measures, below.)

## Benchmark: `sim/bench.mjs`

`node sim/bench.mjs` boots `sim/icaptain-sim.uf2` headlessly and runs a fixed
script: 2 s idle on the home screen, 20 presses of SW3, a setup-menu walk and a
log scroll. It reports size, heap and stack high-water marks, instructions per
pass, and switch-to-MIDI latency. Pass `--json` for machine-readable output, or
`--uf2`/`--elf` to bench another build (the ELF must match the .uf2).

The caveats from the method above apply. On top of them:
- Latency is emulated time from the switch pin going low to the firmware
  entering its USB-MIDI write.
- Heap is newlib malloc's peak sbrk: Nim, the SDK and TinyUSB. LVGL has its
  own fixed pool in BSS (`LV_MEM_SIZE`), so it isn't in this figure.
- Stack is core0's deepest SP. In the sim that includes the inline LVGL render;
  on silicon the render runs on core1's own 16 KB stack.
- The "press", "nav" and "scroll" maxima are full redraws. In the sim they run
  on core0; on silicon they're core1's work.

Baselines (2026-12-10):

| | main (105290b) | c-to-nim (cde7c8d) |
|---|---|---|
| Flash (text) | 506,656 | 507,400 |
| Static RAM (bss) | 87,548 | 87,544 |
| Heap peak | 33.6 KB of 165.6 KB | 33.6 KB |
| Core0 stack peak | 4,792 B | 4,800 B |
| Boot to main loop | 779 ms, 4.20 M instrs | 742 ms, 1.76 M instrs |
| Idle pass, mean / p95 | 14,794 / 16,943 | 14,795 / 16,948 |
| Core0 busy when idle | 3% | 3% |
| Switch to MIDI | 131 µs | 132 µs |
| Largest redraw (press / nav / scroll) | 3.67 M / 7.19 M / 3.41 M | 3.67 M / 7.17 M / 3.41 M |

c-to-nim's boot is shorter because the panel's clear-to-black now sends whole
rows instead of 57,600 two-byte SPI writes.

## What changed

| Step | Commit | Instrs / pass | Passes / emu-s | Parked | Sim idle speed |
|---|---|---|---|---|---|
| Baseline | — | 89.9k | 860 | 0% | 0.34x |
| Cheap overflow checks (`undef nimEmulateOverflowChecks`) | ba59ee2 | 45.3k | 1563 | 0% | — |
| Battery / VBUS sense every 250 ms | a0545ef | 36.4k | 2087 | 0% | — |
| Single-core redraw only on signature change | 12e2d57 | 18.9k | 3731 | 0% | 0.37x |
| Park cores between passes (1 ms cadence) | 5312f38 | 19.1k | 1000 | 73% | 1.35x |
| No 5 KB struct copies, LEDs streamed on change, lazy config check | d3a8167 | 14.4k | 1000 | 80% | 1.76x |
| Footswitch wake IRQ, 4 ms cadence | 1cf0a0a | 14.7k | 250 | 95% | 6.9x |

The browser sim at 1x realtime went from a fixed ~60% of one host core (while
running at ~0.25x) to ~21%.

Notes on the biggest items:

- **Overflow checks.** Nim's stock `config/nim.cfg` defines
  `nimEmulateOverflowChecks` for every `arm`/`arm64` target. Every checked `int *`
  then becomes `i2d`/`dmul`/`dcmp` soft-double calls into the bootrom, about 48%
  of all time. `config.nims` undefines it for the device build. The old
  `-d:checks:off` only defined a symbol and never disabled anything. Checks were
  always on, and they stay on. (This also affects host builds on an arm64 Mac.
  That's harmless, but worth knowing.)
- **`let x = self.field` on objects** copies the object. In `render_sig`,
  `let eng = self.engine` zeroed and copied the 5.2 KB `Engine` every pass.
  Watch for this pattern in hot code; use a `template` alias or index through
  `self`.

## What's left (per pass, idle home screen)

| Share | What | Notes |
|---|---|---|
| ~28% | `read_adc`: 2 pedals x 17 blocking conversions | ~68 µs of spinning per pass on the device. Options: fewer samples (changes noise behavior), or the ADC's free-running round-robin mode into its FIFO (or DMA) so nothing spins. Not done: it changes pedal filtering and needs a hardware check. |
| ~35% | LED color computation (`led_color` → `resolve_led` → `led_correct`/`scale_brightness`, `set_pixel` compare) for 10 switches | Streaming now happens only on change, but the colors are still recomputed every pass. Could be cached behind a small signature (switch LED indices, palette, brightness, screen/preview state), like `render_sig`. Not done: it's more state to keep in sync for a few k instructions. |
| ~4% | `render_sig` | Needed. |
| ~2% (+ malloc/free) | `read_switches` allocates a new `seq[bool]` every pass | A `var seq` out-parameter would avoid it. Not done: it's a HAL API change in both backends for a small gain. |
| — | Emulator ceiling | rp2040js interprets ~25–35 M guest instr/s on an M2 (about 100 host cycles per guest instruction). A real RP2040 at 125 MHz does ~77 M/s at this code's 1.6 CPI. Full-screen redraws therefore run at ~0.4x in the sim; only a faster emulator (JIT, or hot paths patched in rp2040js) changes that. |

## Code size and optimization (2026-12-17)

The Pico SDK's default build type is Release, so everything was compiled
`-O3` (Nim's `--opt:size` never reached the C compiler: CMake compiles the
generated C). The app is now built `-Os`, except the files that run on every
pass or every frame, which keep `-O3` (`csource/CMakeLists.txt`: `HotNim`,
`HotLvgl`, `HotSdk`). They were picked by counting the instructions each
object file ran in `emu_bench.mjs`'s session on rp2040js (a PC hook, as in
"Method" above, with bootrom time charged to its caller) for an all `-O3` and
an all `-Os` build: the files where `-Os` cost the most instructions per byte
it saved. All `-Os` saved 157 KB but ran 16% more instructions (the Nim runtime,
the LED colors, memcpy/memset calls in place of inline copies); with the hot
files at `-O3` the session runs 1% fewer instructions than all `-O3`, and
core1's work in `mirror_perf.mjs` is 1% lower. When a hot path moves to
another file, rerun that comparison.

Since FIRMWARE-CHANGES 114 (2026-12-31) `io_core` and `ui/model` are `-Os`
too (23 KB; their cost in proportion: core0 3.8% more instructions over
`emu_bench.mjs --dual`'s session, core1 0.9%): the hot Nim files are the
runtime (`system`), the LED colors (`models/palette`), the HAL (`hal/hal`)
and `engine`. Under LTO (FIRMWARE-CHANGES 102) GCC keeps each function's
level wherever it's inlined; `-Oz` builds the same code as `-Os` here, and one
LTO partition a bigger app. The heaviest single cost on core0 was
`publish_status`'s `Status` comparison (about 15% of the session's
instructions): since FIRMWARE-CHANGES 115 its arrays are compared as memory
(core0 13.7% fewer instructions over the dual-core session, `bench.mjs`'s idle
pass 53 k). Left: the program's `word_of` (11%: how often the program's
tables are read each pass) and the comparison's `memcmp` (5.5%: a byte at a
time at the names' unaligned offsets).

## Not verified on silicon

These were exercised only in the sim (dual-core there too since its emulator
runs core1, but its cross-core timing is approximate: `sim/README.md`, "Two
cores"); flash a build and check:

1. **Dual-core idle parking.** core1 parks in WFE on `lv_timer_handler()`'s
   deadline (capped at 30 ms) and wakes on `render_mark_dirty` (SEV). Check
   that animations (switch on-animation, hold ring) stay smooth and that redraws
   aren't delayed.
2. **core0 WFI + 4 ms cadence.** Check that USB-MIDI in and out stay prompt, that
   USB enumeration and the flash save (multicore lockout) still work, and that a
   footswitch press still produces MIDI instantly (wake IRQ). The radio-MIDI
   input is polled every 4 ms; that's fine for a 32-byte FIFO, but worth a
   glance.
3. **LEDs streamed on change.** Check there's no stuck or wrong pixel (there's a
   500 ms refresh as a noise guard).
4. **Power draw.** The current draw at idle should be measurably lower.
