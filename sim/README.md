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
