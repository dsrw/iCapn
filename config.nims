## Build configuration for iCap'n.
##
## Two targets share one codebase:
##
## * **host / sim** (default): compiles natively with the system C compiler. The
##   hardware-abstraction layer (`hal/`) selects its `_sim` backend and the LVGL
##   UI is compiled against a tiny no-op shim, so all the pure firmware logic
##   (config, palette, MIDI engine, de-chunk, navigation) builds and runs on a
##   laptop and under `nim test`. This is what CI and day-to-day development use.
##
## * **esp32** (`-d:esp32`): the ESP32-S3 firmware (ESP-IDF; ESP32-S3.md,
##   build_esp32.sh).
##
## * **pico** (`-d:pico`): the real RP2040 firmware. Requires picostdlib, the Pico
##   SDK 2.1.1 and the LVGL C library (see README). Those toolchains are wired up
##   through picostdlib's own build; this file only flips the feature switches so
##   the right `when defined(pico)` branches compile.

switch("define", "nimPreviewFloatRoundtrip")
switch("styleCheck", "off") # we deliberately mix snake_case with PascalCase stdlib types

when defined(pico):
  # On-device (RP2040). build_pico.sh passes -d:pico plus these same switches on
  # the command line; declaring them here too means a bare `nim c -c -d:pico`
  # is self-consistent. The pico-sdk / linker wiring lives in csource/ and is
  # driven by build_pico.sh (see PICO_BUILD.md).
  switch("define", "release")
  switch("cpu", "arm")
  switch("os", "any")
  # Dual-core: the display render loop runs on core1 and the real-time I/O loop
  # on core0, both touching the shared App/engine/config. atomicArc makes ARC
  # refcounts atomic so sharing ref-counted objects across cores is safe (ORC's
  # cycle collector isn't core-safe and its refcounts aren't atomic). A pico
  # mutex guards structural seq mutations vs the draw; -d:useMalloc routes allocs
  # to the pico-sdk malloc (its multicore mutex is enabled in CMakeLists).
  switch("mm", "atomicArc")
  switch("threads", "off")
  switch("define", "useMalloc")
  switch("define", "checkAbi")
  # Keep Nim's runtime checks (overflow/bounds) on the device, but make the
  # overflow checks cheap: Nim's stock config/nim.cfg forces
  # nimEmulateOverflowChecks on ANY arm target (an old-GCC workaround), which
  # turns every checked int `*` into soft-double i2d/dmul/dcmp calls — on the
  # FPU-less Cortex-M0+ that was ~half of all main-loop time. arm-none-eabi-gcc
  # 15's __builtin_smull_overflow is fine, so undo it. (NB: the old
  # `-d:checks:off` here never disabled anything — it only defined a symbol.)
  switch("undef", "nimEmulateOverflowChecks")
  switch("opt", "size")
  # P3: LVGL is on for the device build. lvgl.nim's importc surface binds the
  # vendored LVGL 8.3.11 (built by csource/CMakeLists.txt with vendor/lv_conf.h).
  # The ST7789 driver and LVGL registration are hal/pico/display.nim.
  switch("define", "useLvgl")
elif defined(esp32):
  # On-device (ESP32-S3, ESP-IDF). build_esp32.sh passes these too (see
  # ESP32-S3.md): Xtensa, no OS of Nim's own (FreeRTOS is ESP-IDF's), newlib's
  # malloc (thread-safe there), atomic refcounts (the pedal task and, with a
  # display, a UI task on the other core). Headless boards: no LVGL yet.
  switch("define", "release")
  switch("cpu", "esp")
  switch("os", "any")
  switch("mm", "atomicArc")
  switch("threads", "off")
  switch("define", "useMalloc")
  switch("define", "noSignalHandler")
  switch("noMain")
  switch("opt", "size")
else:
  # Host/sim build: keep it strict and fast to iterate on. orc (with its cycle
  # collector) is fine here — the host build is single-threaded.
  switch("mm", "orc")
  switch("define", "ssl:off")
