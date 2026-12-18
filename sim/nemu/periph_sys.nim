# The system peripherals: clocks (clocks.ts) with the PLLs (pll.ts) and the
# crystal oscillator (xosc.ts), resets (reset.ts), PSM (psm.ts), bus control
# (busctrl.ts), SYSCFG (syscfg.ts), the watchdog (watchdog.ts) and the flash
# interface (ssi.ts). Each is a port of upstream's register file, quirks kept.

const
  XOSC_FREQ = 12e6
  ROSC_FREQ = 6.5e6

proc pwm_clock_changed(e: var Emu)

# ---- PLL ----

proc pll_frequency(e: Emu, k: int): float64 =
  let refdiv = e.pll_cs[k] and 0x3f
  let ref_freq = XOSC_FREQ / float64(if refdiv != 0: refdiv else: 1)
  if (e.pll_cs[k] and 0x100) != 0:
    return ref_freq
  let pd1 = (e.pll_prim[k] shr 16) and 7
  let pd2 = (e.pll_prim[k] shr 12) and 7
  let postdiv = float64(if pd1 != 0: pd1 else: 1) * float64(if pd2 != 0: pd2 else: 1)
  (ref_freq * float64(e.pll_fbdiv[k] and 0xfff)) / postdiv

# ---- clocks ----

proc clock_divisor(d: uint32): float64 =
  let i = d shr 8
  if i != 0: float64(i) + float64(d and 0xff) / 256 else: 65536.0

proc clk_ref_freq(e: Emu): float64 =
  let src = case e.clk_ref_ctrl and 3
    of 0: ROSC_FREQ
    of 2: XOSC_FREQ
    of 1: (if ((e.clk_ref_ctrl shr 5) and 3) == 0: e.pll_frequency(1) else: 0.0)
    else: 0.0
  src / clock_divisor(e.clk_ref_div and 0x300)

proc clk_sys_freq(e: Emu): float64 =
  let src =
    if (e.clk_sys_ctrl and 1) == 0: e.clk_ref_freq()
    else:
      case (e.clk_sys_ctrl shr 5) and 7
      of 0: e.pll_frequency(0)
      of 1: e.pll_frequency(1)
      of 2: ROSC_FREQ
      of 3: XOSC_FREQ
      else: 0.0
  src / clock_divisor(e.clk_sys_div)

proc clk_peri_freq(e: Emu): float64 =
  if (e.clk_peri_ctrl and (1 shl 11)) == 0 or (e.clk_peri_ctrl and (1 shl 10)) != 0:
    return 0
  case (e.clk_peri_ctrl shr 5) and 7
  of 0: e.clk_sys_freq()
  of 1: e.pll_frequency(0)
  of 2: e.pll_frequency(1)
  of 3: ROSC_FREQ
  of 4: XOSC_FREQ
  else: 0.0

# rp2040.updateClocks: clk_sys drives SysTick and the PWM; clk_peri only the
# UARTs' baud-rate callback (unused here).
proc update_clocks(e: var Emu) =
  let sys = e.clk_sys_freq()
  if not (sys == 0 or sys != sys or sys == e.clk_sys):
    e.clk_sys = sys
    t32_set_frequency(e, addr e.systick, sys)
    if e.dual: t32_set_frequency(e, addr e.systick1, sys)
    e.pwm_clock_changed()
  let peri = e.clk_peri_freq()
  if not (peri == 0 or peri != peri or peri == e.clk_peri):
    e.clk_peri = peri

proc clocks_read(e: var Emu, offset: uint32): uint32 =
  const GPOUT_MASK = 0b100110001110111100000'u32
  const AUX_MASK = 0b100110000110011100000'u32
  case offset
  of 0x00, 0x0c, 0x18, 0x24: e.clk_gpout_ctrl[offset div 0xc] and GPOUT_MASK
  of 0x04, 0x10, 0x1c, 0x28: e.clk_gpout_div[offset div 0xc]
  of 0x08, 0x14, 0x20, 0x2c: 1
  of 0x30: e.clk_ref_ctrl and 0b000001100011
  of 0x34: e.clk_ref_div and 0x30
  of 0x38: 1'u32 shl (e.clk_ref_ctrl and 3)
  of 0x3c: e.clk_sys_ctrl and 0b000011100001
  of 0x40: e.clk_sys_div
  of 0x44: 1'u32 shl (e.clk_sys_ctrl and 1)
  of 0x48: e.clk_peri_ctrl and 0b110011100000
  of 0x4c: e.clk_peri_div
  of 0x50: 1
  of 0x54: e.clk_usb_ctrl and AUX_MASK
  of 0x58: e.clk_usb_div
  of 0x5c: 1
  of 0x60: e.clk_adc_ctrl and AUX_MASK
  of 0x64: e.clk_adc_div and 0x30
  of 0x68: 1
  of 0x6c: e.clk_rtc_ctrl and AUX_MASK
  of 0x70: e.clk_rtc_div and 0x30
  of 0x74: 1
  of 0x78: 0xff
  of 0x7c: 0
  else: 0xffffffff'u32

proc clocks_write(e: var Emu, offset: uint32, value: uint32) =
  case offset
  of 0x00, 0x0c, 0x18, 0x24: e.clk_gpout_ctrl[offset div 0xc] = value
  of 0x04, 0x10, 0x1c, 0x28: e.clk_gpout_div[offset div 0xc] = value
  of 0x30: e.clk_ref_ctrl = value; e.update_clocks()
  of 0x34: e.clk_ref_div = value; e.update_clocks()
  of 0x3c: e.clk_sys_ctrl = value; e.update_clocks()
  of 0x40: e.clk_sys_div = value; e.update_clocks()
  of 0x48: e.clk_peri_ctrl = value; e.update_clocks()
  of 0x4c: e.clk_peri_div = value
  of 0x54: e.clk_usb_ctrl = value
  of 0x58: e.clk_usb_div = value
  of 0x60: e.clk_adc_ctrl = value
  of 0x64: e.clk_adc_div = value
  of 0x6c: e.clk_rtc_ctrl = value
  of 0x70: e.clk_rtc_div = value
  else: discard

proc pll_read(e: Emu, k: int, offset: uint32): uint32 =
  case offset
  of 0x0: e.pll_cs[k] or 0x80000000'u32
  of 0x4: e.pll_pwr[k]
  of 0x8: e.pll_fbdiv[k]
  of 0xc: e.pll_prim[k]
  else: 0xffffffff'u32

proc pll_write(e: var Emu, k: int, offset: uint32, value: uint32) =
  case offset
  of 0x0: e.pll_cs[k] = value
  of 0x4: e.pll_pwr[k] = value
  of 0x8: e.pll_fbdiv[k] = value
  of 0xc: e.pll_prim[k] = value
  else: return
  e.update_clocks()

# ---- XOSC ----

proc xosc_read(e: Emu, offset: uint32): uint32 =
  case offset
  of 0x00: e.xosc_ctrl
  of 0x04:
    e.xosc_status or (if e.xosc_stable: 0x80000000'u32 else: 0) or
      (if e.xosc_enabled: 0x1000'u32 else: 0)
  of 0x08: e.xosc_dormant
  of 0x0c: e.xosc_startup
  of 0x1c: e.xosc_count
  else: 0xffffffff'u32

proc xosc_write(e: var Emu, offset: uint32, value: uint32) =
  case offset
  of 0x00:
    e.xosc_ctrl = value
    let en = (value and 0x00fff000'u32) shr 12
    if en == 0xfab:
      if not e.xosc_is_dormant:
        e.xosc_enabled = true
        e.xosc_stable = true
    elif en == 0xd1e:
      e.xosc_enabled = false
      e.xosc_stable = false
    elif en != 0:
      e.xosc_status = e.xosc_status or 0x01000000'u32
  of 0x04:
    if (value and 0x01000000'u32) != 0:
      e.xosc_status = e.xosc_status and not 0x01000000'u32
  of 0x08:
    if value == 0x636f6d61'u32:
      e.xosc_is_dormant = true
      e.xosc_stable = false
    elif value == 0x77616b65'u32:
      e.xosc_is_dormant = false
      if e.xosc_enabled: e.xosc_stable = true
    e.xosc_dormant = value
  of 0x0c: e.xosc_startup = value and (0x00100000'u32 or 0x3fff)
  of 0x1c: e.xosc_count = value and 0xff
  else: discard

# ---- resets, PSM, bus control, SYSCFG ----

proc resets_read(e: Emu, offset: uint32): uint32 =
  case offset
  of 0x0: e.resets_reset
  of 0x4: e.resets_wdsel
  of 0x8: e.resets_done
  else: 0xffffffff'u32

proc resets_write(e: var Emu, offset: uint32, value: uint32) =
  case offset
  of 0x0: e.resets_reset = value and 0x1ffffff
  of 0x4: e.resets_wdsel = value and 0x1ffffff
  else: discard

proc psm_read(e: Emu, offset: uint32): uint32 =
  const MASK = 0x0001ffff'u32
  case offset
  of 0x0: e.psm_on
  of 0x4: e.psm_off
  of 0x8: e.psm_wdsel
  of 0xc: (MASK and not e.psm_off) or (e.psm_on and e.psm_off)
  else: 0xffffffff'u32

proc psm_write(e: var Emu, offset: uint32, value: uint32) =
  case offset
  of 0x0: e.psm_on = value and 0x1ffff
  of 0x4:
    let was = e.psm_off
    e.psm_off = value and 0x1ffff
    # FRCE_OFF.proc1 (bit 16): hold core1 in reset; clearing it restarts core1
    # in the bootrom (multicore_reset_core1)
    if e.dual and ((was xor e.psm_off) and 0x10000) != 0:
      e.core1_power((e.psm_off and 0x10000) != 0)
  of 0x8: e.psm_wdsel = value and 0x1ffff
  else: discard

proc busctrl_read(e: Emu, offset: uint32): uint32 =
  case offset
  of 0x04: 1
  of 0x08, 0x10, 0x18, 0x20: 0          # the performance counters never count
  of 0x0c, 0x14, 0x1c, 0x24: e.busctrl_perfsel[(offset - 0x0c) div 8]
  else: 0xffffffff'u32

proc busctrl_write(e: var Emu, offset: uint32, value: uint32) =
  case offset
  of 0x0c, 0x14, 0x1c, 0x24: e.busctrl_perfsel[(offset - 0x0c) div 8] = value and 0x1f
  else: discard

# ---- watchdog ----

proc watchdog_read(e: var Emu, offset: uint32): uint32 =
  case offset
  of 0x00:
    (if e.wd_timer.enabled: 1'u32 shl 30 else: 0) or
      (if e.wd_pause_dbg0: 1'u32 shl 25 else: 0) or
      (if e.wd_pause_dbg1: 1'u32 shl 26 else: 0) or
      (if e.wd_pause_jtag: 1'u32 shl 24 else: 0) or
      (t32_counter(e, addr e.wd_timer) and 0xffffff)
  of 0x08: e.wd_reason
  of 0x0c, 0x10, 0x14, 0x18, 0x1c, 0x20, 0x24, 0x28: e.wd_scratch[(offset - 0x0c) shr 2]
  of 0x2c: (if e.wd_tick_enable: (1'u32 shl 10) or (1'u32 shl 9) else: 0)
  else: 0xffffffff'u32

proc watchdog_write(e: var Emu, offset: uint32, value: uint32) =
  case offset
  of 0x00:
    if (value and 0x80000000'u32) != 0:
      e.wd_reason = 2         # FORCE (upstream only logs; with set_flash_writes, a restart)
      if e.flash_writes:
        e.reset_pending = true
        e.exit_block = true
    e.wd_enable = (value and (1'u32 shl 30)) != 0
    t32_set_enable(e, addr e.wd_timer, e.wd_enable and e.wd_tick_enable)
    pa_set_enable(e, e.wd_pal, e.wd_enable and e.wd_tick_enable)
    e.wd_pause_dbg0 = (value and (1'u32 shl 25)) != 0
    e.wd_pause_dbg1 = (value and (1'u32 shl 26)) != 0
    e.wd_pause_jtag = (value and (1'u32 shl 24)) != 0
  of 0x04: t32_set(e, addr e.wd_timer, float64(value and 0xffffff))
  of 0x0c, 0x10, 0x14, 0x18, 0x1c, 0x20, 0x24, 0x28: e.wd_scratch[(offset - 0x0c) shr 2] = value
  of 0x2c:
    e.wd_tick_enable = (value and (1'u32 shl 9)) != 0
    t32_set_enable(e, addr e.wd_timer, e.wd_enable and e.wd_tick_enable)
    pa_set_enable(e, e.wd_pal, e.wd_enable and e.wd_tick_enable)
  else: discard

proc init_watchdog(e: var Emu) =
  let t = addr e.wd_timer
  t32_init(t, 2_000_000)
  t32_set_mode(e, t, TM_DECREMENT)
  t32_set_enable(e, t, false)
  e.wd_pal = pa_create(e, t, PK_WATCHDOG, 0)
  pa_set_target(e, e.wd_pal, 0)
  pa_set_enable(e, e.wd_pal, false)
  e.wd_tick_enable = true
  e.wd_pause_dbg0 = true
  e.wd_pause_dbg1 = true
  e.wd_pause_jtag = true

# ---- SSI (the flash interface; XIP reads go straight to flash) ----

proc ssi_read(e: Emu, offset: uint32): uint32 =
  case offset
  of 0x20: e.ssi_txflr
  of 0x24: e.ssi_rxflr
  of 0x00: e.ssi_ctrlr0
  of 0x04: e.ssi_ctrlr1
  of 0x08: e.ssi_ssienr
  of 0x14: e.ssi_baudr
  of 0x28: 0x2 or 0x4 or 0x8
  of 0x58: 0x51535049'u32
  of 0x5c: 0x3430312a'u32
  of 0xf0: e.ssi_rxsampldly
  of 0xf8: e.ssi_txddriveedge
  of 0xf4: e.ssi_spictlr0
  of 0x60: e.ssi_dr0
  else: 0xffffffff'u32

proc ssi_write(e: var Emu, offset: uint32, value: uint32) =
  case offset
  of 0x20: e.ssi_txflr = value
  of 0x24: e.ssi_rxflr = value
  of 0x00: e.ssi_ctrlr0 = value
  of 0x04: e.ssi_ctrlr1 = value
  of 0x08: e.ssi_ssienr = value
  of 0x14: e.ssi_baudr = value
  of 0xf0: e.ssi_rxsampldly = value and 0xff
  of 0xf8: e.ssi_txddriveedge = value and 0xff
  of 0xf4: e.ssi_spictlr0 = value
  of 0x60:
    if e.ssi_id_byte(value): discard   # (with set_flash_writes: emu.nim)
    elif value == 0x05: e.ssi_dr0 = 0
  else: discard

proc init_sys(e: var Emu) =
  e.clk_sys = 125e6
  e.clk_peri = 125e6
  for i in 0 ..< 4: e.clk_gpout_div[i] = 0x100
  e.clk_ref_div = 0x100
  e.clk_peri_div = 0x100
  e.clk_usb_div = 0x100
  e.clk_sys_div = 0x100
  e.clk_adc_div = 0x100
  e.clk_rtc_div = 0x100
  for k in 0 ..< 2:
    e.pll_cs[k] = 1
    e.pll_pwr[k] = 0x2d
    e.pll_prim[k] = 0x77000
  e.resets_done = 0x1ffffff
  for i in 0 ..< 4: e.busctrl_perfsel[i] = 0x1f
