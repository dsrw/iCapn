## The document as an upload to a pedal with the default config (what the
## simulator boots with), or why it can't be one (`rules/upload`), and the
## checks the editor makes of it on the device it's drawn for.

import std/[json, strutils]
import ../../../src/icaptain/rules/[document, program, upload]
export upload
import ../../../src/icaptain/[config_json, boards, rig]
import ../../../src/icaptain/models/config
import ./model
from ../../../src/icaptain/models/board import switch_rows
from ../../../src/icaptain/rules/knob_edit import KnobLayout, knob_layout, arranged
import ../../../src/icaptain/ui/learn
from ../../../src/icaptain/models/midi import to_bytes
from ../../../src/icaptain/models/controls import MidiOutput

proc program_states*(bytes: seq[uint8]): seq[tuple[id: string, names: seq[string]]] =
  ## The program's memories by number, as the pedal's stream numbers them:
  ## each one's id (`gear.part`: `drive.on`, `amp.option`, `amp.volume`, ...) and, for
  ## one with names (an option), its values' names.
  if bytes.len == 0: return
  var b = bytes
  let p =
    when defined(js): Program.init(b)
    else: Program.init(cast[ptr UncheckedArray[uint8]](b[0].addr), b.len)
  for s in 0 ..< p.count(H_STATES):
    var names: seq[string]
    if p.state_type(s) == ST_ENUM:
      for k in 0 .. p.state_max(s): names.add p.str(p.state_names(s) + k)
    result.add (p.str(p.state_id(s)), names)

var drawn* = device_of(STD10, "std10")
  ## The device the open rig is drawn for (`device`; the editor sets it as the rig
  ## changes): its screen and switches are what the checks below go by.

proc label_chars*(): int =
  ## How much of a switch's label the device shows (one with no screen: the STD10's,
  ## for a rig moved to one).
  if drawn.label_chars > 0: drawn.label_chars else: STD10.display.label_chars

proc board_rows*(): seq[seq[int]] =
  ## The device's switches by row (0-based), the furthest row first (none: the STD10's).
  if drawn.switches > 0: drawn.rows else: STD10.switch_rows

proc knob_layout_for*(sw, knobs: int, arrows = (-1, -1), places: seq[int] = @[]): KnobLayout =
  ## Which switches step and pick knobs while switch `sw` (1-based) edits
  ## `knobs` knobs (`rules/knob_edit`), with the places the rig gives (0-based).
  arranged(board_rows(), sw - 1, knobs, arrows, places)

proc has_screen*(): bool =
  ## The device has a screen of its own (a home-built pedal may have only LEDs; This device has its own): what the Screen settings and the tuner go by.
  drawn.screen

proc check_doc*(doc: JsonNode): string = upload(doc).error

proc device_problems*(d: JsonNode, dv: Device): seq[Problem] =
  ## The rig's controls the device it's drawn for hasn't (a switch past its count, a
  ## jack, the encoder; This device: all of the pedal's own), and, on one with no
  ## screen of its own, what opens or reads the tuner: they go to it, and do nothing
  ## there (none of it blocks: the rig may be for another device too).
  let name = if dv.present: "The " & dv.short_name else: "This device"
  if not dv.screen:
    let no_tuner = name & " has no screen: its tuner shows nowhere there."
    var at: seq[string]
    for (root, xs) in d.part_lists:
      let what = d.part_steps_words(root)[0]
      if (root.is_tuner_steps and xs.len > 0 or PEDAL_TUNER in pedal_refs(xs)) and what notin at: at.add what
    for (key, xs) in d.doc_lists:
      let what = key.split(':')[0]
      if PEDAL_TUNER in pedal_refs(xs) and what notin at: at.add what
    for gid in d.group_ids:
      if d.group(gid){"sets"}{PEDAL_ID}{PEDAL_TUNER} != nil: at.add "group " & gid
    for c in d{"controls"}.get_elems:
      if PEDAL_TUNER in pedal_refs(c): at.add d.describe(c)
    for what in at: result.add Problem(what: what, text: no_tuner)
  for c in d{"controls"}.get_elems:
    let s = c.slot_of
    if s.pad != "": continue                              # (a controller's)
    let why = case s.kind
      of "switch":
        if s.index <= dv.switches: "" elif dv.switches == 0: " has no footswitches"
        else: " has " & $dv.switches & " footswitch" & (if dv.switches == 1: "" else: "es")
      of "expression":
        if s.index <= dv.jacks: "" elif dv.jacks == 0: " has no expression pedals"
        else: " has " & $dv.jacks & " expression pedal" & (if dv.jacks == 1: "" else: "s")
      of "encoder": (if dv.encoder: "" else: " has no encoder")
      else: ""
    if why == "": continue
    let what = case s.kind
      of "switch": "Footswitch " & $s.index
      of "expression": "Expression pedal " & $s.index
      else: "The encoder"
    let p = Problem(what: d.describe(c), text: name & why & ". " & what & " does nothing there.")
    if p notin result: result.add p                       # (a switch set up on several pages: said once)

type LearnRow* = object
  ## One message MIDI learn offers, as the pedal has it (`ui/learn`).
  index*: int              ## its place in the pedal's list (SHOW's index)
  gear*, part*: string
  text*: string            ## "CC 25 = 127", as the pedal shows it
  detail*: string          ## "Channel 1"
  msgs*: seq[seq[int]]     ## what it sends, as bytes

proc learn_rows*(doc: JsonNode): seq[LearnRow] =
  ## Everything the pedal's MIDI learn offers for this rig, in its order:
  ## the pedal's own code, on the config it takes.
  let u = upload(doc)
  if u.error != "": return
  var c = default_config()
  load_config_blob(u.config, c)
  for i, e in learn_list(c):
    var r = LearnRow(index: i, gear: e.gear, part: e.part, detail: detail_text(e),
                     text: if e.msgs.len > 0: message_text(e.msgs[0]) else: "")
    for m in e.msgs:
      var b: seq[int]
      for x in m.to_bytes: b.add int(x)
      r.msgs.add b
    result.add r
