# The RP2040's address decoding (rp2040.ts readUint32 & co.) and the core's
# fast paths in front of it (cortex-m0-core.ts readUint32 & co.).
#
# Upstream computes some addresses as unwrapped JavaScript sums (a register plus
# a register can exceed 2^32), and its 16- and 8-bit slow paths compare the
# unwrapped value against the SRAM and flash ranges; so those take the address
# as a uint64 `raw` to give the same results.

proc periph_of(address: uint32): Periph =
  case (address shr 14) shl 2
  of 0x18000: pe_ssi
  of 0x40000: pe_sysinfo
  of 0x40004: pe_syscfg
  of 0x40008: pe_clocks
  of 0x4000c: pe_resets
  of 0x40010: pe_psm
  of 0x40014: pe_io
  of 0x40018: pe_io_qspi
  of 0x4001c: pe_pads0
  of 0x40020: pe_pads_qspi
  of 0x40024: pe_xosc
  of 0x40028: pe_pll_sys
  of 0x4002c: pe_pll_usb
  of 0x40030: pe_busctrl
  of 0x40034: pe_uart0
  of 0x40038: pe_uart1
  of 0x4003c: pe_spi0
  of 0x40040: pe_spi1
  of 0x40044: pe_i2c0
  of 0x40048: pe_i2c1
  of 0x4004c: pe_adc
  of 0x40050: pe_pwm
  of 0x40054: pe_timer
  of 0x40058: pe_watchdog
  of 0x4005c: pe_rtc
  of 0x40060: pe_rosc
  of 0x40064: pe_vreg
  of 0x4006c: pe_tbman
  of 0x50000: pe_dma
  of 0x50110: pe_usb
  of 0x50200: pe_pio0
  of 0x50300: pe_pio1
  else: pe_none

proc ld32(p: ptr UncheckedArray[uint8], off: uint32): uint32 {.inline.} =
  copyMem(addr result, addr p[off], 4)
proc ld16(p: ptr UncheckedArray[uint8], off: uint32): uint32 {.inline.} =
  var h: uint16
  copyMem(addr h, addr p[off], 2)
  uint32(h)
proc st32(p: ptr UncheckedArray[uint8], off: uint32, v: uint32) {.inline.} =
  var x = v
  copyMem(addr p[off], addr x, 4)
proc st16(p: ptr UncheckedArray[uint8], off: uint32, v: uint32) {.inline.} =
  var x = uint16(v and 0xffff)
  copyMem(addr p[off], addr x, 2)

proc periph_read(e: var Emu, p: Periph, offset: uint32): uint32
proc periph_write(e: var Emu, p: Periph, offset: uint32, value: uint32)
proc periph_write_atomic(e: var Emu, p: Periph, offset: uint32, value: uint32, atomic_type: uint32)

# rp2040.readUint32 (address already wrapped to 32 bits)
proc bus_read32*(e: var Emu, address: uint32): uint32 =
  let a = uint64(address)
  if address < BootromWords * 4:
    # an unaligned index reads `undefined`, which every caller turns into 0
    return if (address and 3) == 0: e.bootrom[address shr 2] else: 0
  elif address >= FlashStart and address < FlashEnd:
    let offset = address and 0x00ffffff'u32
    if offset + 3 < FlashSize:
      return ld32(e.flash, offset)
  elif address >= RamStart and a + 3 < uint64(RamStart) + SramSize:
    return ld32(e.sram, address - RamStart)
  elif address >= DpramStart and a + 3 < uint64(DpramStart) + DpramSize:
    return ld32(cast[ptr UncheckedArray[uint8]](addr e.dpram[0]), address - DpramStart)
  elif (address shr 12) == 0xe000e:
    return e.ppb_read(address and 0xfff)
  elif address >= SioStart and a < uint64(SioStart) + 0x10000000'u64:
    return e.sio_read(address - SioStart)
  let p = periph_of(address)
  if p != pe_none:
    return e.periph_read(p, address and 0x3fff)
  0xffffffff'u32

# rp2040.readUint16 (address possibly unwrapped)
proc bus_read16(e: var Emu, raw: uint64): uint32 =
  if raw >= FlashStart and raw + 1 < uint64(FlashStart) + FlashSize:
    return ld16(e.flash, uint32(raw - FlashStart))
  elif raw >= RamStart and raw + 1 < uint64(RamStart) + SramSize:
    return ld16(e.sram, uint32(raw - RamStart))
  let value = e.bus_read32(uint32(raw and 0xfffffffc'u64))
  if (raw and 2) != 0: value shr 16 else: value and 0xffff

# rp2040.readUint8
proc bus_read8(e: var Emu, raw: uint64): uint32 =
  if raw >= FlashStart and raw < uint64(FlashStart) + FlashSize:
    return e.flash[raw - FlashStart]
  elif raw >= RamStart and raw < uint64(RamStart) + SramSize:
    return e.sram[raw - RamStart]
  let value = e.bus_read16(uint64(uint32(raw) and 0xfffffffe'u32))
  if (raw and 1) != 0: (value and 0xff00) shr 8 else: value and 0xff

# rp2040.writeUint32
proc bus_write32*(e: var Emu, address: uint32, value: uint32) =
  let a = uint64(address)
  let p = periph_of(address)
  if p != pe_none:
    e.periph_write_atomic(p, address and 0xfff, value, (address and 0x3000) shr 12)
  elif address < BootromWords * 4:
    if (address and 3) == 0: e.bootrom[address shr 2] = value
    e.code_written(address)
    e.code_written(address + 3)
  elif address >= FlashStart and a + 3 < uint64(FlashStart) + FlashSize:
    st32(e.flash, address - FlashStart, value)
    e.code_written(address)
    e.code_written(address + 3)
  elif address >= RamStart and a + 3 < uint64(RamStart) + SramSize:
    st32(e.sram, address - RamStart, value)
    e.code_written(address)
    e.code_written(address + 3)
  elif address >= DpramStart and a + 3 < uint64(DpramStart) + DpramSize:
    st32(cast[ptr UncheckedArray[uint8]](addr e.dpram[0]), address - DpramStart, value)
    e.usb_dpram_updated(address - DpramStart, value)
  elif address >= SioStart and a < uint64(SioStart) + 0x10000000'u64:
    e.sio_write(address - SioStart, value)
  elif (address shr 12) == 0xe000e:
    e.ppb_write(address and 0xfff, value)

proc bus_write8(e: var Emu, raw: uint64, value: uint32) =
  if raw >= RamStart and raw < uint64(RamStart) + SramSize:
    e.sram[raw - RamStart] = uint8(value and 0xff)
    e.code_written(uint32(raw))
    return
  let aligned = uint32(raw) and 0xfffffffc'u32
  let offset = uint32(raw and 3)
  let p = periph_of(uint32(raw))
  if p != pe_none:
    let b = value and 0xff
    e.periph_write_atomic(p, aligned and 0xfff, b or (b shl 8) or (b shl 16) or (b shl 24),
                          (aligned and 0x3000) shr 12)
    return
  let original = e.bus_read32(aligned)
  let shift = offset * 8
  let nv = (original and not (0xff'u32 shl shift)) or ((value and 0xff) shl shift)
  e.bus_write32(aligned, nv)

proc bus_write16(e: var Emu, raw: uint64, value: uint32) =
  if raw >= RamStart and raw + 1 < uint64(RamStart) + SramSize:
    st16(e.sram, uint32(raw - RamStart), value)
    e.code_written(uint32(raw))
    e.code_written(uint32(raw) + 1)
    return
  let aligned = uint32(raw) and 0xfffffffc'u32
  let offset = uint32(raw and 3)
  let p = periph_of(uint32(raw))
  if p != pe_none:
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
  let p = SramPage0 + int((a - RamStart) shr PageShift)
  if e.code_flag[p] != 0: e.code_page_written(p)

proc read32*(e: var Emu, raw: uint64): uint32 {.inline.} =
  let a = uint32(raw)
  if (a and 3) == 0:
    if in_sram(a): return e.sram32[(a - RamStart) shr 2]
    if a - FlashStart < FlashEnd - FlashStart: return e.flash32[(a and 0x00ffffff'u32) shr 2]
  e.bus_read32(a)

proc read16*(e: var Emu, raw: uint64): uint32 {.inline.} =
  let a = uint32(raw)
  if (a and 1) == 0:
    if in_sram(a): return e.sram16[(a - RamStart) shr 1]
    if in_flash(a): return e.flash16[(a - FlashStart) shr 1]
  e.bus_read16(raw)

proc read8*(e: var Emu, raw: uint64): uint32 {.inline.} =
  let a = uint32(raw)
  if in_sram(a): return e.sram[a - RamStart]
  if in_flash(a): return e.flash[a - FlashStart]
  e.bus_read8(raw)

proc write32*(e: var Emu, raw: uint64, value: uint32) {.inline.} =
  let a = uint32(raw)
  if (a and 3) == 0 and in_sram(a):
    e.sram32[(a - RamStart) shr 2] = value
    e.sram_written(a)
    return
  e.bus_write32(a, value)

proc write16*(e: var Emu, raw: uint64, value: uint32) {.inline.} =
  let a = uint32(raw)
  if (a and 1) == 0 and in_sram(a):
    e.sram16[(a - RamStart) shr 1] = uint16(value and 0xffff)
    e.sram_written(a)
    return
  e.bus_write16(raw, value)

proc write8*(e: var Emu, raw: uint64, value: uint32) {.inline.} =
  let a = uint32(raw)
  if in_sram(a):
    e.sram[a - RamStart] = uint8(value and 0xff)
    e.sram_written(a)
    return
  e.bus_write8(raw, value)

# Instruction fetch (fetchUint16): `a` is even.
proc fetch16*(e: var Emu, raw: uint64): uint32 {.inline.} =
  let a = uint32(raw)
  if in_flash(a): return e.flash16[(a - FlashStart) shr 1]
  if in_sram(a): return e.sram16[(a - RamStart) shr 1]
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
  of pe_timer: e.timer_read(offset)
  of pe_ssi: e.ssi_read(offset)
  of pe_syscfg: (if offset == 0: e.nmi_mask else: 0xffffffff'u32)
  of pe_clocks: e.clocks_read(offset)
  of pe_resets: e.resets_read(offset)
  of pe_psm: e.psm_read(offset)
  of pe_io: e.io_read(offset)
  of pe_pads0: e.pads_read(0, offset)
  of pe_pads_qspi: e.pads_read(1, offset)
  of pe_xosc: e.xosc_read(offset)
  of pe_pll_sys: e.pll_read(0, offset)
  of pe_pll_usb: e.pll_read(1, offset)
  of pe_busctrl: e.busctrl_read(offset)
  of pe_uart0: e.uart_read(0, offset)
  of pe_uart1: e.uart_read(1, offset)
  of pe_spi0: e.spi_read(0, offset)
  of pe_spi1: e.spi_read(1, offset)
  of pe_i2c0: e.i2c_read(0, offset)
  of pe_i2c1: e.i2c_read(1, offset)
  of pe_adc: e.adc_read(offset)
  of pe_pwm: e.pwm_read(offset)
  of pe_watchdog: e.watchdog_read(offset)
  of pe_dma: e.dma_read(offset)
  of pe_usb: e.usb_read(offset)
  of pe_pio0: e.pio_read(0, offset)
  of pe_pio1: e.pio_read(1, offset)
  of pe_sysinfo:
    case offset
    of 0: 0x10002927'u32
    of 4: 2'u32
    of 0x40: 0xe0c912e8'u32
    else: 0xffffffff'u32
  of pe_tbman:
    if offset == 0: 1'u32 else: 0xffffffff'u32
  else: 0xffffffff'u32

proc periph_write(e: var Emu, p: Periph, offset: uint32, value: uint32) =
  case p
  of pe_timer: e.timer_write(offset, value)
  of pe_ssi: e.ssi_write(offset, value)
  of pe_syscfg:
    if offset == 0: e.nmi_mask = value
  of pe_clocks: e.clocks_write(offset, value)
  of pe_resets: e.resets_write(offset, value)
  of pe_psm: e.psm_write(offset, value)
  of pe_io: e.io_write(offset, value)
  of pe_pads0: e.pads_write(0, offset, value)
  of pe_pads_qspi: e.pads_write(1, offset, value)
  of pe_xosc: e.xosc_write(offset, value)
  of pe_pll_sys: e.pll_write(0, offset, value)
  of pe_pll_usb: e.pll_write(1, offset, value)
  of pe_busctrl: e.busctrl_write(offset, value)
  of pe_uart0: e.uart_write(0, offset, value)
  of pe_uart1: e.uart_write(1, offset, value)
  of pe_spi0: e.spi_write(0, offset, value)
  of pe_spi1: e.spi_write(1, offset, value)
  of pe_i2c0: e.i2c_write(0, offset, value)
  of pe_i2c1: e.i2c_write(1, offset, value)
  of pe_adc: e.adc_write(offset, value)
  of pe_pwm: e.pwm_write(offset, value)
  of pe_watchdog: e.watchdog_write(offset, value)
  of pe_dma: e.dma_write(offset, value)
  of pe_usb: e.usb_write(offset, value)
  of pe_pio0: e.pio_write(0, offset, value)
  of pe_pio1: e.pio_write(1, offset, value)
  else: discard

proc periph_write_atomic(e: var Emu, p: Periph, offset: uint32, value: uint32, atomic_type: uint32) =
  e.exit_block = true
  e.raw_write[p] = value
  let nv = if atomic_type != 0: atomic_update(e.periph_read(p, offset), atomic_type, value) else: value
  e.periph_write(p, offset, nv)
