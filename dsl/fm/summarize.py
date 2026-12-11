#!/usr/bin/env python3
"""summarize.py -- results table + failure taxonomy from runs/<tag>/*.json.

    ./py summarize.py main            -> markdown to stdout
"""
from __future__ import annotations

import collections
import glob
import json
import pathlib
import re
import statistics as st
import sys

HERE = pathlib.Path(__file__).resolve().parent
ORDER = ["E1_solo_boost", "E2_radio_channels", "E3_looper", "E4_tap_subdiv", "E10_panic", "E0_demo"]
MODES = ["oneshot", "staged", "patterns"]


def load(tag):
    out = []
    for f in sorted(glob.glob(str(HERE / "runs" / tag / "*.json"))):
        r = json.load(open(f))
        if any(c.get("error") == "phone transport failed" for c in r.get("calls", [])):
            continue
        out.append(r)
    return out


def beh(r):
    b = r.get("behaviour") or {}
    return (b.get("passed", 0), b.get("checks", 0)) if b.get("checks") else (0, 0)


def classify(r):
    """coarse failure classes for one run (a run can have several)."""
    cls = set()
    if r.get("overflow"):
        cls.add("context overflow")
    if not r.get("valid_final"):
        cls.add("invalid tree after repair")
    if r.get("invented"):
        cls.add("invented MIDI number")
    b = r.get("behaviour") or {}
    for f in b.get("fails", []):
        if "no control" in f or re.search(r"\((switch|expression|encoder)", f):
            cls.add("missing / misnumbered control")
        elif "midi want" in f:
            want = re.search(r"want @\[(.*?)\] got", f).group(1)
            got = re.search(r"got @\[(.*?)\]", f).group(1)
            if not got:
                cls.add("MIDI missing")
            elif not want:
                cls.add("stray MIDI")
            else:
                wn = set(re.findall(r"cc\d+|prog\d+|ch\d+", want))
                gn = set(re.findall(r"cc\d+|prog\d+|ch\d+", got))
                cls.add("wrong MIDI target" if wn != gn else "wrong MIDI value/logic")
        elif "led" in f:
            cls.add("wrong LED")
        elif "label" in f:
            cls.add("wrong label")
        elif "blink" in f:
            cls.add("param-edit wrong")
    return cls


def main(tag):
    runs = load(tag)
    targets = ["phone", "mac"] + sorted({r["target"] for r in runs} - {"phone", "mac"})
    modes = MODES + sorted({r["mode"] for r in runs} - set(MODES))
    groups = collections.defaultdict(list)
    for r in runs:
        groups[(r["case"], r["target"], r["mode"])].append(r)
    print(f"| eval | device | mode | runs | valid 1st | valid after repair | behaviour checks passed | "
          f"all checks pass | calls | model s | wall s |")
    print("|---|---|---|---|---|---|---|---|---|---|---|")
    for case in ORDER:
        for target in targets:
            for mode in modes:
                rs = groups.get((case, target, mode))
                if not rs:
                    continue
                n = len(rs)
                p = sum(beh(r)[0] for r in rs)
                c = sum(beh(r)[1] for r in rs)
                full = sum(1 for r in rs if beh(r)[1] and beh(r)[0] == beh(r)[1])
                dev = {"phone": "iPhone (Core)", "mac": "Mac (Core Adv.)"}.get(target, target)
                print(f"| {case} | {dev} | {mode} | {n} | {sum(r['valid_first'] for r in rs)}/{n} | "
                      f"{sum(r['valid_final'] for r in rs)}/{n} | "
                      f"{(100 * p / c if c else 0):.0f}% ({p}/{c}) | {full}/{n} | "
                      f"{st.mean(r['n_calls'] for r in rs):.0f} | {st.mean(r['model_secs'] for r in rs):.0f} | "
                      f"{st.mean(r['wall'] for r in rs):.0f} |")
    print()
    print("Failure classes (runs affected / runs):")
    for target in targets:
        for mode in modes:
            rs = [r for r in runs if r["target"] == target and r["mode"] == mode]
            if not rs:
                continue
            cnt = collections.Counter(c for r in rs for c in classify(r))
            print(f"- {target} {mode} ({len(rs)} runs): " +
                  ", ".join(f"{k} {v}" for k, v in cnt.most_common()))


if __name__ == "__main__":
    main(sys.argv[1] if len(sys.argv) > 1 else "main")
