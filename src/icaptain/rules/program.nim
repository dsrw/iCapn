## The compiled rules program: the binary form of a DSL tree (`dsl/schema.md`)
## that the pedal runs.
##
## A program is a flat little-endian array of 16-bit words, made on the host by
## `rules/compiler` and run in place by `rules/runtime`: on the device it stays
## in flash and costs no RAM. Everything is an index or a small integer; the
## only text is a string table (labels, enum value names).
##
## Layout (word offsets; every `off_*` is a word offset from the start):
##
##   header      HEADER_WORDS words, see `H_*`
##   states      STATE_WORDS each:   type, min, max, default,
##                                  first enum name (string index), mirror binding,
##                                  id (string index: what a new program's memory
##                                  is matched by when it replaces this one live)
##   bindings    BINDING_WORDS each: msg kind, channel (1..16, plus the output:
##                                  `channel_word`), number, bank msb, bank lsb,
##                                  on value, off value, mirrored state,
##                                  code run after turning on, after off (-1: none;
##                                  the gear's own messages, `send_on` / `send_off`)
##   groups      GROUP_WORDS each:   state, members offset (-1: none),
##                                  scenes offset (-1: none; a scene per value)
##                                  -> one binding index (or -1) per enum value
##   scenes      SCENE_WORDS each:   picks offset, pick count, effects offset, count,
##                                  group (-1: none), its value in the group
##                                  -> picks: (group, value) word pairs
##                                  -> effects: (binding, on) word pairs
##   controls    CONTROL_WORDS each: kind, index, 4 handler offsets,
##                                  color, label, blink expr offsets (blink: 0 steady,
##                                  1 blinking, `BLINK_TEMPO` flashing with the tempo),
##                                  first param, param count,
##                                  the controls that depend on it (2 words,
##                                  bit per control), the standard switches
##                                  it reaches (bit per switch), its arrows'
##                                  switches while editing knobs (down + 1 |
##                                  (up + 1) shl 8; 0: the board's), its
##                                  controller (a pad's, CONTROLLERS.md: its number
##                                  in the controllers block | its place there shl 8;
##                                  -1: none, Akai's), what it mirrors (`same_word`;
##                                  -1: nothing: CONTROLLERS.md, "Mirroring")
##   inbound     INBOUND_WORDS each: event, channel (0 = any), number (-1 = any), code offset,
##                                  owning control (-1: global)
##   params      PARAM_WORDS each:   channel (a `channel_word`), cc, min, max, default, step, label,
##                                  short (its switch's label while editing knobs),
##                                  its switch while editing knobs (+ 1; 0: the board's),
##                                  its color then (2 words: 0x100 or red, green shl 8 or
##                                  blue; 0, 0: its place's, `knob_rgb`), its knob's
##                                  memory (-1: none): a param and the memory are one value
##   lists       the arrays the offsets above point at
##   status      what the pedal's status says (`H_STATUS_OFF`; 0: none):
##                 page state (-1: none), page count n, n page names (string
##                 index, by the page state's value), shown group count m,
##                 m x (name string, expr offset: true while the rig is in
##                 it), knob count k, k x (channel, cc, name string)
##   chosen      what choosing a value runs (`H_CHOSEN`; 0: nothing anywhere):
##                 count n, n x (enum state, table offset) -> the table: a code
##                 offset (or -1) per value of the state. `OP_CHOOSE` runs it,
##                 however the value is chosen; a quiet write (`OP_SET`) doesn't
##   applies     the document's groups, each as steps that apply it (`H_APPLIES`;
##                 0: none): count n, n x (id string, code offset (-1: nothing
##                 to do)), for the editor's Play (SysEx DO)
##   controllers the controllers beside the pedal and their dials (`H_CONTROLLERS`; 0:
##                 none; CONTROLLERS.md): count n, n x (dialect, channel, encoding), dial
##                 count m, m x (kind: `DialKind`; its controller; its CC; the first param
##                 it moves (-1: none) and how many; what it's the same as (`same_word`,
##                 -1: nothing); its push's CC (an encoder's; -1: none); the name its popup
##                 gives the knob a jack it's the same as turns (string; -1: none))
##   code        bytecode (see `Op`), handlers and expressions, each ending RET
##   strings     count, then per string: length in bytes, bytes packed 2/word
##   switches    (the pedal's section) count n, n x STD_SWITCH_WORDS: by standard switch
##
## The pedal's own section (`rules/standard`) has the same layout, with only
## states, controls, inbound, code, strings, a status block (its page) and its
## switches; its indices and code offsets go on from the editor's section's,
## its table offsets are its own words'.
##
## Unused handler/expr slots hold -1. Every jump in the code points forward,
## so any handler finishes within `code length` steps; `verify` checks that
## and every index before the runtime trusts a program.

const
  MAGIC* = 0x5249            ## "IR"
  FORMAT_VERSION* = 27          ## 27: a controller's name (`controller_name`: the gear's, for CONTROLLERS)
                                ## 26: the tempo (PV_TEMPO, OP_SET_TEMPO, OP_TAP_TEMPO), Start /
                                ## Stop / Continue (OP_TRANSPORT, MK_RT), a light with the tempo
                                ## (`BLINK_TEMPO`: FIRMWARE-CHANGES 119)
                                ## 25: OP_LERP (a sweep, FIRMWARE-CHANGES 118); 24: the tuner's own steps (`H_TUNER`)
                                ## 23: the pedal's own section (`rules/standard`: its records,
                                ## compiled on the pedal, after the editor's), its switches block
                                ## 22: each controller's own pages (its page memory, their names),
                                ## a dial mirrored on whatever page it's on (`SAME_FOLLOW`)
                                ## 21: a dial's page (a controller's knob, fader or encoder its own on each
                                ## page: one record a page, the pedal turning the page's), more dials
                                ## 20: mirroring between any two of one shape (`same_word`: a dial too;
                                ## a footswitch, a jack and the encoder mirroring), a jack's presses
                                ## 19: the same as (a pad, dial, fader or encoder on a controller as a
                                ## second copy of one of the pedal's controls, a footswitch as a pad:
                                ## CONTROLLERS.md), a dial's knobs (several, each a param over a
                                ## range), a controller's encoder
                                ## 18: controllers (`H_CONTROLLERS`: a MiniLab 3's knobs and faders
                                ## moving gear knobs, CONTROLLERS.md), a pad's controller, a
                                ## param's knob memory (one value: editing it, a dial, a step)
                                ## 17: a pad control (`CK_PAD`: a pad on a controller the pedal plays,
                                ## its index the pad's channel and note, CONTROLLERS.md)
                                ## 16: no snapshots (their table, OP_STORE / OP_RECALL, their header
                                ## slots: a v1 group's `store` is ordinary memories)
                                ## 15: no `persist` bits (the pedal keeps every state: `live_store`),
                                ## the resync steps (`H_RESYNC`)
                                ## 14: a param's short name, switch and color, a control's arrows (editing knobs)
                                ## 13: a color below -1 is a pad's, `pad.pad_code` (PADS.md), drawn
                                ## in time by the pedal
                                ## 12: a list's "chosen" steps, stored once (the state's chosen
                                ## table, OP_CHOOSE, OP_CHOOSE_STEP); nested steps capped (MAX_NESTING)
                                ## 11: the groups' own steps (`H_APPLIES`)
                                ## 10: the pedal's power, battery and brightness (PEDAL, SET_BRIGHTNESS), the power hook
                                ## 9: inbound any number, the touched hook, lights set by steps, MOD, PICK
  HEADER_WORDS* = 36
  STATE_WORDS* = 7
  BINDING_WORDS* = 10
  GROUP_WORDS* = 3
  SCENE_WORDS* = 6
  CONTROL_WORDS* = 17
  INBOUND_WORDS* = 5
  PARAM_WORDS* = 12
  CONTROLLER_WORDS* = 6
  DIAL_WORDS* = 9
  MAX_CONTROLLERS* = 8
  MAX_DIALS* = 128            ## (a MiniLab's 13 on each of a few pages)
  SAME_DIAL* = 0x400         ## a `same_word` naming a dial
  SAME_PRESS* = 0x800        ## ...a jack set up as a switch (pressed, let go)
  SAME_FOLLOW* = 0x1000      ## ...a dial its own on each page: the one on its controller's page
  MAX_CONTROLS* = 32
  MAX_ALL_CONTROLS* = 64     ## both sections' (the pedal's: a control per switch, jack and the encoder)
  MAX_STACK* = 32
  MAX_BRIDGED* = 16          ## standard switches a program can reach (bridge)
  MAX_LIGHTS* = 32           ## switches (1..MaxLights) a step can light (`OP_SET_LIGHT`)
  MAX_NESTING* = 8           ## steps running steps of their own (an option's chosen steps, a
                             ## toggle's on / off code) nest this deep at most: one deeper is
                             ## skipped, so a loop the compiler couldn't see stops safely
  MAX_CHAINED* = 256         ## and run at most this many times in one event, all told

  # header slots
  H_MAGIC* = 0
  H_VERSION* = 1
  H_WORDS* = 2             ## total length in words
  H_CHOSEN* = 3            ## the chosen block (each enum state's chosen steps); 0: none
                           ## (until format 12 an unused default channel)
  H_STATES* = 4
  H_STATES_OFF* = 5
  H_BINDINGS* = 6
  H_BINDINGS_OFF* = 7
  H_GROUPS* = 8
  H_GROUPS_OFF* = 9
  H_SCENES* = 10
  H_SCENES_OFF* = 11
  H_TIMERS* = 12
  H_CONTROLS* = 13
  H_CONTROLS_OFF* = 14
  H_INBOUND* = 15
  H_INBOUND_OFF* = 16
  H_PARAMS* = 17
  H_PARAMS_OFF* = 18
  H_CODE_OFF* = 19
  H_CODE_LEN* = 20
  H_STRINGS_OFF* = 21
  H_STATUS_OFF* = 22       ## the status block (page, shown groups, knob names); 0: none
  H_START* = 23            ## code run once at power-on (the document's `start`); -1: none
  H_PARAM_EDIT* = 24       ## 1: hold on a switch with params enters param edit
  H_HOLD_MS* = 25
  H_SRC_HASH_LO* = 26      ## FNV-1a of the stored advanced source: low 16 bits,
  H_SRC_HASH_HI* = 27      ## high 16 bits (UNIFIED-CONFIG.md)
  H_BRIDGE* = 28           ## bit per standard switch (0-based) the program reads or sets
  H_TOUCHED* = 29          ## code run when anything is touched (a switch pressed, the
                           ## encoder turned or pushed, a pedal moved); -1: none
  H_POWER* = 30            ## code run when the pedal goes onto or off power (USB); -1: none
  H_APPLIES* = 31          ## the applies block (each group's steps, by its id); 0: none
  H_RESYNC* = 32           ## code that sends the rig's state as it stands (each toggle's
                           ## message, each list's option's, each knob's value), without
                           ## changing it: after a boot or a rig loaded (`Runtime.resync`); -1: none
  H_CONTROLLERS* = 33      ## the controllers block (CONTROLLERS.md: their dialects, dials); 0: none
  H_SWITCHES* = 34         ## the pedal's section only: its switches block (`std_switches`); 0: none
  H_TUNER* = 35            ## code run when the tuner opens or closes, however it does (the
                           ## document's tuner steps: `tuner_changed`); -1: none

  BLINK_TEMPO* = 2         ## a control's blink: its light flashes with the tempo while it's lit
  STD_SWITCH_WORDS* = 4    ## a standard switch in it: its control, the expression that's 1
                           ## while it's on, the code putting it on, and off (-1: none)

type
  StateType* = enum ST_BOOL, ST_INT, ST_ENUM
  MsgKind* = enum
    MK_NONE, MK_CC, MK_PC, MK_NOTE
    MK_RT            ## a real-time message (`OutMsg.number`: Start 0xFA, Continue 0xFB, Stop 0xFC)
  ControlKind* = enum
    CK_SWITCH, CK_ENCODER, CK_EXPRESSION
    CK_PAD           ## a pad on a controller beside the pedal (CONTROLLERS.md): pressed by a Note On
                     ## on its note and channel, lit by the color the pedal sends it; its
                     ## index is `pad_index` (the channel, 1..16, the note, its light's
                     ## refresh in seconds); handlers as a switch's
  DialKind* = enum
    ## What a controller's dial is (CONTROLLERS.md): an endless knob, a fader
    ## (soft takeover), an encoder (relative turns, and a push).
    DK_DIAL, DK_FADER, DK_ENCODER
  InboundEvent* = enum
    IE_CC, IE_PC, IE_NOTE
    IE_SWITCH       ## a standard switch changed; number = its index + 1 (0: any)
  RuleInput* = enum
    IK_POSITION, IK_VALUE, IK_ROTATE, IK_SWITCH
    IK_NUMBER        ## incoming MIDI: the CC, program or note number
    IK_CHANNEL       ## incoming MIDI: its channel (1..16)
  PedalValue* = enum
    ## The pedal itself, as a program reads it (`OP_PEDAL`).
    PV_POWER         ## 1: on power (USB), or a pedal with no battery; 0: on its battery
    PV_BATTERY       ## the battery's charge, 0..100 (100 without a battery)
    PV_HAS_BATTERY   ## 1: a battery is in
    PV_BRIGHTNESS    ## the brightness it shows now, 0..100 (a step's, or its own setting)
    PV_TUNER         ## 1: its tuner's up (TUNER.md)
    PV_TEMPO         ## the rig's tempo, BPM (MIN_BPM..MAX_BPM): a step's, a tap's, the clock's

  Op* = enum
    ## Bytecode. Operands follow the opcode word. Expressions leave one value
    ## on the stack; actions consume theirs.
    OP_RET           ## end of a handler or expression
    OP_PUSH          ## v: push a 16-bit value
    OP_PUSH_WIDE     ## hi, lo: push a 32-bit value (colors)
    OP_GET           ## s: push state s
    OP_CTL_DOWN      ## c: push 1 if control c is down
    OP_CTL_HELD      ## c: push 1 if control c is held
    OP_TIMER         ## t: push 1 if timer t is running
    OP_INPUT         ## k: push the event input (RuleInput)
    OP_EQ, OP_NE, OP_LT, OP_LE, OP_GT, OP_GE, OP_ADD, OP_SUB
    OP_AND           ## n: pop n, push 1 if all non-zero
    OP_OR            ## n: pop n, push 1 if any non-zero
    OP_NOT
    OP_JZ            ## target: pop; jump if zero (forward only)
    OP_JMP           ## target: jump (forward only)
    OP_DUP
    OP_POP
    OP_MAP           ## n, v0..v(n-1): pop i, push v[i] (or -1 out of range)
    OP_STR_INT       ## pop an int, push its decimal text (labels)
    OP_STR_ENUM      ## s: pop an enum value of state s, push its name
    OP_STR_BOOL      ## pop, push "true"/"false"
    OP_CONCAT        ## n: pop n strings, push them joined
    OP_SET           ## s: pop into state s (clamped / checked)
    OP_TOGGLE        ## s
    OP_CYCLE         ## s
    OP_SELECT        ## g: pop an enum value into group g's state; members follow
    OP_SEND_CC       ## channel word, cc: pop the value
    OP_SEND_PC       ## channel word, program, bank msb (-1: none), bank lsb
    OP_SEND_NOTE     ## channel word, note: pop the velocity
    OP_EFFECT        ## b: pop on/off, send binding b's bypass
    OP_APPLY_SCENE   ## touch_amp: pop a scene index (-1: none)
    OP_CLEAR_SCENE   ## pop a scene index
    OP_AFTER         ## t, ms hi, ms lo, code offset: (re)start timer t
    OP_CANCEL        ## t
    OP_SW_ON         ## i: push 1 if standard switch i (0-based) is on
    OP_SW_VALUE      ## i: push the value standard switch i last sent
    OP_SET_SW_ON     ## i: pop on/off; put standard switch i in that state
    OP_SET_SW_VALUE  ## i: pop a value for standard switch i
    OP_SCALE         ## pop hi, lo, x: push x (0..127) over [lo, hi], rounded
    OP_MOD           ## pop b, a: push a mod b (0..b-1; a itself when b <= 0)
    OP_SET_LIGHT     ## pop level (-1: the color's own), color, switch (1-based):
                     ## light it so, above its own light, until cleared
    OP_CLEAR_LIGHT   ## pop a switch (1-based; 0: every switch): back to its own light
    OP_MAP_WIDE      ## n, (hi, lo) x n: pop i, push 32-bit v[i] (or -1 out of range)
    OP_PEDAL         ## k: push the pedal's value k (PedalValue)
    OP_SET_BRIGHTNESS  ## pop 0..100: the brightness the pedal shows, until its own setting
                       ## changes, a step sets it again, or the rig is replaced
    OP_CHOOSE        ## s: pop a value into enum state s, then run that value's chosen
                     ## steps (the state's chosen table), even if it was already so
    OP_CHOOSE_STEP   ## s, by: state s's value `by` on (wrapping), chosen as OP_CHOOSE
    OP_SET_TUNER     ## pop 0 / 1: the pedal's tuner closed or open (TUNER.md); a change
                     ## runs the tuner's own steps (`H_TUNER`)
    OP_CASE          ## s, n, t0..t(n-1): jump to t[v], v state s's value (on, if out of range)
    OP_CALL          ## pc: run the code at pc (to its return), then on: a subroutine
    OP_FOLLOW        ## s, off, on: the input's value off: state s 0; on: 1; else nothing
    OP_LERP          ## pop d, n, b, a: push a + (b - a) * n / d, rounded half away from
                     ## zero (b when d <= 0): a sweep's value part way (FIRMWARE-CHANGES 118)
    OP_SET_TEMPO     ## pop a BPM: the rig's tempo (clamped; nothing while a MIDI clock comes in)
    OP_TAP_TEMPO     ## a tap: the rig's tempo from the last taps (`tempo.TapTempo`; nothing
                     ## while a MIDI clock comes in)
    OP_TRANSPORT     ## b: send the real-time message b (Start 0xFA, Continue 0xFB, Stop 0xFC)

const OP_OPERANDS*: array[Op, int] = [
  OP_RET: 0, OP_PUSH: 1, OP_PUSH_WIDE: 2, OP_GET: 1, OP_CTL_DOWN: 1,
  OP_CTL_HELD: 1, OP_TIMER: 1, OP_INPUT: 1,
  OP_EQ: 0, OP_NE: 0, OP_LT: 0, OP_LE: 0, OP_GT: 0, OP_GE: 0, OP_ADD: 0,
  OP_SUB: 0, OP_AND: 1, OP_OR: 1, OP_NOT: 0, OP_JZ: 1, OP_JMP: 1,
  OP_DUP: 0, OP_POP: 0, OP_MAP: -1, OP_STR_INT: 0, OP_STR_ENUM: 1,
  OP_STR_BOOL: 0, OP_CONCAT: 1, OP_SET: 1, OP_TOGGLE: 1, OP_CYCLE: 1,
  OP_SELECT: 1, OP_SEND_CC: 2, OP_SEND_PC: 4, OP_SEND_NOTE: 2, OP_EFFECT: 1,
  OP_APPLY_SCENE: 1, OP_CLEAR_SCENE: 0, OP_AFTER: 4, OP_CANCEL: 1,
  OP_SW_ON: 1, OP_SW_VALUE: 1, OP_SET_SW_ON: 1,
  OP_SET_SW_VALUE: 1, OP_SCALE: 0, OP_MOD: 0, OP_SET_LIGHT: 0, OP_CLEAR_LIGHT: 0, OP_MAP_WIDE: -1,
  OP_PEDAL: 1, OP_SET_BRIGHTNESS: 0, OP_CHOOSE: 1, OP_CHOOSE_STEP: 2, OP_SET_TUNER: 0, OP_CASE: -1, OP_CALL: 1, OP_FOLLOW: 3, OP_LERP: 0,
  OP_SET_TEMPO: 0, OP_TAP_TEMPO: 0, OP_TRANSPORT: 1]
  ## -1: variable (OP_MAP: 1 + n; OP_MAP_WIDE: 1 + 2n; OP_CASE: 2 + n)

# handler slots, per control kind
const
  EV_PRESS* = 0
  EV_RELEASE* = 1
  EV_HOLD* = 2
  EV_DOUBLETAP* = 3
  EV_ROTATE* = 0           ## encoder
  EV_CLICK* = 1
  EV_ENC_HOLD* = 2
  EV_ENC_RELEASE* = 3      ## the push let go: right after its click (holding is setup)
  EV_CHANGE* = 0           ## expression
  EV_EXP_PRESS* = 1
  EV_EXP_RELEASE* = 2

# A program runs in two sections, one after the other: the editor's (what an
# upload sends, `rules/compiler`), and the pedal's own (its records compiled on
# the pedal, `rules/standard`). The pedal's section numbers its memories,
# controls, code and strings on from the editor's (each table's entries the
# editor's first), so the two read as one program; its own tables are where
# its header says, in its words. Either can be empty.
when defined(js):
  type
    Program* = object
      ## A program's words. In the browser it owns a copy of the bytes.
      data*: seq[uint8]
      words*: int
      std*: seq[uint8]     ## the pedal's section
      std_words*: int

  proc init*(_: type Program, bytes: seq[uint8]): Program =
    Program(data: bytes, words: bytes.len div 2)
  template byte_at(d: seq[uint8], i: int): int = int(d[i])
else:
  type
    Program* = object
      ## A view of a program's words: flash on the device, a seq on the host.
      data*: ptr UncheckedArray[uint8]
      words*: int
      std*: ptr UncheckedArray[uint8]   ## the pedal's section (RAM: `rules/standard`)
      std_words*: int

  proc init*(_: type Program, data: ptr UncheckedArray[uint8], bytes: int): Program =
    Program(data: data, words: bytes div 2)
  template byte_at(d: ptr UncheckedArray[uint8], i: int): int = int(d[i])

proc word_of(d: auto, n, i: int): int {.inline.} =
  if i < 0 or i >= n: return 0
  let u = byte_at(d, 2 * i) or (byte_at(d, 2 * i + 1) shl 8)
  if u >= 0x8000: u - 0x10000 else: u

proc w*(p: Program, i: int): int {.inline.} = word_of(p.data, p.words, i)
  ## Word i of the editor's section, as a signed 16-bit value (0 outside it).
proc sw*(p: Program, i: int): int {.inline.} = word_of(p.std, p.std_words, i)
  ## ...of the pedal's.

proc hdr*(p: Program, slot: int): int {.inline.} = p.w(slot)
  ## The editor's section's header (everything but the tables' counts is its).
proc shdr*(p: Program, slot: int): int {.inline.} = p.sw(slot)
  ## The pedal's section's.

# --- records -------------------------------------------------------------------

proc rec(p: Program, h_count, h_off: int, size, i, field: int): int {.noinline.} =
  ## Entry i's field of a table: the editor's section's first, then the pedal's.
  ## (A call: inlined, every table read is twice the code.)
  let n = p.hdr(h_count)
  if i < n: p.w(p.hdr(h_off) + i * size + field)
  else: p.sw(p.shdr(h_off) + (i - n) * size + field)

proc state_type*(p: Program, s: int): StateType = StateType(p.rec(H_STATES, H_STATES_OFF, STATE_WORDS, s, 0))
proc state_min*(p: Program, s: int): int = p.rec(H_STATES, H_STATES_OFF, STATE_WORDS, s, 1)
proc state_max*(p: Program, s: int): int = p.rec(H_STATES, H_STATES_OFF, STATE_WORDS, s, 2)
proc state_default*(p: Program, s: int): int = p.rec(H_STATES, H_STATES_OFF, STATE_WORDS, s, 3)
proc state_names*(p: Program, s: int): int = p.rec(H_STATES, H_STATES_OFF, STATE_WORDS, s, 4)
proc state_mirror*(p: Program, s: int): int = p.rec(H_STATES, H_STATES_OFF, STATE_WORDS, s, 5)
proc state_id*(p: Program, s: int): int = p.rec(H_STATES, H_STATES_OFF, STATE_WORDS, s, 6)
proc chosen_count*(p: Program): int =
  let o = p.hdr(H_CHOSEN)
  if o <= 0: 0 else: p.w(o)
proc chosen_state*(p: Program, k: int): int = p.w(p.hdr(H_CHOSEN) + 1 + 2 * k)
proc chosen_table*(p: Program, k: int): int = p.w(p.hdr(H_CHOSEN) + 2 + 2 * k)
proc chosen_code*(p: Program, s, v: int): int =
  ## What choosing value v of state s runs (-1: nothing).
  if v < 0 or v > p.state_max(s): return -1
  for k in 0 ..< p.chosen_count:
    if p.chosen_state(k) == s: return p.w(p.chosen_table(k) + v)
  -1

# A message's channel word: the channel (1..16) in the low bits, and where it
# goes (its gear's `output`) above them: OUT_BOTH (0) everywhere, OUT_USB the
# pedal's USB only, OUT_DIN 5-pin MIDI only (the DIN jack, the Mate over the
# radio). A program from before outputs has none: everywhere.
const
  OUT_BOTH* = 0
  OUT_USB* = 1
  OUT_DIN* = 2
  OUT_CONTROLLERS* = 3   ## (the player's, never in a program: the controllers' pads' lights, `take_routed`)
  OUTPUT_SHIFT = 8

proc channel_word*(channel, output: int): int = channel or (output shl OUTPUT_SHIFT)
proc word_channel*(w: int): int = w and 0x1F
proc word_output*(w: int): int = (w shr OUTPUT_SHIFT) and 3

proc bind_kind*(p: Program, b: int): MsgKind = MsgKind(p.rec(H_BINDINGS, H_BINDINGS_OFF, BINDING_WORDS, b, 0))
proc bind_word*(p: Program, b: int): int = p.rec(H_BINDINGS, H_BINDINGS_OFF, BINDING_WORDS, b, 1)
proc bind_channel*(p: Program, b: int): int = word_channel(p.bind_word(b))
proc bind_number*(p: Program, b: int): int = p.rec(H_BINDINGS, H_BINDINGS_OFF, BINDING_WORDS, b, 2)
proc bind_msb*(p: Program, b: int): int = p.rec(H_BINDINGS, H_BINDINGS_OFF, BINDING_WORDS, b, 3)
proc bind_lsb*(p: Program, b: int): int = p.rec(H_BINDINGS, H_BINDINGS_OFF, BINDING_WORDS, b, 4)
proc bind_on*(p: Program, b: int): int = p.rec(H_BINDINGS, H_BINDINGS_OFF, BINDING_WORDS, b, 5)
proc bind_off*(p: Program, b: int): int = p.rec(H_BINDINGS, H_BINDINGS_OFF, BINDING_WORDS, b, 6)
proc bind_state*(p: Program, b: int): int = p.rec(H_BINDINGS, H_BINDINGS_OFF, BINDING_WORDS, b, 7)
proc bind_on_code*(p: Program, b: int): int = p.rec(H_BINDINGS, H_BINDINGS_OFF, BINDING_WORDS, b, 8)
proc bind_off_code*(p: Program, b: int): int = p.rec(H_BINDINGS, H_BINDINGS_OFF, BINDING_WORDS, b, 9)

proc group_state*(p: Program, g: int): int = p.rec(H_GROUPS, H_GROUPS_OFF, GROUP_WORDS, g, 0)
proc group_members*(p: Program, g: int): int = p.rec(H_GROUPS, H_GROUPS_OFF, GROUP_WORDS, g, 1)
proc group_scenes*(p: Program, g: int): int = p.rec(H_GROUPS, H_GROUPS_OFF, GROUP_WORDS, g, 2)

proc scene_picks*(p: Program, sc: int): int = p.rec(H_SCENES, H_SCENES_OFF, SCENE_WORDS, sc, 0)
proc scene_pick_count*(p: Program, sc: int): int = p.rec(H_SCENES, H_SCENES_OFF, SCENE_WORDS, sc, 1)
proc scene_effects*(p: Program, sc: int): int = p.rec(H_SCENES, H_SCENES_OFF, SCENE_WORDS, sc, 2)
proc scene_effect_count*(p: Program, sc: int): int = p.rec(H_SCENES, H_SCENES_OFF, SCENE_WORDS, sc, 3)
proc scene_group*(p: Program, sc: int): int = p.rec(H_SCENES, H_SCENES_OFF, SCENE_WORDS, sc, 4)
proc scene_value*(p: Program, sc: int): int = p.rec(H_SCENES, H_SCENES_OFF, SCENE_WORDS, sc, 5)

const
  PAD_REFRESH_DEFAULT* = 2   ## a pad's light again every 2 s, unless its gear says (`refresh`)
  MAX_PAD_REFRESH* = 31      ## ...at most every 31 s (0: never)

proc pad_key*(channel, note: int): int = (clamp(channel, 1, 16) - 1) * 128 + (note and 127)
  ## Which pad a note is: its channel (1..16) and note.
proc pad_index*(channel, note, refresh: int): int = pad_key(channel, note) or (clamp(refresh, 0, MAX_PAD_REFRESH) shl 11)
  ## A pad control's index: `pad_key`, and its light's refresh (seconds, 0: never) above it.
proc key_channel*(k: int): int = ((k shr 7) and 15) + 1
proc key_note*(k: int): int = k and 127
proc key_pad*(k: int): int = k and 0x7FF
  ## The `pad_key` of a pad control's index.
proc key_refresh*(k: int): int = (k shr 11) and 31
  ## Its refresh, in seconds (0: never).

proc ctl_kind*(p: Program, c: int): ControlKind = ControlKind(p.rec(H_CONTROLS, H_CONTROLS_OFF, CONTROL_WORDS, c, 0))
proc ctl_index*(p: Program, c: int): int = p.rec(H_CONTROLS, H_CONTROLS_OFF, CONTROL_WORDS, c, 1)
proc ctl_handler*(p: Program, c, ev: int): int = p.rec(H_CONTROLS, H_CONTROLS_OFF, CONTROL_WORDS, c, 2 + ev)
proc ctl_color*(p: Program, c: int): int = p.rec(H_CONTROLS, H_CONTROLS_OFF, CONTROL_WORDS, c, 6)
proc ctl_label*(p: Program, c: int): int = p.rec(H_CONTROLS, H_CONTROLS_OFF, CONTROL_WORDS, c, 7)
proc ctl_blink*(p: Program, c: int): int = p.rec(H_CONTROLS, H_CONTROLS_OFF, CONTROL_WORDS, c, 8)
proc ctl_first_param*(p: Program, c: int): int = p.rec(H_CONTROLS, H_CONTROLS_OFF, CONTROL_WORDS, c, 9)
proc ctl_params*(p: Program, c: int): int = p.rec(H_CONTROLS, H_CONTROLS_OFF, CONTROL_WORDS, c, 10)
proc ctl_dependents*(p: Program, c: int): uint32 =
  ## The controls (bit per control) that read or set states this one sets,
  ## or read it directly: what stops working right if it's made standard.
  (uint32(p.rec(H_CONTROLS, H_CONTROLS_OFF, CONTROL_WORDS, c, 11)) and 0xFFFF) or
    ((uint32(p.rec(H_CONTROLS, H_CONTROLS_OFF, CONTROL_WORDS, c, 12)) and 0xFFFF) shl 16)
proc ctl_reaches*(p: Program, c: int): uint32 =
  ## The standard switches (bit per switch, 0-based) this control reads or sets.
  uint32(p.rec(H_CONTROLS, H_CONTROLS_OFF, CONTROL_WORDS, c, 13)) and 0xFFFF
proc ctl_arrows*(p: Program, c: int): (int, int) =
  ## Control c's arrows while it edits knobs (0-based down, up; -1: the board's).
  let w = p.rec(H_CONTROLS, H_CONTROLS_OFF, CONTROL_WORDS, c, 14) and 0xFFFF
  ((w and 0xFF) - 1, ((w shr 8) and 0xFF) - 1)
proc ctl_controller*(p: Program, c: int): int =
  ## A pad control's controller (its number in the controllers block), -1: none (Akai's).
  let w = p.rec(H_CONTROLS, H_CONTROLS_OFF, CONTROL_WORDS, c, 15)
  if w < 0: -1 else: w and 0xFF
proc ctl_place*(p: Program, c: int): int =
  ## ...and its place among the controller's pads (0-based: which pad's light it is).
  let w = p.rec(H_CONTROLS, H_CONTROLS_OFF, CONTROL_WORDS, c, 15)
  if w < 0: 0 else: (w shr 8) and 0x7F

proc same_word*(kind: ControlKind, index: int): int = (ord(kind) shl 8) or (index and 0xFF)
  ## What a control mirrors (CONTROLLERS.md, "Mirroring"): footswitch n (1-based),
  ## expression jack j, the encoder (1), a pad (its control's number), or a
  ## controller's dial (`same_dial_word`).
proc same_dial_word*(d: int): int = SAME_DIAL or (d and 0xFF)
  ## ...a controller's dial, fader or encoder d (its number in the controllers block).
proc same_dial*(w: int): int = (if w >= 0 and (w and SAME_DIAL) != 0: w and 0xFF else: -1)
  ## The dial a `same_word` names; -1: not a dial.
proc same_kind*(w: int): ControlKind = ControlKind(((w shr 8) and 3))
  ## (A dial's word: check `same_dial` first.)
proc same_index*(w: int): int = w and 0xFF
proc same_pressed*(w: int): bool = w >= 0 and (w and SAME_PRESS) != 0
proc same_follows*(w: int): bool = w >= 0 and (w and SAME_FOLLOW) != 0
  ## A dial's word: it names the dial's first page's; the one turned is on its controller's page.
  ## A jack's word: it's set up as a switch, so what mirrors it presses it.
proc ctl_same*(p: Program, c: int): int = p.rec(H_CONTROLS, H_CONTROLS_OFF, CONTROL_WORDS, c, 16)
  ## What control c is the same as (`same_word`); -1: nothing, its own.

proc in_event*(p: Program, i: int): InboundEvent = InboundEvent(p.rec(H_INBOUND, H_INBOUND_OFF, INBOUND_WORDS, i, 0))
proc in_channel*(p: Program, i: int): int = p.rec(H_INBOUND, H_INBOUND_OFF, INBOUND_WORDS, i, 1)
proc in_number*(p: Program, i: int): int = p.rec(H_INBOUND, H_INBOUND_OFF, INBOUND_WORDS, i, 2)
proc in_code*(p: Program, i: int): int = p.rec(H_INBOUND, H_INBOUND_OFF, INBOUND_WORDS, i, 3)
proc in_control*(p: Program, i: int): int = p.rec(H_INBOUND, H_INBOUND_OFF, INBOUND_WORDS, i, 4)

proc param_word*(p: Program, i: int): int = p.rec(H_PARAMS, H_PARAMS_OFF, PARAM_WORDS, i, 0)
proc param_channel*(p: Program, i: int): int = word_channel(p.param_word(i))
proc param_cc*(p: Program, i: int): int = p.rec(H_PARAMS, H_PARAMS_OFF, PARAM_WORDS, i, 1)
proc param_min*(p: Program, i: int): int = p.rec(H_PARAMS, H_PARAMS_OFF, PARAM_WORDS, i, 2)
proc param_max*(p: Program, i: int): int = p.rec(H_PARAMS, H_PARAMS_OFF, PARAM_WORDS, i, 3)
proc param_default*(p: Program, i: int): int = p.rec(H_PARAMS, H_PARAMS_OFF, PARAM_WORDS, i, 4)
proc param_step*(p: Program, i: int): int = p.rec(H_PARAMS, H_PARAMS_OFF, PARAM_WORDS, i, 5)
proc param_label*(p: Program, i: int): int = p.rec(H_PARAMS, H_PARAMS_OFF, PARAM_WORDS, i, 6)
proc param_short*(p: Program, i: int): int = p.rec(H_PARAMS, H_PARAMS_OFF, PARAM_WORDS, i, 7)
proc param_switch*(p: Program, i: int): int =
  ## The switch (0-based) that picks param i while editing knobs; -1: the board's.
  p.rec(H_PARAMS, H_PARAMS_OFF, PARAM_WORDS, i, 8) - 1
proc param_rgb*(p: Program, i: int): int =
  ## Param i's color while editing knobs, 0xRRGGBB; -1: its place's (`knob_rgb`).
  let hi = p.rec(H_PARAMS, H_PARAMS_OFF, PARAM_WORDS, i, 9) and 0xFFFF
  if (hi and 0x100) == 0: -1
  else: ((hi and 0xFF) shl 16) or (p.rec(H_PARAMS, H_PARAMS_OFF, PARAM_WORDS, i, 10) and 0xFFFF)

proc param_state*(p: Program, i: int): int = p.rec(H_PARAMS, H_PARAMS_OFF, PARAM_WORDS, i, 11)
  ## Param i's knob memory (-1: none): the two are one value (`Runtime.knob_set`).

proc count*(p: Program, h: int): int {.inline.} = p.hdr(h) + p.shdr(h)
  ## A table's entries (`H_STATES`, ...), both sections'.

# --- the controllers block: controllers beside the pedal, their dials (CONTROLLERS.md) ---

proc controller_count*(p: Program): int =
  let o = p.hdr(H_CONTROLLERS)
  if o <= 0: 0 else: p.w(o)
proc controller_dialect*(p: Program, k: int): int = p.w(p.hdr(H_CONTROLLERS) + 1 + CONTROLLER_WORDS * k)
  ## Its dialect (`controllers.Dialect`).
proc controller_channel*(p: Program, k: int): int = p.w(p.hdr(H_CONTROLLERS) + 2 + CONTROLLER_WORDS * k)
proc controller_encoding*(p: Program, k: int): int = p.w(p.hdr(H_CONTROLLERS) + 3 + CONTROLLER_WORDS * k)
  ## How its dials send a turn (`controllers.Encoding`).
proc controller_page_state*(p: Program, k: int): int = p.w(p.hdr(H_CONTROLLERS) + 4 + CONTROLLER_WORDS * k)
  ## The memory that's its page (CONTROLLERS.md, "Pages": each controller its own); -1: one page.
proc controller_page_name*(p: Program, k, i: int): int =
  ## Its page i's name (string index), by the page memory's value.
  p.w(p.hdr(H_CONTROLLERS) + p.w(p.hdr(H_CONTROLLERS) + 5 + CONTROLLER_WORDS * k) + i)
proc controller_name_at*(p: Program, k: int): int = p.w(p.hdr(H_CONTROLLERS) + 6 + CONTROLLER_WORDS * k)
  ## Its name (string index, -1: none): its gear's, as the rig names it (`controller_name`).
proc dials_at(p: Program): int = p.hdr(H_CONTROLLERS) + 1 + CONTROLLER_WORDS * p.controller_count
proc dial_count*(p: Program): int =
  if p.hdr(H_CONTROLLERS) <= 0: 0 else: p.w(p.dials_at)
proc dial_kind*(p: Program, d: int): DialKind = DialKind(p.w(p.dials_at + 1 + DIAL_WORDS * d).clamp(0, 2))
proc dial_fader*(p: Program, d: int): bool = p.dial_kind(d) == DK_FADER
  ## A fader (soft takeover), not a dial (an endless knob).
proc dial_controller*(p: Program, d: int): int = p.w(p.dials_at + 2 + DIAL_WORDS * d)
proc dial_cc*(p: Program, d: int): int = p.w(p.dials_at + 3 + DIAL_WORDS * d)
proc dial_param*(p: Program, d: int): int = p.w(p.dials_at + 4 + DIAL_WORDS * d)
  ## The first param (knob) it turns, the one that leads (-1: none)...
proc dial_params*(p: Program, d: int): int = p.w(p.dials_at + 5 + DIAL_WORDS * d)
  ## ...and how many.
proc dial_same*(p: Program, d: int): int = p.w(p.dials_at + 6 + DIAL_WORDS * d)
  ## What it mirrors (`same_word`: an expression jack, the encoder, another dial); -1: nothing.
proc dial_push_cc*(p: Program, d: int): int = p.w(p.dials_at + 7 + DIAL_WORDS * d)
  ## An encoder's push's CC (127 pushed, 0 let go); -1: none.
proc dial_name*(p: Program, d: int): int = p.w(p.dials_at + 8 + DIAL_WORDS * d)
  ## The knob the jack it's the same as turns first, named as the pedal's knob screen
  ## does (string index; -1: none).
proc dial_page*(p: Program, d: int): int = p.w(p.dials_at + 9 + DIAL_WORDS * d)
  ## The page it's on (0-based: its controller's page memory's option), -1: every
  ## page. Its CC turns the knobs of the one on the page its controller is on.

# --- the status block: the page, groups that show, knob names ----------------------

proc status_at(p: Program, k: int): int {.inline.} =
  let o = p.hdr(H_STATUS_OFF)
  if o <= 0: (if k == 0: -1 else: 0) else: p.w(o + k)

proc page_state*(p: Program): int = p.status_at(0)
  ## The memory that is the page (-1: one page).
proc page_count*(p: Program): int = (if p.hdr(H_STATUS_OFF) <= 0: 0 else: p.status_at(1))
proc page_name*(p: Program, i: int): int = p.status_at(2 + i)
  ## Page i's name (string index).
proc shown_base(p: Program): int = 2 + p.page_count
proc shown_count*(p: Program): int =
  if p.hdr(H_STATUS_OFF) <= 0: 0 else: p.status_at(p.shown_base)
proc shown_name*(p: Program, g: int): int = p.status_at(p.shown_base + 1 + 2 * g)
proc shown_expr*(p: Program, g: int): int = p.status_at(p.shown_base + 2 + 2 * g)
proc knob_base(p: Program): int = p.shown_base + 1 + 2 * p.shown_count
proc knob_count*(p: Program): int =
  if p.hdr(H_STATUS_OFF) <= 0: 0 else: p.status_at(p.knob_base)
proc knob_channel*(p: Program, k: int): int = p.status_at(p.knob_base + 1 + 3 * k)
proc knob_cc*(p: Program, k: int): int = p.status_at(p.knob_base + 2 + 3 * k)
proc knob_name*(p: Program, k: int): int = p.status_at(p.knob_base + 3 + 3 * k)

# --- the applies block: each group's steps, by its id ------------------------------

proc apply_count*(p: Program): int =
  let o = p.hdr(H_APPLIES)
  if o <= 0: 0 else: p.w(o)
proc apply_id*(p: Program, k: int): int = p.w(p.hdr(H_APPLIES) + 1 + 2 * k)
  ## Group k's id (string index).
proc apply_code*(p: Program, k: int): int = p.w(p.hdr(H_APPLIES) + 2 + 2 * k)
  ## The steps that apply group k (-1: none).

proc source_hash*(p: Program): uint32 =
  ## The advanced source this program was compiled from (its FNV-1a).
  uint32(p.hdr(H_SRC_HASH_LO) and 0xFFFF) or (uint32(p.hdr(H_SRC_HASH_HI) and 0xFFFF) shl 16)

proc bridge_mask*(p: Program): uint32 = uint32(p.hdr(H_BRIDGE) and 0xFFFF)

const FNV_BASIS* = 2166136261'u32  ## FNV-1a's starting value

proc fnv_add*(h: var uint32, data: open_array[char]) =
  ## Hash more bytes into an FNV-1a `h` (from `FNV_BASIS`): the same as
  ## `fnv1a` over everything added, in order, without joining it first.
  ## (The multiply by the FNV prime, 2^24 + 403, is written as shifts and adds:
  ## the browser's numbers can't hold the full product.)
  for ch in data:
    let x = h xor uint32(ord(ch))
    h = x + (x shl 1) + (x shl 4) + (x shl 7) + (x shl 8) + (x shl 24)

proc fnv1a*(data: open_array[char]): uint32 =
  ## FNV-1a, 32-bit: the advanced source's fingerprint.
  result = FNV_BASIS
  result.fnv_add(data)
proc code_len*(p: Program): int {.inline.} = p.hdr(H_CODE_LEN) + p.shdr(H_CODE_LEN)
  ## Both sections' code: the pedal's goes on from the editor's.
proc code*(p: Program, pc: int): int {.inline.} =
  let n = p.hdr(H_CODE_LEN)
  if pc < n: p.w(p.hdr(H_CODE_OFF) + pc) else: p.sw(p.shdr(H_CODE_OFF) + pc - n)

# --- strings -------------------------------------------------------------------

proc string_count*(p: Program): int =
  ## Both sections' strings (the pedal's numbered on from the editor's).
  (if p.words > 0: p.w(p.hdr(H_STRINGS_OFF)) else: 0) + (if p.std_words > 0: p.sw(p.shdr(H_STRINGS_OFF)) else: 0)

proc str*(p: Program, idx: int): string =
  ## String `idx` of the table ("" if out of range).
  if idx < 0 or idx >= p.string_count: return ""
  let na = if p.words > 0: p.w(p.hdr(H_STRINGS_OFF)) else: 0
  template read(rd, start, k: untyped) =
    var at = start + 1
    for _ in 0 ..< k:
      at += 1 + (rd(at) + 1) div 2
    let n = rd(at)
    result = new_string(n)
    for j in 0 ..< n:
      let word = uint16(rd(at + 1 + j div 2))
      result[j] = char(if j mod 2 == 0: word and 0xFF else: word shr 8)
  template ra(i: int): int = p.w(i)
  template rb(i: int): int = p.sw(i)
  if idx < na: read(ra, p.hdr(H_STRINGS_OFF), idx)
  else: read(rb, p.shdr(H_STRINGS_OFF), idx - na)

# --- the pedal's section: its page, its switches ------------------------------------


proc controller_name*(p: Program, k: int): string = p.str(p.controller_name_at(k))
  ## Controller k's name: its gear's, as the rig names it ("": none).
proc std_page_state*(p: Program): int =
  ## The memory that's the pedal's page, its config's (-1: none: one page, or
  ## the editor's own pages only).
  let o = p.shdr(H_STATUS_OFF)
  if o <= 0: -1 else: p.sw(o)
proc std_page_count*(p: Program): int =
  let o = p.shdr(H_STATUS_OFF)
  if o <= 0: 0 else: p.sw(o + 1)
proc std_page_name*(p: Program, i: int): int =
  ## Page i's name (string index).
  p.sw(p.shdr(H_STATUS_OFF) + 2 + i)

proc std_switches*(p: Program): int =
  ## The standard switches the pedal's section runs (its switches block, by
  ## switch: `H_SWITCHES`; 0: none).
  let o = p.shdr(H_SWITCHES)
  if o <= 0: 0 else: p.sw(o)
proc std_field(p: Program, i, k: int): int =
  if i < 0 or i >= p.std_switches: -1 else: p.sw(p.shdr(H_SWITCHES) + 1 + STD_SWITCH_WORDS * i + k)
proc std_control*(p: Program, i: int): int = p.std_field(i, 0)
  ## Switch i's (0-based) control in the pedal's section (-1: none, the editor's).
proc std_on*(p: Program, i: int): int = p.std_field(i, 1)
  ## ...the expression that's 1 while it's on (on the page showing; -1: never on).
proc std_set*(p: Program, i: int, on: bool): int = p.std_field(i, if on: 2 else: 3)
  ## ...the code that puts it on or off as pressing it does (-1: it isn't either).

# --- the program's working memory -----------------------------------------------

const
  STATE_RAM = 4          ## a memory's value (int32)
  PARAM_RAM = 2          ## a param's (int16)
  TIMER_RAM* = 16        ## a timer (`runtime.Timer`: when it's due, its order, its code)
  LIST_RAM = 8           ## each of those lists' own (the heap's header)
  WORKING_MEMORY_MAX* = 8 * 1024
    ## The most working memory a program may need on the pedal (`working_memory`):
    ## the editor refuses a rig needing more (web/editor/app/check.nim), and the
    ## pedal such a program (`verify`), rather than run out of heap. Chosen by
    ## sim/upload_heap_selftest.mjs (FIRMWARE-CHANGES 76), which keeps 16 KB of
    ## the pedal's 140.2 KB free (so 124.2 KB at most), when a v0.2 snapshot of 8
    ## slots could need all of it. Snapshots are gone (format 16), and no rig
    ## the editor takes comes near it now: its program and its source (in the
    ## config) fill their 16 KB first. The most found is about 2.3 KB (141
    ## timers, whose source fills the config); the most memories (116, each
    ## with the one a group's `store` keeps) about 1 KB; the examples 52-204
    ## bytes. So it bounds only a v0.2 tree sent by `rulesc` (about 2000
    ## memories, or 500 timers), which, replaced live, has the old program's
    ## working memory, what's kept of it (`Runtime.keep`: 16 bytes a memory, so
    ## 32 KB at most) and the new one's: about 48 KB, far under the 124.2. Kept
    ## at 8 KB: a lower one would save nothing (it's a bound, not an allocation).

proc working_memory*(p: Program): int =
  ## The RAM `Runtime.init` gives the program, in bytes, as the pedal
  ## (32-bit) holds it: each memory's value, each param's, each timer, and
  ## those three lists' own. From the header alone, so it's known before
  ## anything's allocated.
  STATE_RAM * max(0, p.count(H_STATES)) + PARAM_RAM * max(0, p.count(H_PARAMS)) +
    TIMER_RAM * max(0, p.count(H_TIMERS)) + 3 * LIST_RAM

# --- verification ------------------------------------------------------------

proc op_len(p: Program, pc: int): int =
  ## Words the instruction at pc occupies (0: not a valid opcode).
  let o = p.code(pc)
  if o < 0 or o > ord(high(Op)): return 0
  let op = Op(o)
  if op == OP_MAP: 2 + max(0, p.code(pc + 1))
  elif op == OP_MAP_WIDE: 2 + 2 * max(0, p.code(pc + 1))
  elif op == OP_CASE: 3 + max(0, p.code(pc + 2))
  else: 1 + OP_OPERANDS[op]

proc section_ok(rd: proc (i: int): int, words: int, std: bool): string =
  ## One section's header and table bounds (its words: `rd`, `words`).
  if words < HEADER_WORDS: return "too short"
  if rd(H_MAGIC) != MAGIC: return "bad magic"
  if rd(H_VERSION) != FORMAT_VERSION: return "unsupported version"
  if rd(H_WORDS) != words: return "length mismatch"
  if rd(H_CONTROLS) > MAX_CONTROLS: return "too many controls"
  if rd(H_TIMERS) < 0: return "bad counts"
  let code_off = rd(H_CODE_OFF)
  if code_off < HEADER_WORDS or rd(H_CODE_LEN) < 0 or code_off + rd(H_CODE_LEN) > words: return "code out of range"
  for (h, h_off, size) in [(H_STATES, H_STATES_OFF, STATE_WORDS),
                           (H_BINDINGS, H_BINDINGS_OFF, BINDING_WORDS),
                           (H_GROUPS, H_GROUPS_OFF, GROUP_WORDS),
                           (H_SCENES, H_SCENES_OFF, SCENE_WORDS),
                           (H_CONTROLS, H_CONTROLS_OFF, CONTROL_WORDS),
                           (H_INBOUND, H_INBOUND_OFF, INBOUND_WORDS),
                           (H_PARAMS, H_PARAMS_OFF, PARAM_WORDS)]:
    let n = rd(h)
    if n < 0 or (n > 0 and (rd(h_off) < HEADER_WORDS or rd(h_off) + n * size > words)):
      return "table out of range"
  if std:
    # The pedal's section: memories, controls, inbound, code, strings, its page
    # and its switches; nothing that points into lists of its own.
    for h in [H_BINDINGS, H_GROUPS, H_SCENES, H_TIMERS, H_PARAMS, H_CHOSEN, H_APPLIES, H_CONTROLLERS]:
      if rd(h) != 0: return "standard section has " & $h
  let so = rd(H_STRINGS_OFF)
  if so < HEADER_WORDS or so >= words: return "strings offset"
  var at = so + 1
  for _ in 0 ..< rd(so):
    if at >= words: return "strings range"
    let n = rd(at)
    if n < 0: return "string length"
    at += 1 + (n + 1) div 2
  if at > words: return "strings range"
  ""

proc verify*(p: Program): string =
  ## "" if the program is safe to run, else the first problem found. Checks
  ## the header, every table index, and that every jump and code offset lands
  ## on an instruction ahead of it. Both sections, as one.
  if p.words == 0 and p.std_words == 0: return "too short"
  if p.words > 0:
    let e = section_ok(proc (i: int): int = p.w(i), p.words, false)
    if e != "": return e
  if p.std_words > 0:
    let e = section_ok(proc (i: int): int = p.sw(i), p.std_words, true)
    if e != "": return "standard section: " & e
  if p.count(H_CONTROLS) > MAX_ALL_CONTROLS: return "too many controls"
  if p.working_memory > WORKING_MEMORY_MAX: return "needs too much memory"
  let code_len = p.code_len
  # Instruction boundaries, then operands.
  var starts = new_seq[bool](code_len + 1)
  var pc = 0
  while pc < code_len:
    let n = p.op_len(pc)
    if n == 0 or pc + n > code_len: return "bad instruction at " & $pc
    starts[pc] = true
    pc += n
  let ns = p.count(H_STATES)
  let nc = p.count(H_CONTROLS)
  let nt = p.count(H_TIMERS)
  let nb = p.count(H_BINDINGS)
  let ng = p.count(H_GROUPS)
  proc entry_ok(off: int): bool = off == -1 or (off >= 0 and off < code_len and starts[off])
  pc = 0
  while pc < code_len:
    let op = Op(p.code(pc))
    let a = p.code(pc + 1)
    case op
    of OP_GET, OP_SET, OP_TOGGLE, OP_CYCLE, OP_STR_ENUM, OP_CHOOSE, OP_CHOOSE_STEP:
      if a < 0 or a >= ns: return "state index at " & $pc
    of OP_FOLLOW:
      if a < 0 or a >= ns: return "state index at " & $pc
    of OP_CALL:
      if a < 0 or a >= code_len or not starts[a]: return "call at " & $pc
    of OP_CASE:
      if a < 0 or a >= ns or p.code(pc + 2) < 0: return "case at " & $pc
      for k in 0 ..< p.code(pc + 2):
        let t = p.code(pc + 3 + k)
        if t <= pc or t > code_len or (t < code_len and not starts[t]): return "case target at " & $pc
    of OP_CTL_DOWN, OP_CTL_HELD:
      if a < 0 or a >= nc: return "control index at " & $pc
    of OP_TIMER, OP_CANCEL:
      if a < 0 or a >= nt: return "timer index at " & $pc
    of OP_EFFECT:
      if a < 0 or a >= nb: return "binding index at " & $pc
    of OP_SELECT:
      if a < 0 or a >= ng: return "group index at " & $pc
    of OP_INPUT:
      if a < 0 or a > ord(high(RuleInput)): return "input kind at " & $pc
    of OP_PEDAL:
      if a < 0 or a > ord(high(PedalValue)): return "pedal value at " & $pc
    of OP_TRANSPORT:
      if a notin 0xFA .. 0xFC: return "real-time message at " & $pc
    of OP_SW_ON, OP_SW_VALUE, OP_SET_SW_ON, OP_SET_SW_VALUE:
      if a < 0 or a >= MAX_BRIDGED: return "switch index at " & $pc
    of OP_JZ, OP_JMP:
      if a <= pc or a > code_len or (a < code_len and not starts[a]):
        return "jump at " & $pc
    of OP_AFTER:
      if a < 0 or a >= nt: return "timer index at " & $pc
      if not entry_ok(p.code(pc + 4)) or p.code(pc + 4) == -1: return "timer code at " & $pc
    of OP_AND, OP_OR, OP_CONCAT:
      if a < 0 or a > MAX_STACK: return "arity at " & $pc
    of OP_MAP, OP_MAP_WIDE:
      if a < 0: return "map size at " & $pc
    else: discard
    pc += p.op_len(pc)
  for c in 0 ..< nc:
    let kind = p.rec(H_CONTROLS, H_CONTROLS_OFF, CONTROL_WORDS, c, 0)
    if kind < 0 or kind > ord(high(ControlKind)): return "control kind"
    for k in 0 ..< 4:
      if not entry_ok(p.ctl_handler(c, k)): return "handler offset"
    for e in [p.ctl_color(c), p.ctl_label(c), p.ctl_blink(c)]:
      if not entry_ok(e): return "expr offset"
    if p.ctl_params(c) > 0 and p.ctl_first_param(c) + p.ctl_params(c) > p.count(H_PARAMS):
      return "params range"
    if ControlKind(kind) == CK_PAD and p.ctl_controller(c) >= p.controller_count: return "pad controller"
    let sw = p.ctl_same(c)
    if sw != -1:
      if sw < 0 or sw >= 0x1000: return "control same"
      if same_dial(sw) >= 0:
        if ControlKind(kind) notin {CK_EXPRESSION, CK_ENCODER}: return "control same"   # (the dial: below)
      elif same_kind(sw) == CK_PAD and (same_index(sw) >= nc or same_index(sw) == c or
                                        p.ctl_kind(same_index(sw)) != CK_PAD or
                                        p.ctl_same(same_index(sw)) != -1): return "control same"
  for i in 0 ..< p.count(H_PARAMS):
    if p.param_state(i) < -1 or p.param_state(i) >= ns: return "param state"
  if p.hdr(H_CONTROLLERS) != 0:
    let o = p.hdr(H_CONTROLLERS)
    if o < HEADER_WORDS or o >= p.words: return "controllers out of range"
    let n = p.controller_count
    if n < 0 or n > MAX_CONTROLLERS or o + 1 + n * CONTROLLER_WORDS >= p.words: return "controllers out of range"
    let m = p.dial_count
    if m < 0 or m > MAX_DIALS or p.dials_at + 1 + m * DIAL_WORDS > p.words: return "dials out of range"
    for k in 0 ..< n:
      let ps = p.controller_page_state(k)
      if ps < -1 or ps >= p.count(H_STATES): return "controller page"
      if ps >= 0:
        let at = p.w(o + 5 + CONTROLLER_WORDS * k)
        if p.state_type(ps) != ST_ENUM or at < 1 or o + at + p.state_max(ps) >= p.words: return "controller page"
        for i in 0 .. p.state_max(ps):
          if p.controller_page_name(k, i) notin 0 ..< p.string_count: return "controller page name"
      if p.controller_name_at(k) notin -1 ..< p.string_count: return "controller name"
    for d in 0 ..< m:
      if p.dial_controller(d) < 0 or p.dial_controller(d) >= n: return "dial controller"
      if p.dial_params(d) < 0 or (p.dial_params(d) > 0 and (p.dial_param(d) < 0 or
         p.dial_param(d) + p.dial_params(d) > p.count(H_PARAMS))): return "dial param"
      let ps = p.controller_page_state(p.dial_controller(d))
      if p.dial_page(d) < -1 or (p.dial_page(d) >= 0 and (ps < 0 or p.dial_page(d) > p.state_max(ps))): return "dial page"
      let sw = p.dial_same(d)
      if sw != -1 and (sw < 0 or sw >= 0x2000 or (same_follows(sw) and same_dial(sw) < 0) or (same_dial(sw) < 0 and same_kind(sw) notin {CK_EXPRESSION, CK_ENCODER}) or
                       (same_dial(sw) >= 0 and (same_dial(sw) >= m or same_dial(sw) == d or
                                                p.dial_same(same_dial(sw)) != -1))): return "dial same"
  for c in 0 ..< nc:                       # a control mirroring a dial: one there, its own
    let d = same_dial(p.ctl_same(c))
    if d >= 0 and (d >= p.dial_count or p.dial_same(d) != -1): return "control same"
  for i in 0 ..< p.count(H_INBOUND):
    if not entry_ok(p.in_code(i)) or p.in_code(i) == -1: return "inbound offset"
    if p.in_control(i) < -1 or p.in_control(i) >= nc: return "inbound control"
    let ev = p.rec(H_INBOUND, H_INBOUND_OFF, INBOUND_WORDS, i, 0)
    if ev < 0 or ev > ord(high(InboundEvent)): return "inbound event"
  for s in 0 ..< ns:
    let m = p.state_mirror(s)
    if m < -1 or m >= nb: return "mirror index"
  for b in 0 ..< nb:
    let s = p.bind_state(b)
    if s < -1 or s >= ns: return "binding state"
    if not entry_ok(p.bind_on_code(b)) or not entry_ok(p.bind_off_code(b)): return "binding code"
  if not entry_ok(p.hdr(H_START)): return "start offset"
  if not entry_ok(p.hdr(H_TOUCHED)): return "touched offset"
  if not entry_ok(p.hdr(H_POWER)): return "power offset"
  if not entry_ok(p.hdr(H_TUNER)): return "tuner offset"
  if not entry_ok(p.hdr(H_RESYNC)): return "resync offset"
  for g in 0 ..< ng:
    let s = p.group_state(g)
    if s < 0 or s >= ns: return "group state"
    let m = p.group_members(g)
    if m != -1:
      let n = p.state_max(s) + 1
      if m < HEADER_WORDS or m + n > p.words: return "group members"
      for k in 0 ..< n:
        let b = p.w(m + k)
        if b < -1 or b >= nb: return "group member binding"
    let l = p.group_scenes(g)
    if l != -1:
      # A scenes group: its choice is one of its scenes, which it can't pick in.
      if m != -1: return "group members and scenes"
      let n = p.state_max(s) + 1
      if l < HEADER_WORDS or l + n > p.words: return "group scenes"
      for k in 0 ..< n:
        let sc = p.w(l + k)
        if sc < 0 or sc >= p.count(H_SCENES): return "group scene"
        if p.scene_group(sc) != g or p.scene_value(sc) != k: return "group scene owner"
  for sc in 0 ..< p.count(H_SCENES):
    let e = p.scene_effects(sc)
    if p.scene_effect_count(sc) > 0:
      if e < HEADER_WORDS or e + 2 * p.scene_effect_count(sc) > p.words: return "scene effects"
      for k in 0 ..< p.scene_effect_count(sc):
        let b = p.w(e + 2 * k)
        if b < 0 or b >= nb: return "scene effect binding"
        if p.w(e + 2 * k + 1) notin [0, 1]: return "scene effect on"
    let sg = p.scene_group(sc)
    if sg < -1 or sg >= ng: return "scene group"
    if sg >= 0 and (p.scene_value(sc) < 0 or p.scene_value(sc) > p.state_max(p.group_state(sg))):
      return "scene value"
    let pk = p.scene_picks(sc)
    if p.scene_pick_count(sc) > 0:
      if pk < HEADER_WORDS or pk + 2 * p.scene_pick_count(sc) > p.words: return "scene picks"
      for k in 0 ..< p.scene_pick_count(sc):
        let g = p.w(pk + 2 * k)
        if g < 0 or g >= ng: return "scene pick group"
        if p.group_scenes(g) != -1: return "scene picks a scene"
        let v = p.w(pk + 2 * k + 1)
        if v < 0 or v > p.state_max(p.group_state(g)): return "scene pick value"
  for s in 0 ..< ns:
    if p.state_id(s) < 0 or p.state_id(s) >= p.string_count: return "state id"
  let st = p.hdr(H_STATUS_OFF)
  if st != 0:
    if st < HEADER_WORDS or st + 3 > p.words: return "status offset"
    let ps = p.page_state
    if ps < -1 or ps >= ns: return "page state"
    let np = p.page_count
    if np < 0 or (ps >= 0 and p.state_type(ps) != ST_ENUM) or
       (ps >= 0 and np != p.state_max(ps) + 1) or (ps < 0 and np != 0): return "page count"
    if st + p.shown_base + 1 > p.words: return "status range"
    for i in 0 ..< np:
      if p.page_name(i) < 0 or p.page_name(i) >= p.string_count: return "page name"
    let ng = p.shown_count
    if ng < 0 or ng > 255 or st + p.knob_base + 1 > p.words: return "shown groups"
    for g in 0 ..< ng:
      if p.shown_name(g) < 0 or p.shown_name(g) >= p.string_count: return "shown group name"
      if not entry_ok(p.shown_expr(g)) or p.shown_expr(g) == -1: return "shown group expr"
    let nk = p.knob_count
    if nk < 0 or nk > 1024 or st + p.knob_base + 1 + 3 * nk > p.words: return "knob names"
    for k in 0 ..< nk:
      if p.knob_channel(k) notin 1 .. 16 or p.knob_cc(k) notin 0 .. 127: return "knob message"
      if p.knob_name(k) < 0 or p.knob_name(k) >= p.string_count: return "knob name"
  let cb = p.hdr(H_CHOSEN)
  if cb != 0:
    if cb < HEADER_WORDS or cb + 1 > p.words: return "chosen offset"
    let n = p.chosen_count
    if n < 0 or cb + 1 + 2 * n > p.words: return "chosen range"
    for k in 0 ..< n:
      let s = p.chosen_state(k)
      if s < 0 or s >= ns or p.state_type(s) != ST_ENUM: return "chosen state"
      let t = p.chosen_table(k)
      if t < HEADER_WORDS or t + p.state_max(s) + 1 > p.words: return "chosen table"
      for v in 0 .. p.state_max(s):
        if not entry_ok(p.w(t + v)): return "chosen code"
  let ap = p.hdr(H_APPLIES)
  if ap != 0:
    if ap < HEADER_WORDS or ap + 1 > p.words: return "applies offset"
    let n = p.apply_count
    if n < 0 or ap + 1 + 2 * n > p.words: return "applies range"
    for k in 0 ..< n:
      if p.apply_id(k) < 0 or p.apply_id(k) >= p.string_count: return "apply id"
      if not entry_ok(p.apply_code(k)): return "apply code"
  if p.std_words > 0:
    # The pedal's section: its page, its switches, its resync steps.
    if not entry_ok(p.shdr(H_RESYNC)): return "standard resync offset"
    let so = p.shdr(H_STATUS_OFF)
    if so != 0:
      if so < HEADER_WORDS or so + 2 > p.std_words: return "standard status offset"
      let ps = p.std_page_state
      let np = p.std_page_count
      if ps < 0 or ps >= ns or p.state_type(ps) != ST_ENUM or np != p.state_max(ps) + 1 or
         so + 2 + np > p.std_words: return "standard page"
      for i in 0 ..< np:
        if p.std_page_name(i) notin 0 ..< p.string_count: return "standard page name"
    let sb = p.shdr(H_SWITCHES)
    if sb != 0:
      if sb < HEADER_WORDS or sb + 1 > p.std_words or
         sb + 1 + STD_SWITCH_WORDS * p.sw(sb) > p.std_words or p.sw(sb) > MAX_BRIDGED: return "standard switches"
      for i in 0 ..< p.std_switches:
        let c = p.std_control(i)
        if c != -1 and (c < 0 or c >= nc or p.ctl_kind(c) != CK_SWITCH): return "standard switch control"
        for e in [p.std_on(i), p.std_set(i, true), p.std_set(i, false)]:
          if not entry_ok(e): return "standard switch code"
    for c in p.hdr(H_CONTROLS) ..< nc:
      if p.ctl_params(c) != 0: return "standard control params"
  ""
