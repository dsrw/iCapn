import std/[json, os, strutils]
import ../../web/editor/app/[model, check, connect]

proc flat(x: JsonNode, p: string, o: var seq[(string, string)]) =
  case x.kind
  of JObject:
    for k, v in x: flat(v, p & "/" & k, o)
  of JArray:
    for i, v in x.elems: flat(v, p & "/" & $i, o)
  else: o.add (p, $x)

for f in walk_files("dsl/examples/*.json"):
  let d = parse_file(f)
  d.set_rig_id "r1"
  let up = pedal_upload(d)
  let back = doc_from_pedal(up.config).doc
  var a, b: seq[(string, string)]
  flat(d, "", a); flat(back, "", b)
  var only_a, only_b: seq[string]
  for x in a:
    if x notin b: only_a.add x[0] & "=" & x[1]
  for x in b:
    if x notin a: only_b.add x[0] & "=" & x[1]
  echo f.split_file.name, ": doc keys lost ", only_a.len, ", gained ", only_b.len,
       "; fp ", fp_hex(up.fingerprint), " -> ", fp_hex(pedal_upload(back).fingerprint)
  for s in only_a[0 ..< min(6, only_a.len)]: echo "  - ", s
  for s in only_b[0 ..< min(6, only_b.len)]: echo "  + ", s
