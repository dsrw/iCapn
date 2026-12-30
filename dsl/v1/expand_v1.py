"""expand_v1.py -- the FM pipeline's pattern fills as a schema v1 document (dsl/SCHEMA-V1.md §9).

The v0.2 expander (dsl/fm/fm_patterns.py on spike/fm-authoring) writes bindings, states and
scenes; this one writes gear, groups and controls that name them. `assemble(layout, pats, given)`
takes what that one takes: the cleaned layout, one fill per control head, and the case's bindings.

While it works, a gear has at most one on/off (`on_off`) and one list (`options`), and the scene
selectors and flags are memories; `parts()` writes the result as the document has it: each
gear's on/off its toggle `on`, its list `option`, and the memories the Pedal's parts.
"""
from __future__ import annotations

import re

LOOPER_STATES = ["empty", "recording", "playing", "overdubbing", "stopped"]

# (The model's fills, outside the repo, spell it "colour": read as written.)
# Color words the model writes -> default palette numbers (models/config.nim default_palette):
# 1..8 red, orange, yellow, green, teal, blue, purple, white. A palette color is a hue at full
# brightness; "dim" is the same color at the rig's off brightness (10% by default).
HUES = {"red": 1, "orange": 2, "amber": 2, "brown": 2, "yellow": 3, "dark_yellow": 3,
        "green": 4, "cyan": 5, "blue": 6, "purple": 7, "pink": 7, "white": 8, "gray": 8, "grey": 8}
OFF_LEVEL = 10


def col(name, dim=False):
    """A color as a light or color expression takes it: a palette number (full), "off", or
    {"color", "level"} (dim)."""
    name = str(name or "gray").lower().replace(" ", "_")
    if name in ("off", "dark", "black", "none"):
        return "off"
    n = HUES.get(name, 8)
    return {"color": n, "level": OFF_LEVEL} if dim else n


def lit(color, **kw):
    """A light lit while something holds: the color, off the same at the rig's brightness."""
    c = col(color)
    return "off" if c == "off" else {**kw, "color": c}


def snake(s):
    return re.sub(r"[^a-z0-9_]+", "_", str(s).lower()).strip("_") or "x"


class Doc:
    def __init__(self, given):
        self.gear, self.groups, self.state = {}, {}, []
        for bid, b in (given or {}).items():
            ch = next(m["channel"] for m in [b.get("bypass"), b.get("position")] +
                      [x.get("midi") for x in b.get("params") or []] if m and "channel" in m)
            g = {"name": bid.replace("_", " ").title(), "channel": ch}
            if b.get("bypass", {}).get("type") == "cc":
                g["on_off"] = {"cc": b["bypass"]["cc"], "on": b.get("on_value", 127), "off": b.get("off_value", 0)}
            knobs = [{"id": p["id"], "name": p.get("label", p["id"]), "cc": p["midi"]["cc"]}
                     for p in b.get("params") or [] if p.get("midi", {}).get("type") == "cc"]
            if b.get("position", {}).get("type") == "cc":
                knobs.append({"id": "position", "name": "Position", "cc": b["position"]["cc"]})
            if knobs:
                g["knobs"] = knobs
            self.gear[bid] = g

    def fresh(self, base):
        base = snake(base)
        i, k = 1, base
        while k in self.gear or k in self.groups:
            i += 1
            k = f"{base}_{i}"
        return k

    # -- raw MIDI becomes actions on a gear per channel ------------------------------
    def channel_gear(self, ch):
        gid = f"midi{ch}"
        self.gear.setdefault(gid, {"name": f"MIDI ch {ch}", "channel": ch})
        return gid

    def action(self, gid, send, release=None):
        """An action on gear `gid` sending `send` (and `release`); the same messages share one."""
        g = self.gear[gid]
        acts = g.setdefault("actions", [])
        for a in acts:
            if a["send"] == send and a.get("release") == release:
                return a["id"]
        m = send[0]
        aid = f"cc{m['cc']}_{m['value']}" if "cc" in m else "send"
        aid = aid if all(a["id"] != aid for a in acts) else f"{aid}_{len(acts) + 1}"
        a = {"id": aid, "name": aid.replace("_", " = ").upper(), "send": send}
        if release:
            a["release"] = release
        acts.append(a)
        return aid

    def msg(self, gid, ch, cc, v):
        m = {"cc": cc, "value": v}
        if ch != self.gear[gid]["channel"]:
            m["channel"] = ch
        return m

    def knob(self, ch, cc):
        """The gear knob on this channel and CC (made on the channel's gear if no gear has it)."""
        for gid, g in self.gear.items():
            if g["channel"] == ch:
                for k in g.get("knobs") or []:
                    if k["cc"] == cc:
                        return gid, k["id"]
        gid = self.channel_gear(ch)
        ks = self.gear[gid].setdefault("knobs", [])
        kid = f"cc{cc}"
        ks.append({"id": kid, "name": f"CC {cc}", "cc": cc})
        return gid, kid

    # -- options -------------------------------------------------------------------
    def options_gear(self, name, ch):
        """The gear a cycle / looper / state machine / choose group's options live on."""
        if name in self.gear and "options" in self.gear[name]:
            return name
        gid = name if name not in self.gear else self.fresh(name + "_choice")
        self.gear[gid] = {"name": name.replace("_", " ").title(), "channel": ch, "options": {"list": []}}
        return gid

    def option(self, gid, oid, **kw):
        lst = self.gear[gid]["options"]["list"]
        for o in lst:
            if o["id"] == oid:
                for k, v in kw.items():
                    o.setdefault(k, v)
                return o
        o = {"id": oid, "name": str(oid).replace("_", " ").title(), **kw}
        lst.append(o)
        return o


def light_when(expr, color):
    return lit(color, when=expr)


def expand(d, sel_gear, choose_gear, cid, kind, p, flags):
    """One control's v1 body (no id/kind/index)."""
    t = p.get("pattern")
    on, c = {}, {}
    if t in ("toggle_effect", "pedal_toggle", "pedal_toggle_and_position"):
        e = p.get("effect")
        on["press"] = [{"op": "toggle", "gear": e}]
        if t == "toggle_effect":
            c["light"] = light_when({"on": e}, p.get("colour"))
            if d.gear.get(e, {}).get("knobs"):
                c["edit_knobs"] = [{"gear": e, "knob": k["id"]} for k in d.gear[e]["knobs"][:3]]
    if t in ("pedal_position", "pedal_toggle_and_position"):
        gid, kid = d.knob(p.get("channel", 1), p.get("cc", 0))
        on["change"] = [{"op": "knob", "gear": gid, "knob": kid, "value": {"input": "position"}}]
    if t in ("momentary_cc", "send_on_press"):
        ch, n = p.get("channel", 1), p.get("cc", 0)
        gid = d.channel_gear(ch)
        if t == "momentary_cc":
            send, rel = [d.msg(gid, ch, n, p.get("on_value", 127))], [d.msg(gid, ch, n, p.get("off_value", 0))]
            c["light"] = lit(p.get("colour"), **{"while": "down"})
        else:
            send = [d.msg(gid, ch, n, p.get("value", 127))]
            rel = [d.msg(gid, ch, n, p["release_value"])] if p.get("release_value", -1) >= 0 else None
            c["light"] = col(p.get("colour"))
        on["press"] = [{"op": "trigger", "gear": gid, "action": d.action(gid, send, rel)}]
    elif t == "choose":
        gid, v = choose_gear[p.get("group")], p.get("value")
        on["press"] = [{"op": "pick", "gear": gid, "option": v}]
        c["light"] = light_when({"eq": [{"option": gid}, v]}, p.get("colour"))
        m = p.get("member")
        if m not in (None, "", "none") and d.gear.get(m, {}).get("knobs"):
            c["edit_knobs"] = [{"gear": m, "knob": k["id"]} for k in d.gear[m]["knobs"][:3]]
    elif t in ("cycle", "set_value") and sel_gear.get(p.get("selector")) is None:
        # a scene switch's selector: a memory, not gear
        sel = p.get("selector")
        if t == "cycle":
            on["press"] = [{"op": "cycle", "target": sel}]
            steps = p.get("steps") or []
            cases = {}
            for st in steps:
                n = st["cc"] if st.get("cc", -1) >= 0 else p.get("cc", -1)
                if n >= 0:
                    ch = p.get("channel", 1)
                    gid = d.channel_gear(ch)
                    cases[st.get("value")] = [{"op": "trigger", "gear": gid,
                                               "action": d.action(gid, [d.msg(gid, ch, n, st.get("cc_value", 127))])}]
            if cases:
                on["press"].append({"op": "match", "value": {"get": sel}, "cases": cases})
            c["color"] = {"match": {"get": sel}, "cases": {st.get("value"): col(st.get("colour")) for st in steps},
                          "else": "off"}
            c["label"] = {"match": {"get": sel}, "cases": {st.get("value"): st.get("label", "") for st in steps}}
        else:
            on["press"] = [{"op": "set", "target": sel, "value": p.get("value")}]
            if p.get("cc", -1) >= 0:
                ch = p.get("channel", 1)
                gid = d.channel_gear(ch)
                on["press"].append({"op": "trigger", "gear": gid,
                                    "action": d.action(gid, [d.msg(gid, ch, p["cc"], p.get("cc_value", 127))])})
            c["light"] = col(p.get("colour"))
    elif t == "cycle":
        gid = sel_gear[p.get("selector")]
        on["press"] = [{"op": "next", "gear": gid}]
        steps = p.get("steps") or []
        c["light"] = {"by": {"option": gid}, "colors": {s.get("value"): col(s.get("colour")) for s in steps},
                      "labels": {s.get("value"): s.get("label", "") for s in steps}}
    elif t in ("state_machine", "looper"):
        gid = sel_gear[p.get("selector") or "looper"]
        rv = p.get("release_value", -1)
        cases = {}
        for frm, to, m in transitions(p):
            body = [{"op": "pick", "gear": gid, "option": to}]
            if m:
                ch, n, v = m
                send = [d.msg(gid, ch, n, v)]
                rel = [d.msg(gid, ch, n, rv)] if rv >= 0 else None
                body.append({"op": "trigger", "gear": gid, "action": d.action(gid, send, rel)})
            cases.setdefault(frm, body)
        on["press"] = [{"op": "match", "value": {"option": gid}, "cases": cases}]
        if t == "looper":
            looks = {"recording": p.get("record_colour") or "red", "playing": p.get("play_colour") or "green",
                     "overdubbing": p.get("overdub_colour") or "yellow", "stopped": p.get("stopped_colour") or "dark"}
            c["light"] = {"by": {"option": gid}, "colors": {k: col(v) for k, v in looks.items()},
                          "labels": {"empty": "EMPTY", "recording": "REC", "playing": "PLAY",
                                     "overdubbing": "DUB", "stopped": "STOP"}}
        else:
            lk = p.get("looks") or []
            c["light"] = {"by": {"option": gid}, "colors": {x.get("value"): col(x.get("colour")) for x in lk},
                          "labels": {x.get("value"): x.get("label", "") for x in lk}}
    elif t == "set_value":
        gid = sel_gear[p.get("selector")]
        pick = {"op": "pick", "gear": gid, "option": p.get("value")}
        on["press"] = [pick]
        o = next((o for o in d.gear[gid]["options"]["list"] if o["id"] == p.get("value")), None)
        if p.get("cc", -1) < 0 or not sends_same(d, gid, o, p):
            pick["send"] = False           # the pedal's memory only; any message is its own
        if p.get("cc", -1) >= 0 and not sends_same(d, gid, o, p):
            ch, n = p.get("channel", 1), p["cc"]
            on["press"].append({"op": "trigger", "gear": gid,
                                "action": d.action(gid, [d.msg(gid, ch, n, p.get("cc_value", 127))])})
        c["light"] = col(p.get("colour"))
    elif t == "scene_switch":
        s, f = p.get("selector"), f"{cid}_on"
        flags.append(f)
        on["press"] = [{"op": "toggle", "target": f},
                       {"op": "if", "cond": {"get": f},
                        "then": [{"op": "match", "value": {"get": s},
                                  "cases": {x.get("value"): [{"op": "apply", "group": scene_group(s, x.get("value"))}]
                                            for x in p.get("scenes") or []}}],
                        "else": [{"op": "match", "value": {"get": s},
                                  "cases": {x.get("value"): [{"op": "clear", "group": scene_group(s, x.get("value"))}]
                                            for x in p.get("scenes") or []}}]}]
        sc = p.get("scenes") or []
        c["color"] = {"cond": [{"when": {"get": f}, "then": {"match": {"get": s}, "cases": {
            x.get("value"): col(x.get("colour")) for x in sc}, "else": 8}}],
            "else": {"match": {"get": s}, "cases": {x.get("value"): col(x.get("colour"), True) for x in sc},
                     "else": "off"}}
        c["label"] = {"concat": ["Scene: ", {"get": s}]}
    elif t == "all_off":
        on["press"] = [{"op": "apply", "group": f"{cid}_reset"}]
        c["light"] = col(p.get("colour"))
    elif t == "toggle_with_override":
        e, w = p.get("effect"), p.get("while_held")
        down = {"ctl": w, "prop": "down"}
        ch, n = p.get("override_channel", 1), p.get("override_cc", 0)
        gid = d.channel_gear(ch)
        aid = d.action(gid, [d.msg(gid, ch, n, 127)], [d.msg(gid, ch, n, 0)])
        on["press"] = [{"op": "if", "cond": down, "then": [{"op": "trigger", "gear": gid, "action": aid}],
                        "else": [{"op": "toggle", "gear": e}]}]
        c["color"] = {"cond": [{"when": down, "then": col(p.get("override_color"))},
                               {"when": {"on": e}, "then": col(p.get("colour"))}],
                      "else": col(p.get("colour"), True)}
        c["label"] = {"cond": [{"when": down, "then": p.get("override_label", "")}], "else": p.get("label", "")}
    elif t == "modifier":
        c["light"] = lit(p.get("colour"), **{"while": "down"})
    if kind == "switch" and "label" not in c and p.get("label"):
        c["label"] = p["label"]
    on = {k: v for k, v in on.items() if v}
    if on:
        c["on"] = on
    return c


def sends_same(d, gid, o, p):
    """Does picking option `o` already send what this set_value sends?"""
    if o is None:
        return False
    g = d.gear[gid]
    want = {"cc": p["cc"], "value": p.get("cc_value", 127)}
    if p.get("channel", 1) != g["channel"]:
        want["channel"] = p.get("channel", 1)
    if want in (o.get("send") or []):
        return True
    how = g["options"].get("send")
    return isinstance(how, dict) and how.get("cc") == p["cc"] and o.get("value") == p.get("cc_value", 127) \
        and p.get("channel", 1) == g["channel"]


def transitions(p):
    """(from, to, (channel, cc, value) | None) for a state machine or looper, in order."""
    if p.get("pattern") == "looper":
        ch = p.get("channel", 1)
        msg = {k: (ch, p.get(f"{k}_cc", 0), p.get(f"{k}_value", 127)) for k in ("record", "play", "overdub")}
        after = "overdubbing" if p.get("after_record") == "overdub" else "playing"
        return [("empty", "recording", msg["record"]),
                ("recording", after, msg["overdub" if after == "overdubbing" else "play"]),
                ("playing", "overdubbing", msg["overdub"]), ("overdubbing", "playing", msg["play"]),
                ("stopped", "playing", msg["play"])]
    out = []
    for tr in p.get("transitions") or []:
        m = (tr.get("channel", 1), tr["cc"], tr.get("cc_value", 127)) if tr.get("cc", -1) >= 0 else None
        out.append((tr.get("from"), tr.get("to"), m))
    return out


def scene_group(sel, value):
    return snake(f"{sel}_{value}")


def heads_of(layout):
    """Control heads, as convert.v2_controls: duplicate numbers keep the first."""
    heads, seen = [], set()
    for s in layout.get("switches") or []:
        n = s.get("number")
        if isinstance(n, int) and n not in seen:
            seen.add(n)
            heads.append({"id": f"sw{n}", "kind": "switch", "index": n})
    seen = set()
    for p in layout.get("pedals") or []:
        n = p.get("number")
        if isinstance(n, int) and n not in seen:
            seen.add(n)
            heads.append({"id": f"exp{n}", "kind": "expression", "index": n})
    if layout.get("param_edit"):   # the encoder edits the held switch's knobs
        heads.append({"id": "enc", "kind": "encoder", "index": 0})
    return heads


def assemble(layout, pats, given):
    d = Doc(given)
    heads = heads_of(layout)
    ps = [((x or {}).get("pattern") or {}) for x in pats]
    # options gear first: every switch naming a selector or choose group sees the whole list
    sel_gear, choose_gear, scene_sels = {}, {}, {}
    for p in ps:
        t = p.get("pattern")
        if t == "choose" and p.get("group"):
            g = p["group"]
            if g not in choose_gear:
                choose_gear[g] = d.options_gear(g, p.get("channel", 1))
            gid = choose_gear[g]
            kw = {}
            if p.get("member") not in (None, "", "none"):
                kw["turns_on"] = p["member"]
            if p.get("program", -1) >= 0:
                m = {"pc": p["program"]}
                if p.get("channel", 1) != d.gear[gid]["channel"]:
                    m["channel"] = p["channel"]
                kw["send"] = [m]
            d.option(gid, p.get("value"), **kw)
        elif t == "scene_switch" and p.get("selector"):
            vals = scene_sels.setdefault(p["selector"], [])
            for x in p.get("scenes") or []:
                if x.get("value") not in vals:
                    vals.append(x.get("value"))
    for p in ps:
        t = p.get("pattern")
        s = p.get("selector") or ("looper" if t == "looper" else None)
        if s in scene_sels:
            sel_gear[s] = None
            for st in p.get("steps") or []:
                if st.get("value") not in scene_sels[s]:
                    scene_sels[s].append(st.get("value"))
            continue
        if t not in ("cycle", "state_machine", "looper") or not s:
            continue
        if s not in sel_gear:
            sel_gear[s] = d.options_gear(s, p.get("channel") or next(
                (tr.get("channel") for tr in p.get("transitions") or [] if tr.get("channel")), 1))
        gid = sel_gear[s]
        if t == "cycle":
            steps = p.get("steps") or []
            own = any(st.get("cc", -1) >= 0 for st in steps)
            ch = p.get("channel", 1)
            for st in steps:
                n = st["cc"] if st.get("cc", -1) >= 0 else p.get("cc", -1)
                if n < 0:
                    d.option(gid, st.get("value"))
                elif own or ch != d.gear[gid]["channel"]:
                    d.option(gid, st.get("value"), send=[d.msg(gid, ch, n, st.get("cc_value", 127))])
                else:
                    d.gear[gid]["options"].setdefault("send", {"cc": n})
                    d.option(gid, st.get("value"), value=st.get("cc_value", 0))
        elif t == "looper":
            for v in LOOPER_STATES:
                d.option(gid, v)
        else:
            for tr in p.get("transitions") or []:
                for k in ("from", "to"):
                    if tr.get(k):
                        d.option(gid, tr[k])
    # set_value on a selector nothing else declared (a stray): options of its own
    for p in ps:
        if p.get("pattern") == "set_value" and p.get("selector") in scene_sels:
            sel_gear[p["selector"]] = None
            if p.get("value") not in scene_sels[p["selector"]]:
                scene_sels[p["selector"]].append(p.get("value"))
        elif p.get("pattern") == "set_value" and p.get("selector"):
            s = p["selector"]
            if s not in sel_gear:
                sel_gear[s] = d.options_gear(s, p.get("channel", 1))
            d.option(sel_gear[s], p.get("value"))
    # an options gear needs two options, as v0.2 needed two values for a selector
    flags, controls = [], []
    for h, p in zip(heads, ps):
        if h["kind"] == "encoder":
            controls.append({"kind": "encoder"})
            continue
        c = {"kind": h["kind"], "index": h["index"]}
        c.update(expand(d, sel_gear, choose_gear, h["id"], h["kind"], p, flags))
        controls.append(c)
        # groups this control applies
        t = p.get("pattern")
        if t == "all_off":
            sets = {}
            for e in p.get("effects_off") or []:
                if e in d.gear and "on_off" in d.gear[e]:
                    sets[e] = {"on": False}
            for e in p.get("effects_on") or []:
                if e in d.gear and "on_off" in d.gear[e]:
                    sets[e] = {"on": True}
            d.groups[f"{h['id']}_reset"] = {"name": "Reset", "sets": sets}
    for p in ps:
        if p.get("pattern") != "scene_switch":
            continue
        s, sc = p.get("selector"), p.get("scenes") or []
        managed = []
        for x in sc:
            for e in x.get("effects_on") or []:
                if e in d.gear and "on_off" in d.gear[e] and e not in managed:
                    managed.append(e)
        member_of = {o.get("turns_on"): gid for gid in choose_gear.values()
                     for o in d.gear[gid]["options"]["list"] if o.get("turns_on")}
        for x in sc:
            on = [e for e in x.get("effects_on") or [] if e in d.gear]
            amp = x.get("amp") if x.get("amp") not in (None, "", "none") else None
            if not amp:
                hit = [e for e in on if e in member_of]
                if hit:
                    amp = next(o["id"] for o in d.gear[member_of[hit[0]]]["options"]["list"]
                               if o.get("turns_on") == hit[0])
            sets = {e: {"on": e in on} for e in managed if e not in member_of}
            if amp:
                for gid in choose_gear.values():
                    if any(o["id"] == amp for o in d.gear[gid]["options"]["list"]):
                        sets[gid] = {"option": amp}
                        break
            d.groups[scene_group(s, x.get("value"))] = {"name": str(x.get("value")).title(), "sets": sets}
    if not layout.get("param_edit"):
        for c in controls:
            c.pop("edit_knobs", None)
    states = [{"id": s, "type": "enum", "values": v, "default": v[0]} for s, v in scene_sels.items()]
    states += [{"id": f, "type": "bool", "default": False} for f in flags]
    doc = {"icapn": 1, "name": layout.get("device") or "Rig", "gear": d.gear}
    if d.groups:
        doc["groups"] = d.groups
    if states:
        doc["state"] = states
    doc["controls"] = controls
    if layout.get("param_edit"):
        doc["edit_knobs"] = {"hold_ms": 2000}
    return parts(doc)


MEMORY = "pedal"   # the Pedal: the memories are its parts
BUILTIN = {"page", "brightness", "battery", "power", "has_battery"}   # its own parts' ids
RESERVED = {"pedal", "doc", "enc", "push", "exp1", "exp2"} | {f"sw{i}" for i in range(1, 11)}


def parts(doc):
    """The document with gear parts (dsl/SCHEMA-V1.md §2): `on_off` -> toggle `on`, `options` ->
    list `option`, memories (`state`) -> the Pedal's parts, every step and read naming its part."""
    decls = doc.pop("state", [])
    kinds = {s["id"]: s["type"] for s in decls}
    # a memory named like one of the Pedal's own parts gets another name
    mids = {sid: (sid + "_memory" if sid in BUILTIN else sid) for sid in kinds}
    # gear ids the pedal's own memories start with get another
    ren = {gid: gid + "_gear" for gid in doc["gear"] if gid in RESERVED}
    def rn(gid):
        return ren.get(gid, gid) if isinstance(gid, str) else gid
    doc["gear"] = {rn(gid): g for gid, g in doc["gear"].items()}
    for g in doc["gear"].values():
        for o in (g.get("options") or {}).get("list", []):
            if "turns_on" in o:
                o["turns_on"] = rn(o["turns_on"])
    for gr in doc.get("groups", {}).values():
        gr["sets"] = {rn(gid): s for gid, s in gr["sets"].items()}
    gear = {}
    for gid, g in doc["gear"].items():
        n = {k: v for k, v in g.items() if k not in ("on_off", "options")}
        if "on_off" in g:
            n["toggles"] = [{"id": "on", **g["on_off"]}]
        if "options" in g:
            li = {"id": "option"}
            if "send" in g["options"]:
                li["send"] = g["options"]["send"]
            li["options"] = [({**o, "turns_on": {"gear": o["turns_on"], "part": "on"}} if "turns_on" in o else o)
                             for o in g["options"]["list"]]
            n["lists"] = [li]
        gear[gid] = n
    if decls:
        mem = {}   # the Pedal: no channel, it sends nothing
        for d in decls:
            if d["type"] == "enum":
                li = {"id": mids[d["id"]], "options": [{"id": v} for v in d["values"]]}
                if d.get("default", d["values"][0]) != d["values"][0]:
                    li["start"] = d["default"]
                mem.setdefault("lists", []).append(li)
            else:
                t = {"id": mids[d["id"]]}
                if d.get("default"):
                    t["start"] = True
                mem.setdefault("toggles", []).append(t)
        gear[MEMORY] = mem
    doc["gear"] = gear

    def up(n):
        if isinstance(n, list):
            return [up(v) for v in n]
        if not isinstance(n, dict):
            return n
        if "op" in n:
            op, target = n["op"], n.get("target")
            if target in kinds:
                if op == "toggle":
                    return {"op": "toggle", "gear": MEMORY, "part": mids[target]}
                if op == "cycle":
                    return {"op": "next", "gear": MEMORY, "part": mids[target]}
                if op == "set" and kinds[target] == "enum":
                    return {"op": "pick", "gear": MEMORY, "part": mids[target], "option": up(n["value"])}
                if op == "set":
                    return {"op": "turn", "gear": MEMORY, "part": mids[target], "on": up(n["value"])}
            out = {}
            for k, v in n.items():
                if (k == "knob" and op == "knob") or (k == "action" and op == "trigger"):
                    out["part"] = v
                    continue
                out[k] = rn(v) if k == "gear" else up(v)
                if k == "gear" and op in ("toggle", "turn"):
                    out["part"] = "on"
                elif k == "gear" and op in ("pick", "next", "prev"):
                    out["part"] = "option"
            return out
        if len(n) == 1 and n.get("get") in kinds:
            sid = n["get"]
            return {("option" if kinds[sid] == "enum" else "on"): MEMORY, "part": mids[sid]}
        if len(n) == 1 and isinstance(n.get("on"), str):
            return {"on": rn(n["on"]), "part": "on"}
        if len(n) == 1 and isinstance(n.get("option"), str):
            return {"option": rn(n["option"]), "part": "option"}
        if "gear" in n and "knob" in n:
            return {("part" if k == "knob" else k): (rn(v) if k == "gear" else v) for k, v in n.items()}
        return {k: up(v) for k, v in n.items()}

    doc["controls"] = up(doc["controls"])
    # a group's settings already read as parts: `on` is the toggle, `option` the list
    return doc
