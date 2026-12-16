// iCap'n on the ESP32-S3: GPIO (footswitches, and waking the pedal task on
// their edges), the expression pedals on ADC1, the WS2812 chain on the RMT,
// and an encoder decoded in a GPIO interrupt (ESP32-S3.md).

#include <string.h>
#include "freertos/FreeRTOS.h"
#include "driver/gpio.h"
#include "driver/rmt_tx.h"
#include "esp_adc/adc_oneshot.h"
#include "esp_log.h"
#include "icap_esp.h"

static const char* TAG = "icap-io";

// --- GPIO ---------------------------------------------------------------------------

static bool isr_service;

static void wake_isr(void* arg) {
  (void) arg;
  icap_esp_wake_from_isr();
}

static void ensure_isr_service(void) {
  if (isr_service) return;
  esp_err_t e = gpio_install_isr_service(0);
  isr_service = e == ESP_OK || e == ESP_ERR_INVALID_STATE;   // (someone installed it already)
}

void icap_esp_pin_input(int pin, int pull, bool wake) {
  if (pin < 0 || !GPIO_IS_VALID_GPIO(pin)) return;
  gpio_config_t c = {
    .pin_bit_mask = 1ULL << pin,
    .mode = GPIO_MODE_INPUT,
    .pull_up_en = pull == 1 ? GPIO_PULLUP_ENABLE : GPIO_PULLUP_DISABLE,
    .pull_down_en = pull == 2 ? GPIO_PULLDOWN_ENABLE : GPIO_PULLDOWN_DISABLE,
    .intr_type = wake ? GPIO_INTR_ANYEDGE : GPIO_INTR_DISABLE,
  };
  gpio_config(&c);
  if (wake) {
    ensure_isr_service();
    if (isr_service) gpio_isr_handler_add(pin, wake_isr, NULL);
  }
}

bool icap_esp_pin_get(int pin) {
#ifdef ICAP_QEMU
  return true;      // the emulator's pins float: every input reads released (high)
#else
  return pin >= 0 && gpio_get_level(pin) != 0;
#endif
}

void icap_esp_pin_output(int pin, bool level) {
  if (pin < 0 || !GPIO_IS_VALID_OUTPUT_GPIO(pin)) return;
  gpio_reset_pin(pin);
  gpio_set_direction(pin, GPIO_MODE_OUTPUT);
  gpio_set_level(pin, level);
}

// --- ADC1, one-shot ----------------------------------------------------------------

#define ADC_PINS 4
static adc_oneshot_unit_handle_t adc1;
static struct { int pin; adc_channel_t ch; } adc_map[ADC_PINS];
static int adc_count;

bool icap_esp_adc_setup(int pin) {
#ifdef ICAP_QEMU
  (void) pin;
  return false;     // no ADC in the emulator: the jacks read 0
#endif
  adc_unit_t unit;
  adc_channel_t ch;
  if (adc_count >= ADC_PINS || adc_oneshot_io_to_channel(pin, &unit, &ch) != ESP_OK || unit != ADC_UNIT_1)
    return false;     // ADC2 is shared with the radio: ADC1's pins (GPIO 1..10) only
  if (!adc1) {
    adc_oneshot_unit_init_cfg_t u = { .unit_id = ADC_UNIT_1 };
    if (adc_oneshot_new_unit(&u, &adc1) != ESP_OK) { adc1 = NULL; return false; }
  }
  adc_oneshot_chan_cfg_t c = { .atten = ADC_ATTEN_DB_12, .bitwidth = ADC_BITWIDTH_12 };
  if (adc_oneshot_config_channel(adc1, ch, &c) != ESP_OK) return false;
  // Pulled down, so an unplugged jack reads a steady 0 (a pedal's pot overrides it).
  gpio_pullup_dis(pin);
  gpio_pulldown_en(pin);
  adc_map[adc_count].pin = pin;
  adc_map[adc_count].ch = ch;
  adc_count++;
  return true;
}

int icap_esp_adc_read(int pin) {
  for (int i = 0; i < adc_count; i++) {
    if (adc_map[i].pin != pin) continue;
    int raw = 0;
    if (adc_oneshot_read(adc1, adc_map[i].ch, &raw) != ESP_OK) return -1;
    return raw < 0 ? 0 : raw > 4095 ? 4095 : raw;
  }
  return -1;
}

// --- WS2812 on the RMT -------------------------------------------------------------
// 10 MHz ticks: a 0 is 0.3 us high, 0.9 low; a 1 is 0.9 high, 0.3 low (1.2 us a
// bit). The line rests low after a frame, which latches it; frames are a pass
// (milliseconds) apart, far more than the 280 us reset the newest parts want.

#define WS_MAX_BYTES (3 * 64)           // 64 pixels
static rmt_channel_handle_t ws_chan;
static rmt_encoder_handle_t ws_enc;
static uint8_t ws_buf[WS_MAX_BYTES];    // what's on its way (the RMT reads it as it goes)

bool icap_esp_ws2812_init(int pin) {
#ifdef ICAP_QEMU
  (void) pin;
  return false;     // no RMT in the emulator (the LEDs' colours are in the editor's stream)
#endif
  if (ws_chan || pin < 0) return ws_chan != NULL;
  rmt_tx_channel_config_t c = {
    .gpio_num = pin,
    .clk_src = RMT_CLK_SRC_DEFAULT,
    .resolution_hz = 10 * 1000 * 1000,
    .mem_block_symbols = 48,            // refilled from its interrupt (IRAM-safe: sdkconfig)
    .trans_queue_depth = 2,
  };
  if (rmt_new_tx_channel(&c, &ws_chan) != ESP_OK) {
    ESP_LOGE(TAG, "WS2812: no RMT channel on GPIO %d", pin);
    ws_chan = NULL;
    return false;
  }
  rmt_bytes_encoder_config_t e = {
    .bit0 = { .level0 = 1, .duration0 = 3, .level1 = 0, .duration1 = 9 },
    .bit1 = { .level0 = 1, .duration0 = 9, .level1 = 0, .duration1 = 3 },
    .flags.msb_first = 1,
  };
  if (rmt_new_bytes_encoder(&e, &ws_enc) != ESP_OK || rmt_enable(ws_chan) != ESP_OK) {
    ESP_LOGE(TAG, "WS2812: RMT setup failed");
    rmt_del_channel(ws_chan);
    ws_chan = NULL;
    return false;
  }
  return true;
}

void icap_esp_ws2812_show(const uint8_t* grb, uint32_t n) {
  if (!ws_chan) return;
  if (n > WS_MAX_BYTES) n = WS_MAX_BYTES;
  // The last frame must be out before its buffer's reused (it is, by now: a
  // pass is far longer than a frame).
  if (rmt_tx_wait_all_done(ws_chan, 20) != ESP_OK) return;
  memcpy(ws_buf, grb, n);
  rmt_transmit_config_t t = { .loop_count = 0 };
  rmt_transmit(ws_chan, ws_enc, ws_buf, n, &t);
}

// --- the encoder ----------------------------------------------------------------------

static int enc_a = -1, enc_b = -1, enc_push = -1;
static uint8_t enc_state;
static volatile int32_t enc_accum;
static volatile int32_t enc_presses;
static portMUX_TYPE enc_mux = portMUX_INITIALIZER_UNLOCKED;

// Gray-code transition sign, indexed (previous << 2) | new: +1 one way, -1 the
// other, 0 for no change or a skipped (both bits changed) sample.
static const int8_t ENC_STEP[16] = { 0, 1, -1, 0, -1, 0, 0, 1, 1, 0, 0, -1, 0, -1, 1, 0 };

static uint8_t enc_read_ab(void) {
  return (uint8_t) ((gpio_get_level(enc_a) ? 2 : 0) | (gpio_get_level(enc_b) ? 1 : 0));
}

static void enc_ab_isr(void* arg) {
  (void) arg;
  portENTER_CRITICAL_ISR(&enc_mux);
  uint8_t ab = enc_read_ab();
  enc_accum += ENC_STEP[((enc_state << 2) | ab) & 0x0F];
  enc_state = ab;
  portEXIT_CRITICAL_ISR(&enc_mux);
  icap_esp_wake_from_isr();
}

static void enc_push_isr(void* arg) {
  (void) arg;
  if (gpio_get_level(enc_push) == 0) {          // a press (active-low)
    portENTER_CRITICAL_ISR(&enc_mux);
    enc_presses++;
    portEXIT_CRITICAL_ISR(&enc_mux);
  }
  icap_esp_wake_from_isr();
}

void icap_esp_encoder_init(int a, int b, int push) {
  if (a < 0 || b < 0) return;
  enc_a = a; enc_b = b; enc_push = push;
  icap_esp_pin_input(a, 1, false);
  icap_esp_pin_input(b, 1, false);
  enc_state = enc_read_ab();
  ensure_isr_service();
  if (!isr_service) return;
  gpio_set_intr_type(a, GPIO_INTR_ANYEDGE);
  gpio_set_intr_type(b, GPIO_INTR_ANYEDGE);
  gpio_isr_handler_add(a, enc_ab_isr, NULL);
  gpio_isr_handler_add(b, enc_ab_isr, NULL);
  gpio_intr_enable(a);
  gpio_intr_enable(b);
  if (push >= 0) {
    icap_esp_pin_input(push, 1, false);
    gpio_set_intr_type(push, GPIO_INTR_ANYEDGE);
    gpio_isr_handler_add(push, enc_push_isr, NULL);
    gpio_intr_enable(push);
  }
}

int icap_esp_encoder_take(void) {
  portENTER_CRITICAL(&enc_mux);
  int v = enc_accum;
  enc_accum = 0;
  portEXIT_CRITICAL(&enc_mux);
  return v;
}

int icap_esp_encoder_presses_take(void) {
  portENTER_CRITICAL(&enc_mux);
  int v = enc_presses;
  enc_presses = 0;
  portEXIT_CRITICAL(&enc_mux);
  return v;
}
