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
   anything richer (SysEx, names, tuner): in `notes`; that's for modeller profiles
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
2. **Cheap modellers with published charts:** Hotone Ampero (convert the v0.1
   record), Ampero II, Valeton GP-200 / GP-100, NUX MG-30 / Trident / MG-400, Mooer
   GE and Prime, Headrush.
3. **The big modellers:** Fractal (Axe-Fx III, FM3, FM9), Kemper, Neural DSP Quad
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
the TONEX Plug. The Quad Cortex, Katana and Line 6 devices publish no SysEx.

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
| Fractal Axe-Fx III / FM3 / FM9 / VP4 | wiki.fractalaudio.com, "MIDI" and "MIDI SysEx" | a Cloudflare challenge for robots (read through the Wayback Machine instead) | the current pages, and whether the VP4 answers the third-party SysEx |
| Fractal Axe-Fx III / FM3 / FM9 | forum.fractalaudio.com, "Third-Party MIDI Spec" thread (https://forum.fractalaudio.com/goto/post?id=2105369) | needs a login | revisions after the PDF's 1.4, the FM3 / FM9 differences |
| Kemper Profiler / Player | "MIDI Parameter Documentation" at https://www.kemper-amps.com/downloads | the page lists files by script and its filter didn't return it (the main manuals came through) | NRPN and SysEx, the bi-directional protocol |
| BOSS GT-1000 / GX-100 | the FIX program map (bank and program to patch) | in no BOSS document found; vguitarforums.com (login) or manualslib (robots) may have it | the default map past the first patches, and the GT-1000's bank select range (its MIDI implementation says MSB 0-2, its PROGRAM MAP has four banks) |
| BOSS GX-100 | https://static.roland.com/assets/media/pdf/GX-100_GX-10_MIDI_Imple_eng01_W.pdf | HTTP 403 to this fetch (ver1.10, https://static.roland.com/assets/media/pdf/GX-100_MIDI_Implementation.pdf, was read) | the current (ver.2.00) MIDI implementation |
| IK TONEX Pedal / ONE+ | ikmultimedia.com manuals | HTTP 429 to robots (retailers' copies were read) | IK's own current manuals, and whether the TONEX Plug has any MIDI |
| Mooer GE200 (Pro, Plus) | rockboard.de copies: https://cdn.rockboard.de/nos/Artikell_PDF/Manual_PDF/Mooer/EN/ME_GE200_Pro_Manual_EN.pdf, .../GE200_Plus_Manual_EN.pdf | HTTP 403 to scripts; mooeraudio.com's GE200 page has no manual | the "CC Mapping" section (GE200 Plus p. 26) |
| Mooer GE150 | Mooer's own copy: https://v1.cecdn.yun300.cn/fsite_1804040320/GE150_Manual_EN.pdf (linked from mooeraudio.com/companyfile/GE150-Downloads-146.html) | the CDN answers scripts with HTTP 567 | its MIDI section, if any |
| Mooer GE300 | Mooer's own manual (the record uses a retailer's copy) | mooeraudio.com's GE300 page links only the software guide | the official copy, to confirm the CC map and its firmware |
| Mooer Prime P2 | manuals.plus copy of the P2 owner's manual (https://manuals.plus/m/cf9989c8f66e3263a8a62903b0f180f428d853ad786400f9921e4b3cb47d8d83) | blocks robots | whether the P2 has any MIDI control |
| NUX MG-30, MG-400 | the MG-30 manual's manuals.plus copy: https://manuals.plus/nux/mg-30-versatile-modeler-multi-effect-pedal-manual.pdf | blocks robots | any fixed CC list: NUX's own manuals (MG-30 V2, MG-400; nuxaudio.com/product/mg30/, /mg400/) have none, and its MIDI CCs are set in QuickTone (CTRL settings); a QuickTone screenshot of the defaults would do |

## 7. Done, for a record

It checks (`tools/gear_library.nim`), uploads in a rig, has its presets (or why
not), its documented toggles, lists, knobs and actions, every fact sourced, and
`notes` saying what's trimmed, what it sends back and anything to set up on it.
