## The rules compiler on the command line.
##
##   rulesc tree.json [out.bin]
##       Compile a DSL tree to a bare rules program (for tests and sizes: the
##       pedal runs a program only with the config it belongs to).
##   rulesc split doc.json pedal.cfg out
##       Split a whole-pedal document (UNIFIED-CONFIG.md) against the pedal's
##       current config (`icapn-upload <port> read config pedal.cfg`): writes
##       out.cfg, and out.rules if any control is advanced.
##   rulesc merge pedal.cfg
##       Print a pedal's config as one document.
##   rulesc upload doc.json out
##       What sending a document to a pedal with the default config stores, as
##       the editor sends it (`rules/upload`): out.cfg, and out.rules if any
##       control is advanced (the simulator boots with these).
##
## Exits 1 on an error.
##
##   nim c -r --hints:off tools/rulesc.nim dsl/examples/demo-pedal.json /tmp/demo.bin

import std/[json, os, strformat, strutils]
import ../src/icaptain/rules/[document, upload]

proc report(bytes: seq[uint8], syms: Symbols) =
  var buf = bytes
  let prog = Program.init(cast[ptr UncheckedArray[uint8]](buf[0].addr), buf.len)
  let bad = prog.verify
  if bad != "": quit "verify failed: " & bad
  echo &"{bytes.len} bytes: {syms.states.len} states, {syms.controls.len} controls, " &
       &"{syms.timers.len} timers, {prog.hdr(H_CODE_LEN)} code words, " &
       &"{prog.string_count} strings"

proc split_cmd(doc_path, cfg_path, out_base: string) =
  let parts = blob_parts(read_file(cfg_path))
  if parts.len < 3: quit "not a config: " & cfg_path
  let doc = parse_file(doc_path)
  let sp = split(doc, parse_json(parts[1]))
  let system = system_for(parse_json(parts[0]), doc, sp)
  write_file(out_base & ".cfg", build_blob($system, sp.controls, palette_for(doc), sp.source))
  if sp.program.len > 0:
    write_file(out_base & ".rules", cast[string](sp.program))
    echo &"advanced: {sp.advanced.join(\", \")}"
    echo &"{out_base}.rules: {sp.program.len} bytes; source {sp.source.len} bytes"
  else:
    remove_file(out_base & ".rules")
    echo "nothing advanced: no rules program (clear the pedal's)"
  echo &"{out_base}.cfg: written"

proc upload_cmd(doc_path, out_base: string) =
  let up = upload(parse_file(doc_path))
  if up.error != "": quit doc_path & ": " & up.error
  let (program, config) = (up.program, up.config)
  write_file(out_base & ".cfg", config)
  if program.len > 0: write_file(out_base & ".rules", cast[string](program))
  else: remove_file(out_base & ".rules")
  echo &"{out_base}.cfg: {config.len} bytes; {out_base}.rules: {program.len} bytes"

proc merge_cmd(cfg_path: string) =
  let parts = blob_parts(read_file(cfg_path))
  if parts.len < 3: quit "not a config: " & cfg_path
  let src = if parts.len > 3: source_json(parts[3]) else: nil
  let (doc, dropped) = merge(parts[1], src, parse_json(parts[0]), parse_json(parts[2]))
  for d in dropped: stderr.write_line "made standard on the pedal: " & d
  echo doc.pretty

when is_main_module:
  if param_count() < 1:
    quit "usage: rulesc tree.json [out.bin] | lower doc.json... | split doc.json pedal.cfg out | merge pedal.cfg | upload doc.json out"
  try:
    case param_str(1)
    of "split":
      if param_count() < 4: quit "usage: rulesc split doc.json pedal.cfg out"
      split_cmd(param_str(2), param_str(3), param_str(4))
    of "merge":
      if param_count() < 2: quit "usage: rulesc merge pedal.cfg"
      merge_cmd(param_str(2))
    of "upload":
      if param_count() < 3: quit "usage: rulesc upload doc.json out"
      upload_cmd(param_str(2), param_str(3))
    of "lower":
      # v1 documents (dsl/SCHEMA-V1.md) as the v0.2 tree; several files: one line each
      if param_count() < 2: quit "usage: rulesc lower doc.json [more.json ...]"
      if param_count() == 2: echo lower(parse_file(param_str(2))).pretty
      else:
        for i in 2 .. param_count():
          try: echo $lower(parse_file(param_str(i)))
          except LowerError as e: echo $(%*{"error": e.msg})
    else:
      var tree = parse_file(param_str(1))
      if tree{"icapn"} != nil: tree = lower(tree)   # a document; a v0.2 tree compiles as it is
      let (bytes, syms) = compile(tree)
      report(bytes, syms)
      if param_count() >= 2:
        write_file(param_str(2), cast[string](bytes))
  except CompileError as e:
    quit "compile error: " & e.msg
  except DocumentError as e:
    quit "document error: " & e.msg
  except LowerError as e:
    quit "document error: " & e.msg
