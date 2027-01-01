## MIDI learn on the pedal (FIRMWARE-CHANGES 40): Setup > MIDI learn picks a
## gear (or all of it), then offers its messages one at a time. Each shows
## first (what it is, and the exact message), so it can be checked against
## what the gear already has before it's sent; push sends it, "Sent" shows a
## moment, and the next comes up. Turning moves on or back (back: send it
## again), holding the push leaves. A footswitch layout does the same: the
## two arrow switches of knob editing go back and on, two more send and leave.
##
## Pure: the pedal (core1), the host tests and the simulators run this.

import ../models/[config, controls, midi, learn, palette]
import ../rules/knob_edit

export learn

const
  SENT_MS* = 1200           ## how long "Sent" shows before the next one comes up
  PEDAL_GROUP* = "Pedal"    ## the pedal's own controls, as one gear

type
  LearnRole* = enum
    LR_NONE, LR_BACK, LR_NEXT, LR_SEND, LR_DONE

  LearnState* = object
    list*: seq[LearnEntry]   ## everything the rig offers (`learn_list`)
    scope*: string           ## the gear being offered ("": all of it)
    entries*: seq[int]       ## `list` indices in scope, in order
    pos*: int                ## which of them is up
    sent_until*: uint32      ## showing "Sent" until then (0: not)
    done*: bool              ## past the last one
    remote*: bool            ## an editor shows it (it drives; the pedal only shows)

proc standard_entries(cfg: Config, have: seq[LearnEntry]): seq[LearnEntry] =
  ## The pedal's own standard controls, as MIDI learn offers them: each
  ## switch's message, the encoder's and its push's CCs, each pedal's, unless
  ## the rig's list already sends to the same thing.
  var seen = have
  proc offer(into, seen: var seq[LearnEntry], what: string, m: MidiMsg) =
    if not seen.covers(m):
      let e = LearnEntry(gear: PEDAL_GROUP, part: what, msgs: @[m])
      into.add e
      seen.add e
  template offer(what: string, m: MidiMsg) = offer(result, seen, what, m)
  for p in 0 ..< cfg.page_count:          # (each page's, with pages)
    for i, s0 in cfg.switches:
      if s0.advanced or (p > 0 and not s0.paged): continue
      let s = cfg.on_page(p, i)
      if s.send_mode notin {SEND_MOMENTARY, SEND_TOGGLE}: continue
      let name = "Footswitch " & $(i + 1) & (if s.label.len > 0: " " & s.label else: "")
      if s.cc_enabled: offer(name, cc(s.channel, s.cc, s.on_value))
      elif s.on_messages.len > 0: offer(name, s.on_messages[0])
  let e = cfg.encoder
  if not e.advanced and cfg.system.encoder_use == EU_MIDI:
    let mid = uint8(clamp((e.min + e.max) div 2, 0, 127))
    offer("Encoder", cc(e.channel, e.cc, if e.mode == ENC_ABSOLUTE: mid else: 65'u8))
  let p = cfg.push
  if not e.advanced and p.send_mode != PUSH_DISABLED:
    offer("Encoder press", cc(p.channel, p.cc, 127))
  for j, x in cfg.expression:
    if x.advanced: continue
    let v = if x.mode == EXP_CONTINUOUS: uint8(clamp((x.min + x.max) div 2, 0, 127)) else: 127'u8
    offer("Expression pedal " & $(j + 1), cc(x.channel, x.cc, v))

proc learn_list*(cfg: Config): seq[LearnEntry] =
  ## Everything MIDI learn offers: the rig's list (its gear, from the
  ## editor), then the pedal's own standard controls it doesn't cover.
  result = unpack_learn(cfg.learn)
  result.add standard_entries(cfg, result)

proc groups*(list: seq[LearnEntry]): seq[tuple[name: string, count: int]] =
  ## The gear in the list, in order, and how many each offers.
  for e in list:
    var found = false
    for g in result.mitems:
      if g.name == e.gear:
        inc g.count
        found = true
        break
    if not found: result.add (e.gear, 1)

proc start*(s: var LearnState, list: seq[LearnEntry], scope: string, at = 0) =
  ## Offer `scope`'s messages ("": everything), from the one at list index `at`.
  s = LearnState(list: list, scope: scope)
  for i, e in list:
    if scope.len == 0 or e.gear == scope: s.entries.add i
  for k, i in s.entries:
    if i == at: s.pos = k

proc count*(s: LearnState): int = s.entries.len

proc current*(s: LearnState): LearnEntry =
  ## The one up (empty when there's none).
  if s.pos in 0 ..< s.entries.len: s.list[s.entries[s.pos]] else: LearnEntry()

proc index*(s: LearnState): int =
  ## Its index in the whole list (-1: none).
  if s.pos in 0 ..< s.entries.len: s.entries[s.pos] else: -1

proc sending*(s: LearnState, now: uint32): bool =
  ## "Sent" is showing.
  s.sent_until != 0 and now < s.sent_until

proc move*(s: var LearnState, dir: int) =
  ## On (1) or back (-1). From past the end, back is the last one.
  s.sent_until = 0
  if s.entries.len == 0: return
  if s.done:
    s.done = false
    if dir < 0: s.pos = s.entries.high
    else: s.pos = 0                       # on from the end: from the top
    return
  s.pos = clamp(s.pos + dir, 0, s.entries.high)

proc send*(s: var LearnState, now: uint32): seq[(MidiMsg, MidiOutput)] =
  ## Push: what to send now. Past the end, push starts again from the top.
  if s.entries.len == 0: return
  if s.done:
    s.done = false
    s.pos = 0
    return
  let e = s.current
  for m in e.msgs: result.add (m, OUT_BOTH)
  s.sent_until = max(now + SENT_MS, 1'u32)

proc tick*(s: var LearnState, now: uint32): bool =
  ## Each pass: once "Sent" has shown, the next one (or the end). True if
  ## that changed what shows.
  if s.sent_until == 0 or now < s.sent_until or s.remote: return false
  s.sent_until = 0
  if s.pos >= s.entries.high: s.done = true
  else: inc s.pos
  true

proc role_rgb*(r: LearnRole): int =
  ## A footswitch's color by its role, on its screen cell and its LED alike:
  ## the arrows blue (as knob editing's), SEND green, DONE red; the rest dark.
  case r
  of LR_BACK, LR_NEXT: 0x2F81FF
  of LR_SEND: 0x1F9D57
  of LR_DONE: 0xD93B3B
  of LR_NONE: 0

proc role_led*(r: LearnRole): Color =
  ## Its LED: the same hue, as bright as it goes (gamma-corrected, before the
  ## pedal's brightness).
  let c = role_rgb(r)
  let top = max((c shr 16) and 0xFF, max((c shr 8) and 0xFF, c and 0xFF))
  if top == 0: return Color()
  rgb_color(((((c shr 16) and 0xFF) * 255 div top) shl 16) or
            ((((c shr 8) and 0xFF) * 255 div top) shl 8) or ((c and 0xFF) * 255 div top)).led_correct

proc layout*(rows: seq[seq[int]]): KnobLayout =
  ## Where the footswitches go: knob editing's arrows (back, on) and two
  ## more beside them (leave, then send, next to the arrows).
  knob_layout(rows, -1, 2)

proc role*(l: KnobLayout, sw: int): LearnRole =
  if l.down < 0: return LR_NONE
  if sw == l.down: return LR_BACK
  if sw == l.up: return LR_NEXT
  if l.knobs.len == 2:
    if sw == l.knobs[1]: return LR_SEND
    if sw == l.knobs[0]: return LR_DONE
  LR_NONE

proc message_text*(m: MidiMsg): string =
  ## The message as the screen shows it, large: "CC 25 = 127", "PC 5",
  ## "Note 60 = 100", "Note 60 off".
  case m.kind
  of MIDI_CC: "CC " & $m.data1 & " = " & $m.data2
  of MIDI_PROGRAM_CHANGE: "PC " & $m.data1
  of MIDI_NOTE_ON:
    if m.data2 == 0: "Note " & $m.data1 & " off" else: "Note " & $m.data1 & " = " & $m.data2
  of MIDI_NOTE_OFF: "Note " & $m.data1 & " off"
  of MIDI_REALTIME: realtime_name(m.data1)

proc detail_text*(e: LearnEntry): string =
  ## Under the message: its channel, and any more it sends.
  if e.msgs.len == 0: return ""
  result = "Channel " & $e.msgs[0].channel
  if e.msgs.len > 1: result.add ", +" & $(e.msgs.len - 1) & " more"
