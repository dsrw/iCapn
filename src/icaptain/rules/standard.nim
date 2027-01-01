## The pedal's own section of the rules program: its standard controls (the
## config's records, what its menus edit) compiled on the pedal, so every
## control runs in the program (UNIFIED-CONFIG.md, "Standard controls").
##
## A small compiler: it takes only what a record can say (a switch's mode, CC,
## values, extra message, feedback, colors, label, group and page; the
## encoder's, its push's and each jack's), and writes the program the editor's
## compiler would for the same controls (`v1`'s lowering of a document's
## records; `tests/test_both_ways.nim` holds the two to the same MIDI, lights
## and page, step by step). It runs after the editor's section (`program`:
## its memories, controls, code and strings numbered on from that one's), and
## is made again whenever the config or the editor's program changes. No JSON,
## nothing big: it runs on the pedal.

import ./program
import ../models/[config, controls, palette, midi]
from ../pad import pad_note

const
  STD_HOLD_MS = 1000       ## (the section has no holds: the editor's hold time is the rig's)
  ID_MARK = "~"            ## the start of every memory id here (the editor's never start so)

type
  Builder = object
    base_states, base_ctls, base_code, base_strings: int   ## the editor's section's
    states: seq[array[STATE_WORDS, int]]
    ctls: seq[array[CONTROL_WORDS, int]]
    inbound: seq[array[INBOUND_WORDS, int]]
    code: seq[int16]       ## (16-bit, as the section has them: it's the biggest list here)
    strings: seq[string]
    page: int              ## the page memory (-1: one page)
    pages: int
    on_mem: seq[seq[int]]  ## per page, per switch: the memory that's it on (-1: none)
    pad_mem: seq[seq[int]] ## per page, per switch: the color its host last sent it (-1: not a pad)
    down_mem: seq[int]     ## per paged switch: the page its press went to (-1: none)
    sends: seq[seq[int]]   ## per page, per switch: the code sending what it is now (on or off), a
                           ## subroutine (`OP_CALL`) its press, group, resync and the editor's steps call

proc str(b: var Builder, s: string): int =
  ## A string's index (one string table for both sections: this one's go on).
  for k, x in b.strings:
    if x == s: return b.base_strings + k
  b.strings.add s
  b.base_strings + b.strings.len - 1

proc names(b: var Builder, xs: open_array[string]): int =
  ## An enum's option names, consecutive (never shared).
  result = b.base_strings + b.strings.len
  for x in xs: b.strings.add x

proc memory(b: var Builder, id: string, ty: StateType, lo, hi, start: int, names = -1): int =
  b.states.add [ord(ty), lo, hi, start, names, -1, b.str(ID_MARK & id)]
  b.base_states + b.states.len - 1

proc here(b: Builder): int = b.base_code + b.code.len
  ## The next instruction's offset (both sections' code is one).

proc op(b: var Builder, o: Op, xs: varargs[int]) =
  b.code.add int16(ord(o))
  for x in xs: b.code.add cast[int16](uint16(x and 0xFFFF))

proc jump(b: var Builder, o: Op): int =
  ## A forward jump, its target to come (`land`).
  b.op(o, 0)
  b.code.len - 1

proc land(b: var Builder, at: int) = b.code[at] = int16(b.here)

proc wide(b: var Builder, v: int) = b.op(OP_PUSH_WIDE, (v shr 16) and 0xFFFF, v and 0xFFFF)

proc hex(x: uint32): string =
  const DIGITS = "0123456789abcdef"
  for k in countdown(7, 0): result.add DIGITS[int((x shr (4 * k)) and 15)]

proc sig(xs: open_array[int]): string =
  ## What a control sends, as its memories' ids carry it: kept across a change
  ## (the menus, an upload, a restart) only onto one sending the same.
  var h = FNV_BASIS
  for x in xs:
    let v = cast[uint32](int32(x))
    h.fnv_add([char(v and 0xFF), char((v shr 8) and 0xFF), char((v shr 16) and 0xFF), char(v shr 24)])
  hex(h)

proc switch_sig(s: Switch): string =
  sig([ord(s.send_mode), s.channel, int(s.cc), ord(s.cc_enabled), int(s.on_value),
       int(s.off_value), s.pad.linear, ord(s.paged)])

proc word(ch: int): int = channel_word(ch.clamp(1, 16), OUT_BOTH)

# --- what a record sends ----------------------------------------------------------

proc send_msg(b: var Builder, m: MidiMsg) =
  case m.kind
  of MIDI_CC:
    b.op(OP_PUSH, int(m.data2)); b.op(OP_SEND_CC, word(m.channel), int(m.data1))
  of MIDI_PROGRAM_CHANGE: b.op(OP_SEND_PC, word(m.channel), int(m.data1), -1, -1)
  of MIDI_NOTE_ON:
    b.op(OP_PUSH, int(m.data2)); b.op(OP_SEND_NOTE, word(m.channel), int(m.data1))
  of MIDI_NOTE_OFF:
    b.op(OP_PUSH, 0); b.op(OP_SEND_NOTE, word(m.channel), int(m.data1))
  of MIDI_REALTIME: b.op(OP_TRANSPORT, int(m.data1))

proc send_record(b: var Builder, s: Switch, on: bool) =
  ## Its CC (if it sends one) at its on or off value, then its extra message.
  if s.cc_enabled:
    b.op(OP_PUSH, int(if on: s.on_value else: s.off_value))
    b.op(OP_SEND_CC, word(s.channel), int(s.cc))
  for m in (if on: s.on_messages else: s.off_messages): b.send_msg(m)

proc turns(s: Switch): bool = s.send_mode in {SEND_TOGGLE, SEND_MOMENTARY}

proc send_now(b: var Builder, k, i: int) =
  ## Call record (k, i)'s messages for what it is now.
  b.op(OP_CALL, b.sends[k][i])

proc others_off(b: var Builder, cfg: Config, me: int, g: int) =
  ## Memory `me` just went on: the others in group g (on any page) that are
  ## on go off, each sending its off, before its own on goes.
  if g <= 0: return
  for p in 0 ..< b.pages:
    for j in 0 ..< cfg.switches.len:
      let m = b.on_mem[p][j]
      if m < 0 or m == me: continue
      if p > 0 and b.on_mem[0][j] == m: continue      # (the same on every page: once)
      let s = cfg.on_page(p, j)
      if s.group != g or not s.turns: continue
      b.op(OP_GET, m)
      let skip = b.jump(OP_JZ)
      b.op(OP_PUSH, 0); b.op(OP_SET, m)
      b.send_now(p, j)
      b.land(skip)

# --- per page --------------------------------------------------------------------

template by_page(b: var Builder, paged: bool, page_mem: int, expr: bool, body: untyped) =
  ## `body` for each page (`k`), the one the page memory says running (`OP_CASE`:
  ## page 0's right after it, so a page out of range is page 0); one page (or not
  ## paged): page 0's. An expression's ends at a return (the last's, the caller's);
  ## a page whose body is empty goes straight to the end.
  if not paged:
    let k {.inject.} = 0
    body
  else:
    b.op(OP_CASE, page_mem, b.pages)
    let table = b.code.len
    for _ in 0 ..< b.pages: b.code.add 0'i16
    var ends: seq[int]
    var empty: seq[int]
    for kk in 0 ..< b.pages:
      let k {.inject.} = kk
      let start = b.code.len
      b.code[table + kk] = int16(b.here)
      body
      if b.code.len == start and not expr: empty.add kk
      elif kk < b.pages - 1:
        if expr: b.op(OP_RET) else: ends.add b.jump(OP_JMP)
    for e in ends: b.land(e)
    for kk in empty: b.code[table + kk] = int16(b.here)

proc paged(cfg: Config, i: int): bool = cfg.paged_rig and cfg.switches[i].paged

# --- a switch ---------------------------------------------------------------------

proc press(b: var Builder, cfg: Config, k, i: int) =
  let s = cfg.on_page(k, i)
  let m = b.on_mem[k][i]
  case s.send_mode
  of SEND_TOGGLE:
    b.op(OP_TOGGLE, m)
    if s.group > 0:                          # (on now: its group's others off first)
      b.op(OP_GET, m)
      let off = b.jump(OP_JZ)
      b.others_off(cfg, m, s.group)
      b.land(off)
    b.send_now(k, i)
  of SEND_MOMENTARY:
    b.op(OP_PUSH, 1); b.op(OP_SET, m)
    b.others_off(cfg, m, s.group)
    b.send_now(k, i)
  of SEND_PAD:
    b.op(OP_GET, m)
    let skip = b.jump(OP_JZ)
    let done = b.jump(OP_JMP)
    b.land(skip)
    b.op(OP_PUSH, 1); b.op(OP_SET, m)
    b.op(OP_PUSH, 127); b.op(OP_SEND_NOTE, word(s.channel), pad_note(s.pad))
    b.land(done)
  of SEND_NEXT_PAGE, SEND_PREV_PAGE:
    if b.page >= 0 and b.pages >= 2:
      b.op(OP_CHOOSE_STEP, b.page, if s.send_mode == SEND_NEXT_PAGE: 1 else: -1)
  of SEND_GO_PAGE:
    if b.page >= 0 and s.to_page in 0 ..< b.pages:
      b.op(OP_PUSH, s.to_page); b.op(OP_SET, b.page)
  of SEND_TUNER:
    b.op(OP_PEDAL, ord(PV_TUNER)); b.op(OP_NOT); b.op(OP_SET_TUNER)
  of SEND_TAP: b.op(OP_TAP_TEMPO)
  of SEND_DISABLED: discard

proc release(b: var Builder, cfg: Config, k, i: int) =
  let s = cfg.on_page(k, i)
  let m = b.on_mem[k][i]
  case s.send_mode
  of SEND_MOMENTARY:
    var skip = -1
    if s.group > 0:                         # (its group turned it off meanwhile: nothing)
      b.op(OP_GET, m)
      skip = b.jump(OP_JZ)
    b.op(OP_PUSH, 0); b.op(OP_SET, m)
    b.send_now(k, i)
    if skip >= 0: b.land(skip)
  of SEND_PAD:
    b.op(OP_GET, m)
    let skip = b.jump(OP_JZ)
    b.op(OP_PUSH, 0); b.op(OP_SET, m)
    b.op(OP_PUSH, 0); b.op(OP_SEND_NOTE, word(s.channel), pad_note(s.pad))
    b.land(skip)
  else: discard

proc set_to(b: var Builder, cfg: Config, k, i: int, on: bool) =
  ## Put it on or off as pressing it would (the editor's steps reaching it):
  ## a toggle or a momentary, only if it isn't already.
  let s = cfg.on_page(k, i)
  if not s.turns: return
  let m = b.on_mem[k][i]
  b.op(OP_GET, m)
  if on: b.op(OP_NOT)
  let skip = b.jump(OP_JZ)
  b.op(OP_PUSH, ord(on)); b.op(OP_SET, m)
  if on: b.others_off(cfg, m, s.group)
  b.send_now(k, i)
  b.land(skip)

proc light(b: var Builder, cfg: Config, k, i: int) =
  ## Pushes its color now (`palette.look`).
  let s = cfg.on_page(k, i)
  let pal = cfg.palette
  let lit = pal.look(s.on_shade)
  let off = pal.look(s.off_shade(cfg.system.off_level))
  template pick(b: var Builder) =
    # (the condition on the stack: off, else lit)
    b.op(OP_MAP_WIDE, 2, (off shr 16) and 0xFFFF, off and 0xFFFF, (lit shr 16) and 0xFFFF, lit and 0xFFFF)
  case s.send_mode
  of SEND_PAD:
    b.op(OP_PUSH, -2); b.op(OP_GET, b.pad_mem[k][i]); b.op(OP_SUB)   # (`pad.pad_code`)
  of SEND_DISABLED: b.op(OP_PUSH, 0)
  of SEND_NEXT_PAGE, SEND_PREV_PAGE, SEND_TAP: b.wide(lit)
  of SEND_GO_PAGE:
    if b.page < 0: b.op(OP_PUSH, 0)
    else:
      b.op(OP_GET, b.page); b.op(OP_PUSH, s.to_page); b.op(OP_EQ)
    b.pick()
  of SEND_TUNER:
    b.op(OP_PEDAL, ord(PV_TUNER)); b.pick()
  of SEND_TOGGLE, SEND_MOMENTARY:
    if s.feedback_mode == FB_DISABLED: b.op(OP_PUSH, 0)
    else:
      b.op(OP_GET, b.on_mem[k][i])
      b.pick()

proc switch_control(b: var Builder, cfg: Config, i: int): int =
  ## Switch i's control: its press, its release, its light and label.
  let paged = cfg.paged(i)
  var ctl: array[CONTROL_WORDS, int]
  for x in ctl.mitems: x = -1
  ctl[0] = ord(CK_SWITCH); ctl[1] = i + 1
  ctl[9] = 0; ctl[10] = 0; ctl[11] = 0; ctl[12] = 0; ctl[13] = 0; ctl[14] = 0
  # Pressed: on the page showing (where it's let go, too).
  ctl[2 + EV_PRESS] = b.here
  if paged:
    b.op(OP_GET, b.page); b.op(OP_SET, b.down_mem[i])
  b.by_page(paged, b.page, false):
    b.press(cfg, k, i)
  b.op(OP_RET)
  ctl[2 + EV_RELEASE] = b.here
  b.by_page(paged, b.down_mem[i], false):
    b.release(cfg, k, i)
  b.op(OP_RET)
  ctl[6] = b.here
  b.by_page(paged, b.page, true):
    b.light(cfg, k, i)
  b.op(OP_RET)
  var labeled = false
  for k in 0 ..< (if paged: b.pages else: 1):
    if cfg.on_page(k, i).label.len > 0: labeled = true
  if labeled:
    var ids: seq[int]
    for k in 0 ..< (if paged: b.pages else: 1): ids.add b.str(cfg.on_page(k, i).label)
    ctl[7] = b.here
    b.by_page(paged, b.page, true):
      b.op(OP_PUSH, ids[k])
    b.op(OP_RET)
  var tempo = false            # (its light flashing with the tempo, on a page or all)
  for k in 0 ..< (if paged: b.pages else: 1):
    if cfg.on_page(k, i).tempo_light: tempo = true
  if tempo:
    ctl[8] = b.here
    b.by_page(paged, b.page, true):
      b.op(OP_PUSH, if cfg.on_page(k, i).tempo_light: BLINK_TEMPO else: 0)
    b.op(OP_RET)
  b.ctls.add ctl
  b.base_ctls + b.ctls.len - 1

# --- the encoder, its push, the jacks -----------------------------------------------

proc control(b: var Builder, kind: ControlKind, index: int, handlers: array[4, int]): int =
  var ctl: array[CONTROL_WORDS, int]
  for x in ctl.mitems: x = -1
  ctl[0] = ord(kind); ctl[1] = index
  for k in 0 .. 3: ctl[2 + k] = handlers[k]
  ctl[9] = 0; ctl[10] = 0; ctl[11] = 0; ctl[12] = 0; ctl[13] = 0; ctl[14] = 0
  b.ctls.add ctl
  b.base_ctls + b.ctls.len - 1

proc follow(b: var Builder, channel, cc, code: int) =
  ## What the gear sends back on this CC runs `code`.
  b.inbound.add [ord(IE_CC), channel.clamp(1, 16), cc, code, -1]

proc follow_on_off(b: var Builder, channel, cc, m, on_v, off_v: int) =
  ## The gear's off value turns memory m off, its on value on; any other is ignored.
  let at = b.here
  b.op(OP_FOLLOW, m, off_v, on_v); b.op(OP_RET)
  b.follow(channel, cc, at)

proc send_bool(b: var Builder, m, channel, cc: int) =
  ## Memory m's 127 or 0 on this CC.
  b.op(OP_GET, m); b.op(OP_MAP, 2, 0, 127); b.op(OP_SEND_CC, word(channel), cc)

# --- the section -----------------------------------------------------------------

proc compile_standard*(cfg: Config, editor: Program): seq[uint8] =
  ## The pedal's section for this config, after the editor's section `editor`
  ## (its `std` unused; empty: none). Empty when there's nothing standard.
  var b = Builder(page: -1)
  b.base_states = editor.hdr(H_STATES)
  b.base_ctls = editor.hdr(H_CONTROLS)
  b.base_code = editor.hdr(H_CODE_LEN)
  b.base_strings = if editor.words > 0: editor.w(editor.hdr(H_STRINGS_OFF)) else: 0
  let n = cfg.switches.len
  b.pages = cfg.page_count
  # (each list made its size at once, about: grown, its old copies would leave
  # holes in the pedal's heap under the section that's kept)
  let recs = n * b.pages
  b.states = new_seq_of_cap[array[STATE_WORDS, int]](recs + n + 4)
  b.inbound = new_seq_of_cap[array[INBOUND_WORDS, int]](recs + n + 4)
  b.code = new_seq_of_cap[int16](recs * 64 + 256)
  b.strings = new_seq_of_cap[string](recs + b.pages + 8)
  # Memories: the page; each switch's on, on each page it's its own on; a pad's
  # color; the page a paged switch's press went to.
  if cfg.paged_rig:
    var ids: seq[string]
    for pg in cfg.pages: ids.add pg.id
    b.page = b.memory("page", ST_ENUM, 0, b.pages - 1, 0, b.names(ids))
  b.on_mem = new_seq[seq[int]](b.pages)
  b.pad_mem = new_seq[seq[int]](b.pages)
  b.down_mem = new_seq[int](n)
  for p in 0 ..< b.pages:
    b.on_mem[p] = new_seq[int](n)
    for i in 0 ..< n:
      b.on_mem[p][i] = -1
      if cfg.switches[i].advanced: continue
      if p > 0 and not cfg.paged(i):
        b.on_mem[p][i] = b.on_mem[0][i]
        continue
      let s = cfg.on_page(p, i)
      if s.turns or s.send_mode == SEND_PAD:
        let at = if cfg.paged(i): "@" & cfg.pages[p].id else: ""
        b.on_mem[p][i] = b.memory("sw" & $(i + 1) & at & ":" & switch_sig(s), ST_BOOL, 0, 1, 0)
  for p in 0 ..< b.pages:
    b.pad_mem[p] = new_seq[int](n)
    for i in 0 ..< n:
      b.pad_mem[p][i] = -1
      if cfg.switches[i].advanced: continue
      if p > 0 and not cfg.paged(i):
        b.pad_mem[p][i] = b.pad_mem[0][i]
        continue
      let s = cfg.on_page(p, i)
      if s.send_mode == SEND_PAD:                # (a paged one's own on each page, as its on)
        let at = if cfg.paged(i): "@" & cfg.pages[p].id else: ""
        b.pad_mem[p][i] = b.memory("pad" & $(i + 1) & at & ":" & switch_sig(s), ST_INT, 0, 2047, 0)
  for i in 0 ..< n:
    b.down_mem[i] = -1
    if not cfg.switches[i].advanced and cfg.paged(i):
      b.down_mem[i] = b.memory("down" & $(i + 1), ST_INT, 0, b.pages - 1, 0)
  # Each record's messages for what it is now (`sends`).
  b.sends = new_seq[seq[int]](b.pages)
  for p in 0 ..< b.pages:
    b.sends[p] = new_seq[int](n)
    for i in 0 ..< n:
      b.sends[p][i] = -1
      let m = b.on_mem[p][i]
      if m < 0 or cfg.switches[i].advanced: continue
      if p > 0 and not cfg.paged(i):
        b.sends[p][i] = b.sends[0][i]
        continue
      let s = cfg.on_page(p, i)
      if not s.turns: continue
      b.sends[p][i] = b.here
      b.op(OP_GET, m)
      let off = b.jump(OP_JZ)
      b.send_record(s, true)
      b.op(OP_RET)
      b.land(off)
      b.send_record(s, false)
      b.op(OP_RET)
  # The switches.
  var sw_ctl = new_seq[int](n)
  for i in 0 ..< n:
    sw_ctl[i] = if cfg.switches[i].advanced: -1 else: b.switch_control(cfg, i)
  # What the gear sends back (each record's, on every page), a pad's colors.
  for p in 0 ..< b.pages:
    for i in 0 ..< n:
      let m = b.on_mem[p][i]
      if m < 0 or (p > 0 and not cfg.paged(i)): continue
      let s = cfg.on_page(p, i)
      if s.feedback_mode == FB_MIDI and s.turns and s.cc_enabled:
        b.follow_on_off(s.channel, int(s.cc), m, int(s.on_value), int(s.off_value))
  var ch_base = @[0]
  for c in 0 ..< 16: ch_base.add c * 128
  for i in 0 ..< n:
    for p in 0 ..< (if cfg.paged(i): b.pages else: 1):
      let m = b.pad_mem[p][i]
      if m < 0: continue
      let s = cfg.on_page(p, i)
      # Its host's color message (PADS.md): a note on, any channel (how it shows), on
      # its note, whatever page shows (a pad on another page shows it when it's back);
      # velocity 0 or a note off darkens it.
      let at = b.here
      b.op(OP_INPUT, ord(IK_VALUE))
      let dark = b.jump(OP_JZ)
      b.op(OP_INPUT, ord(IK_CHANNEL)); b.op(OP_MAP, ch_base.len)
      for x in ch_base: b.code.add int16(x)
      b.op(OP_INPUT, ord(IK_VALUE)); b.op(OP_ADD); b.op(OP_SET, m); b.op(OP_RET)
      b.land(dark)
      b.op(OP_PUSH, 0); b.op(OP_SET, m)
      b.op(OP_RET)
      b.inbound.add [ord(IE_NOTE), 0, pad_note(s.pad), at, -1]
  # The encoder and its push.
  let e = cfg.encoder
  let ps = cfg.push
  var enc_mem, push_mem = -1
  if not e.advanced:
    var h = [-1, -1, -1, -1]
    h[EV_ROTATE] = b.here
    case e.mode
    of ENC_ABSOLUTE:
      enc_mem = b.memory("enc:" & sig([ord(e.mode), e.channel, int(e.cc), e.min, e.max]), ST_INT,
                         min(e.min, e.max), max(e.min, e.max), e.init.clamp(min(e.min, e.max), max(e.min, e.max)))
      b.op(OP_GET, enc_mem); b.op(OP_INPUT, ord(IK_ROTATE)); b.op(OP_ADD); b.op(OP_SET, enc_mem)
      b.op(OP_GET, enc_mem); b.op(OP_SEND_CC, word(e.channel), int(e.cc))
    of ENC_RELATIVE:
      # (two's complement in 7 bits: +1 is 1, -1 is 127)
      b.op(OP_INPUT, ord(IK_ROTATE)); b.op(OP_PUSH, 128); b.op(OP_ADD); b.op(OP_PUSH, 128); b.op(OP_MOD)
      b.op(OP_SEND_CC, word(e.channel), int(e.cc))
    b.op(OP_RET)
    if ps.send_mode != PUSH_DISABLED:
      h[EV_CLICK] = b.here
      if ps.send_mode == PUSH_TOGGLE:
        push_mem = b.memory("push:" & sig([ord(ps.send_mode), ps.channel, int(ps.cc)]), ST_BOOL, 0, 1, 0)
        b.op(OP_TOGGLE, push_mem); b.send_bool(push_mem, ps.channel, int(ps.cc))
      else:
        b.op(OP_PUSH, 127); b.op(OP_SEND_CC, word(ps.channel), int(ps.cc))
        b.op(OP_PUSH, 0); b.op(OP_SEND_CC, word(ps.channel), int(ps.cc))
      b.op(OP_RET)
    discard b.control(CK_ENCODER, 1, h)
    if enc_mem >= 0 and e.feedback_mode == FB_MIDI:
      let at = b.here
      b.op(OP_INPUT, ord(IK_VALUE)); b.op(OP_SET, enc_mem); b.op(OP_RET)
      b.follow(e.channel, int(e.cc), at)
    if push_mem >= 0 and ps.feedback_mode == FB_MIDI:
      b.follow_on_off(ps.channel, int(ps.cc), push_mem, 127, 0)
  # The jacks.
  var exp_mem = new_seq[int](cfg.expression.len)
  for j, x in cfg.expression:
    exp_mem[j] = -1
    if x.advanced or x.mode == EXP_DISABLED: continue
    var h = [-1, -1, -1, -1]
    case x.mode
    of EXP_CONTINUOUS:
      # Where it is over its range, sent when that changes.
      let last = b.memory("exp" & $(j + 1) & ":" & sig([ord(x.mode), x.channel, int(x.cc), x.min, x.max]),
                          ST_INT, 0, 127, 0)
      h[EV_CHANGE] = b.here
      b.op(OP_INPUT, ord(IK_POSITION)); b.op(OP_PUSH, x.min); b.op(OP_PUSH, x.max); b.op(OP_SCALE)
      b.op(OP_DUP); b.op(OP_GET, last); b.op(OP_NE)
      let same = b.jump(OP_JZ)
      b.op(OP_DUP); b.op(OP_SET, last); b.op(OP_SEND_CC, word(x.channel), int(x.cc)); b.op(OP_RET)
      b.land(same)
      b.op(OP_POP); b.op(OP_RET)
    of EXP_MOMENTARY:
      h[EV_EXP_PRESS] = b.here
      b.op(OP_PUSH, 127); b.op(OP_SEND_CC, word(x.channel), int(x.cc)); b.op(OP_RET)
      h[EV_EXP_RELEASE] = b.here
      b.op(OP_PUSH, 0); b.op(OP_SEND_CC, word(x.channel), int(x.cc)); b.op(OP_RET)
    of EXP_TOGGLE:
      exp_mem[j] = b.memory("expt" & $(j + 1) & ":" & sig([ord(x.mode), x.channel, int(x.cc)]), ST_BOOL, 0, 1, 0)
      h[EV_EXP_PRESS] = b.here
      b.op(OP_TOGGLE, exp_mem[j]); b.send_bool(exp_mem[j], x.channel, int(x.cc)); b.op(OP_RET)
    of EXP_DISABLED: discard
    discard b.control(CK_EXPRESSION, j + 1, h)
    if exp_mem[j] >= 0 and x.feedback_mode == FB_MIDI:
      b.follow_on_off(x.channel, int(x.cc), exp_mem[j], 127, 0)
  # The switches block: each on, and put on or off by the editor's steps.
  var block_words: seq[int]
  block_words.add n
  for i in 0 ..< n:
    if sw_ctl[i] < 0:
      block_words.add [-1, -1, -1, -1]
      continue
    let paged = cfg.paged(i)
    var any_on = false
    for k in 0 ..< (if paged: b.pages else: 1):
      if b.on_mem[k][i] >= 0: any_on = true
    var on_at = -1
    if any_on:
      on_at = b.here
      b.by_page(paged, b.page, true):
        if b.on_mem[k][i] >= 0: b.op(OP_GET, b.on_mem[k][i]) else: b.op(OP_PUSH, 0)
      b.op(OP_RET)
    var turns = false                      # (only one the editor's steps reach: its bridge)
    if ((editor.bridge_mask shr i) and 1) != 0:
      for k in 0 ..< (if paged: b.pages else: 1):
        if cfg.on_page(k, i).turns: turns = true
    var set_at = [-1, -1]
    if turns:
      for on in [true, false]:
        set_at[ord(not on)] = b.here
        b.by_page(paged, b.page, false):
          b.set_to(cfg, k, i, on)
        b.op(OP_RET)
    block_words.add [sw_ctl[i], on_at, set_at[0], set_at[1]]
  # The rig's state, sent as it stands (after a boot, a rig loaded): each
  # toggle switch's message on every page, the encoder's value, the toggles'.
  let resync_at = b.here
  for p in 0 ..< b.pages:
    for i in 0 ..< n:
      if cfg.switches[i].advanced or (p > 0 and not cfg.paged(i)): continue
      let s = cfg.on_page(p, i)
      if s.send_mode != SEND_TOGGLE: continue
      b.send_now(p, i)
  if enc_mem >= 0 and cfg.system.encoder_use == EU_MIDI:
    b.op(OP_GET, enc_mem); b.op(OP_SEND_CC, word(e.channel), int(e.cc))
  if push_mem >= 0: b.send_bool(push_mem, ps.channel, int(ps.cc))
  for j, x in cfg.expression:
    if exp_mem[j] >= 0: b.send_bool(exp_mem[j], x.channel, int(x.cc))
  b.op(OP_RET)
  # The section's words: header, tables, its page, switches, code, strings,
  # written as bytes at once (no list of words: on the pedal, ints are twice
  # the bytes, and the code's the most of it).
  var page_names: seq[int]
  if b.page >= 0:
    for k in 0 ..< b.pages: page_names.add b.str(cfg.page_name(k))
  var str_words = 1
  for x in b.strings: str_words += 1 + (x.len + 1) div 2
  let status_words = if b.page >= 0: 2 + b.pages + 2 else: 0
  let total = HEADER_WORDS + b.states.len * STATE_WORDS + b.ctls.len * CONTROL_WORDS +
              b.inbound.len * INBOUND_WORDS + status_words + block_words.len + b.code.len + str_words
  result = new_seq[uint8](2 * total)
  var at = 0
  proc put(r: var seq[uint8], k, x: int) =
    r[2 * k] = uint8(x and 0xFF)
    r[2 * k + 1] = uint8((x shr 8) and 0xFF)
  template add(x: int) =
    result.put(at, x)
    inc at
  template table(h, h_off: int, rows: untyped) =
    result.put(h, rows.len)
    result.put(h_off, if rows.len > 0: at else: 0)
    for r in rows:
      for x in r: add(x)
  at = HEADER_WORDS
  table(H_STATES, H_STATES_OFF, b.states)
  table(H_CONTROLS, H_CONTROLS_OFF, b.ctls)
  table(H_INBOUND, H_INBOUND_OFF, b.inbound)
  if b.page >= 0:
    result.put(H_STATUS_OFF, at)
    add(b.page); add(b.pages)
    for x in page_names: add(x)
    add(0); add(0)                           # (no groups shown, no knob names: the editor's)
  result.put(H_SWITCHES, at)
  for x in block_words: add(x)
  result.put(H_CODE_OFF, at)
  result.put(H_CODE_LEN, b.code.len)
  for x in b.code: add(int(x))
  b.code = @[]
  result.put(H_STRINGS_OFF, at)
  add(b.strings.len)
  for s in b.strings:
    add(s.len)
    var k = 0
    while k < s.len:
      add(ord(s[k]) or (if k + 1 < s.len: ord(s[k + 1]) shl 8 else: 0))
      k += 2
  do_assert at == total
  result.put(H_MAGIC, MAGIC)
  result.put(H_VERSION, FORMAT_VERSION)
  result.put(H_WORDS, total)
  result.put(H_START, -1)
  result.put(H_TOUCHED, -1)
  result.put(H_POWER, -1)
  result.put(H_TUNER, -1)
  result.put(H_RESYNC, resync_at)
  result.put(H_HOLD_MS, STD_HOLD_MS)

proc with_standard*(editor: Program, std: var seq[uint8]): Program =
  ## The editor's section with the pedal's (`compile_standard`'s bytes, which
  ## must outlive it) after it.
  result = editor
  when defined(js):
    result.std = std
    result.std_words = std.len div 2
  else:
    result.std = if std.len > 0: cast[ptr UncheckedArray[uint8]](std[0].addr) else: nil
    result.std_words = std.len div 2
