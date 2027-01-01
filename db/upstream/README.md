# Drafts for OpenMIDI

Corrections and new devices for OpenMIDI (https://github.com/Morningstar-Engineering/openmidi),
drafted from the gear library crawl (`db/SOURCING.md`). **Nothing here has been submitted:** the
owner decides what goes upstream and when.

`data/brands/<brand>/<model>.yaml` is laid out as upstream's tree: a correction is upstream's file
(at the vendored commit, `db/openmidi/UPSTREAM`) with the fixes below and nothing else changed, so
`diff db/openmidi/data/brands/<brand>/<model>.yaml db/upstream/data/brands/<brand>/<model>.yaml`
shows exactly what would be sent. A new device is a file in the shape of upstream's recent ones
(`boss/rc5.yaml`) and needs `mapping-additions.json`'s lines in upstream's `data/mapping.json`
(each entry's models under the brand it names).

Our records over these devices (`db/gear/`) hold the same facts with a source per fact; MIDI-learn
schemes we propose (Loopy Pro, AUM, the Neural DSP plugins, BIAS FX 2, AmpliTube 5, the RC-500's and
RC-600's ASSIGN CCs) are ours, not facts about the devices, and aren't drafted for upstream.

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

## New devices (2026-12-31, second run)

| file | device | sources |
|---|---|---|
| `singular_sound/beatbuddy2.yaml` | Singular Sound BeatBuddy 2: the BeatBuddy's CCs plus drum folders (16), dynamic control (78 / 79), mute (123); songs by bank select and PC | Singular Sound's "Singular Sound MIDI Commands" sheet, tab "BeatBuddy 2" (read as CSV). CC 113's part values (1-32) are the BeatBuddy's: the BeatBuddy 2 tab names none |

## Corrections (2026-12-31, second run)

| file | fixes | source |
|---|---|---|
| `strymon/elcapistan.yaml` | the MIDI settings (channel, TRS in, thru, clock) and the program changes (were empty); CC 25 MIDI Clock Tempo Mult/Div added | El Capistan v2 User Manual Rev C, "MIDI Specifications" (pp. 32-33) |
| `strymon/flint.yaml` | the MIDI settings and program changes; CC 25 MIDI Clock Division added; "Temolo" spelled | Flint v2 User Manual Rev C (pp. 31-32) |
| `strymon/deco.yaml` | the MIDI settings and program changes; CC 25 MIDI Clock Tempo Mult/Div added; CC 11 is Voice (was Mode) | Deco v2 User Manual Rev D (pp. 33-34) |
| `strymon/bluesky.yaml` | the MIDI settings and program changes (the CCs were right) | blueSky v2 User Manual Rev C (pp. 25-26) |
| `strymon/volante.yaml` | CC 47 / 48 swapped back (SOS Repeats Level 47, SOS Loop Level 48); the on/off description moved from CC 28 (Head 4 Level) to CC 24 (Head 4 Playback); CC 49 SOS Record/Splice/Clear and 50 Exit SOS Looper added | Volante User Manual Rev E, "MIDI - Specifications" (pp. 18-19) |
| `strymon/iridium.yaml` | CC 9 Volume Pedal Pre/Post and CC 21 Amp Disable added | Iridium User Manual Rev D (p. 32) |
| `strymon/cloudburst.yaml` | CC 17 Ensemble Level Adjust added; "Esemble" spelled; the manual link to Rev D | cloudburst User Manual Rev D (p. 31) |
| `strymon/bigskymx.yaml` | the program changes (was empty); `url`. Not changed: CC 31 / 32 (reverb clock) and 101 (tap tempo) aren't in Rev B's chart, and Rev B misprints Shimmer Shift 2 as CC 72 / 73 where the file's 71-74 layout is the likely one: kept | BigSky MX User Manual Rev B (pp. 68-76) |
| `boss/md-500.yaml` | the MIDI settings and the program changes (bank select MSB 0-2, the PC MAP); the CCs were right | MD-500 Owner's Manual (eng01, p. 26), MIDI Implementation 1.00 |
| `boss/rv-500.yaml` | the same | RV-500 Owner's Manual (eng01, p. 24), MIDI Implementation (eng01) |
| `sourceaudio/nemesis.yaml` | the program changes (PC 0-127 = presets 1-128); CC 38's and 102's values (0-63 bypass, 64-127 engage; 38's max was 65); CC 53 Input Level added; "Decrerment" spelled; `url`. Not changed, for the owner: the file (from a chart newer than the one Source Audio links, with the Binson engines and Tap 2) has Preset Increment on 81 and "On/Off Status (MIDI Recall)" on 82; the linked chart has Preset Up on 82 and nothing on 81 | Nemesis MIDI Implementation (Source Audio's link, 2-19), Nemesis User's Guide v2 |
| `sourceaudio/ventris.yaml` | CC 38's low cut values (each was 0-127; 0-7 as CC 14's); the program changes | Ventris MIDI Parameter Details, Ventris manual (3-26-20) |

The corrections are from public PDFs: strymon.net/manuals, static.roland.com, the S3 links on Source Audio's product pages.

## Checked, nothing to send

- None this run beyond the above: every OpenMIDI device checked had something to fix or fill.
- The BeatBuddy 2: drafted in the second run (above).
- Electro-Harmonix 22500: has no MIDI (its manual never mentions it); not for OpenMIDI.
