#!/usr/bin/env python3
"""
tests.py -- self-contained checks for the iCap'n authoring spike. No network.
Run:  ./.venv/bin/python tests.py
"""
import json
import pathlib

import gbnf
import generator as G
import repair as R
import validate as V

HERE = pathlib.Path(__file__).resolve().parent
DSL = HERE.parent
GOLDENS = [
    DSL / "engine/trees/demo-pedal.json",
    DSL / "evals/eval-solo-boost.json",
    DSL / "evals/eval-radio-channels.json",
    DSL / "evals/eval-looper.json",
    HERE / "evals_added/eval-tap-subdiv.json",
    HERE / "evals_added/eval-panic.json",
]

passed = failed = 0


def check(name, cond):
    global passed, failed
    if cond:
        passed += 1
        print(f"  PASS  {name}")
    else:
        failed += 1
        print(f"  FAIL  {name}")


def main():
    schema = V.load_schema()
    pschema = gbnf.load_schema(HERE / "schema.patched.json")
    grammar = gbnf.Grammar.from_text((HERE / "schema.patched.gbnf").read_text())

    print("[1] goldens validate clean")
    for p in GOLDENS:
        tree = json.loads(p.read_text())
        res = V.validate(tree, schema)
        check(f"validate {p.name}", res["ok"])

    print("[2] goldens round-trip through generated grammar")
    for p in GOLDENS:
        tree = json.loads(p.read_text())
        ok, _ = gbnf.accepts_tree(grammar, tree, pschema)
        check(f"round-trip {p.name}", ok)

    print("[3] grammar rejects malformed JSON (discriminates)")
    rej = [
        ("midi", '{"type":"cc","channel":2}'),            # missing cc
        ("action", '{"op":"frobnicate","target":"x"}'),   # bad const
        ("midi", '{"type":"cc","cc":40,"channel":99}'),   # out of range
        ("device", '{"name":"x","bogus":1}'),             # extra key
    ]
    for rule, s in rej:
        check(f"reject [{rule}] {s[:28]}", not grammar.accepts(s, rule))

    print("[4] validator fires on broken trees")
    base = json.loads((DSL / "evals/eval-radio-channels.json").read_text())

    def mut(fn):
        t = json.loads(json.dumps(base))
        fn(t)
        return V.validate(t, schema)

    check("effect_ref_missing",
          "effect_ref_missing" in [e["code"] for e in mut(
              lambda t: t["controls"][3]["on"]["press"].__setitem__(
                  1, {"op": "effect", "ref": "ghost", "on": {"get": "boost_on"}}))["errors"]])
    check("state_ref_missing",
          "state_ref_missing" in [e["code"] for e in mut(
              lambda t: t["controls"][0].__setitem__("color", {"get": "ghost"}))["errors"]])
    check("select_value_invalid",
          "select_value_invalid" in [e["code"] for e in mut(
              lambda t: t["controls"][0]["on"]["press"][0].__setitem__("value", "purple"))["errors"]])
    check("duplicate_index",
          "duplicate_index" in [e["code"] for e in mut(
              lambda t: t["controls"][1].__setitem__("index", 1))["errors"]])

    print("[5] repair loop recovers a broken tree (ScriptedGenerator)")
    broken = json.loads(json.dumps(base))
    broken.pop("bindings")
    broken["state"] = [s for s in broken["state"] if s["id"] != "boost_on"]
    gen = G.ScriptedGenerator({"d": [broken, base]})
    res = R.run_with_repair(gen, R.build_system_prompt(schema), "prompt",
                            schema, max_retries=2, prompt_id="d")
    check("first attempt invalid", not res["history"][0]["valid"])
    check("valid after repair", res["valid_after_repair"])
    check("took 2 attempts", res["attempts"] == 2)

    print("[6] Claude STAND-IN code path (mocked client, no network)")

    class FakeBlock:
        type = "tool_use"
        name = "emit_config"

        def __init__(self, inp):
            self.input = inp

    class FakeResp:
        def __init__(self, inp):
            self.content = [FakeBlock(inp)]

    class FakeMessages:
        def __init__(self, inp):
            self._inp = inp

        def create(self, **kw):
            assert kw["tool_choice"]["type"] == "auto"  # never forced (400 on current models)
            assert kw["system"] and kw["messages"]
            return FakeResp(self._inp)

    class FakeClient:
        def __init__(self, inp):
            self.messages = FakeMessages(inp)

    standin = G.ClaudeStandIn.__new__(G.ClaudeStandIn)  # bypass __init__/key
    standin.schema = schema
    standin.model = "mock"
    standin.tool = {"name": "emit_config", "input_schema": G._as_tool_schema(schema)}
    standin.client = FakeClient(base)
    out = standin.complete("sys", [{"role": "user", "content": "hi"}], prompt_id="x")
    tree, perr = R.extract_json(out)
    check("standin returns parseable tool JSON", perr is None)
    check("standin JSON validates", V.validate(tree, schema)["ok"])
    check("tool input_schema is JSON-serializable", bool(json.dumps(standin.tool)))

    print(f"\n{passed} passed, {failed} failed")
    return 1 if failed else 0


if __name__ == "__main__":
    import sys
    sys.exit(main())
