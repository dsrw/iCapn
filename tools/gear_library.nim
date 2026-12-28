## The gear library (Known gear in the editor): OpenMIDI's devices (`db/openmidi/`, a
## vendored snapshot: db/openmidi/NOTICE) converted into gear, with our own records
## (`db/gear/*.json`, db/SCHEMA.md) as sidecars over them: a sidecar's gear wins over the
## conversion, or only changes how a device shows (featured, its name), or adds a device
## OpenMIDI doesn't have. Checked and written into `web/editor/app/gear_library_data.nim`,
## with `db/openmidi-diffs.md`, where a sidecar and OpenMIDI disagree. Run after a change to
## either (tools/openmidi_refresh.sh runs it after refreshing OpenMIDI):
##   nim c -r --hints:off tools/gear_library.nim
## (`tests/test_editor_model.nim` fails when the editor's copy is stale.)

import std/[json, os, strutils, algorithm, sets, sequtils, tables]
import ../web/editor/app/gear_compact

const
  ROOT = current_source_path().parent_dir.parent_dir
  GEAR_DIR* = ROOT / "db" / "gear"
  OPENMIDI_DIR* = ROOT / "db" / "openmidi"
  OUT_FILE* = ROOT / "web" / "editor" / "app" / "gear_library_data.nim"
  DIFFS_FILE* = ROOT / "db" / "openmidi-diffs.md"
  OPENMIDI_REPO* = "https://github.com/Morningstar-Engineering/openmidi"
  KINDS* = ["modeler", "plugin", "pedal", "looper", "amp", "synth", "app", "controller", "other"]
  SOURCE_KINDS* = ["official", "mirror", "community", "forum", "capture", "inferred"]
  CONFIDENCES* = ["high", "medium", "low"]
  PART_LISTS = ["toggles", "lists", "knobs", "actions", "pads", "dials", "faders", "encoders"]
  GEAR_BUDGET* = 3100
    ## The most a converted device's gear costs (its JSON, and OPTION_COST more for each list
    ## option, which the pedal's settings hold more of): in a rig its settings stay under the
    ## 6 KB the tests allow a device (a rig holds 16 KB). Parts past it are left out, saying so.
  OPTION_COST = 16
  MAX_OPTIONS* = 32        ## a converted list's most options
  PRESETS* = 8             ## a converted device's preset list: program changes 0 to 7
  MAX_SETUP = 240          ## a record's `setup`, the gear panel's Setting it up: a line or two
  DEVICE_KINDS = {"effect": "pedal", "guitar_processor": "modeler", "synth": "synth",
                  "midi_controller": "controller", "daw_control_surface": "controller"}.to_table
    ## OpenMIDI's `device_type`s that say one of our kinds (the rest, and none, are "other")

# --- OpenMIDI ------------------------------------------------------------------------------

type
  OpenMidiDevice* = object
    brand*, model*: string            ## its keys: data/brands/<brand>/<model>.yaml
    brand_name*, model_name*: string  ## what data/mapping.json calls them
    data*: JsonNode                   ## the file, as data/all.json has it
  OpenMidi* = object
    commit*: string                   ## UPSTREAM's
    devices*: seq[OpenMidiDevice]

proc tidy(s: string): string = s.split_whitespace.join(" ")

proc load_openmidi*(dir = OPENMIDI_DIR): OpenMidi =
  ## The snapshot: every device mapping.json names, in its order.
  for line in lines(dir / "UPSTREAM"):
    if line.starts_with("commit: "): result.commit = line[8 .. ^1].strip
  if result.commit == "": raise new_exception(ValueError, dir / "UPSTREAM" & ": no commit")
  let mapping = parse_file(dir / "data" / "mapping.json")
  let all = parse_file(dir / "data" / "all.json")
  for b in mapping["brands"]:
    for m in b["models"]:
      let (bk, mk) = (b["value"].get_str, m["value"].get_str)
      let data = all{bk}{mk}
      if data == nil or data.kind != JObject:
        raise new_exception(ValueError, "OpenMIDI: " & bk & "/" & mk & " is in mapping.json but not all.json")
      result.devices.add OpenMidiDevice(brand: bk, model: mk, brand_name: b["name"].get_str.tidy,
                                        model_name: m["name"].get_str.tidy, data: data)

proc file_of*(dv: OpenMidiDevice): string = "data/brands/" & dv.brand & "/" & dv.model & ".yaml"

proc url_of*(om: OpenMidi, dv: OpenMidiDevice): string = OPENMIDI_REPO & "/blob/" & om.commit & "/" & dv.file_of

proc find*(om: OpenMidi, brand, model: string): int =
  for k, dv in om.devices:
    if dv.brand == brand and dv.model == model: return k
  -1

proc has_brand(om: OpenMidi, brand: string): bool = om.devices.any_it(it.brand == brand)

# --- what a description says a CC's values mean ----------------------------------------------

type Meaning* = object
  lo*, hi*: int            ## the values (lo == hi: one)
  label*: string

proc whole_number*(n: JsonNode): int =
  ## A number OpenMIDI wrote as a number or a string ("26"); -1 when it's something else.
  if n == nil: return -1
  case n.kind
  of JInt: n.get_int
  of JFloat: (if n.get_float == n.get_float.int.float: n.get_float.int else: -1)
  of JString:
    try: parse_int(n.get_str.strip) except ValueError: -1
  else: -1

proc number_range(s: string): (int, int) =
  ## "64", "64-127", "1 to 127", "64 or >", "64+": the values; (-1, -1) for anything else.
  let t = s.strip.to_lower_ascii
  var i = 0
  while i < t.len and t[i] in Digits: inc i
  if i == 0 or i > 3: return (-1, -1)
  let a = parse_int(t[0 ..< i])
  var rest = t[i .. ^1].strip
  if rest == "": return (a, a)
  if rest in ["+", "or >", "or more", "or above", "and above", "and up", "or higher", "and higher"]: return (a, 127)
  if rest.starts_with("–"): rest = rest["–".len .. ^1]
  elif rest.starts_with("-"): rest = rest[1 .. ^1]
  elif rest.starts_with("to "): rest = rest[3 .. ^1]
  else: return (-1, -1)
  rest = rest.strip
  if rest.len == 0 or rest.len > 3 or not rest.all_it(it in Digits): return (-1, -1)
  (a, parse_int(rest))

proc a_label(s: string): string =
  ## A value's name, or "" when it isn't one: a few words (not a number, a level or a scale
  ## point: "50%", "-6 dB", "1/4" make the description a scale, not names; not a sentence).
  result = s.tidy.strip(leading = false, chars = {'.'}).strip
  if result.len == 0 or result.len > 40 or not result.any_it(it in Letters) or ". " in result or
     result[0] in Digits + {'+', '-', '.', '[', '<', '>'}: return ""

proc parse_meanings*(desc: string): seq[Meaning] =
  ## The values a CC's description names, when it says nothing else: "Off = 0, On = 127",
  ## "0 = Off ; 127 = On", "(0=release, 1-127=press)", "0-63: off, 64-127: on",
  ## "0=Stomp A, 1=Stomp B, 2=Preset", "Footswitch mode (0=Stomp, 1=Preset)". Empty when it isn't only that (prose, "etc.", a
  ## scale such as "0 = 0% ; 127 = 100%", a value twice): never a guess.
  var s = desc.replace("\xE2\x80\xA8", "\n").strip
  let low = s.to_lower_ascii
  if s == "" or "etc" in low or "…" in s or "..." in s or "and so on" in low: return
  if s.ends_with(")") and s.count('(') == 1 and s.count(')') == 1:
    let lead = s[0 ..< s.find('(')]                      # "Changes the mode (0=Stomp A, 1=Stomp B)"
    if '=' notin lead and ':' notin lead and not lead.any_it(it in Digits): s = s[s.find('(') + 1 .. ^2]
  var flat = ""                       # a parenthesis with values is a list; others are remarks
  var i = 0
  while i < s.len:
    if s[i] == '(':
      let j = s.find(')', i)
      if j < 0: return
      let inner = s[i + 1 ..< j]
      if '=' in inner or ':' in inner: flat.add "," & inner & ","
      i = j + 1
    else:
      flat.add s[i]
      inc i
  for raw in flat.split({',', ';', '\n', '\r'}):
    var p = raw.strip
    if p == "": continue
    let pl = p.to_lower_ascii
    if pl.starts_with("default"): continue
    for w in ["values ", "value "]:
      if pl.starts_with(w): p = p[w.len .. ^1].strip
    if p.count('=') + p.count(':') != 1: return @[]
    let at = max(p.find('='), p.find(':'))
    let (left, right) = (p[0 ..< at], p[at + 1 .. ^1])
    var (lo, hi) = number_range(left)
    var label = a_label(right)
    if lo < 0 or label == "":
      (lo, hi) = number_range(right)
      label = a_label(left)
    if lo < 0 or label == "" or hi > 127 or lo > hi: return @[]
    result.add Meaning(lo: lo, hi: hi, label: label)
  var labels: HashSet[string]
  for k, m in result:
    if m.label.to_lower_ascii in labels: return @[]
    labels.incl m.label.to_lower_ascii
    for o in result[0 ..< k]:
      if m.lo <= o.hi and o.lo <= m.hi: return @[]

const
  OFF_WORDS = ["off", "bypass", "bypassed", "disable", "disabled", "disengage", "disengaged"]
  ON_WORDS = ["on", "engage", "engaged", "enable", "enabled", "unbypass", "unbypassed", "active"]
  RELEASE_WORDS = ["release", "released"]
  PRESS_WORDS = ["press", "pressed"]

proc word(label: string): string = label.strip.to_lower_ascii.strip(chars = {'.', '!', ' '})

type PairKind* = enum PK_NONE, PK_ON_OFF, PK_PRESS

proc pair_kind*(a, b: string): (PairKind, bool) =
  ## Whether two values' names are off and on (a toggle's), or release and press (a button
  ## held); and whether `a` is the on (or press) one.
  let (x, y) = (a.word, b.word)
  if x in OFF_WORDS and y in ON_WORDS: return (PK_ON_OFF, false)
  if x in ON_WORDS and y in OFF_WORDS: return (PK_ON_OFF, true)
  if x in RELEASE_WORDS and y in PRESS_WORDS: return (PK_PRESS, false)
  if x in PRESS_WORDS and y in RELEASE_WORDS: return (PK_PRESS, true)
  (PK_NONE, false)

proc apart(off, on: Meaning): (int, int) =
  ## The values to send for two ranges: the ends farthest apart ("0-63", "64-127": 0 and 127).
  if off.hi < on.lo: (off.lo, on.hi) else: (off.hi, on.lo)

# --- a device's CCs, parsed (the import's own result, before any gear) -----------------------------

type
  CcKind* = enum
    CC_RANGE       ## a value in lo..hi: nothing said what its values mean (or they're a scale)
    CC_TOGGLE      ## off and on values
    CC_MOMENTARY   ## press and release values (a button held)
    CC_TRIGGER     ## one value, sent to do something
    CC_CHOICE      ## named values, one at a time
  CcFrom* = enum
    FROM_RANGE     ## only its min and max (CC_RANGE)
    FROM_PROSE     ## its description, read as "value = name" pairs and nothing else
    FROM_ENTRIES   ## entries on one CC whose values never meet ("Loop 1 On" 127, "Loop 1 Off" 0)
    FROM_ENTRY     ## one entry sending one value (min = max)
  NamedValue* = object
    name*: string
    value*: int
  ParsedCc* = object
    ## One thing a device does on a CC, as OpenMIDI's file says it: independent of how
    ## iCap'n's gear holds it (gear_of), so the import can feed another format.
    kind*: CcKind
    via*: CcFrom           ## what said it
    cc*: int
    name*: string
    lo*, hi*: int          ## CC_RANGE: its range
    off*, on*: int         ## CC_TOGGLE: off and on; CC_MOMENTARY: release and press
    value*: int            ## CC_TRIGGER: the value it sends
    choices*: seq[NamedValue]  ## CC_CHOICE
    prose*: bool           ## CC_RANGE: its description said something (left unread: not only names)
    entries*: seq[int]     ## the file's `cc` entries it came from (0-based)
  ParsedDevice* = object
    brand*, model*, brand_name*, model_name*: string
    file*, url*: string    ## its OpenMIDI file, the source of every fact here
    device_type*: string   ## OpenMIDI's, when it says
    ccs*: seq[ParsedCc]    ## in the file's order
    presets*: bool         ## its PC description says it takes program changes

  CcEntry = object
    at, cc, lo, hi: int
    name, desc: string

proc entries_of(dv: OpenMidiDevice): seq[CcEntry] =
  ## Its CCs with a usable number; a range that isn't one (or is wrong) is 0..127.
  for k, e in dv.data{"cc"}.get_elems:
    if e.kind != JObject: continue
    let cc = e{"value"}.whole_number
    if cc notin 0 .. 127: continue
    var (lo, hi) = (e{"min"}.whole_number, e{"max"}.whole_number)
    if lo notin 0 .. 127: lo = 0
    if hi notin 0 .. 127: hi = 127
    if lo > hi: (lo, hi) = (0, 127)
    var name = e{"name"}.get_str.tidy
    if name == "": name = "CC " & $cc
    result.add CcEntry(at: k, cc: cc, lo: lo, hi: hi, name: name, desc: e{"description"}.get_str)

proc common_prefix(names: seq[string]): string =
  ## The words every name starts with ("Loop 1 On", "Loop 1 Off": "Loop 1 ").
  result = names[0]
  for n in names:
    var k = 0
    while k < min(result.len, n.len) and result[k].to_lower_ascii == n[k].to_lower_ascii: inc k
    result = result[0 ..< k]
  if result.len < names.map_it(it.len).min:          # cut back to a word's end
    var k = result.len
    while k > 0 and result[k - 1] notin {' ', '-', ':', '/', '_'}: dec k
    result = result[0 ..< k]

proc trim_sep(s: string): string = s.strip(chars = {' ', '-', ':', '/', '_', '(', ')'} + Whitespace)

proc parse_ranged*(cc: int, name, desc: string, lo, hi: int): ParsedCc =
  ## A CC that takes a range: a toggle or a button held when its description names two
  ## values off and on (release and press), a choice when it names values and says nothing
  ## else; otherwise a plain range.
  result = ParsedCc(kind: CC_RANGE, via: FROM_RANGE, cc: cc, name: name, lo: lo, hi: hi,
                    prose: desc.strip != "")
  let m = parse_meanings(desc)
  if m.len == 2:
    let (pk, first_on) = pair_kind(m[0].label, m[1].label)
    let (off, on) = if first_on: (m[1], m[0]) else: (m[0], m[1])
    let (v_off, v_on) = apart(off, on)
    case pk
    of PK_ON_OFF: return ParsedCc(kind: CC_TOGGLE, via: FROM_PROSE, cc: cc, name: name, off: v_off, on: v_on)
    of PK_PRESS: return ParsedCc(kind: CC_MOMENTARY, via: FROM_PROSE, cc: cc, name: name, off: v_off, on: v_on)
    of PK_NONE: discard
  if m.len >= 2:
    return ParsedCc(kind: CC_CHOICE, via: FROM_PROSE, cc: cc, name: name,
                    choices: m.map_it(NamedValue(name: it.label, value: it.lo)))

proc parse_entries(fs: seq[CcEntry]): seq[ParsedCc] =
  ## Entries on the same CC with values apart (each one value, or ranges that don't meet:
  ## "FX Bypass" 0-63, "FX Enable" 64-127): one sending one value is a trigger; two named
  ## off and on (or release and press) a toggle (a button held); more with a name in common
  ## ("Delay Mode - Tape", "Delay Mode - Digital") a choice; the rest each on its own.
  let cc = fs[0].cc
  let ats = fs.map_it(it.at)
  proc alone(f: CcEntry): ParsedCc =
    if f.lo == f.hi: ParsedCc(kind: CC_TRIGGER, via: FROM_ENTRY, cc: cc, name: f.name, value: f.lo, entries: @[f.at])
    else:
      var p = parse_ranged(cc, f.name, f.desc, f.lo, f.hi)
      p.entries = @[f.at]
      p
  if fs.len == 1: return @[alone(fs[0])]
  let prefix = common_prefix(fs.map_it(it.name))
  let rest = fs.map_it(it.name[prefix.len .. ^1].trim_sep)
  let name = prefix.trim_sep
  if fs.len == 2 and name != "":
    let (pk, first_on) = pair_kind(rest[0], rest[1])
    let (a, b) = (Meaning(lo: fs[0].lo, hi: fs[0].hi), Meaning(lo: fs[1].lo, hi: fs[1].hi))
    let (off, on) = if first_on: apart(b, a) else: apart(a, b)
    case pk
    of PK_ON_OFF: return @[ParsedCc(kind: CC_TOGGLE, via: FROM_ENTRIES, cc: cc, name: name, off: off, on: on, entries: ats)]
    of PK_PRESS: return @[ParsedCc(kind: CC_MOMENTARY, via: FROM_ENTRIES, cc: cc, name: name, off: off, on: on, entries: ats)]
    of PK_NONE: discard
  if name.len >= 2 and rest.all_it(it != "") and rest.map_it(it.to_lower_ascii).deduplicate.len == rest.len:
    var cs: seq[NamedValue]
    for k, f in fs: cs.add NamedValue(name: rest[k], value: f.lo)
    return @[ParsedCc(kind: CC_CHOICE, via: FROM_ENTRIES, cc: cc, name: name, choices: cs, entries: ats)]
  fs.map_it(alone(it))

proc pc_usable*(dv: OpenMidiDevice): bool =
  ## Whether its PC description says it takes program changes (anything but blank,
  ## "Unknown", "None", or that it doesn't).
  let d = dv.data{"pc"}{"description"}.get_str.strip.to_lower_ascii
  if d in ["", "unknown", "none", "n/a", "na", "-", "no", "tbd"]: return false
  for no in ["does not support", "doesn't support", "not supported", "no program change", "documents no program change",
             "does not respond to program", "doesn't respond to program"]:
    if no in d: return false
  true

proc parse_device*(om: OpenMidi, dv: OpenMidiDevice): ParsedDevice =
  ## Everything usable in a device's file: its CCs (an entry twice once; entries on a CC
  ## whose values never meet, or that each send one value, taken together: parse_entries)
  ## and whether it takes program changes.
  result = ParsedDevice(brand: dv.brand, model: dv.model, brand_name: dv.brand_name, model_name: dv.model_name,
                        file: dv.file_of, url: om.url_of(dv), device_type: dv.data{"device_type"}.get_str,
                        presets: dv.pc_usable)
  var by_cc: OrderedTable[int, seq[CcEntry]]
  var seen: HashSet[(int, string)]
  var firsts: seq[(int, ParsedCc)]
  for e in dv.entries_of:
    if (e.cc, e.name.to_lower_ascii) in seen: continue
    seen.incl (e.cc, e.name.to_lower_ascii)
    by_cc.mget_or_put(e.cc, @[]).add e
  for cc, es in by_cc:
    var disjoint = es.len >= 2                 # values that never meet: taken together
    for k, e in es:
      for o in es[0 ..< k]:
        if e.lo <= o.hi and o.lo <= e.hi: disjoint = false
    if disjoint:
      for p in parse_entries(es): firsts.add (p.entries[0], p)
      continue
    var vals: HashSet[int]                     # else those sending one value (each once)
    var fixed: seq[CcEntry]
    for e in es:
      if e.lo == e.hi:
        if e.lo notin vals: fixed.add e
        vals.incl e.lo
      else:
        var p = parse_ranged(e.cc, e.name, e.desc, e.lo, e.hi)
        p.entries = @[e.at]
        firsts.add (e.at, p)
    if fixed.len > 0:
      for p in parse_entries(fixed): firsts.add (p.entries[0], p)
  firsts.sort(proc (a, b: (int, ParsedCc)): int = cmp(a[0], b[0]))
  result.ccs = firsts.map_it(it[1])

# --- the parsed device as iCap'n gear (dsl/SCHEMA-V1.md), compact (gear_compact) -------------------

proc line_of(p: ParsedCc): (string, string) =
  ## Its part's kind (the gear's list) and compact line: a toggle, an action (held, or one
  ## message), a list on its CC, or a knob.
  let head = p.name & "\t" & $p.cc
  case p.kind
  of CC_TOGGLE: ("toggles", "t\t" & head & "\t" & $p.off & "\t" & $p.on)
  of CC_MOMENTARY: ("actions", "m\t" & head & "\t" & $p.off & "\t" & $p.on)
  of CC_TRIGGER: ("actions", "a\t" & head & "\t" & $p.value)
  of CC_CHOICE:
    ("lists", "l\t" & head & p.choices[0 ..< min(p.choices.len, MAX_OPTIONS)].map_it("\t" & it.name & "\t" & $it.value).join)
  of CC_RANGE: ("knobs", "k\t" & head & "\t" & $p.lo & "\t" & $p.hi)

proc cost(line: string): int =
  ## About what a part costs the pedal's settings, in gear JSON bytes (GEAR_BUDGET).
  let f = line.split('\t')
  result = ($expand_gear("x\n" & line)).len - 12
  if f[0] == "l": result += OPTION_COST * ((f.len - 3) div 2)

proc gear_of*(pd: ParsedDevice): (string, int) =
  ## The device's gear, compact (gear_compact), and how many of its parts were left out: as
  ## many as fit GEAR_BUDGET, presets first, then toggles, actions, lists, knobs; each kind
  ## in the file's order.
  var parts: seq[(string, string)]
  if pd.presets:
    var line = "l\tPreset\tpc"
    for v in 0 ..< PRESETS: line.add "\tPC " & $v & "\t" & $v
    parts.add ("lists", line)
  for p in pd.ccs: parts.add line_of(p)
  var size = pd.model_name.len + 12
  var keep = new_seq[bool](parts.len)
  var dropped = 0
  for kind in ["preset", "toggles", "actions", "lists", "knobs"]:
    for k, (pk, line) in parts:
      let preset = k == 0 and pd.presets
      if (kind == "preset") != preset or (not preset and pk != kind): continue
      let c = line.cost
      if size + c > GEAR_BUDGET:
        inc dropped
        continue
      size += c
      keep[k] = true
  var lines = @[pd.model_name]
  for kind in ["toggles", "lists", "knobs", "actions"]:
    for k, (pk, line) in parts:
      if keep[k] and pk == kind: lines.add line
  (lines.join("\n"), dropped)

proc id_of*(brand, model: string): string =
  ## A converted device's id: its OpenMIDI keys ("line6", "helixfloor": "line6_helixfloor").
  for c in (brand & "_" & model).to_lower_ascii:
    if c in {'a'..'z', '0'..'9'}: result.add c
    elif result.len > 0 and result[^1] != '_': result.add '_'
  result = result.strip(chars = {'_'})

proc title_of(pd: ParsedDevice): string =
  if pd.model_name.to_lower_ascii.starts_with(pd.brand_name.to_lower_ascii): pd.model_name
  else: pd.brand_name & " " & pd.model_name

proc record_of*(om: OpenMidi, pd: ParsedDevice): (JsonNode, string) =
  ## The parsed device as a library record (db/SCHEMA.md), and its gear compact; nil when
  ## it has nothing usable. Its one source is its OpenMIDI file.
  if pd.ccs.len == 0 and not pd.presets: return
  let (compact, dropped) = gear_of(pd)
  var notes = "Converted from OpenMIDI's " & pd.file & " (tools/gear_library.nim): a CC whose description " &
              "names its values is a toggle, a held button or a list; any other is a knob over its range."
  if pd.presets: notes.add " Presets: program changes 0-" & $(PRESETS - 1) & " (its PC description says how they're numbered)."
  if dropped > 0: notes.add " " & $dropped & " of its parts left out to fit the pedal."
  result[0] = %*{"icapn_gear": 1, "id": id_of(pd.brand, pd.model), "title": pd.title_of, "maker": pd.brand_name,
     "model": pd.model_name, "kind": DEVICE_KINDS.get_or_default(pd.device_type, "other"),
     "covers": "OpenMIDI " & om.commit[0 ..< 7],
     "sources": [{"id": "openmidi", "ref": "OpenMIDI, " & pd.file, "url": pd.url, "kind": "community", "confidence": "medium"}],
     "source": "openmidi", "notes": notes, "gear": expand_gear(compact)}
  result[1] = compact

proc convert*(om: OpenMidi, dv: OpenMidiDevice): JsonNode = om.record_of(om.parse_device(dv))[0]

# --- our records (sidecars) ----------------------------------------------------------------------

proc check_record*(rec: JsonNode, file: string): seq[string] =
  ## What's wrong with one device's record ("" none): the fields every one has,
  ## its sources, and every part's (and option's) source and confidence.
  proc bad(msg: string): seq[string] = @[file & ": " & msg]
  if rec{"icapn_gear"}.get_int != 1: return bad("not a gear record (\"icapn_gear\": 1)")
  for k in ["id", "title", "maker", "model", "kind", "source"]:
    if rec{k}.get_str == "": result.add bad("no " & k)
  let id = rec{"id"}.get_str
  if id != "" and not id.all_it(it in {'a'..'z', '0'..'9', '_'}): result.add bad("id '" & id & "': a-z, 0-9 and _")
  if rec{"kind"}.get_str notin KINDS: result.add bad("kind '" & rec{"kind"}.get_str & "': one of " & KINDS.join(", "))
  var ids: HashSet[string]
  for s in rec{"sources"}.get_elems:
    let sid = s{"id"}.get_str
    if sid == "" or sid in ids: result.add bad("a source without an id, or one twice ('" & sid & "')")
    ids.incl sid
    if s{"ref"}.get_str == "": result.add bad("source '" & sid & "': no ref (what it is)")
    if s{"kind"}.get_str notin SOURCE_KINDS: result.add bad("source '" & sid & "': kind one of " & SOURCE_KINDS.join(", "))
    if s{"confidence"}.get_str notin CONFIDENCES: result.add bad("source '" & sid & "': confidence one of " & CONFIDENCES.join(", "))
  if ids.len == 0: result.add bad("no sources")
  if rec{"source"}.get_str notin ids: result.add bad("its source '" & rec{"source"}.get_str & "' isn't one of its sources")
  let g = rec{"gear"}
  if g == nil or g.kind != JObject or g{"name"}.get_str == "": return result & bad("no gear (with a name)")
  var parts = 0
  proc facts(n: JsonNode, at: string, r: var seq[string]) =
    let s = n{"source"}
    if s != nil and s.get_str notin ids: r.add bad(at & ": source '" & s.get_str & "' isn't one of its sources")
    let c = n{"confidence"}
    if c != nil and c.get_str notin CONFIDENCES: r.add bad(at & ": confidence one of " & CONFIDENCES.join(", "))
  for kind in PART_LISTS:
    for p in g{kind}.get_elems:
      inc parts
      let at = kind & " '" & p{"id"}.get_str & "'"
      facts(p, at, result)
      for o in p{"options"}.get_elems: facts(o, at & ", option '" & o{"id"}.get_str & "'", result)
  if parts == 0: result.add bad("its gear has no parts")

proc openmidi_models*(sc: JsonNode): seq[string] =
  ## The OpenMIDI models (of its brand) a sidecar stands for: its `model` and `also`.
  let o = sc{"openmidi"}
  if o{"model"}.get_str != "": result.add o["model"].get_str
  for m in o{"also"}.get_elems: result.add m.get_str

proc check_sidecar*(sc: JsonNode, file: string, om: OpenMidi): seq[string] =
  ## What's wrong with a sidecar: its OpenMIDI device (one that's there, or why there's none),
  ## its display fields, and its gear, when it has some, as a full record (check_record).
  proc bad(msg: string): seq[string] = @[file & ": " & msg]
  if sc{"icapn_gear"}.get_int != 1: return bad("not a gear record (\"icapn_gear\": 1)")
  let id = sc{"id"}.get_str
  if id == "" or not id.all_it(it in {'a'..'z', '0'..'9', '_'}): result.add bad("id '" & id & "': a-z, 0-9 and _")
  let o = sc{"openmidi"}
  if o == nil or o.kind != JObject:
    return result & bad("no \"openmidi\": the device it enriches ({\"brand\", \"model\"}), or why none ({\"why\"})")
  let brand = o{"brand"}.get_str
  if brand != "" and not om.has_brand(brand): result.add bad("OpenMIDI has no brand '" & brand & "'")
  for m in sc.openmidi_models:
    if om.find(brand, m) < 0: result.add bad("OpenMIDI has no " & brand & "/" & m)
  if o{"model"}.get_str == "" and o{"why"}.get_str == "":
    result.add bad("no OpenMIDI model, and no \"why\" (missing upstream: drafted in db/openmidi-contrib/?)")
  if brand == "":
    for dv in om.devices:
      if dv.brand_name.to_lower_ascii == sc{"maker"}.get_str.to_lower_ascii:
        result.add bad("OpenMIDI has its maker: name the brand (\"" & dv.brand & "\")")
        break
  for k in ["featured"]:
    if sc{k} != nil and sc[k].kind != JBool: result.add bad(k & ": true or false")
  for k in ["name", "title"]:
    if sc{k} != nil and sc[k].get_str == "": result.add bad(k & ": a string")
  if sc{"setup"} != nil and (sc["setup"].kind != JString or sc["setup"].get_str.len notin 1 .. MAX_SETUP):
    result.add bad("setup: a string of 1-" & $MAX_SETUP & " characters, only what isn't obvious (none: leave it out)")
  if sc{"gear"} != nil: result.add check_record(sc, file)
  else:
    if o{"model"}.get_str == "": result.add bad("no gear, and no OpenMIDI device to show")
    if sc{"featured"} == nil and sc{"name"} == nil and sc{"title"} == nil:
      result.add bad("no gear and nothing to show differently (featured, name, title)")

proc load_sidecars*(dir = GEAR_DIR): seq[JsonNode] =
  for f in walk_files(dir / "*.json"):
    var sc = parse_file(f)
    sc["file"] = %f.extract_filename         # where it came from (left out of the editor's copy)
    result.add sc
  result.sort(proc (a, b: JsonNode): int = cmp(a{"id"}.get_str, b{"id"}.get_str))

# --- the library -----------------------------------------------------------------------------------

type
  LibraryEntry* = object
    id*, brand*, title*, name*: string   ## the menu's group and line, what the gear is called
    channel*: int                        ## the device's default (0: the rig's)
    featured*: bool                      ## first in the menu
    record*: JsonNode                    ## the library record (db/SCHEMA.md), sources and all
    compact*: string                     ## a converted device's gear, compact (gear_compact); "" for ours
    setup*: string                       ## what's not obvious in setting it up, for the gear panel: ours'
                                         ## `setup` ("": nothing), or OpenMIDI's `instructions` and how many
                                         ## parts were left out
    sidecar*: string                     ## "" (OpenMIDI's alone), "gear" or "display"
  Library* = object
    entries*: seq[LibraryEntry]          ## the menu's order: featured, then by brand and title
    converted*: int                      ## OpenMIDI devices in it as converted
    skipped*: seq[string]                ## OpenMIDI devices with nothing usable ("brand/model")
    enriched*: seq[string]               ## OpenMIDI devices a sidecar's gear stands for

proc openmidi_setup*(om: OpenMidi, dv: OpenMidiDevice): string =
  ## What the gear panel says of a converted device: its file's `instructions` (what to set
  ## up on it), and how many of its parts were left out to fit the pedal.
  result = dv.data{"instructions"}.get_str.tidy
  let (_, dropped) = gear_of(om.parse_device(dv))
  if dropped > 0:
    if result != "": result.add " "
    result.add $dropped & " of its parts are left out, to fit the pedal."

proc assemble*(om: OpenMidi, sidecars: seq[JsonNode]): Library =
  ## OpenMIDI's devices converted, a sidecar's gear instead of any it stands for, and the
  ## sidecars' own devices. Raises on a sidecar that's wrong.
  var problems: seq[string]
  var covered: Table[(string, string), JsonNode]
  for sc in sidecars:
    let file = sc{"file"}.get_str(sc{"id"}.get_str)
    problems.add check_sidecar(sc, file, om)
    for m in sc.openmidi_models:
      let key = (sc["openmidi"]["brand"].get_str, m)
      if key in covered: problems.add file & ": " & key[0] & "/" & key[1] & " is also " & covered[key]{"file"}.get_str & "'s"
      covered[key] = sc
  if problems.len > 0: raise new_exception(ValueError, problems.join("\n"))
  for dv in om.devices:
    if (dv.brand, dv.model) in covered: continue
    let (rec, compact) = om.record_of(om.parse_device(dv))
    if rec == nil:
      result.skipped.add dv.brand & "/" & dv.model
      continue
    inc result.converted
    result.entries.add LibraryEntry(id: rec["id"].get_str, brand: dv.brand_name, title: rec["title"].get_str,
                                    name: dv.model_name, record: rec, compact: compact,
                                    setup: om.openmidi_setup(dv))
  for sc in sidecars:
    let o = sc["openmidi"]
    let k = om.find(o{"brand"}.get_str, o{"model"}.get_str)
    var e = LibraryEntry(id: sc["id"].get_str, featured: sc{"featured"}.get_bool(false))
    e.brand = if o{"brand"}.get_str != "": om.devices[om.devices.map_it(it.brand).find(o["brand"].get_str)].brand_name
              else: sc["maker"].get_str
    if sc{"gear"} != nil:
      e.sidecar = "gear"
      e.record = sc.copy
      e.record.delete "file"
      if k >= 0:
        for m in sc.openmidi_models: result.enriched.add o["brand"].get_str & "/" & m
    else:
      e.sidecar = "display"
      (e.record, e.compact) = om.record_of(om.parse_device(om.devices[k]))
      if e.record == nil: raise new_exception(ValueError, sc["file"].get_str & ": its OpenMIDI device has nothing usable")
      inc result.converted
      e.record["id"] = %e.id
      e.setup = om.openmidi_setup(om.devices[k])
    if sc{"setup"} != nil or sc{"gear"} != nil: e.setup = sc{"setup"}.get_str.tidy  # ours: `notes` are the research
    if sc{"title"}.get_str != "": e.record["title"] = sc["title"]
    if sc{"name"}.get_str != "":
      e.record["gear"]["name"] = sc["name"]
      if e.compact != "": e.compact = sc["name"].get_str & e.compact[e.compact.find('\n') .. ^1]
    e.title = e.record["title"].get_str
    e.name = e.record["gear"]["name"].get_str
    e.channel = e.record["gear"]{"channel"}.get_int(0)
    result.entries.add e
  var ids: HashSet[string]
  for e in result.entries:
    if e.id in ids: raise new_exception(ValueError, "the id '" & e.id & "' twice")
    ids.incl e.id
  result.entries.sort(proc (a, b: LibraryEntry): int =
    result = cmp(b.featured, a.featured)
    if result == 0 and not a.featured: result = cmp(a.brand.to_lower_ascii, b.brand.to_lower_ascii)
    if result == 0: result = cmp(a.title.to_lower_ascii, b.title.to_lower_ascii))

proc library*(): Library = assemble(load_openmidi(), load_sidecars())

proc records*(): seq[JsonNode] =
  ## Every device's record, in the menu's order.
  library().entries.map_it(it.record)

proc without_sources*(n: JsonNode): JsonNode =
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

proc nim_str(s: string): string =
  ## A Nim string literal: UTF-8 as it is, tabs and line breaks short (unlike `escape`).
  result = "\""
  for c in s:
    case c
    of '\\': result.add "\\\\"
    of '"': result.add "\\\""
    of '\n': result.add "\\n"
    of '\t': result.add "\\t"
    of '\0' .. '\x08', '\x0B' .. '\x1F', '\x7F': result.add "\\x" & ord(c).to_hex(2)
    else: result.add c
  result.add "\""

proc library_source*(lib = library()): string =
  ## The editor's copy, as `OUT_FILE` should hold it.
  result = "## Generated by tools/gear_library.nim: don't edit. From OpenMIDI (db/openmidi: Apache-2.0,\n" &
           "## db/openmidi/NOTICE; " & OPENMIDI_REPO & ") and our records (db/gear).\n" &
           "## Each device, in the menu's order (featured, then by brand): its id (stable: rigs and tests\n" &
           "## name it), its brand (the menu's group), the menu's title, what the gear is called, its\n" &
           "## channel (0: the rig's), whether it's featured, its gear: JSON (ours, without the sources)\n" &
           "## or compact (OpenMIDI's, converted: gear_compact.nim), and what's not obvious in setting it up (\"\": nothing).\n\n" &
           "const GEAR_LIBRARY*: array[" & $lib.entries.len &
           ", tuple[id, brand, title, name: cstring, channel: int, featured: bool, gear, setup: cstring]] = [\n"
  for e in lib.entries:
    result.add "  (" & e.id.nim_str & ".cstring, " & e.brand.nim_str & ".cstring, " & e.title.nim_str & ".cstring, " &
               e.name.nim_str & ".cstring, " & $e.channel & ", " & $e.featured & ",\n   " &
               (if e.compact != "": e.compact else: $without_sources(e.record["gear"])).nim_str & ".cstring,\n   " &
               e.setup.nim_str & ".cstring),\n"
  result.add "]\n"

# --- where a sidecar and OpenMIDI disagree ----------------------------------------------------------

const
  STOP_WORDS = ["the", "a", "an", "of", "to", "and", "or", "on", "off", "cc", "midi", "is", "in", "via", "with", "s",
                "for", "at", "by"]
  ACTION_WORDS = ["toggle", "select", "selection", "enable", "disable", "bypass", "engage", "control", "value",
                  "emulates", "emulate", "button", "switch", "set", "mode", "current", "this", "press"]
    ## words that say how, not what: left out when matching functions, kept when saying names
    ## have nothing in common
  SYNONYMS = {"fs": "footswitch", "exp": "expression", "expr": "expression", "fx": "effect", "effects": "effect",
              "vol": "volume", "snap": "snapshot", "snapshots": "snapshot", "scenes": "scene", "presets": "preset",
              "patch": "preset", "patches": "preset", "prev": "previous", "dec": "previous", "inc": "next",
              "rec": "record", "dub": "overdub", "dly": "delay", "rev": "reverb", "verb": "reverb",
              "comp": "compressor", "mod": "modulation", "tempo": "tap", "pedal": "", "fxa": "effect a",
              "fxb": "effect b"}.to_table

proc words(name: string): HashSet[string] =
  ## A name's words, lowercase, numbers apart ("FS1": "footswitch", "1"), the same word for
  ## the same thing (SYNONYMS), without STOP_WORDS.
  var w = ""
  proc keep(w: string, r: var HashSet[string]) =
    if w.len > 0 and w notin STOP_WORDS:
      for x in SYNONYMS.get_or_default(w, w).split_whitespace: r.incl x
  for c in name.to_lower_ascii & " ":
    if c in {'a'..'z'}:
      if w.len > 0 and w[^1] in Digits: (keep(w, result); w = "")
      w.add c
    elif c in Digits:
      if w.len > 0 and w[^1] notin Digits: (keep(w, result); w = "")
      w.add c
    else:
      keep(w, result)
      w = ""
      if c == '+': result.incl "plus"               # "Patch +", "Patch -"
      elif c == '-' and name.strip.ends_with("-"): result.incl "minus"

proc tokens(name: string): HashSet[string] =
  ## What a name says it does: its words without ACTION_WORDS.
  result = words(name)
  for w in ACTION_WORDS: result.excl w

proc same_function(a, b: HashSet[string]): bool =
  ## Two names for one thing: the same words, some of them not numbers ("FS1", "Footswitch
  ## 1"; "Tap", "Tap Tempo"). Only that: "Looper Record" isn't "Looper record volume".
  a.len > 0 and a == b and a.to_seq.any_it(not it.all_it(it in Digits))

proc our_uses(g: JsonNode): seq[(int, string)] =
  ## The CCs a sidecar's gear sends, with what it calls each.
  for t in g{"toggles"}.get_elems:
    if t{"cc"} != nil: result.add (t["cc"].get_int, t{"name"}.get_str(t["id"].get_str))
  for k in g{"knobs"}.get_elems:
    if k{"cc"} != nil: result.add (k["cc"].get_int, k{"name"}.get_str(k["id"].get_str))
  for l in g{"lists"}.get_elems:
    if l{"send"} != nil and l["send"].kind == JObject and l["send"]{"cc"} != nil: result.add (l["send"]["cc"].get_int, l{"name"}.get_str(l["id"].get_str))
    for o in l{"options"}.get_elems:
      for m in o{"send"}.get_elems:
        if m{"cc"} != nil: result.add (m["cc"].get_int, o{"name"}.get_str(o["id"].get_str))
  for a in g{"actions"}.get_elems:
    for key in ["send", "release"]:
      for m in a{key}.get_elems:
        if m{"cc"} != nil and (m["cc"].get_int, a{"name"}.get_str(a["id"].get_str)) notin result:
          result.add (m["cc"].get_int, a{"name"}.get_str(a["id"].get_str))

proc cross_check*(om: OpenMidi, sidecars: seq[JsonNode]): string =
  ## Markdown: for each sidecar with gear over OpenMIDI devices, every part whose name says
  ## the same thing as an OpenMIDI entry's on another CC (and none on its own), every CC
  ## both use for things whose names have nothing in common, and OpenMIDI's CCs it doesn't
  ## send. Reported, never refused: which side is wrong is for a person to say.
  result = "# Where our records and OpenMIDI disagree\n\n" &
           "Generated by tools/gear_library.nim (OpenMIDI " & om.commit[0 ..< 7] & "): don't edit. For each of our\n" &
           "records (db/gear) over an OpenMIDI device, the CCs where the two disagree for the same function\n" &
           "(names matched by their words, so read each row), the CCs both use for things whose names share\n" &
           "nothing, and OpenMIDI's CCs ours doesn't send (ours left out, or OpenMIDI's wrong). Which side is\n" &
           "wrong is for a person to say: corrections to OpenMIDI go upstream (db/SOURCING.md).\n"
  var total = 0
  for sc in sidecars:
    if sc{"gear"} == nil: continue
    for m in sc.openmidi_models:
      let dv = om.devices[om.find(sc["openmidi"]["brand"].get_str, m)]
      let theirs = dv.entries_of.map_it((it.cc, it.name, tokens(it.name)))
      let ours = our_uses(sc["gear"])
      var rows_f, rows_c: seq[string]
      for (cc, name) in ours:
        let t = tokens(name)
        let same = theirs.filter_it(same_function(t, it[2]))
        if same.len > 0 and not same.any_it(it[0] == cc):
          rows_f.add "| " & name & " | " & $cc & " | " & same.map_it(it[1] & " (" & $it[0] & ")").deduplicate.join("; ") & " |"
      var ccs: seq[int]
      for (cc, _) in ours:
        if cc notin ccs: ccs.add cc
      for cc in ccs:
        let mine = ours.filter_it(it[0] == cc)
        let there = theirs.filter_it(it[0] == cc)
        if there.len == 0: continue
        if mine.any_it(block:
             let t = words(it[1])
             there.any_it((t * words(it[1])).len > 0)): continue
        rows_c.add "| " & $cc & " | " & mine.map_it(it[1]).deduplicate.join("; ") & " | " &
                   there.map_it(it[1]).deduplicate.join("; ") & " |"
      var unused: seq[string]
      for (cc, name, _) in theirs:
        if not ours.any_it(it[0] == cc): unused.add "CC " & $cc & " " & name
      unused = unused.deduplicate
      if rows_f.len + rows_c.len + unused.len == 0: continue
      total += rows_f.len + rows_c.len
      result.add "\n## " & sc["id"].get_str & " (" & sc{"file"}.get_str & ") and OpenMIDI's " & dv.file_of & "\n"
      if rows_f.len > 0:
        result.add "\nThe same function on another CC:\n\n| ours | our CC | OpenMIDI's (CC) |\n|---|---|---|\n" & rows_f.join("\n") & "\n"
      if rows_c.len > 0:
        result.add "\nThe same CC, names with nothing in common:\n\n| CC | ours | OpenMIDI's |\n|---|---|---|\n" & rows_c.join("\n") & "\n"
      if unused.len > 0:
        result.add "\nOpenMIDI's CCs ours doesn't send (" & $unused.len & "): " & unused.join("; ") & ".\n"
  result.add "\n" & $total & " rows.\n"

proc parse_stats*(om: OpenMidi): string =
  ## How OpenMIDI's CCs parsed, every device's: each kind and what said it, and how many
  ## were left a plain range though a description said something (prose not read).
  var n: CountTable[string]
  var devices, presets = 0
  for dv in om.devices:
    let pd = om.parse_device(dv)
    if pd.ccs.len > 0 or pd.presets: inc devices
    if pd.presets: inc presets
    for p in pd.ccs:
      n.inc $p.kind & " " & $p.via
      if p.kind == CC_RANGE: n.inc(if p.prose: "range, prose unread" else: "range, no description")
  var total = 0
  for k in CcKind:
    for v in CcFrom: total += n.get_or_default($k & " " & $v)
  result = $total & " CCs in " & $devices & " devices (" & $presets & " with presets by program change):"
  for k in CcKind:
    for v in CcFrom:
      let c = n.get_or_default($k & " " & $v)
      if c > 0: result.add "\n  " & ($k)[3 .. ^1].to_lower_ascii & " from " & ($v)[5 .. ^1].to_lower_ascii & ": " & $c &
                           " (" & format_float(100 * c / total, ff_decimal, 1) & "%)"
  for k in ["range, prose unread", "range, no description"]:
    result.add "\n  " & k & ": " & $n.get_or_default(k)

when is_main_module:
  let om = load_openmidi()
  let scs = load_sidecars()
  let lib = assemble(om, scs)
  write_file(OUT_FILE, library_source(lib))
  write_file(DIFFS_FILE, cross_check(om, scs))
  echo OUT_FILE.relative_path(ROOT), ": ", lib.entries.len, " devices, ", lib.entries.count_it(it.featured), " featured"
  echo "  OpenMIDI ", om.commit[0 ..< 7], ": ", om.devices.len, " devices: ", lib.converted, " converted, ",
       lib.enriched.len, " stood for by our records' gear, ", lib.skipped.len, " with nothing usable"
  echo "  our records (db/gear): ", lib.entries.count_it(it.sidecar == "gear"), " with gear (",
       lib.entries.count_it(it.sidecar == "gear" and it.record{"openmidi"}{"model"}.get_str != ""), " over an OpenMIDI device), ",
       lib.entries.count_it(it.sidecar == "display"), " only changing how one shows"
  if lib.skipped.len > 0: echo "  nothing usable: ", lib.skipped.join(", ")
  echo DIFFS_FILE.relative_path(ROOT), " written"
  echo parse_stats(om)
