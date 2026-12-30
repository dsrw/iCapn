## What an upload of a document (dsl/SCHEMA-V1.md) stores, on a pedal that starts
## from the default config: the rules program and the config blob
## (UNIFIED-CONFIG.md, SYSEX.md), or why it can't be one. Every upload is made
## here, the same way: the editor's (to a pedal and to the simulator), `rulesc
## upload`, the demo rigs the firmware carries (tools/demo_rigs.nim) and the tests.
## The document goes as `playable` has it (unfinished steps left out), and the
## program is verified, as the pedal would. Host side only.

import std/json
import ./[document, program, playable]
import ../[config_json, rig]
import ../models/config

type Upload* = object
  error*: string           ## "" when it went through
  program*: seq[uint8]
  config*: string
  advanced*: seq[string]   ## controls that run in the program ("switch 3", …)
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

proc upload*(doc: JsonNode, all_program = false): Upload =
  ## The document as an upload (`error` says why it can't be one). `all_program`:
  ## every control the program's, no records (`split`'s; tests/test_both_ways.nim).
  try:
    let d = playable(doc)
    let base = default_config()
    let sp = split(d, parse_json(controls_to_json(base)), all_program)
    var system = system_for(parse_json(system_to_json(base.system)), d, sp)
    if d{"name"} != nil: system["name"] = d["name"]
    result.program = sp.program
    result.config = build_blob($system, sp.controls, palette_for(d), sp.source)
    result.advanced = sp.advanced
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
