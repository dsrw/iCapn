## The board descriptor as JSON: what the pedal reports (`board_to_json`, the
## hardware probe's report) and a `board.json` override (`load_board_override`;
## nothing loads one on the device yet).

import ./json_min, ./core
import ./models/board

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
  result.usb_vbus_en = pin_from_j(o.get("usb_vbus_en"), result.usb_vbus_en)

proc board_from_description*(text: string, base: Board): Board =
  ## A board as the editor describes one to simulate (its `device_json`: a name; the
  ## switches, jacks and LEDs a switch as counts or pin lists; rows; the encoder; how
  ## much of a label its screen shows, 0 none; a battery), over `base` for the rest
  ## (DIN, the radio). The host engine's: no pins matter there, so counts get
  ## numbered ones.
  result = base
  let parsed = parse_json(text)
  if parsed.is_err: return
  let o = parsed.value
  proc pins(v: JVal, most: int): seq[Pin] =
    let n = if v == nil: 0 elif v.kind == JArray: v.items.len elif v.kind == JInt: v.ival else: 0
    for i in 0 ..< clamp(n, 0, most): result.add Pin(i)
  result.name = o.get_str("name", "Board")
  result.switches = pins(o.get("switches"), 16)
  result.rows = @[]
  let rows = o.get("rows")
  if rows != nil and rows.kind == JArray:
    for r in rows.items:
      if r.kind != JArray: continue
      var row: seq[int]
      for x in r.items:
        if x.kind == JInt and x.ival >= 0 and x.ival < result.switches.len: row.add x.ival
      if row.len > 0: result.rows.add row
  result.expression = pins(o.get("expression"), 4)
  let leds = o.get("leds")
  result.leds.per_switch = max(1, if leds != nil and leds.kind == JInt: leds.ival
                                  elif leds != nil and leds.kind == JObject: leds.get_int("per_switch", 1) else: 1)
  let enc = o.get("encoder")
  result.encoder.present = enc != nil and ((enc.kind == JBool and enc.bval) or
                                           (enc.kind == JObject and enc.get_bool("present", false)))
  let chars = o.get_int("label_chars", 0)
  result.display.present = chars > 0
  if chars > 0: result.display.label_chars = chars
  result.battery_adc = if o.get_bool("battery", false): base.battery_adc.max(0) else: NO_PIN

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
  o["usb_vbus_en"] = jint(b.usb_vbus_en)
  # What the editor draws and offers, beyond the pins (load_board_override ignores these).
  o["din"] = jbool(b.din.present)
  o["radio"] = jbool(b.radio.present)
  if b.radio.present and b.radio.kind == RK_BLE_MIDI:
    o["radio_kind"] = jstr("ble")       # Bluetooth LE MIDI: no Wireless ID to set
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
  s.add "usb_vbus_en: " & pin(b.usb_vbus_en) & "\n"
  s.add "din: " & (if b.din.present: "tx " & pin(b.din.tx) & " rx " & pin(b.din.rx) else: "none") & "\n"
  s.add "radio: " & (if b.radio.present and b.radio.kind == RK_BLE_MIDI: "BLE MIDI"
    elif b.radio.present: "LC12S tx " & pin(b.radio.uart_tx) &
    " rx " & pin(b.radio.uart_rx) & " cs " & pin(b.radio.cs) &
    " set " & pin(b.radio.set_pin) else: "none") & "\n"
  s.add "--- candidate board.json ---\n"
  s.add board_to_json(b) & "\n"
  s
