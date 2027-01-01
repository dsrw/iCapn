## The rules compiler and a simulated pedal for the web editor: the same Nim
## the firmware runs (`rules/compiler`, `rules/runtime`, `rules/gestures`,
## `rules/player`), compiled to JS.
##
##   nim js -d:release --hints:off -o:web/editor/icapn.js web/editor/bridge.nim
##
## Exposes `window.icapn` (see `install` at the bottom).
##
## The text is a document (dsl/SCHEMA-V1.md). Here every control runs in
## the program, lowered whole: a standard control (one `split` would leave to
## the pedal's own settings) does the same thing either way.

import std/[json, jsffi, strutils]
import ../../src/icaptain/rules/[document, player]
import ../../src/icaptain/models/midi

const SIM_SWITCHES = 10
const SIM_PEDALS = 2

var sim: Player
var sim_syms: Symbols
var sim_loaded = false

proc bytes_of(s: string): seq[int] =
  for c in s: result.add ord(c)

proc string_of(b: JsObject): string =
  for x in b.to(seq[int]): result.add char(x and 0xFF)

proc to_js_strings(xs: seq[string]): JsObject =
  result = new_js_object()
  var a: seq[cstring]
  for x in xs: a.add cstring(x)
  result = to_js(a)

proc program_of(doc: JsonNode): (seq[uint8], Symbols) =
  ## The whole document as one program (a v0.2 tree compiles as it is).
  if doc{"icapn"} != nil: compile(lower(doc)) else: compile(doc)

proc js_compile(text: cstring): JsObject =
  ## {ok, error, bytes, controls: [{id, kind, index}], states, timers,
  ##  advanced: ["switch 3", ...], standard: [...]}
  result = new_js_object()
  try:
    let doc = parse_json($text)
    var adv, std: seq[cstring]
    if doc{"icapn"} != nil:
      let sp = split(doc, new_j_object())
      for c in doc{"controls"}.get_elems:
        let kind = c{"kind"}.get_str
        let what = if kind == "encoder": "encoder" else: kind & " " & $c{"index"}.get_int(0)
        if what in sp.advanced:
          if cstring(what) notin adv: adv.add cstring(what)
        elif cstring(what) notin std: std.add cstring(what)
    result.advanced = to_js(adv)
    result.standard = to_js(std)
    let (bytes, syms) = program_of(doc)
    let prog = Program.init(bytes)
    let bad = prog.verify
    if bad != "":
      result.ok = false
      result.error = cstring("internal: program failed verification: " & bad)
      return
    result.ok = true
    var b: seq[int]
    for x in bytes: b.add int(x)
    result.bytes = to_js(b)
    var ctls: seq[JsObject]
    for c in 0 ..< syms.controls.len:
      let o = new_js_object()
      o.id = cstring(syms.controls[c])
      o.kind = cstring(($prog.ctl_kind(c)).replace("CK_", "").to_lower_ascii)
      o.index = prog.ctl_index(c)
      o.params = prog.ctl_params(c)
      ctls.add o
    result.controls = to_js(ctls)
    result.states = to_js_strings(syms.states)
    result.timers = to_js_strings(syms.timers)
    result["codeWords"] = prog.hdr(H_CODE_LEN)
  except JsonParsingError as e:
    result.ok = false
    result.error = cstring("JSON: " & e.msg)
  except CatchableError as e:
    result.ok = false
    result.error = cstring(e.msg)

proc js_load(text: cstring): JsObject =
  ## Compile and start the simulated pedal from it.
  result = js_compile(text)
  if not result.ok.to(bool): return
  let (bytes, syms) = program_of(parse_json($text))
  sim = Player.init(Program.init(bytes), SIM_SWITCHES, SIM_PEDALS)
  sim.power_on()                     # a fresh load is the pedal starting
  sim_syms = syms
  sim_loaded = true

proc js_edge(i: int, down: bool, now: float) =
  if sim_loaded and i in 0 ..< SIM_SWITCHES: sim.switch_edge(i, down, int64(now))

proc js_tick(now: float) =
  if sim_loaded: sim.tick(int64(now))

proc js_encoder(delta: int) =
  if sim_loaded: sim.encoder_rotate(delta)

proc js_click() =
  if sim_loaded: sim.encoder_click()

proc js_expression(j, position: int) =
  if sim_loaded: sim.expression_input(j, position)

proc js_midi_in(kind: cstring, channel, number, value: int) =
  if not sim_loaded: return
  let m = case $kind
    of "pc": program_change(channel, uint8(number))
    of "note": note_on(channel, uint8(number), uint8(value))
    else: cc(channel, uint8(number), uint8(value))
  sim.midi_in(m)

proc js_take_midi(): JsObject =
  ## Sent MIDI as text lines.
  var lines: seq[cstring]
  if sim_loaded:
    for m in sim.take_midi():
      let s = case m.kind
        of MIDI_CC: "CC " & $m.data1 & " = " & $m.data2
        of MIDI_PROGRAM_CHANGE: "PC " & $m.data1
        of MIDI_NOTE_ON: "Note on " & $m.data1 & " vel " & $m.data2
        of MIDI_NOTE_OFF: "Note off " & $m.data1
        of MIDI_REALTIME: realtime_name(m.data1)
      lines.add cstring("ch" & $m.channel & "  " & s)
  to_js(lines)

proc js_leds(now: float): JsObject =
  ## Per switch: {color: "#rrggbb" (blink applied), label}.
  var out_leds: seq[JsObject]
  for i in 0 ..< SIM_SWITCHES:
    let o = new_js_object()
    if sim_loaded:
      let c = sim.switch_led(i, int64(now))
      o.color = cstring("#" & to_hex(int(c.r), 2) & to_hex(int(c.g), 2) & to_hex(int(c.b), 2))
      o.label = cstring(sim.switch_label(i))
    else:
      o.color = cstring("#000000")
      o.label = cstring("")
    out_leds.add o
  to_js(out_leds)

proc js_states(): JsObject =
  var xs: seq[JsObject]
  if sim_loaded:
    for s, id in sim_syms.states:
      let o = new_js_object()
      o.id = cstring(id)
      let v = sim.rt.value(s)
      o.value = cstring(case sim_syms.state_types[s]
        of ST_BOOL: (if v != 0: "true" else: "false")
        of ST_INT: $v
        of ST_ENUM: sim_syms.enum_values[s][v])
      xs.add o
  to_js(xs)

proc js_edit(): JsObject =
  ## The param being edited, or null.
  if not sim_loaded or sim.rt.editing < 0: return js_null
  let (label, value) = sim.rt.edit_status
  result = new_js_object()
  result.label = cstring(label)
  result.value = value

proc js_next_due(): float =
  if sim_loaded: float(sim.next_due) else: -1.0

proc js_split(text: cstring, blob: JsObject): JsObject =
  ## The document against the pedal's config blob (bytes): {ok, error,
  ## config: bytes, program: bytes (empty: clear the pedal's), advanced}.
  result = new_js_object()
  try:
    let parts = blob_parts(string_of(blob))
    if parts.len < 3: raise new_exception(DocumentError, "the pedal's config is incomplete")
    let doc = parse_json($text)
    let sp = split(doc, parse_json(parts[1]))
    let system = system_for(parse_json(parts[0]), doc, sp)
    result.config = to_js(bytes_of(build_blob($system, sp.controls, palette_for(doc), sp.source)))
    var prog: seq[int]
    for b in sp.program: prog.add int(b)
    result.program = to_js(prog)
    var adv: seq[cstring]
    for a in sp.advanced: adv.add cstring(a)
    result.advanced = to_js(adv)
    result.ok = true
  except CatchableError as e:
    result.ok = false
    result.error = cstring(e.msg)

proc js_merge(blob: JsObject): JsObject =
  ## The pedal's config blob (bytes) as one document: {ok, error, text, dropped}.
  result = new_js_object()
  try:
    let parts = blob_parts(string_of(blob))
    if parts.len < 3: raise new_exception(DocumentError, "the pedal's config is incomplete")
    let src = if parts.len > 3: source_json(parts[3]) else: nil
    let (doc, dropped) = merge(parts[1], src, parse_json(parts[0]), parse_json(parts[2]))
    result.text = cstring(doc.pretty)
    var d: seq[cstring]
    for x in dropped: d.add cstring(x)
    result.dropped = to_js(d)
    result.ok = true
  except CatchableError as e:
    result.ok = false
    result.error = cstring(e.msg)

proc install() =
  let api = new_js_object()
  api.compile = js_compile
  api.load = js_load
  api.edge = js_edge
  api.tick = js_tick
  api.encoder = js_encoder
  api.click = js_click
  api.expression = js_expression
  api["midiIn"] = js_midi_in
  api["takeMidi"] = js_take_midi
  api.leds = js_leds
  api.states = js_states
  api.edit = js_edit
  api["nextDue"] = js_next_due
  api.split = js_split
  api.merge = js_merge
  {.emit: "window.icapn = `api`;".}

install()
