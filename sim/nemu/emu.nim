# An RP2040 emulator in Nim: a port of rp2040js (wokwi, MIT) 1.4.3, behaving
# exactly as it does (same results, same cycle counts, same clock), built for
# speed. One module, split into parts that are `include`d, because the CPU, the
# bus and the peripherals all call into each other.
#
# The reference for every detail is upstream's TypeScript (rp2040js 1.4.3's
# src/); where JavaScript number semantics leak into results
# (unwrapped address sums, float division, ToUint32), they are reproduced.

import std/math
import lcd
export lcd

{.push raises: [].}   # nothing here raises: no error-flag checks after calls

const
  FlashStart* = 0x10000000'u32
  FlashEnd* = 0x14000000'u32
  RamStart* = 0x20000000'u32
  ApbStart = 0x40000000'u32
  DpramStart = 0x50100000'u32
  SioStart = 0xd0000000'u32
  SramSize* = 264 * 1024
  FlashSize* = 16 * 1024 * 1024
  BootromWords* = 4096
  DpramSize = 4096

  ExcNmi = 2
  ExcHardfault = 3
  ExcSvcall = 11
  ExcPendsv = 14
  ExcSystick = 15
  LowestPriority = 4
  MaxHardwareIrq = 25

  SysmApsr = 0
  SysmXpsr = 3
  SysmIpsr = 5
  SysmMsp = 8
  SysmPsp = 9
  SysmPrimask = 16
  SysmControl = 20

  # the decoded-code cache (exec.nim)
  PageShift = 8
  BootPages = (BootromWords * 4) shr PageShift
  SramPage0 = BootPages
  FlashPage0 = SramPage0 + (SramSize shr PageShift)
  CodePages = FlashPage0 + (FlashSize shr PageShift)
  MaxBlockInstrs = 48
  MaxBlockBytes = 120          # so a block covers at most two pages
  OpsLimit = 1 shl 20          # flush everything past this many decoded ops
  LogSize* = 32768             # capture logs; a batch stops when one is nearly full
  LogHigh = LogSize - 64
  UartLogSize* = 4096

type
  Periph = enum
    pe_none, pe_ssi, pe_sysinfo, pe_syscfg, pe_clocks, pe_resets, pe_psm, pe_io,
    pe_io_qspi, pe_pads0, pe_pads_qspi, pe_xosc, pe_pll_sys, pe_pll_usb, pe_busctrl,
    pe_uart0, pe_uart1, pe_spi0, pe_spi1, pe_i2c0, pe_i2c1, pe_adc, pe_pwm, pe_timer,
    pe_watchdog, pe_rtc, pe_rosc, pe_vreg, pe_tbman, pe_dma, pe_usb, pe_pio0, pe_pio1

  Op = enum
    op_undefined, op_adcs, op_add_rd_sp_imm, op_add_sp_imm, op_adds_t1, op_adds_t2,
    op_adds_reg, op_add_reg, op_adr, op_ands, op_asrs_imm, op_asrs_reg, op_b_cond, op_b,
    op_bics, op_bkpt, op_wide, op_blx, op_bx, op_cmn, op_cmp_imm, op_cmp_reg,
    op_cmp_reg_t2, op_cpsid, op_cpsie, op_eors, op_ldmia, op_ldr_imm, op_ldr_sp_imm,
    op_ldr_lit, op_ldr_reg, op_ldrb_imm, op_ldrb_reg, op_ldrh_imm, op_ldrh_reg, op_ldrsb,
    op_ldrsh, op_lsls_imm, op_lsls_reg, op_lsrs_imm, op_lsrs_reg, op_mov, op_movs,
    op_muls, op_mvns, op_orrs, op_pop, op_push, op_rev, op_rev16, op_revsh, op_ror,
    op_negs, op_nop, op_sbcs, op_sev, op_stmia, op_str_imm, op_str_sp_imm, op_str_reg,
    op_strb_imm, op_strb_reg, op_strh_imm, op_strh_reg, op_sub_sp_imm, op_subs_t1,
    op_subs_t2, op_subs_reg, op_svc, op_sxtb, op_sxth, op_tst, op_udf, op_uxtb, op_uxth,
    op_wfe, op_wfi, op_yield
    # 32-bit instructions, told apart by the second halfword at decode time
    op_bl, op_barrier, op_mrs, op_msr, op_udf_w

  # A decoded instruction (exec.nim): its class, register fields and a
  # precomputed immediate or address.
  DOp = object
    h: Op
    a, b, c: uint8
    pc: uint32
    imm: uint32

  # A run of decoded instructions ending at a branch or anything else that
  # can change the flow or the interrupt state (or at a size limit).
  Block = object
    first: int32
    count: int32
    max_cycles: int32
    valid: bool
    # the blocks that followed this one last time (index + 1) and their addresses
    succ: array[2, int32]
    succ_pc: array[2, uint32]

  AlarmKind* = enum
    ak_none, ak_fuzz, ak_timer, ak_periodic, ak_adc_sample, ak_adc_multi

  Alarm* = object
    next: int32
    nanos: float64
    scheduled: bool
    kind: AlarmKind
    arg: int32

  # Timer32 (utils/timer32.ts): a counter derived from the clock.
  Timer32Mode = enum tm_increment, tm_decrement, tm_zigzag
  Timer32 = object
    base_value: float64
    base_nanos: float64
    top_value: float64
    prescaler_value: float64
    mode: Timer32Mode
    enabled: bool
    base_freq: float64
    listeners: array[3, int32]   # its periodic alarms (indices into Emu.pals)
    n_listeners: int32
  # what a Timer32PeriodicAlarm does when it fires
  PalKind = enum pk_systick, pk_watchdog, pk_pwm_a, pk_pwm_b, pk_pwm_bottom
  PAlarm = object
    timer: ptr Timer32
    target: float64
    enabled: bool
    clock_alarm: int32
    kind: PalKind
    arg: int32

  Fifo = object
    buf: array[32, uint32]
    size, start, used: int32
  Uart = object
    ctrl, lcr, imask, istatus, ibrd, fbrd: uint32
    rx: Fifo
  Spi = object
    rx, tx: Fifo
    busy: bool
    cr0, cr1, dmacr, cpsr, int_raw, int_enable: uint32
  I2c = object
    control, target, slave, ss_hcnt, ss_lcnt, fs_hcnt, fs_lcnt: uint32
    int_raw, int_enable, rx_tl, tx_tl, enable, abort_source, spikelen: uint32
    rx, tx: Fifo
  DmaCh = object
    ctrl, read_addr, write_addr, trans_count, dreq_counter, trans_count_reload: uint32
  PwmCh = object
    timer: Timer32
    pal_a, pal_b, pal_bottom: int32
    csr, dv, cc, top, div_mode: uint32
    last_b, counting_up, cc_updated, top_updated: bool
    tick_counter: float64
  Sm = object
    enabled, waiting: bool
    pc, x, y, osr_count: uint32
    clkdiv_int, clkdiv_frac, exec_ctrl, shift_ctrl, pin_ctrl: uint32
    rx, tx: Fifo
  Pio = object
    instr: array[32, uint32]
    sm: array[4, Sm]
    stopped: bool
    fdebug, tx_stall, rx_stall, input_sync_bypass, irq, pin_values, pin_dirs: uint32
    irq0_inte, irq0_intf, irq1_inte, irq1_intf: uint32
  TimerAlarm = object
    armed: bool
    target_micros: uint32
    alarm: int32

  # One Cortex-M0+ core's own state: registers, exception state, its NVIC,
  # SCB and SysTick registers (the PPB is per core), and its SIO divider.
  # The emulator runs whichever is in `Emu.cpu`; dual.nim swaps the other in.
  Cpu* = object
    r*: array[16, uint32]
    n_f*, z_f*, c_f*, v_f*: bool
    cycles*: int64
    banked_sp*: uint32
    event_registered*: bool
    waiting*: bool
    pm*: bool
    spsel*: uint32          # 0 main, 1 process
    npriv*: bool
    handler_mode*: bool
    ipsr*: uint32
    pending_interrupts*: uint32
    enabled_interrupts*: uint32
    interrupt_priorities*: array[4, uint32]
    pending_nmi*, pending_pendsv*, pending_svcall*, pending_systick*: bool
    interrupts_updated*: bool
    vtor*: uint32
    shpr2*, shpr3*: uint32
    systick_count_flag, systick_clk_source, systick_int_enable: bool
    systick_reload: uint32
    div_dividend, div_divisor: uint32
    div_quotient, div_remainder: float64
    div_csr: uint32
    # dual-core only (dual.nim)
    scr: uint32             # SCB SCR: SEVONPEND (bit 4) is the one that matters
    wfe: bool               # parked by WFE (wakes on an event), not WFI
    local_ns: float64       # this core's time while it is not the one running

  # One core's inter-core FIFO (SIO FIFO_*): the words the other core sent
  # it, and its own sticky error flags.
  CoreFifo = object
    buf: array[8, uint32]
    start, used: int32
    wof, roe: bool          # it wrote when the other's was full / read when empty

  Emu* = object
    # ---- the core running now (cortex-m0-core.ts); with dual-core on, the
    # other one waits in `other` (dual.nim) ----
    cpu*: Cpu

    # ---- clock (clock/simulation-clock.ts) ----
    nanos*: float64
    first_alarm: int32
    next_alarm_nanos*: float64     # cached: alarms[first_alarm].nanos or Inf
    alarms: seq[Alarm]

    # ---- memory ----
    sram*: ptr UncheckedArray[uint8]
    flash*: ptr UncheckedArray[uint8]
    bootrom*: array[BootromWords, uint32]
    dpram: array[DpramSize, uint8]

    # ---- decoded code (exec.nim) ----
    code_flag: seq[uint8]                # per 256-byte code page: a block may cover it
    page_map: seq[int32]                 # per code page: its index in `maps`, or -1
    maps: seq[array[128, int32]]         # per halfword: the block starting there, + 1
    blocks: seq[Block]
    ops: seq[DOp]
    scratch: Block                       # for code outside the cached regions
    exit_block: bool                     # set by peripheral accesses and code writes
    code_dirty: bool                     # set by code writes

    # ---- peripherals ----
    timer_alarms: array[4, TimerAlarm]
    timer_latched_high: uint32
    timer_int_raw, timer_int_enable, timer_int_force: uint32
    timer_paused: bool

    sio_gpio_value, sio_gpio_oe, sio_qspi_value, sio_qspi_oe: uint32
    spin_lock: uint32

    gpio_raw_input: array[30, bool]
    gpio_ctrl: array[30, uint32]
    gpio_pad: array[30, uint32]
    qspi_raw_input: array[6, bool]
    qspi_ctrl: array[6, uint32]
    qspi_pad: array[6, uint32]

    systick: Timer32
    systick_pal: int32
    pals: array[40, PAlarm]
    n_pals: int32
    nmi_mask: uint32
    clk_sys, clk_peri: float64
    clk_gpout_ctrl, clk_gpout_div: array[4, uint32]
    clk_ref_ctrl, clk_ref_div, clk_sys_ctrl, clk_sys_div, clk_peri_ctrl, clk_peri_div: uint32
    clk_usb_ctrl, clk_usb_div, clk_adc_ctrl, clk_adc_div, clk_rtc_ctrl, clk_rtc_div: uint32
    pll_cs, pll_pwr, pll_fbdiv, pll_prim: array[2, uint32]
    xosc_ctrl, xosc_status, xosc_dormant, xosc_startup, xosc_count: uint32
    xosc_enabled, xosc_stable, xosc_is_dormant: bool
    resets_reset, resets_wdsel, resets_done: uint32
    psm_on, psm_off, psm_wdsel: uint32
    busctrl_perfsel: array[4, uint32]
    ssi_dr0, ssi_txflr, ssi_rxflr, ssi_baudr, ssi_ctrlr0, ssi_ctrlr1, ssi_ssienr: uint32
    ssi_spictlr0, ssi_rxsampldly, ssi_txddriveedge: uint32
    pads_vsel: array[2, uint32]
    gpio_irq_status, gpio_irq_enable, gpio_irq_force: array[30, uint32]
    wd_timer: Timer32
    wd_pal: int32
    wd_scratch: array[8, uint32]
    wd_enable, wd_tick_enable, wd_pause_dbg0, wd_pause_dbg1, wd_pause_jtag: bool
    wd_reason: uint32
    uart: array[2, Uart]
    spi: array[2, Spi]
    i2c: array[2, I2c]
    dma: array[12, DmaCh]
    dma_timer: array[4, uint32]
    dma_int_raw, dma_inte0, dma_intf0, dma_inte1, dma_intf1: uint32
    adc_cs, adc_fcs, adc_div, adc_inte, adc_intf, adc_result: uint32
    adc_busy, adc_err: bool
    adc_channel: int32
    adc_values*: array[5, uint32]
    adc_fifo: Fifo
    adc_sample_alarm, adc_multi_alarm: int32
    pwm: array[8, PwmCh]
    pwm_int_raw, pwm_int_enable, pwm_int_force, pwm_gpio_value, pwm_gpio_dir: uint32
    pio: array[2, Pio]
    usb_addr_endp, usb_main_ctrl, usb_sof_frame, usb_sie_ctrl, usb_sie_status: uint32
    usb_int_ep_ctrl, usb_buff_status, usb_ep_abort, usb_ep_abort_done, usb_ep_stall_arm: uint32
    usb_nak_poll, usb_ep_status_stall_nak, usb_pwr, usb_int_raw, usb_int_enable, usb_int_force: uint32
    usb_int_ep_addr: array[15, uint32]
    # core.mjs's runFor bookkeeping (run_steps)
    instrs*: float64
    running*, ever_parked*: bool
    run_start_ns*, last_busy_ns*: float64
    unsupported*: uint32         # set when the firmware reaches an unported path
    # what the sim's hooks capture (core.mjs): display bytes, LED words, UART
    lcd_dc_pin*: int32
    lcd_n*, led_n*, uart_n*: int32
    lcd_log*: array[LogSize, uint16]     # byte | DC << 8
    # or, with lcd_direct, decoded here (the page): no log, no host work per byte
    lcd_direct*: bool
    lcd*: Lcd
    last_spi_ns*: float64
    lcd_ns*: array[LogSize, float64]
    led_log*: array[LogSize, uint32]
    led_ns*: array[LogSize, float64]
    uart_log*: array[UartLogSize, uint8]

    raw_write: array[Periph, uint32]   # BasePeripheral.rawWriteValue, per peripheral

    # ---- dual-core (dual.nim): off unless set_dual turns it on ----
    dual*: bool
    core*: int32                 # which core is in `cpu`
    other*: Cpu                  # the other core, while `cpu` runs
    fifo: array[2, CoreFifo]     # fifo[k]: core k's receive FIFO
    core1_off: bool              # held in reset by the PSM (FRCE_OFF.proc1)
    quantum_ns*: float64         # the cores take turns this much emulated time
    turn: int32                  # whose part of the current window is next
    yield_now: bool              # the running core may have woken the other
    win_end: float64             # the end of the current window
    systick1: Timer32            # core1's SysTick (core0's is `systick`)
    systick1_pal: int32
    core_instrs*: array[2, float64]

    # the differential fuzzer's alarm (fuzz.mjs's makeSide)
    fuzz_k*: int64
    fuzz_alarm: int32

    # ---- as silicon, beyond upstream (set_flash_writes): off unless asked ----
    flash_writes*: bool          # the ROM's flash erase/program write the flash...
    reset_pending: bool          # ...and the watchdog restarts the chip (warm_reset)
    resets*: int32               # restarts so far

  EmuRef* = ptr Emu

template sram32(e): untyped = cast[ptr UncheckedArray[uint32]](e.sram)
template sram16(e): untyped = cast[ptr UncheckedArray[uint16]](e.sram)
template flash32(e): untyped = cast[ptr UncheckedArray[uint32]](e.flash)
template flash16(e): untyped = cast[ptr UncheckedArray[uint16]](e.flash)

template in_sram(a: uint32): bool = a - RamStart < SramSize.uint32
template in_flash(a: uint32): bool = a - FlashStart < FlashSize.uint32

# JavaScript's ToUint32 of a number (truncate, then modulo 2^32).
proc to_u32*(x: float64): uint32 =
  if x != x or x == Inf or x == -Inf: return 0
  var t = trunc(x) mod 4294967296.0
  if t < 0: t += 4294967296.0
  uint32(t)

# forward declarations (the parts call each other)
proc set_interrupt*(e: var Emu, irq: int, value: bool)
proc check_for_interrupts(e: var Emu): bool
proc fire_alarm(e: var Emu, a: int32)
proc code_written(e: var Emu, a: uint32)
proc code_page_written(e: var Emu, p: int)
proc bus_read32*(e: var Emu, address: uint32): uint32
proc bus_write32*(e: var Emu, address: uint32, value: uint32)
proc sio_dual_read(e: var Emu, offset: uint32): uint32 {.noinline.}
proc sio_fifo_write(e: var Emu, offset: uint32, value: uint32) {.noinline.}
proc core1_power(e: var Emu, off: bool) {.noinline.}

# Core k's state: the running one's in `cpu`, the other's in `other`.
template cpu_of(e: var Emu, k: int32): ptr Cpu =
  (if k == e.core: addr e.cpu else: addr e.other)

# With set_flash_writes, the ROM's flash_range_erase ('RE') and
# flash_range_program ('RP') become BKPT #ImmErase / #ImmProgram; BX LR, and
# exec.nim's op_bkpt does the work.
const
  ImmErase* = 0xE1'u32
  ImmProgram* = 0xE2'u32
proc flash_erase(e: var Emu, offs, count: uint32)
proc flash_program(e: var Emu, offs, data, count: uint32)
proc warm_reset*(e: var Emu)

include clock, timer32, periph_timer, periph_sio, periph_ppb, periph_sys, periph_io,
  periph_serial, periph_i2c, periph_dma, periph_usb, periph_pio, bus, cpu, dual, exec

# The differential fuzzer's alarm (fuzz.mjs): pokes
# SRAM, toggles IRQ 5, sometimes writes over the bus, and reschedules itself.
const FuzzData = 0x20020000'u32

proc fuzz_alarm_fired(e: var Emu) =
  inc e.fuzz_k
  let k = e.fuzz_k
  e.sram32[(FuzzData - RamStart) div 4 + uint32(k mod 64)] = uint32((k * 2654435761) and 0xffffffff)
  e.set_interrupt(5, k mod 3 == 0)
  if k mod 7 == 0: e.bus_write32(FuzzData + 0x100, uint32(k))
  e.schedule_alarm(e.fuzz_alarm, float64(200 + (k * 7919) mod 5000))

proc start_fuzz_alarm*(e: var Emu) =
  e.fuzz_alarm = e.create_alarm(ak_fuzz, 0)
  e.schedule_alarm(e.fuzz_alarm, 300)

proc fire_alarm(e: var Emu, a: int32) =
  case e.alarms[a].kind
  of ak_fuzz: e.fuzz_alarm_fired()
  of ak_timer: e.timer_fire(int(e.alarms[a].arg))
  of ak_periodic: e.pa_fired(e.alarms[a].arg)
  of ak_adc_sample: e.adc_complete()
  of ak_adc_multi: e.adc_multi_fired()
  of ak_none: discard

proc pa_callback(e: var Emu, p: int32) =
  let arg = int(e.pals[p].arg)
  case e.pals[p].kind
  of pk_systick: e.systick_fired(arg)
  of pk_watchdog:
    e.wd_reason = 1
    if e.flash_writes:              # the watchdog fired: the chip restarts
      e.reset_pending = true
      e.exit_block = true
      # ...and it's off until the firmware starts it again (left on, a
      # decrementing timer at 0 reschedules itself at +0 ns, for ever)
      e.pals[p].enabled = false
  of pk_pwm_a: e.pwm_set_a(arg, false)
  of pk_pwm_b: e.pwm_set_b(arg, false)
  of pk_pwm_bottom: e.pwm_wrap(arg)

proc init_state(e: var Emu) =
  e.first_alarm = -1
  e.next_alarm_nanos = Inf
  e.cpu.interrupt_priorities = [0xffffffff'u32, 0, 0, 0]
  e.cpu.r[13] = 0xfffffffc'u32
  e.cpu.banked_sp = 0xfffffffc'u32
  e.fuzz_alarm = -1
  e.cpu.div_divisor = 1
  for i in 0 ..< 30:
    e.gpio_ctrl[i] = 0x1f
    e.gpio_pad[i] = 0b0110110
  for i in 0 ..< 6:
    e.qspi_ctrl[i] = 0x1f
    e.qspi_pad[i] = 0b0110110
  for i in 0 ..< 4:
    e.timer_alarms[i].alarm = e.create_alarm(ak_timer, int32(i))
  e.lcd_dc_pin = 12
  init_code_cache(e)
  # the RP2040 constructor's peripherals, in its order where it matters
  init_sys(e)
  init_ppb(e)
  init_serial(e)
  init_i2c(e)
  init_dma(e)
  init_pwm(e)
  init_pio(e)
  init_watchdog(e)
  # reset(): core.reset(), pwm.reset(); then flash.fill(0xff)
  e.reset_core()
  reset_pwm(e)

proc init_emu*(e: var Emu) =
  e.sram = cast[ptr UncheckedArray[uint8]](alloc0(SramSize))
  e.flash = cast[ptr UncheckedArray[uint8]](alloc0(FlashSize))
  init_state(e)
  for i in 0 ..< FlashSize: e.flash[i] = 0xff

# ---- as silicon: the watchdog's restart, and the flash written (set_flash_writes) ----

proc rom_func(e: var Emu, c1, c2: char): uint32 =
  ## The ROM's function table (its halfword pointer at 0x14): code, address pairs.
  template h(a: uint32): uint32 = (e.bootrom[a shr 2] shr ((a and 2) * 8)) and 0xffff'u32
  var p = h(0x14'u32)
  let code = uint32(ord(c1)) or (uint32(ord(c2)) shl 8)
  while h(p) != 0:
    if h(p) == code: return h(p + 2)
    p += 4
  0

proc patch_rom(e: var Emu, a: uint32, imm: uint32) =
  let a = a and not 1'u32            # (a Thumb address)
  let half0 = 0xBE00'u32 or imm      # BKPT #imm
  let half1 = 0x4770'u32             # BX LR
  doAssert (a and 3) == 0 or (a and 3) == 2
  if (a and 3) == 0:
    e.bootrom[a shr 2] = half0 or (half1 shl 16)
  else:
    e.bootrom[a shr 2] = (e.bootrom[a shr 2] and 0xffff'u32) or (half0 shl 16)
    e.bootrom[(a shr 2) + 1] = (e.bootrom[(a shr 2) + 1] and 0xffff0000'u32) or half1

proc set_flash_writes*(e: var Emu) =
  ## From now on, as silicon: the firmware's flash writes land, and the
  ## watchdog (its timer, or a forced trigger) restarts the chip. Once the
  ## bootrom's loaded; there's no turning it off.
  if e.flash_writes: return
  e.flash_writes = true
  let re = e.rom_func('R', 'E')
  let rp = e.rom_func('R', 'P')
  doAssert re != 0 and rp != 0, "the bootrom has no flash functions"
  e.patch_rom(re, ImmErase)
  e.patch_rom(rp, ImmProgram)
  e.flush_code()

proc flash_erase(e: var Emu, offs, count: uint32) =
  ## flash_range_erase(offs, count, ...): whole 4 KB sectors to 0xff.
  let lo = offs and not 0xfff'u32
  let hi = min((offs + count + 0xfff'u32) and not 0xfff'u32, uint32(FlashSize))
  var a = lo
  while a < hi:
    e.flash[a] = 0xff
    inc a
  var p = lo
  while p < hi:
    e.code_written(FlashStart + p)
    p += 1'u32 shl PageShift

proc flash_program(e: var Emu, offs, data, count: uint32) =
  ## flash_range_program(offs, data, count): NOR, bits only cleared.
  var i = 0'u32
  while i < count and offs + i < uint32(FlashSize):
    let b = uint8(e.bus_read8(uint64(data + i)) and 0xff)
    e.flash[offs + i] = e.flash[offs + i] and b
    inc i
  var p = offs
  while p < offs + count:
    e.code_written(FlashStart + p)
    p += 1'u32 shl PageShift

proc warm_reset*(e: var Emu) =
  ## The chip restarted (the watchdog): everything as from power-on but the
  ## flash, the bootrom, the time, the watchdog's scratch, what's on the pins
  ## (switches held, the jacks), the panel (its own chip) and the logs not yet
  ## read; SRAM's cleared. Then on from boot2, as the host started it.
  ## It's set up again in place, not built elsewhere and copied in: the state
  ## points into itself (each periodic alarm at its timer).
  let old = cast[EmuRef](alloc(sizeof(Emu)))   # what's kept, a plain copy
  copy_mem(old, addr e, sizeof(Emu))
  let dual = e.dual
  let quantum = int(e.quantum_ns / 8.0)
  `=destroy`(e)                      # its seqs (old's copies of them aren't used)
  zero_mem(addr e, sizeof(Emu))
  e.sram = old.sram
  e.flash = old.flash
  zero_mem(e.sram, SramSize)
  e.nanos = old.nanos
  copy_mem(addr e.bootrom[0], addr old.bootrom[0], sizeof(e.bootrom))
  e.init_state()
  e.wd_scratch = old.wd_scratch
  e.wd_reason = old.wd_reason
  e.gpio_raw_input = old.gpio_raw_input
  e.qspi_raw_input = old.qspi_raw_input
  e.adc_values = old.adc_values
  e.lcd_dc_pin = old.lcd_dc_pin
  e.lcd_direct = old.lcd_direct
  copy_mem(addr e.lcd, addr old.lcd, sizeof(e.lcd))
  e.last_spi_ns = old.last_spi_ns
  e.lcd_n = old.lcd_n
  e.led_n = old.led_n
  e.uart_n = old.uart_n
  copy_mem(addr e.lcd_log[0], addr old.lcd_log[0], sizeof(e.lcd_log))
  copy_mem(addr e.lcd_ns[0], addr old.lcd_ns[0], sizeof(e.lcd_ns))
  copy_mem(addr e.led_log[0], addr old.led_log[0], sizeof(e.led_log))
  copy_mem(addr e.led_ns[0], addr old.led_ns[0], sizeof(e.led_ns))
  copy_mem(addr e.uart_log[0], addr old.uart_log[0], sizeof(e.uart_log))
  e.instrs = old.instrs
  e.running = old.running
  e.ever_parked = old.ever_parked
  e.run_start_ns = old.run_start_ns
  e.last_busy_ns = old.last_busy_ns
  e.unsupported = old.unsupported
  e.core_instrs = old.core_instrs
  e.flash_writes = true
  e.resets = old.resets + 1
  dealloc(old)
  e.reset_core()
  reset_pwm(e)
  if dual: e.set_dual(true, quantum)
  e.cpu.r[15] = FlashStart           # (nemu-core.mjs starts it there: boot2 from flash)

proc new_emu*(): EmuRef =
  result = cast[EmuRef](alloc0(sizeof(Emu)))
  init_emu(result[])

proc free_emu*(e: EmuRef) =
  dealloc(e.sram)
  dealloc(e.flash)
  `=destroy`(e[])
  dealloc(e)
