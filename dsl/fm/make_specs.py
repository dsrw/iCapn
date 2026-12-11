#!/usr/bin/env python3
"""make_specs.py -- writes the id-agnostic behaviour specs (specs/*.json) for fm_eval.

Controls are addressed by switch number; LEDs are checked by colour family.
Each press is followed by its release (expecting no MIDI unless given), so a
stray release handler is caught.
"""
import json, pathlib
HERE = pathlib.Path(__file__).resolve().parent

def press(n, midi, release=(), **checks):
    s = {"comment": f"press {n}", "switch": n, "action": "press", "expect_midi": list(midi)}
    s.update(checks)
    return [s, {"comment": f"release {n}", "switch": n, "action": "release", "expect_midi": list(release)}]

def step(**kw):
    return [kw]

SPECS = {}

SPECS["E1_solo_boost"] = (
    press(2, ["cc ch2 cc2 127"]) +
    press(2, ["cc ch2 cc2 0"]) +
    step(comment="B (sw1) goes down", switch=1, action="press", expect_midi=[]) +
    step(comment="B held 2 s", switch=1, action="hold", expect_midi=[], led={"2": "orange"}) +
    step(comment="A down while B held: solo lift on", switch=2, action="press", expect_midi=["cc ch2 cc30 127"]) +
    step(comment="A up while B held: solo lift off", switch=2, action="release", expect_midi=["cc ch2 cc30 0"]) +
    step(comment="B released", switch=1, action="release", expect_midi=[]) +
    press(2, ["cc ch2 cc2 127"]))

SPECS["E2_radio_channels"] = (
    press(2, ["pc ch1 prog1"], led={"1": "dark", "2": "lit", "3": "dark"}) +
    press(4, ["cc ch2 cc20 127"], led={"4": "lit"}) +
    press(3, ["pc ch1 prog2"], led={"2": "dark", "3": "lit", "4": "lit"}) +
    press(4, ["cc ch2 cc20 0"], led={"4": "dark"}) +
    press(1, ["pc ch1 prog0"], led={"1": "lit", "3": "dark"}))

SPECS["E3_looper"] = (
    step(comment="initial", led={"1": "dark"}) +
    press(1, ["cc ch1 cc60 127"], led={"1": "red"}) +
    press(1, ["cc ch1 cc61 127"], led={"1": "green"}) +
    press(1, ["cc ch1 cc60 127"], led={"1": "yellow"}) +
    press(1, ["cc ch1 cc61 127"], led={"1": "green"}) +
    press(2, ["cc ch1 cc62 127"], led={"1": "dark"}) +
    press(1, ["cc ch1 cc60 127"], led={"1": "red"}))

SPECS["E4_tap_subdiv"] = (
    press(1, ["cc ch1 cc64 127"]) +
    press(1, ["cc ch1 cc64 127"]) +
    press(2, ["cc ch1 cc31 *"], label_has={"2": ["1/8", "eighth", "8th"]}) +
    press(2, ["cc ch1 cc31 *"], label_has={"2": ["dot", "1/8.", "3/16"]}) +
    press(2, ["cc ch1 cc31 *"], label_has={"2": ["1/4", "quarter", "4th"]}))

SPECS["E10_panic"] = press(1, ["cc ch2 cc40 0", "cc ch2 cc41 0", "cc ch2 cc42 0", "cc ch2 cc50 127", "cc ch2 cc51 0"])

SPECS["E0_demo"] = (
    step(comment="initial", led={"5": "dark", "10": "dark"}) +
    press(5, [], led={"5": "blue"}) +
    press(5, [], led={"5": "purple"}) +
    press(10, ["cc ch2 cc40 0", "cc ch2 cc42 127", "cc ch2 cc45 0", "cc ch2 cc44 127", "cc ch2 cc43 0",
               "cc ch2 cc50 0", "cc ch2 cc51 127"], led={"10": "purple", "4": "yellow", "3": "dark", "6": "green"}) +
    press(10, ["cc ch2 cc42 0", "cc ch2 cc44 0"], led={"4": "yellow", "6": "dark"}) +
    press(3, ["cc ch2 cc50 127", "cc ch2 cc51 0"], led={"3": "orange", "4": "dark"}) +
    press(4, ["cc ch2 cc50 0", "cc ch2 cc51 127"]) +
    press(6, ["cc ch2 cc42 127"], led={"6": "green"}) +
    press(6, ["cc ch2 cc42 0"], led={"6": "dark"}) +
    press(9, ["cc ch2 cc45 127"], led={"9": "blue"}) +
    press(2, ["cc ch2 cc41 127"], led={"2": "yellow"}) +
    step(comment="hold 1 enters param edit", switch=1, action="hold", expect_midi=[], blink={"1": True}) +
    step(comment="rotate +3 edits mix", encoder=True, action="rotate", delta=3, expect_midi=["cc ch2 cc70 67"]) +
    step(comment="click: next param", encoder=True, action="click", expect_midi=[]) +
    step(comment="rotate -5 edits decay", encoder=True, action="rotate", delta=-5, expect_midi=["cc ch2 cc71 59"]) +
    step(comment="press 1 exits edit", switch=1, action="press", expect_midi=[], blink={"1": False}) +
    step(comment="hold 5: no edit", switch=5, action="hold", blink={"5": False}) +
    step(comment="hold 10: no edit", switch=10, action="hold", blink={"10": False}) +
    step(comment="exp1 toggles wah", expression=1, action="press", expect_midi=["cc ch2 cc48 127"]) +
    step(comment="exp2 moves wah", expression=2, action="change", position=100, expect_midi=["cc ch2 cc1 100"]))

for k, steps in SPECS.items():
    (HERE / "specs" / f"{k}.json").write_text(json.dumps({"name": k, "steps": steps}, indent=1))
print("wrote", len(SPECS))
