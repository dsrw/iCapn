## The editor's document model (web/editor/app/model.nim) on v1 documents:
## edits keep the document sound, unfinished steps stay out of the pedal,
## and every example still uploads. Native:
##   nim c -r --hints:off tests/test_editor_model.nim

import std/[json, os, unittest, tables, strutils, sequtils]
import ../web/editor/app/[model, check]
from ../src/icaptain/rules/document import palette_for, merge, source_json
from ../src/icaptain/config_io import load_config_blob, controls_to_json, system_to_json
from ../src/icaptain/models/config import default_config
from ../src/icaptain/rig import rig_fingerprint
from ../src/icaptain/rules/program import Program, init, count, str, state_id, H_STATES, CK_SWITCH, EV_PRESS
from ../src/icaptain/rules/runtime import Runtime, init, value, keep, restore, switch_event, control_at

const Root = current_source_path.parent_dir.parent_dir

proc example(name: string): JsonNode = parse_file(Root / "dsl/examples" / name & ".json")

template uploads(d: JsonNode) =
  let up = pedal_upload(d)
  check up.error == ""
  if up.error != "": echo "  ", up.error

proc sw(i: int): Slot = Slot(kind: "switch", index: i)

suite "examples":
  test "every example uploads, and has no problems":
    for f in walk_files(Root / "dsl/examples/*.json"):
      let d = parse_file(f)
      uploads(d)
      check problems(d).len == 0

  test "the band rig's pages: a switch per page, one on every page":
    let d = example("band-rig")
    check d.paged and d.page_ids == @["main", "fx", "keys"]
    check d.control(sw(1), "main")["label"].get_str == "DRV"
    check d.control(sw(1), "fx")["label"].get_str == "DLY"
    check d.control(sw(4), "keys") == nil
    check d.shared(sw(10)) and not d.shared(sw(1))
    check d.control(sw(10), "fx")["label"].get_str == "PAGE"

suite "gear":
  test "templates fill in new gear and name it":
    var d = new_doc()
    let id = d.add_gear()
    check d.gear(id)["name"].get_str == "Gear" and d.gear(id).does_nothing
    d.apply_template(id, "effect")
    let g = d.gear(id)
    check g["name"].get_str == "Effect" and g.has_onoff and g.knobs.len == 1
    check g["on_off"]["cc"].get_int != g.knobs[0]["cc"].get_int
    let id2 = d.add_gear()
    d.apply_template(id2, "looper")
    check d.gear(id2)["name"].get_str == "Looper"
    check d.gear(id2).actions[0].action_held and not d.gear(id2).actions[1].action_held
    var ccs: seq[int]
    for a in d.gear(id2).actions: ccs.add a.action_number
    check ccs.len == 4 and g["on_off"]["cc"].get_int notin ccs

  test "an action's message: CC, PC or note, held or not":
    var a = %*{"id": "x", "name": "X", "send": [{"cc": 64, "value": 127}]}
    a.set_action_message("note", 60, 100, true)
    check a["send"] == %*[{"note": 60, "velocity": 100}] and a["release"] == %*[{"note_off": 60}]
    check a.action_kind == "note" and a.action_number == 60 and a.action_held
    a.set_action_message("pc", 5, 0, true)
    check a["send"] == %*[{"pc": 5}] and a{"release"} == nil

  test "deleting gear unhooks steps, groups, pedals and lights":
    var d = example("band-rig")
    d.delete_gear("delay")
    let one = d.control(sw(1), "fx")
    check one["on"]["press"][0] == %*{"op": "toggle"}            # waiting for new gear
    check one["light"] == %*{"while": "down", "colour": 6}
    check d.group("bridge")["sets"]{"delay"} == nil
    check d.control(Slot(kind: "encoder"))["on"]["press"][0]{"gear"} == nil
    check d.control(Slot(kind: "encoder")){"knob"} == nil
    var at: seq[string]
    for p in problems(d):
      if "no gear" in p.text: at.add p.what
    check at == @["switch 4@main", "switch 1@fx", "switch 2@fx", "switch 3@fx", "switch 6@fx", "encoder"]
    uploads(d)                                                  # unfinished steps stay out

  test "gear that stops turning on and off loses the steps that need it":
    var d = example("band-rig")
    d.remove_capability("drive", w_onoff)
    d.prune
    check d.control(sw(1), "main")["on"]["press"][0]{"gear"} == nil
    check d.group("solo")["sets"]["drive"]{"on"} == nil
    uploads(d)

suite "switches":
  test "a step picks gear, and the light follows the first step":
    var d = new_doc()
    let g = d.add_gear("Drive")
    d.apply_template(g, "effect")
    let c = d.ensure_control(sw(1))
    c.steps.add new_step("toggle")
    d.auto_light(c)
    check problems(d).len == 1
    d.set_step_target(c.steps[0], g)
    d.auto_light(c)
    check c["light"] == %*{"when": {"on": g}, "colour": DefaultLit}
    d.recolour(c, Look(colour: 1, level: 100, unlit: UL_RIG))
    check c["light"] == %*{"when": {"on": g}, "colour": 1} and d.lit_text(c) == "while Drive is on"
    d.recolour(c, Look(colour: 1, level: 70, unlit: UL_OFF))
    check c["light"] == %*{"when": {"on": g}, "colour": 1, "level": 70, "unlit": "off"}
    d.recolour(c, Look(colour: 1, level: 100, unlit: UL_OTHER, unlit_colour: 6, unlit_level: -1))
    check c["light"] == %*{"when": {"on": g}, "colour": 1, "unlit": {"colour": 6}}
    check d.unlit_shade(light_colours(c)) == (6, 10)
    d.recolour(c, Look(colour: 1, level: 100, unlit: UL_LEVEL, unlit_level: 30))
    check c["light"] == %*{"when": {"on": g}, "colour": 1, "unlit": {"level": 30}}
    check light_colours(c) == look_of(c["light"]) and light_colours(c).unlit == UL_LEVEL
    check d.follows(c)
    check problems(d).len == 0
    uploads(d)
    c.steps.elems[0] = new_step("set", c.steps[0])              # same gear, now a knob
    d.set_step_target(c.steps[0], g)
    d.auto_light(c)
    check c["light"]["when"] == %*{"eq": [{"knob": g, "id": "level"}, 64]}
    uploads(d)

  test "unfinished steps are left out of what the pedal gets":
    var d = example("snapshot-groups")
    let c = d.control(sw(4))
    c.steps.add new_step("apply")
    let p = playable(d)
    check p.control(sw(4))["on"]["press"].len == 1
    uploads(d)

  test "hold to edit: the first three knobs of the first gear, unless set":
    let d = example("band-rig")
    let c = d.control(sw(4), "main")                            # Delay: mix, time
    check d.edit_knobs(c) == %*[{"gear": "delay", "knob": "mix"}, {"gear": "delay", "knob": "time"}]
    check d.edit_knobs(d.control(sw(6), "main")).len == 0       # a group: no gear of its own
    let p = playable(d)
    check p.control(sw(4), "main")["edit_knobs"].len == 2 and p["edit_knobs"]["hold_ms"].get_int == 2000
    c["edit_knobs"] = %*[]
    check playable(d).control(sw(4), "main"){"edit_knobs"} == nil

  test "a light of its own is kept until the steps or colours change":
    var d = example("band-rig")
    let c = d.control(sw(2), "fx")                              # by the delay's option
    let before = c["light"].copy
    check not d.follows(c)
    d.prune
    check c["light"] == before
    d.recolour(c, Look(colour: 1, level: 100))
    check c["light"] == %*{"while": "down", "colour": 1}   # next: lit while pressed
    let six = d.control(sw(6), "fx")                            # Mix half: follows its knob
    check d.follows(six)
    d.gear("delay")["knobs"][0]["id"] = %"wet"                  # the knob it read is gone
    d.prune
    check six["on"]["press"][0]["knob"].get_str == "wet"
    check six["light"]["when"] == %*{"eq": [{"knob": "delay", "id": "wet"}, 64]}

suite "groups":
  test "gear joins a group as it starts, and the group matches what was sent":
    var d = example("band-rig")
    let gid = d.add_group()
    d.toggle_member(gid, "reverb")
    d.toggle_member(gid, "amp")
    check d.group(gid)["sets"]["reverb"] == %*{"on": true}       # reverb starts on
    check d.group(gid)["sets"]["amp"] == %*{"option": "clean"}
    var on = {"reverb": true}.to_table
    var opt = {"amp": "clean"}.to_table
    var kn: Table[string, int]
    check d.matches(gid, on, opt, kn)
    opt["amp"] = "lead"
    check not d.matches(gid, on, opt, kn)
    d.toggle_member(gid, "amp")
    check d.group(gid)["sets"]{"amp"} == nil

  test "deleting a group unhooks the steps that apply or cycle it":
    var d = example("band-rig")
    d.delete_group("bridge")
    check d.control(sw(7), "main")["on"]["press"][0] == %*{"op": "apply"}
    check d.control(sw(9), "main")["on"]["press"][0]["groups"] == %*["verse", "solo"]
    uploads(d)

suite "pages":
  test "a second page: the switches become the first page's":
    var d = example("snapshot-groups")
    let p = d.add_page()
    check d.page_ids == @["main", p] and d.pages[1]["name"].get_str == "Page 2"
    check d.control(sw(1), "main")["page"].get_str == "main"
    check d.control(sw(1), p) == nil
    check problems(d).len == 2                                  # stuck on both pages
    let c = d.ensure_control(sw(10), "main")
    c.steps.add new_step("page")
    d.set_shared(sw(10), "main", true)
    check d.shared(sw(10)) and problems(d).len == 0
    uploads(d)

  test "sharing keeps each page's own switch, and gives it back":
    var d = example("band-rig")
    d.set_shared(sw(1), "fx", true)
    check d.control(sw(1), "main")["label"].get_str == "DLY"   # fx's, on every page
    check d["editor"]["kept"].len == 2                          # main's and keys' own
    uploads(d)
    check playable(d){"editor"} == nil
    d.set_shared(sw(1), "fx", false)
    check d.control(sw(1), "main")["label"].get_str == "DRV"
    check d.control(sw(1), "fx")["label"].get_str == "DLY"
    check d{"editor"} == nil

  test "deleting pages: steps to it go to the next; down to one, it's the only page":
    var d = example("band-rig")
    d.control(sw(3), "main").steps.add %*{"op": "page", "to": "keys"}
    d.delete_page("keys")
    check d.page_ids == @["main", "fx"]
    check d.control(sw(3), "main")["on"]["press"][1]["to"].get_str == "next"
    d.delete_page("fx")
    check not d.paged and d.page_ids == @["main"]               # its name stays
    check d.control(sw(1))["label"].get_str == "DRV" and d.control(sw(1)){"page"} == nil
    check d.control(sw(10))["label"].get_str == "PAGE"
    uploads(d)

  test "moving pages":
    var d = example("band-rig")
    d.move_page("keys", -1)
    check d.page_ids == @["main", "keys", "fx"]
    d.move_page("main", -1)
    check d.page_ids == @["main", "keys", "fx"]

  test "one page shows as Main until it's renamed, and stays first":
    var d = example("snapshot-groups")
    check d.page_ids == @["main"] and d.pages[0]["name"].get_str == "Main" and d{"pages"} == nil
    d.ensure_pages[0]["name"] = %"Songs"
    uploads(d)
    let id = d.add_page()
    check d.page_ids == @["main", id] and d.pages[0]["name"].get_str == "Songs"
    check d.control(sw(1), "main") != nil and d.control(sw(1), id) == nil

suite "toggle and momentary":
  test "momentary undoes its steps when let go, and the pedal can run it itself":
    var d = example("snapshot-groups")
    d["gear"]["boost"] = %*{"name": "Boost", "channel": 1, "on_off": {"cc": 60, "on": 127, "off": 0}}
    let c = d.ensure_control(sw(5))
    c.steps.add %*{"op": "turn", "gear": "boost", "on": true}
    c.set_momentary(true)
    check c["on"]["release"] == %*[{"op": "turn", "gear": "boost", "on": false}]
    c.steps.add %*{"op": "toggle", "gear": "delay"}
    c.sync_release
    check c["on"]["release"] == %*[{"op": "toggle", "gear": "delay"}, {"op": "turn", "gear": "boost", "on": false}]
    check c.release_follows
    uploads(d)
    c["on"]["press"].elems.set_len(1)
    c.sync_release
    let up = pedal_upload(d)
    check up.error == "" and "switch 5" notin up.advanced.join(" ")
    c.set_momentary(false)
    check not c.momentary and c["on"]{"release"} == nil

  test "momentary leaves out steps it can't undo, and has no hold to edit":
    var d = example("band-rig")
    let c = d.control(sw(1), "main")          # Drive, with knobs to edit
    check d.edit_knobs(c).len > 0
    c.steps.add %*{"op": "pick", "gear": "amp", "option": "lead"}
    c.set_momentary(true)
    check problems(d).any_it("let go" in it.text)
    let p = playable(d)
    let pc = p.control(sw(1), "main")
    check pc["on"]["press"].len == 1 and pc{"edit_knobs"} == nil
    uploads(d)

  test "an expression jack: several knobs, or a momentary switch":
    var d = example("band-rig")
    let e = d.control(Slot(kind: "expression", index: 1))
    e.steps("change").add %*{"op": "knob", "gear": "delay", "knob": "mix", "value": {"input": "position"}}
    check e["on"]["change"].len == 2
    uploads(d)
    e.drop "on"
    e.steps.add %*{"op": "turn", "gear": "boost", "on": true}
    e.set_momentary(true)
    uploads(d)

suite "labels":
  test "a switch has a label, not a name; one longer than the board shows is a problem":
    var d = example("band-rig")
    check label_chars() == 4                                  # the STD10's
    check problems(d, label_chars()).len == 0
    d.control(sw(1), "main")["label"] = %"DRIVE"
    check problems(d, label_chars()).any_it("longer" in it.text)
    check d{"controls"}.get_elems.all_it(it{"name"} == nil)

suite "conditions":
  proc sw(d: JsonNode, i: int): JsonNode =
    for c in d["controls"]:
      if c{"kind"}.get_str == "switch" and c{"index"}.get_int == i: return c

  test "If and Depending steps upload, and run in the program":
    let d = example("loop-modes")
    check d.problems.len == 0
    let u = pedal_upload(d)
    check u.error == ""
    check "switch 10" in u.advanced
    check d.controls_using("gear", "mode").len == 2      # switch 5 picks, switch 10 checks
    check d.controls_using("group", "orange_on").len == 1

  test "unfinished steps are left out, in branches too":
    var d = example("loop-modes")
    let p = d.sw(10)["on"]["press"]
    p[0]["cases"]["orange"][0]["then"].add %*{"op": "toggle"}            # no gear yet
    p.add %*{"op": "if", "cond": {"on": ""}, "then": [{"op": "toggle", "gear": "delay"}]}
    p.add %*{"op": "match", "value": {"option": ""}, "cases": {}}
    p[0]["cases"]["gone"] = %*[{"op": "toggle", "gear": "delay"}]         # an option that's gone
    let pl = playable(d).sw(10)["on"]["press"]
    check pl.len == 1
    check pl[0]["cases"]{"gone"} == nil
    check pl[0]["cases"]["orange"][0]["then"].len == 1
    check pedal_upload(d).error == ""
    let ps = d.problems
    check ps.any_it(it.text == "Step 1, Orange step 1, Then step 2 has no gear picked.")
    check ps.any_it(it.text == "Step 2 has no gear picked.")

  test "what a condition reads going away leaves it to be picked again":
    var d = example("loop-modes")
    d["controls"].add %*{"kind": "switch", "index": 1,
      "on": {"press": [{"op": "if", "cond": {"not": {"on": "delay"}},
                        "then": [{"op": "turn", "gear": "reverb", "on": true}]}]}}
    d.delete_gear("delay")
    check d.sw(1)["on"]["press"][0]["cond"] == %*{"not": {"on": ""}}
    check d.problems.any_it(it.text == "Step 1 has no gear picked.")
    d.delete_group("orange_on")
    check d.sw(10)["on"]["press"][0]["cases"]["orange"][0]["cond"] == %*{"group": ""}
    check d.problems.any_it(it.text == "Step 1, Orange step 1 has no group picked.")
    var opts = new_j_array()
    for o in d["gear"]["mode"]["options"]["list"]:
      if o["id"].get_str != "blue": opts.add o
    d["gear"]["mode"]["options"]["list"] = opts
    d.prune
    check d.sw(10)["on"]["press"][0]["cases"]{"blue"} == nil
    check pedal_upload(d).error == ""

  test "a light can be lit while a condition holds, and keeps it through new colours":
    var d = example("loop-modes")
    let c = d.sw(10)
    c["light"] = %*{"when": {"or": [{"group": "orange_on"}, {"group": "blue_on"}]}, "colour": 4, "unlit": "off"}
    check d.light_mode(c) == "cond"
    check d.derived_light(c, light_colours(c)) == nil   # a conditional switch has no step to follow
    d.recolour(c, Look(colour: 3, level: 100, unlit: UL_OFF))
    check c["light"]["colour"].get_int == 3 and c["light"]{"when"}{"or"} != nil
    d.set_light_mode(c, "cond")
    check c["light"]["when"] == %*{"on": ""}
    check d.lit_text(c) == "while ? is on"
    c["light"]["when"] = %*{"eq": [{"option": "mode"}, "blue"]}
    check d.lit_text(c) == "while Loop mode is on Blue"
    check pedal_upload(d).error == ""

  test "a light depending on an option: dark, a colour, or lit while a condition holds":
    var d = example("loop-modes")
    let c = d.sw(10)
    check d.light_mode(c) == "by" and d.lit_text(c) == "depending on Loop mode's option"
    check d.problems.len == 0 and pedal_upload(d).error == ""
    check d.colour_used(6) and d.colour_used(2) and not d.colour_used(3)   # inside an option's condition too
    d.set_light_mode(c, "none")
    d.set_light_mode(c, "by")                          # starts on what its step depends on, all dark
    check c["light"] == %*{"by": {"option": "mode"}, "colours": {}}
    d.set_by_entry(c, "orange", "colour")
    check c["light"]["colours"]["orange"].kind == JInt
    d.set_by_look(c, "orange", Look(colour: 2, level: 40))
    check c["light"]["colours"]["orange"] == %*{"colour": 2, "level": 40}
    d.set_by_entry(c, "blue", "cond")
    check c["light"]["colours"]["blue"]["when"] == %*{"on": ""}
    check d.problems.any_it(it.text == "Its light, on Blue, has no gear picked.")
    check playable(d).sw(10)["light"]["colours"]{"blue"} == nil   # unfinished: dark on the pedal
    check pedal_upload(d).error == ""
    c["light"]["colours"]["blue"]["when"] = %*{"group": "blue_on"}
    check d.problems.len == 0
    d.delete_group("blue_on")                          # what it reads goes: picked again
    check c["light"]["colours"]["blue"]["when"] == %*{"group": ""}
    check d.light_mode(c) == "by"
    d.set_by_entry(c, "orange", "dark")
    check c["light"]["colours"]{"orange"} == nil

  test "a switch with no light stays dark on the pedal":
    var d = example("band-rig")
    for c in d["controls"]:
      if c{"index"}.get_int == 5: c.drop "light"
    for c in playable(d)["controls"]:
      if c{"index"}.get_int == 5: check c{"light"} == nil

suite "editing knobs from the footswitches":
  test "a knob's switch shows as much of its name as fits, in whole words":
    check knob_label("Low cut", 4) == "LOW" and knob_label("Feedback", 4) == "FEED" and knob_label("Mix", 4) == "MIX"

  test "two knobs that would show the same are a problem":
    var d = example("band-rig")
    let delay = d["gear"]["delay"]
    check d.problems(4).len == d.problems(0).len             # Mix and Time: told apart
    delay["knobs"][0]["name"] = %"Mid low"
    delay["knobs"][1]["name"] = %"Mid high"
    check d.problems(4).any_it(it.text == "Holding it, Mid low and Mid high both show as MID on the pedal: rename one of the knobs.")
    check not d.problems(0).any_it("both show as" in it.text)  # (no board: nothing to check)

  test "where the arrows and knob switches are on the board":
    let l = knob_layout_for(10, 3)
    check l.down == 5 and l.up == 6 and l.knobs == @[0, 1, 2]
    check knob_layout_for(3, 2).knobs == @[6, 7]
    check board_rows().len == 2

suite "start steps":
  test "an unfinished start step is left out, as a control's is":
    var d = example("band-rig")
    d["start"] = %*[{"op": "toggle"}]
    check d.problems.len >= 0
    uploads(d)
    d["start"] = %*[{"op": "toggle"}, {"op": "turn", "gear": "reverb", "on": true}]
    uploads(d)
    check playable(d)["start"].len == 1

suite "groups that show":
  test "a group added to a cycle shows on the pedal; one that's applied doesn't":
    var d = new_doc()
    d["gear"]["fx"] = %*{"name": "FX", "channel": 1, "on_off": {"cc": 20}}
    d["groups"]["a"] = %*{"name": "A", "sets": {"fx": {"on": true}}}
    d["groups"]["b"] = %*{"name": "B", "sets": {"fx": {"on": false}}}
    var apply = %*{"op": "apply"}
    d.set_step_target(apply, "b")
    check d.group("b"){"show"} == nil
    var cyc = %*{"op": "cycle", "groups": []}
    d.set_step_target(cyc, "a")
    check d.group("a")["show"].get_bool
    d.group("a")["show"] = %false                # turned off by hand stays off
    d.set_step_target(cyc, "a")
    check not d.group("a")["show"].get_bool
    d.ensure_control(Slot(kind: "switch", index: 1))["on"] = %*{"press": [cyc]}
    uploads(d)

suite "rigs":
  test "a rig has an id of its own; a new rig's name doesn't repeat another's":
    var d = new_doc()
    check d.rig_id == ""
    d.set_rig_id("abc")
    check d.rig_id == "abc" and d["editor"] == %*{"id": "abc"}
    uploads(d)                                   # the editor's notes never reach the pedal
    check unused_name("Band rig", ["Band rig", "Band rig 2"]) == "Band rig 3"
    check unused_name("Solo", ["Band rig"]) == "Solo"

suite "the palette goes with the rig":
  test "a rig's palette is what the pedal gets; a light needs its colour":
    var d = example("snapshot-groups")
    check d.colours == 8 and d{"palette"} == nil
    d.set_colour(4, "#00FF00")
    check d["palette"].len == 8 and d["palette"][3] == %"00FF00"     # colours only
    check "\"00FF00\"" in palette_for(d) and "\"00FF00\"" notin palette_for(example("snapshot-groups"))
    uploads(d)
    check d.add_colour() == 9 and d.remove_last_colour() and d.colours == 8
    d.ensure_control(Slot(kind: "switch", index: 9))["light"] = %*{"while": "down", "colour": 40}
    check problems(d).any_it("colour 40" in it.text)
    d.control(sw(9))["light"] = %*{"while": "down", "colour": 1, "unlit": {"colour": 30}}
    check problems(d).any_it("colour 30" in it.text)
    d.reset_palette
    check d{"palette"} == nil

suite "the pedal's own settings":
  test "display goes to system.json":
    var d = example("snapshot-groups")
    d["display"] = %*{"switches": false, "status": "changes", "log_midi": "none"}
    let up = pedal_upload(d)
    check up.error == ""
    check "\"switches\":false" in up.config and "\"status\":\"changes\"" in up.config and
          "\"log_midi\":\"none\"" in up.config
    d["display"]["log_midi"] = %"in"
    check "\"log_midi\":\"in\"" in pedal_upload(d).config
    check "\"unlit_level\":10" in pedal_upload(d).config                  # the default

  test "the rig's unlit brightness: to the pedal, in its fingerprint, and back":
    var d = example("snapshot-groups")
    check d.rig_unlit == 10
    let before = pedal_upload(d)
    d.set_rig_unlit(25)
    check d["display"]["unlit"].get_int == 25
    let up = pedal_upload(d)
    check "\"unlit_level\":25" in up.config and up.fingerprint != before.fingerprint
    var c = default_config()
    load_config_blob(up.config, c)
    check c.system.unlit_level == 25 and rig_fingerprint(c) == up.fingerprint
    let back = merge(controls_to_json(c), source_json(c.advanced_src), parse_json(system_to_json(c.system))).doc
    check back["display"]["unlit"].get_int == 25
    d.set_rig_unlit(10)
    check d{"display"}{"unlit"} == nil

suite "which rig the pedal holds":
  test "the rig's id goes to the config, not the program; its fingerprint is the pedal's":
    var d = example("snapshot-groups")
    d.set_rig_id("rig-q7")
    d["editor"]["history"] = %*["aaaa"]
    let up = pedal_upload(d)
    check up.error == ""
    check "\"rig_id\":\"rig-q7\"" in up.config and "history" notin up.config
    var prog = ""
    for b in up.program: prog.add char(b)
    check "rig-q7" notin prog
    # the pedal's own code, with the config it became: the same fingerprint
    var c = default_config()
    load_config_blob(up.config, c)
    check rig_fingerprint(c) == up.fingerprint
    c.system.brightness = 12                     # the pedal's own settings don't count
    c.expression[0].cal_min = 9
    check rig_fingerprint(c) == up.fingerprint
    d["name"] = %"Renamed"
    check pedal_upload(d).fingerprint != up.fingerprint

suite "order":
  proc load(bytes: seq[uint8]): Program =
    Program.init(cast[ptr UncheckedArray[uint8]](bytes[0].addr), bytes.len)

  proc memories(rt: Runtime): Table[string, int] =
    for s in 0 ..< rt.prog.count(H_STATES): result[rt.prog.str(rt.prog.state_id(s))] = rt.value(s)

  test "gear, groups, pages and steps move to a place; past the end stays at the end":
    var d = example("band-rig")
    let gear = d.gear_ids
    d.move_gear(gear[^1], 0)
    check d.gear_ids == @[gear[^1]] & gear[0 ..< ^1]
    d.move_gear(gear[^1], 99)
    check d.gear_ids == gear
    d.move_gear("no_such_gear", 0)
    check d.gear_ids == gear
    let groups = d.group_ids
    d.move_group(groups[0], 1)
    check d.group_ids == @[groups[1], groups[0]] & groups[2 .. ^1]
    let pages = d.page_ids
    check pages.len >= 2
    d.move_page_to(pages[0], pages.len - 1)
    check d.page_ids == pages[1 .. ^1] & @[pages[0]]
    d.move_page(pages[0], -1)                    # the old "Earlier"
    check d.page_ids[^2] == pages[0]
    var xs = %*[{"op": "toggle", "gear": "a"}, {"op": "toggle", "gear": "b"}, {"op": "toggle", "gear": "c"}]
    xs.move_item(0, 2)
    check xs.get_elems.map_it(it["gear"].get_str) == @["b", "c", "a"]
    xs.move_item(2, -5)
    check xs.get_elems.map_it(it["gear"].get_str) == @["a", "b", "c"]
    var one = example("snapshot-groups")
    let only = one.page_ids
    one.move_page_to(only[0], 3)                 # one page: nothing to move
    check one.page_ids == only

  test "moving a step changes what the switch does in that order":
    var d = example("loop-modes")
    let up = pedal_upload(d)
    var c: JsonNode
    for x in d["controls"]:
      if x{"on"}{"press"}.get_elems.len >= 1 and x{"index"}.get_int == 10: c = x
    check c != nil
    # an If's two lists, Then and Otherwise, inside a Depending step: reorder one
    let br = c["on"]["press"][0]["cases"]
    var key = ""
    for k, v in br.pairs:
      if v.len > 0 and v[0]{"then"} != nil: key = k
    check key != ""
    let th = br[key][0]["then"]
    let gid = d.gear_ids.filter_it(d.gear(it).has_onoff)[0]
    th.add %*{"op": "turn", "gear": gid, "on": true}
    let before = pedal_upload(d)
    th.move_item(th.len - 1, 0)
    let after = pedal_upload(d)
    check before.error == "" and after.error == "" and up.error == ""
    check before.program != after.program       # the order steps run in is the program's

  test "reordered gear and groups: the same rig, and a live upload keeps its state by id":
    let d = example("band-rig")
    let up = pedal_upload(d)
    check up.error == ""
    var rt = Runtime.init(load(up.program))
    for i in [1, 2, 6]: rt.switch_event(rt.control_at(CK_SWITCH, i), EV_PRESS)
    let was = rt.memories
    var e = d.copy
    e.move_gear(e.gear_ids[^1], 0)
    e.move_gear(e.gear_ids[2], 5)
    e.move_group(e.group_ids[^1], 0)
    let up2 = pedal_upload(e)
    check up2.error == ""
    check up2.program.len == up.program.len    # the same program, its tables in another order
    var rt2 = Runtime.init(load(up2.program))
    rt2.restore(rt.keep)
    check rt2.memories == was
    check was.values.to_seq.any_it(it != 0)    # something was on to keep
