#!/usr/bin/env python3
"""fm_harness.py -- generate -> convert -> validate -> repair -> behaviour score,
with Apple's on-device model (Mac CLI or iPhone app) as the generator.

    python3 fm_harness.py --target phone --mode plan_fill --cases E1,E2 --seeds 1,2 --tag night1

Modes:
  oneshot    one call emits the whole tree (generation schema, open ids)
  plan_fill  call 1 = skeleton (bindings/state/groups/scenes/control intents);
             then one call per control, its schema closed over the skeleton's ids

Every run is saved to runs/<tag>/<case>-<target>-<mode>-s<seed>.json.
"""
from __future__ import annotations

import argparse
import json
import pathlib
import re
import subprocess
import sys
import tempfile
import time

import convert as C
import fm_device
import gen_schema as G

HERE = pathlib.Path(__file__).resolve().parent
DSL = HERE.parent
sys.path.insert(0, str(DSL / "authoring"))
import validate as V  # noqa: E402

MAX_REPAIRS = 2

# ---------------------------------------------------------------------------
# eval cases
# ---------------------------------------------------------------------------
_DEMO = json.loads((DSL / "examples/demo-pedal.json").read_text())
DEMO_BINDINGS = {k: {kk: vv for kk, vv in v.items() if kk != "state"} for k, v in _DEMO["bindings"].items()}

PROMPT_TWEAKS = {
    # the original prompts don't number these buttons; behaviour specs need numbers
    "E1_solo_boost": " (Button B / SELECT is switch 1; button A is switch 2.)",
    "E10_panic": " The panic button is switch 1.",
}


def load_cases():
    m = json.loads((DSL / "authoring/eval_prompts.json").read_text())
    cases = {}
    for c in m["cases"]:
        cid = c["id"]
        cases[cid] = {"id": cid, "prompt": c["prompt"] + PROMPT_TWEAKS.get(cid, ""),
                      "spec": HERE / "specs" / f"{cid}.json", "given_bindings": None}
    cases["E0_demo"]["given_bindings"] = DEMO_BINDINGS
    for p in (HERE / "prose_cases.json",):
        if p.exists():
            for c in json.loads(p.read_text()):
                cases[c["id"]] = {"id": c["id"], "prompt": c["prompt"], "spec": None,
                                  "given_bindings": None}
    return cases


def bindings_table(b: dict) -> str:
    lines = []
    for k, v in b.items():
        parts = []
        for slot in ("bypass", "select", "position"):
            if slot in v:
                m = v[slot]
                parts.append(f"{slot} ch{m.get('channel')} " +
                             (f"CC{m['cc']}" if m["type"] == "cc" else f"PC{m.get('program')}"))
        if v.get("params"):
            parts.append("params " + ", ".join(p["id"] for p in v["params"]))
        lines.append(f"- {k}: " + "; ".join(parts))
    return "\n".join(lines)


# ---------------------------------------------------------------------------
# instructions
# ---------------------------------------------------------------------------
PLAN_INSTR = """You design the skeleton of a MIDI foot-controller config from the user's description.
- bindings: one per effect, amp or device function the user names that is switched by MIDI, with the numbers they give (-1 when none). Never invent a MIDI number.
- state: a bool per latching effect (id like reverb_on, mirrors = that effect's binding); an enum per selector, channel choice or state machine (values in order, default = the first); nothing for momentary or one-shot actions.
- groups: an "exactly one of" choice is a radio group over an enum state. members map each value to the binding switched on when chosen; leave members empty when choosing sends a program change.
- scenes: only when the user defines named sets of effects; amp = the group value the scene selects.
- param_edit: true only if holding a switch edits parameters.
- controls: one per footswitch (kind switch, index = its number), the encoder (kind encoder, index 0) only if used, each expression pedal (kind expression, index = its number). intent: one precise line: what it does, its MIDI, its colours."""

FILL_INSTR = """You write one control of a MIDI foot-controller config as JSON.
Handlers are action lists run in order (switch: press, release, hold, doubletap; encoder: rotate, click, hold; expression: change, press, release). Leave unused handlers empty.
Actions: set a state, toggle a bool, cycle an enum (next value, wraps), select a radio group value, send MIDI, effect (sends that binding's on/off CC), apply_scene / clear_scene, if (cond, then, else).
Exprs are tagged objects: bool, int, str (free text), name (an enum value or scene name), colour (+dim), get (a state's value), ctl (another switch's live state: down = physically pressed), group_active, input (the event's value; position for an expression pedal), cmp, and, or, not, concat, cond (first true case wins), match (pick by value).
Patterns:
- latching effect: press [toggle X_on, effect fx on=get X_on]; color cond [get X_on -> colour] else the same colour dim.
- momentary: press sends value 127, release sends value 0.
- radio member: press [select group value V] (plus send pc when a program change is given); color cond [cmp eq group_active V -> colour] else dim.
- selector: press [cycle sel]; color match get sel.
- depends on another switch: if ctl <id> down then ... else ...
- state machine: nested if/else on get state so exactly one branch runs; each branch sets the next value and sends its MIDI.
- expression position: change [send cc value = input position].
- param edit: leave hold empty and set edit_params_of to the effect's binding; none for selectors and scene switches.
color is the LED colour; label is short display text."""

ONESHOT_INSTR = PLAN_INSTR.replace("You design the skeleton of", "You write") + "\nEach control has a body:\n" + \
    FILL_INSTR.split("\n", 1)[1]


def skeleton_text(plan: dict, given: dict | None) -> str:
    out = []
    b = given or C.bindings_from_plan(plan)
    if b:
        out.append("Bindings:\n" + bindings_table(b))
    if plan.get("state"):
        out.append("State: " + "; ".join(
            f"{s.get('id')} ({s.get('type')}" + (f": {', '.join(s.get('values') or [])}" if s.get('type') == 'enum' else "")
            + (f", mirrors {s.get('mirrors')}" if s.get("mirrors") not in (None, "", "none") else "") + ")"
            for s in plan["state"]))
    if plan.get("groups"):
        out.append("Groups: " + "; ".join(
            f"{g.get('id')} over {g.get('state')}" + (" members " + ", ".join(
                f"{m.get('value')}->{m.get('binding')}" for m in g.get("members") or []) if g.get("members") else "")
            for g in plan["groups"]))
    if plan.get("scenes"):
        out.append("Scenes: " + "; ".join(
            f"{s.get('id')}: amp {s.get('amp')}, on {', '.join(s.get('effects_on') or [])}" for s in plan["scenes"]))
    out.append("Controls:\n" + "\n".join(
        f"- {c.get('id')} ({c.get('kind')} {c.get('index')}): {c.get('intent')}" for c in plan.get("controls") or []))
    return "\n".join(out)


def fill_ids(plan: dict, given: dict | None) -> G.Ids:
    st = plan.get("state") or []
    b = list((given or C.bindings_from_plan(plan)).keys())
    lits = []
    for s in st:
        if s.get("type") == "enum":
            lits += s.get("values") or []
    lits += [s.get("id") for s in plan.get("scenes") or [] if s.get("id")]
    return G.Ids(states=[s.get("id") for s in st if s.get("id")],
                 bool_states=[s.get("id") for s in st if s.get("type") == "bool" and s.get("id")],
                 enum_states=[s.get("id") for s in st if s.get("type") == "enum" and s.get("id")],
                 bindings=b, groups=[g.get("id") for g in plan.get("groups") or [] if g.get("id")],
                 controls=[c.get("id") for c in plan.get("controls") or [] if c.get("id")],
                 literals=[x for x in dict.fromkeys(lits) if x], closed=True)


# ---------------------------------------------------------------------------
# jobs
# ---------------------------------------------------------------------------
def job_common(seed):
    return {"seed": seed} if seed else {"greedy": True}


def plan_job(case, seed, repair=None):
    given = case["given_bindings"]
    prompt = case["prompt"]
    if given:
        prompt += "\n\nThe device's effects are already bound (use these ids):\n" + bindings_table(given)
    if repair:
        prompt += "\n\nA previous skeleton failed validation:\n" + json.dumps(repair["plan"], separators=(",", ":")) + \
                  "\nErrors:\n" + repair["errors"] + "\nWrite a corrected skeleton."
    return {"id": "plan", "instructions": PLAN_INSTR, "prompt": prompt,
            "schema": G.plan_schema(list(given) if given else None), **job_common(seed)}


def fill_job(case, plan, i, seed, repair=None):
    head = plan["controls"][i]
    kind = head.get("kind", "switch")
    ids = fill_ids(plan, case["given_bindings"])
    prompt = (f"User's description:\n{case['prompt']}\n\nSkeleton:\n{skeleton_text(plan, case['given_bindings'])}\n\n"
              f"Write control {head.get('id')} ({kind} {head.get('index')}): {head.get('intent')}")
    if repair:
        prompt += "\n\nA previous version of this control failed validation:\n" + \
                  json.dumps(repair["body"], separators=(",", ":")) + "\nErrors:\n" + repair["errors"] + \
                  "\nWrite a corrected version."
    return {"id": f"fill{i}", "instructions": FILL_INSTR, "prompt": prompt,
            **G.fill_job(ids, kind), **job_common(seed)}


def oneshot_job(case, seed, repair=None):
    prompt = case["prompt"]
    j = {"id": "oneshot", "instructions": ONESHOT_INSTR, **G.oneshot_job(), **job_common(seed)}
    if repair:
        prompt += "\n\nYour previous config failed validation:\n" + json.dumps(repair["gen"], separators=(",", ":")) + \
                  "\nErrors:\n" + repair["errors"] + "\nWrite the corrected complete config."
        j["include_schema"] = False  # the schema + previous tree don't both fit in 8K
    j["prompt"] = prompt
    return j


# ---------------------------------------------------------------------------
# scoring helpers
# ---------------------------------------------------------------------------
def validate(tree):
    res = V.validate(tree, V.load_schema())
    return res["errors"]


def fmt_errors(errs, limit=8):
    return "\n".join(f"- {e['path']}: {e['message']}" + (f" ({e['hint']})" if e.get("hint") else "")
                     for e in errs[:limit])


def behaviour(case, tree):
    if not case.get("spec") or not case["spec"].exists():
        return None
    with tempfile.NamedTemporaryFile("w", suffix=".json", delete=False) as f:
        json.dump(tree, f)
    p = subprocess.run([str(HERE / "fm_eval"), str(case["spec"]), f.name], capture_output=True, text=True)
    pathlib.Path(f.name).unlink()
    try:
        return json.loads(p.stdout.strip().splitlines()[-1])
    except Exception:
        return {"checks": 0, "passed": 0, "fails": [], "error": (p.stderr or p.stdout)[-500:]}


def invented_numbers(case, tree):
    """MIDI numbers in the tree that appear nowhere in the prompt / given bindings."""
    known = set(int(x) for x in re.findall(r"\d+", case["prompt"]))
    if case["given_bindings"]:
        known |= set(int(x) for x in re.findall(r"\d+", json.dumps(case["given_bindings"])))
    used = set()

    def walk(n):
        if isinstance(n, dict):
            if n.get("type") == "cc" and isinstance(n.get("cc"), int):
                used.add(n["cc"])
            if n.get("type") == "pc" and isinstance(n.get("program"), int):
                used.add(n["program"])
            for v in n.values():
                walk(v)
        elif isinstance(n, list):
            for v in n:
                walk(v)
    walk(tree)
    return sorted(used - known)


def model_calls(results):
    return [{k: r.get(k) for k in ("id", "ok", "secs", "wall", "tok", "error", "usd", "network", "net_wait", "retried", "net_errors", "busy")
             if k in r or k in ("id", "ok", "secs", "wall", "tok", "error")} for r in results]


# ---------------------------------------------------------------------------
# the two pipelines
# ---------------------------------------------------------------------------
def run_oneshot(case, target, seed, rec):
    gen, tree, errs = None, None, None
    for rnd in range(MAX_REPAIRS + 1):
        rep = {"gen": gen, "errors": fmt_errors(errs)} if rnd else None
        [r] = fm_device.run_jobs([oneshot_job(case, seed, rep)], target)
        rec["calls"] += model_calls([r])
        if not r.get("ok"):
            rec["rounds"].append({"round": rnd, "error": r.get("error")})
            if rnd == 0 or gen is None:
                return None
            break
        gen = json.loads(r["json"])
        tree = C.from_oneshot(gen)
        errs = validate(tree)
        rec["rounds"].append({"round": rnd, "gen": gen, "errors": errs})
        if not errs:
            break
    return tree


def run_plan_fill(case, target, seed, rec):
    given = case["given_bindings"]
    plan, bodies, tree, errs = None, None, None, None
    for rnd in range(MAX_REPAIRS + 1):
        ctl_errs, plan_errs = {}, []
        for e in errs or []:
            m = re.match(r"^/controls/(\d+)", e["path"])
            (ctl_errs.setdefault(int(m.group(1)), []) if m else plan_errs).append(e)
        if rnd == 0 or plan_errs:
            rep = {"plan": plan, "errors": fmt_errors(plan_errs)} if rnd else None
            [r] = fm_device.run_jobs([plan_job(case, seed, rep)], target)
            rec["calls"] += model_calls([r])
            if not r.get("ok"):
                rec["rounds"].append({"round": rnd, "stage": "plan", "error": r.get("error")})
                return tree
            plan = json.loads(r["json"])
            todo = list(range(len(plan.get("controls") or [])))
            bodies = [None] * len(todo)
            reps = {}
        else:
            todo = sorted(ctl_errs)
            reps = {i: {"body": bodies[i], "errors": fmt_errors(ctl_errs[i])} for i in todo}
        jobs = [fill_job(case, plan, i, seed, reps.get(i)) for i in todo]
        res = fm_device.run_jobs(jobs, target) if jobs else []
        rec["calls"] += model_calls(res)
        fill_errors = []
        for i, r in zip(todo, res):
            if r.get("ok"):
                bodies[i] = json.loads(r["json"])
            else:
                fill_errors.append({"control": i, "error": r.get("error")})
        tree = C.assemble(plan, bodies, given)
        errs = validate(tree)
        rec["rounds"].append({"round": rnd, "plan": plan, "bodies": bodies, "errors": errs,
                              "fill_errors": fill_errors})
        if not errs:
            break
    return tree


# ---------------------------------------------------------------------------
# v2 "staged": layout -> design -> one fill per control
# ---------------------------------------------------------------------------
LAYOUT_INSTR = """You read a description of a MIDI foot controller and list its parts.
- bindings: each effect, amp, channel or function driven by MIDI, with exactly the channel and CC/program number the user gives. Never invent a number. A value like 127 is not a CC number.
- switches: one line per footswitch the user describes, numbered as the user numbers them (from 1). 'does' restates precisely what it does, with its MIDI numbers and colours.
- pedals: expression pedals (Exp 1, Exp 2), only if the user mentions them; buttons are switches.
- param_edit: true only if the user wants hold-to-edit parameters."""

DESIGN_INSTR = """You decide what memory a MIDI foot controller needs. Each on/off effect already has its own state named <binding>_on: don't add those.
- selectors: a value that steps through a list the user describes (values in the user's order, named as the user names them).
- groups: a choice where exactly one of several options is active. members map a value to the effect binding switched on when chosen; leave members empty when choosing just sends a program change.
- scenes: only when the user names sets of effects that switch together.
- flags: other on/off memory, e.g. whether a scene switch is on.
Leave a list empty when it isn't needed."""

FILL_INSTR_V2 = FILL_INSTR.replace(
    "Handlers are action lists run in order (switch: press, release, hold, doubletap; encoder: rotate, click, hold; expression: change, press, release). Leave unused handlers empty.",
    "events: list only the events this control uses (switch: press, release, hold, doubletap; expression: change, press, release); each runs its actions in order.").replace(
    "toggle X_on, effect fx on=get X_on", "toggle fx_on, effect fx on=get fx_on").replace(
    "cond [get X_on -> colour]", "cond [get fx_on -> colour]").replace(
    "- param edit: leave hold empty", "- param edit: no hold event")


def v2_ids(layout, design, given):
    bindings = C.v2_bindings(layout, given)
    states, groups = C.v2_states(design, bindings)
    lits = [v for st in states if st["type"] == "enum" for v in st["values"]]
    lits += [s.get("id") for s in design.get("scenes") or [] if s.get("id")]
    heads = C.v2_controls(layout)
    return G.Ids(states=[x["id"] for x in states],
                 bool_states=[x["id"] for x in states if x["type"] == "bool"],
                 enum_states=[x["id"] for x in states if x["type"] == "enum"],
                 bindings=list(bindings), groups=[g["id"] for g in groups],
                 controls=[h["id"] for h in heads], literals=[x for x in dict.fromkeys(lits) if x],
                 closed=True), bindings, states, groups, heads


def v2_skeleton(layout, design, given):
    ids, bindings, states, groups, heads = v2_ids(layout, design, given)
    out = ["Bindings:\n" + bindings_table(bindings)] if bindings else []
    if states:
        out.append("States: " + "; ".join(
            f"{x['id']} ({x['type']}" + (": " + ", ".join(x["values"]) if x["type"] == "enum" else "") + ")"
            for x in states))
    if groups:
        out.append("Radio groups: " + "; ".join(
            f"{g['id']}" + (" (" + ", ".join(f"{k} switches on {v}" for k, v in g.get("members", {}).items()) + ")"
                            if g.get("members") else "") for g in groups))
    if design.get("scenes"):
        out.append("Scenes: " + "; ".join(
            f"{s.get('id')}: amp {s.get('amp')}, effects on {', '.join(s.get('effects_on') or [])}"
            for s in design["scenes"]))
    out.append("Controls:\n" + "\n".join(f"- {h['id']} ({h['kind']} {h['index']}): {h['does']}" for h in heads))
    return "\n".join(out)


def layout_job(case, seed, repair=None):
    given = case["given_bindings"]
    prompt = case["prompt"]
    if given:
        prompt += "\n\nThe device's effects are already bound:\n" + bindings_table(given)
    if repair:
        prompt += "\n\nA previous answer had problems:\n" + repair["errors"] + "\nFix them."
    return {"id": "layout", "instructions": LAYOUT_INSTR, "prompt": prompt,
            "schema": G.layout_schema(list(given) if given else None), **job_common(seed)}


def design_job(case, layout, seed, repair=None):
    bindings = C.v2_bindings(layout, case["given_bindings"])
    prompt = (f"User's description:\n{case['prompt']}\n\nBindings:\n{bindings_table(bindings)}\n\nSwitches:\n" +
              "\n".join(f"- {h['id']}: {h['does']}" for h in C.v2_controls(layout)))
    if repair:
        prompt += "\n\nA previous design failed validation:\n" + json.dumps(repair["design"], separators=(",", ":")) + \
                  "\nErrors:\n" + repair["errors"] + "\nWrite a corrected design."
    return {"id": "design", "instructions": DESIGN_INSTR, "prompt": prompt,
            "schema": G.design_schema(list(bindings)), **job_common(seed)}


def fill_job_v2(case, layout, design, i, seed, repair=None):
    ids, _, _, _, heads = v2_ids(layout, design, case["given_bindings"])
    h = heads[i]
    prompt = (f"User's description:\n{case['prompt']}\n\nConfig so far:\n{v2_skeleton(layout, design, case['given_bindings'])}\n\n"
              f"Write control {h['id']} ({h['kind']} {h['index']}): {h['does']}")
    if repair:
        prompt += "\n\nA previous version of this control failed validation:\n" + \
                  json.dumps(repair["body"], separators=(",", ":")) + "\nErrors:\n" + repair["errors"] + \
                  "\nWrite a corrected version."
    return {"id": f"fill_{h['id']}", "instructions": FILL_INSTR_V2, "prompt": prompt,
            **G.fill_job_v2(ids, h["kind"]), **job_common(seed)}


def run_staged(case, target, seed, rec):
    given = case["given_bindings"]
    layout = design = bodies = tree = errs = None
    for rnd in range(MAX_REPAIRS + 1):
        ctl_errs, design_errs, layout_errs = {}, [], []
        for e in errs or []:
            m = re.match(r"^/controls/(\d+)", e["path"])
            if m:
                ctl_errs.setdefault(int(m.group(1)), []).append(e)
            elif e["path"].startswith("/bindings"):
                layout_errs.append(e)
            else:
                design_errs.append(e)
        redo_layout = rnd == 0 or bool(layout_errs)
        redo_design = redo_layout or bool(design_errs)
        if redo_layout:
            rep = {"errors": fmt_errors(layout_errs)} if rnd else None
            [r] = fm_device.run_jobs([layout_job(case, seed, rep)], target)
            rec["calls"] += model_calls([r])
            if not r.get("ok"):
                rec["rounds"].append({"round": rnd, "stage": "layout", "error": r.get("error")})
                return tree
            layout = json.loads(r["json"])
        if redo_design:
            rep = {"design": design, "errors": fmt_errors(design_errs)} if (rnd and design_errs) else None
            [r] = fm_device.run_jobs([design_job(case, layout, seed, rep)], target)
            rec["calls"] += model_calls([r])
            if not r.get("ok"):
                rec["rounds"].append({"round": rnd, "stage": "design", "error": r.get("error")})
                return tree
            design = json.loads(r["json"])
            heads = C.v2_controls(layout)
            todo, reps = list(range(len(heads))), {}
            bodies = [None] * len(heads)
        else:
            todo = sorted(i for i in ctl_errs if i < len(bodies))
            reps = {i: {"body": bodies[i], "errors": fmt_errors(ctl_errs[i])} for i in todo}
        jobs = [fill_job_v2(case, layout, design, i, seed, reps.get(i)) for i in todo]
        res = fm_device.run_jobs(jobs, target) if jobs else []
        rec["calls"] += model_calls(res)
        fill_errors = []
        for i, r in zip(todo, res):
            if r.get("ok"):
                bodies[i] = json.loads(r["json"])
            else:
                fill_errors.append({"control": i, "error": r.get("error")})
        tree = C.assemble_v2(layout, design, bodies, given)
        errs = validate(tree)
        rec["rounds"].append({"round": rnd, "layout": layout, "design": design, "bodies": bodies,
                              "errors": errs, "fill_errors": fill_errors})
        if not errs:
            break
    return tree


def run_case(case, target, mode, seed, tag):
    rec = {"case": case["id"], "target": target, "mode": mode, "seed": seed, "calls": [], "rounds": []}
    t = time.time()
    try:
        tree = {"oneshot": run_oneshot, "plan_fill": run_plan_fill, "staged": run_staged}[mode](case, target, seed, rec)
    except Exception as ex:  # keep the night going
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
        rec["behaviour"] = behaviour(case, tree)
        rec["invented"] = invented_numbers(case, tree)
    out = HERE / "runs" / tag / f"{case['id']}-{target}-{mode}-s{seed}.json"
    out.parent.mkdir(parents=True, exist_ok=True)
    out.write_text(json.dumps(rec, indent=1))
    return rec


def summary_line(r):
    b = r.get("behaviour") or {}
    beh = f"{b.get('passed', 0)}/{b.get('checks', 0)}" if b else "-"
    return (f"{r['case']:<18} {r['target']:<5} {r['mode']:<9} s{r['seed']} "
            f"valid1={int(r['valid_first'])} valid={int(r['valid_final'])} rep={r['repairs']} "
            f"beh={beh:<6} calls={r['n_calls']} model={r['model_secs']}s wall={r['wall']}s "
            f"inv={r.get('invented')} {'OVERFLOW' if r['overflow'] else ''}{r.get('crash', '')}")


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--target", default="mac")
    ap.add_argument("--mode", default="plan_fill")
    ap.add_argument("--cases", default="E1_solo_boost")
    ap.add_argument("--seeds", default="1")
    ap.add_argument("--tag", default="dev")
    a = ap.parse_args()
    cases = load_cases()
    sel = [c for c in cases if any(c == x or c.startswith(x + "_") for x in a.cases.split(","))]
    for cid in sel:
        for tgt in a.target.split(","):
            for mode in a.mode.split(","):
                for seed in [int(s) for s in a.seeds.split(",")]:
                    r = run_case(cases[cid], tgt, mode, seed, a.tag)
                    print(summary_line(r), flush=True)


if __name__ == "__main__":
    main()
