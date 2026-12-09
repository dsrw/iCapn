# iCap'n — WebAssembly scripting feasibility (wasm3 / WAMR on RP2040)

**Question investigated:** Can Nim compiled to WebAssembly run on wasm3 (or WAMR) on an
RP2040 (Cortex-M0+), and does it fit our constraints (264 KB SRAM)?

**Date:** 2026-12-08 · **Author:** clean-room investigation (offline, no device)
**Toolchains:** Nim 2.4.0, Arm GNU Toolchain 15.3.Rel2 (GCC), Homebrew LLVM/Clang 22.1.8 + lld 22,
wasm3 `@28ecb9a` (2026-09-29, upstream `wasm3/wasm3` main).

---

## VERDICT

**Nim → wasm32: YES — easy and tiny.** A realistic switch handler compiles to a **223-byte**
freestanding MVP `.wasm`; ten handlers combined is **1,102 bytes**. No emscripten, no JS glue,
no post‑MVP features — exactly the subset wasm3/WAMR want.

**wasm3 on RP2040: NO, as‑is — and the blocker is the CPU, not RAM.** wasm3's interpreter is a
*tail‑call‑threaded* "meta machine": every executed opcode tail‑calls the next. On the RP2040's
Cortex‑M0+ (ARMv6‑M / Thumb‑1), **neither GCC nor Clang can emit guaranteed tail calls**:

- GCC 15: `error: cannot tail-call: machine description does not have a sibcall_epilogue
  instruction pattern`. With tail calls disabled (`-DM3_HAS_TAIL_CALL=0`), GCC compiles the
  dispatch to `blx` (a **real call**, `push {…,lr}` / `pop {…,pc}`) — it does **not** optimise it
  to a jump. Each executed wasm op then pushes a native C‑stack frame that only unwinds at the
  end of the run. A loop of a few hundred ops overflows the RP2040's ~8 KB main stack.
- Clang/LLVM 22: the backend **crashes** — `fatal error: failed to perform tail call elimination
  on a call site marked musttail` during ARM instruction selection for ARMv6‑M.

This matches the external evidence: the one published WASM‑on‑Pico study reports a WAMR execution
time on the Pico but **no wasm3 execution time** — consistent with wasm3 not actually running
there. wasm3's documented embedded wins are all on **Thumb‑2** cores (Cortex‑M4/M7/M33) and
Xtensa/RISC‑V, which *do* support sibcall tail calls.

**Conditional paths to "yes":**
1. **Switch wasm3 → WAMR** (recommended). WAMR's classic and "fast" interpreters are
   switch/loop‑dispatched (no tail‑call dependency) and run on M0+. Same RAM model as below;
   ~56–59 KB interpreter text (cited, Cortex‑M4F). **This is the recommended runtime for RP2040.**
2. **Patch wasm3 to a trampoline dispatch** (each op *returns* the next op pointer; a top‑level
   loop calls it). Converts recursion → iteration and removes the tail‑call requirement. This is a
   non‑trivial fork of wasm3's hot path and loses its speed story. Not recommended unless WAMR is
   ruled out.
3. **Move to RP2350 (Pico 2, Cortex‑M33 / ARMv8‑M).** Thumb‑2 supports sibcalls; wasm3 then builds
   and runs normally. Hardware is fixed as RP2040 here, so this is a future‑board note only.

**RAM is NOT the binding constraint for this subsystem.** With the right config (one combined
module, embedded build profile) the whole 10‑handler scripting runtime measures **~82 KB**, of
which **64 KB is the single shared wasm linear‑memory page** — leaving ~180 KB for the firmware.
The decisive design rule is **one combined module, not ten separate ones** (ten separate instances
≈ 740 KB → impossible).

---

## Measured numbers

### Flash (interpreter code size) — wasm3 core, Cortex‑M0+, GCC `-Os`

| Build | text (flash) | data | bss (static RAM) |
|---|---:|---:|---:|
| wasm3 full feature set (validator + atomics + exceptions + snapshots) | 120,903 B (~118 KB) | 0 | 4 B |
| wasm3 **embedded profile** (features off, `d_m3MaxFunctionStackHeight=256`) | 95,710 B (~93 KB) | 0 | 0 B |

Flash is a non‑issue: the RP2040 runs from external QSPI (commonly 2–16 MB; see *Flash* note).
Static RAM (`.bss`/`.data`) is ~0 — wasm3 allocates everything from the heap at runtime.

### RAM at runtime — measured by loading/running the Nim modules in an instrumented wasm3

Measured on a host build of wasm3 (embedded profile, `d_m3GuardedMemory=0` so the linear‑memory
page is allocated through the normal allocator exactly as it is on a no‑MMU RP2040), with a
counting allocator interposed on wasm3's `calloc`/`realloc`/`free`. Runtime operand stack = 4 KB.

| Phase | 1 handler (223 B wasm) | 10 handlers, **one module** (1,102 B wasm) |
|---|---:|---:|
| Environment | 409 B | 409 B |
| + Runtime struct + 4 KB operand stack | 6,489 B | 6,489 B |
| + ParseModule + LoadModule (**+64 KB linear memory**) | 74,401 B | 75,934 B |
| + compile & run all handlers (M3 code pages) | **74,437 B** | **82,438 B** |
| wasm3 code pages (1 KB each) | 1 | 5 |

- **One combined 10‑handler module: ~82 KB total resident RAM.**
- **64 KB (78 %) is the mandatory single wasm linear‑memory page** shared by all handlers.
- Marginal cost of each extra handler in the same module ≈ **0.9 KB** (M3 code + function struct).
- Ten *separate* modules would be ~10 × 74 KB ≈ **740 KB → does not fit 264 KB.** Combine them.

### Why config matters: `M3Runtime` struct size (host `sizeof`)

| Config | `sizeof(M3Runtime)` | note |
|---|---:|---|
| wasm3 desktop defaults (`d_m3MaxFunctionStackHeight=8000`) | **49,568 B** | compiler scratch arrays inline in the runtime |
| **embedded profile** (`=256`, features off) | **1,968 B** | 25× smaller — this tuning is mandatory |

The runtime embeds `M3Compilation`, whose `wasmStack[]`/`typeStack[]`/`m3Slots[]` arrays scale with
`d_m3MaxFunctionStackHeight`. The desktop default alone would burn ~48 KB; the embedded profile
cuts it to ~2 KB. (These arrays are compile‑time only but live for the runtime's lifetime.)

### Nim → wasm32 artifacts

| Module | `.wasm` size | linear memory | operand/native needs |
|---|---:|---|---|
| `handler.nim` (1 switch) | **223 B** | 1 page = 64 KB (`min=max=1`) | 8 KB wasm shadow stack inside the page |
| `handler10.nim` (10 switches, 1 module) | **1,102 B** | 1 page = 64 KB (shared) | same page |

Compiled Nim is a clean **MVP (WebAssembly 1.0)** module — verified by section dump:
TYPE/IMPORT/FUNCTION/TABLE/MEMORY/GLOBAL/EXPORT/CODE only; opcodes are base integer ops
(`i32.load8_u`, `i32.store8`, `i32.add`, …). **No bulk‑memory, SIMD, reference‑types, multi‑value,
sign‑extension, or threads** — i.e. nothing wasm3/WAMR lack. One mutable global (the shadow‑stack
pointer); module state lives in the data segment.

---

## The sample Nim handler

```nim
# iCap'n sample switch handler — clean-room. Compiles to freestanding wasm32.
# Host import ABI: functions provided by firmware in module "env".
proc hostSendMidiCC(ch, cc, val: int32) {.importc: "sendMidiCC",
  codegenDecl: "__attribute__((import_module(\"env\"),import_name(\"sendMidiCC\"))) $# $#$#".}
proc hostSetLed(switch, rgb: int32) {.importc: "setLed",
  codegenDecl: "__attribute__((import_module(\"env\"),import_name(\"setLed\"))) $# $#$#".}
proc hostGetShared(id: int32): int32 {.importc: "getShared",
  codegenDecl: "__attribute__((import_module(\"env\"),import_name(\"getShared\"))) $# $#$#".}

var toggled {.global.}: bool = false      # per-switch state, lives in linear memory

proc onPress(switch: int32) {.exportc: "onPress", cdecl.} =
  toggled = not toggled                   # toggle a bool
  if toggled:
    hostSendMidiCC(0'i32, 20'i32, 127'i32)  # send a MIDI CC
    hostSetLed(switch, 0x00FF00'i32)        # set LED color from state
  else:
    hostSendMidiCC(0'i32, 20'i32, 0'i32)
    hostSetLed(switch, 0x000000'i32)
  let shared = hostGetShared(1'i32)         # read a shared var
  if shared > 64'i32:
    hostSetLed(switch, 0x0000FF'i32)
```

**Result:** `onPress` exported, three `env.*` imports, 223‑byte `.wasm`. The ten‑handler variant
(`onPress0`…`onPress9`, a shared `array[10,bool]`) is 1,102 bytes and the model for production:
**one module, many exported handlers, one shared linear memory.**

### Nim build recipe that works (freestanding wasm32)

- `--cpu:wasm32 --os:any` (Nim has a native `wasm32` CPU — no CPU spoofing needed).
- `--mm:arc -d:useMalloc` — `--mm:none` fails (`osalloc.nim: Port memory manager to your
  platform`); `-d:useMalloc` routes the (unused) allocator to `malloc`, which becomes a wasm import
  that a non‑allocating handler never calls. `-d:danger --panics:on --exceptions:goto`,
  `--noMain --opt:size`, trace off.
- Nim emits C; compile with **Clang 22 `--target=wasm32 -nostdlib -ffreestanding`** and link with
  **`wasm-ld --no-entry --allow-undefined --gc-sections --export=<handlers>
  --initial-memory=65536 --max-memory=65536 -z stack-size=8192`**.
- Freestanding wasm has no libc headers: supply ~4 tiny shim headers
  (`string.h/stdlib.h/stdio.h/signal.h`) plus a ~6‑line `memcpy/memset/memmove/memcmp/strlen`.
  `--gc-sections` strips the rest of the Nim runtime; the host functions become `env` imports.

> Note: the browser‑hosted "WASM‑compiled Nim compiles the script" build model is orthogonal and
> fine — the *output* is this same freestanding `.wasm`. The on‑device side ships a compiled
> artifact (USB mass‑storage or SysEx) and only *loads* it; it never compiles Nim.

---

## Host import ABI sketch

The wasm module is pure logic; all I/O is host imports (module `"env"`). wasm3 supports host
functions cheaply via `m3_LinkRawFunction(module, "env", name, signature, &cfn)`; the signature is
a terse string (`"v(iii)"` = void(i32,i32,i32), `"i(i)"` = i32(i32)). Each link is a couple of
small allocations (measured: +36 B for three imports). No per‑call allocation.

| Import (`env.*`) | Signature | Firmware action |
|---|---|---|
| `sendMidiCC(ch, cc, val)` | `v(iii)` | queue MIDI CC on internal or external port |
| `sendMidiRaw(ptr, len)` | `v(ii)` | arbitrary MIDI bytes (ptr into module linear memory) |
| `setLed(switch, rgb)` | `v(ii)` | set palette/LED color for a switch |
| `setLabel(switch, ptr, len)` | `v(iii)` | screen label (UTF‑8 in linear memory) |
| `getSwitch(switch)` | `i(i)` | read another switch's state |
| `getShared(id)` / `setShared(id, val)` | `i(i)` / `v(ii)` | shared key/value vars across handlers |
| `now()` | `i()` | ms timestamp (for hold/doubletap timing) |

**Events in:** the firmware calls the module's **exports** — `onPress(switch)`,
`onRelease(switch)`, `onHold(switch)`, `onMidiIn(status, d1, d2)` — i.e. the dispatch is
host→wasm for events and wasm→host for effects. For "pointer+len" imports the host reads/writes the
module's single linear memory (`m3_GetMemory`). This maps cleanly onto Nim: a handler is just an
`exportc` proc, and host functions are `importc` procs with the `import_module/import_name`
`codegenDecl` shown above. Hot‑reload = swap the module: tear down the runtime, `m3_ParseModule` +
`m3_LoadModule` the new artifact, re‑link imports (~tens of ms, ~82 KB churn).

---

## RAM budget vs 264 KB (recommended config: one combined module)

| Item | RAM |
|---|---:|
| wasm3/WAMR static (`.bss`/`.data`) | ~0 KB |
| Environment + runtime struct | ~2.4 KB |
| Operand stack (tunable; 4 KB used here) | 4 KB |
| Module structs + M3 code pages (10 handlers) | ~6 KB |
| **Linear memory — one shared 64 KB page** | **64 KB** |
| **Scripting subsystem total** | **~82 KB** |
| Remaining for firmware (USB, MIDI, display/LVGL, buffers) | **~182 KB** |

**Lever to shrink the 64 KB:** standard MVP wasm memory is 64 KB‑page granular, so one page is the
floor. The current wasm3 main supports the **custom‑page‑sizes** proposal (`memory->pageSize`),
which could drop a page to e.g. 8 KB — but LLVM support is experimental and wasm3‑specific, so this
is a *future* optimization, not a dependency. With one shared page it is unnecessary anyway.

---

## Risks

1. **(Showstopper for wasm3 on M0+) No guaranteed tail calls on ARMv6‑M.** Measured on both GCC 15
   and Clang 22. wasm3's recursive threaded dispatch overflows the native stack. → Use WAMR
   (switch dispatch) or RP2350. This is the single finding that decides the runtime choice.
2. **64 KB linear‑memory floor.** Unavoidable in MVP wasm; fine as one shared page, fatal if you
   instantiate ten separate modules. Design mandates one combined module.
3. **Config tuning is mandatory.** Default wasm3 build makes `M3Runtime` ~48 KB and flash ~118 KB;
   the embedded profile brings these to ~2 KB / ~93 KB. Shipping defaults would waste ~46 KB RAM.
4. **WAMR footprint is higher than wasm3** (interpreter ~56–59 KB text vs ~93 KB here is comparable
   on flash; WAMR runtime RAM overhead is somewhat larger but still dominated by the 64 KB page).
   Needs an on‑device confirmation once a WAMR M0+ port is stood up.
5. **Interpreter speed on M0+.** Even WAMR is ~30–50× slower than native (cited bubble‑sort). Fine
   for event handlers (a press does a handful of ops); **not** for per‑sample DSP. Keep handlers
   event‑driven and short.
6. **Flash size unconfirmed.** RP2040 has no internal flash; the MIDI Captain uses external QSPI
   (commonly 2–16 MB). Could not confirm the STD10's exact size offline — it needs `picotool info`
   over USB (BOOTSEL), which is reserved for the human operator. Flash is not the binding
   constraint at either extreme.

---

## Recommended concrete config

- **Runtime: WAMR** (classic interpreter first for smallest/simplest; evaluate "fast interpreter"
  for speed) — not wasm3 — on the RP2040. Switch‑dispatched → no tail‑call dependency on M0+.
  (Keep wasm3 as the option on a future RP2350/M33 board, where it builds and runs unmodified and
  is faster/smaller.)
- **Module layout: ONE combined module** exporting all ~10 handlers, sharing one 64 KB linear
  memory and one runtime. Never one module per switch.
- **wasm3 (if/when used) build flags:** `-Os -ffunction-sections -fdata-sections -DNDEBUG`
  plus the embedded profile: `-Dd_m3MaxFunctionStackHeight=256 -Dd_m3MaxConstantTableSize=64
  -Dd_m3MaxNativeStack=<main-stack-budget> -Dd_m3HasGasMetering=0 -Dd_m3HasAtomics=0
  -Dd_m3HasStackSwitching=0 -Dd_m3HasExceptionHandling=0 -Dd_m3HasSnapshots=0 -Dd_m3HasTypedRefs=0
  -Dd_m3HasMemory64=0 -Dd_m3HasMultiMemory=0 -Dd_m3VerboseErrorMessages=0 -Dd_m3RecordBacktraces=0`
  (and set the runtime stack‑limit / `d_m3MaxNativeStack`).
- **Nim scripts:** `--cpu:wasm32 --os:any --mm:arc -d:useMalloc -d:danger --panics:on
  --exceptions:goto --noMain --opt:size`; link freestanding with `wasm-ld --no-entry
  --allow-undefined --gc-sections --initial-memory=65536 --max-memory=65536 -z stack-size=8192`
  and the `env` import attributes. Keep handlers allocation‑free (no GC pressure).
- **Budget:** plan ~90 KB for the scripting subsystem (one module, 64 KB page, headroom), leaving
  ~170 KB for the rest of the firmware.

---

## Appendix — repro steps

All work under `/private/tmp/.../scratchpad`; wasm3 cloned to `wasm3-src/wasm3` (untrusted; paths
passed as args). Env: `source /Volumes/Data/scott/opt/picoenv.sh` (sets `PICO_SDK_PATH` and puts
`arm-none-eabi-*` on PATH). Clang/lld: `/opt/homebrew/opt/llvm@22/bin`,
`/opt/homebrew/Cellar/lld@22/22.1.8/bin/wasm-ld`.

**1. wasm3 core → Cortex‑M0+, measure flash/static RAM** (embedded profile):
```
EMBED="-Dd_m3MaxFunctionStackHeight=256 -Dd_m3MaxConstantTableSize=64 -Dd_m3MaxNativeStack=0 \
 -Dd_m3HasGasMetering=0 -Dd_m3HasMultiMemory=0 -Dd_m3HasMemory64=0 -Dd_m3HasTypedRefs=0 \
 -Dd_m3HasAtomics=0 -Dd_m3HasStackSwitching=0 -Dd_m3HasSnapshots=0 -Dd_m3VerboseErrorMessages=0 \
 -Dd_m3RecordBacktraces=0 -Dd_m3EnableStrace=0 -DM3_HAS_TAIL_CALL=0"
for f in m3_bind m3_code m3_compile m3_core m3_deterministic m3_env m3_exec m3_function \
         m3_info m3_module m3_parse m3_validate m3_xxh64; do
  arm-none-eabi-gcc -mcpu=cortex-m0plus -mthumb -Os -ffunction-sections -fdata-sections \
    -DNDEBUG $EMBED -std=gnu99 -I source -c source/$f.c -o out/$f.o
done
arm-none-eabi-size -t out/*.o      # -> text 95,710 (embedded) / 120,903 (full features)
```
(`-DM3_HAS_TAIL_CALL=0` is *required* for M0+ to compile at all; the resulting binary is still not
viable — see the tail‑call disassembly below.)

**2. Prove the tail‑call blocker:**
```
# GCC, tail calls off: dispatch is a real call, not a jump
arm-none-eabi-objdump -d out/m3_compile.o | awk '/<op_i32_Add_ss>:/,/^$/'
#   ... blx r3 ; add sp,#20 ; pop {r4,r5,pc}     <-- blx = call, frame per op

# Clang, musttail on ARMv6-M: backend crash
clang --target=thumbv6m-none-eabi -mcpu=cortex-m0plus \
  -isystem <arm-gnu>/arm-none-eabi/include -Os $EMBED -c source/m3_compile.c -o /tmp/x.o
#   fatal error: failed to perform tail call elimination on a call site marked musttail
```

**3. Nim switch handler → wasm32:** see `nim-wasm/{handler.nim,handler10.nim,panicoverride.nim,
nim.cfg,inc/*,libcshim.c}`. Build:
```
nim c --compileOnly --nimcache:nc handler.nim          # cfg: --cpu:wasm32 --os:any --mm:arc
                                                        #      -d:useMalloc -d:danger --noMain ...
clang --target=wasm32 -nostdlib -ffreestanding -Os -Iinc -I<nimlib> -c nc/*.c libcshim.c
wasm-ld --no-entry --allow-undefined --gc-sections --strip-all \
  --initial-memory=65536 --max-memory=65536 -z stack-size=8192 \
  --export=onPress *.o -o handler.wasm                  # -> 223 B (1,102 B for 10 handlers)
llvm-objdump --section-headers handler.wasm ; strings -n2 handler.wasm   # verify MVP + imports
```

**4. Measure runtime RAM:** host build of wasm3 (embedded profile, `-Dd_m3GuardedMemory=0`) with a
counting allocator interposed via `-Dcalloc=dbg_calloc -Dfree=dbg_free -Drealloc=dbg_realloc` on
`m3_core.c`; harness (`work/harness.c`, `work/harness10.c`) does `NewEnvironment → NewRuntime →
ParseModule → LoadModule → LinkRawFunction ×3 → FindFunction → CallV` and prints live/peak bytes
per phase. Results reproduced in the RAM table above.

---

## Sources (external)

- WASM on microcontrollers incl. Raspberry Pi Pico (wasm3 vs WAMR footprint/energy):
  https://arxiv.org/html/2512.00035 — reports WAMR Pico execution time but **no wasm3 Pico
  execution time**, and wasm3 ≈ 2.1× smaller combined footprint than WAMR on the Pico.
- WAMR interpreter sizes (Cortex‑M4F, bloaty): ~56.3 K classic / ~58.9 K fast / ~29.4 K AoT —
  https://components.espressif.com/components/espressif/wasm-micro-runtime
- WAMR fast‑vs‑classic interpreter design (switch/loop dispatch, load‑time handler resolution):
  https://intel.com/content/www/cn/zh/developer/articles/technical/webassembly-interpreter-design-wasm-micro-runtime.html
- wasm3: https://github.com/wasm3/wasm3 (min reqs ~64 KB code / ~10 KB RAM for the classic config).
- WAMR: https://github.com/bytecodealliance/wasm-micro-runtime
- Nim wasm3 binding (if embedding wasm3 from Nim host code is ever wanted): https://github.com/beef331/wasm3
