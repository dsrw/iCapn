// iCap'n LC12S radio UART glue — public surface for the Nim HAL. See icap_radio.c.
#ifndef ICAP_RADIO_H
#define ICAP_RADIO_H

#include <stdint.h>
#include "pico/types.h"

#ifdef __cplusplus
extern "C" {
#endif

// Bring the LC12S up for MIDI: drive CS/SET to run mode and start UART0 on
// tx/rx at `midi_baud` (31250), 8N1. Does NOT (re)write the module's RF config
// frame — see icap_radio.c for why that is left to a probe-confirmed step.
void icap_radio_init(uint tx, uint rx, uint cs, uint set_pin, uint midi_baud);

// Send raw MIDI bytes over the air (to the user's existing Mate bridge).
void icap_radio_write(const uint8_t *data, uint32_t len);

// Read up to `bufsize` raw MIDI bytes received over the air. Returns the count.
uint32_t icap_radio_read(uint8_t *buf, uint32_t bufsize);

#ifdef __cplusplus
}
#endif

#endif // ICAP_RADIO_H
