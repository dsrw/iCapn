# Shrinking the Nim VM to run on an RP2040 (264 KB SRAM)

**Author:** research pass, 2026-12-08. All RAM/size numbers below are from real builds on this
machine (Nim 2.4.0 source tree at `/Volumes/Data/scott/src/github.com/nim-lang/Nim`, macOS arm64,
`/usr/bin/time -l` "peak memory footprint"). Harnesses live in
`/private/tmp/claude-501/s/695932687847/scratchpad/nimshrink/`.

---

## 0. Verdict (Go / No-Go) and the realistic RAM number

**Two different questions, two different answers:**

| Goal | Verdict | Realistic RAM | Effort |
|---|---|---|---|
| **(C) Stock Nim VM *compiles+runs* scripts on-device** (the literal wish) | **NO-GO** | **~9.5 MB floor** even after every host-level lever (slim + ARC). ~36× over 264 KB. The cost is structural: the front-end holds the whole sem'd `system` graph as GC'd ref trees *before it can run one instruction*, and reads stdlib **source off disk** to do it. | — |
| **(B) Fork the VM: host prebakes bytecode + a serialized graph slice; device runs an *execution-only* engine** | **QUALIFIED GO** | **~100–180 KB** for the VM subsystem (descriptor-table variant, §5), **or ~150–400 KB** (reconstruct-minimal-graph variant) — borderline but it *fits*, leaving room for the rest of the firmware. | Multi-week hard fork of `vm.nim`/`vmgen.nim` + a new serializer. |

**Bottom line:** You cannot run the *compiler* on the chip (no amount of trimming closes a 36× gap).
But you **can** run **execution-only Nim-VM bytecode** on the chip if you prebake on the host. That is
exactly **option B** in `SCRIPTING-DRAFT.md §4` — and this pass found two things that make B *more*
tractable than §4a assumed:

1. **Nim 2.4.0 in this tree ships a brand-new register-based, packed-memory VM** (`vmmem`/`vmlayout`/
   `vmvalue`), not the old PNode-per-value VM. Its *execution state* is compact (bytecode = 8 bytes/
   instr; values live in flat VM-owned memory regions, not GC'd PNodes). The RAM disaster is entirely
   in the **front-end graph**, not the executor.
2. **This tree already ships a serializer** — NIF (`compiler/ast2nif.nim`, `nifstreams`,
   `icnifcore.nim`, plus the `dist/nimony` NIF stack). §4a's claim "Nim ships no such serializer" was
   true of the *old* rodfile/`ic/packed_ast` path (removed here), but is **wrong for this tree**. The
   serializer alone does **not** solve RAM (deserializing rebuilds the same ref objects); the RAM win
   comes from serializing only the *reachable subset*. NIF is the transport, subsetting is the lever.

**Is the result "Nim enough"?** Yes, with honest cuts. The executed language is real Nim value
semantics and real VM opcodes. What you lose on-device: **macros/templates at runtime** (they run on
the host at bake time — fine, that's where the DSL surface belongs anyway), the parser, and
compile-time FFI. What you *keep* that option A (host-compile-to-native) loses: **drive-resident,
reflash-free scripts** — the device loads prebaked `.icvm` bytecode blobs from the USB drive, so
hot-reload survives. Option B is actually *closer* to the original wish than option A, at the price
of a serious VM fork.

---

## 1. Re-measurement: slim system, ARC, and where the 14 MB really goes

### 1a. Reproduced baseline (control)

The scratchpad harness runs `proc add(a,b:int):int=a+b; let x=add(2,3)` via `compiler/nimeval`
(`createInterpreter` + `evalScript`). Rebuilt in this environment (`-d:release --opt:size`, ORC, no
slim):

| Build | peak footprint | max RSS | binary |
|---|---|---|---|
| Baseline (ORC, no slim) — matches the ~14 MB prior number | **14.19 MB** | 18.6 MB | 8.32 MB |

(Prior tonight's number was 14.14 MB / 18.6 MB / 7.9 MB — reproduced to within noise. The ~0.4 MB
binary delta is this tree's exact compiler revision, `v2.4.0`, HEAD `14991af74`.)

**Aside / data-quality note:** the harness actually **SIGSEGVs** at the result-extraction step
(`selectUniqueSymbol`/`getGlobalValue`) — the stock `nimeval` REPL glue is not fully wired to 2.4.0's
*new* VM. This does **not** affect the RAM figures: peak footprint is reached during `system` sem,
long before extraction (proven by the clean stage-1 run below). It *is* a warning that building on
`nimeval` means tracking a fast-moving, not-yet-settled target.

### 1b. Where the 14 MB goes — staged measurement

I split the harness to measure each phase's peak:

| Stage | What it does | peak footprint |
|---|---|---|
| **stage-1** | `createInterpreter` only = parse + sem of `system` module, **no script run** | **14.21 MB** |
| **baseline** | stage-1 **plus** `evalScript` of the 2-line script | 14.19 MB |

**The entire footprint is the `system` module's semantic graph. Executing the script adds ~0 MB.**
Live GC heap right after `createInterpreter`: `getOccupiedMem() = 10.5 MB` (totalMem 13.7 MB ≈ the
footprint). This is the single most important measurement in the report: **the enemy is holding all
of `system.nim` as sem'd `ref` trees, not the VM executor.**

Object sizes driving that 10.5 MB (measured `sizeof`): `TSym = 176 B`, `TType = 128 B`,
`TNode = 40 B`. 10.5 MB at those sizes is on the order of tens of thousands of syms/types and ~100 k
nodes — i.e. all of `system` and its transitive imports, kept resident.

### 1c. Slim system — RE-MEASURED

The prior test did **not** use it (original `runvm.nim` has no such define — confirmed). Passing
`nimPreviewSlimSystem` as a **define into the interpreted environment** (so the `system` the VM sems
is the trimmed one):

| Build | peak footprint | Δ vs baseline |
|---|---|---|
| Baseline (ORC) | 14.19 MB | — |
| **+ `-d:nimPreviewSlimSystem`** | **10.88 MB** | **−3.26 MB (−23 %)** |

Real, free, and it stacks with ARC. Binary size unchanged (it trims the *interpreted* graph, not the
host binary).

### 1d. Memory manager — ARC vs ORC (and the "mandates ORC" claim)

§4a said the VM "mandates ORC." At the **build** level that's not true — the harness compiles **and
runs correctly under `--mm:arc`**:

| Build | peak footprint | Δ |
|---|---|---|
| ORC | 14.19 MB | — |
| **ARC (`--mm:arc`)** | **12.65 MB** | **−1.54 MB (−11 %)** (no cycle-collector bookkeeping) |

Also important: **ORC already works on the RP2040** — the firmware's own `probe/build_pico.sh` builds
with `--mm:orc -d:useMalloc --os:any --cpu:arm -d:checks:off`. So baseline **wall #1** (osalloc
"port memory manager") is *already solved* in your firmware config via `-d:useMalloc`. The real
blocker was **wall #2**: the front-end reads stdlib **source** and sem-analyses at runtime
(`pathutils.copyFile`, filesystem). The split-VM design (§3–§5) removes the front-end entirely, so
wall #2 never fires.

ARC's caveat: it won't *free* the cyclic PType/PSym graph (no cycle collector). On a device that loads
a static graph once and runs forever, never-freed is **fine** — the graph is immortal anyway. ARC is
the right MM for the device executor.

**Stacked host-level levers (slim + ARC):** projected ~**9.5 MB** (−33 %). Still **~36× over 264 KB.**
This is the proof that trimming the *stock* path cannot reach the chip — hence B, not C.

---

## 2. The new VM architecture (what changed, and why it matters)

`compiler/vmdef.nim` + `vmmem.nim` describe a VM that is *much* friendlier to this project than the
old one the baseline assumed:

- **Register/bytecode:** one instruction = one 64-bit word (opcode + A/B/C, 16 bits each), optional
  trailing 64-bit `W` immediate. `TCtx.code: seq[TInstr]` — **8 bytes/instruction.**
- **Packed value memory (`vmmem`):** all VM values live in VM-owned *regions* (stack segments,
  globals bump-area, const bump-area, heap chunks). Values are laid out like the C backend. Scalars
  in registers widen to 64 bits; aggregates occupy consecutive slots / packed memory. **Values are
  NOT GC'd PNodes.** `NimNode`/`typedesc` are 32-bit *handles* into side tables, reference-counted and
  only created by macro-ish opcodes.
- **This means the executor's own footprint is tiny.** A handful of small handlers = a few KB of
  bytecode + a small packed stack + a small heap. The 14 MB has nothing to do with execution.

**The couplings that make a naïve split hard (the two hard problems):**

1. **Codegen is lazy and interleaved with execution.** `execProc` → `genProc(c, sym)`; the inner-loop
   `pushCall` → `compile(c, callee)` which is `genProc` memoized on `procToCodePos[s.id]`. So today the
   device would need `vmgen` + the typed AST of every proc, and would generate bytecode *as it runs*.
   → **Fix:** on the host, force-compile the entire reachable call graph ahead of time, serialize
   `procToCodePos`+`code`, and stub `compile()` to a pure table lookup that errors on a miss. Then
   `vmgen` and the typed ASTs are not needed on-device.
2. **Some opcodes still deref live `PType`/`PSym` at runtime.** Catalogued from `vm.nim`/`vmmem`/
   `vmlayout`/`vmvalue`:
   - `opcInitObj` (W=type) → `initObj` **walks the PType tree** (fields via `PNode` reclists,
     `baseClass` chain) to set object type-headers and recurse into aggregate fields.
   - layout/sizing (`vmSizeOf`, `fieldOffset`, `elemSize`, `memKind`) walk PType — **but results are
     cached in `LayoutCache` keyed by `ItemId`.** Pre-populate the cache and the walk never happens.
   - `regToNode`/`nodeToReg`/`loadValue`/`storeValue` (PType-driven) fire **only at the call/global
     boundary** (marshalling values ↔ PNode). Event handlers that take primitives and return nothing
     avoid them almost entirely.
   - `opcToStr`/`opcRepr`/`opcOf`/`opcIs`, and all the `opcN*` macro/NimNode opcodes, deref PType/
     PNode/PSym. A macro-free DSL that avoids `repr` doesn't hit most of these.
   → **Fix:** replace PType derefs with a **baked, flat type-descriptor table** indexed by a small
   type-id (16/32-bit) that a modified `vmgen` writes into the `W` immediates (§5, variant S2). Then
   the executor needs **zero live PType/PSym** for the common path.

---

## 3. Split-VM / prebaked-graph feasibility (the centerpiece)

### 3a. The architecture

```
HOST (stock Nim 2.4.0, unchanged language)           DEVICE (forked exec-only engine, RP2040)
──────────────────────────────────────────          ─────────────────────────────────────────
parse + sem + transf + injectdestructors    ─┐
  for each switch script (.nim) + the          │     load .icvm blob from USB/QSPI
  curated vmlib (MIDI/LED/color helpers)        │        │
force-compile the WHOLE reachable call graph    ├──▶  fill a trimmed PCtx:
  (drive genProc transitively from the             bytecode   code: seq[TInstr]
  entry procs; nothing left lazy)                 + tables     procToCodePos, callShapes,
emit:                                                           branchTables, const bytes,
  • bytecode (code) + procToCodePos                             typedesc table, callbacks,
  • callShapes / procShapes / branchTables                      entry-point map
  • const segment bytes (string lits, consts)       │
  • a FLAT type-descriptor table (layout +          │     rawExecute(pc_of_onPress, frame)
    init-recipe + memKind), keyed by type-id        │        — no parser, no sem, no vmgen,
  • callback name→index bindings                     │          no PType walks (S2)
  • entry map: (switch, event) → proc-id → pc    ─┘
serialize via NIF (ast2nif/icnifcore/nifstreams)
```

The device **never** parses source, never sems, never generates code. Wall #2 (filesystem/copyFile)
is gone because the front-end modules are not linked. Hot-reload is preserved: the device loads a new
`.icvm` blob (bytecode + tables) from the drive — no reflash, no on-device compile.

### 3b. Exactly what `vm.nim` needs at runtime (the executable subset)

From `TCtx` (`vmdef.nim:383`), the fields the executor actually reads in `rawExecute`:

**Keep (serialize/reconstruct):** `code`, `debug` (droppable, §4), `mem: VmMemory`, `layouts:
LayoutCache` (prebaked), `globalAddrs`/`constAddrs` (keyed by ItemId — rekey to small ids),
`branchTables`, `callShapes`, `procShapes`, `callbacks`/`callbackIndex`, `procToCodePos`, `config`
(a *stub* — only a few fields read: `maxLoopIterationsVM`, `maxCallDepthVM`, trace flags), `cache`
(IdentCache — needed only for ident/bindSym opcodes; droppable with macros off).

**Drop (codegen-only):** `prc: PProc`, `semCtx`, `templInstCounter`, `ffiSites`, `vmstateDiff`,
`comesFromHeuristic`, `callsite`, `locals: IntSet`. These exist only for genProc / macro expansion.

**The hard dependency:** `VmMemory.types*: seq[PType]`, `procs*: seq[PSym]`, `nodes*: seq[PNode]` —
the handle tables. For a macro-free DSL, `nodes` is ~empty; `procs` is only needed if the DSL takes
first-class proc values (avoid it → empty); `types` is needed by `initObj`/`opcOf`/`opcToStr`. The
two implementation variants (§5) differ precisely in how they satisfy `types`.

### 3c. Does NIF help?

NIF (`ast2nif.nim`, 4830 LOC; `nifstreams`; `icnifcore.nim` "Stage-1 IC port") serializes AST
(PSym/PType/PNode) to a token stream. **It is the right transport for the blob.** But note: a naïve
"serialize the whole module graph, deserialize on device" **does not help RAM** — you'd rebuild the
same 10.5 MB of ref objects. The win is only realized by **serializing the reachable subset** (the
handful of types/procs the scripts actually touch) **plus** the prebaked bytecode so no codegen is
needed. So: NIF = transport; *subsetting + prebaked bytecode* = the RAM lever. Use NIF, but only for
the pruned slice.

---

## 4. Memory levers (enumerated, quantified where measured)

| Lever | Effect | Measured / estimated |
|---|---|---|
| `-d:nimPreviewSlimSystem` (into interpreted env) | trims `system` graph | **−3.26 MB (−23 %)**, measured |
| `--mm:arc` instead of ORC (device executor) | no cycle-collector; never-free is fine for an immortal graph | **−1.54 MB (−11 %)**, measured; stacks with slim → ~9.5 MB |
| **Strip the front-end** (don't link parser/sem/transf/vmgen) | removes the need to hold typed ASTs + idents + sem tables; **this is the whole ballgame** | removes the ~10.5 MB graph entirely in the split design |
| **De-pointer types** (baked type-descriptor table, S2) | eliminates live `PType`/`PSym` at runtime | reduces graph residency to ~0; biggest surgery |
| Drop `TCtx.debug: seq[TLineInfo]` on device | ~12–16 B per instruction | saves 15–60 KB for a real script set; replace with 1 dummy |
| Cap VM stack segments + heap | `VmMemory` stack/heap are sized by config | bound to 8–32 KB each (vs host's grow-on-demand) |
| `-d:danger` / `--panics:on` / `-d:checks:off` | bounds/overflow checks off (firmware already uses `-d:checks:off`) | mostly binary/speed; negligible on the graph |
| Disable VM FFI + compile-time FFI (`hasFFI` off) | drops `vmffi`, `ffiSites` | small RAM, meaningful binary |
| Strip docgen/rst/jsgen/cgen/nimsuggest from the compiler-as-lib | not imported by the exec core once `vm.nim` imports are gated | flash only |
| BiTable/string interning for the const segment | dedupe string literals | minor; consts are already bytes |
| Cap `maxLoopIterationsVM`/`maxCallDepthVM` | bounds frame memory | safety, small RAM |

---

## 5. Minimal useful subset + RAM budget

### 5a. The language the DSL actually needs (from `SCRIPTING-DRAFT.md`)

The DSL surface (`on press:`, `color:`, `in clean:`, `send cc(...)`, `SELECT.held`) is **macros/
templates** — these expand on the **host** at bake time. What must *execute on-device* is the
expanded, imperative handler bodies:

- **Types:** `int`/`bool`/`char`/`enum`, `string`, `seq[T]`, small **value objects/tuples**
  (MidiMsg, Color, Pad), `range`/`set` for small bitmasks. **No** generics-at-runtime (monomorphised
  on host), **no** closures/first-class procs (keep handlers top-level) if we want `procs` table empty,
  **no** `ref` cycles.
- **Control flow:** `if`/`case`/`while`/`for`-over-range, proc calls, early return.
- **Ops:** integer/float/bool arithmetic & comparison (all direct opcodes, no PSym), string build/
  concat/compare (`opcStr*`), seq new/index/setlen (`opcSeq*`), object field load/store, enum ops.
- **Builtins as VM callbacks** (registered like `registerAdditionalOps`): `send(cc/note/pc)`,
  `color()`, `label()`, `SELECT.held`, `console.log`, `route`. These are native Nim on the device,
  invoked via `opcIndCall` → callback — **no interpreted stdlib needed for I/O.**
- **Cut:** runtime macros/templates, `repr`/`$` on complex types (or provide a baked `opcToStr` table
  for just the DSL types), exceptions (or a minimal raise→abort), the parser, GC-heavy stdlib modules.

A curated `vmlib` (MIDI/LED/color/switch helpers) is compiled to bytecode once and shared by all
scripts.

### 5b. Two device variants and their RAM floors

**S1 — "reconstruct the minimal graph"** (keep `vm.nim`'s pointer derefs; NIF-load only the reachable
PType/PSym/PNode subset as real ref objects under ARC). Easiest fork; PType walks still happen but
over a tiny graph.

**S2 — "de-pointered / descriptor table"** (rewrite `initObj`/`memKind`/layout + `vmgen`'s W-encoding
so the executor reads a flat baked `TypeDesc` table by small id; `PType`/`PSym`/`PNode` not present
at runtime). Hardest fork; smallest RAM.

Concrete budget for **10 scripts + a curated vmlib** (per-item estimates; executor working set, not
counting the rest of the firmware):

| Component | S1 (reconstruct subset) | S2 (descriptor table) |
|---|---|---|
| Bytecode (`code`, 8 B/instr; ~2–5 k instr) | 16–40 KB | 16–40 KB |
| `debug` (dropped on device) | 0 | 0 |
| Const segment (string labels, literals) | 2–6 KB | 2–6 KB |
| Globals (per-script `var`s ×10) | 1–4 KB | 1–4 KB |
| VM stack segments (capped) | 8–16 KB | 8–16 KB |
| VM heap (runtime strings/seqs) | 16–32 KB | 16–32 KB |
| Tables (procToCodePos, globalAddrs, callShapes, branchTables, callbackIndex) | 10–30 KB | 10–30 KB |
| **Type model** (PTypes+PSyms+PNodes for reachable subset ×176/128/40 B) **vs** flat TypeDesc table | **80–250 KB** | **4–20 KB** |
| IdentCache (names of reachable syms) | 5–20 KB | ~0 (macros off) |
| **Total VM subsystem** | **~150–400 KB** | **~60–180 KB** |

**S1 is borderline/over** once you add the rest of the firmware (LVGL partial-render buffers, USB-MIDI
stack, radio, board config, the C/Pico SDK runtime) into the same 264 KB. **S2 fits** with headroom.
Flash is a non-issue either way (8–16 MB QSPI; the exec-only core is ~5 k LOC of Nim + `ast/types/
msgs/options` support — low-MB `.text`, vs the 8.3 MB host binary that includes all of codegen).

→ **Sub-256 KB is plausible only with S2** (de-pointered types). S1 is the faster prototype but likely
won't leave room for the UI.

---

## 6. File-by-file compiler-change sketch

Gate everything behind a new define, e.g. `-d:vmExecOnly`, so the host build is untouched.

- **`compiler/vmdef.nim`** — under `when defined(vmExecOnly)`, drop codegen-only `TCtx` fields
  (`prc`, `semCtx`, `templInstCounter`, `ffiSites`, `vmstateDiff`, `comesFromHeuristic`, `callsite`,
  `locals`). Keep the executable subset (§3b).
- **`compiler/vm.nim`** —
  - Gate imports `vmgen, parser, transf, semfold, evaltempl, magicsys, gorgeimpl, macrocacheimpl,
    renderer, nimsets` behind `when not defined(vmExecOnly)`.
  - `pushCall`/`execProc`: replace `compile(c, callee)` / `genProc(c, sym)` with a pure
    `procToCodePos[s.id]` lookup that `stackTrace`s on a miss ("proc not prebaked"). No codegen.
  - Stub the macro/parse opcodes (`opcParseExprToAst`, `opcParseStmtToAst*`, `opcGorge`, `opcSlurp`,
    all `opcN*` NimNode ops, `opcFfiCall`) to raise "unsupported on device".
  - `initObj`/`regToNode`/`nodeToReg`: route through the descriptor table (S2) instead of PType.
- **`compiler/vmlayout.nim`** — add `loadLayoutCache`/`saveLayoutCache` (serialize `tab` + `layouts`).
  Add a flat `TypeDesc` table (`{size, align, memKind, typeHeader?, fields:[(offset,typeId)]}`) and a
  `initObjById`/`memKindById` path. (S2.)
- **`compiler/vmgen.nim`** (host-only) — add a driver `compileReachable(entryProcs)` that transitively
  `genProc`s the whole call graph so nothing is lazy; and make it **emit small type-ids into the `W`
  immediate** of `opcInitObj`/`opcToStr`/`opcOf`/`opcIs` instead of PType handles. (S2.)
- **New `compiler/vmserialize.nim` (host) + `compiler/vmload.nim` (device)** — using
  `icnifcore`/`ast2nif`/`nifstreams` as transport. Emit/consume: bytecode, `procToCodePos`,
  `callShapes`/`procShapes`, `branchTables`, const-segment bytes, the `TypeDesc` table, callback
  name→index table, and the entry-point map `(switch,event)→pc`. Device `vmload` fills a `PCtx`.
- **`compiler/vmdeps.nim` / `vmops.nim`** — on device, register only the DSL callbacks (MIDI/LED/
  color/console); drop the compile-time ops (os, times, gorge).
- **Build config (device):** `--cpu:arm --os:any --mm:arc -d:useMalloc -d:checks:off -d:danger
  --threads:off --opt:size -d:vmExecOnly -d:nimPreviewSlimSystem` plus `hasFFI` off. (Mirror
  `probe/build_pico.sh`, swap orc→arc.)

Nothing here touches the Nim *language* seen by script authors — only the compiler-as-library's
runtime surface. The host still uses stock Nim to author and bake.

---

## 7. Honest assessment vs. the alternatives

- **Effort:** S2 is a **multi-week fork** of `vm.nim`/`vmgen.nim` + a new serializer, and it tracks a
  Nim version (2.4.0's *new* VM) whose own REPL glue still crashes (§1a) — i.e. a moving target. The
  "lazy codegen" and "PType-at-runtime" couplings are the two genuinely hard pieces; both are bounded
  and sketched above, but neither is a weekend job.
- **"Nim enough?"** The executed language is real Nim (real opcodes, real value model). You lose
  on-device macros (they belong on the host anyway) and the parser. You **keep** drive-resident,
  reflash-free bytecode reload — the thing that made option C attractive. Net: B delivers ~90 % of the
  dream (author in Nim, reload from the drive without reflash) at ~0 % chance of the chip exploding on
  RAM — provided you accept a host bake step for authoring.
- **vs. option A (host-compile-to-native):** A is far less work and gives full Nim, but needs a
  reflash (or an app-image slot) per edit and no drive-resident scripts. B's only advantage over A is
  reflash-free reload — weigh that against the fork cost.
- **vs. WASM / off-the-shelf interpreter (being studied separately):** a WASM runtime (e.g. wasm3)
  or a tiny embedded language also gives reflash-free reload with far less bespoke compiler surgery;
  the trade is you author in wasm-source / that language, not Nim. If "authored in Nim" is the
  non-negotiable, B wins; if "reflash-free + small effort" is the goal, those win.
- **Hardware escape hatch:** an RP2350 (520 KB) or an ESP32-S3 + PSRAM changes S1 from "borderline"
  to "comfortable" and could even make a *subset front-end* thinkable. On the RP2040's 264 KB, **S2
  is the only on-device-execution path that fits.**

**Recommendation:** ship **option A** for the first real version (as `SCRIPTING-DRAFT` already leans),
and treat **option B/S2** as the funded fork if/when drive-resident reflash-free Nim scripting proves
worth a multi-week VM project. If you start B, prototype **S1 first** (NIF-load a pruned subset, keep
pointer derefs) to prove the pipeline end-to-end, then do the S2 de-pointering only if S1's RAM
doesn't leave room for the UI — which, per §5b, it probably won't.

---

## Appendix — reproduce

```
NIM=/Volumes/Data/scott/src/github.com/nim-lang/Nim
cd /private/tmp/claude-501/s/695932687847/scratchpad/nimshrink
# baseline / slim / arc / stage-1 harnesses are here (runvm_base, runvm_slim, runvm_arc, runvm_stage1)
$NIM/bin/nim c --path:$NIM -d:release --opt:size            -o:runvm_base  runvm_base.nim
$NIM/bin/nim c --path:$NIM -d:release --opt:size            -o:runvm_slim  runvm_slim.nim   # +nimPreviewSlimSystem define
$NIM/bin/nim c --path:$NIM -d:release --opt:size --mm:arc   -o:runvm_arc   runvm_base.nim
/usr/bin/time -l ./runvm_stage1   # look at "peak memory footprint"
```

| harness | peak footprint | notes |
|---|---|---|
| `runvm_stage1` (createInterpreter only) | 14.21 MB | = whole `system` sem graph |
| `runvm_base` (ORC) | 14.19 MB | baseline; SIGSEGVs at extraction (RAM already peaked) |
| `runvm_slim` (ORC + slim) | 10.88 MB | −23 % |
| `runvm_arc` (ARC) | 12.65 MB | −11 % |
| (slim + ARC, projected) | ~9.5 MB | −33 %; still ~36× over 264 KB |
