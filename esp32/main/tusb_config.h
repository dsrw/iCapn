// iCap'n TinyUSB configuration on the ESP32-S3 (ESP32-S3.md): the device only,
// the same composite device as the Pico's (csource/tusb_config.h): a CDC serial
// and one USB-MIDI port. Gear mode (the USB host) is ESP-IDF's own host stack
// (icap_esp_gear.c), not TinyUSB's.
//
// TinyUSB is Espressif's component (espressif/tinyusb); this file reaches its
// sources through esp32/main/CMakeLists.txt.

#ifndef _TUSB_CONFIG_H_
#define _TUSB_CONFIG_H_

#ifdef __cplusplus
extern "C" {
#endif

#ifndef CFG_TUSB_MCU
#define CFG_TUSB_MCU OPT_MCU_ESP32S3
#endif

#define CFG_TUSB_OS OPT_OS_FREERTOS
#define CFG_TUSB_OS_INC_PATH freertos/

// Port 0 is the device, full speed (the S3's OTG is full speed only).
#define CFG_TUSB_RHPORT0_MODE (OPT_MODE_DEVICE | OPT_MODE_FULL_SPEED)
#define CFG_TUD_ENABLED 1
#define CFG_TUD_MAX_SPEED OPT_MODE_FULL_SPEED

#ifndef CFG_TUSB_MEM_SECTION
#define CFG_TUSB_MEM_SECTION
#endif
#ifndef CFG_TUSB_MEM_ALIGN
#define CFG_TUSB_MEM_ALIGN __attribute__((aligned(4)))
#endif

#define CFG_TUD_ENDPOINT0_SIZE 64

#define CFG_TUD_CDC 1
#define CFG_TUD_MIDI 1
#define CFG_TUD_MSC 0
#define CFG_TUD_HID 0
#define CFG_TUD_VENDOR 0

#define CFG_TUD_CDC_RX_BUFSIZE 256
#define CFG_TUD_CDC_TX_BUFSIZE 256

// As the Pico's: TinyUSB re-arms the OUT endpoint only while RX has room for a
// packet, so a host sending faster than the pedal reads is NAKed, never dropped.
#define CFG_TUD_MIDI_RX_BUFSIZE 512
#define CFG_TUD_MIDI_TX_BUFSIZE 128

#ifdef __cplusplus
}
#endif

#endif
