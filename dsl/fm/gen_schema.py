"""gen_schema.py -- the *generation* schema for Apple's guided generation.

A fully tagged mirror of dsl/schema.json, written in FMKit's descriptor dialect
(see Sources/FMKit/Runner.swift). Differences from the canonical schema, all
undone by convert.py:

- Every expr is a tagged object ({"k":"get",...}); there are no bare literals,
  so no "literal OR object" unions (see SCHEMA-GBNF-NOTES).
- Object-keyed maps (bindings, scenes, match cases, group members) become
  arrays of {id/value, ...} pairs: a schema can't constrain free map keys.
- Colours are a closed list of names (+ a "dim" flag), mapped to hex later.
- Param-edit params are chosen by naming a binding ("edit_params_of"); the
  converter copies that binding's first 3 params onto the switch.
- Ids can be *closed* lists: when the skeleton is known (plan -> fill), every
  state/binding/group/control reference is an enum of the declared ids, so a
  dangling reference can't be generated at all.
"""
from __future__ import annotations

COLOURS = {
    "off": "000000", "white": "FFFFFF", "red": "FF0000", "orange": "FF8000",
    "amber": "FFA000", "yellow": "FFEE33", "dark_yellow": "9A8000",
    "brown": "CC5500", "green": "00FF00", "cyan": "00FFFF", "blue": "0000FF",
    "purple": "800080", "pink": "FF66CC", "grey": "808080",
}


def s_str(values=None, desc=None):
    n = {"type": "string"}
    if values:
        n["enum"] = list(dict.fromkeys(values))
    if desc:
        n["description"] = desc
    return n


def s_const(v):
    return {"type": "string", "enum": [v]}


def s_int(lo=None, hi=None, desc=None):
    n = {"type": "integer"}
    if lo is not None:
        n["min"] = lo
    if hi is not None:
        n["max"] = hi
    if desc:
        n["description"] = desc
    return n


def s_bool(desc=None):
    n = {"type": "boolean"}
    if desc:
        n["description"] = desc
    return n


def s_arr(items, lo=None, hi=None, desc=None):
    n = {"type": "array", "items": items}
    if lo is not None:
        n["min"] = lo
    if hi is not None:
        n["max"] = hi
    if desc:
        n["description"] = desc
    return n


def prop(name, schema, desc=None, optional=False):
    p = {"name": name, "schema": schema}
    if desc:
        p["description"] = desc
    if optional:
        p["optional"] = True
    return p


def obj(name, props, desc=None):
    n = {"type": "object", "name": name, "properties": props}
    if desc:
        n["description"] = desc
    return n


def ref(name):
    return {"ref": name}


class Ids:
    """Known ids. Empty lists mean 'open' (free strings) unless closed=True."""

    def __init__(self, states=(), bool_states=(), enum_states=(), bindings=(),
                 groups=(), controls=(), literals=(), closed=False):
        self.states = list(states)
        self.bool_states = list(bool_states)
        self.enum_states = list(enum_states)
        self.bindings = list(bindings)
        self.groups = list(groups)
        self.controls = list(controls)
        self.literals = list(literals)
        self.closed = closed

    def ref_or_str(self, values, desc=None):
        return s_str(values if values else None, desc)


def expr_defs(ids: Ids, max_items=4):
    """The recursive Expr def. Returns [def]."""
    E = ref("Expr")
    br = []
    br.append(obj("ExBool", [prop("k", s_const("bool")), prop("v", s_bool())]))
    br.append(obj("ExInt", [prop("k", s_const("int")), prop("v", s_int(0, 127))]))
    br.append(obj("ExStr", [prop("k", s_const("str")),
                            prop("v", s_str(ids.literals or None,
                                            "an enum value, scene name or label text"))]))
    br.append(obj("ExColour", [prop("k", s_const("colour")),
                               prop("v", s_str(list(COLOURS))),
                               prop("dim", s_bool("true = dim version, for an 'off' look"))]))
    if ids.states or not ids.closed:
        br.append(obj("ExGet", [prop("k", s_const("get")),
                                prop("state", ids.ref_or_str(ids.states))],
                      "read a named state"))
    if ids.controls or not ids.closed:
        br.append(obj("ExCtl", [prop("k", s_const("ctl")),
                                prop("control", ids.ref_or_str(ids.controls)),
                                prop("prop", s_str(["held", "pressed", "down"]))],
                      "live state of another control"))
    if ids.groups or not ids.closed:
        br.append(obj("ExGroup", [prop("k", s_const("group_active")),
                                  prop("group", ids.ref_or_str(ids.groups))],
                      "the active member value of a radio group"))
    br.append(obj("ExInput", [prop("k", s_const("input")),
                              prop("which", s_str(["position", "value", "rotate"]))],
                  "the triggering event's value"))
    br.append(obj("ExCmp", [prop("k", s_const("cmp")),
                            prop("op", s_str(["eq", "ne", "lt", "le", "gt", "ge"])),
                            prop("a", E), prop("b", E)]))
    br.append(obj("ExAnd", [prop("k", s_const("and")), prop("items", s_arr(E, 2, max_items))]))
    br.append(obj("ExOr", [prop("k", s_const("or")), prop("items", s_arr(E, 2, max_items))]))
    br.append(obj("ExNot", [prop("k", s_const("not")), prop("x", E)]))
    br.append(obj("ExConcat", [prop("k", s_const("concat")), prop("items", s_arr(E, 2, max_items))]))
    br.append(obj("ExCond", [prop("k", s_const("cond")),
                             prop("cases", s_arr(obj("CondCase", [prop("when", E), prop("then", E)]), 1, 6)),
                             prop("else", E)],
                  "first case whose 'when' is true gives the value, else 'else'"))
    br.append(obj("ExMatch", [prop("k", s_const("match")), prop("on", E),
                              prop("cases", s_arr(obj("MatchCase", [
                                  prop("value", s_str(ids.literals or None)), prop("then", E)]), 1, 8)),
                              prop("else", E)],
                  "pick a value by the value of 'on'"))
    return [{"anyOf": br, "name": "Expr"}]


def midi_schema(with_value=True):
    E = ref("Expr")
    cc = [prop("type", s_const("cc")), prop("channel", s_int(1, 16)), prop("cc", s_int(0, 127))]
    if with_value:
        cc.append(prop("value", E, "0-127, or an expr"))
    note = [prop("type", s_const("note")), prop("channel", s_int(1, 16)), prop("note", s_int(0, 127))]
    if with_value:
        note.append(prop("velocity", E))
    return {"anyOf": [
        obj("MidiCC", cc),
        obj("MidiPC", [prop("type", s_const("pc")), prop("channel", s_int(1, 16)),
                       prop("program", s_int(0, 127))]),
        obj("MidiNote", note),
    ], "name": "Midi"}


def action_defs(ids: Ids):
    E, A = ref("Expr"), ref("Action")
    acts = []
    tgt = ids.ref_or_str(ids.states)
    acts.append(obj("ActSet", [prop("op", s_const("set")), prop("target", tgt), prop("value", E)]))
    if ids.bool_states or not ids.closed:
        acts.append(obj("ActToggle", [prop("op", s_const("toggle")),
                                      prop("target", ids.ref_or_str(ids.bool_states))],
                        "flip a bool state"))
    if ids.enum_states or not ids.closed:
        acts.append(obj("ActCycle", [prop("op", s_const("cycle")),
                                     prop("target", ids.ref_or_str(ids.enum_states))],
                        "advance an enum state to its next value (wraps)"))
    if ids.groups or not ids.closed:
        acts.append(obj("ActSelect", [prop("op", s_const("select")),
                                      prop("group", ids.ref_or_str(ids.groups)), prop("value", E)],
                        "make one member of a radio group active"))
    acts.append(obj("ActSend", [prop("op", s_const("send")), prop("midi", ref("Midi"))]))
    if ids.bindings or not ids.closed:
        acts.append(obj("ActEffect", [prop("op", s_const("effect")),
                                      prop("ref", ids.ref_or_str(ids.bindings)), prop("on", E)],
                        "switch a bound effect on/off (sends its bypass CC)"))
    acts.append(obj("ActApplyScene", [prop("op", s_const("apply_scene")), prop("scene", E),
                                      prop("touch_amp", s_bool())],
                    "turn the scene's effects on and other scene effects off"))
    acts.append(obj("ActClearScene", [prop("op", s_const("clear_scene")), prop("scene", E)],
                    "turn the scene's effects off; leaves the amp"))
    acts.append(obj("ActIf", [prop("op", s_const("if")), prop("cond", E),
                              prop("then", s_arr(A, 0, 4)), prop("else", s_arr(A, 0, 4))]))
    return [{"anyOf": acts, "name": "Action"}, midi_schema()]


def handler(desc=None):
    return s_arr(ref("Action"), 0, 5, desc)


def switch_body(ids: Ids, name="SwitchBody"):
    return obj(name, [
        prop("press", handler("actions on press")),
        prop("release", handler("actions on release")),
        prop("hold", handler("actions on a 2 s hold (leave empty for param-edit)")),
        prop("doubletap", handler()),
        prop("edit_params_of", s_str((ids.bindings + ["none"]) if ids.bindings else None,
                                     "binding whose params hold-to-edit adjusts, or none")),
        prop("color", ref("Expr"), "LED colour expr"),
        prop("label", ref("Expr"), "display label expr"),
    ])


def encoder_body(name="EncoderBody"):
    return obj(name, [prop("rotate", handler()), prop("click", handler()), prop("hold", handler())])


def expression_body(name="ExpressionBody"):
    return obj(name, [
        prop("exp_mode", s_str(["continuous", "toggle", "momentary"])),
        prop("change", handler("on position change; read the position with input")),
        prop("press", handler("toggle/momentary: crossing the threshold")),
        prop("release", handler()),
    ])


# ---- skeleton (plan) -------------------------------------------------------

def binding_schema():
    return obj("Binding", [
        prop("id", s_str(desc="snake_case effect id, e.g. reverb, amp_clean")),
        prop("channel", s_int(1, 16)),
        prop("bypass_cc", s_int(-1, 127, "CC that switches it on/off, or -1")),
        prop("select_pc", s_int(-1, 127, "program change that selects it, or -1")),
        prop("position_cc", s_int(-1, 127, "CC carrying an expression position, or -1")),
        prop("state", s_str(desc="bool state that mirrors this effect's on/off, or empty")),
    ])


def state_schema():
    return obj("StateDecl", [
        prop("id", s_str(desc="snake_case")),
        prop("type", s_str(["bool", "int", "enum"])),
        prop("values", s_arr(s_str(), 0, 8, "enum values (enum only)")),
        prop("default", s_str(desc="initial value: true/false, a number, or an enum value")),
    ])


def group_schema():
    return obj("Group", [
        prop("id", s_str()),
        prop("state", s_str(desc="the enum state this radio group sets")),
        prop("members", s_arr(obj("Member", [prop("value", s_str()), prop("binding", s_str())]), 0, 8,
                              "enum value -> binding switched on when selected (optional)")),
    ], "exactly-one-of radio group")


def scene_schema():
    return obj("Scene", [
        prop("id", s_str()),
        prop("amp", s_str(desc="group value applied with the scene, or empty")),
        prop("effects_on", s_arr(s_str(), 0, 8, "binding ids turned on")),
    ])


def control_head():
    return obj("ControlHead", [
        prop("id", s_str(desc="e.g. sw1, enc, exp1")),
        prop("kind", s_str(["switch", "encoder", "expression"])),
        prop("index", s_int(0, 16, "switch/pedal number (0 for the encoder)")),
        prop("intent", s_str(desc="one line: what it does")),
    ])


def plan_schema(max_controls=14):
    return obj("Plan", [
        prop("device", s_str(desc="device name")),
        prop("default_channel", s_int(1, 16)),
        prop("bindings", s_arr(binding_schema(), 0, 12)),
        prop("state", s_arr(state_schema(), 0, 12)),
        prop("groups", s_arr(group_schema(), 0, 3)),
        prop("scenes", s_arr(scene_schema(), 0, 6)),
        prop("param_edit", s_bool("hold a switch to edit params")),
        prop("controls", s_arr(control_head(), 1, max_controls)),
    ])


# ---- one shot: the whole tree in one call ----------------------------------

def oneshot_job(max_controls=6):
    """Whole tree, open ids. Controls carry all three body kinds' handlers."""
    ids = Ids()
    ctl = obj("Control", [
        prop("id", s_str()), prop("kind", s_str(["switch", "encoder", "expression"])),
        prop("index", s_int(0, 16)),
        prop("body", {"anyOf": [switch_body(ids), encoder_body(), expression_body()], "name": "Body"}),
    ])
    root = obj("Tree", [
        prop("device", s_str()), prop("default_channel", s_int(1, 16)),
        prop("bindings", s_arr(binding_schema(), 0, 10)),
        prop("state", s_arr(state_schema(), 0, 10)),
        prop("groups", s_arr(group_schema(), 0, 3)),
        prop("scenes", s_arr(scene_schema(), 0, 6)),
        prop("param_edit", s_bool()),
        prop("controls", s_arr(ctl, 1, max_controls)),
    ])
    return {"schema": root, "defs": expr_defs(ids) + action_defs(ids)}


def fill_job(ids: Ids, kind: str):
    body = {"switch": switch_body, "encoder": lambda i: encoder_body(),
            "expression": lambda i: expression_body()}[kind](ids)
    return {"schema": body, "defs": expr_defs(ids) + action_defs(ids)}
