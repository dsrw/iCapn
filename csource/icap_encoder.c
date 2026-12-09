#include "icap_encoder.h"
#include "hardware/gpio.h"
#include "hardware/sync.h"

static uint s_pin_a, s_pin_b;
static uint8_t s_state;          // last (A<<1)|B
static volatile int s_accum;     // signed quarter-step accumulator
static uint s_push_pin;
static bool s_push_has = false;
static volatile int s_push_edges;  // press edges (active-low falling) since last take

// Gray-code transition sign, indexed by (prev_state << 2) | new_state.
// +1 = CW, -1 = CCW, 0 = no change or an invalid (both-bits-changed) sample.
static const int8_t s_table[16] = {
    0, 1, -1, 0, -1, 0, 0, 1, 1, 0, 0, -1, 0, -1, 1, 0
};

static inline uint8_t read_ab(void) {
    return (uint8_t)((gpio_get(s_pin_a) ? 2 : 0) | (gpio_get(s_pin_b) ? 1 : 0));
}

static void enc_irq(uint gpio, uint32_t events) {
    // The push button shares this bank-wide callback. Count its press edges
    // (active-low => falling) so a fast double-click isn't lost between the slow
    // main-loop samples.
    if (s_push_has && gpio == s_push_pin) {
        if (events & GPIO_IRQ_EDGE_FALL) s_push_edges++;
        return;
    }
    uint8_t ab = read_ab();
    int idx = ((s_state << 2) | ab) & 0x0F;
    s_accum += s_table[idx];
    s_state = ab;
}

void icap_encoder_init(uint pin_a, uint pin_b) {
    s_pin_a = pin_a;
    s_pin_b = pin_b;
    s_state = read_ab();
    s_accum = 0;
    // One shared callback decodes both pins; enable both-edge IRQs on each.
    gpio_set_irq_enabled_with_callback(
        pin_a, GPIO_IRQ_EDGE_RISE | GPIO_IRQ_EDGE_FALL, true, enc_irq);
    gpio_set_irq_enabled(
        pin_b, GPIO_IRQ_EDGE_RISE | GPIO_IRQ_EDGE_FALL, true);
}

int icap_encoder_read(void) {
    uint32_t ints = save_and_disable_interrupts();
    int v = s_accum;
    s_accum = 0;
    restore_interrupts(ints);
    return v;
}

void icap_encoder_push_init(uint push_pin) {
    // Call AFTER icap_encoder_init (which installs the shared bank callback).
    s_push_pin = push_pin;
    s_push_has = true;
    s_push_edges = 0;
    gpio_init(push_pin);
    gpio_set_dir(push_pin, false);   // input
    gpio_pull_up(push_pin);          // active-low button
    gpio_set_irq_enabled(push_pin, GPIO_IRQ_EDGE_RISE | GPIO_IRQ_EDGE_FALL, true);
}

int icap_encoder_push_take(void) {
    uint32_t ints = save_and_disable_interrupts();
    int v = s_push_edges;
    s_push_edges = 0;
    restore_interrupts(ints);
    return v;
}
