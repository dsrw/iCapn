# PIO (pio.ts), register level. Upstream steps the state machines 1000 times
# when they are enabled and then from setTimeout, i.e. in wall-clock time
# outside the emulated clock; here they do not run at all. What the firmware
# can see of them is ported: the registers, the FIFOs and their flags, and an
# instruction written to SMn_INSTR when it is a JMP or a SET (what the SDK's
# pio_sm_init and pin-direction helpers execute). Any other forced instruction
# sets `e.unsupported`.
#
# PIO0 SM0's TX FIFO is the sim's LED strip (core.mjs): words written to it go
# to the LED log with their time, and the FIFO stays empty.

const IRQ_PIO0_IRQ0 = 7

proc sm_fifo_stat(m: Sm, i: int): uint32 =
  ((if m.tx.f_empty: 1'u32 shl 24 else: 0) or (if m.tx.f_full: 1'u32 shl 16 else: 0) or
    (if m.rx.f_empty: 1'u32 shl 8 else: 0) or (if m.rx.f_full: 1'u32 else: 0)) shl i

proc pio_int_raw(p: Pio): uint32 =
  result = (p.irq and 0xf) shl 8
  for i in 0 ..< 4:
    if not p.sm[i].tx.f_full: result = result or (0x10'u32 shl i)
    if not p.sm[i].rx.f_empty: result = result or (1'u32 shl i)

proc pio_check_interrupts(e: var Emu, k: int) =
  let p = addr e.pio[k]
  let raw = pio_int_raw(p[])
  e.set_interrupt(IRQ_PIO0_IRQ0 + 2 * k, ((raw and p.irq0_inte) or p.irq0_intf) != 0)
  e.set_interrupt(IRQ_PIO0_IRQ0 + 2 * k + 1, ((raw and p.irq1_inte) or p.irq1_intf) != 0)

proc pio_pins_changed(cur: uint32, value: uint32, first: uint32, count: uint32): uint32 =
  let mask = if count > 31: 0xffffffff'u32 else: ((1'u32 shl count) - 1) shl first
  ((cur and not mask) or ((value shl first) and mask)) and 0x3fffffff'u32

# StateMachine.executeInstruction, for the forced JMP and SET
proc sm_exec(e: var Emu, k: int, i: int, opcode: uint32) =
  let p = addr e.pio[k]
  let m = addr p.sm[i]
  let arg = opcode and 0xff
  case opcode shr 13
  of 0b000:
    let take = case arg shr 5
      of 0b000: true
      of 0b001: m.x == 0
      of 0b010:
        let old = m.x
        m.x = m.x - 1
        old != 0
      of 0b011: m.y == 0
      of 0b100:
        let old = m.y
        m.y = m.y - 1
        old != 0
      of 0b101: m.x != m.y
      of 0b110:
        let pin = int((m.exec_ctrl shr 24) and 0x1f)
        if pin < 30: e.gpio_input_value(pin) else: false
      else:
        let t = (m.shift_ctrl shr 25) and 0x1f
        m.osr_count < (if t != 0: t else: 32)
    if take: m.pc = arg and 0x1f
  of 0b111:
    let data = arg and 0x1f
    let set_base = (m.pin_ctrl shr 5) and 0x1f
    let set_count = (m.pin_ctrl shr 26) and 7
    case arg shr 5
    of 0b000: p.pin_values = pio_pins_changed(p.pin_values, data, set_base, set_count)
    of 0b001: m.x = data
    of 0b010: m.y = data
    of 0b100: p.pin_dirs = pio_pins_changed(p.pin_dirs, data, set_base, set_count)
    else: discard
  else:
    e.unsupported = e.unsupported or UNSUP_PIO
    return
  # side-set (the delay only counts cycles)
  let sideset_count = (m.pin_ctrl shr 29) and 7
  let delay_sideset = (opcode shr 8) and 0x1f
  let side_en = (m.exec_ctrl and (1'u32 shl 30)) != 0
  if sideset_count != 0 and (not side_en or (delay_sideset and 0x10) != 0):
    let v = delay_sideset shr (5 - sideset_count)
    let n = if side_en: sideset_count - 1 else: sideset_count
    let base = (m.pin_ctrl shr 10) and 0x1f
    if (m.exec_ctrl and (1'u32 shl 29)) != 0: p.pin_dirs = pio_pins_changed(p.pin_dirs, v, base, n)
    else: p.pin_values = pio_pins_changed(p.pin_values, v, base, n)

proc sm_read(e: var Emu, k: int, i: int, reg: uint32): uint32 =
  let m = addr e.pio[k].sm[i]
  case reg
  of 0x00: (m.clkdiv_int shl 16) or (m.clkdiv_frac shl 8)
  of 0x04: m.exec_ctrl
  of 0x08: m.shift_ctrl
  of 0x0c: m.pc
  of 0x10: e.pio[k].instr[m.pc]
  of 0x14: m.pin_ctrl
  else: 0

proc sm_write(e: var Emu, k: int, i: int, reg: uint32, value: uint32) =
  let m = addr e.pio[k].sm[i]
  case reg
  of 0x00:
    m.clkdiv_frac = (value shr 8) and 0xff
    m.clkdiv_int = value shr 16
  of 0x04: m.exec_ctrl = (value and 0x7fffffff'u32) or (m.exec_ctrl and 0x80000000'u32)
  of 0x08: m.shift_ctrl = value
  of 0x10: e.sm_exec(k, i, value and 0xffff)
  of 0x14: m.pin_ctrl = value
  else: discard

proc sm_write_fifo(e: var Emu, k: int, i: int, value: uint32) =
  if k == 0 and i == 0:
    if e.led_n < LOG_SIZE:
      e.led_log[e.led_n] = value
      e.led_ns[e.led_n] = e.nanos
      inc e.led_n
    return
  let p = addr e.pio[k]
  let m = addr p.sm[i]
  if m.tx.f_full:
    p.fdebug = p.fdebug or ((1'u32 shl 16) shl i)
    return
  m.tx.f_push(value)
  p.tx_stall = p.tx_stall and not ((1'u32 shl 24) shl i)
  if m.tx.f_full: e.pio_check_interrupts(k)

proc sm_read_fifo(e: var Emu, k: int, i: int): uint32 =
  let p = addr e.pio[k]
  let m = addr p.sm[i]
  if m.rx.f_empty:
    p.fdebug = p.fdebug or ((1'u32 shl 8) shl i)
    return 0
  result = m.rx.f_pull()
  p.rx_stall = p.rx_stall and not (1'u32 shl i)
  if m.rx.f_empty: e.pio_check_interrupts(k)

proc pio_read(e: var Emu, k: int, offset: uint32): uint32 =
  if offset >= 0xc8 and offset <= 0x124:
    let i = int((offset - 0xc8) div 0x18)
    let reg = (offset - 0xc8) mod 0x18
    if reg <= 0x14: return e.sm_read(k, i, reg)
  let p = addr e.pio[k]
  case offset
  of 0x000:
    for i in 0 ..< 4:
      if p.sm[i].enabled: result = result or (1'u32 shl i)
  of 0x004:
    for i in 0 ..< 4: result = result or sm_fifo_stat(p.sm[i], i)
  of 0x008: result = p.fdebug
  of 0x00c:
    for i in 0 ..< 4:
      result = result or ((uint32(p.sm[i].tx.used) and 0xf) shl (8 * i)) or
        ((uint32(p.sm[i].rx.used) and 0xf) shl (8 * i + 4))
  of 0x020, 0x024, 0x028, 0x02c: result = e.sm_read_fifo(k, int((offset - 0x20) shr 2))
  of 0x030: result = p.irq
  of 0x034: result = 0
  of 0x038: result = p.input_sync_bypass
  of 0x03c: result = p.pin_values
  of 0x040: result = p.pin_dirs
  of 0x044: result = 0x200404
  of 0x128: result = pio_int_raw(p[])
  of 0x12c: result = p.irq0_inte
  of 0x130: result = p.irq0_intf
  of 0x134: result = (pio_int_raw(p[]) and p.irq0_inte) or p.irq0_intf
  of 0x138: result = p.irq1_inte
  of 0x13c: result = p.irq1_intf
  of 0x140: result = (pio_int_raw(p[]) and p.irq1_inte) or p.irq1_intf
  else: result = 0xffffffff'u32

proc pio_write(e: var Emu, k: int, offset: uint32, value: uint32) =
  if offset >= 0x48 and offset <= 0xc4:
    e.pio[k].instr[(offset - 0x48) shr 2] = value and 0xffff
    return
  if offset >= 0xc8 and offset <= 0x124:
    let i = int((offset - 0xc8) div 0x18)
    let reg = (offset - 0xc8) mod 0x18
    if reg <= 0x14:
      e.sm_write(k, i, reg, value)
      return
  let p = addr e.pio[k]
  case offset
  of 0x000:
    for i in 0 ..< 4:
      p.sm[i].enabled = (value and (1'u32 shl i)) != 0
      if (value and (1'u32 shl (4 + i))) != 0:   # restart
        p.sm[i].waiting = false
        p.sm[i].osr_count = 32
    p.stopped = (value and 0xf) == 0
  of 0x008:
    p.fdebug = p.fdebug and not e.raw_write[Periph(ord(PE_PIO0) + k)]
    p.fdebug = p.fdebug or p.tx_stall or p.rx_stall
  of 0x010, 0x014, 0x018, 0x01c: e.sm_write_fifo(k, int((offset - 0x10) shr 2), value)
  of 0x030:
    p.irq = p.irq and not e.raw_write[Periph(ord(PE_PIO0) + k)]
    e.pio_check_interrupts(k)
  of 0x038: p.input_sync_bypass = value
  of 0x034:
    p.irq = p.irq or value
    e.pio_check_interrupts(k)
  of 0x12c:
    p.irq0_inte = value and 0xfff
    e.pio_check_interrupts(k)
  of 0x130:
    p.irq0_intf = value and 0xfff
    e.pio_check_interrupts(k)
  of 0x138:
    p.irq1_inte = value and 0xfff
    e.pio_check_interrupts(k)
  of 0x13c:
    p.irq1_intf = value and 0xfff
    e.pio_check_interrupts(k)
  else: discard

proc init_pio(e: var Emu) =
  for k in 0 ..< 2:
    e.pio[k].stopped = true
    for i in 0 ..< 4:
      let m = addr e.pio[k].sm[i]
      m.clkdiv_int = 1
      m.exec_ctrl = 0x1f'u32 shl 12
      m.shift_ctrl = 0b11'u32 shl 18
      m.pin_ctrl = 0x5'u32 shl 26
      m.rx.f_init(4)
      m.tx.f_init(4)
