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

import std/[json, strutils]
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
        var rec = to_record(ct)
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

  if adv.len == 0: return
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
