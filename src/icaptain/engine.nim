## The runtime MIDI engine (SPEC §4, §5, §7) — the heart of M2 and M4.
##
## Holds the live `Config` plus runtime state that is NOT persisted (switch
## on/off, current LED color index, encoder value, expression de-chunk latches).
## Pure logic: it produces outgoing `MidiMsg`s into `pending` and updates LED
## indices; the HAL/USB layer flushes `pending` and pushes the pixels. This
## keeps the whole engine host-testable with no hardware.


import ./[core, pad, tuner]
import ./models/[config, controls, palette, midi, board]

export pad, tuner

const
  LED_LIT* = -1      ## a switch showing its color lit
  LED_UNLIT* = -2    ## ...or unlit

type
  SwitchRuntime* = object
    is_on*: bool
    led*: int        ## what it shows: LED_LIT, LED_UNLIT or 0 (dark); `shade_of` the color
    rgb*: int        ## a rules program's color, 0xRRGGBB (-1: none, use `led`)
    label*: string   ## ...and its label for the switch
    pad*: PadColor  ## a pad switch's color, as the host last sent it (0: dark, PADS.md)

  ExpRuntime* = object
    latched_on*: bool  ## de-chunk hysteresis latch
    toggle_on*: bool
    last_sent*: int
    last_pos*: int     ## continuous: the position last sent from (the deadband's)

  OutMsg* = object
    msg*: MidiMsg
    ports*: set[MidiPort]

  Parked* = object
    ## A paged switch's state on a page that isn't showing.
    is_on*: bool
    led*: int

  Engine* = object
    config*: Config
    board*: Board
    sw*: seq[SwitchRuntime]
    exp*: seq[ExpRuntime]
    enc_value*: int
    push_on*: bool
    pending*: seq[OutMsg]   ## drained by the HAL each loop
    log*: EventLog
    ticks_ms*: uint32       ## set by the caller from the HAL clock
    battery_pct*: int       ## last battery reading, set by the app from the HAL
    battery_present*: bool   ## a pack is installed (vs USB-only), set by the app
    on_usb*: bool            ## connected to USB power (charging possible), from HAL
    brightness_override*: int  ## a rig's step set the brightness to this, for now
                               ## (-1: none): never saved, gone when the pedal's own
                               ## brightness changes or the rig is replaced
    pad_clock*: PadClock     ## the beat pads pulse and blink to (core1's copy: only its `beat`)
    page*: int               ## the page the pedal is on (0 with no pages)
    page_moves*: uint32      ## counts page changes (core0 tells the program of them)
    parked*: seq[seq[Parked]] ## per page, each paged switch's state there (the shown page's
                              ## is in `sw`)
    down_page: seq[int]      ## per switch: the page its press went to (its release goes there too)
    tuner*: Tuner            ## the tuner (TUNER.md): up or not, and what it shows

const ALL_OUT = {PORT_USB, PORT_AIR} ## SPEC §5: USB + air merged both ways
const EXP_DEADBAND = 2 ## continuous expression: ignore sub-this jitter (0..127)

proc init*(_: typedesc[Engine], config: Config, board: Board,
           log_capacity = EVENT_LOG_CAP): Engine =
  result.config = config
  result.board = board
  result.log.init(log_capacity)
  result.battery_pct = 100
  result.brightness_override = -1
  result.pad_clock = PadClock.init
  result.tuner = Tuner.init
  # Start "absent" (gray) until the first presence probe decides — a cold boot
  # with no pack should not flash the charging bolt for the first ~8 s.
  result.battery_present = false
  result.sw = new_seq[SwitchRuntime](config.switches.len)
  result.exp = new_seq[ExpRuntime](config.expression.len)
  result.enc_value = config.encoder.init
  # Seed LEDs from each switch's off-state (SPEC §9a init).
  for i in 0 ..< config.switches.len:
    result.sw[i].led = (if config.switches[i].advanced or config.switches[i].feedback_mode == FB_DISABLED: 0
                        else: LED_UNLIT)
    result.sw[i].rgb = -1
  result.down_page = new_seq[int](config.switches.len)
  result.parked = new_seq[seq[Parked]](config.page_count)
  for p in 0 ..< result.parked.len:
    for i in 0 ..< config.switches.len:
      let s = config.on_page(p, i)
      result.parked[p].add Parked(led: (if s.advanced or s.feedback_mode == FB_DISABLED: 0 else: LED_UNLIT))

proc rec*(self: Engine, i: int): lent Switch =
  ## Switch i's record on the page the pedal's on.
  self.config.on_page(self.page, i)

proc same_switch(a, b: Switch): bool =
  ## The same thing to a reload: run by the program, or sending the same.
  a.advanced == b.advanced and (a.advanced or
    (a.send_mode == b.send_mode and a.channel == b.channel and a.cc == b.cc and
     a.cc_enabled == b.cc_enabled and a.on_value == b.on_value and a.off_value == b.off_value and
     a.pad == b.pad and a.paged == b.paged))

proc reconfigure*(self: var Engine, config: Config) =
  ## Swap in a whole new config (an upload) without a restart. A control that
  ## still sends the same thing (mode, channel, CC) keeps its state; the rest
  ## start off again. The log and the battery readings stay.
  let old = self.config
  let old_sw = self.sw
  let old_exp = self.exp
  self.config = config
  self.sw = new_seq[SwitchRuntime](config.switches.len)
  self.exp = new_seq[ExpRuntime](config.expression.len)
  for i in 0 ..< config.switches.len:
    let s = config.switches[i]
    if i < old.switches.len and i < old_sw.len and same_switch(old.switches[i], s):
      self.sw[i] = old_sw[i]
      if not s.advanced:
        # Its colors may have changed: the LED shows the state in the new ones.
        self.sw[i].led =
          if s.feedback_mode == FB_DISABLED: 0
          elif old.switches[i] == s: old_sw[i].led       # (a lit LED stays: MIDI may have lit it)
          elif self.sw[i].is_on: LED_LIT
          else: LED_UNLIT
    else:
      self.sw[i].led = (if s.advanced or s.feedback_mode == FB_DISABLED: 0 else: LED_UNLIT)
      self.sw[i].rgb = -1
  for j in 0 ..< config.expression.len:
    let e = config.expression[j]
    if j < old.expression.len and j < old_exp.len:
      let o = old.expression[j]
      if o.advanced == e.advanced and o.mode == e.mode and o.channel == e.channel and o.cc == e.cc:
        self.exp[j] = old_exp[j]
  # Pages: the same page (by its id) if the new rig has it, else the first;
  # each paged switch's state on each page kept where it still sends the same.
  let old_page = self.page
  var old_parked = self.parked
  if old_page < old_parked.len:            # (the page showing: its states are in `sw`)
    for i in 0 ..< min(old_sw.len, old_parked[old_page].len):
      old_parked[old_page][i] = Parked(is_on: old_sw[i].is_on, led: old_sw[i].led)
  self.page = 0
  if config.paged_rig and old.paged_rig and old_page < old.pages.len:
    for p, pg in config.pages:
      if pg.id == old.pages[old_page].id: self.page = p
  self.down_page = new_seq[int](config.switches.len)
  self.parked = new_seq[seq[Parked]](config.page_count)
  for p in 0 ..< self.parked.len:
    var op = -1                       # the page it was, in the old rig
    if config.paged_rig and old.paged_rig:
      for q, pg in old.pages:
        if pg.id == config.pages[p].id: op = q
    elif not config.paged_rig and not old.paged_rig: op = 0
    for i in 0 ..< config.switches.len:
      let s = config.on_page(p, i)
      var k = Parked(led: (if s.advanced or s.feedback_mode == FB_DISABLED: 0 else: LED_UNLIT))
      if op >= 0 and op < old_parked.len and i < old_parked[op].len and i < old.switches.len and
         same_switch(old.on_page(op, i), s):
        k = old_parked[op][i]
      self.parked[p].add k
  if config.paged_rig:
    for i in 0 ..< config.switches.len:
      if config.switches[i].paged and not config.switches[i].advanced:
        self.sw[i].is_on = self.parked[self.page][i].is_on
        self.sw[i].led = self.parked[self.page][i].led
  let e = config.encoder
  let oe = old.encoder
  self.enc_value =
    if oe.advanced == e.advanced and oe.mode == e.mode and oe.channel == e.channel and oe.cc == e.cc:
      self.enc_value.clamp(e.min, e.max)
    else: e.init
  let p = config.push
  let op = old.push
  if not (op.send_mode == p.send_mode and op.channel == p.channel and op.cc == p.cc):
    self.push_on = false

# --- helpers ---------------------------------------------------------------

proc channel_of(self: Engine, c: MidiChannel): MidiChannel = c.clamp(1, 16)

proc log_out(self: var Engine, m: MidiMsg) =
  ## Log outgoing MIDI if "Log MIDI" includes it; either way it counts as
  ## something the player did (snaps a scrolled-back log to the bottom).
  if self.config.system.log_midi in {LM_OUT, LM_BOTH}:
    self.log.push(EV_MIDI_OUT, m, self.ticks_ms)
  else:
    self.log.mark_local()

proc emit(self: var Engine, m: MidiMsg, ports = ALL_OUT) =
  self.pending.add OutMsg(msg: m, ports: ports)
  self.log_out(m)

proc ports_of*(o: MidiOutput): set[MidiPort] =
  case o
  of OUT_BOTH: ALL_OUT
  of OUT_USB: {PORT_USB}
  of OUT_DIN: {PORT_AIR, PORT_DIN}

proc send*(self: var Engine, m: MidiMsg, output = OUT_BOTH) =
  ## Send (and log) a message: for a rules program (`output`: its gear's).
  self.emit(m, ports_of(output))

proc set_led(self: var Engine, i: int, led: int) =
  self.sw[i].led = led

proc quiet_lit*(self: Engine, s: Switch): bool =
  ## A page or tuner switch lit: Next and Previous always, Go to page on its
  ## page, the tuner's while it's up.
  case s.send_mode
  of SEND_GO_PAGE: s.to_page == self.page
  of SEND_TUNER: self.tuner.open
  else: true

proc shade_of*(self: Engine, i: int): Shade =
  ## The color standard switch `i` shows now, from what it shows (`led`) and
  ## its colors (and the rig's unlit brightness).
  if i < 0 or i >= self.sw.len or i >= self.config.switches.len: return Shade()
  let s = self.rec(i)
  if s.send_mode == SEND_PAD and not s.advanced: return Shade()   # the host's colors (`pad_look`)
  if s.send_mode == SEND_DISABLED and not s.advanced: return Shade()   # unused: dark
  if s.send_mode in QUIET_MODES and not s.advanced:
    # A page switch: lit (Next and Previous always; Go to page on its page), else
    # unlit; a tuner switch lit while the tuner's up.
    return (if self.quiet_lit(s): s.lit_shade else: s.unlit_shade(self.config.system.unlit_level))
  case self.sw[i].led
  of LED_LIT: s.lit_shade
  of LED_UNLIT: s.unlit_shade(self.config.system.unlit_level)
  else: Shade()

# --- outgoing: switches (SPEC §4a) -----------------------------------------

proc send_record(self: var Engine, s: Switch, on: bool) =
  let ch = self.channel_of(s.channel)
  if s.cc_enabled:
    self.emit(cc(ch, s.cc, if on: s.on_value else: s.off_value))
  for m in (if on: s.on_messages else: s.off_messages):  # optional extra message(s)
    self.emit(m)

proc send_switch(self: var Engine, i: int, on: bool) =
  self.send_record(self.rec(i), on)

proc apply_feedback_local(self: var Engine, i: int) =
  ## LED from feedback mode after a local state change (SPEC §4a).
  let s = self.rec(i)
  case s.feedback_mode
  of FB_AUTO:
    self.set_led(i, if self.sw[i].is_on: LED_LIT else: LED_UNLIT)
  of FB_DISABLED:
    self.set_led(i, 0)
  of FB_MIDI:
    # As it was turned, at once; what the gear sends back corrects it (on_midi_in).
    self.set_led(i, if self.sw[i].is_on: LED_LIT else: LED_UNLIT)

proc others_off(self: var Engine, i: int) =
  ## Switch i just turned on: the others in its exclusive group (on any page)
  ## that are on turn off, sending their off messages, their LEDs following.
  let g = self.rec(i).group
  if g <= 0: return
  let paged = self.config.paged_rig
  for p in 0 ..< self.config.page_count:
    for j in 0 ..< min(self.sw.len, self.config.switches.len):
      let top = self.config.switches[j]
      if top.advanced or (p > 0 and not (paged and top.paged)): continue
      let shown = not (paged and top.paged) or p == self.page
      if j == i and shown: continue
      let s = self.config.on_page(p, j)
      if s.group != g or s.send_mode notin {SEND_TOGGLE, SEND_MOMENTARY}: continue
      if shown:
        if not self.sw[j].is_on: continue
        self.sw[j].is_on = false
        self.send_record(s, false)
        self.apply_feedback_local(j)
      elif p < self.parked.len and j < self.parked[p].len and self.parked[p][j].is_on:
        self.parked[p][j].is_on = false
        self.send_record(s, false)
        if s.feedback_mode != FB_DISABLED: self.parked[p][j].led = LED_UNLIT   # (as `apply_feedback_local`)

proc go_page*(self: var Engine, k: int): bool =
  ## The pedal goes to page k: each paged switch shows its state there (its
  ## state here kept for when it's back). Nothing is sent. True if it moved.
  if not self.config.paged_rig or k notin 0 ..< self.config.pages.len or k == self.page: return false
  if self.parked.len != self.config.pages.len: return false
  for i in 0 ..< min(self.sw.len, self.config.switches.len):
    let s = self.config.switches[i]
    if not s.paged or s.advanced: continue
    self.parked[self.page][i] = Parked(is_on: self.sw[i].is_on, led: self.sw[i].led)
    self.sw[i].is_on = self.parked[k][i].is_on
    self.sw[i].led = self.parked[k][i].led
  self.page = k
  inc self.page_moves
  true

proc step_page*(self: var Engine, dir: int, wrap: bool): bool =
  ## The next (dir > 0) or previous page: round from the last to the first
  ## (`wrap`: a switch's Next page) or stopping at the ends (the encoder).
  let n = self.config.page_count
  if n < 2: return false
  var k = self.page + (if dir > 0: 1 else: -1)
  if wrap: k = (k + n) mod n
  else: k = k.clamp(0, n - 1)
  self.go_page(k)

proc switch_edge*(self: var Engine, i: int, pressed: bool) =
  ## A physical switch edge on the main screen. Returns nothing; inspect
  ## `pending`/`sw` for results. A release goes to the page its press did
  ## (a press that changed the page still gets its own release).
  if i < 0 or i >= self.config.switches.len: return
  if pressed: self.down_page[i] = self.page
  elif self.down_page[i] != self.page and self.config.paged_rig and self.config.switches[i].paged and
       not self.config.switches[i].advanced:
    # Let go on another page than it was pressed on: the release is that page's.
    let p = self.down_page[i]
    let s = self.config.on_page(p, i)
    if p >= self.parked.len or i >= self.parked[p].len: return
    let ch = self.channel_of(s.channel)
    case s.send_mode
    of SEND_MOMENTARY:
      # (as let go on its own page: its off, unless its group turned it off meanwhile)
      if not self.parked[p][i].is_on and s.group > 0: return
      self.parked[p][i].is_on = false
      if s.cc_enabled: self.emit(cc(ch, s.cc, s.off_value))
      for m in s.off_messages: self.emit(m)
      if s.feedback_mode != FB_DISABLED: self.parked[p][i].led = LED_UNLIT
    of SEND_PAD:
      if not self.parked[p][i].is_on: return
      self.parked[p][i].is_on = false
      self.emit(note_off(ch, uint8(pad_note(s.pad))))
    else: discard
    return
  let s = self.rec(i)
  if s.advanced: return             # the rules program's, if it's running
  case s.send_mode
  of SEND_NEXT_PAGE, SEND_PREV_PAGE:
    if pressed: discard self.step_page(if s.send_mode == SEND_NEXT_PAGE: 1 else: -1, wrap = true)
  of SEND_GO_PAGE:
    if pressed: discard self.go_page(s.to_page)
  of SEND_TUNER:
    if pressed: self.tuner.set_open(not self.tuner.open)
  of SEND_DISABLED:
    discard
  of SEND_PAD:
    # A pad (PADS.md): its note on while it's down, off when let go. Its light
    # is the host's (`on_midi_in`), never the press's.
    if pressed == self.sw[i].is_on: return
    self.sw[i].is_on = pressed
    let ch = self.channel_of(s.channel)
    let note = uint8(pad_note(s.pad))
    if pressed: self.emit(note_on(ch, note, 127))
    else: self.emit(note_off(ch, note))
  of SEND_TOGGLE:
    if pressed:
      self.sw[i].is_on = not self.sw[i].is_on
      if self.sw[i].is_on: self.others_off(i)
      self.send_switch(i, self.sw[i].is_on)
      self.apply_feedback_local(i)
  of SEND_MOMENTARY:
    if not pressed and not self.sw[i].is_on and s.group > 0: return   # (its group turned it off meanwhile)
    self.sw[i].is_on = pressed
    if pressed: self.others_off(i)
    self.send_switch(i, pressed)
    self.apply_feedback_local(i)

# --- the bridge: a rules program reaching a standard switch -----------------

proc bridge_state*(self: Engine, i: int): tuple[on: bool, value: int] =
  ## Standard switch i's state for a rules program: on, and the value it last
  ## sent (127 / 0 for toggles and momentaries).
  if i < 0 or i >= self.sw.len: return
  let on = self.sw[i].is_on
  (on, if on: 127 else: 0)

proc set_switch*(self: var Engine, i: int, on: bool) =
  ## Put standard switch i in a state as if it had been pressed into it: it
  ## sends its own messages and shows its own colors. Nothing if it's
  ## already there, disabled, a pad or advanced.
  if i < 0 or i >= self.config.switches.len: return
  let s = self.rec(i)
  if s.advanced or s.send_mode notin {SEND_TOGGLE, SEND_MOMENTARY}: return
  if self.sw[i].is_on == on: return
  self.sw[i].is_on = on
  if on: self.others_off(i)
  self.send_switch(i, on)
  self.apply_feedback_local(i)

proc set_switch_value*(self: var Engine, i, value: int) =
  ## The value form: toggles and momentaries are on from 64 up.
  self.set_switch(i, value >= 64)

# --- outgoing: encoder (SPEC §4b) ------------------------------------------

proc rel_byte(delta: int): uint8 =
  ## Two's-complement relative encoding placeholder (SPEC §4b CALL): +1 = 0x01,
  ## -1 = 0x7F. Replaced once the MPK Mini 4 convention is captured (Q8).
  if delta >= 0: uint8(delta and 0x7F)
  else: uint8((128 + delta) and 0x7F)

proc encoder_rotate*(self: var Engine, delta: int) =
  let e = self.config.encoder
  if e.advanced: return
  let ch = self.channel_of(e.channel)
  case e.mode
  of ENC_ABSOLUTE:
    self.enc_value = clamp(self.enc_value + delta, e.min, e.max)
    self.emit(cc(ch, e.cc, uint8(self.enc_value)))
  of ENC_RELATIVE:
    self.emit(cc(ch, e.cc, rel_byte(delta)))

proc encoder_push*(self: var Engine, pressed: bool) =
  ## Encoder push fires on release (click-up) for momentary so a hold-to-setup
  ## never emits MIDI (SPEC §4c, §9c). Caller distinguishes a click from a hold;
  ## this handles the click case.
  let p = self.config.push
  if self.config.encoder.advanced: return   # the click is the program's too
  let ch = self.channel_of(p.channel)
  case p.send_mode
  of PUSH_DISABLED: discard
  of PUSH_TOGGLE:
    if pressed:
      self.push_on = not self.push_on
      self.emit(cc(ch, p.cc, if self.push_on: 127'u8 else: 0'u8))
  of PUSH_MOMENTARY:
    # Click-up: ON then OFF (SPEC §9c).
    self.emit(cc(ch, p.cc, 127'u8))
    self.emit(cc(ch, p.cc, 0'u8))

# --- outgoing: expression + de-chunk (SPEC §4d) ----------------------------

proc calibrated(e: Expression, raw: int): int =
  ## Map a raw 0..127 reading through calibration to 0..127.
  if e.cal_max <= e.cal_min: return clamp(raw, 0, 127)
  let span = e.cal_max - e.cal_min
  clamp(((raw - e.cal_min) * 127) div span, 0, 127)

proc expression_rest*(self: var Engine, jack, raw: int) =
  ## A continuous jack is at `raw` without that being a move: it sends again
  ## only once it moves from here (after knob editing, which had the pedal).
  if jack < 0 or jack >= self.config.expression.len: return
  let e = self.config.expression[jack]
  if e.mode == EXP_CONTINUOUS: self.exp[jack].last_pos = calibrated(e, raw)

proc edit_position*(self: Engine, jack, raw: int): int =
  ## Jack's position as its own job would read it (calibrated), 0..127.
  if jack < 0 or jack >= self.config.expression.len: clamp(raw, 0, 127)
  else: calibrated(self.config.expression[jack], raw)

proc expression_input*(self: var Engine, jack, raw: int) =
  ## `raw` is a 0..127 position (ADC already scaled). Continuous sends on change;
  ## momentary/toggle de-chunk with hysteresis into a single clean 0/127 edge.
  if jack < 0 or jack >= self.config.expression.len: return
  let e = self.config.expression[jack]
  if e.advanced: return
  let ch = self.channel_of(e.channel)
  let on_t = (127 * EXP_ON_PCT) div 100
  let off_t = (127 * EXP_OFF_PCT) div 100
  case e.mode
  of EXP_CONTINUOUS:
    let v = calibrated(e, raw)
    # Deadband: only emit past a minimum change (plus always honor the 0/127 ends)
    # so ADC jitter doesn't flood the bus / log. What goes out is the position
    # over the record's range, sent when it changes.
    if abs(v - self.exp[jack].last_pos) >= EXP_DEADBAND or
       (v in [0, 127] and v != self.exp[jack].last_pos):
      self.exp[jack].last_pos = v
      let o = scaled(v, e.min, e.max)
      if o != self.exp[jack].last_sent:
        self.exp[jack].last_sent = o
        self.emit(cc(ch, e.cc, uint8(o)))
  of EXP_MOMENTARY:
    if not self.exp[jack].latched_on and raw >= on_t:
      self.exp[jack].latched_on = true
      self.exp[jack].last_sent = 127
      self.emit(cc(ch, e.cc, 127'u8))
    elif self.exp[jack].latched_on and raw <= off_t:
      self.exp[jack].latched_on = false
      self.exp[jack].last_sent = 0
      self.emit(cc(ch, e.cc, 0'u8))
  of EXP_TOGGLE:
    if not self.exp[jack].latched_on and raw >= on_t:
      self.exp[jack].latched_on = true
      self.exp[jack].toggle_on = not self.exp[jack].toggle_on
      self.exp[jack].last_sent = (if self.exp[jack].toggle_on: 127 else: 0)
      self.emit(cc(ch, e.cc, if self.exp[jack].toggle_on: 127'u8 else: 0'u8))
    elif self.exp[jack].latched_on and raw <= off_t:
      self.exp[jack].latched_on = false
  of EXP_DISABLED: discard

# --- incoming MIDI feedback ---------------------------------------------------

proc runs_rules*(self: Engine, i: int): bool =
  ## Core1's view: switch i's color and label are the rules program's (its
  ## color a pad's too, below -1: PADS.md), as core0's status says.
  i in 0 ..< self.sw.len and (self.sw[i].rgb >= 0 or
    (self.sw[i].rgb < -1 and i < self.config.switches.len and self.config.switches[i].advanced))

proc is_pad*(self: Engine, i: int): bool =
  ## Switch i is a standard pad switch (PADS.md), on the page shown.
  i >= 0 and i < self.config.switches.len and i < self.sw.len and
    not self.rec(i).advanced and self.rec(i).send_mode == SEND_PAD

proc pad_heard(self: var Engine, m: MidiMsg) =
  ## A color message (PADS.md): a note on, on any channel (the channel is how
  ## it shows), colors every pad switch on that note; velocity 0 or a note
  ## off darkens it.
  for i in 0 ..< self.config.switches.len:
    if not self.is_pad(i) or pad_note(self.rec(i).pad) != int(m.data1): continue
    self.sw[i].pad = if m.kind == MIDI_NOTE_ON: pad_color(m.channel, int(m.data2)) else: 0

proc on_realtime*(self: var Engine, b: uint8, now: uint32) =
  ## A MIDI real-time byte heard: the clock pads pulse and blink to.
  self.pad_clock.realtime(b, now)

proc pad_look*(self: Engine, i: int, now: uint32): int =
  ## Pad switch i's color at `now` (RGB and brightness, `pack_look`; 0 dark).
  if not self.is_pad(i): return 0
  pad_look(self.sw[i].pad, self.pad_clock.beat, now)

proc on_midi_in*(self: var Engine, m: MidiMsg, port = PORT_USB, usb_gear = false) =
  ## Apply incoming MIDI to control feedback: CCs, and a pad's color (notes).
  ## `usb_gear`: USB is a device's host (USB-HOST.md), so USB thru would send
  ## the device its own MIDI back (a loop, with one that echoes): no thru.
  if self.config.system.log_midi in {LM_IN, LM_BOTH}:
    self.log.push(EV_MIDI_IN, m, self.ticks_ms)
  if self.config.system.thru_usb and port == PORT_USB and not usb_gear:
    # Echo only: not logged and not a player action (it mustn't snap the log).
    self.pending.add OutMsg(msg: m, ports: {PORT_USB})
  if self.config.system.thru_din:
    # DIN <-> USB (SPEC §5): DIN is the jack and the Mate over the radio, so
    # what's heard on either goes to USB, and USB's goes to both. In gear mode
    # too: a DIN rig and a USB device, bridged.
    if port == PORT_USB: self.pending.add OutMsg(msg: m, ports: ports_of(OUT_DIN))
    else: self.pending.add OutMsg(msg: m, ports: {PORT_USB})
  if m.kind in {MIDI_NOTE_ON, MIDI_NOTE_OFF}: self.pad_heard(m)
  if m.kind != MIDI_CC: return
  let v = int(m.data2)
  # Switches with midi feedback on this cc+channel (a paged switch's on every
  # page: the gear's state is its, whichever page shows).
  for p in 0 ..< self.config.page_count:
    for i in 0 ..< self.config.switches.len:
      if p > 0 and not (self.config.switches[i].paged and self.config.paged_rig): continue
      let s = self.config.on_page(p, i)
      if s.advanced or s.feedback_mode != FB_MIDI or s.send_mode notin {SEND_TOGGLE, SEND_MOMENTARY}: continue
      if not s.cc_enabled: continue   # no standard CC to echo
      if int(s.cc) != int(m.data1): continue
      if self.channel_of(s.channel) != m.channel: continue
      # Its on and off values set the state and LED; any other value is ignored.
      if v != int(s.off_value) and v != int(s.on_value): continue
      let on = v != int(s.off_value)
      let shown = p == self.page or not (self.config.switches[i].paged and self.config.paged_rig)
      if shown:
        self.sw[i].is_on = on
        self.set_led(i, if on: LED_LIT else: LED_UNLIT)
      elif p < self.parked.len and i < self.parked[p].len:
        self.parked[p][i] = Parked(is_on: on, led: if on: LED_LIT else: LED_UNLIT)
  # Absolute encoder tracking the host.
  let e = self.config.encoder
  if not e.advanced and e.mode == ENC_ABSOLUTE and e.feedback_mode == FB_MIDI and
      int(e.cc) == int(m.data1) and self.channel_of(e.channel) == m.channel:
    if v in [CC_OFF_SENTINEL, CC_ON_SENTINEL] or v in 1 .. 126:
      self.enc_value = clamp(v, e.min, e.max)
  # Toggle push / toggle expression state sync (0/127 only).
  let p = self.config.push
  if not e.advanced and p.send_mode == PUSH_TOGGLE and p.feedback_mode == FB_MIDI and
      int(p.cc) == int(m.data1) and self.channel_of(p.channel) == m.channel:
    if v == CC_ON_SENTINEL: self.push_on = true
    elif v == CC_OFF_SENTINEL: self.push_on = false
  for j in 0 ..< self.config.expression.len:
    let ex = self.config.expression[j]
    if not ex.advanced and ex.mode == EXP_TOGGLE and ex.feedback_mode == FB_MIDI and
        int(ex.cc) == int(m.data1) and self.channel_of(ex.channel) == m.channel:
      if v == CC_ON_SENTINEL: self.exp[j].toggle_on = true
      elif v == CC_OFF_SENTINEL: self.exp[j].toggle_on = false

# --- misc ------------------------------------------------------------------

proc brightness*(self: Engine): int =
  ## The brightness the pedal shows: a rig step's for now, else its own setting.
  if self.brightness_override >= 0: self.brightness_override else: self.config.system.brightness

proc on_power*(self: Engine): bool =
  ## On USB power, or with no battery to be on.
  self.on_usb or not self.battery_present

proc led_color*(self: Engine, i: int): Color =
  ## The actual RGB for switch `i`'s current LED: its shade (`led_of`
  ## gamma-corrects the hue, then dims it by the shade's brightness, floored so
  ## it stays colored), with the global brightness on top (SPEC §7).
  self.config.palette.led_of(self.shade_of(i))
      .scale_brightness(self.brightness)

proc send_ready_ping*(self: var Engine) =
  ## Emit the configured boot message(s) once at startup (SPEC §10). The base
  ## config sends none; Clovis defaults to the CC119 ch16 Loopy resync ping.
  self.log.push(EV_READY, ticks_ms = self.ticks_ms)  # always first
  for m in self.config.system.boot_message:
    self.emit(m)

# --- the state the pedal keeps across a restart (`live_store`) -----------------

type
  SwitchLive* = object
    page*: uint32         ## its page's id, hashed (0: the same on every page)
    index*: int           ## the switch (0-based)
    sig*: uint32          ## what it sends (`switch_sig`): restored only onto the same
    on*: bool
    led*: int
  EngineLive* = object
    ## A standard control's state, as the pedal keeps it: the page, the
    ## switches that aren't as they start (on, or lit by the gear), the
    ## encoder's value, the push's and each toggle pedal's on/off. Each with
    ## what it sends, so it's only put back onto a control sending the same.
    page*: uint32         ## the page's id, hashed (0: no pages)
    enc_sig*: uint32
    enc*: int
    push_sig*: uint32
    push_on*: bool
    exps*: seq[tuple[sig: uint32, on: bool]]
    switches*: seq[SwitchLive]

proc hash_ints(xs: open_array[int]): uint32 =
  result = 2166136261'u32
  for x in xs:
    for k in 0 .. 3:
      result = (result xor ((uint32(cast[uint32](int32(x))) shr (8 * k)) and 0xFF)) * 16777619'u32

proc id_hash*(s: string): uint32 =
  ## A page's id as the kept state has it (FNV-1a; never 0, which is "none").
  result = 2166136261'u32
  for c in s: result = (result xor uint32(ord(c))) * 16777619'u32
  if result == 0: result = 1

proc switch_sig*(s: Switch): uint32 =
  ## What a standard switch sends (`same_switch`'s fields).
  hash_ints([ord(s.advanced), ord(s.send_mode), s.channel, int(s.cc), ord(s.cc_enabled),
             int(s.on_value), int(s.off_value), s.pad.linear, ord(s.paged)])

proc encoder_sig(e: Encoder): uint32 =
  hash_ints([ord(e.advanced), ord(e.mode), e.channel, int(e.cc), e.min, e.max])

proc push_sig(p: Push): uint32 = hash_ints([ord(p.send_mode), p.channel, int(p.cc)])

proc exp_sig(e: Expression): uint32 = hash_ints([ord(e.advanced), ord(e.mode), e.channel, int(e.cc)])

proc start_led(s: Switch): int =
  if s.advanced or s.feedback_mode == FB_DISABLED: 0 else: LED_UNLIT

proc state_on(self: Engine, p, i: int): Parked =
  ## Switch i's state on page p (the page showing: its live one).
  let paged = self.config.paged_rig and self.config.switches[i].paged
  if paged and p != self.page and p < self.parked.len and i < self.parked[p].len: self.parked[p][i]
  else: Parked(is_on: self.sw[i].is_on, led: self.sw[i].led)

proc live*(self: Engine): EngineLive =
  ## The standard controls' state as it is now (what's as it starts is left out).
  let c = self.config
  if c.paged_rig and self.page < c.pages.len: result.page = id_hash(c.pages[self.page].id)
  result.enc_sig = encoder_sig(c.encoder)
  result.enc = self.enc_value
  result.push_sig = push_sig(c.push)
  result.push_on = self.push_on
  for j, e in c.expression:
    if j < self.exp.len: result.exps.add (exp_sig(e), self.exp[j].toggle_on)
  for i in 0 ..< min(self.sw.len, c.switches.len):
    if c.switches[i].advanced: continue
    let paged = c.paged_rig and c.switches[i].paged
    for p in 0 ..< (if paged: c.pages.len else: 1):
      let s = c.on_page(p, i)
      let st = self.state_on(p, i)
      if not st.is_on and st.led == start_led(s): continue
      result.switches.add SwitchLive(page: (if paged: id_hash(c.pages[p].id) else: 0), index: i,
                                     sig: switch_sig(s), on: st.is_on, led: st.led)

proc reset_live*(self: var Engine) =
  ## Every standard control as it starts (a rig loaded with nothing kept of it).
  let c = self.config
  for i in 0 ..< min(self.sw.len, c.switches.len):
    self.sw[i].is_on = false
    self.sw[i].led = start_led(c.switches[i])
    self.sw[i].rgb = -1
  for p in 0 ..< self.parked.len:
    for i in 0 ..< self.parked[p].len: self.parked[p][i] = Parked(led: start_led(c.on_page(p, i)))
  self.enc_value = c.encoder.init
  self.push_on = false
  for x in self.exp.mitems: x = ExpRuntime()
  if self.page != 0 and c.paged_rig:
    self.page = 0
    inc self.page_moves

proc restore_live*(self: var Engine, l: EngineLive) =
  ## Put back what the pedal kept (`live`), onto controls that still send the
  ## same. Nothing is sent: the gear's told after (`resync`).
  let c = self.config
  if c.paged_rig and l.page != 0:
    for k, pg in c.pages:
      if id_hash(pg.id) == l.page and k != self.page:
        self.page = k
        inc self.page_moves
        for i in 0 ..< min(self.sw.len, c.switches.len):       # the page's own switch states show
          if c.switches[i].paged and not c.switches[i].advanced and k < self.parked.len:
            self.sw[i].is_on = self.parked[k][i].is_on
            self.sw[i].led = self.parked[k][i].led
  if l.enc_sig == encoder_sig(c.encoder): self.enc_value = l.enc.clamp(c.encoder.min, c.encoder.max)
  if l.push_sig == push_sig(c.push): self.push_on = l.push_on
  for j in 0 ..< min(l.exps.len, min(self.exp.len, c.expression.len)):
    if l.exps[j].sig == exp_sig(c.expression[j]): self.exp[j].toggle_on = l.exps[j].on
  for x in l.switches:
    let i = x.index
    if i < 0 or i >= min(self.sw.len, c.switches.len) or c.switches[i].advanced: continue
    let paged = c.paged_rig and c.switches[i].paged
    var p = 0
    if paged:
      p = -1
      for k, pg in c.pages:
        if id_hash(pg.id) == x.page: p = k
      if p < 0: continue
    elif x.page != 0: continue
    if switch_sig(c.on_page(p, i)) != x.sig: continue
    if paged and p != self.page:
      if p < self.parked.len and i < self.parked[p].len:
        self.parked[p][i] = Parked(is_on: x.on, led: x.led)
    else:
      self.sw[i].is_on = x.on
      self.sw[i].led = x.led

proc live_hash*(self: Engine, h: var uint32) =
  ## Hash the standard controls' state into `h` (FNV-1a): what tells core0 it
  ## changed (`io_core`, the state's save).
  template add(x: int) =
    let v = cast[uint32](int32(x))
    for k in 0 .. 3: h = (h xor ((v shr (8 * k)) and 0xFF)) * 16777619'u32
  add(self.page); add(self.enc_value); add(ord(self.push_on))
  for s in self.sw:
    add(ord(s.is_on)); add(s.led)
  for pg in self.parked:
    for s in pg:
      add(ord(s.is_on)); add(s.led)
  for e in self.exp: add(ord(e.toggle_on))

proc resync*(self: var Engine) =
  ## Send the standard controls' state as it stands, changing none of it: each
  ## toggle switch's message for on or off (on every page), the encoder's
  ## value (absolute, when it sends MIDI), the push's and each toggle pedal's
  ## on or off. After a boot or a rig loaded, so the gear ends up where the
  ## pedal shows.
  let c = self.config
  for i in 0 ..< min(self.sw.len, c.switches.len):
    if c.switches[i].advanced: continue
    let paged = c.paged_rig and c.switches[i].paged
    for p in 0 ..< (if paged: c.pages.len else: 1):
      let s = c.on_page(p, i)
      if s.send_mode == SEND_TOGGLE: self.send_record(s, self.state_on(p, i).is_on)
  let e = c.encoder
  if not e.advanced and e.mode == ENC_ABSOLUTE and c.system.encoder_use == EU_MIDI:
    self.emit(cc(self.channel_of(e.channel), e.cc, uint8(self.enc_value.clamp(0, 127))))
  if not e.advanced and c.push.send_mode == PUSH_TOGGLE:
    self.emit(cc(self.channel_of(c.push.channel), c.push.cc, if self.push_on: 127'u8 else: 0'u8))
  for j, x in c.expression:
    if not x.advanced and x.mode == EXP_TOGGLE and j < self.exp.len:
      self.emit(cc(self.channel_of(x.channel), x.cc, if self.exp[j].toggle_on: 127'u8 else: 0'u8))

proc send_to*(self: var Engine, m: MidiMsg, ports: set[MidiPort]) =
  ## Send (and log) a message to these ports (the resync's, paced by core0).
  self.emit(m, ports)
