## Connecting the editor to a pedal (web/editor/app/connect.nim): which rig is
## newer, the dialog, the rig's sync history in the document, and a pedal's
## config back as a document. Native:
##   nim c -r --hints:off tests/test_connect_editor.nim

import std/[json, os, unittest, strutils]
import ../web/editor/app/[model, check, connect]
from ../src/icaptain/rules/document import blob_parts, build_blob, SourceJson
from ../src/icaptain/models/config import default_config, Config
from ../src/icaptain/config_io import load_config_blob, config_blob, config_blob_valid, ConfigFormat
from ../src/icaptain/config_json import load_system, load_controls, load_palette, system_to_json,
  controls_to_json, palette_to_json
from ../src/icaptain/models/config import advanced_src, `advanced_src=`
from ../src/icaptain/rig import rig_fingerprint
from ../src/icaptain/models/config import SS_CHANGES

const Root = current_source_path.parent_dir.parent_dir

proc example(name: string): JsonNode = parse_file(Root / "dsl/examples" / name & ".json")

proc pedal(id, version, fp: string, edited = false): PedalRig =
  PedalRig(id: id, version: version, fingerprint: fp, edited: edited)

proc fp_of(d: JsonNode): string =
  let up = pedal_upload(d)
  doAssert up.error == "", up.error
  fp_hex(up.fingerprint)

proc labels(d: SyncDialog): seq[string] =
  for c in d.choices: result.add c.label

proc actions(d: SyncDialog): seq[SyncAction] =
  for c in d.choices: result.add c.action

suite "which rig is newer":
  const A = "aaaaaaaa"
  const B = "bbbbbbbb"
  const C = "cccccccc"
  test "the same fingerprint: the same, whatever the history":
    check sync_case("r1", A, [], pedal("r1", A, A)) == SC_SAME
    check sync_case("r1", A, [], pedal("r1", B, A, edited = true)) == SC_SAME   # edited back to it
  test "the pedal unchanged at a version this editor synced: the editor's is newer":
    check sync_case("r1", B, [A], pedal("r1", A, A)) == SC_EDITOR_NEWER
    check sync_case("r1", C, [A, B], pedal("r1", A, A)) == SC_EDITOR_NEWER
  test "the pedal edited, the editor still at its version: the pedal's is newer":
    check sync_case("r1", A, [A], pedal("r1", A, B, edited = true)) == SC_PEDAL_NEWER
    check sync_case("r1", A, [], pedal("r1", A, B, edited = true)) == SC_PEDAL_NEWER
  test "both moved on: both changed":
    check sync_case("r1", C, [A], pedal("r1", A, B, edited = true)) == SC_BOTH_CHANGED
  test "a version this editor never synced (another editor's): both changed":
    check sync_case("r1", B, [C], pedal("r1", A, A)) == SC_BOTH_CHANGED
    check sync_case("r1", B, [], pedal("r1", A, A)) == SC_BOTH_CHANGED
  test "different ids, or none: different rigs":
    check sync_case("r1", A, [A], pedal("r2", A, A)) == SC_DIFFERENT
    check sync_case("", A, [], pedal("r2", A, A)) == SC_DIFFERENT
    check sync_case("r1", A, [], pedal("", "00000000", B, edited = true)) == SC_DIFFERENT
  test "as it came (no id, never synced or edited): a new pedal":
    check sync_case("r1", A, [], pedal("", "00000000", B)) == SC_FACTORY
    check sync_case("", A, [], pedal("", "", B)) == SC_FACTORY
    check sync_case("r1", A, [], pedal("", "00000000", B, edited = true)) == SC_DIFFERENT   # made on the pedal
    check sync_case("r1", A, [], pedal("", C, C)) == SC_DIFFERENT     # uploaded without an id (rulesc)
  test "from a document":
    let d = example("snapshot-groups")
    d.set_rig_id "rig1"
    let fp = fp_of(d)
    check d.sync_case(fp, pedal("rig1", fp, fp)) == SC_SAME
    d.record_sync fp
    d["name"] = %"Renamed"                       # the name is the rig's: a new version
    let fp2 = fp_of(d)
    check fp2 != fp
    check d.sync_case(fp2, pedal("rig1", fp, fp)) == SC_EDITOR_NEWER

suite "fingerprints: the editor's way and the pedal's":
  test "every example: the upload's fingerprint is the one a pedal computes taking it":
    var own = default_config()                   # a pedal with settings of its own
    own.system.brightness = 30
    own.system.radio_on = true
    own.system.radio_id = 7
    own.system.thru_din = true
    if own.expression.len > 0:
      own.expression[0].cal_min = 12
      own.expression[0].cal_max = 101
    var n = 0
    for f in walk_files(Root / "dsl/examples/*.json"):
      let up = pedal_upload(parse_file(f))
      if up.error != "": continue
      check pedal_fingerprint(up.config) == fp_hex(up.fingerprint)
      check pedal_fingerprint(up.config, own) == fp_hex(up.fingerprint)
      inc n
    check n > 3
  test "a pedal that held another rig computes the same":
    var held = default_config()
    load_config_blob(pedal_upload(example("snapshot-groups")).config, held)
    for f in walk_files(Root / "dsl/examples/*.json"):
      let up = pedal_upload(parse_file(f))
      if up.error == "": check pedal_fingerprint(up.config, held) == fp_hex(up.fingerprint)
  test "the rig's id isn't in the fingerprint; the name is":
    let d = example("snapshot-groups")
    let fp = fp_of(d)
    d.set_rig_id "some-id"
    check fp_of(d) == fp

suite "the history":
  test "newest last, no repeats":
    let d = %*{"icapn": 1}
    d.record_sync "11111111"
    d.record_sync "22222222"
    d.record_sync "11111111"
    check d.synced == @["22222222", "11111111"]
  test "capped":
    let d = %*{"icapn": 1, "editor": {"id": "r"}}
    for i in 1 .. SyncedCap + 5: d.record_sync to_hex(i, 8).to_lower_ascii
    check d.synced.len == SyncedCap
    check d.synced[^1] == to_hex(SyncedCap + 5, 8).to_lower_ascii
    check d.synced[0] == to_hex(6, 8).to_lower_ascii
    check d.rig_id == "r"
  test "it stays out of the pedal: the same program, config and fingerprint":
    let d = example("snapshot-groups")
    d.set_rig_id "r"
    let before = pedal_upload(d)
    for i in 1 .. 3: d.record_sync to_hex(i, 8)
    let after = pedal_upload(d)
    check after.program == before.program
    check after.config == before.config
    check after.fingerprint == before.fingerprint
    check playable(d){"editor"} == %*{"id": "r"}
    check "synced" notin blob_parts(after.config)[0]

suite "the dialog":
  test "one side newer: keep the newer, keep the older, keep both":
    let e = sync_dialog(SC_EDITOR_NEWER, "Live", "Live", "Live 2")
    check e.labels == @["Keep the newer", "Keep the older", "Keep both"]
    check e.actions == @[SA_UPLOAD, SA_TAKE, SA_TAKE_KEEP]
    check not e.loud
    let p = sync_dialog(SC_PEDAL_NEWER, "Live", "Live", "Live 2")
    check p.labels == @["Keep the newer", "Keep the older", "Keep both"]
    check p.actions == @[SA_TAKE, SA_UPLOAD, SA_TAKE_KEEP]
  test "both changed, loudly: keep the pedal's, keep this one, keep both":
    let b = sync_dialog(SC_BOTH_CHANGED, "Live", "Live", "Live 2")
    check b.loud
    check b.labels == @["Keep the pedal's", "Keep this one", "Keep both"]
    check b.actions == @[SA_TAKE, SA_UPLOAD, SA_TAKE_KEEP]
  test "a rig this editor doesn't have: send and keep it here, open it, or replace it":
    let d = sync_dialog(SC_DIFFERENT, "Live", "Church", "Church")
    check d.actions == @[SA_SAVE_UPLOAD, SA_OPEN, SA_UPLOAD]
    check d.labels == @["Send “Live”, keep “Church”", "Open “Church”", "Send “Live”, replace “Church”"]
    check "“Church”" in d.text and "“Live”" in d.text
    check " as " notin d.choices[0].detail                 # its own name: free here
    let n = sync_dialog(SC_DIFFERENT, "Live", "Church", "Church 2")
    check "as “Church 2”" in n.choices[0].detail and "as “Church 2”" in n.choices[1].detail
    check "Live 2" notin $n                                 # this editor's is never renamed
  test "no dialog for the same or a new pedal":
    check sync_dialog(SC_SAME, "a", "a", "a").actions == @[SA_NONE]
    check sync_dialog(SC_FACTORY, "a", "a", "a").actions == @[SA_UPLOAD]
  test "keep both, the same rig: this editor's is the copy":
    for k in [SC_EDITOR_NEWER, SC_PEDAL_NEWER, SC_BOTH_CHANGED]:
      let d = sync_dialog(k, "Live", "Church", "Live 2")
      check d.choices[2].action == SA_TAKE_KEEP
      check "“Live 2”" in d.choices[2].detail
  test "named from the documents: a free name":
    let e = %*{"icapn": 1, "name": "Live", "editor": {"id": "r"}}
    let p = %*{"icapn": 1, "name": "Live", "editor": {"id": "r"}}
    let d = sync_dialog(SC_PEDAL_NEWER, e, p, ["Live", "Live 2"])
    check "“Live 3”" in d.choices[2].detail
    let o = %*{"icapn": 1, "name": "Band rig", "editor": {"id": "b"}}
    check "as “Band rig 2”" in sync_dialog(SC_DIFFERENT, e, o, ["Live", "Band rig"]).choices[0].detail
    check " as " notin sync_dialog(SC_DIFFERENT, e, o, ["Live"]).choices[0].detail
  test "plans":
    check plan(SA_TAKE_KEEP) == SyncPlan(keep_editor: true, take: true)    # keep both: the pedal untouched
    check plan(SA_TAKE) == SyncPlan(take: true, upload: true)
    check plan(SA_OPEN) == SyncPlan(open: true, upload: true)
    check plan(SA_SAVE_UPLOAD) == SyncPlan(save: true, upload: true)
    check plan(SA_NONE) == SyncPlan()

suite "the pedal's rig, kept here":
  let stored = %*{"icapn": 1, "name": "Band rig", "editor": {"id": "b", "synced": ["0000aaaa", "0000bbbb"]}}
  test "one of these rigs, as they last matched: nothing's lost":
    check pedal_rig_kept(PedalRig(id: "b", version: "0000bbbb", fingerprint: "0000bbbb"), stored)
    check pedal_rig_kept(PedalRig(id: "b", version: "0000aaaa", fingerprint: "0000aaaa"), stored)
  test "changed on the pedal, another version, another rig, or none here: ask":
    check not pedal_rig_kept(PedalRig(id: "b", version: "0000bbbb", fingerprint: "0000bbbb", edited: true), stored)
    check not pedal_rig_kept(PedalRig(id: "b", version: "0000bbbb", fingerprint: "0000cccc"), stored)
    check not pedal_rig_kept(PedalRig(id: "b", version: "0000cccc", fingerprint: "0000cccc"), stored)
    check not pedal_rig_kept(PedalRig(id: "x", version: "0000bbbb", fingerprint: "0000bbbb"), stored)
    check not pedal_rig_kept(PedalRig(id: "b", version: "0000bbbb", fingerprint: "0000bbbb"), nil)
    check not pedal_rig_kept(PedalRig(id: "", version: "", fingerprint: "0000bbbb"), stored)

suite "rename and take":
  test "a kept rig: a free name, a new id, no history":
    let d = example("snapshot-groups")
    d.set_rig_id "r"
    d.record_sync "12345678"
    let k = kept_rig(d, [d.rig_name, d.rig_name & " 2"], "new")
    check k.rig_name == d.rig_name & " 3"
    check k.rig_id == "new"
    check k.synced.len == 0
    check d.rig_id == "r" and d.synced.len == 1      # the original is untouched
    check kept_rig(d, [], "new", keep_id = true).rig_id == "r"
    check kept_rig(%*{"icapn": 1}, [], "new", keep_id = true).rig_id == "new"
  test "taking the pedal's: its id, the editor's history for it, and this sync":
    let e = %*{"icapn": 1, "name": "Live", "editor": {"id": "r", "synced": ["aaaaaaaa"]}}
    let p = %*{"icapn": 1, "name": "Live", "editor": {"id": "r"}}
    let t = taken_rig(p, e, "bbbbbbbb", "unused")
    check t.rig_id == "r"
    check t.synced == @["aaaaaaaa", "bbbbbbbb"]
    let other = taken_rig(%*{"icapn": 1, "name": "Pedal-made"}, e, "cccccccc", "fresh")
    check other.rig_id == "fresh"
    check other.synced == @["cccccccc"]

suite "a pedal's config as a document":
  test "every example comes back as the same rig, and settles after one trip":
    # The first trip can change the fingerprint (merge spells out the pedal's
    # standard switches as gear, in the advanced source): a take sends the rig
    # straight back (`plan`), and from then on the two agree.
    var n = 0
    for f in walk_files(Root / "dsl/examples/*.json"):
      let d = parse_file(f)
      d.set_rig_id "r-" & f.split_file.name
      let up = pedal_upload(d)
      if up.error != "": continue
      let back = doc_from_pedal(up.config)
      check back.error == ""
      if back.error != "": continue
      check back.doc.rig_id == d.rig_id
      check back.doc.rig_name == d.rig_name
      let again = pedal_upload(back.doc)
      check again.error == ""
      check again.advanced == up.advanced
      let twice = pedal_upload(doc_from_pedal(again.config).doc)
      check twice.fingerprint == again.fingerprint
      check twice.config == again.config
      inc n
    check n > 3
  test "a pedal set up in its menus (no advanced source) comes back exactly":
    # Its standard switches come back as gear, which `split` leaves out again
    # (the records say it all): taking it needn't send it back.
    var c = default_config()
    let blob = pedal_upload(new_doc("Plain")).config
    load_config_blob(blob, c)
    let parts = blob_parts(blob)
    check parts.len == 3                                # no source
    let back = doc_from_pedal(blob)
    check back.error == ""
    check back.doc{"gear"}.len > 0                      # spelled out as gear
    let again = pedal_upload(back.doc)
    check again.error == ""
    check blob_parts(again.config).len == 3
    check again.fingerprint == pedal_upload(new_doc("Plain")).fingerprint
    check fp_hex(again.fingerprint) == pedal_fingerprint(blob)
  test "a rig with more than the records say keeps its source":
    let d = new_doc("Named")
    let back = doc_from_pedal(pedal_upload(d).config).doc
    for id in back["gear"].keys: back["gear"][id]["name"] = %"Renamed"
    check blob_parts(pedal_upload(back).config).len == 4
  test "not a config":
    check doc_from_pedal("").error != ""
    check doc_from_pedal("zz").error != ""
  test "a pedal's rig saved in an older format is refused, saying so":
    let parts = blob_parts(pedal_upload(new_doc("Plain")).config)
    let old = %*{"icapn": 1, "name": "Old", "gear": {"drive": {"name": "Drive", "channel": 1, "on_off": {"cc": 20}}},
                 "controls": [{"kind": "switch", "index": 1, "on": {"press": [{"op": "toggle", "gear": "drive"}]}}]}
    let r = doc_from_pedal(build_blob(parts[0], parts[1], parts[2], SourceJson & $old))
    check r.doc == nil
    check OldFormat in r.error

suite "the config's binary form (config_io)":
  test "every example: JSON to binary and back to the same JSON, and the same binary again":
    var n = 0
    for f in walk_files(Root / "dsl/examples/*.json"):
      let up = pedal_upload(parse_file(f))
      check up.error == ""
      check config_blob_valid(up.config)
      check up.config[0 .. 2] == "ICB" and uint8(ord(up.config[3])) == ConfigFormat
      let parts = blob_parts(up.config)            # binary -> JSON
      var c = default_config()                     # JSON -> a config, as the editor reads it
      c.system = load_system(parts[0])
      load_controls(parts[1], c)
      c.palette = load_palette(parts[2])
      if parts.len > 3: c.advanced_src = parts[3]
      check config_blob(c) == up.config            # -> the same binary
      check system_to_json(c.system) == parts[0] and controls_to_json(c) == parts[1] and
            palette_to_json(c.palette) == parts[2]  # -> the same JSON
      check blob_parts(build_blob(parts[0], parts[1], parts[2], if parts.len > 3: parts[3] else: "")) == parts
      inc n
    check n >= 4
  test "broken or foreign: refused whole, nothing read":
    let blob = pedal_upload(example("band-rig")).config
    var c = default_config()
    let before = c
    for k in [0, 3, 5, 12, blob.len div 2, blob.len - 1]:
      var bad = blob
      bad[k] = char(ord(bad[k]) xor 0x10)
      check not config_blob_valid(bad)
      check not load_config_blob(bad, c)
      check c == before
    check not config_blob_valid(blob[0 ..< blob.len - 1])
    check not config_blob_valid(blob & "\0")
  test "an edit in the pedal's menus comes back to the editor and goes out the same":
    # The pedal: the rig it took, a switch changed in its menus, and what it
    # sends when the editor reads it (READ: config_blob).
    let up = pedal_upload(example("snapshot-groups"))
    var pedal = default_config()
    check load_config_blob(up.config, pedal)
    var k = -1
    for i, s in pedal.switches:
      if not s.advanced and k < 0: k = i
    check k >= 0
    pedal.switches[k].label = "EDIT"
    pedal.switches[k].cc = 99
    pedal.system.rig_edited = true
    let read = config_blob(pedal)
    # The editor: the pedal's rig as a document, then that document uploaded.
    let back = doc_from_pedal(read)
    check back.error == ""
    let again = pedal_upload(back.doc)
    check again.error == ""
    var c = default_config()
    check load_config_blob(again.config, c)
    check c.switches[k].label == "EDIT" and c.switches[k].cc == 99
    # (Taking it spells its standard switches out as gear, so the first trip
    # can add to the source; from then on it's the same rig both ways.)
    let twice = pedal_upload(doc_from_pedal(again.config).doc)
    check twice.config == again.config and twice.fingerprint == again.fingerprint
    var p2 = default_config()
    check load_config_blob(again.config, p2)
    check rig_fingerprint(p2) == again.fingerprint and fp_hex(again.fingerprint) == pedal_fingerprint(again.config)

suite "the pedal's own settings":
  proc keys(rows: seq[PedalSettingRow]): seq[string] =
    for r in rows: result.add r.key
  test "only what the pedal has":
    let full = parse_json("""{"display": {"present": true}, "leds": {"pin": 2}, "battery_adc": 26,
                               "din": true, "radio": true}""")
    check keys(pedal_setting_rows(full)) == @["brightness", "show_battery", "battery_charging",
                                              "thru_usb", "thru_din", "radio_on", "radio_id",
                                              "usb_role"]
    let bare = parse_json("""{"display": {"present": false}, "leds": {"pin": 2}, "battery_adc": -2,
                               "din": false, "radio": false}""")
    check keys(pedal_setting_rows(bare)) == @["brightness", "thru_usb", "usb_role"]
    check keys(pedal_setting_rows(parse_json("""{"battery_adc": -1}"""))) == @["thru_usb", "usb_role"]   # not yet probed: unwired
  test "what USB connects to: a choice, by number, with when it takes effect":
    let r = pedal_setting_rows(parse_json("{}"))[^1]
    check r.key == "usb_role" and r.choices == @["Computer", "Gear"] and not r.check
    check "power-on" in r.note and "switch 1" in r.note

suite "kept in step: both sides changed it":
  test "a rig read back is the same rig in another form: its key and what it holds":
    let d = parse_file(Root / "dsl/examples/band-rig.json")
    d.set_rig_id "r-band"
    let up = pedal_upload(d)
    let back = doc_from_pedal(up.config).doc
    check rig_key(back) != rig_key(d)                 # (merge spells out the records)
    check pedal_upload(back).fingerprint != up.fingerprint   # so the editor sends what it holds, not this
    let e = d.copy
    e.record_sync "aaaaaaaa"
    check rig_key(e) == rig_key(d)                    # its history isn't the rig
  test "merged setting by setting; one both changed is the pedal's":
    let d = parse_file(Root / "dsl/examples/band-rig.json")
    d.set_rig_id "r-band"
    let base = pedal_upload(d).config
    let mine_doc = d.copy
    if mine_doc{"display"} == nil: mine_doc["display"] = new_j_object()
    mine_doc["display"]["switches"] = %false
    mine_doc["display"]["unlit"] = %30
    let mine = pedal_upload(mine_doc).config
    var t = default_config()
    check load_config_blob(base, t)
    t.system.unlit_level = 60                          # the pedal changed the same setting
    t.system.status = SS_CHANGES                       # and another
    t.system.brightness = 25                           # (and its own)
    t.system.rig_id = "r-band"
    let theirs = config_blob(t)
    var m = default_config()
    check load_config_blob(merge_configs(base, mine, theirs), m)
    check m.system.switches == false                   # this editor's
    check m.system.status == SS_CHANGES                # the pedal's
    check m.system.unlit_level == 60                   # both: the pedal's
    check m.system.brightness == 25                    # its own: the pedal's
    check m.system.rig_id == "r-band"
    check m.advanced_src == source_of(mine)            # (the source is the editor's to change)
  test "a rig taken from a pedal knows what the pedal holds for it, till it's changed here":
    let d = parse_file(Root / "dsl/examples/band-rig.json")
    d.set_rig_id "r-band"
    let blob = pedal_upload(d).config
    let t = taken_rig(doc_from_pedal(blob).doc, d, "11111111", "r-band")
    check t.held_fp == ""
    t.note_held "22222222"
    check t.held_fp == "22222222"
    t.record_sync "33333333"                           # (its history isn't the rig)
    check t.held_fp == "22222222"
    t["name"] = %"Renamed"
    check t.held_fp == ""                              # changed here: it splits again
  test "said in step: the same rig, no longer edited":
    var c = default_config()
    c.system.rig_edited = true
    let blob = config_blob(c)
    var back = default_config()
    check load_config_blob(in_step(blob), back)
    check not back.system.rig_edited
    check rig_fingerprint(back) == rig_fingerprint(c)

suite "a click on the drawing's switches (one mode)":
  test "the setting: Both with a mouse, Play on a touch screen, as stored once chosen":
    check click_use_of("", false) == ClickBoth and click_use_of("", true) == ClickPlay
    check click_use_of("edit", true) == ClickEdit and click_use_of("play", false) == ClickPlay
    check click_use_of("nonsense", false) == ClickBoth

  test "a plain click: Play presses, Both presses and selects, Edit selects":
    for mac in [true, false]:
      check click_does(ClickPlay, false, false, false, mac) == (true, false)
      check click_does(ClickBoth, false, false, false, mac) == (true, true)
      check click_does(ClickEdit, false, false, false, mac) == (false, true)

  test "⌘-click (Ctrl off a Mac) selects only, ⌥-click presses only, in every setting":
    for use in ClickUse:
      check click_does(use, true, false, false, true) == (false, true)     # ⌘ on a Mac: Play too
      check click_does(use, false, true, false, false) == (false, true)    # Ctrl elsewhere
      check click_does(use, false, false, true, true) == (true, false)     # ⌥
      check click_does(use, false, false, true, false) == (true, false)    # Alt
      check click_does(use, false, true, false, true) == (false, false)    # Ctrl on a Mac: a right-click
      check click_does(use, true, false, false, false) == click_does(use, false, false, false, false)   # (⊞ off a Mac: nothing)

  test "a press on the pedal itself selects its switch only when clicks select":
    check not press_selects(ClickPlay) and press_selects(ClickBoth) and press_selects(ClickEdit)
