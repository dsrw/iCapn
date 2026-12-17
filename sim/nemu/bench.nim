# Native CPU speed: runs the programs bench_cpu.mjs wrote (build/nemu-bench-progs.json)
# and prints guest instructions per second.
#   build/nemu-bench [Minstr per run, default 100]

import std/[json, os, monotimes, times, strutils, strformat]
import emu

init_decode()
let root = current_source_path().parent_dir.parent_dir.parent_dir
let spec = parse_file(root / "build/nemu-bench-progs.json")
let m = (if param_count() >= 1: parse_float(param_str(1)) else: 100.0) * 1e6
let base = uint32(spec["base"].get_int)
let init_regs = [1'u32, 2, 3, 4, 5, 9, 0x20020000, 0x20020400, 0x40054000, 0xd0000000'u32, base,
                 0x1234, 0xabcd, 0x20030000, 0x10000001, base]

echo "M guest instructions / s   nim-native"
let only = (if param_count() >= 2: param_str(2) else: "")
for name, prog in spec["programs"].pairs:
  if only.len > 0 and name != only: continue
  let e = new_emu()
  var i = int(base - FLASH_START)
  for b in prog.elems:
    e.flash[i] = uint8(b.get_int)
    inc i
  e.cpu.r = init_regs
  var n = 0.0
  let t0 = get_mono_time()
  while n < m:
    if e.cpu.waiting:
      e[].clock_tick(1000)
      n += 1
    else:
      n += float64(e[].execute_batch(100_000, 8, Inf))
  let secs = (get_mono_time() - t0).in_nanoseconds.float64 / 1e9
  echo &"{name:<12}{n / secs / 1e6:>10.0f}"
  free_emu(e)
