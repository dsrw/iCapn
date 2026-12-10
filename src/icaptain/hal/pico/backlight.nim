## Display backlight: hardware PWM dimming (STD10: GP8, active-high, confirmed
## by the blpwm probe). ~1 kHz PWM, duty = brightness.

import ./sdk

var
  slice, chan: cuint
  ready = false

proc backlight_init*(pin: cuint) =
  ## Starts OFF: the app lights it after the first frame, so boot never shows
  ## the panel's pre-render garbage.
  gpio_set_function(pin, GPIO_FUNC_PWM)
  slice = pwm_gpio_to_slice_num(pin)
  chan = pwm_gpio_to_channel(pin)
  var cfg = pwm_get_default_config()
  pwm_config_set_clkdiv(addr cfg, 125.0)   # 125 MHz / 125 = 1 MHz counter clock
  pwm_config_set_wrap(addr cfg, 999)       # / 1000 counts => ~1 kHz PWM
  pwm_init(slice, addr cfg, true)
  pwm_set_chan_level(slice, chan, 0)
  ready = true

proc backlight_set*(percent: int) =
  ## 0..100; wrap is 999, so a level of 1000 (100%) is always-high.
  if ready:
    pwm_set_chan_level(slice, chan, uint16(clamp(percent, 0, 100) * 10))
