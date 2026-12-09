#!/usr/bin/env python3
"""
eval_harness.py -- score a config-tree GENERATOR against the iCap'n eval prompts.

Primary metric: valid-after-repair rate (fraction of prompts whose generated tree
passes the validator within N repair attempts). Also reports valid-before-repair,
grammar round-trip acceptance (structural/behavioral proxy -- Spike-1's engine at
dsl/engine/ does not exist yet, so we validate structurally + check grammar
acceptance instead of executing), and mean attempts.

Generator selection:
  - ANTHROPIC_API_KEY set -> ClaudeStandIn (live Anthropic call; STAND-IN only,
    NOT the shipped on-device model -- see generator.py header).
  - no key              -> offline proof: ReplayGenerator (replays golden trees)
                           to exercise harness+validator+scoring+round-trip, PLUS a
                           ScriptedGenerator repair-loop demo (broken -> fixed).

Usage:
  python eval_harness.py                 # auto-select generator
  python eval_harness.py --json out.json # also write machine-readable summary
"""
from __future__ import annotations

import json
import os
import pathlib
import sys

import gbnf
import generator as G
import repair as R
import validate as V

HERE = pathlib.Path(__file__).resolve().parent
DSL_ROOT = HERE.parent
MAX_RETRIES = 2


def load_cases():
    manifest = json.loads((HERE / "eval_prompts.json").read_text())
    cases = []
    for c in manifest["cases"]:
        golden = json.loads((DSL_ROOT / c["golden"]).read_text())
        cases.append({"id": c["id"], "prompt": c["prompt"],
                      "golden": golden, "golden_path": c["golden"]})
    return cases


def few_shot_for(cases, exclude_id, k=2):
    shots = []
    for c in cases:
        if c["id"] == exclude_id:
            continue
        shots.append({"prompt": c["prompt"], "tree": c["golden"]})
        if len(shots) >= k:
            break
    return shots


def run(generator, cases, schema, grammar, pschema, label):
    rows = []
    for c in cases:
        system = R.build_system_prompt(schema, few_shot_for(cases, c["id"]))
        result = R.run_with_repair(generator, system, c["prompt"], schema,
                                   max_retries=MAX_RETRIES, prompt_id=c["id"])
        # grammar round-trip of the produced tree (structural/behavioral proxy)
        rt = False
        if result["tree"] is not None:
            try:
                rt, _ = gbnf.accepts_tree(grammar, result["tree"], pschema)
            except Exception:
                rt = False
        valid_before = bool(result["history"]) and result["history"][0]["valid"]
        rows.append({
            "id": c["id"],
            "valid_before_repair": valid_before,
            "valid_after_repair": result["valid_after_repair"],
            "attempts": result["attempts"],
            "roundtrip_accept": rt,
            "final_errors": [e["code"] for e in (result["history"][-1]["errors"] if result["history"] else [])],
        })
    return summarize(rows, label)


def summarize(rows, label):
    n = len(rows)

    def rate(key):
        return sum(1 for r in rows if r[key]) / n if n else 0.0

    summary = {
        "generator": label,
        "n": n,
        "valid_before_repair_rate": rate("valid_before_repair"),
        "valid_after_repair_rate": rate("valid_after_repair"),
        "roundtrip_accept_rate": rate("roundtrip_accept"),
        "mean_attempts": sum(r["attempts"] for r in rows) / n if n else 0.0,
        "rows": rows,
    }
    return summary


def print_summary(s):
    print(f"\n==== generator: {s['generator']}  (N={s['n']}, max_retries={MAX_RETRIES}) ====")
    print(f"{'prompt':18} {'valid@0':8} {'valid@repair':12} {'attempts':8} {'grammar':8} errors")
    for r in s["rows"]:
        print(f"{r['id']:18} "
              f"{str(r['valid_before_repair']):8} "
              f"{str(r['valid_after_repair']):12} "
              f"{r['attempts']:<8} "
              f"{('ACCEPT' if r['roundtrip_accept'] else 'reject'):8} "
              f"{','.join(r['final_errors']) or '-'}")
    print(f"\n  valid-before-repair rate : {s['valid_before_repair_rate']*100:.0f}%")
    print(f"  valid-after-repair rate  : {s['valid_after_repair_rate']*100:.0f}%   <-- PRIMARY METRIC")
    print(f"  grammar round-trip rate  : {s['roundtrip_accept_rate']*100:.0f}%")
    print(f"  mean attempts            : {s['mean_attempts']:.2f}")


def repair_loop_demo(cases, schema, grammar, pschema):
    """Deterministic (offline) proof that validate->repair actually recovers a bad
    tree: reply #1 omits the 'boost' binding (effect_ref_missing + state_ref_missing),
    reply #2 is the correct golden."""
    radio = next(c for c in cases if c["id"] == "E2_radio_channels")
    broken = json.loads(json.dumps(radio["golden"]))
    broken.pop("bindings")        # -> effect ref + binding.state refs dangle
    broken["state"] = [s for s in broken["state"] if s["id"] != "boost_on"]  # -> get/target dangle
    gen = G.ScriptedGenerator({"demo": [broken, radio["golden"]]})
    system = R.build_system_prompt(schema)
    res = R.run_with_repair(gen, system, radio["prompt"], schema,
                            max_retries=MAX_RETRIES, prompt_id="demo")
    print("\n==== repair-loop demo (ScriptedGenerator, offline) ====")
    for h in res["history"]:
        print(f"  attempt {h['attempt']}: valid={h['valid']} "
              f"errors={[e['code'] for e in h['errors']]}")
    print(f"  => valid_after_repair={res['valid_after_repair']} in {res['attempts']} attempts")
    return res


def main(argv):
    schema = V.load_schema()
    pschema = gbnf.load_schema(HERE / "schema.patched.json")
    grammar = gbnf.Grammar.from_text((HERE / "schema.patched.gbnf").read_text())
    cases = load_cases()

    if G.key_available():
        print("ANTHROPIC_API_KEY present -> using Claude STAND-IN generator (live).")
        gen = G.ClaudeStandIn(schema)
        label = f"claude-standin ({gen.model})"
    else:
        print("ANTHROPIC_API_KEY absent -> offline proof with ReplayGenerator "
              "(golden replay) + scripted repair-loop demo.")
        gen = G.ReplayGenerator({c["id"]: c["golden"] for c in cases})
        label = "replay-golden (offline stand-in)"

    summary = run(gen, cases, schema, grammar, pschema, label)
    print_summary(summary)

    demo = repair_loop_demo(cases, schema, grammar, pschema)
    summary["repair_loop_demo"] = {
        "valid_after_repair": demo["valid_after_repair"],
        "attempts": demo["attempts"],
        "history": [{"attempt": h["attempt"], "valid": h["valid"],
                     "errors": [e["code"] for e in h["errors"]]}
                    for h in demo["history"]],
    }

    if "--json" in argv:
        out = pathlib.Path(argv[argv.index("--json") + 1])
        out.write_text(json.dumps(summary, indent=2))
        print(f"\nwrote {out}")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
