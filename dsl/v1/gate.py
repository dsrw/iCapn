"""gate.py -- every verified pattern fill, rewritten as v1, must still pass its spec.

    python3 dsl/v1/gate.py <fm-dir> [--only CASE] [--show N]

Needs build/rulesc (tools/rulesc.nim), build/fm_eval (dsl/v1/fm_eval.nim) and build/runtime_gate
(dsl/v1/runtime_gate.nim), each `nim c -d:release -o:build/<name> <source>`.
<fm-dir> is dsl/fm from spike/fm-authoring (cases/*.jsonl and runs/gen-*/*.json). For each run
whose behaviour passed every check, the passing round's fills go through expand_v1.assemble, then
`rulesc lower` and `fm_eval` (this branch's reference engine) against the case's steps. The
recorded v0.2 tree is scored the same way as a baseline, so an engine difference isn't blamed on v1.
"""
from __future__ import annotations

import collections
import json
import pathlib
import subprocess
import sys
import tempfile

HERE = pathlib.Path(__file__).resolve().parent
ROOT = HERE.parent.parent
sys.path.insert(0, str(HERE))
import expand_v1 as X  # noqa: E402

RULESC = ROOT / "build/rulesc"
FM_EVAL = ROOT / "build/fm_eval"
RUNTIME_GATE = ROOT / "build/runtime_gate"


def normalise(p, groups):
    """fm_v4.normalise: an all-off keeps one member of each exactly-one group on."""
    if p.get("pattern") == "all_off":
        on = list(p.get("effects_on", []))
        for members in groups.values():
            hit = [e for e in on if e in members]
            on = [e for e in on if e not in hit[1:]]
            if hit:
                p["effects_off"] = list(dict.fromkeys(p.get("effects_off", []) + [m for m in members if m != hit[0]]))
        p["effects_on"] = on
        p["effects_off"] = [e for e in p.get("effects_off", []) if e not in on] or p.get("effects_off", [])
    return p


def load_cases(fm):
    cases = {}
    for f in sorted((fm / "cases").glob("*.jsonl")):
        for line in f.read_text().splitlines():
            if line.strip():
                c = json.loads(line)
                cases[c["id"]] = c
    return cases


def passing_round(rec):
    for r in rec["rounds"]:
        b = r.get("behaviour")
        if r.get("plan") and b and b["checks"] and b["passed"] == b["checks"]:
            return r
    return None


def score(spec_path, tree_path):
    out = subprocess.run([str(FM_EVAL), str(spec_path), str(tree_path)], capture_output=True, text=True)
    try:
        return json.loads(out.stdout)
    except json.JSONDecodeError:
        return {"error": out.stderr or out.stdout, "checks": 0, "passed": 0, "fails": []}


def main():
    fm = pathlib.Path(sys.argv[1])
    only = sys.argv[sys.argv.index("--only") + 1] if "--only" in sys.argv else None
    show = int(sys.argv[sys.argv.index("--show") + 1]) if "--show" in sys.argv else 5
    cases = load_cases(fm)
    work = pathlib.Path(tempfile.mkdtemp(prefix="v1gate-"))
    jobs = []
    for f in sorted(fm.glob(sys.argv[sys.argv.index("--runs") + 1] if "--runs" in sys.argv else "runs/gen-*/*.json")):
        rec = json.loads(f.read_text())
        if only and rec["case"] != only:
            continue
        b = rec.get("behaviour") or {}
        if not b.get("checks") or b["passed"] != b["checks"] or rec["case"] not in cases:
            continue
        r = passing_round(rec)
        if r is None:
            continue
        case = cases[rec["case"]]
        heads = X.heads_of(r["layout"])
        plan = r["plan"]
        pats = [{"pattern": normalise(json.loads(json.dumps(plan[h["id"]]["pattern"])), case.get("groups") or {})}
                if h["id"] in plan else None for h in heads]
        n = len(jobs)
        try:
            doc = X.assemble(r["layout"], pats, case.get("bindings") or {})
        except Exception as e:  # noqa: BLE001
            doc = {"expand_error": f"{type(e).__name__}: {e}"}
        (work / f"{n}.v1.json").write_text(json.dumps(doc))
        (work / f"{n}.v0.json").write_text(json.dumps(rec["tree"]))
        (work / f"{n}.spec.json").write_text(json.dumps({"steps": case["steps"]}))
        pats_used = collections.Counter((p or {}).get("pattern", {}).get("pattern") for p in pats)
        jobs.append({"n": n, "file": str(f.relative_to(fm)), "case": rec["case"], "pats": pats_used})
    # lower all v1 documents in one rulesc run: one line of JSON each
    files = [str(work / f"{j['n']}.v1.json") for j in jobs]
    # one line each needs two or more files (one file prints pretty): repeat a lone one
    out = subprocess.run([str(RULESC), "lower"] + files + files[:1] * (len(files) == 1),
                         capture_output=True, text=True)
    lines = out.stdout.splitlines()
    totals = collections.Counter()
    by_pat = collections.Counter()
    fails = []
    for j, line in zip(jobs, lines):
        low = json.loads(line)
        base = score(work / f"{j['n']}.spec.json", work / f"{j['n']}.v0.json")
        base_ok = base.get("checks") and base["passed"] == base["checks"]
        totals["baseline pass" if base_ok else "baseline fail"] += 1
        if not base_ok:
            continue
        if "error" in low:
            res = {"error": "lower: " + low["error"]}
        else:
            (work / f"{j['n']}.low.json").write_text(json.dumps(low))
            res = score(work / f"{j['n']}.spec.json", work / f"{j['n']}.low.json")
        ok = res.get("checks") and res["passed"] == res["checks"] and "error" not in res
        totals["v1 pass" if ok else "v1 fail"] += 1
        if not ok:
            fails.append((j, res))
            for p in j["pats"]:
                by_pat[p] += 1
    # the same trees compiled and run on the firmware's rules runtime, beside the reference engine
    passed = [j for j in jobs if (work / f"{j['n']}.low.json").exists()]
    args = []
    for j in passed:
        args += [str(work / f"{j['n']}.spec.json"), str(work / f"{j['n']}.low.json")]
    rt_fails = []
    for k in range(0, len(args), 400):
        out = subprocess.run([str(RUNTIME_GATE)] + args[k:k + 400], capture_output=True, text=True)
        for j, line in zip(passed[k // 2:k // 2 + 200], out.stdout.splitlines()):
            probs = json.loads(line)["problems"]
            totals["runtime pass" if not probs else "runtime fail"] += 1
            if probs:
                rt_fails.append((j, probs))
    print(json.dumps(dict(totals)))
    for j, probs in rt_fails[:show]:
        print(f"\n--- runtime: {j['file']} ({j['case']}) work {work}/{j['n']}.*")
        print("\n".join(probs[:6]))
    print("patterns in failing runs:", dict(by_pat.most_common()))
    for j, res in fails[:show]:
        print(f"\n--- {j['file']} ({j['case']}) work {work}/{j['n']}.*")
        print(res.get("error") or "\n".join(res.get("fails", [])[:6]))


if __name__ == "__main__":
    main()
