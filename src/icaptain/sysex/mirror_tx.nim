## Mirror mode's sender (MIRROR.md): core0 takes core1's record stream from
## `xcore.mirror_ring` and sends it to the editor that asked (MIRROR_SUB) as
## MIRROR frames: the frame's seq is the stream's epoch, its body the offset of
## its first byte in that stream (num5), then the bytes.
##
## At the lowest priority, as MIRROR_TEST: last in core0's pass, one frame a
## pass at most, and only when USB takes it at once (`midi_try_send`: it never
## waits; a frame it couldn't send is tried again next pass, whole). Bytes wait
## up to `FLUSH_MS` for more to fill a frame. A marker in the ring (the top bit
## set) is core0's: a stream's start (its epoch follows) begins a new frame at
## offset 0; a gap goes out as the stream's GAP record.
##
## Core1 records only while an editor wants the stream (`set_mirror_want`: a
## request number, 0 for none): a new request makes it start a new stream (a
## new epoch: its preloads, then a SYNC), and so does a gap. On a new request
## core0 drops what's in the ring and skips to the next stream's start.

import ../[core, xcore]
import ./codec
from ../mirror import OP_GAP
import ../dfu/crc32

const
  FRAME_DATA* = 96       ## the most stream bytes a frame carries (USB took 18 KB/s of
                         ## 96-byte frames, one a pass, from a real pedal: MIRROR.md)
  FRAME_MAX = 6 + 5 + FRAME_DATA + CHECK_LEN + 1
  FLUSH_MS* = 10'u32     ## bytes wait this long for more before going in a short frame

type MirrorTx* = object
  on*: bool              ## an editor wants the stream
  port*: MidiPort        ## ...on this port
  lease_ms*: uint32      ## it lapses this long after the editor's last frame (0: never)
  heard*: uint32         ## the editor's last frame
  epoch*: uint8          ## the stream being sent (0: none yet)
  req*: uint32           ## the last request core1 was given (`set_mirror_want`)
  skipping: bool         ## dropping the ring's bytes till a stream starts
  offset: uint32         ## its bytes sent so far
  frame: array[FRAME_MAX, uint8]
  flen: int              ## a frame made, not gone yet
  waiting: bool          ## bytes are waiting for a frame...
  since: uint32          ## ...since then
  frames*, no_room*: int ## counts: frames sent, tries USB had no room for

proc start*(t: var MirrorTx, port: MidiPort, lease_s: int, now: uint32, over = false) =
  ## An editor wants the stream (again: its lease renewed). A new one, or
  ## `over` (its mirror lost its place), gets a new stream from its start.
  if not t.on or over or port != t.port:
    t.req = (if t.req >= 0x3FFFFFFF'u32: 1'u32 else: t.req + 1)
    ring_take(mirror_ring, ring_avail(mirror_ring))   # (first: core1's new stream comes after)
    set_mirror_want(t.req)
    t.skipping = true
    t.flen = 0
    t.waiting = false
  t.on = true
  t.port = port
  t.lease_ms = uint32(lease_s) * 1000
  t.heard = now

proc stop*(t: var MirrorTx) =
  t.on = false
  t.flen = 0
  set_mirror_want(0)

proc make_frame(t: var MirrorTx, n: int, gap: bool) =
  ## The next `n` stream bytes in the ring (and a GAP after them), as a frame.
  var i = 0
  template add(b: uint8) =
    t.frame[i] = b
    inc i
  add 0xF0
  for b in SYSEX_ID: add b
  add CMD_MIRROR
  add t.epoch and 0x7F
  for k in 0 ..< 5: add uint8((t.offset shr (7 * k)) and 0x7F)
  for k in 0 ..< n: add ring_peek(mirror_ring, k)
  if gap: add OP_GAP
  let check = crc32(t.frame.to_open_array(4, i - 1))
  for k in 0 ..< CHECK_LEN: add uint8((check shr (7 * k)) and 0x7F)
  add 0xF7
  t.flen = i
  t.offset += uint32(n + ord(gap))

proc pump*[H](t: var MirrorTx, hal: var H, now: uint32) =
  ## Core0, last in its pass: a frame, if one can go now.
  if t.flen > 0:
    if not hal.midi_try_send(t.frame.to_open_array(0, t.flen - 1), t.port):
      inc t.no_room
      return
    inc t.frames
    t.flen = 0
  if not t.on: return
  var avail = ring_avail(mirror_ring)
  if t.skipping:                          # (to the start of a stream)
    var k = 0
    while k < avail and ring_peek(mirror_ring, k) != RING_SEGMENT: inc k
    ring_take(mirror_ring, k)
    if k == avail: return
    t.skipping = false
    avail -= k
  if avail == 0:
    t.waiting = false
    return
  let first = ring_peek(mirror_ring, 0)
  if first == RING_SEGMENT:
    if avail < 2: return
    t.epoch = ring_peek(mirror_ring, 1)
    t.offset = 0
    ring_take(mirror_ring, 2)
    return
  var n = 0
  var marker = false
  while n < avail and n < FRAME_DATA:
    if (ring_peek(mirror_ring, n) and 0x80'u8) != 0:
      marker = true
      break
    inc n
  let gap = n == 0 and first == RING_GAP
  if not gap:
    if not t.waiting:
      t.waiting = true
      t.since = now
    if n < FRAME_DATA and not marker and now - t.since < FLUSH_MS: return # (more may come)
  t.make_frame(n, gap)
  ring_take(mirror_ring, n + ord(gap))
  t.waiting = avail > n + ord(gap)        # (what's left has waited already)
  if hal.midi_try_send(t.frame.to_open_array(0, t.flen - 1), t.port):
    inc t.frames
    t.flen = 0
  else:
    inc t.no_room
