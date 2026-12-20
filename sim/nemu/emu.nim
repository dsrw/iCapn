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
  FLASH_START* = 0x10000000'u32
  FLASH_END* = 0x14000000'u32
  RAM_START* = 0x20000000'u32
  APB_START = 0x40000000'u32
  DPRAM_START = 0x50100000'u32
  SIO_START = 0xd0000000'u32
  SRAM_SIZE* = 264 * 1024
  FLASH_SIZE* = 16 * 1024 * 1024
  BOOTROM_WORDS* = 4096
  DPRAM_SIZE = 4096

  EXC_NMI = 2
  EXC_HARDFAULT = 3
  EXC_SVCALL = 11
  EXC_PENDSV = 14
  EXC_SYSTICK = 15
  LOWEST_PRIORITY = 4
  MAX_HARDWARE_IRQ = 25

  SYSM_APSR = 0
  SYSM_XPSR = 3
  SYSM_IPSR = 5
  SYSM_MSP = 8
  SYSM_PSP = 9
  SYSM_PRIMASK = 16
  SYSM_CONTROL = 20

  # the decoded-code cache (exec.nim)
  PAGE_SHIFT = 8
  BOOT_PAGES = (BOOTROM_WORDS * 4) shr PAGE_SHIFT
  SRAM_PAGE0 = BOOT_PAGES
  FLASH_PAGE0 = SRAM_PAGE0 + (SRAM_SIZE shr PAGE_SHIFT)
  CODE_PAGES = FLASH_PAGE0 + (FLASH_SIZE shr PAGE_SHIFT)
  MAX_BLOCK_INSTRS = 48
  MAX_BLOCK_BYTES = 120        # so a block covers at most two pages
  OPS_LIMIT = 1 shl 20         # flush everything past this many decoded ops
  LOG_SIZE* = 32768            # capture logs; a batch stops when one is nearly full
  LOG_HIGH = LOG_SIZE - 64
  UART_LOG_SIZE* = 4096
  ERASE_LOG_SIZE* = 1024       # the latest flash erases (set_flash_writes), a ring

type
  Periph = enum
    PE_NONE, PE_SSI, PE_SYSINFO, PE_SYSCFG, PE_CLOCKS, PE_RESETS, PE_PSM, PE_IO,
    PE_IO_QSPI, PE_PADS0, PE_PADS_QSPI, PE_XOSC, PE_PLL_SYS, PE_PLL_USB, PE_BUSCTRL,
    PE_UART0, PE_UART1, PE_SPI0, PE_SPI1, PE_I2C0, PE_I2C1, PE_ADC, PE_PWM, PE_TIMER,
    PE_WATCHDOG, PE_RTC, PE_ROSC, PE_VREG, PE_TBMAN, PE_DMA, PE_USB, PE_PIO0, PE_PIO1

  Op = enum
    OP_UNDEFINED, OP_ADCS, OP_ADD_RD_SP_IMM, OP_ADD_SP_IMM, OP_ADDS_T1, OP_ADDS_T2,
    OP_ADDS_REG, OP_ADD_REG, OP_ADR, OP_ANDS, OP_ASRS_IMM, OP_ASRS_REG, OP_B_COND, OP_B,
    OP_BICS, OP_BKPT, OP_WIDE, OP_BLX, OP_BX, OP_CMN, OP_CMP_IMM, OP_CMP_REG,
    OP_CMP_REG_T2, OP_CPSID, OP_CPSIE, OP_EORS, OP_LDMIA, OP_LDR_IMM, OP_LDR_SP_IMM,
    OP_LDR_LIT, OP_LDR_REG, OP_LDRB_IMM, OP_LDRB_REG, OP_LDRH_IMM, OP_LDRH_REG, OP_LDRSB,
    OP_LDRSH, OP_LSLS_IMM, OP_LSLS_REG, OP_LSRS_IMM, OP_LSRS_REG, OP_MOV, OP_MOVS,
    OP_MULS, OP_MVNS, OP_ORRS, OP_POP, OP_PUSH, OP_REV, OP_REV16, OP_REVSH, OP_ROR,
    OP_NEGS, OP_NOP, OP_SBCS, OP_SEV, OP_STMIA, OP_STR_IMM, OP_STR_SP_IMM, OP_STR_REG,
    OP_STRB_IMM, OP_STRB_REG, OP_STRH_IMM, OP_STRH_REG, OP_SUB_SP_IMM, OP_SUBS_T1,
    OP_SUBS_T2, OP_SUBS_REG, OP_SVC, OP_SXTB, OP_SXTH, OP_TST, OP_UDF, OP_UXTB, OP_UXTH,
    OP_WFE, OP_WFI, OP_YIELD
    # 32-bit instructions, told apart by the second halfword at decode time
    OP_BL, OP_BARRIER, OP_MRS, OP_MSR, OP_UDF_W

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
    AK_NONE, AK_FUZZ, AK_TIMER, AK_PERIODIC, AK_ADC_SAMPLE, AK_ADC_MULTI

  Alarm* = object
    next: int32
    nanos: float64
    scheduled: bool
    kind: AlarmKind
    arg: int32

  # Timer32 (utils/timer32.ts): a counter derived from the clock.
  Timer32Mode = enum TM_INCREMENT, TM_DECREMENT, TM_ZIGZAG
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
  PalKind = enum PK_SYSTICK, PK_WATCHDOG, PK_PWM_A, PK_PWM_B, PK_PWM_BOTTOM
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
    bootrom*: array[BOOTROM_WORDS, uint32]
    dpram: array[DPRAM_SIZE, uint8]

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
    lcd_log*: array[LOG_SIZE, uint16]    # byte | DC << 8
    # or, with lcd_direct, decoded here (the page): no log, no host work per byte
    lcd_direct*: bool
    lcd*: Lcd
    last_spi_ns*: float64
    lcd_ns*: array[LOG_SIZE, float64]
    led_log*: array[LOG_SIZE, uint32]
    led_ns*: array[LOG_SIZE, float64]
    uart_log*: array[UART_LOG_SIZE, uint8]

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
    flash_log2*: uint8           # ...and the chip answers its JEDEC ID (0x9F) as one of
                                 # 2^flash_log2 bytes (0: 21, 2 MB: set_flash_size)...
    ssi_id_k: int32              # ...the ID's next byte (0: not being asked)
    erase_n*: int32              # ...and each erase the ROM does is logged: how many so far,
    erase_log*: array[ERASE_LOG_SIZE, uint32]  # ...the latest (n mod size): offset or log2 of its size

  EmuRef* = ptr Emu

template sram32(e): untyped = cast[ptr UncheckedArray[uint32]](e.sram)
template sram16(e): untyped = cast[ptr UncheckedArray[uint16]](e.sram)
template flash32(e): untyped = cast[ptr UncheckedArray[uint32]](e.flash)
template flash16(e): untyped = cast[ptr UncheckedArray[uint16]](e.flash)

template in_sram(a: uint32): bool = a - RAM_START < SRAM_SIZE.uint32
template in_flash(a: uint32): bool = a - FLASH_START < FLASH_SIZE.uint32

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
# flash_range_program ('RP') become BKPT #IMM_ERASE / #IMM_PROGRAM; BX LR, and
# exec.nim's OP_BKPT does the work.
const
  IMM_ERASE* = 0xE1'u32
  IMM_PROGRAM* = 0xE2'u32
proc flash_erase(e: var Emu, offs, count, block_size: uint32)
proc flash_program(e: var Emu, offs, data, count: uint32)
proc ssi_id_byte(e: var Emu, value: uint32): bool
proc warm_reset*(e: var Emu)

include clock, timer32, periph_timer, periph_sio, periph_ppb, periph_sys, periph_io,
  periph_serial, periph_i2c, periph_dma, periph_usb, periph_pio, bus, cpu, dual, exec

# The differential fuzzer's alarm (fuzz.mjs): pokes
# SRAM, toggles IRQ 5, sometimes writes over the bus, and reschedules itself.
const FUZZ_DATA = 0x20020000'u32

proc fuzz_alarm_fired(e: var Emu) =
  inc e.fuzz_k
  let k = e.fuzz_k
  e.sram32[(FUZZ_DATA - RAM_START) div 4 + uint32(k mod 64)] = uint32((k * 2654435761) and 0xffffffff)
  e.set_interrupt(5, k mod 3 == 0)
  if k mod 7 == 0: e.bus_write32(FUZZ_DATA + 0x100, uint32(k))
  e.schedule_alarm(e.fuzz_alarm, float64(200 + (k * 7919) mod 5000))

proc start_fuzz_alarm*(e: var Emu) =
  e.fuzz_alarm = e.create_alarm(AK_FUZZ, 0)
  e.schedule_alarm(e.fuzz_alarm, 300)

proc fire_alarm(e: var Emu, a: int32) =
  case e.alarms[a].kind
  of AK_FUZZ: e.fuzz_alarm_fired()
  of AK_TIMER: e.timer_fire(int(e.alarms[a].arg))
  of AK_PERIODIC: e.pa_fired(e.alarms[a].arg)
  of AK_ADC_SAMPLE: e.adc_complete()
  of AK_ADC_MULTI: e.adc_multi_fired()
  of AK_NONE: discard

proc pa_callback(e: var Emu, p: int32) =
  let arg = int(e.pals[p].arg)
  case e.pals[p].kind
  of PK_SYSTICK: e.systick_fired(arg)
  of PK_WATCHDOG:
    e.wd_reason = 1
    if e.flash_writes:              # the watchdog fired: the chip restarts
      e.reset_pending = true
      e.exit_block = true
      # ...and it's off until the firmware starts it again (left on, a
      # decrementing timer at 0 reschedules itself at +0 ns, for ever)
      e.pals[p].enabled = false
  of PK_PWM_A: e.pwm_set_a(arg, false)
  of PK_PWM_B: e.pwm_set_b(arg, false)
  of PK_PWM_BOTTOM: e.pwm_wrap(arg)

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
    e.timer_alarms[i].alarm = e.create_alarm(AK_TIMER, int32(i))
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
  e.sram = cast[ptr UncheckedArray[uint8]](alloc0(SRAM_SIZE))
  e.flash = cast[ptr UncheckedArray[uint8]](alloc0(FLASH_SIZE))
  init_state(e)
  for i in 0 ..< FLASH_SIZE: e.flash[i] = 0xff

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
  do_assert (a and 3) == 0 or (a and 3) == 2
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
  do_assert re != 0 and rp != 0, "the bootrom has no flash functions"
  e.patch_rom(re, IMM_ERASE)
  e.patch_rom(rp, IMM_PROGRAM)
  e.flush_code()

proc set_flash_size*(e: var Emu, log2: int) =
  ## With set_flash_writes, the chip's JEDEC ID says it's 2^log2 bytes (21..24:
  ## 2 to 16 MB; others answer as they are, to try a chip that answers nonsense).
  ## Its array's 16 MB whatever it says.
  e.flash_log2 = uint8(log2 and 0xff)

proc ssi_id_byte(e: var Emu, value: uint32): bool =
  ## As silicon (set_flash_writes): READ JEDEC ID (0x9F) answers maker, type and
  ## capacity, a byte each, one for each byte sent after it (each DR0 write
  ## clocks one in). Upstream only answers status reads (0x05).
  if not e.flash_writes: return false
  if value == 0x9F and e.ssi_id_k == 0:
    e.ssi_id_k = 1
    e.ssi_dr0 = 0                    # (clocked in while the command went out)
    return true
  if e.ssi_id_k in 1 .. 3:
    let cap = if e.flash_log2 == 0: 21'u32 else: uint32(e.flash_log2)
    e.ssi_dr0 = [0xEF'u32, 0x40, cap][e.ssi_id_k - 1]   # a Winbond W25Q-type part
    e.ssi_id_k = if e.ssi_id_k == 3: 0'i32 else: e.ssi_id_k + 1
    return true
  false

proc flash_erase(e: var Emu, offs, count, block_size: uint32) =
  ## flash_range_erase(offs, count, block_size, block_cmd): whole 4 KB sectors
  ## to 0xff. Logged as the ROM does it: a block erase (the SDK's: 64 KB, 0xD8)
  ## where one starts and the span covers it, else a 4 KB sector erase.
  let lo = offs and not 0xfff'u32
  let hi = min((offs + count + 0xfff'u32) and not 0xfff'u32, uint32(FLASH_SIZE))
  let blk = block_size > 0x1000'u32 and (block_size and (block_size - 1)) == 0
  var at = lo
  while at < hi:
    let big = blk and at mod block_size == 0 and hi - at >= block_size
    let n = if big: block_size else: 0x1000'u32
    var log2 = 0'u32
    while (1'u32 shl log2) < n: inc log2
    e.erase_log[e.erase_n mod ERASE_LOG_SIZE] = at or log2
    inc e.erase_n
    at += n
  var a = lo
  while a < hi:
    e.flash[a] = 0xff
    inc a
  var p = lo
  while p < hi:
    e.code_written(FLASH_START + p)
    p += 1'u32 shl PAGE_SHIFT

proc flash_program(e: var Emu, offs, data, count: uint32) =
  ## flash_range_program(offs, data, count): NOR, bits only cleared.
  var i = 0'u32
  while i < count and offs + i < uint32(FLASH_SIZE):
    let b = uint8(e.bus_read8(uint64(data + i)) and 0xff)
    e.flash[offs + i] = e.flash[offs + i] and b
    inc i
  var p = offs
  while p < offs + count:
    e.code_written(FLASH_START + p)
    p += 1'u32 shl PAGE_SHIFT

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
  zero_mem(e.sram, SRAM_SIZE)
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
  e.flash_log2 = old.flash_log2
  e.erase_n = old.erase_n
  e.erase_log = old.erase_log
  e.resets = old.resets + 1
  dealloc(old)
  e.reset_core()
  reset_pwm(e)
  if dual: e.set_dual(true, quantum)
  e.cpu.r[15] = FLASH_START          # (nemu-core.mjs starts it there: boot2 from flash)

proc new_emu*(): EmuRef =
  result = cast[EmuRef](alloc0(sizeof(Emu)))
  init_emu(result[])

proc free_emu*(e: EmuRef) =
  dealloc(e.sram)
  dealloc(e.flash)
  `=destroy`(e[])
  dealloc(e)
