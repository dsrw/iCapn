## What USB connects to (USB-HOST.md): a computer (the pedal a USB device) or
## gear (the pedal the USB host of a MIDI device), chosen at power-on by the
## setting or by a switch held then. Included from test_all, after
## test_connect (whose helpers it uses).

proc usb_lines(app: IoApp): seq[UsbEvent] =
  for e in app.engine.log:
    if e.kind == EV_USB: result.add UsbEvent(e.data2)

proc boot_holding(held: seq[int]): IoApp =
  ## A power-on with these switches held (0-based), on what flash holds.
  sim_held_at_power_on = held
  result = IoApp.init(STD10, default_config())
  sim_held_at_power_on = @[]

proc saved_role(app: IoApp): UsbRole =
  var c = default_config()
  check load_config_blob(app.hal.flash_load(), c)
  c.system.usb_role

suite "what USB connects to: the setting":
  test "a pedal setting, by number and in system.json; not the rig's":
    var s = default_system()
    check s.usb_role == UR_COMPUTER and s.setting(PS_USB_ROLE) == 0
    check s.set_setting(PS_USB_ROLE, 1) and s.usb_role == UR_GEAR
    check not s.set_setting(PS_USB_ROLE, 2) and s.usb_role == UR_GEAR
    check setting_key(PS_USB_ROLE) == "usb_role" and PS_USB_ROLE in PEDAL_SETTINGS
    check load_system(system_to_json(s)).usb_role == UR_GEAR
    check load_system("""{"usb_role": "computer"}""").usb_role == UR_COMPUTER
    check load_system("""{"usb_role": "printer"}""").usb_role == UR_COMPUTER
    var c = default_config()
    c.system.usb_role = UR_GEAR
    var back = default_config()
    check load_config_blob(config_blob(c), back) and back.system.usb_role == UR_GEAR
    check rig_fingerprint(c) == rig_fingerprint(default_config())   # the pedal's own
    var up = default_config()
    up.keep_pedal_own(c)                                            # an upload keeps it
    check up.system.usb_role == UR_GEAR

  test "a switch held at power-on: 1 a computer, 6 gear, both a computer":
    check boot_usb_role([false, false, false, false, false, false]) == -1
    check boot_usb_role([true, false, false, false, false, false]) == ord(UR_COMPUTER)
    check boot_usb_role([false, false, false, false, false, true]) == ord(UR_GEAR)
    check boot_usb_role([true, false, false, false, false, true]) == ord(UR_COMPUTER)
    check boot_usb_role([false, false, false, false]) == -1        # (a board with fewer switches)

suite "what USB connects to: at power-on (core0)":
  setup:
    discard app_rules_reset()
    var h = Hal.init(STD10)
    h.flash_clear()

  test "6 held: gear mode, kept; its release plays nothing; 1 held: back to a computer":
    var app = boot_holding(@[USB_GEAR_SWITCH])
    check app.usb_gear and app.hal.gear and app.engine.config.system.usb_role == UR_GEAR
    check app.usb_lines == @[UE_SET_GEAR, UE_GEAR_MODE]
    discard app.pass()
    check app.saved_role == UR_GEAR                        # remembered
    check app.last_status.usb_gear
    discard app.midi_of()
    app.hal.sw_down[USB_GEAR_SWITCH] = false               # let go: not a press
    discard app.pass()
    check app.midi_of().len == 0
    app.hal.sw_down[1] = true                              # the others play as ever
    discard app.pass()
    check app.midi_of() == @[@[0xB0'u8, 2, 127]]
    # The next power-on, nothing held: still gear.
    var again = boot_holding(@[])
    check again.usb_gear and again.usb_lines == @[UE_GEAR_MODE]
    # Switch 1 held: a computer, and that's kept.
    var back = boot_holding(@[USB_COMPUTER_SWITCH])
    check not back.usb_gear and not back.hal.gear
    check back.usb_lines == @[UE_SET_COMPUTER]
    discard back.pass()
    check back.saved_role == UR_COMPUTER
    var plain = boot_holding(@[])
    check not plain.usb_gear and plain.usb_lines.len == 0

  test "nothing held, the setting decides; holding what it is already writes nothing":
    var app = boot_holding(@[USB_COMPUTER_SWITCH])
    discard app.pass()
    check app.hal.flash_load().len == 0                    # (no change: no save)
    var cfg = default_config()
    cfg.system.usb_role = UR_GEAR
    app.hal.flash_save(config_blob(cfg))
    var g = boot_holding(@[])
    check g.usb_gear

  test "gear mode: no editor (SysEx over USB unanswered), MIDI in as ever":
    var app = boot_holding(@[USB_GEAR_SWITCH])
    discard app.pass()
    check app.send(encode(Frame(cmd: CMD_HELLO, seq: 1))).len == 0
    app.hal.midi_in_queue.add HalMidiIn(msg: cc(1, 7, 100), port: PORT_USB)
    discard app.pass()
    var heard = false
    for e in app.engine.log:
      if e.kind == EV_MIDI_IN and e.data1 == 7 and e.data2 == 100: heard = true
    check heard

  test "a device attached: its name to core1, attached and taken away in the log":
    var app = boot_holding(@[USB_GEAR_SWITCH])
    discard app.pass()
    app.hal.gear_attached = true
    app.hal.gear_midi = true
    inc app.hal.gear_change_count
    discard app.pass()
    check app.last_status.gear_on and app.last_status.gear_midi
    check app.usb_lines[^1] == UE_ATTACHED
    app.hal.gear_name = "Pocket Master"
    inc app.hal.gear_change_count
    discard app.pass()
    var name = ""
    for ch in app.last_status.gear_name:
      if ch == '\0': break
      name.add ch
    check name == "Pocket Master"
    app.hal.gear_attached = false
    app.hal.gear_midi = false
    app.hal.gear_name = ""
    inc app.hal.gear_change_count
    discard app.pass()
    check app.usb_lines[^1] == UE_DETACHED and not app.last_status.gear_on
    # One that isn't MIDI says so.
    app.hal.gear_attached = true
    app.hal.gear_name = "Keyboard"
    inc app.hal.gear_change_count
    discard app.pass()
    check app.usb_lines[^2 .. ^1] == @[UE_ATTACHED, UE_NOT_MIDI]

  test "Restart now: the config saved, then a restart":
    var app = boot_holding(@[])
    discard app.pass()
    var cfg = app.engine.config
    cfg.system.usb_role = UR_GEAR
    send_config(cfg)
    send_command CMD_RESTART
    discard app.pass()
    check not app.hal.rebooted
    discard app.pass(250)
    check app.hal.rebooted and app.saved_role == UR_GEAR

suite "what USB connects to: the pedal's menus (core1)":
  test "MIDI: the setting; a change waits for a restart, which it offers":
    var cfg = default_config()
    var ui = Ui.init()
    ui.push(SC_MIDI)
    let its = ui.items(cfg)
    check its[0].act == AC_MIDI_USB_ROLE and its[0].label == "USB host mode" and not its[0].toggle_on
    check AC_MIDI_RESTART notin its.map_it(it.act)
    ui.sel = 0
    ui.click(cfg)                                     # a toggle: one click
    check cfg.system.usb_role == UR_GEAR
    let after = ui.items(cfg)
    check after[0].toggle_on and after[1].label == "Takes effect on restart"
    check after[2].act == AC_MIDI_RESTART
    ui.sel = 2
    ui.click(cfg)
    check ui.restart_asked

  test "MIDI in gear mode: the device, and the way back":
    var cfg = default_config()
    cfg.system.usb_role = UR_GEAR
    var ui = Ui.init()
    ui.usb_gear = true
    ui.push(SC_MIDI)
    var its = ui.items(cfg)
    check its[1].label == "Gear" and its[1].value == "none"
    check its[0].toggle_on
    check its[2].label == "Off" and its[2].value == "hold 1 at power-on"
    ui.gear_on = true; ui.gear_midi = true; ui.gear_name = "Pocket Master"
    its = ui.items(cfg)
    check its[1].value == "Pocket Master"
    ui.gear_midi = false
    check ui.items(cfg)[1].value == "Pocket Master (not MIDI)"

  test "core1: gear mode said over the home screen at power-on, a device's name when attached":
    var app = boot_holding(@[USB_GEAR_SWITCH])
    var ui = UiApp.init(STD10, app.engine.config)
    xcore_init(app.engine.config)
    discard app.pass()
    discard ui.tick(100)
    check ui.ui.usb_gear and ui.ui.notice == GEAR_MODE_NOTICE and ui.ui.notice_shown(100)
    check not ui.ui.notice_shown(100 + 9000)
    app.hal.gear_attached = true; app.hal.gear_midi = true; app.hal.gear_name = "Pocket Master"
    inc app.hal.gear_change_count
    discard app.pass()
    discard ui.tick(200)
    check ui.ui.notice == "Gear: Pocket Master" and ui.ui.notice_shown(200)
