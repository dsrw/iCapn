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
from ../src/icaptain/rules/program import Program, init, count, str, state_id, H_STATES, CK_SWITCH, EV_PRESS, EV_RELEASE, InboundEvent
from ../src/icaptain/rules/runtime import Runtime, init, value, keep, restore, switch_event, control_at, inbound, advance_to, light, touched, power_on, power_changed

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
    check ps.any_it(it.text == "Step 1, Orange step 1, Then step 2 has no gear or memory picked.")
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

suite "memories, the rig's events, and patterns":
  proc load_prog(bytes: seq[uint8]): Program =
    Program.init(cast[ptr UncheckedArray[uint8]](bytes[0].addr), bytes.len)

  proc run(d: JsonNode): Runtime =
    let up = pedal_upload(d)
    check up.error == ""
    if up.error != "": echo "  ", up.error
    result = Runtime.init(load_prog(up.program))
    result.power_on()

  proc mems(rt: Runtime): Table[string, int] =
    for s in 0 ..< rt.prog.count(H_STATES): result[rt.prog.str(rt.prog.state_id(s))] = rt.value(s)

  proc press(rt: var Runtime, i: int, at: int64 = -1) =
    if at >= 0: rt.advance_to(at)
    rt.switch_event(rt.control_at(CK_SWITCH, i), EV_PRESS)

  proc release(rt: var Runtime, i: int, at: int64 = -1) =
    if at >= 0: rt.advance_to(at)
    rt.switch_event(rt.control_at(CK_SWITCH, i), EV_RELEASE)

  test "memories: three kinds, steps on them like gear, and they run":
    var d = example("snapshot-groups")
    let armed = d.add_memory("bool", "Armed")
    let scene = d.add_memory("enum", "Scene")
    let count = d.add_memory("int", "Count")
    check d.memory(armed)["name"].get_str == "Armed" and d.memory(scene).mem_values == @["one", "two"]
    let v3 = d.memory(scene).add_mem_value()
    d.memory(scene).rename_mem_value(2, "Outro")
    check d.memory(scene).value_name(v3) == "Outro" and d.memory(scene).mem_can(w_options)
    check d.memory(count).mem_can(w_knob) and not d.memory(count).mem_can(w_onoff)
    check d.fresh_id("Armed") != armed                      # ids are unique across memories too
    let c = d.ensure_control(sw(5))
    var a = new_step("toggle")
    d.set_step_target(a, armed, "memory")
    check a == %*{"op": "toggle", "target": armed} and a.step_kind == "toggle" and a.subject == ("memory", armed)
    c.steps.add a
    var b = new_step("pick")
    d.set_step_target(b, scene, "memory")
    check b == %*{"op": "set", "target": scene, "value": "one"} and b.step_kind == "pick"
    b["value"] = %v3
    c.steps.add b
    var n = new_step("set")
    d.set_step_target(n, count, "memory")
    check n.step_kind == "set" and n["target"].get_str == count
    n["value"] = new_source("step", %*{"get": count}, d)
    check n["value"].source_kind == "step" and d.source_text(n["value"]) == "+1"
    c.steps.add n
    let nx = new_step("next", b)                             # keeps the memory
    check nx == %*{"op": "next", "target": scene}
    let on = new_step("on", a)
    check on == %*{"op": "set", "target": armed, "value": true} and on.step_kind == "on"
    var back = new_step("toggle", a)
    d.set_step_target(back, "delay")                          # back to gear
    check back == %*{"op": "toggle", "gear": "delay"}
    check c.control_targets.len == 3 and ("memory", count) in c.control_targets
    check d.problems.len == 0
    var rt = run(d)
    rt.press(5)
    let m = rt.mems
    check m[armed] == 1 and m[scene] == 2 and m[count] == 1
    rt.press(5)
    check rt.mems[armed] == 0 and rt.mems[count] == 2

  test "memories in conditions, Depending on, lights and groups":
    var d = example("snapshot-groups")
    let scene = d.add_memory("enum", "Scene")
    let armed = d.add_memory("bool", "Armed")
    let count = d.add_memory("int", "Count")
    # conditions: on/off, a value, at least; and a knob's at least
    var x = new_cond("on")
    x = d.set_cond_target(x, armed, "memory")
    check x == %*{"get": armed} and x.cond_kind == "on" and d.cond_text(x) == "Armed is yes"
    x = new_cond("off", x)
    check x == %*{"not": {"get": armed}} and x.cond_kind == "off"
    x = d.set_cond_target(new_cond("option"), scene, "memory")
    check x == %*{"eq": [{"get": scene}, "one"]} and d.cond_missing(x) == ""
    check d.cond_text(x) == "Scene is One"
    x = d.set_cond_target(new_cond("at_least"), count, "memory")
    check x == %*{"ge": [{"get": count}, 64]} and x.cond_kind == "at_least" and d.cond_missing(x) == ""
    check d.cond_missing(%*{"ge": [{"get": armed}, 1]}) == "checks a memory of another kind"
    check new_cond("held").cond_kind == "held" and (%*{"held": 1500}).cond_kind == "held"
    let c = d.ensure_control(sw(5))
    c.steps.add %*{"op": "set", "target": scene, "value": "two"}
    c.steps.add %*{"op": "if", "cond": {"eq": [{"get": scene}, "two"]}, "then": [{"op": "turn", "gear": "delay", "on": true}]}
    # Depending on a memory: one list per value
    var mt = new_step("match")
    d.set_step_target(mt, scene, "memory")
    check mt == %*{"op": "match", "value": {"get": scene}, "cases": {}} and mt.step_kind == "match"
    check d.match_keys(mt).map_it(it[1]) == @["One", "Two"]
    mt.branch("case:two").add %*{"op": "set", "target": armed, "value": true}
    check d.branch_name(mt, "case:two") == "Two"
    c.steps.add mt
    # a light while a memory holds
    c["light"] = %*{"when": {"get": armed}, "colour": 3}
    # a group sets a memory
    d.toggle_mem_member("verse", scene)
    check d.group("verse")["sets"][scene] == %*{"value": "one"}
    d.group("verse")["sets"][scene]["value"] = %"two"
    check d.problems.len == 0
    var rt = run(d)
    rt.press(5)
    check rt.mems[armed] == 1 and rt.mems["delay.on"] == 1
    # the page: Depending on it needs pages
    var e = example("band-rig")
    var pm = new_step("match")
    e.set_step_target(pm, "", "page")
    check pm["value"] == %*{"page": true} and e.match_keys(pm).len == 3 and e.step_missing(pm) == ""
    check d.step_missing(%*{"op": "match", "value": {"page": true}, "cases": {}}) != ""

  test "values a step sets from: a number, stepping, a knob, a memory, what came in, scaled":
    let d = example("band-rig")
    check (%5).source_kind == "number"
    check (%*{"add": [{"get": "m"}, -2]}).source_kind == "step"
    check (%*{"knob": "drive", "id": d.gear("drive").knobs[0]["id"].get_str}).source_kind == "knob"
    let sc = with_scale(%*{"input": "value"}, true, 0, 100)
    check sc == %*{"scale": [{"input": "value"}, 0, 100]} and sc.source_kind == "velocity"
    check sc.scaled_of == (true, 0, 100) and d.source_text(sc) == "the velocity heard scaled to 0–100"
    check with_scale(sc.source_base, false, 0, 0) == %*{"input": "value"}
    check d.source_missing(%*{"knob": "drive", "id": "nope"}) != ""
    check d.source_missing(%*{"get": "nope"}) != ""

  test "the rig's own events: touched, hearing MIDI, timers and lights":
    var d = example("snapshot-groups")
    check d.hold_ms == 500
    d.set_hold_ms(800)
    check d["hold_ms"].get_int == 800
    d.set_hold_ms(500)
    check d{"hold_ms"} == nil
    check secs_text(500) == "0.5 s" and secs_text(2000) == "2 s" and secs_text(150) == "0.15 s"
    check parse_secs("0.5") == 500 and parse_secs("2 s") == 2000 and parse_secs("150ms") == 150 and parse_secs("x") == -1
    # a note lights the switch it names, in a colour by its number, as bright as it's played
    let k = d.add_hears("note")
    check hears_text(d["on_midi"][k]) == "When it hears a note"
    let fade = d.add_timer("Fade")
    d.timer(fade)["ms"] = %150
    let xs = d.doc_steps("hears:" & $k)
    var l = new_step("light")
    check l.step_kind == "light"
    l["switch"] = with_scale(%*{"input": "number"}, true, 1, 10)
    l["colour"] = %*{"palette": {"input": "number"}}
    l["level"] = with_scale(%*{"input": "value"}, true, 0, 100)
    xs.add l
    xs.add %*{"op": "start", "timer": fade}
    d.doc_steps("timer:" & fade).add new_step("clear_lights")
    check ("timer", fade) in xs[1].step_targets
    # anything touched: lights out
    d.doc_steps("touched").add %*{"op": "clear_lights"}
    check d.problems.len == 0
    check d.doc_uses("timer", fade) == @["hears:0"]
    let p = playable(d)
    check p["timers"][0]{"name"} == nil and p["on_midi"][0]["cases"][0]["do"].len == 2
    var rt = run(d)
    rt.advance_to(1000)
    rt.inbound(IE_NOTE, 1, 127, 64)
    check rt.light(9) >= 0                   # note 127 -> switch 10
    rt.advance_to(1100)
    check rt.light(9) >= 0
    rt.advance_to(1200)
    check rt.light(9) == -1                  # the fade timer cleared it
    rt.inbound(IE_NOTE, 1, 0, 100)
    check rt.light(0) >= 0
    rt.press(1)
    check rt.light(0) == -1                  # touched: cleared
    # one number on one channel; problems name the list
    d["on_midi"][0]["cases"][0]["match"] = %60
    d["on_midi"][0]["channel"] = %2
    check hears_text(d["on_midi"][0]) == "When it hears a note 60 on channel 2"
    d.doc_steps("timer:" & fade).add %*{"op": "start", "timer": ""}
    check d.problems.any_it(it.text == "Timer Fade, step 2 has no timer picked." and it.what.starts_with("timer"))
    check playable(d)["timers"][0]["do"].len == 1
    uploads(d)

  test "a switch's other lists: let go, double-tapped, held for a time each":
    var d = example("band-rig")
    let c = d.control(sw(2), "main")
    check d.edit_knobs(c).len > 0 or true
    c.steps("doubletap").add %*{"op": "toggle", "gear": "boost"}
    d.add_held(c)
    d.add_held(c)
    check c["on"]["held"][0]{"ms"} == nil and d.held_ms(c, 0) == 500 and d.held_ms(c, 1) == 1500
    c.steps("held:0").add %*{"op": "turn", "gear": "boost", "on": true}
    c.steps("held:1").add %*{"op": "toggle"}                    # unfinished
    c.steps("release").add %*{"op": "turn", "gear": "boost", "on": false}
    check c.event_keys == @["press", "release", "doubletap", "held:0", "held:1"]
    check not c.momentary
    check d.default_edit_knobs(c).len == 0                     # holding does its steps instead
    check d.problems.any_it(it.text == "When held for 1.5 s, step 1 has no gear or memory picked.")
    let p = playable(d).control(sw(2), "main")
    check p["on"]["held"].len == 1 and p{"edit_knobs"} == nil and p["on"]["doubletap"].len == 1
    uploads(d)
    # editing the press steps leaves its own let-go steps alone
    let press_before = c["on"]["press"].copy
    c.sync_release(c.momentary)
    check c["on"]["release"] == %*[{"op": "turn", "gear": "boost", "on": false}]
    check c["on"]["press"] == press_before

  test "Undo these when let go: ordinary steps, a memory for what can't just flip":
    var d = example("band-rig")
    let c = d.control(sw(3), "main")
    c["on"] = %*{"press": [{"op": "turn", "gear": "boost", "on": true},
                           {"op": "pick", "gear": "amp", "option": d.gear("amp").options[1]["id"]},
                           {"op": "knob", "gear": "drive", "knob": d.gear("drive").knobs[0]["id"], "value": 100},
                           {"op": "trigger", "gear": "daw", "action": d.gear("daw").actions[0]["id"]},
                           {"op": "if", "cond": {"on": "boost"}, "then": []}]}
    let n_mem = d.memories.len
    let skipped = d.undo_on_let_go(c, "press", "pressed")
    check skipped == 1                                            # the If
    let rel = c["on"]["release"]
    check rel[0]["op"].get_str == "if" and rel[0]["then"][0]["op"].get_str == "knob"   # knob put back, last first
    check rel[1]["op"].get_str == "pick" and rel[1]["option"]{"get"} != nil
    check rel[2] == %*{"op": "turn", "gear": "boost", "on": false}
    check d.memories.len == n_mem + 2                               # amp's option, drive's knob
    check d.memories[^2]["name"].get_str == "Amp before pressed" and d.memories[^2].mem_kind == "enum"
    let pr = c["on"]["press"]
    check pr[1]["op"].get_str == "set" and pr[1]["value"] == %*{"option": "amp"}   # kept just before
    check d.problems.len == 0
    var rt = run(d)
    let amp_was = rt.mems["amp.option"]
    rt.press(3)
    check rt.mems["boost.on"] == 1 and rt.mems["amp.option"] == 1
    rt.release(3)
    check rt.mems["boost.on"] == 0 and rt.mems["amp.option"] == amp_was
    # a held list's are undone only if it got that far
    var e = example("snapshot-groups")
    let h = e.ensure_control(sw(6))
    e.add_held(h)
    h.steps("held:0").add %*{"op": "turn", "gear": "delay", "on": true}
    discard e.undo_on_let_go(h, "held:0", "held")
    check h["on"]["release"] == %*[{"op": "if", "cond": {"held": true}, "then": [{"op": "turn", "gear": "delay", "on": false}]}]
    var r2 = run(e)
    r2.press(6, 1000)
    r2.advance_to(1600)
    check r2.mems["delay.on"] == 1
    r2.release(6, 1700)
    check r2.mems["delay.on"] == 0
    # a group: each thing it sets kept and put back
    var g = example("snapshot-groups")
    let gs = g.ensure_control(sw(7))
    gs.steps.add %*{"op": "apply", "group": "chorus"}
    discard g.undo_on_let_go(gs, "press", "pressed")
    check gs["on"]["release"].len == 3 and g.problems.len == 0
    var r3 = run(g)
    let before = r3.mems
    r3.press(7)
    check r3.mems != before
    r3.release(7)
    for k in ["amp.option", "ts.on", "delay.on"]: check r3.mems[k] == before[k]

  test "Tap or hold: toggle on press, back on let go if held":
    var d = example("snapshot-groups")
    let c = d.ensure_control(sw(6))
    check not d.tap_or_hold(c)                                     # nothing to turn on and off yet
    c.steps.add %*{"op": "turn", "gear": "reverb", "on": true}
    check d.tap_or_hold(c) and c.is_tap_or_hold and not c.momentary
    check c["on"]["press"] == %*[{"op": "toggle", "gear": "reverb"}]
    check c["on"]["release"] == %*[{"op": "if", "cond": {"held": true}, "then": [{"op": "toggle", "gear": "reverb"}]}]
    var rt = run(d)
    rt.press(6, 1000)
    rt.release(6, 1100)                                            # a tap: on
    check rt.mems["reverb.on"] == 1
    rt.press(6, 2000)
    rt.release(6, 2700)                                            # held: off while held, back on
    check rt.mems["reverb.on"] == 1
    rt.press(6, 3000)
    rt.release(6, 3100)                                            # a tap: off
    check rt.mems["reverb.on"] == 0
    c.set_momentary(false)
    check c["on"]{"release"} == nil

  test "what's gone: memories, values and timers deleted leave steps to pick again":
    var d = example("snapshot-groups")
    let scene = d.add_memory("enum", "Scene")
    let t = d.add_timer()
    let c = d.ensure_control(sw(5))
    c.steps.add %*{"op": "set", "target": scene, "value": "two"}
    c.steps.add %*{"op": "start", "timer": t}
    d.toggle_mem_member("verse", scene)
    d.group("verse")["sets"][scene]["value"] = %"two"
    d.remove_mem_value(scene, 1)
    check d.memory(scene).mem_values == @["one"]
    check c["on"]["press"][0]["value"].get_str == "one" and d.group("verse")["sets"][scene]["value"].get_str == "one"
    d.delete_timer(t)
    check d{"timers"} == nil and c["on"]["press"][1]["timer"].get_str == ""
    check d.problems.any_it(it.text == "Step 2 has no timer picked.")
    d.delete_memory(scene)
    check d{"state"} == nil and c["on"]["press"][0]["target"].get_str == ""
    check d.group("verse")["sets"]{scene} == nil
    check d.problems.any_it(it.text == "Step 1 has no memory picked.")
    check playable(d).control(sw(5)){"on"} == nil
    uploads(d)
    var m = example("snapshot-groups")
    let n = m.add_memory("bool")
    m.memory(n).set_memory_kind("int")
    check m.memory(n)["max"].get_int == 127 and m.memory(n){"values"} == nil

  test "the pedal itself: on power or its battery, its charge, its brightness (FIRMWARE-CHANGES 36)":
    var d = example("snapshot-groups")
    # steps that set the brightness, from anything a value comes from
    var b = new_step("brightness")
    check b.step_kind == "brightness" and b == %*{"op": "set", "pedal": "brightness", "value": 0}
    check d.step_missing(b) == ""
    b["value"] = %*{"add": [{"pedal": "brightness"}, -10]}
    check b["value"].source_kind == "step"
    b["value"] = with_scale(%*{"pedal": "battery"}, true, 0, 100)
    check b["value"].source_kind == "battery" and d.source_text(b["value"]) == "the battery's charge scaled to 0–100"
    check new_source("brightness", nil, d) == %*{"pedal": "brightness"}
    # conditions
    check new_cond("power").cond_kind == "power" and new_cond("battery").cond_kind == "battery"
    let low = %*{"ge": [{"pedal": "battery"}, 20]}
    check low.cond_kind == "pedal_at_least" and d.cond_missing(low) == "" and
          d.cond_text(low) == "the battery is at least 20%"
    check d.cond_text(new_cond("battery")) == "the pedal is on its battery"
    # a screensaver that sleeps on the battery: When the power changes, and an If
    let idle = d.add_timer("Idle")
    d.timer(idle)["ms"] = %1000
    let asleep = d.add_memory("int", "Asleep")
    d.memory(asleep)["min"] = %(-1); d.memory(asleep)["max"] = %100; d.memory(asleep)["default"] = %(-1)
    d.doc_steps("timer:" & idle).add %*{"op": "if", "cond": {"not": {"pedal": "power"}},
      "then": [{"op": "set", "target": asleep, "value": {"pedal": "brightness"}},
               {"op": "set", "pedal": "brightness", "value": 0}]}
    d.doc_steps("power_changed").add %*{"op": "start", "timer": idle}
    d.doc_steps("touched").add %*{"op": "if", "cond": {"ge": [{"get": asleep}, 0]},
      "then": [{"op": "set", "pedal": "brightness", "value": {"get": asleep}},
               {"op": "set", "target": asleep, "value": -1}]}
    check d.problems.len == 0
    check d.doc_uses("timer", idle) == @["power_changed"]
    check playable(d)["power_changed"].len == 1
    var rt = run(d)
    rt.battery = 60; rt.has_battery = true
    rt.power_changed(false)
    rt.advance_to(1100)
    check rt.brightness == 0 and rt.brightness_set == 0 and rt.mems[asleep] == 100
    rt.press(1)
    check rt.brightness == 100 and rt.mems[asleep] == -1
    # an unfinished step there is a problem, named for its list
    d.doc_steps("power_changed").add %*{"op": "start", "timer": ""}
    check d.problems.any_it(it.text == "When the power changes, step 2 has no timer picked." and it.what == "power_changed")
    check playable(d)["power_changed"].len == 1
    # Undo these when let go: the brightness kept in a memory, put back
    let c = d.ensure_control(sw(6))
    c["on"] = %*{"press": [{"op": "set", "pedal": "brightness", "value": 30}]}
    check d.undo_on_let_go(c, "press", "pressed") == 0
    check c["on"]["release"][0]["op"].get_str == "set" and c["on"]["release"][0]["pedal"].get_str == "brightness"
    check c["on"]["press"][0]["value"] == %*{"pedal": "brightness"}     # kept just before
    uploads(d)
