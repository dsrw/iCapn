## Small inputs: text and number boxes, choices, buttons, the ⓘ. (Part of main.nim, which includes
## it.)

# --- small inputs --------------------------------------------------------------------------------

proc text_in(value, aria: string, commit_to: proc (v: string), cls = "in", placeholder = "", maxlen = 0): VNode =
  ## Text that commits on change (blur or Enter): one undo step per edit.
  result = build_html(input(class = cls, value = value, `aria-label` = aria, placeholder = placeholder)):
    proc onchange(ev: Event, n: VNode) = commit_to(($ev.value_of).strip)
    proc onkeydown(ev: Event, n: VNode) =
      if ev.key_of == "Enter": ev.blur_target
  if maxlen > 0: result.set_attr("maxlength", $maxlen)

type Stepper = object
  lo, hi: int
  commit: proc (v: int)
  live: bool               ## held, each step drawn as it goes (its commit an edit: `live_step`)

var
  steppers: seq[Stepper]   ## this render's number boxes, by their buttons' data-k
  step_hold: tuple[on: bool, s: Stepper, box: Element, dir, cur, timer, n: int]

proc step_button_of(ev: Event): Element {.importjs: "((e) => e.target.closest ? e.target.closest('.stepper .step') : null)(#)".}
proc data_of(e: Element, key: cstring): cstring {.importjs: "(#.dataset[#] || '')".}
proc box_of(e: Element): Element {.importjs: "#.parentNode.querySelector('input')".}
proc box_text(e: Element): cstring {.importjs: "#.value".}
proc set_box_text(e: Element, v: cstring) {.importjs: "#.value = #".}

proc parse_box(s: string, lo, hi: int): int =
  try: clamp(int(parse_float(s.strip) + 0.5), lo, hi) except ValueError: lo

proc step_once() =
  ## One step of the held button, shown in the box; committed on release.
  template h: untyped = step_hold
  h.cur = clamp(h.cur + h.dir, h.s.lo, h.s.hi)
  h.box.set_box_text(cstring($h.cur))
  if h.s.live:                               # what it changes follows (a swatch, a preview)
    live_step = true
    try: h.s.commit(h.cur)
    finally: live_step = false
    redraw()

proc step_tick() =
  if not step_hold.on: return
  step_once()
  inc step_hold.n
  step_hold.timer = set_timeout(step_tick, if step_hold.n > 12: 30 else: 90)

var turn_timer = -1                ## a turn button held: its repeat's timer (-1: none)
var page_scroll_at = 0.0           ## the page (or a part of it) last scrolled (ms): nothing changes state during a scroll
var page_wheel_at = 0.0            ## a wheel last scrolled the page, not a knob (ms)

proc turn_stop() =
  if turn_timer >= 0: clear_timeout(turn_timer)
  turn_timer = -1

proc turn_held(dir, n: int) =
  ## A turn button held: a click now, then again and again (faster after a few), until it's let go.
  turn(dir)
  turn_timer = set_timeout(proc () = turn_held(dir, n + 1), (if n == 0: 400 elif n < 8: 110 else: 60))

proc step_start(ev: Event) =
  ## − / + pressed: one step now; held, it repeats after 400 ms and speeds up.
  let b = ev.step_button_of
  if b == nil: return
  ev.prevent_default()                       # no focus, no text selected
  let k = parse_int($b.data_of("k"))
  if k >= steppers.len: return
  let s = steppers[k]
  let box = b.box_of
  step_hold = (on: true, s: s, box: box, dir: parse_int($b.data_of("d")),
               cur: parse_box($box.box_text, s.lo, s.hi), timer: -1, n: 0)
  step_once()
  step_hold.timer = set_timeout(step_tick, 400)

proc step_end() =
  if not step_hold.on: return
  step_hold.on = false
  if step_hold.timer >= 0: clear_timeout(step_hold.timer)
  if live_from != nil:                       # (back to before it, so this is one undo step)
    doc = live_from
    live_from = nil
  step_hold.s.commit(step_hold.cur)
  redraw()

proc num_in(value: int, aria: string, commit_to: proc (v: int), lo = 0, hi = 127, unit = "", live = true): VNode =
  ## A number box with − and + beside it (held, they repeat), the same in every
  ## browser and on touch. Typing commits on Enter or leaving; ↑ ↓ step it. `unit`: after the
  ## number, inside the − and + ("%"). Held, what it changes is drawn as it goes, committed
  ## when let go (`live`: false for a commit that isn't an edit, a pedal's setting).
  steppers.add Stepper(lo: lo, hi: hi, commit: commit_to, live: live)
  let k = $(steppers.len - 1)
  build_html(span(class = "stepper")):
    button(class = "step", tabindex = "-1", `data-k` = k, `data-d` = "-1", `aria-label` = aria & " down",
           disabled = value <= lo):
      text "−"
    input(class = "in num", `type` = "text", inputmode = "numeric", value = $value, `aria-label` = aria):
      proc onchange(ev: Event, n: VNode) =
        try: commit_to(clamp(int(parse_float(($ev.value_of).strip) + 0.5), lo, hi))
        except ValueError: redraw()
      proc onkeydown(ev: Event, n: VNode) =
        let key = $ev.key_of
        if key in ["ArrowUp", "ArrowDown"]:
          ev.prevent_default()
          let cur = parse_box($ev.value_of, lo, hi)
          commit_to(clamp(cur + (if key == "ArrowUp": 1 else: -1), lo, hi))
        elif key == "Enter": ev.blur_target
    if unit != "": span(class = "unit"): text unit
    button(class = "step", tabindex = "-1", `data-k` = k, `data-d` = "1", `aria-label` = aria & " up",
           disabled = value >= hi):
      text "+"

proc choice(value: string, options: seq[(string, string)], aria: string, commit_to: proc (v: string)): VNode =
  build_html(select(class = "in", `aria-label` = aria)):
    for (v, t) in options:
      option(value = v, selected = (v == value)): text t
    proc onchange(ev: Event, n: VNode) = commit_to($ev.value_of)

proc radio_button(name: string, on: bool, value: string, commit_to: proc (v: string), title = ""): VNode =
  ## One choice of a `radio` group.
  build_html(button(class = if on: "on" else: "", `aria-pressed` = (if on: "true" else: "false"), title = title)):
    text name
    proc onclick(ev: Event, n: VNode) =
      if not on: commit_to(value)

proc radio(value: string, options: seq[(string, string)], aria: string, commit_to: proc (v: string)): VNode =
  ## A few short, fixed choices as a radio group (`choice`'s, a menu, for a list that grows).
  build_html(tdiv(class = "seg", role = "group", `aria-label` = aria)):
    for (v, t) in options: radio_button(t, v == value, v, commit_to)

proc num_choice(on: bool, value: int, aria, off_words: string, commit_to: proc (n: int), lo = 0, hi = 127,
                unit = "", words = ""): VNode =
  ## A radio group's choice that's a number: chosen, the number with its − and + (`words` before
  ## them), black on its green; not, `off_words`, a click choosing it at `value`.
  if on:
    build_html(span(class = "segnum on")):
      if words != "": span(class = "segwords"): text words
      num_in(value, aria, commit_to, lo, hi, unit = unit)
  else:
    build_html(button(`aria-pressed` = "false")):
      text off_words
      proc onclick(ev: Event, n: VNode) = commit_to(value)

proc button_to(label: string, act: proc (), cls = "btn", title = ""): VNode =
  build_html(button(class = cls, title = title)):
    text label
    proc onclick(ev: Event, n: VNode) = act()

proc go_link(t, id: string, words = ""): VNode =
  let s = Sel(t: t, id: id)
  build_html(a(class = "go")):
    text(if words != "": words else: sel_label(s))
    proc onclick(ev: Event, n: VNode) =
      if picking != nil or group_edit != "":
        say("Finish picking first (or Esc).")
        return
      select(t, id, push_history = true)

proc hint(words: string): VNode = build_html(p(class = "hint")): text words

const RADIO_WORDS = "Like the buttons on an old car radio, turning one member on turns the others off."

var tip_open = ""        ## the words of the ⓘ whose bubble is open ("": none)
var tip_pinned = false   ## opened by a click or a tap (else by the mouse over it: it goes when the mouse does)

proc fit_tip() {.importjs: """(() => { const fit = () => icapForDocs((d) => {
  const t = d.querySelector('.info.open .tip'); if (!t) return;
  t.style.maxHeight = '';
  const i = t.parentElement.getBoundingClientRect(), v = d.defaultView, room = v.innerHeight - 16;
  if (t.getBoundingClientRect().height > room) t.style.maxHeight = room + 'px';   /* (taller than the view: it scrolls) */
  const r = t.getBoundingClientRect();
  /* Below the ⓘ, else above it; where neither has room (the app's short sheet), wherever it all shows, over the ⓘ if it must. */
  let top = i.bottom + 6;
  if (top + r.height > v.innerHeight - 8) top = i.top - r.height - 6 >= 8 ? i.top - r.height - 6 : Math.max(8, v.innerHeight - 8 - r.height);
  const left = Math.max(8, Math.min(i.left - 10, v.innerWidth - r.width - 8));
  t.style.top = '0px'; t.style.left = '0px';
  const o = t.getBoundingClientRect();     /* (a transformed panel moves fixed's origin: measured, not assumed) */
  t.style.top = (top - o.top) + 'px'; t.style.left = (left - o.left) + 'px'; t.style.visibility = 'visible'; });
  fit(); setTimeout(fit, 350); })()""".}
proc hover_device(): bool {.importjs: "(!!(window.matchMedia && matchMedia('(hover: hover)').matches))".}

proc rich(words: string): seq[VNode] =
  ## An ⓘ's words, **bold** marked so (an option's name); a blank line between paragraphs is kept (the
  ## bubble's pre-line).
  let parts = words.split("**")
  for k, part in parts:
    if part == "": continue
    if k mod 2 == 1:
      let b = build_html(strong): text part
      result.add b
    else: result.add text(part)

proc info(words: string): VNode =
  ## An ⓘ: what's beside it said more fully, in a bubble: over it with a mouse, or a click or a tap
  ## (again, Esc or a click elsewhere: gone).
  let open = tip_open == words
  build_html(span(class = (if open: "info open" else: "info"), role = "button", tabindex = "0",
                  `aria-label` = "About this", `aria-expanded` = (if open: "true" else: "false"))):
    text "i"
    if open:
      span(class = "tip", role = "tooltip"):
        for n in rich(words): n
    proc onclick(ev: Event, n: VNode) =
      ev.prevent_default()                       # (in a label: its box not ticked)
      ev.stop_propagation()
      if tip_open == words and tip_pinned: tip_open = ""
      else: (tip_open = words; tip_pinned = true)
    proc onkeydown(ev: Event, n: VNode) =
      if $ev.key_of in ["Enter", " "]:
        ev.prevent_default()
        if tip_open == words: tip_open = "" else: (tip_open = words; tip_pinned = true)
    proc onmouseenter(ev: Event, n: VNode) =
      if hover_device() and tip_open != words: (tip_open = words; tip_pinned = false)
    proc onmouseleave(ev: Event, n: VNode) =
      if tip_open == words and not tip_pinned: tip_open = ""

proc hint(words, more: string): VNode =
  ## A hint with an ⓘ saying more.
  build_html(p(class = "hint")):
    text words
    info(more)
