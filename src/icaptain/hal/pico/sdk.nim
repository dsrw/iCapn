## Raw pico-sdk (2.1.1) and TinyUSB bindings for the device build.
##
## Only the surface the firmware uses, declared against the SDK headers. Many of
## these are `static inline` functions or macros in C (`spi1`, `uart0`, `pio0`,
## `__wfi`, `tusb_init`, ...); `importc` with the header works for those too,
## since Nim emits a plain call or name that the C compiler resolves.
##
## Enums are plain Nim enums with the SDK's values (the C side converts):
## arm-none-eabi packs enums into the smallest type (-fshort-enums), so their
## C sizes vary. Other types are kept C-exact: the SDK's `uint` is `cuint`, `uint32_t` is `uint32`
## (which is `unsigned long` on arm-none-eabi, so the two are NOT
## interchangeable in pointer or callback types; GCC 15 rejects the mismatch).

{.push cdecl.}

# --- base / time / sync ------------------------------------------------------

{.push header: "pico/stdlib.h".}
proc stdio_init_all*(): bool {.importc, discardable.}
proc sleep_ms*(ms: uint32) {.importc.}
proc tight_loop_contents*() {.importc.}
proc time_us_64*(): uint64 {.importc.}
proc make_timeout_time_ms*(ms: uint32): uint64 {.importc.}  ## absolute_time_t
proc time_reached*(t: uint64): bool {.importc.}
{.pop.}

type
  RepeatingTimer* {.importc: "repeating_timer_t", header: "pico/time.h".} = object
  RepeatingTimerCallback* = proc (t: ptr RepeatingTimer): bool {.cdecl.}

proc add_repeating_timer_us*(delay_us: int64, callback: RepeatingTimerCallback,
    user_data: pointer, out_timer: ptr RepeatingTimer): bool {.importc,
    header: "pico/time.h", discardable.}

type AlarmCallback* = proc (id: int32, user_data: pointer): int64 {.cdecl.}   ## (alarm_id_t: int32_t)
  ## `alarm_callback_t`: 0, not again; else when (µs: later, below 0 from the last).

{.push header: "pico/time.h".}
proc add_alarm_at*(at: uint64, callback: AlarmCallback, user_data: pointer,
                   fire_if_past: bool): int32 {.importc.}   ## absolute_time_t; an alarm_id_t (> 0)
proc cancel_alarm*(id: int32): bool {.importc, discardable.}
{.pop.}

{.push header: "hardware/sync.h".}
proc save_and_disable_interrupts*(): uint32 {.importc.}
proc restore_interrupts*(status: uint32) {.importc.}
proc wfi*() {.importc: "__wfi".}
proc wfe*() {.importc: "__wfe".}
proc sev*() {.importc: "__sev".}
{.pop.}

type
  SpinLock* {.importc: "spin_lock_t", header: "hardware/sync.h".} = object

{.push header: "hardware/sync.h".}
proc spin_lock_claim_unused*(required: bool): cint {.importc.}
proc spin_lock_init*(lock_num: cuint): ptr SpinLock {.importc.}
proc spin_lock_blocking*(lock: ptr SpinLock): uint32 {.importc.}
proc spin_unlock*(lock: ptr SpinLock, saved_irq: uint32) {.importc.}
{.pop.}

type
  Mutex* {.importc: "mutex_t", header: "pico/mutex.h".} = object

{.push header: "pico/mutex.h".}
proc mutex_init*(mtx: ptr Mutex) {.importc.}
proc mutex_enter_blocking*(mtx: ptr Mutex) {.importc.}
proc mutex_exit*(mtx: ptr Mutex) {.importc.}
{.pop.}

{.push header: "pico/multicore.h".}
proc multicore_launch_core1_with_stack*(entry: proc () {.cdecl.},
    stack_bottom: ptr uint32, stack_size_bytes: csize_t) {.importc.}
proc multicore_lockout_victim_init*() {.importc.}
proc multicore_lockout_start_blocking*() {.importc.}
proc multicore_lockout_end_blocking*() {.importc.}
proc multicore_fifo_push_timeout_us*(data: uint32, timeout_us: uint64): bool {.importc.}
proc multicore_fifo_pop_timeout_us*(timeout_us: uint64, `out`: ptr uint32): bool {.importc.}
{.pop.}

proc reset_usb_boot*(usb_activity_gpio_pin_mask: uint32,
    disable_interface_mask: uint32) {.importc, header: "pico/bootrom.h".}

proc watchdog_reboot*(pc, sp, delay_ms: uint32) {.importc, header: "hardware/watchdog.h".}

# --- GPIO / IRQ -----------------------------------------------------------------

type
  GpioFunction* = enum
    GPIO_FUNC_SPI = 1, GPIO_FUNC_UART = 2, GPIO_FUNC_PWM = 4
  GpioIrqCallback* = proc (gpio: cuint, event_mask: uint32) {.cdecl.}
  IrqHandler* = proc () {.cdecl.}

const
  GPIO_IRQ_EDGE_FALL* = 0x4'u32
  GPIO_IRQ_EDGE_RISE* = 0x8'u32

{.push header: "hardware/gpio.h".}
proc gpio_init*(gpio: cuint) {.importc.}
proc gpio_set_dir*(gpio: cuint, is_out: bool) {.importc.}
proc gpio_put*(gpio: cuint, value: bool) {.importc.}
proc gpio_get*(gpio: cuint): bool {.importc.}
proc gpio_pull_up*(gpio: cuint) {.importc.}
proc gpio_pull_down*(gpio: cuint) {.importc.}
proc gpio_set_function*(gpio: cuint, fn: GpioFunction) {.importc.}
proc gpio_set_irq_enabled*(gpio: cuint, events: uint32, enabled: bool) {.importc.}
proc gpio_set_irq_enabled_with_callback*(gpio: cuint, events: uint32,
    enabled: bool, callback: GpioIrqCallback) {.importc.}
proc gpio_add_raw_irq_handler_masked*(gpio_mask: uint32, handler: IrqHandler) {.importc.}
proc gpio_get_irq_event_mask*(gpio: cuint): uint32 {.importc.}
proc gpio_acknowledge_irq*(gpio: cuint, events: uint32) {.importc.}
{.pop.}

let IO_IRQ_BANK0* {.importc, header: "hardware/irq.h".}: cuint
proc irq_set_enabled*(num: cuint, enabled: bool) {.importc, header: "hardware/irq.h".}

# --- ADC ------------------------------------------------------------------------

{.push header: "hardware/adc.h".}
proc adc_init*() {.importc.}
proc adc_gpio_init*(gpio: cuint) {.importc.}
proc adc_select_input*(input: cuint) {.importc.}
proc adc_read*(): uint16 {.importc.}
{.pop.}

# --- PWM ------------------------------------------------------------------------

type
  PwmConfig* {.importc: "pwm_config", header: "hardware/pwm.h".} = object

{.push header: "hardware/pwm.h".}
proc pwm_gpio_to_slice_num*(gpio: cuint): cuint {.importc.}
proc pwm_gpio_to_channel*(gpio: cuint): cuint {.importc.}
proc pwm_get_default_config*(): PwmConfig {.importc.}
proc pwm_config_set_clkdiv*(c: ptr PwmConfig, divider: cfloat) {.importc.}
proc pwm_config_set_wrap*(c: ptr PwmConfig, wrap: uint16) {.importc.}
proc pwm_init*(slice_num: cuint, c: ptr PwmConfig, start: bool) {.importc.}
proc pwm_set_chan_level*(slice_num, chan: cuint, level: uint16) {.importc.}
{.pop.}

# --- SPI ------------------------------------------------------------------------

type
  SpiInst* {.importc: "spi_inst_t", header: "hardware/spi.h", incomplete_struct.} = object
  SpiCpol* = enum
    SPI_CPOL_0, SPI_CPOL_1
  SpiCpha* = enum
    SPI_CPHA_0, SPI_CPHA_1
  SpiOrder* = enum
    SPI_LSB_FIRST, SPI_MSB_FIRST

{.push header: "hardware/spi.h".}
let spi1* {.importc.}: ptr SpiInst
proc spi_init*(spi: ptr SpiInst, baudrate: cuint): cuint {.importc, discardable.}
proc spi_set_format*(spi: ptr SpiInst, data_bits: cuint, cpol: SpiCpol,
    cpha: SpiCpha, order: SpiOrder) {.importc.}
proc spi_write_blocking*(spi: ptr SpiInst, src: ptr uint8, len: csize_t): cint {.importc, discardable.}
{.pop.}

# --- UART -----------------------------------------------------------------------

type
  UartInst* {.importc: "uart_inst_t", header: "hardware/uart.h", incomplete_struct.} = object
  UartParity* = enum
    UART_PARITY_NONE

{.push header: "hardware/uart.h".}
let uart0* {.importc.}: ptr UartInst
proc uart_init*(uart: ptr UartInst, baudrate: cuint): cuint {.importc, discardable.}
proc uart_set_format*(uart: ptr UartInst, data_bits, stop_bits: cuint,
    parity: UartParity) {.importc.}
proc uart_set_fifo_enabled*(uart: ptr UartInst, enabled: bool) {.importc.}
proc uart_write_blocking*(uart: ptr UartInst, src: ptr uint8, len: csize_t) {.importc.}
proc uart_is_readable*(uart: ptr UartInst): bool {.importc.}
proc uart_getc*(uart: ptr UartInst): char {.importc.}
proc uart_set_baudrate*(uart: ptr UartInst, baudrate: cuint): cuint {.importc, discardable.}
proc uart_tx_wait_blocking*(uart: ptr UartInst) {.importc.}
{.pop.}

# --- PIO ------------------------------------------------------------------------

type
  PioHw* {.importc: "pio_hw_t", header: "hardware/pio.h", incomplete_struct.} = object
  PioProgram* {.importc: "pio_program_t", header: "hardware/pio.h", incomplete_struct.} = object
  PioSmConfig* {.importc: "pio_sm_config", header: "hardware/pio.h".} = object
  PioFifoJoin* = enum
    PIO_FIFO_JOIN_NONE, PIO_FIFO_JOIN_TX, PIO_FIFO_JOIN_RX

{.push header: "hardware/pio.h".}
let pio0* {.importc.}: ptr PioHw
proc pio_add_program*(pio: ptr PioHw, program: ptr PioProgram): cuint {.importc.}
proc sm_config_set_sideset_pins*(c: ptr PioSmConfig, sideset_base: cuint) {.importc.}
proc sm_config_set_out_shift*(c: ptr PioSmConfig, shift_right, autopull: bool,
    pull_threshold: cuint) {.importc.}
proc sm_config_set_fifo_join*(c: ptr PioSmConfig, join: PioFifoJoin) {.importc.}
proc sm_config_set_clkdiv*(c: ptr PioSmConfig, div_f: cfloat) {.importc.}
proc pio_gpio_init*(pio: ptr PioHw, pin: cuint) {.importc.}
proc pio_sm_set_consecutive_pindirs*(pio: ptr PioHw, sm, pin_base, pin_count: cuint,
    is_out: bool): cint {.importc, discardable.}
proc pio_sm_init*(pio: ptr PioHw, sm, initial_pc: cuint, config: ptr PioSmConfig): cint {.importc, discardable.}
proc pio_sm_set_enabled*(pio: ptr PioHw, sm: cuint, enabled: bool) {.importc.}
proc pio_sm_put_blocking*(pio: ptr PioHw, sm: cuint, data: uint32) {.importc.}
{.pop.}

let clk_sys* {.importc, header: "hardware/clocks.h".}: cint
proc clock_get_hz*(clk_index: cint): uint32 {.importc, header: "hardware/clocks.h".}

# --- flash ----------------------------------------------------------------------

let
  XIP_BASE* {.importc, header: "pico/stdlib.h".}: uint32
  FLASH_SECTOR_SIZE* {.importc, header: "hardware/flash.h".}: uint32
  FLASH_PAGE_SIZE* {.importc, header: "hardware/flash.h".}: uint32

{.push header: "hardware/flash.h".}
proc flash_range_erase*(flash_offs: uint32, count: csize_t) {.importc.}
proc flash_range_program*(flash_offs: uint32, data: ptr uint8, count: csize_t) {.importc.}
{.pop.}

# --- the flash chip's unique ID (read once at boot by the SDK) ---------------------

type PicoUniqueBoardId* {.importc: "pico_unique_board_id_t", header: "pico/unique_id.h".} = object
  id*: array[8, uint8]

proc pico_get_unique_board_id*(id: ptr PicoUniqueBoardId) {.importc, header: "pico/unique_id.h".}

# --- TinyUSB (device: MIDI + CDC) -------------------------------------------------

{.push header: "tusb.h".}
proc tud_task*() {.importc.}
proc tud_mounted*(): bool {.importc.}
proc tud_midi_mounted*(): bool {.importc.}
proc tud_midi_available*(): uint32 {.importc.}
proc tud_midi_stream_write*(cable_num: uint8, buffer: ptr uint8, bufsize: uint32): uint32 {.importc, discardable.}
proc tud_midi_stream_read*(buffer: pointer, bufsize: uint32): uint32 {.importc.}
proc tud_midi_packet_read*(packet: ptr uint8): bool {.importc.}
proc tud_midi_packet_write*(packet: ptr uint8): bool {.importc.}
proc tud_cdc_connected*(): bool {.importc.}
proc tud_cdc_write*(buffer: pointer, bufsize: uint32): uint32 {.importc, discardable.}
proc tud_cdc_write_flush*(): uint32 {.importc, discardable.}
{.pop.}

# --- the USB role, and the MIDI host (csource/icap_midi_host.c, USB-HOST.md) -------

{.push header: "icap_midi_host.h".}
proc icap_usb_init*(host: bool): bool {.importc, discardable.}
proc icap_gear_task*() {.importc.}
proc icap_gear_changes*(): uint32 {.importc.}
proc icap_gear_state*(): cint {.importc.}
proc icap_gear_name*(): cstring {.importc.}
proc icap_gear_ready*(): bool {.importc.}
proc icap_gear_read*(buf: ptr uint8, n: uint32): uint32 {.importc.}
proc icap_gear_write*(buf: ptr uint8, n: uint32): uint32 {.importc.}
{.pop.}

{.pop.}  # cdecl
