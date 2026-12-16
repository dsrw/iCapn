// The USB role and the MIDI host (icap_midi_host.c, USB-HOST.md).
#ifndef ICAP_MIDI_HOST_H
#define ICAP_MIDI_HOST_H

#include <stdbool.h>
#include <stdint.h>

bool icap_usb_init(bool host);          // TinyUSB on port 0, as device or host
void icap_gear_task(void);              // the host stack's pass (tuh_task and the MIDI transfers)
uint32_t icap_gear_changes(void);       // bumped on every mount, name and unmount
int icap_gear_state(void);              // bit 0 mounted, bit 1 MIDI, bit 2 name known
const char* icap_gear_name(void);
bool icap_gear_ready(void);             // a MIDI device is mounted
uint32_t icap_gear_read(uint8_t* buf, uint32_t n);         // MIDI in, as a byte stream
uint32_t icap_gear_write(uint8_t const* buf, uint32_t n);  // MIDI out; the bytes taken

#endif
