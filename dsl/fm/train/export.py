"""export.py -- teacher runs -> chat-format fine-tuning data for mlx-lm (LoRA).

usage: ./py train/export.py OUT_DIR TAG [TAG ...] [--first-try-only] [--valid 0.1]

Each teacher run (fm_v4 --passes plan) whose final config passes every behaviour check becomes
two examples, using exactly the prompts the pipeline sends:
  1. layout: request -> the teacher's layout answer (rec["layout_raw"])
  2. plan:   request + bindings + facts + controls -> the teacher's passing plan
The student is meant to run the same two steps with the same prompts, its output held to the same
JSON schemas by a grammar (so the schema text is left out of the prompt).
Runs that needed corrections are kept unless --first-try-only; each example's metadata says which.
Held-out cases are refused: they must never be trained on.
"""
import argparse
import json
import pathlib
import random
import sys

HERE = pathlib.Path(__file__).resolve().parent.parent
sys.path.insert(0, str(HERE))

import cases as case_files  # noqa: E402
import convert as C  # noqa: E402
import fm_v4  # noqa: E402

CASE_FILES = sorted((HERE / "cases").glob("*.jsonl"))
EXCLUDE = {line.split()[0] for line in (HERE / "train" / "exclude.txt").read_text().splitlines()
           if line.strip() and not line.startswith("#")}


def all_cases():
    out = {}
    for f in CASE_FILES:
        if "heldout" in f.name:
            continue
        for cid, c in case_files.load(str(f)).items():
            out[cid] = c
    return out


def examples(rec, case):
    plan_rounds = [r for r in rec["rounds"] if r.get("plan")]
    if not plan_rounds or "layout_raw" not in rec:
        return []
    final = plan_rounds[-1]
    layout = final["layout"]
    heads = C.v2_controls(layout)
    lay = fm_v4.counted_layout_job(case, None)
    plan = fm_v4.plan_job(case, layout, heads, rec.get("facts"), None)
    meta = {"case": rec["case"], "target": rec["target"], "seed": rec["seed"],
            "corrections": len(plan_rounds) - 1}
    msg = lambda job, answer: {"messages": [
        {"role": "system", "content": job["instructions"]},
        {"role": "user", "content": job["prompt"]},
        {"role": "assistant", "content": json.dumps(answer, separators=(",", ":"))}], "meta": meta}
    return [msg(lay, rec["layout_raw"]), msg(plan, final["plan"])]


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("out")
    ap.add_argument("tags", nargs="+")
    ap.add_argument("--first-try-only", action="store_true")
    ap.add_argument("--valid", type=float, default=0.1)
    a = ap.parse_args()
    if any("heldout" in t for t in a.tags):
        sys.exit("refusing: held-out runs are never training data")
    cases = all_cases()
    exs, kept, skipped = [], 0, {"failed": 0, "network": 0, "corrected": 0, "no_case": 0, "old_run": 0}
    for tag in a.tags:
        for f in sorted((HERE / "runs" / tag).glob("*.json")):
            rec = json.loads(f.read_text())
            b = rec.get("behaviour") or {}
            if rec.get("network") and not b:
                skipped["network"] += 1
                continue
            if not b or b.get("checks", 0) == 0 or b["passed"] != b["checks"]:
                skipped["failed"] += 1
                continue
            if rec["case"] in EXCLUDE:
                skipped["excluded"] = skipped.get("excluded", 0) + 1
                continue
            if rec["case"] not in cases:
                skipped["no_case"] += 1
                continue
            if a.first_try_only and len([r for r in rec["rounds"] if r.get("plan")]) > 1:
                skipped["corrected"] += 1
                continue
            e = examples(rec, cases[rec["case"]])
            if not e:
                skipped["old_run"] += 1
                continue
            exs.append(e)
            kept += 1
    # split by case, so both of a case's examples land on the same side
    random.Random(0).shuffle(exs)
    n_valid = max(1, int(len(exs) * a.valid)) if len(exs) > 1 else 0
    out = pathlib.Path(a.out)
    out.mkdir(parents=True, exist_ok=True)
    for name, part in (("valid", exs[:n_valid]), ("train", exs[n_valid:])):
        with open(out / f"{name}.jsonl", "w") as fh:
            for pair in part:
                for ex in pair:
                    fh.write(json.dumps({"messages": ex["messages"]}) + "\n")
        with open(out / f"{name}.meta.jsonl", "w") as fh:
            for pair in part:
                fh.write(json.dumps(pair[0]["meta"]) + "\n")
    print(f"kept {kept} runs -> {2 * (kept - n_valid)} train / {2 * n_valid} valid examples in {out}; skipped {skipped}")


if __name__ == "__main__":
    main()
