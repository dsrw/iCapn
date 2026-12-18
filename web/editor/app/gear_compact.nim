## A converted device's gear, compact (tools/gear_library.nim writes it into
## `gear_library_data`; the editor expands it into gear, dsl/SCHEMA-V1.md, when the
## device is picked): its name on the first line, then a line per part, fields split by
## tabs (names never have tabs or line breaks):
##   t  name  cc  off  on            a toggle
##   m  name  cc  release  press     an action held: press sent, release when let go
##   a  name  cc  value              an action: one message
##   l  name  cc|pc  (option value)… a list, chosen by its CC or by program change
##   k  name  cc  min  max           a knob
## Part ids (and options') are their names' slugs, numbered when one's taken, in order.
## Pure JSON, no browser.

import std/[json, strutils, sets]

proc part_slug*(name: string): string =
  ## An id from a name: "Delay Mix" is "delay_mix" (24 letters at most).
  for c in name.to_lower_ascii:
    if c in {'a'..'z', '0'..'9'}: result.add c
    elif result.len > 0 and result[^1] != '_': result.add '_'
  result = result.strip(chars = {'_'})
  if result.len > 24: result = result[0 ..< 24].strip(chars = {'_'})
  if result == "": result = "x"

proc unique_in*(used: var HashSet[string], base: string): string =
  ## `base`, or `base_2`, `base_3`, … when it's taken; now taken.
  result = base
  var k = 2
  while result in used:
    result = base & "_" & $k
    inc k
  used.incl result

proc msg(cc, v: int): JsonNode = %*{"cc": cc, "value": v}

proc expand_gear*(compact: string): JsonNode =
  ## The gear a compact form says (its lines in the gear's order: toggles, lists,
  ## knobs, actions).
  let lines = compact.split('\n')
  result = %*{"name": lines[0]}
  var used: HashSet[string]
  for line in lines[1 .. ^1]:
    let f = line.split('\t')
    var p = %*{"id": used.unique_in(part_slug(f[1])), "name": f[1]}
    var kind = ""
    case f[0]
    of "t":
      kind = "toggles"
      p["cc"] = %parse_int(f[2])
      if f[4] != "127": p["on"] = %parse_int(f[4])
      if f[3] != "0": p["off"] = %parse_int(f[3])
    of "m":
      kind = "actions"
      p["send"] = %[msg(parse_int(f[2]), parse_int(f[4]))]
      p["release"] = %[msg(parse_int(f[2]), parse_int(f[3]))]
    of "a":
      kind = "actions"
      p["send"] = %[msg(parse_int(f[2]), parse_int(f[3]))]
    of "l":
      kind = "lists"
      p["send"] = if f[2] == "pc": %"pc" else: %*{"cc": parse_int(f[2])}
      var opts = new_j_array()
      var oids: HashSet[string]
      var k = 3
      while k + 1 < f.len:
        opts.add %*{"id": oids.unique_in(part_slug(f[k])), "name": f[k], "value": parse_int(f[k + 1])}
        k += 2
      p["options"] = opts
    of "k":
      kind = "knobs"
      p["cc"] = %parse_int(f[2])
      if f[3] != "0": p["min"] = %parse_int(f[3])
      if f[4] != "127": p["max"] = %parse_int(f[4])
    else: raise new_exception(ValueError, "compact gear: no part '" & f[0] & "'")
    if result{kind} == nil: result[kind] = new_j_array()
    result[kind].add p
