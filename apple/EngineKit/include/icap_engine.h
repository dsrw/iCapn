// The engine's C interface (sim/host/api.nim, built natively by apple/build_engine.sh): the
// firmware's own code over the host HAL, as the browser's host engine runs it. One engine a
// process (its state is global), called from one thread at a time (EngineKit's queue).
#pragma once
#include <stdint.h>

void icap_init(void);
void *icap_buf(int32_t n);                    // a scratch buffer of n bytes to write into
void icap_store_set(int32_t kind, int32_t n); // the store (0 program, 1 config) from the buffer
void *icap_store_ptr(int32_t kind);
int32_t icap_store_len(int32_t kind);
void icap_set_unique_id(void);
int32_t icap_boot(int32_t n);                 // boot on the board the buffer's first n bytes name
void icap_run(double ms);                     // advance the clock, running every pass due
double icap_now_us(void);
double icap_passes(void);
double icap_next_pass_us(void);
int32_t icap_fault_len(void);
void *icap_fault_ptr(void);
void icap_switch(int32_t i, int32_t down);
void icap_midi_in(int32_t n);                 // MIDI in (its USB port): the buffer's first n bytes
int32_t icap_midi_out_len(void);
void *icap_midi_out_ptr(void);
void icap_midi_out_clear(void);
void icap_ctl_in(int32_t n);                  // ...and on its Controllers port (CONTROLLERS.md)
int32_t icap_ctl_out_len(void);
void *icap_ctl_out_ptr(void);
void icap_ctl_out_clear(void);
int32_t icap_expression_count(void);
int32_t icap_board_name_len(void);
void *icap_board_name_ptr(void);
