## Add gear: picking gear from the gear list (the library, `known_gear`) by search, the
## picker's sections, and what each device has, for its line. Pure, no browser
## (tests/test_editor_model.nim runs it natively); the view is main/gear_list.nim's `gear_picker`.
##
## Sections (ADVANCED-EDITOR.md, "Adding gear"):
## - **Controllers**: gear the pedal reads and lights back (a MiniLab 3, Akai pads);
## - **Gear to control**: every other device in the list, found by search;
## - **Set it up yourself**: the starters (`model.TEMPLATES`), named as searched.
##
## Search: every word typed must match something of the device (its model, brand, title,
## name), each word's letters and digits alone so "gp200", "gp 200" and "GP-200" meet;
## scored by how well, the device's recent use and whether it's one of ours (`detailed`).

import std/[json, strutils, algorithm, tables]
import ./model
from ./gear_library_data import GEAR_LIBRARY

type Hit* = tuple[k: int, score: int]

proc squash(s: string): string =
  ## Its letters and digits only, lowercase: "HX Stomp" is "hxstomp".
  for c in s.to_lower_ascii:
    if c in {'a'..'z', '0'..'9'}: result.add c

proc squash_words*(s: string): string = squash(s)
  ## Its letters and digits only, lowercase.

proc words_of*(s: string): seq[string] =
  ## Its words, lowercase, split at anything not a letter or digit.
  var w = ""
  for c in s.to_lower_ascii:
    if c in {'a'..'z', '0'..'9'}: w.add c
    elif w != "":
      result.add w
      w = ""
  if w != "": result.add w

var gear_cache: Table[int, JsonNode]

proc listed_gear*(k: int): JsonNode =
  ## Device `k`'s gear (expanded once, kept).
  if k notin gear_cache: gear_cache[k] = parse_json(known_gear_json(k))
  gear_cache[k]

proc detailed*(k: int): bool =
  ## One of our records (db/gear): presets, setup notes, sources; not only OpenMIDI's.
  ($GEAR_LIBRARY[k].gear).starts_with("{")

proc is_controller*(k: int): bool =
  ## Gear the pedal plays and lights back: a controller (its pads, knobs, faders).
  if not detailed(k): return false
  let g = listed_gear(k)
  g{"controller"} != nil or g.pads.len > 0 or g.dials.len > 0

proc counted(n: int, one, many: string): string =
  if n == 1: "1 " & one else: $n & " " & many

proc has_line*(k: int): string =
  ## What device `k` has, in a line: "Presets · Snapshots · 3 on/off · 5 knobs".
  let g = listed_gear(k)
  var bits: seq[string]
  var other_lists = 0
  for l in g.lists:
    let n = l.name_of("").to_lower_ascii
    let named = if n in ["preset", "presets", "patch", "patches", "program", "programs"]: "Presets"
                elif n in ["snapshot", "snapshots"]: "Snapshots"
                elif n in ["scene", "scenes"]: "Scenes"
                elif n in ["channel", "channels"]: "Channels"
                else: ""
    if named == "": inc other_lists
    elif named notin bits: bits.add named          # (two preset lists: "Presets" once)
    else: inc other_lists
  if other_lists > 0: bits.add counted(other_lists, "list", "lists")
  if g.toggles.len > 0: bits.add $g.toggles.len & " on/off"
  if g.knobs.len > 0: bits.add counted(g.knobs.len, "knob", "knobs")
  if g.actions.len > 0: bits.add counted(g.actions.len, "action", "actions")
  if g.dials.len > 0: bits.add counted(g.dials.len, "knob", "knobs")
  if g.faders.len > 0: bits.add counted(g.faders.len, "fader", "faders")
  if g.pads.len > 0: bits.add counted(g.pads.len, "pad", "pads")
  bits.join(" · ")

proc lights_back*(k: int): string =
  ## What a controller shows of the pedal's: "Lights its pads · Names on its screen".
  let c = listed_gear(k){"controller"}.get_str
  if c == "minilab3": "Lights its pads · Names on its screen"
  elif listed_gear(k).pads.len > 0: "Lights its pads"
  else: ""

proc word_score(q: string, dv: KnownDevice): int =
  ## How well one word typed matches the device (0: not at all).
  let model_words = words_of(dv.model)
  let brand_words = words_of(dv.brand)
  for w in model_words:
    if w == q: return 100
  if squash(dv.model).starts_with(q) or squash(dv.title).starts_with(q): return 80
  let tw = words_of(dv.title)
  for i in 1 ..< tw.len:                             # (from a word on: "axefx" in "Fractal Audio Axe-Fx III")
    if tw[i ..^ 1].join("").starts_with(q) and q.len > tw[i].len: return 75
  for w in model_words:
    if w.starts_with(q): return 70
  for w in words_of(dv.name):
    if w.starts_with(q): return 60
  for w in brand_words:
    if w == q: return 45
    if w.starts_with(q): return 40
  if squash(dv.brand).starts_with(q): return 40
  if q.len >= 3 and q in squash(dv.title): return 15
  0

proc search*(query: string, recent: seq[string] = @[], controllers = true): seq[Hit] =
  ## The devices matching every word typed, best first (ties: the shorter title, then A–Z).
  ## Empty: none. `controllers`: controllers too.
  let qs = words_of(query)
  if qs.len == 0: return
  let joined = squash(query)
  for k, dv in known_devices:
    if not controllers and is_controller(k): continue
    var total = 0
    var all = true
    for q in qs:
      let s = word_score(q, dv)
      if s == 0:
        all = false
        break
      total += s
    if not all and qs.len > 1 and joined.len >= 3 and squash(dv.title).contains(joined):
      all = true                                     # ("hx stomp" as "hxstomp", "axe fx" as "axefx")
      total = 60 * qs.len
    if not all: continue
    if dv.id in recent: total += 30
    if detailed(k): total += 15
    if dv.featured: total += 10
    result.add (k, total)
  result.sort(proc (a, b: Hit): int =
    result = cmp(b.score, a.score)
    if result == 0: result = cmp(known_devices[a.k].title.len, known_devices[b.k].title.len)
    if result == 0: result = cmp(known_devices[a.k].title.to_lower_ascii, known_devices[b.k].title.to_lower_ascii))

proc controllers*(): seq[int] =
  ## The controllers in the list, in its order.
  for k in 0 ..< known_devices.len:
    if is_controller(k): result.add k

proc popular*(): seq[int] =
  ## The featured devices that aren't controllers.
  for k, dv in known_devices:
    if dv.featured and not is_controller(k): result.add k

proc title_case*(s: string): string =
  ## A name from words typed: "bluguitar amp1" is "Bluguitar Amp1".
  for w in s.strip.split_whitespace:
    if result != "": result.add ' '
    result.add w[0].to_upper_ascii & w[1 .. ^1]
