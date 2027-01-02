# iCap'n — conventions for Claude

## Code style

Ruby-style casing (as in github.com/getenu/enu; when in doubt, do what it does). Nim is
style-insensitive past the first letter, so this is a *source-text* convention, not a
correctness one, and it applies to calls into other people's code too:

- **Types**: PascalCase (`ListView`, `Widget`).
- **Constants and enum values**: SCREAMING_SNAKE_CASE (`MAX_DEPTH`, `PEDAL_ID`, `SC_MAIN`).
- **Everything else** (procs, macros, templates, variables, parameters, fields): snake_case,
  including third-party names that start with a lowercase letter: `build_html` (Karax's
  `buildHtml`), `open_array`, `do_assert`, `new_seq`, `get_str`.
- **Third-party enum values** keep their own spelling (`JObject`, `nkIntLit`): they don't fit
  either way.
- Spelling only matters where a Nim name leaves Nim: a bare `importc`/`exportc` (the C or wasm
  symbol is the name as written), `$` or `parse_enum` on an enum without explicit strings (the
  text is the value as declared), and JS property names. Name those explicitly when renaming.
- **American spelling** everywhere (code, the rig format, the editor's and the pedal's text, docs):
  "color", "behavior", "center", "gray", "favorite", -ize. Vendored code and data and quoted
  names keep theirs.
- Don't drift into camelCase. `tests/test_style.nim` (in `test_all`) checks our Nim sources
  (not vendored code); its allowlist names each exception and why.

## LVGL binding layers

Two layers (see memory `icaptain-binding-layers`):
1. `ui/lvgl.nim` — thin, faithful raw binding, real `lv_*` names, no C shims
   (`lv_color_t` is an opaque importc type made by `lv_color_make`).
2. `ui/scene.nim` — idiomatic Nim layer the UI uses: persistent `Widget`s with
   change-detecting setters (LVGL invalidates unconditionally, so we dedup).
   `render.nim` builds each screen's widgets once and updates them in place.

## Build / flash / test

- Build firmware: `./build_pico.sh` (toolchain paths come from the gitignored
  `local.env`, which it sources)
  (watch for `>> built:` — a stale `.uf2` otherwise flashes silently).
- Host tests: `nim c -r --hints:off tests/test_all.nim`, and the rules runtime
  against the DSL evals and the reference engine:
  `nim c -r --hints:off tests/test_rules.nim` (kept separate: it imports the
  reference engine, whose names clash with the firmware's). A control run as the
  pedal's record and as the program must do the same: `tests/test_both_ways.nim`
  (in `test_all`; `BOTH_WAYS_N=1000` for more random rigs, `BOTH_WAYS_SEED` for others: a
  failing one names its seed). The host HAL's clock (`hal_sim`) moves only when a test moves it,
  never with real time, so the Nim tests time the same on a slow machine.
  The simulator's self-tests, as CI runs them (`.github/workflows/ci.yml`: a build job, then
  jobs side by side): `node sim/run_tests.mjs` (`--fast`, the default: the engine tests;
  `--chrome` the editor's; `--slow` updates, the heap, lockstep; `--match` the emulator against
  rp2040js; `--all`; names to pick some; `--list`). It says what each needs when it's missing.
- Rules: a whole-pedal document (standard + advanced controls, `UNIFIED-CONFIG.md`)
  goes to the pedal as a config plus a program. `tools/rulesc.nim` compiles a
  tree, or `split`s a document against the pedal's config (`build/icapn-upload
  <port> read config pedal.cfg`) and `merge`s one back; `build/icapn-upload`
  (from `tools/icapn-upload.swift`) `send`s the result over SysEx (`SYSEX.md`);
  `web/editor/build.sh` rebuilds the browser editor (`python3 tools/serve.py` serves the repo
  with caching off: the editor at `/web/editor/app/`, the sim at `/sim/web/`; over HTTPS
  when opened from another machine, since Safari drops its JIT on plain HTTP there). The
  editor (`web/editor/app/`, Nim with Karax (vendored in `web/vendor/karax`), design in
  `ADVANCED-EDITOR.md`; the page is `main.nim`, its areas in `main/`, included in order) is tested by `nim c -r --hints:off tests/test_editor_model.nim` (its
  document model runs natively); `web/editor/index.html` is an internal text editor for the
  document (`?dev` on the editor links to it; never point users at it; its `icapn.js` and
  `examples.js` are build.sh's, not in git). The pedal drawing
  (`web/pedal/`) is the simulator page's (`sim/web/`); the editor boots the simulator with the
  document on every change and in Play (`rules/upload`, `rulesc upload`),
  checked by `node sim/play_selftest.mjs` (needs `build/rulesc` and `sim/web/build.sh`'s inputs).
  The editor's simulator runs on the host engine (below) by default, the simulator page's on
  the emulator (its point: the real firmware image); `?engine=nemu` / `?engine=host` on either
  picks the other. `sim/web/build.sh` makes `sim/web/sim.bundle.js` (code only: `IcapSim`,
  `IcapSimLoader`, `IcapLink`, `IcapMirror`, `IcapFirmware`) and `sim/web/assets/` (`pack.mjs`:
  `host.<hash>.wasm`, `nemu.<hash>.wasm`, `firmware.<hash>.json`, the firmware's flash as gzipped
  `fw-<offset>.<hash>.gz` parts), fetched as needed: a page's engine as it loads (the emulator's
  with the firmware it boots: all but the slot it doesn't run), the firmware's description on Connect, one slot's
  part for an update, all of them for Download (`sim/firmware.mjs`). Node tools pass the compiled
  modules and the uf2 themselves (`sim/engine.mjs`). `node tools/stage_site.mjs [out]` stages the
  published site (`.github/workflows/pages.yml`): the simulator page at the root, the editor at
  `editor/`, every file but a page named by its content and the scripts minified; the docs at `docs/`.
  The docs (`docs/`: nimibook with enu's docs theme, `book.nim` their contents, a page's `.nim` and
  `.md` under `docs/book/`): `docs/build.sh` (fetches nimib 0.3.12 and nimibook 0.3.1 into
  `build/docs-deps`, builds into `build/docs`).
  Mirror mode (`MIRROR.md`: the editor shows a connected pedal's screen live, its core1
  on the host engine fed the stream the pedal sends): `node sim/host/mirror_selftest.mjs`
  (host against host, every pass), `node sim/mirror_lockstep.mjs` (the uf2 on nemu against
  the host mirror over SysEx, with faults), `node sim/mirror_perf.mjs` (core1's cost).
  Add gear (the gear list searched, `web/editor/app/gear_picker.nim`: ADVANCED-EDITOR.md, "Adding gear"):
  `node sim/editor_gear_picker_selftest.mjs` (Chrome). Gear that remembers its device (the rig's `device`: its panel's
  From the gear list, Change…, Update to the list's map, `gear_change.nim`) and the empty first launch (Start a rig;
  `?example` opens one for the tests): `node sim/editor_gear_change_selftest.mjs` (Chrome).
  The device a rig is drawn for (`web/editor/app/device.nim`, the rig's `editor.board`, never sent:
  ADVANCED-EDITOR.md, "The device"; the section headed Cap'n, its screen always drawn: a DIY board's in a
  box at its right, This device's (no hardware: the rig runs here) alone and larger, a headless board's the simulator's as if it had one
  (the host engine's `+screen`), no Tuner offered there; the body or that box opens Cap'n, the rig's own
  steps and parts): `node sim/editor_device_selftest.mjs` (Chrome).
  The editor's buttons in a row for short, fixed choices (ADVANCED-EDITOR.md, "Buttons in a row, not menus"):
  `node sim/editor_radio_selftest.mjs` (Chrome).
  The editor and a pedal (or the simulator) both changing the rig at once:
  `node sim/editor_sync_selftest.mjs` (Chrome; PEDAL-CONNECT.md, "Kept in step").
  The editor's one mode (the pedal always live; Select or Play: their buttons, V, H, Esc, and their
  ⌘/⌥ modifiers, a pedal press never selecting, page tabs moving the pedal, Undo while playing, a rig
  that can't run, Play's clicks on groups and gear, the screen in the drawing (between switches 2/3 and 7/8, the encoder between 3/4 and 8/9: `device.hardware_layout`), a click on it, in either mode, Screen's panel with the screen larger and the hold button under it, picking the Tuner on it; in Select an expression pedal's slider selects it; nothing pressed or turned by a scroll): `node sim/editor_onemode_selftest.mjs` (Chrome; ADVANCED-EDITOR.md, "The pedal").
  The pedal's config is binary (`config_io.nim`, SYSEX.md): the pedal handles no JSON config;
  the editor and the tools convert (`config_json.nim`). `node sim/upload_heap_selftest.mjs`
  uploads rigs as big as the pedal takes (the most gear, program, pages), again and again, boots
  each from flash, and checks the heap and core0's stack on the emulator (needs the firmware
  build's `csource/build/icaptain_a.elf`): the host engine has no such limits (`sim/README.md`,
  "Memory"), so this is what says a rig the editor takes fits the pedal.
  The gear library (Known gear in the editor): OpenMIDI's devices (`db/openmidi/`, a vendored
  snapshot, Apache-2.0: its `NOTICE`; `tools/openmidi_refresh.sh [ref]` refreshes it and rebuilds),
  converted, with our records over them (`db/gear/*.json`, one device each with every fact's source
  and confidence, naming the OpenMIDI device they enrich; `db/SCHEMA.md`, the mapping brief
  `db/SOURCING.md`: missing devices and corrections go upstream, the owner sends them); `nim c -r
  --hints:off tools/gear_library.nim` checks them and writes `web/editor/app/gear_library_data.nim`
  (OpenMIDI's gear compact: `gear_compact.nim`) and `db/openmidi-diffs.md` (where ours and
  OpenMIDI's disagree) (`tests/test_editor_model.nim` fails when it's stale).
  Your rigs in the editor, one list with a connected pedal's saved rigs (by id, only the open rig
  copied; Delete from both, Remove from pedal, a full pedal: PEDAL-CONNECT.md, "Your rigs: one
  list"): `node sim/editor_rigs_selftest.mjs` (Chrome).
  Saved rigs (Setup > Rig > Save rig / Load rig, `rig_store.nim`, SYSEX.md "Saved rigs":
  deflated (`deflate.nim`, `inflate.nim`) in 4 KB sectors, by serial, in the region below
  the kept state and, on a chip bigger than 2 MB, past 2 MB (`flash_chip.nim`: the JEDEC ID
  and the board's size; `dfu/layout.nim`); RAM on the host engine; none on the ESP32-S3):
  `tests/test_rig_store.nim` (in `test_all`: deflate round trips, the flash-size decision,
  power cuts at every flash operation of a save, overwrite and delete, full, two areas, the
  menus, the SysEx, the rig it plays saved as another takes its place) and
  `node sim/saved_rigs_selftest.mjs` (the pedal's menus and the editor's Pedal, on both engines;
  nemu with `flashWrites`, kept through a restart, and an 8 MB chip with `flashLog2`).
  The kept state (each rig as it was left, across a power cycle, sent at boot and on a rig
  loaded: `live_store.nim`, FIRMWARE-CHANGES 73; 0x1F2000 in flash, never part of a rig; RAM on
  the host engine; none on the ESP32-S3): `tests/test_live_store.nim` (in `test_all`: the 1 s
  debounce, power cuts at every flash operation, a full half moved, per rig, read back with no
  trace) and `node sim/live_state_selftest.mjs` (a knob and a toggle played, the emulator
  restarted with its flash: back, and the state sent once after the start steps; both engines).
  Pages on the pedal (UNIFIED-CONFIG.md, "Pages": the config's, standard switches per page, the
  menus' Setup > Rig > Pages): `tests/test_pages.nim` (in `test_all`) and `node sim/pages_selftest.mjs`
  (both engines).
  The tuner (`TUNER.md`: its screen fed our PITCH SysEx (the AUv3), Fractal's message, or note + pitch bend from other trackers, the Pedal's `tuner` and its own steps (`gear.pedal.tuner`, Screen's Tuner),
  TUNER on every output): `tests/test_tuner.nim` (in `test_all`) and `node sim/tuner_selftest.mjs`
  (both engines); the app's AUv3 (`apple/iCapnTuner`, its code `apple/TunerKit`): `swift test` there.
  The rig's tempo (UNIFIED-CONFIG.md, "Tempo": Tap tempo, MIDI clock out per port from core0, a clock
  heard having the tempo, thru, lights blinking with the beat; `tempo.nim`): `tests/test_tempo.nim` (in
  `test_all`) and `node sim/tempo_selftest.mjs` (both engines; prints the clock out's jitter); the editor's
  Tempo, MIDI clock out, Tap tempo, Start / Stop / Continue and Blink with tempo: `node sim/editor_tempo_selftest.mjs` (Chrome).
  Expression pedals (calibrated on the ADC's 12-bit counts, the pedal's own: `jack_input.nim`, Setup's
  Calibrate, the editor's panel; SYSEX.md, "Calibrating a jack"; then the rig's `curve`; the Sweep step): `tests/test_expression.nim` (in
  `test_all`), `node sim/expression_selftest.mjs` (both engines), `node sim/editor_expression_selftest.mjs` (Chrome).
  Connecting to a real pedal (`PEDAL-CONNECT.md`: `web/editor/app/connect.nim`, `pedal.js`) is
  tested by `nim c -r --hints:off tests/test_connect_editor.nim` and, end to end over a fake
  cable to the simulated pedal, `node sim/connect_selftest.mjs` (needs `nim`; with a controller on the
  computer passed to and from the pedal, and with none connected the simulator: CONTROLLERS.md, "Finding the controller"). The sim
  runs on its own emulator (`sim/nemu/`, rp2040js ported to Nim, built to wasm by
  `sim/nemu/build.sh`, which `sim/web/build.sh` runs; it needs the wasm toolchain:
  `brew install llvm lld wasi-libc wasi-runtimes binaryen`). It emulates both cores by
  default, so the firmware runs dual-core as on silicon (`ICAP_SIM_DUAL=0`, `?dual=0`: one
  core; `sim/bench_dual.sh` times both). With one core it must match stock rp2040js
  (`ICAP_SIM_ENGINE=js`): the hashes of `node sim/emu_bench.mjs --nemu` and
  `node sim/emu_bench.mjs` (both single-core), and `node sim/nemu/fuzz.mjs`.
  A second engine, the host engine (`sim/host/`, built by `sim/host/build.sh`, which
  `sim/web/build.sh` runs), emulates no CPU: the firmware's own code built to wasm over
  `hal/hal_host.nim` (`-d:sim_host`), both cores' passes taken in turn in one thread, for
  boards on other chips, and the editor's. `?engine=host` on the sim page (the editor's default),
  `ICAP_SIM_ENGINE=host` for node tools; `node sim/host/compare.mjs` checks it against the
  emulator. It has no heap or stack limits of the pedal's: the editor refuses a rig bigger than
  the pedal's flash regions (`src/icaptain/rules/upload.nim`), and `upload_heap_selftest` checks on
  the emulator that rigs that size fit the pedal's heap.
  Mirror mode (`MIRROR.md`: core1 alone, replaying a recorded pedal) is checked by
  `node sim/host/mirror_selftest.mjs`. It doesn't model
  real timing, the second core's concurrency, flash/XIP, or the exact ARM binary.
- Flash: `csource/build/icaptain.uf2` is what a pedal is flashed with (`tools/mkimage.py`):
  boot2 and the bootloader (`src/icap_boot.nim`), the app linked for slot A
  (`csource/build/icaptain_a.bin`), and a slot record saying A runs, B not placed
  (`SYSEX-DFU.md`, `dfu/layout.nim`); slot B's image (`icaptain_b.bin`, linked at 0x010000 +
  the slot size) and the updater's (`icap_updater.bin`, `src/icap_updater.nim`) come besides it,
  sent by the editor, never flashed by hand. The slot size is one build setting (`ICAP_SLOT_KB`,
  576 KB; `ICAP_SLOT_KB=704 ICAP_BUILD_DIR=csource/build-704 ./build_pico.sh` builds the bigger
  slots the tests grow to; a pedal on 640 KB slots shrinks to them over USB, its rigs' floor
  lowered once the new firmware's confirmed: SYSEX-DFU.md, "Shrinking the slots"). The first time, and whenever the editor can't (a pedal that doesn't
  answer, flashed before the bootloader, or on the bootloader before version 2 when the slots
  change), by hand: 1200-baud touch on
  the pedal's serial port (`ls /dev/cu.usbmodem*`; e.g. `usbmodem24301`, the number follows the
  USB socket), then `picotool load -x csource/build/icaptain.uf2` (or BOOTSEL and
  copy it onto RPI-RP2); that starts over in slot A and keeps the rig, settings, saved rigs and
  kept state. After
  that, the editor updates the pedal to the firmware it carries (the same uf2 and the images
  besides it, split into `sim/web/assets/`): its Connect offers it when the pedal's build id
  differs (`PEDAL-CONNECT.md`), moving saved rigs and going through the updater when the
  slots change size. `node sim/dfu_selftest.mjs` runs updates end to end on the emulator
  with `flashWrites` (nemu's flash erase/program and watchdog restart, off by default so the
  benches match stock rp2040js), including an update from the previous protocol's firmware
  (`build/old-firmware.uf2`, built by `sim/old_firmware.sh [rev]`), the 704 KB build's slots
  grown from A and from B with power cuts at each step, and a pedal on the first flash layout
  (`build/first-layout.uf2`: `sim/old_firmware.sh d64af7e first-layout`), and the slots shrunk from
  640 KB from A and from B with power cuts (`build/slots-640.uf2`: `sim/old_firmware.sh 7bd4f49
  slots-640`; each with that commit's upload and example rigs, `build/<name>-bridge.js` and
  `-examples/`, so the rigs saved on it are in its config's layout); `--only=update,cuts,...`
  runs some, `--bench` times them raw and deflated. The host engine and stock
  rp2040js can't update. `build/icapn-upload icap info` asks a real pedal what it runs (the
  port is a MIDI name, not a `/dev` path). Node tools end with `exitWhenIdle`
  (`sim/exit-when-idle.mjs`), never `process.exit()`: node 24 can deadlock in it.
- The iPhone / iPad / Mac app (`apple/README.md`): the editor in WKWebViews with a UIKit toolbar and
  panel (Mac Catalyst for the Mac), CoreMIDI given to the page as Web MIDI. `cd apple && xcodegen`
  makes the project (not in git); build the editor first (the app copies it in). The page's half
  (`web/editor/app/native.js`, `native_state` / `icap_app_do` in `main/native_app.nim`: the right side drawn
  into the panel's own document) is checked by `node sim/editor_app_selftest.mjs` (Chrome). Rigs in
  the app and the plugin are files in iCloud Drive, never the page's storage (`apple/README.md`,
  "Rigs": `RigFolder.swift`; `apple/tests/run.sh`).
  Two plugins come with it: "iCap'n Tuner" (`apple/TunerKit`) and "iCap'n" (`apple/PLUGIN.md`:
  the firmware native as a MIDI plugin, the editor in its window, editing the plugin's engine
  only, as This device: a pedal is edited in the app). Its engine: `apple/build_engine.sh` (the host engine's
  code as C for Apple's platforms, an xcframework in `apple/EngineKit`), then `cd apple/EngineKit &&
  swift test`; the page's half: `node sim/editor_plugin_selftest.mjs` (Chrome).
- ESP32-S3 (`ESP32-S3.md`: DIY boards `s3_devkitc`, `s3_supermini`, headless, BLE MIDI as the
  wireless port): `./build_esp32.sh` (ESP-IDF 5.5 in `~/esp/esp-idf-v5.5`; `ICAP_BOARD=`,
  extra args go to `idf.py`, e.g. `-p PORT flash monitor`). Its real binary on Espressif's QEMU:
  `ICAP_QEMU=1 ./build_esp32.sh && node sim/esp32_qemu_selftest.mjs`; its boards on the host
  engine: `node sim/host/s3_boards_selftest.mjs`.
- USB connects to a computer (a USB device, the default) or gear (the pedal the USB host of a
  MIDI device: `USB-HOST.md`, `csource/icap_midi_host.c`), chosen at power-on: a pedal setting,
  or footswitch 1 (computer) / 6 (gear) held while powering on, which is kept. In gear mode no
  editor reaches the pedal. `node sim/usb_role_selftest.mjs` checks it power-on to power-on on
  the emulator (which has no USB: not a device).

## Editor and pedal wording

- **Standard names first:** call a thing by the standard, well-understood name guitarists and MIDI
  users already know (Momentary, Latching, Radio group, Program Change, Expression, Tap tempo),
  even where a plainer phrase seems friendlier. The friendly description goes in the option's ⓘ
  text. Make up a name only when no standard one exists.
- **Show only what applies:** an option that depends on something the rig hasn't got (groups,
  pages, pads) stays hidden until it has one. With no groups, "+ Group" is all there is of them.
- **A choice never writes or moves steps the owner can see.** If a setting needs steps, store
  the setting and let the lowering, or steps that are never shown, do the work.

## Design notes (moved from the old README)

- `SPEC.md` is the original design spec and `ui-prototype.html` the original
  interactive UI spec. Both predate much of the implementation: useful for
  intent, but check the code before trusting a detail. Don't cite `SPEC §n` in
  human-facing docs.
- **Palette:** colors only (hues at full brightness), numbered 1..126 as shown;
  0 is "none" and there's no black entry. Brightness is where a color is used:
  a switch on at 100%, off at the rig's Off brightness (10% default)
  unless it says (`Shade`, `models/palette.nim`). (The UI prototype used a
  0-based array displaying `i+1`.)
- **Dim colors:** low brightnesses are floored so they stay visibly colored
  (LED and screen), except brightness 0, a deliberate "LED off".
- **Board pins:** in a board descriptor, `-1` = `TBD_PIN` (not yet probed, treated
  as unwired) and `-2` = `NO_PIN` (feature absent); the HAL no-ops both.
  `config_io.load_board_override` parses a `board.json`, but nothing loads one on
  the device yet (part of the home-built-controller work).
- **Config persistence:** the three config JSONs live in a reserved 16 KB flash
  sector at `0x1FC000` (`ICF1` magic + length + FNV-1a header,
  `hal/pico/flash.nim`); `tick` auto-saves 2.5 s after a change. rp2040js
  doesn't emulate flash erase/program, so saves don't persist in the sim.
- **Known gaps / TODOs:**
  - Pads (`PADS.md`, `pad.nim`): the color messages follow Akai's published
    APC mini mk2 protocol; how Loopy Pro and an MPK behave with the pedal is
    still to check on real ones (PADS.md and CONTROLLERS.md, "To check"). A controller's pads
    played as controls (`CONTROLLERS.md`, "Pads you play": the pedal colors them, pings the
    controller, refreshes the lights): `node sim/pad_controls_selftest.mjs` (both engines:
    presses, hold, double-tap, the Device Inquiry, the refresh, the controller answering and
    not, the output looped back) and `node sim/editor_pads_selftest.mjs` (Chrome: the pads under
    the pedal, Play's presses, "?" / "connected").
  - An Arturia MiniLab 3 beside the pedal (`CONTROLLERS.md`, `controllers.nim`: every byte of
    it in one table, from community reverse engineering, all unverified): its knobs, faders and
    encoder turn gear knobs as an expression pedal (`dial` / `fader` / `encoder` controls), or
    mirror another control of their shape (`same_as`, CONTROLLERS.md "Mirroring": any pressed
    control another, any turned one another, footswitches and jacks too), the pedal pops the knob up on its screen and
    colors its pads in RGB over SysEx (which Cubasis may not pass). `node sim/minilab_selftest.mjs`
    (a fake MiniLab, both engines: turns, both encodings, the fader's pickup, popups, the pedal's
    2 s view per Status, colors, Arturia's reply, the output looped back, the same as) and
    `node sim/editor_minilab_selftest.mjs` (Chrome: its cells under the pedal, Play's turns, the
    knobs it turns, mirroring, the gear's settings, "?" / "connected").
  - `hal/pico/radio.nim`: the LC12S config-frame write is a stub (the stock
    module setup works without it).
  - USB VID/PID in `usb_descriptors.c` are placeholders (`0xcafe`/`0x4d49`); never
    imitate another product's identity.
  - Gear mode (`USB-HOST.md`) works on a stock STD10 with the Pocket Master (plain
    cables); it has no switch to power its USB-B port (`usb_vbus_en` is TBD), so gear
    that needs the host's 5 V needs it from outside.

## Git

- **No AI attribution in commits or PRs**: never add `Co-Authored-By: Claude …`
  (or any other AI/tool attribution trailer or footer) to commit messages or
  pull-request descriptions. The owner's standing preference; it overrides any
  default attribution guidance.
