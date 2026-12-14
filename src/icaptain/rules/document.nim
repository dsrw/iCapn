## The whole pedal as one document (dsl/SCHEMA-V1.md), and its stored form
## (UNIFIED-CONFIG.md). Host and browser only (std/json).
##
## A control is **standard** when the pedal's own settings can do what it
## does: a switch turning one gear on and off (toggle or momentary), an
## expression pedal moving one knob, the encoder moving one knob or scrolling
## the log. Everything else is **advanced** and runs in the rules program.
## Nothing records which is which: `split` decides from the document.
##
## A standard control works on its own, without the program's memory of its
## gear, so it stays standard only while nothing else in the document uses
## that gear (another switch, a group, a light). Otherwise the pedal and the
## program could disagree about whether it's on.
##
## `split` turns a document into what the pedal stores: the controls JSON
## (standard records, and a placeholder for each advanced control), the
## document itself as the stored source (minus the standard controls), and
## the program compiled from it, stamped with the source's hash. `merge` is
## the reverse, for reading a pedal back into the editor: each standard
## record becomes a control naming gear (found by its numbers, or made).

import std/[json, strutils, sets, tables, sequtils]
import ./[compiler, program, v1]
from ../config_io import palette_to_json
from ../models/config import default_palette

export compiler, v1

type
  DocumentError* = object of CatchableError

  Split* = object
    controls*: string        ## controls.json for the config blob
    source*: string          ## the stored source ("" = none)
    program*: seq[uint8]     ## compiled from `source` (empty if none)
    advanced*: seq[string]   ## which controls ended up advanced ("switch 3", ...)
    encoder_use*: string     ## the System setting the document asks for ("" = leave it)

const
  SourceJson* = '\0'         ## stored-source format byte: JSON follows
  SourceDeflate* = '\1'      ## deflate-raw compressed JSON (the editor's)
  PlaceholderKeys = ["name", "short"]

proc fail(msg: string) {.noreturn.} = raise new_exception(DocumentError, msg)

proc describe(ct: JsonNode): string =
  let kind = ct{"kind"}.get_str("control")
  if kind == "encoder": "encoder" else: kind & " " & $ct{"index"}.get_int(0)

proc drop(o: JsonNode, k: string) =
  if o.has_key(k): o.delete k

proc only_keys(o: JsonNode, keys: openArray[string]): bool =
  for k, _ in o.pairs:
    if k notin keys: return false
  true

# --- who uses which gear -------------------------------------------------------------

proc count_refs(n: JsonNode, gear: JsonNode, into: var CountTable[string]) =
  ## Every mention of a gear id: actions' "gear", reads ({"on": g} …), lights,
  ## a group's settings, `turns_on`, snapshots.
  case n.kind
  of JObject:
    for k, v in n.pairs:
      if v.kind == JString and k in ["gear", "on", "option", "knob", "turns_on"] and gear{v.get_str} != nil:
        into.inc v.get_str
      elif k == "sets" and v.kind == JObject:
        for g, s in v.pairs:
          if gear{g} != nil: into.inc g
          count_refs(s, gear, into)
      else: count_refs(v, gear, into)
  of JArray:
    for v in n: count_refs(v, gear, into)
  else: discard

proc refs_outside(doc, ct: JsonNode): CountTable[string] =
  ## Mentions of each gear anywhere in the document but this control (and the gear itself).
  let gear = doc{"gear"}
  if gear == nil: return
  for k, v in doc.pairs:
    if k == "gear":
      for _, g in v.pairs:                    # an option turning other gear on
        for o in g{"options"}{"list"}.get_elems:
          if o{"turns_on"} != nil and gear{o["turns_on"].get_str} != nil: result.inc o["turns_on"].get_str
    elif k == "controls":
      for c in v:
        if c != ct: count_refs(c, gear, result)
    else: count_refs(v, gear, result)

# --- standard shapes -------------------------------------------------------------------

proc is_toggle(acts: JsonNode, g: var string): bool =
  if acts == nil or acts.kind != JArray or acts.len != 1: return false
  let a = acts[0]
  if a{"op"}.get_str != "toggle" or a{"gear"} == nil or not a.only_keys(["op", "gear"]): return false
  g = a["gear"].get_str
  true

proc is_turn(acts: JsonNode, on: bool, g: var string): bool =
  if acts == nil or acts.kind != JArray or acts.len != 1: return false
  let a = acts[0]
  if a{"op"}.get_str != "turn" or a{"gear"} == nil or a{"on"} == nil or a["on"].kind != JBool or
     a["on"].get_bool != on or not a.only_keys(["op", "gear", "on"]): return false
  g = a["gear"].get_str
  true

proc plain_on_off(doc: JsonNode, g: string): bool =
  ## Gear the pedal's own switch can turn on and off: a CC sending 127 / 0
  ## (FIRMWARE-CHANGES.md 4), starting off.
  let gd = doc{"gear"}{g}
  if gd == nil or gd{"on_off"} == nil: return false
  let oo = gd["on_off"]
  oo{"on"}.get_int(127) == 127 and oo{"off"}.get_int(0) == 0 and not gd{"start"}{"on"}.get_bool(false)

proc light_colours(light: JsonNode, g: string, momentary: bool): tuple[ok: bool, lit, unlit: JsonNode] =
  ## A light the pedal's switch can show: lit while its gear is on (or, held, while down).
  if light == nil: return (true, nil, nil)
  if light.kind != JObject: return (false, nil, nil)
  let follows = light{"when"} != nil and light["when"] == %*{"on": g}
  let held = momentary and light{"while"}.get_str == "down"
  if (follows or held) and light{"lit"} != nil and light{"unlit"} != nil and
     light["lit"].kind == JInt and light["unlit"].kind == JInt:
    return (true, light["lit"], light["unlit"])
  (false, nil, nil)

const Calibration = ["cal_min", "cal_max"]
  ## A jack's calibration is the pedal's own (it fits the expression pedal
  ## plugged in), never the rig's: an upload keeps whatever the pedal has.

proc pedal_fields(ct: JsonNode, rec: JsonNode) =
  ## Record fields the document doesn't model (feedback, a pad …) go back as they came.
  for k, v in ct{"pedal"}.get_fields:
    if k notin Calibration: rec[k] = v

proc record_name(ct: JsonNode): string =
  ## Controls have no names of their own: the pedal's records get its defaults.
  case ct{"kind"}.get_str
  of "switch": $ct{"index"}.get_int(1)
  of "expression": "Exp " & $ct{"index"}.get_int(1)
  else: "Enc"

proc plain_label(ct: JsonNode): bool =
  ## No label, or one that's just words (not one that changes).
  ct{"label"} == nil or ct["label"].kind == JString

proc switch_record(doc, ct, base: JsonNode): JsonNode =
  ## The pedal's record for a switch it can run itself, or nil.
  if ct{"page"} != nil or not ct.only_keys(["kind", "index", "label", "on", "light", "pedal"]) or
     not ct.plain_label: return nil
  result = %*{"name": record_name(ct)}
  if ct{"label"} != nil: result["short"] = ct["label"]
  let on = ct{"on"}
  if on == nil or on.len == 0:
    if ct{"light"} != nil: return nil
    result["send_mode"] = %"disabled"
    pedal_fields(ct, result)
    return
  var g = ""
  var momentary = false
  if on.only_keys(["press"]) and is_toggle(on["press"], g): discard
  elif on.only_keys(["press", "release"]) and is_turn(on["press"], true, g):
    var g2 = ""
    if not is_turn(on["release"], false, g2) or g2 != g: return nil
    momentary = true
  else: return nil
  if not plain_on_off(doc, g) or refs_outside(doc, ct)[g] > 0: return nil
  let (ok, lit, unlit) = light_colours(ct{"light"}, g, momentary)
  if not ok: return nil
  let gd = doc["gear"][g]
  result["send_mode"] = %(if momentary: "momentary" else: "toggle")
  result["channel"] = gd["channel"]
  result["cc"] = gd["on_off"]["cc"]
  result["cc_enabled"] = %true
  result["on_color"] = if lit != nil: lit else: base{"on_color"}
  result["off_color"] = if unlit != nil: unlit else: base{"off_color"}
  if result["on_color"] == nil: result.drop "on_color"
  if result["off_color"] == nil: result.drop "off_color"
  pedal_fields(ct, result)

proc knob_turned(acts: JsonNode, input: string): tuple[gear, knob: string] =
  ## [{"op": "knob", gear, knob, value: {"input": input}}] → its gear and knob.
  if acts == nil or acts.kind != JArray or acts.len != 1: return
  let a = acts[0]
  if a{"op"}.get_str == "knob" and a.only_keys(["op", "gear", "knob", "value"]) and
     a{"value"} == %*{"input": input}:
    return (a["gear"].get_str, a["knob"].get_str)

proc knob_cc(doc: JsonNode, g, k: string): JsonNode =
  for kn in doc{"gear"}{g}{"knobs"}.get_elems:
    if kn{"id"}.get_str == k: return kn{"cc"}

proc expression_record(doc, ct, base: JsonNode): JsonNode =
  if ct{"page"} != nil or not ct.only_keys(["kind", "index", "on", "range", "pedal"]): return nil
  if ct{"range"} != nil and ct["range"] != %*[0, 127]: return nil
  result = %*{"name": record_name(ct)}
  for k in Calibration:
    if base{k} != nil: result[k] = base[k]
  let on = ct{"on"}
  if on == nil or on.len == 0: return nil       # nothing to do: the pedal's own record stays
  var g = ""
  if on.only_keys(["change"]):
    let (gg, k) = knob_turned(on["change"], "position")
    if gg == "" or knob_cc(doc, gg, k) == nil: return nil
    g = gg
    result["mode"] = %"continuous"
    result["cc"] = knob_cc(doc, g, k)
  elif on.only_keys(["press"]) and is_toggle(on["press"], g):
    if not plain_on_off(doc, g): return nil
    result["mode"] = %"toggle"
    result["cc"] = doc["gear"][g]["on_off"]["cc"]
  elif on.only_keys(["press", "release"]) and is_turn(on["press"], true, g):
    var g2 = ""
    if not is_turn(on["release"], false, g2) or g2 != g or not plain_on_off(doc, g): return nil
    result["mode"] = %"momentary"
    result["cc"] = doc["gear"][g]["on_off"]["cc"]
  else: return nil
  if refs_outside(doc, ct)[g] > 0: return nil
  result["channel"] = doc["gear"][g]["channel"]
  pedal_fields(ct, result)

proc encoder_records(doc, ct, base_enc, base_push: JsonNode): tuple[enc, push: JsonNode, use: string] =
  ## The encoder's and its push's records, and its System setting; enc nil = advanced.
  if not ct.only_keys(["kind", "turn", "knob", "range", "on", "pedal"]): return
  let on = ct{"on"}
  if on != nil and not on.only_keys(["press"]): return
  var push = if base_push != nil: base_push.copy else: new_j_object()
  if ct{"pedal"}{"push"} != nil: push = ct["pedal"]["push"].copy
  var g = ""
  if on != nil and on{"press"} != nil and on["press"].len > 0:
    if not is_toggle(on["press"], g) or not plain_on_off(doc, g) or refs_outside(doc, ct)[g] > 0: return
    push["send_mode"] = %"toggle"
    push["channel"] = doc["gear"][g]["channel"]
    push["cc"] = doc["gear"][g]["on_off"]["cc"]
  elif ct{"pedal"}{"push"} == nil:
    push["send_mode"] = %"disabled"
  var enc = if base_enc != nil: base_enc.copy else: new_j_object()
  enc.drop "advanced"
  enc["name"] = %record_name(ct)
  for k, v in ct{"pedal"}.get_fields:
    if k != "push": enc[k] = v
  case ct{"turn"}.get_str("")
  of "scroll": result.use = "log"
  of "brightness": result.use = "brightness"
  of "page": return
  of "midi":
    let kn = ct{"knob"}
    if kn == nil: return
    let gg = kn{"gear"}.get_str
    let cc = knob_cc(doc, gg, kn{"knob"}.get_str)
    if cc == nil or refs_outside(doc, ct)[gg] > 0: return
    result.use = "midi"
    enc["mode"] = %"absolute"
    enc["channel"] = doc["gear"][gg]["channel"]
    enc["cc"] = cc
    enc["min"] = %ct{"range"}{0}.get_int(0)
    enc["max"] = %ct{"range"}{1}.get_int(127)
    if enc{"init"} == nil: enc["init"] = %((enc["min"].get_int + enc["max"].get_int) div 2)
  else: discard
  (enc, push, result.use)

proc placeholder(ct: JsonNode): JsonNode =
  ## The record of a control the program runs: its name, and its label when
  ## that's just words.
  result = %*{"advanced": true, "name": record_name(ct)}
  if ct{"label"} != nil and ct["label"].kind == JString: result["short"] = ct["label"]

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

proc split*(doc: JsonNode, base_controls: JsonNode): Split =
  ## Turn a document into what the pedal stores. `base_controls` is the
  ## pedal's current controls.json: controls the document doesn't mention
  ## keep their record (an advanced one becomes the pedal's default, since the
  ## new source won't have it). Raises DocumentError, LowerError or CompileError.
  if doc == nil or doc.kind != JObject: fail("the document isn't an object")
  if doc{"icapn"}.get_int(0) != 1: fail("not a v1 document (\"icapn\": 1)")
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

  # each slot is one control, or one per page (always advanced)
  var slots: OrderedTable[string, seq[JsonNode]]
  for ct in doc{"controls"}.get_elems:
    let kind = ct{"kind"}.get_str
    if kind notin ["switch", "expression", "encoder"]: fail("unknown control kind '" & kind & "'")
    if kind != "encoder" and ct{"index"}.get_int(0) < 1: fail(describe(ct) & ": index starts at 1")
    let key = if kind == "encoder": "encoder" else: kind & ":" & $ct["index"].get_int
    slots.mget_or_put(key, @[]).add ct

  var adv = new_j_array()
  for key, cts in slots:
    let ct = cts[0]
    let kind = ct["kind"].get_str
    var std: JsonNode = nil
    case kind
    of "switch", "expression":
      let list = if kind == "switch": "switches" else: "expression"
      let index = ct["index"].get_int
      while ctl[list].len < index: ctl[list].add new_j_object()
      let base = ctl[list][index - 1]
      if cts.len == 1:
        std = if kind == "switch": switch_record(doc, ct, base) else: expression_record(doc, ct, base)
      if std != nil: ctl[list].elems[index - 1] = std
      else:
        ctl[list].elems[index - 1] = placeholder(ct)
        for k in Calibration:
          if base{k} != nil: ctl[list][index - 1][k] = base[k]
        result.advanced.add describe(ct)
        for c in cts: adv.add c
      if std == nil and kind == "expression" and cts.len == 1 and
         (ct{"on"} == nil or ct["on"].len == 0) and ct.only_keys(["kind", "index", "pedal"]):
        # nothing to do: the pedal's own record stays
        result.advanced.set_len(result.advanced.len - 1)
        adv.elems.set_len(adv.len - 1)
        var rec = base.copy
        rec["name"] = %record_name(ct)
        ctl[list].elems[index - 1] = rec
    else:
      let (enc, push, use) = if cts.len == 1: encoder_records(doc, ct, ctl{"encoder"}, ctl{"push"})
                             else: (JsonNode(nil), JsonNode(nil), "")
      if enc != nil:
        ctl["encoder"] = enc
        ctl["push"] = push
        result.encoder_use = use
      else:
        ctl["encoder"] = placeholder(ct)
        result.advanced.add "encoder"
        for c in cts: adv.add c
  result.controls = $ctl

  if adv.len == 0 and (doc{"gear"} == nil or doc["gear"].len == 0): return
  var src = new_j_object()
  for k, v in doc.pairs:
    if k != "controls": src[k] = v
  src["controls"] = adv
  result.source = SourceJson & $src
  result.program = compile(lower(src), fnv1a(result.source)).bytes

proc default_palette_colors*(): JsonNode =
  ## The pedal's default palette, as a document's `palette` would hold it.
  parse_json(palette_to_json(default_palette()))["colors"]

proc palette_for*(doc: JsonNode): string =
  ## The palette.json a document puts on the pedal: its own, or the default.
  ## Never the pedal's current one: the rig's lights are palette numbers.
  let colors = if doc{"palette"} != nil and doc["palette"].kind == JArray: doc["palette"]
               else: default_palette_colors()
  $(%*{"colors": colors})

proc system_for*(system, doc: JsonNode, sp: Split): JsonNode =
  ## The pedal's system.json with what the document says about the pedal
  ## itself: the encoder's use and the home screen (`display`; its `status`
  ## waits for the pedal's status display, FIRMWARE-CHANGES 17).
  result = if system != nil: system.copy else: new_j_object()
  if sp.encoder_use != "": result["encoder_use"] = %sp.encoder_use
  let d = doc{"display"}
  if d{"switches"} != nil: result["show_state"] = %d["switches"].get_bool
  let lm = d{"log_midi"}.get_str("")
  if lm in ["both", "in", "out", "none"]: result["log_midi"] = %lm

proc gear_for_switch(doc: JsonNode, ch, cc: int, name: string): string =
  ## The gear turned on and off by this CC, made (named after the switch) if there's none.
  for id, g in doc["gear"].pairs:
    if g{"channel"}.get_int == ch and g{"on_off"}{"cc"}.get_int(-1) == cc: return id
  var taken: HashSet[string]
  for id, _ in doc["gear"].pairs: taken.incl id
  let words = if name == "" or name.all_it(it in Digits) or name.starts_with("Switch "): "CC " & $cc else: name
  var base = ""
  for c in words.to_lower_ascii:
    if c in {'a'..'z', '0'..'9'}: base.add c
    elif base.len > 0 and base[^1] != '_': base.add '_'
  base = base.strip(chars = {'_'})
  if base == "" or base[0] in Digits: base = "g" & base
  result = base
  var n = 2
  while result in taken:
    result = base & "_" & $n
    inc n
  doc["gear"][result] = %*{"name": words, "channel": ch, "on_off": {"cc": cc}}

proc knob_for(doc: JsonNode, ch, cc: int): tuple[gear, knob: string] =
  ## The knob on this channel and CC, made on the channel's own gear if there's none.
  for id, g in doc["gear"].pairs:
    if g{"channel"}.get_int == ch:
      for k in g{"knobs"}.get_elems:
        if k{"cc"}.get_int(-1) == cc: return (id, k["id"].get_str)
  let gid = "midi" & $ch
  if doc["gear"]{gid} == nil: doc["gear"][gid] = %*{"name": "MIDI ch " & $ch, "channel": ch}
  let g = doc["gear"][gid]
  if g{"knobs"} == nil: g["knobs"] = new_j_array()
  g["knobs"].add %*{"id": "cc" & $cc, "name": "CC " & $cc, "cc": cc}
  (gid, "cc" & $cc)

proc record_channel(rec: JsonNode): int =
  ## A record's channel, as the pedal reads it (anything but 1..16 is 1).
  let c = rec{"channel"}
  if c != nil and c.kind == JInt and c.get_int in 1 .. 16: c.get_int else: 1

proc merge*(controls_json: string, source: JsonNode,
            system: JsonNode = nil, palette: JsonNode = nil): tuple[doc: JsonNode, dropped: seq[string]] =
  ## A pedal's stored config as one document. Advanced controls come from the
  ## source, with the names the pedal holds now; one the pedal has made
  ## standard since is left out and listed in `dropped`. Standard records
  ## become controls naming gear. `system` is the pedal's system.json.
  let ctl = parse_json(controls_json)
  var doc = %*{"icapn": 1, "name": system{"name"}.get_str("My rig"), "gear": {}}
  if source != nil:
    for k, v in source.pairs:
      if k != "controls": doc[k] = v.copy
  if doc{"gear"} == nil: doc["gear"] = new_j_object()
  # the pedal's palette is the rig's (the default needs no writing down)
  if palette != nil and palette{"colors"} != nil:
    if palette["colors"] == default_palette_colors(): doc.drop "palette"
    else: doc["palette"] = palette["colors"]
  var controls = new_j_array()
  proc advanced_for(kind: string, index: int): seq[JsonNode] =
    for ct in source{"controls"}.get_elems:
      if ct{"kind"}.get_str == kind and (kind == "encoder" or ct{"index"}.get_int(0) == index):
        result.add ct
  proc keep_pedal(rec, c: JsonNode, known: openArray[string]) =
    var p = new_j_object()
    for k, v in rec.pairs:
      if k notin known: p[k] = v
    if p.len > 0: c["pedal"] = p
  for i, rec in ctl{"switches"}.get_elems:
    let index = i + 1
    if rec{"advanced"}.get_bool(false):
      for a in advanced_for("switch", index):
        var c = a.copy
        if rec{"short"}.get_str != "" and c.plain_label: c["label"] = rec["short"]   # relabelled on the pedal
        controls.add c
      continue
    var c = %*{"kind": "switch", "index": index}
    if rec{"short"}.get_str != "": c["label"] = rec["short"]
    let mode = rec{"send_mode"}.get_str("toggle")
    if mode in ["toggle", "momentary"] and rec{"cc_enabled"}.get_bool(true) and rec{"cc"} != nil:
      let g = gear_for_switch(doc, record_channel(rec), rec["cc"].get_int, rec{"name"}.get_str(""))
      c["on"] = if mode == "toggle": %*{"press": [{"op": "toggle", "gear": g}]}
                else: %*{"press": [{"op": "turn", "gear": g, "on": true}], "release": [{"op": "turn", "gear": g, "on": false}]}
      if rec{"on_color"} != nil and rec{"off_color"} != nil:
        c["light"] = %*{"when": {"on": g}, "lit": rec["on_color"], "unlit": rec["off_color"]}
      keep_pedal(rec, c, ["name", "short", "send_mode", "channel", "cc", "cc_enabled", "on_color", "off_color"])
    else:
      keep_pedal(rec, c, ["name", "short"])
    controls.add c
  block encoder:
    let rec = ctl{"encoder"}
    if rec == nil: break encoder
    if rec{"advanced"}.get_bool(false):
      for a in advanced_for("encoder", 0): controls.add a.copy
      break encoder
    var c = %*{"kind": "encoder"}
    case system{"encoder_use"}.get_str("midi")
    of "log": c["turn"] = %"scroll"
    of "brightness": c["turn"] = %"brightness"
    else:
      if rec{"mode"}.get_str("absolute") == "absolute" and rec{"cc"} != nil:
        let (g, k) = knob_for(doc, record_channel(rec), rec["cc"].get_int)
        c["turn"] = %"midi"
        c["knob"] = %*{"gear": g, "knob": k}
        c["range"] = %*[rec{"min"}.get_int(0), rec{"max"}.get_int(127)]
    keep_pedal(rec, c, ["name", "mode", "channel", "cc", "min", "max"])
    let push = ctl{"push"}
    if push != nil:
      if push{"send_mode"}.get_str == "toggle" and push{"cc"} != nil:
        let g = gear_for_switch(doc, record_channel(push), push["cc"].get_int, push{"name"}.get_str(""))
        c["on"] = %*{"press": [{"op": "toggle", "gear": g}]}
      elif push{"send_mode"}.get_str != "disabled":
        if c{"pedal"} == nil: c["pedal"] = new_j_object()
        c["pedal"]["push"] = push
    controls.add c
  for j, rec in ctl{"expression"}.get_elems:
    let index = j + 1
    if rec{"advanced"}.get_bool(false):
      for a in advanced_for("expression", index): controls.add a.copy
      continue
    var c = %*{"kind": "expression", "index": index}
    let ch = record_channel(rec)
    if rec{"cc"} != nil:
      case rec{"mode"}.get_str("continuous")
      of "continuous":
        let (g, k) = knob_for(doc, ch, rec["cc"].get_int)
        c["on"] = %*{"change": [{"op": "knob", "gear": g, "knob": k, "value": {"input": "position"}}]}
      of "toggle":
        let g = gear_for_switch(doc, ch, rec["cc"].get_int, rec{"name"}.get_str(""))
        c["on"] = %*{"press": [{"op": "toggle", "gear": g}]}
      else:
        let g = gear_for_switch(doc, ch, rec["cc"].get_int, rec{"name"}.get_str(""))
        c["on"] = %*{"press": [{"op": "turn", "gear": g, "on": true}], "release": [{"op": "turn", "gear": g, "on": false}]}
    keep_pedal(rec, c, ["name", "mode", "channel", "cc", "cal_min", "cal_max"])
    controls.add c
  for ct in source{"controls"}.get_elems:
    let kind = ct{"kind"}.get_str
    let index = ct{"index"}.get_int(1)
    let rec = case kind
      of "switch": ctl{"switches"}{index - 1}
      of "expression": ctl{"expression"}{index - 1}
      else: ctl{"encoder"}
    if (rec == nil or not rec{"advanced"}.get_bool(false)) and describe(ct) notin result.dropped:
      result.dropped.add describe(ct)
  if system != nil:
    doc["display"] = %*{"switches": system{"show_state"}.get_bool(true),
                        "log_midi": system{"log_midi"}.get_str("both")}
  doc["controls"] = controls
  result.doc = doc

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
