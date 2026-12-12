# An RP2040 emulator in Nim: a port of rp2040js (wokwi, MIT) 1.4.3, behaving
# exactly as it does (same results, same cycle counts, same clock), built for
# speed. One module, split into parts that are `include`d, because the CPU, the
# bus and the peripherals all call into each other.
#
# The reference for every detail is upstream's TypeScript (sim/vendor/rp2040js/
# build.sh fetches it); where JavaScript number semantics leak into results
# (unwrapped address sums, float division, ToUint32), they are reproduced.

import std/math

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
    ak_none, ak_fuzz, ak_timer, ak_systick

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
    periodic: int32         # alarm of its Timer32PeriodicAlarm (one per timer here), -1 none
    periodic_target: float64
    periodic_enabled: bool

  TimerAlarm = object
    armed: bool
    target_micros: uint32
    alarm: int32

  Emu* = object
    # ---- CPU (cortex-m0-core.ts) ----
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

    # ---- peripherals ----
    timer_alarms: array[4, TimerAlarm]
    timer_latched_high: uint32
    timer_int_raw, timer_int_enable, timer_int_force: uint32
    timer_paused: bool

    sio_gpio_value, sio_gpio_oe, sio_qspi_value, sio_qspi_oe: uint32
    div_dividend, div_divisor: uint32
    div_quotient, div_remainder: float64
    div_csr: uint32
    spin_lock: uint32

    gpio_raw_input: array[30, bool]
    gpio_ctrl: array[30, uint32]
    gpio_pad: array[30, uint32]
    qspi_raw_input: array[6, bool]
    qspi_ctrl: array[6, uint32]
    qspi_pad: array[6, uint32]

    systick: Timer32
    systick_count_flag, systick_clk_source, systick_int_enable: bool
    systick_reload: uint32

    raw_write: array[Periph, uint32]   # BasePeripheral.rawWriteValue, per peripheral

    # the differential fuzzer's alarm (fuzz.mjs's makeSide)
    fuzz_k*: int64
    fuzz_alarm: int32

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

include clock, timer32, periph_timer, periph_sio, periph_ppb, bus, cpu, exec

# The differential fuzzer's alarm (vendor/rp2040js/fuzz.mjs makeSide): pokes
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
  of ak_systick:
    e.systick_fired()
    t32_periodic_fired(e, addr e.systick)
  of ak_none: discard

proc init_emu*(e: var Emu) =
  e.sram = cast[ptr UncheckedArray[uint8]](alloc0(SramSize))
  e.flash = cast[ptr UncheckedArray[uint8]](alloc0(FlashSize))
  e.first_alarm = -1
  e.next_alarm_nanos = Inf
  e.interrupt_priorities = [0xffffffff'u32, 0, 0, 0]
  e.r[13] = 0xfffffffc'u32
  e.banked_sp = 0xfffffffc'u32
  e.fuzz_alarm = -1
  e.div_divisor = 1
  for i in 0 ..< 30:
    e.gpio_ctrl[i] = 0x1f
    e.gpio_pad[i] = 0b0110110
  for i in 0 ..< 6:
    e.qspi_ctrl[i] = 0x1f
    e.qspi_pad[i] = 0b0110110
  for i in 0 ..< 4:
    e.timer_alarms[i].alarm = e.create_alarm(ak_timer, int32(i))
  init_code_cache(e)
  init_ppb(e)
  # RP2040 constructor: reset() -> core.reset(), pwm.reset(), flash.fill(0xff)
  e.reset_core()
  for i in 0 ..< FlashSize: e.flash[i] = 0xff

proc new_emu*(): EmuRef =
  result = cast[EmuRef](alloc0(sizeof(Emu)))
  init_emu(result[])

proc free_emu*(e: EmuRef) =
  dealloc(e.sram)
  dealloc(e.flash)
  `=destroy`(e[])
  dealloc(e)
