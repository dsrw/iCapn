# iCap'n

**Loyal firmware that does your bidding.**

Open firmware for the PaintAudio MIDI Captain and home-built controllers.

Commandeer your controller: iCap'n is a from-scratch, **MIT-licensed**, **Nim**
firmware for RP2040 foot controllers, starting with the PaintAudio MIDI Captain
and replacing its proprietary "MIDI Captain MAX" firmware.

**[Try it in your browser →](https://dsrw.github.io/iCapn/)** The simulator runs
the real firmware image in an emulated RP2040: press the footswitches, turn and
hold the encoder, and sweep the expression pedals.

This is the **first implementation pass** (P3 clean-room build), built only from
the frozen design artifacts in this directory:

- [`SPEC.md`](SPEC.md) — the frozen design & behavioral spec.
- [`ui-prototype.html`](ui-prototype.html) — the interactive UI spec (open in a browser).

No proprietary MAX source was read; this is an independent implementation.

---

## Project layout

```
icaptain/
├── SPEC.md                      frozen spec (input, do not edit here)
├── ui-prototype.html            interactive UI spec (input)
├── LICENSE                      MIT
├── icaptain.nimble              package + `nimble test` / `nimble host` tasks
├── config.nims                  host vs. -d:pico build switches
├── board.example.json           sample board.json override (DIY headless)
├── presets/                     example serialized configs (generated)
│   ├── clovis.controls.json     the user's live "Clovis Comet" rig
│   ├── clovis.palette.json
│   ├── clovis.system.json
│   └── loopy.controls.json
├── src/
│   ├── icaptain.nim             entry point + main loop + boot sequence
│   └── icaptain/
│       ├── core.nim             constants (SPEC §10), the event log
│       ├── results.nim          tiny Result[T,E] (no external deps)
│       ├── json_min.nim         dependency-free JSON reader/writer (MCU-friendly)
│       ├── config_io.nim        (de)serialize system/controls/palette/board.json
│       ├── boards.nim           known board descriptors (STD10, DIY demo)
│       ├── engine.nim           the runtime MIDI engine (switches/enc/exp/feedback)
│       ├── presets.nim          Clovis + Loopy presets, first-run profiles
│       ├── pad.nim              MPK pad emulation (scaffold, M5)
│       ├── probe.nim            hardware probe/dump (scaffold, M6)
│       ├── models/
│       │   ├── midi.nim         MidiMsg + raw-byte encoding
│       │   ├── palette.nim      palette, value->color rule, insert/delete
│       │   ├── controls.nim     switch/encoder/push/expression + enums
│       │   ├── config.nim       Config + SystemConfig + defaults
│       │   └── board.nim        board descriptor type (SPEC §2b)
│       └── ui/
│           ├── model.nim        screens, nav stack, menu items (SPEC §9)
│           ├── nav.nim          rotate/click/hold dispatch + edits (SPEC §8–§9g)
│           ├── lvgl.nim         thin LVGL C FFI bindings (scaffold, host shim)
│           └── render.nim       per-screen draw dispatch (scaffold)
│       └── hal/
│           ├── hal.nim          HAL interface; selects backend at compile time
│           ├── hal_sim.nim      host/sim backend (in-memory, for tests/dev)
│           └── hal_pico.nim     RP2040 backend (picostdlib FFI, scaffold)
└── tests/
    └── test_all.nim             32 host-side logic tests (all passing)
```

## Two build targets, one codebase

The hardware-dependent parts live behind a compile-time-selected HAL and LVGL
shim, so **all the firmware logic compiles and runs natively** without an
embedded toolchain:

- **host / sim** (default) — native build, used by `nimble test` and day-to-day
  development. The HAL uses its in-memory `_sim` backend; LVGL collapses to a
  no-op shim.
- **pico** (`-d:pico`) — the real RP2040 firmware (Pico SDK 2.1.1 + TinyUSB +
  LVGL). `hal_pico.nim` implements the P1/P2 MIDI path (USB-MIDI, switches,
  WS2812, encoder, expression/battery ADC, LC12S radio UART). `-d:useLvgl` is now
  on: `lvgl.nim` binds the vendored LVGL 8.3.11 and `ui/render.nim` builds the
  screens. The ST7789 **flush callback is still a stub** (`csource/icap_display.c`)
  because the screen SPI pins are TBD-HW (SPEC §12a) — everything compiles, links
  and runs LVGL, but nothing is pushed to the panel until that one callback and
  its pins land.

### Build & test on a laptop (works today)

```sh
nimble test          # run the 32 logic tests (nim >= 2.4.0, no other deps)
nimble host          # build build/icaptain_host, a headless smoke binary
./build/icaptain_host
```

Verified with **Nim 2.4.0** on macOS/arm64: the host binary builds and runs, and
all tests pass.

### Build on a real Pico / Captain (works today)

The device build produces a flashable `.uf2`. It reuses the native host config
by default and only switches to the RP2040 target under `-d:pico`, driven by
`build_pico.sh` (which replicates piconim's three steps with the cross switches;
see `PICO_BUILD.md`). The `csource/` dir holds the CMake/Pico-SDK scaffold plus
the C glue that has no picostdlib wrapper: the WS2812 PIO driver
(`ws2812.pio` + `icap_ws2812.c`), the composite **CDC + USB-MIDI** TinyUSB stack
(`tusb_config.h`, `usb_descriptors.c`, `icap_usb.c`), and the LC12S radio UART
(`icap_radio.c`).

```sh
# needs PICO_SDK_PATH + arm-none-eabi-gcc; put them in ./local.env (gitignored)
./build_pico.sh                              # -> csource/build/icaptain.uf2
```

The first run compiles the whole SDK (~2–4 min); later runs are incremental.

**Flashing:** open the CDC serial port at 1200 baud to reboot into the bootloader,
then `picotool load -x csource/build/icaptain.uf2`. See `PICO_BUILD.md`.

> The firmware never calls any MCU-reset equivalent, and must be verified to
> boot cleanly with VBUS present (SPEC §2c) before USB is trusted.

> **USB identity:** `usb_descriptors.c` uses generic placeholder VID/PID and the
> product name "iCap'n" — **no** imitation of any other product (SPEC §4a). The
> placeholder IDs must be replaced with allocated IDs before any public release.

---

## Milestone status

| Milestone | Status | Notes |
|---|---|---|
| **M1** boot + display + log + board abstraction | **implemented** (display bring-up deferred to P3) | board descriptors, `board.json` override, event-log ring buffer, boot sequence, headless-aware. ST7789 bring-up is probe-gated (SPEC §12a). |
| **M2** switches→USB-MIDI + palette + feedback | **implemented + tested; real HAL wired** | momentary/toggle/disabled, value→color rule, auto/midi/disabled feedback, Clovis preset parity. On device: real GPIO reads + WS2812 + TinyUSB MIDI out. |
| **M3** LVGL setup UI + config persistence | **implemented + tested; panel lit** | full nav state machine runs/tested headless; the LVGL UI renders live on the ST7789 (confirmed on hardware). **Config persistence is done**: the full config (system + controls + palette) is written to a reserved flash sector with a magic/length/FNV header, debounced auto-save, and preset fallback on a bad/empty blob; a "Factory reset" restores defaults. |
| **M4** encoder + expression + de-chunk | **implemented + tested** | absolute/relative encoder, click-up push, coconut de-chunk hysteresis, unified `feedback_mode`. 2.8-gamma LED brightness + linear backlight dim (off below 40%). |
| **M5** pad / Launchpad emulation | **scaffolded** | `pad.nim`: pad trigger + addressing exist; color velocity map + full MPK handshake are TODO (needs the capture in SPEC Q-pad-colors). |
| **M6** first-run picker + presets + probe | **implemented** | first-run profiles + Clovis/Loopy presets, the gear-preset submenu, factory reset, the custom-message editor (cc=custom), and the in-app hardware-probe action (serial report + candidate `board.json`, live GPIO echo) are all wired. Other gear presets (Helix/Kemper/Sonicake/…) are picker-visible but content-pending. |
| **M7** headless / DIY path | **implemented** | `display.present=false` disables the UI; DIY demo board descriptor + `board.example.json` provided. |

### On-device bring-up status (P1–P4)

| Phase | Status | Notes |
|---|---|---|
| **P1 — headless MIDI foot controller (flashable)** | **done — builds to `icaptain.uf2` and links** | `stdio`/USB init, switch GPIOs (active-low + pull-ups), WS2812 via PIO (GRB), USB-MIDI out via a composite CDC+MIDI TinyUSB device, SDK-timer `ticks_ms`. Pressing a switch emits its CC on USB-MIDI and sets its LED per the value→color rule. |
| **P2 — encoder / ADC / radio** | **mostly done** | quadrature encoder read (rotate→MIDI wired on main screen), expression ADC + coconut de-chunk wired into the loop, battery ADC (placeholder divider scaling), **LC12S radio UART MIDI** in/out at 31250 on PORT_AIR. The module's RF **config-frame write** is a documented stub (`icap_radio.c`) — the exact LC12S frame layout needs datasheet/probe confirmation; the user's module is already configured, so MIDI-over-air works without it. |
| **P3 — display UI (LVGL)** | **compiles + links into `icaptain.uf2`; flush stub only** | `-d:useLvgl` on. Hand-written `src/icaptain/ui/lvgl.nim` binds the LVGL 8.3.11 surface v1 uses (obj/label/list/bar/arc/led/img + display driver); `ui/render.nim` builds every screen from the nav/model state; `vendor/lvgl` is compiled into the firmware with `vendor/lv_conf.h` (RGB565, 19 KB partial draw buffer). **Remaining to light the panel: the ST7789 SPI `flush_cb` in `csource/icap_display.c` + the screen SPI pins (TBD-HW, SPEC §12a).** (futhark was tried first and rejected — the exploration is in git history, commit 47ef028 `lvgl_explore/`: it binds all of LVGL but Nim can't compile the result because LVGL's macro-conditional `lv_color_t` union gets two hashes and futhark's dedup drops one.) |
| **P4 — flash persistence / MPK pad / probe action** | **persistence + probe done; MPK pad pending** | **Config now persists to flash on-device**: a reserved 16 KB sector (absolute offset `0x1FC000`) holds an `ICF1` magic + length + FNV-1a header and the three config JSONs; `boot` loads it over the preset, and `tick` auto-saves (2.5 s debounce) whenever the config changes. The **in-app hardware-probe action** emits a serial report + candidate `board.json` and live-echoes GPIO/encoder events. The standalone pin-discovery firmware (`probe/` → `probe.uf2`) remains for the joint hardware session. MPK pad handshake is still not wired on-device. |

---

## Board descriptor format (SPEC §2b)

A board is a compile-time `const` (see `boards.nim`: `STD10`, `DIY_DEMO`), and
any of it can be overridden by a `board.json` on the config drive so a DIY
builder can re-wire without recompiling. `board.example.json` is a working
sample. Pin values: a real GPIO number, `-1` (`TBD_PIN`, not yet probed, treated
as unwired), or `-2` (`NO_PIN`, feature absent).

The **STD10** descriptor carries the confirmed facts (SPEC §0, §12c): stock
Raspberry Pi Pico, 10 switches, 3 NeoPixels/switch, 240×240 ST7789, and the
LC12S radio on **UART GP16/GP17, CS=GP4, SET=GP5** (config @9600 → 31250 MIDI).

### Config files on the drive (SPEC §3a)

`system.json`, `controls.json`, `palette.json`, optional `board.json`. All use
`snake_case` keys and `"RRGGBB"` colors. Loaders are total — a missing or
malformed field falls back to its default, so a hand-edit can never brick boot.
See `presets/*.json` for real, generated examples.

---

## TODO / TBD-HW (every open hardware item)

The pin gated on the joint hardware probe (SPEC §12) is **declared in the
board descriptor but left unwired (no-op) behind the HAL**:

- **`battery_charge_en`** (SPEC §12a #2) — charger-enable GPIO unknown.
  `hal.charge_enable` records only; the "Charge battery" UI + NiMH confirm work,
  but drive nothing yet. `boards.nim` (`STD10.battery_charge_en = TBD_PIN`).

Other `TBD_PIN`s on the STD10 descriptor (switch GPIOs, encoder, expression
ADC, battery ADC, SPI pins) are also filled by the probe. Additional TODOs are
marked inline:

- `hal/hal_pico.nim` — all RP2040 bring-up bodies (GPIO, WS2812 PIO, ADC, ST7789
  SPI, encoder, LC12S config frame + 31250 UART, TinyUSB MIDI, CDC serial).
- `ui/lvgl.nim`, `ui/render.nim` — flesh out the LVGL bindings + per-screen draw.
- `pad.nim` — the MPK color↔velocity map (SPEC Q-pad-colors) and the handshake.
- `probe.nim` — the interactive read-only GPIO scan loop (SPEC §12b). (The
  in-app probe *action*, SPEC §12b, is done; this standalone scanner is extra.)
- Config persistence is **done** (flash-backed, see `csource/icap_flash.c` +
  `hal_pico.flash_save/flash_load`); the MPK pad handshake is the remaining
  on-device TODO (`pad.nim`).

---

## Resolved SPEC ambiguities (for review)

1. **Palette indexing.** SPEC §7 (indices 1..126, CC-value-addressed) and the
   prototype (0-based JS array displaying `i+1`) disagree on representation.
   iCap'n adopts the SPEC numbering as canonical: an index here is the displayed
   number and the CC value (1..126); entry #1 defaults to off/black. Prototype
   values were `+1`-translated into the Clovis preset. See `models/palette.nim`.
2. **Clovis feedback channel.** SPEC §3c says Clovis sends on ch1 but takes
   feedback on **ch16**. The frozen control model (§4a) has one `channel` per
   control, so a distinct feedback channel is not representable in v1; Clovis
   switches send and listen on ch1. Flagged as a queued tweak (a per-control
   `feedback_channel`). See `presets.nim`.
3. **Off-color floor.** SPEC §7 says off colors need a component ≥ `0x04`. Applied
   in `palette.with_floor`, but true black (all zero) is left as off (a deliberate
   "LED off" rather than a dim gray).
