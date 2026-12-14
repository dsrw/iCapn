## The advanced editor's document model (web/editor/app/model.nim): every edit
## gives a document that still compiles, and refuses what would break a
## control. Native: nim c -r --hints:off tests/test_editor_model.nim

import std/[json, os, unittest, sequtils, strutils, tables]
import ../web/editor/app/[model, check]

const Root = current_source_path.parent_dir.parent_dir

proc examples(): seq[(string, JsonNode)] =
  for f in [Root / "dsl/examples/demo-pedal.json", Root / "dsl/examples/bridge-demo.json",
            Root / "dsl/examples/snapshot-groups.json"]:
    result.add (f.split_file.name, parse_file(f))
  for f in walk_files(Root / "dsl/evals/eval-*.json"):
    result.add (f.split_file.name.replace("eval-", ""), parse_file(f))

proc demo(): JsonNode = parse_file(Root / "dsl/examples/demo-pedal.json")

template compiles(d: JsonNode) =
  let why = check_doc(d)
  check why == ""

proc members(d: JsonNode, gid: string): seq[string] = d.find_group(gid).members_of
proc values(d: JsonNode, st: string): seq[string] =
  for s in d["state"]:
    if s["id"].get_str == st: return s["values"].get_elems.map_it(it.get_str)

suite "effects":
  test "a new pedal is empty and compiles":
    let d = fresh()
    check d["groups"].len == 0
    compiles d

  test "effects get a memory and a free CC; messages and params":
    var (d, id) = fresh().add_effect("Tube Screamer")
    check id == "tube_screamer"
    check d["bindings"]["tube_screamer"]["state"].get_str == "tube_screamer_on"
    check d["bindings"]["tube_screamer"]["bypass"]["cc"].get_int == 20
    d = d.add_effect("Delay").doc
    check d["bindings"]["delay"]["bypass"]["cc"].get_int == 21
    d = d.update_message("delay", %*{"number": 45, "channel": 2})
    check d["bindings"]["delay"]["bypass"] == %*{"type": "cc", "cc": 45, "channel": 2}
    d = d.update_message("delay", %*{"channel": nil})
    check not d["bindings"]["delay"]["bypass"].has_key("channel")
    d = d.update_message("delay", %*{"type": "pc"})
    check d["bindings"]["delay"]["bypass"]["program"].get_int == 45
    d = d.update_message("delay", %*{"type": "cc"})
    d = d.add_param("delay", "Time").add_param("delay", "Mix")
    check d["bindings"]["delay"]["params"].get_elems.map_it(it["id"].get_str) == @["time", "mix"]
    d = d.update_param("delay", 0, %*{"midi": {"number": 72}, "max": 100})
    check d["bindings"]["delay"]["params"][0]["midi"]["cc"].get_int == 72
    d = d.remove_param("delay", 1)
    check d["bindings"]["delay"]["params"].len == 1
    compiles d

  test "every example survives adding and removing an effect unchanged":
    for (name, ex) in examples():
      let a = ex.add_effect("Probe")
      check check_doc(a.doc) == ""
      let b = remove_effect(a.doc, a.id).doc
      if b != ex: echo "  changed: ", name
      check b == ex

suite "one at a time and any combination":
  test "the first member makes the memory, the last takes it away":
    var d = fresh().add_effect("Tube Screamer").doc
    d = d.add_group("Amp").doc
    d = d.add_effect("Champ", "amp").doc
    d = d.add_effect("JCM800", "amp").doc
    check d.find_group("amp")["state"].get_str == "amp_choice"
    check d.values("amp_choice") == @["champ", "jcm800"]
    compiles d
    d = d.move_effect("jcm800").doc
    d = d.move_effect("champ").doc
    check not d.find_group("amp").has_key("state")
    compiles d

  test "dragging: reorder (the memory follows), between groups, out":
    var e = fresh().add_group("A").doc.add_group("B").doc
    for (n, g) in [("Champ", "a"), ("Plexi", "a"), ("Cab 1", "b"), ("Cab 2", "b")]:
      e = e.add_effect(n, g).doc
    var m = e.move_effect("plexi", "a", "champ").doc
    check m.members("a") == @["plexi", "champ"]
    check m.values("a_choice") == @["plexi", "champ"]
    m = m.move_effect("cab_1", "a").doc
    check m.members("a") == @["plexi", "champ", "cab_1"] and m.members("b") == @["cab_2"]
    m = m.move_effect("champ", "", "plexi").doc
    check m.group_of("champ") == nil
    let keys = to_seq(m["bindings"].keys)
    check keys.find("champ") < keys.find("plexi")
    compiles m

  test "any combination has no memory; one at a time again makes it":
    var e = fresh().add_group("B").doc
    e = e.add_effect("Cab 1", "b").doc.add_effect("Cab 2", "b").doc
    let s = e.set_group_kind("b", "set").doc
    check not s.find_group("b").has_key("state") and s{"state"}.get_elems.all_it(it["id"].get_str != "b_choice")
    compiles s
    let back = s.set_group_kind("b", "radio").doc
    check back.find_group("b")["state"].get_str == "b_choice"
    compiles back

  test "the demo: uses and refusals":
    let d = demo()
    check uses(d).effects["reverb"] == @["Switch 1"]
    check remove_effect(d, "reverb").refused == @["Switch 1"]
    check "Switch 3" in move_effect(d, "amp_champ").refused
    check remove_group(d, "amp_select").refused.len > 0

suite "snapshots":
  proc rig(): JsonNode =
    ## Amps one at a time, a drive and a delay, all in a snapshots group.
    var d = fresh().add_group("Amps").doc
    d = d.add_effect("Champ", "amps").doc.add_effect("Plexi", "amps").doc
    d = d.add_effect("Drive").doc.add_effect("Delay").doc.add_effect("Reverb").doc
    d = d.add_group("Song", "scenes").doc
    d = d.move_group("amps", "song").doc
    d = d.move_effect("drive", "song").doc.move_effect("delay", "song").doc
    d

  test "a snapshots group manages what it contains and picks inside it":
    var d = rig()
    check d.find_group("song")["contains"].get_elems.map_it(it.get_str) == @["drive", "delay", "amps"]   # effects, then groups
    check d.managed_by("song") == @["drive", "delay"] and d.picked_in("song") == @["amps"]
    check d.box_of("amps")["id"].get_str == "song"
    var r = d.add_snapshot("song", "Verse"); d = r.doc
    d = d.add_snapshot("song", "Chorus").doc
    check d.snapshots_of("song") == @["verse", "chorus"]
    check d.find_group("song")["state"].get_str == "song_choice"
    d = d.set_snapshot_effect("chorus", "drive", true).set_scene_pick("chorus", "amps", "plexi")
    d = d.set_snapshot_effect("verse", "delay", true)
    check d.snapshot_on("chorus", "drive") and not d.snapshot_on("verse", "drive")
    check d.scene_pick("chorus", "amps") == "plexi"
    compiles d
    # Taking the drive out of the box takes it out of the snapshots.
    let out1 = d.move_effect("drive").doc
    check not out1.snapshot_on("chorus", "drive")
    compiles out1
    # Taking the amps out takes the picks.
    let out2 = d.move_group("amps").doc
    check out2.scene_pick("chorus", "amps") == "" and out2.box_of("amps") == nil
    compiles out2
    # Deleting a snapshot updates the memory; the last one takes it away.
    var e = d.remove_snapshot("verse").doc
    check e.snapshots_of("song") == @["chorus"]
    e = e.remove_snapshot("chorus").doc
    check not e.find_group("song").has_key("state")
    compiles e

  test "a snapshots group's contents go back out when it's deleted":
    var d = rig().add_snapshot("song", "Verse").doc
    d = d.remove_group("song").doc
    check d.find_group("song") == nil and d.box_of("amps") == nil
    check d{"scenes"}.len == 0
    compiles d

  test "an effect in a group inside the box, and a snapshot that uses it":
    var d = rig().add_group("Mods", "set").doc
    d = d.move_group("mods", "song").doc
    d = d.add_effect("Chorus FX", "mods").doc
    check "chorus_fx" in d.managed_by("song")
    d = d.add_snapshot("song", "Lead").doc
    d = d.set_snapshot_effect("lead", "chorus_fx", true)
    compiles d
    # One at a time now: it's picked, not turned on.
    let r = d.set_group_kind("mods", "radio").doc
    check not r.snapshot_on("lead", "chorus_fx") and "mods" in r.picked_in("song")
    compiles r

  test "modes: one at a time <-> snapshots, any combination <-> snapshots":
    var d = fresh().add_group("Amps").doc
    d = d.add_effect("Champ", "amps").doc.add_effect("Plexi", "amps").doc
    let s = d.set_group_kind("amps", "scenes").doc
    check s.snapshots_of("amps") == @["champ", "plexi"]
    check s["scenes"]["plexi"]["effects_on"].get_elems.map_it(it.get_str) == @["plexi"]
    check s.find_group("amps")["contains"].get_elems.map_it(it.get_str) == @["champ", "plexi"]
    compiles s
    let back = s.set_group_kind("amps", "radio").doc
    check back.members("amps") == @["champ", "plexi"] and back{"scenes"}.len == 0
    check back.values(back.find_group("amps")["state"].get_str) == @["champ", "plexi"]
    compiles back
    # A snapshot with two effects on can't be one at a time.
    let two = s.set_snapshot_effect("plexi", "champ", true)
    check two.set_group_kind("amps", "radio").refused.len > 0
    # Any combination <-> snapshots.
    let set1 = back.set_group_kind("amps", "set").doc
    let sn = set1.set_group_kind("amps", "scenes").doc
    check sn.find_group("amps")["contains"].len == 2 and sn.snapshots_of("amps").len == 0
    compiles sn
    check sn.set_group_kind("amps", "set").doc.members("amps") == @["champ", "plexi"]

  test "a control that selects a member still works after the switch to snapshots":
    var d = fresh().add_group("Amps").doc
    d = d.add_effect("Champ", "amps").doc.add_effect("Plexi", "amps").doc
    d["controls"].add %*{"id": "s1", "kind": "switch", "index": 1, "on": {"press": [
      {"op": "select", "group": "amps", "value": "plexi"}]}}
    compiles d
    let s = d.set_group_kind("amps", "scenes").doc
    check s.snapshots_of("amps") == @["champ", "plexi"]
    compiles s
    check s.remove_snapshot("plexi").refused == @["Switch 1"]

  test "older scenes become a snapshots group when nothing changes":
    let d = adopt_scenes(demo())
    let g = d.find_group("snapshots")
    check g != nil and g["kind"].get_str == "scenes"
    check d.snapshots_of("snapshots") == @["clear", "blue", "purple", "white"]
    check d["scenes"]["purple"]["picks"]["amp_select"].get_str == "jcm800"
    check not d["scenes"]["purple"].has_key("amp")
    check "amp_select" in d.picked_in("snapshots") and "reverb" in d.managed_by("snapshots")
    compiles d
    check adopt_scenes(d) == d

suite "switches":
  proc bridge(): JsonNode = parse_file(Root / "dsl/examples/bridge-demo.json")

  test "standard and advanced, and why":
    let d = bridge()
    check d.find_switch(1).is_standard_switch
    check not d.find_switch(3).is_standard_switch
    check d.find_switch(3).advanced_reasons == @["steps when pressed", "a light that follows a rule",
                                                 "a label that follows a rule"]
    check d.find_switch(4).advanced_reasons[0] == "reacting to other switches"
    check d.find_switch(7) == nil

  test "who uses a standard switch through the bridge":
    let d = bridge()
    check d.switch_users(1) == @["Switch 3", "Switch 4"]
    check d.switch_users(2) == @["Switch 3"]
    check d.switch_users(5).len == 0

  test "setting one up: a standard toggle controlling nothing yet, and it compiles":
    let d = bridge().set_up_switch(7)
    let s = d.find_switch(7)
    check s.is_standard_switch
    check s["mode"].get_str == "toggle"
    check s{"effect"} == nil and s{"cc"} == nil
    check s["feedback_mode"].get_str == "auto"
    compiles d
    check d.set_up_switch(7) == d        # already there

  test "editing keeps it standard and in range":
    var d = bridge().update_switch(1, %*{"mode": "momentary", "effect": "boost", "on_color": 0,
                                           "short": "DRIVE"})
    let s = d.find_switch(1)
    check s["mode"].get_str == "momentary"
    check s["effect"].get_str == "boost"
    check s["on_color"].get_int == 1
    check s["short"].get_str == "DRIV"
    check s.is_standard_switch
    d = d.update_switch(1, %*{"short": "", "name": "", "on_actions": []})
    check d.find_switch(1){"short"} == nil
    check d.find_switch(1){"on_actions"} == nil
    check d.find_switch(1)["name"].get_str == "Switch 1"
    check d.update_switch(1, %*{"mode": "disabled"}).find_switch(1){"effect"} == nil
    check bridge().update_switch(3, %*{"effect": "drive"}) == bridge()   # advanced: only names change
    check bridge().update_switch(3, %*{"name": "All"}).find_switch(3)["name"].get_str == "All"
    compiles d

  test "clearing is refused while another control reads it directly":
    var d = bridge()
    d["controls"][3]["color"] = %*{"cond": [[{"ctl": "both"}, "#ff0000"]], "else": "#000000"}
    check d.clear_switch(3).refused == @["Switch 4"]

  test "clearing takes it out of the document":
    let o = bridge().clear_switch(4)
    check o.refused.len == 0
    check o.doc.find_switch(4) == nil
    compiles o.doc
    check bridge().clear_switch(9).doc == bridge()

  test "names and lists in words":
    check in_words(@["a"]) == "a"
    check in_words(@["a", "b", "c"]) == "a, b and c"
    let d = parse_file(Root / "dsl/examples/demo-pedal.json")
    let id = d["controls"][0]{"id"}.get_str
    let n = d["controls"][0]["index"].get_int
    check id == "sw" & $n
    check switch_title(d.find_switch(n), n) == "Switch " & $n    # not "Sw1"
    check switch_title(%*{"id": "looper"}, 3) == "Looper"

suite "where new things go":
  proc songs(): JsonNode = parse_file(Root / "dsl/examples/snapshot-groups.json")
  proc contents(d: JsonNode, gid: string): seq[string] =
    d.find_group(gid)["contains"].get_elems.map_it(it.get_str)

  test "a snapshots group holds its effects before its groups":
    check songs().effects_first(songs().contents("songs")) == @["delay", "amps", "drives"]
    let d = songs().move_group("amps", "songs", "drives").doc   # any edit tidies
    check d.contents("songs") == @["delay", "amps", "drives"]
    compiles d

  test "a group's + puts the new one right after it":
    var r = songs().add_group("Group 4")
    var d = r.doc.move_group(r.id, "songs", r.doc.item_after("songs", "amps")).doc
    check d.contents("songs") == @["delay", "amps", "group_4", "drives"]
    r = songs().add_group("Group 4")
    d = r.doc.move_group(r.id, "songs", r.doc.item_after("songs", "drives")).doc
    check d.contents("songs") == @["delay", "amps", "drives", "group_4"]
    compiles d

  test "an effect's + puts the new one right after it, before the groups":
    let s = songs().move_group("amps", "songs", "drives").doc
    let r = s.add_effect("Effect 9", "songs", s.item_after("songs", "delay"))
    check r.doc.contents("songs") == @["delay", "effect_9", "amps", "drives"]
    compiles r.doc

  test "along the rig, a group's + puts the new one right after it":
    let r = songs().add_group("Group 4")
    let d = r.doc.move_group(r.id, "", r.doc.item_after("", "amps")).doc
    let ids = d["groups"].get_elems.map_it(it["id"].get_str)
    check ids.find("group_4") == ids.find("amps") + 1

suite "steps in words":
  test "the demo pedal reads as sentences":
    let d = demo()
    proc said(n: int, ev = "press"): seq[string] =
      d.step_lines(d.find_switch(n)["on"][ev]).map_it(repeat("  ", it.depth) & it.text)
    check said(1) == @["Flip Reverb"]
    check said(3)[0].starts_with("Pick ")
    check said(5)[0].starts_with("Next ")
    check said(10)[0] == "Flip " & d.memory_name("b10_on")
    check said(10)[1].starts_with("If ")
    check said(10)[2].starts_with("  Apply the scene")
    check said(10)[3] == "Otherwise:"
    check d.light_rule(d.find_switch(1)) == @[("FFFFFF", "while Reverb is on"), ("202020", "otherwise")]

  test "snapshots read by name":
    let d = parse_file(Root / "dsl/examples/snapshot-groups.json")
    check d.step_lines(d.find_switch(1)["on"]["press"])[0].text == "Go to Verse in Song"
    check d.step_lines(d.find_switch(3)["on"]["press"])[0].text == "Next snapshot in Song"

suite "editing steps":
  proc bridge(): JsonNode = parse_file(Root / "dsl/examples/bridge-demo.json")
  proc pedal(): JsonNode =
    ## A pedal with Reverb, a DAW, and standard switch 7 turning Reverb on and off.
    var (d, _) = fresh().add_effect("Reverb")
    d = d.add_gear("DAW").doc
    d.set_up_switch(7).update_switch(7, %*{"effect": "reverb"})

  proc same_job(a, b: JsonNode): bool =
    ## The same switch in practice: what a disabled switch would send and an
    ## unlit light's colours don't count.
    proc norm(c: JsonNode): JsonNode =
      result = c.copy
      if c{"feedback_mode"}.get_str == "disabled":
        for k in ["on_color", "off_color"]: result.delete k
      if c{"mode"}.get_str == "disabled":
        for k in ["on_actions", "off_actions"]:
          if result{k} != nil: result.delete k
        if c{"feedback_mode"}.get_str != "midi" and result{"effect"} != nil: result.delete "effect"
    norm(a) == norm(b)

  test "every standard shape survives the trip to steps and back":
    for mode in ["toggle", "momentary", "disabled"]:
      for fb in ["auto", "midi", "disabled"]:
        for extra in [false, true]:
          var d = pedal().update_switch(7, %*{"mode": mode, "feedback_mode": fb,
                                              "on_color": 5, "off_color": 9})
          if extra:
            d = d.update_switch(7, %*{"on_actions": [{"ref": "daw", "action": "go"}],
                                      "off_actions": [{"ref": "reverb", "action": "on"}]})
          let stepped = d.as_steps(7).doc
          let s = stepped.find_switch(7)
          check not s.is_standard_switch
          compiles stepped
          var back = stepped.copy
          back.settle_for_test(7)
          check same_job(back.find_switch(7), d.find_switch(7))
          check back["state"] == d["state"]

  test "a step makes it steps; taking it out makes it standard again":
    let d = pedal()
    let o = d.add_step(7, at("press"), Job(kind: "flip", effect: "reverb"))
    check o.refused.len == 0
    let s = o.doc.find_switch(7)
    check not s.is_standard_switch
    let items = o.doc.step_items(s, s["on"]["press"])
    check items.map_it(it.kind) == @["self_toggle", "flip"]
    check items[0].text == "Toggle on and off, turning Reverb on and off"
    check items[1].text == "Flip Reverb"
    compiles o.doc
    let back = o.doc.remove_step(7, at("press"), items[1].start, items[1].count).doc
    check back == d

  test "moving and replacing steps":
    var d = pedal()
    d = d.add_step(7, at("press"), Job(kind: "turn_on", effect: "reverb")).doc
    d = d.add_step(7, at("press"), Job(kind: "send", midi: %*{"type": "pc", "program": 3})).doc
    var s = d.find_switch(7)
    check d.step_items(s, s["on"]["press"]).map_it(it.kind) == @["self_toggle", "turn_on", "send"]
    d = d.move_step(7, at("press"), 2, -1).doc
    s = d.find_switch(7)
    let items = d.step_items(s, s["on"]["press"])
    check items.map_it(it.kind) == @["self_toggle", "send", "turn_on"]
    d = d.replace_step(7, at("press"), items[2].start, items[2].count, Job(kind: "turn_off", effect: "reverb")).doc
    s = d.find_switch(7)
    check d.step_items(s, s["on"]["press"])[2].text == "Turn Reverb off"
    compiles d

  test "a new when…, and taking it away":
    var d = pedal().add_step(7, at("release"), Job(kind: "flip", effect: "reverb")).doc
    check d.find_switch(7)["on"].keys_list == @["press", "release"]
    compiles d
    d = d.remove_event(7, "release").doc
    check d.find_switch(7).is_standard_switch

  test "not while others read it as a standard switch":
    let o = bridge().add_step(1, at("press"), Job(kind: "send", midi: %*{"type": "pc", "program": 1}))
    check o.refused == @["Switch 3", "Switch 4"]

  test "the light as a rule":
    var d = pedal().add_step(7, at("press"), Job(kind: "flip", effect: "reverb")).doc
    let (simple, r) = d.light_of(d.find_switch(7))
    check simple and r.follows == "self" and r.on_hex == palette_hex(2) and r.off_hex == palette_hex(1)
    d = d.set_light(7, LightRule(follows: "reverb", on_hex: palette_hex(4), off_hex: palette_hex(1)))
    let (simple2, r2) = d.light_of(d.find_switch(7))
    check simple2 and r2.follows == "reverb" and palette_index(r2.on_hex) == 4
    compiles d
    d = d.set_light(7, LightRule(follows: "always", on_hex: palette_hex(5)))
    check d.find_switch(7)["color"] == %palette_hex(5)
    compiles d

  test "a colour for each mode":
    let d = demo()
    let (simple, r) = d.light_of(d.find_switch(5))
    check simple and r.follows == "mem:sel"
    check r.cases == @[("clear", "000000"), ("blue", "0000FF"), ("purple", "800080"), ("white", "FFFFFF")]
    var cases = r.cases
    cases[1] = ("blue", palette_hex(9))
    let d2 = d.set_light(5, LightRule(follows: "mem:sel", off_hex: r.off_hex, cases: cases))
    check d2.find_switch(5)["color"]["cases"]["blue"] == %palette_hex(9)
    check d2.find_switch(5)["color"]["cases"]["white"] == %"FFFFFF"
    compiles d2
    check d.light_subjects(d.find_switch(5)).any_it(it[0] == "mem:sel")

  test "the demo's switches fold into items":
    let d = demo()
    for c in d["controls"]:
      let on = c{"on"}
      if on == nil: continue
      for ev, h in on:
        if h.kind == JArray:
          for it in d.step_items(c, h): check it.text != ""

suite "if, after and conditions":
  proc pedal(): JsonNode =
    var (d, _) = fresh().add_effect("Reverb")
    d.set_up_switch(7)

  test "an if with steps inside, and its condition":
    var d = pedal().add_step(7, at("press"), Job(kind: "if", cond: %*{"get": "reverb_on"})).doc
    let s0 = d.find_switch(7)
    let items = d.step_items(s0, s0["on"]["press"])
    check items[^1].kind == "if"
    check items[^1].text == "If Reverb is on"
    let w = at("press").inside(items[^1].start, "then")
    d = d.add_step(7, w, Job(kind: "send", midi: %*{"type": "pc", "program": 2})).doc
    d = d.add_step(7, at("press").inside(items[^1].start, "else"), Job(kind: "flip", effect: "reverb")).doc
    compiles d
    let s = d.find_switch(7)
    check d.cond_of(s, s["on"]["press"][items[^1].start]["cond"]) == (true, "fx:reverb", "on")
    let off = d.make_cond(s, "fx:reverb", "off")
    check off == %*{"not": {"get": "reverb_on"}}
    d = d.set_step_field(7, at("press"), items[^1].start, "cond", off).doc
    let s2 = d.find_switch(7)
    check d.step_items(s2, s2["on"]["press"])[^1].text == "If Reverb is off"
    compiles d

  test "after a delay":
    var d = pedal().add_step(7, at("hold"), Job(kind: "after", ms: 500)).doc
    let s = d.find_switch(7)
    check s["on"]["hold"][0]["timer"].get_str == "sw7_wait1"
    d = d.add_step(7, at("hold").inside(0, "do"), Job(kind: "turn_off", effect: "reverb")).doc
    compiles d
    d = d.set_step_field(7, at("hold"), 0, "ms", %1500).doc
    let s2 = d.find_switch(7)
    check d.step_items(s2, s2["on"]["hold"])[0].text == "After 1500 ms"

  test "conditions on memories with modes":
    let d = demo()
    let c = d.find_switch(10)
    check d.cond_of(c, %*{"eq": [{"get": "sel"}, "blue"]}) == (true, "mem:sel", "blue")
    check d.subject_values("mem:sel").map_it(it[0]) == @["clear", "blue", "purple", "white"]
    check ("mem:sel", "The choice on Switch 5") in d.cond_subjects(c) or
          d.cond_subjects(c).any_it(it[0] == "mem:sel")

  test "the demo's scene switch reads as one job":
    let d = demo()
    let c = d.find_switch(10)
    let items = d.step_items(c, c["on"]["press"])
    check items.len == 1
    check items[0].kind == "scene_toggle"
    echo "    ", items[0].text

suite "a standard switch's extra messages":
  test "added, changed and taken out; it stays standard and compiles":
    var d = fresh().set_up_switch(3)
    d = d.update_switch(3, %*{"on_messages": [{"type": "pc", "channel": 2, "data1": 5, "data2": 0}]})
    check d.find_switch(3).is_standard_switch
    check d.find_switch(3)["on_messages"].len == 1
    compiles d
    d = d.update_switch(3, %*{"on_messages": nil})
    check d.find_switch(3){"on_messages"} == nil

suite "the encoder and the expression pedals":
  test "set up, edited and taken out, and they compile":
    var d = fresh().set_up_control("encoder").set_up_control("expression", 2)
    check d.find_control("encoder").is_standard_control
    check d.find_control("expression", 2)["index"].get_int == 2
    compiles d
    d = d.update_control("encoder", 1, %*{"mode": "relative", "min": 90, "max": 10, "init": 200,
                                          "push": {"send_mode": "toggle", "cc": 300}})
    let e = d.find_control("encoder")
    check e["mode"].get_str == "relative"
    check e["max"].get_int == 90 and e["init"].get_int == 90
    check e["push"]["send_mode"].get_str == "toggle" and e["push"]["cc"].get_int == 127
    let d2 = fresh().set_up_control("encoder").update_control("encoder", 1, %*{"push": {"send_mode": "momentary"}})
    let enc = d2.find_control("encoder")
    check enc["push"]["cc"].get_int notin [0, enc["cc"].get_int]
    check d2.set_up_control("expression", 1).find_control("expression", 1)["cc"].get_int notin
          [enc["cc"].get_int, enc["push"]["cc"].get_int]
    check e["push"]["name"].get_str == "Encoder push"
    compiles d
    d = d.update_control("expression", 2, %*{"mode": "toggle", "feedback_mode": "midi"})
    compiles d
    d = d.clear_control("expression", 2).doc
    check d.find_control("expression", 2) == nil

suite "reacting to MIDI and to other switches":
  proc pedal(): JsonNode =
    var (d, _) = fresh().add_effect("Reverb")
    d.set_up_switch(7).set_up_switch(2)

  test "a CC case and a switch case, with steps":
    var d = pedal().add_case(7, "cc", 40).doc
    d = d.add_step(7, at("cc", 0), Job(kind: "turn_on", effect: "reverb")).doc
    d = d.add_case(7, "switch", 2).doc
    d = d.add_step(7, at("switch", 0), Job(kind: "flip", effect: "reverb")).doc
    compiles d
    d = d.set_case_match(7, "cc", 0, 41).doc
    check d.find_switch(7)["on"]["cc"][0]["match"].get_int == 41
    d = d.remove_case(7, "cc", 0).doc
    check d.find_switch(7)["on"]{"cc"} == nil
    compiles d

  test "a converted switch that follows its CC reads plainly":
    let d = pedal().update_switch(7, %*{"feedback_mode": "midi", "effect": "reverb"}).add_step(7, at("press"),
              Job(kind: "flip", effect: "reverb")).doc
    let c = d.find_switch(7)
    check d.step_items(c, c["on"]["cc"][0]["do"])[0].text == "Count as on from 64 up, off below"

suite "a switch's label":
  test "the scene selector's label by mode, edited, then fixed, then gone":
    let d = demo()
    let (simple, r) = d.label_of(d.find_switch(5))
    check simple and r.follows == "mem:sel" and r.cases[1] == ("blue", "SEL: blue")
    var x = r
    x.cases[1] = ("blue", "BLUE")
    var d2 = d.set_label(5, x)
    check d2.find_switch(5)["label"]["cases"]["blue"] == %"BLUE"
    compiles d2
    d2 = d2.set_label(5, LabelRule(follows: "fixed", text: "Scene"))
    check d2.find_switch(5)["label"] == %"Scene"
    d2 = d2.set_label(5, LabelRule(follows: "name"))
    check d2.find_switch(5){"label"} == nil
    compiles d2
    check not d.label_of(d.find_switch(10))[0]      # a concat: shown as words

suite "memories":
  proc pedal(): JsonNode =
    var (d, _) = fresh().add_effect("Reverb")
    d.set_up_switch(7)

  test "a memory with modes: stepped through, renamed, modes renamed and added":
    var (d, m) = pedal().add_memory(true)
    d = d.add_step(7, at("press"), Job(kind: "mem_next", value: m)).doc
    d = d.add_step(7, at("press"), Job(kind: "if", cond: %*{"eq": [{"get": m}, "two"]})).doc
    let c0 = d.find_switch(7)
    check d.step_items(c0, c0["on"]["press"]).map_it(it.kind) == @["self_toggle", "mem_next", "if"]
    d = d.set_light(7, LightRule(follows: "mem:" & m, off_hex: "000000"))
    compiles d
    var id: string
    (d, id) = d.rename_memory(m, "Loop state")
    check id == "loop_state"
    check d.switch_memories(d.find_switch(7)) == @["loop_state"]
    let o = d.set_modes("loop_state", @["Recording", "Two", "Playing"])
    check o.refused.len == 0
    d = o.doc
    check d.mode_values("loop_state") == @["recording", "two", "playing"]
    check d.find_switch(7)["color"]["cases"].keys_list == @["recording", "two"]
    compiles d
    check d.set_modes("loop_state", @["Recording"]).refused.len == 1   # "two" is tested by the if
    let o2 = d.set_modes("loop_state", @["Rec", "Two"])
    check o2.refused.len == 0
    check o2.doc.find_switch(7)["color"]["cases"].keys_list == @["rec", "two"]
    compiles o2.doc

  test "an on/off memory: flipped and set":
    var (d, m) = pedal().add_memory(false)
    d = d.add_step(7, at("press"), Job(kind: "mem_flip", value: m)).doc
    d = d.add_step(7, at("release"), Job(kind: "mem_set", value: m, group: "off")).doc
    let c = d.find_switch(7)
    check d.step_items(c, c["on"]["release"])[0].kind == "mem_set"
    compiles d

suite "every example reads in the panel":
  test "items, lights, labels, conditions and memories, without errors":
    for (name, d) in examples():
      for c in d{"controls"}.get_elems:
        if c{"kind"}.get_str("switch") != "switch": continue
        discard d.light_of(c)
        discard d.label_of(c)
        discard d.switch_memories(c)
        discard c.advanced_reasons
        for ev, h in c{"on"}.obj:
          let lists = if ev in ["cc", "pc", "note", "switch"]: h.get_elems.map_it(it{"do"}) else: @[h]
          for xs in lists:
            for it in d.step_items(c, xs):
              check it.text != ""
              if it.kind == "if": discard d.cond_of(c, xs[it.start]{"cond"})

suite "tap and hold":
  test "tapped does one thing, held another":
    var (d, _) = fresh().add_effect("Reverb")
    (d, _) = d.add_effect("Delay")
    d = d.set_up_switch(7)
    d = d.add_tap(7).doc
    check d.find_switch(7).has_tap
    d = d.add_step(7, tap_list(), Job(kind: "flip", effect: "reverb")).doc
    d = d.add_step(7, at("hold"), Job(kind: "flip", effect: "delay")).doc
    check d.find_switch(7).has_tap
    compiles d
    check d.add_tap(7).refused.len == 1

  test "an effect on while held down":
    var (d, _) = fresh().add_effect("Wah")
    d = d.set_up_switch(4).add_momentary(4, "wah").doc
    let c = d.find_switch(4)
    check d.step_items(c, c["on"]["press"])[^1].kind == "turn_on"
    check d.step_items(c, c["on"]["release"])[0].kind == "turn_off"
    compiles d

  test "an advanced encoder's steps are edited like a switch's":
    var (d, _) = fresh().add_effect("Reverb")
    d["controls"].add %*{"id": "knob", "kind": "encoder", "on": {"click": []}}
    d = d.add_step(EncoderN, at("click"), Job(kind: "flip", effect: "reverb")).doc
    let c = d.find_control("encoder")
    check d.step_items(c, c["on"]["click"])[0].text == "Flip Reverb"
    compiles d

  test "an advanced pedal sends where it is":
    var d = fresh()
    d["controls"].add %*{"id": "exp1", "kind": "expression", "index": 1, "on": {"change": []}}
    d = d.add_step(EncoderN + 1, at("change"), Job(kind: "send",
          midi: %*{"type": "cc", "cc": 11, "value": {"input": "position"}})).doc
    compiles d

suite "gear and actions":
  test "gear has actions; a switch uses them; one in use can't be taken away":
    var (d, daw) = fresh().add_gear("DAW")
    check d["bindings"][daw].is_gear
    let (d2, stop) = d.add_action(daw, "Stop")
    d = d2.update_action(daw, 1, %*{"midi": {"type": "note"}})
    check d["bindings"][daw]["actions"][1]["midi"]["velocity"].get_int == 127
    d = d.update_action(daw, 0, %*{"name": "Play", "midi": {"number": 115}})
    check d.action_name(%*{"ref": daw, "action": "go"}) == "Play on DAW"
    d = d.set_up_switch(1).update_switch(1, %*{"mode": "momentary", "on_actions": [{"ref": daw, "action": stop}]})
    check d.find_switch(1).is_standard_switch
    compiles d
    check d.remove_action(daw, 1).refused == @["Switch 1"]
    check d.remove_effect(daw).refused == @["Switch 1"]
    check d.remove_action(daw, 0).refused.len == 0
    check d.all_actions.map_it(it.name) == @["Play on DAW", "Stop on DAW"]

  test "an effect someone's switch turns on can't be deleted":
    var (d, id) = fresh().add_effect("Drive")
    d = d.set_up_switch(2).update_switch(2, %*{"effect": id})
    check d.remove_effect(id).refused == @["Switch 2"]

  test "opening a document with numbers gives each its thing":
    let d = adopt_messages(%*{"controls": [
      {"kind": "switch", "index": 1, "name": "Drive", "mode": "toggle", "channel": "default", "cc": 20,
       "on_messages": [{"type": "cc", "channel": 1, "data1": 64, "data2": 127}]}]})
    let c = d.find_switch(1)
    check c["effect"].get_str == "drive" and d["bindings"]["drive"]["name"].get_str == "Drive"
    check d.action_name(c["on_actions"][0]) == "CC 64 = 127 on Other MIDI"
    compiles d

suite "lines between the pedal and the rig":
  proc link(d: JsonNode, ctl, target: string): Link =
    for l in d.links:
      if l.control == ctl and l.target == target: return l
    check false

  test "the demo: effects, an amp, a shared choice, the scenes and the pedals":
    let d = adopt_scenes(demo())
    let sw1 = d.link("switch:1", "effect:reverb")
    check sw1.acts
    check d.link_text(sw1) == "press: turns it on and off · hold: opens its params · light follows it"
    check d.link_text(d.link("switch:3", "effect:amp_champ")).starts_with("press: picks it")
    # Switch 5 sets the choice; Switch 10 follows it and applies what it names.
    check d.link("switch:5", "mem:sel").acts
    check not d.link("switch:10", "mem:sel").acts
    let snaps = d.link("switch:10", "group:snapshots")
    check snaps.acts
    check d.link_text(snaps) == "press: applies or clears the chosen one"
    check d.link_text(d.link("expression:1", "effect:wah")) == "press: turns it on and off"
    check d.link_text(d.link("expression:2", "effect:wah")) == "move: sets its position"
    check d.link_users("effect:wah") == @["Pedal 1", "Pedal 2"]

  test "a standard switch acts on its effect and actions, and its light follows the effect":
    var (d, id) = fresh().add_effect("Reverb")
    d = d.add_gear("DAW").doc
    d = d.set_up_switch(1)
    check d.links.len == 0     # controlling nothing yet
    d = d.update_switch(1, %*{"effect": id, "feedback_mode": "midi",
                              "on_actions": [{"ref": "daw", "action": "go"}]})
    let l = d.link("switch:1", "effect:" & id)
    check l.acts
    check d.link_text(l) == "press: turns it on and off · light follows it"
    check d.link_text(d.link("switch:1", "effect:daw")) == "press: Go"
    check d.link_users("effect:daw") == @["Switch 1"]
    compiles d

  test "a light that only follows an effect points at the switch":
    var (d, id) = fresh().add_effect("Delay")
    d = d.set_up_switch(1).as_steps(1).doc
    d = d.set_up_switch(2).as_steps(2).doc
    d = d.add_step(1, at("press"), Job(kind: "flip", effect: id)).doc
    d = d.set_light(2, LightRule(follows: id, on_hex: "FF0000", off_hex: "000000"))
    check d.link("switch:1", "effect:" & id).acts
    let l2 = d.link("switch:2", "effect:" & id)
    check not l2.acts
    check d.link_text(l2) == "light follows it"
    compiles d

  test "snapshots: going to one, and stepping through them":
    var d: JsonNode
    for (name, x) in examples():
      if name == "snapshot-groups": d = adopt_scenes(x)
    check d.link_text(d.link("switch:1", "scene:verse")).starts_with("press: goes to it")
    check d.link_text(d.link("switch:3", "group:songs")) == "press: steps through it"

  test "every example links without errors":
    for (name, d0) in examples():
      let d = adopt_scenes(d0)
      for l in d.links:
        check l.target != ""
        check d.link_text(l) != ""
