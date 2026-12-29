## The document as an upload to a pedal with the default config (what the
## simulator boots with), or why it can't be one. The program is verified,
## as the pedal would.

import std/json
import ../../../src/icaptain/rules/[document, program]
import ../../../src/icaptain/[config_json, boards, rig]
import ../../../src/icaptain/models/config
import ./model
from ../../../src/icaptain/models/board import switch_rows
from ../../../src/icaptain/rules/knob_edit import KnobLayout, knob_layout, arranged
import ../../../src/icaptain/ui/learn
from ../../../src/icaptain/models/midi import to_bytes
from ../../../src/icaptain/models/controls import MidiOutput

type Upload* = object
  error*: string           ## "" when it went through
  program*: seq[uint8]
  config*: string
  advanced*: seq[string]   ## controls that run in the program ("switch 3", …)
  more*: seq[string]       ## switches with a record and more steps (UNIFIED-CONFIG.md)
  fingerprint*: uint32     ## the rig's version, as the pedal will compute it (`rig.nim`)

const
  CONFIG_MAX = 16 * 1024 - 12
    ## The most config a pedal takes (io_core's: its flash sector less the header).
  RULES_MAX = 16 * 1024 - 12
    ## ...and the most program (the same). The pedal refuses more over SysEx; the
    ## simulator's engines differ there (the host engine has no flash), so it's
    ## said here, for both. Within these, a rig fits the pedal's heap
    ## (sim/upload_heap_selftest.mjs checks it on the emulator, whose RAM is the
    ## pedal's; the host engine has no such limit).

proc too_big*(n, most: int, what: string): string =
  ## "The rig is too big for the pedal: its settings are 120 bytes over…": in
  ## bytes, which (unlike KB rounded) never say it's as big as what it holds.
  "The rig is too big for the pedal: its " & what & (if what == "program": " is " else: " are ") & $(n - most) & " byte" &
    (if n - most == 1: "" else: "s") & " over what it holds (" & $most & " bytes, about 16 KB)."

proc too_much_memory*(need: int): string =
  ## The program needs more working memory than the pedal gives one, by how much.
  "The rig needs too much memory on the pedal: its memories and timers take " & $need &
    " bytes, " & $(need - WORKING_MEMORY_MAX) & " over the " & $WORKING_MEMORY_MAX &
    " the pedal gives them (fewer would fit)."

proc pedal_upload*(doc: JsonNode): Upload =
  try:
    let d = playable(doc)
    let base = default_config()                 # as rules/upload's default_upload
    let sp = split(d, parse_json(controls_to_json(base)))
    var system = system_for(parse_json(system_to_json(base.system)), d, sp)
    if d{"name"} != nil: system["name"] = d["name"]
    result.program = sp.program
    result.config = build_blob($system, sp.controls, palette_for(d), sp.source)
    result.advanced = sp.advanced
    result.more = sp.more
    result.fingerprint = blob_fingerprint(result.config)
    if result.config.len > CONFIG_MAX:
      result.error = too_big(result.config.len, CONFIG_MAX, "settings")
      return
    if result.program.len > RULES_MAX:
      result.error = too_big(result.program.len, RULES_MAX, "program")
      return
    if result.program.len > 0:
      var bytes = result.program
      let prog =
        when defined(js): Program.init(bytes)
        else: Program.init(cast[ptr UncheckedArray[uint8]](bytes[0].addr), bytes.len)
      if prog.working_memory > WORKING_MEMORY_MAX:     # (the pedal refuses it: `verify`)
        result.error = too_much_memory(prog.working_memory)
        return
      let bad = prog.verify
      if bad != "": result.error = "internal: the program failed verification: " & bad
  except CatchableError as e:
    result.error = e.msg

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
  ## The device has a screen (a home-built pedal may have only LEDs; no device, none).
  drawn.screen

proc check_doc*(doc: JsonNode): string = pedal_upload(doc).error

proc device_problems*(d: JsonNode, dv: Device): seq[Problem] =
  ## The rig's controls the device it's drawn for hasn't (a switch past its count, a
  ## jack, the encoder; with no device, all of the pedal's own): they go to it, and do
  ## nothing there (none of it blocks: the rig may be for another device too).
  let name = if dv.present: "The " & dv.short_name else: "With no device, the rig"
  for c in d{"controls"}.get_elems:
    let s = c.slot_of
    if s.pad != "": continue                              # (a controller's)
    let why = case s.kind
      of "switch":
        if s.index <= dv.switches: "" elif dv.switches == 0: " has no footswitches"
        else: " has " & $dv.switches & " footswitch" & (if dv.switches == 1: "" else: "es")
      of "expression":
        if s.index <= dv.jacks: "" elif dv.jacks == 0: " has no expression jacks"
        else: " has " & $dv.jacks & " expression jack" & (if dv.jacks == 1: "" else: "s")
      of "encoder": (if dv.encoder: "" else: " has no encoder")
      else: ""
    if why == "": continue
    let what = case s.kind
      of "switch": "Footswitch " & $s.index
      of "expression": "Expression jack " & $s.index
      else: "The encoder"
    result.add Problem(what: d.describe(c), text: name & why & ": " & what & " does nothing there.")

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
  let u = pedal_upload(doc)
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
