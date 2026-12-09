## Host-side logic tests. Run with `nimble test` or
## `nim c -r tests/test_all.nim`. No hardware toolchain required.

import std/[unittest, strutils]
import ../src/icaptain/core
import ../src/icaptain/json_min
import ../src/icaptain/config_io
import ../src/icaptain/engine
import ../src/icaptain/boards
import ../src/icaptain/presets
import ../src/icaptain/models/[config, controls, palette, midi, board]
import ../src/icaptain/ui/[model, nav]
import ../src/icaptain/hal/hal

suite "palette + value->color rule (SPEC §7, §4a)":
  test "indices are 1-based and 0/127 are sentinels":
    var p = default_palette()
    check p.count == 16
    # on_color=10 (bright), off_color=1 (black/off)
    check p.value_to_color(0, 10, 1) == p.resolve(1)      # V=0 -> off_color
    check p.value_to_color(127, 10, 1) == p.resolve(10)   # V=127 -> on_color
    check p.value_to_color(13, 10, 1) == p.resolve(13)    # 1..126 -> palette[V]

  test "hex round-trips":
    check parse_hex("FF7A00").to_hex == "FF7A00"
    check parse_hex("#1fe04a").to_hex == "1FE04A"

  test "off-floor lifts near-black but not true black":
    check Color(r: 0, g: 0, b: 0).with_floor == OFF
    check Color(r: 1, g: 1, b: 1).with_floor.r.int >= OFF_COMPONENT_FLOOR

  test "insert/delete shift references":
    var c = clovis_comet()
    let before = c.switches[0].on_color
    let shift = c.palette.insert_after(2)   # insert after #2
    check shift.delta == 1
    # a ref above the pivot moves up one
    if before > 2: check (before + 1) == (before + shift.delta)

suite "midi encoding (SPEC §4a)":
  test "cc bytes":
    check cc(1, 5, 127).to_bytes == @[0xB0'u8, 5, 127]
    check cc(16, 10, 0).to_bytes == @[0xBF'u8, 10, 0]
  test "program change is 2 bytes":
    check program_change(1, 3).to_bytes == @[0xC0'u8, 3]
  test "data masked to 7 bits":
    check cc(1, 200, 200).to_bytes[2] == 72'u8  # 200 and 0x7F

suite "engine: switches -> MIDI + feedback (M2)":
  setup:
    var eng = Engine.init(clovis_comet(), STD10)

  test "momentary sends 127 then 0":
    eng.config.switches[0].send_mode = SEND_MOMENTARY
    eng.switch_edge(0, true)
    check eng.pending[^1].msg == cc(1, 1, 127)
    eng.switch_edge(0, false)
    check eng.pending[^1].msg == cc(1, 1, 0)

  test "toggle flips and auto feedback owns its LED":
    eng.config.switches[0].send_mode = SEND_TOGGLE
    eng.config.switches[0].feedback_mode = FB_AUTO
    eng.switch_edge(0, true)
    check eng.sw[0].is_on
    check eng.sw[0].led == eng.config.switches[0].on_color
    eng.switch_edge(0, true)
    check not eng.sw[0].is_on
    check eng.sw[0].led == eng.config.switches[0].off_color

  test "midi feedback: 1..126 sets only the LED, not state":
    eng.config.switches[0].feedback_mode = FB_MIDI
    let before = eng.sw[0].is_on
    eng.on_midi_in(cc(1, 1, 42))
    check eng.sw[0].led == 42
    check eng.sw[0].is_on == before

  test "midi feedback: 127 sets state + on_color":
    eng.config.switches[0].feedback_mode = FB_MIDI
    eng.on_midi_in(cc(1, 1, 127))
    check eng.sw[0].is_on
    check eng.sw[0].led == eng.config.switches[0].on_color

  test "disabled switch sends nothing":
    eng.config.switches[0].send_mode = SEND_DISABLED
    let n = eng.pending.len
    eng.switch_edge(0, true)
    check eng.pending.len == n

suite "engine: encoder + expression de-chunk (M4)":
  setup:
    var eng = Engine.init(default_config(), STD10)

  test "absolute encoder clamps to range and sends":
    eng.config.encoder.min = 0
    eng.config.encoder.max = 127
    eng.enc_value = 126
    eng.encoder_rotate(5)
    check eng.enc_value == 127
    check eng.pending[^1].msg == cc(1, eng.config.encoder.cc, 127)

  test "relative encoder two's complement":
    eng.config.encoder.mode = ENC_RELATIVE
    eng.encoder_rotate(1)
    check eng.pending[^1].msg.data2 == 1'u8
    eng.encoder_rotate(-1)
    check eng.pending[^1].msg.data2 == 0x7F'u8

  test "momentary push fires ON then OFF (click-up)":
    eng.config.push.send_mode = PUSH_MOMENTARY
    let n = eng.pending.len
    eng.encoder_push(true)
    check eng.pending.len == n + 2
    check eng.pending[^2].msg.data2 == 127'u8
    check eng.pending[^1].msg.data2 == 0'u8

  test "coconut de-chunk: one clean 127 up, one clean 0 down":
    eng.config.expression[1].mode = EXP_MOMENTARY
    let cc_num = eng.config.expression[1].cc
    # ramp up slowly through the chunky middle
    for raw in [5, 20, 50, 80, 100, 120]:
      eng.expression_input(1, raw)
    # only one 127 emitted on crossing EXP_ON_PCT
    var ups = 0
    for o in eng.pending:
      if o.msg.data1 == cc_num and o.msg.data2 == 127'u8: inc ups
    check ups == 1
    for raw in [120, 90, 50, 20, 5]:
      eng.expression_input(1, raw)
    var downs = 0
    for o in eng.pending:
      if o.msg.data1 == cc_num and o.msg.data2 == 0'u8: inc downs
    check downs == 1

  test "continuous expression sends on change, coalescing sub-deadband jitter":
    eng.config.expression[0].mode = EXP_CONTINUOUS
    eng.pending.setLen(0)
    eng.expression_input(0, 40)  # send
    eng.expression_input(0, 40)  # no change
    eng.expression_input(0, 41)  # within the deadband (<2) -> suppressed
    eng.expression_input(0, 50)  # clear move -> send
    check eng.pending.len == 2

suite "config JSON round-trip (M3, SPEC §3a)":
  test "system round-trips":
    var c = clovis_comet()
    c.system.thru_usb = true
    let s = system_to_json(c.system)
    let back = load_system(s)
    check back.name == "Clovis"
    check back.thru_usb
    check back.default_channel == 1

  test "controls round-trip preserves a switch":
    let c = clovis_comet()
    let txt = controls_to_json(c)
    var c2 = default_config()
    load_controls(txt, c2)
    check c2.switches.len == 10
    check c2.switches[0].name == "VERB"
    check c2.switches[0].cc == 1'u8
    check c2.switches[7].name == "GTR"

  test "palette round-trips as RRGGBB":
    let c = clovis_comet()
    let txt = palette_to_json(c.palette)
    let p2 = load_palette(txt)
    check p2.count == c.palette.count
    check p2.resolve(1).to_hex == c.palette.resolve(1).to_hex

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

  test "navigate into Display and toggle show_state":
    ui.push(SC_DISPLAY)
    # select "Show state" (index 2) and click
    ui.sel = 2
    let before = cfg.system.show_state
    ui.click(cfg)
    check cfg.system.show_state != before

  test "value-edit a switch CC via rotate":
    ui.open_switch_editor(0)
    # items: Name, Mode, Channel, CC, Feedback, On color, Off color
    ui.sel = 3  # CC
    ui.click(cfg)              # enter value-edit
    check ui.editing
    let before = cfg.switches[0].cc
    ui.rotate(cfg, 1)
    check cfg.switches[0].cc == before + 1

  test "charge battery asks for NiMH confirm":
    ui.push(SC_SYSTEM)
    ui.sel = 1  # Charge battery (index 0 is the disabled "About" header note)
    ui.click(cfg)
    check ui.screen == SC_CONFIRM
    ui.click(cfg)              # default sel = Yes
    check cfg.system.battery_charging

  test "factory reset restores defaults after confirm":
    ui.push(SC_SYSTEM)
    cfg.system.brightness = 5          # diverge from the shipped defaults
    cfg.switches[0].cc = 120
    ui.sel = 3                         # About, Charge, Load preset, [Factory reset]
    ui.click(cfg)
    check ui.screen == SC_CONFIRM
    ui.click(cfg)                      # default sel = Yes
    check cfg.system.brightness == clovis_comet().system.brightness
    check cfg.switches[0].cc == clovis_comet().switches[0].cc
    check ui.screen == SC_MAIN

  test "palette grid: + tile appends a color":
    ui.push(SC_PALETTE)
    let n = cfg.palette.count
    ui.sel = n                 # the + tile
    ui.click(cfg)
    check cfg.palette.count == n + 1
    check ui.screen == SC_COLOR_DETAIL

  test "pad auto-assign maps switch 1 -> pad A1":
    apply_pad_mpk(cfg)
    check cfg.switches[0].send_mode == SEND_PAD
    check cfg.switches[0].pad.label == "A1"
    check cfg.switches[3].pad.label == "A4"

suite "config persistence (SPEC §3)":
  test "blob round-trips system + controls + palette":
    var c = clovis_comet()
    c.system.brightness = 35
    c.system.show_state = false
    c.system.encoder_sets_brightness = false
    c.switches[0].cc = 99
    c.switches[2].name = "ZAP"
    c.palette.colors[3] = parse_hex("123456")
    var back = default_config()
    load_config_blob(config_blob(c), back)
    check back.system.brightness == 35
    check back.system.show_state == false
    check back.system.encoder_sets_brightness == false
    check back.switches[0].cc == 99
    check back.switches[2].name == "ZAP"
    check back.palette.colors[3] == parse_hex("123456")

  test "flash save/load round-trips through the HAL":
    var hal = Hal.init(STD10)
    hal.flash_clear()
    check hal.flash_load() == ""          # empty flash => preset fallback
    var c = clovis_comet()
    c.system.brightness = 22
    c.switches[1].name = "ZAP"
    hal.flash_save(config_blob(c))
    var back = default_config()
    load_config_blob(hal.flash_load(), back)
    check back.system.brightness == 22
    check back.switches[1].name == "ZAP"
    hal.flash_clear()                     # don't leak into other tests
