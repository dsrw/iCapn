#!/usr/bin/env python3
"""fm_patterns.py -- v3: pattern-level generation.

Instead of writing handlers and exprs, the model picks one behaviour pattern
per control from a closed menu and fills its typed slots; code expands the
pattern into the canonical tree. Stages:
  1. layout   (same as v2: bindings + one line per switch/pedal)
  2. design   selectors + radio groups only (closed over binding ids)
  3. one pattern call per control, closed over every id and value so far

    ./py fm_patterns.py --target phone --cases E1,E2 --seeds 1,2,3 --tag pat
"""
from __future__ import annotations

import argparse
import json
import re
import time

import convert as C
import fm_device
import fm_harness as H
import gen_schema as G
from gen_schema import COLOURS, obj, prop, s_arr, s_bool, s_const, s_int, s_str

COL = s_str(list(COLOURS) + ["dark"])  # "dark" = off: users say "dark" for an unlit LED
MENU_REV = 8  # 8: looper stopped colour; 7: looper release value (press-then-release devices); 6: looper pattern (starts empty; stop/clear via set_value), momentary on/off values, scenes never list amp-group members as effects; 5: pedal_toggle_and_position (wah: toe switch + sweep); 4: release only if asked, state_machine states before transitions, layout counts controls, 'dark' colour; 3: optional release values; 2: per-step CC in cycle; cycle vs state_machine described by whether the sequence wraps


# ---------------------------------------------------------------------------
# facts: bindings come from the device DB, not the model
# ---------------------------------------------------------------------------
def _cc(ch, n):
    return {"bypass": {"type": "cc", "channel": ch, "cc": n}}


GIVEN = {
    "E0_demo": H.DEMO_BINDINGS,
    "E1_solo_boost": {"boost": _cc(2, 2)},
    "E2_radio_channels": {"boost": _cc(2, 20)},
    "E3_looper": {},
    "E4_tap_subdiv": {},
    "E10_panic": {"reverb": _cc(2, 40), "drive": _cc(2, 41), "delay": _cc(2, 42),
                  "amp_clean": _cc(2, 50), "amp_lead": _cc(2, 51)},
}

LAYOUT_INSTR = """You read a description of a MIDI foot controller and list its controls.
- switches: one line per footswitch the user describes, numbered as the user numbers them (from 1). 'does' restates precisely what it does, with its MIDI numbers, values and colours.
- pedals: expression pedals (Exp 1, Exp 2) only if the user mentions them; otherwise empty.
- param_edit: true only if the user wants hold-to-edit parameters."""


def layout_job(case, seed, repair=None):
    given = case["given_bindings"] or {}
    prompt = case["prompt"]
    if given:
        prompt += "\n\nThe device's effects are already bound:\n" + H.bindings_table(given)
    if repair:
        prompt += "\n\nA previous answer had problems:\n" + repair + "\nFix them."
    sch = G.layout_schema(["x"])  # no bindings property: they are given
    return {"id": "layout", "instructions": LAYOUT_INSTR, "prompt": prompt, "schema": sch, **H.job_common(seed)}


def clean_layout(case, layout):
    if not re.search(r"\b(exp|expression|pedal)", case["prompt"], re.I):
        layout["pedals"] = []
    return layout


# ---------------------------------------------------------------------------
# design (selectors + groups)
# ---------------------------------------------------------------------------
DESIGN_INSTR = """You decide what memory a MIDI foot controller needs, from the user's description. Use the user's own names.
- selectors: a value that steps through a list the user describes (values in the user's order, each once).
- groups: a choice where exactly one of several options is active. members map a value to the effect binding switched on when chosen; leave members empty when choosing just sends a program change.
Most configs need few or none: leave a list empty when the user describes nothing like it."""


def design_schema(binding_ids):
    bn = s_str(list(binding_ids) + ["none"]) if binding_ids else s_str(["none"])
    return obj("Design", [
        prop("selectors", s_arr(obj("Selector", [
            prop("id", s_str(desc="snake_case")), prop("values", s_arr(s_str(), 2, 8))]), 0, 3)),
        prop("groups", s_arr(obj("RadioGroup", [
            prop("id", s_str(desc="snake_case")), prop("values", s_arr(s_str(), 2, 6)),
            prop("members", s_arr(obj("Member", [prop("value", s_str()), prop("binding", bn)]), 0, 6))]),
            0, 2)),
    ])


# ---------------------------------------------------------------------------
# pattern menu
# ---------------------------------------------------------------------------
PATTERN_INSTR = """You configure one control of a MIDI foot controller by choosing the ONE pattern that matches what it does, and filling its fields from the user's description.
Switch patterns:
- toggle_effect: latching on/off of a bound effect; LED shows it.
- momentary_cc: a CC sent with one value when the switch goes down and another when it is released (usually 127 and 0).
- send_on_press: sends one fixed CC value on every press (e.g. tap tempo).
- choose: this switch is one option of an exactly-one-of choice (all its switches share one group name); optionally sends a program change and/or switches an effect on while chosen; lit while chosen.
- cycle: each press steps a selector to its next value, wrapping from the last back to the first; per-value colour, label and optional MIDI (a CC value, and optionally that step's own CC number).
- state_machine: each press moves a selector along explicit from -> to transitions, sending MIDI on each. Use it when the sequence does not simply wrap back to the start (e.g. off -> arm -> run -> pause -> run -> pause ...).
- looper: one switch runs a looper: from empty it records, then plays, then overdub -> play -> overdub ...; from stopped it plays. Each step sends its own CC and value. Other switches stop or clear it with set_value on its selector ('stopped' or 'empty').
- set_value: each press sets a selector to one value (e.g. a looper's stop/clear), optionally sending a CC.
- scene_switch: toggles the scene chosen by a selector on/off; on applies that scene's effects (others off) and amp, off turns its effects off and leaves the amp.
- all_off: one press turns a list of effects off (and can turn a default, e.g. the clean amp, on).
- toggle_with_override: latching effect normally, but while another switch is held down it is a momentary CC instead, with its own colour and label.
- modifier: does nothing itself; other switches read whether it is held down.
Pedal patterns:
- pedal_toggle: the pedal's toe switch toggles a bound effect.
- pedal_position: the pedal's position is sent as a CC.
- pedal_toggle_and_position: both on one pedal, like a wah: the toe switch toggles a bound effect and the position is sent as a CC.
Use only numbers the user gave. Colours are names; the off look is derived."""


LOOPER_STATES = ["empty", "recording", "playing", "overdubbing", "stopped"]


def _switch_patterns(ids, free=False):
    """free: selector/group names are open strings (a whole-plan call declares and uses them at once)."""
    sel_vals = ids["selector_values"]
    grp_vals = ids["group_values"]
    eff = s_str(ids["effects"]) if ids["effects"] else s_str(["none"])
    effn = s_str(ids["effects"] + ["none"]) if ids["effects"] else s_str(["none"])
    sw_other = s_str(ids["switches"]) if ids["switches"] else s_str()
    label = s_str(desc="short display text")
    sel_name = s_str(desc="snake_case selector name" + (f"; existing: {', '.join(sel_vals)}" if sel_vals else ""))
    grp_name = s_str(desc="snake_case name shared by every switch of the same exactly-one choice" +
                     (f"; existing: {', '.join(grp_vals)}" if grp_vals else ""))
    pats = [
        obj("ToggleEffect", [prop("pattern", s_const("toggle_effect")), prop("effect", eff),
                             prop("colour", COL), prop("label", label)]),
        obj("MomentaryCC", [prop("pattern", s_const("momentary_cc")), prop("channel", s_int(1, 16)),
                            prop("cc", s_int(0, 127)), prop("on_value", s_int(0, 127, "value sent when pressed")),
                            prop("off_value", s_int(0, 127, "value sent when released")),
                            prop("colour", COL), prop("label", label)]),
        obj("Looper", [prop("pattern", s_const("looper")), prop("selector", sel_name), prop("channel", s_int(1, 16)),
                       prop("record_cc", s_int(0, 127)), prop("record_value", s_int(0, 127)),
                       prop("play_cc", s_int(0, 127)), prop("play_value", s_int(0, 127)),
                       prop("overdub_cc", s_int(0, 127)), prop("overdub_value", s_int(0, 127)),
                       prop("after_record", s_str(["play", "overdub"], "what the press after recording does")),
                       prop("release_value", s_int(-1, 127, "value the same CC is sent again with on release (devices that need press then release, e.g. 0), or -1")),
                       prop("record_colour", COL), prop("play_colour", COL), prop("overdub_colour", COL),
                       prop("stopped_colour", COL, "LED while stopped ('dark' unless the user says otherwise)")]),
        obj("SendOnPress", [prop("pattern", s_const("send_on_press")), prop("channel", s_int(1, 16)),
                            prop("cc", s_int(0, 127)), prop("value", s_int(0, 127)),
                            prop("release_value", s_int(-1, 127, "CC value sent on release, or -1")),
                            prop("colour", COL), prop("label", label)]),
        obj("Choose", [prop("pattern", s_const("choose")), prop("group", grp_name),
                       prop("value", s_str(desc="this switch's option, e.g. its channel or amp name")),
                       prop("member", effn, "effect switched on while this option is chosen, or none"),
                       prop("channel", s_int(1, 16)),
                       prop("program", s_int(-1, 127, "program change to send, or -1")),
                       prop("colour", COL), prop("label", label)]),
        obj("Cycle", [prop("pattern", s_const("cycle")), prop("selector", sel_name),
                      prop("channel", s_int(1, 16)),
                      prop("cc", s_int(-1, 127, "CC sent on each step, or -1")),
                      prop("steps", s_arr(obj("Step", [
                          prop("value", s_str()), prop("colour", COL), prop("label", label),
                          prop("cc_value", s_int(0, 127)),
                          prop("cc", s_int(-1, 127, "this step's own CC number, or -1 to use the pattern's"))]),
                          2, 8, "in order, starting with the initial value"))]),
        obj("StateMachine", [prop("pattern", s_const("state_machine")), prop("selector", sel_name),
                             prop("transitions", s_arr(obj("Transition", [
                                 prop("from", s_str()), prop("to", s_str()), prop("channel", s_int(1, 16)),
                                 prop("cc", s_int(-1, 127)), prop("cc_value", s_int(0, 127))]), 2, 8,
                                 "first 'from' is the initial value")),
                             prop("looks", s_arr(obj("Look", [
                                 prop("value", s_str()), prop("colour", COL), prop("label", label)]), 2, 8)),
                             prop("release_value", s_int(-1, 127, "CC value re-sent on release (devices that need press then release, e.g. 0), or -1"))]),
        obj("AllOff", [prop("pattern", s_const("all_off")), prop("effects_off", s_arr(eff, 1, 10)),
                       prop("effects_on", s_arr(eff, 0, 4, "effects a reset turns on (e.g. the default amp)")),
                       prop("colour", COL), prop("label", label)]),
        obj("ToggleWithOverride", [prop("pattern", s_const("toggle_with_override")), prop("effect", eff),
                                   prop("colour", COL), prop("label", label),
                                   prop("while_held", sw_other, "the switch whose being held changes this one"),
                                   prop("override_channel", s_int(1, 16)), prop("override_cc", s_int(0, 127)),
                                   prop("override_colour", COL), prop("override_label", label)]),
        obj("Modifier", [prop("pattern", s_const("modifier")), prop("colour", COL), prop("label", label)]),
    ]
    if sel_vals or free:
        sv = s_str() if free else s_str(sorted({v for vs in sel_vals.values() for v in vs}))
        sels = s_str(desc="the selector of a cycle, state_machine or looper") if free else s_str(list(sel_vals))
        pats.append(obj("SetValue", [prop("pattern", s_const("set_value")), prop("selector", sels),
                                     prop("value", sv), prop("channel", s_int(1, 16)),
                                     prop("cc", s_int(-1, 127)), prop("cc_value", s_int(0, 127)),
                                     prop("colour", COL), prop("label", label)]))
        gv = (s_str(desc="the chosen option of a choose group, or none") if free
              else s_str(sorted({v for vs in grp_vals.values() for v in vs} | {"none"})))
        pats.append(obj("SceneSwitch", [prop("pattern", s_const("scene_switch")), prop("selector", sels),
                                        prop("scenes", s_arr(obj("SceneDef", [
                                            prop("value", sv), prop("amp", gv),
                                            prop("effects_on", s_arr(eff, 0, 8)),
                                            prop("colour", COL)]), 1, 8))]))
    return pats


def _pedal_patterns(ids):
    eff = s_str(ids["effects"]) if ids["effects"] else s_str()
    return [obj("PedalToggle", [prop("pattern", s_const("pedal_toggle")), prop("effect", eff)]),
            obj("PedalPosition", [prop("pattern", s_const("pedal_position")), prop("channel", s_int(1, 16)),
                                  prop("cc", s_int(0, 127))]),
            obj("PedalToggleAndPosition", [prop("pattern", s_const("pedal_toggle_and_position")),
                                           prop("effect", eff), prop("channel", s_int(1, 16)),
                                           prop("cc", s_int(0, 127))])]


def pattern_schema(ids, kind):
    pats = _switch_patterns(ids) if kind == "switch" else _pedal_patterns(ids)
    return obj("Control", [prop("pattern", {"anyOf": pats, "name": "Pattern"})])


# ---------------------------------------------------------------------------
# expansion to canonical
# ---------------------------------------------------------------------------
def hx(c, dim=False):
    return C.colour_hex("off" if c == "dark" else (c or "grey"), dim)


def cc(ch, n, v):
    return {"op": "send", "midi": {"type": "cc", "channel": ch, "cc": n, "value": v}}


def eq(a, b):
    return {"eq": [a, b]}


def expand(cid, kind, p, design_groups, flags):
    """pattern -> (control dict without id/kind/index, extra bool flags)."""
    t = p.get("pattern")
    on, c = {}, {}
    if t == "toggle_effect":
        e = p.get("effect")
        on["press"] = [{"op": "toggle", "target": f"{e}_on"}, {"op": "effect", "ref": e, "on": {"get": f"{e}_on"}}]
        c["color"] = {"cond": [{"when": {"get": f"{e}_on"}, "then": hx(p.get("colour"))}],
                      "else": hx(p.get("colour"), True)}
        c["_params_of"] = e
    elif t == "momentary_cc":
        on["press"] = [cc(p.get("channel", 1), p.get("cc", 0), p.get("on_value", 127))]
        on["release"] = [cc(p.get("channel", 1), p.get("cc", 0), p.get("off_value", 0))]
        c["color"] = {"cond": [{"when": {"ctl": cid, "prop": "down"}, "then": hx(p.get("colour"))}],
                      "else": hx(p.get("colour"), True)}
    elif t == "send_on_press":
        on["press"] = [cc(p.get("channel", 1), p.get("cc", 0), p.get("value", 127))]
        if p.get("release_value", -1) >= 0:
            on["release"] = [cc(p.get("channel", 1), p.get("cc", 0), p["release_value"])]
        c["color"] = hx(p.get("colour"))
    elif t == "choose":
        g, v = p.get("group"), p.get("value")
        on["press"] = [{"op": "select", "group": g, "value": v}]
        if p.get("program", -1) >= 0:
            on["press"].append({"op": "send", "midi": {"type": "pc", "channel": p.get("channel", 1),
                                                       "program": p["program"]}})
        c["color"] = {"cond": [{"when": eq({"group": g, "prop": "active"}, v), "then": hx(p.get("colour"))}],
                      "else": hx(p.get("colour"), True)}
        c["_params_of"] = p.get("member") if p.get("member") not in (None, "", "none") else None
    elif t == "cycle":
        s = p.get("selector")
        steps = p.get("steps") or []
        on["press"] = [{"op": "cycle", "target": s}]
        own = [st for st in steps if st.get("cc", -1) >= 0]
        if own:  # per-step CC numbers (e.g. a looper with one CC per function)
            for st in steps:
                n = st["cc"] if st.get("cc", -1) >= 0 else p.get("cc", -1)
                if n >= 0:
                    on["press"].append({"op": "if", "cond": eq({"get": s}, st.get("value")),
                                        "then": [cc(p.get("channel", 1), n, st.get("cc_value", 127))]})
        elif p.get("cc", -1) >= 0:
            on["press"].append(cc(p.get("channel", 1), p["cc"],
                                  {"match": {"get": s}, "cases": {st.get("value"): st.get("cc_value", 0) for st in steps}}))
        c["color"] = {"match": {"get": s}, "cases": {st.get("value"): hx(st.get("colour")) for st in steps},
                      "else": "000000"}
        c["label"] = {"match": {"get": s}, "cases": {st.get("value"): st.get("label", "") for st in steps}}
    elif t == "state_machine":
        s = p.get("selector")
        chain = None
        for tr in reversed(p.get("transitions") or []):
            body = [{"op": "set", "target": s, "value": tr.get("to")}]
            if tr.get("cc", -1) >= 0:
                body.append(cc(tr.get("channel", 1), tr["cc"], tr.get("cc_value", 127)))
            node = {"op": "if", "cond": eq({"get": s}, tr.get("from")), "then": body}
            if chain:
                node["else"] = [chain]
            chain = node
        on["press"] = [chain] if chain else []
        if p.get("release_value", -1) >= 0:  # press-then-release devices: re-send the arriving transition's CC
            seen, rel = set(), []
            for tr in p.get("transitions") or []:
                if tr.get("cc", -1) >= 0 and tr.get("to") not in seen:
                    seen.add(tr.get("to"))
                    rel.append({"op": "if", "cond": eq({"get": s}, tr.get("to")),
                                "then": [cc(tr.get("channel", 1), tr["cc"], p["release_value"])]})
            if rel:
                on["release"] = rel
        looks = p.get("looks") or []
        c["color"] = {"match": {"get": s}, "cases": {lk.get("value"): hx(lk.get("colour")) for lk in looks},
                      "else": "000000"}
        c["label"] = {"match": {"get": s}, "cases": {lk.get("value"): lk.get("label", "") for lk in looks}}
    elif t == "looper":
        s, ch = p.get("selector") or "looper", p.get("channel", 1)
        msg = {k: cc(ch, p.get(f"{k}_cc", 0), p.get(f"{k}_value", 127)) for k in ("record", "play", "overdub")}
        after = "overdubbing" if p.get("after_record") == "overdub" else "playing"
        steps = [("empty", "recording", "record"), ("recording", after, "overdub" if after == "overdubbing" else "play"),
                 ("playing", "overdubbing", "overdub"), ("overdubbing", "playing", "play"),
                 ("stopped", "playing", "play")]
        chain = None
        for frm, to, m in reversed(steps):
            node = {"op": "if", "cond": eq({"get": s}, frm),
                    "then": [{"op": "set", "target": s, "value": to}, msg[m]]}
            if chain:
                node["else"] = [chain]
            chain = node
        on["press"] = [chain]
        if p.get("release_value", -1) >= 0:  # re-send the step's CC with the release value
            on["release"] = [{"op": "if", "cond": eq({"get": s}, st),
                              "then": [cc(ch, p.get(f"{k}_cc", 0), p["release_value"])]}
                             for st, k in (("recording", "record"), ("playing", "play"), ("overdubbing", "overdub"))]
        c["color"] = {"match": {"get": s}, "cases": {"recording": hx(p.get("record_colour") or "red"),
                                                    "playing": hx(p.get("play_colour") or "green"),
                                                    "overdubbing": hx(p.get("overdub_colour") or "yellow"),
                                                    "stopped": hx(p.get("stopped_colour") or "dark")},
                      "else": "000000"}
        c["label"] = {"match": {"get": s}, "cases": {"empty": "EMPTY", "recording": "REC", "playing": "PLAY",
                                                    "overdubbing": "DUB", "stopped": "STOP"}}
    elif t == "set_value":
        on["press"] = [{"op": "set", "target": p.get("selector"), "value": p.get("value")}]
        if p.get("cc", -1) >= 0:
            on["press"].append(cc(p.get("channel", 1), p["cc"], p.get("cc_value", 127)))
        c["color"] = hx(p.get("colour"))
    elif t == "scene_switch":
        s, f = p.get("selector"), f"{cid}_on"
        flags.append(f)
        on["press"] = [{"op": "toggle", "target": f},
                       {"op": "if", "cond": {"get": f},
                        "then": [{"op": "apply_scene", "scene": {"get": s}, "touch_amp": True}],
                        "else": [{"op": "clear_scene", "scene": {"get": s}}]}]
        sc = p.get("scenes") or []
        c["color"] = {"cond": [{"when": {"get": f}, "then": {"match": {"get": s}, "cases": {
            x.get("value"): hx(x.get("colour")) for x in sc}, "else": "303030"}}],
            "else": {"match": {"get": s}, "cases": {x.get("value"): hx(x.get("colour"), True) for x in sc},
                     "else": "080808"}}
        c["label"] = {"concat": ["Scene: ", {"get": s}]}
        c["_scenes"] = {x.get("value"): {"effects_on": list(x.get("effects_on") or []),
                                         **({"amp": x["amp"]} if x.get("amp") not in (None, "", "none") else {})}
                        for x in sc}
    elif t == "all_off":
        acts = []
        for e in p.get("effects_off") or []:
            if e != "none":
                acts += [{"op": "set", "target": f"{e}_on", "value": False}, {"op": "effect", "ref": e, "on": False}]
        for e in p.get("effects_on") or []:
            if e != "none":
                acts += [{"op": "set", "target": f"{e}_on", "value": True}, {"op": "effect", "ref": e, "on": True}]
        on["press"] = acts
        c["color"] = hx(p.get("colour"))
    elif t == "toggle_with_override":
        e, w = p.get("effect"), p.get("while_held")
        down = {"ctl": w, "prop": "down"}
        ch, n = p.get("override_channel", 1), p.get("override_cc", 0)
        on["press"] = [{"op": "if", "cond": down, "then": [cc(ch, n, 127)],
                        "else": [{"op": "toggle", "target": f"{e}_on"},
                                 {"op": "effect", "ref": e, "on": {"get": f"{e}_on"}}]}]
        on["release"] = [{"op": "if", "cond": down, "then": [cc(ch, n, 0)]}]
        c["color"] = {"cond": [{"when": down, "then": hx(p.get("override_colour"))},
                               {"when": {"get": f"{e}_on"}, "then": hx(p.get("colour"))}],
                      "else": hx(p.get("colour"), True)}
        c["label"] = {"cond": [{"when": down, "then": p.get("override_label", "")}], "else": p.get("label", "")}
    elif t == "modifier":
        c["color"] = {"cond": [{"when": {"ctl": cid, "prop": "down"}, "then": hx(p.get("colour"))}],
                      "else": hx(p.get("colour"), True)}
    elif t == "pedal_toggle":
        e = p.get("effect")
        on["press"] = [{"op": "toggle", "target": f"{e}_on"}, {"op": "effect", "ref": e, "on": {"get": f"{e}_on"}}]
        c["exp_mode"] = "toggle"
    elif t == "pedal_position":
        on["change"] = [cc(p.get("channel", 1), p.get("cc", 0), {"input": "position"})]
        c["exp_mode"] = "continuous"
    elif t == "pedal_toggle_and_position":
        e = p.get("effect")
        on["press"] = [{"op": "toggle", "target": f"{e}_on"}, {"op": "effect", "ref": e, "on": {"get": f"{e}_on"}}]
        on["change"] = [cc(p.get("channel", 1), p.get("cc", 0), {"input": "position"})]
        c["exp_mode"] = "continuous"
    if "label" not in c and kind == "switch":
        c["label"] = p.get("label", "")
    on = {k: v for k, v in on.items() if v}
    if on:
        c["on"] = on
    return c


def declared(pats):
    """selectors {name: [values]} and groups {name: {value: member}} declared inline."""
    sels, grps = {}, {}
    for p in pats:
        p = (p or {}).get("pattern") or {}
        t = p.get("pattern")
        if t == "cycle" and p.get("selector"):
            vals = sels.setdefault(p["selector"], [])
            for st in p.get("steps") or []:
                if st.get("value") and st["value"] not in vals:
                    vals.append(st["value"])
        elif t == "looper":
            sels[p.get("selector") or "looper"] = list(LOOPER_STATES)
        elif t == "state_machine" and p.get("selector"):
            vals = sels.setdefault(p["selector"], [])
            for tr in p.get("transitions") or []:
                for k in ("from", "to"):
                    if tr.get(k) and tr[k] not in vals:
                        vals.append(tr[k])
        elif t == "choose" and p.get("group") and p.get("value"):
            g = grps.setdefault(p["group"], {})
            g.setdefault(p["value"], p.get("member") or "none")
    return sels, grps


def assemble(layout, design, pats, given):
    bindings = _bindings(layout, given)
    sels, grps = declared(pats)
    states, groups = C.v2_states({
        "selectors": [{"id": k, "values": v} for k, v in sels.items() if len(v) >= 2],
        "groups": [{"id": k, "values": list(v), "members": [{"value": a, "binding": m} for a, m in v.items()]}
                   for k, v in grps.items()]}, bindings)
    gmembers = {g["id"]: g.get("members", {}) for g in groups}
    heads = C.v2_controls(layout)
    flags, scenes, controls = [], {}, []
    for h, p in zip(heads, pats):
        p = (p or {}).get("pattern") or {}
        c = {"id": h["id"], "kind": h["kind"]}
        if h["kind"] != "encoder":
            c["index"] = h["index"]
        body = expand(h["id"], h["kind"], p, gmembers, flags) if h["kind"] != "encoder" else {}
        po = body.pop("_params_of", None)
        scenes.update(body.pop("_scenes", {}) or {})
        if po and layout.get("param_edit") and (bindings.get(po) or {}).get("params"):
            c["params"] = [{k: v for k, v in x.items() if k != "default"} for x in bindings[po]["params"][:3]]
        c.update(body)
        controls.append(c)
    for f in flags:
        states.append({"id": f, "type": "bool", "default": False})
    have = {x["id"] for x in states}
    used = set(re.findall(r'"([A-Za-z0-9_]+)_on"', json.dumps(controls)))
    for b in sorted(used):
        if b in bindings and f"{b}_on" not in have and "bypass" in bindings[b]:
            states.append({"id": f"{b}_on", "type": "bool", "default": False})
            bindings[b]["state"] = f"{b}_on"
    member_of = {b: v for mem in gmembers.values() for v, b in (mem or {}).items() if b not in (None, "none")}
    for sc in scenes.values():
        sc["effects_on"] = [e for e in sc.get("effects_on", []) if e in bindings]
        # An amp-group member is chosen through the scene's amp (the group sends its on/off), never as an
        # effect too: listed both ways it is sent twice, and clearing the scene would switch the amp off.
        amps = [e for e in sc["effects_on"] if e in member_of]
        if amps and not sc.get("amp"):
            sc["amp"] = member_of[amps[0]]
        sc["effects_on"] = [e for e in sc["effects_on"] if e not in member_of]
    tree = {"icapn_dsl": "0.1", "device": {"name": layout.get("device") or "device", "default_channel": 1}}
    if bindings:
        tree["bindings"] = bindings
    if states:
        tree["state"] = states
    if groups:
        tree["groups"] = groups
    if scenes:
        tree["scenes"] = scenes
    if layout.get("param_edit"):
        tree["param_edit"] = {"enabled": True, "enter": "hold", "hold_ms": 2000}
    tree["controls"] = controls
    return tree


# ---------------------------------------------------------------------------
# pipeline
# ---------------------------------------------------------------------------
def _bindings(layout, given):
    return {k: dict(v) for k, v in given.items()} if given is not None else C.v2_bindings(layout, None)


def ids_for(layout, pats_so_far, given):
    bindings = _bindings(layout, given)
    heads = C.v2_controls(layout)
    sels, grps = declared(pats_so_far)
    return {"effects": list(bindings),
            "switches": [h["id"] for h in heads if h["kind"] == "switch"],
            "selector_values": {k: v for k, v in sels.items() if v},
            "group_values": {k: list(v) for k, v in grps.items()}}, heads, bindings


def design_job(case, layout, seed, repair=None):
    bindings = _bindings(layout, case["given_bindings"])
    prompt = (f"User's description:\n{case['prompt']}\n\nBindings:\n{H.bindings_table(bindings)}\n\nSwitches:\n" +
              "\n".join(f"- {h['id']}: {h['does']}" for h in C.v2_controls(layout)))
    if repair:
        prompt += "\n\nA previous design failed validation:\n" + repair + "\nWrite a corrected design."
    return {"id": "design", "instructions": DESIGN_INSTR, "prompt": prompt,
            "schema": design_schema(list(bindings)), **H.job_common(seed)}


def pattern_job(case, layout, pats_so_far, i, seed, repair=None):
    ids, heads, bindings = ids_for(layout, pats_so_far, case["given_bindings"])
    h = heads[i]
    ctx = ["Bindings:\n" + H.bindings_table(bindings)] if bindings else ["Bindings: none (send raw MIDI)"]
    for k, v in ids["selector_values"].items():
        ctx.append(f"Selector {k}: {', '.join(v)}")
    for k, v in ids["group_values"].items():
        ctx.append(f"Radio group {k}: {', '.join(v)}")
    ctx.append("Controls:\n" + "\n".join(f"- {x['id']} ({x['kind']} {x['index']}): {x['does']}" for x in heads))
    prompt = (f"User's description:\n{case['prompt']}\n\n" + "\n".join(ctx) +
              f"\n\nConfigure {h['id']} ({h['kind']} {h['index']}): {h['does']}")
    if repair:
        prompt += "\n\nThe previous choice failed validation:\n" + repair + "\nChoose again."
    return {"id": f"pat_{h['id']}", "instructions": PATTERN_INSTR, "prompt": prompt,
            "schema": pattern_schema(ids, h["kind"]), **H.job_common(seed)}


def run_patterns(case, target, seed, rec):
    """layout, then one pattern call per control in order (each sees what earlier ones declared)."""
    given = case["given_bindings"]
    layout = pats = tree = errs = None
    for rnd in range(H.MAX_REPAIRS + 1):
        ctl_errs, other = {}, []
        for e in errs or []:
            m = re.match(r"^/controls/(\d+)", e["path"])
            (ctl_errs.setdefault(int(m.group(1)), []) if m else other).append(e)
        if rnd == 0:
            [r] = fm_device.run_jobs([layout_job(case, seed)], target)
            rec["calls"] += H.model_calls([r])
            if not r.get("ok"):
                rec["rounds"].append({"round": rnd, "stage": "layout", "error": r.get("error")})
                return tree
            layout = clean_layout(case, json.loads(r["json"]))
            heads = C.v2_controls(layout)
            pats = [None] * len(heads)
            todo, reps = [i for i, h in enumerate(heads) if h["kind"] != "encoder"], {}
        else:
            # control errors -> redo that control; other (group/scene/state) errors -> redo every control
            todo = sorted(i for i in ctl_errs if i < len(pats)) if not other else \
                [i for i, h in enumerate(heads) if h["kind"] != "encoder"]
            msg = {i: H.fmt_errors(ctl_errs.get(i, []) + other) for i in todo}
            reps = {i: json.dumps(pats[i]) + "\nErrors:\n" + msg[i] for i in todo}
        for i in todo:  # sequential: later controls see earlier declarations
            [r] = fm_device.run_jobs([pattern_job(case, layout, [p for j, p in enumerate(pats) if j != i], i,
                                                  seed, reps.get(i))], target)
            rec["calls"] += H.model_calls([r])
            if r.get("ok"):
                pats[i] = json.loads(r["json"])
        tree = assemble(layout, None, pats, given)
        errs = H.validate(tree)
        rec["rounds"].append({"round": rnd, "layout": layout, "patterns": pats, "errors": errs})
        if not errs:
            break
    return tree


def run_case(case, target, seed, tag):
    rec = {"case": case["id"], "target": target, "mode": "patterns", "seed": seed, "calls": [], "rounds": []}
    t = time.time()
    try:
        tree = run_patterns(case, target, seed, rec)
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
    out = H.HERE / "runs" / tag / f"{case['id']}-{target}-patterns-s{seed}.json"
    out.parent.mkdir(parents=True, exist_ok=True)
    out.write_text(json.dumps(rec, indent=1))
    return rec


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--target", default="mac")
    ap.add_argument("--cases", default="E1_solo_boost")
    ap.add_argument("--seeds", default="1")
    ap.add_argument("--tag", default="pat")
    a = ap.parse_args()
    cases = H.load_cases()
    for cid, g in GIVEN.items():
        if cid in cases:
            cases[cid]["given_bindings"] = g
    sel = [c for c in cases if any(c == x or c.startswith(x + "_") for x in a.cases.split(","))]
    for cid in sel:
        for tgt in a.target.split(","):
            for seed in [int(s) for s in a.seeds.split(",")]:
                print(H.summary_line(run_case(cases[cid], tgt, seed, a.tag)), flush=True)


if __name__ == "__main__":
    main()
