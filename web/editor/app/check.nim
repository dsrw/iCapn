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
