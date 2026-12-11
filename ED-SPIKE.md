# Ed spike: results (2026-12-10)

The question: can Ed carry iCap'n's core0 → core1 state on an RP2040 without
greatly increasing memory, measurably hurting performance, or complicating the
code? This branch (`spike/ed`) answers it with a working build. Ed's side is
the `spike/embedded` branch of getenu/ed (on top of PR 37, `arc-cycle-check`).

**Verdict: close, with a few compile-time switches.** Round 1 (Ed as it stands)
cost 256 KB of flash and 55 KB of heap, far past the kill criteria. Round 2
compiled out what iCap'n doesn't use (network, partial replicas, the store) and
fixed two easy inefficiencies. Flash is now +148 KB, inside the 150 KB
criterion. Heap is +39 KB, still about twice its 20 KB budget. The switches are
ordinary `when` guards at Ed's dispatch points; Ed's tests pass with them off
and on. See [Round 2](#round-2-compiling-out-what-icapn-doesnt-use).

**Round 3** split the cores properly and used Ed the intended way: fine-grained
fields synced both ways. It works first time and behaves identically, but costs
+281 KB of flash and +59 KB of heap over a plain transport that does the same
job for +3 KB and +1.7 KB. Heap scales with the number of fields (~1.4 KB
each), so the idiomatic style is what hurts. See
[Round 3](#round-3-ed-used-the-intended-way).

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
- Core0 publishes the UI and engine state as one `Ed[(Ui, Engine)]` into an
  `io` context when a redraw is due. (Round 1 used two values.) Core1's `ui`
  context subscribes and draws from its replica.
- The render lock and the snapshot copy are gone.
- The event log travels as a stream of entries that core1 replays into its own
  log. As a value, it would resend 12 KB per change and exhaust the heap in
  four publishes (the first cut did exactly that).
- The ring is guarded by a hardware spinlock. Single-core (the sim) uses the
  same transport, with both contexts on core0.

## Round 1 results (`node sim/bench.mjs`, vs main at 9ea77a8)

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

## Round 1: where the cost went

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

## Round 2: compiling out what iCap'n doesn't use

Single-core target: the per-core state problem (finding 5) is left for later.

**Ed switches** (`src/ed/features.nim`). Each is a define that removes a
feature, mostly by guarding its call sites so the linker drops the rest:

- `ed_no_network`: listen, remote subscribe, the handshake, keepalives and
  compression.
- `ed_no_partial`: fetch, paging, per-key interest, materialize-on-access and
  eviction (which only exists for partial replicas). Every subscriber is a full
  replica.
- `ed_no_store`: the append log and snapshots.

`-d:ed_embedded` implies no network and no store. iCap'n also sets
`ed_no_partial`.

**Results**, against main:

| | main | round 1 | round 2 | Criterion | |
|---|---|---|---|---|---|
| Flash (text) | 507,400 | +256 KB | **+148 KB** (659,368) | ≤ +150 KB | pass |
| Heap peak | 33.6 KB | +55 KB | **+39 KB** (72.7 KB) | ≤ +20 KB | **fail** |
| Core0 stack peak | 4.8 KB | 7.6 KB | 8.7 KB | — | |
| Idle main-loop pass | 14.8k | +9% | +4% (15.4k) | ≤ +20% | pass |
| Switch → MIDI, from idle | 132 µs | 132 µs | 132 µs | no increase | pass |
| Core0 work per redraw | ~0 | 1.2 ms median, 2.5 ms max | 1.1 ms median, 1.6 ms max | — | |

Rendering is unchanged in the sim. Ed's normal-profile tests (244) and
threading tests pass, and its two-context sync check passes with each switch
combination.

**Where each step went** (flash):

| Step | Saved |
|---|---|
| `ed_no_network` | 18.8 KB |
| `ed_no_partial` (call sites, per-type key ops, `evicts` folded to false) | 66.1 KB |
| `publish_changes`' type-independent half moved out of the generic | 2.7 KB |
| iCap'n: `Ui` and `Engine` synced as one value (one Ed type fewer) | 18.2 KB |

The last is an iCap'n change, not an Ed one: every Ed type costs about 16 KB
whatever it holds (measured by adding an `Ed[int32]`). The two values are always
published together, so one value is also cheaper to publish: one message per
redraw instead of two.

**Heap.** Nim's tables and sets allocate 64 slots on their first insert. Each
body's two callback tables and every op's source set usually hold one or two
entries, so they cost 2.3 KB and 772 B where ~300 B would do. Ed now starts
them at 8 slots; that's 16 KB off the peak. What's left is mostly the data:
the replicated values (both contexts hold a copy), core1's rebuilt log (12 KB),
the two channel rings (2.2 KB each) and each context's object table.

**What's left in Ed's 139 KB:**

| | Tables/sets | Lifetime hooks | flatty | Closures | Sync logic |
|---|---|---|---|---|---|
| Per type (2 types here) | 13.1 KB | 9.6 KB | 21.6 KB | 6.1 KB | 26.3 KB |
| Fixed | 22.1 KB | 9.8 KB | 2.2 KB | — | 26.7 KB |

Only about a third is sync logic. The rest is std/tables instantiations (one
set of procs per key/value pair), destroy/copy/sink hooks and serialization:
the cost of Nim generics. None of it is a feature that can be switched off.
The next levers are structural:

- **Per-type floor (16 KB).** More of the `BodyOps` pattern: move type-free
  work out of the generics, as `publish_changes` now does. `materialize_received`,
  the body closures and the callback tables are the next candidates.
- **Serialization.** In-process subscribers still get flatty-encoded values.
  That's 22 KB of encoders and decoders for iCap'n's types, plus most of the
  publish cost. Handing values across in-process unserialized would remove
  both, but it's a real change to Ed's message model.
- **Fewer table types.** 22 KB of fixed table code is ~50 instantiations.
  Sharing key/value types would cut it.

**Heap** needs a decision more than a fix: a second context means a second copy
of everything synced. Single-core needs only one context. On two cores the
copy is the point.

## Round 3: Ed used the intended way

Rounds 1 and 2 used Ed as two one-way pipes carrying the whole UI and engine
state, because core0 ran the UI logic and core1 only drew. That fought what Ed
is. So first the cores were split properly (core0: hardware and engine; core1:
the whole UI and the config), with a plain transport (`xcore/plain_link.nim`:
rings, seqlocks, a config mailbox). That version runs on the pedal and costs
+3 KB of flash and +1.7 KB of heap over main.

Then the same traffic went over Ed instead (`xcore/ed_link.nim`,
`NIM_FLAGS=-d:icap_ed ./build_pico.sh`), written the way Enu's `GameState` is:
one `Shared {.ed.}` object per core, synced both ways, 26 fine-grained fields,
each side writing its own and watching the other's with `changes`. Input is
state (switches down, a running detent count, the button), not a queue. The
loops don't know which transport they use. No Ed changes were needed.

| | plain | Ed | |
|---|---|---|---|
| Flash (text) | 510,560 | 798,616 | +281 KB |
| Heap peak | 35.3 KB | 94.1 KB | +59 KB |
| Idle pass | 15.7k | 19.5k | +24% |
| Switch → MIDI | 132 µs | 144 µs | +12 µs |

Behaviour is identical in the sim (navigation, LED previews, Controls, config
edits reaching core0, the push control). Single-core only; see finding 5.

**Flash: ~23 KB per field type.** Ed's own code is 271 KB: 64 KB fixed and
206 KB for the 9 distinct field types (`set[uint8]`, `int`, `bool`,
`seq[LogEntry]`, `seq[int]`, `Config`, `Screen`, `LedBase`, `Color`). An
`{.ed.}` field type costs more than a bare `Ed[T]` (16 KB) because of its
accessors and watch closures.

**Heap: ~1.4 KB per field.** 26 fields × 2 sides at ~700 B per Ed object is
about 36 KB; the two channel rings (32 slots each, needed for the initial sync)
about 9 KB; the rest is the config's extra copies and the context tables. So
the idiomatic style, many small fields, is exactly what costs heap.

**Pain points:**

- **Events as state.** Works, and `changes` delivers transitions in order, but
  timestamps are lost (core1 uses the time it saw the change), and a one-shot
  command becomes a counter (`push_clicks`).
- **No object-level "something changed".** Knowing the status block changed
  took a watch on each of its 13 fields.
- **A log as `Ed[seq]`.** Each entry is an add, then a delete of index 0 once
  it's trimmed, and both shift the seq on both sides.
- **Whole-value resends.** Every config edit (each brightness detent) sends the
  whole `Config`.
- **Initial sync vs ring size.** 26 creates overflow a 16-slot ring; it took a
  bigger ring and a few ticks during setup.
- **Ordering trap.** Core0 originally forwarded input before flushing MIDI;
  with Ed that put a ~390 µs publish on the switch → MIDI path (the plain
  transport hid it). Fixed in the shared loop: inputs go after the MIDI.

## Findings for Ed

Status after round 2: 2 done (the switches), 3 partly done (small initial
tables), 1 started (`publish_changes`).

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

Ed can be made to fit without becoming something else. The round 2 switches
are small and conventional, and they're worth upstreaming as they are: they
also help server builds that never use partial replicas. Flash now passes.
Heap doesn't. Its remaining cost is mostly the second copy of the synced
state, which is inherent to message passing.

For iCap'n, merge the core split with the plain transport: it runs on the
pedal, it's a better design than main's shared App, and it costs almost
nothing. The Ed transport stays a build option on this branch for comparison.
For Ed on a device this size, the heap per field (~700 B per side) is the
thing to work on, ahead of the per-core state (finding 5).
