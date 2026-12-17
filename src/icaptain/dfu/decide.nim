## Boot / rollback decision (M1, see SYSEX-DFU-M1-SPEC.md) — pure and the testable
## heart of the trampoline. The bootloader (Piece C) computes `a_ok`/`b_ok` by
## CRC-ing each slot against its stored len/crc, reads the trial count, then calls
## `decide_boot` and executes the returned action (append a revert record / bump
## the scratch) before the VTOR jump.

import ./layout

type
  BootAction* = enum
    BA_BOOT_SLOT  ## jump to `slot`
    BA_REVERT     ## jump to `slot` (the other, previous-good slot) and commit it
    BA_BOOTSEL    ## no good image anywhere -> drop to ROM bootloader (reset_usb_boot)

  BootDecision* = object
    action*: BootAction
    slot*: uint8          ## target slot for BA_BOOT_SLOT / BA_REVERT
    bump_trial*: bool     ## bootloader bumps the scratch before jumping
    write_revert*: bool   ## bootloader appends a record: active=slot, TRIAL cleared, seq+1

proc decide_boot*(active_slot: uint8, trial: bool, trial_count: uint32,
                  a_ok, b_ok: bool): BootDecision =
  let other = 1'u8 - active_slot
  let active_ok = if active_slot == 0'u8: a_ok else: b_ok
  let other_ok  = if active_slot == 0'u8: b_ok else: a_ok

  if active_ok:
    if not trial:
      # active good, not a trial -> boot it normally
      BootDecision(action: BA_BOOT_SLOT, slot: active_slot,
                   bump_trial: false, write_revert: false)
    elif trial_count < TRIAL_LIMIT:
      # active good, trial still within budget -> boot it, bump the count
      BootDecision(action: BA_BOOT_SLOT, slot: active_slot,
                   bump_trial: true, write_revert: false)
    elif other_ok:
      # trial exhausted and the other slot is good -> revert to it
      BootDecision(action: BA_REVERT, slot: other,
                   bump_trial: false, write_revert: true)
    else:
      # trial exhausted but no good fallback: keep trying, never strand to BOOTSEL
      BootDecision(action: BA_BOOT_SLOT, slot: active_slot,
                   bump_trial: true, write_revert: false)
  else:
    if other_ok:
      # active bad, the other slot is good -> revert to it
      BootDecision(action: BA_REVERT, slot: other,
                   bump_trial: false, write_revert: true)
    else:
      # neither slot is good -> last resort BOOTSEL (needs physical access)
      BootDecision(action: BA_BOOTSEL, slot: 0'u8,
                   bump_trial: false, write_revert: false)
