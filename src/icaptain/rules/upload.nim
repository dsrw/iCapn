## What an upload of a document (dsl/SCHEMA-V1.md) stores, on a pedal that starts
## from the default config: the rules program and the config blob
## (UNIFIED-CONFIG.md, SYSEX.md). The simulator boots with these as if they'd
## been sent, and `rulesc upload` writes them out. Host side only.

import std/json
import ./document
import ../config_json
import ../models/config

proc default_upload*(doc: JsonNode, all_program = false): tuple[program: seq[uint8], config: string] =
  let base = default_config()
  let sp = split(doc, parse_json(controls_to_json(base)), all_program)
  var system = system_for(parse_json(system_to_json(base.system)), doc, sp)
  if doc{"name"} != nil: system["name"] = doc["name"]
  (sp.program, build_blob($system, sp.controls, palette_for(doc), sp.source))
