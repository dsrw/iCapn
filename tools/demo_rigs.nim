## The demo rigs the firmware carries (Setup > Rig > Load rig lists them after the saved
## rigs): each a document in dsl/examples, made into what the editor would send a pedal
## (`pedal_upload`: the config's binary form and the program) and written into
## src/icaptain/demo_rigs_data.nim as a saved rig's bundle (the config's length, the
## config, the program: `rig_store`), deflated by zlib (`zlib_raw`): the pedal inflates
## one only when it's loaded. Run it whenever a demo or the config's or program's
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

proc bundle*(config: string, program: seq[uint8]): string =
  ## A saved rig's bundle: the config's length (4 bytes, LE), the config, the program.
  for k in 0 .. 3: result.add char((config.len shr (8 * k)) and 0xFF)
  result.add config
  for b in program: result.add char(b)

when is_main_module:
  import ./zlib_raw
  var names = "const DEMO_NAMES* = ["
  for k, name in DEMOS: names.add (if k > 0: ", " else: "") & escape(demo_doc(name)["name"].get_str)
  names.add "]\n  ## (apart, for the menus: the rigs themselves only where they're loaded)\n\n"
  var out_s = "## Made by tools/demo_rigs.nim from dsl/examples: don't edit; run that again.\n\n" &
              names & "const DEMO_RIGS* = [\n"
  var total_raw, total_stored = 0
  for name in DEMOS:
    let d = demo_doc(name)
    let up = pedal_upload(d)
    if up.error != "": quit name & ": " & up.error
    let raw = bundle(up.config, up.program)
    let stored = deflate_raw(raw)
    out_s.add "  (name: " & escape(d["name"].get_str) & ", raw: " & $raw.len & ",\n   stored:" & lit(stored) & "),\n"
    echo name, ": config ", up.config.len, ", program ", up.program.len, ", deflated ", raw.len, " -> ", stored.len
    total_raw += raw.len
    total_stored += stored.len
  out_s.add "]\n  ## Each a saved rig's bundle, deflated (raw deflate): `raw` bytes inflated.\n"
  echo "all: ", total_raw, " -> ", total_stored
  write_file(current_source_path().parent_dir / ".." / "src" / "icaptain" / "demo_rigs_data.nim", out_s)
