# iCap'n — conventions for Claude

## Code style

Use Ruby-style casing, as github.com/getenu/enu does, and when in doubt do what enu does. Nim
treats names as equal when they differ only in case or underscores after the first letter, so this
is a convention for the source text, not for correctness. It applies to calls into other people's
code too.

- **Types** use PascalCase, for example `ListView` and `Widget`.
- **Constants and enum values** use SCREAMING_SNAKE_CASE, for example `MAX_DEPTH`, `PEDAL_ID`,
  `SC_MAIN`.
- **Everything else** uses snake_case: procs, macros, templates, variables, parameters and fields.
  This includes third-party names that start with a lowercase letter. Write `build_html` for
  Karax's `buildHtml`, and likewise `open_array`, `do_assert`, `new_seq`, `get_str`.
- **Third-party enum values** keep their own spelling, for example `JObject` and `nkIntLit`. They
  fit neither rule.
- Spelling matters only where a Nim name leaves Nim. A bare `importc` or `exportc` makes the name
  as written the C or wasm symbol. `$` or `parse_enum` on an enum without explicit strings gives the
  value's text as declared. JS property names are used as written. When you rename one of these,
  give the outside name explicitly.
- **American spelling** applies everywhere: code, the rig format, the editor's and the pedal's text,
  and the docs. Write "color", "behavior", "center", "gray", "favorite", -ize. Vendored code and
  data keep their own spelling, and so do quoted names.
- Don't drift into camelCase. `tests/test_style.nim`, in `test_all`, checks our Nim sources but
  not vendored code. Its allowlist names each exception and why.

## LVGL binding layers

There are two layers, described in the memory `icaptain-binding-layers`.

1. `ui/lvgl.nim` is a thin, faithful raw binding. It uses the real `lv_*` names and has no C shims.
   For example, `lv_color_t` is an opaque `importc` type made by `lv_color_make`.
2. `ui/scene.nim` is the idiomatic Nim layer that the UI uses. Its persistent `Widget`s have
   setters that detect changes. LVGL invalidates on every set, so our setters skip sets that change
   nothing. `render.nim` builds each screen's widgets once and updates them in place.

## Build / flash / test

Tests marked "Chrome" drive the editor in Chrome. Tests marked "both engines" run on the emulator
and on the host engine.

### The firmware

Build it with `./build_pico.sh`, which sources the gitignored `local.env` for the toolchain paths.
Watch for the `>> built:` line. Without it, the `.uf2` is stale, and flashing it gives no warning.

### Host tests

- Run the host tests with `nim c -r --hints:off tests/test_all.nim`.
- `nim c -r --hints:off tests/test_rules.nim` checks the rules runtime against the DSL evals and the
  reference engine. It is kept out of `test_all` because it imports the reference engine, whose
  names clash with the firmware's.
- A control must do the same whether it runs as the pedal's record or as the program.
  `tests/test_both_ways.nim`, in `test_all`, checks this on random rigs. `BOTH_WAYS_N=1000` tries
  more rigs, and `BOTH_WAYS_SEED` tries others. A failing run names its seed.
- The host HAL's clock (`hal_sim`) moves only when a test moves it, never with real time. So the
  Nim tests time the same on a slow machine.

### The simulator's self-tests

`node sim/run_tests.mjs` runs them as CI does. CI (`.github/workflows/ci.yml`) has a build job,
then jobs side by side. When a test's requirement is missing, the runner says what it needs.

- `--fast`, the default, runs the engine tests, and `--chrome` the editor's.
- `--slow` runs the updates, the heap and lockstep.
- `--match` checks the emulator against rp2040js.
- `--all` runs everything, test names pick some, and `--list` lists them.

### Rules and uploading

- A rules document covers the whole pedal, standard and advanced controls (`UNIFIED-CONFIG.md`). It
  goes to the pedal as a config plus a program.
- `tools/rulesc.nim` compiles a tree. It can also `split` a document against the pedal's config,
  and `merge` one back. `build/icapn-upload <port> read config pedal.cfg` reads the pedal's config.
- `build/icapn-upload`, built from `tools/icapn-upload.swift`, uses `send` to send the result over
  SysEx (`SYSEX.md`).
- The pedal's config is binary (`config_io.nim`, `SYSEX.md`), and the pedal handles no JSON
  config. The editor and the tools convert with `config_json.nim`.

### The editor

- `web/editor/build.sh` rebuilds the browser editor.
- `python3 tools/serve.py` serves the repo with caching off. The editor is at `/web/editor/app/`
  and the simulator at `/sim/web/`. From another machine, serve it over HTTPS, because Safari drops
  its JIT on plain HTTP from another machine.
- The editor is `web/editor/app/`, written in Nim with Karax, which is vendored in
  `web/vendor/karax`. Its design is in `ADVANCED-EDITOR.md`. The page is `main.nim`, and its areas
  are the files in `main/`, included in order.
- `nim c -r --hints:off tests/test_editor_model.nim` tests the editor's document model, which runs
  natively.
- `web/editor/index.html` is an internal text editor for the document. With `?dev`, the editor
  links to it. Never point users at it. Its `icapn.js` and `examples.js` come from
  `web/editor/build.sh` and are not in git.
- The pedal drawing, `web/pedal/`, belongs to the simulator page, `sim/web/`.
- The editor boots the simulator with the document on every change and in Play, through
  `rules/upload` and `rulesc upload`. `node sim/play_selftest.mjs` checks this. It needs
  `build/rulesc` and the inputs of `sim/web/build.sh`.
- By default the editor's simulator runs on the host engine, and the simulator page's on the
  emulator, since that page is there to run the real firmware image. On either page,
  `?engine=nemu` or `?engine=host` picks the other engine.

### The editor's features and their tests

- **Adding gear.** You search the gear list (`web/editor/app/gear_picker.nim`; ADVANCED-EDITOR.md,
  "Adding gear"). Test: `node sim/editor_gear_picker_selftest.mjs` (Chrome).
- **Gear that remembers its device**, stored as the rig's `device`. The gear's panel offers From
  the gear list, Change… and Update to the list's map (`gear_change.nim`). The same test covers the
  empty first launch, which offers Start a rig, and `?example` opens an example rig for the tests.
  Test: `node sim/editor_gear_change_selftest.mjs` (Chrome).
- **The device a rig is drawn for** (`web/editor/app/device.nim`; ADVANCED-EDITOR.md, "The
  device"). The rig stores it as `editor.board`, which is never sent. The section headed Cap'n
  always draws a screen.
  - A DIY board's screen is drawn in a box to the right of the section.
  - This device has no hardware, because the rig runs here. Its screen is drawn alone and larger.
  - A headless board shows the simulator's screen as if it had one (the host engine's `+screen`).
    No Tuner is offered there.
  - Clicking the body or that box opens Cap'n, with the rig's own steps and parts.

  Test: `node sim/editor_device_selftest.mjs` (Chrome).
- **Buttons in a row** for short, fixed choices (ADVANCED-EDITOR.md, "Buttons in a row, not
  menus"). Test: `node sim/editor_radio_selftest.mjs` (Chrome).
- **The editor and a pedal, or the simulator, changing the rig at once** (PEDAL-CONNECT.md, "Kept
  in step"). Test: `node sim/editor_sync_selftest.mjs` (Chrome).
- **The editor's one mode** (ADVANCED-EDITOR.md, "The pedal"). The pedal is always live, and the
  editor is in Select or Play. `node sim/editor_onemode_selftest.mjs` (Chrome) checks these things.
  - The Select and Play buttons, the V, H and Esc keys, and their ⌘ and ⌥ modifiers.
  - A press on the pedal never selects, and the page tabs move the pedal.
  - Undo while playing, a rig that can't run, and Play's clicks on groups and gear.
  - The screen in the drawing. It sits between switches 2/3 and 7/8, and the encoder between 3/4
    and 8/9 (`device.hardware_layout`).
  - A click on the screen, in either mode. Screen's panel, with the screen larger and the hold
    button under it. Picking the Tuner there.
  - In Select, an expression pedal's slider selects the expression pedal.
  - A scroll never presses or turns anything.
- **Your rigs** (PEDAL-CONNECT.md, "Your rigs: one list"). The editor lists your rigs and a
  connected pedal's saved rigs together, matched by id, and copies only the open rig. The test
  covers Delete from both, Remove from pedal, and a full pedal. Test:
  `node sim/editor_rigs_selftest.mjs` (Chrome).
- **The gear library** is Known gear in the editor: OpenMIDI's devices, converted, with our records
  over them.
  - `db/openmidi/` is a vendored snapshot, under Apache-2.0 (see its `NOTICE`).
    `tools/openmidi_refresh.sh [ref]` refreshes it and rebuilds.
  - Our records are `db/gear/*.json`, one device each. A record gives every fact's source and
    confidence, and names the OpenMIDI device it enriches. See `db/SCHEMA.md`, and the mapping
    brief `db/SOURCING.md`.
  - Missing devices and corrections go upstream, and the owner sends them.
  - `nim c -r --hints:off tools/gear_library.nim` checks the records. It writes
    `web/editor/app/gear_library_data.nim`, which holds OpenMIDI's gear in compact form
    (`gear_compact.nim`). It also writes `db/openmidi-diffs.md`, where ours and OpenMIDI's disagree.
    `tests/test_editor_model.nim` fails when the generated data is stale.

### The pedal's features and their tests

- **Saved rigs** (`rig_store.nim`; SYSEX.md, "Saved rigs") are Setup > Rig > Save rig and Load rig
  on the pedal.
  - They are deflated (`deflate.nim`, `inflate.nim`) into 4 KB sectors, by serial. They go in the
    region below the kept state, and on a chip bigger than 2 MB also past 2 MB. `flash_chip.nim`
    decides from the JEDEC ID and the board's size (see also `dfu/layout.nim`).
  - The host engine keeps them in RAM. The ESP32-S3 has none.
  - `tests/test_rig_store.nim`, in `test_all`, covers deflate round trips, the flash-size
    decision, power cuts at every flash operation of a save, overwrite and delete, a full store,
    two areas, the menus, the SysEx, and saving the rig the pedal is playing over another saved rig.
  - `node sim/saved_rigs_selftest.mjs` covers the pedal's menus and the editor's Pedal, on both
    engines. On nemu it uses `flashWrites` and checks that rigs are kept through a restart. It also
    tests an 8 MB chip with `flashLog2`.
- **The kept state** (`live_store.nim`, FIRMWARE-CHANGES 73) is each rig as it was left, kept
  across a power cycle. The pedal sends it at boot and when a rig is loaded. It is at 0x1F2000 in
  flash and never part of a rig. The host engine keeps it in RAM. The ESP32-S3 has none.
  - `tests/test_live_store.nim`, in `test_all`, covers the 1 s debounce, power cuts at every flash
    operation, a full half moved, the state per rig, and reading back with no trace.
  - `node sim/live_state_selftest.mjs` plays a knob and a toggle, restarts the emulator with its
    flash, and checks that both are back. It also checks that the state is sent once, after the
    start steps. It runs on both engines.
- **Pages on the pedal** (UNIFIED-CONFIG.md, "Pages"). The config has the pages, with standard
  switches per page, and the menus have Setup > Rig > Pages. Tests: `tests/test_pages.nim` (in
  `test_all`) and `node sim/pages_selftest.mjs` (both engines).
- **The tuner** (`TUNER.md`). Its screen is fed by our PITCH SysEx, which the AUv3 sends, by
  Fractal's message, or by note plus pitch bend from other trackers. The Pedal has a `tuner`, and
  the tuner has its own steps (`gear.pedal.tuner`, Screen's Tuner). TUNER is on every output.
  Tests: `tests/test_tuner.nim` (in `test_all`) and `node sim/tuner_selftest.mjs` (both engines).
  The app's AUv3 is `apple/iCapnTuner`, with its code in `apple/TunerKit`, where you run
  `swift test`.
- **The rig's tempo** (UNIFIED-CONFIG.md, "Tempo"; `tempo.nim`) covers Tap tempo, MIDI clock out
  per port from core0, a clock heard setting the tempo, thru, and lights blinking with the beat.
  - `tests/test_tempo.nim` (in `test_all`) and `node sim/tempo_selftest.mjs` (both engines) test
    it. The selftest prints the clock out's jitter.
  - `node sim/editor_tempo_selftest.mjs` (Chrome) tests the editor's Tempo, MIDI clock out, Tap
    tempo, Start / Stop / Continue and Blink with tempo.
- **Expression pedals** are calibrated on the ADC's 12-bit counts, and the calibration is the
  pedal's own (`jack_input.nim`; SYSEX.md, "Calibrating a jack"). You calibrate with Setup's
  Calibrate or in the editor's panel. The rig's `curve` applies after that. The Sweep step belongs
  here too. Tests: `tests/test_expression.nim` (in `test_all`), `node sim/expression_selftest.mjs`
  (both engines) and `node sim/editor_expression_selftest.mjs` (Chrome).

### Connecting to a real pedal

The design is `PEDAL-CONNECT.md`, and the code is `web/editor/app/connect.nim` and `pedal.js`.
`nim c -r --hints:off tests/test_connect_editor.nim` tests it. `node sim/connect_selftest.mjs`
tests it end to end, over a fake cable to the simulated pedal, and needs `nim`. That test also
passes a controller on the computer to and from the pedal. With no pedal connected, the controller
goes to the simulator instead (CONTROLLERS.md, "Finding the controller").

### The simulator's engines

- **The emulator, nemu**, is in `sim/nemu/`. It is rp2040js ported to Nim, built to wasm by
  `sim/nemu/build.sh`, which `sim/web/build.sh` runs. It needs the wasm toolchain:
  `brew install llvm lld wasi-libc wasi-runtimes binaryen`.
  - It emulates both cores by default, so the firmware runs dual-core as on silicon.
    `ICAP_SIM_DUAL=0`, or `?dual=0` on a page, runs one core. `sim/bench_dual.sh` times both ways.
  - With one core, nemu must match stock rp2040js (`ICAP_SIM_ENGINE=js`). The hashes of
    `node sim/emu_bench.mjs --nemu` and `node sim/emu_bench.mjs`, both single-core, must match, and
    so must `node sim/nemu/fuzz.mjs`.
- **The host engine**, in `sim/host/`, emulates no CPU. `sim/host/build.sh` builds it, and
  `sim/web/build.sh` runs that.
  - It is the firmware's own code built to wasm over `hal/hal_host.nim` (`-d:sim_host`). It takes
    both cores' passes in turn, in one thread. It runs boards on other chips, and the editor's.
  - Pick it with `?engine=host` on the sim page, which is the editor's default, or with
    `ICAP_SIM_ENGINE=host` for node tools. `node sim/host/compare.mjs` checks it against the
    emulator.
  - It has none of the pedal's heap or stack limits (`sim/README.md`, "Memory"). So the editor
    refuses a rig bigger than the pedal's flash regions (`src/icaptain/rules/upload.nim`).
  - `node sim/upload_heap_selftest.mjs` is what says that a rig the editor takes fits the pedal.
    On the emulator, it uploads rigs as big as the pedal takes, with the most gear, program and
    pages, again and again. It boots each from flash and checks the heap and core0's stack. It
    needs the firmware build's `csource/build/icaptain_a.elf`.
  - The host engine, and so mirror mode, doesn't model real timing, the second core's
    concurrency, flash and XIP, or the exact ARM binary.
- **Mirror mode** (`MIRROR.md`) shows a connected pedal's screen live in the editor. Core1 runs
  alone on the host engine, fed the stream the pedal sends, replaying the recorded pedal.
  - `node sim/host/mirror_selftest.mjs` runs host against host, every pass.
  - `node sim/mirror_lockstep.mjs` runs the uf2 on nemu against the host mirror over SysEx, with
    faults.
  - `node sim/mirror_perf.mjs` measures core1's cost.
- **The bundle.** `sim/web/build.sh` makes `sim/web/sim.bundle.js` and `sim/web/assets/`.
  - The bundle holds code only: `IcapSim`, `IcapSimLoader`, `IcapLink`, `IcapMirror`,
    `IcapFirmware`.
  - The assets, written by `pack.mjs`, are `host.<hash>.wasm`, `nemu.<hash>.wasm`,
    `firmware.<hash>.json`, and the firmware's flash as gzipped `fw-<offset>.<hash>.gz` parts.
  - Pages fetch them as needed (`sim/firmware.mjs`). A page fetches its engine as it loads, and
    the emulator also the firmware it boots, which is every part but the slot it doesn't run.
    Connect fetches the firmware's description. An update fetches one slot's part, and Download
    all of them.
  - Node tools pass the compiled modules and the uf2 themselves (`sim/engine.mjs`).
- Node tools end with `exitWhenIdle` (`sim/exit-when-idle.mjs`), never `process.exit()`, because
  node 24 can deadlock in `process.exit()`.

### The published site and the docs

- `node tools/stage_site.mjs [out]` stages the site that `.github/workflows/pages.yml` publishes.
  The simulator page is at the root, the editor at `editor/`, and the docs at `docs/`. Every file
  but a page is named by its content, and the scripts are minified.
- The docs in `docs/` use nimibook with enu's docs theme. `book.nim` lists their contents, and
  each page's `.nim` and `.md` are under `docs/book/`. `docs/build.sh` fetches nimib 0.3.12 and
  nimibook 0.3.1 into `build/docs-deps`, and builds into `build/docs`.
- The docs' screenshots are PNGs in `docs/book/images/`, kept in git. `node docs/shots/all.mjs` retakes
  them all from the current builds, and `ONLY=<regex>` retakes some. `docs/shots/lib.mjs` drives the
  pedal's screen on the emulator and the editor in headless Chrome. Retake them after a change that
  shows.

### Flashing and updates

- **The image.** A pedal is flashed with `csource/build/icaptain.uf2`, made by `tools/mkimage.py`.
  It holds boot2 and the bootloader (`src/icap_boot.nim`), the app linked for slot A
  (`csource/build/icaptain_a.bin`), and a slot record saying A runs and B is not placed
  (`SYSEX-DFU.md`, `dfu/layout.nim`).
- **Beside it** come slot B's image, `icaptain_b.bin`, linked at 0x010000 plus the slot size, and
  the updater's, `icap_updater.bin` (`src/icap_updater.nim`). The editor sends them. They are never
  flashed by hand.
- **The slot size** is one build setting, `ICAP_SLOT_KB`, at 576 KB.
  `ICAP_SLOT_KB=704 ICAP_BUILD_DIR=csource/build-704 ./build_pico.sh` builds the bigger slots the
  tests grow to. A pedal on 640 KB slots shrinks to 576 KB over USB, and its rigs' floor is lowered
  once the new firmware is confirmed (SYSEX-DFU.md, "Shrinking the slots").
- **By hand.** Flash by hand the first time, and whenever the editor can't. The editor can't when
  the pedal doesn't answer, was flashed before the bootloader, or runs a bootloader before version
  2 and the slots change.
  - Do a 1200-baud touch on the pedal's serial port. `ls /dev/cu.usbmodem*` finds it, for example
    `usbmodem24301`, and the number follows the USB socket.
  - Then run `picotool load -x csource/build/icaptain.uf2`, or use BOOTSEL and copy the uf2 onto
    RPI-RP2.
  - This starts over in slot A, and keeps the rig, settings, saved rigs and kept state.
- **From the editor.** After that, the editor updates the pedal to the firmware it carries: the
  same uf2 and the images beside it, split into `sim/web/assets/`. Connect offers the update when
  the pedal's build id differs (`PEDAL-CONNECT.md`). When the slots change size, the update moves
  the saved rigs and goes through the updater.
- **Testing updates.** `node sim/dfu_selftest.mjs` runs updates end to end on the emulator with
  `flashWrites`. That turns on nemu's flash erase and program and its watchdog restart. It is off by
  default so that the benches match stock rp2040js. The test covers these cases.
  - An update from the previous protocol's firmware, `build/old-firmware.uf2`, built by
    `sim/old_firmware.sh [rev]`.
  - The 704 KB build's slots grown from A and from B, with power cuts at each step.
  - A pedal on the first flash layout, `build/first-layout.uf2`, built by
    `sim/old_firmware.sh d64af7e first-layout`.
  - The slots shrunk from 640 KB, from A and from B, with power cuts. This uses
    `build/slots-640.uf2`, built by `sim/old_firmware.sh 7bd4f49 slots-640`.
  - Each old build comes with its commit's upload and example rigs, `build/<name>-bridge.js` and
    `-examples/`. So the rigs saved on it are in its config's layout.
  - `--only=update,cuts,...` runs some cases, and `--bench` times them raw and deflated.
- The host engine and stock rp2040js can't update.
- `build/icapn-upload icap info` asks a real pedal what it runs. The port is a MIDI name, not a
  `/dev` path.

### The Apple app

- **The iPhone, iPad and Mac app** (`apple/README.md`) runs the editor in WKWebViews, with a UIKit
  toolbar and panel. The Mac gets it through Mac Catalyst. CoreMIDI is given to the page as Web
  MIDI.
  - `cd apple && xcodegen` makes the project, which is not in git. The app's build copies in the
    editor and the simulator's files, firmware included (`apple/copy_site.sh`). It first rebuilds
    whichever of the firmware, the simulator's files and the editor is older than its sources, so an
    app build always carries the current firmware. `ICAP_SKIP_SITE_BUILD=1` skips that.
  - The page's half is `web/editor/app/native.js`, and `native_state` and `icap_app_do` in
    `main/native_app.nim`. It draws the right side into the panel's own document.
    `node sim/editor_app_selftest.mjs` (Chrome) checks it.
  - Rigs in the app and the plugin are files in iCloud Drive, never the page's storage
    (`apple/README.md`, "Rigs"). The code is `RigFolder.swift`, tested by `apple/tests/run.sh`.
- **Two plugins** come with it.
  - "iCap'n Tuner" is `apple/TunerKit`.
  - "iCap'n" (`apple/PLUGIN.md`) is the firmware, native, as a MIDI plugin, with the editor in its
    window. That editor edits only the plugin's engine, as This device. A pedal is edited in the
    app.
  - `apple/build_engine.sh` builds the iCap'n plugin's engine: the host engine's code as C for
    Apple's platforms, an xcframework in `apple/EngineKit`. Then run
    `cd apple/EngineKit && swift test`.
  - `node sim/editor_plugin_selftest.mjs` (Chrome) checks the plugin's page half.

### ESP32-S3

- `ESP32-S3.md` covers the DIY boards `s3_devkitc` and `s3_supermini`. They are headless, with BLE
  MIDI as the wireless port.
- Build with `./build_esp32.sh`, which uses ESP-IDF 5.5 in `~/esp/esp-idf-v5.5`. `ICAP_BOARD=`
  picks the board. Extra arguments go to `idf.py`, for example `-p PORT flash monitor`.
- `ICAP_QEMU=1 ./build_esp32.sh && node sim/esp32_qemu_selftest.mjs` runs the real binary on
  Espressif's QEMU. `node sim/host/s3_boards_selftest.mjs` runs the boards on the host engine.

### The USB role

- USB connects to a computer, as a USB device, which is the default. Or it connects to gear, with
  the pedal the USB host of a MIDI device (`USB-HOST.md`, `csource/icap_midi_host.c`).
- The role is chosen at power-on, by a pedal setting or by holding footswitch 1 (computer) or 6
  (gear) while powering on. A footswitch's choice is kept.
- In gear mode no editor reaches the pedal.
- `node sim/usb_role_selftest.mjs` checks the role from power-on to power-on on the emulator. The
  emulator has no USB, so there the pedal is not a device.

## Editor and pedal wording

- **Standard names first.** Call a thing by the standard name guitarists and MIDI users already
  know, such as Momentary, Latching, Radio group, Program Change, Expression, Tap tempo. Do this
  even where a plainer phrase seems friendlier. The friendly description goes in the option's ⓘ
  text. Make up a name only when no standard one exists.
- **Show only what applies.** An option that depends on something the rig hasn't got, such as
  groups, pages or pads, stays hidden until the rig has one. With no groups, "+ Group" is all there
  is of them.
- **A choice never writes or moves steps the owner can see.** If a setting needs steps, store the
  setting. Let the lowering, or steps that are never shown, do the work.

## Writing for users

Everything a user reads (the editor's ⓘ texts, hints, messages, labels; the pedal's screen; the docs)
is plain, complete English. This is a different register from a code comment: write it as a careful
manual would, not as shorthand.

- **Full sentences**, each with a subject and a verb. No "Held, it edits these knobs", no "Lit ."
- **Name things.** "This switch", "Switch 3", "the fader", not a chain of "it", "its", "that one's".
  Use "you" for the person playing.
- **One idea per sentence.** No colon chains ("Follows: something else's, picked on the left: …"),
  no semicolons joining two thoughts, and nothing essential in parentheses.
- **Plain words over coined ones.** "Its LED matches", not "lit as it is"; "moves to the next
  state", not "a press moves it to the next".
- **Options:** each on its own paragraph, a blank line between (`\n\n`), the option's name in
  bold (`**None:**`, the ⓘ bubble renders it), then a sentence or two.
- **Short.** About three sentences, or one or two per option. Leave out edge cases a user finds
  by using it; put detail where it applies (the hint shown when that choice is made).
- Check it: `tests/test_style.nim` flags ⓘ texts and hints that run long or use the patterns above.

Before and after:

> Mirrored, it's the same as the other: pressing it presses that one, lit as it is, and it has
> nothing of its own. Not mirrored, its states follow that one's, each with its own color and steps.

> **On:** This switch is a copy of Switch 3. Pressing it is the same as pressing Switch 3, and its
> LED matches. It has no steps of its own.
>
> **Off:** This switch follows Switch 3's state, but has its own colors and steps.

> While the controller isn't answering, the pedal sends its pads' colors again this often, so they
> come back after it's unplugged or restarted. 0: never.

> How often the pedal resends the pad colors while the controller isn't answering, so the colors
> come back after it's unplugged or restarted. Set it to 0 to turn this off.

> Pressed, it goes to On; let go, back to Off: it's there only while held, every press. (Hold:
> Momentary is the other kind: a tap latches, a hold goes back when let go.)

> The switch is On only while you hold it down, and goes back to Off when you let go.
>
> For a switch that stays on after a tap but springs back after a hold, use Momentary under Hold
> instead.

## Design notes (moved from the old README)

- `SPEC.md` is the original design spec and `ui-prototype.html` the original interactive UI spec.
  Both predate much of the implementation. They are useful for intent, but check the code before
  trusting a detail. Don't cite `SPEC §n` in human-facing docs.
- **Palette.** The palette has colors only, hues at full brightness, numbered 1..126 as shown. 0 is
  "none", and there's no black entry. Brightness is set where a color is used. A switch shows its
  color at 100% when on. When off, it shows it at the rig's Off brightness, 10% by default, unless
  the switch says otherwise (`Shade`, `models/palette.nim`). The UI prototype used a 0-based array
  displaying `i+1`.
- **Dim colors.** Low brightnesses are floored so they stay visibly colored, on the LEDs and the
  screen. Brightness 0 is the exception, because it is a deliberate "LED off".
- **Board pins.** In a board descriptor, `-1` is `TBD_PIN`, not yet probed and treated as unwired.
  `-2` is `NO_PIN`, a feature that is absent. The HAL does nothing for either.
  `config_io.load_board_override` parses a `board.json`, but nothing on the device loads one yet.
  That is part of the home-built-controller work.
- **Config persistence.** The config, in its binary form (`config_io.nim`), lives in a reserved 16 KB flash sector at
  `0x1FC000`, with a header of `ICF1` magic, length and FNV-1a (`hal/pico/flash.nim`). `tick`
  saves automatically 2.5 s after a change. rp2040js doesn't emulate flash erase or program, so
  saves don't persist in the sim.
- **Known gaps and TODOs:**
  - **Pads** (`PADS.md`, `pad.nim`). The color messages follow Akai's published APC mini mk2
    protocol. How Loopy Pro and an MPK behave with the pedal is still to check on real ones
    (PADS.md and CONTROLLERS.md, "To check").
    - A controller's pads can be played as controls (`CONTROLLERS.md`, "Pads you play"). The
      pedal colors them, pings the controller and refreshes the lights.
    - `node sim/pad_controls_selftest.mjs` (both engines) covers presses, hold, double-tap, the
      Device Inquiry, the refresh, the controller answering and not, and the output looped back.
    - `node sim/editor_pads_selftest.mjs` (Chrome) covers the pads under the pedal, Play's
      presses, and "?" / "connected".
  - **An Arturia MiniLab 3 beside the pedal** (`CONTROLLERS.md`, `controllers.nim`). Every byte of
    the MiniLab's messages is in one table, from community reverse engineering, all unverified.
    - Its knobs, faders and encoder turn gear knobs as an expression pedal does (`dial`, `fader`,
      `encoder` controls).
    - Or they mirror another control of their shape (`same_as`; CONTROLLERS.md, "Mirroring"). Any
      pressed control can mirror another, and any turned one another, footswitches and jacks too.
    - The pedal pops the knob up on its screen. It colors the MiniLab's pads in RGB over SysEx,
      which Cubasis may not pass.
    - `node sim/minilab_selftest.mjs` uses a fake MiniLab, on both engines. It covers turns, both
      encodings, the fader's pickup, popups, the pedal's 2 s view per Status, colors, Arturia's
      reply, the output looped back, and the same as.
    - `node sim/editor_minilab_selftest.mjs` (Chrome) covers the MiniLab's cells under the pedal,
      Play's turns, the knobs it turns, mirroring, the gear's settings, and "?" / "connected".
  - In `hal/pico/radio.nim`, the LC12S config-frame write is a stub. The stock module setup works
    without it.
  - The USB VID/PID in `usb_descriptors.c` are placeholders (`0xcafe`/`0x4d4b`). Change the product ID whenever the USB ports change, because macOS and iOS keep a device's ports by its IDs. Never imitate
    another product's identity.
  - Gear mode (`USB-HOST.md`) works on a stock STD10 with the Pocket Master, over plain cables.
    The STD10 has no switch to power its USB-B port (`usb_vbus_en` is TBD). So gear that needs the
    host's 5 V needs it from outside.

## Git

- **No AI attribution in commits or PRs**: never add `Co-Authored-By: Claude …`
  (or any other AI/tool attribution trailer or footer) to commit messages or
  pull-request descriptions. The owner's standing preference; it overrides any
  default attribution guidance.
