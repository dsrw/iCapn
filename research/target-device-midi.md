# Demo-target MIDI implementations + recommendation

**Question for each candidate:** does it support **independent per-effect-block + per-parameter
control** over MIDI (what the demo prompt needs), or only **preset recall** (Program Change)? And is
it a good *demo* target for "describe your dream pedal, model builds it"?

The demo prompt needs, at minimum: per-block bypass for ~8 effects, amp selection (2 amps, radio),
controller-composed scenes, and 3 params per effect for param-edit mode. A target with **only PC
recall cannot demo the interesting half** (block/param/scene) — it can only recall patches.

---

## 1. Line 6 Helix (HX family / Helix Stadium "Native") — ★ RECOMMENDED

**Verdict: fully capable. Independent per-block bypass AND per-parameter control, plus native
snapshots. The strongest demo target, and the user already has it (Mac).**

From the Helix Stadium MIDI page (defaults; older Helix Floor/LT/HX Stomp are equivalent in spirit):

- **Channels:** global functions on **ch1**, **block bypass + parameter control on ch2**, matrix
  mixer ch3–5. (Separation is convenient — our scene/bypass traffic rides ch2, preset/snapshot ch1.)
- **Preset recall:** PC; `CC32` selects setlist/group (0 = factory, 1–4 user, 5–127 setlists), then
  PC. Helix also *sends* PC on hardware preset change (unless disabled) → **feedback path exists.**
- **Snapshots:** `CC69` value 0–7 = snapshots 1–8; 8 = next, 9 = prev. No PC needed within a preset.
- **Per-block bypass & parameters:** **user-assignable via MIDI Learn / Quick Controller Assign,
  saved per preset.** So any block's bypass and any continuous parameter can be bound to a CC of our
  choosing — exactly the independent control the demo needs. (No fixed factory per-block CC table;
  we choose the CCs when we build the demo patch. This is a *feature* for us: we define a clean
  CC map.)
- **Footswitch mode:** `CC37` (0 Stomp A … 6 Transport). **Toe/expression:** `CC1` = EXP1, `CC2` =
  EXP2. **Tap tempo:** `CC64` val 64–127. **Tuner:** `CC9` val 34. **Knobs 1–8:** `CC38–45`.
- **Looper:** `CC52–62`, split-range (CC58 0–63 overdub / 64–127 record; CC59 0–63 stop / 64–127
  play) — a ready-made looper eval target.

**Demo plan with Helix:** build one Helix preset exposing the demo's effects as blocks (reverb,
tremolo, tube screamer=any drive, big muff=fuzz, flanger, delay) each MIDI-Learned to a known CC on
ch2; amps = two amp blocks each bypass-learned (radio = our controller enforces exactly-one); params
(rate/depth, time/mix, etc.) MIDI-Learned to CCs. Put that CC map in the prompt/device-DB entry. The
model then only needs the *map*, not Helix internals. **This is the recommended demo.**

---

## 2. Overloud TH-U — capable (per-param MIDI Learn), but plugin-shaped

**Verdict: supports per-parameter control via MIDI Learn (right-click → "Learn global MIDI"), so
independent param/block control is possible. But it's a plugin/app, PC support is flaky, and it needs
DAW/host MIDI routing — more demo friction than Helix.**

- MIDI control is **per-parameter MIDI Learn**: right-click a parameter, choose Learn, move a
  controller; one CC → one parameter per instance. This covers block on/off and param knobs.
- **Program Change caveat:** a user reported TH-U (iOS) responding to CC but **not** to PC from their
  pedal by default (worked around by converting PC→CC). So preset recall over MIDI is unreliable;
  lean on CC.
- The user has TH-U on their phone — convenient, but running it as an iOS AUv3 and getting MIDI into
  it (plus the controller on the same device) is fiddlier than a hardware Helix on the desk.

**Use as a secondary/backup target.** If chosen, build the demo around CC-learned params (avoid PC),
and include the learned CC map in the prompt.

---

## 3. Sonicake Pocket Master — capable per community map, but needs verification

**Update (2026-12-15):** the owner's copy of the manual (firmware V1.3.0) has a "MIDI LIST":
CC 1 = preset (1–50 P01–P50, 51–100 F01–F50), CC 6/7 master/preset volume 0–100, CC 22–25 bank
and preset −/+, CC 43–51 modules on/off (64–127 on), 58 tuner, 59–67 looper, 92–95 drums. It lists
no tap tempo or scenes (the community CC26 / CC80–85), no MIDI channel and no MIDI port. The editor's
"Known gear" has it (`web/editor/app/known_gear.nim`).

**Verdict: reported to support per-block control via a community CC map, not just PC — but I could
not verify the official MIDI chart from the manual (the PDF is image/stream-encoded; search found no
MIDI section text). Treat as *probably capable, unverified*.**

- Prior iCap'n SPEC §3c records a community map: **CC1 = preset, CC43–51 = blocks, CC26 = tap,
  CC80–85 = scenes/stomps; USB-MIDI only on firmware ≥ 1.3.3.** A sibling product (Sonicake "Pocket
  Control") is a BT/USB-host MIDI foot controller, confirming the ecosystem speaks MIDI.
- A community ESP32 project drives a Pocket Master over **Bluetooth MIDI** (and notes it forgets the
  BT pairing on each boot — a reliability wrinkle for a demo).

**Pros:** cheap, *static* CC map (nice for a reproducible demo — the map is a fixed table, not
MIDI-Learn). **Cons:** need to buy/borrow one; verify the CC map against the real unit + firmware
≥ 1.3.3; BT-MIDI pairing flakiness. **Candidate only if a cheap fixed-map hardware demo is wanted and
someone verifies the chart.** *(Needs user/pedal: confirm firmware version + CC map on a real unit.)*

---

## 4. Donner Pocket X — NOT viable on stock firmware

**Verdict: stock firmware has NO MIDI (USB-C is data/charge only). MIDI reportedly exists only via a
community custom firmware ("OpenPocket"-type), which I could not locate/verify in this pass.**

- iCap'n SPEC §3c already flags this: "stock firmware has NO MIDI; MIDI exists only via community CFW
  (PC=preset, CC=blocks)." My search for "OpenPocket" returned nothing concrete (only unrelated MIDI
  Captain / Morningstar results).

**Do not use for the demo.** Requires flashing unverified CFW just to get MIDI; too much risk/effort
for a de-risking demo, and the CFW's map is unverified.

---

## 5. Recommendation

**Primary demo target: Line 6 Helix (HX / Stadium Native).**
- Fully supports independent per-block bypass + per-parameter control (MIDI Learn) + native snapshots
  + feedback (sends PC/CC). Covers 100% of the demo prompt and the eval set.
- The user already owns it (Mac) — zero purchase, immediate iteration.
- **Yes, a custom patch + CC map in the prompt is needed** (Helix has no fixed factory per-block CC
  table; we MIDI-Learn our own clean CCs). This is desirable: we author a tidy, documented CC map
  that becomes the Helix entry in the device DB, and the prompt/DB supplies it to the model. Build one
  "iCap'n demo" preset once; reuse forever.
- Keep **Overloud TH-U** as a software backup (per-param MIDI Learn; avoid PC). Keep **Sonicake
  Pocket Master** as the "cheap fixed-map hardware" option *if* its CC chart is verified on a real
  unit. **Drop Donner Pocket X** (no stock MIDI).

### Device-DB implication
Helix's "we choose the CCs" model is actually the cleanest device-DB shape: the DB entry is just our
authored map `{effect → {bypass CC, params:[{name, CC, min/max}]}}` on ch2, amps → amp-block bypass
CCs (radio enforced controller-side), snapshots → CC69 if we want host snapshots too. The schema's
`bindings` block (see `dsl/schema.md`) is exactly this table — so the demo encoding doubles as the
first device-DB entry.

---

## Open items needing the user or hardware
1. **Build the Helix demo preset** and capture the MIDI-Learned CC map (needs the user's Helix). Until
   then, `dsl/examples/demo-pedal.json` (and its v0.2 original, `dsl/engine/trees/`) use a *plausible placeholder* CC map. (The document has one gear, the Helix on
   channel 2: a toggle per block, each block's knobs; the amp choice is a list on the Pedal turning one
   amp block on at a time.)
2. If Sonicake is wanted: verify firmware ≥ 1.3.3 and the CC43–51 block map on a real unit.
3. Confirm which effects in the demo map to which Helix block types (e.g. "tube screamer" → which
   drive model; "big muff" → which fuzz) — a curation/"sounds-like" question for the device DB.

## Sources
- Line 6 Helix Stadium MIDI implementation: <https://manuals.line6.com/en/helix-stadium/live/midi>
- Helix block-bypass via MIDI Learn / 0-127 toggling (forum):
  <https://line6.com/support/topic/70172-midi-bypass-block-control-changes-via-setlistmaker/>
- Overloud/Slate TH-U MIDI Learn ("Learn global MIDI"):
  <https://support.slatedigital.com/hc/en-us/articles/360035899354-How-to-use-MIDI-CC-to-control-TH-U-Slate-Edition-parameters>
- TH-U responds to CC but not PC by default (forum): <https://www.kvraudio.com/forum/viewtopic.php?p=7999527>
- Sonicake Pocket Master manual (MIDI section not extractable from the PDF; ecosystem confirmation via
  Reverb listing for Sonicake Pocket Control): manuals.plus Sonicake manual;
  <https://reverb.com/item/99248527-sonicake-pocket-control-midi-foot-controller-wired-wireless-midi-transmission-usb-host-4-buttons-bt-rechargeable-page-turner-pedal-for-musician-live-performance-studio-transparent-black>
- Donner Pocket X no-stock-MIDI status: iCap'n SPEC §3c (prior research); no "OpenPocket" CFW located
  this pass.
