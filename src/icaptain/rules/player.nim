## A rules program on the pedal: runtime + gestures + the physical controls.
##
## Core0 hands it raw edges, encoder turns, pedal positions, incoming MIDI and
## the clock; it hands back MIDI to send and each switch's LED colour. No HAL
## here, so the host tests drive it exactly as core0 does.

import ./[runtime, gestures]
import ../models/[midi, palette]

export runtime

const
  BlinkMs* = 250           ## blink half-period
  ExpDeadband = 2          ## pedal positions closer than this are jitter

type
  Player* = object
    rt*: Runtime
    gest: Gestures
    switch_ctl: seq[int]   ## physical switch -> control (-1: none)
    exp_ctl: seq[int]      ## expression jack -> control
    exp_last: seq[int]
    encoder_ctl: int
    colors: seq[int]       ## per switch, refreshed when the runtime is dirty
    blinks: seq[bool]
    labels: seq[string]

proc init*(_: type Player, prog: Program, switches, pedals: int): Player =
  ## `prog` must have passed `verify`.
  result.rt = Runtime.init(prog)
  result.gest = Gestures.init(switches, hold_ms = prog.hdr(H_HOLD_MS).clamp(300, 10000))
  result.switch_ctl = new_seq[int](switches)
  for i in 0 ..< switches:
    let c = result.rt.control_at(CK_SWITCH, i + 1)
    result.switch_ctl[i] = c
    result.gest.set_doubletap(i, c >= 0 and prog.ctl_handler(c, EV_DOUBLETAP) >= 0)
  result.exp_ctl = new_seq[int](pedals)
  result.exp_last = new_seq[int](pedals)
  for j in 0 ..< pedals:
    result.exp_ctl[j] = result.rt.control_at(CK_EXPRESSION, j + 1)
    result.exp_last[j] = -100
  result.encoder_ctl = result.rt.control_at(CK_ENCODER, 1)
  result.colors = new_seq[int](switches)
  result.blinks = new_seq[bool](switches)
  result.labels = new_seq[string](switches)

proc keep*(self: Player): Kept = self.rt.keep
  ## What a program replacing this one live keeps (`Runtime.restore`).

proc restore*(self: var Player, kept: Kept) = self.rt.restore(kept)

proc power_on*(self: var Player) = self.rt.power_on
  ## The program's start steps, once at power-on (`take_midi` has what they sent).

proc exp_positions*(self: Player): seq[int] = self.exp_last
  ## Where each jack was last: a program replacing this one starts from
  ## there, so an upload doesn't read as the pedals moving.

proc set_exp_positions*(self: var Player, positions: seq[int]) =
  for j in 0 ..< min(positions.len, self.exp_last.len): self.exp_last[j] = positions[j]

proc runs*(self: Player, kind: ControlKind, index: int): bool =
  ## The program has a control for this (1-based; the encoder: any).
  self.rt.control_at(kind, index) >= 0

proc restrict*(self: var Player, switches: openArray[bool], encoder: bool,
               pedals: openArray[bool]) =
  ## Run only the controls marked advanced; the program's others are ignored
  ## (their switches were made standard on the pedal).
  var mask = 0'u32
  for i, on in switches:
    if i < self.switch_ctl.len:
      if on and self.switch_ctl[i] >= 0: mask = mask or (1'u32 shl self.switch_ctl[i])
      elif not on:
        self.switch_ctl[i] = -1
        self.gest.set_doubletap(i, false)
  if encoder and self.encoder_ctl >= 0: mask = mask or (1'u32 shl self.encoder_ctl)
  elif not encoder: self.encoder_ctl = -1
  for j, on in pedals:
    if j < self.exp_ctl.len:
      if on and self.exp_ctl[j] >= 0: mask = mask or (1'u32 shl self.exp_ctl[j])
      elif not on: self.exp_ctl[j] = -1
  self.rt.enabled = mask
  self.rt.dirty = true

proc bridge_seed*(self: var Player, i: int, on: bool, value: int) =
  self.rt.bridge_seed(i, on, value)

proc bridge_update*(self: var Player, i: int, on: bool, value: int) =
  ## Standard switch i (0-based) is in this state now (pressed, set by MIDI, or
  ## by the program): the program's `switch` handlers run if it changed.
  self.rt.bridge_update(i, on, value)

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
    self.rt.switch_event(self.switch_ctl[e.switch], ev)

proc tick*(self: var Player, now: int64) =
  ## Fire what's due: held-back presses, holds, timers.
  var evs: seq[GestureEvent]
  self.gest.tick(now, evs)
  self.deliver(evs)
  self.rt.advance_to(now)

proc switch_edge*(self: var Player, i: int, down: bool, now: int64) =
  if i < 0 or i >= self.switch_ctl.len or self.switch_ctl[i] < 0: return
  self.tick(now)
  var evs: seq[GestureEvent]
  self.gest.edge(i, down, now, evs)
  self.deliver(evs)

proc encoder_rotate*(self: var Player, delta: int) =
  self.rt.encoder_event(self.encoder_ctl, EV_ROTATE, delta)

proc encoder_click*(self: var Player) =
  ## A click is recognised when the push is let go (a hold opens setup), so
  ## its release follows at once: what a press asked to undo on release (an
  ## action's release, a momentary push turning gear off) is sent then.
  self.rt.encoder_event(self.encoder_ctl, EV_CLICK)
  self.rt.encoder_event(self.encoder_ctl, EV_ENC_RELEASE)

proc expression_input*(self: var Player, j, position: int) =
  ## A pedal's 0..127 position, every pass: only real moves reach the program.
  if j < 0 or j >= self.exp_ctl.len or self.exp_ctl[j] < 0: return
  if abs(position - self.exp_last[j]) < ExpDeadband and
      not (position in [0, 127] and position != self.exp_last[j]):
    return
  self.exp_last[j] = position
  self.rt.expression_event(self.exp_ctl[j], EV_CHANGE, position)

proc midi_in*(self: var Player, m: MidiMsg) =
  case m.kind
  of MIDI_CC: self.rt.inbound(IE_CC, m.channel, int(m.data1), int(m.data2))
  of MIDI_PROGRAM_CHANGE: self.rt.inbound(IE_PC, m.channel, int(m.data1), 0)
  of MIDI_NOTE_ON: self.rt.inbound(IE_NOTE, m.channel, int(m.data1), int(m.data2))
  of MIDI_NOTE_OFF: self.rt.inbound(IE_NOTE, m.channel, int(m.data1), 0)

proc take_routed*(self: var Player): seq[tuple[msg: MidiMsg, output: int]] =
  ## What the program sent since the last call, as wire messages (a PC with
  ## a bank goes out as CC0, CC32, PC), each with where it goes (`OutBoth`,
  ## `OutUsb`, `OutDin`: its gear's `output`).
  for o in self.rt.sent:
    let ch = o.channel.clamp(1, 16)
    case o.kind
    of MK_CC: result.add (cc(ch, uint8(o.number), uint8(o.value)), o.output)
    of MK_NOTE:
      if o.value > 0: result.add (note_on(ch, uint8(o.number), uint8(o.value)), o.output)
      else: result.add (note_off(ch, uint8(o.number)), o.output)
    of MK_PC:
      if o.msb >= 0:
        result.add (cc(ch, 0, uint8(o.msb and 0x7F)), o.output)
        result.add (cc(ch, 32, uint8(o.lsb and 0x7F)), o.output)
      result.add (program_change(ch, uint8(o.number)), o.output)
    of MK_NONE: discard
  self.rt.sent.set_len(0)

proc take_midi*(self: var Player): seq[MidiMsg] =
  ## The same, without where each goes.
  for (m, _) in self.take_routed(): result.add m

proc next_due*(self: Player): int64 =
  ## When `tick` next has work, or -1 (lets the caller sleep).
  let a = self.gest.next_due
  let b = self.rt.next_due
  if a < 0: b elif b < 0: a else: min(a, b)

proc refresh(self: var Player) =
  if not self.rt.dirty: return
  self.rt.dirty = false
  for i, c in self.switch_ctl:
    if c >= 0:
      let l = self.rt.led(c)
      self.colors[i] = l.color
      self.blinks[i] = l.blink
      self.labels[i] = l.label

proc switch_led*(self: var Player, i: int, now: int64): Color =
  ## Switch i's colour now (blink applied; black if no control).
  if i < 0 or i >= self.switch_ctl.len or self.switch_ctl[i] < 0: return
  self.refresh()
  if self.blinks[i] and (now div BlinkMs) mod 2 == 1: return
  let c = self.colors[i]
  Color(r: uint8((c shr 16) and 0xFF), g: uint8((c shr 8) and 0xFF), b: uint8(c and 0xFF))

proc switch_rgb*(self: var Player, i: int): int =
  ## Switch i's colour as 0xRRGGBB, without blink (for the screen).
  if i < 0 or i >= self.switch_ctl.len: return 0
  self.refresh()
  self.colors[i]

proc copy_label*(self: var Player, i: int, dst: var openArray[char]) =
  ## Switch i's label into dst, NUL-padded and cut to fit; no allocation.
  for k in 0 ..< dst.len: dst[k] = '\0'
  if i < 0 or i >= self.switch_ctl.len: return
  self.refresh()
  for k in 0 ..< min(dst.len, self.labels[i].len): dst[k] = self.labels[i][k]

proc switch_label*(self: var Player, i: int): string =
  if i < 0 or i >= self.switch_ctl.len: return ""
  self.refresh()
  self.labels[i]
