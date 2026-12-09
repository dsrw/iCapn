// iCap'n USB glue — public surface for the Nim HAL. See icap_usb.c.
#ifndef ICAP_USB_H
#define ICAP_USB_H

#include <stdint.h>
#include <stdbool.h>

#ifdef __cplusplus
extern "C" {
#endif

// Bring up the TinyUSB device stack (CDC + MIDI). Call once at boot.
void icap_usb_init(void);

// Service the USB stack. Call frequently from the main loop.
void icap_usb_task(void);

// True once the host has configured the device (enumeration complete).
bool icap_usb_mounted(void);

// Send a stream of raw MIDI bytes out the USB-MIDI port (cable 0).
void icap_midi_write(const uint8_t *data, uint32_t len);

// Read up to `bufsize` raw MIDI bytes from the USB-MIDI port. Returns the count.
uint32_t icap_midi_read(uint8_t *buf, uint32_t bufsize);

// Write debug text to the CDC serial port (dropped if no host is listening).
void icap_cdc_write(const char *data, uint32_t len);

#ifdef __cplusplus
}
#endif

#endif // ICAP_USB_H
