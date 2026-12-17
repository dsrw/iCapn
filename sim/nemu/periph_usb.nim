# The USB controller (usb.ts), device side, as far as firmware with no host
# attached exercises it: its registers and their interrupt mapping. Transfers
# (a buffer handed to the controller in DPRAM), host mode and SOF generation
# need a host and are not ported: they set `e.unsupported` instead, so a run
# that reaches them is known not to match upstream.

const
  IRQ_USBCTRL = 5
  UNSUP_USB* = 1'u32
  UNSUP_PIO* = 2'u32

proc usb_int_status(e: Emu): uint32 = (e.usb_int_raw and e.usb_int_enable) or e.usb_int_force

proc usb_check_interrupts(e: var Emu) =
  e.set_interrupt(IRQ_USBCTRL, e.usb_int_status() != 0)

proc usb_sie_status_updated(e: var Emu) =
  # device mode: SIE_STATUS bit -> INTR bit
  const MAP = [(1'u32 shl 17, 1'u32 shl 16), (1'u32 shl 11, 1'u32 shl 15),
               (1'u32 shl 4, 1'u32 shl 14), (1'u32 shl 16, 1'u32 shl 13),
               (1'u32 shl 19, 1'u32 shl 12), (1'u32 shl 0, 1'u32 shl 11),
               (1'u32 shl 29, 1'u32 shl 10), (1'u32 shl 24, 1'u32 shl 9),
               (1'u32 shl 25, 1'u32 shl 8), (1'u32 shl 26, 1'u32 shl 7),
               (1'u32 shl 27, 1'u32 shl 6), (1'u32 shl 31, 1'u32 shl 5)]
  for (sie, intr) in MAP:
    if (e.usb_sie_status and sie) != 0: e.usb_int_raw = e.usb_int_raw or intr
    else: e.usb_int_raw = e.usb_int_raw and not intr
  e.usb_check_interrupts()

proc usb_read(e: var Emu, offset: uint32): uint32 =
  if offset >= 0x04 and offset <= 0x3c and (offset and 3) == 0:
    return e.usb_int_ep_addr[(offset - 4) shr 2]
  case offset
  of 0x00: e.usb_addr_endp and 0b1111000000001111111'u32
  of 0x40: e.usb_main_ctrl
  of 0x44: 0
  of 0x48: e.usb_sof_frame and 0x7ff
  of 0x4c: e.usb_sie_ctrl
  of 0x50: e.usb_sie_status
  of 0x54: e.usb_int_ep_ctrl
  of 0x58: e.usb_buff_status
  of 0x5c: 0
  of 0x60: e.usb_ep_abort
  of 0x64: e.usb_ep_abort_done
  of 0x68: e.usb_ep_stall_arm
  of 0x6c: e.usb_nak_poll
  of 0x70: e.usb_ep_status_stall_nak
  of 0x78: e.usb_pwr
  of 0x8c: e.usb_int_raw
  of 0x90: e.usb_int_enable
  of 0x94: e.usb_int_force
  of 0x98: e.usb_int_status()
  else: 0xffffffff'u32

proc usb_write(e: var Emu, offset: uint32, value: uint32) =
  if offset >= 0x04 and offset <= 0x3c and (offset and 3) == 0:
    e.usb_int_ep_addr[(offset - 4) shr 2] = value
    return
  let raw = e.raw_write[PE_USB]
  case offset
  of 0x00: e.usb_addr_endp = value
  of 0x40:
    e.usb_main_ctrl = value and (0x80000000'u32 or 1 or 2)
    if (value and 2) != 0: e.unsupported = e.unsupported or UNSUP_USB  # host mode
  of 0x44: e.usb_sof_frame = value and 0x7ff
  of 0x4c:
    e.usb_sie_ctrl = value
    if (value and ((1'u32 shl 9) or (1'u32 shl 13) or 1)) != 0:
      e.unsupported = e.unsupported or UNSUP_USB  # SOF / bus reset / transaction: host side
  of 0x54: e.usb_int_ep_ctrl = value
  of 0x58:
    e.usb_buff_status = e.usb_buff_status and not raw
    if e.usb_buff_status != 0: e.usb_int_raw = e.usb_int_raw or (1'u32 shl 4)
    else: e.usb_int_raw = e.usb_int_raw and not (1'u32 shl 4)
    e.usb_check_interrupts()
  of 0x60:
    e.usb_ep_abort = value
    e.usb_ep_abort_done = e.usb_ep_abort_done or value
  of 0x64: e.usb_ep_abort_done = e.usb_ep_abort_done and not raw
  of 0x68: e.usb_ep_stall_arm = value
  of 0x6c: e.usb_nak_poll = value
  of 0x70: e.usb_ep_status_stall_nak = e.usb_ep_status_stall_nak and not raw
  of 0x74:
    if (value and 4) != 0 and (value and 1) == 0:
      e.usb_sie_status = e.usb_sie_status or (1'u32 shl 16)
  of 0x78:
    e.usb_pwr = value
    if (value and 4) != 0:
      if (value and 8) != 0: e.usb_sie_status = e.usb_sie_status or 1
      else: e.usb_sie_status = e.usb_sie_status and not 1'u32
  of 0x50:
    const WRITE_CLEAR = (1'u32 shl 31) or (1'u32 shl 30) or (1'u32 shl 29) or (1'u32 shl 28) or
      (1'u32 shl 27) or (1'u32 shl 26) or (1'u32 shl 25) or (1'u32 shl 16) or (1'u32 shl 24) or
      (1'u32 shl 19) or (1'u32 shl 18) or (1'u32 shl 17) or (1'u32 shl 11)
    e.usb_sie_status = e.usb_sie_status and not (raw and WRITE_CLEAR)
    if (raw and (1'u32 shl 19)) != 0:
      e.usb_sie_status = e.usb_sie_status and not (3'u32 shl 2)
      e.usb_sie_status = e.usb_sie_status or (1'u32 shl 2) or (1'u32 shl 16)
    e.usb_sie_status_updated()
  of 0x90:
    e.usb_int_enable = value and 0xfffff
    e.usb_check_interrupts()
  of 0x94:
    e.usb_int_force = value and 0xfffff
    e.usb_check_interrupts()
  else: discard

# usbCtrl.DPRAMUpdated: a buffer marked AVAILABLE starts a transfer
proc usb_dpram_updated(e: var Emu, offset: uint32, value: uint32) =
  if (e.usb_main_ctrl and 2) != 0: return
  if (value and (1'u32 shl 10)) != 0 and offset >= 0x80 and offset <= 0xfc:
    e.unsupported = e.unsupported or UNSUP_USB
