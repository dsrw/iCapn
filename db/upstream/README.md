# Drafts for OpenMIDI

Corrections and new devices for OpenMIDI (https://github.com/Morningstar-Engineering/openmidi),
drafted from the gear library crawl (`db/SOURCING.md`). **Nothing here has been submitted:** the
owner decides what goes upstream and when.

`data/brands/<brand>/<model>.yaml` is laid out as upstream's tree: a correction is upstream's file
(at the vendored commit, `db/openmidi/UPSTREAM`) with the fixes below and nothing else changed, so
`diff db/openmidi/data/brands/<brand>/<model>.yaml db/upstream/data/brands/<brand>/<model>.yaml`
shows exactly what would be sent. A new device is a file in the shape of upstream's recent ones
(`boss/rc5.yaml`) and needs `mapping-additions.json`'s lines in upstream's `data/mapping.json`
(under the brand named there).

Our records over these devices (`db/gear/`) hold the same facts with a source per fact; MIDI-learn
schemes we propose (Loopy Pro, AUM, the Neural DSP plugins, the RC-500's and RC-600's ASSIGN CCs)
are ours, not facts about the devices, and aren't drafted for upstream.

## New devices (2026-12-31)

| file | device | sources |
|---|---|---|
| `boss/rc500.yaml` | BOSS RC-500 Loop Station: memories by PC, no fixed CCs (ASSIGN 1-8 takes CC#1-31 / 64-95), the MIDI defaults | BOSS RC-500 Owner's Manual eng02 ("Controlling Devices via MIDI"), Parameter Guide eng01 (ASSIGN, MIDI) |
| `boss/rc600.yaml` | BOSS RC-600 Loop Station: memories by PC 0-98, no fixed CCs (ASSIGN 1-16), the MIDI defaults | BOSS RC-600 Owner's Manual eng05, Parameter Guide for Ver. 1.3 and later (eng04) |

Both are on static.roland.com (`RC-500_eng02_W.pdf`, `RC-500_Parameter_eng01_W.pdf`,
`RC-600_eng05_W.pdf`, `RC-600_Parameter_eng04_W.pdf`); BOSS's support pages put the same files
behind a license page.

## Corrections (2026-12-31)

| file | fixes | source |
|---|---|---|
| `strymon/bigsky.yaml` | CC 102's values (Bypass = 0, Engage = 127: without them it reads as a 0-127 knob); the duplicate CC 60 entry removed; "MIDI Patch Bank #" named #2; `url` to the manual. Not changed: CC 125 Phase Reset isn't in Rev D's chart (it is in the TimeLine's and Mobius's), kept for whoever added it to source | BigSky User Manual Rev D, "MIDI Specification" |
| `strymon/timeline.yaml` | `device_type` effect (was midi_controller); CC 102's values; CC 97 Infinite Repeats added (off 0, on 127); the looper CCs (85-90, 94-96) as triggers (the chart: any value); "Actions MIDI Patch Bank 2" renamed; `url` | TimeLine User Manual Rev H, "MIDI Specification" |
| `strymon/mobius.yaml` | CC 102's values; "Formant - Stereo Speed" is Stereo Spread; `url` | Mobius User Manual Rev F, "MIDI Specification" |
| `meris/enzo.yaml` | the program changes (was empty: PC 1-16 presets, PC 0 bypass); CC 15 tempo 0-120 (was 0-0); CC 30's 64-127 is square (the manual's receive column misprints "mono synth"); CC 14's values; `midi_clock` Yes (it syncs to MIDI beat clock); the manual link (v3's is gone; v5) | Enzo manual v5, "MIDI CC Table"; Meris MIDI I/O manual v1b |
| `chasebliss/moodmkii.yaml` | added what the MIDI manual has and the file lacked: clock divisions (CC 53, 54), factory reset (56), expression (100), MIDI reset (110), preset save (111), Synth Mode (57 octave, 58 output type, 59 exit, 80-84 ADSR and portamento). The rest checked and right (102 is the Micro-Looper's bypass, 103 the Wet channel's: the manual marks them with icons) | MOOD MKII MIDI Manual (Chase Bliss) |
| `electroharmonix/95000.yaml` | the program changes (was empty: PC 0-99 loops, 100-127 button presses and track mutes); channel, MIDI in, thru and clock; `url`. The CC table checked against the manual's (an image, p. 36): right | 95000 manual, "MIDI Controller and Program Messages" |
| `singular_sound/aeros_looper.yaml` | CC 11's description (was Track 4's fader's); CC 43 value 1 named Start (was Stop); CC 38 51-56 named Mute Track at EOM (was UnMute); CC 113 Next Part is value 127 (was 0-127); CC 80 / 81 tempo up / down by the value sent: 1-127 (was 26-26, which reads as a fixed value) | Singular Sound's "Singular Sound MIDI Commands" sheet (Google Sheets, linked from their forum: https://docs.google.com/spreadsheets/d/16cNt2v0RL5adPzcpQASpr0PcTM8iEyBzbF6eOaz3j1o), tab "Aeros MIDI commands"; their forum post "MIDI expansion release 1: official commands list (4.1.x)" |
| `singular_sound/beatbuddy.yaml` | CC 113's part values are 1-32 (was 1-127), with 125 Cancel, 126 Previous and 127 Next Part (4.1.3) added; CC 121 (BeatBuddy-only transition) and CC 122 (no-fill transition) added; the program changes (folder by CC 0 / 32, then the song) | the same sheet, tab "BeatBuddy MIDI Commands" |
| `boss/dd-500.yaml` | the program changes (was empty: bank select MSB 0-2 then PC, through the MIDI PC MAP), channel, MIDI in, thru, clock; CC 28 / 29 ("Channel A / B in Simul Mode") removed: in neither BOSS document (the manual's default CCs are A switch 82, B 83, TAP/CTL 84; the system MIDI settings have no per-channel CC), likely someone's own ASSIGN | DD-500 Owner's Manual (pp. 17-21), DD-500 MIDI Implementation Ver. 2.00 |

## Checked, nothing to send

- None this run beyond the above: every OpenMIDI device checked had something to fix or fill.
- The BeatBuddy 2 (that sheet's third tab: CC 16, 78, 79, 123 besides the BeatBuddy's) isn't in OpenMIDI; not drafted (we have no record for it yet).
- Electro-Harmonix 22500: has no MIDI (its manual never mentions it); not for OpenMIDI.
