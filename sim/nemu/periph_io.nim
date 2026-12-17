# GPIO pins (gpio-pin.ts), IO_BANK0 (io.ts), the pads (pads.ts) and the PWM
# (pwm.ts). Pin listeners are not modelled: nothing in the sim registers one,
# so `checkForUpdates` has no effect.

const
  IRQ_PWM_WRAP = 4
  IRQ_IO_BANK0 = 13

proc gpio_raw_output_enable(e: Emu, i: int): bool =
  let bit = 1'u32 shl i
  case e.gpio_ctrl[i] and 0x1f
  of 4: (e.pwm_gpio_dir and bit) != 0
  of 5: (e.sio_gpio_oe and bit) != 0
  of 6: (e.pio[0].pin_dirs and bit) != 0
  of 7: (e.pio[1].pin_dirs and bit) != 0
  else: false

proc gpio_raw_output_value(e: Emu, i: int): bool =
  let bit = 1'u32 shl i
  case e.gpio_ctrl[i] and 0x1f
  of 4: (e.pwm_gpio_value and bit) != 0
  of 5: (e.sio_gpio_value and bit) != 0
  of 6: (e.pio[0].pin_values and bit) != 0
  of 7: (e.pio[1].pin_values and bit) != 0
  else: false

proc gpio_output_value(e: Emu, i: int): bool =
  apply_override(e.gpio_raw_output_value(i), (e.gpio_ctrl[i] shr 8) and 3)

proc gpio_output_enable(e: Emu, i: int): bool =
  apply_override(e.gpio_raw_output_enable(i), (e.gpio_ctrl[i] shr 12) and 3)

proc gpio_raw_interrupt(e: Emu, i: int): bool =
  ((e.gpio_irq_status[i] and e.gpio_irq_enable[i]) or e.gpio_irq_force[i]) != 0

proc gpio_irq_value(e: Emu, i: int): bool =
  apply_override(e.gpio_raw_interrupt(i), (e.gpio_ctrl[i] shr 28) and 3)

proc gpio_status(e: Emu, i: int): uint32 =
  (if e.gpio_irq_value(i): 1'u32 shl 26 else: 0) or
    (if e.gpio_raw_interrupt(i): 1'u32 shl 24 else: 0) or
    (if e.gpio_input_value(i): 1'u32 shl 19 else: 0) or
    (if e.gpio_raw_input[i]: 1'u32 shl 17 else: 0) or
    (if e.gpio_output_enable(i): 1'u32 shl 13 else: 0) or
    (if e.gpio_raw_output_enable(i): 1'u32 shl 12 else: 0) or
    (if e.gpio_output_value(i): 1'u32 shl 9 else: 0) or
    (if e.gpio_raw_output_value(i): 1'u32 shl 8 else: 0)

proc update_io_interrupt(e: var Emu) =
  var v = false
  for i in 0 ..< 30:
    if e.gpio_irq_value(i): v = true
  e.set_interrupt(IRQ_IO_BANK0, v)

proc pwm_gpio_on_input(e: var Emu, index: int)

# GPIOPin.setInputValue
proc gpio_set_input*(e: var Emu, i: int, value: bool) =
  e.gpio_raw_input[i] = value
  let prev = e.gpio_irq_value(i)
  if value and (e.gpio_pad[i] and 0x40) != 0:
    e.gpio_irq_status[i] = (e.gpio_irq_status[i] or 8 or 2) and not 1'u32
  else:
    e.gpio_irq_status[i] = (e.gpio_irq_status[i] or 4 or 1) and not 2'u32
  if e.gpio_irq_value(i) != prev:
    e.update_io_interrupt()
  if (e.gpio_ctrl[i] and 0x1f) == 4:
    e.pwm_gpio_on_input(i)
  # (a PIO machine waiting on this pin would re-check here: machines don't run)

proc gpio_update_irq_value(e: var Emu, i: int, value: uint32) =
  if (value and 4) != 0 and (e.gpio_irq_status[i] and 4) != 0:
    e.gpio_irq_status[i] = e.gpio_irq_status[i] and not 4'u32
    e.update_io_interrupt()
  if (value and 8) != 0 and (e.gpio_irq_status[i] and 8) != 0:
    e.gpio_irq_status[i] = e.gpio_irq_status[i] and not 8'u32
    e.update_io_interrupt()

proc io_read(e: var Emu, offset: uint32): uint32 =
  if offset <= 0x0ec:
    let i = int(offset shr 3)
    return if (offset and 4) != 0: e.gpio_ctrl[i] else: e.gpio_status(i)
  if offset >= 0xf0 and offset <= 0x12c:
    let start = int(offset and 0xf) * 2
    let reg = offset and not 0xf'u32
    var r = 0'u32
    for index in countdown(7, 0):
      let p = index + start
      if p >= 30: continue
      r = r shl 4
      case reg
      of 0xf0: r = r or e.gpio_irq_status[p]
      of 0x100: r = r or e.gpio_irq_enable[p]
      of 0x110: r = r or e.gpio_irq_force[p]
      of 0x120: r = r or ((e.gpio_irq_status[p] and e.gpio_irq_enable[p]) or e.gpio_irq_force[p])
      else: discard
    return r
  0xffffffff'u32

proc io_write(e: var Emu, offset: uint32, value: uint32) =
  if offset <= 0x0ec:
    if (offset and 4) != 0: e.gpio_ctrl[offset shr 3] = value
    return
  if offset >= 0xf0 and offset <= 0x12c:
    let start = int(offset and 0xf) * 2
    let reg = offset and not 0xf'u32
    let raw = e.raw_write[PE_IO]
    for index in 0 ..< 8:
      let p = index + start
      if p >= 30: continue
      let pin_value = (value shr (index * 4)) and 0xf
      case reg
      of 0xf0: e.gpio_update_irq_value(p, (raw shr (index * 4)) and 0xf)
      of 0x100:
        if e.gpio_irq_enable[p] != pin_value:
          e.gpio_irq_enable[p] = pin_value
          e.update_io_interrupt()
      of 0x110:
        if e.gpio_irq_force[p] != pin_value:
          e.gpio_irq_force[p] = pin_value
          e.update_io_interrupt()
      else: discard

# ---- pads ----

proc pads_read(e: Emu, bank: int, offset: uint32): uint32 =
  let last = if bank == 1: 0x18'u32 else: 0x78'u32
  if offset >= 4 and offset <= last:
    let i = int((offset - 4) shr 2)
    return if bank == 1: e.qspi_pad[i] else: e.gpio_pad[i]
  if offset == 0: return e.pads_vsel[bank]
  0xffffffff'u32

proc pads_write(e: var Emu, bank: int, offset: uint32, value: uint32) =
  let last = if bank == 1: 0x18'u32 else: 0x78'u32
  if offset >= 4 and offset <= last:
    let i = int((offset - 4) shr 2)
    if bank == 1:
      # QSPI pins: their interrupts are not wired to anything (IO_QSPI is
      # unimplemented upstream), so only the pad value is kept.
      e.qspi_pad[i] = value
    else:
      let old_ie = (e.gpio_pad[i] and 0x40) != 0
      e.gpio_pad[i] = value
      if old_ie != ((value and 0x40) != 0):
        e.gpio_set_input(i, e.gpio_raw_input[i])
    return
  if offset == 0: e.pads_vsel[bank] = value and 1

# ---- PWM ----

proc pwm_check_interrupts(e: var Emu) =
  e.set_interrupt(IRQ_PWM_WRAP, ((e.pwm_int_raw and e.pwm_int_enable) or e.pwm_int_force) != 0)

proc pwm_gpio_set(e: var Emu, index: int, value: bool) =
  let bit = 1'u32 shl index
  e.pwm_gpio_value = if value: e.pwm_gpio_value or bit else: e.pwm_gpio_value and not bit

proc pwm_gpio_set_dir(e: var Emu, index: int, output: bool) =
  let bit = 1'u32 shl index
  e.pwm_gpio_dir = if output: e.pwm_gpio_dir or bit else: e.pwm_gpio_dir and not bit

template pin_a2(i: int): int = (if i < 7: 16 + i * 2 else: -1)
template pin_b2(i: int): int = (if i < 7: 16 + i * 2 + 1 else: -1)

proc pwm_b_value(e: Emu, i: int): bool =
  e.gpio_input_value(i * 2 + 1) or (if pin_b2(i) > 0: e.gpio_input_value(pin_b2(i)) else: false)

proc pwm_set_a(e: var Emu, i: int, v: bool) =
  let v = if (e.pwm[i].csr and 4) != 0: not v else: v
  e.pwm_gpio_set(i * 2, v)
  if pin_a2(i) >= 0: e.pwm_gpio_set(pin_a2(i), v)

proc pwm_set_b(e: var Emu, i: int, v: bool) =
  let v = if (e.pwm[i].csr and 8) != 0: not v else: v
  e.pwm_gpio_set(i * 2 + 1, v)
  if pin_b2(i) >= 0: e.pwm_gpio_set(pin_b2(i), v)

proc pwm_set_b_direction(e: var Emu, i: int, v: bool) =
  e.pwm_gpio_set_dir(i * 2 + 1, v)
  if pin_b2(i) >= 0: e.pwm_gpio_set_dir(pin_b2(i), v)

proc pwm_update_double_buffered(e: var Emu, i: int) =
  let ch = addr e.pwm[i]
  if ch.cc_updated:
    pa_set_target(e, ch.pal_b, float64(ch.cc shr 16))
    pa_set_target(e, ch.pal_a, float64(ch.cc and 0xffff))
    ch.cc_updated = false
  if ch.top_updated:
    t32_set_top(e, addr ch.timer, float64(ch.top))
    ch.top_updated = false

proc pwm_update_enable(e: var Emu, i: int) =
  let ch = addr e.pwm[i]
  let en = (ch.csr and 1) != 0 and
    (ch.div_mode == 0 or (ch.div_mode == 1 and e.pwm_b_value(i)))
  t32_set_enable(e, addr ch.timer, en)

proc pwm_wrap(e: var Emu, i: int) =
  e.pwm_int_raw = e.pwm_int_raw or (1'u32 shl i)
  e.pwm_check_interrupts()
  e.pwm_update_double_buffered(i)
  if (e.pwm[i].csr and 2) == 0:
    e.pwm_set_a(i, e.pals[e.pwm[i].pal_a].target > 0)
    e.pwm_set_b(i, e.pals[e.pwm[i].pal_b].target > 0)

proc pwm_ch_read(e: var Emu, i: int, reg: uint32): uint32 =
  case reg
  of 0x00: e.pwm[i].csr
  of 0x04: e.pwm[i].dv
  of 0x08: t32_counter(e, addr e.pwm[i].timer)
  of 0x0c: e.pwm[i].cc
  of 0x10: e.pwm[i].top
  else: 0

proc pwm_ch_write(e: var Emu, i: int, reg: uint32, value: uint32) =
  let ch = addr e.pwm[i]
  case reg
  of 0x00:
    if (value and 1) != 0 and (ch.csr and 1) == 0:
      e.pwm_update_double_buffered(i)
    ch.csr = value and not 0xc0'u32
    if (value and 1) != 0:
      if (value and 0x80) != 0: t32_advance(e, addr ch.timer, 1)
      if (value and 0x40) != 0: t32_advance(e, addr ch.timer, -1)
    ch.div_mode = (ch.csr shr 4) and 3
    e.pwm_set_b_direction(i, ch.div_mode == 0)
    e.pwm_update_enable(i)
    ch.last_b = e.pwm_b_value(i)
    t32_set_mode(e, addr ch.timer, if (value and 2) != 0: TM_ZIGZAG else: TM_INCREMENT)
  of 0x04:
    ch.dv = value and 0x000fffff
    let iv = (value shr 4) and 0xff
    let fv = value and 0xf
    t32_set_prescaler(e, addr ch.timer, float64(if iv != 0: iv else: 256) + float64(fv) / 16)
  of 0x08: t32_set(e, addr ch.timer, float64(value and 0xffff))
  of 0x0c:
    ch.cc = value
    ch.cc_updated = true
  of 0x10:
    ch.top = value and 0xffff
    ch.top_updated = true
  else: discard

proc pwm_set_en(e: var Emu, i: int, value: bool) =
  if value and (e.pwm[i].csr and 1) == 0:
    e.pwm_update_double_buffered(i)
  if value: e.pwm[i].csr = e.pwm[i].csr or 1
  else: e.pwm[i].csr = e.pwm[i].csr and not 1'u32
  e.pwm_update_enable(i)

proc pwm_gpio_b_changed(e: var Emu, i: int) =
  let ch = addr e.pwm[i]
  let value = e.pwm_b_value(i)
  if value == ch.last_b: return
  ch.last_b = value
  case ch.div_mode
  of 1: e.pwm_update_enable(i)
  of 2:
    if value: ch.tick_counter += 1
  of 3:
    if not value: ch.tick_counter += 1
  else: discard
  if ch.tick_counter >= ch.timer.prescaler_value:
    t32_advance(e, addr ch.timer, 1)
    ch.tick_counter -= ch.timer.prescaler_value

proc pwm_gpio_on_input(e: var Emu, index: int) =
  # upstream tests `gpioDirection && 1 << index`: any output pin at all returns
  if e.pwm_gpio_dir != 0: return
  for i in 0 ..< 8:
    if i * 2 + 1 == index or pin_b2(i) == index:
      e.pwm_gpio_b_changed(i)

proc pwm_read(e: var Emu, offset: uint32): uint32 =
  if offset < 0xa0:
    return e.pwm_ch_read(int(offset div 0x14), offset mod 0x14)
  case offset
  of 0xa0: 0      # upstream reads `channel.en`, which has no getter
  of 0xa4: e.pwm_int_raw
  of 0xa8: e.pwm_int_enable
  of 0xac: e.pwm_int_force
  of 0xb0: (e.pwm_int_raw and e.pwm_int_enable) or e.pwm_int_force
  else: 0xffffffff'u32

proc pwm_write(e: var Emu, offset: uint32, value: uint32) =
  if offset < 0xa0:
    e.pwm_ch_write(int(offset div 0x14), offset mod 0x14, value)
    return
  case offset
  of 0xa0:
    for i in countdown(7, 0): e.pwm_set_en(i, (value and (1'u32 shl i)) != 0)
  of 0xa4:
    e.pwm_int_raw = e.pwm_int_raw and not (value and 0xff)
    e.pwm_check_interrupts()
  of 0xa8:
    e.pwm_int_enable = value and 0xff
    e.pwm_check_interrupts()
  of 0xac:
    e.pwm_int_force = value and 0xff
    e.pwm_check_interrupts()
  else: discard

proc pwm_clock_changed(e: var Emu) =
  for i in 0 ..< 8: t32_set_frequency(e, addr e.pwm[i].timer, e.clk_sys)

# the PWMChannel constructors, then RP2040.reset()'s pwm.reset()
proc init_pwm(e: var Emu) =
  for i in 0 ..< 8:
    let ch = addr e.pwm[i]
    t32_init(addr ch.timer, e.clk_sys)
    ch.pal_a = pa_create(e, addr ch.timer, PK_PWM_A, int32(i))
    ch.pal_b = pa_create(e, addr ch.timer, PK_PWM_B, int32(i))
    ch.pal_bottom = pa_create(e, addr ch.timer, PK_PWM_BOTTOM, int32(i))
    ch.counting_up = true
    pa_set_enable(e, ch.pal_a, true)
    pa_set_enable(e, ch.pal_b, true)
    pa_set_enable(e, ch.pal_bottom, true)

proc reset_pwm*(e: var Emu) =
  e.pwm_gpio_dir = 0xffffffff'u32
  for i in 0 ..< 8:
    e.pwm_ch_write(i, 0x00, 0)
    e.pwm_ch_write(i, 0x04, 0x01 shl 4)
    e.pwm_ch_write(i, 0x08, 0)
    e.pwm_ch_write(i, 0x0c, 0)
    e.pwm_ch_write(i, 0x10, 0xffff)
    e.pwm[i].counting_up = true
    t32_set_enable(e, addr e.pwm[i].timer, false)
    t32_reset(e, addr e.pwm[i].timer)
