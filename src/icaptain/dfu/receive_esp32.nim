## Receiving a new firmware on the ESP32-S3 (SYSEX-DFU.md, ESP32-S3.md): the
## same calls as `receive.nim` (the RP2040's, which writes its own slots and
## records), over ESP-IDF's OTA (`esp32/main/icap_esp_ota.c`), so `io_core`
## runs either the same way.
##
## - `rx_begin` refuses while this firmware is itself on trial (its fallback is
##   the slot a new one would overwrite), else starts an OTA into the other slot.
## - `rx_chunk` checks the image's header before the first byte's written (an
##   ESP-IDF app image for the ESP32-S3: an RP2040 image, or another chip's, is
##   refused), then writes each chunk as it comes, keeping a running CRC.
## - `rx_finish` checks the CRC against BEGIN's, then has ESP-IDF check the
##   image in flash (its checksum and SHA-256) and make it the one to boot. It
##   boots on trial: `on_trial` until `confirm`, and the bootloader goes back to
##   the old one if it restarts before then.
##
## A session that stops part way leaves the running firmware to boot as before.

import ./crc32
import ../hal/esp32/glue

const
  HEADER_LEN = 16
    ## esp_image_header_t's first 16 bytes: the magic (0xE9) at 0 and the chip
    ## id at 12..13 (little-endian).
  IMAGE_MAGIC = 0xE9'u8
  CHIP_ID_ESP32_S3 = 9'u16   ## ESP_CHIP_ID_ESP32S3

type
  RxStatus* = enum
    RX_IDLE
    RX_RECEIVING
    RX_DONE
    RX_FAILED

  RxError* = enum
    RE_NONE
    RE_TOO_BIG      ## longer than a slot
    RE_TRIAL        ## the running firmware isn't confirmed yet: its fallback can't be overwritten
    RE_WRONG_SLOT   ## not an ESP32-S3 app image
    RE_OVERRUN      ## more bytes than BEGIN said
    RE_CRC          ## what arrived doesn't match BEGIN's CRC
    RE_VERIFY       ## ESP-IDF's check of the image in flash failed, or a write did
    RE_STATE        ## no session
    RE_ROOM         ## (the RP2040's: its slots and the saved rigs)
    RE_BOOT
    RE_LAYOUT
    RE_STREAM       ## a deflated image: not taken here

  FwBegin* = object
    ## What BEGIN says of a firmware (receive.nim's).
    length*, crc*: uint32
    raw_len*, raw_crc*: uint32
    deflated*: bool
    segment*: uint32
    slot_size*: uint32

  RxSession* = object
    expected_len*: uint32
    expected_crc*: uint32
    received*: uint32         ## bytes accepted so far
    crc*: uint32              ## running CRC of what's been received
    head: array[HEADER_LEN, uint8]  ## the image's first bytes, held until they're checked
    status*: RxStatus
    err*: RxError

  FwSession* = RxSession
  FwError* = RxError

template SLOT_LEN*: uint32 =
  ## The most a new firmware may be: the other OTA slot's size (0: no OTA slots).
  icap_esp_ota_slot_len()

proc header_ok*(h: open_array[uint8]): bool =
  ## An ESP-IDF app image's header, for the ESP32-S3.
  h.len >= HEADER_LEN and h[0] == IMAGE_MAGIC and
    (uint16(h[12]) or (uint16(h[13]) shl 8)) == CHIP_ID_ESP32_S3

proc fail(s: var RxSession, e: RxError): bool =
  if s.status == RX_RECEIVING: icap_esp_ota_abort()
  s.status = RX_FAILED
  s.err = e
  false

proc rx_begin*(s: var RxSession, image_len, image_crc: uint32, running_slot: uint8): bool =
  ## Arm a session for the slot not running. False (and `err`) if refused.
  if s.status == RX_RECEIVING: icap_esp_ota_abort()
  s = RxSession()
  if image_len < HEADER_LEN or image_len > SLOT_LEN: return s.fail(RE_TOO_BIG)
  if icap_esp_ota_pending(): return s.fail(RE_TRIAL)
  if not icap_esp_ota_begin(): return s.fail(RE_VERIFY)
  s.expected_len = image_len
  s.expected_crc = image_crc
  s.crc = CRC32_INIT
  s.status = RX_RECEIVING
  true

proc rx_begin*(s: var RxSession, b: FwBegin, running_slot: uint8, boot_version: uint8,
               updater = false): bool =
  ## (receive.nim's): the image as it's sent; ESP-IDF's slots are its own.
  if b.deflated:
    s = RxSession()
    return s.fail(RE_STREAM)
  s.rx_begin(b.length, b.crc, running_slot)

proc write(s: var RxSession, data: open_array[uint8]): bool =
  data.len == 0 or icap_esp_ota_write(unsafe_addr data[0], uint32(data.len))

proc rx_chunk*(s: var RxSession, data: open_array[uint8]): bool =
  ## The next bytes, in order.
  if s.status != RX_RECEIVING: return s.fail(RE_STATE)
  if uint64(s.received) + uint64(data.len) > uint64(s.expected_len): return s.fail(RE_OVERRUN)
  var k = 0
  if s.received < HEADER_LEN:          # the header first: held until it's whole, then checked
    while k < data.len and s.received + uint32(k) < HEADER_LEN:
      s.head[int(s.received) + k] = data[k]
      inc k
    if s.received + uint32(k) == HEADER_LEN:
      if not header_ok(s.head): return s.fail(RE_WRONG_SLOT)
      if not s.write(s.head): return s.fail(RE_VERIFY)
  if not s.write(data.to_open_array(k, data.len - 1)): return s.fail(RE_VERIFY)
  s.crc = crc32_update(s.crc, data)
  s.received += uint32(data.len)
  true

proc rx_finish*(s: var RxSession): RxStatus =
  ## Everything's arrived: check it, then make it the one to boot, on trial.
  if s.status != RX_RECEIVING: return s.status
  if s.received != s.expected_len:
    discard s.fail(RE_STATE)
    return RX_FAILED
  if crc32_finish(s.crc) != s.expected_crc:
    discard s.fail(RE_CRC)
    return RX_FAILED
  s.status = RX_DONE                   # (the OTA handle is ESP-IDF's to free now)
  if not icap_esp_ota_finish():
    s.status = RX_FAILED
    s.err = RE_VERIFY
    return RX_FAILED
  RX_DONE

# --- the running firmware's side of a trial ---------------------------------------

proc on_trial*(running_slot: uint8): bool =
  ## This firmware is a new one that hasn't confirmed itself yet.
  icap_esp_ota_pending()

proc confirm*(running_slot: uint8): bool =
  ## This firmware works: no rollback.
  icap_esp_ota_pending() and icap_esp_ota_confirm()
