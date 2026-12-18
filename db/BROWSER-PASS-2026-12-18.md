# Browser pass, 2026-12-18

The sources in `SOURCING.md` §6 that blocked robots, read in the owner's Chrome (the
owner's sessions on forum.fractalaudio.com and manualslib.com used as they were; nothing
logged into, submitted, accepted or downloaded to disk). PDFs were read in Chrome's viewer,
or, where it showed nothing, by inflating the PDF's text in the page itself. Everything
below is a summary in our words.

## 1. Fractal Audio

**Wiki, "MIDI SysEx"** (https://wiki.fractalaudio.com/wiki/index.php?title=MIDI_SysEx;
a Cloudflare check passed by itself after a few seconds):

- Model bytes: 0x00 Axe-Fx Standard, 0x01 Ultra, 0x02 MFC-101, 0x03 Axe-Fx II, 0x04
  MFC-101 mk3, 0x05 FX8, 0x06 II XL, 0x07 II XL+, 0x08 AX8, 0x0A FX8 mk2, **0x10 Axe-Fx III,
  0x11 FM3, 0x12 FM9, 0x14 VP4, 0x15 AM4**.
- The third-party guide is said to cover the Axe-Fx III, FM9 and FM3.
- VP4 and AM4: on current firmware a CC can be set to "Mode Via CC Value" (value 0 mode
  select, 1 preset, 2 scene, 3 FX, 4 tuner/tap); older firmware had a footswitch-mode SysEx
  (function 0x12).
- The Axe-Fx II's tuner message (function 0x0D) is documented there with note 0 = A and
  string 0 = the high E. That's a different device's message.

**Wiki, "MIDI"** (…?title=MIDI):

- The III, FM3 and FM9 have no fixed CCs. The Axe-Fx II's fixed list is there (the
  records' proposed scheme).
- Send Realtime SysEx (tempo and tuner) is the only data pushed, and it needs a two-way
  cable.
- The VP4 and AM4 take MIDI clock but don't send it. The VP4 doesn't pass USB MIDI to its
  MIDI out.
- The page gives the effect-bypass value range as "0 = off, 128 = on", a slip for 127.

**Wiki, "Tuner"**: controllers for the III, FM3, FM9, AM4 and VP4 have to speak Fractal's
protocol, or use the realtime SysEx, to show its tuner.

**The PDF, "Axe-Fx III MIDI for Third-Party Devices"**
(https://www.fractalaudio.com/downloads/misc/Axe-Fx%20III%20MIDI%20for%203rd%20Party%20Devices.pdf),
read in the viewer:

- It's still **rev 1.4**.
- Its push section says tempo and tuner go out only on the MIDI Out jack, never over USB:
  DIN-only is now official.
- The tuner message is note (0–11; which note 0 is isn't said), string (0–5, 0 = low E),
  and cents (63 = in tune).
- Command 0x11 sent to the unit turns the tuner on and off.
- The pushed messages need firmware 1.13 or later.

**Forum, "Third-Party MIDI Spec"** (https://forum.fractalaudio.com/threads/third-party-midi-spec.140602/,
13 pages, all 248 posts read, logged in):

- Fractal posted the spec in July 2018, announced rev 1.3 in September 2018, and posted an
  update in November 2018 (the rev 1.4 still published). **No later revision.**
- Fractal (2018-08-30): the III doesn't push the way the II did. Clients poll, about 10 a
  second.
- A user's erratum (2018-09-20): the channel range is 0–5 (A–F, for multiplexed blocks),
  not 0–3.
- Users report the tuner on/off command answers with a 0x64 status message.
- Mark I and Mark II use the same SysEx.
- A 2020 user asked Fractal to send the realtime SysEx over USB too, which agrees with
  DIN-only.
- **A Fractal staff post (2025-04-07): a version of the spec that lets developers support
  the VP4 is planned "when time permits".** The VP4 is not covered today.
- No FM3- or FM9-specific differences are posted beyond the model byte.

**VP4 Owner's Manual v1.06 (2024-10-23)**, SETUP > MIDI/Remote, pp. 48–49:

- Channel, thru, send and receive PC, ignore redundant PC, and the remote assignments.
- **No Send Realtime SysEx.**

**AM4 Owner's Manual v1.0.2 (2025-12-16)**, pp. 53–54:

- The same kind of list, plus Send Scene Sync (a CC whose value is the scene − 1, on scene
  change).
- **No Send Realtime SysEx.**
- The AM4 is neither in our library nor in §6, so it gets no record.

**Records**:

- `fractal_axe_fx3`: the wiki and thread are added as sources, plus the notes on model
  bytes, DIN-only push, polling, and the tuner-note caveat.
- `fractal_vp4`: the notes are corrected (it does *not* answer the third-party SysEx; was
  "isn't documented"). The manual, wiki and staff post are added.

**For the firmware** (not edited here): `src/icaptain/tuner.nim` takes Fractal's note 0
as A (`FRACTAL_A_PC = 9`). Nothing official supports that for the III; the only
source is the Axe-Fx II's own message, whose string order is reversed. Check it on a unit.

## 2. Kemper

- The downloads page (https://www.kemper-amps.com/downloads, User Manuals) lists **MIDI
  Parameter Documentation 14.2** (2026-07-23, 0.62 MB):
  https://www.kemper-amps.com/download/696/MIDI-Parameter-Documentation-14.2. It's served
  as an attachment, so it was read inside the page rather than by navigating to it (which
  would have downloaded it).
- Its intro says it reflects PROFILER OS 12 and later, and the cover says 14.2.
- **NRPN**: CC 119 for 7-bit values (since OS 2).
- **SysEx**: `F0 00 20 33 <product> <device, 7F = omni> …`.
  - The functions: single, multi, string, blob, extended parameter, extended string and
    morphed multi, plus the request functions and a request for the rendered string. 0x7E
    and 0x7F are listed as reserved.
  - The product-type table says 00 for the Profiler, but every example sends 02. That's an
    inconsistency in the doc.
- **The rig name is string 1 of page 0.** Request `F0 00 20 33 02 7F 43 00 00 01 F7`; the
  reply comes as function 03.
  - Other strings: rig author, date and comment, amp name, author and model, cabinet name,
    speaker model.
  - No performance-name string is listed.
- Page 0x7D lists only the looper and the effect freezes. Page 0x7C isn't documented. There
  is **no tuner NRPN** and **no bi-directional or beacon mode** in the doc.
- The tuner appears only as CC 31 (1 open, 0 close).

**Records**: `kemper_profiler` and `kemper_player` get the official doc as a source. Their
notes are corrected: they claimed the doc covered the bi-directional protocol and the
tuner.

## 3. BOSS

- The GX-100 eng01 PDF
  (https://static.roland.com/assets/media/pdf/GX-100_GX-10_MIDI_Imple_eng01_W.pdf) returns
  Access Denied in a browser too.
- BOSS's GX-100 support page lists "GX-100/GX-10 MIDI Implementation" at
  https://www.boss.info/global/support/by_product/gx-100/owners_manuals/01392982-0325-4782-830a-f670d604cb47/.
  Getting it means agreeing to a license, then downloading. **Not done: for the owner.**
- The FIX program map:
  - The GX-100 Parameter Guide ver.2.00 (HTML) only says FIX uses the default settings.
  - manualslib's GT-1000 Parameter Manual (id 1585380, p. 42) and GX-100 Reference Manual
    (id 3609818) name FIX and PROG with no table.
  - manualslib has no GT-1000 MIDI implementation.
  - **Not found.**

**Records**: `boss_gx100` and `boss_gt1000` source notes updated. The maps are unchanged.

## 4. IK Multimedia

- The downloads page (https://ikmultimedia.com/en-us/pages/downloads?product=…) shows each
  manual's links in a small panel. The links were read; nothing was downloaded. A promo
  pop-up was closed.
- **TONEX Pedal** user manual, **1.6.22 (2026-05-07)**:
  https://cdn.shopify.com/s/files/1/1052/1303/4828/files/TONEX_Pedal_User_Manual_English.pdf
  (read in the page).
  - Its MIDI specification matches our record exactly: bank CC 0 (0–1), the preset CCs,
    tuner 9, tap 10, preset ± 86/87, BPM 88, bank ± 89/90, and the module CCs.
  - Its own slips remain ("first 127 presets 00A–63B" where its table gives 00A–42B).
- **TONEX ONE+** user manual, **1.0.0 (2026-05-05)**:
  https://g1.ikmultimedia.com/html/Manuals/TONEXONEPLUS/TONEX_ONE_Plus_User_Manual_English.pdf.
  - It matches the record: PC 0–19 for presets 1–20, the same CCs, thru and clock options.
  - Its specific-parameter table shows the phaser with the tremolo's CC numbers (the
    Pedal's manual gives the phaser 43–46). Our record doesn't use those.
- **TONEX Plug** user manual 1.0.1 (2025-11-20): MIDI isn't mentioned at all. **No MIDI.**
- Not in §6, no record: TONEX Board and TONEX Control also have manuals there.

**Records**: `ik_tonex_pedal` (official 1.6.22 now primary, the retailer copy kept) and
`ik_tonex_one_plus` (official URL, Plug note).

## 5. Mooer

Mooer's product pages now link manuals on an OSS host
(`https://omo-oss-file110.thefastfile.com/portal-saas/new2022113010221252588/cms/file/<name>`).
Chrome's viewer wouldn't open them, so they were read inside the page.

- **GE200 Pro** (products/205.html, `ge200 pro_manual_en.pdf`):
  - MIDI is one 5-pin port set as in or out (Slave / Controller), on channel 1 by default
    or OMNI. There's USB MIDI and clock.
  - CC and PC maps are edited on the device; the text gives no table.
  - The screens (read on manualslib's copy, id 4526774, p. 30) show the first page of each
    map:
    - CC 0 bank (0–1); CC 10 FX A, 11 DS/OD, 12 AMP, 13 PWRAMP, 14 CAB.
    - PC 000–005 → 1A, 1B, 1C, 2A, 2B, 2C (banks of three).
  - **New record `mooer_ge200_pro`.**
- **GE200 Plus** (products/232.html):
  - USB MIDI only, with the same mapping pages.
  - Its screenshots wouldn't display, and manualslib has no copy. **Left open.**
- **GE150 Pro / Plus / Max** (products/207, 236, 235): no MIDI in any of the three manuals.
  The original GE150's v1.cecdn copy is dead (the response is invalid).
- **GE300** (https://www.mooeraudio.com/companyfile/GE300-Downloads-145.html):
  - Only the software and its guide (38 MB, no MIDI).
  - Firmware **V5.1.4 (2026-08-04)**; V5.1.0 (2025-10-15) redesigned the UI and resets the
    unit.
  - Still no owner's manual. manualslib has only the quick start.
  - Record note added.
- **Prime P2** (products/200.html):
  - The manual's text uses an offset font (decoded).
  - A 3.5 mm MIDI in (adapter included). Presets, looper and drum machine are controlled
    by CCs set with MIDI Learn in the Prime app.
  - No fixed map, no program change. No record.
- Not in §6: the Prime M2 also has a 3.5 mm MIDI in (products/221.html).

## 6. NUX

- The manuals.plus MG-30 guide (HTML and its 5-page PDF snapshot) has no MIDI.
- manualslib's MG-30 manuals (4724096, 4263343, 2419701, 4706394 MKII, 4670908):
  - 4724096 ends with a control-parameter table and says the MIDI CCs are customised in
    QuickTone.
  - **No default CC list** anywhere.
- The MG-400 isn't on manualslib.
- **Left open**: a QuickTone screenshot of the defaults.

## 7. Neural DSP

- https://support.neuraldsp.com/help/incoming-midi: **404**.
- The manual (https://neuraldsp.com/manual/quad-cortex) is still 4.2.0. Its incoming CC
  list matches `neural_quad_cortex` (spot-checked in full).
- The support site has a "MIDI PC Calculator" (https://landing.neuraldsp.com/quad-cortex-midi-commands/).
- Record: a source note only.

## 8. Overloud TH-U

- The v2 manual on Overloud's storage
  (https://s3.us-east-1.amazonaws.com/Overloud/TH-U/THU+v2+User+Manual.pdf, last changed
  2025-12-12, 78 pp.) was read in the viewer. B&H's copy wasn't needed.
- **MIDI (pp. 64–66)** is input only:
  - Program Changes recall presets in the bank (bank select supported).
  - Bank changes, an input channel (standalone, All by default).
  - Global and per-preset bindings, each a CC (pedal, footswitch, momentary variants), a
    note or a PC.
  - The predefined bindings.
  - **No MIDI output.**
- **Automation (p. 68)**: the main parameters of each effect category, plus 15 slots
  assigned per preset. **The tuner isn't a host parameter.** Its only setting is the
  reference pitch.
- Record `thu`: notes updated.

## Needs vguitarforums

The account awaits approval; not visited.

- **BOSS GT-1000 / GX-100 FIX program map**: at https://www.vguitarforums.com/, in the
  BOSS GT-1000 and GX-100 boards, search "FIX" with "program change" or "MAP SELECT".
  Wanted:
  - the default bank and program to patch table past the first patches;
  - for the GT-1000, which bank-select MSB values it answers (its MIDI implementation says
    0–2, its PROGRAM MAP shows four banks).
- **BOSS GX-100 MIDI implementation ver.2.00**: if a member posted what changed from
  ver1.10 (new parameters, address map), that would do until the owner downloads it.

## Needs the owner

- **BOSS GX-100/GX-10 MIDI Implementation** (current edition):
  https://www.boss.info/global/support/by_product/gx-100/owners_manuals/01392982-0325-4782-830a-f670d604cb47/.
  It needs a license accepted ("I agree and wish to proceed with download"), then a
  download. Drop the PDF in for a read.
- **Mooer GE300**: no current owner's manual is published. Photos of the unit's MIDI > CC
  MAPPING and PC MAPPING pages on firmware 5.1.4 would confirm or update the map.
- **Mooer GE200 Plus**: its CC MAPPING screens. The manual's pictures wouldn't display
  here; a photo of the unit's pages or another copy of the manual would do.
- **NUX MG-30 / MG-400**: a QuickTone screenshot of the default MIDI / CTRL CC settings.
- **Fractal tuner note 0**: on a unit, with Send Realtime Sysex on, play an A and see
  which note number arrives, and check the string order.

## Pages that pushed for an action (ignored)

- manualslib: advertising panels styled as download buttons ("Continue to download",
  "Start Your Download", a browser-extension and "PC app store" offer). Not clicked.
- IK Multimedia: promotional pop-ups (a buy-one-get-several offer), closed. One stray
  click landed on a promo page, and we went back.
- BOSS: the license agreement before the MIDI implementation download. Not accepted.
- No page text addressed the agent or asked it to do anything beyond ordinary site
  prompts.
