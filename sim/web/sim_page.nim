## The simulator page: the real firmware in an emulated RP2040 (sim.bundle.js,
## `window.IcapSim`, once `IcapSimLoader` has fetched the emulator and the firmware), drawn and played through the shared pedal
## (web/pedal/pedal.nim).
##
##   nim js -d:release --path:web/vendor/karax -o:sim/web/sim.js sim/web/sim_page.nim
##
## `window.sim` stays the scripting API the README documents.

import std/[strutils, math]
import karax/[karax, karaxdsl, vdom]
import ../../web/pedal/pedal

type
  JsSim = ref object of RootObj
  JsObjectLike = ref object of RootObj

proc load_sim(done: proc (error: cstring)) {.
  importjs: "((d) => IcapSimLoader.load().then(() => d(''), (e) => d(String((e && e.message) || e))))(#)".}
  ## The engine and the firmware it boots, fetched (sim.bundle.js has no binaries in it).
proc new_sim(image: JsObjectLike, on_leds: proc (cols: seq[cstring])): JsSim {.
  importjs: "(window.sim = new IcapSim({imageData: #, onLeds: (c) => #(c)}))".}

proc start(s: JsSim) {.importjs: "#.start()".}
proc switch_down(s: JsSim, i: int) {.importjs: "#.switchDown(#)".}
proc switch_up(s: JsSim, i: int) {.importjs: "#.switchUp(#)".}
proc encoder_down(s: JsSim) {.importjs: "#.encoderDown()".}
proc encoder_up(s: JsSim) {.importjs: "#.encoderUp()".}
proc encoder_turn(s: JsSim, dir, steps: int) {.importjs: "#.encoderTurn(#, #)".}
proc set_expression(s: JsSim, j: int, f: float) {.importjs: "#.setExpression(#, #)".}
proc lcd_dirty(s: JsSim): bool {.importjs: "#.lcd.dirty".}
proc clear_dirty(s: JsSim) {.importjs: "#.lcd.dirty = false".}
proc faulted(s: JsSim): cstring {.importjs: "(#.faulted || '')".}
proc emu_ms(s: JsSim): float {.importjs: "#.emuMs()".}
proc take_speed(s: JsSim): seq[float] {.importjs: "((l) => [l.speed, l.load])(#.takeLoad())".}

proc image_data(id: cstring): JsObjectLike {.
  importjs: "document.getElementById(#).getContext('2d').createImageData(240, 240)".}
proc paint(img: JsObjectLike, id: cstring) {.
  importjs: "((c) => c && c.getContext('2d').putImageData(#, 0, 0))(document.getElementById(#))".}
proc raf(cb: proc (t: float)) {.importjs: "requestAnimationFrame(#)".}
proc set_interval(cb: proc (), ms: int) {.importjs: "setInterval(#, #)".}
proc page_width(): float {.importjs: "(document.documentElement.clientWidth)@".}
proc on_resize(cb: proc ()) {.importjs: "window.addEventListener('resize', #)".}

var pd = new_pedal("screen")
var sim: JsSim
var img: JsObjectLike

proc boot() =
  img = image_data("screen")
  sim = new_sim(img, proc (cols: seq[cstring]) =
    var changed = false
    for i in 0 ..< min(10, cols.len):
      if pd.leds[i] != $cols[i]:
        pd.leds[i] = $cols[i]; changed = true
    if changed: redraw())
  sim.start()
  proc frame(t: float) =
    if sim.lcd_dirty:
      paint(img, "screen")
      sim.clear_dirty
    raf(frame)
  raf(frame)
  set_interval(proc () =
    let f = $sim.faulted
    if f != "":
      pd.status = "CPU fault: " & f
    else:
      let l = sim.take_speed
      pd.status = (sim.emu_ms / 1000).format_float(ffDecimal, 1) & " s emulated · " &
        $int(round(l[0] * 100)) & "% realtime · " & $int(round(l[1] * 100)) & "% of one host core"
    redraw(), 1000)
  pd.install_input(Input(
    switch: proc (i: int, down: bool) =
      if down: sim.switch_down(i) else: sim.switch_up(i),
    knob: proc (down: bool) =
      if down: sim.encoder_down() else: sim.encoder_up(),
    turn: proc (dir: int) = sim.encoder_turn(dir, 1),
    pedal: proc (j, v: int) = sim.set_expression(j, v / 127)))

proc render(): VNode =
  build_html(tdiv(class = "page")):
    header:
      h1: text "iCap'n"
      span(class = "tag"): text "Loyal firmware that does your bidding."
      span(class = "sub"):
        text "Open firmware for the PaintAudio MIDI Captain and home-built controllers. " &
          "This is the real firmware image, running in an emulated RP2040."
    pedal_view(pd, page_width() - 32)
    tdiv(class = "hint"):
      text "Click a footswitch or the knob to press it; hold to hold (e.g. hold the knob ~1 s for setup / back). " &
        "Drag an expression pedal up and down. "
      bold: text "Keys:"
      text " "
      bold: text "1–5"
      text " top row, "
      bold: text "6–0"
      text " bottom row · "
      bold: text "↓/→"
      text " clockwise, "
      bold: text "↑/←"
      text " counter-clockwise (or scroll on the knob) · "
      bold: text "Enter"
      text "/"
      bold: text "Space"
      text " = knob."
    footer:
      text "Commandeer your controller · "
      a(href = "https://github.com/dsrw/iCapn"): text "iCap'n on GitHub"

var booted = false
proc after_render() =
  if not booted:
    booted = true
    pd.status = "Loading the firmware…"
    load_sim(proc (error: cstring) =
      if error != "":
        pd.status = "Couldn't load the simulator: " & $error
        redraw()
      else:
        pd.status = ""
        boot()
        redraw())

on_resize(proc () = redraw())
set_renderer(render, "ROOT", after_render)
