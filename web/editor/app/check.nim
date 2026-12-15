## The document as an upload to a pedal with the default config (what the
## simulator boots with), or why it can't be one. The program is verified,
## as the pedal would.

import std/json
import ../../../src/icaptain/rules/[document, program]
import ../../../src/icaptain/[config_io, boards, rig]
import ../../../src/icaptain/models/config
import ./model
from ../../../src/icaptain/models/board import switch_rows
from ../../../src/icaptain/rules/knob_edit import KnobLayout, knob_layout

type Upload* = object
  error*: string           ## "" when it went through
  program*: seq[uint8]
  config*: string
  advanced*: seq[string]   ## controls that run in the program ("switch 3", …)
  fingerprint*: uint32     ## the rig's version, as the pedal will compute it (`rig.nim`)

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
    result.fingerprint = blob_fingerprint(result.config)
    if result.program.len > 0:
      var bytes = result.program
      let prog =
        when defined(js): Program.init(bytes)
        else: Program.init(cast[ptr UncheckedArray[uint8]](bytes[0].addr), bytes.len)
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

proc label_chars*(): int =
  ## How much of a switch's label the pedal shows: its board's (the STD10's
  ## until the editor reads a connected pedal's).
  DEFAULT_BOARD.display.label_chars

proc board_rows*(): seq[seq[int]] =
  ## The board's switches by row (0-based), the furthest row first.
  DEFAULT_BOARD.switch_rows

proc knob_layout_for*(sw, knobs: int): KnobLayout =
  ## Which switches step and pick knobs while switch `sw` (1-based) edits
  ## `knobs` knobs (`rules/knob_edit`).
  knob_layout(board_rows(), sw - 1, knobs)

proc has_screen*(): bool =
  ## The board has a screen (a home-built pedal may have only LEDs).
  DEFAULT_BOARD.display.present

proc check_doc*(doc: JsonNode): string = pedal_upload(doc).error
