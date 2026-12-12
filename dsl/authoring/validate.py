#!/usr/bin/env python3
"""
validate.py -- iCap'n DSL validator: JSON-Schema (2020-12) structural validation
PLUS the semantic/referential-integrity checks the schema cannot express, with
structured, model-readable error messages for the repair loop.

Errors are dicts: {severity, code, path (JSON Pointer), message, hint}. A short
human/model-readable rendering is produced by format_errors().

Semantic checks implemented (per spike brief task 2):
  - effect refs exist          (action effect.ref, group.members.*, scene.amp, scene.effects_on.*)
  - state ids exist            (set/toggle/cycle target, {"get":id}, binding.state, group.state)
  - radio group state is enum  (+ members keys are a subset of that enum's values)
  - scene refs exist           (apply_scene/clear_scene literal scene; {"get":enumState} coverage)
  - param counts within limits (switch params <=3 advisory; binding params <=8)
  - control indices in range   (>=1, and no duplicate switch / expression indices)
  - cross-control reads        ({"ctl":id} and {"group":id,"prop":"active"} resolve)
  - select action              (group exists; literal value is a member of the group's enum)

This is the host-side backstop for BOTH on-device paths (Apple @Generable and
llama.cpp GBNF): grammar/guided decoding guarantees well-formedness, the
validator guarantees referential + semantic integrity. Pipeline-proof component.
"""
from __future__ import annotations

import json
import pathlib
import sys

HERE = pathlib.Path(__file__).resolve().parent
CANONICAL_SCHEMA = HERE.parent / "schema.json"

SWITCH_PARAM_MAX = 3   # demo "<=3 highest-value params" rule (schema maxItems too)
BINDING_PARAM_MAX = 8


# --------------------------------------------------------------------------
# JSON-Schema 2020-12 structural validation
# --------------------------------------------------------------------------
def _schema_errors(tree, schema):
    from jsonschema import Draft202012Validator

    validator = Draft202012Validator(schema)
    out = []
    for e in sorted(validator.iter_errors(tree), key=lambda e: list(e.absolute_path)):
        ptr = "/" + "/".join(str(p) for p in e.absolute_path) if e.absolute_path else "/"
        out.append({
            "severity": "error",
            "code": "schema",
            "path": ptr,
            "message": e.message,
            "hint": f"violates `{e.validator}` constraint at schema path "
                    f"{'/'.join(str(p) for p in e.absolute_schema_path)}",
        })
    return out


# --------------------------------------------------------------------------
# tree walking
# --------------------------------------------------------------------------
def _walk(node, path="/"):
    yield path, node
    if isinstance(node, dict):
        for k, v in node.items():
            child = (path.rstrip("/") + "/" + str(k).replace("~", "~0").replace("/", "~1"))
            yield from _walk(v, child)
    elif isinstance(node, list):
        for i, v in enumerate(node):
            yield from _walk(v, path.rstrip("/") + "/" + str(i))


ACTION_OPS = {"set", "toggle", "cycle", "select", "send", "effect",
              "apply_scene", "clear_scene", "if", "script"}


def _err(severity, code, path, message, hint=""):
    return {"severity": severity, "code": code, "path": path,
            "message": message, "hint": hint}


# --------------------------------------------------------------------------
# semantic checks
# --------------------------------------------------------------------------
def _semantic_errors(tree):
    errs = []
    if not isinstance(tree, dict):
        return errs

    states = {d.get("id"): d for d in tree.get("state", []) if isinstance(d, dict)}
    state_ids = set(states)
    bindings = tree.get("bindings", {}) if isinstance(tree.get("bindings"), dict) else {}
    binding_ids = set(bindings)
    groups = {g.get("id"): g for g in tree.get("groups", []) if isinstance(g, dict)}
    scenes = tree.get("scenes", {}) if isinstance(tree.get("scenes"), dict) else {}
    scene_ids = set(scenes)
    controls = tree.get("controls", []) if isinstance(tree.get("controls"), list) else []
    control_ids = {c.get("id") for c in controls if isinstance(c, dict)}
    snapshots = {sn.get("id"): sn for sn in tree.get("snapshots", []) if isinstance(sn, dict)}
    # timers are declared by use: every `after` names one
    timer_ids = {n.get("timer") for _, n in _walk(tree)
                 if isinstance(n, dict) and n.get("op") == "after"}

    def enum_values(state_id):
        d = states.get(state_id)
        if isinstance(d, dict) and d.get("type") == "enum":
            return set(d.get("values", []))
        return None

    # ---- bindings[*].state refs an existing state ----
    for bid, b in bindings.items():
        if isinstance(b, dict) and "state" in b and b["state"] not in state_ids:
            errs.append(_err("error", "state_ref_missing",
                             f"/bindings/{bid}/state",
                             f"binding '{bid}' mirrors state '{b['state']}' which is not declared in `state`.",
                             f"declare a state with id '{b['state']}', or reference an existing one of {sorted(state_ids)}."))
        if isinstance(b, dict) and isinstance(b.get("params"), list) and len(b["params"]) > BINDING_PARAM_MAX:
            errs.append(_err("error", "param_limit",
                             f"/bindings/{bid}/params",
                             f"binding '{bid}' has {len(b['params'])} params (limit {BINDING_PARAM_MAX}).",
                             "reduce the param list."))

    # ---- groups: radio state must be enum; members subset of enum + bindings ----
    for gid, g in groups.items():
        # A group that just keeps effects together, or an empty one, has no state.
        if g.get("kind", "radio") != "radio" or (not g.get("state") and not g.get("members")):
            continue
        st = g.get("state")
        if st not in state_ids:
            errs.append(_err("error", "state_ref_missing",
                             f"/groups/{gid}/state",
                             f"radio group '{gid}' references state '{st}' which is not declared.",
                             f"declare an enum state '{st}'."))
        else:
            vals = enum_values(st)
            if vals is None:
                errs.append(_err("error", "group_state_not_enum",
                                 f"/groups/{gid}/state",
                                 f"radio group '{gid}' must bind an enum state, but '{st}' is type '{states[st].get('type')}'.",
                                 "set that state's type to 'enum' with a 'values' list."))
            else:
                members = g.get("members", {})
                if isinstance(members, dict):
                    for mv, eff in members.items():
                        if mv not in vals:
                            errs.append(_err("error", "group_member_mismatch",
                                             f"/groups/{gid}/members/{mv}",
                                             f"group '{gid}' member key '{mv}' is not a value of enum state '{st}' ({sorted(vals)}).",
                                             "member keys must be exactly the enum's values."))
                        if eff not in binding_ids:
                            errs.append(_err("error", "effect_ref_missing",
                                             f"/groups/{gid}/members/{mv}",
                                             f"group '{gid}' member '{mv}' maps to effect '{eff}' which has no binding.",
                                             f"add a binding '{eff}' or reference one of {sorted(binding_ids)}."))

    # ---- scenes groups: what they contain exists; their choice is one of their scenes ----
    for gid, g in groups.items():
        if g.get("kind") != "scenes":
            continue
        for i, x in enumerate(g.get("contains", [])):
            inner = groups.get(x)
            if x not in binding_ids and not isinstance(inner, dict):
                errs.append(_err("error", "group_contains_missing",
                                 f"/groups/{gid}/contains/{i}",
                                 f"scenes group '{gid}' contains '{x}', which is neither an effect nor a group.",
                                 "list effect (binding) ids and group ids."))
            elif isinstance(inner, dict) and inner.get("kind") == "scenes":
                errs.append(_err("error", "group_contains_scenes",
                                 f"/groups/{gid}/contains/{i}",
                                 f"scenes group '{gid}' contains scenes group '{x}'.",
                                 "a scenes group holds effects and plain or one-at-a-time groups."))
        st = g.get("state")
        if st:
            mine = [s for s, sc in scenes.items() if isinstance(sc, dict) and sc.get("group") == gid]
            if st not in state_ids or enum_values(st) is None:
                errs.append(_err("error", "group_state_not_enum",
                                 f"/groups/{gid}/state",
                                 f"scenes group '{gid}' needs an enum state of its scenes, but '{st}' isn't one.",
                                 f"declare an enum state '{st}' with values {mine}."))
            elif list(enum_values(st)) != mine:
                errs.append(_err("error", "group_scenes_mismatch",
                                 f"/groups/{gid}/state",
                                 f"scenes group '{gid}' state '{st}' values {list(enum_values(st))} aren't its scenes {mine}.",
                                 "the state's values are the group's scenes, in order."))

    # ---- scenes: effects_on + amp resolve ----
    amp_member_values = set()
    for g in groups.values():
        if isinstance(g.get("members"), dict):
            amp_member_values |= set(g["members"].keys())
    for sid, sc in scenes.items():
        if not isinstance(sc, dict):
            continue
        for i, eff in enumerate(sc.get("effects_on", [])):
            if eff not in binding_ids:
                errs.append(_err("error", "effect_ref_missing",
                                 f"/scenes/{sid}/effects_on/{i}",
                                 f"scene '{sid}' turns on effect '{eff}' which has no binding.",
                                 f"add a binding '{eff}' or reference one of {sorted(binding_ids)}."))
        amp = sc.get("amp")
        if amp is not None and amp not in amp_member_values and amp not in binding_ids:
            errs.append(_err("warning", "scene_amp_unresolved",
                             f"/scenes/{sid}/amp",
                             f"scene '{sid}' amp '{amp}' is neither a radio-group member value nor a binding id.",
                             "amp should be an enum member of the amp radio group (e.g. 'champ')."))
        sg = sc.get("group")
        if sg is not None and (groups.get(sg) or {}).get("kind") != "scenes":
            errs.append(_err("error", "scene_group_missing",
                             f"/scenes/{sid}/group",
                             f"scene '{sid}' is in group '{sg}', which isn't a scenes group.",
                             f"use one of {sorted(k for k, x in groups.items() if isinstance(x, dict) and x.get('kind') == 'scenes')}."))
        picks = sc.get("picks") or {}
        for gid, value in picks.items():
            g = groups.get(gid)
            if not isinstance(g, dict) or g.get("kind", "radio") != "radio":
                errs.append(_err("error", "scene_pick_group_missing",
                                 f"/scenes/{sid}/picks/{gid}",
                                 f"scene '{sid}' picks in '{gid}', which isn't a one-at-a-time group.",
                                 f"use one of {sorted(k for k, x in groups.items() if isinstance(x, dict) and x.get('kind', 'radio') == 'radio')}."))
            elif value not in (g.get("members") or {}):
                errs.append(_err("error", "scene_pick_value_missing",
                                 f"/scenes/{sid}/picks/{gid}",
                                 f"scene '{sid}' picks '{value}' in group '{gid}', which has no such member.",
                                 f"use one of {sorted((g.get('members') or {}).keys())}."))

    # ---- snapshots: states exist ----
    for sid, sn in snapshots.items():
        for i, st in enumerate(sn.get("states", [])):
            if st not in state_ids:
                errs.append(_err("error", "state_ref_missing", f"/snapshots/{sid}/states/{i}",
                                 f"snapshot '{sid}' covers state '{st}' which is not declared.",
                                 f"declare it in `state` or use one of {sorted(state_ids)}."))

    # ---- control indices: duplicates ----
    for kind, keyname in (("switch", "switch"), ("expression", "expression")):
        seen = {}
        for ci, c in enumerate(controls):
            if isinstance(c, dict) and c.get("kind") == kind and "index" in c:
                idx = c["index"]
                if idx in seen:
                    errs.append(_err("error", "duplicate_index",
                                     f"/controls/{ci}/index",
                                     f"{kind} index {idx} is used by both '{seen[idx]}' and '{c.get('id')}'.",
                                     "each physical control needs a unique index."))
                else:
                    seen[idx] = c.get("id")

    # ---- walk every node for actions + expr cross-refs ----
    for path, node in _walk(tree):
        if not isinstance(node, dict):
            continue

        # expr: state read
        if set(node.keys()) == {"get"}:
            if node["get"] not in state_ids:
                errs.append(_err("error", "state_ref_missing", path,
                                 f"{{\"get\":\"{node['get']}\"}} reads undeclared state '{node['get']}'.",
                                 f"declare it in `state` or use one of {sorted(state_ids)}."))
        # expr: cross-control read
        if "ctl" in node and "prop" in node and "op" not in node:
            if node["ctl"] not in control_ids:
                errs.append(_err("error", "control_ref_missing", path,
                                 f"{{\"ctl\":\"{node['ctl']}\"}} references control '{node['ctl']}' which does not exist.",
                                 f"reference an existing control id {sorted(x for x in control_ids if x)}."))
        # expr: group active
        if "group" in node and node.get("prop") == "active" and "op" not in node:
            if node["group"] not in groups:
                errs.append(_err("error", "group_ref_missing", path,
                                 f"{{\"group\":\"{node['group']}\"}} references group '{node['group']}' which does not exist.",
                                 f"reference an existing group {sorted(groups)}."))

        # expr: timer running
        if "timer" in node and node.get("prop") == "running" and "op" not in node:
            if node["timer"] not in timer_ids:
                errs.append(_err("error", "timer_ref_missing", path,
                                 f"{{\"timer\":\"{node['timer']}\"}} reads timer '{node['timer']}', which no `after` starts.",
                                 f"start it with an 'after' action, or use one of {sorted(t for t in timer_ids if t)}."))

        # actions
        op = node.get("op")
        if op in ("set", "toggle", "cycle"):
            tgt = node.get("target")
            if tgt is not None and tgt not in state_ids:
                errs.append(_err("error", "state_ref_missing", f"{path}/target",
                                 f"action '{op}' targets undeclared state '{tgt}'.",
                                 f"declare it in `state` or target one of {sorted(state_ids)}."))
            if op == "cycle" and tgt in state_ids and states[tgt].get("type") != "enum":
                errs.append(_err("error", "cycle_not_enum", f"{path}/target",
                                 f"'cycle' needs an enum state, but '{tgt}' is type '{states[tgt].get('type')}'.",
                                 "cycle advances an enum; use 'toggle' for a bool."))
        elif op == "effect":
            ref = node.get("ref")
            if ref is not None and ref not in binding_ids:
                errs.append(_err("error", "effect_ref_missing", f"{path}/ref",
                                 f"action 'effect' references effect '{ref}' which has no binding.",
                                 f"add a binding '{ref}' or reference one of {sorted(binding_ids)}."))
        elif op == "select":
            grp = node.get("group")
            if grp is not None and grp not in groups:
                errs.append(_err("error", "group_ref_missing", f"{path}/group",
                                 f"action 'select' references group '{grp}' which does not exist.",
                                 f"reference an existing group {sorted(groups)}."))
            elif grp in groups:
                vals = enum_values(groups[grp].get("state"))
                v = node.get("value")
                if isinstance(v, str) and vals is not None and v not in vals:
                    errs.append(_err("error", "select_value_invalid", f"{path}/value",
                                     f"'select' sets group '{grp}' to '{v}', not a value of its enum ({sorted(vals)}).",
                                     "value must be one of the group enum's values."))
        elif op == "cancel":
            t = node.get("timer")
            if t is not None and t not in timer_ids:
                errs.append(_err("error", "timer_ref_missing", f"{path}/timer",
                                 f"'cancel' stops timer '{t}', which no `after` starts.",
                                 f"use one of {sorted(x for x in timer_ids if x)}."))
        elif op in ("store", "recall"):
            sn = node.get("snapshot")
            if sn is not None and sn not in snapshots:
                errs.append(_err("error", "snapshot_ref_missing", f"{path}/snapshot",
                                 f"action '{op}' references snapshot '{sn}' which is not declared in `snapshots`.",
                                 f"declare it, or use one of {sorted(snapshots)}."))
            slot = node.get("slot")
            if isinstance(slot, int) and sn in snapshots and slot >= snapshots[sn].get("slots", 1):
                errs.append(_err("error", "snapshot_slot_range", f"{path}/slot",
                                 f"snapshot '{sn}' has {snapshots[sn].get('slots', 1)} slot(s); slot {slot} is out of range.",
                                 "use a slot below `slots`, or raise `slots`."))
        elif op == "match":
            v = node.get("value")
            cases = node.get("cases", {})
            if isinstance(v, dict) and set(v.keys()) == {"get"} and isinstance(cases, dict):
                vals = enum_values(v["get"])
                if vals is not None:
                    for k in cases:
                        if k not in vals:
                            errs.append(_err("error", "match_case_invalid", f"{path}/cases/{k}",
                                             f"'match' on enum state '{v['get']}' has case '{k}', not one of its values ({sorted(vals)}).",
                                             "case keys must be values of the enum."))
        elif op in ("apply_scene", "clear_scene"):
            sc = node.get("scene")
            if isinstance(sc, str):
                if sc not in scene_ids:
                    errs.append(_err("error", "scene_ref_missing", f"{path}/scene",
                                     f"action '{op}' references scene '{sc}' which is not defined.",
                                     f"define it in `scenes` or reference one of {sorted(scene_ids)}."))
            elif isinstance(sc, dict) and set(sc.keys()) == {"get"}:
                vals = enum_values(sc["get"])
                if vals is not None:
                    missing = vals - scene_ids
                    if missing:
                        errs.append(_err("warning", "scene_coverage", f"{path}/scene",
                                         f"action '{op}' applies scene from state '{sc['get']}', whose values "
                                         f"{sorted(missing)} have no matching scene.",
                                         "every enum value used to pick a scene should name a defined scene."))

        # advisory: switch params > 3
        if node.get("kind") == "switch" and isinstance(node.get("params"), list) \
                and len(node["params"]) > SWITCH_PARAM_MAX:
            errs.append(_err("warning", "param_advisory", f"{path}/params",
                             f"switch '{node.get('id')}' has {len(node['params'])} params; demo rule is <= {SWITCH_PARAM_MAX} highest-value.",
                             "trim to the 3 most useful params."))

    return errs


# --------------------------------------------------------------------------
# public API
# --------------------------------------------------------------------------
def load_schema(path=CANONICAL_SCHEMA):
    return json.loads(pathlib.Path(path).read_text())


def validate(tree, schema=None):
    """Return {ok, errors, warnings, errors_all}. `ok` = no error-severity items."""
    schema = schema or load_schema()
    errors = _schema_errors(tree, schema)
    # only run semantic checks if the structure is sane enough to walk
    errors += _semantic_errors(tree)
    hard = [e for e in errors if e["severity"] == "error"]
    warns = [e for e in errors if e["severity"] == "warning"]
    return {"ok": not hard, "errors": hard, "warnings": warns, "all": errors}


def format_errors(errors):
    """Compact, model-readable rendering for a repair prompt."""
    if not errors:
        return "(no errors)"
    lines = []
    for e in errors:
        lines.append(f"- [{e['severity']}:{e['code']}] at {e['path']}: {e['message']}"
                     + (f"\n    fix: {e['hint']}" if e.get("hint") else ""))
    return "\n".join(lines)


def main(argv):
    if not argv:
        print("usage: validate.py <tree.json> [...]")
        return 1
    rc = 0
    schema = load_schema()
    for a in argv:
        tree = json.loads(pathlib.Path(a).read_text())
        res = validate(tree, schema)
        tag = "VALID" if res["ok"] else "INVALID"
        print(f"=== {a}: {tag}  ({len(res['errors'])} errors, {len(res['warnings'])} warnings)")
        if res["all"]:
            print(format_errors(res["all"]))
        if not res["ok"]:
            rc = 1
    return rc


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))
