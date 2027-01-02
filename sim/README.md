# iCap'n simulator

Runs the **real iCap'n firmware `.uf2`** for the MIDI Captain STD10 in
[rp2040js](https://github.com/wokwi/rp2040js) (MIT), decodes the ST7789 display
and WS2812 LEDs, and lets you drive the switches + encoder. Headless (PNG) and
in the browser (clickable hardware layout).

## One image, hardware and sim

The firmware splits the work by core: core0 the I/O (switches, engine, MIDI,
LEDs), core1 the UI (LVGL and the display). The sim's emulator (`nemu/`)
emulates **both cores** by default, so the firmware runs as it does on silicon:
core1 starts in the bootrom, and core0 launches the UI on it with the SDK's
`multicore_launch_core1` handshake over the inter-core FIFOs.

It can also run **one core** (`ICAP_SIM_DUAL=0`, `?dual=0`, `dual: false`;
below), as stock rp2040js does. The firmware **probes for a second core at
boot** (`core1_try_launch` → `core1_present` in `src/icaptain/hal/pico/cores.nim`):
it pushes one word into the inter-core FIFO and checks the echo. Silicon, or
the emulator's core1, echoes it from the bootrom → dual-core (core1 renders);
a one-core emulator reads the FIFO as `0xFFFFFFFF` → the echo mismatches →
single-core, with the UI run inline on core0 (same drivers / LVGL / UI, only
where it runs differs). So **the same `.uf2` runs on the device and in the sim,
with one core or two** — no special build.

The firmware knows it's in the sim (no USB: MIDI goes through RAM, below) by a
tag the sim writes into its flash, `ICAPSIM1` at offset `0x1F7000`
(`uf2ToFlash` in `pedal-core.mjs`; `in_simulator` in
`src/icaptain/hal/pico/flash.nim`), so it holds with either core count.

**Switching it.** Dual-core is the default everywhere the sim runs except
`emu_bench` (single-core there: the mode that must match rp2040js):

- node tools (`engine.mjs`: the MCP server, `render.mjs`, `play_selftest.mjs`,
  …): `ICAP_SIM_DUAL=0` for one core, `=1` for two; or `newCore({ dual })`;
- the MCP server: also `sim_boot {dual: false}`;
- the page and the editor's Play: `?dual=0` in the URL (`sim-entry.mjs`'s
  `DUAL_DEFAULT`), or `new IcapSim({ dual })`;
- `NemuCore({ dual, quantum })` itself defaults to one core;
- `emu_bench.mjs --nemu --dual [quantum]`, `build/nemu-emu-bench --dual [quantum]`.

Stock rp2040js (`ICAP_SIM_ENGINE=js`) has one core only.

```sh
# from the repo root (toolchain env from ./local.env):
./build_pico.sh            # -> csource/build/icaptain.uf2, copied to sim/icaptain-sim.uf2
```

## Setup

```sh
cd sim && npm install
brew install llvm lld wasi-libc wasi-runtimes binaryen   # the emulator's wasm toolchain
```

Building the page needs the wasm toolchain: `nemu/build.sh` stops with an error
without it. Elsewhere, point it at any clang with wasm32-wasip1 support, e.g.
[wasi-sdk](https://github.com/WebAssembly/wasi-sdk) (what CI uses):
`LLVM=<sdk>/bin LLD=<sdk>/bin WASI_SYSROOT=<sdk>/share/wasi-sysroot
WASI_RT=<sdk>/lib/clang/<version>`. `wasm-opt` (binaryen) is optional; it makes
the build faster, not different.

## Code layout

- `pedal-core.mjs` — the shared, browser-safe pedal: STD10 wiring, uf2 loading,
  the input model (literal switch/encoder presses, quadrature turns, expression
  pedals and power/battery on the emulated ADC), outputs and the run loop, over
  an engine a subclass supplies.
- `nemu/` — the emulator: rp2040js ported to Nim, built to wasm (and natively);
  `nemu/nemu-core.mjs` is the pedal on it. See "Emulator" below.
- `core.mjs` — the pedal on stock rp2040js (npm): the reference the emulator is
  checked against; `rp2040js-batch.mjs` is its run loop.
- `host/` — the host engine: the firmware's own code built to wasm, no CPU
  emulated (`host/host-core.mjs`). See "Host engine" below.
- `engine.mjs` — node: `newCore(opts)` on the Nim emulator, on rp2040js with
  `ICAP_SIM_ENGINE=js`, or on the host engine with `ICAP_SIM_ENGINE=host`; the
  MCP driver and `play_selftest.mjs` use it.
  `emu_bench.mjs` measures speed and hashes the output, on either.
- `mcp/driver.mjs` — headless: core + PNG decoder + "act, then run until the
  screen settles". Used by the MCP server, `render.mjs` and `drive_demo.mjs`.
- `web/sim-entry.mjs` — browser: core paced against the wall clock + canvas.
- `web/sim_page.nim` — the page (Nim, Karax): the shared pedal from
  `../web/pedal/` (also the editor's), wired to the emulator.

## Headless: render a frame

```sh
node render.mjs [uf2] [screen.png]   # boots, writes a PNG, reports the 10 LED colors
node drive_demo.mjs                  # scripted: home -> SW1 -> literal encoder hold -> Setup
```

## Browser

```sh
./web/build.sh          # builds the emulator and the host engine; the code -> web/sim.bundle.js,
                        # the engines and the firmware -> web/assets/ (named by content);
                        # the page -> web/sim.js (+ pedal.css)
# then serve the repo (python3 ../tools/serve.py) and open /sim/web/
# (the page fetches web/assets/, so not from file://)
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
parks its cores between passes (core0 in WFI, core1 in WFE) and the emulator
fast-forwards to the next timer alarm while both are parked, so an idle device costs ~20% of one host core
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

The node tools and selftests end with `exitWhenIdle(code)` (`exit-when-idle.mjs`),
not `process.exit()`: after a run of the emulator, `process.exit()` can hang for
good (a V8 background compile waits for a garbage collection the exiting main
thread never does). A tool that leaves a timer or a handle behind is told so,
and fails, 5 s after its end. `timer-watch.mjs` is the closer look: the timers
the editor's pedal code (`pedal.js`, `pedal-link.mjs`) has running, with where
each was made; `dfu_selftest` and `connect_selftest` check that none is left
after an update or a connection stops or is let go.

## Driving it from Claude (MCP server)

`mcp/server.mjs` is a stdio MCP server that holds one or more **warm** emulator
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
(expression pedals, battery sense, VBUS sense), and both cores: the dual-core
render path, core1's idle parking (WFE/SEV) and the flash-save lockout all run
(see "Two cores" for how closely). **Not** modeled: USB-MIDI I/O (the emulator
has no USB device — MIDI goes through the RAM rings below instead; CDC debug
doesn't run), radio (UART), the battery's real electrical behavior (the pack
voltage is whatever you set; it doesn't sag or bleed when charging is
toggled). See `../SYSEX-DFU-M1-SPEC.md` for the flash/DFU work the sim also helps
exercise.

## Host engine (`host/`)

A second engine that emulates no CPU: the firmware's own Nim code (core0's
I/O and engine, core1's UI, LVGL) compiled to wasm over a host HAL
(`src/icaptain/hal/hal_host.nim`, `-d:sim_host`), whose hardware is plain
memory the JS reads and writes (`hal/host/state.nim`; LVGL flushes into a
framebuffer, `hal/host/display.nim`). It isn't tied to the RP2040, so it can
run the firmware for boards on other chips (an ESP32-S3 board next): `board`
picks the descriptor (`'std10'`, the default; `'diy'`, the headless DIY demo;
or a board's full name from `boards.nim`).

**Memory.** It has none of the pedal's limits: its heap and stacks are the
wasm module's (up to 256 MB), and its store has no flash regions. LVGL's pool is
the same (`vendor/lv_conf.h`), and the firmware's own checks run as on the
pedal (an upload bigger than INFO's `rulesMax`/`configMax` is refused there
too), but a rig booted from the store (`store`, as the editor's simulator
boots) was taken whatever its size, and nothing runs out of heap. So a rig that
couldn't run on the pedal isn't left for the engine to find out:

- the editor refuses one whose config or program is bigger than the pedal's
  flash regions (16 KB less the header, `src/icaptain/rules/upload.nim`: "The rig is
  too big for the pedal"), as one it can't run, on either engine
  (`editor_onemode_selftest.mjs` checks it on both), and `HostCore` refuses
  such a store as the emulator's flash does;
- and one whose program needs more working memory (its memories, knobs and
  timers, known from its header: `rules/program.nim`'s `working_memory`) than
  the pedal gives one (`WORKING_MEMORY_MAX`, 8 KB: "The rig needs too much
  memory on the pedal"); the pedal refuses such a program too (`verify`). With
  v0.2's snapshots gone (program format 16) no rig the editor takes comes near
  it: the flash regions fill first, at about 2.3 KB (the most timers) or 1 KB
  (the most memories); it's there for a v0.2 tree sent by `rulesc`;
- within those, a rig fits the pedal's RAM: `upload_heap_selftest.mjs` makes
  rigs as big as the pedal takes five ways (the most gear, the most program:
  the config holds its source deflated, so the program fills first there;
  the most pages, which reach the 8 a rig has before either region fills; the most memories a program can have; and the most
  standard switches, `std_pages`: 8 pages of 10 with their one extra message
  each way), uploads each again and again and boots each from flash on
  the emulator (the pedal's own SRAM layout, read from the firmware's malloc
  state; `flashWrites` on, so the config and program are read in flash as on
  the pedal), then keeps each as a saved rig (Save rig in the menus, sent as
  one, Load rig), and the heap keeps 16 KB to spare (at most 124.2 of 140.2
  KB; about 104 KB at most now, Save rig on `std_pages`) and core0's stack
  its 8 KB. `SHAPE=` runs some shapes (`gear,memory`), `N=` uploads each that
  many times, `STD_MSGS=` gives `std_pages`'s switches more messages (more
  than one makes them advanced: the rig's then refused as too big).

A rig change that makes the firmware itself use more heap (a bigger model per
gear, say) shows up there, not in the editor: run it after such a change.

The two cores run in one thread, as the firmware's own single-core path does
(`src/icaptain.nim`): each pass is core0's `IoApp.tick`, then core1's UI pass,
every 4 ms of simulated time (core0's idle cadence) and at once after an input.
`xcore`'s rings, seqlocks and mailboxes need no change for that: one side
writes, the other reads, in turn. Time is the host's: the JS advances it.

```sh
host/build.sh     # -> ../build/host.wasm; web/build.sh runs it (and ships it: web/assets/)
```

`host/host-core.mjs`'s `HostCore` has the emulator pedal's API (inputs,
`runFor`, `getLeds`, `takeMidi`, `sendMidi`, `upload`, `clock.nanos`, ...), so
everything runs on either:

- the page and the editor's Play: `?engine=host` / `?engine=nemu` in the URL
  (or `new IcapSim({ engine: 'host', board })`; `?board=` too). The simulator
  page's default is the emulator (`ENGINE_DEFAULT` in `web/sim-entry.mjs`), the
  editor's the host engine (its script tag's `data-engine="host"`); each page
  fetches only its engine's files (`IcapSimLoader.load(engine)` for another);
- node tools: `ICAP_SIM_ENGINE=host` (`play_selftest.mjs`, `web/selftest.mjs`,
  `render.mjs`, the MCP driver);
- `node host/compare.mjs [outDir]` boots a document on both engines, drives them
  the same way and writes side-by-side PNGs (emulator left), with the pixels
  and LEDs that differ, and times a boot and a minute of idle on each.
- `node host/mirror_selftest.mjs [outDir]`: mirror mode's lockstep proof
  (MIRROR.md): a whole pedal recording, and core1 alone on its stream, compared
  pass by pass (state and framebuffer); reports the stream's bytes/s.
  `node mirror_bench.mjs` runs MIRROR_TEST, the USB throughput test, on the
  simulators (either engine).

Uploads over SysEx work as on the pedal (applied live); the store
(`{program, config}`) seeds its flash, and saves and uploads stay in memory.
They show the same frames and LEDs, except where time differs: the emulator's
boot spends about a second in the panel and radio bring-up, so the first log
lines' stamps read 00:01 there and 00:00 here. It boots in ~25 ms (the
emulator ~230 ms to the same point) and idles a minute in ~35 ms (~4 s).

**What it doesn't model**, compared with the emulator: real timing (a pass
takes no simulated time: redraws, the panel's bring-up, the radio's reply
timeout and flash writes are free, so nothing ever runs late); the second
core's concurrency (the cores take turns, never overlap, so the dual-core
render path, core1's parking and the flash lockout don't run); flash and XIP
(no flash: the store is memory, nothing is erased or programmed); the exact
binary (it's the same source built by clang for wasm32, not the ARM image
that ships: compiler, `-d:pico` code paths, the SDK, USB and the drivers are
the emulator's to check). The radio never answers, and DIN goes nowhere.

## Booting with a program (the editor's Play)

`newCore({ ..., store: { program, config } })` (any engine) writes a rules program and
a config blob into the emulated flash, in the regions and format the firmware
keeps them in (`src/icaptain/hal/pico/flash.nim`), so it boots as if they'd
been uploaded. `../build/rulesc upload doc.json out` writes what an upload of a
document would store on a pedal with the default config (`out.rules`,
`out.cfg`); the editor builds the same in the page.

MIDI out: the emulator has no USB, so when the firmware finds the sim's flash
tag (above; with one core or two) it also copies everything it sends into a ring in RAM tagged `ICAPMIDI`
(`src/icaptain/hal/pico/usb.nim`). `core.takeMidi()` returns the bytes sent
since the last call.

MIDI in is the same in reverse: `core.sendMidi(bytes)` writes raw MIDI (SysEx
too) into a second ring, tagged `ICAPMIIN`, that the firmware drains each pass
as if it came in over USB. It returns false while there's no ring (before boot,
or an image from before it); bytes wait for the next call or `runFor`. The
MCP server's `sim_midi` and the editor's Play panel ("Send it MIDI") use it.

The pedal's second USB port, "iCap'n Controllers" (`CONTROLLERS.md`, "Where it
goes": the controllers' pads' lights, a MiniLab's SysEx, the Device Inquiry) is
the same pair of rings again, tagged `ICAPCTLO` (out) and `ICAPCTLI` (in):
`core.takeMidi(PORT_CONTROLLERS)` and `core.sendMidi(bytes, PORT_CONTROLLERS)`
(`PORT_MAIN` 0, the default, and `PORT_CONTROLLERS` 1, from `pedal-core.mjs`).
All of it's there, our SysEx too (a CONTROLLERS answer). The host engine has
them too (`sim/host/api.nim`: `icap_ctl_in`, `icap_ctl_out_len` / `_ptr` /
`_clear`); an image from before it has no ring, and `sendMidi` on it returns
false.

The pedal's own SysEx (`SYSEX.md`) is kept out of `takeMidi`: `core.link`
gets it. That's `pedal-link.mjs`'s `PedalLink`, the client an editor uses for a
real pedal too: `readInfo`, `readBoard`, `subscribe(onEvent)`, `press`,
`release`, `turn`, `push`, `move`, `setMode`, `showScreen`, `releaseScreen`,
`readSettings`, `writeSettings`, `upload` (`core.upload` is its). Its
requests resolve as the pedal runs. The host engine's unique ID is its
`uniqueId` option ("ICAPHOST" unless given); the emulator's is "ICAPSIM1".

```sh
node play_selftest.mjs   # boots dsl/examples/snapshot-groups.json, presses switches, checks the MIDI; then MIDI in
```

## Gotcha

The WS2812 TX FIFO **must** be drained (the harnesses override
`machines[0].writeFIFO`) — rp2040js doesn't run the PIO program to completion, so
an undrained FIFO makes `pio_sm_put_blocking` spin forever and the firmware never
draws.

## Emulator (`nemu/`)

`nemu/` is rp2040js 1.4.3 ported to Nim:
the Cortex-M0+ core, the clock and its alarms, and the peripherals the firmware
touches, each from the TypeScript with upstream's quirks kept (the ADC's channel
bug, the PWM's EN reading 0, …). It runs about 4× stock rp2040js and gives the same
output, bit for bit. It's what the page, the editor's Play and the node tools
run; stock rp2040js stays as the reference it's checked against.

```sh
sim/nemu/build.sh          # -> build/nemu.wasm (Homebrew llvm, lld, wasi-libc, binaryen)
sim/bench_dual.sh [reps]   # one core vs two: emu_bench's session in wasm and natively
sim/nemu/build.sh native   # -> build/nemu-bench (CPU speed), build/nemu-emu-bench
node sim/emu_bench.mjs --nemu        # the firmware session on the wasm build
build/nemu-emu-bench                 # the same session natively (nemu/pedal.nim)
node sim/nemu/fuzz.mjs [n] [seed]    # random programs, Nim vs rp2040js's interpreter
node sim/emu_bench.mjs               # the same on stock rp2040js: the hashes must match
ICAP_SIM_ENGINE=js node sim/mcp/server.mjs     # the MCP server on rp2040js (or play_selftest.mjs, …)
```

A change to the emulator is checked by those hashes and the fuzzer before it
goes in; `web/build.sh` always builds it into the page.

**How.** Code is decoded into blocks (up to 48 instructions, ending at a jump;
a taken conditional branch leaves early) cached per 256-byte page and chained to
their last two successors; a store into a page code came from drops its blocks.
A block runs whole only when no alarm, stop time or budget can fall inside it,
else one instruction at a time, and the clock is ticked as upstream ticks it
(float nanoseconds, its rounding). The sim's hooks are inside: SPI1's bytes (with
the DC pin) and PIO0 SM0's words are logged with their emulated times and
replayed to the display and LED code in time order after each run; the
`runFor` inner loop (parked-core fast-forward, encoder edges) runs in Nim.

**Two cores.** Off (`set_dual` not called), the emulator is rp2040js's, one
core, bit for bit. On, core1 starts in the B1 bootrom at power-on and waits for
core0's launch, as on silicon. Per core: the CPU state (registers, exceptions,
NVIC, SCB with VTOR and SCR, SysTick, the SIO divider), CPUID and its receive
FIFO with its status and IRQ (SIO_IRQ_PROC0/1, core-local); shared: memory,
peripherals, GPIO, the spinlocks, the clock. Every other IRQ line goes to both
NVICs; SEV sets both cores' event registers (WFE wakes on an event, WFI on an
interrupt; SEVONPEND is honored); PSM `FRCE_OFF.proc1` holds core1 in reset
and releasing it restarts it in the bootrom (`multicore_reset_core1`). Not
modeled: the interpolators (on neither core).
While both cores have work they take turns in lockstep windows of 1000 cycles
(8 µs; `quantum`), aligned to multiples of it in emulated time: core0 runs to
the end of a window, then core1 through the same window. While one is parked
and nothing could wake it, the other runs alone, as single-core, and finishes
its window when it wakes the parked one; when both are parked the clock skips to
the next alarm. So a core sees the other's actions up to one window late (on
silicon: within a few cycles), which the firmware's FIFO handshakes, spinlocks
and SEV/WFE waits don't mind, and every run is deterministic: the same inputs
at the same emulated times give the same hashes. `bench_dual.sh` times one core
against two (dual is not slower: the UI no longer runs inline on core0's
passes).

**Not modeled** (as in the firmware today, never reached): a USB host, PIO state
machines running (forced instructions and the FIFOs are), I2C and DMA transfers
(their registers are), the RTC. Reaching one sets a flag (`core.unsupported`,
printed by `emu_bench`) so a run that would differ is known.

**Checks.** `emu_bench.mjs --nemu` and `build/nemu-emu-bench` give the four
hashes above (single-core); `nemu/fuzz.mjs` seeds 1 to 4, 1000 programs each
(~215M instructions), are identical; `web/selftest.mjs`, `play_selftest.mjs` and
`mcp/selftest.mjs` pass on both engines, and on the Nim one with one core and
two. Dual-core has no reference to diff against: `emu_bench.mjs --nemu --dual
--reps 2` checks it repeats, and the wasm and native builds give the same hashes.

**Speed** (wall ms for `emu_bench.mjs`'s session, Apple M2, node 24, one run
each; native from the same session in Nim):

| phase (emulated) | rp2040js | nemu wasm | nemu native |
|---|---|---|---|
| boot (1.2 s) | 800 | 175 | 127 |
| busy (14.8 s) | 4050 | 980 | 729 |
| idle (10 s) | 1135 | 305 | 238 |
| busy2 (14.8 s) | 4070 | 1010 | 754 |

In Chrome the wasm build is a little faster than in node. A patched rp2040js
with a JS block compiler (about 2.5× stock, after warm-up) was tried first and
dropped for this: commit 43baa4c has it.
