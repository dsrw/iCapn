## Seam: the trial-boot counter (watchdog-scratch abstraction). Backend chosen at
## compile time, mirroring `hal/hal.nim`:
##
##   when defined(pico): include ./trial_pico   # Piece C owns this file
##   else:               include ./trial_sim     # Piece S (host)
##
## Both backends expose exactly `trial_count` / `trial_bump` / `trial_clear`.
## Piece C's `trial_pico` tags one watchdog SCRATCH register with a magic so an
## uninitialised/power-on value reads as 0, survives a warm reset, and clears on a
## power-on reset. Host builds never take the pico branch.

when defined(pico):
  include ./trial_pico   # Piece C owns this file (not present after Piece S)
else:
  include ./trial_sim
