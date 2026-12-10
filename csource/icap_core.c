// iCap'n dual-core support. The display render loop (LVGL + ST7789 SPI) runs on
// core1; core0 runs the real-time I/O loop (switch/encoder scan, engine, USB
// MIDI, LEDs, config). Keeping the ~100 ms full-screen redraw off core0 means a
// switch press is scanned and turned into MIDI within one fast core0 iteration,
// regardless of what the display is doing.
//
// Shared state (the Nim App/engine/config) is read by core1 and written by
// core0. The Nim build uses --mm:atomicArc so ref-count ops are atomic; the only
// remaining hazard is a shared seq being REALLOCATED (palette/control add or
// delete) while core1 iterates it. Those edits happen on setup screens only, so
// core0 takes s_render_mtx around setup-screen input routing and core1 holds it
// for each draw — on the main screen core0 never locks, so performance is
// lock-free. -d:useMalloc routes allocations to the pico-sdk malloc, whose
// multicore mutex is enabled in CMakeLists (PICO_USE_MALLOC_MUTEX).
//
// Clean-room: SDK pico_multicore + pico_sync only.

#include "pico/multicore.h"
#include "pico/mutex.h"
#include "pico/stdlib.h"
#include "hardware/gpio.h"
#include "hardware/irq.h"
#include "icap_core.h"

extern void icap_core1_entry(void);   // Nim {.exportc.} — the render loop.

static mutex_t s_render_mtx;
static volatile bool s_core1_ready = false;

// Core1 runs LVGL rendering, which is stack-hungry (recursive widget draw, text
// and gradient rasterization). The SDK's default core1 stack (~2 KB) overflows
// and hardfaults; give it a generous dedicated stack. 8-byte aligned for AAPCS.
static uint32_t s_core1_stack[4096] __attribute__((aligned(8)));  // 16 KB

static void core1_trampoline(void) {
    // Arm the flash-lockout victim handler FIRST so core0 can safely pause this
    // core for flash erase/program before we start executing heavy XIP code.
    multicore_lockout_victim_init();
    s_core1_ready = true;
    icap_core1_entry();               // never returns
}

void icap_core_init(void) {
    mutex_init(&s_render_mtx);
}

void icap_core1_launch(void) {
    multicore_launch_core1_with_stack(core1_trampoline, s_core1_stack,
                                      sizeof(s_core1_stack));
    // Don't return until core1's victim handler is armed, so a config save that
    // lands early can't call icap_lockout_start() before it would take effect.
    while (!s_core1_ready) tight_loop_contents();
}

// Probe whether a real second core is present and listening on the inter-core
// FIFO, so ONE firmware image can run dual-core on silicon and single-core under
// a one-core emulator (rp2040js) — the same .uf2 on hardware and in the sim.
//
// On silicon core1 boots into the bootrom's wait-for-vector loop and echoes each
// handshake word back verbatim within microseconds; we push a 0 (the SDK launch's
// own resync word) and expect a 0 back. A single-core emulator has no core1 to
// echo: rp2040js, specifically, reads unimplemented SIO registers as 0xFFFFFFFF,
// so its FIFO looks permanently ready+valid and hands back 0xFFFFFFFF. Hence the
// discriminator is the ECHO VALUE, not push/pop success (both "succeed" there),
// and the probe word must never be 0xFFFFFFFF. We also must NOT call
// multicore_fifo_drain() here: on that same emulator "valid" never clears, so a
// drain would spin forever. A positive probe then hands off to the UNMODIFIED SDK
// launch, whose leading 0 re-syncs core1 regardless of this exchange.
//
// The timeouts are generous versus a sub-microsecond silicon response, so this
// cannot false-negative on a real device; and a false negative would only select
// the (fully functional) single-core render path — never a hang or a brick.
static bool core1_present(void) {
    const uint32_t probe = 0u;                       // SDK resync word; != 0xFFFFFFFF
    if (!multicore_fifo_push_timeout_us(probe, 20000)) return false;
    uint32_t resp = 0xffffffffu;
    if (!multicore_fifo_pop_timeout_us(20000, &resp)) return false;
    return resp == probe;                            // emulator yields 0xFFFFFFFF
}

// Launch core1 if there is one. Returns true on dual-core (silicon), false on a
// single-core host (emulator) — in which case the caller renders inline on core0.
bool icap_core1_try_launch(void) {
    if (!core1_present()) return false;
    icap_core1_launch();      // proven SDK path; blocks until core1's victim is armed
    return true;
}

void icap_render_lock(void)   { mutex_enter_blocking(&s_render_mtx); }
void icap_render_unlock(void) { mutex_exit(&s_render_mtx); }

// Cross-core render signalling. These MUST be volatile: core1 reads s_epoch in a
// tight loop and core0 reads s_first_frame; without volatile the compiler hoists
// the read into a register and the reader never sees the other core's write.
// Each has a single writer (core0 bumps the epoch, core1 sets first-frame), so a
// plain volatile ++/= is sufficient — no atomics needed.
static volatile uint32_t s_epoch = 0;          // redraw requests ("marks")
static volatile bool s_first_frame = false;
static volatile uint32_t s_frames = 0;         // completed draws
static volatile uint32_t s_last_draw_us = 0;   // wall time of the last draw
static uint64_t s_draw_t0 = 0;                 // core1-local scratch

void icap_render_mark_dirty(void)       { s_epoch++; __sev(); }  // core0: request a redraw (wakes core1)
uint32_t icap_render_epoch(void)        { return s_epoch; }   // core1: has it changed?
uint32_t icap_render_marks(void)        { return s_epoch; }   // core0: diagnostics
bool icap_render_first_frame(void)      { return s_first_frame; }  // core0: backlight gate

// Core1 brackets each draw with these so we can report draw count + duration.
void icap_render_frame_begin(void) { s_draw_t0 = time_us_64(); }
void icap_render_frame_done(void) {
    s_last_draw_us = (uint32_t)(time_us_64() - s_draw_t0);
    s_frames++;
    s_first_frame = true;
}
uint32_t icap_render_frames(void)       { return s_frames; }
uint32_t icap_render_last_draw_us(void) { return s_last_draw_us; }

void icap_lockout_start(void) { if (s_core1_ready) multicore_lockout_start_blocking(); }
void icap_lockout_end(void)   { if (s_core1_ready) multicore_lockout_end_blocking(); }

// --- idle pacing ------------------------------------------------------------
// Neither loop needs to spin: core0's work is driven by input + a 1 ms cadence,
// core1's by redraw requests + LVGL's own timer deadlines. Sleeping between
// passes saves power on silicon and makes idle time nearly free under an
// emulator (rp2040js fast-forwards a WFI/WFE-parked core to its next alarm).
//
// A repeating timer (default alarm pool, IRQ on core0) sets s_paced each period
// and SEVs (so a parked core1 re-checks its deadline too). core0 parks in WFI,
// which also wakes on ANY enabled IRQ — USB, the encoder GPIO IRQ — so the pass
// that handles it runs straight away. The footswitches are polled, but their
// pins also raise a wake-only GPIO IRQ (icap_idle_wake_on_pins), so a press
// wakes core0 immediately too; only the radio UART (32-byte RX FIFO, ~10 ms to
// fill at 31250 baud) relies on the period alone.
static repeating_timer_t s_pace_timer;
static volatile bool s_paced = false;   // a pacing tick fired since core0's last wait

static bool pace_cb(repeating_timer_t *t) {
    (void)t;
    s_paced = true;
    __sev();
    return true;
}

void icap_idle_init(uint32_t period_us) {
    add_repeating_timer_us(-(int64_t)period_us, pace_cb, NULL, &s_pace_timer);
}

void icap_idle_wait(void) {
    // Race-free park: mask IRQs, then WFI only if no tick has fired since the
    // last wait (a pass that overran the period doesn't sleep at all). WFI still
    // wakes on a pending IRQ with PRIMASK set; unmasking lets its handler run.
    // Clear the flag AFTER unmasking so the tick that woke us is consumed here
    // rather than making the next wait return immediately (a double pass).
    uint32_t save = save_and_disable_interrupts();
    if (!s_paced) __wfi();
    restore_interrupts(save);
    s_paced = false;
}

void icap_core1_wait(uint32_t ms, uint32_t seen_epoch) {
    // Park core1 until a redraw is requested (epoch moved; mark_dirty SEVs) or
    // LVGL's next timer is due. An SEV that lands between the check and the WFE
    // leaves the event register set, so that WFE falls straight through.
    absolute_time_t until = make_timeout_time_ms(ms);
    while (s_epoch == seen_epoch && !time_reached(until)) __wfe();
}

// Wake-only GPIO IRQ: a raw bank-0 handler that just acknowledges edges on
// `mask`. Taking the IRQ is what ends core0's WFI; the main loop then polls the
// pins as usual. A raw handler (not the shared gpio callback) keeps these pins
// out of the encoder's quadrature decoder. Call on core0, after the pins are
// configured as inputs.
static uint32_t s_wake_mask = 0;

static void wake_irq(void) {
    for (uint32_t m = s_wake_mask; m; m &= m - 1) {
        uint pin = (uint)__builtin_ctz(m);
        uint32_t ev = gpio_get_irq_event_mask(pin);
        if (ev) gpio_acknowledge_irq(pin, ev);
    }
}

void icap_idle_wake_on_pins(uint32_t mask) {
    if (!mask) return;
    s_wake_mask = mask;
    gpio_add_raw_irq_handler_masked(mask, wake_irq);
    for (uint32_t m = mask; m; m &= m - 1)
        gpio_set_irq_enabled((uint)__builtin_ctz(m), GPIO_IRQ_EDGE_RISE | GPIO_IRQ_EDGE_FALL, true);
    irq_set_enabled(IO_IRQ_BANK0, true);
}
