## Pages on the pedal (UNIFIED-CONFIG.md, "Pages"): the config's pages and the
## records a switch has on each, the page switches, the engine's page and each
## page's states, the menus, the binary form, `split` and `merge`, and a
## program following the config's page. Included by test_all.nim (after
## test_connect, test_sysex and test_rig_store, whose helpers it uses).

const PAGED_RIG = """{"icapn": 1, "name": "Paged",
  "gear": {"drv": {"name": "Drive", "channel": 1, "toggles": [{"id": "on", "cc": 20}]},
           "dly": {"name": "Delay", "channel": 1, "follows": true, "toggles": [{"id": "on", "cc": 21}]},
           "rev": {"name": "Reverb", "channel": 2, "toggles": [{"id": "on", "cc": 22}]}},
  "pages": [{"id": "main", "name": "Main"}, {"id": "fx", "name": "Effects"}, {"id": "keys", "name": "Keys"}],
  "controls": [
    {"kind": "switch", "index": 1, "page": "main", "label": "DRV",
     "on": {"press": [{"op": "toggle", "gear": "drv", "part": "on"}]},
     "light": {"when": {"on": "drv", "part": "on"}, "color": 2}},
    {"kind": "switch", "index": 1, "page": "fx", "label": "DLY",
     "on": {"press": [{"op": "toggle", "gear": "dly", "part": "on"}]},
     "light": {"when": {"on": "dly", "part": "on"}, "color": 3}},
    {"kind": "switch", "index": 2, "label": "REV",
     "on": {"press": [{"op": "toggle", "gear": "rev", "part": "on"}]},
     "light": {"when": {"on": "rev", "part": "on"}, "color": 4}},
    {"kind": "switch", "index": 9, "label": "FX",
     "on": {"press": [{"op": "pick", "gear": "pedal", "part": "page", "option": "fx"}]},
     "light": {"when": {"eq": [{"option": "pedal", "part": "page"}, "fx"]}, "color": 5, "unlit": "off"}},
    {"kind": "switch", "index": 10, "label": "PAGE",
     "on": {"press": [{"op": "next", "gear": "pedal", "part": "page"}]}, "light": 8}]}"""

proc page_labels(ui: Ui, cfg: Config): seq[string] =
  for it in ui.items(cfg): result.add it.label

proc paged_split(text = PAGED_RIG): Split =
  document.split(std_json.parse_json(text), std_json.parse_json(controls_to_json(default_config())))

proc paged_config(text = PAGED_RIG): Config =
  let (_, blob) = default_upload(std_json.parse_json(text))
  result = default_config()
  check load_config_blob(blob, result)

proc merged(cfg: Config): JsonNode =
  document.merge(controls_to_json(cfg), nil, std_json.parse_json(system_to_json(cfg.system))).doc

proc splits_back(cfg: Config): bool =
  ## The pedal's config, read into a document and sent back: the same controls,
  ## nothing advanced, no program.
  var cfg = cfg
  cfg.learn = ""                        # (the source's gear's: a rig read back has its records' own)
  let ctl = controls_to_json(cfg)
  let doc = cfg.merged
  let sp = document.split(doc, std_json.parse_json(ctl))
  var back = cfg
  load_controls(sp.controls, back)
  result = controls_to_json(back) == ctl and sp.advanced.len == 0 and sp.program.len == 0
  if not result: echo "  ", ctl, "\n  ", controls_to_json(back), "\n  ", sp.advanced, "\n  ", doc

suite "pages on the pedal: the config":
  test "an all-standard paged rig is the pedal's own: nothing advanced; as the editor has it, no program":
    let sp = paged_split()
    check sp.advanced.len == 0
    let c = paged_config()
    let again = document.split(c.merged, std_json.parse_json(controls_to_json(c)))
    check again.program.len == 0 and again.source == "" and again.advanced.len == 0
    check c.pages.len == 3 and c.page_name(1) == "Effects" and c.pages[2].id == "keys"
    check c.switches[0].paged and c.switches[0].cc == 20 and c.switches[0].label == "DRV"
    check c.on_page(1, 0).cc == 21 and c.on_page(1, 0).feedback_mode == FB_MIDI
    check c.on_page(2, 0).send_mode == SEND_DISABLED           # no control on that page: inert
    check not c.switches[1].paged and c.on_page(2, 1).cc == 22  # the same on every page
    check c.switches[8].send_mode == SEND_GO_PAGE and c.switches[8].to_page == 1 and
          c.switches[8].color == 5 and c.switches[8].unlit_level == 0
    check c.switches[9].send_mode == SEND_NEXT_PAGE and c.switches[9].color == 8

  test "merge brings the pages back, and they split the same again":
    let c = paged_config()
    let d = c.merged
    check std_json.len(d["pages"]) == 3 and std_json.get_str(d["pages"][1]["name"]) == "Effects"
    var on_pages: seq[string]
    for ct in std_json.items(d["controls"]):
      if std_json.get_int(std_json.`{}`(ct, "index")) == 1 and std_json.get_str(ct["kind"]) == "switch": on_pages.add std_json.get_str(std_json.`{}`(ct, "page"))
    check on_pages == @["main", "fx"]                          # none on keys: it does nothing there
    check splits_back(c)

  test "the binary form keeps them, compactly":
    let c = paged_config()
    var back = default_config()
    check load_config_blob(config_blob(c), back)
    check controls_to_json(back) == controls_to_json(c) and same_rig(back, c)
    check rig_fingerprint(back) == rig_fingerprint(c)
    var flat = c
    flat.pages = @[]
    check config_blob(c).len - config_blob(flat).len < 200    # three pages, one paged switch

  test "more pages than the pedal holds are refused":
    var d = std_json.parse_json(PAGED_RIG)
    for k in 0 ..< MAX_PAGES:
      std_json.add(d["pages"], std_json.`%*`({"id": "x" & $k, "name": "X"}))
    expect DocumentError: discard document.split(d, std_json.parse_json(controls_to_json(default_config())))

suite "pages on the pedal: the engine":
  test "page switches, each page's own states, a release where its press went":
    var e = Engine.init(paged_config(), STD10)
    e.switch_edge(0, true); e.switch_edge(0, false)            # Drive on (main)
    check e.pending[^1].msg == cc(1, 20, 127) and e.sw[0].is_on
    e.pending.set_len 0
    e.switch_edge(9, true); e.switch_edge(9, false)            # Next page: Effects
    check e.page == 1 and e.pending.len == 0 and not e.sw[0].is_on
    e.switch_edge(0, true); e.switch_edge(0, false)            # Delay on (fx)
    check e.pending[^1].msg == cc(1, 21, 127)
    e.switch_edge(9, true); e.switch_edge(9, false)
    e.switch_edge(9, true); e.switch_edge(9, false)            # round to Main
    check e.page == 0 and e.sw[0].is_on                        # Drive's still on
    check e.shade_of(8).level == 0                             # FX dark off its page...
    e.switch_edge(8, true); e.switch_edge(8, false)
    check e.page == 1 and e.shade_of(8) == shade(5)            # ...lit on it
    check e.step_page(1, wrap = false) and e.page == 2
    check not e.step_page(1, wrap = false) and e.page == 2     # the encoder stops at the ends
    e.pending.set_len 0
    e.switch_edge(0, true); e.switch_edge(0, false)            # nothing on Keys
    check e.pending.len == 0

  test "the gear's feedback reaches a page that isn't showing":
    var e = Engine.init(paged_config(), STD10)
    check e.page == 0
    e.on_midi_in(cc(1, 21, 127))                               # the delay says it's on
    check not e.sw[0].is_on                                    # (Drive's showing)
    check e.go_page(1) and e.sw[0].is_on and e.sw[0].led == LED_LIT

  test "a reload keeps the page and each page's states":
    var e = Engine.init(paged_config(), STD10)
    discard e.go_page(1)
    e.switch_edge(0, true); e.switch_edge(0, false)
    var c = e.config
    c.switches[1].color = 6                                    # a change elsewhere
    e.reconfigure(c)
    check e.page == 1 and e.sw[0].is_on

suite "pages on the pedal: core0":
  test "uploaded with no program; the editor's page tab and the encoder move it":
    discard app_rules_reset()
    Hal.init(STD10).flash_clear()
    var app = booted(STD10, default_config())
    let (prog, blob) = default_upload(paged_config().merged)   # (as the editor has it)
    check prog.len == 0
    discard app.send_all(host_frames(TARGET_CONFIG, blob.to_bytes))
    discard app.out_frames()
    check app.engine.config.paged_rig and not app.rules_on
    var b: seq[uint8]
    b.put_num(2, 2)
    check app.send(connect_frame(CMD_PAGE, b)).reply_of.cmd == CMD_ACK and app.engine.page == 2
    check app.status_line(app.hal.ticks_ms).text == "Keys"
    app.engine.config.system.encoder_use = EU_PAGE
    app.hal.enc_delta = -5; discard app.tick()
    check app.engine.page == 0
    app.hal.sw_down[9] = true; discard app.tick()
    app.hal.sw_down[9] = false; discard app.tick()
    check app.engine.page == 1 and app.last_status.page == 1

  test "a program with pages follows the pedal's, and moves it":
    # Switch 3 runs in the program on Effects (a group); Next page is the pedal's own.
    discard app_rules_reset()
    Hal.init(STD10).flash_clear()
    var app = booted(STD10, default_config())
    var d = std_json.parse_json(PAGED_RIG)
    d["groups"] = std_json.`%*`({"quiet": {"name": "Quiet", "sets": {"rev": {"on": false}}}})
    d["pages"][1]["do"] = std_json.`%*`([{"op": "send", "midi": [{"cc": 99, "value": 1}], "channel": 3}])
    std_json.add(d["controls"], std_json.`%*`({"kind": "switch", "index": 3, "page": "fx", "label": "MAIN",
      "on": {"press": [{"op": "pick", "gear": "pedal", "part": "page", "option": "main"}]},
      "light": {"while": "down", "color": 2}}))
    let (prog, blob) = default_upload(d)
    check prog.len > 0
    discard app.send_all(host_frames(TARGET_RULES, prog))
    discard app.send_all(host_frames(TARGET_CONFIG, blob.to_bytes))
    discard app.out_frames()
    check app.rules_on and app.engine.config.paged_rig and app.engine.config.switches[2].advanced
    discard app.midi_of()
    app.hal.sw_down[9] = true; discard app.tick()             # the pedal's Next page...
    app.hal.sw_down[9] = false; discard app.tick()
    check app.engine.page == 1 and app.rules.rt.page == 1     # ...and the program's page with it
    for _ in 0 ..< 4: discard app.pass()
    check cc(3, 99, 1).to_bytes in app.midi_of()              # what going to Effects does
    app.hal.sw_down[2] = true; discard app.tick()             # the program's switch: to Main
    app.hal.sw_down[2] = false; discard app.tick()
    check app.rules.rt.page == 0 and app.engine.page == 0

  test "editing a switch's knobs ends when the pedal goes to another page":
    # Switch 3 edits the delay's knobs on Main; on Effects it turns the drive on and off.
    discard app_rules_reset()
    Hal.init(STD10).flash_clear()
    var app = booted(STD10, default_config())
    var d = std_json.parse_json(PAGED_RIG)
    d["gear"]["dly"]["knobs"] = std_json.`%*`([{"id": "mix", "name": "Mix", "cc": 30}, {"id": "time", "name": "Time", "cc": 31}])
    std_json.add(d["controls"], std_json.`%*`({"kind": "switch", "index": 3, "page": "main", "label": "DLY",
      "on": {"press": [{"op": "toggle", "gear": "dly", "part": "on"}]},
      "edit_knobs": [{"gear": "dly", "part": "mix"}, {"gear": "dly", "part": "time"}]}))
    std_json.add(d["controls"], std_json.`%*`({"kind": "switch", "index": 3, "page": "fx", "label": "DRV",
      "on": {"press": [{"op": "toggle", "gear": "drv", "part": "on"}]}}))
    let (prog, blob) = default_upload(d)
    discard app.send_all(host_frames(TARGET_RULES, prog))
    discard app.send_all(host_frames(TARGET_CONFIG, blob.to_bytes))
    discard app.out_frames()
    app.quiet()
    check app.rules_on and app.engine.config.switches[2].advanced
    app.hal.sw_down[2] = true; discard app.pass()
    discard app.pass(int(app.rules.rt.prog.hdr(H_HOLD_MS)) + 50)
    app.hal.sw_down[2] = false; discard app.pass()
    check app.rules.knob_editing and app.last_status.edit_on
    var b: seq[uint8]
    b.put_num(1, 2)
    check app.send(connect_frame(CMD_PAGE, b)).reply_of.cmd == CMD_ACK   # the editor's page tab: Effects
    discard app.pass()
    check app.engine.page == 1 and app.rules.rt.page == 1
    check not app.rules.knob_editing and not app.last_status.edit_on
    discard app.midi_of()
    app.hal.sw_down[2] = true; discard app.pass()               # switch 3 is Effects' own now
    app.hal.sw_down[2] = false; discard app.pass()
    check app.midi_of() == @[@[0xB0'u8, 20, 127]]

proc pick(ui: var Ui, cfg: var Config, act: ItemAct) =
  ui.sel = ui.item_row(cfg, act)
  check ui.sel >= 0
  ui.click(cfg)

suite "pages on the pedal: the menus":
  test "Pages: add, name, move, delete; each edit reads back into the editor the same":
    var cfg = factory_rig()
    var ui = Ui.init()
    ui.stack = @[NavEntry(screen: SC_MAIN), NavEntry(screen: SC_SETUP), NavEntry(screen: SC_RIG)]
    ui.pick(cfg, AC_NAV_PAGES)
    check ui.screen == SC_PAGES and ui.page_labels(cfg)[^1] == "Add page"
    ui.pick(cfg, AC_PAGE_ADD)                                  # two pages: every switch its own on each
    check cfg.pages.len == 2 and cfg.switches[0].paged and cfg.on_page(1, 0).send_mode == SEND_DISABLED
    check ui.page_labels(cfg) == @["Main", "Page 2", "Add page"]
    check splits_back(cfg)
    ui.pick(cfg, AC_PAGE_ADD)
    check cfg.pages.len == 3 and cfg.pages[2].id != cfg.pages[1].id
    ui.sel = 1; ui.click(cfg)                                  # Page 2...
    check ui.screen == SC_PAGE and screen_title(ui, cfg) == "Page 2"
    ui.pick(cfg, AC_PAGE_NAME)                                 # ...named FX
    check ui.screen == SC_KEYBOARD
    ui.kbd.buffer = "FX"
    ui.kbd.sel = ui.kbd_keys.find("DONE"); ui.click(cfg)
    check cfg.pages[1].name == "FX"
    let fx = cfg.pages[1].id
    ui.pick(cfg, AC_PAGE_UP)                                   # first now
    check cfg.pages[0].id == fx and ui.page_pick == 0
    check cfg.switches[0].send_mode == SEND_DISABLED and cfg.on_page(1, 0).send_mode == SEND_TOGGLE
    check splits_back(cfg)
    ui.pick(cfg, AC_PAGE_DOWN)
    check cfg.pages[1].id == fx and cfg.switches[0].send_mode == SEND_TOGGLE
    ui.pick(cfg, AC_PAGE_DELETE)
    check ui.screen == SC_CONFIRM
    ui.confirm_sel = 0          # (No is chosen first)
    ui.click(cfg)                                              # Yes
    check cfg.pages.len == 2 and ui.screen == SC_PAGES
    check splits_back(cfg)

  test "a switch on a page: its page's record, Same on every page, the page modes":
    var cfg = paged_config()
    var ui = Ui.init()
    ui.page = 1                                                # (core0 says: on Effects)
    ui.open_switch_editor(0)
    check "Same on every page" in ui.page_labels(cfg)
    check screen_title(ui, cfg) == "Footswitch 1 . Effects"
    ui.pick(cfg, AC_SW_CC)
    ui.rotate(cfg, 1); ui.rotate(cfg, 1); ui.click(cfg)
    check cfg.on_page(1, 0).cc == 23 and cfg.switches[0].cc == 20   # only Effects' changed
    check splits_back(cfg)
    ui.open_switch_editor(1)
    ui.pick(cfg, AC_SW_SHARED)                                 # REV its own on each page (each a copy)
    check cfg.switches[1].paged and cfg.on_page(2, 1) == cfg.on_page(0, 1)
    check splits_back(cfg)                                     # (each page's its own gear)
    ui.pick(cfg, AC_SW_MODE)
    while cfg.on_page(1, 1).send_mode != SEND_GO_PAGE: ui.rotate(cfg, 1)
    ui.click(cfg)
    check "Page" in ui.page_labels(cfg) and "CC" notin ui.page_labels(cfg)
    ui.pick(cfg, AC_SW_TO_PAGE)
    ui.rotate(cfg, 1); ui.rotate(cfg, 1); ui.click(cfg)
    check cfg.on_page(1, 1).to_page == 2 and cfg.on_page(0, 1).send_mode == SEND_TOGGLE
    check splits_back(cfg)
    ui.pick(cfg, AC_SW_SHARED)                                 # the same on every page again: this page's
    check not cfg.switches[1].paged and cfg.switches[1].send_mode == SEND_GO_PAGE
    check splits_back(cfg)

  test "without pages the menus offer no page modes":
    var cfg = factory_rig()
    var ui = Ui.init()
    ui.open_switch_editor(0)
    check "Same on every page" notin ui.page_labels(cfg)
    ui.pick(cfg, AC_SW_MODE)
    for _ in 0 ..< 8:
      ui.rotate(cfg, 1)
      check cfg.switches[0].send_mode notin PAGE_MODES
    ui.click(cfg)

# ---- exclusive groups (UNIFIED-CONFIG.md, "Exclusive groups") ----------------------------

const GROUPED_RIG = """{"icapn": 1, "name": "Amps",
  "gear": {"a": {"name": "A", "channel": 1, "toggles": [{"id": "on", "cc": 30}]},
           "b": {"name": "B", "channel": 1, "toggles": [{"id": "on", "cc": 31}]},
           "c": {"name": "C", "channel": 1, "toggles": [{"id": "on", "cc": 32}]},
           "d": {"name": "D", "channel": 1, "toggles": [{"id": "on", "cc": 33}]}},
  "groups": {"amps": {"name": "Amps", "exclusive": 1,
                      "sets": {"a": {"on": false}, "b": {"on": false}, "c": {"on": false}}},
             "solo": {"name": "Group 2", "exclusive": 2, "sets": {"d": {"on": false}}}},
  "controls": [
    {"kind": "switch", "index": 1, "on": {"press": [{"op": "toggle", "gear": "a", "part": "on"}]},
     "light": {"when": {"on": "a", "part": "on"}, "color": 2}},
    {"kind": "switch", "index": 2, "on": {"press": [{"op": "toggle", "gear": "b", "part": "on"}]},
     "light": {"when": {"on": "b", "part": "on"}, "color": 3}},
    {"kind": "switch", "index": 3,
     "on": {"press": [{"op": "turn", "gear": "c", "part": "on", "on": true}],
            "release": [{"op": "turn", "gear": "c", "part": "on", "on": false}]},
     "light": {"when": {"on": "c", "part": "on"}, "color": 4}},
    {"kind": "switch", "index": 4, "on": {"press": [{"op": "toggle", "gear": "d", "part": "on"}]},
     "light": {"when": {"on": "d", "part": "on"}, "color": 5}}]}"""

suite "exclusive groups":
  test "a group's `exclusive` (its number) is its switches' records' group, and back, named as it was":
    let sp = paged_split(GROUPED_RIG)
    check sp.advanced.len == 0
    let c = paged_config(GROUPED_RIG)
    check c.switches[0].group == 1 and c.switches[1].group == 1 and c.switches[2].group == 1 and
          c.switches[2].send_mode == SEND_MOMENTARY and c.switches[3].group == 2 and c.switches[4].group == 0
    let groups = c.merged["groups"]
    check std_json.len(groups) == 2 and std_json.len(groups["group_1"]["sets"]) == 3 and
          $groups["group_2"]["exclusive"] == "2"
    check splits_back(c)
    # Through the pedal with its source (as the editor reads it): the rig's own names and gear.
    let (_, blob) = default_upload(std_json.parse_json(GROUPED_RIG))
    var cfg = default_config()
    check load_config_blob(blob, cfg)
    let back = document.merge(controls_to_json(cfg), document.source_json(cfg.advanced_src),
                              std_json.parse_json(system_to_json(cfg.system))).doc
    check $back["groups"] == $std_json.parse_json(GROUPED_RIG)["groups"]
    # Group changed on the pedal: switch 2 to group 2, switch 4 out of it (the group emptied goes).
    cfg.switches[1].group = 2
    cfg.switches[3].group = 0
    let moved = document.merge(controls_to_json(cfg), document.source_json(cfg.advanced_src),
                               std_json.parse_json(system_to_json(cfg.system))).doc
    check $moved["groups"] == $std_json.parse_json("""{"amps": {"name": "Amps", "exclusive": 1,
      "sets": {"a": {"on": false}, "c": {"on": false}}}, "solo": {"name": "Group 2", "exclusive": 2,
      "sets": {"b": {"on": false}}}}""")

  test "a switch the program runs in one: the group's the program's, its switches too":
    var d = std_json.parse_json(GROUPED_RIG)
    std_json.add(d["controls"][0]["on"]["press"], std_json.`%*`({"op": "toggle", "gear": "d", "part": "on"}))
    let sp = document.split(d, std_json.parse_json(controls_to_json(default_config())))
    check sp.advanced == @["switch 4"] and sp.more == @["switch 1"] and sp.program.len > 0
    # (switch 1 turns a on and off as its record says, Amps the records' still; the
    # steps that turn d are the program's, and so Solo and switch 4)
    var d2 = std_json.parse_json(GROUPED_RIG)                  # one with steps it can't do without the program
    d2["controls"][0]["on"]["press"] = std_json.`%*`([{"op": "if", "cond": {"on": "d", "part": "on"},
      "then": [{"op": "toggle", "gear": "a", "part": "on"}], "else": [{"op": "toggle", "gear": "b", "part": "on"}]}])
    let sp2 = document.split(d2, std_json.parse_json(controls_to_json(default_config())))
    check sp2.advanced.len == 4 and sp2.more.len == 0

  test "turned on, the others in its group turn off: their off messages, their lights":
    var e = Engine.init(paged_config(GROUPED_RIG), STD10)
    e.switch_edge(0, true); e.switch_edge(0, false)
    e.switch_edge(3, true); e.switch_edge(3, false)            # group 2: its own
    e.pending.set_len 0
    e.switch_edge(1, true); e.switch_edge(1, false)
    check e.pending.map_it(it.msg) == @[cc(1, 30, 0), cc(1, 31, 127)]
    check not e.sw[0].is_on and e.sw[0].led == LED_UNLIT and e.sw[1].is_on and e.sw[3].is_on
    e.pending.set_len 0
    e.switch_edge(1, true); e.switch_edge(1, false)            # turned off: nothing else
    check e.pending.map_it(it.msg) == @[cc(1, 31, 0)]
    e.switch_edge(0, true); e.switch_edge(0, false)
    e.pending.set_len 0
    e.switch_edge(2, true)                                     # a momentary in it, held
    check e.pending.map_it(it.msg) == @[cc(1, 30, 0), cc(1, 32, 127)]
    e.switch_edge(1, true); e.switch_edge(1, false)            # another turned on meanwhile
    e.pending.set_len 0
    e.switch_edge(2, false)                                    # let go: already off
    check e.pending.len == 0
    e.set_switch(0, true)                                      # the bridge (a program) too
    check not e.sw[1].is_on and e.sw[0].is_on

  test "on every page: a member on a page that isn't showing turns off too":
    var c = paged_config()
    c.switches[1].group = 3                                    # REV (every page)
    c.pages[1].switches[0].group = 3                           # DLY (Effects)
    var e = Engine.init(c, STD10)
    discard e.go_page(1)
    e.switch_edge(0, true); e.switch_edge(0, false)            # Delay on
    discard e.go_page(0)
    e.pending.set_len 0
    e.switch_edge(1, true); e.switch_edge(1, false)            # Reverb on: Delay off
    check e.pending.map_it(it.msg) == @[cc(1, 21, 0), cc(2, 22, 127)]
    discard e.go_page(1)
    check not e.sw[0].is_on

  test "Group in a switch's menu: none, 1..8; read back the same":
    var cfg = paged_config(GROUPED_RIG)
    var ui = Ui.init()
    ui.open_switch_editor(4)
    ui.pick(cfg, AC_SW_MODE)
    while cfg.switches[4].send_mode != SEND_TOGGLE: ui.rotate(cfg, 1)
    ui.click(cfg)
    ui.pick(cfg, AC_SW_GROUP)
    ui.rotate(cfg, 1); ui.rotate(cfg, 1); ui.click(cfg)
    check cfg.switches[4].group == 2
    ui.pick(cfg, AC_SW_GROUP)
    ui.rotate(cfg, -1); ui.rotate(cfg, -1); ui.rotate(cfg, -1); ui.click(cfg)
    check cfg.switches[4].group == MAX_SWITCH_GROUPS
    check splits_back(cfg)

const MORE_RIG = """{"icapn": 1, "name": "More",
  "gear": {"drv": {"name": "Drive", "channel": 1, "toggles": [{"id": "on", "cc": 20}]},
           "amp": {"name": "Amp", "channel": 3, "actions": [{"id": "lead", "name": "Lead", "send": [{"pc": 5}]}]}},
  "controls": [
    {"kind": "switch", "index": 1, "label": "DRV",
     "on": {"press": [{"op": "trigger", "gear": "amp", "part": "lead"}, {"op": "toggle", "gear": "drv", "part": "on"}],
            "hold": [{"op": "send", "midi": [{"cc": 99, "value": 1}], "channel": 4}]},
     "light": {"when": {"on": "drv", "part": "on"}, "color": 2}}]}"""

suite "a record and more steps (UNIFIED-CONFIG.md)":
  test "a switch turning a toggle as a record does, with more: the record (more), the rest the program's":
    let sp = document.split(std_json.parse_json(MORE_RIG), std_json.parse_json(controls_to_json(default_config())))
    check sp.advanced.len == 0 and sp.more == @["switch 1"] and sp.program.len > 0
    let c = paged_config(MORE_RIG)
    let s = c.switches[0]
    check s.more and not s.advanced and s.send_mode == SEND_TOGGLE and s.cc == 20 and s.label == "DRV" and s.color == 2

  test "pressed: its steps in order, the record's messages where its toggle was; held, its own":
    discard app_rules_reset()
    Hal.init(STD10).flash_clear()
    var app = booted(STD10, default_config())
    let (prog, blob) = default_upload(std_json.parse_json(MORE_RIG))
    discard app.send_all(host_frames(TARGET_RULES, prog))
    discard app.send_all(host_frames(TARGET_CONFIG, blob.to_bytes))
    discard app.out_frames()
    check app.rules_on and app.engine.config.switches[0].more
    for _ in 0 ..< 4: discard app.pass()
    discard app.midi_of()
    app.hal.sw_down[0] = true; discard app.pass()
    app.hal.sw_down[0] = false; discard app.pass()
    check app.midi_of() == @[program_change(3, 5).to_bytes, cc(1, 20, 127).to_bytes]
    check app.engine.sw[0].is_on                               # the record's: its LED lit
    app.hal.sw_down[0] = true; discard app.pass()
    for _ in 0 ..< 60: discard app.pass()                      # held: its hold steps too
    app.hal.sw_down[0] = false; discard app.pass()
    check app.midi_of() == @[program_change(3, 5).to_bytes, cc(1, 20, 0).to_bytes, cc(4, 99, 1).to_bytes]
    # Changed on the pedal (its CC, momentary): its steps follow
    var cfg = app.engine.config
    cfg.switches[0].cc = 25
    cfg.switches[0].send_mode = SEND_MOMENTARY
    app.engine.config = cfg
    app.hal.sw_down[0] = true; discard app.pass()
    check app.midi_of() == @[program_change(3, 5).to_bytes, cc(1, 25, 127).to_bytes]
    app.hal.sw_down[0] = false; discard app.pass()
    check app.midi_of() == @[cc(1, 25, 0).to_bytes]

  test "read back: the switch as it was, what the pedal changed in it; dropped, its steps go":
    var c = paged_config(MORE_RIG)
    let src = document.source_json(c.advanced_src)
    var back = document.merge(controls_to_json(c), src, std_json.parse_json(system_to_json(c.system))).doc
    let orig = std_json.parse_json(MORE_RIG)["controls"][0]
    check std_json.`==`(back["controls"][0], orig)
    c.switches[0].cc = 25                                      # the pedal's menus
    c.switches[0].color = 5
    back = document.merge(controls_to_json(c), src, std_json.parse_json(system_to_json(c.system))).doc
    let x = back["controls"][0]
    let g = std_json.get_str(x["on"]["press"][1]["gear"])
    check $x["on"]["press"][0] == $orig["on"]["press"][0] and $x["on"]["hold"] == $orig["on"]["hold"] and
          $back["gear"][g]["toggles"][0]["cc"] == "25" and $x["light"]["color"] == "5"
    let again = document.split(back, std_json.parse_json(controls_to_json(c)))
    check again.more == @["switch 1"]
    c.switches[0].more = false                                 # Drop its steps
    let m = document.merge(controls_to_json(c), src, std_json.parse_json(system_to_json(c.system)))
    check "switch 1" in m.dropped and not ($m.doc["controls"][0]).contains("hold")

  test "the pedal's menus: a note, Drop its steps; dropped, it's the plain switch":
    var c = paged_config(MORE_RIG)
    var ui = Ui.init()
    ui.open_switch_editor(0)
    check "More steps: editor's" in ui.page_labels(c) and "Mode" in ui.page_labels(c)
    ui.pick(c, AC_MAKE_STANDARD)
    ui.confirm_sel = 0
    ui.click(c)
    check not c.switches[0].more and c.switches[0].cc == 20 and c.switches[0].label == "DRV"
    check "Drop its steps..." notin ui.page_labels(c)

  test "one with its own two states (as a pedal's rig reads back): the same, and back as it was":
    var d = std_json.parse_json(MORE_RIG)
    d["controls"].elems[0] = std_json.`%*`({"kind": "switch", "index": 1, "label": "DRV",
      "states": [{"id": "off", "name": "Off", "color": 2, "dim": true, "do": [{"op": "turn", "gear": "drv", "part": "on", "on": false}]},
                 {"id": "on", "name": "On", "color": 2, "do": [{"op": "turn", "gear": "drv", "part": "on", "on": true}]}],
      "on": {"press": [{"op": "next", "gear": "pedal", "part": "sw1"}, {"op": "trigger", "gear": "amp", "part": "lead"}]}})
    let sp = document.split(d, std_json.parse_json(controls_to_json(default_config())))
    check sp.advanced.len == 0 and sp.more == @["switch 1"]
    let (_, blob) = default_upload(d)
    var c = default_config()
    check load_config_blob(blob, c) and c.switches[0].more and c.switches[0].color == 2
    let back = document.merge(controls_to_json(c), document.source_json(c.advanced_src),
                              std_json.parse_json(system_to_json(c.system))).doc
    check std_json.`==`(back["controls"][0], d["controls"][0])
    # naming its states elsewhere: the program's
    std_json.add(d["controls"][0]["on"]["press"], std_json.`%*`({"op": "if", "cond": {"eq": [{"option": "pedal", "part": "sw1"}, "on"]},
                                                       "then": [{"op": "trigger", "gear": "amp", "part": "lead"}]}))
    check document.split(d, std_json.parse_json(controls_to_json(default_config()))).advanced == @["switch 1"]
