## Seam: flash-region erase/program/read. The backend is chosen at compile time,
## mirroring `hal/hal.nim`:
##
##   when defined(pico): include ./flash_region_pico   # Piece C owns this file
##   else:               include ./flash_region_sim     # Piece S (host)
##
## Both backends expose exactly `region_erase` / `region_program` / `region_read`.
## Host builds never take the pico branch, so `flash_region_pico.nim` not existing
## yet is fine — Piece C adds it (real flash over `hal/pico/flash.nim`, generalized from
## the fixed config offset to arbitrary (offset,len) with the dual-core lockout).

import ./layout
export layout

when defined(pico):
  include ./flash_region_pico   # Piece C owns this file (not present after Piece S)
else:
  include ./flash_region_sim
