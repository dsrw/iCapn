## Dual-core support: launching core1, waking and parking each core, and the
## flash lockout. Core1 runs the UI (navigation, editing, LVGL + ST7789 SPI);
## core0 runs the real-time I/O loop (switches, encoder, engine, USB MIDI, LEDs,
## config saves). Keeping the UI and its ~100 ms full-screen redraw off core0
## means a switch press becomes MIDI within one fast core0 pass, whatever the
## display is doing.
##
## The cores share no app state: what crosses between them goes through
## `xcore` (rings, seqlocks and a config mailbox). Both allocate, so the build
## uses -d:useMalloc with the pico-sdk malloc's multicore mutex enabled in
## CMakeLists (PICO_USE_MALLOC_MUTEX).
##
## Cross-core flags are `{.volatile.}`: one core spins on a value the other
## writes, and without volatile the compiler keeps the read in a register. Each
## has a single writer, so plain volatile reads and writes are enough.

import std/bitops
import ./sdk

var
  core1_ready {.volatile.}: bool
  core1_main: proc () {.nimcall.}
  core1_stack {.align(8).}: array[4096, uint32]
    ## LVGL rendering is stack-hungry (recursive widget draw, text and gradient
    ## rasterization): the SDK's default ~2 KB core1 stack overflows and faults.

proc core1_trampoline() {.cdecl.} =
  # Arm the flash-lockout victim handler FIRST, so core0 can pause this core for
  # flash erase/program before it starts running heavy code from flash.
  multicore_lockout_victim_init()
  core1_ready = true
  core1_main()                         # never returns

proc core1_present(): bool =
  ## Is there a real second core listening on the inter-core FIFO? Lets ONE
  ## image run dual-core on silicon and single-core under a one-core emulator
  ## (rp2040js, or the sim's own with its second core off): the same .uf2 on
  ## hardware and in the sim. With the sim's second core on, it answers as
  ## silicon does (from the bootrom) and this is the dual-core path.
  ##
  ## On silicon, core1 sits in the bootrom's wait-for-vector loop and echoes each
  ## handshake word back within microseconds; we push a 0 (the SDK launch's own
  ## resync word) and expect a 0 back. rp2040js has no core1 and reads
  ## unimplemented SIO registers as 0xFFFFFFFF, so its FIFO looks permanently
  ## ready+valid and hands back 0xFFFFFFFF: the ECHO VALUE is the discriminator,
  ## not push/pop success (both "succeed" there). Never drain the FIFO here: on
  ## that emulator "valid" never clears, so a drain spins forever. A positive
  ## probe hands off to the unmodified SDK launch, whose leading 0 resyncs core1.
  ##
  ## The timeouts are generous against a sub-microsecond silicon response, and a
  ## false negative would only select the (fully working) single-core path.
  const PROBE = 0'u32
  if not multicore_fifo_push_timeout_us(PROBE, 20_000): return false
  var resp = 0xFFFF_FFFF'u32
  if not multicore_fifo_pop_timeout_us(20_000, addr resp): return false
  resp == PROBE

proc core1_try_launch*(main: proc () {.nimcall.}): bool =
  ## Run `main` on core1 if there is one. True = dual-core (silicon); false =
  ## single-core host (emulator), and the caller renders inline on core0.
  ## Returns only once core1's flash-lockout handler is armed.
  if not core1_present(): return false
  core1_main = main
  multicore_launch_core1_with_stack(core1_trampoline, addr core1_stack[0],
    csize_t(sizeof(core1_stack)))
  while not core1_ready: tight_loop_contents()
  true

proc lockout_start*() =
  ## Park core1 for a flash erase/program (it must not run from flash meanwhile).
  ## A no-op until core1 exists.
  if core1_ready: multicore_lockout_start_blocking()
proc lockout_end*() =
  if core1_ready: multicore_lockout_end_blocking()

# --- render signaling -----------------------------------------------------------

var
  epoch {.volatile.}: uint32          # redraw requests; core0 writes
  first_frame {.volatile.}: bool      # core1 has flushed frame one; core1 writes
  frames {.volatile.}: uint32         # completed draws (diagnostics)
  last_draw_us {.volatile.}: uint32   # duration of the last draw (diagnostics)
  draw_t0: uint64                     # core1-local

proc render_mark_dirty*() =
  ## core0: something visible changed. Wakes a parked core1.
  epoch = epoch + 1
  sev()

proc render_epoch*(): uint32 = epoch            ## core1: has it moved?
proc render_first_frame*(): bool = first_frame  ## core0: backlight gate
proc render_frames*(): uint32 = frames
proc render_last_draw_us*(): uint32 = last_draw_us

proc render_frame_begin*() = draw_t0 = time_us_64()
proc render_frame_done*() =
  last_draw_us = uint32(time_us_64() - draw_t0)
  frames = frames + 1
  first_frame = true

# --- idle pacing -----------------------------------------------------------------
# Neither loop needs to spin: core0's work is driven by input plus a short
# cadence, core1's by redraw requests plus LVGL's own timer deadlines. Sleeping
# between passes saves power on silicon and makes idle time nearly free under an
# emulator (rp2040js fast-forwards a parked core to its next alarm).
#
# A repeating timer (IRQ on core0) sets `paced` each period and SEVs, so a
# parked core1 re-checks its deadline too. core0 parks in WFI, which also wakes
# on ANY enabled IRQ (USB, the encoder), so the pass that handles it runs at
# once. The footswitches are polled, but their pins also raise a wake-only IRQ
# (wake_on_pins), so a press wakes core0 immediately too; only the radio UART
# (32-byte FIFO, ~10 ms to fill at 31250 baud) relies on the cadence alone.

var
  pace_timer: RepeatingTimer
  paced {.volatile.}: bool            # a pacing tick fired since core0's last wait

proc pace_cb(t: ptr RepeatingTimer): bool {.cdecl.} =
  paced = true
  sev()
  true

var
  wake_alarm {.volatile.}: int32       # a one-shot wake pending (`idle_wake_at`; 0: none)...
  wake_at: uint64                     # ...for then (µs)

proc wake_cb(id: int32, user: pointer): int64 {.cdecl.} =
  wake_alarm = 0
  paced = true                        # (a pass, as the cadence's: now, or straight after this one)
  sev()
  0

proc idle_wake_at*(at_us: uint64) =
  ## core0: a pass at `at_us` as well as the cadence's (the MIDI clock out's next tick),
  ## so it's sent then rather than at the next pace tick. One wake pending at most: the
  ## soonest. (One for a time gone by has fired, or is firing: an alarm due at once can
  ## fire inside `add_alarm_at`, before its id is kept, so the id alone can't say.)
  if wake_alarm > 0 and wake_at > time_us_64():
    if wake_at <= at_us: return
    cancel_alarm(wake_alarm)
  wake_alarm = 0
  wake_at = at_us
  let id = add_alarm_at(at_us, wake_cb, nil, true)
  if id > 0: wake_alarm = id

proc idle_init*(period_us: uint32) =
  add_repeating_timer_us(-int64(period_us), pace_cb, nil, addr pace_timer)

proc idle_wait*() =
  ## core0: park until the next pacing tick or any IRQ. Race-free: mask IRQs,
  ## then WFI only if no tick has fired since the last wait (a pass that overran
  ## the period doesn't sleep at all). WFI still wakes on a pending IRQ with
  ## interrupts masked, and unmasking lets its handler run. The flag is cleared
  ## AFTER unmasking, so the tick that woke us is consumed here rather than
  ## making the next wait return at once (a double pass).
  let saved = save_and_disable_interrupts()
  if not paced: wfi()
  restore_interrupts(saved)
  paced = false

proc core1_wait*(ms: uint32, seen_epoch: uint32) =
  ## core1: park until a redraw is requested (the epoch moved; mark_dirty SEVs)
  ## or LVGL's next timer is due. An SEV landing between the check and the WFE
  ## leaves the event register set, so that WFE falls straight through.
  let until = make_timeout_time_ms(ms)
  while epoch == seen_epoch and not time_reached(until): wfe()

# --- wake-only GPIO IRQ ----------------------------------------------------------
# A raw bank-0 handler that only acknowledges edges: taking the IRQ is what ends
# core0's WFI, and the main loop then polls the pins as usual. A raw handler (not
# the shared gpio callback) keeps these pins out of the encoder's decoder.

var wake_mask: uint32

proc wake_irq() {.cdecl.} =
  var m = wake_mask
  while m != 0:
    let pin = cuint(count_trailing_zero_bits(m))
    let ev = gpio_get_irq_event_mask(pin)
    if ev != 0: gpio_acknowledge_irq(pin, ev)
    m = m and (m - 1)

proc idle_wake_on_pins*(mask: uint32) =
  ## Make edges on the GPIOs in `mask` wake core0 from idle_wait. Call on core0,
  ## after the pins are configured as inputs.
  if mask == 0: return
  wake_mask = mask
  gpio_add_raw_irq_handler_masked(mask, wake_irq)
  var m = mask
  while m != 0:
    gpio_set_irq_enabled(cuint(count_trailing_zero_bits(m)),
      GPIO_IRQ_EDGE_RISE or GPIO_IRQ_EDGE_FALL, true)
    m = m and (m - 1)
  irq_set_enabled(IO_IRQ_BANK0, true)
