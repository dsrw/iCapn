#!/usr/bin/env python3
"""probes.py -- step 1: what can Apple's model do with our shapes?

    python3 probes.py mac|phone      -> runs/probes-<target>.json + a summary
"""
from __future__ import annotations

import json
import pathlib
import sys
import time

import fm_device
import gen_schema as G

HERE = pathlib.Path(__file__).resolve().parent
DSL = HERE.parent

TABLE = {
    "reverb": "bypass ch2 CC40; params mix CC70, decay CC71, tone CC72",
    "tremolo": "bypass ch2 CC41; params rate CC73, depth CC74",
    "tube screamer": "bypass ch2 CC42; params drive CC75, tone CC76, level CC77",
    "big muff": "bypass ch2 CC43; params sustain CC78, tone CC79, volume CC80",
    "flanger": "bypass ch2 CC44; params rate CC81, depth CC82, feedback CC83",
    "delay": "bypass ch2 CC45; params time CC84, mix CC85, feedback CC86",
    "wah": "bypass ch2 CC48; position ch2 CC1",
}
BIND_SCHEMA = G.obj("Bindings", [G.prop("bindings", G.s_arr(G.obj("B", [
    G.prop("effect", G.s_str()), G.prop("channel", G.s_int(1, 16)), G.prop("bypass_cc", G.s_int(0, 127))]), 1, 6))])


def jobs():
    j = []
    # --- A/B: static @Generable (enums with associated values, indirect recursion)
    j.append({"id": "static_action", "static": "action",
              "prompt": "Switch 1, when pressed: toggle the state reverb_on, then switch the effect 'reverb' "
                        "on or off to match the state reverb_on."})
    j.append({"id": "static_expr", "static": "expr",
              "prompt": "Condition: (reverb_on and not delay_on) or boost_on."})
    # --- C: dynamic tagged unions + recursion via refs (Action/Expr defs)
    ids = G.Ids(states=["boost_on"], bool_states=["boost_on"], controls=["sw_b"], bindings=["boost"], closed=True)
    j.append({"id": "dyn_if", "schema": G.obj("Handler", [G.prop("press", G.handler())]),
              "defs": G.expr_defs(ids) + G.action_defs(ids),
              "instructions": "You write the press handler of a MIDI foot switch as a list of actions.",
              "prompt": "When pressed: if switch sw_b is held, send CC30 value 127 on channel 2. Otherwise toggle "
                        "boost_on, then send CC2 on channel 2 with value 127 when boost_on is true and 0 when false."})
    j.append({"id": "dyn_expr", "schema": G.obj("Colour", [G.prop("color", G.ref("Expr"))]),
              "defs": G.expr_defs(G.Ids(states=["sel"], literals=["clear", "blue", "purple", "white"], closed=True))
              + G.action_defs(G.Ids(states=["sel"], closed=True)),
              "instructions": "You write the LED colour of a MIDI foot switch as an expression.",
              "prompt": "The LED shows the selector state sel: clear=off, blue=blue, purple=purple, white=white."})
    # --- D: facts by tool vs facts in the prompt
    j.append({"id": "tool_lookup", "schema": BIND_SCHEMA,
              "tools": [{"name": "lookup_effect", "description": "Look up the MIDI bindings of an effect on the "
                         "user's device. Call once per effect.", "entries": TABLE}],
              "instructions": "You map effects to MIDI. Never guess a CC number: use the lookup_effect tool.",
              "prompt": "Make bindings for reverb, flanger and delay."})
    j.append({"id": "table_in_prompt", "schema": BIND_SCHEMA,
              "instructions": "You map effects to MIDI using only this table:\n"
                              + "\n".join(f"- {k}: {v}" for k, v in TABLE.items()),
              "prompt": "Make bindings for reverb, flanger and delay."})
    # --- E: context accounting
    j.append({"id": "count_canonical_schema", "count_only": True,
              "instructions": (DSL / "schema.json").read_text(), "prompt": "x"})
    j.append({"id": "count_demo_tree", "count_only": True,
              "prompt": json.dumps(json.loads((DSL / "examples/demo-pedal.json").read_text()), separators=(",", ":"))})
    oj = G.oneshot_job()
    j.append({"id": "count_oneshot_schema", "count_only": True, "prompt": "x", **oj})
    fj = G.fill_job(G.Ids(states=["a", "b"], bool_states=["a"], enum_states=["b"], bindings=["fx"],
                          groups=["g"], controls=["sw1"], literals=["x", "y"], closed=True), "switch")
    j.append({"id": "count_fill_schema", "count_only": True, "prompt": "x", **fj})
    j.append({"id": "count_plan_schema", "count_only": True, "prompt": "x", "schema": G.plan_schema()})
    j.append({"id": "overflow", "instructions": "Repeat nothing.",
              "prompt": (DSL / "schema.json").read_text() * 2 + "\nSay ok."})
    # --- F: speed on a long structured output
    j.append({"id": "speed_list", "schema": G.obj("L", [G.prop("items", G.s_arr(G.obj("I", [
        G.prop("name", G.s_str()), G.prop("cc", G.s_int(0, 127))]), 40, 40))]),
              "prompt": "List 40 made-up guitar effect names, each with a distinct CC number."})
    return j


def main():
    target = sys.argv[1] if len(sys.argv) > 1 else "mac"
    t = time.time()
    res = fm_device.run_jobs(jobs(), target)
    out = HERE / "runs" / f"probes-{target}.json"
    out.parent.mkdir(exist_ok=True)
    out.write_text(json.dumps(res, indent=1))
    for r in res:
        s = {k: r.get(k) for k in ("id", "ok", "secs", "tok")}
        print(json.dumps(s))
        if r.get("json"):
            print("   ", r["json"][:600])
        if r.get("text"):
            print("   ", r["text"][:200])
        if r.get("error"):
            print("    ERROR", r["error"][:400])
        if r.get("tool_calls"):
            print("    TOOLS", r["tool_calls"])
    print(f"wall {time.time() - t:.0f}s")


if __name__ == "__main__":
    main()
