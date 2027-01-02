## The ESP32-S3 device build's C side (`esp32/main/icap_esp.h`): what the HAL
## (`hal_esp32.nim`) calls. ESP-IDF's drivers take big config structs and
## callbacks (RMT, ADC, NimBLE's GATT tables, TinyUSB's descriptors, the USB
## host's client), so the C stays C and only offers plain calls, as the Pico
## build keeps its USB descriptors and MIDI host class in C.

{.push importc, cdecl, header: "icap_esp.h".}

# --- time, and the pedal task's sleep -------------------------------------------
proc icap_esp_time_us*(): uint64
proc icap_esp_wait_ms*(ms: uint32)
  ## Park the pedal task until it's woken (a switch edge, MIDI in, USB) or `ms` pass.

# --- GPIO ----------------------------------------------------------------------------
proc icap_esp_pin_input*(pin: cint, pull: cint, wake: bool)
  ## pull: 0 none, 1 up, 2 down; wake: an edge wakes the pedal task.
proc icap_esp_pin_get*(pin: cint): bool
proc icap_esp_pin_output*(pin: cint, level: bool)

# --- ADC (ADC1, one-shot) ------------------------------------------------------------
proc icap_esp_adc_setup*(pin: cint): bool
proc icap_esp_adc_read*(pin: cint): cint   ## raw 0..4095, -1 if the pin has no ADC1 channel

# --- WS2812 (RMT) ----------------------------------------------------------------------
proc icap_esp_ws2812_init*(pin: cint): bool
proc icap_esp_ws2812_show*(grb: ptr uint8, n: uint32)

# --- the encoder (a GPIO interrupt decodes it) ----------------------------------------
proc icap_esp_encoder_init*(a, b, push: cint)
proc icap_esp_encoder_take*(): cint            ## quarter steps since the last take
proc icap_esp_encoder_presses_take*(): cint    ## push presses since the last take

# --- USB: a device (TinyUSB: MIDI + CDC) or the host of a MIDI device (gear) --------
proc icap_esp_usb_init*(host: bool): bool
proc icap_esp_usb_task*()
proc icap_esp_usb_ready*(): bool               ## something to send MIDI to
proc icap_esp_usb_write*(data: ptr uint8, n: uint32): uint32   ## the bytes taken
proc icap_esp_usb_read*(data: ptr uint8, n: uint32): uint32
proc icap_esp_usb_packets*(): bool               ## MIDI as USB-MIDI packets (a device: two ports)...
proc icap_esp_usb_packet_read*(packet: ptr uint8): bool   ## ...one in
proc icap_esp_usb_packet_write*(packet: ptr uint8): bool  ## ...one out
proc icap_esp_usb_powered*(): bool             ## a computer's (or anyone's) 5 V on the port
proc icap_esp_cdc_write*(text: cstring, n: uint32)
proc icap_esp_gear_changes*(): uint32
proc icap_esp_gear_state*(): cint              ## bit 0 mounted, 1 MIDI, 2 name known
proc icap_esp_gear_name*(): cstring

# --- BLE MIDI --------------------------------------------------------------------------
proc icap_esp_ble_init*(name: cstring): bool
proc icap_esp_ble_enable*(on: bool)
proc icap_esp_ble_ready*(): bool               ## connected, and the central listens
proc icap_esp_ble_payload*(): cint             ## the most bytes a packet may have now
proc icap_esp_ble_notify*(data: ptr uint8, n: uint32): bool   ## false: no room now
proc icap_esp_ble_take*(data: ptr uint8, max: uint32): cint    ## one packet in (0: none)

# --- storage (NVS) ---------------------------------------------------------------------
proc icap_esp_store_put*(key: cstring, data: ptr uint8, n: uint32): bool   ## n = 0: erase
proc icap_esp_store_size*(key: cstring): cint  ## -1: none
proc icap_esp_store_get*(key: cstring, data: ptr uint8, n: uint32): bool

# --- the chip ------------------------------------------------------------------------
proc icap_esp_unique_id*(id: ptr uint8)        ## 8 bytes
proc icap_esp_restart*()
proc icap_esp_log*(text: cstring)              ## to the console UART

{.pop.}

var icap_build_tag* {.importc, header: "icap_build.h".}: array[16, uint8]
  ## "ICAPBLD1", the build id, the version (csource/icap_build.c, from the
  ## header build_esp32.sh writes).

# --- firmware updates (OTA), the watchdog ---------------------------------------------
{.push importc, cdecl, header: "icap_esp.h".}
proc icap_esp_ota_slot_len*(): uint32         ## the other slot's size; 0: no OTA slots
proc icap_esp_ota_running_slot*(): cint
proc icap_esp_ota_pending*(): bool            ## this firmware is on trial
proc icap_esp_ota_confirm*(): bool
proc icap_esp_ota_begin*(): bool
proc icap_esp_ota_write*(data: ptr uint8, n: uint32): bool
proc icap_esp_ota_finish*(): bool
proc icap_esp_ota_abort*()
proc icap_esp_wdt_feed*()
proc icap_esp_wdt_stop*()
{.pop.}
