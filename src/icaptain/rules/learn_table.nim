## MIDI learn's list for a document (FIRMWARE-CHANGES 40): every part of its
## gear that sends something, the message it sends, named as the editor names
## it. The split puts it in controls.json ("learn"), so the pedal offers it;
## the editor shows the same list, so the two agree on each entry's place.
##
## Per part: a toggle's "on" (its CC at its on value, then its own
## messages); each option a list chooses by CC (or by messages of its own;
## options chosen by program change need no learning, gear recalls those by
## number); a knob's CC at the middle of its range; an action's messages.
## A Memory sends nothing, so it has none.
##
## std/json only: the editor builds it for the browser too.

import std/[json, strutils, tables]
import ./parts

const
  LearnMax* = 120             ## entries (the pedal's SHOW index is 7 bits)
  LearnNameMax = 24
  LearnMsgsMax = 4

proc cut(s: string): string =
  if s.len <= LearnNameMax: s else: s[0 ..< LearnNameMax]

proc raw(m: JsonNode, ch: int): JsonNode =
  ## A gear message as its bytes, `[status, data1(, data2)]`, or nil.
  if m == nil or m.kind != JObject: return nil
  let c = clamp(m{"channel"}.get_int(ch), 1, 16) - 1
  if m{"cc"} != nil:
    %[0xB0 + c, m["cc"].get_int and 0x7F, m{"value"}.get_int(127) and 0x7F]
  elif m{"pc"} != nil:
    %[0xC0 + c, m["pc"].get_int and 0x7F]
  elif m{"note"} != nil:
    %[0x90 + c, m["note"].get_int and 0x7F, m{"velocity"}.get_int(127) and 0x7F]
  elif m{"note_off"} != nil:
    %[0x80 + c, m["note_off"].get_int and 0x7F, 0]
  else: nil

proc is_pc(r: JsonNode): bool = r[0].get_int shr 4 == 0xC

proc learn_table*(doc: JsonNode): JsonNode =
  ## The list: `[{"g": gear, "p": part, "m": [[status, d1, d2]...], "output"?}]`.
  result = new_j_array()
  if doc == nil or doc{"gear"} == nil or doc["gear"].kind != JObject: return
  for gid, g in doc["gear"].pairs:
    if g.kind != JObject or g.is_memory: continue
    let gname = cut(g{"name"}.get_str(gid))
    let ch = g{"channel"}.get_int(1)
    let output = g{"output"}.get_str("both")
    var found: seq[tuple[id, name: string, msgs: seq[JsonNode]]]
    proc add(into: var seq[tuple[id, name: string, msgs: seq[JsonNode]]], part: string,
             msgs: seq[JsonNode], id = "") =
      if msgs.len > 0: into.add (id, part, msgs)
    proc gather(list: JsonNode, ch: int): seq[JsonNode] =
      for x in list.get_elems:
        let r = raw(x, ch)
        if r != nil: result.add r
    let toggles = g.parts(Toggles)
    for t in toggles:
      var msgs: seq[JsonNode]
      if t{"cc"} != nil: msgs.add raw(%*{"cc": t["cc"].get_int, "value": t{"on"}.get_int(127)}, ch)
      msgs.add gather(t{"send_on"}, ch)
      let name = t{"name"}.get_str("")
      found.add(if name != "": name elif toggles.len == 1: "On/off" else: "On/off " & t.part_id, msgs, t.part_id)
    for l in g.parts(Lists):
      let send = l{"send"}
      let lname = l{"name"}.get_str("")
      for o in l.options:
        var msgs: seq[JsonNode]
        if send != nil and send.kind == JObject and send{"cc"} != nil:
          msgs.add raw(%*{"cc": send["cc"].get_int, "value": o{"value"}.get_int(0)}, ch)
        for r in gather(o{"send"}, ch):
          if not r.is_pc: msgs.add r
        let oname = o{"name"}.get_str(o{"id"}.get_str(""))
        found.add(if lname != "": lname & ": " & oname else: oname, msgs)
    for k in g.parts(Knobs):
      if k{"cc"} == nil: continue
      let mid = (k.knob_lo + k.knob_hi) div 2
      let r = raw(%*{"cc": k["cc"].get_int, "value": clamp(mid, 0, 127)}, k{"channel"}.get_int(ch))
      found.add(k{"name"}.get_str(k.part_id), @[r], k.part_id)
    for a in g.parts(Actions):
      var msgs = gather(a{"send"}, ch)
      var all_pc = true
      for r in msgs:
        if not r.is_pc: all_pc = false
      if all_pc: msgs = @[]
      found.add(a{"name"}.get_str(a.part_id), msgs, a.part_id)
    # A part of one of the gear's toggles (`reverb_tone` of `reverb`) is
    # named with it, "Reverb Tone"; a name still used twice takes a number.
    for f in found.mitems:
      for t in toggles:
        let tn = t{"name"}.get_str("")
        if tn != "" and f.id.starts_with(t.part_id & "_"):
          f.name = tn & " " & f.name
          break
    var uses: CountTable[string]
    for f in found: uses.inc f.name
    var nth: CountTable[string]
    for f in found:
      var name = f.name
      if uses[f.name] > 1:
        nth.inc f.name
        name = f.name & " " & $nth[f.name]
      if result.len >= LearnMax: return
      var m = new_j_array()
      for x in f.msgs:
        if m.len < LearnMsgsMax: m.add x
      var e = %*{"g": gname, "p": cut(name), "m": m}
      if output in ["usb", "din"]: e["output"] = %output
      result.add e

proc learn_text*(table: JsonNode): string =
  ## The table packed, as the pedal keeps it (`models/learn`'s `pack_learn`):
  ## a line per entry, `gear TAB part TAB output TAB messages` in hex.
  const Hex = "0123456789abcdef"
  proc name(s: string): string =
    for c in s: result.add(if c in {'\t', '\n', '\r'}: ' ' else: c)
  for e in table:
    result.add name(e["g"].get_str) & "\t" & name(e["p"].get_str) & "\t"
    case e{"output"}.get_str("")
    of "usb": result.add 'u'
    of "din": result.add 'd'
    else: discard
    result.add '\t'
    for k, m in e["m"].get_elems:
      if k > 0: result.add ' '
      for b in m.get_elems:
        let v = b.get_int and 0xFF
        result.add Hex[v shr 4]
        result.add Hex[v and 0x0F]
    result.add '\n'

