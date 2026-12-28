## Gear whose MIDI is already known: "Known gear" in "What is it?" picks one
## from `known_devices` and fills in its parts (dsl/SCHEMA-V1.md: toggles, lists,
## knobs, actions, pads) and names the gear after it. The devices are the gear
## library's (db/SCHEMA.md): OpenMIDI's (db/openmidi, converted) and our own
## records (`db/gear/*.json`), which win over OpenMIDI's for the devices they
## name; `tools/gear_library.nim` writes them into `gear_library_data`, featured
## first, then by brand. Keep ids stable once shipped.
## Pure JSON, no browser (tests/test_editor_model.nim runs it natively).

import std/[json, strutils, algorithm]
import gear_library_data, gear_compact

proc pc_list*(id, name: string, opts: open_array[(string, string)]): JsonNode =
  ## A list whose options are program changes 0, 1, 2, … in order.
  result = %*{"id": id, "name": name, "send": "pc", "options": []}
  for k, (oid, oname) in opts: result["options"].add %*{"id": oid, "name": oname, "value": k}

type KnownDevice* = tuple
  id: string            ## stable: tests and apply_template name a device by it
  brand: string         ## the menu's group
  title: string         ## what the menu shows (under Featured; under its brand, `model`)
  name: string          ## what the gear is called
  channel: int          ## the MIDI channel it listens on by default (0: leave the gear's)
  featured: bool        ## first in the menu

let known_devices*: seq[KnownDevice] = block:
  ## The library's devices, in the menu's order; their gear stays in GEAR_LIBRARY
  ## until one is picked (known_gear_json).
  var r = new_seq_of_cap[KnownDevice](GEAR_LIBRARY.len)
  for dv in GEAR_LIBRARY:
    r.add (id: $dv.id, brand: $dv.brand, title: $dv.title, name: $dv.name, channel: dv.channel,
           featured: dv.featured)
  r

proc model*(dv: KnownDevice): string =
  ## Its title without its brand, as its brand's group in the menu lists it.
  if dv.title.to_lower_ascii.starts_with(dv.brand.to_lower_ascii & " "): dv.title[dv.brand.len + 1 .. ^1]
  else: dv.title

let known_brands*: seq[(string, seq[int])] = block:
  ## The menu's groups after Featured: each brand (by name) and its devices (indices in
  ## known_devices, by model), the featured ones too.
  var r: seq[(string, seq[int])]
  for k, dv in known_devices:
    var at = -1
    for j, (b, _) in r:
      if b == dv.brand: at = j
    if at < 0:
      r.add (dv.brand, new_seq[int]())
      at = r.high
    r[at][1].add k
  r.sort(proc (a, b: (string, seq[int])): int = cmp(a[0].to_lower_ascii, b[0].to_lower_ascii))
  for g in r.mitems:
    g[1].sort(proc (a, b: int): int = cmp(known_devices[a].model.to_lower_ascii, known_devices[b].model.to_lower_ascii))
  r

proc known_device*(id: string): int =
  ## Its index in known_devices, or -1.
  for k, dv in known_devices:
    if dv.id == id: return k
  -1

proc known_setup*(k: int): string =
  ## What's not obvious in setting up device `k` ("": nothing): ours' `setup`, OpenMIDI's
  ## instructions and how many of its parts were left out.
  $GEAR_LIBRARY[k].setup

proc known_gear_json*(k: int): string =
  ## Device `k`'s gear as a rig holds it (JSON, the library's sources left out): ours as
  ## written, OpenMIDI's expanded from its compact form.
  let g = $GEAR_LIBRARY[k].gear
  if g.starts_with("{"): g else: $expand_gear(g)

proc known_map_hash*(k: int): string =
  ## A fingerprint of the gear list's map of device `k` as it is now (FNV-1a of its gear, as
  ## `known_gear_json` has it; 8 hex digits): gear added or updated from it keeps it as its
  ## `device_hash`, so Update to the list's map knows whether the list has changed since.
  var h = 2166136261'u32
  for c in known_gear_json(k): h = (h xor uint32(ord(c))) * 16777619'u32
  h.int64.to_hex(8).to_lower_ascii

proc fill_known*(g: JsonNode, k: int) =
  ## Device `k`'s parts (and whether it follows) into gear `g`; its name and
  ## channel are the caller's to set.
  let lib = parse_json(known_gear_json(k))
  for key, v in lib.pairs:
    if key notin ["name", "channel"]: g[key] = v
  if lib{"follows"} == nil and g.has_key("follows"): g.delete("follows")
