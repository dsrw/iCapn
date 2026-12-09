// iCap'n panel encoder — interrupt-driven quadrature decode.
//
// The main loop runs one tick per full-screen flush (tens of ms), far too slow
// to poll a detented encoder's A/B lines without aliasing. This module decodes
// every A/B edge in a GPIO IRQ and accumulates signed quarter-steps; the Nim HAL
// drains the accumulator and converts to detent steps.

#ifndef ICAP_ENCODER_H
#define ICAP_ENCODER_H

#include "pico/types.h"

// Set up the IRQ decoder on the two quadrature pins. The pins should already be
// configured as pulled-up inputs by the caller.
void icap_encoder_init(uint pin_a, uint pin_b);

// Net quarter-steps since the last call (CW positive), then cleared. Divide by
// the quarter-steps-per-detent (4 for a typical detented encoder) to get clicks.
int icap_encoder_read(void);

// Latch the encoder PUSH button's press edges in the same IRQ (the main loop is
// too slow to catch a fast double-click by polling the level). Call once, after
// icap_encoder_init. icap_encoder_push_take() returns the press count since the
// last call, then clears it.
void icap_encoder_push_init(uint push_pin);
int icap_encoder_push_take(void);

#endif // ICAP_ENCODER_H
