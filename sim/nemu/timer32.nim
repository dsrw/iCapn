# Timer32 and Timer32PeriodicAlarm (utils/timer32.ts): a counter computed from
# the clock, and periodic alarms that fire when it reaches a target.
# All in float64, as upstream computes it.

proc js_round*(x: float64): float64 =
  let f = floor(x)
  if x - f >= 0.5: f + 1.0 else: f

proc t32_init(t: ptr Timer32, freq: float64) =
  t.top_value = 4294967295.0
  t.prescaler_value = 1.0
  t.mode = TM_INCREMENT
  t.enabled = true
  t.base_freq = freq

proc t32_raw_counter(e: var Emu, t: ptr Timer32): float64 =
  if t.base_freq == 0 or t.prescaler_value == 0 or not t.enabled:
    return t.base_value
  let zigzag = t.mode == TM_ZIGZAG
  let ticks = ((e.nanos - t.base_nanos) / 1e9) * (t.base_freq / t.prescaler_value)
  let top_modulo = if zigzag: t.top_value * 2 else: t.top_value + 1
  let delta = if t.mode == TM_DECREMENT: top_modulo - (ticks mod top_modulo) else: ticks
  result = js_round(t.base_value + delta)
  if t.top_value != 4294967295.0:
    result = result mod top_modulo

proc t32_counter(e: var Emu, t: ptr Timer32): uint32 =
  var v = t32_raw_counter(e, t)
  if t.mode == TM_ZIGZAG and v > t.top_value:
    v = t.top_value * 2 - v
  to_u32(v)

proc t32_to_nanos(t: ptr Timer32, cycles: float64): float64 =
  (cycles * 1e9) / (t.base_freq / t.prescaler_value)

proc t32_advance(e: var Emu, t: ptr Timer32, delta: float64)

proc pa_schedule(e: var Emu, p: int32) =
  let pa = addr e.pals[p]
  let t = pa.timer
  let top = t.top_value
  let raw = t32_raw_counter(e, t)
  let target = pa.target
  var cycle_delta = target - raw
  if t.mode == TM_ZIGZAG and cycle_delta < 0:
    if cycle_delta < -top: cycle_delta += 2 * top
    else: cycle_delta = top * 2 - target - raw
  if top != 4294967295.0:
    if cycle_delta <= 0: cycle_delta += top + 1
    if target > top: return
  if t.mode == TM_DECREMENT:
    cycle_delta = top + 1 - cycle_delta
  let cycles = float64(to_u32(cycle_delta))
  e.schedule_alarm(pa.clock_alarm, t32_to_nanos(t, cycles))

# Timer32.updated(): every periodic alarm on the timer reschedules.
proc t32_updated(e: var Emu, t: ptr Timer32) =
  for k in 0 ..< int(t.n_listeners):
    let p = t.listeners[k]
    e.cancel_alarm(e.pals[p].clock_alarm)
    if e.pals[p].enabled and t.enabled:
      pa_schedule(e, p)

# new Timer32PeriodicAlarm(timer, callback)
proc pa_create(e: var Emu, t: ptr Timer32, kind: PalKind, arg: int32): int32 =
  let p = int32(e.n_pals)
  inc e.n_pals
  e.pals[p] = PAlarm(timer: t, kind: kind, arg: arg)
  e.pals[p].clock_alarm = e.create_alarm(AK_PERIODIC, p)
  t.listeners[t.n_listeners] = p
  inc t.n_listeners
  p

proc pa_set_enable(e: var Emu, p: int32, value: bool) =
  if value != e.pals[p].enabled:
    e.pals[p].enabled = value
    if value and e.pals[p].timer.enabled: pa_schedule(e, p)
    else: e.cancel_alarm(e.pals[p].clock_alarm)

proc pa_set_target(e: var Emu, p: int32, value: float64) =
  if value == e.pals[p].target: return
  e.pals[p].target = value
  if e.pals[p].enabled and e.pals[p].timer.enabled:
    e.cancel_alarm(e.pals[p].clock_alarm)
    pa_schedule(e, p)

proc t32_reset(e: var Emu, t: ptr Timer32) =
  t.base_nanos = e.nanos
  t.base_value = 0
  t32_updated(e, t)

proc t32_set(e: var Emu, t: ptr Timer32, value: float64, zigzag_down = false) =
  t.base_value = if zigzag_down: t.top_value * 2 - value else: value
  t.base_nanos = e.nanos
  t32_updated(e, t)

proc t32_advance(e: var Emu, t: ptr Timer32, delta: float64) =
  t.base_value += delta
  if t.top_value != 4294967295.0:
    let m = if t.mode == TM_ZIGZAG: t.top_value * 2 else: t.top_value + 1
    t.base_value = ((t.base_value mod m) + m) mod m
  t32_updated(e, t)

proc t32_set_top(e: var Emu, t: ptr Timer32, value: float64) =
  let counter = float64(t32_counter(e, t))
  t.top_value = value
  t32_set(e, t, if counter <= t.top_value: counter else: 0.0)

proc t32_set_frequency(e: var Emu, t: ptr Timer32, value: float64) =
  t.base_value = float64(t32_counter(e, t))
  t.base_nanos = e.nanos
  t.base_freq = value
  t32_updated(e, t)

proc t32_set_prescaler(e: var Emu, t: ptr Timer32, value: float64) =
  t.base_value = float64(t32_counter(e, t))
  t.base_nanos = e.nanos
  t.enabled = t.prescaler_value != 0
  t.prescaler_value = value
  t32_updated(e, t)

proc t32_set_enable(e: var Emu, t: ptr Timer32, value: bool) =
  if value != t.enabled:
    if value: t.base_nanos = e.nanos
    else: t.base_value = float64(t32_counter(e, t))
    t.enabled = value
    t32_updated(e, t)

proc t32_set_mode(e: var Emu, t: ptr Timer32, value: Timer32Mode) =
  if t.mode != value:
    let counter = float64(t32_counter(e, t))
    t.mode = value
    t32_set(e, t, counter)

proc pa_callback(e: var Emu, p: int32)

# Timer32PeriodicAlarm.handleAlarm
proc pa_fired(e: var Emu, p: int32) =
  e.pa_callback(p)
  if e.pals[p].enabled and e.pals[p].timer.enabled:
    pa_schedule(e, p)
