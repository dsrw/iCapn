# TODO

Larger items still to do. Small gaps in finished work are listed in the docs
for that work (e.g. `OVERNIGHT.md`, `CLAUDE.md`).

## Smaller slots

Done on the emulator (FIRMWARE-CHANGES 106, 107, 114, 115): the app is 505,900 B (494 KB) of 576 KB slots, the
rigs from 0x130000 (194 sectors on 2 MB), and a pedal on 640 KB slots shrinks to them through
the editor's update, its floor lowered once the new firmware's confirmed. Left: the owner's
pedal updated so (from 640 KB, through the editor) and checked (INFO's floor 0x130000, Load
rig's capacity, every saved rig there). Smaller again before v1 if wanted: the app fits a 512 KB
slot now with 18 KB to spare (114, 115), the same path, nothing new; the owner's call.

## Clock, tap tempo and a tempo blink

From the market survey (`MARKET-SURVEY-2026-12-18.md`, item 3): nearly every
mid- and high-end controller has these, and users ask for a clear blink.

- **Tap tempo:** a step (and a standard switch mode) that sets the rig's tempo
  from the time between presses, averaged over the last few taps, and sends it on:
  a CC or a message gear takes as a tap.
- **MIDI clock:** the pedal sends clock (24 per beat) at the rig's tempo, per
  port, and can follow clock it hears instead (priority settled: one master).
  Start / Stop with it.
- **The blink:** a switch (the tap switch, or any) flashes its color in time,
  as the RGB LEDs can do far better than other pedals' small screen dot.
- **Tempo-synced timers:** a timer's length in beats as well as ms, so steps,
  LFO-like sweeps and the looper can follow the tempo.
- Where the tempo lives: a Pedal number (a knob, BPM), so the editor, steps and
  conditions see it like any other.

## Expression pedals: calibration, curves and sweeps

From the market survey (item 5): calibration is a real pain point (pedals that
won't reach 0 or 127), curves and sweeps are asked for now and then.

- **Calibration:** done (2026-12-31, FIRMWARE-CHANGES 116): Calibrate in an expression
  pedal's settings on the pedal and in the editor's panel (CALIBRATE, SETTINGS 11..), on the
  ADC's 12-bit counts, kept with the pedal.
- **Curves:** done (2026-12-31, FIRMWARE-CHANGES 117): Linear / Logarithmic /
  Exponential per expression pedal, the rig's (`curve`), after the calibration and before
  the range (reversed is the range's heel and toe swapped). Per knob it drives: not done
  (one curve per pedal; ask if wanted).
- **Sweeps:** done (2026-12-31, FIRMWARE-CHANGES 118): the Sweep step (`sweep`: to a
  value over ms, and back), lowered to timers and the program's `lerp`. Still to do: with
  the tempo above, a sweep in beats.

## The gear library (restart)

Started 2026-12-09 in `db/` (`SCHEMA.md`, `SOURCING.md`: the crawl's brief and
priority list, one record: the Ampero's), against the v0.2 DSL's
bindings. The editor's own table is `web/editor/app/known_gear.nim` (Helix, TH-U,
Pocket Master, Akai pads), in today's gear. To restart:

1. Done (2026-12-18): the record is today's gear with its sources (`db/SCHEMA.md`),
   `db/gear/` holds the four Known gear devices, and Known gear reads the library
   (`tools/gear_library.nim` writes the editor's copy).
2. Done (2026-12-18): the Ampero's v0.1 record converted (`db/gear/ampero.json`).
3. The crawl, from `SOURCING.md`'s order (everything with any spec, every fact with
   its source and confidence), with the owner's logged-in Chrome for what needs a
   login (its §6 table).
