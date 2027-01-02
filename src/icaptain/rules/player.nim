## A rules program on the pedal: runtime + gestures + the physical controls.
##
## Core0 hands it raw edges, encoder turns, pedal positions, incoming MIDI and
## the clock; it hands back MIDI to send and each switch's LED color. No HAL
## here, so the host tests drive it exactly as core0 does.

import ./[runtime, gestures, knob_edit]
import ../models/[midi, palette]
from ../core import EXP_ON_PCT, EXP_OFF_PCT
from ../pad import Beat, PadColor, init, look_now, pad_light, pad_message_of, on_flash
import ../controllers

export runtime, knob_edit, controllers

const
  BLINK_MS* = 250          ## blink half-period
  EXP_DEADBAND = 2         ## pedal positions closer than this are jitter

type
  FollowKind* = enum
    ## A control mirroring one of the pedal's (CONTROLLERS.md, "Mirroring"): what it
    ## did, for core0 to put in below the rig, as the pedal's own control
    ## (`take_follows`).
    FK_SWITCH        ## footswitch `index` (0-based) down (`value` 1) or up (0)
    FK_TURN          ## the encoder turned `value` detents
    FK_PUSH          ## the encoder's push down (1) or up (0)
    FK_JACK          ## expression jack `index` at `value` (0..127; -1: let go, the jack's own)
  Follow* = object
    kind*: FollowKind
    index*, value*: int

  Player* = object
    rt*: Runtime
    gest: Gestures
    switch_ctl: seq[int]   ## physical switch -> control (-1: none); a switch the same as a
                           ## pad: the pad's (CONTROLLERS.md, "The same as")
    switch_own: seq[int]   ## ...that switch's own control, for its label (-1: it's its own)
    exp_ctl: seq[int]      ## expression jack -> control
    ed_sw, std_sw: seq[int]    ## per switch: the editor's section's control, the pedal's (-1: none)
    ed_exp, std_exp: seq[int]  ## ...per jack
    ed_enc, std_enc: int       ## ...the encoder's
    routed: tuple[switches, pedals: seq[bool], encoder: bool]   ## what runs the editor's (`restrict`)
    exp_last: seq[int]
    encoder_ctl: int
    pad_ctl: seq[int]      ## the program's pads (a controller's, CONTROLLERS.md): their controls,
                           ## gestures slot `switches + k` each
    pad_sent: seq[int]     ## ...the color each was last sent (`PadColor`; -1: none yet: the
                           ## rig's state sends it first, `resync`)
    pad_out: seq[MidiMsg]  ## ...their color messages, to go out (`take_routed`)
    pad_next: seq[int64]   ## ...when each light goes again (its gear's `refresh`; -1: not yet sent,
                           ## or never)
    pad_same: seq[int]     ## ...what each is the same as (`same_word`; -1: its own control)
    sw_look: seq[int]      ## per switch: its LED as it shows (`follow_light`), for the pads and
                           ## footswitches mirroring it
    sw_same: seq[int]      ## ...the footswitch it mirrors (0-based; -1: none): pressed, that's pressed
    exp_same: seq[int]     ## per jack: what it mirrors (`same_word`; -1: nothing)
    exp_down: seq[bool]    ## ...set up as a switch (or mirroring one): pressed (`EXP_ON_PCT`)
    enc_same: int          ## what the pedal's encoder mirrors (`same_word`: a jack, a dial; -1: nothing)
    follow_out: seq[Follow]  ## what the controllers did as the pedal's own controls (`take_follows`)
    jack_at: seq[int]      ## per jack: where it is (core0 says, `jack_is`; a dial the same as it moves it)
    jack_name: seq[string] ## ...the knob it last turned, as a dial's popup names it ("": none yet)
    jack_value: seq[int]   ## ...and its value
    jack_turned: int       ## the dial that just moved a jack: its popup once the jack's turned (-1: none)
    pad_echo: seq[tuple[msg: MidiMsg, at: int64]]
                           ## ...and those sent in the last PAD_ECHO_MS: one coming back
                           ## (a host routing the pedal's output into it) isn't a press
    switch_n: int          ## the board's switches
    # Controllers beside the pedal (CONTROLLERS.md): their dialects, and their dials and faders.
    ctl_dialect: seq[Dialect]
    ctl_encoding: seq[Encoding]
    answering: set[Dialect] ## the dialects whose controller answers lately (io_core says)
    dial_last: seq[int]    ## per dial: the last value it sent (-1: none since connecting): an
                           ## absolute dial's baseline, a fader's position
    dial_acc: seq[int]     ## ...a turn's remainder, scaled to its knob's range
    dial_set: seq[int]     ## ...a fader: the value it last set (-1: none): picked up while
                           ## the knob's still there
    dial_shown: seq[int]   ## ...its knob's value as its controller's screen last showed it, or
                           ## as it was at the rig's state (-2: before that, `resync`)
    dial_pos: seq[int]     ## ...its position, 0..127, its knobs each over its range (-1: from its first knob)
    dial_val: seq[int]     ## ...its first knob's value when it last set it (another: it was changed
                           ## from elsewhere, and the position follows it)
    sysex_out: seq[seq[uint8]]  ## to the controllers: a MiniLab's pad colors, popups, init (`take_sysex`)
    # A MiniLab's screen (CONTROLLERS.md, "The MiniLab 3"): a popup only in answer to one of
    # its knobs or faders; any other change to a knob it moves as its plain text for VIEW_MS,
    # then its resting text (the rig's name and the page's) again.
    lab_on: bool           ## the rig plays a MiniLab
    lab_hold*: int64       ## after its init: nothing to its screen till then (its "Bank A" popup)
    lab_rest: array[2, string]   ## its resting text (`set_lab_rest`)
    lab_rest_set: bool
    lab_text: array[2, string]   ## a knob changed from elsewhere, shown till lab_text_until
    lab_text_until: int64
    lab_shown: array[2, string]  ## the plain text last sent...
    lab_sent: bool               ## ...if any since its init or the rig's state
    lab_sent_at: int64           ## ...when (MINILAB_TEXT_GAP_MS between)
    view_param: int        ## the knob a controller last turned (-1: none), shown on the pedal
    turned: int            ## ...the dial or fader that turned it (-1: none)
    view_until: int64      ## ...until then (`viewing`)
    colors: seq[int]       ## per switch, refreshed when the runtime is dirty
    blinks: seq[int]       ## ...each one's blink (`Led.blink`)
    labels: seq[string]
    off_level*: int        ## the rig's off brightness: a light with the tempo between flashes
    # Editing a switch's knobs from the footswitches (`knob_edit`).
    rows: seq[seq[int]]    ## the board's switches by row
    edit_ctl: int          ## the control whose knobs are being edited (-1: none)
    edit_sw*: int          ## ...its switch (0-based)
    layout*: KnobLayout    ## ...and where the arrows and knob switches are
    arrow: int             ## the arrow held down: -1 down, 1 up, 0 none
    arrow_at, next_step: int64
    last_input: int64      ## for the timeout
    clock: int64           ## the last time the player was given
    edit_down: seq[bool]   ## per switch: pressed while editing (its release is the editing's too)
    touch_last: seq[int]   ## per jack: where a standard pedal was when it last counted as a touch
    edit_pedal: seq[int]   ## per jack while editing: where it was when it last counted (-100: not read yet)
    edit_pedal_knob: int   ## ...the knob those readings were taken for

proc dialects*(self: Player): set[Dialect]
proc route(self: var Player, switches: open_array[bool], encoder: bool,
           pedals: open_array[bool])

proc init*(_: type Player, prog: Program, switches, pedals: int,
            rows: seq[seq[int]] = @[]): Player =
  ## `prog` must have passed `verify`. `rows`: the board's switches by row
  ## (`Board.switch_rows`; empty: rows of five).
  result.rt = Runtime.init(prog)
  result.rows = rows
  if rows.len == 0:
    var row: seq[int]
    for i in 0 ..< switches:
      row.add i
      if row.len == 5:
        result.rows.add row
        row = @[]
    if row.len > 0: result.rows.add row
  result.edit_ctl = -1
  result.edit_sw = -1
  result.edit_down = new_seq[bool](switches)
  result.switch_n = switches
  for c in 0 ..< prog.count(H_CONTROLS):
    if prog.ctl_kind(c) == CK_PAD:
      result.pad_ctl.add c
      result.pad_sent.add -1
      result.pad_next.add -1
      result.pad_same.add prog.ctl_same(c)
  let hold = if prog.words > 0: prog.hdr(H_HOLD_MS) else: prog.shdr(H_HOLD_MS)
  result.gest = Gestures.init(switches + result.pad_ctl.len, hold_ms = hold.clamp(300, 10000))
  for k in 0 ..< prog.controller_count:
    result.ctl_dialect.add dialect_of(prog.controller_dialect(k))
    result.ctl_encoding.add Encoding(prog.controller_encoding(k).clamp(0, ord(high(Encoding))))
  for d in 0 ..< prog.dial_count:
    result.dial_last.add -1
    result.dial_acc.add 0
    result.dial_set.add -1
    result.dial_shown.add -2
    result.dial_pos.add -1
    result.dial_val.add -1
  result.sw_look = new_seq[int](switches)
  result.jack_at = new_seq[int](pedals)
  result.jack_name = new_seq[string](pedals)
  result.jack_value = new_seq[int](pedals)
  result.jack_turned = -1
  result.view_param = -1
  result.turned = -1
  result.lab_on = DL_MINILAB3 in result.dialects
  for k, c in result.pad_ctl:
    result.gest.set_doubletap(switches + k, prog.ctl_handler(c, EV_DOUBLETAP) >= 0)
  # Each switch, jack and the encoder: the editor's section's control if it has
  # one, else the pedal's own (`restrict` says which run).
  let na = prog.hdr(H_CONTROLS)
  proc find(p: Program, kind: ControlKind, index: int, editor: bool): int =
    for c in (if editor: 0 else: na) ..< (if editor: na else: p.count(H_CONTROLS)):
      if p.ctl_kind(c) == kind and (kind == CK_ENCODER or p.ctl_index(c) == index): return c
    -1
  for i in 0 ..< switches:
    result.ed_sw.add prog.find(CK_SWITCH, i + 1, true)
    result.std_sw.add prog.find(CK_SWITCH, i + 1, false)
  for j in 0 ..< pedals:
    result.ed_exp.add prog.find(CK_EXPRESSION, j + 1, true)
    result.std_exp.add prog.find(CK_EXPRESSION, j + 1, false)
  result.ed_enc = prog.find(CK_ENCODER, 1, true)
  result.std_enc = prog.find(CK_ENCODER, 1, false)
  result.switch_ctl = new_seq[int](switches)
  result.switch_own = new_seq[int](switches)
  result.sw_same = new_seq[int](switches)
  result.exp_ctl = new_seq[int](pedals)
  result.exp_last = new_seq[int](pedals)
  result.exp_same = new_seq[int](pedals)
  for j in 0 ..< pedals: result.exp_last[j] = -100
  result.exp_down = new_seq[bool](pedals)
  var all_sw = new_seq[bool](switches)
  var all_exp = new_seq[bool](pedals)
  for i in 0 ..< switches: all_sw[i] = result.ed_sw[i] >= 0
  for j in 0 ..< pedals: all_exp[j] = result.ed_exp[j] >= 0
  result.routed = (all_sw, all_exp, result.ed_enc >= 0)
  result.route(all_sw, result.ed_enc >= 0, all_exp)
  result.touch_last = new_seq[int](pedals)
  for x in result.touch_last.mitems: x = -100
  result.edit_pedal = new_seq[int](pedals)
  result.edit_pedal_knob = -1
  result.colors = new_seq[int](switches)
  result.blinks = new_seq[int](switches)
  result.off_level = 10
  result.labels = new_seq[string](switches)

proc keep*(self: Player, changed = false): Kept = self.rt.keep(changed)
  ## What a program replacing this one live keeps (`Runtime.restore`).

proc restore*(self: var Player, kept: Kept) = self.rt.restore(kept)

proc power_on*(self: var Player) = self.rt.power_on
  ## The program's start steps, once at power-on (`take_midi` has what they sent).

proc refresh(self: var Player)
proc send_pads*(self: var Player)
proc sent_pad(self: var Player, m: MidiMsg)

proc controllers_afresh(self: var Player, only: set[Dialect])

proc resync*(self: var Player, editor = true) =
  ## The rig's state as it stands, sent (`take_midi` has it): after a boot or a
  ## rig loaded. The pads' lights too, each the first time; a MiniLab's
  ## resting text (not its init: that's for it newly there, `minilab_init`);
  ## the dials start afresh (CONTROLLERS.md). `editor`: the editor's section's
  ## too (false: only the pedal's own runs).
  self.rt.resync(editor)
  if not editor: return
  self.controllers_afresh({low(Dialect) .. high(Dialect)})
  self.lab_sent = false
  self.send_pads()

proc exp_positions*(self: Player): seq[int] = self.exp_last
  ## Where each jack was last: a program replacing this one starts from
  ## there, so an upload doesn't read as the pedals moving.

proc set_exp_positions*(self: var Player, positions: seq[int]) =
  for j in 0 ..< min(positions.len, self.exp_last.len): self.exp_last[j] = positions[j]

proc runs*(self: Player, kind: ControlKind, index: int): bool =
  ## The editor's section has a control for this (1-based; the encoder: any).
  case kind
  of CK_SWITCH: index - 1 in 0 ..< self.ed_sw.len and self.ed_sw[index - 1] >= 0
  of CK_EXPRESSION: index - 1 in 0 ..< self.ed_exp.len and self.ed_exp[index - 1] >= 0
  of CK_ENCODER: self.ed_enc >= 0
  of CK_PAD: false

proc route(self: var Player, switches: open_array[bool], encoder: bool,
           pedals: open_array[bool]) =
  ## Which control each switch, jack and the encoder plays: the editor's
  ## section's where it's marked advanced, else the pedal's own. Only those run.
  let p = self.rt.prog
  var mask = 0'u64
  for c in p.hdr(H_CONTROLS) ..< p.count(H_CONTROLS): mask = mask or (1'u64 shl c)   # (the pedal's: all)
  for i in 0 ..< self.switch_ctl.len:
    let ed = i < switches.len and switches[i] and self.ed_sw[i] >= 0
    var c = if ed: self.ed_sw[i] else: self.std_sw[i]
    if ed: mask = mask or (1'u64 shl c)
    self.switch_own[i] = -1
    self.sw_same[i] = -1
    let w = if c >= 0: p.ctl_same(c) else: -1
    if w >= 0 and same_kind(w) == CK_PAD:
      self.switch_own[i] = c                   # mirroring a pad: it plays the pad's control
      c = same_index(w)
    elif w >= 0 and same_kind(w) == CK_EXPRESSION:
      self.switch_own[i] = c                   # ...a jack set up as a switch: the jack's
      c = self.ed_exp[same_index(w) - 1]
    elif w >= 0 and same_kind(w) == CK_SWITCH:
      self.sw_same[i] = same_index(w) - 1      # ...a footswitch: pressed, it's pressed (`switch_edge`)
    self.switch_ctl[i] = c
    self.gest.set_doubletap(i, c >= 0 and p.ctl_handler(c, EV_DOUBLETAP) >= 0)
  let ed_enc = encoder and self.ed_enc >= 0
  self.encoder_ctl = if ed_enc: self.ed_enc else: self.std_enc
  if ed_enc: mask = mask or (1'u64 shl self.encoder_ctl)
  self.enc_same = if self.encoder_ctl >= 0: p.ctl_same(self.encoder_ctl) else: -1
  for j in 0 ..< self.exp_ctl.len:
    let ed = j < pedals.len and pedals[j] and self.ed_exp[j] >= 0
    self.exp_ctl[j] = if ed: self.ed_exp[j] else: self.std_exp[j]
    if ed: mask = mask or (1'u64 shl self.exp_ctl[j])
    self.exp_same[j] = if self.exp_ctl[j] >= 0: p.ctl_same(self.exp_ctl[j]) else: -1
  for c in self.pad_ctl: mask = mask or (1'u64 shl c)     # (always the program's)
  self.rt.enabled = mask
  self.rt.dirty = true

proc restrict*(self: var Player, switches: open_array[bool], encoder: bool,
               pedals: open_array[bool]) =
  ## Run the editor's section's controls only where marked advanced; the
  ## pedal's own controls run the rest. The editor's others are ignored (their
  ## controls were made standard on the pedal).
  self.routed = (@switches, @pedals, encoder)
  self.route(switches, encoder, pedals)

proc find_std(self: var Player) =
  let p = self.rt.prog
  let na = p.hdr(H_CONTROLS)
  proc find(kind: ControlKind, index: int): int =
    for c in na ..< p.count(H_CONTROLS):
      if p.ctl_kind(c) == kind and (kind == CK_ENCODER or p.ctl_index(c) == index): return c
    -1
  for i in 0 ..< self.std_sw.len: self.std_sw[i] = find(CK_SWITCH, i + 1)
  for j in 0 ..< self.std_exp.len: self.std_exp[j] = find(CK_EXPRESSION, j + 1)
  self.std_enc = find(CK_ENCODER, 1)

proc set_standard*(self: var Player, prog: Program, kept: seq[KeptMemory]) =
  ## The pedal's own section made again (`Runtime.set_std`, `kept` the old
  ## one's `std_kept`): the editor's carries on as it is, a switch held too.
  self.rt.set_std(prog, kept)
  self.find_std()
  let r = self.routed
  self.route(r.switches, r.encoder, r.pedals)

proc sync_bridge*(self: var Player) =
  ## Each standard switch's state, as the pedal's section has it, to the
  ## editor's steps that follow one (`switch`: they run on a change).
  let p = self.rt.prog
  for i in 0 ..< p.std_switches:
    if p.std_control(i) >= 0:
      let on = self.rt.std_is_on(i)
      self.rt.bridge_update(i, on, if on: 127 else: 0)

proc bridge_seed*(self: var Player, i: int, on: bool, value: int) =
  self.rt.bridge_seed(i, on, value)

proc bridge_update*(self: var Player, i: int, on: bool, value: int) =
  ## Standard switch i (0-based) is in this state now (pressed, set by MIDI, or
  ## by the program): the program's `switch` handlers run if it changed.
  self.rt.bridge_update(i, on, value)

proc touched*(self: var Player) =
  ## Something the program doesn't run was touched (a standard switch, the
  ## encoder doing the pedal's own thing): the document's `touched` steps.
  ## What the program runs calls them itself.
  self.rt.touched()

proc set_pedal*(self: var Player, battery: int, has_battery: bool, brightness: int, tuner = false) =
  ## The pedal as it is now, for the program to read (`{"pedal": ...}`).
  ## Power comes through `power_changed`. The tuner opened or closed (not by a
  ## step: the encoder, the menus, an editor) runs its own steps.
  self.rt.battery = battery
  self.rt.has_battery = has_battery
  self.rt.brightness = brightness
  self.rt.tuner_changed(tuner)

proc set_tuner*(self: var Player, open: bool) =
  ## The tuner as it is, without running anything (a program just started).
  if self.rt.tuner != open:
    self.rt.tuner = open
    self.rt.dirty = true

proc power_changed*(self: var Player, power: bool) =
  ## On power (USB) or off it: the document's `power_changed` steps, if it changed.
  self.rt.power_changed(power)

proc set_power*(self: var Player, power: bool) =
  ## The power state, without running anything (a program just started).
  self.rt.power = power

proc take_brightness*(self: var Player): int =
  ## The brightness a step set since the last call (0..100), or -1.
  result = self.rt.brightness_set
  self.rt.brightness_set = -1

proc tempo_bpm*(self: Player): int = self.rt.tempo
  ## The rig's tempo now (BPM).

proc set_tempo_start*(self: var Player, bpm: int) = self.rt.set_tempo_start(bpm)
  ## The rig's tempo as it starts (its config's), and now.

proc follow_tempo*(self: var Player, following: bool, bpm = 0) = self.rt.follow_tempo(following, bpm)
  ## A MIDI clock comes in, at `bpm` (0: not known yet): the rig's tempo is its.

proc set_tempo*(self: var Player, bpm: int) = self.rt.set_tempo_now(bpm)
  ## The rig's tempo now (the pedal's menus; a clock coming in keeps its own).

proc take_tapped*(self: var Player): int64 =
  ## When a Tap tempo step last set the tempo since the last call (ms), or -1.
  result = self.rt.tapped
  self.rt.tapped = -1

proc take_tuner*(self: var Player): int =
  ## The tuner a step opened (1) or closed (0) since the last call, or -1.
  result = self.rt.tuner_set
  self.rt.tuner_set = -1

proc pedal_touched*(self: var Player, j, position: int) =
  ## A standard pedal's position, every pass: a real move is a touch (the
  ## first reading isn't).
  if j < 0 or j >= self.touch_last.len: return
  let last = self.touch_last[j]
  if last == -100 or abs(position - last) >= EXP_DEADBAND:
    self.touch_last[j] = position
    if last != -100: self.rt.touched()

proc light*(self: Player, i: int): int = self.rt.light(i)
  ## Switch i's (0-based) color a step set (`pack_look`), or -1: whatever
  ## it shows otherwise. Standard switches too.

proc take_switch_sets*(self: var Player): seq[SwitchSet] =
  ## The program's requests to change standard switches, for the engine.
  result = move self.rt.switch_sets
  self.rt.switch_sets.set_len(0)

proc deliver(self: var Player, evs: seq[GestureEvent]) =
  for e in evs:
    let ev = case e.gesture
      of G_PRESS: EV_PRESS
      of G_RELEASE: EV_RELEASE
      of G_HOLD: EV_HOLD
      of G_DOUBLETAP: EV_DOUBLETAP
    let c = if e.switch < self.switch_n: self.switch_ctl[e.switch] else: self.pad_ctl[e.switch - self.switch_n]
    self.rt.switch_event(c, ev)

# --- editing a switch's knobs from the footswitches -----------------------------

proc knob_editing*(self: Player): bool = self.rt.editing >= 0

proc sync_edit(self: var Player, now: int64) =
  ## Follow the runtime into and out of editing: where the arrows and knob
  ## switches are, and the timeout from now.
  if self.rt.editing == self.edit_ctl: return
  self.edit_ctl = self.rt.editing
  self.arrow = 0
  self.edit_pedal_knob = -1      # (edit_pedal starts over)
  self.edit_sw = -1
  self.layout = KnobLayout(down: -1, up: -1)
  if self.edit_ctl < 0: return
  for i, c in self.switch_ctl:
    if c == self.edit_ctl: self.edit_sw = i
  let n = self.rt.edit_count
  var places: seq[int]
  let first = self.rt.prog.ctl_first_param(self.edit_ctl)
  for k in 0 ..< n: places.add self.rt.prog.param_switch(first + k)
  self.layout = arranged(self.rows, self.edit_sw, n, self.rt.prog.ctl_arrows(self.edit_ctl), places)
  self.last_input = now

proc end_edit*(self: var Player) =
  self.rt.edit_end()
  self.sync_edit(self.clock)

proc edit_edge*(self: var Player, i: int, down: bool, now: int64) =
  ## Switch i while editing (any switch, standard or not): the held switch
  ## finishes, the arrows step, a knob switch picks its knob, the rest do
  ## nothing.
  self.clock = now
  if not self.knob_editing: return
  if not down:
    if (self.arrow < 0 and i == self.layout.down) or (self.arrow > 0 and i == self.layout.up):
      self.arrow = 0
    return
  self.last_input = now
  let (r, k) = self.layout.role(self.edit_sw, i)
  case r
  of KR_HELD: self.end_edit()
  of KR_DOWN, KR_UP:
    self.arrow = if r == KR_DOWN: -1 else: 1
    self.arrow_at = now
    self.next_step = now + REPEAT_DELAY_MS
    self.rt.edit_step(self.arrow)
  of KR_KNOB: self.rt.edit_select(k)
  of KR_NONE: discard

proc pedal_continuous*(self: Player, j: int): bool =
  ## Jack j (0-based) is the program's, and it follows the pedal's position.
  j >= 0 and j < self.exp_ctl.len and self.exp_ctl[j] >= 0 and
    self.rt.prog.ctl_handler(self.exp_ctl[j], EV_CHANGE) >= 0

proc edit_pedal*(self: var Player, j, position: int, now: int64) =
  ## A continuous pedal's 0..127 position, every pass while editing
  ## (FIRMWARE-CHANGES 33): once it moves past the deadband during this
  ## editing, the selected knob takes its position over the knob's range. No
  ## soft takeover, but where a pedal rests when editing starts, or when
  ## another knob is picked, is never applied. A move counts as input (the
  ## timeout).
  if not self.knob_editing or j < 0 or j >= self.edit_pedal.len: return
  let k = self.rt.edit_knob
  if k != self.edit_pedal_knob:
    self.edit_pedal_knob = k
    for x in self.edit_pedal.mitems: x = -100
  let last = self.edit_pedal[j]
  if last == -100:
    self.edit_pedal[j] = position
    return
  if abs(position - last) < EXP_DEADBAND and not (position in [0, 127] and position != last):
    return
  self.edit_pedal[j] = position
  self.clock = now
  self.last_input = now
  self.rt.edit_set(position)

proc pedal_rest*(self: var Player, j, position: int) =
  ## Jack j is at `position` without that being a move: its job picks up from
  ## here (after editing, which had the pedal).
  if j >= 0 and j < self.exp_last.len:
    self.exp_last[j] = position
    self.touch_last[j] = position

proc edit_tick(self: var Player, now: int64) =
  ## A held arrow repeating, faster the longer it's held; the timeout.
  if not self.knob_editing: return
  while self.arrow != 0 and now >= self.next_step:
    self.rt.edit_step(self.arrow)
    self.last_input = self.next_step
    self.next_step += repeat_gap(self.next_step - self.arrow_at)
  if now - self.last_input >= EDIT_TIMEOUT_MS: self.end_edit()

proc edit_hold*(self: Player): tuple[sw: int, since: int64, look: int] =
  ## A switch held toward knob editing (its hold, when it comes, opens its
  ## knobs): which (-1: none), since when, and its color lit (`lit_look`,
  ## -1: none). Not while editing.
  result = (-1, 0'i64, -1)
  if self.knob_editing: return
  for i, c in self.switch_ctl:
    if c >= 0 and self.rt.edits_on_hold(c):
      let t = self.gest.hold_from(i)
      if t >= 0: return (i, t, self.rt.prog.lit_look(c))

proc hold_ms*(self: Player): int = self.gest.hold_ms
  ## How long a hold takes.

proc edit_role*(self: Player, i: int): tuple[role: KnobRole, knob: int] =
  ## What switch i does while editing ((KR_NONE, -1) when not editing).
  if not self.knob_editing: return (KR_NONE, -1)
  self.layout.role(self.edit_sw, i)

proc tick*(self: var Player, now: int64) =
  ## Fire what's due: held-back presses, holds, timers, a held arrow, the
  ## editing timeout.
  self.clock = now
  var evs: seq[GestureEvent]
  self.gest.tick(now, evs)
  self.deliver(evs)
  self.sync_edit(now)
  self.edit_tick(now)
  self.rt.advance_to(now)

proc edit_owns*(self: Player, i: int, down: bool): bool =
  ## This edge on switch i (any switch, standard too) is the editing's: a
  ## press while editing, or the release of one. A release whose press came
  ## before editing still goes where its press went.
  if i < 0 or i >= self.edit_down.len: false
  elif down: self.knob_editing
  else: self.edit_down[i]

proc switch_edge*(self: var Player, i: int, down: bool, now: int64) =
  ## A switch edge: the program's switches, and while editing, any switch
  ## whose edge is the editing's (`edit_owns`).
  if i < 0 or i >= self.switch_ctl.len: return
  if self.edit_owns(i, down):
    self.edit_down[i] = down
    self.tick(now)
    self.edit_edge(i, down, now)
    return
  if self.sw_same[i] >= 0:                 # mirroring a footswitch: it's pressed (core0 puts it in)
    self.follow_out.add Follow(kind: FK_SWITCH, index: self.sw_same[i], value: ord(down))
    return
  if self.switch_ctl[i] < 0: return
  self.tick(now)
  var evs: seq[GestureEvent]
  self.gest.edge(i, down, now, evs)
  self.deliver(evs)
  self.sync_edit(now)

proc pad_edge(self: var Player, k: int, down: bool, now: int64)
proc mirrored_dial(self: Player, w: int): int
proc dial_move(self: var Player, d, j, pos: int, target = -1, quiet = false)
proc dial_lead(self: var Player, d: int): int

proc encoder_rotate*(self: var Player, delta: int) =
  ## Turned `delta` detents. Mirroring a jack or a dial (CONTROLLERS.md, "Mirroring"),
  ## its position moves a step a detent.
  if self.knob_editing: self.last_input = self.clock
  elif self.enc_same >= 0:
    let (w, target) = (self.enc_same, self.mirrored_dial(self.enc_same))
    if target >= 0: self.dial_move(target, -1, clamp(self.dial_lead(target) + delta, 0, 127), quiet = true)
    elif same_kind(w) == CK_EXPRESSION and same_index(w) - 1 < self.jack_at.len:
      let j = same_index(w) - 1
      self.jack_at[j] = clamp(self.jack_at[j] + delta, 0, 127)
      self.follow_out.add Follow(kind: FK_JACK, index: j, value: self.jack_at[j])
    return
  self.rt.encoder_event(self.encoder_ctl, EV_ROTATE, delta)

proc encoder_click*(self: var Player) =
  ## A click is recognized when the push is let go (a hold opens setup), so
  ## its release follows at once: what a press asked to undo on release (an
  ## action's release, a momentary push turning gear off) is sent then.
  if self.knob_editing: self.last_input = self.clock
  self.rt.encoder_event(self.encoder_ctl, EV_CLICK)
  self.rt.encoder_event(self.encoder_ctl, EV_ENC_RELEASE)

proc expression_input*(self: var Player, j, position: int) =
  ## A pedal's 0..127 position, every pass: only real moves reach the program. Set up
  ## as a switch (press, release or states, no change: what it mirrors pressed too),
  ## pressed at `EXP_ON_PCT` and let go at `EXP_OFF_PCT`. Mirroring (CONTROLLERS.md,
  ## "Mirroring"), that control moved or pressed instead.
  if j < 0 or j >= self.exp_ctl.len or self.exp_ctl[j] < 0: return
  let (c, w, p) = (self.exp_ctl[j], self.exp_same[j], self.rt.prog)
  let pressed = if w >= 0: same_dial(w) < 0 and (same_kind(w) in {CK_SWITCH, CK_PAD} or same_pressed(w))
                else: p.ctl_handler(c, EV_CHANGE) < 0 and
                      (p.ctl_handler(c, EV_EXP_PRESS) >= 0 or p.ctl_handler(c, EV_EXP_RELEASE) >= 0)
  let (on_t, off_t) = ((127 * EXP_ON_PCT) div 100, (127 * EXP_OFF_PCT) div 100)
  if self.exp_last[j] == -100:          # the first reading: where it is, not a move (nothing
    self.exp_last[j] = position         # sent at power-on or a rig loaded, as a standard pedal)
    self.exp_down[j] = position >= on_t
    return
  if pressed:
    let down = if self.exp_down[j]: position > off_t else: position >= on_t
    if down == self.exp_down[j]: return
    self.exp_down[j] = down
    self.exp_last[j] = position
    if w < 0: self.rt.expression_event(c, if down: EV_EXP_PRESS else: EV_EXP_RELEASE)
    elif same_kind(w) == CK_SWITCH: self.follow_out.add Follow(kind: FK_SWITCH, index: same_index(w) - 1, value: ord(down))
    elif same_kind(w) == CK_PAD:
      for k, pc in self.pad_ctl:
        if pc == same_index(w): self.pad_edge(k, down, self.clock)
    else: self.follow_out.add Follow(kind: FK_JACK, index: same_index(w) - 1, value: (if down: 127 else: -1))
    return
  if abs(position - self.exp_last[j]) < EXP_DEADBAND and
      not (position in [0, 127] and position != self.exp_last[j]):
    return
  self.exp_last[j] = position
  if w < 0: self.rt.expression_event(c, EV_CHANGE, position)
  elif same_dial(w) >= 0: self.dial_move(self.mirrored_dial(w), -1, position, quiet = true)
  elif same_index(w) - 1 < self.jack_at.len:
    self.jack_at[same_index(w) - 1] = position
    self.follow_out.add Follow(kind: FK_JACK, index: same_index(w) - 1, value: position)

const PAD_ECHO_MS* = 1000
  ## A pad's color message heard back this soon after it went is its echo.

proc is_echo(self: var Player, m: MidiMsg, now: int64): bool =
  ## `m` is a color message the pedal sent a pad in the last PAD_ECHO_MS,
  ## exactly (channel, note, velocity): its own output come back.
  var k = 0
  while k < self.pad_echo.len:
    if now - self.pad_echo[k].at > PAD_ECHO_MS: self.pad_echo.delete(k) else: inc k
  if m.kind notin {MIDI_NOTE_ON, MIDI_CC}: return false
  for e in self.pad_echo:
    if e.msg.kind == m.kind and e.msg.channel == m.channel and e.msg.data1 == m.data1 and
       e.msg.data2 == m.data2: return true

proc pad_of(self: Player, m: MidiMsg): int =
  ## The program's pad a note is (-1: none).
  if m.kind notin {MIDI_NOTE_ON, MIDI_NOTE_OFF}: return -1
  let key = pad_key(m.channel, int(m.data1))
  for k, c in self.pad_ctl:
    if key_pad(self.rt.prog.ctl_index(c)) == key: return k
  -1

proc has_pads*(self: Player): bool = self.pad_ctl.len > 0
  ## The program has pads (a controller's) to light.

proc has_controllers*(self: Player): bool = self.pad_ctl.len > 0 or self.dial_last.len > 0
  ## The program plays a controller's pads or dials (CONTROLLERS.md).

proc dialects*(self: Player): set[Dialect] =
  ## The dialects of the controllers it plays (Akai's for pads with none).
  for k, c in self.pad_ctl:
    let n = self.rt.prog.ctl_controller(c)
    result.incl (if n < 0: DL_AKAI else: self.ctl_dialect[n])
  for d in 0 ..< self.dial_last.len: result.incl self.ctl_dialect[self.rt.prog.dial_controller(d)]

proc pad_dialect(self: Player, k: int): Dialect =
  let n = self.rt.prog.ctl_controller(self.pad_ctl[k])
  if n < 0: DL_AKAI else: self.ctl_dialect[n]

const NOT_HERE = -100_000
  ## `dial_of`: a dial's CC, but its dial is on other pages only (it does nothing here).

proc controller_page*(self: Player, k: int): int =
  ## The page controller k is on (0-based: CONTROLLERS.md, "Pages", each its own); -1: one page.
  let ps = self.rt.prog.controller_page_state(k)
  if ps < 0: -1 else: self.rt.value(ps)

proc on_page(self: Player, d: int): bool =
  ## Dial d is on the page its controller is on (or on every page).
  let pg = self.rt.prog.dial_page(d)
  pg < 0 or pg == self.controller_page(self.rt.prog.dial_controller(d))

proc mirrored_dial(self: Player, w: int): int =
  ## The dial a `same_word` names (-1: none); one its own on each page and mirrored
  ## on whatever page it's on (`same_follows`), the one on its controller's page (none
  ## there: the one named).
  result = same_dial(w)
  if result < 0 or not same_follows(w): return
  let p = self.rt.prog
  for e in 0 ..< self.dial_last.len:
    if p.dial_controller(e) == p.dial_controller(result) and p.dial_cc(e) == p.dial_cc(result) and self.on_page(e):
      return e

proc dial_of(self: Player, m: MidiMsg): int =
  ## The dial, fader or encoder a CC is (-1: none): its controller's channel and
  ## its CC (an encoder's push: its own CC, as `-2 - d`), the one on this page
  ## (`NOT_HERE`: there's none on it, only on others).
  if m.kind != MIDI_CC: return -1
  let p = self.rt.prog
  result = -1
  for d in 0 ..< self.dial_last.len:
    if p.controller_channel(p.dial_controller(d)) != m.channel: continue
    if p.dial_cc(d) != int(m.data1) and p.dial_push_cc(d) != int(m.data1): continue
    if not self.on_page(d):
      result = NOT_HERE
      continue
    return (if p.dial_cc(d) == int(m.data1): d else: -2 - d)

proc share_last(self: var Player, d, value: int) =
  ## What dial d last sent, for its copies on the other pages too (one knob on the
  ## controller: its baseline and position, so going to a page doesn't jump it).
  let p = self.rt.prog
  for e in 0 ..< self.dial_last.len:
    if p.dial_controller(e) == p.dial_controller(d) and p.dial_cc(e) == p.dial_cc(d):
      self.dial_last[e] = value
      if e != d: self.dial_set[e] = -1     # (a fader moved for another page's knob: picked up again here)

# --- a controller's dials and faders (CONTROLLERS.md) ---------------------------

const
  VIEW_MS* = 2000
    ## A knob a controller turns shows on the pedal's screen this long after
    ## its last turn (`viewing`; the Status setting says whether).

proc knob_name(self: Player, i: int): string =
  ## Param i's knob as the pedal's knob screen names it ("Muff Level": its
  ## gear left out, as there).
  result = self.rt.knob_info(i).name
  if result == "":
    let p = self.rt.prog
    result = self.rt.knob_text(p.param_channel(i), p.param_cc(i))

proc unscaled(v, lo, hi: int): int =
  ## Where a 0..127 position puts a knob at v over [lo, hi] (either way round):
  ## `scaled`'s inverse, rounded.
  var (n, dd) = ((v - lo) * 127, hi - lo)
  if dd == 0: return 0
  if dd < 0: (n, dd) = (-n, -dd)
  clamp((n + dd div 2) div dd, 0, 127)

proc lab_popup(self: var Player, d, bar: int, line1, line2: string) =
  ## A popup over dial d's controller's screen (a MiniLab's: CONTROLLERS.md),
  ## only in answer to its own turn (it shows no other); not while its init's
  ## popup shows.
  let p = self.rt.prog
  if self.ctl_dialect[p.dial_controller(d)] != DL_MINILAB3 or self.clock < self.lab_hold: return
  self.sysex_out.add minilab_popup((if p.dial_fader(d): PK_FADER else: PK_KNOB), bar, line1, line2)

proc jack_of(self: Player, d: int): int =
  ## The expression jack (0-based) dial d is the same as; -1: none.
  let w = self.rt.prog.dial_same(d)
  if w >= 0 and same_dial(w) < 0 and same_kind(w) == CK_EXPRESSION: same_index(w) - 1 else: -1

proc jack_say(self: var Player, d: int, line2 = "") =
  ## A dial the same as a jack, answered: the knob the jack last turned, its name and
  ## value, or the jack's name and where it is, the bar at the jack.
  let j = self.jack_of(d)
  if j < 0 or j >= self.jack_at.len: return
  let named = self.jack_name[j] != ""
  self.lab_popup(d, self.jack_at[j], (if named: self.jack_name[j] else: "EXP " & $(j + 1)),
                 (if line2 != "": line2 elif named: $self.jack_value[j] else: $self.jack_at[j]))

proc jack_answer*(self: var Player, name: string, value: int, channel = -1, cc = -1) =
  ## A jack just moved for a dial the same as it (`take_follows`): the first knob
  ## it turned ("": none; its channel and CC), for the dial's popup. Other dials
  ## of that knob take it as shown: the popup said it (no text after: `knob_changes`).
  let d = self.jack_turned
  if d < 0: return
  self.jack_turned = -1
  let j = self.jack_of(d)
  if j < 0: return
  if cc >= 0:
    let p = self.rt.prog
    for e in 0 ..< self.dial_last.len:
      let i = p.dial_param(e)
      if i >= 0 and self.dial_shown[e] != -2 and p.param_channel(i) == channel and p.param_cc(i) == cc:
        self.dial_shown[e] = self.rt.knob_value(i)
  if name != "":
    let own = self.rt.prog.dial_name(d)           # (the knob's name as the pedal's knob screen says it)
    self.jack_name[j] = if own >= 0: self.rt.prog.str(own) else: name
    self.jack_value[j] = value
  self.jack_say(d)

proc jack_waiting*(self: Player): bool = self.jack_turned >= 0
  ## A dial's popup waits for the jack it moved (`jack_answer`).

proc jack_is*(self: var Player, j, position: int) =
  ## Jack j (0-based) is at `position` (0..127), every pass.
  if j >= 0 and j < self.jack_at.len: self.jack_at[j] = clamp(position, 0, 127)

proc take_follows*(self: var Player): seq[Follow] =
  ## What the controllers' controls that are the same as the pedal's did since the
  ## last call, for core0 to put in as the pedal's own (CONTROLLERS.md, "The same as").
  result = move self.follow_out
  self.follow_out = @[]

proc popup(self: var Player, d: int, line2 = "", target = -1) =
  ## Dial d's first knob (or `target`'s, the dial it mirrors), its name and value, over
  ## d's controller's screen, the bar at the value over the knob's range.
  let p = self.rt.prog
  if self.ctl_dialect[p.dial_controller(d)] != DL_MINILAB3: return
  let i = p.dial_param(if target >= 0: target else: d)
  if i < 0:
    self.jack_say(d, line2)
    return
  let v = self.rt.knob_value(i)
  for e in 0 ..< self.dial_last.len:          # (shown: not a change from elsewhere, `knob_changes`)
    let j = p.dial_param(e)                   # (every dial of the knob: its channel and CC)
    if p.param_word(j) == p.param_word(i) and p.param_cc(j) == p.param_cc(i) and self.dial_shown[e] != -2:
      self.dial_shown[e] = v
  self.lab_popup(d, unscaled(v, p.param_min(i), p.param_max(i)), self.knob_name(i),
                 (if line2 != "": line2 else: $v))

proc knob_changes(self: var Player) =
  ## A knob a MiniLab moves, changed from anywhere but the MiniLab (the
  ## pedal's knob editing, a step, a group): its name and value as the
  ## MiniLab's plain text for VIEW_MS (it takes no popup unasked). The first of
  ## several at once.
  let p = self.rt.prog
  var one = -1
  for d in 0 ..< self.dial_last.len:
    if self.dial_shown[d] == -2 or p.dial_param(d) < 0: continue
    if self.ctl_dialect[p.dial_controller(d)] != DL_MINILAB3: continue
    let v = self.rt.knob_value(p.dial_param(d))
    if not self.on_page(d):                   # (another page's: nothing to say, then or when it's back)
      self.dial_shown[d] = v
      continue
    if v != self.dial_shown[d]:
      self.dial_shown[d] = v
      if one < 0: one = d
  if one >= 0:
    let i = p.dial_param(one)
    self.lab_text = [self.knob_name(i), $self.rt.knob_value(i)]
    self.lab_text_until = self.clock + VIEW_MS

proc lab_wants(self: Player): array[2, string] =
  if self.clock < self.lab_text_until: self.lab_text else: self.lab_rest

proc lab_due(self: Player): int64 =
  ## When the MiniLab's screen next has something to send (-1: nothing).
  if not self.lab_on or not self.lab_rest_set: return -1
  result = -1
  if self.lab_text_until > self.clock: result = self.lab_text_until
  if not self.lab_sent or self.lab_wants != self.lab_shown:
    let t = max(self.lab_hold, (if self.lab_sent: self.lab_sent_at + MINILAB_TEXT_GAP_MS else: 0))
    result = if result < 0: t else: min(result, t)

proc lab_screen(self: var Player) =
  ## The MiniLab's plain text, if it's changed: once its init's popup is
  ## gone, no more than one a MINILAB_TEXT_GAP_MS (a burst: the first, then
  ## the latest).
  if not self.lab_on or not self.lab_rest_set or self.clock < self.lab_hold: return
  let want = self.lab_wants
  if self.lab_sent and (want == self.lab_shown or self.clock < self.lab_sent_at + MINILAB_TEXT_GAP_MS): return
  self.sysex_out.add minilab_text(want[0], want[1])
  self.lab_shown = want
  self.lab_sent = true
  self.lab_sent_at = self.clock

proc set_lab_rest*(self: var Player, line1, line2: string) =
  ## A MiniLab's resting text (the rig's name, the page's: io_core says; with pages of
  ## its own, its page's: CONTROLLERS.md, "Pages"), sent when it changes.
  var line2 = line2
  for k in 0 ..< self.ctl_dialect.len:
    let pg = self.controller_page(k)
    if self.ctl_dialect[k] == DL_MINILAB3 and pg >= 0:
      line2 = self.rt.prog.str(self.rt.prog.controller_page_name(k, pg))
      break
  if self.lab_rest_set and self.lab_rest[0] == line1 and self.lab_rest[1] == line2: return
  self.lab_rest = [line1, line2]
  self.lab_rest_set = true

proc lab_screen_on*(self: Player): bool = self.lab_on
  ## The rig plays a MiniLab: its screen is the pedal's.

proc lab_rest_known*(self: Player): bool = self.lab_rest_set

proc minilab_init*(self: var Player, now: int64): bool =
  ## A MiniLab newly there (the pedal started, USB come up, Arturia's reply
  ## after none): its init, if the rig plays one (true: sent), then nothing to
  ## its screen for MINILAB_INIT_HOLD_MS (its "Bank A" popup), then its text.
  ## Never on a rig loaded: each init brings that popup.
  if not self.lab_on: return false
  self.clock = max(self.clock, now)
  self.sysex_out.add minilab_init()
  self.lab_hold = self.clock + MINILAB_INIT_HOLD_MS
  self.lab_sent = false
  true

proc dial_lead(self: var Player, d: int): int =
  ## Dial d's position (0..127): its own, unless its first knob was changed from
  ## elsewhere since it set it (the pedal's knob editing, a step): then where
  ## that knob is over its range. The others follow only when it turns.
  let p = self.rt.prog
  let i = p.dial_param(d)
  if i < 0: return max(self.dial_pos[d], 0)
  let v = self.rt.knob_value(i)
  if self.dial_pos[d] < 0 or v != self.dial_val[d]:
    self.dial_pos[d] = unscaled(v, p.param_min(i), p.param_max(i))
    self.dial_val[d] = v
  self.dial_pos[d]

proc dial_move(self: var Player, d, j, pos: int, target = -1, quiet = false) =
  ## Dial d to `pos`: each knob it turns over its range, or the jack it mirrors, or
  ## the knobs of `target` (the dial it mirrors); its popup unless `quiet` (not its own
  ## turn: a MiniLab takes text, `knob_changes`).
  let p = self.rt.prog
  let src = d
  let d = if target >= 0: target else: d
  if j >= 0:
    if pos != self.jack_at[j]:
      self.jack_at[j] = pos
      self.follow_out.add Follow(kind: FK_JACK, index: j, value: pos)
      self.jack_turned = d               # (its popup once the jack's turned: `jack_answer`)
    else: self.jack_say(d)
    return
  if pos == self.dial_pos[d]:              # (nowhere new: at an end, or no turn)
    if not quiet: self.popup(src, "", d)
    return
  self.dial_pos[d] = pos
  let first = p.dial_param(d)
  for k in 0 ..< p.dial_params(d):
    let i = first + k
    self.rt.knob_set(i, scaled(pos, p.param_min(i), p.param_max(i)))
  if first >= 0: self.dial_val[d] = self.rt.knob_value(first)
  if not quiet: self.popup(src, "", d)

proc clicks(value: int): int =
  ## A controller's encoder turned: one click a message, either way (a MiniLab's sends 65
  ## right and 62 left, CONTROLLERS.md: not a size).
  if value > 64: 1 elif value < 64: -1 else: 0

proc dial_in(self: var Player, d, value: int, now: int64) =
  ## Dial, fader or encoder d sent `value` (CONTROLLERS.md): its position moves,
  ## and with it the knobs it turns (or the jack it's the same as). A dial:
  ## relative, the turn; absolute, the change since the last (`absolute_turn`);
  ## an encoder's, offset 64. A fader: soft takeover, nothing until it crosses
  ## the position; meanwhile its popup says which way. A MiniLab's screen
  ## answers each with the knob's popup, at once.
  let p = self.rt.prog
  let target = if same_dial(p.dial_same(d)) >= 0: self.mirrored_dial(p.dial_same(d)) else: d   # (the dial it mirrors)
  let i = p.dial_param(target)
  let j = self.jack_of(d)
  self.tick(now)
  self.rt.touched()
  if j < 0 and i >= 0:
    self.view_param = i
    self.view_until = now + VIEW_MS
    self.turned = d
  let cur = if j >= 0: self.jack_at[j] else: self.dial_lead(target)
  if p.dial_fader(d):
    let last = self.dial_last[d]
    self.share_last(d, value)
    var picked = self.dial_set[d] >= 0 and self.dial_set[d] == cur
    if not picked:
      let was = if last >= 0: last else: value
      picked = (was <= cur and value >= cur) or (was >= cur and value <= cur) or abs(value - cur) <= 1
    if not picked:
      self.dial_set[d] = -1
      let at = if i >= 0: $self.rt.knob_value(i) else: $cur
      self.popup(d, (if value < cur: "Move up to " else: "Move down to ") & at, target)
      return
    self.dial_set[d] = value
    self.dial_move(d, j, value, target)
    return
  var turn = if p.dial_kind(d) == DK_ENCODER: clicks(value)
             else: turn_of(self.ctl_encoding[p.dial_controller(d)], value)
  if p.dial_kind(d) != DK_ENCODER and self.ctl_encoding[p.dial_controller(d)] == EN_ABSOLUTE:
    turn = absolute_turn(self.dial_last[d], value)
    self.share_last(d, value)
  self.dial_move(d, j, clamp(cur + turn, 0, 127), target)

proc viewing*(self: Player, now: int64): int =
  ## The knob (a param) a controller turned in the last VIEW_MS, for the
  ## pedal's screen; -1: none.
  if self.view_param >= 0 and now < self.view_until: self.view_param else: -1

proc view_info*(self: Player, i: int): EditKnob = self.rt.knob_info(i)
  ## That knob as the screen shows it.

proc view_due*(self: Player): int64 = self.view_until
  ## When the knob a controller turned stops showing (`viewing`): which of it and one
  ## the encoder or a jack moved is the newer (io_core).

proc param_of*(self: Player, channel, cc: int): int =
  ## The first param on this channel and CC (a knob a switch edits, a controller or a
  ## jack turns: `knob_info`), or -1.
  let p = self.rt.prog
  for i in 0 ..< p.count(H_PARAMS):
    if p.param_channel(i) == channel and p.param_cc(i) == cc: return i
  -1

proc view_rgb*(self: Player, i: int): int =
  ## That knob's color, 0xRRGGBB: as editing it on the pedal shows it (the
  ## first switch whose knobs to edit have it: the rig's color for it, else its
  ## place's, `knob_color`); its own, else the first place's, when none does.
  let p = self.rt.prog
  for c in 0 ..< p.count(H_CONTROLS):
    if p.ctl_kind(c) != CK_SWITCH: continue
    let first = p.ctl_first_param(c)
    for k in 0 ..< p.ctl_params(c):
      let j = first + k
      if p.param_word(j) == p.param_word(i) and p.param_cc(j) == p.param_cc(i):
        let own = p.param_rgb(j)
        return (if own >= 0: own else: knob_rgb(k))
  let own = p.param_rgb(i)
  if own >= 0: own else: knob_rgb(0)

proc take_sysex*(self: var Player): seq[seq[uint8]] =
  ## What goes to the controllers since the last call (a MiniLab's pad
  ## colors, popups and init), each a whole SysEx message.
  self.refresh()
  self.lab_screen()
  result = move self.sysex_out
  self.sysex_out = @[]

proc midi_in*(self: var Player, m: MidiMsg) =
  case m.kind
  of MIDI_CC: self.rt.inbound(IE_CC, m.channel, int(m.data1), int(m.data2))
  of MIDI_PROGRAM_CHANGE: self.rt.inbound(IE_PC, m.channel, int(m.data1), 0)
  of MIDI_NOTE_ON: self.rt.inbound(IE_NOTE, m.channel, int(m.data1), int(m.data2))
  of MIDI_NOTE_OFF: self.rt.inbound(IE_NOTE, m.channel, int(m.data1), 0)
  of MIDI_REALTIME: discard

proc midi_in*(self: var Player, m: MidiMsg, now: int64) =
  ## Incoming MIDI: a pad's note is it pressed (a Note On, velocity above 0)
  ## or let go (a Note Off, or velocity 0), timed as a switch is; a dial's CC
  ## moves its knob; anything else is the program's `on_midi`.
  if self.has_controllers and self.is_echo(m, now): return   # (heard back: not a press, nor `on_midi`'s)
  let d = self.dial_of(m)
  if d == NOT_HERE: return                        # (a dial on other pages: nothing here)
  if d != -1:
    let dd = if d >= 0: d else: -2 - d
    let w = self.rt.prog.dial_same(dd)
    if w >= 0 and same_dial(w) < 0 and same_kind(w) == CK_ENCODER:    # the pedal's encoder: its turns and push
      if d >= 0: self.follow_out.add Follow(kind: FK_TURN, value: clicks(int(m.data2)))
      else: self.follow_out.add Follow(kind: FK_PUSH, value: ord(m.data2 >= 64))
    elif d >= 0: self.dial_in(d, int(m.data2), now)
    return
  let k = self.pad_of(m)
  if k >= 0 and self.pad_same[k] >= 0:            # mirroring a footswitch, a jack or a pad
    let w = self.pad_same[k]
    let down = m.kind == MIDI_NOTE_ON and m.data2 > 0
    if same_kind(w) == CK_SWITCH: self.follow_out.add Follow(kind: FK_SWITCH, index: same_index(w) - 1, value: ord(down))
    elif same_kind(w) == CK_PAD:
      for e, pc in self.pad_ctl:
        if pc == same_index(w): self.pad_edge(e, down, now)
    else: self.follow_out.add Follow(kind: FK_JACK, index: same_index(w) - 1, value: (if down: 127 else: -1))
    return
  if k >= 0:
    self.pad_edge(k, m.kind == MIDI_NOTE_ON and m.data2 > 0, now)
    return
  self.midi_in(m)

proc pad_edge(self: var Player, k: int, down: bool, now: int64) =
  ## Pad k pressed or let go, timed as a switch is.
  self.tick(now)
  var evs: seq[GestureEvent]
  self.gest.edge(self.switch_n + k, down, now, evs)
  self.deliver(evs)

proc take_routed*(self: var Player, upto = int.high): seq[tuple[msg: MidiMsg, output: int]] =
  ## What the program sent since the last call, as wire messages (a PC with
  ## a bank goes out as CC0, CC32, PC), each with where it goes (`OUT_BOTH`,
  ## `OUT_USB`, `OUT_DIN`: its gear's `output`); then the pads' lights that
  ## changed (`OUT_CONTROLLERS`: USB's Controllers port). Only its first
  ## `upto` messages: what came before a request to a switch's record
  ## (`SwitchSet.at`), the rest staying for later.
  self.refresh()
  let n = clamp(upto, 0, self.rt.sent.len)
  for o in self.rt.sent.to_open_array(0, n - 1):
    let ch = o.channel.clamp(1, 16)
    case o.kind
    of MK_CC:
      let m = cc(ch, uint8(o.number), uint8(o.value))
      let d = self.dial_of(m)
      if d >= 0 or d == NOT_HERE: self.sent_pad(m)    # (a dial's own CC: heard back, it isn't a turn)
      result.add (m, o.output)
    of MK_NOTE:
      if o.value > 0: result.add (note_on(ch, uint8(o.number), uint8(o.value)), o.output)
      else: result.add (note_off(ch, uint8(o.number)), o.output)
    of MK_PC:
      if o.msb >= 0:
        result.add (cc(ch, 0, uint8(o.msb and 0x7F)), o.output)
        result.add (cc(ch, 32, uint8(o.lsb and 0x7F)), o.output)
      result.add (program_change(ch, uint8(o.number)), o.output)
    of MK_RT: result.add (realtime_msg(uint8(o.number)), OUT_BOTH)
    of MK_NONE: discard
  for k in n ..< self.rt.sent.len: self.rt.sent[k - n] = self.rt.sent[k]
  self.rt.sent.set_len(self.rt.sent.len - n)
  if n > 16 and self.rt.sent.len == 0: self.rt.sent = @[]   # (a resync's worth: its room back)
  for s in self.rt.switch_sets.mitems: s.at = max(0, s.at - n)
  for m in self.pad_out: result.add (m, OUT_CONTROLLERS)
  self.pad_out.set_len(0)

proc take_midi*(self: var Player): seq[MidiMsg] =
  ## The same, without where each goes.
  for (m, _) in self.take_routed(): result.add m

proc next_due*(self: Player): int64 =
  ## When `tick` next has work, or -1 (lets the caller sleep).
  let a = self.gest.next_due
  var b = self.rt.next_due
  if self.knob_editing:
    let e = if self.arrow != 0: self.next_step else: self.last_input + EDIT_TIMEOUT_MS
    b = if b < 0: e else: min(b, e)
  if self.view_param >= 0 and self.view_until > self.clock:   # (the pedal's screen lets it go)
    b = if b < 0: self.view_until else: min(b, self.view_until)
  let l = self.lab_due                                         # (a MiniLab's text)
  if l >= 0: b = if b < 0: l else: min(b, l)
  if a < 0: b elif b < 0: a else: min(a, b)

proc pad_color(self: var Player, k: int): PadColor =
  ## Pad k's light as the color the pedal sends it: Akai's (a `PadColor`),
  ## or a MiniLab's 7-bit RGB (CONTROLLERS.md: solid, it has no blink).
  var look: int
  var blink = 0
  let w = self.pad_same[k]
  if w >= 0 and same_kind(w) == CK_PAD:    # mirroring a pad: its light
    let l = self.rt.led(same_index(w), with_label = false)
    (look, blink) = (l.color, l.blink)
  elif w >= 0:                    # ...a footswitch: what its LED shows (`follow_light`)
    let i = same_index(w) - 1
    look = if same_kind(w) == CK_SWITCH and i >= 0 and i < self.sw_look.len: self.sw_look[i] else: 0
  else:
    let l = self.rt.led(self.pad_ctl[k], with_label = false)
    (look, blink) = (l.color, l.blink)
  if self.pad_dialect(k) == DL_MINILAB3: minilab_rgb(look)
  else: pad_light(look, blink != 0)

proc pad_msg(self: Player, k: int, c: PadColor): MidiMsg =
  ## Pad k's color message: a Note On on its note, the velocity the color,
  ## the channel how it shows (PADS.md; velocity 0: dark).
  let (ch, vel) = pad_message_of(c)
  note_on(ch, uint8(key_note(self.rt.prog.ctl_index(self.pad_ctl[k]))), uint8(vel))

proc sent_pad(self: var Player, m: MidiMsg) =
  ## A color message going out: an echo of it is known for a while (`is_echo`).
  if self.pad_echo.len >= 64: self.pad_echo.delete(0)
  self.pad_echo.add (m, self.clock)

proc send_pad(self: var Player, k: int, c: PadColor) =
  if self.pad_dialect(k) == DL_MINILAB3:
    self.sysex_out.add minilab_color(self.rt.prog.ctl_place(self.pad_ctl[k]), c)
  else:
    let m = self.pad_msg(k, c)
    self.pad_out.add m
    self.sent_pad(m)
  self.pad_sent[k] = c

proc pad_refresh_ms(self: Player, k: int): int64 =
  ## How often pad k's light goes again (its gear's `refresh`; 0: never).
  int64(key_refresh(self.rt.prog.ctl_index(self.pad_ctl[k]))) * 1000

proc send_pads*(self: var Player) =
  ## Every pad's light, to go out with the rig's state (`take_routed`); then
  ## again as its gear's `refresh` says (`pads_due`).
  for k in 0 ..< self.pad_ctl.len:
    self.send_pad(k, self.pad_color(k))
    let every = self.pad_refresh_ms(k)
    self.pad_next[k] = if every > 0: self.clock + every else: -1

proc light_again(self: var Player, k: int, into: var seq[MidiMsg]) =
  ## Pad k's light, now: Akai's color message into `into` (unlogged), a
  ## MiniLab's SysEx with the rest of its messages (`take_sysex`).
  let c = self.pad_color(k)
  if self.pad_dialect(k) == DL_MINILAB3:
    self.sysex_out.add minilab_color(self.rt.prog.ctl_place(self.pad_ctl[k]), c)
  else:
    let m = self.pad_msg(k, c)
    into.add m
    self.sent_pad(m)
  self.pad_sent[k] = c

proc controllers_afresh(self: var Player, only: set[Dialect]) =
  ## A controller newly there (the rig's state, or it answering after a gap):
  ## the dials start afresh: an absolute dial's next message is where it is, a
  ## fader is picked up again. Its knobs as they are now aren't changes to show.
  let p = self.rt.prog
  for d in 0 ..< self.dial_last.len:
    if self.ctl_dialect[p.dial_controller(d)] notin only: continue
    self.dial_last[d] = -1
    self.dial_acc[d] = 0
    self.dial_set[d] = -1
    self.dial_shown[d] = (if p.dial_param(d) >= 0: self.rt.knob_value(p.dial_param(d)) else: 0)

proc pad_lights*(self: var Player, only: set[Dialect] = {low(Dialect) .. high(Dialect)}): seq[MidiMsg] =
  ## Every pad's light (of these dialects' controllers) as its color message,
  ## now, for the caller to send again (the controller come back, CONTROLLERS.md); a
  ## MiniLab's go with `take_sysex` (its init: `minilab_init`). What's changed
  ## since it was last sent still goes out with the rest (`take_routed`).
  self.refresh()
  self.controllers_afresh(only)
  for k in 0 ..< self.pad_ctl.len:
    if self.pad_dialect(k) in only: self.light_again(k, result)

proc set_answering*(self: var Player, dialects: set[Dialect]) = self.answering = dialects
  ## The dialects whose controllers answer lately: their pads' refresh waits.

proc pads_due*(self: var Player, now: int64): seq[MidiMsg] =
  ## The pads' lights due again (CONTROLLERS.md: the controller may have come since,
  ## the pedal can't tell), as color messages for the caller to send; what's
  ## changed meanwhile still goes out with the rest (`take_routed`).
  var any = false
  for k in 0 ..< self.pad_ctl.len:
    if self.pad_next[k] >= 0 and now >= self.pad_next[k]: any = true
  if not any: return
  self.clock = max(self.clock, now)        # (what goes is known as sent now: `is_echo`)
  self.refresh()
  for k in 0 ..< self.pad_ctl.len:
    if self.pad_next[k] < 0 or now < self.pad_next[k]: continue
    self.pad_next[k] = now + self.pad_refresh_ms(k)
    if self.pad_dialect(k) in self.answering: continue     # (it answers: the replies say when)
    self.light_again(k, result)

proc refresh(self: var Player) =
  if not self.rt.dirty: return
  self.rt.dirty = false
  for i, c in self.switch_ctl:
    if c >= 0:
      let l = self.rt.led(c)
      self.colors[i] = l.color
      self.blinks[i] = l.blink
      self.labels[i] = if self.switch_own[i] >= 0: self.rt.led(self.switch_own[i]).label else: l.label
  for k in 0 ..< self.pad_ctl.len:          # a pad's light that changed goes to it
    if self.pad_sent[k] < 0: continue        # (not yet sent: the rig's state sends it)
    let c = self.pad_color(k)
    if c != self.pad_sent[k]: self.send_pad(k, c)
  self.knob_changes()                       # (a knob a MiniLab turns changed elsewhere: its text)

proc switch_look*(self: var Player, i: int, now: int64, beat = Beat.init): int =
  ## Switch i's light now (blink applied; dark if no control), as a look (RGB and
  ## brightness, `pack_look`). A pad's color (PADS.md) is drawn on `beat`; a light
  ## with the tempo flashes on it (lit for the first part of each beat, at the
  ## rig's off brightness between: a light that's off stays as it is).
  if i < 0 or i >= self.switch_ctl.len or (self.switch_ctl[i] < 0 and self.sw_same[i] < 0): return
  if self.sw_same[i] >= 0:                 # mirroring a footswitch: as its LED shows (`follow_light`)
    return (if self.sw_same[i] < self.sw_look.len: self.sw_look[self.sw_same[i]] else: 0)
  self.refresh()
  let t = uint32(now and 0xFFFF_FFFF)
  if self.blinks[i] == 1 and (now div BLINK_MS) mod 2 == 1: return
  result = look_now(self.colors[i], beat, t)
  if self.blinks[i] == BLINK_TEMPO and result > 0 and look_level(result) > self.off_level and
     not beat.on_flash(t):
    result = pack_look(look_rgb(result), self.off_level)

proc switch_led*(self: var Player, i: int, now: int64, beat = Beat.init): Color =
  ## The same as its LED: gamma-corrected and at its brightness (`led_of`),
  ## before the global brightness.
  led_of_look(self.switch_look(i, now, beat))

proc follow_light*(self: var Player, i, look: int) =
  ## Switch i's LED as it shows now (`pack_look`, blink applied; core0's, menus and
  ## knob editing too): the pads and footswitches mirroring it show it (a pad's sent
  ## when it changes).
  if i < 0 or i >= self.sw_look.len or self.sw_look[i] == look: return
  self.sw_look[i] = look
  for k in 0 ..< self.pad_ctl.len:
    if self.pad_same[k] == same_word(CK_SWITCH, i + 1) and self.pad_sent[k] >= 0:
      let c = self.pad_color(k)
      if c != self.pad_sent[k]: self.send_pad(k, c)

proc follows_switches*(self: Player): bool =
  ## Some pad or footswitch mirrors a footswitch (its light: `follow_light`).
  for w in self.pad_same:
    if w >= 0 and same_kind(w) == CK_SWITCH: return true
  for b in self.sw_same:
    if b >= 0: return true

const
  ARROW_RGB* = 0x2F81FF    ## the arrows' LEDs while editing: blue, as on the screen

proc held_rgb*(self: var Player): int =
  ## The held switch's color while it edits, as 0xRRGGBB (its LED and its cell
  ## on the screen): its color lit (`lit_look`), else the one it shows now, at
  ## full brightness; white when it has neither.
  self.refresh()
  if self.edit_sw < 0: return 0
  let c = if self.edit_sw < self.switch_ctl.len: self.switch_ctl[self.edit_sw] else: -1
  let lit = if c >= 0: self.rt.prog.lit_look(c) else: -1
  var own = if lit >= 0: look_rgb(lit)
            elif self.colors[self.edit_sw] >= 0: look_rgb(self.colors[self.edit_sw])
            else: 0
  let top = max((own shr 16) and 0xFF, max((own shr 8) and 0xFF, own and 0xFF))
  if top == 0: own = 0xFFFFFF
  elif top < 255:                     # the same hue, as bright as it goes
    own = ((((own shr 16) and 0xFF) * 255 div top) shl 16) or
          ((((own shr 8) and 0xFF) * 255 div top) shl 8) or ((own and 0xFF) * 255 div top)
  own

proc knob_color*(self: Player, k: int): int =
  ## Knob k's color while editing, 0xRRGGBB: the rig's, else its place's (`knob_rgb`).
  if self.rt.editing >= 0 and k >= 0 and k < self.rt.edit_count:
    let own = self.rt.prog.param_rgb(self.rt.prog.ctl_first_param(self.rt.editing) + k)
    if own >= 0: return own
  knob_rgb(k)

proc edit_rgb*(self: var Player, i: int, now: int64): int =
  ## Switch i's color while editing, as 0xRRGGBB: the arrows blue, each knob's
  ## switch its knob's (`knob_color`; its LED's brightness: `edit_led`), the held
  ## switch blinking its color (`held_rgb`), the rest dark.
  let (r, k) = self.edit_role(i)
  case r
  of KR_HELD: (if (now div EDIT_BLINK_MS) mod 2 == 1: 0 else: self.held_rgb)
  of KR_DOWN, KR_UP: ARROW_RGB
  of KR_KNOB: self.knob_color(k)
  of KR_NONE: 0

proc edit_look*(self: var Player, i: int, now: int64): int =
  ## The same as a look (`pack_look`): a knob's switch at `knob_level`.
  let (r, k) = self.edit_role(i)
  if r == KR_KNOB: pack_look(self.knob_color(k), knob_level(k, self.rt.edit_knob))
  else: self.edit_rgb(i, now)

proc edit_led*(self: var Player, i: int, now: int64): Color =
  ## The same as an LED color (gamma-corrected), before the global brightness
  ## (`led_of`), as every light's.
  led_of_look(self.edit_look(i, now))

proc switch_rgb*(self: var Player, i: int): int =
  ## Switch i's color as the program has it (RGB and brightness, `pack_look`),
  ## without blink (for the screen).
  if i < 0 or i >= self.switch_ctl.len: return 0
  if self.sw_same[i] >= 0 and self.sw_same[i] < self.sw_look.len: return self.sw_look[self.sw_same[i]]
  self.refresh()
  self.colors[i]

proc copy_label*(self: var Player, i: int, dst: var open_array[char]) =
  ## Switch i's label into dst, NUL-padded and cut to fit; no allocation.
  for k in 0 ..< dst.len: dst[k] = '\0'
  if i < 0 or i >= self.switch_ctl.len: return
  self.refresh()
  for k in 0 ..< min(dst.len, self.labels[i].len): dst[k] = self.labels[i][k]

proc switch_label*(self: var Player, i: int): string =
  if i < 0 or i >= self.switch_ctl.len: return ""
  self.refresh()
  self.labels[i]
