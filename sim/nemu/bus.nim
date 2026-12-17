# The RP2040's address decoding (rp2040.ts readUint32 & co.) and the core's
# fast paths in front of it (cortex-m0-core.ts readUint32 & co.).
#
# Upstream computes some addresses as unwrapped JavaScript sums (a register plus
# a register can exceed 2^32), and its 16- and 8-bit slow paths compare the
# unwrapped value against the SRAM and flash ranges; so those take the address
# as a uint64 `raw` to give the same results.

proc periph_of(address: uint32): Periph =
  case (address shr 14) shl 2
  of 0x18000: PE_SSI
  of 0x40000: PE_SYSINFO
  of 0x40004: PE_SYSCFG
  of 0x40008: PE_CLOCKS
  of 0x4000c: PE_RESETS
  of 0x40010: PE_PSM
  of 0x40014: PE_IO
  of 0x40018: PE_IO_QSPI
  of 0x4001c: PE_PADS0
  of 0x40020: PE_PADS_QSPI
  of 0x40024: PE_XOSC
  of 0x40028: PE_PLL_SYS
  of 0x4002c: PE_PLL_USB
  of 0x40030: PE_BUSCTRL
  of 0x40034: PE_UART0
  of 0x40038: PE_UART1
  of 0x4003c: PE_SPI0
  of 0x40040: PE_SPI1
  of 0x40044: PE_I2C0
  of 0x40048: PE_I2C1
  of 0x4004c: PE_ADC
  of 0x40050: PE_PWM
  of 0x40054: PE_TIMER
  of 0x40058: PE_WATCHDOG
  of 0x4005c: PE_RTC
  of 0x40060: PE_ROSC
  of 0x40064: PE_VREG
  of 0x4006c: PE_TBMAN
  of 0x50000: PE_DMA
  of 0x50110: PE_USB
  of 0x50200: PE_PIO0
  of 0x50300: PE_PIO1
  else: PE_NONE

proc ld32(p: ptr UncheckedArray[uint8], off: uint32): uint32 {.inline.} =
  copy_mem(addr result, addr p[off], 4)
proc ld16(p: ptr UncheckedArray[uint8], off: uint32): uint32 {.inline.} =
  var h: uint16
  copy_mem(addr h, addr p[off], 2)
  uint32(h)
proc st32(p: ptr UncheckedArray[uint8], off: uint32, v: uint32) {.inline.} =
  var x = v
  copy_mem(addr p[off], addr x, 4)
proc st16(p: ptr UncheckedArray[uint8], off: uint32, v: uint32) {.inline.} =
  var x = uint16(v and 0xffff)
  copy_mem(addr p[off], addr x, 2)

proc periph_read(e: var Emu, p: Periph, offset: uint32): uint32
proc periph_write(e: var Emu, p: Periph, offset: uint32, value: uint32)
proc periph_write_atomic(e: var Emu, p: Periph, offset: uint32, value: uint32, atomic_type: uint32)

# rp2040.readUint32 (address already wrapped to 32 bits)
proc bus_read32*(e: var Emu, address: uint32): uint32 =
  let a = uint64(address)
  if address < BOOTROM_WORDS * 4:
    # an unaligned index reads `undefined`, which every caller turns into 0
    return if (address and 3) == 0: e.bootrom[address shr 2] else: 0
  elif address >= FLASH_START and address < FLASH_END:
    let offset = address and 0x00ffffff'u32
    if offset + 3 < FLASH_SIZE:
      return ld32(e.flash, offset)
  elif address >= RAM_START and a + 3 < uint64(RAM_START) + SRAM_SIZE:
    return ld32(e.sram, address - RAM_START)
  elif address >= DPRAM_START and a + 3 < uint64(DPRAM_START) + DPRAM_SIZE:
    return ld32(cast[ptr UncheckedArray[uint8]](addr e.dpram[0]), address - DPRAM_START)
  elif (address shr 12) == 0xe000e:
    return e.ppb_read(address and 0xfff)
  elif address >= SIO_START and a < uint64(SIO_START) + 0x10000000'u64:
    return e.sio_read(address - SIO_START)
  let p = periph_of(address)
  if p != PE_NONE:
    return e.periph_read(p, address and 0x3fff)
  0xffffffff'u32

# rp2040.readUint16 (address possibly unwrapped)
proc bus_read16(e: var Emu, raw: uint64): uint32 =
  if raw >= FLASH_START and raw + 1 < uint64(FLASH_START) + FLASH_SIZE:
    return ld16(e.flash, uint32(raw - FLASH_START))
  elif raw >= RAM_START and raw + 1 < uint64(RAM_START) + SRAM_SIZE:
    return ld16(e.sram, uint32(raw - RAM_START))
  let value = e.bus_read32(uint32(raw and 0xfffffffc'u64))
  if (raw and 2) != 0: value shr 16 else: value and 0xffff

# rp2040.readUint8
proc bus_read8(e: var Emu, raw: uint64): uint32 =
  if raw >= FLASH_START and raw < uint64(FLASH_START) + FLASH_SIZE:
    return e.flash[raw - FLASH_START]
  elif raw >= RAM_START and raw < uint64(RAM_START) + SRAM_SIZE:
    return e.sram[raw - RAM_START]
  let value = e.bus_read16(uint64(uint32(raw) and 0xfffffffe'u32))
  if (raw and 1) != 0: (value and 0xff00) shr 8 else: value and 0xff

# rp2040.writeUint32
proc bus_write32*(e: var Emu, address: uint32, value: uint32) =
  let a = uint64(address)
  let p = periph_of(address)
  if p != PE_NONE:
    e.periph_write_atomic(p, address and 0xfff, value, (address and 0x3000) shr 12)
  elif address < BOOTROM_WORDS * 4:
    if (address and 3) == 0: e.bootrom[address shr 2] = value
    e.code_written(address)
    e.code_written(address + 3)
  elif address >= FLASH_START and a + 3 < uint64(FLASH_START) + FLASH_SIZE:
    st32(e.flash, address - FLASH_START, value)
    e.code_written(address)
    e.code_written(address + 3)
  elif address >= RAM_START and a + 3 < uint64(RAM_START) + SRAM_SIZE:
    st32(e.sram, address - RAM_START, value)
    e.code_written(address)
    e.code_written(address + 3)
  elif address >= DPRAM_START and a + 3 < uint64(DPRAM_START) + DPRAM_SIZE:
    st32(cast[ptr UncheckedArray[uint8]](addr e.dpram[0]), address - DPRAM_START, value)
    e.usb_dpram_updated(address - DPRAM_START, value)
  elif address >= SIO_START and a < uint64(SIO_START) + 0x10000000'u64:
    e.sio_write(address - SIO_START, value)
  elif (address shr 12) == 0xe000e:
    e.ppb_write(address and 0xfff, value)

proc bus_write8(e: var Emu, raw: uint64, value: uint32) =
  if raw >= RAM_START and raw < uint64(RAM_START) + SRAM_SIZE:
    e.sram[raw - RAM_START] = uint8(value and 0xff)
    e.code_written(uint32(raw))
    return
  let aligned = uint32(raw) and 0xfffffffc'u32
  let offset = uint32(raw and 3)
  let p = periph_of(uint32(raw))
  if p != PE_NONE:
    let b = value and 0xff
    e.periph_write_atomic(p, aligned and 0xfff, b or (b shl 8) or (b shl 16) or (b shl 24),
                          (aligned and 0x3000) shr 12)
    return
  let original = e.bus_read32(aligned)
  let shift = offset * 8
  let nv = (original and not (0xff'u32 shl shift)) or ((value and 0xff) shl shift)
  e.bus_write32(aligned, nv)

proc bus_write16(e: var Emu, raw: uint64, value: uint32) =
  if raw >= RAM_START and raw + 1 < uint64(RAM_START) + SRAM_SIZE:
    st16(e.sram, uint32(raw - RAM_START), value)
    e.code_written(uint32(raw))
    e.code_written(uint32(raw) + 1)
    return
  let aligned = uint32(raw) and 0xfffffffc'u32
  let offset = uint32(raw and 3)
  let p = periph_of(uint32(raw))
  if p != PE_NONE:
    let h = value and 0xffff
    e.periph_write_atomic(p, aligned and 0xfff, h or (h shl 16), (aligned and 0x3000) shr 12)
    return
  if offset == 3:
    e.bus_write8(raw, value and 0xff)
    e.bus_write8(raw + 1, (value shr 8) and 0xff)
    return
  let original = e.bus_read32(aligned)
  let shift = offset * 8
  let nv = (original and not (0xffff'u32 shl shift)) or ((value and 0xffff) shl shift)
  e.bus_write32(aligned, nv)

# ---- the core's accessors: SRAM and flash straight from the arrays ----

template sram_written(e: var Emu, a: uint32) =
  let p = SRAM_PAGE0 + int((a - RAM_START) shr PAGE_SHIFT)
  if e.code_flag[p] != 0: e.code_page_written(p)

proc read32*(e: var Emu, raw: uint64): uint32 {.inline.} =
  let a = uint32(raw)
  if (a and 3) == 0:
    if in_sram(a): return e.sram32[(a - RAM_START) shr 2]
    if a - FLASH_START < FLASH_END - FLASH_START: return e.flash32[(a and 0x00ffffff'u32) shr 2]
  e.bus_read32(a)

proc read16*(e: var Emu, raw: uint64): uint32 {.inline.} =
  let a = uint32(raw)
  if (a and 1) == 0:
    if in_sram(a): return e.sram16[(a - RAM_START) shr 1]
    if in_flash(a): return e.flash16[(a - FLASH_START) shr 1]
  e.bus_read16(raw)

proc read8*(e: var Emu, raw: uint64): uint32 {.inline.} =
  let a = uint32(raw)
  if in_sram(a): return e.sram[a - RAM_START]
  if in_flash(a): return e.flash[a - FLASH_START]
  e.bus_read8(raw)

proc write32*(e: var Emu, raw: uint64, value: uint32) {.inline.} =
  let a = uint32(raw)
  if (a and 3) == 0 and in_sram(a):
    e.sram32[(a - RAM_START) shr 2] = value
    e.sram_written(a)
    return
  e.bus_write32(a, value)

proc write16*(e: var Emu, raw: uint64, value: uint32) {.inline.} =
  let a = uint32(raw)
  if (a and 1) == 0 and in_sram(a):
    e.sram16[(a - RAM_START) shr 1] = uint16(value and 0xffff)
    e.sram_written(a)
    return
  e.bus_write16(raw, value)

proc write8*(e: var Emu, raw: uint64, value: uint32) {.inline.} =
  let a = uint32(raw)
  if in_sram(a):
    e.sram[a - RAM_START] = uint8(value and 0xff)
    e.sram_written(a)
    return
  e.bus_write8(raw, value)

# Instruction fetch (fetchUint16): `a` is even.
proc fetch16*(e: var Emu, raw: uint64): uint32 {.inline.} =
  let a = uint32(raw)
  if in_flash(a): return e.flash16[(a - FLASH_START) shr 1]
  if in_sram(a): return e.sram16[(a - RAM_START) shr 1]
  e.bus_read16(raw)

# ---- peripherals: the BasePeripheral defaults and the dispatch ----

proc atomic_update(current: uint32, atomic_type: uint32, value: uint32): uint32 =
  case atomic_type
  of 1: current xor value
  of 2: current or value
  of 3: current and not value
  else: value

proc periph_read(e: var Emu, p: Periph, offset: uint32): uint32 =
  e.exit_block = true
  case p
  of PE_TIMER: e.timer_read(offset)
  of PE_SSI: e.ssi_read(offset)
  of PE_SYSCFG: (if offset == 0: e.nmi_mask else: 0xffffffff'u32)
  of PE_CLOCKS: e.clocks_read(offset)
  of PE_RESETS: e.resets_read(offset)
  of PE_PSM: e.psm_read(offset)
  of PE_IO: e.io_read(offset)
  of PE_PADS0: e.pads_read(0, offset)
  of PE_PADS_QSPI: e.pads_read(1, offset)
  of PE_XOSC: e.xosc_read(offset)
  of PE_PLL_SYS: e.pll_read(0, offset)
  of PE_PLL_USB: e.pll_read(1, offset)
  of PE_BUSCTRL: e.busctrl_read(offset)
  of PE_UART0: e.uart_read(0, offset)
  of PE_UART1: e.uart_read(1, offset)
  of PE_SPI0: e.spi_read(0, offset)
  of PE_SPI1: e.spi_read(1, offset)
  of PE_I2C0: e.i2c_read(0, offset)
  of PE_I2C1: e.i2c_read(1, offset)
  of PE_ADC: e.adc_read(offset)
  of PE_PWM: e.pwm_read(offset)
  of PE_WATCHDOG: e.watchdog_read(offset)
  of PE_DMA: e.dma_read(offset)
  of PE_USB: e.usb_read(offset)
  of PE_PIO0: e.pio_read(0, offset)
  of PE_PIO1: e.pio_read(1, offset)
  of PE_SYSINFO:
    case offset
    of 0: 0x10002927'u32
    of 4: 2'u32
    of 0x40: 0xe0c912e8'u32
    else: 0xffffffff'u32
  of PE_TBMAN:
    if offset == 0: 1'u32 else: 0xffffffff'u32
  else: 0xffffffff'u32

proc periph_write(e: var Emu, p: Periph, offset: uint32, value: uint32) =
  case p
  of PE_TIMER: e.timer_write(offset, value)
  of PE_SSI: e.ssi_write(offset, value)
  of PE_SYSCFG:
    if offset == 0: e.nmi_mask = value
  of PE_CLOCKS: e.clocks_write(offset, value)
  of PE_RESETS: e.resets_write(offset, value)
  of PE_PSM: e.psm_write(offset, value)
  of PE_IO: e.io_write(offset, value)
  of PE_PADS0: e.pads_write(0, offset, value)
  of PE_PADS_QSPI: e.pads_write(1, offset, value)
  of PE_XOSC: e.xosc_write(offset, value)
  of PE_PLL_SYS: e.pll_write(0, offset, value)
  of PE_PLL_USB: e.pll_write(1, offset, value)
  of PE_BUSCTRL: e.busctrl_write(offset, value)
  of PE_UART0: e.uart_write(0, offset, value)
  of PE_UART1: e.uart_write(1, offset, value)
  of PE_SPI0: e.spi_write(0, offset, value)
  of PE_SPI1: e.spi_write(1, offset, value)
  of PE_I2C0: e.i2c_write(0, offset, value)
  of PE_I2C1: e.i2c_write(1, offset, value)
  of PE_ADC: e.adc_write(offset, value)
  of PE_PWM: e.pwm_write(offset, value)
  of PE_WATCHDOG: e.watchdog_write(offset, value)
  of PE_DMA: e.dma_write(offset, value)
  of PE_USB: e.usb_write(offset, value)
  of PE_PIO0: e.pio_write(0, offset, value)
  of PE_PIO1: e.pio_write(1, offset, value)
  else: discard

proc periph_write_atomic(e: var Emu, p: Periph, offset: uint32, value: uint32, atomic_type: uint32) =
  e.exit_block = true
  e.raw_write[p] = value
  let nv = if atomic_type != 0: atomic_update(e.periph_read(p, offset), atomic_type, value) else: value
  e.periph_write(p, offset, nv)
