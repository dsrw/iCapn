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
import ./[compiler, program, v1, learn_table]
import ../config_json
import ./source_pack
from ../models/config import default_palette, default_config, Config, `advanced_src=`, advanced_src,
                            MAX_PAGES
from ../models/palette import FULL_LEVEL, DEFAULT_UNLIT_LEVEL
from ../models/controls import MAX_SWITCH_GROUPS, MAX_EXTRA_MESSAGES

const DEFAULT_STATUS = "changes"
  ## `display.status` left out (`default_system`'s: FIRMWARE-CHANGES, e5f8eb7)

export compiler, v1

type
  DocumentError* = object of CatchableError

  Split* = object
    controls*: string        ## controls.json for the config blob
    source*: string          ## the stored source ("" = none)
    program*: seq[uint8]     ## compiled from `source` (empty if none)
    advanced*: seq[string]   ## which controls ended up advanced ("switch 3", ...)
    more*: seq[string]       ## switches with a record and more steps, the program's (UNIFIED-CONFIG.md)
    encoder_use*: string     ## the System setting the document asks for ("" = leave it)
    boot_message*: string    ## system.json's boot_message (JSON; "": none): the document's
                             ## `start`, when it's only actions' messages (else the program runs it)

const
  SOURCE_JSON* = '\0'        ## stored-source format byte: JSON follows
  SOURCE_DEFLATE* = '\1'     ## raw-deflated JSON (`source_pack`): what `split` stores
  PLACEHOLDER_KEYS = ["label"]
    ## What an advanced record keeps of the pedal's: controls have no names,
    ## and a switch's label comes from the document.

proc fail(msg: string) {.noreturn.} = raise new_exception(DocumentError, msg)

proc describe(ct: JsonNode): string =
  let kind = ct{"kind"}.get_str("control")
  if ct.is_controller_control: kind & " " & ct{"gear"}.get_str & "/" & ct{"part"}.get_str
  elif kind == "encoder": "encoder"
  else: kind & " " & $ct{"index"}.get_int(0)

proc drop(o: JsonNode, k: string) =
  if o.has_key(k): o.delete k

proc only_keys(o: JsonNode, keys: open_array[string]): bool =
  for k, _ in o.pairs:
    if k notin keys: return false
  true

# --- who uses which gear -------------------------------------------------------------

proc part_key(g, p: string): string = g & "/" & p
  ## A part's own count: controls using different parts of one gear (two
  ## toggles, two knobs) don't share it.

proc count_refs(n: JsonNode, gear: JsonNode, into: var CountTable[string]) =
  ## Every mention of a gear's part: steps ({"gear": g, "part": p}), reads
  ## ({"on": g, "part": p} …), lights, a group's settings, each
  ## counted as "g/p".
  if n == nil: return
  case n.kind
  of JObject:
    let p = n{"part"}.get_str("")
    if p != "":
      for k in ["gear", "on", "option", "knob", "pad"]:
        let g = n{k}.get_str("")
        if g != "" and gear{g} != nil:
          into.inc part_key(g, p)
          break
    for k, v in n.pairs:
      if k == "sets" and v.kind == JObject:
        for g, s in v.pairs:
          if gear{g} == nil: continue
          for pid, _ in s.get_fields: into.inc part_key(g, pid)
      elif v.kind in {JObject, JArray}: count_refs(v, gear, into)
  of JArray:
    for v in n: count_refs(v, gear, into)
  else: discard

proc refs_outside(doc, ct: JsonNode): CountTable[string] =
  ## Mentions of each gear's parts anywhere in the document but this control
  ## (and the gear itself, but for its options' and toggles' own steps).
  let gear = doc{"gear"}
  if gear == nil: return
  for k, v in doc.pairs:
    if k == "gear":
      for _, g in v.pairs:
        for li in g.parts(LISTS):
          for o in li.options:
            count_refs(o{"do"}, gear, result)               # its When chosen steps
        for t in g.parts(TOGGLES):
          for key in ["do_on", "do_off"]: count_refs(t{key}, gear, result)
    elif k == "controls":
      for c in v:
        if c != ct: count_refs(c, gear, result)
    else: count_refs(v, gear, result)

# --- standard shapes -------------------------------------------------------------------

proc is_toggle(acts: JsonNode, g, p: var string): bool =
  if acts == nil or acts.kind != JArray or acts.len != 1: return false
  let a = acts[0]
  if a{"op"}.get_str != "toggle" or a{"gear"} == nil or a{"part"} == nil or
     not a.only_keys(["op", "gear", "part"]): return false
  g = a["gear"].get_str
  p = a["part"].get_str
  true

proc is_turn(acts: JsonNode, on: bool, g, p: var string): bool =
  if acts == nil or acts.kind != JArray or acts.len != 1: return false
  let a = acts[0]
  if a{"op"}.get_str != "turn" or a{"gear"} == nil or a{"part"} == nil or a{"on"} == nil or
     a["on"].kind != JBool or a["on"].get_bool != on or not a.only_keys(["op", "gear", "part", "on"]): return false
  g = a["gear"].get_str
  p = a["part"].get_str
  true

proc mentions_list(n: JsonNode, gid, pid: string, skip: JsonNode): bool =
  ## Anything in `n` (but `skip`) naming the list `gid`'s `pid`: a step, a
  ## read, a light, a group's setting.
  if n == nil or n == skip: return false
  case n.kind
  of JObject:
    if n{"part"}.get_str("") == pid:
      for k in ["gear", "on", "option", "knob", "pad"]:
        if n{k}.get_str("") == gid: return true
    for k, v in n.pairs:
      if k == "sets" and v.kind == JObject and v{gid}{pid} != nil: return true
      if mentions_list(v, gid, pid, skip): return true
  of JArray:
    for v in n:
      if mentions_list(v, gid, pid, skip): return true
  else: discard
  false

proc states_toggle(doc, ct: JsonNode, own: JsonNode = nil): tuple[gear, part: string, momentary: bool] =
  ## A control whose two states turn one toggle off and on, stepped through
  ## by a press (toggle) or pressed into the second and let go into the
  ## first (momentary), its states named by nothing else: what the pedal's
  ## own records do. ("", "") for any other. Only Off then On: a record has no
  ## order of its own, and `merge` makes its states Off, On (and a momentary
  ## written On, Off would be on until pressed), so the other order is the
  ## program's.
  let (g, p, on_state) = toggle_states(ct)
  if g == "" or on_state != 1: return
  let st = ct["states"]
  if ct{"start"} != nil and ct["start"] != st[0]["id"]: return     # the pedal's start off
  for x in st:
    if not x.only_keys(["id", "name", "color", "level", "dim", "do"]): return
  let sid = states_list_id(ct)
  let on = ct{"on"}
  if on == nil: return
  var momentary = false
  if on.only_keys(["press"]) and on{"press"} == %*[{"op": "next", "gear": PEDAL_ID, "part": sid}]: discard
  elif on.only_keys(["press", "release"]) and
       on{"press"} == %*[{"op": "pick", "gear": PEDAL_ID, "part": sid, "option": st[1]["id"]}] and
       on{"release"} == %*[{"op": "pick", "gear": PEDAL_ID, "part": sid, "option": st[0]["id"]}]:
    momentary = true
  else: return
  if mentions_list(doc, PEDAL_ID, sid, if own != nil: own else: ct): return
  (g, p, momentary)

proc toggled_by(doc, ct: JsonNode): tuple[gear, part: string] =
  ## The toggle a switch turns on and off as the pedal's records do (a
  ## toggle, a momentary, two states turning it): its gear and part, else ("", "").
  if ct.has_states:
    let (g, p, _) = states_toggle(doc, ct)
    return (g, p)
  var g, p = ""
  let on = ct{"on"}
  if is_toggle(on{"press"}, g, p) or is_turn(on{"press"}, true, g, p): return (g, p)

proc pedal_group*(g: JsonNode): int =
  ## A group's number on the pedal (its `exclusive`, 1..8: UNIFIED-CONFIG.md,
  ## "Exclusive groups"); 0 for none (one at a time with none, or not).
  if g{"exclusive"} != nil and g["exclusive"].kind == JInt: g["exclusive"].get_int else: 0

proc named_groups(n: JsonNode, into: var HashSet[string]) =
  ## Groups a step, a light or a state names (`"group": id`).
  case n.kind
  of JObject:
    for k, v in n.pairs:
      if k == "group" and v.kind == JString: into.incl v.get_str
      else: named_groups(v, into)
  of JArray:
    for v in n: named_groups(v, into)
  else: discard

proc states_colors(ct: JsonNode): tuple[ok: bool, rec: JsonNode] =
  ## Two states' colors as a standard switch's: lit the second's, unlit the
  ## first's (`dim`: the rig's unlit brightness; none: dark). Nil: no light.
  let st = ct["states"]
  let a = st[0]
  let b = st[1]
  let color = b{"color"}.get_int(0)
  if color <= 0:
    return (a{"color"}.get_int(0) <= 0, nil)
  if b{"dim"}.get_bool(false): return (false, nil)
  var rec = %*{"color": color, "lit_level": b{"level"}.get_int(FULL_LEVEL), "unlit_color": 0, "unlit_level": -1}
  let uc = a{"color"}.get_int(0)
  if uc <= 0: rec["unlit_level"] = %0
  else:
    if uc != color: rec["unlit_color"] = %uc
    if not a{"dim"}.get_bool(false): rec["unlit_level"] = %a{"level"}.get_int(FULL_LEVEL)
  (true, rec)

proc on_off_states(c: JsonNode, g, p: string, momentary: bool, rec: JsonNode) =
  ## A control the pedal's records turn a toggle on and off with, as two
  ## states (Off, On) stepped through, or pressed On and let go Off; with
  ## `rec`'s colors (nil: no light).
  let sid = states_list_id(c)
  var off = %*{"id": "off", "name": "Off"}
  var on = %*{"id": "on", "name": "On"}
  if rec != nil:
    let color = rec{"color"}.get_int(1)
    on["color"] = %color
    let lit = rec{"lit_level"}.get_int(FULL_LEVEL)
    if lit != FULL_LEVEL: on["level"] = %lit
    let uc = rec{"unlit_color"}.get_int(0)
    let ul = rec{"unlit_level"}.get_int(-1)
    if ul != 0:
      off["color"] = %(if uc > 0: uc else: color)
      if ul < 0: off["dim"] = %true
      elif ul != FULL_LEVEL: off["level"] = %ul
  off["do"] = %*[{"op": "turn", "gear": g, "part": p, "on": false}]
  on["do"] = %*[{"op": "turn", "gear": g, "part": p, "on": true}]
  c["states"] = %*[off, on]
  c["on"] = if momentary:
              %*{"press": [{"op": "pick", "gear": PEDAL_ID, "part": sid, "option": "on"}],
                 "release": [{"op": "pick", "gear": PEDAL_ID, "part": sid, "option": "off"}]}
            else: %*{"press": [{"op": "next", "gear": PEDAL_ID, "part": sid}]}

proc record_message(m: JsonNode, ch: int): JsonNode

proc sent_messages(steps: JsonNode, ch: int): tuple[ok: bool, msgs: seq[JsonNode]] =
  ## A toggle's own steps (`do_on`, `do_off`) as a switch record's messages:
  ## only Send MIDI steps, nothing conditional, each message one a record
  ## holds (on the step's channel, else the gear's `ch`).
  for a in steps.get_elems:
    if not a.is_send_midi or not a.only_keys(["op", "midi", "channel"]): return
    let c = a{"channel"}.get_int(ch)
    for m in a["midi"]:
      if m.kind != JObject or m{"channel"} != nil: return
      let r = record_message(m, c)
      if r == nil: return
      result.msgs.add r
  result.ok = true

proc toggle_of(doc: JsonNode, g, p: string): JsonNode =
  ## Gear's toggle the pedal's own records can run: on gear that sends (not
  ## a Memory), starting off, its own steps only sending messages, one each
  ## way at most (MAX_EXTRA_MESSAGES: what the pedal's menus edit). Nil otherwise.
  let gd = doc{"gear"}{g}
  if gd == nil or gd.is_memory: return nil
  let t = gd.find_in(TOGGLES, p)
  if t == nil or t{"start"}.get_bool(false): return nil
  for k in ["do_on", "do_off"]:                # other steps, or more messages: the program's
    let (ok, msgs) = sent_messages(t{k}, gd{"channel"}.get_int(1))
    if not ok or msgs.len > MAX_EXTRA_MESSAGES: return nil
  t

proc plain_on_off(doc: JsonNode, g, p: string): bool =
  ## A toggle an expression pedal or the push can turn on and off: a CC
  ## sending 127 / 0 and nothing else, starting off.
  let t = toggle_of(doc, g, p)
  t != nil and t{"cc"} != nil and t{"on"}.get_int(127) == 127 and t{"off"}.get_int(0) == 0 and
    t{"do_on"}.get_elems.len == 0 and t{"do_off"}.get_elems.len == 0

proc record_message(m: JsonNode, ch: int): JsonNode =
  ## A gear message ({"cc": n, "value": v} …) as a switch record's, or nil.
  check_message(m)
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

proc switch_on_off(doc: JsonNode, g, p: string): bool =
  ## A toggle a footswitch's own record can turn on and off: its CC (any on
  ## and off values) or none, then messages the record can hold (its own
  ## steps, only sending them); starting off.
  toggle_of(doc, g, p) != nil

proc light_colors(light: JsonNode, g, p: string, momentary: bool): tuple[ok: bool, rec: JsonNode] =
  ## A light the pedal's switch can show: lit while its gear is on (or, held,
  ## while down), as the record's color fields (nil: no light).
  if light == nil: return (true, nil)
  if light.kind != JObject: return (false, nil)
  let follows = light{"when"} != nil and light["when"] == %*{"on": g, "part": p}
  let held = momentary and light{"while"}.get_str == "down"
  if not (follows or held) or light{"color"} == nil or light["color"].kind != JInt or
     not light.only_keys(["when", "while", "color", "level", "unlit"]): return (false, nil)
  let color = light["color"].get_int
  var rec = %*{"color": color, "lit_level": light{"level"}.get_int(FULL_LEVEL),
               "unlit_color": 0, "unlit_level": -1}
  let u = light{"unlit"}
  if u != nil:
    if u.kind == JString and u.get_str == "off": rec["unlit_level"] = %0
    elif u.kind == JObject and u.only_keys(["color", "level"]):
      let uc = u{"color"}.get_int(color)
      if uc != color: rec["unlit_color"] = %uc
      if u{"level"} != nil: rec["unlit_level"] = %u["level"].get_int
    else: return (false, nil)
  (true, rec)

const CALIBRATION = ["cal_min", "cal_max"]
  ## A jack's calibration is the pedal's own (it fits the expression pedal
  ## plugged in), never the rig's: an upload keeps whatever the pedal has.

proc pedal_fields(ct: JsonNode, rec: JsonNode) =
  ## Record fields the document doesn't model (a pad …) go back as they came.
  for k, v in ct{"pedal"}.get_fields:
    if k notin CALIBRATION: rec[k] = v

proc from_base(base: JsonNode): JsonNode =
  ## A record to fill in, starting from the pedal's own: what the document
  ## doesn't say (a CC turned off, the colors of a switch with no light, a
  ## jack's calibration) stays as the pedal has it.
  result = if base != nil and base.kind == JObject: base.copy else: new_j_object()
  for k in ["advanced", "name", "label", "paged", "page"]: result.drop k

proc set_or_drop(rec: JsonNode, k: string, v: JsonNode, default: JsonNode) =
  if v == nil or v == default: rec.drop k
  else: rec[k] = v

proc plain_label(ct: JsonNode): bool =
  ## No label, or one that's just words (not one that changes).
  ct{"label"} == nil or ct["label"].kind == JString

proc switch_record_for(doc, ct, base: JsonNode, g, p: string, momentary: bool, colors: JsonNode,
                       own: JsonNode = nil): JsonNode

proc plain_states(ct: JsonNode): bool =
  ## A jack's or the push's states: no colors (they have no light).
  for x in ct["states"]:
    if not x.only_keys(["id", "name", "do"]): return false
  true

proc pad_record(doc, ct, base: JsonNode): JsonNode =
  ## A switch pressing one pad (its note on while down), its light the pad's
  ## color: the pedal's pad record (PADS.md), when the pad is one a record
  ## reaches (notes 36..51, A1..B8) and nothing else uses it. Nil otherwise.
  let on = ct{"on"}
  if on == nil or not on.only_keys(["press"]) or on["press"].kind != JArray or on["press"].len != 1:
    return nil
  let a = on["press"][0]
  if a{"op"}.get_str != "press" or not a.only_keys(["op", "gear", "part"]): return nil
  let g = a{"gear"}.get_str
  let p = a{"part"}.get_str
  if ct{"light"} != %*{"pad": g, "part": p}: return nil
  let gd = doc{"gear"}{g}
  if gd == nil or gd.is_memory: return nil
  let pd = gd.find_in(PADS, p)
  if pd == nil or pd{"do"} != nil: return nil     # its own steps: the program's
  let n = pd.pad_note - AKAI_FIRST_NOTE
  if n notin 0 ..< 16 or refs_outside(doc, ct)[part_key(g, p)] > 0: return nil
  result = from_base(base)
  pedal_fields(ct, result)
  if ct{"label"} != nil: result["label"] = ct["label"]
  result["send_mode"] = %"pad"
  result["channel"] = %gd.pad_channel
  result["pad"] = %*{"bank": (if n >= 8: "B" else: "A"), "index": n mod 8 + 1}

proc page_ids(doc: JsonNode): seq[string] =
  ## The document's pages' ids, with two or more (none: one page).
  let ps = doc{"pages"}.get_elems
  if ps.len >= 2:
    for p in ps: result.add p{"id"}.get_str

proc constant_light(light: JsonNode): tuple[ok: bool, color, level: int] =
  ## A light that's always the one color (a palette number, or
  ## {"color": n, "level": l}); none, or "off": dark (color 0).
  if light == nil: return (true, 0, FULL_LEVEL)
  case light.kind
  of JInt: (true, light.get_int, FULL_LEVEL)
  of JString: (light.get_str == "off", 0, FULL_LEVEL)
  of JObject:
    if not light.only_keys(["color", "level"]) or light{"color"}.kind != JInt: return
    (true, light["color"].get_int, light{"level"}.get_int(FULL_LEVEL))
  else: (false, 0, 0)

proc page_switch_record(doc, ct, base: JsonNode): JsonNode =
  ## A switch going to the next or previous page, or to one, as the pedal's
  ## record (UNIFIED-CONFIG.md, "Pages"), or nil. Next and Previous are lit
  ## in a color of their own (or dark); Go to page lit on its page (as
  ## Switch's lights are: its unlit color elsewhere).
  let on = ct{"on"}
  if ct.has_states or on == nil or not on.only_keys(["press"]) or on["press"].kind != JArray or
     on["press"].len != 1: return nil
  let a = on["press"][0]
  let ids = page_ids(doc)
  if ids.len < 2 or a{"gear"}.get_str != PEDAL_ID or a{"part"}.get_str != PEDAL_PAGE: return nil
  result = from_base(base)
  for k in ["channel", "cc", "cc_enabled", "on_value", "off_value", "on_messages", "off_messages",
            "feedback_mode", "pad", "page"]: result.drop k
  if ct{"label"} != nil: result["label"] = ct["label"]
  let light = ct{"light"}
  case a{"op"}.get_str
  of "next", "prev":
    if not a.only_keys(["op", "gear", "part"]): return nil
    result["send_mode"] = %(if a["op"].get_str == "next": "next_page" else: "prev_page")
    let (ok, color, level) = constant_light(light)
    if not ok: return nil
    result["color"] = %color
    result.set_or_drop("lit_level", %level, %FULL_LEVEL)
    result.drop "unlit_color"
    result.drop "unlit_level"
  of "pick":
    if not a.only_keys(["op", "gear", "part", "option"]): return nil
    let k = ids.find(a{"option"}.get_str)
    if k < 0: return nil
    result["send_mode"] = %"go_page"
    result["page"] = %k
    let (ok, color, level) = constant_light(light)
    if ok:                                  # always the one color: unlit as lit
      result["color"] = %color
      result.set_or_drop("lit_level", %level, %FULL_LEVEL)
      result.drop "unlit_color"
      result["unlit_level"] = %level
    else:
      let on_it = %*{"eq": [{"option": PEDAL_ID, "part": PEDAL_PAGE}, ids[k]]}
      if light.kind != JObject or light{"when"} != on_it: return nil
      var l = light.copy
      l.drop "when"
      l["when"] = %*{"on": "x", "part": "y"}
      let (lok, colors) = light_colors(l, "x", "y", false)
      if not lok or colors == nil: return nil
      result["color"] = colors["color"]
      result.set_or_drop("lit_level", colors["lit_level"], %FULL_LEVEL)
      result.set_or_drop("unlit_color", colors["unlit_color"], %0)
      result.set_or_drop("unlit_level", colors["unlit_level"], %(-1))
  else: return nil
  pedal_fields(ct, result)

proc tuner_switch_record(ct, base: JsonNode): JsonNode =
  ## A switch opening and closing the tuner (TUNER.md) as the pedal's record,
  ## or nil: lit in a color of its own (or dark), or while the tuner's up.
  let on = ct{"on"}
  if ct.has_states or on == nil or not on.only_keys(["press"]) or on["press"].kind != JArray or
     on["press"].len != 1 or on["press"][0] != %*{"op": "toggle", "gear": PEDAL_ID, "part": PEDAL_TUNER}:
    return nil
  result = from_base(base)
  for k in ["channel", "cc", "cc_enabled", "on_value", "off_value", "on_messages", "off_messages",
            "feedback_mode", "pad", "page", "group"]: result.drop k
  if ct{"label"} != nil: result["label"] = ct["label"]
  result["send_mode"] = %"tuner"
  let light = ct{"light"}
  let (ok, color, level) = constant_light(light)
  if ok:                                    # always the one color: unlit as lit
    result["color"] = %color
    result.set_or_drop("lit_level", %level, %FULL_LEVEL)
    result.drop "unlit_color"
    result["unlit_level"] = %level
  else:
    let (lok, colors) = light_colors(light, PEDAL_ID, PEDAL_TUNER, false)
    if not lok or colors == nil: return nil
    result["color"] = colors["color"]
    result.set_or_drop("lit_level", colors["lit_level"], %FULL_LEVEL)
    result.set_or_drop("unlit_color", colors["unlit_color"], %0)
    result.set_or_drop("unlit_level", colors["unlit_level"], %(-1))
  pedal_fields(ct, result)

proc switch_record_of(doc, ct, base: JsonNode, own: JsonNode = nil): JsonNode =
  let paged = ct{"page"} != nil and ct["page"].kind == JString and ct["page"].get_str in page_ids(doc)
  if (ct{"page"} != nil and not paged) or
     not ct.only_keys(["kind", "index", "label", "on", "light", "pedal", "states", "page"]) or
     not ct.plain_label: return nil
  if not ct.has_states and ct{"on"}{"press"}{0}{"gear"}.get_str == PEDAL_ID and
     ct{"on"}{"press"}{0}{"part"}.get_str == PEDAL_PAGE:
    return page_switch_record(doc, ct, base)
  if not ct.has_states and ct{"on"}{"press"}{0}{"gear"}.get_str == PEDAL_ID and
     ct{"on"}{"press"}{0}{"part"}.get_str == PEDAL_TUNER:
    return tuner_switch_record(ct, base)
  if not ct.has_states and ct{"on"}{"press"}{0}{"op"}.get_str == "press":
    return pad_record(doc, ct, base)
  if ct.has_states:
    let (g, p, momentary) = states_toggle(doc, ct, own)
    if g == "" or ct{"light"} != nil: return nil
    let (ok, colors) = states_colors(ct)
    if not ok: return nil
    return switch_record_for(doc, ct, base, g, p, momentary, colors, own)
  result = from_base(base)
  if ct{"label"} != nil: result["label"] = ct["label"]
  let on = ct{"on"}
  if on == nil or on.len == 0:
    if ct{"light"} != nil: return nil
    result["send_mode"] = %"disabled"
    pedal_fields(ct, result)
    return
  var g, p = ""
  var momentary = false
  if on.only_keys(["press"]) and is_toggle(on{"press"}, g, p): discard
  elif on.only_keys(["press", "release"]) and is_turn(on{"press"}, true, g, p):
    var g2, p2 = ""
    if on{"release"} == nil or not is_turn(on{"release"}, false, g2, p2) or g2 != g or p2 != p: return nil
    momentary = true
  else: return nil
  let (ok, colors) = light_colors(ct{"light"}, g, p, momentary)
  if not ok: return nil
  return switch_record_for(doc, ct, base, g, p, momentary, colors, own)

proc core_of(doc, ct: JsonNode): tuple[core, rest: JsonNode] =
  ## A switch turning a toggle on and off as a record does, with more steps
  ## (UNIFIED-CONFIG.md, "A record and more steps"): that much as a control of
  ## its own (`core`, for its record), and the switch with `{"op": "record"}`
  ## where it was (`rest`, the program's: its press and release reach the
  ## record there, whatever the pedal's menus make of it). Its label and light
  ## are the record's; the rest mustn't name the toggle (it's the record's).
  ## (nil, nil) when it has no such toggle.
  if ct{"kind"}.get_str != "switch" or ct{"page"} != nil or ct.same_as != nil: return
  let on = ct{"on"}
  if on == nil or on.kind != JObject: return
  let press = on{"press"}.get_elems
  let release = on{"release"}.get_elems
  if ct.has_states:
    # Its own two states turning a toggle (Remembers its own state, as `merge` writes a
    # record): stepped through, or pressed into On and let go into Off.
    let (g, p, on_state) = toggle_states(ct)
    let st = ct["states"]
    if g == "" or on_state != 1 or st.len != 2: return
    let sid = states_list_id(ct)
    let step = %*{"op": "next", "gear": PEDAL_ID, "part": sid}
    let pick_on = %*{"op": "pick", "gear": PEDAL_ID, "part": sid, "option": st[1]{"id"}}
    let pick_off = %*{"op": "pick", "gear": PEDAL_ID, "part": sid, "option": st[0]{"id"}}
    var k = press.find(step)
    var k2 = -1
    if k < 0:
      k = press.find(pick_on)
      k2 = release.find(pick_off)
      if k < 0 or k2 < 0: return
    var core = %*{"kind": "switch", "index": ct{"index"}, "states": st}
    for key in ["label", "light", "pedal", "start"]:
      if ct{key} != nil: core[key] = ct[key]
    core["on"] = if k2 >= 0: %*{"press": [press[k]], "release": [release[k2]]} else: %*{"press": [press[k]]}
    var rest = ct.copy
    for key in ["label", "light", "pedal", "start", "states"]: rest.drop key
    if st[1]{"color"} != nil:               # (its color lit: the program's looks, as below)
      rest["light"] = if st[1]{"level"} != nil: %*{"color": st[1]["color"], "level": st[1]["level"]}
                      else: st[1]["color"]
    rest["on"]["press"].elems[k] = %*{"op": "record", "edge": "press", "form": "states"}
    let up = %*{"op": "record", "edge": "release", "form": "states"}
    if k2 >= 0: rest["on"]["release"].elems[k2] = up
    elif rest["on"]{"release"} == nil: rest["on"]["release"] = %[up]
    else: rest["on"]["release"].elems.insert(up, 0)
    var refs: CountTable[string]
    count_refs(rest, doc{"gear"}, refs)
    if refs[part_key(g, p)] > 0 or mentions_list(rest, PEDAL_ID, sid, nil): return
    return (core, rest)
  for k, a in press:
    var g, p = ""
    var k2 = -1
    if not is_toggle(%[a], g, p):
      if not is_turn(%[a], true, g, p): continue
      for j, b in release:
        var g2, p2 = ""
        if is_turn(%[b], false, g2, p2) and g2 == g and p2 == p:
          k2 = j
          break
      if k2 < 0: continue
    var core = %*{"kind": "switch", "index": ct{"index"}}
    for key in ["label", "light", "pedal"]:
      if ct{key} != nil: core[key] = ct[key]
    core["on"] = if k2 >= 0: %*{"press": [a], "release": [release[k2]]} else: %*{"press": [a]}
    var rest = ct.copy
    for key in ["label", "light", "pedal"]: rest.drop key
    let light = ct{"light"}                 # (its color lit, for the program's looks: a hold toward
    if light != nil and light.kind == JObject and light{"color"} != nil:   # editing knobs, editing)
      rest["light"] = if light{"level"} != nil: %*{"color": light["color"], "level": light["level"]}
                      else: light["color"]
    rest["on"]["press"].elems[k] = %*{"op": "record", "edge": "press"}
    let up = %*{"op": "record", "edge": "release"}
    if k2 >= 0: rest["on"]["release"].elems[k2] = up
    elif rest["on"]{"release"} == nil: rest["on"]["release"] = %[up]
    else: rest["on"]["release"].elems.insert(up, 0)
    var refs: CountTable[string]
    count_refs(rest, doc{"gear"}, refs)
    if refs[part_key(g, p)] > 0: continue
    return (core, rest)

proc switch_record(doc, ct, base: JsonNode, grouped: Table[string, int], own: JsonNode = nil): JsonNode =
  ## The pedal's record for a switch it can run itself, or nil. On a page of
  ## its own (a rig with pages), the record it has there. Turning a toggle in a
  ## group the records run (`grouped`: its toggles' numbers, `record_groups`),
  ## that group's number, its `group`.
  result = switch_record_of(doc, ct, base, own)
  if result == nil: return
  let (g, p) = toggled_by(doc, ct)
  let n = grouped.get_or_default(part_key(g, p), 0)
  if n == 0: return
  if result{"send_mode"}.get_str notin ["toggle", "momentary"]: return nil
  result["group"] = %n

proc record_and_rest(doc, ct, base: JsonNode, grouped: Table[string, int]): tuple[rec, rest: JsonNode] =
  ## A switch's record, and what's left of it for the program: nil when the
  ## record says it all, the switch with its record's place in its steps when
  ## it has more (`core_of`: the record `more`). (nil, nil): the program's.
  let rec = switch_record(doc, ct, base, grouped)
  if rec != nil: return (rec, nil)
  let (core, rest) = core_of(doc, ct)
  if core == nil: return
  let r = switch_record(doc, core, base, grouped, own = ct)
  if r == nil or r{"send_mode"}.get_str notin ["toggle", "momentary"]: return
  r["more"] = %true
  (r, rest)

proc record_groups(doc: JsonNode): tuple[view: JsonNode, grouped: Table[string, int]] =
  ## Groups one at a time the pedal's records run themselves (UNIFIED-CONFIG.md,
  ## "Exclusive groups"): with a number (1..8), setting only toggles (on or
  ## off), named by no step, light or state, and each of their toggles turned
  ## on and off by one switch the pedal would run. The document without them
  ## (`view`: what else reads its parts), and each of their toggles' number. Any
  ## other group one at a time is the program's, and so its switches.
  var named: HashSet[string]
  for k, v in doc.pairs:
    if k != "groups": named_groups(v, named)
  var cands: seq[string]
  for id, g in doc{"groups"}.get_fields:
    if g.pedal_group == 0 or id in named: continue
    var ok = g{"sets"}.get_fields.len > 0
    for gid, s in g{"sets"}.get_fields:
      for pid, v in s.get_fields:
        if doc{"gear"}{gid} == nil or doc["gear"][gid].find_in(TOGGLES, pid) == nil or v.kind != JBool: ok = false
    if ok: cands.add id
  while true:
    var view = doc.copy
    for id in cands: view["groups"].delete id
    var grouped: Table[string, int]
    var group_of: Table[string, string]
    for id in cands:
      for gid, s in doc["groups"][id]{"sets"}.get_fields:
        for pid, _ in s.get_fields:
          grouped[part_key(gid, pid)] = doc["groups"][id].pedal_group
          group_of[part_key(gid, pid)] = id
    var count: CountTable[string]
    var bad: HashSet[string]
    for ct0 in doc{"controls"}.get_elems:
      if ct0{"kind"}.get_str != "switch": continue
      var ct = ct0                     # (a switch with more steps: its record's part, `core_of`)
      if switch_record_of(view, ct0, new_j_object()) == nil:
        let (core, _) = core_of(view, ct0)
        if core != nil: ct = core
      let (g, p) = toggled_by(view, ct)
      let key = part_key(g, p)
      if key notin grouped: continue
      count.inc key
      let rec = switch_record_of(view, ct, new_j_object(), own = ct0)
      if rec == nil or rec{"send_mode"}.get_str notin ["toggle", "momentary"]: bad.incl group_of[key]
    for key, id in group_of:
      if count[key] != 1: bad.incl id
    if bad.len == 0: return (view, grouped)
    cands.keep_it_if(it notin bad)

proc switch_record_for(doc, ct, base: JsonNode, g, p: string, momentary: bool, colors: JsonNode,
                       own: JsonNode = nil): JsonNode =
  ## The record of a switch turning `g`'s `p` on and off (`colors`: its
  ## light's, nil for none), or nil when the pedal can't run it by itself.
  ## (`own`: the control it's part of, when it's a switch's core: `core_of`.)
  if not switch_on_off(doc, g, p) or refs_outside(doc, if own != nil: own else: ct)[part_key(g, p)] > 0: return nil
  result = from_base(base)
  result.drop "group"                              # (the document's, if any: `switch_record`)
  if ct{"label"} != nil: result["label"] = ct["label"]
  let gd = doc["gear"][g]
  let oo = gd.find_in(TOGGLES, p)
  let follows = gd{"follows"}.get_bool(false)
  if follows and colors == nil: return nil   # memory following with no light: the program's
  let ch = gd{"channel"}.get_int(1)
  result["send_mode"] = %(if momentary: "momentary" else: "toggle")
  result["channel"] = %ch
  result["cc_enabled"] = %(oo{"cc"} != nil)
  if oo{"cc"} != nil:                              # with none, the pedal keeps the CC it had
    result["cc"] = oo["cc"]
    result.set_or_drop("on_value", oo{"on"}, %127)
    result.set_or_drop("off_value", oo{"off"}, %0)
  for (k, rk) in [("do_on", "on_messages"), ("do_off", "off_messages")]:
    var ms = new_j_array()
    for m in sent_messages(oo{k}, ch).msgs: ms.add m
    result.set_or_drop(rk, ms, new_j_array())
  result["feedback_mode"] = %(if colors == nil: "disabled" elif follows: "midi" else: "auto")
  if colors != nil:                               # with no light, the pedal keeps its colors
    result["color"] = colors["color"]
    result.set_or_drop("lit_level", colors["lit_level"], %FULL_LEVEL)
    result.set_or_drop("unlit_color", colors["unlit_color"], %0)
    result.set_or_drop("unlit_level", colors["unlit_level"], %(-1))
  pedal_fields(ct, result)

proc knob_turned(acts: JsonNode, input: string): tuple[gear, knob: string] =
  ## [{"op": "knob", gear, part, value: {"input": input}}] → its gear and knob.
  if acts == nil or acts.kind != JArray or acts.len != 1: return
  let a = acts[0]
  if a{"op"}.get_str == "knob" and a.only_keys(["op", "gear", "part", "value"]) and
     a{"value"} == %*{"input": input}:
    return (a["gear"].get_str, a["part"].get_str)

proc knob_of(doc: JsonNode, g, k: string): JsonNode =
  ## A knob of gear that sends (not a Memory's number), or nil.
  let gd = doc{"gear"}{g}
  if gd == nil or gd.is_memory: return nil
  gd.find_in(KNOBS, k)

proc knob_cc(doc: JsonNode, g, k: string): JsonNode =
  let kn = knob_of(doc, g, k)
  if kn == nil or kn{"channel"} != nil: nil else: kn{"cc"}

proc standard_switch*(doc: JsonNode, g, p: string): int =
  ## The footswitch (1-based) the pedal runs by itself that turns gear `g`'s
  ## toggle `p` on and off, or 0. The program has no say in that toggle, so
  ## the editor's Play flips it by pressing the switch.
  for ct in doc{"controls"}.get_elems:
    if ct{"kind"}.get_str != "switch" or ct{"page"} != nil: continue
    var tg, tp = ""
    if ct.has_states:
      let (sg, sp, momentary) = states_toggle(doc, ct)
      if momentary or sg != g or sp != p: continue
    elif ct{"on"} == nil or not ct["on"].only_keys(["press"]) or
       not is_toggle(ct["on"]["press"], tg, tp) or tg != g or tp != p: continue
    let rec = switch_record_of(doc, ct, nil)
    if rec != nil and rec{"send_mode"}.get_str == "toggle": return ct{"index"}.get_int(0)

proc expression_record(doc, ct, base: JsonNode): JsonNode =
  if ct{"page"} != nil or not ct.only_keys(["kind", "index", "on", "range", "pedal", "states"]): return nil
  var lo, hi = -1                  # what heel and toe send (continuous only)
  if ct{"range"} != nil:
    let r = ct["range"]
    if r.kind != JArray or r.len != 2 or r[0].kind != JInt or r[1].kind != JInt: return nil
    lo = r[0].get_int.clamp(0, 127)
    hi = r[1].get_int.clamp(0, 127)
  result = from_base(base)
  let on = ct{"on"}
  if on == nil or on.len == 0: return nil       # nothing to do: the pedal's own record stays
  var g, p = ""
  if on.only_keys(["change"]):
    (g, p) = knob_turned(on["change"], "position")
    if g == "" or knob_cc(doc, g, p) == nil: return nil
    let kn = knob_of(doc, g, p)
    result["mode"] = %"continuous"
    result["cc"] = kn["cc"]
    # heel to toe: the control's range, else the knob's own
    result["min"] = %(if lo >= 0: lo else: kn.knob_lo)
    result["max"] = %(if lo >= 0: hi else: kn.knob_hi)
  elif ct.has_states:
    let (sg, sp, momentary) = states_toggle(doc, ct)
    if sg == "" or not ct.plain_states or not plain_on_off(doc, sg, sp): return nil
    (g, p) = (sg, sp)
    result["mode"] = %(if momentary: "momentary" else: "toggle")
    result["cc"] = doc["gear"][g].find_in(TOGGLES, p)["cc"]
  elif on.only_keys(["press"]) and is_toggle(on{"press"}, g, p):
    if not plain_on_off(doc, g, p): return nil
    result["mode"] = %"toggle"
    result["cc"] = doc["gear"][g].find_in(TOGGLES, p)["cc"]
  elif on.only_keys(["press", "release"]) and is_turn(on{"press"}, true, g, p):
    var g2, p2 = ""
    if not is_turn(on{"release"}, false, g2, p2) or g2 != g or p2 != p or not plain_on_off(doc, g, p): return nil
    result["mode"] = %"momentary"
    result["cc"] = doc["gear"][g].find_in(TOGGLES, p)["cc"]
  else: return nil
  if result["mode"].get_str != "continuous" and lo >= 0 and (lo, hi) != (0, 127): return nil
  if refs_outside(doc, ct)[part_key(g, p)] > 0: return nil
  result["channel"] = doc["gear"][g]["channel"]
  if result["mode"].get_str != "continuous":       # a pedal switching gear: its memory follows the gear's
    result["feedback_mode"] = %(if doc["gear"][g]{"follows"}.get_bool(false): "midi" else: "disabled")
  pedal_fields(ct, result)

proc encoder_records(doc, ct, base_enc, base_push: JsonNode): tuple[enc, push: JsonNode, use: string] =
  ## The encoder's and its push's records, and its System setting; enc nil = advanced.
  if not ct.only_keys(["kind", "turn", "knob", "range", "relative", "on", "pedal", "states"]): return
  let on = ct{"on"}
  if on != nil and not on.only_keys(["press", "release"]): return
  var push = if base_push != nil: base_push.copy else: new_j_object()
  if ct{"pedal"}{"push"} != nil: push = ct["pedal"]["push"].copy
  var g, p = ""
  let press = on{"press"}.get_elems.len > 0
  if press:
    var momentary = false
    if ct.has_states:
      let (sg, sp, mom) = states_toggle(doc, ct)
      if sg == "" or not ct.plain_states: return
      (g, p, momentary) = (sg, sp, mom)
    elif on.only_keys(["press"]) and is_toggle(on{"press"}, g, p): discard
    elif is_turn(on{"press"}, true, g, p):                 # pressed on, let go off
      var g2, p2 = ""
      if not is_turn(on{"release"}, false, g2, p2) or g2 != g or p2 != p: return
      momentary = true
    else: return
    if not plain_on_off(doc, g, p) or refs_outside(doc, ct)[part_key(g, p)] > 0: return
    push["send_mode"] = %(if momentary: "momentary" else: "toggle")
    push["channel"] = doc["gear"][g]["channel"]
    push["cc"] = doc["gear"][g].find_in(TOGGLES, p)["cc"]
    push["feedback_mode"] = %(if doc["gear"][g]{"follows"}.get_bool(false): "midi" else: "disabled")
  elif on{"release"}.get_elems.len > 0 or ct.has_states: return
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
    let kref = ct{"knob"}
    if kref == nil: return
    let gg = kref{"gear"}.get_str
    let kid = kref{"part"}.get_str
    let cc = knob_cc(doc, gg, kid)
    if cc == nil or refs_outside(doc, ct)[part_key(gg, kid)] > 0: return
    let kn = knob_of(doc, gg, kid)
    result.use = "midi"
    enc["channel"] = doc["gear"][gg]["channel"]
    enc["cc"] = cc
    if ct{"relative"}.get_bool(false):
      enc["mode"] = %"relative"            # its range, start and feedback do nothing
    else:
      enc["mode"] = %"absolute"
      enc["feedback_mode"] = %(if doc["gear"][gg]{"follows"}.get_bool(false): "midi" else: "disabled")
      let lo = ct{"range"}{0}.get_int(kn.knob_lo)
      let hi = ct{"range"}{1}.get_int(kn.knob_hi)
      enc["min"] = %lo
      enc["max"] = %hi
      # where it starts: the knob's start value, else the middle of the range
      enc["init"] = %kn{"start"}.get_int(middle(lo, hi))
  else: discard
  (enc, push, result.use)

proc boot_records(doc: JsonNode): JsonNode =
  ## The document's `start` as system.json's boot_message, when it's only
  ## `trigger`s of actions that send plain messages (no `release`) on gear;
  ## else nil (the program runs it).
  result = new_j_array()
  for st in doc{"start"}.get_elems:
    if st{"op"}.get_str != "trigger" or not st.only_keys(["op", "gear", "part"]): return nil
    let g = doc{"gear"}{st{"gear"}.get_str}
    if g == nil or g.is_memory: return nil
    let a = g.find_in(ACTIONS, st{"part"}.get_str)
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
  if stored.len == 0: return nil
  case stored[0]
  of SOURCE_JSON: parse_json(stored[1 .. ^1])
  of SOURCE_DEFLATE:
    try: parse_json(inflate_text(stored[1 .. ^1]))
    except ValueError as e: fail(e.msg)
  else: fail("unknown advanced source format")

proc stamp*(program: var seq[uint8], stored: string) =
  ## Point a program at a stored source (e.g. after compressing it).
  if program.len < HEADER_WORDS * 2: return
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
    if k == "pages":                    # the config's, when they're only names
      for p in v.get_elems:
        if not p.only_keys(["id", "name"]): return false
      continue
    if k notin ["icapn", "name", "gear", "controls", "editor", "palette", "display", "groups"] and
       not (k == "start" and boot): return false
  var system = %*{"encoder_use": if encoder_use != "": encoder_use else: "midi"}
  if boot_message != "": system["boot_message"] = parse_json(boot_message)
  let back = merge(controls_json, nil, system).doc
  let mine = if doc{"gear"} != nil: doc["gear"] else: new_j_object()
  let groups = if doc{"groups"}.get_fields.len > 0: doc["groups"] else: nil   # (the records' own: Group n)
  let back_groups = back{"groups"}
  back["gear"] == mine and $back["gear"] == $mine and back_groups == groups and
    (groups == nil or $back_groups == $groups)

proc disabled_record(kind: string, base: JsonNode): JsonNode =
  ## A switch or jack the document gives nothing to do: it sends nothing. What
  ## it would send, and a jack's calibration, stay as the pedal has them.
  result = from_base(base)
  if kind == "switch": result["send_mode"] = %"disabled"
  else: result["mode"] = %"disabled"

proc split*(doc: JsonNode, base_controls: JsonNode, all_program = false): Split =
  ## Turn a document into what the pedal stores. `base_controls` is the
  ## pedal's current controls.json, for what the document doesn't say (a
  ## jack's calibration, what a disabled switch would send). The document is
  ## the whole pedal: a switch or jack it doesn't mention, or mentions with
  ## nothing to do, sends nothing (as the editor shows it). `all_program`:
  ## no records, every control the program's (the test of the two running
  ## the same: tests/test_both_ways.nim). Raises DocumentError, LowerError or
  ## CompileError.
  if doc == nil or doc.kind != JObject: fail("the document isn't an object")
  if doc{"icapn"}.get_int(0) != 1: fail("not a v1 document (\"icapn\": 1)")
  let old = old_keys(doc)
  if old != "": raise new_exception(LowerError, OLD_FORMAT & " (" & old & ")")
  check_document(doc)               # (a document of standard switches is never lowered)
  var ctl = if base_controls != nil: base_controls.copy else: new_j_object()
  for key in ["switches", "expression"]:
    if ctl{key} == nil: ctl[key] = new_j_array()
    for i in 0 ..< ctl[key].len:
      if ctl[key][i]{"advanced"}.get_bool(false):
        var rec = new_j_object()
        for k in PLACEHOLDER_KEYS:
          if ctl[key][i].has_key(k): rec[k] = ctl[key][i][k]
        ctl[key].elems[i] = rec
  if ctl{"encoder"}{"advanced"}.get_bool(false):
    ctl["encoder"] = new_j_object()
  # The rig's pages (with two or more): the config's, each switch on one of
  # its own having a record there (UNIFIED-CONFIG.md, "Pages").
  let ids = page_ids(doc)
  if doc{"pages"}.get_elems.len > MAX_PAGES: fail("the pedal has at most " & $MAX_PAGES & " pages")
  let base_pages = ctl{"pages"}.get_elems
  ctl.drop "pages"
  proc base_on(base_pages: seq[JsonNode], id: string, i: int): JsonNode =
    ## The pedal's record for switch i on the page `id` (nil: none).
    for bp in base_pages:
      if bp{"id"}.get_str == id: return bp{"switches"}{i}
  if ids.len >= 2:
    var pages = new_j_array()
    for p in doc["pages"]:
      pages.add %*{"id": p["id"], "name": p{"name"}.get_str(p["id"].get_str)}
    ctl["pages"] = pages

  # Groups one at a time whose switches the pedal runs: the records' `group`
  # (the rest read the document without them, `view`); any other, the program's.
  let (view, grouped) = if all_program: (doc, init_table[string, int]()) else: record_groups(doc)
  # each slot is one control, or one per page
  var slots: OrderedTable[string, seq[JsonNode]]
  for ct in doc{"controls"}.get_elems:
    let kind = ct{"kind"}.get_str
    if kind notin ["switch", "expression", "encoder", "pad", "dial", "fader"]: fail("unknown control kind '" & kind & "'")
    if ct.is_controller_control:   # a controller's pad, dial or encoder: always the program's (CONTROLLERS.md)
      let key = describe(ct) & (if ct{"page"} != nil: "@" & ct["page"].get_str else: "")   # (one a page: its own on each)
      if key in slots: fail(describe(ct) & ": twice" & (if ct{"page"} != nil: " on page '" & ct["page"].get_str & "'" else: "") &
                            " (one control a pad)")
      slots[key] = @[ct]
      continue
    if kind != "encoder" and ct{"index"}.get_int(0) < 1: fail(describe(ct) & ": index starts at 1")
    let most = if kind == "switch": 16 elif kind == "expression": 2 else: 1
    if kind != "encoder" and ct["index"].get_int > most:
      fail(describe(ct) & ": there are " & $most & " at most" & (if kind == "switch": " (the STD10 has 10)" else: ""))
    let key = if kind == "encoder": "encoder" else: kind & ":" & $ct["index"].get_int
    for other in slots.get_or_default(key):
      if other{"page"}.get_str == ct{"page"}.get_str:
        fail(describe(ct) & ": twice" & (if ct{"page"} != nil: " on page '" & ct["page"].get_str & "'" else: "") &
             " (one control a slot, a page)")
    slots.mget_or_put(key, @[]).add ct

  # A footswitch a mirror copies (one of its pages, or on a page of the mirror's own:
  # CONTROLLERS.md, "Mirroring") is the program's, so what the mirror does is its.
  var copied: seq[int]
  for ct in doc{"controls"}.get_elems:
    let t = ct.same_as
    if t != nil and t{"kind"}.get_str == "switch" and (t{"page"} != nil or ct{"page"} != nil):
      copied.add t{"index"}.get_int(0)
  var adv = new_j_array()
  for key, cts in slots:
    let ct = cts[0]
    let kind = ct["kind"].get_str
    var std: JsonNode = nil
    if ct.is_controller_control:
      if describe(ct) notin result.advanced: result.advanced.add describe(ct)
      adv.add ct
      continue
    case kind
    of "switch", "expression":
      let list = if kind == "switch": "switches" else: "expression"
      let index = ct["index"].get_int
      while ctl[list].len < index: ctl[list].add new_j_object()
      let base = ctl[list][index - 1]
      if (kind == "switch" and index in copied) or all_program: discard   # (the program's: above)
      elif kind == "switch" and ids.len >= 2 and ct{"page"} != nil:
        # A switch with a control on each page that has it: standard if each
        # one is (a page without one: it does nothing there).
        var recs: seq[JsonNode]
        for k, id in ids:
          var on_page: JsonNode = nil
          for c in cts:
            if c{"page"}.get_str == id: on_page = c
          let b = if k == 0: base else: base_on(base_pages, id, index - 1)
          let rec = if on_page == nil: disabled_record("switch", b) else: switch_record(view, on_page, b, grouped)
          if rec == nil:
            recs.set_len(0)
            break
          rec["paged"] = %true
          recs.add rec
        var all_paged = true
        for c in cts:
          if c{"page"}.get_str notin ids: all_paged = false
        if recs.len == ids.len and all_paged:
          std = recs[0]
          for k in 1 ..< ids.len:
            let ps = ctl["pages"][k]
            if ps{"switches"} == nil: ps["switches"] = new_j_array()
            while ps["switches"].len < index: ps["switches"].add new_j_object()
            ps["switches"].elems[index - 1] = recs[k]
      elif cts.len == 1 and kind == "switch":
        let (rec, rest) = record_and_rest(view, ct, base, grouped)
        std = rec
        if rest != nil:                 # a record and more steps: they're the program's
          result.more.add describe(ct)
          adv.add rest
      elif cts.len == 1:
        std = expression_record(view, ct, base)
      if std != nil: ctl[list].elems[index - 1] = std
      else:
        ctl[list].elems[index - 1] = placeholder(ct)
        for k in CALIBRATION:
          if base{k} != nil: ctl[list][index - 1][k] = base[k]
        result.advanced.add describe(ct)
        for c in cts: adv.add c
      if std == nil and kind == "expression" and cts.len == 1 and
         (ct{"on"} == nil or ct["on"].len == 0) and ct.only_keys(["kind", "index", "pedal"]):
        # nothing to do: it sends nothing
        result.advanced.set_len(result.advanced.len - 1)
        adv.elems.set_len(adv.len - 1)
        var rec = disabled_record(kind, base)
        pedal_fields(ct, rec)
        rec["mode"] = %"disabled"
        ctl[list].elems[index - 1] = rec
    else:
      let (enc, push, use) = if cts.len == 1 and not all_program: encoder_records(doc, ct, ctl{"encoder"}, ctl{"push"})
                             else: (JsonNode(nil), JsonNode(nil), "")
      if enc != nil:
        ctl["encoder"] = enc
        ctl["push"] = push
        result.encoder_use = use
      else:
        ctl["encoder"] = placeholder(ct)
        result.advanced.add "encoder"
        for c in cts: adv.add c
        # The pedal gives the program its turns only with this use (io_core): a knob's
        # turns are MIDI's; pages step the program's pages.
        let turn = ct{"turn"}.get_str("")
        result.encoder_use = if turn == "page": "page"
                             elif turn == "midi" or ct{"knob"} != nil or ct.same_as != nil: "midi"   # (mirroring: its turns)
                             else: "log"
  # What the document doesn't mention sends nothing: switches and jacks, and the
  # encoder (its push, and its turns scroll the log).
  for (kind, list) in [("switch", "switches"), ("expression", "expression")]:
    for i in 0 ..< ctl[list].len:
      if kind & ":" & $(i + 1) notin slots:
        ctl[list].elems[i] = disabled_record(kind, ctl[list][i])
  if "encoder" notin slots:
    if ctl{"push"} == nil: ctl["push"] = new_j_object()
    ctl["push"]["send_mode"] = %"disabled"
    result.encoder_use = "log"
  ctl.drop "learn"                    # (the pedal's old rig's: see below)
  result.controls = $ctl
  # Start steps that only send messages are the pedal's boot message (which
  # it can edit); any others are the program's, and the boot message goes.
  let records = boot_records(doc)
  let boot = records != nil
  if boot and records.len > 0: result.boot_message = $records

  # Nothing advanced, no gear and no steps of the rig's own (start, on_midi, timers,
  # touched, a page's): the records say it all.
  var rig_steps = false
  for k in ["start", "on_midi", "timers", "touched"]:
    if doc{k}.get_elems.len > 0: rig_steps = true
  for p in doc{"pages"}.get_elems:
    if p{"do"}.get_elems.len > 0: rig_steps = true
  if adv.len == 0 and (doc{"gear"} == nil or doc["gear"].len == 0) and not rig_steps: return
  if adv.len == 0 and records_say_it_all(doc, result.controls, result.encoder_use,
                                         result.boot_message, boot): return
  # What MIDI learn offers: the rig's gear, as the editor names it. (A rig
  # its records say all of has none: the pedal offers its records' own.)
  let learn = learn_table(doc)
  if learn.len > 0:
    ctl["learn"] = %learn_text(learn)
    result.controls = $ctl
  var src = new_j_object()
  for k, v in doc.pairs:      # (the editor's own part goes to the config: `system_for`)
    if k notin ["controls", "editor"] and not (k == "start" and boot): src[k] = v
  src["controls"] = adv
  # Kept deflated (the pedal only keeps it and hands it back: a whole document in the config's
  # 16 KB); plain when made at compile time (the demo pedal's build: no pointers there).
  when nimvm: result.source = SOURCE_JSON & $src
  else: result.source = SOURCE_DEFLATE & deflate_text($src)
  var low = src                     # (the groups the records run aren't the program's)
  if view{"groups"} != nil and view["groups"].len != src{"groups"}.get_fields.len:
    low = src.copy
    low["groups"] = view["groups"]
  result.program = compile(lower(low, doc{"controls"}), fnv1a(result.source)).bytes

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
  # The home screen: what the document says, else the defaults (never what the pedal had).
  let d = doc{"display"}
  result["switches"] = %d{"switches"}.get_bool(true)
  result["unlit_level"] = %d{"unlit"}.get_int(DEFAULT_UNLIT_LEVEL).clamp(0, 100)
  let st = d{"status"}.get_str("")
  result["status"] = %(if st in ["always", "changes", "off"]: st else: DEFAULT_STATUS)
  let lm = d{"log_midi"}.get_str("")
  result["log_midi"] = %(if lm in ["both", "in", "out", "none"]: lm else: "both")
  result.drop "boot_message"
  if sp.boot_message != "": result["boot_message"] = parse_json(sp.boot_message)

proc record_channel(rec: JsonNode): int =
  ## A record's channel, as the pedal reads it (anything but 1..16 is 1).
  let c = rec{"channel"}
  if c != nil and c.kind == JInt and c.get_int in 1 .. 16: c.get_int else: 1

proc same_on_off(t, b: JsonNode): bool =
  ## A toggle that sends what a record's on/off (`b`) would.
  t{"cc"} == b{"cc"} and t{"on"}.get_int(127) == b{"on"}.get_int(127) and
    t{"off"}.get_int(0) == b{"off"}.get_int(0) and
    t{"do_on"}.get_elems == b{"do_on"}.get_elems and t{"do_off"}.get_elems == b{"do_off"}.get_elems

proc record_on_off(rec: JsonNode, ch: int): JsonNode =
  ## A record's on/off as a toggle's: its CC (with on and off values) when it
  ## sends one, and its own messages as Send MIDI steps in its When it turns
  ## on / off, a step per run of messages on one channel (the gear's says none).
  result = new_j_object()
  if rec{"cc_enabled"}.get_bool(true) and rec{"cc"} != nil:
    result["cc"] = rec["cc"]
    if rec{"on_value"}.get_int(127) != 127: result["on"] = rec["on_value"]
    if rec{"off_value"}.get_int(0) != 0: result["off"] = rec["off_value"]
  for (rk, k) in [("on_messages", "do_on"), ("off_messages", "do_off")]:
    var steps = new_j_array()
    var at = -1
    for m in rec{rk}.get_elems:
      let c = record_channel(m)
      if steps.len == 0 or at != c:
        var x = %*{"op": "send", "midi": []}
        if c != ch: x["channel"] = %c
        steps.add x
        at = c
      steps[^1]["midi"].add doc_message(m, c)
    if steps.len > 0: result[k] = steps

proc gear_for_switch(doc: JsonNode, ch: int, on_off: JsonNode, follows: bool,
                     name: string, used: var HashSet[string]): tuple[gear, part: string] =
  ## The toggle turned on and off this way, on any gear sending on this
  ## channel (and so on), that no other switch has (`used`: two switches on
  ## one toggle would be the program's); else new gear with it as its toggle
  ## `on`, named after the switch's label (`name`), or its CC ("CC n"), or "Switch".
  for id, g in doc["gear"].pairs:
    if g.is_memory or g{"channel"}.get_int != ch or g{"follows"}.get_bool(false) != follows: continue
    for t in g.parts(TOGGLES):
      if same_on_off(t, on_off) and not t{"start"}.get_bool(false) and
         part_key(id, t.part_id) notin used:
        used.incl part_key(id, t.part_id)
        return (id, t.part_id)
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
  if base in RESERVED_GEAR_IDS: base = base & "_gear"
  var id = base
  var n = 2
  while id in taken:
    id = base & "_" & $n
    inc n
  var t = %*{"id": DEFAULT_TOGGLE}
  for k, v in on_off.pairs: t[k] = v
  doc["gear"][id] = %*{"name": words, "channel": ch, TOGGLES: [t]}
  if follows: doc["gear"][id]["follows"] = %true
  used.incl part_key(id, DEFAULT_TOGGLE)
  (id, DEFAULT_TOGGLE)

proc parts_in_use(doc: JsonNode): tuple[parts: HashSet[(string, string)], whole: HashSet[string]] =
  ## What the document names, outside its gear: parts by {"gear", "part"}, and
  ## gear named any other way (taken as wholly in use).
  proc walk(n: JsonNode, r: var tuple[parts: HashSet[(string, string)], whole: HashSet[string]]) =
    case n.kind
    of JObject:
      let g = n{"gear"}
      if g != nil and g.kind == JString and n{"part"} != nil and n["part"].kind == JString:
        r.parts.incl (g.get_str, n["part"].get_str)
      for k, v in n.pairs:
        if k == "gear" and v.kind == JString and n{"part"} != nil: continue
        if v.kind == JString: r.whole.incl v.get_str
        else: walk(v, r)
    of JArray:
      for v in n.elems: walk(v, r)
    of JString: r.whole.incl n.get_str
    else: discard
  for k, v in doc.pairs:
    if k != "gear": walk(v, result)

proc reuse_edited_gear(doc: JsonNode, made: seq[string]) =
  ## A standard switch given another CC (or values, or messages) on the pedal
  ## matched no toggle, so `gear_for_switch` made gear for it (`made`). When the
  ## rig's own gear has exactly one toggle on that channel nothing uses now, that
  ## was the switch's: it takes what the switch sends, and the made gear goes.
  if made.len == 0: return
  for fid in made:
    let f = doc["gear"]{fid}
    if f == nil or f.parts(TOGGLES).len != 1: continue
    let (used, whole) = parts_in_use(doc)
    var users = 0
    for (g, _) in used:
      if g == fid: inc users
    if users == 0 or fid in whole: continue
    var found: seq[(string, JsonNode)]
    for gid, g in doc["gear"].pairs:
      if gid in made or g.is_memory or gid in whole: continue
      if g{"channel"}.get_int != f["channel"].get_int or
         g{"follows"}.get_bool(false) != f{"follows"}.get_bool(false): continue
      for t in g.parts(TOGGLES):
        if (gid, t.part_id) notin used: found.add (gid, t)
    if found.len != 1: continue
    let (gid, t) = found[0]
    let nt = f.parts(TOGGLES)[0]
    for k in ["cc", "on", "off", "do_on", "do_off"]:
      if t{k} != nil: t.delete k
      if nt{k} != nil: t[k] = nt[k]
    proc repoint(n: JsonNode, fid, gid, part: string) =
      case n.kind
      of JObject:
        if n{"gear"}.get_str == fid and n{"part"} != nil:
          n["gear"] = %gid
          n["part"] = %part
        for _, v in n.pairs: repoint(v, fid, gid, part)
      of JArray:
        for v in n.elems: repoint(v, fid, gid, part)
      else: discard
    for k, v in doc.pairs:
      if k != "gear": repoint(v, fid, gid, t.part_id)
    doc["gear"].delete fid

proc plain_gear(doc: JsonNode, ch, cc: int, follows: bool, used: var HashSet[string]): tuple[gear, part: string] =
  ## A toggle for an expression pedal or the push: a CC sending 127 / 0.
  gear_for_switch(doc, ch, %*{"cc": cc}, follows, "", used)

proc knob_for(doc: JsonNode, ch, cc: int, follows = -1): tuple[gear, knob: string] =
  ## The knob on this channel and CC, made on the channel's own gear if there's
  ## none. `follows` 0 / 1: on gear that doesn't / does follow (-1: either).
  proc fits(g: JsonNode): bool =
    not g.is_memory and (follows < 0 or g{"follows"}.get_bool(false) == (follows == 1))
  for id, g in doc["gear"].pairs:
    if g{"channel"}.get_int == ch and g.fits:
      for k in g.parts(KNOBS):
        if k{"cc"}.get_int(-1) == cc and k{"channel"} == nil: return (id, k.part_id)
  var gid = "midi" & $ch
  if doc["gear"]{gid} != nil and not doc["gear"][gid].fits: gid = gid & "_in"
  if doc["gear"]{gid} == nil:
    doc["gear"][gid] = %*{"name": "MIDI ch " & $ch, "channel": ch}
    if follows == 1: doc["gear"][gid]["follows"] = %true
  let g = doc["gear"][gid]
  if g{KNOBS} == nil: g[KNOBS] = new_j_array()
  let kid = g.unique_part_id("cc" & $cc)
  g[KNOBS].add %*{"id": kid, "name": "CC " & $cc, "cc": cc}
  (gid, kid)

proc pad_for(doc: JsonNode, ch, note: int): tuple[gear, part: string] =
  ## The pad sending this note on this channel; else new Akai pads gear on
  ## the channel (A1..B8 on notes 36..51), and its pad.
  for id, g in doc["gear"].pairs:
    if g.is_memory or g.pad_channel != ch: continue
    for p in g.parts(PADS):
      if p.pad_note == note: return (id, p.part_id)
  var id = "pads"
  var n = 2
  while doc["gear"]{id} != nil or id in RESERVED_GEAR_IDS:
    id = "pads_" & $n
    inc n
  let name = if ch == AKAI_PADS_CHANNEL: AKAI_PADS_NAME else: AKAI_PADS_NAME & " (ch " & $ch & ")"
  var g = %*{"name": name, "channel": ch}
  akai_pads(g)
  doc["gear"][id] = g
  for p in g.parts(PADS):
    if p.pad_note == note: return (id, p.part_id)

proc action_for(doc: JsonNode, m: JsonNode): tuple[gear, action: string] =
  ## Gear's action sending just this message (a boot message's), made on the
  ## channel's own gear (`midi<n>`) if there's none.
  let ch = m{"channel"}.get_int(1).clamp(1, 16)
  let msg = doc_message(m, ch)
  for id, g in doc["gear"].pairs:
    if not g.is_memory and g{"channel"}.get_int == ch:
      for a in g.parts(ACTIONS):
        if a{"send"} == %[msg] and a{"release"}.get_elems.len == 0: return (id, a.part_id)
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
  let id = g.unique_part_id(base)
  if g{ACTIONS} == nil: g[ACTIONS] = new_j_array()
  g[ACTIONS].add %*{"id": id, "name": name, "send": [msg]}
  (gid, id)

proc merge*(controls_json: string, source: JsonNode,
            system: JsonNode = nil, palette: JsonNode = nil): tuple[doc: JsonNode, dropped: seq[string]] =
  ## A pedal's stored config as one document. Advanced controls come from the
  ## source, with the names the pedal holds now; one the pedal has made
  ## standard since is left out and listed in `dropped`. Standard records
  ## become controls naming gear. `system` is the pedal's system.json.
  let ctl = parse_json(controls_json)
  var source = source
  if source != nil:                       # one stored before forms that are gone: as they are now
    source = source.copy
    upgrade(source)
  if source != nil and old_keys(source) != "":
    raise new_exception(ValueError, "the pedal's rig was " & OLD_FORMAT & " (" & old_keys(source) & ")")
  var doc = %*{"icapn": 1, "name": system{"name"}.get_str("My rig"), "gear": {}}
  if source != nil:
    for k, v in source.pairs:
      if k != "controls": doc[k] = v.copy
  if doc{"gear"} == nil: doc["gear"] = new_j_object()
  var source_gear: HashSet[string]       # (the rig's own gear: what a pedal edit may have changed)
  for gid, _ in doc["gear"].pairs: source_gear.incl gid
  var made: seq[string]
  doc.drop "editor"                       # which rig it is: the pedal's own record of it
  if system{"rig_id"}.get_str("") != "": doc["editor"] = %*{"id": system["rig_id"]}
  # the pedal's palette is the rig's (the default needs no writing down)
  if palette != nil and palette{"colors"} != nil:
    if palette["colors"] == default_palette_colors(): doc.drop "palette"
    else: doc["palette"] = palette["colors"]
  var controls = new_j_array()
  var used: HashSet[string]       # toggles a switch has (each its own)
  var joins: seq[(int, JsonNode)] # records in a group: its number, the control made of them
  # The pages: the config's (its order, names, and what's gone), with what
  # else the source says of each (what going to it does). Down to one page
  # (deleted on the pedal), none: that page's controls are the switches'.
  let cfg_pages = ctl{"pages"}.get_elems
  var ids: seq[string]
  var only_page = ""
  if cfg_pages.len >= 2:
    var pages = new_j_array()
    for cp in cfg_pages:
      var pg = %*{"id": cp{"id"}.get_str, "name": cp{"name"}.get_str(cp{"id"}.get_str)}
      for sp in source{"pages"}.get_elems:
        if sp{"id"}.get_str == pg["id"].get_str:
          for k, v in sp.pairs:
            if k notin ["id", "name"]: pg[k] = v.copy
      pages.add pg
      ids.add pg["id"].get_str
    doc["pages"] = pages
  elif cfg_pages.len == 1:
    only_page = cfg_pages[0]{"id"}.get_str
    doc.drop "pages"
  proc advanced_for(kind: string, index: int): seq[JsonNode] =
    for ct in source{"controls"}.get_elems:
      if ct{"kind"}.get_str == kind and (kind == "encoder" or ct{"index"}.get_int(0) == index):
        let pg = ct{"page"}.get_str("")
        if pg == "" or ids.len == 0 and only_page == "": result.add ct
        elif pg in ids: result.add ct
        elif pg == only_page:              # the one page left: the same on every page
          var c = ct.copy
          c.drop "page"
          result.add c
  proc keep_pedal(rec, c: JsonNode, known: open_array[string]) =
    var p = new_j_object()
    for k, v in rec.pairs:
      if k notin known and k != "output": p[k] = v   # (where a record sent, before FIRMWARE-CHANGES 42)
    if p.len > 0: c["pedal"] = p
  proc page_light(rec: JsonNode, on_it: JsonNode, always_when = false): JsonNode =
    ## A page switch's light (nil: dark): its color (Go to page: lit on its
    ## page, `on_it`, unlit elsewhere). (`always_when`: lit by `on_it` however
    ## it looks unlit, as a toggle's.)
    let color = rec{"color"}.get_int(0)
    if color <= 0: return nil
    let lit = rec{"lit_level"}.get_int(FULL_LEVEL)
    let uc = rec{"unlit_color"}.get_int(0)
    let ul = rec{"unlit_level"}.get_int(-1)
    if on_it == nil or (ul == lit and uc in [0, color] and not always_when):     # always the one color
      return (if lit == FULL_LEVEL: %color else: %*{"color": color, "level": lit})
    result = %*{"when": on_it, "color": color}
    if lit != FULL_LEVEL: result["level"] = %lit
    if ul == 0: result["unlit"] = %"off"
    elif ul >= 0 or (uc > 0 and uc != color):
      var u = new_j_object()
      if uc > 0 and uc != color: u["color"] = %uc
      if ul >= 0: u["level"] = %ul
      result["unlit"] = u
  for i, rec0 in ctl{"switches"}.get_elems:
    let index = i + 1
    if rec0{"advanced"}.get_bool(false):
      let ads = advanced_for("switch", index)
      for k, a in ads:
        var c = a.copy
        # Relabeled on the pedal: its record holds the label (of the first page's, a slot
        # with pages: the others keep theirs).
        if rec0{"label"}.get_str != "" and c.plain_label and
           (ads.len == 1 or (k == 0 and c{"label"}.get_str != rec0["label"].get_str)):
          c["label"] = rec0["label"]
        controls.add c
      continue
    let paged = ids.len >= 2 and rec0{"paged"}.get_bool(false)
    for k in 0 ..< (if paged: ids.len else: 1):
      let rec = if k == 0: rec0 else: cfg_pages[k]{"switches"}{i}
      if rec == nil: continue
      var c = %*{"kind": "switch", "index": index}
      if paged: c["page"] = %ids[k]
      if rec{"label"}.get_str != "": c["label"] = rec["label"]
      let mode = rec{"send_mode"}.get_str("toggle")
      const KNOWN = ["name", "label", "send_mode", "channel", "cc", "cc_enabled", "on_value", "off_value",
                     "on_messages", "off_messages", "feedback_mode", "color", "lit_level", "unlit_color",
                     "unlit_level", "paged", "page", "group", "more"]
      if paged and mode == "disabled":
        continue                        # nothing on this page: no control there
      if mode in ["next_page", "prev_page", "go_page"] and ids.len >= 2:
        let to = rec{"page"}.get_int(0)
        if mode == "go_page" and to notin 0 ..< ids.len: continue
        let step = case mode
          of "next_page": %*{"op": "next", "gear": PEDAL_ID, "part": PEDAL_PAGE}
          of "prev_page": %*{"op": "prev", "gear": PEDAL_ID, "part": PEDAL_PAGE}
          else: %*{"op": "pick", "gear": PEDAL_ID, "part": PEDAL_PAGE, "option": ids[to]}
        c["on"] = %*{"press": [step]}
        let light = page_light(rec, if mode == "go_page": %*{"eq": [{"option": PEDAL_ID, "part": PEDAL_PAGE}, ids[to]]}
                                    else: nil)
        if light != nil: c["light"] = light
        keep_pedal(rec, c, KNOWN)
      elif mode == "tuner":
        # the tuner (TUNER.md): opened and closed, lit while it's up
        c["on"] = %*{"press": [{"op": "toggle", "gear": PEDAL_ID, "part": PEDAL_TUNER}]}
        let light = page_light(rec, %*{"on": PEDAL_ID, "part": PEDAL_TUNER})
        if light != nil: c["light"] = light
        keep_pedal(rec, c, KNOWN)
      elif mode in ["toggle", "momentary"]:
        let ch = record_channel(rec)
        let fb = rec{"feedback_mode"}.get_str("midi")
        let (g, p) = gear_for_switch(doc, ch, record_on_off(rec, ch), fb == "midi", rec{"label"}.get_str(""), used)
        if g notin source_gear and g notin made: made.add g
        var plain = false               # with more steps: the toggle turned, as the steps were written
        if rec{"more"}.get_bool(false) and not paged:
          plain = true
          for x in advanced_for("switch", index):
            for a in x{"on"}{"press"}.get_elems:
              if a{"op"}.get_str == "record" and a{"form"}.get_str == "states": plain = false
        if plain:
          c["on"] = if mode == "momentary":
                      %*{"press": [{"op": "turn", "gear": g, "part": p, "on": true}],
                         "release": [{"op": "turn", "gear": g, "part": p, "on": false}]}
                    else: %*{"press": [{"op": "toggle", "gear": g, "part": p}]}
          let light = if fb != "disabled": page_light(rec, %*{"on": g, "part": p}, always_when = true) else: nil
          if light != nil: c["light"] = light
        else: c.on_off_states(g, p, mode == "momentary", if fb != "disabled": rec else: nil)
        if rec{"group"}.get_int(0) in 1 .. MAX_SWITCH_GROUPS: joins.add (rec["group"].get_int, c)
        keep_pedal(rec, c, KNOWN)
      elif mode == "pad":
        # a pad (PADS.md): pressing it, its light the host's color for it
        let pa = rec{"pad"}
        let n = (if pa{"bank"}.get_str("A") == "B": 8 else: 0) + pa{"index"}.get_int(1).clamp(1, 8) - 1
        let (g, p) = pad_for(doc, record_channel(rec), AKAI_FIRST_NOTE + n)
        c["on"] = %*{"press": [{"op": "press", "gear": g, "part": p}]}
        c["light"] = %*{"pad": g, "part": p}
        keep_pedal(rec, c, ["name", "label", "send_mode", "channel", "pad", "paged"])
      elif mode == "disabled":
        keep_pedal(rec, c, KNOWN)        # what it would send stays on the pedal
      else:
        keep_pedal(rec, c, ["name", "label", "paged", "page", "more"])
      if c{"pedal"} != nil: c["pedal"].drop "more"
      if rec{"more"}.get_bool(false) and not paged:
        # A record and more steps (UNIFIED-CONFIG.md): the source's switch, what
        # the record says now where `record` stands in its steps.
        let rests = advanced_for("switch", index)
        if rests.len > 0:
          var x = rests[0].copy
          for key in ["label", "light", "pedal", "states"]:
            if c{key} != nil: x[key] = c[key]
            else: x.drop key
          if x{"on"} == nil: x["on"] = new_j_object()
          for edge in ["press", "release"]:
            var xs = new_j_array()
            for a in x["on"]{edge}.get_elems:
              if a{"op"}.get_str == "record":
                if a{"edge"}.get_str == edge:
                  for b in c{"on"}{edge}.get_elems: xs.add b
              else: xs.add a
            if xs.len > 0: x["on"][edge] = xs
            else: x["on"].drop edge
          if x["on"].len == 0: x.drop "on"
          c = x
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
        let (g, k) = knob_for(doc, record_channel(rec), rec["cc"].get_int, -1)
        c["turn"] = %"midi"
        c["knob"] = %*{"gear": g, "part": k}
        c["relative"] = %true
      elif rec{"cc"} != nil:
        let (g, k) = knob_for(doc, record_channel(rec), rec["cc"].get_int,
                              ord(rec{"feedback_mode"}.get_str == "midi"))
        c["turn"] = %"midi"
        c["knob"] = %*{"gear": g, "part": k}
        let lo = rec{"min"}.get_int(0)
        let hi = rec{"max"}.get_int(127)
        let kn = doc["gear"][g].find_in(KNOBS, k)
        if (lo, hi) != (kn.knob_lo, kn.knob_hi): c["range"] = %*[lo, hi]
        # where it starts is the knob's start value (the middle needs no writing down)
        let init = rec{"init"}.get_int(middle(lo, hi))
        if init != middle(lo, hi): kn["start"] = %init
    keep_pedal(rec, c, ["name", "mode", "channel", "cc", "min", "max", "init", "feedback_mode"])
    let push = ctl{"push"}
    let pm = push{"send_mode"}.get_str("momentary")
    if push != nil and push{"cc"} != nil and pm != "disabled":   # a disabled one's CC stays on the pedal
      let (g, p) = plain_gear(doc, record_channel(push), push["cc"].get_int,
                              push{"feedback_mode"}.get_str == "midi", used)
      c.on_off_states(g, p, pm == "momentary", nil)
    controls.add c
  for j, rec in ctl{"expression"}.get_elems:
    let index = j + 1
    if rec{"advanced"}.get_bool(false):
      for a in advanced_for("expression", index): controls.add a.copy
      continue
    var c = %*{"kind": "expression", "index": index}
    let ch = record_channel(rec)
    if rec{"cc"} != nil and rec{"mode"}.get_str != "disabled":   # a disabled one's CC stays on the pedal
      case rec{"mode"}.get_str("continuous")
      of "continuous":
        let (g, k) = knob_for(doc, ch, rec["cc"].get_int, -1)
        c["on"] = %*{"change": [{"op": "knob", "gear": g, "part": k, "value": {"input": "position"}}]}
        let lo = rec{"min"}.get_int(0)
        let hi = rec{"max"}.get_int(127)
        let kn = doc["gear"][g].find_in(KNOBS, k)
        if (lo, hi) != (kn.knob_lo, kn.knob_hi): c["range"] = %*[lo, hi]   # the knob's own needs no writing down
      else:
        let (g, p) = plain_gear(doc, ch, rec["cc"].get_int, rec{"feedback_mode"}.get_str == "midi", used)
        c.on_off_states(g, p, rec{"mode"}.get_str == "momentary", nil)
    keep_pedal(rec, c, ["name", "mode", "channel", "cc", "cal_min", "cal_max", "min", "max", "feedback_mode"])
    controls.add c
  for ct in source{"controls"}.get_elems:
    let kind = ct{"kind"}.get_str
    if ct.is_controller_control:     # a controller's: always the program's, no record on the pedal
      controls.add ct.copy
      continue
    let index = ct{"index"}.get_int(1)
    let rec = case kind
      of "switch": ctl{"switches"}{index - 1}
      of "expression": ctl{"expression"}{index - 1}
      else: ctl{"encoder"}
    if (rec == nil or not (rec{"advanced"}.get_bool(false) or (kind == "switch" and rec{"more"}.get_bool(false)))) and
       describe(ct) notin result.dropped:
      result.dropped.add describe(ct)
    let pg = ct{"page"}.get_str("")
    if pg != "" and (ids.len > 0 or only_page != "") and pg notin ids and pg != only_page:
      result.dropped.add describe(ct) & " on page " & pg     # its page was deleted on the pedal
  # the boot message is the first of the start steps: an action sending it
  var boot = new_j_array()
  for m in system{"boot_message"}.get_elems:
    let (g, a) = action_for(doc, m)
    boot.add %*{"op": "trigger", "gear": g, "part": a}
  if boot.len > 0:
    for st in doc{"start"}.get_elems: boot.add st
    doc["start"] = boot
  if system != nil:
    doc["display"] = %*{"switches": system{"switches"}.get_bool(true),
                        "status": system{"status"}.get_str(DEFAULT_STATUS),
                        "log_midi": system{"log_midi"}.get_str("both")}
    let ul = system{"unlit_level"}.get_int(DEFAULT_UNLIT_LEVEL)
    if ul != DEFAULT_UNLIT_LEVEL: doc["display"]["unlit"] = %ul
  doc["controls"] = controls
  # Groups one at a time (UNIFIED-CONFIG.md, "Exclusive groups"): the toggles the
  # records turn are theirs to say. Out of every group first (what an advanced
  # switch turns stays); then each into its group by number, made ("Group n")
  # if the rig has none; a group emptied by that goes.
  var emptied: seq[string]
  for id, gr in doc{"groups"}.get_fields:
    if gr.pedal_group == 0 and gr{"exclusive"} != %true: continue
    var had = false
    for gid, s in gr{"sets"}.get_fields:
      var gone: seq[string]
      for pid, _ in s.get_fields:
        if part_key(gid, pid) in used: gone.add pid
      for pid in gone: (s.delete pid; had = true)
    var empty: seq[string]
    for gid, s in gr{"sets"}.get_fields:
      if s.len == 0: empty.add gid
    for gid in empty: gr["sets"].delete gid
    if had and gr{"sets"}.get_fields.len == 0: emptied.add id
  reuse_edited_gear(doc, made)
  for (n, c) in joins:
    let (g, p) = toggled_by(doc, c)
    if g == "": continue
    var gid = ""
    for id, gr in doc{"groups"}.get_fields:
      if gr.pedal_group == n: gid = id
    if gid == "":
      if doc{"groups"} == nil: doc["groups"] = new_j_object()
      gid = "group_" & $n
      var k = 2
      while gid in doc["groups"] or gid in doc["gear"]: (gid = "group_" & $n & "_" & $k; inc k)
      doc["groups"][gid] = %*{"name": "Group " & $n, "exclusive": n, "sets": {}}
    let s = doc["groups"][gid]["sets"]
    if s{g} == nil: s[g] = new_j_object()
    s[g][p] = %false
    emptied.keep_it_if(it != gid)
  for id in emptied: doc["groups"].delete id
  if doc{"groups"} != nil and doc["groups"].len == 0: doc.drop "groups"
  result.doc = doc

# --- the config blob ------------------------------------------------------------------

proc blob_parts*(blob: string): seq[string] =
  ## A config blob (binary, `config_io`) as its JSON sections: system,
  ## controls, palette, and the advanced source if it has one.
  var c = default_config()
  if not load_config_blob(blob, c): fail("the pedal's config was " & OLD_FORMAT & ", or is broken")
  result = @[system_to_json(c.system), controls_to_json(c), palette_to_json(c.palette)]
  if c.advanced_src.len > 0: result.add c.advanced_src

proc build_blob*(system, controls, palette, source: string): string =
  ## A config blob, as the pedal stores it, from its JSON sections (and the
  ## advanced source): read into a config, then in its binary form.
  var c = default_config()
  c.system = load_system(system)
  load_controls(controls, c)
  c.palette = load_palette(palette)
  c.advanced_src = source
  config_blob(c)
