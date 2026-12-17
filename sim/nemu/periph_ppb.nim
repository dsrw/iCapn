# PPB (peripherals/ppb.ts): the core's private bus: NVIC, SCB bits, SysTick.
# Each core has its own: the registers are the running core's (`e.cpu`), and
# core1 has its own SysTick counter. With dual-core on, SCR is kept too (the
# bootrom's core1 wait sets SEVONPEND); with it off, it reads as upstream's.

proc vect_pending(e: Emu): uint32

# The running core's SysTick counter.
template systick_t(e: var Emu): ptr Timer32 =
  (if e.core == 0: addr e.systick else: addr e.systick1)

proc systick_fired(e: var Emu, k: int) =
  let c = e.cpu_of(int32(k))
  c.systick_count_flag = true
  if c.systick_int_enable:
    c.pending_systick = true
    c.interrupts_updated = true
  t32_set(e, (if k == 0: addr e.systick else: addr e.systick1), float64(c.systick_reload))

proc ppb_read(e: var Emu, offset: uint32): uint32 =
  e.exit_block = true
  case offset
  of 0xd00: 0x410cc601'u32
  of 0xd04:
    let pending = e.cpu.pending_interrupts != 0 or e.cpu.pending_pendsv or e.cpu.pending_systick or e.cpu.pending_svcall
    (if e.cpu.pending_nmi: 1'u32 shl 31 else: 0) or
      (if e.cpu.pending_pendsv: 1'u32 shl 28 else: 0) or
      (if e.cpu.pending_systick: 1'u32 shl 26 else: 0) or
      (if pending: 1'u32 shl 22 else: 0) or
      (e.vect_pending() shl 12) or
      (e.cpu.ipsr and 0x1ff)
  of 0xd08: e.cpu.vtor
  of 0x200, 0x280: e.cpu.pending_interrupts
  of 0x100, 0x180: e.cpu.enabled_interrupts
  of 0x400, 0x404, 0x408, 0x40c, 0x410, 0x414, 0x418, 0x41c:
    let reg_index = (offset - 0x400) shr 2
    var r = 0'u32
    for byte_index in 0'u32 ..< 4:
      let n = reg_index * 4 + byte_index
      for priority in 0'u32 ..< 4:
        if (e.cpu.interrupt_priorities[priority] and (1'u32 shl n)) != 0:
          r = r or (priority shl (8 * byte_index + 6))
    r
  of 0xd1c: e.cpu.shpr2
  of 0xd20: e.cpu.shpr3
  of 0x010:
    let v = (if e.cpu.systick_count_flag: 1'u32 shl 16 else: 0) or
      (if e.cpu.systick_clk_source: 4'u32 else: 0) or
      (if e.cpu.systick_int_enable: 2'u32 else: 0) or
      (if e.systick_t.enabled: 1'u32 else: 0)
    e.cpu.systick_count_flag = false
    v
  of 0x018: t32_counter(e, e.systick_t)
  of 0x014: e.cpu.systick_reload
  of 0x01c: 0x0000270f'u32
  of 0xd10: (if e.dual: e.cpu.scr else: 0xffffffff'u32)
  else: 0xffffffff'u32

proc ppb_write(e: var Emu, offset: uint32, value: uint32) =
  e.exit_block = true
  const HARDWARE_INTERRUPT_MASK = (1'u32 shl MAX_HARDWARE_IRQ) - 1
  case offset
  of 0xd04:
    if (value and (1'u32 shl 31)) != 0:
      e.cpu.pending_nmi = true
      e.cpu.interrupts_updated = true
    if (value and (1'u32 shl 28)) != 0:
      e.cpu.pending_pendsv = true
      e.cpu.interrupts_updated = true
    if (value and (1'u32 shl 27)) != 0:
      e.cpu.pending_pendsv = false
    if (value and (1'u32 shl 26)) != 0:
      e.cpu.pending_systick = true
      e.cpu.interrupts_updated = true
    if (value and (1'u32 shl 25)) != 0:
      e.cpu.pending_systick = false
  of 0xd08: e.cpu.vtor = value
  of 0x200:
    e.cpu.pending_interrupts = e.cpu.pending_interrupts or value
    e.cpu.interrupts_updated = true
  of 0x280:
    e.cpu.pending_interrupts = e.cpu.pending_interrupts and (not value or HARDWARE_INTERRUPT_MASK)
  of 0x100:
    e.cpu.enabled_interrupts = e.cpu.enabled_interrupts or value
    e.cpu.interrupts_updated = true
  of 0x180:
    e.cpu.enabled_interrupts = e.cpu.enabled_interrupts and not value
  of 0x400, 0x404, 0x408, 0x40c, 0x410, 0x414, 0x418, 0x41c:
    let reg_index = (offset - 0x400) shr 2
    for byte_index in 0'u32 ..< 4:
      let n = reg_index * 4 + byte_index
      let new_priority = (value shr (8 * byte_index + 6)) and 3
      for priority in 0 ..< 4:
        e.cpu.interrupt_priorities[priority] = e.cpu.interrupt_priorities[priority] and not (1'u32 shl n)
      e.cpu.interrupt_priorities[new_priority] = e.cpu.interrupt_priorities[new_priority] or (1'u32 shl n)
    e.cpu.interrupts_updated = true
  of 0xd1c: e.cpu.shpr2 = value
  of 0xd20: e.cpu.shpr3 = value
  of 0x010:
    e.cpu.systick_clk_source = (value and 4) != 0
    e.cpu.systick_int_enable = (value and 2) != 0
    t32_set_enable(e, e.systick_t, (value and 1) != 0)
  of 0x018: t32_set(e, e.systick_t, 0)
  of 0x014: e.cpu.systick_reload = value
  of 0xd10:
    if e.dual: e.cpu.scr = value and 0x16
  else: discard

# A core's SysTick, as upstream's constructor and reset() make it (for core1:
# with that core in `cpu`).
proc init_systick(e: var Emu, t: ptr Timer32, k: int32): int32 =
  t32_init(t, 125e6)
  result = pa_create(e, t, PK_SYSTICK, k)
  t32_set_top(e, t, float64(0xffffff))
  t32_set_mode(e, t, TM_DECREMENT)
  pa_set_target(e, result, 0)
  pa_set_enable(e, result, true)
  # reset()
  e.ppb_write(0x010, 0)
  e.ppb_write(0x014, 0xffffff)
  t32_set(e, t, float64(0xffffff))

proc init_ppb(e: var Emu) =
  e.systick_pal = e.init_systick(addr e.systick, 0)
