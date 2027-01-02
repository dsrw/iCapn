// iCap'n on the ESP32-S3: USB on the native port (GPIO 19/20), in the role
// chosen at power-on (USB-HOST.md): a device (TinyUSB: the same CDC + MIDI
// composite as the Pico's, csource/usb_descriptors.c) or the host of one MIDI
// device (gear mode, icap_esp_gear.c, on ESP-IDF's USB host library).
//
// As on the Pico everything runs in the pedal task: it polls the stack each
// pass (tud_task_ext with no wait), and a USB event wakes it
// (tud_event_hook_cb), as an interrupt ends the Pico's WFI.

#include "freertos/FreeRTOS.h"
#include "esp_log.h"
#include "icap_esp.h"

static const char* TAG = "icap-usb";

#ifdef ICAP_QEMU
// --- the QEMU test's image: "USB" is UART1 ---------------------------------------
// Espressif's QEMU has no USB, so the MIDI byte stream the computer's side
// would see goes over UART1 instead (the test connects to it: esp32/qemu/).
// Everything above this (the HAL, the SysEx, the engine) is the same code.

#include "driver/uart.h"

static bool up;

bool icap_esp_usb_init(bool host) {
  if (host) return false;                 // no gear in the emulator
  uart_config_t c = {
    .baud_rate = 921600, .data_bits = UART_DATA_8_BITS, .parity = UART_PARITY_DISABLE,
    .stop_bits = UART_STOP_BITS_1, .flow_ctrl = UART_HW_FLOWCTRL_DISABLE, .source_clk = UART_SCLK_DEFAULT,
  };
  up = uart_driver_install(UART_NUM_1, 16384, 4096, 0, NULL, 0) == ESP_OK &&
       uart_param_config(UART_NUM_1, &c) == ESP_OK;
  if (!up) ESP_LOGE(TAG, "UART1 didn't start");
  return up;
}
void icap_esp_usb_task(void) {}
bool icap_esp_usb_ready(void) { return up; }
uint32_t icap_esp_usb_write(const uint8_t* data, uint32_t n) {
  if (!up || n == 0) return 0;
  int k = uart_write_bytes(UART_NUM_1, (const char*) data, n);
  return k < 0 ? 0 : (uint32_t) k;
}
uint32_t icap_esp_usb_read(uint8_t* data, uint32_t n) {
  if (!up || n == 0) return 0;
  int k = uart_read_bytes(UART_NUM_1, data, n, 0);
  return k < 0 ? 0 : (uint32_t) k;
}
bool icap_esp_usb_powered(void) { return true; }
bool icap_esp_usb_packets(void) { return false; }   // (a UART: one port)
bool icap_esp_usb_packet_read(uint8_t* packet) { (void) packet; return false; }
bool icap_esp_usb_packet_write(const uint8_t* packet) { (void) packet; return false; }
void icap_esp_cdc_write(const char* text, uint32_t n) { (void) text; (void) n; }
uint32_t icap_esp_gear_changes(void) { return 0; }
int icap_esp_gear_state(void) { return 0; }
const char* icap_esp_gear_name(void) { return ""; }

#else

#include "esp_private/usb_phy.h"
#include "tusb.h"

static bool host_mode;      // gear mode, since power-on
static bool up;             // the stack's started
static usb_phy_handle_t phy;

bool icap_esp_usb_init(bool host) {
  host_mode = host;
  if (host) {
    up = icap_gear_start();
    return up;
  }
  // The internal PHY, to the OTG controller, as a device.
  usb_phy_config_t c = {
    .controller = USB_PHY_CTRL_OTG,
    .target = USB_PHY_TARGET_INT,
    .otg_mode = USB_OTG_MODE_DEVICE,
  };
  esp_err_t e = usb_new_phy(&c, &phy);
  if (e != ESP_OK) {
    ESP_LOGE(TAG, "USB PHY: %s", esp_err_to_name(e));
    return false;
  }
  tusb_rhport_init_t init = { .role = TUSB_ROLE_DEVICE, .speed = TUSB_SPEED_FULL };
  up = tusb_init(0, &init);
  if (!up) ESP_LOGE(TAG, "TinyUSB didn't start");
  return up;
}

void tud_event_hook_cb(uint8_t rhport, uint32_t eventid, bool in_isr) {
  (void) rhport; (void) eventid;
  if (in_isr) icap_esp_wake_from_isr(); else icap_esp_wake();
}

void icap_esp_usb_task(void) {
  if (!up) return;
  if (host_mode) icap_gear_task(); else tud_task_ext(0, false);
}

bool icap_esp_usb_ready(void) {
  if (!up) return false;
  return host_mode ? icap_gear_ready() : tud_midi_mounted();
}

uint32_t icap_esp_usb_write(const uint8_t* data, uint32_t n) {
  if (!up || n == 0) return 0;
  return host_mode ? icap_gear_write(data, n) : tud_midi_stream_write(0, data, n);
}

uint32_t icap_esp_usb_read(uint8_t* data, uint32_t n) {
  if (!up || n == 0) return 0;
  if (host_mode) return icap_gear_read(data, n);
  if (!tud_midi_mounted()) return 0;
  uint32_t got = 0;
  while (got < n && tud_midi_available() > 0) {
    uint32_t k = tud_midi_stream_read(data + got, n - got);
    if (k == 0) break;
    got += k;
  }
  return got;
}

// The device's MIDI as USB-MIDI packets, its two ports by cable (src/icaptain/usb_midi.nim);
// not in gear mode, where the device has one port (the byte stream above).
bool icap_esp_usb_packets(void) { return up && !host_mode; }

bool icap_esp_usb_packet_read(uint8_t* packet) {
  if (!up || host_mode || !tud_midi_mounted()) return false;
  return tud_midi_packet_read(packet);
}

bool icap_esp_usb_packet_write(const uint8_t* packet) {
  if (!up || host_mode || !tud_midi_mounted()) return false;
  return tud_midi_packet_write(packet);
}

bool icap_esp_usb_powered(void) {
  // No VBUS sense on these boards: they run from USB (or the UART port's 5 V),
  // so there's always external power.
  return true;
}

void icap_esp_cdc_write(const char* text, uint32_t n) {
  if (!up || host_mode || n == 0 || !tud_cdc_connected()) return;
  tud_cdc_write(text, n);
  tud_cdc_write_flush();
}

uint32_t icap_esp_gear_changes(void) { return up && host_mode ? icap_gear_changes() : 0; }
int icap_esp_gear_state(void) { return up && host_mode ? icap_gear_state() : 0; }
const char* icap_esp_gear_name(void) { return up && host_mode ? icap_gear_name() : ""; }

#endif  // ICAP_QEMU
