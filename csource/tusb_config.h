// iCap'n TinyUSB configuration (SPEC §0, §5: USB-MIDI out, plus a CDC debug
// serial). Composite device: CDC (ACM) + one MIDI streaming interface.
//
// This replaces pico_stdio_usb's descriptors — the CMake build disables
// pico_enable_stdio_usb so iCap'n owns the USB stack through these settings and
// usb_descriptors.c.

#ifndef _TUSB_CONFIG_H_
#define _TUSB_CONFIG_H_

#ifdef __cplusplus
extern "C" {
#endif

// --- Board / MCU ------------------------------------------------------------
#ifndef CFG_TUSB_MCU
#define CFG_TUSB_MCU OPT_MCU_RP2040
#endif

#define CFG_TUSB_OS OPT_OS_PICO

#ifndef CFG_TUSB_RHPORT0_MODE
#define CFG_TUSB_RHPORT0_MODE (OPT_MODE_DEVICE | OPT_MODE_FULL_SPEED)
#endif

#ifndef CFG_TUSB_MEM_SECTION
#define CFG_TUSB_MEM_SECTION
#endif

#ifndef CFG_TUSB_MEM_ALIGN
#define CFG_TUSB_MEM_ALIGN __attribute__((aligned(4)))
#endif

// --- Device stack -----------------------------------------------------------
#define CFG_TUD_ENABLED 1

#ifndef CFG_TUD_ENDPOINT0_SIZE
#define CFG_TUD_ENDPOINT0_SIZE 64
#endif

// Interface classes we expose.
#define CFG_TUD_CDC 1
#define CFG_TUD_MIDI 1
#define CFG_TUD_MSC 0
#define CFG_TUD_HID 0
#define CFG_TUD_VENDOR 0

// --- FIFO sizes -------------------------------------------------------------
#define CFG_TUD_CDC_RX_BUFSIZE 256
#define CFG_TUD_CDC_TX_BUFSIZE 256

// RX: 128 packets (384 bytes of MIDI stream), all taken each pass (hal_pico's
// midi_poll). TinyUSB re-arms the OUT endpoint only while this has room for
// a packet, so a host sending faster than the pedal reads (a firmware update's
// DATA frames during a flash erase) is NAKed at the USB level: nothing dropped.
#define CFG_TUD_MIDI_RX_BUFSIZE 512
#define CFG_TUD_MIDI_TX_BUFSIZE 128

#ifdef __cplusplus
}
#endif

#endif // _TUSB_CONFIG_H_
