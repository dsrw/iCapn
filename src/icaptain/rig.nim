## The rig and the pedal (PEDAL-CONNECT.md): which of the config is whose,
## the rig's fingerprint, and the pedal's own settings by number (SYSEX.md).
##
## Pure, and shared: the firmware fingerprints the config it holds, and the
## editor (JS) and the host tools the config a document becomes (`blob_fingerprint`),
## with the same code, so a rig and the config it became agree.
##
## **The rig** is everything in the config but the pedal's own settings:
## the controls (less each jack's calibration), the palette, the advanced
## source, and the rig's part of `system.json` (name, home screen, off brightness, encoder
## use, boot message, the groups' names, the tempo and where it sends clock). **The pedal's
## own** are brightness, show battery, battery charging, the radio, its wireless ID, MIDI
## thru, what USB connects to and calibration.
## The sync bookkeeping (`rig_id`, `rig_version`, `rig_edited`) is neither.

import ./config_io
import ./models/[config, controls]

type
  PedalSetting* = enum
    ## The pedal's own settings, by the number SETTINGS frames use.
    PS_NONE = 0
    PS_BRIGHTNESS = 1          ## 0..100
    PS_MIN_BRIGHTNESS = 2      ## 0..100
    PS_MAX_BRIGHTNESS = 3      ## 0..100
    PS_SHOW_BATTERY = 4        ## 0/1
    PS_BATTERY_CHARGING = 5    ## 0/1
    PS_RADIO_ON = 6            ## 0/1
    PS_RADIO_ID = 7            ## 0..255
    PS_THRU_USB = 8            ## 0/1
    PS_THRU_DIN = 9            ## 0/1
    PS_USB_ROLE = 10           ## 0 computer, 1 gear (from the next power-on)

const PEDAL_SETTINGS* = {PS_BRIGHTNESS .. PS_USB_ROLE}

const CAL_SETTINGS* = 11
  ## SETTINGS 11 + 2j and 12 + 2j: jack j's calibration, its heel and toe readings
  ## (`cal_min`, `cal_max`: the ADC's counts), for each jack the board has (protocol 18).

proc setting_key*(k: PedalSetting): string =
  ## The setting's `system.json` key.
  case k
  of PS_NONE: ""
  of PS_BRIGHTNESS: "brightness"
  of PS_MIN_BRIGHTNESS: "min_brightness"
  of PS_MAX_BRIGHTNESS: "max_brightness"
  of PS_SHOW_BATTERY: "show_battery"
  of PS_BATTERY_CHARGING: "battery_charging"
  of PS_RADIO_ON: "radio_on"
  of PS_RADIO_ID: "radio_id"
  of PS_THRU_USB: "thru_usb"
  of PS_THRU_DIN: "thru_din"
  of PS_USB_ROLE: "usb_role"

proc setting*(s: SystemConfig, k: PedalSetting): int =
  case k
  of PS_NONE: 0
  of PS_BRIGHTNESS: s.brightness
  of PS_MIN_BRIGHTNESS: s.min_brightness
  of PS_MAX_BRIGHTNESS: s.max_brightness
  of PS_SHOW_BATTERY: ord(s.show_battery)
  of PS_BATTERY_CHARGING: ord(s.battery_charging)
  of PS_RADIO_ON: ord(s.radio_on)
  of PS_RADIO_ID: s.radio_id
  of PS_THRU_USB: ord(s.thru_usb)
  of PS_THRU_DIN: ord(s.thru_din)
  of PS_USB_ROLE: ord(s.usb_role)

proc set_setting*(s: var SystemConfig, k: PedalSetting, v: int): bool =
  ## Set one; false (and nothing changed) if `v` is out of its range.
  case k
  of PS_NONE: return false
  of PS_BRIGHTNESS, PS_MIN_BRIGHTNESS, PS_MAX_BRIGHTNESS:
    if v notin 0 .. 100: return false
    case k
    of PS_BRIGHTNESS: s.brightness = v
    of PS_MIN_BRIGHTNESS: s.min_brightness = v
    else: s.max_brightness = v
  of PS_RADIO_ID:
    if v notin 0 .. 255: return false
    s.radio_id = v
  of PS_USB_ROLE:
    if v notin ord(UsbRole.low) .. ord(UsbRole.high): return false
    s.usb_role = UsbRole(v)
  of PS_SHOW_BATTERY, PS_BATTERY_CHARGING, PS_RADIO_ON, PS_THRU_USB, PS_THRU_DIN:
    if v notin 0 .. 1: return false
    let b = v == 1
    case k
    of PS_SHOW_BATTERY: s.show_battery = b
    of PS_BATTERY_CHARGING: s.battery_charging = b
    of PS_RADIO_ON: s.radio_on = b
    of PS_THRU_USB: s.thru_usb = b
    else: s.thru_din = b
  true

proc same_pedal_settings*(a, b: SystemConfig): bool =
  for k in PEDAL_SETTINGS:
    if a.setting(k) != b.setting(k): return false
  true

proc same_calibration*(a, b: Config): bool =
  ## Each jack calibrated the same (the pedal's own, as its settings are).
  if a.expression.len != b.expression.len: return false
  for j in 0 ..< a.expression.len:
    if a.expression[j].cal_min != b.expression[j].cal_min or
       a.expression[j].cal_max != b.expression[j].cal_max: return false
  true

proc keep_sync_fields*(into: var SystemConfig, src: SystemConfig) =
  ## Copy the sync bookkeeping (core0 keeps it, whatever core1 sends).
  into.rig_id = src.rig_id
  into.rig_version = src.rig_version
  into.rig_edited = src.rig_edited

proc keep_pedal_own*(into: var Config, src: Config) =
  ## An uploaded config keeps the pedal's own settings and each jack's
  ## calibration (`src`'s): a rig never resets them.
  for k in PEDAL_SETTINGS: discard into.system.set_setting(k, src.system.setting(k))
  for j in 0 ..< min(into.expression.len, src.expression.len):
    into.expression[j].cal_min = src.expression[j].cal_min
    into.expression[j].cal_max = src.expression[j].cal_max

proc same_rig_system(a, b: SystemConfig): bool =
  a.name == b.name and a.switches == b.switches and a.off_level == b.off_level and a.status == b.status and
    a.log_midi == b.log_midi and a.encoder_use == b.encoder_use and
    a.boot_message == b.boot_message and a.group_names == b.group_names and a.tempo == b.tempo and
    a.clock_usb == b.clock_usb and a.clock_din == b.clock_din and a.clock_air == b.clock_air

proc same_pages*(a, b: Config): bool =
  ## The same pages (by id, in order), and the same switches on each page of
  ## their own: what a page's states are kept by.
  if a.pages.len != b.pages.len or a.switches.len != b.switches.len: return false
  for p in 0 ..< a.pages.len:
    if a.pages[p].id != b.pages[p].id: return false
  for i in 0 ..< a.switches.len:
    if a.switches[i].paged != b.switches[i].paged: return false
  true

proc same_page_records(a, b: Config): bool =
  ## The pages' names and their switches' records (what the blob holds of them).
  if a.pages.len != b.pages.len: return false
  for p in 0 ..< a.pages.len:
    if a.pages[p].id != b.pages[p].id or a.pages[p].name != b.pages[p].name: return false
    if p == 0 or a.pages.len < 2: continue
    for i in 0 ..< max(a.switches.len, b.switches.len):
      let pa = i < a.switches.len and a.switches[i].paged and not a.switches[i].advanced
      let pb = i < b.switches.len and b.switches[i].paged and not b.switches[i].advanced
      if pa != pb: return false
      if pa and (i >= a.pages[p].switches.len or i >= b.pages[p].switches.len or
                 a.pages[p].switches[i] != b.pages[p].switches[i]): return false
  true

proc same_rig*(a, b: Config): bool =
  ## The same rig, whatever the pedal's own settings (cheap: no copies).
  if not same_rig_system(a.system, b.system): return false
  for i in 0 ..< max(a.switches.len, b.switches.len):    # (a board's padding doesn't count)
    let d = default_switch(uint8(i + 1))
    if (if i < a.switches.len: a.switches[i] else: d) != (if i < b.switches.len: b.switches[i] else: d):
      return false
  if not same_page_records(a, b): return false
  if a.encoder != b.encoder or a.push != b.push or
     a.palette != b.palette or not same_source(a, b) or a.learn != b.learn or
     a.expression.len != b.expression.len: return false
  for j in 0 ..< a.expression.len:
    var x = a.expression[j]
    x.cal_min = b.expression[j].cal_min
    x.cal_max = b.expression[j].cal_max
    if x != b.expression[j]: return false
  true

proc rig_part*(c: Config): Config =
  ## Only the rig: the pedal's own settings and the sync bookkeeping zeroed
  ## (not at their defaults: a new default would change every rig's
  ## fingerprint), calibration at its full range, and no trailing default
  ## switches (a pedal pads the list to its board's count).
  result = c
  var sys: SystemConfig
  sys.name = c.system.name
  sys.switches = c.system.switches
  sys.off_level = c.system.off_level
  sys.status = c.system.status
  sys.log_midi = c.system.log_midi
  sys.encoder_use = c.system.encoder_use
  sys.boot_message = c.system.boot_message
  sys.group_names = c.system.group_names
  sys.tempo = c.system.tempo
  sys.clock_usb = c.system.clock_usb
  sys.clock_din = c.system.clock_din
  sys.clock_air = c.system.clock_air
  result.system = sys
  for e in result.expression.mitems:
    e.cal_min = 0
    e.cal_max = JACK_FULL
  while result.switches.len > 0 and
        result.switches[^1] == default_switch(uint8(result.switches.len)):
    result.switches.set_len(result.switches.len - 1)

proc rig_fingerprint*(c: Config): uint32 =
  ## The rig's version: FNV-1a over the rig's part of the config in its binary
  ## form (`config_io`), as the pedal and the editor both make it. (Hashed as
  ## it's made: the blob itself isn't.)
  blob_fnv(rig_part(c))

proc blob_fingerprint*(blob: string, base = default_config()): uint32 =
  ## The fingerprint of the rig a config blob holds, as a pedal starting
  ## from `base` (its board's default config) would compute it.
  var c = base
  load_config_blob(blob, c)
  rig_fingerprint(c)

# --- both sides changed it ---------------------------------------------------------

proc take_edits[T](was, now: T, into: var T) =
  ## What `now` changed from `was`, put into `into` (which has the other
  ## side's changes), field by field; a field both changed keeps `into`'s.
  when T is SharedText:
    if now != was and into == was: into = now
  elif T is object:
    for n1, f_now, f_into in field_pairs(now, into):
      for n2, f_was in field_pairs(was):
        when n1 == n2: take_edits(f_was, f_now, f_into)
  elif T is seq:
    if was.len == now.len and now.len == into.len:
      for i in 0 ..< now.len: take_edits(was[i], now[i], into[i])
    elif now != was and into == was: into = now
  else:
    if now != was and into == was: into = now

proc with_rig_of(own, rig: SystemConfig): SystemConfig =
  ## `own`'s pedal settings and sync bookkeeping, `rig`'s part of the rig.
  result = own
  result.name = rig.name
  result.switches = rig.switches
  result.off_level = rig.off_level
  result.status = rig.status
  result.log_midi = rig.log_midi
  result.encoder_use = rig.encoder_use
  result.boot_message = rig.boot_message
  result.group_names = rig.group_names
  result.tempo = rig.tempo
  result.clock_usb = rig.clock_usb
  result.clock_din = rig.clock_din
  result.clock_air = rig.clock_air

proc merge_rig*(base, mine, theirs: Config): Config =
  ## The rig both sides changed since they last agreed on `base`: the pedal's
  ## (`theirs`) with what the editor changed (`mine`) on top, setting by
  ## setting. A setting both changed is the pedal's: it was being changed
  ## there while the editor's change waited (PEDAL-CONNECT.md, "Both at
  ## once"). Only the rig: the pedal's own settings are `theirs`.
  var b = rig_part(base)
  var m = rig_part(mine)
  result = theirs
  let n = max(b.switches.len, max(m.switches.len, result.switches.len))
  for c in [addr b, addr m, addr result]:
    for i in c[].switches.len ..< n: c[].switches.add default_switch(uint8(i + 1))
  var own = result.system                  # (its own settings, and which rig it is: the pedal's)
  b.system = own.with_rig_of(b.system)
  m.system = own.with_rig_of(m.system)
  for j in 0 ..< min(result.expression.len, min(b.expression.len, m.expression.len)):
    for e in [addr b.expression[j], addr m.expression[j]]:
      e[].cal_min = result.expression[j].cal_min
      e[].cal_max = result.expression[j].cal_max
  take_edits(b, m, result)
