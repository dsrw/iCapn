# sim/emu_bench.mjs, natively: the same session in emulated time, the same
# trace and hashes, so a native build can be checked against rp2040js too.
#   build/nemu-emu-bench [--uf2 path] [--dual [quantum cycles]]   (sim/nemu/build.sh native)

import std/[os, monotimes, times, strutils, strformat]
import emu, pedal

let here = current_source_path().parent_dir
var uf2 = here / ".." / "icaptain-sim.uf2"
var dual = get_env("ICAP_SIM_DUAL") == "1"
var quantum = 0
let args = command_line_params()
for i, a in args:
  if a == "--uf2" and i + 1 < args.len: uf2 = args[i + 1]
  if a == "--dual":
    dual = true
    if i + 1 < args.len and args[i + 1][0] in Digits: quantum = parse_int(args[i + 1])
  if a == "--single": dual = false

var p: Pedal
init_pedal(p, read_file(uf2), here / ".." / "vendor" / "bootrom.mjs", dual, quantum)
var trace = init_fnv()
p.trace = addr trace

proc phase(name: string, body: proc ()) =
  let n0 = p.nanos
  let i0 = p.instrs
  let t0 = get_mono_time()
  body()
  let wall_ms = float64((get_mono_time() - t0).in_nanoseconds) / 1e6
  let midi = p.take_midi()
  for b in midi: trace.byte(b)
  for b in p.lcd.fb: trace.byte(b)
  for c in p.leds: trace.word(c)
  trace.num(p.instrs)
  trace.num(p.nanos)
  for r in p.e.cpu.r: trace.word(r)
  let emu_ms = (p.nanos - n0) / 1e6
  let n = p.instrs - i0
  echo &"{name:<5} wall {wall_ms:8.1f} ms  emu {emu_ms:8.1f} ms  {n / 1e6:6.1f} M instr  " &
    &"{n / wall_ms / 1e3:6.1f} MIPS  {emu_ms / wall_ms:7.3f}x realtime  midi {midi.len}  hash {trace.hex}"
  trace = init_fnv()

proc tap(i: int) =
  p.switch_down(i)
  p.switch_up(i)
  p.run_ms(400)

proc turn(d, n: int) =
  p.encoder_turn(d, n)
  p.run_ms(400)

proc busy() =
  p.run_ms(300)
  tap(0); tap(1); tap(4); tap(5)
  turn(1, 3); turn(-1, 2)
  p.hold_encoder(1600); p.run_ms(2500)
  turn(1, 2); turn(1, 1)
  p.encoder_down(); p.encoder_up(); p.run_ms(600)
  turn(1, 2)
  p.hold_encoder(1600); p.run_ms(2500)
  p.hold_encoder(1600); p.run_ms(2500)
  tap(2); tap(7); tap(9)
  p.switch_down(3); p.run_ms(1200); p.switch_up(3); p.run_ms(400)

phase("boot", proc () =
  p.run_for(stop = proc (p: var Pedal): bool = p.lcd.pixels_written >= LCD_W * LCD_H * 3 div 2))
phase("busy", busy)
phase("idle", proc () = p.run_ms(10_000))
phase("busy2", busy)
if dual:
  echo &"dual-core: core0 {p.e.core_instrs[0] / 1e6:.1f} M instr, core1 {p.e.core_instrs[1] / 1e6:.1f} M instr"
if p.e.unsupported != 0: echo "nemu: reached unported behaviour, flags ", p.e.unsupported
when defined(nemu_stats):
  echo "blocks ", nemu_stats[0], " instrs ", nemu_stats[1], " careful ", nemu_stats[2],
    " exits ", nemu_stats[3], " early ", nemu_stats[4], " link misses ", nemu_stats[5], " entries ", nemu_stats[6]
