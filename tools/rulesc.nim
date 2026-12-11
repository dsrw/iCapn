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
##
## Exits 1 on an error.
##
##   nim c -r --hints:off tools/rulesc.nim dsl/examples/demo-pedal.json /tmp/demo.bin

import std/[json, os, strformat, strutils]
import ../src/icaptain/rules/document

proc report(bytes: seq[uint8], syms: Symbols) =
  var buf = bytes
  let prog = Program.init(cast[ptr UncheckedArray[uint8]](buf[0].addr), buf.len)
  let bad = prog.verify
  if bad != "": quit "verify failed: " & bad
  echo &"{bytes.len} bytes: {syms.states.len} states, {syms.controls.len} controls, " &
       &"{syms.timers.len} timers, {prog.hdr(H_CODE_LEN)} code words, " &
       &"{prog.string_count} strings"

proc split_cmd(doc_path, cfg_path, out_base: string) =
  let parts = blob_parts(readFile(cfg_path))
  if parts.len < 3: quit "not a config: " & cfg_path
  let channel = parseJson(parts[0]){"default_channel"}.getInt(1)
  let sp = split(parseFile(doc_path), parseJson(parts[1]), channel)
  writeFile(out_base & ".cfg", build_blob(parts[0], sp.controls, parts[2], sp.source))
  if sp.program.len > 0:
    writeFile(out_base & ".rules", cast[string](sp.program))
    echo &"advanced: {sp.advanced.join(\", \")}"
    echo &"{out_base}.rules: {sp.program.len} bytes; source {sp.source.len} bytes"
  else:
    removeFile(out_base & ".rules")
    echo "nothing advanced: no rules program (clear the pedal's)"
  echo &"{out_base}.cfg: written"

proc merge_cmd(cfg_path: string) =
  let parts = blob_parts(readFile(cfg_path))
  if parts.len < 3: quit "not a config: " & cfg_path
  let sys = parseJson(parts[0])
  let device = %*{"name": sys{"name"}.getStr(""),
                  "default_channel": sys{"default_channel"}.getInt(1)}
  let src = if parts.len > 3: source_json(parts[3]) else: nil
  let (doc, dropped) = merge(parts[1], src, device)
  for d in dropped: stderr.writeLine "made standard on the pedal: " & d
  echo doc.pretty

when isMainModule:
  if paramCount() < 1:
    quit "usage: rulesc tree.json [out.bin] | split doc.json pedal.cfg out | merge pedal.cfg"
  try:
    case paramStr(1)
    of "split":
      if paramCount() < 4: quit "usage: rulesc split doc.json pedal.cfg out"
      split_cmd(paramStr(2), paramStr(3), paramStr(4))
    of "merge":
      if paramCount() < 2: quit "usage: rulesc merge pedal.cfg"
      merge_cmd(paramStr(2))
    else:
      let (bytes, syms) = compile(parseFile(paramStr(1)))
      report(bytes, syms)
      if paramCount() >= 2:
        writeFile(paramStr(2), cast[string](bytes))
  except CompileError as e:
    quit "compile error: " & e.msg
  except DocumentError as e:
    quit "document error: " & e.msg
