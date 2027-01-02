## Host-side logic tests. Run with `nimble test` or
## `nim c -r tests/test_all.nim`. No hardware toolchain required.

import std/[unittest, strutils, sequtils]
import ../src/icaptain/core
import ../src/icaptain/json_min
import ../src/icaptain/[config_json, board_io]
import ../src/icaptain/engine
import ../src/icaptain/boards
import ../src/icaptain/factory
import ../src/icaptain/models/[config, controls, palette, midi, board]
import ../src/icaptain/ui/[model, nav]
from ../src/icaptain/ui/render import status_lines, fit_status, screen_title, cut_to, list_screen
import ../src/icaptain/hal/hal
import ../src/icaptain/io_core
import ../src/icaptain/usb_midi

proc booted(board: Board, cfg: Config): IoApp =
  ## A pedal just started, without the state it sends after a boot
  ## (`queue_resync`: its own suite, test_live_store, has that): the tests of
  ## everything else start from a quiet pedal.
  result = IoApp.init(board, cfg)
  result.drop_resync()

proc quiet(app: var IoApp) =
  ## What an upload or a rig loaded would send of its state, not sent.
  app.resync_at = 0
  app.drop_resync()

include ./test_dfu   # DFU (M1 self-flash) suites; included so its suites run
include ./test_sysex # SysEx upload protocol
include ./test_connect # connecting the editor
include ./test_usb_role # what USB connects to: a computer or gear
include ./test_learn   # MIDI learn
include ./test_mirror  # mirror mode
include ./test_esp32   # the ESP32-S3 port: its boards, BLE MIDI
include ./test_style   # the naming convention (CLAUDE.md, "Code style")
include ./test_pads    # pads (PADS.md)
include ./test_rig_store # saved rigs (rig_store.nim)
include ./test_pages     # pages on the pedal (UNIFIED-CONFIG.md, "Pages")
include ./test_group_names # the exclusive groups' names on the pedal
include ./test_both_ways # a control run as a record and as the program, the same
include ./test_tuner     # the tuner (TUNER.md)
include ./test_live_store # the state the pedal keeps of each rig (live_store.nim)
include ./test_tempo     # the rig's tempo: taps, the clock heard and sent (tempo.nim)
include ./test_standard  # the pedal's own controls, as the pedal runs them
include ./test_expression # expression pedals: calibration (jack_input.nim)

suite "palette and shades":
  test "the palette is colors only, 1-based, no black":
    var p = default_palette()
    check p.count == 8
    check p.hue(1).to_hex == "FF2B2B" and p.hue(8).to_hex == "F2F4FF"
    check p.hue(0) == OFF and p.hue(9) == OFF            # none / out of range: dark
    for i in 1 .. p.count: check p.hue(i) != OFF

  test "a shade: a color at a brightness":
    let p = default_palette()
    check shade(4).level == 100 and shade(4, 140).level == 100
    check shade(0).dark and shade(4, 0).dark and not shade(4, 1).dark
    check p.led_of(shade(1)) == p.hue(1).led_correct          # full: just the LED correction
    check p.led_of(shade(1, 0)) == OFF and p.led_of(shade(0)) == OFF
    let dim = p.led_of(shade(1, 10))
    check int(dim.r) in 20 .. 30                              # 10% of 255
    check dim.r < p.led_of(shade(1, 50)).r

  test "a very low brightness keeps its color (floor), except dark":
    let teal = parse_hex("00E0C0")
    let f = led_of(teal, 1)
    check f.r == 0 and f.g >= 1 and f.b >= 1                  # 1% of a teal stays teal
    check led_of(teal, 0) == OFF
    let faint = led_of(teal, 1).scale_brightness(70)            # through the global brightness too
    check faint.g >= 1 and faint.b >= 1 and faint.r == 0
    check led_of(teal, 1).scale_brightness(0) == OFF
    let purple = led_of(parse_hex("9B3CFF"), 1).scale_brightness(70)
    check purple.r >= 1 and purple.b >= 1 and purple.g == 0   # its minor green doesn't turn it gray

  test "a program color packs RGB and brightness; plain RGB is full":
    check pack_look(0xFF2B2B, 100) == 0xFF2B2B
    let v = pack_look(0xFF2B2B, 10)
    check look_rgb(v) == 0xFF2B2B and look_level(v) == 10
    check look_level(0x1FE04A) == 100 and look_level(0) == 100
    check look_text(v) == "FF2B2B/10" and look_text(0x1FE04A) == "1FE04A"
    check default_palette().look(shade(1, 10)) == v
    check led_of_look(v) == led_of(parse_hex("FF2B2B"), 10)

  test "level steps":
    check step_level(100, 1) == 100 and step_level(100, -1) == 90
    check step_level(10, -1) == 5 and step_level(1, -1) == 1
    check step_level(1, -1, lo = 0) == 0 and step_level(0, 1, lo = 0) == 1
    check step_level(12, 1) == 15 and step_level(12, -1) == 10

  test "hex round-trips":
    check parse_hex("FF7A00").to_hex == "FF7A00"
    check parse_hex("#1fe04a").to_hex == "1FE04A"

  test "only the last color goes, no other moving":
    var c = clovis_comet()
    let n = c.palette.count
    let first = c.palette.hue(1)
    check c.palette.append(c.palette.hue(n)) and c.palette.count == n + 1
    check c.palette.remove_last() and c.palette.count == n and c.palette.hue(1) == first

suite "midi encoding (SPEC §4a)":
  test "cc bytes":
    check cc(1, 5, 127).to_bytes == @[0xB0'u8, 5, 127]
    check cc(16, 10, 0).to_bytes == @[0xBF'u8, 10, 0]
  test "program change is 2 bytes":
    check program_change(1, 3).to_bytes == @[0xC0'u8, 3]
  test "data masked to 7 bits":
    check cc(1, 200, 200).to_bytes[2] == 72'u8  # 200 and 0x7F

suite "MIDI in, a byte at a time (models/midi's parser, every HAL's)":
  proc parsed(bytes: open_array[uint8]): seq[MidiIn] =
    var p: MidiParser
    for b in bytes:
      let m = p.feed(b)
      if m.kind != MI_NONE: result.add m
  proc msg(m: MidiMsg): MidiIn = MidiIn(kind: MI_MSG, msg: m)
  proc rt(b: uint8): MidiIn = MidiIn(kind: MI_REALTIME, realtime: b)

  test "channel messages, and running status":
    check parsed([0xB0'u8, 20, 127]) == @[msg(cc(1, 20, 127))]
    check parsed([0xB2'u8, 7, 100, 7, 101]) == @[msg(cc(3, 7, 100)), msg(cc(3, 7, 101))]
    check parsed([0xC4'u8, 3, 4]) == @[msg(program_change(5, 3)), msg(program_change(5, 4))]
    check parsed([0x91'u8, 60, 100, 60, 0]) == @[msg(note_on(2, 60, 100)), msg(note_off(2, 60))]  # velocity 0: off
    check parsed([0x80'u8, 60, 64]) == @[msg(note_off(1, 60, 64))]
    check parsed([0xEF'u8, 0, 0x40]) == @[MidiIn(kind: MI_BEND, msg: MidiMsg(channel: 16, data1: 0, data2: 0x40))]
    check parsed([0xB0'u8, 20, 0x90, 60, 100]) == @[msg(note_on(1, 60, 100))]   # a new status drops the half

  test "real-time bytes anywhere, leaving the message be; only the clock's are kept":
    check parsed([0xB0'u8, 0xF8, 20, 0xFA, 127, 0xFB, 0xFC]) ==
      @[rt(0xF8), rt(0xFA), msg(cc(1, 20, 127)), rt(0xFB), rt(0xFC)]
    check parsed([0xB0'u8, 20, 0xFE, 0xFF, 0xF9, 0xFD, 127, 21, 0xFE, 1]) == @[msg(cc(1, 20, 127)), msg(cc(1, 21, 1))]

  test "SysEx and system common end the running status; their data bytes go":
    check parsed([0xB0'u8, 20, 1, 0xF0, 0x7D, 1, 2, 0xF7, 3, 4, 0xB0, 5, 6]) == @[msg(cc(1, 20, 1)), msg(cc(1, 5, 6))]
    check parsed([0xF0'u8, 1, 0xF8, 2, 0xF7]) == @[rt(0xF8)]               # (a clock inside SysEx)
    check parsed([0xF0'u8, 1, 2, 0xC0, 9]) == @[msg(program_change(1, 9))]  # (SysEx cut short)
    check parsed([0x90'u8, 60, 100, 0xF2, 1, 2, 61, 100, 0xF6, 62, 1]) == @[msg(note_on(1, 60, 100))]

  test "stray data bytes, channel pressure and poly aftertouch are dropped":
    check parsed([5'u8, 6, 0xB0, 1, 2]) == @[msg(cc(1, 1, 2))]
    check parsed([0xD0'u8, 50, 51, 0xA0, 60, 70, 61, 71, 0xB0, 1, 2]) == @[msg(cc(1, 1, 2))]

  test "the HAL queues what it completes, by port; a bend only while the tuner wants them":
    var q: seq[HalMidiIn]
    var p: MidiParser
    for b in [0xE0'u8, 0, 64, 0xB0, 1, 2, 0xF8]: q.midi_byte(p, b, PORT_AIR, bends = false)
    check q == @[HalMidiIn(msg: cc(1, 1, 2), port: PORT_AIR), HalMidiIn(realtime: 0xF8, port: PORT_AIR)]
    q.set_len 0
    for b in [0xE0'u8, 0, 64]: q.midi_byte(p, b, PORT_USB, bends = true)
    check q == @[HalMidiIn(msg: MidiMsg(channel: 1, data1: 0, data2: 64), bend: true, port: PORT_USB)]

suite "USB-MIDI packets: the two ports by cable (usb_midi.nim)":
  proc back(ps: seq[UsbPacket], cable: int): seq[uint8] =
    var buf: array[3, uint8]
    for p in ps:
      let n = p.packet_bytes(buf, 0)
      if p.packet_cable == cable: result.add buf[0 ..< n]

  test "messages, SysEx of any length, real-time inside it: packets on the cable, and back":
    let pc = packets(1, [0x96'u8, 36, 4, 0xC2, 5, 0xF8])
    check pc == @[[0x19'u8, 0x96, 36, 4], [0x1C'u8, 0xC2, 5, 0], [0x1F'u8, 0xF8, 0, 0]]
    for n in 0 .. 7:                     # (ends of 1, 2 and 3 bytes)
      var sx = @[0xF0'u8]
      for k in 0 ..< n: sx.add uint8(k)
      sx.add 0xF7
      let ps = packets(1, sx)
      check ps.len == (sx.len + 2) div 3 and ps.back(1) == sx and ps.back(0).len == 0
      check (ps[^1][0] and 0x0F) == uint8(4 + (sx.len - 1) mod 3 + 1)
    let mixed = packets(0, [0xF0'u8, 1, 0xF8, 2, 3, 4, 0xF7, 0xB0, 7, 1, 8, 9])   # running status too
    check mixed.back(0).filter_it(it != 0xF8) == @[0xF0'u8, 1, 2, 3, 4, 0xF7, 0xB0, 7, 1, 0xB0, 8, 9]
    check mixed.back(0).count(0xF8) == 1   # (a packet of its own, where it lands)
    check packets(0, [5'u8, 0xF0, 1, 0x90, 1, 2]).back(0) == @[0xF0'u8, 1, 0x90, 1, 2]   # (a stray byte; a cut SysEx)

suite "the engine: MIDI out and the ready ping":
  test "a message goes where it says (a program's SEND_MIDI)":
    var eng = Engine.init(clovis_comet(), STD10)
    eng.send(cc(1, 2, 3))
    check eng.pending[^1].ports == {PORT_USB, PORT_AIR}
    eng.send(cc(1, 2, 3), OUT_USB)
    check eng.pending[^1].ports == {PORT_USB}
    eng.send(cc(1, 2, 3), OUT_CONTROLLERS)
    check eng.pending[^1].ports == {PORT_CTL, PORT_AIR}

  test "boot message: none by default, Clovis emits the CC119 resync ping":
    var e1 = Engine.init(default_config(10), STD10)
    let n1 = e1.pending.len
    e1.send_ready_ping()
    check e1.pending.len == n1                 # base config sends nothing
    var e2 = Engine.init(clovis_comet(), STD10)
    let n2 = e2.pending.len
    e2.send_ready_ping()
    check e2.pending.len == n2 + 1
    check e2.pending[^1].msg == cc(16, 119, 127)

suite "config JSON round-trip (M3, SPEC §3a)":
  test "system round-trips":
    var c = clovis_comet()
    c.system.thru_usb = true
    let s = system_to_json(c.system)
    let back = load_system(s)
    check back.name == FACTORY_RIG_NAME and back.name == "iCap'n"
    check back.thru_usb
    check "default_channel" notin s                 # every control has its own channel

  test "controls round-trip preserves a switch":
    let c = clovis_comet()
    let txt = controls_to_json(c)
    var c2 = default_config()
    load_controls(txt, c2)
    check c2.switches.len == 10
    check c2.switches[0].label == "VERB"
    check c2.switches[0].cc == 1'u8
    check c2.switches[7].label == "GTR"

  test "palette round-trips as RRGGBB":
    let c = clovis_comet()
    let txt = palette_to_json(c.palette)
    check txt.starts_with("""{"colors":["FF2000","0030FF",""")
    let p2 = load_palette(txt)
    check p2 == c.palette

  test "a switch off: the rig's brightness, off, its own, or another color":
    var s = default_switch(1)
    s.color = 3
    check s.on_shade == shade(3, 100)
    check s.off_shade(10) == shade(3, 10)       # the rig's
    check s.off_shade(25) == shade(3, 25)
    s.off_level = 0
    check s.off_shade(10).dark                  # off
    s.off_level = 40; s.off_color = 6; s.on_level = 70
    check s.off_shade(10) == shade(6, 40) and s.on_shade == shade(3, 70)

  test "swatches show the hue; the screen keeps a faint color visibly colored":
    let red = Color(r: 0xff, g: 0, b: 0)
    var p: Palette
    check p.append(red)
    check p.append(OFF)                       # a black slot
    check p.swatch_color(1) == red and p.swatch_edge(1) == red
    check p.swatch_color(2) == OFF and p.swatch_edge(2) == SWATCH_OFF_EDGE
    check p.swatch_color(3) == SWATCH_OFF_BG  # past the end
    let faint = p.screen_of(shade(1, 1))
    check faint.r >= 60 and faint.g == 0       # well above black, still red
    check p.screen_of(shade(1, 50)).r > faint.r
    check p.screen_of(shade(1, 90)).r < 255 and p.screen_of(shade(1)) == red
    check p.screen_of(shade(1, 0)) == OFF

  test "LED gamma correction pulls mid channels down, pins 0 and 255":
    # #00FF6B: blue 107 (42% linear) was driving the WS2812 far too bright; gamma
    # (v*v/255) brings it to ~44 while green/red endpoints stay put.
    let c = led_correct(Color(r: 0, g: 0xFF, b: 0x6B))
    check c.r == 0
    check c.g == 0xFF
    check int(c.b) in 18 .. 40                    # mid blue pulled well down (gamma + trim)
    check int(c.b) < 0x6B                          # a real cut
    check led_correct(Color(r: 0xFF, g: 0xFF, b: 0xFF)) == Color(r: 0xFF, g: 0xFF, b: 0xFF)
    check led_correct(OFF) == OFF
    # neutrals stay neutral: gray in -> equal-channel gray out (blue trim is a no-op)
    let gray = led_correct(Color(r: 0x80, g: 0x80, b: 0x80))
    check gray.r == gray.g and gray.g == gray.b

  test "a low brightness stays visible on the LED (no gamma crush)":
    let teal = Color(r: 0, g: 0xFF, b: 0x6B)
    check int(led_of(teal, 9).g) >= 15         # 9% of a bright hue stays clearly lit
    check led_of(Color(r: 0, g: 0xFF, b: 0), 100).g == 0xFF

  test "swatch blue-lift brightens mid blue (display only; LED untouched)":
    let teal = Color(r: 0, g: 0xFF, b: 0x6B)   # 107 of blue
    var p: Palette
    check p.append(teal)
    let s = p.swatch_color(1)
    check s.g == 0xFF
    check int(s.b) > 0x6B and int(s.b) < 255   # blue lifted up off the panel's weak zone
    check p.swatch_edge(1).b == s.b            # outline lifted the same way
    # the stored teal is unlifted
    check p.hue(1) == teal

  test "garbage config falls back to defaults, never raises":
    let s = load_system("{ not valid json ")
    check s.name == default_system().name

  test "json parser handles nested structures":
    let r = parse_json("""{"a":[1,2,{"b":true}],"c":"x"}""")
    check r.is_ok
    check r.value.get("a").items.len == 3

suite "board abstraction (M1, SPEC §2b)":
  test "STD10 is the 10-switch default with a display":
    check STD10.switch_count == 10
    check not STD10.is_headless
    check STD10.radio.present
    check STD10.radio.cs == 4 and STD10.radio.set_pin == 5

  test "DIY demo is headless":
    check DIY_DEMO.is_headless
    check DIY_DEMO.switch_count == 8

  test "board.json overrides switches":
    let b = load_board_override("""{"switches":[1,2,3]}""", STD10)
    check b.switches == @[1, 2, 3]

suite "UI navigation state machine (M3, SPEC §8-§9)":
  setup:
    var cfg = clovis_comet()
    var ui = Ui.init()

  test "hold on main enters setup after HOLD_MS":
    ui.begin_hold(0)
    check not ui.poll_hold(cfg, 500)        # before 1s (HOLD_MS)
    check ui.poll_hold(cfg, 1000)           # fires at 1s
    check ui.screen == SC_SETUP

  test "fire_hold does what a hold does, at once: setup from home, else back or cancel":
    ui.fire_hold(cfg)                        # home: setup
    check ui.screen == SC_SETUP and not ui.hold_active
    ui.push(SC_SYSTEM)
    ui.fire_hold(cfg)                        # back
    check ui.screen == SC_SETUP
    ui.push(SC_SYSTEM)
    ui.sel = ui.item_row(cfg, AC_SYS_CHARGE) # Charge battery: asks
    ui.click(cfg)
    check ui.screen == SC_CONFIRM
    let charging = cfg.system.battery_charging
    ui.fire_hold(cfg)                        # a confirm: canceled
    check ui.screen == SC_SYSTEM and cfg.system.battery_charging == charging
    ui.open_switch_editor(0)
    ui.sel = 0                               # Label: the keyboard
    ui.click(cfg)
    check ui.screen == SC_KEYBOARD
    ui.fire_hold(cfg)                        # canceled
    check ui.screen == SC_EDIT
    ui.sel = 2
    ui.click(cfg)
    check ui.editing                         # a value being changed
    ui.fire_hold(cfg)                        # stops changing: still here
    check ui.screen == SC_EDIT and not ui.editing
    ui.begin_hold(0)                         # a hold under way goes too
    ui.fire_hold(cfg)
    check not ui.hold_active and ui.screen == SC_SYSTEM

  test "Rig: the home screen's parts (switches, status, MIDI log)":
    ui.push(SC_RIG)
    let its = ui.items(cfg)
    let sw = ui.item_row(cfg, AC_RIG_SWITCHES)
    let st = ui.item_row(cfg, AC_RIG_STATUS)
    check its[sw].label == "Footswitches" and its[st].label == "Status" and its[st + 1].label == "MIDI log"
    ui.sel = sw                              # Switches: a toggle
    let before = cfg.system.switches
    ui.click(cfg)
    check cfg.system.switches != before
    ui.sel = st                              # Status: always, on change (the default), off
    check its[st].value == "on change"
    ui.click(cfg)
    ui.rotate(cfg, 1)
    check cfg.system.status == SS_OFF
    check ui.items(cfg)[st].value == "off"
    ui.rotate(cfg, 1)
    check cfg.system.status == SS_ALWAYS
    check ui.items(cfg)[st].value == "always"
    ui.rotate(cfg, -1)
    check cfg.system.status == SS_OFF
    ui.rotate(cfg, 2)
    check cfg.system.status == SS_CHANGES   # as the tests after this one expect

  test "value-edit a switch CC via rotate":
    ui.open_switch_editor(0)
    # items: Label, Mode, Channel, CC, Feedback, On color, Off color
    ui.sel = 3  # CC
    ui.click(cfg)              # enter value-edit
    check ui.editing
    let before = cfg.switches[0].cc
    ui.rotate(cfg, 1)
    check cfg.switches[0].cc == before + 1

  test "controls double-click opens the all-controls list; back remembers source":
    ui.push(SC_CONTROLS)
    ui.controls_click(0)                     # first click: pending single
    check ui.screen == SC_CONTROLS
    ui.controls_click(100)                   # second within CTRL_DBL_MS -> list
    check ui.screen == SC_CONTROL_LIST
    check ui.items(cfg).len == controls_count(cfg)
    ui.sel = cfg.switches.len                # the encoder row (after the switches)
    ui.click(cfg)
    check ui.screen == SC_EDIT
    check ui.edit_kind == EK_ENCODER
    ui.pop()                                 # Back -> the list (arrived via it)
    check ui.screen == SC_CONTROL_LIST
    ui.pop()                                 # Back -> Controls
    check ui.screen == SC_CONTROLS

  test "controls single-click opens the push editor after the double window":
    ui.push(SC_CONTROLS)
    ui.controls_click(0)
    ui.controls_poll(100, false)             # within the window: nothing yet
    check ui.screen == SC_CONTROLS
    ui.controls_poll(CTRL_DBL_MS, false)     # window elapsed + released -> push editor
    check ui.screen == SC_EDIT
    check ui.edit_kind == EK_PUSH

  test "controls: a held press never trips the single (hold-to-go-back safe)":
    ui.push(SC_CONTROLS)
    ui.controls_click(0)
    ui.controls_poll(CTRL_DBL_MS, true)      # window passed but still held -> no fire
    check ui.screen == SC_CONTROLS
    ui.controls_poll(CTRL_DBL_MS + 10, false)  # released -> now fires
    check ui.screen == SC_EDIT
    check ui.edit_kind == EK_PUSH

  test "controls: two press edges in one tick still open the list (alias-proof)":
    ui.push(SC_CONTROLS)
    ui.controls_click(50)
    ui.controls_click(50)                    # same timestamp (a fast double aliased to one tick)
    check ui.screen == SC_CONTROL_LIST

  test "controls list opens the selected switch's editor":
    ui.push(SC_CONTROLS)
    ui.open_control_list()
    ui.sel = 2                               # the third switch
    ui.click(cfg)
    check ui.screen == SC_EDIT
    check ui.edit_kind == EK_SWITCH
    check ui.edit_index == 2

  test "charge battery asks for NiMH confirm":
    ui.push(SC_SYSTEM)
    ui.sel = 1  # Charge battery (0 = the disabled "About" note)
    ui.click(cfg)
    check ui.screen == SC_CONFIRM and ui.confirm_sel == 1   # (No first)
    ui.confirm_sel = 0; ui.click(cfg)   # Yes
    check cfg.system.battery_charging

  test "factory reset restores defaults after confirm":
    ui.push(SC_SYSTEM)
    cfg.system.brightness = 5          # diverge from the shipped defaults
    cfg.switches[0].cc = 120
    ui.sel = 2                         # About, Charge battery, [Factory reset], Hardware probe
    ui.click(cfg)
    check ui.screen == SC_CONFIRM and ui.confirm_sel == 1   # (No first)
    ui.confirm_sel = 0; ui.click(cfg)  # Yes
    check cfg.system.brightness == factory_rig().system.brightness
    check cfg.switches[0].cc == factory_rig().switches[0].cc
    check ui.screen == SC_MAIN

  test "extra-message editor: disabled by default, type cycle creates/clears":
    ui.open_switch_editor(0)
    # switch items: Label, Mode, Channel, CC, On value, Off value, Extra message, Feedback, On/Off color
    ui.sel = 6                         # "Extra message"
    ui.click(cfg)                      # open the editor
    check ui.screen == SC_CUSTOM
    # starts disabled: only the Type row, no extra message stored
    check ui.items(cfg).len == 1
    check cfg.switches[0].on_messages.len == 0
    # Type: Disabled -> CC -> Program -> Note
    ui.sel = 0
    ui.click(cfg)                      # enter edit
    ui.rotate(cfg, 1)                  # -> CC (message created)
    check cfg.switches[0].on_messages.len == 1
    ui.rotate(cfg, 1)                  # -> Program
    ui.rotate(cfg, 1)                  # -> Note
    ui.click(cfg)                      # exit edit
    check cfg.switches[0].on_messages[0].kind == MIDI_NOTE_ON
    # off auto-derived as a matching note-off
    check cfg.switches[0].off_messages.len == 1
    check cfg.switches[0].off_messages[0].kind == MIDI_NOTE_OFF
    check cfg.switches[0].off_messages[0].data1 == cfg.switches[0].on_messages[0].data1
    # Type -> Disabled (Note +1 wraps) clears the message
    ui.sel = 0; ui.click(cfg); ui.rotate(cfg, 1); ui.click(cfg)
    check cfg.switches[0].on_messages.len == 0

  test "CC Channel disabled hides the CC row and relabels the message":
    cfg.switches[0].channel = 16
    cfg.switches[0].cc_enabled = true
    ui.open_switch_editor(0)
    # items: Label, Mode, CC Channel(2), CC(3), On value, Off value, Extra message(6), ...
    check ui.items(cfg)[2].label == "CC Channel"
    check ui.items(cfg)[6].label == "Extra message"
    ui.sel = 2                         # CC Channel
    ui.click(cfg)                      # enter edit
    ui.rotate(cfg, 1)                  # ch16 -> disabled
    check not cfg.switches[0].cc_enabled
    ui.click(cfg)                      # exit edit
    check ui.items(cfg)[2].value == "disabled"
    # CC row is gone; the message row moves up to index 3 and relabels
    check ui.items(cfg)[3].label == "Custom message"
    # re-enable with a down-tick: disabled -> ch16
    ui.sel = 2; ui.click(cfg); ui.rotate(cfg, -1); ui.click(cfg)
    check cfg.switches[0].cc_enabled
    check int(cfg.switches[0].channel) == 16
    check ui.items(cfg)[6].label == "Extra message"

  test "a label: up to the board's characters, empty shows the number":
    cfg.switches[0].label = ""
    ui.open_switch_editor(0)
    check ui.items(cfg)[0].value == "none"
    ui.sel = 0                         # Label
    ui.click(cfg)
    check ui.screen == SC_KEYBOARD and ui.kbd.label
    for k in ["D", "R", "V", "X", "Y"]:
      ui.kbd.sel = ui.kbd_keys().find(k)
      ui.click(cfg)
    ui.kbd.sel = ui.kbd_keys().find("DONE")
    ui.click(cfg)
    check cfg.switches[0].label == "DRVX"          # the board's 4 characters
    check ui.items(cfg)[0].value == "DRVX"
    var wide = Ui.init(label_chars = 6)            # a board that fits more
    cfg.switches[1].label = ""
    wide.open_switch_editor(1)
    wide.sel = 0
    wide.click(cfg)
    for k in ["D", "R", "V", "X", "Y", "Z", "Q"]:
      wide.kbd.sel = wide.kbd_keys().find(k)
      wide.click(cfg)
    wide.kbd.sel = wide.kbd_keys().find("DONE")
    wide.click(cfg)
    check cfg.switches[1].label == "DRVXYZ"

  test "an advanced switch shows only its label and Make standard":
    cfg.switches[2].advanced = true
    cfg.switches[2].label = "SCN"
    ui.open_switch_editor(2)
    let its = ui.items(cfg)
    check its.len == 4                 # Label, two notes, Make standard
    check its[^1].act == AC_MAKE_STANDARD
    for it in its: check it.act != AC_SW_MODE
    ui.sel = 3
    ui.click(cfg)
    check ui.screen == SC_CONFIRM
    ui.confirm_sel = 1                 # No: nothing changes
    ui.click(cfg)
    check cfg.switches[2].advanced
    ui.sel = 3; ui.click(cfg)
    ui.confirm_sel = 0                 # Yes
    ui.click(cfg)
    check not cfg.switches[2].advanced
    check cfg.switches[2].label == "SCN"
    check cfg.switches[2].send_mode == SEND_MOMENTARY
    check ui.items(cfg).len > 4        # the full settings again

  test "a standard switch a rules program uses says who":
    cfg.switches[2].label = "BOTH"
    cfg.switches[3].label = ""         # no label: its number
    ui.bridged = 0b10
    ui.links[1] = 0b100 or (1'u32 shl LINK_ENCODER) or 0b1000
    ui.open_switch_editor(1)
    check ui.items(cfg)[1].label == "Used by BOTH, Footswitch 4, Encoder"   # by label, else by number
    ui.links[1] = 0                    # only a global MIDI handler
    check ui.items(cfg)[1].label == "Used by a MIDI rule"
    ui.open_switch_editor(0)
    check ui.items(cfg)[1].label == "Mode"

  test "disabling a switch an advanced one uses asks first, and No undoes it":
    cfg.switches[3].label = "MIR"
    ui.bridged = 0b1
    ui.links[0] = 0b1000
    ui.open_switch_editor(0)
    cfg.switches[0].send_mode = SEND_TOGGLE
    ui.sel = 2                         # Mode (under the "Used by" note)
    ui.click(cfg)
    ui.rotate(cfg, 1)                  # toggle -> pad
    ui.rotate(cfg, 1)                  # -> disabled
    ui.click(cfg)
    check ui.screen == SC_CONFIRM
    check ui.confirm.msg == "Keep it disabled?"
    check ui.confirm.detail.starts_with("MIR uses this switch")
    ui.confirm_sel = 1                 # No
    ui.click(cfg)
    check cfg.switches[0].send_mode == SEND_TOGGLE
    ui.sel = 2; ui.click(cfg); ui.rotate(cfg, 1); ui.click(cfg)   # toggle -> pad, Yes
    check ui.screen == SC_CONFIRM
    ui.click(cfg)
    check cfg.switches[0].send_mode == SEND_PAD
    ui.bridged = 0                     # nobody uses switch 2: no question
    ui.open_switch_editor(1)
    ui.sel = 1; ui.click(cfg); ui.rotate(cfg, -1); ui.click(cfg)
    check ui.screen == SC_EDIT

  test "Make standard names the controls that depend on it":
    cfg.switches[2].advanced = true
    cfg.switches[4].label = "MIR"
    ui.links[2] = 0b10000
    ui.open_switch_editor(2)
    ui.sel = 3; ui.click(cfg)
    check ui.screen == SC_CONFIRM
    check "MIR depends on it" in ui.confirm.detail

  test "boot message editor (Rig) edits system.boot_message":
    # cfg starts as Clovis -> boot message is the CC119 ping
    ui.push(SC_RIG)
    let at = ui.item_row(cfg, AC_RIG_BOOTMSG)
    check ui.items(cfg)[at].label == "Boot message"
    ui.sel = at
    ui.click(cfg)
    check ui.screen == SC_CUSTOM
    check ui.msg_target == MT_BOOT
    check cfg.system.boot_message.len == 1
    # Type: CC(1) -> Disabled(0) with a down-tick clears it
    ui.sel = 0; ui.click(cfg); ui.rotate(cfg, -1); ui.click(cfg)
    check cfg.system.boot_message.len == 0
    # ...and back on: Disabled -> CC re-seeds the resync ping
    ui.sel = 0; ui.click(cfg); ui.rotate(cfg, 1); ui.click(cfg)
    check cfg.system.boot_message.len == 1
    check cfg.system.boot_message[0] == cc(16, 119, 127)

  test "New rig asks, then core0 makes the factory rig take this one's place":
    cfg.system.name = "Mine"
    ui.push(SC_RIG)
    ui.sel = ui.item_row(cfg, AC_RIG_NEW)
    ui.click(cfg)
    check ui.screen == SC_CONFIRM      # it replaces the rig: asks first
    ui.confirm_sel = 0          # (No is chosen first)
    ui.click(cfg)                      # Yes
    check ui.screen == SC_MAIN
    check ui.rig_request == RQ_NEW and cfg.system.name == "Mine"   # (core0's: its config comes back)
    ui.rig_request = RQ_NONE

  test "palette grid: + tile appends a color":
    ui.push(SC_PALETTE)
    let n = cfg.palette.count
    ui.sel = n                 # the + tile
    ui.click(cfg)
    check cfg.palette.count == n + 1
    check ui.screen == SC_COLOR_DETAIL

suite "config persistence (SPEC §3)":
  test "a config's fingerprint changes as `==` says it does (what's saved, what core1 sent)":
    var a = factory_rig()
    a.advanced_src = "{\"icapn\": 1}"
    var b = a                                       # a copy: the same source, shared
    var c = factory_rig()
    c.advanced_src = "{\"icapn\": 1}"            # the same text, another copy of it
    check a.fingerprint == b.fingerprint and a.fingerprint == c.fingerprint
    b.switches[2].color = 9
    check a.fingerprint != b.fingerprint
    c.advanced_src = "{\"icapn\": 2}"
    check a.fingerprint != c.fingerprint
    var w = a
    w.withhold()                                    # core1's stand-in isn't the text
    check w.fingerprint != a.fingerprint and (w == a) == (w.fingerprint == a.fingerprint)
  test "blob round-trips system + controls + palette":
    var c = clovis_comet()
    c.system.brightness = 35
    c.system.switches = false
    c.system.status = SS_CHANGES
    c.system.encoder_use = EU_PAGE
    c.switches[0].cc = 99
    c.switches[2].label = "ZAP"
    c.palette.colors[3] = parse_hex("123456")
    c.system.off_level = 25
    c.switches[1].off_level = 0
    c.switches[2].off_color = 5
    c.switches[2].on_level = 60
    var back = default_config()
    load_config_blob(config_blob(c), back)
    check back.system.brightness == 35
    check back.system.switches == false
    check back.system.status == SS_CHANGES
    check back.system.encoder_use == EU_PAGE
    check back.switches[0].cc == 99
    check back.switches[2].label == "ZAP"
    check back.palette == c.palette
    check back.system.off_level == 25
    check back.switches == c.switches               # colors, lit and off

  test "advanced controls, labels and the advanced source round-trip":
    var c = default_config()
    c.switches[0].label = "DRV"
    c.switches[2].advanced = true
    c.switches[2].label = "SCN"
    c.switches[2].cc = 77                  # not kept: an advanced switch's rest is unused
    c.encoder.advanced = true
    c.expression[1].advanced = true
    c.advanced_src = "\x00{\"controls\":[]}\xFF\x00binary"
    let blob = config_blob(c)
    check config_blob_valid(blob)
    var back = default_config()
    load_config_blob(blob, back)
    check back.switches[0].label == "DRV"
    check not back.switches[0].advanced
    check back.switches[2].advanced
    check back.switches[2].label == "SCN"
    check back.switches[2].cc == default_config().switches[2].cc
    check back.encoder.advanced and back.expression[1].advanced
    check not back.expression[0].advanced
    check back.advanced_src == c.advanced_src

  test "a config without the advanced source loads with none":
    var c = default_config()
    var back = default_config()
    back.advanced_src = "stale"
    load_config_blob(config_blob(c), back)
    check back.advanced_src == ""
    check config_blob_valid(config_blob(c))
    check not config_blob_valid(config_blob(c) & "0002{}0002{}")   # too many sections

  test "an upload's blob loads in place as a kept one does":
    # (take_config_blob moves the source out of the upload; the heap is small)
    var c = default_config()
    c.switches[1].label = "BST"
    c.switches[3].advanced = true
    c.advanced_src = "\x00{\"gear\":{}}" & repeat('x', 3000)
    let blob = config_blob(c)
    var kept, taken = default_config()
    load_config_blob(blob, kept)
    take_config_blob(blob, taken)
    check taken == kept
    check taken.advanced_src == c.advanced_src
    var none = default_config()
    none.advanced_src = "stale"
    take_config_blob(config_blob(default_config()), none)
    check none.advanced_src == ""
    check not config_blob_valid("0003{}")            # framing past the end
    check not config_blob_valid("00g2{}0002{}0002{}")   # not hex

  test "a config's copies share the advanced source; a new one is its own":
    var a = default_config()
    a.advanced_src = "one"
    var b = a
    check b == a and b.advanced_src == "one"
    b.advanced_src = "two"
    check a.advanced_src == "one" and b != a
    b.advanced_src = "one"                # equal by content, not by copy
    check b == a

  test "JSON parses from a window of a larger text":
    let text = "xx{\"a\": [1, \"b\\u0041\", true, null]}yy"
    let v = parse_json(text.to_open_array(2, text.len - 3))
    check v.is_ok
    check v.value.get("a").items.len == 4
    check v.value.get("a").items[1].sval == "bA"
    check parse_json(text).is_err           # (the whole text isn't JSON)

  test "flash save/load round-trips through the HAL":
    var hal = Hal.init(STD10)
    hal.flash_clear()
    check hal.flash_load() == ""          # empty flash => preset fallback
    var c = clovis_comet()
    c.system.brightness = 22
    c.switches[1].label = "ZAP"
    hal.flash_save(config_blob(c))
    var back = default_config()
    load_config_blob(hal.flash_load(), back)
    check back.system.brightness == 22
    check back.switches[1].label == "ZAP"
    hal.flash_clear()                     # don't leak into other tests

suite "hardware probe (SPEC §12b)":
  test "board_to_json round-trips through load_board_override":
    var base: Board                       # blank base proves the json carries the data
    base.name = "blank"
    let b2 = load_board_override(board_to_json(STD10), base)
    check b2.name == STD10.name
    check b2.switches == STD10.switches
    check b2.leds.pin == STD10.leds.pin
    check b2.leds.per_switch == STD10.leds.per_switch
    check b2.display.present == STD10.display.present
    check b2.display.width == STD10.display.width
    check b2.battery_adc == STD10.battery_adc

  test "probe_report includes the board summary and candidate json":
    let r = probe_report(STD10)
    check "iCap'n hardware probe" in r
    check STD10.name in r
    check "switches:" in r
    check "board.json" in r

suite "hold ring":
  test "progress runs over the visible part of the hold only":
    var ui = Ui.init()          # starts on the main screen
    ui.begin_hold(1000)
    check not ui.hold_ring_visible(1000 + HOLD_SHOW_DELAY.uint32 - 1)
    check ui.hold_ring_visible(1000 + HOLD_SHOW_DELAY.uint32)
    check ui.hold_percent(1000 + HOLD_SHOW_DELAY.uint32) == 0
    check ui.hold_percent(1000 + HOLD_MS.uint32) == 100
    let mid = 1000'u32 + uint32((HOLD_SHOW_DELAY + HOLD_MS) div 2)
    check ui.hold_percent(mid) == 50

suite "event log scroll":
  proc filled(n: int): EventLog =
    for i in 1 .. n: result.push(EV_MIDI_OUT, cc(1, uint8(i mod 128), 0))

  test "keeps the last EVENT_LOG_CAP entries":
    let n = EVENT_LOG_CAP + 150
    let log = filled(n)
    check log.len == EVENT_LOG_CAP
    check log.oldest_write == 151'u32
    let w = log.window(log.writes, 3)
    check w[0].text == "CC" & $((n - 2) mod 128) & "=0"
    check w[2].text == "CC" & $(n mod 128) & "=0"

  test "scrolling back holds its spot while incoming MIDI arrives":
    var log = filled(30)
    var ui = Ui.init()
    ui.sync_log(log)
    ui.scroll_log(log, 8, -5)
    check not ui.log_follow
    check ui.log_view_bottom(log, 8) == 25
    log.push(EV_MIDI_IN, cc(1, 1, 127))
    ui.sync_log(log)
    check ui.log_view_bottom(log, 8) == 25        # incoming doesn't move it
    check not ui.log_follow

  test "can't scroll past either end; reaching the bottom follows again":
    var log = filled(30)
    var ui = Ui.init()
    ui.scroll_log(log, 8, -100)
    check ui.log_view_bottom(log, 8) == 8         # screen stays full
    ui.scroll_log(log, 8, 100)
    check ui.log_follow
    log.push(EV_MIDI_IN, cc(1, 2, 0))
    check ui.log_view_bottom(log, 8) == log.writes # following: auto-scrolls

  test "a local action snaps back to the bottom":
    var log = filled(30)
    var ui = Ui.init()
    ui.sync_log(log)
    ui.scroll_log(log, 8, -10)
    log.push(EV_MIDI_OUT, cc(1, 80, 127))
    ui.sync_log(log)
    check ui.log_follow
    check ui.log_view_bottom(log, 8) == log.writes

  test "short log doesn't scroll":
    let log = filled(5)
    var ui = Ui.init()
    ui.scroll_log(log, 8, -3)
    check ui.log_follow

suite "radio settings":
  test "default off, ID 8; round-trip; out-of-range clamps":
    var s = default_system()
    check not s.radio_on and s.radio_id == 8
    s.radio_on = true
    s.radio_id = 42
    let back = load_system(system_to_json(s))
    check back.radio_on and back.radio_id == 42
    check load_system("""{"radio_id": 999}""").radio_id == 255
    check not load_system("{}").radio_on

  test "applied at boot and logged":
    var on = default_config()
    on.system.radio_on = true                  # (off by default)
    var app = booted(STD10, on)
    check app.hal.radio_on and app.hal.radio_id == 8
    var found = false
    for e in app.engine.log:
      if e.kind == EV_RADIO: found = e.text == "radio ID 8 ok"
    check found

suite "encoder scrolls setting":
  test "the setting round-trips":
    var s = default_system()
    s.encoder_use = EU_LOG
    check load_system(system_to_json(s)).encoder_use == EU_LOG

  test "it's in Rig and cycles brightness -> log -> MIDI":
    var cfg = default_config()
    check cfg.system.encoder_use == EU_LOG       # the default
    cfg.system.encoder_use = EU_BRIGHTNESS
    var ui = Ui.init()
    ui.push(SC_RIG)
    let its = ui.items(cfg)
    var idx = -1
    for i, it in its:
      if it.act == AC_RIG_ENC_USE: idx = i
    check idx >= 0
    check its[idx].label == "Encoder"
    ui.sel = idx
    ui.click(cfg)                 # enter value edit
    ui.rotate(cfg, 1)
    check cfg.system.encoder_use == EU_LOG
    ui.rotate(cfg, 1)
    check cfg.system.encoder_use == EU_MIDI

suite "log MIDI setting":
  proc kinds(e: Engine): seq[EventKind] =
    for x in e.log.items: result.add x.kind

  test "incoming only: switch MIDI isn't logged but still snaps the log":
    var cfg = default_config(10)
    cfg.system.log_midi = LM_IN
    var eng = Engine.init(cfg, STD10)
    var ui = Ui.init()
    for i in 1 .. 20: eng.on_midi_in(cc(1, uint8(i), 1))
    ui.sync_log(eng.log)
    ui.scroll_log(eng.log, 8, -4)
    check not ui.log_follow
    eng.send(cc(1, 1, 127))
    check EV_MIDI_OUT notin eng.kinds
    ui.sync_log(eng.log)
    check ui.log_follow

  test "outgoing only: incoming isn't logged":
    var cfg = default_config(10)
    cfg.system.log_midi = LM_OUT
    var eng = Engine.init(cfg, STD10)
    eng.on_midi_in(cc(1, 5, 127))
    eng.send(cc(1, 1, 127))
    check EV_MIDI_IN notin eng.kinds
    check EV_MIDI_OUT in eng.kinds

  test "USB thru echo doesn't snap a scrolled-back log":
    var cfg = default_config(10)
    cfg.system.thru_usb = true
    var eng = Engine.init(cfg, STD10)
    var ui = Ui.init()
    for i in 1 .. 20: eng.on_midi_in(cc(1, uint8(i), 1))
    ui.sync_log(eng.log)
    ui.scroll_log(eng.log, 8, -4)
    eng.on_midi_in(cc(1, 99, 1))
    ui.sync_log(eng.log)
    check not ui.log_follow
    check eng.pending.len > 0              # the echo still goes out

  test "USB thru: none in gear mode (the device's own MIDI back to it)":
    var cfg = default_config(10)
    cfg.system.thru_usb = true
    var eng = Engine.init(cfg, STD10)
    eng.on_midi_in(cc(1, 7, 64), PORT_USB, usb_gear = true)
    check eng.pending.len == 0
    eng.on_midi_in(cc(1, 7, 64), PORT_USB)
    check eng.pending.len == 1

  test "DIN thru: DIN (and the radio) to USB, USB to DIN; off: nothing":
    var cfg = default_config(10)
    var eng = Engine.init(cfg, STD10)
    eng.on_midi_in(cc(1, 7, 64), PORT_AIR)
    eng.on_midi_in(cc(1, 7, 64), PORT_USB)
    check eng.pending.len == 0
    cfg.system.thru_din = true
    eng = Engine.init(cfg, STD10)
    eng.on_midi_in(cc(1, 7, 64), PORT_DIN)
    eng.on_midi_in(cc(1, 7, 65), PORT_AIR)
    eng.on_midi_in(cc(1, 7, 66), PORT_USB, usb_gear = true)
    check eng.pending.len == 3
    check eng.pending[0].ports == {PORT_USB}
    check eng.pending[1].ports == {PORT_USB}
    check eng.pending[2].ports == {PORT_AIR, PORT_DIN}

  test "STD10: its DIN jacks are the radio's UART":
    check STD10.din.present
    check STD10.din_shares_radio
    check not DIY_DEMO.din_shares_radio

  test "the MIDI log setting round-trips":
    var s = default_system()
    s.log_midi = LM_IN
    check load_system(system_to_json(s)).log_midi == LM_IN

  test "Rig's MIDI log row cycles received -> sent -> both -> off":
    var cfg = default_config()
    var ui = Ui.init()
    ui.push(SC_RIG)
    let its = ui.items(cfg)
    let at = ui.item_row(cfg, AC_RIG_LOG)
    check its[at].label == "MIDI log" and its[at].value == "both"
    ui.sel = at
    ui.click(cfg)
    ui.rotate(cfg, 1)
    check cfg.system.log_midi == LM_NONE
    ui.rotate(cfg, 1)
    check cfg.system.log_midi == LM_IN

suite "log contents":
  test "note names, middle C = C3":
    check note_on(1, 60, 100).short_token == "C3=100"
    check note_on(1, 61, 0).short_token == "C#3 off"
    check note_off(1, 0).short_token == "C-2 off"
    check note_on(1, 127, 127).short_token == "G8=127"

  test "timestamps: mm:ss since boot, wrapping after 99:59":
    check stamp_text(0) == "00:00"
    check stamp_text(61_999) == "01:01"
    check stamp_text(5_999_999) == "99:59"
    check stamp_text(6_000_000) == "00:00"
    check stamp_text(6_065_000) == "01:05"

  test "ready is logged first":
    var cfg = clovis_comet()          # has a boot message
    var eng = Engine.init(cfg, STD10)
    eng.send_ready_ping()
    var first = ""
    for e in eng.log.items:
      first = e.text
      break
    check first == "ready  iCap'n v1"

suite "log scroll acceleration":
  test "clicking around stays one line per detent":
    var ui = Ui.init()
    var t = 1000'u32
    for i in 1 .. 40:
      t += 60                                      # just slower than "fast"
      check ui.scroll_step(t, -1, 8) == 1
    t += 500                                       # then a brisk short flick:
    check ui.scroll_step(t, -1, 8) == 1            # SCROLL_RAMP detents in all
    for i in 2 .. SCROLL_RAMP:
      t += 20
      check ui.scroll_step(t, -1, 8) == 1

  test "a sustained spin ramps 1 -> 2 -> 4 -> a page, capped at a page":
    var ui = Ui.init()
    var t = 1000'u32
    var got: seq[int]
    for i in 1 .. 40:
      t += 20
      got.add ui.scroll_step(t, -1, 12)
    check got[0 ..< 8] == @[1, 1, 1, 1, 1, 1, 1, 1]
    check got[8 ..< 16] == @[2, 2, 2, 2, 2, 2, 2, 2]
    check got[16 ..< 24] == @[4, 4, 4, 4, 4, 4, 4, 4]
    check got[24 .. ^1].all_it(it == 12)

  test "a pause or a reversal drops back to one line":
    var ui = Ui.init()
    var t = 1000'u32
    for i in 1 .. 30: t += 20; discard ui.scroll_step(t, 1, 8)
    check ui.scroll_step(t + 20, 1, 8) == 8
    check ui.scroll_step(t + 200, 1, 8) == 1      # paused
    for i in 1 .. 30: t += 20; discard ui.scroll_step(t + 200, 1, 8)
    check ui.scroll_step(t + 220, -1, 8) == 1     # reversed

suite "New rig is the factory rig; the pedal's own settings stay":
  test "New rig replaces the rig, not the pedal's own":
    var cfg = default_config()
    cfg.system.brightness = 35                           # the pedal's own
    cfg.system.battery_charging = true
    cfg.system.thru_usb = true
    cfg.system.radio_id = 3
    cfg.system.usb_role = UR_GEAR
    cfg.expression[0].cal_min = 9
    cfg.expression[0].cal_max = 101
    cfg.system.rig_id = "abc"                            # (the sync bookkeeping)
    cfg.system.rig_version = 7
    cfg.system.encoder_use = EU_MIDI                     # the rig's
    cfg.system.log_midi = LM_IN
    cfg.system.status = SS_OFF
    cfg.system.switches = false
    new_rig(cfg)
    check cfg.switches[0].label == "" and cfg.switches[0].cc == 20    # the rig changed: the plain one
    check cfg.system.name == FACTORY_RIG_NAME
    check cfg.system.boot_message.len == 0
    check cfg.system.off_level == default_system().off_level
    check cfg.system.encoder_use == default_system().encoder_use
    check cfg.system.log_midi == LM_BOTH and cfg.system.status == default_system().status and cfg.system.switches
    check same_rig(cfg, factory_rig())
    check cfg.system.brightness == 35                    # the pedal's own kept
    check cfg.system.battery_charging
    check cfg.system.thru_usb and cfg.system.radio_id == 3 and cfg.system.usb_role == UR_GEAR
    check cfg.expression[0].cal_min == 9 and cfg.expression[0].cal_max == 101
    check cfg.system.rig_id == "abc" and cfg.system.rig_version == 7

suite "the large status":
  test "one line if it fits; else the page, then the groups, apart at the separators":
    let w = proc (s: string): int = 15 * s.len         # 15 px a character
    check status_lines("Main\nVerse", 225, w) == "Main / Verse"
    check status_lines("Effects\nChorus", 225, w) == "Effects\nChorus"
    check status_lines("Effects\nVerse / Solo / Outro", 225, w) == "Effects\nVerse / Solo\nOutro"
    check status_lines("Verse / Chorus / Solo", 225, w) == "Verse / Chorus\nSolo"
    check status_lines("Delay Mix 64", 225, w) == "Delay Mix 64"

  test "the largest font that fits in three lines between the switch rows":
    let m = proc (s: string, px: int): int = s.len * px * 6 div 10   # ~0.6 em a character
    check fit_status("Main\nVerse", 224, 138, m) == ("Main\nVerse", 40)     # two lines at 40
    check fit_status("Delay Mix 64", 224, 138, m).px == 40               # 288 px: wraps to two
    check fit_status("Effects\nVerse / Solo / Outro", 224, 138, m).px == 28  # four at 40
    check fit_status("Effects\nVerse / Solo / Outro", 224, 300, m).px == 28  # three lines at most
    check fit_status("Effects\nVerse", 224, 60, m).px == 28             # two at 40 is too tall
    # wrapped at its words, not its width: at 40 "TH-U Guitar" (264 px) is wider than the room,
    # so four lines ("TH-U" / "Guitar" / "Muff" / "Level 14"), though 600 px over 224 makes three
    check fit_status("TH-U Guitar Muff Level 14", 224, 138, m).px == 28

suite "a long rig name":
  test "on one line: cut between characters, ending in ...":
    let w = proc (s: string): int = 10 * s.len         # 10 px a character
    check cut_to("Band rig", 100, w) == "Band rig"
    check cut_to("A very long rig name indeed", 100, w) == "A very..."   # (the space before the dots goes)
    check cut_to("Overdrive", 50, w) == "Ov..."
    check cut_to("Overdrive", 20, w) == "..."
    check cut_to("Caf\xC3\xA9 du monde", 70, w) == "Caf..."            # never half a character
    check cut_to("", 10, w) == ""
  test "a confirm quotes at most QUOTED_NAME_MAX characters of it":
    check quoted_label("Band rig") == "Band rig" and quoted_label("") == "No name"
    let long = "A rig whose name runs on and on past the screen"
    check quoted_label(long) == long[0 ..< QUOTED_NAME_MAX].strip(leading = false) & "..."

suite "set on the pedal, read into the editor, sent back unchanged":
  ## Each menu action, then `merge` (pedal -> document) and `split` (document
  ## -> pedal): the same controls, nothing advanced, and nothing in a
  ## control's `pedal` field but what the editor can't model yet.
  proc row_of(ui: Ui, cfg: Config, act: ItemAct): int =
    for i, it in ui.items(cfg):
      if it.act == act: return i
    -1

  proc set_row(ui: var Ui, cfg: var Config, act: ItemAct, steps: int) =
    let i = ui.row_of(cfg, act)
    check i >= 0
    if i < 0: return
    ui.sel = i
    ui.click(cfg)
    for _ in 1 .. abs(steps): ui.rotate(cfg, (if steps < 0: -1 else: 1))
    if ui.editing: ui.click(cfg)
    if ui.screen == SC_CONFIRM: (ui.confirm_sel = 0; ui.click(cfg))   # Yes

  proc pedal_keys(doc: JsonNode): seq[string] =
    for c in std_json.items(doc["controls"]):
      if std_json.has_key(c, "pedal"):
        for k, _ in std_json.pairs(c["pedal"]):
          result.add std_json.get_str(c["kind"]) & " " & k

  proc round_trips(cfg: Config, allowed: open_array[string] = []): bool =
    let ctl = controls_to_json(cfg)
    let sys = std_json.parse_json(system_to_json(cfg.system))
    let doc = document.merge(ctl, nil, sys, std_json.parse_json(palette_to_json(cfg.palette))).doc   # (its colors are the palette's)
    let sp = document.split(doc, std_json.parse_json(ctl))
    var back = cfg
    load_controls(sp.controls, back)
    back.system = load_system(std_json.`$`(document.system_for(sys, doc, sp)))
    result = controls_to_json(back) == ctl and sp.advanced.len == 0 and
             back.system.boot_message == load_system(system_to_json(cfg.system)).boot_message and
             back.system.off_level == cfg.system.off_level
    for k in doc.pedal_keys:
      if k notin allowed: result = false
    if not result:
      echo "  ", ctl, "\n  ", controls_to_json(back), "\n  ", sp.advanced, " ", doc.pedal_keys

  setup:
    var cfg = clovis_comet()
    var ui = Ui.init()

  test "the factory rig":
    check round_trips(cfg)
    check round_trips(default_config())

  test "a switch: mode, CC channel, CC, on and off values":
    ui.open_switch_editor(0)
    for _ in 1 .. 5:                                     # pad (its own), disabled, tuner, tap tempo, momentary
      ui.set_row(cfg, AC_SW_MODE, 1)
      if cfg.switches[0].send_mode != SEND_PAD:
        check round_trips(cfg)
      if cfg.switches[0].send_mode == SEND_TAP:            # blinking with the tempo, or not
        check cfg.switches[0].tempo_light
        ui.set_row(cfg, AC_SW_TEMPO_LIGHT, 0)
        check not cfg.switches[0].tempo_light and round_trips(cfg)
    ui.set_row(cfg, AC_SW_MODE, 1)
    check cfg.switches[0].send_mode == SEND_TOGGLE
    ui.set_row(cfg, AC_SW_CHANNEL, 3)
    check round_trips(cfg)
    ui.set_row(cfg, AC_SW_CC, 5)
    check round_trips(cfg)
    ui.set_row(cfg, AC_SW_ON_VALUE, -27)
    ui.set_row(cfg, AC_SW_OFF_VALUE, 9)
    check cfg.switches[0].on_value == 100 and cfg.switches[0].off_value == 9
    check round_trips(cfg)
    ui.set_row(cfg, AC_SW_CHANNEL, 16 - int(cfg.switches[0].channel) + 1)   # off
    check not cfg.switches[0].cc_enabled
    check round_trips(cfg)

  test "a switch in pad mode keeps its pad in `pedal` (until 30)":
    cfg.switches[0].send_mode = SEND_PAD
    cfg.switches[0].pad = pad_addr(true, 3)
    check round_trips(cfg, ["switch send_mode", "switch channel", "switch pad"])

  test "a switch's feedback: auto, MIDI, off":
    ui.open_switch_editor(1)
    for _ in 1 .. 3:
      ui.set_row(cfg, AC_SW_FEEDBACK, 1)
      check round_trips(cfg)
    cfg.switches[1].color = 6
    check round_trips(cfg)

  test "a switch's color, lit and off":
    ui.open_switch_editor(0)
    check ui.row_of(cfg, AC_SW_OFF_COLOR) >= 0
    ui.sel = ui.row_of(cfg, AC_SW_COLOR)
    ui.click(cfg)
    check ui.screen == SC_COLOR_PICK
    ui.rotate(cfg, 3)
    ui.click(cfg)
    check cfg.switches[0].color == 6                # VERB was 3
    check round_trips(cfg)
    ui.set_row(cfg, AC_SW_ON_LEVEL, -2)
    check cfg.switches[0].on_level == 80
    check round_trips(cfg)
    check cfg.switches[0].off_level == -1          # the rig's
    ui.set_row(cfg, AC_SW_OFF_LEVEL, 1)
    check cfg.switches[0].off_level == 0           # off
    check ui.row_of(cfg, AC_SW_OFF_COLOR) < 0      # (no color when it's off)
    check round_trips(cfg)
    ui.set_row(cfg, AC_SW_OFF_LEVEL, 6)
    check cfg.switches[0].off_level == 15
    check round_trips(cfg)
    ui.sel = ui.row_of(cfg, AC_SW_OFF_COLOR)
    ui.click(cfg)
    ui.rotate(cfg, -2)
    ui.click(cfg)
    check cfg.switches[0].off_color == 4
    check round_trips(cfg)
    ui.sel = ui.row_of(cfg, AC_SW_OFF_COLOR)      # picking its own color: the same again
    ui.click(cfg)
    ui.rotate(cfg, 2)
    ui.click(cfg)
    check cfg.switches[0].off_color == 0
    check round_trips(cfg)
    ui.set_row(cfg, AC_SW_OFF_LEVEL, -7)                 # back down past off: the rig's
    check cfg.switches[0].off_level == -1
    check round_trips(cfg)
    ui.open_switch_editor(4)                         # SEL: orange lit, blue off
    check cfg.switches[4].off_color == 2 and cfg.switches[4].off_level == 100
    check round_trips(cfg)

  test "the rig's off brightness (Rig)":
    check cfg.system.off_level == 1                # the Clovis's faint tell-tales
    ui.push(SC_RIG)
    ui.set_row(cfg, AC_RIG_OFF_LEVEL, -1)
    check cfg.system.off_level == 0
    check round_trips(cfg)
    ui.set_row(cfg, AC_RIG_OFF_LEVEL, 5)
    check cfg.system.off_level == 10
    check round_trips(cfg)
    ui.set_row(cfg, AC_RIG_OFF_LEVEL, 3)
    check cfg.system.off_level == 25
    check round_trips(cfg)
    check round_trips(default_config())

  test "a switch's custom message, with its CC on and off":
    ui.open_switch_editor(2)
    let at = ui.row_of(cfg, AC_SW_CUSTOM)
    ui.sel = at
    ui.click(cfg)
    check ui.screen == SC_CUSTOM
    for _ in 1 .. 3:                                     # CC, Program, Note
      ui.set_row(cfg, AC_CU_TYPE, 1)
      check round_trips(cfg)
    ui.set_row(cfg, AC_CU_CHANNEL, 4)
    check round_trips(cfg)
    ui.set_row(cfg, AC_CU_NUM, 7)
    ui.set_row(cfg, AC_CU_VAL, -20)
    check round_trips(cfg)
    # An off-message set in the editor (a PC, not the note's off) stays through the
    # pedal's edits; one the on-message implied follows it.
    let n = cfg.on_page(ui.page, ui.edit_index).on_messages[0]
    cfg.on_page_var(ui.page, ui.edit_index).off_messages = @[program_change(n.channel, 5)]
    ui.set_row(cfg, AC_CU_NUM, 1)
    check cfg.on_page(ui.page, ui.edit_index).off_messages == @[program_change(n.channel, 5)]
    cfg.on_page_var(ui.page, ui.edit_index).off_messages = @[note_off(n.channel, cfg.on_page(ui.page, ui.edit_index).on_messages[0].data1)]
    ui.set_row(cfg, AC_CU_NUM, 1)
    let m = cfg.on_page(ui.page, ui.edit_index).on_messages[0]
    check cfg.on_page(ui.page, ui.edit_index).off_messages == @[note_off(m.channel, m.data1)]
    ui.pop()
    ui.set_row(cfg, AC_SW_CHANNEL, 17)                   # all the way round: off
    check round_trips(cfg)
    cfg.switches[2].on_messages.add program_change(3, 9)  # more than the menus make: the program's,
    check not config_blob_valid(config_blob(cfg))        # and a config with it is refused

  test "the encoder: mode, channel, CC, range, start, feedback":
    cfg.system.encoder_use = EU_MIDI           # turning it sends its CC (on channel 1, as a jack's does)
    check round_trips(cfg)
    ui.open_encoder_editor()
    for (act, n) in [(AC_EN_CHANNEL, 2), (AC_EN_CC, 3), (AC_EN_MIN, 4), (AC_EN_MAX, -5),
                     (AC_EN_INIT, 2), (AC_EN_FEEDBACK, 1), (AC_EN_MODE, 1)]:
      ui.set_row(cfg, act, n)
      check round_trips(cfg)

  test "the push: momentary, toggle, disabled; its CC and feedback":
    ui.open_push_editor()
    ui.set_row(cfg, AC_PU_CC, 3)
    check round_trips(cfg)
    for _ in 1 .. 3:
      ui.set_row(cfg, AC_PU_MODE, 1)
      check round_trips(cfg)
      if cfg.push.send_mode == PUSH_TOGGLE:
        ui.set_row(cfg, AC_PU_FEEDBACK, 1)
        check round_trips(cfg)

  test "an expression pedal: mode, channel, CC, feedback":
    ui.open_exp_editor(0)
    ui.set_row(cfg, AC_EX_CHANNEL, 5)
    ui.set_row(cfg, AC_EX_CC, 2)
    check round_trips(cfg)
    for _ in 1 .. 3:
      ui.set_row(cfg, AC_EX_MODE, 1)
      check round_trips(cfg)
      if cfg.expression[0].mode == EXP_TOGGLE:
        ui.set_row(cfg, AC_EX_FEEDBACK, 1)
        check round_trips(cfg)

  test "an expression pedal's heel and toe":
    ui.open_exp_editor(0)
    check cfg.expression[0].mode == EXP_CONTINUOUS
    ui.set_row(cfg, AC_EX_HEEL, 20)
    check round_trips(cfg)
    ui.set_row(cfg, AC_EX_TOE, -27)
    check cfg.expression[0].min == 20 and cfg.expression[0].max == 100
    check round_trips(cfg)
    ui.set_row(cfg, AC_EX_HEEL, 107)                   # either way round
    check cfg.expression[0].min == 127
    check round_trips(cfg)

  test "no control's menu has Sends to: everything goes everywhere":
    cfg.system.encoder_use = EU_MIDI
    ui.open_switch_editor(0)
    for it in ui.items(cfg): check it.label != "Sends to"
    ui.open_encoder_editor()
    for it in ui.items(cfg): check it.label != "Sends to"
    ui.open_push_editor()
    for it in ui.items(cfg): check it.label != "Sends to"
    ui.open_exp_editor(0)
    for it in ui.items(cfg): check it.label != "Sends to"
    let now = controls_to_json(cfg)                   # an old config's `output` is ignored
    let old = now.replace("\"switches\":[{", "\"switches\":[{\"output\":\"usb\",")
    check old != now
    var back = default_config()
    load_controls(old, back)
    check controls_to_json(back) == now

  test "the encoder's start, and relative mode, leave nothing in `pedal`":
    cfg.system.encoder_use = EU_MIDI
    ui.open_encoder_editor()
    ui.set_row(cfg, AC_EN_INIT, -20)
    let doc = document.merge(controls_to_json(cfg), nil,
                             std_json.parse_json(system_to_json(cfg.system))).doc
    check std_json.`$`(doc["gear"]).contains("\"start\":")              # the knob's start
    check round_trips(cfg)
    ui.set_row(cfg, AC_EN_MODE, 1)
    check cfg.encoder.mode == ENC_RELATIVE
    check round_trips(cfg)

  test "the boot message: set, changed, turned off":
    check cfg.system.boot_message.len == 1               # the Clovis's Loopy resync
    ui.push(SC_RIG)
    ui.sel = ui.row_of(cfg, AC_RIG_BOOTMSG)
    ui.click(cfg)
    check ui.screen == SC_CUSTOM
    ui.set_row(cfg, AC_CU_NUM, -9)
    check round_trips(cfg)
    ui.set_row(cfg, AC_CU_CHANNEL, -3)
    ui.set_row(cfg, AC_CU_TYPE, 1)                       # program change
    check cfg.system.boot_message[0].kind == MIDI_PROGRAM_CHANGE
    check round_trips(cfg)
    ui.set_row(cfg, AC_CU_TYPE, 1)                       # note
    check round_trips(cfg)
    while cfg.system.boot_message.len > 0: ui.set_row(cfg, AC_CU_TYPE, 1)
    check round_trips(cfg)
    check round_trips(default_config())

suite "setup: the rig, and the pedal's own (rig.nim)":
  # Rig holds what goes with the rig (`rig_fingerprint` counts it); Setup's
  # others are the pedal's own settings (`PEDAL_SETTINGS`), which stay with it.
  setup:
    var cfg = clovis_comet()
    var ui = Ui.init()

  proc labels(ui: Ui, cfg: Config): seq[string] =
    for it in ui.items(cfg): result.add it.label

  proc on(ui: var Ui, s: Screen) =
    ui.stack = @[NavEntry(screen: SC_MAIN, sel: 0), NavEntry(screen: SC_SETUP, sel: 0)]
    if s != SC_SETUP: ui.push(s)

  proc fields_changed(a, b: SystemConfig): seq[string] =
    for n, x, y in field_pairs(a, b):
      when x is SharedText: discard
      else:
        if x != y: result.add n

  proc change_row(ui: var Ui, cfg: var Config, i: int) =
    ## Change row `i`'s setting as a player would: a toggle flipped (Yes if it
    ## asks), a value turned one step, the boot message's type changed.
    let it = ui.items(cfg)[i]
    ui.sel = i
    ui.click(cfg)
    case it.kind
    of II_VALUE:
      if ui.editing:
        let was = cfg.system
        ui.rotate(cfg, 1)
        if cfg.system == was: ui.rotate(cfg, -1)    # at the top already (brightness: 100)
        ui.click(cfg)
      elif ui.screen == SC_CUSTOM:                    # the boot message
        ui.sel = 0; ui.click(cfg); ui.rotate(cfg, 1); ui.click(cfg)
        ui.fire_hold(cfg)
    else: discard
    if ui.screen == SC_CONFIRM: (ui.confirm_sel = 0; ui.click(cfg))   # Yes

  const RIG_SYSTEM = ["name", "switches", "off_level", "status", "log_midi", "encoder_use",
                      "boot_message", "tempo", "clock_usb", "clock_din", "clock_air"]
    ## The rig's part of `system.json` (`rig.same_rig_system`, `rig_part`).

  test "every screen with rows is drawn as a list (render.list_screen)":
    # (Rig > Tempo was left out once, and drew blank)
    for s in Screen:
      var u = Ui.init()
      u.on(s)
      let rows = try: u.items(cfg).len except CatchableError: 0
      if rows > 0 and not list_screen(s) and s notin {SC_MAIN}:
        checkpoint $s & " has rows but isn't drawn as a list"
        fail()

  test "each screen's rows":
    ui.on(SC_SETUP)
    check ui.labels(cfg) == @["Rig", "MIDI", "Display", "System", "Tuner"]
    ui.on(SC_RIG)
    check ui.labels(cfg) == @["Controls", "Pages", "Groups", "MIDI Teach", "Palette", "Footswitches", "Status", "MIDI log",
                              "Off brightness", "Encoder", "Tempo", "Boot message", "New rig"]   # (no saved rigs here)
    ui.keeps_rigs = true                               # a pedal that keeps rigs
    check ui.labels(cfg)[^3 .. ^1] == @["New rig", "Save rig", "Load rig"]
    check screen_title(ui, cfg) == FACTORY_RIG_NAME   # the rig's name is its title
    var nameless = cfg
    nameless.system.name = ""
    check screen_title(ui, nameless) == "Rig"
    ui.on(SC_TEMPO)
    check ui.labels(cfg) == @["Tempo", "Clock out: USB", "Clock out: DIN", "Clock out: wireless"]
    check screen_title(ui, cfg) == "Tempo" and ui.items(cfg)[0].value == "120 BPM"
    ui.clock_in = true                                 # a MIDI clock coming in has it
    check ui.labels(cfg)[1] == "Following MIDI clock"
    ui.clock_in = false
    var one_wire = Ui.init(din_shared = true)          # the STD10: DIN is the radio's wire
    one_wire.on(SC_TEMPO)
    check one_wire.labels(cfg) == @["Tempo", "Clock out: USB", "Clock out: DIN"]
    ui.on(SC_MIDI)
    check ui.labels(cfg) == @["USB host mode", "Thru: USB to USB", "Thru: DIN and USB", "Wireless", "Wireless ID"]
    ui.on(SC_DISPLAY)
    check ui.labels(cfg) == @["Brightness", "Battery meter"]
    ui.on(SC_SYSTEM)
    check ui.labels(cfg) == @["About iCap'n", "Charge battery", "Factory reset", "Hardware probe"]
    ui.on(SC_SAVED_RIGS)
    check ui.labels(cfg) == @["No saved rigs yet.", "Save rig keeps this one."]   # (the editor's examples: no demos)
    check screen_title(ui, cfg) == "Load rig"
    ui.saved = @[SavedEntry(serial: 3, name: "Band"), SavedEntry(serial: 1, name: "")]
    check ui.labels(cfg) == @["Band", "No name"]
    ui.sel = 1
    ui.click(cfg)
    check ui.screen == SC_SAVED_RIG and ui.saved_pick == SavedEntry(serial: 1, name: "")
    ui.saved_pick = ui.saved[0]
    ui.on(SC_SAVED_RIG)
    check ui.labels(cfg) == @["Load", "Delete"] and screen_title(ui, cfg) == "Band"
    ui.saved = @[]

  test "the rig's part of system.json is what the fingerprint counts":
    let base = default_config()
    for k in RIG_SYSTEM:
      var c = base
      case k
      of "name": c.system.name = "X"
      of "switches": c.system.switches = not c.system.switches
      of "off_level": c.system.off_level = 55
      of "status": c.system.status = SS_OFF
      of "log_midi": c.system.log_midi = LM_IN
      of "encoder_use": c.system.encoder_use = EU_PAGE
      of "boot_message": c.system.boot_message = @[cc(1, 2, 3)]
      of "tempo": c.system.tempo = 96
      of "clock_usb": c.system.clock_usb = true
      of "clock_din": c.system.clock_din = true
      of "clock_air": c.system.clock_air = true
      check fields_changed(base.system, c.system) == @[k]
      check rig_fingerprint(c) != rig_fingerprint(base)
    for k in PEDAL_SETTINGS:
      var c = base
      check c.system.set_setting(k, (if k == PS_RADIO_ID: 3 elif k in {PS_BRIGHTNESS, PS_MIN_BRIGHTNESS, PS_MAX_BRIGHTNESS}: 42
                                     else: 1 - base.system.setting(k)))
      check fields_changed(base.system, c.system) == @[setting_key(k)]
      check rig_fingerprint(c) == rig_fingerprint(base)

  test "every row under Rig changes the rig; every other row only the pedal's own":
    var rig_fields: seq[string]
    proc settings(ui: var Ui, cfg: Config, s: Screen): seq[ItemAct] =
      ## The rows that set something (by act: a change can add rows).
      ui.on(s)
      for it in ui.items(cfg):
        if it.kind in {II_TOGGLE, II_VALUE}: result.add it.act
    for (s, act) in ui.settings(cfg, SC_RIG).map_it((SC_RIG, it)) & ui.settings(cfg, SC_TEMPO).map_it((SC_TEMPO, it)):
      if act == AC_NAV_TEMPO: continue                 # (Tempo's screen: its rows are next)
      ui.on(s)
      let was = cfg
      ui.change_row(cfg, ui.item_row(cfg, act))
      check rig_fingerprint(cfg) != rig_fingerprint(was)   # a rig edit
      check same_pedal_settings(cfg.system, was.system)
      let f = fields_changed(was.system, cfg.system)
      check f.len == 1 and f[0] in RIG_SYSTEM
      rig_fields.add f
    for k in RIG_SYSTEM:                               # each of the rig's, under Rig
      check k == "name" or k in rig_fields             # (the name: Rig's title)
    var own: seq[string]
    for k in PEDAL_SETTINGS: own.add setting_key(k)
    for s in [SC_MIDI, SC_DISPLAY, SC_SYSTEM]:
      for act in ui.settings(cfg, s):
        ui.on(s)
        let was = cfg
        ui.change_row(cfg, ui.item_row(cfg, act))
        check same_rig(cfg, was) and rig_fingerprint(cfg) == rig_fingerprint(was)
        let f = fields_changed(was.system, cfg.system)
        check f.len == 1 and f[0] in own

  test "home > Setup > Rig > New rig, and back the way it came":
    ui.fire_hold(cfg)                                  # home: setup
    check ui.screen == SC_SETUP and ui.sel == setup_row(AC_NAV_RIG)
    ui.click(cfg)
    check ui.screen == SC_RIG and ui.sel == 0          # on Controls
    ui.rotate(cfg, -1)                                 # up from the top: the last row (no saved rigs here: New rig)
    check ui.items(cfg)[ui.sel].act == AC_RIG_NEW
    ui.click(cfg)
    check ui.screen == SC_CONFIRM
    ui.fire_hold(cfg)
    check ui.screen == SC_RIG and ui.items(cfg)[ui.sel].act == AC_RIG_NEW
    ui.fire_hold(cfg)
    check ui.screen == SC_SETUP and ui.sel == setup_row(AC_NAV_RIG)
    ui.fire_hold(cfg)
    check ui.screen == SC_MAIN

  test "New rig asks first: No changes nothing, Yes applies it and goes home":
    cfg.system.name = "Mine"
    cfg.switches[0].cc = 99
    cfg.system.brightness = 25
    ui.on(SC_RIG)
    ui.sel = ui.item_row(cfg, AC_RIG_NEW)
    let was = cfg
    ui.click(cfg)
    check ui.screen == SC_CONFIRM and ui.confirm.msg == "Start a new rig?"
    ui.confirm_sel = 1; ui.click(cfg)                  # No
    check ui.screen == SC_RIG and cfg == was
    ui.click(cfg)
    ui.fire_hold(cfg)                                  # held: canceled
    check ui.screen == SC_RIG and cfg == was
    ui.click(cfg); ui.confirm_sel = 0; ui.click(cfg)   # Yes
    check ui.screen == SC_MAIN and ui.stack.len == 1
    check ui.rig_request == RQ_NEW and cfg == was      # core0 makes it (test_rig_store: the pedal's own kept)
    ui.rig_request = RQ_NONE

  test "Save rig: a new one at once; one of its name, or no room, asks first":
    ui.keeps_rigs = true
    ui.saved_room = true
    ui.saved_as = -1
    ui.on(SC_RIG)
    ui.sel = ui.item_row(cfg, AC_RIG_SAVE)
    ui.click(cfg)                                      # a new one: no question
    check ui.screen == SC_MAIN and ui.rig_request == RQ_SAVE
    ui.rig_request = RQ_NONE
    ui.saved_as = 4                                    # one of its name is saved
    ui.on(SC_RIG)
    ui.sel = ui.item_row(cfg, AC_RIG_SAVE)
    ui.click(cfg)
    check ui.screen == SC_CONFIRM and ui.confirm.msg == "Replace the saved rig?"
    check cfg.system.name in ui.confirm.detail
    ui.confirm_sel = 1; ui.click(cfg)                  # No
    check ui.screen == SC_RIG and ui.rig_request == RQ_NONE
    ui.click(cfg); ui.confirm_sel = 0; ui.click(cfg)   # Yes
    check ui.screen == SC_MAIN and ui.rig_request == RQ_SAVE and ui.rig_request_serial == 4
    ui.rig_request = RQ_NONE
    ui.saved_as = -1
    ui.saved_room = false                              # no room
    ui.on(SC_RIG)
    ui.sel = ui.item_row(cfg, AC_RIG_SAVE)
    ui.click(cfg)
    check ui.screen == SC_CONFIRM and ui.confirm.msg == "No room: delete one?"
    ui.confirm_sel = 0          # (No is chosen first)
    ui.click(cfg)                                      # Yes: Load rig's list, to delete one
    check ui.screen == SC_SAVED_RIGS and ui.rig_request == RQ_NONE

  test "Load rig: a saved rig, then Load or Delete, each asked first":
    ui.keeps_rigs = true
    ui.saved = @[SavedEntry(serial: 5, name: "Band"), SavedEntry(serial: 2, name: "Solo")]
    ui.on(SC_RIG)
    ui.sel = ui.item_row(cfg, AC_RIG_LOAD)
    ui.click(cfg)
    check ui.screen == SC_SAVED_RIGS
    ui.rotate(cfg, 1)
    ui.click(cfg)                                      # Solo
    check ui.screen == SC_SAVED_RIG and ui.saved_pick.serial == 2
    ui.sel = ui.item_row(cfg, AC_SAVED_DELETE)
    ui.click(cfg)
    check ui.screen == SC_CONFIRM and ui.confirm.msg == "Delete this rig?" and "Solo" in ui.confirm.detail
    ui.confirm_sel = 0          # (No is chosen first)
    ui.click(cfg)                                      # Yes: back to the list
    check ui.screen == SC_SAVED_RIGS and ui.rig_request == RQ_DELETE and ui.rig_request_serial == 2
    ui.rig_request = RQ_NONE
    ui.sel = 0
    ui.click(cfg)                                      # Band
    ui.sel = ui.item_row(cfg, AC_SAVED_LOAD)
    ui.click(cfg)
    check ui.screen == SC_CONFIRM and ui.confirm.msg == "Load this rig?"
    ui.confirm_sel = 1; ui.click(cfg)                  # No
    check ui.screen == SC_SAVED_RIG and ui.rig_request == RQ_NONE
    ui.click(cfg); ui.confirm_sel = 0; ui.click(cfg)   # Yes: home, and core0 loads it
    check ui.screen == SC_MAIN and ui.rig_request == RQ_LOAD and ui.rig_request_serial == 5

  test "Factory reset (System) still resets everything":
    cfg.system.brightness = 5
    cfg.system.thru_din = true
    cfg.system.encoder_use = EU_PAGE
    cfg.switches[0].cc = 120
    cfg.expression[0].cal_min = 12
    ui.on(SC_SYSTEM)
    ui.sel = ui.item_row(cfg, AC_SYS_FACTORY)
    ui.click(cfg)
    check ui.screen == SC_CONFIRM
    ui.confirm_sel = 0; ui.click(cfg)
    check cfg == factory_rig() and ui.screen == SC_MAIN

suite "an advanced encoder's push":
  test "holding it still opens setup":
    var cfg = default_config()
    cfg.encoder.advanced = true
    var ui = Ui.init()
    ui.begin_hold(1000)
    check ui.poll_hold(cfg, 1000 + HOLD_MS.uint32)
    check ui.screen == SC_SETUP

suite "the regular fonts (csource/icap_font_*.c, tools/make_fonts.sh)":
  ## Jost, with the FontAwesome symbols text can use: every symbol the UI shows
  ## (lvgl.nim's LV_SYMBOL_*s) must be in each, or it draws as a box.
  const ROOT = current_source_path().parent_dir.parent_dir

  proc font_points(path: string): seq[int] =
    ## The code points a cut-down font maps: its ASCII range and its sparse list.
    let src = read_file(path)
    result = to_seq(0x20 .. 0x7E)
    let a = src.find("unicode_list_1[] = {")
    let list = src[a .. src.find("};", a)]
    let start = parse_int(src.split(".range_start = ")[2].split(",")[0])
    for w in list.split({' ', ',', '\n', '{', '}', ';'}):
      if w.starts_with("0x"): result.add start + parse_hex_int(w)

  proc utf8_point(s: string): int =
    ## The one code point a three-byte UTF-8 string holds.
    check s.len == 3
    (ord(s[0]) and 0x0F) shl 12 or (ord(s[1]) and 0x3F) shl 6 or (ord(s[2]) and 0x3F)

  test "each has ASCII, the degree sign, the bullet and every LV_SYMBOL the UI names":
    var symbols: seq[int]
    for line in read_file(ROOT / "src/icaptain/ui/lvgl.nim").split_lines:
      let l = line.strip
      if l.starts_with("LV_SYMBOL_") and "\"" in l:
        var bytes = ""
        for part in l.split("\"")[1].split("\\x")[1 .. ^1]: bytes.add char(parse_hex_int(part))
        symbols.add utf8_point(bytes)
    check symbols.len >= 8
    for size in ["14", "18", "28"]:
      let have = font_points(ROOT / "csource/icap_font_" & size & ".c")
      for c in to_seq(0x20 .. 0x7E) & @[0xB0, 0x2022] & symbols:
        check c in have

from ../src/icaptain/xcore import Status, `==`

suite "the status block's ==":
  ## `xcore.==` on `Status` compares its arrays as memory (FIRMWARE-CHANGES 115):
  ## it must say what Nim's own `==` on an object says.

  proc changed[T](x: var T) =
    ## x, a little different: an array's last element (or its last element's last).
    when x is array: changed(x[high(x)])
    elif x is bool: x = not x
    elif x is enum: x = (if x == high(T): low(T) else: succ(x))
    elif x is char: x = char(ord(x) + 1)
    elif x is object:
      for f in fields(x): changed(f); break
    else: x = x + 1

  test "a change in any field, and only one, makes two unequal; equal copies are equal":
    var a: Status
    a.sw_label[3][2] = 'x'
    a.saved_name[5][0] = 'R'
    a.local_seq = 7
    var b = a
    check a == b
    check system.`==`(a, b)
    var k = 0
    for name, _ in field_pairs(a):
      var c = a
      var i = 0
      for n2, f in field_pairs(c):
        if i == k: changed(f)
        inc i
      check not (a == c)
      check not system.`==`(a, c)
      inc k
    check k > 40
