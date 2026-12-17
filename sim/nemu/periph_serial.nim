# FIFOs (utils/fifo.ts), the UARTs (uart.ts), the SPIs (spi.ts) and the ADC
# (adc.ts). DMA requests are not modelled (no DMA channel is ever started).
#
# The sim's hooks (sim/core.mjs) are built in: SPI1 feeds the display log
# (each byte with the DC pin and the time) and answers at once; PIO0 SM0's TX
# FIFO goes to the LED log (periph_pio.nim).

const
  IRQ_SPI0 = 18
  IRQ_UART0 = 20
  IRQ_ADC_FIFO = 22

proc f_init(f: var Fifo, size: int32) =
  f.size = size

proc f_push(f: var Fifo, v: uint32) =
  if f.used < f.size:
    f.buf[(f.start + f.used) mod f.size] = v
    inc f.used

proc f_pull(f: var Fifo): uint32 =
  if f.used > 0:
    result = f.buf[f.start]
    f.start = (f.start + 1) mod f.size
    dec f.used

template f_empty(f: Fifo): bool = f.used == 0
template f_full(f: Fifo): bool = f.used == f.size

# ---- UART ----

proc uart_check_interrupts(e: var Emu, k: int) =
  e.uart[k].istatus = e.uart[k].istatus or (1'u32 shl 5)
  e.set_interrupt(IRQ_UART0 + k, (e.uart[k].istatus and e.uart[k].imask) != 0)

proc uart_feed_byte*(e: var Emu, k: int, value: uint32) =
  e.uart[k].rx.f_push(value)
  e.uart[k].istatus = e.uart[k].istatus or (1'u32 shl 4)
  e.uart_check_interrupts(k)

proc uart_read(e: var Emu, k: int, offset: uint32): uint32 =
  let u = addr e.uart[k]
  case offset
  of 0x0:
    let v = u.rx.f_pull()
    if not u.rx.f_empty: u.istatus = u.istatus or (1'u32 shl 4)
    else: u.istatus = u.istatus and not (1'u32 shl 4)
    e.uart_check_interrupts(k)
    v
  of 0x18:
    (if u.rx.f_full: 1'u32 shl 6 else: 0) or (if u.rx.f_empty: 1'u32 shl 4 else: 0) or (1'u32 shl 7)
  of 0x24: u.ibrd
  of 0x28: u.fbrd
  of 0x2c: u.lcr
  of 0x30: u.ctrl
  of 0x38: u.imask
  of 0x3c: u.istatus
  of 0x40: u.istatus and u.imask
  of 0xfe0: 0x11
  of 0xfe4: 0x10
  of 0xfe8: 0x34
  of 0xfec: 0x00
  of 0xff0: 0x0d
  of 0xff4: 0xf0
  of 0xff8: 0x05
  of 0xffc: 0xb1
  else: 0xffffffff'u32

proc uart_write(e: var Emu, k: int, offset: uint32, value: uint32) =
  let u = addr e.uart[k]
  case offset
  of 0x0:
    if e.uart_n < UART_LOG_SIZE:
      e.uart_log[e.uart_n] = uint8(value and 0xff)
      inc e.uart_n
  of 0x24: u.ibrd = value and 0xffff
  of 0x28: u.fbrd = value and 0x3f
  of 0x2c: u.lcr = value
  of 0x30: u.ctrl = value
  of 0x38:
    u.imask = value and 0x7ff
    e.uart_check_interrupts(k)
  of 0x44:
    u.istatus = u.istatus and not e.raw_write[Periph(ord(PE_UART0) + k)]
    e.uart_check_interrupts(k)
  else: discard

# ---- SPI ----

proc spi_int_status(s: Spi): uint32 = s.int_raw and s.int_enable

proc spi_check_interrupts(e: var Emu, k: int) =
  e.set_interrupt(IRQ_SPI0 + k, spi_int_status(e.spi[k]) != 0)

proc spi_fifos_updated(e: var Emu, k: int) =
  let s = addr e.spi[k]
  let prev = spi_int_status(s[])
  if s.tx.used <= s.tx.size div 2: s.int_raw = s.int_raw or 8
  else: s.int_raw = s.int_raw and not 8'u32
  if s.rx.used >= s.rx.size div 2: s.int_raw = s.int_raw or 4
  else: s.int_raw = s.int_raw and not 4'u32
  if spi_int_status(s[]) != prev:
    e.spi_check_interrupts(k)

proc spi_complete_transmit(e: var Emu, k: int, rx_value: uint32)

proc spi_do_tx(e: var Emu, k: int) =
  let s = addr e.spi[k]
  if not s.busy and not s.tx.f_empty:
    let value = s.tx.f_pull()
    s.busy = true
    # onTransmit: SPI1 is the display (core.mjs); both answer 0 at once
    if k == 1 and e.lcd_direct:
      e.lcd.push(e.gpio_output_value(int(e.lcd_dc_pin)), int(value and 0xff))
      e.last_spi_ns = e.nanos
    elif k == 1 and e.lcd_n < LOG_SIZE:
      let dc = e.gpio_output_value(int(e.lcd_dc_pin))
      e.lcd_log[e.lcd_n] = uint16(value and 0xff) or (if dc: 0x100'u16 else: 0)
      e.lcd_ns[e.lcd_n] = e.nanos
      inc e.lcd_n
    e.spi_complete_transmit(k, 0)
    e.spi_fifos_updated(k)

proc spi_complete_transmit(e: var Emu, k: int, rx_value: uint32) =
  let s = addr e.spi[k]
  s.busy = false
  if not s.rx.f_full: s.rx.f_push(rx_value)
  else: s.int_raw = s.int_raw or 1
  e.spi_fifos_updated(k)
  e.spi_do_tx(k)

proc spi_read(e: var Emu, k: int, offset: uint32): uint32 =
  let s = addr e.spi[k]
  case offset
  of 0x000: s.cr0
  of 0x004: s.cr1
  of 0x008:
    if not s.rx.f_empty:
      let v = s.rx.f_pull()
      e.spi_fifos_updated(k)
      v
    else: 0
  of 0x00c:
    (if s.busy or not s.tx.f_empty: 16'u32 else: 0) or
      (if s.rx.f_full: 8'u32 else: 0) or
      (if not s.rx.f_empty: 4'u32 else: 0) or
      (if not s.tx.f_full: 2'u32 else: 0) or
      (if s.tx.f_empty: 1'u32 else: 0)
  of 0x010: s.cpsr
  of 0x014: s.int_enable
  of 0x018: s.int_raw
  of 0x01c: spi_int_status(s[])
  of 0x024: s.dmacr
  of 0xfe0: 0x22
  of 0xfe4: 0x10
  of 0xfe8: 0x34
  of 0xfec: 0x00
  of 0xff0: 0x0d
  of 0xff4: 0xf0
  of 0xff8: 0x05
  of 0xffc: 0xb1
  else: 0xffffffff'u32

proc spi_write(e: var Emu, k: int, offset: uint32, value: uint32) =
  let s = addr e.spi[k]
  case offset
  of 0x000: s.cr0 = value
  of 0x004: s.cr1 = value
  of 0x008:
    if not s.tx.f_full:
      let bits = (s.cr0 and 0xf) + 1
      s.tx.f_push(value and ((1'u32 shl bits) - 1))
      e.spi_do_tx(k)
      e.spi_fifos_updated(k)
  of 0x010: s.cpsr = value and 0xfe
  of 0x014:
    s.int_enable = value
    e.spi_check_interrupts(k)
  of 0x024: s.dmacr = value
  of 0x020:
    s.int_raw = s.int_raw and not (value and 3)
    e.spi_check_interrupts(k)
  else: discard

# ---- ADC ----

const
  ADC_CS_WRITE_MASK = (0x1f'u32 shl 16) or (0x7'u32 shl 12) or 8 or 4 or 2 or 1
  ADC_FCS_WRITE_MASK = (0xf'u32 shl 24) or 8 or 4 or 2 or 1

proc adc_int_raw(e: Emu): uint32 =
  let thres = (e.adc_fcs shr 24) and 0xf
  if uint32(e.adc_fifo.used) >= thres: 1 else: 0

proc adc_int_status(e: Emu): uint32 = (e.adc_int_raw() and e.adc_inte) or e.adc_intf

proc adc_check_interrupts(e: var Emu) =
  e.set_interrupt(IRQ_ADC_FIFO, e.adc_int_status() != 0)

proc adc_start(e: var Emu) =
  e.adc_busy = true
  e.adc_channel = int32((e.adc_cs shr 12) and 7)
  e.schedule_alarm(e.adc_sample_alarm, 2 * 1000)

proc adc_complete(e: var Emu) =
  # channelValues[currentChannel]: undefined (so 0) past the five channels
  var value = if e.adc_channel < 5: e.adc_values[e.adc_channel] else: 0'u32
  e.adc_busy = false
  e.adc_result = value
  e.adc_cs = e.adc_cs and not (1'u32 shl 9)
  if (e.adc_fcs and 1) != 0:
    if e.adc_fifo.f_full:
      e.adc_fcs = e.adc_fcs or (1'u32 shl 11)
    else:
      value = value and 0xfff
      if (e.adc_fcs and 2) != 0: value = value shr 4
      e.adc_fifo.f_push(value)
      e.adc_check_interrupts()
  let round = (e.adc_cs shr 16) and 0x1f
  if round != 0:
    var channel = ((e.adc_cs shr 12) and 7) + 1
    while (round and (1'u32 shl channel)) == 0:
      channel = (channel + 1) mod 5
    # upstream's setter masks with the shift (12), not the field mask
    e.adc_cs = e.adc_cs and not (7'u32 shl 12)
    e.adc_cs = e.adc_cs or ((channel and 12) shl 12)
  if (e.adc_cs and 8) != 0:
    let divider = 1 + float64((e.adc_div shr 8) and 0xffff) + float64(e.adc_div and 0xff) / 256
    if divider > 96:
      e.schedule_alarm(e.adc_multi_alarm, ((divider - 96) / 48) * 1000)
    else:
      e.adc_start()

proc adc_read(e: var Emu, offset: uint32): uint32 =
  case offset
  of 0x00: e.adc_cs or (if e.adc_err: 1'u32 shl 9 else: 0) or (if e.adc_busy: 0'u32 else: 1'u32 shl 8)
  of 0x04: e.adc_result
  of 0x08:
    e.adc_fcs or ((uint32(e.adc_fifo.used) and 0xf) shl 16) or
      (if e.adc_fifo.f_full: 1'u32 shl 9 else: 0) or (if e.adc_fifo.f_empty: 1'u32 shl 8 else: 0)
  of 0x0c:
    if e.adc_fifo.f_empty:
      e.adc_fcs = e.adc_fcs or (1'u32 shl 10)
      0
    else:
      e.adc_fifo.f_pull()
  of 0x10: e.adc_div
  of 0x14: e.adc_int_raw()
  of 0x18: e.adc_inte
  of 0x1c: e.adc_intf
  of 0x20: e.adc_int_status()
  else: 0xffffffff'u32

proc adc_write(e: var Emu, offset: uint32, value: uint32) =
  case offset
  of 0x00:
    e.adc_fcs = e.adc_fcs and not (value and (1'u32 shl 10))
    e.adc_cs = (e.adc_cs and not ADC_CS_WRITE_MASK) or (value and ADC_CS_WRITE_MASK)
    if (value and 1) != 0 and not e.adc_busy and (value and 0xc) != 0:
      e.adc_start()
  of 0x08:
    e.adc_fcs = e.adc_fcs and not (value and 0xc00)
    e.adc_fcs = (e.adc_fcs and not ADC_FCS_WRITE_MASK) or (value and ADC_FCS_WRITE_MASK)
    e.adc_check_interrupts()
  of 0x10: e.adc_div = value
  of 0x18:
    e.adc_inte = value and 1
    e.adc_check_interrupts()
  of 0x1c:
    e.adc_intf = value and 1
    e.adc_check_interrupts()
  else: discard

proc adc_multi_fired(e: var Emu) =
  if (e.adc_cs and 8) != 0: e.adc_start()

proc init_serial(e: var Emu) =
  for k in 0 ..< 2:
    e.uart[k].ctrl = (1'u32 shl 9) or (1'u32 shl 8)
    e.uart[k].rx.f_init(32)
    e.spi[k].rx.f_init(8)
    e.spi[k].tx.f_init(8)
  e.adc_fifo.f_init(4)
  e.adc_sample_alarm = e.create_alarm(AK_ADC_SAMPLE, 0)
  e.adc_multi_alarm = e.create_alarm(AK_ADC_MULTI, 0)
