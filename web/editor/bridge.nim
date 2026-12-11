## The rules compiler and a simulated pedal for the web editor: the same Nim
## the firmware runs (`rules/compiler`, `rules/runtime`, `rules/gestures`,
## `rules/player`), compiled to JS.
##
##   nim js -d:release --hints:off -o:web/editor/icapn.js web/editor/bridge.nim
##
## Exposes `window.icapn` (see `install` at the bottom).

import std/[json, jsffi, strutils]
import ../../src/icaptain/rules/[compiler, player]
import ../../src/icaptain/models/midi

const SimSwitches = 10
const SimPedals = 2

var sim: Player
var sim_syms: Symbols
var sim_loaded = false

proc to_js_strings(xs: seq[string]): JsObject =
  result = newJsObject()
  var a: seq[cstring]
  for x in xs: a.add cstring(x)
  result = toJs(a)

proc js_compile(text: cstring): JsObject =
  ## {ok, error, bytes, controls: [{id, kind, index}], states, timers}
  result = newJsObject()
  try:
    let (bytes, syms) = compile(parseJson($text))
    let prog = Program.init(bytes)
    let bad = prog.verify
    if bad != "":
      result.ok = false
      result.error = cstring("internal: program failed verification: " & bad)
      return
    result.ok = true
    var b: seq[int]
    for x in bytes: b.add int(x)
    result.bytes = toJs(b)
    var ctls: seq[JsObject]
    for c in 0 ..< syms.controls.len:
      let o = newJsObject()
      o.id = cstring(syms.controls[c])
      o.kind = cstring(($prog.ctl_kind(c)).replace("CK_", "").toLowerAscii)
      o.index = prog.ctl_index(c)
      o.params = prog.ctl_params(c)
      ctls.add o
    result.controls = toJs(ctls)
    result.states = to_js_strings(syms.states)
    result.timers = to_js_strings(syms.timers)
    result.code_words = prog.hdr(H_CODE_LEN)
  except CompileError as e:
    result.ok = false
    result.error = cstring(e.msg)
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
  let (bytes, syms) = compile(parseJson($text))
  sim = Player.init(Program.init(bytes), SimSwitches, SimPedals)
  sim_syms = syms
  sim_loaded = true

proc js_edge(i: int, down: bool, now: float) =
  if sim_loaded: sim.switch_edge(i, down, int64(now))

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
      lines.add cstring("ch" & $m.channel & "  " & s)
  toJs(lines)

proc js_leds(now: float): JsObject =
  ## Per switch: {color: "#rrggbb" (blink applied), label}.
  var out_leds: seq[JsObject]
  for i in 0 ..< SimSwitches:
    let o = newJsObject()
    if sim_loaded:
      let c = sim.switch_led(i, int64(now))
      o.color = cstring("#" & toHex(int(c.r), 2) & toHex(int(c.g), 2) & toHex(int(c.b), 2))
      o.label = cstring(sim.switch_label(i))
    else:
      o.color = cstring("#000000")
      o.label = cstring("")
    out_leds.add o
  toJs(out_leds)

proc js_states(): JsObject =
  var xs: seq[JsObject]
  if sim_loaded:
    for s, id in sim_syms.states:
      let o = newJsObject()
      o.id = cstring(id)
      let v = sim.rt.value(s)
      o.value = cstring(case sim_syms.state_types[s]
        of ST_BOOL: (if v != 0: "true" else: "false")
        of ST_INT: $v
        of ST_ENUM: sim_syms.enum_values[s][v])
      xs.add o
  toJs(xs)

proc js_edit(): JsObject =
  ## The param being edited, or null.
  if not sim_loaded or sim.rt.editing < 0: return jsNull
  let (label, value) = sim.rt.edit_status
  result = newJsObject()
  result.label = cstring(label)
  result.value = value

proc js_next_due(): float =
  if sim_loaded: float(sim.next_due) else: -1.0

proc install() =
  let api = newJsObject()
  api.compile = js_compile
  api.load = js_load
  api.edge = js_edge
  api.tick = js_tick
  api.encoder = js_encoder
  api.click = js_click
  api.expression = js_expression
  api.midi_in = js_midi_in
  api.take_midi = js_take_midi
  api.leds = js_leds
  api.states = js_states
  api.edit = js_edit
  api.next_due = js_next_due
  {.emit: "window.icapn = `api`;".}

install()
