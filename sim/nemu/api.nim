# The C ABI of the emulator: what the wasm module exports (and a native build
# links against). Every function takes the emulator as a pointer; memory and
# state are read through pointers into the module's linear memory.

import emu

when defined(wasm):
  {.pragma: api, exportc, codegen_decl: "__attribute__((used, export_name(\"$2\"))) $1 $2$3".}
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
proc nemu_regs*(e: EmuRef): pointer {.api.} = addr e.cpu.r[0]

proc nemu_nanos*(e: EmuRef): float64 {.api.} = e.nanos
proc nemu_cycles*(e: EmuRef): float64 {.api.} = float64(e.cpu.cycles)
proc nemu_waiting*(e: EmuRef): int32 {.api.} = int32(e.cpu.waiting)
proc nemu_nanos_to_next_alarm*(e: EmuRef): float64 {.api.} = e[].nanos_to_next_alarm()
proc nemu_tick*(e: EmuRef, delta: float64) {.api.} = e[].clock_tick(delta)

# NZCV in bits 31..28, then PM, SPSEL, handler mode, waiting (bits 0..3)
proc nemu_flags*(e: EmuRef): uint32 {.api.} =
  e[].apsr() or (if e.cpu.pm: 1'u32 else: 0) or (e.cpu.spsel shl 1) or
    (if e.cpu.handler_mode: 4'u32 else: 0) or (if e.cpu.waiting: 8'u32 else: 0)
proc nemu_ipsr*(e: EmuRef): uint32 {.api.} = e.cpu.ipsr
proc nemu_pending_interrupts*(e: EmuRef): uint32 {.api.} = e.cpu.pending_interrupts
proc nemu_banked_sp*(e: EmuRef): uint32 {.api.} = e.cpu.banked_sp

proc nemu_set_vtor*(e: EmuRef, v: uint32) {.api.} = e.cpu.vtor = v
proc nemu_set_enabled_interrupts*(e: EmuRef, v: uint32) {.api.} = e.cpu.enabled_interrupts = v
proc nemu_set_interrupt*(e: EmuRef, irq: int32, value: int32) {.api.} =
  e[].set_interrupt(int(irq), value != 0)

proc nemu_execute_batch*(e: EmuRef, max_n: int32, cycle_nanos: float64, stop_nanos: float64): int32 {.api.} =
  int32(e[].execute_batch(int(max_n), cycle_nanos, stop_nanos))

proc nemu_start_fuzz_alarm*(e: EmuRef) {.api.} = e[].start_fuzz_alarm()

proc nemu_run_steps*(e: EmuRef, left: int32, until_ns, enc_ns, cycle_nanos: float64): int32 {.api.} =
  int32(e[].run_steps(int(left), until_ns, enc_ns, cycle_nanos))
proc nemu_instrs*(e: EmuRef): float64 {.api.} = e.instrs
proc nemu_set_instrs*(e: EmuRef, v: float64) {.api.} = e.instrs = v
# bit 0 running, bit 1 ever parked
proc nemu_run_state*(e: EmuRef): int32 {.api.} =
  int32(e.running) or (int32(e.ever_parked) shl 1)
proc nemu_run_start_ns*(e: EmuRef): float64 {.api.} = e.run_start_ns
proc nemu_last_busy_ns*(e: EmuRef): float64 {.api.} = e.last_busy_ns
proc nemu_unsupported*(e: EmuRef): uint32 {.api.} = e.unsupported

# inputs
proc nemu_set_input*(e: EmuRef, pin: int32, value: int32) {.api.} =
  if pin >= 0 and pin < 30: e[].gpio_set_input(int(pin), value != 0)
proc nemu_adc_values*(e: EmuRef): pointer {.api.} = addr e.adc_values[0]
proc nemu_set_lcd_dc_pin*(e: EmuRef, pin: int32) {.api.} = e.lcd_dc_pin = pin
# the display decoded in the emulator (the page) instead of logged for the host
proc nemu_set_lcd_direct*(e: EmuRef, on: int32) {.api.} =
  e.lcd_direct = on != 0
  if e.lcd_direct: init_lcd(e.lcd)
proc nemu_lcd_fb*(e: EmuRef): pointer {.api.} = addr e.lcd.fb[0]
proc nemu_lcd_take_dirty*(e: EmuRef): int32 {.api.} =
  result = int32(e.lcd.dirty)
  e.lcd.dirty = false
proc nemu_lcd_pixels_written*(e: EmuRef): float64 {.api.} = float64(e.lcd.pixels_written)
proc nemu_last_spi_ns*(e: EmuRef): float64 {.api.} = e.last_spi_ns

# capture logs: the host reads them, then clears them
proc nemu_lcd_n*(e: EmuRef): int32 {.api.} = e.lcd_n
proc nemu_lcd_log*(e: EmuRef): pointer {.api.} = addr e.lcd_log[0]
proc nemu_lcd_ns*(e: EmuRef): pointer {.api.} = addr e.lcd_ns[0]
proc nemu_led_n*(e: EmuRef): int32 {.api.} = e.led_n
proc nemu_led_log*(e: EmuRef): pointer {.api.} = addr e.led_log[0]
proc nemu_led_ns*(e: EmuRef): pointer {.api.} = addr e.led_ns[0]
proc nemu_uart_n*(e: EmuRef): int32 {.api.} = e.uart_n
proc nemu_uart_log*(e: EmuRef): pointer {.api.} = addr e.uart_log[0]
proc nemu_clear_logs*(e: EmuRef) {.api.} =
  e.lcd_n = 0
  e.led_n = 0
  e.uart_n = 0
proc nemu_log_size*(): int32 {.api.} = LOG_SIZE

# RP2040.reset() (loadBootrom calls it): the core from the vector table, the PWM
proc nemu_reset*(e: EmuRef) {.api.} =
  e[].reset_core()
  e[].reset_pwm()

# Dual-core (dual.nim): on before the firmware runs (once the bootrom is
# loaded); `quantum_cycles` 0 = the default. Off, the emulator is single-core
# as upstream.
proc nemu_set_dual*(e: EmuRef, on: int32, quantum_cycles: int32) {.api.} =
  e[].set_dual(on != 0, if quantum_cycles > 0: int(quantum_cycles) else: DEFAULT_QUANTUM_CYCLES)
proc nemu_dual*(e: EmuRef): int32 {.api.} = int32(e.dual)
# As silicon (emu.nim set_flash_writes): the firmware's flash writes land and
# the watchdog restarts the chip. Off, as upstream (the benches' hashes).
proc nemu_set_flash_writes*(e: EmuRef) {.api.} = e[].set_flash_writes()
# ...and its flash chip says (JEDEC ID) it's 2^log2 bytes (default 21: 2 MB).
proc nemu_set_flash_size*(e: EmuRef, log2: int32) {.api.} = e[].set_flash_size(int(log2))
proc nemu_resets*(e: EmuRef): int32 {.api.} = e.resets
# ...and the flash erases the ROM's done: how many, and the latest (a ring of
# ERASE_LOG_SIZE: each its offset or the log2 of its size, 12 or 16).
proc nemu_erase_n*(e: EmuRef): int32 {.api.} = e.erase_n
proc nemu_erase_log*(e: EmuRef): pointer {.api.} = addr e.erase_log[0]
# instructions each core has run since dual-core was turned on
proc nemu_core_instrs*(e: EmuRef, k: int32): float64 {.api.} = e.core_instrs[k and 1]
# Debugging: which core is in `cpu` now, and the other core's registers.
proc nemu_core*(e: EmuRef): int32 {.api.} = int32(e.core)
proc nemu_other_regs*(e: EmuRef): pointer {.api.} = addr e.other.r[0]
