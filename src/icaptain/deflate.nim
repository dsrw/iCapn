## Raw deflate (RFC 1951) encoding, small: what the pedal's own Save rig keeps
## (`rig_store`), read back by `inflate`. (The editor's rigs come deflated by
## the browser, `CompressionStream('deflate-raw')`, and the demo rigs by zlib,
## `tools/demo_rigs.nim`: either inflates the same.)
##
## Written for this project from RFC 1951 (MIT, as the rest of it). LZ77 over
## a hash of three bytes with a short chain (`WINDOW` back), then one block in
## the fixed Huffman code, or stored blocks if that would be bigger: no code
## tables to build or send, at a few percent more than zlib's best on a rig.
## The input is up to IN_PIECES pieces read as one (a saved rig's head, its
## config in RAM, its program in flash); the output goes to `emit` a piece at
## a time, or nowhere (to count it first: the same input always deflates the same).

const
  IN_PIECES* = 4
  HASH_BITS = 11
  WINDOW = 4096                     ## how far back a match may start
  MAX_CHAIN = 24                    ## matches tried at each place
  MIN_MATCH = 3
  MAX_MATCH = 258
  STORED_MAX = 65535                ## a stored block's most
  OUT_CHUNK = 256

  LEN_BASE = [3, 4, 5, 6, 7, 8, 9, 10, 11, 13, 15, 17, 19, 23, 27, 31, 35, 43, 51, 59,
              67, 83, 99, 115, 131, 163, 195, 227, 258]
  LEN_EXTRA = [0, 0, 0, 0, 0, 0, 0, 0, 1, 1, 1, 1, 2, 2, 2, 2, 3, 3, 3, 3, 4, 4, 4, 4,
               5, 5, 5, 5, 0]
  DIST_BASE = [1, 2, 3, 4, 5, 7, 9, 13, 17, 25, 33, 49, 65, 97, 129, 193, 257, 385,
               513, 769, 1025, 1537, 2049, 3073, 4097, 6145, 8193, 12289, 16385, 24577]
  DIST_EXTRA = [0, 0, 0, 0, 1, 1, 2, 2, 3, 3, 4, 4, 5, 5, 6, 6, 7, 7, 8, 8, 9, 9, 10, 10,
                11, 11, 12, 12, 13, 13]

type
  Emit* = proc (ctx: pointer, data: open_array[uint8]): bool {.nimcall.}
    ## The next bytes of the stream. False: it couldn't take them (the deflate stops).

  Piece = object
    when defined(js): s: seq[uint8]  ## (the editor's: no pointers in JS)
    else: p: ptr UncheckedArray[uint8]
    len: int

  Deflater* = object
    pieces: array[IN_PIECES, Piece]
    count: int
    n*: int                         ## the input's length, all pieces
    emit*: Emit                     ## nil: only counted
    ctx*: pointer
    out_len*: int                   ## bytes of stream so far
    failed*: bool                   ## `emit` said no
    bitbuf: uint32
    nbits: int
    buf: array[OUT_CHUNK, uint8]
    fill: int

when defined(js):
  proc add*(d: var Deflater, s: seq[uint8]) =
    ## A piece more of the input (the editor's: a copy).
    if s.len > 0 and d.count < IN_PIECES:
      d.pieces[d.count] = Piece(s: s, len: s.len)
      inc d.count
      d.n += s.len
else:
  proc add*(d: var Deflater, p: pointer, len: int) =
    ## A piece more of the input (read in place: it must stay there).
    if len > 0 and d.count < IN_PIECES:
      d.pieces[d.count] = Piece(p: cast[ptr UncheckedArray[uint8]](p), len: len)
      inc d.count
      d.n += len

proc at(d: Deflater, i: int): uint8 {.inline.} =
  var i = i
  for k in 0 ..< d.count:
    if i < d.pieces[k].len:
      when defined(js): return d.pieces[k].s[i]
      else: return d.pieces[k].p[i]
    i -= d.pieces[k].len
  0

# --- bits out ----------------------------------------------------------------------

proc out_byte(d: var Deflater, b: uint8) =
  inc d.out_len
  if d.emit == nil: return
  d.buf[d.fill] = b
  inc d.fill
  if d.fill == OUT_CHUNK:
    if not d.failed and not d.emit(d.ctx, d.buf): d.failed = true
    d.fill = 0

proc bits(d: var Deflater, v, n: int) =
  ## `n` bits of `v`, least significant first.
  d.bitbuf = d.bitbuf or (uint32(v) shl d.nbits)
  d.nbits += n
  while d.nbits >= 8:
    d.out_byte(uint8(d.bitbuf and 0xFF))
    d.bitbuf = d.bitbuf shr 8
    d.nbits -= 8

proc code(d: var Deflater, c, n: int) =
  ## A Huffman code: its most significant bit first.
  var r = 0
  for k in 0 ..< n:
    if (c and (1 shl k)) != 0: r = r or (1 shl (n - 1 - k))
  d.bits(r, n)

proc align(d: var Deflater) =
  if d.nbits > 0: d.bits(0, 8 - d.nbits)

proc finish_out(d: var Deflater) =
  d.align()
  if d.emit != nil and d.fill > 0:
    if not d.failed and not d.emit(d.ctx, d.buf.to_open_array(0, d.fill - 1)): d.failed = true
    d.fill = 0

proc literal(d: var Deflater, c: int) =
  if c < 144: d.code(0x30 + c, 8)
  elif c < 256: d.code(0x190 + c - 144, 9)
  elif c < 280: d.code(c - 256, 7)
  else: d.code(0xC0 + c - 280, 8)

proc match(d: var Deflater, len, dist: int) =
  var li = 28
  while LEN_BASE[li] > len: dec li
  d.literal(257 + li)
  d.bits(len - LEN_BASE[li], LEN_EXTRA[li])
  var di = 29
  while DIST_BASE[di] > dist: dec di
  d.code(di, 5)
  d.bits(dist - DIST_BASE[di], DIST_EXTRA[di])

# --- LZ77 --------------------------------------------------------------------------

proc hash(d: Deflater, i: int): int {.inline.} =
  ((int(d.at(i)) shl 10) xor (int(d.at(i + 1)) shl 5) xor int(d.at(i + 2))) and
    ((1 shl HASH_BITS) - 1)

proc fixed_block(d: var Deflater) =
  ## The whole input as one block of the fixed code.
  var head = new_seq[uint16](1 shl HASH_BITS)     # a place + 1 (0: none)
  var prev = new_seq[uint16](WINDOW)
  template insert(i: int) =
    if i + 2 < d.n:
      let h = d.hash(i)
      prev[i and (WINDOW - 1)] = head[h]
      head[h] = uint16(i + 1)
  d.bits(1, 1)                                    # the last block,
  d.bits(1, 2)                                    # in the fixed code
  var i = 0
  while i < d.n:
    var best = 0
    var best_dist = 0
    if i + 2 < d.n:
      let most = min(MAX_MATCH, d.n - i)
      var cand = int(head[d.hash(i)])
      var chain = MAX_CHAIN
      var last = i
      while cand > 0 and chain > 0:
        let c = cand - 1
        if c >= last or i - c > WINDOW: break     # (a slot since reused, or too far)
        last = c
        var l = 0
        while l < most and d.at(c + l) == d.at(i + l): inc l
        if l > best:
          best = l
          best_dist = i - c
          if l == most: break
        cand = int(prev[c and (WINDOW - 1)])
        dec chain
    if best >= MIN_MATCH:
      d.match(best, best_dist)
      for j in i ..< i + best: insert(j)
      i += best
    else:
      d.literal(int(d.at(i)))
      insert(i)
      inc i
  d.literal(256)

proc stored_blocks(d: var Deflater) =
  var i = 0
  while true:
    let n = min(STORED_MAX, d.n - i)
    d.bits(ord(i + n >= d.n), 1)
    d.bits(0, 2)
    d.align()
    for b in [n and 0xFF, n shr 8, (n xor 0xFFFF) and 0xFF, (n xor 0xFFFF) shr 8]:
      d.out_byte(uint8(b))
    for k in i ..< i + n: d.out_byte(d.at(k))
    i += n
    if i >= d.n: break

proc restart(d: var Deflater) =
  d.out_len = 0
  d.bitbuf = 0
  d.nbits = 0
  d.fill = 0
  d.failed = false

proc deflate*(d: var Deflater, stored_only = false): int =
  ## The input deflated (to `emit`, or only counted): the stream's length (-1:
  ## `emit` failed). In the fixed code, or stored if that's smaller.
  let stored_len = d.n + 5 * max(1, (d.n + STORED_MAX - 1) div STORED_MAX)
  var use_stored = stored_only
  if not use_stored:
    let e = d.emit
    d.emit = nil                                  # counted first: which is smaller
    d.restart()
    d.fixed_block()
    d.align()
    d.emit = e
    use_stored = d.out_len > stored_len
    if e == nil: return (if use_stored: stored_len else: d.out_len)
  d.restart()
  if use_stored: d.stored_blocks() else: d.fixed_block()
  d.finish_out()
  if d.failed: -1 else: d.out_len
