# DMA (dma.ts), register level: the firmware uses no DMA. The channels'
# registers and the interrupt bits are ported; starting a transfer (a trigger
# on an enabled, idle channel) is not, and sets `e.unsupported`.

const
  IRQ_DMA0 = 11
  UNSUP_DMA* = 8'u32
  DMA_BUSY = 1'u32 shl 24
  DMA_EN = 1'u32

proc dma_check_interrupts(e: var Emu) =
  e.set_interrupt(IRQ_DMA0, ((e.dma_int_raw and e.dma_inte0) or e.dma_intf0) != 0)
  e.set_interrupt(IRQ_DMA0 + 1, ((e.dma_int_raw and e.dma_inte1) or e.dma_intf1) != 0)

proc dma_start(e: var Emu, i: int) =
  let c = addr e.dma[i]
  if (c.ctrl and DMA_EN) == 0 or (c.ctrl and DMA_BUSY) != 0: return
  e.unsupported = e.unsupported or UNSUP_DMA

proc dma_ch_read(e: Emu, i: int, reg: uint32): uint32 =
  let c = e.dma[i]
  case reg
  of 0x000, 0x014, 0x028, 0x03c: c.read_addr
  of 0x004, 0x018, 0x02c, 0x034: c.write_addr
  of 0x008, 0x01c, 0x024, 0x038: c.trans_count
  of 0x00c, 0x010, 0x020, 0x030: c.ctrl
  of 0x800: c.dreq_counter
  of 0x804: c.trans_count_reload
  else: 0

proc dma_ch_write(e: var Emu, i: int, reg: uint32, value: uint32) =
  let c = addr e.dma[i]
  case reg
  of 0x000, 0x014, 0x028, 0x03c: c.read_addr = value
  of 0x004, 0x018, 0x02c, 0x034: c.write_addr = value
  of 0x008, 0x01c, 0x024, 0x038: c.trans_count_reload = value
  of 0x00c, 0x010, 0x020, 0x030:
    c.ctrl = (c.ctrl and not 0xffffff'u32) or (value and 0xffffff'u32)
    c.ctrl = c.ctrl and not (value and ((1'u32 shl 30) or (1'u32 shl 29)))
    if (c.ctrl and DMA_EN) != 0 and (c.ctrl and DMA_BUSY) != 0:
      e.unsupported = e.unsupported or UNSUP_DMA
  of 0x800: c.dreq_counter = 0
  else: discard
  if reg == 0x03c or reg == 0x02c or reg == 0x01c or reg == 0x00c:
    if value != 0:
      e.dma_start(i)
    elif (c.ctrl and (1'u32 shl 21)) != 0:     # IRQ_QUIET: a null trigger interrupts
      e.dma_int_raw = e.dma_int_raw or (1'u32 shl i)
      e.dma_check_interrupts()

proc dma_read(e: var Emu, offset: uint32): uint32 =
  if (offset and 0x7ff) < 12 * 0x40:
    return e.dma_ch_read(int((offset and 0x7ff) shr 6), offset and 0x83f)
  case offset
  of 0x420, 0x424, 0x428, 0x42c: e.dma_timer[(offset - 0x420) shr 2]
  of 0x400: e.dma_int_raw
  of 0x404: e.dma_inte0
  of 0x408: e.dma_intf0
  of 0x40c: (e.dma_int_raw and e.dma_inte0) or e.dma_intf0
  of 0x414: e.dma_inte1
  of 0x418: e.dma_intf1
  of 0x41c: (e.dma_int_raw and e.dma_inte1) or e.dma_intf1
  of 0x448: 12
  else: 0xffffffff'u32

proc dma_write(e: var Emu, offset: uint32, value: uint32) =
  if (offset and 0x7ff) < 12 * 0x40:
    e.dma_ch_write(int((offset and 0x7ff) shr 6), offset and 0x83f, value)
    return
  case offset
  of 0x420, 0x424, 0x428, 0x42c: e.dma_timer[(offset - 0x420) shr 2] = value
  of 0x400, 0x40c, 0x41c:
    e.dma_int_raw = e.dma_int_raw and not e.raw_write[PE_DMA]
    e.dma_check_interrupts()
  of 0x404:
    e.dma_inte0 = value and 0xffff
    e.dma_check_interrupts()
  of 0x408:
    e.dma_intf0 = value and 0xffff
    e.dma_check_interrupts()
  of 0x414:
    e.dma_inte1 = value and 0xffff
    e.dma_check_interrupts()
  of 0x418:
    e.dma_intf1 = value and 0xffff
    e.dma_check_interrupts()
  of 0x430:
    for i in 0 ..< 12:
      if (value and (1'u32 shl i)) != 0: e.dma_start(i)
  of 0x444:
    for i in 0 ..< 12:
      if (value and (1'u32 shl i)) != 0:
        e.dma[i].ctrl = e.dma[i].ctrl and not DMA_BUSY
  else: discard

proc init_dma(e: var Emu) =
  for i in 0 ..< 12:
    e.dma_ch_write(i, 0x00c, uint32(i) shl 11)    # RPDMAChannel.reset()
