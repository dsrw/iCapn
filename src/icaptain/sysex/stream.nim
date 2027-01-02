## The pedal's stream to a subscribed editor (SYSEX.md, "The stream"): what
## happens on the pedal, gathered into EVENT frames. Pure; `io_core` feeds it
## each pass and sends what `take` gives.
##
## Bounded so it never floods USB MIDI: a frame at most every `EVENT_FLUSH_MS`;
## what only has a current value (the LEDs, the jacks, the page, the encoder's
## turning) goes out once a frame, as it is then, and a jack only when it has
## moved past a deadband; events that must each be seen (switches, the push,
## MIDI, a config change) queue, and past `EVENT_BODY_MAX` bytes in a frame
## they're dropped and counted (a DROPPED event says how many).

import ./codec

const
  EVENT_FLUSH_MS* = 20'u32     ## at most one frame this often
  EVENT_BODY_MAX* = 400        ## queued events per frame, in bytes (the state adds at most ~170)
  STATES_PER_FRAME* = 12       ## the program's memories that changed, at most this many a frame
  JACK_DEADBAND* = 2           ## a jack is reported when it moves this far (or reaches an end)

  # event types (the first byte of each event in an EVENT body)
  EV_SWITCH* = 1'u8            ## index, flags (bit 0 down, bit 1 driven by the host)
  EV_TURN* = 2'u8              ## detents + 64, flags
  EV_PUSH* = 3'u8              ## flags
  EV_JACK* = 4'u8              ## index, position 0..127 (before calibration)
  EV_LED* = 5'u8               ## index, color 0xRRGGBB (num4)
  EV_MIDI* = 6'u8              ## route, status & 0x7F, data1, data2 (0 if none)
  EV_PAGE* = 7'u8              ## page (num2; 0x3FFF: none)
  EV_CONFIG* = 8'u8            ## flags (bit 0 the rig, bit 1 the pedal's settings), rig fingerprint (num5)
  EV_DROPPED* = 9'u8           ## events dropped since the last frame (num2)
  EV_KNOB_EDIT* = 10'u8        ## the switch whose knobs are being edited (0x7F: none), the selected knob
  EV_STATE* = 11'u8            ## one of the program's memories (gear on, an option, ...): its number (num2), value + STATE_BIAS (num3)
  EV_BACKLIGHT* = 12'u8        ## the screen's backlight, 0..100 % (0: dark)
  EV_SCREEN* = 13'u8           ## the screen: 0 home, 1 elsewhere or editing knobs (what a hold does: setup, or back)
  EV_PADS* = 14'u8             ## the rig's controllers (CONTROLLERS.md): 0 none played; else 1, plus 1 while Akai's answer, plus 2 while Arturia's
  EV_CAL* = 15'u8              ## a jack being calibrated (CALIBRATE, protocol 18): index, its reading, lowest, highest
                               ## since (num2 each: the ADC's counts, 0..4095)
  CAL_DEADBAND* = 8            ## ...its reading sent when it moves this far (or a new lowest or highest)
  STATE_BIAS* = 1 shl 20

  ROUTE_OUT* = 0x08'u8         ## EV_MIDI's route: set = sent, clear = heard;
  ROUTE_USB* = 0x01'u8         ## ...and where (one for heard, any for sent)
  ROUTE_RADIO* = 0x02'u8
  ROUTE_DIN* = 0x04'u8
  ROUTE_CTL* = 0x10'u8         ## USB's Controllers port (protocol 19)
  NO_PAGE* = 0x3FFF

proc event_len*(kind: uint8): int =
  ## An event's length in bytes, its type included (0: unknown).
  case kind
  of EV_SWITCH, EV_TURN, EV_JACK, EV_PAGE, EV_DROPPED, EV_KNOB_EDIT: 3
  of EV_PUSH, EV_BACKLIGHT, EV_SCREEN, EV_PADS: 2
  of EV_LED, EV_STATE: 6
  of EV_MIDI: 5
  of EV_CONFIG: 7
  of EV_CAL: 8
  else: 0

type
  EventStream* = object
    on*: bool
    seq_no: uint8
    buf: seq[uint8]
    dropped: int
    last_flush: uint32
    sent_any: bool
    turn: int
    turn_driven: bool
    leds_now, leds_sent: seq[int32]
    jacks_now, jacks_sent: seq[int]
    page_now, page_sent: int
    edit_now, edit_sent: int   ## switch shl 8 or knob (-1: not editing)
    bl_now, bl_sent: int       ## the backlight (%; -1: not yet)
    home_now, home_sent: int   ## the screen: 1 home, 0 elsewhere (-1: not yet)
    pads_now, pads_sent: int   ## the pads' controller (EV_PADS; -1: not yet)
    cal_now, cal_sent: array[4, int]  ## a jack calibrating: index, reading, lowest, highest (index -1: none)
    states_now, states_sent: seq[int32]
    states_unsent: seq[bool]

proc start*(s: var EventStream, leds, jacks: int) =
  ## Subscribe: the first frame carries every LED, jack and the page as they are.
  s = EventStream(on: true, seq_no: s.seq_no)
  s.leds_now = new_seq[int32](leds)
  s.leds_sent = new_seq[int32](leds)
  for v in s.leds_sent.mitems: v = -1
  s.jacks_now = new_seq[int](jacks)
  s.jacks_sent = new_seq[int](jacks)
  for v in s.jacks_sent.mitems: v = -1
  s.page_now = NO_PAGE
  s.page_sent = -1
  s.edit_now = -1
  s.edit_sent = -1             # not editing isn't news
  s.bl_now = -1
  s.bl_sent = -1
  s.home_now = -1
  s.home_sent = -1
  s.pads_now = -1
  s.pads_sent = -1
  s.cal_now[0] = -1
  s.cal_sent[0] = -1

proc stop*(s: var EventStream) =
  s = EventStream(seq_no: s.seq_no)

proc room(s: var EventStream, n: int): bool =
  if s.buf.len + n > EVENT_BODY_MAX:
    inc s.dropped
    return false
  true

proc flags(down, driven: bool): uint8 = uint8(ord(down) or (ord(driven) shl 1))

proc flush_turn(s: var EventStream) =
  while s.turn != 0:
    let d = clamp(s.turn, -63, 63)
    if s.room(3): s.buf.add [EV_TURN, uint8(d + 64), flags(false, s.turn_driven)]
    s.turn -= d

proc add_switch*(s: var EventStream, i: int, down, driven: bool) =
  if s.on and s.room(3): s.buf.add [EV_SWITCH, uint8(i and 0x7F), flags(down, driven)]

proc add_turn*(s: var EventStream, delta: int, driven: bool) =
  if not s.on or delta == 0: return
  if s.turn != 0 and driven != s.turn_driven: s.flush_turn()
  s.turn += delta
  s.turn_driven = driven

proc add_push*(s: var EventStream, down, driven: bool) =
  if s.on and s.room(2): s.buf.add [EV_PUSH, flags(down, driven)]

proc set_jack*(s: var EventStream, j, pos: int) =
  if s.on and j < s.jacks_now.len: s.jacks_now[j] = clamp(pos, 0, 127)

proc set_cal*(s: var EventStream, j, raw, lo, hi: int) =
  ## Jack j is being calibrated (CALIBRATE): its reading now, its lowest and highest.
  if s.on: s.cal_now = [j, raw, lo, hi]

proc set_led*(s: var EventStream, i: int, rgb: int32) =
  if s.on and i < s.leds_now.len: s.leds_now[i] = rgb and 0xFFFFFF

proc set_page*(s: var EventStream, page: int) =
  if s.on: s.page_now = (if page < 0: NO_PAGE else: min(page, NO_PAGE - 1))

proc set_knob_edit*(s: var EventStream, switch, knob: int) =
  ## Switch `switch` (0-based) is editing its knobs, `knob` selected; -1: none.
  if s.on: s.edit_now = (if switch < 0: -1 else: (switch shl 8) or max(knob, 0))

proc set_backlight*(s: var EventStream, pct: int) =
  if s.on: s.bl_now = clamp(pct, 0, 100)

proc set_home*(s: var EventStream, home: bool) =
  ## The pedal's screen is home, or not.
  if s.on: s.home_now = ord(home)

proc set_pads*(s: var EventStream, state: int) =
  ## The pads' controller: 0 no pad controls, 1 not answering, 2 answering.
  if s.on: s.pads_now = state

proc set_states*(s: var EventStream, values: open_array[int32]) =
  ## The program's memories as they are (a program with others: all news).
  if not s.on: return
  if values.len != s.states_now.len:
    s.states_now = new_seq[int32](values.len)
    s.states_sent = new_seq[int32](values.len)
    s.states_unsent = new_seq[bool](values.len)
    for u in s.states_unsent.mitems: u = true
  for i, v in values: s.states_now[i] = v

proc resend_states*(s: var EventStream) =
  ## Another program: its memories are all news, whatever their values.
  for u in s.states_unsent.mitems: u = true

proc add_midi*(s: var EventStream, outgoing: bool, ports: uint8, bytes: open_array[uint8]) =
  ## A channel message (2 or 3 bytes, status first) sent to `ports` or
  ## heard on one (Route* bits).
  if not s.on or bytes.len < 2 or not s.room(5): return
  s.buf.add [EV_MIDI, (if outgoing: ROUTE_OUT else: 0'u8) or (ports and 0x17),
             bytes[0] and 0x7F, bytes[1] and 0x7F, (if bytes.len > 2: bytes[2] and 0x7F else: 0'u8)]

proc add_config*(s: var EventStream, rig, settings: bool, fingerprint: uint32) =
  ## The pedal's menus changed its config: the rig, its own settings, or both.
  if not s.on or not s.room(7): return
  s.buf.add [EV_CONFIG, uint8(ord(rig) or (ord(settings) shl 1))]
  s.buf.put_num(fingerprint, 5)

proc take*(s: var EventStream, now: uint32): seq[uint8] =
  ## The EVENT frame to send now, if there's anything and it's time.
  if not s.on: return
  if s.sent_any and now - s.last_flush < EVENT_FLUSH_MS: return
  s.flush_turn()
  for i in 0 ..< s.leds_now.len:
    if s.leds_now[i] != s.leds_sent[i]:
      s.buf.add [EV_LED, uint8(i)]
      s.buf.put_num(uint32(s.leds_now[i]), 4)
      s.leds_sent[i] = s.leds_now[i]
  for j in 0 ..< s.jacks_now.len:
    let p = s.jacks_now[j]
    let was = s.jacks_sent[j]
    if was < 0 or abs(p - was) >= JACK_DEADBAND or (p != was and p in [0, 127]):
      s.buf.add [EV_JACK, uint8(j), uint8(p)]
      s.jacks_sent[j] = p
  let c = s.cal_now
  if c[0] >= 0 and (c[0] != s.cal_sent[0] or c[2] != s.cal_sent[2] or c[3] != s.cal_sent[3] or
                    abs(c[1] - s.cal_sent[1]) >= CAL_DEADBAND):
    s.buf.add [EV_CAL, uint8(c[0] and 0x7F)]
    for v in c[1 .. 3]: s.buf.put_num(uint32(clamp(v, 0, 0x3FFF)), 2)
    s.cal_sent = c
  if s.page_now != s.page_sent:
    s.buf.add EV_PAGE
    s.buf.put_num(uint32(s.page_now), 2)
    s.page_sent = s.page_now
  var n = 0
  for i in 0 ..< s.states_now.len:
    if n >= STATES_PER_FRAME: break
    if s.states_unsent[i] or s.states_now[i] != s.states_sent[i]:
      s.buf.add EV_STATE
      s.buf.put_num(uint32(i), 2)
      s.buf.put_num(uint32(clamp(int(s.states_now[i]) + STATE_BIAS, 0, 2 * STATE_BIAS - 1)), 3)
      s.states_sent[i] = s.states_now[i]
      s.states_unsent[i] = false
      inc n
  if s.edit_now != s.edit_sent:
    if s.edit_now < 0: s.buf.add [EV_KNOB_EDIT, 0x7F'u8, 0'u8]
    else: s.buf.add [EV_KNOB_EDIT, uint8((s.edit_now shr 8) and 0x7F), uint8(s.edit_now and 0x7F)]
    s.edit_sent = s.edit_now
  if s.bl_now != s.bl_sent and s.bl_now >= 0:
    s.buf.add [EV_BACKLIGHT, uint8(s.bl_now)]
    s.bl_sent = s.bl_now
  if s.home_now != s.home_sent and s.home_now >= 0:
    s.buf.add [EV_SCREEN, uint8(1 - s.home_now)]
    s.home_sent = s.home_now
  if s.pads_now != s.pads_sent and s.pads_now >= 0:
    s.buf.add [EV_PADS, uint8(s.pads_now)]
    s.pads_sent = s.pads_now
  if s.dropped > 0:
    s.buf.add EV_DROPPED
    s.buf.put_num(uint32(min(s.dropped, 0x3FFF)), 2)
    s.dropped = 0
  if s.buf.len == 0: return
  result = encode(Frame(cmd: CMD_EVENT, seq: s.seq_no, body: s.buf))
  s.seq_no = (s.seq_no + 1) and 0x7F
  s.buf.set_len(0)
  s.last_flush = now
  s.sent_any = true

# --- the host side (tests; the JS client has the same) -----------------------------

type
  StreamEvent* = object
    kind*: uint8
    index*: int
    down*, driven*: bool
    value*: int                ## EV_TURN: detents; EV_JACK: position; EV_PAGE: page (-1 none);
                               ## EV_KNOB_EDIT: the selected knob (index: the switch, -1 none);
                               ## EV_STATE: the memory's value (index: its number);
                               ## EV_LED: 0xRRGGBB; EV_DROPPED: count; EV_CONFIG: fingerprint
                               ## EV_BACKLIGHT: %; EV_SCREEN: 0 home, 1 elsewhere; EV_PADS: 0..2
    lo*, hi*: int              ## EV_CAL: the lowest and highest reading (value: the reading now)
    route*: uint8              ## EV_MIDI
    bytes*: seq[uint8]         ## EV_MIDI: the message
    rig*, settings*: bool      ## EV_CONFIG

proc decode_events*(body: open_array[uint8]): seq[StreamEvent] =
  var i = 0
  while i < body.len:
    let k = body[i]
    let n = event_len(k)
    if n == 0 or i + n > body.len: break
    var e = StreamEvent(kind: k)
    case k
    of EV_SWITCH:
      e.index = int(body[i + 1]); e.down = (body[i + 2] and 1) != 0; e.driven = (body[i + 2] and 2) != 0
    of EV_TURN:
      e.value = int(body[i + 1]) - 64; e.driven = (body[i + 2] and 2) != 0
    of EV_PUSH:
      e.down = (body[i + 1] and 1) != 0; e.driven = (body[i + 1] and 2) != 0
    of EV_JACK:
      e.index = int(body[i + 1]); e.value = int(body[i + 2])
    of EV_LED:
      e.index = int(body[i + 1]); e.value = int(get_num(body, i + 2, 4))
    of EV_MIDI:
      e.route = body[i + 1]
      let status = body[i + 2] or 0x80
      e.bytes = @[status, body[i + 3]]
      if (status and 0xF0) notin [0xC0'u8, 0xD0]: e.bytes.add body[i + 4]
    of EV_PAGE:
      let p = int(get_num(body, i + 1, 2))
      e.value = (if p == NO_PAGE: -1 else: p)
    of EV_CONFIG:
      e.rig = (body[i + 1] and 1) != 0; e.settings = (body[i + 1] and 2) != 0
      e.value = int(get_num(body, i + 2, 5))
    of EV_DROPPED:
      e.value = int(get_num(body, i + 1, 2))
    of EV_KNOB_EDIT:
      e.index = (if body[i + 1] == 0x7F: -1 else: int(body[i + 1]))
      e.value = int(body[i + 2])
    of EV_STATE:
      e.index = int(get_num(body, i + 1, 2))
      e.value = int(get_num(body, i + 3, 3)) - STATE_BIAS
    of EV_BACKLIGHT, EV_SCREEN, EV_PADS:
      e.value = int(body[i + 1])
    of EV_CAL:
      e.index = int(body[i + 1])
      e.value = int(get_num(body, i + 2, 2))
      e.lo = int(get_num(body, i + 4, 2))
      e.hi = int(get_num(body, i + 6, 2))
    else: discard
    result.add e
    i += n
