## Schema v1 (dsl/SCHEMA-V1.md) lowered to the v0.2 tree the compiler and the
## reference engine run. Gear becomes bindings and states the document no
## longer declares, one per part (`<gear>.<part>`): a toggle is a binding
## mirroring a bool (the Pedal's is a plain bool), a list is an enum whose
## values' chosen steps (stored once, with the enum) are what choosing an
## option does, a knob is an int (-1 until sent, on gear that sends). Actions and expressions that name a gear's part become
## the v0.2 actions on those, and groups become the action lists that apply
## them. The Pedal's built-in parts are the pedal's own values: its page
## (`pedal.page`), `set_brightness` and `{"pedal": ...}` reads. A pad that's
## read or has steps of its own is an int, the color the computer last sent
## it (PADS.md: `pad.PadColor`, 0 dark), set by a note handler. Nothing here
## sends MIDI by itself; it only rewrites the tree.

import std/[json, tables, sets, sequtils]
from std/strutils import strip, join
import ../models/palette
import ./[parts, loops, keys]
from ./knob_edit import EDIT_KNOBS_MAX, knob_shorts
from ./gestures import DOUBLETAP_MS
from ./playable import resolved_sets, exclusive_members, entry_member, RadioMember
from ../models/config import default_palette
from ./program import PAD_REFRESH_DEFAULT, MAX_PAD_REFRESH
from ../models/controls import MAX_SWITCH_GROUPS

export parts

type
  LowerError* = object of CatchableError

  Lowering = object
    doc: JsonNode
    gear: OrderedTable[string, JsonNode]
    groups: OrderedTable[string, JsonNode]
    states: seq[JsonNode]          ## the v0.2 state list, gear's first
    bindings: JsonNode
    pages: seq[string]             ## page ids, in order (none: one page)
    ctl: string                    ## the control being lowered ("" outside controls)
    place: string                  ## where steps outside controls are (an option's, a toggle's),
                                   ## for messages ("" : the document's)
    release_extra: seq[JsonNode]   ## release actions the control's press asked for
    hidden: int                    ## counter for states made per control
    palette: Palette               ## the rig's (or the default)
    off_level: int                 ## the rig's off brightness
    hold_ms: int                   ## the rig's hold time (`hold_ms`): "held" without a time
    held: seq[tuple[ms: int, timer: string, body: JsonNode]]  ## the control's held timers
    press_late: int                ## how late the switch's press comes (its double-tap
                                   ## window, `gestures`): held counts from it going down
    timers: OrderedTable[string, JsonNode]  ## the document's `timers`, by id
    sweep: bool                    ## an expression pedal with no range: a knob it moves
                                   ## by the position sweeps the knob's own range
    follow_sync: Table[string, seq[(string, string, string)]]
                                   ## a toggle's memory: states that follow it (their
                                   ## memory, the state for on, for off)
    list_follow: Table[string, seq[(string, Table[string, string])]]
                                   ## a list's memory: states that follow it (their memory,
                                   ## the state for each option it has one for)
    change_steps: Table[string, Table[string, seq[(string, JsonNode)]]]
                                   ## a source's memory: by its option (a toggle's `send_on` /
                                   ## `send_off`), the steps of states following it that run
                                   ## whenever it changes (`every_change`), each with its place
    change_only: HashSet[string]   ## the Pedal's states lists whose states' own steps are
                                   ## the source's (`every_change`): chosen, just the link
    own_channel: int               ## a gear's part's own steps: the gear's channel, which
                                   ## a Send MIDI step without one goes on (0: none)
    kept: Table[string, seq[tuple[gid, pid, kind, mem: string]]]
                                   ## groups a `store` step keeps values in: each part they
                                   ## set (not an action) and the memory its value is kept in
    pads: OrderedTable[string, (string, JsonNode)]
                                   ## pads with a memory (read, or with steps of their
                                   ## own), by memory name: their gear and the pad
    played: HashSet[string]        ## pads the pedal plays (a `pad` control's): "gear/pad"
    one_at_a_time: Table[string, seq[RadioMember]]
                                   ## a member's memory in a group with `exclusive` (one at a
                                   ## time: UNIFIED-CONFIG.md, "Exclusive groups"; a toggle's,
                                   ## a two-state switch's states list's): the group's other
                                   ## members, which its turning on turns off
    radio_states: Table[string, RadioMember]
                                   ## the two-state switches in those groups, by their states
                                   ## list's memory: their lit state (on) and unlit one (off)
    page_low: Table[string, JsonNode]  ## a control its own on each page, each page's lowered
                                   ## ("<slot> @<page>"): what a mirror of that page's copies
    every: JsonNode                ## every control, the standard ones `split` takes out too: what a
                                   ## control the same as one of them finds (CONTROLLERS.md)
    controllers: OrderedTable[string, int]
                                   ## gear the rig plays pads or dials of (CONTROLLERS.md),
                                   ## by id: its number in the program's controllers
    swept: OrderedTable[string, tuple[gid, pid: string, back: bool]]
                                   ## knobs a Sweep step moves, by memory (`lower_sweeps`):
                                   ## whether any sweeps it back too

proc fail(msg: string) {.noreturn.} =
  raise new_exception(LowerError, msg)

# --- colors --------------------------------------------------------------------
# A light's colors are palette numbers at a brightness; the program gets
# "RRGGBB" (full) or "RRGGBB/NN" from the rig's own palette.

proc doc_palette(doc: JsonNode): Palette =
  let xs = doc{"palette"}
  if xs == nil or xs.kind != JArray: return default_palette()
  for x in xs:
    if x.kind == JString: result.colors.add parse_hex(x.get_str)

proc look(p: Palette, color, level: int): string =
  ## Palette color `color` at `level`% as the program writes it.
  if color <= 0 or level <= 0 or not p.valid_index(color): return "000000"
  look_text(p.look(shade(color, level)))

proc rig_off_level(doc: JsonNode): int =
  doc{"display"}{"off_level"}.get_int(DEFAULT_OFF_LEVEL).clamp(0, 100)

# --- names the lowered tree uses ----------------------------------------------

const PAGE_STATE = "pedal.page"
const DEFAULT_HOLD_MS* = 1000 ## the rig's hold time when it doesn't say: a switch's When held,
  ## "held", and holding one to edit its knobs (one hold time for all)

const KIND_WORD = {TOGGLES: "on/off", LISTS: "list", KNOBS: "knob", ACTIONS: "action", PADS: "pad",
                   DIALS: "dial", FADERS: "fader", ENCODERS: "encoder"}.to_table
const PAD_CODE_BASE = -2
  ## A light showing a pad: its color as `pad.pad_code` (-2 - the color),
  ## which the pedal draws in time (FORMAT_VERSION 13).
const PAD_CHANNEL_SPAN = 127 * 128
  ## `scale` (x * span / 127) by this turns a channel (0..15) into its
  ## behavior's part of a pad color (x * 128): there's no multiply.

proc gear_of(l: Lowering, id, where: string): JsonNode =
  if id notin l.gear: fail(where & ": no gear '" & id & "'")
  l.gear[id]

proc part_of(l: Lowering, n: JsonNode, gear_key, kind, where: string): tuple[gid: string, g, p: JsonNode] =
  ## The gear `n[gear_key]` and its part `n["part"]` of this kind.
  let gid = n{gear_key}.get_str("")
  if gid == "": fail(where & ": which gear?")
  let g = l.gear_of(gid, where)
  let pid = n{"part"}.get_str("")
  if pid == "": fail(where & ": gear '" & gid & "', but which of its parts? (`part`)")
  let p = g.find_in(kind, pid)
  if p == nil:
    if gid == PEDAL_ID and pid == PEDAL_PAGE and kind == LISTS:
      fail(where & ": the Pedal's page is only there with two pages or more")
    fail(where & ": gear '" & gid & "' has no " & KIND_WORD[kind] & " '" & pid & "'")
  (gid, g, p)

proc settable(gid: string, p: JsonNode, where: string) =
  ## Steps and groups set anything but the Pedal's read-only parts.
  if p.is_read_only: fail(where & ": the Pedal's '" & p.part_id & "' is only read, never set")

proc pedal_read(gid, pid: string): JsonNode =
  ## A read of one of the Pedal's values the program has of its own (nil
  ## for a memory: the page, the owner's parts).
  if gid == PEDAL_ID and pid in [PEDAL_BRIGHTNESS, PEDAL_BATTERY, PEDAL_POWER, PEDAL_HAS_BATTERY, PEDAL_TUNER,
                                 PEDAL_TEMPO]:
    %*{"pedal": pid}
  else: nil

# --- messages -------------------------------------------------------------------

proc message_node(g: JsonNode, m: JsonNode): JsonNode

proc routed(g: JsonNode, n: JsonNode): JsonNode =
  ## A v0.2 MIDI node: gear sends everywhere (a gear's `output`, from before
  ## FIRMWARE-CHANGES 42, is ignored).
  n

proc message(g: JsonNode, m: JsonNode): JsonNode =
  ## A gear message ({"cc": n, "value": v} …) as a v0.2 MIDI node.
  routed(g, message_node(g, m))

proc check_message*(m: JsonNode) =
  ## A gear message's numbers: its channel 1..16, the rest 0..127 (a program change's
  ## too: program 1 in a manual is often 0 here).
  if m == nil or m.kind != JObject: fail("a MIDI message is an object like {\"cc\": 20, \"value\": 127} (not " & $m & ")")
  for key in ["channel", "cc", "value", "pc", "note", "note_off", "velocity"]:
    let v = m{key}
    if v == nil: continue
    let hi = if key == "channel": 16 else: 127
    let lo = if key == "channel": 1 else: 0
    if v.kind != JInt or v.get_int notin lo .. hi:
      fail("a MIDI message's " & key & " is a number " & $lo & ".." & $hi & " (not " & $v & ")")

proc message_node(g: JsonNode, m: JsonNode): JsonNode =
  check_message(m)
  let ch = m{"channel"}.get_int(g{"channel"}.get_int(1))
  if m{"cc"} != nil:
    %*{"type": "cc", "channel": ch, "cc": m["cc"].get_int, "value": m{"value"}.get_int(127)}
  elif m{"pc"} != nil:
    %*{"type": "pc", "channel": ch, "program": m["pc"].get_int}
  elif m{"note"} != nil:
    %*{"type": "note", "channel": ch, "note": m["note"].get_int, "velocity": m{"velocity"}.get_int(127)}
  elif m{"note_off"} != nil:
    %*{"type": "note", "channel": ch, "note": m["note_off"].get_int, "velocity": 0}
  else:
    fail("a message needs cc, pc, note or note_off: " & $m)

proc sends(g: JsonNode, ms: JsonNode): seq[JsonNode] =
  for m in ms.get_elems: result.add %*{"op": "send", "midi": message(g, m)}

proc option_sends(g, list, o: JsonNode): seq[JsonNode] =
  ## What choosing an option sends itself (`option_steps` adds its steps).
  let how = list{"send"}
  if o{"value"} != nil and how != nil:
    let ch = g{"channel"}.get_int(1)
    if how.kind == JString and how.get_str == "pc":
      result.add %*{"op": "send", "midi": routed(g, %*{"type": "pc", "channel": ch, "program": o["value"].get_int})}
    elif how.kind == JObject and how{"cc"} != nil:
      result.add %*{"op": "send", "midi": routed(g, %*{"type": "cc", "channel": ch, "cc": how["cc"].get_int,
                                                      "value": o["value"].get_int})}
  result.add sends(g, o{"send"})

proc knob_message(g, k: JsonNode, value: JsonNode): JsonNode =
  ## A knob's CC (on its own channel, if it has one) with this value.
  var m = message(g, %*{"cc": k["cc"].get_int, "channel": k{"channel"}.get_int(g{"channel"}.get_int(1))})
  m["value"] = value
  m

# --- expressions ----------------------------------------------------------------

proc lower_expr(l: var Lowering, n: JsonNode): JsonNode

proc held_timer(l: var Lowering, ms: int): string =
  ## The timer the control's press starts for `ms`: a held list's, or one
  ## of its own that does nothing (for "held at least" alone).
  if ms < 0: fail(l.ctl & ": a hold can't be negative")
  for h in l.held:
    if h.ms == ms: return h.timer
  result = l.ctl & ".held." & $l.held.len
  l.held.add (ms, result, new_jarray())

proc group_setting(l: Lowering, group, gid, pid: string): tuple[g, p: JsonNode, kind: string] =
  ## A group's setting of a part: the gear, the part and its kind.
  let g = l.gear_of(gid, "group '" & group & "'")
  let kind = g.part_kind(pid)
  if kind == "":
    if gid == PEDAL_ID and pid == PEDAL_PAGE: fail("group '" & group & "': the Pedal's page is only there with two pages or more")
    fail("group '" & group & "': gear '" & gid & "' has no part '" & pid & "'")
  let p = g.find_part(pid)
  settable(gid, p, "group '" & group & "'")
  (g, p, kind)

proc list_state(gid, lid: string): string

proc current(gid, pid, kind: string): JsonNode =
  ## A read of a part's value now (a toggle's, a list's option, a knob's).
  let r = pedal_read(gid, pid)
  if r != nil: r
  elif kind == LISTS: %*{"get": list_state(gid, pid)}
  else: %*{"get": memory_name(gid, pid)}

proc group_cond(l: var Lowering, id: string): JsonNode =
  ## True while the rig is as the group says.
  if id notin l.groups: fail("no group '" & id & "'")
  var parts = new_jarray()
  for gid, s in l.groups[id]{"sets"}.get_fields:
    for pid, v in s.get_fields:
      let (_, _, kind) = l.group_setting(id, gid, pid)
      let m = pedal_read(gid, pid)
      let r = if m != nil: m else: %*{"get": memory_name(gid, pid)}
      case kind
      of TOGGLES: parts.add %*{"eq": [r, v.get_bool]}
      of LISTS: parts.add %*{"eq": [r, v.get_str]}
      of KNOBS: parts.add %*{"eq": [r, v.get_int]}
      else: discard                                   # an action: nothing to match
  if id in l.kept:                                    # its values kept: the ones last stored
    parts = new_jarray()
    for x in l.kept[id]: parts.add %*{"eq": [current(x.gid, x.pid, x.kind), {"get": x.mem}]}
  if parts.len == 0: return %false
  if parts.len == 1: return parts[0]
  %*{"and": parts}

proc lower_expr(l: var Lowering, n: JsonNode): JsonNode =
  if n == nil: return nil
  case n.kind
  of JObject:
    for (key, kind) in [("on", TOGGLES), ("option", LISTS), ("knob", KNOBS)]:
      if n.len == 2 and n{key} != nil and n[key].kind == JString and n{"part"} != nil:
        let (gid, _, p) = l.part_of(n, key, kind, "a {\"" & key & "\"} read")
        let pr = pedal_read(gid, p.part_id)
        return (if pr != nil: pr else: %*{"get": memory_name(gid, p.part_id)})
      if n.len == 1 and n{key} != nil and n[key].kind == JString:
        fail("a {\"" & key & "\"} read of gear '" & n[key].get_str & "' needs which part (`part`)")
    if n.len == 2 and n{"pad"} != nil and n["pad"].kind == JString and n{"part"} != nil:
      # a pad's color number, 0..127 (0: dark), whatever way it shows
      let (gid, _, p) = l.part_of(n, "pad", PADS, "a {\"pad\"} read")
      return %*{"mod": [{"get": memory_name(gid, p.part_id)}, 128]}
    if n.len == 1 and n{"get"} != nil:
      fail("reading a memory with `get` is gone: a memory is a Memory's part")
    if n.len == 1 and n{"group"} != nil and n["group"].kind == JString:
      return l.group_cond(n["group"].get_str)
    if n.len == 1 and n{"pedal"} != nil:
      fail("{\"pedal\": ...} is gone: read the Pedal's part ({\"knob\" | \"on\": \"pedal\", \"part\": ...})")
    if n.len == 1 and n{"held"} != nil:
      # the switch has been held at least this long (true: the rig's hold time)
      if l.ctl == "": fail("{\"held\"} is only for a switch's own steps")
      let ms = if n["held"].kind == JInt: n["held"].get_int else: l.hold_ms
      return %*{"not": {"timer": l.held_timer(ms), "prop": "running"}}
    result = new_jobject()
    for k, v in n.pairs: result[k] = l.lower_expr(v)
  of JArray:
    result = new_jarray()
    for v in n: result.add l.lower_expr(v)
  else:
    result = n

proc shade_text(l: Lowering, n: JsonNode, color, level: int): string =
  ## A color as a light writes it, as the program's: a palette number (full
  ## brightness), "off", or {"color", "level"} (each defaulting to `color`
  ## and `level`); nothing at all: `color` at `level`.
  if n == nil: return l.palette.look(color, level)
  case n.kind
  of JInt: l.palette.look(n.get_int, FULL_LEVEL)
  of JString:
    if n.get_str == "off": "000000" else: fail("unknown color '" & n.get_str & "'")
  of JObject: l.palette.look(n{"color"}.get_int(color), n{"level"}.get_int(level))
  else: fail("a color is a palette number, \"off\" or {color, level}")

proc palette_pick(l: var Lowering, n: JsonNode): JsonNode =
  ## {"palette": x}: palette color x (1 is the first), wrapping round the
  ## palette, at full brightness: a color from a number (a note, a memory).
  var xs = new_jarray()
  for k in 1 .. l.palette.count: xs.add %l.palette.look(k, FULL_LEVEL)
  if xs.len == 0: xs.add %"000000"
  %*{"pick": {"sub": [l.lower_expr(n), 1]}, "from": xs}

# --- actions --------------------------------------------------------------------

proc lower_actions(l: var Lowering, acts: JsonNode): JsonNode

proc hidden_state(l: var Lowering, what: string, decl: JsonNode): string =
  inc l.hidden
  result = (if l.ctl != "": l.ctl else: "doc") & "." & what & "." & $l.hidden
  decl["id"] = %result
  l.states.add decl

proc has_cc(t: JsonNode): bool = t != nil and t{"cc"} != nil

proc middle*(lo, hi: int): int = (lo + hi + 1) div 2
  ## Where the encoder starts on a knob the pedal doesn't know: 64 on 0..127.

proc turn_only(l: Lowering, gid, pid: string, on: JsonNode): seq[JsonNode] =
  let m = memory_name(gid, pid)
  if m notin l.bindings: @[%*{"op": "set", "target": m, "value": on}]
  else: @[%*{"op": "effect", "ref": m, "on": on}]

proc others_off(l: Lowering, m: string, cond: JsonNode = nil): seq[JsonNode] =
  ## In a group one at a time: if the member `m` is on now (or `cond` holds:
  ## it's about to be), the group's others that are on go off (their off
  ## messages, their own steps; a two-state switch its unlit state, chosen, its
  ## steps running, as a toggle's own steps do). Before its own on goes, as the
  ## pedal's records do: the gear never has two of them on.
  var offs: seq[JsonNode]
  for x in l.one_at_a_time.get_or_default(m):
    let m2 = memory_name(x.gear, x.part)
    if x.on == "": offs.add %*{"op": "if", "cond": {"get": m2}, "then": l.turn_only(x.gear, x.part, %false)}
    else: offs.add %*{"op": "if", "cond": {"eq": [{"get": m2}, x.on]},
                      "then": [{"op": "choose", "target": m2, "value": x.off}]}
  if offs.len > 0:
    let c = if cond != nil: cond else: %*{"get": m}
    if c == %true: result.add offs
    else: result.add %*{"op": "if", "cond": c, "then": offs}

proc turn(l: Lowering, gid, pid: string, on: JsonNode): seq[JsonNode] =
  ## Turn a toggle on or off: its binding sends its CC (with the on/off
  ## value, if it has one) and its own messages, runs its own steps, and
  ## remembers it (`lower_gear`); the Pedal's, without steps, is only
  ## remembered. The Pedal's tuner opens and closes the tuner (TUNER.md).
  ## In a group one at a time: turned on, the others go off; turned off, only
  ## if it's on (one its group turned off meanwhile sends nothing more).
  if gid == PEDAL_ID and pid == PEDAL_TUNER: return @[%*{"op": "set_tuner", "value": on}]
  let m = memory_name(gid, pid)
  if m notin l.one_at_a_time: return l.turn_only(gid, pid, on)
  if on == %false: return @[%*{"op": "if", "cond": {"get": m}, "then": l.turn_only(gid, pid, on)}]
  result = l.others_off(m, on)
  result.add l.turn_only(gid, pid, on)

proc toggle_part(l: Lowering, gid, pid: string): seq[JsonNode] =
  if gid == PEDAL_ID and pid == PEDAL_TUNER:
    return @[%*{"op": "set_tuner", "value": {"not": {"pedal": PEDAL_TUNER}}}]
  let m = memory_name(gid, pid)
  result.add %*{"op": "toggle", "target": m}
  result.add l.others_off(m)
  if m in l.bindings: result.add l.turn_only(gid, pid, %*{"get": m})

proc list_state(gid, lid: string): string =
  if is_builtin_part(gid, lid): PAGE_STATE else: memory_name(gid, lid)

proc pick_literal(l: var Lowering, gid, lid: string, oid: string, where: string, send = true): seq[JsonNode] =
  ## Choose an option: the list takes it, and its chosen steps run (what it
  ## sends, the toggles it turns on), even if it was already chosen. `send`
  ## false: the pedal only remembers it (the gear changed by itself, or a
  ## reset that shouldn't reach the rig): nothing runs.
  let g = l.gear_of(gid, where)
  let list = g.find_in(LISTS, lid)
  if list == nil: fail(where & ": gear '" & gid & "' has no list '" & lid & "'")
  let o = list.find_option(oid)
  if o == nil:
    if is_builtin_part(gid, lid): fail(where & ": no page '" & oid & "'")
    fail(where & ": gear '" & gid & "' has no option '" & oid & "' in '" & lid & "'")
  let m = list_state(gid, lid)
  result = @[%*{"op": (if send: "choose" else: "set"), "target": m, "value": oid}]
  let r = l.radio_states.get_or_default(m)
  if send and r.gear != "" and oid == r.off:     # (a radio group's switch turned off: only if it's on, as a toggle)
    result = @[%*{"op": "if", "cond": {"eq": [{"get": m}, r.on]}, "then": result}]

proc pick_expr(l: var Lowering, gid, lid: string, value: JsonNode, where: string, send = true): seq[JsonNode] =
  ## Choose the option a value names (another list's, by its id): as `pick_literal`.
  let g = l.gear_of(gid, where)
  let list = g.find_in(LISTS, lid)
  if list == nil: fail(where & ": gear '" & gid & "' has no list '" & lid & "'")
  @[%*{"op": (if send: "choose" else: "set"), "target": list_state(gid, lid), "value": value}]

proc step_option(l: var Lowering, gid, lid: string, by: int, where: string): seq[JsonNode] =
  ## next / prev: whichever option is current, choose its neighbor (wrapping).
  let g = l.gear_of(gid, where)
  let ids = g.find_in(LISTS, lid).option_ids
  if ids.len == 0: fail(where & ": gear '" & gid & "' has no options in '" & lid & "'")
  @[%*{"op": "choose", "target": list_state(gid, lid), "by": by}]

proc option_steps(l: var Lowering, gid: string, list, o: JsonNode): seq[JsonNode] =
  ## What choosing option `o` does, however it's chosen (its chosen steps,
  ## stored once with the list's memory): what it sends, then its steps.
  let g = l.gear[gid]
  result.add option_sends(g, list, o)
  if o{"do"} != nil:
    l.place = "gear '" & gid & "': option '" & o{"id"}.get_str & "' when chosen"
    l.own_channel = g{"channel"}.get_int(0)
    for x in l.lower_actions(o["do"]): result.add x
    l.place = ""
    l.own_channel = 0

proc do_action(l: var Lowering, gid, aid: string, where: string, track_release: bool): seq[JsonNode] =
  let g = l.gear_of(gid, where)
  let a = g.find_in(ACTIONS, aid)
  if a == nil: fail(where & ": gear '" & gid & "' has no action '" & aid & "'")
  result = sends(g, a{"send"})
  if a{"release"} != nil and a["release"].len > 0:
    if track_release and l.ctl != "":
      # The release belongs to the control that did the action, and only to
      # a press that did it (a press may take another branch).
      let s = l.hidden_state("did_" & gid & "_" & aid, %*{"type": "bool", "default": false})
      result.add %*{"op": "set", "target": s, "value": true}
      var then = sends(g, a["release"])
      then.add %*{"op": "set", "target": s, "value": false}
      l.release_extra.add %*{"op": "if", "cond": {"get": s}, "then": then}
    else:
      result.add sends(g, a["release"])

proc press_pad(l: var Lowering, gid: string, p: JsonNode, where: string): seq[JsonNode] =
  ## Press a pad: Note On (127) on its note, on its gear's channel; Note Off
  ## when the control that pressed it is let go (only if this press did it),
  ## or at once outside a control (an event's steps, a timer's).
  let g = l.gear_of(gid, where)
  if gid & "/" & p.part_id in l.played:
    fail(where & ": pad '" & p.part_id & "' is one you play (a `pad` control): the pedal lights it, it doesn't press it")
  let n = p.pad_note
  let ch = g.pad_channel
  result = sends(g, %*[{"note": n, "velocity": 127, "channel": ch}])
  let off = sends(g, %*[{"note_off": n, "channel": ch}])
  if l.ctl != "":
    let s = l.hidden_state("did_" & gid & "_" & p.part_id, %*{"type": "bool", "default": false})
    result.add %*{"op": "set", "target": s, "value": true}
    var then = off
    then.add %*{"op": "set", "target": s, "value": false}
    l.release_extra.add %*{"op": "if", "cond": {"get": s}, "then": then}
  else:
    result.add off

proc pad_light(l: var Lowering, n: JsonNode, where: string): JsonNode =
  ## A light showing a pad's color: its code (`PAD_CODE_BASE` - the color),
  ## pulsing or blinking as the computer said, drawn in time by the pedal.
  if n.len != 2 or n{"part"} == nil: fail(where & ": a pad's light is {\"pad\": gear, \"part\": pad}")
  let (gid, _, p) = l.part_of(n, "pad", PADS, where)
  %*{"sub": [PAD_CODE_BASE, {"get": memory_name(gid, p.part_id)}]}

const
  SWEEP_TICK = 10          ## a sweep's knob moved at most this often (ms): sent when its value changes

proc sweep_name(m, what: string): string = m & ".sweep" & what
  ## A swept knob's own memories and timer ("wah.pos.sweep", "wah.pos.sweep_t" ...): a
  ## document's timer has no '.' in its id, nor a part, so none is the rig's.

proc set_knob(l: Lowering, gid: string, k: JsonNode, value: JsonNode, sweeping = false): seq[JsonNode] =
  ## A knob takes a value, within its range, and gear sends it (a number, a
  ## knob with no CC or the Pedal's, is only remembered; its memory's range
  ## keeps it inside). The Pedal's brightness is the pedal's, for now (§6a); its tempo
  ## the rig's (`set_tempo`).
  ## A knob a Sweep moves stops sweeping when anything else sets it (its pedal moved).
  let g = l.gear[gid]
  if is_builtin_part(gid, k.part_id):
    return @[%*{"op": (if k.part_id == PEDAL_TEMPO: "set_tempo" else: "set_brightness"), "value": value}]
  let m = memory_name(gid, k.part_id)
  if m in l.swept and not sweeping: result.add %*{"op": "cancel", "timer": sweep_name(m, "")}
  result.add %*{"op": "set", "target": m, "value": value}
  if g.is_number(k): return
  if k.ranged:
    result.add %*{"op": "if", "cond": {"lt": [{"get": m}, k.knob_lo]}, "then": [{"op": "set", "target": m, "value": k.knob_lo}]}
    result.add %*{"op": "if", "cond": {"gt": [{"get": m}, k.knob_hi]}, "then": [{"op": "set", "target": m, "value": k.knob_hi}]}
  if k{"cc"} != nil: result.add %*{"op": "send", "midi": knob_message(g, k, %*{"get": m})}

proc apply_group(l: var Lowering, id: string, where: string): seq[JsonNode] =
  ## Everything the group lists is sent, even what's already so (gear can
  ## drift from what the pedal remembers). The Pedal's parts are set. A
  ## group a `store` keeps values in sets those (as written till stored).
  if id notin l.groups: fail(where & ": no group '" & id & "'")
  if id in l.kept:
    for pass in [LISTS, TOGGLES, KNOBS]:
      for x in l.kept[id]:
        if x.kind != pass: continue
        let v = %*{"get": x.mem}
        case x.kind
        of LISTS: result.add l.pick_expr(x.gid, x.pid, v, where)
        of TOGGLES: result.add l.turn(x.gid, x.pid, v)
        else:
          let p = l.gear[x.gid].find_part(x.pid)
          if l.gear[x.gid].is_number(p) or is_builtin_part(x.gid, x.pid): result.add l.set_knob(x.gid, p, v)
          else:                                       # (stored before the knob was known: left alone)
            result.add %*{"op": "if", "cond": {"ge": [v, 0]}, "then": l.set_knob(x.gid, p, v)}
    for gid, s in l.groups[id]{"sets"}.get_fields:   # its actions, as written
      for pid, v in s.get_fields:
        let (_, _, kind) = l.group_setting(id, gid, pid)
        if kind == ACTIONS and v.get_bool(false): result.add l.do_action(gid, pid, where, false)
    return
  for gid, s in l.groups[id]{"sets"}.get_fields:
    # lists first: an option's steps settle before the group's own on/offs
    for pass in [LISTS, TOGGLES, KNOBS, ACTIONS]:
      for pid, v in s.get_fields:
        let (_, p, kind) = l.group_setting(id, gid, pid)
        if kind != pass: continue
        case kind
        of LISTS: result.add l.pick_literal(gid, pid, v.get_str, where)
        of TOGGLES: result.add l.turn(gid, pid, v)
        of KNOBS:
          if v.kind != JInt or v.get_int notin p.knob_lo .. p.knob_hi:
            fail("group '" & id & "': " & gid & "." & pid & " is " & $p.knob_lo & ".." & $p.knob_hi)
          result.add l.set_knob(gid, p, v)
        else:
          if v.get_bool(false): result.add l.do_action(gid, pid, where, false)

proc clear_group(l: var Lowering, id: string, where: string): seq[JsonNode] =
  ## The toggles the group turns on, turned off (the Pedal's yes set back to no); a switch's own
  ## two states (one lit, one not: `entry_member`) it sets lit, back to unlit if it's lit (that
  ## state's steps running, as a radio group turns it off).
  if id notin l.groups: fail(where & ": no group '" & id & "'")
  proc unlit(l: Lowering, gid, pid: string, stored: JsonNode): seq[JsonNode] =
    let x = l.doc.entry_member(gid, pid)
    if x.on == "" or x.gear != gid or x.part != pid: return
    let m = memory_name(gid, pid)
    let lit = %*{"eq": [{"get": m}, x.on]}
    @[%*{"op": "if", "cond": (if stored == nil: lit else: %*{"and": [stored, lit]}),
         "then": [{"op": "choose", "target": m, "value": x.off}]}]
  if id in l.kept:                                    # the ones it turns on as last stored
    for x in l.kept[id]:
      if x.kind == TOGGLES: result.add %*{"op": "if", "cond": {"get": x.mem}, "then": l.turn(x.gid, x.pid, %false)}
      elif x.kind == LISTS:
        let on = l.doc.entry_member(x.gid, x.pid).on
        if on != "": result.add l.unlit(x.gid, x.pid, %*{"eq": [{"get": x.mem}, on]})
    return
  for gid, s in l.groups[id]{"sets"}.get_fields:
    for pid, v in s.get_fields:
      let (_, _, kind) = l.group_setting(id, gid, pid)
      if kind == TOGGLES and v.get_bool(false): result.add l.turn(gid, pid, %false)
      elif kind == LISTS and v.kind == JString and v.get_str == l.doc.entry_member(gid, pid).on:
        result.add l.unlit(gid, pid, nil)

proc store_group(l: var Lowering, id: string, where: string): seq[JsonNode] =
  ## What the parts the group sets are now becomes what it sets (kept with
  ## the rig's state on the pedal); nothing is sent.
  if id notin l.groups: fail(where & ": no group '" & id & "'")
  for x in l.kept.get_or_default(id):
    result.add %*{"op": "set", "target": x.mem, "value": current(x.gid, x.pid, x.kind)}

proc lower_action(l: var Lowering, a: JsonNode): seq[JsonNode] =
  let op = a{"op"}.get_str
  let where = (if l.ctl != "": l.ctl elif l.place != "": l.place else: "document") & ": " & op
  if a{"target"} != nil:
    fail(where & ": memories set by `target` are gone: a memory is the Pedal's part (`gear`, `part`)")
  case op
  of "turn":
    let (gid, _, p) = l.part_of(a, "gear", TOGGLES, where)
    settable(gid, p, where)
    result.add l.turn(gid, p.part_id, l.lower_expr(a["on"]))
  of "toggle":
    let (gid, _, p) = l.part_of(a, "gear", TOGGLES, where)
    settable(gid, p, where)
    result.add l.toggle_part(gid, p.part_id)
  of "pick":
    let (gid, _, p) = l.part_of(a, "gear", LISTS, where)
    let v = a["option"]
    let send = a{"send"}.get_bool(true)
    if v.kind == JString: result.add l.pick_literal(gid, p.part_id, v.get_str, where, send)
    else: result.add l.pick_expr(gid, p.part_id, l.lower_expr(v), where, send)
  of "next", "prev":
    let (gid, _, p) = l.part_of(a, "gear", LISTS, where)
    result.add l.step_option(gid, p.part_id, (if op == "next": 1 else: -1), where)
  of "knob":
    let (gid, _, k) = l.part_of(a, "gear", KNOBS, where)
    settable(gid, k, where)
    var v = a["value"]
    let moved = v == %*{"input": "position"} or (v.kind == JObject and v{"scale"}{0} == %*{"input": "position"})
    if l.sweep and v == %*{"input": "position"} and k.ranged:
      v = %*{"scale": [v, k.knob_lo, k.knob_hi]}   # heel to toe over the knob's own range
    let x = l.lower_expr(v)
    if moved and not is_builtin_part(gid, k.part_id) and not l.gear[gid].is_number(k):
      # A pedal moved: sent only when what it sends changes (as a standard pedal's); a
      # sweep of the knob stops however it moved
      let m = memory_name(gid, k.part_id)
      if m in l.swept: result.add %*{"op": "cancel", "timer": sweep_name(m, "")}
      result.add %*{"op": "if", "cond": {"not": {"eq": [{"get": m}, x]}},
                    "then": l.set_knob(gid, k, x, sweeping = true)}
    else: result.add l.set_knob(gid, k, x)
  of "sweep":
    # From where it is to `to` over `ms` (and back again over as long): the knob's own
    # memories and timer (`lower_sweeps`), its value part way sent as it changes.
    let (gid, g, k) = l.part_of(a, "gear", KNOBS, where)
    settable(gid, k, where)
    if is_builtin_part(gid, k.part_id) or g.is_number(k) or k{"cc"} == nil:
      fail(where & ": a sweep moves a gear's knob that sends a CC")
    let ms = a{"ms"}
    if ms == nil or ms.kind != JInt or ms.get_int notin 1 .. SWEEP_MS_MAX:
      fail(where & ": a sweep takes 1 to " & $SWEEP_MS_MAX & " ms (`ms`)")
    if a{"to"} == nil: fail(where & ": a sweep goes to a value (`to`)")
    if a{"back"} != nil and a["back"].kind != JBool: fail(where & ": `back` is true or false")
    let m = memory_name(gid, k.part_id)
    let back = a{"back"}.get_bool(false)
    result.add %*{"op": "set", "target": sweep_name(m, "_from"), "value": {"get": m}}   # (not known yet: its lowest)
    result.add %*{"op": "set", "target": sweep_name(m, "_to"), "value": l.lower_expr(a["to"])}
    result.add %*{"op": "set", "target": sweep_name(m, "_ms"), "value": ms.get_int}
    result.add %*{"op": "set", "target": sweep_name(m, "_t"), "value": 0}
    if l.swept[m].back:
      result.add %*{"op": "set", "target": sweep_name(m, "_back"), "value": back}
      result.add %*{"op": "set", "target": sweep_name(m, "_return"), "value": false}
    result.add %*{"op": "after", "timer": sweep_name(m, ""), "ms": min(SWEEP_TICK, ms.get_int)}
  of "trigger":
    let (gid, _, p) = l.part_of(a, "gear", ACTIONS, where)
    result.add l.do_action(gid, p.part_id, where, true)
  of "press":
    let (gid, _, p) = l.part_of(a, "gear", PADS, where)
    result.add l.press_pad(gid, p, where)
  of "apply", "clear", "store":
    let gr = a{"group"}
    if op == "store" and gr == nil:
      fail(where & ": snapshots are gone: `store` keeps the parts a group sets in the group ({\"op\": \"store\", \"group\": id}), and `apply` sets them")
    if gr != nil and gr.kind == JObject:
      # the group a list's option names: whichever is chosen when it runs
      let (gid, _, li) = l.part_of(gr, "option", LISTS, where)
      var cases = new_jobject()
      for o in li.options:
        let id = o{"group"}.get_str("")
        if id == "": continue
        cases[o["id"].get_str] = %(if op == "apply": l.apply_group(id, where)
                                   elif op == "store": l.store_group(id, where) else: l.clear_group(id, where))
      if cases.len > 0:
        result.add %*{"op": "match", "value": {"get": list_state(gid, li.part_id)}, "cases": cases}
    elif op == "apply": result.add l.apply_group(gr.get_str, where)
    elif op == "store": result.add l.store_group(gr.get_str, where)
    else: result.add l.clear_group(gr.get_str, where)
  of "if":
    var x = %*{"op": "if", "cond": l.lower_expr(a["cond"]), "then": l.lower_actions(a["then"])}
    if a{"else"} != nil: x["else"] = l.lower_actions(a["else"])
    result.add x
  of "match":
    fail(where & ": Depending on (`match`) is gone: an If with an Else if per option does it")
  of "after":
    var x = a.copy
    x["do"] = l.lower_actions(a["do"])
    result.add x
  of "light":
    # {"switch": n, "color": c, "level"?: l}: light a switch so, above its
    # own light, until a clear_lights or a restart
    if a{"switch"} == nil: fail(where & ": which switch?")
    let c = a{"color"}
    var col: JsonNode
    if c == nil: fail(where & ": which color?")
    elif c.kind == JInt: col = %l.palette.look(c.get_int, FULL_LEVEL)
    elif c.kind == JString and c.get_str == "off": col = %"000000"
    elif c.kind == JObject and c{"palette"} != nil: col = l.palette_pick(c["palette"])
    else: fail(where & ": a color is a palette number, \"off\" or {\"palette\": number}")
    var x = %*{"op": "set_light", "switch": l.lower_expr(a["switch"]), "color": col,
               "level": (if a{"level"} != nil: l.lower_expr(a["level"]) else: %FULL_LEVEL)}
    result.add x
  of "tap_tempo":
    # a tap: the rig's tempo from the time between taps (UNIFIED-CONFIG.md, "Tempo")
    if a.len > 1: fail(where & ": Tap tempo takes nothing more")
    result.add %*{"op": "tap_tempo"}
  of "transport":
    # MIDI Start / Continue / Stop: real-time, no channel, everywhere
    let m = a{"message"}.get_str("")
    if m notin ["start", "continue", "stop"]:
      fail(where & ": a transport step sends \"start\", \"continue\" or \"stop\" (`message`)")
    result.add %*{"op": "transport", "message": m}
  of "clear_lights":
    var x = %*{"op": "clear_lights"}
    if a{"switch"} != nil: x["switch"] = l.lower_expr(a["switch"])
    result.add x
  of "start":
    # start (or restart) one of the document's timers
    let id = a{"timer"}.get_str
    if id notin l.timers: fail(where & ": no timer '" & id & "'")
    let ms = if a{"ms"} != nil: a["ms"] else: l.timers[id]{"ms"}
    if ms == nil or ms.kind != JInt: fail(where & ": timer '" & id & "' needs ms")
    result.add %*{"op": "after", "timer": id, "ms": ms}
  of "stop":
    let id = a{"timer"}.get_str
    if id notin l.timers: fail(where & ": no timer '" & id & "'")
    result.add %*{"op": "cancel", "timer": id}
  of "send":
    let ms = a{"midi"}
    if ms != nil and ms.kind == JArray:
      # Send MIDI: messages as gear's, on the step's channel (in a gear's
      # part's own steps, the gear's when it says none)
      let ch = a{"channel"}.get_int(l.own_channel)
      if ch notin 1 .. 16: fail(where & ": Send MIDI needs a channel (only a gear's own steps go on its channel)")
      if ms.len == 0: fail(where & ": Send MIDI sends nothing")
      for m in ms:
        if m.kind != JObject or m{"channel"} != nil: fail(where & ": a Send MIDI message is cc, pc, note or note_off (the step has the channel)")
      result.add sends(%*{"channel": ch}, ms)
    else:
      result.add a.copy                 # a raw v0.2 message (the compiler's own use)
  of "recall":
    fail(where & ": snapshots are gone: `apply` a group sets what `store` kept in it")
  of "cancel":
    var x = a.copy
    for k in ["value", "slot"]:
      if x{k} != nil: x[k] = l.lower_expr(x[k])
    result.add x
  else:
    fail(where & ": unknown action")

proc lower_actions(l: var Lowering, acts: JsonNode): JsonNode =
  result = new_jarray()
  for a in acts.get_elems:
    for x in l.lower_action(a): result.add x

# --- controls -------------------------------------------------------------------

proc control_id(c: JsonNode): string =
  if c{"id"} != nil: return c["id"].get_str
  case c["kind"].get_str
  of "switch": "sw" & $c["index"].get_int
  of "expression": "exp" & $c["index"].get_int
  of "encoder": (if c.is_lab_encoder: dial_control_id(c) else: "enc")
  of "pad": pad_control_id(c)
  of "dial", "fader": dial_control_id(c)
  else: fail("unknown control kind '" & c["kind"].get_str & "'")

proc when_look(l: var Lowering, when_expr, x: JsonNode, id: string): JsonNode =
  ## On while `when_expr`: `x`'s color at its `level` (full), else as its
  ## `off` says (the same color at the rig's off brightness).
  if x{"off"} != nil and x["off"].kind == JInt:
    fail(id & ": a light's off is \"off\" or {color, level}, not a number")
  let color = x{"color"}.get_int(0)
  let lit = l.palette.look(color, x{"level"}.get_int(FULL_LEVEL))
  let off = l.shade_text(x{"off"}, color, l.off_level)
  %*{"cond": [{"when": when_expr, "then": lit}], "else": off}

proc lower_light(l: var Lowering, c, light: JsonNode, id: string): (JsonNode, JsonNode) =
  ## The light as a v0.2 color expression, and a label expression if it has labels.
  if light.kind == JInt or light.kind == JString:   # always this color (or "off")
    return (%l.shade_text(light, 0, FULL_LEVEL), nil)
  if light.kind != JObject: fail(id & ": a light is a color or an object")
  if light{"while"}.get_str == "down":
    return (l.when_look(%*{"ctl": id, "prop": "down"}, light, id), nil)
  if light{"when"} != nil:
    var x = l.when_look(l.lower_expr(light["when"]), light, id)
    for e in light{"elif"}.get_elems:          # Else if: each its own color, in turn; else off
      if e.kind != JObject or e{"when"} == nil: fail(id & ": each of a light's elif has a when")
      x["cond"].add %*{"when": l.lower_expr(e["when"]), "then": l.shade_text(e, 0, FULL_LEVEL)}
    return (x, nil)
  if light{"by"} != nil:
    let (gid, _, list) = l.part_of(light["by"], "option", LISTS, id & "/light")
    let m = memory_name(gid, list.part_id)
    var cs = new_jobject()
    for k, v in light{"colors"}.get_fields:    # a color, lit while a condition holds, a pad's
      cs[k] = if v.kind == JObject and v{"when"} != nil: l.when_look(l.lower_expr(v["when"]), v, id)
              elif v.kind == JObject and v{"pad"} != nil: l.pad_light(v, id & "/light")
              else: %l.shade_text(v, 0, FULL_LEVEL)
    let other = if light{"else"} == nil: %"000000" else: %l.shade_text(light["else"], 0, FULL_LEVEL)
    var col = %*{"match": {"get": m}, "cases": cs, "else": other}
    var lab: JsonNode = nil
    if light{"labels"} != nil:
      var ls = new_jobject()
      for k, v in light["labels"].pairs: ls[k] = v
      lab = %*{"match": {"get": m}, "cases": ls, "else": ""}
    return (col, lab)
  if light{"pad"} != nil:
    return (l.pad_light(light, id & "/light"), nil)
  if light{"color"} != nil:                  # always this color, at its level
    return (%l.shade_text(light, 0, FULL_LEVEL), nil)
  fail(id & ": a light needs when, by, while, pad or a color")

proc states_light(l: Lowering, c: JsonNode): JsonNode =
  ## A switch's light from its states' colors: each state's color while
  ## it's the current one (`dim`: at the rig's off brightness); nil when
  ## none has a color.
  var cs = new_jobject()
  var any = false
  for x in c["states"]:
    let col = x{"color"}.get_int(0)
    if col <= 0:
      cs[x["id"].get_str] = %"off"
      continue
    any = true
    let lv = if x{"dim"}.get_bool(false): l.off_level else: x{"level"}.get_int(FULL_LEVEL)
    cs[x["id"].get_str] = (if lv == FULL_LEVEL: %col else: %*{"color": col, "level": lv})
  if not any: return nil
  %*{"by": {"option": PEDAL_ID, "part": states_list_id(c)}, "colors": cs}

const SAME_MAX_SWITCH = 16   ## a footswitch a control can be the same as: 1..this (the board's)
const SAME_MAX_JACK = 2      ## ...an expression jack

proc jack_is_switch(every: JsonNode, j: int): bool =
  ## Expression jack j is set up as a switch (pressed, let go), not a pedal
  ## that's rocked: its control (any page's) has press or states and no change.
  for x in every.get_elems:
    if x{"kind"}.get_str == "expression" and x{"index"}.get_int(0) == j:
      if x{"on"}{"change"} != nil: return false
      if x{"on"}{"press"} != nil or x{"on"}{"release"} != nil or x.has_states: result = true

proc dial_number(l: Lowering, t: JsonNode, page = ""): int =
  ## The controller's knob, fader or encoder `t` names ({"kind", "gear", "part"}): its
  ## number among the rig's (`lower_dials`, in the document's order), its one on `page`
  ## when it's its own on each (else the first); -1: none.
  var n = 0
  result = -1
  for x in l.doc{"controls"}.get_elems:
    if not x.is_dial_control: continue
    if x{"kind"}.get_str == t{"kind"}.get_str and x{"gear"}.get_str == t{"gear"}.get_str and
       x{"part"}.get_str == t{"part"}.get_str:
      if page == "" or x{"page"} == nil or x["page"].get_str == page: return n
    inc n

proc names(t, x: JsonNode): bool =
  ## `same_as` `t` names control `x` (any page's).
  let k = x{"kind"}.get_str
  case t{"kind"}.get_str
  of "switch", "expression": k == t{"kind"}.get_str and x{"index"}.get_int(0) == t{"index"}.get_int(0)
  of "encoder":
    if t{"gear"} == nil: k == "encoder" and not x.is_lab_encoder
    else: x.is_lab_encoder and x{"gear"}.get_str == t{"gear"}.get_str and x{"part"}.get_str == t{"part"}.get_str
  else: k == t{"kind"}.get_str and x{"gear"}.get_str == t{"gear"}.get_str and x{"part"}.get_str == t{"part"}.get_str

proc same_target(l: Lowering, c: JsonNode, id: string): JsonNode =
  ## What a control's `same_as` names, checked (CONTROLLERS.md, "Mirroring"): another of
  ## its shape (pressed: a footswitch, a pad, a jack set up as a switch; turned: a jack
  ## that's rocked, a controller's knob, fader or encoder; the pedal's encoder, only by a
  ## controller's), not itself mirroring; as the compiler takes it.
  let t = c.same_as
  if t == nil: fail(id & ": `same_as` is an object naming a control ({\"kind\": \"switch\", \"index\": 1})")
  let kind = c{"kind"}.get_str
  let tk = t{"kind"}.get_str
  let what = same_text(t)
  proc refuse(why: string) {.noreturn.} = fail(id & ": it can't mirror " & what & ": " & why)
  var pressed = false                      # (the shape it names)
  case tk
  of "switch":
    if t{"index"}.get_int(0) notin 1 .. SAME_MAX_SWITCH: refuse("there's no such footswitch")
    pressed = true
    result = %*{"kind": "switch", "index": t["index"].get_int}
  of "expression":
    let j = t{"index"}.get_int(0)
    if j notin 1 .. SAME_MAX_JACK: refuse("there's no such jack")
    pressed = jack_is_switch(l.every, j)
    result = %*{"kind": "expression", "index": j}
    if pressed: result["switch"] = %true
  of "pad":
    var found = false
    for x in l.every.get_elems:
      if x{"kind"}.get_str == "pad" and t.names(x): found = true
    if not found: refuse("the rig doesn't play that pad (a `pad` control)")
    pressed = true
    result = %*{"kind": "pad", "control": pad_control_id(t)}
  of "encoder", "dial", "fader":
    if tk == "encoder" and t{"gear"} == nil:
      if not c.is_lab_encoder: refuse("only a controller's encoder mirrors the pedal's (turned, pushed and held, the menus too)")
      result = %*{"kind": "encoder"}
    else:
      let d = l.dial_number(t, t{"page"}.get_str)
      if d < 0: refuse("the rig has no such " & tk & (if t{"page"} != nil: " on page '" & t["page"].get_str & "'" else: "") &
                       " (a `" & tk & "` control turning knobs)")
      result = %*{"kind": "dial", "dial": d}
      if t{"page"} == nil and l.doc{"controls"}.get_elems.any_it(it.is_dial_control and t.names(it) and it{"page"} != nil):
        result["follow"] = %true             # (its own on each page: the one on the page its controller's on)
  else: refuse("`same_as` names a footswitch, an expression jack, the encoder, a pad, or a controller's knob, fader or encoder")
  if t.names(c): refuse("that's itself")
  if pressed and kind notin ["pad", "switch", "expression"]:
    refuse("it's pressed, and a " & kind & " is turned")
  if not pressed and kind in ["pad", "switch"]:
    refuse("it's turned (or rocked), and a " & kind & " is pressed" &
           (if tk == "expression": " (a jack set up as a switch is one to mirror)" else: ""))
  for x in l.every.get_elems:       # one level: what it mirrors mirrors nothing
    if t.names(x) and x.same_as != nil: refuse("that itself mirrors " & same_text(x.same_as) & " (one level only)")

proc lower_control(l: var Lowering, c: JsonNode): JsonNode =
  let id = control_id(c)
  l.ctl = id
  l.release_extra = @[]
  for k in ["name", "short"]:
    if c.has_key(k): fail(id & ": controls have no " & k & " (a switch has a `label`)")
  result = %*{"id": id, "kind": c["kind"].get_str}
  if c{"index"} != nil: result["index"] = c["index"]
  var on = new_jobject()
  let kind = c["kind"].get_str
  if kind == "pad":
    # a pad on a controller (CONTROLLERS.md, "Pads you play"): its gear's channel and its note
    let (gid, g, p) = l.part_of(c, "gear", PADS, id)
    if gid == PEDAL_ID: fail(id & ": the Pedal has no pads")
    result["channel"] = %g.pad_channel
    result["note"] = %p.pad_note
    result["refresh"] = %g{"refresh"}.get_int(PAD_REFRESH_DEFAULT)
    if gid in l.controllers:
      result["controller"] = %l.controllers[gid]
      var place = 0
      for k, x in g.parts(PADS):
        if x.part_id == p.part_id: place = k
      result["place"] = %place
    if c{"label"} != nil and c["label"].kind != JString:
      fail(id & ": a pad's label is a word (the editor's: a pad has no screen)")
  var same_label = ""
  if c.same_as != nil:
    # a second, wired-in copy of another control (CONTROLLERS.md, "The same as"): nothing of its own
    # (its page its own: a mirror can be its own on each page, each copying one page's)
    for k in ["on", "states", "light", "blink", "start", "edit_knobs", "edit_arrows", "page",
              "range", "curve", "knob", "relative", "turn"]:
      if c{k} != nil and k != "page":
        fail(id & ": it mirrors " & same_text(c.same_as) & ", so it has no `" & k & "` of its own")
    result["same"] = l.same_target(c, id)
    if kind == "switch" and c{"label"} == nil:   # (its label on the screen: the pad's or footswitch's, else its name)
      let t = c.same_as
      for x in l.every.get_elems:
        if x{"kind"}.get_str in ["pad", "switch"] and t.names(x) and same_label == "" and
           x{"label"} != nil and x["label"].kind == JString:
          same_label = x{"label"}.get_str
      if same_label == "" and t{"kind"}.get_str == "pad":
        let pd = l.gear.get_or_default(t{"gear"}.get_str).find_in(PADS, t{"part"}.get_str)
        if pd != nil: same_label = pd{"name"}.get_str(pd.part_id)
  # An expression pedal's range: heel to toe is [lo, hi] (either way round),
  # its position scaled over it wherever `change` reads it.
  var lo, hi = -1
  if kind == "expression" and c{"range"} != nil:
    let r = c["range"]
    if r.kind != JArray or r.len != 2 or r[0].kind != JInt or r[1].kind != JInt:
      fail(id & ": a range is [min, max]")
    lo = r[0].get_int.clamp(0, 127)
    hi = r[1].get_int.clamp(0, 127)
    if lo == 0 and hi == 127: lo = -1
  if kind == "expression" and c{"curve"} != nil and
     (c["curve"].kind != JString or c["curve"].get_str notin ["linear", "logarithmic", "exponential"]):
    fail(id & ": a curve is \"linear\", \"logarithmic\" or \"exponential\"")   # (the pedal applies it: jack_input.nim)
  l.sweep = kind == "expression" and c{"range"} == nil
  proc scaled(n: JsonNode): JsonNode =
    if n.kind == JObject and n == %*{"input": "position"}: return %*{"scale": [n, lo, hi]}
    case n.kind
    of JObject:
      result = new_jobject()
      for k, v in n.pairs: result[k] = scaled(v)
    of JArray:
      result = new_jarray()
      for v in n: result.add scaled(v)
    else: result = n
  # Held for a time (`held`, switches): timers the press starts and letting
  # go stops, each running its steps if it gets there. Made first, so "held
  # at least" conditions (`{"held": ms}`) in any list find them.
  l.held = @[]
  let held = c{"on"}{"held"}.get_elems
  if held.len > 0 and kind notin ["switch", "pad"]: fail(id & ": only a switch or a pad has held lists")
  for h in held:
    let ms = h{"ms"}.get_int(l.hold_ms)
    if ms < 0: fail(id & ": a hold can't be negative")
    l.held.add (ms, id & ".held." & $l.held.len, new_jarray())
  for ev, acts in c{"on"}.get_fields:
    if ev == "held": continue
    # the encoder's push is v0.2's click
    let steps = if ev == "change" and lo >= 0: scaled(acts) else: acts
    on[if kind == "encoder" and ev == "press": "click" else: ev] = l.lower_actions(steps)
  if kind == "encoder":
    case c{"turn"}.get_str("")
    of "page":
      if l.pages.len > 1:
        # turning goes to the next or previous page, stopping at the ends
        var cases = new_jobject()
        for i, p in l.pages:
          var steps = new_jarray()
          if i + 1 < l.pages.len:
            steps.add %*{"op": "if", "cond": {"gt": [{"input": "rotate"}, 0]},
                         "then": [{"op": "choose", "target": PAGE_STATE, "value": l.pages[i + 1]}]}
          if i > 0:
            steps.add %*{"op": "if", "cond": {"lt": [{"input": "rotate"}, 0]},
                         "then": [{"op": "choose", "target": PAGE_STATE, "value": l.pages[i - 1]}]}
          cases[p] = steps
        on["rotate"] = %*[{"op": "match", "value": {"get": PAGE_STATE}, "cases": cases}]
    of "midi":
      if c{"knob"} != nil:
        let (gid, g, kn) = l.part_of(c["knob"], "gear", KNOBS, id & "/knob")
        if kn.is_builtin: fail(id & ": the encoder turns the pedal's brightness by its own `\"turn\": \"brightness\"`")
        let ks = memory_name(gid, kn.part_id)
        let memory = g.is_number(kn)     # only remembered: nothing to send
        if memory and c{"relative"}.get_bool(false): fail(id & ": a number with no CC can't be turned relatively")
        var m = if memory: nil else: knob_message(g, kn, %0)
        if c{"relative"}.get_bool(false):
          # each turn as a relative CC (two's complement: 1 up, 127 down),
          # from wherever the gear's knob is: the pedal remembers nothing
          m["value"] = %*{"cond": [{"when": {"gt": [{"input": "rotate"}, 0]}, "then": {"input": "rotate"}}],
                          "else": {"add": [128, {"input": "rotate"}]}}
          on["rotate"] = %*[{"op": "send", "midi": m}]
        else:
          # its range: the knob's, unless it says a narrower one
          let lo = c{"range"}{0}.get_int(kn.knob_lo)
          let hi = c{"range"}{1}.get_int(kn.knob_hi)
          if lo < kn.knob_lo or hi > kn.knob_hi or lo > hi:
            fail(id & ": its range is inside the knob's, " & $kn.knob_lo & ".." & $kn.knob_hi)
          # from where the knob is (the middle of the range, rounding up,
          # until it's known; a number is always known), by the turn
          let from_here = if memory: %*{"add": [{"get": ks}, {"input": "rotate"}]}
                          else: %*{"cond": [{"when": {"lt": [{"get": ks}, 0]},
                                             "then": {"add": [middle(lo, hi), {"input": "rotate"}]}}],
                                   "else": {"add": [{"get": ks}, {"input": "rotate"}]}}
          on["rotate"] = %*[
            {"op": "set", "target": ks, "value": from_here},
            {"op": "if", "cond": {"lt": [{"get": ks}, lo]}, "then": [{"op": "set", "target": ks, "value": lo}]},
            {"op": "if", "cond": {"gt": [{"get": ks}, hi]}, "then": [{"op": "set", "target": ks, "value": hi}]}]
          if not memory:
            m["value"] = %*{"get": ks}
            on["rotate"].add %*{"op": "send", "midi": m}
    else: discard
  for k, h in held: l.held[k].body = l.lower_actions(h{"do"})
  if l.release_extra.len > 0:
    var rel = if on{"release"} != nil: on["release"] else: new_jarray()
    for x in l.release_extra: rel.add x
    on["release"] = rel
  if l.held.len > 0:
    var press = if on{"press"} != nil: on["press"] else: new_jarray()
    var rel = if on{"release"} != nil: on["release"] else: new_jarray()
    for h in l.held:     # (the press may come late: held is from when the switch went down)
      press.add %*{"op": "after", "timer": h.timer, "ms": max(0, h.ms - l.press_late), "do": h.body}
      rel.add %*{"op": "cancel", "timer": h.timer}
    on["press"] = press
    on["release"] = rel
  if on.len > 0: result["on"] = on
  var label: JsonNode = nil
  let light = if c{"light"} == nil and kind in ["switch", "pad"] and c.has_states: l.states_light(c) else: c{"light"}
  if light != nil:
    let (col, lab) = l.lower_light(c, light, id)
    result["color"] = col
    label = lab
  if c{"blink"} == %"tempo": result["blink"] = %"tempo"
  elif c{"blink"} != nil: result["blink"] = l.lower_expr(c["blink"])
  elif kind in ["switch", "pad"] and c{"same_as"} == nil and has_tap(c{"on"}{"press"}):
    result["blink"] = %"tempo"      # (a Tap tempo switch flashes with the tempo, unless it says `false`)
  if c{"label"} != nil and kind != "pad": label = l.lower_expr(c["label"])
  if label == nil and same_label != "": label = %same_label
  if label == nil and c["kind"].get_str == "switch": label = %""
  if label != nil and kind != "pad": result["label"] = label     # (a pad's is the editor's)
  if c["kind"].get_str == "expression":
    result["exp_mode"] = %(if on{"change"} == nil and on{"press"} != nil: "toggle" else: "continuous")
    # The first knob it sweeps, as a param: the pedal's screen shows it as it shows one a
    # controller turns (its name, gear, value and color: FIRMWARE-CHANGES 91). Over the
    # knob's own range, so its bar is the knob's, wherever the jack's range puts it.
    for a in c{"on"}{"change"}.get_elems:
      if a{"op"}.get_str != "knob" or a{"value"} != %*{"input": "position"}: continue
      let kg = l.gear.get_or_default(a{"gear"}.get_str)
      let kn = kg.find_in(KNOBS, a{"part"}.get_str)
      if kn == nil or kn.is_builtin or kg.is_number(kn) or kn{"cc"} == nil: continue
      let (klo, khi) = (kn.knob_lo, kn.knob_hi)
      let name = kn{"name"}.get_str(kn.part_id)
      result["params"] = %*[{"id": kn.part_id, "label": name, "short": name,
                             "midi": routed(kg, %*{"type": "cc", "channel": kn{"channel"}.get_int(kg{"channel"}.get_int(1)),
                                                   "cc": kn["cc"].get_int}),
                             "min": klo, "max": khi, "default": kn{"start"}.get_int(middle(klo, khi)),
                             "state": memory_name(a{"gear"}.get_str, kn.part_id)}]
      break
  if c{"edit_knobs"}.get_elems.len > 0 and c{"on"}{"hold"} != nil:
    fail(id & ": holding it edits its knobs (`edit_knobs`), so it can't have `hold` steps too: pick one")
  if c{"edit_knobs"} != nil:
    if c["edit_knobs"].len > EDIT_KNOBS_MAX:
      fail(id & "/edit_knobs: " & $c["edit_knobs"].len & " knobs; a switch edits up to " & $EDIT_KNOBS_MAX)
    var ps = new_jarray()
    var names: seq[string]
    for e in c["edit_knobs"]:
      let (_, _, kn) = l.part_of(e, "gear", KNOBS, id & "/edit_knobs")
      names.add kn{"name"}.get_str(kn["id"].get_str)
    let shorts = knob_shorts(names)
    for k, e in c["edit_knobs"].elems:
      let (gid, g, kn) = l.part_of(e, "gear", KNOBS, id & "/edit_knobs")
      if g.is_number(kn): fail(id & "/edit_knobs: '" & gid & "." & kn.part_id & "' has no CC; editing knobs sends them")
      let (lo, hi) = (kn.knob_lo, kn.knob_hi)
      let own = e{"label"}.get_str.strip
      let place = e{"switch"}.get_int(0)
      if e{"switch"} != nil and (place < 1 or place > 16):
        fail(id & "/edit_knobs: footswitch " & $e["switch"] & " isn't one the pedal has")
      if e{"color"} != nil and e["color"].get_int(0) < 1:
        fail(id & "/edit_knobs: color " & $e["color"] & " isn't one of the palette's")
      ps.add %*{"id": kn["id"], "label": names[k], "short": (if own != "": own else: shorts[k]), "switch": place,
                "midi": routed(g, %*{"type": "cc", "channel": kn{"channel"}.get_int(g{"channel"}.get_int(1)),
                                     "cc": kn["cc"].get_int}),
                "min": lo, "max": hi, "default": kn{"start"}.get_int(middle(lo, hi)),
                "state": memory_name(gid, kn.part_id)}   # (one value: CONTROLLERS.md)
    for k, e in c["edit_knobs"].elems:      # a color of its own: the palette's, as RGB
      if e{"color"} != nil:
        let h = l.palette.hue(e["color"].get_int)
        ps[k]["rgb"] = %((int(h.r) shl 16) or (int(h.g) shl 8) or int(h.b))
    result["params"] = ps
    let arrows = c{"edit_arrows"}
    if arrows != nil:
      if arrows.get_elems.len != 2 or arrows.get_elems.any_it(it.get_int(0) < 1 or it.get_int(0) > 16):
        fail(id & "/edit_arrows: two footswitches (down, up)")
      result["edit_arrows"] = arrows.copy
  l.sweep = false
  l.ctl = ""

proc slot_key(c: JsonNode): string =
  if c{"kind"}.get_str == "pad": return "pad " & c{"gear"}.get_str & "/" & c{"part"}.get_str
  c["kind"].get_str & ":" & $c{"index"}.get_int(0)

proc by_page(cases: seq[(string, JsonNode)], none: JsonNode, state: string): JsonNode =
  ## A value that depends on the page (`state`: whose page): each page's, or `none` on a
  ## page without one.
  var cs = new_jobject()
  for (p, v) in cases:
    if v != nil: cs[p] = v
  if cs.len == 0: return nil
  %*{"match": {"get": state}, "cases": cs, "else": none}

proc owner_pages(l: Lowering, c: JsonNode): tuple[state, owner: string, pages: seq[string]] =
  ## Whose pages a control is on (CONTROLLERS.md, "Pages": each controller its own):
  ## a controller's pad, knob, fader or encoder its controller's, the rest the pedal's;
  ## the memory that's its page, and the page ids (none: one page).
  if c.is_controller_control:
    let gid = c{"gear"}.get_str
    (memory_name(gid, PEDAL_PAGE), gid, gear_pages(l.gear.get_or_default(gid)))
  else: (PAGE_STATE, PEDAL_ID, l.pages)

proc page_word(owner: string): string =
  if owner == PEDAL_ID: "the pedal" else: "'" & owner & "'"

proc lower_mirror(l: var Lowering, c: JsonNode, own_page = false): JsonNode =
  ## A control lowered; mirroring a footswitch or pad on one of its pages (`same_as`
  ## with a `page`: CONTROLLERS.md, "Mirroring"), a copy of what that one does there,
  ## its steps and its light (the same memories, so one state: pressing either is the
  ## same), whatever page shows. (That page's is lowered first: `lower_doc`.) On a page
  ## of its own (`own_page`), one the same on every page is copied too.
  result = l.lower_control(c)
  let t = c.same_as
  if result{"same"} == nil or t{"kind"}.get_str notin ["switch", "pad"]: return
  var x = if t{"page"} != nil: l.page_low.get_or_default(slot_key(t) & " @" & t["page"].get_str) else: nil
  if x == nil and (t{"page"} != nil or own_page): x = l.page_low.get_or_default(slot_key(t) & " @*")
  if x == nil: return                          # (whatever page it's on: as ever, or a standard footswitch)
  result.delete "same"
  for k in ["on", "color", "blink", "params"]:
    if x{k} != nil: result[k] = x[k].copy
  if result["kind"].get_str == "switch" and x{"label"} != nil and c{"label"} == nil: result["label"] = x["label"].copy

proc lower_slot(l: var Lowering, cs: seq[JsonNode]): JsonNode =
  ## One pedal control from its per-page versions (each with a `page`).
  let (page_state, owner, pages) = l.owner_pages(cs[0])
  var low: seq[(string, JsonNode)]
  for c in cs:
    let p = c["page"].get_str
    if p notin pages: fail(control_id(c) & ": " & page_word(owner) & " has no page '" & p & "'")
    let x = l.lower_mirror(c, own_page = true)
    if x{"same"} != nil:
      fail(control_id(c) & ": it mirrors " & same_text(c.same_as) & " on whatever page that's on, so it's the same on every page")
    l.page_low[slot_key(c) & " @" & p] = x
    low.add (p, x)
  let id = low[0][1]["id"].get_str
  result = %*{"id": id, "kind": low[0][1]["kind"]}
  if low[0][1]{"index"} != nil: result["index"] = low[0][1]["index"]   # (a pad has none: its gear and part)
  var events: seq[string]
  for (_, x) in low:
    for ev, _ in x{"on"}.get_fields:
      if ev notin events: events.add ev
  var on = new_jobject()
  let pressed_on = id & ".pressed_on"
  let needs_press_page = "release" in events
  if needs_press_page:
    # a release belongs to the page the press happened on, even if the press changed it
    l.states.add %*{"id": pressed_on, "type": "enum", "values": pages, "default": pages[0]}
    if "press" notin events: events.insert("press", 0)
  for ev in events:
    var cases = new_jobject()
    for (p, x) in low:
      if x{"on"}{ev} != nil: cases[p] = x["on"][ev]
    let on_page = if ev == "release": pressed_on else: page_state
    var acts = new_jarray()
    if ev == "press" and needs_press_page:
      acts.add %*{"op": "set", "target": pressed_on, "value": {"get": page_state}}
    if cases.len > 0: acts.add %*{"op": "match", "value": {"get": on_page}, "cases": cases}
    on[ev] = acts
  if on.len > 0: result["on"] = on
  var cols, labels, blinks: seq[(string, JsonNode)]
  for (p, x) in low:
    cols.add (p, x{"color"}); labels.add (p, x{"label"}); blinks.add (p, x{"blink"})
  let col = by_page(cols, %"000000", page_state)
  if col != nil: result["color"] = col
  let lab = by_page(labels, %"", page_state)
  if lab != nil: result["label"] = lab
  let bl = by_page(blinks, %false, page_state)
  if bl != nil: result["blink"] = bl
  if result["kind"].get_str == "expression":
    result["exp_mode"] = %(if "change" in events: "continuous" else: "toggle")
  for (_, x) in low:          # one set of knobs to edit: the first page's that has any
    if x{"params"} != nil:
      result["params"] = x["params"]
      break
  for k, v in low[0][1].pairs:  # (what's the control's own, not its page's: a pad's note, its controller)
    if k notin ["id", "kind", "index", "on", "color", "label", "blink", "params", "exp_mode", "states",
                 "state_from", "every_change"] and
       not result.has_key(k):
      result[k] = v

# --- the document ---------------------------------------------------------------

proc pad_refs(n: JsonNode, into: var seq[(string, string)]) =
  ## Every pad read anywhere ({"pad": gear, "part": pad}: a light, a condition).
  if n == nil: return
  case n.kind
  of JObject:
    if n{"pad"} != nil and n["pad"].kind == JString and n{"part"} != nil and n["part"].kind == JString:
      let r = (n["pad"].get_str, n["part"].get_str)
      if r notin into: into.add r
    for _, v in n.pairs: pad_refs(v, into)
  of JArray:
    for v in n: pad_refs(v, into)
  else: discard

proc check_pedal(g: JsonNode) =
  ## The Pedal's own parts (memories) send nothing: no channel, no messages,
  ## no actions, nothing to follow; and they aren't its built-in ones.
  const P = "the Pedal sends nothing"
  if g.kind != JObject: fail("gear 'pedal' is the Pedal: an object of its own parts")
  if g{"channel"} != nil: fail(P & ": it has no channel")
  if g{"follows"} != nil: fail(P & ": it has no follows")
  if g.has_part(ACTIONS): fail(P & ": it has no actions")
  if g.has_part(PADS): fail(P & ": it has no pads")
  if g.has_part(DIALS) or g.has_part(FADERS) or g.has_part(ENCODERS): fail(P & ": it has no dials, faders or encoders")
  for k in ["controller", "encoding", "refresh", "pad_channel"]:
    if g{k} != nil: fail(P & ": it has no " & k)
  for t in g.parts(TOGGLES):
    for k in ["cc", "on", "off"]:
      if t{k} != nil: fail(P & ": its yes/no '" & t.part_id & "' has no " & k)
  for li in g.parts(LISTS):
    if li{"send"} != nil: fail(P & ": its list '" & li.part_id & "' sends nothing")
    for o in li.options:
      for k in ["value", "send"]:
        if o{k} != nil: fail(P & ": its list '" & li.part_id & "' has options with no " & k)
  for k in g.parts(KNOBS):
    if k{"cc"} != nil or k{"channel"} != nil: fail(P & ": its number '" & k.part_id & "' has no CC")
  for kind in PART_KINDS:
    for p in g.parts(kind):
      if p.part_id in BUILTIN_PARTS: fail("the Pedal's '" & p.part_id & "' is its own: call yours something else")
      if is_states_id(p.part_id): fail("the Pedal's '" & p.part_id & "' is a control's states: call yours something else")

proc lower_gear(l: var Lowering) =
  for gid, vg in l.gear.pairs:
    if '.' in gid: fail("gear id '" & gid & "' can't contain '.'")
    if gid in RESERVED_GEAR_IDS and gid != PEDAL_ID: fail("gear id '" & gid & "' is the pedal's own: call it something else")
    let memory = gid == PEDAL_ID
    if not memory and vg{"channel"} == nil:
      fail("gear '" & gid & "' has no MIDI channel: every gear has one (what the rig only remembers goes on the Pedal, `pedal`)")
    if not memory and (vg["channel"].kind != JInt or vg["channel"].get_int notin 1 .. 16):
      fail("gear '" & gid & "': its channel is a number 1..16 (not " & $vg["channel"] & ")")
    if not memory and vg{PEDAL_TUNER} != nil:
      fail("gear '" & gid & "': `tuner` is the Pedal's (its tuner's own steps): gear's toggles have their own `do_on` / `do_off`")
    if not memory:
      for kind in [TOGGLES, KNOBS]:
        for p in vg.parts(kind):
          for key in ["cc", "on", "off"]:
            let v = p{key}
            if v != nil and (v.kind != JInt or v.get_int notin 0 .. 127):
              fail("gear '" & gid & "', '" & p.part_id & "': its " & key & " is a number 0..127 (not " & $v & ")")
    let rf = vg{"refresh"}
    if rf != nil:                      # its pads' lights again every so many seconds (PADS.md)
      if memory or vg{"pads"}.get_elems.len == 0:
        fail("gear '" & gid & "': `refresh` is how often its pads' lights go again, and it has no pads")
      if rf.kind != JInt or rf.get_int notin 0 .. MAX_PAD_REFRESH:
        fail("gear '" & gid & "': its refresh is whole seconds, 0 (never) to " & $MAX_PAD_REFRESH & " (not " & $rf & ")")
    let pc = vg{"pad_channel"}
    if pc != nil:                      # the channel its pads send on (CONTROLLERS.md)
      if memory or vg{"pads"}.get_elems.len == 0:
        fail("gear '" & gid & "': `pad_channel` is the channel its pads send on, and it has no pads")
      if pc.kind != JInt or pc.get_int notin 1 .. 16:
        fail("gear '" & gid & "': its pad_channel is a number 1..16 (not " & $pc & ")")
    # the Pedal: its own parts, as the document has them (its built-in ones are the pedal's)
    let g = if memory: l.doc{"gear"}{PEDAL_ID} else: vg
    if g == nil: continue
    if memory: check_pedal(g)
    var seen: HashSet[string]
    for kind in PART_KINDS:
      for p in g.parts(kind):
        let pid = p.part_id
        if pid == "" or '.' in pid: fail("gear '" & gid & "': a part's id is a word without '.'")
        if pid in seen: fail("gear '" & gid & "': '" & pid & "' twice (part ids are one per gear)")
        seen.incl pid
    for t in g.parts(TOGGLES):
      let m = memory_name(gid, t.part_id)
      for k in ["send_on", "send_off"]:
        if t{k} != nil:
          fail("gear '" & gid & "': '" & t.part_id & "' has `" & k & "`, which is gone: Send MIDI steps in its " &
               (if k == "send_on": "When it turns on (`do_on`)" else: "When it turns off (`do_off`)") & " send its messages")
      let start = t{"start"}
      if start != nil and start.kind != JBool: fail("gear '" & gid & "': " & t.part_id & " starts true or false")
      l.states.add %*{"id": m, "type": "bool", "default": start.get_bool(false)}
      if memory:
        # the Pedal's yes or no sends nothing; with steps of its own, a binding runs them
        if t{"do_on"}.get_elems.len > 0 or t{"do_off"}.get_elems.len > 0:
          l.bindings[m] = %*{"on_value": 127, "off_value": 0, "state": m}
        continue
      # A binding for every toggle of gear: turning it, however it's turned
      # (a step, a group applied), sends its CC if it has one
      # (then runs its own steps: `lower_toggle_steps`).
      var b = %*{"on_value": t{"on"}.get_int(127), "off_value": t{"off"}.get_int(0), "state": m}
      if t.has_cc:
        b["bypass"] = routed(g, %*{"type": "cc", "channel": g["channel"].get_int, "cc": t["cc"].get_int})
      l.bindings[m] = b
    var pcs = 0
    for li in g.parts(LISTS):
      let lid = li.part_id
      let ids = li.option_ids
      if ids.len == 0: fail("gear '" & gid & "': list '" & lid & "' has no options")
      for o in li.options:
        if o{"turns_on"} != nil:
          fail("gear '" & gid & "': option '" & o{"id"}.get_str & "' has `turns_on`, which is gone: its When chosen steps (`do`) turn gear on and off")
      var opts: HashSet[string]
      for id in ids:
        if id in opts: fail("gear '" & gid & "': option '" & id & "' twice in '" & lid & "'")
        opts.incl id
      let def = li{"start"}.get_str(ids[0])
      if def notin ids: fail("gear '" & gid & "': '" & lid & "' starts on '" & def & "', which isn't one of its options")
      let how = li{"send"}
      if not memory and how == nil and not li.is_builtin and li.options.all_it(it{"send"}.get_elems.len == 0):
        fail("gear '" & gid & "': list '" & lid & "' sends nothing: a list the rig only remembers goes on the Pedal")
      if how != nil and how.kind == JString and how.get_str == "pc": inc pcs
      if pcs > 1 and g{"follows"}.get_bool(false):
        fail("gear '" & gid & "' follows, and two of its lists are program changes: it can't tell them apart")
      l.states.add %*{"id": memory_name(gid, lid), "type": "enum", "values": ids, "default": def}
    var read: seq[(string, string)]
    if g.parts(PADS).len > 0: pad_refs(l.doc, read)
    for p in g.parts(PADS):
      let n = p{"note"}
      if n == nil or n.kind != JInt or n.get_int notin 0 .. 127:
        fail("gear '" & gid & "': pad '" & p.part_id & "' needs a note, 0..127")
      for k, _ in p.pairs:
        if k notin ["id", "name", "note", "do"]: fail("gear '" & gid & "': a pad has no " & k)
      if gid & "/" & p.part_id in l.played:
        # the pedal lights it: no color comes to it, so nothing reads one
        const WHY = " is one you play (a `pad` control): the pedal lights it, so it has no color the computer gives it"
        if (gid, p.part_id) in read: fail("gear '" & gid & "': pad '" & p.part_id & "'" & WHY & " to read")
        if p{"do"}.get_elems.len > 0: fail("gear '" & gid & "': pad '" & p.part_id & "'" & WHY & " (no When its color changes)")
        continue
      if (gid, p.part_id) in read or p{"do"}.get_elems.len > 0:
        # its color, as the computer last sent it (0: dark)
        let m = memory_name(gid, p.part_id)
        l.states.add %*{"id": m, "type": "int", "min": 0, "max": 2047, "default": 0}
        l.pads[m] = (gid, p)
    # a controller's dials and faders (CONTROLLERS.md): a CC each, its dialect, their encoding
    for kind in [DIALS, FADERS, ENCODERS]:
      for d in g.parts(kind):
        for key in (if kind == ENCODERS: @["cc", "push_cc"] else: @["cc"]):
          let n = d{key}
          if (n == nil and key == "cc") or (n != nil and (n.kind != JInt or n.get_int notin 0 .. 127)):
            fail("gear '" & gid & "': " & KIND_WORD[kind] & " '" & d.part_id & "' needs " &
                 (if key == "cc": "a CC" else: "its push's CC") & ", 0..127")
    if g{"device"} != nil and (g["device"].kind != JString or memory):
      fail("gear '" & gid & "': `device` is the gear list's id it came from, a word" &
           (if memory: " (the Pedal came from none)" else: ""))
    if g{"device_hash"} != nil and (g["device_hash"].kind != JString or memory or g{"device"} == nil):
      fail("gear '" & gid & "': `device_hash` is a fingerprint of the gear list's map of its `device`, a word" &
           (if memory: " (the Pedal came from none)" elif g{"device"} == nil: " (it has no `device`)" else: ""))
    for (key, allowed) in [("controller", @DIALECTS), ("encoding", @ENCODINGS)]:
      let v = g{key}
      if v == nil: continue
      if v.kind != JString or v.get_str notin allowed:
        fail("gear '" & gid & "': its " & key & " is one of " & allowed.join(", ") & " (not " & $v & ")")
    if g{"encoding"} != nil and not g.has_part(DIALS):
      fail("gear '" & gid & "': `encoding` is how its dials send a turn, and it has no dials")
    if g{"controller"} != nil and not (g.has_part(DIALS) or g.has_part(FADERS) or g.has_part(PADS) or g.has_part(ENCODERS)):
      fail("gear '" & gid & "': `controller` is what its pads and dials speak, and it has none")
    for k in g.parts(KNOBS):
      let kid = k.part_id
      if not memory and k{"cc"} == nil:
        fail("gear '" & gid & "': knob '" & kid & "' has no CC: a number the rig only remembers goes on the Pedal")
      let (lo, hi) = (k.knob_lo, k.knob_hi)
      let number = g.is_number(k)
      let (wlo, whi) = if number: (MEMORY_LO, MEMORY_HI) else: (KNOB_LO, KNOB_HI)
      if lo > hi or lo < wlo or hi > whi: fail("gear '" & gid & "': knob '" & kid & "' is within " & $wlo & ".." & $whi)
      let start = k{"start"}
      if start != nil and (start.kind != JInt or start.get_int notin lo .. hi):
        fail("gear '" & gid & "': knob '" & kid & "' starts within " & $lo & ".." & $hi)
      if number:
        l.states.add %*{"id": memory_name(gid, kid), "type": "int", "min": lo, "max": hi,
                        "default": start.get_int(lo)}
      else:
        l.states.add %*{"id": memory_name(gid, kid), "type": "int", "min": -1, "max": hi,
                        "default": start.get_int(-1)}

proc stored_groups(l: var Lowering, n: JsonNode, into: var seq[string]) =
  ## The groups `store` steps keep values in: a group, or each one a list's
  ## options name.
  case n.kind
  of JObject:
    if n{"op"}.get_str == "store":
      let gr = n{"group"}
      if gr != nil and gr.kind == JString and gr.get_str notin into: into.add gr.get_str
      elif gr != nil and gr.kind == JObject and gr{"option"}.get_str in l.gear:
        let li = l.gear[gr["option"].get_str].find_in(LISTS, gr{"part"}.get_str)
        for o in (if li == nil: @[] else: li.options):
          let id = o{"group"}.get_str("")
          if id != "" and id notin into: into.add id
    for k, v in n.pairs:
      if k != "editor": l.stored_groups(v, into)     # (the editor's notes never run)
  of JArray:
    for v in n: l.stored_groups(v, into)
  else: discard

proc find_sweeps(l: var Lowering, n: JsonNode) =
  ## The knobs Sweep steps move (a step naming no gear's knob fails where it's lowered).
  case n.kind
  of JObject:
    if n{"op"}.get_str == "sweep" and n{"gear"}.get_str in l.gear:
      let (gid, pid) = (n["gear"].get_str, n{"part"}.get_str)
      let k = l.gear[gid].find_in(KNOBS, pid)
      if k != nil:
        let m = memory_name(gid, pid)
        let back = n{"back"}.get_bool(false) or (m in l.swept and l.swept[m].back)
        l.swept[m] = (gid, pid, back)
    for k, v in n.pairs:
      if k != "editor": l.find_sweeps(v)
  of JArray:
    for v in n: l.find_sweeps(v)
  else: discard

proc lower_sweeps(l: var Lowering) =
  ## Each knob a Sweep moves: where it started and goes (in its range), how long and how
  ## far it's gone (ms), and, if any sweeps it back, whether this one does and is.
  l.find_sweeps(l.doc)
  for m, s in l.swept:
    let k = l.gear[s.gid].find_in(KNOBS, s.pid)
    for (what, lo, hi) in [("_from", k.knob_lo, k.knob_hi), ("_to", k.knob_lo, k.knob_hi),
                           ("_ms", 0, SWEEP_MS_MAX), ("_t", 0, SWEEP_MS_MAX)]:
      l.states.add %*{"id": sweep_name(m, what), "type": "int", "min": lo, "max": hi, "default": lo}
    if s.back:
      for what in ["_back", "_return"]:
        l.states.add %*{"id": sweep_name(m, what), "type": "bool", "default": false}

proc sweep_tick(l: Lowering, m: string): seq[JsonNode] =
  ## A swept knob's timer, every SWEEP_TICK ms: the time on, the knob where it is by now
  ## (sent if that's a change), and on again, or back again, or done.
  let s = l.swept[m]
  let k = l.gear[s.gid].find_in(KNOBS, s.pid)
  let (t, ms, frm, to) = (sweep_name(m, "_t"), sweep_name(m, "_ms"), sweep_name(m, "_from"), sweep_name(m, "_to"))
  proc moved(l: Lowering, a, b: string): JsonNode =
    let x = %*{"lerp": [{"get": a}, {"get": b}, {"get": t}, {"get": ms}]}
    %*{"op": "if", "cond": {"not": {"eq": [{"get": m}, x]}},
       "then": l.set_knob(s.gid, k, x, sweeping = true)}
  let again = %*{"op": "after", "timer": sweep_name(m, ""), "ms": SWEEP_TICK}
  result.add %*{"op": "set", "target": t, "value": {"add": [{"get": t}, SWEEP_TICK]}}
  result.add %*{"op": "if", "cond": {"gt": [{"get": t}, {"get": ms}]}, "then": [{"op": "set", "target": t, "value": {"get": ms}}]}
  if s.back:
    let ret = sweep_name(m, "_return")
    result.add %*{"op": "if", "cond": {"get": ret}, "then": [l.moved(to, frm)], "else": [l.moved(frm, to)]}
    result.add %*{"op": "if", "cond": {"lt": [{"get": t}, {"get": ms}]}, "then": [again],
                  "else": [{"op": "if", "cond": {"and": [{"get": sweep_name(m, "_back")}, {"not": {"get": ret}}]},
                            "then": [{"op": "set", "target": ret, "value": true},
                                     {"op": "set", "target": t, "value": 0}, again]}]}
  else:
    result.add l.moved(frm, to)
    result.add %*{"op": "if", "cond": {"lt": [{"get": t}, {"get": ms}]}, "then": [again]}

proc lower_kept(l: var Lowering) =
  ## A group a `store` keeps values in: a memory for each part it sets (an
  ## action: none), starting at the value it's written with. Its name says
  ## that value, so a group changed in the editor starts again from it
  ## rather than from what the pedal last stored.
  var ids: seq[string]
  l.stored_groups(l.doc, ids)
  for id in ids:
    if id notin l.groups: continue                    # (refused where it's stored)
    var xs: seq[tuple[gid, pid, kind, mem: string]]
    for gid, s in l.groups[id]{"sets"}.get_fields:
      if gid notin l.gear: continue
      for pid, v in s.get_fields:
        let (g, p, kind) = l.group_setting(id, gid, pid)
        if kind notin [TOGGLES, LISTS, KNOBS]: continue
        let shown = if v.kind == JString: v.get_str else: $v
        let m = "group." & id & "." & gid & "." & pid & "=" & shown
        case kind
        of TOGGLES: l.states.add %*{"id": m, "type": "bool", "default": v.get_bool}
        of LISTS:
          let values = if is_builtin_part(gid, pid): l.pages else: p.option_ids
          l.states.add %*{"id": m, "type": "enum", "values": values, "default": v.get_str}
        else:
          let lo = if g.is_number(p) or is_builtin_part(gid, pid): p.knob_lo else: -1
          l.states.add %*{"id": m, "type": "int", "min": lo, "max": p.knob_hi, "default": v.get_int}
        xs.add (gid, pid, kind, m)
    l.kept[id] = xs

proc lower_states(l: var Lowering) =
  ## Each control's states: an enum on the Pedal (`pedal.sw5`), starting on
  ## the first. One that turns a toggle off and on follows it: whatever
  ## turns the toggle (a step, a group, the gear reporting it) moves the
  ## states with it, quietly.
  for c in l.doc{"controls"}.get_elems:
    if not c.has_states: continue
    let id = control_id(c)
    if c{"kind"}.get_str notin ["switch", "expression", "encoder", "pad"]: fail(id & ": only a control has states")
    let sid = states_list_id(c)
    var ids: seq[string]
    for x in c["states"]:
      let o = x{"id"}.get_str("")
      if o == "" or '.' in o: fail(id & ": a state's id is a word without '.'")
      if o in ids: fail(id & ": state '" & o & "' twice")
      for k, _ in x.pairs:
        if k notin ["id", "name", "color", "level", "dim", "do", "group"]: fail(id & ": a state has no " & k)
      let g = x{"group"}.get_str("")
      if g != "" and g notin l.groups: fail(id & ": state '" & o & "' names no group '" & g & "'")
      ids.add o
    let m = memory_name(PEDAL_ID, sid)
    let st = c{"start"}
    if st != nil and (st.kind != JString or st.get_str notin ids):
      fail(id & ": it starts at a state it hasn't (`start`: one of its states' ids)")
    var def = c.start_state                 # its `start`, else the one state off, else the first
    let (tg, tp, on) = c.following_toggle     # (written Off, On or On, Off: either follows)
    if tg != "":
      let gd = l.gear_of(tg, id)
      let t = gd.find_in(TOGGLES, tp)
      if t == nil: fail(id & ": gear '" & tg & "' has no on/off '" & tp & "'")
      let (on_id, off_id) = (ids[on], ids[1 - on])
      if st == nil: def = (if t{"start"}.get_bool(false): on_id else: off_id)   # where the toggle starts
      let tm = memory_name(tg, tp)
      if tm notin l.bindings: l.bindings[tm] = %*{"on_value": 127, "off_value": 0, "state": tm}
      for (code, v) in [("send_on", on_id), ("send_off", off_id)]:
        var xs = l.bindings[tm]{code}
        if xs == nil: xs = new_jarray()
        xs.add %*{"op": "set", "target": m, "value": v}
        l.bindings[tm][code] = xs
      l.follow_sync.mget_or_put(tm, @[]).add (m, on_id, off_id)
      if c{"every_change"}.get_bool(false):
        l.change_only.incl sid
        for (k, code) in [(on, "send_on"), (1 - on, "send_off")]:
          let x = c["states"][k]
          if x{"do"}.get_elems.len > 1:
            l.change_steps.mget_or_put(tm, init_table[string, seq[(string, JsonNode)]]()).mget_or_put(code, @[]).add(
              (id & ": state '" & ids[k] & "'", %x["do"].get_elems[1 .. ^1]))
    let (lg, lp, picks) = c.following_list     # (states picking a list's options: they follow it)
    if lg != "":
      let gd = l.gear_of(lg, id)
      let li = gd.find_in(LISTS, lp)
      if li == nil: fail(id & ": gear '" & lg & "' has no list '" & lp & "'")
      var by_option: Table[string, string]
      for k, o in picks:
        if li.find_option(o) == nil: fail(id & ": '" & lg & "' list '" & lp & "' has no option '" & o & "'")
        by_option[o] = ids[k]
      if st == nil:                          # where the list starts
        let ls = li{"start"}.get_str(li.options[0]{"id"}.get_str)
        if ls in by_option: def = by_option[ls]
      l.list_follow.mget_or_put(list_state(lg, lp), @[]).add (m, by_option)
      if c{"every_change"}.get_bool(false):
        l.change_only.incl sid
        for k, o in picks:
          let x = c["states"][k]
          if x{"do"}.get_elems.len > 1:
            l.change_steps.mget_or_put(list_state(lg, lp), init_table[string, seq[(string, JsonNode)]]()).mget_or_put(o, @[]).add(
              (id & ": state '" & ids[k] & "'", %x["do"].get_elems[1 .. ^1]))
    l.states.add %*{"id": m, "type": "enum", "values": ids, "default": def}

proc lower_chosen(l: var Lowering) =
  ## Each list's chosen steps, once, with its memory: what choosing each
  ## option does wherever it's chosen (a step, a group): its messages, the
  ## toggles it turns on and off, its own steps (`do`; the Pedal's lists'
  ## and pages' too). Writes that only remember (the gear reporting itself,
  ## `"send": false`) run none of it.
  l.ctl = ""
  for gid, g in l.gear.pairs:
    for li in g.parts(LISTS):
      var chosen = new_jobject()
      for o in li.options:
        var xs: seq[JsonNode]
        if gid != PEDAL_ID: xs = l.option_steps(gid, li, o)
        elif o{"do"} != nil:
          l.place = (if li.is_builtin: "page '" else: "the Pedal's '" & li.part_id & "': option '") &
                    o{"id"}.get_str & "' when chosen"
          let own = if li.part_id in l.change_only and o["do"].len > 0: %*[o["do"][0]] else: o["do"]
          for x in l.lower_actions(own): xs.add x     # (every_change: its steps the source's, below)
          l.place = ""
        let m = list_state(gid, li.part_id)
        if l.radio_states.get_or_default(m).on == o["id"].get_str:   # (a radio group's switch turned on: the others off first)
          xs = l.others_off(m, %true) & xs
        for (fm, by_option) in l.list_follow.get_or_default(m):     # states following it, quietly
          if o["id"].get_str in by_option: xs.add %*{"op": "set", "target": fm, "value": by_option[o["id"].get_str]}
        for (place, steps) in l.change_steps.get_or_default(m).get_or_default(o["id"].get_str):
          l.place = place                                          # theirs that run on every change
          for x in l.lower_actions(steps): xs.add x
          l.place = ""
        if xs.len > 0: chosen[o["id"].get_str] = %xs
      if chosen.len == 0: continue
      let m = list_state(gid, li.part_id)
      for st in l.states:
        if st["id"].get_str == m: st["chosen"] = chosen

proc lower_toggle_steps(l: var Lowering) =
  ## A toggle's own steps (`do_on` / `do_off`), after its messages: run
  ## however it's turned, as its binding's code.
  l.ctl = ""
  for gid, g in l.gear.pairs:
    for t in g.parts(TOGGLES):
      let m = memory_name(gid, t.part_id)
      if m notin l.bindings: continue
      for (k, code) in [("do_on", "send_on"), ("do_off", "send_off")]:
        let more = l.change_steps.get_or_default(m).get_or_default(code)   # (states following it, every_change)
        if t{k}.get_elems.len == 0 and more.len == 0: continue
        var xs = l.bindings[m]{code}
        if xs == nil: xs = new_jarray()
        if t{k}.get_elems.len > 0:
          l.place = "gear '" & gid & "': '" & t.part_id & "' " & (if k == "do_on": "when it turns on" else: "when it turns off")
          l.own_channel = (if gid == PEDAL_ID: 0 else: g{"channel"}.get_int(0))
          for x in l.lower_actions(t[k]): xs.add x
          l.own_channel = 0
        for (place, steps) in more:
          l.place = place
          for x in l.lower_actions(steps): xs.add x
        l.bindings[m][code] = xs
        l.place = ""

proc lower_tuner_steps(l: var Lowering): seq[JsonNode] =
  ## The tuner's own steps (`gear.pedal.tuner`: `do_on` when it opens, `do_off` when it
  ## closes): the tree's `tuner_changed`, which the program runs once each time it
  ## opens or closes, however it does (a step, a Tuner switch, the encoder, the menus,
  ## an editor), reading which.
  l.ctl = ""
  let t = tuner_steps_home(l.doc)
  if t == nil: return
  var xs: array[2, JsonNode]
  for n, (k, words) in [("do_on", "when it opens"), ("do_off", "when it closes")]:
    xs[n] = new_j_array()
    if t{k}.get_elems.len == 0: continue
    l.place = "the Pedal's tuner " & words
    xs[n] = l.lower_actions(t[k])
    l.place = ""
  if xs[0].len == 0 and xs[1].len == 0: return
  var x = %*{"op": "if", "cond": {"pedal": PEDAL_TUNER}, "then": xs[0]}
  if xs[1].len > 0: x["else"] = xs[1]
  @[x]

proc send_steps(l: var Lowering, gid: string, xs: JsonNode): seq[JsonNode] =
  ## The Send MIDI steps among a part's own steps (`do`, `do_on`, `do_off`):
  ## only those, on the gear's channel; the rest change things.
  var only = new_jarray()
  for x in xs.get_elems:
    if x{"op"}.get_str == "send": only.add x
  if only.len == 0: return
  l.own_channel = l.gear[gid]{"channel"}.get_int(0)
  for x in l.lower_actions(only): result.add x
  l.own_channel = 0

proc memory_refs(n: JsonNode, into: var HashSet[string]) =
  ## The memories a lowered tree reads or writes (`get`, `target`, `ref`).
  if n == nil: return
  case n.kind
  of JObject:
    for k, v in n.pairs:
      if k in ["get", "target", "ref"] and v.kind == JString: into.incl v.get_str
      memory_refs(v, into)
  of JArray:
    for x in n: memory_refs(x, into)
  else: discard

proc held_shape(c: JsonNode): seq[(string, string)] =
  ## The toggles a control turns on while it's held and off when let go (a
  ## momentary: its two states picked on press and release, or the toggle
  ## turned on and off), else none.
  let on = c{"on"}
  if on == nil or on.kind != JObject or on.len != 2 or on{"press"}.get_elems.len != 1 or
     on{"release"}.get_elems.len != 1: return
  let (a, b) = (on["press"][0], on["release"][0])
  if a{"op"}.get_str == "turn" and b{"op"}.get_str == "turn" and a{"on"} == %true and b{"on"} == %false and
     a{"gear"} == b{"gear"} and a{"part"} == b{"part"}:
    return @[(a{"gear"}.get_str, a{"part"}.get_str)]
  if a{"op"}.get_str != "pick" or b{"op"}.get_str != "pick" or a{"gear"}.get_str != PEDAL_ID or
     a{"part"} != b{"part"} or c{"states"}.get_elems.len != 2: return
  for st in c["states"]:
    for x in st{"do"}.get_elems:
      if x{"op"}.get_str != "turn": return @[]
      result.add (x{"gear"}.get_str, x{"part"}.get_str)

proc part_refs(n: JsonNode, into: var HashSet[(string, string)]) =
  ## Every gear part named in `n` ({"gear": g, "part": p}).
  if n == nil: return
  case n.kind
  of JObject:
    let (g, p) = (n{"gear"}, n{"part"})
    if g != nil and p != nil and g.kind == JString and p.kind == JString: into.incl (g.get_str, p.get_str)
    for _, v in n.pairs: part_refs(v, into)
  of JArray:
    for v in n: part_refs(v, into)
  else: discard

proc not_resent(doc: JsonNode): HashSet[(string, string)] =
  ## The parts whose state isn't sent after a boot or a rig loaded, as the
  ## pedal's records don't send theirs (UNIFIED-CONFIG.md, "Who wins"): a toggle
  ## only momentaries turn (it's off unless held: an off sent could be a tap
  ## to some gear), and a knob only expression pedals move (where the pedal
  ## stands isn't known till it moves).
  var held, jack, other: HashSet[(string, string)]
  for c in doc{"controls"}.get_elems:
    let hs = held_shape(c)
    if hs.len > 0:
      for x in hs: held.incl x
      for k, v in c.pairs:
        if k notin ["on", "states"]: part_refs(v, other)
      continue
    if c{"kind"}.get_str == "expression":
      var rest = c.copy
      var turned: seq[JsonNode]
      for a in c{"on"}{"change"}.get_elems:
        let v = a{"value"}
        if a{"op"}.get_str == "knob" and v == %*{"input": "position"}: jack.incl (a{"gear"}.get_str, a{"part"}.get_str)
        else: turned.add a
      if rest{"on"} != nil and rest["on"]{"change"} != nil: rest["on"]["change"] = %turned
      part_refs(rest, other)
      continue
    part_refs(c, other)
  for k, v in doc.pairs:
    if k in ["controls", "groups"]: continue
    part_refs(v, other)
  for _, g in doc{"groups"}.get_fields:       # (one at a time only turns them off)
    if g{"exclusive"} == nil:
      for gid, ps in g{"sets"}.get_fields:
        for pid, _ in ps.get_fields: other.incl (gid, pid)
  for x in held + jack:
    if x notin other: result.incl x

proc lower_resync(l: var Lowering, tree: JsonNode, quiet: HashSet[(string, string)]): seq[JsonNode] =
  ## The rig's state as it stands, sent (`H_RESYNC`, after a boot or a rig
  ## loaded): each toggle's message for on or off (its CC, its own Send MIDI
  ## steps), each list's chosen option's (its `send`, its Send MIDI steps),
  ## each knob's value once it's known. Nothing is changed and nothing else
  ## runs; actions and pads carry no state, and the Pedal's parts send nothing.
  ## Only parts the program uses (`tree`, lowered): a toggle a standard switch
  ## runs (`split`) is the switch's, sent with the pedal's own.
  var used: HashSet[string]
  for k, v in tree.pairs:
    if k != "state": memory_refs(v, used)
  for st in tree{"state"}.get_elems: memory_refs(st{"chosen"}, used)
  l.ctl = ""
  for gid, g in l.gear.pairs:
    if gid == PEDAL_ID: continue
    l.place = "gear '" & gid & "' (its state, sent)"
    for t in g.parts(TOGGLES):
      let m = memory_name(gid, t.part_id)
      if m notin used or (gid, t.part_id) in quiet: continue
      var on_xs, off_xs: seq[JsonNode]
      if t.has_cc:
        let ch = g["channel"].get_int
        let cc = t["cc"].get_int
        on_xs.add %*{"op": "send", "midi": routed(g, %*{"type": "cc", "channel": ch, "cc": cc,
                                                        "value": t{"on"}.get_int(127)})}
        off_xs.add %*{"op": "send", "midi": routed(g, %*{"type": "cc", "channel": ch, "cc": cc,
                                                         "value": t{"off"}.get_int(0)})}
      on_xs.add l.send_steps(gid, t{"do_on"})
      off_xs.add l.send_steps(gid, t{"do_off"})
      if on_xs.len + off_xs.len > 0:
        result.add %*{"op": "if", "cond": {"get": m}, "then": on_xs, "else": off_xs}
    for li in g.parts(LISTS):
      if memory_name(gid, li.part_id) notin used: continue
      var cases = new_jobject()
      for o in li.options:
        var xs = option_sends(g, li, o)
        xs.add l.send_steps(gid, o{"do"})
        if xs.len > 0: cases[o["id"].get_str] = %xs
      if cases.len > 0:
        result.add %*{"op": "match", "value": {"get": memory_name(gid, li.part_id)}, "cases": cases}
    for k in g.parts(KNOBS):
      let m = memory_name(gid, k.part_id)
      if g.is_number(k) or k{"cc"} == nil or m notin used or (gid, k.part_id) in quiet: continue
      result.add %*{"op": "if", "cond": {"gt": [{"get": m}, -1]},
                    "then": [{"op": "send", "midi": knob_message(g, k, %*{"get": m})}]}
  l.place = ""

proc chooses(n: JsonNode, into: var Table[string, HashSet[string]]) =
  ## Every `choose` in lowered steps: which options of which memory it can
  ## choose ("*": any, from a value or a step through).
  case n.kind
  of JObject:
    if n{"op"}.get_str == "choose":
      let t = n["target"].get_str
      let v = n{"value"}
      discard into.has_key_or_put(t, init_hash_set[string]())
      into[t].incl(if v != nil and v.kind == JString: v.get_str else: "*")
    for k, v in n.pairs:
      if k != "chosen": chooses(v, into)
  of JArray:
    for v in n: chooses(v, into)
  else: discard

proc prune_chosen(l: var Lowering, tree: JsonNode) =
  ## Keep the chosen steps of options something can choose (and those of
  ## options those steps choose): a list only ever picked by one switch
  ## stores only that option's.
  var reach: Table[string, HashSet[string]]
  chooses(tree, reach)                  # (a memory's own chosen steps aren't walked)
  # Pages change from outside the program too (the encoder's Page use, the editor's page
  # tabs): every page's steps are kept.
  reach.mget_or_put(PAGE_STATE, init_hash_set[string]()).incl "*"
  var by_id: Table[string, JsonNode]
  for st in l.states:
    if st{"chosen"} != nil: by_id[st["id"].get_str] = st
  var done: Table[string, HashSet[string]]
  var changed = true
  while changed:
    changed = false
    for id, opts in reach.pairs:
      if id notin by_id: continue
      for o, xs in by_id[id]["chosen"].pairs:
        if ("*" in opts or o in opts) and o notin done.mget_or_put(id, init_hash_set[string]()):
          done[id].incl o
          var more: Table[string, HashSet[string]]
          chooses(xs, more)
          for t, os in more.pairs:
            for x in os:
              if x notin reach.mget_or_put(t, init_hash_set[string]()):
                reach[t].incl x
                changed = true
      if changed: break
  for id, st in by_id:
    var kept = new_jobject()
    for o, xs in st["chosen"].pairs:
      if o in done.get_or_default(id): kept[o] = xs
    if kept.len > 0: st["chosen"] = kept
    else: st.delete "chosen"

proc quiet_sets(l: Lowering, m, oid: string): JsonNode =
  ## A list's memory set to an option, quietly, and the states following it with it.
  result = %*[{"op": "set", "target": m, "value": oid}]
  for (fm, by_option) in l.list_follow.get_or_default(m):
    if oid in by_option: result.add %*{"op": "set", "target": fm, "value": by_option[oid]}

proc follows_handlers(l: Lowering): seq[JsonNode] =
  ## Gear that `follows`: what it sends the pedal (a toggle's CC with its on
  ## or off value, an option's PC or CC value, a knob's CC) updates the
  ## pedal's memory of it, sending nothing (FIRMWARE-CHANGES 7).
  for gid, g in l.gear.pairs:
    if not g{"follows"}.get_bool(false): continue
    let ch = g["channel"].get_int
    var cc_cases = new_jarray()
    for t in g.parts(TOGGLES):
      if not t.has_cc: continue
      let s = memory_name(gid, t.part_id)
      var on_sets = @[%*{"op": "set", "target": s, "value": true}]
      var off_sets = @[%*{"op": "set", "target": s, "value": false}]
      for (m, on_v, off_v) in l.follow_sync.get_or_default(s):   # states following it
        on_sets.add %*{"op": "set", "target": m, "value": on_v}
        off_sets.add %*{"op": "set", "target": m, "value": off_v}
      cc_cases.add %*{"match": t["cc"].get_int, "do": [
        {"op": "if", "cond": {"eq": [{"input": "value"}, t{"on"}.get_int(127)]},
         "then": on_sets,
         "else": [{"op": "if", "cond": {"eq": [{"input": "value"}, t{"off"}.get_int(0)]},
                   "then": off_sets}]}]}
    for k in g.parts(KNOBS):
      if k{"cc"} == nil: continue
      let c = %*{"match": k["cc"].get_int,
                 "do": [{"op": "set", "target": memory_name(gid, k.part_id), "value": {"input": "value"}}]}
      if k{"channel"} != nil and k["channel"].get_int != ch:    # a knob on a channel of its own
        result.add %*{"event": "cc", "channel": k["channel"].get_int, "cases": [c]}
      else: cc_cases.add c
    for li in g.parts(LISTS):
      let how = li{"send"}
      if how == nil: continue
      let m = memory_name(gid, li.part_id)
      var picks = new_jarray()
      for o in li.options:
        if o{"value"} == nil: continue
        picks.add %*{"op": "if", "cond": {"eq": [{"input": "value"}, o["value"].get_int]},
                     "then": l.quiet_sets(m, o["id"].get_str)}
      if how.kind == JString and how.get_str == "pc":
        var pc_cases = new_jarray()
        for o in li.options:
          if o{"value"} != nil:
            pc_cases.add %*{"match": o["value"].get_int, "do": l.quiet_sets(m, o["id"].get_str)}
        if pc_cases.len > 0: result.add %*{"event": "pc", "channel": ch, "cases": pc_cases}
      elif how.kind == JObject and how{"cc"} != nil and picks.len > 0:
        cc_cases.add %*{"match": how["cc"].get_int, "do": picks}
    if cc_cases.len > 0: result.add %*{"event": "cc", "channel": ch, "cases": cc_cases}

proc pad_handlers(l: var Lowering): seq[JsonNode] =
  ## A pad's color message (a Note On on its note, any channel: PADS.md)
  ## sets its memory, the channel's behavior (0-based) times 128 plus the
  ## velocity; velocity 0 or a Note Off: 0. When that changes it, the pad's
  ## own steps run (When its color changes).
  let heard = %*{"cond": [{"when": {"eq": [{"input": "value"}, 0]}, "then": 0}],
                 "else": {"add": [{"scale": [{"sub": [{"input": "channel"}, 1]}, 0, PAD_CHANNEL_SPAN]},
                                  {"input": "value"}]}}
  l.ctl = ""
  for m, (gid, p) in l.pads:
    var then = @[%*{"op": "set", "target": m, "value": heard}]
    if p{"do"}.get_elems.len > 0:
      l.place = "gear '" & gid & "': pad '" & p.part_id & "' when its color changes"
      l.own_channel = l.gear[gid]{"channel"}.get_int(0)
      l.release_extra = @[]
      for x in l.lower_actions(p["do"]): then.add x
      l.place = ""
      l.own_channel = 0
    result.add %*{"event": "note", "cases": [{"match": p.pad_note, "do": [
      {"op": "if", "cond": {"ne": [{"get": m}, heard]}, "then": then}]}]}

proc status_of(l: var Lowering, doc: JsonNode): JsonNode =
  ## What the pedal's status says (FIRMWARE-CHANGES 16, 18): the page and its
  ## name, the groups marked `show` with when the rig is in each, and every
  ## knob's name by its message, for "Delay Mix 64" when a knob moves.
  result = new_jobject()
  if l.pages.len > 1:
    var names = new_jarray()
    for p in doc{"pages"}.get_elems: names.add %p{"name"}.get_str(p["id"].get_str)
    result["page"] = %PAGE_STATE
    result["page_names"] = names
  var shown = new_jarray()
  for id, g in l.groups:
    if g{"show"}.get_bool(false):
      shown.add %*{"name": g{"name"}.get_str(id), "when": l.group_cond(id)}
  if shown.len > 0: result["groups"] = shown
  var knobs = new_jarray()
  for id, g in l.gear:
    for k in g.parts(KNOBS):
      if k{"cc"} == nil: continue
      let gname = g{"name"}.get_str(id)
      let kname = k{"name"}.get_str(k{"id"}.get_str)
      knobs.add %*{"channel": k{"channel"}.get_int(g{"channel"}.get_int(1)), "cc": k["cc"].get_int,
                   "name": (if kname == "": gname else: gname & " " & kname)}
  if knobs.len > 0: result["knobs"] = knobs
  if result.len == 0: result = nil

proc check_document*(doc: JsonNode) =
  ## Refuse a document with a key nothing reads, a list given as an object or
  ## a color past its palette (`keys.check_keys`), saying where.
  let bad = check_keys(doc, doc_palette(doc).count)
  if bad != "": fail(bad)
  let t = doc{"tempo"}
  if t != nil and (t.kind != JInt or t.get_int notin TEMPO_LO .. TEMPO_HI):
    fail("tempo: the rig's tempo is a number of BPM, " & $TEMPO_LO & " to " & $TEMPO_HI)
  let co = doc{"clock_out"}
  if co != nil:
    if co.kind != JArray: fail("clock_out: a list of where the pedal sends MIDI clock (\"usb\", \"din\", \"wireless\")")
    for p in co:
      if p.kind != JString or p.get_str notin ["usb", "din", "wireless"]:
        fail("clock_out: the pedal sends MIDI clock on \"usb\", \"din\" or \"wireless\" (not " & $p & ")")

proc lower_dials(l: var Lowering, doc: JsonNode): tuple[controllers, dials: JsonNode] =
  ## The controllers the rig plays (CONTROLLERS.md): each one's dialect,
  ## channel, dials' encoding and name (its gear's); and each dial, fader or encoder with the
  ## knobs it turns, as knobs a switch edits (`params`: each one value with its
  ## knob's memory, over its range or the control's), or the pedal control it's
  ## the same as.
  result = (new_jarray(), new_jarray())
  for gid, k in l.controllers:
    let g = l.gear[gid]
    var x = %*{"dialect": g{"controller"}.get_str("akai"), "channel": g["channel"].get_int,
               "encoding": g{"encoding"}.get_str("absolute"), "name": g{"name"}.get_str(gid)}
    if g.gear_pages.len >= 2:          # its own pages (CONTROLLERS.md, "Pages"): the memory, their names
      x["page"] = %memory_name(gid, PEDAL_PAGE)
      var names = new_jarray()
      for p in g["pages"].get_elems: names.add %p{"name"}.get_str(p{"id"}.get_str)
      x["page_names"] = names
    result.controllers.add x
  var seen: seq[(int, int, int)]       # (channel, CC, page: -1 every page)
  for c in doc{"controls"}.get_elems:
    if not c.is_dial_control: continue
    let kind = c["kind"].get_str
    let id = dial_control_id(c)
    # Its own on a page (CONTROLLERS.md, "Pages"): the pedal turns this page's knobs with it.
    var page = -1
    let pages = gear_pages(l.gear.get_or_default(c{"gear"}.get_str))
    if c{"page"} != nil and pages.len > 1:
      page = pages.find(c["page"].get_str)
      if page < 0: fail(id & ": '" & c{"gear"}.get_str & "' has no page '" & c["page"].get_str & "'")
    let pk = case kind
      of "dial": DIALS
      of "fader": FADERS
      else: ENCODERS
    let (gid, g, d) = l.part_of(c, "gear", pk, id)
    if gid == PEDAL_ID: fail(id & ": the Pedal has no " & kind & "s")
    for key in ["cc", "push_cc"]:
      if d{key} == nil: continue
      let (ch, cc) = (g["channel"].get_int, d[key].get_int)
      for (sch, scc, spg) in seen:
        if sch != ch or scc != cc: continue
        if spg == page: fail(id & ": another knob, fader or encoder sends CC " & $cc & " on channel " & $ch &
                             (if page >= 0: " on page '" & pages[page] & "'" else: ""))
        if spg < 0 or page < 0: fail(id & ": the same on every page, and also on some pages")
      seen.add (ch, cc, page)
    var x = %*{"kind": kind, "controller": l.controllers[gid], "cc": d["cc"].get_int}
    if page >= 0: x["page"] = %page
    if d{"push_cc"} != nil: x["push_cc"] = d["push_cc"]
    l.ctl = id
    if c.same_as != nil:
      for key in ["on", "range"]:
        if c{key} != nil: fail(id & ": it mirrors " & same_text(c.same_as) & ", so it has no `" & key & "` of its own")
      x["same"] = l.same_target(c, id)
      if x["same"]["kind"].get_str == "expression":   # (the knob the jack turns first: its popup's name)
        for e in l.every.get_elems:
          if e{"kind"}.get_str == "expression" and e{"index"}.get_int(0) == x["same"]["index"].get_int:
            let a = e{"on"}{"change"}{0}
            if a == nil or a{"op"}.get_str != "knob": continue
            let kn = l.gear.get_or_default(a{"gear"}.get_str).find_in(KNOBS, a{"part"}.get_str)
            if kn != nil:
              x["name"] = %kn{"name"}.get_str(kn.part_id)
              break
      result.dials.add x
      continue
    var lo, hi = -1                  # (the control's range, or each knob's own)
    if c{"range"} != nil:
      let r = c["range"]
      if r.kind != JArray or r.len != 2 or r[0].kind != JInt or r[1].kind != JInt: fail(id & ": a range is [min, max]")
      (lo, hi) = (r[0].get_int.clamp(0, 127), r[1].get_int.clamp(0, 127))
    for ev, _ in c{"on"}.get_fields:
      if ev != "change": fail(id & ": a " & kind & " has only `change` (the knobs it turns), not `" & ev & "`")
    var params = new_jarray()
    for a in c{"on"}{"change"}.get_elems:
      if a{"op"}.get_str != "knob" or a{"value"} != %*{"input": "position"}:
        fail(id & ": its steps are the knobs it turns ({\"op\": \"knob\", \"gear\", \"part\", " &
             "\"value\": {\"input\": \"position\"}}), as an expression pedal's")
      let (kgid, kg, kn) = l.part_of(a, "gear", KNOBS, id & "/change")
      if kn.is_builtin or kg.is_number(kn):
        fail(id & "/change: '" & kgid & "." & kn.part_id & "' has no CC; a " & kind & " turns a gear's knob, which sends it")
      let (klo, khi) = (kn.knob_lo, kn.knob_hi)
      let name = kn{"name"}.get_str(kn.part_id)
      params.add %*{"id": kn.part_id, "label": name, "short": name,
                    "midi": routed(kg, %*{"type": "cc", "channel": kn{"channel"}.get_int(kg{"channel"}.get_int(1)),
                                          "cc": kn["cc"].get_int}),
                    "min": (if lo < 0: klo else: lo.clamp(klo, khi)), "max": (if lo < 0: khi else: hi.clamp(klo, khi)),
                    "default": kn{"start"}.get_int(middle(klo, khi)),
                    "state": memory_name(kgid, kn.part_id)}
    x["params"] = params
    result.dials.add x
  l.ctl = ""

proc lower_doc(doc: JsonNode, every: JsonNode): JsonNode

proc lower*(doc: JsonNode, every: JsonNode = nil): JsonNode =
  ## A v1 document as a v0.2 tree. Raises LowerError on anything that names
  ## what isn't there, or leaves out what's needed (a missing key, or one of the
  ## wrong kind, says so: never a crash).
  try: lower_doc(doc, if every != nil: every else: doc{"controls"})
  except KeyError as e:
    fail("something needed is missing (" & e.msg & "): see SCHEMA-V1 for what each part takes")
  except JsonKindError as e:
    fail("a value of the wrong kind (" & e.msg & "): a list where a list goes, an object where an object goes")

proc lower_doc(doc: JsonNode, every: JsonNode): JsonNode =
  let bad = version_error(doc)
  if bad != "": fail(bad)
  check_document(doc)
  var l = Lowering(doc: doc, every: every, bindings: new_jobject(), palette: doc_palette(doc), off_level: rig_off_level(doc),
                   hold_ms: doc{"hold_ms"}.get_int(DEFAULT_HOLD_MS))
  for p in doc{"pages"}.get_elems:
    let pid = p["id"].get_str
    if pid in l.pages: fail("page '" & pid & "' twice")
    l.pages.add pid
  l.gear[PEDAL_ID] = pedal_gear(doc)       # the Pedal: always there, its built-in parts first
  for id, g in doc{"gear"}.get_fields:
    if id != PEDAL_ID: l.gear[id] = g
  var numbers: seq[int]
  for id, g in doc{"groups"}.get_fields:
    if id in l.gear: fail("'" & id & "' is both gear and a group")
    # (its controls, a footswitch's or a controller's, set to what they stand for: dsl/SCHEMA-V1.md §3)
    let (sets, why) = resolved_sets(doc, g)
    if why != "": fail("group '" & id & "': " & why)
    var g = g.copy
    g["sets"] = sets
    l.groups[id] = g
    let ex = g{"exclusive"}
    if ex == nil or ex == %false: continue
    if ex.kind == JInt:
      if ex.get_int notin 1 .. MAX_SWITCH_GROUPS:
        fail("group '" & id & "': `exclusive` is true or the pedal's group, 1.." & $MAX_SWITCH_GROUPS)
      if ex.get_int in numbers: fail("group '" & id & "': the pedal's group " & $ex.get_int & " is another group's too")
      numbers.add ex.get_int
    elif ex.kind != JBool: fail("group '" & id & "': `exclusive` is true or the pedal's group, 1.." & $MAX_SWITCH_GROUPS)
    var members: seq[RadioMember]                # (its toggles, one at a time: a footswitch's, the one it turns;
    for x in exclusive_members(doc, doc["groups"][id]):   # a two-state switch's own states)
      let gd = l.gear.get_or_default(x.gear)
      if gd == nil: continue
      if x.on == "" and gd.find_in(TOGGLES, x.part) != nil and not (x.gear == PEDAL_ID and x.part == PEDAL_TUNER):
        members.add x
      elif x.on != "" and gd.find_in(LISTS, x.part) != nil:
        members.add x
        l.radio_states[memory_name(x.gear, x.part)] = x
    for x in members:
      let m = memory_name(x.gear, x.part)
      var others = l.one_at_a_time.get_or_default(m)
      for y in members:
        if (y.gear, y.part) != (x.gear, x.part) and not others.any_it((it.gear, it.part) == (y.gear, y.part)): others.add y
      l.one_at_a_time[m] = others
  for c in doc{"controls"}.get_elems:
    if c{"kind"}.get_str == "pad": l.played.incl c{"gear"}.get_str & "/" & c{"part"}.get_str
  for gid in doc{"gear"}.get_fields.keys:      # the controllers, in the gear's order (CONTROLLERS.md)
    for c in doc{"controls"}.get_elems:
      if c.is_controller_control and c{"gear"}.get_str == gid and gid notin l.controllers:
        l.controllers[gid] = l.controllers.len
  l.lower_gear()
  l.lower_states()
  let loop = find_loop(doc)
  if loop.len > 0: fail(loop_text(doc, loop))
  for id, gr in l.groups:                  # no group sets what's only read (the battery, power)
    for pid, _ in gr{"sets"}{PEDAL_ID}.get_fields:
      if is_read_only_part(PEDAL_ID, pid): fail("group '" & id & "': the Pedal's '" & pid & "' is only read, never set")
    # what it sets, each the right kind of value (used or not: a group is checked as written)
    for gid, ps in gr{"sets"}.get_fields:
      if gid notin l.gear: continue        # (gear that's gone: the group is left out)
      for pid, v in ps.get_fields:
        let g = l.gear[gid]
        case g.part_kind(pid)
        of TOGGLES:
          if v.kind != JBool: fail("group '" & id & "': " & gid & "." & pid & " is true or false (not " & $v & ")")
        of LISTS:
          if v.kind != JString or v.get_str notin g.find_part(pid).option_ids:
            fail("group '" & id & "': " & gid & "." & pid & " is one of its options' ids (not " & $v & ")")
        of KNOBS:
          if v.kind != JInt: fail("group '" & id & "': " & gid & "." & pid & " is a number (not " & $v & ")")
        else: discard
  for t in doc{"timers"}.get_elems:
    let id = t{"id"}.get_str
    if id == "" or '.' in id: fail("timer '" & id & "': an id without '.'")
    if id in l.timers: fail("timer '" & id & "' twice")
    l.timers[id] = t
  if l.pages.len > 1:
    # the pedal starts on the first page
    l.states.add %*{"id": PAGE_STATE, "type": "enum", "values": l.pages, "default": l.pages[0]}
  l.lower_sweeps()                       # (before any steps: a knob's writes stop its sweep)
  l.lower_kept()
  l.lower_chosen()
  l.lower_toggle_steps()
  # controls by slot (kind and index), in order; a slot is one control, or one per page
  var slots: seq[(string, seq[JsonNode])]
  for c in doc{"controls"}.get_elems:
    if c.is_dial_control: continue      # (a controller's dial, fader or encoder: `lower_dials`)
    let k = slot_key(c)
    var found = false
    for s in slots.mitems:
      if s[0] == k:
        s[1].add c
        found = true
    if not found: slots.add (k, @[c])
  # Mirrors of one page's control (`lower_mirror`) after the rest: what they copy first.
  var order: seq[int]
  for pass in 0 .. 1:
    for n, (_, cs) in slots:
      if (pass == 1) == cs.any_it(it.same_as != nil): order.add n
  var lowered = new_seq[JsonNode](slots.len)
  for n in order:
    let (k, cs) = slots[n]
    let paged = cs.filter_it(it{"page"} != nil)
    # A switch with a double-tap (on any of its pages) has its press held back
    # for the window, so its held timers, started by the press, start that much
    # shorter. Held steps shorter than the window come with the press.
    let doubletap = if paged.len > 0: cs.any_it(it{"on"}{"doubletap"} != nil)
                    else: cs.any_it(it{"on"}{"doubletap"}.get_elems.len > 0)
    l.press_late = if doubletap: DOUBLETAP_MS else: 0
    let pages = l.owner_pages(cs[0]).pages
    if pages.len < 2:
      if cs.len > 1: fail(k & ": more than one control for it, and " & page_word(l.owner_pages(cs[0]).owner) & " has one page")
      lowered[n] = l.lower_mirror(cs[0])
      l.page_low[k & " @*"] = lowered[n]
    elif paged.len == 0:
      if cs.len > 1: fail(k & ": more than one control for it")
      lowered[n] = l.lower_mirror(cs[0])
      l.page_low[k & " @*"] = lowered[n]
    else:
      if paged.len != cs.len: fail(k & ": the same on every page, and also on some pages")
      lowered[n] = l.lower_slot(cs)
  var controls = new_jarray()
  for x in lowered: controls.add x
  var on_midi = new_jarray()
  for h in l.follows_handlers: on_midi.add h        # what gear says about itself comes first
  for h in l.pad_handlers: on_midi.add h            # (a pad's color too)
  for h in doc{"on_midi"}.get_elems:
    var x = h.copy
    var cases = new_jarray()
    for cs in h{"cases"}.get_elems:
      var y = cs.copy
      y["do"] = l.lower_actions(cs["do"])
      cases.add y
    x["cases"] = cases
    on_midi.add x
  # The document's start steps: once, when the pedal starts.
  l.ctl = ""
  l.release_extra = @[]
  let start = l.lower_actions(doc{"start"})
  let touched = l.lower_actions(doc{"touched"})
  let power_changed = l.lower_actions(doc{"power_changed"})
  let tuner_changed = l.lower_tuner_steps()
  var timers = new_jarray()
  for id, t in l.timers: timers.add %*{"id": id, "do": l.lower_actions(t{"do"})}
  for m in l.swept.keys: timers.add %*{"id": sweep_name(m, ""), "do": l.sweep_tick(m)}
  # Each group as the steps that apply it, for the editor's Play (SysEx DO):
  # what an `apply` step does, run by the group's id.
  var applies = new_jarray()
  # (One that can't be applied is left out: nothing else stops for it.)
  for id in l.groups.keys:
    try: applies.add %*{"id": id, "do": l.lower_actions(%*[{"op": "apply", "group": id}])}
    except LowerError: discard
  for gid in l.controllers.keys:             # ...and a controller to each of its pages (its tabs: `<gear>.page=<page>`)
    for p in gear_pages(l.gear[gid]):
      applies.add %*{"id": memory_name(gid, PEDAL_PAGE) & "=" & p,
                     "do": l.lower_actions(%*[{"op": "pick", "gear": gid, "part": PEDAL_PAGE, "option": p}])}
  result = %*{"icapn_dsl": "0.2", "device": {"name": doc{"name"}.get_str("iCap'n")}}
  if l.bindings.len > 0: result["bindings"] = l.bindings
  if l.states.len > 0: result["state"] = %l.states
  result["param_edit"] = %*{"enabled": true, "enter": "hold", "hold_ms": l.hold_ms}   # (the rig's one hold time)
  result["controls"] = controls
  if on_midi.len > 0: result["on_midi"] = on_midi
  if start.len > 0: result["start"] = start
  if touched.len > 0: result["touched"] = touched
  if power_changed.len > 0: result["power_changed"] = power_changed
  if tuner_changed.len > 0: result["tuner_changed"] = %tuner_changed
  if timers.len > 0: result["timers"] = timers
  if applies.len > 0: result["applies"] = applies
  let status = l.status_of(doc)
  if status != nil: result["status"] = status
  let (ctls, dials) = l.lower_dials(doc)
  if ctls.len > 0: result["controllers"] = ctls
  if dials.len > 0: result["dials"] = dials
  l.prune_chosen(result)
  let resync = l.lower_resync(result, not_resent(doc))
  if resync.len > 0: result["resync"] = %resync
