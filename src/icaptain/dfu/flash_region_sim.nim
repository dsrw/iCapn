## In-memory NOR-flash model (included by `flash_region.nim` on host builds).
##
## Faithfully models the RP2040's flash so the host tests catch the bugs that
## would brick a real device:
##   * erase works per 4 KB sector and sets bytes to 0xFF;
##   * program works per 256 B page and can only CLEAR bits (AND into the existing
##     bytes) — a program that would require a 0->1 without a prior erase trips a
##     `doAssert`, exactly like trying to re-program un-erased NOR;
##   * reads are any alignment.
##
## `flash_region.nim` already `import`s `./layout`, so the layout constants are in
## scope here (this file is textually included into that module).

const FLASH_SIM_LEN = int(META_OFFSET + META_LEN) ## sized to cover the whole map

var g_flash: seq[uint8]
var flash_sim_erases*: seq[tuple[at, len: uint32]]
  ## Each erase, as asked (the tests clear it): on the pedal, a call for an
  ## aligned 64 KB is one block erase.

proc flash_sim_reset*() =
  ## Reset the whole modeled flash to the erased state (0xFF). Call between tests.
  g_flash = new_seq[uint8](FLASH_SIM_LEN)
  for i in 0 ..< FLASH_SIM_LEN: g_flash[i] = 0xFF'u8

template ready() =
  if g_flash.len == 0: flash_sim_reset()   # a blank (erased) chip, the first time it's used

proc region_erase*(offset, len: uint32) =
  ## Erase [offset, offset+len) to 0xFF. offset and len MUST be 4 KB-aligned.
  ready()
  do_assert offset mod SECTOR_LEN == 0'u32, "erase offset must be 4 KB-sector aligned"
  do_assert len mod SECTOR_LEN == 0'u32, "erase len must be 4 KB-sector aligned"
  let o = int(offset)
  let n = int(len)
  do_assert o + n <= g_flash.len, "erase out of range"
  flash_sim_erases.add (offset, len)
  for i in 0 ..< n: g_flash[o + i] = 0xFF'u8

proc region_program*(offset: uint32, src: open_array[uint8]) =
  ## Program `src` at `offset`. offset MUST be page-aligned, src.len a multiple of
  ## 256. Models NOR: only clears bits, and trips if a 0->1 is required.
  ready()
  do_assert offset mod PAGE_LEN == 0'u32, "program offset must be 256 B-page aligned"
  do_assert src.len mod int(PAGE_LEN) == 0, "program length must be a multiple of 256"
  let o = int(offset)
  do_assert o + src.len <= g_flash.len, "program out of range"
  for i in 0 ..< src.len:
    let existing = g_flash[o + i]
    let want = src[i]
    # A set bit in `want` where `existing` is 0 cannot be programmed without an
    # erase first. Tripping here is what surfaces "program without erase" bugs.
    do_assert (want and not existing) == 0'u8,
      "program requires a 0->1 (missing erase) at offset " & $(o + i)
    g_flash[o + i] = existing and want

proc region_read*(offset: uint32, dst: var open_array[uint8]) =
  ## Copy dst.len bytes from `offset` (any alignment).
  ready()
  let o = int(offset)
  do_assert o + dst.len <= g_flash.len, "read out of range"
  for i in 0 ..< dst.len: dst[i] = g_flash[o + i]

proc region_ptr*(offset: uint32): pointer =
  ## The model's bytes at `offset`, read in place.
  ready()
  addr g_flash[int(offset)]

# --- test-only helpers -------------------------------------------------------

proc flash_sim_seed*(offset: uint32, bytes: open_array[uint8]) =
  ## Write bytes straight into the model, bypassing the NOR program rules. For
  ## seeding a known state in tests (e.g. a half-written/garbage page).
  ready()
  let o = int(offset)
  do_assert o + bytes.len <= g_flash.len, "seed out of range"
  for i in 0 ..< bytes.len: g_flash[o + i] = bytes[i]

proc flash_sim_peek*(offset: uint32, len: int): seq[uint8] =
  ## Read a copy of `len` bytes from the model for inspection.
  ready()
  result = new_seq[uint8](len)
  let o = int(offset)
  do_assert o + len <= g_flash.len, "peek out of range"
  for i in 0 ..< len: result[i] = g_flash[o + i]
