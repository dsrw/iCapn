# Tuner sources and modellers that report their state (2026-12-18)

Research for TODO.md's "A tuner, and modellers that report their state". The pedal
has no audio in: a tuner screen draws what something sends it over MIDI.

## Overloud TH-U (the owner's main plugin): sends nothing

- The manuals (v1.0.4: https://overloud.com/sites/almateq/files/2019-06/TH-U%20User%20Manual_3.pdf;
  v1.4: https://r2.gear4music.com/media/82/828984/download_828984.pdf) give MIDI in only: program
  change for presets in the bank, MIDI Learn, scenes A–D. Nothing out, no tuner over MIDI.
- v2 (Feb 2025) only improved bank and program change in.
- Loopy Pro forum: "THU does not send any MIDI" (https://forum.loopypro.com/discussion/comment/1039168/);
  on iOS the AUv3 exposes no parameters (2026: https://forum.loopypro.com/discussion/comment/1468389/).
- Desktop only: TH-U reports parameter changes to the host as automation, which a host
  (Gig Performer, REAPER, Cantabile) can turn into MIDI out. Whether the tuner is one is
  unconfirmed.
- Not read: the v2 manual (https://www.bhphotovideo.com/lit_files/1323880.pdf, 403).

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

## Modellers with a two-way protocol

| device | tuner out | names out | block state out | how documented |
|---|---|---|---|---|
| **Fractal Axe-Fx III** (FM3, FM9: the same, another model byte) | **yes, pushed** with "Send Realtime Sysex": `F0 00 01 74 10 11 nn ss cc F7` (note 0–11, string 0–5, cents offset by 63), tempo on the downbeat; **DIN out only** | preset (0x0D), scene (0x0E) names, 32 chars | bypass (0x0A), channel (0x0B), scene (0x0C), every block (0x13), tempo (0x14), looper (0x0F) | **published**: https://www.fractalaudio.com/downloads/misc/Axe-Fx%20III%20MIDI%20for%203rd%20Party%20Devices.pdf (rev 1.4); https://github.com/fab672000/AxeFxControl |
| **Kemper Profiler / Player** | yes, undocumented: a beacon SysEx (0x7E) starts two-way mode; tuner note NRPN 7D:54, deviance 7C:0F (14-bit, 8192 in tune); CC 31 toggles the tuner (documented) | string parameter requests documented; the rig name's address from the community | NRPN / SysEx requests (documented) | MIDI Parameter Doc (OS 11; a copy: https://cdck-file-uploads-canada1.s3.dualstack.ca-central-1.amazonaws.com/flex030/uploads/morningstar/original/2X/8/85a1d36b29f40d92b55b590c76c9b5b1ee1847b1.pdf); two-way and tuner from PySwitch (https://github.com/Tunetown/PySwitch) |
| BOSS GT-1000 / CORE | no | patch name by RQ1 | by RQ1 | published: https://static.roland.com/assets/media/pdf/GT-1000_GT-1000CORE_MIDI_Imple_eng13_W.pdf |
| BOSS GX-100 | no | memory name by RQ1 | by RQ1 | published: https://static.roland.com/assets/media/pdf/GX-100_MIDI_Implementation.pdf |
| IK Tonex One / Pedal | over USB (reverse-engineered) | the 20 preset names, over USB | effect status, over USB | TonexOneController (https://github.com/Builty/TonexOneController, ESP32-S3 as USB host) |
| Quad Cortex, Nano Cortex, Headrush, Ampero II, Valeton GP-200, NUX, Mooer | no | no | no | only user-programmed messages out, or nothing |

## What to build first

1. **The tuner screen on Fractal's tuner message** (DIN): the one published tuner-out
   format, simple (note, string, cents), and Fractal's spec also gives names, bypass,
   scenes and tempo: the best first modeller profile.
2. **Note + pitch bend as a tuner source**, for pitch trackers and our own AUv3.
3. Then BOSS (names, block state by polling; no tuner) and Kemper (documented names; its
   tuner and two-way mode from community code).
4. Helix: program change and CC 69 out only: the pedal can show the preset and snapshot
   (with names the rig gives), no more without the reverse-engineered USB protocol.

To check with a logged-in browser: the TH-U v2 manual (above), the Fractal wiki's MIDI
and MIDI_SysEx pages (403; FM3/FM9/VP4/AM4 model ids, DIN-only push), Neural DSP's
incoming-MIDI page (https://support.neuraldsp.com/help/incoming-midi), Kemper's current
official MIDI doc (its downloads page needs JavaScript).
