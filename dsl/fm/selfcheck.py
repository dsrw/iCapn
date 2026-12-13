"""selfcheck.py -- does a generated config do what the model itself said it would?

At run time there is no behaviour spec: only the request, the facts pulled from it, the
model's own layout (a plain-English line per control) and the config. This runs the config
in the engine (`fm_eval --trace`), pressing every switch and moving every pedal, and lists
disagreements a user would spot:

- a switch or pedal from the layout (or a pedal the request names) that's missing or does nothing;
- a PC, CC, "CC n value v" or colour in a control's own description that the control never sends or shows;
- a program change or CC number from the request that the config never uses.

No list is a guarantee of correctness. A non-empty list means "try again" (fm_v4 --self-check).
"""
from __future__ import annotations

import json
import pathlib
import re
import subprocess
import tempfile

import fm_v4 as V

HERE = pathlib.Path(__file__).resolve().parent

COLOURS = {"red": "red", "orange": "orange", "amber": "orange", "yellow": "yellow", "green": "green",
           "cyan": "cyan", "teal": "cyan", "blue": "blue", "purple": "purple", "violet": "purple",
           "white": "neutral"}
PRESSES = 4  # enough to walk a 3-step cycle back to the start, or a looper rec -> play -> dub -> play


def probe(layout_raw: dict, tree: dict) -> list[dict]:
    steps = []
    for n in sorted({s.get("number") for s in layout_raw.get("switches", []) if isinstance(s.get("number"), int)}
                    | {c["index"] for c in tree.get("controls", []) if c.get("kind") == "switch"}):
        for _ in range(PRESSES):
            steps += [{"switch": n, "action": "press", "_c": str(n)}, {"switch": n, "action": "release", "_c": str(n)}]
    for c in tree.get("controls", []):
        if c.get("kind") == "expression":
            for p in (0, 64, 127):
                steps.append({"expression": c["index"], "action": "change", "position": p, "_c": f"exp{c['index']}"})
            for act in ("press", "release", "press", "release"):
                steps.append({"expression": c["index"], "action": act, "_c": f"toe{c['index']}"})
    return steps


def trace(layout_raw: dict, tree: dict) -> dict:
    steps = probe(layout_raw, tree)
    with tempfile.TemporaryDirectory() as d:
        sp, tp = pathlib.Path(d, "s.json"), pathlib.Path(d, "t.json")
        sp.write_text(json.dumps({"steps": [{k: v for k, v in s.items() if k != "_c"} for s in steps]}))
        tp.write_text(json.dumps(tree))
        out = subprocess.run([str(HERE / "fm_eval"), "--trace", str(sp), str(tp)], capture_output=True, text=True)
    t = json.loads(out.stdout)
    seen: dict[str, dict] = {}
    for s, r in zip(steps, t["steps"]):
        o = seen.setdefault(s["_c"], {"midi": set(), "colours": set()})
        o["midi"] |= set(r["midi"])
    for r in t["steps"]:                     # colours: whatever an LED shows at any point
        for k, fam in r["leds"].items():
            seen.setdefault(k, {"midi": set(), "colours": set()})["colours"].add(fam)
    return {"controls": set(t["controls"]), "seen": seen}


def _mentions(text: str) -> dict:
    f = V.midi_facts(text, None)
    vals: dict[int, set] = {}
    for a, b in re.findall(r"\bCC\s*#?\s*(\d+)\s*(?:value|val|=)\s*(\d+)(?![\d-])(?!\s+-\s*\d)", text, re.I):
        if int(a) <= 127 and int(b) <= 127:
            vals.setdefault(int(a), set()).add(int(b))
    cols = {COLOURS[w] for w in re.findall(r"[a-z]+", text.lower()) if w in COLOURS}
    return {"programs": set(f["programs"]), "values": vals, "colours": cols,
            "sends": bool(re.search(r"\b(?:CC|PC|program)\s*#?\s*\d", text, re.I))}


def _request_ccs(prompt: str) -> set:
    """CC numbers the request names outright: "CC 20", "CC#20", "CCs 20, 21 and 22" (not values)."""
    out = {int(n) for n in re.findall(r"\bCC\s*#?\s*(\d+)", prompt, re.I)}
    for m in re.finditer(rf"\bCCs\s*#?\s*{V.NUM_LIST}", prompt, re.I):
        out |= set(V._nums(m.group(1)))
    return {n for n in out if n <= 127}


def _parts(msgs):
    pcs, ccs, pairs = set(), set(), set()
    for m in msgs:
        if m.startswith("pc "):
            pcs.add(int(m.rsplit("prog", 1)[1]))
        else:
            _, _, c, v = m.split()
            ccs.add(int(c[2:]))
            pairs.add((int(c[2:]), int(v)))
    return pcs, ccs, pairs


def _tree_numbers(tree):
    ccs, pcs = set(), set()

    def walk(n):
        if isinstance(n, dict):
            if n.get("type") == "cc" and isinstance(n.get("cc"), int):
                ccs.add(n["cc"])
            if n.get("type") == "pc" and isinstance(n.get("program"), int):
                pcs.add(n["program"])
            for v in n.values():
                walk(v)
        elif isinstance(n, list):
            for v in n:
                walk(v)
    walk(tree)
    return ccs, pcs


def mismatches(prompt: str, facts: dict, layout_raw: dict, tree: dict | None, errors=None,
               bindings: dict | None = None) -> list[str]:
    if tree is None:
        return ["no configuration"]
    if errors:
        return ["invalid: " + "; ".join(e.get("message", str(e))[:120] for e in errors[:3])]
    tr = trace(layout_raw, tree)
    seen, out = tr["seen"], []
    all_msgs = set().union(*(o["midi"] for o in seen.values())) if seen else set()

    for sw in layout_raw.get("switches", []):
        n, does = str(sw.get("number")), sw.get("does", "")
        if n not in tr["controls"]:
            out.append(f"switch {n} is in the layout but not configured")
            continue
        o = seen.get(n, {"midi": set(), "colours": set()})
        m = _mentions(does)
        if not o["midi"] and o["colours"] <= {"dark"}:
            out.append(f"switch {n} sends nothing and never lights")
            continue
        if not o["midi"] and m["sends"] and re.search(r"\bsend", does, re.I):
            out.append(f"switch {n}: its description says it sends MIDI but pressing it sends nothing")
        pcs, ccs, pairs = _parts(o["midi"])
        if len(m["programs"]) == 1 and not m["programs"] & pcs:
            out.append(f"switch {n}: its description says PC {min(m['programs'])} but pressing it never sends it")
        for a, want in sorted(m["values"].items()):
            got = {b for c, b in pairs if c == a}
            if len(m["values"]) == 1 and len(want) == 1 and got and not want & got:
                out.append(f"switch {n}: its description says CC {a} value {min(want)} but it sends CC {a} "
                           f"value {', '.join(map(str, sorted(got)))}")
        for name, b in (bindings or {}).items():
            cc = (b.get("bypass") or {}).get("cc")
            if (cc is not None and re.search(r"\b" + re.escape(name.replace("_", " ")) + r"\b", does, re.I)
                    and re.search(r"\b(?:turns?|switch(?:es)?|kicks?|engages?|enables?)\b[^.;]*\bon\b", does, re.I)
                    and cc not in ccs and not re.search(r"\b(?:held|hold|while)\b", does, re.I)):
                out.append(f"switch {n}: its description mentions {name.replace('_', ' ')} but pressing it never "
                           f"switches it (CC {cc})")
        if len(m["colours"]) == 1 and not m["colours"] & o["colours"]:
            out.append(f"switch {n}: its description says "
                       f"{' / '.join(sorted(c.replace('neutral', 'white') for c in m['colours']))} "
                       f"but its LED never shows that")

    pedals = {str(p.get("number")): p.get("does", "") for p in layout_raw.get("pedals", [])}
    asked = set(re.findall(r"\bexp(?:ression)?\s*(?:pedal\s*)?#?\s*([1-4])\b", prompt, re.I))
    for n in sorted(asked - set(pedals)):
        out.append(f"the request mentions expression pedal {n} but the layout leaves it out")
    for n, does in sorted(pedals.items()):
        k = f"exp{n}"
        if k not in tr["controls"]:
            out.append(f"pedal {n} is in the layout but not configured")
        elif not seen.get(k, {}).get("midi") and not re.search(r"\btoe\b", does, re.I):
            out.append(f"pedal {n} sends nothing when moved")
        if k in tr["controls"] and re.search(r"\btoe\b", does, re.I) and not seen.get(f"toe{n}", {}).get("midi"):
            out.append(f"pedal {n}: its description has a toe switch but pressing it sends nothing")

    facts = V.midi_facts(prompt, None)   # the request alone: rig bindings may list effects it never asks for
    tccs, tpcs = _tree_numbers(tree)
    pcs, ccs, _ = _parts(all_msgs)
    for p in sorted(set(facts["programs"]) - pcs - tpcs):
        out.append(f"the request mentions PC {p} but nothing sends it")
    for c in sorted(_request_ccs(prompt) - ccs - tccs):
        out.append(f"the request mentions CC {c} but nothing uses it")
    zero_ok = {a for a in re.findall(r"\bCC\s*#?\s*(\d+)[^.;]{0,40}?\bvalues?\s*(?:of\s*)?0\b", prompt, re.I)}
    sent = {}
    for msg in all_msgs:
        if msg.startswith("cc "):
            _, _, c, v = msg.split()
            sent.setdefault(int(c[2:]), set()).add(int(v))
    for c in sorted(_request_ccs(prompt)):
        if sent.get(c) == {0} and str(c) not in zero_ok:
            out.append(f"the request mentions CC {c} but it is only ever sent with value 0")
    return out
