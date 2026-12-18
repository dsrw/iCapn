## Gear whose MIDI is already known: "Known gear" in "What is it?" picks one
## from `KNOWN_GEAR` and fills in its parts (dsl/SCHEMA-V1.md: toggles, lists,
## knobs, actions, pads) and names the gear after it. The devices are the gear
## library's (`db/gear/*.json`, db/SCHEMA.md), each part with its source and how
## sure it is; `tools/gear_library.nim` writes them into `gear_library_data`. To
## add a device, add its record there and run that. Keep ids stable once shipped.
## Pure JSON, no browser (tests/test_editor_model.nim runs it natively).

import std/[json, strutils]
import gear_library_data

proc pc_list*(id, name: string, opts: open_array[(string, string)]): JsonNode =
  ## A list whose options are program changes 0, 1, 2, … in order.
  result = %*{"id": id, "name": name, "send": "pc", "options": []}
  for k, (oid, oname) in opts: result["options"].add %*{"id": oid, "name": oname, "value": k}

type KnownDevice* = tuple
  id: string            ## stable: tests and apply_template name a device by it
  name: string          ## what the gear is called
  title: string         ## what the menu shows
  channel: int          ## the MIDI channel it listens on by default (0: leave the gear's)
  record: string        ## its library record (JSON)

const KNOWN_GEAR*: array[GEAR_LIBRARY.len, KnownDevice] = block:
  var r: array[GEAR_LIBRARY.len, KnownDevice]
  for k, dv in GEAR_LIBRARY:
    let g = parse_json(dv.record)["gear"]
    r[k] = (id: dv.id, name: g["name"].get_str, title: dv.title, channel: g{"channel"}.get_int(0),
            record: dv.record)
  r

proc known_device*(id: string): int =
  ## Its index in KNOWN_GEAR, or -1.
  for k, dv in KNOWN_GEAR:
    if dv.id == id: return k
  -1

proc without_sources(n: JsonNode): JsonNode =
  ## The gear as a rig holds it: the library's `source` and `confidence` left out.
  case n.kind
  of JObject:
    result = new_j_object()
    for k, v in n.pairs:
      if k notin ["source", "confidence"]: result[k] = without_sources(v)
  of JArray:
    result = new_j_array()
    for v in n.elems: result.add without_sources(v)
  else: result = n.copy

proc fill_known*(g: JsonNode, k: int) =
  ## Device `k`'s parts (and whether it follows) into gear `g`; its name and
  ## channel are the caller's to set.
  let lib = without_sources(parse_json(KNOWN_GEAR[k].record)["gear"])
  for key, v in lib.pairs:
    if key notin ["name", "channel"]: g[key] = v
  if lib{"follows"} == nil and g.has_key("follows"): g.delete("follows")
