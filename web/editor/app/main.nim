## The editor, in Nim with Karax (the layout of its prototype, since removed). The left
## is what you have and where you pick things: groups, gear, the pedal and
## its pages. The right is how the selected thing works, under the pedal's
## own screen. Every edit goes through `model` and can be undone; after each
## one it goes to the pedal (the simulator, the real firmware in
## sim/web/sim.bundle.js, or a real one connected) as an upload, which keeps
## its state: the pedal is always live, always playing. A click on one of the
## drawing's switches presses it (Play, `click_use`), or with the picker on
## (Select) selects it; in Play a click on a group applies it and on gear flips it,
## and the left shows only what's live (`quiet`).
##
##   nim js -d:release --path:web/vendor/karax -o:web/editor/app/app.js web/editor/app/main.nim

import std/[json, strutils, tables, sequtils, math, sets]
from std/unicode import rune_len
import karax/[karax, karaxdsl, vdom, kdom]
import ./[model, check, connect, gear_picker, gear_change, screen]
from ../../../src/icaptain/rules/document import standard_switch
from ../../../src/icaptain/rules/program import PAD_REFRESH_DEFAULT, MAX_PAD_REFRESH
from ../../../src/icaptain/rules/knob_edit import KnobLayout, KnobRole, role, knob_rgb, EDIT_KNOBS_MAX
from ../../../src/icaptain/models/palette import FULL_LEVEL, rgb_color, to_hex
from ../../../src/icaptain/rig import blob_fingerprint
from ../../../src/icaptain/jack_input import valid_calibration
from ../../../src/icaptain/models/controls import JACK_FULL
from ../../../src/icaptain/controllers import MINILAB_HEADER, MINILAB_PAD_IDS
from ../../../src/icaptain/pad import PAD_PALETTE, PAD_LEVELS, PULSE_FIRST, BLINK_FIRST, pad_color, pad_index,
  pad_behavior

const
  RIGS_KEY = "icapn-rigs"           ## {"current": id, "order": [ids, last opened first]}
  RIG_KEY = "icapn-rig:"            ## & id: a rig
  CHIPS_KEY = "icapn-chips:"        ## & rig id: its gear whose chips are opened, "id,id"
  FOLDED_KEY = "icapn-folded:"      ## & rig id: its drawings folded to their headings, "pedal,id"
  SHORT_TAB_KEY = "icapn-short-tab"  ## a short window's section of the left, kept
  THRU_KEY = "icapn-thru"           ## {port name: passed to and from the pedal or not}, where not the default
  EXAMPLE_DOCS = [  ## (id, name: the document's own, which it opens as; what it shows; the document)
    ("band-rig", "Band rig", "three pages", static_read("../../../dsl/examples/band-rig.json")),
    ("clovis-comet", "Clovis Comet", "", static_read("../../../dsl/examples/clovis-comet.json")),
    ("demo-pedal", "Helix demo", "", static_read("../../../dsl/examples/demo-pedal.json")),
    ("snapshot-groups", "Snapshot groups", "songs as groups", static_read("../../../dsl/examples/snapshot-groups.json")),
    ("loop-modes", "Loop modes", "if and else if", static_read("../../../dsl/examples/loop-modes.json"))]
  PEDAL_OFF_KEY = "icapn-pedal-off" ## "1": Disconnect was pressed, so loading doesn't connect
  LAB_POPUP_MS = 2000               ## a MiniLab's popup shows about this long, then its text (CONTROLLERS.md)
  CAPN = "Cap'n"                    ## the pedal's section and its panel (whatever the device: App's too)

# The editor's parts, in order: each is read as if it were here (`include`), so
# they share the state above and the forward declarations between them.
include main/browser
include main/js_sim
include main/state
include main/editing
include main/sim
include main/live
include main/playing
include main/picking
include main/widgets
include main/drawing
include main/rigs
include main/gear_list
include main/left
include main/pedal_connect
include main/learn
include main/steps
include main/drag
include main/steps_editor
include main/control_parts
include main/switch_panel
include main/gear_panel
include main/group_panel
include main/exp_enc_panel
include main/rig_panels
include main/right
include main/native_app

# --- start ------------------------------------------------------------------------------------------

proc start() =
  discard set_interval(sync_thru, 1000)    # (MIDI devices on this computer, passed to and from what plays the rig)
  mac = on_mac()
  dev = dev_flag()
  start_rigs()
  start_local_midi()
  if have_pedal_js() and $pedal_unavailable() == "" and
     ($storage_get("icapn-pedal-id") != "" or in_plugin()) and   # (the plugin's engine always there)
     $storage_get(PEDAL_OFF_KEY) != "1":
    if in_plugin():                             # (its Web MIDI is the plugin's: nothing to allow)
      discard set_timeout(proc () = connect_now(false), 0)   # (once the page has drawn)
    else: midi_allowed(proc (ok: bool) = (if ok: connect_now(false)))
  listen_storage(proc (key: cstring) = storage_changed($key))
  # Switches (when a click presses them: `click_use`), the jacks' switches, the push
  # and the encoder's buttons are pressed while held, wherever the pointer goes
  # before it's let go. (A click that selects: the switch's onclick.)
  listen_capture("scroll", proc (ev: Event) = page_scroll_at = now_ms())
  listen("pointerdown", proc (ev: Event) =
    selects_at_down = selects
    choosing_at_down = choosing()
    mouse_focus(true)
    if ev.button_of != 0: return              # (the right button's kept for a menu)
    # A touch that stops a scroll (a flick still moving) only stops it: nothing pressed or turned.
    if $ev.pointer_type == "touch" and now_ms() - page_scroll_at < 250: return
    let sw = ev.closest_data("#left .sw", "id")
    if sw != "" and ev.click_of.press and not choosing(): press(parse_int($sw), true)
    let pd = ev.closest_data("#left [data-pad]", "pad")
    if pd != "" and ev.click_of.press and not choosing(): pad_press($pd, true)
    let dl = ev.closest_data("#left [data-dial]", "dial")
    if dl != "" and ev.click_of.press and not choosing():
      if ev.inside(".labenc"): enc_down($dl, ev.client_y)    # (a controller's encoder: pushed too)
      else:
        dial_drag = $dl
        dial_drag_y = ev.client_y
    if ev.inside("#left .encctl") and ev.click_of.press and not choosing(): enc_down("pedal", ev.client_y)
    let toe_j = ev.closest_data("[data-toe]", "toe")
    if toe_j != "": toe(parse_int($toe_j), true)
    if ev.closest_data("[data-push]", "push") != "": push(true)
    if ev.inside("#screenbig"):         # (the panel's screen, as the encoder: dragged, turned; pressed, pushed)
      enc_down("pedal", ev.client_y)
    if ev.closest_data("[data-hold]", "hold") != "": sim_hold()
    let dir = ev.closest_data("[data-turn]", "turn")
    if dir != "":                            # (held: it repeats, after a moment, as − and + do)
      ev.prevent_default()
      turn_stop()
      turn_held(parse_int($dir), 0))
  # Over the pedal (a narrow window), the panel closes at a click on the pedal's side that
  # selects nothing (in Play, a press; in Select, something that can't be): not the top
  # bar, a menu or a field. Not while choosing (a pick, a group's gear): the panel's back after.
  listen("click", proc (ev: Event) =
    if panel_open and selects == selects_at_down and not choosing_at_down and narrow() and ev.inside("#left") and
       not ev.inside("#left .bar, .menu") and not ev.in_field:
      panel_open = false
      redraw())
  # An ⓘ's bubble goes at a click elsewhere, or a scroll.
  listen("click", proc (ev: Event) =
    if tip_open != "" and not ev.inside(".info"):
      tip_open = ""
      redraw())
  listen_capture("scroll", proc (ev: Event) =
    if tip_open != "":
      tip_open = ""
      redraw())
  # The knob layout preview: a click picks a switch, and a click on another swaps them
  # (dragging one onto another swaps too: `drag_drop`).
  listen("click", proc (ev: Event) =
    let k = ev.closest_data("[data-kl]", "kl")
    if drag_swallow or k == "" or sel.t != "switch" or kl_swap == nil: return
    let idx = parse_int(sel.id)
    let a = parse_int($k)
    if kl_pick == (idx, a): kl_pick = (-1, -1)
    elif kl_pick[0] == idx and kl_pick[1] >= 0:
      let p = kl_pick[1]
      kl_pick = (-1, -1)
      kl_swap(p, a)
    else: kl_pick = (idx, a)
    redraw())
  listen("pointerup", proc (ev: Event) =
    for i in 1 .. drawn.switches:
      if sw_down[i - 1]: press(i, false)
    for j in 1 .. drawn.jacks:
      if toe_down[j - 1]: toe(j, false)
    let pads_down = pad_down
    for key in pads_down: pad_press(key, false)
    dial_drag = ""
    enc_up()
    if push_down: push(false))
  listen("input", proc (ev: Event) =
    let j = ev.closest_data("#left [data-exp]", "exp")
    if j == "": return
    let v = parse_int($ev.value_of)
    exp_pos[parse_int($j) - 1] = v
    if sim != nil: sim.set_expression(parse_int($j) - 1, v / 127)
    redraw())
  listen("pointermove", proc (ev: Event) =
    enc_move(ev.client_y)
    if dial_drag == "": return
    let steps = int((dial_drag_y - ev.client_y) / 3)      # up turns it up, a step every 3 px
    if steps == 0: return
    dial_drag_y -= float(steps * 3)
    dial_turn(dial_drag, steps))
  listen("wheel", proc (ev: Event) =
    # A scroll of the page goes on over a knob (or the encoder, or the screen) it reaches: only a
    # wheel that starts there turns it (a pause in the scroll starts over).
    let t = now_ms()
    # (Picking, or choosing a group's gear: nothing turns; the page scrolls.)
    let over = not choosing() and (ev.inside("#left [data-dial]") or ev.inside(".encctl") or ev.inside("canvas.lcd"))
    if not over or t - page_wheel_at < 400:
      page_wheel_at = t
      return
    let dl = ev.closest_data("#left [data-dial]", "dial")
    if dl != "" and click_use != CLICK_EDIT:
      ev.prevent_default()
      dial_turn($dl, if ev.delta_y > 0: -1 else: 1)
    elif ev.inside(".encctl"):
      ev.prevent_default()
      if ev.delta_y != 0: encoder_scrolled(ev.delta_y)
    elif ev.inside("canvas.lcd"):         # the screen (either) turns the encoder: down the list is clockwise
      ev.prevent_default()
      screen_scrolled(ev.delta_y))
  listen("keydown", proc (ev: Event) =
    let k = $ev.key_of
    if k == "Tab": mouse_focus(false)
    if k == "Escape":
      if tip_open != "": tip_open = ""
      elif adding != nil:                   # Add gear: its search cleared, then it closed
        if adding.query != "":
          adding.query = ""
          adding.hi = 0
        else: adding = nil
      elif replacing != nil: replacing = nil
      elif updating != nil: updating = nil
      elif making != nil: making = nil
      elif learn_gear != "": learn_close()
      elif drag.on: drag_cancel()
      elif picking != nil: picking = nil
      elif group_edit != "": group_edit = ""
      elif open_menu != "": open_menu = ""
      elif panel_open and narrow() and not ev.in_field: panel_open = false   # (over the pedal)
      elif click_use == CLICK_EDIT and not ev.in_field: to_play()             # the picker off
      else: return
      redraw()
      return
    if ev.in_field: return
    if ev.mod_z:
      ev.prevent_default()
      if ev.shift: redo() else: undo()
      redraw()
      return
    if k.len == 1 and k[0] in Digits and not ev.repeated:
      press((parse_int(k) + 9) mod 10 + 1, true)
    elif k in ["g", "G"] and not (ev.meta_key or ev.ctrl_key or ev.alt_key) and adding == nil:   # Add gear
      add_gear_clicked()
      redraw()
    elif k in ["v", "V", "h", "H"] and not (ev.meta_key or ev.ctrl_key or ev.alt_key):   # Select, Play
      if k in ["v", "V"]: click_use = CLICK_EDIT
      elif click_use == CLICK_EDIT: to_play()
      redraw())
  listen("keyup", proc (ev: Event) =
    let k = $ev.key_of
    if k.len == 1 and k[0] in Digits and not ev.in_field: press((parse_int(k) + 9) mod 10 + 1, false))
  listen("pointerdown", drag_down)
  listen("pointermove", drag_moved)
  listen("pointerup", drag_up)
  listen("pointercancel", proc (ev: Event) =
    dial_drag = ""                          # (a touch that became a scroll: no knob turning on)
    enc_cancel()
    drag_cancel()
    redraw())
  listen("touchmove", proc (ev: Event) =
    if drag.on: ev.prevent_default())         # the page doesn't scroll under a drag
  listen("contextmenu", proc (ev: Event) =
    if drag.armed and drag.touch: ev.prevent_default())
  listen_capture("click", proc (ev: Event) =
    if drag_swallow:
      drag_swallow = false
      ev.swallow)
  listen("pointerdown", step_start)
  listen("pointerup", proc (ev: Event) = (step_end(); turn_stop()))
  listen("pointercancel", proc (ev: Event) = (step_end(); turn_stop()))
  listen("blur", proc (ev: Event) = (step_end(); turn_stop()))
  listen("mousedown", proc (ev: Event) =
    if open_menu != "" and not ev.inside(".menuwrap"):
      open_menu = ""
      redraw())
  listen("resize", proc (ev: Event) =
    if short_window() != short_was: redraw()     # (taller or shorter than a short window's: its layout)
    after_render())
  raf(sim_frame)
  set_renderer(render, "root", after_render)

start()
