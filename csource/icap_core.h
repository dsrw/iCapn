// iCap'n dual-core support — launch the display render loop on core1 and keep
// core0's real-time I/O loop decoupled from it. Clean-room: SDK pico_multicore
// + pico_sync only. See icap_core.c.
#ifndef ICAP_CORE_H
#define ICAP_CORE_H

#include <stdint.h>
#include <stdbool.h>

#ifdef __cplusplus
extern "C" {
#endif

// Initialize the render mutex. Call once on core0 before launching core1.
void icap_core_init(void);

// Launch core1 (it runs the Nim-exported icap_core1_entry) and block until it
// has armed its flash-lockout victim handler, so icap_lockout_* are safe after.
void icap_core1_launch(void);

// Launch core1 IF a second core is present, so one image runs dual-core on
// silicon and single-core under a one-core emulator (rp2040js). Returns true if
// core1 was launched (dual-core), false if none was found (caller renders inline
// on core0). See core1_present() in icap_core.c for how the probe is safe.
bool icap_core1_try_launch(void);

// Render mutex. Core1 holds it for the duration of a draw; core0 takes it only
// while structurally mutating shared seqs (palette/control add/delete, setup
// screens only) so core1 never iterates a seq mid-realloc. Not taken on the
// main screen, so live performance is lock-free.
void icap_render_lock(void);
void icap_render_unlock(void);

// Park/resume core1 around a flash erase/program (core1 must not execute from
// XIP while flash is busy). No-op until core1 has armed its victim handler.
void icap_lockout_start(void);
void icap_lockout_end(void);

// Cross-core render signalling (volatile; see icap_core.c).
void icap_render_mark_dirty(void);        // core0: something visible changed
uint32_t icap_render_epoch(void);         // core1: current redraw epoch
uint32_t icap_render_marks(void);         // core0: redraw-request count (diagnostics)
bool icap_render_first_frame(void);       // core0: has core1 drawn frame 1 yet?

// Core1 brackets each draw; core0 reads the counters for serial diagnostics.
void icap_render_frame_begin(void);
void icap_render_frame_done(void);
uint32_t icap_render_frames(void);        // completed draw count
uint32_t icap_render_last_draw_us(void);  // duration of the last draw (microseconds)

// Idle pacing (see icap_core.c). icap_idle_init starts a repeating timer of
// `period_us`; core0 calls icap_idle_wait() after each main-loop pass to park
// until that tick or any IRQ. core1 calls icap_core1_wait() to park until the
// redraw epoch leaves `seen_epoch` or `ms` elapses (LVGL's next deadline).
void icap_idle_init(uint32_t period_us);
void icap_idle_wait(void);
void icap_core1_wait(uint32_t ms, uint32_t seen_epoch);
// Make edges on the GPIOs in `mask` wake core0 from icap_idle_wait (core0 only).
void icap_idle_wake_on_pins(uint32_t mask);

#ifdef __cplusplus
}
#endif

#endif
