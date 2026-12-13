## The lines between the pedal and the rig (ADVANCED-EDITOR.md, Lines), drawn
## over the page after each render: an SVG of curves from each control to what
## it acts on (orange, pointing at the effect, group or snapshot) or from what
## it follows (blue, pointing at the control), with words on the bright ones.
## Controls that share a memory meet at a chip with its name. The page is
## measured, so the lines follow wherever the rig wraps and the pedal sits.

import std/[strutils, tables, math]

type
  Wire* = object
    src*, dst*: string      ## what it runs from and to (see `selector`)
    follow*: bool           ## blue: following, not acting
    bright*: bool
    label*: string          ## shown on a bright wire
  Hub* = object
    ## A memory controls share, drawn as a chip among them.
    key*, text*: string
    near*: seq[string]

  Box = object
    x, y, w, h: float
    ok: bool

proc measure(sel: cstring): Box {.importjs: """((s) => {
  const e = document.querySelector(s);
  const r = e && e.getBoundingClientRect();
  if (!r || (!r.width && !r.height)) return {x: 0, y: 0, w: 0, h: 0, ok: false};
  return {x: r.left + scrollX, y: r.top + scrollY, w: r.width, h: r.height, ok: true};
})(#)""".}

proc set_overlay(html: cstring) {.importjs: """((h) => {
  let o = document.getElementById('links');
  if (!o) {
    o = document.createElement('div');
    o.id = 'links';
    o.setAttribute('aria-hidden', 'true');
    document.body.appendChild(o);
  }
  o.innerHTML = h;
})(#)""".}

proc is_control(key: string): bool =
  key.starts_with("switch:") or key == "encoder" or key.starts_with("expression:")

proc selector(key: string): string =
  let safe = key.replace("\"", "")
  if key.starts_with("switch:"): ".pedal-dev [data-sw=\"" & $(parse_int(key[7 .. ^1]) - 1) & "\"]"
  elif key == "encoder": ".pedal-dev [data-knob]"
  elif key.starts_with("expression:"): ".pedal-dev [data-exp=\"" & $(parse_int(key[11 .. ^1]) - 1) & "\"]"
  else: "[data-link=\"" & safe & "\"]"

proc esc(s: string): string =
  s.multi_replace(("&", "&amp;"), ("<", "&lt;"), (">", "&gt;"), ("\"", "&quot;"))

proc f(x: float): string = format_float(x, ffDecimal, 1)

proc center(b: Box): (float, float) = (b.x + b.w / 2, b.y + b.h / 2)

proc edge(b: Box, toward: (float, float)): (float, float) =
  ## Where a line from the middle of `b` toward a point leaves it.
  let (cx, cy) = b.center
  let dx = toward[0] - cx
  let dy = toward[1] - cy
  if dx == 0 and dy == 0: return (cx, cy)
  let s = min(if dx != 0: (b.w / 2) / abs(dx) else: Inf, if dy != 0: (b.h / 2) / abs(dy) else: Inf)
  (cx + dx * s, cy + dy * s)

proc overlaps(a, b: Box): bool =
  a.x < b.x + b.w and b.x < a.x + a.w and a.y < b.y + b.h and b.y < a.y + a.h

proc any_overlap(placed: seq[Box], b: Box): bool =
  for p in placed:
    if overlaps(p, b): return true

proc label_box(text: string, x, y: float): Box =
  ## Roughly where a label at (x, y) sits: it wraps at 240px.
  let w = min(240.0, text.len.float * 6.6 + 18)
  let lines = ceil(text.len.float * 6.6 / 222).max(1)
  Box(x: x - w / 2, y: y - (lines * 16 + 8) / 2, w: w, h: lines * 16 + 8, ok: true)

proc draw_wires*(wires: seq[Wire], hubs: seq[Hub]) =
  var boxes: Table[string, Box]
  proc box(key: string): Box =
    if key notin boxes: boxes[key] = measure(cstring(selector(key)))
    boxes[key]
  var chips = ""
  # Each shared memory sits among the controls that use it.
  for h in hubs:
    var sx, sy, n = 0.0
    for k in h.near:
      let b = box(k)
      if b.ok:
        let (cx, cy) = b.center
        sx += cx; sy += cy; n += 1
    if n == 0: continue
    let w = h.text.len.float * 6.8 + 28
    boxes[h.key] = Box(x: sx / n - w / 2, y: sy / n - 14, w: w, h: 28, ok: true)
    chips.add "<div class=\"hub\" style=\"left:" & f(sx / n) & "px;top:" & f(sy / n) & "px\">" & esc(h.text) & "</div>"
  let dim = wires.len > 0 and (block:
    var any = false
    for w in wires:
      if w.bright: any = true
    any)
  var paths = ""
  var placed: seq[Box]
  for pass in [false, true]:
    for w in wires:
      if w.bright != pass: continue
      let a = box(w.src)
      let b = box(w.dst)
      if not a.ok or not b.ok: continue
      var d: string
      var mid: (float, float)
      if w.src.starts_with("mem:") or w.dst.starts_with("mem:") or (is_control(w.src) and is_control(w.dst)):
        # Control to control, or to a memory's chip: straight, edge to edge.
        let p = a.edge(b.center)
        let q = b.edge(a.center)
        d = "M" & f(p[0]) & " " & f(p[1]) & " L" & f(q[0]) & " " & f(q[1])
        mid = ((p[0] + q[0]) / 2, (p[1] + q[1]) / 2)
      else:
        # Between a control and the rig: up from the control's top, down
        # into the bottom of the effect, group or snapshot.
        let (ctl, rig) = if is_control(w.src): (a, b) else: (b, a)
        let p = (ctl.x + ctl.w / 2, ctl.y + 2)
        let q = (rig.x + rig.w / 2, rig.y + rig.h + 2)
        let k = max(40.0, abs(p[1] - q[1]) * 0.45)
        let (s, e, s2, e2) = if is_control(w.src): (p, q, (p[0], p[1] - k), (q[0], q[1] + k))
                             else: (q, p, (q[0], q[1] + k), (p[0], p[1] - k))
        d = "M" & f(s[0]) & " " & f(s[1]) & " C" & f(s2[0]) & " " & f(s2[1]) & ", " & f(e2[0]) & " " &
            f(e2[1]) & ", " & f(e[0]) & " " & f(e[1])
        mid = ((s[0] + 3 * s2[0] + 3 * e2[0] + e[0]) / 8, (s[1] + 3 * s2[1] + 3 * e2[1] + e[1]) / 8)
      let kind = if w.follow: "fol" else: "act"
      let look = if w.bright: "bright" elif dim: "dim" else: "faint"
      paths.add "<path class=\"wire " & kind & " " & look & "\" d=\"" & d & "\" marker-end=\"url(#m-" & kind &
                "-" & look & ")\"></path>"
      if w.bright and w.label != "":
        var lb = label_box(w.label, mid[0], mid[1])
        var tries = 0
        while tries < 8 and any_overlap(placed, lb):
          lb.y += lb.h + 4
          inc tries
        placed.add lb
        chips.add "<div class=\"wirechip " & kind & "\" style=\"left:" & f(lb.x + lb.w / 2) & "px;top:" &
                  f(lb.y + lb.h / 2) & "px\">" & esc(w.label) & "</div>"
  var defs = ""
  for kind in ["act", "fol"]:
    for look in ["bright", "faint", "dim"]:
      defs.add "<marker id=\"m-" & kind & "-" & look & "\" viewBox=\"0 0 10 10\" refX=\"8\" refY=\"5\" " &
               "markerWidth=\"4\" markerHeight=\"4\" orient=\"auto-start-reverse\">" &
               "<path class=\"head " & kind & " " & look & "\" d=\"M0 0 L10 5 L0 10 z\"></path></marker>"
  set_overlay(cstring("<svg class=\"wires\" width=\"1\" height=\"1\"><defs>" & defs & "</defs>" & paths &
                      "</svg>" & chips))
