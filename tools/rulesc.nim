## Compile a DSL tree to a rules program: `rulesc tree.json out.bin`.
## Prints the size and the table counts; exits 1 on a compile error.
##
##   nim c -r --hints:off tools/rulesc.nim dsl/examples/demo-pedal.json /tmp/demo.bin

import std/[json, os, strformat]
import ../src/icaptain/rules/compiler

when isMainModule:
  if paramCount() < 1:
    quit "usage: rulesc tree.json [out.bin]"
  try:
    let (bytes, syms) = compile(parseFile(paramStr(1)))
    var buf = bytes
    let prog = Program.init(cast[ptr UncheckedArray[uint8]](buf[0].addr), buf.len)
    let bad = prog.verify
    if bad != "": quit "verify failed: " & bad
    echo &"{bytes.len} bytes: {syms.states.len} states, {syms.controls.len} controls, " &
         &"{syms.timers.len} timers, {prog.hdr(H_CODE_LEN)} code words, " &
         &"{prog.string_count} strings"
    if paramCount() >= 2:
      writeFile(paramStr(2), cast[string](bytes))
  except CompileError as e:
    quit "compile error: " & e.msg
