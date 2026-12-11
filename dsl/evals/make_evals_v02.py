"""Generate the DSL v0.2 golden trees (dsl/evals/eval-*.json) and their engine
step specs (dsl/engine/evals/*.json) for E3b, E5-E9 and E11-E14.

Run from anywhere: python3 dsl/evals/make_evals_v02.py
The JSON files are the artifacts; this script is how they were written.
"""
import json, os

HERE = os.path.dirname(os.path.abspath(__file__))
ENGINE_EVALS = os.path.join(HERE, "..", "engine", "evals")

# --- small builders ----------------------------------------------------------
def cc(ch, n, v=None):
    m = {"type": "cc", "channel": ch, "cc": n}
    if v is not None: m["value"] = v
    return m
def pc(ch, prog, msb=None, lsb=None):
    m = {"type": "pc", "channel": ch, "program": prog}
    if msb is not None: m["bank"] = {"msb": msb, "lsb": lsb or 0}
    return m
def note(ch, n, v=None):
    m = {"type": "note", "channel": ch, "note": n}
    if v is not None: m["velocity"] = v
    return m
def get(s): return {"get": s}
def ctl(c, prop): return {"ctl": c, "prop": prop}
def eq(a, b): return {"eq": [a, b]}
def send(m): return {"op": "send", "midi": m}
def set_(t, v): return {"op": "set", "target": t, "value": v}
def toggle(t): return {"op": "toggle", "target": t}
def effect(ref, on): return {"op": "effect", "ref": ref, "on": on}
def if_(c, then, els=None):
    a = {"op": "if", "cond": c, "then": then}
    if els is not None: a["else"] = els
    return a
def match(v, cases, els=None):
    a = {"op": "match", "value": v, "cases": cases}
    if els is not None: a["else"] = els
    return a
def cond(arms, els):
    return {"cond": [{"when": w, "then": t} for w, t in arms], "else": els}
def sw(id_, index, on=None, color=None, label=None, **kw):
    c = {"id": id_, "kind": "switch", "index": index}
    if on: c["on"] = on
    if color is not None: c["color"] = color
    if label is not None: c["label"] = label
    c.update(kw)
    return c
def tree(name, prompt, controls, **kw):
    t = {"icapn_dsl": "0.2", "device": {"name": name, "default_channel": 1},
         "_prompt": prompt}
    t.update(kw)
    t["controls"] = controls
    return t

def step(comment, ev=None, midi=None, state=None, led=None):
    s = {"comment": comment}
    if ev: s.update(ev)
    if midi is not None: s["expect_midi"] = midi
    if state: s["check_state"] = state
    if led: s["check_led"] = led
    return s
def press(c): return {"switch": c, "action": "press"}
def release(c): return {"switch": c, "action": "release"}
def hold(c): return {"switch": c, "action": "hold"}
def dtap(c): return {"switch": c, "action": "doubletap"}
def wait(ms): return {"advance_ms": ms}

OUT = []
def emit(slug, t, title, steps):
    OUT.append((slug, t, title, steps))

# --- E3b: the looper again, as one `match` --------------------------------------
loop_press = match(get("loop"), {
    "empty": [set_("loop", "rec"),  send(cc(1, 60, 127))],
    "rec":   [set_("loop", "play"), send(cc(1, 61, 127))],
    "play":  [set_("loop", "over"), send(cc(1, 60, 127))],
    "over":  [set_("loop", "play"), send(cc(1, 61, 127))]})
emit("looper-match", tree(
    "Line6 Helix (demo looper)",
    "E3 again, written with the v0.2 `match` action: exactly one case runs, so a flat case list can't cascade.",
    [sw("sw1", 1, {"press": [loop_press]},
        {"match": get("loop"), "cases": {"empty": "0A0A0A", "rec": "FF0000",
                                          "play": "00FF00", "over": "FFEE00"}}),
     sw("sw2", 2, {"press": [set_("loop", "empty"), send(cc(1, 62, 127))]}, "303030", "Stop/Clear")],
    state=[{"id": "loop", "type": "enum", "values": ["empty", "rec", "play", "over"], "default": "empty"}]),
  "E3b looper as a match: one case per press",
  [step("empty -> rec", press("sw1"), ["cc ch1 cc60 127"], {"loop": "rec"}, {"sw1": {"color": "FF0000"}}),
   step("rec -> play", press("sw1"), ["cc ch1 cc61 127"], {"loop": "play"}),
   step("play -> over", press("sw1"), ["cc ch1 cc60 127"], {"loop": "over"}),
   step("over -> play", press("sw1"), ["cc ch1 cc61 127"], {"loop": "play"}),
   step("clear", press("sw2"), ["cc ch1 cc62 127"], {"loop": "empty"}, {"sw1": {"color": "0A0A0A"}})])

# --- E5: snapshot navigator with readout -----------------------------------------
snap_label = {"concat": ["Snapshot ", {"add": [get("snap"), 1]}]}
direct = [sw(f"snap{k+1}", 3 + k,
             {"press": [send(cc(1, 69, k)), set_("snap", k)]},
             cond([(eq(get("snap"), k), "FFFFFF")], "202020"), f"Snap {k+1}")
          for k in range(4)]
emit("snapshot-nav", tree(
    "Line6 Helix",
    "E5: Two buttons = next/prev snapshot (CC69 8/9). Four buttons jump to snapshots 1-4 (CC69 0-3). The screen shows the current snapshot, updated when we send and when the Helix reports a change.",
    [sw("next", 1, {"press": [send(cc(1, 69, 8)), set_("snap", {"add": [get("snap"), 1]})]},
        "4060FF", snap_label),
     sw("prev", 2, {"press": [send(cc(1, 69, 9)), set_("snap", {"sub": [get("snap"), 1]})]},
        "4060FF", snap_label)] + direct,
    state=[{"id": "snap", "type": "int", "min": 0, "max": 7, "default": 0}],
    on_midi=[{"event": "cc", "channel": 1, "cases": [
        {"match": 69, "as": "v", "do": [if_({"le": [{"input": "value"}, 7]},
                                            [set_("snap", {"input": "value"})])]}]}]),
  "E5 snapshot navigator: next/prev clamp, direct jumps, inbound sync",
  [step("next", press("next"), ["cc ch1 cc69 8"], {"snap": 1}, {"next": {"label": "Snapshot 2"}}),
   step("jump to 4", press("snap4"), ["cc ch1 cc69 3"], {"snap": 3},
        {"snap4": {"color": "FFFFFF"}, "snap1": {"color": "202020"}}),
   step("prev", press("prev"), ["cc ch1 cc69 9"], {"snap": 2}),
   step("Helix reports snapshot 8", {"inbound": {"event": "cc", "channel": 1, "number": 69, "value": 7}},
        [], {"snap": 7}, {"prev": {"label": "Snapshot 8"}}),
   step("next clamps at 8", press("next"), ["cc ch1 cc69 8"], {"snap": 7}),
   step("inbound 8 (= 'next', not a snapshot) is ignored",
        {"inbound": {"event": "cc", "channel": 1, "number": 69, "value": 8}}, [], {"snap": 7}),
   step("jump to 1", press("snap1"), ["cc ch1 cc69 0"], {"snap": 0}),
   step("prev clamps at 1", press("prev"), ["cc ch1 cc69 9"], {"snap": 0}, {"next": {"label": "Snapshot 1"}})])

# --- E6: dual-function footswitch -------------------------------------------------
emit("dual-function", tree(
    "Line6 Helix",
    "E6: One switch: single tap toggles delay; double-tap sends tap tempo; hold enters param-edit for delay time/mix.",
    [sw("dly", 1,
        {"press": [toggle("delay_on"), effect("delay", get("delay_on"))],
         "doubletap": [send(cc(1, 64, 127))]},
        cond([(get("delay_on"), "0040FF")], "000818"), "Delay",
        params=[{"id": "time", "label": "Time", "midi": cc(2, 72), "default": 64},
                {"id": "mix", "label": "Mix", "midi": cc(2, 73), "default": 40}])],
    bindings={"delay": {"state": "delay_on", "bypass": cc(2, 43)}},
    state=[{"id": "delay_on", "type": "bool", "default": False}],
    _gesture_note="The runtime's gesture layer delays `press` on a switch that has a `doubletap` handler until the double-tap window passes, so a double-tap never also toggles. The engine receives recognised gestures."),
  "E6 dual-function: tap toggles, double-tap taps tempo, hold edits params",
  [step("tap: delay on", press("dly"), ["cc ch2 cc43 127"], {"delay_on": True}, {"dly": {"color": "0040FF"}}),
   step("double-tap: tap tempo only", dtap("dly"), ["cc ch1 cc64 127"], {"delay_on": True}),
   step("hold: param edit", hold("dly"), [], None, {"dly": {"blink": True}}),
   step("rotate: time 64 -> 67", {"encoder": "enc", "action": "rotate", "delta": 3}, ["cc ch2 cc72 67"]),
   step("click: next param", {"encoder": "enc", "action": "click"}, []),
   step("rotate: mix 40 -> 38", {"encoder": "enc", "action": "rotate", "delta": -2}, ["cc ch2 cc73 38"]),
   step("press: leave param edit, delay unchanged", press("dly"), [], {"delay_on": True},
        {"dly": {"blink": False}}),
   step("tap: delay off", press("dly"), ["cc ch2 cc43 0"], {"delay_on": False})])

# --- E7: preset + snapshot combo ----------------------------------------------------
presets = ["p1", "p2", "p3", "p4"]
emit("preset-combo", tree(
    "Line6 Helix",
    "E7: Four bank buttons each load a preset via Bank Select + Program Change AND reset to snapshot 1 (CC69 0) in one action.",
    [sw(f"bank{k+1}", k + 1,
        {"press": [send(pc(1, k, msb=0, lsb=1)), send(cc(1, 69, 0)), {"op": "select", "group": "preset", "value": p}]},
        cond([(eq({"group": "preset", "prop": "active"}, p), "FFD000")], "201A00"), f"Preset {k+1}")
     for k, p in enumerate(presets)],
    state=[{"id": "preset_sel", "type": "enum", "values": presets, "default": "p1"}],
    groups=[{"id": "preset", "kind": "radio", "state": "preset_sel"}]),
  "E7 preset combo: bank+PC then snapshot reset, radio LEDs",
  [step("bank 3", press("bank3"), ["pc ch1 prog2 bank0/1", "cc ch1 cc69 0"], {"preset_sel": "p3"},
        {"bank3": {"color": "FFD000"}, "bank1": {"color": "201A00"}}),
   step("bank 1", press("bank1"), ["pc ch1 prog0 bank0/1", "cc ch1 cc69 0"], {"preset_sel": "p1"},
        {"bank1": {"color": "FFD000"}, "bank3": {"color": "201A00"}})])

# --- E8: one action, two devices -----------------------------------------------------
emit("cross-device", tree(
    "Helix + outboard delay",
    "E8: One button toggles reverb on the modeler (ch2 CC) AND sends a bypass CC to an outboard delay on ch3. The LED shows the shared on/off.",
    [sw("both", 1,
        {"press": [toggle("verb_on"), effect("reverb", get("verb_on")),
                   send(cc(3, 20, {"cond": [{"when": get("verb_on"), "then": 127}], "else": 0}))]},
        cond([(get("verb_on"), "FFFFFF")], "202020"), "Verb+Dly")],
    bindings={"reverb": {"state": "verb_on", "bypass": cc(2, 40)}},
    state=[{"id": "verb_on", "type": "bool", "default": False}]),
  "E8 cross-device: one press, two channels",
  [step("on", press("both"), ["cc ch2 cc40 127", "cc ch3 cc20 127"], {"verb_on": True},
        {"both": {"color": "FFFFFF"}}),
   step("off", press("both"), ["cc ch2 cc40 0", "cc ch3 cc20 0"], {"verb_on": False})])

# --- E9: momentary-while-held latch ------------------------------------------------
emit("momentary-while-held", tree(
    "Line6 Helix",
    "E9: A boost that latches normally, but behaves momentary while a MOM button is held down.",
    [sw("mom", 1, None, cond([(ctl("mom", "down"), "FF8000")], "201000"), "MOM"),
     sw("boost", 2,
        {"press": [if_(ctl("mom", "down"), [effect("boost", True)],
                       [toggle("boost_on"), effect("boost", get("boost_on"))])],
         "release": [if_(ctl("mom", "down"), [effect("boost", False)])]},
        cond([(get("boost_on"), "00FF00")], "002000"), "Boost")],
    bindings={"boost": {"state": "boost_on", "bypass": cc(2, 2)}},
    state=[{"id": "boost_on", "type": "bool", "default": False}]),
  "E9 momentary while MOM is held, latching otherwise",
  [step("latch on", press("boost"), ["cc ch2 cc2 127"], {"boost_on": True}),
   step("release: still on", release("boost"), [], {"boost_on": True}),
   step("latch off", press("boost"), ["cc ch2 cc2 0"], {"boost_on": False}),
   step("release", release("boost"), []),
   step("hold MOM down", press("mom"), [], None, {"mom": {"color": "FF8000"}}),
   step("momentary on", press("boost"), ["cc ch2 cc2 127"], {"boost_on": True}),
   step("momentary off", release("boost"), ["cc ch2 cc2 0"], {"boost_on": False}),
   step("MOM up", release("mom"), [], None, {"mom": {"color": "201000"}}),
   step("latching again", press("boost"), ["cc ch2 cc2 127"], {"boost_on": True})])

# --- E11: mute group with hold-to-solo ----------------------------------------------
stems = ["drums", "bass", "keys", "vox"]
def solo_press(k):
    # Mute every other stem; this one plays.
    return [effect(f"stem_{s}", j != k) for j, s in enumerate(stems)]
emit("mute-solo", tree(
    "Backing tracks (Loopy-style note mutes)",
    "E11: Four buttons mute backing-track stems (tap toggles). Holding one solos it (others mute); releasing restores the previous mutes.",
    [sw(f"m_{s}", k + 1,
        {"press": [toggle(f"{s}_muted"), effect(f"stem_{s}", get(f"{s}_muted"))],
         "hold": [{"op": "store", "snapshot": "mutes"},
                  # the hold's press already toggled this stem; solo plays it
                  ] + solo_press(k),
         "release": [if_(ctl(f"m_{s}", "held"), [{"op": "recall", "snapshot": "mutes"},
                                                  toggle(f"{s}_muted"),
                                                  effect(f"stem_{s}", get(f"{s}_muted"))])]},
        cond([(get(f"{s}_muted"), "300000")], "00FF40"), s.capitalize())
     for k, s in enumerate(stems)],
    bindings={f"stem_{s}": {"state": f"{s}_muted", "bypass": note(1, 36 + k)} for k, s in enumerate(stems)},
    state=[{"id": f"{s}_muted", "type": "bool", "default": False} for s in stems],
    snapshots=[{"id": "mutes", "states": [f"{s}_muted" for s in stems]}],
    _note="A hold starts with a press, which toggles the stem; the snapshot is taken after it, so the release recalls that state and toggles it back. Bindings: stem mute = note on (127 muted, 0 playing)."),
  "E11 mute group: tap toggles, hold solos, release restores",
  [step("tap keys: muted", press("m_keys"), ["note ch1 n38 127"], {"keys_muted": True}),
   step("release keys", release("m_keys"), []),
   step("press bass (start of a hold): bass muted", press("m_bass"), ["note ch1 n37 127"], {"bass_muted": True}),
   step("hold bass: solo it",
        hold("m_bass"),
        ["note ch1 n36 127", "note ch1 n37 0", "note ch1 n38 127", "note ch1 n39 127"],
        {"drums_muted": True, "bass_muted": False, "keys_muted": True, "vox_muted": True}),
   step("release bass: previous mutes back",
        release("m_bass"),
        ["note ch1 n36 0", "note ch1 n37 127", "note ch1 n38 127", "note ch1 n39 0", "note ch1 n37 0"],
        {"drums_muted": False, "bass_muted": False, "keys_muted": True, "vox_muted": False})])

# --- E12: encoder mode selector -----------------------------------------------------
modes = ["stomp", "scene", "looper"]
def mode_sw(k):
    return sw(f"sw{k+1}", k + 1,
              {"press": [match(get("mode"), {
                  "stomp": [toggle(f"fx{k+1}_on"), effect(f"fx{k+1}", get(f"fx{k+1}_on"))],
                  "scene": [send(cc(1, 69, k))],
                  "looper": [send(cc(1, 60 + k, 127))]})]},
              {"match": get("mode"), "cases": {
                  "stomp": {"cond": [{"when": get(f"fx{k+1}_on"), "then": "00FF00"}], "else": "002000"},
                  "scene": "4060FF", "looper": "FF4000"}},
              {"match": get("mode"), "cases": {"stomp": f"FX {k+1}", "scene": f"Scene {k+1}",
                                               "looper": ["Rec", "Play", "Stop", "Undo"][k]}})
emit("encoder-modes", tree(
    "Line6 Helix",
    "E12: Rotating the encoder cycles 3 global modes (Stomp / Scene / Looper); the footswitches change meaning per mode, each with its own per-mode LED. (Encoded with 4 switches; 8 repeat the pattern.)",
    [{"id": "enc", "kind": "encoder", "on": {"rotate": [{"op": "cycle", "target": "mode"}]}}]
    + [mode_sw(k) for k in range(4)],
    bindings={f"fx{k+1}": {"state": f"fx{k+1}_on", "bypass": cc(2, 50 + k)} for k in range(4)},
    state=[{"id": "mode", "type": "enum", "values": modes, "default": "stomp"}]
          + [{"id": f"fx{k+1}_on", "type": "bool", "default": False} for k in range(4)]),
  "E12 encoder mode selector drives the grid",
  [step("stomp: sw2 toggles fx2", press("sw2"), ["cc ch2 cc51 127"], {"fx2_on": True},
        {"sw2": {"color": "00FF00", "label": "FX 2"}}),
   step("rotate: scene mode", {"encoder": "enc", "action": "rotate", "delta": 1}, [], {"mode": "scene"},
        {"sw2": {"color": "4060FF", "label": "Scene 2"}}),
   step("scene: sw2 = scene 2", press("sw2"), ["cc ch1 cc69 1"], {"fx2_on": True}),
   step("rotate: looper", {"encoder": "enc", "action": "rotate", "delta": 1}, [], {"mode": "looper"},
        {"sw1": {"label": "Rec"}}),
   step("looper: sw1 = record", press("sw1"), ["cc ch1 cc60 127"]),
   step("rotate: back to stomp, fx2 still on", {"encoder": "enc", "action": "rotate", "delta": 1}, [],
        {"mode": "stomp"}, {"sw2": {"color": "00FF00"}})])

# --- E13: auto-engage wah -------------------------------------------------------
HEEL = 8
emit("auto-wah", tree(
    "Line6 Helix",
    "E13: An expression pedal that auto-engages the wah when pushed past the heel position and auto-disengages after sitting at full heel for 1 second.",
    [{"id": "exp1", "kind": "expression", "index": 1, "exp_mode": "continuous",
      "on": {"change": [
          if_({"gt": [{"input": "position"}, HEEL]},
              [{"op": "cancel", "timer": "wah_idle"},
               if_({"not": get("wah_on")}, [effect("wah", True)]),
               send(cc(2, 1, {"input": "position"}))],
              [if_({"and": [get("wah_on"), {"not": {"timer": "wah_idle", "prop": "running"}}]},
                   [{"op": "after", "timer": "wah_idle", "ms": 1000,
                     "do": [effect("wah", False)]}])])]}}],
    bindings={"wah": {"state": "wah_on", "bypass": cc(2, 48)}},
    state=[{"id": "wah_on", "type": "bool", "default": False}]),
  "E13 auto-wah: on past the heel, off after 1 s at the heel",
  [step("toe down: wah on + position", {"expression": "exp1", "action": "change", "position": 90},
        ["cc ch2 cc48 127", "cc ch2 cc1 90"], {"wah_on": True}),
   step("back to heel: timer starts", {"expression": "exp1", "action": "change", "position": 3}, [], {"wah_on": True}),
   step("still at heel: timer keeps running (not restarted)",
        {"expression": "exp1", "action": "change", "position": 1}, []),
   step("600 ms: still on", wait(600), [], {"wah_on": True}),
   step("rock forward: timer cancelled", {"expression": "exp1", "action": "change", "position": 40},
        ["cc ch2 cc1 40"], {"wah_on": True}),
   step("2 s later: still on", wait(2000), [], {"wah_on": True}),
   step("heel again", {"expression": "exp1", "action": "change", "position": 0}, []),
   step("1 s at heel: wah off", wait(1000), ["cc ch2 cc48 0"], {"wah_on": False})])

# --- E14: hold to store a user scene ----------------------------------------------
stomps = [f"s{k+1}" for k in range(4)]
emit("user-scene", tree(
    "Line6 Helix",
    "E14: Stomp toggles plus a SCENE button: holding SCENE 2 s captures the current stomp states into a user slot; tapping SCENE recalls them. (Encoded with 4 stomps; 8 repeat the pattern.)",
    [sw(s, k + 1, {"press": [toggle(f"{s}_on"), effect(s, get(f"{s}_on"))]},
        cond([(get(f"{s}_on"), "00FF00")], "002000"), f"Stomp {k+1}")
     for k, s in enumerate(stomps)]
    + [sw("scene", 5,
          {"hold": [{"op": "store", "snapshot": "user"}],
           "release": [if_({"not": ctl("scene", "held")}, [{"op": "recall", "snapshot": "user"}])]},
          "FF00FF", "Scene")],
    bindings={s: {"state": f"{s}_on", "bypass": cc(2, 20 + k)} for k, s in enumerate(stomps)},
    state=[{"id": f"{s}_on", "type": "bool", "default": False} for s in stomps],
    snapshots=[{"id": "user", "states": [f"{s}_on" for s in stomps], "persist": True}]),
  "E14 user scene: hold stores, tap recalls",
  [step("tap scene before storing: nothing", press("scene"), []),
   step("release: nothing stored yet", release("scene"), []),
   step("s1 on", press("s1"), ["cc ch2 cc20 127"]),
   step("s3 on", press("s3"), ["cc ch2 cc22 127"]),
   step("hold scene: store", press("scene"), []),
   step("held", hold("scene"), []),
   step("release after hold: no recall", release("scene"), []),
   step("s1 off", press("s1"), ["cc ch2 cc20 0"]),
   step("s2 on", press("s2"), ["cc ch2 cc21 127"]),
   step("tap scene", press("scene"), []),
   step("release: recall s1+s3", release("scene"),
        ["cc ch2 cc20 127", "cc ch2 cc21 0", "cc ch2 cc22 127", "cc ch2 cc23 0"],
        {"s1_on": True, "s2_on": False, "s3_on": True, "s4_on": False},
        {"s2": {"color": "002000"}, "s3": {"color": "00FF00"}})])

for slug, t, title, steps in OUT:
    tp = os.path.join(HERE, f"eval-{slug}.json")
    with open(tp, "w") as f:
        json.dump(t, f, indent=2); f.write("\n")
    with open(os.path.join(ENGINE_EVALS, f"{slug}.json"), "w") as f:
        json.dump({"name": title, "tree": f"../../evals/eval-{slug}.json", "steps": steps}, f, indent=2)
        f.write("\n")
print(f"wrote {len(OUT)} evals")
