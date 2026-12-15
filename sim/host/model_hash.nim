## A hash of a whole object graph, field by field (private fields too): the
## mirror harness compares core1's state on the recording and the replaying
## copies with it after every pass (MIRROR.md). Pointers and procs are skipped
## (they differ between copies and say nothing about the state).

import std/typetraits

proc mix(h: var uint32, b: uint8) {.inline.} =
  h = (h xor uint32(b)) * 16777619'u32

proc mix_raw[T](h: var uint32, x: T) =
  var x = x
  let p = cast[ptr UncheckedArray[uint8]](addr x)
  for i in 0 ..< sizeof(T): h.mix p[i]

proc hash_into*[T](h: var uint32, x: T) =
  when T is distinct:
    hash_into(h, distinct_base(T)(x))
  elif T is ref:
    if x == nil: h.mix 0
    else:
      h.mix 1
      hash_into(h, x[])
  elif T is ptr or T is pointer or T is proc or T is cstring:
    discard
  elif T is string:
    h.mix_raw(x.len)
    for c in x: h.mix uint8(ord(c))
  elif T is seq or T is array:
    h.mix_raw(x.len)
    for v in x: hash_into(h, v)
  elif T is object or T is tuple:
    for _, v in field_pairs(x): hash_into(h, v)
  else:
    h.mix_raw(x)

proc model_hash*[T](x: T): uint32 =
  result = 2166136261'u32
  hash_into(result, x)
