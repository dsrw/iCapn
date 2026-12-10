# Moving iCap'n to Ed — evaluation

Investigation (2026-12-09) into adopting [Ed](https://github.com/getenu/ed) —
the reactive, thread-/network-synced data framework that powers
[Enu](https://github.com/getenu/enu) — as iCap'n's state/cross-core layer.

**Verdict:** not worth doing on the firmware right now. The problems Ed would
solve (cross-core state, dirty tracking) are already solved here with a small
hand-rolled layer, and Ed as it stands can't run on the RP2040. The ideas are a
good fit; the current *implementation* assumes a hosted OS. This doc records what
it would actually take, so the decision is cheap to revisit.

## Why Ed is attractive here
Ed's model is share-nothing: `Ed[T]` containers live in a per-thread `EdContext`,
and changes propagate as serialized `Change[O]` messages. That architecture maps
cleanly onto our two cores and would, in principle, let us:

- **Drop `--mm:atomicArc` for plain `arc`.** If each core owns its heap and only
  serialized changes cross between them, refs never cross cores, so atomic
  refcounts stop being necessary. (Earlier concern: Ed *itself* was thought to
  need `--mm:orc` for its object↔context cycles. **Resolved 2026-12-10** — a
  separate agent verified Ed runs under plain `arc`; the cycles are adequately
  broken with `{.cursor.}`, so we can drop ORC. That also removes the ORC
  cycle-collection-pause worry in step 4. So `arc` is viable library-and-all,
  not just as a borrowed pattern.)
- **Delete most of `csource/icap_core.c`** — the render mutex, the snapshot, the
  epoch/dirty signalling, and the volatiles — replaced by Ed change propagation
  over an inter-core channel.
- **Get a real second consumer** of Ed, which is nice for the library.

Worth keeping in perspective: today's concurrency layer is one mutex + four
single-writer volatiles + a deep-copy snapshot, it's lock-free on the hot path,
and it works. The cleanup is real but modest — polish, not a transformation.

## What blocks it: Ed assumes a hosted runtime
The hard dependencies, and where each lands on bare-metal RP2040 (no OS, no
sockets, no filesystem, `--threads:off`, `--os:any`, ~264 KB RAM, ~1 MB flash,
`--opt:size`, stock Nim 2.4.0, Cortex-M0+):

| Dependency | Status on embedded |
|---|---|
| **netty** (UDP) | Not gated; the `EdContext` transport is a netty reactor. No sockets on bare metal. *User: droppable behind a "no network" flag — needs an Ed change.* |
| **supersnappy** | Network wire compression. Unneeded for a 2-core link; drop with the network layer. |
| **metrics** | Imported unconditionally in `components/private/global_state.nim` (core). *User: believed compilable-out — confirm.* |
| **chronicles** | Already `when chronicles_enabled`-gated. *User wants to keep it.* Fine if it compiles to a no-op sink. |
| **flatty** (getenu fork) | ✅ Clean. Pure Nim (`macros/strutils/unicode/parseutils`), allocates strings/seqs, no OS deps. Keep it — it's the right serializer for inter-core change messages. |
| **nanoid** (getenu fork) | ⚠️ Pulls `std/sysrand` (`urandom`) for entropy — absent bare-metal. Trivial fix: swap to the RP2040 hardware RNG (`get_rand_32`/ROSC) behind `when defined(pico)`. User owns the fork. |
| **threading** (nim-lang 0.2.1) | ❌ The real wall — see below. |

### The `threading` wall
Ed's cross-thread transport is `pkg/threading/channels`, used `{.all.}` deep in
`zens/contexts` and `components/subscriptions/*`. On RP2040 it hits three layers:

1. **`std/locks`** — channels bracket enqueue/dequeue with `acquire`/`release`.
   Nim's `sysLocks` has posix/Windows/Genode backends, none for `--os:any`. You'd
   have to shim it onto `pico_sync` (hardware mutex), i.e. patch Nim.
2. **`std/atomics` on Cortex-M0+** — the channel's atomic head/tail and an
   out-of-band `fetchSub/fetchAdd` refcount. M0+ has no exclusive load/store, so
   GCC lowers atomic RMW to interrupt-masking that is only *single-core* safe;
   genuine inter-core atomicity on RP2040 is the SDK hardware spinlocks, which
   `std/atomics` doesn't use. (We get away with `atomicArc` today only because the
   design *avoids* concurrent same-object refcount churn across cores — not
   because M0+ atomics are inter-core-correct.)
3. **`--threads:on`** — we build `--threads:off` on purpose; flipping it pulls in
   Nim's thread runtime (TLS/threadvars, GC thread registration) that generally
   doesn't link on bare-metal arm-none-eabi, where our "threads" are two
   SDK-launched cores, not OS threads.

Even if all three were solved, `threading/channels` is still the *wrong transport*
for two cores on one chip — you'd want the SDK inter-core FIFO (or a shared ring
behind a hardware spinlock), which *is* the synchronization and sidesteps
`std/locks`/`std/atomics` entirely.

## The Nim fork is NOT a blocker
Enu pins a forked Nim (`getenu/Nim`, `v2.2.x-enu` on 2.4.0) with five commits.
None are an Ed dependency:
- *Pass the calling frame to VM callbacks* and *Don't allow slurp in the VM
  unless nimcore* — Enu's embedded scripting VM only; Ed doesn't run the VM.
- *Don't reset `{.global.}` vars declared in loops* — a genuine fix, **already
  upstream** (in `devel`). Ed's one `{.global.}` is in a proc, not a loop, so it's
  unaffected anyway.
- *Report a template param default that refers back to itself* — a diagnostic
  (silent compiler stack-overflow → error); not upstream, but self-proving: if Ed
  compiles on the fork it lacks the pattern, so it compiles on stock Nim too.
- *iOS `execShellCmd`* — Enu iOS build only.

Ed appears **fork-independent**; iCap'n is moot regardless (stock Nim, no
`{.global.}`, no VM).

## What it would actually take (if we ever do it)
Rough order of effort, smallest first:

1. **In Ed:** a `-d:edNoNetwork` (or similar) that drops netty + supersnappy and
   the `os`/posix persistence; confirm metrics compiles out; keep chronicles as a
   no-op sink. (Transport then needs a non-network path — see 3.)
2. **In the nanoid fork:** `when defined(pico)` entropy via the RP2040 HW RNG.
3. **The big one — a transport seam in Ed:** abstract the `Chan`-based wire in
   `contexts`/`subscriptions` behind an interface, and provide a `pico-multicore`
   transport. Implement it as a **shared RAM ring buffer** — *not* the SDK
   inter-core FIFO (the FIFO is an 8×32-bit two-core doorbell, not a payload
   channel, and has no meaning single-core). This is what lets Ed avoid
   `threading`, `std/locks`, and `std/atomics` on-chip.

   **One transport, both core counts.** Decision: a pico port keeps **two
   `EdContext`s** (model + render) in *both* the dual- and single-core builds, for
   uniformity with the firmware's structure. The same ring serves both — a SPSC
   ring is a strict superset:
   - *Dual-core:* producer (core0) and consumer (core1) run concurrently, so the
     ring needs an SDK hardware spinlock + a write-before-publish ordering barrier.
   - *Single-core* (the rp2040js sim, or a device with no 2nd core): producer and
     consumer are the same core at different points in the merged loop and never
     overlap, so the lock and barriers compile out — the ring is a plain circular
     buffer, no `std/atomics`/spinlock at all.

   So concurrency is a *parameter* of the one transport, not a second transport —
   mirroring the firmware's one-image boot-time dual/single branch
   (`icap_core1_try_launch`; see `sim/README.md`). The SDK FIFO, by contrast, would
   **not** be reusable single-core, which is the main reason to choose the RAM ring.
4. **Build/runtime:** keep `--os:any`; prove Ed's core + flatty link under
   `--opt:size` within the flash/RAM budget under `arc` (ORC no longer needed — see
   the arc note above; this also retires the cycle-collection-pause risk).

## Cheaper alternatives (recommended over #1–4 for now)
- **Borrow the pattern, not the library:** refactor iCap'n to share-nothing + an
  inter-core change queue by hand, move `atomicArc → arc`, delete most of
  `icap_core.c`. Gets the arc + C-cleanup wins without taking on Ed's runtime.
- **Point Ed at a hosted second consumer instead:** the authoring pipeline /
  device DB / host-driven palette tooling, or a desktop config app — where
  threads, sockets, and the filesystem all exist and Ed drops in at ~zero cost.

## If revisiting, start here
The interesting, library-improving version is step 3 (the transport seam):
decoupling Ed from netty/threads/os is a legitimate win *for Ed itself*, and the
pico-multicore transport is the forcing function. Everything else is either a
flag (1, 2) or a budget check (4). But it's an Ed project wearing an iCap'n hat,
not an iCap'n cleanup — scope it as such.
