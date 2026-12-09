# iCap'n — on-device (RP2040) build & flash recipe

This records the **proven** toolchain + flash workflow (validated 2026-12-07 by running a
Nim test firmware on the real MIDI Captain and restoring MAX). Host/sim build is unchanged
(`nimble test` / `nimble host`).

## Toolchain (already installed on this machine)

- **Arm GNU Toolchain 15.3.rel2** at `/Volumes/Data/scott/opt/arm-gnu-toolchain-15.3.rel2/`
  (Homebrew's `arm-none-eabi-gcc` lacks newlib/`nosys.specs`; this one has it. Brew's arm
  gcc/binutils are `brew unlink`ed to avoid shadowing.)
- **Pico SDK 2.1.1** at `/Volumes/Data/scott/src/github.com/raspberrypi/pico-sdk` (submodules init'd).
- **picostdlib 0.3.4** + `~/.nimble/bin/piconim` (Nim RP2040 bindings + build tool).
- **picotool 2.3.1** (`brew install picotool`).
- Env file: **`source /Volumes/Data/scott/opt/picoenv.sh`** before any device build
  (sets `PATH` to the Arm toolchain + `PICO_SDK_PATH`).

## Building a `.uf2`

piconim drives a CMake/Pico-SDK build. Project name, `src/<name>.nim`, and the CMake
target name **must all match**.

```sh
source /Volumes/Data/scott/opt/picoenv.sh
piconim init <name> --sdk:$PICO_SDK_PATH    # scaffolds <name>/ (csource + config.nims + src/<name>.nim)
# ... put your Nim in <name>/src/<name>.nim ...
cd <name>
piconim build <name>                         # -> csource/build/<name>.uf2
```

## Building iCap'n itself (the actual mechanism we use)

iCap'n is **dual-target**: the native host build (`nimble test` / `nimble host`)
must keep working, and `piconim build` runs `nim c -c` with **no extra defines**
(it relies on `config.nims`). So instead of `piconim build` we drive the device
build with **`icaptain/build_pico.sh`**, which replicates piconim's three steps
but adds `-d:pico` and the ARM cross switches:

```sh
source /Volumes/Data/scott/opt/picoenv.sh
cd /Volumes/Data/scott/src/blueboard/icaptain
./build_pico.sh                 # -> csource/build/icaptain.uf2
```

What it does:
1. `nim c -c -d:pico --cpu:arm --os:any --mm:orc -d:useMalloc -d:checkAbi
   -d:checks:off --threads:off --opt:size -d:release
   --nimcache:csource/build/nimcache ./src/icaptain.nim`
   (`-d:pico` also flips `config.nims` into its device branch; the switches are
   declared there too so a bare `nim c -c -d:pico` is self-consistent).
2. generates `csource/imports.cmake` — the Nim lib include path (for
   `nimbase.h`) + the explicit pico-sdk libraries to link (incl.
   `tinyusb_device`/`tinyusb_board`, which include-scanning does **not** find).
3. first run: `cmake` configure; then `make -C csource/build`.

The `csource/` scaffold (`CMakeLists.txt` = `project(icaptain)` /
`add_executable(icaptain …)`, plus `pico_sdk_import.cmake` copied from the SDK)
also carries the C glue that has no picostdlib wrapper:
`ws2812.pio` + `icap_ws2812.c` (NeoPixels via PIO), `tusb_config.h` +
`usb_descriptors.c` + `icap_usb.c` (composite **CDC + USB-MIDI** TinyUSB), and
`icap_radio.c` (LC12S UART). `csource/build/` and `csource/imports.cmake` are
git-ignored build artifacts.

LVGL is **not** built yet (`useLvgl` undefined) — P1 is the headless MIDI
milestone, so no LVGL C library is required.

## Stock `piconim` recipe (reference)

Gotchas found:
- `stdio_init_all` (and other `pico/stdlib.h` symbols) need an explicit include in the Nim
  module: `{.emit: "#include \"pico/stdlib.h\"".}`.
- First build compiles the whole SDK (~2-4 min); later builds are fast.
- macOS Tahoe does **not** auto-mount the `RPI-RP2` bootloader volume — don't wait for it;
  use picotool (below) which talks to the device directly.

## Flashing (no physical BOOTSEL button needed)

1. **Enter BOOTSEL from running CircuitPython** (e.g. stock MAX): over the CDC REPL
   (`/dev/cu.usbmodem*`, 115200) send Ctrl-C, then
   `import microcontroller; microcontroller.on_next_reset(microcontroller.RunMode.UF2); microcontroller.reset()`.
   (See `scratchpad/enter_bootloader.py`.)
2. **Flash:** `picotool load <name>.uf2 && picotool reboot`.
3. **Enter BOOTSEL from a running bare-metal app** (pico-sdk w/ stdio-usb): `picotool reboot -f -u`.
4. **Read serial:** open `/dev/cu.usbmodem*` at 115200 (see `scratchpad/read_serial.py`).

## Restoring stock MAX

Flash the CircuitPython image from the restore kit, then reboot:
```sh
picotool load /Volumes/Data/scott/src/blueboard/max-backup-*/RESTORE-circuitpython-7.3.1-*.uf2
picotool reboot
```
The CIRCUITPY filesystem (MAX's `code.py` etc.) survives a runtime reflash, so MAX runs again.

> ⚠️ **Known caveat:** booting *into* CircuitPython 7.3.1 re-triggers a macOS USB-enumeration
> lock (device stops enumerating until a **physical unplug/replug**). This is a CP-7.3.1 issue,
> not a brick — our own Nim firmware does not trigger it. Only the MAX-restore step needs the replug.
