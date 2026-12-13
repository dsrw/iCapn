"""cases.py -- case files: a request, the rig facts it assumes, and its behaviour spec, in one record.

Used for the held-out evals and for training-data generation (see CASES.md). One JSON object per
line (JSONL):

    {"id": "H001", "request": "...", "bindings": {...}, "groups": {...},
     "steps": [...], "meta": {...}}

`load(path)` returns harness cases (as fm_harness.load_cases does) with each spec written to
runs/specs-<file stem>/<id>.json for fm_eval. `check(rec)` lists format problems.
"""
from __future__ import annotations

import json
import pathlib
import re

HERE = pathlib.Path(__file__).resolve().parent

MIDI_RE = re.compile(r"^(cc ch(1[0-6]|[1-9]) cc([0-9]|[1-9][0-9]|1[01][0-9]|12[0-7]) (\*|[0-9]|[1-9][0-9]|1[01][0-9]|12[0-7])"
                     r"|pc ch(1[0-6]|[1-9]) prog([0-9]|[1-9][0-9]|1[01][0-9]|12[0-7]))$")
LED = {"dark", "lit", "red", "orange", "yellow", "green", "cyan", "blue", "purple", "neutral"}
SWITCH_ACTIONS = {"press", "release", "hold", "doubletap"}
SLOTS = {"bypass", "select", "position"}
STEP_KEYS = {"comment", "switch", "encoder", "expression", "action", "delta", "position",
             "expect_midi", "led", "blink", "label_has"}


def _check_midi_binding(where: str, m, errs: list):
    if not isinstance(m, dict) or m.get("type") not in ("cc", "pc"):
        errs.append(f"{where}: type must be cc or pc")
        return
    if not 1 <= int(m.get("channel", 0)) <= 16:
        errs.append(f"{where}: channel 1-16")
    key = "cc" if m["type"] == "cc" else "program"
    if not 0 <= int(m.get(key, -1)) <= 127:
        errs.append(f"{where}: {key} 0-127")


def check(rec: dict) -> list[str]:
    errs: list[str] = []
    for k in ("id", "request", "steps"):
        if k not in rec:
            errs.append(f"missing {k}")
    if errs:
        return errs
    if not re.fullmatch(r"[A-Za-z0-9_]+", rec["id"]):
        errs.append("id: letters, digits, _ only")
    for name, b in (rec.get("bindings") or {}).items():
        if not re.fullmatch(r"[a-z][a-z0-9_]*", name):
            errs.append(f"binding {name}: snake_case name")
        for slot, m in b.items():
            if slot == "params":
                for p in m:
                    _check_midi_binding(f"binding {name} param {p.get('id')}", p.get("midi"), errs)
            elif slot in SLOTS:
                _check_midi_binding(f"binding {name}.{slot}", m, errs)
            else:
                errs.append(f"binding {name}: unknown slot {slot}")
    for g, members in (rec.get("groups") or {}).items():
        for m in members:
            if m not in (rec.get("bindings") or {}):
                errs.append(f"group {g}: {m} is not a binding")
    if not rec["steps"]:
        errs.append("steps: empty")
    for i, s in enumerate(rec["steps"]):
        w = f"step {i}"
        extra = set(s) - STEP_KEYS
        if extra:
            errs.append(f"{w}: unknown keys {sorted(extra)}")
        if "switch" in s and s.get("action", "press") not in SWITCH_ACTIONS:
            errs.append(f"{w}: switch action {s.get('action')}")
        for m in s.get("expect_midi", []):
            if not MIDI_RE.match(m):
                errs.append(f"{w}: midi '{m}' (want 'cc chN ccX V' or 'pc chN progP')")
        for k, v in (s.get("led") or {}).items():
            if v not in LED:
                errs.append(f"{w}: led {k}={v} (one of {sorted(LED)})")
        for k, v in (s.get("label_has") or {}).items():
            if not isinstance(v, list) or not v:
                errs.append(f"{w}: label_has {k} must be a non-empty list")
    return errs


def read(path: str | pathlib.Path) -> list[dict]:
    out = []
    for n, line in enumerate(pathlib.Path(path).read_text().splitlines(), 1):
        if line.strip():
            try:
                out.append(json.loads(line))
            except json.JSONDecodeError as e:
                raise ValueError(f"{path}:{n}: {e}") from None
    return out


def load(path: str | pathlib.Path) -> dict:
    path = pathlib.Path(path)
    spec_dir = HERE / "runs" / f"specs-{path.stem}"
    spec_dir.mkdir(parents=True, exist_ok=True)
    cases = {}
    for rec in read(path):
        errs = check(rec)
        if errs:
            raise ValueError(f"{rec.get('id')}: " + "; ".join(errs))
        spec = spec_dir / f"{rec['id']}.json"
        spec.write_text(json.dumps({"name": rec["id"], "steps": rec["steps"]}, indent=1))
        cases[rec["id"]] = {"id": rec["id"], "prompt": rec["request"], "spec": spec,
                            "given_bindings": rec.get("bindings") or {},
                            "given_groups": rec.get("groups") or {}, "meta": rec.get("meta", {})}
    return cases


def unreachable(rec: dict) -> list[str]:
    """MIDI numbers the spec expects that the pipeline can't produce: not parsed from the request
    by fm_v4.midi_facts and not in the bindings."""
    import fm_v4
    f = fm_v4.midi_facts(rec["request"], rec.get("bindings"))
    bcc = {p["midi"]["cc"] for b in (rec.get("bindings") or {}).values() for p in b.get("params", [])
           if (p.get("midi") or {}).get("type") == "cc"}
    miss = set()
    for s in rec["steps"]:
        for m in s.get("expect_midi", []):
            a = re.match(r"cc ch(\d+) cc(\d+)", m)
            b = re.match(r"pc ch(\d+) prog(\d+)", m)
            if a and int(a[1]) not in f["channels"]:
                miss.add(f"ch{a[1]}")
            if a and int(a[2]) not in f["ccs"] and int(a[2]) not in bcc:
                miss.add(f"cc{a[2]}")
            if b and int(b[1]) not in f["channels"]:
                miss.add(f"ch{b[1]}")
            if b and int(b[2]) not in f["programs"]:
                miss.add(f"prog{b[2]}")
    return sorted(miss)


if __name__ == "__main__":
    import sys
    bad = 0
    for p in sys.argv[1:]:
        for rec in read(p):
            errs = check(rec)
            if not errs:
                miss = unreachable(rec)
                if miss:
                    errs = [f"the pipeline can't see {', '.join(miss)}: put them in the request "
                            "with CC/PC/channel next to them, or in bindings"]
            if errs:
                bad += 1
                print(f"{p} {rec.get('id')}: " + "; ".join(errs))
    print("ok" if not bad else f"{bad} bad")
    sys.exit(1 if bad else 0)
