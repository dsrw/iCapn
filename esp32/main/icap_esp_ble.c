// iCap'n on the ESP32-S3: BLE MIDI, the wireless port (ESP32-S3.md). A BLE
// MIDI peripheral (the MMA/Apple spec's service and characteristic) on NimBLE:
// a computer, phone or tablet connects to it as to any Bluetooth MIDI device
// (macOS: Audio MIDI Setup, Bluetooth), and the editor finds it by its name,
// as it finds the USB port. It's how the editor reaches the pedal while USB
// is in gear mode.
//
// Only whole packets cross here: in, each write to the characteristic goes
// into a ring the pedal task takes from (`icap_esp_ble_take`, then the
// firmware's src/icaptain/ble_midi.nim undoes the packet); out, the firmware
// hands over packets it made and they go as notifications. NimBLE's host runs
// in its own task (and the controller on the first core); the pedal task only
// calls in to notify and to turn advertising on and off.

#include <string.h>
#include "sdkconfig.h"
#include "icap_esp.h"

#if !CONFIG_BT_NIMBLE_ENABLED
// No Bluetooth in this image (the QEMU test's: sdkconfig.qemu): no wireless port.
bool icap_esp_ble_init(const char* name) { (void) name; return false; }
void icap_esp_ble_enable(bool on) { (void) on; }
bool icap_esp_ble_ready(void) { return false; }
int icap_esp_ble_payload(void) { return 20; }
bool icap_esp_ble_notify(const uint8_t* data, uint32_t n) { (void) data; (void) n; return false; }
int icap_esp_ble_take(uint8_t* data, uint32_t max) { (void) data; (void) max; return 0; }
#else

#include "freertos/FreeRTOS.h"
#include "freertos/ringbuf.h"
#include "esp_log.h"
#include "nimble/nimble_port.h"
#include "nimble/nimble_port_freertos.h"
#include "host/ble_hs.h"
#include "host/util/util.h"
#include "services/gap/ble_svc_gap.h"
#include "services/gatt/ble_svc_gatt.h"

static const char* TAG = "icap-ble";

void ble_store_config_init(void);

// 03B80E5A-EDE8-4B33-A751-6CE34EC4C700, the BLE MIDI service (bytes reversed).
static const ble_uuid128_t midi_svc_uuid = BLE_UUID128_INIT(
  0x00, 0xC7, 0xC4, 0x4E, 0xE3, 0x6C, 0x51, 0xA7, 0x33, 0x4B, 0xE8, 0xED, 0x5A, 0x0E, 0xB8, 0x03);
// 7772E5DB-3868-4112-A1A9-F2669D106BF3, its MIDI I/O characteristic.
static const ble_uuid128_t midi_chr_uuid = BLE_UUID128_INIT(
  0xF3, 0x6B, 0x10, 0x9D, 0x66, 0xF2, 0xA9, 0xA1, 0x12, 0x41, 0x68, 0x38, 0xDB, 0xE5, 0x72, 0x77);

#define RX_RING_BYTES 4096

static uint16_t midi_handle;
static RingbufHandle_t rx_ring;
static uint8_t own_addr_type;
static volatile bool synced;                 // the host and controller are in step
static volatile bool want;                   // Wireless on: advertise, take a connection
static volatile uint16_t conn = BLE_HS_CONN_HANDLE_NONE;
static volatile bool subscribed;             // the central takes notifications
static volatile uint16_t mtu = 23;
static bool inited;

static void advertise(void);

// --- the characteristic ---------------------------------------------------------------

static int midi_access(uint16_t conn_handle, uint16_t attr_handle,
                       struct ble_gatt_access_ctxt* ctxt, void* arg) {
  (void) conn_handle; (void) attr_handle; (void) arg;
  switch (ctxt->op) {
    case BLE_GATT_ACCESS_OP_READ_CHR:
      return 0;                              // a read answers no MIDI (the spec)
    case BLE_GATT_ACCESS_OP_WRITE_CHR: {
      uint8_t buf[BLE_ATT_ATTR_MAX_LEN];
      uint16_t n = 0;
      if (ble_hs_mbuf_to_flat(ctxt->om, buf, sizeof buf, &n) != 0) return BLE_ATT_ERR_UNLIKELY;
      if (n > 0 && want) {
        if (xRingbufferSend(rx_ring, buf, n, 0) != pdTRUE)
          ESP_LOGW(TAG, "MIDI in dropped (%u bytes): the pedal isn't keeping up", n);
        icap_esp_wake();
      }
      return 0;
    }
    default:
      return BLE_ATT_ERR_UNLIKELY;
  }
}

static const struct ble_gatt_svc_def services[] = {
  {
    .type = BLE_GATT_SVC_TYPE_PRIMARY,
    .uuid = &midi_svc_uuid.u,
    .characteristics = (struct ble_gatt_chr_def[]) {
      {
        .uuid = &midi_chr_uuid.u,
        .access_cb = midi_access,
        .flags = BLE_GATT_CHR_F_READ | BLE_GATT_CHR_F_WRITE_NO_RSP | BLE_GATT_CHR_F_NOTIFY,
        .val_handle = &midi_handle,
      },
      { 0 },
    },
  },
  { 0 },
};

// --- the connection --------------------------------------------------------------------

static int gap_event(struct ble_gap_event* event, void* arg) {
  (void) arg;
  switch (event->type) {
    case BLE_GAP_EVENT_CONNECT:
      if (event->connect.status == 0) {
        conn = event->connect.conn_handle;
        subscribed = false;
        mtu = 23;
        ESP_LOGI(TAG, "connected");
        // A short interval, for latency: 11.25..15 ms (the central decides).
        struct ble_gap_upd_params p = {
          .itvl_min = 9, .itvl_max = 12, .latency = 0, .supervision_timeout = 200,
        };
        ble_gap_update_params(conn, &p);
        if (!want) ble_gap_terminate(conn, BLE_ERR_REM_USER_CONN_TERM);
      } else {
        advertise();
      }
      return 0;
    case BLE_GAP_EVENT_DISCONNECT:
      conn = BLE_HS_CONN_HANDLE_NONE;
      subscribed = false;
      ESP_LOGI(TAG, "disconnected (%d)", event->disconnect.reason);
      advertise();
      return 0;
    case BLE_GAP_EVENT_ADV_COMPLETE:
      advertise();
      return 0;
    case BLE_GAP_EVENT_SUBSCRIBE:
      if (event->subscribe.attr_handle == midi_handle) {
        subscribed = event->subscribe.cur_notify;
        icap_esp_wake();
      }
      return 0;
    case BLE_GAP_EVENT_MTU:
      mtu = event->mtu.value;
      return 0;
    case BLE_GAP_EVENT_REPEAT_PAIRING: {
      // A central that lost its bond and pairs again: forget the old one.
      struct ble_gap_conn_desc d;
      if (ble_gap_conn_find(event->repeat_pairing.conn_handle, &d) == 0) ble_store_util_delete_peer(&d.peer_id_addr);
      return BLE_GAP_REPEAT_PAIRING_RETRY;
    }
    default:
      return 0;
  }
}

static void advertise(void) {
  if (!synced || !want || conn != BLE_HS_CONN_HANDLE_NONE || ble_gap_adv_active()) return;
  struct ble_hs_adv_fields f = {0};
  f.flags = BLE_HS_ADV_F_DISC_GEN | BLE_HS_ADV_F_BREDR_UNSUP;
  f.uuids128 = (ble_uuid128_t*) &midi_svc_uuid;
  f.num_uuids128 = 1;
  f.uuids128_is_complete = 1;
  int rc = ble_gap_adv_set_fields(&f);
  if (rc == 0) {
    // The name in the scan response (the service's UUID fills most of the advertisement).
    struct ble_hs_adv_fields r = {0};
    const char* name = ble_svc_gap_device_name();
    r.name = (uint8_t*) name;
    r.name_len = strlen(name);
    r.name_is_complete = 1;
    rc = ble_gap_adv_rsp_set_fields(&r);
  }
  if (rc != 0) {
    ESP_LOGE(TAG, "advertising data: %d", rc);
    return;
  }
  struct ble_gap_adv_params p = {0};
  p.conn_mode = BLE_GAP_CONN_MODE_UND;
  p.disc_mode = BLE_GAP_DISC_MODE_GEN;
  p.itvl_min = BLE_GAP_ADV_ITVL_MS(30);
  p.itvl_max = BLE_GAP_ADV_ITVL_MS(60);
  rc = ble_gap_adv_start(own_addr_type, NULL, BLE_HS_FOREVER, &p, gap_event, NULL);
  if (rc != 0 && rc != BLE_HS_EALREADY) ESP_LOGE(TAG, "advertising: %d", rc);
}

static void on_sync(void) {
  ble_hs_util_ensure_addr(0);
  ble_hs_id_infer_auto(0, &own_addr_type);
  synced = true;
  advertise();
}

static void on_reset(int reason) {
  synced = false;
  ESP_LOGW(TAG, "host reset (%d)", reason);
}

static void host_task(void* arg) {
  (void) arg;
  nimble_port_run();            // returns only when the host is stopped
  nimble_port_freertos_deinit();
}

// --- what the HAL calls --------------------------------------------------------------------

bool icap_esp_ble_init(const char* name) {
  if (inited) return true;
  rx_ring = xRingbufferCreate(RX_RING_BYTES, RINGBUF_TYPE_NOSPLIT);
  if (!rx_ring) return false;
  esp_err_t e = nimble_port_init();
  if (e != ESP_OK) {
    ESP_LOGE(TAG, "NimBLE: %s", esp_err_to_name(e));
    return false;
  }
  ble_hs_cfg.sync_cb = on_sync;
  ble_hs_cfg.reset_cb = on_reset;
  ble_hs_cfg.store_status_cb = ble_store_util_status_rr;
  // Pairing, if a central asks (macOS may): Just Works, bonded, so it reconnects.
  ble_hs_cfg.sm_io_cap = BLE_SM_IO_CAP_NO_IO;
  ble_hs_cfg.sm_bonding = 1;
  ble_hs_cfg.sm_sc = 1;
  ble_hs_cfg.sm_our_key_dist = BLE_SM_PAIR_KEY_DIST_ENC | BLE_SM_PAIR_KEY_DIST_ID;
  ble_hs_cfg.sm_their_key_dist = BLE_SM_PAIR_KEY_DIST_ENC | BLE_SM_PAIR_KEY_DIST_ID;
  ble_svc_gap_init();
  ble_svc_gatt_init();
  int rc = ble_gatts_count_cfg(services);
  if (rc == 0) rc = ble_gatts_add_svcs(services);
  if (rc != 0) {
    ESP_LOGE(TAG, "GATT: %d", rc);
    return false;
  }
  ble_svc_gap_device_name_set(name);
  ble_att_set_preferred_mtu(BLE_ATT_MTU_MAX > 247 ? 247 : BLE_ATT_MTU_MAX);
  ble_store_config_init();
  nimble_port_freertos_init(host_task);
  inited = true;
  return true;
}

void icap_esp_ble_enable(bool on) {
  if (!inited) return;
  want = on;
  if (on) {
    advertise();
  } else {
    if (ble_gap_adv_active()) ble_gap_adv_stop();
    uint16_t c = conn;
    if (c != BLE_HS_CONN_HANDLE_NONE) ble_gap_terminate(c, BLE_ERR_REM_USER_CONN_TERM);
  }
}

bool icap_esp_ble_ready(void) {
  return inited && want && conn != BLE_HS_CONN_HANDLE_NONE && subscribed;
}

int icap_esp_ble_payload(void) {
  int m = mtu;
  return (m < 23 ? 23 : m) - 3;
}

bool icap_esp_ble_notify(const uint8_t* data, uint32_t n) {
  uint16_t c = conn;
  if (!inited || c == BLE_HS_CONN_HANDLE_NONE || !subscribed || n == 0) return false;
  struct os_mbuf* om = ble_hs_mbuf_from_flat(data, n);
  if (!om) return false;                    // out of buffers: again next pass
  return ble_gatts_notify_custom(c, midi_handle, om) == 0;   // (it takes the mbuf, either way)
}

int icap_esp_ble_take(uint8_t* data, uint32_t max) {
  if (!inited) return 0;
  size_t n = 0;
  uint8_t* item = xRingbufferReceive(rx_ring, &n, 0);
  if (!item) return 0;
  if (n > max) n = max;
  memcpy(data, item, n);
  vRingbufferReturnItem(rx_ring, item);
  return (int) n;
}

#endif  // CONFIG_BT_NIMBLE_ENABLED
