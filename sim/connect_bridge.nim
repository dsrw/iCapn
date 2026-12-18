## The editor's side of connecting (web/editor/app/connect.nim, check.nim's
## `pedal_upload`) compiled to JS for node, so sim/connect_selftest.mjs decides
## and uploads exactly as the editor will. It builds this itself:
##   nim js -d:nodejs -d:release --hints:off -o:build/connect_bridge.js sim/connect_bridge.nim
## and reads `globalThis.icapConnect`. Everything goes in and out as JSON text.

import std/[json, jsffi]
import ../web/editor/app/[check, connect]

proc js_upload(doc: cstring): cstring =
  ## {error, program: [bytes], config: [bytes] (binary), fingerprint (hex),
  ## advanced: the controls that run in the program}
  let up = pedal_upload(parse_json($doc))
  var program = new_j_array()
  for b in up.program: program.add %int(b)
  var config = new_j_array()
  for ch in up.config: config.add %ord(ch)
  cstring($(%*{"error": up.error, "program": program, "config": config,
               "fingerprint": fp_hex(up.fingerprint), "advanced": up.advanced}))

proc js_decide(doc, editor_fp, rig: cstring): cstring =
  ## The sync case and the dialog against the pedal's INFO `rig` ({id, version,
  ## fingerprint, edited}).
  let d = parse_json($doc)
  let r = parse_json($rig)
  let p = PedalRig(id: r{"id"}.get_str, version: r{"version"}.get_str,
                   fingerprint: r{"fingerprint"}.get_str, edited: r{"edited"}.get_bool)
  let kind = d.sync_case($editor_fp, p)
  let dialog = sync_dialog(kind, d, nil, [])
  var choices = new_j_array()
  for c in dialog.choices: choices.add %*{"action": $c.action, "label": c.label}
  cstring($(%*{"case": $kind, "title": dialog.title, "choices": choices}))

proc js_record_sync(doc, fp: cstring): cstring =
  let d = parse_json($doc)
  d.record_sync $fp
  cstring($d)

proc js_from_pedal(blob: cstring): cstring =
  ## `blob`: the config's bytes as a JSON array.
  var text = ""
  for b in parse_json($blob): text.add char(b.get_int and 0xFF)
  let r = doc_from_pedal(text)
  cstring($(%*{"doc": r.doc, "error": r.error}))

proc js_taken(pedal_doc, editor_doc, fp, new_id: cstring): cstring =
  cstring($taken_rig(parse_json($pedal_doc), parse_json($editor_doc), $fp, $new_id))

proc install() =
  let api = new_js_object()
  api["upload"] = js_upload
  api["decide"] = js_decide
  api["recordSync"] = js_record_sync
  api["fromPedal"] = js_from_pedal
  api["taken"] = js_taken
  {.emit: "globalThis.icapConnect = `api`;".}

install()
