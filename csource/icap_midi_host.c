// iCap'n as the USB host ("USB to: gear", USB-HOST.md): the USB role chosen
// at power-on, and a small USB-MIDI 1.0 host class driver for TinyUSB.
//
// TinyUSB 0.18 (the Pico SDK 2.1.1's) has no MIDI host class, so this is one:
// an application class driver (`usbh_app_driver_get_cb`) that claims the first
// MIDI Streaming interface (audio class, subclass 3) a device has, opens its
// bulk IN and OUT endpoints, and keeps
//
//   - MIDI in: USB-MIDI event packets taken apart into a MIDI byte stream (every
//     cable merged), in a ring the firmware reads (`icap_gear_read`); the IN
//     endpoint is re-armed only while the ring has room for a whole packet's
//     worth, so a device sending faster than the pedal reads is NAKed, not
//     dropped;
//   - MIDI out: a byte stream put into event packets on cable 0
//     (`icap_gear_write`), queued and sent a transfer at a time.
//
// One device, no hub (CFG_TUH_DEVICE_MAX 1, CFG_TUH_HUB 0). Everything runs in
// the task context (`icap_gear_task`, from core0's loop): TinyUSB calls the
// driver's callbacks from tuh_task, never from the interrupt.
//
// The device's name is its product string (else "USB vid:pid"), read once
// it's mounted. Nothing here is reached in device mode or in the simulator
// (which has no USB): `icap_usb_init(false)` is the stack as it always was.

#include <string.h>
#include <stdlib.h>
#include "tusb.h"
#include "host/usbh_pvt.h"
#include "icap_midi_host.h"

// --- the device's state ---------------------------------------------------------

#define GEAR_RX_RING 512       // MIDI in, as bytes (a power of two)
#define GEAR_TX_PACKETS 64     // MIDI out, as event packets (a power of two)
#define GEAR_EP_SIZE 64        // a full-speed bulk packet: 16 event packets

typedef struct {
  uint8_t daddr;               // the mounted device (0: none)
  bool midi;                   // ...it has a MIDI interface we opened
  uint8_t ep_in, ep_out;       // its endpoints (0: none)
  uint16_t in_size, out_size;  // their packet sizes
  bool in_armed, out_busy;
  bool mounted;                // TinyUSB finished enumerating it
  char name[32];               // its product string ("": not read yet)
  uint8_t name_state;          // 0 none, 1 asked, 2 got (or gave up)
} gear_t;

static gear_t gear;
static volatile uint32_t gear_changes;      // bumped on every mount, name and unmount

// The buffers, only in gear mode: taken from the heap when the host starts
// (a computer-mode pedal, the editor's uploads and all, never pays for them;
// rp2040's host copies to and from its own USB RAM, so any RAM will do).
typedef struct {
  uint8_t ep_in_buf[GEAR_EP_SIZE];
  uint8_t ep_out_buf[GEAR_EP_SIZE];
  uint16_t name_buf[33];
  uint8_t rx_ring[GEAR_RX_RING];
  uint8_t tx_q[GEAR_TX_PACKETS][4];
} gear_bufs_t;

static gear_bufs_t* bufs;                   // NULL: no host (a computer's device)
static uint32_t rx_head, rx_tail;           // bytes written / read
static uint32_t tx_head, tx_tail;           // packets queued / sent

// --- the role ------------------------------------------------------------------

bool icap_usb_init(bool host) {
  if (host && !bufs && !(bufs = calloc(1, sizeof *bufs))) return false;
  tusb_rhport_init_t init = {
    .role = host ? TUSB_ROLE_HOST : TUSB_ROLE_DEVICE,
    .speed = TUSB_SPEED_FULL,
  };
  return tusb_init(0, &init);
}

// --- MIDI out: a byte stream into event packets -----------------------------------
// The packet being made: its bytes (1..3), how many it has and wants, and the
// code index number. In a SysEx, packets of three go as they fill.

static uint8_t w_msg[3];
static uint8_t w_have, w_want, w_running;
static bool w_sysex;

static bool tx_full(void) { return tx_head - tx_tail >= GEAR_TX_PACKETS; }

static void tx_put(uint8_t cin, uint8_t b0, uint8_t b1, uint8_t b2) {
  uint8_t* p = bufs->tx_q[tx_head % GEAR_TX_PACKETS];
  p[0] = cin & 0x0F;          // cable 0
  p[1] = b0; p[2] = b1; p[3] = b2;
  tx_head++;
}

static uint8_t common_len(uint8_t status) {
  // A system common message's length (0: not one we pass on).
  switch (status) {
    case 0xF1: case 0xF3: return 2;
    case 0xF2: return 3;
    case 0xF6: return 1;
    default: return 0;
  }
}

static void sysex_flush_end(void) {
  // The SysEx ends with the F7 just added (w_have of 1..3).
  uint8_t cin = (uint8_t) (0x4 + w_have);    // 0x5, 0x6, 0x7
  tx_put(cin, w_msg[0], w_have > 1 ? w_msg[1] : 0, w_have > 2 ? w_msg[2] : 0);
  w_have = 0;
  w_sysex = false;
}

static void write_byte(uint8_t b) {
  if (b >= 0xF8) {                           // real time: on its own, anywhere
    tx_put(0xF, b, 0, 0);
    return;
  }
  if (b & 0x80) {                            // a status byte starts a message
    if (b == 0xF7 && w_sysex) {
      w_msg[w_have++] = b;
      sysex_flush_end();
      return;
    }
    w_sysex = false;                         // (anything else ends a SysEx unfinished)
    w_have = 0;
    if (b == 0xF0) {
      w_sysex = true;
      w_msg[w_have++] = b;
      w_running = 0;
      return;
    }
    if (b >= 0xF0) {                         // system common
      w_running = 0;
      w_want = common_len(b);
      if (w_want == 0) return;
      w_msg[w_have++] = b;
      if (w_want == 1) { tx_put(0x5, b, 0, 0); w_have = 0; }
      return;
    }
    w_running = b;
    w_want = ((b & 0xF0) == 0xC0 || (b & 0xF0) == 0xD0) ? 2 : 3;
    w_msg[w_have++] = b;
    return;
  }
  // A data byte.
  if (w_sysex) {
    w_msg[w_have++] = b;
    if (w_have == 3) { tx_put(0x4, w_msg[0], w_msg[1], w_msg[2]); w_have = 0; }
    return;
  }
  if (w_have == 0) {                         // running status
    if (w_running == 0) return;
    w_msg[w_have++] = w_running;
    w_want = ((w_running & 0xF0) == 0xC0 || (w_running & 0xF0) == 0xD0) ? 2 : 3;
  }
  w_msg[w_have++] = b;
  if (w_have == w_want) {
    uint8_t s = w_msg[0];
    uint8_t cin = s >= 0xF0 ? (w_want == 2 ? 0x2 : 0x3) : (uint8_t) (s >> 4);
    tx_put(cin, w_msg[0], w_want > 1 ? w_msg[1] : 0, w_want > 2 ? w_msg[2] : 0);
    w_have = 0;
  }
}

// --- MIDI in: event packets into a byte stream -------------------------------------

static const uint8_t cin_len[16] = { 0, 0, 2, 3, 3, 1, 2, 3, 3, 3, 3, 3, 2, 2, 3, 1 };

static uint32_t rx_room(void) { return GEAR_RX_RING - (rx_head - rx_tail); }

static void rx_packets(const uint8_t* p, uint32_t n) {
  for (uint32_t i = 0; i + 4 <= n; i += 4) {
    uint8_t len = cin_len[p[i] & 0x0F];
    if (p[i] == 0 && p[i + 1] == 0) continue;           // padding
    for (uint8_t k = 0; k < len && rx_room() > 0; k++)
      bufs->rx_ring[rx_head++ % GEAR_RX_RING] = p[i + 1 + k];
  }
}

// --- transfers -----------------------------------------------------------------

static void arm_in(void) {
  if (!gear.midi || !gear.mounted || gear.in_armed || gear.ep_in == 0) return;
  if (rx_room() < GEAR_EP_SIZE / 4 * 3) return;         // no room for a whole packet: NAK it
  if (!usbh_edpt_claim(gear.daddr, gear.ep_in)) return;
  if (!usbh_edpt_xfer(gear.daddr, gear.ep_in, bufs->ep_in_buf, gear.in_size)) {
    usbh_edpt_release(gear.daddr, gear.ep_in);
    return;
  }
  gear.in_armed = true;
}

static void send_out(void) {
  if (!gear.midi || !gear.mounted || gear.out_busy || gear.ep_out == 0) return;
  if (tx_head == tx_tail) return;
  if (!usbh_edpt_claim(gear.daddr, gear.ep_out)) return;
  uint16_t n = 0;
  while (tx_tail != tx_head && n + 4 <= gear.out_size) {
    memcpy(bufs->ep_out_buf + n, bufs->tx_q[tx_tail % GEAR_TX_PACKETS], 4);
    tx_tail++;
    n += 4;
  }
  if (!usbh_edpt_xfer(gear.daddr, gear.ep_out, bufs->ep_out_buf, n)) {
    usbh_edpt_release(gear.daddr, gear.ep_out);
    tx_tail -= n / 4;                                   // (still queued: the next pass)
    return;
  }
  gear.out_busy = true;
}

// --- the class driver ---------------------------------------------------------------

static bool midih_init(void) { memset(&gear, 0, sizeof gear); return true; }
static bool midih_deinit(void) { return true; }

static bool midih_open(uint8_t rhport, uint8_t daddr, tusb_desc_interface_t const* itf, uint16_t max_len) {
  (void) rhport;
  if (gear.midi) return false;                          // one MIDI interface (the first)
  // The interface (or the IAD's group) may be audio control and streaming as well:
  // find a MIDI Streaming interface in it, then its bulk endpoints.
  uint8_t const* p = (uint8_t const*) itf;
  uint8_t const* end = p + max_len;
  bool in_ms = false;
  uint8_t ep_in = 0, ep_out = 0;
  uint16_t in_size = 0, out_size = 0;
  tusb_desc_endpoint_t const* d_in = NULL;
  tusb_desc_endpoint_t const* d_out = NULL;
  while (p < end && tu_desc_len(p) > 0) {
    if (tu_desc_type(p) == TUSB_DESC_INTERFACE) {
      tusb_desc_interface_t const* d = (tusb_desc_interface_t const*) p;
      if (ep_in || ep_out) break;                       // (the first one with endpoints)
      in_ms = d->bInterfaceClass == TUSB_CLASS_AUDIO && d->bInterfaceSubClass == 3;
    } else if (in_ms && tu_desc_type(p) == TUSB_DESC_ENDPOINT) {
      tusb_desc_endpoint_t const* e = (tusb_desc_endpoint_t const*) p;
      if (e->bmAttributes.xfer == TUSB_XFER_BULK || e->bmAttributes.xfer == TUSB_XFER_INTERRUPT) {
        if (tu_edpt_dir(e->bEndpointAddress) == TUSB_DIR_IN && !ep_in) {
          ep_in = e->bEndpointAddress; in_size = tu_edpt_packet_size(e); d_in = e;
        } else if (tu_edpt_dir(e->bEndpointAddress) == TUSB_DIR_OUT && !ep_out) {
          ep_out = e->bEndpointAddress; out_size = tu_edpt_packet_size(e); d_out = e;
        }
      }
    }
    p = tu_desc_next(p);
  }
  if (!ep_in && !ep_out) return false;
  if (d_in && !tuh_edpt_open(daddr, d_in)) return false;
  if (d_out && !tuh_edpt_open(daddr, d_out)) return false;
  gear.daddr = daddr;
  gear.midi = true;
  gear.ep_in = ep_in;
  gear.ep_out = ep_out;
  gear.in_size = in_size > GEAR_EP_SIZE ? GEAR_EP_SIZE : in_size;
  gear.out_size = out_size > GEAR_EP_SIZE ? GEAR_EP_SIZE : out_size;
  gear.in_armed = gear.out_busy = false;
  return true;
}

static bool midih_set_config(uint8_t daddr, uint8_t itf_num) {
  usbh_driver_set_config_complete(daddr, itf_num);
  return true;
}

static bool midih_xfer_cb(uint8_t daddr, uint8_t ep_addr, xfer_result_t result, uint32_t n) {
  if (daddr != gear.daddr) return false;
  if (ep_addr == gear.ep_in) {
    gear.in_armed = false;
    if (result == XFER_RESULT_SUCCESS) rx_packets(bufs->ep_in_buf, n);
    arm_in();
  } else if (ep_addr == gear.ep_out) {
    gear.out_busy = false;
    send_out();
  }
  return true;
}

static void midih_close(uint8_t daddr) {
  if (daddr != gear.daddr) return;
  gear.midi = false;
  gear.ep_in = gear.ep_out = 0;
  gear.in_armed = gear.out_busy = false;
  tx_head = tx_tail = 0;
  w_have = 0; w_sysex = false; w_running = 0;
}

static usbh_class_driver_t const midih_driver = {
  .name = "MIDIH",
  .init = midih_init,
  .deinit = midih_deinit,
  .open = midih_open,
  .set_config = midih_set_config,
  .xfer_cb = midih_xfer_cb,
  .close = midih_close,
};

usbh_class_driver_t const* usbh_app_driver_get_cb(uint8_t* driver_count) {
  *driver_count = 1;
  return &midih_driver;
}

// --- mount, the name, unmount ------------------------------------------------------

static void name_fallback(void) {
  uint16_t vid = 0, pid = 0;
  tuh_vid_pid_get(gear.daddr, &vid, &pid);
  /* "USB vvvv:pppp", by hand: snprintf would bring in newlib's printf (icap_stdio.c) */
  static const char HEX[] = "0123456789abcdef";
  char* o = gear.name;
  memcpy(o, "USB ", 4); o += 4;
  for (int i = 12; i >= 0; i -= 4) *o++ = HEX[(vid >> i) & 15];
  *o++ = ':';
  for (int i = 12; i >= 0; i -= 4) *o++ = HEX[(pid >> i) & 15];
  *o = 0;
}

static void name_done(tuh_xfer_t* xfer) {
  if (xfer->daddr != gear.daddr) return;
  gear.name_state = 2;
  // A string descriptor: its length and type, then UTF-16LE. Kept as ASCII.
  uint8_t const* raw = (uint8_t const*) bufs->name_buf;
  uint32_t len = xfer->result == XFER_RESULT_SUCCESS ? raw[0] : 0;
  uint32_t k = 0;
  for (uint32_t i = 2; i + 1 < len && k + 1 < sizeof gear.name; i += 2) {
    uint16_t c = (uint16_t) (raw[i] | (raw[i + 1] << 8));
    gear.name[k++] = (c >= 0x20 && c < 0x7F) ? (char) c : '?';
  }
  while (k > 0 && gear.name[k - 1] == ' ') k--;
  gear.name[k] = 0;
  if (k == 0) name_fallback();
  gear_changes++;
}

void tuh_mount_cb(uint8_t daddr) {
  gear.daddr = daddr;
  gear.mounted = true;
  gear.name[0] = 0;
  gear.name_state = 1;
  memset(bufs->name_buf, 0, sizeof bufs->name_buf);
  if (!tuh_descriptor_get_product_string(daddr, 0x0409, bufs->name_buf, sizeof bufs->name_buf, name_done, 0)) {
    name_fallback();
    gear.name_state = 2;
  }
  gear_changes++;
  arm_in();
}

void tuh_umount_cb(uint8_t daddr) {
  if (daddr != gear.daddr) return;
  midih_close(daddr);
  gear.daddr = 0;
  gear.mounted = false;
  gear.name[0] = 0;
  gear.name_state = 0;
  gear_changes++;
}

// --- what the firmware calls ------------------------------------------------------

void icap_gear_task(void) {
  tuh_task();
  arm_in();
  send_out();
}

uint32_t icap_gear_changes(void) { return gear_changes; }

int icap_gear_state(void) {
  // Bit 0: a device is mounted; bit 1: it has MIDI; bit 2: its name is known.
  return (gear.mounted ? 1 : 0) | (gear.midi ? 2 : 0) | (gear.name_state == 2 ? 4 : 0);
}

const char* icap_gear_name(void) { return gear.name; }

uint32_t icap_gear_read(uint8_t* buf, uint32_t n) {
  uint32_t got = 0;
  if (!bufs) return 0;
  while (got < n && rx_tail != rx_head) buf[got++] = bufs->rx_ring[rx_tail++ % GEAR_RX_RING];
  if (got) arm_in();
  return got;
}

uint32_t icap_gear_write(uint8_t const* buf, uint32_t n) {
  // Takes bytes while the queue has room for the packet each might make (one at
  // most); 0 with no MIDI device.
  if (!gear.midi || !gear.mounted) return 0;
  uint32_t i = 0;
  while (i < n && !tx_full()) write_byte(buf[i++]);
  send_out();
  return i;
}

bool icap_gear_ready(void) { return gear.midi && gear.mounted; }
