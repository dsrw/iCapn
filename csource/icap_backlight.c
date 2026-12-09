// iCap'n display backlight control — hardware PWM dimming on the RP2040.
// STD10 backlight = GP8, active-high (confirmed by the blpwm probe). ~1 kHz PWM,
// duty = brightness. Clean-room (SDK PWM API only).

#include "hardware/pwm.h"
#include "hardware/gpio.h"
#include "icap_backlight.h"

static uint s_slice, s_chan;
static bool s_ready = false;

void icap_backlight_init(uint pin) {
    gpio_set_function(pin, GPIO_FUNC_PWM);
    s_slice = pwm_gpio_to_slice_num(pin);
    s_chan  = pwm_gpio_to_channel(pin);

    pwm_config cfg = pwm_get_default_config();
    pwm_config_set_clkdiv(&cfg, 125.0f);  // 125 MHz / 125 = 1 MHz counter clock
    pwm_config_set_wrap(&cfg, 999);        // / 1000 counts => ~1 kHz PWM
    pwm_init(s_slice, &cfg, true);

    pwm_set_chan_level(s_slice, s_chan, 0);  // start OFF; the app lights it after
                                             // the first frame so boot shows no
                                             // pre-render panel garbage
    s_ready = true;
}

void icap_backlight_set(uint8_t percent) {
    if (!s_ready) return;
    if (percent > 100) percent = 100;
    // wrap=999, so a level of 1000 (=100%) is always-high; 0 is off.
    pwm_set_chan_level(s_slice, s_chan, (uint16_t)percent * 10);
}
