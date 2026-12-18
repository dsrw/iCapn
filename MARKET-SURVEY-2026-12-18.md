# MIDI foot controller market: software survey and comparison (as of 2026-12-18)

**How this was gathered.** I ran four parallel web sweeps: boutique controllers, modeller foot control, budget and DIY units, and what users value. I also read primary pages directly for Morningstar and RJM.

**What couldn't be checked:**
- Reddit refused our crawler, and The Gear Page was paywalled. User sentiment therefore comes from the Fractal, Kemper, Morningstar, Neural DSP, Loopy Pro, Singular Sound, Line 6 and Elektronauts forums, The Gear Forum, and reviews.
- Several official sites returned 403, 404 or 429: Pirate MIDI product pages, most of rjmmusic.com, singularsound.com and Disaster Area. Retailer pages and mirrored manuals were used instead.
- "(unconfirmed)" means a single secondary source or prior knowledge only. Prices are approximate US street prices.

**Some names in the brief don't match current products:**
- There is no Strymon "Conductor M5". Strymon makes the Conduit, a MIDI hub, and the MultiSwitch Plus, which is passive and not MIDI.
- I found no Elk-branded foot controller; Elk Audio OS is licensed to makers.
- EHX makes no general MIDI foot controller; its 22500/45000 remotes are looper-only.
- Disaster Area "smart" or "MIDI Baby" products weren't found.
- Chase Bliss MIDIBox, Empress Midibox and Meris MIDI I/O are converters or interfaces, not controllers.

## 1–2. Product survey

| Product (status) | Price | Hardware | Editor | Software highlights | Notable gaps |
|---|---|---|---|---|---|
| **Morningstar MC6 Pro / MC8 Pro (May 2025) / MC4 Pro (2025–26) / MC6 mkII** | $229–449 | 4/6/8 switches with per-switch screens (MC4 Pro has one large LCD). Pro models have Omniports (exp, aux switch or MIDI), relays, USB device and USB host ports. BLE on MC8 Pro and MC4 Pro. | Web (Chrome/PWA), desktop, iOS app | Largest message catalogue: PC/CC/Note/SysEx/MMC/song position/song select; clock and tap; PC/CC scroll counters; 4 clock-synced CC waveform engines; sequencer generator; engage preset; set toggle; bank jump; delay; preset rename; keystroke (HID); looper mode; channel remap. Conditional (Pro only): compares a scroll counter, toggle, exp, bank or last PC, then runs or skips message slots. Actions: press, release, long press, long-press release, double tap, release all, on first engage, long-press scroll. Fractal and Kemper tuner and Fractal name integration. MIDI Dictionary device CC library (via OpenMIDI). Thru matrix and message converter. Documented incoming CC/PC remote map, plus a SysEx API. Up to 8 profiles × 128 banks. | No setlists. LEDs don't follow gear state beyond the remote CC map. The editor is widely called complex. The tempo blink is a small dot on the screen. |
| **RJM Mastermind GT/10/16/22, PBC/6X, PBC/10** (active; a "GT+" refresh is rumoured, unconfirmed) | $1–2k | 10/16/22 switches with per-switch LCDs (GT), 4 exp inputs, phantom power | Mac/PC editor plus on-device editing; USB-stick backup | Songs and setlists (PBC/6X: 768 presets, 1,000 songs, 64 setlists). Up to 16 devices from a built-in device list. IA switches, 16 pages. Deepest two-way integration: Axe-Fx block state updates the IA LEDs, and it fetches preset names, tuner and tempo; Kemper integration too. | Expensive and bulky; no scripting; no Bluetooth. |
| **Pirate MIDI Bridge6 / Bridge4** (sold out), plus Aero, Scribble ($59, Nov 2025), CLiCK v2, Nexus hub | $59–400 | 6/4 switches with colour screens; 2 Flexiports with about 11–13 modes (exp, switch, TRS MIDI, tap or sync pulse out, LFO, Device Link) | Web editor plus on-device menus | Press, release, hold, hold-release, double press, with primary and secondary modes. Up to 176 messages per switch. Sequential and scrolling modes, "smart messages", HID keystrokes. Clock and tap. Device library of default commands. Public device API (GitHub). CLiCK v2 adds USB host, BLE and Wi-Fi RTP-MIDI. | Bridge stock is uncertain. Thru and merge details unconfirmed. |
| **Fractal FC-6 / FC-12 Mk II** | $550 / $750 | 6/12 switches with mini-displays and LED rings | Inside Axe-Edit / FM-Edit | Tap and hold function per switch; "Reveal Hold" shows every hold function; 8+ layouts and views. Per-preset overrides and "placeholders". Layout links across chained units. Rich LED rules (bright, dim, off). Setlist, song and song-section functions. Control switches with a MIDI payload. Native two-way integration. | Only drives Fractal units, plus a few external messages per scene. |
| **Line 6 Helix / HX Stomp XL**; **Helix Stadium XL / Floor** (2025–26) | $750–2,200 | Built in; Stadium has capacitive switches and a touchscreen, and Bluetooth/Wi-Fi | HX Edit; Stadium's editor connects over Wi-Fi | Command Center: CC, CC toggle, bank/PC, note, MMC, ext amp, CV; Instant commands on preset load (6, or 16 on Stadium); values recalled per snapshot. Stadium adds 6 footswitch modes and Showcase, a backing-track timeline whose flags fire MIDI and preset/snapshot changes. | Almost no hold or double-tap. Ext amp states don't re-sync. |
| **Neural DSP Quad Cortex** (CorOS 4.2), **QC mini** (2026), **Nano Cortex** | $570–1,800 | Built in | Cortex Control (desktop) and Cortex Cloud | Up to 12 messages per switch; 12 on preset load; Hybrid modes; hold time 500–1000 ms; clock in and out; 10 setlists; heel/toe calibration. Cortex Cloud preset sharing. | Users keep asking for scene and preset names to reach external controllers. |
| **Boss ES-5 / ES-8** | $500 / $1,000 | Loop switchers with MIDI | ES-8 Editor (desktop) | Patch MIDI: 8 slots × (PC + 2 CC), CTL/EXP assigns. | Old-school; no USB on the ES-8. |
| **Boss FS-1-WL / EV-1-WL** | $143–170 | 3 switches / expression pedal; BLE | Mobile and desktop apps | MIDI or HID keystroke mode. | Simple. |
| **Singular Sound MIDI Maestro** | $299 | 6 switches with screens, BLE, DIN | Mobile app (rated about 1.8/5) | BeatBuddy and Aeros modes with sync (song and part control, undo/redo). The app browses commands made by other users, a community library. | Can't pick specific Aeros songs; users find it closed. |
| **Disaster Area DMC.micro Gen4** | $170 | Small; USB device plus USB-A host (BLE through a dongle) | Web editor | Preset, device, looper, clock and utility modes; 99 presets; 4 devices; built-in clock generator. Larger DMC Gen3 units are older. | Small scope. |
| **Voodoo Lab Ground Control Pro** (discontinued) | — | 12 switches | On-device only | 8 devices on their own channels; integrates its audio switchers. | — |
| **Source Audio Reflex / Neuro Hub** | $99–249 | Expression controller / hub | App | Reflex: 6 LFO shapes for auto-sweeps, 3 expression/CV outputs, 128 presets. | — |
| **Hotone Ampero Control** and **Pulze Control EC-2** (2025) | $60–200 | 4 / 2 switches; BLE sends only | App | 16 messages per switch (32 with A/B); single, toggle, momentary and hold modes; templates. | Users report toggle quirks. |
| **Xsonic Airstep / Lite / GP Edition** | $100–200 | 5 switches; BT, USB, DIN, relays; the Lite links in wirelessly for 5 more | iOS and Mac app | 8 messages per switch; HID keys. "Smart control" profiles with state read back from Spark, THR-II, Katana-Air, Waza-Air and ToneX; looper function. | App rated 3.1/5; no conditions; no preset backup. |
| **M-Vave Chocolate / Plus**; **Sonicake Pocket Control** (2025) | $35–70 | 4 switches; BLE and battery (Sonicake adds USB host) | CubeSuite / SonicLink apps | PC, CC, advanced short/long, HID. | Long press fires on release. Updates factory-reset the unit. Settings get lost. |
| **Nektar Pacer** (probably discontinued) | ~$230 | 10 switches with RGB LEDs; 4 relays; 2 exp inputs | On-device (third-party web editors exist) | 6 steps per switch, sent together or in sequence; DAW integration with LED feedback. | Hard to program. |
| **SoftStep 3 / 12 Step 2** (now under the Muse Kinetics brand) | $320–500 | Pressure and XY-sensing keys | Desktop editor | "Modlines": each key's pressure, XY and velocity routed through curves to notes, CC or PC; OSC (one retailer says so). | Niche. |
| **Behringer FCB1010 + UnO2 / EurekaPROM** | $150–200 | 10 switches, 2 pedals | UnO2: text-based ControlCenter, or a web UI via an add-on module; EurekaPROM: on-device | Stomp modes; Axe-Fx II LED feedback (EurekaPROM). | EurekaPROM is discontinued. |
| **iRig BlueBoard, MeloAudio MIDI Commander, Looptimus, AirTurn** | $100–400 | — | Apps / on-device | Basic PC/CC. AirTurn is the HID page-turning standard: auto-repeat, 7 stored modes. | Old or basic. |
| **Others noted by users:** Luminite Graviton M2 (configured on its touchscreen, no PC editor; seen as the MC4 Pro's rival), Mortrix, Voes MX, Jamstik MFC1 (2025) | — | — | — | — | Not researched in depth. |
| **Paint Audio MIDI Captain, stock** | $79–180 (STD10 $159–169) | CircuitPython on an RP2040 | Text files on a USB drive; no official app | Super Mode: short-down, short-up, long and long-up triggers; up to 99 "keytimes" states per switch with LED colours; select and tap LED modes; up to 99 pages; HID; MIDI thru. | No clock. A long press also fires the press. No feedback beyond paging. Users call the text-file setup "a bugger to program". |
| **MIDI Captain community firmwares** | free / early access | — | PySwitch: browser emulator and configurator; MIDI Captain MAX: desktop GUI | **PySwitch** (v2.4.x): bidirectional Kemper (rig names, tuner, tempo), pagers, Python callbacks, exp transfer functions, routing. **MIDI Captain MAX** (v1.18 beta, Dec 2026): JSON config with a GUI editor, host-driven LEDs and display, separate short and long cycles. A private firmware syncs with the Fractal FM3. Talk of a stock "firmware 5.0" on forums is unconfirmed. | — |
| **DIY: PedalinoMini** (now partly closed-source), **OpenDeck**, **Chocotone** | — | ESP32 / RP2040 boards | Built-in web UI (PedalinoMini); WebMIDI configurator (OpenDeck) | PedalinoMini: 32 sequences, BLE / Wi-Fi / RTP-MIDI / OSC, HID, exp curves and calibration. OpenDeck: LEDs driven by incoming MIDI, 14-bit NRPN, OSC. | — |

**Sources, by product:**
- Morningstar:
  - Message types: https://help.morningstar.io/en/article/message-types-1du3iiv/
  - Action types: https://help.morningstar.io/en/article/action-types-6h5mav/
  - Editor guide: https://help.morningstar.io/en/article/editor-user-guide-81kpjn/
  - MC6 Pro manual (remote CC map, clock, USB host): https://help.morningstar.io/en/article/mc6-pro-user-manual-psevjy/
  - MC8 Pro page: https://www.morningstar.io/mc8-pro
  - Waveform generators: https://help.morningstar.io/en/article/cc-waveform-generators-1kwo3ep/
- RJM:
  - Product page: https://rjmmusic.com/pages/mastermind-gt-10-16-22
  - PBC/6X: https://rjmmusic.com/pages/mastermind-pbc-6x
  - GT manual 4.2: https://www.rjmmusic.com/download-content/MMGT/Mastermind%20GT%20Manual-4.2.pdf
  - Axe-Fx III setup: https://rjmmusic.freshdesk.com/support/solutions/articles/239569
- Pirate MIDI:
  - Bridge6 manual: https://manuals.online/pirate-midi/recording-equipment/bridge6/user-manual/1345a
  - Device API: https://github.com/Pirate-MIDI/device-api/wiki
  - CLiCK v2: https://www.deluxeguitars.com.au/products/pirate-midi-click-relay-switcher
- Fractal footswitch guide: https://www.fractalaudio.com/fas-ffg
- Line 6:
  - Command Center (Helix): https://helixhelp.netlify.app/tips-and-guides/helix/command-center
  - Command Center (Stadium): https://manuals.line6.com/en/helix-stadium/live/command-center
  - Stadium XL review: https://www.soundonsound.com/reviews/line-6-helix-stadium-xl
- Neural DSP:
  - Quad Cortex manual: https://neuraldsp.com/manual/quad-cortex
  - QC mini: https://neuraldsp.com/quad-cortex-mini
- Boss:
  - FS-1-WL: https://support.roland.com/hc/en-us/articles/10403652248603
  - ES-8: https://www.boss.info/us/products/es-8/
- MIDI Maestro: https://vintageking.com/products/singular-sound-midi-maestro
- Disaster Area: https://www.sweetwater.com/c513--Disaster_Area_Designs_Foot__and__Pedalboard_MIDI_Controllers
- Source Audio Reflex: https://sourceaudio.net/reflex-expression-controller.html
- Hotone Ampero Control: https://www.sweetwater.com/store/detail/AmperoCont
- Airstep:
  - App: https://apps.apple.com/us/app/airstep/id1487765085
  - Showdoc: https://www.showdoc.cc/XSONIC/5051059864462694
- M-Vave: https://forum.mod.audio/t/midi-chocolate-controller-with-the-mod-dwarf-an-introduction/7003
- Nektar Pacer: https://www.soundonsound.com/reviews/nektar-pacer
- FCB1010: https://www.fcb1010.eu/ and https://sites.google.com/a/eurekasound.com/www/eurekaprom
- AirTurn: https://www.sweetwater.com/store/detail/Duo500--airturn-duo-500-bluetooth-pedal-controller
- Paint Audio:
  - Product line: https://www.paintaudio.com/
  - Super Mode manual V1.2: https://cdn.shopify.com/s/files/1/0656/8312/8548/files/Super_Mode_V1.2.en.pdf
- PySwitch: https://github.com/Tunetown/PySwitch (a second report cited a github.com/danmigdev/PySwitch repo; possibly a fork)
- MIDI Captain MAX: https://github.com/MC-Music-Workshop/midi-captain-max
- PedalinoMini: https://github.com/alf45tar/PedalinoMini
- OpenDeck: https://github.com/shanteacontrols/OpenDeck
- Loopy Pro MIDI bindings: https://wiki.loopypro.com/Tech_Note:MIDI_Bindings

## 3. Comparison

**Is anything as flexible as ours?** Only Morningstar's Pro line comes close on breadth, and none matches our programming model.
- **Morningstar's logic:** it is message slots with per-slot action filters, plus scroll counters, toggles and a "Conditional" that skips slots based on one comparison. That is powerful but low-level; you program in MIDI messages.
- **Fractal:** has the best state model (LED rules, per-preset overrides), but only for its own units.
- **RJM:** has the best multi-device integration, but no general logic.
- **Scripting elsewhere:** PySwitch requires writing Python. PedalinoMini has sequences. Nothing commercial has a general event, condition and timer model.

**Where we are stronger:**
- **Live simulator and live sync:** a simulator running the real firmware in the browser, live edit sync, and a mirror of the pedal's screen. The nearest is PySwitch's browser emulator; Morningstar has a demo mode and an activity monitor. No one else mirrors the screen or simulates the actual firmware.
- **Gear-level model:** switches act on named gear states (toggles, option lists, knobs, actions) rather than raw messages. The closest are Airstep's "smart control" device profiles and RJM's device list, and both are fixed.
- **Events and logic:**
  - We have events for hearing a CC, another switch changing, held times, double tap, and tap vs hold, plus If / Else if on any state and timers.
  - Morningstar's Conditional is Pro-only, has five sources and skips message slots.
  - Most cheap units have press and long press only, and a long press often also fires the press (Super Mode, Airstep) or sends on release (M-Vave).
- **Groups/scenes with a "rig matches" light:** comparable only to Fractal's LED rules. Morningstar has toggle groups.
- **Switch states:** N states per switch, each with colours and steps, plus "back when let go". This is on a par with Super Mode keytimes and Pacer steps, and richer than Morningstar's two toggle positions plus scroll.
- **Distinctive features others lack:**
  - Holding a switch to edit knobs from the footswitches.
  - Akai-style pad emulation with host-set colours.
  - On-device menu editing alongside a visual editor. RJM and Pacer have on-device editing, but none of them have both.
  - USB host. Among peers, only the Morningstar Pro models, Pirate MIDI CLiCK, Disaster Area DMC.micro Gen4 and Sonicake Pocket Control have it, and none has pad emulation.
  - Firmware updates from the editor.
- **Platform and price:** a web plus native iOS/Mac editor on a $160 pedal. Morningstar's editor is web, desktop and iOS, at 2–3× the hardware price.

**Where others are stronger (honestly):**
1. **Modeller integration.** RJM (Axe-Fx block state, preset names, tuner), Fractal FC (native), PySwitch (Kemper), the Morningstar Fractal/Kemper tuner and names, and Airstep (Katana, Spark, ToneX) all have it. Our "state reported back by gear" is generic CC listening; we have no SysEx protocol drivers, name download or tuner display.
2. **Morningstar's message catalogue and utilities.** It has MMC, song position and song select, waveform and sequencer generators, delays between messages, keystroke HID, channel remap, a message converter, a thru matrix, a documented remote-control CC map plus SysEx API, and 8 profiles × 128 banks. It also has years of polish and a large user base.
3. **Setlists and songs.** RJM, Fractal, Quad Cortex and Helix Stadium's Showcase have them.
4. **Device libraries.** Morningstar's MIDI Dictionary, RJM's device list, Pirate's device library and Airstep's profiles all ship ready-made gear definitions.
5. **Clock and tempo.** Most of the field has clock generation, tap tempo and clock receive. Morningstar adds clock-synced LFOs, Pirate a tap/sync-pulse output, and Fractal a tap LED that flashes the tempo. None of these is in our feature list.
6. **Hardware (the STD10's limits, not our software):** one USB port, so host or device is chosen at power-on, where the MC Pro has both ports; no BLE; no relays, CV or TRS MIDI; one screen instead of per-switch scribble strips.
7. **Maturity and community:** documentation, forums and longevity.

## 4. Features others offer that we don't (or not obviously)

Ranked by user value × fit on a 10-switch pedal with a screen and LEDs. "Not obviously" means it isn't in your feature list; check the code before acting on it.

1. **Device integration profiles (two-way protocols).**
   - What it is: talking a modeller's own protocol to download preset and scene names, show block on/off state on the LEDs, show the tuner on screen, and follow tempo.
   - Who has it: RJM (Axe-Fx, Kemper), Fractal FC, PySwitch (Kemper), Morningstar (Fractal and Kemper tuner and names), Airstep (Katana, Spark, ToneX), MIDI Captain MAX (generic host-driven).
   - User value: the most-wanted feature, and the main reason people switch controllers. Users say "bidirectional MIDI communication… essential" and that showing block state on a Morningstar "drove me crazy"; Quad Cortex owners have requested names since 2023, again in Aug 2026.
     - https://forum.fractalaudio.com/threads/alternative-customizable-firmware-for-paintaudio-midi-captain-controllers.213891/page-2
     - https://forum.fractalaudio.com/threads/alternative-to-morningstar-mc6-8.187573/page-2
     - https://unity.neuraldsp.com/t/quadcortex-midi-integration/10823
   - Fit: excellent. It is pure software, the screen suits names and tuner, and it slots into the gear model as "gear kinds" with SysEx drivers. Kemper Player and Quad Cortex mini users also need USB host.
2. **Gear library.**
   - What it is: ready-made gear definitions (named CCs, option lists, toggles) for popular pedals, modellers and apps, ideally community-contributed.
   - Who has it: Morningstar MIDI Dictionary / OpenMIDI, RJM device list, Pirate device library, Airstep profiles, Hotone templates, MIDI Maestro's shared commands.
   - User value: moderate direct evidence, but it lowers the "steep learning curve" that is the top complaint everywhere.
   - Fit: excellent, since our gear model is exactly the unit to share. OpenMIDI-style data could seed it.
3. **Tap tempo and MIDI clock, with a tempo blink** (not obviously ours).
   - What it is: generating clock (per output), tap tempo, following incoming clock, and LED or screen blink in time; tempo-synced timers.
   - Who has it: nearly all mid and high-end units, plus Super Mode's tap LED.
   - User value: high. A Morningstar request for a bigger blink has run since 2023 (https://forum.morningstar.io/t/mc6-feature-request-tap-tempo-blink/5369 ); an ex-RJM user missed the blink; clock-priority clashes with Helix are a common thread.
   - Fit: excellent. RGB LEDs make a far better blink than a screen dot.
4. **Setlists and songs.**
   - What it is: an ordered list of rigs or pages with song names, next/previous song switches, and song sections.
   - Who has it: RJM (64 setlists), Fractal, Quad Cortex, Helix Stadium.
   - User value: moderate, concentrated among working and cover bands; Aeros users complain they "can't select specific songs" from the MIDI Maestro.
   - Fit: good. The 18 saved rig slots, or pages, could carry an order and names.
5. **Expression features** (not obviously ours).
   - What it is: heel/toe calibration, curves (log, reverse), auto-sweeps or ramps on a switch press, clock-synced LFO waveforms.
   - Who has it: Morningstar (calibration plus waveform engines), Source Audio Reflex (LFOs), PedalinoMini (curves, auto-calibration), PySwitch (transfer functions), Quad Cortex (calibration).
   - User value: calibration is a real pain point (pedals that "won't reach 0"); curves and sweeps are requested occasionally.
   - Fit: excellent. Sweeps fit as "set a knob over time" with our timers.
6. **Messages on load or entry** (not obviously ours).
   - What it is: messages sent when a rig loads or a page is entered or left, or on "first engage".
   - Who has it: Helix Instant commands, Quad Cortex's 12 on preset load, Morningstar bank entry/exit and On First Engage.
   - User value: everyday, but rarely discussed as a feature.
   - Fit: trivial if events can attach to rig or page.
7. **HID keyboard mode for page turning and DAW keys.**
   - Who has it: Morningstar Keystroke, Pirate, Super Mode, MIDI Captain MAX, Airstep, Boss FS-1-WL, AirTurn.
   - User value: niche but real (BandHelper, forScore and OnSong page turns).
   - Fit: good, since USB HID is software on the RP2040. Not available in gear mode.
8. **MIDI routing tools.**
   - What it is: a thru matrix per port, a message converter or remapper (type and channel), filtering, merge, per-port clock enable.
   - Who has it: Morningstar; Pirate (unconfirmed); PySwitch (merge).
   - User value: low in forums, mostly "turn thru on".
   - Fit: fine as software.
9. **Wider message catalogue.**
   - What it is: MMC, song position and song select, NRPN / 14-bit CC, multi-channel PC, explicit delays between messages for slow gear.
   - Who has it: Morningstar, Line 6, OpenDeck (14-bit).
   - User value: low to moderate. Delays matter for slow receivers.
   - Fit: trivial, though "send raw MIDI" may already cover most of it.
10. **Documented remote-control map / API.**
    - What it is: a fixed incoming CC/PC map to change pages, press switches and set tempo, plus a SysEx API for third-party apps.
    - Who has it: Morningstar, Pirate's public device API, MIDI Captain MAX's host-driven LEDs.
    - User value: power users and DAW, Gig Performer and Loopy setups.
    - Fit: good. Our "when it hears a CC" covers it per rig; a default map would be a convenience.
11. **Rig sharing and community library.**
    - Who has it: Quad Cortex Cloud, MIDI Maestro's shared commands, Morningstar (cloud backup only).
    - User value: weak evidence for controllers.
    - Fit: easy for document rigs (shareable links in the editor).
12. **Screen and LED niceties.**
    - What it is: a "Reveal Hold" view of every switch's hold function (Fractal), a tuner view, a focus mode with big names (Morningstar MC8), Fractal's LED semantics (bright active, dim inactive, off when "not in this preset").
    - Fit: excellent on a 240×240 screen.
13. **Global layouts with per-rig overrides and placeholders** (Fractal). Useful for keeping a standard layout across many rigs. Fit: moderate; a design question for us.
14. **Dedicated looper integrations and a low-latency looper mode.**
    - Who has it: Morningstar looper mode, MIDI Maestro's Aeros/BeatBuddy sync, Fractal looper LED colours, Airstep looper.
    - User value: valued by loopers.
    - Fit: good; we already have pad emulation for Loopy.
15. **Backing-track or timeline automation** (Helix Stadium Showcase flags firing MIDI). Niche and needs audio. Poor fit.

**Hardware-only features (not possible on a stock STD10):**
- Bluetooth MIDI (MC8 Pro, MC4 Pro, Airstep, M-Vave, Boss FS-1-WL, MIDI Maestro, Pirate Scribble). Users distrust it on stage; our ESP32-S3 port covers it.
- Wi-Fi / RTP-MIDI (Pirate CLiCK v2, PedalinoMini).
- Simultaneous USB host and device ports (Morningstar Pro).
- Relay, ext-amp and CV outputs (Morningstar Pro, Pacer, Airstep, Helix).
- Multi-mode jacks such as Omniports or Flexiports, and TRS MIDI out.
- Per-switch scribble screens (Morningstar, RJM GT, Pirate, Fractal Mk II, MIDI Maestro).
- Others: battery power, phantom power over MIDI (RJM), touchscreen or capacitive switches (Graviton, Stadium), and chaining units for more switches (Pirate Device Link, Airstep Lite, Fractal layout links).

## Recommended priorities

Five candidates came out highest on user value against effort, and all are software-only:
1. Device integration profiles.
2. A gear library.
3. Clock and tap tempo with an LED blink.
4. Setlists.
5. Expression calibration, curves and sweeps.

Users' top complaint across every brand is setup complexity, and the simulator plus visual editor is our strongest answer to it. A gear library would make that advantage visible.
