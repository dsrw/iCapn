## The keys each place in a v1 document allows (dsl/SCHEMA-V1.md), and the
## check that refuses anything else: a key nothing reads ("control" for
## `controls`, a handler on the control instead of under `on`, a misspelling),
## a list given as an object, a color past the rig's palette. One table
## (`PLACES`), used by the lowering (`v1.lower`: rulesc, the gate) and by
## `split` (an upload, the editor's check), so a document is refused the same
## way wherever it goes. std/json only: it builds for the browser too.
##
## What a value means (an id that's there, a number in range) is the
## lowering's to check; here it's only which keys, and that what holds
## objects, lists and steps holds them.

import std/[json, strutils, tables]

type
  Shape* = enum
    SH_ANY        ## a value the lowering checks where it's used (a number, an id, a word)
    SH_OBJ        ## an object of `place`
    SH_LIST       ## a list of objects of `place`
    SH_MAP        ## an object of ids, each an object of `place`
    SH_STEPS      ## a list of steps (each by its `op`: "step <op>")
    SH_EXPR       ## a value: a number, a word, true or false, or an expression ("expr <op>")
    SH_COLOR      ## a palette number (0: none), "off", {"color", "level"} or {"palette": x}
    SH_LIGHT      ## a switch's light: a color, or one of the "light ..." places
    SH_BY_COLORS  ## a `by` light's colors: by option, a color or a "light when" / "light pad"
    SH_MESSAGES   ## a list of gear messages (`message`)
    SH_SEND_MIDI  ## a Send MIDI step's messages (`send message`; a raw object: the compiler's own)
  Key* = tuple[name: string, shape: Shape, place: string]

proc k(name: string, shape = SH_ANY, place = ""): Key = (name, shape, place)

const
  PLACES*: seq[tuple[place: string, keys: seq[Key]]] = @[
    ("document", @[k"icapn", k"name", k("gear", SH_MAP, "gear"), k("groups", SH_MAP, "group"),
                   k("pages", SH_LIST, "page"), k("controls", SH_LIST, "control"), k("start", SH_STEPS),
                   k("touched", SH_STEPS), k("power_changed", SH_STEPS), k("on_midi", SH_LIST, "on_midi"),
                   k("timers", SH_LIST, "timer"), k"hold_ms",
                   k("display", SH_OBJ, "display"), k"palette",
                   k"tempo", k"clock_out",   # (the rig's tempo and where it sends MIDI clock: UNIFIED-CONFIG.md, "Tempo")
                   k"editor"]),     # (the editor's own notes, §5a: never lowered, never read here)
    ("display", @[k"switches", k"status", k"log_midi", k"off_level"]),
    # gear (§2) and the Pedal (§4)
    ("gear", @[k"name", k"channel", k"follows", k("toggles", SH_LIST, "toggle"), k("lists", SH_LIST, "list"),
               k("knobs", SH_LIST, "knob"), k("actions", SH_LIST, "action"), k("pads", SH_LIST, "pad"),
               k"refresh",       # (its pads' lights sent again every so many seconds: CONTROLLERS.md)
               k"pad_channel",   # (the channel its pads send on, when not the gear's: CONTROLLERS.md)
               k"controller", k"encoding", k("dials", SH_LIST, "dial"), k("faders", SH_LIST, "fader"),
               k("pages", SH_LIST, "gear page"),   # (a controller's own pages: CONTROLLERS.md, "Pages")
               k("encoders", SH_LIST, "encoder part"),
               k"device",        # (the gear list's device it came from: the editor's, the pedal ignores it)
               k"device_hash",   # (a fingerprint of the list's map of it when added or last updated: the editor's)
                                 # (a controller beside the pedal, CONTROLLERS.md: what it speaks, its knobs)
               k("tuner", SH_OBJ, "pedal tuner")]),   # (the Pedal's: its tuner's own steps, §4)
    ("pedal tuner", @[k("do_on", SH_STEPS), k("do_off", SH_STEPS)]),
    ("toggle", @[k"id", k"name", k"cc", k"on", k"off", k"start", k("do_on", SH_STEPS), k("do_off", SH_STEPS)]),
    ("list", @[k"id", k"name", k"send", k"start", k("options", SH_LIST, "option")]),
    ("option", @[k"id", k"name", k"value", k("send", SH_MESSAGES), k("do", SH_STEPS), k"group"]),
    ("knob", @[k"id", k"name", k"cc", k"channel", k"min", k"max", k"start"]),
    ("action", @[k"id", k"name", k("send", SH_MESSAGES), k("release", SH_MESSAGES)]),
    ("pad", @[k"id", k"name", k"note", k("do", SH_STEPS)]),
    ("dial", @[k"id", k"name", k"cc"]),
    ("fader", @[k"id", k"name", k"cc"]),
    ("encoder part", @[k"id", k"name", k"cc", k"push_cc"]),
    ("message", @[k"channel", k"cc", k"value", k"pc", k"note", k"note_off", k"velocity"]),
    ("send message", @[k"cc", k"value", k"pc", k"note", k"note_off", k"velocity"]),
    # groups (§3), pages (§5a), the rig's events and timers (§6a)
    ("group", @[k"name", k"show", k"sets", k"exclusive"]),   # (one at a time: UNIFIED-CONFIG.md, "Exclusive groups")
    ("page", @[k"id", k"name", k("do", SH_STEPS)]),
    ("gear page", @[k"id", k"name", k("do", SH_STEPS)]),   # (`do`: when the controller goes to it)
    ("on_midi", @[k"event", k"channel", k("cases", SH_LIST, "on_midi case")]),
    ("on_midi case", @[k"match", k("do", SH_STEPS)]),
    ("timer", @[k"id", k"name", k"ms", k("do", SH_STEPS)]),
    # controls (§5), by kind
    ("switch", @[k"kind", k"index", k"id", k"page", k("label", SH_EXPR), k("on", SH_OBJ, "switch on"),
                 k("light", SH_LIGHT), k("states", SH_LIST, "state"), k"start", k"every_change", k"state_from",
                 k("edit_knobs", SH_LIST, "edit knob"), k"edit_arrows", k("blink", SH_EXPR), k"pedal",
                 k("same_as", SH_OBJ, "same as")]),   # (mirroring another control: CONTROLLERS.md, "Mirroring")
    ("encoder", @[k"kind", k"id", k"page", k"turn", k("knob", SH_OBJ, "knob ref"), k"range", k"relative",
                  k("on", SH_OBJ, "encoder on"), k("states", SH_LIST, "state"), k"start", k"every_change", k"state_from", k"pedal",
                  k("same_as", SH_OBJ, "same as")]),
    ("expression", @[k"kind", k"index", k"id", k"page", k"range", k"curve", k("on", SH_OBJ, "expression on"),
                     k("states", SH_LIST, "state"), k"start", k"every_change", k"state_from", k"pedal", k("same_as", SH_OBJ, "same as")]),
    ("pad control", @[k"kind", k"gear", k"part", k"page", k("label", SH_EXPR), k("on", SH_OBJ, "pad control on"),
              k("light", SH_LIGHT), k("states", SH_LIST, "state"), k"start", k"every_change", k"state_from", k("blink", SH_EXPR),
              k("same_as", SH_OBJ, "same as")]),
      # (a pad on a controller the pedal plays, CONTROLLERS.md: its gear's pad, a switch's steps and light)
    ("dial control", @[k"kind", k"gear", k"part", k"page", k("on", SH_OBJ, "dial control on"), k"range",
                       k("same_as", SH_OBJ, "same as")]),
      # (a controller's dial, fader or encoder moving gear knobs, or mirroring another control:
      # CONTROLLERS.md)
    ("dial control on", @[k("change", SH_STEPS)]),
    ("same as", @[k"kind", k"index", k"gear", k"part", k"page"]),   # (`page`: that page's, else whatever page it's on)
    ("switch on", @[k("press", SH_STEPS), k("release", SH_STEPS), k("hold", SH_STEPS), k("doubletap", SH_STEPS),
                    k("held", SH_LIST, "held")]),
    ("pad control on", @[k("press", SH_STEPS), k("release", SH_STEPS), k("hold", SH_STEPS), k("doubletap", SH_STEPS),
                 k("held", SH_LIST, "held")]),
    ("encoder on", @[k("press", SH_STEPS), k("release", SH_STEPS), k("rotate", SH_STEPS)]),
    ("expression on", @[k("change", SH_STEPS), k("press", SH_STEPS), k("release", SH_STEPS)]),
    ("held", @[k"ms", k("do", SH_STEPS)]),
    ("state", @[k"id", k"name", k("color", SH_COLOR), k"level", k"dim", k("do", SH_STEPS), k"group"]),
    ("edit knob", @[k"gear", k"part", k"label", k"switch", k("color", SH_COLOR)]),
    ("knob ref", @[k"gear", k"part"]),
    ("option ref", @[k"option", k"part"]),
    # lights (§5), by form
    ("light when", @[k("when", SH_EXPR), k("color", SH_COLOR), k"level", k("off", SH_COLOR),
                     k("elif", SH_LIST, "light elif")]),
    ("light elif", @[k("when", SH_EXPR), k("color", SH_COLOR), k"level"]),
    ("light while", @[k"while", k("color", SH_COLOR), k"level", k("off", SH_COLOR)]),
    ("light by", @[k("by", SH_OBJ, "option ref"), k("colors", SH_BY_COLORS), k"labels", k("else", SH_COLOR)]),
    ("light pad", @[k"pad", k"part"]),
    ("light color", @[k("color", SH_COLOR), k"level"]),
    # steps (§6), by op
    ("step turn", @[k"op", k"gear", k"part", k("on", SH_EXPR)]),
    ("step toggle", @[k"op", k"gear", k"part"]),
    ("step pick", @[k"op", k"gear", k"part", k("option", SH_EXPR), k"send"]),
    ("step next", @[k"op", k"gear", k"part"]),
    ("step prev", @[k"op", k"gear", k"part"]),
    ("step knob", @[k"op", k"gear", k"part", k("value", SH_EXPR)]),
    ("step sweep", @[k"op", k"gear", k"part", k("to", SH_EXPR), k"ms", k"back"]),
    ("step trigger", @[k"op", k"gear", k"part"]),
    ("step press", @[k"op", k"gear", k"part"]),
    ("step apply", @[k"op", k"group"]),
    ("step clear", @[k"op", k"group"]),
    ("step if", @[k"op", k("cond", SH_EXPR), k("then", SH_STEPS), k("else", SH_STEPS)]),
    ("step after", @[k"op", k"timer", k"ms", k("do", SH_STEPS)]),
    ("step cancel", @[k"op", k"timer"]),
    ("step light", @[k"op", k("switch", SH_EXPR), k("color", SH_COLOR), k("level", SH_EXPR)]),
    ("step clear_lights", @[k"op", k("switch", SH_EXPR)]),
    ("step start", @[k"op", k"timer", k"ms"]),
    ("step stop", @[k"op", k"timer"]),
    ("step send", @[k"op", k("midi", SH_SEND_MIDI), k"channel"]),
    ("step store", @[k"op", k"group"]),
    ("step tap_tempo", @[k"op"]),                 # (UNIFIED-CONFIG.md, "Tempo")
    ("step transport", @[k"op", k"message"]),     # (MIDI Start, Continue, Stop)
    # expressions (§7), by their operator
    ("expr on", @[k"on", k"part"]),
    ("expr option", @[k"option", k"part"]),
    ("expr knob", @[k"knob", k"part"]),
    ("expr pad", @[k"pad", k"part"]),
    ("expr group", @[k"group"]),
    ("expr held", @[k"held"]),
    ("expr input", @[k"input"]),
    ("expr timer", @[k"timer", k"prop"]),
    ("expr ctl", @[k"ctl", k"prop"]),
    ("expr not", @[k("not", SH_EXPR)]),
    ("expr cond", @[k"cond", k("else", SH_EXPR)]),
    ("expr cond arm", @[k("when", SH_EXPR), k("then", SH_EXPR)]),
    ("expr match", @[k("match", SH_EXPR), k"cases", k("else", SH_EXPR)]),
  ]
  LIST_OPS = ["eq", "ne", "lt", "le", "gt", "ge", "add", "sub", "scale", "mod", "and", "or", "concat"]
    ## Expressions of a list of expressions: {"eq": [a, b]} …, nothing else in them.
  GONE*: seq[tuple[place, key, why: string]] = @[
    ("toggle", "send_on", "`send_on`, which is gone: Send MIDI steps in its When it turns on (`do_on`) send its messages"),
    ("toggle", "send_off", "`send_off`, which is gone: Send MIDI steps in its When it turns off (`do_off`) send its messages"),
    ("option", "turns_on", "`turns_on`, which is gone: its When chosen steps (`do`) turn gear on and off"),
    ("gear", "output", "`output`, which is gone: gear has none, everything goes everywhere the pedal sends"),
    ("dial control", "knob", "`knob`, which is gone: a knob or fader turns the knobs its `on.change` knob steps name (`{\"op\": \"knob\", ..., \"value\": {\"input\": \"position\"}}`), as an expression pedal does"),
    ("switch", "name", "`name`: controls have none (a switch has a `label`)"),
    ("switch", "short", "`short`: controls have none (a switch has a `label`)"),
    ("encoder", "name", "`name`: controls have none"),
    ("expression", "name", "`name`: controls have none"),
    ("switch", "color", "`color`: a switch's color is its `light` (v0.2's raw `color` is gone)"),
    ("document", "snapshots", "`snapshots`, which are gone: a `store` step keeps what the parts a group sets are now in the group, and `apply` sets them"),
    ("step store", "snapshot", "`snapshot`: snapshots are gone: `store` keeps values in a `group`"),
    ("step store", "slot", "`slot`: snapshots are gone: a group for each"),
    ("send message", "channel", "`channel`: a Send MIDI message is cc, pc, note or note_off (the step has the channel)"),
  ]
  GONE_OPS*: seq[tuple[op, why: string]] = @[
    ("match", "Depending on (`match`) is gone: an If with an Else if per option does it"),
    ("cycle", "`cycle` is gone: a switch's states, each applying a group, do it"),
    ("page", "`page` is gone: pick, next or prev the Pedal's `page`"),
    ("set", "`set` is gone: a memory is the Pedal's part (`turn`, `pick`, `knob`)"),
    ("effect", "`effect` is gone: `turn` or `toggle` a gear's toggle"),
    ("select", "`select` is gone: `pick` a list's option"),
    ("apply_scene", "`apply_scene` is gone: `apply` a group"),
    ("clear_scene", "`clear_scene` is gone: `clear` a group"),
    ("set_light", "`set_light` is v0.2's: the step is `light`"),
    ("recall", "`recall` is gone (snapshots): `apply` the group a `store` step kept values in"),
  ]
  EXPR_OPS = ["on", "option", "knob", "pad", "group", "held", "input", "timer", "ctl", "not", "cond", "match"]

var places {.threadvar.}: Table[string, seq[Key]]

proc place_keys(place: string): seq[Key] =
  if places.len == 0:
    for (p, ks) in PLACES: places[p] = ks
  places.get_or_default(place)

proc allowed_keys*(place: string): seq[string] =
  ## The keys a place allows (`PLACES`), for a schema or a message.
  for x in place_keys(place): result.add x.name

proc step_ops*(): seq[string] =
  ## Every step's `op`.
  for (p, _) in PLACES:
    if p.starts_with("step "): result.add p[5 .. ^1]

# --- did you mean --------------------------------------------------------------

proc distance(a, b: string): int =
  ## Edit distance (insert, delete, change one letter, swap two).
  var d = new_seq[seq[int]](a.len + 1)
  for i in 0 .. a.len:
    d[i] = new_seq[int](b.len + 1)
    d[i][0] = i
  for j in 0 .. b.len: d[0][j] = j
  for i in 1 .. a.len:
    for j in 1 .. b.len:
      let cost = if a[i - 1] == b[j - 1]: 0 else: 1
      d[i][j] = min(min(d[i - 1][j] + 1, d[i][j - 1] + 1), d[i - 1][j - 1] + cost)
      if i > 1 and j > 1 and a[i - 1] == b[j - 2] and a[i - 2] == b[j - 1]:
        d[i][j] = min(d[i][j], d[i - 2][j - 2] + 1)
  d[a.len][b.len]

proc closest*(word: string, choices: open_array[string]): string =
  ## The choice `word` is most likely a slip for ("" when none is close):
  ## a letter or two off (one for short words), the same but for case or
  ## `_`, or one the other starts with ("control" for "controls").
  let w = word.to_lower_ascii.replace("-", "_").replace(" ", "_")
  var best = 3
  for c in choices:
    if c == word: continue
    var d = distance(w, c)
    if w.replace("_", "") == c.replace("_", ""): d = 0
    elif w.len >= 4 and (c.starts_with(w) or w.starts_with(c)) and abs(c.len - w.len) <= 2: d = min(d, 1)
    let most = if min(w.len, c.len) <= 3: 1 else: 2
    if d <= most and d < best:
      best = d
      result = c

# --- the check -------------------------------------------------------------------

type
  KeyProblem = object of CatchableError
  Check = object
    palette: int      ## how many colors the rig's palette has

proc problem(path, msg: string) {.noreturn.} =
  raise new_exception(KeyProblem, (if path == "": "the document" else: path) & ": " & msg)

proc at(path, key: string): string = (if path == "": key else: path & "." & key)
proc at(path: string, i: int): string = path & "[" & $i & "]"

proc short(n: JsonNode): string =
  ## A value as a message quotes it: cut short when it's long.
  result = $n
  if result.len > 60: result = result[0 ..< 57] & "..."

proc quoted(xs: seq[string]): string =
  var q: seq[string]
  for x in xs: q.add "`" & x & "`"
  q.join(", ")

proc events_of(place: string): seq[string] =
  ## The events a control of this place has (its `on`'s keys).
  allowed_keys(place & " on")

proc unknown_key(path, place, key: string, what: string) {.noreturn.} =
  for g in GONE:
    if g.place == place and g.key == key: problem(path, g.why)
  let keys = allowed_keys(place)
  if place in ["switch", "encoder", "expression", "pad control"] and key in events_of(place):
    problem(path, "`" & key & "` isn't a key here: a control's steps for an event go under `on` " &
            "(\"on\": {\"" & key & "\": [...]})")
  let near = closest(key, keys)
  if near != "": problem(path, "no key `" & key & "` in " & what & ": did you mean `" & near & "`?")
  problem(path, "no key `" & key & "` in " & what & " (it has " & quoted(keys) & ")")

proc check_value(c: Check, n: JsonNode, shape: Shape, place, path: string)

proc check_obj(c: Check, n: JsonNode, place, path: string, what = "") =
  ## An object of `place`: only its keys, each holding what it should.
  let what = if what != "": what else: place
  if n.kind != JObject: problem(path, "is an object ({...}), not " & short(n))
  let keys = place_keys(place)
  for key, v in n.pairs:
    var found = false
    for x in keys:
      if x.name == key:
        found = true
        c.check_value(v, x.shape, x.place, path.at(key))
    if not found: unknown_key(path, place, key, what)

proc check_color(c: Check, n: JsonNode, path: string) =
  ## A color: a number of the rig's palette (0: none), "off", {"color": n, "level": l}
  ## or {"palette": x} (from a value, wrapping round).
  case n.kind
  of JInt:
    let x = n.get_int
    if x < 0 or x > c.palette:
      problem(path, "color " & $x & " isn't one of the rig's palette's (1.." & $c.palette & "; 0 is none)")
  of JString:
    if n.get_str != "off": problem(path, "a color is a palette number or \"off\" (not \"" & n.get_str & "\")")
  of JObject:
    if n{"palette"} != nil:
      if n.len != 1: problem(path, "{\"palette\": x} has nothing else in it")
      c.check_value(n["palette"], SH_EXPR, "", path.at("palette"))
    else:
      c.check_obj(n, "light color", path, "a color")
  else: problem(path, "a color is a palette number, \"off\" or {\"color\": n, \"level\": l} (not " & short(n) & ")")

proc check_expr(c: Check, n: JsonNode, path: string) =
  ## A value: a literal, or an object with one operator (`EXPR_OPS`, `LIST_OPS`).
  case n.kind
  of JObject:
    var op = ""
    for key, _ in n.pairs:
      if key in EXPR_OPS or key in LIST_OPS:
        if op != "": problem(path, "an expression has one of `" & op & "` and `" & key & "`, not both")
        op = key
    if op == "":
      var all = @EXPR_OPS
      for x in LIST_OPS: all.add x
      var first = ""
      for key, _ in n.pairs:
        first = key
        break
      let near = closest(first, all)
      problem(path, "not an expression: " & short(n) & (if near != "": " (did you mean `" & near & "`?)" else:
              " (a read like {\"on\": gear, \"part\": p}, a comparison like {\"eq\": [a, b]}, …)"))
    if op in LIST_OPS:
      if n.len != 1: c.check_obj(n, "expr " & op, path, "{\"" & op & "\": [...]}")   # (names the extra key)
      let xs = n[op]
      if xs.kind != JArray: problem(path.at(op), "is a list ([...]), not " & short(xs))
      for i, x in xs.elems: c.check_expr(x, path.at(op).at(i))
      return
    c.check_obj(n, "expr " & op, path, "a {\"" & op & "\"} expression")
    if op == "cond":
      if n["cond"].kind != JArray: problem(path.at("cond"), "is a list of {\"when\", \"then\"}")
      for i, arm in n["cond"].elems: c.check_obj(arm, "expr cond arm", path.at("cond").at(i), "a cond arm")
    elif op == "match":
      let cs = n{"cases"}
      if cs != nil:
        if cs.kind != JObject: problem(path.at("cases"), "is an object (a value for each case)")
        for key, v in cs.pairs: c.check_expr(v, path.at("cases").at(key))
  of JArray: problem(path, "is a value, not a list")
  else: discard

proc check_light(c: Check, n: JsonNode, path: string) =
  case n.kind
  of JInt, JString: c.check_color(n, path)
  of JObject:
    let form = if n{"while"} != nil: "light while"
               elif n{"when"} != nil: "light when"
               elif n{"by"} != nil: "light by"
               elif n{"pad"} != nil: "light pad"
               elif n{"color"} != nil: "light color"
               else: ""
    if form == "":
      var first = ""
      for key, _ in n.pairs:
        first = key
        break
      let near = closest(first, ["when", "while", "by", "pad", "color"])
      problem(path, "a light has `when`, `while`, `by`, `pad` or a `color`" &
              (if near != "": " (did you mean `" & near & "`?)" else: ""))
    c.check_obj(n, form, path, "a light")
  else: problem(path, "a light is a color or an object (not " & short(n) & ")")

proc check_steps(c: Check, n: JsonNode, path: string) =
  if n.kind != JArray: problem(path, "is a list of steps ([{\"op\": ...}, ...]), not " & short(n))
  let ops = step_ops()
  for i, a in n.elems:
    let p = path.at(i)
    if a.kind != JObject: problem(p, "a step is an object ({\"op\": ...}), not " & short(a))
    let op = a{"op"}
    if op == nil:
      problem(p, "a step needs an `op` (what it does: " & quoted(ops) & ")")
    if op.kind != JString: problem(p.at("op"), "is a word (" & quoted(ops) & ")")
    let o = op.get_str
    if o notin ops:
      for g in GONE_OPS:
        if g.op == o: problem(p, g.why)
      let near = closest(o, ops)
      problem(p, "no step `" & o & "`" & (if near != "": ": did you mean `" & near & "`?" else: " (steps are " & quoted(ops) & ")"))
    c.check_obj(a, "step " & o, p, "a `" & o & "` step")

proc check_value(c: Check, n: JsonNode, shape: Shape, place, path: string) =
  case shape
  of SH_ANY: discard
  of SH_OBJ: c.check_obj(n, place, path)
  of SH_LIST:
    if n.kind != JArray: problem(path, "is a list ([...]), not " & short(n))
    for i, x in n.elems:
      let p = path.at(i)
      if place != "control":
        c.check_obj(x, place, p)
        continue
      if x.kind != JObject: problem(p, "a control is an object, not " & short(x))
      let kind = x{"kind"}.get_str("")
      if kind notin ["switch", "encoder", "expression", "pad", "dial", "fader"]:
        let near = closest(kind, ["switch", "encoder", "expression", "pad", "dial", "fader"])
        problem(p, "a control's `kind` is `switch`, `encoder`, `expression`, `pad`, `dial` or `fader`" &
                (if kind == "": "" elif near != "": " (not `" & kind & "`: did you mean `" & near & "`?)"
                 else: " (not `" & kind & "`)"))
      let lab = kind == "encoder" and x{"gear"} != nil     # (a controller's encoder, not the pedal's)
      c.check_obj(x, (if kind == "pad": "pad control" elif kind in ["dial", "fader"] or lab: "dial control" else: kind), p,
                  (if kind == "switch": "a switch" elif kind == "pad": "a pad control"
                   elif kind in ["dial", "fader"]: "a " & kind & " control"
                   elif lab: "a controller's encoder control" else: "an " & kind))
  of SH_MAP:
    if n.kind != JObject: problem(path, "is an object of ids ({\"id\": {...}}), not " & short(n))
    for id, x in n.pairs: c.check_obj(x, place, path.at(id))
  of SH_STEPS: c.check_steps(n, path)
  of SH_EXPR: c.check_expr(n, path)
  of SH_COLOR: c.check_color(n, path)
  of SH_LIGHT: c.check_light(n, path)
  of SH_BY_COLORS:
    if n.kind != JObject: problem(path, "is an object: a color for each option")
    for o, v in n.pairs:
      let p = path.at(o)
      if v.kind == JObject and v{"when"} != nil: c.check_obj(v, "light when", p, "a light")
      elif v.kind == JObject and v{"pad"} != nil: c.check_obj(v, "light pad", p, "a light")
      else: c.check_color(v, p)
  of SH_MESSAGES:
    if n.kind != JArray: problem(path, "is a list of messages ([{\"cc\": n, \"value\": v}, ...]), not " & short(n))
    for i, m in n.elems: c.check_obj(m, "message", path.at(i), "a message")
  of SH_SEND_MIDI:
    if n.kind == JObject: return            # a raw v0.2 message: the compiler's own
    if n.kind != JArray: problem(path, "is a list of messages ([{\"cc\": n, \"value\": v}, ...]), not " & short(n))
    for i, m in n.elems: c.check_obj(m, "send message", path.at(i), "a Send MIDI message")

proc check_keys*(doc: JsonNode, palette: int): string =
  ## Why the document has what nothing reads ("" when it doesn't): the first key
  ## a place doesn't allow, with where it is and what it could have meant.
  if doc == nil or doc.kind != JObject: return "the document isn't an object"
  let c = Check(palette: palette)
  try: c.check_obj(doc, "document", "", "the document")
  except KeyProblem as e: return e.msg
