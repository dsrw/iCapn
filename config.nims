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
## * **pico** (`-d:pico`): the real RP2040 firmware. Requires picostdlib, the Pico
##   SDK 2.1.1 and the LVGL C library (see README). Those toolchains are wired up
##   through picostdlib's own build; this file only flips the feature switches so
##   the right `when defined(pico)` branches compile.

switch("mm", "orc")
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
  switch("threads", "off")
  switch("define", "useMalloc")
  switch("define", "checkAbi")
  switch("define", "checks:off")
  switch("opt", "size")
  # P3: LVGL is on for the device build. lvgl.nim's importc surface binds the
  # vendored LVGL 8.3.11 (built by csource/CMakeLists.txt with vendor/lv_conf.h).
  # The ST7789 flush is still a stub (icap_display.c) pending the screen SPI pins
  # (TBD-HW, SPEC §12a) — the display won't light until that one callback lands.
  switch("define", "useLvgl")
else:
  # Host/sim build: keep it strict and fast to iterate on.
  switch("define", "ssl:off")
