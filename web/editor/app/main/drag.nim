## Drag to reorder (drag.js draws it): gear, groups, pages, and steps. (Part of main.nim, which
## includes it.)

# --- drag to reorder: gear, groups, pages, and steps (by their grip) ------------------------------
# Window-level pointer events (karax has none); drag.js draws it. A drag starts
# after a few px of movement (on touch, after holding still a moment), so a
# click still selects.

proc drag_item_of(ev: Event): Element {.importjs: """((e) => {
  const t = e.target; if (!t || !t.closest) return null;
  const g = t.closest('.grip'); if (g) return g.closest('[data-drag="step"]');
  return t.closest('[data-drag]:not([data-drag="step"])'); })(#)""".}
proc client_x(ev: Event): float {.importjs: "#.clientX".}
proc client_y(ev: Event): float {.importjs: "#.clientY".}
proc button_of(ev: Event): int {.importjs: "#.button".}
proc pointer_type(ev: Event): cstring {.importjs: "#.pointerType".}
proc swallow(ev: Event) {.importjs: "((e) => { e.stopPropagation(); e.preventDefault(); })(#)".}
proc listen_capture(kind: cstring, cb: proc (ev: Event)) {.importjs: "icapListen(#, #, {capture: true, passive: false})".}
proc drag_begin(el: Element, x, y: float): int {.importjs: "window.icapDrag.begin(#, #, #)".}
proc drag_move(x, y: float): int {.importjs: "window.icapDrag.move(#, #)".}
proc drag_finish(): int {.importjs: "window.icapDrag.end()".}

const DRAG_PX = 5.0         ## movement before a press becomes a drag
const DRAG_TOUCH_MS = 350   ## on touch, held still this long first (else it scrolls)

var
  drag_lists: seq[StepList]   ## this render's step lists, by their rows' data-list
  drag: tuple[armed, on, touch, ready: bool, el: Element, kind, id: string, at: StepList,
              k: int, x0, y0: float, timer: int]
  drag_swallow = false        ## the click that ends a drag isn't a click
  kl_pick = (-1, -1)          ## the knob layout's switch picked to swap (the slot's index, the switch)
  kl_swap: proc (a, b: int)   ## swaps two of the knob layout's switches (the slot it shows)

proc drag_reset() =
  if drag.timer >= 0: clear_timeout(drag.timer)
  drag.armed = false
  drag.on = false
  drag.timer = -1

proc drag_down(ev: Event) =
  if picking != nil or group_edit != "" or ev.button_of != 0: return
  let el = ev.drag_item_of
  if el == nil: return
  drag_reset()
  let kind = $el.data_of("drag")
  drag.armed = true
  drag.el = el
  drag.kind = kind
  drag.id = $el.data_of("id")
  drag.k = if kind == "step": parse_int($el.data_of("k")) else: -1
  if kind == "step":
    let n = parse_int($el.data_of("list"))
    if n notin 0 ..< drag_lists.len:
      drag.armed = false
      return
    drag.at = drag_lists[n]
  drag.x0 = ev.client_x
  drag.y0 = ev.client_y
  drag.touch = $ev.pointer_type == "touch" and kind != "step"   # a step's grip doesn't scroll
  drag.ready = not drag.touch
  if drag.touch:
    drag.timer = set_timeout(proc () =
      drag.timer = -1
      if drag.armed: drag.ready = true, DRAG_TOUCH_MS)

proc drag_moved(ev: Event) =
  if not drag.armed: return
  let x = ev.client_x
  let y = ev.client_y
  if not drag.on:
    if abs(x - drag.x0) + abs(y - drag.y0) < DRAG_PX: return
    if not drag.ready:                 # touch that moved before it was held: a scroll
      drag_reset()
      return
    drag.on = true
    open_menu = ""
    discard drag_begin(drag.el, x, y)
  ev.prevent_default()
  discard drag_move(x, y)

proc drag_drop() =
  ## Where it landed, as one undo step (none if it's where it was).
  let to = drag_finish()
  if to < 0: return
  let id = drag.id
  case drag.kind
  of "gear":
    if to != doc.own_gear_ids.find(id): edit(proc (d: JsonNode) = d.move_gear(id, to))
  of "group":
    if to != doc.group_ids.find(id): edit(proc (d: JsonNode) = d.move_group(id, to))
  of "page":
    let (owner, pid) = page_split(id)
    if to != doc.page_index(pid, owner): edit(proc (d: JsonNode) = d.move_page_to(pid, to, owner))
  of "step":
    let k = drag.k
    let to = to + drag.at.skip                # (the rows shown: past its link)
    if to != k: edit_steps(drag.at, proc (d, xs: JsonNode) = xs.move_item(k, to))
  of "kl":                       # the knob layout's switches: swapped
    let src = parse_int(id)
    if to >= 0 and to != src and kl_swap != nil:
      kl_pick = (-1, -1)
      kl_swap(src, to)
  else: discard

proc drag_up(ev: Event) =
  if not drag.armed: return
  let was_on = drag.on
  drag_reset()
  if was_on:
    drag_swallow = true
    discard set_timeout(proc () = drag_swallow = false, 0)
    drag_drop()
    redraw()

proc drag_cancel() =
  if drag.on: discard drag_finish()
  drag_reset()

proc move_step(at: StepList, k, to: int) =
  edit_steps(at, proc (d, xs: JsonNode) = xs.move_item(k, to))

proc order_buttons(i, n: int, move: proc (to: int)): VNode =
  ## "Earlier" and "Later", for keyboard and touch: what dragging does.
  build_html(tdiv(class = "order")):
    button(class = "btn small", disabled = i <= 0):
      text "‹ Earlier"
      proc onclick(ev: Event, v: VNode) = move(i - 1)
    button(class = "btn small", disabled = i >= n - 1):
      text "Later ›"
      proc onclick(ev: Event, v: VNode) = move(i + 1)
