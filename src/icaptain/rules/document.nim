## The whole pedal as one DSL document, and its stored form
## (UNIFIED-CONFIG.md). Host and browser only (std/json).
##
## In the document every control is one of two shapes:
##
## - **standard**: a `mode` and the fields of a `controls.json` record, and none
##   of the advanced keys. The pedal editor can show it.
## - **advanced**: anything else (handlers, reactive colour or label, params).
##   Only the advanced editor can.
##
## `split` turns a document into what the pedal stores: the controls JSON
## (standard records, and a placeholder for each advanced control), the
## advanced source (the advanced controls and the rest of the DSL) and the
## program compiled from it, stamped with the source's hash. `merge` is the
## reverse, for reading a pedal back into the editor.

import std/[json, strutils, sets]
import ./[compiler, program]

export compiler

type
  DocumentError* = object of CatchableError

  Split* = object
    controls*: string        ## controls.json for the config blob
    source*: string          ## the advanced source as stored ("" = none)
    program*: seq[uint8]     ## compiled from `source` (empty if none)
    advanced*: seq[string]   ## which controls ended up advanced ("switch 3", ...)

const
  SourceJson* = '\0'         ## stored-source format byte: JSON follows
  SourceDeflate* = '\1'      ## deflate-raw compressed JSON (the editor's)
  AdvancedKeys = ["on", "color", "label", "blink", "params", "exp_mode"]
  StandardModes = ["momentary", "toggle", "pad", "disabled",       # switch
                   "absolute", "relative",                          # encoder
                   "continuous"]                                    # expression
  PlaceholderKeys = ["name", "short"]

proc fail(msg: string) {.noreturn.} = raise new_exception(DocumentError, msg)

proc is_standard*(ct: JsonNode): bool =
  ## A control in the standard shape: a standard mode and no advanced keys.
  if ct.kind != JObject: return false
  for k in AdvancedKeys:
    if ct.has_key(k): return false
  ct{"mode"}.get_str("") in StandardModes

proc describe(ct: JsonNode): string =
  let kind = ct{"kind"}.get_str("control")
  if kind == "encoder": "encoder" else: kind & " " & $ct{"index"}.get_int(0)

# --- standard records <-> controls.json --------------------------------------------

proc to_record(ct: JsonNode): JsonNode =
  ## A standard control as its controls.json record.
  result = new_j_object()
  for k, v in ct.pairs:
    case k
    of "kind", "index", "id", "push": discard
    of "mode":
      result[if ct["kind"].get_str == "switch": "send_mode" else: "mode"] = v
    else: result[k] = v

proc from_record(kind: string, index: int, rec: JsonNode): JsonNode =
  ## A controls.json record as a standard control.
  result = %*{"kind": kind}
  if kind != "encoder": result["index"] = %index
  for k, v in rec.pairs:
    if k == "send_mode": result["mode"] = v
    else: result[k] = v

proc placeholder(ct: JsonNode): JsonNode =
  result = %*{"advanced": true}
  for k in PlaceholderKeys:
    if ct.has_key(k): result[k] = ct[k]
  if not result.has_key("name") and ct.has_key("id"): result["name"] = ct["id"]

# --- things: what a standard switch's numbers are for -------------------------------
#
# In the document a standard switch names what it controls: `effect` (turned
# on and off, or held on) and `on_actions` / `off_actions` ([{ref, action}]).
# The pedal only has numbers, so `split` writes them from the things and
# `adopt_messages` finds the things again for a record's numbers.

proc drop(o: JsonNode, k: string) =
  if o.has_key(k): o.delete k

proc same_channel(a, b: JsonNode): bool =
  ## Channels in messages: absent, null or "default" is the default channel.
  proc norm(x: JsonNode): int =
    if x == nil or x.kind != JInt: 0 else: x.get_int
  norm(a) == norm(b)

proc action_message*(doc: JsonNode, r: JsonNode): JsonNode =
  ## The message `{ref, action}` sends (with its value), or nil.
  let b = doc{"bindings", r{"ref"}.get_str("")}
  if b == nil: return nil
  let act = r{"action"}.get_str
  if act in ["on", "off"] and b{"bypass"} != nil:
    result = b["bypass"].copy
    result["value"] = %(if act == "on": b{"on_value"}.get_int(127) else: b{"off_value"}.get_int(0))
    return
  for x in b{"actions"}.get_elems:
    if x{"id"}.get_str == act: return x{"midi"}

proc to_extra(m: JsonNode, default_channel: int): JsonNode =
  ## A message as a controls.json extra message.
  let ch = (if m{"channel"} != nil and m["channel"].kind == JInt: m["channel"].get_int else: default_channel)
  case m{"type"}.get_str("cc")
  of "pc": %*{"type": "pc", "channel": ch, "data1": m{"program"}.get_int, "data2": 0}
  of "note":
    let v = m{"velocity"}.get_int(127)
    %*{"type": (if v == 0: "note_off" else: "note_on"), "channel": ch, "data1": m{"note"}.get_int, "data2": v}
  else: %*{"type": "cc", "channel": ch, "data1": m{"cc"}.get_int, "data2": m{"value"}.get_int(127)}

proc from_extra(x: JsonNode): JsonNode =
  let ch = x{"channel"}.get_int(1)
  case x{"type"}.get_str("cc")
  of "pc": %*{"type": "pc", "channel": ch, "program": x{"data1"}.get_int}
  of "note_on": %*{"type": "note", "channel": ch, "note": x{"data1"}.get_int, "velocity": x{"data2"}.get_int}
  of "note_off": %*{"type": "note", "channel": ch, "note": x{"data1"}.get_int, "velocity": 0}
  else: %*{"type": "cc", "channel": ch, "cc": x{"data1"}.get_int, "value": x{"data2"}.get_int}

proc message_words*(m: JsonNode): string =
  ## "CC 20", "PC 5 · ch 2", "Note 60": a name for a thing made for a message.
  let ch = if m{"channel"} != nil and m["channel"].kind == JInt: " · ch " & $m["channel"].get_int else: ""
  case m{"type"}.get_str("cc")
  of "pc": "PC " & $m{"program"}.get_int & ch
  of "note": "Note " & $m{"note"}.get_int & ch
  else: "CC " & $m{"cc"}.get_int & (if m{"value"} != nil: " = " & $m["value"].get_int else: "") & ch

proc resolve_standard(doc, ct: JsonNode, default_channel: int): JsonNode =
  ## A standard switch as the pedal stores it: its things' numbers. One that
  ## already has its numbers (`cc`) is left as it is.
  if ct{"kind"}.get_str != "switch" or ct.has_key("cc"): return ct
  result = ct.copy
  for k in ["effect", "on_actions", "off_actions"]: result.drop k
  let eff = doc{"bindings", ct{"effect"}.get_str("")}
  let m = if eff != nil: eff{"bypass"} else: nil
  if m != nil:
    if m{"type"}.get_str("cc") != "cc":
      fail(describe(ct) & ": " & ct["effect"].get_str & "'s on/off message isn't a CC")
    result["cc"] = m["cc"]
    result["channel"] = (if m{"channel"} != nil and m["channel"].kind == JInt: m["channel"] else: %"default")
  else:
    if ct{"effect"} != nil: fail(describe(ct) & ": no effect '" & ct["effect"].get_str & "'")
    result["cc"] = %0
    result["channel"] = %"default"
    if ct{"mode"}.get_str("toggle") in ["toggle", "momentary"]: result["cc_enabled"] = %false
  for (key, rkey) in [("on_actions", "on_messages"), ("off_actions", "off_messages")]:
    var xs = new_j_array()
    for r in ct{key}.get_elems:
      let am = action_message(doc, r)
      if am == nil: fail(describe(ct) & ": no action '" & r{"action"}.get_str & "' on '" & r{"ref"}.get_str & "'")
      xs.add to_extra(am, default_channel)
    if xs.len > 0: result[rkey] = xs

proc check_standard*(doc: JsonNode, default_channel = 1) =
  ## Raise DocumentError if a standard switch names a thing or action that
  ## isn't there (or an effect the pedal can't turn on and off).
  for ct in doc{"controls"}.get_elems:
    if ct.is_standard: discard resolve_standard(doc, ct, default_channel)

proc ids_in(doc: JsonNode): HashSet[string] =
  if doc{"bindings"} != nil:
    for k, _ in doc["bindings"].pairs: result.incl k
  for s in doc{"state"}.get_elems: result.incl s{"id"}.get_str
  for g in doc{"groups"}.get_elems: result.incl g{"id"}.get_str
  if doc{"scenes"} != nil:
    for k, _ in doc["scenes"].pairs: result.incl k

proc new_id(base: string, taken: var HashSet[string]): string =
  var b = ""
  for ch in base.to_lower_ascii:
    if ch in {'a'..'z', '0'..'9'}: b.add ch
    elif b.len > 0 and b[^1] != '_': b.add '_'
  b = b.strip(chars = {'_'})
  if b == "" or b[0] in {'0'..'9'}: b = "x" & b
  result = b
  var n = 2
  while result in taken:
    result = b & "_" & $n
    inc n
  taken.incl result

proc same_message(a, b: JsonNode, with_value: bool): bool =
  if a == nil or b == nil: return false
  let t = a{"type"}.get_str("cc")
  if t != b{"type"}.get_str("cc") or not same_channel(a{"channel"}, b{"channel"}): return false
  case t
  of "pc": a{"program"}.get_int == b{"program"}.get_int
  of "note": a{"note"}.get_int == b{"note"}.get_int and
             (not with_value or (a{"velocity"}.get_int(127) == 0) == (b{"velocity"}.get_int(127) == 0))
  else: a{"cc"}.get_int == b{"cc"}.get_int and
        (not with_value or a{"value"}.get_int(127) == b{"value"}.get_int(127))

proc adopt_messages*(doc: JsonNode, default_channel = 1): JsonNode =
  ## Standard switches with numbers (read from a pedal, or written by hand)
  ## named by what they control instead: each number's thing in the rig, or
  ## a new one where there's none (an effect named after the switch, or an
  ## action on "Other MIDI" named after the message).
  result = doc.copy
  if result{"controls"} == nil: return
  if result{"bindings"} == nil: result["bindings"] = new_j_object()
  var taken = ids_in(result)
  let d = result
  proc find_action(m: JsonNode): JsonNode =
    for id, b in d["bindings"].pairs:
      if b{"bypass"} != nil and same_message(b["bypass"], m, false):
        let on = m{"value"}.get_int(127) == b{"on_value"}.get_int(127) and
                 m{"type"}.get_str("cc") == "cc"
        let on_note = m{"type"}.get_str == "note" and m{"velocity"}.get_int(127) > 0
        return %*{"ref": id, "action": (if on or on_note: "on" else: "off")}
      for x in b{"actions"}.get_elems:
        if same_message(x{"midi"}, m, true): return %*{"ref": id, "action": x{"id"}.get_str}
  for ct in result["controls"].elems:
    if ct{"kind"}.get_str != "switch" or not ct.is_standard or not ct.has_key("cc"): continue
    let mode = ct{"mode"}.get_str("toggle")
    if mode == "pad": continue
    let cc_on = ct{"cc_enabled"} == nil or ct["cc_enabled"].get_bool
    if mode in ["toggle", "momentary"] and cc_on:
      var m = %*{"type": "cc", "cc": ct["cc"].get_int}
      if ct{"channel"} != nil and ct["channel"].kind == JInt: m["channel"] = ct["channel"]
      var eff = ""
      for id, b in result["bindings"].pairs:
        if b{"bypass"} != nil and same_message(b["bypass"], m, false): eff = id; break
      if eff == "":
        let name = ct{"name"}.get_str("")
        let ename = if name == "" or name.starts_with("Switch "): message_words(m) else: name
        eff = new_id(ename, taken)
        let st = new_id(eff & "_on", taken)
        if result{"state"} == nil: result["state"] = new_j_array()
        result["state"].add %*{"id": st, "type": "bool", "default": false}
        result["bindings"][eff] = %*{"name": ename, "bypass": m, "state": st}
      ct["effect"] = %eff
    for (rkey, key) in [("on_messages", "on_actions"), ("off_messages", "off_actions")]:
      var refs = new_j_array()
      for x in ct{rkey}.get_elems:
        let m = from_extra(x)
        if m{"channel"}.get_int == default_channel: m.drop "channel"
        var r = find_action(m)
        if r == nil:
          if result["bindings"]{"midi"} == nil:
            taken.incl "midi"
            result["bindings"]["midi"] = %*{"name": "Other MIDI", "actions": []}
          let g = result["bindings"]["midi"]
          var aids: HashSet[string]
          for a in g["actions"]: aids.incl a{"id"}.get_str
          let aid = new_id(message_words(m), aids)
          g["actions"].add %*{"id": aid, "name": message_words(m), "midi": m}
          r = %*{"ref": "midi", "action": aid}
        refs.add r
      if refs.len > 0: ct[key] = refs
    for k in ["cc", "channel", "cc_enabled", "on_messages", "off_messages"]: ct.drop k
  if result["bindings"].len == 0: result.drop "bindings"

# --- the stored source -------------------------------------------------------------

proc source_json*(stored: string): JsonNode =
  ## The advanced source's tree from its stored form (nil if there's none).
  ## A compressed one must be inflated by the caller first.
  if stored.len == 0: return nil
  case stored[0]
  of SourceJson: parse_json(stored[1 .. ^1])
  of SourceDeflate: fail("the advanced source is compressed: inflate it first")
  else: fail("unknown advanced source format")

proc stamp*(program: var seq[uint8], stored: string) =
  ## Point a program at a stored source (e.g. after compressing it).
  if program.len < HeaderWords * 2: return
  let h = fnv1a(stored)
  program[2 * H_SRC_HASH_LO] = uint8(h and 0xFF)
  program[2 * H_SRC_HASH_LO + 1] = uint8((h shr 8) and 0xFF)
  program[2 * H_SRC_HASH_HI] = uint8((h shr 16) and 0xFF)
  program[2 * H_SRC_HASH_HI + 1] = uint8((h shr 24) and 0xFF)

# --- split / merge ------------------------------------------------------------------

proc split*(doc: JsonNode, base_controls: JsonNode, default_channel = 1): Split =
  ## Turn a whole-pedal document into what the pedal stores. `base_controls`
  ## is the pedal's current controls.json: controls the document doesn't
  ## mention keep their record (an advanced one becomes a default standard
  ## control, since the new source won't have it). Raises DocumentError or
  ## CompileError.
  if doc == nil or doc.kind != JObject: fail("the document isn't an object")
  if doc{"controls"} == nil or doc["controls"].kind != JArray: fail("the document has no controls")
  var ctl = if base_controls != nil: base_controls.copy else: new_j_object()
  for key in ["switches", "expression"]:
    if ctl{key} == nil: ctl[key] = new_j_array()
    for i in 0 ..< ctl[key].len:
      if ctl[key][i]{"advanced"}.get_bool(false):
        var rec = new_j_object()
        for k in PlaceholderKeys:
          if ctl[key][i].has_key(k): rec[k] = ctl[key][i][k]
        ctl[key].elems[i] = rec
  if ctl{"encoder"}{"advanced"}.get_bool(false):
    ctl["encoder"] = %*{"name": ctl["encoder"]{"name"}.get_str("Enc")}

  var adv = new_j_array()
  for ct in doc["controls"]:
    let kind = ct{"kind"}.get_str
    let index = ct{"index"}.get_int(1)
    case kind
    of "switch", "expression":
      let key = if kind == "switch": "switches" else: "expression"
      if index < 1: fail(describe(ct) & ": index starts at 1")
      while ctl[key].len < index: ctl[key].add new_j_object()
      if ct.is_standard:
        var rec = to_record(resolve_standard(doc, ct, default_channel))
        if kind == "expression":         # calibration is the pedal's own unless given
          for k in ["cal_min", "cal_max"]:
            if not rec.has_key(k) and ctl[key][index - 1]{k} != nil: rec[k] = ctl[key][index - 1][k]
        ctl[key].elems[index - 1] = rec
      else:
        ctl[key].elems[index - 1] = placeholder(ct)
        adv.add ct
        result.advanced.add describe(ct)
    of "encoder":
      if ct.is_standard:
        ctl["encoder"] = to_record(ct)
        if ct.has_key("push"): ctl["push"] = ct["push"]
      else:
        ctl["encoder"] = placeholder(ct)
        adv.add ct
        result.advanced.add "encoder"
    else: fail("unknown control kind '" & kind & "'")
  result.controls = $ctl

  let rig = doc{"bindings"} != nil and doc["bindings"].len > 0
  if adv.len == 0 and not rig: return
  var src = new_j_object()
  for k, v in doc.pairs:
    if k notin ["controls", "device"]: src[k] = v
  src["controls"] = adv
  result.source = SourceJson & $src
  var tree = src.copy
  tree["device"] = %*{"default_channel": default_channel}
  result.program = compile(tree, fnv1a(result.source)).bytes

proc merge*(controls_json: string, source: JsonNode,
            device: JsonNode = nil): tuple[doc: JsonNode, dropped: seq[string]] =
  ## A pedal's stored config as one document. Advanced controls come from the
  ## source, with the names the pedal holds now; one the pedal has made
  ## standard since is left out and listed in `dropped`.
  let ctl = parse_json(controls_json)
  var doc = new_j_object()
  doc["icapn_dsl"] = %"0.2"
  if device != nil: doc["device"] = device
  if source != nil:
    for k, v in source.pairs:
      if k != "controls": doc[k] = v
  var controls = new_j_array()
  proc advanced_for(kind: string, index: int): JsonNode =
    if source == nil or source{"controls"} == nil: return nil
    for ct in source["controls"]:
      if ct{"kind"}.get_str == kind and (kind == "encoder" or ct{"index"}.get_int(0) == index):
        return ct
  proc add_control(kind: string, index: int, rec: JsonNode) =
    if rec == nil or rec.kind != JObject: return
    if rec{"advanced"}.get_bool(false):
      let a = advanced_for(kind, index)
      if a == nil: return            # out of date: the source doesn't have it
      var c = a.copy
      for k in PlaceholderKeys:
        if rec.has_key(k): c[k] = rec[k]
      controls.add c
    else:
      var c = from_record(kind, index, rec)
      if kind == "encoder" and ctl{"push"} != nil: c["push"] = ctl["push"]
      controls.add c
  for i, rec in ctl{"switches"}.get_elems: add_control("switch", i + 1, rec)
  add_control("encoder", 1, ctl{"encoder"})
  for j, rec in ctl{"expression"}.get_elems: add_control("expression", j + 1, rec)
  if source != nil and source{"controls"} != nil:
    for ct in source["controls"]:
      let kind = ct{"kind"}.get_str
      let index = ct{"index"}.get_int(1)
      let rec = case kind
        of "switch": ctl{"switches"}{index - 1}
        of "expression": ctl{"expression"}{index - 1}
        else: ctl{"encoder"}
      if rec == nil or not rec{"advanced"}.get_bool(false):
        result.dropped.add describe(ct)
  doc["controls"] = controls
  result.doc = adopt_messages(doc, if device != nil: device{"default_channel"}.get_int(1) else: 1)

# --- the config blob ------------------------------------------------------------------

proc frame(s: string): string = to_hex(s.len, 4) & s

proc blob_parts*(blob: string): seq[string] =
  ## A config blob's sections (system, controls, palette, advanced source).
  var i = 0
  while i + 4 <= blob.len:
    let n = parse_hex_int(blob[i ..< i + 4])
    i += 4
    if n == 0 or i + n > blob.len: fail("broken config blob")
    result.add blob[i ..< i + n]
    i += n

proc build_blob*(system, controls, palette, source: string): string =
  ## A config blob, as the pedal stores it.
  result = frame(system) & frame(controls) & frame(palette)
  if source.len > 0: result.add frame(source)
