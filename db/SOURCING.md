# The gear library: the brief for mapping devices

**For:** whoever maps devices into `db/gear/` (agents over many sessions, and the
owner for what only a person can get). **Goal:** one record per device
(`SCHEMA.md`), every fact with its source and a confidence, every dead end written
down. Restarted 2026-12-18 (the v0.1 crawl of 2026-12-09 mapped one device, the
Ampero, in an older shape, since converted: `gear/ampero.json`).

## 0. OpenMIDI first (the owner's, 2026-12-18)

"Ideally our known gear list will just be OpenMIDI." Known gear is OpenMIDI's devices
(`db/openmidi/`, converted: SCHEMA.md), and a record here only enriches one (more structure,
a source per fact) or holds what OpenMIDI can't yet. So, for a device:

- **In OpenMIDI and right:** nothing to do (a record only to feature it or shorten its name).
- **In OpenMIDI but wrong or thin:** the correction goes upstream (OpenMIDI takes pull
  requests: a YAML per device plus `data/mapping.json`); a record here meanwhile, when it's
  worth it, naming the OpenMIDI device (`openmidi`). `db/openmidi-diffs.md` lists where ours
  and OpenMIDI's disagree.
- **Not in OpenMIDI:** map it here, and it goes upstream too.

The owner decides what's sent upstream and when; nothing is submitted for them.

## 0a. The rule (the owner's, 2026-12-18)

**Map everything there's any kind of spec for:** an official MIDI chart, a community
map, or one random forum post. Nothing is left out for being unofficial: it's logged
with its source and a confidence (`low` for one post), so a user can see how far to
trust it, and a better source can replace it later. A device controlled only by MIDI
learn (no fixed map) gets a record too, for the scheme we propose (`inferred`).

## 1. What to collect, per device

In this order (what a switch most often does first):

1. **Identity:** maker, model (and the variants the map covers), kind, the firmware
   or version the map is for (`covers`).
2. **Channel:** its default, and whether it can change.
3. **Presets:** program change, or bank select (CC 0 / 32) plus program change;
   the range, how a manual's "preset 1" is numbered (often sent as 0). As a list
   (trimmed to fit: the first bank), with `notes` saying what's left out.
4. **Scenes, snapshots, channels:** lists.
5. **Blocks and effects on and off:** toggles, with their on and off values
   (0 / 127, or 0–63 / 64–127).
6. **Parameters:** knobs (CC, range), as many as are fixed.
7. **Everything else documented:** tap tempo, tuner, looper, next / previous,
   expression: actions, toggles and knobs as fits.
8. **What it sends back:** whether it echoes state (then the gear `follows`), and
   anything richer (SysEx, names, tuner): in `notes`; that's for modeler profiles
   (TODO.md).

## 2. Sources and confidence

Every source used goes in the record's `sources` (`SCHEMA.md`: its kind and
confidence), and every part whose fact isn't from the record's main source names its
own. Prefer the most authoritative you can reach, but use whatever there is:

| kind | where | confidence |
|---|---|---|
| `official` | the maker's MIDI chart / implementation list, manual, support page | high |
| `mirror` | manualslib, manuals.plus, a retailer's copy of the maker's document | medium (high once checked against the maker's) |
| `community` | wikis, maintained GitHub maps (controller firmwares, editors), pinned or much-confirmed posts | medium |
| `forum` | one post, a video, a comment | low |
| `capture` | the device seen doing it (a MIDI monitor, the pedal's log) | high |
| `inferred` | a pattern, a sibling model's map, a MIDI-learn scheme we chose | low |

Facts aren't copyrighted (CC numbers, ranges, names): record them and cite. Don't
paste a manual's prose; keep names short, as the maker writes them.

## 3. How to verify

- **A dedicated MIDI chart** beats the manual's prose; cross-check both when there
  are both.
- **PDFs:** many are compressed so a page fetch sees only binary: download and
  `pdftotext -layout`. A scan needs OCR: if there's none, log it as blocked (§6).
- **Firmware matters:** MIDI over USB or Bluetooth often came in a given firmware;
  put it in `covers`.
- **Disagreeing sources:** keep the better one's fact, and say in the part's own
  `source` / `confidence` (or `notes`) what the other says.
- **On the device:** when the owner has one, a capture (`capture`, high) settles it.

## 4. Order

1. **The owner's gear:** Overloud TH-U (desktop, iOS, AUv3), Line 6 Helix and Helix
   Stadium (Native), Sonicake Pocket Master.
2. **Cheap modelers with published charts:** Hotone Ampero (convert the v0.1
   record), Ampero II, Valeton GP-200 / GP-100, NUX MG-30 / Trident / MG-400, Mooer
   GE and Prime, Headrush.
3. **The big modelers:** Fractal (Axe-Fx III, FM3, FM9), Kemper, Neural DSP Quad
   Cortex / Nano Cortex, Boss GT-1000 / GX-100 / Katana, Line 6 HX Stomp / Pod Go,
   IK Tonex.
4. **Popular pedals and loopers with MIDI:** Strymon, Chase Bliss, Meris, Boss 500
   series, Empress, Source Audio, EHX (95000, 22500), Boss RC-500 / RC-600,
   Singular Sound Aeros, BeatBuddy.
5. **Plugins and apps:** Neural DSP plugins, Positive Grid Bias, AmpliTube, Loopy
   Pro, AUM, Logic, Ableton (their documented MIDI maps or controller scripts).

Within a tier: most common first.

**Known dead ends** (don't re-derive): the Donner Pocket X has no published MIDI on
stock firmware. The Valeton GP-100 has no MIDI (no MIDI jack; its V2.0 manual's USB is
audio and the editor; Thomann lists no MIDI interface). NUX's manuals are drawn as outlines (no text): read
them from page images (`pdftoppm -r 70`); the Trident's documents only program change. manuals.plus blocks robots: Sonicake's own download pages
(sonicake.com/pages/download) have the same manuals, as text. Hotone's manuals and MIDI
lists (Ampero, Ampero II, II Stomp, II Stage) are on hotone.com/support (its page lists
res.hotoneaudio.com PDFs: slow, but public); Valeton's on valeton.net/user-manual (a WP
File Download plugin: its admin-ajax `files.display` lists each folder's PDFs). The Fractal Axe-Fx III, FM3, FM9 and VP4 have no fixed CCs (all
assigned in MIDI/Remote; their records propose the Axe-Fx II's). The BOSS GT-1000 and
GX-100 take CCs only through CONTROL ASSIGN, and neither documents its FIX program
map. The original TONEX ONE has no MIDI (only the ONE+), and none is documented for
the TONEX Plug (its manual 1.0.1 never mentions MIDI). The Quad Cortex, Katana and Line 6 devices publish no SysEx. Mooer's GE150 Pro, Plus and Max manuals have no MIDI; the Prime P2's CCs are all set by MIDI Learn (no map). Mooer's manuals are now linked from its product pages (mooeraudio.com/products/<n>.html) on an OSS host (omo-oss-file110.thefastfile.com/portal-saas/…/cms/file/), not the old v1.cecdn.yun300.cn. Kemper's downloads are attachments (`/download/<id>/<name>`): read in the page, not by navigating. Neural DSP's support article on incoming MIDI is gone: the manual's list is the source.
BOSS's support pages (boss.info/.../owners_manuals/...) want the Roland Software License accepted before a download, but most of the same PDFs are public on static.roland.com (RC-500_eng02_W, RC-500_Parameter_eng01_W, RC-600_eng05_W, RC-600_Parameter_eng04_W, DD-500_Ver-200_MIDI_Imple: fetched directly, nothing accepted); DD-500_eng0x is 403 there, and a retailer's copy (adorama) of the same manual was used. The BOSS RC-500 and RC-600 have no fixed CCs (memories by PC; CCs only through each memory's ASSIGNs): their records propose ASSIGN CCs. The EHX 22500 has no MIDI (no MIDI jack; its manual never mentions it). Loopy Pro, AUM and the Neural DSP plugins (Archetypes) have no fixed map (all MIDI learn): their records propose one, `inferred`. Singular Sound's current MIDI commands for the Aeros, BeatBuddy and BeatBuddy 2 are one public Google Sheet (https://docs.google.com/spreadsheets/d/16cNt2v0RL5adPzcpQASpr0PcTM8iEyBzbF6eOaz3j1o, readable as CSV per tab: `export?format=csv&gid=<tab>`), newer than their forum posts. Strymon's manuals are at strymon.net/manuals/<Name>_UserManual_Rev<X>.pdf; Meris's at meris.us/wp-content/uploads (the Enzo v3 link OpenMIDI has is gone: v5). Strymon's v2 small pedals (El Capistan, Flint, Deco, blueSky: 2023, TRS MIDI and USB-C) have MIDI; the first versions had none (their records cover v2). The BOSS MD-500 and RV-500 Owner's Manuals (eng01) and MIDI Implementations (eng01) are public on static.roland.com (eng02+ and the Parameter Guides answer 403); like the DD-500, neither prints the default MIDI PC MAP. Source Audio's manuals and MIDI charts are on its product pages (sourceaudio.net/<name>.html, S3 links under assets.ernieball.com/sa/files/manuals/); the Nemesis chart linked there (2-19) is older than OpenMIDI's. BIAS FX 2 and AmpliTube 5 have no fixed CCs (MIDI Learn): their records propose a scheme. Positive Grid's support articles are in a public GitHub repo (pg-support/supt-km, served at pg-support.github.io). IK's AmpliTube 5 manual isn't public (installed with it, or in the IK User Area). Singular Sound's sheet tabs: Aeros gid 1337205917, BeatBuddy 2 gid 1603891463, BeatBuddy gid 488842810.

**Progress on this order (2026-12-31 run):** tier 4: Strymon BigSky, TimeLine, Mobius; Chase Bliss MOOD MKII; Meris Enzo; BOSS DD-500, RC-500, RC-600; EHX 95000 (22500: no MIDI); Singular Sound Aeros and BeatBuddy, as records, with OpenMIDI corrections drafted in `db/upstream/` (its README lists each). Still to do in tier 4: the other Strymon pedals (Volante, El Capistan, Flint, Deco, Iridium, NightSky: OpenMIDI's, unchecked), the other Chase Bliss and Meris pedals, the rest of the BOSS 500 series (MD-500, RV-500), Empress, Source Audio, the BeatBuddy 2 (not in OpenMIDI). Tier 5: Loopy Pro, AUM and the Neural DSP Archetypes done (proposed schemes); Positive Grid Bias and AmpliTube still to do; DAWs skipped.

**Progress on this order (2026-12-31, second run):** tier 4: Strymon BigSky MX, Volante, El Capistan, Flint, Deco, blueSky, Iridium, Cloudburst; BOSS MD-500, RV-500; Source Audio Nemesis, Ventris; the BeatBuddy 2 (a new record and a new device for upstream); tier 5: Positive Grid BIAS FX 2 and IK AmpliTube 5 (proposed MIDI Learn schemes, the program changes as documented). OpenMIDI corrections for the twelve pedals are drafted in `db/upstream/` (its README's second-run tables). Still to do in tier 4: Strymon NightSky, TimeLine MX, Brig, Dig, Ultraviolet, Zelzah, Riverside, Sunset, Compadre (OpenMIDI's, unchecked); Chase Bliss past the MOOD MKII (Blooper, Generation Loss MKII, Thermae, Onward, Habit, Lossy, Big Time...); Meris past the Enzo (Mercury7, Polymoon, LVX, Hedra, Ottobit Jr, MercuryX); Empress (Echosystem, ZOIA, Reverb, Tremolo2, Phaser); Source Audio Collider, EQ2, C4, the rest of the One Series. Tier 5: done but the DAWs (skipped).

## 5. Output

- `db/gear/<id>.json`, the id lowercase with `_` (`valeton_gp200.json`); variants
  with different maps get their own. `openmidi` names the OpenMIDI device it enriches (or
  says why there's none: SCHEMA.md).
- Then `nim c -r --hints:off tools/gear_library.nim` (it checks every record) and
  `nim c -r --hints:off tests/test_editor_model.nim` (each device goes into a rig and
  uploads).
- Never put the owner's name or email in a request; public sources, or the owner's
  logged-in browser for what needs a login (§6).

## 6. Blocked (for the owner's login)

When a source needs a login, is paywalled, blocks robots or is an unreadable scan:
don't guess. Log it here (the owner logs in, or fetches it), and map what else there
is meanwhile.

| device | resource | why | wanted |
|---|---|---|---|
| BOSS GT-1000 / GX-100 | the FIX program map (bank and program to patch) | in no BOSS document found (the GX-100 Parameter Guide ver.2.00 and manualslib's GT-1000 Parameter Manual and GX-100 Reference Manual checked in a browser, 2026-12-18); vguitarforums.com needs the owner's account, still awaiting approval | the default map past the first patches, and the GT-1000's bank select range (its MIDI implementation says MSB 0-2, its PROGRAM MAP has four banks) |
| Mooer GE300 | Mooer's own owner's manual | still not published: mooeraudio.com's GE300 downloads page has the software and its guide (no MIDI), and the firmware is now V5.1.4 (a redesigned UI since V5.1.0) | a current manual or a capture of the unit's CC and PC maps |
| Mooer GE200 Plus | the "CC Mapping" screens of its manual (https://omo-oss-file110.thefastfile.com/portal-saas/new2022113010221252588/cms/file/ge200_plus&plus_li_manual_en.pdf) | the text is read, but the map is only in screenshots that wouldn't display, and manualslib has no copy | whether its default map is the GE200 Pro's (USB MIDI only) |
| NUX MG-30, MG-400 | a QuickTone screenshot of the default CTRL / MIDI CC settings | no NUX manual (nor manuals.plus's or manualslib's copies) lists any fixed CC: they're set in QuickTone | the defaults, if any |
| BOSS DD-500, MD-500, RV-500 | the default MIDI PC MAP (which patch each bank select and program number loads) | printed in none of their Owner's Manuals or MIDI Implementations (the DD-500's Ver. 2.00, the MD-500's and RV-500's eng01); their records assume it runs in order (01A = bank 0 PC 0), `inferred`, low | the factory map, from a unit (EDIT > MIDI > PC MAP) or a BOSS document |
| IK AmpliTube 5 | the User Manual's MIDI chapter (Chapter 5) | not public: installed with the software, or in the IK User Area (the owner's IK login; the forum thread https://forum.ikmultimedia.com/viewtopic.php?p=120356 cites it) | its Program Change table and MIDI Learn as documented, any default assignments; the record's scheme is ours meanwhile |
| Positive Grid BIAS FX 2 (desktop) | how program changes map to presets on the desktop app (the mobile app's chart: banks of four, the open bank only) | only the mobile app's chart is published (pg-support.github.io); nothing for desktop found | the desktop PC chart, or a capture |
| Source Audio Nemesis | the current MIDI chart (with the Binson Drum Echo engines, Tap 2 CCs 25-29, CC 103 / 104, and CC 81 / 82 as OpenMIDI has them) | Source Audio's Nemesis page links only the older chart (2-19: Preset Up on 82, nothing on 81); the newer one not found (maybe in the Neuro app or Source Audio's help desk) | the current chart, to settle CC 81 / 82 |
| Strymon BigSky MX | a chart newer than User Manual Rev B | OpenMIDI's file has CC 31 / 32 (reverb clock) and 101 (tap tempo) that Rev B doesn't; no newer Strymon document found | whether a firmware update added them |

## 7. Done, for a record

It checks (`tools/gear_library.nim`), uploads in a rig, has its presets (or why
not), its documented toggles, lists, knobs and actions, every fact sourced, and
`notes` saying what's trimmed and what it sends back, and `setup` only if something about
setting it up isn't obvious (a line or two for the person adding it, not the research).

### Resolved from §6 (the browser pass, 2026-12-18: `db/BROWSER-PASS-2026-12-18.md`)

- **BOSS GX-100 / GX-10 MIDI Implementation, current edition** (2026-12-31): the owner accepted the license on BOSS's GX-100 support page and downloaded it (GX-100 ver.2.04 / GX-10 ver.1.05, March 2026, `GX-100_GX-10_MIDI_Imple_eng02_W.pdf`). Its recognized data match ver1.10; new: the memory numbers (GX-100 0-199 U01-1..U50-4, 200-299 P01-1..P25-4; GX-10 U01-1..U66-3, P01-1..P33-3). It still doesn't print the FIX program map (the row above stays). In `boss_gx100`.

- **Fractal wiki, "MIDI" and "MIDI SysEx"**: read live. Model bytes 0x10 III, 0x11 FM3, 0x12 FM9, 0x14 VP4, 0x15 AM4; the VP4 and AM4 take only "Mode Via CC Value" (and older footswitch-mode SysEx), no realtime SysEx. In `fractal_axe_fx3`, `fractal_vp4`.
- **Fractal forum, "Third-Party MIDI Spec"**: read with the owner's login. No revision after 1.4; the III doesn't push block state (poll); no FM3 / FM9 differences posted; the VP4 isn't covered (a staff post, 2025-04-07). The PDF itself, still rev 1.4, says the push is MIDI Out only, never USB.
- **Kemper MIDI Parameter Documentation**: 14.2 (2026-07-23), https://www.kemper-amps.com/download/696/MIDI-Parameter-Documentation-14.2. NRPN and SysEx, the rig name at page 0 string 1; the bi-directional mode and the tuner NRPNs are *not* in it (records corrected). In `kemper_profiler`, `kemper_player`.
- **IK TONEX Pedal / ONE+**: IK's own manuals (Pedal 1.6.22, ONE+ 1.0.0) match the records; the TONEX Plug's manual (1.0.1) has no MIDI.
- **Mooer GE200 Pro**: Mooer's manual, with the first page of its default CC and PC maps (screens read on manualslib): new record `mooer_ge200_pro`. The rockboard.de copies weren't needed.
- **Mooer GE150 (Pro, Plus, Max)**: Mooer's current manuals for all three mention no MIDI (the original GE150's v1.cecdn copy is dead); no record.
- **Mooer Prime P2**: Mooer's manual: a 3.5 mm MIDI in whose CCs (presets, looper, drum machine) are set by MIDI Learn in the Prime app, no fixed map and no program change; no record.
- **NUX MG-30 manuals.plus copy**: read; no MIDI in it (moved above as the QuickTone item).
