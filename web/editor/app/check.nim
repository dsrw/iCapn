## Compiling a whole-pedal document the way the pedal gets it: standard
## controls aside, the rest through the rules compiler, verified.

import std/json
import ../../../src/icaptain/rules/[document, compiler, program]

proc advanced_tree*(doc: JsonNode): JsonNode =
  ## The document without its standard controls: what's compiled.
  result = doc.copy
  var ctls = new_j_array()
  for c in doc{"controls"}.get_elems:
    if not c.is_standard: ctls.add c
  result["controls"] = ctls

proc check_doc*(doc: JsonNode): string =
  ## "" when the document compiles and the program verifies, else why not.
  try:
    check_standard(doc)
    var (bytes, _) = compile(advanced_tree(doc))
    let prog =
      when defined(js): Program.init(bytes)
      else: Program.init(cast[ptr UncheckedArray[uint8]](bytes[0].addr), bytes.len)
    let bad = prog.verify
    if bad != "": return "internal: program failed verification: " & bad
  except CatchableError as e:
    return e.msg
