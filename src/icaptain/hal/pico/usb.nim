## USB: TinyUSB device stack (CDC debug serial + one USB-MIDI port). The
## descriptors and TinyUSB config stay in C (csource/usb_descriptors.c,
## tusb_config.h): that's the form TinyUSB expects.

import ./sdk
import ./recovery   # the bootloader escape hatches (exported C symbols)

proc usb_init*() =
  ## Enumeration must be serviced promptly after the pull-up goes on, and the
  ## main loop only pumps the stack once per pass, so pump it here until the
  ## host has configured us. Capped so a standalone (no-host) boot starts fast.
  tusb_init()
  let deadline = make_timeout_time_ms(400)
  while not tud_mounted() and not time_reached(deadline):
    tud_task()
    sleep_ms(1)

proc usb_task*() = tud_task()

proc midi_write*(data: openArray[uint8]) =
  ## The TX FIFO is small (CFG_TUD_MIDI_TX_BUFSIZE) and a write takes only
  ## what fits, so pump the stack until a long SysEx reply is all out (or the
  ## host stops reading).
  if data.len == 0 or not tud_midi_mounted(): return
  var sent = 0
  let deadline = make_timeout_time_ms(100)
  while sent < data.len and tud_midi_mounted():
    let n = int(tud_midi_stream_write(0, unsafe_addr data[sent], uint32(data.len - sent)))
    sent += n
    if sent < data.len:
      if time_reached(deadline): break
      tud_task()

proc midi_read*(buf: var openArray[uint8]): int =
  ## Drain up to buf.len bytes of incoming USB-MIDI stream; returns the count.
  if not tud_midi_mounted(): return 0
  while result < buf.len and tud_midi_available() > 0:
    let got = tud_midi_stream_read(addr buf[result], uint32(buf.len - result))
    if got == 0: break
    result += int(got)

proc cdc_write*(text: string) =
  if text.len > 0 and tud_cdc_connected():
    tud_cdc_write(unsafe_addr text[0], uint32(text.len))
    tud_cdc_write_flush()
