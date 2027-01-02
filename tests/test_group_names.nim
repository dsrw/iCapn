## The exclusive groups' names on the pedal (UNIFIED-CONFIG.md, "Exclusive groups"):
## the config's (binary and JSON), `split` sending each numbered group's, the menus
## renaming one (Setup > Rig > Groups) and the switch's Group row, and `merge` putting a
## name edited there back into the document. Included by test_all.nim (after test_pages,
## whose helpers it uses).

const NAMED_GROUPS_RIG = """{"icapn": 1, "name": "Grouped",
  "gear": {"amp": {"name": "Amp", "channel": 1,
                   "toggles": [{"id": "clean", "cc": 20}, {"id": "crunch", "cc": 21}, {"id": "lead", "cc": 22}]},
           "fx": {"name": "FX", "channel": 2, "toggles": [{"id": "a", "cc": 30}, {"id": "b", "cc": 31}]}},
  "groups": {"verse": {"name": "Verse", "exclusive": 3, "sets": {"amp": {"clean": false, "crunch": false, "lead": false}}},
             "group_1": {"name": "Group 1", "exclusive": 1, "sets": {"fx": {"a": false, "b": false}}}},
  "controls": [
    {"kind": "switch", "index": 1, "label": "CLN", "on": {"press": [{"op": "toggle", "gear": "amp", "part": "clean"}]},
     "light": {"when": {"on": "amp", "part": "clean"}, "color": 1}},
    {"kind": "switch", "index": 2, "label": "CRN", "on": {"press": [{"op": "toggle", "gear": "amp", "part": "crunch"}]},
     "light": {"when": {"on": "amp", "part": "crunch"}, "color": 2}},
    {"kind": "switch", "index": 3, "label": "LEAD", "on": {"press": [{"op": "toggle", "gear": "amp", "part": "lead"}]},
     "light": {"when": {"on": "amp", "part": "lead"}, "color": 3}},
    {"kind": "switch", "index": 4, "label": "A", "on": {"press": [{"op": "toggle", "gear": "fx", "part": "a"}]},
     "light": {"when": {"on": "fx", "part": "a"}, "color": 4}},
    {"kind": "switch", "index": 5, "label": "B", "on": {"press": [{"op": "toggle", "gear": "fx", "part": "b"}]},
     "light": {"when": {"on": "fx", "part": "b"}, "color": 5}}]}"""

proc named_groups_config(text = NAMED_GROUPS_RIG): Config =
  let up = upload(std_json.parse_json(text))
  check up.error == ""
  result = default_config()
  check load_config_blob(up.config, result)

proc read_back(cfg: Config): JsonNode =
  ## The pedal's config read into a document, as the editor reads a connected pedal's.
  let src = if cfg.advanced_src.len > 0: document.source_json(cfg.advanced_src) else: nil
  document.merge(controls_to_json(cfg), src, std_json.parse_json(system_to_json(cfg.system))).doc

proc group_named(doc: std_json.JsonNode, id: string): string =
  std_json.get_str(doc["groups"][id]["name"])

proc done_typing(ui: var Ui, cfg: var Config, text: string) =
  check ui.screen == SC_KEYBOARD
  ui.kbd.buffer = text
  ui.kbd.sel = ui.kbd_keys.find("DONE"); ui.click(cfg)

suite "group names on the pedal":
  test "split sends each numbered group's name (Group n as none); the config keeps them, both forms":
    let cfg = named_groups_config()
    check cfg.switches[0].group == 3 and cfg.switches[3].group == 1
    check cfg.system.group_names == @["", "", "Verse"]          # (Group 1 is called so anyway)
    check cfg.group_name(3) == "Verse" and cfg.group_name(1) == "Group 1" and cfg.group_name(2) == "Group 2"
    var again = default_config()
    check load_config_blob(config_blob(cfg), again) and again.system.group_names == cfg.system.group_names
    check load_system(system_to_json(cfg.system)).group_names == cfg.system.group_names
    var c = cfg
    c.set_group_name(3, "Group 3")                                # its default: none
    check c.system.group_names.len == 0
    c.set_group_name(8, "Chorus")
    check c.system.group_names == @["", "", "", "", "", "", "", "Chorus"]

  test "Rig > Groups lists the groups a switch is in; one renamed there, its switch's Group row, back in the editor":
    var cfg = named_groups_config()
    var ui = Ui.init()
    ui.stack = @[NavEntry(screen: SC_MAIN), NavEntry(screen: SC_SETUP), NavEntry(screen: SC_RIG)]
    check ui.item_row(cfg, AC_NAV_GROUPS) == ui.item_row(cfg, AC_NAV_PAGES) + 1
    ui.pick(cfg, AC_NAV_GROUPS)
    check ui.screen == SC_GROUPS and screen_title(ui, cfg) == "Groups"
    check ui.page_labels(cfg) == @["Group 1", "Verse"]
    ui.sel = 1; ui.click(cfg)                                     # Verse...
    check ui.screen == SC_GROUP and ui.group_pick == 3 and screen_title(ui, cfg) == "Verse"
    let its = ui.items(cfg)
    check its[0].label == "Name" and its[0].value == "Verse" and its[1].label == "Footswitches" and its[1].value == "FS1, FS2, FS3"
    ui.pick(cfg, AC_GROUP_NAME)                                   # ...renamed Chorus
    check ui.kbd.buffer == "Verse" and screen_title(ui, cfg) == "Group name"
    ui.done_typing(cfg, "Chorus")
    check cfg.group_name(3) == "Chorus" and ui.screen == SC_GROUP and screen_title(ui, cfg) == "Chorus"
    ui.open_switch_editor(1)
    check ui.items(cfg)[ui.item_row(cfg, AC_SW_GROUP)].value == "Chorus"
    var back = cfg.read_back
    check back.group_named("verse") == "Chorus" and back.group_named("group_1") == "Group 1"
    # Sent again as the editor has it now: the same name, and the same config.
    var round = named_groups_config($back)
    check round.system.group_names == @["", "", "Chorus"] and round.switches[0].group == 3
    # A name cleared on the pedal: Group n again, there and in the editor.
    cfg.set_group_name(3, "")
    check cfg.group_name(3) == "Group 3"
    back = cfg.read_back
    check back.group_named("verse") == "Group 3"
    # Group 1 named on the pedal.
    ui.stack = @[NavEntry(screen: SC_MAIN), NavEntry(screen: SC_SETUP), NavEntry(screen: SC_RIG)]
    ui.pick(cfg, AC_NAV_GROUPS)
    ui.sel = 0; ui.click(cfg)
    check ui.group_pick == 1
    ui.pick(cfg, AC_GROUP_NAME)
    ui.done_typing(cfg, "Mods")
    check cfg.read_back.group_named("group_1") == "Mods"

  test "a group the pedal's menus make (a switch's Group) named there: the editor's group has the name":
    var cfg = factory_rig()
    var ui = Ui.init()
    ui.stack = @[NavEntry(screen: SC_MAIN), NavEntry(screen: SC_SETUP), NavEntry(screen: SC_RIG)]
    ui.pick(cfg, AC_NAV_GROUPS)
    check ui.page_labels(cfg) == @["No groups yet.", "Give a switch a Group", "to add one."]
    for i in 0 .. 1:
      cfg.switches[i].send_mode = SEND_TOGGLE
      cfg.switches[i].group = 5
    check cfg.groups_in_use == @[5] and cfg.group_members(5) == @[0, 1]
    ui.pop(); ui.pick(cfg, AC_NAV_GROUPS)
    check ui.page_labels(cfg) == @["Group 5"]
    ui.sel = 0; ui.click(cfg)
    ui.pick(cfg, AC_GROUP_NAME)
    ui.done_typing(cfg, "Loops")
    let back = cfg.read_back
    var named = ""
    for id, g in std_json.pairs(back["groups"]):
      if $std_json.`{}`(g, "exclusive") == "5": named = std_json.get_str(g["name"])
    check named == "Loops"
    check splits_back(cfg)
    let sys = document.system_for(std_json.parse_json(system_to_json(default_system())), back,
                                  document.split(back, std_json.parse_json(controls_to_json(cfg))))
    check $sys["group_names"] == """["","","","","Loops"]"""
