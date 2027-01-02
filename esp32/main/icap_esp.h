// iCap'n on the ESP32-S3: the C the firmware's HAL calls (ESP32-S3.md).
// `src/icaptain/hal/esp32/glue.nim` binds these; `hal_esp32.nim` uses them.
// ESP-IDF's drivers want config structs and callbacks, so that part stays C
// and offers plain calls; the logic (MIDI parsing, BLE-MIDI packets, the
// config's framing) is the firmware's, in Nim.
#ifndef ICAP_ESP_H
#define ICAP_ESP_H

#include <stdbool.h>
#include <stdint.h>

// --- time, the pedal task's sleep, and waking it (icap_esp_main.c) ----------------
uint64_t icap_esp_time_us(void);
void icap_esp_wait_ms(uint32_t ms);        // park until woken or `ms` pass
void icap_esp_wake(void);                  // from a task
void icap_esp_wake_from_isr(void);         // from an interrupt
void icap_esp_lock(void);                  // the cross-core mailbox lock (xcore.nim)
void icap_esp_unlock(void);

// --- GPIO, ADC, WS2812, the encoder (icap_esp_io.c) ---------------------------------
void icap_esp_pin_input(int pin, int pull, bool wake);   // pull: 0 none, 1 up, 2 down
bool icap_esp_pin_get(int pin);
void icap_esp_pin_output(int pin, bool level);
bool icap_esp_adc_setup(int pin);
int icap_esp_adc_read(int pin);            // raw 0..4095; -1: no ADC1 channel there
bool icap_esp_ws2812_init(int pin);
void icap_esp_ws2812_show(const uint8_t* grb, uint32_t n);
void icap_esp_encoder_init(int a, int b, int push);
int icap_esp_encoder_take(void);           // quarter steps since the last take
int icap_esp_encoder_presses_take(void);

// --- USB (icap_esp_usb.c: TinyUSB as a device; icap_esp_gear.c: the host) -------------
bool icap_esp_usb_init(bool host);
void icap_esp_usb_task(void);
bool icap_esp_usb_ready(void);             // something to send MIDI to
uint32_t icap_esp_usb_write(const uint8_t* data, uint32_t n);   // the bytes taken
uint32_t icap_esp_usb_read(uint8_t* data, uint32_t n);
bool icap_esp_usb_packets(void);                         // MIDI as USB-MIDI packets (a device: two ports)...
bool icap_esp_usb_packet_read(uint8_t* packet);          // ...one in
bool icap_esp_usb_packet_write(const uint8_t* packet);   // ...one out
bool icap_esp_usb_powered(void);
void icap_esp_cdc_write(const char* text, uint32_t n);
uint32_t icap_esp_gear_changes(void);
int icap_esp_gear_state(void);             // bit 0 mounted, 1 MIDI, 2 name known
const char* icap_esp_gear_name(void);

// The gear (USB host) side, behind icap_esp_usb_* in gear mode (icap_esp_gear.c).
bool icap_gear_start(void);
void icap_gear_task(void);
bool icap_gear_ready(void);
uint32_t icap_gear_read(uint8_t* buf, uint32_t n);
uint32_t icap_gear_write(const uint8_t* buf, uint32_t n);
uint32_t icap_gear_changes(void);
int icap_gear_state(void);
const char* icap_gear_name(void);

// --- BLE MIDI (icap_esp_ble.c) ---------------------------------------------------
bool icap_esp_ble_init(const char* name);
void icap_esp_ble_enable(bool on);
bool icap_esp_ble_ready(void);             // connected, and the central takes notifications
int icap_esp_ble_payload(void);            // the most bytes a packet may have (ATT MTU - 3)
bool icap_esp_ble_notify(const uint8_t* data, uint32_t n);   // false: no room now
int icap_esp_ble_take(uint8_t* data, uint32_t max);         // one packet in; 0: none

// --- storage, the chip (icap_esp_main.c) ---------------------------------------------
bool icap_esp_store_put(const char* key, const uint8_t* data, uint32_t n);  // n = 0: erase
int icap_esp_store_size(const char* key);  // -1: none
bool icap_esp_store_get(const char* key, uint8_t* data, uint32_t n);
void icap_esp_unique_id(uint8_t* id);      // 8 bytes
void icap_esp_restart(void);
void icap_esp_log(const char* text);

// --- firmware updates (OTA) and the watchdog (icap_esp_ota.c) ----------------------
uint32_t icap_esp_ota_slot_len(void);      // the slot a new firmware goes to; 0: no OTA slots
int icap_esp_ota_running_slot(void);       // 0 (ota_0) or 1 (ota_1)
bool icap_esp_ota_pending(void);           // this firmware is new and not yet confirmed
bool icap_esp_ota_confirm(void);           // it works: no rollback
bool icap_esp_ota_begin(void);             // into the other slot (erased as it's written)
bool icap_esp_ota_write(const uint8_t* data, uint32_t n);
bool icap_esp_ota_finish(void);            // check it (ESP-IDF's image check), make it the one to boot
void icap_esp_ota_abort(void);
void icap_esp_wdt_feed(void);              // the task watchdog on the pedal task, from its first feed
void icap_esp_wdt_stop(void);

#endif
