# Execution: code is decoded once into blocks of `DOp`s (cached per 256-byte
# page of bootrom, SRAM and flash, dropped when that memory is written), and a
# block runs without the per-instruction checks when it provably finishes
# before the next clock alarm, `stop_nanos` and the instruction budget, and
# before anything could need an interrupt check: a block ends at every
# instruction that can change the flow or the interrupt state, and leaves early
# after any peripheral access or a store into code. Otherwise it runs one
# instruction at a time with upstream's per-instruction rules. Either way the
# results, cycle counts and clock are upstream's `executeBatch`'s.

proc init_code_cache(e: var Emu) =
  e.code_flag = new_seq[uint8](CodePages)
  e.page_map = new_seq[int32](CodePages)
  for p in e.page_map.mitems: p = -1
  e.blocks = @[]
  e.ops = @[]
  e.maps = @[]
  e.scratch.first = -1

proc page_id(a: uint32): int {.inline.} =
  if a < BootromWords * 4: int(a shr PageShift)
  elif in_sram(a): SramPage0 + int((a - RamStart) shr PageShift)
  elif in_flash(a): FlashPage0 + int((a - FlashStart) shr PageShift)
  else: -1

proc flush_code*(e: var Emu) =
  for p in 0 ..< CodePages:
    e.code_flag[p] = 0
    e.page_map[p] = -1
  e.maps.set_len(0)
  e.blocks.set_len(0)
  e.ops.set_len(0)
  e.exit_block = true
  e.code_dirty = true

proc clear_page_map(e: var Emu, p: int) =
  let mi = e.page_map[p]
  if mi >= 0:
    for x in e.maps[mi].mitems:
      if x > 0:
        e.blocks[x - 1].valid = false
        x = 0

# Memory in code page `p` changed: drop the blocks that cover it (those starting
# in it or in the page before), and leave the block running now.
proc code_page_written(e: var Emu, p: int) =
  e.clear_page_map(p)
  e.code_flag[p] = 0
  if p > 0: e.clear_page_map(p - 1)
  e.exit_block = true
  e.code_dirty = true

proc code_written(e: var Emu, a: uint32) =
  let p = page_id(a)
  if p >= 0 and e.code_flag[p] != 0: e.code_page_written(p)

# ---- decoding ----

proc op_cycles_max(o: DOp, opcode: uint32): int32 =
  case o.h
  of op_ldr_imm, op_ldr_sp_imm, op_ldr_lit, op_ldr_reg, op_ldrb_imm, op_ldrb_reg, op_ldrh_imm,
     op_ldrh_reg, op_ldrsb, op_ldrsh, op_str_imm, op_str_sp_imm, op_str_reg, op_strb_imm,
     op_strb_reg, op_strh_imm, op_strh_reg: 5
  of op_ldmia, op_stmia: 1 + int32(bit_count9[opcode and 0xff])
  of op_push: 1 + int32(bit_count9[opcode and 0xff])
  of op_pop: 3 + int32(bit_count9[opcode and 0x1ff])
  of op_b_cond, op_b, op_blx, op_bx, op_wfe, op_wfi, op_mov, op_add_reg: 2
  of op_bl, op_barrier, op_mrs, op_msr: 3
  else: 1

# Decodes the instruction at `pc` (even). Returns its size in bytes; `term` is
# set for an instruction that must end a block.
proc decode_one(e: var Emu, pc: uint32, o: var DOp, term: var bool, cycles: var int32): uint32 =
  let opcode = e.fetch16(uint64(pc))
  o = DOp(h: decode_table[opcode], pc: pc)
  term = false
  result = 2
  let lo3 = uint8(opcode and 7)
  let mid3 = uint8((opcode shr 3) and 7)
  let hi3 = uint8((opcode shr 6) and 7)
  let r8 = uint8((opcode shr 8) and 7)
  case o.h
  of op_adcs, op_ands, op_asrs_reg, op_bics, op_cmn, op_cmp_reg, op_eors, op_lsls_reg,
     op_lsrs_reg, op_muls, op_mvns, op_orrs, op_ror, op_negs, op_sbcs, op_tst, op_rev,
     op_rev16, op_revsh, op_sxtb, op_sxth, op_uxtb, op_uxth:
    o.a = lo3; o.c = mid3
  of op_add_rd_sp_imm:
    o.a = r8; o.imm = (opcode and 0xff) shl 2
  of op_add_sp_imm, op_sub_sp_imm:
    o.imm = (opcode and 0x7f) shl 2
  of op_bkpt:
    o.imm = opcode and 0xff
  of op_adds_t1, op_subs_t1:
    o.a = lo3; o.b = mid3; o.imm = (opcode shr 6) and 7
  of op_adds_t2, op_subs_t2, op_cmp_imm, op_movs:
    o.a = r8; o.imm = opcode and 0xff
  of op_adds_reg, op_subs_reg, op_ldr_reg, op_ldrb_reg, op_ldrh_reg, op_ldrsb, op_ldrsh,
     op_str_reg, op_strb_reg, op_strh_reg:
    o.a = lo3; o.b = mid3; o.c = hi3
  of op_add_reg:
    o.a = uint8(((opcode and 0x80) shr 4) or (opcode and 7)); o.c = uint8((opcode shr 3) and 0xf)
    term = o.a == 15
  of op_mov:
    o.a = uint8(((opcode shr 4) and 8) or (opcode and 7)); o.c = uint8((opcode shr 3) and 0xf)
    term = o.a == 15
  of op_cmp_reg_t2:
    o.a = uint8(((opcode shr 4) and 8) or (opcode and 7)); o.c = uint8((opcode shr 3) and 0xf)
  of op_adr:
    o.a = r8; o.imm = (pc and 0xfffffffc'u32) + 4 + ((opcode and 0xff) shl 2)
  of op_asrs_imm, op_lsls_imm, op_lsrs_imm:
    o.a = lo3; o.c = mid3; o.imm = (opcode shr 6) and 0x1f
  of op_b_cond:
    o.a = uint8((opcode shr 8) and 0xf)
    o.imm = pc + 4 + cast[uint32](int32(cast[int8](uint8(opcode and 0xff))) shl 1)
  of op_b:
    o.imm = pc + 4 + cast[uint32]((cast[int32]((opcode and 0x7ff) shl 21)) shr 20)
    term = true
  of op_blx, op_bx:
    o.c = uint8((opcode shr 3) and 0xf)
    term = true
  of op_ldmia, op_stmia:
    o.a = r8; o.imm = opcode and 0xff
  of op_ldr_imm, op_str_imm:
    o.a = lo3; o.b = mid3; o.imm = ((opcode shr 6) and 0x1f) shl 2
  of op_ldrh_imm, op_strh_imm:
    o.a = lo3; o.b = mid3; o.imm = ((opcode shr 6) and 0x1f) shl 1
  of op_ldrb_imm, op_strb_imm:
    o.a = lo3; o.b = mid3; o.imm = (opcode shr 6) and 0x1f
  of op_ldr_sp_imm, op_str_sp_imm:
    o.a = r8; o.imm = (opcode and 0xff) shl 2
  of op_ldr_lit:
    o.a = r8; o.imm = ((pc + 4) and 0xfffffffc'u32) + ((opcode and 0xff) shl 2)
  of op_pop:
    o.imm = opcode and 0x1ff
    term = (opcode and 0x100) != 0
  of op_push:
    o.imm = opcode and 0x1ff
  of op_cpsie, op_svc, op_wfe, op_wfi:
    term = true
  of op_wide:
    let opcode2 = e.fetch16(uint64(pc) + 2)
    if opcode2 shr 14 == 0b11 and ((opcode2 shr 12) and 1) == 1:
      let imm11 = opcode2 and 0x7ff
      let j2 = (opcode2 shr 11) and 1
      let j1 = (opcode2 shr 13) and 1
      let imm10 = opcode and 0x3ff
      let s = (opcode shr 10) and 1
      let i1 = 1 - (s xor j1)
      let i2 = 1 - (s xor j2)
      let imm32 = ((if s != 0: 0xff'u32 else: 0) shl 24) or
        ((i1 shl 23) or (i2 shl 22) or (imm10 shl 12) or (imm11 shl 1))
      o.h = op_bl
      o.imm = pc + 4 + imm32
      term = true
    elif opcode == 0xf3bf and ((opcode2 and 0xfff0) == 0x8f50 or (opcode2 and 0xfff0) == 0x8f40 or
                               (opcode2 and 0xfff0) == 0x8f60):
      o.h = op_barrier
      result = 4
    elif opcode == 0b1111001111101111 and opcode2 shr 12 == 0b1000:
      o.h = op_mrs
      o.a = uint8((opcode2 shr 8) and 0xf); o.imm = opcode2 and 0xff
      result = 4
      term = o.a == 15
    elif opcode shr 4 == 0b111100111000 and opcode2 shr 8 == 0b10001000:
      o.h = op_msr
      o.c = uint8(opcode and 0xf); o.imm = opcode2 and 0xff
      result = 4
      term = true
    elif opcode shr 4 == 0b111101111111 and opcode2 shr 12 == 0b1010:
      o.h = op_udf_w
      result = 4
    else:
      o.h = op_undefined
  else: discard
  cycles = op_cycles_max(o, opcode)

# Decodes a block at `pc`; for code outside the cached regions, a one-instruction
# scratch block.
# (Returns the block's index + 1, or 0 for the scratch block.)
proc decode_block(e: var Emu, pc: uint32): int32 =
  let p0 = page_id(pc)
  if p0 < 0:
    var o: DOp
    var term: bool
    var cycles: int32
    discard e.decode_one(pc, o, term, cycles)
    if e.scratch.first < 0:
      e.scratch.first = int32(e.ops.len)
      e.ops.add o
    else:
      e.ops[e.scratch.first] = o
    e.scratch.count = 1
    e.scratch.max_cycles = cycles
    return 0
  if e.ops.len > OpsLimit:
    e.flush_code()
    e.scratch.first = -1
  var b = Block(first: int32(e.ops.len), valid: true)
  var a = pc
  while true:
    var o: DOp
    var term: bool
    var cycles: int32
    let size = e.decode_one(a, o, term, cycles)
    e.ops.add o
    inc b.count
    b.max_cycles += cycles
    a += size
    if term or b.count >= MaxBlockInstrs or a - pc >= MaxBlockBytes: break
    let pn = page_id(a)
    if pn < 0 or (pn != p0 and pn != p0 + 1): break
  e.blocks.add b
  let bi = int32(e.blocks.len)
  if e.page_map[p0] < 0:
    e.page_map[p0] = int32(e.maps.len)
    e.maps.add default(array[128, int32])
  e.maps[e.page_map[p0]][(pc shr 1) and 127] = bi
  e.code_flag[p0] = 1
  let p1 = page_id(a - 1)
  if p1 >= 0: e.code_flag[p1] = 1
  bi

# The block at `pc` (index + 1; 0: the scratch block), decoding it if need be.
proc block_at(e: var Emu, pc: uint32): int32 {.inline.} =
  let p = page_id(pc)
  if p >= 0:
    let mi = e.page_map[p]
    if mi >= 0:
      let bi = e.maps[mi][(pc shr 1) and 127]
      if bi > 0: return bi
  e.decode_block(pc)

template block_ptr(e: var Emu, bi: int32): ptr Block =
  (if bi > 0: addr e.blocks[bi - 1] else: addr e.scratch)

# ---- running ----

# Runs the first `count` instructions of `blk` (all of them only when the caller
# checked that no alarm, stop or budget falls inside), leaving early after a
# peripheral access or a store into code. Advances the clock as upstream does
# after each instruction. Returns how many ran.
proc run_block(e: var Emu, blk: ptr Block, count: int, cn: float64, bound: float64): int =
  let lsb = e.cpu.r[15] and 1
  let ops = cast[ptr UncheckedArray[DOp]](addr e.ops[blk.first])
  var t = e.nanos
  var t_last = t
  var cyc_total = 0'u32
  var d = 1'u32
  var i = 0
  var next_pc = 0'u32
  var taken = false
  e.exit_block = false
  e.code_dirty = false
  while true:
    let o = addr ops[i]
    t_last = t
    e.nanos = t
    d = 1
    next_pc = o.pc + 2 + lsb
    case o.h
    of op_adcs:
      e.cpu.r[o.a] = e.add_flags(e.cpu.r[o.a], e.cpu.r[o.c], (if e.cpu.c_f: 1'u32 else: 0'u32))
    of op_add_rd_sp_imm:
      e.cpu.r[o.a] = e.cpu.r[13] + o.imm
    of op_add_sp_imm:
      e.set_sp(e.cpu.r[13] + o.imm)
    of op_adds_t1:
      e.cpu.r[o.a] = e.add_flags(e.cpu.r[o.b], o.imm)
    of op_adds_t2:
      e.cpu.r[o.a] = e.add_flags(e.cpu.r[o.a], o.imm)
    of op_adds_reg:
      e.cpu.r[o.a] = e.add_flags(e.cpu.r[o.b], e.cpu.r[o.c])
    of op_add_reg:
      e.cpu.r[15] = o.pc + 2 + lsb
      let rm = o.c
      let rdn = o.a
      let left = if rdn == 15: e.cpu.r[15] + 2 else: e.cpu.r[rdn]
      let right = if rm == 15: e.cpu.r[15] + 2 else: e.cpu.r[rm]
      let res = left + right
      if rdn != 13 and rdn != 15: e.cpu.r[rdn] = res
      elif rdn == 15:
        next_pc = res and not 1'u32
        inc d
      else: e.cpu.r[13] = res and not 3'u32
    of op_adr:
      e.cpu.r[o.a] = o.imm
    of op_ands:
      let res = e.cpu.r[o.a] and e.cpu.r[o.c]
      e.cpu.r[o.a] = res
      e.nz(res)
    of op_asrs_imm:
      let input = e.cpu.r[o.c]
      let shift_n = if o.imm != 0: o.imm else: 32
      let res = if shift_n < 32: cast[uint32](cast[int32](input) shr shift_n)
                else: (if (input shr 31) != 0: 0xffffffff'u32 else: 0'u32)
      e.cpu.r[o.a] = res
      e.nz(res)
      e.cpu.c_f = ((input shr (shift_n - 1)) and 1) != 0
    of op_asrs_reg:
      let input = e.cpu.r[o.a]
      let m = e.cpu.r[o.c] and 0xff
      let shift_n = if m < 32: m else: 32
      let res = if shift_n < 32: cast[uint32](cast[int32](input) shr shift_n)
                else: (if (input shr 31) != 0: 0xffffffff'u32 else: 0'u32)
      e.cpu.r[o.a] = res
      e.nz(res)
      if shift_n != 0: e.cpu.c_f = ((input shr (shift_n - 1)) and 1) != 0
    of op_b_cond:
      if e.check_condition(o.a):
        next_pc = o.imm + lsb
        inc d
        taken = true
    of op_b:
      next_pc = o.imm + lsb
      inc d
    of op_bics:
      let res = e.cpu.r[o.a] and not e.cpu.r[o.c]
      e.cpu.r[o.a] = res
      e.nz(res)
    of op_bkpt:
      if e.flash_writes:      # the ROM's flash functions, patched (emu.nim set_flash_writes)
        if o.imm == ImmErase: e.flash_erase(e.cpu.r[0], e.cpu.r[1])
        elif o.imm == ImmProgram: e.flash_program(e.cpu.r[0], e.cpu.r[1], e.cpu.r[2])
      # (else BKPT calls onBreak, which does nothing here)
    of op_udf, op_udf_w, op_nop, op_yield, op_undefined:
      discard   # (UDF calls onBreak, which does nothing here)
    of op_sev:
      if e.dual: e.sev()   # (upstream: a no-op, one core)
    of op_blx:
      e.cpu.r[15] = o.pc + 2 + lsb
      e.cpu.r[14] = e.cpu.r[15] or 1
      next_pc = e.cpu.r[o.c] and not 1'u32
      inc d
    of op_bx:
      e.cpu.r[15] = o.pc + 2 + lsb
      e.bx_write_pc(e.cpu.r[o.c])
      next_pc = e.cpu.r[15]
      inc d
    of op_cmn:
      discard e.add_flags(e.cpu.r[o.a], e.cpu.r[o.c])
    of op_cmp_imm:
      discard e.sub_flags(e.cpu.r[o.a], o.imm)
    of op_cmp_reg:
      discard e.sub_flags(e.cpu.r[o.a], e.cpu.r[o.c])
    of op_cmp_reg_t2:
      e.cpu.r[15] = o.pc + 2 + lsb
      discard e.sub_flags(e.cpu.r[o.a], e.cpu.r[o.c])
    of op_cpsid:
      e.cpu.pm = true
    of op_cpsie:
      e.cpu.pm = false
      e.cpu.interrupts_updated = true
    of op_eors:
      let res = e.cpu.r[o.c] xor e.cpu.r[o.a]
      e.cpu.r[o.a] = res
      e.nz(res)
    of op_ldmia:
      let rn = o.a
      var address = uint64(e.cpu.r[rn])
      for k in 0'u32 ..< 8:
        if (o.imm and (1'u32 shl k)) != 0:
          e.cpu.r[k] = e.read32(address)
          address += 4
          inc d
      if (o.imm and (1'u32 shl rn)) == 0:
        e.cpu.r[rn] = uint32(address and 0xffffffff'u64)
    of op_ldr_imm:
      let a = uint64(e.cpu.r[o.b]) + uint64(o.imm)
      d += cycles_io(uint32(a and 0xffffffff'u64), false)
      e.cpu.r[o.a] = e.read32(a)
    of op_ldr_sp_imm:
      let a = uint64(e.cpu.r[13]) + uint64(o.imm)
      d += cycles_io(uint32(a and 0xffffffff'u64), false)
      e.cpu.r[o.a] = e.read32(a)
    of op_ldr_lit:
      d += cycles_io(o.imm, false)
      e.cpu.r[o.a] = e.read32(uint64(o.imm))
    of op_ldr_reg:
      let a = uint64(e.cpu.r[o.c]) + uint64(e.cpu.r[o.b])
      d += cycles_io(uint32(a and 0xffffffff'u64), false)
      e.cpu.r[o.a] = e.read32(a)
    of op_ldrb_imm:
      let a = uint64(e.cpu.r[o.b]) + uint64(o.imm)
      d += cycles_io(uint32(a and 0xffffffff'u64), false)
      e.cpu.r[o.a] = e.read8(a)
    of op_ldrb_reg:
      let a = uint64(e.cpu.r[o.c]) + uint64(e.cpu.r[o.b])
      d += cycles_io(uint32(a and 0xffffffff'u64), false)
      e.cpu.r[o.a] = e.read8(a)
    of op_ldrh_imm:
      let a = uint64(e.cpu.r[o.b]) + uint64(o.imm)
      d += cycles_io(uint32(a and 0xffffffff'u64), false)
      e.cpu.r[o.a] = e.read16(a)
    of op_ldrh_reg:
      let a = uint64(e.cpu.r[o.c]) + uint64(e.cpu.r[o.b])
      d += cycles_io(uint32(a and 0xffffffff'u64), false)
      e.cpu.r[o.a] = e.read16(a)
    of op_ldrsb:
      let a = uint64(e.cpu.r[o.c]) + uint64(e.cpu.r[o.b])
      d += cycles_io(uint32(a and 0xffffffff'u64), false)
      e.cpu.r[o.a] = sext8(e.read8(a))
    of op_ldrsh:
      let a = uint64(e.cpu.r[o.c]) + uint64(e.cpu.r[o.b])
      d += cycles_io(uint32(a and 0xffffffff'u64), false)
      e.cpu.r[o.a] = sext16(e.read16(a))
    of op_lsls_imm:
      let input = e.cpu.r[o.c]
      let res = input shl o.imm
      e.cpu.r[o.a] = res
      e.nz(res)
      if o.imm != 0: e.cpu.c_f = ((input shr (32 - o.imm)) and 1) != 0
    of op_lsls_reg:
      let input = e.cpu.r[o.a]
      let shift_count = e.cpu.r[o.c] and 0xff
      let res = if shift_count >= 32: 0'u32 else: input shl shift_count
      e.cpu.r[o.a] = res
      e.nz(res)
      if shift_count != 0:
        e.cpu.c_f = shift_count <= 32 and ((input shr ((32 - shift_count) and 31)) and 1) != 0
    of op_lsrs_imm:
      let input = e.cpu.r[o.c]
      let res = if o.imm != 0: input shr o.imm else: 0'u32
      e.cpu.r[o.a] = res
      e.nz(res)
      e.cpu.c_f = ((input shr (if o.imm != 0: o.imm - 1 else: 31)) and 1) != 0
    of op_lsrs_reg:
      let input = e.cpu.r[o.a]
      let shift_amount = e.cpu.r[o.c] and 0xff
      let res = if shift_amount < 32: input shr shift_amount else: 0'u32
      e.cpu.r[o.a] = res
      e.nz(res)
      if shift_amount != 0:
        e.cpu.c_f = shift_amount <= 32 and ((input shr ((shift_amount - 1) and 31)) and 1) != 0
    of op_mov:
      let rm = o.c
      let rd = o.a
      var value = if rm == 15: o.pc + 4 + lsb else: e.cpu.r[rm]
      if rd == 15:
        inc d
        next_pc = value and not 1'u32
      else:
        if rd == 13: value = value and not 3'u32
        e.cpu.r[rd] = value
    of op_movs:
      e.cpu.r[o.a] = o.imm
      e.nz(o.imm)
    of op_muls:
      let res = e.cpu.r[o.c] * e.cpu.r[o.a]
      e.cpu.r[o.a] = res
      e.nz(res)
    of op_mvns:
      let res = not e.cpu.r[o.c]
      e.cpu.r[o.a] = res
      e.nz(res)
    of op_orrs:
      let res = e.cpu.r[o.a] or e.cpu.r[o.c]
      e.cpu.r[o.a] = res
      e.nz(res)
    of op_pop:
      var address = uint64(e.cpu.r[13])
      for k in 0'u32 .. 7:
        if (o.imm and (1'u32 shl k)) != 0:
          e.cpu.r[k] = e.read32(address)
          address += 4
          inc d
      if (o.imm and 0x100) != 0:
        e.set_sp(uint32((address + 4) and 0xffffffff'u64))
        e.cpu.r[15] = o.pc + 2 + lsb
        e.bx_write_pc(e.read32(address))
        next_pc = e.cpu.r[15]
        d += 2
      else:
        e.set_sp(uint32(address and 0xffffffff'u64))
    of op_push:
      let bit_count = uint32(bit_count9[o.imm])
      var address = uint64(e.cpu.r[13] - 4 * bit_count)
      for k in 0'u32 .. 7:
        if (o.imm and (1'u32 shl k)) != 0:
          e.write32(address, e.cpu.r[k])
          inc d
          address += 4
      if (o.imm and 0x100) != 0:
        e.write32(address, e.cpu.r[14])
      e.set_sp(e.cpu.r[13] - 4 * bit_count)
    of op_rev:
      let input = e.cpu.r[o.c]
      e.cpu.r[o.a] = ((input and 0xff) shl 24) or (((input shr 8) and 0xff) shl 16) or
        (((input shr 16) and 0xff) shl 8) or ((input shr 24) and 0xff)
    of op_rev16:
      let input = e.cpu.r[o.c]
      e.cpu.r[o.a] = (((input shr 16) and 0xff) shl 24) or (((input shr 24) and 0xff) shl 16) or
        ((input and 0xff) shl 8) or ((input shr 8) and 0xff)
    of op_revsh:
      let input = e.cpu.r[o.c]
      e.cpu.r[o.a] = sext16(((input and 0xff) shl 8) or ((input shr 8) and 0xff))
    of op_ror:
      let input = e.cpu.r[o.a]
      let shift_n = e.cpu.r[o.c] and 0xff
      let shift = shift_n mod 32
      let res = (input shr shift) or (input shl ((32 - shift) and 31))
      e.cpu.r[o.a] = res
      e.nz(res)
      if shift_n != 0: e.cpu.c_f = (res shr 31) != 0
    of op_negs:
      e.cpu.r[o.a] = e.sub_flags(0'u32, e.cpu.r[o.c])
    of op_sbcs:
      e.cpu.r[o.a] = e.sub_flags(e.cpu.r[o.a], e.cpu.r[o.c], (if e.cpu.c_f: 0'u32 else: 1'u32))
    of op_stmia:
      let rn = o.a
      var address = uint64(e.cpu.r[rn])
      for k in 0'u32 ..< 8:
        if (o.imm and (1'u32 shl k)) != 0:
          e.write32(address, e.cpu.r[k])
          address += 4
          inc d
      if (o.imm and (1'u32 shl rn)) == 0:
        e.cpu.r[rn] = uint32(address and 0xffffffff'u64)
    of op_str_imm:
      let a = uint64(e.cpu.r[o.b]) + uint64(o.imm)
      d += cycles_io(uint32(a and 0xffffffff'u64), true)
      e.write32(a, e.cpu.r[o.a])
    of op_str_sp_imm:
      let a = uint64(e.cpu.r[13]) + uint64(o.imm)
      d += cycles_io(uint32(a and 0xffffffff'u64), true)
      e.write32(a, e.cpu.r[o.a])
    of op_str_reg:
      let a = uint64(e.cpu.r[o.c]) + uint64(e.cpu.r[o.b])
      d += cycles_io(uint32(a and 0xffffffff'u64), true)
      e.write32(a, e.cpu.r[o.a])
    of op_strb_imm:
      let a = uint64(e.cpu.r[o.b]) + uint64(o.imm)
      d += cycles_io(uint32(a and 0xffffffff'u64), true)
      e.write8(a, e.cpu.r[o.a])
    of op_strb_reg:
      let a = uint64(e.cpu.r[o.c]) + uint64(e.cpu.r[o.b])
      d += cycles_io(uint32(a and 0xffffffff'u64), true)
      e.write8(a, e.cpu.r[o.a])
    of op_strh_imm:
      let a = uint64(e.cpu.r[o.b]) + uint64(o.imm)
      d += cycles_io(uint32(a and 0xffffffff'u64), true)
      e.write16(a, e.cpu.r[o.a])
    of op_strh_reg:
      let a = uint64(e.cpu.r[o.c]) + uint64(e.cpu.r[o.b])
      d += cycles_io(uint32(a and 0xffffffff'u64), true)
      e.write16(a, e.cpu.r[o.a])
    of op_sub_sp_imm:
      e.set_sp(e.cpu.r[13] - o.imm)
    of op_subs_t1:
      e.cpu.r[o.a] = e.sub_flags(e.cpu.r[o.b], o.imm)
    of op_subs_t2:
      e.cpu.r[o.a] = e.sub_flags(e.cpu.r[o.a], o.imm)
    of op_subs_reg:
      e.cpu.r[o.a] = e.sub_flags(e.cpu.r[o.b], e.cpu.r[o.c])
    of op_svc:
      e.cpu.pending_svcall = true
      e.cpu.interrupts_updated = true
    of op_sxtb:
      e.cpu.r[o.a] = sext8(e.cpu.r[o.c])
    of op_sxth:
      e.cpu.r[o.a] = sext16(e.cpu.r[o.c])
    of op_tst:
      e.nz(e.cpu.r[o.a] and e.cpu.r[o.c])
    of op_uxtb:
      e.cpu.r[o.a] = e.cpu.r[o.c] and 0xff
    of op_uxth:
      e.cpu.r[o.a] = e.cpu.r[o.c] and 0xffff
    of op_wfe:
      inc d
      if e.cpu.event_registered: e.cpu.event_registered = false
      else:
        e.cpu.waiting = true
        e.cpu.wfe = true
    of op_wfi:
      inc d
      e.cpu.waiting = true
      e.cpu.wfe = false
    of op_bl:
      e.cpu.r[14] = (o.pc + 4) or 1
      next_pc = o.imm + lsb
      d = 3
    of op_barrier:
      next_pc = o.pc + 4 + lsb
      d = 3
    of op_mrs:
      e.cpu.r[15] = o.pc + 2 + lsb
      e.cpu.r[o.a] = e.read_special_register(o.imm)
      e.cpu.r[15] += 2
      next_pc = e.cpu.r[15]
      d = 3
    of op_msr:
      e.cpu.r[15] = o.pc + 2 + lsb
      e.write_special_register(o.imm, e.cpu.r[o.c])
      next_pc = o.pc + 4 + lsb
      d = 3
    of op_wide:
      discard   # (decode_one resolves these)
    inc i
    cyc_total += d
    t += float64(d) * cn
    if i >= count or taken: break
    if e.exit_block:
      # a peripheral access: go on unless it changed what the caller checked
      # (an interrupt, an alarm now due inside this block) or rewrote code
      if e.code_dirty or e.cpu.interrupts_updated or e.next_alarm_nanos <= bound or e.yield_now: break
      e.exit_block = false
  e.cpu.r[15] = next_pc
  e.cpu.cycles += int64(cyc_total)
  # the clock after the last instruction, as upstream ticks it
  let delta = float64(d) * cn
  if t_last + delta >= e.next_alarm_nanos:
    e.nanos = t_last
    e.clock_tick(delta)
  else:
    e.nanos = t
  i

# Runs up to `max_n` instructions, advancing the clock by each one's cycles
# (`cycle_nanos` each) and firing alarms as they come due; stops before an
# instruction once the clock reaches `stop_nanos`, or after one that parks the
# core (WFI/WFE). Returns how many it ran. (Upstream's `executeBatch`.)
when defined(nemu_stats):
  # blocks run, instructions in them, careful single steps, peripheral exits,
  # blocks left early, successor-link misses, outer-loop entries
  var nemu_stats*: array[8, int]

proc execute_batch*(e: var Emu, max_n: int, cycle_nanos: float64, stop_nanos: float64): int =
  var n = 0
  while n < max_n and not e.cpu.waiting and not e.yield_now:
    if e.nanos >= stop_nanos: break
    if e.lcd_n >= LogHigh or e.led_n >= LogHigh: break   # the host drains the logs
    if e.cpu.interrupts_updated:
      if e.check_for_interrupts(): e.cpu.waiting = false
    when defined(nemu_stats): inc nemu_stats[6]
    var bi = e.block_at(e.cpu.r[15] and not 1'u32)
    # whole blocks, one after another, while nothing can intervene
    var first = true
    while true:
      let blk = e.block_ptr(bi)
      var count = int(blk.count)
      let bound = e.nanos + float64(blk.max_cycles + 1) * cycle_nanos
      let careful = n + count > max_n or bound >= min(e.next_alarm_nanos, stop_nanos)
      if careful:
        # one instruction, after the outer loop's checks
        if not first: break
        count = 1
      first = false
      let ran = e.run_block(blk, count, cycle_nanos, bound)
      when defined(nemu_stats):
        inc nemu_stats[0]
        nemu_stats[1] += ran
        if careful: inc nemu_stats[2]
        if e.exit_block: inc nemu_stats[3]
        if ran < count: inc nemu_stats[4]
      n += ran
      if careful or e.exit_block or e.cpu.interrupts_updated or e.cpu.waiting or bi == 0: break
      # the next block: one of the two that followed last time, or a lookup
      let pc = e.cpu.r[15] and not 1'u32
      var next = 0'i32
      for k in 0 .. 1:
        let s = blk.succ[k]
        if s > 0 and blk.succ_pc[k] == pc and e.blocks[s - 1].valid:
          next = s
          break
      if next == 0:
        when defined(nemu_stats): inc nemu_stats[5]
        next = e.block_at(pc)
        if next == 0: break
        # remember it (a link is only ever followed to a valid block starting at
        # its pc, so after a flush renumbered the blocks it is merely useless)
        if bi - 1 < e.blocks.len:
          let b = addr e.blocks[bi - 1]
          let k = if b.succ[0] == 0: 0 else: 1
          b.succ[k] = next
          b.succ_pc[k] = pc
      bi = next
  n

# The inner loop of sim/core.mjs's runFor: run `left` steps (an instruction,
# or one fast-forward of a parked core to its next alarm) until `until_ns`.
# Returns the steps left; it also returns early, for the host to act and call
# again, when the next encoder edge is due (`enc_ns`) or a log is nearly full.
proc run_steps*(e: var Emu, left0: int, until_ns, enc_ns, cycle_nanos: float64): int =
  if e.dual: return e.run_steps_dual(left0, until_ns, enc_ns, cycle_nanos)
  var left = left0
  while left > 0 and e.nanos < until_ns:
    if e.reset_pending:
      e.warm_reset()
      if e.dual: return e.run_steps_dual(left, until_ns, enc_ns, cycle_nanos)
    if e.nanos >= enc_ns or e.lcd_n >= LogHigh or e.led_n >= LogHigh: break
    if e.cpu.waiting:
      if e.running:
        e.running = false
        e.ever_parked = true
        if e.nanos - e.run_start_ns > LongRunNs: e.last_busy_ns = e.nanos
      let na = e.nanos_to_next_alarm()
      var dt = if na > 0 and na != Inf: na else: 1000.0
      if e.nanos + dt > until_ns: dt = max(1.0, until_ns - e.nanos)
      e.clock_tick(dt)
      dec left
      e.instrs += 1
    else:
      if not e.running:
        e.running = true
        e.run_start_ns = e.nanos
      let stop = min(until_ns, enc_ns)
      let n = e.execute_batch(left, cycle_nanos, stop)
      left -= n
      e.instrs += float64(n)
  left
