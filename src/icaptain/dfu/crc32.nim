## CRC-32/ISO-HDLC (the "zlib"/PNG CRC): reflected, polynomial 0xEDB88320, init
## and final-XOR 0xFFFFFFFF. Known-answer: `"123456789"` -> 0xCBF43926.
##
## Pure and allocation-free on the hot path: a 16-entry table (a nibble at a
## time: 64 bytes of flash, not a byte table's 1 KB, for about twice the work a
## byte, which nothing here notices: FIRMWARE-CHANGES 106) plus a streaming
## `crc32_update` so the bootloader can CRC a whole slot one page at a time, and
## a one-shot `crc32` for buffers. Compiled into both the app and the bootloader.

const CRC32_POLY = 0xEDB88320'u32

proc build_table(): array[16, uint32] =
  for n in 0'u32 ..< 16'u32:
    var c = n
    for _ in 0 ..< 4:
      if (c and 1'u32) != 0'u32:
        c = CRC32_POLY xor (c shr 1)
      else:
        c = c shr 1
    result[int(n)] = c

const CRC32_TABLE = build_table()

proc crc32_update*(crc: uint32, data: open_array[uint8]): uint32 =
  ## Fold `data` into a running CRC. `crc` is the internal (already-inverted)
  ## accumulator, so start a stream with `0xFFFFFFFF` and finish by XORing the
  ## result with `0xFFFFFFFF` (or use `crc32_begin`/`crc32_finish`).
  result = crc
  for b in data:
    result = result xor uint32(b)
    result = CRC32_TABLE[int(result and 0xF'u32)] xor (result shr 4)
    result = CRC32_TABLE[int(result and 0xF'u32)] xor (result shr 4)

const CRC32_INIT* = 0xFFFFFFFF'u32

proc crc32_finish*(crc: uint32): uint32 =
  ## Apply the final XOR to a running accumulator.
  crc xor 0xFFFFFFFF'u32

proc crc32*(data: open_array[uint8]): uint32 =
  ## One-shot CRC-32/ISO-HDLC over `data`.
  crc32_finish(crc32_update(CRC32_INIT, data))
