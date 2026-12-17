## Rotary encoder: quadrature decoded in a GPIO IRQ (the main loop is far too
## slow to poll a detented encoder without aliasing), plus the push button's
## press edges counted in the same IRQ so a fast double-click isn't lost
## between main-loop samples.

import ./sdk

var
  pin_a, pin_b, push_pin: cuint
  state: uint8                  # last (A shl 1) or B
  accum {.volatile.}: int32     # signed quarter-steps since the last read
  has_push = false
  push_edges {.volatile.}: int32  # press edges (active-low => falling)

const STEP: array[16, int8] = [0'i8, 1, -1, 0, -1, 0, 0, 1, 1, 0, 0, -1, 0, -1, 1, 0]
  ## Gray-code transition sign, indexed (prev shl 2) or new: +1 CW, -1 CCW, 0
  ## for no change or an invalid (both-bits-changed) sample.

{.push overflow_checks: off, range_checks: off, bound_checks: off.}

proc read_ab(): uint8 {.inline.} =
  (if gpio_get(pin_a): 2'u8 else: 0'u8) or (if gpio_get(pin_b): 1'u8 else: 0'u8)

proc enc_irq(gpio: cuint, events: uint32) {.cdecl.} =
  # One bank-wide callback serves A, B and the push button.
  if has_push and gpio == push_pin:
    if (events and GPIO_IRQ_EDGE_FALL) != 0: push_edges = push_edges + 1
    return
  let ab = read_ab()
  accum = accum + STEP[((state shl 2) or ab) and 0x0F]
  state = ab

{.pop.}

proc encoder_init*(a, b: cuint) =
  pin_a = a; pin_b = b
  state = read_ab()
  accum = 0
  const BOTH = GPIO_IRQ_EDGE_RISE or GPIO_IRQ_EDGE_FALL
  gpio_set_irq_enabled_with_callback(a, BOTH, true, enc_irq)
  gpio_set_irq_enabled(b, BOTH, true)

proc encoder_push_init*(pin: cuint) =
  ## Call after encoder_init (which installs the shared bank callback).
  push_pin = pin
  has_push = true
  push_edges = 0
  gpio_init(pin); gpio_set_dir(pin, false); gpio_pull_up(pin)
  gpio_set_irq_enabled(pin, GPIO_IRQ_EDGE_RISE or GPIO_IRQ_EDGE_FALL, true)

proc encoder_read*(): int =
  ## Quarter-steps since the last read (and reset).
  let saved = save_and_disable_interrupts()
  result = int(accum); accum = 0
  restore_interrupts(saved)

proc encoder_push_take*(): int =
  ## Press edges since the last take (and reset).
  let saved = save_and_disable_interrupts()
  result = int(push_edges); push_edges = 0
  restore_interrupts(saved)
