# SIO (sio.ts): GPIO in/out, the hardware divider, spinlocks. Single-core (as
# upstream) there is no inter-core FIFO: its registers read as invalid
# (0xffffffff), which is what the firmware's core1 probe sees. With dual-core
# on, CPUID is the running core's and the FIFOs are dual.nim's; the divider is
# per core (it's in `Cpu`).
# TODO the interpolators (sio.ts INTERP*), unused by the firmware.

# GPIOPin.inputValue (gpio-pin.ts)
proc apply_override(value: bool, override: uint32): bool =
  case override
  of 1: not value
  of 2: false
  of 3: true
  else: value

proc gpio_input_value(e: Emu, i: int): bool =
  let input_enable = (e.gpio_pad[i] and 0x40) != 0
  apply_override(e.gpio_raw_input[i] and input_enable, (e.gpio_ctrl[i] shr 16) and 3)

proc qspi_input_value(e: Emu, i: int): bool =
  let input_enable = (e.qspi_pad[i] and 0x40) != 0
  apply_override(e.qspi_raw_input[i] and input_enable, (e.qspi_ctrl[i] shr 16) and 3)

proc gpio_values*(e: Emu): uint32 =
  for i in 0 ..< 30:
    if e.gpio_input_value(i): result = result or (1'u32 shl i)

proc sio_update_divider(e: var Emu, signed: bool) =
  if e.cpu.div_divisor == 0:
    e.cpu.div_quotient = if e.cpu.div_dividend > 0: -1.0 else: 1.0
    e.cpu.div_remainder = float64(e.cpu.div_dividend)
  elif signed:
    let a = int64(cast[int32](e.cpu.div_dividend))
    let b = int64(cast[int32](e.cpu.div_divisor))
    e.cpu.div_quotient = float64(a) / float64(b)
    e.cpu.div_remainder = float64(a mod b)     # both truncate toward zero, like JS %
  else:
    e.cpu.div_quotient = float64(e.cpu.div_dividend) / float64(e.cpu.div_divisor)
    e.cpu.div_remainder = float64(e.cpu.div_dividend mod e.cpu.div_divisor)
  e.cpu.div_csr = 3
  e.cpu.cycles += 8

proc sio_read(e: var Emu, offset: uint32): uint32 =
  e.exit_block = true
  if offset >= 0x100 and offset <= 0x17c:
    let mask = 1'u32 shl ((offset - 0x100) div 4)
    if (e.spin_lock and mask) != 0: return 0
    e.spin_lock = e.spin_lock or mask
    return mask
  case offset
  of 0x004: e.gpio_values()
  of 0x008:
    var r = 0'u32
    for i in 0 ..< 6:
      if e.qspi_input_value(i): r = r or (1'u32 shl i)
    r
  of 0x010: e.sio_gpio_value
  of 0x020: e.sio_gpio_oe
  of 0x030: e.sio_qspi_value
  of 0x040: e.sio_qspi_oe
  of 0x014, 0x018, 0x01c, 0x024, 0x028, 0x02c, 0x034, 0x038, 0x03c, 0x044, 0x048, 0x04c: 0
  of 0x000: uint32(e.core)
  of 0x050, 0x058: (if e.dual: e.sio_fifo_read(offset) else: 0xffffffff'u32)
  of 0x05c: e.spin_lock
  of 0x060, 0x068: e.cpu.div_dividend
  of 0x064, 0x06c: e.cpu.div_divisor
  of 0x070:
    e.cpu.div_csr = e.cpu.div_csr and not 2'u32
    to_u32(e.cpu.div_quotient)
  of 0x074: to_u32(e.cpu.div_remainder)
  of 0x078: e.cpu.div_csr
  else: 0xffffffff'u32

proc sio_write(e: var Emu, offset: uint32, value: uint32) =
  e.exit_block = true
  const GpioMask = 0x3fffffff'u32
  if offset >= 0x100 and offset <= 0x17c:
    e.spin_lock = e.spin_lock and not (1'u32 shl ((offset - 0x100) div 4))
    return
  case offset
  of 0x010: e.sio_gpio_value = value and GpioMask
  of 0x014: e.sio_gpio_value = e.sio_gpio_value or (value and GpioMask)
  of 0x018: e.sio_gpio_value = e.sio_gpio_value and not value
  of 0x01c: e.sio_gpio_value = e.sio_gpio_value xor (value and GpioMask)
  of 0x020: e.sio_gpio_oe = value and GpioMask
  of 0x024: e.sio_gpio_oe = e.sio_gpio_oe or (value and GpioMask)
  of 0x028: e.sio_gpio_oe = e.sio_gpio_oe and not value
  of 0x02c: e.sio_gpio_oe = e.sio_gpio_oe xor (value and GpioMask)
  of 0x030: e.sio_qspi_value = value and GpioMask
  of 0x034: e.sio_qspi_value = e.sio_qspi_value or (value and GpioMask)
  of 0x038: e.sio_qspi_value = e.sio_qspi_value and not value
  of 0x03c: e.sio_qspi_value = e.sio_qspi_value xor (value and GpioMask)
  of 0x040: e.sio_qspi_oe = value and GpioMask
  of 0x044: e.sio_qspi_oe = e.sio_qspi_oe or (value and GpioMask)
  of 0x048: e.sio_qspi_oe = e.sio_qspi_oe and not value
  of 0x04c: e.sio_qspi_oe = e.sio_qspi_oe xor (value and GpioMask)
  of 0x060:
    e.cpu.div_dividend = value
    e.sio_update_divider(false)
  of 0x068:
    e.cpu.div_dividend = value
    e.sio_update_divider(true)
  of 0x064:
    e.cpu.div_divisor = value
    e.sio_update_divider(false)
  of 0x06c:
    e.cpu.div_divisor = value
    e.sio_update_divider(true)
  of 0x070:
    e.cpu.div_quotient = float64(value)
    e.cpu.div_csr = 3
  of 0x074:
    e.cpu.div_remainder = float64(value)
    e.cpu.div_csr = 3
  of 0x050, 0x054:
    if e.dual: e.sio_fifo_write(offset, value)
  else: discard
  # (pin listeners would be told about output changes here; nothing listens)
