## The demo rigs the firmware carries (Setup > Rig > Load rig lists them after the saved
## rigs): each a document in dsl/examples, made into what the editor would send a pedal
## (`pedal_upload`: the config's binary form and the program) and written into
## src/icaptain/demo_rigs_data.nim. Run it whenever a demo or the config's or program's
## format changes (tests/test_editor_model.nim says when one's stale):
##
##   nim c -r --hints:off tools/demo_rigs.nim
import std/[json, os, strutils]
import ../web/editor/app/check

const DEMOS* = ["clovis-comet", "band-rig", "demo-pedal"]
  ## In the order Load rig lists them.

proc demo_doc*(name: string): JsonNode =
  ## The document, as a demo: no editor's id (loaded, it's a rig of its own).
  result = parse_file(current_source_path().parent_dir / ".." / "dsl" / "examples" / name & ".json")
  if result{"editor"} != nil: result.delete "editor"

proc lit(s: string): string =
  ## Bytes as a Nim string literal, 32 a line.
  result = "\n    \""
  for k, ch in s:
    if k > 0 and k mod 32 == 0: result.add "\" &\n    \""
    result.add "\\x" & to_hex(ord(ch), 2)
  result.add "\""

when is_main_module:
  var names = "const DEMO_NAMES* = ["
  for k, name in DEMOS: names.add (if k > 0: ", " else: "") & escape(demo_doc(name)["name"].get_str)
  names.add "]\n  ## (apart, for the menus: the rigs themselves only where they're loaded)\n\n"
  var out_s = "## Made by tools/demo_rigs.nim from dsl/examples: don't edit; run that again.\n\n" &
              names & "const DEMO_RIGS* = [\n"
  for name in DEMOS:
    let d = demo_doc(name)
    let up = pedal_upload(d)
    if up.error != "": quit name & ": " & up.error
    var prog = new_string(up.program.len)
    for k, b in up.program: prog[k] = char(b)
    out_s.add "  (name: " & escape(d["name"].get_str) & ",\n   config:" & lit(up.config) & ",\n   program:" & lit(prog) & "),\n"
    echo name, ": config ", up.config.len, ", program ", up.program.len
  out_s.add "]\n"
  write_file(current_source_path().parent_dir / ".." / "src" / "icaptain" / "demo_rigs_data.nim", out_s)
