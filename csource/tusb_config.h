// iCap'n TinyUSB configuration (SPEC §0, §5: USB-MIDI out, plus a CDC debug
// serial). Composite device: CDC (ACM) + one MIDI streaming interface; or, in
// gear mode (USB-HOST.md), the USB host of one MIDI device (icap_midi_host.c).
// Both stacks are built; the role is chosen at power-on (icap_usb_init).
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

// No CFG_TUSB_RHPORT0_MODE: port 0's role is given at run time
// (tusb_init(0, &init) in icap_midi_host.c), device or host.
#define CFG_TUD_MAX_SPEED OPT_MODE_FULL_SPEED
#define CFG_TUH_MAX_SPEED OPT_MODE_FULL_SPEED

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

// --- Host stack (gear mode) ---------------------------------------------------
#define CFG_TUH_ENABLED 1
#define CFG_TUH_DEVICE_MAX 1          // one device, straight on the port: no hub
#define CFG_TUH_HUB 0
// A modeller's configuration descriptor (audio interfaces and their alternate
// settings, then MIDI) can run long: enumeration needs all of it at once.
#define CFG_TUH_ENUMERATION_BUFSIZE 1024
#define CFG_TUH_INTERFACE_MAX 16
// Kept small, the host's static RAM being the pedal's heap in computer mode
// too: its endpoints besides EP0 (MIDI's IN and OUT; rp2040 hcd's default is
// 15) and its event queue (a device's attach and two transfers at a time).
#define PICO_USB_HOST_INTERRUPT_ENDPOINTS 2
#define CFG_TUH_TASK_QUEUE_SZ 8
// The MIDI host class is ours (icap_midi_host.c, an application driver);
// TinyUSB's own host classes stay out.
#define CFG_TUH_CDC 0
#define CFG_TUH_HID 0
#define CFG_TUH_MSC 0
#define CFG_TUH_VENDOR 0

#ifdef __cplusplus
}
#endif

#endif // _TUSB_CONFIG_H_
