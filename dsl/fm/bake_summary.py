"""bake_summary.py -- teacher bake-off table.

usage: ./py bake_summary.py TAG [TAG ...]   (each TAG is a runs/ directory)

Per teacher: cases scored, cases lost to the network (left out of every other column), yield on
the first answer and after corrections (fully correct = every behaviour check passes), share of
checks passed, time per case and cost per case.
Time per case excludes time spent waiting for the network to come back; slow outliers (more than
twice the median) are dropped from the mean and counted in brackets.
"""
import glob
import json
import statistics
import sys
from collections import defaultdict

from deepseek import PRICES


def usd(r):
    """Actual-rate cost if recorded, else from token counts (peak prices: an upper bound)."""
    total = 0.0
    for c in r["calls"]:
        if c.get("usd") is not None:
            total += c["usd"]
            continue
        model = "deepseek-v4-pro" if "pro" in r["target"] else "deepseek-flash"
        if not r["target"].startswith("deepseek"):
            return 0.0
        hp, mp, op = PRICES[model]
        k = c.get("tok") or {}
        hit = k.get("cache_hit") or 0
        total += (hit * hp + ((k.get("prompt") or 0) - hit) * mp + (k.get("output") or 0) * op) / 1e6
    return total


def full(b):
    return bool(b) and b["checks"] > 0 and b["passed"] == b["checks"]


for tag in sys.argv[1:]:
    by = defaultdict(list)
    for f in glob.glob(f"runs/{tag}/*.json"):
        r = json.load(open(f))
        by[(r["target"], r["mode"])].append(r)
    print(f"\n{tag}")
    print("| teacher | mode | scored | lost to network | first answer fully correct | after corrections "
          "| checks passed | median s/case | mean s/case (outliers dropped) | $/case |")
    print("|---|---|---|---|---|---|---|---|---|---|")
    for (target, mode), runs in sorted(by.items()):
        lost = [r for r in runs if r.get("network") and not r.get("behaviour")]
        scored = [r for r in runs if r not in lost]
        n = len(scored)
        first = sum(full(r.get("first_try", r.get("behaviour"))) for r in scored)
        final = sum(full(r.get("behaviour")) for r in scored)
        tp = sum((r.get("behaviour") or {}).get("passed", 0) for r in scored)
        tc = sum((r.get("behaviour") or {}).get("checks", 0) for r in scored)
        secs = [max(0.0, r["wall"] - r.get("net_wait", 0)) for r in scored]
        med = statistics.median(secs) if secs else 0
        kept = [s for s in secs if s <= 2 * med] or secs
        mean = statistics.mean(kept) if kept else 0
        cost = sum(usd(r) for r in runs) / max(len(runs), 1)
        pct = lambda a: f"{a}/{n} ({100 * a / max(n, 1):.0f}%)"
        print(f"| {target} | {mode} | {n} | {len(lost)} | {pct(first)} | {pct(final)} | {100 * tp / max(tc, 1):.0f}% "
              f"| {med:.0f} | {mean:.0f} ({len(secs) - len(kept)} dropped) | {cost:.4f} |")
