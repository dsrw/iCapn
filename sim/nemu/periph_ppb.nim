# PPB (peripherals/ppb.ts): the core's private bus: NVIC, SCB bits, SysTick.

proc vect_pending(e: Emu): uint32

proc systick_fired(e: var Emu) =
  e.systick_count_flag = true
  if e.systick_int_enable:
    e.pending_systick = true
    e.interrupts_updated = true
  t32_set(e, addr e.systick, float64(e.systick_reload))

proc ppb_read(e: var Emu, offset: uint32): uint32 =
  e.exit_block = true
  case offset
  of 0xd00: 0x410cc601'u32
  of 0xd04:
    let pending = e.pending_interrupts != 0 or e.pending_pendsv or e.pending_systick or e.pending_svcall
    (if e.pending_nmi: 1'u32 shl 31 else: 0) or
      (if e.pending_pendsv: 1'u32 shl 28 else: 0) or
      (if e.pending_systick: 1'u32 shl 26 else: 0) or
      (if pending: 1'u32 shl 22 else: 0) or
      (e.vect_pending() shl 12) or
      (e.ipsr and 0x1ff)
  of 0xd08: e.vtor
  of 0x200, 0x280: e.pending_interrupts
  of 0x100, 0x180: e.enabled_interrupts
  of 0x400, 0x404, 0x408, 0x40c, 0x410, 0x414, 0x418, 0x41c:
    let reg_index = (offset - 0x400) shr 2
    var r = 0'u32
    for byte_index in 0'u32 ..< 4:
      let n = reg_index * 4 + byte_index
      for priority in 0'u32 ..< 4:
        if (e.interrupt_priorities[priority] and (1'u32 shl n)) != 0:
          r = r or (priority shl (8 * byte_index + 6))
    r
  of 0xd1c: e.shpr2
  of 0xd20: e.shpr3
  of 0x010:
    let v = (if e.systick_count_flag: 1'u32 shl 16 else: 0) or
      (if e.systick_clk_source: 4'u32 else: 0) or
      (if e.systick_int_enable: 2'u32 else: 0) or
      (if e.systick.enabled: 1'u32 else: 0)
    e.systick_count_flag = false
    v
  of 0x018: t32_counter(e, addr e.systick)
  of 0x014: e.systick_reload
  of 0x01c: 0x0000270f'u32
  else: 0xffffffff'u32

proc ppb_write(e: var Emu, offset: uint32, value: uint32) =
  e.exit_block = true
  const HardwareInterruptMask = (1'u32 shl MaxHardwareIrq) - 1
  case offset
  of 0xd04:
    if (value and (1'u32 shl 31)) != 0:
      e.pending_nmi = true
      e.interrupts_updated = true
    if (value and (1'u32 shl 28)) != 0:
      e.pending_pendsv = true
      e.interrupts_updated = true
    if (value and (1'u32 shl 27)) != 0:
      e.pending_pendsv = false
    if (value and (1'u32 shl 26)) != 0:
      e.pending_systick = true
      e.interrupts_updated = true
    if (value and (1'u32 shl 25)) != 0:
      e.pending_systick = false
  of 0xd08: e.vtor = value
  of 0x200:
    e.pending_interrupts = e.pending_interrupts or value
    e.interrupts_updated = true
  of 0x280:
    e.pending_interrupts = e.pending_interrupts and (not value or HardwareInterruptMask)
  of 0x100:
    e.enabled_interrupts = e.enabled_interrupts or value
    e.interrupts_updated = true
  of 0x180:
    e.enabled_interrupts = e.enabled_interrupts and not value
  of 0x400, 0x404, 0x408, 0x40c, 0x410, 0x414, 0x418, 0x41c:
    let reg_index = (offset - 0x400) shr 2
    for byte_index in 0'u32 ..< 4:
      let n = reg_index * 4 + byte_index
      let new_priority = (value shr (8 * byte_index + 6)) and 3
      for priority in 0 ..< 4:
        e.interrupt_priorities[priority] = e.interrupt_priorities[priority] and not (1'u32 shl n)
      e.interrupt_priorities[new_priority] = e.interrupt_priorities[new_priority] or (1'u32 shl n)
    e.interrupts_updated = true
  of 0xd1c: e.shpr2 = value
  of 0xd20: e.shpr3 = value
  of 0x010:
    e.systick_clk_source = (value and 4) != 0
    e.systick_int_enable = (value and 2) != 0
    t32_set_enable(e, addr e.systick, (value and 1) != 0)
  of 0x018: t32_set(e, addr e.systick, 0)
  of 0x014: e.systick_reload = value
  else: discard

proc init_ppb(e: var Emu) =
  let t = addr e.systick
  t32_init(t, 125e6)
  e.systick_pal = pa_create(e, t, pk_systick, 0)
  t32_set_top(e, t, float64(0xffffff))
  t32_set_mode(e, t, tm_decrement)
  pa_set_target(e, e.systick_pal, 0)
  pa_set_enable(e, e.systick_pal, true)
  # reset()
  e.ppb_write(0x010, 0)
  e.ppb_write(0x014, 0xffffff)
  t32_set(e, t, float64(0xffffff))
