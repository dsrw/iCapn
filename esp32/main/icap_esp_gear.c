// iCap'n on the ESP32-S3 as the USB host of one USB-MIDI device (gear mode,
// USB-HOST.md), on ESP-IDF's USB host library: the ESP32-S3 counterpart of the
// Pico's csource/icap_midi_host.c (a TinyUSB class driver there), and the same
// behaviour:
//
//   - the first MIDI Streaming interface (audio class, subclass 3) a device
//     has, its bulk (or interrupt) IN and OUT endpoints;
//   - MIDI in: USB-MIDI event packets taken apart into a MIDI byte stream
//     (every cable merged) in a ring the firmware reads (`icap_gear_read`); the
//     IN transfer is re-armed only while the ring has room for a whole
//     packet's worth, so a device faster than the pedal is NAKed, not dropped;
//   - MIDI out: a byte stream put into event packets on cable 0
//     (`icap_gear_write`), queued and sent a transfer at a time;
//   - the device's name: its product string, else "USB vid:pid".
//
// The library's own events (enumeration) run in a small task of their own
// ("usb_lib", as ESP-IDF's examples do); this client's events and its
// transfers' callbacks run in the pedal task (`icap_gear_task`, every pass),
// so the rings have one task on each side of nothing.
//
// One device, no hub. The native port's 5 V comes from the board (the
// DevKitC's USB-OTG jumper), not from a pin of ours (ESP32-S3.md).

#include <string.h>
#include <stdio.h>
#include "freertos/FreeRTOS.h"
#include "freertos/task.h"
#include "esp_log.h"
#include "esp_intr_alloc.h"
#include "usb/usb_host.h"
#include "icap_esp.h"

static const char* TAG = "icap-gear";

#define GEAR_RX_RING 512       // MIDI in, as bytes (a power of two)
#define GEAR_TX_PACKETS 64     // MIDI out, as event packets (a power of two)
#define GEAR_EP_SIZE 64        // a full-speed bulk packet: 16 event packets

typedef struct {
  usb_device_handle_t dev;     // the opened device (NULL: none)
  uint8_t new_addr;            // a device to open (0: none)
  bool gone;                   // ...it's been taken away: close once the transfers are back
  bool midi;                   // it has a MIDI interface we claimed
  uint8_t itf;                 // ...which one
  uint8_t ep_in, ep_out;       // its endpoints (0: none)
  uint16_t in_size, out_size;  // their packet sizes
  usb_transfer_t* xin;
  usb_transfer_t* xout;
  bool in_busy, out_busy;      // a transfer's out (submitted, not called back yet)
  char name[32];               // its product string ("": none yet)
} gear_t;

static gear_t gear;
static usb_host_client_handle_t client;
static bool started;
static uint32_t changes;       // bumped on every mount, name and unmount

static uint8_t rx_ring[GEAR_RX_RING];
static uint32_t rx_head, rx_tail;          // bytes written / read
static uint8_t tx_q[GEAR_TX_PACKETS][4];
static uint32_t tx_head, tx_tail;          // packets queued / sent

// --- MIDI out: a byte stream into event packets (as icap_midi_host.c) ---------------

static uint8_t w_msg[3];
static uint8_t w_have, w_want, w_running;
static bool w_sysex;

static bool tx_full(void) { return tx_head - tx_tail >= GEAR_TX_PACKETS; }

static void tx_put(uint8_t cin, uint8_t b0, uint8_t b1, uint8_t b2) {
  uint8_t* p = tx_q[tx_head % GEAR_TX_PACKETS];
  p[0] = cin & 0x0F;          // cable 0
  p[1] = b0; p[2] = b1; p[3] = b2;
  tx_head++;
}

static uint8_t common_len(uint8_t status) {
  switch (status) {
    case 0xF1: case 0xF3: return 2;
    case 0xF2: return 3;
    case 0xF6: return 1;
    default: return 0;
  }
}

static void write_byte(uint8_t b) {
  if (b >= 0xF8) { tx_put(0xF, b, 0, 0); return; }        // real time: on its own
  if (b & 0x80) {
    if (b == 0xF7 && w_sysex) {
      w_msg[w_have++] = b;
      uint8_t cin = (uint8_t) (0x4 + w_have);             // 0x5, 0x6, 0x7
      tx_put(cin, w_msg[0], w_have > 1 ? w_msg[1] : 0, w_have > 2 ? w_msg[2] : 0);
      w_have = 0;
      w_sysex = false;
      return;
    }
    w_sysex = false;
    w_have = 0;
    if (b == 0xF0) { w_sysex = true; w_msg[w_have++] = b; w_running = 0; return; }
    if (b >= 0xF0) {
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
  if (w_sysex) {
    w_msg[w_have++] = b;
    if (w_have == 3) { tx_put(0x4, w_msg[0], w_msg[1], w_msg[2]); w_have = 0; }
    return;
  }
  if (w_have == 0) {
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

// --- MIDI in: event packets into a byte stream ---------------------------------------

static const uint8_t cin_len[16] = { 0, 0, 2, 3, 3, 1, 2, 3, 3, 3, 3, 3, 2, 2, 3, 1 };

static uint32_t rx_room(void) { return GEAR_RX_RING - (rx_head - rx_tail); }

static void rx_packets(const uint8_t* p, int n) {
  for (int i = 0; i + 4 <= n; i += 4) {
    uint8_t len = cin_len[p[i] & 0x0F];
    if (p[i] == 0 && p[i + 1] == 0) continue;           // padding
    for (uint8_t k = 0; k < len && rx_room() > 0; k++)
      rx_ring[rx_head++ % GEAR_RX_RING] = p[i + 1 + k];
  }
  if (n > 0) icap_esp_wake();
}

// --- transfers ---------------------------------------------------------------------

static void in_done(usb_transfer_t* x) {
  gear.in_busy = false;
  if (x->status == USB_TRANSFER_STATUS_COMPLETED) rx_packets(x->data_buffer, x->actual_num_bytes);
}

static void out_done(usb_transfer_t* x) {
  (void) x;
  gear.out_busy = false;
}

static void arm_in(void) {
  if (!gear.midi || gear.gone || gear.in_busy || !gear.xin) return;
  if (rx_room() < GEAR_EP_SIZE / 4 * 3) return;          // no room for a whole packet: NAK it
  gear.xin->num_bytes = gear.in_size;                    // (a multiple of its packet size)
  if (usb_host_transfer_submit(gear.xin) == ESP_OK) gear.in_busy = true;
}

static void send_out(void) {
  if (!gear.midi || gear.gone || gear.out_busy || !gear.xout || tx_head == tx_tail) return;
  int n = 0;
  uint32_t tail = tx_tail;
  while (tail != tx_head && n + 4 <= gear.out_size) {
    memcpy(gear.xout->data_buffer + n, tx_q[tail % GEAR_TX_PACKETS], 4);
    tail++;
    n += 4;
  }
  gear.xout->num_bytes = n;
  if (usb_host_transfer_submit(gear.xout) == ESP_OK) {
    gear.out_busy = true;
    tx_tail = tail;
  }
}

// --- a device: opening it, its MIDI interface, its name; closing it ---------------------

static void set_name(void) {
  usb_device_info_t info;
  gear.name[0] = 0;
  if (usb_host_device_info(gear.dev, &info) == ESP_OK && info.str_desc_product) {
    // A string descriptor: its length and type, then UTF-16LE. Kept as ASCII.
    const usb_str_desc_t* s = info.str_desc_product;
    int chars = (s->bLength - 2) / 2;
    int k = 0;
    for (int i = 0; i < chars && k + 1 < (int) sizeof gear.name; i++) {
      uint16_t c = s->wData[i];
      gear.name[k++] = (c >= 0x20 && c < 0x7F) ? (char) c : '?';
    }
    while (k > 0 && gear.name[k - 1] == ' ') k--;
    gear.name[k] = 0;
  }
  if (gear.name[0] == 0) {
    const usb_device_desc_t* d;
    if (usb_host_get_device_descriptor(gear.dev, &d) == ESP_OK)
      snprintf(gear.name, sizeof gear.name, "USB %04x:%04x", d->idVendor, d->idProduct);
    else
      snprintf(gear.name, sizeof gear.name, "USB device");
  }
}

static void find_midi(void) {
  // The first MIDI Streaming interface with endpoints, and its bulk (or
  // interrupt) IN and OUT endpoints.
  const usb_config_desc_t* cfg;
  if (usb_host_get_active_config_descriptor(gear.dev, &cfg) != ESP_OK) return;
  const uint8_t* p = (const uint8_t*) cfg;
  const uint8_t* end = p + cfg->wTotalLength;
  bool in_ms = false;
  uint8_t itf = 0, alt = 0;
  uint8_t ep_in = 0, ep_out = 0;
  uint16_t in_size = 0, out_size = 0;
  while (p + 2 <= end && p[0] >= 2 && p + p[0] <= end) {
    if (p[1] == USB_B_DESCRIPTOR_TYPE_INTERFACE) {
      const usb_intf_desc_t* d = (const usb_intf_desc_t*) p;
      if (ep_in || ep_out) break;                       // (the first one with endpoints)
      in_ms = d->bInterfaceClass == USB_CLASS_AUDIO && d->bInterfaceSubClass == 3;
      itf = d->bInterfaceNumber;
      alt = d->bAlternateSetting;
    } else if (in_ms && p[1] == USB_B_DESCRIPTOR_TYPE_ENDPOINT) {
      const usb_ep_desc_t* e = (const usb_ep_desc_t*) p;
      uint8_t type = e->bmAttributes & USB_BM_ATTRIBUTES_XFERTYPE_MASK;
      if (type == USB_BM_ATTRIBUTES_XFER_BULK || type == USB_BM_ATTRIBUTES_XFER_INT) {
        uint16_t mps = USB_EP_DESC_GET_MPS(e);
        if ((e->bEndpointAddress & USB_B_ENDPOINT_ADDRESS_EP_DIR_MASK) && !ep_in) {
          ep_in = e->bEndpointAddress; in_size = mps;
        } else if (!(e->bEndpointAddress & USB_B_ENDPOINT_ADDRESS_EP_DIR_MASK) && !ep_out) {
          ep_out = e->bEndpointAddress; out_size = mps;
        }
      }
    }
    p += p[0];
  }
  if (!ep_in && !ep_out) return;
  if (usb_host_interface_claim(client, gear.dev, itf, alt) != ESP_OK) {
    ESP_LOGW(TAG, "couldn't claim the MIDI interface %d", itf);
    return;
  }
  gear.itf = itf;
  gear.ep_in = ep_in;
  gear.ep_out = ep_out;
  gear.in_size = in_size > GEAR_EP_SIZE || in_size == 0 ? GEAR_EP_SIZE : in_size;
  gear.out_size = out_size > GEAR_EP_SIZE || out_size == 0 ? GEAR_EP_SIZE : out_size;
  if (ep_in && usb_host_transfer_alloc(GEAR_EP_SIZE, 0, &gear.xin) == ESP_OK) {
    gear.xin->device_handle = gear.dev;
    gear.xin->bEndpointAddress = ep_in;
    gear.xin->callback = in_done;
  }
  if (ep_out && usb_host_transfer_alloc(GEAR_EP_SIZE, 0, &gear.xout) == ESP_OK) {
    gear.xout->device_handle = gear.dev;
    gear.xout->bEndpointAddress = ep_out;
    gear.xout->callback = out_done;
  }
  gear.midi = true;
}

static void open_device(uint8_t addr) {
  if (usb_host_device_open(client, addr, &gear.dev) != ESP_OK) {
    gear.dev = NULL;
    return;
  }
  gear.gone = false;
  set_name();
  find_midi();
  rx_head = rx_tail = tx_head = tx_tail = 0;
  w_have = 0; w_sysex = false; w_running = 0;
  changes++;
  ESP_LOGI(TAG, "attached: %s%s", gear.name, gear.midi ? "" : " (not MIDI)");
  icap_esp_wake();
}

static void close_device(void) {
  // Once its transfers are back (a device taken away returns them, failed).
  if (gear.in_busy || gear.out_busy) return;
  if (gear.xin) usb_host_transfer_free(gear.xin);
  if (gear.xout) usb_host_transfer_free(gear.xout);
  if (gear.midi) usb_host_interface_release(client, gear.dev, gear.itf);
  usb_host_device_close(client, gear.dev);
  memset(&gear, 0, sizeof gear);
  rx_head = rx_tail = tx_head = tx_tail = 0;
  changes++;
  ESP_LOGI(TAG, "detached");
  icap_esp_wake();
}

static void client_event(const usb_host_client_event_msg_t* msg, void* arg) {
  (void) arg;
  switch (msg->event) {
    case USB_HOST_CLIENT_EVENT_NEW_DEV:
      if (!gear.dev) gear.new_addr = msg->new_dev.address;   // (one device: the first)
      break;
    case USB_HOST_CLIENT_EVENT_DEV_GONE:
      if (gear.dev && msg->dev_gone.dev_hdl == gear.dev) gear.gone = true;
      break;
    default:
      break;
  }
}

// --- the library's task ----------------------------------------------------------------

static void lib_task(void* arg) {
  (void) arg;
  for (;;) {
    uint32_t flags = 0;
    usb_host_lib_handle_events(portMAX_DELAY, &flags);
  }
}

bool icap_gear_start(void) {
  if (started) return true;
  usb_host_config_t host = { .skip_phy_setup = false, .intr_flags = ESP_INTR_FLAG_LEVEL1 };
  esp_err_t e = usb_host_install(&host);
  if (e != ESP_OK) {
    ESP_LOGE(TAG, "USB host: %s", esp_err_to_name(e));
    return false;
  }
  xTaskCreatePinnedToCore(lib_task, "usb_lib", 4096, NULL, 6, NULL, 0);
  usb_host_client_config_t c = {
    .is_synchronous = false,
    .max_num_event_msg = 5,
    .async = { .client_event_callback = client_event, .callback_arg = NULL },
  };
  e = usb_host_client_register(&c, &client);
  if (e != ESP_OK) {
    ESP_LOGE(TAG, "USB host client: %s", esp_err_to_name(e));
    return false;
  }
  started = true;
  return true;
}

void icap_gear_task(void) {
  if (!started) return;
  usb_host_client_handle_events(client, 0);   // events and the transfers' callbacks, here
  if (gear.new_addr && !gear.dev) {
    uint8_t a = gear.new_addr;
    gear.new_addr = 0;
    open_device(a);
  }
  if (gear.dev && gear.gone) close_device();
  arm_in();
  send_out();
}

uint32_t icap_gear_changes(void) { return changes; }

int icap_gear_state(void) {
  return (gear.dev ? 1 : 0) | (gear.midi ? 2 : 0) | (gear.dev && gear.name[0] ? 4 : 0);
}

const char* icap_gear_name(void) { return gear.name; }

bool icap_gear_ready(void) { return gear.dev && gear.midi && !gear.gone && gear.ep_out; }

uint32_t icap_gear_read(uint8_t* buf, uint32_t n) {
  uint32_t got = 0;
  while (got < n && rx_tail != rx_head) buf[got++] = rx_ring[rx_tail++ % GEAR_RX_RING];
  if (got) arm_in();
  return got;
}

uint32_t icap_gear_write(const uint8_t* buf, uint32_t n) {
  if (!icap_gear_ready()) return 0;
  uint32_t i = 0;
  while (i < n && !tx_full()) write_byte(buf[i++]);
  send_out();
  return i;
}
