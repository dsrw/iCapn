## Runs a compiled rules program (`rules/program`): the pedal's side of the
## DSL. Same semantics as the reference engine (`dsl/engine/icapn_engine.nim`,
## `dsl/schema.md` §5); `tests/test_rules.nim` holds the two to the same evals.
##
## The program is read in place (flash on the device). RAM holds only the live
## state: values, which controls are down or held, param values, timers and
## snapshot slots, plus a fixed evaluation stack. Events come in recognised
## (press, release, hold, double-tap; `rules/gestures` does the timing on the
## device). MIDI goes out through `sent`; `led` gives a switch's colour, label
## and blink, recomputed from state.
##
## Values are 32-bit ints: bools 0/1, enums their value index, colours
## 0xRRGGBB, strings a string-table index (>= 0) or, while a label is being
## built, a negative index into a scratch list.

import ./program

export program

type
  OutMsg* = object
    ## A MIDI message the program sent. For a PC with a bank, `msb`/`lsb` are
    ## the bank (sent first as CC0/CC32 by the caller); -1 otherwise.
    kind*: MsgKind
    channel*: int    ## 1..16
    number*: int     ## cc / program / note
    value*: int      ## cc value / velocity (unused for PC)
    msb*, lsb*: int

  Timer = object
    due: int64       ## ms
    order: int       ## start order, for ties
    code: int        ## -1: not running

  SwitchSet* = object
    ## A request to put standard switch `index` (0-based) in a state; the
    ## caller hands it to the config engine (the bridge, UNIFIED-CONFIG.md).
    index*: int
    by_value*: bool  ## true: `value`; false: `on`
    on*: bool
    value*: int

  Led* = object
    color*: int      ## 0xRRGGBB
    label*: string
    blink*: bool

  Runtime* = object
    prog*: Program
    now_ms*: int64
    values: seq[int32]
    down, held: uint32          ## bit per control
    params: seq[int16]          ## current value per param
    editing*: int               ## control in param edit, or -1
    edit_param*: int
    timers: seq[Timer]
    timer_order: int
    snap_values: seq[int32]     ## all snapshots' slots, flattened
    snap_stored: seq[uint8]     ## bit per slot, per snapshot
    position, value, rotate, switch_no: int  ## the current event's inputs
    enabled*: uint32            ## bit per control: off = ignored (made standard on the pedal)
    bridge_on: uint32           ## standard switches' state, as last reported
    bridge_value: array[MaxBridged, int32]
    switch_sets*: seq[SwitchSet]  ## bridge requests for the caller
    stack: array[MaxStack, int32]
    sp: int
    scratch: seq[string]        ## label text built by CONCAT / STR_*
    sent*: seq[OutMsg]
    dirty*: bool                ## something an LED reads may have changed
    faults*: int                ## handlers stopped by a stack fault
    default_channel*: int       ## what channel 0 sends on: the pedal's setting

proc init*(_: type Runtime, prog: Program): Runtime =
  ## A fresh runtime with every state at its default. `prog` must have passed
  ## `verify`.
  result.prog = prog
  result.default_channel = prog.hdr(H_CHANNEL).clamp(1, 16)
  let ns = prog.count(H_STATES)
  result.values = new_seq[int32](ns)
  for s in 0 ..< ns: result.values[s] = int32(prog.state_default(s))
  result.params = new_seq[int16](prog.count(H_PARAMS))
  for i in 0 ..< result.params.len: result.params[i] = int16(prog.param_default(i))
  result.timers = new_seq[Timer](prog.count(H_TIMERS))
  for t in result.timers.mitems: t.code = -1
  result.snap_values = new_seq[int32](prog.hdr(H_SNAP_VALUES))
  result.snap_stored = new_seq[uint8](prog.count(H_SNAPSHOTS))
  result.editing = -1
  result.enabled = not 0'u32
  result.dirty = true

proc value*(self: Runtime, s: int): int = int(self.values[s])

# --- the stack -----------------------------------------------------------------

proc push(self: var Runtime, v: int) {.inline.} =
  if self.sp < MaxStack:
    self.stack[self.sp] = int32(v)
  inc self.sp          # an overflow is caught by the caller (sp > MaxStack)

proc pop(self: var Runtime): int {.inline.} =
  dec self.sp
  if self.sp < 0 or self.sp >= MaxStack: return 0
  int(self.stack[self.sp])

# --- outputs -------------------------------------------------------------------

proc emit(self: var Runtime, kind: MsgKind, channel, number, value: int,
          msb = -1, lsb = -1) =
  let channel = if channel == 0: self.default_channel else: channel
  self.sent.add OutMsg(kind: kind, channel: channel, number: number and 0x7F,
                      value: value.clamp(0, 127), msb: msb, lsb: lsb)

proc set_value(self: var Runtime, s, v: int) =
  ## Assign state s, kept in range: bools 0/1, ints clamped, enums only to
  ## one of their values (anything else is ignored).
  let p = self.prog
  var x = v
  case p.state_type(s)
  of ST_BOOL: x = (if v != 0: 1 else: 0)
  of ST_INT: x = v.clamp(p.state_min(s), p.state_max(s))
  of ST_ENUM:
    if v < 0 or v > p.state_max(s): return
  if self.values[s] != int32(x):
    self.values[s] = int32(x)
    self.dirty = true

proc send_effect(self: var Runtime, b: int, on: bool) =
  let p = self.prog
  let v = if on: p.bind_on(b) else: p.bind_off(b)
  case p.bind_kind(b)
  of MK_CC: self.emit(MK_CC, p.bind_channel(b), p.bind_number(b), v)
  of MK_PC: self.emit(MK_PC, p.bind_channel(b), p.bind_number(b), 0, p.bind_msb(b), p.bind_lsb(b))
  of MK_NOTE: self.emit(MK_NOTE, p.bind_channel(b), p.bind_number(b), v)
  of MK_NONE: discard
  let s = p.bind_state(b)
  if s >= 0: self.set_value(s, ord(on))

proc apply_scene(self: var Runtime, sc: int, touch_amp: bool)

proc select_group(self: var Runtime, g, v: int) =
  let p = self.prog
  let s = p.group_state(g)
  if v < 0 or v > p.state_max(s): return
  self.set_value(s, v)
  let m = p.group_members(g)
  if m != -1:
    for k in 0 .. p.state_max(s):
      let b = p.w(m + k)
      if b >= 0: self.send_effect(b, k == v)
  let l = p.group_scenes(g)
  if l != -1: self.apply_scene(p.w(l + v), true)

proc apply_scene(self: var Runtime, sc: int, touch_amp: bool) =
  ## Turn the scene's effects on and the rest it manages off; make it its
  ## group's choice; with touch_amp, select its picks.
  let p = self.prog
  if sc < 0 or sc >= p.count(H_SCENES): return
  let e = p.scene_effects(sc)
  for k in 0 ..< p.scene_effect_count(sc):
    self.send_effect(p.w(e + 2 * k), p.w(e + 2 * k + 1) != 0)
  let g = p.scene_group(sc)
  if g >= 0: self.set_value(p.group_state(g), p.scene_value(sc))
  if touch_amp:
    let pk = p.scene_picks(sc)
    for k in 0 ..< p.scene_pick_count(sc):
      self.select_group(p.w(pk + 2 * k), p.w(pk + 2 * k + 1))

proc clear_scene(self: var Runtime, sc: int) =
  let p = self.prog
  if sc < 0 or sc >= p.count(H_SCENES): return
  let e = p.scene_effects(sc)
  for k in 0 ..< p.scene_effect_count(sc):
    if p.w(e + 2 * k + 1) != 0: self.send_effect(p.w(e + 2 * k), false)

proc snap_base(self: Runtime, sn: int): int =
  for k in 0 ..< sn:
    result += self.prog.snap_count(k) * self.prog.snap_slots(k)

proc store(self: var Runtime, sn, slot: int) =
  let p = self.prog
  if slot < 0 or slot >= p.snap_slots(sn): return
  let n = p.snap_count(sn)
  let base = self.snap_base(sn) + slot * n
  for k in 0 ..< n:
    self.snap_values[base + k] = self.values[p.w(p.snap_states(sn) + k)]
  self.snap_stored[sn] = self.snap_stored[sn] or uint8(1 shl slot)

proc recall(self: var Runtime, sn, slot: int) =
  let p = self.prog
  if slot < 0 or slot >= p.snap_slots(sn): return
  if (self.snap_stored[sn] and uint8(1 shl slot)) == 0: return
  let n = p.snap_count(sn)
  let base = self.snap_base(sn) + slot * n
  for k in 0 ..< n:
    let s = p.w(p.snap_states(sn) + k)
    let v = int(self.snap_values[base + k])
    let b = p.state_mirror(s)
    if b >= 0: self.send_effect(b, v != 0)
    else: self.set_value(s, v)

# --- labels --------------------------------------------------------------------

proc text_of(self: Runtime, v: int): string =
  if v >= 0: self.prog.str(v)
  elif -v - 1 < self.scratch.len: self.scratch[-v - 1]
  else: ""

proc push_text(self: var Runtime, s: string) =
  self.scratch.add s
  self.push(-self.scratch.len)

# --- the interpreter -----------------------------------------------------------

proc run(self: var Runtime, entry: int): int =
  ## Run code from `entry` to its RET; returns the value left on the stack
  ## (expressions) or 0. Jumps only go forward, so this ends within the code
  ## length; a stack fault stops the handler.
  if entry < 0: return 0
  let p = self.prog
  let code_len = p.hdr(H_CODE_LEN)
  let base_sp = self.sp
  var pc = entry
  while pc >= 0 and pc < code_len:
    let op = Op(p.code(pc))
    let a = p.code(pc + 1)
    var next = pc + 1 + (if op == OP_MAP: 1 + a else: OpOperands[op])
    case op
    of OP_RET:
      break
    of OP_PUSH: self.push(a)
    of OP_PUSH_WIDE: self.push((a shl 16) or (p.code(pc + 2) and 0xFFFF))
    of OP_GET: self.push(int(self.values[a]))
    of OP_CTL_DOWN: self.push(int((self.down shr a) and 1))
    of OP_CTL_HELD: self.push(int((self.held shr a) and 1))
    of OP_TIMER: self.push(ord(self.timers[a].code >= 0))
    of OP_INPUT:
      self.push(case RuleInput(a)
                of IK_POSITION: self.position
                of IK_VALUE: self.value
                of IK_ROTATE: self.rotate
                of IK_SWITCH: self.switch_no)
    of OP_EQ, OP_NE, OP_LT, OP_LE, OP_GT, OP_GE, OP_ADD, OP_SUB:
      let y = self.pop()
      let x = self.pop()
      self.push(case op
                of OP_EQ: ord(x == y)
                of OP_NE: ord(x != y)
                of OP_LT: ord(x < y)
                of OP_LE: ord(x <= y)
                of OP_GT: ord(x > y)
                of OP_GE: ord(x >= y)
                of OP_ADD: x + y
                else: x - y)
    of OP_AND, OP_OR:
      var all_true = true
      var any_true = false
      for _ in 0 ..< a:
        if self.pop() != 0: any_true = true
        else: all_true = false
      self.push(ord(if op == OP_AND: all_true else: any_true))
    of OP_NOT: self.push(ord(self.pop() == 0))
    of OP_JZ:
      if self.pop() == 0: next = a
    of OP_JMP: next = a
    of OP_DUP:
      let v = self.pop()
      self.push(v); self.push(v)
    of OP_POP: discard self.pop()
    of OP_MAP:
      let i = self.pop()
      self.push(if i >= 0 and i < a: p.code(pc + 2 + i) else: -1)
    of OP_STR_INT: self.push_text($self.pop())
    of OP_STR_ENUM:
      let v = self.pop()
      self.push(p.state_names(a) + v)   # names are consecutive strings
    of OP_STR_BOOL: self.push_text(if self.pop() != 0: "true" else: "false")
    of OP_CONCAT:
      var parts = new_seq[int](a)
      for k in countdown(a - 1, 0): parts[k] = self.pop()
      var s = ""
      for v in parts: s.add self.text_of(v)
      self.push_text(s)
    of OP_SET: self.set_value(a, self.pop())
    of OP_TOGGLE: self.set_value(a, ord(self.values[a] == 0))
    of OP_CYCLE:
      self.set_value(a, (int(self.values[a]) + 1) mod (p.state_max(a) + 1))
    of OP_SELECT: self.select_group(a, self.pop())
    of OP_SEND_CC: self.emit(MK_CC, a, p.code(pc + 2), self.pop())
    of OP_SEND_PC:
      self.emit(MK_PC, a, p.code(pc + 2), 0, p.code(pc + 3), p.code(pc + 4))
    of OP_SEND_NOTE: self.emit(MK_NOTE, a, p.code(pc + 2), self.pop())
    of OP_EFFECT: self.send_effect(a, self.pop() != 0)
    of OP_APPLY_SCENE: self.apply_scene(self.pop(), a != 0)
    of OP_CLEAR_SCENE: self.clear_scene(self.pop())
    of OP_AFTER:
      let ms = (p.code(pc + 2) shl 16) or (p.code(pc + 3) and 0xFFFF)
      inc self.timer_order
      self.timers[a] = Timer(due: self.now_ms + ms, order: self.timer_order,
                             code: p.code(pc + 4))
      self.dirty = true
    of OP_CANCEL:
      if self.timers[a].code >= 0: self.dirty = true
      self.timers[a].code = -1
    of OP_STORE: self.store(a, self.pop())
    of OP_RECALL: self.recall(a, self.pop())
    of OP_SW_ON: self.push(int((self.bridge_on shr a) and 1))
    of OP_SW_VALUE: self.push(int(self.bridge_value[a]))
    of OP_SET_SW_ON:
      self.switch_sets.add SwitchSet(index: a, on: self.pop() != 0)
    of OP_SET_SW_VALUE:
      self.switch_sets.add SwitchSet(index: a, by_value: true, value: self.pop())
    if self.sp < 0 or self.sp > MaxStack:
      inc self.faults
      self.sp = base_sp
      return 0
    if next <= pc: break    # (verify rules this out)
    pc = next
  result = if self.sp > base_sp: self.pop() else: 0
  self.sp = base_sp

proc handler(self: var Runtime, code: int) =
  self.scratch.set_len(0)
  discard self.run(code)
  self.scratch.set_len(0)

# --- events --------------------------------------------------------------------

proc control_at*(self: Runtime, kind: ControlKind, index: int): int =
  ## The control of `kind` with physical index `index` (1-based; the encoder
  ## matches any), or -1.
  for c in 0 ..< self.prog.count(H_CONTROLS):
    if self.prog.ctl_kind(c) == kind and (kind == CK_ENCODER or self.prog.ctl_index(c) == index):
      return c
  -1

proc set_bit(x: var uint32, c: int, on: bool) =
  if on: x = x or (1'u32 shl c) else: x = x and not (1'u32 shl c)

proc clear_inputs(self: var Runtime) =
  self.position = 0; self.value = 0; self.rotate = 0; self.switch_no = 0

proc enabled_ctl(self: Runtime, c: int): bool =
  c < 0 or ((self.enabled shr c) and 1) != 0

proc switch_event*(self: var Runtime, c, ev: int) =
  ## A recognised gesture (EV_PRESS .. EV_DOUBLETAP) on switch control c.
  if c < 0: return
  let p = self.prog
  self.clear_inputs()
  case ev
  of EV_PRESS:
    self.down.set_bit(c, true); self.dirty = true
    if self.editing == c:            # pressing the switch being edited leaves edit
      self.editing = -1; self.edit_param = 0
      return
    self.handler(p.ctl_handler(c, EV_PRESS))
  of EV_RELEASE:
    self.down.set_bit(c, false); self.dirty = true
    self.handler(p.ctl_handler(c, EV_RELEASE))   # `held` still readable here
    self.held.set_bit(c, false)
  of EV_HOLD:
    if p.ctl_params(c) > 0 and p.hdr(H_PARAM_EDIT) != 0:
      self.editing = c; self.edit_param = 0; self.dirty = true
    else:
      self.held.set_bit(c, true); self.dirty = true
      self.handler(p.ctl_handler(c, EV_HOLD))
  of EV_DOUBLETAP:
    self.handler(p.ctl_handler(c, EV_DOUBLETAP))
  else: discard

proc encoder_event*(self: var Runtime, c, ev: int, delta = 0) =
  ## EV_ROTATE (with delta) / EV_CLICK / EV_ENC_HOLD. While a switch is in
  ## param edit the encoder edits its params instead.
  let p = self.prog
  self.clear_inputs()
  if self.editing >= 0:
    let n = p.ctl_params(self.editing)
    if n == 0: return
    let i = p.ctl_first_param(self.editing) + self.edit_param mod n
    case ev
    of EV_ROTATE:
      let v = (int(self.params[i]) + delta * p.param_step(i)).clamp(
        p.param_min(i), p.param_max(i))
      self.params[i] = int16(v)
      self.emit(MK_CC, p.param_channel(i), p.param_cc(i), v)
      self.dirty = true
    of EV_CLICK:
      self.edit_param = (self.edit_param + 1) mod n
      self.dirty = true
    else: discard
    return
  if c < 0: return
  self.rotate = delta
  self.handler(p.ctl_handler(c, ev))

proc expression_event*(self: var Runtime, c, ev: int, position = 0) =
  ## EV_CHANGE (with position 0..127) / EV_EXP_PRESS / EV_EXP_RELEASE.
  if c < 0: return
  self.clear_inputs()
  self.position = position
  self.handler(self.prog.ctl_handler(c, ev))

proc inbound*(self: var Runtime, event: InboundEvent, channel, number, value: int) =
  ## Incoming MIDI: runs every handler for this event, channel and number, in
  ## program order (global ones first).
  let p = self.prog
  if event == IE_SWITCH: return    # (bridge_update's)
  for i in 0 ..< p.count(H_INBOUND):
    if p.in_event(i) != event or not self.enabled_ctl(p.in_control(i)): continue
    if p.in_channel(i) != 0 and p.in_channel(i) != channel: continue
    if p.in_number(i) != number: continue
    self.clear_inputs()
    self.value = value
    self.handler(p.in_code(i))

proc bridge_seed*(self: var Runtime, i: int, on: bool, value: int) =
  ## Standard switch i's (0-based) starting state: no handlers run.
  if i < 0 or i >= MaxBridged: return
  if on: self.bridge_on = self.bridge_on or (1'u32 shl i)
  else: self.bridge_on = self.bridge_on and not (1'u32 shl i)
  self.bridge_value[i] = int32(value)
  self.dirty = true

proc bridge_update*(self: var Runtime, i: int, on: bool, value: int) =
  ## Standard switch i (0-based) is now in this state, however it got there.
  ## If that's a change, the program's `switch` handlers for it run.
  if i < 0 or i >= MaxBridged: return
  if ((self.bridge_on shr i) and 1) == uint32(ord(on)) and
      self.bridge_value[i] == int32(value):
    return
  self.bridge_seed(i, on, value)
  if ((self.prog.bridge_mask shr i) and 1) == 0: return
  let p = self.prog
  for k in 0 ..< p.count(H_INBOUND):
    if p.in_event(k) != IE_SWITCH or not self.enabled_ctl(p.in_control(k)): continue
    if p.in_number(k) != 0 and p.in_number(k) != i + 1: continue
    self.clear_inputs()
    self.switch_no = i + 1
    self.value = value
    self.handler(p.in_code(k))

proc advance_to*(self: var Runtime, now_ms: int64) =
  ## Move the clock to now_ms, firing due timers in deadline order (ties: the
  ## one started first). Timers started by a timer fire too if they fall due
  ## by now_ms.
  while true:
    var best = -1
    for t in 0 ..< self.timers.len:
      let x = self.timers[t]
      if x.code >= 0 and x.due <= now_ms:
        if best < 0 or x.due < self.timers[best].due or
            (x.due == self.timers[best].due and x.order < self.timers[best].order):
          best = t
    if best < 0: break
    let code = self.timers[best].code
    self.now_ms = max(self.now_ms, self.timers[best].due)
    self.timers[best].code = -1
    self.dirty = true
    self.clear_inputs()
    self.handler(code)
  self.now_ms = max(self.now_ms, now_ms)

proc next_due*(self: Runtime): int64 =
  ## The earliest running timer's deadline, or -1.
  result = -1
  for t in self.timers:
    if t.code >= 0 and (result < 0 or t.due < result): result = t.due

# --- reactive outputs ------------------------------------------------------------

proc eval_expr(self: var Runtime, code: int): int =
  self.scratch.set_len(0)
  result = self.run(code)

proc led*(self: var Runtime, c: int, with_label = true): Led =
  ## Control c's colour, label and blink, from the current state.
  let p = self.prog
  if c < 0: return
  if p.ctl_color(c) >= 0: result.color = self.eval_expr(p.ctl_color(c))
  if with_label and p.ctl_label(c) >= 0:
    let v = self.eval_expr(p.ctl_label(c))
    result.label = self.text_of(v)
  self.scratch.set_len(0)
  result.blink =
    if self.editing == c: true
    elif p.ctl_blink(c) >= 0: self.eval_expr(p.ctl_blink(c)) != 0
    else: false
  self.scratch.set_len(0)

proc edit_status*(self: Runtime): tuple[label: string, value: int] =
  ## The param being edited (for the screen), or ("", 0).
  if self.editing < 0: return ("", 0)
  let p = self.prog
  let n = p.ctl_params(self.editing)
  let i = p.ctl_first_param(self.editing) + self.edit_param mod n
  (p.str(p.param_label(i)), int(self.params[i]))
