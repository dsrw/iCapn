## What an upload of a whole-pedal document stores, on a pedal that starts
## from the default config: the rules program and the config blob
## (UNIFIED-CONFIG.md, SYSEX.md). The simulator boots with these as if they'd
## been sent, and `rulesc upload` writes them out. Host side only.

import std/json
import ./document
import ../config_io
import ../models/config

proc default_upload*(doc: JsonNode): tuple[program: seq[uint8], config: string] =
  let base = default_config()
  var system = parse_json(system_to_json(base.system))
  let dev = doc{"device"}
  if dev{"default_channel"} != nil: system["default_channel"] = dev["default_channel"]
  if dev{"name"} != nil: system["name"] = dev["name"]
  let sp = split(doc, parse_json(controls_to_json(base)), system{"default_channel"}.get_int(1))
  (sp.program, build_blob($system, sp.controls, palette_to_json(base.palette), sp.source))
