"""v4: the pattern pipeline (fm_patterns) plus extra passes, each switchable so
their effect can be measured separately:

  split  - a requirement-split call: the request as a list of requirements, each
           tagged with the controls it concerns; a control's call sees its own.
  facts  - MIDI numbers (channels, CCs, program changes) parsed from the request by
           code; channel/CC/program fields become closed lists of those numbers.
  choose - pick the pattern in its own small call (with short examples), voted
           over `votes` seeds, then fill only that pattern's fields.

python fm_v4.py --target mac --cases E1,E2 --seeds 1,2,3 --passes split,facts,choose --tag v4
"""
import argparse
import collections
import copy
import json
import re
import time

import convert as C
import fm_device
import fm_harness as H
import fm_patterns as P
from gen_schema import obj, prop, s_arr, s_str

ALL_PASSES = ("split", "facts", "choose")

# Device facts beyond bindings: effects that form an exactly-one-on group (a device DB
# would know these). Only E10 needs one: its prompt names "the amp radio group".
GIVEN_GROUPS = {"E10_panic": {"amp": ["amp_clean", "amp_lead"]}}
_groups: dict = {}


# ---------------------------------------------------------------------------
# facts: MIDI numbers parsed from the request (code, not the model)
# ---------------------------------------------------------------------------
def _nums(spec):
    """'0/1/2', '0-3', '20-27', '8/9' -> list of ints."""
    out = []
    for part in re.split(r"\s*[/,]\s*", spec.strip()):
        m = re.fullmatch(r"(\d+)\s*-\s*(\d+)", part)
        if m:
            out += list(range(int(m.group(1)), int(m.group(2)) + 1))
        elif part.isdigit():
            out.append(int(part))
    return out


def midi_facts(prompt, given):
    t = prompt
    ch = {int(x) for x in re.findall(r"\b(?:ch|channel)\s*(\d{1,2})\b", t, re.I)}
    cc = set()
    for m in re.finditer(r"\bCC\s*#?\s*(\d+(?:\s*-\s*\d+)?)", t, re.I):
        cc |= set(_nums(m.group(1)))
    pc = set()
    for m in re.finditer(r"\b(?:program change|PC)\s*#?\s*(\d+(?:\s*[/,-]\s*\d+)*)", t, re.I):
        pc |= set(_nums(m.group(1)))
    for b in (given or {}).values():
        for slot in (v for k, v in b.items() if k in ("bypass", "select", "position")):
            ch.add(slot.get("channel"))
            if slot.get("type") == "cc":
                cc.add(slot["cc"])
    ch.discard(None)
    release_ok = bool(re.search(r"releas|let go|while (?:held|pressed|down)|momentary|lift", t, re.I))
    return {"channels": sorted(ch), "ccs": sorted(cc), "programs": sorted(pc), "release_ok": release_ok}


def facts_text(f):
    j = lambda xs: ", ".join(map(str, xs)) or "none"
    return (f"MIDI numbers in the request: channels {j(f['channels'])}; CC numbers {j(f['ccs'])}; "
            f"program changes {j(f['programs'])}. A CC number is the controller; its value (0-127) is separate.")


INT_SLOTS = {"channel": "channels", "override_channel": "channels",
             "cc": "ccs", "override_cc": "ccs", "program": "programs"}
INT_BACK = set(INT_SLOTS) | {"release_value"}


def constrain(schema, f):
    """Replace channel/cc/program integer fields with closed string lists of the parsed numbers."""
    s = copy.deepcopy(schema)

    def walk(n):
        if isinstance(n, dict):
            for p in n.get("properties", []):
                key = INT_SLOTS.get(p["name"])
                sch = p["schema"]
                if p["name"] == "release_value" and not f.get("release_ok"):
                    p["schema"] = s_str(["-1"], "the request says nothing about release")
                elif key and sch.get("type") == "integer" and (f[key] or (key == "programs" and sch.get("min", 0) < 0)):
                    vals = [str(v) for v in f[key]]
                    if sch.get("min", 0) < 0:
                        vals.append("-1")
                    p["schema"] = s_str(vals, sch.get("description"))
                else:
                    walk(sch)
            for k in ("items", "anyOf"):
                if k in n:
                    for x in (n[k] if isinstance(n[k], list) else [n[k]]):
                        walk(x)
    walk(s)
    return s


def ints_back(p):
    """Undo constrain(): numeric strings in INT_SLOTS fields -> int."""
    if isinstance(p, dict):
        return {k: (int(v) if k in INT_BACK and isinstance(v, str) and re.fullmatch(r"-?\d+", v) else ints_back(v))
                for k, v in p.items()}
    if isinstance(p, list):
        return [ints_back(x) for x in p]
    return p


# ---------------------------------------------------------------------------
# split: the request as requirements, each tagged with its controls
# ---------------------------------------------------------------------------
SPLIT_INSTR = """Split the user's request into a list of individual requirements, exactly one requirement per item. Keep as much of the user's text as you can. Tag each requirement with every control it concerns."""


def split_job(case, heads, seed):
    ids = [h["id"] for h in heads if h["kind"] != "encoder"]
    sch = obj("Requirements", [prop("requirements", s_arr(obj("Requirement", [
        prop("text", s_str(desc="one requirement, in the user's words")),
        prop("controls", s_arr(s_str(ids), 1, len(ids)))]), 1, 16))])
    prompt = (f"User's request:\n{case['prompt']}\n\nControls:\n" +
              "\n".join(f"- {h['id']} ({h['kind']} {h['index']}): {h['does']}" for h in heads))
    return {"id": "split", "instructions": SPLIT_INSTR, "prompt": prompt, "schema": sch, **H.job_common(seed)}


# ---------------------------------------------------------------------------
# choose: pattern choice as its own call, then fill that pattern only
# ---------------------------------------------------------------------------
CHOOSE_INSTR = P.PATTERN_INSTR.split("Use only numbers")[0] + """Examples (not from this user):
- "chorus on/off" -> toggle_effect
- "kill switch, on only while held" -> momentary_cc
- "tap tempo" -> send_on_press
- "three buttons pick preset A, B or C, one lit at a time" -> choose (one per button)
- "fuzz latches, but while FN is held it is a momentary stutter instead" -> toggle_with_override
- "FN: hold it to change what other switches do" -> modifier
- "reset: all effects off and back to the default amp" -> all_off (effects_on = the default amp)
- "one button steps a recorder off -> arm -> run -> pause -> run -> pause ..." -> state_machine (it never wraps back to off)
- "one button cycles slow / medium / fast, then back to slow" -> cycle
- "one button is the recorder's own rec/play/dub button; it sends the same CC every press and the LED follows rec -> play -> dub -> play ..." -> state_machine (the same CC on every transition)
Pick the pattern for the control you are asked about. First say in a few words what it must do."""


def _pattern_name(o):
    for p in o["properties"]:
        if p["name"] == "pattern":
            return p["schema"]["enum"][0]


def _menu(ids, kind):
    return P._switch_patterns(ids) if kind == "switch" else P._pedal_patterns(ids)


def control_context(case, layout, pats_so_far, i, reqs, facts):
    ids, heads, bindings = P.ids_for(layout, pats_so_far, case["given_bindings"])
    h = heads[i]
    ctx = ["Bindings:\n" + H.bindings_table(bindings)] if bindings else ["Bindings: none (send raw MIDI)"]
    if facts:
        ctx.append(facts_text(facts))
    for g, members in case.get("given_groups", {}).items():
        ctx.append(f"Device group {g} (exactly one on): {', '.join(members)}")
    for k, v in ids["selector_values"].items():
        ctx.append(f"Selector {k}: {', '.join(v)}")
    for k, v in ids["group_values"].items():
        ctx.append(f"Radio group {k}: {', '.join(v)}")
    ctx.append("Controls:\n" + "\n".join(f"- {x['id']} ({x['kind']} {x['index']}): {x['does']}" for x in heads))
    if reqs is not None:
        mine = [r["text"] for r in reqs if h["id"] in r["controls"]]
        ctx.append(f"Requirements for {h['id']}:\n" + ("\n".join(f"- {t}" for t in mine) or "- (none listed)"))
    prompt = (f"User's description:\n{case['prompt']}\n\n" + "\n".join(ctx) +
              f"\n\nConfigure {h['id']} ({h['kind']} {h['index']}): {h['does']}")
    return prompt, ids, h


def choice_job(prompt, ids, h, seed, k):
    names = [_pattern_name(o) for o in _menu(ids, h["kind"])]
    sch = obj("Choice", [prop("what_it_must_do", s_str(desc="a few words")), prop("pattern", s_str(names))])
    return {"id": f"choose_{h['id']}_{k}", "instructions": CHOOSE_INSTR, "prompt": prompt, "schema": sch,
            "seed": (seed or 1) * 100 + k}


def fill_job(prompt, ids, h, pattern, seed, facts, repair=None):
    opts = [o for o in _menu(ids, h["kind"]) if _pattern_name(o) == pattern]
    o = copy.deepcopy(opts[0])
    if pattern == "all_off":  # decide what the press turns ON before listing what goes off
        on = next(x for x in o["properties"] if x["name"] == "effects_on")
        on["description"] = "effects this press turns ON (e.g. the amp it resets to); others go off"
        o["properties"] = [x for x in o["properties"] if x is not on]
        o["properties"].insert(1, on)
    sch = obj("Control", [prop("pattern", o)])
    if facts:
        sch = constrain(sch, facts)
    if repair:
        prompt += "\n\nThe previous choice failed validation:\n" + repair + "\nFix it."
    return {"id": f"fill_{h['id']}", "instructions": P.PATTERN_INSTR, "prompt": prompt + f"\n\nPattern: {pattern}",
            "schema": sch, **H.job_common(seed)}


def state_machine_fill(prompt, ids, h, seed, facts, repair, target, rec):
    """States (with their looks) first, then transitions that can only use those state names."""
    o = next(x for x in _menu(ids, h["kind"]) if _pattern_name(x) == "state_machine")
    by = {x["name"]: x for x in o["properties"]}
    look = by["looks"]["schema"]["items"]
    a = obj("States", [by["selector"], prop("states", s_arr(look, 2, 8,
                       "every state the switch can be in, the initial one first"))])
    if repair:
        prompt += "\n\nThe previous choice failed validation:\n" + repair + "\nFix it."
    [r] = fm_device.run_jobs([{"id": f"states_{h['id']}", "instructions": P.PATTERN_INSTR, "schema": a,
                               "prompt": prompt + "\n\nPattern: state_machine. First list its states.",
                               **H.job_common(seed)}], target)
    rec["calls"] += H.model_calls([r])
    if not r.get("ok"):
        return None
    st = json.loads(r["json"])
    names = list(dict.fromkeys(x["value"] for x in st["states"]))
    tr = copy.deepcopy(by["transitions"])
    for q in tr["schema"]["items"]["properties"]:
        if q["name"] in ("from", "to"):
            q["schema"] = s_str(names)
    b = obj("Transitions", [tr, by["release_value"]])
    if facts:
        b = constrain(b, facts)
    [r] = fm_device.run_jobs([{"id": f"transitions_{h['id']}", "instructions": P.PATTERN_INSTR, "schema": b,
                               "prompt": prompt + f"\n\nPattern: state_machine with states {', '.join(names)} "
                                         f"(initial: {names[0]}). Now write every transition, with the MIDI each sends.",
                               **H.job_common(seed)}], target)
    rec["calls"] += H.model_calls([r])
    if not r.get("ok"):
        return None
    t = ints_back(json.loads(r["json"]))
    return {"pattern": {"pattern": "state_machine", "selector": st["selector"], "looks": st["states"],
                        "transitions": t["transitions"], "release_value": t.get("release_value", -1)}}


def onecall_job(prompt, ids, h, seed, facts, repair=None):
    sch = P.pattern_schema(ids, h["kind"])
    if facts:
        sch = constrain(sch, facts)
    if repair:
        prompt += "\n\nThe previous choice failed validation:\n" + repair + "\nChoose again."
    return {"id": f"pat_{h['id']}", "instructions": P.PATTERN_INSTR, "prompt": prompt, "schema": sch,
            **H.job_common(seed)}


# ---------------------------------------------------------------------------
def configure(case, layout, pats, i, seed, target, rec, passes, votes, reqs, facts, repair=None):
    prompt, ids, h = control_context(case, layout, [p for j, p in enumerate(pats) if j != i], i, reqs, facts)
    if "choose" in passes:
        rs = fm_device.run_jobs([choice_job(prompt, ids, h, seed, k) for k in range(votes)], target)
        rec["calls"] += H.model_calls(rs)
        picks = [json.loads(r["json"])["pattern"] for r in rs if r.get("ok")]
        if not picks:
            return None
        pattern = collections.Counter(picks).most_common(1)[0][0]
        rec.setdefault("choices", {})[h["id"]] = picks
        if pattern == "state_machine":
            return state_machine_fill(prompt, ids, h, seed, facts, repair, target, rec)
        [r] = fm_device.run_jobs([fill_job(prompt, ids, h, pattern, seed, facts, repair)], target)
    else:
        [r] = fm_device.run_jobs([onecall_job(prompt, ids, h, seed, facts, repair)], target)
    rec["calls"] += H.model_calls([r])
    return normalise(ints_back(json.loads(r["json"]))) if r.get("ok") else None


def normalise(c):
    """Deterministic clean-ups of contradictory fills."""
    p = c.get("pattern") or {}
    if p.get("pattern") == "all_off":
        on = list(p.get("effects_on", []))
        for members in _groups.values():  # an exactly-one group: keep the first member named on
            hit = [e for e in on if e in members]
            on = [e for e in on if e not in hit[1:]]
            if hit:
                p["effects_off"] = list(dict.fromkeys(p.get("effects_off", []) + [m for m in members if m != hit[0]]))
        p["effects_on"] = on
        # an effect listed both ways is meant to end up on
        p["effects_off"] = [e for e in p.get("effects_off", []) if e not in on] or p.get("effects_off", [])
    return c


def counted_layout_job(case, seed, repair=None):
    j = P.layout_job(case, seed, repair)
    sch = copy.deepcopy(j["schema"])
    sch["properties"].insert(1, prop("controls_mentioned", s_arr(
        s_str(desc="the user's words for one footswitch or pedal, e.g. 'a second one'"), 1, 16,
        "every footswitch and pedal the request mentions, one per item")))
    return {**j, "schema": sch}


def run_v4(case, target, seed, rec, passes, votes):
    given = case["given_bindings"]
    _groups.clear()
    _groups.update(case.get("given_groups", {}))
    facts = midi_facts(case["prompt"], given) if "facts" in passes else None
    rec["facts"] = facts
    [r] = fm_device.run_jobs([counted_layout_job(case, seed)], target)
    rec["calls"] += H.model_calls([r])
    if not r.get("ok"):
        rec["rounds"].append({"round": 0, "stage": "layout", "error": r.get("error")})
        return None
    raw = json.loads(r["json"])
    said = raw.get("controls_mentioned") or []
    if len(said) > len(raw.get("switches", [])) + len(raw.get("pedals", [])):
        msg = (f"The request mentions {len(said)} controls ({'; '.join(said)}) but only "
               f"{len(raw.get('switches', [])) + len(raw.get('pedals', []))} were listed. List every one.")
        [r2] = fm_device.run_jobs([counted_layout_job(case, seed, msg)], target)
        rec["calls"] += H.model_calls([r2])
        if r2.get("ok"):
            raw = json.loads(r2["json"])
        rec["layout_redone"] = msg
    layout = P.clean_layout(case, raw)
    heads = C.v2_controls(layout)
    reqs = None
    if "split" in passes:
        [r] = fm_device.run_jobs([split_job(case, heads, seed)], target)
        rec["calls"] += H.model_calls([r])
        reqs = json.loads(r["json"])["requirements"] if r.get("ok") else []
        rec["requirements"] = reqs
    pats = [None] * len(heads)
    every = [i for i, h in enumerate(heads) if h["kind"] != "encoder"]
    todo, reps, tree, errs = every, {}, None, None
    for rnd in range(H.MAX_REPAIRS + 1):
        if rnd:
            ctl_errs, other = {}, []
            for e in errs:
                m = re.match(r"^/controls/(\d+)", e["path"])
                (ctl_errs.setdefault(int(m.group(1)), []) if m else other).append(e)
            todo = every if other else sorted(i for i in ctl_errs if i < len(pats))
            reps = {i: json.dumps(pats[i]) + "\nErrors:\n" + H.fmt_errors(ctl_errs.get(i, []) + other) for i in todo}
        for i in todo:
            pats[i] = configure(case, layout, pats, i, seed, target, rec, passes, votes, reqs, facts, reps.get(i))
        tree = P.assemble(layout, None, pats, given)
        errs = H.validate(tree)
        rec["rounds"].append({"round": rnd, "layout": layout, "patterns": pats, "errors": errs})
        if not errs:
            break
    return tree


def run_case(case, target, seed, tag, passes, votes):
    mode = "v4:" + "+".join(p for p in ALL_PASSES if p in passes) + (f"x{votes}" if "choose" in passes else "")
    if P.MENU_REV > 1:
        mode += f"/m{P.MENU_REV}"
    rec = {"case": case["id"], "target": target, "mode": mode, "seed": seed, "calls": [], "rounds": []}
    t = time.time()
    try:
        tree = run_v4(case, target, seed, rec, passes, votes)
    except Exception as ex:
        tree = None
        rec["crash"] = repr(ex)
    rec["wall"] = round(time.time() - t, 1)
    rec["tree"] = tree
    valid = [not r.get("errors") and "error" not in r for r in rec["rounds"]]
    rec["valid_first"] = bool(valid and valid[0] and tree is not None)
    rec["valid_final"] = bool(valid and valid[-1] and tree is not None)
    rec["repairs"] = max(0, len(rec["rounds"]) - 1)
    rec["model_secs"] = round(sum(c.get("secs") or 0 for c in rec["calls"]), 1)
    rec["n_calls"] = len(rec["calls"])
    rec["overflow"] = any("exceeds the maximum allowed context" in (c.get("error") or "") for c in rec["calls"])
    if tree is not None:
        rec["behaviour"] = H.behaviour(case, tree)
        rec["invented"] = H.invented_numbers(case, tree)
    out = H.HERE / "runs" / tag / f"{case['id']}-{target}-{mode.replace(':', '_').replace('+', '-').replace('/', '_')}-s{seed}.json"
    out.parent.mkdir(parents=True, exist_ok=True)
    out.write_text(json.dumps(rec, indent=1))
    return rec


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--target", default="mac")
    ap.add_argument("--cases", default="E1_solo_boost")
    ap.add_argument("--seeds", default="1")
    ap.add_argument("--passes", default="split,facts,choose")
    ap.add_argument("--votes", type=int, default=3)
    ap.add_argument("--tag", default="v4")
    a = ap.parse_args()
    passes = set(x for x in a.passes.split(",") if x)
    cases = H.load_cases()
    for cid, g in P.GIVEN.items():
        if cid in cases:
            cases[cid]["given_bindings"] = g
    for cid, g in GIVEN_GROUPS.items():
        if cid in cases:
            cases[cid]["given_groups"] = g
    sel = [c for c in cases if any(c == x or c.startswith(x + "_") for x in a.cases.split(","))]
    for cid in sel:
        for tgt in a.target.split(","):
            for seed in [int(s) for s in a.seeds.split(",")]:
                print(H.summary_line(run_case(cases[cid], tgt, seed, a.tag, passes, a.votes)), flush=True)


if __name__ == "__main__":
    main()
