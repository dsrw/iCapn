## The rules compiler and a simulated pedal for the web editor: the same Nim
## the firmware runs (`rules/compiler`, `rules/runtime`, `rules/gestures`,
## `rules/player`), compiled to JS.
##
##   nim js -d:release --hints:off -o:web/editor/icapn.js web/editor/bridge.nim
##
## Exposes `window.icapn` (see `install` at the bottom).
##
## The editor's text is a whole-pedal document (UNIFIED-CONFIG.md): standard
## controls are simulated here the way the config engine runs them (toggle
## and momentary CCs), advanced ones by the rules program, joined by the
## bridge as on the pedal.

import std/[json, jsffi, strutils]
import ../../src/icaptain/rules/[document, player]
import ../../src/icaptain/models/midi

const SimSwitches = 10
const SimPedals = 2

type Standard = object
  ## A standard switch in the simulation: what the config engine would do.
  mode: string           ## "" = not standard (or nothing configured)
  channel, cc: int
  on: bool

var sim: Player
var sim_syms: Symbols
var sim_loaded = false
var sim_has_program = false
var std_sw: array[SimSwitches, Standard]
var std_out: seq[MidiMsg]

proc bytes_of(s: string): seq[int] =
  for c in s: result.add ord(c)

proc string_of(b: JsObject): string =
  for x in b.to(seq[int]): result.add char(x and 0xFF)

proc to_js_strings(xs: seq[string]): JsObject =
  result = new_js_object()
  var a: seq[cstring]
  for x in xs: a.add cstring(x)
  result = to_js(a)

proc advanced_tree(doc: JsonNode): JsonNode =
  ## The document without its standard controls: what's compiled.
  result = doc.copy
  var ctls = new_j_array()
  for c in doc{"controls"}.get_elems:
    if not c.is_standard: ctls.add c
  result["controls"] = ctls

proc js_compile(text: cstring): JsObject =
  ## {ok, error, bytes, controls: [{id, kind, index}], states, timers,
  ##  advanced: ["switch 3", ...], standard: [...]}
  result = new_js_object()
  try:
    let doc = parse_json($text)
    var adv, std: seq[cstring]
    for c in doc{"controls"}.get_elems:
      let kind = c{"kind"}.get_str
      let what = cstring(if kind == "encoder": "encoder" else: kind & " " & $c{"index"}.get_int(0))
      if c.is_standard: std.add what else: adv.add what
    result.advanced = to_js(adv)
    result.standard = to_js(std)
    let (bytes, syms) = compile(advanced_tree(doc))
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
  let doc = parse_json($text)
  let channel = doc{"device", "default_channel"}.get_int(1)
  let (bytes, syms) = compile(advanced_tree(doc))
  sim = Player.init(Program.init(bytes), SimSwitches, SimPedals)
  sim_syms = syms
  var adv_sw = new_seq[bool](SimSwitches)
  var adv_exp = new_seq[bool](SimPedals)
  var adv_enc = false
  for i in 0 ..< SimSwitches: std_sw[i] = Standard()
  for c in doc{"controls"}.get_elems:
    let k = c{"index"}.get_int(0) - 1
    case c{"kind"}.get_str
    of "switch":
      if k notin 0 ..< SimSwitches: continue
      if c.is_standard:
        let ch = c{"channel"}
        std_sw[k] = Standard(mode: c["mode"].get_str, cc: c{"cc"}.get_int(k + 1),
          channel: (if ch != nil and ch.kind == JInt: ch.get_int else: channel))
      else: adv_sw[k] = true
    of "expression":
      if k in 0 ..< SimPedals and not c.is_standard: adv_exp[k] = true
    of "encoder": adv_enc = not c.is_standard
    else: discard
  sim.restrict(adv_sw, adv_enc, adv_exp)
  for i in 0 ..< SimSwitches: sim.bridge_seed(i, false, 0)
  std_out = @[]
  sim_loaded = true

proc set_standard(i: int, on: bool) =
  ## Like the engine's set_switch: send the switch's CC if its state changes.
  template s: untyped = std_sw[i]
  if s.mode notin ["toggle", "momentary"] or s.on == on: return
  s.on = on
  std_out.add cc(s.channel, uint8(s.cc), if on: 127 else: 0)

proc sync_bridge() =
  ## The program's requests to standard switches, then their state back to it.
  for r in sim.take_switch_sets():
    if r.index in 0 ..< SimSwitches:
      set_standard(r.index, if r.by_value: r.value >= 64 else: r.on)
  for i in 0 ..< SimSwitches:
    if std_sw[i].mode.len > 0:
      sim.bridge_update(i, std_sw[i].on, if std_sw[i].on: 127 else: 0)

proc js_edge(i: int, down: bool, now: float) =
  if not sim_loaded or i notin 0 ..< SimSwitches: return
  case std_sw[i].mode
  of "toggle":
    if down: set_standard(i, not std_sw[i].on)
  of "momentary": set_standard(i, down)
  of "": sim.switch_edge(i, down, int64(now))
  else: discard
  sync_bridge()

proc js_tick(now: float) =
  if sim_loaded:
    sim.tick(int64(now))
    sync_bridge()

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
    var msgs = move std_out
    std_out = @[]
    msgs.add sim.take_midi()
    for m in msgs:
      let s = case m.kind
        of MIDI_CC: "CC " & $m.data1 & " = " & $m.data2
        of MIDI_PROGRAM_CHANGE: "PC " & $m.data1
        of MIDI_NOTE_ON: "Note on " & $m.data1 & " vel " & $m.data2
        of MIDI_NOTE_OFF: "Note off " & $m.data1
      lines.add cstring("ch" & $m.channel & "  " & s)
  to_js(lines)

proc js_leds(now: float): JsObject =
  ## Per switch: {color: "#rrggbb" (blink applied), label}.
  var out_leds: seq[JsObject]
  for i in 0 ..< SimSwitches:
    let o = new_js_object()
    if sim_loaded and std_sw[i].mode.len > 0:
      # The pedal shows a standard switch in its palette colours; here, white.
      o.color = cstring(if std_sw[i].on: "#FFFFFF" else: "#202020")
      o.label = cstring("")
      o.standard = true
    elif sim_loaded:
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
    let channel = parse_json(parts[0]){"default_channel"}.get_int(1)
    let sp = split(parse_json($text), parse_json(parts[1]), channel)
    result.config = to_js(bytes_of(build_blob(parts[0], sp.controls, parts[2], sp.source)))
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
    let sys = parse_json(parts[0])
    let device = %*{"name": sys{"name"}.get_str(""),
                    "default_channel": sys{"default_channel"}.get_int(1)}
    let src = if parts.len > 3: source_json(parts[3]) else: nil
    let (doc, dropped) = merge(parts[1], src, device)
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
