## The device a rig runs on, as the editor draws it: an iCap'n pedal, a board of
## one's own, or This device (none: the rig runs here, on the app, the plugin or the editor itself). The firmware knows its own
## board (`boards.nim`, READ target 3: `board_to_json`); the rig says which it's
## drawn for in its `editor` block (`editor.board`), which is never sent to the
## pedal, fingerprinted or synced (`rig_key` drops `editor`):
##
## - absent: the STD10 (rigs from before, and the examples);
## - `{"key": "std10"}` (or another shipped board's key, `board_by_key`);
## - `{"key": "none"}`: This device, no hardware: the rig's own controls aren't drawn, only
##   its screen (a real one: this device's), larger, alone in a box of its own;
## - a connected board described in full (`device_json`): its name, its switches'
##   rows, LEDs a switch, jacks, encoder, how much of a label its screen
##   shows (0: no screen), whether it has a battery, DIN jacks and a wireless port.

import std/json
import ../../../src/icaptain/boards
import ../../../src/icaptain/models/board

const
  MAX_SWITCHES* = 16   ## the most switches a rig has (`document.split`)
  MAX_JACKS* = 4       ## the most expression jacks drawn
  NO_DEVICE* = "none"

type Device* = object
  key*: string         ## a shipped board's ("std10", "diy", "s3_devkitc", "s3_supermini"),
                       ## NO_DEVICE, or "" (one described in full)
  name*: string        ## the board's own name ("PaintAudio MIDI Captain STD10")
  rows*: seq[seq[int]] ## its switches (0-based) by row, the furthest row first
  switches*: int
  leds*: int           ## LEDs a switch (the STD10's 3: rings; 1: a dot)
  jacks*: int          ## expression jacks
  encoder*: bool
  label_chars*: int    ## how much of a switch's label its screen shows (0: no screen)
  battery*: bool       ## it has a battery (its charge, on power or not: the Pedal's parts)
  din*: bool           ## DIN MIDI jacks
  wireless*: bool      ## a wireless MIDI port of its own (a radio, BLE MIDI); not the STD10's,
                       ## whose radio is DIN's wire (`din_shares_radio`): as its menus say

const SHIPPED* = [("std10", "STD10"), ("diy", "DIY"), ("s3_devkitc", "ESP32-S3 DevKitC"),
                  ("s3_supermini", "ESP32-S3 SuperMini")]
  ## The shipped boards' keys and short names (boards.nim's BOARDS, in order).

proc present*(dv: Device): bool = dv.key != NO_DEVICE
proc screen*(dv: Device): bool = not dv.present or dv.label_chars > 0
  ## It has a screen of its own (This device: its own, where the rig runs). The editor draws one
  ## for every device all the same (on a headless board, the simulator's as if it had one:
  ## `sim_board_of`), but what needs a real one (the tuner) goes by this.

const LAYOUTS = [("std10", 2, 3)]
  ## Where a shipped board's screen and encoder sit among its switches, as the switch
  ## columns left of each: the STD10's screen between columns 2 and 3 (switches 2, 3, 7
  ## and 8 round it), its encoder between 3 and 4 (3, 4, 8 and 9), as on the pedal (the
  ## simulator page's drawing, `web/pedal/`, from the real unit). The others' aren't known.

proc hardware_layout*(dv: Device): tuple[screen, encoder: int] =
  ## The screen's and the encoder's places, drawn between the switch columns as on the
  ## board (`LAYOUTS`); (0, 0) where they aren't known: drawn as before, the encoder beside
  ## the expression pedals.
  for (k, s, e) in LAYOUTS:
    if k == dv.key and dv.present: return (s, e)

proc device_of*(b: Board, key = ""): Device =
  Device(key: key, name: b.name, rows: b.switch_rows, switches: b.switches.len,
         leds: max(1, b.leds.per_switch), jacks: b.expression.len, encoder: b.encoder.present,
         label_chars: (if b.display.present: b.display.label_chars else: 0), battery: b.battery_adc >= 0,
         din: b.din.present, wireless: b.radio.present and not b.din_shares_radio)

const APP* = "This device"   ## what the editor calls no hardware: the rig runs here (the app, the plugin, the editor)

proc no_device*(): Device = Device(key: NO_DEVICE, name: APP)

proc shipped_key*(name: string): string =
  ## The key of the shipped board named so (a connected one's name), or "".
  for (k, _) in SHIPPED:
    if board_by_key(k).name == name: return k

proc short_name*(dv: Device): string =
  ## What the editor calls it: "STD10", "SuperMini", or its own name.
  if not dv.present: return APP
  for (k, s) in SHIPPED:
    if k == dv.key: return s
  dv.name

proc device_of_json*(j: JsonNode): Device =
  ## A device from the rig's `editor.board`, or from a connected one's READ 3
  ## (`board_to_json`: switches a list of pins, LEDs and display objects).
  if j == nil or j.kind != JObject: return device_of(STD10, "std10")
  let key = j{"key"}.get_str
  if key == NO_DEVICE: return no_device()
  if key != "": return device_of(board_by_key(key), key)
  let named = shipped_key(j{"name"}.get_str)
  if named != "": return device_of(board_by_key(named), named)   # (a shipped board, connected)
  result = Device(name: j{"name"}.get_str("Board"))
  let sw = j{"switches"}
  result.switches = clamp((if sw != nil and sw.kind == JArray: sw.len else: sw.get_int(0)), 0, MAX_SWITCHES)
  for r in j{"rows"}.get_elems:
    var row: seq[int]
    for x in r.get_elems:
      if x.get_int(-1) in 0 ..< result.switches: row.add x.get_int
    if row.len > 0: result.rows.add row
  if result.rows.len == 0:
    var row: seq[int]
    for i in 0 ..< result.switches:
      row.add i
      if row.len == 5:
        result.rows.add row
        row = @[]
    if row.len > 0: result.rows.add row
  let l = j{"leds"}
  result.leds = max(1, (if l != nil and l.kind == JObject: l{"per_switch"}.get_int(1) else: l.get_int(1)))
  let ex = j{"expression"}
  result.jacks = clamp((if ex != nil and ex.kind == JArray: ex.len else: ex.get_int(0)), 0, MAX_JACKS)
  let e = j{"encoder"}
  result.encoder = if e != nil and e.kind == JObject: e{"present"}.get_bool else: e.get_bool
  let d = j{"display"}
  result.label_chars =
    if d != nil and d.kind == JObject: (if d{"present"}.get_bool: d{"label_chars"}.get_int(4) else: 0)
    else: j{"label_chars"}.get_int(0)
  let bat = j{"battery_adc"}                 # (READ 3's pin; the rig's own: `battery`)
  result.battery = if bat != nil: bat.get_int(-1) >= 0 else: j{"battery"}.get_bool(false)
  result.din = j{"din"}.get_bool(false)       # (READ 3's, and the rig's own)
  result.wireless = j{"wireless"}.get_bool(j{"radio"}.get_bool(false))

proc device_json*(dv: Device): JsonNode =
  ## How the rig keeps it: a shipped board's key, or the whole description.
  if dv.key != "": return %*{"key": dv.key}
  result = %*{"name": dv.name, "switches": dv.switches, "rows": dv.rows, "leds": dv.leds,
              "expression": dv.jacks, "encoder": dv.encoder, "label_chars": dv.label_chars,
              "battery": dv.battery, "din": dv.din, "wireless": dv.wireless}

proc same_shape*(a, b: Device): bool =
  ## Drawn alike: the same switches, rows, jacks, encoder and screen.
  a.present == b.present and a.switches == b.switches and a.rows == b.rows and a.jacks == b.jacks and
    a.encoder == b.encoder and (a.label_chars > 0) == (b.label_chars > 0)

proc lacking_parts*(dv: Device): seq[string] =
  ## The Pedal's built-in parts this device hasn't, which pickers don't offer (the
  ## firmware reads them anyway: a battery's charge 100, on power yes, as on a board
  ## without one): with no battery, its charge, on power and has a battery; with no
  ## screen of its own (a headless board), the tuner (nowhere to show it); on This device,
  ## the brightness too (nothing to light).
  if not dv.battery: result.add ["battery", "power", "has_battery"]
  if not dv.screen: result.add "tuner"
  if not dv.present: result.add "brightness"

proc device*(d: JsonNode): Device =
  ## The device the rig is drawn for.
  device_of_json(d{"editor"}{"board"})

proc set_device*(d: JsonNode, dv: Device) =
  if d{"editor"} == nil or d["editor"].kind != JObject: d["editor"] = new_j_object()
  d["editor"]["board"] = device_json(dv)
