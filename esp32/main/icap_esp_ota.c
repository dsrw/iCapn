// iCap'n on the ESP32-S3: a new firmware over SysEx (SYSEX-DFU.md), into the
// OTA slot not running, and ESP-IDF's rollback for the Pico's "trial"
// (ESP32-S3.md, "Firmware updates"):
//
//   - BEGIN: esp_ota_begin on the other slot, sequential writes (each sector
//     erased as the data reaches it, so BEGIN's answer isn't held up by a
//     whole slot's erase);
//   - DATA: esp_ota_write, in order;
//   - COMMIT: esp_ota_end (ESP-IDF checks the image in flash: its header, its
//     checksum and SHA-256), then esp_ota_set_boot_partition;
//   - the restart boots it as PENDING_VERIFY (CONFIG_BOOTLOADER_APP_ROLLBACK_ENABLE).
//     The firmware confirms itself (esp_ota_mark_app_valid_cancel_rollback) once
//     something talks to it, or after 30 s (io_core's TRIAL_CONFIRM_MS). If it
//     restarts first (a crash, or the task watchdog fed only while on trial),
//     the bootloader goes back to the one it had.
//
// The Nim side (src/icaptain/dfu/receive_esp32.nim) keeps the running CRC and
// checks the image is the ESP32-S3's before anything's written.

#include <string.h>
#include "esp_log.h"
#include "esp_ota_ops.h"
#include "esp_partition.h"
#include "esp_task_wdt.h"
#include "icap_esp.h"

static const char* TAG = "icap-ota";

static esp_ota_handle_t ota;
static const esp_partition_t* ota_to;

uint32_t icap_esp_ota_slot_len(void) {
  const esp_partition_t* p = esp_ota_get_next_update_partition(NULL);
  return p ? p->size : 0;
}

int icap_esp_ota_running_slot(void) {
  const esp_partition_t* p = esp_ota_get_running_partition();
  return p && p->subtype == ESP_PARTITION_SUBTYPE_APP_OTA_1 ? 1 : 0;
}

bool icap_esp_ota_pending(void) {
  esp_ota_img_states_t s;
  return esp_ota_get_state_partition(esp_ota_get_running_partition(), &s) == ESP_OK &&
         s == ESP_OTA_IMG_PENDING_VERIFY;
}

bool icap_esp_ota_confirm(void) {
  esp_err_t e = esp_ota_mark_app_valid_cancel_rollback();
  if (e != ESP_OK) ESP_LOGW(TAG, "confirming: %s", esp_err_to_name(e));
  else ESP_LOGI(TAG, "this firmware is confirmed");
  return e == ESP_OK;
}

void icap_esp_ota_abort(void) {
  if (ota) esp_ota_abort(ota);
  ota = 0;
}

bool icap_esp_ota_begin(void) {
  icap_esp_ota_abort();
  ota_to = esp_ota_get_next_update_partition(NULL);
  if (!ota_to) return false;
  esp_err_t e = esp_ota_begin(ota_to, OTA_WITH_SEQUENTIAL_WRITES, &ota);
  if (e != ESP_OK) {
    ESP_LOGE(TAG, "begin: %s", esp_err_to_name(e));
    ota = 0;
    return false;
  }
  ESP_LOGI(TAG, "receiving a firmware into %s", ota_to->label);
  return true;
}

bool icap_esp_ota_write(const uint8_t* data, uint32_t n) {
  if (!ota) return false;
  esp_err_t e = esp_ota_write(ota, data, n);
  if (e != ESP_OK) {
    ESP_LOGE(TAG, "write: %s", esp_err_to_name(e));
    icap_esp_ota_abort();
    return false;
  }
  return true;
}

bool icap_esp_ota_finish(void) {
  if (!ota) return false;
  esp_err_t e = esp_ota_end(ota);        // (frees the handle, whatever it says)
  ota = 0;
  if (e == ESP_OK) e = esp_ota_set_boot_partition(ota_to);
  if (e != ESP_OK) {
    ESP_LOGE(TAG, "the new firmware: %s", esp_err_to_name(e));
    return false;
  }
  ESP_LOGI(TAG, "a new firmware in %s, to boot on trial", ota_to->label);
  return true;
}

// --- the watchdog: while a new firmware is on trial, a hang restarts it ---------------

static bool wdt_on;

void icap_esp_wdt_feed(void) {
  if (!wdt_on) wdt_on = esp_task_wdt_add(NULL) == ESP_OK;
  if (wdt_on) esp_task_wdt_reset();
}

void icap_esp_wdt_stop(void) {
  if (wdt_on) esp_task_wdt_delete(NULL);
  wdt_on = false;
}
