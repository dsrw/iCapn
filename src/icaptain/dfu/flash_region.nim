## Seam: flash erase/program/read for firmware updates (SYSEX-DFU.md). The
## backend is chosen at compile time, as `hal/hal.nim` does:
##
##   -d:pico   flash_region_pico: the real flash (the app and the bootloader)
##   else      flash_region_sim: an in-memory NOR model, for the host tests
##
## Both expose `region_erase` / `region_program` / `region_read`.

import ./layout
export layout

when defined(pico):
  include ./flash_region_pico
else:
  include ./flash_region_sim
