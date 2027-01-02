# iCap'n on the ESP32-S3

The pedal firmware also builds for the ESP32-S3, for DIY pedals: footswitches on
GPIOs, WS2812 LEDs, no display (yet). The engine, the rig, the rules, the SysEx
protocol and the settings are the same Nim code as the Pico's; what's new is a HAL
(`src/icaptain/hal/hal_esp32.nim`) over a small C layer on ESP-IDF (`esp32/main/`).
The editor works with it as it is, over USB or wirelessly (BLE MIDI).

**Status:** it builds, boots and passes its tests in QEMU (the real Xtensa
binary) and on the host engine. **None of it has run on a real ESP32-S3 yet.**
"First test on hardware" below is the order to try it in.

## Boards

Two boards are in `src/icaptain/boards.nim`; one is compiled in
(`ICAP_BOARD`, below). Both use one image layout: no PSRAM, 4 MB of flash.

### ESP32-S3-DevKitC-1 (N16R8, or a clone): `s3_devkitc` (the default)

10 footswitches in two rows of five (like the STD10), one WS2812 per switch.

| What | GPIO | Notes |
|---|---|---|
| Footswitches 1..10 | 4, 5, 6, 7, 15, 16, 17, 18, 8, 9 | each to GND; internal pull-ups. In this order down the left header (J1), skipping 3 and 46 |
| WS2812 data | 21 | the chain in switch order: switch 1's LED first |
| Expression jacks 1, 2 | 1, 2 | ADC1; the wiper (ring) to the pin, the pot across 3.3 V and GND |
| Reserved: encoder A, B, push | 10, 11, 12 | not wired yet (`present: false`) |
| Reserved: display SPI | 39 SCK, 40 MOSI, 41 CS, 42 DC, 38 backlight | for the display, later |
| Free | 13, 14, 47 | |
| Kept off | 0, 3, 45, 46 (strapping), 19/20 (USB), 43/44 (console UART), 26..37 (flash and the octal PSRAM), 48 (on-board RGB LED) | |

Its two USB-C ports: **"UART"** (a USB-serial bridge to UART0: flashing and the
console) and **"USB"** (the chip's native USB, GPIO 19/20: the pedal's USB MIDI,
or gear mode).

### ESP32-S3 SuperMini: `s3_supermini`

6 footswitches in two rows of three, one WS2812 each.

| What | GPIO | Notes |
|---|---|---|
| Footswitches 1..6 | 4, 5, 6, 7, 8, 9 | each to GND; internal pull-ups |
| WS2812 data | 13 | the chain in switch order |
| Reserved: encoder A, B, push | 10, 11, 12 | not wired yet |
| Free | 1, 2 (ADC1: expression jacks, later) | |
| Kept off | 3 (strapping), 43/44 (TX/RX: the console UART), 0 (BOOT button), 48 (RGB LED) | |

It has one USB-C, the native USB: the pedal's USB MIDI. Its console is on the TX
pad (GPIO 43, 115200 baud): a 3.3 V USB-serial adapter shows it, but nothing
needs it.

### Wiring

- **Footswitches:** momentary, one side to the GPIO, the other to GND. Nothing else.
- **WS2812:** 5 V and GND from the board's 5V pin (USB power; budget about 20 mA
  per LED lit at the default brightness, 60 mA flat out), data from the GPIO to
  the first LED's DIN. WS2812s at 5 V want a data high of about 3.5 V; the
  ESP32's 3.3 V usually works on a short wire but not always. If the first LED
  flickers or shows the wrong color, put a 74AHCT125 (or SN74AHCT1G125) between
  the GPIO and DIN, powered at 5 V, or power the first LED through a diode
  (about 4.3 V) so 3.3 V is high enough for it. A 330 ohm resistor in series
  with the data line and a 470 uF capacitor across the strip's supply are the
  usual good practice.
- **Expression jacks (DevKitC):** TRS, tip to 3.3 V, sleeve to GND, ring
  (the wiper) to GPIO 1 or 2. Never 5 V on these pins.

## How it's built

- **The same Nim, a new HAL.** `nim c -c` compiles the firmware for the Xtensa
  (`--cpu:esp --os:any --mm:atomicArc -d:esp32`, `config.nims`), and ESP-IDF
  compiles and links Nim's C with the C layer. `hal/hal.nim` picks
  `hal_esp32.nim` under `-d:esp32`; `esp32/glue.nim` binds the C layer
  (`esp32/main/icap_esp.h`).
- **One task, both halves in turn.** The Pico runs the I/O on core0 and the UI
  on core1. Here a FreeRTOS task ("pedal", 32 KB stack, pinned to core 1) runs
  the I/O's tick and then the UI's pass, every 4 ms or sooner (a switch's edge,
  USB or BLE data wake it), as the Pico's one-core path does. With no display the
  UI pass is cheap. The cross-core mailbox's lock (`xcore.nim`) is a spinlock
  (`portMUX`), so the UI can move to its own task on core 0 later. Core 0 has
  the BLE stack and the USB host library's task.
- **USB (computer mode):** TinyUSB (Espressif's registry component
  `espressif/tinyusb` 0.21, device only, `esp32/main/tusb_config.h`), with the
  Pico's own descriptors (`csource/usb_descriptors.c`): the same "iCap'n MIDI
  Controller" MIDI port, its second one "iCap'n Controllers" (CONTROLLERS.md,
  "Where it goes": read and written as packets by cable, `usb_midi.nim`) and CDC
  serial, the serial number from the chip's MAC. On QEMU (its UART, no USB) it's
  one port: the controllers' traffic goes there with the rest.
- **USB host (gear mode, `USB-HOST.md`):** ESP-IDF's USB Host Library and a MIDI
  class client of our own (`esp32/main/icap_esp_gear.c`), a port of the Pico's
  `csource/icap_midi_host.c`: one class-compliant MIDI device, no hub. Chosen at
  power-on as on the Pico (the `usb_role` setting; footswitch 1 or 6 held).
- **BLE MIDI is the wireless port.** The pedal's "Wireless" setting (`radio_on`,
  on by default) and its MIDI port `PORT_AIR`, the LC12S radio's on the STD10,
  are BLE MIDI here (`RadioSpec.kind = RK_BLE_MIDI`): a NimBLE peripheral named
  "iCap'n MIDI" with the standard BLE MIDI service, one connection, Just Works
  bonding. The BLE MIDI packet format (timestamps, SysEx across packets) is in
  Nim (`src/icaptain/ble_midi.nim`, host-tested). The editor reaches the pedal
  over it exactly as over USB (SysEx, one DATA frame in flight, as over the
  radio). There's no "Wireless ID" for BLE: the editor doesn't show one for a
  board whose `radio_kind` is `"ble"`.
- **Storage:** NVS (namespace `icapn`): the config (`config`) and the rules
  program (`rules`) as blobs, each up to 16 KB as on the Pico. NVS checksums each
  and keeps the old one until the new one's written, so a power cut mid-save
  loses at most the change. BLE bonds are in NVS too.
- **Flash layout (`esp32/partitions.csv`, 4 MB):** NVS 128 KB, two 1.875 MB app
  slots (`ota_0`, `ota_1`: firmware updates), a core dump. The app is about
  760 KB, so a slot is 40% used.
- **The build id** is a hash of the generated C, the C layer, the sdkconfig
  defaults, the partition table and the board (`build_esp32.sh`), as
  `build_pico.sh`'s; INFO reports it.
- **The editor and another chip's firmware.** INFO's firmware flags have a new
  bit 3: "another chip's firmware" (`SYSEX.md`). The editor carries the RP2040
  image only; for a pedal that sets bit 3 it doesn't compare build ids or offer
  an update, and connects as usual (`PEDAL-CONNECT.md`). It also starts no
  screen mirror for a board with no display. The firmware calls itself "iCap'n
  ESP32-S3" in INFO.
- **Gear mode and the editor:** on the Pico no editor can reach the pedal in
  gear mode (its one USB port is the host). Here BLE still can.
- **Firmware updates over SysEx** (`SYSEX-DFU.md`'s protocol, target 6; 4
  before protocol 11) go into
  the OTA slot not running, through ESP-IDF's OTA (`esp32/main/icap_esp_ota.c`,
  `src/icaptain/dfu/receive_esp32.nim`, which has the same calls as the Pico's
  `receive.nim`, so `io_core` drives both alike). The image is the app alone
  (`icaptain_esp32.bin`), checked to be an ESP32-S3 app before anything's
  written (an RP2040 image is refused), its CRC checked against BEGIN's, then
  ESP-IDF's own check of the image in flash (checksum and SHA-256) at COMMIT.
  The pedal restarts into it **on trial**, as on the Pico: INFO says so, and it
  confirms itself once something talks to it or after 30 s
  (`esp_ota_mark_app_valid_cancel_rollback`). If it restarts first (a crash, or
  the task watchdog, which watches the pedal task while it's on trial), the
  bootloader goes back to the one it had (`CONFIG_BOOTLOADER_APP_ROLLBACK_ENABLE`).
  INFO says it can update and which slot it runs from. The editor doesn't send
  ESP32-S3 images yet (it carries the RP2040's only, and doesn't offer it to
  another chip's firmware), so for now this is driven by the QEMU test, or by
  `pedal.js`'s `update({image})` from a script.

Decisions I made along the way, for the record:

- One sdkconfig and partition table for both boards (no PSRAM, 4 MB, DIO). The
  DevKitC's 16 MB and 8 MB PSRAM go unused for now; nothing needs them yet.
- The board is compiled in (`-d:icap_board`), as the Pico's is; a runtime board
  descriptor (`board.json`) is still the home-built-controller work's.
- Console on UART0 only: the native USB belongs to the pedal (TinyUSB, or the
  host), so the chip's USB-Serial-JTAG is unavailable once the firmware runs.
- The unique id is the MAC (6 bytes) followed by "S3".
- No watchdog of our own (ESP-IDF's task watchdog watches the idle tasks, which
  run whenever the pedal task waits).

## Setting up the toolchain (macOS)

ESP-IDF 5.5 (this was built with v5.5.7), from Espressif's GitHub:

```sh
mkdir -p ~/esp && cd ~/esp
git clone -b v5.5.7 --recursive https://github.com/espressif/esp-idf.git esp-idf-v5.5
cd esp-idf-v5.5 && ./install.sh esp32s3             # the Xtensa toolchain into ~/.espressif
```

For the QEMU test, Espressif's QEMU and the libraries it needs:

```sh
brew install libgcrypt glib pixman sdl2 libslirp
cd ~/esp/esp-idf-v5.5 && . ./export.sh && python tools/idf_tools.py install qemu-xtensa
```

`build_esp32.sh` finds ESP-IDF at `$IDF_PATH`, else `~/esp/esp-idf-v5.5`, and
sources its `export.sh` itself. The first build fetches the TinyUSB component
from Espressif's component registry into `esp32/managed_components/`
(gitignored; `esp32/dependencies.lock` pins it).

## Building

```sh
./build_esp32.sh                                   # the DevKitC: esp32/build/s3_devkitc/
ICAP_BOARD=s3_supermini ./build_esp32.sh           # the SuperMini: esp32/build/s3_supermini/
ICAP_QEMU=1 ./build_esp32.sh                       # the QEMU test's image: esp32/build/qemu-s3_devkitc/
```

Watch for `>> built:`. The output is the app (`icaptain-<board>.bin`) and, as
ever with ESP-IDF, the bootloader and partition table beside it, with
`flash_args` saying where each goes. `NIM_EXTRA` passes extra Nim switches, as
`build_pico.sh`'s does.

## Flashing

Any arguments to `build_esp32.sh` go on to `idf.py` after the build, in that
board's build directory, so building, flashing and watching the console is one
command.

**DevKitC:** plug in its **UART** port (the bridge resets the chip into the ROM
loader by itself):

```sh
ls /dev/cu.*                                        # the bridge: cu.usbserial-*, cu.wchusbserial* or cu.usbmodem*
./build_esp32.sh -p /dev/cu.usbserial-XXXX flash monitor     # Ctrl-] leaves the monitor
```

**SuperMini:** its only USB is the native one, which the firmware takes over, so
put the chip in the ROM loader by hand: hold **BOOT**, press and release
**RESET**, let go of BOOT. A new port appears (the ROM's USB-Serial-JTAG):

```sh
ICAP_BOARD=s3_supermini ./build_esp32.sh -p /dev/cu.usbmodemXXXX flash
```

then press RESET (or unplug and plug in). Without ESP-IDF's environment,
esptool does the same from the build directory: `esptool.py --chip esp32s3 -p
PORT write_flash @flash_args`.

`./build_esp32.sh -p PORT erase-flash` (then flash again) starts over: the rig
and settings are in NVS, which a plain flash keeps.

## Connecting the editor

- **USB:** the pedal's native USB port to the computer (the DevKitC's "USB"
  port). It appears as "iCap'n MIDI Controller", as the STD10 does; the editor's
  Connect finds it.
- **Bluetooth (macOS):** Audio MIDI Setup, Window > Show MIDI Studio, the
  Bluetooth button: "iCap'n MIDI", Connect. It then appears to Web MIDI as a
  port named "iCap'n MIDI", which the editor's Connect finds. ("Wireless" must be
  on; it is by default.) Uploads are slower than over USB (one 1 KB frame at a
  time).
- The editor doesn't offer firmware updates for these boards yet (above):
  flash them with `build_esp32.sh` / esptool.

## Gear mode (USB host)

As `USB-HOST.md`: the setting "USB host mode", or footswitch 6 held at power-on
(footswitch 1 held: back to computer mode). In gear mode the native port is a USB
host and has to give the device 5 V:

- **DevKitC:** bridge the **USB-OTG** solder jumper (it joins the 5 V rail to the
  native port's VBUS) and power the board from its **UART** port (or 5V pin); the
  MIDI device goes in the **USB** port. With the jumper bridged, don't plug both
  ports into a computer at once.
- **SuperMini:** its one USB-C is the host; power the board from its 5V pin and
  feed that 5 V to the USB-C's VBUS too (it has no switch for it). An OTG adapter
  or cable for the device's plug.

The editor can still reach the pedal over Bluetooth in gear mode.

## Tests and simulation

None needs hardware.

- **Host tests** (`nim c -r --hints:off tests/test_all.nim`): `tests/test_esp32.nim`
  has the BLE MIDI packets (both ways, SysEx across packets, timestamps), the S3
  boards (no reserved pins, the SuperMini's on its header, headless, BLE, their
  JSON) and INFO's new flag.
- **The real binary on QEMU:** `ICAP_QEMU=1 ./build_esp32.sh`, then
  `node sim/esp32_qemu_selftest.mjs` (about 40 s). It boots the Xtensa image in
  Espressif's QEMU and connects the editor's own pedal code (`pedal.js`,
  `connect.nim`'s uploads) to it: INFO (another chip's firmware, taken as is),
  the board, a rig uploaded and read back, a press sent as INPUT coming back on
  the stream with its light and its MIDI, settings, and, after restarting QEMU
  on the same flash image, the rig and settings still there (NVS); then firmware
  updates as `pedal.js` sends them: an image for another chip refused, the app
  taken into the other slot, booted on trial and confirmed, a damaged one
  refused at COMMIT, and the new slot kept across a restart. QEMU has no
  USB, Bluetooth, RMT or ADC: in that image (`ICAP_QEMU`, `esp32/sdkconfig.qemu`)
  the "USB" MIDI goes over UART1 (921600 baud), which QEMU puts on a TCP socket, Bluetooth is
  left out, and the LEDs and jacks are stubs. Everything above the transport is
  the firmware's own code.
- **The host engine** runs the firmware's code with any board's descriptor:
  `?engine=host&board=s3_devkitc` (or `s3_supermini`) on the simulator page or
  the editor, and `node sim/host/s3_boards_selftest.mjs` (boots both, the board
  as the editor reads it, a press, settings kept across a restart).
- By hand: `qemu-system-xtensa -machine esp32s3 -nographic -drive
  file=esp32/build/qemu-s3_devkitc/flash-s3_devkitc.bin,if=mtd,format=raw
  -serial mon:stdio -serial tcp::5555,server,nowait` shows the boot log (Ctrl-A X
  quits); the pedal's SysEx is on port 5555. (QEMU writes to that file: copy it
  first to keep it clean.)

## What's done, and how it's checked

| | Done | Checked |
|---|---|---|
| Builds for both boards | yes | `./build_esp32.sh`, both boards |
| Boots, the engine and rig run | yes | QEMU (the real binary) |
| SysEx: INFO, board, upload, read back, settings, the stream, INPUT | yes | QEMU, over UART1 instead of USB |
| Config and rules kept in flash | yes (NVS) | QEMU, across a restart |
| Footswitches (GPIO, pull-ups, wake on an edge) | written | not on hardware (QEMU's pins float) |
| WS2812 (RMT) | written | not on hardware (no RMT in QEMU) |
| Expression jacks (ADC1) | written | not on hardware |
| USB MIDI device (TinyUSB) | written | not on hardware (no USB in QEMU) |
| BLE MIDI | written; the packet codec host-tested | not on hardware |
| Gear mode (USB host) | written | not on hardware |
| Editor connects (foreign firmware, no mirror, no Wireless ID for BLE) | yes | QEMU test, `test_connect_editor`, the editor selftests |
| Firmware updates over SysEx (OTA, trial, rollback) | yes, but the editor doesn't send ESP32-S3 images yet | QEMU: refused images, an update booted on trial and confirmed, kept across a restart |
| Saved rigs (Rig > Save rig, Load rig) | no: none kept (`rigs_slots` 0; INFO says so, and Rig has neither) | `test_all` (the Pico's) |
| The rig's state kept across a power cycle (FIRMWARE-CHANGES 73) | no: none kept (`live_len` 0), every boot starts the rig from its start values; its state is still sent at boot | `test_all` (the Pico's) |
| Display | no (pins reserved) | |

## First test on hardware

On a DevKitC with nothing wired, then one thing at a time:

1. `./build_esp32.sh -p /dev/cu.usbserial-XXXX flash monitor` on the **UART**
   port. The console should end with `iCap'n: iCap'n DIY ESP32-S3 DevKitC-1` and
   no panic or reset loop. (A crash leaves a core dump: `./build_esp32.sh -p
   PORT coredump-info`.)
2. The **USB** port to the Mac: "iCap'n MIDI Controller" in Audio MIDI Setup.
   `build/icapn-upload icap info` (from the main checkout) should say who it is.
   Then the editor's Connect: it should connect without offering an update, show
   10 switches, and upload a rig.
3. A footswitch: a wire from GPIO 4 to GND. With the editor connected, switch 1
   should light in the editor's drawing and its MIDI should show in the MIDI log.
4. WS2812s on GPIO 21: the first-run rig lights them. Wrong colors (red and
   green swapped) would mean the strip isn't GRB; flicker, the data level.
5. Bluetooth: pair "iCap'n MIDI" in Audio MIDI Setup and connect the editor
   over it (USB unplugged, the board powered from the UART port).
6. Gear mode: bridge USB-OTG, power from UART, a class-compliant MIDI device in
   the USB port, hold footswitch 6 while powering on; the console logs the
   device's name, and the pedal's MIDI should reach it.

What I'd expect to need fixing first, in order of likelihood: the USB device
enumerating (the PHY set-up in `icap_esp_usb.c`, which follows Espressif's
TinyUSB component); the WS2812 timing or color order; BLE MIDI with macOS
(connection parameters, MTU, pairing); gear mode with the USB host library.

## What's left

- **Firmware updates from the editor.** The pedal's side is done (above). The
  editor would carry an ESP32-S3 app image beside the RP2040's (one per board:
  the board is compiled in), pick by INFO's firmware name ("iCap'n ESP32-S3")
  and the board's name, and compare build ids for it as it does for the
  RP2040's. A 1200-baud touch on the CDC port into the ROM loader (as the
  Pico's) would make the SuperMini flashable by hand without its BOOT button.
  The rollback after a crash on trial is ESP-IDF's and wasn't exercised in
  QEMU (only a good image and refused ones).
- **The display.** The UI code and LVGL are the Pico's; LVGL builds for the
  ESP32 as it is. It needs an SPI ST7789 driver in the C layer on the reserved
  pins, `display.present` on, the `lvgl.nim` shim swapped for the real binding,
  and probably the UI pass in its own task on core 0 (the mailbox lock is ready
  for it) with the frame buffer in internal RAM (or PSRAM on the N16R8).
- **The encoder** (pins reserved, the driver written: `present: true` and a
  test).
- **A board descriptor at runtime** rather than compiled in (the
  home-built-controller work).
- PSRAM, the DevKitC's other 12 MB of flash: not needed yet.
