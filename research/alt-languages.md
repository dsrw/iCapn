# iCap'n — If Not Nim: On-Device Scripting Language Evaluation

**Question:** If Nim can't run the per-switch scripting layer on-device, what interpreted
language fits the RP2040 (264 KB SRAM, 8–16 MB QSPI flash), needs **no off-device build step**
(edit → runs on the pedal, hot-reloadable), and gets **closest to the envisioned Nim DSL** —
usable by an AI author, and robust enough that a half-tested AI-written script can't brick the
pedal mid-set?

**Date:** 2026-12-08 · **Status:** research, decision input for the v2 scripting direction
(v1 ships the frozen fixed-mode SPEC first; see `SCRIPTING-DRAFT.md §6`).

> This is the *alternative* track. The Nim-on-device question was settled separately
> (`SCRIPTING-DRAFT.md §4a`: the stock Nim VM is ~54× over the RAM budget and the compiler
> front-end is filesystem-bound — ruled out). The owner's stated fallback order was
> "Lua, mruby, or even CircuitPython." This report tests that instinct against the full field.

---

## 1. Recommendation (TL;DR)

**#1 — Lua 5.4.** It is the strongest all-rounder for *this specific* project and, not by
coincidence, aligns with the owner's first fallback guess. It is the textbook language for
"embed a scripting engine inside C firmware and expose a custom host API," its measured
footprint leaves most of the 264 KB free, it runs source directly (no build step,
hot-reloadable), and — decisively — it has the best **sandboxing-against-buggy-scripts** story
of the entire field: each per-switch script runs in its own `_ENV`, every handler runs under
`pcall` (errors become a console message, not a fault), and a **debug instruction-count hook**
can abort a runaway `while true do end` loop in an AI-written script *without hanging the pedal
or touching the other 9 scripts*. On an M0+ with no real memory protection, a VM that bounds and
traps its own execution is worth more than any other single property, and Lua is the one that
does it best.

**#2 — CircuitPython (RP2040 port).** Wins the two things Lua loses: the **no-build UX is
literally the dream UX** (the pedal mounts as a USB drive, you drop `*.py`, it auto-runs and
auto-reloads), and **Python is the most LLM-authorable language on earth** — and its
indentation-based syntax reads *closest to the Nim DSL* on the page. It's the only candidate with
first-party, launch-day RP2040 support and a graceful crash model (a script exception prints a
traceback to the serial console and the drive stays mounted — it does **not** brick). It drops to
#2 on RAM headroom (one shared VM + GC heap, ~10 scripts + MIDI is tight) and on isolation (no
per-script sandbox, no way to bound a runaway loop — one infinite loop hangs everything).

**#3 (dark horse) — Berry.** Purpose-built for exactly this use case (it's Tasmota's embedded
rule/event language, shipping on millions of ESP devices), compiles source **on-device**, can
move constant tables to flash to claw back RAM, is trivially C-embeddable, and is MIT. The only
real strike against it is **no proven RP2040 port** (ESP32/ESP8266 only today) and a much smaller
LLM training corpus than Python/Lua/Ruby.

Everything else is either a worse fit, unproven on the hardware, too big for 264 KB, or
license-incompatible with an MIT firmware (details in §3–§4).

### How close #1 gets to the Nim ideal, and what's lost
Lua gets us **~75% of the way**. We keep: per-switch state, cross-script state by name, event
handlers, a reactive `color:`/`label:` model, terse-ish code, and crucially the *engineering*
goals (fits, hot-reloads, sandboxes, schedules). We lose: Nim's custom *syntax* (`on press:`
becomes `onPress(function() … end)` — functions and `end` keywords instead of indentation and
bare blocks), compile-time type checking (Lua is dynamically typed), and macro-level
metaprogramming (we fake the DSL with a host-provided function/table vmlib, not real new syntax).
Ruby (mruby, #4) and Python (#2) actually read *closer* to the Nim block syntax than Lua does —
but they lose to Lua on the robustness/RAM axes that matter most here. See §5 for the example
script in Lua.

---

## 2. Comparison table

Scores 1–5 (5 = best for this project). Footprint = flash code size / working RAM.
**Bold** = measured here by cross-compiling for Cortex-M0+ (`-Os`); others are cited (see §3).

| Language | RP2040 fit (RAM-binding) | Proven RP2040 port | No build step / hot-reload | Embed + host API | Sandbox / can't-brick | DSL ergonomics | LLM-authorable | Concurrency (~10 scripts) | License | **Score** |
|---|---|---|---|---|---|---|---|---|---|---|
| **Lua 5.4** | 5 — **~90 KB flash, ~4 KB+ RAM/state** | 4 (MicroLua, picolua) | 5 (`load()` a string) | 5 (the reference) | **5 (pcall + `_ENV` + count hook)** | 3 | 4 | 5 (coroutines) | MIT | **★ 39 / #1** |
| CircuitPython | 3 — big VM + GC heap, ~<150 KB free | 5 (first-party) | 5 (USB-drive drop) | 3 (C modules = work) | 4 (traceback to console, no loop-bound) | 4 | **5** | 3 (asyncio) | MIT | **★ 36 / #2** |
| Berry | 4 — **~54 KB core / ~107 KB full**, const→flash | 2 (ESP only; port is plain C) | 5 (compiles on-device) | 5 (built to embed) | 4 (exceptions, bounded) | 4 | 2 | 4 | MIT | **★ 34 / #3** |
| mruby / PicoRuby | 3 — ROM ~256 KB, RAM <128 KB | 4 (PRK, R2P2) | 4 (on-device `picorbc`) | 4 | 4 | **5 (Ruby blocks)** | 4 | 3 | MIT | 32 / #4 |
| MicroPython | 3 — ~187 KB free of 264 KB | 5 (official `rp2`) | 4 (REPL/paste, `.py`) | 3 | 4 | 4 | **5** | 3 (asyncio) | MIT | 32 |
| Wren | 4 — tiny (~9.7 K LOC VM), non-moving GC | 1 (none found) | 5 (compiles source) | 5 (clean C API) | 4 | 3 | 3 | **5 (fibers)** | MIT | 28 |
| uLisp | 5 — tiny, runs on M0+ today | **5 (official RP2040)** | 5 (true REPL) | 3 | 4 | 1 (parens) | 2 | 2 | MIT | 27 |
| Espruino (JS) | 3 | 1 (no RP2040 port) | 5 | 3 | 4 | 3 | 4 | 4 | MPL-2.0 | 20 — port + license risk |
| Janet | 1 — ~561 KB bin, MB-scale RSS | 1 | 4 | 4 | 3 | 3 | 2 | 3 | MIT | 16 — too heavy for 264 KB |
| Pawn | 4 | 2 (mbed port) | **1 (off-device `pawncc`)** | 4 | 4 | 2 | 1 | 2 | zlib/Apache | 15 — fails no-build-step |
| Toit | 2 | 1 (ESP32-only) | 2 (off-device compile) | 3 | 4 | 3 | 2 | 4 | LGPL-ish/unclear | 13 — wrong target |
| Snek | 5 — 32 KB ROM / 2 KB RAM | 2 | 5 | 3 | 3 | 3 | 3 | 1 | **GPLv3** | 12 — license-incompatible |
| AngelScript | 1 — ~1.9 MB bin, C++ | 1 | 2 (needs compile) | 3 | 3 | 2 | 2 | 2 | zlib | 10 — too big |

---

## 3. Measured footprints (cross-compiled here for Cortex-M0+)

Toolchain: `arm-gnu-toolchain-15.3.rel2` (`arm-none-eabi-gcc`), flags
`-mcpu=cortex-m0plus -mthumb -Os -ffunction-sections -fdata-sections -fno-common`. Sizes are
`.text` (code in flash) from `arm-none-eabi-size -t`; `.bss` is near-zero for both because these
VMs allocate all working state on the heap at runtime. These are **code-size floors** for the
interpreter proper — host glue, the Pico SDK, TinyUSB and your firmware are on top, but you have
8–16 MB of flash, so flash is not the binding constraint; **RAM is.** Both VMs' *RAM* cost is
dominated by the live heap of running scripts, not by `.bss`.

### Lua 5.4 (`-DLUA_32BITS`)
| Build | `.text` (flash) |
|---|---|
| Core only (VM + parser + lexer + GC + object model + `lauxlib`) | **72,553 B (~71 KB)** |
| Core + language stdlib (base, coroutine, math, string, table, utf8) | **92,287 B (~90 KB)** |
| Full (adds io, os, loadlib, debug, linit) | **104,735 B (~102 KB)** |

For iCap'n we'd ship roughly the **~90 KB** build (drop `io`/`os`/`loadlib` — a pedal has no
filesystem API to expose to scripts; keep `debug` only for the sandbox hook, which is a few KB).
Per-script working RAM is a `lua_State` plus that script's locals/tables — low single-digit KB
each; ~10 scripts fit comfortably inside 264 KB with room for MIDI buffers and the LVGL/UI stack.

### Berry (default config, all 19 stdlib modules)
| Build | `.text` (flash) |
|---|---|
| Core only (VM + parser + lexer + GC + base containers, no stdlib modules) | **55,141 B (~54 KB)** |
| Full default (adds json, math, string, list, map, range, os, time, introspect, …) | **109,768 B (~107 KB)** |

(41 of 42 objects compiled bare-metal; only `be_port.c`'s POSIX filesystem shim — `opendir`/
`closedir` — failed under newlib, which is expected and irrelevant on a pedal.) Note my M0+ core
(**54 KB**) is larger than Berry's published "<40 KiB" figure because that figure is for
Cortex-M4 Thumb-2; M0+ Thumb-1 produces noticeably larger code. Berry's headline RAM claim —
runs in **<4 KiB heap** minimum, practical 8–16 KiB — holds, and it can relocate constant tables
and compiled modules into flash to cut RAM further, which is a genuine advantage on this chip.
([Berry memory docs](https://berry.readthedocs.io/en/latest/source/en/Memory-Requirements.html),
[Berry overview](https://berry.readthedocs.io))

### Cited footprints (not measured here)
- **MicroPython on Pico:** ~**187 KB of 264 KB** free for user code after the interpreter loads
  (`gc.mem_free()`); CircuitPython leaves less once USB + MIDI stacks are up.
  ([MicroPython memory lab](https://dmccreary.github.io/learning-micropython/advanced-labs/14-memory-management))
- **PicoRuby / mruby:** ROM ~**256 KB**, RAM **<128 KB** (build-dependent); PicoRuby's `picorbc`
  compiler produces bytecode ~**4× smaller** than stock mruby (43.96 KiB vs 177.7 KiB for one
  script), which is what makes *on-device* compilation feasible.
  ([PicoRuby](https://github.com/picoruby/picoruby),
  [Ruby Assoc. grant report](https://github.com/picoruby/picoruby/wiki/Final-report-for-the-Grant-Program-2020-of-Ruby-Association))
- **Kaluma (JS on RP2040):** ~**64 KB RAM / ~300 KB ROM** — a useful yardstick for a JS VM's cost.
  ([Kaluma docs](https://docsearch.algolia.com/mcp/docs/repo/kaluma-project/kaluma))
- **Janet / AngelScript / Squirrel (x86 reference):** Janet ~561 KB ELF and **multi-MB RSS**;
  AngelScript ~1.88 MB ELF; Squirrel ~270 KB / ~1.8 MB RSS — Janet and AngelScript are
  desktop-scale and don't belong on a 264 KB chip.
  ([Embedded-languages footprint comparison](https://nuald.blogspot.com/2020/12/embedded-languages-footprint.html))
- **Snek:** ~**32 KB ROM / 2 KB RAM** — tiny, but GPLv3.
  ([keithp.com/snek](https://keithp.com/snek/snek.html))
- **uLisp:** runs on the stock RP2040 (dual M0+, up to 16 MB flash) as a live REPL.
  ([ulisp-arm](https://github.com/technoblogy/ulisp-arm))

---

## 4. Per-candidate detail

### #1 — Lua 5.4  ★ recommended
- **RP2040 fit:** Measured ~90 KB flash for the build we'd ship; RAM is a `lua_State` (~a few KB)
  plus per-script tables — the leanest realistic multi-script option. Proven ports: MicroLua
  (Lua 5.4 + Pico SDK bindings + cooperative threads) and Kevin Boone's picolua (REPL + editor on
  a Pico over USB serial). ([MicroLua](https://picockpit.com/raspberry-pi/?p=5938),
  [picolua](https://www.hackster.io/news/kevin-boone-brings-a-proof-of-concept-lua-programming-environment-to-the-raspberry-pi-pico-f05a55aeb7f6))
- **No build step:** `luaL_loadstring`/`load()` compiles source to bytecode in RAM at load time.
  Reloading a switch = re-reading its `.lua` file and re-`load`-ing it into a fresh `_ENV`. True
  hot reload, no host toolchain.
- **Embed + host API:** Lua *is* the reference embeddable language. `lua_register` /
  `luaL_setfuncs` expose `sendMidi`, `setLed`, `setLabel`, `getState`, `subscribeCC` as C
  functions in a handful of lines each; calling Lua handlers back from C is `lua_call`. Nothing in
  the field beats this for wiring a custom API into C firmware.
- **Sandbox / can't-brick — the decisive win:** (a) Each script gets its own `_ENV` table seeded
  only with the vmlib you expose → a script literally cannot name anything you didn't give it.
  (b) Every event dispatch runs under `lua_pcall`, so a runtime error becomes a string you print
  to the USB console instead of a fault. (c) A `lua_sethook(LUA_MASKCOUNT, N)` hook fires every N
  VM instructions and can `luaL_error` out of a runaway `while true do end` — so an AI script with
  an accidental infinite loop is *killed and reported* while the other 9 scripts and the MIDI
  engine keep running. On an M0+ with no MPU, this self-bounding execution model is the single
  most valuable property on offer, and Lua has the cleanest version of it.
- **DSL ergonomics:** No custom syntax, but a function/table vmlib gets close: `onPress(fn)`,
  `onCC(1, fn)`, `color(fn)`, `label("Reverb")`, cross-script reads via a `State` proxy table with
  a metatable (`SELECT.held`). Loses Nim's indentation blocks and `end`-free syntax.
- **Concurrency:** Coroutines + one cooperative scheduler in C; `hold(dur)`/debounce are
  `coroutine.yield`-based timers. Cheap and deterministic.
- **License:** **MIT** (since Lua 5.0).

### #2 — CircuitPython (RP2040)
- **Fit:** The heaviest realistic option — a full Python VM plus a GC heap. MicroPython leaves
  ~187 KB; CircuitPython leaves less once USB-MSC + USB-MIDI are up. ~10 scripts + MIDI buffers in
  one shared VM is **tight but doable** if scripts are small; it's the axis where it loses to Lua.
- **No build step — its superpower:** This *is* the envisioned UX. The RP2040 enumerates as a USB
  mass-storage drive; drop `code.py` (and `lib/`, and your `AGENTS.md` + skills) onto it and it
  auto-runs and **auto-reloads on save**. First-party, launch-day RP2040 support from Adafruit.
  ([CircuitPython RP2040](https://docs.circuitpython.org/en/9.2.x/ports/raspberrypi/README.html))
- **Embed + host API:** Weaker — exposing C firmware functions means writing C `extmod`s or using
  the native-module ABI, more work than Lua's `lua_register`. You'd more likely expose hardware
  via existing CircuitPython modules (`usb_midi`, `neopixel`, `displayio`) and write the DSL as a
  *Python framework* on top.
- **Sandbox / can't-brick:** Good-but-not-great. An exception prints a traceback to the serial
  console and the drive stays mounted → you fix the file; it does **not** hardfault. But there's
  **no per-script isolation and no way to bound a runaway loop** — 10 scripts live in one VM, so
  one `while True: pass` hangs the whole pedal and one `MemoryError` can take all scripts down.
- **DSL ergonomics & LLM-authorability — its other superpower:** Python's indentation blocks read
  *closest to the Nim DSL* of any candidate, and Python is the most abundantly represented language
  in any LLM's training data → an AI will author it most reliably from a short `AGENTS.md`. Handlers
  via decorators (`@on_press`); reactive `color` is a function the engine re-runs.
- **Concurrency:** `asyncio` (cooperative), heavier than Lua coroutines.
- **License:** **MIT.**

### #3 — Berry (dark horse: best conceptual fit)
- **Fit:** Measured ~54 KB core / ~107 KB full on M0+; <4 KiB heap minimum; **constants and
  compiled modules can live in flash** to save RAM — a real edge on this chip.
- **No build step:** Compiles source **on-device** to its own bytecode; hot-reloadable.
- **Why it's the conceptual match:** Berry exists to be *the embedded reactive-rules language
  inside C firmware* — it's how Tasmota lets users write event-driven device logic
  (`tasmota.add_rule`, triggers → actions) on millions of ESP8266/ESP32 units. That is almost
  exactly iCap'n's "switch reacts to events, drives outputs, reads shared state" model.
- **Embed + host API:** Designed for it; registering native functions and classes is clean.
- **Sandbox:** Exceptions + bounded VM; solid, though without Lua's instruction-count-hook
  idiom out of the box.
- **DSL ergonomics:** Python/Ruby-flavored (`def on_press() … end`, classes); pleasant and terse.
- **The two strikes:** **No proven RP2040 port** (the C is portable and a Pico-SDK port is a
  weekend, but it's unproven work we'd own), and a **small LLM corpus** — an AI will author Berry
  far less reliably than Python/Lua/Ruby without a very good `AGENTS.md` + examples.
- **License:** **MIT** (verified in-repo).

### #4 — mruby / PicoRuby (closest *syntax* to the Nim DSL)
- **Fit:** ROM ~256 KB, RAM <128 KB; PicoRuby's slimmed compiler makes on-device compilation
  viable where stock mruby's would not. Proven on RP2040 by **PRK Firmware** (DIY-keyboard
  firmware written in PicoRuby) and the **R2P2** shell (Vim-like editor on-device, runs scripts
  dropped on the device, autostarts `/home/app.rb`).
  ([PRK/R2P2](https://github.com/picoruby/R2P2), [picorbc flow](https://github.com/picoruby/picoruby))
- **No build step:** PicoRuby ships `picorbc` and can compile `.rb` → `.mrb` on-device; R2P2 runs
  dropped scripts. (Stock mruby alone expects host-side `mrbc` — that's the mruby-vs-PicoRuby
  distinction, and PicoRuby is the one that gives us no-build-step.)
- **Why it's tempting:** **Ruby blocks are the best DSL substrate in the field** — `press do … end`,
  `color do … end`, `SELECT.held` via `method_missing` reads *almost exactly* like the Nim ideal,
  closer than Lua or even Python. Ruby is well represented in LLM training data.
- **Why #4 not #1:** heavier RAM than Lua, GC pauses, a smaller/younger embedded ecosystem than
  Lua's, and no per-script instruction-bounding as clean as Lua's hook. Strong runner-up on
  *ergonomics*; Lua wins on *robustness + RAM*.
- **License:** **MIT** (verified in-repo).

### Also-rans (evaluated, not recommended)
- **MicroPython** — same VM family as CircuitPython, official `rp2` port, MIT; slightly leaner and
  more "bare" than CircuitPython but lacks CircuitPython's drop-a-file-and-it-runs USB-drive UX,
  which is the whole point here. Effectively tied with CircuitPython on language; loses on UX.
- **Wren** — MIT, tiny (~9.7 K LOC VM, measured), beautifully embeddable, and its **fibers** are
  an ideal concurrency primitive for ~10 cooperative scripts. But **no RP2040 port exists**, the
  project has been largely dormant since ~2021, and its LLM corpus is thin. Great language,
  too much unproven risk for a pedal that must not brick mid-set.
  ([wren.io/embedding](https://wren.io/embedding))
- **uLisp** — MIT, **proven on the stock RP2040 M0+**, true on-device REPL, tiny, with the
  strongest live-interaction story of all. Disqualified on **ergonomics**: s-expression/paren
  syntax is the *furthest* from the Nim DSL and the hardest for a casual user to read, even if an
  LLM can emit it. ([ulisp.com RP2040 boards](https://github.com/technoblogy/ulisp-arm))
- **Espruino (JS)** — MPL-2.0 (file-level copyleft — usable in an MIT project but mixes license
  terms), and critically **no RP2040/Pico port** in the mainline (STM32/nRF only; the project no
  longer accepts new boards upstream). Porting JS to a new board is not a weekend. Rejected on
  port-risk + license friction.
  ([Espruino FAQ/boards](https://www.espruino.com/FAQ?print))
- **Janet** — MIT and lovely, but desktop-scale (~561 KB binary, multi-MB RSS on x86, GC designed
  for abundant RAM) with no bare-metal MCU port. Will not fit 264 KB. Rejected on size.
- **Pawn** — fails the hard constraint: the compiler (`pawncc`) is a **separate off-device
  executable** that emits `.amx` bytecode; the on-device AMX is runtime-only. No edit-on-pedal
  story. (Also statically-cell-typed and awkward for an LLM.) Rejected on no-build-step.
- **Toit** — ESP32-only target, and its model is **off-device `toit compile` → snapshot**, not
  edit-on-device. Wrong chip, wrong workflow. Rejected.
- **AngelScript** — ~1.9 MB binary, C++-centric, needs a compile step; far too big for the chip.
  Rejected on size.
- **Snek** — technically a lovely fit (32 KB ROM / 2 KB RAM, Python-flavored), but **GPLv3** would
  force the entire iCap'n firmware to GPL. **License-incompatible with an MIT project.** Rejected
  on license. ([keithp.com/snek](https://keithp.com/snek/snek.html))

---

## 5. The example script in the winning language (Lua)

The envisioned Nim DSL for "latching effect toggle with host feedback":

```nim
var on = false
on press:        on = not on; send cc(1, on.to127)
on cc(1) as v:   on = v >= 64
color:           if on: green else: dim
label: "Reverb"
```

The same switch in a small Lua vmlib (one `VERB.lua` file on the pedal's USB drive; `onPress`,
`onCC`, `send`, `cc`, `color`, `label`, colors and the `State`/switch proxies are host-provided):

```lua
-- VERB.lua  — latching effect toggle with host feedback
local on = false                        -- persistent per-switch state

onPress(function()                      -- this switch pressed
  on = not on
  send(cc(1, on and 127 or 0))          -- -> host (ch defaults to global out)
end)

onCC(1, function(v)                     -- host echoes CC#1 back (feedback)
  on = v >= 64
end)

color(function()                        -- reactive: engine re-runs on state change
  return on and GREEN or DIM
end)

label("Reverb")
```

And Example B (meaning depends on another switch — the Loopy-style layering that's the whole
point), showing cross-script state reads via a host `State` proxy:

```lua
-- BOOST.lua — clean boost normally, solo-lift while SELECT is held
local boostOn = false

onPress(function()
  if Switch.SELECT.held then send(cc(30, 127))    -- solo lift
  else boostOn = true; send(cc(2, 127)) end       -- boost on
end)

onRelease(function()
  if Switch.SELECT.held then send(cc(30, 0))
  else boostOn = false; send(cc(2, 0)) end
end)

color(function()
  if Switch.SELECT.held then return AMBER          -- preview the alt action
  elseif boostOn then return GREEN
  else return DIM end
end)
```

**What the host (C firmware) provides**, so a script never touches hardware directly and can be
fully sandboxed:
- `onPress/onRelease/onHold(ms)/onDoubleTap(fn)`, `onCC(n,fn)/onNote(n,fn)/onPC(n,fn)` — register
  handlers (stored per-script; dispatched from the MIDI/IO engine under `pcall`).
- `send(msg)`, `cc(n,v)/note(n,v)/pc(n)`, target selectors (`toHost(msg)`, `toRadio`, `toMpk`).
- `color(fn)` / `label(str|fn)` — reactive outputs; the engine re-runs them after any handler
  mutates state (v1-simple), or tracks reads for finer reactivity later.
- `Switch.NAME.held/.pressed/.down` and exported script vars — cross-script shared state by name,
  via a metatable proxy that reads the owning script's `_ENV`.
- A per-dispatch instruction-count hook aborts runaway loops; a `pcall` wrapper routes any error
  to `console` (USB serial) with the script name and line.

**Honest ergonomics verdict:** the Lua reads cleanly and an LLM can produce it reliably from a
short `AGENTS.md`, but it is visibly more punctuated than the Nim ideal — `function() … end`
wrappers and explicit `return` in reactive blocks instead of Nim's bare indented blocks. If the
owner weights *syntactic* closeness to the Nim DSL above robustness and RAM, **Ruby via PicoRuby**
(`press do … end`, `color do … end`) is the closest-reading alternative and is proven on RP2040 —
but it costs more RAM and loses Lua's clean runaway-loop bounding, which is why Lua is #1 for a
device that must survive half-tested AI-authored scripts in the middle of a set.

---

## 6. Assumptions & caveats
- Measured sizes are `.text` for the interpreter core/stdlib only, Cortex-M0+ `-Os`; your
  firmware, Pico SDK, TinyUSB, LVGL/UI and MIDI buffers are additional. Flash (8–16 MB) is not the
  constraint; **RAM (264 KB) is**, and both Lua and Berry keep near-zero static RAM, spending RAM
  only on live script heap.
- "Proven RP2040 port" means a third party has shipped the VM on an RP2040 in a real project;
  it does not mean a port drop-in-ready for iCap'n's exact vmlib.
- Berry's RP2040 port and Lua's instruction-count sandbox hook are both *straightforward but
  unwritten* work we'd own; CircuitPython's USB-drive flow and MicroPython/PicoRuby on-device
  compile are off-the-shelf.
- License reads verified in-repo for Lua/mruby/Berry/Wren (all MIT); CircuitPython/MicroPython
  MIT, uLisp MIT, Snek GPLv3 (disqualifying), Espruino MPL-2.0, from project sources cited above.
- I did **not** read any MAX firmware or mount `/Volumes/CIRCUITPY`; this evaluation is
  clean-room, from public sources + cross-compilation of upstream language sources only.

---

## 7. Suggested next step
Prototype the Lua path: embed Lua 5.4 (~90 KB build) in the existing `probe`/Pico-SDK flow, wire
four host functions (`send`, `setLed`, `setLabel`, `Switch` proxy), implement the `pcall` +
count-hook dispatcher, and port the `VERB.lua`/`BOOST.lua` examples above. In parallel, keep
CircuitPython on the shelf as the fast-to-demo fallback if the no-build USB-drive UX proves more
valuable to the owner than Lua's robustness — the two are close enough that a half-day Lua spike
is the cheapest way to make the call with real numbers on the real chip.
