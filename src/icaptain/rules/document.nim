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
from ../models/palette import FullLevel, DefaultUnlitLevel

export compiler, v1

type
  DocumentError* = object of CatchableError

  Split* = object
    controls*: string        ## controls.json for the config blob
    source*: string          ## the stored source ("" = none)
    program*: seq[uint8]     ## compiled from `source` (empty if none)
    advanced*: seq[string]   ## which controls ended up advanced ("switch 3", ...)
    encoder_use*: string     ## the System setting the document asks for ("" = leave it)
    boot_message*: string    ## system.json's boot_message (JSON; "": none): the document's
                             ## `start`, when it's only actions' messages (else the program runs it)

const
  SourceJson* = '\0'         ## stored-source format byte: JSON follows
  SourceDeflate* = '\1'      ## deflate-raw compressed JSON (the editor's)
  PlaceholderKeys = ["label"]
    ## What an advanced record keeps of the pedal's: controls have no names,
    ## and a switch's label comes from the document.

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

proc knob_key(g, k: string): string = g & "/" & k
  ## A knob's own count: controls moving different knobs of one gear don't share it.

proc count_refs(n: JsonNode, gear: JsonNode, into: var CountTable[string]) =
  ## Every mention of a gear id: actions' "gear", reads ({"on": g} …), lights,
  ## a group's settings, `turns_on`, snapshots. A knob ({"gear": g, "knob": k},
  ## a read {"knob": g, "id": k}, a group's knob setting) counts as "g/k".
  case n.kind
  of JObject:
    var knob_ref = ""
    if n{"knob"}.get_str("") != "" and n{"gear"}.get_str("") != "":
      knob_ref = "gear"
      if gear{n["gear"].get_str} != nil: into.inc knob_key(n["gear"].get_str, n["knob"].get_str)
    elif n{"knob"}.get_str("") != "" and n{"id"}.get_str("") != "":
      knob_ref = "id"
      if gear{n["knob"].get_str} != nil: into.inc knob_key(n["knob"].get_str, n["id"].get_str)
    for k, v in n.pairs:
      if knob_ref != "" and k in ["knob", knob_ref]: continue
      if v.kind == JString and k in ["gear", "on", "option", "knob", "turns_on"] and gear{v.get_str} != nil:
        into.inc v.get_str
      elif k == "sets" and v.kind == JObject:
        for g, s in v.pairs:
          if gear{g} == nil: continue
          if s{"on"} != nil or s{"option"} != nil: into.inc g
          for kn, _ in s{"knobs"}.get_fields: into.inc knob_key(g, kn)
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
  ## Gear an expression pedal or the push can turn on and off: a CC sending
  ## 127 / 0 and nothing else, starting off.
  let gd = doc{"gear"}{g}
  if gd == nil or gd{"on_off"} == nil: return false
  let oo = gd["on_off"]
  oo{"cc"} != nil and oo{"on"}.get_int(127) == 127 and oo{"off"}.get_int(0) == 0 and
    oo{"send_on"}.get_elems.len == 0 and oo{"send_off"}.get_elems.len == 0 and
    not gd{"start"}{"on"}.get_bool(false)

proc record_message(m: JsonNode, ch: int): JsonNode =
  ## A gear message ({"cc": n, "value": v} …) as a switch record's, or nil.
  let c = m{"channel"}.get_int(ch)
  if m{"cc"} != nil: %*{"type": "cc", "channel": c, "data1": m["cc"].get_int, "data2": m{"value"}.get_int(127)}
  elif m{"pc"} != nil: %*{"type": "pc", "channel": c, "data1": m["pc"].get_int}
  elif m{"note"} != nil: %*{"type": "note_on", "channel": c, "data1": m["note"].get_int,
                            "data2": m{"velocity"}.get_int(127)}
  elif m{"note_off"} != nil: %*{"type": "note_off", "channel": c, "data1": m["note_off"].get_int, "data2": 0}
  else: nil

proc doc_message(m: JsonNode, ch: int): JsonNode =
  ## A switch record's message as gear's (its channel only when it isn't the gear's).
  let d1 = m{"data1"}.get_int(0)
  result = case m{"type"}.get_str("cc")
    of "pc": %*{"pc": d1}
    of "note_on":
      (if m{"data2"}.get_int(0) == 127: %*{"note": d1} else: %*{"note": d1, "velocity": m{"data2"}.get_int(0)})
    of "note_off": %*{"note_off": d1}
    else: %*{"cc": d1, "value": m{"data2"}.get_int(0)}
  let c = m{"channel"}.get_int(1)
  if c != ch: result["channel"] = %c

proc switch_on_off(doc: JsonNode, g: string): bool =
  ## Gear a footswitch's own record can turn on and off: its CC (any on and
  ## off values) or none, then messages the record can hold; starting off.
  let gd = doc{"gear"}{g}
  if gd == nil or gd{"on_off"} == nil or gd{"start"}{"on"}.get_bool(false): return false
  for k in ["send_on", "send_off"]:
    for m in gd["on_off"]{k}.get_elems:
      if record_message(m, 1) == nil: return false
  true

proc light_colours(light: JsonNode, g: string, momentary: bool): tuple[ok: bool, rec: JsonNode] =
  ## A light the pedal's switch can show: lit while its gear is on (or, held,
  ## while down), as the record's colour fields (nil: no light).
  if light == nil: return (true, nil)
  if light.kind != JObject: return (false, nil)
  let follows = light{"when"} != nil and light["when"] == %*{"on": g}
  let held = momentary and light{"while"}.get_str == "down"
  if not (follows or held) or light{"colour"} == nil or light["colour"].kind != JInt or
     not light.only_keys(["when", "while", "colour", "level", "unlit"]): return (false, nil)
  let colour = light["colour"].get_int
  var rec = %*{"color": colour, "lit_level": light{"level"}.get_int(FullLevel),
               "unlit_color": 0, "unlit_level": -1}
  let u = light{"unlit"}
  if u != nil:
    if u.kind == JString and u.get_str == "off": rec["unlit_level"] = %0
    elif u.kind == JObject and u.only_keys(["colour", "level"]):
      let uc = u{"colour"}.get_int(colour)
      if uc != colour: rec["unlit_color"] = %uc
      if u{"level"} != nil: rec["unlit_level"] = %u["level"].get_int
    else: return (false, nil)
  (true, rec)

proc record_light(rec: JsonNode, g: string): JsonNode =
  ## A standard switch's light: lit while its gear is on, in its colours.
  let colour = rec{"color"}.get_int(1)
  result = %*{"when": {"on": g}, "colour": colour}
  let lit = rec{"lit_level"}.get_int(FullLevel)
  if lit != FullLevel: result["level"] = %lit
  let uc = rec{"unlit_color"}.get_int(0)
  let ul = rec{"unlit_level"}.get_int(-1)
  if ul == 0: result["unlit"] = %"off"
  elif uc > 0 or ul > 0:
    var u = new_j_object()
    if uc > 0 and uc != colour: u["colour"] = %uc
    if ul > 0: u["level"] = %ul
    if u.len > 0: result["unlit"] = u

const Calibration = ["cal_min", "cal_max"]
  ## A jack's calibration is the pedal's own (it fits the expression pedal
  ## plugged in), never the rig's: an upload keeps whatever the pedal has.

proc pedal_fields(ct: JsonNode, rec: JsonNode) =
  ## Record fields the document doesn't model (a pad …) go back as they came.
  for k, v in ct{"pedal"}.get_fields:
    if k notin Calibration: rec[k] = v

proc from_base(base: JsonNode): JsonNode =
  ## A record to fill in, starting from the pedal's own: what the document
  ## doesn't say (a CC turned off, the colours of a switch with no light, a
  ## jack's calibration) stays as the pedal has it.
  result = if base != nil and base.kind == JObject: base.copy else: new_j_object()
  for k in ["advanced", "name", "label"]: result.drop k

proc set_or_drop(rec: JsonNode, k: string, v: JsonNode, default: JsonNode) =
  if v == nil or v == default: rec.drop k
  else: rec[k] = v

proc gear_output(g: JsonNode): string =
  ## Where gear sends: "usb", "din", or "" everywhere (no `output`, or "both").
  result = g{"output"}.get_str("")
  if result == "both": result = ""

proc put_output(rec, gear: JsonNode) =
  ## The record sends where its gear does.
  let o = gear_output(gear)
  if o == "": rec.drop "output" else: rec["output"] = %o

proc plain_label(ct: JsonNode): bool =
  ## No label, or one that's just words (not one that changes).
  ct{"label"} == nil or ct["label"].kind == JString

proc switch_record(doc, ct, base: JsonNode): JsonNode =
  ## The pedal's record for a switch it can run itself, or nil.
  if ct{"page"} != nil or not ct.only_keys(["kind", "index", "label", "on", "light", "pedal"]) or
     not ct.plain_label: return nil
  result = from_base(base)
  if ct{"label"} != nil: result["label"] = ct["label"]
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
  if not switch_on_off(doc, g) or refs_outside(doc, ct)[g] > 0: return nil
  let (ok, colours) = light_colours(ct{"light"}, g, momentary)
  if not ok: return nil
  let gd = doc["gear"][g]
  let oo = gd["on_off"]
  let follows = gd{"follows"}.get_bool(false)
  if follows and ct{"light"} == nil: return nil   # memory following with no light: the program's
  let ch = gd{"channel"}.get_int(1)
  result["send_mode"] = %(if momentary: "momentary" else: "toggle")
  result["channel"] = %ch
  result.put_output(gd)
  result["cc_enabled"] = %(oo{"cc"} != nil)
  if oo{"cc"} != nil:                              # with none, the pedal keeps the CC it had
    result["cc"] = oo["cc"]
    result.set_or_drop("on_value", oo{"on"}, %127)
    result.set_or_drop("off_value", oo{"off"}, %0)
  for (k, rk) in [("send_on", "on_messages"), ("send_off", "off_messages")]:
    var ms = new_j_array()
    for m in oo{k}.get_elems: ms.add record_message(m, ch)
    result.set_or_drop(rk, ms, new_j_array())
  result["feedback_mode"] = %(if ct{"light"} == nil: "disabled" elif follows: "midi" else: "auto")
  if colours != nil:                               # with no light, the pedal keeps its colours
    result["color"] = colours["color"]
    result.set_or_drop("lit_level", colours["lit_level"], %FullLevel)
    result.set_or_drop("unlit_color", colours["unlit_color"], %0)
    result.set_or_drop("unlit_level", colours["unlit_level"], %(-1))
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
  var lo, hi = -1                  # what heel and toe send (continuous only)
  if ct{"range"} != nil:
    let r = ct["range"]
    if r.kind != JArray or r.len != 2 or r[0].kind != JInt or r[1].kind != JInt: return nil
    lo = r[0].get_int.clamp(0, 127)
    hi = r[1].get_int.clamp(0, 127)
  result = from_base(base)
  let on = ct{"on"}
  if on == nil or on.len == 0: return nil       # nothing to do: the pedal's own record stays
  var g = ""
  if on.only_keys(["change"]):
    let (gg, k) = knob_turned(on["change"], "position")
    if gg == "" or knob_cc(doc, gg, k) == nil: return nil
    g = knob_key(gg, k)
    result["mode"] = %"continuous"
    result["cc"] = knob_cc(doc, gg, k)
    result["min"] = %(if lo >= 0: lo else: 0)
    result["max"] = %(if lo >= 0: hi else: 127)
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
  if result["mode"].get_str != "continuous" and lo >= 0 and (lo, hi) != (0, 127): return nil
  if refs_outside(doc, ct)[g] > 0: return nil
  let gid = g.split('/')[0]
  result["channel"] = doc["gear"][gid]["channel"]
  result.put_output(doc["gear"][gid])
  if result["mode"].get_str != "continuous":       # a pedal switching gear: its memory follows the gear's
    result["feedback_mode"] = %(if doc["gear"][g]{"follows"}.get_bool(false): "midi" else: "disabled")
  pedal_fields(ct, result)

proc encoder_records(doc, ct, base_enc, base_push: JsonNode): tuple[enc, push: JsonNode, use: string] =
  ## The encoder's and its push's records, and its System setting; enc nil = advanced.
  if not ct.only_keys(["kind", "turn", "knob", "range", "relative", "on", "pedal"]): return
  let on = ct{"on"}
  if on != nil and not on.only_keys(["press", "release"]): return
  var push = if base_push != nil: base_push.copy else: new_j_object()
  if ct{"pedal"}{"push"} != nil: push = ct["pedal"]["push"].copy
  var g = ""
  let press = on{"press"}.get_elems.len > 0
  if press:
    var momentary = false
    if on.only_keys(["press"]) and is_toggle(on["press"], g): discard
    elif is_turn(on["press"], true, g):                    # pressed on, let go off
      var g2 = ""
      if not is_turn(on{"release"}, false, g2) or g2 != g: return
      momentary = true
    else: return
    if not plain_on_off(doc, g) or refs_outside(doc, ct)[g] > 0: return
    push["send_mode"] = %(if momentary: "momentary" else: "toggle")
    push["channel"] = doc["gear"][g]["channel"]
    push["cc"] = doc["gear"][g]["on_off"]["cc"]
    push.put_output(doc["gear"][g])
    push["feedback_mode"] = %(if doc["gear"][g]{"follows"}.get_bool(false): "midi" else: "disabled")
  elif on{"release"}.get_elems.len > 0: return
  elif ct{"pedal"}{"push"} == nil:
    push["send_mode"] = %"disabled"
  var enc = if base_enc != nil: base_enc.copy else: new_j_object()
  enc.drop "advanced"
  enc.drop "name"
  for k, v in ct{"pedal"}.get_fields:
    if k != "push": enc[k] = v
  case ct{"turn"}.get_str("")
  of "scroll": result.use = "log"
  of "brightness": result.use = "brightness"
  of "page": result.use = "page"
  of "midi":
    let kn = ct{"knob"}
    if kn == nil: return
    let gg = kn{"gear"}.get_str
    let cc = knob_cc(doc, gg, kn{"knob"}.get_str)
    if cc == nil or refs_outside(doc, ct)[knob_key(gg, kn{"knob"}.get_str)] > 0: return
    result.use = "midi"
    enc["channel"] = doc["gear"][gg]["channel"]
    enc["cc"] = cc
    enc.put_output(doc["gear"][gg])
    if ct{"relative"}.get_bool(false):
      enc["mode"] = %"relative"            # its range, start and feedback do nothing
    else:
      enc["mode"] = %"absolute"
      enc["feedback_mode"] = %(if doc["gear"][gg]{"follows"}.get_bool(false): "midi" else: "disabled")
      let lo = ct{"range"}{0}.get_int(0)
      let hi = ct{"range"}{1}.get_int(127)
      enc["min"] = %lo
      enc["max"] = %hi
      # where it starts: the knob's start value, else the middle of the range
      enc["init"] = %doc["gear"][gg]{"start"}{"knobs"}{kn{"knob"}.get_str}.get_int(middle(lo, hi))
  else: discard
  (enc, push, result.use)

proc boot_records(doc: JsonNode): JsonNode =
  ## The document's `start` as system.json's boot_message, when it's only
  ## `trigger`s of actions that send plain messages (no `release`) on gear
  ## that sends everywhere (the boot message has no `output`); else nil (the
  ## program runs it).
  result = new_j_array()
  for st in doc{"start"}.get_elems:
    if st{"op"}.get_str != "trigger" or not st.only_keys(["op", "gear", "action"]): return nil
    let g = doc{"gear"}{st{"gear"}.get_str}
    if gear_output(g) != "": return nil
    var a: JsonNode = nil
    for x in g{"actions"}.get_elems:
      if x{"id"}.get_str == st{"action"}.get_str: a = x
    if a == nil or a{"release"}.get_elems.len > 0: return nil
    for m in a{"send"}.get_elems:
      let r = record_message(m, g{"channel"}.get_int(1))
      if r == nil: return nil
      result.add r

proc placeholder(ct: JsonNode): JsonNode =
  ## The record of a control the program runs: its name, and its label when
  ## that's just words.
  result = %*{"advanced": true}
  if ct{"label"} != nil and ct["label"].kind == JString: result["label"] = ct["label"]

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

proc merge*(controls_json: string, source: JsonNode,
            system: JsonNode = nil, palette: JsonNode = nil): tuple[doc: JsonNode, dropped: seq[string]]

proc records_say_it_all(doc: JsonNode, controls_json, encoder_use, boot_message: string,
                        boot: bool): bool =
  ## Nothing in the document but what the pedal's records bring back: its
  ## gear is just what `merge` makes of them, and nothing else is the
  ## source's (the name and the palette have their own places). Then there's
  ## no source, so a rig read off a pedal goes back as it came.
  for k, v in doc.pairs:
    if k notin ["icapn", "name", "gear", "controls", "editor", "palette", "display"] and
       not (k == "start" and boot): return false
  var system = %*{"encoder_use": if encoder_use != "": encoder_use else: "midi"}
  if boot_message != "": system["boot_message"] = parse_json(boot_message)
  let back = merge(controls_json, nil, system).doc
  let mine = if doc{"gear"} != nil: doc["gear"] else: new_j_object()
  back["gear"] == mine and $back["gear"] == $mine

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
    ctl["encoder"] = new_j_object()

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
        rec.drop "name"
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
  # Start steps that only send messages are the pedal's boot message (which
  # it can edit); any others are the program's, and the boot message goes.
  let records = boot_records(doc)
  let boot = records != nil
  if boot and records.len > 0: result.boot_message = $records

  if adv.len == 0 and (doc{"gear"} == nil or doc["gear"].len == 0): return
  if adv.len == 0 and records_say_it_all(doc, result.controls, result.encoder_use,
                                         result.boot_message, boot): return
  var src = new_j_object()
  for k, v in doc.pairs:      # (the editor's own part goes to the config: `system_for`)
    if k notin ["controls", "editor"] and not (k == "start" and boot): src[k] = v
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
  ## itself: the encoder's use and the home screen (`display`), and which
  ## rig it is (the editor's id for it, PEDAL-CONNECT.md).
  result = if system != nil: system.copy else: new_j_object()
  result.drop "rig_id"
  let id = doc{"editor"}{"id"}.get_str("")
  if id != "": result["rig_id"] = %id
  if sp.encoder_use != "": result["encoder_use"] = %sp.encoder_use
  let d = doc{"display"}
  if d{"switches"} != nil: result["switches"] = %d["switches"].get_bool
  result["unlit_level"] = %d{"unlit"}.get_int(DefaultUnlitLevel).clamp(0, 100)
  if d{"status"}.get_str("") in ["always", "changes"]: result["status"] = d["status"]
  let lm = d{"log_midi"}.get_str("")
  if lm in ["both", "in", "out", "none"]: result["log_midi"] = %lm
  result.drop "boot_message"
  if sp.boot_message != "": result["boot_message"] = parse_json(sp.boot_message)

proc same_on_off(a, b: JsonNode): bool =
  a{"cc"} == b{"cc"} and a{"on"}.get_int(127) == b{"on"}.get_int(127) and
    a{"off"}.get_int(0) == b{"off"}.get_int(0) and
    a{"send_on"}.get_elems == b{"send_on"}.get_elems and a{"send_off"}.get_elems == b{"send_off"}.get_elems

proc record_on_off(rec: JsonNode, ch: int): JsonNode =
  ## A record's on/off as gear's: its CC (with on and off values) when it
  ## sends one, and its own messages.
  result = new_j_object()
  if rec{"cc_enabled"}.get_bool(true) and rec{"cc"} != nil:
    result["cc"] = rec["cc"]
    if rec{"on_value"}.get_int(127) != 127: result["on"] = rec["on_value"]
    if rec{"off_value"}.get_int(0) != 0: result["off"] = rec["off_value"]
  for (rk, k) in [("on_messages", "send_on"), ("off_messages", "send_off")]:
    if rec{rk}.get_elems.len > 0:
      result[k] = new_j_array()
      for m in rec[rk]: result[k].add doc_message(m, ch)

proc gear_for_switch(doc: JsonNode, ch: int, on_off: JsonNode, follows: bool, name: string,
                     output = ""): string =
  ## The gear turned on and off this way, made if there's none: named after
  ## the switch's label (`name`), or its CC ("CC n"), or "Switch". `output`:
  ## where it sends ("" everywhere).
  for id, g in doc["gear"].pairs:
    if g{"channel"}.get_int == ch and g{"on_off"} != nil and same_on_off(g["on_off"], on_off) and
       g{"follows"}.get_bool(false) == follows and gear_output(g) == output: return id
  var taken: HashSet[string]
  for id, _ in doc["gear"].pairs: taken.incl id
  let fallback = if on_off{"cc"} != nil: "CC " & $on_off["cc"].get_int else: "Switch"
  let words = if name == "" or name.all_it(it in Digits) or name.starts_with("Switch "): fallback else: name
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
  doc["gear"][result] = %*{"name": words, "channel": ch, "on_off": on_off}
  if follows: doc["gear"][result]["follows"] = %true
  if output != "": doc["gear"][result]["output"] = %output

proc plain_gear(doc: JsonNode, ch, cc: int, follows: bool, output = ""): string =
  ## Gear for an expression pedal or the push: a CC sending 127 / 0.
  gear_for_switch(doc, ch, %*{"cc": cc}, follows, "", output)

proc knob_for(doc: JsonNode, ch, cc: int, follows = -1, output = ""): tuple[gear, knob: string] =
  ## The knob on this channel and CC, made on the channel's own gear if there's
  ## none. `follows` 0 / 1: on gear that doesn't / does follow (-1: either);
  ## `output`: where the gear sends ("" everywhere).
  proc fits(g: JsonNode): bool =
    (follows < 0 or g{"follows"}.get_bool(false) == (follows == 1)) and
      gear_output(g) == output
  for id, g in doc["gear"].pairs:
    if g{"channel"}.get_int == ch and g.fits:
      for k in g{"knobs"}.get_elems:
        if k{"cc"}.get_int(-1) == cc and k{"channel"} == nil: return (id, k["id"].get_str)
  var gid = "midi" & $ch & (if output != "": "_" & output else: "")
  if doc["gear"]{gid} != nil and not doc["gear"][gid].fits: gid = gid & "_in"
  if doc["gear"]{gid} == nil:
    doc["gear"][gid] = %*{"name": "MIDI ch " & $ch & (if output != "": " (" & output.to_upper_ascii & ")" else: ""),
                          "channel": ch}
    if follows == 1: doc["gear"][gid]["follows"] = %true
    if output != "": doc["gear"][gid]["output"] = %output
  let g = doc["gear"][gid]
  if g{"knobs"} == nil: g["knobs"] = new_j_array()
  g["knobs"].add %*{"id": "cc" & $cc, "name": "CC " & $cc, "cc": cc}
  (gid, "cc" & $cc)

proc action_for(doc: JsonNode, m: JsonNode): tuple[gear, action: string] =
  ## Gear's action sending just this message (a boot message's), made on the
  ## channel's own gear (`midi<n>`) if there's none.
  let ch = m{"channel"}.get_int(1).clamp(1, 16)
  let msg = doc_message(m, ch)
  for id, g in doc["gear"].pairs:
    if g{"channel"}.get_int == ch:
      for a in g{"actions"}.get_elems:
        if a{"send"} == %[msg] and a{"release"}.get_elems.len == 0: return (id, a["id"].get_str)
  let gid = "midi" & $ch
  if doc["gear"]{gid} == nil: doc["gear"][gid] = %*{"name": "MIDI ch " & $ch, "channel": ch}
  let g = doc["gear"][gid]
  let d1 = m{"data1"}.get_int(0)
  let d2 = m{"data2"}.get_int(0)
  let (base, name) = case m{"type"}.get_str("cc")
    of "pc": ("pc" & $d1, "PC " & $d1)
    of "note_on": ("note" & $d1 & "_" & $d2, "Note " & $d1 & " (" & $d2 & ")")
    of "note_off": ("note_off" & $d1, "Note " & $d1 & " off")
    else: ("cc" & $d1 & "_" & $d2, "CC " & $d1 & " = " & $d2)
  var taken: HashSet[string]
  for a in g{"actions"}.get_elems: taken.incl a{"id"}.get_str
  var id = base
  var n = 2
  while id in taken:
    id = base & "_" & $n
    inc n
  if g{"actions"} == nil: g["actions"] = new_j_array()
  g["actions"].add %*{"id": id, "name": name, "send": [msg]}
  (gid, id)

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
  doc.drop "editor"                       # which rig it is: the pedal's own record of it
  if system{"rig_id"}.get_str("") != "": doc["editor"] = %*{"id": system["rig_id"]}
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
        if rec{"label"}.get_str != "" and c.plain_label: c["label"] = rec["label"]   # relabelled on the pedal
        controls.add c
      continue
    var c = %*{"kind": "switch", "index": index}
    if rec{"label"}.get_str != "": c["label"] = rec["label"]
    let mode = rec{"send_mode"}.get_str("toggle")
    const Known = ["name", "label", "send_mode", "channel", "cc", "cc_enabled", "on_value", "off_value",
                   "on_messages", "off_messages", "feedback_mode", "color", "lit_level", "unlit_color",
                   "unlit_level", "output"]
    if mode in ["toggle", "momentary"]:
      let ch = record_channel(rec)
      let fb = rec{"feedback_mode"}.get_str("midi")
      let g = gear_for_switch(doc, ch, record_on_off(rec, ch), fb == "midi", rec{"label"}.get_str(""),
                              rec{"output"}.get_str(""))
      c["on"] = if mode == "toggle": %*{"press": [{"op": "toggle", "gear": g}]}
                else: %*{"press": [{"op": "turn", "gear": g, "on": true}], "release": [{"op": "turn", "gear": g, "on": false}]}
      if fb != "disabled":
        c["light"] = record_light(rec, g)
      keep_pedal(rec, c, Known)
    elif mode == "disabled":
      keep_pedal(rec, c, Known)        # what it would send stays on the pedal
    else:
      keep_pedal(rec, c, ["name", "label"])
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
    of "page": c["turn"] = %"page"
    else:
      if rec{"cc"} != nil and rec{"mode"}.get_str("absolute") == "relative":
        let (g, k) = knob_for(doc, record_channel(rec), rec["cc"].get_int, -1, rec{"output"}.get_str(""))
        c["turn"] = %"midi"
        c["knob"] = %*{"gear": g, "knob": k}
        c["relative"] = %true
      elif rec{"cc"} != nil:
        let (g, k) = knob_for(doc, record_channel(rec), rec["cc"].get_int,
                              ord(rec{"feedback_mode"}.get_str == "midi"), rec{"output"}.get_str(""))
        c["turn"] = %"midi"
        c["knob"] = %*{"gear": g, "knob": k}
        let lo = rec{"min"}.get_int(0)
        let hi = rec{"max"}.get_int(127)
        c["range"] = %*[lo, hi]
        # where it starts is the knob's start value (the middle needs no writing down)
        let init = rec{"init"}.get_int(middle(lo, hi))
        if init != middle(lo, hi):
          let gd = doc["gear"][g]
          if gd{"start"} == nil: gd["start"] = new_j_object()
          if gd["start"]{"knobs"} == nil: gd["start"]["knobs"] = new_j_object()
          gd["start"]["knobs"][k] = %init
    keep_pedal(rec, c, ["name", "mode", "channel", "cc", "min", "max", "init", "feedback_mode", "output"])
    let push = ctl{"push"}
    let pm = push{"send_mode"}.get_str("momentary")
    if push != nil and push{"cc"} != nil and pm != "disabled":   # a disabled one's CC stays on the pedal
      let g = plain_gear(doc, record_channel(push), push["cc"].get_int,
                         push{"feedback_mode"}.get_str == "midi", push{"output"}.get_str(""))
      c["on"] = if pm == "toggle": %*{"press": [{"op": "toggle", "gear": g}]}
                else: %*{"press": [{"op": "turn", "gear": g, "on": true}],
                         "release": [{"op": "turn", "gear": g, "on": false}]}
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
        let (g, k) = knob_for(doc, ch, rec["cc"].get_int, -1, rec{"output"}.get_str(""))
        c["on"] = %*{"change": [{"op": "knob", "gear": g, "knob": k, "value": {"input": "position"}}]}
        let lo = rec{"min"}.get_int(0)
        let hi = rec{"max"}.get_int(127)
        if (lo, hi) != (0, 127): c["range"] = %*[lo, hi]
      of "toggle":
        let g = plain_gear(doc, ch, rec["cc"].get_int, rec{"feedback_mode"}.get_str == "midi",
                           rec{"output"}.get_str(""))
        c["on"] = %*{"press": [{"op": "toggle", "gear": g}]}
      else:
        let g = plain_gear(doc, ch, rec["cc"].get_int, rec{"feedback_mode"}.get_str == "midi",
                           rec{"output"}.get_str(""))
        c["on"] = %*{"press": [{"op": "turn", "gear": g, "on": true}], "release": [{"op": "turn", "gear": g, "on": false}]}
    keep_pedal(rec, c, ["name", "mode", "channel", "cc", "cal_min", "cal_max", "min", "max", "feedback_mode",
                        "output"])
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
  # the boot message is the first of the start steps: an action sending it
  var boot = new_j_array()
  for m in system{"boot_message"}.get_elems:
    let (g, a) = action_for(doc, m)
    boot.add %*{"op": "trigger", "gear": g, "action": a}
  if boot.len > 0:
    for st in doc{"start"}.get_elems: boot.add st
    doc["start"] = boot
  if system != nil:
    doc["display"] = %*{"switches": system{"switches"}.get_bool(true),
                        "status": system{"status"}.get_str("always"),
                        "log_midi": system{"log_midi"}.get_str("both")}
    let ul = system{"unlit_level"}.get_int(DefaultUnlitLevel)
    if ul != DefaultUnlitLevel: doc["display"]["unlit"] = %ul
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
