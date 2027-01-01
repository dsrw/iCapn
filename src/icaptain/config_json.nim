## The config as JSON (SPEC §3a), for the editor, the tools and the tests: the
## pedal itself never reads or writes JSON config (it stores and exchanges the
## binary form, `config_io`). `snake_case` keys, colors as "RRGGBB" strings,
## unknown keys are ignored on load. Loaders are total: a missing/garbage field
## falls back to the default rather than raising.

import std/strutils
import ./json_min, ./core
import ./models/[config, controls, palette, midi, learn]
import ./config_io, ./jack_input
export config_io

# --- small helpers ---------------------------------------------------------

proc chan_to_j(c: MidiChannel): JVal = jint(int(c))

proc chan_from_j(v: JVal, fallback: MidiChannel = 1): MidiChannel =
  ## A record's channel, 1..16. (Anything else, the old "default" included, is 1.)
  if v != nil and v.kind == JInt and v.ival in 1 .. 16: MidiChannel(v.ival) else: fallback

proc midi_to_j(m: MidiMsg): JVal =
  result = jobj()
  result["type"] = jstr(case m.kind
    of MIDI_CC: "cc"
    of MIDI_PROGRAM_CHANGE: "pc"
    of MIDI_NOTE_ON: "note_on"
    of MIDI_NOTE_OFF: "note_off"
    of MIDI_REALTIME: "realtime")
  result["channel"] = jint(int(m.channel))
  result["data1"] = jint(int(m.data1))
  if m.kind != MIDI_PROGRAM_CHANGE: result["data2"] = jint(int(m.data2))   # a PC has one data byte

proc midi_from_j(v: JVal): MidiMsg =
  let ch = v.get_int("channel", 1).clamp(1, 16)
  let d1 = uint8(v.get_int("data1", 0).clamp(0, 127))
  let d2 = uint8(v.get_int("data2", 0).clamp(0, 127))
  case v.get_str("type", "cc")
  of "pc": program_change(ch, d1)
  of "note_on": note_on(ch, d1, d2)
  of "note_off": note_off(ch, d1, d2)
  of "realtime": realtime_msg(uint8(v.get_int("data1", 0xFA).clamp(0xFA, 0xFC)))
  else: cc(ch, d1, d2)

# --- palette ---------------------------------------------------------------

proc palette_to_json*(p: Palette): string =
  ## {"colors": ["RRGGBB", ...]}: hues at full brightness.
  let root = jobj()
  let arr = jarr()
  for c in p.colors: arr.add jstr(c.to_hex)
  root["colors"] = arr
  root.to_json_string

proc load_palette*(text: open_array[char]): Palette =
  let parsed = parse_json(text)
  if parsed.is_err: return default_palette()
  let arr = parsed.value.get("colors")
  if arr == nil or arr.kind != JArray: return default_palette()
  for c in arr.items:
    if result.colors.len >= PALETTE_MAX_INDEX: break
    if c.kind == JString: result.colors.add parse_hex(c.sval)
  if result.colors.len == 0: return default_palette()

# --- system ----------------------------------------------------------------

proc log_midi_key(l: LogMidi): string =
  case l
  of LM_IN: "in"
  of LM_OUT: "out"
  of LM_BOTH: "both"
  of LM_NONE: "none"

proc encoder_use_key(u: EncoderUse): string =
  case u
  of EU_BRIGHTNESS: "brightness"
  of EU_LOG: "log"
  of EU_MIDI: "midi"
  of EU_PAGE: "page"

proc status_key(s: StatusShow): string =
  case s
  of SS_ALWAYS: "always"
  of SS_CHANGES: "changes"
  of SS_OFF: "off"

proc usb_role_key*(r: UsbRole): string =
  case r
  of UR_COMPUTER: "computer"
  of UR_GEAR: "gear"

proc system_to_json*(s: SystemConfig): string =
  let o = jobj()
  o["name"] = jstr(s.name)
  o["switches"] = jbool(s.switches)
  o["off_level"] = jint(s.off_level)
  o["status"] = jstr(status_key(s.status))
  o["show_battery"] = jbool(s.show_battery)
  o["log_midi"] = jstr(log_midi_key(s.log_midi))
  o["battery_charging"] = jbool(s.battery_charging)
  o["encoder_use"] = jstr(encoder_use_key(s.encoder_use))
  o["brightness"] = jint(s.brightness)
  o["max_brightness"] = jint(s.max_brightness)
  o["min_brightness"] = jint(s.min_brightness)
  o["thru_usb"] = jbool(s.thru_usb)
  o["thru_din"] = jbool(s.thru_din)
  o["radio_on"] = jbool(s.radio_on)
  o["radio_id"] = jint(s.radio_id)
  o["usb_role"] = jstr(usb_role_key(s.usb_role))
  o["tempo"] = jint(s.tempo)
  if s.clock_usb: o["clock_usb"] = jbool(true)
  if s.clock_din: o["clock_din"] = jbool(true)
  if s.clock_air: o["clock_air"] = jbool(true)
  if s.boot_message.len > 0:
    let bm = jarr()
    for m in s.boot_message: bm.add midi_to_j(m)
    o["boot_message"] = bm
  if s.group_names.len > 0:
    let gn = jarr()
    for n in s.group_names: gn.add jstr(n)
    o["group_names"] = gn
  if s.rig_id.len > 0: o["rig_id"] = jstr(s.rig_id)
  if s.rig_version != 0: o["rig_version"] = jstr(to_hex(s.rig_version))
  if s.rig_edited: o["rig_edited"] = jbool(true)
  o.to_json_string

proc load_system*(text: open_array[char]): SystemConfig =
  result = default_system()
  let parsed = parse_json(text)
  if parsed.is_err: return
  let o = parsed.value
  result.name = o.get_str("name", result.name)
  result.switches = o.get_bool("switches", result.switches)
  result.off_level = o.get_int("off_level", result.off_level).clamp(0, 100)
  let st = o.get_str("status", "")
  for k in StatusShow:
    if st == status_key(k): result.status = k
  result.show_battery = o.get_bool("show_battery", result.show_battery)
  let lm = o.get_str("log_midi", "")
  for k in LogMidi:
    if lm == log_midi_key(k): result.log_midi = k
  result.battery_charging = o.get_bool("battery_charging", result.battery_charging)
  let eu = o.get_str("encoder_use", "")
  for k in EncoderUse:
    if eu == encoder_use_key(k): result.encoder_use = k
  result.brightness = o.get_int("brightness", result.brightness).clamp(0, 100)
  result.max_brightness = o.get_int("max_brightness", result.max_brightness).clamp(0, 100)
  result.min_brightness = o.get_int("min_brightness", result.min_brightness).clamp(0, 100)
  result.thru_usb = o.get_bool("thru_usb", result.thru_usb)
  result.thru_din = o.get_bool("thru_din", result.thru_din)
  result.radio_on = o.get_bool("radio_on", result.radio_on)
  result.radio_id = o.get_int("radio_id", result.radio_id).clamp(0, 255)
  let ur = o.get_str("usb_role", "")
  for k in UsbRole:
    if ur == usb_role_key(k): result.usb_role = k
  result.tempo = o.get_int("tempo", result.tempo).clamp(MIN_BPM, MAX_BPM)
  result.clock_usb = o.get_bool("clock_usb", false)
  result.clock_din = o.get_bool("clock_din", false)
  result.clock_air = o.get_bool("clock_air", false)
  let bm = o.get("boot_message")
  if bm != nil and bm.kind == JArray:
    result.boot_message = @[]
    for m in bm.items: result.boot_message.add midi_from_j(m)
  let gn = o.get("group_names")
  if gn != nil and gn.kind == JArray:
    for n in gn.items: result.group_names.add(if n.kind == JString: n.sval else: "")
    trim_group_names(result.group_names)
  result.rig_id = o.get_str("rig_id", "")
  for c in o.get_str("rig_version", ""):    # 8 hex digits (a JSON int can't hold it on the pedal)
    let d = (if c in '0'..'9': ord(c) - ord('0') elif c in 'a'..'f': ord(c) - ord('a') + 10
             elif c in 'A'..'F': ord(c) - ord('A') + 10 else: -1)
    if d < 0: result.rig_version = 0; break
    result.rig_version = (result.rig_version shl 4) or uint32(d)
  result.rig_edited = o.get_bool("rig_edited", false)

# --- controls --------------------------------------------------------------

proc send_mode_key*(m: SendMode): string =
  ## A switch's mode as controls.json says it.
  case m
  of SEND_MOMENTARY: "momentary"
  of SEND_TOGGLE: "toggle"
  of SEND_PAD: "pad"
  of SEND_DISABLED: "disabled"
  of SEND_NEXT_PAGE: "next_page"
  of SEND_PREV_PAGE: "prev_page"
  of SEND_GO_PAGE: "go_page"
  of SEND_TUNER: "tuner"
  of SEND_TAP: "tap_tempo"

proc switch_to_j(s: Switch): JVal =
  result = jobj()
  if s.label.len > 0: result["label"] = jstr(s.label)
  if s.advanced:
    result["advanced"] = jbool(true)   # the rest is in the advanced source
    return
  if s.paged: result["paged"] = jbool(true)
  result["send_mode"] = jstr(send_mode_key(s.send_mode))
  if s.send_mode in QUIET_MODES:
    if s.send_mode == SEND_GO_PAGE: result["page"] = jint(s.to_page)
    result["color"] = jint(s.color)
    if s.on_level != FULL_LEVEL: result["on_level"] = jint(s.on_level)
    if s.off_color != 0: result["off_color"] = jint(s.off_color)
    if s.off_level >= 0: result["off_level"] = jint(s.off_level)
    if s.send_mode == SEND_TAP or s.tempo_light: result["tempo_light"] = jbool(s.tempo_light)
    return
  result["channel"] = chan_to_j(s.channel)
  if s.send_mode == SEND_PAD:
    let pad = jobj()
    pad["bank"] = jstr(if s.pad.bank_b: "B" else: "A")
    pad["index"] = jint(int(s.pad.index))
    result["pad"] = pad
  else:
    result["cc"] = jint(int(s.cc))
    result["cc_enabled"] = jbool(s.cc_enabled)
    if s.on_value != 127: result["on_value"] = jint(int(s.on_value))
    if s.off_value != 0: result["off_value"] = jint(int(s.off_value))
    if s.on_messages.len > 0 or s.off_messages.len > 0:
      let on = jarr()
      for m in s.on_messages: on.add midi_to_j(m)
      let off = jarr()
      for m in s.off_messages: off.add midi_to_j(m)
      result["on_messages"] = on
      result["off_messages"] = off
    result["feedback_mode"] = jstr(($s.feedback_mode)[3 .. ^1].to_lower_ascii)
    result["color"] = jint(s.color)
    if s.on_level != FULL_LEVEL: result["on_level"] = jint(s.on_level)
    if s.off_color != 0: result["off_color"] = jint(s.off_color)
    if s.off_level >= 0: result["off_level"] = jint(s.off_level)
    if s.group > 0 and s.send_mode in {SEND_TOGGLE, SEND_MOMENTARY}: result["group"] = jint(s.group)
    if s.tempo_light and s.send_mode != SEND_DISABLED: result["tempo_light"] = jbool(true)

proc parse_send_mode(s: string): SendMode =
  result = SEND_MOMENTARY
  for m in SendMode:
    if s == send_mode_key(m): return m

proc parse_feedback(s: string): FeedbackMode =
  case s
  of "auto": FB_AUTO
  of "disabled": FB_DISABLED
  else: FB_MIDI

proc switch_from_j(v: JVal, idx: int): Switch =
  result = default_switch(uint8((idx + 1) and 0x7F))
  result.label = v.get_str("label", "")
  if v.get_bool("advanced", false):
    result.advanced = true
    return
  result.paged = v.get_bool("paged", false)
  result.send_mode = parse_send_mode(v.get_str("send_mode", "momentary"))
  if result.send_mode in QUIET_MODES:
    result.to_page = v.get_int("page", 0).clamp(0, MAX_PAGES - 1)
    result.color = v.get_int("color", 0).clamp(0, PALETTE_MAX_INDEX)
    result.on_level = v.get_int("on_level", FULL_LEVEL).clamp(0, 100)
    result.off_color = v.get_int("off_color", 0).clamp(0, PALETTE_MAX_INDEX)
    result.off_level = v.get_int("off_level", -1).clamp(-1, 100)
    result.tempo_light = v.get_bool("tempo_light", result.send_mode == SEND_TAP)   # (a Tap tempo switch's: on)
    return
  result.channel = chan_from_j(v.get("channel"))
  if result.send_mode == SEND_PAD:
    let pad = v.get("pad")
    let bank_b = (pad != nil) and pad.get_str("bank", "A") == "B"
    let pi = (if pad != nil: pad.get_int("index", 1) else: 1).clamp(1, 8)
    result.pad = pad_addr(bank_b, pi)
  else:
    result.cc = uint8(v.get_int("cc", int(result.cc)).clamp(0, 127))
    result.cc_enabled = v.get_bool("cc_enabled", true)
    result.on_value = uint8(v.get_int("on_value", 127).clamp(0, 127))
    result.off_value = uint8(v.get_int("off_value", 0).clamp(0, 127))
    let on = v.get("on_messages")
    if on != nil and on.kind == JArray:
      for m in on.items: result.on_messages.add midi_from_j(m)
    let off = v.get("off_messages")
    if off != nil and off.kind == JArray:
      for m in off.items: result.off_messages.add midi_from_j(m)
    result.feedback_mode = parse_feedback(v.get_str("feedback_mode", "midi"))
    result.color = v.get_int("color", result.color).clamp(0, PALETTE_MAX_INDEX)
    result.on_level = v.get_int("on_level", FULL_LEVEL).clamp(0, 100)
    result.off_color = v.get_int("off_color", 0).clamp(0, PALETTE_MAX_INDEX)
    result.off_level = v.get_int("off_level", -1).clamp(-1, 100)
    if result.send_mode in {SEND_TOGGLE, SEND_MOMENTARY}:
      result.group = v.get_int("group", 0).clamp(0, MAX_SWITCH_GROUPS)
    result.tempo_light = result.send_mode != SEND_DISABLED and v.get_bool("tempo_light", false)

proc encoder_to_j(e: Encoder): JVal =
  result = jobj()
  if e.advanced:
    result["advanced"] = jbool(true)
    return
  result["mode"] = jstr(if e.mode == ENC_RELATIVE: "relative" else: "absolute")
  result["channel"] = chan_to_j(e.channel)
  result["cc"] = jint(int(e.cc))
  result["min"] = jint(e.min)
  result["max"] = jint(e.max)
  result["init"] = jint(e.init)
  result["feedback_mode"] = jstr(($e.feedback_mode)[3 .. ^1].to_lower_ascii)

proc encoder_from_j(v: JVal): Encoder =
  result = default_encoder()
  if v == nil: return
  if v.get_bool("advanced", false):
    result.advanced = true
    return
  result.mode = (if v.get_str("mode", "absolute") == "relative": ENC_RELATIVE else: ENC_ABSOLUTE)
  result.channel = chan_from_j(v.get("channel"))
  result.cc = uint8(v.get_int("cc", int(result.cc)).clamp(0, 127))
  result.min = v.get_int("min", result.min).clamp(0, 127)
  result.max = v.get_int("max", result.max).clamp(0, 127)
  result.init = v.get_int("init", result.init).clamp(0, 127)
  result.feedback_mode = parse_feedback(v.get_str("feedback_mode", "disabled"))

proc push_to_j(p: Push): JVal =
  result = jobj()
  result["send_mode"] = jstr(case p.send_mode
    of PUSH_TOGGLE: "toggle"
    of PUSH_DISABLED: "disabled"
    else: "momentary")
  result["channel"] = chan_to_j(p.channel)
  result["cc"] = jint(int(p.cc))
  result["feedback_mode"] = jstr(($p.feedback_mode)[3 .. ^1].to_lower_ascii)

proc push_from_j(v: JVal): Push =
  result = default_push()
  if v == nil: return
  result.send_mode = (case v.get_str("send_mode", "momentary")
    of "toggle": PUSH_TOGGLE
    of "disabled": PUSH_DISABLED
    else: PUSH_MOMENTARY)
  result.channel = chan_from_j(v.get("channel"))
  result.cc = uint8(v.get_int("cc", int(result.cc)).clamp(0, 127))
  result.feedback_mode = parse_feedback(v.get_str("feedback_mode", "disabled"))

proc exp_to_j(e: Expression): JVal =
  result = jobj()
  if e.curve != CURVE_LINEAR: result["curve"] = jstr(curve_word(e.curve))
  if e.advanced:
    result["advanced"] = jbool(true)
    return
  result["mode"] = jstr(case e.mode
    of EXP_MOMENTARY: "momentary"
    of EXP_TOGGLE: "toggle"
    of EXP_DISABLED: "disabled"
    else: "continuous")
  result["channel"] = chan_to_j(e.channel)
  result["cc"] = jint(int(e.cc))
  result["cal_min"] = jint(e.cal_min)
  result["cal_max"] = jint(e.cal_max)
  result["min"] = jint(e.min)
  result["max"] = jint(e.max)
  result["feedback_mode"] = jstr(($e.feedback_mode)[3 .. ^1].to_lower_ascii)

proc exp_from_j(v: JVal, idx: int): Expression =
  result = default_expression(uint8(25 + idx), EXP_CONTINUOUS)
  result.curve = parse_curve(v.get_str("curve", "linear"))
  if v.get_bool("advanced", false):
    result.advanced = true
    return
  result.mode = (case v.get_str("mode", "continuous")
    of "momentary": EXP_MOMENTARY
    of "toggle": EXP_TOGGLE
    of "disabled": EXP_DISABLED
    else: EXP_CONTINUOUS)
  result.channel = chan_from_j(v.get("channel"))
  result.cc = uint8(v.get_int("cc", int(result.cc)).clamp(0, 127))
  result.cal_min = v.get_int("cal_min", result.cal_min)
  result.cal_max = v.get_int("cal_max", result.cal_max)
  result.min = v.get_int("min", 0).clamp(0, 127)
  result.max = v.get_int("max", 127).clamp(0, 127)
  result.feedback_mode = parse_feedback(v.get_str("feedback_mode", "disabled"))

proc controls_to_json*(c: Config): string =
  let root = jobj()
  let sw = jarr()
  for s in c.switches: sw.add switch_to_j(s)
  root["switches"] = sw
  root["encoder"] = encoder_to_j(c.encoder)
  root["push"] = push_to_j(c.push)
  let ex = jarr()
  for e in c.expression: ex.add exp_to_j(e)
  root["expression"] = ex
  if c.pages.len > 0:
    # The rig's pages: each one's id and name, and past the first, the records
    # its paged switches have there (by switch; {} for one that's the same on
    # every page).
    let pages = jarr()
    for p, pg in c.pages:
      let o = jobj()
      o["id"] = jstr(pg.id)
      o["name"] = jstr(pg.name)
      if p > 0 and c.pages.len >= 2:
        let recs = jarr()
        for i in 0 ..< c.switches.len:
          if c.switches[i].paged and not c.switches[i].advanced and i < pg.switches.len:
            var s = pg.switches[i]
            s.paged = true
            recs.add switch_to_j(s)
          else: recs.add jobj()
        o["switches"] = recs
      pages.add o
    root["pages"] = pages
  if c.learn.len > 0: root["learn"] = jstr(c.learn)   # packed (`models/learn`)
  root.to_json_string

proc load_controls*(text: open_array[char], into: var Config) =
  ## Populate switches/encoder/push/expression from `controls.json`. Leaves the
  ## existing defaults in place for anything missing.
  let parsed = parse_json(text)
  if parsed.is_err: return
  let root = parsed.value
  let sw = root.get("switches")
  if sw != nil and sw.kind == JArray:
    into.switches = @[]
    for i, s in sw.items: into.switches.add switch_from_j(s, i)
  into.encoder = encoder_from_j(root.get("encoder"))
  into.push = push_from_j(root.get("push"))
  let ex = root.get("expression")
  if ex != nil and ex.kind == JArray:
    into.expression = @[]
    for i, e in ex.items: into.expression.add exp_from_j(e, i)
  into.pages = @[]
  let pages = root.get("pages")
  if pages != nil and pages.kind == JArray:
    for p, o in pages.items:
      if p >= MAX_PAGES: break
      var pg = Page(id: o.get_str("id", ""), name: o.get_str("name", ""))
      if p > 0:
        let recs = o.get("switches")
        for i in 0 ..< into.switches.len:
          let r = if recs != nil and recs.kind == JArray and i < recs.items.len: recs.items[i] else: nil
          if r != nil and r.kind == JObject and r.get("send_mode") != nil:
            pg.switches.add switch_from_j(r, i)
            pg.switches[^1].paged = true
          else: pg.switches.add default_switch(uint8(i + 1))
      into.pages.add pg
  if into.pages.len < 2:
    for s in into.switches.mitems: s.paged = false
  else: into.fit_pages()
  into.learn = ""                      # the rig's: never kept from another one
  let l = root.get("learn")
  if l != nil and l.kind == JString and l.sval.len <= LEARN_TEXT_MAX: into.learn = l.sval

