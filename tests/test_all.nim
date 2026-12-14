## Host-side logic tests. Run with `nimble test` or
## `nim c -r tests/test_all.nim`. No hardware toolchain required.

import std/[unittest, strutils, sequtils]
import ../src/icaptain/core
import ../src/icaptain/json_min
import ../src/icaptain/config_io
import ../src/icaptain/engine
import ../src/icaptain/boards
import ../src/icaptain/presets
import ../src/icaptain/models/[config, controls, palette, midi, board]
import ../src/icaptain/ui/[model, nav]
from ../src/icaptain/ui/render import status_lines
import ../src/icaptain/hal/hal
import ../src/icaptain/io_core

include ./test_dfu   # DFU (M1 self-flash) suites; included so its suites run
include ./test_sysex # SysEx upload protocol
include ./test_connect # connecting the editor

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

  test "a control sends where its output says: USB, 5-pin MIDI, or both":
    eng.config.switches[0].send_mode = SEND_MOMENTARY
    eng.config.switches[0].on_messages = @[program_change(2, 10)]
    eng.switch_edge(0, true)
    check eng.pending[^1].ports == {PORT_USB, PORT_AIR}           # both, as before
    eng.config.switches[0].output = OUT_USB
    eng.switch_edge(0, true)
    check eng.pending[^2].ports == {PORT_USB} and eng.pending[^1].ports == {PORT_USB}
    eng.config.expression[0].output = OUT_DIN
    eng.config.expression[0].mode = EXP_MOMENTARY
    eng.expression_input(0, 4095)
    check eng.pending[^1].ports == {PORT_AIR, PORT_DIN}
    eng.send(cc(1, 2, 3), OUT_USB)                               # a program's, for its gear
    check eng.pending[^1].ports == {PORT_USB}

  test "extra message sends alongside the CC; disabled CC sends only the extra":
    eng.config.switches[0].send_mode = SEND_MOMENTARY
    eng.config.switches[0].cc = 5'u8
    eng.config.switches[0].on_messages = @[program_change(2, 10)]
    eng.config.switches[0].off_messages = @[]
    let n = eng.pending.len
    eng.switch_edge(0, true)           # CC 5 = 127, then PC 10
    check eng.pending.len == n + 2
    check eng.pending[n].msg == cc(1, 5, 127)
    check eng.pending[n + 1].msg == program_change(2, 10)
    # disable the standard CC: only the extra message goes out
    eng.config.switches[0].cc_enabled = false
    let m = eng.pending.len
    eng.switch_edge(0, true)
    check eng.pending.len == m + 1
    check eng.pending[^1].msg == program_change(2, 10)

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

  test "continuous expression over a range (heel to toe), either way round":
    eng.config.expression[0].mode = EXP_CONTINUOUS
    eng.config.expression[0].min = 20
    eng.config.expression[0].max = 100
    eng.pending.set_len(0)
    for raw in [64, 0, 127]: eng.expression_input(0, raw)
    check eng.pending.map_it(int(it.msg.data2)) == @[60, 20, 100]
    eng.config.expression[0].min = 127
    eng.config.expression[0].max = 0
    eng.pending.set_len(0)
    for raw in [0, 127]: eng.expression_input(0, raw)
    check eng.pending.map_it(int(it.msg.data2)) == @[127, 0]
    check scaled(64, 20, 100) == 60 and scaled(1, 0, 10) == 0 and scaled(7, 0, 10) == 1

  test "continuous expression sends on change, coalescing sub-deadband jitter":
    eng.config.expression[0].mode = EXP_CONTINUOUS
    eng.pending.set_len(0)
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
    let p2 = load_palette(txt)
    check p2.count == c.palette.count
    check p2.resolve(1).to_hex == c.palette.resolve(1).to_hex

  test "legacy palette (bare RRGGBB strings) migrates to base hue + brightness":
    # Configs saved before the brightness split store each entry as a plain hex
    # string. Loading one must split it so the LED stays the same but the hex is
    # the full-brightness hue.
    let p = load_palette("""{"colors":["FF0000","330000","000000"]}""")
    check p.count == 3
    check p.base_of(1) == parse_hex("FF0000") and p.level_of(1) == 10     # full
    check p.base_of(2) == parse_hex("FF0000") and p.level_of(2) == 4      # dim red -> red @ level 4
    check p.level_of(3) == 0                                             # black -> off level
    check int(p.resolve(2).r) in 30 .. 51 and p.resolve(2).g == 0        # still a dim red

  test "baked color splits into base hue + a 0..10 brightness level":
    let e = baked(parse_hex("330000"))
    check e.base == Color(r: 0xff, g: 0, b: 0)
    check e.level == 4                                   # nearest 0..10 level
    check baked(parse_hex("FF0000")).level == 10         # full stays full
    check baked(parse_hex("040400")).level == 1          # near-black tell-tale -> level 1
    check baked(OFF).level == 0                          # pure black -> off

  test "brightness level is a gamma-2 ramp; level 1 = the old 1% dim":
    check level_pct(0) == 0
    check level_pct(1) == 1      # "1 means what it currently did" (base * 1%)
    check level_pct(10) == 100   # full base
    check level_pct(5) == 25

  test "swatch ramp: 0=black+hue outline, dim stays colored, 9 and 10 differ":
    let red = Color(r: 0xff, g: 0, b: 0)
    var p: Palette
    check p.append(entry(red, 0))    # 1: colored but off
    check p.append(entry(red, 3))    # 2: dim
    check p.append(entry(red, 9))    # 3: near-full
    check p.append(entry(red, 10))   # 4: full
    check p.append(entry(OFF))       # 5: empty slot
    # level 0: full black fill, but the hue is kept in the outline
    check p.swatch_color(1) == OFF
    check p.swatch_edge(1) == red
    # dim swatch is clearly RED (red dominant, well above black) ...
    check p.swatch_color(2).r >= 100 and p.swatch_color(2).g == 0 and p.swatch_color(2).b == 0
    # ... and level 9 is clearly lighter than 3 but still below the full level 10
    check p.swatch_color(3).r > p.swatch_color(2).r
    check p.swatch_color(3).r < p.swatch_color(4).r
    check p.swatch_color(4) == red            # level 10 = full vivid hue
    # a black entry (#000000) renders as true black with a grey outline ring
    check p.swatch_color(5) == OFF
    check p.swatch_edge(5) == SWATCH_OFF_EDGE
    # LED path unchanged: base scaled by the level's gamma percent (3 -> 9%)
    check p.resolve(2).r == 255 * 9 div 100 and p.resolve(2).g == 0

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
    # neutrals stay neutral: grey in -> equal-channel grey out (blue trim is a no-op)
    let grey = led_correct(Color(r: 0x80, g: 0x80, b: 0x80))
    check grey.r == grey.g and grey.g == grey.b

  test "resolve_led keeps low brightness levels visible (no gamma crush)":
    var p: Palette
    check p.append(entry(Color(r: 0, g: 0xFF, b: 0x6B), 3))   # teal at level 3
    check p.append(entry(Color(r: 0, g: 0xFF, b: 0), 10))     # full green
    # level 3 of a bright hue must stay clearly lit (was crushed to ~0 before)
    check int(p.resolve_led(1).g) >= 15
    # full level = full channel (gamma pins 255)
    check p.resolve_led(2).g == 0xFF

  test "swatch blue-lift brightens mid blue (display only; LED untouched)":
    let teal = Color(r: 0, g: 0xFF, b: 0x6B)   # 107 of blue
    var p: Palette
    check p.append(entry(teal, 10))            # full brightness
    let s = p.swatch_color(1)
    check s.g == 0xFF
    check int(s.b) > 0x6B and int(s.b) < 255   # blue lifted up off the panel's weak zone
    check p.swatch_edge(1).b == s.b            # outline lifted the same way
    # LED output is the true stored teal, unlifted
    check p.resolve(1) == teal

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

  test "Display: the home screen's parts (switches, status, MIDI log)":
    ui.push(SC_DISPLAY)
    let its = ui.items(cfg)
    check its[0].label == "Switches" and its[1].label == "Status" and its[2].label == "MIDI log"
    ui.sel = 0                               # Switches: a toggle
    let before = cfg.system.switches
    ui.click(cfg)
    check cfg.system.switches != before
    ui.sel = 1                               # Status: always <-> on change
    check its[1].value == "always"
    ui.click(cfg)
    ui.rotate(cfg, 1)
    check cfg.system.status == SS_CHANGES
    check ui.items(cfg)[1].value == "when it changes"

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
    ui.sel = 2  # Charge battery (0 = the disabled "About" note, 1 = Encoder)
    ui.click(cfg)
    check ui.screen == SC_CONFIRM
    ui.click(cfg)              # default sel = Yes
    check cfg.system.battery_charging

  test "factory reset restores defaults after confirm":
    ui.push(SC_SYSTEM)
    cfg.system.brightness = 5          # diverge from the shipped defaults
    cfg.switches[0].cc = 120
    ui.sel = 5                         # About, Enc, Charge, Boot msg, Load preset, [Factory reset]
    ui.click(cfg)
    check ui.screen == SC_CONFIRM
    ui.click(cfg)                      # default sel = Yes
    check cfg.system.brightness == clovis_comet().system.brightness
    check cfg.switches[0].cc == clovis_comet().switches[0].cc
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
    ui.links[1] = 0b100 or (1'u32 shl LinkEncoder) or 0b1000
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

  test "boot message editor (System) edits system.boot_message":
    # cfg starts as Clovis -> boot message is the CC119 ping
    ui.push(SC_SYSTEM)
    # items: About(0), Encoder(1), Charge battery(2), Boot message(3), ...
    check ui.items(cfg)[3].label == "Boot message"
    ui.sel = 3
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

  test "gear-preset submenu applies a bundled preset":
    ui.push(SC_FIRSTRUN)
    ui.sel = 3                         # Palette, Simple, Pad, [Gear preset]
    ui.click(cfg)
    check ui.screen == SC_GEAR
    ui.sel = 0                         # Loopy generic (Clovis is index 1)
    ui.click(cfg)
    check ui.screen == SC_MAIN
    check cfg.system.name == "Loopy"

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
    c.system.switches = false
    c.system.status = SS_CHANGES
    c.system.encoder_use = EU_PAGE
    c.switches[0].cc = 99
    c.switches[2].label = "ZAP"
    c.palette.entries[3] = entry(parse_hex("123456"), 7)
    var back = default_config()
    load_config_blob(config_blob(c), back)
    check back.system.brightness == 35
    check back.system.switches == false
    check back.system.status == SS_CHANGES
    check back.system.encoder_use == EU_PAGE
    check back.switches[0].cc == 99
    check back.switches[2].label == "ZAP"
    check back.palette.entries[3].base == parse_hex("123456")
    check back.palette.entries[3].level == 7        # base hue + brightness level both survive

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

  test "the engine leaves advanced controls alone":
    var c = default_config()
    c.switches[0].advanced = true
    c.encoder.advanced = true
    var e = Engine.init(c, STD10)
    check e.sw[0].led == 0
    e.switch_edge(0, true)
    e.encoder_rotate(1)
    e.encoder_push(true)
    check e.pending.len == 0
    e.switch_edge(1, true)
    check e.pending.len == 1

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
    check ui.hold_progress(1000 + HOLD_SHOW_DELAY.uint32) == 0.0
    check ui.hold_progress(1000 + HOLD_MS.uint32) == 1.0
    let mid = 1000'u32 + uint32((HOLD_SHOW_DELAY + HOLD_MS) div 2)
    check abs(ui.hold_progress(mid) - 0.5) < 0.01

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
  test "default on, ID 8; round-trip; out-of-range clamps":
    var s = default_system()
    check s.radio_on and s.radio_id == 8
    s.radio_on = false
    s.radio_id = 42
    let back = load_system(system_to_json(s))
    check not back.radio_on and back.radio_id == 42
    check load_system("""{"radio_id": 999}""").radio_id == 255
    check load_system("{}").radio_on

  test "applied at boot and logged":
    var app = IoApp.init(STD10, default_config())
    check app.hal.radio_on and app.hal.radio_id == 8
    var found = false
    for e in app.engine.log:
      if e.kind == EV_RADIO: found = e.text == "radio ID 8 ok"
    check found

suite "encoder scrolls setting":
  test "legacy bool loads; new key round-trips":
    check load_system("""{"encoder_sets_brightness": false}""").encoder_use == EU_MIDI
    check load_system("""{"encoder_sets_brightness": true}""").encoder_use == EU_BRIGHTNESS
    var s = default_system()
    s.encoder_use = EU_LOG
    check load_system(system_to_json(s)).encoder_use == EU_LOG

  test "it's in System and cycles brightness -> log -> MIDI":
    var cfg = default_config()
    check cfg.system.encoder_use == EU_LOG       # the default
    cfg.system.encoder_use = EU_BRIGHTNESS
    var ui = Ui.init()
    ui.push(SC_SYSTEM)
    let its = ui.items(cfg)
    var idx = -1
    for i, it in its:
      if it.act == AC_SYS_ENC_USE: idx = i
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
    eng.switch_edge(0, true); eng.switch_edge(0, false)
    check EV_MIDI_OUT notin eng.kinds
    ui.sync_log(eng.log)
    check ui.log_follow

  test "outgoing only: incoming isn't logged":
    var cfg = default_config(10)
    cfg.system.log_midi = LM_OUT
    var eng = Engine.init(cfg, STD10)
    eng.on_midi_in(cc(1, 5, 127))
    eng.switch_edge(0, true)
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

  test "legacy show_event_log=false loads as none; new key round-trips":
    check load_system("""{"show_event_log": false}""").log_midi == LM_NONE
    check load_system("""{"show_event_log": true}""").log_midi == LM_BOTH
    var s = default_system()
    s.log_midi = LM_IN
    check load_system(system_to_json(s)).log_midi == LM_IN

  test "Display row cycles received -> sent -> sent and received -> off":
    var cfg = default_config()
    var ui = Ui.init()
    ui.push(SC_DISPLAY)
    let its = ui.items(cfg)
    check its[2].label == "MIDI log" and its[2].value == "sent and received"
    ui.sel = 2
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

  test "ready is logged first; disabled switches log nothing":
    var cfg = clovis_comet()          # has a boot message
    cfg.switches[1].send_mode = SEND_DISABLED
    var eng = Engine.init(cfg, STD10)
    eng.send_ready_ping()
    var first = ""
    for e in eng.log.items:
      first = e.text
      break
    check first == "ready  iCap'n v1"
    let before = eng.log.writes
    eng.switch_edge(1, true); eng.switch_edge(1, false)
    check eng.log.writes == before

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

suite "gear presets keep the player's settings":
  test "loading a gear preset replaces the rig, not Display/System prefs":
    var cfg = default_config()
    cfg.system.brightness = 35
    cfg.system.battery_charging = true
    cfg.system.encoder_use = EU_MIDI
    cfg.system.log_midi = LM_IN
    cfg.system.thru_usb = true
    apply_preset(cfg, PRESET_CLOVIS_COMET)
    check cfg.switches[0].label == "VERB"                # the rig changed
    check cfg.system.name == "Clovis"
    check cfg.system.boot_message.len == 1
    check cfg.system.brightness == 35                    # prefs kept
    check cfg.system.battery_charging
    check cfg.system.encoder_use == EU_MIDI
    check cfg.system.log_midi == LM_IN
    check cfg.system.thru_usb

suite "the large status":
  test "one line if it fits; else the page, then the groups, apart at the separators":
    let w = proc (s: string): int = 15 * s.len         # 15 px a character
    check status_lines("Main\nVerse", 225, w) == "Main / Verse"
    check status_lines("Effects\nChorus", 225, w) == "Effects\nChorus"
    check status_lines("Effects\nVerse / Solo / Outro", 225, w) == "Effects\nVerse / Solo\nOutro"
    check status_lines("Verse / Chorus / Solo", 225, w) == "Verse / Chorus\nSolo"
    check status_lines("Delay Mix 64", 225, w) == "Delay Mix 64"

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
    if ui.screen == SC_CONFIRM: ui.click(cfg)          # Yes

  proc pedal_keys(doc: JsonNode): seq[string] =
    for c in std_json.items(doc["controls"]):
      if std_json.has_key(c, "pedal"):
        for k, _ in std_json.pairs(c["pedal"]):
          result.add std_json.get_str(c["kind"]) & " " & k

  proc round_trips(cfg: Config, allowed: openArray[string] = []): bool =
    let ctl = controls_to_json(cfg)
    let sys = std_json.parse_json(system_to_json(cfg.system))
    let doc = document.merge(ctl, nil, sys).doc
    let sp = document.split(doc, std_json.parse_json(ctl))
    var back = cfg
    load_controls(sp.controls, back)
    back.system = load_system(std_json.`$`(document.system_for(sys, doc, sp)))
    result = controls_to_json(back) == ctl and sp.advanced.len == 0 and
             back.system.boot_message == load_system(system_to_json(cfg.system)).boot_message
    for k in doc.pedal_keys:
      if k notin allowed: result = false
    if not result:
      echo "  ", ctl, "\n  ", controls_to_json(back), "\n  ", sp.advanced, " ", doc.pedal_keys

  setup:
    var cfg = clovis_comet()
    var ui = Ui.init()

  test "the shipped presets":
    check round_trips(cfg)
    check round_trips(default_config())

  test "a switch: mode, CC channel, CC, on and off values":
    ui.open_switch_editor(0)
    for _ in 1 .. 3:                                     # toggle, momentary, ... (pad: its own)
      ui.set_row(cfg, AC_SW_MODE, 1)
      if cfg.switches[0].send_mode != SEND_PAD:
        check round_trips(cfg)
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
    cfg.switches[1].on_color = 12
    cfg.switches[1].off_color = 4
    check round_trips(cfg)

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
    ui.pop()
    ui.set_row(cfg, AC_SW_CHANNEL, 17)                   # all the way round: off
    check round_trips(cfg)
    cfg.switches[2].on_messages.add program_change(3, 9)  # a rig's longer list
    check round_trips(cfg)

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

  test "Sends to: USB, MIDI or both, on every control":
    cfg.system.encoder_use = EU_MIDI
    ui.open_switch_editor(0)
    for _ in 1 .. 3:
      ui.set_row(cfg, AC_SW_OUTPUT, 1)
      check round_trips(cfg)
    ui.set_row(cfg, AC_SW_OUTPUT, 1)
    check cfg.switches[0].output == OUT_USB
    ui.open_switch_editor(1)
    ui.set_row(cfg, AC_SW_OUTPUT, 2)                  # another switch on the same channel, elsewhere
    check cfg.switches[1].output == OUT_DIN
    check round_trips(cfg)
    ui.open_encoder_editor()
    ui.set_row(cfg, AC_EN_OUTPUT, 1)
    check round_trips(cfg)
    ui.set_row(cfg, AC_EN_MODE, 1)                    # relative
    check round_trips(cfg)
    ui.open_push_editor()
    ui.set_row(cfg, AC_PU_OUTPUT, 2)
    check round_trips(cfg)
    ui.open_exp_editor(0)
    ui.set_row(cfg, AC_EX_OUTPUT, 1)
    check round_trips(cfg)
    ui.set_row(cfg, AC_EX_MODE, 1)
    check round_trips(cfg)

  test "the encoder's start, and relative mode, leave nothing in `pedal`":
    cfg.system.encoder_use = EU_MIDI
    ui.open_encoder_editor()
    ui.set_row(cfg, AC_EN_INIT, -20)
    let doc = document.merge(controls_to_json(cfg), nil,
                             std_json.parse_json(system_to_json(cfg.system))).doc
    check std_json.`$`(doc["gear"]).contains("\"start\":{\"knobs\":{")    # the knob's start
    check round_trips(cfg)
    ui.set_row(cfg, AC_EN_MODE, 1)
    check cfg.encoder.mode == ENC_RELATIVE
    check round_trips(cfg)

  test "the boot message: set, changed, turned off":
    check cfg.system.boot_message.len == 1               # the Clovis's Loopy resync
    ui.push(SC_SYSTEM)
    ui.sel = ui.row_of(cfg, AC_SYS_BOOTMSG)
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

suite "an advanced encoder's push":
  test "holding it still opens setup":
    var cfg = default_config()
    cfg.encoder.advanced = true
    var ui = Ui.init()
    ui.begin_hold(1000)
    check ui.poll_hold(cfg, 1000 + HOLD_MS.uint32)
    check ui.screen == SC_SETUP
