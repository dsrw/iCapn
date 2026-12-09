# iCap'n Device DB — sourcing brief for the long crawl

**Audience:** the long-running data-gathering agent(s) that will map many devices over many sessions.
**Goal:** produce one `devices/<slug>.json` per device, each validating against
[`device-record.schema.json`](device-record.schema.json), each fact cited, each dead-end flagged for
the owner. This file is the standing brief; `SCHEMA.md` is the record contract.

## 0. The one rule that shapes everything

The owner does **not** want to hand the model a patch number or a CC assignment. **Prefer devices
with a fixed, published MIDI map** (`map_type: static-published`). A device whose per-effect control
only exists via MIDI-Learn (user assigns every CC) is *disfavored* — map it only if nothing static
covers that need, and set `map_type: midi-learn` so it sorts last.

## 1. What to collect, per device

Fill the record in this order (bypass/preset first — they gate eligibility):

1. **Identity** — make, model, product code, `kind`, firmware/plugin version the chart applies to.
2. **Transport**
   - default MIDI channel (+ whether configurable);
   - **bypass convention** (0/127 vs 0–63/64–127 vs toggles) — capture once;
   - **preset recall** — PC, or Bank(CC0/CC32)+PC; bank values; program range;
   - **param control** — the honest bit: fixed CC per param? assignable? a small knob set? NRPN?
     SysEx? none? plus `max_live_targets`. State any limit that bears on per-effect param-edit.
   - tap tempo, expression (position + on/off CCs), **inbound feedback** (does it echo state?),
     and `other_cc[]` for documented globals (tuner/looper/nav/volume/tempo…).
3. **Effects** — every controllable block/slot: `id`, `category`, `binding` (the MIDI fact),
   and a `models[]` catalog where a slot can load different models (with each model's `params`).
4. **Presets** — if the demo/story needs specific patches.
5. **Taxonomy map** — canonical effect names (from `research/midi-pedal-taxonomy.md`) → this device's
   effect/model. Objective matches only.
6. **Substitutions** — subjective "sounds-like" swaps, flagged.
7. **Provenance** — cite every fact; log blocked resources.

## 2. Source types & trust (cite the most authoritative you can reach)

| trust | sources | notes |
|---|---|---|
| **authoritative** | manufacturer **MIDI implementation chart** / **MIDI Control Information List** PDF; official user manual; manufacturer support site | the gold standard. Boss/Roland, Line 6, Hotone, Valeton, NUX, Headrush publish these. A dedicated MIDI chart beats the manual's prose. |
| **corroborating** | third-party manual mirrors (manuals.plus, manualslib, musicalstore2005…); retailer spec pages; well-run community wikis | fine for the numbers, but mark `trust: corroborating` and try to confirm against the official copy. |
| **weak** | forum posts, single-author GitHub projects, YouTube | use only to *find* or *sanity-check* a fact, never as the sole cite for a CC number. ESP32/Arduino hobby projects that drive a pedal are great leads but are reverse-engineered. |

**Facts vs. copyright:** CC/PC numbers, channels, value ranges, and model→"based on" attributions are
facts — record them and cite the URL. **Do not** paste large verbatim manual prose; paraphrase param
descriptions. Model names and their "based on" lines are short factual identifiers (the manuals
themselves print a trademark disclaimer) — store them, keep them terse.

## 3. How to verify

- **Prefer a dedicated MIDI chart** over the manual body; cross-check the manual if both exist.
- **PDF extraction:** many manufacturer PDFs are Flate-compressed — a generic web-fetch may see only
  binary. **Download the PDF and run `pdftotext -layout`** locally; the MIDI table usually extracts
  cleanly (this is how the Ampero chart was captured). Scanned/image PDFs need OCR — flag as blocked
  if OCR isn't available.
- **Two-source rule for anything not from an official chart:** a community-only CC map must be marked
  `static-community` + `unverified` until confirmed against an official doc *or* captured on hardware.
- **Hardware capture** (later, when the owner has the unit): sniff MIDI while toggling each block; set
  `map_status: verified-hardware` and add a `hardware-capture` source.
- **Firmware matters:** note the FW the chart targets; USB-MIDI/BT-MIDI often arrived in a specific FW
  (e.g. the Sonicake community map claims USB-MIDI only ≥ v1.3.3). Record it in `identity.firmware`.

## 4. Device prioritization (breadth plan)

Map in this order — maximize static-map coverage and the owner's likely rigs first:

1. **Cheap, fully static-published modelers** (best demo/DB fit): **Hotone Ampero** (done — seed),
   Ampero II Stomp/Stage, **Valeton GP-200 / GP-100**, **NUX MG-30 / Trident / MG-400**,
   **Mooer GE/Prime** series. These publish fixed per-block/param CC charts and have amps+effects.
2. **Boss / Roland** (GT-1000(CORE), GX-100, Katana): the most complete *static* maps anywhere, but
   params are largely **NRPN/SysEx** — expressible only as the taxonomy's [SHOULD] 4-CC macro; note
   this and defer deep param mapping. Great for preset/scene + block on/off now.
3. **Devices the owner already has** (even if `midi-learn`): **Line 6 Helix** (Mac) and **Overloud
   TH-U** (phone). Capable but NOT static — per-block control is MIDI-Learn. Map them with a
   documented **default CC convention** we author once, `map_type: midi-learn`, so they're usable
   without per-use assignment but sort below the static devices.
4. **Popular individual pedals / loopers** with fixed MIDI (Strymon, Chase Bliss, Meris, Boss 500
   series, Empress) — for the taxonomy's single-effect and looper evals.
5. **Software plugins** (Neural, STL, Overloud) — `kind: plugin`; per-param MIDI-Learn is the norm.

Within each tier, do the owner's candidate shortlist first, then by "static map quality × how common."

**Explicitly deferred / known dead-ends** (don't burn time re-deriving):
- **Donner Pocket X** — no published MIDI spec on stock FW (verified this pass: no MIDI section in
  any manual found). Skip unless a credible custom-FW map surfaces.
- **Sonicake Pocket Master** — official manual (FW V1.0.1) has **no MIDI section**; USB-MIDI is
  claimed only on FW ≥ 1.3.3 via a community CC map (CC1 preset, CC43–51 blocks, CC26 tap, CC80–85
  scenes). `static-community` + `unverified`. Needs the FW ≥ 1.3.3 manual (blocked, see §6) or a
  hardware capture before it's demo-eligible.

## 5. Output-file conventions

- One file per device: `db/devices/<make>-<model>.json`, lowercase, hyphenated
  (`hotone-ampero.json`, `valeton-gp-200.json`). Variants that share a map may share a file with a
  note, or split — prefer split when CC maps differ.
- `effect.id` is a stable slug the DSL keys on; keep slot-ish names for modelers (`fx1`, `amp`,
  `dly`). Don't rename ids once a demo/eval references them.
- Keep `models[]` catalogs useful but bounded — the headline/common models + any the taxonomy needs,
  not all 242. Full model lists can live in a `_note` or be summarized.
- Validate before committing (see SCHEMA.md). `additionalProperties:false` is strict on purpose:
  it catches typo'd keys that would silently drop facts.
- Every record needs ≥1 `provenance.sources[]` entry and every `effect`/`preset`/`substitution`
  needs a non-empty `provenance[]`.

## 6. Flagging blocked resources (for the owner's login)

When a resource is **paywalled, login-required, geo/robot-blocked, or an unreadable scan**, STOP on
it — don't guess the numbers. Add it to that device's `provenance.blocked[]` with `url`, `reason`,
and `wanted` (the fact it would confirm). Keep a running roll-up here so the owner can do one
login/fetch pass:

| device | resource | reason | wanted |
|---|---|---|---|
| Sonicake Pocket Master | manuals.plus FW V1.3.0 manual (HTTP 403) | retailer mirror blocks automated fetch; PDF is image/stream-encoded | official MIDI CC table + confirm USB-MIDI ≥ 1.3.3 |
| Hotone Ampero | hotoneaudio.com/support official manual | not fetched this pass (used a 3rd-party mirror) | authoritative verbatim confirmation of the CC chart + exact FW it targets |
| Hotone Ampero II Stage | allaccess.co.jp MIDI list | URL now redirects to a distribution-ended notice (distributor changed Jan 2026) | II-series CC map (more slots; possible 2nd amp) when a II device is mapped |

**Never** put the owner's name/email or any personal info into a web request, header, or User-Agent;
use a generic client identity. Public sources only.

## 7. Done-criteria for a record

A device record is "demo-eligible" when: identity complete; bypass + preset facts are
static & verified-doc (or better); every effect has a `binding` + provenance; taxonomy_map covers the
effects the eval/demo needs; param_control limits stated honestly; no un-flagged blocked gaps. It is
"demo-mapped" (like the Ampero) when a `demo_note` shows the north-star prompt realized on it with
multiple amps + effects + live params.
