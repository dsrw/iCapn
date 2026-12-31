## An expression jack's reading, as the rig sees it (FIRMWARE-CHANGES 114): the ADC's
## 12-bit counts (`read_adc`, 0..JACK_FULL) through the jack's calibration (the pedal's
## own: the heel and toe it was rocked between), then its curve (the rig's: FIRMWARE-CHANGES
## 115), to a position 0..127. Pure: core0 runs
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

const CURVE_WORDS*: array[ExpressionCurve, string] = ["linear", "logarithmic", "exponential"]
  ## A curve in the config's JSON and the rig (`curve`), and on the pedal's menus.

proc curve_word*(c: ExpressionCurve): string = CURVE_WORDS[c]

proc parse_curve*(s: string): ExpressionCurve =
  ## A curve's word (anything else: linear).
  for c, w in CURVE_WORDS:
    if w == s: return c
  CURVE_LINEAR

proc curved*(c: ExpressionCurve, fine: int): int =
  ## A calibrated reading (0..JACK_FULL, heel..toe) through a curve: logarithmic rises
  ## fast from the heel and levels off toward the toe (half way: three quarters),
  ## exponential the other way round (half way: a quarter). Integer math: squares
  ## of 12 bits fit in 32.
  let f = clamp(fine, 0, JACK_FULL)
  case c
  of CURVE_LINEAR: f
  of CURVE_EXPONENTIAL: (f * f + JACK_FULL div 2) div JACK_FULL
  of CURVE_LOGARITHMIC:
    let r = JACK_FULL - f
    JACK_FULL - (r * r + JACK_FULL div 2) div JACK_FULL

proc position_of*(e: Expression, raw: int): int =
  ## The jack's position, 0..127, as its control reads it: calibrated, then curved
  ## (a continuous pedal's, or the program's; a pedal used as a switch has none).
  var f = fine_of(e, raw)
  if e.advanced or e.mode == EXP_CONTINUOUS: f = curved(e.curve, f)
  (f * 127 + JACK_FULL div 2) div JACK_FULL
