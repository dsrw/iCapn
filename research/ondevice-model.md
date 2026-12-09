# On-device authoring model — Apple Foundation Models + small-model fallback

**Constraint (hard):** the authoring model must run **on-device** (Apple Foundation Models, or a small
model we ship) with **no Claude/OpenAI subscription required**. This note surveys the late-2026 state
of both paths and ends with a concrete plan for the user's hardware (RTX 3060 8 GB + GTX 1080 8 GB,
16 GB Mac mini, base M4 MacBook Air) and a ≤ $500 budget.

**Headline finding (changes the plan): Apple discontinued adapter (LoRA) training as of OS 27.** The
"LoRA adapter we train on our DSL" primary path in SCRIPTING-DRAFT §4i is **no longer viable on
current/future OS**. Guided generation and tool calling — the parts we actually depend on — **remain**.
So the plan pivots to: *Apple FM via guided generation (no adapter)* **+** *our own small model with
grammar-constrained decoding as the shippable floor*.

---

## 1. Apple Foundation Models framework (late 2026)

### 1a. The on-device model
- **~3B parameters**, built for Apple silicon, **2-bit quantization-aware training (QAT)** + KV-cache
  sharing (Block 2 reuses Block 1's KV, −37.5% KV memory / TTFT). Source: Apple's 2025 tech report
  (arXiv:2507.13575). This is a *small* model by design — capable at structured, bounded tasks,
  weak at open reasoning. Good fit for "emit a tree in our schema," *if* constrained and given the
  device map via a tool.
- Access via the **Foundation Models framework** (Swift). Free, no login, on-device, offline.

### 1b. Guided generation — **the core lever, still supported**
- `@Generable` Swift types + `@Guide` constraints → the framework uses **constrained decoding** to
  *guarantee* the output conforms to the type (strings, numbers, bools, arrays, nested Generable).
  This is Apple's equivalent of GBNF/grammar-constrained decoding. **This is exactly what §4i's
  "guided generation constrains output to the schema" relies on, and it is not affected by the
  adapter removal.**
- Practical limit: `@Generable` expresses a Swift type graph, not an arbitrary JSON Schema. Our tree
  schema must be mirrored as Swift `@Generable` structs/enums (mechanical; the schema is bounded and
  finite, so it maps cleanly). Deeply recursive/variant node trees (our `action`/`expr` unions) map
  to enums-with-associated-values; verify the framework handles the nesting depth we need.

### 1c. Tool calling — **supported, and central to our design**
- A `Tool` is an app function the model may call mid-generation (args are `@Generable`). This is how
  the model **looks up devices in our DB** instead of memorizing them: `lookupEffect("tube screamer",
  device:"helix") → {bypassCC, params[...]}`. Keeps the model's job to *semantics*, not *facts*.

### 1d. Adapter (LoRA) training — **DISCONTINUED (the big caveat)**
- The Adapter Training Toolkit's **last release is v26.0.0**, for the OS 26 line only; it is **not
  compatible with OS 27+**. An Apple staff reply on the developer forums (thread 831314) states
  plainly: *"we're no longer supporting adapters as of OS 27."*
- For reference (now moot for shipping): the 26.x toolkit was a Python/PyTorch workflow training
  **rank-32 LoRA**, each adapter **locked to one exact base-model version** (retrain on every Apple
  model update) — operationally painful even when it existed. Training a rank-32 adapter for a 3B
  model fits a single 8 GB CUDA card (RTX 3060) only tightly (QLoRA-style); Apple's docs assumed a
  CUDA box. **None of this matters now** — the path is closed.
- **Implication:** we cannot specialize Apple's model to our DSL. We must get Apple's path working
  with *guided generation + tool calling + few-shot system prompt + a validate→repair loop* **only**,
  OR ship our own (tunable) model. Prudent to do both and pick per device.

### 1e. Reliability note
- Developer reports after iOS 26.4 describe degraded instruction-following/tool-calling and more
  refusals under guided generation (anecdotal, unconfirmed by Apple). Apple's small model is a moving
  target we don't control → **argues for owning a model we can pin and tune** as the floor.

---

## 2. Fallback / co-primary — ship our own small model

Because Apple's path is (a) un-tunable now and (b) a moving target, the **robust floor** is a small
open model we control, with **grammar-constrained decoding** and **LoRA tuned on our DSL**.

### 2a. Runtime on iPhone
- **MLX Swift** (Apple-silicon-native) or **llama.cpp** (Metal) both run 1–3B models on modern
  iPhones. SwiftLM/SwiftBuddy-style apps already run MLX models on iPhone (reported live on an
  iPhone 13 Pro / 6 GB).
- **Constrained decoding:**
  - **llama.cpp: GBNF** grammars, and it ships **`json_schema_to_grammar`** (C++/`.py`/`.mjs`) that
    compiles a JSON Schema → GBNF **automatically**. Our `dsl/schema.json` can therefore *generate*
    the decode grammar — one source of truth. (Caveat: the converter supports a subset — no
    `anyOf/oneOf` mixing, `prefixItems` issues; our union nodes need a GBNF-friendly encoding, e.g. a
    `{"op": ...}`-tagged object rather than bare `oneOf`. Design the schema with this in mind.)
  - **MLX:** no native GBNF, but logit-mask / XGrammar-style constrained decoding works (per-step
    token masking). Slightly slower; fine for short trees.
  - **Recommendation:** make the schema **GBNF-compilable** so llama.cpp gives us grammar-constrained
    decode for free; use MLX if we want the Apple-silicon-tuned runtime and port the grammar to a
    logit mask.

### 2b. iPhone RAM / storage budget (verify on device)
- **4-bit 1.5B (e.g. Qwen2.5-1.5B):** weights ≈ **0.9–1.0 GB** (8-bit ≈ 1.5 GB).
- **4-bit 3B (e.g. Llama-3.2-3B):** weights ≈ **1.8–2.0 GB**.
- Runtime RAM ≈ weights + KV cache (small for short prompts) + framework → budget **~1.3 GB (1.5B)**
  to **~2.5 GB (3B)** resident. Comfortable on 8 GB iPhones (15 Pro and later); 3B is tight on 6 GB
  devices. **Storage:** ship ~1–2 GB of weights in the app bundle / on first-run download.
- **Call:** target **1.5–3B, 4-bit**. Start at **1.5B** (fits everywhere, trains fastest); move to 3B
  only if eval pass-rate needs it.

### 2c. Local training feasibility (the user's hardware)
- **MLX LoRA on Apple Silicon (M4 Air / 16 GB Mac mini):** `mlx-lm` / `mlx-lm-lora` fine-tunes any
  MLX model; examples use Qwen2.5-0.5B. A **0.5–1.5B LoRA** trains comfortably on a 16 GB Mac; a 3B
  LoRA is tight but feasible at 4-bit (QLoRA-style). **Cost ≈ $0.**
- **QLoRA on RTX 3060 8 GB (Ampere — use this one):** 4-bit QLoRA of a **1.5B** model fits 8 GB with
  room; **3B** 4-bit QLoRA fits 8 GB at modest batch/seq-len (gradient checkpointing). The GTX 1080
  (Pascal, 8 GB) works but is slower and lacks bf16/good 4-bit kernels — keep as backup. **Cost ≈ $0.**
- **Dataset:** the DSL is *bounded*, so **synthetic prompt→tree pairs** are tractable: enumerate
  taxonomy patterns × devices, template realistic prompts, and generate/verify trees against the
  validator. (Using Claude/an API to *generate training data offline* is fine — it's not a runtime
  dependency; the shipped product still runs fully on-device. This respects the hard constraint.)
  Aim for ~2–10k verified pairs; LoRA on that is hours, not days, on the 3060 or the Mac.

---

## 3. Recommended plan (fits the hardware + ≤ $500)

**Architecture: dual-path, grammar-constrained, validator-backstopped.**

```
prompt ──► [authoring model] ──► candidate tree ──► [validator] ──► ok? ─► done
             │  guided/grammar-constrained decode        │  schema + semantic checks
             │  + device-DB tool lookup                  └─► errors ─► [repair] ─► model (≤N retries)
             ▼
   path A: Apple Foundation Models (guided gen, no adapter)   ← free bonus on Apple devices
   path B: our small model (1.5–3B, 4-bit, GBNF)  ← the SHIPPABLE FLOOR (no subscription ever)
```

**Phase 0 — make the schema grammar-friendly & build evals (now, no hardware).**
Design `schema.json` so it compiles via `json_schema_to_grammar` (tagged-union nodes, no bare
`oneOf`). Write the eval prompts (`dsl/evals/`) — they are the acceptance bar.

**Phase 1 — zero-tune baseline (Mac + 3060, ~$0).**
(A) Apple FM guided-gen + tool-calling + few-shot, repair loop → measure eval pass-rate.
(B) Qwen2.5-1.5B-Instruct (4-bit) + schema-GBNF, few-shot, repair loop → measure pass-rate.
Decide if tuning is even needed (grammar + repair may suffice for the bounded schema).

**Phase 2 — synthetic data + LoRA (if Phase 1 falls short).**
Generate ~2–10k verified prompt→tree pairs (offline, may use an API for *data gen only*). LoRA-tune
the 1.5B with **MLX on the Mac mini** and/or **QLoRA on the RTX 3060** — both free. Re-run evals.
Escalate to 3B only if 1.5B plateaus below target.

**Phase 3 — ship.**
Bundle the tuned small model (≈1–2 GB) as the **floor** (guarantees the "no subscription" constraint
on *any* device, including Android/web later). Offer **Apple FM as a free fast path** where available
and when it clears evals. A Claude/API path stays an *optional* power-user upgrade, never required.

**Budget use:** compute is ≈ **$0** (all local — Mac MLX + 3060 QLoRA). The ≤ $500 is headroom for:
occasional **cloud GPU hours** (e.g. a rented A100/L40S at ~$1–2/hr for a faster/larger 3B tune or
bulk data-gen, a few hundred $ max), or a cheap **used fixed-map demo pedal** (Sonicake) if the Helix
demo isn't enough. No recurring spend.

---

## 4. Top risks / open questions
1. **Apple adapters are gone (OS 27).** Confirmed via Apple forum staff reply; re-verify on the user's
   actual OS version. Plan no longer depends on them. *(Verify: user's iPhone/Mac OS version.)*
2. **Apple's 3B model is un-pinnable and reportedly regressed (26.4).** Mitigated by owning path B.
3. **Guided-generation expressiveness:** our recursive union tree must map to `@Generable` (Apple) and
   to a GBNF-subset-friendly JSON encoding (llama.cpp). **Design the schema to both constraints** —
   done in `schema.json` via tagged-union objects. *(De-risk: compile schema→GBNF and round-trip one
   example early.)*
4. **iPhone RAM for 3B:** verify a 4-bit 3B runs within budget on the target iPhone; default to 1.5B.
   *(Verify on hardware.)*
5. **Device DB quality** is the real product bottleneck (see `target-device-midi.md`), independent of
   model choice. The model only needs to be good at *structure + semantics*; the DB supplies *facts*.

## Sources
- Apple Intelligence Foundation Language Models tech report 2025 (on-device ~3B, 2-bit QAT, KV-share):
  <https://arxiv.org/abs/2507.13575> · <https://machinelearning.apple.com/research/apple-foundation-models-tech-report-2025>
- Foundation Models framework docs (guided generation / `@Generable` / tool calling):
  <https://developer.apple.com/documentation/foundationmodels> ·
  <https://developer.apple.com/documentation/foundationmodels/generating-swift-data-structures-with-guided-generation>
- Adapter Training Toolkit (v26.0.0 last release; OS-26-only; rank-32; base-version coupling):
  <https://developer.apple.com/apple-intelligence/foundation-models-adapter>
- Apple staff: adapters discontinued as of OS 27: <https://developer.apple.com/forums/thread/831314>
- llama.cpp GBNF + `json_schema_to_grammar` (schema→grammar), subset caveats:
  <https://github.com/ggml-org/llama.cpp/blob/master/grammars/README.md>
- MLX LoRA fine-tuning (mlx-lm-lora; Qwen2.5 examples): <https://github.com/Goekdeniz-Guelmez/mlx-lm-lora>
- Qwen2.5-1.5B 4-bit MLX size reference (~0.93 GB): <https://huggingface.co/majentik/Qwen2.5-1.5B-Instruct-MLX-8bit>
