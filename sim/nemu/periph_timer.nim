# TIMER (peripherals/timer.ts): the 64-bit microsecond counter, read straight
# off the clock, and four alarms.

proc timer_int_status(e: Emu): uint32 =
  (e.timer_int_raw and e.timer_int_enable) or e.timer_int_force

proc timer_check_interrupts(e: var Emu) =
  let s = e.timer_int_status()
  for i in 0 ..< 4:
    e.set_interrupt(i, (s and (1'u32 shl i)) != 0)

proc timer_disarm(e: var Emu, i: int) =
  e.cancel_alarm(e.timer_alarms[i].alarm)
  e.timer_alarms[i].armed = false

proc timer_fire(e: var Emu, i: int) =
  e.timer_disarm(i)
  e.timer_int_raw = e.timer_int_raw or (1'u32 shl i)
  e.timer_check_interrupts()

proc timer_read(e: var Emu, offset: uint32): uint32 =
  let time = e.nanos / 1000
  case offset
  of 0x08: e.timer_latched_high
  of 0x0c:
    e.timer_latched_high = to_u32(floor(time / 4294967296.0))
    to_u32(time)
  of 0x24: to_u32(floor(time / 4294967296.0))
  of 0x28: to_u32(time)
  of 0x10, 0x14, 0x18, 0x1c: e.timer_alarms[(offset - 0x10) div 4].target_micros
  of 0x30: (if e.timer_paused: 1'u32 else: 0'u32)
  of 0x34: e.timer_int_raw
  of 0x38: e.timer_int_enable
  of 0x3c: e.timer_int_force
  of 0x40: e.timer_int_status()
  of 0x20:
    var r = 0'u32
    for i in 0 ..< 4:
      if e.timer_alarms[i].armed: r = r or (1'u32 shl i)
    r
  else: 0xffffffff'u32

proc timer_write(e: var Emu, offset: uint32, value: uint32) =
  case offset
  of 0x10, 0x14, 0x18, 0x1c:
    let i = int((offset - 0x10) div 4)
    let delta_micros = to_u32(float64(value) - e.nanos / 1000)
    e.timer_alarms[i].armed = true
    e.timer_alarms[i].target_micros = value
    e.schedule_alarm(e.timer_alarms[i].alarm, float64(delta_micros) * 1000)
  of 0x20:
    for i in 0 ..< 4:
      if (e.raw_write[PE_TIMER] and (1'u32 shl i)) != 0: e.timer_disarm(i)
  of 0x30:
    e.timer_paused = (value and 1) != 0
  of 0x34:
    e.timer_int_raw = e.timer_int_raw and not e.raw_write[PE_TIMER]
    e.timer_check_interrupts()
  of 0x38:
    e.timer_int_enable = value and 0xf
    e.timer_check_interrupts()
  of 0x3c:
    e.timer_int_force = value and 0xf
    e.timer_check_interrupts()
  else: discard
