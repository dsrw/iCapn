## Saved rigs (rig_store.nim): the store on a NOR model that can lose power,
## the pedal's Save, Load and Delete, and the SysEx for them (SYSEX.md, "Saved
## rigs"). Included by test_all.nim (after test_connect and test_sysex, whose
## helpers it uses).

import ../src/icaptain/rig_store

proc fresh_app(): IoApp =
  ## A pedal with no saved rigs, no program, the factory rig.
  sim_rigs_reset()
  discard app_rules_reset()
  var h = Hal.init(STD10)
  h.flash_save("")                       # (the host HAL's config "flash" is a global too)
  booted(STD10, clovis_comet())

proc named_rig(app: var IoApp, name: string, cc = 7) =
  ## The rig on the pedal becomes another (as the menus would make it).
  app.engine.config.system.name = name
  app.engine.config.switches[0].cc = uint8(cc)
  app.rig_fp = rig_fingerprint(app.engine.config)

proc both_cores(app: var IoApp, ui: var UiApp, ms = 25) =
  app.later(ms)
  discard app.tick()
  discard ui.tick(app.hal.ticks_ms)
  discard app.tick()

proc names(app: IoApp): seq[string] =
  for r in listed(app.saved): result.add r.name

proc slot_of(app: IoApp, name: string): int = named(app.saved, name)

proc all_whole(app: IoApp): bool =
  ## Every rig the store lists has the bundle its header says.
  for r in app.saved:
    if not app.hal.bundle_whole(r): return false
  true

proc bundle_of(cfg: Config, program: seq[uint8] = @[]): seq[uint8] =
  ## A saved rig as SysEx carries it: the config's length, the config, the program.
  let blob = config_blob(cfg).to_bytes
  for k in 0 .. 3: result.add uint8((blob.len shr (8 * k)) and 0xFF)
  result.add blob
  result.add program

proc rig_frames(item: seq[uint8], replace = -1): seq[seq[uint8]] =
  ## A saved rig's upload (target 5): BEGIN with the slot it replaces, if any.
  result = host_frames(TARGET_SAVED_RIG, item)
  var f: Frame
  do_assert decode(result[0], f)
  f.body.add uint8(if replace >= 0: replace else: 0x7F)
  result[0] = encode(f)

proc send_all(app: var IoApp, frames: seq[seq[uint8]]): seq[Frame] =
  for fr in frames: result.add app.send(fr)

proc read_all(app: var IoApp, target: uint8): tuple[bytes: seq[uint8], nak: int] =
  var off = 0
  while true:
    let r = app.send(read_frame(target, off)).reply_of
    if r.cmd == CMD_NAK: return (@[], int(r.body[0]))
    let total = int(get_num(r.body, 3, 3))
    let got = unpack7(r.body.to_open_array(6, r.body.len - 1))
    result.bytes.add got
    off += got.len
    if got.len == 0 or off >= total: return

proc rig_list(app: var IoApp): seq[tuple[slot: int, name, id: string, edited: bool]] =
  ## RIGS, every page of it.
  var start = 0
  while start != 0x7F:
    let r = app.send(connect_frame(CMD_RIGS, @[uint8(start)])).reply_of
    do_assert r.cmd == CMD_RIG_LIST
    let b = r.body
    start = int(b[2])
    var i = 3
    while i < b.len:
      let slot = int(b[i])
      let edited = b[i + 11] == 1
      i += 1 + 5 + 5 + 1 + 3
      var texts: array[2, string]
      for t in 0 .. 1:
        let n = int(b[i])
        let packed = n + (n + 6) div 7
        for c in unpack7(b.to_open_array(i + 1, i + packed)): texts[t].add char(c)
        i += 1 + packed
      result.add (slot, texts[0], texts[1], edited)

suite "saved rigs: the store (rig_store.nim)":
  test "a rig saved is listed by name, whole; saved again under its name, replaced":
    var app = fresh_app()
    check app.saved.len == 0
    app.named_rig("Band", 11)
    check app.save_rig() == RN_SAVED
    app.named_rig("Acoustic", 12)
    check app.save_rig() == RN_SAVED
    check app.names == @["Acoustic", "Band"]           # by name
    app.named_rig("band", 13)                          # (names are told apart by case)
    check app.save_rig() == RN_SAVED
    check app.names == @["Acoustic", "Band", "band"]   # (by name whatever the case, then capitals first)
    app.named_rig("Band", 14)
    let was = app.slot_of("Band")
    check app.save_rig() == RN_SAVED                   # replaced: a free slot, the old one deleted
    check app.names == @["Acoustic", "Band", "band"] and app.saved.len == 3
    check app.slot_of("Band") != was and app.all_whole
    check booted(STD10, clovis_comet()).names == app.names   # (as flash has them, after a restart)

  test "full: a new name has no room; one of a saved name goes over it in place":
    var app = fresh_app()
    for k in 0 ..< RIG_SLOTS:
      app.named_rig("Rig " & $k, k)
      check app.save_rig() == RN_SAVED
    check app.saved.len == RIG_SLOTS and free_slot(app.hal, app.saved) < 0
    app.named_rig("One more")
    check app.save_rig() == RN_FULL
    let slot = app.slot_of("Rig 5")
    app.named_rig("Rig 5", 99)
    check app.save_rig() == RN_SAVED
    check app.slot_of("Rig 5") == slot and app.saved.len == RIG_SLOTS and app.all_whole

  test "delete: that one (and any older copy of its name) is gone, the rest stay":
    var app = fresh_app()
    for n in ["A", "B", "C"]:
      app.named_rig(n)
      check app.save_rig() == RN_SAVED
    check app.delete_rig(app.slot_of("B"))
    check app.names == @["A", "C"] and app.all_whole
    check not app.delete_rig(app.slot_of("B"))         # (not there)
    check booted(STD10, clovis_comet()).names == @["A", "C"]

  test "a power cut at any point of a save leaves the old rig or the new, whole":
    var app = fresh_app()
    app.named_rig("Keep")
    check app.save_rig() == RN_SAVED
    app.named_rig("Live", 20)
    check app.save_rig() == RN_SAVED
    let old_fp = rig_fingerprint(app.engine.config)
    # How many flash operations a save of "Live" takes, then a cut before each.
    sim_rigs_ops = 0
    app.named_rig("Live", 21)
    check app.save_rig() == RN_SAVED
    let ops = sim_rigs_ops
    let new_fp = rig_fingerprint(app.engine.config)
    check ops >= 3
    for cut in 0 ..< ops:
      app = fresh_app()
      app.named_rig("Keep")
      discard app.save_rig()
      app.named_rig("Live", 20)
      discard app.save_rig()
      app.named_rig("Live", 21)
      sim_rigs_ops_left = cut
      discard app.save_rig()                           # (cut part way)
      sim_rigs_power_on()
      var after = booted(STD10, clovis_comet())
      check after.all_whole                            # nothing half there is listed
      check after.names == @["Keep", "Live"]
      var live: SavedRig
      for r in listed(after.saved):
        if r.name == "Live": live = r
      check live.fingerprint in [old_fp, new_fp]

  test "a power cut while saving over a rig in place (full): that rig, whole or gone":
    var app = fresh_app()
    for k in 0 ..< RIG_SLOTS:
      app.named_rig("Rig " & $k, k)
      discard app.save_rig()
    sim_rigs_ops = 0
    app.named_rig("Rig 3", 50)
    check app.save_rig() == RN_SAVED
    let ops = sim_rigs_ops
    for cut in 0 ..< ops:
      app = fresh_app()
      for k in 0 ..< RIG_SLOTS:
        app.named_rig("Rig " & $k, k)
        discard app.save_rig()
      app.named_rig("Rig 3", 50)
      sim_rigs_ops_left = cut
      discard app.save_rig()
      sim_rigs_power_on()
      let after = booted(STD10, clovis_comet())
      check after.all_whole and after.saved.len in RIG_SLOTS - 1 .. RIG_SLOTS
      for k in 0 ..< RIG_SLOTS:
        if k != 3: check after.slot_of("Rig " & $k) >= 0

  test "a torn header, a damaged bundle: not listed, or not loaded":
    var app = fresh_app()
    app.named_rig("Torn")
    check app.save_rig() == RN_SAVED
    let slot = app.slot_of("Torn")
    sim_rigs[slot * int(RIG_SLOT_LEN) + 33] = 0x00     # a byte of its header (its name) gone
    check booted(STD10, clovis_comet()).saved.len == 0
    app = fresh_app()
    app.named_rig("Damaged")
    check app.save_rig() == RN_SAVED
    let s2 = app.slot_of("Damaged")
    sim_rigs[s2 * int(RIG_SLOT_LEN) + 256 + 100] = sim_rigs[s2 * int(RIG_SLOT_LEN) + 256 + 100] xor 0xFF
    app.named_rig("Playing")
    let before = app.engine.config
    check app.load_rig(s2) == RN_NOT_LOADED
    check app.engine.config == before                  # the rig it plays, untouched

suite "saved rigs: Load (and its program)":
  test "a rig with a program, saved, then loaded over another: both back; the pedal's own stay":
    var app = fresh_app()
    let up = demo_upload()
    for fr in host_frames(TARGET_CONFIG, up.config): discard app.send(fr)
    for fr in host_frames(TARGET_RULES, up.program): discard app.send(fr)
    check app.rules_on
    app.engine.config.system.name = "Demo"
    app.engine.config.system.rig_id = "demo-id"
    app.rig_fp = rig_fingerprint(app.engine.config)
    var saved_rig = app.engine.config
    saved_rig.advanced_src = app.engine.config.advanced_src   # (its own: the one in flash is written over)
    check app.save_rig() == RN_SAVED
    let slot = app.slot_of("Demo")
    var r: SavedRig
    for x in app.saved:
      if x.slot == slot: r = x
    check r.len == 4 + r.config_len + up.program.len and r.id == "demo-id"
    # Another rig, and the pedal's own settings changed meanwhile.
    new_rig(app.engine.config)
    app.engine.config.system.brightness = 33
    app.engine.config.expression[0].cal_min = 7
    check app.load_rig(slot) == RN_LOADED
    check same_rig(app.engine.config, saved_rig)
    check app.engine.config.system.rig_id == "demo-id" and app.engine.config.system.name == "Demo"
    check app.engine.config.system.brightness == 33 and app.engine.config.expression[0].cal_min == 7
    check app.rules_on                                  # its program, back with it
    let (data, n) = app.hal.rules_load()
    check n == up.program.len and data.to_open_array(0, n - 1) == up.program
    check app.hal.flash_load().len > 0                  # saved as the rig it plays

  test "a rig without a program loads without one (the old program goes)":
    var app = fresh_app()
    let up = demo_upload()
    app.named_rig("Plain", 30)
    check app.save_rig() == RN_SAVED
    for fr in host_frames(TARGET_CONFIG, up.config): discard app.send(fr)
    for fr in host_frames(TARGET_RULES, up.program): discard app.send(fr)
    check app.rules_on
    check app.load_rig(app.slot_of("Plain")) == RN_LOADED
    check not app.rules_on and app.hal.rules_load().len == 0
    check app.engine.config.switches[0].cc == 30

  test "a program that isn't the rig's isn't saved with it":
    var app = fresh_app()
    let up = demo_upload()
    for fr in host_frames(TARGET_RULES, up.program): discard app.send(fr)   # no config for it
    app.named_rig("Stale")
    check app.save_rig() == RN_SAVED
    check app.saved[0].len == 4 + app.saved[0].config_len

suite "saved rigs: the pedal's menus, end to end":
  test "Setup > Rig > Save rig, then Load rig > a rig > Load, then Delete":
    var app = fresh_app()
    var ui = UiApp.init(STD10, app.engine.config)
    block:                       # what earlier tests left between the cores
      var ev: InputEvent
      while take_input(ev): discard
      var e: LogEntry
      while take_log(e): discard
      var c: Config
      discard take_uploaded_config(c)
    app.both_cores(ui)
    check ui.ui.saved_slots == RIG_SLOTS and ui.ui.saved.len == 0
    proc pick(ui: var UiApp, act: ItemAct) =
      ui.ui.sel = ui.ui.item_row(ui.view.config, act)
      ui.ui.click(ui.view.config)
    ui.ui.stack = @[NavEntry(screen: SC_MAIN), NavEntry(screen: SC_SETUP), NavEntry(screen: SC_RIG)]
    ui.view.config.system.name = "Gig"                  # (the editor names it; here, by hand)
    ui.pick(AC_RIG_SAVE)                                # a new name: saved at once
    check ui.ui.screen == SC_MAIN
    app.both_cores(ui); app.both_cores(ui)
    check app.names == @["Gig"] and app.engine.config.system.name == "Gig"
    check ui.ui.saved.len == 1 and ui.ui.saved[0].name == "Gig" and ui.ui.saved_as >= 0
    check ui.ui.notice == "Rig saved\nGig"
    # Another rig on the pedal (New rig), then Load rig brings Gig back.
    ui.ui.stack = @[NavEntry(screen: SC_MAIN), NavEntry(screen: SC_SETUP), NavEntry(screen: SC_RIG)]
    ui.pick(AC_RIG_NEW)
    ui.ui.click(ui.view.config)                         # Yes
    app.both_cores(ui, 60); app.both_cores(ui)
    check app.engine.config.system.name == clovis_comet().system.name
    ui.ui.stack = @[NavEntry(screen: SC_MAIN), NavEntry(screen: SC_SETUP), NavEntry(screen: SC_RIG)]
    ui.pick(AC_RIG_LOAD)
    check ui.ui.screen == SC_SAVED_RIGS
    ui.ui.sel = 0
    ui.ui.click(ui.view.config)                         # Gig
    ui.pick(AC_SAVED_LOAD)
    ui.ui.click(ui.view.config)                         # Yes
    app.both_cores(ui); app.both_cores(ui)
    check app.engine.config.system.name == "Gig" and ui.view.config.system.name == "Gig"
    check ui.ui.notice == "Rig loaded\nGig"
    # Delete it from the list.
    ui.ui.stack = @[NavEntry(screen: SC_MAIN), NavEntry(screen: SC_SETUP), NavEntry(screen: SC_RIG),
                    NavEntry(screen: SC_SAVED_RIGS)]
    ui.ui.click(ui.view.config)
    ui.pick(AC_SAVED_DELETE)
    ui.ui.click(ui.view.config)                         # Yes
    check ui.ui.screen == SC_SAVED_RIGS
    app.both_cores(ui); app.both_cores(ui)
    check app.saved.len == 0 and ui.ui.saved.len == 0

suite "saved rigs over SysEx (SYSEX.md, protocol 11)":
  test "INFO says the layout and that it keeps rigs; a firmware as target 4 is refused":
    var app = fresh_app()
    let r = app.send(encode(Frame(cmd: CMD_HELLO, seq: 3))).reply_of
    let i = decode_info(r.body)
    check i.protocol >= 11 and i.layout == 2 and i.saved_rigs and i.can_update
    var b = @[4'u8]
    b.put_num(1000, 5)
    b.put_num(0, 5)
    check app.send(encode(Frame(cmd: CMD_BEGIN, seq: 4, body: b))).reply_of.body[0] == uint8(ord(SE_TARGET))

  test "RIGS lists them; READ of 32 + slot gives one's bundle; CLEAR deletes it":
    var app = fresh_app()
    app.named_rig("Band", 11)
    app.engine.config.system.rig_id = "band-id"
    check app.save_rig() == RN_SAVED
    app.named_rig("Solo", 12)
    app.engine.config.system.rig_edited = true
    check app.save_rig() == RN_SAVED
    let l = app.rig_list
    check l.len == 2
    var band, solo: int
    for e in l:
      if e.name == "Band": band = e.slot
      if e.name == "Solo": solo = e.slot
    check band != solo
    for e in l:
      if e.name == "Band": check e.id == "band-id" and not e.edited
      if e.name == "Solo": check e.edited
    let got = app.read_all(TARGET_SAVED_FIRST + uint8(band))
    var c = clovis_comet()
    c.system.name = "Band"
    c.switches[0].cc = 11
    c.system.rig_id = "band-id"
    var want = rig_part(c)
    want.system.keep_sync_fields(c.system)
    check got.bytes == bundle_of(want)
    check app.read_all(TARGET_SAVED_FIRST + 17).nak == ord(SE_TARGET)   # (an empty slot)
    check app.send(encode(Frame(cmd: CMD_CLEAR, seq: 9, body: @[TARGET_SAVED_FIRST + uint8(band)]))).reply_of.cmd == CMD_ACK
    check app.names == @["Solo"]

  test "a rig sent (target 5) is kept under its name; one of a saved name replaces it":
    var app = fresh_app()
    var c = default_config()
    c.system.name = "From editor"
    c.system.rig_id = "ed-1"
    let up = demo_upload()
    let r = app.send_all(rig_frames(bundle_of(c, up.program)))
    check r[^1].cmd == CMD_ACK
    let slot = int(get_num(r[^1].body, 1, 5))
    check app.slot_of("From editor") == slot and app.all_whole
    check app.saved[0].id == "ed-1" and not app.saved[0].edited
    check app.saved[0].version == app.saved[0].fingerprint     # (as an upload: the version the editor sent)
    check app.load_rig(slot) == RN_LOADED
    check app.engine.config.system.rig_id == "ed-1" and not app.engine.config.system.rig_edited
    check app.engine.config.system.rig_version == app.rig_fp
    c.switches[0].cc = 55                               # again, changed: replaced
    check app.send_all(rig_frames(bundle_of(c)))[^1].cmd == CMD_ACK
    check app.names == @["From editor"]
    check app.load_rig(app.slot_of("From editor")) == RN_LOADED
    check app.engine.config.switches[0].cc == 55

  test "refused: a broken config (and the slot stays free), no room (unless it replaces one)":
    var app = fresh_app()
    var bad = bundle_of(default_config())
    bad[10] = bad[10] xor 0x55                          # its config's CRC won't hold
    let r = app.send_all(rig_frames(bad))
    check r[^1].cmd == CMD_NAK and r[^1].body[0] == uint8(ord(SE_INVALID))
    check app.saved.len == 0 and free_slot(app.hal, app.saved) == 0
    for k in 0 ..< RIG_SLOTS:
      app.named_rig("Rig " & $k, k)
      discard app.save_rig()
    var c = default_config()
    c.system.name = "New"
    let full = app.send_all(rig_frames(bundle_of(c)))
    check full[0].cmd == CMD_NAK and full[0].body[0] == uint8(ord(SE_FULL))
    let over = app.slot_of("Rig 2")
    check app.send_all(rig_frames(bundle_of(c), replace = over))[^1].cmd == CMD_ACK
    check app.slot_of("New") == over and app.slot_of("Rig 2") < 0 and app.saved.len == RIG_SLOTS
