# Tuner sources and modelers that report their state (2026-12-18)

Research for a tuner and modeler profiles (a TODO.md item, dropped 2026-12-29). The pedal
has no audio in: a tuner screen draws what something sends it over MIDI.

## Overloud TH-U (the owner's main plugin): sends nothing

- The manuals (v1.0.4: https://overloud.com/sites/almateq/files/2019-06/TH-U%20User%20Manual_3.pdf;
  v1.4: https://r2.gear4music.com/media/82/828984/download_828984.pdf) give MIDI in only: program
  change for presets in the bank, MIDI Learn, scenes A–D. Nothing out, no tuner over MIDI.
- v2 (Feb 2025) only improved bank and program change in.
- Loopy Pro forum: "THU does not send any MIDI" (https://forum.loopypro.com/discussion/comment/1039168/);
  on iOS the AUv3 exposes no parameters (2026: https://forum.loopypro.com/discussion/comment/1468389/).
- Desktop only: TH-U reports parameter changes to the host as automation, which a host
  (Gig Performer, REAPER, Cantabile) can turn into MIDI out. The tuner isn't one: the v2
  manual (read 2026-12-18, Overloud's copy:
  https://s3.us-east-1.amazonaws.com/Overloud/TH-U/THU+v2+User+Manual.pdf) automates the
  effect categories' main parameters plus 15 user-assigned slots, per preset, and its tuner
  has only a reference-pitch preference. Its MIDI chapter is input only (program and bank
  changes, input channel, global and per-preset bindings): nothing out.

## iOS: no tuner sends its reading over MIDI

- AUv3 tuners (4pockets Analyser & Tuner, Tuna, STPZTUNE, Chromatic Tuner, NA Tuner…)
  and standalone ones (Cleartune, BOSS Tuner, PolyTune, Peterson, TonalEnergy): no MIDI
  out documented. AUM and Loopy Pro have no tuner of their own (unconfirmed).
- Pitch to MIDI that exists: Jam Origin MIDI Guitar 2 (AUv3, notes + pitch bend, MIDI out
  an in-app purchase, last updated 2020), ThumbJam and Jam Synth (standalone, notes +
  pitch bend, CoreMIDI out), Drambo's community Pitch Tracker V3 (notes, no bend), miRack
  pitch→CV→MIDI (works in Loopy Pro via "MiRack FX" and Add MIDI, Feb 2025:
  https://forum.loopypro.com/discussion/comment/1388186/).
- Pitch bend is 14-bit: ±1 semitone gives ~0.012 cents a step, ±2 ~0.024; the range has
  to be agreed (RPN 0).
- **Cleanest route:** our own small AUv3 (in the `apple/` app) that tracks pitch and
  sends note + 14-bit bend (or a message of our own) to the pedal through AUM's or Loopy
  Pro's MIDI routing. The pedal would take note + bend (so ThumbJam, Jam Synth, MIDI Guitar
  work too) and Fractal's tuner message (below). Never another maker's SysEx ID for ours.

## Line 6

| | sends | names / state |
|---|---|---|
| Helix Floor / LT / Rack, HX Stomp | program change on preset change (can be off), CC 69 on snapshot change (when "Snapshot CC Send" is on), MIDI clock; CC 68 opens the tuner (in only) | no SysEx; HX Edit's USB protocol is proprietary, reverse-engineered by helix_usb (https://github.com/kempline/helix_usb) and OpenHX (https://github.com/allansomensi/openhx) |
| Helix Stadium / XL (fw 1.5) | "Send MIDI PC" (bank + PC, DIN / USB-C), "Send Snapshot CC" (CC 69 0–9), clock; CC 9 value 34 toggles the tuner (in) | no SysEx; the editor's Wi-Fi/TCP protocol (ZMTP) reverse-engineered in part (https://ilikekillnerds.com/2025/12/21/reverse-engineering-the-helix-stadium-xl-editor-protocol/) |
| Helix Native | nothing ("HxN can not send any MIDI": https://line6.com/support/topic/49009-helix-native-midi-out) | a host can map its parameters to MIDI out |
| Helix Stadium Native | nothing documented (MIDI Learn, CC 69 in: https://manuals.line6.com/helix-stadium-native/v1.5/midi-control) | — |

Manual pages: https://manuals.line6.com/en/helix-stadium/v1.5/midi (the "/live/" URLs 404),
https://helixhelp.netlify.app/tips-and-guides/universal/midi.

## Modelers with a two-way protocol

| device | tuner out | names out | block state out | how documented |
|---|---|---|---|---|
| **Fractal Axe-Fx III** (FM3, FM9: the same, model byte 0x11 / 0x12) | **yes, pushed** with "Send Realtime Sysex": `F0 00 01 74 10 11 nn ss cc F7` (note 0–11, string 0–5 with 0 the low E, cents offset by 63), tempo on the downbeat; **DIN out only** (the PDF says so: never over USB) | preset (0x0D), scene (0x0E) names, 32 chars | bypass (0x0A), channel (0x0B), scene (0x0C), every block (0x13), tempo (0x14), looper (0x0F) | **published**: https://www.fractalaudio.com/downloads/misc/Axe-Fx%20III%20MIDI%20for%203rd%20Party%20Devices.pdf (rev 1.4, still current: no later revision in Fractal's forum thread); https://github.com/fab672000/AxeFxControl |
| **Kemper Profiler / Player** | yes, undocumented: a beacon SysEx (0x7E) starts two-way mode; tuner note NRPN 7D:54, deviance 7C:0F (14-bit, 8192 in tune); CC 31 toggles the tuner (documented). The official doc 14.2 lists 0x7E only as reserved, page 7D only the looper and freezes, and no page 7C | string parameter requests documented, **the rig name too** (page 0, string 1: `F0 00 20 33 02 7F 43 00 00 01 F7`, answered with function 03) | NRPN / SysEx requests (documented) | MIDI Parameter Documentation 14.2 (2026-07-23, official: https://www.kemper-amps.com/download/696/MIDI-Parameter-Documentation-14.2); two-way and tuner from PySwitch (https://github.com/Tunetown/PySwitch) |
| BOSS GT-1000 / CORE | no | patch name by RQ1 | by RQ1 | published: https://static.roland.com/assets/media/pdf/GT-1000_GT-1000CORE_MIDI_Imple_eng13_W.pdf |
| BOSS GX-100 | no | memory name by RQ1 | by RQ1 | published: https://static.roland.com/assets/media/pdf/GX-100_MIDI_Implementation.pdf |
| IK Tonex One / Pedal | over USB (reverse-engineered) | the 20 preset names, over USB | effect status, over USB | TonexOneController (https://github.com/Builty/TonexOneController, ESP32-S3 as USB host) |
| Quad Cortex, Nano Cortex, Headrush, Ampero II, Valeton GP-200, NUX, Mooer | no | no | no | only user-programmed messages out, or nothing |

## What to build first

1. **The tuner screen on Fractal's tuner message** (DIN): the one published tuner-out
   format, simple (note, string, cents), and Fractal's spec also gives names, bypass,
   scenes and tempo: the best first modeler profile.
2. **Note + pitch bend as a tuner source**, for pitch trackers and our own AUv3.
3. Then BOSS (names, block state by polling; no tuner) and Kemper (documented names; its
   tuner and two-way mode from community code).
4. Helix: program change and CC 69 out only: the pedal can show the preset and snapshot
   (with names the rig gives), no more without the reverse-engineered USB protocol.

Checked with a logged-in browser (2026-12-18, `db/BROWSER-PASS-2026-12-18.md`):

- **Fractal**: model bytes (wiki, "MIDI SysEx") 0x10 Axe-Fx III, 0x11 FM3, 0x12 FM9, 0x14
  VP4, 0x15 AM4. The push is DIN only (the PDF itself, rev 1.4, still current). The VP4 and
  AM4 have no Send Realtime Sysex (their manuals, v1.06 and v1.0.2) and the third-party
  spec doesn't cover them (a Fractal staff post, 2025-04-07: a VP4 edition is still to
  come); the AM4 can send a CC on scene change (Send Scene Sync). Block state isn't pushed
  on the III: poll it (~10 Hz in the forum thread).
- **The tuner's note 0**: Fractal's PDF numbers notes 0–11 without naming 0. The wiki's
  "note 0 = A" is for the Axe-Fx II's own tuner message (function 0x0D), whose string 0 is
  the high E where the III's is the low E. So the pedal's `FRACTAL_A_PC = 9`
  (`src/icaptain/tuner.nim`, "its note 0 is A") is still unconfirmed for the III: check it
  on a unit, along with the string order if the screen shows one.
- **Kemper**: the official doc documents the rig name's address, so names are now fully
  official; the two-way mode and the tuner NRPNs are still community knowledge only.
- **Neural DSP**: the incoming-MIDI article is gone (404); the Quad Cortex manual (4.2.0)
  lists incoming CCs only, as before.
