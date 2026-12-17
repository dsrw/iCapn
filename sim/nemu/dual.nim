# The second core. Off by default, and while off nothing here runs and the
# emulator is upstream rp2040js's, single-core. `set_dual` turns it on (before
# the firmware runs): core1 then starts in the bootrom, as on silicon, and
# waits there for core0 to launch it over the inter-core FIFOs.
#
# What is per core: the CPU state (`Cpu`: registers, exceptions, NVIC, SCB,
# SysTick registers, the SIO divider), a SysTick counter, CPUID and each
# core's receive FIFO with its IRQ (SIO_IRQ_PROC0/1, core-local). Shared, as
# on silicon: memory, the peripherals, GPIO, the spinlocks, the clock. A
# peripheral's interrupt line goes to both NVICs; SEV signals both cores.
#
# The core running now is in `e.cpu`; the other waits in `e.other`, and
# `swap_core` trades them. While both cores have work they take turns in
# lockstep windows of `quantum_ns` of emulated time, aligned to multiples of
# it: core0 runs to the end of a window (and drives the clock: alarms fire on
# its turn), then core1 runs through the same window from where it was. So a
# core sees what the other did up to one window late. While one core is
# parked (WFI/WFE) and nothing could wake it, the other runs alone and drives
# the clock, as single-core, until it does something that could (an event or
# an interrupt for the parked core: `yield_now`) or parks too; when both are
# parked the clock skips to the next alarm. All of it is deterministic: the
# same inputs at the same emulated times give the same results.

const
  LONG_RUN_NS = 2_000_000.0         # run_steps: a run this long between parks is real work
  SIO_IRQ_PROC0 = 15                # SIO_IRQ_PROC0; core1's is the next
  DEFAULT_QUANTUM_CYCLES* = 1000

proc execute_batch*(e: var Emu, max_n: int, cycle_nanos: float64, stop_nanos: float64): int

# Trade the running core for the other, with its own time.
proc swap_core(e: var Emu) {.noinline.} =
  e.cpu.local_ns = e.nanos
  swap(e.cpu, e.other)
  e.core = 1 - e.core
  e.nanos = e.cpu.local_ns

# A core straight out of reset, in the bootrom (its vector table at 0).
proc reset_cpu(e: var Emu, c: var Cpu) {.noinline.} =
  c = Cpu()
  c.interrupt_priorities = [0xffffffff'u32, 0, 0, 0]
  c.banked_sp = 0xfffffffc'u32
  c.div_divisor = 1
  c.systick_reload = 0xffffff
  c.r[13] = e.bootrom[0] and not 3'u32
  c.r[15] = e.bootrom[1] and not 1'u32
  c.local_ns = e.nanos

# ---- the FIFOs ----

proc fifo_irq(e: var Emu, k: int32) {.noinline.} =
  let f = addr e.fifo[k]
  e.set_core_interrupt(k, SIO_IRQ_PROC0 + k, f.used > 0 or f.wof or f.roe)

# SIO registers only a second core has (CPUID is periph_sio's), for the
# running core: FIFO_ST (0x050) and FIFO_RD (0x058).
proc sio_dual_read(e: var Emu, offset: uint32): uint32 {.noinline.} =
  let k = e.core
  let f = addr e.fifo[k]
  if offset != 0x050 and offset != 0x058: return 0xffffffff'u32
  if offset == 0x050:
    return (if f.used > 0: 1'u32 else: 0) or (if e.fifo[1 - k].used < 8: 2'u32 else: 0) or
      (if f.wof: 4'u32 else: 0) or (if f.roe: 8'u32 else: 0)
  if f.used == 0:
    f.roe = true
    result = 0
  else:
    result = f.buf[f.start]
    f.start = (f.start + 1) and 7
    dec f.used
  e.fifo_irq(k)

# FIFO_ST (write: clears the sticky flags) and FIFO_WR (0x054: to the other core).
proc sio_fifo_write(e: var Emu, offset: uint32, value: uint32) {.noinline.} =
  let k = e.core
  if offset != 0x050 and offset != 0x054: return
  if offset == 0x050:
    if (value and 4) != 0: e.fifo[k].wof = false
    if (value and 8) != 0: e.fifo[k].roe = false
    e.fifo_irq(k)
    return
  let t = addr e.fifo[1 - k]
  if t.used >= 8:
    e.fifo[k].wof = true
    e.fifo_irq(k)
    return
  t.buf[(t.start + t.used) and 7] = value
  inc t.used
  e.fifo_irq(1 - k)

# SEV: an event for both cores (the one that ran it too).
proc sev(e: var Emu) {.noinline.} =
  e.cpu.event_registered = true
  e.other.event_registered = true
  if e.other.waiting and e.other.wfe:
    e.yield_now = true            # it wakes: hand over (run_alone)
    e.exit_block = true

# ---- core1's reset (the PSM) ----

proc core1_power(e: var Emu, off: bool) {.noinline.} =
  e.core1_off = off
  if not off:
    let c = e.cpu_of(1)
    e.reset_cpu(c[])
    let t = addr e.systick1
    t32_set_enable(e, t, false)
    t32_set(e, t, float64(0xffffff))

# Turn the second core on (before the firmware runs; once the bootrom is
# loaded). `quantum_cycles`: the length of a turn, in core clock cycles.
proc set_dual*(e: var Emu, on: bool, quantum_cycles = DEFAULT_QUANTUM_CYCLES, cycle_nanos = 8.0) {.noinline.} =
  e.quantum_ns = float64(max(quantum_cycles, 1)) * cycle_nanos
  if on == e.dual: return
  e.dual = on
  e.core_instrs = [0.0, 0.0]
  e.turn = 0
  if not on: return
  e.reset_cpu(e.other)
  e.other.local_ns = e.nanos
  e.swap_core()                       # core1's SysTick, made with core1 running
  e.systick1_pal = e.init_systick(addr e.systick1, 1)
  t32_set_frequency(e, addr e.systick1, e.clk_sys)
  e.swap_core()

# ---- running ----

# The running core is parked: does something wake it now? (An event for WFE;
# an interrupt it takes, as upstream's setInterrupt would have.)
proc wake_check(e: var Emu) =
  if not e.cpu.waiting: return
  if e.cpu.wfe and e.cpu.event_registered:
    e.cpu.event_registered = false
    e.cpu.waiting = false
  elif e.cpu.interrupts_updated:
    if e.check_for_interrupts(): e.cpu.waiting = false

# The core not running has nothing to do until something wakes it.
proc other_parked(e: var Emu): bool =
  let c = addr e.other
  (e.core == 0 and e.core1_off) or
    (c.waiting and not ((c.wfe and c.event_registered) or c.interrupts_updated))

template note_running(e: var Emu) =
  if not e.running:
    e.running = true
    e.run_start_ns = e.nanos

template note_parked(e: var Emu) =
  if e.running:
    e.running = false
    e.ever_parked = true
    if e.nanos - e.run_start_ns > LONG_RUN_NS: e.last_busy_ns = e.nanos

# Run the core in `cpu` alone (the other is parked) until `stop` or until it
# parks. If it does something that could wake the other (`yield_now`), it
# finishes the window it's in (as in lockstep) and returns when that was, the
# other core's time from then on; else -1.
proc run_alone(e: var Emu, left: var int, stop0, cycle_nanos: float64): float64 =
  result = -1
  var stop = stop0
  e.yield_now = false
  while left > 0 and e.nanos < stop and not e.cpu.waiting:
    if e.lcd_n >= LOG_HIGH or e.led_n >= LOG_HIGH: break
    e.note_running()
    let n = e.execute_batch(left, cycle_nanos, stop)
    left -= n
    e.instrs += float64(n)
    e.core_instrs[e.core] += float64(n)
    if e.yield_now:
      e.yield_now = false
      if result < 0:
        result = e.nanos
        stop = min(stop, (floor(e.nanos / e.quantum_ns) + 1) * e.quantum_ns)

# run_steps (exec.nim) with two cores: `left` steps (an instruction, or one
# fast-forward of a parked core) until `until_ns`. Core0 is in `cpu` on entry
# and on return, so the host reads core0's registers and the clock.
proc run_steps_dual(e: var Emu, left0: int, until_ns, enc_ns, cycle_nanos: float64): int {.noinline.} =
  var left = left0
  let stop = min(until_ns, enc_ns)
  while left > 0:
    if e.reset_pending: e.warm_reset()       # (core0's in `cpu` here)
    if e.lcd_n >= LOG_HIGH or e.led_n >= LOG_HIGH: break
    if e.turn == 1:
      # core1's part of a lockstep window: through it, from where it was
      if e.core1_off:
        e.turn = 0
        continue
      e.swap_core()
      e.wake_check()
      while left > 0 and e.nanos < e.win_end and not e.cpu.waiting:
        if e.lcd_n >= LOG_HIGH or e.led_n >= LOG_HIGH: break
        e.note_running()
        e.yield_now = false             # (only run_alone stops for it)
        let n = e.execute_batch(left, cycle_nanos, e.win_end)
        left -= n
        e.instrs += float64(n)
        e.core_instrs[1] += float64(n)
      if e.cpu.waiting and e.nanos < e.win_end: e.nanos = e.win_end
      let done = e.nanos >= e.win_end
      e.swap_core()
      if done: e.turn = 0
      continue
    if e.nanos >= stop: break
    e.wake_check()
    if e.other_parked():
      if e.cpu.waiting:
        # both parked: on to the next alarm, as single-core
        e.note_parked()
        let na = e.nanos_to_next_alarm()
        var dt = if na > 0 and na != Inf: na else: 1000.0
        if e.nanos + dt > until_ns: dt = max(1.0, until_ns - e.nanos)
        e.clock_tick(dt)
        dec left
        e.instrs += 1
        e.other.local_ns = e.nanos              # core1 sleeps along
      else:
        # core0 alone; core1 sleeps along, to when it was woken
        let woke = e.run_alone(left, stop, cycle_nanos)
        e.other.local_ns = if woke >= 0: woke else: e.nanos
      continue
    if e.cpu.waiting:
      # core1 alone, while core0 sleeps; it picks up from core0's time
      let t0 = e.nanos
      e.swap_core()
      e.nanos = max(e.nanos, t0)
      e.wake_check()
      var woke = -1.0
      if not e.cpu.waiting: woke = e.run_alone(left, stop, cycle_nanos)
      let t1 = e.nanos
      e.swap_core()
      # core0 slept along, to when it was woken
      e.nanos = max(e.nanos, if woke >= 0: woke else: t1)
      continue
    # both have work: core0's part of a lockstep window, the clock with it
    let win_end = (floor(e.nanos / e.quantum_ns) + 1) * e.quantum_ns
    e.note_running()
    e.yield_now = false
    let n = e.execute_batch(left, cycle_nanos, min(win_end, stop))
    left -= n
    e.instrs += float64(n)
    e.core_instrs[0] += float64(n)
    if e.cpu.waiting and e.nanos < win_end:
      # parked: it sleeps out the window, alarms firing (one may wake it)
      let na = e.nanos_to_next_alarm()
      var dt = min(win_end, stop) - e.nanos
      if na > 0 and na < dt: dt = na
      if dt > 0:
        e.clock_tick(dt)
        dec left
        e.instrs += 1
    if e.nanos >= win_end:
      e.turn = 1
      e.win_end = win_end
  left
