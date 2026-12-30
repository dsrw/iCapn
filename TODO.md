# TODO

Larger items still to do. Small gaps in finished work are listed in the docs
for that work (e.g. `OVERNIGHT.md`, `CLAUDE.md`).

## The tuner's own When it turns on / off (later)

The owner (2026-12-29) wants a switch that mutes everything and opens the tuner. Today
that's a switch's steps: Toggle the Pedal's Tuner, then If the tuner is up, Send MIDI to
mute, otherwise to unmute. But closing the tuner another way (an encoder click, the hold)
leaves the mute on. Give the Pedal's built-in Tuner its own When it turns on / When it
turns off steps, as a gear toggle has, so the mute follows the tuner however it opens or
closes: the editor's Pedal panel, the format (`dsl/SCHEMA-V1.md` §4, the built-in parts)
and the program (its change running the steps). Not yet: logged on the owner's word.

## Smaller slots

Done on the emulator (FIRMWARE-CHANGES 106, 107): the app is 534 KB of 576 KB slots, the
rigs from 0x130000 (194 sectors on 2 MB), and a pedal on 640 KB slots shrinks to them through
the editor's update, its floor lowered once the new firmware's confirmed. Left: the owner's
pedal updated so (from 640 KB, through the editor) and checked (INFO's floor 0x130000, Load
rig's capacity, every saved rig there). Smaller again before v1 if the app shrinks (a
512 KB slot needs another 22 KB off it): the same path, nothing new.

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

- **Calibration:** heel and toe learned on the pedal (Setup: rock it end to end),
  kept with the pedal, not the rig. Check what `Expression` calibration does today
  first: it may only need a friendlier way in.
- **Curves:** linear, log, exponential, reversed, per expression pedal (and per
  knob it drives), applied before the knob's range.
- **Sweeps:** a step that moves a knob from where it is to a value over a time
  (and back), so a switch can ramp a wah or a volume without a pedal; built on
  timers. With the tempo above: a sweep in beats.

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
