## Raw deflate (RFC 1951) with the system's zlib, at its best (level 9): what
## tools/demo_rigs.nim keeps the demo rigs as. The pedal inflates them with its
## own decoder (`src/icaptain/inflate.nim`). Links -lz.

{.passl: "-lz".}

type
  ZStream {.importc: "z_stream", header: "<zlib.h>", bycopy.} = object
    next_in: ptr uint8
    avail_in: cuint
    total_in: culong
    next_out: ptr uint8
    avail_out: cuint
    total_out: culong

const
  Z_FINISH = 4.cint
  Z_STREAM_END = 1.cint
  Z_DEFLATED = 8.cint
  Z_DEFAULT_STRATEGY = 0.cint

let zlib_version {.importc: "ZLIB_VERSION", header: "<zlib.h>", nodecl.}: cstring

proc deflate_init2(s: ptr ZStream, level, meth, window_bits, mem_level, strategy: cint,
                   version: cstring, size: cint): cint {.importc: "deflateInit2_", header: "<zlib.h>".}
proc deflate_run(s: ptr ZStream, flush: cint): cint {.importc: "deflate", header: "<zlib.h>".}
proc deflate_end(s: ptr ZStream): cint {.importc: "deflateEnd", header: "<zlib.h>".}

proc deflate_raw*(data: string, level = 9): string =
  ## `data` as a raw deflate stream (no zlib header or checksum).
  var s: ZStream
  zero_mem(addr s, sizeof(s))
  do_assert deflate_init2(addr s, cint(level), Z_DEFLATED, -15, 9, Z_DEFAULT_STRATEGY,
                          zlib_version, cint(sizeof(ZStream))) == 0
  result = new_string(data.len + data.len div 8 + 64)
  s.next_in = cast[ptr uint8](data.cstring)
  s.avail_in = cuint(data.len)
  s.next_out = cast[ptr uint8](addr result[0])
  s.avail_out = cuint(result.len)
  do_assert deflate_run(addr s, Z_FINISH) == Z_STREAM_END
  result.set_len(int(s.total_out))
  discard deflate_end(addr s)
