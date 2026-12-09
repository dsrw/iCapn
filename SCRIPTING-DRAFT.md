# iCap'n Scripting DSL — first-pass design sketch (DRAFT, for discussion)

Status: exploratory. Goal from the braindump — make iCap'n powerful enough to **replace Loopy Pro**:
complex, stateful controller behavior where "buttons do different things depending on the state of
other buttons," plus general MIDI processing (in/out, internal + external), MPK emulation *and*
driving a real MPK, and an `AGENTS.md`+skills flow so someone can describe their dream controller in
prose and have it running minutes later. Inspired by (not copied from) Enu's `rules` DSL.

## 1. What to borrow from Enu, what to change

Enu's model (PR #181): a `rules` block **re-evaluated every tick** (polling); explicit states with
`a -> b` / `-> b now` / `-> done`; `if cond` (while true), `on cond` (edge: false→true once),
`off cond` (true→false once); `on X.hit as p` arrival binding; scripts are Nim compiled against a
`vmlib`; switches deferred via a halt mechanism; `move`/`build` are argument-free templates.

**Borrow:** the `if` / `on` / `off` level-vs-edge distinction; explicit named states + `->`
transitions; the "scripts are plain Nim + a small vmlib of macros" shape; the agent/skills-on-the-
drive idea.

**Change:** a pedal has no game loop — it's **event-driven**. So the core is **event handlers**, and
reactivity ("LED reflects state") is **recomputed on state change**, not polled. No per-tick cost.

## 2. The surface (strawman)

A scripted switch is a file named for the switch, e.g. `VERB.nim`, on the pedal's USB drive.

### Example A — latching effect toggle with host feedback (the common case)

```nim
var on = false                     # persistent per-switch state

on press:                          # this switch pressed
  on = not on
  send cc(1, on.toggle127)         # -> host (ch defaults to the global out channel)

on cc(1) as v:                     # host echoes CC#1 back (feedback)
  on = v >= 64

color:                             # reactive: recomputed whenever `on` changes
  if on: green else: dim

label: "Reverb"
```

`color:` and `label:` are **reactive blocks** — they re-run when any state they read changes, and
drive the LED / screen. No polling; the engine tracks reads (or, simplest v1: re-run all reactive
blocks after any handler mutates state).

### Example B — a button whose meaning depends on another button (Loopy-style layering)

```nim
# BOOST.nim — acts as a clean boost normally, but as a solo-lift when SELECT is held
on press:
  if SELECT.held:                  # read another switch's live state by name
    send cc(30, 127)               # solo lift
  else:
    send cc(2, 127)                # boost on

on release:
  if SELECT.held: send cc(30, 0)
  else: send cc(2, 0)

color:
  if SELECT.held: amber            # preview the alt action
  elif boostOn: green
  else: dim
```

Switch state is addressable across scripts by the switch's name (`SELECT.held`, `VERB.on`). Exported
`var`s of a script are readable by others; `.held`/`.pressed`/`.down` are built-ins on every switch.

### Example C — modes / pages (explicit states, Enu-flavored)

```nim
state clean, dirty                 # two modes for this switch

on doubletap: toggle(clean, dirty) # gesture switches mode

in clean:
  on press: send pc(0)             # program change 0
  color: blue

in dirty:
  on press: send pc(1)
  color: red
```

### Example D — MPK mirror (external controller sync, both directions)

```nim
# a "device" script (not tied to one switch) in e.g. devices/mpk-mirror.nim
from mpk import pads                # vmlib helper for the Akai MPK

on pads.pad as p:                  # a pad on the real MPK was hit
  switch(p.index).flash(p.velocity.toColor)

on switch(0..7) as s:              # any of the left 8 foot switches
  pads.pad(s.index).send(s.pressed) # mirror to the real MPK
```

### Example E — raw MIDI processing / debugging

```nim
on midi.channel(2) as m:           # anything inbound on ch2
  console.log m                    # prints to the on-pedal console / USB serial

route midi.channel(3) -> radio     # forward ch3 traffic out the LC12S radio
```

## 3. Core concepts

- **Events:** `press`, `release`, `hold(dur)`, `doubletap`, `cc(n)`, `note(n)`, `pc(n)`,
  `midi.channel(n)`, `switch(range)`, external-device events (`pads.pad`). Handlers bind values with
  `as`.
- **State:** ordinary Nim `var`s persist per script; cross-script reads by name; `state`/`in` for
  explicit modes.
- **Reactive outputs:** `color:` / `label:` / `send-when:` blocks recompute on state change — this is
  how feedback and "LED reflects state" stay declarative (this unifies with v1's `feedback_mode`:
  `auto` = `color: if on: onColor else: offColor`, `midi` = also `on cc(..)` updates state).
- **Outputs:** `send cc/note/pc(...)`, target selectors (`-> host`, `-> radio`, `-> mpk`), `route`
  for pass-through.
- **Helpers / vmlib:** `mpk`, generic `device` definitions, color/velocity helpers, `console`.

## 4. THE big open question — where does it run?

The braindump wants it to "run in the Nim VM, like Enu scripts, ideally the normal Nim VM not our
fork." Enu runs NimScript (Nim's compile-time VM) **at runtime on a desktop**. The RP2040 has
**264 KB RAM** — and we **tested whether the stock Nim VM can run on-device (see §4a). It can't.**
So the realistic options:

- **(A) Host-compiled (recommended):** editing happens with the pedal plugged into a computer; a
  host-side tool (stock Nim + our macros) compiles the scripts into the firmware (native) or a
  compact bytecode, and loads them onto the pedal. The pedal runs native/bytecode — no on-device VM.
  The `AGENTS.md`+skills flow runs on the host; "edit, plug in, works in minutes" = a quick recompile.
  Fits "authored in Nim, compiled by stock Nim," relaxes "VM runs on the pedal."
- **(B) Tiny on-device bytecode VM (we build):** our macros compile the DSL to a small bytecode at
  host time; a ~few-KB interpreter runs it on the pedal. More work, not "stock Nim VM," but allows
  reload without a full reflash and keeps scripts as data on the drive.
- **(C) On-device NimScript VM:** matches the wish literally. **Tested and ruled out — see §4a.**

My lean: **(A) for the first real version** (gets the full Nim expressiveness + agent flow with the
least new runtime), with **(B)** as the path if we later want drive-resident, reflash-free scripts.
Worth deciding early — it shapes the macro layer, the storage format, and the editing UX.

## 4a. We tried the on-device Nim VM. Three independent walls. (2026-12-08)

Rather than assume, I built a minimal Enu-style harness on the host — `createInterpreter` +
`evalScript` running a trivial script (`proc add(a,b:int):int=a+b; let x = add(2,3)`) against
`compiler/nimeval` from the Nim 2.4.0 source tree — and measured it, then tried to cross-compile it
for bare metal.

1. **RAM: ~54× over budget (fatal).** The host binary's *peak memory footprint to run that
   two-line script* was **~14 MB** (18.6 MB RSS). The RP2040 has **264 KB**. This isn't bloat we can
   trim — the compile-at-runtime model holds the whole semantic graph (all of `system.nim`'s symbols
   + types as GC'd `ref` trees) in RAM before it can run a single instruction. Even an optimistic
   "execution-only" floor (just the module graph for `system`) is still multiple MB → several × over.
2. **Can't target bare metal (build wall).** The VM *mandates* ORC GC, because `PNode`/`PSym` are
   GC'd `ref` objects (the firmware's own `--mm:none` is not an option for the VM). Under `--os:any`:
   - first wall: `lib/system/osalloc.nim(220): Error: Port memory manager to your platform` — no
     bare-metal allocator. Fixable with `-d:useMalloc` (ORC over newlib `malloc`), but then —
   - next wall: `compiler/pathutils.nim(28): undeclared identifier: 'copyFile'`. The compiler
     front-end is filesystem/OS-bound by design: it reads the stdlib `.nim` **source** off disk and
     does full sem analysis at runtime. That dependency is structural, not incidental.
3. **Flash:** the host build is ~7.9 MB (5.6 MB `__TEXT`). Might fit the Captain's QSPI flash, but
   moot given #1.

To run precompiled bytecode **execution-only** on-device (skipping the front-end) you'd have to
serialize a slice of the module graph + types + bytecode and reconstruct it on the pedal. Nim ships
**no such serializer**; building one is novel engineering and the result would be a new VM reusing
Nim's opcodes — i.e. a fork, which the brief wants to avoid. **Conclusion: (C) is out.**

Important reframing: **(A) still genuinely uses the real, stock Nim VM** — Nim's compile-time VM
(macros / NimScript-style evaluation) runs **on the host at build time**, which is exactly where Enu
runs it too (Enu's "device" is a desktop). The wish "authored in Nim, run through the real Nim VM"
is satisfied by (A); only "the VM's bytecode interpreter loop executes on the RP2040 silicon" is not
— and that's the part that's physically out of reach on this chip.

Harness + exact commands are in the scratchpad (`nimvm-test/runvm.nim`) if we want to re-measure on
a different chip later (e.g. an RP2350 / ESP32 with PSRAM would change this calculus).

### 4a-CORRECTION (2026-12-08, deeper dive — see `research/nim-vm-shrink.md`)
A focused follow-up investigation corrected two claims above:
- **"The VM mandates ORC / can't target bare metal" is misleading.** ORC *does* run on the RP2040 —
  the firmware's own probe build already uses `--mm:orc -d:useMalloc --os:any`. The `osalloc` wall is
  solved by `-d:useMalloc`; `--mm:arc` also builds *and runs* the VM fine. The real (and only
  structural) wall is the **compiler front-end reading stdlib *source* off disk** (`copyFile`, sem at
  runtime) — which a split design removes by simply not linking the front-end.
- **"Nim ships no serializer" is WRONG for this tree.** Nim 2.4.0 ships **NIF** (`compiler/ast2nif`,
  `nifstreams`, `dist/nimony`). NIF alone doesn't fix RAM (naive deserialize rebuilds the same refs);
  the lever is serializing only the *reachable subset* + prebaked bytecode.
- The RAM finding **holds and is sharper**: a stage-1 harness (`createInterpreter`, zero script
  execution) already hits **14.2 MB** — so the cost is 100% sem'ing `system.nim` into GC'd trees, not
  execution. With `-d:nimPreviewSlimSystem` (−23%, measured) + `--mm:arc` (−11%) the floor is still
  **~9.5 MB ≈ 36× over** 264 KB. (C) stays **out**.
- **New:** this tree has a **new compact register/packed-memory VM** (`vmmem`/`vmlayout`/`vmvalue`);
  the *executor's* own state is small (8 B/instr bytecode, flat value regions). So an **execution-only
  fork** — host prebakes bytecode + a serialized reachable graph-slice, device runs only the executor
  — is a **qualified GO at ~60–180 KB** (the low end needs a "de-pointered type-descriptor table";
  the simpler "reconstruct minimal graph" variant is ~150–400 KB, borderline once LVGL+USB share RAM).
  This is option (B) done in *real Nim opcodes*, but it's a **multi-week fork**.

## 4b. Resolution — three investigations, and the recommendation (2026-12-08)
Full reports in `research/`: `nim-vm-shrink.md`, `wasm3-feasibility.md`, `alt-languages.md`.

Three paths were measured (not guessed), all on this machine / cross-compiled for Cortex-M0+:

1. **Nim → WASM, run on-device.** Nim compiles to beautifully small wasm (a sample switch handler =
   **223 B**; ten handlers in one module = **1.1 KB**). One combined 10-handler module needs **~82 KB
   of 264 KB** (mostly one 64 KB linear-memory page) — **RAM is not the constraint.** BUT **wasm3
   will not run on the RP2040**: its tail-call-threaded interpreter needs guaranteed tail calls that
   ARMv6-M (M0+) cannot emit (GCC falls back to real calls → native-stack overflow; Clang backend
   crashes). **Fix: use WAMR** (switch-dispatched, M0+-safe, ~56–59 KB flash, same ~80 KB RAM model),
   **or move to an RP2350 (M33)** where wasm3 builds unmodified. ⇒ *Real Nim, browser-compiled to
   WASM, run via WAMR on-device. Off-the-shelf runtime, sandboxed, fits easily.*
2. **Nim VM execution-only fork** (the 4a-CORRECTION path). *Real Nim bytecode on-device, drive-
   resident, reflash-free* — but a multi-week compiler fork, and it still needs a host prebake step.
3. **An on-device interpreted language that isn't Nim.** Ranked: **Lua 5.4** (#1 — fits with the most
   headroom, runs source directly with **no build step**, best sandboxing: per-script `_ENV` + `pcall`
   + an instruction-count hook kills a runaway AI-authored loop without hanging the pedal; ~75% of the
   Nim-DSL feel), **CircuitPython** (#2 — dreamy no-build UX, drop `*.py` on the drive, most
   LLM-authorable & most Nim-like indentation, but RAM-tight, one shared VM, no runaway-loop bound),
   **Berry** (#3, MIT, embedded reactive rules, compiles on-device — but no proven RP2040 port yet).

**The decision crystallizes to one question: is a *browser* build step acceptable?** (No *local*
toolchain either way — the compile runs in a hosted WASM page; see the transport discussion:
drive-drag universal baseline + Web MIDI SysEx auto-sync on Firefox/Chromium.)

- **If a browser compile is OK → `Nim → WASM → WAMR` is the sweet spot.** Keeps *real Nim*, uses an
  off-the-shelf sandboxed runtime (no multi-week fork), fits RP2040 RAM with room to spare. Strongly
  preferred over the VM fork (path 2), which is far more work for a similar "real Nim" outcome.
- **If zero build step / edit-on-device is paramount → Lua** (closest fit) **or CircuitPython** (best
  UX). This is the "Nim can't win without a build step" fallback the owner anticipated.
- **Path 2 (VM fork)** is the purist "Nim's own VM on the pedal" and is the only one that's *both*
  real-Nim *and* drive-resident-without-WASM — but it's the costliest; defer unless that exact combo
  is the goal.
- **Hardware lever:** an **RP2350**-based board removes the M0+ tail-call blocker (wasm3 works) and
  roughly doubles RAM — it makes paths 1 and 2 markedly easier. Worth weighing for a future hw rev.

Not committing — this is the owner's call. My lean: **Nim→WASM→WAMR** if we're keeping Nim on this
RP2040; **Lua** if "no build step at all" wins.

## 4c. Transport — how scripts get from the browser onto the pedal (2026-12-08, NOT settled)
Logged so we don't lose the option space. The authoring toolchain (wasm-compiled Nim compiler)
runs **in the browser** — nothing installed on the user's machine. Open question is the *last hop*:
browser → device. Constraint that drives everything: **the user is on a Mac/Safari, no Chromium**,
and wants an eventual iOS story.

**Safari reality (verified 2026-12-08):** Safari ships **none** of the direct hardware web APIs —
no WebUSB, WebSerial, Web MIDI (WebKit bug 107250 open since 2013; only a 3rd-party *installed*
extension adds it), Web Bluetooth, or WebHID. No File System Access picker either
(`showSaveFilePicker`, WebKit bug 231706) — so a page can't set where load/save start. Safari *does*
have `<a download>`, `<input type=file>`, Web Audio, WebRTC/fetch/WebSocket, Gamepad. Every
install-free Safari channel works by **impersonating a standard OS peripheral class** and riding the
OS's built-in handling.

Options, roughly best→worst for our case:

| # | Device pretends to be… | Rides (host side) | Safari? | iOS? | Feel / notes |
|---|---|---|---|---|---|
| **T1** | **USB-ethernet gadget (CDC-ECM/NCM)** + on-device HTTP/WS server (lwIP) | `fetch`/`WebSocket` to `icapn.local` | ✅ | ✅ (USB-C iPad/iPhone; verify) | **Leading option.** True duplex byte pipe, no install, **dissolves the file-dialog problem** (GET/POST not pickers). Device can serve its own authoring UI. |
| **T2** | **USB mass-storage** drive | Finder drag / `<input type=file>` | ✅ | ⚠️ limited on iOS | Universal baseline. Clunk: load starts in wrong dir (page can't set `startIn`); save → Downloads unless Safari set to "ask each download." One drag, hot-reload. |
| **T3** | USB-MIDI device | Web MIDI SysEx (7-bit pack) | ❌ Safari / ✅ Firefox+Chrome | ❌ Safari | One-click "Send to pedal" — the *seamless* path, but **not Safari**. Good auto-sync on Firefox/Chromium. |
| **T4** | USB audio device | Web Audio → line-out → ADC | ✅ | ✅ | Data-over-sound. Works, but slow/hacky. Cousin of the "stream as MIDI" idea. |
| **T5** | USB printer (CDC/IPP) | `window.print()` → CUPS | ✅ | ✅ | **Rejected by owner.** Not a byte pipe (CUPS reformats to raster/PS); mandatory print dialog; device must decode driver output. Cursed-but-real. |
| — | native companion app | CoreMIDI/USB | — | ✅ (future) | The eventual fully-seamless iOS/Mac path; out of scope for the browser story. |

### T1 (USB-ethernet) — the detail, since it's the lean
- **Mechanism (owner's guess, confirmed):** RP2040 enumerates as **CDC-ECM or NCM** (TinyUSB
  supports both; **native on macOS *and* iOS, no driver** — avoid RNDIS, poor on Apple). pico-sdk
  ships **lwIP**; stock TinyUSB `net_lwip_webserver` example = ECM/NCM + DHCP server + HTTP server on
  an RP2040 already. Device runs DHCP (hands the host an addr), lwIP HTTP+WebSocket, and an **mDNS
  responder** (lwIP `apps/mdns`) advertising **`icapn.local`** — Bonjour/`.local` is native on all
  Apple platforms, so both macOS and iOS Safari resolve it with zero config.
- **Mixed-content trick that makes it clean:** https→http is blocked, but **http→https is allowed**.
  So the **device serves the authoring UI itself** over `http://icapn.local` (same-origin API → no
  file dialogs), and that page may pull the **heavy wasm Nim compiler from an HTTPS CDN** (allowed),
  caching it after first load. No GitHub Pages needed; works offline after first visit.
- **iOS:** mDNS `.local` is ideal on Apple. USB-C iPad almost certainly hosts a USB-ECM gadget →
  Safari to `icapn.local`; USB-C iPhone (15+) likely; Lightning needs an adapter. **iOS USB-host
  behavior is the shakiest link — verify on real hardware.** Native app remains the robust iOS path.
- **Costs (pay in firmware, not user friction):** (a) **composite-USB budget** — ethernet + USB-MIDI
  (to Loopy) + mass-storage at once is a lot of interfaces/endpoints on RP2040's limited USB; likely
  expose networking in a **"config mode"** rather than always-on. (b) **lwIP RAM** vs the 264 KB
  (TinyUSB example proves it fits, but it competes with LVGL/WAMR/scripts — needs budgeting; a real
  on-device spike of lwIP+httpd+ECM RAM/flash is a good next experiment). (c) **macOS/iOS
  Local-Network-privacy prompt** may add a one-time "Allow" (uncertain for a direct USB-ethernet
  link — verify). (d) **No wasm threads over http** (`SharedArrayBuffer` needs secure-context
  cross-origin isolation) → single-threaded compile, slower first build. (e) can't self-host the
  whole multi-MB compiler in QSPI (size unconfirmed) → hence the CDN-pull split.

## 4d. Agent authoring — getting an agent up to speed fast (2026-12-08, design note)
First-class requirement (from the braindump's `AGENTS.md`+skills flow). Two audiences, keep them
**separate**: humans get prose (SPEC.md); agents get a **terse, machine-discoverable** brief — not a
giant human wall of text. Mechanisms, layered:

- **CLAUDE.md / README on the mass-storage drive** (owner's assumption): works for a *local* agent
  (Claude Code on the Mac) with filesystem access. Doesn't help an agent told to "visit icapn.local"
  (that's HTTP, not FS), and useless to a cloud agent (no USB).
- **`/llms.txt` on the device's web server** (emerging 2024 convention): curated markdown guide for
  LLMs that only *browse*. Cheap to serve from lwIP httpd. Good for the "visit icapn.local" flow.
- **`/.well-known/…` manifest** (RFC 8615): machine-discoverable metadata/capabilities endpoint.
- **Compile is NOT a device capability** (device runs WAMR, can't compile — corrected). Split the
  surfaces: **(i) toolchain surface** = Nim→wasm compile, runs *where the agent is* (see §4e);
  **(ii) device surface** = things only the pedal can do. The device MCP tools are deploy/introspect,
  NOT compile.
- **★ MCP server on the device (the strong answer):** the pedal exposes an **MCP endpoint**
  (`http://icapn.local/mcp`, streamable-HTTP). The agent doesn't parse docs + guess a REST API — it
  gets **typed tools** (`list_scripts`, `get_script(sw)`, `set_script(sw, nimSrc)`,
  `deploy(wasmBytes)`, `read_state`, `simulate_press(sw)`, …) **plus the MCP `instructions` field** from
  the initialize handshake — which *is* exactly the "agent-instructions header that explains
  everything without a human wall of text" the owner is reaching for. A local Claude Code session can
  `claude mcp add icaptain http://icapn.local/mcp`, then: *"build me a pedal that …"* → tool calls.
  **Don't make the agent drive the GUI** (slow/brittle) — give it the API/MCP.
- **Self-describing DSL:** tool schemas + a compact spec served by the device are the agent's source
  of truth; generate the terse agent brief from the same source as the human SPEC where possible.
- **Local vs cloud split:** `icapn.local` + MCP only reachable by an agent on the user's machine (or
  a browser-driving/computer-use agent). A **cloud** agent can't see the USB link → needs the wasm
  compiler + a **device simulator/validator** reachable without hardware (hosted MCP twin); it builds
  & validates against the sim, then a local bridge (or the human) deploys to the physical pedal.
  ⇒ argues for a **device-independent authoring+validation core** that both the real pedal and a
  hosted/simulated twin can expose via the same MCP tool surface.

## 4e. Where does `compile` actually run? (2026-12-08) — the toolchain surface
The device can't compile; the browser authoring page compiles for *humans*; **agents need their own
compile path.** Agent harnesses run in Node/Bun (JS runtime), so the agent can run the compiler
itself. Key honest detail about what "the wasm Nim compiler" *is*:

- Nim compiles **Nim → C → wasm**. So the portable toolchain is actually **two** wasm programs:
  (1) the **Nim compiler** (front-end + C codegen) with the **Nim stdlib `.nim` sources embedded in a
  virtual FS** (emscripten MEMFS `--embed-file`, or WASI preopen) — this satisfies the §4a
  "front-end reads stdlib source off disk" requirement inside the sandbox; and (2) a **C→wasm backend
  (clang + wasm-ld + wasi-libc)**, itself compiled to wasm. Output = the tiny script module (~223 B)
  WAMR runs. **Size caveat:** bundle (2) is the heavy part — clang-in-wasm is tens of MB. Cacheable,
  but real. (Our lever, since the DSL is a *subset*: a future custom AST/VM-bytecode→wasm codegen
  would drop C/clang entirely and shrink the toolchain to a small module. Future optimization.)
- **Three ways an agent gets `compile` (pick per harness):**
  1. **Local npm/jsr package** `@icaptain/compiler` — agent `npm install`s (or fetches) it, imports in
     Node/Bun, instantiates the wasm via the emscripten JS glue (or `node:wasi`), calls
     `compile(nimSrc) -> Uint8Array`. Offline, source never leaves the box; pays the one-time bundle
     download. Natural when the agent can import JS.
  2. **CLI wrapper** `icaptain build sw.nim -o sw.wasm` — wraps the same wasm (or native `nim`+`clang`
     if present). Most natural for a *code* agent (Claude Code): compiling is just a Bash build step
     like any other. Recommended default for CLI-style agents.
  3. **Hosted HTTPS compile endpoint** — `POST {nimSrc} -> wasm`. Tiny client, no local toolchain,
     **works for cloud agents** too; costs: we host it + source leaves the machine. This is also the
     natural home for a hosted MCP "compile/validate twin" (§4d cloud split).
- **Agent loop:** `edit → compile (locally, one of the above) → optionally validate/simulate (run the
  wasm in a JS WASM runtime or WAMR-in-wasm against a software pedal model, no hardware) → deploy
  (device MCP `deploy(wasmBytes)`, or write src+wasm to the drive).` Only the last step touches the
  pedal; everything before it is device-independent — which is what lets a cloud agent build+validate
  before a local bridge/human does the physical deploy.

## 4f. Nimony (Nim-next / future Nim 3/4) — does it help? (2026-12-08, researched)
Nimony = Araq's from-scratch next-gen Nim toolchain, built on **NIF**; stable **0.6.4 (2026-11-29)**,
"6.0.0 in December," moving *fast*, time-based versioning. Verified facts (nimony.org, nim-lang/
nativenif README + docs, issue #2445):

- **Self-contained native backend (`nimony n`):** arkham generates machine code, nifasm writes the
  **ELF / Mach-O / PE image itself** — **no C compiler, assembler, or linker required.** (The default
  `nimony c` still emits C and needs gcc/clang.)
- **★ Targets include `wasm32` AND JavaScript, emitted directly.** nativenif `jorogumo w` / `nimony w`
  (codename "ithaqua", issue #2445 **closed-completed** 2026-09) "writes a `.wasm` binary … no C
  compiler, no linker and no external toolchain in the loop." 32-bit linear memory, shadow-stack, the
  native Nim allocator compiled in with a tiny `mmap`/`munmap` emulation.
- **Cortex-M / Thumb codegen EXISTS in-tree and is tested** (`tests/arkham_m/` Cortex-M corpus; Thumb
  `bkpt`, `{.interrupt.}` pragma, semihosting) — **but Cortex-M is NOT a documented/supported target
  yet** (README lists bare-metal `arm32`/`riscv32`/`avr`; only RV32 shown actually invoked, under
  qemu). Prebuilt hosts shipped: amd64 + arm64 only (no 32-bit ARM host).
- **Caveats:** arkham's register allocator **does not spill** ("running out of registers is an error")
  — firmware-relevant fragility on M0+. Memory model (GC/ORC/manual) **undocumented** on fetched
  pages. **Macro/metaprogramming model differs** — it's a NIF **plugin** system (pragmas kept verbatim
  in IR for plugins), not Nim 2.4's `macro`/`template` as-is; our Enu-style DSL leans on macros, so
  **this must be verified before betting.** No toolchain-size or RAM figures published.

**What nimony actually gets us (ranked):**
1. **★ A far smaller, clang-free browser/agent compiler (the real win — addresses §4e).** Today's
   toolchain is Nim2.4 → C → **clang-in-wasm** (tens of MB). Nimony emits wasm *directly* with no C
   toolchain, and itself targets wasm32/JS — so the *whole compiler* could plausibly run hosted in the
   browser/Node as one self-contained module, dramatically smaller. **Plausible but unverified
   end-to-end** (no size numbers; hosted-in-wasm nimony build not confirmed shipped). Prime spike
   candidate. Runtime model unchanged: scripts still → wasm → WAMR on device.
2. **Watch-list: native Cortex-M Thumb → skip WASM+WAMR entirely.** If the M-profile backend matures,
   compile DSL scripts straight to M0+ machine code — native speed, no interpreter. BUT: Cortex-M
   unofficial; **native code loses WAMR's sandbox/fail-safe** (matters for AI-authored scripts + our
   recovery story); needs PIC/relocation + the recovery harness; no-spill allocator is risky on M0+.
   Not a near-term bet; revisit as it matures (and pairs naturally with an RP2350 move).
3. **Does NOT revive on-device compile.** Still a full compiler needing a real host (amd64/arm64) — it
   makes the *host/browser* compile smaller, not on-pedal. On-device Nim compile stays out.

**Verdict:** promising for exactly one thing now — shrinking the browser/agent compiler. Keep
scripts→wasm→WAMR; consider swapping the *compiler* from Nim2.4+clang to nimony-wasm **once** (a) it
runs hosted-in-wasm at a reasonable size and (b) its macro/plugin system can express our DSL. Both are
spikeable. Too young to commit to; right to keep on the radar.

## 4g. Client reachability — what can actually drive the pedal? (2026-12-08, researched)
Decisive for the "plug pedal into phone, open Claude app, prompt, nothing else" dream. Verified
(Anthropic help center + current guides):

- **Custom connectors (remote MCP) connect from Anthropic's CLOUD, not your device** — "true across
  every Claude client, including claude.ai, Claude Desktop, Cowork, and the mobile apps." Local/private
  servers (incl. `icapn.local` on a phone's USB link) are **unreachable** by a connector.
- **The Claude *app* runs no code on the phone.** Skill "code execution" runs in Anthropic's cloud
  sandbox; Claude Code sessions run on a remote computer (Remote Control) or in the cloud — **never on
  the phone**. iOS apps also can't freely touch USB. ⇒ nothing the iOS app executes can see a pedal
  plugged into that phone.

| Client | Runs code locally? | Can reach `icapn.local` / USB pedal? | Verdict for our flow |
|---|---|---|---|
| **Claude Code on a Mac** | ✅ (shell, tools, net) | ✅ (local net / USB) | **Works** — §4e CLI compile + §4d deploy. Best path today. |
| **Claude *desktop* app (Mac)** | ✅ **local stdio MCP** (`claude_desktop_config.json`) | ✅ via a local `icaptain` MCP bridge on the Mac | **Works** w/ one-time bridge install. "Open app, prompt." |
| **Claude *iOS* app (stock)** | ❌ (cloud/remote only) | ❌ (cloud connector can't see local; no USB) | **Does NOT work** for the pure-iOS dream. |
| **Native iOS companion app (ours, future)** | n/a (it IS the tool) | ✅ local-network entitlement → `icapn.local` (or MFi/ExternalAccessory USB) | **The real answer for iPhone.** Bundles/calls compile, deploys. |

**Bottom line on the dream:** *not* achievable with only the stock Claude iOS app — the two things it
would need (on-device code execution + local-network/USB access to the pedal) are exactly what iOS +
the Claude app lack by design. No cloud-connector shortcut either (pedal tethered to the phone is
local-only; a cloud MCP can only reach a public URL). The clean iPhone answer is the **native
companion app** already on the roadmap. On a **Mac**, it essentially already works (Claude Code, or the
desktop app + a local MCP bridge). *(Owner conflated Claude Code — powerful, real machine — with the
sandboxed consumer app on iPhone; the distinction is the whole answer.)*

## 4h. iOS-only agent authoring — resolved (2026-12-08, checked artifact runtime contract 0.2.107)
Can a **Claude Artifact** (the hosted web-app surface — same tech as the UI simulator, and it renders
inside the iOS Claude app) close the author→compile→deploy loop on iPhone? Checked
`describe_capabilities` directly. What an artifact page *can* do:
- **`sample`** = ask Claude, **including page-provided `tools:[{name,description,inputSchema,execute}]`**
  → an artifact can be a genuine **agentic authoring UI** (prompt → Claude writes/edits Nim → tool
  calls).
- fetch + run the **wasm compiler** (https→https CDN is fine) and **simulate the pedal** in-page.
- **`downloads`** = `downloads.save({filename,data})` — offer the compiled `.wasm` to the viewer (goes
  to Files on iOS; save not guaranteed).
- **`mcp`** = call the viewer's claude.ai connectors — OR **`host:NAME` a local MCP server on the
  viewer's device, _Claude app only_** (= desktop; needs a local process → `server_not_connected` on
  iOS).
What it **cannot** do: there is **no arbitrary-fetch capability** — the only outward reach is `mcp`
(connectors) and `sample` (model). So an artifact **cannot reach `http://icapn.local`** (not a
capability; + https→http mixed-content; + no WebUSB/Serial/MIDI on iOS).

**⇒ Verdict by client:**
- **iOS artifact:** great for **author + compile + simulate** (runs in the Claude app, can be
  agentic via `sample`), but **cannot deploy to the physical pedal** — best it does is
  `downloads.save()` the `.wasm` to Files (then a manual, awkward hop iOS can't really complete).
- **Mac desktop Claude app:** an artifact **can** close the loop via `mcp` + **`host:icaptain`** — a
  local MCP bridge running on the Mac relays to the pedal. Real full loop on Mac.

**How iOS-only agent authoring ACTUALLY works (the answer):**
- *Claude app ↔ our companion app:* no clean real-time bridge (URL-scheme/App-Intents = clunky one-shot
  app-switches; `host:` MCP is desktop-only). **Don't architect around the Claude app driving our app.**
- **★ Our companion app calls INTO Claude (reverse):** the native app embeds the **Anthropic API /
  Agent SDK** and is **its own agent host**. User prompts *inside our app*; the loop runs against
  Claude (cloud model); the **tools execute locally** — compile (bundled wasm or hosted endpoint) +
  deploy (native app has local-network/MFi access to `icapn.local`/USB). *This* is the "plug in, launch
  app, prompt, nothing else" iPhone experience — the app you launch is **ours**, not the Claude app.
- **One UI, three hosts (clean reuse):** the same author+wasm-compile+simulate web UI runs (1) as the
  device-served http page (§4c T1, desktop browsers), (2) as a Claude **artifact** (any client, incl.
  iOS — design/simulate; deploys only where a local MCP bridge exists, i.e. Mac desktop), (3) embedded
  in our **native companion app** (supplies pedal access + API key → closes the loop on iOS). The
  **deploy hop is factored out as an MCP tool surface** (device MCP, or a local bridge) so the same
  tools serve all three.
- *Scrappy no-App-Store middle option:* artifact compiles → `downloads.save()` to Files → an **iOS
  Shortcut** POSTs the `.wasm` to `http://icapn.local/deploy`. Avoids shipping an app, but the
  Files→Shortcut handoff is manual. Note for later; the native wrapper is the real answer.

## 4i. ★ CONVERGED DIRECTION — iOS companion app + bounded reactive DSL (2026-12-08, DECIDED enough to prototype)
**Supersedes the runtime exploration in §4a–§4h for the near term.** The bounded reactive model below
needs **no general VM** — no WASM/WAMR, Lua, or Nim-VM. Those only return if/when we add the optional
Turing-complete escape hatch. v1 (non-script) firmware ships first; this is the parallel script track,
being prototyped by an agent while the main session + user finish v1.

**Product framing**
- **Initial script deliverable = an iOS companion app**: (a) UI to configure the pedal, (b) seamless
  pedal comms + agent-based authoring. A static **GitHub Pages web UI** (similar design) is the
  secondary surface, talking to the pedal over **Web MIDI** (not Safari w/o plugins — accepted; Web
  MIDI browsers exist on iOS; companion app is the recommended vehicle).
- **Comms protocol: leaning MIDI** (USB-MIDI; SysEx for config/deploy). Rationale: **CoreMIDI is the
  one device transport iOS gives for free** (no MFi / local-network hassle) and it unifies config +
  runtime control. Caveats: SysEx is 7-bit + we build our own framing/ack (use standard SysEx Identity
  Request/Reply for handshake/version/capability); **BLE-MIDI** = future wireless (needs BLE HW the
  STD10 lacks). Not fully settled — revisit if something is clearly better.

**The representation (core decision)**
- **Canonical form = a typed node tree / IR** (schema-defined): what the runtime interprets, the
  validator checks, and **the model emits** (via guided generation). It's **not flat config** and
  **not a Turing-complete language** — it's a **bounded reactive-rules model**: persistent + cross-
  switch **state**, **events** (press/release/hold/doubletap/cc/pc/note/…), **conditionals**,
  **cross-references** (switch B reads switch A's live state), **composition** (scenes, radio-groups /
  "exactly one of"), **reactive outputs** (color/label recompute on state change). Expresses the demo
  incl. the selector-drives-button-10 case flat config / Captain geek-mode never could.
- **Why bounded beats both extremes:** flat config can't express *relationships* (the user's lifelong
  MIDI pain); a general language a small on-device model can't reliably *write*. Bounded tree =
  programming-language **power** (those capabilities) without Turing-completeness, AND **guided
  generation constrains output to the schema so the model cannot emit a malformed program** — it only
  has to get *semantics* right, backstopped by a **validator + repair loop**.
- **Serialization:** **JSON canonical** (the tree's natural shape, free everywhere). **YAML offered as
  a nearly-free human view** (Yams on Swift / js-yaml on web; generate-from-tree + re-parse — no
  comment-preserving round-trip promised, fine under Option C).
- **Human authoring surface: Option C first** — a **structured / block editor** (the UI *is* the
  editor; no parser to ship; a syntax error is impossible; maps 1:1 to guided generation). **Open
  sub-decision (deferred): add a small OWN-DSL text surface later (Option B)** — a tiny parser we write
  (Swift + WASM), **NOT** constrained-Nim (Nim-as-surface drags the toolchain back in + iOS can't run
  it).
- **Nim's role = implementation language ONLY:** write the schema/validator/compiler/runtime once in
  Nim → compile to a **Swift lib + WASM** ("one core, two faces"). The model never writes Nim. If a
  Turing-complete escape hatch is ever added (rare genuine computation — e.g. tap-tempo math), *that*
  embedded language could be Nim/Lua, strictly **off** the required small-model path.

**Authoring model (the "no subscription" hard constraint)**
- **⚠️ CORRECTION (agent research 2026-12-08, RE-VERIFY): Apple DISCONTINUED adapter (LoRA) training
  as of OS 27.** Toolkit's last release is v26.0.0 (OS 26 only); an Apple-staff forum reply states
  adapters are no longer supported as of OS 27. **This kills the "LoRA adapter we train on Apple's
  model" idea.** What REMAINS supported and is what we actually depend on: **guided/structured
  generation** (`@Generable` / constrained decoding) + **tool calling**.
- **Path A — Apple Foundation Models as the free fast path** (on-device, no login): stock ~3B model +
  guided generation + **device-DB tool calls** + few-shot + **validate→repair loop**. No fine-tuning
  (can't). A free bonus on Apple-Intelligence devices.
- **Path B — ship our OWN small model = the shippable FLOOR that guarantees "no subscription"**: a
  1.5–3B model (start Qwen2.5-1.5B 4-bit ≈0.9–1 GB; 3B ≈1.8–2 GB) run on-device via **MLX Swift or
  llama.cpp**, schema→**GBNF** constrained decode, **LoRA-tuned on synthetic prompt→tree pairs**. Train
  LoRA **locally for ≈$0** (MLX on the Macs and/or 4-bit QLoRA on the RTX 3060). *Using Claude/an API to
  GENERATE the training data offline is fine — it does not violate the constraint; runtime stays fully
  on-device.* (Verify a 4-bit 3B fits the target iPhone's RAM; default to 1.5B otherwise.)
- **Grammar-friendly schema is the unlock for BOTH paths:** tagged-union nodes (discriminators) so one
  schema → llama.cpp GBNF *and* Apple `@Generable`. Agent made schema.json comply.
- **HARD CONSTRAINT:** must work with an on-device model (Apple's, or one we ship). **No Claude/OpenAI
  subscription may be *required*.** A Claude-SDK path is an optional advanced follow-up, never the floor.
- **Training hardware (user's):** **RTX 3060 8 GB (Ampere — the one to use)** + GTX 1080 8 GB (Pascal
  backup), CUDA, Linux-partitionable; 16 GB Mac mini + base M4 Air (data-gen / eval / MLX); 36 GB M3
  Pro work laptop (avoid). Budget ≤ $500 but likely ≈ $0 (local CUDA / MLX).

**Device DB (critical path for product value)**
- Needs: complete MIDI-control details for many devices; a **canonical-effect taxonomy → device-
  specific name** map (everyone has a "tube screamer," few call it that); a **"sounds-like"
  substitution** map (e.g. maybe DS1 @ low gain ≈ a dimed tube screamer). **Scope the demo to ONE
  fully-mapped device**; design schema for generality. Substitution data is **subjective/curated, not
  derived** → gate behind "suggested substitute" UX. DB-as-tool is what makes small-model authoring
  viable.

**Proof gate (acceptance criteria):** the demo prompt (below) + ~8–15 co-authored "tricky but
realistic" prompts (deliberately including config-pedal-breakers) are **both** the schema-coverage spec
**and** the small-model eval. Commit the direction only if the schema expresses them all AND an
(adapter-tuned) small model authors them through the repair loop.

**Target device (demo):** flexible. Candidates: Sonicake Pocket Master / Donner Pocket X (cheap HW,
static MIDI map = slightly nicer demo), Overloud TH-U (user's phone), Line6 Helix Stadium Native
(user's Mac — definitely capable). Pick by MIDI capability; OK to build a patch + include MIDI info in
the prompt; OK to buy/borrow another device.

**Demo-shortcut discipline:** maintain a **shortcut ledger** (demo shortcut → committed real version)
so demo-only shortcuts never silently become the shipped architecture.

**The demo prompt (verbatim, the north-star use case — may be tweaked):**
```
Please build me a pedal to control my {device}. Here's the button layout.

1 - Digital reverb. White.
2 - Optical tremolo. Bright Yellow.
3 and 4. Amp selection. Fender champ (brownish orange) or Marshal JMC800 (dark yellow). Exactly 1 of the 2 must always be active.
5 - 4 state selector that controls what button 10 does. Cycles between clear/off, blue, purple, and white.
6 - Tube screamer. Green
7 - Big muff. Grey
8 - Flanger. Orange.
9 - Delay. Blue.
10 - activate the state set by button 5. On applies the effects associated with its color. Any effect not mentioned should be turned off. Toggling the switch off turns off the effects mentioned, but doesn't switch the amp. Only on touches the amp.

clear - Fender champ. Reverb.
blue - Fender champ, tube screamer, delay, reverb
purple - JMC800, tube screamer, flanger
white - JMC800, big muff

Holding a button for 2 seconds will let you adjust the paramaters. It will start blinking, and the display will show the param and its value. Rotating the encoder changes the value. Clicking the encoder changes to the next param. Pressing the switch again switches out of param editing. Include at most the 3 highest value params (ex. rate and depth for trem, delay time and wet/dry mix for delay, etc.). Please ask before starting if there's any doubt about what should be included. Holding switches 5 and 10 don't do anything, but the rest go into edit mode.

Exp 1 is wah on/off and Exp 2 is wah position.
```

## 5. Smaller open questions
- Event-handler model vs. a light reactive layer — how much is declarative (`color:`) vs imperative?
- Cross-script state: explicit `export`, or all `var`s visible? Naming for switches/devices.
- How scripts coexist with the frozen v1 fixed-mode config — is "Script" just one more footswitch
  `mode`, with the per-kind editors still there for non-scripted switches? (Braindump says scripted
  switches replace their config UI with "edit on a computer" + a console.)
- Gesture vocabulary (hold durations, taps) — reuse v1's.
- Concurrency/ordering when multiple scripts react to the same inbound MIDI event.

## 6. Relationship to v1
This is a **v2 direction**. v1 ships the frozen fixed-mode SPEC first (it's the stable base + proves
the hardware/USB/LED/radio paths). "Script" mode slots in on top later as one more footswitch mode.
