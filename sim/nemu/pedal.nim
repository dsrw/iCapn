# The iCap'n pedal on the Nim emulator, natively: what sim/core.mjs (IcapCore)
# and sim/st7789.mjs do around the emulator, ported to Nim with the same
# timing, so a native run matches the JS one step for step. Used by
# emu_bench.nim; a start on host-side tests that drive the firmware.

import std/[math, strutils]
import emu, lcd
export lcd

const
  SWITCH_PINS* = [1, 25, 24, 23, 20, 9, 10, 11, 18, 19]
  ENC_A = 2
  ENC_B = 3
  ENC_PUSH = 0
  ENC_GRAY = [3, 1, 0, 2]
  ENC_PHASE_NS = 300_000.0
  MIN_PRESS_NS = 30_000_000.0
  CYC_NS = 8.0
  SIM_MARK_OFFSET = 0x1F7000

type
  # FNV-1a, as emu_bench.mjs folds its trace
  Fnv* = object
    h*: uint32
  Pending = object
    at: float64
    pin: int
  Pedal* = object
    e*: EmuRef
    lcd*: Lcd
    leds*: array[10, uint32]
    led_buf: seq[uint32]
    trace*: ptr Fnv                   # when set, every display byte and LED word
    pending: seq[Pending]
    enc_queue: seq[int]
    enc_next_ns: float64
    enc_pos: int
    down_ns: array[30, float64]
    last_input_ns*: float64
    midi_at: int
    midi_read: uint32

proc init_fnv*(): Fnv = Fnv(h: 2166136261'u32)
proc byte*(f: var Fnv, b: uint32) = f.h = (f.h xor (b and 0xff)) * 16777619'u32
proc word*(f: var Fnv, w: uint32) =
  for i in 0 ..< 4: f.byte(w shr (i * 8))
proc num*(f: var Fnv, n: float64) =
  f.word(to_u32(n mod 4294967296.0))
  f.word(to_u32(floor(n / 4294967296.0)))
proc hex*(f: Fnv): string = to_hex(f.h).to_lower_ascii

# ---- loading ----

proc load_bootrom*(e: EmuRef, path: string) =
  ## sim/vendor/bootrom.mjs: the B1 bootrom as a list of hex words
  let src = read_file(path)
  var i = 0
  var n = 0
  while n < BOOTROM_WORDS:
    let k = src.find("0x", i)
    if k < 0: break
    var j = k + 2
    while j < src.len and src[j] in HexDigits: inc j
    e.bootrom[n] = uint32(parse_hex_int(src[k + 2 ..< j]))
    inc n
    i = j

proc load_uf2*(e: EmuRef, bytes: string) =
  template u32(o: int): uint32 =
    uint32(bytes[o].uint8) or (uint32(bytes[o + 1].uint8) shl 8) or
      (uint32(bytes[o + 2].uint8) shl 16) or (uint32(bytes[o + 3].uint8) shl 24)
  var o = 0
  while o + 512 <= bytes.len:
    if u32(o) == 0x0a324655'u32 and u32(o + 4) == 0x9e5d5157'u32:
      let address = u32(o + 12)
      let size = int(u32(o + 16))
      for k in 0 ..< size:
        e.flash[int(address - FLASH_START) + k] = uint8(bytes[o + 32 + k])
    o += 512
  # the simulator's tag (pedal-core.mjs uf2ToFlash)
  for i, c in "ICAPSIM1": e.flash[SIM_MARK_OFFSET + i] = uint8(ord(c))

# ---- the pedal ----

proc mv_to_raw(mv: float64): uint32 =
  uint32(max(0.0, min(4095.0, js_round(mv * 4095 / 3300))))

proc set_pin(p: var Pedal, pin: int, v: bool) = p.e[].gpio_set_input(pin, v)

proc init_pedal*(p: var Pedal, uf2: string, bootrom_path: string, dual = false, quantum_cycles = 0) =
  init_decode()
  p.e = new_emu()
  load_bootrom(p.e, bootrom_path)
  p.e[].reset_core()
  p.e[].reset_pwm()
  if dual:
    p.e[].set_dual(true, if quantum_cycles > 0: quantum_cycles else: DEFAULT_QUANTUM_CYCLES)
  load_uf2(p.e, uf2)
  p.e.lcd_dc_pin = 12
  init_lcd(p.lcd)
  p.midi_at = -1
  for pin in SWITCH_PINS: p.set_pin(pin, true)
  p.set_pin(ENC_A, true)
  p.set_pin(ENC_B, true)
  p.set_pin(ENC_PUSH, true)
  # on USB power with a healthy pack, pedals heel-down
  p.e.adc_values[0] = mv_to_raw(1658)
  p.e.adc_values[3] = mv_to_raw(2600 * 0.345)
  p.e.adc_values[1] = 0
  p.e.adc_values[2] = 0
  p.e.cpu.r[15] = FLASH_START

proc nanos*(p: Pedal): float64 = p.e.nanos
proc instrs*(p: Pedal): float64 = p.e.instrs

proc pio_word(p: var Pedal, w: uint32) =
  p.led_buf.add (w shr 8) and 0xffffff
  if p.led_buf.len >= 30:
    for i in 0 ..< 10: p.leds[i] = p.led_buf[i * 3]
    p.led_buf.set_len(0)

# the logged display bytes and LED words, in time order
proc replay(p: var Pedal) =
  let e = p.e
  var i, j = 0
  let nl = int(e.lcd_n)
  let np = int(e.led_n)
  while i < nl or j < np:
    if j >= np or (i < nl and e.lcd_ns[i] <= e.led_ns[j]):
      let v = uint32(e.lcd_log[i])
      if p.trace != nil:
        p.trace[].byte(if (v and 0x100) != 0: 1 else: 0)
        p.trace[].byte(v)
        p.trace[].num(e.lcd_ns[i])
      p.lcd.push((v and 0x100) != 0, int(v and 0xff))
      inc i
    else:
      if p.trace != nil:
        p.trace[].word(e.led_log[j])
        p.trace[].num(e.led_ns[j])
      p.pio_word(e.led_log[j])
      inc j
  e.lcd_n = 0
  e.led_n = 0
  e.uart_n = 0

proc enc_edge(p: var Pedal) =
  let s = p.enc_queue[0]
  p.enc_queue.delete(0)
  p.set_pin(ENC_A, (s and 2) != 0)
  p.set_pin(ENC_B, (s and 1) != 0)
  p.enc_next_ns = p.e.nanos + ENC_PHASE_NS
  p.last_input_ns = p.e.nanos

proc run_steps(p: var Pedal, left0: int, until_ns: float64) =
  var left = left0
  while left > 0 and p.e.nanos < until_ns:
    if p.enc_queue.len > 0 and p.e.nanos >= p.enc_next_ns: p.enc_edge()
    let enc = if p.enc_queue.len > 0: p.enc_next_ns else: Inf
    left = p.e[].run_steps(left, until_ns, enc, CYC_NS)
    p.replay()

proc fire_pending(p: var Pedal) =
  let now = p.e.nanos
  var keep: seq[Pending]
  for q in p.pending:
    if now >= q.at:
      p.set_pin(q.pin, true)
      p.last_input_ns = now
    else: keep.add q
  p.pending = keep

proc run_for*(p: var Pedal, until_ns = Inf, stop: proc (p: var Pedal): bool = nil, batch = 20_000) =
  while p.e.nanos < until_ns:
    p.run_steps(batch, until_ns)
    p.fire_pending()
    if stop != nil and stop(p): return

proc run_ms*(p: var Pedal, ms: float64) = p.run_for(p.e.nanos + ms * 1e6)

proc press(p: var Pedal, pin: int) =
  p.set_pin(pin, false)
  p.down_ns[pin] = p.e.nanos
  p.last_input_ns = p.e.nanos

proc release(p: var Pedal, pin: int) =
  let at = p.down_ns[pin] + MIN_PRESS_NS
  if p.e.nanos >= at:
    p.set_pin(pin, true)
    p.last_input_ns = p.e.nanos
  else:
    p.pending.add Pending(at: at, pin: pin)

proc switch_down*(p: var Pedal, i: int) = p.press(SWITCH_PINS[i])
proc switch_up*(p: var Pedal, i: int) = p.release(SWITCH_PINS[i])
proc encoder_down*(p: var Pedal) = p.press(ENC_PUSH)
proc encoder_up*(p: var Pedal) = p.release(ENC_PUSH)
proc hold_encoder*(p: var Pedal, ms = 1600.0) =
  p.encoder_down()
  p.pending.add Pending(at: p.e.nanos + ms * 1e6, pin: ENC_PUSH)

proc encoder_turn*(p: var Pedal, dir = 1, steps = 1) =
  for s in 0 ..< steps * 2:
    p.enc_pos = (p.enc_pos + (if dir > 0: 1 else: 3)) and 3
    p.enc_queue.add ENC_GRAY[p.enc_pos]

# the MIDI the firmware sent since the last call (its "ICAPMIDI" ring in SRAM)
proc take_midi*(p: var Pedal): seq[uint8] =
  let ram = p.e.sram
  if p.midi_at < 0:
    const TAG = "ICAPMIDI"
    var i = 0
    while i + 8 <= SRAM_SIZE:
      var ok = true
      for k in 0 ..< 8:
        if ram[i + k] != uint8(TAG[k]):
          ok = false
          break
      if ok:
        p.midi_at = i
        break
      i += 4
    if p.midi_at < 0: return
  let h = p.midi_at + 8
  let head = uint32(ram[h]) or (uint32(ram[h + 1]) shl 8) or (uint32(ram[h + 2]) shl 16) or
    (uint32(ram[h + 3]) shl 24)
  if head - p.midi_read > 512: p.midi_read = head - 512
  while p.midi_read < head:
    result.add ram[p.midi_at + 12 + int(p.midi_read mod 512)]
    inc p.midi_read
