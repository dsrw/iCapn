# Ed spike: results (2026-12-10)

The question: can Ed carry iCap'n's core0 → core1 state on an RP2040 without
greatly increasing memory, measurably hurting performance, or complicating the
code? This branch (`spike/ed`) answers it with a working build. Ed's side is
the `spike/embedded` branch of getenu/ed (on top of PR 37, `arc-cycle-check`).

**Verdict: no, not as Ed stands today.** It works and renders identically. But
it costs about 250 KB of flash and 55 KB of heap, far past the kill criteria.
The cost is in Ed's design, not in this integration, so tuning won't close the
gap. The findings below are Ed's to-do list if it's to be an embedded library.

## What was built

**Ed (`-d:ed_embedded`).** A profile for bare-metal targets: `--os:any`, no OS
threads, atomicArc.

- `src/ed/platform/embedded.nim` replaces std/times, std/locks and
  threading/channels:
  - a MonoTime/Duration shim on an app-supplied clock;
  - no-op locks;
  - a `Chan[T]` on a fixed ring, guarded by an app-installed critical section;
  - an entropy hook.
- netty, metrics and the store are stubbed. pretty and the chronicles JSON
  writers are compiled out. std/random is replaced, because it needs OS
  randomness.
- `embedded/` has a minimal probe, a two-context sync check that runs natively
  on the embedded profile, and the cross-compile script.
- Ed's own test suites still pass on the normal profile.

**iCap'n (`render_link.nim`).**
- Core0 publishes `Ed[Ui]` and `Ed[Engine]` into an `io` context when a redraw
  is due. Core1's `ui` context subscribes and draws from its replicas.
- The render lock and the snapshot copy are gone.
- The event log travels as a stream of entries that core1 replays into its own
  log. As a value, it would resend 12 KB per change and exhaust the heap in
  four publishes (the first cut did exactly that).
- The ring is guarded by a hardware spinlock. Single-core (the sim) uses the
  same transport, with both contexts on core0.

## Results (`node sim/bench.mjs`, vs main at 9ea77a8)

| | main | spike/ed | Criterion | |
|---|---|---|---|---|
| Flash (text) | 507,400 | 763,888 (+256 KB) | ≤ +150 KB | **fail** |
| Heap peak | 33.6 KB | 88.3 KB (+55 KB) | ≤ +20 KB | **fail** |
| Core0 stack peak | 4.8 KB | 7.6 KB | — | |
| Idle main-loop pass | 14.8k instrs | 16.2k (+9%) | ≤ +20% | pass |
| Switch → MIDI, from idle | 132 µs | 132 µs | no increase | pass |
| Core0 work per redraw | ~0 (core1 copies) | 1.2 ms median, 2.5 ms max | — | see below |
| Rendering | | identical (sim screenshots) | | pass |

A footswitch press that lands while core0 is publishing waits for the publish,
so worst-case switch → MIDI latency grows by up to ~2.5 ms. The bench's
from-idle number can't show that.

**Code.** Mixed. Removing the render lock and the snapshot is a real
simplification, and core1 no longer touches core0's memory. But the log stream,
the bootstrap ordering, the move-the-log-out-of-Engine trick and the
spinlock/clock hooks add about 120 lines. Each needs explaining.

Untested on silicon. The build wasn't flashed, so the dual-core path (the
spinlock, core1 ticking its context) has only run single-core in the sim.

## Where the cost goes

Flash, by symbol:

| Part | Size |
|---|---|
| Ed core | 133 KB |
| Ed generics instantiated for the three synced types (Ui, Engine, log entry) | 81 KB, ~25 KB per type |
| flatty | 24 KB |
| supersnappy | 4 KB |

The Ed core always links the remote-sync, partial-replica, paging and eviction
code, because `tick` reaches it at runtime even when it never runs.

Heap, all set up in `link_init` before any publish:

| Part | Size |
|---|---|
| Ring channels (2 contexts × 16 slots of `Message`; the default 100 slots was 20 KB more) | ~8 KB |
| Each synced value's container, tracking tables and materialize path | ~10 KB each |
| Core1's own copy of the event log (inherent to message passing) | 12 KB |

## Findings for Ed

1. **Per-type code size.** Every `Ed[T]` instantiates its whole sync path,
   about 25 KB on ARM Thumb at `-Os`. Type-erasing the body ops and the
   serialization dispatch would make extra types cheap.
2. **Feature gates.** Remote sync, partial replicas, paging, eviction and the
   store should be compile-time options. Today `-d:ed_embedded` can only stub
   their imports; the code stays linked.
3. **Per-object heap.** About 10 KB per container is a lot for a device with
   264 KB of RAM. Allocating tables lazily would cut it.
4. **Value containers resend the whole value.** That's fine for small values
   but wrong for big ones that change often, like a log. Field-level objects
   (EdRef) or a documented stream pattern are the answer, and Ed's docs should
   steer people there.
5. **Threadvars without OS threads.** With `--threads:off`, Ed's `{.threadvar.}`s
   are ordinary globals that both cores share. `flatty_ctx` matters most: two
   cores deserializing at once would race on it. The spike gets away with this
   only because core1 is the sole deserializer, using a one-way subscribe.
   Two-core MCUs need per-core storage, indexed by a core-id hook.
6. **The bootstrap ordering trap.** `Ed.bootstrap` registers only the types
   instantiated before its expansion point. Anything later is silently skipped
   on the receiving side, with only a debug log line. That deserves a loud
   failure.
7. **Defines.** Ed needs `-d:nim_type_names`. That should be documented, or
   set by Ed itself.
8. **Blocking `send` on one core.** A full ring can never drain on one core.
   The embedded `Chan` asserts when no critical section is installed. With one
   installed (as here), `buffer = true` is required, or the core hangs. Ed
   should make buffering the default on embedded.

## Recommendation

Leave iCap'n on main's direct-copy design. Keep both spike branches: the Ed
branch is a working start on an embedded profile, and findings 1–3 are what
decide whether Ed can ever fit a device this size.
