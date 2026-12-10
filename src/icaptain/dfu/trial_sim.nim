## In-memory trial-boot counter (included by `trial.nim` on host builds).
##
## Models the RP2040 watchdog SCRATCH register the real backend will use: the
## count survives a WARM reset (the module-level var persists across calls, as the
## scratch register persists across a warm reboot) and is cleared on power-loss
## (`sim_power_cycle`, as power-on-reset zeroes the scratch). A fresh value reads
## as 0.

var g_trial: uint32 = 0'u32

proc trial_count*(): uint32 =
  ## Current trial-boot count (0 if none / fresh).
  g_trial

proc trial_bump*() =
  ## Increment the count; persists across a warm reset.
  inc g_trial

proc trial_clear*() =
  ## Reset the count to 0 (app on healthy confirm; boot on a non-trial boot).
  g_trial = 0'u32

# --- test-only helpers -------------------------------------------------------

proc trial_sim_set*(v: uint32) =
  ## Force the count (test setup).
  g_trial = v

proc sim_power_cycle*() =
  ## Model a power-loss: the scratch register is zeroed (a warm reset would not).
  g_trial = 0'u32
