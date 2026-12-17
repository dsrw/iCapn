## The MIDI Captain STD10's top panel, drawn in the browser: the shared pedal
## the simulator page and the editor both show (Karax). Ten footswitches with
## their LED rings, the display, the encoder knob with its turn arrows, and the
## two expression pedals underneath.
##
## Layout is authored in a fixed 1500x560 "device space" (proportions from the
## real unit) and scaled to the width the page gives it. The view only draws;
## input is read by delegated listeners (`install_input`), so pressing and
## holding works the same whichever page the pedal is on. Styles: pedal.css.

import std/[math, strutils]
import karax/[karax, karaxdsl, vdom, kdom]
export vdom

const
  DEVICE_W* = 1500
  DEVICE_H* = 560
  COLS = [80, 420, 749, 1080, 1414]
  ROWS = [107, 440]
  SILK = ["1", "2", "3", "4", "ʌ", "A", "B", "C", "D", "v"]
  KEYS* = ["1", "2", "3", "4", "5", "6", "7", "8", "9", "0"]

type
  Pedal* = ref object
    ## What the pedal shows. The page updates it and redraws.
    leds*: array[10, string]       ## "#rrggbb" per switch ring ("" or black: off)
    down*: array[10, bool]         ## switches held down (drawn pressed)
    labels*: array[10, string]     ## optional text under each switch (the editor's)
    selected*: int                 ## a switch drawn as picked (-1: none)
    knob_down*: bool
    angle*: float                  ## the knob's rotation, degrees
    exp*: array[2, int]            ## expression pedal positions, 0..127
    exp_switch*: array[2, bool]    ## a pedal set up as a switch, drawn as one
    screen_id*: string             ## the display canvas's id
    status*: string                ## a line under the pedal ("" for none)

  Input* = object
    ## What the pedal does when it's played.
    switch*: proc (i: int, down: bool)
    knob*: proc (down: bool)
    turn*: proc (dir: int)              ## +1 clockwise, -1 counter-clockwise
    pedal*: proc (j: int, value: int)   ## 0..127

proc new_pedal*(screen_id = "screen"): Pedal =
  Pedal(screen_id: screen_id, selected: -1)

proc led_style(hex: string): string =
  ## WS2812 values are linear PWM duty; show them perceptually: the hue at full
  ## saturation, and an intensity that undoes the LED gamma (~2.3), so the
  ## firmware's dim tell-tales (#010101) read as a faint glow, not black.
  if hex.len != 7: return "--lvl:0;--hot:0"
  let c = parse_hex_int(hex[1 .. ^1])
  let r = c shr 16
  let g = (c shr 8) and 255
  let b = c and 255
  let m = max(r, max(g, b))
  if m == 0: return "--lvl:0;--hot:0"
  let hue = "rgb(" & $(r * 255 div m) & "," & $(g * 255 div m) & "," & $(b * 255 div m) & ")"
  let lvl = min(1.0, 0.12 + 0.88 * pow(m / 255, 1 / 2.3))
  let hot = max(0.0, (lvl - 0.35) / 0.65)
  "--led:" & hue & ";--lvl:" & lvl.format_float(ffDecimal, 3) & ";--hot:" & hot.format_float(ffDecimal, 3)

proc at(x, y: int): string = "left:" & $x & "px;top:" & $y & "px"

proc styled(n: VNode, css: string): VNode =
  ## Karax's `style` drops CSS custom properties; set the attribute itself.
  n.set_attr("style", css)
  n

proc footswitch(p: Pedal, i: int): VNode =
  let x = COLS[i mod 5]
  let top = i < 5
  let y = ROWS[if top: 0 else: 1]
  var cls = "fs"
  if p.down[i]: cls &= " down"
  if p.selected == i: cls &= " picked"
  result = build_html(tdiv(class = cls, `data-sw` = $i, title = "Footswitch " & $(i + 1) & " (key " & KEYS[i] & ")")):
    tdiv(class = "ring")
    tdiv(class = "nut")
    tdiv(class = "cap")
  result = result.styled(at(x, y) & ";" & led_style(p.leds[i]))

proc silk(p: Pedal, i: int): VNode =
  let x = COLS[i mod 5]
  let top = i < 5
  let y = ROWS[if top: 0 else: 1] + (if top: 74 else: -74)
  result = build_html(tdiv(class = "silk")):
    text SILK[i]
  result = result.styled(at(x, y))

proc switch_label(p: Pedal, i: int): VNode =
  ## The editor's name for a switch, on the panel beside its silk-screen.
  let x = COLS[i mod 5]
  let top = i < 5
  let y = ROWS[if top: 0 else: 1] + (if top: -78 else: 78)
  result = build_html(tdiv(class = "plabel")):
    text p.labels[i]
  result = result.styled(at(x, y))

proc arrow_svg(up: bool): VNode =
  result = build_html(tdiv(class = "glyph")):
    text(if up: "▲" else: "▼")

proc expression(p: Pedal, j: int): VNode =
  ## An expression pedal: a rocker whose tilt is its position. Set up as a
  ## switch, it's drawn as a footswitch instead.
  if p.exp_switch[j]:
    result = build_html(tdiv(class = "exp asswitch", `data-exp` = $j)):
      tdiv(class = "fs mini"):
        tdiv(class = "ring"); tdiv(class = "nut"); tdiv(class = "cap")
      tdiv(class = "explabel"): text "EXP " & $(j + 1)
    return
  let tilt = -14.0 + 22.0 * p.exp[j].float / 127
  result = build_html(tdiv(class = "exp", `data-exp` = $j, title = "Expression pedal " & $(j + 1) & ": drag up and down")):
    tdiv(class = "treadle"):
      tdiv(class = "plate")
    tdiv(class = "explabel"):
      text "EXP " & $(j + 1) & " · " & $p.exp[j]
  result[0][0] = result[0][0].styled("transform:perspective(500px) rotateX(" & tilt.format_float(ffDecimal, 1) & "deg)")

proc pedal_view*(p: Pedal, width: float): VNode =
  ## The pedal, scaled to `width` px (at most 1.15x).
  let s = min(1.15, max(0.2, width / DEVICE_W))
  result = build_html(tdiv(class = "pedal-dev")):
    tdiv(class = "fit"):
      tdiv(class = "stage"):
        tdiv(class = "chassis"):
          tdiv(class = "bezel"):
            canvas(id = p.screen_id, class = "screen", width = "240", height = "240")
          tdiv(class = if p.knob_down: "knob down" else: "knob", `data-knob` = "1",
               title = "Encoder: click / hold, scroll to turn"):
            tdiv(class = "knurl")
          tdiv(class = "arrow up", `data-turn` = "-1", title = "Turn the encoder counter-clockwise (↑)"):
            arrow_svg(true)
          tdiv(class = "arrow dn", `data-turn` = "1", title = "Turn the encoder clockwise (↓)"):
            arrow_svg(false)
          tdiv(class = "bar")
          for i in 0 ..< 10:
            footswitch(p, i)
            silk(p, i)
            if p.labels[i] != "": switch_label(p, i)
    tdiv(class = "below"):
      expression(p, 0)
      expression(p, 1)
      if p.status != "":
        tdiv(class = "status"): text p.status
  # scale the device-space stage
  let fit = result[0]
  discard fit.styled("width:" & $(DEVICE_W.float * s) & "px;height:" & $(DEVICE_H.float * s) & "px")
  discard fit[0].styled("transform:scale(" & $s & ")")
  discard fit[0][0][1][0].styled("transform:rotate(" & $p.angle & "deg)")

# --- input -------------------------------------------------------------------------------

proc closest(e: Element, sel: cstring): Element {.importjs: "((e, s) => e.closest ? e.closest(s) : null)(#, #)".}
proc data(e: Element, key: cstring): cstring {.importjs: "(#.dataset[#] || '')".}
proc capture(e: Element, ev: Event) {.importjs: "#.setPointerCapture(#.pointerId)".}
proc pointer_id(ev: Event): int {.importjs: "#.pointerId".}
proc client_y(ev: Event): float {.importjs: "#.clientY".}
proc delta_y(ev: Event): float {.importjs: "#.deltaY".}
proc rect_top(e: Element): float {.importjs: "#.getBoundingClientRect().top".}
proc rect_height(e: Element): float {.importjs: "#.getBoundingClientRect().height".}
proc listen(target: Document | Window, ev: cstring, cb: proc (e: Event), passive: bool) {.
  importjs: "#.addEventListener(#, #, {passive: #})".}
proc set_timeout(cb: proc (), ms: int): int {.importjs: "setTimeout(#, #)".}
proc set_interval(cb: proc (), ms: int): int {.importjs: "setInterval(#, #)".}
proc clear_timer(t: int) {.importjs: "((t) => (clearTimeout(t), clearInterval(t)))(#)".}
proc key_of(ev: Event): cstring {.importjs: "#.key".}
proc repeated(ev: Event): bool {.importjs: "#.repeat".}
proc target_tag(ev: Event): cstring {.importjs: "((e) => (e.target && e.target.tagName) || '')(#)".}

proc install_input*(p: Pedal, input: Input, keys = true) =
  ## Delegated listeners for every pedal on the page: footswitches and the
  ## knob press while held (pointer capture keeps a drag-off from leaving one
  ## stuck down), arrows turn (hold repeats), the wheel turns the knob, a
  ## pedal follows a vertical drag. With `keys`: 1-5 / 6-0 the switches,
  ## arrows turn, Enter / Space the knob.
  var held_switch = -1
  var held_knob = false
  var held_exp = -1
  var exp_el: Element
  var rep1, rep2 = 0
  var wheel_acc = 0.0

  proc turn(dir: int) =
    p.angle += dir.float * 11.25    # 16 notches, 32 detents per turn
    input.turn(dir)
    redraw()
  proc press(i: int, down: bool) =
    if p.down[i] == down: return
    p.down[i] = down
    input.switch(i, down)
    redraw()
  proc knob(down: bool) =
    if p.knob_down == down: return
    p.knob_down = down
    input.knob(down)
    redraw()
  proc set_exp(ev: Event) =
    if held_exp < 0 or exp_el == nil: return
    let f = 1 - (ev.client_y - exp_el.rect_top) / max(1.0, exp_el.rect_height)
    let v = int(round(127 * min(1.0, max(0.0, f))))
    if v != p.exp[held_exp]:
      p.exp[held_exp] = v
      input.pedal(held_exp, v)
      redraw()
  proc release() =
    if held_switch >= 0: press(held_switch, false); held_switch = -1
    if held_knob: knob(false); held_knob = false
    if held_exp >= 0:
      if p.exp_switch[held_exp]: input.pedal(held_exp, 0)
      held_exp = -1
    clear_timer(rep1); clear_timer(rep2)

  document.listen("pointerdown", proc (ev: Event) =
    let t = Element(ev.target)
    if t == nil: return
    let sw = t.closest(".pedal-dev [data-sw]")
    if sw != nil:
      ev.prevent_default(); sw.capture(ev)
      held_switch = parse_int($sw.data("sw"))
      press(held_switch, true)
      return
    let kn = t.closest(".pedal-dev [data-knob]")
    if kn != nil:
      ev.prevent_default(); kn.capture(ev)
      held_knob = true
      knob(true)
      return
    let ar = t.closest(".pedal-dev [data-turn]")
    if ar != nil:
      ev.prevent_default(); ar.capture(ev)
      let dir = parse_int($ar.data("turn"))
      turn(dir)
      rep1 = set_timeout(proc () = rep2 = set_interval(proc () = turn(dir), 90), 380)
      return
    let ex = t.closest(".pedal-dev [data-exp]")
    if ex != nil:
      ev.prevent_default(); ex.capture(ev)
      held_exp = parse_int($ex.data("exp"))
      exp_el = ex
      if p.exp_switch[held_exp]: input.pedal(held_exp, 127)
      else: set_exp(ev), false)
  document.listen("pointermove", proc (ev: Event) =
    if held_exp >= 0 and not p.exp_switch[held_exp]: set_exp(ev), true)
  for name in ["pointerup", "pointercancel", "lostpointercapture"]:
    document.listen(cstring(name), proc (ev: Event) = release(), true)
  document.listen("wheel", proc (ev: Event) =
    let t = Element(ev.target)
    if t == nil or t.closest(".pedal-dev [data-knob]") == nil: return
    ev.prevent_default()
    wheel_acc += ev.delta_y
    while abs(wheel_acc) >= 40:
      let up = wheel_acc < 0
      turn(if up: -1 else: 1)     # like the arrows: up = counter-clockwise
      wheel_acc += (if up: 40.0 else: -40.0), false)
  window.listen("blur", proc (ev: Event) =
    for i in 0 ..< 10:
      if p.down[i]: press(i, false)
    release(), true)
  if not keys: return
  document.listen("keydown", proc (ev: Event) =
    if ev.target_tag in [cstring"INPUT", "SELECT", "TEXTAREA"]: return
    let k = $ev.key_of
    let i = KEYS.find(k)
    if i >= 0:
      if not ev.repeated: press(i, true)
      ev.prevent_default()
    elif k in ["ArrowUp", "ArrowLeft"]: turn(-1); ev.prevent_default()
    elif k in ["ArrowDown", "ArrowRight"]: turn(1); ev.prevent_default()
    elif k in ["Enter", " "]:
      if not ev.repeated: knob(true)
      ev.prevent_default(), false)
  document.listen("keyup", proc (ev: Event) =
    let k = $ev.key_of
    let i = KEYS.find(k)
    if i >= 0: press(i, false)
    elif k in ["Enter", " "]: knob(false), true)
