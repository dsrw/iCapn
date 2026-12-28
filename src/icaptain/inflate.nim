## Raw deflate (RFC 1951) decoding: what the pedal keeps deflated (its saved
## rigs, `rig_store`, and the demo rigs, `demo_rigs_data`) back as it was.
##
## Written for this project from RFC 1951 (MIT, as the rest of it), decoding
## a symbol at a time by counting codes of each length, as zlib's puff.c
## does; no code from elsewhere. Small, and it allocates nothing: the caller
## gives it its `Inflater` (about 1.3 KB: the trees being decoded with) and
## says where the stream is and where its output goes:
##
## - the stream: up to IN_SPANS_MAX pieces read in turn (a saved rig's parts,
##   each in a flash sector of its own; a demo rig's one string);
## - the output: up to OUT_SPANS_MAX pieces filled in turn, in RAM (a config's
##   string, then a program's buffer), where its back-references read it again;
##   or through `sink` a 256-byte page at a time (to flash), the pieces then
##   saying where what's been written is read back from (its window is the
##   output already written, never a copy of its own).
##
## The stream is the whole of it: `inflate` runs to its last block (IS_DONE)
## or until it can't (IS_BAD, IS_SHORT, IS_OVER).

const
  IN_SPANS_MAX* = 16
  OUT_SPANS_MAX* = 4
  PAGE_BYTES* = 256

  LEN_BASE = [3'u16, 4, 5, 6, 7, 8, 9, 10, 11, 13, 15, 17, 19, 23, 27, 31, 35, 43, 51, 59,
              67, 83, 99, 115, 131, 163, 195, 227, 258]
  LEN_EXTRA = [0'u8, 0, 0, 0, 0, 0, 0, 0, 1, 1, 1, 1, 2, 2, 2, 2, 3, 3, 3, 3, 4, 4, 4, 4,
               5, 5, 5, 5, 0]
  DIST_BASE = [1'u16, 2, 3, 4, 5, 7, 9, 13, 17, 25, 33, 49, 65, 97, 129, 193, 257, 385,
               513, 769, 1025, 1537, 2049, 3073, 4097, 6145, 8193, 12289, 16385, 24577]
  DIST_EXTRA = [0'u8, 0, 0, 0, 1, 1, 2, 2, 3, 3, 4, 4, 5, 5, 6, 6, 7, 7, 8, 8, 9, 9, 10, 10,
                11, 11, 12, 12, 13, 13]
  CL_ORDER = [16'u8, 17, 18, 0, 8, 7, 9, 6, 10, 5, 11, 4, 12, 3, 13, 2, 14, 1, 15]

type
  Span* = object
    when defined(js): s*: seq[uint8]  ## (the editor's: no pointers in JS; the output's written here)
    else: p*: ptr UncheckedArray[uint8]
    len*: int

  Tree = object
    counts: array[16, uint16]       ## how many codes of each length
    symbols: array[288, uint16]     ## the symbols, in code order

  InflateStatus* = enum
    IS_DONE   ## the stream's last block decoded: `total` bytes out
    IS_BAD    ## not a raw deflate stream (or damaged)
    IS_SHORT  ## the stream ended before its last block did
    IS_OVER   ## more output than the pieces hold (or the sink took no more)

  PageSink* = proc (ctx: pointer, at: int, page: open_array[uint8]): bool {.nimcall.}
    ## Output bytes `at` .. `at` + 255 (the last page padded with 0xFF): written
    ## where `outs` reads them back from. False: it couldn't.

  Inflater* = object
    ins*: array[IN_SPANS_MAX, Span] ## the stream, in pieces
    in_count*: int
    outs*: array[OUT_SPANS_MAX, Span] ## the output, in pieces (with `sink`: read back from)
    out_count*: int
    out_room: int                   ## the outs' bytes, all told (as `inflate` starts)
    sink*: PageSink                 ## nil: the output's written into `outs`
    sink_ctx*: pointer
    total*: int                     ## bytes output so far
    in_k, in_at: int
    bits: uint32
    nbits: int
    ended: bool                     ## the stream ran out
    out_k, out_at: int
    page: array[PAGE_BYTES, uint8]
    page_at: int                    ## the output offset `page` starts at
    lit, dist: Tree
    lengths: array[288 + 32, uint8]

when defined(js):
  proc add_in*(z: var Inflater, s: seq[uint8]) =
    if s.len > 0 and z.in_count < IN_SPANS_MAX:
      z.ins[z.in_count] = Span(s: s, len: s.len)
      inc z.in_count

  proc add_out*(z: var Inflater, len: int) =
    ## Room for `len` bytes out (read back from `outs[k].s`).
    if len > 0 and z.out_count < OUT_SPANS_MAX:
      z.outs[z.out_count] = Span(s: new_seq[uint8](len), len: len)
      inc z.out_count
else:
  proc span*(p: pointer, len: int): Span =
    Span(p: cast[ptr UncheckedArray[uint8]](p), len: len)

  proc add_in*(z: var Inflater, p: pointer, len: int) =
    if len > 0 and z.in_count < IN_SPANS_MAX:
      z.ins[z.in_count] = span(p, len)
      inc z.in_count

  proc add_out*(z: var Inflater, p: pointer, len: int) =
    if len > 0 and z.out_count < OUT_SPANS_MAX:
      z.outs[z.out_count] = span(p, len)
      inc z.out_count

proc reset*(z: var Inflater) =
  ## Ready for another stream: no pieces in or out.
  z.in_count = 0
  z.out_count = 0
  z.sink = nil
  z.sink_ctx = nil

# --- bits in -----------------------------------------------------------------------

proc next_byte(z: var Inflater): int =
  while z.in_k < z.in_count:
    if z.in_at < z.ins[z.in_k].len:
      when defined(js): result = int(z.ins[z.in_k].s[z.in_at])
      else: result = int(z.ins[z.in_k].p[z.in_at])
      inc z.in_at
      return
    inc z.in_k
    z.in_at = 0
  z.ended = true
  0

proc need(z: var Inflater, n: int) =
  while z.nbits < n:
    z.bits = z.bits or (uint32(z.next_byte()) shl z.nbits)
    z.nbits += 8

proc take(z: var Inflater, n: int): int =
  ## The next `n` bits (n <= 16), least significant first.
  if n == 0: return 0
  z.need(n)
  result = int(z.bits and ((1'u32 shl n) - 1))
  z.bits = z.bits shr n
  z.nbits -= n

# --- bytes out ---------------------------------------------------------------------

proc room(z: Inflater): int = z.out_room

proc read_out(z: Inflater, pos: int): uint8 =
  ## Output byte `pos`, written already.
  if z.sink != nil and pos >= z.page_at: return z.page[pos - z.page_at]
  var p = pos
  for k in 0 ..< z.out_count:
    if p < z.outs[k].len:
      when defined(js): return z.outs[k].s[p]
      else: return z.outs[k].p[p]
    p -= z.outs[k].len
  0

proc flush(z: var Inflater): bool =
  ## The page so far, through the sink (the rest of it 0xFF).
  let n = z.total - z.page_at
  if n == 0: return true
  for k in n ..< PAGE_BYTES: z.page[k] = 0xFF
  if not z.sink(z.sink_ctx, z.page_at, z.page): return false
  z.page_at += n
  true

proc put(z: var Inflater, b: uint8): bool =
  if z.sink != nil:
    if z.total >= z.room: return false
    z.page[z.total - z.page_at] = b
    inc z.total
    if z.total - z.page_at == PAGE_BYTES: return z.flush()
    return true
  while z.out_k < z.out_count and z.out_at >= z.outs[z.out_k].len:
    inc z.out_k
    z.out_at = 0
  if z.out_k >= z.out_count: return false
  when defined(js): z.outs[z.out_k].s[z.out_at] = b
  else: z.outs[z.out_k].p[z.out_at] = b
  inc z.out_at
  inc z.total
  true

# --- Huffman codes -----------------------------------------------------------------

proc build(t: var Tree, lengths: open_array[uint8]): bool =
  ## The canonical code with these lengths (0: no code). False if there are
  ## more codes of some length than there's room for. (An incomplete code, a
  ## lone distance code say, is allowed.)
  for c in t.counts.mitems: c = 0
  for l in lengths: inc t.counts[l]
  t.counts[0] = 0
  var offs: array[16, uint16]
  var left = 1
  for l in 1 .. 15:
    left = left * 2 - int(t.counts[l])
    if left < 0: return false
    if l < 15: offs[l + 1] = offs[l] + t.counts[l]
  for s, l in lengths:
    if l != 0:
      t.symbols[offs[l]] = uint16(s)
      inc offs[l]
  true

proc decode(z: var Inflater, t: Tree): int =
  ## The next symbol in code `t` (-1: no such code). A bit at a time, as
  ## `take(1)` would (a byte read when none's left), kept in locals: the
  ## firmware's inflate is mostly this.
  var code = 0
  var first = 0
  var index = 0
  var bits = z.bits
  var nbits = z.nbits
  result = -1
  for l in 1 .. 15:
    if nbits == 0:
      bits = uint32(z.next_byte())
      nbits = 8
    code = code or int(bits and 1)
    bits = bits shr 1
    dec nbits
    let count = int(t.counts[l])
    if code - count < first:
      result = int(t.symbols[index + code - first])
      break
    index += count
    first = (first + count) shl 1
    code = code shl 1
  z.bits = bits
  z.nbits = nbits

proc fixed_trees(z: var Inflater) =
  for s in 0 ..< 288:
    z.lengths[s] = (if s < 144: 8'u8 elif s < 256: 9'u8 elif s < 280: 7'u8 else: 8'u8)
  discard z.lit.build(z.lengths.to_open_array(0, 287))
  for s in 0 ..< 30: z.lengths[s] = 5
  discard z.dist.build(z.lengths.to_open_array(0, 29))

proc dynamic_trees(z: var Inflater): bool =
  let nlit = z.take(5) + 257
  let ndist = z.take(5) + 1
  let ncode = z.take(4) + 4
  if nlit > 286 or ndist > 30: return false
  for k in 0 ..< 19: z.lengths[k] = 0
  for k in 0 ..< ncode: z.lengths[CL_ORDER[k]] = uint8(z.take(3))
  if not z.lit.build(z.lengths.to_open_array(0, 18)): return false   # (the code lengths' code)
  var n = 0
  while n < nlit + ndist:
    let sym = z.decode(z.lit)
    if sym < 0 or z.ended: return false
    if sym < 16:
      z.lengths[n] = uint8(sym)
      inc n
    else:
      var rep = 0
      var v = 0'u8
      case sym
      of 16:
        if n == 0: return false
        v = z.lengths[n - 1]
        rep = 3 + z.take(2)
      of 17: rep = 3 + z.take(3)
      else: rep = 11 + z.take(7)
      if n + rep > nlit + ndist: return false
      for k in 0 ..< rep:
        z.lengths[n] = v
        inc n
  if z.lengths[256] == 0: return false              # (no end of block)
  z.lit.build(z.lengths.to_open_array(0, nlit - 1)) and
    z.dist.build(z.lengths.to_open_array(nlit, nlit + ndist - 1))

proc codes(z: var Inflater): InflateStatus =
  ## A block's symbols, to its end.
  while true:
    let sym = z.decode(z.lit)
    if z.ended: return IS_SHORT
    if sym < 0: return IS_BAD
    if sym < 256:
      if not z.put(uint8(sym)): return IS_OVER
    elif sym == 256:
      return IS_DONE
    else:
      let li = sym - 257
      if li >= 29: return IS_BAD
      let len = int(LEN_BASE[li]) + z.take(int(LEN_EXTRA[li]))
      let ds = z.decode(z.dist)
      if ds < 0 or ds >= 30: return IS_BAD
      let dist = int(DIST_BASE[ds]) + z.take(int(DIST_EXTRA[ds]))
      if z.ended: return IS_SHORT
      if dist > z.total: return IS_BAD
      for k in 0 ..< len:
        if not z.put(z.read_out(z.total - dist)): return IS_OVER

proc stored(z: var Inflater): InflateStatus =
  z.bits = 0                                        # (to a byte boundary)
  z.nbits = 0
  let len = z.next_byte() or (z.next_byte() shl 8)
  let nlen = z.next_byte() or (z.next_byte() shl 8)
  if z.ended: return IS_SHORT
  if (len xor 0xFFFF) != nlen: return IS_BAD
  for k in 0 ..< len:
    let b = z.next_byte()
    if z.ended: return IS_SHORT
    if not z.put(uint8(b)): return IS_OVER
  IS_DONE

proc inflate*(z: var Inflater): InflateStatus =
  ## The stream in `ins`, decoded into `outs` (or through `sink`).
  z.in_k = 0
  z.in_at = 0
  z.bits = 0
  z.nbits = 0
  z.ended = false
  z.out_k = 0
  z.out_at = 0
  z.total = 0
  z.page_at = 0
  z.out_room = 0
  for k in 0 ..< z.out_count: z.out_room += z.outs[k].len
  while true:
    let last = z.take(1)
    let kind = z.take(2)
    if z.ended: return IS_SHORT
    let r = case kind
      of 0: z.stored()
      of 1:
        z.fixed_trees()
        z.codes()
      of 2:
        if z.dynamic_trees(): z.codes() else: IS_BAD
      else: IS_BAD
    if r != IS_DONE: return r
    if last == 1: break
  if z.sink != nil and not z.flush(): return IS_OVER
  IS_DONE
