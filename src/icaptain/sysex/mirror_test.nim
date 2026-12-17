## MIRROR_TEST: how fast can the pedal stream to the editor, with nothing it
## does now slowed down? (MIRROR.md) The editor asks for N bytes in frames of a
## given size; core0 sends them as MIRROR frames of a test pattern, at the
## lowest priority: after everything else in its pass, a whole frame at a time,
## and only when the USB MIDI FIFO takes it at once (`midi_try_send`: never
## waiting). The last frame (offset = N) carries the pedal's counts.
##
## Harmless to ship: nothing runs unless asked, it ends by itself, and a new
## MIRROR_TEST (N = 0: stop) replaces one running.

import ../core
import ./[codec, receiver]

const
  MIRROR_TEST_MAX* = 16 * 1024 * 1024 ## the most one test sends
  FRAME_DATA_MAX* = 240               ## the most data bytes a frame carries
  FRAME_OVERHEAD* = 6 + 5 + 5 + 1     ## F0, ID, cmd, seq; offset(5); check(5); F7

type MirrorTest* = object
  on*: bool
  port*: MidiPort
  total, offset: int
  frame_data: int        ## data bytes a frame
  per_pass: int          ## frames a pass, at most
  started_ms: uint32
  frames, no_room, passes: int
  frame: seq[uint8]      ## the next frame, made once and tried until it goes

proc start*(t: var MirrorTest, total, frame_bytes, per_pass: int, port: MidiPort,
            now: uint32) =
  ## `frame_bytes`: each frame's whole length on the wire (data + FRAME_OVERHEAD).
  t = MirrorTest(on: total > 0, port: port, total: min(total, MIRROR_TEST_MAX),
                 frame_data: clamp(frame_bytes - FRAME_OVERHEAD, 1, FRAME_DATA_MAX),
                 per_pass: clamp(per_pass, 1, 64), started_ms: now)

proc make_frame(t: var MirrorTest, now: uint32) =
  var body: seq[uint8]
  body.put_num(uint32(t.offset), 5)
  if t.offset >= t.total:
    # The end: what the pedal saw.
    body.put_num(now - t.started_ms, 5)
    body.put_num(uint32(t.frames), 5)
    body.put_num(uint32(t.no_room), 5)
    body.put_num(uint32(t.passes), 5)
  else:
    let n = min(t.frame_data, t.total - t.offset)
    for i in 0 ..< n: body.add uint8((t.offset + i) and 0x7F)   # (the receiver checks it)
  t.frame = reply(CMD_MIRROR, 0, body)

proc pump*[H](t: var MirrorTest, hal: var H, now: uint32) =
  ## Core0, last in its pass: send what fits now, up to `per_pass` frames.
  if not t.on: return
  inc t.passes
  for _ in 1 .. t.per_pass:
    if t.frame.len == 0: t.make_frame(now)
    if not hal.midi_try_send(t.frame, t.port):
      inc t.no_room
      return
    inc t.frames
    let last = t.offset >= t.total
    t.offset = min(t.total, t.offset + t.frame_data)
    t.frame.set_len(0)
    if last:
      t.on = false
      return
