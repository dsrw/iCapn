## JSON (de)serialization for the config files (SPEC §3a) using `json_min`.
##
## Files on the drive: `system.json`, `controls.json`, `palette.json`,
## `board.json` (optional). `snake_case` keys, colors as "RRGGBB" strings,
## unknown keys are ignored on load (forward-compat). Loaders are total: a
## missing/garbage field falls back to the default rather than raising, so a
## hand-edited file can never brick boot.

import std/strutils
import ./json_min, ./core
import ./models/[config, controls, palette, midi, board, learn]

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
    of MIDI_NOTE_OFF: "note_off")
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
  else: cc(ch, d1, d2)

# --- palette ---------------------------------------------------------------

proc palette_to_json*(p: Palette): string =
  ## {"colors": ["RRGGBB", ...]}: hues at full brightness.
  let root = jobj()
  let arr = jarr()
  for c in p.colors: arr.add jstr(c.to_hex)
  root["colors"] = arr
  root.to_json_string

proc load_palette*(text: openArray[char]): Palette =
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

proc system_to_json*(s: SystemConfig): string =
  let o = jobj()
  o["name"] = jstr(s.name)
  o["switches"] = jbool(s.switches)
  o["unlit_level"] = jint(s.unlit_level)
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
  if s.boot_message.len > 0:
    let bm = jarr()
    for m in s.boot_message: bm.add midi_to_j(m)
    o["boot_message"] = bm
  if s.rig_id.len > 0: o["rig_id"] = jstr(s.rig_id)
  if s.rig_version != 0: o["rig_version"] = jstr(to_hex(s.rig_version))
  if s.rig_edited: o["rig_edited"] = jbool(true)
  o.to_json_string

proc load_system*(text: openArray[char]): SystemConfig =
  result = default_system()
  let parsed = parse_json(text)
  if parsed.is_err: return
  let o = parsed.value
  result.name = o.get_str("name", result.name)
  result.switches = o.get_bool("switches", result.switches)
  result.unlit_level = o.get_int("unlit_level", result.unlit_level).clamp(0, 100)
  let st = o.get_str("status", "")
  for k in StatusShow:
    if st == status_key(k): result.status = k
  result.show_battery = o.get_bool("show_battery", result.show_battery)
  # Older configs stored a show/hide bool.
  if not o.get_bool("show_event_log", true): result.log_midi = LM_NONE
  let lm = o.get_str("log_midi", "")
  for k in LogMidi:
    if lm == log_midi_key(k): result.log_midi = k
  result.battery_charging = o.get_bool("battery_charging", result.battery_charging)
  # Older configs stored a bool: true = brightness, false = MIDI.
  if o.get("encoder_sets_brightness") != nil:
    result.encoder_use =
      if o.get_bool("encoder_sets_brightness", true): EU_BRIGHTNESS else: EU_MIDI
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
  let bm = o.get("boot_message")
  if bm != nil and bm.kind == JArray:
    result.boot_message = @[]
    for m in bm.items: result.boot_message.add midi_from_j(m)
  result.rig_id = o.get_str("rig_id", "")
  for c in o.get_str("rig_version", ""):    # 8 hex digits (a JSON int can't hold it on the pedal)
    let d = (if c in '0'..'9': ord(c) - ord('0') elif c in 'a'..'f': ord(c) - ord('a') + 10
             elif c in 'A'..'F': ord(c) - ord('A') + 10 else: -1)
    if d < 0: result.rig_version = 0; break
    result.rig_version = (result.rig_version shl 4) or uint32(d)
  result.rig_edited = o.get_bool("rig_edited", false)

# --- controls --------------------------------------------------------------

proc switch_to_j(s: Switch): JVal =
  result = jobj()
  if s.label.len > 0: result["label"] = jstr(s.label)
  if s.advanced:
    result["advanced"] = jbool(true)   # the rest is in the advanced source
    return
  result["send_mode"] = jstr(($s.send_mode)[5 .. ^1].to_lower_ascii)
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
    if s.lit_level != FullLevel: result["lit_level"] = jint(s.lit_level)
    if s.unlit_color != 0: result["unlit_color"] = jint(s.unlit_color)
    if s.unlit_level >= 0: result["unlit_level"] = jint(s.unlit_level)

proc parse_send_mode(s: string): SendMode =
  case s
  of "toggle": SEND_TOGGLE
  of "pad": SEND_PAD
  of "disabled": SEND_DISABLED
  else: SEND_MOMENTARY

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
  result.send_mode = parse_send_mode(v.get_str("send_mode", "momentary"))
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
    result.lit_level = v.get_int("lit_level", FullLevel).clamp(0, 100)
    result.unlit_color = v.get_int("unlit_color", 0).clamp(0, PALETTE_MAX_INDEX)
    result.unlit_level = v.get_int("unlit_level", -1).clamp(-1, 100)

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
  if e.advanced:
    result["advanced"] = jbool(true)
    return
  result["mode"] = jstr(case e.mode
    of EXP_MOMENTARY: "momentary"
    of EXP_TOGGLE: "toggle"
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
  if v.get_bool("advanced", false):
    result.advanced = true
    return
  result.mode = (case v.get_str("mode", "continuous")
    of "momentary": EXP_MOMENTARY
    of "toggle": EXP_TOGGLE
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
  if c.learn.len > 0: root["learn"] = jstr(c.learn)   # packed (`models/learn`)
  root.to_json_string

proc load_controls*(text: openArray[char], into: var Config) =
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
  into.learn = ""                      # the rig's: never kept from another one
  let l = root.get("learn")
  if l != nil and l.kind == JString and l.sval.len <= LearnTextMax: into.learn = l.sval

# --- whole-config blob (for flash persistence, SPEC §3) --------------------
#
# A single opaque payload = the three config JSONs, each length-prefixed with a
# 4-hex-digit byte count, then (if there is one) a fourth section: the advanced
# source (UNIFIED-CONFIG.md), kept as bytes and never parsed here. The HAL wraps
# this in a magic+len+hash header when it writes to flash; here we only
# (de)frame it, reusing the per-file loaders so a missing/short section safely
# leaves defaults in place.

const ConfigSections = 3   ## the JSON ones; the advanced source is optional

proc add_frame(blob: var string, s: string) =
  ## A section: its length (4 hex digits), then it (no copies made of it).
  blob.add to_hex(uint16(s.len))
  blob.add s

proc config_blob*(c: Config): string =
  ## Serialize the full user config (system + controls + palette, and the
  ## advanced source if any) to one blob. (Built in place: the advanced source
  ## can be most of it, and the heap is small.)
  let sys = system_to_json(c.system)
  let ctl = controls_to_json(c)
  let pal = palette_to_json(c.palette)
  result = new_string_of_cap(16 + sys.len + ctl.len + pal.len + c.advanced_src.len)
  result.add_frame(sys)
  result.add_frame(ctl)
  result.add_frame(pal)
  if c.advanced_src.len > 0: result.add_frame(c.advanced_src)

type Section = tuple[at, len: int]   ## where a section is in a blob

proc blob_sections(text: openArray[char]): tuple[parts: seq[Section], ok: bool] =
  ## Where a blob's framed sections are (found in place: no copies made); ok is
  ## false if the framing breaks (the sections before the break still count).
  var i = 0
  while i < text.len:
    if i + 4 > text.len: return (result.parts, false)
    var n = 0
    for k in i ..< i + 4:
      let d = case text[k]
        of '0'..'9': ord(text[k]) - ord('0')
        of 'a'..'f': ord(text[k]) - ord('a') + 10
        of 'A'..'F': ord(text[k]) - ord('A') + 10
        else: return (result.parts, false)
      n = n * 16 + d
    i += 4
    if n == 0 or i + n > text.len: return (result.parts, false)
    result.parts.add (i, n)
    i += n
  result.ok = true

template part(text: string, p: Section): untyped = text.to_open_array(p.at, p.at + p.len - 1)

proc load_sections(text: string, parts: seq[Section], into: var Config) =
  if parts.len > 0: into.system = load_system(text.part(parts[0]))
  if parts.len > 1: load_controls(text.part(parts[1]), into)
  if parts.len > 2: into.palette = load_palette(text.part(parts[2]))

proc load_config_blob*(text: string, into: var Config) =
  ## Apply a `config_blob` onto `into`. On any framing error it returns having
  ## applied whatever parsed so far (caller passes a defaults/preset config in).
  let (parts, _) = blob_sections(text)
  load_sections(text, parts, into)
  into.advanced_src = (if parts.len > 3: text[parts[3].at ..< parts[3].at + parts[3].len] else: "")

proc take_config_blob*(text: sink string, into: var Config) =
  ## `load_config_blob`, for a blob that's no longer needed (an upload): its
  ## advanced source is moved out of it in place, not copied, as it can be
  ## most of the blob and the heap is small.
  let (parts, _) = blob_sections(text)
  load_sections(text, parts, into)
  if parts.len > 3:
    let (at, n) = parts[3]
    for k in 0 ..< n: text[k] = text[at + k]     # (down: it's at the end)
    text.set_len(n)
    into.advanced_src = move text
  else:
    into.advanced_src = ""

proc config_blob_valid*(text: string): bool =
  ## A `config_blob` from outside (a SysEx upload): three framed JSON sections,
  ## optionally the advanced source, nothing after them.
  let (parts, ok) = blob_sections(text)
  if not ok or parts.len notin ConfigSections .. ConfigSections + 1: return false
  for k in 0 ..< ConfigSections:
    if parse_json(text.part(parts[k])).is_err: return false
  true

# --- board.json ------------------------------------------------------------

proc pin_from_j(v: JVal, fallback: Pin): Pin =
  if v != nil and v.kind == JInt: v.ival else: fallback

proc load_board_override*(text: string, base: Board): Board =
  ## Overlay a `board.json` onto a base descriptor (SPEC §2b). Only the keys
  ## present are overridden; the rest keep the shipped values. Minimal but
  ## enough for the DIY path to redefine switches/leds/display without a rebuild.
  result = base
  let parsed = parse_json(text)
  if parsed.is_err: return
  let o = parsed.value
  result.name = o.get_str("name", result.name)
  let sw = o.get("switches")
  if sw != nil and sw.kind == JArray:
    result.switches = @[]
    for p in sw.items:
      if p.kind == JInt: result.switches.add p.ival
  let rows = o.get("rows")
  if rows != nil and rows.kind == JArray:
    result.rows = @[]
    for r in rows.items:
      if r.kind != JArray: continue
      var row: seq[int]
      for x in r.items:
        if x.kind == JInt and x.ival >= 0 and x.ival < result.switches.len: row.add x.ival
      if row.len > 0: result.rows.add row
  let leds = o.get("leds")
  if leds != nil:
    result.leds.pin = pin_from_j(leds.get("pin"), result.leds.pin)
    result.leds.per_switch = leds.get_int("per_switch", result.leds.per_switch)
  let disp = o.get("display")
  if disp != nil:
    result.display.present = disp.get_bool("present", result.display.present)
    result.display.driver = disp.get_str("driver", result.display.driver)
    result.display.width = disp.get_int("width", result.display.width)
    result.display.height = disp.get_int("height", result.display.height)
    result.display.label_chars = disp.get_int("label_chars", result.display.label_chars)
    result.display.backlight = pin_from_j(disp.get("backlight"), result.display.backlight)
  let bat = o.get("battery_adc")
  if bat != nil and bat.kind == JInt: result.battery_adc = bat.ival

# --- board serialization + hardware-probe report (SPEC §12b) ---------------

proc board_to_json*(b: Board): string =
  ## Serialize a board descriptor to a candidate `board.json` — the inverse of
  ## `load_board_override` (and a superset: extra keys are ignored on reload).
  ## This is what the Hardware-probe action emits so another model / a DIY build
  ## can be described without a recompile.
  let o = jobj()
  o["name"] = jstr(b.name)
  let sw = jarr()
  for p in b.switches: sw.add jint(p)
  o["switches"] = sw
  let rows = jarr()
  for r in b.switch_rows:
    let row = jarr()
    for x in r: row.add jint(x)
    rows.add row
  o["rows"] = rows
  let leds = jobj()
  leds["pin"] = jint(b.leds.pin)
  leds["per_switch"] = jint(b.leds.per_switch)
  o["leds"] = leds
  let ex = jarr()
  for p in b.expression: ex.add jint(p)
  o["expression"] = ex
  let enc = jobj()
  enc["present"] = jbool(b.encoder.present)
  enc["a"] = jint(b.encoder.a); enc["b"] = jint(b.encoder.b)
  enc["push"] = jint(b.encoder.push)
  o["encoder"] = enc
  let disp = jobj()
  disp["present"] = jbool(b.display.present)
  disp["driver"] = jstr(b.display.driver)
  disp["width"] = jint(b.display.width)
  disp["height"] = jint(b.display.height)
  disp["label_chars"] = jint(b.display.label_chars)
  disp["backlight"] = jint(b.display.backlight)
  o["display"] = disp
  o["battery_adc"] = jint(b.battery_adc)
  # What the editor draws and offers, beyond the pins (load_board_override ignores these).
  o["din"] = jbool(b.din.present)
  o["radio"] = jbool(b.radio.present)
  o.to_json_string

proc probe_report*(b: Board): string =
  ## A human-readable hardware summary followed by the candidate board.json,
  ## written to the USB serial by the Hardware-probe action (SPEC §12b). Pins
  ## that are still unknown read as TBD; intentionally-absent ones as NONE.
  proc pin(p: Pin): string =
    if p == TBD_PIN: "TBD" elif p == NO_PIN: "NONE" else: $p
  var s = "=== iCap'n hardware probe ===\n"
  s.add "board: " & b.name & (if b.is_headless: " (headless)" else: "") & "\n"
  s.add "switches: " & $b.switch_count & "  pins: ["
  for i, p in b.switches:
    if i > 0: s.add ", "
    s.add pin(p)
  s.add "]\n"
  s.add "leds: pin " & pin(b.leds.pin) & ", " & $b.leds.per_switch & "/switch\n"
  s.add "encoder: " & (if b.encoder.present:
    "a " & pin(b.encoder.a) & " b " & pin(b.encoder.b) & " push " & pin(b.encoder.push)
    else: "none") & "\n"
  s.add "expression: ["
  for i, p in b.expression:
    if i > 0: s.add ", "
    s.add pin(p)
  s.add "]\n"
  s.add "display: " & (if b.display.present:
    b.display.driver & " " & $b.display.width & "x" & $b.display.height &
    " bl " & pin(b.display.backlight) else: "none") & "\n"
  s.add "battery_adc: " & pin(b.battery_adc) &
    "  charge_en: " & pin(b.battery_charge_en) & "\n"
  s.add "din: " & (if b.din.present: "tx " & pin(b.din.tx) & " rx " & pin(b.din.rx) else: "none") & "\n"
  s.add "radio: " & (if b.radio.present: "LC12S tx " & pin(b.radio.uart_tx) &
    " rx " & pin(b.radio.uart_rx) & " cs " & pin(b.radio.cs) &
    " set " & pin(b.radio.set_pin) else: "none") & "\n"
  s.add "--- candidate board.json ---\n"
  s.add board_to_json(b) & "\n"
  s
