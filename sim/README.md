# iCap'n simulator

Runs the **real iCap'n firmware `.uf2`** for the MIDI Captain STD10 in
[rp2040js](https://github.com/wokwi/rp2040js) (MIT), decodes the ST7789 display
and WS2812 LEDs, and lets you drive the switches + encoder. Headless (PNG) and
in the browser (clickable hardware layout).

## One image, hardware and sim

rp2040js emulates a **single** Cortex-M0+. The firmware runs the LVGL display
loop on core1, so a naive `multicore_launch_core1()` would hang the boot
handshake under a one-core emulator. Instead the firmware **probes for a second
core at boot** (`icap_core1_try_launch` → `core1_present` in
`csource/icap_core.c`): it exchanges one word over the inter-core FIFO and checks
the echo. Real silicon echoes it in microseconds → dual-core (core1 renders);
rp2040js has no core1 and reads the FIFO as `0xFFFFFFFF` → the echo mismatches →
single-core, with the render run inline on core0 (same drivers / LVGL / UI, only
where it runs differs). So **the same `.uf2` runs on the device and in the sim** —
no special build.

```sh
# from the repo root (toolchain env from ./local.env):
./build_pico.sh            # -> csource/build/icaptain.uf2, copied to sim/icaptain-sim.uf2
```

## Setup

```sh
cd sim && npm install
```

## Code layout

- `core.mjs` — the shared, browser-safe core: STD10 wiring, uf2 loading, the
  input model (literal switch/encoder presses, quadrature turns, expression
  pedals and power/battery on the emulated ADC) and the run loop.
- `mcp/driver.mjs` — headless: core + PNG decoder + "act, then run until the
  screen settles". Used by the MCP server, `render.mjs` and `drive_demo.mjs`.
- `web/sim-entry.mjs` — browser: core paced against the wall clock + canvas.
- `web/sim_page.nim` — the page (Nim, Karax): the shared pedal from
  `../web/pedal/` (also the editor's), wired to the emulator.
- `vendor/rp2040js/` — rp2040js with a faster CPU core (see "Fast core" below);
  `emu_bench.mjs` measures emulator speed and checks its output is unchanged.
- `nemu/` — the Nim emulator, a port of that rp2040js to Nim, built to wasm (and
  natively); `nemu/nemu-core.mjs` is `IcapCore` on it. See "Nim emulator" below.
- `engine.mjs` — node: `newCore(opts)` on the engine `ICAP_SIM_ENGINE` names
  (`js`, the default, or `nemu`); the MCP driver and `play_selftest.mjs` use it.

## Headless: render a frame

```sh
node render.mjs [uf2] [screen.png]   # boots, writes a PNG, reports the 10 LED colors
node drive_demo.mjs                  # scripted: home -> SW1 -> literal encoder hold -> Setup
```

## Browser

```sh
./web/build.sh          # embeds the uf2 + bundles rp2040js -> web/sim.bundle.js,
                        # builds the page -> web/sim.js (+ pedal.css)
# then serve web/ over http (e.g. python3 -m http.server -d web) and open index.html
```

The page draws the STD10 top panel (layout after the real unit, no branding):
the display, the 10 footswitches with their LED rings glowing in the colors the
firmware drives, the encoder knob, and a pair of arrows beside it. Everything on
the device is operated **directly**: click a footswitch or the knob to press it,
hold to hold (hold the knob ~1 s for setup/back — the firmware times it). The
only indirect controls are the **encoder rotation** (the arrows; click = one
detent, hold = repeat; or scroll on the knob) and the **expression pedals**
(under the device: drag up and down). The down arrow turns clockwise, up counter-clockwise.
Keys: `1-5` top row, `6-0` bottom row, `↓`/`→` clockwise, `↑`/`←`
counter-clockwise, `Enter`/`Space` = knob (held as long as the key is).

The page runs the emulator at **1x realtime**: each animation frame advances
emulated time to match the wall clock, within a 12 ms CPU budget. The firmware
parks its core between main-loop passes (WFI) and rp2040js fast-forwards a parked
core to its next timer alarm, so an idle device costs ~20% of one host core
(the firmware's 250 Hz idle cadence still does real work each pass); full-screen
redraws briefly run below realtime. The status line under the device shows speed and host load.

### Drive API (`window.sim`)

```js
sim.switchDown(i); sim.switchUp(i)     // i = 0..9 (literal; chords fine)
sim.tapSwitch(i)
sim.encoderDown(); sim.encoderUp()     // literal knob press / hold
sim.tapEncoder(); sim.holdEncoder(emuMs = 1600)
sim.encoderTurn(+1 | -1, steps)        // one step = one detent
sim.setExpression(j, 0..1)             // j = 0|1
sim.setPower({ usb, batteryMv })       // VBUS sense + pack voltage (0 = no pack)
sim.getLeds()                          // ['#rrggbb', ...] x10
sim.stats(); sim.takeLoad()            // { instrs, emuMs }; { speed, load }
```

A release that comes sooner than 30 ms of *emulated* time after its press is
deferred to that point, so a quick click is always a press the firmware sees
even if the emulator is momentarily behind.

`node web/selftest.mjs` runs the browser driver headlessly (fake canvas) and
asserts boot + input.

## Driving it from Claude (MCP server)

`mcp/server.mjs` is a stdio MCP server that holds one or more **warm** rp2040js
instances and exposes tools so Claude can poke the same booted chip across calls
and get screenshots back inline — no browser. Registered in the repo's
`.mcp.json` as `icap-sim` (Claude Code loads it on session start; approve it when
prompted).

Tools: `sim_boot`, `sim_reload` (re-read the uf2 after `./build_pico.sh`),
`sim_screenshot`, `sim_tap {sw:1..10}`, `sim_switch {sw,action}` (chords/long
holds), `sim_press`, `sim_hold {ms}` (one-shot hold + release), `sim_turn
{dir,steps}`, `sim_exp {pedal,value 0..127}`, `sim_power {usb,battery_mv}`,
`sim_wait {ms}` (let emulated time pass), `sim_leds`, `sim_list`. Every call
takes an optional `instance` id — distinct ids run several sims at once (compare
two builds, or a two-"device" DFU test); each Claude session also gets its own
server process. Each action runs until the screen settles (judged in emulated
time) and returns a screenshot; most take well under a second, a hold about one.

Defaults at boot: on USB power with a 2600 mV pack fitted, pedals at 0. The
firmware samples battery/USB every 250 ms and probes battery presence every ~8 s.

```sh
node mcp/selftest.mjs    # spawns the server, asserts boot + input + analog + two instances
```

## What's faithful / what isn't

Faithful: the exact ARM firmware, boot path, LVGL UI, ST7789 output, WS2812 LED
colors, switch + encoder input, and the analog inputs as raw ADC values
(expression pedals, battery sense, VBUS sense). **Not** modeled: USB-MIDI I/O
(rp2040js has no USB device — MIDI out is read from the RAM tap above instead;
MIDI in and CDC debug don't run), radio
(UART), the battery's real electrical behavior (the pack voltage is whatever you
set; it doesn't sag or bleed when charging is toggled); and single-core means no
concurrency testing (the dual-core render path and core1 idle parking only run
on silicon). See `../SYSEX-DFU-M1-SPEC.md` for the flash/DFU work the sim also helps
exercise.

## Booting with a program (the editor's Play)

`new IcapCore({ ..., store: { program, config } })` writes a rules program and
a config blob into the emulated flash, in the regions and format the firmware
keeps them in (`src/icaptain/hal/pico/flash.nim`), so it boots as if they'd
been uploaded. `../build/rulesc upload doc.json out` writes what an upload of a
document would store on a pedal with the default config (`out.rules`,
`out.cfg`); the editor builds the same in the page.

MIDI out: the emulator has no USB, so when the firmware finds no second core
it also copies everything it sends into a ring in RAM tagged `ICAPMIDI`
(`src/icaptain/hal/pico/usb.nim`). `core.takeMidi()` returns the bytes sent
since the last call.

```sh
node play_selftest.mjs   # boots dsl/examples/snapshot-groups.json, presses switches, checks the MIDI
```

## Gotcha

The WS2812 TX FIFO **must** be drained (the harnesses override
`machines[0].writeFIFO`) — rp2040js doesn't run the PIO program to completion, so
an undrained FIFO makes `pio_sm_put_blocking` spin forever and the firmware never
draws.

## Fast core (vendored rp2040js)

The sim runs a patched rp2040js 1.4.3, vendored in `vendor/rp2040js/`
(`package.json` points at it with `file:`): upstream's source plus
`fast-core.patch`, built to `dist/esm` by `vendor/rp2040js/build.sh`. Only the CPU
core changes; peripherals are upstream's. The patch:

- decodes through a 64K-entry opcode table and a `switch` instead of the long
  `if` chain, and reads/writes SRAM and flash through typed arrays directly
  (everything else still goes over the RP2040's bus);
- adds `core.executeBatch(n, clock, cycleNanos, stopNanos)`: runs up to `n`
  instructions, ticking the clock inline between alarms (`core.mjs`'s `runFor`
  uses it);
- with `core.enableJIT()` (the `IcapCore` default; `new IcapCore({ jit: false })`
  turns it off), compiles hot code to JavaScript (`thumb-jit.ts`): an address
  reached by a branch 512 times becomes a *region*, the basic blocks reachable from
  it (up to 16 blocks / 160 instructions) in one `new Function`. Compiled code does
  exactly what the interpreter would, cycle for cycle: it stops before any
  instruction that could cross the next clock alarm or `stopNanos`, leaves
  anything unusual (exception returns, SVC, WFI, CPSID/CPSIE, MRS/MSR, …) to the
  interpreter, syncs the PC, cycle count and clock before every peripheral access
  and returns after one that raises an interrupt or moves an alarm. A store into a
  page compiled code came from drops that code; a host writing to emulated memory
  other than through the bus (`mcu.sram.set(...)` after boot) must call
  `core.invalidateCompiledCode()`. Compiled code is skipped while a `blTaken` hook
  is set or `executeInstruction` is replaced on the instance (as `bench.mjs` does
  to watch every instruction), so those see every instruction as before.

**Same output, bit for bit.** `node emu_bench.mjs` boots the firmware and plays a
scripted session in emulated time, hashing every SPI byte to the display (with its
timestamp), every LED word, the MIDI ring, the framebuffer, instruction count and
registers per phase; stock and patched give the same hashes (boot `c119fe17`,
busy `be2975b0`, idle `125593ae`, busy2 `4a7ab599`), as does `bench.mjs`'s report.
`vendor/rp2040js/fuzz.mjs` runs random Thumb programs (loops, calls, loads and
stores, peripheral reads, interrupts, WFI, self-modifying stores) on stock and
patched side by side with JIT threshold 1, comparing all CPU state, the clock and
SRAM after every chunk (4 × 1000 programs, ~215M instructions, identical);
upstream's own tests pass.

**Speed** (`emu_bench.mjs`, wall ms for the phase, Apple M2, node 24, one cold run each):

| phase | emulated | node stock | node fast | Chrome stock | Chrome fast |
|---|---|---|---|---|---|
| boot to first frame | 1.2 s | 830 | 550 (1.5×) | 750 | 450 (1.7×) |
| busy: taps, turns, Setup and back | 14.8 s | 4400 | 3000 (1.5×) | 3980 | 2210 (1.8×) |
| idle | 10 s | 1280 | 420 (3.1×) | 1170 | 370 (3.2×) |
| busy2: the same again, warmed up | 14.8 s | 4450 | 1960 (2.3×) | 4110 | 1550 (2.7×) |

The first pass over code pays for compiling it (and V8 for optimizing the
result), so a long-lived sim (the MCP server, the page) gets the "warmed up"
numbers. With the JIT off the interpreter is about stock speed.

**Upstream.** Nothing is upstreamed; the patch is written against upstream's
style (prettier/eslint clean, `npx vitest run` passes) so it could be offered.
To move to a newer rp2040js: `TAG=vX.Y.Z KEEP=/some/dir ./vendor/rp2040js/build.sh`
clones the tag and applies the patch (fix it up in that checkout if it doesn't
apply, then regenerate it as the script describes), runs upstream's tests and
rebuilds `dist`; then check `emu_bench.mjs` hashes against stock (for stock, run it
in a copy of `sim/` with npm's `rp2040js@X.Y.Z` in `node_modules` and the
`core.mjs` from before this patch: stock has no `executeBatch`), run `fuzz.mjs`, `web/selftest.mjs`,
`play_selftest.mjs` and `mcp/selftest.mjs`, and rebuild the page (`web/build.sh`).

## Nim emulator (`nemu/`)

`nemu/` is rp2040js (the vendored 1.4.3, interpreter semantics) ported to Nim:
the Cortex-M0+ core, the clock and its alarms, and the peripherals the firmware
touches, each from the TypeScript with upstream's quirks kept (the ADC's channel
bug, the PWM's EN reading 0, …). It runs about 3× the fast JS core and gives the
same output, bit for bit.

```sh
sim/nemu/build.sh          # -> build/nemu.wasm (Homebrew llvm, lld, wasi-libc, binaryen)
sim/nemu/build.sh native   # -> build/nemu-bench (CPU speed), build/nemu-emu-bench
node sim/emu_bench.mjs --nemu        # the firmware session on the wasm build
build/nemu-emu-bench                 # the same session natively (nemu/pedal.nim)
node sim/nemu/fuzz.mjs [n] [seed]    # random programs, Nim vs rp2040js's interpreter
ICAP_SIM_ENGINE=nemu node sim/mcp/server.mjs   # (or play_selftest.mjs, mcp/selftest.mjs)
```

`web/build.sh` bundles `build/nemu.wasm` into the page when it exists, and the
page (and the editor's Play) then runs on it; `?engine=js` in the URL, or
`engine: 'js'` in `IcapSim`'s options, picks rp2040js.

**How.** Code is decoded into blocks (up to 48 instructions, ending at a jump;
a taken conditional branch leaves early) cached per 256-byte page and chained to
their last two successors; a store into a page code came from drops its blocks.
A block runs whole only when no alarm, stop time or budget can fall inside it,
else one instruction at a time, and the clock is ticked as upstream ticks it
(float nanoseconds, its rounding). The sim's hooks are inside: SPI1's bytes (with
the DC pin) and PIO0 SM0's words are logged with their emulated times and
replayed to the display and LED code in time order after each run; the
`runFor` inner loop (parked-core fast-forward, encoder edges) runs in Nim.

**Not modelled** (as in the firmware today, never reached): a USB host, PIO state
machines running (forced instructions and the FIFOs are), I2C and DMA transfers
(their registers are), the RTC. Reaching one sets a flag (`core.unsupported`,
printed by `emu_bench`) so a run that would differ is known.

**Checks.** `emu_bench.mjs --nemu` and `build/nemu-emu-bench` give the four
hashes above; `nemu/fuzz.mjs` seeds 1 to 4, 1000 programs each (~215M
instructions), are identical; `web/selftest.mjs`, `play_selftest.mjs` and
`mcp/selftest.mjs` pass on both engines.

**Speed** (wall ms, Apple M2, node 24 / Chrome, one run each; fast JS core as above):

| phase | JS fast (node) | nemu wasm (node) | JS fast (Chrome) | nemu wasm (Chrome) | nemu native |
|---|---|---|---|---|---|
| boot | 550 | 180 | 510 | 155 | 127 |
| busy | 2990 | 1010 | 2200 | 870 | 729 |
| idle | 400 | 305 | 370 | 285 | 238 |
| busy2 (warm) | 1890 | 1030 | 1530 | 900 | 754 |

Unlike the JS core it needs no warm-up: the first pass is as fast as later ones.
