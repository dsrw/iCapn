# iCap'n v1 — Design & Behavioral Spec

**Status:** **FROZEN for the P1 clean-room build (2026-12-07).** This is the handoff package for
the first implementation pass. Minor tweaks are expected once we test on real hardware; those get
queued, not blocked on. Supersedes v0.1/v0.2 drafts (scope expanded significantly this revision).

**What this is:** a from-scratch, MIT-licensed, **Nim** firmware for the PaintAudio MIDI
Captain, replacing MIDI Captain MAX. Designed to generalize to **all PaintAudio MIDI
controllers** and to be a **reasonable starting point for DIY controllers** (an RP2040 + some
switches). MAX stays on the user's device until iCap'n v1 reaches wired parity.

> **Legend:** **CALL** = a decision I made (override freely). **OPEN** = a question for you.
> **TBD-HW** = a hardware fact to confirm on the device.

---

## 0. Scope (v1 vs v2) — set 2026-12-07

**v1 = the Captain, doing as much as we can — wired USB *and* basic 2.4 GHz wireless to the
user's existing Mate.**
- Captain only (we do **not** rewrite the Mate in v1). Transports: the Captain's own
  **USB-MIDI**, the **LC12S 2.4 GHz radio** talking to the user's current Mate (exactly as
  MAX + our palette-leds mod do today), and **5-pin DIN** if the hardware has it (TBD-HW).
- Everything else we've discussed: per-control modes, **pad/MPK emulation**, full **LVGL**
  on-device setup UI, first-run picker, canned gear presets, palette + local + host feedback,
  expression de-chunk, live config + JSON.
- **Multi-controller ready:** board abstraction so it targets any PaintAudio model and DIY
  boards. We spec what we can now; fill in other models when someone with the hardware can
  run the probe action (§12b).
- **DIY demo controller** as part of the official release (§13b).

**v2 = *robust* wireless + custom Mate firmware.** TDD/slotting + framing/seq/CRC/ARQ reliable
radio, Captain↔Mate and Mate↔Mate, Mate firmware rewritten in Nim — making the link reliable
for non-idempotent data (MIDI notes). v1 keeps the *existing, unmodified* Mate bridge. (The
"reliable radio" section of [[icaptain-firmware-idea]].)

> **CALL (corrected per user 2026-12-07):** v1 **does** support the current Mate. The
> Captain-side job is small: on boot drive CS=GP4/SET=GP5, write the LC12S config frame at
> 9600 (ID=8, dB=6, net 0x1133, ch 0x64, baudcode 5, pktlen 0x12), then run UART GP16/17 at
> **31250** and treat it as a MIDI port (in + out), merged with USB. **All the reliability
> (spread-retransmit, self-heal, resync ping) stays on the Mate bridge — unchanged.** This is
> reimplementing our own `wireless.py` constants + the Captain-facing radio bring-up, which are
> hardware facts, not new protocol work. (Whether to run USB and air concurrently or prefer one
> when wired is a small behavior choice — default: both active, merged.)

---

## 1. Clean-room discipline

This is the **dirty-room** doc (written by an agent that has read MAX's `code.py`): it
describes *behavior*, *your own designs*, and *hardware facts* — never MAX's source
expression. The **clean-room** implementer (fresh agent, never sees `code.py`) builds from
this alone. Do not paste/paraphrase `code.py` into this doc. Protocols and pin maps are
facts, not copyrightable.

---

## 2. Architecture

### 2a. Core model

- **Per-control configuration** (not global modes). Each switch, the encoder (rotary +
  push), and each expression input is configured independently and can use a different
  feedback world simultaneously.
- **Three feedback worlds**, selectable per control:

| World | LED state owned by | Logic owned by | Notes |
|---|---|---|---|
| **palette** (host/MIDI) | host, incoming MIDI → palette index | host | today's palette mode |
| **local** (auto) | device, from the control's own send-state | device | "regular toggle owns its LED" |
| **pad** (MPK-style) | host, via the emulated pad protocol | host | §4a; colors from the host "for free" |

- **Config is data** (JSON on the USB drive), editable on-device (encoder + LVGL UI) and by
  mounting the drive. A **first-run picker** seeds defaults (§3b).

### 2b. Board abstraction (multi-controller + DIY) — **new, central to v1**

The firmware must not hardcode the STD10. A **board descriptor** defines the hardware:

```
Board:
  name            : string
  switches        : [gpio, ...]          # count defines switch count
  leds:
    pin           : gpio
    per_switch    : int                  # NeoPixels per switch (STD10 = 3)
    order         : [pixel indices...]   # mapping switch -> its pixels
  encoder         : {a, b, push} | none
  expression      : [adc_pin, ...] | none
  display         : {driver, spi pins, w, h} | none   # none => HEADLESS
  battery_adc     : gpio | none
  din             : {tx, rx, baud} | none
  radio           : {uart_tx, uart_rx, cs, set} | none # USED in v1 (talks to current Mate)
```

> **CALL:** The board descriptor is a compile-time Nim `const` per known model, **overridable
> by an optional `board.json`** on the drive (so a DIY builder can describe their wiring
> without recompiling). Known descriptors ship for the STD10 (fully, from our probe) and as
> stubs for other PaintAudio models (filled via the probe action when hardware is available).

**Headless mode:** when `display == none`, there is no LVGL UI; the device is **JSON-config
only** (edit files on the drive). Everything else (switches→MIDI, LEDs, palette/local/pad
feedback) works. This is the DIY "RP2040 + 2×4 + switches" path.

### 2c. USB cold-boot caveat (carry-over, test gate)

CircuitPython 7.3.1's USB-attach-at-boot wedged the macOS USB controller when booting with
VBUS present. That was CP-specific; a bare-metal Nim/TinyUSB stack is a clean reimplementation
and may not reproduce it — but **verify boots-plugged is clean** before trusting it, and never
ship host-locking reset behavior. Test gate, not a design blocker.

---

## 3. Config model

### 3a. Files
- **`system.json`** — global/system settings (§6) + routing (§5).
- **`controls.json`** — array of every control, each self-contained (§4).
- **`palette.json`** — the color palette (§7).
- **`board.json`** — optional board descriptor override (§2b).
- **`presets/*.json`** — read-only bundled gear presets (§3c), copied into `controls.json`
  when chosen. *(As built: none, §3c.)*

JSON conventions mirror enu: `snake_case` keys, colors as `"RRGGBB"` strings, round-trips
cleanly, unknown keys preserved where practical for forward-compat.

> **CALL:** Consolidated files, not one-per-control (FAT-friendly, atomic save, easy backup).
> Single-control **export/import** is a UI action reading/writing a slice of `controls.json`.
> *(You accepted this — Q2.)*

### 3b. First-run default picker
On first boot with no `controls.json`, show a **"Pick a starting point"** selector; the
choice only *seeds* defaults, all editable after.

> **CALL — profiles:** **Palette (host-driven)** [default] · **Simple/local** · **Pad
> (MPK)** · **Gear preset ▸** (submenu, §3c). On a headless board the picker is skipped;
> it falls back to the Palette profile (or whatever `controls.json`/`board.json` provide).

Re-run later via **System → Load preset** (confirm before overwrite). *(Now Setup → Rig → New rig:
`FIRMWARE-CHANGES.md` 56. No first-boot picker was built: a fresh pedal starts on the Clovis rig.)*

### 3c. Canned gear presets (Q7)
A preset = named bundle of per-control defaults (CC/PC map + suggested colors). Candidates,
with sources to verify at build time:

| Preset | Basis | Notes |
|---|---|---|
| **Loopy generic** | our design | sensible CC map for Loopy Pro |
| **Clovis Comet** | user's live rig | top CC1–5 / bottom CC20–24 **ch1 (send + feedback on the same channel)**, the exact palette |
| **Line 6 Helix / HX** | documented | PC=preset, CC69 snapshots (0,1,2…,8=next,9=prev), block-bypass CC (0–63 off / 64–127 on) |
| **Kemper** | documented (mirrors MAX's KPP modes) | PC=rig (Browse, ≤128), Bank-Select+PC for performances, effect-slot CCs |
| **Sonicake Pocket Master** | community CC map | CC1=preset, CC43–51 blocks, CC26 tap, CC80–85 scenes/stomps; USB-MIDI only on fw ≥1.3.3 |
| **Donner Pocket X** | ⚠️ conditional | **stock firmware has NO MIDI** (USB-C data/charge only); MIDI exists only via community *OpenPocket* CFW (PC=preset, CC=blocks). Ship the preset but label it "requires OpenPocket." |

> *(As built: no gear presets. New rig starts from the factory rig (Clovis), and rigs are
> kept on the pedal (Rig > Save rig, Load rig) or in the editor: `FIRMWARE-CHANGES.md` 59.)*
>
> **CALL:** Ship Loopy-generic + Clovis at launch; add Helix/HX + Kemper + Sonicake as we
> verify each against its manual; Donner flagged conditional. "Look at what SuperMode ships"
> → mirror its popular modes (Kemper/KPP is the main one). Presets are content, not
> architecture — not a build blocker.

---

## 4. Control model

### 4a. Switches

```
name            : string                 # default "1".."N"
send_mode       : momentary | toggle | pad | disabled   # UI label: "Mode"
  # momentary: on-edge -> "on", off-edge -> "off"
  # toggle:    each press flips on<->off; release ignored
  # pad:       emulates a pad on the chosen controller (see Pad emulation below)
  # disabled:  sends nothing
channel         : default | 1..16
cc              : 0..127 | custom
  on_messages   : [ MidiMsg, ... ]        # when cc == custom
  off_messages  : [ MidiMsg, ... ]

feedback_mode   : auto | midi | disabled   # pad feedback is implicit when send_mode = pad
  # auto:     LED from the control's own send-state (local, no host round-trip)
  # midi:     LED (+ state, on a toggle) from incoming MIDI — see the feedback CALL below
  # disabled: LED off
  on_color      : palette index           # CC value 127 maps here (feedback != disabled)
  off_color     : palette index           # CC value 0 maps here
```

> **CALL:** `send_mode` and `feedback_mode` are **independent axes** (collapses to the simple
> cases via presets).
>
> **CALL — no `color_source` mode (dropped 2026-12-07).** "palette" subsumes the old "on_off"
> case, so there is ONE unified value→color rule for `feedback_mode: midi` — an incoming CC
> *value V* lights the LED as:
> - **V == 0 → `off_color`** and **V == 127 → `on_color`** (the per-switch 2-state colors, so the
>   simple "host sends 0/127" workflow still works with the device supplying dim/bright), and
> - **1 ≤ V ≤ 126 → `palette[V]`** (any palette color directly).
>
> So **0 and 127 are reserved sentinels and the palette is indices 1–126** (§7). `auto` feedback
> uses `on_color`/`off_color` from the control's own on/off state.

> **CALL — `feedback_mode`, unified across controls (2026-12-07; replaced the short-lived
> "follow host"):** every control exposes `feedback_mode`:
> - **LED controls (switches):** `auto | midi | disabled`.
> - **no-LED controls** (rotary encoder, encoder push, expression): `midi | disabled` (no `auto`),
>   and shown **only where there's something to sync** — the **absolute** encoder and any **toggle**
>   (push/exp). Hidden for relative / momentary-push / continuous.
> - **`auto`** (LED only): LED reflects the control's own state; ignores incoming MIDI. **Kept for
>   momentary LED switches too** (hold-effects + local press confirmation when the host doesn't
>   echo — decided 2026-12-07).
> - **`disabled`:** nothing.
> - **`midi`:** listen on the control's CC. **0 → off / 127 → on** sets **LED + state** on an LED
>   toggle, **just the state** on a no-LED toggle, and **the value** on the absolute encoder. A
>   value **1–126** only **sets the LED color** (`palette[V]`) on LED controls and **never touches
>   state**; it does nothing on no-LED controls.
>
> **Color** (`on_color`/`off_color`) stays **switch-only**; no-LED controls carry only `feedback_mode`.

**Pad emulation (the research outcome):**

> **CALL (confirmed by the user 2026-12-07):** **Emulate the Akai MPK Mini (the "MPK Mini 2"
> protocol Loopy speaks).** The user drives pad colors from Loopy today: set Loopy's device
> type to "MPK Mini 2", map a pad to a button, and the MPK Mini 4's pad follows the button
> color (incl. a custom off/orange/blue 3-color SEL). Ideal target because it's a *proven,
> Loopy-native* workflow — Loopy's "Special Hardware Support" list coordinates pad colors for
> it automatically ("colors for free"); generic devices get on/off only. Akai pad-LED style:
> Note On where **velocity = color** (fixed palette), possibly **channel = behavior**
> (solid/blink/pulse), like the APC family. Exact color→velocity palette **captured at build
> time** (monitor what Loopy sends to the MPK, or sweep the Mini 4 on a Mac). Launchpad stays
> an *optional future personality* for **grid-shaped boards** (clip-launching), keyed to board
> topology — not a foot controller (Q-pad2).

When `send_mode == pad`, that switch's CC/custom/color config is **suppressed** — the pad
owns triggering and the host owns color via the MPK protocol. Pad-switch config is just:

```
name    : string           # for our UI / event log only
pad     : {bank, index}     # which MPK pad (bank A/B + pad 1..8) this switch maps to
```

The **pad picker** is a lineart MPK pad view (2×4 pads, bank A/B toggle = 16 addresses);
rotate to move the highlight, click to assign. It opens on the switch's current pad; pads used by
*other* pad-switches show blue ("used") — no green cursor, no legend text.

> **CALL — pad defaults & "always assigned" (2026-12-07):** entering pad mode **always assigns a
> pad** — there is no "pad mode with no pad" state. Default map when switches become pads:
> **sw 1–4 → pads 1–4** (matching), **sw 6–9 → pads 5–8**, and **sw 5 & sw 10 → the first
> unassigned bank-A pad**, or if none is free, the physically-closest (**pad 4** / **pad 8**).
> Setting a single switch to pad mode takes the first free pad. Several switches may share a pad. We present as
an MPK Mini on the iCap'n USB-MIDI port and accept the host's pad-color messages. **No USB
VID/PID/name spoofing** (trademark/ethics) — the user selects "MPK Mini 2" as the device type
in their software (exactly what the user already does in Loopy).

**`MidiMsg`** (v1): `cc`, `program_change`, `note` (`{type, channel?, data1, data2?}`).
On/off send values default 127/0. **SysEx sends deferred** (Q6 = defer).

### 4b. Encoder — rotary
```
name, mode: absolute|relative, channel, cc, range:[min,max](def 0..127), init(def 64),
            feedback_mode: midi|disabled (absolute only)
```
- **absolute** shows range/init and **`feedback_mode: midi|disabled`** (midi → incoming MIDI on its
  CC sets the value, so the knob tracks the host). **relative** shows neither. No color / no `auto`
  (no LED on the encoder). *(2026-12-07: dropped the `disabled` mode — "only absolute and relative".)*
> **CALL:** relative encoding defaults to **two's-complement** (0x01=+1 … 0x7F=−1) as a
> placeholder; we'll **capture the real convention off your MPK Mini 4** (your offer) and set
> it to match. (Q8)

### 4c. Encoder — push
`momentary | toggle | disabled`. **No color / no `auto`** (no LED); **`feedback_mode: midi|disabled`**
appears only in **toggle** mode (midi → incoming MIDI flips the state). **Hold is reserved** —
holding the encoder the default hold time **always enters setup**, so push has no hold action. On
the main screen a momentary push fires **ON then OFF on release (click-up)**, so a hold-to-setup
never emits a push MIDI event (§9c).

### 4d. Expression inputs
```
name, mode: continuous|momentary|toggle|disabled, channel, cc, cal_min, cal_max, feedback_mode: midi|disabled (toggle only)
```
- **continuous:** calibrated position → 0..127.
- **momentary/toggle:** footswitch in the jack; crossing a threshold = press/release.
- **toggle** adds **`feedback_mode: midi|disabled`** (midi → incoming MIDI flips the state). No color / no `auto`.
- **One control per jack.** No evidence the Captain's TRS exp jack takes a **dual-button /
  two-button footswitch** (the manual only describes an expression pedal, wiper on ring; the one
  "2-button" input found is a *different* third-party box). v1 treats each jack as a single
  expression pedal **or** a single momentary/toggle switch (the coconut) — never two buttons.
  (2026-12-07; revisit only if PaintAudio docs prove otherwise.)

> **CALL — de-chunk (the coconut button, must work in v1):** momentary/toggle use
> **hysteresis** (`on ≥ EXP_ON_PCT`, `off ≤ EXP_OFF_PCT`), suppress intermediate values, emit a
> single clean 127 up / 0 down. This fixes the chunky transition MIDI. **Calibration:** fields
> exist; default to full-range (you have no expression pedal to test — Q5), tunable later via
> UI. Getting the coconut (a switch in the exp jack) clean is the v1 requirement; continuous
> pedal calibration can be refined when you have one.

---

## 5. MIDI routing (v1 = minimal)

Ports in v1: **USB**, **air** (LC12S ↔ the user's current Mate), **DIN** (if present, TBD-HW).

> **CALL — a small, high-value routing set (your point 2):**
> - **USB + air are merged both directions** (like today): incoming on either drives feedback;
>   sends go out both. The Mate bridge paces/retransmits the air side.
> - `thru_usb` — echo incoming USB-MIDI back out USB (MIDI-thru / soft-thru). Default **off**.
> - `thru_din` ↔ `usb` (if DIN present) — pass between DIN and USB. Default **off**.
>
> That's it for v1. The full source→dest matrix / channel-remap is v2. *(You OK'd a simple
> version; this is it — matches "whether or not we echo incoming MIDI.")*

---

## 6. System settings (`system.json`)
- `default_channel` (1..16) — resolves per-control `channel: default`. *(lives under **MIDI**.)*
- `palette` → `palette.json`.
- `show_state` (def off) — one toggle; the main-screen MAX-style switch bars + enc/exp row (§9a).
- `battery_charging` (def **off**) — surfaced as **"Charge battery"** under **System**. Enabling
  pops a confirm: only turn on with **NiMH rechargeable** cells installed (charging
  alkaline/non-rechargeable can leak or rupture). **TBD-HW** whether the charge circuit is
  firmware-controllable (§12).
- `show_battery` (def on, toggle lives under **Display** only) · `show_event_log` (def on).
  *(Setup-prompt hint is now always shown — its toggle was dropped. The separate **Power** screen
  was removed 2026-12-07.)*
- `encoder_sets_brightness` (def off) → if off: single `brightness`; if on: `max_brightness` + `min_brightness`.
- `screen_brightness` — **TBD-HW** (§12); only if backlight is controllable.

---

## 7. Palette / LEDs
> **CALL:** palette order reversed — **0 = off (black), dim colors from 1, bright after**.
- **The palette index IS the CC value that selects the color** (§4a). In `midi` feedback,
  sending a switch its CC with value *V* in **1–126** lights it `palette[V]`; **V=0 → `off_color`,
  V=127 → `on_color`**. So **0 and 127 are reserved** and the palette holds **126 entries,
  indices 1–126** — the hard cap.
- **Palette view** = a grid of swatches, each labeled with its index / CC value, + a **＋** tile
  to append (hidden at 126). **Color pickers** (choosing a switch's on/off color) show the same
  swatches but **no numbers** — just colors.
- Off colors need component ≥ ~`0x04` to be visible (hardware floor).
- Brightness scaling (dim/bright, dark-stage) applied over palette color (§6).
- 3 NeoPixels/switch: v1 lights all 3 the same; per-pixel effects = later.

---

## 8. UI — navigation
Encoder is a **MIDI control** on the main screen and the **navigator** in setup.

| Gesture | Main screen | In setup |
|---|---|---|
| Rotate | encoder's MIDI (if rotary enabled) | move selection / change value |
| Click | encoder-push's MIDI (if enabled) | enter / toggle |
| Hold | **enter setup** (2 s) | **back / up** (1 s; top setup screen = **exit setup**) |

> **CALL:** vertical **list** menus (not coverflow). **Two hold durations (2026-12-07):
> enter-setup = 2 s (`HOLD_MS`), back/up = 1 s (`HOLD_BACK_MS`)** (§10). An on-screen ring shows
> the countdown after ~200 ms. The "Hold to go back" / "Hold for setup" hint is always shown.

---

## 9. UI — screens (LVGL)

### 9a. Main (240×240)
```
┌────────────────────────────┐
│ Clovis            [▮▮▮▯] ⚡ │  name (L) · battery + charge bolt (R)
│  12:01  CC5=127  SEL       │  scrolling event/MIDI log (newest bottom)
│  12:01  ch1 CC25=1  VERB   │
│  12:02  CC24=127  NUT      │
│  Hold for setup            │  hint (dim), always shown
└────────────────────────────┘
```
- Log **fills from the top** and reserves the hint line's space (the newest line is never hidden).
- **The whole top bar hides when `show_battery` is off** (its only job on main is the battery;
  the name alone doesn't justify it) → the log takes the full 240 px height. Setup screens always
  keep their header (the title is needed to navigate).
- **`show_state` (off by default)** adds, MAX-style, with switch names hugging the physical edges.
  Top-to-bottom order: **top switch bar** (1–5) · **encoder/expression row** (encoder, exp,
  coconut + the **battery meter**, right-aligned) · **event log** (fills the middle) · **"Hold for
  setup" hint** · **bottom switch bar** (6–10). When on the **header bar is suppressed** so the
  top names reach the top edge.
  - **Cell coloring:** **off** = switch name in its **bright on-color** on a dark cell; **on** =
    cell filled with the **on-color**, text in the **off-color** (trying off-color before black).
  - One toggle — replaced the old three separate state flags; the setup-prompt hint is now always
    shown.

### 9b. Setup top level (list)
`Controls · MIDI · Display · Palette · System`  (hold exits setup)
*(Now `Rig · MIDI · Display · System`: Rig holds the rig's settings, Controls and Palette among them;
the others are the pedal's own. `FIRMWARE-CHANGES.md` 56.)*

### 9c. Controls — direct manipulation
"Press a switch, move a pedal, or turn/press the encoder to set it up. Hold to go back."
**Acting on any control opens its editor:** press a switch, **rotate** the encoder (→ rotary
editor), **click** the encoder (→ push editor), or **move a pedal** (→ expression editor). The
encoder opens its editor on **click, not hold**, so a hold still means **back**.
> **CALL — MIDI vs. the setup gesture (2026-12-07):** the encoder push triggers on **release**
> (click-up); a momentary push therefore sends **ON then immediately OFF** on release. This keeps a
> hold-to-setup from ever emitting a push MIDI event. (Chosen over sending on press-down and
> tolerating a stray ON/OFF every time setup is entered.)

### 9d–f. Editors
Switch / encoder / expression editors (fields from §4) as lists; `custom` CC opens a
message-list editor; `send_mode=pad` opens the **lineart MPK pad picker** (§4a).
MIDI / Display / System = lists of their settings. **Name** fields open an on-screen
keyboard (§9g). **Palette** opens the swatch grid (§7); clicking a color opens a **color-detail**
screen (§9g); choosing a switch's on/off color opens a numberless swatch **picker**.

### 9g. UI details settled in the v0.2 browser prototype
- **Nav/edit model:** rotate = move highlight; click = enter / toggle / **start value-edit**;
  in value-edit, rotate changes the value and click confirms; **hold = back/up** (hold on main =
  enter Setup).
- **On-screen keyboard** for text: A–Z, 0–9, `- _ . space`, ⌫, ✓Done (rotate to a key, click to
  type). A **hex-only** variant (0–9 A–F) edits a color's hex with a live swatch.
- **Color-detail screen** (from the palette grid): big swatch + **Hex** (opens the hex keyboard),
  **Insert color after** (confirm; colors after it shift *up* one CC value, switch refs > i → +1),
  **Delete color** (confirm → then ask **renumber?** — *yes* removes it and colors after it shift
  *down* one, refs > i → −1 and refs == i → OFF; *no* just replaces the slot with OFF).
- **Lists auto-scroll** to keep the selection on screen, with ▲/▼ indicators; grids
  (palette / picker) window by row the same way.
- **Hold indicator:** a centered on-screen ring that closes over the countdown, with an icon
  (⚙ enter-setup on main, ↩ back elsewhere). Appears after **~200 ms** so a normal click never
  flashes it.

### 9h. Still stubbed in the prototype (behavior TBD)
custom-message editor (`cc=custom`), simplistic name commit, the gear-preset submenu, factory
reset, and the three state-overlay toggles don't yet redraw the main screen.

---

## 10. Timing & constants (v1)
`HOLD_MS=2000` (enter setup) · `HOLD_BACK_MS=1000` (back/up) · `HOLD_SHOW_DELAY=200` ·
`EXP_ON_PCT=90` / `EXP_OFF_PCT=10` · switch→send < 10 ms ·
resync "ready" ping kept (**CC119 ch16 val 127**) so Loopy resync still fires.

---

## 11. Coding conventions (mirror enu, not its deps)
Reference [enu](https://github.com/dsrw/enu) (`CLAUDE.md`, `src/models/`).
- `snake_case` procs/vars/fields (even over camelCase stdlib), `SCREAMING_SNAKE_CASE`
  consts/enums, `PascalCase` types; `self`-receiver procs; `*` exports; `##` docs.
- `results`-style `Result[T,E]`; avoid exceptions on the hot path.
- `to_json_hook`/`from_json_hook` serialization with a **lightweight MCU JSON lib** — NOT
  enu's desktop deps (`chroma`/`jsony`/`chronicles`/`godot`).
- Small focused modules like enu's `models/*`, `ui/*`.

---

## 12. Hardware research (parallel; you cleared probing — point 3)

### 12a. Unknowns to resolve (careful, read-only first; do NOT risk bricking)
1. **Screen backlight control** — likely a dedicated (often PWM) GPIO; find the pin, PWM-dim.
2. **Battery charge enable/disable** — likely a GPIO to the charger IC, or not controllable.
3. Remaining **TBD-HW** pins (switches 2–10, encoder, expression ADC, battery ADC, whether a
   physical **DIN** jack exists vs the radio-only UART).

Method: identify from OEM hardware reference + careful continuity/scope probing on the user's
unit. Disassembly only as a last resort (user's call). Wire `screen_brightness` /
`battery_charging` to real control if found; stub (no-op + note) if not.

### 12b. Hardware probe / dump action (shipped feature — your idea)
A built-in mode that reports detected hardware (GPIO states as switches are pressed, LED
count, display presence, ADC channels) over USB serial, producing a **candidate
`board.json`**. Serves two purposes: (a) lets us add other PaintAudio models when someone with
the hardware runs it; (b) helps DIY builders describe their wiring. Read-only; no writes.

### 12c. Confirmed facts (read-only USB inspection, 2026-12-07 — user's unit, in USB-setup mode)
- **MCU/board:** the STD10 runs a **stock Raspberry Pi Pico (RP2040)** module — `boot_out.txt`
  reports `Board ID: raspberry_pi_pico`, so a **standard Pico pinout + 2 MB flash** is the baseline
  board target (good for the picostdlib/piconim build). OEM stack today = **CircuitPython 7.3.1**.
- **"USB setup mode"** = hold a switch at boot → the config filesystem mounts as a FAT volume named
  **`MIDICAPTAIN`**; a normal boot hides the drive. iCap'n can offer a similar **hold-to-mount
  config drive** affordance (TBD, nice-to-have).
- OEM ships **per-model config files** (duo2 / mini6 / nano4 / one1) beside the STD config —
  confirming the real product family the **board abstraction** (§2b) should enumerate.
- *(Clean-room: ONLY these non-code facts were read — `boot_out.txt` + a directory listing. MAX's
  `code.py` / `boot.py` / `lib` / `core` were **not** opened and must **not** be handed to the
  implementer.)*

---

## 13. Phasing / milestones

### 13a. Build phases
| Phase | Deliverable |
|---|---|
| **P0 — Align (now)** | this doc converged; pad target confirmed |
| **P1 — UI prototype** | interactive **240×240 LVGL-styled browser mock** (encoder rotate/click/hold + 10 switches + 2 exp + battery), every screen/flow, incl. pad picker. Iterate until it feels right; doubles as the visual spec. |
| **P2 — Freeze handoff package** | SPEC + UI mock + JSON schemas + board descriptors + hardware/pin facts + enu-style guide + acceptance tests |
| **P3 — Clean-room build (Nim)** | fresh agent implements. **M1** boot+display+log+board-abstraction · **M2** switches→USB-MIDI + palette/local feedback (parity w/ Clovis, wired) · **M3** LVGL setup UI + JSON persist · **M4** encoder/expression + de-chunk · **M5** pad/Launchpad emulation · **M6** first-run picker + presets + probe action · **M7** headless/DIY path |
| **P4 — Verify** | user + me on real hardware vs acceptance tests |

### 13b. DIY demo controller (part of the official release)
A very inexpensive reference build: **RP2040 + a handful of switches** (headless, or a cheap
ST7789 if we want the UI), running iCap'n via a `board.json`. Not meant to be robust — a
**good starting point** for someone who can source/print a better enclosure. Validates the
board abstraction and the headless path. Design when the Captain is solid (gate: don't go deep
until there's interest, per you).

---

## 14. Runtime UI library — **LVGL for v1** (changed from v0.1)

> **CALL (updated):** You want a nice UI, so **v1 targets LVGL** (C library, well-trodden on
> RP2040 + ST7789 with a small partial-render draw buffer to fit 264 KB RAM). Nim reaches it
> via C FFI (`importc`) — LVGL is built for C embedding; we hand-write the thin bindings we
> need (no full Nim LVGL binding exists; we wrap only the widgets v1 uses: label, list, bar,
> arc/led, image for the pad lineart). The browser prototype is built to **look and behave like
> LVGL's default theme** and uses its widget vocabulary so it translates directly.

Headless boards simply omit LVGL.

---

## 15. CALLS made this revision
1. **v1 = Captain: wired USB + basic wireless to the current Mate** (Captain-side LC12S bring-up; reliability stays on the unmodified Mate bridge). **v2 = robust TDD wireless + custom Mate firmware** (§0).
2. **Board abstraction + `board.json` + headless mode** — multi-controller & DIY core (§2b).
3. **Pad mode = Akai MPK Mini emulation** ("MPK Mini 2" protocol Loopy speaks; host sets pad color via Note-On velocity) — **confirmed by user** (§4a). Launchpad = optional future personality for breadth.
4. Pad-switch config = **name + MPK pad (bank+index)** via a **lineart MPK picker**; auto-assign reading-order / first-unused; no USB identity spoofing (§4a).
5. **LVGL is the v1 UI lib** (was v2); prototype mimics LVGL (§14).
6. **Minimal routing**: `thru_usb` + DIN↔USB thru toggles, default off (§5).
7. **Hardware probe/dump action** shipped; `board.json` output (§12b).
8. **DIY demo controller** in the official release (§13b).
9. Presets: ship Loopy+Clovis first; Helix/HX, Kemper, Sonicake as verified; **Donner Pocket X flagged (needs OpenPocket CFW — no stock MIDI)** (§3c).
10. Relative encoder defaults two's-complement; **capture real convention off your MPK Mini 4** (§4b).
11. Expression **calibration fields default to full-range**; **coconut de-chunk is the v1 requirement** (§4d).
12. (carried) consolidated config files, reversed palette, independent send/feedback axes, vertical menus, 2 s hold.

### 15a. Added in the 2026-12-07 UI-prototype session
13. **Project name = iCap'n** (styled like Cap'n Crunch / Cap'n Proto) (§0).
14. **No "Color mode"** — LEDs are **always palette**; palette is **indices 1–126**, with **0/127
    reserved** as the off/on CC sentinels and **entry #1 defaulting to off/black** (§7).
15. **Unified `feedback_mode`** on every control (replaced the short-lived "follow host"): LED
    controls = `auto|midi|disabled`; no-LED (encoder/push/exp) = `midi|disabled`, shown only where
    there's state/value to sync; `midi`: 0/127 → state (+LED on LED controls) / value (abs encoder),
    1–126 → LED color only. **Color (`on/off_color`) is switch-only** (§4a).
16. **Controls screen = direct manipulation** — acting on any control opens its editor; the encoder
    opens on **click** (hold = back), and a momentary push fires **ON→OFF on release** so the
    hold-to-setup never emits MIDI (§9c).
17. **Per-kind editors:** encoder = `absolute|relative` only (dropped `disabled`; no color/LED);
    expression = `continuous|momentary|toggle|disabled`; switch keeps mode / feedback / colors (§4b–4d).
18. **`show_state`** is one toggle (replaced three dead flags) — MAX-style top/bottom switch bars +
    an encoder/expression/battery row; off cell = name in on-color, on cell = on-color fill w/
    off-color text (§9a).
19. **Two hold durations:** enter-setup 2 s, back/up 1 s (§8/§10).
20. **Power screen removed.** `show_battery` lives on **Display** only; **"Charge battery"** moves
    to **System**, default **off**, behind a **NiMH-only confirm** dialog (§6).
21. **"Send" → "Mode"**; **pad is not a feedback mode** (implicit when `send_mode=pad`); pad mode is
    **always assigned** a pad (reading-order / first-unused defaults); pad picker cleaned up (no
    green cursor / legend; used pads stay blue) (§4a).
22. **Expression jack = one control** (a pedal *or* one momentary/toggle switch). No evidence the
    Captain's TRS jack takes a **dual / two-button** footswitch → unsupported in v1 (§4d).
23. **Feedback uses the control's own channel** — the old MAX **ch16 feedback** was dropped with
    palette mode. One `channel` per control (send + any `midi` feedback on it); no separate
    feedback channel. A per-control `feedback_channel` may be added later but is **out of scope for
    v1** (2026-12-07). *(The CC119-ch16 Loopy **resync ping** in §10 is a separate feature and
    stays.)*

## 16. OPEN questions
- **Q-pad:** RESOLVED — **MPK Mini** (user confirmed Loopy drives MPK pad colors today).
- **Q-pad2:** RESOLVED — pad controllers split into **grid launchers** (Launchpad/APC: the
  8×8 grid *is* the point — clip/scene launching; needs the whole grid) and **independent pad
  banks** (MPK/LPD8: N standalone colored buttons). A foot controller is the latter, so **MPK
  is the right fit**; a "5×2 Launchpad" is worst-of-both (software treats it as a grid it can't
  usefully be, and Loopy won't coordinate colors for a user-mode Launchpad). Launchpad stays
  the target for a future **grid-shaped DIY board** → support both eventually, keyed to **board
  topology** (independent/foot → MPK, grid → Launchpad).
- **Q-wifi:** RESOLVED — v1 **supports the current Mate** (basic wireless, like MAX); only the
  robust TDD link + custom Mate firmware waits for v2.
- **Q4 (overlays):** RESOLVED — the `show_state` layout (§9a), settled in the browser prototype.
- **Q8 (encoder):** PARTIAL — user confirmed the **MPK Mini 4 knobs run in relative mode** (not
  absolute), so iCap'n's relative decoder must match it. The **exact byte convention** (two's-
  complement vs signed-bit vs binary-offset) still needs a capture; two's-complement is the
  placeholder (§4b).
- **Q-HW-backlight:** OPEN (needs the probe) — which GPIO drives the **screen backlight** (for
  PWM dimming). Until found, `screen_brightness` is declared-but-unwired behind the board
  abstraction (§12).
- **Q-HW-charge:** OPEN (needs the probe) — which GPIO (if any) enables **battery charging**.
  Until found, "Charge battery" is declared-but-unwired (§12). **These two are the only v1
  features gated on the probe** — see §12 and the sequencing note below.
- **Q-pad-colors:** OPEN — capture the exact **MPK color → Note-On velocity** map on the user's
  unit, to seed the palette→pad-color translation (§4a).
- (resolved this round: Q2 consolidated ✓ · Q3 routing→minimal thru ✓ · Q5 expression→coconut
  focus, cal defaulted ✓ · Q6 SysEx→defer ✓ · Q7 presets→list above ✓ · Q9 hardware probe→
  cleared ✓ · Q4 overlays→`show_state` ✓ · v1/v2 scope ✓ · LVGL ✓)

> **SEQUENCING (2026-12-07, pending user confirm):** the hardware probe does **not gate handoff** —
> it needs the user's Captain + live supervision (brick risk), so it's a **joint** hardware-in-the-
> loop session, and the clean-room implementer shouldn't need it. Order: (1) freeze this SPEC;
> (2) user's UI deep pass → freeze the prototype; (3) kick off the clean-room Nim build from the
> frozen spec — it **builds** the read-only-first probe/dump action, with backlight + charge-enable
> declared-but-unwired; (4) joint probe on the user's unit to find those pins (+ OEM docs;
> disassembly last resort), wired via `board.json`.
>
> **Pending UI nit (for the user's deep pass, not yet fixed):** System menu — move **"About iCap'n"**
> to the **bottom** (below Hardware probe), make it **non-selectable**, and have rotate-up off
> Hardware probe wrap to **Charge battery** (skipping About).
```
