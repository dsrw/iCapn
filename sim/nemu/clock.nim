# The simulation clock (clock/simulation-clock.ts): emulated nanoseconds and a
# sorted list of alarms. Alarms live in `e.alarms`, linked by index; what an
# alarm does is `fire_alarm`'s case on its kind (no closures). A new alarm due
# at the same time as others goes before them, as upstream's does.

proc create_alarm(e: var Emu, kind: AlarmKind, arg: int32): int32 =
  e.alarms.add Alarm(next: -1, kind: kind, arg: arg)
  int32(e.alarms.len - 1)

proc update_next_alarm(e: var Emu) {.inline.} =
  e.next_alarm_nanos = if e.first_alarm >= 0: e.alarms[e.first_alarm].nanos else: Inf

proc unlink_alarm(e: var Emu, a: int32) =
  var item = e.first_alarm
  var last = -1'i32
  while item >= 0:
    if item == a:
      if last >= 0: e.alarms[last].next = e.alarms[item].next
      else:
        e.first_alarm = e.alarms[item].next
        e.update_next_alarm()
      return
    last = item
    item = e.alarms[item].next

proc link_alarm(e: var Emu, delta: float64, a: int32) =
  let at = e.nanos + delta
  e.alarms[a].nanos = at
  var item = e.first_alarm
  var last = -1'i32
  while item >= 0 and e.alarms[item].nanos < at:
    last = item
    item = e.alarms[item].next
  if last >= 0:
    e.alarms[last].next = a
  else:
    e.first_alarm = a
  e.alarms[a].next = item
  e.alarms[a].scheduled = true
  e.update_next_alarm()

proc cancel_alarm(e: var Emu, a: int32) =
  e.unlink_alarm(a)
  e.alarms[a].scheduled = false

proc schedule_alarm(e: var Emu, a: int32, delta: float64) =
  if e.alarms[a].scheduled: e.cancel_alarm(a)
  e.link_alarm(delta, a)

proc clock_tick*(e: var Emu, delta: float64) =
  let target = e.nanos + delta
  var a = e.first_alarm
  while a >= 0 and e.alarms[a].nanos <= target:
    e.first_alarm = e.alarms[a].next
    e.update_next_alarm()
    e.nanos = e.alarms[a].nanos
    e.fire_alarm(a)
    a = e.first_alarm
  e.nanos = target

proc nanos_to_next_alarm*(e: Emu): float64 =
  if e.first_alarm >= 0: e.alarms[e.first_alarm].nanos - e.nanos else: 0.0
