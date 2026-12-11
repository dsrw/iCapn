"""convert.py -- generation-schema JSON -> canonical DSL tree (dsl/schema.json).

Never raises on odd model output: it converts what it can and lets the
validator judge the result.
"""
from __future__ import annotations

import re

from gen_schema import COLOURS

SNAKE = re.compile(r"[^a-z0-9_]+")


def _dim(hexs: str) -> str:
    return "".join(f"{int(hexs[i:i + 2], 16) // 8:02X}" for i in (0, 2, 4))


def colour_hex(name: str, dim: bool = False) -> str:
    h = COLOURS.get(str(name).lower().replace(" ", "_"), "808080")
    return _dim(h) if dim else h


def expr(e):
    """gen Expr -> canonical expr."""
    if not isinstance(e, dict):
        return e
    k = e.get("k")
    if k in ("bool", "int", "str", "name"):
        return e.get("v")
    if k == "colour":
        return colour_hex(e.get("v", "grey"), bool(e.get("dim")))
    if k == "get":
        return {"get": e.get("state", "")}
    if k == "ctl":
        return {"ctl": e.get("control", ""), "prop": e.get("prop", "down")}
    if k == "group_active":
        return {"group": e.get("group", ""), "prop": "active"}
    if k == "input":
        return {"input": e.get("which", "value")}
    if k == "cmp":
        return {e.get("op", "eq"): [expr(e.get("a")), expr(e.get("b"))]}
    if k in ("and", "or", "concat"):
        return {k: [expr(x) for x in e.get("items", [])]}
    if k == "not":
        return {"not": expr(e.get("x"))}
    if k == "cond":
        out = {"cond": [{"when": expr(c.get("when")), "then": expr(c.get("then"))}
                        for c in e.get("cases", [])]}
        if "else" in e:
            out["else"] = expr(e["else"])
        return out
    if k == "match":
        out = {"match": expr(e.get("on")),
               "cases": {str(c.get("value")): expr(c.get("then")) for c in e.get("cases", [])}}
        if "else" in e:
            out["else"] = expr(e["else"])
        return out
    return e


def value_expr(e):
    """gen Expr in a MIDI value slot -> canonical valueExpr."""
    v = expr(e)
    if isinstance(v, bool):
        return "on" if v else "off"
    if isinstance(v, str):
        return v if v in ("on", "off") else 127
    return v


def midi(m: dict, with_value=True) -> dict:
    t = m.get("type", "cc")
    out = {"type": t, "channel": m.get("channel", 1)}
    if t == "cc":
        out["cc"] = m.get("cc", 0)
        if with_value and "value" in m:
            out["value"] = value_expr(m["value"])
    elif t == "pc":
        out["program"] = m.get("program", 0)
    else:
        out["note"] = m.get("note", 60)
        if with_value and "velocity" in m:
            out["velocity"] = value_expr(m["velocity"])
    return out


def actions(lst) -> list:
    return [a for a in (action(x) for x in (lst or [])) if a]


def action(a: dict):
    if not isinstance(a, dict):
        return None
    op = a.get("op")
    if op == "set":
        return {"op": "set", "target": a.get("target", ""), "value": expr(a.get("value"))}
    if op in ("toggle", "cycle"):
        return {"op": op, "target": a.get("target", "")}
    if op == "select":
        return {"op": "select", "group": a.get("group", ""), "value": expr(a.get("value"))}
    if op == "send":
        return {"op": "send", "midi": midi(a.get("midi", {}))}
    if op == "effect":
        return {"op": "effect", "ref": a.get("ref", ""), "on": expr(a.get("on"))}
    if op == "apply_scene":
        return {"op": "apply_scene", "scene": expr(a.get("scene")),
                "touch_amp": bool(a.get("touch_amp", True))}
    if op == "clear_scene":
        return {"op": "clear_scene", "scene": expr(a.get("scene"))}
    if op == "if":
        out = {"op": "if", "cond": expr(a.get("cond")), "then": actions(a.get("then"))}
        els = actions(a.get("else"))
        if els:
            out["else"] = els
        return out
    return None


def _coerce_default(sd: dict):
    t, d = sd.get("type"), sd.get("default")
    if t == "bool":
        return str(d).strip().lower() in ("true", "1", "on", "yes")
    if t == "int":
        try:
            return int(str(d).strip())
        except ValueError:
            return sd.get("min", 0)
    vals = sd.get("values") or []
    return d if d in vals else (vals[0] if vals else d)


def bindings_from_plan(plan: dict) -> dict:
    out = {}
    for b in plan.get("bindings") or []:
        bid = b.get("id") or f"b{len(out)}"
        ch = b.get("channel", 1)
        e = {}
        if b.get("bypass_cc", -1) >= 0:
            e["bypass"] = {"type": "cc", "channel": ch, "cc": b["bypass_cc"]}
        if b.get("select_pc", -1) >= 0:
            e["select"] = {"type": "pc", "channel": ch, "program": b["select_pc"]}
        if b.get("position_cc", -1) >= 0:
            e["position"] = {"type": "cc", "channel": ch, "cc": b["position_cc"]}
        out[bid] = e
    return out


def assemble(plan: dict, bodies: list, given_bindings: dict | None = None) -> dict:
    """plan (skeleton) + one body per plan control -> canonical tree."""
    tree = {"icapn_dsl": "0.1",
            "device": {"name": plan.get("device") or "device",
                       "default_channel": plan.get("default_channel", 1)}}
    bindings = {k: dict(v) for k, v in (given_bindings or {}).items()} or bindings_from_plan(plan)
    states = []
    for sd in plan.get("state") or []:
        d = {"id": sd.get("id", ""), "type": sd.get("type", "bool")}
        if d["type"] == "enum":
            d["values"] = list(dict.fromkeys(sd.get("values") or []))
        d["default"] = _coerce_default({**sd, **d})
        states.append(d)
        m = sd.get("mirrors")
        if m and m != "none" and m in bindings:
            bindings[m]["state"] = d["id"]
    if bindings:
        tree["bindings"] = bindings
    if states:
        tree["state"] = states
    groups = []
    for g in plan.get("groups") or []:
        gd = {"id": g.get("id", ""), "kind": "radio", "state": g.get("state", ""),
              "min_active": 1, "max_active": 1}
        mem = {m.get("value"): m.get("binding") for m in g.get("members") or []
               if m.get("value") and m.get("binding") and m.get("binding") != "none"}
        if mem:
            gd["members"] = mem
        groups.append(gd)
    if groups:
        tree["groups"] = groups
    scenes = {}
    for s in plan.get("scenes") or []:
        sd = {"effects_on": list(s.get("effects_on") or [])}
        if s.get("amp") and s.get("amp") != "none":
            sd["amp"] = s["amp"]
        scenes[s.get("id", f"s{len(scenes)}")] = sd
    if scenes:
        tree["scenes"] = scenes
    if plan.get("param_edit"):
        tree["param_edit"] = {"enabled": True, "enter": "hold", "hold_ms": 2000}

    controls = []
    for head, body in zip(plan.get("controls") or [], bodies):
        body = body or {}
        kind = head.get("kind", "switch")
        c = {"id": head.get("id", f"c{len(controls)}"), "kind": kind}
        if kind in ("switch", "expression"):
            c["index"] = head.get("index", len(controls) + 1)
        evs = {"switch": ("press", "release", "hold", "doubletap"),
               "encoder": ("rotate", "click", "hold"),
               "expression": ("change", "press", "release")}[kind]
        on = {ev: actions(body.get(ev)) for ev in evs}
        on = {k: v for k, v in on.items() if v}
        if on:
            c["on"] = on
        if kind == "expression":
            c["exp_mode"] = body.get("exp_mode", "continuous")
        if kind == "switch":
            src = body.get("edit_params_of")
            ps = (bindings.get(src) or {}).get("params") if src and src != "none" else None
            if ps and tree.get("param_edit"):
                c["params"] = [{k: v for k, v in p.items() if k != "default"} for p in ps[:3]]
            if body.get("color") is not None:
                c["color"] = expr(body["color"])
            if body.get("label") is not None:
                c["label"] = expr(body["label"])
        controls.append(c)
    tree["controls"] = controls
    return tree


def from_oneshot(gen: dict) -> dict:
    plan = dict(gen)
    ctls = gen.get("controls") or []
    plan["controls"] = [{k: c.get(k) for k in ("id", "kind", "index")} for c in ctls]
    return assemble(plan, [c.get("body") or {} for c in ctls])


# ---- v2: layout + design + bodies -------------------------------------------

def v2_controls(layout: dict) -> list[dict]:
    """Control heads with derived ids; duplicate numbers keep the first."""
    heads, seen = [], set()
    for s in layout.get("switches") or []:
        n = s.get("number")
        if isinstance(n, int) and n not in seen:
            seen.add(n)
            heads.append({"id": f"sw{n}", "kind": "switch", "index": n, "does": s.get("does", "")})
    seen = set()
    for p in layout.get("pedals") or []:
        n = p.get("number")
        if isinstance(n, int) and n not in seen:
            seen.add(n)
            heads.append({"id": f"exp{n}", "kind": "expression", "index": n, "does": p.get("does", "")})
    if layout.get("param_edit"):
        heads.append({"id": "enc", "kind": "encoder", "index": 0,
                      "does": "owned by param edit (rotate = value, click = next param)"})
    return heads


def v2_bindings(layout: dict, given: dict | None) -> dict:
    return {k: dict(v) for k, v in (given or {}).items()} or bindings_from_plan(layout)


def v2_states(design: dict, bindings: dict):
    """(state decls, groups, member bindings). Mirror states are derived: every
    binding with a bypass CC that isn't a radio-group member gets <id>_on."""
    members = {m.get("binding") for g in design.get("groups") or [] for m in g.get("members") or []}
    states, groups = [], []
    for bid, b in bindings.items():
        if "bypass" in b and bid not in members:
            states.append({"id": f"{bid}_on", "type": "bool", "default": False})
            b["state"] = f"{bid}_on"
    for s in design.get("selectors") or []:
        vals = list(dict.fromkeys(s.get("values") or [])) or ["a", "b"]
        states.append({"id": s.get("id", "sel"), "type": "enum", "values": vals,
                       "default": s.get("default") if s.get("default") in vals else vals[0]})
    for g in design.get("groups") or []:
        vals = list(dict.fromkeys(g.get("values") or [])) or ["a", "b"]
        gid = g.get("id", "group")
        states.append({"id": gid, "type": "enum", "values": vals, "default": vals[0]})
        gd = {"id": gid, "kind": "radio", "state": gid, "min_active": 1, "max_active": 1}
        mem = {m.get("value"): m.get("binding") for m in g.get("members") or []
               if m.get("value") in vals and m.get("binding") in bindings}
        if mem:
            gd["members"] = mem
        groups.append(gd)
    for f in design.get("flags") or []:
        states.append({"id": f.get("id", "flag"), "type": "bool", "default": bool(f.get("default"))})
    seen, uniq = set(), []
    for s in states:
        if s["id"] not in seen:
            seen.add(s["id"])
            uniq.append(s)
    return uniq, groups


def assemble_v2(layout: dict, design: dict, bodies: list, given: dict | None = None) -> dict:
    bindings = v2_bindings(layout, given)
    states, groups = v2_states(design or {}, bindings)
    plan = {"device": layout.get("device"), "default_channel": 1,
            "scenes": (design or {}).get("scenes") or [],
            "param_edit": layout.get("param_edit"),
            "controls": v2_controls(layout)}
    conv = []
    for head, body in zip(plan["controls"], bodies):
        body = dict(body or {})
        for ev in body.pop("events", []) or []:
            if isinstance(ev, dict) and ev.get("on"):
                body.setdefault(ev["on"], []).extend(ev.get("do") or [])
        conv.append(body)
    tree = assemble(plan, conv, bindings)
    if states:
        tree["state"] = states
    if groups:
        tree["groups"] = groups
    # keep canonical key order roughly as in schema.md
    order = ["icapn_dsl", "device", "bindings", "state", "groups", "scenes", "param_edit", "controls"]
    return {k: tree[k] for k in order if k in tree}
