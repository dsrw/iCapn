# The C ABI of the emulator: what the wasm module exports (and a native build
# links against). Every function takes the emulator as a pointer; memory and
# state are read through pointers into the module's linear memory.

import emu

when defined(wasm):
  {.pragma: api, exportc, codegenDecl: "__attribute__((used, export_name(\"$2\"))) $1 $2$3".}
else:
  {.pragma: api, exportc, cdecl.}

proc NimMain() {.importc.}

var initialized = false

proc nemu_init*() {.api.} =
  if not initialized:
    initialized = true
    when defined(wasm): NimMain()
    init_decode()

proc nemu_new*(): EmuRef {.api.} =
  nemu_init()
  new_emu()

proc nemu_free*(e: EmuRef) {.api.} = free_emu(e)

proc nemu_sram*(e: EmuRef): pointer {.api.} = e.sram
proc nemu_flash*(e: EmuRef): pointer {.api.} = e.flash
proc nemu_bootrom*(e: EmuRef): pointer {.api.} = addr e.bootrom[0]
proc nemu_regs*(e: EmuRef): pointer {.api.} = addr e.r[0]

proc nemu_nanos*(e: EmuRef): float64 {.api.} = e.nanos
proc nemu_cycles*(e: EmuRef): float64 {.api.} = float64(e.cycles)
proc nemu_waiting*(e: EmuRef): int32 {.api.} = int32(e.waiting)
proc nemu_nanos_to_next_alarm*(e: EmuRef): float64 {.api.} = e[].nanos_to_next_alarm()
proc nemu_tick*(e: EmuRef, delta: float64) {.api.} = e[].clock_tick(delta)

# NZCV in bits 31..28, then PM, SPSEL, handler mode, waiting (bits 0..3)
proc nemu_flags*(e: EmuRef): uint32 {.api.} =
  e[].apsr() or (if e.pm: 1'u32 else: 0) or (e.spsel shl 1) or
    (if e.handler_mode: 4'u32 else: 0) or (if e.waiting: 8'u32 else: 0)
proc nemu_ipsr*(e: EmuRef): uint32 {.api.} = e.ipsr
proc nemu_pending_interrupts*(e: EmuRef): uint32 {.api.} = e.pending_interrupts
proc nemu_banked_sp*(e: EmuRef): uint32 {.api.} = e.banked_sp

proc nemu_set_vtor*(e: EmuRef, v: uint32) {.api.} = e.vtor = v
proc nemu_set_enabled_interrupts*(e: EmuRef, v: uint32) {.api.} = e.enabled_interrupts = v
proc nemu_set_interrupt*(e: EmuRef, irq: int32, value: int32) {.api.} =
  e[].set_interrupt(int(irq), value != 0)

proc nemu_execute_batch*(e: EmuRef, max_n: int32, cycle_nanos: float64, stop_nanos: float64): int32 {.api.} =
  int32(e[].execute_batch(int(max_n), cycle_nanos, stop_nanos))

proc nemu_start_fuzz_alarm*(e: EmuRef) {.api.} = e[].start_fuzz_alarm()
