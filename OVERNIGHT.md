# Overnight: rules on the pedal, SysEx uploads, web editor

Branch `v2/rules-runtime`, five commits on top of `main`. All four parts got
done; nothing was blocked. Everything was tested on the host and in the sim,
and the SysEx upload was also proven on the real Captain.

## What works now

1. **DSL gaps closed** (`52a8a68`). This covers match, timers (`after`/`cancel`),
   snapshots (`store`/`recall`), add/sub, the gesture rules and all 15 evals
   encoded. The reference engine passes 257/257 assertions, and the validator
   and grammar are updated.
2. **On-device engine** (`5384619`, `aba1731`).
   - A host compiler (`rules/compiler`) turns a tree into a compact program:
     16-bit words, tables, forward-jump-only bytecode and a string table. The
     demo pedal is 2.3 KB.
   - The runtime (`rules/runtime`) reads the program in place from flash, and
     `verify()` checks every index and jump first.
   - `tests/test_rules.nim` runs all 15 evals through the runtime and the
     reference engine side by side. Every MIDI message, LED (colour, label,
     blink) and state must match, and they do. A mutation check (breaking
     `toggle`) fails 9 evals.
   - Gestures (hold, double-tap with the press held back) and a `Player` tie
     it to the hardware. Core0 runs the program when one is stored; otherwise
     nothing changes. Core1's main screen shows the program's colours and
     labels.
   - Sim bench, demo pedal vs none:

     | measure | none | demo pedal |
     |---|---|---|
     | text | — | +2.4 KB |
     | heap peak | — | +4 KB |
     | idle pass | 17.0k instr | 18.6k (core0 busy 3.4% → 3.7%) |
     | switch → MIDI | 131 µs | 176 µs |

3. **SysEx protocol** (`00b8694`).
   - `SYSEX.md` is the spec: `F0 7D 49 43 cmd seq … F7`, HELLO/INFO, then
     BEGIN/DATA/COMMIT with 8→7 packing, per-frame ACK/NAK with resume
     offsets, and a whole-item CRC. Nothing reaches flash before COMMIT
     validates.
   - Targets are a rules program (applies at once, in its own 16 KB region at
     0x1F8000) or a config blob (applies on REBOOT).
   - The HAL now assembles SysEx on USB and on the radio.
   - Host tests cover the codec, the receiver and full uploads into an
     `IoApp`.
   - **On the real pedal:** `build/icapn-upload "icap'n" rules build/demo.rules`
     uploaded 2326 bytes in 0.24 s. The program survived a REBOOT. A tiny
     echo program answered CC20=5 with CC21=6, which proves the runtime runs
     on silicon. I then cleared it.
4. **Web editor** (`26db006`).
   - `web/editor/` is the firmware's own compiler, runtime, gestures and
     player, compiled to JS. Its programs are byte-identical to the native
     compiler's.
   - It has a JSON editor with live compile errors and the 15 bundled
     examples. You can play a simulated 10-switch pedal (pointer or keys 1–0)
     with the encoder, the pedals and inbound MIDI, and watch the state and
     the MIDI sent.
   - Upload is over Web MIDI SysEx (Chrome/Edge).
   - Run `web/editor/build.sh`, then open `web/editor/index.html`. It's also
     published as a private artifact, "iCap'n rules editor".

## State of the pedal

It runs this branch's firmware (plain build, no demo) with **no rules program
stored**, so the switches behave from the config exactly as on `main`. The one
difference is that it now answers SysEx. To go back:
`git checkout main && ./build_pico.sh` and flash as usual.

## Known gaps and decisions for you

- **Manufacturer ID:** `0x7D` is the non-commercial ID. Shipping needs a real
  one (MMA), which is the same question as the USB VID/PID.
- **Persistence:** state `persist` and snapshot `persist` aren't kept across
  power cycles yet. The runtime holds them in RAM. They'd want a small flash
  record next to the config.
- **Labels on the main screen** are cut to 8 characters and still overflow
  the narrow cells ("Fender Champ"). It needs a smaller font or 4-char short
  labels in the DSL.
- **Not in the program format:** the `script` escape hatch is refused at
  compile time. Comparing two different enums is a compile error (the
  reference engine compares their text). Int states are limited to 16-bit.
- **Web MIDI inside the artifact** may be blocked by the viewer's sandbox.
  The repo copy, opened locally in Chrome, is the one to upload from.
- **Browser validation** is the compiler's own checks (refs, types, enum
  values). The Python schema validator isn't ported.
- **Config upload** is tested on the host only, not on the device.
- **Expression pedals:** a rules program gets the pedal position once at
  startup (it sends its CC), which the config engine doesn't. It's arguably
  right, but worth knowing.

## Commands

```
nim c -r --hints:off tests/test_all.nim      # host tests (incl. SysEx)
nim c -r --hints:off tests/test_rules.nim    # runtime vs reference engine, 15 evals
nim c -o:build/rulesc tools/rulesc.nim && build/rulesc tree.json out.bin
swiftc -O tools/icapn-upload.swift -o build/icapn-upload
build/icapn-upload "icap'n" [rules file | clear | config file | reboot]
NIM_EXTRA=-d:rules_demo ./build_pico.sh && node sim/bench.mjs   # sim with the demo
```
