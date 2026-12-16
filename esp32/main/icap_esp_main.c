// iCap'n on the ESP32-S3: the start, the pedal task, its sleep and waking,
// storage and the chip (ESP32-S3.md).
//
// app_main starts one task, the pedal's, on the second core (APP_CPU; the
// first runs the Bluetooth controller and NimBLE's host). It runs the Nim
// firmware (NimMain runs src/icaptain.nim's top level, whose main never
// returns): core0's I/O pass and core1's UI pass in turn, then a park until
// the next pace tick or something wakes it (a footswitch edge, MIDI in over
// USB or BLE, a USB event).

#include <stdio.h>
#include <string.h>
#include "freertos/FreeRTOS.h"
#include "freertos/task.h"
#include "esp_timer.h"
#include "esp_system.h"
#include "esp_mac.h"
#include "esp_log.h"
#include "nvs_flash.h"
#include "nvs.h"
#include "icap_esp.h"

static const char* TAG = "icap";

#define PEDAL_STACK (32 * 1024)   // Nim's code is stack-hungry in places (the Pico's core0 has 8 KB)
#define PEDAL_PRIORITY 5          // above idle, below the USB/BLE stacks' own tasks

static TaskHandle_t pedal_task;
static portMUX_TYPE mailbox_mux = portMUX_INITIALIZER_UNLOCKED;

extern void NimMain(void);

// --- time and waking -------------------------------------------------------------

uint64_t icap_esp_time_us(void) { return (uint64_t) esp_timer_get_time(); }

void icap_esp_wait_ms(uint32_t ms) {
  TickType_t t = pdMS_TO_TICKS(ms);
  ulTaskNotifyTake(pdTRUE, t > 0 ? t : 1);
}

void icap_esp_wake(void) {
  if (pedal_task && xTaskGetCurrentTaskHandle() != pedal_task) xTaskNotifyGive(pedal_task);
}

void icap_esp_wake_from_isr(void) {
  if (!pedal_task) return;
  BaseType_t woken = pdFALSE;
  vTaskNotifyGiveFromISR(pedal_task, &woken);
  portYIELD_FROM_ISR(woken);
}

void icap_esp_lock(void) { portENTER_CRITICAL(&mailbox_mux); }
void icap_esp_unlock(void) { portEXIT_CRITICAL(&mailbox_mux); }

// --- storage: NVS, namespace "icapn" ------------------------------------------------

static nvs_handle_t store;
static bool store_open;

static bool store_ready(void) {
  if (store_open) return true;
  store_open = nvs_open("icapn", NVS_READWRITE, &store) == ESP_OK;
  return store_open;
}

bool icap_esp_store_put(const char* key, const uint8_t* data, uint32_t n) {
  if (!store_ready()) return false;
  esp_err_t e;
  if (n == 0) {
    e = nvs_erase_key(store, key);
    if (e == ESP_ERR_NVS_NOT_FOUND) e = ESP_OK;
  } else {
    e = nvs_set_blob(store, key, data, n);
  }
  if (e == ESP_OK) e = nvs_commit(store);
  if (e != ESP_OK) ESP_LOGW(TAG, "store %s: %s", key, esp_err_to_name(e));
  return e == ESP_OK;
}

int icap_esp_store_size(const char* key) {
  if (!store_ready()) return -1;
  size_t n = 0;
  if (nvs_get_blob(store, key, NULL, &n) != ESP_OK) return -1;
  return (int) n;
}

bool icap_esp_store_get(const char* key, uint8_t* data, uint32_t n) {
  if (!store_ready()) return false;
  size_t len = n;
  return nvs_get_blob(store, key, data, &len) == ESP_OK && len == n;
}

// --- the chip ---------------------------------------------------------------------

void icap_esp_unique_id(uint8_t* id) {
  // The factory MAC (eFuse), then "S3": 8 bytes, as the RP2040's flash ID.
  uint8_t mac[6] = {0};
  esp_efuse_mac_get_default(mac);
  memcpy(id, mac, 6);
  id[6] = 'S';
  id[7] = '3';
}

void icap_esp_restart(void) { esp_restart(); }

void icap_esp_log(const char* text) {
  fputs(text, stdout);
  fflush(stdout);
}

// --- the start ---------------------------------------------------------------------

static void pedal_main(void* arg) {
  (void) arg;
  NimMain();                  // src/icaptain.nim's main: never returns
  vTaskDelete(NULL);
}

void app_main(void) {
  esp_err_t e = nvs_flash_init();
  if (e == ESP_ERR_NVS_NO_FREE_PAGES || e == ESP_ERR_NVS_NEW_VERSION_FOUND) {
    // NVS's layout changed (a much newer IDF) or it's full: start it over.
    ESP_LOGW(TAG, "NVS: %s, erasing it", esp_err_to_name(e));
    nvs_flash_erase();
    e = nvs_flash_init();
  }
  if (e != ESP_OK) ESP_LOGE(TAG, "NVS: %s (the config won't be kept)", esp_err_to_name(e));
  xTaskCreatePinnedToCore(pedal_main, "pedal", PEDAL_STACK, NULL, PEDAL_PRIORITY, &pedal_task, 1);
}
