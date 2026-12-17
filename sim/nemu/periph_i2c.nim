# I2C (i2c.ts), register level: the firmware has no I2C. Its registers,
# FIFOs and interrupt bits are ported; a transfer (a command in the TX FIFO of
# an enabled controller) is not, and sets `e.unsupported`.

const
  IRQ_I2C0 = 23
  UNSUP_I2C* = 4'u32

proc i2c_check_interrupts(e: var Emu, k: int) =
  e.set_interrupt(IRQ_I2C0 + k, (e.i2c[k].int_raw and e.i2c[k].int_enable) != 0)

proc i2c_clear(e: var Emu, k: int, mask: uint32): uint32 =
  if (e.i2c[k].int_raw and mask) != 0:
    e.i2c[k].int_raw = e.i2c[k].int_raw and not mask
    e.i2c_check_interrupts(k)
    1
  else: 0

proc i2c_set(e: var Emu, k: int, mask: uint32) =
  if (e.i2c[k].int_raw and mask) == 0:
    e.i2c[k].int_raw = e.i2c[k].int_raw or mask
    e.i2c_check_interrupts(k)

proc i2c_next_command(e: var Emu, k: int) =
  let c = addr e.i2c[k]
  if c.tx.f_empty or (c.enable and 4) != 0 or (c.enable and 1) == 0: return
  e.unsupported = e.unsupported or UNSUP_I2C

proc i2c_read(e: var Emu, k: int, offset: uint32): uint32 =
  let c = addr e.i2c[k]
  const SBYTE = 1'u32 shl 9
  case offset
  of 0x00: c.control
  of 0x04: c.target
  of 0x08: c.slave
  of 0x10:
    if c.rx.f_empty:
      e.i2c_set(k, 1)
      0
    else:
      discard e.i2c_clear(k, 4)
      c.rx.f_pull()
  of 0x14: c.ss_hcnt
  of 0x18: c.ss_lcnt
  of 0x1c: c.fs_hcnt
  of 0x20: c.fs_lcnt
  of 0x2c: c.int_raw and c.int_enable
  of 0x30: c.int_enable
  of 0x34: c.int_raw
  of 0x38: c.rx_tl
  of 0x3c: c.tx_tl
  of 0x40:
    c.abort_source = c.abort_source and SBYTE
    e.i2c_clear(k, 1 or 2 or 8 or 0x20 or 0x40 or 0x80 or 0x100 or 0x200 or 0x400 or 0x800)
  of 0x44: e.i2c_clear(k, 1)
  of 0x48: e.i2c_clear(k, 2)
  of 0x4c: e.i2c_clear(k, 8)
  of 0x50: e.i2c_clear(k, 0x20)
  of 0x54:
    c.abort_source = c.abort_source and SBYTE
    e.i2c_clear(k, 0x40)
  of 0x58: e.i2c_clear(k, 0x80)
  of 0x5c: e.i2c_clear(k, 0x100)
  of 0x60: e.i2c_clear(k, 0x200)
  of 0x64: e.i2c_clear(k, 0x400)
  of 0x68: e.i2c_clear(k, 0x800)
  of 0x6c: c.enable
  of 0x70:
    # the state machine never leaves Idle here
    (if c.rx.f_full: 0x10'u32 else: 0) or (if not c.rx.f_empty: 8'u32 else: 0) or
      (if c.tx.f_empty: 4'u32 else: 0) or (if not c.tx.f_full: 2'u32 else: 0)
  of 0x74: uint32(c.tx.used)
  of 0x78: uint32(c.rx.used)
  of 0x7c: 1
  of 0x80:
    let v = c.abort_source
    c.abort_source = c.abort_source and SBYTE
    v
  of 0x9c: c.enable and 1
  of 0xa0: c.spikelen and 0xff
  of 0xf4: 0
  of 0xf8: 0x3230312a'u32
  of 0xfc: 0x44570140'u32
  else: 0xffffffff'u32

proc i2c_write(e: var Emu, k: int, offset: uint32, value0: uint32) =
  let c = addr e.i2c[k]
  var value = value0
  case offset
  of 0x00:
    if ((value shr 1) and 3) == 0:      # an invalid speed reads as high speed
      value = (value and not (3'u32 shl 1)) or (3'u32 shl 1)
    c.control = value
  of 0x04: c.target = value and 0x3ff
  of 0x08: c.slave = value and 0x3ff
  of 0x10:
    if c.tx.f_full:
      e.i2c_set(k, 8)
    else:
      c.tx.f_push(value)
      discard e.i2c_clear(k, 0x10)
      e.i2c_next_command(k)
  of 0x14: c.ss_hcnt = value and 0xffff
  of 0x18: c.ss_lcnt = value and 0xffff
  of 0x1c: c.fs_hcnt = value and 0xffff
  of 0x20: c.fs_lcnt = value and 0xffff
  of 0x30:
    c.int_enable = value and 0x1fff
    e.i2c_check_interrupts(k)
  of 0x38: c.rx_tl = min(value and 0xff, 16)
  of 0x3c: c.tx_tl = min(value and 0xff, 16)
  of 0x6c:
    value = value or (c.enable and 2)
    if (value and 2) != 0: value = value and not 2'u32   # idle: nothing to abort
    if (value and 1) == 0:
      c.tx.used = 0
      c.rx.used = 0
    c.enable = value
    e.i2c_next_command(k)
  of 0xa0:
    if (value and 1) == 0 and value > 0: c.spikelen = value
  else: discard

proc init_i2c(e: var Emu) =
  for k in 0 ..< 2:
    let c = addr e.i2c[k]
    c.control = (1'u32 shl 6) or (1'u32 shl 5) or (2'u32 shl 1) or 1
    c.ss_hcnt = 0x28
    c.ss_lcnt = 0x2f
    c.fs_hcnt = 0x06
    c.fs_lcnt = 0x0d
    c.target = 0x55
    c.slave = 0x55
    c.spikelen = 0x07
    c.rx.f_init(16)
    c.tx.f_init(16)
