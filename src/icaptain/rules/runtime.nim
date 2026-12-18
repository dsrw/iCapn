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
## 0xRRGGBB with a brightness above (`palette.pack_look`), strings a string-table index (>= 0) or, while a label is being
## built, a negative index into a scratch list.

import ./program
from ../models/midi import scaled
from ../models/palette import pack_look

export program

type
  OutMsg* = object
    ## A MIDI message the program sent. For a PC with a bank, `msb`/`lsb` are
    ## the bank (sent first as CC0/CC32 by the caller); -1 otherwise.
    kind*: MsgKind
    channel*: int    ## 1..16
    output*: int     ## OUT_BOTH, OUT_USB or OUT_DIN (its gear's `output`)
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
    color*: int      ## 0xRRGGBB and a brightness (`palette.pack_look`)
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
    number_in, channel_in: int  ## ...incoming MIDI's number and channel
    lights: array[MAX_LIGHTS, int32] ## per switch: a colour set by a step (-1: none)
    enabled*: uint32            ## bit per control: off = ignored (made standard on the pedal)
    # The pedal itself (`OP_PEDAL`), kept up to date by the caller.
    power*: bool                ## on power (USB), or no battery to be on
    battery*: int               ## the battery's charge, 0..100 (100 without one)
    has_battery*: bool
    brightness*: int            ## the brightness it shows now, 0..100
    brightness_set*: int        ## a step set the brightness to this, for the caller (-1: no)
    tuner*: bool                ## the tuner's up (TUNER.md)
    tuner_set*: int             ## a step opened (1) or closed (0) it, for the caller (-1: no)
    bridge_on: uint32           ## standard switches' state, as last reported
    bridge_value: array[MAX_BRIDGED, int32]
    switch_sets*: seq[SwitchSet]  ## bridge requests for the caller
    stack: array[MAX_STACK, int32]
    sp: int
    scratch: seq[string]        ## label text built by CONCAT / STR_*
    sent*: seq[OutMsg]
    dirty*: bool                ## something an LED reads may have changed
    faults*: int                ## handlers stopped by a stack fault
    depth: int                  ## nested steps running now (`nested`)
    chained: int                ## nested steps run in this event
    cut*: int                   ## nested steps skipped: past `MAX_NESTING` deep or
                                ## `MAX_CHAINED` in one event (a loop)

when sizeof(int) == 4:   # (the pedal's: what `working_memory` counts a timer as)
  static: do_assert sizeof(Timer) <= TIMER_RAM

proc init*(_: type Runtime, prog: Program): Runtime =
  ## A fresh runtime with every state at its default. `prog` must have passed
  ## `verify`, which bounds what this allocates (`working_memory`).
  result.prog = prog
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
  result.power = true
  result.battery = 100
  result.brightness = 100
  result.brightness_set = -1
  result.tuner_set = -1
  for x in result.lights.mitems: x = -1
  result.enabled = not 0'u32
  result.dirty = true

proc value*(self: Runtime, s: int): int = int(self.values[s])
proc state_values*(self: Runtime): lent seq[int32] = self.values   ## every memory, by number

# --- replacing a program live, and the state the pedal keeps (`live_store`) -----

type
  KeptValue* = object
    ty*: StateType
    n*: int32                     ## a bool's or an amount's value
    option*: uint32               ## an option's name, hashed (`fnv1a`): what's matched (enums)
  KeptMemory* = object
    id*: uint32                   ## the memory's id, hashed (`fnv1a`)
    v*: KeptValue
  KeptSnapshot* = object
    ids*: seq[uint32]             ## the memories it holds, in order (ids hashed)
    types*: seq[StateType]        ## each one's type, in the same order
    slots*: int
    values*: seq[uint32]          ## slot by slot, each memory's value as `raw`: 4 bytes
    stored*: uint8                ## bit per slot  (a snapshot can hold 1000s of them)
  KeptParam* = object
    channel*, cc*, value*: int    ## a knob's channel word and CC, and its value
  Kept* = object
    ## What a running program hands the one replacing it (an upload, live),
    ## and what the pedal keeps of a rig across a restart (`live_store`).
    ## Plain copies: nothing points into the old program, whose flash is
    ## rewritten before the new one starts. Ids and options are hashed, so a
    ## memory costs a few bytes whatever its name.
    memories*: seq[KeptMemory]
    params*: seq[KeptParam]
    snapshots*: seq[KeptSnapshot]

proc str_hash(p: Program, idx: int): uint32 = fnv1a(p.str(idx))

proc kept_value(p: Program, s: int, v: int32): KeptValue =
  result = KeptValue(ty: p.state_type(s), n: v)
  if result.ty == ST_ENUM: result.option = p.str_hash(p.state_names(s) + int(v))

proc raw*(v: KeptValue): uint32 =
  ## A kept value without its type (a snapshot's, whose memories say it):
  ## an option's hash, or the value.
  if v.ty == ST_ENUM: v.option else: cast[uint32](v.n)

proc kept*(ty: StateType, raw: uint32): KeptValue =
  ## A value of type `ty` from its `raw`.
  result.ty = ty
  if ty == ST_ENUM: result.option = raw else: result.n = cast[int32](raw)

proc value*(k: KeptSnapshot, x: int): KeptValue =
  ## Its value `x` (slot by slot), with its memory's type.
  kept(k.types[x mod k.types.len], k.values[x])

proc keep*(self: Runtime, changed = false): Kept =
  ## Everything a replacement could keep: each memory with its id, each
  ## knob's value, each snapshot's slots. `changed`: only what isn't as the
  ## program starts (a memory or knob off its start value, a snapshot with a
  ## slot stored): what the pedal keeps of a rig, the rest being the rig's own.
  let p = self.prog
  if not changed:                 # (each list its size at once: grown, it'd be copied as it went)
    result.memories = new_seq_of_cap[KeptMemory](p.count(H_STATES))
    result.params = new_seq_of_cap[KeptParam](self.params.len)
    result.snapshots = new_seq_of_cap[KeptSnapshot](p.count(H_SNAPSHOTS))
  for s in 0 ..< p.count(H_STATES):
    if changed and self.values[s] == int32(p.state_default(s)): continue
    result.memories.add KeptMemory(id: p.str_hash(p.state_id(s)), v: kept_value(p, s, self.values[s]))
  for i in 0 ..< self.params.len:
    if changed and int(self.params[i]) == p.param_default(i): continue
    result.params.add KeptParam(channel: p.param_channel(i), cc: p.param_cc(i), value: int(self.params[i]))
  var base = 0
  for sn in 0 ..< p.count(H_SNAPSHOTS):
    let n = p.snap_count(sn)
    let slots = p.snap_slots(sn)
    if not changed or self.snap_stored[sn] != 0:
      var k = KeptSnapshot(slots: slots, stored: self.snap_stored[sn], ids: new_seq[uint32](n),
                           types: new_seq[StateType](n), values: new_seq[uint32](n * slots))
      for j in 0 ..< n:
        let s = p.w(p.snap_states(sn) + j)
        k.ids[j] = p.str_hash(p.state_id(s))
        k.types[j] = p.state_type(s)
      for x in 0 ..< n * slots:
        k.values[x] = kept_value(p, p.w(p.snap_states(sn) + x mod n), self.snap_values[base + x]).raw
      result.snapshots.add k
    base += n * slots

proc carried(p: Program, s: int, v: KeptValue): tuple[ok: bool, n: int] =
  ## A kept value as state s's: the same type, an amount clamped to its
  ## range, an option found by its name.
  if v.ty != p.state_type(s): return
  case v.ty
  of ST_BOOL: (true, ord(v.n != 0))
  of ST_INT: (true, int(v.n).clamp(p.state_min(s), p.state_max(s)))
  of ST_ENUM:
    for k in 0 .. p.state_max(s):
      if p.str_hash(p.state_names(s) + k) == v.option: return (true, k)
    (false, 0)

proc restore*(self: var Runtime, kept: Kept) =
  ## A program replacing another live keeps what it still has: a memory by
  ## its id, a knob's value by its channel and CC, a snapshot's slots when it
  ## holds the same memories. Anything new, or that no longer fits, keeps its
  ## start value. Nothing is sent: the gear is already where it was.
  let p = self.prog
  for s in 0 ..< p.count(H_STATES):
    let id = p.str_hash(p.state_id(s))
    for m in kept.memories:
      if m.id == id:
        let (ok, v) = carried(p, s, m.v)
        if ok: self.values[s] = int32(v)
        break
  for i in 0 ..< self.params.len:
    for k in kept.params:
      if k.channel == p.param_channel(i) and k.cc == p.param_cc(i):
        self.params[i] = int16(k.value.clamp(p.param_min(i), p.param_max(i)))
        break
  var used = new_seq[bool](kept.snapshots.len)
  var base = 0
  for sn in 0 ..< p.count(H_SNAPSHOTS):
    let n = p.snap_count(sn)
    let slots = p.snap_slots(sn)
    var ids: seq[uint32]
    for j in 0 ..< n: ids.add p.str_hash(p.state_id(p.w(p.snap_states(sn) + j)))
    for k, ks in kept.snapshots:
      if used[k] or ks.slots != slots or ks.ids != ids or ks.types.len != n or
         ks.values.len != n * slots: continue
      var ok = true                       # (each checked first, then each taken: no copy of them all)
      for x in 0 ..< n * slots:
        if not carried(p, p.w(p.snap_states(sn) + x mod n), ks.value(x)).ok:
          ok = false
          break
      if not ok: continue
      for x in 0 ..< n * slots:
        self.snap_values[base + x] = int32(carried(p, p.w(p.snap_states(sn) + x mod n), ks.value(x)).n)
      self.snap_stored[sn] = ks.stored
      used[k] = true
      break
    base += n * slots
  self.dirty = true

proc live_hash*(self: Runtime, h: var uint32) =
  ## Hash the state the pedal keeps (memories, knobs, snapshots) into `h`:
  ## what tells core0 it changed (`io_core`, the state's save).
  template add(x: untyped) =
    let v = cast[uint32](int32(x))
    let b = [char(v and 0xFF), char((v shr 8) and 0xFF), char((v shr 16) and 0xFF), char(v shr 24)]
    h.fnv_add(b)
  for v in self.values: add(v)
  for v in self.params: add(v)
  for v in self.snap_values: add(v)
  for v in self.snap_stored: add(v)

# --- the stack -----------------------------------------------------------------

proc push(self: var Runtime, v: int) {.inline.} =
  if self.sp < MAX_STACK:
    self.stack[self.sp] = int32(v)
  inc self.sp          # an overflow is caught by the caller (sp > MAX_STACK)

proc pop(self: var Runtime): int {.inline.} =
  dec self.sp
  if self.sp < 0 or self.sp >= MAX_STACK: return 0
  int(self.stack[self.sp])

# --- outputs -------------------------------------------------------------------

proc emit(self: var Runtime, kind: MsgKind, word, number, value: int,
          msb = -1, lsb = -1) =
  ## `word`: a channel word (the channel and where it goes).
  self.sent.add OutMsg(kind: kind, channel: word_channel(word), output: word_output(word),
                      number: number and 0x7F, value: value.clamp(0, 127), msb: msb, lsb: lsb)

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

proc run(self: var Runtime, entry: int): int

proc nested(self: var Runtime, code: int) =
  ## Steps that steps run (an option's chosen steps, a toggle's on / off
  ## code): at most `MAX_NESTING` deep and `MAX_CHAINED` in one event, so a
  ## loop stops (the rest of that chain is skipped) instead of running away.
  if code < 0: return
  if self.depth >= MAX_NESTING or self.chained >= MAX_CHAINED:
    inc self.cut
    return
  inc self.depth
  inc self.chained
  discard self.run(code)
  dec self.depth

proc choose(self: var Runtime, s, v: int) =
  ## State s to value v, then v's chosen steps, even if it was already v (as
  ## applying a group sends everything again). A value s doesn't have is
  ## ignored, steps and all.
  let p = self.prog
  if p.state_type(s) == ST_ENUM and (v < 0 or v > p.state_max(s)): return
  self.set_value(s, v)
  self.nested(p.chosen_code(s, v))

proc send_effect(self: var Runtime, b: int, on: bool) =
  ## Turn a binding's gear on or off: its message (if it has one), its
  ## memory, then its own messages (`send_on` / `send_off`), however it's
  ## turned (a step, a radio group, a snapshot recalled).
  let p = self.prog
  let v = if on: p.bind_on(b) else: p.bind_off(b)
  case p.bind_kind(b)
  of MK_CC: self.emit(MK_CC, p.bind_word(b), p.bind_number(b), v)
  of MK_PC: self.emit(MK_PC, p.bind_word(b), p.bind_number(b), 0, p.bind_msb(b), p.bind_lsb(b))
  of MK_NOTE: self.emit(MK_NOTE, p.bind_word(b), p.bind_number(b), v)
  of MK_NONE: discard
  let s = p.bind_state(b)
  if s >= 0: self.set_value(s, ord(on))
  self.nested(if on: p.bind_on_code(b) else: p.bind_off_code(b))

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
    var next = pc + 1 + (if op == OP_MAP: 1 + a elif op == OP_MAP_WIDE: 1 + 2 * a else: OP_OPERANDS[op])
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
                of IK_SWITCH: self.switch_no
                of IK_NUMBER: self.number_in
                of IK_CHANNEL: self.channel_in)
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
    of OP_SCALE:
      let hi = self.pop()
      let lo = self.pop()
      self.push(scaled(self.pop(), lo, hi))
    of OP_MOD:
      let b = self.pop()
      let x = self.pop()
      self.push(if b <= 0: x else: ((x mod b) + b) mod b)
    of OP_SET_LIGHT:
      let level = self.pop()
      let colour = self.pop()
      let sw = self.pop()
      if sw >= 1 and sw <= MAX_LIGHTS:
        let v = if level < 0: colour
                elif level == 0 or (colour and 0xFFFFFF) == 0: 0
                else: pack_look(colour, level)
        if self.lights[sw - 1] != int32(v):
          self.lights[sw - 1] = int32(v)
          self.dirty = true
    of OP_PEDAL:
      self.push(case PedalValue(a)
                of PV_POWER: ord(self.power)
                of PV_BATTERY: self.battery
                of PV_HAS_BATTERY: ord(self.has_battery)
                of PV_BRIGHTNESS: self.brightness
                of PV_TUNER: ord(self.tuner))
    of OP_SET_TUNER:
      let on = self.pop() != 0
      self.tuner = on
      self.tuner_set = ord(on)
    of OP_SET_BRIGHTNESS:
      let v = clamp(self.pop(), 0, 100)
      self.brightness = v
      self.brightness_set = v
    of OP_CLEAR_LIGHT:
      let sw = self.pop()
      for k in 0 ..< MAX_LIGHTS:
        if (sw == 0 or sw == k + 1) and self.lights[k] >= 0:
          self.lights[k] = -1
          self.dirty = true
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
    of OP_MAP_WIDE:
      let i = self.pop()
      self.push(if i >= 0 and i < a: (p.code(pc + 2 + 2 * i) shl 16) or (p.code(pc + 3 + 2 * i) and 0xFFFF)
                else: -1)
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
    of OP_CHOOSE: self.choose(a, self.pop())
    of OP_CHOOSE_STEP:
      let n = p.state_max(a) + 1
      if n > 0: self.choose(a, (((int(self.values[a]) + p.code(pc + 2)) mod n) + n) mod n)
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
    if self.sp < 0 or self.sp > MAX_STACK:
      inc self.faults
      self.sp = base_sp
      return 0
    if next <= pc: break    # (verify rules this out)
    pc = next
  result = if self.sp > base_sp: self.pop() else: 0
  self.sp = base_sp

proc handler(self: var Runtime, code: int) =
  self.chained = 0
  self.scratch.set_len(0)
  discard self.run(code)
  self.scratch.set_len(0)

proc power_on*(self: var Runtime) =
  ## The document's `start` steps: once, when the pedal starts (not when a
  ## program arrives over SysEx: that keeps the rig as it is).
  self.handler(self.prog.hdr(H_START))

proc resync*(self: var Runtime) =
  ## Send the rig's state as it stands, changing none of it (after a boot or
  ## a rig loaded: the gear ends up where the pedal shows): each knob's value
  ## (once per channel and CC), then the program's resync steps, each toggle's
  ## message, each list's option's, each knob's value it knows (`v1`: they
  ## come after, so a knob's own value is the one the gear's left at).
  let p = self.prog
  var seen: seq[(int, int)]
  for i in 0 ..< self.params.len:
    let k = (p.param_word(i), p.param_cc(i))
    if k in seen: continue
    seen.add k
    self.emit(MK_CC, p.param_word(i), p.param_cc(i), int(self.params[i]))
  self.handler(p.hdr(H_RESYNC))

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
  self.number_in = 0; self.channel_in = 0

proc touched*(self: var Runtime) =
  ## Something on the pedal was touched (a switch pressed, the encoder turned
  ## or pushed, a pedal moved): the document's `touched` steps, before what
  ## the touch itself does. The runtime's own events call it; the caller
  ## calls it for what the program doesn't run (standard switches).
  let code = self.prog.hdr(H_TOUCHED)
  if code < 0: return
  self.clear_inputs()
  self.handler(code)

proc power_changed*(self: var Runtime, power: bool) =
  ## The pedal went onto power (USB) or off it, onto its battery: the
  ## document's `power_changed` steps, which read the new state.
  if power == self.power: return
  self.power = power
  let code = self.prog.hdr(H_POWER)
  if code < 0: return
  self.clear_inputs()
  self.handler(code)

proc enabled_ctl(self: Runtime, c: int): bool =
  c < 0 or ((self.enabled shr c) and 1) != 0

proc switch_event*(self: var Runtime, c, ev: int) =
  ## A recognised gesture (EV_PRESS .. EV_DOUBLETAP) on switch control c.
  if c < 0: return
  let p = self.prog
  self.clear_inputs()
  if ev in [EV_PRESS, EV_DOUBLETAP]:
    self.touched()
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

# --- editing a switch's knobs (FIRMWARE-CHANGES 32) ----------------------------

proc edits_on_hold*(self: Runtime, c: int): bool =
  ## Holding control c opens its knobs for editing (`switch_event`, EV_HOLD).
  c >= 0 and self.prog.ctl_params(c) > 0 and self.prog.hdr(H_PARAM_EDIT) != 0

proc lit_look*(p: Program, c: int): int =
  ## Control c's colour lit: the brightest of the colours its light can show
  ## (`pack_look`), read from its colour expression's constants; -1 when it has
  ## none (no light, or one only state decides).
  result = -1
  let entry = p.ctl_color(c)
  if c < 0 or entry < 0: return
  proc consider(r: var int, v: int) =
    if (v and 0xFFFFFF) != 0 and (r < 0 or ((v shr 24) and 0x7F) < ((r shr 24) and 0x7F)): r = v
  let code_len = p.hdr(H_CODE_LEN)
  var pc = entry
  while pc >= 0 and pc < code_len:
    let op = Op(p.code(pc))
    let a = p.code(pc + 1)
    case op
    of OP_RET: break
    of OP_PUSH_WIDE: result.consider((a shl 16) or (p.code(pc + 2) and 0xFFFF))
    of OP_MAP_WIDE:
      for k in 0 ..< a: result.consider((p.code(pc + 2 + 2 * k) shl 16) or (p.code(pc + 3 + 2 * k) and 0xFFFF))
    else: discard
    pc += 1 + (if op == OP_MAP: 1 + a elif op == OP_MAP_WIDE: 1 + 2 * a else: OP_OPERANDS[op])

proc edit_count*(self: Runtime): int =
  ## How many knobs the switch being edited has (0: not editing).
  if self.editing < 0: 0 else: self.prog.ctl_params(self.editing)

proc edit_knob*(self: Runtime): int =
  ## The selected knob (0-based), or -1.
  let n = self.edit_count
  if n == 0: -1 else: self.edit_param mod n

proc edit_select*(self: var Runtime, k: int) =
  if k >= 0 and k < self.edit_count and k != self.edit_param:
    self.edit_param = k
    self.dirty = true

proc edit_to(self: var Runtime, i, v: int) =
  ## Param i (the selected knob) to v; sent when it changes.
  if v == int(self.params[i]): return
  self.params[i] = int16(v)
  self.emit(MK_CC, self.prog.param_word(i), self.prog.param_cc(i), v)
  self.dirty = true

proc edit_step*(self: var Runtime, delta: int) =
  ## The selected knob `delta` steps on (its step each), clamped; sends it.
  let k = self.edit_knob
  if k < 0 or delta == 0: return
  let p = self.prog
  let i = p.ctl_first_param(self.editing) + k
  self.edit_to(i, (int(self.params[i]) + delta * max(1, p.param_step(i))).clamp(
    p.param_min(i), p.param_max(i)))

proc edit_set*(self: var Runtime, position: int) =
  ## The selected knob to a pedal's 0..127 position over its range (on its
  ## step, counted from the bottom); sent when it changes.
  let k = self.edit_knob
  if k < 0: return
  let p = self.prog
  let i = p.ctl_first_param(self.editing) + k
  let (lo, hi) = (p.param_min(i), p.param_max(i))
  var v = scaled(position, lo, hi)
  let step = max(1, p.param_step(i))
  if step > 1: v = lo + ((v - lo + step div 2) div step) * step
  self.edit_to(i, v.clamp(min(lo, hi), max(lo, hi)))

proc edit_end*(self: var Runtime) =
  if self.editing >= 0:
    self.editing = -1; self.edit_param = 0; self.dirty = true

proc knob_text*(self: Runtime, channel, cc: int): string

type EditKnob* = object
  gear*, name*: string   ## "Delay", "Mix" (gear "" when the program has no knob name)
  short*: string         ## what its switch shows ("Mix"; "Tone" for "Muff - Tone")
  value*, lo*, hi*: int

proc edit_info*(self: Runtime, k: int): EditKnob =
  ## Knob k of the switch being edited, as the screen shows it.
  if k < 0 or k >= self.edit_count: return
  let p = self.prog
  let i = p.ctl_first_param(self.editing) + k
  result.name = p.str(p.param_label(i))
  result.short = p.str(p.param_short(i))
  result.value = int(self.params[i])
  result.lo = p.param_min(i)
  result.hi = p.param_max(i)
  let full = self.knob_text(p.param_channel(i), p.param_cc(i))
  let tail = " " & result.name
  if full.len > tail.len and full[full.len - tail.len .. ^1] == tail:
    result.gear = full[0 ..< full.len - tail.len]

proc encoder_event*(self: var Runtime, c, ev: int, delta = 0) =
  ## EV_ROTATE (with delta) / EV_CLICK / EV_ENC_HOLD. While a switch is in
  ## param edit the encoder edits its params instead.
  let p = self.prog
  if ev in [EV_ROTATE, EV_CLICK]: self.touched()
  self.clear_inputs()
  if self.editing >= 0:
    let n = p.ctl_params(self.editing)
    if n == 0: return
    case ev
    of EV_ROTATE:
      self.edit_step(delta)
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
  if ev in [EV_CHANGE, EV_EXP_PRESS]: self.touched()
  self.clear_inputs()
  self.position = position
  self.handler(self.prog.ctl_handler(c, ev))

proc inbound*(self: var Runtime, event: InboundEvent, channel, number, value: int) =
  ## Incoming MIDI: runs every handler for this event, channel and number (or
  ## any number), in program order (global ones first). The handler reads the
  ## number, the value (velocity) and the channel as inputs.
  let p = self.prog
  if event == IE_SWITCH: return    # (bridge_update's)
  for i in 0 ..< p.count(H_INBOUND):
    if p.in_event(i) != event or not self.enabled_ctl(p.in_control(i)): continue
    if p.in_channel(i) != 0 and p.in_channel(i) != channel: continue
    if p.in_number(i) >= 0 and p.in_number(i) != number: continue
    self.clear_inputs()
    self.value = value
    self.number_in = number
    self.channel_in = channel
    self.handler(p.in_code(i))

proc bridge_seed*(self: var Runtime, i: int, on: bool, value: int) =
  ## Standard switch i's (0-based) starting state: no handlers run.
  if i < 0 or i >= MAX_BRIDGED: return
  if on: self.bridge_on = self.bridge_on or (1'u32 shl i)
  else: self.bridge_on = self.bridge_on and not (1'u32 shl i)
  self.bridge_value[i] = int32(value)
  self.dirty = true

proc bridge_update*(self: var Runtime, i: int, on: bool, value: int) =
  ## Standard switch i (0-based) is now in this state, however it got there.
  ## If that's a change, the program's `switch` handlers for it run.
  if i < 0 or i >= MAX_BRIDGED: return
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

proc light*(self: Runtime, i: int): int =
  ## Switch i's (0-based) colour set by a step, or -1: its own light.
  if i < 0 or i >= MAX_LIGHTS: -1 else: int(self.lights[i])

proc led*(self: var Runtime, c: int, with_label = true): Led =
  ## Control c's colour, label and blink, from the current state. A colour
  ## a step set on its switch shows above its own (and doesn't blink).
  let p = self.prog
  if c < 0: return
  let lit = if p.ctl_kind(c) == CK_SWITCH: self.light(p.ctl_index(c) - 1) else: -1
  if lit >= 0: result.color = lit
  elif p.ctl_color(c) >= 0: result.color = self.eval_expr(p.ctl_color(c))
  if with_label and p.ctl_label(c) >= 0:
    let v = self.eval_expr(p.ctl_label(c))
    result.label = self.text_of(v)
  self.scratch.set_len(0)
  result.blink =
    if self.editing == c: true
    elif lit >= 0: false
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

# --- what the pedal's status says (FIRMWARE-CHANGES 16, 18) ---------------------------

proc page*(self: Runtime): int =
  ## The page the pedal is on (0-based), or -1 with one page.
  let s = self.prog.page_state
  if s < 0: -1 else: int(self.values[s])

proc page_count*(self: Runtime): int = self.prog.page_count

proc page_name*(self: Runtime, i: int): string =
  if i < 0 or i >= self.prog.page_count: "" else: self.prog.str(self.prog.page_name(i))

proc page_of*(self: Runtime, id: string): int =
  ## The program's page with this id (its page memory's option), -1: none.
  let s = self.prog.page_state
  if s < 0: return -1
  for k in 0 ..< self.prog.page_count:
    if self.prog.str(self.prog.state_names(s) + k) == id: return k
  -1

proc page_id*(self: Runtime, k: int): string =
  ## The id of the program's page k ("" if none).
  let s = self.prog.page_state
  if s < 0 or k notin 0 ..< self.prog.page_count: "" else: self.prog.str(self.prog.state_names(s) + k)

proc step_page*(self: var Runtime, dir: int): bool =
  ## The next (dir > 0) or previous page, stopping at the ends (the encoder's
  ## "page" use), and what going to it does. True if the page changed.
  let s = self.prog.page_state
  if s < 0 or dir == 0: return false
  let v = (int(self.values[s]) + (if dir > 0: 1 else: -1)).clamp(0, self.prog.page_count - 1)
  if v == int(self.values[s]): return false
  self.values[s] = int32(v)
  self.dirty = true
  self.chained = 0
  self.nested(self.prog.chosen_code(s, v))     # what going to the page does
  true

proc set_page*(self: var Runtime, k: int, quiet = false): bool =
  ## Straight to page `k` (0-based): the editor's page tabs (SysEx PAGE),
  ## and what going to it does (nothing when it's already there, or `quiet`:
  ## the pedal starting there). False if there's no such page; true if it's
  ## there (moved or already on it).
  let s = self.prog.page_state
  if s < 0 or k < 0 or k >= self.prog.page_count: return false
  if int(self.values[s]) != k:
    self.values[s] = int32(k)
    self.dirty = true
    if quiet: return true
    self.chained = 0
    self.scratch.set_len(0)
    self.nested(self.prog.chosen_code(s, k))   # what going to the page does
  true

proc apply_group*(self: var Runtime, id: string): bool =
  ## Apply group `id` as an `apply` step does (the editor's Play: SysEx DO);
  ## false: the program has no such group.
  let p = self.prog
  for k in 0 ..< p.apply_count:
    if p.str(p.apply_id(k)) == id:
      self.handler(p.apply_code(k))
      return true
  false

proc toggle_memory*(self: var Runtime, id: string): bool =
  ## Turn on/off memory `id` (`<gear>.<part>`, a toggle) the other way, as a
  ## step flipping it does: gear that sends sends its message and its own
  ## (the editor's Play: SysEx DO). False: no such memory, or not on/off.
  let p = self.prog
  for s in 0 ..< p.count(H_STATES):
    if p.str(p.state_id(s)) == id:
      if p.state_type(s) != ST_BOOL: return false
      let on = self.values[s] == 0
      let b = p.state_mirror(s)
      self.chained = 0
      if b >= 0: self.send_effect(b, on)
      else: self.set_value(s, ord(on))
      return true
  false

proc shown_groups*(self: var Runtime): seq[string] =
  ## The names of the groups marked to show that the rig is in now, in order.
  let p = self.prog
  for g in 0 ..< p.shown_count:
    if self.eval_expr(p.shown_expr(g)) != 0: result.add p.str(p.shown_name(g))
  self.scratch.set_len(0)

proc knob_text*(self: Runtime, channel, cc: int): string =
  ## The name of the knob this message moves ("Delay Mix"), or "".
  let p = self.prog
  for k in 0 ..< p.knob_count:
    if p.knob_channel(k) == channel and p.knob_cc(k) == cc: return p.str(p.knob_name(k))

proc edit_text*(self: Runtime): string =
  ## The knob being edited with its value ("Delay Mix 64"), or "".
  if self.editing < 0: return ""
  let p = self.prog
  let n = p.ctl_params(self.editing)
  if n == 0: return ""
  let i = p.ctl_first_param(self.editing) + self.edit_param mod n
  var name = self.knob_text(p.param_channel(i), p.param_cc(i))
  if name == "": name = p.str(p.param_label(i))
  name & " " & $self.params[i]
