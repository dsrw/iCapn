# How real loopers are controlled over MIDI (survey, 2026-12-11)

Why this exists: the authoring spike's pattern menu had one `cycle` shape for
loopers, and every model failed the looper eval. Before changing the menu we
checked what real devices do. Sources are the manufacturers' manuals unless
marked; "unverified" means only third-party or forum sources were found.

## Summary

| device | how states are addressed | who keeps the state | press/release | state sent back? |
|---|---|---|---|---|
| Line 6 Helix / HX Stomp | one CC per function; the value half picks the state (CC60: 0–63 overdub, 64–127 record; CC61: 0–63 stop, 64–127 play; CC62 play once; CC63 undo) — Helix table from a third-party mirror, Stadium's own (different numbers) from Line 6 | controller | no | no |
| Strymon TimeLine | one CC per function, any value (87 record, 86 play, 85 stop, 89 undo, 90 redo…), or MIDI notes | controller | no | no |
| Chase Bliss Blooper | one CC per function, >0 = on (1 record, 2 play, 3 overdub, 4 stop…); **or** CC 11 whose value picks the action (1 record, 2 play, …) | controller | no | no (TRS MIDI in only) |
| Boss RC-500 / RC-600 | user-assigned CCs (1–31, 64–95) to targets such as REC/PLY, PLY/STP, STOP, CLEAR, UN/RED | pedal (REC/PLY steps itself) | no | clock, PC, start/stop only |
| EHX 45000 (95000 unverified) | "push button" CCs 102–114, value 127; also program changes | pedal | no; ≥300 ms between messages | no |
| Pigtronix Infinity 3 | loop footswitch CCs (24/25) step rec → play → dub → play; direct CCs for stop/undo/erase | pedal | yes: 127 = held, so send 0 after (or 1 = short press) | no |
| Neural DSP Quad Cortex | one CC per function; 64–127 *toggles* (53 rec/overdub, 54 play/stop, 56 undo) | pedal | value sent on release | no |
| Fractal Axe-Fx III / FM9 / FM3 | user-assigned CCs per function, or SysEx 0x0F | pedal ("Record 2nd press" setting) | no | only by polling SysEx (~10 Hz) |
| Kemper Profiler | CC 81/82 looper start/stop (1–127 on press, 0 on release); full looper via NRPN (forum-documented) | pedal | yes | no |
| HeadRush Looperboard | has external MIDI control; table not readable (403) | ? | ? | ? |

## What it means for iCap'n

- **All three message styles exist**: per-function CCs (most common), one CC whose
  value picks the action (Chase Bliss, partly Helix), and "press this button"
  messages where the pedal runs its own state machine (Boss, EHX, Pigtronix,
  Quad Cortex, Kemper, Fractal).
- **No device reports looper state over MIDI** (Fractal only by SysEx polling,
  which the DSL can't send). LED feedback means the controller models the
  looper's state; it can drift if someone presses the pedal's own buttons.
- **Some need press + release** (Kemper, Pigtronix) or **spacing** (EHX ≥300 ms).
- **This belongs in the device database**, like effect bindings: per looper, its
  messages, who keeps the state and the state sequence. The authoring model then
  only maps "this switch is record/play/overdub" onto the device's description.

Menu changes made from this (menu revision 2–3, `fm_patterns.py`): `cycle` steps
can carry their own CC; `state_machine` vs `cycle` is described by whether the
sequence wraps; `state_machine` and `send_on_press` take an optional release
value. A pedal that sequences itself is a `state_machine` with the same CC on
every transition (the controller mirrors the state for the LED).

## Sources

- Line 6 Helix Stadium MIDI: https://manuals.line6.com/en/helix-stadium/live/midi ; looper block: https://manuals.line6.com/en/helix-stadium/live/looper-block
- Helix / HX Stomp table (third-party mirror): https://helixhelp.netlify.app/tips-and-guides/universal/midi ; forum: https://line6.com/support/topic/54886-cc-control-of-looper-without-toggling-values/
- Strymon looper MIDI: https://strymon.net/?p=3791 ; manual: https://www.strymon.net/manuals/TimeLine_UserManual_REVF.pdf
- Chase Bliss Blooper MIDI manual: https://blooper.chasebliss.com/midi/docs/midi-manual.pdf
- Boss RC-600 parameter manual (manualslib): https://manualslib.com/manual/2340134/Boss-Rc-600.html?page=26 ; RC-500: https://www.manualslib.com/manual/2363651/Boss-Rc-500.html?page=9
- EHX 45000 manual: https://www.ehx.com/wp-content/uploads/2021/01/45000-manual.pdf ; 95000 forum: https://ehx.com/?p=86195
- Pigtronix Infinity 3 manual: https://www.pigtronix.com/uploads/pigtronix/2023/08/SPL3_Infinity_3_Manual.pdf
- Neural DSP Quad Cortex manual: https://neuraldsp.com/manual/quad-cortex ; forum: https://unity.neuraldsp.com/t/qc-looper-x-questions-hidden-midi-message-for-looper-ui/14530
- Fractal Axe-Fx III MIDI for 3rd-party devices: https://www.fractalaudio.com/downloads/misc/Axe-Fx%20III%20MIDI%20for%203rd%20Party%20Devices.pdf ; Blocks Guide: https://www.fractalaudio.com/downloads/manuals/fas-guides/Fractal-Audio-Blocks-Guide.pdf ; polling: https://forum.fractalaudio.com/goto/post?id=1689364
- Kemper Main Manual 14.2: https://www.kemper-amps.com/download/692/Main-Manual-14.2 ; NRPN (forum): https://forum.kemper-amps.com/forum/thread/66592-xsonic-airstep-and-kemper-profiler-player-iii-documenting-my-settings/
- HeadRush Looperboard FAQ: https://support.headrushfx.com/en/support/solutions/articles/69000801163-headrush-looperboard-frequently-asked-questions
