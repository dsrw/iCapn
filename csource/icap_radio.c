// iCap'n LC12S 2.4 GHz radio UART glue (SPEC §0, §5).
//
// v1 talks to the user's EXISTING, already-configured Mate bridge. On the
// Captain side that means: hold CS/SET in run mode and run UART0 (GP16 TX /
// GP17 RX) at 31250 baud, treating the link as a plain serial MIDI port merged
// with USB (all retransmit/reliability stays on the Mate — SPEC §0).
//
// RF CONFIG FRAME — deliberately NOT written here yet.
//   SPEC §0 lists the module parameters (ID=8, dB=6, net 0x1133, ch 0x64,
//   baudcode 5, pktlen 0x12) and the bring-up (SET low → 9600 config write →
//   SET high → 31250). The exact *byte layout* of the LC12S config frame is a
//   datasheet fact we have not confirmed in this clean-room pass, and writing a
//   wrong frame reconfigures the module. The user's module is already
//   configured (it works with MAX today), so for a first flash we only run the
//   MIDI UART. `icap_radio_write_config()` is stubbed below with the exact
//   sequence to fill in once the frame layout is confirmed during the joint
//   hardware/radio probe. TODO(P2-probe).

#include "hardware/uart.h"
#include "hardware/gpio.h"
#include "pico/stdlib.h"
#include "icap_radio.h"

// GP16/GP17 are UART0 TX/RX on the RP2040 — matches the SPEC radio pins.
#define ICAP_RADIO_UART uart0

static bool s_ready = false;

void icap_radio_init(uint tx, uint rx, uint cs, uint set_pin, uint midi_baud) {
    // CS + SET as outputs, held in normal/run mode (both high).
    gpio_init(cs);
    gpio_set_dir(cs, GPIO_OUT);
    gpio_put(cs, 1);
    gpio_init(set_pin);
    gpio_set_dir(set_pin, GPIO_OUT);
    gpio_put(set_pin, 1); // SET high = transparent/run mode

    // TODO(P2-probe): if the module needs (re)configuring, pulse SET low,
    // uart_init(.., 9600), write the confirmed config frame, flush, SET high.

    uart_init(ICAP_RADIO_UART, midi_baud);
    gpio_set_function(tx, GPIO_FUNC_UART);
    gpio_set_function(rx, GPIO_FUNC_UART);
    uart_set_format(ICAP_RADIO_UART, 8, 1, UART_PARITY_NONE);
    uart_set_fifo_enabled(ICAP_RADIO_UART, true);
    s_ready = true;
}

void icap_radio_write(const uint8_t *data, uint32_t len) {
    if (!s_ready) return;
    uart_write_blocking(ICAP_RADIO_UART, data, len);
}

uint32_t icap_radio_read(uint8_t *buf, uint32_t bufsize) {
    if (!s_ready) return 0;
    uint32_t n = 0;
    while (n < bufsize && uart_is_readable(ICAP_RADIO_UART)) {
        buf[n++] = uart_getc(ICAP_RADIO_UART);
    }
    return n;
}
