# iCap'n on the ESP32-S3 (ESP32-S3.md): the Nim firmware, compiled to C by
# ../../build_esp32.sh into ../build/nimcache, plus the C that talks to
# ESP-IDF (icap_esp_*.c) and the C shared with the Pico build
# (csource/usb_descriptors.c, csource/icap_build.c).

set(ICAP_ROOT ${CMAKE_CURRENT_LIST_DIR}/../..)
if(NOT DEFINED ENV{ICAP_NIMBASE} OR NOT DEFINED ENV{ICAP_BUILD_DIR})
  message(FATAL_ERROR "ICAP_NIMBASE / ICAP_BUILD_DIR aren't set: build with ../../build_esp32.sh")
endif()
set(ICAP_BUILD $ENV{ICAP_BUILD_DIR})        # esp32/build (or build-qemu): icap_build.h, nimcache/
set(ICAP_NIMCACHE ${ICAP_BUILD}/nimcache)

file(GLOB NIM_SOURCES ${ICAP_NIMCACHE}/*.c)
if(NOT NIM_SOURCES)
  message(FATAL_ERROR "no Nim C in ${ICAP_NIMCACHE}: build with ../build_esp32.sh")
endif()

idf_component_register(
  SRCS
    icap_esp_main.c icap_esp_io.c icap_esp_usb.c icap_esp_gear.c icap_esp_ble.c icap_esp_ota.c
    ${ICAP_ROOT}/csource/usb_descriptors.c
    ${ICAP_ROOT}/csource/icap_build.c
    ${NIM_SOURCES}
  INCLUDE_DIRS . ${ICAP_BUILD} $ENV{ICAP_NIMBASE}
  REQUIRES
    esp_driver_gpio esp_driver_rmt esp_driver_uart esp_adc esp_timer esp_ringbuf nvs_flash bt usb esp_system efuse app_update esp_partition
    espressif__tinyusb
  # Whole: TinyUSB's library calls back into it (the descriptors), which a
  # plain archive wouldn't have pulled in by then.
  WHOLE_ARCHIVE
)

# Nim's C is generated: its warnings aren't ours to fix.
set_source_files_properties(${NIM_SOURCES} PROPERTIES COMPILE_OPTIONS "-w")

# TinyUSB's own sources take their configuration from this directory's tusb_config.h.
idf_component_get_property(tusb_lib espressif__tinyusb COMPONENT_LIB)
target_include_directories(${tusb_lib} PRIVATE ${CMAKE_CURRENT_LIST_DIR})

# The QEMU test's image (ICAP_QEMU=1 ../../build_esp32.sh, esp32/qemu/): no USB,
# BLE or RMT under the emulator; MIDI goes over UART1 instead.
if("$ENV{ICAP_QEMU}" STREQUAL "1")
  target_compile_definitions(${COMPONENT_LIB} PRIVATE ICAP_QEMU=1)
endif()
