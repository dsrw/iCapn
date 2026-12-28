## Raw deflate of text, for the rig's source as the pedal keeps it (`document.split`: the
## stored source's SOURCE_DEFLATE form, UNIFIED-CONFIG.md), so a whole rig's document fits the
## config's 16 KB with its settings: the pedal never reads it, only keeps it and hands it back.
## On the pedal's own encoder and decoder (`deflate`, `inflate`), in the editor's JS too.

import ../[deflate, inflate]

var packed_out: seq[uint8]    ## (`collect`'s: the deflater's output, a piece at a time)

proc collect(ctx: pointer, data: open_array[uint8]): bool {.nimcall.} =
  for b in data: packed_out.add b
  true

proc deflate_text*(text: string): string =
  ## `text`, raw deflated.
  var bytes = new_seq[uint8](text.len)
  for i, c in text: bytes[i] = uint8(ord(c))
  var d: Deflater
  when defined(js): d.add(bytes)
  else:
    if bytes.len > 0: d.add(bytes[0].addr, bytes.len)
  packed_out.set_len 0
  d.emit = collect
  discard d.deflate()
  result = new_string_of_cap(packed_out.len)
  for b in packed_out: result.add char(b)
  packed_out.set_len 0

proc inflate_text*(stream: string): string =
  ## A raw deflate stream as text again. Raises ValueError when it's damaged.
  var input = new_seq[uint8](stream.len)
  for i, c in stream: input[i] = uint8(ord(c))
  var room = max(4096, input.len * 8)
  while input.len > 0 and room <= 1 shl 22:
    var z: Inflater
    var outb: seq[uint8]
    when defined(js):
      z.add_in(input)
      z.add_out(room)
    else:
      outb = new_seq[uint8](room)
      z.add_in(input[0].addr, input.len)
      z.add_out(outb[0].addr, room)
    case z.inflate()
    of IS_DONE:
      when defined(js): outb = z.outs[0].s
      result = new_string(z.total)
      for i in 0 ..< z.total: result[i] = char(outb[i])
      return
    of IS_OVER: room *= 2
    else: break
  raise new_exception(ValueError, "the rig's source is damaged (it doesn't inflate)")
