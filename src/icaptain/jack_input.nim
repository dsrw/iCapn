## An expression jack's reading, as the rig sees it (FIRMWARE-CHANGES 114): the ADC's
## 12-bit counts (`read_adc`, 0..JACK_FULL) through the jack's calibration (the pedal's
## own: the heel and toe it was rocked between) to a position 0..127. Pure: core0 runs
## it on every reading, core1's Calibrate screen and the tests on theirs.
##
## Calibrating on the ADC's counts, not the 0..127 position, keeps every step: a pedal
## that reads 10..115 of 127 stretched to 0..127 would skip one value in ten.

import ./models/controls

const
  MIN_CAL_SPAN* = JACK_FULL div 8
    ## A calibration's toe at least this far from its heel (an eighth of the ADC's
    ## range): less is a pedal not rocked, or noise, and isn't kept.

proc full_range*(e: Expression): bool =
  ## Not calibrated: heel and toe at the ADC's ends.
  e.cal_min == 0 and e.cal_max == JACK_FULL

proc valid_calibration*(lo, hi: int): bool =
  ## A heel and toe the pedal keeps (SETTINGS_WRITE, Save).
  lo >= 0 and hi <= JACK_FULL and hi - lo >= MIN_CAL_SPAN

proc reading_position*(raw: int): int =
  ## The ADC's counts as a 0..127 position, before calibration (the stream's: SYSEX.md).
  (clamp(raw, 0, JACK_FULL) * 127 + JACK_FULL div 2) div JACK_FULL

proc raw_of_position*(pos: int): int =
  ## A 0..127 position before calibration (an editor's INPUT, a controller's mirror)
  ## as the ADC's counts: `reading_position` gives it back.
  (clamp(pos, 0, 127) * JACK_FULL + 63) div 127

proc fine_of*(e: Expression, raw: int): int =
  ## The reading through the jack's calibration, 0..JACK_FULL (heel..toe).
  let (lo, hi) = (e.cal_min, e.cal_max)
  if not valid_calibration(lo, hi): return clamp(raw, 0, JACK_FULL)
  clamp(((raw - lo) * JACK_FULL + (hi - lo) div 2) div (hi - lo), 0, JACK_FULL)

proc position_of*(e: Expression, raw: int): int =
  ## The jack's position, 0..127, as its control reads it.
  (fine_of(e, raw) * 127 + JACK_FULL div 2) div JACK_FULL
