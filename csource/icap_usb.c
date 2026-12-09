// iCap'n USB glue (SPEC §0, §5).
//
// Wraps TinyUSB so the Nim HAL (hal_pico.nim) can init the stack, pump it,
// send/receive raw MIDI on cable 0, and write CDC debug text — without any
// TinyUSB types leaking into Nim.

#include "tusb.h"
#include "pico/bootrom.h"
#include "pico/time.h"
#include "icap_usb.h"

// --- recovery paths to the RP2040 bootloader (BOOTSEL) ---------------------
// The firmware owns its USB stack, so it must provide its own way back to the
// bootloader (otherwise reflashing needs the physical BOOTSEL button).
//
// 1200-baud "touch": opening the CDC serial port at 1200 baud reboots into
// BOOTSEL. This is the standard pico/Arduino convention; `picotool reboot -f -u`
// won't trigger it, but opening the port at 1200 (pyserial / stty) will — giving
// a button-free software path to reflash a running unit.
void tud_cdc_line_coding_cb(uint8_t itf, cdc_line_coding_t const *coding) {
    (void)itf;
    if (coding->bit_rate == 1200) {
        reset_usb_boot(0, 0);
    }
}

// Crash safety net: a hard fault drops to BOOTSEL instead of a dead hang, so a
// bad build can always be recovered over USB (SPEC §12 recovery ladder).
void isr_hardfault(void) {
    reset_usb_boot(0, 0);
}

void icap_usb_init(void) {
    tusb_init();
    // Enumeration must be serviced promptly after the pull-up goes on. The main
    // loop pumps tud_task() only once per tick, and a tick includes a full-screen
    // SPI flush, so the host can miss the enumeration window and never mount the
    // device. Pump the stack in a tight loop here until the host has configured
    // us, with a short cap so a standalone (no-host) boot still starts fast.
    absolute_time_t deadline = make_timeout_time_ms(400);
    while (!tud_mounted() && !time_reached(deadline)) {
        tud_task();
        sleep_ms(1);
    }
}

void icap_usb_task(void) {
    tud_task();
}

bool icap_usb_mounted(void) {
    return tud_mounted();
}

void icap_midi_write(const uint8_t *data, uint32_t len) {
    if (!tud_midi_mounted()) return;
    tud_midi_stream_write(0, data, (uint16_t)len);
}

uint32_t icap_midi_read(uint8_t *buf, uint32_t bufsize) {
    if (!tud_midi_mounted()) return 0;
    uint32_t n = 0;
    while (n < bufsize && tud_midi_available()) {
        uint32_t got = tud_midi_stream_read(buf + n, bufsize - n);
        if (got == 0) break;
        n += got;
    }
    return n;
}

void icap_cdc_write(const char *data, uint32_t len) {
    if (!tud_cdc_connected()) return;
    tud_cdc_write(data, len);
    tud_cdc_write_flush();
}
