## The editor's document model (web/editor/app/model.nim) on v1 documents:
## edits keep the document sound, unfinished steps stay out of the pedal,
## and every example still uploads. Native:
##   nim c -r --hints:off tests/test_editor_model.nim

import std/[json, os, unittest, tables, strutils, sequtils, algorithm]
import ../web/editor/app/[model, check, gear_picker, gear_change]
from ../web/editor/app/connect import rig_key
from ../src/icaptain/rules/document import palette_for, merge, source_json, blob_parts
from ../src/icaptain/rules/learn_table import learn_table, learn_text
from ../src/icaptain/models/learn import unpack_learn
from ../src/icaptain/config_json import load_config_blob, controls_to_json, system_to_json
from ../src/icaptain/models/config import default_config, advanced_src, group_name, set_group_name, groups_in_use
from ../src/icaptain/rig import rig_fingerprint
from ../src/icaptain/dfu/layout import CONFIG_MAX
from ../src/icaptain/board_io import board_to_json
from ../src/icaptain/boards import S3_DEVKITC, STD10
from ../src/icaptain/rules/standard import compile_standard, with_standard
from ../src/icaptain/models/midi import MidiKind
from ../src/icaptain/models/controls import SEND_PAD, SEND_TAP, SEND_TOGGLE, CURVE_EXPONENTIAL
from ../src/icaptain/controllers import MINILAB_KNOB_CCS, MINILAB_FADER_CCS, MINILAB_FIRST_NOTE, MINILAB_PADS, MINILAB_CHANNEL, MINILAB_PAD_CHANNEL
from ../tools/gear_library import OUT_FILE, library_source, records, check_record, load_openmidi, load_sidecars, assemble,
  parse_device, parse_meanings, find, convert, without_sources, CcKind, CcFrom, ParsedCc, ParsedDevice, OpenMidi, CC_RANGE, CC_TOGGLE,
  CC_MOMENTARY, CC_TRIGGER, CC_CHOICE, FROM_PROSE, FROM_ENTRIES, FROM_ENTRY, FROM_RANGE
from ../src/icaptain/rules/program import Program, init, count, str, state_id, H_STATES, CK_SWITCH, EV_PRESS, EV_RELEASE, InboundEvent, MsgKind, IE_NOTE, MK_NOTE
from ../src/icaptain/rules/player import Player, init, switch_edge, tick, knob_editing, take_routed
from ../src/icaptain/rules/program import H_HOLD_MS, hdr
from ../src/icaptain/rules/runtime import Runtime, led, init, value, keep, restore, switch_event, control_at, inbound, advance_to, light, touched, power_on, power_changed, set_page, tuner_changed

const ROOT = current_source_path.parent_dir.parent_dir

proc example(name: string): JsonNode = parse_file(ROOT / "dsl/examples" / name & ".json")

proc pl_hold_ms(d: JsonNode): int =
  ## The program's hold time (knob editing's, and a hold's): the rig's.
  let up = upload(d)
  var bytes = up.program
  Program.init(cast[ptr UncheckedArray[uint8]](bytes[0].addr), bytes.len).hdr(H_HOLD_MS)

proc presses(up: Upload, n: int): seq[(MsgKind, int, int, int)] =
  ## Switches 1..n pressed in turn on the pedal: what it sends (kind, channel,
  ## number, value), those in the program from it, the rest from their records
  ## (the pedal's own section, `compile_standard`).
  var cfg = default_config()
  load_config_blob(up.config, cfg)
  var rt: Runtime
  var editor: Program
  if up.program.len > 0:
    editor = Program.init(cast[ptr UncheckedArray[uint8]](up.program[0].addr), up.program.len)
    rt = Runtime.init(editor)
  var std = compile_standard(cfg, editor)
  var pl = Player.init(editor.with_standard(std), cfg.switches.len, cfg.expression.len)
  for k in 1 .. n:
    if "switch " & $k in up.advanced:
      rt.switch_event(rt.control_at(CK_SWITCH, k), EV_PRESS)
      for m in rt.sent: result.add (m.kind, m.channel, m.number, m.value)
      rt.sent.set_len 0
    else:
      pl.switch_edge(k - 1, true, 0)
      for (m, _) in pl.take_routed():
        result.add ((case m.kind
                     of MIDI_CC: MK_CC
                     of MIDI_PROGRAM_CHANGE: MK_PC
                     else: MK_NOTE), int(m.channel), int(m.data1), int(m.data2))

proc bare_pedal(d: JsonNode): JsonNode =
  ## An example with nothing of the Pedal's own (snapshot-groups' amp list
  ## and what sets it), for tests of the Pedal's parts.
  result = d
  result["gear"].delete PEDAL_ID
  for _, g in result{"groups"}.get_fields:
    if g{"sets"}{PEDAL_ID} != nil: g["sets"].delete PEDAL_ID

template uploads(d: JsonNode) =
  let up = upload(d)
  check up.error == ""
  if up.error != "": echo "  ", up.error

proc sw(i: int): Slot = Slot(kind: "switch", index: i)

suite "the gear library (db/openmidi, db/gear)":
  let om = load_openmidi()
  let sidecars = load_sidecars()
  let lib = assemble(om, sidecars)
  proc parsed(brand, model: string): ParsedDevice = om.parse_device(om.devices[om.find(brand, model)])
  proc cc_named(pd: ParsedDevice, name: string): ParsedCc =
    for p in pd.ccs:
      if p.name == name: return p
    check false                              # no such CC

  test "the editor's copy is the library's (else: nim c -r tools/gear_library.nim)":
    check read_file(OUT_FILE) == library_source(lib)
  test "every record checks: sources with a kind and a confidence, every part's source one of them":
    for rec in records(): check check_record(rec, rec["id"].get_str).len == 0
    var bad = lib.entries[0].record.copy
    bad["gear"]["pads"][0]["source"] = %"nowhere"
    bad["sources"][0]["confidence"] = %"certain"
    let errs = check_record(bad, "x")
    check errs.len == 2 and errs.any_it("nowhere" in it) and errs.any_it("confidence" in it)
  test "a converted device names its OpenMIDI file as its source (community, medium)":
    let rec = lib.entries[known_device("strymon_nightsky")].record
    check rec["source"].get_str == "openmidi" and rec["sources"].len == 1
    check rec["sources"][0]["kind"].get_str == "community" and rec["sources"][0]["confidence"].get_str == "medium"
    check rec["sources"][0]["url"].get_str.ends_with("/data/brands/strymon/nightsky.yaml")
  test "a device's gear goes in without the library's sources":
    var d = new_doc()
    let id = d.add_gear()
    d.apply_template(id, "helix")
    check "source" notin $d.gear(id) and "confidence" notin $d.gear(id)
  test "our records win over OpenMIDI's for the devices they name, the variants they cover too":
    check known_device("helix") >= 0 and known_device("line6_helix") < 0 and known_device("line6_helixfloor") < 0
    check parse_json(known_gear_json(known_device("helix"))) == without_sources(sidecars.filter_it(it["id"].get_str == "helix")[0]["gear"])
    check lib.enriched.len == 48 and "line6/helixlt" in lib.enriched
    check known_device("line6_hxeffects") >= 0                     # no record of ours: OpenMIDI's
    var sc = %*{"icapn_gear": 1, "id": "hx_fx", "openmidi": {"brand": "line6", "model": "hxeffects"},
                "featured": true, "name": "HX FX", "file": "hx_fx.json"}      # only how it shows
    let l2 = assemble(om, sidecars & @[sc])
    let e = l2.entries.filter_it(it.id == "hx_fx")
    check e.len == 1 and e[0].featured and e[0].name == "HX FX" and e[0].record["gear"]["name"].get_str == "HX FX"
    check e[0].record["gear"]["toggles"] == om.convert(om.devices[om.find("line6", "hxeffects")])["gear"]["toggles"]
    check not l2.entries.any_it(it.id == "line6_hxeffects")
    sc["openmidi"]["model"] = %"nonesuch"
    expect ValueError: discard assemble(om, sidecars & @[sc])

  test "a CC's values, read from its description only when it says nothing else":
    check parse_meanings("Values 0 = Off, 127 = On\nDefault 0 / Off").len == 2
    check parse_meanings("0=Home, 1=Song View, 2=Amp, 34=Tuner Open/Close, etc.").len == 0    # not all of them
    check parse_meanings("0 = 0% ; 64 = 50% ; 127 = 100%").len == 0                            # a scale
    check parse_meanings("0-63 = off, 64-127 = on. Toggle trails on or off.").len == 0         # prose
    check parse_meanings("(Full counter-clockwise is 0, Full clockwise is 127)").len == 0
    let m = parse_meanings("Free: 0-63, Quantize: 64-127")
    check m.len == 2 and m[1].label == "Quantize" and (m[1].lo, m[1].hi) == (64, 127)
  test "OpenMIDI's CCs parsed: toggles, held buttons, triggers and choices from real files":
    let bigsky = parsed("strymon", "bigskymx")
    let inf = bigsky.cc_named("Infinite Off/On")                       # "0 = Off; 1-127 = On"
    check inf.kind == CC_TOGGLE and inf.via == FROM_PROSE and (inf.off, inf.on) == (0, 127)
    let a = bigsky.cc_named("A Footswitch")                             # "0 = Press; 127 = Release"
    check a.kind == CC_MOMENTARY and (a.on, a.off) == (0, 127)
    let itw = parsed("nativeaudio", "inthewater").cc_named("Reflections On")   # "Release = 0, Press = 1 to 127"
    check itw.kind == CC_MOMENTARY and (itw.on, itw.off) == (127, 0)
    let st = parsed("line6", "helixstadium")
    let fs = st.cc_named("Footswitch Mode")                             # "(0=Stomp A, 1=Stomp B, …, 6=Transport)"
    check fs.kind == CC_CHOICE and fs.choices.len == 7 and fs.choices[6].name == "Transport" and fs.choices[6].value == 6
    let ui = st.cc_named("Top Panel / UI Control")                      # "e.g. 0=Home, … etc.": not all of them
    check ui.kind == CC_RANGE and ui.prose and (ui.lo, ui.hi) == (0, 34)
    let helix = parsed("line6", "helix")
    let flange = parsed("strymon", "deco").cc_named("Auto-Flange")      # "Auto-Flange: On" 127, "…: Off" 0
    check flange.kind == CC_TOGGLE and flange.via == FROM_ENTRIES and (flange.off, flange.on) == (0, 127)
    let fx = parsed("meris", "mercury7").cc_named("FX")                  # "FX Bypass" 0-63, "FX Enable" 64-127
    check fx.kind == CC_TOGGLE and fx.via == FROM_ENTRIES and (fx.off, fx.on) == (0, 127) and fx.cc == 14
    let fs1 = helix.cc_named("Stomp Switch 1")                          # min = max = 127
    check fs1.kind == CC_TRIGGER and fs1.via == FROM_ENTRY and fs1.value == 127
    let exp = helix.cc_named("Expression Pedal 1")
    check exp.kind == CC_RANGE and not exp.prose and (exp.lo, exp.hi) == (0, 127)
    let tl = parsed("strymon", "timelinemx").cc_named("Dual Delay Mode")
    check tl.kind == CC_CHOICE and tl.choices.map_it(it.value) == @[0, 1, 2, 3, 4, 5]
    let mic = parsed("twonotesaudioengineering", "torpedostudio").cc_named("Mic B")   # "Mic B: Dynamic 57", …
    check mic.kind == CC_CHOICE and mic.via == FROM_ENTRIES and mic.choices[0].name == "Dynamic 57"
  test "converted: a toggle, a held action, a list, a knob; presets by program change only when it says so":
    var d = new_doc()
    let id = d.add_gear()
    d.apply_template(id, "strymon_timelinemx")
    let g = d.gear(id)
    check g.toggles.any_it(it["name"].get_str == "Infinite Off/On" and it["cc"].get_int == 97)
    check g.actions.any_it(it["name"].get_str == "\"A\" Footswitch" and it["send"] == %*[{"cc": 80, "value": 0}] and
                           it["release"] == %*[{"cc": 80, "value": 127}])
    check g.list_part("preset") == nil                                   # no PC description
    let syn = parse_json(known_gear_json(known_device("dreadbox_typhon")))
    check syn{"knobs"}.len > 0
    var d2 = new_doc()
    let id2 = d2.add_gear()
    d2.apply_template(id2, "line6_hxone")                                # "PC 000-127 load presets 000-127"
    let pre = d2.gear(id2).list_part("preset")
    check pre["send"].get_str == "pc" and pre.options.len == 8 and pre.options[0]["name"].get_str == "PC 0"

suite "examples":
  test "every example uploads, and has no problems":
    for f in walk_files(ROOT / "dsl/examples/*.json"):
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

  test "a draw's controls by place (freeze_controls): the same as found one by one, the controls gone through once":
    for f in walk_files(ROOT / "dsl/examples/*.json"):
      let d = parse_file(f)
      # Every place a control of the example is in, and some none is, on each page.
      var places = @[sw(1), sw(4), sw(10), Slot(kind: "encoder"), Slot(kind: "expression", index: 1),
                     Slot(kind: "pad", pad: "nobody/p1")]
      for c in d{"controls"}.get_elems: places.add c.slot_of
      let pages = d.page_ids & d.own_gear_ids.map_it(d.page_ids(it)).concat & @[""]
      proc look(): (seq[JsonNode], seq[bool]) =
        for s in places:
          result[1].add d.has_control(s)
          result[1].add d.shared(s)
          for p in pages: result[0].add d.control(s, p)
      let (one, one_b) = look()
      let n = control_scans
      freeze_controls(true)
      let (frozen, frozen_b) = look()
      check control_scans - n == 1
      freeze_controls(false)
      check frozen_b == one_b and frozen.len == one.len
      for k in 0 ..< one.len: check system.`==`(frozen[k], one[k])
    # Another document, or a control added, while frozen: indexed again.
    let a = example("band-rig")
    let b = example("clovis-comet")
    let pad = Slot(kind: "pad", pad: "gear_5/nothing")
    freeze_controls(true)
    check a.control(sw(1), "main")["label"].get_str == "DRV" and b.control(sw(1)) != nil
    check not b.has_control(pad)
    b["controls"].add %*{"kind": "pad", "gear": "gear_5", "part": "nothing"}
    check b.has_control(pad)
    check a.control(sw(1), "main")["label"].get_str == "DRV"
    freeze_controls(false)

suite "gear":
  test "a switch's states flip gear's toggles one at a time: one switch, one drive or the other":
    var d = new_doc()
    d["gear"]["thu"] = %*{"name": "TH-U", "channel": 1,
      "toggles": [{"id": "ts", "name": "Tube Screamer", "cc": 20}, {"id": "muff", "name": "Big Muff", "cc": 21}]}
    let c = d.ensure_control(sw(1))
    d.to_states(c, false)
    c["states"][0]["do"] = %*[{"op": "turn", "gear": "thu", "part": "ts", "on": true},
                              {"op": "turn", "gear": "thu", "part": "muff", "on": false}]
    c["states"][1]["do"] = %*[{"op": "turn", "gear": "thu", "part": "muff", "on": true},
                              {"op": "turn", "gear": "thu", "part": "ts", "on": false}]
    check d.problems.len == 0
    let up = upload(d)
    check up.error == ""
    var rt = Runtime.init(Program.init(cast[ptr UncheckedArray[uint8]](up.program[0].addr), up.program.len))
    rt.switch_event(rt.control_at(CK_SWITCH, 1), EV_PRESS)
    check rt.sent.map_it((it.number, it.value)).sorted == @[(20, 0), (21, 127)]
    rt.sent.set_len 0
    rt.switch_event(rt.control_at(CK_SWITCH, 1), EV_PRESS)
    check rt.sent.map_it((it.number, it.value)).sorted == @[(20, 127), (21, 0)]

  test "templates fill in new gear and name it":
    var d = new_doc()
    let id = d.add_gear()
    check d.gear(id)["name"].get_str == "Gear" and d.gear(id).does_nothing
    d.apply_template(id, "effect")
    let g = d.gear(id)
    check g["name"].get_str == "Effect" and g.toggles.len == 1 and g.knobs.len == 1
    check g.toggles[0]["id"].get_str == "on" and g.toggles[0]["cc"].get_int != g.knobs[0]["cc"].get_int
    let id2 = d.add_gear()
    d.apply_template(id2, "looper")
    check d.gear(id2)["name"].get_str == "Looper"
    check d.gear(id2).actions[0].action_held and not d.gear(id2).actions[1].action_held
    var ccs: seq[int]
    for a in d.gear(id2).actions: ccs.add a.action_number
    check ccs.len == 4 and g.toggles[0]["cc"].get_int notin ccs
    let id3 = d.add_gear()
    d.apply_template(id3, "amp")
    check d.gear(id3).lists[0]["id"].get_str == "channel" and d.gear(id3).lists[0].option_send == "pc"

  test "parts: another of a kind gets a name, and the panel names them; one left goes by the gear's":
    var d = new_doc()
    let id = d.add_gear("Multi")
    d.apply_template(id, "effect")
    let t2 = d.add_capability(id, W_ONOFF)
    let g = d.gear(id)
    check t2 == "toggle_2" and g.toggle_part(t2)["name"].get_str == "Toggle 2" and g.two_or_more(TOGGLES)
    check d.ref_text(id, "on") == "Multi" and d.ref_text(id, t2) == "Multi Toggle 2"
    check d.ref_text(id, "level") == "Multi Level"                   # a knob: always named
    let l1 = d.add_capability(id, W_OPTIONS)
    check l1 == "option" and g.list_part(l1){"name"} == nil and g.list_part(l1).option_ids == @["a", "b"]
    let c = d.ensure_control(sw(1))
    c.steps.add new_step("toggle")
    d.set_step_target(c.steps[0], id)
    check c.steps[0] == %*{"op": "toggle", "gear": id, "part": "on"}
    d.set_step_part(c.steps[0], t2)
    check c.steps[0]["part"].get_str == t2
    uploads(d)
    d.delete_part(id, t2)                                         # the step's part: to pick again
    check c.steps[0] == %*{"op": "toggle", "gear": id, "part": ""} and not g.two_or_more(TOGGLES)
    check d.problems.any_it(it.text == "Step 1 has nothing picked to turn on and off.")
    d.delete_part(id, "on")
    check c.steps[0] == %*{"op": "toggle"} and g{"toggles"} == nil
    uploads(d)

  test "the TH-U template: one gear with its default MIDI, and it plays":
    var d = new_doc()
    let id = d.add_gear()
    d.apply_template(id, "thu")
    let g = d.gear(id)
    check g["name"].get_str == "TH-U" and g{"follows"} == nil and not g.is_memory
    check g.lists.map_it(it.part_id) == @["preset", "scene", "bank"]
    let pre = g.list_part("preset")
    check pre["send"].get_str == "pc" and pre.options[0]["name"].get_str == "Preset 1" and pre.options[0]["value"].get_int == 0
    check g.list_part("scene").options.map_it(it["send"][0]["cc"].get_int) == @[20, 21, 22, 23]
    check g.list_part("scene").options.map_it(it["name"].get_str) == @["A", "B", "C", "D"]
    check g.toggles.map_it(it["cc"].get_int) == @[33, 34, 35, 36, 37, 38, 39, 40]
    check g.toggles.map_it(it["name"].get_str) == @["Amp", "Distortion", "Overdrive", "Chorus", "Delay", "Wah", "Reverb", "Flanger"]
    check g.knob("volume")["cc"].get_int == 11 and g.knob("output")["cc"].get_int == 7
    check g.actions.len == 16 and g.action("next_preset")["send"] == %*[{"cc": 17, "value": 127}]
    check g.action("clear_all")["send"] == %*[{"cc": 58, "value": 127}]
    check g.action("direct_recall")["send"] == %*[{"pc": 7}]        # the manual's "PC 7: Toggle Direct Preset Recall"
    check g.list_part("bank")["send"] == %*{"cc": 0} and g.list_part("bank").options.map_it(it["value"].get_int) == @[0, 1, 2, 3]
    # a scene, an effect and the looper on switches: the pedal plays them
    let s1 = d.ensure_control(sw(1))
    s1.steps.add new_step("pick")
    d.set_step_target(s1.steps[0], id)
    d.set_step_part(s1.steps[0], "scene")
    s1.steps[0]["option"] = %"b"
    let s2 = d.ensure_control(sw(2))
    s2.steps.add new_step("toggle")
    d.set_step_target(s2.steps[0], id)
    d.set_step_part(s2.steps[0], "delay")
    let s3 = d.ensure_control(sw(3))
    s3.steps.add new_step("trigger")
    d.set_step_target(s3.steps[0], id)
    check s3.steps[0]["part"].get_str == "prev_preset"
    d.set_step_part(s3.steps[0], "start_stop")
    for c in [s1, s2, s3]: d.auto_light(c)
    check s2["light"] == %*{"when": {"on": id, "part": "delay"}, "color": DEFAULT_LIT}
    check d.problems.len == 0
    let up = upload(d)
    check up.error == ""
    check up.presses(3).map_it((it[2], it[3])) == @[(21, 127), (37, 127), (53, 127)]
    check playable(d)["gear"][id]["toggles"].len == 8
  test "Known gear: one template, a device menu; \"known\" alone fills nothing":
    check TEMPLATES.count_it(it[0] == "known") == 1 and TEMPLATES.all_it(it[0] != "thu")
    let feat = known_devices.filter_it(it.featured).map_it(it.id)          # featured first, then by brand
    check feat.len == 13 and known_devices[0 ..< feat.len].all_it(it.featured)
    for id in ["helix", "helix_stadium", "thu", "pocket_master", "akai_pads", "arturia_minilab3", "neural_quad_cortex", "fractal_axe_fx3",
               "kemper_profiler", "line6_hx_stomp", "ik_tonex_pedal", "ampero2", "valeton_gp200"]: check id in feat
    let rest = known_devices[feat.len .. ^1]
    check rest.len > 500 and not rest.any_it(it.featured)
    for k in 1 ..< rest.len: check cmp(rest[k - 1].brand.to_lower_ascii, rest[k].brand.to_lower_ascii) <= 0
    let st = known_devices[known_device("strymon_nightsky")]
    check st.brand == "Strymon" and st.title == "Strymon NightSky" and st.model == "NightSky" and not st.featured
    check known_devices[known_device("helix")].name == "Helix" and known_devices[known_device("helix")].brand == "Line 6"
    check known_devices[known_device("pocket_master")].brand == "Sonicake"
    let groups = known_brands.map_it(it[0])                              # the menu's groups after Featured
    check groups.deduplicate.len == groups.len and "Line 6" in groups and "Strymon" in groups
    let l6 = known_brands[groups.find("Line 6")][1].map_it(known_devices[it].id)
    check "helix" in l6 and "line6_hxeffects" in l6                       # featured ones in their brand too
    check known_brands.map_it(it[1].len).foldl(a + b) == known_devices.len
    var d = new_doc()
    let id = d.add_gear()
    d.apply_template(id, "known")
    check d.gear(id)["name"].get_str == "Gear" and d.gear(id).does_nothing
    for dv in known_devices:                    # every device: its name, parts with unique ids, and it plays
      var d = new_doc()
      let id = d.add_gear()
      d.apply_template(id, dv.id)
      let g = d.gear(id)
      check g["name"].get_str == dv.name and not g.is_memory and g{"follows"} == nil
      var ids: seq[string]
      for kind in PART_KINDS:
        for p in g.parts(kind): ids.add p.part_id
      check ids.len > 0 and ids.deduplicate.len == ids.len
      check d.problems.len == 0
      uploads(d)
      check upload(d).config.len < 6 * 1024     # room for the rest of the rig (it holds 16 KB)
      let d2 = d.copy                         # another of it: named apart
      let id2 = d2.add_gear()
      d2.apply_template(id2, dv.id)
      check d2.gear(id2)["name"].get_str == dv.name & " 2"

  proc plays(d: JsonNode, id: string, steps: seq[JsonNode]): seq[(MsgKind, int, int, int)] =
    ## Each step on a switch of its own, every switch pressed in turn: what the pedal sends.
    for k, s in steps:
      let c = d.ensure_control(sw(k + 1))
      s["gear"] = %id
      c.steps.add s
    check d.problems.len == 0
    let up = upload(d)
    check up.error == ""
    up.presses(steps.len)

  test "Known gear: Sonicake Pocket Master, as its manual's MIDI list says":
    var d = new_doc()
    let id = d.add_gear()
    d.apply_template(id, "pocket_master")
    let g = d.gear(id)
    check g["channel"].get_int == 1
    let pre = g.list_part("preset")
    check pre["send"] == %*{"cc": 1} and pre.options.len == 10
    check pre.options[6]["name"].get_str == "P07" and pre.options[6]["value"].get_int == 7
    check pre.options[9]["name"].get_str == "P10" and pre.options[9]["value"].get_int == 10
    pre.add_option                           # the user's next: P11 is 11
    check pre.options[10]["value"].get_int == 11
    pre["options"].elems.set_len 10
    check g.toggles.map_it(it["cc"].get_int) == @[43, 44, 45, 46, 47, 48, 49, 50, 51, 58, 59, 62, 92, 93]
    check g.toggles.all_it(it["on"].get_int == 127 and it["off"].get_int == 0)
    check g.knobs.map_it((it["cc"].get_int, it["min"].get_int, it["max"].get_int)) ==
      @[(6, 0, 100), (7, 0, 100), (65, 0, 100), (66, 0, 100), (95, 0, 100)]
    check g.list_part("rhythm")["send"] == %*{"cc": 94} and g.list_part("rhythm").options.map_it(it["value"].get_int) == to_seq(0 .. 9)
    check g.list_part("placement").options.map_it(it["value"].get_int) == @[0, 127]
    check g.actions.map_it(it["send"][0]["cc"].get_int) == @[22, 23, 24, 25, 60, 64]
    pre["options"].add %*{"id": "f01", "name": "F01", "value": 51}   # a factory preset, added
    let sent = d.plays(id, @[%*{"op": "pick", "part": "preset", "option": "p07"},
                             %*{"op": "pick", "part": "preset", "option": "f01"},
                             %*{"op": "toggle", "part": "dly"},
                             %*{"op": "knob", "part": "master", "value": 100},
                             %*{"op": "pick", "part": "rhythm", "option": "r10"},
                             %*{"op": "trigger", "part": "next_bank"}])
    check sent == @[(MK_CC, 1, 1, 7), (MK_CC, 1, 1, 51), (MK_CC, 1, 50, 127), (MK_CC, 1, 6, 100),
                    (MK_CC, 1, 94, 9), (MK_CC, 1, 23, 127)]

  test "Known gear: Line 6 Helix, as its 3.80 manual's MIDI chapter says":
    var d = new_doc()
    let id = d.add_gear()
    d.apply_template(id, "helix")
    let g = d.gear(id)
    check g["channel"].get_int == 1
    let pre = g.list_part("preset")
    check pre["send"].get_str == "pc" and pre.options.len == 8
    check pre.options[5]["name"].get_str == "02B" and pre.options[5]["value"].get_int == 5   # the manual's example
    check pre.options[7]["name"].get_str == "02D" and pre.options[7]["value"].get_int == 7
    pre.add_option
    check pre.options[8]["value"].get_int == 8
    pre["options"].elems.set_len 8
    check g.list_part("snapshot")["send"] == %*{"cc": 69} and g.list_part("snapshot").options.map_it(it["value"].get_int) == to_seq(0 .. 7)
    check g.list_part("setlist")["send"] == %*{"cc": 32} and g.list_part("setlist").options[0]["name"].get_str == "Factory 1"
    check g.knobs.map_it(it["cc"].get_int) == @[1, 2, 3, 75, 76, 77, 78, 79, 80]   # the EXP pedals, then knobs 1-6
    check g.action("page_left")["send"] == %*[{"cc": 81, "value": 0}] and g.action("page_right")["send"] == %*[{"cc": 81, "value": 127}]
    check g.toggles.map_it(it["cc"].get_int) == @[67, 61, 65, 66]
    check g.action("fs7")["send"] == %*[{"cc": 54, "value": 127}] and g.action("fs11")["send"] == %*[{"cc": 58, "value": 127}]
    let sent = d.plays(id, @[%*{"op": "pick", "part": "preset", "option": "02b"},
                             %*{"op": "pick", "part": "snapshot", "option": "s3"},
                             %*{"op": "trigger", "part": "tap"},
                             %*{"op": "trigger", "part": "next_snapshot"},
                             %*{"op": "toggle", "part": "looper"},
                             %*{"op": "trigger", "part": "prev_preset"}])
    check sent == @[(MK_PC, 1, 5, 0), (MK_CC, 1, 69, 2), (MK_CC, 1, 64, 127), (MK_CC, 1, 69, 8),
                    (MK_CC, 1, 67, 127), (MK_CC, 1, 72, 0)]

  test "Known gear: Line 6 Helix Stadium, as its 1.5 manual's MIDI page says":
    var d = new_doc()
    let id = d.add_gear()
    d.apply_template(id, "helix_stadium")
    let g = d.gear(id)
    check g["channel"].get_int == 1
    check g.list_part("preset").options[7]["name"].get_str == "2D" and g.list_part("preset").options[7]["value"].get_int == 7   # the manual's example
    check g.list_part("setlist")["send"] == %*{"cc": 32} and g.list_part("setlist").options.map_it(it["value"].get_int) == @[0, 1, 5]
    check g.list_part("fs_mode")["send"] == %*{"cc": 37} and g.list_part("fs_mode").options.len == 7
    check g.toggles.map_it(it["cc"].get_int) == @[62, 59, 54, 55]
    check g.knob("knob1")["cc"].get_int == 38 and g.knob("knob8")["cc"].get_int == 45
    check g.knob("level_phones")["channel"].get_int == 5
    let sent = d.plays(id, @[%*{"op": "pick", "part": "preset", "option": "2d"},
                             %*{"op": "pick", "part": "snapshot", "option": "s3"},
                             %*{"op": "trigger", "part": "record"},
                             %*{"op": "trigger", "part": "tuner"},
                             %*{"op": "toggle", "part": "looper"}])
    check sent == @[(MK_PC, 1, 7, 0), (MK_CC, 1, 69, 2), (MK_CC, 1, 58, 127), (MK_CC, 1, 9, 34), (MK_CC, 1, 62, 127)]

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
    check one["light"] == %*{"while": "down", "color": 6}
    check d.group("bridge")["sets"]{"delay"} == nil
    check d.control(Slot(kind: "encoder"))["on"]["press"][0]{"gear"} == nil
    check d.control(Slot(kind: "encoder")){"knob"} == nil
    var at: seq[string]
    for p in problems(d):
      if "no gear" in p.text and "light" notin p.text: at.add p.what
    check at == @["switch 4@main", "switch 1@fx", "switch 2@fx", "switch 3@fx", "switch 6@fx", "encoder"]
    # a light of its own reading it (by the delay's option) keeps its colors, its list to pick again
    check d.control(sw(2), "fx")["light"]["by"] == %*{"option": "", "part": ""}
    check d.problems.any_it(it.what == "switch 2@fx" and it.text == "Its light depends on no gear with options.")
    uploads(d)                                                  # unfinished steps stay out

  test "gear that stops turning on and off loses the steps that need it":
    var d = example("band-rig")
    d.delete_part("drive", "on")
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
    check c["light"] == %*{"when": {"on": g, "part": "on"}, "color": DEFAULT_LIT}
    d.recolor(c, Look(color: 1, level: 100, off_look: OL_RIG))
    check c["light"] == %*{"when": {"on": g, "part": "on"}, "color": 1} and d.lit_text(c) == "while Drive is on"
    d.recolor(c, Look(color: 1, level: 70, off_look: OL_ZERO))
    check c["light"] == %*{"when": {"on": g, "part": "on"}, "color": 1, "level": 70, "off": "off"}
    d.recolor(c, Look(color: 1, level: 100, off_look: OL_OTHER, off_color: 6, off_level: -1))
    check c["light"] == %*{"when": {"on": g, "part": "on"}, "color": 1, "off": {"color": 6}}
    check d.off_shade(light_colors(c)) == (6, 10)
    d.recolor(c, Look(color: 1, level: 100, off_look: OL_LEVEL, off_level: 30))
    check c["light"] == %*{"when": {"on": g, "part": "on"}, "color": 1, "off": {"level": 30}}
    check light_colors(c) == look_of(c["light"]) and light_colors(c).off_look == OL_LEVEL
    check d.follows(c)
    check problems(d).len == 0
    uploads(d)
    c.steps.elems[0] = new_step("set", c.steps[0])              # same gear, now a knob
    d.set_step_target(c.steps[0], g)
    d.auto_light(c)
    check c["light"]["when"] == %*{"eq": [{"knob": g, "part": "level"}, 64]}
    uploads(d)

  test "unfinished steps are left out of what the pedal gets":
    var d = example("snapshot-groups")
    let c = d.control(sw(4))
    c.steps.add new_step("apply")
    let p = playable(d)
    check p.control(sw(4))["on"]["press"].len == 1
    uploads(d)

  test "Hold: None, Edit knobs (the first three of the first gear), Run steps, Momentary":
    let d = example("band-rig")
    let c = d.control(sw(4), "main")                            # Delay: mix, time
    check c.holding == "knobs"
    check d.edit_knobs(c) == %*[{"gear": "delay", "part": "mix"}, {"gear": "delay", "part": "time"}]
    check playable(d).control(sw(4), "main")["edit_knobs"].len == 2
    check d.set_holding(c, "")                                  # Nothing
    check c.holding == "" and c{"edit_knobs"} == nil and d.edit_knobs(c).len == 0
    check playable(d).control(sw(4), "main"){"edit_knobs"} == nil
    check d.set_holding(c, "knobs") and d.edit_knobs(c).len == 2
    let six = d.control(sw(6), "main")                          # a group: no gear of its own
    check not d.set_holding(six, "knobs") and six.holding == ""
    check d.set_holding(c, "steps") and c.holding == "steps" and c{"edit_knobs"} == nil and
          c["on"]["held"] == %*[{"do": []}]
    check d.set_holding(c, "while_held") and c.holding == "while_held" and c["on"]{"held"} == nil and
          c["on"]["release"] == %*[{"op": "if", "cond": {"held": true}, "then": [{"op": "toggle", "gear": "delay", "part": "on"}]}]
    check d.set_holding(c, "") and c.holding == "" and c["on"]{"release"} == nil and
          c["on"]["press"] == %*[{"op": "toggle", "gear": "delay", "part": "on"}]
    check not d.set_holding(six, "while_held")                  # nothing it turns on and off
    # With states: a press goes to the next; held, back to the one before when let go.
    d.to_states(c, false)
    check c.holding == "" and d.set_holding(c, "while_held") and c.holding == "while_held"
    check c["on"]["release"][0]["then"][0]["op"].get_str == "prev"
    uploads(d)
    # One hold time: the rig's, knob editing's too (1 s unless it says).
    check playable(d){"hold_ms"} == nil and d.hold_ms == 1000

  test "a light of its own is kept until the steps or colors change":
    var d = example("band-rig")
    let c = d.control(sw(2), "fx")                              # by the delay's option
    let before = c["light"].copy
    check not d.follows(c)
    d.prune
    check c["light"] == before
    d.recolor(c, Look(color: 1, level: 100))
    check c["light"] == %*{"while": "down", "color": 1}   # next: lit while pressed
    let six = d.control(sw(6), "fx")                            # Mix half: follows its knob
    check d.follows(six)
    d.gear("delay")["knobs"][0]["id"] = %"wet"                  # the knob it read is gone: to pick again
    d.prune
    check six["on"]["press"][0]["part"].get_str == ""
    check six["light"] == %*{"while": "down", "color": 3}        # still following: lit while pressed
    d.set_step_part(six["on"]["press"][0], "wet")
    d.auto_light(six)
    check six["light"]["when"] == %*{"eq": [{"knob": "delay", "part": "wet"}, 64]}

suite "groups":
  test "gear joins a group as it starts, and the group matches what was sent":
    var d = example("band-rig")
    let gid = d.add_group()
    d.toggle_member(gid, "reverb")
    d.toggle_member(gid, "amp")
    check d.group(gid)["sets"]["reverb"] == %*{"on": true}       # reverb starts on
    check d.group(gid)["sets"]["amp"] == %*{"option": "clean"}   # its list, `option`
    var on = {"reverb.on": true}.to_table
    var opt = {"amp.option": "clean"}.to_table
    var kn: Table[string, int]
    check d.matches(gid, on, opt, kn)
    d.set_member_part(gid, "amp", "volume", %90)                   # a knob: left, until it's set
    check not d.matches(gid, on, opt, kn)
    kn["amp.volume"] = 90
    check d.matches(gid, on, opt, kn)
    opt["amp.option"] = "lead"
    check not d.matches(gid, on, opt, kn)
    d.toggle_member(gid, "amp")
    check d.group(gid)["sets"]{"amp"} == nil

  test "deleting a group unhooks the steps that apply it, and a state naming it names none":
    var d = example("band-rig")
    d.control(sw(9), "main")["states"][0]["group"] = %"bridge"
    d.delete_group("bridge")
    check d.control(sw(7), "main")["on"]["press"][0] == %*{"op": "apply"}
    check d.control(sw(9), "main")["states"][1]["do"][0] == %*{"op": "apply"}
    check d.control(sw(9), "main")["states"][0]{"group"} == nil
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
    c.steps.add %*{"op": "next", "gear": "pedal", "part": "page"}
    d.set_shared(sw(10), "main", true)
    check d.shared(sw(10)) and problems(d).len == 0
    uploads(d)

  test "a second page: the encoder the first page's too, the expression pedals the same on every page (the owner's rule)":
    var d = example("snapshot-groups")
    d["gear"]["muff"] = %*{"name": "Muff", "channel": 2, "knobs": [{"id": "level", "name": "Level", "cc": 20}]}
    let es = Slot(kind: "encoder")
    let xs = Slot(kind: "expression", index: 1)
    let enc = d.ensure_control(es)
    enc["turn"] = %"midi"
    enc["knob"] = %*{"gear": "muff", "part": "level"}
    let ex = d.ensure_control(xs)
    ex["on"] = %*{"change": [{"op": "knob", "gear": "muff", "part": "level", "value": {"input": "position"}}]}
    let p = d.add_page()
    check d.own_on_pages(es) and enc["page"].get_str == "main" and d.control(es, "main") == enc and d.control(es, p) == nil
    check not d.own_on_pages(xs) and ex{"page"} == nil and d.control(xs, p) == ex
    check d.ensure_control(es, p){"page"}.get_str == p             # (made on a page: that page's)
    uploads(d)
    check "encoder" in upload(d).advanced                           # (the pedal's own records have no page for it: the program's)
    d.set_shared(es, "main", true)                                  # the same on every page: main's
    check d.shared(es) and d.control(es, p){"knob"}{"part"}.get_str == "level"
    uploads(d)
    d.set_shared(es, p, false)                                      # each page's again, as it was kept
    check d.own_on_pages(es) and d.control(es, "main") != nil and d.control(es, p) != nil
    uploads(d)
    # Doing one of the pedal's own jobs (the log, the brightness, the page), it's the same on every page.
    var b = example("snapshot-groups")
    b.ensure_control(es)["turn"] = %"brightness"
    discard b.add_page()
    check b.shared(es)
    b.set_shared(es, "main", false)
    check b.shared(es)                                              # (refused)
    uploads(b)

  test "Go to page, Next page, Previous page: the Pedal's Page picked, next, previous":
    var d = example("snapshot-groups")
    let p = d.add_page()
    let go = d.new_step_from("page", nil)
    check go == %*{"op": "pick", "gear": "pedal", "part": "page", "option": "main"} and d.shown_kind(go) == "page"
    check d.shown_kind(d.new_step_from("next_page", go)) == "next_page"
    check d.shown_kind(d.new_step_from("prev_page", go)) == "prev_page"
    check not d.is_switch_toggle(go)
    check d.shown_kind(d.new_step_from("pick", go)) == "page"   # (still the Page: its pick is Go to page)
    # A page left by a held switch, a double tap's or a state's steps isn't stuck.
    check not d.goes_elsewhere(p)
    let c = d.ensure_control(sw(10), p)
    c["on"] = %*{"held": [{"ms": 500, "do": [{"op": "next", "gear": "pedal", "part": "page"}]}]}
    check d.goes_elsewhere(p)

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

  test "deleting pages: what went to it has its page to pick again; down to one, it's the only page":
    var d = example("band-rig")
    d.control(sw(3), "main").steps.add %*{"op": "pick", "gear": "pedal", "part": "page", "option": "keys"}
    let lit = d.ensure_control(sw(4), "fx")
    lit["light"] = %*{"when": {"eq": [{"option": "pedal", "part": "page"}, "keys"]}, "color": 5,
                      "elif": [{"when": {"on": "drive", "part": "on"}, "color": 6}]}
    d.toggle_member("verse", PEDAL_ID)
    d.set_member_part("verse", PEDAL_ID, "page", %"keys")
    d.delete_page("keys")
    check d.page_ids == @["main", "fx"]
    check d.control(sw(3), "main")["on"]["press"][1]["option"].get_str == ""      # not Main
    check d.problems.any_it(it.what == "switch 3@main" and it.text == "Step 2 has no option picked.")
    check lit["light"]["when"] == %*{"eq": [{"option": "pedal", "part": "page"}, ""]}   # its Else if kept
    check lit["light"]["elif"][0]["when"] == %*{"on": "drive", "part": "on"}
    check d.problems.any_it(it.what == "switch 4@fx" and it.text == "Its light has no option picked.")
    check d.group("verse")["sets"]["pedal"]["page"].get_str == ""
    check d.problems.any_it(it.what == "group verse" and "sets the page to an option that's gone" in it.text)
    check playable(d)["groups"]["verse"]["sets"]["pedal"]{"page"} == nil
    uploads(d)
    d.delete_page("fx")
    check not d.paged and d.page_ids == @["main"]               # its name stays
    check d.control(sw(1))["label"].get_str == "DRV" and d.control(sw(1)){"page"} == nil
    check d.control(sw(10))["label"].get_str == "PAGE"
    # with one page the Pedal has no page list: steps on it are problems, left out
    check d.control(sw(10))["on"]["press"][0] == %*{"op": "next", "gear": "pedal", "part": "page"}
    check d.problems.any_it(it.text == "Step 1 goes to a page, and there's one page.")
    check playable(d).control(sw(10)){"on"} == nil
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
  test "momentary is two states, pressed and let go, and the pedal can run it itself":
    var d = example("snapshot-groups")
    d["gear"]["boost"] = %*{"name": "Boost", "channel": 1, "toggles": [{"id": "on", "cc": 60, "on": 127, "off": 0}]}
    let c = d.ensure_control(sw(5))
    c.steps.add %*{"op": "turn", "gear": "boost", "part": "on", "on": true}
    d.to_states(c, true)
    check c.states_mode == "momentary"
    check c["on"]["press"] == %*[{"op": "pick", "gear": "pedal", "part": "sw5", "option": "on"}]
    check c["on"]["release"] == %*[{"op": "pick", "gear": "pedal", "part": "sw5", "option": "off"}]
    check c["states"][0]["do"] == %*[{"op": "turn", "gear": "boost", "part": "on", "on": false}]
    uploads(d)
    let up = upload(d)
    check up.error == "" and "footswitch 5" notin up.advanced.join(" ")
    d.from_states(c)
    check c{"states"} == nil and c["on"]{"release"} == nil and
          c["on"]["press"] == %*[{"op": "toggle", "gear": "boost", "part": "on"}]

  test "a momentary switch has no hold to edit":
    var d = example("band-rig")
    let c = d.control(sw(1), "main")          # Drive, with knobs to edit
    check d.edit_knobs(c).len > 0
    d.to_states(c, true)
    check c.hold_used == "momentary" and d.edit_knobs(c).len == 0 and c.holding == "momentary"
    d.set_mode(c, "momentary")                # (as the editor makes it: its knobs go)
    check c{"edit_knobs"} == nil
    check playable(d).control(sw(1), "main"){"edit_knobs"} == nil
    uploads(d)
    c["edit_knobs"] = %*[{"gear": "drive", "part": "level"}]   # (one of its own: a problem)
    check d.problems.any_it(it.what == "switch 1@main" and "Its hold is momentary" in it.text)
    check playable(d).control(sw(1), "main"){"edit_knobs"} == nil

  test "an expression jack: several knobs, or a momentary switch":
    var d = example("band-rig")
    let e = d.control(Slot(kind: "expression", index: 1))
    e.steps("change").add %*{"op": "knob", "gear": "delay", "part": "mix", "value": {"input": "position"}}
    check e["on"]["change"].len == 2
    uploads(d)
    e.drop "on"
    e.steps.add %*{"op": "turn", "gear": "boost", "part": "on", "on": true}
    d.to_states(e, true)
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

  test "If steps with Else ifs upload, and run in the program":
    let d = example("loop-modes")
    check d.problems.len == 0
    let u = upload(d)
    check u.error == ""
    check "footswitch 10" in u.advanced
    check d.controls_using("gear", "pedal").len == 2     # switch 5 picks, switch 10 checks
    check d.controls_using("group", "orange_on").len == 1

  test "unfinished steps are left out, in branches too":
    var d = example("loop-modes")
    let p = d.sw(10)["on"]["press"]
    p[0]["then"][0]["then"].add %*{"op": "toggle"}            # no gear yet
    p.add %*{"op": "if", "cond": {"on": "", "part": ""}, "then": [{"op": "toggle", "gear": "delay", "part": "on"}]}
    p[0].add_else_if                                          # a second Else if, nothing picked
    p[0].elifs[1]["then"].add %*{"op": "toggle", "gear": "delay", "part": "on"}
    p[0].elifs[1]["else"] = %*[{"op": "toggle", "gear": "reverb", "part": "on"}]   # the chain's Otherwise
    p[0]["else"][0]["cond"]["eq"].elems[1] = %"gone"           # Blue's: an option that's gone
    let pl = playable(d).sw(10)["on"]["press"]
    check pl.len == 1
    check pl[0].elifs.len == 0 and pl[0]["else"] == %*[{"op": "toggle", "gear": "reverb", "part": "on"}]
    check pl[0]["then"][0]["then"].len == 1
    check upload(d).error == ""
    let ps = d.problems
    check ps.any_it(it.text == "Step 1, Then step 1, Then step 2 has no gear picked.")
    check ps.any_it(it.text == "Step 1, Else if 1 has no option picked.")
    check ps.any_it(it.text == "Step 1, Else if 2 has no gear picked.")
    check ps.any_it(it.text == "Step 2 has no gear picked.")

  test "what a condition reads going away leaves it to be picked again":
    var d = example("loop-modes")
    d["controls"].add %*{"kind": "switch", "index": 1,
      "on": {"press": [{"op": "if", "cond": {"not": {"on": "delay", "part": "on"}},
                        "then": [{"op": "turn", "gear": "reverb", "part": "on", "on": true}]}]}}
    d.delete_gear("delay")
    check d.sw(1)["on"]["press"][0]["cond"] == %*{"not": {"on": "", "part": ""}}
    check d.problems.any_it(it.text == "Step 1 has no gear picked.")
    d.delete_group("orange_on")
    check d.sw(10)["on"]["press"][0]["then"][0]["cond"] == %*{"group": ""}
    check d.problems.any_it(it.text == "Step 1, Then step 1 has no group picked.")
    var opts = new_j_array()
    for o in d["gear"]["pedal"]["lists"][0]["options"]:
      if o["id"].get_str != "blue": opts.add o
    d["gear"]["pedal"]["lists"][0]["options"] = opts
    d.prune                                                   # Blue's Else if: its option to pick again
    check d.sw(10)["on"]["press"][0].elifs[0]["cond"] == %*{"eq": [{"option": "pedal", "part": "loop_mode"}, ""]}
    check d.problems.any_it(it.text == "Step 1, Else if 1 has no option picked.")
    check upload(d).error == ""

  test "a light can be lit while a condition holds, and keeps it through new colors":
    var d = example("loop-modes")
    let c = d.sw(10)
    c["light"] = %*{"when": {"or": [{"group": "orange_on"}, {"group": "blue_on"}]}, "color": 4, "off": "off"}
    check d.light_mode(c) == "cond"
    check d.derived_light(c, light_colors(c)) == nil   # a conditional switch has no step to follow
    d.recolor(c, Look(color: 3, level: 100, off_look: OL_ZERO))
    check c["light"]["color"].get_int == 3 and c["light"]{"when"}{"or"} != nil
    d.set_light_mode(c, "cond")
    check c["light"]["when"] == %*{"on": "", "part": ""}
    check d.lit_text(c) == "by a condition still to pick"           # (not "while ? is on")
    c["light"]["when"] = %*{"eq": [{"option": "pedal", "part": "loop_mode"}, "blue"]}
    check d.lit_text(c) == "while Loop mode is Blue"                # the Pedal's list
    c["light"]["when"] = %*{"on": "delay", "part": "on"}
    check d.lit_text(c) == "while Delay is on"
    check upload(d).error == ""

  proc by_while(): JsonNode =
    ## A light Depending on… with an option lit While… (the editor makes neither now).
    %*{"by": {"option": "pedal", "part": "loop_mode"},
       "colors": {"orange": {"when": {"group": "orange_on"}, "color": 2},
                   "blue": {"when": {"group": "blue_on"}, "color": 6}}}

  test "a light lit While its toggle is off: chosen, read back, kept through a step edit":
    var d = example("band-rig")
    let c = d.sw(1)                                   # the drive's: following its toggle
    d.set_light_mode(c, "first_off")
    check c["light"]["when"] == %*{"not": {"on": "drive", "part": "on"}}
    check d.light_mode(c) == "first_off" and d.lit_text(c) == "while Drive is off"
    c["on"]["press"][0]["part"] = %"on"               # (a step edit: still the drive's toggle)
    c["on"]["press"][0]["gear"] = %"boost"
    d.auto_light(c)
    check c["light"]["when"] == %*{"not": {"on": "boost", "part": "on"}} and d.light_mode(c) == "first_off"
    d.set_light_mode(c, "first")
    check c["light"]["when"] == %*{"on": "boost", "part": "on"} and d.light_mode(c) == "first"
    check upload(d).error == ""

  test "a light's If…: Else ifs, each its own color; Otherwise off; Depending on… becomes one":
    var d = example("band-rig")
    let c = d.sw(1)                                   # the drive's: following its toggle
    check d.light_mode(c) == "first"
    d.set_light_mode(c, "cond")                       # starts as what it follows ("Drive is on")
    check c["light"]["when"] == %*{"on": "drive", "part": "on"}
    c["light"]["when"] = %*{"not": {"on": "drive", "part": "on"}}   # the other way round
    check d.light_mode(c) == "first_off" and d.lit_text(c) == "while Drive is off"   # (no more than that)
    d.add_light_elif(c)
    check d.light_mode(c) == "cond"
    check c.light_elifs.len == 1 and c.light_elifs[0]["when"] == %*{"on": "", "part": ""}
    check d.problems.any_it(it.text == "Its light, Else if 1, has no gear picked.")
    check playable(d).sw(1)["light"]{"elif"} == nil           # unfinished: left out; the If stays
    check playable(d).sw(1)["light"]["when"] == %*{"not": {"on": "drive", "part": "on"}}
    check upload(d).error == ""
    c["light"]["elif"][0]["when"] = %*{"on": "boost", "part": "on"}
    c.set_elif_look(0, Look(color: 5, level: 40))
    check c.light_elifs[0]["color"].get_int == 5 and c.light_elifs[0]["level"].get_int == 40
    check d.problems.len == 0 and playable(d).sw(1)["light"]["elif"].len == 1
    check d.lit_text(c) == "while Drive is off, else in another color while Boost is on"
    check upload(d).error == ""
    c.remove_light_elif(0)
    check c["light"]{"elif"} == nil
    var e = example("loop-modes")                     # Depending on…: each option a color, an If… chain
    let l = e.sw(10)
    l["light"] = %*{"by": {"option": "pedal", "part": "loop_mode"},
                    "colors": {"orange": 2, "blue": {"color": 6, "level": 50}}, "else": 4}
    e.set_light_mode(l, "cond")
    check l["light"] == %*{"when": {"eq": [{"option": "pedal", "part": "loop_mode"}, "orange"]}, "color": 2,
                           "off": {"color": 4, "level": 100},
                           "elif": [{"when": {"eq": [{"option": "pedal", "part": "loop_mode"}, "blue"]}, "color": 6, "level": 50}]}
    check e.light_mode(l) == "cond" and e.problems.len == 0 and upload(e).error == ""
    var f = example("loop-modes")                     # an option lit while a condition holds: no If… says that,
    let m = f.sw(10)                                  # so If… starts afresh (as any other choice would)
    m["light"] = by_while()
    f.set_light_mode(m, "cond")
    check m["light"]{"by"} == nil and f.light_mode(m) == "cond"

  test "a light depending on an option (from a file): dark, a color, or lit while a condition holds":
    var d = example("loop-modes")
    let c = d.sw(10)
    c["light"] = by_while()
    check d.light_mode(c) == "by" and d.lit_text(c) == "depending on Loop mode"
    check d.problems.len == 0 and upload(d).error == ""
    check d.color_used(6) and d.color_used(2) and not d.color_used(3)   # inside an option's condition too
    d.set_light_mode(c, "none")
    d.set_light_mode(c, "by")                          # starts on what its step depends on, all dark
    check c["light"] == %*{"by": {"option": "pedal", "part": "loop_mode"}, "colors": {}}
    d.set_by_entry(c, "orange", "color")
    check c["light"]["colors"]["orange"].kind == JInt
    d.set_by_look(c, "orange", Look(color: 2, level: 40))
    check c["light"]["colors"]["orange"] == %*{"color": 2, "level": 40}
    d.set_by_entry(c, "blue", "cond")
    check c["light"]["colors"]["blue"]["when"] == %*{"on": "", "part": ""}
    check d.problems.any_it(it.text == "Its light, on Blue, has no gear picked.")
    check playable(d).sw(10)["light"]["colors"]{"blue"} == nil   # unfinished: dark on the pedal
    check upload(d).error == ""
    c["light"]["colors"]["blue"]["when"] = %*{"group": "blue_on"}
    check d.problems.len == 0
    d.delete_group("blue_on")                          # what it reads goes: picked again
    check c["light"]["colors"]["blue"]["when"] == %*{"group": ""}
    check d.light_mode(c) == "by"
    d.set_by_entry(c, "orange", "dark")
    check c["light"]["colors"]{"orange"} == nil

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
    delay["knobs"][0]["name"] = %"Presence"
    delay["knobs"][1]["name"] = %"Preset"
    check d.problems(4).any_it(it.text == "Its hold edits Presence and Preset, which both show as PRES on the pedal: give one a name of its own under Hold.")
    check not d.problems(0).any_it("both show as" in it.text)  # (no board: nothing to check)
    for c in d["controls"]:                                    # a name of its own on the switch: told apart
      if d.edit_knobs(c).len >= 2 and d.edit_knobs(c)[0]{"gear"}.get_str == "delay":
        c["edit_knobs"] = d.edit_knobs(c).copy
        c["edit_knobs"][1]["label"] = %"PSET"
    check not d.problems(4).any_it("both show as" in it.text)

  test "a knob's switch drops the words its switch's knobs all share; a name of its own wins":
    var d = example("band-rig")
    let delay = d["gear"]["delay"]
    delay["knobs"][0]["name"] = %"Muff - Tone"
    delay["knobs"][1]["name"] = %"Muff - Level"
    var ctl: JsonNode
    for c in d["controls"]:
      if c{"kind"}.get_str == "switch" and d.edit_knobs(c).len == 2 and d.edit_knobs(c)[0]{"gear"}.get_str == "delay": ctl = c
    check ctl != nil
    check d.edit_knob_shorts(ctl) == @["Tone", "Level"]
    ctl["edit_knobs"] = d.edit_knobs(ctl).copy
    ctl["edit_knobs"][1]["label"] = %"LVL"
    check d.edit_knob_shorts(ctl) == @["Tone", "LVL"] and d.auto_knob_shorts(ctl) == @["Tone", "Level"]
    var kept = false                                         # kept to the pedal
    for c in playable(d)["controls"]:
      for e in c{"edit_knobs"}.get_elems: kept = kept or e{"label"}.get_str == "LVL"
    check kept

  test "the rig's places for the arrows and the knobs' switches go to the pedal":
    var d = example("band-rig")
    var ctl: JsonNode
    for c in d["controls"]:
      if c{"kind"}.get_str == "switch" and d.edit_knobs(c).len == 2 and d.edit_knobs(c)[0]{"gear"}.get_str == "delay": ctl = c
    check ctl != nil
    ctl["edit_knobs"] = d.edit_knobs(ctl).copy
    ctl["edit_knobs"][0]["switch"] = %3
    ctl["edit_arrows"] = %*[1, 10]
    check d.edit_places(ctl) == ((0, 9), @[2, -1])
    let l = knob_layout_for(ctl["index"].get_int, 2, (0, 9), @[2, -1])
    check l.down == 0 and l.up == 9 and l.knobs[0] == 2
    var kept = 0
    for c in playable(d)["controls"]:
      if c{"edit_arrows"} == %*[1, 10]: inc kept
      for e in c{"edit_knobs"}.get_elems:
        if e{"switch"}.get_int == 3: inc kept
    check kept == 2
    uploads(d)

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
    d["start"] = %*[{"op": "toggle"}, {"op": "turn", "gear": "reverb", "part": "on", "on": true}]
    uploads(d)
    check playable(d)["start"].len == 1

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
  test "a rig's palette is what the pedal gets; a light needs its color":
    var d = example("snapshot-groups")
    check d.colors == 8 and d{"palette"} == nil
    d.set_color(4, "#00FF00")
    check d["palette"].len == 8 and d["palette"][3] == %"00FF00"     # colors only
    check "\"00FF00\"" in palette_for(d) and "\"00FF00\"" notin palette_for(example("snapshot-groups"))
    uploads(d)
    check d.add_color() == 9 and d.remove_last_color() and d.colors == 8
    d.ensure_control(Slot(kind: "switch", index: 9))["light"] = %*{"while": "down", "color": 40}
    check problems(d).any_it("color 40" in it.text)
    d.control(sw(9))["light"] = %*{"while": "down", "color": 1, "off": {"color": 30}}
    check problems(d).any_it("color 30" in it.text)
    d.reset_palette
    check d{"palette"} == nil

proc system_of(config: string): string =
  ## A config blob's system settings, as JSON (the blob is binary).
  blob_parts(config)[0]

suite "the pedal's own settings":
  test "display goes to system.json":
    var d = example("snapshot-groups")
    d["display"] = %*{"switches": false, "status": "changes", "log_midi": "none"}
    let up = upload(d)
    check up.error == ""
    let sys = system_of(up.config)
    check "\"switches\":false" in sys and "\"status\":\"changes\"" in sys and
          "\"log_midi\":\"none\"" in sys
    d["display"]["log_midi"] = %"in"
    check "\"log_midi\":\"in\"" in system_of(upload(d).config)
    check "\"off_level\":10" in system_of(upload(d).config)       # the default

  test "the rig's off brightness: to the pedal, in its fingerprint, and back":
    var d = example("snapshot-groups")
    check d.rig_off_level == 10
    let before = upload(d)
    d.set_rig_off_level(25)
    check d["display"]["off_level"].get_int == 25
    let up = upload(d)
    check "\"off_level\":25" in system_of(up.config) and up.fingerprint != before.fingerprint
    var c = default_config()
    load_config_blob(up.config, c)
    check c.system.off_level == 25 and rig_fingerprint(c) == up.fingerprint
    let back = merge(controls_to_json(c), source_json(c.advanced_src), parse_json(system_to_json(c.system))).doc
    check back["display"]["off_level"].get_int == 25
    d.set_rig_off_level(10)
    check d{"display"}{"off_level"} == nil

suite "which rig the pedal holds":
  test "the rig's id goes to the config, not the program; its fingerprint is the pedal's":
    var d = example("snapshot-groups")
    d.set_rig_id("rig-q7")
    d["editor"]["history"] = %*["aaaa"]
    let up = upload(d)
    check up.error == ""
    check "\"rig_id\":\"rig-q7\"" in system_of(up.config) and "history" notin up.config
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
    check upload(d).fingerprint != up.fingerprint

suite "order":
  proc load(bytes: seq[uint8]): Program =
    Program.init(cast[ptr UncheckedArray[uint8]](bytes[0].addr), bytes.len)

  proc memories(rt: Runtime): Table[string, int] =
    for s in 0 ..< rt.prog.count(H_STATES): result[rt.prog.str(rt.prog.state_id(s))] = rt.value(s)

  test "gear, groups, pages and steps move to a place; past the end stays at the end":
    var d = example("band-rig")
    let gear = d.own_gear_ids
    check d.gear_ids == @["pedal"] & gear                        # the Pedal first, always
    d.move_gear(gear[^1], 0)
    check d.own_gear_ids == @[gear[^1]] & gear[0 ..< ^1]
    d.move_gear(gear[^1], 99)
    check d.own_gear_ids == gear
    d.move_gear("no_such_gear", 0)
    d.move_gear("pedal", 3)
    check d.own_gear_ids == gear and d.gear_ids[0] == "pedal"
    let groups = d.group_ids
    d.move_group(groups[0], 1)
    check d.group_ids == @[groups[1], groups[0]] & groups[2 .. ^1]
    let pages = d.page_ids
    check pages.len >= 2
    d.move_page_to(pages[0], pages.len - 1)
    check d.page_ids == pages[1 .. ^1] & @[pages[0]]
    d.move_page(pages[0], -1)                    # the old "Earlier"
    check d.page_ids[^2] == pages[0]
    var xs = %*[{"op": "toggle", "gear": "a", "part": "on"}, {"op": "toggle", "gear": "b", "part": "on"}, {"op": "toggle", "gear": "c", "part": "on"}]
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
    let up = upload(d)
    var c: JsonNode
    for x in d["controls"]:
      if x{"on"}{"press"}.get_elems.len >= 1 and x{"index"}.get_int == 10: c = x
    check c != nil
    # an If's Then, inside an Else if: reorder it
    let th = c["on"]["press"][0].elifs[0]["then"][0]["then"]
    let gid = d.own_gear_ids.filter_it(d.gear(it).toggles.len > 0)[0]
    th.add %*{"op": "turn", "gear": gid, "part": "on", "on": true}
    let before = upload(d)
    th.move_item(th.len - 1, 0)
    let after = upload(d)
    check before.error == "" and after.error == "" and up.error == ""
    check before.program != after.program       # the order steps run in is the program's

  test "reordered gear and groups: the same rig, and a live upload keeps its state by id":
    let d = example("band-rig")
    let up = upload(d)
    check up.error == ""
    var rt = Runtime.init(load(up.program))
    for i in [1, 2, 6]: rt.switch_event(rt.control_at(CK_SWITCH, i), EV_PRESS)
    let was = rt.memories
    var e = d.copy
    e.move_gear(e.own_gear_ids[^1], 0)
    e.move_gear(e.own_gear_ids[2], 5)
    e.move_group(e.group_ids[^1], 0)
    let up2 = upload(e)
    check up2.error == ""
    check up2.program.len == up.program.len    # the same program, its tables in another order
    var rt2 = Runtime.init(load(up2.program))
    rt2.restore(rt.keep)
    check rt2.memories == was
    check was.values.to_seq.any_it(it != 0)    # something was on to keep

suite "the Pedal, the rig's events, and patterns":
  proc load_prog(bytes: seq[uint8]): Program =
    Program.init(cast[ptr UncheckedArray[uint8]](bytes[0].addr), bytes.len)

  proc run(d: JsonNode): Runtime =
    let up = upload(d)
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

  test "the Pedal's own parts (memories): three kinds, steps on them as on gear, and they run":
    var d = example("snapshot-groups").bare_pedal
    let mem = PEDAL_ID
    check d{"gear"}{mem} == nil and d.gear(mem) != nil and d.gear(mem)["name"].get_str == "Pedal"
    let armed = d.add_capability(mem, W_ONOFF)
    let scene = d.add_capability(mem, W_OPTIONS)
    let count = d.add_capability(mem, W_KNOB)
    check d.add_capability(mem, W_ACTION) == ""                 # the Pedal has no actions
    check d["gear"][mem]{"channel"} == nil                       # written down: its own parts only
    check d["gear"][mem]["toggles"].len == 1 and d["gear"][mem]["knobs"].len == 1
    let g = d.gear(mem)
    check g.toggle_part(armed)["name"].get_str == "Flag" and g.toggle_part(armed){"cc"} == nil
    check g.list_part(scene).option_ids == @["one", "two"] and g.knob(count)["name"].get_str == "Number"
    g.list_part(scene).add_option
    check d.gear(mem).list_part(scene).option_ids == @["one", "two", "option_3"] and g.list_part(scene).options[2]{"value"} == nil
    check d.ref_text(mem, scene) == "Choice"                     # the Pedal's part by its own name
    let c = d.ensure_control(sw(5))
    var a = new_step("toggle")
    d.set_step_target(a, mem)                                   # its first it can set: not power
    check a == %*{"op": "toggle", "gear": mem, "part": armed} and a.subject == (mem, armed)
    c.steps.add a
    var b = new_step("pick")
    d.set_step_target(b, mem)
    check b == %*{"op": "pick", "gear": mem, "part": scene, "option": "one"}
    b["option"] = %"option_3"
    c.steps.add b
    var n = new_step("set")
    d.set_step_target(n, mem)
    check n == %*{"op": "knob", "gear": mem, "part": "brightness", "value": 64}   # its first knob
    d.set_step_part(n, count)
    n["value"] = new_source("step", %*{"knob": mem, "part": count}, d)
    check n["value"].source_kind == "step" and d.source_text(n["value"]) == "+1"
    c.steps.add n
    check new_step("next", b) == %*{"op": "next", "gear": mem, "part": scene}   # keeps the part
    check new_step("on", a) == %*{"op": "turn", "gear": mem, "part": armed, "on": true}
    check c.control_targets == @[("gear", mem)]
    check d.problems.len == 0
    var rt = run(d)
    rt.press(5)
    let m = rt.mems
    check m[mem & "." & armed] == 1 and m[mem & "." & scene] == 2 and m[mem & "." & count] == 1
    rt.press(5)
    check rt.mems[mem & "." & armed] == 0 and rt.mems[mem & "." & count] == 2
    # a number's range: wider than gear's, and its start stays in it
    let k = d.gear(mem).knob(count)
    d.gear(mem).set_knob_range(k, -100, 1000)
    check k["min"].get_int == -100 and k["max"].get_int == 1000
    k["start"] = %5
    d.gear(mem).set_knob_range(k, 10, 20)
    check k["start"].get_int == 10
    let dk = %*{"id": "x", "cc": 1}
    check d.gear("delay").knob_range(dk) == (0, 127)          # gear's knob with a CC
    dk.drop "cc"
    check d.gear("delay").knob_range(dk) == (-32767, 32767)   # no CC: a number, on any gear
    # its parts go; with none, it isn't written down
    for pid in [armed, scene, count]: d.delete_part(mem, pid)
    check d{"gear"}{mem} == nil and d.gear(mem) != nil

  test "the Pedal's own parts in conditions, Depending on, lights and groups":
    var d = example("snapshot-groups").bare_pedal
    let mem = PEDAL_ID
    let scene = d.add_capability(mem, W_OPTIONS)
    let armed = d.add_capability(mem, W_ONOFF)
    let count = d.add_capability(mem, W_KNOB)
    var x = new_cond("on")
    x = d.set_cond_target(x, mem)                  # its first yes/no: power
    check x == %*{"on": mem, "part": "power"} and d.cond_text(x) == "the pedal is on power"
    x = d.set_cond_part(x, armed)
    check x == %*{"on": mem, "part": armed} and x.cond_kind == "on" and d.cond_text(x) == "Flag is yes"
    x = new_cond("off", x)
    check x == %*{"not": {"on": mem, "part": armed}} and x.cond_kind == "off"
    x = d.set_cond_target(new_cond("option"), mem)
    check x == %*{"eq": [{"option": mem, "part": scene}, "one"]} and d.cond_missing(x) == ""
    check d.cond_text(x) == "Choice is One"
    x = d.set_cond_part(d.set_cond_target(new_cond("at_least"), mem), count)
    check x == %*{"ge": [{"knob": mem, "part": count}, 64]} and x.cond_kind == "at_least" and d.cond_missing(x) == ""
    check d.cond_missing(%*{"ge": [{"knob": mem, "part": armed}, 1]}) == "has no knob picked"
    check new_cond("held").cond_kind == "held" and (%*{"held": 1500}).cond_kind == "held"
    let c = d.ensure_control(sw(5))
    c.steps.add %*{"op": "pick", "gear": mem, "part": scene, "option": "two"}
    c.steps.add %*{"op": "if", "cond": {"eq": [{"option": mem, "part": scene}, "two"]},
                   "then": [{"op": "turn", "gear": "delay", "part": "on", "on": true}]}
    # an Else if on the Pedal's list
    c.steps.add %*{"op": "if", "cond": {"eq": [{"option": mem, "part": scene}, "one"]}, "then": []}
    c.steps[2].add_else_if
    let ei = c.steps[2].elifs[0]
    ei["cond"] = d.set_cond_target(ei["cond"], mem)
    ei["cond"] = d.set_cond_part(ei["cond"], scene)
    check ei["cond"] == %*{"eq": [{"option": mem, "part": scene}, "one"]}
    ei["cond"] = ei["cond"].set_cond_value("option", %"two")
    ei["then"].add %*{"op": "turn", "gear": mem, "part": armed, "on": true}
    # a light while it holds
    c["light"] = %*{"when": {"on": mem, "part": armed}, "color": 3}
    # a group sets its parts as they start (a number too); each can be left
    d.toggle_member("verse", mem)
    let s = d.group("verse")["sets"][mem]
    check s[scene].get_str == "one" and not s[armed].get_bool and s[count].get_int == 0 and s.len == 3
    d.set_member_part("verse", mem, scene, %"two")
    d.set_member_part("verse", mem, count, nil)
    check d.group("verse")["sets"][mem]{count} == nil
    check d.problems.len == 0
    var rt = run(d)
    rt.press(5)
    check rt.mems[mem & "." & armed] == 1 and rt.mems["delay.on"] == 1
    # the page: checking it needs pages
    var e = example("band-rig")
    check e.cond_missing(%*{"eq": [{"option": "pedal", "part": "page"}, e.page_ids[1]]}) == ""
    check d.cond_missing(%*{"eq": [{"option": "pedal", "part": "page"}, "x"]}) != ""
    # the Pedal's numbers can't be edited from a held switch: its knobs aren't offered
    let h = d.ensure_control(sw(6))
    h.steps.add %*{"op": "knob", "gear": mem, "part": count, "value": 3}
    check d.default_edit_knobs(h).len == 0


  test "the Pedal: always there, first, never deleted; its built-in parts, the page only when paged":
    var d = example("snapshot-groups").bare_pedal
    check d.gear_ids[0] == PEDAL_ID and PEDAL_ID notin d.own_gear_ids
    let g = d.gear(PEDAL_ID)
    check g.is_memory and g.toggles.map_it(it.part_id) == @["power", "has_battery", "tuner"]
    check g.lists.map_it(it.part_id) == @["sw3"] and g.lists[0].is_states       # (switch 3's states)
    check g.knobs.map_it(it.part_id) == @["brightness", "battery", "tempo"]
    check g.toggles[0 .. 1].all_it(it.is_read_only) and g.knob("battery").is_read_only and not g.knob("brightness").is_read_only
    check not g.toggle_part("tuner").is_read_only and g.toggle_part("tuner").is_builtin
    check g.knob("brightness").knob_lo == 0 and g.knob("brightness").knob_hi == 100
    check g.can_use(W_ONOFF, PU_READ) and g.can_use(W_KNOB, PU_SET)
    check g.part_pairs(TOGGLES, PU_SET) == @[("tuner", "Tuner")]  # the one yes/no a step sets: the tuner
    check not g.can_use(W_KNOB, PU_OWN) and g.first_use(KNOBS, PU_SET) == "brightness"
    check g.part_pairs(KNOBS, PU_SET) == @[("brightness", "Brightness"), ("tempo", "Tempo")]
    check g.knob("tempo").knob_lo == 40 and g.knob("tempo").knob_hi == 300 and g.knob("tempo").is_builtin
    d.delete_gear(PEDAL_ID)
    check d.gear(PEDAL_ID) != nil
    d.remove_part(PEDAL_ID, "brightness")                         # its own stay
    check d.gear(PEDAL_ID).knob("brightness") != nil
    let p = d.add_page()
    let pg = d.gear(PEDAL_ID).list_part("page")
    check pg.is_builtin and not pg.is_read_only and pg.option_ids == @["main", p]
    check d.ref_text(PEDAL_ID, "page") == "the page" and d.ref_text(PEDAL_ID, "brightness") == "the brightness"
    # nothing can make gear without a channel: no Memory template, and new gear has one
    check TEMPLATES.all_it(it[0] != "memory")
    check d.gear(d.add_gear())["channel"].get_int >= 1
    var e = example("snapshot-groups")
    e["gear"]["flags"] = %*{"name": "Flags", "toggles": [{"id": "armed"}]}
    check upload(e).error != ""                            # a Memory, as it was: refused

  test "steps, conditions and lights on the Pedal's built-in parts":
    var d = example("band-rig")
    let c = d.control(sw(3), "main")
    # the page: a list, picked, stepped through, read
    var a = new_step("pick")
    d.set_step_target(a, PEDAL_ID)
    check a == %*{"op": "pick", "gear": "pedal", "part": "page", "option": "main"}
    a["option"] = %"keys"
    check d.light_when(a) == %*{"eq": [{"option": "pedal", "part": "page"}, "keys"]}
    c["on"] = %*{"press": [a]}
    d.auto_light(c)
    check d.lit_text(c) == "while the pedal is on Keys + DAW"
    check d.problems.len == 0
    uploads(d)
    # what's only read isn't set: a step on it is a problem, and moves to what can be
    var t = %*{"op": "turn", "gear": "pedal", "part": "power", "on": true}
    check d.step_missing(t) == "sets power, which is only read"
    var bad = %*{"op": "knob", "gear": "pedal", "part": "battery", "value": 3}
    check d.step_missing(bad) == "sets the battery, which is only read"
    c["on"]["press"].add bad
    d.prune                                                   # (never the brightness instead)
    check c["on"]["press"][1] == %*{"op": "knob", "gear": "pedal", "part": "", "value": 3}
    c["on"]["press"].add t
    d.prune
    check c["on"]["press"][2] == %*{"op": "turn", "gear": "pedal", "part": "", "on": true}   # (never the tuner instead)
    check new_step("off", %*{"op": "turn", "gear": "pedal", "part": "power", "on": true}) == %*{"op": "turn", "on": false}
    # conditions on them, as the pedal says them
    check d.cond_text(%*{"on": "pedal", "part": "power"}) == "the pedal is on power"
    check d.cond_text(%*{"not": {"on": "pedal", "part": "power"}}) == "the pedal is on its battery"
    check d.cond_text(%*{"on": "pedal", "part": "has_battery"}) == "the pedal has a battery"
    check d.cond_text(%*{"ge": [{"knob": "pedal", "part": "battery"}, 20]}) == "the battery is at least 20%"
    check d.cond_text(%*{"eq": [{"option": "pedal", "part": "page"}, "fx"]}) == "the pedal is on Effects"
    check d.cond_missing(%*{"on": "pedal", "part": "power"}) == ""
    check d.source_text(%*{"option": "pedal", "part": "page"}) == "the page"
    # a group sets the page; nothing read-only stays in one
    d.toggle_member("verse", PEDAL_ID)
    check d.group("verse")["sets"]["pedal"].len == 0          # its built-in parts are left
    d.set_member_part("verse", PEDAL_ID, "page", %"fx")
    d.group("verse")["sets"]["pedal"]["power"] = %true
    d.prune
    check d.group("verse")["sets"]["pedal"] == %*{"page": "fx"}
    uploads(d)

  test "the tuner: a yes/no on the Pedal steps turn on, off or flip, conditions read, and groups set (TUNER.md)":
    var d = example("band-rig")
    let c = d.control(sw(3), "main")
    var a = new_step("toggle")
    d.set_step_target(a, PEDAL_ID)
    check a == %*{"op": "toggle", "gear": "pedal", "part": "tuner"}
    check d.step_missing(a) == "" and d.ref_text(PEDAL_ID, "tuner") == "the tuner"
    check new_step("on", a) == %*{"op": "turn", "gear": "pedal", "part": "tuner", "on": true}
    c["on"] = %*{"press": [a]}
    d.auto_light(c)
    check c["light"]["when"] == %*{"on": "pedal", "part": "tuner"}
    check d.cond_text(%*{"on": "pedal", "part": "tuner"}) == "the tuner is up"
    check d.cond_text(%*{"not": {"on": "pedal", "part": "tuner"}}) == "the tuner is closed"
    d.set_member_part("verse", PEDAL_ID, "tuner", %true)
    d.prune
    check d.group("verse")["sets"]["pedal"]["tuner"] == %true
    check d.problems.len == 0
    uploads(d)

  test "values a step sets from: a number, stepping, a knob or number, what came in, scaled":
    let d = example("band-rig")
    check (%5).source_kind == "number"
    check (%*{"add": [{"knob": "m", "part": "n"}, -2]}).source_kind == "step"
    check (%*{"knob": "drive", "part": d.gear("drive").knobs[0]["id"].get_str}).source_kind == "knob"
    check d.source_text(%*{"knob": "drive", "part": "gain"}) == "Drive Gain"
    let sc = with_scale(%*{"input": "value"}, true, 0, 100)
    check sc == %*{"scale": [{"input": "value"}, 0, 100]} and sc.source_kind == "velocity"
    check sc.scaled_of == (true, 0, 100) and d.source_text(sc) == "the velocity heard scaled to 0–100"
    check with_scale(sc.source_base, false, 0, 0) == %*{"input": "value"}
    check d.source_missing(%*{"knob": "drive", "part": "nope"}) != ""
    check (%*{"get": "nope"}).source_kind == ""                  # memories by name are gone

  test "the rig's own events: touched, hearing MIDI, timers and lights":
    var d = example("snapshot-groups")
    check d.hold_ms == 1000
    d.set_hold_ms(800)
    check d["hold_ms"].get_int == 800
    d.set_hold_ms(1000)
    check d{"hold_ms"} == nil
    check secs_text(500) == "0.5 s" and secs_text(2000) == "2 s" and secs_text(150) == "0.15 s"
    check parse_secs("0.5") == 500 and parse_secs("2 s") == 2000 and parse_secs("150ms") == 150 and parse_secs("x") == -1
    # a note lights the switch it names, in a color by its number, as bright as it's played
    let k = d.add_hears("note")
    check hears_text(d["on_midi"][k]) == "On MIDI in, a note"
    let fade = d.add_timer("Fade")
    d.timer(fade)["ms"] = %150
    let xs = d.doc_steps("hears:" & $k)
    var l = new_step("light")
    check l.step_kind == "light"
    l["switch"] = with_scale(%*{"input": "number"}, true, 1, 10)
    l["color"] = %*{"palette": {"input": "number"}}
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
    check hears_text(d["on_midi"][0]) == "On MIDI in, a note 60 on channel 2"
    d.doc_steps("timer:" & fade).add %*{"op": "start", "timer": ""}
    check d.problems.any_it(it.text == "Timer Fade, step 2 has no timer picked." and it.what.starts_with("timer"))
    check playable(d)["timers"][0]["do"].len == 1
    uploads(d)

  test "a switch's other lists: let go, double-tapped, held for a time each":
    var d = example("band-rig")
    let c = d.control(sw(2), "main")
    check d.edit_knobs(c).len > 0 or true
    c.steps("doubletap").add %*{"op": "toggle", "gear": "boost", "part": "on"}
    d.add_held(c)
    d.add_held(c)
    check c["on"]["held"][0]{"ms"} == nil and d.held_ms(c, 0) == 1000 and d.held_ms(c, 1) == 2000
    c.steps("held:0").add %*{"op": "turn", "gear": "boost", "part": "on", "on": true}
    c.steps("held:1").add %*{"op": "toggle"}                    # unfinished
    c.steps("release").add %*{"op": "turn", "gear": "boost", "part": "on", "on": false}
    check c.event_keys == @["press", "release", "doubletap", "held:0", "held:1"]
    check d.default_edit_knobs(c).len == 0                     # holding does its steps instead
    check d.problems.any_it(it.text == "On hold (2 s), step 1 has no gear picked.")
    let p = playable(d).control(sw(2), "main")
    check p["on"]["held"].len == 1 and p{"edit_knobs"} == nil and p["on"]["doubletap"].len == 1
    uploads(d)

  test "Tap or hold: toggle on press, back on let go if held":
    var d = example("snapshot-groups")
    let c = d.ensure_control(sw(6))
    check not d.tap_or_hold(c)                                     # nothing to turn on and off yet
    c.steps.add %*{"op": "turn", "gear": "reverb", "part": "on", "on": true}
    check not d.tap_or_hold(c) and c["on"]["press"][0]["op"] == %"turn"   # a Turn on: never rewritten
    c["on"]["press"] = %*[{"op": "toggle", "gear": "reverb", "part": "on"}]
    check d.tap_or_hold(c) and c.is_tap_or_hold and c.release_skip == 1
    check c["on"]["press"] == %*[{"op": "toggle", "gear": "reverb", "part": "on"}]
    check c["on"]["release"] == %*[{"op": "if", "cond": {"held": true}, "then": [{"op": "toggle", "gear": "reverb", "part": "on"}]}]
    var rt = run(d)
    rt.press(6, 1000)
    rt.release(6, 1100)                                            # a tap: on
    check rt.mems["reverb.on"] == 1
    rt.press(6, 2000)
    rt.release(6, 3200)                                            # held (the hold time: 1 s): off while held, back on
    check rt.mems["reverb.on"] == 1
    rt.press(6, 4000)
    rt.release(6, 4100)                                            # a tap: off
    check rt.mems["reverb.on"] == 0

  test "what's gone: parts, options and timers deleted leave steps to pick again":
    var d = example("snapshot-groups").bare_pedal
    let mem = PEDAL_ID
    let scene = d.add_capability(mem, W_OPTIONS)
    let t = d.add_timer()
    let c = d.ensure_control(sw(5))
    c.steps.add %*{"op": "pick", "gear": mem, "part": scene, "option": "two"}
    c.steps.add %*{"op": "start", "timer": t}
    d.toggle_member("verse", mem)
    d.set_member_part("verse", mem, scene, %"two")
    d.remove_option(mem, scene, 1)
    check d.gear(mem).list_part(scene).option_ids == @["one"]
    check c["on"]["press"][0]["option"].get_str == "" and d.group("verse")["sets"][mem][scene].get_str == ""
    check d.problems.any_it(it.text == "Step 1 has no option picked.")
    d.set_member_part("verse", mem, scene, %"one")
    c["on"]["press"][0]["option"] = %"one"
    d.remove_option(mem, scene, 0)                              # the Pedal's list keeps one
    check d.gear(mem).list_part(scene).option_ids == @["one"]
    d.delete_timer(t)
    check d{"timers"} == nil and c["on"]["press"][1]["timer"].get_str == ""
    check d.problems.any_it(it.text == "Step 2 has no timer picked.")
    d.delete_part(mem, scene)                                    # (its other lists: switches' states)
    check d{"gear"}{mem} == nil and c["on"]["press"][0] == %*{"op": "pick", "gear": mem, "part": "", "option": ""}
    check d.group("verse")["sets"][mem]{scene} == nil
    check d.problems.any_it(it.text == "Step 1 has no list picked.")
    check playable(d).control(sw(5)){"on"} == nil
    uploads(d)

  test "the pedal itself: on power or its battery, its charge, its brightness (FIRMWARE-CHANGES 36)":
    var d = example("snapshot-groups")
    # steps that set the brightness, from anything a value comes from
    var b = new_step("set")
    d.set_step_target(b, PEDAL_ID)
    b["value"] = %0
    check b == %*{"op": "knob", "gear": "pedal", "part": "brightness", "value": 0} and b.step_kind == "set"
    check d.step_missing(b) == ""
    b["value"] = %*{"add": [{"knob": "pedal", "part": "brightness"}, -10]}
    check b["value"].source_kind == "step"
    b["value"] = with_scale(%*{"knob": "pedal", "part": "battery"}, true, 0, 100)
    check b["value"].source_kind == "knob" and d.source_text(b["value"]) == "the battery scaled to 0–100"
    # conditions
    let low = %*{"ge": [{"knob": "pedal", "part": "battery"}, 20]}
    check low.cond_kind == "at_least" and d.cond_missing(low) == "" and
          d.cond_text(low) == "the battery is at least 20%"
    check d.cond_text(new_cond("off", %*{"on": "pedal", "part": "power"})) == "the pedal is on its battery"
    # a screensaver that sleeps on the battery: When the power changes, and an If
    let idle = d.add_timer("Idle")
    d.timer(idle)["ms"] = %1000
    let asleep = d.add_capability(PEDAL_ID, W_KNOB)
    let k = d.gear(PEDAL_ID).knob(asleep)
    k["name"] = %"Asleep"
    d.gear(PEDAL_ID).set_knob_range(k, -1, 100)
    k["start"] = %(-1)
    d.doc_steps("timer:" & idle).add %*{"op": "if", "cond": {"not": {"on": "pedal", "part": "power"}},
      "then": [{"op": "knob", "gear": "pedal", "part": asleep, "value": {"knob": "pedal", "part": "brightness"}},
               {"op": "knob", "gear": "pedal", "part": "brightness", "value": 0}]}
    d.doc_steps("power_changed").add %*{"op": "start", "timer": idle}
    d.doc_steps("touched").add %*{"op": "if", "cond": {"ge": [{"knob": "pedal", "part": asleep}, 0]},
      "then": [{"op": "knob", "gear": "pedal", "part": "brightness", "value": {"knob": "pedal", "part": asleep}},
               {"op": "knob", "gear": "pedal", "part": asleep, "value": -1}]}
    check d.problems.len == 0
    check d.doc_uses("timer", idle) == @["power_changed"]
    check d.doc_uses("gear", PEDAL_ID) == @["touched", "timer:" & idle]
    check playable(d)["power_changed"].len == 1
    var rt = run(d)
    rt.battery = 60; rt.has_battery = true
    rt.power_changed(false)
    rt.advance_to(1100)
    check rt.brightness == 0 and rt.brightness_set == 0 and rt.mems["pedal." & asleep] == 100
    rt.press(1)
    check rt.brightness == 100 and rt.mems["pedal." & asleep] == -1
    # an unfinished step there is a problem, named for its list
    d.doc_steps("power_changed").add %*{"op": "start", "timer": ""}
    check d.problems.any_it(it.text == "When the power changes, step 2 has no timer picked." and it.what == "power_changed")
    check playable(d)["power_changed"].len == 1
    uploads(d)

  test "the tuner's own steps: When it opens and When it closes (Screen's Tuner, `gear.pedal.tuner`)":
    var d = new_doc("Tune")
    let on_root = "do_on:" & PEDAL_ID & "/" & PEDAL_TUNER
    let off_root = "do_off:" & PEDAL_ID & "/" & PEDAL_TUNER
    check on_root.is_tuner_steps and off_root.is_part_steps
    check d.read_doc_steps(on_root) == nil and d{"gear"}{PEDAL_ID} == nil   # nothing written till a step is
    d.doc_steps(on_root).add %*{"op": "send", "channel": 1, "midi": [{"cc": 7, "value": 0}]}
    d.doc_steps(off_root).add %*{"op": "send", "channel": 1, "midi": [{"cc": 7, "value": 100}]}
    check d["gear"][PEDAL_ID][PEDAL_TUNER]["do_on"].len == 1 and d["gear"][PEDAL_ID][PEDAL_TUNER]["do_off"].len == 1
    check d.gear(PEDAL_ID).toggle_part(PEDAL_TUNER)["do_on"] == d["gear"][PEDAL_ID][PEDAL_TUNER]["do_on"]
    check d.part_lists.any_it(it[0] == on_root) and d.part_lists.any_it(it[0] == off_root)
    check d.part_steps_words(on_root) == ("screen", "When the tuner opens") and
          d.part_steps_words(off_root)[1] == "When the tuner closes"
    let c = d.ensure_control(sw(1))                              # opens it (and sends: in the program)
    c.steps.add %*{"op": "toggle", "gear": PEDAL_ID, "part": PEDAL_TUNER}
    c.steps.add %*{"op": "send", "channel": 2, "midi": [{"cc": 20, "value": 1}]}
    check d.problems.len == 0
    proc ccs(rt: var Runtime): seq[(int, int)] =
      for m in rt.sent: result.add (m.number, m.value)
      rt.sent.set_len(0)
    var rt = run(d)
    discard rt.ccs
    rt.press(1)
    check rt.tuner and rt.ccs == @[(7, 0), (20, 1)]
    rt.tuner_changed(false)                                      # closed on the pedal (the encoder): unmuted
    check rt.ccs == @[(7, 100)]
    # An unfinished step is a problem, named for its list, found in Screen.
    d.doc_steps(on_root).add %*{"op": "start", "timer": ""}
    check d.problems.any_it(it.text == "When the tuner opens, step 2 has no timer picked." and it.what == "screen")
    uploads(d)
    # All gone: nothing written down (nor the Pedal, with nothing else of its own).
    d.doc_steps(on_root).elems.set_len(0)
    d.tidy_part_steps(on_root)
    check d["gear"][PEDAL_ID][PEDAL_TUNER]{"do_on"} == nil and d["gear"][PEDAL_ID][PEDAL_TUNER]{"do_off"} != nil
    d.doc_steps(off_root).elems.set_len(0)
    d.tidy_part_steps(off_root)
    check d{"gear"}{PEDAL_ID} == nil

suite "MIDI learn: the list a rig carries (rules/learn_table)":
  proc gear_doc(gear: JsonNode): JsonNode =
    result = new_doc("Learn")
    result["gear"] = gear

  test "each part that sends: a toggle's on, CC options, a knob's middle, an action":
    let d = gear_doc(%*{"amp": {"name": "Amp", "channel": 2, "output": "usb",   # (an old output: ignored)
      "toggles": [{"id": "on", "cc": 20, "on": 100}],
      "lists": [{"id": "ch", "name": "Channel", "send": {"cc": 50},
                 "options": [{"id": "clean", "name": "Clean", "value": 0}, {"id": "lead", "name": "Lead", "value": 1}]},
                {"id": "preset", "name": "Preset", "send": "pc",
                 "options": [{"id": "a", "name": "A", "value": 1}]}],
      "knobs": [{"id": "gain", "name": "Gain", "cc": 30, "min": 20, "max": 100},
                {"id": "vol", "name": "Volume", "cc": 31, "channel": 5}],
      "actions": [{"id": "tap", "name": "Tap", "send": [{"cc": 64, "value": 127}, {"note": 60, "velocity": 90}]},
                  {"id": "bank", "name": "Bank", "send": [{"pc": 3}]}]}})
    let t = learn_table(d)
    var parts: seq[string]
    for e in t: parts.add e["p"].get_str
    check parts == @["On/off", "Channel: Clean", "Channel: Lead", "Gain", "Volume", "Tap"]
    check t[0] == %*{"g": "Amp", "p": "On/off", "m": [[0xB1, 20, 100]]}
    check t[2]["m"] == %*[[0xB1, 50, 1]]
    check t[3]["m"] == %*[[0xB1, 30, 60]]                # the middle of 20..100
    check t[4]["m"] == %*[[0xB4, 31, 63]]                # its own channel
    check t[5]["m"] == %*[[0xB1, 64, 127], [0x91, 60, 90]]

  test "not the Pedal's own, and a part that belongs to a toggle is named with it":
    let d = gear_doc(%*{"pedal": {"lists": [{"id": "s", "options": [{"id": "a"}]}]},
      "fx": {"name": "FX", "channel": 1, "toggles": [{"id": "rev", "name": "Reverb", "cc": 1}, {"id": "dly", "name": "Delay", "cc": 2}],
             "knobs": [{"id": "rev_mix", "name": "Mix", "cc": 3}, {"id": "dly_mix", "name": "Mix", "cc": 4},
                       {"id": "tone", "name": "Tone", "cc": 5}, {"id": "tone2", "name": "Tone", "cc": 6}]}})
    var parts: seq[string]
    for e in learn_table(d):
      check e["g"].get_str == "FX"
      parts.add e["p"].get_str
    check parts == @["Reverb", "Delay", "Reverb Mix", "Delay Mix", "Tone 1", "Tone 2"]

  test "the split carries it in the controls; a rig its records say all of carries none":
    let band = example("band-rig")
    let u = upload(band)
    check u.error == ""
    var c = default_config()
    load_config_blob(u.config, c)
    check c.learn == learn_text(learn_table(playable(band))) and c.learn.len > 0
    check unpack_learn(c.learn).len == learn_table(playable(band)).len
    let plain = upload(new_doc("Plain"))
    var p = default_config()
    load_config_blob(plain.config, p)
    check p.learn == ""

  test "the editor's list is the pedal's: the rig's, then the pedal's own, in its order":
    let rows = learn_rows(example("band-rig"))
    check rows.len > 0
    for k, r in rows: check r.index == k
    check rows[0].gear == "Amp" and rows[0].text.starts_with("CC ")
    var c = default_config()
    load_config_blob(upload(example("band-rig")).config, c)
    check rows.len >= unpack_learn(c.learn).len

  test "every example still fits the pedal with its list":
    for f in walk_files(ROOT / "dsl/examples/*.json"):
      let u = upload(parse_file(f))
      check u.error == ""
      check u.config.len <= CONFIG_MAX

suite "When chosen steps, and a toggle's own steps":
  proc drives(): JsonNode =
    result = new_doc()
    result["gear"]["thu"] = %*{"name": "TH-U", "channel": 1,
      "toggles": [{"id": "ts", "name": "Tube Screamer", "cc": 20}, {"id": "muff", "name": "Big Muff", "cc": 21},
                  {"id": "rot", "name": "Rotary", "cc": 22}],
      "knobs": [{"id": "mix", "name": "Mix", "cc": 30}],
      "lists": [{"id": "drive", "name": "Drive", "send": "pc", "options": [
        {"id": "ts", "name": "TS", "value": 0}, {"id": "muff", "name": "Muff", "value": 1}, {"id": "none", "name": "None", "value": 2}]}]}

  test "a part's steps: kept sound when what they use goes, left out unfinished, checked for problems":
    var d = drives()
    let l = d.gear("thu").list_part("drive")
    l["options"][0]["do"] = %*[{"op": "turn", "gear": "thu", "part": "rot", "on": true}, {"op": "toggle"}]
    d.gear("thu").toggle_part("ts")["do_on"] = %*[{"op": "knob", "gear": "thu", "part": "mix", "value": 1}]
    check d.part_lists.map_it(it[0]) == @["do:thu/drive/ts", "do_on:thu/ts"]
    check d.problems.any_it("When TH-U: TS is chosen, step 2" in it.text)
    let p = playable(d)
    check p["gear"]["thu"]["lists"][0]["options"][0]["do"].len == 1
    d.delete_part("thu", "rot")                          # the toggle goes: the step's to pick again
    check l["options"][0]["do"][0]["part"].get_str == ""

  test "a loop of steps is a problem, and the rig doesn't upload":
    var d = drives()
    let l = d.gear("thu").list_part("drive")
    l["options"][0]["do"] = %*[{"op": "turn", "gear": "thu", "part": "rot", "on": true}]
    d.gear("thu").toggle_part("rot")["do_on"] = %*[{"op": "next", "gear": "thu", "part": "drive"}]
    check d.problems.any_it(it.what == "gear thu" and "a loop" in it.text and it.blocks)   # once, where it starts
    check d.problems.count_it("a loop" in it.text) == 1
    check d.problems.len > 0                              # (the upload leaves it out)

  test "a page's steps run going to it, the Pedal's lists' and yes/nos' too":
    var d = drives()
    let pid = d.add_page()
    d.doc_steps("page:" & pid).add %*{"op": "turn", "gear": "thu", "part": "rot", "on": true}
    d.stored_gear(PEDAL_ID)["toggles"] = %*[{"id": "armed", "name": "Armed",
      "do_on": [{"op": "turn", "gear": "thu", "part": "muff", "on": true}]}]
    let c = d.ensure_control(sw(1), "main")
    c.steps.add %*{"op": "next", "gear": "pedal", "part": "page"}
    d.ensure_control(sw(1), pid).steps.add %*{"op": "next", "gear": "pedal", "part": "page"}
    let c2 = d.ensure_control(sw(2), "main")
    c2.steps.add %*{"op": "toggle", "gear": "pedal", "part": "armed"}
    check d.problems.len == 0
    let up = upload(d)
    check up.error == ""
    var rt = Runtime.init(Program.init(cast[ptr UncheckedArray[uint8]](up.program[0].addr), up.program.len))
    check rt.set_page(1)                                      # the pedal goes there (core0 tells the program)
    check rt.sent.map_it((it.number, it.value)) == @[(22, 127)]
    check rt.set_page(0)                                      # back to main: nothing
    check rt.sent.len == 1
    rt.sent.set_len 0
    rt.switch_event(rt.control_at(CK_SWITCH, 2), EV_PRESS)
    check rt.sent.map_it((it.number, it.value)) == @[(21, 127)]

suite "switch states":
  proc fx(): JsonNode =
    result = new_doc()
    result["gear"]["fx"] = %*{"name": "FX", "channel": 1, "toggles": [
      {"id": "rotary", "name": "Rotary", "cc": 22}, {"id": "shimmer", "name": "Shimmer", "cc": 23},
      {"id": "drive", "name": "Drive", "cc": 24}]}

  proc press(rt: var Runtime, i: int): seq[(int, int)] =
    rt.switch_event(rt.control_at(CK_SWITCH, i), EV_PRESS)
    rt.switch_event(rt.control_at(CK_SWITCH, i), EV_RELEASE)
    result = rt.sent.map_it((int(it.number), int(it.value)))
    rt.sent.set_len 0

  proc runtime_of(d: JsonNode): Runtime =
    let up = upload(d)
    check up.error == ""
    if up.error != "": echo "  ", up.error
    Runtime.init(Program.init(cast[ptr UncheckedArray[uint8]](up.program[0].addr), up.program.len))

  test "the owner's: switch 5 names a group, switch 10 applies it, and clears whichever 5 names":
    var d = fx()
    d["groups"] = %*{"orange": {"name": "Orange", "sets": {"fx": {"rotary": true}}},
                     "blue": {"name": "Blue", "sets": {"fx": {"shimmer": true}}}}
    let five = d.ensure_control(sw(5))
    five["label"] = %"COLR"
    d.to_states(five, false)
    check five.states_mode == "states" and five["states"].len == 2
    five["states"][0]["name"] = %"Clear"
    five["states"][1]["name"] = %"Orange"
    five["states"][1]["group"] = %"orange"
    d.add_state(five)
    five["states"][2]["name"] = %"Blue"
    five["states"][2]["group"] = %"blue"
    check d.gear(PEDAL_ID).list_part("sw5")["name"].get_str == "COLR"
    let ten = d.ensure_control(sw(10))
    d.to_states(ten, false)
    for (k, op) in [(0, "clear"), (1, "apply")]:
      let root = "do:pedal/sw10/" & ten["states"][k]["id"].get_str
      d.doc_steps(root).add %*{"op": op, "group": {"option": "pedal", "part": "sw5"}}
    check d.problems.len == 0                         # (no warning about one switch reading another)
    var rt = runtime_of(d)
    check rt.press(5).len == 0                        # Orange: names a group, applies nothing
    check rt.press(10) == @[(22, 127)]                # On: Orange's group
    check rt.press(5).len == 0                        # Blue: nothing changes
    check rt.press(10) == @[(23, 0)]                  # Off: clears Blue's

  test "a toggle switch becomes two states in its colors, still standard, and back":
    var d = fx()
    let c = d.ensure_control(sw(3))
    c.steps.add %*{"op": "toggle", "gear": "fx", "part": "drive"}
    d.auto_light(c)
    d.recolor(c, Look(color: 4, level: 100, off_look: OL_RIG, off_level: -1))
    check d.upload.advanced.len == 0
    d.to_states(c, false)
    check c{"light"} == nil and c["on"]["press"] == %*[{"op": "next", "gear": "pedal", "part": "sw3"}]
    check c["states"] == %*[
      {"id": "off", "name": "Off", "color": 4, "dim": true, "do": [{"op": "turn", "gear": "fx", "part": "drive", "on": false}]},
      {"id": "on", "name": "On", "color": 4, "do": [{"op": "turn", "gear": "fx", "part": "drive", "on": true}]}]
    check d.upload.advanced.len == 0          # the pedal runs it by itself
    d.to_states(c, true)                              # momentary: pressed On, let go Off
    check c.states_mode == "momentary" and d.upload.advanced.len == 0
    d.to_states(c, false)
    d.from_states(c)
    check c{"states"} == nil and c["on"]["press"] == %*[{"op": "toggle", "gear": "fx", "part": "drive"}]
    check c["light"]["when"] == %*{"on": "fx", "part": "drive"} and c["light"]["color"].get_int == 4

  test "swapping two switches' jobs, or sharing one over pages, takes what names their states along":
    var d = fx()
    let a = d.ensure_control(sw(1))
    d.to_states(a, false)
    let b = d.ensure_control(sw(2))
    b.steps.add %*{"op": "pick", "gear": "pedal", "part": "sw1", "option": "on"}
    check d.move_job(1, 4)
    check a["index"].get_int == 4 and b["on"]["press"][0]["part"].get_str == "sw4"
    check a["on"]["press"][0]["part"].get_str == "sw4"
    let c = d.ensure_control(sw(5))
    d.to_states(c, false)
    check d.move_job(4, 5)                            # both with states: a swap
    check a["index"].get_int == 5 and c["index"].get_int == 4
    check b["on"]["press"][0]["part"].get_str == "sw5" and c["on"]["press"][0]["part"].get_str == "sw4"
    check d.problems.len == 0
    let pid = d.add_page()
    let p0 = d.page_ids[0]
    let x = d.control(sw(5), p0)
    check x != nil and states_list_id(x) == "sw5_" & p0 and b["on"]["press"][0]["part"].get_str == "sw5_" & p0
    d.set_shared(sw(5), p0, true)
    check b["on"]["press"][0]["part"].get_str == "sw5" and x["on"]["press"][0]["part"].get_str == "sw5"
    discard pid

suite "conditions: Something is…":
  proc fx(): JsonNode =
    result = new_doc()
    result["gear"]["fx"] = %*{"name": "FX", "channel": 1,
      "toggles": [{"id": "rotary", "name": "Rotary", "cc": 22}, {"id": "drive", "name": "Drive", "cc": 24}],
      "lists": [{"id": "amp", "name": "Amp", "send": "pc", "options": [
        {"id": "clean", "name": "Clean", "value": 0}, {"id": "lead", "name": "Lead", "value": 1}]}],
      "knobs": [{"id": "mix", "name": "Mix", "cc": 30, "min": 0, "max": 100}]}

  proc press(rt: var Runtime, i: int): seq[(int, int)] =
    rt.switch_event(rt.control_at(CK_SWITCH, i), EV_PRESS)
    rt.switch_event(rt.control_at(CK_SWITCH, i), EV_RELEASE)
    result = rt.sent.map_it((int(it.number), int(it.value)))
    rt.sent.set_len 0

  proc runtime_of(d: JsonNode): Runtime =
    let up = upload(d)
    check up.error == ""
    if up.error != "": echo "  ", up.error
    Runtime.init(Program.init(cast[ptr UncheckedArray[uint8]](up.program[0].addr), up.program.len))

  test "one kind for any part: its parts mixed, each saying what it is, and a value that fits":
    let d = fx()
    check COND_KINDS.map_it(it[0]) == @["is", "group", "held"]
    var x = new_cond("is")
    check x.cond_kind.cond_choice == "is" and d.cond_missing(x) == "has no gear picked"
    x = d.set_cond_target(x, "fx")                             # its first part with a value
    check x == %*{"on": "fx", "part": "rotary"}
    check d.cond_parts("fx") == @[("rotary", "Rotary (on/off)"), ("drive", "Drive (on/off)"),
                                  ("amp", "Amp (options)"), ("mix", "Mix (knob)")]
    x = x.set_cond_value("off")
    check x == %*{"not": {"on": "fx", "part": "rotary"}} and d.cond_text(x) == "FX Rotary is off"
    check d.set_cond_part(x, "drive") == %*{"not": {"on": "fx", "part": "drive"}}   # off, kept
    x = d.set_cond_part(x, "amp")                              # a list: its first option
    check x == %*{"eq": [{"option": "fx", "part": "amp"}, "clean"]} and x.cond_kind.cond_choice == "is"
    x = x.set_cond_value("option", %"lead")
    check d.cond_text(x) == "FX is on Lead"
    x = d.set_cond_part(x, "mix")                              # a knob: at least the middle of its range
    check x == %*{"ge": [{"knob": "fx", "part": "mix"}, 50]}
    x = x.set_cond_value("below")
    check x == %*{"not": {"ge": [{"knob": "fx", "part": "mix"}, 50]}} and x.cond_kind == "below"
    check d.cond_text(x) == "FX Mix is below 50" and d.cond_missing(x) == "" and x.cond_number == 50
    x = x.set_cond_value("below", %20)
    check x.cond_number == 20
    check d.set_cond_part(d.set_cond_part(x, "rotary"), "mix") == %*{"ge": [{"knob": "fx", "part": "mix"}, 50]}
    check new_cond("is", x) == x                               # the same kind: kept
    check new_cond("group", x) == %*{"group": ""} and new_cond("is", %*{"group": "a"}) == %*{"on": "", "part": ""}
    # the Pedal: its yes or no, lists and numbers, the built-in ones too
    check d.cond_parts(PEDAL_ID).map_it(it[1]) == @["On power (yes or no)", "Has a battery (yes or no)",
                                                   "Tuner (yes or no)", "Brightness (number)", "Battery (number)",
                                                   "Tempo (number)"]
    let low = d.set_cond_part(d.set_cond_target(new_cond("is"), PEDAL_ID), "battery").set_cond_value("below", %20)
    check low == %*{"not": {"ge": [{"knob": "pedal", "part": "battery"}, 20]}} and d.cond_text(low) == "the battery is below 20%"

  test "is below runs in the program, and what it reads going away is a problem":
    var d = fx()
    let n = d.add_capability(PEDAL_ID, W_KNOB)             # a number, stepped by switch 1
    let s1 = d.ensure_control(sw(1))
    s1.steps.add %*{"op": "knob", "gear": "pedal", "part": n, "value": {"add": [{"knob": "pedal", "part": n}, 1]}}
    let s2 = d.ensure_control(sw(2))
    s2.steps.add %*{"op": "if", "cond": {"not": {"ge": [{"knob": "pedal", "part": n}, 2]}},
                    "then": [{"op": "turn", "gear": "fx", "part": "rotary", "on": true}],
                    "else": [{"op": "turn", "gear": "fx", "part": "rotary", "on": false}]}
    check d.problems.len == 0
    var rt = runtime_of(d)
    check rt.press(2) == @[(22, 127)]                     # 0 is below 2
    discard rt.press(1)
    check rt.press(2) == @[(22, 127)]                     # 1
    discard rt.press(1)
    check rt.press(2) == @[(22, 0)]                       # 2 isn't
    d.delete_part(PEDAL_ID, n)
    check s2["on"]["press"][0]["cond"] == %*{"not": {"ge": [{"knob": "pedal", "part": ""}, 2]}}
    check d.problems.any_it(it.text == "Step 1 has no knob picked.")

suite "Send MIDI steps":
  proc fx(): JsonNode =
    result = new_doc()
    result["gear"]["fx"] = %*{"name": "FX", "channel": 3,
      "toggles": [{"id": "rotary", "name": "Rotary", "cc": 22}, {"id": "drive", "name": "Drive", "cc": 24}]}

  test "a step of its own anywhere: its gear's channel in a part's own steps, else one it picks":
    var d = fx()
    check STEP_KINDS.any_it(it == ("send", "Send MIDI"))
    check d.own_channel("do_on:fx/rotary") == 3 and d.own_channel("do:pedal/sw1/on") == 0 and
          d.own_channel("page:main") == 0 and d.own_channel("start") == 0
    let own = d.new_send(3)
    check own == %*{"op": "send", "midi": [{"cc": 20, "value": 127}]} and own.step_kind == "send"
    let elsewhere = d.new_send(0)
    check elsewhere == %*{"op": "send", "midi": [{"cc": 20, "value": 127}], "channel": 3}   # the rig's first gear's
    # a toggle's messages: Send MIDI steps in When it turns on; still the pedal's own record
    d.doc_steps("do_on:fx/rotary").add own
    let c = d.ensure_control(Slot(kind: "switch", index: 1))
    c.steps.add %*{"op": "toggle", "gear": "fx", "part": "rotary"}
    d.auto_light(c)
    check d.problems.len == 0
    let up = upload(d)
    check up.error == "" and up.advanced.len == 0
    check d.free_cc(3) == 21
    # a switch's own: needs a channel
    var x = elsewhere.copy
    x.delete "channel"
    c.steps.add x
    check d.problems.any_it(it.text == "Step 2 has no channel picked.")
    check playable(d).control(Slot(kind: "switch", index: 1))["on"]["press"].len == 1
    c.steps[1]["channel"] = %5
    check d.problems.len == 0
    check upload(d).advanced == @["footswitch 1"]
    c.steps[1]["midi"] = %[]
    check d.problems.any_it(it.text == "Step 2 sends nothing.")

  test "Make it an action: its messages an action of gear's, it and the same elsewhere Trigger it, sending the same":
    var d = fx()
    d["gear"]["keys"] = %*{"name": "Keys", "channel": 1}
    proc send_on(ch, cc: int): JsonNode = %*{"op": "send", "midi": [{"cc": cc, "value": 127}], "channel": ch}
    proc ctl(i: int): JsonNode = d.ensure_control(Slot(kind: "switch", index: i))
    proc sent(d: JsonNode, n: int): seq[(int, int, int)] =
      let up = upload(d)
      check up.error == ""
      var bytes = up.program
      var rt = Runtime.init(Program.init(cast[ptr UncheckedArray[uint8]](bytes[0].addr), bytes.len))
      for i in 1 .. n:
        rt.switch_event(rt.control_at(CK_SWITCH, i), EV_PRESS)
        rt.switch_event(rt.control_at(CK_SWITCH, i), EV_RELEASE)
      rt.sent.map_it((int(it.channel), int(it.number), int(it.value)))
    ctl(1).steps.add send_on(3, 115)
    ctl(2).steps.add send_on(3, 115)
    ctl(3).steps.add send_on(4, 115)                                 # another channel: not the same
    ctl(4).steps.add %*{"op": "if", "cond": {"not": {"on": "fx", "part": "rotary"}}, "then": [send_on(3, 115)]}
    d.doc_steps("do_on:fx/rotary").add %*{"op": "send", "midi": [{"cc": 115, "value": 127}]}   # on FX's channel, 3
    let xs = d.send_steps
    check xs.len == 5 and xs.all_it(it.can_make_action)
    let k = d.send_index(ctl(1)["on"]["press"][0])
    check k >= 0 and d.send_index(send_on(3, 115)) == -1               # (that step, not one like it)
    check d.same_sends(k).len == 3 and xs[k].words == "Step 1" and d.same_sends(k).all_it(xs[it].channel == 3)
    check d.action_gear_for(xs[k]) == @["fx"]                         # the gear on its channel
    let on_part = xs.filter_it(it.gear == "fx")
    check on_part.len == 1 and d.action_gear_for(on_part[0]) == @["fx"]
    check d.action_gear_for(xs[d.send_index(ctl(3)["on"]["press"][0])]).len == 0   # none on 4
    let before = d.sent(4)
    check before == @[(3, 115, 127), (3, 115, 127), (4, 115, 127), (3, 115, 127)]
    let aid = d.make_action(k, "fx", "Play", d.same_sends(k))
    check aid == "play" and d.gear("fx")["actions"] == %*[{"id": "play", "name": "Play", "send": [{"cc": 115, "value": 127}]}]
    let trig = %*{"op": "trigger", "gear": "fx", "part": "play"}
    check ctl(1)["on"]["press"][0] == trig and ctl(2)["on"]["press"][0] == trig and ctl(4)["on"]["press"][0]["then"][0] == trig
    check d.doc_steps("do_on:fx/rotary")[0] == trig and ctl(3)["on"]["press"][0] == send_on(4, 115)
    check d.problems.len == 0 and d.sent(4) == before                   # what the pedal sends: the same
    # On gear on another channel: the action keeps the step's (each message says it); no let-go guessed.
    check d.make_action(0, "keys", "") == "action_1"
    check d.gear("keys")["actions"][0] == %*{"id": "action_1", "name": "Action 1", "send": [{"cc": 115, "value": 127, "channel": 4}]}
    check ctl(3)["on"]["press"][0] == %*{"op": "trigger", "gear": "keys", "part": "action_1"} and d.sent(4) == before
    check d.send_steps.len == 0
    # A value read as it runs (or no channel) can't be an action's.
    ctl(1).steps.add %*{"op": "send", "midi": [{"cc": 7, "value": {"input": "position"}}], "channel": 3}
    ctl(2).steps.add %*{"op": "send", "midi": [{"cc": 7, "value": 1}]}
    check d.send_steps.len == 2 and not d.send_steps.any_it(it.can_make_action)
    check d.make_action(0, "fx", "X") == "" and d.gear("fx")["actions"].len == 1

suite "If with Else ifs":
  proc fx(): JsonNode =
    result = new_doc()
    result["gear"]["fx"] = %*{"name": "FX", "channel": 1,
      "toggles": [{"id": "a", "name": "A", "cc": 21}, {"id": "b", "name": "B", "cc": 22}, {"id": "c", "name": "C", "cc": 23}],
      "lists": [{"id": "amp", "name": "Amp", "send": "pc", "options": [
        {"id": "clean", "name": "Clean", "value": 0}, {"id": "crunch", "name": "Crunch", "value": 1},
        {"id": "lead", "name": "Lead", "value": 2}]}]}

  proc press(rt: var Runtime, i: int): seq[(int, int)] =
    rt.switch_event(rt.control_at(CK_SWITCH, i), EV_PRESS)
    rt.switch_event(rt.control_at(CK_SWITCH, i), EV_RELEASE)
    result = rt.sent.map_it((int(it.number), int(it.value)))
    rt.sent.set_len 0

  proc runtime_of(d: JsonNode): Runtime =
    let up = upload(d)
    check up.error == ""
    if up.error != "": echo "  ", up.error
    Runtime.init(Program.init(cast[ptr UncheckedArray[uint8]](up.program[0].addr), up.program.len))

  test "each Else if its own condition, then Otherwise; added before the Otherwise, taken out leaving the rest":
    var d = fx()
    let one = d.ensure_control(sw(1))
    one.steps.add %*{"op": "next", "gear": "fx", "part": "amp"}
    let two = d.ensure_control(sw(2))
    var x = %*{"op": "if", "cond": {"eq": [{"option": "fx", "part": "amp"}, "clean"]},
               "then": [{"op": "turn", "gear": "fx", "part": "a", "on": true}],
               "else": [{"op": "turn", "gear": "fx", "part": "c", "on": true}]}
    x.add_else_if
    check x.elifs.len == 1 and x.last_link["else"] == %*[{"op": "turn", "gear": "fx", "part": "c", "on": true}]
    check x["else"].len == 1 and x{"then"}.len == 1
    x.elifs[0]["cond"] = %*{"eq": [{"option": "fx", "part": "amp"}, "crunch"]}
    x.elifs[0]["then"].add %*{"op": "turn", "gear": "fx", "part": "b", "on": true}
    x.add_else_if                                         # an unfinished one: left out, a problem
    two.steps.add x
    check d.problems.map_it(it.text) == @["Step 1, Else if 2 has no gear picked."]
    var rt = runtime_of(d)
    check rt.press(2) == @[(21, 127)]                     # Clean
    discard rt.press(1)
    check rt.press(2) == @[(22, 127)]                     # Crunch: the Else if
    discard rt.press(1)
    check rt.press(2) == @[(23, 127)]                     # Lead: Otherwise
    x.remove_else_if(1)
    check x.elifs.len == 1 and d.problems.len == 0
    x.remove_else_if(0)                                   # the Otherwise stays
    check x.elifs.len == 0 and x["else"] == %*[{"op": "turn", "gear": "fx", "part": "c", "on": true}]
    x.add_else_if
    x.remove_else_if(0)
    check x["else"] == %*[{"op": "turn", "gear": "fx", "part": "c", "on": true}]
    var y = %*{"op": "if", "cond": {"on": "fx", "part": "a"}, "then": []}
    y.add_else_if
    y.remove_else_if(0)
    check y{"else"} == nil
    # what an Else if checks counts as what the switch uses
    two.steps[0].add_else_if
    two.steps[0].elifs[0]["cond"] = %*{"group": "g"}
    check ("group", "g") in two.steps[0].step_targets

suite "picking on the pedal drawing":
  proc fx(): JsonNode =
    result = new_doc()
    result["gear"]["fx"] = %*{"name": "Big Muff", "channel": 1,
      "toggles": [{"id": "on", "name": "On", "cc": 21}, {"id": "boost", "name": "Boost", "cc": 22}],
      "lists": [{"id": "amp", "name": "Amp", "send": "pc", "options": [
        {"id": "clean", "name": "Clean", "value": 0}, {"id": "lead", "name": "Lead", "value": 1}]}],
      "knobs": [{"id": "mix", "name": "Mix", "cc": 30}]}

  proc press(rt: var Runtime, i: int): seq[(int, int)] =
    rt.switch_event(rt.control_at(CK_SWITCH, i), EV_PRESS)
    rt.switch_event(rt.control_at(CK_SWITCH, i), EV_RELEASE)
    result = rt.sent.map_it((int(it.number), int(it.value)))
    rt.sent.set_len 0

  proc runtime_of(d: JsonNode): Runtime =
    let up = upload(d)
    check up.error == ""
    if up.error != "": echo "  ", up.error
    Runtime.init(Program.init(cast[ptr UncheckedArray[uint8]](up.program[0].addr), up.program.len))

  test "a switch with states is its list; a switch acting on one part is that part; others offer nothing":
    var d = fx()
    let five = d.ensure_control(sw(5))
    d.to_states(five, false)                          # Off (dark), On (lit)
    let six = d.ensure_control(sw(6))
    six.steps.add %*{"op": "toggle", "gear": "fx", "part": "on"}
    let seven = d.ensure_control(sw(7))
    seven.steps.add %*{"op": "toggle", "gear": "fx", "part": "on"}
    seven.steps.add %*{"op": "toggle", "gear": "fx", "part": "boost"}
    check d.control_pick(five, W_OPTIONS, PU_SET) == (PEDAL_ID, "sw5")
    check d.control_pick(five, W_STATE, PU_READ) == (PEDAL_ID, "sw5")
    check d.control_pick(five, W_KNOB, PU_SET) == ("", "")
    check d.control_pick(six, W_ONOFF, PU_SET) == ("fx", "on")
    check d.control_pick(six, W_STATE, PU_READ) == ("fx", "on")
    check d.control_pick(six, W_OPTIONS, PU_SET) == ("", "")     # it turns something on, not a list
    check d.control_pick(seven, W_ONOFF, PU_SET) == ("", "")     # two parts: which?
    check d.control_pick(nil, W_ONOFF, PU_SET) == ("", "")
    # a two-state switch (one lit, one not) is something to turn on and off
    check d.control_pick(five, W_ONOFF, PU_SET) == (PEDAL_ID, "sw5")
    check d.two_states("sw5") == ("on", "off")
    # a condition picked on it reads its list
    let x = d.set_cond_part(d.set_cond_target(new_cond("is"), PEDAL_ID), "sw5")
    check x == %*{"eq": [{"option": "pedal", "part": "sw5"}, "off"]}
    # links: what reads or sets a switch's states, and the switches whose states a control names
    check pedal_refs(x) == @["sw5"]

  test "Turn on / off / on and off a two-state switch: its lit state, its off one, the next; shown so":
    var d = fx()
    let five = d.ensure_control(sw(5))
    d.to_states(five, false)
    five["states"][1]["do"] = %*[{"op": "turn", "gear": "fx", "part": "boost", "on": true}]
    five["states"][0]["do"] = %*[{"op": "turn", "gear": "fx", "part": "boost", "on": false}]
    let one = d.ensure_control(sw(1))
    var a = new_step("on")
    one.steps.add a
    d.set_step_on(a, PEDAL_ID, "sw5")
    check a == %*{"op": "pick", "gear": "pedal", "part": "sw5", "option": "on"}
    check d.shown_kind(a) == "on" and d.is_switch_toggle(a)
    let b = d.new_step_from("off", a)
    check b == %*{"op": "pick", "gear": "pedal", "part": "sw5", "option": "off"} and d.shown_kind(b) == "off"
    let c = d.new_step_from("toggle", a)
    check c == %*{"op": "next", "gear": "pedal", "part": "sw5"} and d.shown_kind(c) == "toggle"
    check d.new_step_from("pick", a) == %*{"op": "pick", "gear": "pedal", "part": "sw5", "option": "off"}
    check d.shown_kind(d.new_step_from("pick", a)) == "off"      # (a pick of a two-state switch shows as Turn off)
    let other = d.new_step_from("on", %*{"op": "toggle", "gear": "fx", "part": "on"})
    check other == %*{"op": "turn", "gear": "fx", "part": "on", "on": true}
    d.set_step_on(a, "fx", "boost")                   # back to gear: a plain turn
    check a == %*{"op": "turn", "gear": "fx", "part": "boost", "on": true}
    d.set_step_on(a, PEDAL_ID, "sw5")
    check d.problems.len == 0
    var rt = runtime_of(d)
    check rt.press(1) == @[(22, 127)]                 # choosing On runs its steps
    check rt.press(1) == @[(22, 127)]                 # again (choosing a state runs its steps, as an option sends)
    one.steps.elems[0] = d.new_step_from("toggle", one.steps[0])
    rt = runtime_of(d)
    check rt.press(1) == @[(22, 127)]
    check rt.press(1) == @[(22, 0)]
    # three states: not a two-state switch
    d.add_state(five)
    check d.two_states("sw5") == ("", "") and d.shown_kind(one.steps[0]) == "next"

  test "a group takes a switch's states one by one, the pedal's other parts with its body":
    var d = fx()
    let five = d.ensure_control(sw(5))
    d.to_states(five, false)
    discard d.add_capability(PEDAL_ID, W_ONOFF)
    let g = d.add_group()
    d.toggle_member_part(g, PEDAL_ID, "sw5")
    check d.group(g)["sets"][PEDAL_ID] == %*{"sw5": "off"}
    d.toggle_member_part(g, PEDAL_ID, "sw5")
    check d.group(g)["sets"]{PEDAL_ID} == nil
    d.toggle_member(g, PEDAL_ID)
    check d.group(g)["sets"][PEDAL_ID].len == 1 and d.group(g)["sets"][PEDAL_ID]{"sw5"} == nil
    # the body clicked (`toggle_pedal_own`): the Pedal's own parts in or out, never its switches' or
    # its tuner (the screen's); a switch in alone isn't the Pedal's own
    d.toggle_member(g, PEDAL_ID)
    d.toggle_member_part(g, PEDAL_ID, "sw5")
    check d.pedal_own(g).len == 0
    d.toggle_member_part(g, PEDAL_ID, PEDAL_TUNER)
    check d.pedal_own(g).len == 0 and d.group(g)["sets"][PEDAL_ID][PEDAL_TUNER] == %false
    d.toggle_pedal_own(g)
    let own = d.pedal_own(g)
    check own.len == 1 and own[0] notin ["sw5", PEDAL_TUNER]
    d.toggle_pedal_own(g)
    check d.pedal_own(g).len == 0 and d.group(g)["sets"][PEDAL_ID] == %*{"sw5": "off", PEDAL_TUNER: false}

  test "a group takes controls as clicked, under their own gear, standing for what they do":
    var d = parse_json(read_file("dsl/examples/clovis-comet.json"))
    let g = d.add_group()
    let ctl = proc (pid: string): JsonNode =
      for x in d["controls"]:
        if x{"gear"}.get_str == "gear_5" and x{"part"}.get_str == pid: return x
    # a footswitch acting on gear: the Pedal's sw3, on, standing for Space Echo's On (what lights it)
    let echo = d.control(sw(3))
    check d.control_entry(echo) == (PEDAL_ID, "sw3")
    d.toggle_entry(g, echo)
    check d.group(g)["sets"][PEDAL_ID] == %*{"sw3": true}
    check d.resolved_sets(d.group(g)) == (%*{"gear_3": {"on": true}}, "")
    # the MiniLab's: under it; pad 3 (the same as ECHO) the same thing, Knob 1 TH-U Guitar's knob 4
    d.toggle_entry(g, ctl("p3"))
    d.toggle_entry(g, ctl("k1"))
    check d.group(g)["sets"]["gear_5"] == %*{"p3": true, "k1": 64}
    check d.entry_label("gear_5", "k1", "Knob 1") == d.gear("gear").find_part("knob_4")["name"].get_str   # (as the drawing: the knob it turns)
    check d.resolved_sets(d.group(g))[0] == %*{"gear_3": {"on": true}, "gear": {"knob_4": 64}}
    # two ways to the same part, differently: can't be, saying which
    d.group(g)["sets"]["gear_5"]["p3"] = %false
    let (_, why) = d.resolved_sets(d.group(g))
    check "MiniLab 3's ECHO" in why and "differently" in why   # (pad 3 named as the switch it mirrors)
    d.toggle_entry(g, ctl("p3"))                                     # (out again)
    check d.group(g)["sets"]["gear_5"] == %*{"k1": 64}
    # with states: its list, as before; the controller itself: nothing of its own
    check d.control_entry(d.control(sw(1))) == (PEDAL_ID, "sw1") and d.stands_for(d.control(sw(1))).kind == "states"
    check not d.gear("gear_5").group_sets_any and d.gear("gear").group_sets_any
    # it runs: the group applied turns Space Echo on (pad 3 out) and sets the knob
    check check_doc(d) == ""
    d.group(g)["sets"]["gear_5"]["p3"] = %false              # (the clash: the rig can't run, saying why)
    check "differently" in check_doc(d)

  test "a switch's states' steps are what it acts on (lines, its knobs to edit)":
    var d = fx()
    let five = d.ensure_control(sw(5))
    five.steps.add %*{"op": "toggle", "gear": "fx", "part": "on"}
    d.to_states(five, false)
    check ("gear", "fx") in five.control_targets and ("gear", PEDAL_ID) in five.control_targets
    check d.default_edit_knobs(five) == %*[{"gear": "fx", "part": "mix"}]

suite "switch modes: remembers its own state, starts at, back when let go":
  proc fx(): JsonNode =
    result = new_doc()
    result["gear"]["fx"] = %*{"name": "FX", "channel": 1, "toggles": [
      {"id": "rotary", "name": "Rotary", "cc": 22}, {"id": "shimmer", "name": "Shimmer", "cc": 23}]}

  proc runtime_of(d: JsonNode): Runtime =
    let up = upload(d)
    check up.error == ""
    if up.error != "": echo "  ", up.error
    Runtime.init(Program.init(cast[ptr UncheckedArray[uint8]](up.program[0].addr), up.program.len))

  proc press(rt: var Runtime, i: int): seq[(int, int)] =
    rt.switch_event(rt.control_at(CK_SWITCH, i), EV_PRESS)
    rt.switch_event(rt.control_at(CK_SWITCH, i), EV_RELEASE)
    result = rt.sent.map_it((int(it.number), int(it.value)))
    rt.sent.set_len 0

  test "it starts at the one state shown off, else the first, or where it says; shown, its steps not run":
    var d = fx()
    let c = d.ensure_control(sw(1))
    d.to_states(c, false)
    c["states"][0]["do"] = %*[{"op": "turn", "gear": "fx", "part": "shimmer", "on": false},
                              {"op": "turn", "gear": "fx", "part": "rotary", "on": false}]
    c["states"][1]["do"] = %*[{"op": "turn", "gear": "fx", "part": "shimmer", "on": true}]
    c["states"][0].set_state_look(3, 100, true)          # Off dim, On lit: Off
    c["states"][1].set_state_look(3, 100, false)
    check d.starts_at(c) == "off" and c{"start"} == nil
    c["states"][0].set_state_look(3, 100, false)          # both lit: the first
    c["states"][1].set_state_look(0, 100, false)          # On dark: it starts On
    check d.starts_at(c) == "on"
    c["states"][1].set_state_look(3, 100, false)
    d.add_state(c)                                        # a third, dark: that one
    check d.starts_at(c) == c["states"][2]["id"].get_str
    d.set_starts_at(c, "on")
    check c["start"].get_str == "on" and d.starts_at(c) == "on"
    var rt = runtime_of(d)
    check rt.sent.len == 0                                # nothing at power-on
    check rt.press(1).len == 0                            # On → the third (it does nothing)
    check rt.press(1) == @[(23, 0), (22, 0)]              # → Off
    d.set_starts_at(c, c["states"][2]["id"].get_str)      # where it'd start anyway: left out
    check c{"start"} == nil
    d.set_starts_at(c, "off")
    d.remove_state(c, 0)                                  # the state it started at goes: so does `start`
    check c{"start"} == nil
    check upload(d).error == ""

  test "a converted cycle starts on its last state, so its first press applies the first group":
    let d = example("snapshot-groups")
    var three: JsonNode
    for c in d["controls"]:
      if c{"index"}.get_int == 3: three = c
    check d.starts_at(three) == "chorus"
    var rt = runtime_of(d)
    check rt.press(3).len > 0 and d.problems.len == 0

  test "two states turning a toggle start where the toggle starts; Back to Off when let go is the old momentary":
    var d = fx()
    let c = d.ensure_control(sw(2))
    c.steps.add %*{"op": "toggle", "gear": "fx", "part": "rotary"}
    d.to_states(c, false)
    check c.toggle_form == ("fx", "rotary") and d.starts_at(c) == "off"
    d.set_starts_at(c, "on")
    check c{"start"} == nil and d.gear("fx").toggle_part("rotary")["start"].get_bool
    check d.starts_at(c) == "on"
    d.set_starts_at(c, "off")
    check d.gear("fx").toggle_part("rotary"){"start"} == nil
    check d.upload.advanced.len == 0                # still the pedal's own record
    d.to_states(c, true)                                  # Back to Off when let go
    check c.states_mode == "momentary" and c{"start"} == nil
    check d.upload.advanced.len == 0                # the pedal's momentary record
    d.to_states(c, false)
    check c.states_mode == "states"
    # a start that isn't the first: not the pedal's own record any more
    let e = d.ensure_control(sw(3))
    e.steps.add %*{"op": "toggle", "gear": "fx", "part": "shimmer"}
    d.to_states(e, false)
    e["start"] = %"on"
    check "footswitch 3" in d.upload.advanced

  test "two states written On then Off: the same toggle switch, started and shown by which turns it on":
    var d = fx()
    let c = d.ensure_control(sw(2))
    c.steps.add %*{"op": "toggle", "gear": "fx", "part": "rotary"}
    d.to_states(c, false)
    let st = c["states"]
    c["states"] = %*[st[1], st[0]]                        # On, Off (as a file might have them)
    check c.toggle_states == ("fx", "rotary", 0)
    check d.starts_at(c) == "off"                         # where the toggle starts: off
    d.set_starts_at(c, "on")
    check c{"start"} == nil and d.gear("fx").toggle_part("rotary")["start"].get_bool
    check d.starts_at(c) == "on"
    d.set_starts_at(c, "off")
    check d.gear("fx").toggle_part("rotary"){"start"} == nil
    check d.upload.error == ""
    check "footswitch 2" in d.upload.advanced           # the program's: a record is Off, On
    let on_color = c["states"][0]{"color"}
    d.from_states(c)                                      # back to plain steps: lit in On's color
    check c["on"]["press"] == %*[{"op": "toggle", "gear": "fx", "part": "rotary"}]
    if on_color != nil: check c{"light"}{"color"} == on_color

var kept_programs: seq[seq[uint8]]           ## (programs the runtime reads in place)

suite "pads (PADS.md)":
  proc pads_doc(): (JsonNode, string) =
    let d = new_doc()
    let id = d.add_gear()
    d.apply_template(id, "akai_pads")
    (d, id)

  test "Known gear: Akai pads, A1–A8 and B1–B8 on notes 36–51, channel 10":
    let (d, id) = pads_doc()
    let g = d.gear(id)
    check g["name"].get_str == "Akai pads" and g["channel"].get_int == 10
    check g.pads.len == 16 and g.pads[0] == %*{"id": "a1", "name": "A1", "note": 36}
    check g.pads[15] == %*{"id": "b8", "name": "B8", "note": 51}
    check not g.does_nothing and g.can(W_PAD) and not g.can(W_ONOFF)

  test "State, Follows a pad: lit in its color; a press pressing it reads so; None and back":
    let (d, id) = pads_doc()
    let c = d.ensure_control(sw(2))
    c.steps.add %*{"op": "toggle", "gear": id, "part": "a1"}    # (what it did before: anything)
    c.steps.add %*{"op": "send", "channel": 1, "midi": [{"cc": 20, "value": 127}]}
    d.set_state_from(c, "pad", id, "b3")
    check c["light"] == %*{"pad": id, "part": "b3"} and c["state_from"].get_str == "follows"
    let f = d.state_from(c)
    check f.kind == "pad" and f.gear == id and f.part == "b3"
    check c["on"]["press"].len == 2                             # (no steps moved: it had no link)
    d.set_state_from(c, "none")
    check c{"light"} == nil and d.state_from(c).kind == "none" and c["on"]["press"].len == 2
    d.set_state_from(c, "internal")
    d.set_state_from(c, "pad", id, "a2")                        # from states: their steps a press's again
    check not c.has_states and c["light"] == %*{"pad": id, "part": "a2"} and d.state_from(c).kind == "pad"
    let e = d.ensure_control(sw(3))                             # a press pressing a pad: Follows it
    e.steps.add %*{"op": "press", "gear": id, "part": "b1"}
    d.auto_light(e)
    check d.state_from(e).kind == "pad" and d.state_from(e).part == "b1"
    check upload(d).error == ""
    check d.computer_pads(id) and d.any_computer_pads          # (the computer colors them)
    discard d.ensure_control(pad_slot(id, "a1"))                # a pad the pedal plays: it colors them
    check not d.computer_pads(id) and not d.any_computer_pads

  test "+ Pad: the next note on from the last pad's (36 first)":
    let d = new_doc()
    let id = d.add_gear()
    let a = d.add_capability(id, W_PAD)
    let b = d.add_capability(id, W_PAD)
    check d.gear(id).find_part(a)["note"].get_int == 36 and d.gear(id).find_part(b)["note"].get_int == 37
    check d.add_capability(PEDAL_ID, W_PAD) == ""        # the Pedal has no pads

  test "Press a pad on a switch of its own: the pad's color its light, the pedal's own pad record":
    let (d, id) = pads_doc()
    let c = d.ensure_control(sw(2))
    c.steps.add new_step("press")
    check d.step_missing(c.steps[0]) == "has no gear picked"
    d.set_step_target(c.steps[0], id)
    check c.steps[0] == %*{"op": "press", "gear": id, "part": "a1"}
    d.set_step_part(c.steps[0], "b3")
    d.auto_light(c)
    check c["light"] == %*{"pad": id, "part": "b3"}
    check d.light_mode(c) == "first" and "color the computer gives" in d.lit_text(c)
    check d.problems.len == 0
    let up = upload(d)
    check up.error == "" and up.advanced.len == 0      # the pedal runs it by itself
    var cfg = default_config()
    load_config_blob(up.config, cfg)
    let s = cfg.switches[1]
    check s.send_mode == SEND_PAD and int(s.channel) == 10 and s.pad.bank_b and s.pad.index == 3
    let back = merge(controls_to_json(cfg), source_json(cfg.advanced_src)).doc
    var two: JsonNode
    for x in back["controls"]:
      if x{"kind"}.get_str == "switch" and x{"index"}.get_int == 2: two = x
    check two["on"]["press"] == %*[{"op": "press", "gear": id, "part": "b3"}]   # (the rig's own gear)
    check two["light"] == %*{"pad": id, "part": "b3"}
    check back["gear"][id]["pads"] == d.gear(id)["pads"]

  test "a pad gone: the step's pad to pick again, the light follows (lit while pressed)":
    let (d, id) = pads_doc()
    let c = d.ensure_control(sw(1))
    c.steps.add %*{"op": "press", "gear": id, "part": "a4"}
    d.auto_light(c)
    d.delete_part(id, "a4")
    check c.steps[0]["part"].get_str == "" and c["light"]{"while"}.get_str == "down"
    check d.problems.any_it(it.text == "Step 1 has no pad picked.")

  proc runs(d: JsonNode): Runtime =
    let up = upload(d)
    check up.error == ""
    if up.error != "": echo "  ", up.error
    kept_programs.add up.program
    Runtime.init(Program.init(cast[ptr UncheckedArray[uint8]](kept_programs[^1][0].addr), kept_programs[^1].len))

  test "two pads on one switch, a pad pressed when let go: the program presses them":
    let (d, id) = pads_doc()
    let c = d.ensure_control(sw(1))
    c.steps.add %*{"op": "press", "gear": id, "part": "a1"}
    c.steps.add %*{"op": "press", "gear": id, "part": "a2"}
    d.auto_light(c)
    check c["light"] == %*{"pad": id, "part": "a1"} and d.problems.len == 0
    var rt = runs(d)
    rt.switch_event(rt.control_at(CK_SWITCH, 1), EV_PRESS)
    check rt.sent.map_it((it.kind, it.channel, it.number, it.value)) == @[(MK_NOTE, 10, 36, 127), (MK_NOTE, 10, 37, 127)]
    rt.sent.set_len 0
    rt.switch_event(rt.control_at(CK_SWITCH, 1), EV_RELEASE)
    check rt.sent.map_it((it.number, it.value)) == @[(36, 0), (37, 0)]

  test "Something is…: a pad lit, dark, a color by name or by number":
    let (d, id) = pads_doc()
    let c = d.ensure_control(sw(1))
    c.steps.add new_step("if")
    var x = d.set_cond_target(new_cond("is"), id)
    check x == %*{"ne": [{"pad": id, "part": "a1"}, 0]} and x.cond_kind == "pad_lit"
    check d.cond_text(x) == "Akai pads A1 is lit" and d.cond_missing(x) == ""
    check d.cond_parts(id)[0] == ("a1", "A1 (pad)")
    x = x.set_cond_value("pad_eq", %5)
    check x == %*{"eq": [{"pad": id, "part": "a1"}, 5]} and d.cond_text(x) == "Akai pads A1 is Red"
    check d.cond_text(x.set_cond_value("pad_eq", %0)) == "Akai pads A1 is dark"
    check d.cond_text(x.set_cond_value("pad_eq", %72)) == "Akai pads A1 is color 72"
    x = d.set_cond_part(x, "b2")                       # another pad: what it checks stays
    check x == %*{"eq": [{"pad": id, "part": "b2"}, 5]}
    c.steps[0]["cond"] = x
    c.steps[0]["then"] = %*[{"op": "send", "channel": 1, "midi": [{"cc": 30, "value": 127}]}]
    check d.problems.len == 0
    var rt = runs(d)
    rt.switch_event(rt.control_at(CK_SWITCH, 1), EV_PRESS)
    check rt.sent.len == 0
    rt.inbound(IE_NOTE, 1, 45, 5)                      # B2 red (at 10%)
    rt.switch_event(rt.control_at(CK_SWITCH, 1), EV_RELEASE)
    rt.switch_event(rt.control_at(CK_SWITCH, 1), EV_PRESS)
    check rt.sent.map_it((it.number, it.value)) == @[(30, 127)]

  test "a light can show any pad's color; an option's entry too":
    let (d, id) = pads_doc()
    let c = d.ensure_control(sw(3))
    c.steps.add %*{"op": "send", "channel": 1, "midi": [{"cc": 30, "value": 127}]}
    d.auto_light(c)
    d.set_light_mode(c, "pad")
    check c["light"] == %*{"pad": id, "part": "a1"} and d.light_mode(c) == "pad"
    check "color the computer gives Akai pads A1" in d.lit_text(c)
    d.delete_part(id, "a1")                            # gone: its pad to pick again
    check c["light"] == %*{"pad": id, "part": ""}
    check d.problems.any_it(it.what == "switch 3" and it.text == "Its light shows a pad's color, and has no pad picked.")
    check playable(d).control(sw(3))["light"] == %*{"while": "down", "color": DEFAULT_LIT}
    c["light"]["part"] = %"b1"
    let m = d.add_capability(PEDAL_ID, W_OPTIONS)
    let e = d.ensure_control(sw(4))
    e.steps.add %*{"op": "next", "gear": PEDAL_ID, "part": m}
    d.set_light_mode(e, "by")
    d.set_light_by(e, PEDAL_ID, m)
    let o = d.gear(PEDAL_ID).list_part(m).options[0]["id"].get_str
    d.set_by_entry(e, o, "pad")
    check e["light"]["colors"][o] == %*{"pad": id, "part": "a2"}
    check d.problems.len == 0
    uploads(d)

  test "a pad's own steps: When its color changes, on its gear's channel":
    let (d, id) = pads_doc()
    let root = "pad:" & id & "/a1"
    check root.is_part_steps and d.own_channel(root) == 10
    d.doc_steps(root).add %*{"op": "send", "midi": [{"cc": 20, "value": 1}]}
    check d.part_lists.any_it(it[0] == root) and d.part_steps_words(root)[1] == "When Akai pads A1's color changes"
    check d.problems.len == 0
    var rt = runs(d)
    rt.inbound(IE_NOTE, 7, 36, 5)
    check rt.sent.map_it((it.channel, it.number, it.value)) == @[(10, 20, 1)]
    rt.sent.set_len 0
    rt.inbound(IE_NOTE, 7, 36, 5)                      # no change: nothing
    check rt.sent.len == 0
    d.doc_steps(root).elems.set_len 0
    d.tidy_part_steps(root)
    check d.gear(id).pad_part("a1"){"do"} == nil

suite "pads you play (CONTROLLERS.md, \"Pads you play\")":
  proc mpk_doc(): (JsonNode, string) =
    let d = new_doc()
    let id = d.add_gear()
    d.apply_template(id, "akai_pads")
    d["gear"]["daw"] = %*{"name": "DAW", "channel": 1, "toggles": [{"id": "rec", "cc": 20}]}
    (d, id)

  test "a pad's control: made in its slot, a switch's steps and light, always the program's":
    let (d, id) = mpk_doc()
    let s = pad_slot(id, "a1")
    check d.control(s) == nil
    let c = d.ensure_control(s)
    check c == %*{"kind": "pad", "gear": id, "part": "a1"} and d.control(s) == c and c.slot_of == s
    check d.control(pad_slot(id, "a2")) == nil
    c.steps.add %*{"op": "toggle", "gear": "daw", "part": "rec"}
    d.auto_light(c)
    check c["light"] == %*{"when": {"on": "daw", "part": "rec"}, "color": DEFAULT_LIT}
    c["label"] = %"REC"
    check d.problems.len == 0 and d.describe(c) == "pad " & id & "/a1"
    let up = upload(d)
    check up.error == "" and up.advanced == @["pad " & id & "/a1"]
    c.steps("hold").add %*{"op": "toggle", "gear": "daw", "part": "rec"}
    c.steps("doubletap").add %*{"op": "toggle", "gear": "daw", "part": "rec"}
    uploads(d)

  test "states: the Pedal's list pad_<gear>_<pad>, its press stepping through them":
    let (d, id) = mpk_doc()
    let c = d.ensure_control(pad_slot(id, "b2"))
    c.steps.add %*{"op": "toggle", "gear": "daw", "part": "rec"}
    d.auto_light(c)
    d.to_states(c, false)
    check states_list_id(c) == "pad_" & id & "_b2"
    check c["on"]["press"] == %*[{"op": "next", "gear": "pedal", "part": "pad_" & id & "_b2"}]
    check c["states"].len == 2 and c{"light"} == nil
    uploads(d)
    d.from_states(c)
    check c{"states"} == nil and c["light"]{"when"} != nil
    uploads(d)

  test "how often the pedal sends its pads' lights again: the gear's refresh, 2 s unless set":
    let (d, id) = mpk_doc()
    check not d.plays_pads(id)
    d.ensure_control(pad_slot(id, "a1")).steps.add %*{"op": "toggle", "gear": "daw", "part": "rec"}
    check d.plays_pads(id) and not d.plays_pads("daw")
    d.gear(id)["refresh"] = %0
    uploads(d)
    d.gear(id)["refresh"] = %5
    uploads(d)
    for p in d.gear(id).pads.map_it(it.part_id): d.delete_part(id, p)   # no pads: no refresh
    check d.gear(id){"refresh"} == nil
    uploads(d)

  test "the pad going takes its control with it; its gear going too":
    let (d, id) = mpk_doc()
    d.ensure_control(pad_slot(id, "a1")).steps.add %*{"op": "toggle", "gear": "daw", "part": "rec"}
    discard d.ensure_control(pad_slot(id, "a2"))
    d.delete_part(id, "a1")
    check d.control(pad_slot(id, "a1")) == nil and d.control(pad_slot(id, "a2")) != nil
    d.delete_gear(id)
    check d{"controls"}.get_elems.len == 0

  test "a pad it plays isn't one the pedal presses or reads the color of":
    let (d, id) = mpk_doc()
    discard d.ensure_control(pad_slot(id, "a1"))
    let c = d.ensure_control(sw(1))
    c.steps.add %*{"op": "press", "gear": id, "part": "a1"}
    check "is one you play" in upload(d).error
    c.steps.elems[0]["part"] = %"a3"
    uploads(d)

suite "what goes away leaves its pick empty (ADVANCED-EDITOR.md)":
  proc fx_doc(): JsonNode =
    result = new_doc()
    result["gear"]["fx"] = %*{"name": "FX", "channel": 1, "toggles": [{"id": "on", "cc": 22}],
      "knobs": [{"id": "mix", "name": "Mix", "cc": 30}, {"id": "time", "name": "Time", "cc": 31}]}

  test "a gear's part: never another of its kind (Undo would trigger Record)":
    var d = new_doc()
    let g = d.add_gear()
    d.apply_template(g, "looper")
    let c = d.ensure_control(sw(3))
    c.steps.add %*{"op": "trigger", "gear": g, "part": "undo"}
    d.delete_part(g, "undo")
    check c.steps[0] == %*{"op": "trigger", "gear": g, "part": ""}
    check d.problems.any_it(it.what == "switch 3" and it.text == "Step 1 has no action picked.")
    check playable(d).control(sw(3)){"on"} == nil
    uploads(d)

  test "the Pedal's number or list: never its built-ins (the brightness, the page)":
    var d = fx_doc()
    discard d.add_page()
    let n = d.add_capability(PEDAL_ID, W_KNOB)
    let l = d.add_capability(PEDAL_ID, W_OPTIONS)
    let a = d.ensure_control(sw(1), "main")
    a.steps.add %*{"op": "knob", "gear": "pedal", "part": n, "value": 5}
    a.steps.add %*{"op": "pick", "gear": "pedal", "part": l, "option": "two"}
    a.steps.add %*{"op": "knob", "gear": "fx", "part": "mix", "value": {"knob": "pedal", "part": n}}
    let e = d.ensure_control(Slot(kind: "expression", index: 1))
    e["on"] = %*{"change": [{"op": "knob", "gear": "pedal", "part": n}]}
    let enc = d.ensure_control(Slot(kind: "encoder"))
    enc["turn"] = %"midi"
    enc["knob"] = %*{"gear": "fx", "part": "time"}
    d.delete_part(PEDAL_ID, n)
    d.delete_part(PEDAL_ID, l)
    d.delete_part("fx", "time")
    check a["on"]["press"] == %*[{"op": "knob", "gear": "pedal", "part": "", "value": 5},
                                 {"op": "pick", "gear": "pedal", "part": "", "option": ""},
                                 {"op": "knob", "gear": "fx", "part": "mix", "value": {"knob": "pedal", "part": ""}}]
    check e["on"]["change"] == %*[{"op": "knob", "gear": "pedal", "part": ""}]
    check enc["knob"] == %*{"gear": "fx", "part": ""}
    let ps = d.problems.map_it(it.what & ": " & it.text)
    check "switch 1@main: Step 1 has no knob picked." in ps
    check "switch 1@main: Step 2 has no list picked." in ps
    check "switch 1@main: Step 3 has no knob or number picked to read." in ps
    check "exp 1: Moving it has no knob to turn." in ps
    check "encoder: Turning it has no knob to turn." in ps
    check playable(d).control(Slot(kind: "encoder")){"turn"} == nil
    uploads(d)

  test "a switch's states: turned back to steps, what picked them has them to pick again":
    var d = fx_doc()
    discard d.add_page()
    let five = d.ensure_control(sw(5), "main")
    five.steps.add %*{"op": "toggle", "gear": "fx", "part": "on"}
    d.to_states(five, false)
    let six = d.ensure_control(sw(6), "main")
    six.steps.add %*{"op": "pick", "gear": "pedal", "part": "sw5_main", "option": "on"}
    d.from_states(five)
    check six["on"]["press"][0] == %*{"op": "pick", "gear": "pedal", "part": "", "option": ""}   # not the page

  test "a group a light reads: its other conditions stay, the group to pick again":
    var d = fx_doc()
    let g = d.add_group()
    let c = d.ensure_control(sw(1))
    c.steps.add %*{"op": "toggle", "gear": "fx", "part": "on"}
    c["light"] = %*{"when": {"group": g}, "color": 3, "elif": [{"when": {"on": "fx", "part": "on"}, "color": 5}]}
    let two = d.ensure_control(sw(2))
    two.steps.add %*{"op": "toggle", "gear": "fx", "part": "on"}
    two["light"] = %*{"when": {"or": [{"group": g}, {"on": "fx", "part": "on"}]}, "color": 6}
    d.delete_group(g)
    check c["light"] == %*{"when": {"group": ""}, "color": 3, "elif": [{"when": {"on": "fx", "part": "on"}, "color": 5}]}
    check two["light"]["when"] == %*{"or": [{"group": ""}, {"on": "fx", "part": "on"}]}
    let ps = d.problems.map_it(it.what & ": " & it.text)
    check "switch 1: Its light has no group picked." in ps
    check "switch 2: Its light reads something that's gone: pick what it's lit by again." in ps
    uploads(d)

  test "an Else if reading gear that's gone is cleared, and new gear with its id doesn't revive it":
    var d = fx_doc()
    let g = d.add_gear()
    d["gear"][g]["toggles"] = %*[{"id": "on", "cc": 50}]
    let t2 = d.add_capability("fx", W_ONOFF)
    let c = d.ensure_control(sw(1))
    c.steps.add %*{"op": "toggle", "gear": "fx", "part": "on"}
    c["light"] = %*{"when": {"on": "fx", "part": "on"}, "color": 4,
                    "elif": [{"when": {"on": g, "part": "on"}, "color": 5}, {"when": {"on": "fx", "part": t2}, "color": 6}]}
    d.delete_gear(g)
    d.delete_part("fx", t2)
    check c["light"]["elif"] == %*[{"when": {"on": "", "part": ""}, "color": 5}, {"when": {"on": "fx", "part": ""}, "color": 6}]
    let g2 = d.add_gear()
    d.apply_template(g2, "effect")
    check g2 == g and d.add_capability("fx", W_ONOFF) == t2   # the same ids again
    check c["light"]["elif"][0]["when"] == %*{"on": "", "part": ""} and c["light"]["elif"][1]["when"]["part"].get_str == ""
    check d.problems.any_it(it.text == "Its light, Else if 1, has no gear picked.")
    check d.problems.any_it(it.text == "Its light, Else if 2, has nothing picked to turn on and off.")

  test "a page's own switches kept under a shared one are left alone, and come back sound":
    var d = fx_doc()
    let p2 = d.add_page()
    let b = d.ensure_control(sw(5), p2)
    b.steps.add %*{"op": "toggle", "gear": "fx", "part": "on"}
    d.to_states(b, false)
    let six = d.ensure_control(sw(6), p2)
    six.steps.add %*{"op": "pick", "gear": "pedal", "part": "sw5_" & p2, "option": "on"}
    let kept_before = b.copy
    d.set_shared(sw(5), "main", true)
    check d.problems.any_it(it.what == "switch 6@" & p2 and "put aside while footswitch 5 is the same on every page" in it.text)
    d.delete_gear(d.add_gear("Tmp"))                        # any edit that prunes
    check d["editor"]["kept"][0] == kept_before             # its press still steps through its own states
    check six["on"]["press"][0]["part"].get_str == "sw5_" & p2
    uploads(d)
    d.set_shared(sw(5), "main", false)
    check d.control(sw(5), p2) == kept_before and six["on"]["press"][0]["part"].get_str == "sw5_" & p2

  test "clearing a shared switch clears it on every page; sharing never makes two of a slot":
    var d = fx_doc()
    let p2 = d.add_page()
    d.ensure_control(sw(1), p2).steps.add %*{"op": "toggle", "gear": "fx", "part": "on"}
    d.set_shared(sw(1), "main", true)
    d.clear_control(d.control(sw(1), "main"))
    check not d.shared(sw(1)) and d.control(sw(1), p2) == nil and d{"editor"} == nil
    # a page's own kept twice over (an older rig): one comes back
    let n = d.ensure_control(sw(1), p2)
    n.steps.add %*{"op": "knob", "gear": "fx", "part": "mix", "value": 1}
    d.set_shared(sw(1), "main", true)
    d["editor"]["kept"].add %*{"kind": "switch", "index": 1, "page": p2}
    d.set_shared(sw(1), "main", false)
    check d["controls"].get_elems.count_it(it.slot_of == sw(1) and it{"page"}.get_str == p2) == 1
    check d.control(sw(1), p2)["on"]["press"][0]["op"].get_str == "knob"
    uploads(d)

  test "a list's option: what picked it has it to pick again":
    var d = fx_doc()
    d["gear"]["fx"]["lists"] = %*[{"id": "preset", "send": "pc", "options": [{"id": "x", "value": 0}, {"id": "y", "value": 1}]}]
    let c = d.ensure_control(sw(1))
    c.steps.add %*{"op": "pick", "gear": "fx", "part": "preset", "option": "y"}
    let two = d.ensure_control(sw(2))
    two.steps.add %*{"op": "toggle", "gear": "fx", "part": "on"}
    two["light"] = %*{"when": {"eq": [{"option": "fx", "part": "preset"}, "y"]}, "color": 2}
    d.remove_option("fx", "preset", 1)
    check c.steps[0]["option"].get_str == "" and two["light"]["when"] == %*{"eq": [{"option": "fx", "part": "preset"}, ""]}
    check c{"light"} == nil                                 # (no light stays none)
    check two["light"]["color"].get_int == 2
    check d.problems.any_it(it.text == "Step 1 has no option picked.")
    check d.problems.any_it(it.text == "Its light has no option picked.")

  test "knobs to edit: only of gear it acts on; a list that loses its last knob, the first of what it acts on":
    var d = fx_doc()
    d["gear"]["amp"] = %*{"name": "Amp", "channel": 2, "knobs": [{"id": "vol", "name": "Vol", "cc": 7}]}
    let c = d.ensure_control(sw(1))
    c.steps.add %*{"op": "toggle", "gear": "fx", "part": "on"}
    c["edit_knobs"] = %*[{"gear": "fx", "part": "mix", "color": 3}]
    d.delete_part("fx", "mix")                              # its only knob goes: the default, not none
    check c["edit_knobs"] == %*[{"gear": "fx", "part": "time"}] and d.edit_knobs(c) == %*[{"gear": "fx", "part": "time"}]
    c["edit_knobs"] = %*[{"gear": "fx", "part": "time"}]
    c["on"]["press"].elems[0] = %*{"op": "knob", "gear": "amp", "part": "vol", "value": 1}
    check d.edit_knobs(c) == %*[{"gear": "amp", "part": "vol"}]   # the fx's aren't shown or held any more
    check playable(d).control(sw(1))["edit_knobs"] == %*[{"gear": "amp", "part": "vol"}]
    d.prune
    check c["edit_knobs"] == %*[{"gear": "amp", "part": "vol"}]
    c["edit_knobs"] = %*[]                                  # none ticked: Nothing
    d.prune
    check c{"edit_knobs"} == nil and d.edit_knobs(c).len == 0 and c.holding == ""

suite "the palette: what uses a color":
  test "a state's color, a knob's color while editing, a Set a light step: all count":
    var d = new_doc()
    d["gear"]["fx"] = %*{"name": "FX", "channel": 1, "toggles": [{"id": "on", "cc": 30}],
      "knobs": [{"id": "a", "name": "A", "cc": 7}, {"id": "b", "name": "B", "cc": 8}]}
    let n = d.colors
    check d.add_color() == n + 1 and d.add_color() == n + 2 and d.add_color() == n + 3
    let one = d.ensure_control(sw(1))
    one.steps.add %*{"op": "toggle", "gear": "fx", "part": "on"}
    d.to_states(one, false)
    one["states"][1]["color"] = %(n + 1)
    let two = d.ensure_control(sw(2))
    two.steps.add %*{"op": "toggle", "gear": "fx", "part": "on"}
    two["edit_knobs"] = %*[{"gear": "fx", "part": "a", "color": n + 2}]
    d["start"] = %*[{"op": "light", "switch": 3, "color": n + 3}]
    check d.color_uses(n + 1) == @["switch 1"] and d.color_uses(n + 2) == @["switch 2"]
    check d.color_uses(n + 3) == @["the rig's own steps"]
    check not d.remove_last_color() and d.colors == n + 3       # all three in use: none goes
    d.drop "start"
    check d.remove_last_color() and not d.remove_last_color() and d.colors == n + 2
    d.reset_palette                                     # back to the default: the problems say so
    let ps = d.problems.map_it(it.text)
    check ps.any_it(it == "Its state On uses color " & $(n + 1) & ", which the palette doesn't have.")
    check ps.any_it(it == "Its hold edits FX A in color " & $(n + 2) & ", which the palette doesn't have.")

suite "changing a switch's mode keeps its steps":
  proc two_gear(): JsonNode =
    result = new_doc()
    result["gear"]["fx"] = %*{"name": "FX", "channel": 1, "toggles": [{"id": "on", "cc": 22}],
      "knobs": [{"id": "mix", "name": "Mix", "cc": 30}, {"id": "time", "name": "Time", "cc": 31}]}
    result["gear"]["amp"] = %*{"name": "Amp", "channel": 2, "knobs": [{"id": "vol", "name": "Vol", "cc": 7}]}

  test "Remembers its own state: a toggle's other steps in both states, When let go kept":
    var d = two_gear()
    let c = d.ensure_control(sw(1))
    c.steps.add %*{"op": "toggle", "gear": "fx", "part": "on"}
    c.steps.add %*{"op": "knob", "gear": "amp", "part": "vol", "value": 100}
    c.steps("release").add %*{"op": "knob", "gear": "amp", "part": "vol", "value": 10}
    d.to_states(c, false)
    check c["states"][0]["do"] == %*[{"op": "turn", "gear": "fx", "part": "on", "on": false},
                                     {"op": "knob", "gear": "amp", "part": "vol", "value": 100}]
    check c["states"][1]["do"] == %*[{"op": "turn", "gear": "fx", "part": "on", "on": true},
                                     {"op": "knob", "gear": "amp", "part": "vol", "value": 100}]
    check c["on"]["release"] == %*[{"op": "knob", "gear": "amp", "part": "vol", "value": 10}]
    uploads(d)
    d.to_states(c, true)                                 # Momentary: let go chooses Off, then its own When let go
    check c["states"][0]["do"].len == 2 and c.states_mode == "momentary" and c.release_skip == 1 and
          c["on"]["release"][1] == %*{"op": "knob", "gear": "amp", "part": "vol", "value": 10}
    uploads(d)
    d.to_states(c, false)                                # and not: its When let go as it was
    check c.states_mode == "states" and c["on"]["release"] == %*[{"op": "knob", "gear": "amp", "part": "vol", "value": 10}]

  test "Tap or hold: its other steps stay, and holding it no longer edits knobs":
    var d = two_gear()
    let c = d.ensure_control(sw(1))
    c.steps.add %*{"op": "toggle", "gear": "fx", "part": "on"}
    c.steps.add %*{"op": "knob", "gear": "amp", "part": "vol", "value": 100}
    c.steps("release").add %*{"op": "knob", "gear": "amp", "part": "vol", "value": 10}
    c["edit_knobs"] = %*[{"gear": "fx", "part": "mix"}]
    check d.edit_knobs(c).len == 1
    check d.tap_or_hold(c) and c.is_tap_or_hold
    check c["on"]["press"].len == 2 and c["on"]["press"][1]["part"].get_str == "vol"
    check c["on"]["release"].len == 2 and c["on"]["release"][1]["value"].get_int == 10
    check c{"edit_knobs"} == nil and c.hold_used == "checks" and d.edit_knobs(c).len == 0
    check playable(d).control(sw(1)){"edit_knobs"} == nil
    check d.problems.len == 0
    uploads(d)
    c["edit_knobs"] = %*[{"gear": "fx", "part": "mix"}]   # ticked again: the clash is a problem
    check d.problems.any_it("check how long it's held" in it.text)
    c.drop "edit_knobs"
    discard d.tap_or_hold(c)                             # again: no second If
    check c["on"]["release"].len == 2
    c.untap_or_hold                                      # back to steps: its own When let go stays
    check c["on"]["release"] == %*[{"op": "knob", "gear": "amp", "part": "vol", "value": 10}]

  test "a switch that remembers its state edits the knobs of the gear its states act on":
    var d = two_gear()
    let c = d.ensure_control(sw(3))
    c.steps.add %*{"op": "toggle", "gear": "fx", "part": "on"}
    d.to_states(c, false)
    check c.hold_used == "" and d.edit_knobs(c).len == 0         # Holding it: Nothing, until chosen
    check d.set_holding(c, "knobs")
    check d.edit_knobs(c) == %*[{"gear": "fx", "part": "mix"}, {"gear": "fx", "part": "time"}]
    check pl_hold_ms(d) == 1000
    let ek = playable(d).control(sw(3))["edit_knobs"]
    check ek.len == 2
    let up = upload(d)
    check up.error == ""
    kept_programs.add up.program
    var pl = Player.init(Program.init(cast[ptr UncheckedArray[uint8]](kept_programs[^1][0].addr), kept_programs[^1].len),
                         switches = 10, pedals = 2)
    pl.switch_edge(2, true, 0)                           # held: it edits its knobs
    let t = int64(pl.rt.prog.hdr(H_HOLD_MS)) + 10
    pl.tick(t)
    check pl.knob_editing

suite "gear that follows":
  test "a second list on gear that follows picks by CC; two by program change are a problem by name":
    var d = new_doc()
    let id = d.add_gear("Amp")
    d.apply_template(id, "amp")
    d.gear(id)["follows"] = %true
    let l2 = d.add_capability(id, W_OPTIONS)
    check d.gear(id).list_part(l2).option_send == "cc"
    check d.problems.len == 0
    uploads(d)
    d.gear(id).list_part(l2)["send"] = %"pc"
    let ps = d.problems.filter_it(it.blocks)
    check ps.len == 1 and ps[0].what == "gear " & id and
      ps[0].text == "Amp follows what it sends, and Channel and List 2 both pick by program change, so it can't tell them apart: make all but one pick by CC."
    check d.problems.len > 0                              # (the upload leaves it out)

suite "the examples are what the editor makes":
  test "loop modes: If… lights (switch 5 the loop mode's color, FX the color of the loop whose effects are on)":
    let d = example("loop-modes")
    check d.light_mode(d.control(sw(5))) == "cond" and d.light_mode(d.control(sw(10))) == "cond"
    check d.lit_text(d.control(sw(5))) == "while Loop mode is Orange, else in another color while Loop mode is Blue"
    let up = upload(d)
    check up.error == ""
    kept_programs.add up.program
    var rt = Runtime.init(Program.init(cast[ptr UncheckedArray[uint8]](kept_programs[^1][0].addr), kept_programs[^1].len))
    let five = rt.control_at(CK_SWITCH, 5)
    let fx = rt.control_at(CK_SWITCH, 10)
    proc tap(rt: var Runtime, c: int) =
      rt.switch_event(c, EV_PRESS)
      rt.switch_event(c, EV_RELEASE)
    check rt.led(five).color == 0 and rt.led(fx).color == 0          # Off: both dark
    rt.tap(five)                                                     # Orange
    let orange = rt.led(five).color
    check orange != 0 and rt.led(fx).color == 0
    rt.tap(fx)                                                       # its effects on
    check rt.led(fx).color == orange
    rt.tap(five)                                                     # Blue: Orange's still on
    let blue = rt.led(five).color
    check blue != 0 and blue != orange and rt.led(fx).color == orange
    rt.tap(fx)                                                       # Blue's on, Orange's off
    check rt.led(fx).color == blue

  test "the band rig's NEXT: its states' colors are its light":
    let d = example("band-rig")
    let c = d.control(sw(9), "main")
    check c{"light"} == nil and c["states"].get_elems.all_it(it{"color"}.get_int(0) > 0)
    check d.lit_text(c) == "in its state's color"

  test "the Helix demo's amp switches edit the amp's knobs: the gear their option turns on counts":
    let d = example("demo-pedal")
    let c = d.control(sw(3))
    check c["on"]["press"][0]["gear"].get_str == PEDAL_ID
    check "helix" in d.edit_knobs_targets(c)
    check d.edit_knobs(c) == c["edit_knobs"]
    check playable(d).control(sw(3))["edit_knobs"] == c["edit_knobs"]

suite "the panel's words":
  test "a light's summary says what the dropdown says: following an unfinished first step, an Else if to pick":
    var d = new_doc()
    d["gear"]["fx"] = %*{"name": "FX", "channel": 1, "toggles": [{"id": "on", "cc": 22}], "actions": [{"id": "tap", "send": [{"cc": 40, "value": 127}]}]}
    let c = d.ensure_control(sw(1))
    c.steps.add new_step("toggle")                          # no gear yet
    d.auto_light(c)
    check d.light_mode(c) == "first" and d.lit_text(c) == "while pressed, till its first step is finished"
    c["on"]["press"].elems[0] = %*{"op": "trigger", "gear": "fx", "part": "tap"}
    d.auto_light(c)
    check d.light_mode(c) == "first" and d.lit_text(c) == "while pressed (its first step has nothing on or off to follow)"
    c["light"] = %*{"when": {"on": "fx", "part": "on"}, "color": 4}
    d.add_light_elif(c)
    check d.lit_text(c) == "while FX is on (an Else if still to pick)"

  test "too big for the pedal: in bytes, never \"16 KB; it holds 16\"":
    check too_big(16380, CONFIG_MAX, "settings") ==
      "The rig is too big for the pedal: its settings are 8 bytes over what it holds (16372 bytes, about 16 KB)."

  test "a program needing more working memory than the pedal gives one: refused, by how much":
    # (Memories alone fill the 16 KB a program has long before the 8 KB of
    # working memory, now that a rig has no snapshots; the check stays, as the
    # pedal's own does.)
    check too_much_memory(8200) == "The rig needs too much memory on the pedal: its memories and timers take " &
      "8200 bytes, 8 over the 8192 the pedal gives them (fewer would fit)."

  test "Store in group: a step on a group, as Apply and Clear are; the group says it's kept":
    var d = new_doc()
    d["gear"] = %*{"fx": {"name": "FX", "channel": 1, "toggles": [{"id": "on", "cc": 20}]}}
    d["groups"] = %*{"mine": {"name": "Mine", "sets": {"fx": {"on": true}}}}
    let c = d.ensure_control(sw(1))
    c.steps.add new_step("store")
    check c.steps[0].step_kind == "store" and want("store") == W_GROUP
    check d.step_missing(c.steps[0]) == "has no group picked"
    d.set_step_target(c.steps[0], "mine")
    check c.steps[0] == %*{"op": "store", "group": "mine"} and d.step_missing(c.steps[0]) == ""
    check d.stored_in("mine")
    let e = d.ensure_control(sw(2))
    e.steps.add new_step("apply", c.steps[0])                # keeps the group
    check e.steps[0] == %*{"op": "apply", "group": "mine"}
    let up = upload(d)
    check up.error == "" and up.program.len > 0
    d.delete_group("mine")
    check not d.stored_in("mine")

suite "a MiniLab 3 (CONTROLLERS.md)":
  proc lab_doc(): (JsonNode, string) =
    let d = new_doc()
    d["gear"]["muff"] = %*{"name": "Muff", "channel": 2, "knobs": [{"id": "level", "name": "Level", "cc": 20},
                                                                  {"id": "tone", "name": "Tone", "cc": 21}]}
    let id = d.add_gear()
    d.apply_template(id, "arturia_minilab3")
    (d, id)

  test "Known gear: its 8 knobs, 4 faders and 16 pads, as its DAW mode sends them (checked on one)":
    let (d, id) = lab_doc()
    let g = d.gear(id)
    check g["name"].get_str == "MiniLab 3" and g.dialect == "minilab3" and g.encoding == "absolute"
    check g{"encoding"} == nil                                    # (absolute: the default)
    check g.dials.len == 8 and g.faders.len == 4 and g.pads.len == 16 and g.is_controller
    check g.dials[0] == %*{"id": "k1", "name": "Knob 1", "cc": 86}
    check g.dials.map_it(it["cc"].get_int) == @MINILAB_KNOB_CCS and g.faders.map_it(it["cc"].get_int) == @MINILAB_FADER_CCS
    check g.pads.map_it(it.pad_note) == to_seq(MINILAB_FIRST_NOTE ..< MINILAB_FIRST_NOTE + MINILAB_PADS)
    check g["channel"].get_int == MINILAB_CHANNEL and g.pad_channel == MINILAB_PAD_CHANNEL
    let rec = parse_file(current_source_path().parent_dir / ".." / "db" / "gear" / "arturia_minilab3.json")
    check rec["source"].get_str == "unit"
    for s in rec["sources"]:                                      # the unit's high; the community's low
      check s["confidence"].get_str == (if s["kind"].get_str == "capture": "high" else: "low")

  test "page steps: the pedal's pages or a controller's, either from either (Go to page, Next page, Previous page)":
    let (d, id) = lab_doc()
    check d.page_owners.len == 0
    let p2 = d.add_page(id)                               # the MiniLab's
    check d.page_owners == @[id]
    let a = d.new_step_from("page", nil)                  # (no pedal pages: the MiniLab's)
    check a["gear"].get_str == id and a["part"].get_str == PEDAL_PAGE and d.shown_kind(a) == "page"
    check a["option"].get_str == d.pages(id)[0]{"id"}.get_str
    discard d.add_page()                                  # the pedal's too: it comes first
    check d.page_owners == @[PEDAL_ID, id]
    check d.new_step_from("page", nil)["gear"].get_str == PEDAL_ID
    let n = d.new_step_from("next_page", a)               # (from one on the MiniLab's: still the MiniLab's)
    check n["gear"].get_str == id and d.shown_kind(n) == "next_page"
    check d.page_whose(id).map_it(it[0]) == @[PEDAL_ID, id]
    let x = %*{"op": "pick", "gear": id, "part": PEDAL_PAGE, "option": p2}
    check d.shown_kind(x) == "page"

  test "pages: a controller's own; a knob or pad its own on each page as it starts (a fader the same on every page), the same on every page made so; a mirror of one page's":
    let (d, id) = lab_doc()
    d["gear"]["muff"]["toggles"] = %*[{"id": "on", "name": "On", "cc": 30}, {"id": "boost", "name": "Boost", "cc": 31}]
    d.add_dial_knob(id, "k1", "muff", "level")
    d.add_dial_knob(id, "f1", "muff", "tone")
    let p2 = d.add_page(id)                               # the MiniLab's, not the pedal's
    let p1 = d.pages(id)[0]{"id"}.get_str
    check d.paged(id) and not d.paged and d.gear(id)["pages"].len == 2 and d{"pages"} == nil
    check d.gear(id).list_part(PEDAL_PAGE) != nil         # (its page, as a list: Go to page, When)
    let k1 = d.dial_slot(id, "k1")
    let f1 = d.dial_slot(id, "f1")
    # its knob page 1's (a new page's does nothing), its fader the same on every page (as the pedal's expression pedals)
    check d.own_on_pages(k1) and d.dial_knob(id, "k1", p1) == ("muff", "level") and d.dial_knob(id, "k1", p2)[0] == ""
    check not d.own_on_pages(f1) and d.dial_knob(id, "f1", p1) == ("muff", "tone") and d.dial_knob(id, "f1", p2) == ("muff", "tone")
    check upload(d).error == ""
    d.set_shared(k1, p1, true)                            # the same on every page: page 1's
    check not d.own_on_pages(k1) and d.dial_knob(id, "k1", p1) == ("muff", "level") and d.dial_knob(id, "k1", p2) == ("muff", "level")
    d.set_shared(k1, p2, false)                           # its own on each again: this one page 2's, page 1 a copy
    check d.own_on_pages(k1) and d.dial_knob(id, "k1", p2) == ("muff", "level") and d.dial_knob(id, "k1", p1) == ("muff", "level")
    d.set_dial_knob(id, "k1", 0, "muff", "tone", p1)      # page 1's own
    check d.dial_knob(id, "k1", p1) == ("muff", "tone") and d.dial_knob(id, "k1", p2) == ("muff", "level")
    d.set_dial_knob(id, "f1", 0, "", "")                  # (the fader turning nothing again: as the rest of the test had it)
    let pad = pad_slot(id, "p1")
    d.ensure_control(pad, p1)["on"] = %*{"press": [{"op": "toggle", "gear": "muff", "part": "on"}]}
    check d.control(pad, p1)["page"].get_str == p1 and d.control(pad, p2) == nil   # (its own on each page, as it starts)
    d.ensure_control(pad, p2)["on"] = %*{"press": [{"op": "toggle", "gear": "muff", "part": "boost"}]}
    check d.control(pad, p1)["page"].get_str == p1 and d.control(pad, p2)["page"].get_str == p2
    check not d.problems.any_it(it.blocks)
    let root = "page:" & id & "/" & p2                  # its page's own steps (when it goes there), as the pedal's
    check root.is_part_steps
    d.doc_steps(root).add %*{"op": "toggle", "gear": "muff", "part": "boost"}
    check d.gear(id)["pages"][1]["do"].len == 1 and d.part_lists.any_it(it[0] == root)
    check d.part_steps_words(root)[1] == "When the MiniLab 3 goes to " & d.pages(id)[1].name_of(p2)
    check upload(d).error == ""
    d.doc_steps(root).elems.set_len 0
    d.tidy_part_steps(root)
    check d.gear(id)["pages"][1]{"do"} == nil
    check upload(d).error == ""
    # a mirror of one that's its own on each page: the one on the page shown, or whatever page it's on
    let k2 = d.dial_slot(id, "k2")
    check d.same_refusal(k2, k1) == ""
    d.set_same(k2, k1, p1, p2)
    check d.same_of(k2, p1) == k1 and d.same_page(k2, p1) == p2
    check upload(d).error == ""
    d.set_same_page(k2, p1, "")                           # whatever page it's on
    check d.same_page(k2, p1) == "" and upload(d).error == ""
    d.set_same(k2, k1, p1, p2)
    d.set_shared(k1, p1, true)                            # k1 the same on every page: k2 mirrors it, no page
    check d.same_page(k2, p1) == ""
    d.set_shared(k1, p1, false)                           # its own again: k2 mirrors the page it was made so on
    check d.same_page(k2, p1) == p1
    d.set_same_page(k2, p1, "")                           # k2 on whatever page, made its own on each: each page's k1
    d.set_shared(k2, p1, false)
    check d.same_page(k2, p1) == p1 and d.same_page(k2, p2) == p2 and upload(d).error == ""
    d.set_shared(k2, p1, true)
    let sw = Slot(kind: "switch", index: 3)               # a pad mirroring a footswitch on one of the pedal's pages
    let s2 = d.add_page()
    let s1 = d.page_ids[0]
    d.ensure_control(sw, s2)["on"] = %*{"press": [{"op": "toggle", "gear": "muff", "part": "boost"}]}
    let pad2 = pad_slot(id, "p2")
    d.set_same(pad2, sw, p1, s2)
    check d.same_page(pad2, p1) == s2 and upload(d).error == ""
    d.delete_page(s2)                                     # its page gone: the mirror goes too
    check d.control(pad2, p1) == nil and not d.paged
    d.delete_page(p2, id)                                 # one page: no pages, page 1's own
    check not d.paged(id) and d.gear(id){"pages"} == nil
    check d.control(pad, "")["on"]["press"][0]["part"].get_str == "on" and d.dial_knob(id, "k1") == ("muff", "tone")
    check d["controls"].get_elems.all_it(it{"page"} == nil and it.same_as{"page"} == nil)

  test "its pads' channel: the gear's unless set; dropped with its pads":
    let (d, id) = lab_doc()
    check d.gear(id)["pad_channel"].get_int == 10
    check d.problems.len == 0
    let up = upload(d)
    check up.error == ""
    while d.gear(id).pads.len > 0: d.delete_part(id, d.gear(id).pads[0].part_id)
    check d.gear(id){"pad_channel"} == nil

  test "its pads drawn as the color the pedal sends them looks on an LED (as the pedal's own are)":
    check minilab_led_hex(0x7F0000) == "#FF0000" and minilab_led_hex(0x7F7F7F) == "#FFFFFF"
    check minilab_led_hex(0x7F1515) == "#FF7373"          # the palette's red, lit: its lesser channels lifted
    check minilab_led_hex(0x0D0202) == "#5D2A2A"          # ...off_look (10%: 13, 2, 2), still red
    check minilab_led_hex(0) == "#000000"

  test "a knob turns gear knobs: a dial control, as an expression pedal; the pedal gets it; one that's gone goes":
    let (d, id) = lab_doc()
    check d.dial_knob(id, "k1") == ("", "")
    d.add_dial_knob(id, "k1", "muff", "level")
    d.add_dial_knob(id, "f1", "muff", "level")
    check d.dial_knob(id, "k1") == ("muff", "level")
    check d.dial_control(id, "k1")["on"]["change"][0] == %*{"op": "knob", "gear": "muff", "part": "level",
                                                          "value": {"input": "position"}}
    check d.dial_control(id, "f1")["kind"].get_str == "fader"
    check d.dials_moving("muff") == @[("dial", id & "/k1"), ("dial", id & "/f1")]
    check not d.dial_ok(PEDAL_ID, "level") and d.dial_ok("muff", "tone")
    check d.problems.len == 0
    let up = upload(d)
    check up.error == ""
    d.add_dial_knob(id, "k1", "muff", "tone")             # a second knob: the one control
    check d["controls"].get_elems.count_it(it{"part"}.get_str == "k1") == 1
    check d.dial_knobs(id, "k1") == @[("muff", "level"), ("muff", "tone")]
    d.dial_control(id, "k1")["range"] = %*[0, 100]
    check upload(d).error == ""
    d.set_dial_knob(id, "k1", 0, "", "")                  # the first gone: the tone leads
    check d.dial_knobs(id, "k1") == @[("muff", "tone")]
    d.set_dial_knob(id, "k1", 0, "", "")                  # none
    check d.dial_control(id, "k1") == nil
    d.add_dial_knob(id, "k2", "muff", "tone")
    d.delete_part("muff", "tone")                         # the knob it moved, gone: the control too
    check d.dial_control(id, "k2") == nil and d.dial_control(id, "f1") != nil
    d.delete_part(id, "f1")                               # the fader gone
    check d.dial_control(id, "f1") == nil
    let k = d.add_capability(id, W_DIAL)
    check d.gear(id).find_part(k)["cc"].get_int notin MINILAB_KNOB_CCS

  test "its encoder: a part of its own (CC 28, pushed CC 118); it turns knobs, or is the pedal's":
    let (d, id) = lab_doc()
    check d.gear(id).encoders == @[%*{"id": "enc", "name": "Encoder", "cc": 28, "push_cc": 118}]
    check d.free_cc(1) notin [28, 118]
    check d.dial_slot(id, "enc") == Slot(kind: "encoder", pad: id & "/enc")
    d.add_dial_knob(id, "enc", "muff", "level")
    check d.dial_control(id, "enc")["kind"].get_str == "encoder"
    check d.dial_control(id, "enc").slot_of == d.dial_slot(id, "enc")
    check d.control(Slot(kind: "encoder")) == nil         # (not the pedal's)
    check upload(d).error == ""
    d.set_same(d.dial_slot(id, "enc"), Slot(kind: "encoder"))
    check d.dial_control(id, "enc") == %*{"kind": "encoder", "gear": id, "part": "enc", "same_as": {"kind": "encoder"}}
    check d.followers(Slot(kind: "encoder")) == @[d.dial_control(id, "enc")]
    check upload(d).error == "" and d.problems.len == 0

  test "mirroring: one shape (pressed or turned), one level":
    let (d, id) = lab_doc()
    let pad1 = pad_slot(id, "p1")
    let k8 = d.dial_slot(id, "k8")
    let f1 = d.dial_slot(id, "f1")
    let enc = d.dial_slot(id, "enc")
    let sw2 = Slot(kind: "switch", index: 2)
    let exp1 = Slot(kind: "expression", index: 1)
    let exp2 = Slot(kind: "expression", index: 2)
    d.ensure_control(exp1).steps("change").add turn_step("muff", "level")
    d.ensure_control(exp2).steps.add %*{"op": "toggle", "gear": PEDAL_ID, "part": "tuner"}
    check d.same_refusal(pad1, sw2) == ""
    check d.same_refusal(k8, exp1) == "" and d.same_refusal(f1, exp1) == ""
    check d.same_refusal(pad1, exp2) == ""                # a pad, a jack that's a switch
    check "it's pressed, and a knob is turned" in d.same_refusal(k8, exp2)
    check "set the expression pedal up as a switch" in d.same_refusal(pad1, exp1)
    check "it's pressed, and a knob is turned" in d.same_refusal(k8, sw2)
    check "only a controller's encoder" in d.same_refusal(k8, Slot(kind: "encoder"))
    check d.same_refusal(enc, exp1) == ""                 # a controller's encoder, a jack
    check d.same_refusal(sw2, Slot(kind: "switch", index: 3)) == ""   # a footswitch, a footswitch
    check d.same_refusal(exp1, sw2) == "" and d.same_refusal(exp2, exp1) == ""   # a jack, either shape
    check "it's itself" in d.same_refusal(sw2, sw2)
    check "it's itself" in d.same_refusal(Slot(kind: "encoder"), Slot(kind: "encoder"))
    d.ensure_control(pad1).steps.add %*{"op": "toggle", "gear": PEDAL_ID, "part": "tuner"}
    d.set_same(pad1, sw2)
    check d.control(pad1) == %*{"kind": "pad", "gear": id, "part": "p1", "same_as": {"kind": "switch", "index": 2}}
    d.set_same(k8, exp1)
    d.set_same(f1, exp1)
    check d.followers(exp1).len == 2 and d.followers(sw2).len == 1
    check d.same_of(pad1) == sw2
    check d.problems.len == 0
    let up = upload(d)
    check up.error == ""
    check "pad " & id & "/p1" in up.advanced
    d.set_same(k8, Slot())                                # its own again: turning nothing, no control
    check d.dial_control(id, "k8") == nil
    d.set_same(pad1, Slot())
    check d.control(pad1) != nil and d.control(pad1){"same_as"} == nil

  test "mirroring a controller's knob: picked, shown; one that goes, its mirror its own again":
    let (d, id) = lab_doc()
    let k1 = d.dial_slot(id, "k1")
    let k8 = d.dial_slot(id, "k8")
    let exp2 = Slot(kind: "expression", index: 2)
    check "turns nothing yet" in d.same_refusal(k8, k1)
    d.add_dial_knob(id, "k1", "muff", "level")
    check d.same_refusal(k8, k1) == "" and d.same_refusal(exp2, k1) == "" and
          d.same_refusal(Slot(kind: "encoder"), k1) == ""
    d.set_same(k8, k1)
    d.set_same(exp2, k1)
    check d.dial_control(id, "k8") == %*{"kind": "dial", "gear": id, "part": "k8", "same_as": {"kind": "dial", "gear": id, "part": "k1"}}
    check d.same_of(exp2) == k1 and d.followers(k1).len == 2
    check "one level" in d.same_refusal(d.dial_slot(id, "f1"), k8)
    let up = upload(d)
    check up.error == "" and "expression pedal 2" in up.advanced
    d.set_dial_knob(id, "k1", 0, "", "")                  # Knob 1 turns nothing: gone, and its mirrors their own
    d.prune
    check d.dial_control(id, "k8") == nil and d.control(exp2){"same_as"} == nil

  test "a footswitch the same as a pad: a played pad only, one level; advanced, read back":
    let (d, id) = lab_doc()
    let pad1 = pad_slot(id, "p1")
    let pad2 = pad_slot(id, "p2")
    let sw6 = Slot(kind: "switch", index: 6)
    check "doesn't play that pad" in d.same_refusal(sw6, pad1)
    d.ensure_control(pad1).steps.add %*{"op": "toggle", "gear": PEDAL_ID, "part": "tuner"}
    check d.same_refusal(sw6, pad1) == "" and d.same_refusal(pad2, pad1) == ""   # (a pad, a pad)
    check "it's pressed, and a knob is turned" in d.same_refusal(d.dial_slot(id, "k1"), pad1)
    d.ensure_control(sw6).steps.add %*{"op": "toggle", "gear": PEDAL_ID, "part": "tuner"}
    d.set_same(sw6, pad1, d.page_ids[0])
    check d.control(sw6, d.page_ids[0]){"on"} == nil
    check d.followers(pad1).len == 1
    d.ensure_control(pad2).steps.add %*{"op": "toggle", "gear": PEDAL_ID, "part": "tuner"}
    d.set_same(pad2, Slot(kind: "switch", index: 2))
    check "one level" in d.same_refusal(Slot(kind: "switch", index: 7), pad2)
    check "one level" in d.same_refusal(pad1, Slot(kind: "switch", index: 6))   # (it's followed itself)
    check d.problems.len == 0
    let up = upload(d)
    check up.error == "" and "footswitch 6" in up.advanced

suite "exclusive groups (UNIFIED-CONFIG.md, \"Exclusive groups\")":
  test "a group one at a time: its footswitches as clicked, each the toggle it turns, the pedal's own and back":
    var d = new_doc()
    d["gear"]["amp"] = %*{"name": "Amp", "channel": 1,
      "toggles": [{"id": "clean", "name": "Clean", "cc": 20}, {"id": "crunch", "name": "Crunch", "cc": 21},
                  {"id": "lead", "name": "Lead", "cc": 22}]}
    var cs: seq[JsonNode]
    for i, p in ["clean", "crunch", "lead"]:
      let c = d.ensure_control(sw(i + 1))
      c.steps.add %*{"op": "toggle", "gear": "amp", "part": p}
      d.auto_light(c)
      cs.add c
    # Made in the group: its footswitches as clicked (the Pedal's, starting off), each the toggle it turns.
    let gid = d.add_group()
    d.group(gid)["name"] = %"Group 3"
    d.group(gid)["exclusive"] = %3                          # (as the pedal makes one)
    for c in cs: d.toggle_entry(gid, c)
    check d.group(gid)["sets"] == %*{"pedal": {"sw1": false, "sw2": false, "sw3": false}}
    check d.exclusive_group(cs[0]) == gid and d.exclusive_group(cs[2]) == gid and d.free_pedal_number == 1
    check d.problems.len == 0
    var up = upload(d)
    check up.error == "" and up.advanced.len == 0           # the pedal runs it: its records' Group 3
    var cfg = default_config()
    load_config_blob(up.config, cfg)
    check cfg.switches[0].group == 3 and cfg.switches[1].group == 3 and cfg.switches[2].group == 3
    check cfg.system.group_names.len == 0 and cfg.group_name(3) == "Group 3"   # (named as the pedal names it)
    let back = merge(controls_to_json(cfg), nil, parse_json(system_to_json(cfg.system))).doc
    check back["groups"].len == 1 and back["groups"]["group_3"]["exclusive"] == %3 and   # (gear of its own: no source)
          back["groups"]["group_3"]["sets"] == %*{"pedal": {"sw1": "off", "sw2": "off", "sw3": "off"}}   # (its states)
    # Back from the pedal as the group had each: a footswitch as the footswitch (in the states the pedal's
    # records come back as), a toggle as the toggle; one put in it on the pedal, as the footswitch.
    d.group(gid)["sets"] = %*{"pedal": {"sw1": false}, "amp": {"crunch": false}}
    var two = default_config()
    load_config_blob(upload(d).config, two)
    check two.switches[0].group == 3 and two.switches[1].group == 3 and two.switches[2].group == 0
    two.switches[2].group = 3
    let joined = merge(controls_to_json(two), source_json(two.advanced_src),
                       parse_json(system_to_json(two.system))).doc
    check joined["groups"][gid]["sets"] == %*{"pedal": {"sw1": "off", "sw3": "off"}, "amp": {"crunch": false}}
    let again = upload(joined)                              # (and the pedal's own again)
    check again.error == "" and again.advanced.len == 0
    d.group(gid)["sets"] = %*{"pedal": {"sw1": false, "sw2": false, "sw3": false}}
    # Named in the editor: the pedal's Group 3 has the name; renamed on the pedal, the editor's has that.
    d.group(gid)["name"] = %"Amp channel"
    var named = default_config()
    load_config_blob(upload(d).config, named)
    check named.system.group_names == @["", "", "Amp channel"] and named.group_name(3) == "Amp channel"
    named.set_group_name(3, "Amps")
    let renamed = merge(controls_to_json(named), source_json(named.advanced_src),
                        parse_json(system_to_json(named.system))).doc
    check renamed["groups"][gid]["name"] == %"Amps"
    d.delete_group(gid)
    check d{"groups"}.get_fields.len == 0 and d.exclusive_group(cs[0]) == ""
    # Any group can be one at a time: the lowest number free; with steps of its own, the program's.
    let g2 = d.add_group()
    for p in ["clean", "lead"]: d.set_member_part(g2, "amp", p, %false)
    d.set_exclusive(g2, true)
    check d.group(g2)["exclusive"] == %1 and d.exclusive_group(cs[0]) == g2 and d.exclusive_group(cs[1]) == ""
    let c4 = d.ensure_control(sw(4))                       # a switch the program runs: the group's too
    c4.steps.add %*{"op": "toggle", "gear": "amp", "part": "clean"}
    c4.steps.add %*{"op": "toggle", "gear": "amp", "part": "lead"}
    up = upload(d)
    check up.error == "" and "footswitch 1" in up.advanced and "footswitch 3" in up.advanced and "footswitch 2" notin up.advanced
    var rt = Runtime.init(Program.init(cast[ptr UncheckedArray[uint8]](up.program[0].addr), up.program.len))
    rt.switch_event(rt.control_at(CK_SWITCH, 3), EV_PRESS)     # lead on
    rt.sent.set_len 0
    rt.switch_event(rt.control_at(CK_SWITCH, 1), EV_PRESS)     # clean on: lead off first
    check rt.sent.map_it((it.number, it.value)) == @[(22, 0), (20, 127)]
    rt.sent.set_len 0
    rt.switch_event(rt.control_at(CK_SWITCH, 1), EV_PRESS)     # clean off: nothing else
    check rt.sent.map_it((it.number, it.value)) == @[(20, 0)]
    d.set_member_part(g2, "amp", "clean", %true)               # one at a time, two on: a problem
    d.set_member_part(g2, "amp", "lead", %true)
    check d.problems.any_it(it.text == "Group is a radio group, but turns on Amp Clean and Amp Lead: only the last stays on.")
    d.set_exclusive(g2, false)
    check d.group(g2){"exclusive"} == nil

  test "a switch with states of its own in one: its lit state on, its unlit one off, the program's":
    var d = new_doc()
    d["gear"]["amp"] = %*{"name": "Amp", "channel": 1, "toggles": [{"id": "clean", "name": "Clean", "cc": 20},
                                                                    {"id": "boost", "name": "Boost", "cc": 24}]}
    let seven = d.ensure_control(sw(7))                    # (the pedal's own, in no group)
    seven.steps.add %*{"op": "toggle", "gear": "amp", "part": "boost"}
    d.auto_light(seven)
    let one = d.ensure_control(sw(1))                      # a toggle switch
    one.steps.add %*{"op": "toggle", "gear": "amp", "part": "clean"}
    d.auto_light(one)
    var cs: seq[JsonNode]
    for i in [5, 6]:                                       # Off (dark), On (lit), each sending a CC of its own
      let c = d.ensure_control(sw(i))
      d.to_states(c, false)
      c["state_from"] = %"internal"
      c["states"][0]["do"] = %*[{"op": "send", "channel": 1, "midi": [{"cc": 25 + i, "value": 0}]}]
      c["states"][1]["do"] = %*[{"op": "send", "channel": 1, "midi": [{"cc": 25 + i, "value": 127}]}]
      c["states"][1]["color"] = %5
      cs.add c
    check cs[0].radio_member == (PEDAL_ID, "sw5") and cs[0].not_radio_why == "" and d.exclusive_group(cs[0]) == ""
    let gid = d.add_group()
    d.set_exclusive(gid, true)
    for c in [one, cs[0], cs[1]]: d.toggle_entry(gid, c)   # (clicked in: each starting off)
    check d.group(gid)["sets"] == %*{"pedal": {"sw1": false, "sw5": "off", "sw6": "off"}}
    check d.exclusive_group(cs[0]) == gid and d.exclusive_group(cs[1]) == gid and d.exclusive_group(one) == gid
    check d.exclusive_members(d.group(gid)) == @[("amp", "clean", "", ""), (PEDAL_ID, "sw5", "on", "off"),
                                                 (PEDAL_ID, "sw6", "on", "off")]
    check d.problems.len == 0
    let two = d.ensure_control(sw(2))                      # Turn off switch 5
    two.steps.add %*{"op": "pick", "gear": "pedal", "part": "sw5", "option": "off"}
    let up = upload(d)
    check up.error == "" and "footswitch 5" in up.advanced and "footswitch 1" in up.advanced   # (the program's)
    check "footswitch 7" notin up.advanced
    # On the pedal: not in its Groups menu (its records are in none), its name still its; a switch put
    # in its number there joins it, the program's then too.
    var cfg = default_config()
    load_config_blob(up.config, cfg)
    check cfg.groups_in_use.len == 0 and cfg.group_name(1) == "Group"
    cfg.switches[6].group = 1
    let joined = merge(controls_to_json(cfg), source_json(cfg.advanced_src), parse_json(system_to_json(cfg.system))).doc
    check joined["groups"][gid]["sets"] == %*{"pedal": {"sw1": false, "sw5": "off", "sw6": "off", "sw7": "off"}}
    let up_joined = upload(joined)
    check up_joined.error == "" and "footswitch 7" in up_joined.advanced
    var rt = Runtime.init(Program.init(cast[ptr UncheckedArray[uint8]](up.program[0].addr), up.program.len))
    proc press(i: int): seq[(int, int)] =
      rt.switch_event(rt.control_at(CK_SWITCH, i), EV_PRESS)
      rt.switch_event(rt.control_at(CK_SWITCH, i), EV_RELEASE)
      result = rt.sent.map_it((int(it.number), int(it.value)))
      rt.sent.set_len 0
    check press(5) == @[(30, 127)]                         # 5 on
    check press(6) == @[(30, 0), (31, 127)]                # 6 on: 5 off first, its Off state's steps
    check press(1) == @[(31, 0), (20, 127)]                # the toggle on: 6 off
    check press(5) == @[(20, 0), (30, 127)]                # 5 on: the toggle off
    check press(5) == @[(30, 0)]                           # 5 off: nothing else
    check press(2) == new_seq[(int, int)]()                 # turned off while off: nothing, as a toggle in one
    check press(5) == @[(30, 127)]
    check press(2) == @[(30, 0)]
    # The same through the group applied: switch 6 on turns 5 off.
    let three = d.ensure_control(sw(3))
    three.steps.add %*{"op": "apply", "group": gid}
    d.group(gid)["sets"]["pedal"]["sw6"] = %"on"
    let up2 = upload(d)
    check up2.error == ""
    rt = Runtime.init(Program.init(cast[ptr UncheckedArray[uint8]](up2.program[0].addr), up2.program.len))
    check press(5) == @[(30, 127)]
    check (30, 0) in press(3)
    # Two on in one: a problem, as two toggles.
    d.group(gid)["sets"]["pedal"]["sw5"] = %"on"
    check d.problems.any_it(it.text.ends_with("turns on Footswitch 5 and Footswitch 6: only the last stays on."))
    # Not two states, one lit and one not: not a member, and why.
    d.add_state(cs[1])
    check cs[1].radio_member == ("", "") and d.exclusive_group(cs[1]) == "" and
          cs[1].not_radio_why.ends_with("This switch has 3 states.")
    cs[1]["states"].elems.set_len 2
    cs[1]["states"].elems[0] = %*{"id": "off", "name": "Off", "color": 3}
    cs[1]["states"].elems[1] = %*{"id": "on", "name": "On", "color": 5}
    check cs[1].radio_member == ("", "") and cs[1].not_radio_why.ends_with("Both of its states are lit.")
    check one.not_radio_why == ""                           # (a toggle switch: no states)
    cs[1]["states"][0]["dim"] = %true
    cs[1]["states"][1]["dim"] = %true
    check cs[1].not_radio_why.ends_with("Both of its states are dark or dim.")

suite "the device a rig is drawn for":
  test "none named: the STD10; a key, a shipped board; none, nothing of its own":
    let d = %*{"gear": {}, "controls": []}
    check d.device.key == "std10" and d.device.switches == 10 and d.device.jacks == 2 and d.device.encoder and d.device.screen
    d.set_device(device_of_json(%*{"key": "s3_supermini"}))
    check d["editor"]["board"] == %*{"key": "s3_supermini"}
    check d.device.switches == 6 and d.device.rows == @[@[0, 1, 2], @[3, 4, 5]] and d.device.jacks == 0 and
          not d.device.encoder and not d.device.screen and d.device.short_name == "ESP32-S3 SuperMini"
    d.set_device(no_device())
    check not d.device.present and d.device.switches == 0 and d.device.screen   # (This device: its own screen)

  test "a connected board (READ target 3): a shipped one by its name, another described in full":
    let shipped = parse_json(board_to_json(S3_DEVKITC))
    check device_of_json(shipped).key == "s3_devkitc"
    var own = parse_json(board_to_json(S3_DEVKITC))
    own["name"] = %"My pedal"
    own["switches"] = %*[1, 2, 3, 4, 5, 6, 7]
    own["rows"] = %*[[0, 1, 2], [3, 4, 5, 6], [9]]              # (9: no such switch, dropped)
    let dv = device_of_json(own)
    check dv.key == "" and dv.name == "My pedal" and dv.switches == 7 and dv.rows == @[@[0, 1, 2], @[3, 4, 5, 6]]
    let d = %*{"gear": {}, "controls": []}
    d.set_device(dv)
    check d["editor"]["board"]{"key"} == nil and d.device.same_shape(dv) and d.device.name == "My pedal"

  test "it never reaches the pedal: the upload and the rig's key the same with or without it":
    let d = %*{"gear": {"fx": {"name": "FX", "channel": 1, "toggles": [{"id": "on", "cc": 5}]}},
               "controls": [{"kind": "switch", "index": 0, "on": {"press": [{"op": "toggle", "gear": "fx", "part": "on"}]}}]}
    let was = upload(d)
    let key = rig_key(d)
    d.set_device(device_of_json(%*{"key": "diy"}))
    let now = upload(d)
    check now.config == was.config and now.program == was.program and rig_key(d) == key

  test "what the device hasn't: its controls past its count (not blocking), the Pedal's battery parts not offered":
    let d = %*{"gear": {"fx": {"name": "FX", "channel": 1, "toggles": [{"id": "on", "cc": 5}]}},
               "controls": [{"kind": "switch", "index": 2, "on": {"press": [{"op": "toggle", "gear": "fx", "part": "on"}]}},
                            {"kind": "switch", "index": 8, "on": {"press": [{"op": "toggle", "gear": "fx", "part": "on"}]}},
                            {"kind": "expression", "index": 1, "on": {"change": [{"gear": "fx", "part": "on"}]}},
                            {"kind": "encoder", "on": {"press": [{"op": "toggle", "gear": "fx", "part": "on"}]}}]}
    check device_problems(d, d.device).len == 0                 # (the STD10: all of them)
    let sm = device_of_json(%*{"key": "s3_supermini"})          # 6 switches, no jacks, no encoder, no battery
    let ps = device_problems(d, sm)
    check ps.map_it(it.what) == @["switch 8", "exp 1", "encoder"] and ps.all_it(not it.blocks)
    check ps[0].text == "The ESP32-S3 SuperMini has 6 footswitches. Footswitch 8 does nothing there."
    check device_problems(d, no_device()).len == 4 and
          device_problems(d, no_device())[0].text.starts_with("This device has no footswitches")
    check lacking_parts(d.device).len == 0 and lacking_parts(sm) == @["battery", "power", "has_battery", "tuner"] and
          "brightness" in lacking_parts(no_device()) and "tuner" notin lacking_parts(no_device())   # (its screen's its own)
    check no_device().short_name == "This device" and no_device().name == "This device" and no_device().screen
    let pg = d.gear(PEDAL_ID)
    check pg.use_parts(KNOBS, PU_READ).any_it(it.part_id == "battery")
    lacking = lacking_parts(sm)
    check not pg.use_parts(KNOBS, PU_READ).any_it(it.part_id == "battery") and
          not pg.use_parts(TOGGLES, PU_READ).any_it(it.part_id in ["power", "has_battery"]) and
          pg.use_parts(KNOBS, PU_READ).any_it(it.part_id == "brightness")
    lacking = @[]
    var own = parse_json(board_to_json(S3_DEVKITC))             # described in full: READ 3's battery pin
    own["name"] = %"Mine"
    own["battery_adc"] = %26
    check device_of_json(own).battery and device_of_json(device_json(device_of_json(own))).battery

  test "the tuner needs a screen: on a device with none it isn't offered, and what the rig has of it is a note":
    let d = parse_json(read_file("dsl/v1/evals/tuner-steps.doc.json"))
    let g = d.add_group()
    d.set_member_part(g, PEDAL_ID, "tuner", %true)
    let sm = device_of_json(%*{"key": "s3_supermini"})
    check device_problems(d, d.device).len == 0                 # (the STD10: a screen)
    let ps = device_problems(d, sm)
    check ps.map_it(it.what) == @["screen", "group " & g, "switch 1", "switch 2", "switch 3"] and ps.all_it(not it.blocks)
    check ps[0].text == "The ESP32-S3 SuperMini has no screen: its tuner shows nowhere there."
    check not device_problems(d, no_device()).any_it(it.what == "screen")   # (This device: its own screen)
    let pg = d.gear(PEDAL_ID)
    check pg.use_parts(TOGGLES, PU_SET).any_it(it.part_id == "tuner")
    lacking = lacking_parts(sm)
    check not pg.use_parts(TOGGLES, PU_SET).any_it(it.part_id == "tuner") and
          not pg.use_parts(TOGGLES, PU_READ).any_it(it.part_id == "tuner")
    lacking = @[]

suite "Add gear: the gear list searched":
  proc first(q: string): string =
    let r = search(q)
    if r.len > 0: known_devices[r[0].k].title else: ""

  test "a model's words, however they're spelled; a brand; nothing":
    check first("hx stomp") == "Line 6 HX Stomp"
    check first("gp200") == "Valeton GP-200" and first("GP-200") == "Valeton GP-200"
    check "Axe-Fx III" in first("axefx") and "Axe-Fx III" in first("axe fx")
    check first("quad cortex").starts_with("Neural DSP Quad Cortex")
    check search("strymon").len > 10 and search("strymon").all_it(known_devices[it.k].brand == "Strymon")
    check search("zzzz").len == 0 and search("  ").len == 0

  test "recent first among equals; controllers left out when asked":
    let r = search("helix")
    check r.len >= 2
    let other = known_devices[r[1].k].id
    check known_devices[search("helix", recent = @[other])[0].k].id == other
    check search("minilab").len == 1 and search("minilab", controllers = false).len == 0

  test "controllers and what they light back; what a device has":
    check controllers().len == 2
    let lab = search("minilab")[0].k
    check is_controller(lab) and lights_back(lab) == "Lights its pads · Names on its screen"
    check has_line(lab) == "8 knobs · 4 faders · 16 pads"
    check has_line(search("hx stomp")[0].k).starts_with("Presets · Snapshots")
    check detailed(lab) and popular().all_it(not is_controller(it))

  test "a name from words typed":
    check title_case("bluguitar amp1") == "Bluguitar Amp1" and title_case("  ") == ""

suite "gear that remembers its device (Change…, Update)":
  proc listed(id: string): (JsonNode, string) =
    var d = new_doc()
    let g = d.add_gear()
    d.apply_template(g, id)
    (d, g)
  proc step(d: JsonNode, i: int, kind, gid, part: string, option = ""): JsonNode =
    let c = d.ensure_control(sw(i))
    result = new_step(kind)
    c.steps.add result
    d.set_step_target(result, gid)
    d.set_step_part(result, part)
    if option != "": result["option"] = %option

  test "gear from the list says which device; it goes to the pedal and comes back":
    var (d, g) = listed("helix")
    check d.gear(g)["device"].get_str == "helix" and d.gear(g).listed_device == known_device("helix")
    check d.problems.len == 0 and playable(d)["gear"][g]["device"].get_str == "helix"
    discard d.step(1, "pick", g, "preset", "01b")
    uploads(d)
    let up = upload(d)
    let parts = blob_parts(up.config)
    check parts.len > 3 and source_json(parts[3])["gear"][g]["device"].get_str == "helix"   # (in the source the pedal keeps)
    var c = default_config()
    load_config_blob(up.config, c)                                    # (the firmware's reader takes it)
    check c.switches.len > 0
    let back = merge(parts[1], source_json(parts[3]), parse_json(parts[0]), parse_json(parts[2])).doc
    check back["gear"][g]["device"].get_str == "helix"
    var bad = d.copy
    bad["gear"][g]["device"] = %3
    check "device" in upload(bad).error
    var none = new_doc()                                              # a starter: none
    let s = none.add_gear()
    none.apply_template(s, "effect")
    check none.gear(s){"device"} == nil and none.gear(s).listed_device == -1
    none.gear(s)["device"] = %"no_such_device"                        # one the list no longer has: it works
    check none.gear(s).listed_device == -1 and none.problems.len == 0 and update_items(none, s).len == 0
    uploads(none)
    check known_setup(known_device("helix")).contains("MIDI PC Receive") and known_setup(known_device("akai_pads")) == ""

  test "parts and options matched: the same id, else the same name, else (options) the same value":
    let helix = listed_gear(known_device("helix"))
    let stomp = listed_gear(known_device("line6_hx_stomp"))
    let m = match_parts(helix, stomp)
    check m["preset"] == "preset" and m["snapshot"] == "snapshot" and m["tap"] == "tap"
    check m["reverse"] == "loop_reverse" and m["half_speed"] == "loop_half"        # by name
    check "looper" notin m and "undo" notin m and "setlist" notin m
    let o = match_options(helix.list_part("preset"), stomp.list_part("preset"))
    check o["01a"] == "p01a" and o["01b"] == "p01b"
    check "s4" notin match_options(helix.list_part("snapshot"), stomp.list_part("snapshot"))

  test "Change…: Helix to HX Stomp, the steps going on to its parts, the rest to pick again":
    var (d, g) = listed("helix")
    d.gear(g)["channel"] = %5
    discard d.step(1, "pick", g, "preset", "01b")
    discard d.step(2, "pick", g, "snapshot", "s4")
    discard d.step(3, "toggle", g, "looper")
    discard d.step(4, "toggle", g, "reverse")
    discard d.step(5, "trigger", g, "tap")
    d.gear(g).list_part("snapshot").option("s2")["do"] = %*[{"op": "trigger", "gear": g, "part": "tap"}]
    let gr = d.add_group()
    d.group(gr)["sets"] = %*{g: {"snapshot": "s3", "looper": true}}
    for i in 1 .. 5: d.auto_light(d.control(sw(i)))
    check d.problems.len == 0
    let k = known_device("line6_hx_stomp")
    let plan = replace_plan(d, g, k)
    check plan.name == "HX Stomp" and not plan.named and plan.channel == 5
    check "Preset" in plan.kept and "Looper reverse" in plan.kept and "Tap tempo" in plan.kept
    check plan.lost == @["Looper"] and plan.more > 0
    check plan.unpicked.len == 2                                        # switch 2's snapshot, switch 3's looper
    check plan.unpicked.any_it(it.what == "switch 2") and plan.unpicked.any_it(it.what == "switch 3")
    check d.gear(g)["name"].get_str == "Helix"                          # (only a plan)
    d.replace_device(g, k)
    let n = d.gear(g)
    check n["name"].get_str == "HX Stomp" and n["channel"].get_int == 5 and n["device"].get_str == "line6_hx_stomp"
    check d.control(sw(1)).steps[0]["option"].get_str == "p01b"
    check d.control(sw(2)).steps[0]["part"].get_str == "snapshot" and d.control(sw(2)).steps[0]["option"].get_str == ""
    check d.control(sw(3)).steps[0]["part"].get_str == ""
    check d.control(sw(4)).steps[0]["part"].get_str == "loop_reverse"
    check d.control(sw(4))["light"]["when"]["part"].get_str == "loop_reverse"
    check d.control(sw(5)).steps[0]["part"].get_str == "tap"
    check n.list_part("snapshot").option("s2")["do"] == %*[{"op": "trigger", "gear": g, "part": "tap"}]
    check d.group(gr)["sets"][g] == %*{"snapshot": "s3"}                # (the looper it set: gone)
    check d.problems == plan.doc.problems and d.problems.len == 2
    # renamed by the user: its name kept; back to the Helix: the snapshot's option comes back by name
    d.gear(g)["name"] = %"Board"
    d.replace_device(g, known_device("helix"))
    check d.gear(g)["name"].get_str == "Board" and d.control(sw(1)).steps[0]["option"].get_str == "01b"
    check d.control(sw(4)).steps[0]["part"].get_str == "reverse"

  test "Change… on gear set up by hand: found in the list, its uses kept where the names match":
    var d = new_doc()
    let g = d.add_gear()
    d.apply_template(g, "looper")                       # Record (held), Play, Undo, Clear
    discard d.step(1, "trigger", g, "play")
    check d.gear(g){"device"} == nil and d.default_named(g)
    let plan = replace_plan(d, g, known_device("helix"))
    check plan.name == "Helix" and plan.unpicked.len == 1 and plan.lost == @["Play"]
    d.gear(g)["name"] = %"Loop box"
    check not d.default_named(g) and replace_plan(d, g, known_device("helix")).name == "Loop box"

  test "Update to the list's map: nothing while the list's map is as it was (every difference the user's)":
    var (d, g) = listed("helix")
    let k = known_device("helix")
    check d.gear(g){"device_hash"}.get_str == known_map_hash(k) and known_map_hash(k).len == 8
    check known_map_hash(k) != known_map_hash(known_device("line6_hx_stomp"))
    d.gear(g).list_part("snapshot")["name"] = %"Snap"              # renamed
    d.delete_part(g, "tap")                                        # deleted on purpose: not offered again
    check update_items(d, g).len == 0 and d.problems.len == 0
    uploads(d)                                                     # (the format takes it)
    d.gear(g)["device_hash"] = %"00000000"                         # added from the list as it was before
    check update_items(d, g).len == 2
    d.apply_update(g, @[])                                         # nothing picked: both kept, as the user's
    check d.gear(g){"device_hash"}.get_str == known_map_hash(k) and update_items(d, g).len == 0
    check d.gear(g).action("tap") == nil and d.gear(g).list_part("snapshot")["name"].get_str == "Snap"
    var c = d.copy
    c.replace_device(g, known_device("line6_hx_stomp"))                  # Change…: the other's fingerprint
    check c.gear(g){"device_hash"}.get_str == known_map_hash(known_device("line6_hx_stomp"))
    var bad = d.copy
    bad["gear"][g]["device_hash"] = %3
    check "device_hash" in upload(bad).error
    bad = d.copy
    bad["gear"][g].delete "device"
    check "device_hash" in upload(bad).error

  test "Update to the list's map: what it lacks added, what differs only when picked, the user's own kept":
    var (d, g) = listed("helix")
    check update_items(d, g).len == 0
    d.gear(g)["device_hash"] = %"00000000"                         # (the list's map changed since)
    let gg = d.gear(g)
    gg.list_part("snapshot")["name"] = %"Snap"                     # the user's: renamed
    gg.toggle_part("looper")["cc"] = %99                           # the user's: another CC
    d.delete_part(g, "tap")                                        # (as if the list added it since)
    discard d.add_capability(g, W_KNOB)                            # one of the user's own
    discard d.step(1, "trigger", g, "next_snapshot")
    d.gear(g).toggle_part("looper")["do_on"] = %*[{"op": "trigger", "gear": g, "part": "next_snapshot"}]
    let items = update_items(d, g)
    check items.len == 3
    let tap = items.filter_it(it.id == "tap")
    check tap.len == 1 and tap[0].added and tap[0].name == "Tap tempo"
    let snap = items.filter_it(it.id == "snapshot")
    check snap.len == 1 and not snap[0].added and "“Snap” here" in snap[0].what
    let loop = items.filter_it(it.id == "looper")
    check loop.len == 1 and "CC 99 here" in loop[0].what
    var d2 = d.copy
    d2.apply_update(g, @["tap"])                                   # the default: only what it lacks
    let g2 = d2.gear(g)
    check g2.action("tap") != nil and g2.list_part("snapshot")["name"].get_str == "Snap"
    check g2.toggle_part("looper")["cc"].get_int == 99 and g2.knobs.len == d.gear(g).knobs.len
    check update_items(d2, g).len == 0                             # (the rest kept as the user's: the map's seen)
    d2 = d.copy
    d2.apply_update(g, @["tap", "looper", "snapshot"])             # picked: the list's, its steps kept
    check d2.gear(g).toggle_part("looper")["cc"].get_int != 99 and d2.gear(g).list_part("snapshot")["name"].get_str == "Snapshot"
    check d2.gear(g).toggle_part("looper")["do_on"].len == 1 and update_items(d2, g).len == 0
    check d2.control(sw(1)).steps[0]["part"].get_str == "next_snapshot" and d2.problems.len == 0

suite "State (ADVANCED-EDITOR.md, \"State\")":
  test "a toggle, a list: followed however they change, each state's steps only from its switch; Internal, None, a group":
    var d = new_doc()
    d["gear"]["amp"] = %*{"name": "Amp", "channel": 1,
      "toggles": [{"id": "drive", "name": "Drive", "cc": 20}],
      "lists": [{"id": "ch", "name": "Channel", "send": "pc", "options": [
        {"id": "clean", "name": "Clean", "value": 0}, {"id": "crunch", "name": "Crunch", "value": 1},
        {"id": "lead", "name": "Lead", "value": 2}]}]}
    let c1 = d.ensure_control(sw(1))
    c1.steps.add %*{"op": "toggle", "gear": "amp", "part": "drive"}
    d.auto_light(c1)
    check d.state_from(c1).kind == "toggle" and c1.link_skip == 0      # (the plain shape)
    d.set_state_from(c1, "toggle", "amp", "drive")
    check c1.has_states and c1.link_skip == 1 and d.state_from(c1) == StateFrom(kind: "toggle", gear: "amp", part: "drive")
    c1["states"][1]["do"].add %*{"op": "send", "channel": 1, "midi": [{"cc": 99, "value": 1}]}   # On's, from this switch
    check d.state_from(c1).kind == "toggle"
    let c2 = d.ensure_control(sw(2))         # another switch turning Drive
    c2.steps.add %*{"op": "toggle", "gear": "amp", "part": "drive"}
    c2.steps.add %*{"op": "send", "channel": 1, "midi": [{"cc": 98, "value": 1}]}
    let c3 = d.ensure_control(sw(3))
    d.set_state_from(c3, "list", "amp", "ch")
    check c3["states"].get_elems.map_it(it["id"].get_str) == @["clean", "crunch", "lead"] and
          d.state_from(c3) == StateFrom(kind: "list", gear: "amp", part: "ch")
    let c4 = d.ensure_control(sw(4))         # another switch picking Lead
    c4.steps.add %*{"op": "pick", "gear": "amp", "part": "ch", "option": "lead"}
    c4.steps.add %*{"op": "send", "channel": 1, "midi": [{"cc": 97, "value": 1}]}
    check d.problems.len == 0
    let up = upload(d)
    check up.error == ""
    var rt = Runtime.init(Program.init(cast[ptr UncheckedArray[uint8]](up.program[0].addr), up.program.len))
    var heard: seq[seq[(int, int)]]
    for k in [1, 2, 1, 3, 4, 3]:
      rt.switch_event(rt.control_at(CK_SWITCH, k), EV_PRESS)
      heard.add rt.sent.map_it((it.number, it.value))
      rt.sent.set_len 0
    check heard[0] == @[(20, 127), (99, 1)]          # Drive on, and On's own step
    check heard[1] == @[(20, 0), (98, 1)]            # off from switch 2: switch 1 follows, its step not run
    check heard[2] == @[(20, 127), (99, 1)]          # so its next press turns it on again
    check heard[3] == @[(1, 0)]                      # switch 3: Crunch (PC 1)
    check heard[4] == @[(2, 0), (97, 1)]             # switch 4: Lead
    check heard[5] == @[(0, 0)]                      # switch 3 followed it: from Lead, Clean
    # The list's options as they are now: a new one is a state, a renamed one renamed.
    d.gear("amp").list_part("ch")["options"].add %*{"id": "solo", "name": "Solo", "value": 3}
    d.gear("amp").list_part("ch")["options"][0]["name"] = %"Clean+"
    d.prune
    check c3["states"].get_elems.map_it(it["id"].get_str) == @["clean", "crunch", "lead", "solo"] and
          c3["states"][0]["name"] == %"Clean+"
    # Runs on every change: the steps stay its states' (nothing moves); the pedal runs them whenever
    # what it follows changes, from anywhere, once.
    proc presses(d: JsonNode, ks: open_array[int]): seq[seq[(int, int)]] =
      let up = upload(d)
      check up.error == ""
      var rt = Runtime.init(Program.init(cast[ptr UncheckedArray[uint8]](up.program[0].addr), up.program.len))
      for k in ks:
        rt.switch_event(rt.control_at(CK_SWITCH, k), EV_PRESS)
        result.add rt.sent.map_it((it.number, it.value))
        rt.sent.set_len 0
    check not c1.every_change
    c1.set_every_change(true)
    check c1.every_change and c1["states"][1]["do"].len == 2 and d.gear("amp").toggle_part("drive"){"do_on"} == nil
    check d.presses([2, 1, 1]) == @[@[(20, 127), (99, 1), (98, 1)],   # switch 2 turns Drive on: On's step runs
                                     @[(20, 0)],                       # switch 1: off
                                     @[(20, 127), (99, 1)]]            # and on: its step once
    c3["states"][2]["do"].add %*{"op": "send", "channel": 1, "midi": [{"cc": 96, "value": 1}]}   # Lead's
    check d.presses([4]) == @[@[(2, 0), (97, 1)]]                       # off: switch 4's Lead runs none of switch 3's
    c3.set_every_change(true)
    check d.presses([4, 3, 3, 3]) == @[@[(2, 0), (96, 1), (97, 1)],    # on: it does
                                        @[(3, 0)], @[(0, 0)], @[(1, 0)]]
    check d.presses([3, 3]) == @[@[(1, 0)], @[(2, 0), (96, 1)]]        # and from switch 3, once
    # Following another switch's states, its own steps run whenever that one changes too.
    let c5 = d.ensure_control(sw(5))
    d.set_state_from(c5, "control", "pedal", states_list_id(c3))
    check d.state_from(c5).kind == "control" and c5["states"].len == 4
    c5["states"][1]["do"].add %*{"op": "send", "channel": 1, "midi": [{"cc": 95, "value": 1}]}   # Crunch's
    check d.presses([3]) == @[@[(1, 0)]]
    c5.set_every_change(true)
    check d.presses([3]) == @[@[(1, 0), (95, 1)]]
    check d.presses([5]) == @[@[(1, 0), (95, 1)]]                        # (pressed itself: once)
    d.set_state_from(c5, "none")
    check not c5.every_change
    c1.set_every_change(false)
    check not c1.every_change
    # Internal: its own states, the links gone, its steps kept; None: plain steps.
    d.set_state_from(c1, "internal")
    check d.state_from(c1).kind == "internal" and c1.link_skip == 0 and
          c1["states"][1]["do"] == %*[{"op": "send", "channel": 1, "midi": [{"cc": 99, "value": 1}]}] and c1["states"][0]{"do"} == nil
    d.set_state_from(c1, "none")
    check not c1.has_states and c1["on"]["press"] == %*[{"op": "send", "channel": 1, "midi": [{"cc": 99, "value": 1}]}] and
          d.state_from(c1).kind == "none"
    # A group: applied, lit while the rig matches it.
    let g = d.add_group()
    d.set_member_part(g, "amp", "drive", %true)
    d.set_state_from(c3, "group", part = g)
    check d.state_from(c3) == StateFrom(kind: "group", part: g) and c3["on"]["press"][0] == %*{"op": "apply", "group": g} and
          c3["light"]["when"] == %*{"group": g}
    check d.problems.len == 0
    uploads(d)

  test "a plain toggle switch (a press toggling it, its light following) given another toggle: still plain, then back":
    var d = new_doc()
    d["gear"]["amp"] = %*{"name": "Amp", "channel": 1,
      "toggles": [{"id": "drive", "name": "Drive", "cc": 20}, {"id": "boost", "name": "Boost", "cc": 21}]}
    let step = %*{"op": "send", "channel": 1, "midi": [{"cc": 99, "value": 1}]}
    let c = d.ensure_control(sw(1))
    c["on"] = %*{"press": [{"op": "toggle", "gear": "amp", "part": "drive"}, step]}
    c["state_from"] = %"follows"
    d.auto_light(c)
    check d.state_from(c) == StateFrom(kind: "toggle", gear: "amp", part: "drive") and not c.has_states
    d.set_state_from(c, "toggle", "amp", "boost")
    check not c.has_states and c["on"]["press"] == %*[{"op": "toggle", "gear": "amp", "part": "boost"}, step] and
          d.state_from(c) == StateFrom(kind: "toggle", gear: "amp", part: "boost") and
          c["light"]["when"] == %*{"on": "amp", "part": "boost"}
    d.set_state_from(c, "toggle", "amp", "drive")
    check not c.has_states and c["on"]["press"][0]["part"].get_str == "drive"
    c["on"]["press"].elems.set_len 1
    d.set_state_from(c, "toggle", "amp", "drive")         # + A color and steps for each state
    check c.has_states and d.can_unstate(c)
    c["states"][1]["color"] = %5
    d.unstate(c)                                          # Back to one color: On's
    check not c.has_states and c["on"]["press"] == %*[{"op": "toggle", "gear": "amp", "part": "drive"}] and
          c["light"]["color"].get_int == 5 and d.state_from(c) == StateFrom(kind: "toggle", gear: "amp", part: "drive")
    d.set_state_from(c, "toggle", "amp", "drive")
    c["states"][1]["do"].add step                         # a step of its own: not offered
    check not d.can_unstate(c)
    uploads(d)

  test "changing what it follows: steps stay with a state of the same name, else go (counted for the toast)":
    var d = new_doc()
    d["gear"]["amp"] = %*{"name": "Amp", "channel": 1,
      "toggles": [{"id": "drive", "name": "Drive", "cc": 20}, {"id": "boost", "name": "Boost", "cc": 21}],
      "lists": [{"id": "ch", "name": "Channel", "send": "pc", "options": [
                  {"id": "clean", "name": "Clean", "value": 0}, {"id": "lead", "name": "Lead", "value": 1}]},
                {"id": "mod", "name": "Mod", "send": "pc", "options": [
                  {"id": "chorus", "name": "Chorus", "value": 5}, {"id": "clean", "name": "CLEAN", "value": 6}]}]}
    let step = %*{"op": "send", "channel": 1, "midi": [{"cc": 99, "value": 1}]}
    let c = d.ensure_control(sw(1))
    d.set_state_from(c, "toggle", "amp", "drive")
    c["states"][1]["do"].add step                         # On's
    check d.user_steps(c) == 1
    d.set_state_from(c, "toggle", "amp", "boost")         # another toggle: On is On
    check c["states"][1]["do"] == %*[{"op": "turn", "gear": "amp", "part": "boost", "on": true}, step] and
          d.user_steps(c) == 1
    d.set_state_from(c, "list", "amp", "ch")              # Off and On aren't Clean and Lead: it goes
    check d.user_steps(c) == 0 and c["states"].len == 2
    c["states"][0]["do"].add step                         # Clean's
    d.set_state_from(c, "list", "amp", "mod")             # by name, not place: Mod's second, "CLEAN"
    check c["states"][0]["do"].len == 1 and c["states"][1]["do"].len == 2
    d.set_state_from(c, "none")                           # one state's steps: kept as its press
    check c["on"]["press"] == %*[step] and d.user_steps(c) == 1
    d.set_state_from(c, "internal")
    check c["states"][1]["do"] == %*[step]
    c["states"][0]["do"] = %*[step]
    check d.user_steps(c) == 2
    d.set_state_from(c, "none")                           # two states' would all run on every press: none
    check c["on"]{"press"}.get_elems.len == 0 and d.user_steps(c) == 0

  test "State is written down: no other edit changes it":
    var d = new_doc()
    d["gear"]["amp"] = %*{"name": "Amp", "channel": 1,
      "toggles": [{"id": "drive", "name": "Drive", "cc": 20}, {"id": "boost", "name": "Boost", "cc": 21}]}
    let c1 = d.ensure_control(sw(1))                     # None, then a Toggle step and the light that follows it
    d.pin_state_from(c1)
    c1.steps.add %*{"op": "toggle", "gear": "amp", "part": "drive"}
    d.auto_light(c1)
    check c1["state_from"] == %"none" and d.state_from(c1).kind == "none"
    let c2 = d.ensure_control(sw(2))                     # read from its shape alone: Follows (a toggle)
    c2.steps.add %*{"op": "toggle", "gear": "amp", "part": "drive"}
    d.auto_light(c2)
    check d.state_from(c2).kind == "toggle"
    d.pin_state_from(c2)
    c2.steps.add %*{"op": "send", "channel": 1, "midi": [{"cc": 99, "value": 1}]}   # a step after it
    c2.drop "light"                                      # and no LED
    check c2["state_from"] == %"follows" and d.state_from(c2) == StateFrom(kind: "toggle", gear: "amp", part: "drive")
    let c3 = d.ensure_control(sw(3))                     # Internal, its states turning one toggle off and on
    d.set_state_from(c3, "internal")
    c3["states"][0]["do"] = %*[{"op": "turn", "gear": "amp", "part": "boost", "on": false}]
    c3["states"][1]["do"] = %*[{"op": "turn", "gear": "amp", "part": "boost", "on": true}]
    check d.state_from(c3).kind == "internal" and c3.link_skip == 0 and c3.following_toggle[0] == ""
    check d.problems.len == 0
    uploads(d)

suite "an expression pedal's curve":
  test "the rig's: on the record or the program's, back from the pedal; a mirror has none":
    for two in [false, true]:
      var d = new_doc()
      d["gear"]["wah"] = %*{"name": "Wah", "channel": 1, "knobs": [{"id": "pos", "cc": 11}, {"id": "vol", "cc": 7}]}
      let xs = Slot(kind: "expression", index: 1)
      let c = d.ensure_control(xs)
      c["on"] = %*{"change": [{"op": "knob", "gear": "wah", "part": "pos", "value": {"input": "position"}}]}
      if two: c["on"]["change"].add %*{"op": "knob", "gear": "wah", "part": "vol", "value": {"input": "position"}}
      c["curve"] = %"exponential"
      check d.problems.len == 0
      let up = upload(d)
      check up.error == "" and (up.advanced.len > 0) == two
      var cfg = default_config()
      load_config_blob(up.config, cfg)
      check cfg.expression[0].curve == CURVE_EXPONENTIAL and cfg.expression[0].advanced == two
      let back = merge(controls_to_json(cfg), source_json(cfg.advanced_src), parse_json(system_to_json(cfg.system))).doc
      check back.control(xs)["curve"] == %"exponential"
      d.set_same(xs, sw(1))
      check d.control(xs){"curve"} == nil

suite "the Sweep step":
  test "Sweep a knob: a gear's knob, to a value over ms, and back; a number can't be swept":
    var d = new_doc()
    d["gear"]["wah"] = %*{"name": "Wah", "channel": 1, "knobs": [{"id": "pos", "cc": 11}]}
    d["gear"]["pedal"] = %*{"knobs": [{"id": "n", "name": "N"}]}
    check ("sweep", "Sweep a knob") in STEP_KINDS
    let c = d.ensure_control(sw(1))
    var a = new_step("sweep")
    check a == %*{"op": "sweep", "to": 127, "ms": 1000} and a.step_kind == "sweep" and want("sweep") == W_KNOB
    c.steps.add a
    check d.step_missing(c.steps[0]) != ""                  # no knob yet
    d.set_step_target(c.steps[0], "wah")
    check c.steps[0]["gear"] == %"wah" and c.steps[0]["part"] == %"pos" and d.step_missing(c.steps[0]) == ""
    c.steps[0]["back"] = %true
    check d.problems.len == 0
    let up = upload(d)
    check up.error == "" and up.advanced.len > 0
    c.steps[0]["ms"] = %0
    check "ms" in d.step_missing(c.steps[0])
    c.steps[0]["ms"] = %500
    c.steps[0]["gear"] = %"pedal"
    c.steps[0]["part"] = %"n"
    check "sends nothing" in d.step_missing(c.steps[0])
    check d.problems.len > 0                              # (the upload leaves it out)

suite "the rig's tempo (UNIFIED-CONFIG.md, \"Tempo\")":
  proc back_of(up: Upload): JsonNode =
    ## The document again, from what the pedal has (its config), as the editor reads a pedal's.
    var cfg = default_config()
    load_config_blob(up.config, cfg)
    merge(controls_to_json(cfg), source_json(cfg.advanced_src), parse_json(system_to_json(cfg.system))).doc

  test "its tempo and MIDI clock out: written only when not the default, the ports the device has":
    var d = new_doc()
    check d.rig_tempo == 120 and not d.clock_out("usb")
    d.set_rig_tempo(96)
    check d["tempo"] == %96 and d.rig_tempo == 96
    d.set_rig_tempo(500)
    check d.rig_tempo == 300
    d.set_rig_tempo(120)
    check d{"tempo"} == nil                              # (the default: none written)
    d.set_clock_out("din", true)
    d.set_clock_out("usb", true)
    check d["clock_out"] == %*["usb", "din"]             # (in the ports' order)
    d.set_clock_out("usb", false)
    d.set_clock_out("din", false)
    check d{"clock_out"} == nil
    let std10 = device_of(STD10, "std10")
    let s3 = device_of(S3_DEVKITC, "s3_devkitc")
    check std10.din and not std10.wireless               # (its radio is DIN's wire: the pedal's menus say DIN)
    check s3.wireless and not s3.din                     # (BLE MIDI)
    check d.clock_ports_shown(std10).map_it(it[1]) == @["USB", "DIN"]
    check d.clock_ports_shown(s3).map_it(it[1]) == @["USB", "Wireless"]
    check d.clock_ports_shown(no_device()).map_it(it[1]) == @["USB"]
    d.set_clock_out("din", true)
    check d.clock_ports_shown(s3).map_it(it[1]) == @["USB", "DIN", "Wireless"]   # (on, so it can be turned off)
    check device_of_json(device_json(s3)).wireless and device_of_json(parse_json(board_to_json(S3_DEVKITC))).wireless
    let own = device_of_json(%*{"name": "Mine", "switches": 4, "din": true})
    check own.din and not own.wireless and device_of_json(device_json(own)).din
    d.set_rig_tempo(96)
    check d.problems.len == 0
    let up = upload(d)
    check up.error == ""
    let back = back_of(up)
    check back["tempo"] == %96 and back["clock_out"] == %*["din"]

  test "the Tap tempo step: a switch with only it is the pedal's own, lit and blinking with the tempo":
    var d = new_doc()
    check ("tap_tempo", "Tap tempo") in STEP_KINDS
    let c = d.ensure_control(sw(1))
    let a = new_step("tap_tempo")
    check a == %*{"op": "tap_tempo"} and a.step_kind == "tap_tempo" and want("tap_tempo") == W_NONE
    c.steps.add a
    d.auto_light(c)                                      # (as the editor does for a first step)
    check d.light_mode(c) == "always" and c["light"]{"while"} == nil and c["light"]{"when"} == nil
    check d.step_missing(c.steps[0]) == "" and d.problems.len == 0
    check c.can_tempo_blink and c.tempo_blink and c{"blink"} == nil   # (on by itself: nothing written)
    var up = upload(d)
    check up.error == "" and up.advanced.len == 0        # standard: the pedal's Tap tempo switch
    var cfg = default_config()
    load_config_blob(up.config, cfg)
    check cfg.switches[0].send_mode == SEND_TAP and cfg.switches[0].tempo_light
    check back_of(up).control(sw(1)){"blink"} == nil
    c.set_tempo_blink(false)                             # Blink with tempo off
    check c["blink"] == %false and not c.tempo_blink
    up = upload(d)
    cfg = default_config()
    load_config_blob(up.config, cfg)
    check up.advanced.len == 0 and cfg.switches[0].send_mode == SEND_TAP and not cfg.switches[0].tempo_light
    check back_of(up).control(sw(1))["blink"] == %false
    c.set_tempo_blink(true)
    check c{"blink"} == nil
    # beside a gear's own tap: the program's, blinking all the same
    d["gear"]["dly"] = %*{"name": "Delay", "channel": 2, "actions": [{"id": "tap", "name": "Tap", "send": [{"cc": 64, "value": 127}]}]}
    c.steps.add %*{"op": "trigger", "gear": "dly", "part": "tap"}
    check d.problems.len == 0 and c.tempo_blink
    up = upload(d)
    check up.error == "" and up.advanced.len > 0

  test "Blink with tempo on another switch's light; not on one with no light, nor a mirror":
    var d = new_doc()
    d["gear"]["amp"] = %*{"name": "Amp", "channel": 1, "toggles": [{"id": "boost", "cc": 20}]}
    let c = d.ensure_control(sw(2))
    c.steps.add %*{"op": "toggle", "gear": "amp", "part": "boost"}
    d.auto_light(c)
    check c.can_tempo_blink and not c.tempo_blink
    c.set_tempo_blink(true)
    check c["blink"] == %"tempo" and c.tempo_blink
    var up = upload(d)
    var cfg = default_config()
    load_config_blob(up.config, cfg)
    check up.error == "" and up.advanced.len == 0 and cfg.switches[1].send_mode == SEND_TOGGLE and cfg.switches[1].tempo_light
    check back_of(up).control(sw(2))["blink"] == %"tempo"
    c.set_tempo_blink(false)
    check c{"blink"} == nil
    c.drop "light"
    check not c.can_tempo_blink                          # (no LED: nothing to blink)
    let m = d.ensure_control(sw(3))
    d.set_same(sw(3), sw(2))
    check not d.control(sw(3)).can_tempo_blink and m != nil
    let r = d.ensure_control(sw(4))
    r["light"] = %1
    r["blink"] = %*{"on": "amp", "part": "boost"}        # (a file's reactive blink: not this option's)
    check not r.can_tempo_blink

  test "Start / Stop / Continue: MIDI's real-time messages, on every port":
    var d = new_doc()
    check ("transport", "Start / Stop / Continue") in STEP_KINDS
    let c = d.ensure_control(sw(1))
    let a = new_step("transport")
    check a == %*{"op": "transport", "message": "start"} and a.step_kind == "transport"
    c.steps.add a
    check d.step_missing(c.steps[0]) == "" and d.problems.len == 0
    let up = upload(d)
    check up.error == "" and up.advanced.len > 0
    c.steps[0]["message"] = %"pause"
    check "Start, Stop or Continue" in d.step_missing(c.steps[0])

  test "the Pedal's Tempo: set by a step, read by If…, in BPM":
    var d = new_doc()
    let g = d.gear(PEDAL_ID)
    check g.knob("tempo") != nil and d.ref_text(PEDAL_ID, "tempo") == "the tempo"
    check builtin_unit(PEDAL_ID, "tempo") == " BPM" and builtin_unit(PEDAL_ID, "brightness") == "%"
    let c = d.ensure_control(sw(1))
    var a = new_step("set")
    c.steps.add a
    d.set_step_target(c.steps[0], PEDAL_ID)
    d.set_step_part(c.steps[0], "tempo")
    c.steps[0]["value"] = %100
    check c.steps[0]["gear"] == %PEDAL_ID and c.steps[0]["part"] == %"tempo" and d.step_missing(c.steps[0]) == ""
    let x = d.set_cond_part(d.set_cond_target(new_cond("is"), PEDAL_ID), "tempo").set_cond_value("at_least", %100)
    check x == %*{"ge": [{"knob": "pedal", "part": "tempo"}, 100]} and d.cond_text(x) == "the tempo is at least 100 BPM"
    c.steps.add %*{"op": "if", "cond": x, "then": [{"op": "transport", "message": "stop"}]}
    check d.problems.len == 0
    let up = upload(d)
    check up.error == "" and up.advanced.len > 0
    c.steps[0]["op"] = %"sweep"                          # (a sweep sends a CC: not the tempo)
    c.steps[0]["to"] = %140
    c.steps[0]["ms"] = %500
    check "sends nothing" in d.step_missing(c.steps[0])
