# The Cortex-M0+ core (cortex-m0-core.ts): decoding, registers, exceptions,
# interrupts and the flag arithmetic. Execution is exec.nim.

# thumb-decode.ts decodeOpcode: the first match wins.
proc decode_opcode(op: uint32): Op =
  if op shr 6 == 0b0100000101: return op_adcs
  if op shr 11 == 0b10101: return op_add_rd_sp_imm
  if op shr 7 == 0b101100000: return op_add_sp_imm
  if op shr 9 == 0b0001110: return op_adds_t1
  if op shr 11 == 0b00110: return op_adds_t2
  if op shr 9 == 0b0001100: return op_adds_reg
  if op shr 8 == 0b01000100: return op_add_reg
  if op shr 11 == 0b10100: return op_adr
  if op shr 6 == 0b0100000000: return op_ands
  if op shr 11 == 0b00010: return op_asrs_imm
  if op shr 6 == 0b0100000100: return op_asrs_reg
  if op shr 12 == 0b1101 and ((op shr 9) and 7) != 0b111: return op_b_cond
  if op shr 11 == 0b11100: return op_b
  if op shr 6 == 0b0100001110: return op_bics
  if op shr 8 == 0b10111110: return op_bkpt
  if op shr 11 == 0b11110: return op_wide
  if op shr 7 == 0b010001111 and (op and 7) == 0: return op_blx
  if op shr 7 == 0b010001110 and (op and 7) == 0: return op_bx
  if op shr 6 == 0b0100001011: return op_cmn
  if op shr 11 == 0b00101: return op_cmp_imm
  if op shr 6 == 0b0100001010: return op_cmp_reg
  if op shr 8 == 0b01000101: return op_cmp_reg_t2
  if op == 0xb672: return op_cpsid
  if op == 0xb662: return op_cpsie
  if op shr 6 == 0b0100000001: return op_eors
  if op shr 11 == 0b11001: return op_ldmia
  if op shr 11 == 0b01101: return op_ldr_imm
  if op shr 11 == 0b10011: return op_ldr_sp_imm
  if op shr 11 == 0b01001: return op_ldr_lit
  if op shr 9 == 0b0101100: return op_ldr_reg
  if op shr 11 == 0b01111: return op_ldrb_imm
  if op shr 9 == 0b0101110: return op_ldrb_reg
  if op shr 11 == 0b10001: return op_ldrh_imm
  if op shr 9 == 0b0101101: return op_ldrh_reg
  if op shr 9 == 0b0101011: return op_ldrsb
  if op shr 9 == 0b0101111: return op_ldrsh
  if op shr 11 == 0b00000: return op_lsls_imm
  if op shr 6 == 0b0100000010: return op_lsls_reg
  if op shr 11 == 0b00001: return op_lsrs_imm
  if op shr 6 == 0b0100000011: return op_lsrs_reg
  if op shr 8 == 0b01000110: return op_mov
  if op shr 11 == 0b00100: return op_movs
  if op shr 6 == 0b0100001101: return op_muls
  if op shr 6 == 0b0100001111: return op_mvns
  if op shr 6 == 0b0100001100: return op_orrs
  if op shr 9 == 0b1011110: return op_pop
  if op shr 9 == 0b1011010: return op_push
  if op shr 6 == 0b1011101000: return op_rev
  if op shr 6 == 0b1011101001: return op_rev16
  if op shr 6 == 0b1011101011: return op_revsh
  if op shr 6 == 0b0100000111: return op_ror
  if op shr 6 == 0b0100001001: return op_negs
  if op == 0b1011111100000000: return op_nop
  if op shr 6 == 0b0100000110: return op_sbcs
  if op == 0b1011111101000000: return op_sev
  if op shr 11 == 0b11000: return op_stmia
  if op shr 11 == 0b01100: return op_str_imm
  if op shr 11 == 0b10010: return op_str_sp_imm
  if op shr 9 == 0b0101000: return op_str_reg
  if op shr 11 == 0b01110: return op_strb_imm
  if op shr 9 == 0b0101010: return op_strb_reg
  if op shr 11 == 0b10000: return op_strh_imm
  if op shr 9 == 0b0101001: return op_strh_reg
  if op shr 7 == 0b101100001: return op_sub_sp_imm
  if op shr 9 == 0b0001111: return op_subs_t1
  if op shr 11 == 0b00111: return op_subs_t2
  if op shr 9 == 0b0001101: return op_subs_reg
  if op shr 8 == 0b11011111: return op_svc
  if op shr 6 == 0b1011001001: return op_sxtb
  if op shr 6 == 0b1011001000: return op_sxth
  if op shr 6 == 0b0100001000: return op_tst
  if op shr 8 == 0b11011110: return op_udf
  if op shr 6 == 0b1011001011: return op_uxtb
  if op shr 6 == 0b1011001010: return op_uxth
  if op == 0b1011111100100000: return op_wfe
  if op == 0b1011111100110000: return op_wfi
  if op == 0b1011111100010000: return op_yield
  op_undefined

var decode_table: array[0x10000, Op]
var bit_count9: array[0x200, uint8]

proc init_decode*() =
  for i in 0 ..< 0x10000: decode_table[i] = decode_opcode(uint32(i))
  for i in 1 ..< 0x200: bit_count9[i] = uint8(i and 1) + bit_count9[i shr 1]

# ---- registers ----

template sp(e): untyped = e.cpu.r[13]
proc set_sp(e: var Emu, v: uint32) {.inline.} = e.cpu.r[13] = v and not 3'u32

proc apsr*(e: Emu): uint32 =
  (if e.cpu.n_f: 0x80000000'u32 else: 0) or (if e.cpu.z_f: 0x40000000'u32 else: 0) or
    (if e.cpu.c_f: 0x20000000'u32 else: 0) or (if e.cpu.v_f: 0x10000000'u32 else: 0)

proc set_apsr(e: var Emu, v: uint32) =
  e.cpu.n_f = (v and 0x80000000'u32) != 0
  e.cpu.z_f = (v and 0x40000000'u32) != 0
  e.cpu.c_f = (v and 0x20000000'u32) != 0
  e.cpu.v_f = (v and 0x10000000'u32) != 0

proc xpsr*(e: Emu): uint32 = e.apsr() or e.cpu.ipsr or (1'u32 shl 24)

proc switch_stack(e: var Emu, stack: uint32) =
  if e.cpu.spsel != stack:
    let temp = e.cpu.r[13]
    e.set_sp(e.cpu.banked_sp)
    e.cpu.banked_sp = temp
    e.cpu.spsel = stack

proc sp_process(e: Emu): uint32 = (if e.cpu.spsel == 1: e.cpu.r[13] else: e.cpu.banked_sp)
proc set_sp_process(e: var Emu, v: uint32) =
  if e.cpu.spsel == 1: e.set_sp(v) else: e.cpu.banked_sp = v
proc sp_main(e: Emu): uint32 = (if e.cpu.spsel == 0: e.cpu.r[13] else: e.cpu.banked_sp)
proc set_sp_main(e: var Emu, v: uint32) =
  if e.cpu.spsel == 0: e.set_sp(v) else: e.cpu.banked_sp = v

proc reset_core*(e: var Emu) =
  e.set_sp(e.bus_read32(e.cpu.vtor))
  e.cpu.r[15] = e.bus_read32(e.cpu.vtor + 4) and not 1'u32
  e.cpu.cycles = 0

# ---- exceptions ----

proc exception_entry(e: var Emu, exception_number: uint32) =
  var frame_ptr: uint32
  var frame_ptr_align: uint32
  if e.cpu.spsel != 0 and not e.cpu.handler_mode:
    frame_ptr_align = if (e.sp_process() and 4) != 0: 1 else: 0
    e.set_sp_process((e.sp_process() - 0x20) and not 4'u32)
    frame_ptr = e.sp_process()
  else:
    frame_ptr_align = if (e.sp_main() and 4) != 0: 1 else: 0
    e.set_sp_main((e.sp_main() - 0x20) and not 4'u32)
    frame_ptr = e.sp_main()
  let fp = uint64(frame_ptr)
  e.write32(fp, e.cpu.r[0])
  e.write32(fp + 0x4, e.cpu.r[1])
  e.write32(fp + 0x8, e.cpu.r[2])
  e.write32(fp + 0xc, e.cpu.r[3])
  e.write32(fp + 0x10, e.cpu.r[12])
  e.write32(fp + 0x14, e.cpu.r[14])
  e.write32(fp + 0x18, e.cpu.r[15] and not 1'u32)
  e.write32(fp + 0x1c, (e.xpsr() and not (1'u32 shl 9)) or (frame_ptr_align shl 9))
  if e.cpu.handler_mode:
    e.cpu.r[14] = 0xfffffff1'u32
  elif e.cpu.spsel == 0:
    e.cpu.r[14] = 0xfffffff9'u32
  else:
    e.cpu.r[14] = 0xfffffffd'u32
  e.cpu.handler_mode = true
  e.cpu.ipsr = exception_number
  e.switch_stack(0)
  e.cpu.event_registered = true
  e.cpu.r[15] = e.read32(uint64(e.cpu.vtor) + 4 * uint64(exception_number))

proc exception_return(e: var Emu, exc_return: uint32) =
  var frame_ptr = e.sp_main()
  case exc_return and 0xf
  of 0b0001:
    e.cpu.handler_mode = true
    e.switch_stack(0)
  of 0b1001:
    e.cpu.handler_mode = false
    e.switch_stack(0)
  of 0b1101:
    frame_ptr = e.sp_process()
    e.cpu.handler_mode = false
    e.switch_stack(1)
  else: discard
  let fp = uint64(frame_ptr)
  e.cpu.r[0] = e.read32(fp)
  e.cpu.r[1] = e.read32(fp + 0x4)
  e.cpu.r[2] = e.read32(fp + 0x8)
  e.cpu.r[3] = e.read32(fp + 0xc)
  e.cpu.r[12] = e.read32(fp + 0x10)
  e.cpu.r[14] = e.read32(fp + 0x14)
  e.cpu.r[15] = e.read32(fp + 0x18)
  let psr = e.read32(fp + 0x1c)
  let frame_ptr_align = if (psr and (1'u32 shl 9)) != 0: 4'u32 else: 0'u32
  case exc_return and 0xf
  of 0b0001, 0b1001:
    e.set_sp_main((e.sp_main() + 0x20) or frame_ptr_align)
  of 0b1101:
    e.set_sp_process((e.sp_process() + 0x20) or frame_ptr_align)
  else: discard
  e.set_apsr(psr and 0xf0000000'u32)
  let force_thread = not e.cpu.handler_mode and e.cpu.npriv
  e.cpu.ipsr = if force_thread: 0 else: psr and 0x3f
  e.cpu.interrupts_updated = true
  e.cpu.event_registered = true

proc pendsv_priority(e: Emu): uint32 = (e.cpu.shpr3 shr 22) and 3
proc svcall_priority(e: Emu): uint32 = e.cpu.shpr2 shr 30
proc systick_priority(e: Emu): uint32 = e.cpu.shpr3 shr 30

# exceptionPriority: -3..-1 for reset/NMI/hardfault (as int)
proc exception_priority(e: Emu, n: uint32): int =
  case n
  of 1: -3
  of 2: -2
  of 3: -1
  of 11: int(e.svcall_priority())
  of 14: int(e.pendsv_priority())
  of 15: int(e.systick_priority())
  else:
    if n < 16: return LowestPriority
    let bit = 1'u32 shl ((n - 16) and 31)
    for priority in 0 ..< 4:
      if (e.cpu.interrupt_priorities[priority] and bit) != 0: return priority
    LowestPriority

proc vect_pending(e: Emu): uint32 =
  if e.cpu.pending_nmi: return ExcNmi
  let svp = int(e.svcall_priority())
  let stp = int(e.systick_priority())
  let psp = int(e.pendsv_priority())
  for priority in 0 ..< LowestPriority:
    let level = e.cpu.pending_interrupts and e.cpu.interrupt_priorities[priority]
    if e.cpu.pending_svcall and priority == svp: return ExcSvcall
    if e.cpu.pending_pendsv and priority == psp: return ExcPendsv
    if e.cpu.pending_systick and priority == stp: return ExcSystick
    if level != 0:
      for i in 0'u32 ..< 32:
        if (level and (1'u32 shl i)) != 0: return 16 + i
  0

proc check_for_interrupts(e: var Emu): bool =
  let current_priority =
    if e.cpu.waiting:
      (if e.cpu.pm: e.exception_priority(e.cpu.ipsr) else: LowestPriority)
    else:
      min(e.exception_priority(e.cpu.ipsr), (if e.cpu.pm: 0 else: LowestPriority))
  let interrupt_set = e.cpu.pending_interrupts and e.cpu.enabled_interrupts
  let svp = int(e.svcall_priority())
  let stp = int(e.systick_priority())
  let psp = int(e.pendsv_priority())
  if e.cpu.pending_nmi:
    e.cpu.pending_nmi = false
    e.exception_entry(ExcNmi)
    return true
  for priority in 0 ..< current_priority:
    let level = interrupt_set and e.cpu.interrupt_priorities[priority]
    if e.cpu.pending_svcall and priority == svp:
      e.cpu.pending_svcall = false
      e.exception_entry(ExcSvcall)
      return true
    if e.cpu.pending_pendsv and priority == psp:
      e.cpu.pending_pendsv = false
      e.exception_entry(ExcPendsv)
      return true
    if e.cpu.pending_systick and priority == stp:
      e.cpu.pending_systick = false
      e.exception_entry(ExcSystick)
      return true
    if level != 0:
      for i in 0'u32 ..< 32:
        if (level and (1'u32 shl i)) != 0:
          if i > MaxHardwareIrq:
            e.cpu.pending_interrupts = e.cpu.pending_interrupts and not (1'u32 shl i)
          e.exception_entry(16 + i)
          return true
  e.cpu.interrupts_updated = false
  false

# SEVONPEND (dual-core): a newly pending interrupt is an event for the core.
proc sev_on_pend(e: var Emu) {.noinline.} =
  if (e.cpu.scr and 0x10) != 0:
    if e.cpu.waiting and e.cpu.wfe: e.cpu.waiting = false
    else: e.cpu.event_registered = true

# An interrupt line into the running core's NVIC.
proc irq_here(e: var Emu, irq: int, value: bool) {.noinline.} =
  let bit = 1'u32 shl (irq and 31)
  if value and (e.cpu.pending_interrupts and bit) == 0:
    e.cpu.pending_interrupts = e.cpu.pending_interrupts or bit
    e.cpu.interrupts_updated = true
    if e.dual: e.sev_on_pend()
    if e.cpu.waiting and e.check_for_interrupts():
      e.cpu.waiting = false
  elif not value:
    e.cpu.pending_interrupts = e.cpu.pending_interrupts and not bit

# The same into the other core's (dual-core), which is not running: noted,
# and acted on when it next runs (dual.nim's wake check).
proc irq_other(e: var Emu, irq: int, value: bool) {.noinline.} =
  let c = addr e.other
  let bit = 1'u32 shl (irq and 31)
  if value and (c.pending_interrupts and bit) == 0:
    c.pending_interrupts = c.pending_interrupts or bit
    c.interrupts_updated = true
    if (c.scr and 0x10) != 0: c.event_registered = true
    if c.waiting:
      e.yield_now = true            # it may wake: hand over (dual.nim run_alone)
      e.exit_block = true
  elif not value:
    c.pending_interrupts = c.pending_interrupts and not bit

# A peripheral's interrupt line: on the RP2040 each goes to both cores' NVICs
# (irq_here's body, as upstream's setInterrupt, then the other core's).
proc set_interrupt*(e: var Emu, irq: int, value: bool) =
  let bit = 1'u32 shl (irq and 31)
  if value and (e.cpu.pending_interrupts and bit) == 0:
    e.cpu.pending_interrupts = e.cpu.pending_interrupts or bit
    e.cpu.interrupts_updated = true
    if e.dual: e.sev_on_pend()
    if e.cpu.waiting and e.check_for_interrupts():
      e.cpu.waiting = false
  elif not value:
    e.cpu.pending_interrupts = e.cpu.pending_interrupts and not bit
  if e.dual: e.irq_other(irq, value)

# A line into one core's NVIC only (SIO_IRQ_PROC0/1, the FIFOs').
proc set_core_interrupt(e: var Emu, k: int32, irq: int, value: bool) {.noinline.} =
  if k == e.core: e.irq_here(irq, value) else: e.irq_other(irq, value)

proc read_special_register(e: Emu, sysm: uint32): uint32 =
  case sysm
  of SysmApsr: e.apsr()
  of SysmXpsr: e.xpsr()
  of SysmIpsr: e.cpu.ipsr
  of SysmPrimask: (if e.cpu.pm: 1 else: 0)
  of SysmMsp: e.sp_main()
  of SysmPsp: e.sp_process()
  of SysmControl: (if e.cpu.spsel == 1: 2'u32 else: 0) or (if e.cpu.npriv: 1'u32 else: 0)
  else: 0

proc write_special_register(e: var Emu, sysm: uint32, value: uint32) =
  case sysm
  of SysmApsr: e.set_apsr(value)
  of SysmXpsr:
    e.set_apsr(value)
    e.cpu.ipsr = value and 0x3f
  of SysmIpsr: e.cpu.ipsr = value
  of SysmPrimask:
    e.cpu.pm = (value and 1) != 0
    e.cpu.interrupts_updated = true
  of SysmMsp: e.set_sp_main(value)
  of SysmPsp: e.set_sp_process(value)
  of SysmControl:
    e.cpu.npriv = (value and 1) != 0
    if not e.cpu.handler_mode:
      e.switch_stack(if (value and 2) != 0: 1 else: 0)
  else: discard

proc bx_write_pc(e: var Emu, address: uint32) {.inline.} =
  if e.cpu.handler_mode and address shr 28 == 0b1111:
    e.exception_return(address and 0x0fffffff'u32)
  else:
    e.cpu.r[15] = address and not 1'u32

# ---- flags ----

template add_flags(e: var Emu, a, b: uint32, carry: uint32 = 0): uint32 =
  let x = a
  let y = b
  let cy = carry
  let s = uint64(x) + uint64(y) + uint64(cy)
  let res = uint32(s and 0xffffffff'u64)
  e.cpu.n_f = (res shr 31) != 0
  e.cpu.z_f = res == 0
  e.cpu.c_f = s > 0xffffffff'u64
  e.cpu.v_f = int64(cast[int32](res)) != int64(cast[int32](x)) + int64(cast[int32](y)) + int64(cy)
  res

template sub_flags(e: var Emu, a, b: uint32, borrow: uint32 = 0): uint32 =
  let x = a
  let y = b
  let bw = borrow
  let res = x - y - bw
  e.cpu.n_f = (res shr 31) != 0
  e.cpu.z_f = res == 0
  e.cpu.c_f = uint64(x) >= uint64(y) + uint64(bw)
  let rn = (res shr 31) != 0
  let xn = (x shr 31) != 0
  let yn = (y shr 31) != 0
  e.cpu.v_f = (rn and not xn and yn) or (not rn and xn and not yn)
  res

template nz(e: var Emu, v: uint32) =
  let t = v
  e.cpu.n_f = (t shr 31) != 0
  e.cpu.z_f = t == 0

proc check_condition(e: Emu, cond: uint32): bool {.inline.} =
  var result_v: bool
  case cond shr 1
  of 0: result_v = e.cpu.z_f
  of 1: result_v = e.cpu.c_f
  of 2: result_v = e.cpu.n_f
  of 3: result_v = e.cpu.v_f
  of 4: result_v = e.cpu.c_f and not e.cpu.z_f
  of 5: result_v = e.cpu.n_f == e.cpu.v_f
  of 6: result_v = e.cpu.n_f == e.cpu.v_f and not e.cpu.z_f
  else: result_v = true
  if (cond and 1) != 0 and cond != 0b1111: not result_v else: result_v

proc cycles_io(a: uint32, write: bool): uint32 {.inline.} =
  if a - SioStart < 0x10000000'u32: return 0
  if a - ApbStart < 0x10000000'u32: return (if write: 4 else: 3)
  1

template sext8(v: uint32): uint32 = cast[uint32](int32(cast[int8](uint8(v and 0xff))))
template sext16(v: uint32): uint32 = cast[uint32](int32(cast[int16](uint16(v and 0xffff))))

