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

Designed with the owner 2026-12-31. Done (FIRMWARE-CHANGES 119; UNIFIED-CONFIG.md, "Tempo";
ADVANCED-EDITOR.md): the format, the pedal, the simulator and the editor.

- **Where the tempo lives:** done (119): the rig's `tempo` (40..300 BPM, 120), the one
  playing the Pedal's built-in knob `tempo`, kept with the rig's state.
- **Tap tempo:** done (119): the `tap_tempo` step (the last 4 intervals; a 2 s gap starts
  over), beside a gear's own tap in the same press; the pedal's own Tap tempo switch mode.
- **MIDI clock:** done (119): Clock out per port (`clock_out`), 24 a beat from core0 (an
  alarm for each tick: within 0.35 ms of a perfect grid on the emulator); a clock heard
  has the tempo while it runs, the last stays; thru drops the clock on a port sending its
  own. Start / Stop / Continue from the Transport step only.
- **The blink:** done (119): a Tap tempo switch flashes with the beat (`"blink": false`
  to keep it steady), any light can (`"blink": "tempo"`).
- **The editor:** done (119): Settings' Tempo and MIDI clock out, the Tap tempo and Start /
  Stop / Continue steps, Blink with tempo, the Pedal's Tempo in BPM. Not done: the live tempo
  shown in the editor apart from the pedal's screen (a stream event: a SysEx change), if wanted.
- **Tempo-synced timers:** not done: a timer's length in beats as well as ms, so steps,
  LFO-like sweeps and the looper can follow the tempo.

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
