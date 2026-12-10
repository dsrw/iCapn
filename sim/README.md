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
# from the icaptain/ root:
source /Volumes/Data/scott/opt/picoenv.sh
./build_pico.sh            # -> csource/build/icaptain.uf2, copied to sim/icaptain-sim.uf2
```

## Setup

```sh
cd sim && npm install
```

## Headless: render a frame

```sh
node render.mjs icaptain-sim.uf2 screen.png     # boots, draws, writes a PNG
node drive_demo.mjs                              # scripted: home -> press SW1 -> hold -> Setup
```

`render.mjs` also reports the 10 WS2812 LED colors.

## Browser

```sh
./web/build.sh          # embeds the uf2 + bundles rp2040js -> web/sim.bundle.js
# then open web/index.html (served over http, or publish as an artifact)
```

The page lays out the STD10: the 240x240 display, 10 clickable footswitches with
live LED dots, and the rotary/push encoder. Keys `1-9,0` = switches, `←/→` =
encoder turn, `Enter` = press, `H` = hold.

### Drive API (`window.sim`)

```js
sim.tapSwitch(i)        // i = 0..9
sim.switchDown(i); sim.switchUp(i)
sim.encoderTurn(+1 | -1, steps)
sim.tapEncoder()
sim.holdEncoder(emuMs)  // hold-to-setup/back (default 1500ms emulated)
sim.getLeds()           // ['#rrggbb', ...] x10
sim.stats()             // { instrs, emuMs }
```

Input release is scheduled in **emulated** time: the emulator runs ~0.25x
realtime, so wall-clock durations would be too short (a quick click would pass
zero emulated time with the switch down; a 1s hold would never reach the
firmware's 1s threshold).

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
holds), `sim_press`, `sim_hold {ms}`, `sim_turn {dir,steps}`, `sim_leds`,
`sim_list`. Every call takes an optional `instance` id — distinct ids run several
sims at once (compare two builds, or a two-"device" DFU test); each Claude session
also gets its own server process. `sim_hold` takes a few seconds of wall time (the
busy main loop advances emulated time slowly), the rest are sub-second.

```sh
node mcp/selftest.mjs    # spawns the server, asserts boot + input + two instances
```

## What's faithful / what isn't

Faithful: the exact ARM firmware, boot path, LVGL UI, ST7789 output, WS2812 LED
colors, switch + encoder input. **Not** modeled: USB-MIDI I/O (rp2040js has no
USB device — MIDI send/recv and CDC debug don't run), the expression pedals
(ADC), radio (UART), and battery sense; and single-core means no concurrency
testing. See `../SYSEX-DFU-M1-SPEC.md` for the flash/DFU work the sim also helps
exercise.

## Gotcha

The WS2812 TX FIFO **must** be drained (the harnesses override
`machines[0].writeFIFO`) — rp2040js doesn't run the PIO program to completion, so
an undrained FIFO makes `pio_sm_put_blocking` spin forever and the firmware never
draws.
